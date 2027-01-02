#!/usr/bin/env bash
# Downloads the pinned Godot export templates, verifies their SHA-512 and
# installs only the release templates we ship (Linux and Windows x86_64),
# which saves about 1.3 GB over unpacking the whole archive. On a Mac that is
# the macOS template instead.
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

GODOT_VERSION="${GODOT_VERSION:-4.8-stable}"
TPZ="Godot_v${GODOT_VERSION}_export_templates.tpz"
BASE="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}"
if [[ $(uname -s) == Darwin ]]; then
    DEST="$HOME/Library/Application Support/Godot/export_templates/${GODOT_VERSION/-/.}"
    TEMPLATES=(macos.zip)
else
    DEST="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/${GODOT_VERSION/-/.}"
    TEMPLATES=(linux_release.x86_64 windows_release_x86_64.exe)
fi
command -v sha512sum >/dev/null || sha512sum() { shasum -a 512 "$@"; }  # macOS

missing=0
for template in "${TEMPLATES[@]}"; do
    [[ -f "$DEST/$template" ]] || missing=1
done
if [[ $missing == 0 ]]; then
    echo "$DEST"
    exit 0
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
curl -fsSL -o "$work/$TPZ" "$BASE/$TPZ"
curl -fsSL -o "$work/SHA512-SUMS.txt" "$BASE/SHA512-SUMS.txt"
(cd "$work" && grep " $TPZ\$" SHA512-SUMS.txt | sha512sum -c - >&2)

mkdir -p "$DEST"
unzip -oqj "$work/$TPZ" templates/version.txt "${TEMPLATES[@]/#/templates/}" -d "$DEST"
echo "$DEST"
