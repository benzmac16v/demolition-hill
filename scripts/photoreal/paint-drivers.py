#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Paints the Ultra preset's derby drivers.

Usage: paint-drivers.py <work folder of build-drivers.py> <game/assets/photoreal/drivers> [numbers...]

Writes driver_N.webp (colour; how see-through hair is, and elsewhere where the
second of somebody's two colours goes, which is where it isn't solid) and
driver_N_detail.webp (R, G = which way it leans, B = where the first colour
goes, A = roughness), copies the meshes and gathers the motions in
drivers.json. Skin, folds and shirts are done by paint-crowd.py; overalls,
helmets, gloves and harness are painted here, with no maker's name on any.
"""
import importlib.util
import json
import multiprocessing
import pathlib
import shutil
import sys

import numpy as np
from PIL import Image

spec = importlib.util.spec_from_file_location("paint_crowd", pathlib.Path(__file__).parent / "paint-crowd.py")
crowd = importlib.util.module_from_spec(spec)
spec.loader.exec_module(crowd)
from_crowd = ("SIZE", "DETAIL", "HEAD", "BODY", "CLOTHES", "LOWER", "SHOES", "HAIR", "EYES", "GLASSES", "HANDS", "GREY")
SIZE, DETAIL, HEAD, BODY, CLOTHES, LOWER, SHOES, HAIR, EYES, GLASSES, HANDS, GREY = (getattr(crowd, n) for n in from_crowd)
SHELL, LINING, TRIM, FRAME, LENS, WEBBING, BUCKLE = range(20, 27)  # as build-drivers.py
ROUGH = {**crowd.ROUGH, LINING: 0.95, TRIM: 0.6, FRAME: 0.5, LENS: 0.1, WEBBING: 0.75, BUCKLE: 0.35}
LEATHER = [(0.035, 0.032, 0.03), (0.05, 0.045, 0.042), (0.2, 0.12, 0.06), (0.03, 0.03, 0.033), (0.045, 0.04, 0.04), (0.17, 0.11, 0.06)]
DIRT, GREASE = np.array([0.24, 0.175, 0.115]), np.array([0.035, 0.03, 0.026])


def grid(size):
    w, h = size
    return np.meshgrid((np.arange(w) + 0.5) / w, 1.0 - (np.arange(h) + 0.5) / h)


def rough_noise(shape, cells, seed, steps=6):
    """Big blots with small ones on them, 0-1 and mostly near a half."""
    total, much = np.zeros(shape), 0.0
    for k in range(steps):
        if cells * 2 ** k > max(shape) / 2:
            break
        total += crowd.noise(shape, cells * 2 ** k + k, seed * 13 + k) * 0.62 ** k
        much += 0.62 ** k
    return total / much


def over(field, edge, soft):
    return np.clip((field - edge) / soft, 0, 1)


def still_dyed(before, after, clear):
    """How much of a colour that's `clear` of dirt by so much takes the dye.
    The shader multiplies it all, so what is dirt has to be kept out of it."""
    light = np.array([0.3, 0.59, 0.11])
    return np.clip(clear * (before @ light) / np.maximum(after @ light, 1e-3), 0, 1)


def stained(rgb, seed, dirt=0.35, grease=0.4):
    """A season of wiping hands on it: the colour, how much of it still takes a
    dye, and how greasy it is."""
    clean = rgb
    shape = rgb.shape[:2]
    a = over(rough_noise(shape, 4, seed + 70), 0.44, 0.3)[..., None] * dirt
    b = over(rough_noise(shape, 7, seed + 72), 0.6, 0.12)[..., None] * grease
    rgb = rgb * (1 - a) + DIRT * a
    rgb = rgb * (1 - b) + GREASE * b
    return rgb, still_dyed(clean, rgb, ((1 - a) * (1 - b))[..., 0]), b[..., 0]


def overall(recipe, size, given, info, seed, top):
    """(colour, where the first and the second dye go, roughness)"""
    at = crowd.Pattern(size, given["box"], top)
    shape = at.x.shape
    neck = info["neck"]
    rng = np.random.default_rng(seed + 90)
    twill = 1.0 + 0.07 * np.sin((at.x + at.y) * 2 * np.pi / 0.0036)
    rgb = np.repeat((GREY * (1 + 0.14 * crowd.cloudy(shape, 7, seed)) * twill * (1 + 0.08 * (rng.random(shape) - 0.5)))[..., None], 3, axis=2)
    second, dark = np.zeros(shape), np.ones(shape)
    line = crowd.line
    if top:
        x0, y0, x1, y1 = info["sleeve"]
        way = np.array([x1 - x0, y1 - y0]) / np.hypot(x1 - x0, y1 - y0)
        side = np.abs(at.x)
        along, off = (side - x0) * way[0] + (at.y - y0) * way[1], (side - x0) * -way[1] + (at.y - y0) * way[0]
        if recipe["stripe"] == "arms":
            band = np.clip((0.024 - np.abs(off - 0.012)) / 0.001, 0, 1) * (along > -0.1)
            second = np.maximum(second, band)
            dark *= 1 - 0.45 * line(np.abs(off - 0.012) - 0.027, 0.0008) * (along > -0.1)
            # And across the chest.
            high = np.clip((0.022 - np.abs(at.y - (neck[1] - 0.24))) / 0.001, 0, 1) * (side < 0.24)
            second = np.maximum(second, high)
        elif recipe["stripe"] == "yoke":
            edge = at.y - (neck[1] - 0.15 + 0.25 * np.clip(side - 0.05, 0, 0.2))
            second = np.clip(edge / 0.001, 0, 1) * (along < 0.34)
            dark *= 1 - 0.5 * line(edge, 0.0011) * (along < 0.34)
        # The zip, in its placket; seams; cuffs; chest pockets.
        front = at.front & (at.y < neck[1] + 0.04)
        dark *= np.where(front, 1 - 0.4 * line(side - 0.019, 0.0006), 1)
        teeth = front & (side < 0.0032)
        rgb = np.where(teeth[..., None], np.array([0.4, 0.38, 0.33]) * (0.55 + 0.45 * (np.mod(at.y / 0.003, 1.0) < 0.5))[..., None], rgb)
        second = np.where(teeth, 0, second)
        dark *= 1 - 0.3 * line(side - 0.185, 0.0009) * (at.y > neck[1] - 0.2)
        for s in (-1, 1):
            px, py = at.x - s * 0.1, at.y - (neck[1] - 0.2)
            slot = np.hypot(np.clip(np.abs(px * 0.95 + py * 0.3) - 0.055, 0, None), py * 0.95 - px * 0.3)
            dark *= np.where(at.front, 1 - 0.55 * line(slot, 0.0016), 1)
        # A name on an oval that nobody could read from a car's length away.
        px, py = (at.x + 0.1) / 0.046, (at.y - (neck[1] - 0.15)) / 0.02
        badge = at.front & (px * px + py * py < 1)
        script = badge & (np.abs(py + 0.35 * np.sin(px * 13 + seed) * np.cos(px * 5.0)) < 0.16) & (np.abs(px) < 0.72)
        rgb = np.where(badge[..., None], np.array([0.56, 0.54, 0.49]), rgb)
        rgb = np.where((script | (badge & (px * px + py * py > 0.84)))[..., None], np.array([0.16, 0.03, 0.03]), rgb)
        plain = badge | teeth
    else:
        side = np.abs(at.x)
        dark *= 1 - 0.3 * line(side - 0.008, 0.0009)
        knee = given["box"][1] + (info["waist"] - given["box"][1]) * 0.48
        patch = np.maximum(np.abs(side - 0.12) - 0.075, np.abs(at.y - knee) - 0.13)
        dark *= np.where(at.front, 1 - 0.35 * line(patch, 0.0009), 1)
        plain = np.zeros(shape, dtype=bool)
    rgb, clean, b = stained(rgb * dark[..., None], seed, 0.3 if top else 0.45)
    clean = clean * ~plain
    return rgb, clean * (1 - second), clean * second, np.clip(0.9 - 0.25 * b, 0, 1)


def helmet(size, seed, full):
    """(colour, the two dyes, roughness, and how far its chips stand in)"""
    u, v = grid(size)
    x, y = (u - 0.5) / 0.49, (v - 0.5) / 0.49  # y toward the brow
    down = np.hypot(x, y)  # 0 on the crown, 1 past the rim
    about = np.arctan2(x, y)
    shape = x.shape
    wide = x * 1.0  # nearly metres/0.34 near the crown
    second, third = np.zeros(shape), np.zeros(shape)
    step = lambda d: np.clip(d / 0.006, 0, 1)
    design = seed % 6
    if design == 1:
        second = step(0.062 - np.abs(np.abs(wide) - 0.105))
    elif design == 3:
        second = step(0.15 - np.abs(wide))
        third = step(0.014 - np.abs(np.abs(wide) - 0.185))
    elif design == 4:
        edge = down - 0.5 - 0.06 * np.cos(about)
        second = step(edge)
        third = step(0.013 - np.abs(edge))
    elif design == 5:
        second = step(0.045 - np.abs(down - 0.56))
        third = step(0.15 - down)
    elif design == 0:
        third = step(0.016 - np.abs(np.abs(wide) - 0.03)) * (y < 0.75)
    white = np.array([0.6, 0.58, 0.53])
    rgb = np.full((*shape, 3), GREY) * (1 - third[..., None]) + white * third[..., None]
    first = (1 - second) * (1 - third)
    second = second * (1 - third)
    # Chips to the primer, scratches, and dust on top.
    rng = np.random.default_rng(seed + 300)
    # Small and sharp-edged, a few together where it's been knocked.
    chips = over(rough_noise(shape, 64, seed + 301), 0.74, 0.008) * over(rough_noise(shape, 5, seed + 302, 3), 0.44, 0.2)
    scratch = np.zeros(shape)
    for _ in range(46):
        cx, cy, a, bend, long = rng.uniform(-0.9, 0.9), rng.uniform(-0.9, 0.9), rng.uniform(0, np.pi), rng.uniform(-1, 1), rng.uniform(0.03, 0.2)
        s, t = (x - cx) * np.cos(a) + (y - cy) * np.sin(a), -(x - cx) * np.sin(a) + (y - cy) * np.cos(a)
        scratch = np.maximum(scratch, np.clip(1 - np.abs(t - bend * s * s) / 0.0035, 0, 1) * (np.abs(s) < long) * rng.uniform(0.3, 1))
    worn, clean = np.maximum(chips, scratch * 0.55), rgb
    rgb = rgb * (1 - worn[..., None]) + np.array([0.3, 0.29, 0.27]) * worn[..., None]
    dust = (0.02 + 0.3 * over(rough_noise(shape, 4, seed + 303), 0.45, 0.4) + 0.16 * over(down, 0.6, 0.5)) * (0.8 if full else 1.0)
    rgb = rgb * (1 - dust[..., None]) + DIRT * dust[..., None]
    keep = still_dyed(clean, rgb, (1 - worn) * (1 - dust))
    return rgb, first * keep, second * keep, np.clip(0.2 + 0.55 * dust + 0.3 * worn + 0.08 * rough_noise(shape, 8, seed + 305), 0, 1), chips


def small_gear(part, size, seed):
    """(colour, first dye, second dye, roughness)"""
    u, v = grid(size)
    shape = u.shape
    none, rough = np.zeros(shape), np.full(shape, ROUGH[part])
    speck = rough_noise(shape, 9, seed + part)
    if part == LENS:
        # Smoked, with mud that was wiped once.
        mud = over(rough_noise(shape, 24, seed + 400, 3), 0.74, 0.03) * 0.8 + 0.025 * over(rough_noise(shape, 4, seed + 401), 0.4, 0.4)
        rgb = np.array([0.012, 0.011, 0.010]) * (1 - mud[..., None]) + DIRT * mud[..., None]
        return rgb, none, none, np.clip(0.07 + mud, 0, 1)
    if part == WEBBING:
        rib = 0.8 + 0.2 * np.cos(u * 2 * np.pi * 14)
        weave = rib * (0.9 + 0.1 * np.cos(v * 2 * np.pi * 90)) * (0.8 + 0.35 * speck)
        rgb = np.repeat((GREY * weave)[..., None], 3, axis=2)
        edge = (u < 0.07) | (u > 0.93)
        rgb = np.where(edge[..., None], rgb * 0.8, rgb)
        # The bottom third is the goggles' elastic: black, a stripe along it.
        strap = v < 0.32
        across = v / 0.3
        rgb = np.where(strap[..., None], np.repeat((0.05 * (0.8 + 0.4 * speck))[..., None], 3, axis=2), rgb)
        mark = strap & (np.abs(across - 0.5) < 0.16)
        rgb = np.where(mark[..., None], GREY, rgb)
        dirt = 0.5 * over(rough_noise(shape, 4, seed + 410), 0.45, 0.3)
        clean = rgb
        rgb = rgb * (1 - dirt[..., None]) + DIRT * dirt[..., None]
        keep = still_dyed(clean, rgb, 1 - dirt)
        return rgb, (~strap) * keep, mark * keep, rough
    if part == BUCKLE:
        rgb = np.full((*shape, 3), 0.55) * (0.75 + 0.4 * speck)[..., None]
        middle = np.hypot(u - 0.5, v - 0.5) < 0.24
        return np.where(middle[..., None], np.array([0.35, 0.02, 0.015]), rgb), none, none, rough
    base = {LINING: 0.022, TRIM: 0.028, FRAME: 0.024}[part]
    dust = over(speck, 0.45, 0.5)[..., None] * (0.15 if part == LINING else 0.35)
    return np.full((*shape, 3), base) * (1 - dust) + DIRT * dust, none, none, np.clip(rough + dust[..., 0], 0, 1)


def paint(info, path, work, number):
    # Borrowed by paint-crowd.py's own names.
    push, folds = crowd.hung(work, number)
    sheet, detail = np.zeros((SIZE, SIZE, 4)), np.zeros((DETAIL, DETAIL, 4))
    sheet[..., :3], sheet[..., 3] = 0.1, 1.0
    detail[..., :2], detail[..., 3] = 0.5, 0.9
    for key, (x, y, w, h) in info["rects"].items():
        part, given = int(key), info["pictures"][key]
        box = [round(n * SIZE) for n in (x, y, w, h)]
        size, small = (box[2], box[3]), [n * DETAIL // SIZE for n in box]
        shape = size[::-1]
        solid, first, second, rough, chips = np.ones(shape), np.zeros(shape), np.zeros(shape), np.full(shape, ROUGH.get(part, 0.5)), None
        if part == SHELL:
            rgb, first, second, rough, chips = helmet(size, number, info["helmet"] == "full")
        elif part >= SHELL:
            rgb, first, second, rough = small_gear(part, size, number)
        elif part in (HEAD, HANDS, BODY):
            rgb = crowd.skin(given["albedo"], given.get("crop"), size)
            if part == BODY:
                rgb = crowd.covered_up(rgb)
            if part == HEAD:
                rgb = crowd.paint_head(rgb, info, work)
            if part == HANDS and info["gloves"]:
                light = rgb @ np.array([0.3, 0.6, 0.1])
                fine = np.clip(light / np.maximum(crowd.blurred(light, 12), 0.01), 0.6, 1.3)
                rgb = np.array(LEATHER[number]) * (fine * (0.75 + 0.6 * rough_noise(shape, 6, number + 7)))[..., None]
                rough[:] = 0.62
            elif part == HANDS:
                rgb, _, _ = stained(rgb, number, 0.3, 0.55)
        elif part in (CLOTHES, LOWER) and given["kind"] in ("overall", "trousers", "slim") and info["cloth"]["kind"] == "overall":
            rgb, first, second, rough = overall(info["cloth"], size, given, info, number, part == CLOTHES)
        elif part == CLOTHES:
            art = crowd.motif(info["cloth"]["print"], number) if info["cloth"].get("print") else None
            rgb, first, rough = crowd.shirt(info["cloth"], size, given["box"], info["neck"], given["kind"], number, art)
            rgb, clean, _ = stained(rgb, number, 0.25, 0.3)
            first = first * clean
        elif part == LOWER:
            rgb, first, rough = crowd.trousers(info["lower"], size, given["box"], info["waist"], number, given["box"][1] + 0.01)
        elif part == HAIR:
            rgb, solid = crowd.strands(size, info["tone"], number)
        else:
            rgba = np.asarray(crowd.picture(given["albedo"], size)) / 255.0
            rgb = crowd.decode(rgba[..., :3])
            if part == GLASSES:
                rgb = np.repeat(rgb.mean(axis=2, keepdims=True), 3, axis=2) * 0.22
            if part == SHOES:
                rgb, _, _ = stained(rgb * 0.8, number, 0.5, 0.3)
        there = (slice(small[1], small[1] + small[3]), slice(small[0], small[0] + small[2]))
        shrink = lambda a: np.asarray(Image.fromarray((np.asarray(a, dtype=np.float64).clip(0, 1) * 255).astype(np.uint8)).resize((small[2], small[3]), Image.BOX)) / 255.0
        lean = np.zeros((small[3], small[2], 2)) + 0.5
        if part in (HEAD, BODY, HANDS):
            dy, dx = np.gradient(shrink(crowd.encode(rgb) @ np.array([0.3, 0.6, 0.1])))
            lean = np.dstack([0.5 - dx * 2.4, 0.5 + dy * 2.4]).clip(0.2, 0.8)
        if chips is not None:
            dy, dx = np.gradient(shrink(chips))
            lean = np.dstack([0.5 + dx * 0.35, 0.5 - dy * 0.35]).clip(0.2, 0.8)
        if part in (CLOTHES, LOWER):
            worn, light = crowd.creases((small[3], small[2]), part + number * 3)
            lean = (lean + push[there] * 1.1 + worn * 0.3).clip(0.04, 0.96)
            deep = np.asarray(Image.fromarray(((folds[there] * (0.88 + 0.16 * light) / 1.3).clip(0, 1) * 255).astype(np.uint8)).resize(size, Image.BICUBIC)) / 255.0 * 1.3
            rgb = rgb * deep[..., None]
        sheet[box[1]:box[1] + box[3], box[0]:box[0] + box[2]] = np.dstack([rgb, solid if part == HAIR else 1.0 - second])
        detail[there] = np.dstack([lean, shrink(first), shrink(rough)])
    sheet[..., :3] = crowd.encode(sheet[..., :3])
    Image.fromarray((sheet.clip(0, 1) * 255).round().astype(np.uint8), "RGBA").save(path, quality=86, method=6, exact=True)
    Image.fromarray((detail.clip(0, 1) * 255).round().astype(np.uint8), "RGBA").save(path.with_name(path.stem + "_detail.webp"), quality=86, method=6, exact=True)


def main():
    work, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    found = sorted(int(p.stem.split("_")[1]) for p in work.glob("driver_*.json"))
    infos = {n: json.loads((work / f"driver_{n}.json").read_text()) for n in found}
    for n in found:
        # Where paint-crowd.py looks for them.
        for kind in ("folds", "shade"):
            shutil.copy(work / f"driver_{n}_{kind}.png", work / f"person_{n}_{kind}.png")
    with multiprocessing.Pool(3) as pool:
        pool.starmap(paint, [(infos[n], out / f"driver_{n}.webp", work, n) for n in [int(a) for a in sys.argv[3:]] or found])
    for n in found:
        shutil.copy(work / f"driver_{n}.glb", out)
        for name, settings in ((f"driver_{n}.webp", crowd.IMPORT), (f"driver_{n}_detail.webp", crowd.IMPORT), (f"driver_{n}.glb", crowd.MESH_IMPORT)):
            if not (out / (name + ".import")).exists():
                (out / (name + ".import")).write_text(settings)
    people = [{**{k: infos[n][k] for k in ("pivot", "woman", "helmet", "gloves", "bones", "rows", "matrices")}, "number": n, "suited": infos[n]["cloth"]["kind"] == "overall"} for n in found]
    (out / "drivers.json").write_text(json.dumps({"people": people}))


if __name__ == "__main__":
    main()
