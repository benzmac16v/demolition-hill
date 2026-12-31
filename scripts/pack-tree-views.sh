#!/usr/bin/env bash
# Turns what bake-tree-views.py made into the game's textures.
# usage: pack-tree-views.sh VIEWS_DIR (one folder per tree)
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
OUT="$(cd "$(dirname "$0")/.." && pwd)/game/assets/textures/photoreal/trees"
for tree in "$1"/*/; do
    name=$(basename "$tree")
    [ -f "$tree/shape.png" ] || continue
    mkdir -p "$OUT/$name"
    magick "$tree/look.png" -define webp:alpha-quality=95 -define webp:exact=true -quality 92 "$OUT/$name/look.webp"
    magick "$tree/shape.png" -alpha off -define webp:lossless=true "$OUT/$name/shape.webp"
done
