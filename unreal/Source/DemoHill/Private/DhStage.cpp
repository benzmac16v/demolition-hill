// SPDX-License-Identifier: GPL-3.0-or-later
#include "DhStage.h"

#include "Camera/CameraActor.h"
#include "Camera/CameraComponent.h"
#include "Components/DirectionalLightComponent.h"
#include "Components/ExponentialHeightFogComponent.h"
#include "Components/InstancedStaticMeshComponent.h"
#include "Components/SkyAtmosphereComponent.h"
#include "Components/SkyLightComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Engine/GameViewportClient.h"
#include "Engine/StaticMesh.h"
#include "Engine/World.h"
#include "HAL/PlatformTime.h"
#include "ProceduralMeshComponent.h"

#include "DhAssets.h"
#include "DhConvert.h"
#include "DhGameInstance.h"
#include "DhInput.h"
#include "DhMesh.h"
#include "DhPlayerController.h"
#include "DhSettings.h"
#include "DhVehicle.h"

namespace
{
	/** Time all cars together may spend bending metal in a frame. A pile-up finishes over the next few. */
	constexpr double DentSeconds = 0.0025;
	constexpr double GroundSize = 600.0;   // m
	constexpr double GroundBelow = 0.02;   // m under the track, so they don't flicker

	double NowMs()
	{
		return FPlatformTime::Seconds() * 1000.0;
	}

	const TCHAR* TrackMaterial(dh::game::Paving Paving)
	{
		switch (Paving)
		{
		case dh::game::Paving::Paved: return TEXT("track_asphalt");
		case dh::game::Paving::Snow: return TEXT("track_snow");
		default: return TEXT("track_dirt");
		}
	}
}

ADhStage::ADhStage()
{
	PrimaryActorTick.bCanEverTick = true;
	SetRootComponent(CreateDefaultSubobject<USceneComponent>(TEXT("Root")));
	TrackMesh = CreateDefaultSubobject<UProceduralMeshComponent>(TEXT("Track"));
	TrackMesh->SetupAttachment(GetRootComponent());
	TrackMesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
}

void ADhStage::Open(dh::game::RoundConfig Config)
{
	Game = std::make_unique<dh::game::Match>(MoveTemp(Config), NowMs());
	if (Game->round().config().contest == dh::game::Contest::Derby)
	{
		Chase.arena = &Game->round().track();
	}
	BuildTrack();
	BuildSky();
	BuildVehicles();
	FActorSpawnParameters Spawn;
	Spawn.Owner = this;
	Camera = GetWorld()->SpawnActor<ACameraActor>(Spawn);
	Camera->GetCameraComponent()->SetConstraintAspectRatio(false);
	if (APlayerController* Player = GetWorld()->GetFirstPlayerController())
	{
		Player->SetViewTarget(Camera);
	}
}

void ADhStage::EndPlay(const EEndPlayReason::Type Reason)
{
	for (ADhVehicle* Vehicle : Vehicles)
	{
		if (IsValid(Vehicle))
		{
			Vehicle->Destroy();
		}
	}
	if (IsValid(Camera))
	{
		Camera->Destroy();
	}
	Super::EndPlay(Reason);
}

// --- Building ------------------------------------------------------------------

void ADhStage::BuildTrack()
{
	const dh::game::Track& Track = Game->round().track();
	const bool bSnow = Track.paving() == dh::game::Paving::Snow;
	UMaterialInterface* Grass = DhAssets::Material(bSnow ? TEXT("snow") : TEXT("grass"));
	FDhMesh::From(Track.surface_mesh()).AddTo(*TrackMesh, DhAssets::Material(TrackMaterial(Track.paving())));
	FDhMesh::From(Track.embankment()).AddTo(*TrackMesh, Grass);

	// Unreal's cube and plane are a metre across.
	UInstancedStaticMeshComponent* Walls = NewObject<UInstancedStaticMeshComponent>(this);
	Walls->SetStaticMesh(LoadObject<UStaticMesh>(nullptr, TEXT("/Engine/BasicShapes/Cube.Cube")));
	Walls->SetMaterial(0, DhAssets::Material(TEXT("concrete")));
	Walls->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	Walls->SetupAttachment(GetRootComponent());
	Walls->RegisterComponent();
	for (const dh::game::WallPiece& Wall : Track.walls())
	{
		FTransform At = DhConvert::Transform(Wall.at);
		At.SetScale3D(FVector(Wall.size.z, Wall.size.x, Wall.size.y));  // length, thickness, height
		Walls->AddInstance(At);
	}

	UStaticMeshComponent* Ground = NewObject<UStaticMeshComponent>(this);
	Ground->SetStaticMesh(LoadObject<UStaticMesh>(nullptr, TEXT("/Engine/BasicShapes/Plane.Plane")));
	Ground->SetMaterial(0, Grass);
	Ground->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	Ground->SetupAttachment(GetRootComponent());
	Ground->SetRelativeTransform(FTransform(FQuat::Identity, DhConvert::Position(dh::game::Vec3{0.0, -GroundBelow, 0.0}), FVector(GroundSize, GroundSize, 1.0)));
	Ground->RegisterComponent();
}

/** A low evening sun, like the sky picture in the Godot game. */
void ADhStage::BuildSky()
{
	UDirectionalLightComponent* Sun = NewObject<UDirectionalLightComponent>(this);
	Sun->SetMobility(EComponentMobility::Movable);
	Sun->SetupAttachment(GetRootComponent());
	Sun->SetRelativeRotation(FRotator(-18.0, 40.0, 0.0));
	Sun->SetIntensity(6.0f);
	Sun->SetAtmosphereSunLight(true);
	Sun->RegisterComponent();

	USkyAtmosphereComponent* Atmosphere = NewObject<USkyAtmosphereComponent>(this);
	Atmosphere->SetupAttachment(GetRootComponent());
	Atmosphere->RegisterComponent();

	USkyLightComponent* SkyLight = NewObject<USkyLightComponent>(this);
	SkyLight->SetMobility(EComponentMobility::Movable);
	SkyLight->SetupAttachment(GetRootComponent());
	SkyLight->SetRealTimeCapture(true);
	SkyLight->RegisterComponent();

	UExponentialHeightFogComponent* Haze = NewObject<UExponentialHeightFogComponent>(this);
	Haze->SetupAttachment(GetRootComponent());
	Haze->SetFogDensity(0.004f);
	Haze->RegisterComponent();
}

void ADhStage::BuildVehicles()
{
	const dh::game::Round& Round = Game->round();
	const int32 FirstCar = Game->body_of_car(0);
	for (int32 Body = 0; Body < Game->body_count(); ++Body)
	{
		ADhVehicle::FAppearance Appearance;
		if (Body >= FirstCar)
		{
			const dh::game::CarSpec& Spec = Round.config().cars[Body - FirstCar];
			Appearance.Look = Spec.look;
			Appearance.Model = FString::Printf(TEXT("car_%d"), Spec.look.style);
			Appearance.Engine = dh::game::engine_for_style(Spec.look.style, GetTypeHash(DhConvert::Text(Spec.name)));
		}
		else if (Body == 0)
		{
			Appearance.Look.paint = {0.55, 0.5, 0.4};
			Appearance.Model = TEXT("pickup");
			Appearance.Engine = dh::game::truck_engine();
		}
		else
		{
			Appearance.Look.paint = {0.25, 0.26, 0.28};
			Appearance.Model = TEXT("trailer");
		}
		ADhVehicle* Vehicle = GetWorld()->SpawnActor<ADhVehicle>();
		Vehicle->Build(Round.bodies()[Body]->desc(), Appearance);
		Vehicles.Add(Vehicle);
	}
}

// --- Every frame ---------------------------------------------------------------

void ADhStage::Tick(float DeltaSeconds)
{
	Super::Tick(DeltaSeconds);
	if (!Game)
	{
		return;
	}
	Leaving.tick(DeltaSeconds);
	Restarting.tick(DeltaSeconds);
	Game->advance(DeltaSeconds, NowMs());
	UDhGameInstance& Session = UDhGameInstance::Get(*this);
	Session.Send(Game->take_outgoing());
	if (Game->take_finished())
	{
		Session.RecordResult(Game->round());
	}
	ShowVehicles();
	ShowHits();
	MoveCamera(DeltaSeconds);
	ShowHud();
}

void ADhStage::Control(const ADhPlayerController& Player)
{
	dh::game::PlayerDriver& Driver = Game->round().player_driver();
	Driver.controls = DhInput::Held(Player);
	Driver.controls.manual_gearbox = UDhSettings::Get().bManualGearbox;
	const auto Pressed = [&Player](EDhButton Button) { return DhInput::WasPressed(Player, Button); };
	if (Pressed(EDhButton::ShiftUp))
	{
		Driver.shift(1);
	}
	if (Pressed(EDhButton::ShiftDown))
	{
		Driver.shift(-1);
	}
	if (Pressed(EDhButton::Reset))
	{
		Game->request_reset();
	}
	if (Pressed(EDhButton::Camera))
	{
		Chase.mode = Chase.mode == dh::game::ChaseCamera::Mode::Chase ? dh::game::ChaseCamera::Mode::Hood : dh::game::ChaseCamera::Mode::Chase;
	}
	if (Pressed(EDhButton::WatchPrevious))
	{
		Game->watch_next(-1);
	}
	if (Pressed(EDhButton::WatchNext))
	{
		Game->watch_next(1);
	}

	// Last, because both of these can end this round and this actor with it.
	UDhGameInstance& Session = UDhGameInstance::Get(*this);
	const bool bOver = Game->round().result().finished;
	if (!Game->round().is_client() && Pressed(EDhButton::Restart) && (bOver || Restarting.press()))
	{
		Session.StartRound();
	}
	else if (Pressed(EDhButton::Leave) && Leaving.press())
	{
		Session.LeaveRound();
	}
}

void ADhStage::ShowVehicles()
{
	for (int32 Body = 0; Body < Vehicles.Num(); ++Body)
	{
		Vehicles[Body]->Show(*Game->round().bodies()[Body], Game->pose(Body), Game->engine_rpm(Body), Body == Game->watched());
	}
}

void ADhStage::ShowHits()
{
	for (const dh::game::Round::CarImpact& Hit : Game->take_impacts())
	{
		Vehicles[Game->body_of_car(Hit.car)]->Hit(Hit.impact, NowMs());
	}
	// One part of one car at a time, so nobody waits for the whole pile-up.
	const double Until = FPlatformTime::Seconds() + DentSeconds;
	for (int32 Idle = 0; Idle < Vehicles.Num() && FPlatformTime::Seconds() < Until;)
	{
		NextDented = (NextDented + 1) % Vehicles.Num();
		Idle = Vehicles[NextDented]->WorkOnDents() ? 0 : Idle + 1;
	}
}

void ADhStage::MoveCamera(float DeltaSeconds)
{
	const int32 Watched = Game->watched();
	const dh::game::ChaseCamera::View& View =
		Chase.update(DeltaSeconds, Game->pose(Watched), Game->round().bodies()[Watched]->velocity());
	Camera->SetActorTransform(DhConvert::Transform(View.at));

	// The simulation's angle is top to bottom, Unreal's is left to right.
	FVector2D Screen(16.0, 9.0);
	if (UGameViewportClient* Viewport = GetWorld()->GetGameViewport())
	{
		Viewport->GetViewportSize(Screen);
	}
	const double Aspect = Screen.Y > 0.0 ? Screen.X / Screen.Y : 16.0 / 9.0;
	const double Half = FMath::Atan(FMath::Tan(FMath::DegreesToRadians(View.fov) * 0.5) * Aspect);
	Camera->GetCameraComponent()->SetFieldOfView(static_cast<float>(FMath::RadiansToDegrees(Half * 2.0)));
}

void ADhStage::ShowHud()
{
	if (ADhPlayerController* Player = GetWorld()->GetFirstPlayerController<ADhPlayerController>())
	{
		dh::game::HudContext Context;
		Context.now_ms = NowMs();
		Context.leaving = Leaving.armed();
		Context.restarting = Restarting.armed();
		Context.waiting_to_join = UDhGameInstance::Get(*this).WaitingToJoin(Game->round());
		Player->ShowHud(dh::game::describe(*Game, Context));
	}
}
