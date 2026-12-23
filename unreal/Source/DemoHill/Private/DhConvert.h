// SPDX-License-Identifier: GPL-3.0-or-later
// Between the simulation's types and Unreal's.
#pragma once

#include "CoreMinimal.h"

#include "dh/damage/crush.hpp"
#include "dhsim/net/messages.hpp"
#include "dhsim/view/units.hpp"

namespace DhConvert
{
	inline FVector Position(const dh::game::Vec3& Metres)
	{
		const dh::game::Vec3 V = dh::game::units::to_unreal(Metres);
		return FVector(V.x, V.y, V.z);
	}
	inline FVector Direction(const dh::game::Vec3& Unit)
	{
		const dh::game::Vec3 V = dh::game::units::direction_to_unreal(Unit);
		return FVector(V.x, V.y, V.z);
	}
	inline FVector Position(const dh::damage::Float3& V)
	{
		return Position(dh::game::Vec3{V.x, V.y, V.z});
	}
	inline FVector Direction(const dh::damage::Float3& V)
	{
		return Direction(dh::game::Vec3{V.x, V.y, V.z});
	}
	inline FQuat Rotation(const dh::game::Quat& Q)
	{
		const dh::game::Quat R = dh::game::units::to_unreal(Q);
		return FQuat(R.x, R.y, R.z, R.w);
	}
	inline FTransform Transform(const dh::game::Transform& T)
	{
		return FTransform(Rotation(T.rotation), Position(T.origin));
	}

	inline FString Text(const std::string& Utf8)
	{
		return FString(UTF8_TO_TCHAR(Utf8.c_str()));
	}
	inline std::string Text(const FString& String)
	{
		return std::string(TCHAR_TO_UTF8(*String));
	}

	inline TArray<uint8> Packet(const dh::game::Bytes& Data)
	{
		return TArray<uint8>(Data.data(), static_cast<int32>(Data.size()));
	}
	inline dh::game::Bytes Packet(const TArray<uint8>& Data)
	{
		return dh::game::Bytes(Data.GetData(), Data.GetData() + Data.Num());
	}
}
