// SPDX-License-Identifier: GPL-3.0-or-later
using UnrealBuildTool;

public class DemoHillEditorTarget : TargetRules
{
	public DemoHillEditorTarget(TargetInfo Target) : base(Target)
	{
		Type = TargetType.Editor;
		DefaultBuildSettings = BuildSettingsVersion.Latest;
		IncludeOrderVersion = EngineIncludeOrderVersion.Latest;
		ExtraModuleNames.Add("DemoHill");
	}
}
