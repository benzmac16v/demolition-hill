#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Paints the made-up sponsor boards and the start gantry banner.

Usage: build-signs.py <output png or jpg> [times as large]

One 1024 x 1280 sheet of eight 8:1.25 strips; needs Pillow and the URW base35
fonts. Every business is fictional.
"""
import sys

from PIL import Image, ImageDraw, ImageFont

SCALE = int(sys.argv[2]) if len(sys.argv) > 2 else 1
W, H = 1024 * SCALE, 160 * SCALE
FONTS = "/usr/share/fonts/urw-base35/"
SIGNS = [
    # text, small print, font, paint, lettering
    ("COUNTY FAIR DERBY", "", "NimbusSansNarrow-Bold.otf", "#a01c16", "#f4ead2"),
    ("HOLLER CREEK FEED & SEED", "SINCE GRANDPA", "C059-BdIta.otf", "#1f4a2c", "#f0e2b0"),
    ("RUSTY LUGNUT SALVAGE", "WE BUY WRECKS", "NimbusSansNarrow-Bold.otf", "#d9a21b", "#1b1712"),
    ("Aunt Dottie's Pie Wagon", "BY THE BIG WHEEL", "Z003-MediumItalic.otf", "#efe6d2", "#8c1f2b"),
    ("BIG WENDELL'S MUFFLERS", "LOUDER WHILE YOU WAIT", "URWGothic-Demi.otf", "#17365f", "#f3efe2"),
    ("PRIZE HOG AUCTION", "SATURDAY 9 AM - BARN 3", "C059-Bold.otf", "#e7dcc3", "#26221c"),
    ("THREE-LEG DOG TOWING", "WE'LL GET THERE", "NimbusSansNarrow-Bold.otf", "#c4501c", "#fbf1da"),
    ("SOGGY BOTTOM BAIT & TACKLE", "WORMS - ICE - ADVICE", "URWGothic-Demi.otf", "#20606a", "#f1ead6"),
]


def fit(draw, text, font, size, width):
    while True:
        face = ImageFont.truetype(FONTS + font, size)
        if draw.textlength(text, font=face) <= width:
            return face
        size -= 2


def main():
    sheet = Image.new("RGB", (W, H * len(SIGNS)))
    draw = ImageDraw.Draw(sheet)
    for i, (text, small, font, paint, ink) in enumerate(SIGNS):
        top = i * H
        draw.rectangle((0, top, W, top + H), fill=paint)
        edge = 9 * SCALE
        draw.rectangle((edge, top + edge, W - edge - 1, top + H - edge - 1), outline=ink, width=4 * SCALE)
        middle = top + (H * 0.58 if not small else H * 0.42)
        draw.text((W / 2, middle), text, font=fit(draw, text, font, (104 if not small else 88) * SCALE, W - 70 * SCALE), fill=ink, anchor="mm")
        if small:
            draw.text((W / 2, top + H * 0.8), small, font=ImageFont.truetype(FONTS + "NimbusSansNarrow-Bold.otf", 26 * SCALE), fill=ink, anchor="mm")
    sheet.save(sys.argv[1], optimize=True, quality=92)


if __name__ == "__main__":
    main()
