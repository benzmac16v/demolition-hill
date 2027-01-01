# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal wedge's measurements and curves, put in sedan_shape's place.

A made-up mid-80s sport coupe: a folded doorstop with a low nose and a high
tail, four slim lamps in a black band, black plastic from arch to arch, louvred
quarter windows and a spoiler. Importing this changes sedan_shape for the whole
program (see muscle_shape.py). The cab keeps the generated wedge's size and
lean, so interior, cage and driver fit.
"""
import numpy as np

import sedan_shape as S
import late_shape as L
from sedan_shape import curve, rounded, smooth

S.END = 2.235
S.ROUND = 0.040
S.SHOULDER = 0.034
S.LID = 0.700
S.HOOD_BACK = -0.830
S.TRUNK_FRONT = 1.610
S.AXLES = (-1.275, 1.275)
S.AXLE_Y = -0.334
S.ARCH = 0.405
S.DOOR_FRONT = -0.696
S.DOOR_MIDDLE = None
S.HANDLES = [(0.540, 0.243)]
S.STRIP = (-0.60, 1.43)
S.ARCH_POWER = (2.4, 2.4)
S.ARCH_TALL = (1.0, 1.0)
S.LIP = (0.010, 0.028)
S.BRIGHT = False
S.CHROMED = False
S.RAIL = 0.6
S.HOOD_FOLDS = (-0.44, -0.40, 0.40, 0.44)
S.TRUNK_FOLDS = (-0.40, 0.40)
S.BELT_ENDS = 0.98
S.RIBS = (9.0, 9.5)        # none
S.CAB = dict(length=2.41412, z=0.438931, height=0.51, front_rake=0.77252, rear_rake=0.92176, inset=0.18, bow=0.14, rear_bow=0.10, half=0.81313)
S.CAB_Y = 0.582149
S.CHARTS["cab"]["low"] = (-0.75, 0.29)
S.CHARTS["front_glass"]["low"] = S.CHARTS["rear_glass"]["low"] = (-0.95, 0.28)
S.CHARTS["roof"]["low"] = (-0.38, -0.86)


def shoulder_height(z):
    # One straight rising line, kicked up behind the door.
    return curve([[-2.235, 0.150], [-1.9, 0.192], [-1.4, 0.243], [-0.83, 0.297], [-0.4, 0.314], [0.5, 0.330], [0.9, 0.343], [1.3, 0.372], [1.6, 0.386], [2.0, 0.388], [2.235, 0.378]], z)


def bottom(z):
    # High at the ends, where the bumpers hang lower.
    return curve([[-2.235, -0.32], [-1.9, -0.35], [-1.70, -0.375], [-1.4, -0.49], [-1.0, -0.52], [1.0, -0.52], [1.4, -0.49], [1.70, -0.385], [2.0, -0.35], [2.235, -0.32]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 0.888 - 0.026 * np.abs(z / S.END) ** 2 - 0.014 * np.abs(z / S.END) ** 6


def crease_height(z):
    return 0.172 + 0.030 * np.asarray(z, float) / 2.2


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.5 * smooth(1.7, 2.2, np.abs(z))
    # Folded like paper: a sharp shelf. What lies between the folds only looks
    # flat: steel pressed truly flat would drum, so it's all slightly crowned.
    x = -0.010 * ends * smooth(line - 0.005, line + 0.008, y)
    x = x - 0.028 * np.clip((y - line + 0.01) / 0.16, 0, 1.2) ** 1.7
    x = x - 0.009 * ends * np.exp(-((y - (line - 0.060)) / 0.045) ** 2)
    x = x - 0.016 * np.clip((line - y) / 0.30, 0, 1) ** 1.5
    x = x + 0.007 * ends * np.exp(-((y + 0.085) / 0.085) ** 2)
    x = x - 0.058 * np.clip((-0.13 - y) / 0.39, 0, 1) ** 1.6
    return x + L.rolled_sill(z, y) + L.wheel_lips(z, y)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.085, 0.045), np.where(front, 0.075, 0.050)
    return bow * (np.abs(x) / 0.85) ** 2.4 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def lid_height(x, z):
    ax = np.abs(x)
    ahead = smooth(S.HOOD_BACK + 0.25, S.HOOD_BACK - 0.05, z)
    nose = smooth(-2.18, -1.70, z)
    y = shoulder_height(z) - 0.012 + 0.038 * (1 - (ax / S.LID) ** 2) * (1 - 0.4 * smooth(1.7, 2.2, np.abs(z)))
    # Arched from the nose to the screen as well.
    y = y + 0.011 * (1 - (ax / S.LID) ** 4) * np.sin(np.pi * np.clip((z + 2.18) / (S.HOOD_BACK + 2.18), 0, 1)) ** 2
    # A flat raised middle with a fold either side, running out at the nose.
    y = y + ahead * nose * 0.017 * (1 - smooth(0.400, 0.440, ax))
    behind = smooth(S.TRUNK_FRONT, S.TRUNK_FRONT + 0.15, z) * (1 - smooth(2.05, 2.20, z))
    return y - behind * 0.006 * (1 - smooth(0.385, 0.415, ax))


def deck_foot(end, x):
    if end < 0:
        return np.full(np.shape(x), 0.03)
    return (lid_height(np.asarray(x), np.full(np.shape(x), 1.56)) - S.CAB_LOW) / S.CAB["height"] - 0.030


def rear_door_gap():
    return np.array([[0.700, 0.60], [0.697, 0.30], [0.690, 0.10], [0.682, -0.10], [0.678, -0.30], [0.676, -0.56]])


def side_windows():
    lo, hi = 0.120, 0.868
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    door = [[a0 + 0.070, S.cab_y(lo)], [0.645, S.cab_y(lo)], [0.580, S.cab_y(hi)], [a1 + 0.055, S.cab_y(hi)]]
    quarter = [[0.735, S.cab_y(0.175)], [1.190, S.cab_y(0.175)], [0.775, S.cab_y(0.835)], [0.677, S.cab_y(0.835)]]
    return rounded(door, [0.03, 0.02, 0.03, 0.05]), rounded(quarter, [0.02, 0.05, 0.05, 0.02])


def screen(end):
    lo, hi = (0.085, 0.872) if end < 0 else (0.205, 0.882)
    gap = 0.065 if end < 0 else 0.095
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.045, 0.045, 0.055, 0.055])


BAND = (-0.040, 0.062)         # the black band across the nose
LAMPS = (0.640, 0.452)
TAIL_BAND = (0.128, 0.290)


def nose_openings():
    return [rounded([[-0.745, BAND[0]], [0.745, BAND[0]], [0.745, BAND[1]], [-0.745, BAND[1]]], 0.010, 3)]


def tail_openings():
    return [rounded([[-0.765, TAIL_BAND[0]], [0.765, TAIL_BAND[0]], [0.765, TAIL_BAND[1]], [-0.765, TAIL_BAND[1]]], 0.016, 3)]


CORNER = dict(inner=(0.768, 0.768), back=(2.020, 2.050), low=(-0.040, -0.034), high=(0.062, 0.066))
_face, _flank = L.lamp_hole(-1, **CORNER)


def side_cuts():
    return [_flank]


def face_cuts(end):
    return _face if end < 0 else []


SLOTS = (-0.010, 0.030, 0.070)


def side_details(z, v):
    height, dark = np.zeros_like(z), np.zeros_like(z)
    # Three cooling slots in the front wing.
    for y in SLOTS:
        d = L.box(z, v, (-0.785, y), (0.046, 0.0070), 0.006)
        slot = 1 - smooth(-0.001, 0.0025, d)
        height += 0.0030 * np.exp(-((v - y - 0.014) / 0.006) ** 2) * (1 - smooth(0.038, 0.050, np.abs(z + 0.785))) - 0.006 * slot
        dark = np.maximum(dark, slot)
    # The fuel filler's door.
    line, slot = L.groove(np.abs(L.box(z, v, (1.60, 0.262), (0.070, 0.066), 0.010)), 0.0014)
    return height + line, np.maximum(dark, slot)


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    # A recess for the plate.
    d = L.box(x, y, (0.0, 0.030), (0.185, 0.088), 0.015)
    return -0.010 * (1 - smooth(-0.010, 0.006, d)), np.zeros_like(x)


L.use(shoulder_height=shoulder_height, bottom=bottom, half_width=half_width, crease_height=crease_height, side_profile=side_profile, end_shift=end_shift,
      lid_height=lid_height, deck_foot=deck_foot, rear_door_gap=rear_door_gap, side_windows=side_windows, screen=screen, nose_openings=nose_openings,
      tail_openings=tail_openings, side_cuts=side_cuts, face_cuts=face_cuts, side_details=side_details, end_details=end_details)

FRONT = L.Cover(-1, 2.335, (0.090, 2.4), 0.015, 0.11, -1.722,
                [[-0.155, -0.395], [-0.050, -0.402], [-0.026, -0.318], [0.0, -0.270], [0.0, -0.108], [-0.014, -0.082], [-0.155, -0.066]], ease=0.010)
REAR = L.Cover(1, 2.335, (0.052, 2.4), 0.015, 0.11, 1.722,
               [[-0.155, -0.385], [-0.050, -0.392], [-0.022, -0.318], [0.0, -0.270], [0.0, -0.108], [-0.014, -0.082], [-0.155, -0.066]], ease=0.010)
L.cover_charts(FRONT, REAR)


def own_sheet(chart):
    for cover in (FRONT, REAR):
        if chart == cover.chart:
            return cover.sheet(grooves=(cover.v_at(-0.280),), ribs=((cover.v_at(-0.135), 0.004, 0.002),))
    return None


S.own_sheet = own_sheet
