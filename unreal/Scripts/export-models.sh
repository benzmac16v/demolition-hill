#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Writes the Godot game's vehicles to unreal/Content/Models. Needs the Godot
# editor and the game's extension (scripts/build.sh). Works on a copy of
# game/, so the game itself isn't touched.
# Usage: export-models.sh [godot] [Godot project]
set -euo pipefail

unreal="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
godot="${1:-godot}"
game="${2:-$unreal/../game}"
out="$unreal/Content/Models"

work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cp -r "$game" "$work/game"
cp "$unreal/Scripts/export_models.gd" "$work/game/"
mkdir -p "$work/home" "$work/models"
export HOME="$work/home"
"$godot" --headless --path "$work/game" --import > "$work/import.log" 2>&1 || { cat "$work/import.log" >&2; exit 1; }
"$godot" --headless --path "$work/game" --script res://export_models.gd -- "$work/models" 2>&1 | tee "$work/export.log"
if grep -q "SCRIPT ERROR" "$work/export.log"; then
    echo "the export went wrong, see above" >&2
    exit 1
fi

count="$(find "$work/models" -name '*.dhm' | wc -l)"
if [[ "$count" != 8 ]]; then
    echo "expected 8 models, got $count" >&2
    exit 1
fi
mkdir -p "$out"
cp "$work"/models/*.dhm "$out/"
echo "8 models are in $out"
