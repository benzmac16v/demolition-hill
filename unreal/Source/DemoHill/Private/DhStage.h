// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"

#include <memory>

#include "dhsim/match.hpp"
#include "dhsim/view/chase_camera.hpp"
#include "dhsim/view/hud.hpp"

#include "DhStage.generated.h"

class ACameraActor;
class ADhPlayerController;
class ADhVehicle;
class UProceduralMeshComponent;

/**
 * One round on this machine: runs the simulation and shows it. Every machine
 * has its own; Unreal replicates nothing here, the round's own packets do
 * that (see UDhGameInstance).
 */
UCLASS(NotPlaceable)
class ADhStage : public AActor
{
	GENERATED_BODY()

public:
	ADhStage();

	/** Builds the track and the cars. Once, straight after spawning. */
	void Open(dh::game::RoundConfig Config);

	virtual void Tick(float DeltaSeconds) override;
	virtual void EndPlay(const EEndPlayReason::Type Reason) override;

	/** The player's hands, from the player controller, every frame. */
	void Control(const ADhPlayerController& Player);

	dh::game::Match& Match() { return *Game; }

private:
	void BuildTrack();
	void BuildSky();
	void BuildVehicles();
	void ShowVehicles();
	void ShowHits();
	void MoveCamera(float DeltaSeconds);
	void ShowHud();

	UPROPERTY()
	TObjectPtr<UProceduralMeshComponent> TrackMesh;

	UPROPERTY()
	TObjectPtr<ACameraActor> Camera;

	/** Numbered like the simulation's bodies. */
	UPROPERTY()
	TArray<TObjectPtr<ADhVehicle>> Vehicles;

	std::unique_ptr<dh::game::Match> Game;
	dh::game::ChaseCamera Chase;
	dh::game::ConfirmButton Leaving;
	dh::game::ConfirmButton Restarting;
	int32 NextDented = 0;
};
