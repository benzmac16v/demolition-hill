// SPDX-License-Identifier: GPL-3.0-or-later
#include "DhGameInstance.h"

#include "Algo/AnyOf.h"
#include "Engine/Engine.h"
#include "Engine/World.h"
#include "GeneralProjectSettings.h"
#include "HAL/PlatformTime.h"
#include "IPAddress.h"
#include "Kismet/GameplayStatics.h"
#include "Misc/CommandLine.h"
#include "Misc/Parse.h"
#include "SocketSubsystem.h"

#include "DhConvert.h"
#include "DhPlayerController.h"
#include "DhSettings.h"
#include "DhStage.h"

namespace
{
	const FName Level(TEXT("/Engine/Maps/Entry"));

	std::string GameVersion()
	{
		return DhConvert::Text(GetDefault<UGeneralProjectSettings>()->ProjectVersion);
	}
}

UDhGameInstance& UDhGameInstance::Get(const UObject& Context)
{
	return *CastChecked<UDhGameInstance>(Context.GetWorld()->GetGameInstance());
}

void UDhGameInstance::Init()
{
	Super::Init();
	Version = GameVersion();
	Roster = dh::game::Roster(Version);
	GEngine->OnNetworkFailure().AddUObject(this, &UDhGameInstance::OnNetworkFailure);
	GEngine->OnTravelFailure().AddUObject(this, &UDhGameInstance::OnTravelFailure);
}

bool UDhGameInstance::IsHost() const
{
	return GetWorld()->GetNetMode() == NM_ListenServer;
}

bool UDhGameInstance::IsClient() const
{
	return GetWorld()->GetNetMode() == NM_Client;
}

ADhPlayerController* UDhGameInstance::LocalPlayer() const
{
	return Cast<ADhPlayerController>(GetFirstLocalPlayerController());
}

void UDhGameInstance::SetNotice(const FString& Text)
{
	Notice = Text;
}

FString UDhGameInstance::TakeNotice()
{
	return MoveTemp(Notice);
}

// --- Menu to game and back -----------------------------------------------------

void UDhGameInstance::ForgetSession()
{
	CloseStage();
	Peers.Empty();
	LastPeer = dh::game::kHostPeer;
	Roster = dh::game::Roster(Version);
	Scores.clear();
	LobbyInfo = {};
}

void UDhGameInstance::Host()
{
	ForgetSession();
	UGameplayStatics::OpenLevel(GetWorld(), Level, true, TEXT("listen"));
}

bool UDhGameInstance::Join(const FString& Address)
{
	const std::optional<dh::game::Endpoint> Endpoint = dh::game::parse_endpoint(DhConvert::Text(Address));
	if (!Endpoint)
	{
		return false;
	}
	ForgetSession();
	LocalPlayer()->ClientTravel(FString::Printf(TEXT("%s:%d"), *DhConvert::Text(Endpoint->host), Endpoint->port), TRAVEL_Absolute);
	return true;
}

void UDhGameInstance::Disconnect()
{
	ForgetSession();
	UGameplayStatics::OpenLevel(GetWorld(), Level, true);
}

void UDhGameInstance::LocalPlayerArrived(ADhPlayerController& Player)
{
	if (IsClient())
	{
		ChoicesChanged();
	}
	else
	{
		const UDhSettings& Settings = UDhSettings::Get();
		Roster.join(dh::game::kHostPeer, DhConvert::Text(Settings.PlayerName), Settings.Look(), Version);
		UpdateLobby();
	}
	Player.ShowMenu(true);
}

void UDhGameInstance::ChoicesChanged()
{
	UDhSettings& Settings = UDhSettings::Get();
	Settings.SaveSettings();
	const std::string Name = DhConvert::Text(Settings.PlayerName);
	if (IsClient())
	{
		LocalPlayer()->SendToHost(dh::game::Packet::Join, true, dh::game::write(dh::game::JoinRequest{Version, Name, Settings.Look()}));
		return;
	}
	Roster.join(dh::game::kHostPeer, Name, Settings.Look(), Version);
	UpdateLobby();
	SendLobby();
}

void UDhGameInstance::UpdateLobby()
{
	const UDhSettings& Settings = UDhSettings::Get();
	LobbyInfo.contest = dh::game::clean_choice<dh::game::Contest>(Settings.Contest);
	LobbyInfo.layout = dh::game::clean_choice<dh::game::Layout>(Settings.Layout, dh::game::kCircuitCount);
	LobbyInfo.paving = dh::game::clean_choice<dh::game::Paving>(Settings.Paving);
	LobbyInfo.bots = FMath::Clamp(Settings.Bots, 0, dh::game::kMaxCars - 1);
	LobbyInfo.players.clear();
	for (const auto& [Peer, Player] : Roster.players())
	{
		LobbyInfo.players.push_back(Player.name);
	}
}

/** To everyone who isn't in the round that's going on: for the others it would end it. */
void UDhGameInstance::SendLobby()
{
	const dh::game::Bytes Data = dh::game::write(LobbyInfo);
	for (const auto& [Peer, Player] : Peers)
	{
		const int32 Id = Peer;
		const bool bPlaying = Stage.IsValid() && Algo::AnyOf(Stage->Match().round().config().cars, [Id](const dh::game::CarSpec& Car) { return Car.human && Car.peer == Id; });
		if (Player.IsValid() && Roster.has(Peer) && !bPlaying)
		{
			Player->SendToClient(dh::game::Packet::Lobby, true, Data);
		}
	}
}

// --- Rounds --------------------------------------------------------------------

void UDhGameInstance::StartRound()
{
	if (IsClient())
	{
		return;
	}
	dh::game::Random Random(FPlatformTime::Cycles64());
	dh::game::RoundConfig Config;
	Config.mode = IsHost() ? dh::game::RoundConfig::Mode::Host : dh::game::RoundConfig::Mode::Offline;
	Config.contest = LobbyInfo.contest;
	Config.layout = LobbyInfo.layout;
	Config.paving = LobbyInfo.paving;
	Config.seed = Random.next();
	Config.round_id = ++RoundId;
	Config.cars = dh::game::entry_list(Roster, LobbyInfo.bots, Random);
	Config.scores = Scores;
	// For measuring: nobody has to be at the wheel.
	Config.autopilot = FParse::Param(FCommandLine::Get(), TEXT("DhAutopilot"));
	for (const auto& [Peer, Player] : Peers)
	{
		if (Player.IsValid() && Roster.has(Peer))
		{
			dh::game::RoundConfig Theirs = Config;
			Theirs.local_peer = Peer;
			Player->SendToClient(dh::game::Packet::Start, true, dh::game::write_start(Theirs));
		}
	}
	OpenStage(MoveTemp(Config));
}

void UDhGameInstance::OpenStage(dh::game::RoundConfig Config)
{
	CloseStage();
	ADhStage* NewStage = GetWorld()->SpawnActor<ADhStage>();
	NewStage->Open(MoveTemp(Config));
	Stage = NewStage;
	LocalPlayer()->ShowMenu(false);
}

void UDhGameInstance::CloseStage()
{
	if (Stage.IsValid())
	{
		Stage->Destroy();
	}
	Stage.Reset();
}

void UDhGameInstance::LeaveRound()
{
	if (IsClient())
	{
		Disconnect();
		return;
	}
	CloseStage();
	if (!IsHost())
	{
		Scores.clear();
	}
	UpdateLobby();
	SendLobby();
	LocalPlayer()->ShowMenu(true);
}

void UDhGameInstance::RecordResult(const dh::game::Round& Round)
{
	Scores = Round.standings();
}

std::vector<std::string> UDhGameInstance::WaitingToJoin(const dh::game::Round& Round) const
{
	std::vector<std::string> Names;
	if (IsHost())
	{
		for (const auto& [Peer, Player] : Roster.players())
		{
			const int Id = Peer;
			if (!Algo::AnyOf(Round.config().cars, [Id](const dh::game::CarSpec& Car) { return Car.human && Car.peer == Id; }))
			{
				Names.push_back(Player.name);
			}
		}
	}
	return Names;
}

// --- Players elsewhere ---------------------------------------------------------

void UDhGameInstance::RemotePlayerArrived(ADhPlayerController& Player)
{
	// Only a connection so far; they're in once their Join has been accepted.
	Player.Peer = ++LastPeer;
	Peers.Add(Player.Peer, &Player);
}

void UDhGameInstance::PlayerLeft(ADhPlayerController& Player)
{
	if (Peers.Remove(Player.Peer) == 0)
	{
		return;
	}
	Roster.leave(Player.Peer);
	if (Stage.IsValid())
	{
		Stage->Match().peer_left(Player.Peer);
	}
	UpdateLobby();
	SendLobby();
}

void UDhGameInstance::Receive(ADhPlayerController& From, dh::game::Packet Kind, const TArray<uint8>& Data)
{
	const dh::game::Bytes Bytes = DhConvert::Packet(Data);
	if (IsHost())
	{
		ReceiveAsHost(From, Kind, Bytes);
	}
	else if (IsClient())
	{
		ReceiveAsClient(Kind, Bytes);
	}
}

void UDhGameInstance::ReceiveAsHost(ADhPlayerController& From, dh::game::Packet Kind, const dh::game::Bytes& Data)
{
	if (Kind == dh::game::Packet::Input)
	{
		if (Stage.IsValid())
		{
			Stage->Match().receive(From.Peer, Kind, Data, FPlatformTime::Seconds() * 1000.0);
		}
		return;
	}
	if (Kind != dh::game::Packet::Join)
	{
		return;
	}
	const std::optional<dh::game::JoinRequest> Request = dh::game::parse_join(Data);
	if (!Request)
	{
		return;
	}
	switch (Roster.join(From.Peer, Request->name, Request->look, Request->version))
	{
	case dh::game::Roster::Refusal::WrongVersion:
		From.ClientReturnToMainMenuWithTextReason(FText::FromString(TEXT("The host runs version ") + DhConvert::Text(Version) + TEXT(" of the game")));
		return;
	case dh::game::Roster::Refusal::Full:
		From.ClientReturnToMainMenuWithTextReason(FText::FromString(TEXT("The game is full")));
		return;
	case dh::game::Roster::Refusal::None:
		break;
	}
	UpdateLobby();
	SendLobby();
}

void UDhGameInstance::ReceiveAsClient(dh::game::Packet Kind, const dh::game::Bytes& Data)
{
	if (Kind == dh::game::Packet::Start)
	{
		if (std::optional<dh::game::RoundConfig> Config = dh::game::parse_start(Data))
		{
			OpenStage(MoveTemp(*Config));
		}
	}
	else if (Kind == dh::game::Packet::Lobby)
	{
		if (const std::optional<dh::game::LobbyInfo> Info = dh::game::parse_lobby(Data))
		{
			LobbyInfo = *Info;
			CloseStage();
			LocalPlayer()->ShowMenu(true);
		}
	}
	else if (Stage.IsValid())
	{
		Stage->Match().receive(dh::game::kHostPeer, Kind, Data, FPlatformTime::Seconds() * 1000.0);
	}
}

void UDhGameInstance::Send(const std::vector<dh::game::Outgoing>& Packets)
{
	for (const dh::game::Outgoing& Packet : Packets)
	{
		if (IsClient())
		{
			LocalPlayer()->SendToHost(Packet.kind, Packet.reliable, Packet.data);
		}
		else if (const TWeakObjectPtr<ADhPlayerController>* Player = Peers.Find(Packet.peer); Player != nullptr && Player->IsValid())
		{
			(*Player)->SendToClient(Packet.kind, Packet.reliable, Packet.data);
		}
	}
}

void UDhGameInstance::OnNetworkFailure(UWorld*, UNetDriver*, ENetworkFailure::Type Type, const FString& Message)
{
	Notice = FString::Printf(TEXT("Disconnected: %s"), Message.IsEmpty() ? ENetworkFailure::ToString(Type) : *Message);
	if (!IsHost())
	{
		ForgetSession();  // Unreal takes us back to the empty level by itself
	}
}

void UDhGameInstance::OnTravelFailure(UWorld*, ETravelFailure::Type Type, const FString& Message)
{
	Notice = FString::Printf(TEXT("Couldn't join: %s"), Message.IsEmpty() ? ETravelFailure::ToString(Type) : *Message);
	if (ADhPlayerController* Player = LocalPlayer())
	{
		Player->ShowMenu(true);
	}
}

std::vector<dh::game::JoinAddress> UDhGameInstance::Addresses() const
{
	// Unreal doesn't tell which network an address belongs to, so all of them
	// go in as one; a VPN is then only recognised by its address range.
	dh::game::NetworkInterface Network;
	TArray<TSharedPtr<FInternetAddr>> Found;
	if (ISocketSubsystem* Sockets = ISocketSubsystem::Get(PLATFORM_SOCKETSUBSYSTEM); Sockets != nullptr && Sockets->GetLocalAdapterAddresses(Found))
	{
		for (const TSharedPtr<FInternetAddr>& Address : Found)
		{
			Network.addresses.push_back(DhConvert::Text(Address->ToString(false)));
		}
	}
	return dh::game::pick_join_addresses({Network});
}
