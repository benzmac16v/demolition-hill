// SPDX-License-Identifier: GPL-3.0-or-later
#include "DhAssets.h"

#include "Materials/MaterialInterface.h"
#include "Misc/FileHelper.h"
#include "Misc/Paths.h"
#include "Sound/SoundBase.h"
#include "UObject/UObjectGlobals.h"

#include "DhConvert.h"

DEFINE_LOG_CATEGORY_STATIC(LogDhAssets, Log, All);

namespace
{
	template <typename T>
	T* Load(const TCHAR* Folder, const FString& Name)
	{
		const FString Path = FString::Printf(TEXT("/Game/Generated/%s/%s.%s"), Folder, *Name, *Name);
		return LoadObject<T>(nullptr, *Path, nullptr, LOAD_NoWarn | LOAD_Quiet);
	}
}

UMaterialInterface* DhAssets::Material(const FString& Name)
{
	if (UMaterialInterface* Found = Load<UMaterialInterface>(TEXT("Materials"), TEXT("M_") + Name))
	{
		return Found;
	}
	UE_LOG(LogDhAssets, Warning, TEXT("Material %s is missing: run unreal/Scripts/import-assets.sh"), *Name);
	return LoadObject<UMaterialInterface>(nullptr, TEXT("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial"));
}

USoundBase* DhAssets::Sound(const FString& Name)
{
	return Load<USoundBase>(TEXT("Audio"), Name);
}

USoundBase* DhAssets::AnySound(const FString& Name)
{
	TArray<USoundBase*> Takes;
	while (USoundBase* Take = Sound(FString::Printf(TEXT("%s_%d"), *Name, Takes.Num() + 1)))
	{
		Takes.Add(Take);
	}
	return Takes.IsEmpty() ? nullptr : Takes[FMath::RandHelper(Takes.Num())];
}

std::vector<dh::game::ModelPart> DhAssets::Model(const FString& Name, const dh::game::VehicleDesc& Desc)
{
	TArray<uint8> File;
	const FString Path = FPaths::ProjectContentDir() / TEXT("Models") / (Name + TEXT(".dhm"));
	if (FFileHelper::LoadFileToArray(File, *Path, FILEREAD_Silent))
	{
		if (auto Parts = dh::game::parse_model(DhConvert::Packet(File)))
		{
			return *Parts;
		}
		UE_LOG(LogDhAssets, Error, TEXT("%s is damaged"), *Path);
	}
	return dh::game::model_from_shape(Desc);
}
