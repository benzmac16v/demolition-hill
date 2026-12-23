// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "CoreMinimal.h"
#include "Engine/EngineTypes.h"
#include "Engine/GameInstance.h"
#include "Engine/NetDriver.h"

#include "dhsim/match.hpp"
#include "dhsim/net/join_address.hpp"
#include "dhsim/net/messages.hpp"
#include "dhsim/round/session.hpp"

#include "DhGameInstance.generated.h"

class ADhPlayerController;
class ADhStage;

/**
 * The game around the rounds: who is playing, the points, and the way from
 * the menu to a round and back. The menu, the lobby and the rounds all happen
 * in one empty level, so players stay connected from round to round.
 */
UCLASS()
class UDhGameInstance : public UGameInstance
{
	GENERATED_BODY()

public:
	static UDhGameInstance& Get(const UObject& Context);

	virtual void Init() override;

	// --- From the menu ---
	void Host();
	/** False if that can't be an address. */
	bool Join(const FString& Address);
	/** Offline or as the host: a new round with everyone who is here. */
	void StartRound();
	/** The host takes everyone to the lobby; others go back to their own menu. */
	void LeaveRound();
	void Disconnect();
	/** The player's name, car or, for the host, the next round has changed. */
	void ChoicesChanged();

	bool IsHost() const;
	bool IsClient() const;
	bool IsInRound() const { return Stage.IsValid(); }
	/** Who is here and what comes next, as the lobby shows it. */
	const dh::game::LobbyInfo& Lobby() const { return LobbyInfo; }
	/** Where friends can reach a game hosted here. */
	std::vector<dh::game::JoinAddress> Addresses() const;
	/** Something to tell the player in the menu. */
	void SetNotice(const FString& Text);
	/** The last of those, once. */
	FString TakeNotice();

	// --- From the player controllers ---
	/** The person at this machine has arrived in the level. */
	void LocalPlayerArrived(ADhPlayerController& Player);
	void RemotePlayerArrived(ADhPlayerController& Player);
	void PlayerLeft(ADhPlayerController& Player);
	void Receive(ADhPlayerController& From, dh::game::Packet Kind, const TArray<uint8>& Data);

	// --- From the round ---
	void Send(const std::vector<dh::game::Outgoing>& Packets);
	void RecordResult(const dh::game::Round& Round);
	std::vector<std::string> WaitingToJoin(const dh::game::Round& Round) const;
	ADhStage* CurrentStage() const { return Stage.Get(); }

private:
	void ReceiveAsHost(ADhPlayerController& From, dh::game::Packet Kind, const dh::game::Bytes& Data);
	void ReceiveAsClient(dh::game::Packet Kind, const dh::game::Bytes& Data);
	void OpenStage(dh::game::RoundConfig Config);
	void CloseStage();
	void SendLobby();
	void UpdateLobby();
	void ForgetSession();
	ADhPlayerController* LocalPlayer() const;

	void OnNetworkFailure(UWorld* World, UNetDriver* Driver, ENetworkFailure::Type Type, const FString& Message);
	void OnTravelFailure(UWorld* World, ETravelFailure::Type Type, const FString& Message);

	UPROPERTY()
	TWeakObjectPtr<ADhStage> Stage;

	/** Host: the players elsewhere, by the number the simulation knows them by. */
	TMap<int32, TWeakObjectPtr<ADhPlayerController>> Peers;
	int32 LastPeer = dh::game::kHostPeer;

	std::string Version;
	dh::game::Roster Roster{std::string()};
	dh::game::Scores Scores;
	dh::game::LobbyInfo LobbyInfo;
	std::uint8_t RoundId = 0;
	FString Notice;
};
