// SPDX-License-Identifier: GPL-3.0-or-later
#include "DhEngineSound.h"

UDhEngineSound::UDhEngineSound(const FObjectInitializer& Initializer) : Super(Initializer)
{
	NumChannels = 1;
}

void UDhEngineSound::SetEngine(const dh::game::EngineSound& InEngine)
{
	Engine = InEngine;
}

void UDhEngineSound::Update(double Rpm, double Throttle, double Roughness)
{
	WantedRpm = Rpm * Engine.gearing;
	WantedThrottle = Throttle;
	WantedRoughness = Roughness;
}

bool UDhEngineSound::Init(int32& SampleRate)
{
	NumChannels = 1;
	Synth = std::make_unique<dh::EngineSynth>(Engine.voice, SampleRate);
	return true;
}

int32 UDhEngineSound::OnGenerateAudio(float* OutAudio, int32 NumSamples)
{
	Synth->set_rpm(WantedRpm);
	Synth->set_throttle(WantedThrottle);
	Synth->set_roughness(WantedRoughness);
	Synth->render(OutAudio, NumSamples);
	return NumSamples;
}
