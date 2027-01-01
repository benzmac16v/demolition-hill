# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal big 90s sedan's measurements and curves, put in sedan_shape's place.

A made-up full-size American sedan of the kind that ended up as police cars and
taxis: everything rubbed smooth like a bar of soap, slim lamps round the
corners, a shallow barred mouth, long falling tail and a red band from lamp to
lamp. Importing this changes sedan_shape for the whole program. The cab keeps
the generated cruiser's size and lean.
"""
import numpy as np

import late_shape as L
import sedan_shape as S
from sedan_shape import curve, rounded, smooth

S.END = 2.590
S.ROUND = 0.105
S.SHOULDER = 0.100
S.LID = 0.735
S.HOOD_BACK = -1.147
S.TRUNK_FRONT = 1.772
S.AXLES = (-1.46, 1.46)
S.AXLE_Y = -0.35588
S.ARCH = 0.435
S.DOOR_FRONT = -1.042
S.DOOR_MIDDLE = 0.214
S.HANDLES = [(0.075, 0.226), (1.040, 0.232)]
S.STRIP = (-0.850, 1.420)
S.ARCH_POWER = (2.0, 2.2)
S.ARCH_TALL = (1.0, 0.90)
S.LIP = (0.011, 0.036)
S.BRIGHT = False
S.CHROMED = False
S.RAIL = 0.25
S.HOOD_FOLDS = (-0.44, -0.37, 0.37, 0.44)
S.TRUNK_FOLDS = (-0.52, 0.52)
S.BELT_ENDS = 1.10
S.RIBS = (9.0, 9.5)
S.CAB = dict(length=2.779412, z=0.297794, height=0.53, front_rake=0.833824, rear_rake=0.734559, inset=0.20, bow=0.23, rear_bow=0.20, half=0.915354)
S.CAB_Y = 0.590677
S.PILLAR = 0.045
S.CHARTS["side"]["low"] = (-2.75, -0.560)
S.CHARTS["cab"]["low"] = (-1.00, 0.295)
for _glass in ("front_glass", "rear_glass"):
    S.CHARTS[_glass].update(low=(-0.95, 0.285), size=(1.90, 0.60))
S.CHARTS["roof"]["low"] = (-0.56, -0.86)


def shoulder_height(z):
    return curve([[-2.590, 0.176], [-2.35, 0.222], [-1.85, 0.268], [-1.15, 0.314], [-0.6, 0.334], [0.5, 0.344], [1.40, 0.349], [1.85, 0.345], [2.30, 0.326], [2.590, 0.284]], z)


def bottom(z):
    return curve([[-2.590, -0.33], [-2.25, -0.35], [-1.92, -0.380], [-1.60, -0.50], [-1.1, -0.53], [1.1, -0.53], [1.60, -0.50], [1.92, -0.385], [2.25, -0.35], [2.590, -0.33]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 0.991 - 0.024 * np.abs(z / S.END) ** 2 - 0.046 * np.abs(z / S.END) ** 6


def crease_height(z):
    return 0.185 + 0.016 * np.asarray(z, float) / 2.6


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.6 * smooth(1.9, 2.5, np.abs(z))
    x = -0.006 * ends * smooth(line - 0.018, line + 0.020, y)
    x = x - 0.036 * np.clip((y - line + 0.05) / 0.20, 0, 1.2) ** 1.8
    x = x - 0.008 * ends * np.exp(-((y - (line - 0.095)) / 0.060) ** 2)
    x = x + 0.007 * ends * np.exp(-((y + 0.300) / 0.060) ** 2) * smooth(1.10, 0.8, np.abs(z))
    x = x - 0.080 * np.clip((-0.05 - y) / 0.48, 0, 1) ** 2.1
    return x + L.rolled_sill(z, y, 0.055) + L.wheel_lips(z, y)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.155, 0.120), np.where(front, 0.055, 0.045)
    return bow * (np.abs(x) / 0.92) ** 2.4 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def lid_height(x, z):
    ax = np.abs(x)
    ahead = smooth(S.HOOD_BACK + 0.25, S.HOOD_BACK - 0.05, z)
    nose = smooth(-2.54, -2.05, z)
    y = shoulder_height(z) - 0.010 + 0.040 * (1 - (ax / S.LID) ** 2) * (1 - 0.35 * smooth(1.9, 2.55, np.abs(z)))
    return y + ahead * nose * 0.009 * (1 - smooth(0.360, 0.450, ax))


def deck_foot(end, x):
    if end < 0:
        return np.full(np.shape(x), 0.03)
    return (lid_height(np.asarray(x), np.full(np.shape(x), 1.71)) - S.CAB_LOW) / S.CAB["height"] - 0.030


def rear_door_gap():
    return L.door_over_arch(1.190)


def side_windows():
    lo, hi = 0.125, 0.862
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    b1 = S.cab_side_range(hi)[1]
    post = S.DOOR_MIDDLE
    front = [[a0 + 0.075, S.cab_y(lo)], [post - 0.036, S.cab_y(lo)], [post - 0.040, S.cab_y(hi)], [a1 + 0.060, S.cab_y(hi)]]
    rear = [[post + 0.036, S.cab_y(lo)], [1.225, S.cab_y(lo + 0.01)], [1.165, S.cab_y(0.42)], [b1 - 0.095, S.cab_y(hi - 0.01)], [post + 0.030, S.cab_y(hi)]]
    return rounded(front, [0.04, 0.02, 0.03, 0.06]), rounded(rear, [0.02, 0.045, 0.12, 0.08, 0.03])


def screen(end):
    lo, hi = (0.085, 0.868) if end < 0 else (0.170, 0.870)
    gap = 0.080 if end < 0 else 0.110
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.07, 0.07, 0.085, 0.085])


GRILLE = (0.340, -0.034, 0.066)
BAND = (0.545, 0.118, 0.176)       # the red one across the tail


def nose_openings():
    wide, low, high = GRILLE
    return [rounded([[-wide + 0.020, low], [wide - 0.020, low], [wide, high], [-wide, high]], 0.030, 5)]


def tail_openings():
    wide, low, high = BAND
    return [rounded([[-wide, low], [wide, low], [wide, high], [-wide, high]], 0.008, 3)]


LAMP = dict(inner=(0.430, 0.412), back=(2.345, 2.320), low=(-0.036, -0.008), high=(0.072, 0.092))
TAIL = dict(inner=(0.560, 0.560), back=(2.330, 2.310), low=(-0.006, 0.030), high=(0.178, 0.196))
_face, _flank = L.lamp_hole(-1, **LAMP)
_back, _quarter = L.lamp_hole(1, **TAIL)


def side_cuts():
    return [_flank, _quarter]


def face_cuts(end):
    return _face if end < 0 else _back


def side_details(z, v):
    # The fuel filler's square door.
    return L.groove(np.abs(L.box(z, v, (2.120, 0.110), (0.074, 0.070), 0.020)), 0.0014)


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    # The trunk lid comes down between the lamps, with a hollow for the plate.
    ax = np.abs(x)
    line, slot = L.groove(np.where(y > -0.060, np.abs(ax - 0.550), 1.0))
    plate = L.box(x, y, (0.0, 0.020), (0.205, 0.088), 0.03)
    return line - 0.011 * (1 - smooth(-0.014, 0.008, plate)), slot


L.use(shoulder_height=shoulder_height, bottom=bottom, half_width=half_width, crease_height=crease_height, side_profile=side_profile, end_shift=end_shift,
      lid_height=lid_height, deck_foot=deck_foot, rear_door_gap=rear_door_gap, side_windows=side_windows, screen=screen, nose_openings=nose_openings,
      tail_openings=tail_openings, side_cuts=side_cuts, face_cuts=face_cuts, side_details=side_details, end_details=end_details)

FRONT = L.Cover(-1, 2.712, (0.175, 2.4), 0.012, 0.19, -1.925,
                [[-0.160, -0.400], [-0.060, -0.408], [-0.022, -0.350], [0.0, -0.245], [-0.002, -0.140], [-0.030, -0.082], [-0.160, -0.056]], ease=0.030, flank=0.22)
REAR = L.Cover(1, 2.712, (0.140, 2.4), 0.012, 0.19, 1.925,
               [[-0.160, -0.395], [-0.060, -0.403], [-0.022, -0.345], [0.0, -0.240], [-0.002, -0.130], [-0.030, -0.068], [-0.160, -0.042]], ease=0.030, flank=0.22)
L.cover_charts(FRONT, REAR)


def own_sheet(chart):
    for cover in (FRONT, REAR):
        if chart == cover.chart:
            return cover.sheet()
    return None


S.own_sheet = own_sheet
