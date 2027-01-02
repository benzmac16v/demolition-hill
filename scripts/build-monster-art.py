#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draws the names and pictures on the monster trucks' sides.

    python3 scripts/build-monster-art.py

Writes game/assets/monster/<truck>_left.png and _right.png, see-through
where the truck's own paint shows. Lettering is Alfa Slab One (OFL, in
game/assets/fonts). Needs Pillow.
"""
import math
import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps

GAME = Path(__file__).resolve().parent.parent / "game/assets"
SIZE = (2048, 341)
FINE = 3  # drawn this much bigger


def canvas():
    return Image.new("RGBA", (SIZE[0] * FINE, SIZE[1] * FINE), (0, 0, 0, 0))


def lettering(image, text, middle, height, fill, edge, shadow, slant=0.16):
    font = ImageFont.truetype(str(GAME / "fonts/AlfaSlabOne-Regular.ttf"), int(height * FINE))
    layer = canvas()
    draw = ImageDraw.Draw(layer)
    at = (middle[0] * FINE, middle[1] * FINE)
    drop = int(5 * FINE)
    draw.text((at[0] + drop, at[1] + drop), text, shadow, font, "mm", stroke_width=6 * FINE, stroke_fill=shadow)
    draw.text(at, text, fill, font, "mm", stroke_width=6 * FINE, stroke_fill=edge)
    draw.text(at, text, fill, font, "mm")
    layer = layer.transform(layer.size, Image.Transform.AFFINE, (1, slant, -slant * at[1], 0, 1, 0), Image.Resampling.BICUBIC)
    image.alpha_composite(layer)


def flame(draw, x, y, length, tall, color, bend):
    """One tongue from (x, y) backwards."""
    upper, lower = [], []
    for i in range(41):
        t = i / 40
        thick = tall * (1 - t) ** 1.25 * (1 + 0.35 * math.sin(t * 5.0 + bend))
        line = y + bend * 26 * math.sin(t * 3.4 + bend) * t
        upper.append(((x + length * t) * FINE, (line - thick / 2) * FINE))
        lower.append(((x + length * t) * FINE, (line + thick / 2) * FINE))
    draw.polygon(upper + lower[::-1], color)


def iron_mule(finish):
    image = canvas()
    draw = ImageDraw.Draw(image)
    rng = random.Random(4)
    tongues = [(-20, 30 + i * 47, rng.uniform(360, 760), rng.uniform(60, 84), rng.uniform(-1, 1)) for i in range(7)]
    for shrink, color in ((1.0, (150, 18, 8, 255)), (0.82, (226, 84, 10, 255)), (0.58, (250, 178, 30, 255)), (0.3, (255, 236, 150, 255))):
        for x, y, length, tall, bend in tongues:
            flame(draw, x, y, length * shrink, tall * (0.45 + 0.55 * shrink), color, bend)
    image = finish(image)
    lettering(image, "IRON MULE", (1024, 190), 118, (244, 236, 214, 255), (20, 16, 14, 255), (120, 14, 6, 255))
    return image


def marsh_hornet(finish):
    image = canvas()
    draw = ImageDraw.Draw(image)
    for i in range(9):  # a hornet's rings, closing up toward the tail
        x = 20 + i * 62
        wide = 40 - i * 2.3
        draw.polygon([((x + dx) * FINE, y * FINE) for dx, y in ((70, 0), (70 + wide, 0), (wide, 170), (70 + wide, 341), (70, 341), (0, 170))], (14, 14, 10, 255))
        draw.polygon([((x + wide + 3 + dx) * FINE, y * FINE) for dx, y in ((70, 0), (78, 0), (8, 170), (78, 341), (70, 341), (0, 170))], (240, 190, 20, 255))
    image = finish(image)
    lettering(image, "MARSH HORNET", (1024, 190), 84, (246, 200, 26, 255), (12, 20, 8, 255), (52, 92, 20, 255), 0.22)
    return image


def grandpas_hammer(finish):
    image = canvas()
    draw = ImageDraw.Draw(image)
    draw.rectangle([0, 205 * FINE, SIZE[0] * FINE, SIZE[1] * FINE], (232, 222, 196, 255))
    for y, thick, color in ((196, 6, (232, 222, 196, 255)), (212, 4, (150, 30, 22, 255))):
        draw.rectangle([0, y * FINE, SIZE[0] * FINE, (y + thick) * FINE], color)
    # The hammer: handle, head and claw.
    draw.rounded_rectangle([150 * FINE, 96 * FINE, 640 * FINE, 128 * FINE], 14 * FINE, (168, 112, 58, 255), (40, 24, 12, 255), 4 * FINE)
    draw.polygon([(x * FINE, y * FINE) for x, y in ((92, 30), (158, 30), (166, 60), (166, 176), (176, 200), (176, 236), (84, 236), (84, 200), (94, 176), (94, 110), (62, 64), (52, 20))], (196, 200, 204, 255), (28, 28, 30, 255), 4 * FINE)
    image = finish(image)
    lettering(image, "GRANDPA'S HAMMER", (1024, 140), 68, (236, 226, 200, 255), (60, 14, 10, 255), (24, 20, 18, 255), 0.0)
    return image


def worn(image, seed):
    """Brushed on and driven since: thin here and there, chipped at the edges."""
    rng = random.Random(seed)
    small = Image.effect_noise((SIZE[0] // 4, SIZE[1] // 4), 60).resize(image.size, Image.Resampling.BICUBIC)
    alpha = image.getchannel("A")
    chips = Image.new("L", image.size, 255)
    draw = ImageDraw.Draw(chips)
    for _ in range(260):
        x, y, r = rng.uniform(0, image.size[0]), rng.uniform(0, image.size[1]), rng.uniform(1, 4) * FINE
        draw.ellipse([x - r, y - r, x + r * 1.6, y + r], rng.randint(0, 120))
    thin = small.point(lambda v: 255 if v > 70 else 205)
    alpha = Image.composite(alpha, Image.new("L", image.size, 0), chips)
    alpha = Image.composite(alpha, alpha.point(lambda v: int(v * 0.82)), thin)
    image.putalpha(alpha.filter(ImageFilter.GaussianBlur(1)))
    return image


for index, make in enumerate((iron_mule, marsh_hornet, grandpas_hammer)):
    # Drawn nose to the left; the other side has the picture turned round
    # before the name goes on.
    for side, finish in (("left", lambda image: image), ("right", ImageOps.mirror)):
        out = worn(make(finish), index).resize(SIZE, Image.Resampling.LANCZOS)
        out.save(GAME / f"monster/{make.__name__}_{side}.png", optimize=True)
