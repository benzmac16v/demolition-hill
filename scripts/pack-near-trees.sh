#!/usr/bin/env bash
# Turns what build-near-trees.py made into the game's files: the meshes, and all
# trees' pictures in one, which Godot imports as texture arrays.
# usage: pack-near-trees.sh BUILT_DIR SCANS_DIR [winter] (one folder per tree; Poly Haven's downloads)
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
GAME="$(cd "$(dirname "$0")/.." && pwd)/game/assets"
PICTURES="$GAME/textures/photoreal/trees"
MESHES="$GAME/models/photoreal/trees"
# In the order of PhotoTrees.NEAR or WINTER_NEAR, with the bark of trunk and branches.
TREES=(
    "broad_b island_tree_01/textures/island_tree_01_diff_2k.jpg island_tree_01/textures/island_tree_01_branches_diff_2k.jpg"
    "broad_c jacaranda_tree/textures/jacaranda_tree_trunk_diff_2k.jpg jacaranda_tree/textures/jacaranda_tree_branches_diff_2k.jpg"
    "broad_d island_tree_02/textures/island_tree_02_diff_2k.jpg island_tree_02/textures/island_tree_02_branches_diff_2k.jpg"
    "broad_e island_tree_03/textures/island_tree_03_diff_2k.jpg island_tree_03/textures/island_tree_03_branches_diff_2k.jpg"
)
SEASON=""
if [ "${3:-}" = winter ]; then
    TREES=(
        "bare_b ${TREES[0]#* }"
        "bare_c ${TREES[1]#* }"
        "bare_e ${TREES[3]#* }"
        "fir_a fir_tree_01/textures/fir_tree_01_trunk_a_diff_2k.png fir_tree_01/textures/fir_tree_01_bark_diff_2k.png"
    )
    SEASON=winter_
fi
mkdir -p "$PICTURES" "$MESHES"
looks=() shapes=() barks=()
for tree in "${TREES[@]}"; do
    read -r name trunk branches <<<"$tree"
    # Of the fir only the clumps are used (PhotoTrees.CLUMPS).
    [ "$name" = fir_a ] || cp "$1/$name/mesh.glb" "$MESHES/$name.glb"
    looks+=("$1/$name/look.png")
    shapes+=("$1/$name/shape.png")
    barks+=("(" "$2/$trunk" "$2/$branches" -resize "512x512!" +append ")")
done
magick "${looks[@]}" -append -define webp:alpha-quality=95 -define webp:exact=true -quality 92 "$PICTURES/${SEASON}near_look.webp"
magick "${shapes[@]}" -append -alpha off -filter box -resize 50% -define webp:lossless=true "$PICTURES/${SEASON}near_shape.webp"
magick "${barks[@]}" -append -quality 90 "$PICTURES/${SEASON}near_bark.webp"
