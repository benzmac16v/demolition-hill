// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "CoreMinimal.h"
#include "GameFramework/PlayerController.h"

#include "dhsim/net/messages.hpp"
#include "dhsim/view/hud.hpp"

#include "DhPlayerController.generated.h"

class SDhHud;
class SDhMenu;

/** A player's connection, and for the one at this machine the buttons and the screen. */
UCLASS()
class ADhPlayerController : public APlayerController
{
	GENERATED_BODY()

public:
	ADhPlayerController();

	virtual void BeginPlay() override;
	virtual void EndPlay(const EEndPlayReason::Type Reason) override;
	virtual void PlayerTick(float DeltaTime) override;
	/** The host won't have us. */
	virtual void ClientReturnToMainMenuWithTextReason_Implementation(const FText& Reason) override;

	/** The menu, or the round behind it. */
	void ShowMenu(bool bShow);
	void ShowHud(const dh::game::Hud& Hud);

	void SendToHost(dh::game::Packet Kind, bool bReliable, const dh::game::Bytes& Data);
	void SendToClient(dh::game::Packet Kind, bool bReliable, const dh::game::Bytes& Data);

	/** On the host: the number the simulation knows this player by. */
	int32 Peer = 0;

private:
	// The simulation's packets, whatever they are. What's in them is checked
	// by dh::game's parsers.
	UFUNCTION(Server, Reliable)
	void ServerReliable(uint8 Kind, const TArray<uint8>& Data);
	UFUNCTION(Server, Unreliable)
	void ServerUnreliable(uint8 Kind, const TArray<uint8>& Data);
	UFUNCTION(Client, Reliable)
	void ClientReliable(uint8 Kind, const TArray<uint8>& Data);
	UFUNCTION(Client, Unreliable)
	void ClientUnreliable(uint8 Kind, const TArray<uint8>& Data);

	void Receive(uint8 Kind, const TArray<uint8>& Data);

	TSharedPtr<SDhMenu> Menu;
	TSharedPtr<SDhHud> Display;
};
