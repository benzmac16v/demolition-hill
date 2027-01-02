#!/usr/bin/env bash
# Publishes a new version for players: sets the version, builds the Linux and
# Windows downloads and puts them on GitHub, where the game's own updater
# finds them. Needs podman (the build runs in a container, on a copy of the
# committed files) and the GitHub CLI, logged in (gh auth login).
#
# The version is committed and tagged here; pushing the source is up to you:
# git push --follow-tags.
#
# A version like 0.3.0-beta.1 is published as a pre-release, which the updater
# only offers to players who chose betas in Settings.
#
# usage: [BUILD_ONLY=1] scripts/release.sh VERSION [notes]      e.g. 0.2.1 "Fixes the start"
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

VERSION=${1:?usage: release.sh VERSION [notes]}
NOTES=${2:-"Demo Hill $VERSION"}
REPO=${RELEASE_REPO:-benzmac16v/demo-hill}
WORK=${XDG_CACHE_HOME:-$HOME/.cache}/demohill-release   # kept: rebuilds are quick
IMAGE=localhost/demohill-release
cd "$(dirname "$0")/.."

if ! [[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+(-beta\.[0-9]+)?$ ]]; then
    echo "the version has to look like 0.2.1 or 0.2.1-beta.1" >&2; exit 1
fi
if [[ -n $(git status --porcelain) ]]; then
    echo "commit or put away your changes first" >&2; exit 1
fi
if gh release view "v$VERSION" --repo "$REPO" >/dev/null 2>&1; then
    echo "v$VERSION is already published" >&2; exit 1
fi

sed -i "s/^config\/version=.*/config\/version=\"$VERSION\"/" game/project.godot
if ! git diff --quiet; then
    git commit -qam "chore(release): set version to $VERSION"
fi

mkdir -p "$WORK/src" "$WORK/home"
git ls-files --recurse-submodules > "$WORK/files.txt"
rsync -a --files-from="$WORK/files.txt" ./ "$WORK/src/"
# Files deleted since the last release must not linger in the game.
(cd "$WORK/src" && find game -type f -not -path "game/.godot/*" -not -path "game/bin/lib*" | sort) \
    | comm -23 - <(sort "$WORK/files.txt") | (cd "$WORK/src" && xargs -r -d '\n' rm -f --)
podman build -q -t "$IMAGE" -f scripts/release.Containerfile scripts >/dev/null
podman run --rm -v "$WORK/src:/src:Z" -v "$WORK/home:/root:Z" -w /src "$IMAGE" bash -euc '
    git config --global --add safe.directory "*"
    scripts/install-rust.sh
    scripts/export-release.sh "$(scripts/install-godot.sh /root/godot)" "$1"' release "$VERSION"
mkdir -p dist
for target in linux windows; do
    cp -f "$WORK/src/dist/demo-hill-$VERSION-$target.zip" dist/
done
# The updater of every version since 0.8.0-beta.10 takes downloads up to this
# size (its HTTP client counts in 32 bits), and GitHub takes files up to 2 GiB.
# Players still on 0.8.0-beta.9 or older stop at 1 GiB and have to download
# a bigger version by hand, once.
for zip in "dist/demo-hill-$VERSION-"{linux,windows}.zip; do
    if (( $(stat -c %s "$zip") > 2000000000 )); then
        echo "$zip is over 2 GB: players couldn't update to it" >&2; exit 1
    fi
done
if [[ ${BUILD_ONLY:-} == 1 ]]; then
    echo "built dist/demo-hill-$VERSION-*.zip; not published"; exit 0
fi

# Betas go to those who chose them in Settings. Versions up to 0.5.0 only look
# at the release marked latest.
if [[ $VERSION == *-beta.* ]]; then KIND=--prerelease; else KIND=--latest; fi
git tag -a "v$VERSION" -m "Demo Hill $VERSION"
gh release create "v$VERSION" --repo "$REPO" --title "Demo Hill $VERSION" --notes "$NOTES" "$KIND" \
    "dist/demo-hill-$VERSION-linux.zip" "dist/demo-hill-$VERSION-windows.zip"
