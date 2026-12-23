#!/usr/bin/env bash
# Builds release GDExtension libraries and exports Linux and Windows builds
# into dist/, each zipped with the license and asset notes.
#
# usage: scripts/export-release.sh GODOT [version]
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

GODOT=${1:?usage: export-release.sh GODOT [version]}
VERSION=${2:-$(git describe --tags --always --dirty)}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DIST="$ROOT/dist"
cd "$ROOT"

# The editor that runs the export loads the debug library, so build that
# too: one built on another machine may need a newer glibc than this one.
cmake --preset linux-debug >/dev/null
cmake --build --preset linux-debug -j"$(nproc)"
cmake --preset linux-release >/dev/null
cmake --build --preset linux-release -j"$(nproc)"
cmake --preset windows-cross-release >/dev/null
cmake --build --preset windows-cross-release -j"$(nproc)"
scripts/install-export-templates.sh >/dev/null
scripts/import-project.sh "$GODOT" >/dev/null 2>&1

mkdir -p "$DIST"
scripts/rust-licenses.py > "$DIST/THIRD-PARTY-RUST.txt"
for target in linux windows; do
    out="$DIST/demo-hill-$VERSION-$target"
    rm -rf "$out"
    mkdir -p "$out"
    if [[ $target == linux ]]; then
        "$GODOT" --headless --path game --export-release "Linux" "$out/demo-hill.x86_64"
    else
        "$GODOT" --headless --path game --export-release "Windows" "$out/demo-hill.exe"
    fi
    cp LICENSE ASSETS.md "$DIST/THIRD-PARTY-RUST.txt" game/assets/fonts/*-OFL.txt "$out/"
    cp docs/PLAYER_README.md "$out/README.md"
    (cd "$DIST" && rm -f "$(basename "$out").zip" && zip -qr "$(basename "$out").zip" "$(basename "$out")")
    echo "built $out.zip"
done
