#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Packs scanned metal, rust, scratches and mud (ambientCG, CC0) into the tiling
maps car_paint_photo.gdshader weathers any car with.

    wear_maps.py SCANS_FOLDER OUT_FOLDER

flakes.png       from PaintedMetal009: RG normal, B distance to the edge of the
                 rust (over 0.5 inside, so a threshold grows or shrinks it), A how
                 dirty the paint is
rust.png, mud.png            colour, with the height in alpha
rust_normal.png, mud_normal.png   RG normal, B roughness
marks.png        R chips to bare metal (as a distance, like flakes), G scratches,
                 B runs, A smudges in the shine
vinyl.png, weave.png   for car_interior_photo.gdshader: RG normal, B how light
                 against the average (0.5), A roughness
"""
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

SCANS, OUT = sys.argv[1:3]


def scan(name, kind, size=2048):
    image = Image.open(f"{SCANS}/{name}/{name}_2K-JPG_{kind}.jpg")
    image = image.convert("L") if image.mode not in ("RGB", "L") or kind not in ("Color", "NormalGL") else image
    return np.asarray(image.resize((size, size), Image.LANCZOS), np.float32) / 255


def field(inside, reach):
    """0.5 at the edge, rising to 1 `reach` pixels inside and falling to 0 outside; tiles."""
    pad = int(reach) + 2
    wide = np.pad(inside, pad, mode="wrap")
    d = ndimage.distance_transform_edt(wide) - ndimage.distance_transform_edt(~wide)
    return np.clip(0.5 + d[pad:-pad, pad:-pad] / (2 * reach), 0, 1).astype(np.float32)


def level(x, low=2, high=98):
    a, b = np.percentile(x, (low, high))
    return np.clip((x - a) / (b - a), 0, 1)


def save(name, *channels):
    data = np.concatenate([c if c.ndim == 3 else c[..., None] for c in channels], -1)
    Image.fromarray(np.uint8(np.clip(data, 0, 1) * 255 + 0.5)).save(f"{OUT}/{name}.png")


color = scan("PaintedMetal009", "Color")
# Yellow paint against brown rust: green is what tells them apart.
painted = ndimage.gaussian_filter(color[..., 1], 1.0, mode="wrap") > 0.42
rusty = ndimage.binary_opening(~painted, iterations=3)
rusty = ~ndimage.binary_opening(~rusty, iterations=2)
print("rust share", rusty.mean())
grey = color.mean(-1)
blur = ndimage.gaussian_filter(np.where(rusty, 0, grey), 40, mode="wrap") / np.maximum(ndimage.gaussian_filter((~rusty).astype(np.float32), 40, mode="wrap"), 0.05)
grime = level(np.where(rusty, 0.5, 0.5 - (grey - blur)), 1, 99)
save("flakes", scan("PaintedMetal009", "NormalGL")[..., :2], field(rusty, 90), grime)

save("rust", scan("Rust005", "Color"), level(scan("Rust005", "Displacement")))
save("rust_normal", scan("Rust005", "NormalGL")[..., :2], scan("Rust005", "Roughness"))
save("mud", scan("Ground023", "Color", 1024), level(scan("Ground023", "Displacement", 1024)))
save("mud_normal", scan("Ground023", "NormalGL", 1024)[..., :2], scan("Ground023", "Roughness", 1024))

bare = scan("PaintedMetal004", "Metalness") > 0.5
print("chip share", bare.mean())
save("marks", field(bare, 40), level(scan("Scratches003", "Opacity"), 1, 99.7), scan("Leaking001", "Opacity"), level(scan("PaintedMetal012", "Roughness")))

for name, source in (("vinyl", "Leather028"), ("weave", "Fabric030")):
    light = scan(source, "Color", 1024).mean(-1)
    save(name, scan(source, "NormalGL", 1024)[..., :2], light / light.mean() * 0.5, scan(source, "Roughness", 1024))
