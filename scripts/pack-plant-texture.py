#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Joins a scanned plant's colour and cut-out into one texture.

usage: pack-plant-texture.py DIFFUSE ALPHA OUTPUT.webp SIZE

The colour is spread out under the gaps, or the smaller mipmaps get dark edges.
"""
import sys

import numpy as np
from PIL import Image

diffuse, alpha, output, size = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
colour = np.asarray(Image.open(diffuse).convert("RGB").resize((size, size), Image.Resampling.LANCZOS)).astype(np.float32)
cover = np.asarray(Image.open(alpha).convert("L").resize((size, size), Image.Resampling.LANCZOS)).astype(np.float32) / 255

filled = np.zeros_like(colour)
known = np.zeros_like(cover)
# The scan's black background shows in the half covered pixels round each leaf.
solid = (cover > 0.95).astype(np.float32)
small = size
while small >= 4:
    box = lambda image: np.asarray(Image.fromarray(image).resize((small, small), Image.Resampling.BOX))
    back = lambda image: np.asarray(Image.fromarray(image).resize((size, size), Image.Resampling.NEAREST))
    weight = box(solid)
    found = back((weight > 0).astype(np.float32)) * (known == 0)
    for c in range(3):
        mean = box(colour[..., c] * solid) / np.maximum(weight, 1e-6)
        filled[..., c] += back(mean.astype(np.float32)) * found
    known += found
    small //= 2
colour = np.where(cover[..., None] > 0.95, colour, filled)
packed = np.dstack([colour, cover * 255]).clip(0, 255).astype(np.uint8)
Image.fromarray(packed, "RGBA").save(output, quality=90, alpha_quality=95, method=4, exact=True)
