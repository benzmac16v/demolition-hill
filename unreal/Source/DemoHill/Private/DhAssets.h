// SPDX-License-Identifier: GPL-3.0-or-later
// Finds the things made by unreal/Scripts/import-assets.sh, and does without
// the ones that aren't there: a fresh checkout has none of them.
#pragma once

#include "CoreMinimal.h"

#include "dhsim/view/car_model.hpp"

class UMaterialInterface;
class USoundBase;

namespace DhAssets
{
	/** A material by the name import_assets.py gives it. Never null: a plain grey one if it's missing. */
	UMaterialInterface* Material(const FString& Name);
	/** Null if it's missing. */
	USoundBase* Sound(const FString& Name);
	/** One of Sound(Name_1), Sound(Name_2)... at random. */
	USoundBase* AnySound(const FString& Name);
	/** The parts of a vehicle, or its bare shape if Models/<Name>.dhm is missing. */
	std::vector<dh::game::ModelPart> Model(const FString& Name, const dh::game::VehicleDesc& Desc);
}
