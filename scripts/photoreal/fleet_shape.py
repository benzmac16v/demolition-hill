# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal fleet car's measurements and curves, put in sedan_shape's place.

A made-up early-80s American full-size four-door, the kind bought by the
hundred for taxi ranks and sheriffs: square as a brick, a formal upright grille,
four rectangular lamps over slim turn lamps, and three square lamps a side at
the back. Importing this changes sedan_shape for the whole program (see
muscle_shape.py). The cab keeps the generated car's size and lean.
"""
import numpy as np

import sedan_shape as S
from sedan_shape import curve, rounded, smooth

S.END = 2.590
S.ROUND = 0.036
S.SHOULDER = 0.034
S.LID = 0.80
S.HOOD_BACK = -1.068
S.TRUNK_FRONT = 1.595
S.AXLES = (-1.46, 1.46)
S.AXLE_Y = -0.353
S.ARCH = 0.435
S.DOOR_FRONT = -0.963
S.DOOR_MIDDLE = 0.222
S.HANDLES = [(0.052, 0.212), (0.925, 0.212)]
S.STRIP = (-0.870, 1.390)
S.ARCH_POWER = (2.6, 2.7)
S.ARCH_TALL = (1.0, 0.86)
S.LIP = (0.012, 0.026)
S.HOOD_FOLDS = (-0.330, -0.305, -0.016, 0.016, 0.305, 0.330)
S.TRUNK_FOLDS = (-0.56, -0.535, 0.535, 0.56)
S.RIBS = (-0.06, 0.92)
S.CAB = dict(length=2.521875, z=0.247243, height=0.54, front_rake=0.6725, rear_rake=0.31647, inset=0.15, bow=0.13, rear_bow=0.10, half=0.910707)
S.CAB_Y = 0.588668
S.CHARTS["cab"]["low"] = (-1.06, 0.285)


def shoulder_height(z):
    # As good as level from the lamps to the tail.
    return curve([[-2.59, 0.262], [-2.2, 0.276], [-1.6, 0.292], [-1.0, 0.312], [-0.5, 0.326], [0.6, 0.332], [1.5, 0.338], [2.1, 0.333], [2.59, 0.318]], z)


def bottom(z):
    return curve([[-2.59, -0.36], [-2.3, -0.42], [-1.95, -0.49], [-1.46, -0.52], [0.0, -0.52], [1.6, -0.52], [2.0, -0.49], [2.35, -0.43], [2.59, -0.36]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 0.980 - 0.013 * np.abs(z / S.END) ** 2 - 0.012 * np.abs(z / S.END) ** 8


def crease_height(z):
    return 0.176 + 0.008 * np.asarray(z, float) / 2.6


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.35 * smooth(2.0, 2.58, np.abs(z))
    # A shelf folded sharp right under the windows, flat slabs above and below.
    x = -0.015 * ends * smooth(line - 0.008, line + 0.011, y)
    x = x - 0.022 * np.clip((y - line + 0.02) / 0.17, 0, 1.2) ** 1.4
    x = x - 0.007 * ends * np.exp(-((y - (line - 0.050)) / 0.032) ** 2)
    x = x - 0.010 * np.clip((line - 0.06 - y) / 0.30, 0, 1)
    # Folded in again below the rubbing strip.
    x = x - 0.060 * np.clip((-0.155 - y) / 0.365, 0, 1) ** 1.35
    low = np.clip((bottom(z) + 0.040 - y) / 0.040, 0, 1)
    x = x - 0.040 * (1 - np.sqrt(np.clip(1 - low * low, 0, 1)))
    return x + S.LIP[0] * np.exp(-(np.maximum(S.arch_reach(z, y), 0) / S.LIP[1]) ** 2)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.060, 0.045), np.where(front, 0.018, 0.022)
    return bow * (np.abs(x) / 0.95) ** 2.4 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def lid_height(x, z):
    ax = np.abs(x)
    ahead = smooth(S.HOOD_BACK + 0.25, S.HOOD_BACK - 0.05, z)
    nose = 1 - 0.25 * smooth(-1.9, -2.55, z)
    y = shoulder_height(z) - 0.011 + 0.026 * (1 - (ax / S.LID) ** 2) * (1 - 0.25 * smooth(2.0, 2.59, np.abs(z)))
    # A raised panel as wide as the grille runs all the way back.
    y = y + ahead * nose * 0.015 * (1 - smooth(0.303, 0.332, ax))
    y = y + ahead * nose * 0.007 * (1 - smooth(0.004, 0.018, ax))
    behind = smooth(S.TRUNK_FRONT, S.TRUNK_FRONT + 0.15, z) * (1 - 0.5 * smooth(2.25, 2.55, z))
    return y - behind * 0.008 * (1 - smooth(0.533, 0.562, ax))


def rear_door_gap():
    pts = [[1.120, 0.60], [1.120, 0.30], [1.119, 0.15], [1.113, 0.03]]
    arch = S.arch_line(True, 60)
    out = arch - [S.AXLES[1], S.AXLE_Y]
    out = arch + out / np.linalg.norm(out, axis=1, keepdims=True) * 0.045
    keep = out[(out[:, 0] < 1.118) & (out[:, 1] < -0.020)][::-1]
    return np.concatenate([np.array(pts), keep, [[keep[-1][0] - 0.004, -0.56]]])


def side_windows():
    lo, hi = 0.105, 0.865
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    post = S.DOOR_MIDDLE
    front = [[a0 + 0.070, S.cab_y(lo)], [post - 0.038, S.cab_y(lo)], [post - 0.034, S.cab_y(hi)], [a1 + 0.060, S.cab_y(hi)]]
    rear = [[post + 0.038, S.cab_y(lo)], [1.085, S.cab_y(lo)], [1.085, S.cab_y(0.34)], [0.930, S.cab_y(hi)], [post + 0.034, S.cab_y(hi)]]
    return rounded(front, [0.022, 0.014, 0.020, 0.035]), rounded(rear, [0.014, 0.022, 0.06, 0.035, 0.020])


def screen(end):
    lo, hi = (0.080, 0.872) if end < 0 else (0.110, 0.855)
    gap = 0.070 if end < 0 else 0.095
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.040, 0.040, 0.050, 0.050])


def mirrored(right):
    left = right.copy()
    left[:, 0] *= -1
    return [right, left[::-1]]


def box(x0, x1, y0, y1, r):
    return rounded([[x0, y0], [x1, y0], [x1, y1], [x0, y1]], r, 4)


GRILLE = (0.285, -0.112, 0.196)           # half its width, foot and top
LAMPS = (0.365, 0.905, -0.096, 0.176)


def nose_openings():
    wide, low, high = GRILLE
    return mirrored(box(*LAMPS, 0.016)) + [box(-wide, wide, low, high, 0.012)]


CELLS = (0.420, 0.592, 0.764)             # middles of the tail lamps
CELL = (0.070, 0.066)


def tail_openings():
    found = []
    for x in CELLS:
        found += mirrored(box(x - CELL[0], x + CELL[0], 0.052 - CELL[1], 0.052 + CELL[1], 0.014))
    return found


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    # A shallow panel pressed round the lamps and the plate.
    qx, qy = np.abs(x) - 0.868, np.abs(y - 0.052) - 0.094
    return -0.006 * (1 - smooth(-0.008, 0.008, np.maximum(qx, qy))), np.zeros_like(x)


for _name in ("shoulder_height", "bottom", "half_width", "crease_height", "side_profile", "end_shift", "lid_height", "rear_door_gap", "side_windows", "screen",
              "nose_openings", "tail_openings", "end_details"):
    setattr(S, _name, globals()[_name])
S.settle()
