#!/usr/bin/env bash
# Exports the macOS game (Apple silicon) into dist/ as "Demo Hill.app" in a
# zip. Runs on a Mac only, with both macos presets already built: see
# docs/MAC.md. Signing is ad hoc unless the environment sign-macos.sh reads
# says otherwise.
#
# usage: scripts/export-macos.sh GODOT [version]
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

GODOT=${1:?usage: export-macos.sh GODOT [version]}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
PROJECT_VERSION=$(sed -n 's/^config\/version="\(.*\)"$/\1/p' game/project.godot)
VERSION=${2:-$PROJECT_VERSION}
if [[ $VERSION != "$PROJECT_VERSION" ]]; then
    # The menu would offer players the version they just downloaded, forever.
    echo "asked for $VERSION, but the game says it is $PROJECT_VERSION" >&2; exit 1
fi
DIST="$ROOT/dist"
APP="$DIST/Demo Hill.app"
ZIP="$DIST/demo-hill-$VERSION-macos.zip"
LIBRARY=libdemohill.macos.template_release.arm64.dylib

scripts/install-export-templates.sh >/dev/null
rm -rf "$APP" "$ZIP"
mkdir -p "$DIST"
"$GODOT" --headless --path game --export-release "macOS" "$APP"

# The export is for both kinds of Mac, because only then does Godot take the
# textures the other systems use (every Mac draws those). Our library is for
# Apple silicon only, so leave out the other half: an Intel Mac then says the
# app isn't for it instead of starting and failing.
PROGRAM="$APP/Contents/MacOS/Demo Hill"
lipo "$PROGRAM" -thin arm64 -output "$PROGRAM.arm64"
mv "$PROGRAM.arm64" "$PROGRAM"
chmod +x "$PROGRAM"
# Godot only warns when it leaves the library out.
if [[ ! -f "$APP/Contents/Frameworks/$LIBRARY" ]]; then
    echo "the app has no $LIBRARY in it" >&2; exit 1
fi

# Finder's Get Info: Apple wants numbers only there, so a beta shows without its
# ending. The menu shows all of it.
for key in CFBundleShortVersionString CFBundleVersion; do
    plutil -replace "$key" -string "${VERSION%%-*}" "$APP/Contents/Info.plist"
done

NOTES="$APP/Contents/Resources/Licenses"
mkdir -p "$NOTES"
cp LICENSE ASSETS.md game/assets/fonts/*-OFL.txt "$NOTES/"
cp docs/PLAYER_README.md "$NOTES/README.md"
scripts/rust-licenses.py > "$NOTES/THIRD-PARTY-RUST.txt"

scripts/sign-macos.sh "$APP"
ditto -c -k --keepParent "$APP" "$ZIP"
if (( $(stat -f %z "$ZIP") > 2000000000 )); then
    echo "$ZIP is over 2 GB: GitHub wouldn't take much more" >&2; exit 1
fi
echo "built $ZIP"
