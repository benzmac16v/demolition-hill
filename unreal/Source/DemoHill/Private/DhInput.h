// SPDX-License-Identifier: GPL-3.0-or-later
// The controls: a gamepad first (Steam Deck included), the keyboard as well.
#pragma once

#include "CoreMinimal.h"

#include "dhsim/round/drivers.hpp"

class APlayerController;

enum class EDhButton : uint8
{
	ShiftUp,
	ShiftDown,
	Reset,
	Camera,
	Restart,
	Leave,
	WatchPrevious,
	WatchNext
};

namespace DhInput
{
	/** The pedals and the wheel as they're held now. */
	dh::game::Controls Held(const APlayerController& Player);
	bool WasPressed(const APlayerController& Player, EDhButton Button);
}
