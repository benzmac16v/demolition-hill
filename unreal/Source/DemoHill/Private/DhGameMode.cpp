// SPDX-License-Identifier: GPL-3.0-or-later
#include "DhGameMode.h"

#include "DhGameInstance.h"
#include "DhPlayerController.h"

ADhGameMode::ADhGameMode()
{
	PlayerControllerClass = ADhPlayerController::StaticClass();
	DefaultPawnClass = nullptr;  // cars are the simulation's, not pawns
	HUDClass = nullptr;
}

void ADhGameMode::PostLogin(APlayerController* NewPlayer)
{
	Super::PostLogin(NewPlayer);
	ADhPlayerController* Player = Cast<ADhPlayerController>(NewPlayer);
	if (Player != nullptr && !Player->IsLocalController())
	{
		UDhGameInstance::Get(*this).RemotePlayerArrived(*Player);
	}
}

void ADhGameMode::Logout(AController* Exiting)
{
	if (ADhPlayerController* Player = Cast<ADhPlayerController>(Exiting))
	{
		UDhGameInstance::Get(*this).PlayerLeft(*Player);
	}
	Super::Logout(Exiting);
}
