# SPDX-License-Identifier: GPL-3.0-or-later
"""The characters on number plates, as raised in the metal: a strip of thirteen
cells, height 0-1, so that the shader can ink and emboss them from one map.

Usage: build-plate.py FONT OUT.png   (FONT: Noto Sans Mono Condensed Bold)
"""
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

# Few enough letters that chance can't spell anything rude.
GLYPHS = "AEFO123456789"
CELL = (64, 128)
FINE = 4  # drawn this much bigger, for clean edges

font_file, out = sys.argv[1:]
strip = Image.new("L", (CELL[0] * len(GLYPHS), CELL[1]))
font = ImageFont.truetype(font_file, 150 * FINE)
for i, glyph in enumerate(GLYPHS):
    left, top, right, bottom = font.getbbox(glyph)
    drawn = Image.new("L", (right - left, bottom - top))
    ImageDraw.Draw(drawn).text((-left, -top), glyph, font=font, fill=255)
    # Every character fills its cell but for a margin, as dies do.
    drawn = drawn.resize((CELL[0] - 14, CELL[1] - 14), Image.LANCZOS)
    strip.paste(drawn, (i * CELL[0] + 7, 7))
strip.filter(ImageFilter.GaussianBlur(2.2)).save(out, optimize=True)
