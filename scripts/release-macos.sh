#!/usr/bin/env bash
# Adds the Mac download to a version that release.sh has published. Only a Mac
# can build it, so GitHub does: pushing the version's tag starts the "macOS"
# workflow, and this waits for it, fetches the zip and puts it on the release.
# Until then Mac players are simply not told about the version.
#
# usage: git push --follow-tags && scripts/release-macos.sh VERSION
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

VERSION=${1:?usage: release-macos.sh VERSION}
REPO=${RELEASE_REPO:-benzmac16v/demo-hill}
SOURCE=${SOURCE_REPO:-benzmac16v/demolition-hill}
ZIP="demo-hill-$VERSION-macos.zip"
cd "$(dirname "$0")/.."

gh release view "v$VERSION" --repo "$REPO" >/dev/null  # fails now rather than in half an hour
run=$(gh run list --repo "$SOURCE" --workflow macos.yml --branch "v$VERSION" --limit 1 --json databaseId --jq '.[0].databaseId')
if [[ -z $run ]]; then
    echo "GitHub isn't building v$VERSION: push the tag first (git push --follow-tags)" >&2; exit 1
fi
gh run watch "$run" --repo "$SOURCE" --exit-status --interval 30
mkdir -p dist
rm -f "dist/$ZIP"
gh run download "$run" --repo "$SOURCE" --name "$ZIP" --dir dist
unzip -tq "dist/$ZIP"
gh release upload "v$VERSION" --repo "$REPO" "dist/$ZIP"
