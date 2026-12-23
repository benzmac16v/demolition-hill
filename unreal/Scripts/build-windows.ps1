# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the port on Windows. Needs Visual Studio 2022 with C++, and Python.
# Usage: $env:UE_ROOT = 'C:\Program Files\Epic Games\UE_5.9'; .\build-windows.ps1 editor|game|package
param([Parameter(Mandatory)][ValidateSet('editor', 'game', 'package')][string]$What)
$ErrorActionPreference = 'Stop'

if (-not $env:UE_ROOT) { throw 'Set UE_ROOT to the folder Unreal Engine 5.9 is in' }
$unreal = Split-Path -Parent $PSScriptRoot
$project = Join-Path $unreal 'DemoHill.uproject'
$batch = Join-Path $env:UE_ROOT 'Engine\Build\BatchFiles'

function Invoke-Checked([string]$Program, [string[]]$Arguments) {
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program failed with exit code $LASTEXITCODE" }
}

# Jolt comes from fetch-jolt.sh, which runs in Git Bash.
Invoke-Checked 'python' @((Join-Path $PSScriptRoot 'make-shims.py'))
switch ($What) {
    'editor' { Invoke-Checked "$batch\Build.bat" @('DemoHillEditor', 'Win64', 'Development', "-project=$project", '-waitmutex') }
    'game' { Invoke-Checked "$batch\Build.bat" @('DemoHill', 'Win64', 'Development', "-project=$project", '-waitmutex') }
    'package' {
        Invoke-Checked "$batch\RunUAT.bat" @('BuildCookRun', "-project=$project", '-platform=Win64', '-clientconfig=Shipping',
            '-build', '-cook', '-stage', '-pak', '-archive', "-archivedirectory=$unreal\Build", '-unattended', '-utf8output')
    }
}
