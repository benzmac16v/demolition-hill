# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal SUV's measurements and curves, put in sedan_shape's place.

A made-up late-90s off-roader that never left the school run: an upright nose
with a deep grille, grey plastic bumpers, flares and door bottoms, squared wheel
openings, a stubby square cab and a rack. Importing this changes
sedan_shape for the whole program (see muscle_shape.py). The cab keeps the
generated SUV's size and lean, so interior, cage and driver fit.
"""
import numpy as np

import sedan_shape as S
import late_shape as L
from sedan_shape import curve, rounded, smooth

S.END = 2.355
S.ROUND = 0.075
S.SHOULDER = 0.050
S.LID = 0.745
S.HOOD_BACK = -0.998
S.TRUNK_FRONT = 9.0        # none
S.AXLES = (-1.425, 1.425)
S.AXLE_Y = -0.349740
S.ARCH = 0.465
S.DOOR_FRONT = -0.843
S.DOOR_MIDDLE = 0.255
S.HANDLES = [(0.110, 0.292), (1.030, 0.292)]
S.STRIP = (-0.800, 9.0)
S.ARCH_POWER = (2.5, 2.5)
S.ARCH_TALL = (1.0, 1.0)
S.LIP = (0.006, 0.030)
S.BRIGHT = False
S.CHROMED = False
S.RAIL = 0.25
S.HOOD_FOLDS = (-0.48, -0.44, 0.44, 0.48)
S.RIBS = (0.10, 1.95)
S.CAB = dict(length=3.328302, z=0.721132, height=0.66, front_rake=0.591698, rear_rake=0.184906, inset=0.13, bow=0.18, rear_bow=0.09, half=0.868939)
S.CAB_Y = 0.768071
S.CAB_FOOT = -0.150
S.CAB_STEP = 0.070
S.PILLAR = 0.045


def shoulder_height(z):
    return curve([[-2.355, 0.350], [-2.20, 0.378], [-1.80, 0.402], [-1.30, 0.420], [-0.95, 0.436], [-0.4, 0.444], [2.355, 0.444]], z)


def bottom(z):
    return curve([[-2.355, -0.30], [-2.15, -0.315], [-1.90, -0.345], [-1.58, -0.455], [-1.10, -0.480], [1.10, -0.480], [1.58, -0.455], [1.90, -0.345], [2.15, -0.315], [2.355, -0.30]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 0.932 - 0.008 * np.abs(z / S.END) ** 2 - np.where(z < 0, 0.030, 0.014) * np.abs(z / S.END) ** 5


def crease_height(z):
    return 0.235 + 0.010 * np.asarray(z, float) / 2.3


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.6 * smooth(1.7, 2.3, np.abs(z))
    x = -0.009 * ends * smooth(line - 0.010, line + 0.011, y)
    x = x - 0.012 * np.clip((y - line + 0.03) / 0.20, 0, 1.2) ** 1.7
    x = x - 0.006 * ends * np.exp(-((y - (line - 0.080)) / 0.050) ** 2)
    x = x - 0.046 * np.clip((-0.06 - y) / 0.43, 0, 1) ** 2.0
    return x + L.rolled_sill(z, y, 0.050) + L.wheel_lips(z, y)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.085, 0.055), np.where(front, 0.035, 0.020)
    return bow * (np.abs(x) / 0.90) ** 2.3 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def lid_height(x, z):
    ax = np.abs(x)
    nose = smooth(-2.30, -1.90, z)
    y = shoulder_height(z) - 0.010 + np.where(np.asarray(z) < 0, 0.030 * (1 - (ax / S.LID) ** 2) * (1 - 0.35 * smooth(-1.9, -2.3, z)), 0.0)
    return y + np.where(np.asarray(z) < 0, nose * 0.014 * (1 - smooth(0.445, 0.478, ax)), 0.0)


def deck_foot(end, x):
    return np.full(np.shape(x), 0.025)


def rear_door_gap():
    return L.door_over_arch(1.187, clear=0.070)


PANES = (0.120, 0.840)


def side_windows():
    lo, hi = PANES
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    b0, b1 = S.cab_side_range(lo)[1], S.cab_side_range(hi)[1]
    front = [[a0 + 0.080, S.cab_y(lo)], [0.213, S.cab_y(lo)], [0.211, S.cab_y(hi)], [a1 + 0.062, S.cab_y(hi)]]
    middle = [[0.298, S.cab_y(lo)], [1.140, S.cab_y(lo)], [1.128, S.cab_y(hi)], [0.296, S.cab_y(hi)]]
    rear = [[1.240, S.cab_y(lo)], [b0 - 0.110, S.cab_y(lo)], [b1 - 0.090, S.cab_y(hi)], [1.228, S.cab_y(hi)]]
    return rounded(front, [0.05, 0.03, 0.04, 0.07]), rounded(middle, 0.035), rounded(rear, [0.035, 0.07, 0.07, 0.035])


def screen(end):
    lo, hi = (0.090, 0.860) if end < 0 else (0.125, 0.830)
    gap = 0.085 if end < 0 else 0.105
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.07, 0.07, 0.08, 0.08])


GRILLE = (0.420, 0.006, 0.232)      # half its width, from, to


def nose_openings():
    w, lo, hi = GRILLE
    return [rounded([[-w + 0.02, lo], [w - 0.02, lo], [w, hi], [-w, hi]], 0.018, 4)]


def tail_openings():
    return []


LAMP = dict(inner=(0.500, 0.500), back=(2.190, 2.175), low=(0.040, 0.052), high=(0.218, 0.222))
TAIL = dict(inner=(0.715, 0.715), back=(2.205, 2.205), low=(-0.005, -0.005), high=(0.322, 0.322))
_face, _flank = L.lamp_hole(-1, **LAMP)
_back, _quarter = L.lamp_hole(1, **TAIL)


def side_cuts():
    return [_flank, _quarter]


def face_cuts(end):
    return _face if end < 0 else _back


def side_details(z, v):
    # The fuel filler's door.
    return L.groove(np.abs(L.box(z, v, (2.060, 0.215), (0.075, 0.075), 0.014)), 0.0014)


def cab_details(z, y):
    # Where the rear door ends above the waist.
    return L.groove(np.where(y < S.cab_y(0.90), np.abs(z - 1.187), 1.0))


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    # The tailgate, from the bumper up to the roof, with a hollow for the plate.
    top = S.cab_y(0.905)
    ax = np.abs(x)
    edge = np.where(y < S.cab_y(0.0), 0.705, 0.705 - 0.10 * (y - S.cab_y(0.0)))
    d = np.minimum(np.where((y > -0.055) & (y < top), np.abs(ax - edge), 1.0), np.where(ax < edge, np.abs(y - top), 1.0))
    line, dark = L.groove(d)
    plate = L.box(x, y, (0.0, 0.110), (0.230, 0.098), 0.03)
    return line - 0.011 * (1 - smooth(-0.014, 0.008, plate)), dark


L.use(shoulder_height=shoulder_height, bottom=bottom, half_width=half_width, crease_height=crease_height, side_profile=side_profile, end_shift=end_shift,
      lid_height=lid_height, deck_foot=deck_foot, rear_door_gap=rear_door_gap, side_windows=side_windows, screen=screen, nose_openings=nose_openings,
      tail_openings=tail_openings, side_cuts=side_cuts, face_cuts=face_cuts, side_details=side_details, cab_details=cab_details, end_details=end_details)

FRONT = L.Cover(-1, 2.450, (0.105, 2.6), 0.022, 0.13, -1.898,
                [[-0.150, -0.345], [-0.060, -0.352], [-0.018, -0.310], [0.0, -0.225], [0.0, -0.105], [-0.014, -0.066], [-0.150, -0.050]], ease=0.018, flank=0.30)
REAR = L.Cover(1, 2.450, (0.070, 2.6), 0.022, 0.12, 1.898,
               [[-0.150, -0.345], [-0.060, -0.352], [-0.018, -0.310], [0.0, -0.225], [0.0, -0.105], [-0.014, -0.066], [-0.150, -0.054]], ease=0.018, flank=0.30)
S.CHARTS["side"]["low"] = (-2.75, -0.515)
L.tall_charts(FRONT, REAR, ((-1.02, 0.320), (3.52, 0.80)), (0.320, 0.80), (-0.60, 2.95))


def own_sheet(chart):
    for cover in (FRONT, REAR):
        if chart == cover.chart:
            return cover.sheet()
    return None


S.own_sheet = own_sheet
