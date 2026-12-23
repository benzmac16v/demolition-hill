#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs import_assets.py in the Unreal editor, without a window.
# Usage: UE_ROOT=~/UnrealEngine-5.9 import-assets.sh
set -euo pipefail

: "${UE_ROOT:?set UE_ROOT to the folder Unreal Engine 5.9 is in}"
unreal="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
"$UE_ROOT/Engine/Binaries/Linux/UnrealEditor-Cmd" "$unreal/DemoHill.uproject" \
    -run=pythonscript -script="$unreal/Scripts/import_assets.py" -unattended -nullrhi -stdout
