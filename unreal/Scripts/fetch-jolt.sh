#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Downloads Jolt Physics 5.6.0 (MIT licence) to unreal/ThirdParty/JoltPhysics,
# where the Unreal build looks for it. Only this exact file is accepted.
set -euo pipefail

VERSION=5.6.0
SHA256=6e069ee0172478cc78182047aac87e5310ba14a67a53348ae14cc37801fd3f8e
URL="https://github.com/jrouwe/JoltPhysics/archive/refs/tags/v${VERSION}.tar.gz"

target="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/ThirdParty/JoltPhysics"
if [[ -f "$target/VERSION" && "$(<"$target/VERSION")" == "$VERSION" ]]; then
    echo "Jolt $VERSION is already in $target"
    exit 0
fi
if [[ -e "$target" ]]; then
    echo "$target exists but isn't Jolt $VERSION. Move it away and run this again." >&2
    exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
# A copy that's already on disk can be given instead: fetch-jolt.sh file.tar.gz
if [[ $# -gt 0 ]]; then
    cp -- "$1" "$work/jolt.tar.gz"
else
    curl --fail --location --proto '=https' --output "$work/jolt.tar.gz" "$URL"
fi
echo "$SHA256  $work/jolt.tar.gz" | sha256sum --check --quiet
tar -xzf "$work/jolt.tar.gz" -C "$work"

mkdir -p "$target"
cp -r "$work/JoltPhysics-$VERSION/Jolt" "$work/JoltPhysics-$VERSION/LICENSE" "$target/"
echo "$VERSION" > "$target/VERSION"
echo "Jolt $VERSION is in $target"
