// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/GameModeBase.h"

#include "DhGameMode.generated.h"

/** Lets players in and out. The rules are in the simulation, not here. */
UCLASS()
class ADhGameMode : public AGameModeBase
{
	GENERATED_BODY()

public:
	ADhGameMode();

	virtual void PostLogin(APlayerController* NewPlayer) override;
	virtual void Logout(AController* Exiting) override;
};
