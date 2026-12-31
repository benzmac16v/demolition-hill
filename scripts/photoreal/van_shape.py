# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal van's measurements and curves, put in sedan_shape's place.

A made-up early-70s panel van: a stub of a hood, the driver between the front
wheels, flat sides with pressed panels, and two doors at the back. Importing
this changes sedan_shape for the whole program (see muscle_shape.py). The box
keeps the generated van's size and lean, so interior, cage and driver fit.
"""
import numpy as np

import sedan_shape as S
from sedan_shape import curve, rounded, smooth

S.END = 2.555
S.ROUND = 0.075
S.SHOULDER = 0.040
S.LID = 0.84
S.HOOD_BACK = -1.86
S.TRUNK_FRONT = 9.0        # none
S.AXLES = (-1.6, 1.6)
S.AXLE_Y = -0.356
S.ARCH = 0.45
S.DOOR_FRONT = -1.12
S.DOOR_MIDDLE = None
S.HANDLES = [(-0.335, 0.225)]
S.STRIP = (-1.64, 9.0)
S.ARCH_POWER = (2.3, 2.3)
S.ARCH_TALL = (1.0, 1.0)
S.LIP = (0.016, 0.034)
S.BRIGHT = False
S.HOOD_FOLDS = (-0.50, -0.46, 0.46, 0.50)
S.RIBS = (-1.05, 2.40)
S.CAB = dict(length=4.35, z=0.375, height=0.95, front_rake=0.60, rear_rake=0.05, inset=0.09, bow=0.16, rear_bow=0.03, half=0.96465)
S.CAB_Y = 0.81866
S.CAB_FOOT = -0.10
S.CAB_STEP = 0.080
# The box needs more of the sheet, the short roofless parts less.
S.CAB_SHARED = (955, 3195, 4096, 4000)
S.CHARTS["cab"] = dict(at=(960, 3200), low=(-1.95, 0.22), size=(4.60, 1.10), scale=0.90)
S.CHARTS["front_glass"] = dict(at=(1480, 2600), low=(-1.0, 0.22), size=(2.0, 1.07), scale=0.74)
S.CHARTS["rear_glass"] = dict(at=(2720, 2600), low=(-1.0, 0.22), size=(2.0, 1.07), scale=0.74)
S.CHARTS["roof"] = dict(at=(0, 2050), low=(-1.60, -0.90), size=(4.30, 1.80), scale=0.40)
S.CHARTS["blank"]["at"] = (1500, 2100)


def shoulder_height(z):
    return curve([[-2.555, 0.236], [-2.35, 0.284], [-2.0, 0.326], [-1.7, 0.356], [-1.2, 0.362], [2.555, 0.362]], z)


def bottom(z):
    return curve([[-2.555, -0.36], [-2.2, -0.43], [-1.9, -0.49], [-1.6, -0.52], [1.6, -0.52], [2.1, -0.50], [2.555, -0.40]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 1.000 - np.where(z < 0, 0.060, 0.014) * np.abs(z / S.END) ** 6 - 0.006 * np.abs(z / S.END) ** 2


def crease_height(z):
    return 0.130 + 0.0 * np.asarray(z, float)


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.6 * smooth(2.0, 2.5, np.abs(z))
    x = -0.012 * ends * smooth(line - 0.009, line + 0.012, y)
    x = x - 0.020 * np.clip((y - line + 0.02) / 0.22, 0, 1.2) ** 1.6
    x = x - 0.006 * ends * np.exp(-((y - (line - 0.070)) / 0.045) ** 2)
    x = x - 0.060 * np.clip((-0.05 - y) / 0.47, 0, 1) ** 2.0
    # A step low down, where a rubbing strip once ran.
    x = x + 0.007 * ends * np.exp(-(np.maximum(y + 0.300, 0) / 0.030) ** 2) * smooth(-0.40, -0.300, y) * smooth(1.18, 0.95, np.abs(z))
    low = np.clip((bottom(z) + 0.045 - y) / 0.045, 0, 1)
    x = x - 0.045 * (1 - np.sqrt(np.clip(1 - low * low, 0, 1)))
    reach = S.arch_reach(z, y)
    return x + S.LIP[0] * np.exp(-(np.maximum(reach, 0) / S.LIP[1]) ** 2)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.080, 0.026), np.where(front, 0.050, 0.014)
    return bow * (np.abs(x) / 0.93) ** 2.4 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def strip_width(z):
    z = np.asarray(z, float)
    f = np.clip((shoulder_height(z) - S.CAB_LOW) / S.CAB["height"], 0, 1)
    return np.where((z > S.STRIP[0]) & (z < S.STRIP[1]), S.cab_half(f) - 0.007, S.LID)


def lid_height(x, z):
    ax = np.abs(x)
    crown = 0.034 * (1 - (ax / S.LID) ** 2) * (1 - 0.35 * smooth(-2.2, -2.555, z))
    raised = 0.012 * smooth(-2.50, -2.30, z) * (1 - smooth(0.455, 0.505, ax))
    return shoulder_height(z) - 0.012 + np.where(np.asarray(z) < 0, crown + raised, 0.0)


def deck_foot(end, x):
    return np.full(np.shape(x), 0.015)


def rear_door_gap():
    return np.array([[-0.190, 0.60], [-0.190, 0.30], [-0.189, 0.00], [-0.188, -0.30], [-0.188, -0.56]])


def side_windows():
    lo, hi = 0.105, 0.830
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    pane = [[a0 + 0.085, S.cab_y(lo)], [-0.270, S.cab_y(lo)], [-0.270, S.cab_y(hi)], [a1 + 0.080, S.cab_y(hi)]]
    return (rounded(pane, [0.04, 0.05, 0.06, 0.06]),)


def screen(end):
    lo, hi = (0.085, 0.840) if end < 0 else (0.140, 0.800)
    gap = 0.090 if end < 0 else 0.130
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.075, 0.075, 0.085, 0.085])


def mirrored(right):
    left = right.copy()
    left[:, 0] *= -1
    return [right, left[::-1]]


LAMP = (0.690, 0.042)
LAMP_RADIUS = 0.089
SLOTS = (-0.030, 0.014, 0.058, 0.102)      # heights of the cooling slots


def nose_openings():
    a = np.linspace(0, 2 * np.pi, 28, endpoint=False)
    ring = np.stack([LAMP[0] + np.cos(a) * 0.112, LAMP[1] + np.sin(a) * 0.112], 1)
    slots = [rounded([[-0.47, y - 0.011], [0.47, y - 0.011], [0.47, y + 0.011], [-0.47, y + 0.011]], 0.010, 3) for y in SLOTS]
    return mirrored(ring) + slots


def tail_openings():
    return mirrored(rounded([[0.745, -0.030], [0.862, -0.030], [0.862, 0.215], [0.745, 0.215]], 0.022, 4))


def _groove(d):
    """A shut line that's only drawn: height of the metal, and how dark."""
    slot = 1 - smooth(0.0020, 0.0038, d)
    return -0.005 * slot - 0.0012 * np.exp(-(d / 0.008) ** 2), slot


def side_details(z, v):
    # The rail the side door once ran on.
    rail = np.maximum(np.abs(v - 0.243) - 0.010, np.abs(z - 1.62) - 0.78)
    slot = 1 - smooth(-0.002, 0.002, rail)
    return -0.005 * slot, 0.8 * slot


def _box(a, b, centre, half, r):
    qx, qy = np.abs(a - centre[0]) - half[0] + r, np.abs(b - centre[1]) - half[1] + r
    return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r


def cab_details(z, y):
    # Two long panels pressed in, so the sides don't boom.
    height = np.zeros_like(z)
    for at, half in ((0.470, 0.540), (1.700, 0.600)):
        d = _box(z, y, (at, 0.790), (half, 0.310), 0.060)
        height -= 0.012 * (1 - smooth(-0.016, 0.016, d))
        for row in (0.680, 0.900):
            height += 0.0045 * np.exp(-((y - row) / 0.012) ** 2) * (1 - smooth(half - 0.16, half - 0.08, np.abs(z - at)))
    line, dark = _groove(np.where(y < S.cab_y(0.93), np.abs(z + 0.190), 1.0))
    return height + line, dark


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    # The two back doors, all the way up.
    top = S.cab_y(0.90)
    ax = np.abs(x)
    inside = (y > -0.235) & (y < top)
    d = np.minimum(np.where(inside, np.minimum(ax, np.abs(ax - 0.705)), 1.0), np.where(ax < 0.705, np.minimum(np.abs(y + 0.235), np.abs(y - top)), 1.0))
    height, dark = _groove(d)
    panel = _box(ax, y, (0.355, -0.020), (0.270, 0.150), 0.04)
    return height - 0.008 * (1 - smooth(-0.012, 0.012, panel)), dark


for _name in ("shoulder_height", "bottom", "half_width", "crease_height", "side_profile", "end_shift", "strip_width", "lid_height", "deck_foot",
              "rear_door_gap", "side_windows", "screen", "nose_openings", "tail_openings", "side_details", "cab_details", "end_details"):
    setattr(S, _name, globals()[_name])
S.settle()
