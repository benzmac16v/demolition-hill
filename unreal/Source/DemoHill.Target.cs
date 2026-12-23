// SPDX-License-Identifier: GPL-3.0-or-later
using UnrealBuildTool;

public class DemoHillTarget : TargetRules
{
	public DemoHillTarget(TargetInfo Target) : base(Target)
	{
		Type = TargetType.Game;
		DefaultBuildSettings = BuildSettingsVersion.Latest;
		IncludeOrderVersion = EngineIncludeOrderVersion.Latest;
		ExtraModuleNames.Add("DemoHill");
	}
}
