# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal econobox's measurements and curves, put in sedan_shape's place.

A made-up early-80s front-drive family car: three small upright boxes, nearly
flat sides, grey plastic bumpers with a black strip and amber lamps on the
corners. Importing this changes sedan_shape for the whole program (see
muscle_shape.py). The cab keeps the generated econobox's size and lean, so
interior, cage and driver fit.
"""
import numpy as np

import sedan_shape as S
import late_shape as L
from sedan_shape import curve, rounded, smooth

S.END = 2.155
S.ROUND = 0.038
S.SHOULDER = 0.032
S.LID = 0.672
S.HOOD_BACK = -0.993
S.TRUNK_FRONT = 1.482
S.AXLES = (-1.25, 1.25)
S.AXLE_Y = -0.34974
S.ARCH = 0.385
S.DOOR_FRONT = -0.892
S.DOOR_MIDDLE = 0.183
S.HANDLES = [(0.060, 0.238), (0.985, 0.238)]
S.STRIP = (-0.79, 1.29)
S.ARCH_POWER = (2.3, 2.3)
S.ARCH_TALL = (1.0, 1.0)
S.LIP = (0.009, 0.026)
S.BRIGHT = False
S.CHROMED = False
S.RAIL = 0.9
S.HOOD_FOLDS = (-0.37, -0.34, 0.34, 0.37)
S.TRUNK_FOLDS = (-0.44, -0.41, 0.41, 0.44)
S.RIBS = (-0.25, 0.85)
S.CAB = dict(length=2.33540, z=0.229294, height=0.58, front_rake=0.543511, rear_rake=0.424618, inset=0.14, bow=0.11, rear_bow=0.09, half=0.785253)
S.CAB_Y = 0.616725
S.CHARTS["cab"]["low"] = (-1.02, 0.29)
for _glass in ("front_glass", "rear_glass"):
    S.CHARTS[_glass].update(low=(-0.95, 0.28), size=(1.90, 0.62))
S.CHARTS["roof"]["low"] = (-0.62, -0.86)


def shoulder_height(z):
    return curve([[-2.155, 0.226], [-1.85, 0.258], [-1.36, 0.283], [-1.02, 0.300], [-0.6, 0.320], [0.2, 0.331], [1.23, 0.339], [1.7, 0.336], [2.155, 0.318]], z)


def bottom(z):
    return curve([[-2.155, -0.37], [-1.85, -0.43], [-1.5, -0.50], [-1.0, -0.52], [1.0, -0.52], [1.5, -0.50], [1.85, -0.43], [2.155, -0.36]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 0.856 - 0.025 * np.abs(z / S.END) ** 2 - 0.013 * np.abs(z / S.END) ** 6


def crease_height(z):
    return 0.176 + 0.008 * np.asarray(z, float) / 2.1


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.5 * smooth(1.6, 2.1, np.abs(z))
    # Nearly flat, but pressed: crowned between the folds, or it would drum.
    x = -0.008 * ends * smooth(line - 0.007, line + 0.010, y)
    x = x - 0.026 * np.clip((y - line + 0.01) / 0.14, 0, 1.2) ** 1.7
    x = x - 0.009 * ends * np.exp(-((y - (line - 0.065)) / 0.050) ** 2)
    x = x + 0.007 * ends * np.exp(-((y + 0.080) / 0.090) ** 2)
    # A second, softer fold low down.
    x = x + 0.005 * ends * np.exp(-(np.maximum(y + 0.300, 0) / 0.040) ** 2) * smooth(-0.40, -0.300, y) * smooth(0.95, 0.72, np.abs(z))
    x = x - 0.056 * np.clip((-0.06 - y) / 0.46, 0, 1) ** 1.9
    return x + L.rolled_sill(z, y) + L.wheel_lips(z, y)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.060, 0.040), np.where(front, 0.050, 0.030)
    return bow * (np.abs(x) / 0.82) ** 2.4 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def lid_height(x, z):
    ax = np.abs(x)
    ahead = smooth(S.HOOD_BACK + 0.25, S.HOOD_BACK - 0.05, z)
    nose = smooth(-2.12, -1.80, z)
    y = shoulder_height(z) - 0.011 + 0.038 * (1 - (ax / S.LID) ** 2) * (1 - 0.4 * smooth(1.7, 2.1, np.abs(z)))
    # Arched from the nose to the screen as well.
    y = y + 0.010 * (1 - (ax / S.LID) ** 4) * np.sin(np.pi * np.clip((z + 2.10) / (S.HOOD_BACK + 2.10), 0, 1)) ** 2
    y = y + ahead * (0.25 + 0.75 * nose) * 0.011 * (1 - smooth(0.335, 0.375, ax))
    behind = smooth(S.TRUNK_FRONT, S.TRUNK_FRONT + 0.15, z) * (1 - smooth(1.95, 2.10, z))
    return y - behind * 0.006 * (1 - smooth(0.405, 0.445, ax))


def rear_door_gap():
    return L.door_over_arch(1.135)


def side_windows():
    lo, hi = 0.115, 0.868
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    post = S.DOOR_MIDDLE
    front = [[a0 + 0.068, S.cab_y(lo)], [post - 0.036, S.cab_y(lo)], [post - 0.034, S.cab_y(hi)], [a1 + 0.058, S.cab_y(hi)]]
    rear = [[post + 0.036, S.cab_y(lo)], [1.070, S.cab_y(lo)], [1.066, S.cab_y(0.33)], [0.845, S.cab_y(hi)], [post + 0.034, S.cab_y(hi)]]
    return rounded(front, [0.03, 0.02, 0.03, 0.045]), rounded(rear, [0.02, 0.03, 0.10, 0.05, 0.03])


def screen(end):
    lo, hi = (0.085, 0.872) if end < 0 else (0.120, 0.860)
    gap = 0.065 if end < 0 else 0.100
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.045, 0.045, 0.055, 0.055])


FACE = (-0.072, 0.100)         # lamps and grille, from and to
LAMP = (0.565, 0.014)
CORNER = dict(inner=(0.728, 0.728), back=(1.970, 1.990), low=(-0.072, -0.068), high=(0.100, 0.102))
_face, _flank = L.lamp_hole(-1, **CORNER)


def nose_openings():
    return [rounded([[-0.716, FACE[0]], [0.716, FACE[0]], [0.716, FACE[1]], [-0.716, FACE[1]]], 0.010, 3)]


def tail_openings():
    return L.mirrored(rounded([[0.345, 0.012], [0.770, 0.012], [0.770, 0.200], [0.345, 0.200]], 0.016, 4))


def side_cuts():
    return [_flank]


def face_cuts(end):
    return _face if end < 0 else []


def side_details(z, v):
    line, slot = L.groove(np.abs(L.box(z, v, (1.72, 0.100), (0.072, 0.070), 0.012)), 0.0014)
    return line, slot


def cab_details(z, y):
    # The flow-through vent behind the rear door, pressed slots in a grille.
    height, dark = np.zeros_like(z), np.zeros_like(z)
    lean = -0.62 * (y - S.cab_y(0.35))
    for k in range(4):
        slot = 1 - smooth(-0.001, 0.0025, L.box(z - 1.140 - lean - k * 0.014, y, (0.0, S.cab_y(0.34)), (0.0030, 0.060), 0.003))
        height -= 0.005 * slot
        dark = np.maximum(dark, slot)
    return height, dark


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    d = L.box(x, y, (0.0, 0.098), (0.200, 0.092), 0.018)
    return -0.009 * (1 - smooth(-0.010, 0.006, d)), np.zeros_like(x)


L.use(shoulder_height=shoulder_height, bottom=bottom, half_width=half_width, crease_height=crease_height, side_profile=side_profile, end_shift=end_shift,
      lid_height=lid_height, rear_door_gap=rear_door_gap, side_windows=side_windows, screen=screen, nose_openings=nose_openings,
      tail_openings=tail_openings, side_cuts=side_cuts, face_cuts=face_cuts, side_details=side_details, cab_details=cab_details, end_details=end_details)

_section = [[-0.160, -0.322], [-0.030, -0.326], [-0.007, -0.298], [0.0, -0.270], [0.0, -0.182], [-0.010, -0.152], [-0.160, -0.140]]
FRONT = L.Cover(-1, 2.262, (0.062, 2.4), 0.024, 0.085, -1.875, _section, ease=0.010, flank=0.24)
REAR = L.Cover(1, 2.262, (0.044, 2.4), 0.024, 0.085, 1.875, _section, ease=0.010, flank=0.24)
L.cover_charts(FRONT, REAR)


def own_sheet(chart):
    for cover in (FRONT, REAR):
        if chart == cover.chart:
            return cover.sheet()
    return None


S.own_sheet = own_sheet
