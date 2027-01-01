# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal 2000s sedan's measurements and curves, put in sedan_shape's place.

A made-up family sedan of the early 2000s: a high tail, a shoulder line that
climbs from wing to lamp, big swept lamps with their bulbs behind clear
plastic, a winged grille, fog lamps and five-spoke alloys. Importing this
changes sedan_shape for the whole program. The cab keeps the generated
midsize's size and lean.
"""
import numpy as np

import late_shape as L
import sedan_shape as S
from sedan_shape import curve, rounded, smooth

S.END = 2.335
S.ROUND = 0.090
S.SHOULDER = 0.072
S.LID = 0.690
S.HOOD_BACK = -1.165
S.TRUNK_FRONT = 1.872
S.AXLES = (-1.36, 1.36)
S.AXLE_Y = -0.338935
S.ARCH = 0.415
S.DOOR_FRONT = -1.060
S.DOOR_MIDDLE = 0.196
S.HANDLES = [(0.060, 0.262), (0.970, 0.282)]
S.STRIP = (-0.880, 1.540)
S.ARCH_POWER = (2.0, 2.0)
S.ARCH_TALL = (1.0, 1.0)
S.LIP = (0.013, 0.030)
S.BRIGHT = False
S.CHROMED = False
S.RAIL = 0.25
S.HOOD_FOLDS = (-0.47, -0.43, 0.43, 0.47)
S.TRUNK_FOLDS = (-0.50, 0.50)
S.BELT_ENDS = 1.10
S.RIBS = (9.0, 9.5)
S.CAB = dict(length=2.900377, z=0.340679, height=0.50, front_rake=0.920755, rear_rake=0.90234, inset=0.20, bow=0.22, rear_bow=0.18, half=0.854949)
S.CAB_Y = 0.635586
S.PILLAR = 0.045
S.CHARTS["side"]["low"] = (-2.75, -0.545)
S.CHARTS["cab"]["low"] = (-0.97, 0.355)
for _glass in ("front_glass", "rear_glass"):
    S.CHARTS[_glass].update(low=(-0.95, 0.345), size=(1.90, 0.62))
S.CHARTS["roof"]["low"] = (-0.50, -0.86)


def shoulder_height(z):
    return curve([[-2.335, 0.216], [-2.10, 0.270], [-1.65, 0.325], [-1.15, 0.370], [-0.6, 0.392], [0.4, 0.406], [1.30, 0.421], [1.80, 0.433], [2.15, 0.428], [2.335, 0.400]], z)


def bottom(z):
    return curve([[-2.335, -0.32], [-2.10, -0.34], [-1.79, -0.368], [-1.50, -0.49], [-1.0, -0.520], [1.0, -0.520], [1.50, -0.49], [1.79, -0.370], [2.10, -0.34], [2.335, -0.32]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 0.926 - 0.020 * np.abs(z / S.END) ** 2 - 0.040 * np.abs(z / S.END) ** 6


def crease_height(z):
    # It climbs towards the tail.
    return 0.196 + 0.056 * (np.asarray(z, float) + 1.0) / 3.3


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.5 * smooth(1.8, 2.3, np.abs(z))
    x = -0.010 * ends * smooth(line - 0.009, line + 0.012, y)
    x = x - 0.030 * np.clip((y - line + 0.03) / 0.19, 0, 1.2) ** 1.5
    x = x - 0.013 * ends * np.exp(-((y - (line - 0.070)) / 0.050) ** 2)
    x = x + 0.008 * ends * np.exp(-(np.maximum(y + 0.330, 0) / 0.055) ** 2) * smooth(-0.44, -0.330, y) * smooth(1.0, 0.75, np.abs(z))
    x = x - 0.070 * np.clip((-0.05 - y) / 0.47, 0, 1) ** 2.0
    return x + L.rolled_sill(z, y, 0.050) + L.wheel_lips(z, y)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.165, 0.120), np.where(front, 0.035, 0.030)
    return bow * (np.abs(x) / 0.86) ** 2.3 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def lid_height(x, z):
    ax = np.abs(x)
    ahead = smooth(S.HOOD_BACK + 0.25, S.HOOD_BACK - 0.05, z)
    nose = smooth(-2.32, -1.80, z)
    y = shoulder_height(z) - 0.010 + 0.036 * (1 - (ax / S.LID) ** 2) * (1 - 0.35 * smooth(1.7, 2.3, np.abs(z)))
    # Raised between two ridges that run back from the lamps.
    y = y + ahead * (0.3 + 0.7 * nose) * 0.013 * (1 - smooth(0.428, 0.472, ax))
    # The trunk lid turns up at its edge.
    behind = smooth(2.10, 2.27, z) * (1 - smooth(2.29, 2.33, z))
    return y + behind * 0.008 * (1 - smooth(0.55, 0.66, ax))


def deck_foot(end, x):
    if end < 0:
        return np.full(np.shape(x), 0.03)
    return (lid_height(np.asarray(x), np.full(np.shape(x), 1.81)) - S.CAB_LOW) / S.CAB["height"] - 0.030


def rear_door_gap():
    return L.door_over_arch(1.120)


def side_windows():
    lo, hi = 0.140, 0.862
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    b1 = S.cab_side_range(hi)[1]
    post = S.DOOR_MIDDLE
    front = [[a0 + 0.080, S.cab_y(lo)], [post - 0.036, S.cab_y(lo + 0.02)], [post - 0.046, S.cab_y(hi)], [a1 + 0.060, S.cab_y(hi)]]
    rear = [[post + 0.036, S.cab_y(lo + 0.02)], [1.190, S.cab_y(lo + 0.06)], [1.110, S.cab_y(0.46)], [b1 - 0.060, S.cab_y(hi - 0.02)], [post + 0.024, S.cab_y(hi)]]
    return rounded(front, [0.04, 0.02, 0.03, 0.07]), rounded(rear, [0.02, 0.040, 0.14, 0.10, 0.03])


def screen(end):
    lo, hi = (0.090, 0.868) if end < 0 else (0.200, 0.872)
    gap = 0.078 if end < 0 else 0.105
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.07, 0.07, 0.09, 0.09])


GRILLE = [[-0.235, 0.000], [0.235, 0.000], [0.345, 0.106], [-0.345, 0.106]]


def nose_openings():
    return [rounded(GRILLE, [0.050, 0.050, 0.020, 0.020], 6)]


def tail_openings():
    return []


LAMP = dict(inner=(0.335, 0.425), back=(1.960, 1.870), low=(-0.030, 0.040), high=(0.110, 0.178))
TAIL = dict(inner=(0.540, 0.500), back=(1.975, 1.890), low=(0.050, 0.095), high=(0.258, 0.290))
_face, _flank = L.lamp_hole(-1, **LAMP)
_back, _quarter = L.lamp_hole(1, **TAIL)


def side_cuts():
    return [_flank, _quarter]


def face_cuts(end):
    return _face if end < 0 else _back


def side_details(z, v):
    return L.groove(np.abs(L.box(z, v, (1.700, 0.180), (0.072, 0.066), 0.030)), 0.0014)


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    ax = np.abs(x)
    edge = 0.530 - 0.19 * (y - 0.05)
    line, slot = L.groove(np.where(y > -0.040, np.abs(ax - edge), 1.0))
    plate = L.box(x, y, (0.0, 0.120), (0.200, 0.090), 0.035)
    return line - 0.013 * (1 - smooth(-0.016, 0.008, plate)), slot


L.use(shoulder_height=shoulder_height, bottom=bottom, half_width=half_width, crease_height=crease_height, side_profile=side_profile, end_shift=end_shift,
      lid_height=lid_height, deck_foot=deck_foot, rear_door_gap=rear_door_gap, side_windows=side_windows, screen=screen, nose_openings=nose_openings,
      tail_openings=tail_openings, side_cuts=side_cuts, face_cuts=face_cuts, side_details=side_details, end_details=end_details)

FRONT = L.Cover(-1, 2.455, (0.180, 2.4), 0.010, 0.18, -1.790,
                [[-0.160, -0.405], [-0.060, -0.414], [-0.016, -0.372], [0.0, -0.290], [-0.002, -0.150], [-0.026, -0.080], [-0.160, -0.046]], ease=0.026, flank=0.20)
REAR = L.Cover(1, 2.455, (0.135, 2.4), 0.010, 0.18, 1.790,
               [[-0.160, -0.400], [-0.060, -0.409], [-0.018, -0.365], [0.0, -0.270], [-0.002, -0.110], [-0.022, -0.050], [-0.160, -0.020]], ease=0.022, flank=0.20)
L.cover_charts(FRONT, REAR)


def own_sheet(chart):
    for cover in (FRONT, REAR):
        if chart == cover.chart:
            return cover.sheet()
    return None


S.own_sheet = own_sheet
