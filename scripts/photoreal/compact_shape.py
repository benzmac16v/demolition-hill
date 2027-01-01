# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal compact's measurements and curves, put in sedan_shape's place.

A made-up mid-90s economy two-door: everything rounded off like a bar of soap,
painted bumpers that are one with the body, lamps that run round the corners, a
mere slot for a grille, and a short high tail. Importing this changes
sedan_shape for the whole program (see muscle_shape.py). The cab keeps the
generated compact's size and lean, so interior, cage and driver fit.
"""
import numpy as np

import sedan_shape as S
import late_shape as L
from sedan_shape import curve, rounded, smooth

S.END = 2.170
S.ROUND = 0.085
S.SHOULDER = 0.075
S.LID = 0.640
S.HOOD_BACK = -1.045
S.TRUNK_FRONT = 1.600
S.AXLES = (-1.315, 1.315)
S.AXLE_Y = -0.334156
S.ARCH = 0.390
S.DOOR_FRONT = -0.890
S.DOOR_MIDDLE = None
S.HANDLES = [(0.300, 0.222)]
S.STRIP = (-0.78, 1.38)
S.ARCH_POWER = (2.0, 2.0)
S.ARCH_TALL = (1.0, 1.0)
S.LIP = (0.011, 0.034)
S.BRIGHT = False
S.CHROMED = False
S.RAIL = 0.25
S.HOOD_FOLDS = (-0.36, -0.30, 0.30, 0.36)
S.TRUNK_FOLDS = (-0.45, 0.45)
S.BELT_ENDS = 1.10
S.RIBS = (9.0, 9.5)
S.CAB = dict(length=2.619275, z=0.317748, height=0.56, front_rake=0.841603, rear_rake=0.738550, inset=0.20, bow=0.20, rear_bow=0.17, half=0.794545)
S.CAB_Y = 0.621378
S.PILLAR = 0.045
S.CHARTS["side"]["low"] = (-2.75, -0.545)
S.CHARTS["cab"]["low"] = (-1.00, 0.31)
for _glass in ("front_glass", "rear_glass"):
    S.CHARTS[_glass].update(low=(-0.95, 0.30), size=(1.90, 0.62))
S.CHARTS["roof"]["low"] = (-0.45, -0.86)


def shoulder_height(z):
    return curve([[-2.170, 0.168], [-1.95, 0.222], [-1.55, 0.268], [-1.08, 0.312], [-0.6, 0.338], [0.3, 0.356], [1.0, 0.366], [1.5, 0.374], [1.85, 0.366], [2.170, 0.336]], z)


def bottom(z):
    return curve([[-2.170, -0.32], [-1.95, -0.34], [-1.725, -0.365], [-1.45, -0.49], [-1.0, -0.515], [1.0, -0.515], [1.45, -0.49], [1.725, -0.370], [1.95, -0.34], [2.170, -0.32]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 0.866 - 0.022 * np.abs(z / S.END) ** 2 - 0.040 * np.abs(z / S.END) ** 5


def crease_height(z):
    return 0.200 + 0.020 * np.asarray(z, float) / 2.1


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.6 * smooth(1.5, 2.1, np.abs(z))
    # No folds to speak of: one swelling curve, and a soft line under the glass.
    x = -0.005 * ends * smooth(line - 0.016, line + 0.018, y)
    x = x - 0.026 * np.clip((y - line + 0.05) / 0.20, 0, 1.2) ** 1.8
    x = x - 0.007 * ends * np.exp(-((y - (line - 0.085)) / 0.055) ** 2)
    x = x + 0.006 * ends * np.exp(-((y + 0.285) / 0.060) ** 2) * smooth(1.0, 0.7, np.abs(z))
    x = x - 0.070 * np.clip((-0.05 - y) / 0.465, 0, 1) ** 2.1
    return x + L.rolled_sill(z, y, 0.055) + L.wheel_lips(z, y)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.150, 0.110), np.where(front, 0.060, 0.050)
    return bow * (np.abs(x) / 0.80) ** 2.3 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def lid_height(x, z):
    ax = np.abs(x)
    ahead = smooth(S.HOOD_BACK + 0.25, S.HOOD_BACK - 0.05, z)
    nose = smooth(-2.12, -1.70, z)
    y = shoulder_height(z) - 0.010 + 0.036 * (1 - (ax / S.LID) ** 2) * (1 - 0.35 * smooth(1.6, 2.1, np.abs(z)))
    return y + ahead * nose * 0.008 * (1 - smooth(0.290, 0.370, ax))


def deck_foot(end, x):
    if end < 0:
        return np.full(np.shape(x), 0.03)
    return (lid_height(np.asarray(x), np.full(np.shape(x), 1.54)) - S.CAB_LOW) / S.CAB["height"] - 0.030


def rear_door_gap():
    return np.array([[0.492, 0.60], [0.484, 0.30], [0.470, 0.10], [0.455, -0.10], [0.446, -0.30], [0.442, -0.56]])


def side_windows():
    lo, hi = 0.130, 0.862
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    door = [[a0 + 0.075, S.cab_y(lo)], [0.442, S.cab_y(lo)], [0.395, S.cab_y(hi)], [a1 + 0.055, S.cab_y(hi)]]
    quarter = [[0.535, S.cab_y(0.150)], [1.140, S.cab_y(0.175)], [1.010, S.cab_y(0.48)], [0.735, S.cab_y(0.835)], [0.492, S.cab_y(0.845)]]
    return rounded(door, [0.04, 0.03, 0.04, 0.06]), rounded(quarter, [0.03, 0.05, 0.12, 0.10, 0.03])


def screen(end):
    lo, hi = (0.085, 0.868) if end < 0 else (0.165, 0.872)
    gap = 0.075 if end < 0 else 0.100
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.07, 0.07, 0.08, 0.08])


def nose_openings():
    # Two flat nostrils either side of a badge, all the grille there is.
    slot = rounded([[0.045, 0.014], [0.365, 0.022], [0.365, 0.052], [0.045, 0.060]], [0.010, 0.014, 0.014, 0.010], 4)
    return L.mirrored(slot)


def tail_openings():
    return []


LAMP = dict(inner=(0.435, 0.412), back=(1.915, 1.890), low=(-0.030, 0.000), high=(0.068, 0.088))
TAIL = dict(inner=(0.455, 0.440), back=(1.900, 1.880), low=(0.045, 0.075), high=(0.190, 0.215))
_face, _flank = L.lamp_hole(-1, **LAMP)
_back, _quarter = L.lamp_hole(1, **TAIL)


def side_cuts():
    return [_flank, _quarter]


def face_cuts(end):
    return _face if end < 0 else _back


def side_details(z, v):
    # The fuel filler's door, round as a coin.
    line, slot = L.groove(np.abs(np.hypot(z - 1.300, v - 0.232) - 0.072), 0.0014)
    # A black strip's seat is only pressed; the strip itself is modelled.
    return line, slot


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    # The trunk lid comes down between the lamps to the bumper, with a hollow
    # for the plate.
    ax = np.abs(x)
    edge = 0.425 + 0.10 * (y - 0.10)
    d = np.where(y > -0.055, np.abs(ax - edge), 1.0)
    line, slot = L.groove(d)
    plate = L.box(x, y, (0.0, 0.085), (0.195, 0.090), 0.03)
    return line - 0.011 * (1 - smooth(-0.014, 0.008, plate)), slot


L.use(shoulder_height=shoulder_height, bottom=bottom, half_width=half_width, crease_height=crease_height, side_profile=side_profile, end_shift=end_shift,
      lid_height=lid_height, deck_foot=deck_foot, rear_door_gap=rear_door_gap, side_windows=side_windows, screen=screen, nose_openings=nose_openings,
      tail_openings=tail_openings, side_cuts=side_cuts, face_cuts=face_cuts, side_details=side_details, end_details=end_details)

FRONT = L.Cover(-1, 2.285, (0.165, 2.4), 0.012, 0.17, -1.732,
                [[-0.155, -0.400], [-0.055, -0.408], [-0.022, -0.345], [0.0, -0.235], [-0.002, -0.125], [-0.030, -0.065], [-0.155, -0.040]], ease=0.030, flank=0.24)
REAR = L.Cover(1, 2.285, (0.125, 2.4), 0.012, 0.17, 1.732,
               [[-0.155, -0.395], [-0.055, -0.403], [-0.022, -0.340], [0.0, -0.230], [-0.002, -0.115], [-0.030, -0.052], [-0.155, -0.028]], ease=0.030, flank=0.24)
L.cover_charts(FRONT, REAR)


def own_sheet(chart):
    for cover in (FRONT, REAR):
        if chart == cover.chart:
            return cover.sheet()
    return None


S.own_sheet = own_sheet
