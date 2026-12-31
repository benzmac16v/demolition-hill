#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Puts each person's skin, clothes and hair on one texture for the game.

Usage: paint-crowd.py <work folder of build-crowd.py> <game/assets/photoreal/fair/people>

Writes person_N.webp (colour, and see-through hair), person_N_detail.webp
(R, G = which way the cloth leans, folds and all, B = where a shirt or hat takes a dye,
A = roughness), copies the meshes and gathers the motions in crowd.json.
Printed logos on the source clothes are painted out.
"""
import json
import multiprocessing
import pathlib
import shutil
import sys

import numpy as np
from PIL import Image, ImageFilter

SIZE, DETAIL = 2048, 1024
HEAD, BODY, CLOTHES, LOWER, SHOES, HAIR, EYES, BROWS, HAT, BEARD, HANDS = range(11)
ROUGH = {HEAD: 0.52, BODY: 0.58, CLOTHES: 0.92, LOWER: 0.92, SHOES: 0.5, HAIR: 0.6, EYES: 0.12, BROWS: 0.8, HAT: 0.9, BEARD: 0.45, HANDS: 0.58}
# x and y from, to, of what's printed on them, as shares of the picture.
LOGOS = {
    "male_casualsuit04": [(0.48, 0.06, 0.65, 0.25)], "male_casualsuit02": [(0.48, 0.07, 0.65, 0.25)],
    "female_casualsuit01": [(0.68, 0.13, 0.89, 0.34)], "female_casualsuit02": [(0.68, 0.13, 0.89, 0.34)],
    "male_casualsuit06": [(0.17, 0.08, 0.3, 0.19), (0.42, 0.07, 0.65, 0.23)],
}


def is_shirt(name, x, y, rgb):
    """The part that takes a dye, by where it is on the pattern."""
    if name in ("male_casualsuit04", "male_casualsuit02", "male_casualsuit06"):
        return (y < 0.41) | ((x > 0.76) & (y > 0.0) & ("suit06" not in name))
    if name in ("female_casualsuit01", "female_casualsuit02"):
        return (y < 0.427) & ~((x > 0.72) & (y > 0.4) & (name == "female_casualsuit02")) | ((x > (0.742 if name.endswith("1") else 0.735)) & (y > 0.55) & (y < 0.885))
    if name == "male_casualsuit03":
        red = Image.fromarray(((rgb[..., 0] - rgb[..., 2]) * 127 + 128).clip(0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(9))
        return np.asarray(red) > 130
    if "fisherman" in name:
        return np.ones_like(x, dtype=bool)
    return np.zeros_like(x, dtype=bool)


def picture(path, size, mode="RGBA"):
    return Image.open(path).convert(mode).resize(size, Image.LANCZOS)


def smooth_noise(size, cells, seed):
    grid = np.random.default_rng(seed).random((cells, cells)) * 255
    return np.asarray(Image.fromarray(grid.astype(np.uint8)).resize(size, Image.BICUBIC)) / 255.0


def plaid(x, y, tint):
    """Flannel: crossing bands, woven."""
    tint = np.array(tint)[None, None, :] ** (1 / 2.2)
    def band(t):
        t = np.mod(t * 15.0, 1.0)
        return ((t < 0.36) * 1.0 + ((t > 0.52) & (t < 0.57)) * 0.55 + ((t > 0.79) & (t < 0.84)) * 0.55)
    dark = (band(x) + band(y)) / 2
    fine = (np.mod(x * 15.0, 1.0) > 0.66) & (np.mod(x * 15.0, 1.0) < 0.69) | (np.mod(y * 15.0, 1.0) > 0.66) & (np.mod(y * 15.0, 1.0) < 0.69)
    cloth = tint * (1.12 - 0.9 * dark[..., None])
    return np.where(fine[..., None], cloth * 0.4 + 0.42, cloth)


def clothes(name, path, normal, size, colour):
    rgb = np.asarray(picture(path, size, "RGB")) / 255.0
    height, width = rgb.shape[:2]
    y, x = np.mgrid[0:height, 0:width]
    x, y = x / width, y / height
    short = name.split("/")[-1]
    rgb = rgb.copy()
    mask = is_shirt(short, x, y, rgb)
    for x0, y0, x1, y1 in LOGOS.get(short, []):
        # A plain patch of the same cloth: its average, with the weave put back.
        a, b, c, d = int(x0 * width), int(y0 * height), int(x1 * width), int(y1 * height)
        rgb[b:d, a:c] = np.median(rgb[b:d, a:c].reshape(-1, 3), axis=0)
    shade = rgb @ np.array([0.3, 0.55, 0.15])
    folder = pathlib.Path(path).parent
    ao = next(iter(folder.glob("*_ao.png")), None)
    light = np.asarray(picture(ao, size, "L")) / 255.0 if ao else np.ones_like(shade)
    if mask.any():
        middle = np.median(shade[mask])
        plain = np.clip(0.74 * (shade / max(middle, 0.05)) ** 0.8, 0.0, 0.95)
        # Coloured piping goes darker than the cloth.
        piping = (rgb[..., 0] - rgb[..., 2] > 0.2) & mask
        plain = np.where(piping, 0.5, plain)
        if colour is not None:
            rgb = np.where(mask[..., None], plaid(x, y, colour) * (0.9 + 0.1 * smooth_noise(size, 90, 3)[..., None]), rgb)
            mask = np.zeros_like(mask)
        else:
            rgb = np.where(mask[..., None], plain[..., None], rgb)
    if "worksuit" in short:
        # Washed-out denim, not a new boiler suit.
        denim = rgb[..., 2] - rgb[..., 0] > 0.12
        rgb = np.where(denim[..., None], (shade[..., None] * 0.55 + rgb * 0.45) * np.array([0.56, 0.6, 0.68]) * (0.8 + 0.4 * smooth_noise(size, 14, 5)[..., None]), rgb)
    # Washed many times: less colour than the source's studio cottons.
    grey = (rgb @ np.array([0.3, 0.59, 0.11]))[..., None]
    if colour is None:
        rgb = grey + (rgb - grey) * 0.68
    rgb = rgb * (0.45 + 0.55 * light[..., None])
    return rgb.clip(0, 1), mask


def creases(size, seed):
    """Folds: ridged noise pulled long, as (lean, how light it is in them)."""
    wide, high = size
    y, x = np.mgrid[0:high, 0:wide]
    total = np.zeros((high, wide))
    for k, (cells, amount) in enumerate(((5, 1.0), (11, 0.55), (23, 0.22))):
        bend = smooth_noise(size, 4, seed + 50 + k) * 90
        n = smooth_noise(size, cells, seed + k)
        n = n[np.clip(y + (bend * 0.4).astype(int), 0, high - 1), np.clip((x * 0.6 + bend).astype(int), 0, wide - 1)]
        total += amount * (1.0 - np.abs(n * 2 - 1)) ** 2.2
    total /= total.max()
    dy, dx = np.gradient(np.asarray(Image.fromarray((total * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2))) / 255.0)
    return np.dstack([-dx, dy]) * 9.0, total ** 0.7


def blurred(picture, by):
    return np.asarray(Image.fromarray((picture.clip(0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(by))) / 255.0


def hung(work, number):
    """The folds drape.py found, as (lean, how light it is in them), over the
    whole layout. Where two layers met there's only noise: that's calmed, and
    so is the shade an arm throws on a side it won't always lie against."""
    lean = np.asarray(Image.open(work / f"person_{number}_folds.png").convert("RGB")) / 255.0
    shade = np.asarray(Image.open(work / f"person_{number}_shade.png").convert("L")) / 255.0
    steep = blurred(np.hypot(lean[..., 0] - 0.5, lean[..., 1] - 0.5) * 1.6, 5)
    calm = np.clip((steep - 0.22) / 0.2, 0, 1)[..., None]
    push = (lean[..., :2] - 0.5) * (1.0 - 0.85 * calm)
    # Creases are darker than what's round them, whatever that is, and what
    # leans from its surroundings lies in or beside one.
    small = blurred(shade, 1.5) - blurred(shade, 14)
    ridge = blurred(np.clip(0.5 + (np.gradient(push[..., 0], axis=1) - np.gradient(push[..., 1], axis=0)) * 1.6, 0, 1), 1.2)
    light = np.clip(1.0 + small * 0.5 * (1.0 - calm[..., 0]) + (ridge - 0.5) * 0.8 * (1.0 - calm[..., 0]), 0.62, 1.15)
    return push, light


def hat(kind, size):
    w, h = size
    y, x = np.mgrid[0:h, 0:w]
    u, v = x / w, 1.0 - y / h
    weave = 0.94 + 0.06 * smooth_noise(size, 64, 1)
    if kind == "cap":
        seam = np.minimum(np.abs(np.mod(u * 6 + 0.5, 1.0) - 0.5), 1.0) < 0.03
        shade = np.where((v > 0.44) & seam, 0.55, 0.74) * weave
        shade = np.where((v < 0.4) & (np.mod(v * 40, 1.0) < 0.18), shade * 0.85, shade)
        # Mesh-back trucker cap: pale front panels.
        front = (v > 0.44) & (np.abs(u - 0.5) > 0.32)
        rgb = np.repeat(np.where(front, 0.86 * weave, shade)[..., None], 3, axis=2)
        return rgb, (~front) * 1.0
    felt = np.array([0.46, 0.36, 0.25]) * weave[..., None]
    band = (v > 0.36) & (v < 0.46)
    felt = np.where(band[..., None], np.array([0.12, 0.08, 0.05]), felt)
    return felt, np.zeros((h, w))


def cup(size):
    w, h = size
    y, x = np.mgrid[0:h, 0:w]
    v = 1.0 - y / h
    rgb = np.ones((h, w, 3)) * np.array([0.88, 0.86, 0.82])
    rgb[(v > 0.3) & (v < 0.62)] = [0.68, 0.07, 0.05]
    rgb[(v > 0.65) & (v < 0.68)] = [0.68, 0.07, 0.05]
    rgb[v > 0.965] = [0.28, 0.13, 0.05]
    return rgb


def paint(info, path, work, number):
    push, folds = hung(work, number)
    sheet = np.zeros((SIZE, SIZE, 4))
    sheet[..., :3], sheet[..., 3] = 0.4, 1.0
    detail = np.zeros((DETAIL, DETAIL, 4))
    detail[..., :2], detail[..., 3] = 0.5, 0.9
    for key, (x, y, w, h) in info["rects"].items():
        part, given = int(key), info["pictures"][key]
        box = [round(n * SIZE) for n in (x, y, w, h)]
        size = (box[2], box[3])
        alpha, mask = np.ones(size[::-1]), np.zeros(size[::-1])
        if part == HAT:
            rgb, mask = hat(given["hat"], size)
        elif part == BEARD:
            rgb = cup(size)
        elif part in (HEAD, HANDS):
            u0, v0, u1, v1 = given["crop"]
            whole = Image.open(given["albedo"]).convert("RGB")
            wide, high = whole.size
            crop = whole.crop((round(u0 * wide), round((1 - v1) * high), round(u1 * wide), round((1 - v0) * high)))
            rgb = np.asarray(crop.resize(size, Image.LANCZOS)) / 255.0
        elif part in (CLOTHES, LOWER):
            rgb, mask = clothes(info["clothes"][0 if part == CLOTHES else 1], given["albedo"], given.get("normal"), size, info["plaid"] if part == CLOTHES else None)
        else:
            rgba = np.asarray(picture(given["albedo"], size)) / 255.0
            rgb = rgba[..., :3]
            if part in (HAIR, BROWS):
                alpha = rgba[..., 3]
                # Colour under the clear parts, or strands get dark rims.
                solid = alpha > 0.5
                if solid.any():
                    rgb = np.where(solid[..., None], rgb, np.median(rgb[solid], axis=0))
                if info.get("tone") and solid.any():
                    shade = rgb @ np.array([0.3, 0.59, 0.11])
                    shade = (shade / max(np.median(shade[solid]), 0.02)) ** 0.7
                    rgb = np.array(info["tone"]) * shade[..., None]
        if part in (HEAD, BODY, HANDS):
            # The sources are lit for a studio; this is what skin reflects.
            luma = rgb @ np.array([0.3, 0.59, 0.11])
            rgb = (luma[..., None] + (rgb - luma[..., None]) * 1.05) * np.array([0.84, 0.82, 0.82])
        area = (slice(box[1], box[1] + box[3]), slice(box[0], box[0] + box[2]))
        sheet[area] = np.dstack([rgb, alpha])
        small = [n * DETAIL // SIZE for n in box]
        there = (slice(small[1], small[1] + small[3]), slice(small[0], small[0] + small[2]))
        lean = np.zeros((small[3], small[2], 2)) + 0.5
        if given.get("normal"):
            lean = np.asarray(picture(given["normal"], (small[2], small[3]), "RGB"))[..., :2] / 255.0
        elif part in (HEAD, BODY, HANDS):
            # Pores and creases from the photograph itself.
            luma = np.asarray(Image.fromarray((rgb.clip(0, 1) @ np.array([0.3, 0.6, 0.1]) * 255).astype(np.uint8)).resize((small[2], small[3]), Image.LANCZOS)) / 255.0
            dy, dx = np.gradient(luma)
            lean = np.dstack([0.5 - dx * 2.2, 0.5 + dy * 2.2]).clip(0.2, 0.8)
        if part in (CLOTHES, LOWER):
            # The source clothes are smooth where real ones crease: big folds
            # as the cloth hangs, small ones from being worn.
            worn, shade = creases(small[2:], part)
            lean = (lean + push[there] * 1.15 + worn * 0.35).clip(0.04, 0.96)
            deep = np.asarray(Image.fromarray(((folds[there] * (0.86 + 0.18 * shade) / 1.3).clip(0, 1) * 255).astype(np.uint8)).resize(size, Image.BICUBIC)) / 255.0 * 1.3
            sheet[area][..., :3] *= deep[..., None]
        dye = np.asarray(Image.fromarray((np.asarray(mask, dtype=np.float64) * 255).astype(np.uint8)).resize((small[2], small[3]))) / 255.0
        detail[there] = np.dstack([lean, dye, np.full(dye.shape, ROUGH[part])])
    colour = Image.fromarray((sheet.clip(0, 1) * 255).astype(np.uint8), "RGBA")
    colour.save(path, quality=88, method=6, exact=True)
    Image.fromarray((detail.clip(0, 1) * 255).astype(np.uint8), "RGBA").save(path.with_name(path.stem + "_detail.webp"), quality=90, method=6, exact=True)


IMPORT = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=true
compress/normal_map=2
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
process/fix_alpha_border=false
detect_3d/compress_to=0
"""
MESH_IMPORT = """[remap]

importer="scene"
importer_version=1
type="PackedScene"

[params]

meshes/ensure_tangents=true
meshes/generate_lods=false
meshes/create_shadow_meshes=false
meshes/light_baking=0
meshes/force_disable_compression=true
animation/import=false
"""


def main():
    work, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    crowd = {"people": []}
    infos = [json.loads((work / f"person_{n}.json").read_text()) for n in range(len(list(work.glob("person_*.json"))))]
    with multiprocessing.Pool(5) as pool:
        pool.starmap(paint, [(info, out / f"person_{n}.webp", work, n) for n, info in enumerate(infos)])
    for number, info in enumerate(infos):
        for name in (f"person_{number}.webp", f"person_{number}_detail.webp"):
            (out / (name + ".import")).write_text(IMPORT)
        shutil.copy(work / f"person_{number}.glb", out)
        (out / f"person_{number}.glb.import").write_text(MESH_IMPORT)
        crowd.update({k: info[k] for k in ("bones", "frames", "clips")})
        crowd["people"].append({k: info[k] for k in ("neck", "woman", "matrices")})
    (out / "crowd.json").write_text(json.dumps(crowd))


if __name__ == "__main__":
    main()
