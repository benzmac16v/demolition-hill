// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "CoreMinimal.h"
#include "Components/SynthComponent.h"

#include <atomic>
#include <memory>

#include "dhsim/view/car_sound.hpp"

#include "DhEngineSound.generated.h"

/** Plays native/core's engine synth. One per vehicle. */
UCLASS()
class UDhEngineSound : public USynthComponent
{
	GENERATED_BODY()

public:
	explicit UDhEngineSound(const FObjectInitializer& Initializer);

	/** Which engine it is. Call before Start(). */
	void SetEngine(const dh::game::EngineSound& Engine);
	/** From the game thread, every frame. Roughness 0..1: how battered it is. */
	void Update(double Rpm, double Throttle, double Roughness);

protected:
	virtual bool Init(int32& SampleRate) override;
	virtual int32 OnGenerateAudio(float* OutAudio, int32 NumSamples) override;

private:
	dh::game::EngineSound Engine;
	std::unique_ptr<dh::EngineSynth> Synth;  // only the audio thread touches it
	std::atomic<double> WantedRpm{0.0};
	std::atomic<double> WantedThrottle{0.0};
	std::atomic<double> WantedRoughness{0.0};
};
