// SPDX-License-Identifier: GPL-3.0-or-later
#include "DhVehicle.h"

#include "Components/AudioComponent.h"
#include "Components/SceneComponent.h"
#include "Engine/World.h"
#include "Kismet/GameplayStatics.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "ProceduralMeshComponent.h"
#include "Sound/SoundAttenuation.h"

#include "DhAssets.h"
#include "DhConvert.h"
#include "DhEngineSound.h"
#include "DhMesh.h"

namespace
{
	constexpr double OwnEngineDb = 3.0;
	constexpr double OtherEnginesDb = -5.0;
	constexpr double Wreck = 9000.0;  // N*s
	constexpr double MovingScrape = 2.0;  // m/s
	constexpr float SilentVolume = 0.003f;

	float Loudness(double Db)
	{
		return static_cast<float>(FMath::Pow(10.0, Db / 20.0));
	}
}

ADhVehicle::ADhVehicle()
{
	PrimaryActorTick.bCanEverTick = false;
	Body = CreateDefaultSubobject<USceneComponent>(TEXT("Body"));
	SetRootComponent(Body);
	Body->SetMobility(EComponentMobility::Movable);
}

void ADhVehicle::Build(const dh::game::VehicleDesc& Desc, const FAppearance& Appearance)
{
	for (const TCHAR* Name : {TEXT("WheelFL"), TEXT("WheelFR"), TEXT("WheelRL"), TEXT("WheelRR")})
	{
		USceneComponent* Wheel = NewObject<USceneComponent>(this, Name);
		Wheel->SetupAttachment(Body);
		Wheel->RegisterComponent();
		Wheels.Add(Wheel);
	}

	Model.emplace(DhAssets::Model(Appearance.Model, Desc));
	TMap<FString, UMaterialInstanceDynamic*> Materials;
	for (size_t i = 0; i < Model->parts().size(); ++i)
	{
		const dh::game::ModelPart& Part = Model->parts()[i];
		UProceduralMeshComponent* Mesh = NewObject<UProceduralMeshComponent>(this);
		Mesh->SetupAttachment(Part.wheel < 0 ? Body.Get() : Wheels[Part.wheel].Get());
		Mesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
		Mesh->RegisterComponent();

		const FString MaterialName = DhConvert::Text(Part.material);
		UMaterialInstanceDynamic*& Material = Materials.FindOrAdd(MaterialName);
		if (Material == nullptr)
		{
			Material = UMaterialInstanceDynamic::Create(DhAssets::Material(MaterialName), this);
			const dh::game::Color& Paint = Appearance.Look.paint;
			Material->SetVectorParameterValue(TEXT("Paint"), FLinearColor(Paint.r, Paint.g, Paint.b));
		}
		FDhMesh::From(Part, Model->mask(i)).AddTo(*Mesh, Material);
		Meshes.Add(Mesh);
	}

	Falloff = NewObject<USoundAttenuation>(this);
	Falloff->Attenuation.bAttenuate = true;
	Falloff->Attenuation.bSpatialize = true;
	Falloff->Attenuation.DistanceAlgorithm = EAttenuationDistanceModel::NaturalSound;
	Falloff->Attenuation.AttenuationShapeExtents = FVector(700.0);
	Falloff->Attenuation.FalloffDistance = 20000.0f;

	Roll = AddLoop(TEXT("roll_dirt"));
	Slide = AddLoop(TEXT("slide_dirt"));
	Gravel = AddLoop(TEXT("gravel_spray"));
	Squeal = AddLoop(TEXT("squeal"));
	Deck = AddLoop(TEXT("roll_steel"));
	Scrape = AddLoop(TEXT("scrape_metal"));

	if (Appearance.Engine)
	{
		EngineSound = NewObject<UDhEngineSound>(this);
		EngineSound->SetEngine(*Appearance.Engine);
		EngineSound->bOverrideAttenuation = true;
		EngineSound->AttenuationOverrides = Falloff->Attenuation;
		EngineSound->SetupAttachment(Body);
		EngineSound->RegisterComponent();
		EngineSound->Start();
	}
}

UAudioComponent* ADhVehicle::AddLoop(const TCHAR* Sound)
{
	UAudioComponent* Loop = NewObject<UAudioComponent>(this);
	Loop->bAutoActivate = false;
	Loop->SetSound(DhAssets::Sound(Sound));
	Loop->AttenuationSettings = Falloff;
	Loop->SetupAttachment(Body);
	Loop->RegisterComponent();
	return Loop;
}

/** Silent loops are stopped, so a parked car costs nothing to mix. */
void ADhVehicle::Drive(UAudioComponent* Loop, double Level, double Pitch, double TrimDb)
{
	const float Volume = static_cast<float>(Level) * Loudness(TrimDb);
	if (Loop->Sound == nullptr)
	{
		return;
	}
	if (Volume < SilentVolume)
	{
		if (Loop->IsPlaying())
		{
			Loop->FadeOut(0.3f, 0.0f);
		}
		return;
	}
	if (!Loop->IsPlaying())
	{
		Loop->Play(FMath::FRandRange(0.0f, 1.0f));
	}
	Loop->SetVolumeMultiplier(Volume);
	Loop->SetPitchMultiplier(static_cast<float>(Pitch));
}

void ADhVehicle::Show(const dh::game::Vehicle& Vehicle, const dh::game::Transform& Pose, double EngineRpm, bool bWatched)
{
	SetActorTransform(DhConvert::Transform(Pose));
	for (int32 i = 0; i < Wheels.Num(); ++i)
	{
		Wheels[i]->SetRelativeTransform(DhConvert::Transform(Vehicle.wheel_transform(i)));
	}

	if (EngineSound != nullptr)
	{
		const double Health = Vehicle.damage().health(dh::damage::kEngine) / 100.0;
		EngineSound->Update(Vehicle.alive() ? EngineRpm : 0.0, Vehicle.input().throttle, 1.0 - FMath::Clamp(Health, 0.0, 1.0));
		EngineSound->SetVolumeMultiplier(Loudness(bWatched ? OwnEngineDb : OtherEnginesDb));
	}

	const double Now = GetWorld()->GetTimeSeconds();
	Scraping = FMath::Max(0.0, Scraping - (Now - LastShown) * 3.0);
	LastShown = Now;
	const dh::game::TyreSound Tyres = dh::game::tyre_sound(Vehicle);
	Drive(Roll, Tyres.roll, Tyres.roll_pitch, -8.0);
	Drive(Slide, Tyres.slide, Tyres.slide_pitch, -5.0);
	Drive(Gravel, Tyres.gravel, 1.0, -7.0);
	Drive(Squeal, Tyres.squeal, 1.0, -8.0);
	Drive(Deck, Tyres.deck, 1.0, -3.0);
	Drive(Scrape, Scraping, FMath::Clamp(0.75 + Vehicle.velocity().length() * 0.025, 0.75, 1.35), -5.0);
	if (Vehicle.velocity().length() < MovingScrape)
	{
		Scraping = 0.0;
	}
}

void ADhVehicle::Hit(const dh::game::Impact& Impact, double NowMs)
{
	Model->hit(Impact);
	Scraping = FMath::Max(Scraping, FMath::Clamp(Impact.impulse / 5000.0, 0.15, 1.0));
	if (!Contacts.is_new_hit(Impact.impulse, NowMs))
	{
		return;
	}
	const FVector At = GetActorTransform().TransformPosition(DhConvert::Position(Impact.point));
	const double Db = dh::game::crash_volume_db(Impact.impulse);
	const double Pitch = dh::game::crash_pitch(Impact.impulse);
	switch (dh::game::crash_sound(Impact.impulse))
	{
	case dh::game::CrashSound::None:
		return;
	case dh::game::CrashSound::Light:
		PlayHit(TEXT("crash_light"), At, Db, Pitch);
		break;
	case dh::game::CrashSound::Medium:
		PlayHit(TEXT("crash_medium"), At, Db, Pitch);
		break;
	case dh::game::CrashSound::Heavy:
		// Harder hits are made of more: panels crumpling under the bang,
		// then loose metal coming down.
		PlayHit(TEXT("crash_heavy"), At, Db, Pitch);
		PlayHit(TEXT("crash_medium"), At, Db - 5.0, Pitch);
		if (Impact.impulse >= Wreck * 1.6)
		{
			PlayHit(TEXT("debris"), At, Db - 7.0, Pitch);
		}
		break;
	}
}

void ADhVehicle::PlayHit(const TCHAR* Kind, const FVector& At, double Db, double Pitch)
{
	if (USoundBase* Sound = DhAssets::AnySound(Kind))
	{
		UGameplayStatics::PlaySoundAtLocation(this, Sound, At, Loudness(Db), static_cast<float>(Pitch * FMath::FRandRange(0.94, 1.06)), 0.0f, Falloff);
	}
}

bool ADhVehicle::WorkOnDents()
{
	const int Part = Model->work();
	if (Part < 0)
	{
		return false;
	}
	FDhMesh::From(Model->parts()[Part], Model->mask(Part)).Update(*Meshes[Part]);
	return true;
}
