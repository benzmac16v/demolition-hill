#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Packs the far crowd's pictures for the game.

Usage: pack-crowd-views.py <folder bake-crowd-views.gd wrote> <game/assets/photoreal/fair/people>

Writes far.webp (colour and outline) and far_detail.webp (R, G = lean,
B = takes the dye, A = is jeans).
"""
import importlib.util
import pathlib
import sys

import numpy as np
from PIL import Image, ImageFilter


def spread(image):
    """Colour under the clear parts, or outlines go dark in the mipmaps."""
    rgba = np.asarray(image, dtype=np.float64) / 255.0
    solid = rgba[..., 3:] > 0.5
    rgb = np.where(solid, rgba[..., :3], 0.0)
    out, known = rgb.copy(), solid[..., 0].astype(np.float64)
    for radius in (1, 2, 4, 8, 16):
        blur = [np.asarray(Image.fromarray((c * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(radius)), dtype=np.float64) for c in (*np.moveaxis(rgb, -1, 0), solid[..., 0] * 1.0)]
        weight = blur[3]
        fill = (weight > 2) & (known < 0.5)
        for c in range(3):
            out[..., c][fill] = (blur[c][fill] / weight[fill]).clip(0, 1)
        known[fill] = 1.0
    out[known < 0.5] = 0.3
    return out, rgba[..., 3]


def main():
    work, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    spec = importlib.util.spec_from_file_location("paint", pathlib.Path(__file__).with_name("paint-crowd.py"))
    paint = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(paint)
    pictures = {title: Image.open(work / f"far_{title}.png").convert("RGBA") for title in ("colour", "lean", "dye", "jeans")}
    colour, outline = spread(pictures["colour"])
    lean, _ = spread(pictures["lean"])
    dye, _ = spread(pictures["dye"])
    jeans, _ = spread(pictures["jeans"])
    # The game reads both as sRGB, which alpha never is.
    linear = np.where(jeans[..., 0] <= 0.04045, jeans[..., 0] / 12.92, ((jeans[..., 0] + 0.055) / 1.055) ** 2.4)
    for name, sheet in (("far", np.dstack([colour, outline])), ("far_detail", np.dstack([lean[..., :2], dye[..., 0], linear]))):
        Image.fromarray((sheet.clip(0, 1) * 255).astype(np.uint8), "RGBA").save(out / f"{name}.webp", quality=92, method=6, exact=True)
        (out / f"{name}.webp.import").write_text(paint.IMPORT)


if __name__ == "__main__":
    main()
