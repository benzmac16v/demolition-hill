# SPDX-License-Identifier: GPL-3.0-or-later
"""Draws the surfaces under the hoods: eight squares of 12.5 cm that repeat, for
game/shaders/engine_photo.gdshader. Red and green are the way the surface leans,
blue how light it is (the middle: as its colour says), alpha how rough.

    python3 scripts/photoreal/paint-engines.py game/assets/photoreal/engines/stuff.png
"""
import sys

import numpy as np
from PIL import Image

N = 512
SIZE = 0.125  # metres
rng = np.random.default_rng(155)
fy, fx = np.meshgrid(np.fft.fftfreq(N, SIZE / N), np.fft.fftfreq(N, SIZE / N), indexing="ij")


def noise(small, large, across=1.0, along=1.0):
    """Repeating noise with features from `small` to `large` metres, -1 to 1 or
    so. `across`, `along` stretch it."""
    f = np.hypot(fx * across, fy * along)
    band = np.exp(-(f * small) ** 2) * (1 - np.exp(-(f * large) ** 2))
    out = np.fft.ifft2(np.fft.fft2(rng.normal(size=(N, N))) * band).real
    return out / out.std()


def pits(share, small, large):
    """0 to 1: scattered hollows over this share of the surface."""
    n = noise(small, large)
    return np.clip((n - np.quantile(n, 1 - share)) / 0.6, 0, 1)


def square(height, shade, rough):
    """`height` in metres."""
    step = SIZE / N
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / (2 * step)
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) / (2 * step)
    length = np.sqrt(dx * dx + dy * dy + 1)
    return np.stack([0.5 - 0.5 * dx / length, 0.5 - 0.5 * dy / length, shade, rough], -1)


def lines(count, down=True):
    """Distance from the middle of `count` even stripes, 0 to 1."""
    at = np.arange(N) / N * count % 1.0
    d = np.abs(at - 0.5) * 2
    return np.tile(d[:, None], (1, N)) if down else np.tile(d[None, :], (N, 1))


def iron():
    sand = noise(0.0006, 0.003)
    lump = noise(0.004, 0.03)
    holes = pits(0.03, 0.0008, 0.004)
    return square(0.00009 * sand + 0.00022 * lump - 0.0006 * holes, 0.5 + 0.035 * sand + 0.05 * lump - 0.22 * holes, 0.62 + 0.05 * sand + 0.2 * holes)


def alloy():
    sand = noise(0.0005, 0.002)
    lump = noise(0.005, 0.03)
    stain = noise(0.01, 0.06)
    holes = pits(0.015, 0.0006, 0.003)
    return square(0.00005 * sand + 0.00012 * lump - 0.0004 * holes, 0.5 + 0.045 * sand + 0.05 * stain - 0.2 * holes, 0.52 + 0.05 * sand + 0.07 * stain)


def sheet():
    peel = noise(0.0012, 0.006)
    dent = noise(0.012, 0.06)
    chips = pits(0.035, 0.0011, 0.01)
    scratch = np.clip(noise(0.0004, 0.002, 1.0, 0.03) - 2.2, 0, 1) + np.clip(noise(0.0004, 0.002, 0.04, 1.0) - 2.4, 0, 1)
    return square(0.000018 * peel + 0.00025 * dent - 0.00012 * np.clip(chips * 3, 0, 1), np.clip(0.5 + 0.02 * dent - 0.42 * np.clip(chips * 2.5, 0, 1) + 0.16 * scratch, 0, 1), 0.38 + 0.05 * dent + 0.35 * chips + 0.15 * scratch)


def machined():
    turn = noise(0.0003, 0.002, 1.0, 0.04)
    spots = pits(0.10, 0.001, 0.012)
    return square(0.000012 * turn, 0.5 + 0.05 * turn - 0.25 * spots, 0.34 + 0.06 * turn + 0.35 * spots)


def rubber():
    skin = noise(0.0008, 0.004)
    bloom = noise(0.008, 0.05)
    cracks = 1 - np.clip(np.abs(noise(0.0025, 0.012, 1.0, 0.5)) * 14, 0, 1)
    cracks *= np.clip(noise(0.01, 0.04), 0, 1)
    return square(0.00003 * skin - 0.0002 * cracks, 0.5 + 0.03 * skin + 0.10 * bloom - 0.2 * cracks, 0.72 + 0.03 * skin + 0.08 * bloom)


def core():
    """A radiator's face: flat tubes across, thin fins down between them."""
    tube = np.clip((lines(12) - 0.68) * 6, 0, 1)
    fins = lines(64, False)
    bent = np.clip(noise(0.004, 0.02) - 0.9, 0, 1)
    dirt = np.clip(0.3 * noise(0.006, 0.05) + 0.2, 0, 1)
    height = 0.0005 * tube + 0.0006 * (1 - fins) * (1 - tube) * (1 - bent)
    shade = np.where(tube > 0.3, 0.55, 0.08 + 0.5 * (1 - fins) ** 2) + 0.2 * bent
    return square(height, np.clip(shade * (1 - 0.4 * dirt), 0, 1), 0.55 + 0.3 * dirt)


def plastic():
    grain = noise(0.0005, 0.0016)
    wear = noise(0.006, 0.05)
    return square(0.00003 * np.abs(grain), 0.5 + 0.02 * grain + 0.05 * wear, 0.55 + 0.04 * grain + 0.08 * wear)


def ribs():
    d = lines(25)
    return square(0.0011 * np.cos(d * np.pi) * 0.5, 0.25 + 0.3 * (1 - d) + 0.03 * noise(0.001, 0.01), 0.5 + 0.05 * noise(0.002, 0.02))


sheet_ = np.concatenate([np.concatenate([f() for f in row], 1) for row in ((iron, alloy, sheet, machined), (rubber, core, plastic, ribs))], 0)
Image.fromarray(np.round(np.clip(sheet_, 0, 1) * 255).astype(np.uint8), "RGBA").save(sys.argv[1], optimize=True)
