// SPDX-License-Identifier: GPL-3.0-or-later
#include "SDhMenu.h"

#include "Engine/World.h"
#include "Kismet/KismetSystemLibrary.h"
#include "Styling/CoreStyle.h"
#include "Widgets/Colors/SColorBlock.h"
#include "Widgets/Input/SButton.h"
#include "Widgets/Input/SEditableTextBox.h"
#include "Widgets/Input/SSlider.h"
#include "Widgets/Layout/SBorder.h"
#include "Widgets/Layout/SBox.h"
#include "Widgets/SBoxPanel.h"
#include "Widgets/Text/STextBlock.h"

#include "DhConvert.h"
#include "DhGameInstance.h"
#include "DhSettings.h"

namespace
{
	const TArray<FString> Contests{TEXT("King of the hill"), TEXT("Race"), TEXT("Demolition derby")};
	const TArray<FString> Layouts{TEXT("Oval"), TEXT("Figure 8"), TEXT("Road course")};
	const TArray<FString> Pavings{TEXT("Dirt"), TEXT("Paved"), TEXT("Snow")};
	const TArray<FString> Styles{TEXT("Sedan"), TEXT("Coupe"), TEXT("Wagon"), TEXT("Hatch"), TEXT("Van"), TEXT("Muscle")};
	const TArray<FString> OffOn{TEXT("off"), TEXT("on")};
	constexpr int32 HdrNits = 1000;

	FSlateFontInfo Font(int32 Size)
	{
		return FCoreStyle::GetDefaultFontStyle("Bold", Size);
	}

	TSharedRef<SWidget> Heading(const TCHAR* Text)
	{
		return SNew(STextBlock).Font(Font(16)).Text(FText::FromString(Text));
	}

	TArray<FString> Numbers(int32 Count)
	{
		TArray<FString> Out;
		for (int32 i = 0; i < Count; ++i)
		{
			Out.Add(FString::FromInt(i));
		}
		return Out;
	}
}

void SDhMenu::Construct(const FArguments& Args)
{
	Session = Args._Session;
	Refresh();
}

FReply SDhMenu::OnFocusReceived(const FGeometry&, const FFocusEvent& Event)
{
	// Straight on to the first button, so a gamepad has somewhere to start.
	return First.IsValid() ? FReply::Handled().SetUserFocus(First.ToSharedRef(), Event.GetCause()) : FReply::Handled();
}

TSharedRef<SWidget> SDhMenu::Button(TFunction<FText()> Text, TFunction<void()> Press)
{
	TSharedPtr<SButton> Made;
	SAssignNew(Made, SButton)
		.HAlign(HAlign_Center)
		.OnClicked_Lambda([Press] { Press(); return FReply::Handled(); })
		[
			SNew(STextBlock).Font(Font(14)).Text_Lambda([Text] { return Text(); })
		];
	if (!First.IsValid())
	{
		First = Made;
	}
	return Made.ToSharedRef();
}

TSharedRef<SWidget> SDhMenu::Choice(const TCHAR* Label, int32& Value, TArray<FString> Names)
{
	// The values live in UDhSettings, which outlives the menu.
	int32* Chosen = &Value;
	const FString Prefix = FString(Label) + TEXT(": ");
	return Button(
		[Chosen, Prefix, Names] { return FText::FromString(Prefix + (Names.IsValidIndex(*Chosen) ? Names[*Chosen] : Names[0])); },
		[this, Chosen, Count = Names.Num()]
		{
			*Chosen = (*Chosen + 1) % Count;
			Session->ChoicesChanged();
		});
}

void SDhMenu::Refresh()
{
	First.Reset();
	const FString NewNotice = Session->TakeNotice();
	if (!NewNotice.IsEmpty())
	{
		Notice = NewNotice;
	}
	Addresses = Session->Addresses();
	const bool bGuest = Session->IsClient();
	TSharedRef<SVerticalBox> Column = SNew(SVerticalBox);
	const auto Add = [&Column](TSharedRef<SWidget> Widget) { Column->AddSlot().AutoHeight().Padding(0.0f, 4.0f) [ Widget ]; };
	Add(SNew(STextBlock).Font(Font(40)).Text(FText::FromString(TEXT("DEMO HILL"))));
	Add(SNew(STextBlock).Font(Font(12)).AutoWrapText(true).Text_Lambda([this] { return Status(); }));
	if (!bGuest)
	{
		Add(Round());
	}
	Add(Connection());
	Add(Car());
	Add(Button([] { return FText::FromString(TEXT("Quit")); }, [this] { UKismetSystemLibrary::QuitGame(Session.Get(), nullptr, EQuitPreference::Quit, false); }));

	ChildSlot.HAlign(HAlign_Center).VAlign(VAlign_Center)
	[
		SNew(SBorder).Padding(24.0f) [ SNew(SBox).WidthOverride(460.0f) [ Column ] ]
	];
}

/** What's going on: who is here, where to join, what went wrong. */
FText SDhMenu::Status() const
{
	FString Text = Notice;
	const auto Line = [&Text](const FString& More) { Text += (Text.IsEmpty() ? TEXT("") : TEXT("\n")) + More; };
	const dh::game::LobbyInfo& Lobby = Session->Lobby();
	if (Session->IsHost())
	{
		for (const dh::game::JoinAddress& Address : Addresses)
		{
			Line(TEXT("Friends can join at ") + DhConvert::Text(dh::game::to_type(Address.address, static_cast<std::uint16_t>(Session->GetWorld()->URL.Port))) + (Address.vpn ? TEXT(" (VPN)") : TEXT("")));
		}
	}
	else if (Session->IsClient())
	{
		Line(Lobby.players.empty() ? TEXT("Waiting for the host to let you in...") : TEXT("Waiting for the host to start: ") + Contests[static_cast<int32>(Lobby.contest)]
			+ TEXT(", ") + Layouts[static_cast<int32>(Lobby.layout)] + TEXT(", ") + Pavings[static_cast<int32>(Lobby.paving)]);
	}
	if (Session->IsHost() || Session->IsClient())
	{
		for (const std::string& Player : Lobby.players)
		{
			Line(TEXT("- ") + DhConvert::Text(Player));
		}
	}
	return FText::FromString(Text);
}

TSharedRef<SWidget> SDhMenu::Round()
{
	UDhSettings& Settings = UDhSettings::Get();
	return SNew(SVerticalBox)
		+ SVerticalBox::Slot().AutoHeight() [ Button([] { return FText::FromString(TEXT("Start")); }, [this] { Session->StartRound(); }) ]
		+ SVerticalBox::Slot().AutoHeight() [ Choice(TEXT("Event"), Settings.Contest, Contests) ]
		+ SVerticalBox::Slot().AutoHeight() [ Choice(TEXT("Track"), Settings.Layout, Layouts) ]
		+ SVerticalBox::Slot().AutoHeight() [ Choice(TEXT("Surface"), Settings.Paving, Pavings) ]
		+ SVerticalBox::Slot().AutoHeight() [ Choice(TEXT("Bots"), Settings.Bots, Numbers(dh::game::kMaxCars)) ];
}

TSharedRef<SWidget> SDhMenu::Connection()
{
	if (Session->IsHost() || Session->IsClient())
	{
		return Button([] { return FText::FromString(TEXT("Disconnect")); }, [this] { Session->Disconnect(); });
	}
	UDhSettings& Settings = UDhSettings::Get();
	return SNew(SVerticalBox)
		+ SVerticalBox::Slot().AutoHeight() [ Heading(TEXT("Play with friends")) ]
		+ SVerticalBox::Slot().AutoHeight() [ Button([] { return FText::FromString(TEXT("Host a game")); }, [this] { Session->Host(); }) ]
		+ SVerticalBox::Slot().AutoHeight()
		[
			SNew(SEditableTextBox).HintText(FText::FromString(TEXT("Address of the host")))
			.Text(FText::FromString(Settings.LastAddress))
			.OnTextChanged_Lambda([&Settings](const FText& Text) { Settings.LastAddress = Text.ToString(); })
		]
		+ SVerticalBox::Slot().AutoHeight()
		[
			Button([] { return FText::FromString(TEXT("Join")); }, [this, &Settings]
			{
				Settings.SaveSettings();
				Notice = Session->Join(Settings.LastAddress) ? TEXT("Joining...") : TEXT("That isn't an address. Try something like 192.168.1.20.");
			})
		];
}

TSharedRef<SWidget> SDhMenu::Car()
{
	UDhSettings& Settings = UDhSettings::Get();
	const auto Channel = [this, &Settings](float FLinearColor::* Part)
	{
		return SNew(SSlider)
			.Value_Lambda([&Settings, Part] { return Settings.Paint.*Part; })
			.OnValueChanged_Lambda([&Settings, Part](float Value) { Settings.Paint.*Part = Value; })
			.OnMouseCaptureEnd_Lambda([this] { Session->ChoicesChanged(); })
			.OnControllerCaptureEnd_Lambda([this] { Session->ChoicesChanged(); });
	};
	TSharedRef<SVerticalBox> Column = SNew(SVerticalBox)
		+ SVerticalBox::Slot().AutoHeight() [ Heading(TEXT("Your car")) ]
		+ SVerticalBox::Slot().AutoHeight()
		[
			SNew(SEditableTextBox).HintText(FText::FromString(TEXT("Your name")))
			.Text(FText::FromString(Settings.PlayerName))
			.OnTextCommitted_Lambda([this, &Settings](const FText& Text, ETextCommit::Type)
			{
				Settings.PlayerName = DhConvert::Text(dh::game::clean_name(DhConvert::Text(Text.ToString())));
				Session->ChoicesChanged();
			})
		]
		+ SVerticalBox::Slot().AutoHeight() [ Choice(TEXT("Body"), Settings.Style, Styles) ]
		+ SVerticalBox::Slot().AutoHeight() [ Choice(TEXT("Number"), Settings.Number, Numbers(dh::game::kMaxNumber + 1)) ]
		+ SVerticalBox::Slot().AutoHeight() [ Channel(&FLinearColor::R) ]
		+ SVerticalBox::Slot().AutoHeight() [ Channel(&FLinearColor::G) ]
		+ SVerticalBox::Slot().AutoHeight() [ Channel(&FLinearColor::B) ]
		+ SVerticalBox::Slot().AutoHeight() [ SNew(SColorBlock).Color_Lambda([&Settings] { return Settings.Paint; }).Size(FVector2D(420.0, 16.0)) ]
		+ SVerticalBox::Slot().AutoHeight()
		[
			Button([&Settings] { return FText::FromString(TEXT("Manual gearbox: ") + OffOn[Settings.bManualGearbox ? 1 : 0]); }, [this, &Settings]
			{
				Settings.bManualGearbox = !Settings.bManualGearbox;
				Session->ChoicesChanged();
			})
		];
	if (Settings.SupportsHDRDisplayOutput())
	{
		Column->AddSlot().AutoHeight()
		[
			Button([&Settings] { return FText::FromString(TEXT("HDR: ") + OffOn[Settings.IsHDREnabled() ? 1 : 0]); }, [&Settings]
			{
				Settings.EnableHDRDisplayOutput(!Settings.IsHDREnabled(), HdrNits);
				Settings.SaveSettings();
			})
		];
	}
	return Column;
}
