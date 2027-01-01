#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Packs Poly Haven ground scans for the photoreal ground (Photoreal.on("ground")).

usage: pack-ground-textures.py SOURCE_DIR OUTPUT_DIR SIZE

SOURCE_DIR holds the scan's Diffuse.jpg, nor_gl.jpg, arm.jpg and
Displacement.png. Two textures come out, so a layer costs two reads:
  surface.webp  colour, with the height in alpha (stretched to 0-1)
  detail.jpg    normal x and y, and the roughness
Prints the scan's mean linear colour, which the shader's tints divide by.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

source, output, size = Path(sys.argv[1]), Path(sys.argv[2]), int(sys.argv[3])
output.mkdir(parents=True, exist_ok=True)


def read(name: str) -> Image.Image:
    return Image.open(source / name)


def scaled(image: Image.Image) -> Image.Image:
    return image if image.width == size else image.resize((size, size), Image.Resampling.LANCZOS)


colour = np.asarray(scaled(read("Diffuse.jpg").convert("RGB")))
arm = np.asarray(scaled(read("arm.jpg").convert("RGB")))
normal = np.asarray(scaled(read("nor_gl.jpg").convert("RGB")))
raw = np.asarray(read("Displacement.png")).astype(np.float32)
if raw.ndim == 3:
    raw = raw[..., 0]
low, high = np.percentile(raw[::8, ::8], [0.5, 99.5])
height = np.clip((raw - low) / max(high - low, 1e-6), 0, 1)
height = np.asarray(scaled(Image.fromarray((height * 255).astype(np.uint8))))

# Take out most of the scan's broad light and dark patches: they're what gives a
# tile away from a distance, and the shader lays its own over the whole track.
SMALL = 128
broad = np.asarray(Image.fromarray(colour).resize((SMALL, SMALL), Image.Resampling.BOX)).astype(np.float32)
across = np.fft.fftfreq(SMALL)[:, None] ** 2 + np.fft.fftfreq(SMALL)[None, :] ** 2
blur = np.exp(-across * 2 * (np.pi * SMALL / 14) ** 2)
broad = np.dstack([np.fft.ifft2(np.fft.fft2(broad[..., c]) * blur).real for c in range(3)])
gain = np.clip((broad.reshape(-1, 3).mean(0) / np.maximum(broad, 1.0)) ** 0.8, 0.4, 2.5)
wrapped = np.pad(gain, ((2, 2), (2, 2), (0, 0)), mode="wrap")
edge = 2 * size // SMALL
gain = np.dstack([np.asarray(Image.fromarray(wrapped[..., c].astype(np.float32)).resize((size + 2 * edge,) * 2, Image.Resampling.BICUBIC))[edge:-edge, edge:-edge]
    for c in range(3)])
colour = np.clip(colour * gain, 0, 255)

# The occlusion goes into the colour: only the deep cracks, as the engine adds
# its own for anything bigger.
shaded = colour * (0.55 + 0.45 * (arm[..., :1] / 255.0))
packed = np.dstack([shaded.astype(np.uint8), height])
Image.fromarray(packed, "RGBA").save(output / "surface.webp", quality=88, alpha_quality=90, method=4, exact=True)
# Some scans lean as a whole, which shows once the shader turns them about.
leaning = normal[..., :2].reshape(-1, 2).mean(0) - 127.5
level = np.clip(normal[..., :2] - leaning, 0, 255).astype(np.uint8)
detail = np.dstack([level, arm[..., 1]])
Image.fromarray(detail, "RGB").save(output / "detail.jpg", quality=90, subsampling=0)

linear = (packed[::8, ::8, :3] / 255.0) ** 2.2
mean = linear.reshape(-1, 3).mean(0)
print(f"{output.name}: mean {mean[0]:.3f} {mean[1]:.3f} {mean[2]:.3f}, height mean {height.mean() / 255:.2f}, roughness {arm[..., 1].mean() / 255:.2f}")
