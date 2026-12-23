#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the port on Linux.
# Usage: UE_ROOT=~/UnrealEngine-5.9 build-linux.sh editor|game|package
#   editor   what the Unreal editor needs to open the project
#   game     the game on its own, without its assets (a quick compile check)
#   package  a game to give to people, in unreal/Build/Linux
set -euo pipefail

: "${UE_ROOT:?set UE_ROOT to the folder Unreal Engine 5.9 is in}"
unreal="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
project="$unreal/DemoHill.uproject"
batch="$UE_ROOT/Engine/Build/BatchFiles"
"$unreal/Scripts/make-shims.py"

case "${1:-}" in
editor) "$batch/Linux/Build.sh" DemoHillEditor Linux Development -project="$project" -waitmutex ;;
game) "$batch/Linux/Build.sh" DemoHill Linux Development -project="$project" -waitmutex ;;
package)
    "$batch/RunUAT.sh" BuildCookRun -project="$project" -platform=Linux -clientconfig=Shipping \
        -build -cook -stage -pak -archive -archivedirectory="$unreal/Build" -unattended -utf8output
    ;;
*)
    echo "usage: UE_ROOT=... build-linux.sh editor|game|package" >&2
    exit 2
    ;;
esac
