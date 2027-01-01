#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The noise the Ultra sky makes its clouds of (game/shaders/ultra_sky.gdshader),
# tiling both ways: red is the heaps of a cumulus, green the small puffs on
# them, blue the streaks of cirrus.
#
#   scripts/photoreal/build-clouds.py
from pathlib import Path

import numpy as np
from PIL import Image

SIZE = 1024
OUT = Path(__file__).resolve().parents[2] / "game/assets/textures/photoreal/sky/clouds.webp"
rng = np.random.default_rng(7)


def spread(a):
    low, high = np.percentile(a, [0.5, 99.5])
    return np.clip((a - low) / (high - low), 0.0, 1.0)


def fbm(falloff, least, stretch=(1.0, 1.0)):
    """Noise with features of SIZE / least pixels and down, which tiles."""
    fx = np.fft.fftfreq(SIZE) * SIZE * stretch[0]
    fy = np.fft.fftfreq(SIZE) * SIZE * stretch[1]
    f = np.hypot(*np.meshgrid(fx, fy))
    strength = np.where(f >= least, np.maximum(f, 1.0) ** -falloff, 0.0)
    noise = np.fft.ifft2(np.fft.fft2(rng.standard_normal((SIZE, SIZE))) * strength).real
    return spread(noise)


def puffs(cells):
    """Round heads: one less the distance to the nearest of a jittered grid of points."""
    points = rng.random((cells, cells, 2))
    y, x = np.mgrid[0:SIZE, 0:SIZE] * (cells / SIZE)
    x = x + (fbm(1.8, 8) - 0.5) * 0.5
    y = y + (fbm(1.8, 8) - 0.5) * 0.5
    cx, cy = np.floor(x).astype(int), np.floor(y).astype(int)
    near = np.full((SIZE, SIZE), 9.0)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            p = points[(cy + dy) % cells, (cx + dx) % cells]
            near = np.minimum(near, np.hypot(cx + dx + p[..., 0] - x, cy + dy + p[..., 1] - y))
    return np.clip(1.0 - near, 0.0, 1.0)


heaps = spread(fbm(2.1, 3) * 0.6 + puffs(9) * 0.27 + puffs(21) * 0.13 + fbm(1.6, 24) * 0.06)
detail = spread(puffs(32) * 0.5 + puffs(71) * 0.3 + fbm(1.2, 32) * 0.35)
streaks = fbm(1.7, 3, (7.0, 1.0))
# Bent, as the wind high up is.
bend = ((fbm(2.2, 2) - 0.5) * 60.0).astype(int)
across = (np.arange(SIZE)[:, None] + bend) % SIZE
streaks = streaks[across, np.arange(SIZE)[None, :]]
streaks = spread(streaks * (0.35 + 0.65 * fbm(1.9, 4)))

OUT.parent.mkdir(parents=True, exist_ok=True)
picture = np.stack([heaps, detail, streaks], axis=-1)
Image.fromarray((picture * 255.0 + 0.5).astype(np.uint8), "RGB").save(OUT, quality=90, method=6)
print(OUT, OUT.stat().st_size, "bytes")
