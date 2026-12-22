#!/usr/bin/env bash
# Downloads the pinned Godot export templates, verifies their SHA-512 and
# installs only the release templates we ship (Linux and Windows x86_64),
# which saves about 1.3 GB over unpacking the whole archive.
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

GODOT_VERSION="${GODOT_VERSION:-4.8-stable}"
TPZ="Godot_v${GODOT_VERSION}_export_templates.tpz"
BASE="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}"
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/${GODOT_VERSION/-/.}"

if [[ -f "$DEST/linux_release.x86_64" && -f "$DEST/windows_release_x86_64.exe" ]]; then
    echo "$DEST"
    exit 0
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
curl -fsSL -o "$work/$TPZ" "$BASE/$TPZ"
curl -fsSL -o "$work/SHA512-SUMS.txt" "$BASE/SHA512-SUMS.txt"
(cd "$work" && grep " $TPZ\$" SHA512-SUMS.txt | sha512sum -c - >&2)

mkdir -p "$DEST"
unzip -oqj "$work/$TPZ" templates/version.txt templates/linux_release.x86_64 \
    templates/windows_release_x86_64.exe -d "$DEST"
echo "$DEST"
