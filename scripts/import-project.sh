#!/usr/bin/env bash
# Imports the Godot project headlessly (first run on a fresh clone / CI).
#
# Seeds .godot/extension_list.cfg so our GDExtension loads at startup. Without
# it, a fresh import discovers the extension mid-session and Godot 4.8 aborts
# on exit (exit 134), even though the import itself succeeded.
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

GODOT="${1:-${GODOT:-godot}}"
PROJECT_DIR="$(cd "$(dirname "$0")/../game" && pwd)"

mkdir -p "$PROJECT_DIR/.godot"
if ! grep -qs "res://bin/demohill.gdextension" "$PROJECT_DIR/.godot/extension_list.cfg"; then
    echo "res://bin/demohill.gdextension" >> "$PROJECT_DIR/.godot/extension_list.cfg"
fi
"$GODOT" --headless --path "$PROJECT_DIR" --import
