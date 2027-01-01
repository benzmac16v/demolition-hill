# SPDX-License-Identifier: GPL-3.0-or-later
"""Packs Poly Haven's plants for PhotoCover: colour, and in alpha where there's
leaf.

usage: python pack-plants.py SOURCE_DIR OUTPUT_DIR
       python pack-plants.py --clean grass.webp

The second clears the black scraps of its neighbours off the cards PhotoCover
cuts out of the grass scan's picture (STALKS there).

SOURCE_DIR holds a folder for each plant, with textures/NAME_diff_2k.jpg and
its alpha map as alpha.png.
"""
import pathlib
import sys

import numpy as np
from PIL import Image

PLANTS = {"nettle_plant": "nettle", "weed_plant_02": "dock", "shrub_sorrel_01": "sorrel"}
SIZE = 1024
# x, y, width and height of each, as PhotoCover has them.
STALKS = [(0.938, 0.225, 0.058, 0.33), (0.925, 0.01, 0.062, 0.245), (0.515, 0.31, 0.063, 0.29)]


def blur(values: np.ndarray, radius: int) -> np.ndarray:
    """The mean of the square round each pixel."""
    for axis in (0, 1):
        pad = [(radius + 1, radius) if a == axis else (0, 0) for a in (0, 1)]
        total = np.cumsum(np.pad(values, pad, mode="wrap"), axis=axis)
        n = values.shape[axis]
        values = (np.take(total, range(2 * radius + 1, 2 * radius + 1 + n), axis) - np.take(total, range(n), axis)) / (2 * radius + 1)
    return values


def spread(colour: np.ndarray, alpha: np.ndarray) -> np.ndarray:
    """Leaf colour everywhere, or the black between leaves darkens the mipmaps."""
    out, known = colour * (alpha[..., None] > 0.9), (alpha > 0.9).astype(float)
    for radius in (2, 6, 20, 80, 300):
        weight = blur(known, radius)
        far = (known < 0.5) & (weight > 1e-3)
        for c in range(3):
            out[..., c] = np.where(far, blur(out[..., c] * known, radius) / np.maximum(weight, 1e-3), out[..., c])
        known = np.maximum(known, far)
    return out


def clean(path: pathlib.Path) -> None:
    picture = np.array(Image.open(path).convert("RGBA"))
    high, wide = picture.shape[:2]
    for x, y, w, h in STALKS:
        card = picture[int(y * high):int((y + h) * high), int(x * wide):int((x + w) * wide)]
        solid = (card[..., 3] > 60).astype(float)
        dark = solid * (card[..., :3].max(-1) < 36)
        # Dark all round, unlike the thin dark edge of a stalk.
        core = blur(dark, 2) > 0.85
        scrap = (blur(core.astype(float), 4) > 0.005) & (card[..., :3].max(-1) < 60)
        card[scrap, 3] = 0
        print("cleared", int(scrap.sum()), "pixels")
    Image.fromarray(picture, "RGBA").save(path, quality=95, method=6, exact=True)


def main() -> None:
    if sys.argv[1] == "--clean":
        clean(pathlib.Path(sys.argv[2]))
        return
    source, output = map(pathlib.Path, sys.argv[1:])
    for name, title in PLANTS.items():
        colour = Image.open(source / name / f"textures/{name}_diff_2k.jpg").convert("RGB").resize((SIZE, SIZE), Image.LANCZOS)
        alpha = np.asarray(Image.open(source / name / "alpha.png").convert("L").resize((SIZE, SIZE), Image.LANCZOS)) / 255.0
        filled = spread(np.asarray(colour) / 255.0, alpha)
        packed = np.dstack([filled, alpha])
        Image.fromarray((packed.clip(0, 1) * 255).round().astype(np.uint8), "RGBA").save(output / f"{title}.webp", quality=88, method=6, exact=True)
        print(title, filled[alpha > 0.9].mean(0).round(3))


if __name__ == "__main__":
    main()
