#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Repacks downloaded Poly Haven and ambientCG maps for the photoreal fair.

Usage: pack-fair-textures.py <folder of downloads> <game/assets/photoreal/fair>

Each set becomes albedo.jpg, normal.jpg and orm.jpg (R = ambient occlusion,
G = roughness, B = metalness, or height for what isn't metal), each with an
import file that has Godot compress it on the card with mipmaps.
"""
import pathlib
import sys

from PIL import Image

# set: size, whether B is metalness
SETS = {
    "concrete_wall_007": (4096, False),
    "dirty_concrete": (2048, False),
    "rusty_metal_04": (2048, True),
    "corrugated_iron": (2048, True),
    "box_profile_metal_sheet": (2048, True),
    "weathered_planks": (2048, False),
    "weathered_brown_planks": (2048, False),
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
    plate = {part: Image.open(f"{source / PLATE}{part}.jpg") for part in ("Color", "NormalGL", "AmbientOcclusion", "Roughness", "Metalness")}
    save(plate["Color"], out / "diamondplate008c/albedo.jpg", 2048)
    save(plate["NormalGL"], out / "diamondplate008c/normal.jpg", 2048, True)
    save(Image.merge("RGB", [plate[part].convert("L") for part in ("AmbientOcclusion", "Roughness", "Metalness")]), out / "diamondplate008c/orm.jpg", 2048)


if __name__ == "__main__":
    main()
