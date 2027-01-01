#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draws the sheets a photoreal car has to itself, 4K.

    car_maps.py STYLE OUT_FOLDER [AO.png from STYLE_mesh.py]

STYLE_normal.png (the sedan's are called sheet_)  panel gaps, folds and ribs
STYLE_mask.png    R occlusion, G dirt trap, B worn edge, A where rust starts
"""
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import importlib  # noqa: E402

import sedan_shape as S  # noqa: E402

if sys.argv[1] != "sedan":
    importlib.import_module(sys.argv[1] + "_shape")  # puts its own measurements in S

GAP = 0.0020          # half width of the drawn shut line; most of the gap is real (sedan_mesh.py)
SIZE = S.SHEET


def to_line(a, b, line, closed=False):
    """Distance from every texel to a polyline."""
    line = np.asarray(line, float)
    if closed:
        line = np.vstack([line, line[:1]])
    best = np.full(a.shape, 1.0)
    for (x1, y1), (x2, y2) in zip(line[:-1], line[1:]):
        dx, dy = x2 - x1, y2 - y1
        t = np.clip(((a - x1) * dx + (b - y1) * dy) / max(dx * dx + dy * dy, 1e-12), 0, 1)
        best = np.minimum(best, np.hypot(a - x1 - t * dx, b - y1 - t * dy))
    return best


def box(a, b, centre, half, r):
    qx, qy = np.abs(a - centre[0]) - half[0] + r, np.abs(b - centre[1]) - half[1] + r
    return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r


def fold(d):
    """Height of the metal beside a gap `d` away: rolled edges, then a slot."""
    return -0.0045 * (1 - S.smooth(GAP * 0.6, GAP * 1.7, d)) - 0.0011 * np.exp(-(d / 0.0070) ** 2)


normal = np.zeros((SIZE, SIZE, 3), np.float32)
normal[..., 2] = 1
mask = np.zeros((SIZE, SIZE, 4), np.float32)
mask[..., 0] = 1


def draw(chart, paint):
    c = S.CHARTS[chart]
    d = S.DENSITY * c["scale"]
    w, h = int(c["size"][0] * d), int(c["size"][1] * d)
    x0, y0 = c["at"]
    w, h = min(w, SIZE - x0), min(h, SIZE - y0)
    col, row = np.meshgrid(np.arange(w) + 0.5, np.arange(h) + 0.5)
    a = (c["low"][0] + col / d).astype(np.float32)
    b = (c["low"][1] + c["size"][1] - row / d).astype(np.float32)
    height, gap, edge, rust, occlusion = paint(a, b)
    dy, dx = np.gradient(height, 1 / d)
    n = np.stack([-dx, dy, np.ones_like(dx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    normal[y0:y0 + h, x0:x0 + w] = n
    slot = 1 - S.smooth(GAP * 0.55, GAP * 1.3, gap)
    m = mask[y0:y0 + h, x0:x0 + w]
    m[..., 0] = np.clip(occlusion * (1 - 0.9 * slot) * (1 - 0.35 * np.exp(-gap / 0.010)), 0, 1)
    m[..., 1] = np.clip(0.8 * np.exp(-gap / 0.011) + 1.0 * slot, 0, 1)
    m[..., 2] = np.clip(edge, 0, 1)
    m[..., 3] = np.clip(rust, 0, 1)


def side(z, v):
    gap = np.full(z.shape, 1.0, np.float32)
    inner = S.side_top(np.clip(z, -S.END, S.END), S.LID)
    lids = (z < S.HOOD_BACK) | (z > S.TRUNK_FRONT)
    gap = np.where(lids, np.abs(inner - v), gap)
    rear = S.rear_door_gap()
    foot = float(np.interp(-0.425, rear[::-1, 1], rear[::-1, 0]))
    above = rear[rear[:, 1] > -0.40]
    # Down the front of each door, along its foot and up the back.
    fronts = [S.DOOR_FRONT] if S.DOOR_MIDDLE is None else [S.DOOR_FRONT, S.DOOR_MIDDLE]
    for i, at in enumerate(fronts):
        back = above if i == len(fronts) - 1 else np.array([[fronts[i + 1], 0.6], [fronts[i + 1], -0.395]])
        end = foot if i == len(fronts) - 1 else fronts[i + 1]
        gap = np.minimum(gap, to_line(z, v, np.vstack([back, [[end - 0.03, -0.425], [at + 0.03, -0.425], [at, -0.395], [at, 0.6]]])))
    height = fold(gap)
    edge = np.exp(-((gap - 0.0062) / 0.0025) ** 2) * 0.8
    pressed, dark = S.side_details(z, v)
    height = height + pressed
    for at, up in S.HANDLES:
        d = box(z, v, (at, up), (0.098, 0.034), 0.032)
        height -= 0.004 * (1 - S.smooth(-0.022, 0.002, d))
    line = S.crease_height(z)
    edge = np.maximum(edge, 0.55 * np.exp(-((v - line) / 0.004) ** 2))
    reach = S.arch_reach(z, v)
    edge = np.maximum(edge, np.exp(-np.maximum(reach, 0) / 0.006))
    # Rot starts where the road throws salt: the sills, behind the wheels, the
    # bottoms of the doors and wings, and the seam under each lid.
    rust = 0.85 * np.exp(-np.maximum(v + 0.47, 0) / 0.075)
    rust = np.maximum(rust, 0.95 * np.exp(-np.maximum(reach, 0) / 0.055))
    behind = np.zeros_like(z)
    for axle in S.AXLES:
        behind = np.maximum(behind, np.exp(-((z - axle - 0.50) / 0.11) ** 2) * np.exp(-((v + 0.38) / 0.16) ** 2))
    rust = np.maximum(rust, 0.9 * behind)
    rust = np.maximum(rust, 0.45 * np.exp(-gap / 0.02))
    top = S.shoulder_height(np.clip(z, -S.END, S.END))
    rust = np.maximum(rust, 0.30 * np.exp(-((v - top) / 0.03) ** 2))
    return height, np.where(dark > 0.5, 0.0, gap), edge, rust, np.ones_like(z)


def top(z, x):
    ax = np.abs(x)
    gap = np.where((z < S.HOOD_BACK) | (z > S.TRUNK_FRONT), np.abs(ax - S.LID), 1.0)
    across = ax < S.LID
    for at in (S.HOOD_BACK, S.TRUNK_FRONT):
        gap = np.minimum(gap, np.where(across, np.abs(z - at), 1.0))
    gap = np.minimum(gap, np.abs(np.abs(z) - S.U_END))
    height = fold(gap)
    edge = np.exp(-((gap - 0.0062) / 0.0025) ** 2) * 0.8
    edge = np.maximum(edge, 0.6 * np.exp(-((np.abs(z) - (S.END - S.ROUND * 0.5)) / 0.02) ** 2))
    rust = 0.35 * np.exp(-gap / 0.03) + 0.35 * np.exp(-(S.END - np.abs(z)) / 0.10) * across
    # Cowl grille.
    slots = np.maximum(np.abs(np.mod(x, 0.03) - 0.015) - 0.0035, np.abs(z - S.HOOD_BACK - 0.035) - 0.016)
    cut = (1 - S.smooth(-0.0005, 0.002, slots)) * (ax < 0.66)
    height -= 0.003 * cut
    return height, np.where(cut > 0.5, 0.0, gap), edge, rust, np.ones_like(z)


def cab(z, y):
    gap = np.full(z.shape, 1.0, np.float32)
    edge = np.zeros_like(z)
    rust = np.zeros_like(z)
    for window in S.side_windows():
        d = to_line(z, y, window, True)
        gap = np.minimum(gap, np.abs(d - 0.0235))
        edge = np.maximum(edge, 0.3 * np.exp(-d / 0.01))
        rust = np.maximum(rust, 0.45 * np.exp(-d / 0.02))
    gap = np.where((y > S.cab_y(0.05)) & (y < S.cab_y(0.92)), gap, 1.0)
    rust = np.maximum(rust, 0.55 * np.exp(-np.maximum(y - S.cab_y(0.03), 0) / 0.05))
    pressed, dark = S.cab_details(z, y)
    return fold(gap) * 0.7 + pressed, np.where(dark > 0.5, 0.0, gap), edge, rust, np.ones_like(z)


def glass(end):
    def paint(x, y):
        d = to_line(x, y, S.screen(end), True)
        rust = 0.6 * np.exp(-d / 0.025)
        pressed, dark = S.end_details(end, x, y)
        return pressed, np.where(dark > 0.5, 0.0, 1.0), 0.3 * np.exp(-d / 0.01), rust, np.ones_like(x)
    return paint


def end_face(end):
    def paint(x, y):
        lid = S.top(np.clip(x, -S.LID, S.LID).ravel(), np.full(x.size, end * S.U_END))[:, 1].reshape(x.shape)
        gap = np.where(np.abs(x) < S.LID, np.abs(y - lid), np.hypot(np.abs(x) - S.LID, y - lid))
        rust = 0.4 * np.exp(-gap / 0.03) + 0.6 * np.exp(-np.maximum(y + 0.34, 0) / 0.08)
        edge = np.exp(-((gap - 0.0062) / 0.0025) ** 2) * 0.8
        pressed, dark = S.end_details(end, x, y)
        return fold(gap) + pressed, np.where(dark > 0.5, 0.0, gap), edge, rust, np.ones_like(x)
    return paint


def roof(z, x):
    # Two long shallow ribs stop the panel drumming.
    height = np.zeros_like(z)
    for at in (-0.36, 0.36):
        height += 0.0016 * np.exp(-((x - at) / 0.014) ** 2) * S.smooth(S.RIBS[0], S.RIBS[0] + 0.10, z) * (1 - S.smooth(S.RIBS[1] - 0.12, S.RIBS[1], z))
    return height, np.full(z.shape, 1.0), np.zeros_like(z), np.full(z.shape, 0.12), np.ones_like(z)


draw("side", side)
draw("top", top)
draw("cab", cab)
draw("nose", end_face(-1))
draw("tail", S.own_sheet("tail") or end_face(1))
draw("front_glass", glass(-1))
draw("rear_glass", glass(1))
draw("roof", roof)
for chart in S.CHARTS:
    if chart not in ("side", "top", "cab", "nose", "tail", "front_glass", "rear_glass", "roof", "blank"):
        draw(chart, S.own_sheet(chart))
out = f"{sys.argv[2]}/{'sheet' if sys.argv[1] == 'sedan' else sys.argv[1]}"
if len(sys.argv) > 3:
    ao = Image.open(sys.argv[3]).convert("L").resize((SIZE, SIZE), Image.BICUBIC)
    # Never quite black: what the trim covers shows once a dent swallows the trim.
    mask[..., 0] *= np.maximum(np.asarray(ao, np.float32) / 255, 0.38)
Image.fromarray(np.uint8(np.clip(normal * 0.5 + 0.5, 0, 1) * 255 + 0.5)).save(f"{out}_normal.png")
Image.fromarray(np.uint8(np.clip(mask, 0, 1) * 255 + 0.5), "RGBA").save(f"{out}_mask.png")
