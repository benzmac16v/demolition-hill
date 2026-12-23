// SPDX-License-Identifier: GPL-3.0-or-later
#include "DhSettings.h"

#include "Engine/Engine.h"

UDhSettings& UDhSettings::Get()
{
	return *CastChecked<UDhSettings>(GEngine->GetGameUserSettings());
}

void UDhSettings::SetToDefaults()
{
	Super::SetToDefaults();
	SetVSyncEnabled(false);
	SetFrameRateLimit(0.0f);
}

dh::game::Look UDhSettings::Look() const
{
	return dh::game::clean_look({{Paint.R, Paint.G, Paint.B}, Style, Number});
}

void UDhSettings::SetLook(const dh::game::Look& Look)
{
	Paint = FLinearColor(Look.paint.r, Look.paint.g, Look.paint.b);
	Style = Look.style;
	Number = Look.number;
}
