#!/usr/bin/env bash
# Downloads the pinned Godot editor build, verifies its SHA-512, and installs it.
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

GODOT_VERSION="${GODOT_VERSION:-4.8-stable}"
DEST="${1:-$HOME/.local/opt/godot-${GODOT_VERSION}}"
case "$(uname -s)" in
    Darwin) ZIP="Godot_v${GODOT_VERSION}_macos.$(uname -m).zip"; BINARY="Godot.app/Contents/MacOS/Godot" ;;
    *) ZIP="Godot_v${GODOT_VERSION}_linux.x86_64.zip"; BINARY="Godot_v${GODOT_VERSION}_linux.x86_64" ;;
esac
command -v sha512sum >/dev/null || sha512sum() { shasum -a 512 "$@"; }  # macOS
BASE="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
curl -fsSL -o "$work/$ZIP" "$BASE/$ZIP"
curl -fsSL -o "$work/SHA512-SUMS.txt" "$BASE/SHA512-SUMS.txt"
(cd "$work" && grep " $ZIP\$" SHA512-SUMS.txt | sha512sum -c - >&2)

mkdir -p "$DEST"
unzip -oq "$work/$ZIP" -d "$DEST"
echo "$DEST/$BINARY"
