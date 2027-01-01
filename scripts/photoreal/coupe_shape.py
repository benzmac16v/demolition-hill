# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal coupe's measurements and curves, put in sedan_shape's place.

A made-up mid-70s American personal luxury car: a hood as long as its bills, a
radiator shell for a grille, one round lamp in the end of each wing, a fold that
sweeps down from it and another that rises over the hips, an opera window, and
tail lamps like blades. Importing this changes sedan_shape for the whole program
(see muscle_shape.py). The cab keeps the generated coupe's size and lean.
"""
import numpy as np

import sedan_shape as S
from sedan_shape import curve, rounded, smooth

S.END = 2.570
S.ROUND = 0.064
S.SHOULDER = 0.056
S.LID = 0.74
S.HOOD_BACK = -0.650
S.TRUNK_FRONT = 1.780
S.AXLES = (-1.46, 1.46)
S.AXLE_Y = -0.350
S.ARCH = 0.445
S.DOOR_FRONT = -0.548
S.DOOR_MIDDLE = None
S.HANDLES = [(0.660, 0.196)]
S.STRIP = (-0.395, 1.440)
S.ARCH_POWER = (2.0, 2.4)
S.ARCH_TALL = (1.0, 0.76)
S.LIP = (0.018, 0.040)
S.HOOD_FOLDS = (-0.245, -0.215, -0.014, 0.014, 0.215, 0.245)
S.TRUNK_FOLDS = (-0.235, -0.205, 0.205, 0.235)
S.BELT_ENDS = 0.860
S.RIBS = (9.0, 9.5)        # none
S.CAB = dict(length=2.283088, z=0.545956, height=0.51, front_rake=0.714706, rear_rake=0.595588, inset=0.18, bow=0.20, rear_bow=0.15, half=0.910707)
S.CAB_Y = 0.555
S.CHARTS["cab"]["low"] = (-0.64, 0.26)
S.CHARTS["front_glass"]["low"] = S.CHARTS["rear_glass"]["low"] = (-0.95, 0.26)
S.CHARTS["roof"]["low"] = (-0.42, -0.86)


def shoulder_height(z):
    # Falls gently to the door's back edge and swells over the rear wheel.
    return curve([[-2.57, 0.246], [-2.2, 0.266], [-1.6, 0.286], [-1.0, 0.300], [-0.4, 0.314], [0.3, 0.316], [0.75, 0.322], [1.15, 0.350], [1.5, 0.362], [1.9, 0.345], [2.3, 0.312], [2.57, 0.282]], z)


def bottom(z):
    return curve([[-2.57, -0.34], [-2.25, -0.41], [-1.9, -0.49], [-1.46, -0.52], [0.0, -0.52], [1.6, -0.52], [2.0, -0.48], [2.3, -0.42], [2.57, -0.35]], z)


def half_width(z):
    z = np.asarray(z, float)
    hips = 0.012 * np.exp(-((z - 1.50) / 0.50) ** 2)
    waist = 0.012 * np.exp(-((z - 0.35) / 0.55) ** 2)
    return 0.975 + hips - waist - 0.014 * np.abs(z / S.END) ** 2 - 0.026 * np.abs(z / S.END) ** 7


def crease_height(z):
    return shoulder_height(z) - 0.118


def sweep_height(z):
    """The fold that starts at the headlamp and sinks along the wing and door."""
    return curve([[-2.57, 0.065], [-1.9, 0.100], [-1.4, 0.108], [-0.9, 0.070], [-0.3, -0.015], [0.3, -0.115], [0.8, -0.205]], z)


def hip_height(z):
    """And the one that starts in the door and rises over the rear wheel."""
    return curve([[0.2, -0.220], [0.7, -0.050], [1.05, 0.060], [1.5, 0.102], [2.0, 0.088], [2.57, 0.050]], z)


def side_profile(z, y):
    z, y = np.asarray(z, float), np.asarray(y, float)
    line = crease_height(z)
    ends = 1.0 - 0.45 * smooth(1.9, 2.55, np.abs(z))
    x = -0.009 * ends * smooth(line - 0.008, line + 0.011, y)
    x = x - 0.040 * np.clip((y - line + 0.03) / 0.17, 0, 1.2) ** 1.6
    # Each fold stands out over a hollow that fades away below it.
    for height, along in ((sweep_height(z), 1 - smooth(-0.1, 0.75, z)), (hip_height(z), smooth(0.35, 1.05, z))):
        under = height - y
        x = x - 0.020 * ends * along * smooth(-0.004, 0.030, under) * np.exp(-np.maximum(under - 0.030, 0) / 0.085)
        x = x + 0.005 * ends * along * np.exp(-(np.maximum(-under, 0) / 0.030) ** 2) * (1 - smooth(-0.004, 0.030, under))
    x = x - 0.078 * np.clip((-0.06 - y) / 0.46, 0, 1) ** 1.9
    low = np.clip((bottom(z) + 0.050 - y) / 0.050, 0, 1)
    x = x - 0.050 * (1 - np.sqrt(np.clip(1 - low * low, 0, 1)))
    return x + S.LIP[0] * np.exp(-(np.maximum(S.arch_reach(z, y), 0) / S.LIP[1]) ** 2)


def end_shift(x, y, end):
    """The nose is a prow; the tail leans forward over its bumper."""
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.120, 0.075), np.where(front, 0.030, 0.050)
    return bow * (np.abs(x) / 0.90) ** 1.9 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def strip_width(z):
    z = np.asarray(z, float)
    f = np.clip((shoulder_height(z) - S.CAB_LOW) / S.CAB["height"], 0, 1)
    return np.where((z > S.STRIP[0]) & (z < S.STRIP[1]), S.cab_half(f) - 0.007, S.LID)


def lid_height(x, z):
    ax = np.abs(x)
    ahead = smooth(S.HOOD_BACK + 0.25, S.HOOD_BACK - 0.05, z)
    nose = 1 - 0.15 * smooth(-1.9, -2.5, z)
    y = shoulder_height(z) - 0.012 + 0.030 * (1 - (ax / S.LID) ** 2) * (1 - 0.3 * smooth(1.9, 2.57, np.abs(z)))
    # A raised centre as wide as the radiator shell, with its own spine.
    y = y + ahead * nose * 0.022 * (1 - smooth(0.208, 0.250, ax)) + ahead * nose * 0.006 * np.exp(-(ax / 0.020) ** 2)
    y = y - ahead * nose * 0.007 * np.exp(-((ax - 0.42) / 0.13) ** 2)
    # The same again down the trunk lid.
    behind = smooth(S.TRUNK_FRONT, S.TRUNK_FRONT + 0.15, z)
    return y + behind * 0.016 * (1 - smooth(0.200, 0.240, ax))


def deck_foot(end, x):
    if end < 0:
        return np.full(np.shape(x), 0.03)
    return (lid_height(np.asarray(x), np.full(np.shape(x), 1.58)) - S.CAB_LOW) / S.CAB["height"] - 0.030


def rear_door_gap():
    return np.array([[0.838, 0.60], [0.836, 0.30], [0.830, 0.10], [0.822, -0.10], [0.816, -0.30], [0.814, -0.56]])


def side_windows():
    lo, hi = 0.130, 0.860
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    door = [[a0 + 0.072, S.cab_y(lo)], [0.775, S.cab_y(lo)], [0.700, S.cab_y(hi)], [a1 + 0.060, S.cab_y(hi)]]
    opera = [[0.925, S.cab_y(0.235)], [1.120, S.cab_y(0.235)], [1.010, S.cab_y(0.735)], [0.872, S.cab_y(0.735)]]
    return rounded(door, [0.03, 0.02, 0.03, 0.05]), rounded(opera, [0.030, 0.045, 0.045, 0.030])


def screen(end):
    lo, hi = (0.085, 0.865) if end < 0 else (0.220, 0.840)
    gap = 0.075 if end < 0 else 0.190
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.055, 0.055, 0.065, 0.065])


def mirrored(right):
    left = right.copy()
    left[:, 0] *= -1
    return [right, left[::-1]]


def box(x0, x1, y0, y1, r):
    return rounded([[x0, y0], [x1, y0], [x1, y1], [x0, y1]], r, 4)


LAMP = (0.710, 0.048)
LAMP_RADIUS = 0.089
GRILLE = (0.205, -0.112, 0.210)
TURN_LAMP = (0.440, 0.540, -0.040, 0.134)


def nose_openings():
    a = np.linspace(0, 2 * np.pi, 28, endpoint=False)
    ring = np.stack([LAMP[0] + np.cos(a) * 0.116, LAMP[1] + np.sin(a) * 0.116], 1)
    wide, low, high = GRILLE
    return mirrored(ring) + mirrored(box(*TURN_LAMP, 0.020)) + [box(-wide, wide, low, high, 0.016)]


BLADE = (0.742, 0.842, -0.075, 0.214)


def tail_openings():
    return mirrored(box(*BLADE, 0.018))


LOUVRES = (-0.905, -0.835, -0.765)


def louvre(z, v):
    """How far into the nearest slot in the front wing this is, negative inside."""
    best = np.full(np.shape(z), 1.0)
    for at in LOUVRES:
        best = np.minimum(best, np.maximum(np.abs(z - at) - 0.011, np.abs(v + 0.075) - 0.060))
    return best


def side_folds():
    found = []
    for height, a, b in ((sweep_height, -2.595, 0.62), (hip_height, 0.48, 2.595)):
        zs = np.linspace(a, b, 60)
        found += [np.stack([zs, height(zs) - under], 1) for under in (-0.016, 0.004, 0.018, 0.034, 0.065, 0.110)]
    return found


def side_details(z, v):
    slot = 1 - smooth(-0.002, 0.002, louvre(z, v))
    return -0.006 * slot, slot


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    # A panel let in between the lamps.
    d = np.maximum(np.abs(x) - 0.690, np.abs(y - 0.070) - 0.112)
    return -0.007 * (1 - smooth(-0.010, 0.010, d)), np.zeros_like(x)


for _name in ("shoulder_height", "bottom", "half_width", "crease_height", "side_profile", "end_shift", "strip_width", "lid_height", "deck_foot", "rear_door_gap",
              "side_windows", "screen", "nose_openings", "tail_openings", "side_folds", "side_details", "end_details"):
    setattr(S, _name, globals()[_name])
S.settle()
