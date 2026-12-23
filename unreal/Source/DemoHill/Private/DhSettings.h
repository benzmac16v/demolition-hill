// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/GameUserSettings.h"

#include "dhsim/round/session.hpp"

#include "DhSettings.generated.h"

/** What the player has chosen, kept between games along with Unreal's own graphics settings. */
UCLASS(Config = GameUserSettings, ConfigDoNotCheckDefaults)
class UDhSettings : public UGameUserSettings
{
	GENERATED_BODY()

public:
	static UDhSettings& Get();

	virtual void SetToDefaults() override;

	/** The player's car, with anything odd in the settings file put right. */
	dh::game::Look Look() const;
	void SetLook(const dh::game::Look& Look);

	UPROPERTY(Config)
	FString PlayerName = TEXT("Driver");

	UPROPERTY(Config)
	FLinearColor Paint = FLinearColor(0.6f, 0.1f, 0.07f);

	UPROPERTY(Config)
	int32 Style = 0;

	UPROPERTY(Config)
	int32 Number = 7;

	UPROPERTY(Config)
	bool bManualGearbox = false;

	UPROPERTY(Config)
	FString LastAddress;

	// The host's choices.
	UPROPERTY(Config)
	int32 Contest = 0;

	UPROPERTY(Config)
	int32 Layout = 0;

	UPROPERTY(Config)
	int32 Paving = 0;

	UPROPERTY(Config)
	int32 Bots = 5;
};
