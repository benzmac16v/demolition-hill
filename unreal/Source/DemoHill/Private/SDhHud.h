// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "CoreMinimal.h"
#include "Widgets/SCompoundWidget.h"

#include "dhsim/view/hud.hpp"

class STextBlock;

/** Draws a dh::game::Hud. */
class SDhHud : public SCompoundWidget
{
public:
	SLATE_BEGIN_ARGS(SDhHud) {}
	SLATE_END_ARGS()

	void Construct(const FArguments& Args);
	void Show(const dh::game::Hud& Hud);

private:
	TSharedRef<SWidget> Label(const std::string dh::game::Hud::* Text, int32 Size);
	TSharedRef<SWidget> Dashboard();

	dh::game::Hud Current;
};
