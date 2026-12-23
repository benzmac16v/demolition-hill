// SPDX-License-Identifier: GPL-3.0-or-later
using System.IO;
using UnrealBuildTool;

public class DemoHill : ModuleRules
{
	public DemoHill(ReadOnlyTargetRules Target) : base(Target)
	{
		// native/core, unreal/Sim and Jolt are compiled into this module, by
		// the one-line files in Private/Native. They know nothing of Unreal:
		// no shared headers and no merged files, or Unreal's macros (check,
		// PI, TEXT...) would get into them.
		PCHUsage = PCHUsageMode.NoPCHs;
		bUseUnity = false;
		CppStandard = CppStandardVersion.Cpp20;
		// Packets are checked for NaN and infinity, which "fast" floating
		// point lets the compiler assume away.
		FPSemantics = FPSemanticsMode.Precise;

		string Unreal = Path.GetFullPath(Path.Combine(ModuleDirectory, "..", ".."));
		string Jolt = Path.Combine(Unreal, "ThirdParty", "JoltPhysics");
		if (!Directory.Exists(Path.Combine(Jolt, "Jolt")) || !Directory.Exists(Path.Combine(ModuleDirectory, "Private", "Native")))
		{
			throw new BuildException("Run unreal/Scripts/fetch-jolt.sh and unreal/Scripts/make-shims.py first.");
		}
		PrivateIncludePaths.Add(Path.Combine(Unreal, "Sim", "include"));
		PrivateIncludePaths.Add(Path.Combine(Unreal, "..", "native", "core", "include"));
		PublicSystemIncludePaths.Add(Jolt);

		PrivateDependencyModuleNames.AddRange(new string[]
		{
			"Core", "CoreUObject", "Engine", "EngineSettings", "InputCore", "Slate", "SlateCore",
			"ProceduralMeshComponent", "AudioMixer", "Sockets"
		});
	}
}
