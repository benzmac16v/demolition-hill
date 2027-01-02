#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Puts each person's skin, clothes and hair on one texture for the game.

Usage: paint-crowd.py <work folder of build-crowd.py> <game/assets/photoreal/fair/people> [numbers...]

Writes person_N.webp (colour, and see-through hair), person_N_detail.webp
(R, G = which way the cloth leans, folds and all, B = where a shirt or hat
takes a dye, A = roughness) and person_N_shade.png (the light that gets to
each corner in each pose), copies the meshes and gathers the motions in a
crowd_SEASON.json for each cast. All the cloth is painted here; skins are MakeHuman's.
"""
import json
import multiprocessing
import pathlib
import shutil
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SIZE, DETAIL = 2048, 1024
HEAD, BODY, CLOTHES, LOWER, SHOES, HAIR, EYES, GLASSES, HAT, PROP, HANDS = range(11)
ROUGH = {HEAD: 0.52, BODY: 0.58, CLOTHES: 0.92, LOWER: 0.92, SHOES: 0.55, HAIR: 0.6, EYES: 0.12, GLASSES: 0.2, HAT: 0.9, PROP: 0.45, HANDS: 0.58}
COLUMNS = 8  # as crowd_hair.py
GREY = 0.5  # cloth that takes a dye is painted round this, linear


def encode(linear):
    """Linear light to what a picture holds."""
    linear = np.clip(linear, 0, 1)
    return np.where(linear <= 0.0031308, linear * 12.92, 1.055 * linear ** (1 / 2.4) - 0.055)


def decode(stored):
    return np.where(stored <= 0.04045, stored / 12.92, ((stored + 0.055) / 1.055) ** 2.4)


def picture(path, size, mode="RGBA"):
    return Image.open(path).convert(mode).resize(size, Image.LANCZOS)


def noise(shape, cells, seed):
    """Smooth, 0-1. `cells`: across and down."""
    cells = (cells, cells) if np.isscalar(cells) else cells
    grid = np.random.default_rng(seed).random((max(2, int(cells[1])), max(2, int(cells[0])))) * 255
    return np.asarray(Image.fromarray(grid.astype(np.uint8)).resize((shape[1], shape[0]), Image.BICUBIC)) / 255.0


def cloudy(shape, cells, seed):
    return (noise(shape, cells, seed) * 0.5 + noise(shape, cells * 2, seed + 1) * 0.3 + noise(shape, cells * 5, seed + 2) * 0.2 - 0.5) * 1.8


def blurred(picture, by):
    return np.asarray(Image.fromarray((np.clip(picture, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(by))) / 255.0


# --- Cloth --------------------------------------------------------------------

class Pattern:
    """The cut-out front and back of a garment: metres at every dot."""

    def __init__(self, size, box, top):
        w, h = size
        wide, low, high = box
        u, v = (np.arange(w) + 0.5) / w, 1.0 - (np.arange(h) + 0.5) / h
        u, v = np.meshgrid(u, v)
        if top:
            self.front = v > 0.5
            self.x, self.y = (u * 2 - 1) * wide, low + (np.where(self.front, v - 0.5, v) * 2) * (high - low)
        else:
            self.front = u < 0.5
            self.x, self.y = (np.where(self.front, u, u - 0.5) * 4 - 1) * wide, low + v * (high - low)
        self.x = np.where(self.front, self.x, -self.x)
        self.low, self.high, self.wide = low, high, wide


def line(away, half, soft=0.0012):
    """1 on a seam or a stitch, 0 past it."""
    return np.clip(1.0 - (np.abs(away) - half) / soft, 0, 1)


def shirt(recipe, size, box, neck, kind, seed, motif):
    """(reflected colour, where it takes a dye, roughness)"""
    at = Pattern(size, box, True)
    shape = at.x.shape
    rng = np.random.default_rng(seed)
    takes = np.ones(shape)
    what = recipe["kind"]
    worn = 1.0 + 0.1 * cloudy(shape, 7, seed)
    yarn = 1.0 + 0.07 * (rng.random(shape) - 0.5)
    rough = np.full(shape, 0.93)
    shade = GREY * worn * yarn
    if what == "knit":
        ribs = 0.5 + 0.5 * np.cos(at.x * 2 * np.pi / 0.011)
        rows = 0.5 + 0.5 * np.cos(at.y * 2 * np.pi / 0.007)
        shade = shade * (0.72 + 0.34 * ribs * (0.8 + 0.2 * rows))
    elif what == "fleece":
        shade = shade * (1.0 + 0.12 * cloudy(shape, 60, seed + 4))
        hem = at.y < at.low + 0.07
        shade = np.where(hem, shade * (0.84 + 0.16 * np.cos(at.x * 2 * np.pi / 0.006)), shade)
        pouch = (np.abs(at.x) < 0.15) & (at.y > at.low + 0.09) & (at.y < at.low + 0.27) & (np.abs(at.x) < 0.15 - np.clip(at.y - at.low - 0.16, 0, 1) * 0.5)
        edge = blurred(pouch * 1.0, 2)
        shade = np.where(at.front, shade * (1.0 - 0.9 * edge * (1 - edge)), shade)
    rgb = np.repeat(shade[..., None], 3, axis=2)
    if what == "plain":
        if recipe.get("stripes"):
            wide = recipe["stripes"]
            band = np.mod(at.y / wide, 1.0)
            light = np.clip((np.abs(band - 0.5) - 0.24) / 0.02, 0, 1)[..., None]
            rgb = rgb * (1 - light) + np.array([0.62, 0.6, 0.55]) * light * worn[..., None]
            takes = takes * (1 - light[..., 0])
        if recipe.get("pocket"):
            px, py = at.x - 0.085, at.y - (neck[1] - 0.2)
            box_edge = np.maximum(np.abs(px) - 0.045, np.abs(py) - 0.055)
            rgb = np.where(at.front[..., None], rgb * (1 - 0.35 * line(box_edge, 0.0008))[..., None], rgb)
        if recipe.get("print"):
            ink, colour = motif
            px, py = at.x / 0.3 + 0.5, 0.5 - (at.y - (neck[1] - 0.23)) / 0.3
            inside = at.front & (px > 0) & (px < 1) & (py > 0) & (py < 1)
            ix, iy = np.clip((px * (ink.shape[1] - 1)).astype(int), 0, ink.shape[1] - 1), np.clip((py * (ink.shape[0] - 1)).astype(int), 0, ink.shape[0] - 1)
            # Cracked from the wash.
            much = ink[iy, ix] * inside * (0.66 + 0.24 * noise(shape, 260, seed + 9))
            rgb = rgb * (1 - much[..., None]) + colour[iy, ix] * much[..., None]
            takes = takes * (1 - much)
    elif what == "plaid":
        size_of, a, b = recipe["size"], np.array(recipe["color"]), np.array(recipe["second"])
        def band(t):
            t = np.mod(t / size_of, 1.0)
            return (t < 0.42) * 1.0 + ((t > 0.56) & (t < 0.6)) * 0.6 + ((t > 0.8) & (t < 0.84)) * 0.6
        # Sleeves are cut on their own, along the arm.
        arm = np.clip((np.abs(at.x) - 0.2) / 0.002, 0, 1) * (at.y > neck[1] - 0.5)
        tilt = 0.75 * np.sign(at.x)
        x = np.where(arm > 0.5, at.x * np.cos(tilt) - at.y * np.sin(tilt), at.x)
        y = np.where(arm > 0.5, at.x * np.sin(tilt) + at.y * np.cos(tilt), at.y)
        mix = ((band(x) + band(y)) / 2)[..., None]
        rgb = (a * (1 - mix) + b * mix) * (worn * yarn)[..., None] * 1.08
        fine = (np.mod(x / size_of, 1.0) > 0.69) & (np.mod(x / size_of, 1.0) < 0.71) | (np.mod(y / size_of, 1.0) > 0.69) & (np.mod(y / size_of, 1.0) < 0.71)
        rgb = np.where(fine[..., None], rgb * 0.5 + 0.28, rgb)
        takes = np.zeros(shape)
    elif what in ("chambray", "denim", "canvas"):
        base = np.array(recipe.get("color", (0.4, 0.4, 0.4)))
        twill = 1.0 + 0.1 * np.sin((at.x + at.y) * 2 * np.pi / 0.0034) * (what == "denim")
        rgb = base * (worn * yarn * twill)[..., None]
        if what == "canvas":
            rgb = np.repeat((GREY * worn * yarn * (1.0 - 0.22 * np.clip(cloudy(shape, 9, seed + 5), 0, 1)))[..., None], 3, axis=2)
        else:
            takes = np.zeros(shape)
        rough[:] = 0.9
    elif what in ("quilted", "nylon"):
        rough[:] = 0.5 if what == "nylon" else 0.62
        if what == "quilted":
            # Down in channels.
            t = np.mod((at.y - at.low) / 0.075, 1.0)
            puff = np.sqrt(np.clip(1 - (t * 2 - 1) ** 2, 0, 1))
            crumple = 1.0 + 0.12 * cloudy(shape, 40, seed + 3) * (1 - puff)
            rgb = np.repeat((GREY * (0.66 + 0.4 * puff) * crumple * worn)[..., None], 3, axis=2)
        else:
            rgb = np.repeat((GREY * worn)[..., None], 3, axis=2)
    buttoned = kind in ("shirt", "rolled", "jacket", "parka", "raincoat")
    dark = np.ones(shape)
    if buttoned:
        strip = at.front & (at.y < neck[1] + 0.02)
        dark *= np.where(strip, 1 - 0.45 * line(at.x - 0.016, 0.0006) - 0.25 * line(at.x + 0.016, 0.0006), 1)
        if kind in ("parka", "raincoat", "jacket"):
            dark *= np.where(strip, 1 - 0.6 * line(at.x - 0.002, 0.0022), 1)
        else:
            for k in range(7):
                y = neck[1] - 0.03 - k * 0.088
                spot = np.hypot(at.x, at.y - y)
                rgb = np.where((at.front & (spot < 0.0055))[..., None], np.array([0.5, 0.48, 0.43]), rgb)
                takes = np.where(at.front & (spot < 0.0055), 0, takes)
        for side in (-1, 1):
            px, py = at.x - side * 0.09, at.y - (neck[1] - 0.2)
            flap = np.maximum(np.abs(px) - 0.055, np.abs(py) - 0.062)
            lid = np.maximum(np.abs(px) - 0.057, np.abs(py - 0.045) - 0.02 + np.abs(px) * 0.12)
            dark *= np.where(at.front, 1 - 0.35 * line(flap, 0.0007) - 0.45 * line(lid, 0.0009) * (py < 0.06), 1)
    # Seams at the shoulders; hems.
    dark *= 1 - 0.3 * line(at.y - at.low - 0.03, 0.0006)
    dark *= 1 - 0.22 * line(np.abs(at.x) - 0.19 - 0.02 * np.clip((neck[1] - at.y) / 0.15, 0, 1), 0.0009) * (at.y > neck[1] - 0.17)
    return rgb * dark[..., None], takes, rough


def trousers(recipe, size, box, waist, seed, ankle):
    at = Pattern(size, box, False)
    shape = at.x.shape
    rng = np.random.default_rng(seed + 50)
    base = np.array(recipe["color"])
    yarn = 1.0 + 0.12 * (rng.random(shape) - 0.5)
    worn = 1.0 + 0.13 * cloudy(shape, 8, seed + 51)
    knee, long = ankle + (waist - ankle) * 0.46, waist - ankle
    dark = np.ones(shape)
    # Seams down the outside and the inside, pockets, the fly, a belt.
    side = np.abs(at.x)
    dark *= 1 - 0.35 * line(side - 0.008, 0.0009) * (at.y < waist + 0.1)
    if recipe["kind"] == "denim":
        twill = 1.0 + 0.08 * np.sin((at.x * 0.8 + at.y) * 2 * np.pi / 0.005)
        # Paler where it rubs: thighs, knees, seat, and along every edge.
        leg = np.clip(1 - np.abs(side - 0.11) / 0.075, 0, 1)
        thigh = leg * np.exp(-((at.y - knee - long * 0.2) / (long * 0.2)) ** 2)
        knees = leg * np.exp(-((at.y - knee) / 0.07) ** 2) * 0.6
        seat = np.exp(-((at.y - waist + 0.06) / 0.09) ** 2) * leg
        fade = np.clip(np.where(at.front, thigh + knees, seat * 0.9 + knees * 0.2) + 0.22 * cloudy(shape, 12, seed + 52), 0, 1) * recipe["fade"]
        pale = np.array([0.42, 0.47, 0.53]) if base[2] > base[0] * 1.3 else np.array([0.2, 0.2, 0.21])
        rgb = base * (1 - fade[..., None]) + pale * fade[..., None]
        # Whiskers at the hips.
        for k in range(4):
            y = waist - 0.03 - 0.028 * k
            rgb = rgb * (1 + 0.16 * line(at.y - y - (side - 0.1) * 0.35, 0.003, 0.006) * at.front)[..., None]
        rgb = rgb * (yarn * worn * twill)[..., None]
        gold = np.array([0.34, 0.2, 0.07])
        stitch = line(side - 0.0125, 0.0006) * 0.5
        rgb = rgb * (1 - stitch[..., None]) + gold * stitch[..., None]
    else:
        rgb = base * (yarn * worn)[..., None]
    pocket = np.abs(at.y - (waist + 0.02) + (side - 0.1) * 0.9)
    dark *= np.where(at.front, 1 - 0.4 * np.clip(1 - pocket / 0.0016, 0, 1) * (side > 0.07), 1)
    seat = np.maximum(np.abs(side - 0.095) - 0.06, np.abs(at.y - waist + 0.045) - 0.07)
    dark *= np.where(at.front, 1, 1 - 0.4 * line(seat, 0.001))
    belt = np.abs(at.y - at.high + 0.045) < 0.019
    rgb = np.where(belt[..., None], np.array([0.06, 0.035, 0.02]) if seed % 3 else np.array([0.02, 0.02, 0.02]), rgb)
    buckle = belt & (np.abs(at.x) < 0.026) & at.front
    rgb = np.where(buckle[..., None], np.array([0.45, 0.4, 0.3]), rgb)
    # Dust round the hems.
    dust = np.clip((ankle + 0.14 - at.y) / 0.16, 0, 1) * (0.3 + 0.4 * noise(shape, 40, seed + 53)) * 0.6
    rgb = rgb * (1 - dust[..., None]) + np.array([0.26, 0.19, 0.13]) * dust[..., None]
    return rgb * dark[..., None], np.zeros(shape), np.full(shape, 0.93)


# Prints that only read the right way round on someone the game mirrors: the
# layout has the left of a shirt on the left.
# Styles of crowd_hair.py that leave the top of the head bare.
BALD = ("fringe",)
LETTERED = ("number", "wings", "bars")


def motif(which, seed):
    """Something for a chest that says nothing anybody could read or own."""
    rng = np.random.default_rng(seed)
    n = 300
    ink, art = Image.new("L", (n, n), 0), Image.new("RGB", (n, n), (150, 145, 130))
    a, b = ImageDraw.Draw(ink), ImageDraw.Draw(art)
    tones = [(190, 60, 30), (210, 150, 40), (60, 100, 150), (200, 195, 180), (40, 120, 90)]
    one, two = (tones[i] for i in rng.permutation(len(tones))[:2])

    def scrawl(y, high, wide, tone):
        x = (n - wide) / 2
        while x < (n + wide) / 2 - high * 0.3:
            w, straight = high * rng.uniform(0.35, 0.8), rng.random() < 0.5
            for d, f in ((a, 255), (b, tone)):
                if straight:
                    d.rectangle([x, y, x + high * 0.17, y + high], fill=f)
                    d.rectangle([x, y, x + w, y + high * 0.2], fill=f)
                else:
                    d.ellipse([x, y, x + w, y + high], outline=f, width=max(2, int(high * 0.17)))
            x += w + high * 0.14
    if which == "bolt":
        shape = [(165, 40), (95, 160), (145, 160), (115, 262), (215, 125), (160, 125), (200, 40)]
        for d, f in ((a, 255), (b, one)):
            d.ellipse([35, 35, 265, 265], outline=f, width=12)
        a.polygon(shape, fill=255)
        b.polygon(shape, fill=two)
    elif which == "number":
        for d, f in ((a, 255), (b, one)):
            d.rectangle([75, 60, 135, 84], fill=f), d.rectangle([111, 60, 135, 240], fill=f)
            d.ellipse([160, 60, 235, 155], outline=f, width=22), d.ellipse([155, 140, 240, 240], outline=f, width=22)
    elif which == "wings":
        for s in (-1, 1):
            for k in range(6):
                shape = [(150 + s * 18, 120 + k * 12), (150 + s * (130 - k * 13), 70 + k * 24), (150 + s * (118 - k * 13), 92 + k * 24), (150 + s * 18, 138 + k * 12)]
                a.polygon(shape, fill=255)
                b.polygon(shape, fill=one if k % 2 else two)
        a.ellipse([115, 90, 185, 210], fill=255)
        b.ellipse([115, 90, 185, 210], fill=two)
        scrawl(30, 34, 210, one)
    elif which == "flower":
        for k in range(7):
            x, y, r = rng.integers(60, 240), rng.integers(70, 240), rng.integers(20, 40)
            for p in range(5):
                t = p * 1.2566
                spot = [x + np.cos(t) * r * 0.7 - r * 0.5, y + np.sin(t) * r * 0.7 - r * 0.5, x + np.cos(t) * r * 0.7 + r * 0.5, y + np.sin(t) * r * 0.7 + r * 0.5]
                a.ellipse(spot, fill=255)
                b.ellipse(spot, fill=one if k % 2 else two)
    else:
        scrawl(70, 52, 250, one)
        scrawl(140, 26, 190, two)
        for d, f in ((a, 255), (b, one)):
            d.rectangle([45, 185, 255, 196], fill=f)
    return np.asarray(ink) / 255.0, decode(np.asarray(art) / 255.0)


def hung(work, number):
    """The folds tailor.py found: (lean, how light it is in them) over the whole
    layout. Where two layers met there's only noise, which is calmed."""
    lean = np.asarray(Image.open(work / f"person_{number}_folds.png").convert("RGB")) / 255.0
    shade = np.asarray(Image.open(work / f"person_{number}_shade.png").convert("L")) / 255.0
    steep = blurred(np.hypot(lean[..., 0] - 0.5, lean[..., 1] - 0.5) * 1.6, 4)
    calm = np.clip((steep - 0.3) / 0.2, 0, 1)[..., None]
    calm = np.maximum(calm, np.clip((0.35 - blurred(shade, 4)) / 0.2, 0, 1)[..., None])
    push = (lean[..., :2] - 0.5) * (1.0 - 0.9 * calm)
    small = blurred(shade, 1.2) - blurred(shade, 16)
    ridge = blurred(np.clip(0.5 + (np.gradient(push[..., 0], axis=1) - np.gradient(push[..., 1], axis=0)) * 1.4, 0, 1), 1.2)
    light = np.clip(1.0 + small * 0.45 * (1.0 - calm[..., 0]) + (ridge - 0.5) * 0.7 * (1.0 - calm[..., 0]), 0.66, 1.15)
    return push, light


def creases(shape, seed):
    """Small wear folds: ridged noise pulled long, as (lean, how light)."""
    high, wide = shape
    y, x = np.mgrid[0:high, 0:wide]
    total = np.zeros(shape)
    for k, (cells, amount) in enumerate(((6, 1.0), (13, 0.55), (27, 0.25))):
        bend = noise(shape, 4, seed + 50 + k) * 70
        n = noise(shape, cells, seed + k)
        n = n[np.clip(y + (bend * 0.4).astype(int), 0, high - 1), np.clip((x * 0.6 + bend).astype(int), 0, wide - 1)]
        total += amount * (1.0 - np.abs(n * 2 - 1)) ** 3.0
    total /= total.max()
    dy, dx = np.gradient(blurred(total, 1.5))
    return np.dstack([-dx, dy]) * 7.0, total ** 0.7


# --- Skin, hair and the rest --------------------------------------------------

def skin(path, crop, size):
    whole = Image.open(path).convert("RGB")
    if crop:
        u0, v0, u1, v1 = crop
        wide, high = whole.size
        whole = whole.crop((round(u0 * wide), round((1 - v1) * high), round(u1 * wide), round((1 - v0) * high)))
    rgb = decode(np.asarray(whole.resize(size, Image.LANCZOS)) / 255.0)
    # The sources are lit for a studio and come out salmon; this is what skin
    # reflects: less of it, and less red.
    luma = (rgb @ np.array([0.3, 0.59, 0.11]))[..., None]
    rgb = luma + (rgb - luma) * 0.82
    return rgb * np.array([0.64, 0.64, 0.65])


def covered_up(rgb):
    """The body's skin, smudged between the chest and the thighs: nobody sees
    it, so nobody need find it in the picture either."""
    h, w = rgb.shape[:2]
    x, y = np.meshgrid((np.arange(w) + 0.5) / w, (np.arange(h) + 0.5) / h)
    much = np.clip(3.0 - 3.0 * np.maximum(np.abs(x - 0.39) / 0.17, np.abs(y - 0.4) / 0.24), 0, 1)
    smudged = np.dstack([blurred(blurred(encode(rgb[..., c]), h / 9), h / 9) for c in range(3)])
    rgb = rgb * (1 - much[..., None]) + decode(smudged) * much[..., None]
    return rgb


def scalp_places(shape):
    """Over the head's picture, where hair and beards grow; as build-crowd.py."""
    h, w = shape
    x, y = np.meshgrid((np.arange(w) + 0.5) / w, (np.arange(h) + 0.5) / h)
    return x, y


def paint_head(rgb, info, work):
    shape = rgb.shape[:2]
    x, y = scalp_places(shape)
    tone = np.array(info["tone"])
    grow = np.load(work / "hair_places.npz")
    u = np.clip(((0.632 + x * (1.0 - 0.632)) * grow["scalp"].shape[1]).astype(int), 0, grow["scalp"].shape[1] - 1)
    v = np.clip(((0.142 + (1 - y) * (0.826 - 0.142)) * grow["scalp"].shape[0]).astype(int), 0, grow["scalp"].shape[0] - 1)
    speckle = 0.72 + 0.56 * np.random.default_rng(5).random(shape)
    hairs = blurred(speckle * 0.5, 0.8) * 2
    def over(mask, colour, much):
        soft = np.clip(blurred(mask * 1.0, shape[0] / 110) * 1.25 - 0.1, 0, 1) * much
        soft = (soft * np.clip(hairs * 1.1, 0, 1.15)).clip(0, 1)[..., None]
        return rgb * (1 - soft) + colour * (0.55 + 0.5 * hairs[..., None]) * soft
    style = info["hair"]
    rgb = over(grow["scalp"][v, u], tone * 0.6, 0.35 if style == "fringe" else 0.93)
    if info.get("beard"):
        rgb = over(grow["lip" if info["beard"] == "moustache" else "jaw"][v, u], tone * 0.62, 0.8)
    elif not info["woman"]:
        rgb = over(grow["jaw"][v, u], np.minimum(tone * 0.7, 0.12), 0.1 + 0.3 * ((info["seed"] * 7) % 5) / 4)
    # Brows, where build-crowd.py found them to lie.
    brows = info["brows"]
    source = np.asarray(Image.open(brows["albedo"]).convert("RGBA")) / 255.0
    covered = np.zeros(shape)
    h, w = shape
    for places, take in brows["triangles"]:
        p = np.array(places).reshape(3, 2) * [w, -h] + [0, h]
        q = np.array(take).reshape(3, 2)
        low, high = np.floor(p.min(axis=0)).astype(int), np.ceil(p.max(axis=0)).astype(int) + 1
        low, high = np.maximum(low, 0), np.minimum(high, [w, h])
        if (high <= low).any():
            continue
        gx, gy = np.meshgrid(np.arange(low[0], high[0]) + 0.5, np.arange(low[1], high[1]) + 0.5)
        m = np.array([p[1] - p[0], p[2] - p[0]]).T
        if abs(np.linalg.det(m)) < 1e-9:
            continue
        b = np.einsum("ij,jhw->ihw", np.linalg.inv(m), np.stack([gx - p[0][0], gy - p[0][1]]))
        inside = (b[0] >= -0.02) & (b[1] >= -0.02) & (b[0] + b[1] <= 1.02)
        uv = q[0][:, None, None] + (q[1] - q[0])[:, None, None] * b[0] + (q[2] - q[0])[:, None, None] * b[1]
        sx = np.clip((uv[0] * source.shape[1]).astype(int), 0, source.shape[1] - 1)
        sy = np.clip(((1 - uv[1]) * source.shape[0]).astype(int), 0, source.shape[0] - 1)
        there = covered[low[1]:high[1], low[0]:high[0]]
        there[inside] = np.maximum(there[inside], source[sy, sx, 3][inside])
    # Fuller than MakeHuman's: from the track, a face without brows is a mask.
    much = np.clip(blurred(covered, 2.0) * 2.3, 0, 0.88)[..., None]
    return rgb * (1 - much) + np.minimum(tone * 0.42, 0.14) * much


def strands(size, tone, seed):
    """Locks of hair, one a column, roots at the top: colour and how solid."""
    w, h = size
    rng = np.random.default_rng(seed)
    light, solid = np.zeros((h, w)), np.zeros((h, w))
    each = w // COLUMNS
    t = np.linspace(0, 1, h)
    xs = np.arange(each)
    for c in range(COLUMNS):
        thick = rng.uniform(0.75, 1.0)
        a, l = np.zeros((h, each)), np.zeros((h, each))
        for s in range(60):
            root, tip = rng.uniform(0.06, 0.94), 0.5 + rng.normal(0, 0.24)
            # Some end early, more so at the sides: a lock thins out to wisps
            # instead of being cut off like a leaf.
            stop = rng.uniform(0.34, 1.0) * (1.0 - 0.5 * abs(root - 0.5))
            bow = rng.normal(0, 0.05)
            x = (root * (1 - t ** 1.5 * thick * 0.55) + tip * t ** 1.5 * thick * 0.55 + bow * np.sin(t * 3.1) + 0.01 * np.sin(t * rng.uniform(8, 25) + s)) * each
            half = rng.uniform(0.9, 2.0) * np.clip((stop - t) / 0.35, 0, 1) ** 0.5
            on = np.clip(half[:, None] - np.abs(xs[None, :] - x[:, None]) + 0.5, 0, 1) * (t < stop)[:, None]
            tint = rng.uniform(0.55, 1.35)
            l = l * (1 - on) + tint * on
            a = np.maximum(a, on)
        light[:, c * each:(c + 1) * each], solid[:, c * each:(c + 1) * each] = l, a
    # No dark rims: colour goes on under the clear parts.
    known = np.clip(blurred(solid, 6), 0.02, 1)
    filled = np.where(solid > 0.3, light, blurred(light * solid / 1.4, 6) * 1.4 / known)
    along = 0.72 + 0.38 * np.sqrt(t)[:, None]  # darker down at the roots
    # Locks catch light on every side; painted full they'd all be blond.
    rgb = np.minimum(np.array(tone), 0.42) * 0.66 * (filled * along)[..., None]
    return rgb, solid


def hat(kind, size, seed):
    w, h = size
    u, v = np.meshgrid((np.arange(w) + 0.5) / w, 1.0 - (np.arange(h) + 0.5) / h)
    weave = 0.94 + 0.08 * noise((h, w), 64, seed)
    if kind in ("cap", "backwards"):
        seam = np.abs(np.mod(u * 6 + 0.5, 1.0) - 0.5) < 0.025
        shade = np.where((v > 0.44) & seam, 0.62, 1.0) * GREY * weave
        shade = np.where((v < 0.4) & (np.mod(v * 40, 1.0) < 0.18), shade * 0.85, shade)
        shade = np.where(v < 0.04, shade * 0.3, shade)  # under the visor
        sweat = np.clip((0.53 - v) / 0.05, 0, 1) * (v > 0.44)
        shade = shade * (1 - 0.35 * sweat)
        rgb = np.repeat(shade[..., None], 3, axis=2)
        badge = (np.hypot((np.minimum(u, 1 - u)) / 0.07, (v - 0.66) / 0.08) < 1) & (seed % 2 == 0)
        rgb = np.where(badge[..., None], np.array([0.5, 0.46, 0.38]), rgb)
        return rgb, (~badge) * 1.0
    if kind == "beanie":
        ribs = 0.68 + 0.32 * np.cos(u * 2 * np.pi * 64)
        fold = np.where(np.abs(v - 0.37) < 0.02, 0.45, 1.0)
        return np.repeat((GREY * ribs * fold * weave)[..., None], 3, axis=2), np.ones((h, w))
    if kind == "hood":
        return np.repeat((GREY * (0.95 + 0.1 * noise((h, w), 10, seed)))[..., None], 3, axis=2), np.ones((h, w))
    if kind == "bucket":
        rows = np.where((v < 0.35) & (np.mod(v * 46, 1.0) < 0.2), 0.85, 1.0)
        return np.array([0.4, 0.35, 0.25]) * (weave * rows)[..., None], np.zeros((h, w))
    felt = np.array([0.3, 0.2, 0.115]) * (weave * (1 - 0.25 * noise((h, w), 5, seed + 1)))[..., None]
    band = (v > 0.38) & (v < 0.47)
    return np.where(band[..., None], np.array([0.03, 0.02, 0.012]), felt), np.zeros((h, w))


def held(size):
    """The cup on the left, the phone on the right."""
    w, h = size
    u, v = np.meshgrid((np.arange(w) + 0.5) / w, 1.0 - (np.arange(h) + 0.5) / h)
    rgb = np.ones((h, w, 3)) * np.array([0.72, 0.7, 0.65])
    rgb[((v > 0.3) & (v < 0.62)) | ((v > 0.65) & (v < 0.68))] = [0.4, 0.02, 0.015]
    rgb[v > 0.965] = [0.07, 0.025, 0.01]
    rgb[u > 0.7] = [0.012, 0.012, 0.014]
    rgb[(u > 0.875) & (u < 0.975) & (v > 0.16) & (v < 0.84)] = [0.14, 0.17, 0.2]
    return rgb


def paint(info, path, work, number):
    push, folds = hung(work, number)
    sheet = np.zeros((SIZE, SIZE, 4))
    sheet[..., :3], sheet[..., 3] = 0.1, 1.0
    detail = np.zeros((DETAIL, DETAIL, 4))
    detail[..., :2], detail[..., 3] = 0.5, 0.9
    ankle = info["pictures"][str(LOWER)]["box"][1] + 0.01
    for key, (x, y, w, h) in info["rects"].items():
        part, given = int(key), info["pictures"][key]
        box = [round(n * SIZE) for n in (x, y, w, h)]
        size = (box[2], box[3])
        shape = size[::-1]
        alpha, mask, rough = np.ones(shape), np.zeros(shape), np.full(shape, ROUGH[part])
        if part == HAT:
            rgb, mask = hat(given["hat"], size, number)
            if info["cloth"]["kind"] == "nylon" and given["hat"] == "hood":
                rough[:] = 0.5
        elif part == PROP:
            rgb = held(size)
        elif part in (HEAD, HANDS, BODY):
            rgb = skin(given["albedo"], given.get("crop"), size)
            if part == BODY:
                rgb = covered_up(rgb)
            if part == HEAD:
                rgb = paint_head(rgb, info, work)
        elif part == CLOTHES:
            art = motif(info["cloth"].get("print"), number) if info["cloth"].get("print") else None
            rgb, mask, rough = shirt(info["cloth"], size, given["box"], info["neck"], given["kind"], number, art)
        elif part == LOWER:
            rgb, mask, rough = trousers(info["lower"], size, given["box"], info["waist"], number, 0.07 if "hem" not in given else ankle)
        elif part == HAIR:
            rgb, alpha = strands(size, info["tone"], number)
        else:
            rgba = np.asarray(picture(given["albedo"], size)) / 255.0
            rgb = decode(rgba[..., :3])
            if part == GLASSES:
                # Smoked, not the blue of the originals.
                rgb = np.repeat(rgb.mean(axis=2, keepdims=True), 3, axis=2) * 0.22
            if part == SHOES:
                dust = (0.25 + 0.4 * noise(shape, 12, number))[..., None]
                rgb = rgb * (1 - dust) * 0.8 + np.array([0.24, 0.18, 0.125]) * dust
        small = [n * DETAIL // SIZE for n in box]
        there = (slice(small[1], small[1] + small[3]), slice(small[0], small[0] + small[2]))
        lean = np.zeros((small[3], small[2], 2)) + 0.5
        if part in (HEAD, BODY, HANDS):
            # Pores and wrinkles from the photograph itself.
            luma = np.asarray(Image.fromarray((encode(rgb) @ np.array([0.3, 0.6, 0.1]) * 255).astype(np.uint8)).resize((small[2], small[3]), Image.LANCZOS)) / 255.0
            dy, dx = np.gradient(luma)
            lean = np.dstack([0.5 - dx * 2.4, 0.5 + dy * 2.4]).clip(0.2, 0.8)
        if part in (CLOTHES, LOWER):
            worn, light = creases((small[3], small[2]), part + number * 3)
            lean = (lean + push[there] * 1.1 + worn * (0.3 if part == CLOTHES else 0.24)).clip(0.04, 0.96)
            if info["cloth"]["kind"] == "quilted" and part == CLOTHES:
                at = Pattern((small[2], small[3]), given["box"], True)
                lean[..., 1] = (lean[..., 1] + 0.32 * (np.mod((at.y - at.low) / 0.075, 1.0) * 2 - 1)).clip(0.04, 0.96)
            deep = np.asarray(Image.fromarray(((folds[there] * (0.88 + 0.16 * light) / 1.3).clip(0, 1) * 255).astype(np.uint8)).resize(size, Image.BICUBIC)) / 255.0 * 1.3
            rgb = rgb * deep[..., None]
        area = (slice(box[1], box[1] + box[3]), slice(box[0], box[0] + box[2]))
        sheet[area] = np.dstack([rgb, alpha])
        shrink = lambda a: np.asarray(Image.fromarray((np.asarray(a, dtype=np.float64).clip(0, 1) * 255).astype(np.uint8)).resize((small[2], small[3]), Image.BOX)) / 255.0
        detail[there] = np.dstack([lean, shrink(mask), shrink(rough)])
    sheet[..., :3] = encode(sheet[..., :3])
    Image.fromarray((sheet.clip(0, 1) * 255).round().astype(np.uint8), "RGBA").save(path, quality=90, method=6, exact=True)
    Image.fromarray((detail.clip(0, 1) * 255).round().astype(np.uint8), "RGBA").save(path.with_name(path.stem + "_detail.webp"), quality=90, method=6, exact=True)
    Image.fromarray(np.load(work / f"person_{number}_shade.npy"), "L").save(path.with_name(path.stem + "_shade.png"), optimize=True)


def importing(mode, mipmaps):
    return f"""[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode={mode}
compress/high_quality=true
compress/normal_map=2
mipmaps/generate={str(mipmaps).lower()}
mipmaps/limit=-1
roughness/mode=0
process/fix_alpha_border=false
detect_3d/compress_to=0
"""


IMPORT = importing(2, True)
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
    told_only = "--told" in sys.argv
    numbers = [int(n) for n in sys.argv[3:] if n != "--told"]
    found = sorted(int(p.stem.split("_")[1]) for p in work.glob("person_*.json"))
    infos = {n: json.loads((work / f"person_{n}.json").read_text()) for n in found}
    if not told_only:
        with multiprocessing.Pool(4) as pool:
            pool.starmap(paint, [(infos[n], out / f"person_{n}.webp", work, n) for n in numbers or found])
    crowds = {}
    for number, info in infos.items():
        for name, settings in () if told_only else ((f"person_{number}.webp", IMPORT), (f"person_{number}_detail.webp", IMPORT), (f"person_{number}_shade.png", importing(0, False))):
            if not (out / (name + ".import")).exists():
                (out / (name + ".import")).write_text(settings)
        if not told_only:
            shutil.copy(work / f"person_{number}.glb", out)
        if not (out / f"person_{number}.glb.import").exists():
            (out / f"person_{number}.glb.import").write_text(MESH_IMPORT)
        crowd = crowds.setdefault(info.get("season") or "summer", {"people": []})
        crowd.update({k: info[k] for k in ("bones", "moves", "clips")})
        crowd["people"].append({**{k: info[k] for k in ("neck", "woman", "joints")}, "number": number, "cloth": info["cloth"]["kind"], "lettered": info["cloth"].get("print") in LETTERED, "hat": info["pictures"].get(str(HAT), {}).get("hat") or "",
                                # What the hair reflects, for the scalp under it; none for a bald head.
                                "thatch": list(info["tone"]) if info.get("hair") and info["hair"] not in BALD else []})
    for season, crowd in crowds.items():
        (out / f"crowd_{season}.json").write_text(json.dumps(crowd))


if __name__ == "__main__":
    main()
