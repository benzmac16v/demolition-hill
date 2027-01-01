#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Packs the far crowd's pictures for the game.

Usage: pack-crowd-views.py <folder bake-crowd-views.gd wrote> <game/assets/photoreal/fair/people>

Writes far_CAST.webp (colour and outline) and, half the size, far_CAST_detail.webp
(R, G = lean, B = takes the dye, A = trousers 1, skin 0.66, hair 0.33), not sRGB.
"""
import importlib.util
import pathlib
import sys

import numpy as np
from PIL import Image, ImageFilter

CELL = 156  # high, as PhotorealCrowd.FAR_CELL


def spread(strip):
    """Colour under the clear parts of a row of cells, or outlines go dark in
    the mipmaps. Comes with its colours multiplied by how solid they are."""
    rgba = np.asarray(strip, dtype=np.float32) / 255.0
    solid = rgba[..., 3]
    rgb = rgba[..., :3] / np.maximum(solid, 0.02)[..., None]
    out, known = np.where(solid[..., None] > 0.3, rgb, 0.0), solid > 0.3
    for radius in (1, 2, 4, 8):
        blur = np.asarray(strip.filter(ImageFilter.GaussianBlur(radius)), dtype=np.float32) / 255.0
        fill = (blur[..., 3] > 0.02) & ~known
        out[fill] = blur[fill][:, :3] / blur[fill][:, 3:]
        known |= fill
    out[~known] = 0.3
    return out.clip(0, 1), solid


def sheet(path):
    whole = Image.open(path).convert("RGBA")
    rows = [spread(whole.crop((0, y, whole.width, y + CELL))) for y in range(0, whole.height, CELL)]
    return np.concatenate([r[0] for r in rows]), np.concatenate([r[1] for r in rows])


def main():
    work, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    spec = importlib.util.spec_from_file_location("paint", pathlib.Path(__file__).with_name("paint-crowd.py"))
    paint = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(paint)
    for cast in ("summer", "winter", "rain"):
        if not (work / f"far_{cast}_kind.png").exists():
            continue
        colour, outline = sheet(work / f"far_{cast}_colour.png")
        picture = Image.fromarray((np.dstack([colour, outline]) * 255).round().astype(np.uint8), "RGBA")
        picture.save(out / f"far_{cast}.webp", quality=90, method=6, exact=True)
        lean, dye, kind = (paint.decode(sheet(work / f"far_{cast}_{title}.png")[0]) for title in ("lean", "dye", "kind"))
        planes = [lean[..., 0], lean[..., 1], dye[..., 0], kind[..., 0]]
        small = [Image.fromarray((p * 255).round().astype(np.uint8)).resize((picture.width // 2, picture.height // 2), Image.BOX) for p in planes]
        Image.merge("RGBA", small).save(out / f"far_{cast}_detail.webp", quality=88, method=6, exact=True)
        for name in (f"far_{cast}", f"far_{cast}_detail"):
            if not (out / f"{name}.webp.import").exists():
                (out / f"{name}.webp.import").write_text(paint.IMPORT)


if __name__ == "__main__":
    main()
