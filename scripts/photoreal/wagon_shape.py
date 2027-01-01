# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal wagon's measurements and curves, put in sedan_shape's place.

A made-up late-70s American station wagon: an egg-crate grille between stacked
rectangular lamps, printed wood on the sides in a pale frame, nine feet of roof
with a rack on it, tall lamps in the corners and a tailgate. Importing this
changes sedan_shape for the whole program (see muscle_shape.py). The cab keeps
the generated wagon's size and lean.
"""
import numpy as np

import sedan_shape as S
from sedan_shape import curve, rounded, smooth

S.END = 2.675
S.ROUND = 0.048
S.SHOULDER = 0.044
S.LID = 0.80
S.HOOD_BACK = -1.080
S.TRUNK_FRONT = 9.0        # none
S.AXLES = (-1.54, 1.54)
S.AXLE_Y = -0.378
S.ARCH = 0.450
S.DOOR_FRONT = -0.976
S.DOOR_MIDDLE = 0.278
S.HANDLES = [(0.108, 0.212), (0.995, 0.212)]
S.STRIP = (-0.850, 2.500)
S.ARCH_POWER = (2.5, 2.7)
S.ARCH_TALL = (1.0, 0.80)
S.LIP = (0.013, 0.032)
S.HOOD_FOLDS = (-0.500, -0.465, -0.160, -0.130, 0.130, 0.160, 0.465, 0.500)
S.RIBS = (0.35, 2.30)
S.CAB = dict(length=3.621783, z=0.785570, height=0.57, front_rake=0.62, rear_rake=0.18, inset=0.14, bow=0.17, rear_bow=0.09, half=0.92)
S.CAB_Y = 0.607907
S.CAB_STEP = 0.065
# The long cab lies where the sedan's roof does, and the roof, drawn smaller,
# where the sedan's cab does.
S.CAB_SHARED = (955, 3195, 4096, 4000)
S.CHARTS["side"]["low"] = (-2.75, -0.57)
S.CHARTS["cab"] = dict(at=(960, 3200), low=(-1.10, 0.29), size=(3.80, 0.62), scale=1.0)
S.CHARTS["front_glass"]["low"] = S.CHARTS["rear_glass"]["low"] = (-0.95, 0.30)
S.CHARTS["roof"] = dict(at=(0, 2050), low=(-0.50, -0.88), size=(3.10, 1.76), scale=0.41)
S.CHARTS["blank"]["at"] = (3600, 3800)


def shoulder_height(z):
    return curve([[-2.675, 0.226], [-2.3, 0.248], [-1.7, 0.272], [-1.05, 0.304], [-0.5, 0.324], [0.6, 0.334], [1.6, 0.340], [2.3, 0.339], [2.675, 0.326]], z)


def bottom(z):
    return curve([[-2.675, -0.36], [-2.35, -0.43], [-2.0, -0.50], [-1.54, -0.52], [0.0, -0.52], [1.65, -0.52], [2.05, -0.49], [2.4, -0.43], [2.675, -0.37]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 0.991 - 0.018 * np.abs(z / S.END) ** 2 - np.where(z < 0, 0.018, 0.012) * np.abs(z / S.END) ** 7


def crease_height(z):
    return 0.158 + 0.010 * np.asarray(z, float) / 2.7


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.45 * smooth(2.0, 2.65, np.abs(z))
    x = -0.013 * ends * smooth(line - 0.008, line + 0.011, y)
    x = x - 0.030 * np.clip((y - line + 0.03) / 0.19, 0, 1.2) ** 1.6
    x = x - 0.010 * ends * np.exp(-((y - (line - 0.065)) / 0.045) ** 2)
    x = x - 0.072 * np.clip((-0.05 - y) / 0.47, 0, 1) ** 1.8
    x = x + 0.006 * ends * np.exp(-(np.maximum(y + 0.325, 0) / 0.040) ** 2) * smooth(-0.43, -0.325, y) * smooth(1.10, 0.85, np.abs(z))
    low = np.clip((bottom(z) + 0.045 - y) / 0.045, 0, 1)
    x = x - 0.045 * (1 - np.sqrt(np.clip(1 - low * low, 0, 1)))
    return x + S.LIP[0] * np.exp(-(np.maximum(S.arch_reach(z, y), 0) / S.LIP[1]) ** 2)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.070, 0.048), np.where(front, 0.030, 0.026)
    return bow * (np.abs(x) / 0.95) ** 2.4 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def lid_height(x, z):
    ax = np.abs(x)
    ahead = smooth(S.HOOD_BACK + 0.25, S.HOOD_BACK - 0.05, z)
    nose = 1 - 0.4 * smooth(-1.95, -2.62, z)
    y = shoulder_height(z) - 0.012 + 0.032 * (1 - (ax / S.LID) ** 2) * (1 - 0.35 * smooth(2.0, 2.67, np.abs(z)))
    # Dished between two long shallow ridges.
    y = y + ahead * nose * 0.014 * (1 - smooth(0.463, 0.502, ax))
    return y - ahead * nose * 0.009 * (1 - smooth(0.128, 0.162, ax))


def rear_door_gap():
    pts = [[1.178, 0.60], [1.178, 0.30], [1.179, 0.15], [1.184, 0.02]]
    arch = S.arch_line(True, 60)
    out = arch - [S.AXLES[1], S.AXLE_Y]
    out = arch + out / np.linalg.norm(out, axis=1, keepdims=True) * 0.045
    keep = out[(out[:, 0] < 1.190) & (out[:, 1] < -0.045)][::-1]
    return np.concatenate([np.array(pts), keep, [[keep[-1][0] - 0.004, -0.56]]])


def side_windows():
    lo, hi = 0.110, 0.860
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    b0, b1 = S.cab_side_range(lo)[1], S.cab_side_range(hi)[1]
    post, back = S.DOOR_MIDDLE, 1.178
    front = [[a0 + 0.075, S.cab_y(lo)], [post - 0.040, S.cab_y(lo)], [post - 0.036, S.cab_y(hi)], [a1 + 0.065, S.cab_y(hi)]]
    rear = [[post + 0.040, S.cab_y(lo)], [back - 0.040, S.cab_y(lo)], [back - 0.046, S.cab_y(hi)], [post + 0.036, S.cab_y(hi)]]
    load = [[back + 0.045, S.cab_y(lo)], [b0 - 0.085, S.cab_y(lo)], [b1 - 0.100, S.cab_y(hi)], [back + 0.039, S.cab_y(hi)]]
    return rounded(front, [0.03, 0.02, 0.03, 0.05]), rounded(rear, [0.02, 0.02, 0.03, 0.03]), rounded(load, [0.02, 0.05, 0.06, 0.03])


def screen(end):
    lo, hi = (0.085, 0.865) if end < 0 else (0.060, 0.820)
    gap = 0.075 if end < 0 else 0.115
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.045, 0.045, 0.065, 0.065])


def mirrored(right):
    left = right.copy()
    left[:, 0] *= -1
    return [right, left[::-1]]


def box(x0, x1, y0, y1, r):
    return rounded([[x0, y0], [x1, y0], [x1, y1], [x0, y1]], r, 4)


NOSE = (0.880, -0.118, 0.164)
CRATE = 0.640                # half the width of the grille
LAMPS = ((0.768, 0.090), (0.768, -0.044))
CORNER = (0.765, 0.872, -0.110, 0.226)


def nose_openings():
    wide, low, high = NOSE
    return [box(-wide, wide, low, high, 0.022)]


def tail_openings():
    return mirrored(box(*CORNER, 0.020))


GATE = (0.718, -0.185)       # half the width of the tailgate, and its foot


def groove(d):
    slot = 1 - smooth(0.0020, 0.0038, d)
    return -0.005 * slot - 0.0012 * np.exp(-(d / 0.008) ** 2), slot


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    wide, low = GATE
    ax = np.abs(x)
    d = np.where(y > low, np.abs(ax - wide), np.hypot(np.maximum(ax - wide, 0), y - low))
    d = np.minimum(d, np.where(ax < wide, np.abs(y - low), 1.0))
    return groove(np.where(y < S.cab_y(0.90), d, 1.0))


for _name in ("shoulder_height", "bottom", "half_width", "crease_height", "side_profile", "end_shift", "lid_height", "rear_door_gap", "side_windows", "screen",
              "nose_openings", "tail_openings", "end_details"):
    setattr(S, _name, globals()[_name])
S.settle()
