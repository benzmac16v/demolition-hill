# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal hatchback's measurements and curves, put in sedan_shape's place.

A made-up small import of the mid 70s: two doors and a big quarter window, a
fold along the shoulder, single square lamps in a black face, thin blade
bumpers with rubber corners, and a tailgate that leans with the back window.
Importing this changes sedan_shape for the whole program (see muscle_shape.py).
The cab keeps the generated hatchback's size and lean.
"""
import numpy as np

import sedan_shape as S
from sedan_shape import curve, rounded, smooth

S.END = 1.930
S.ROUND = 0.040
S.SHOULDER = 0.034
S.LID = 0.625
S.HOOD_BACK = -0.808
S.TRUNK_FRONT = 9.0        # none
S.AXLES = (-1.2, 1.2)
S.AXLE_Y = -0.338935
S.ARCH = 0.380
S.DOOR_FRONT = -0.704
S.DOOR_MIDDLE = None
S.HANDLES = [(0.330, 0.214)]
S.STRIP = (-0.645, 1.660)
S.ARCH_POWER = (2.3, 2.3)
S.ARCH_TALL = (1.0, 1.0)
S.LIP = (0.013, 0.026)
S.HOOD_FOLDS = (-0.400, -0.365, -0.120, -0.095, 0.095, 0.120, 0.365, 0.400)
S.RIBS = (0.05, 1.15)
S.CAB = dict(length=2.487595, z=0.489981, height=0.58, front_rake=0.45229, rear_rake=0.467366, inset=0.13, bow=0.11, rear_bow=0.07, half=0.743434)
S.CAB_Y = 0.618884
S.CHARTS["side"]["low"] = (-2.75, -0.565)
S.CHARTS["cab"]["low"] = (-0.80, 0.315)
for _glass in ("front_glass", "rear_glass"):
    S.CHARTS[_glass].update(low=(-0.95, 0.29), size=(1.90, 0.62))
S.CHARTS["roof"]["low"] = (-0.48, -0.86)


def shoulder_height(z):
    return curve([[-1.930, 0.216], [-1.65, 0.248], [-1.15, 0.286], [-0.75, 0.318], [-0.3, 0.332], [0.6, 0.339], [1.2, 0.342], [1.65, 0.338], [1.930, 0.316]], z)


def bottom(z):
    return curve([[-1.930, -0.36], [-1.72, -0.43], [-1.45, -0.50], [-1.0, -0.525], [1.0, -0.525], [1.45, -0.50], [1.72, -0.43], [1.930, -0.35]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 0.806 - 0.016 * np.abs(z / S.END) ** 2 - 0.016 * np.abs(z / S.END) ** 6


def crease_height(z):
    return 0.150 + 0.014 * np.asarray(z, float) / 1.9


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.45 * smooth(1.45, 1.90, np.abs(z))
    x = -0.011 * ends * smooth(line - 0.007, line + 0.010, y)
    x = x - 0.026 * np.clip((y - line + 0.02) / 0.17, 0, 1.2) ** 1.5
    x = x - 0.008 * ends * np.exp(-((y - (line - 0.055)) / 0.038) ** 2)
    x = x - 0.058 * np.clip((-0.05 - y) / 0.47, 0, 1) ** 1.9
    # Two flutes pressed along the foot of the door.
    for at in (-0.345, -0.385):
        x = x - 0.005 * np.exp(-((y - at) / 0.010) ** 2) * smooth(0.77, 0.71, np.abs(z))
    low = np.clip((bottom(z) + 0.040 - y) / 0.040, 0, 1)
    x = x - 0.040 * (1 - np.sqrt(np.clip(1 - low * low, 0, 1)))
    return x + S.LIP[0] * np.exp(-(np.maximum(S.arch_reach(z, y), 0) / S.LIP[1]) ** 2)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.050, 0.040), np.where(front, 0.055, 0.020)
    return bow * (np.abs(x) / 0.78) ** 2.4 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def strip_width(z):
    z = np.asarray(z, float)
    f = np.clip((shoulder_height(z) - S.CAB_LOW) / S.CAB["height"], 0, 1)
    return np.where((z > S.STRIP[0]) & (z < S.STRIP[1]), S.cab_half(f) - 0.007, S.LID)


def lid_height(x, z):
    ax = np.abs(x)
    ahead = smooth(S.HOOD_BACK + 0.25, S.HOOD_BACK - 0.05, z)
    nose = 1 - 0.5 * smooth(-1.45, -1.90, z)
    y = shoulder_height(z) - 0.010 + 0.026 * (1 - (ax / S.LID) ** 2) * (1 - 0.35 * smooth(1.4, 1.92, np.abs(z)))
    # A raised middle with a dished strip down it.
    y = y + ahead * nose * 0.012 * (1 - smooth(0.363, 0.402, ax))
    return y - ahead * nose * 0.006 * (1 - smooth(0.093, 0.122, ax))


def rear_door_gap():
    return np.array([[0.508, 0.60], [0.504, 0.30], [0.498, 0.10], [0.490, -0.10], [0.484, -0.30], [0.482, -0.56]])


def side_windows():
    lo, hi = 0.110, 0.862
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    b0, b1 = S.cab_side_range(lo)[1], S.cab_side_range(hi)[1]
    door = [[a0 + 0.066, S.cab_y(lo)], [0.462, S.cab_y(lo)], [0.440, S.cab_y(hi)], [a1 + 0.056, S.cab_y(hi)]]
    quarter = [[0.548, S.cab_y(lo + 0.02)], [b0 - 0.330, S.cab_y(lo + 0.05)], [b1 - 0.200, S.cab_y(hi - 0.02)], [0.524, S.cab_y(hi)]]
    return rounded(door, [0.03, 0.02, 0.03, 0.045]), rounded(quarter, [0.02, 0.055, 0.060, 0.03])


def screen(end):
    lo, hi = (0.085, 0.870) if end < 0 else (0.130, 0.845)
    gap = 0.065 if end < 0 else 0.095
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.045, 0.045, 0.060, 0.060])


def mirrored(right):
    left = right.copy()
    left[:, 0] *= -1
    return [right, left[::-1]]


def box(x0, x1, y0, y1, r):
    return rounded([[x0, y0], [x1, y0], [x1, y1], [x0, y1]], r, 4)


NOSE = (0.715, -0.095, 0.118)
LAMP = (0.572, 0.012)
TAIL = (0.395, 0.735, -0.020, 0.160)     # a lamp at each end of the tail


def nose_openings():
    wide, low, high = NOSE
    return [box(-wide, wide, low, high, 0.018)]


def tail_openings():
    return mirrored(box(*TAIL, 0.018))


GATE = (0.690, 0.190)        # half the width of the tailgate, and its foot


def side_details(z, v):
    # The fuel filler's door.
    across, up = np.abs(z - 1.630) - 0.050, np.abs(v - 0.050) - 0.050
    d = np.hypot(np.maximum(across, 0), np.maximum(up, 0)) + np.minimum(np.maximum(across, up), 0) - 0.012
    slot = 1 - smooth(0.0010, 0.0024, np.abs(d))
    return -0.004 * slot, slot * 0.7


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    wide, low = GATE
    ax = np.abs(x)
    d = np.where(y > low, np.abs(ax - wide), np.hypot(np.maximum(ax - wide, 0), y - low))
    slot = 1 - smooth(0.0020, 0.0038, d)
    plate = np.maximum(ax - 0.190, np.abs(y - 0.060) - 0.092)
    return -0.005 * slot - 0.0012 * np.exp(-(d / 0.008) ** 2) - 0.010 * (1 - smooth(-0.012, 0.008, plate)), slot


for _name in ("shoulder_height", "bottom", "half_width", "crease_height", "side_profile", "end_shift", "strip_width", "lid_height", "rear_door_gap", "side_windows", "screen",
              "nose_openings", "tail_openings", "side_details", "end_details"):
    setattr(S, _name, globals()[_name])
S.settle()
