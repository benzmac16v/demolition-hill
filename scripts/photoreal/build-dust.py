#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draws the photoreal trial's dust and flying mud.

Dust: a small cloud is made as a block of densities that billows and thins out
over 16 pictures. For each, how much light gets to what's seen of it from each
of six directions is worked out, so the game can light it from anywhere.
Steam and smoke: two thin, torn wisps the same way, eight pictures each.
Mud: four bursts of droplets with their relief. Snow: the same of clumps and grains.

Usage: build-dust.py OUTPUT_FOLDER      (needs numpy and Pillow)
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

SIZE = 128      # of the block
CELL = 256      # pixels a picture
FRAMES = 16
THICKNESS = 9.0  # optical depth of solid cloud across the block


def billows(rng: np.random.Generator, slope: float) -> np.ndarray:
    """Noise with the same look at every scale, repeating at the edges."""
    f = np.fft.fftfreq(SIZE) * SIZE
    x, y, z = np.meshgrid(f, f, np.fft.rfftfreq(SIZE) * SIZE, indexing="ij")
    k = np.sqrt(x * x + y * y + z * z)
    k[0, 0, 0] = 1.0
    spectrum = np.fft.rfftn(rng.standard_normal((SIZE,) * 3)) * k ** -slope
    spectrum[k < 2.0] = 0.0
    noise = np.fft.irfftn(spectrum, s=(SIZE,) * 3, axes=(0, 1, 2))
    return (noise / noise.std()).astype(np.float32)


def reaching(density: np.ndarray, axis: int, from_end: bool) -> np.ndarray:
    """Share of the light coming in along `axis` that gets to each spot."""
    d = np.flip(density, axis) if from_end else density
    depth = (np.cumsum(d, axis) - d * 0.5) * (THICKNESS / SIZE)
    # What's scattered on the way still arrives, only later.
    light = 0.65 * np.exp(-depth) + 0.35 * np.exp(-0.22 * depth)
    return np.flip(light, axis) if from_end else light


def lit_from_all_sides(density: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Pictures of a cloud of x right, y down, z to the viewer: light from the
    right, left, above and cover; light from below, in front and behind."""
    step = density * (THICKNESS / SIZE)
    in_front = np.flip(np.cumsum(np.flip(step, 2), 2), 2) - step
    seen = np.exp(-in_front) * (1.0 - np.exp(-step))
    total = seen.sum(2)
    layers = []
    for axis, end in [(1, True), (1, False), (0, False), (0, True), (2, True), (2, False)]:
        side = reaching(density, axis, end)
        layers.append(np.where(total > 0.004, (seen * side).sum(2) / np.maximum(total, 1e-4), 0.9))
    right, left, up, down, front, back = layers
    return tuple(
        np.dstack([
            np.clip(np.asarray(Image.fromarray(np.clip(layer, 0.0, 1.0).astype(np.float32)).resize((CELL, CELL), Image.BICUBIC)) * 255.0 + 0.5, 0, 255).astype(np.uint8)
            for layer in picture])
        for picture in ((right, left, up, total), (down, front, back)))


def wisps() -> tuple[np.ndarray, np.ndarray]:
    """Vapour drawn out by the air it rises through: sheets and threads, never
    a ball. It starts as a dense tongue and comes apart."""
    at = (np.arange(SIZE) + 0.5) / SIZE * 2.0 - 1.0
    y, x, z = np.meshgrid(at, at, at, indexing="ij")
    first = np.zeros((CELL * 4, CELL * 4, 4), np.uint8)
    second = np.zeros((CELL * 4, CELL * 4, 3), np.uint8)
    for kind in range(2):
        rng = np.random.default_rng(41 + kind)
        stir = [billows(rng, 3.0) for _ in range(3)]
        torn, fine = billows(rng, 2.5), billows(rng, 2.0)
        for frame in range(8):
            age = frame / 7.0
            # The air's eddies pull the cloud further out of shape as it ages.
            pull = (0.10 + 0.17 * age) * SIZE / 2.0
            where = [
                np.clip((axis + 1.0) * SIZE / 2.0 + pull * np.roll(eddy, frame * 2, 0), 0, SIZE - 1).astype(np.int32)
                for axis, eddy in zip((y, x, z), stir)]
            u, v, w = (place / SIZE * 2.0 - 1.0 for place in where)
            out = np.sqrt((v / (0.30 + 0.16 * age)) ** 2 + (w / (0.34 + 0.16 * age)) ** 2 + (u / (0.62 + 0.14 * age)) ** 2)
            # Where a field of noise crosses nought is a sheet: crumpled, and thin.
            threads = np.exp(-(torn[tuple(where)] / (0.55 - 0.2 * age)) ** 2)
            body = np.clip(1.15 - out, 0.0, 1.0) * (0.25 * (1.0 - age) + threads) * np.clip(0.9 + 0.5 * fine - 0.4 * age, 0.0, 1.6)
            edge = np.clip((1.0 - np.maximum(np.maximum(abs(x), abs(y)), abs(z))) * 5.0, 0.0, 1.0)
            number = kind * 8 + frame
            place = (slice(number // 4 * CELL, (number // 4 + 1) * CELL), slice(number % 4 * CELL, (number % 4 + 1) * CELL))
            first[place], second[place] = lit_from_all_sides((body * edge * (0.75 - 0.4 * age)).astype(np.float32))
    return first, second


def dust() -> tuple[np.ndarray, np.ndarray]:
    rng = np.random.default_rng(17)
    coarse, fine = billows(rng, 2.6), billows(rng, 2.1)
    at = (np.arange(SIZE) + 0.5) / SIZE * 2.0 - 1.0
    y, x, z = np.meshgrid(at, at, at, indexing="ij")  # y down, z towards the viewer
    first = np.zeros((CELL * 4, CELL * 4, 4), np.uint8)
    second = np.zeros((CELL * 4, CELL * 4, 3), np.uint8)
    for frame in range(FRAMES):
        age = frame / (FRAMES - 1)
        out = np.sqrt(x * x + (y * 1.12) ** 2 + z * z) / (0.62 + 0.2 * age)
        turned = 0.6 * np.roll(coarse, (-frame * 2, frame), (0, 1)) + 0.4 * np.roll(fine, (-frame * 3, -frame), (0, 2))
        body = 1.0 - out + turned * (0.2 + 0.1 * age)
        density = np.clip((body - 0.12 * age) * 2.6, 0.0, 1.0) * (1.0 - 0.55 * age)
        density *= np.clip((1.0 - np.maximum(np.maximum(abs(x), abs(y)), abs(z))) * 8.0, 0.0, 1.0)
        place = (slice(frame // 4 * CELL, (frame // 4 + 1) * CELL), slice(frame % 4 * CELL, (frame % 4 + 1) * CELL))
        first[place], second[place] = lit_from_all_sides(density)
    return first, second


def spatter() -> np.ndarray:
    """Normals in red and green, a shade in blue, cover in alpha."""
    rng = np.random.default_rng(5)
    sheet = np.zeros((CELL * 2, CELL * 2, 4), np.float32)
    sheet[..., :2] = 0.5
    grid = np.arange(CELL) + 0.5
    for cell in range(4):
        height = np.zeros((CELL, CELL), np.float32)
        shade = np.full((CELL, CELL), 0.5, np.float32)
        heading = rng.uniform(0.0, 2.0 * np.pi)
        for _ in range(230):
            # Many specks for each blob, strung out along the throw.
            radius = min(0.8 * rng.pareto(1.7) + 0.7, 7.0)
            far = rng.normal(0.0, 0.19, 2) * (1.25, 0.75) * (1.0 - radius / 40.0)
            turn = np.array([[np.cos(heading), -np.sin(heading)], [np.sin(heading), np.cos(heading)]])
            cx, cy = (turn @ far + 0.5) * CELL
            if not (16 < cx < CELL - 16 and 16 < cy < CELL - 16):
                continue
            tilt = heading + rng.normal(0.0, 0.5)
            dx, dy = grid[None, :] - cx, grid[:, None] - cy
            along, across = dx * np.cos(tilt) + dy * np.sin(tilt), dy * np.cos(tilt) - dx * np.sin(tilt)
            angle = np.arctan2(across, along)
            ragged = 1.0 + 0.1 * np.sin(angle * 2.0 + rng.uniform(0, 6)) + 0.05 * np.sin(angle * 5.0 + rng.uniform(0, 6))
            away = np.hypot(along / rng.uniform(1.0, 2.1), across) / (radius * ragged)
            lump = np.sqrt(np.clip(1.0 - away * away, 0.0, 1.0)) * radius
            shade = np.where(lump > height, rng.uniform(0.25, 1.0), shade)
            height = np.maximum(height, lump)
        slope_y, slope_x = np.gradient(height)
        normal = np.stack([-slope_x, slope_y, np.full_like(slope_x, 0.8)], 2)
        normal /= np.linalg.norm(normal, axis=2, keepdims=True)
        place = (slice(cell // 2 * CELL, (cell // 2 + 1) * CELL), slice(cell % 2 * CELL, (cell % 2 + 1) * CELL))
        sheet[place] = np.dstack([normal[..., 0] * 0.5 + 0.5, normal[..., 1] * 0.5 + 0.5, shade, np.clip(height * 1.1, 0.0, 1.0)])
    return np.clip(sheet * 255.0 + 0.5, 0, 255).astype(np.uint8)


def snow() -> np.ndarray:
    """As spatter(), but dry: a few crumbling clumps, hundreds of grains, and
    the finest between them only as a thin veil."""
    rng = np.random.default_rng(9)
    sheet = np.zeros((CELL * 2, CELL * 2, 4), np.float32)
    at = (np.arange(CELL) + 0.5) / CELL * 2.0 - 1.0
    away = np.hypot(at[None, :], at[:, None])
    for cell in range(4):
        height = np.zeros((CELL, CELL), np.float32)
        shade = np.full((CELL, CELL), 0.8, np.float32)
        for _ in range(1500):
            radius = min(0.55 * rng.pareto(2.1) + 0.55, 6.0)
            cx, cy = (rng.normal(0.0, 0.17, 2) + 0.5) * CELL
            reach = int(radius * 1.6) + 2
            if not (16 < cx < CELL - 16 and 16 < cy < CELL - 16):
                continue
            box = (slice(int(cy) - reach, int(cy) + reach + 1), slice(int(cx) - reach, int(cx) + reach + 1))
            dy, dx = np.mgrid[box] + 0.5
            dx, dy = dx - cx, dy - cy
            angle = np.arctan2(dy, dx)
            ragged = 1.0 + 0.22 * np.sin(angle * 3.0 + rng.uniform(0, 6)) + 0.16 * np.sin(angle * 7.0 + rng.uniform(0, 6))
            lump = np.sqrt(np.clip(1.0 - (np.hypot(dx, dy) / (radius * ragged)) ** 2, 0.0, 1.0)) * radius
            shade[box] = np.where(lump > height[box], rng.uniform(0.65, 1.0), shade[box])
            height[box] = np.maximum(height[box], lump)
        slope_y, slope_x = np.gradient(height)
        normal = np.stack([-slope_x, slope_y, np.full_like(slope_x, 0.9)], 2)
        normal /= np.linalg.norm(normal, axis=2, keepdims=True)
        soft = np.asarray(Image.fromarray(rng.random((14, 14)).astype(np.float32)).resize((CELL, CELL), Image.BICUBIC))
        veil = 0.42 * np.clip(1.0 - away * 1.15, 0.0, 1.0) ** 1.5 * np.clip(soft * 1.6 - 0.2, 0.0, 1.0)
        place = (slice(cell // 2 * CELL, (cell // 2 + 1) * CELL), slice(cell % 2 * CELL, (cell % 2 + 1) * CELL))
        sheet[place] = np.dstack([normal[..., 0] * 0.5 + 0.5, normal[..., 1] * 0.5 + 0.5, shade, np.maximum(np.clip(height, 0.0, 1.0), veil)])
    return np.clip(sheet * 255.0 + 0.5, 0, 255).astype(np.uint8)


def main() -> None:
    if len(sys.argv) != 2 or not Path(sys.argv[1]).is_dir():
        sys.exit(__doc__)
    folder = Path(sys.argv[1])
    first, second = dust()
    Image.fromarray(first, "RGBA").save(folder / "dust_right_left_up_cover.png")
    Image.fromarray(second, "RGB").save(folder / "dust_down_front_back.png")
    first, second = wisps()
    Image.fromarray(first, "RGBA").save(folder / "wisps_right_left_up_cover.png")
    Image.fromarray(second, "RGB").save(folder / "wisps_down_front_back.png")
    Image.fromarray(spatter(), "RGBA").save(folder / "spatter.png")
    Image.fromarray(snow(), "RGBA").save(folder / "snow.png")


if __name__ == "__main__":
    main()
