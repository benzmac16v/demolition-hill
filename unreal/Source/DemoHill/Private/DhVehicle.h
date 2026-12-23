// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Actor.h"

#include <optional>

#include "dhsim/round/session.hpp"
#include "dhsim/view/car_model.hpp"
#include "dhsim/view/car_sound.hpp"

#include "DhVehicle.generated.h"

class UAudioComponent;
class UDhEngineSound;
class UMaterialInstanceDynamic;
class UProceduralMeshComponent;
class USoundAttenuation;

/** What there is to see and hear of a car, the truck or the trailer. It's moved by ADhStage; it simulates nothing. */
UCLASS(NotPlaceable)
class ADhVehicle : public AActor
{
	GENERATED_BODY()

public:
	ADhVehicle();

	struct FAppearance
	{
		FString Model;
		dh::game::Look Look;
		std::optional<dh::game::EngineSound> Engine;  // the trailer has none
	};
	void Build(const dh::game::VehicleDesc& Desc, const FAppearance& Appearance);

	/** Puts it where the simulation has it and brings its sounds up to date. */
	void Show(const dh::game::Vehicle& Vehicle, const dh::game::Transform& Pose, double EngineRpm, bool bWatched);
	void Hit(const dh::game::Impact& Impact, double NowMs);
	/** Bends one more part that was hit. False when there's nothing left to do. */
	bool WorkOnDents();

private:
	UAudioComponent* AddLoop(const TCHAR* Sound);
	static void Drive(UAudioComponent* Loop, double Level, double Pitch, double TrimDb);
	void PlayHit(const TCHAR* Kind, const FVector& At, double Db, double Pitch);

	UPROPERTY()
	TObjectPtr<USceneComponent> Body;

	UPROPERTY()
	TArray<TObjectPtr<USceneComponent>> Wheels;

	/** In the order of the model's parts. */
	UPROPERTY()
	TArray<TObjectPtr<UProceduralMeshComponent>> Meshes;

	UPROPERTY()
	TObjectPtr<UDhEngineSound> EngineSound;

	UPROPERTY()
	TObjectPtr<USoundAttenuation> Falloff;

	UPROPERTY()
	TObjectPtr<UAudioComponent> Roll;

	UPROPERTY()
	TObjectPtr<UAudioComponent> Slide;

	UPROPERTY()
	TObjectPtr<UAudioComponent> Gravel;

	UPROPERTY()
	TObjectPtr<UAudioComponent> Squeal;

	UPROPERTY()
	TObjectPtr<UAudioComponent> Deck;

	UPROPERTY()
	TObjectPtr<UAudioComponent> Scrape;

	std::optional<dh::game::CarModel> Model;
	dh::game::ContactListener Contacts;
	double Scraping = 0.0;
	double LastShown = 0.0;
};
