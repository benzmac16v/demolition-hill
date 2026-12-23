// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "CoreMinimal.h"
#include "Input/Reply.h"
#include "Widgets/SCompoundWidget.h"

#include <vector>

#include "dhsim/net/join_address.hpp"

class SButton;
class UDhGameInstance;

/** The menu, which is also the lobby. Every button works with a gamepad. */
class SDhMenu : public SCompoundWidget
{
public:
	SLATE_BEGIN_ARGS(SDhMenu) : _Session(nullptr) {}
		SLATE_ARGUMENT(UDhGameInstance*, Session)
	SLATE_END_ARGS()

	void Construct(const FArguments& Args);
	/** Builds it again: which buttons there are depends on whether we're alone, host or guest. */
	void Refresh();

	virtual bool SupportsKeyboardFocus() const override { return true; }
	virtual FReply OnFocusReceived(const FGeometry& Geometry, const FFocusEvent& Event) override;

private:
	TSharedRef<SWidget> Button(TFunction<FText()> Text, TFunction<void()> Press);
	/** A button that goes to the next of some choices each time it's pressed. */
	TSharedRef<SWidget> Choice(const TCHAR* Label, int32& Value, TArray<FString> Names);
	TSharedRef<SWidget> Car();
	TSharedRef<SWidget> Round();
	TSharedRef<SWidget> Connection();
	FText Status() const;

	TWeakObjectPtr<UDhGameInstance> Session;
	TSharedPtr<SButton> First;
	FString Notice;
	/** Asked for once a visit to the menu: that goes through all network adapters. */
	std::vector<dh::game::JoinAddress> Addresses;
};
