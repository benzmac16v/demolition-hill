# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal muscle car's measurements and curves, put in sedan_shape's place.

A made-up early-70s American two-door: long hood, short tail that kicks up,
waist pulled in between swollen wheel openings, and a roof that runs down to the
tail in one slope. Importing this changes sedan_shape for the whole program, so
everything in car_mesh.py and car_maps.py then draws this car. The cab keeps the
generated muscle car's size and lean, so interior, cage and driver fit.
"""
import numpy as np

import sedan_shape as S
from sedan_shape import curve, rounded, smooth

S.END = 2.52
S.ROUND = 0.070
S.SHOULDER = 0.058
S.LID = 0.76
S.HOOD_BACK = -0.53
S.TRUNK_FRONT = 1.86
S.AXLES = (-1.475, 1.475)
S.AXLE_Y = -0.339
S.ARCH = 0.435
S.DOOR_FRONT = -0.428
S.DOOR_MIDDLE = None
S.HANDLES = [(0.755, 0.200)]
S.STRIP = (-0.27, 1.512)
S.ARCH_POWER = (2.0, 2.0)
S.ARCH_TALL = (1.0, 1.0)
S.LIP = (0.024, 0.052)
S.BRIGHT = False
S.HOOD_FOLDS = (-0.335, -0.300, -0.012, 0.012, 0.300, 0.335)
S.TRUNK_FOLDS = (-0.40, 0.40)
S.BELT_ENDS = 0.93
S.RIBS = (0.27, 0.86)
S.CAB = dict(length=2.24632, z=0.65, height=0.5, front_rake=0.68824, rear_rake=0.90809, inset=0.19, bow=0.20, rear_bow=0.12, half=0.89212)
S.CAB_Y = 0.555542
S.CHARTS["side"]["low"] = (-2.75, -0.530)   # its wings reach further in
S.CHARTS["cab"]["low"] = (-0.50, 0.26)
S.CHARTS["front_glass"]["low"] = S.CHARTS["rear_glass"]["low"] = (-0.95, 0.26)
S.CHARTS["roof"]["low"] = (-0.38, -0.86)


def shoulder_height(z):
    # Dips under the window, swells over the rear wheel, flicks up at the end.
    return curve([[-2.52, 0.222], [-2.1, 0.252], [-1.5, 0.284], [-0.9, 0.304], [-0.4, 0.316], [0.2, 0.315], [0.6, 0.323], [1.1, 0.352], [1.6, 0.366], [2.0, 0.353], [2.28, 0.356], [2.52, 0.384]], z)


def bottom(z):
    return curve([[-2.52, -0.33], [-2.25, -0.40], [-1.9, -0.48], [-1.475, -0.51], [0.0, -0.51], [1.6, -0.51], [2.0, -0.47], [2.3, -0.41], [2.52, -0.34]], z)


def half_width(z):
    z = np.asarray(z, float)
    hips = 0.016 * np.exp(-((z - 1.50) / 0.55) ** 2) + 0.008 * np.exp(-((z + 1.45) / 0.55) ** 2)
    waist = 0.015 * np.exp(-((z - 0.25) / 0.50) ** 2)
    return 0.952 + hips - waist - 0.034 * np.abs(z / S.END) ** 5


def crease_height(z):
    # One line from the lamps to the tail, following the top of the wings.
    return shoulder_height(z) - 0.128


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.45 * smooth(1.8, 2.5, np.abs(z))
    door = np.exp(-((np.asarray(z, float) - 0.25) / 0.75) ** 2)
    x = -0.011 * ends * smooth(line - 0.008, line + 0.011, y)
    x = x - 0.042 * np.clip((y - line + 0.02) / 0.17, 0, 1.2) ** 1.6
    # Scooped out under the line, deepest in the door.
    x = x - (0.010 + 0.016 * door) * ends * np.exp(-((y - (line - 0.095)) / 0.062) ** 2)
    x = x - 0.080 * np.clip((-0.06 - y) / 0.45, 0, 1) ** 1.9
    x = x + 0.008 * np.exp(-(np.maximum(y + 0.330, 0) / 0.045) ** 2) * smooth(-0.43, -0.330, y) * smooth(1.05, 0.8, np.abs(z))
    low = np.clip((bottom(z) + 0.050 - y) / 0.050, 0, 1)
    x = x - 0.050 * (1 - np.sqrt(np.clip(1 - low * low, 0, 1)))
    reach = S.arch_reach(z, y)
    return x + S.LIP[0] * np.exp(-(np.maximum(reach, 0) / S.LIP[1]) ** 2)


def end_shift(x, y, end):
    """The nose leans out over the bumper; the tail is cut off nearly straight."""
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.085, 0.050), np.where(front, 0.115, 0.080)
    return bow * (np.abs(x) / 0.90) ** 2.4 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def strip_width(z):
    z = np.asarray(z, float)
    f = np.clip((shoulder_height(z) - S.CAB_LOW) / S.CAB["height"], 0, 1)
    return np.where((z > S.STRIP[0]) & (z < S.STRIP[1]), S.cab_half(f) - 0.007, S.LID)


def lid_height(x, z):
    ax = np.abs(x)
    ahead = smooth(S.HOOD_BACK + 0.25, S.HOOD_BACK - 0.05, z)
    nose = smooth(-2.50, -1.70, z)
    y = shoulder_height(z) - 0.012 + 0.030 * (1 - (ax / S.LID) ** 2) * (1 - 0.3 * smooth(1.9, 2.5, np.abs(z)))
    # The bulge that clears the big engine, wider and higher towards the glass.
    half = 0.300 + 0.018
    y = y + ahead * (0.35 + 0.65 * nose) * 0.026 * (1 - smooth(half - 0.020, half + 0.020, ax))
    y = y - ahead * 0.006 * np.exp(-((ax - 0.52) / 0.13) ** 2)
    behind = smooth(S.TRUNK_FRONT, S.TRUNK_FRONT + 0.2, z)
    return y - behind * (1 - smooth(2.25, 2.45, z)) * 0.008 * (1 - smooth(0.38, 0.43, ax))


def deck_foot(end, x):
    # The tail stands well above the foot of the cab.
    if end < 0:
        return np.full(np.shape(x), 0.03)
    return (lid_height(np.asarray(x), np.full(np.shape(x), 1.64)) - S.CAB_LOW) / S.CAB["height"] - 0.030


def rear_door_gap():
    return np.array([[0.918, 0.60], [0.914, 0.30], [0.906, 0.10], [0.899, -0.10], [0.894, -0.30], [0.892, -0.56]])


def side_windows():
    lo, hi = 0.135, 0.865
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    pane = [[a0 + 0.070, S.cab_y(lo)], [0.850, S.cab_y(lo)], [0.905, S.cab_y(0.42)], [0.700, S.cab_y(hi)], [a1 + 0.060, S.cab_y(hi)]]
    return (rounded(pane, [0.03, 0.03, 0.06, 0.06, 0.05]),)


def screen(end):
    lo, hi = (0.085, 0.865) if end < 0 else (0.275, 0.875)
    gap = 0.075 if end < 0 else 0.170
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.055, 0.055, 0.065, 0.065])


def mirrored(right):
    left = right.copy()
    left[:, 0] *= -1
    return [right, left[::-1]]


LAMP = (0.690, 0.036)      # middle of the headlamp
LAMP_RADIUS = 0.088


def nose_openings():
    return mirrored(rounded([[0.040, -0.062], [0.798, -0.074], [0.798, 0.146], [0.040, 0.134]], [0.024, 0.095, 0.095, 0.024], 6))


def tail_openings():
    return mirrored(rounded([[0.195, 0.075], [0.795, 0.066], [0.795, 0.212], [0.195, 0.212]], [0.018, 0.045, 0.045, 0.018], 5))


GILLS = [-0.930 + 0.062 * i for i in range(4)]


def gill_line(at, v):
    """Where a slot in the front wing is at height v: they lean back."""
    return at + 0.16 * (v + 0.03)


def side_details(z, v):
    height, dark = np.zeros_like(z), np.zeros_like(z)
    for at in GILLS:
        off = z - gill_line(at, v)
        inside = (1 - smooth(0.048, 0.058, np.abs(v - 0.020)))
        # Pushed in at the back of each blade, standing proud at its front.
        slot = (1 - smooth(0.0065, 0.0095, np.abs(off))) * inside
        height += 0.0035 * np.exp(-((off + 0.017) / 0.008) ** 2) * inside - 0.006 * slot
        dark = np.maximum(dark, slot)
    return height, dark


for _name in ("shoulder_height", "bottom", "half_width", "crease_height", "side_profile", "end_shift", "strip_width", "lid_height", "deck_foot",
              "rear_door_gap", "side_windows", "screen", "nose_openings", "tail_openings", "side_details"):
    setattr(S, _name, globals()[_name])
S.settle()
