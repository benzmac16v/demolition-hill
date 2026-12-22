#!/usr/bin/env bash
# Launches Demo Hill from the source tree. Usable as a Steam non-Steam-game
# target or a Sunshine app command (stream to a Steam Deck and use it as the
# controller). Extra arguments are passed to Godot.
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-$(command -v godot || echo "$HOME/.local/bin/godot")}"

if ! ls "$ROOT"/game/bin/libdemohill.linux.*.so >/dev/null 2>&1; then
    echo "Native extension not built. Run: cmake --preset linux-debug && cmake --build --preset linux-debug" >&2
    exit 1
fi
if [ ! -d "$ROOT/game/.godot" ]; then
    "$ROOT/scripts/import-project.sh" "$GODOT"
fi
exec "$GODOT" --path "$ROOT/game" "$@"
