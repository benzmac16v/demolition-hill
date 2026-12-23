// SPDX-License-Identifier: GPL-3.0-or-later
#include "DhInput.h"

#include "GameFramework/PlayerController.h"
#include "InputCoreTypes.h"

namespace
{
	constexpr double StickDeadZone = 0.15;
	constexpr double TriggerDeadZone = 0.05;

	double PastDeadZone(double Value, double Zone)
	{
		const double Size = FMath::Abs(Value);
		return Size <= Zone ? 0.0 : FMath::Sign(Value) * (Size - Zone) / (1.0 - Zone);
	}

	bool IsDown(const APlayerController& Player, std::initializer_list<FKey> Keys)
	{
		for (const FKey& Key : Keys)
		{
			if (Player.IsInputKeyDown(Key))
			{
				return true;
			}
		}
		return false;
	}

	TArray<FKey> KeysFor(EDhButton Button)
	{
		switch (Button)
		{
		case EDhButton::ShiftUp: return {EKeys::E, EKeys::Gamepad_RightShoulder};
		case EDhButton::ShiftDown: return {EKeys::Q, EKeys::Gamepad_LeftShoulder};
		case EDhButton::Reset: return {EKeys::R, EKeys::Gamepad_FaceButton_Top};
		case EDhButton::Camera: return {EKeys::C, EKeys::Gamepad_Special_Left};
		case EDhButton::Restart: return {EKeys::Enter, EKeys::Gamepad_FaceButton_Left};
		case EDhButton::Leave: return {EKeys::Escape, EKeys::Gamepad_Special_Right};
		case EDhButton::WatchPrevious: return {EKeys::A, EKeys::Left, EKeys::Gamepad_DPad_Left, EKeys::Gamepad_LeftStick_Left};
		case EDhButton::WatchNext: return {EKeys::D, EKeys::Right, EKeys::Gamepad_DPad_Right, EKeys::Gamepad_LeftStick_Right};
		}
		return {};
	}
}

dh::game::Controls DhInput::Held(const APlayerController& Player)
{
	dh::game::Controls Controls;
	Controls.throttle = IsDown(Player, {EKeys::W, EKeys::Up})
		? 1.0 : PastDeadZone(Player.GetInputAnalogKeyState(EKeys::Gamepad_RightTriggerAxis), TriggerDeadZone);
	Controls.brake = IsDown(Player, {EKeys::S, EKeys::Down})
		? 1.0 : PastDeadZone(Player.GetInputAnalogKeyState(EKeys::Gamepad_LeftTriggerAxis), TriggerDeadZone);
	const double Keys = (IsDown(Player, {EKeys::D, EKeys::Right}) ? 1.0 : 0.0) - (IsDown(Player, {EKeys::A, EKeys::Left}) ? 1.0 : 0.0);
	Controls.steer = Keys != 0.0 ? Keys : PastDeadZone(Player.GetInputAnalogKeyState(EKeys::Gamepad_LeftX), StickDeadZone);
	Controls.handbrake = IsDown(Player, {EKeys::SpaceBar, EKeys::Gamepad_FaceButton_Bottom});
	return Controls;
}

bool DhInput::WasPressed(const APlayerController& Player, EDhButton Button)
{
	for (const FKey& Key : KeysFor(Button))
	{
		if (Player.WasInputKeyJustPressed(Key))
		{
			return true;
		}
	}
	return false;
}
