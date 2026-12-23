// SPDX-License-Identifier: GPL-3.0-or-later
#include "SDhHud.h"

#include "Styling/CoreStyle.h"
#include "Widgets/Layout/SBox.h"
#include "Widgets/Notifications/SProgressBar.h"
#include "Widgets/SBoxPanel.h"
#include "Widgets/SOverlay.h"
#include "Widgets/Text/STextBlock.h"

#include "DhConvert.h"

namespace
{
	constexpr float Margin = 24.0f;
	constexpr double HighestRpm = 5000.0;

	FSlateFontInfo Font(int32 Size)
	{
		FSlateFontInfo Info = FCoreStyle::GetDefaultFontStyle("Bold", Size);
		Info.OutlineSettings.OutlineSize = FMath::Max(1, Size / 12);
		return Info;
	}

	FLinearColor HealthColor(double Health)
	{
		return Health < 30.0 ? FLinearColor(1.0f, 0.05f, 0.03f) : Health < 65.0 ? FLinearColor(1.0f, 0.6f, 0.07f) : FLinearColor(0.32f, 1.0f, 0.32f);
	}
}

/** A line of the display that keeps itself up to date and takes no room while it's empty. */
TSharedRef<SWidget> SDhHud::Label(const std::string dh::game::Hud::* Text, int32 Size)
{
	return SNew(STextBlock)
		.Font(Font(Size))
		.Justification(ETextJustify::Center)
		.Text_Lambda([this, Text] { return FText::FromString(DhConvert::Text(Current.*Text)); })
		.Visibility_Lambda([this, Text] { return (Current.*Text).empty() ? EVisibility::Collapsed : EVisibility::HitTestInvisible; });
}

void SDhHud::Construct(const FArguments&)
{
	ChildSlot
	[
		SNew(SOverlay)
		+ SOverlay::Slot().HAlign(HAlign_Center).VAlign(VAlign_Top).Padding(Margin)
		[
			SNew(SVerticalBox)
			+ SVerticalBox::Slot().AutoHeight().HAlign(HAlign_Center) [ Label(&dh::game::Hud::status, 26) ]
			+ SVerticalBox::Slot().AutoHeight().HAlign(HAlign_Center)
			[
				SNew(SBox).WidthOverride(320.0f).HeightOverride(16.0f)
				.Visibility_Lambda([this] { return Current.meter ? EVisibility::HitTestInvisible : EVisibility::Collapsed; })
				[
					SNew(SProgressBar).Percent_Lambda([this] { return TOptional<float>(static_cast<float>(Current.meter.value_or(0.0))); })
				]
			]
			+ SVerticalBox::Slot().AutoHeight().HAlign(HAlign_Center) [ Label(&dh::game::Hud::leaders, 16) ]
		]
		+ SOverlay::Slot().HAlign(HAlign_Left).VAlign(VAlign_Top).Padding(Margin) [ Label(&dh::game::Hud::corner, 14) ]
		+ SOverlay::Slot().HAlign(HAlign_Center).VAlign(VAlign_Center)
		[
			SNew(STextBlock)
			.Font_Lambda([this] { return Font(Current.center_is_big ? 72 : 36); })
			.Text_Lambda([this] { return FText::FromString(DhConvert::Text(Current.center)); })
		]
		+ SOverlay::Slot().HAlign(HAlign_Center).VAlign(VAlign_Center) [ Label(&dh::game::Hud::banner, 30) ]
		+ SOverlay::Slot().HAlign(HAlign_Fill).VAlign(VAlign_Bottom).Padding(Margin) [ Dashboard() ]
	];
}

TSharedRef<SWidget> SDhHud::Dashboard()
{
	TSharedRef<SVerticalBox> Parts = SNew(SVerticalBox);
	for (size_t i = 0; i < Current.parts.size(); ++i)
	{
		Parts->AddSlot().AutoHeight()
		[
			SNew(SHorizontalBox)
			+ SHorizontalBox::Slot().AutoWidth()
			[
				SNew(SBox).WidthOverride(90.0f)
				[
					SNew(STextBlock).Font(Font(10)).Text_Lambda([this, i] { return FText::FromString(UTF8_TO_TCHAR(Current.parts[i].name != nullptr ? Current.parts[i].name : "")); })
				]
			]
			+ SHorizontalBox::Slot().AutoWidth()
			[
				SNew(SBox).WidthOverride(100.0f).HeightOverride(14.0f)
				[
					SNew(SProgressBar)
					.Percent_Lambda([this, i] { return TOptional<float>(static_cast<float>(Current.parts[i].health / 100.0)); })
					.FillColorAndOpacity_Lambda([this, i] { return FSlateColor(HealthColor(Current.parts[i].health)); })
				]
			]
		];
	}
	return SNew(SHorizontalBox)
		+ SHorizontalBox::Slot().AutoWidth().VAlign(VAlign_Bottom) [ Parts ]
		+ SHorizontalBox::Slot().FillWidth(1.0f)
		+ SHorizontalBox::Slot().AutoWidth().VAlign(VAlign_Bottom)
		[
			SNew(SVerticalBox)
			+ SVerticalBox::Slot().AutoHeight().HAlign(HAlign_Right) [ Label(&dh::game::Hud::lap, 16) ]
			+ SVerticalBox::Slot().AutoHeight().HAlign(HAlign_Right)
			[
				SNew(STextBlock).Font(Font(32)).Text_Lambda([this]
				{
					return FText::FromString(FString::Printf(TEXT("%s   %d mph"), *DhConvert::Text(Current.gear), Current.speed_mph));
				})
			]
			+ SVerticalBox::Slot().AutoHeight()
			[
				SNew(SBox).WidthOverride(260.0f).HeightOverride(12.0f)
				[
					SNew(SProgressBar)
					.Percent_Lambda([this] { return TOptional<float>(static_cast<float>(Current.rpm / HighestRpm)); })
					.FillColorAndOpacity_Lambda([this] { return FSlateColor(Current.shift_up ? FLinearColor(1.0f, 0.1f, 0.05f) : FLinearColor::White); })
				]
			]
		];
}

void SDhHud::Show(const dh::game::Hud& Hud)
{
	Current = Hud;
}
