// SPDX-License-Identifier: GPL-3.0-or-later
#include "DhPlayerController.h"

#include "Engine/GameViewportClient.h"
#include "Engine/World.h"

#include "DhConvert.h"
#include "DhGameInstance.h"
#include "DhStage.h"
#include "SDhHud.h"
#include "SDhMenu.h"

ADhPlayerController::ADhPlayerController()
{
	// The camera belongs to the round; there's no pawn to look through.
	bAutoManageActiveCameraTarget = false;
}

void ADhPlayerController::BeginPlay()
{
	Super::BeginPlay();
	if (IsLocalController())
	{
		UGameViewportClient* Viewport = GetWorld()->GetGameViewport();
		SAssignNew(Display, SDhHud).Visibility(EVisibility::Collapsed);
		SAssignNew(Menu, SDhMenu).Session(&UDhGameInstance::Get(*this));
		Viewport->AddViewportWidgetContent(Display.ToSharedRef(), 0);
		Viewport->AddViewportWidgetContent(Menu.ToSharedRef(), 1);
		UDhGameInstance::Get(*this).LocalPlayerArrived(*this);
	}
}

void ADhPlayerController::EndPlay(const EEndPlayReason::Type Reason)
{
	if (UGameViewportClient* Viewport = GetWorld()->GetGameViewport(); Viewport != nullptr && Menu.IsValid())
	{
		Viewport->RemoveViewportWidgetContent(Display.ToSharedRef());
		Viewport->RemoveViewportWidgetContent(Menu.ToSharedRef());
	}
	Menu.Reset();
	Display.Reset();
	Super::EndPlay(Reason);
}

void ADhPlayerController::PlayerTick(float DeltaTime)
{
	Super::PlayerTick(DeltaTime);
	if (ADhStage* Stage = UDhGameInstance::Get(*this).CurrentStage())
	{
		Stage->Control(*this);
	}
}

void ADhPlayerController::ClientReturnToMainMenuWithTextReason_Implementation(const FText& Reason)
{
	UDhGameInstance::Get(*this).SetNotice(Reason.ToString());
	Super::ClientReturnToMainMenuWithTextReason_Implementation(Reason);
}

void ADhPlayerController::ShowMenu(bool bShow)
{
	if (!Menu.IsValid())
	{
		return;
	}
	Menu->SetVisibility(bShow ? EVisibility::Visible : EVisibility::Collapsed);
	Display->SetVisibility(bShow ? EVisibility::Collapsed : EVisibility::HitTestInvisible);
	bShowMouseCursor = bShow;
	if (bShow)
	{
		Menu->Refresh();
		FInputModeUIOnly Mode;
		Mode.SetWidgetToFocus(Menu);
		SetInputMode(Mode);
	}
	else
	{
		SetInputMode(FInputModeGameOnly());
	}
}

void ADhPlayerController::ShowHud(const dh::game::Hud& Hud)
{
	if (Display.IsValid())
	{
		Display->Show(Hud);
	}
}

// --- Packets -------------------------------------------------------------------

void ADhPlayerController::SendToHost(dh::game::Packet Kind, bool bReliable, const dh::game::Bytes& Data)
{
	const uint8 Code = static_cast<uint8>(Kind);
	bReliable ? ServerReliable(Code, DhConvert::Packet(Data)) : ServerUnreliable(Code, DhConvert::Packet(Data));
}

void ADhPlayerController::SendToClient(dh::game::Packet Kind, bool bReliable, const dh::game::Bytes& Data)
{
	const uint8 Code = static_cast<uint8>(Kind);
	bReliable ? ClientReliable(Code, DhConvert::Packet(Data)) : ClientUnreliable(Code, DhConvert::Packet(Data));
}

void ADhPlayerController::Receive(uint8 Kind, const TArray<uint8>& Data)
{
	if (Kind < static_cast<uint8>(dh::game::Packet::Count) && Data.Num() <= static_cast<int32>(dh::game::kMaxPacket))
	{
		UDhGameInstance::Get(*this).Receive(*this, static_cast<dh::game::Packet>(Kind), Data);
	}
}

void ADhPlayerController::ServerReliable_Implementation(uint8 Kind, const TArray<uint8>& Data)
{
	Receive(Kind, Data);
}

void ADhPlayerController::ServerUnreliable_Implementation(uint8 Kind, const TArray<uint8>& Data)
{
	Receive(Kind, Data);
}

void ADhPlayerController::ClientReliable_Implementation(uint8 Kind, const TArray<uint8>& Data)
{
	Receive(Kind, Data);
}

void ADhPlayerController::ClientUnreliable_Implementation(uint8 Kind, const TArray<uint8>& Data)
{
	Receive(Kind, Data);
}
