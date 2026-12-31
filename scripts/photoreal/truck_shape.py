# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal tow truck's measurements and curves, put in sedan_shape's place.

A made-up early-80s one-ton pickup, belonging to whoever runs the derby: a tall
square nose, a short cab, and a bed that is a box of its own with a gap behind
the cab. Importing this changes sedan_shape for the whole program (see
muscle_shape.py). Cab, bed, lamps, beacon and hitch are where the generated
truck has them (CarBodyBuilder.PICKUP), and so inside the same colliders.
"""
import numpy as np

import sedan_shape as S
from sedan_shape import curve, rounded, smooth

S.END = 2.925
S.ROUND = 0.060
S.SHOULDER = 0.044
S.LID = 0.865
S.HOOD_BACK = -1.545
S.TRUNK_FRONT = 9.0        # none
S.AXLES = (-1.75, 1.75)
S.AXLE_Y = -0.40
S.ARCH = 0.475
S.DOOR_FRONT = -1.345
S.DOOR_MIDDLE = None
S.HANDLES = [(0.030, 0.240)]
S.STRIP = (-1.36, 9.0)
S.ARCH_POWER = (3.2, 3.2)
S.ARCH_TALL = (0.98, 0.98)
S.LIP = (0.017, 0.040)
S.BRIGHT = False
S.HOOD_FOLDS = (-0.56, -0.52, 0.52, 0.56)
S.RIBS = (-0.95, 0.10)
S.CAB = dict(length=1.86, z=-0.6, height=0.83, front_rake=0.45, rear_rake=0.03, inset=0.10, bow=0.14, rear_bow=0.03, half=0.95)
S.CAB_Y = 0.798145
S.CAB_FOOT = -0.045
S.CAB_STEP = 0.070

CAB_BACK = 0.352           # where the cab's sheet metal ends
BED = (0.400, S.END)       # and the bed's begins
DECK = 0.405               # its floor
RAIL = 0.850               # top of its sides
BED_ROLL = 0.030           # radius of their top edge

# Longer than the cars, in pieces: the cab with its wings has the top strip of
# the sheet to itself up to the bed, which is drawn smaller beside it. Both are
# there once for the two sides.
S.CHARTS["side"] = dict(at=(0, 0), low=(-2.99, -0.605), size=(3.38, 1.10), scale=1.0)
S.CHARTS["top"] = dict(at=(0, 830), low=(-2.99, -0.92), size=(1.86, 1.84), scale=1.0)
S.CHARTS["cab"] = dict(at=(1400, 1000), low=(-1.60, 0.33), size=(2.00, 0.90), scale=1.0)
S.CHARTS["nose"] = dict(at=(0, 2215), low=(-1.06, -0.46), size=(2.12, 0.94), scale=1.0)
S.CHARTS["tail"] = dict(at=(1600, 2215), low=(-1.06, -0.46), size=(2.12, 1.34), scale=0.85)
S.CHARTS["front_glass"] = dict(at=(0, 3075), low=(-1.0, 0.33), size=(2.0, 0.92), scale=0.85)
S.CHARTS["rear_glass"] = dict(at=(1300, 3075), low=(-1.0, 0.33), size=(2.0, 0.92), scale=0.85)
S.CHARTS["roof"] = dict(at=(2600, 3075), low=(-1.55, -0.92), size=(1.95, 1.84), scale=0.72)
S.CHARTS["bed"] = dict(at=(2530, 0), low=(0.38, -0.56), size=(2.64, 1.50), scale=0.73)
S.CHARTS["gate"] = dict(at=(3000, 1000), low=(-0.98, 0.36), size=(1.96, 0.56), scale=0.70)
S.CHARTS["blank"]["at"] = (3850, 3850)
S.CAB_SHARED = (1395, 995, 2895, 1675)


def shoulder_height(z):
    return curve([[-2.925, 0.318], [-2.6, 0.338], [-2.0, 0.366], [-1.55, 0.388], [-1.2, 0.398], [2.925, 0.398]], z)


def bottom(z):
    return curve([[-2.925, -0.40], [-2.6, -0.49], [-2.2, -0.56], [-1.7, -0.58], [1.8, -0.56], [2.3, -0.52], [2.925, -0.44]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 1.020 - np.where(z < 0, 0.030, 0.0) * np.abs(z / S.END) ** 5 - 0.004 * np.abs(z / S.END) ** 2


def crease_height(z):
    return 0.205 + 0.0 * np.asarray(z, float)


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.5 * smooth(2.3, 2.85, np.abs(z))
    # A shoulder line, a long hollow under it and a second line low down: the
    # same all the way along, cab and bed alike.
    x = -0.013 * ends * smooth(line - 0.010, line + 0.014, y)
    x = x - 0.030 * np.clip((y - line + 0.02) / 0.24, 0, 1.2) ** 1.7 * (np.asarray(z) < 0.38)
    x = x - 0.016 * ends * np.exp(-((y - (line - 0.090)) / 0.052) ** 2)
    x = x + 0.008 * ends * np.exp(-(np.maximum(y + 0.200, 0) / 0.045) ** 2) * smooth(-0.32, -0.200, y)
    x = x - 0.055 * np.clip((-0.12 - y) / 0.46, 0, 1) ** 1.9
    low = np.clip((bottom(z) + 0.045 - y) / 0.045, 0, 1)
    x = x - 0.045 * (1 - np.sqrt(np.clip(1 - low * low, 0, 1)))
    reach = S.arch_reach(z, y)
    return x + S.LIP[0] * np.exp(-(np.maximum(reach, 0) / S.LIP[1]) ** 2)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.050, 0.012), np.where(front, 0.030, 0.0)
    return bow * (np.abs(x) / 0.98) ** 2.6 + lean * np.clip((0.30 - y) / 0.70, 0, 1)


def strip_width(z):
    z = np.asarray(z, float)
    f = np.clip((shoulder_height(z) - S.CAB_LOW) / S.CAB["height"], 0, 1)
    return np.where((z > S.STRIP[0]) & (z < S.STRIP[1]), S.cab_half(f) - 0.007, S.LID)


def lid_height(x, z):
    ax = np.abs(x)
    y = shoulder_height(z) - 0.012 + 0.030 * (1 - (ax / S.LID) ** 2) * (1 - 0.35 * smooth(-2.5, -2.925, z))
    # A wide raised middle with a shallow trough down it.
    raised = smooth(-2.86, -2.62, z) * smooth(S.HOOD_BACK + 0.02, S.HOOD_BACK - 0.10, z)
    return y + raised * (0.018 * (1 - smooth(0.515, 0.565, ax)) - 0.008 * (1 - smooth(0.16, 0.22, ax)))


def deck_foot(end, x):
    return np.full(np.shape(x), 0.02)


def rear_door_gap():
    return np.array([[0.150, 0.60], [0.150, 0.30], [0.150, 0.0], [0.150, -0.30], [0.150, -0.62]])


def side_windows():
    lo, hi = 0.100, 0.835
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    return (rounded([[a0 + 0.080, S.cab_y(lo)], [0.095, S.cab_y(lo)], [0.095, S.cab_y(hi)], [a1 + 0.075, S.cab_y(hi)]], [0.035, 0.045, 0.055, 0.06]),)


def screen(end):
    lo, hi = (0.080, 0.845) if end < 0 else (0.260, 0.800)
    gap = 0.085 if end < 0 else 0.170
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.065, 0.065, 0.075, 0.075])


NOSE_OPENING = rounded([[-0.880, -0.105], [0.880, -0.105], [0.880, 0.190], [-0.880, 0.190]], 0.030, 4)


def nose_openings():
    return [NOSE_OPENING]


def tail_openings():
    return []


def bed_side(u, v):
    """The bed's outside, u along the truck, v up from the sill, over the rail
    and down again inside to the floor."""
    a = np.clip((u - (S.END - S.ROUND)) / S.ROUND, 0, np.pi / 2)
    z = np.where(a > 0, S.END - S.ROUND + S.ROUND * np.sin(a), u)
    inset = S.ROUND * (1 - np.cos(a))
    foot = RAIL - BED_ROLL
    y0 = np.minimum(v, foot)
    x0 = half_width(z) + side_profile(z, np.minimum(y0, 0.40)) - 0.018 * smooth(0.40, 0.82, y0) + 0.010 * smooth(foot - 0.050, foot - 0.030, y0)
    phi = np.clip((v - foot) / BED_ROLL, 0, np.pi)
    flat = 0.058                                   # the rail's top, between two rolls
    over = np.clip(v - foot - BED_ROLL * np.pi / 2, 0, flat)
    phi = np.clip((v - foot - over) / BED_ROLL, 0, np.pi)
    x = x0 - BED_ROLL * (1 - np.cos(phi)) - over
    y = np.where(v < foot, v, foot + BED_ROLL * np.sin(phi))
    down = np.maximum(v - foot - flat - BED_ROLL * np.pi, 0)
    return np.stack([x - inset * (1 - smooth(0.0, 1.2, phi)), y - down, z], -1)


def _bed_sheet(z, v):
    reach = S.arch_reach(z, v)
    # A tank on each side, a flap over each.
    q = np.maximum(np.abs(z - 0.86) - 0.070, np.abs(v - 0.085) - 0.070)
    flap = np.where(v < 0.5, np.abs(q), 1.0)
    height = -0.0045 * (1 - smooth(0.0012, 0.0034, flap))
    edge = np.maximum(0.55 * np.exp(-((v - crease_height(z)) / 0.004) ** 2), np.exp(-np.maximum(reach, 0) / 0.006))
    rail = np.exp(-(np.maximum(RAIL - BED_ROLL - v, 0) / 0.02) ** 2)
    edge = np.maximum(edge, 0.75 * rail)
    rust = 0.85 * np.exp(-np.maximum(v + 0.50, 0) / 0.075)
    rust = np.maximum(rust, 0.95 * np.exp(-np.maximum(reach, 0) / 0.055))
    rust = np.maximum(rust, 0.9 * np.exp(-((z - S.AXLES[1] - 0.52) / 0.11) ** 2) * np.exp(-((v + 0.40) / 0.16) ** 2))
    rust = np.maximum(rust, 0.50 * rail)
    return height, np.where(flap < 0.002, 0.0, 1.0), edge, rust, np.ones_like(z)


def _tail_sheet(x, y):
    rust = np.maximum(0.7 * np.exp(-np.maximum(y + 0.38, 0) / 0.08), 0.5 * np.exp(-np.abs(y - 0.40) / 0.03))
    return np.zeros_like(x), np.ones_like(x), 0.5 * np.exp(-np.abs(y - 0.40) / 0.006), rust, np.ones_like(x)


def _gate_sheet(x, y):
    d = np.minimum(0.794 - np.abs(x), np.minimum(y - DECK - 0.004, RAIL + 0.006 - y))
    rust = np.maximum(0.8 * np.exp(-np.maximum(y - DECK, 0) / 0.05), 0.3 * np.exp(-np.maximum(d, 0) / 0.03))
    return np.zeros_like(x), np.maximum(d, 0) + 0.002, 0.8 * np.exp(-np.maximum(d, 0) / 0.006), rust, np.ones_like(x)


def own_sheet(chart):
    return {"bed": _bed_sheet, "tail": _tail_sheet, "gate": _gate_sheet}.get(chart)


BED_TOP = RAIL - BED_ROLL + 0.058 + BED_ROLL * np.pi     # v where it turns down inside

for _name in ("shoulder_height", "bottom", "half_width", "crease_height", "side_profile", "end_shift", "strip_width", "lid_height", "deck_foot",
              "rear_door_gap", "side_windows", "screen", "nose_openings", "tail_openings", "own_sheet"):
    setattr(S, _name, globals()[_name])
S.settle()
