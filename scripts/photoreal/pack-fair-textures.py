#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Repacks downloaded Poly Haven and ambientCG maps for the photoreal fair.

Usage: pack-fair-textures.py <folder of downloads> <game/assets/photoreal/fair>

Also draws what needs no scan: chain link and the stalls' lettering. Each set becomes albedo.jpg, normal.jpg and orm.jpg (R = ambient occlusion,
G = roughness, B = metalness, or height for what isn't metal), each with an
import file that has Godot compress it on the card with mipmaps.
"""
import pathlib
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

# set: size, whether B is metalness
SETS = {
    "concrete_wall_007": (4096, False),
    "dirty_concrete": (2048, False),
    "rusty_metal_04": (2048, True),
    "corrugated_iron": (2048, True),
    "weathered_planks": (2048, False),
    "thatch_roof_angled": (2048, False),
}
PLATE = "dp/DiamondPlate008C_2K-JPG_"

IMPORT = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality={high}
compress/normal_map={normal}
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
process/fix_alpha_border=true
detect_3d/compress_to=0
"""


def write_import(picture: pathlib.Path, normal: bool = False, high: bool = False) -> None:
    text = IMPORT.format(normal=1 if normal else 2, high="true" if high else "false")
    picture.with_name(picture.name + ".import").write_text(text)


def save(image: Image.Image, path: pathlib.Path, size: int, normal: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if image.width != size:
        image = image.resize((size, size), Image.LANCZOS)
    image.convert("RGB").save(path, quality=93 if normal else 90, subsampling=0 if normal else 2)
    write_import(path, normal)


def chain_link(path: pathlib.Path, size: int = 1024, diamonds: int = 6) -> None:
    """32 cm of woven wire: R, G = which way it leans, B = how deep in the weave, A = wire."""
    y, x = np.mgrid[0:size, 0:size] / size * diamonds
    radius = 0.034
    lean, height, alpha = np.zeros((size, size, 2)), np.zeros((size, size)) - 1.0, np.zeros((size, size))
    for way in (1.0, -1.0):
        # Each wire zigzags down the fence and hooks the next at every corner.
        t = x + way * y
        off = (t + 0.5) % 1.0 - 0.5
        off = off / np.sqrt(2.0)
        along = x - way * y
        over = 0.024 * np.cos(np.pi * (along + (0.0 if way > 0 else 1.0)))
        inside = np.abs(off) < radius
        up = np.sqrt(np.clip(radius**2 - off**2, 0, None))
        high = np.where(inside, up + over, -1.0)
        top = high > height
        height = np.where(top, high, height)
        n = off / radius / np.sqrt(2.0)
        lean = np.where((top & inside)[..., None], np.dstack([n, -way * n]), lean)
        alpha = np.maximum(alpha, np.clip((radius - np.abs(off)) / radius * 4.0, 0, 1))
    deep = np.clip(height / 0.06 + 0.4, 0, 1)
    out = np.dstack([lean * 0.5 + 0.5, deep, alpha])
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray((out.clip(0, 1) * 255).astype(np.uint8), "RGBA").save(path, lossless=True, exact=True)
    write_import(path, high=True)


# Made-up stalls: words, small print, paint, lettering.
STALLS = [
    ("LEMONADE", "ICE COLD - FRESH SQUEEZED", "#f1d24a", "#8c1d18"), ("CORN DOGS", "HAND DIPPED", "#b3261e", "#f7e9c8"),
    ("FUNNEL CAKES", "HOT & SUGARED", "#efe4cb", "#17406b"), ("KETTLE CORN", "SWEET & SALTY", "#1f5a3a", "#f4e3a1"),
    ("TICKETS", "RIDES - GAMES", "#1d3f73", "#f6efdc"),
]


def lettering(path: pathlib.Path) -> None:
    """A 5:1 board for each stall, one under the other, hand-painted and weathered."""
    fonts = "/usr/share/fonts/urw-base35/"
    wide, high = 2048, 409
    sheet = Image.new("RGB", (wide, high * len(STALLS)))
    draw = ImageDraw.Draw(sheet)
    for i, (words, small, paint, ink) in enumerate(STALLS):
        top = i * high
        draw.rectangle((0, top, wide, top + high), fill=paint)
        draw.rounded_rectangle((28, top + 28, wide - 28, top + high - 28), 40, outline=ink, width=9)
        size = 260
        while draw.textlength(words, font=ImageFont.truetype(fonts + "C059-Bold.otf", size)) > wide - 260:
            size -= 4
        big = ImageFont.truetype(fonts + "C059-Bold.otf", size)
        shade = Image.blend(Image.new("RGB", (1, 1), paint), Image.new("RGB", (1, 1), "black"), 0.45).getpixel((0, 0))
        draw.text((wide / 2 + 9, top + high * 0.43 + 9), words, font=big, fill=shade, anchor="mm")
        draw.text((wide / 2, top + high * 0.43), words, font=big, fill=ink, anchor="mm")
        draw.text((wide / 2, top + high * 0.79), small, font=ImageFont.truetype(fonts + "NimbusSansNarrow-Bold.otf", 62), fill=ink, anchor="mm")
    rng = np.random.default_rng(6)
    worn = np.asarray(sheet) / 255.0
    noise = sum(np.asarray(Image.fromarray((rng.random((n, n)) * 255).astype(np.uint8)).resize(sheet.size, Image.BICUBIC)) / 255.0 * w for n, w in ((9, 0.4), (60, 0.35), (420, 0.25)))
    worn = worn * (0.72 + 0.4 * noise[..., None])
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray((worn.clip(0, 1) * 255).astype(np.uint8)).save(path, quality=92)
    write_import(path)


def stand_name(path: pathlib.Path) -> None:
    """The board on the grandstand's roof: 10.5:1."""
    fonts = "/usr/share/fonts/urw-base35/"
    wide, high = 4096, 390
    sheet = Image.new("RGB", (wide, high), "#e9dfc6")
    draw = ImageDraw.Draw(sheet)
    draw.rectangle((22, 22, wide - 22, high - 22), outline="#7d1b16", width=12)
    face = ImageFont.truetype(fonts + "C059-Bold.otf", 250)
    draw.text((wide / 2, high * 0.5), "COUNTY FAIRGROUNDS", font=face, fill="#7d1b16", anchor="mm")
    for x in (330, wide - 330):
        points = []
        for k in range(10):
            a, r = np.pi * k / 5 - np.pi / 2, 95 if k % 2 == 0 else 38
            points.append((x + r * np.cos(a), high / 2 + r * np.sin(a)))
        draw.polygon(points, fill="#1f3d6b")
    rng = np.random.default_rng(9)
    grain = lambda w, h: np.asarray(Image.fromarray((rng.random((h, w)) * 255).astype(np.uint8)).resize(sheet.size, Image.BICUBIC)) / 255.0
    worn = np.asarray(sheet) / 255.0
    streaks = grain(340, 3) * 0.6 + grain(1200, 5) * 0.4
    worn = worn * (0.62 + 0.5 * (0.55 * streaks + 0.45 * grain(40, 5)))[..., None]
    # Paint gone down to the primer in flakes.
    flakes = grain(700, 70) * 0.5 + grain(90, 9) * 0.5
    worn = np.where((flakes > 0.69)[..., None], worn * 0.25 + np.array([0.42, 0.39, 0.34]) * 0.7, worn)
    Image.fromarray((worn.clip(0, 1) * 255).astype(np.uint8)).save(path, quality=92)
    write_import(path)


def main() -> None:
    source, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]) / "textures"
    for name, (size, metal) in SETS.items():
        folder = source / name
        save(Image.open(folder / "albedo.jpg"), out / name / "albedo.jpg", size)
        save(Image.open(folder / "normal.jpg"), out / name / "normal.jpg", size, True)
        orm = list(Image.open(folder / "arm.jpg").convert("RGB").split())
        if not metal and (folder / "height.jpg").exists():
            orm[2] = Image.open(folder / "height.jpg").convert("L").resize(orm[0].size)
        save(Image.merge("RGB", orm), out / name / "orm.jpg", size)
    chain_link(out / "chain_link.webp")
    lettering(out / "stalls.jpg")
    stand_name(out / "stand_name.jpg")
    plate = {part: Image.open(f"{source / PLATE}{part}.jpg") for part in ("Color", "NormalGL", "AmbientOcclusion", "Roughness", "Metalness")}
    save(plate["Color"], out / "diamondplate008c/albedo.jpg", 2048)
    save(plate["NormalGL"], out / "diamondplate008c/normal.jpg", 2048, True)
    save(Image.merge("RGB", [plate[part].convert("L") for part in ("AmbientOcclusion", "Roughness", "Metalness")]), out / "diamondplate008c/orm.jpg", 2048)


if __name__ == "__main__":
    main()
