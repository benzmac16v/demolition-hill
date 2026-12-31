#!/usr/bin/env bash
# Turns what bake-tree-views.py made into the game's textures: every kind of
# tree side by side in one picture, which Godot imports as a texture array, so a
# whole wood of mixed trees is drawn in one go.
# usage: pack-tree-views.sh VIEWS_DIR (one folder per tree)
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
OUT="$(cd "$(dirname "$0")/.." && pwd)/game/assets/textures/photoreal/trees"
# In the order of PhotoTrees.KINDS, five to a row (see slices/ in the .import).
KINDS=(broad_a broad_b broad_c broad_d broad_e bush_a bush_b fir_a fir_b fir_c)
mkdir -p "$OUT"
cd "$1"
# Appended, not composed: that keeps the colour the leaves bleed into the gaps.
grid() { magick \( "${KINDS[@]:0:5}" +append \) \( "${KINDS[@]:5:5}" +append \) -append "$@"; }
KINDS=("${KINDS[@]/%//look.png}")
grid -define webp:alpha-quality=95 -define webp:exact=true -quality 92 "$OUT/look.webp"
KINDS=("${KINDS[@]/%look.png/shape.png}")
grid -alpha off -define webp:lossless=true "$OUT/shape.webp"
