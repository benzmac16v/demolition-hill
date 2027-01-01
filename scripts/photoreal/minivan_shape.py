# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal minivan's measurements and curves, put in sedan_shape's place.

A made-up mid-90s people carrier: one sweep from the nose up the big windscreen
to the roof, a sliding door on a rail, glass all round with the posts blacked
out, grey plastic along the sills and a rack. Importing this changes
sedan_shape for the whole program (see muscle_shape.py). The cab keeps the
generated minivan's size and lean, so interior, cage and driver fit.
"""
import numpy as np

import sedan_shape as S
import late_shape as L
from sedan_shape import curve, rounded, smooth

S.END = 2.365
S.ROUND = 0.080
S.SHOULDER = 0.060
S.LID = 0.715
S.HOOD_BACK = -1.360
S.TRUNK_FRONT = 9.0        # none
S.AXLES = (-1.48, 1.48)
S.AXLE_Y = -0.362604
S.ARCH = 0.415
S.DOOR_FRONT = -0.971
S.DOOR_MIDDLE = 0.162
S.HANDLES = [(0.010, 0.245), (0.330, 0.245)]
S.STRIP = (-1.090, 9.0)
S.ARCH_POWER = (2.1, 2.1)
S.ARCH_TALL = (1.0, 1.0)
S.LIP = (0.010, 0.032)
S.BRIGHT = False
S.CHROMED = False
S.RAIL = 0.25
S.HOOD_FOLDS = (-0.40, -0.34, 0.34, 0.40)
S.RIBS = (0.10, 1.95)
S.CAB = dict(length=3.656011, z=0.527576, height=0.74, front_rake=0.999618, rear_rake=0.277672, inset=0.15, bow=0.22, rear_bow=0.10, half=0.901818)
S.CAB_Y = 0.737976
S.CAB_FOOT = -0.150
S.CAB_STEP = 0.070
S.PILLAR = 0.045


def shoulder_height(z):
    return curve([[-2.365, 0.196], [-2.18, 0.240], [-1.67, 0.316], [-1.34, 0.350], [-1.10, 0.368], [-0.5, 0.374], [2.365, 0.374]], z)


def bottom(z):
    return curve([[-2.365, -0.33], [-2.15, -0.345], [-1.91, -0.375], [-1.60, -0.49], [-1.15, -0.52], [1.15, -0.52], [1.60, -0.49], [1.91, -0.375], [2.15, -0.345], [2.365, -0.33]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 0.970 - 0.012 * np.abs(z / S.END) ** 2 - np.where(z < 0, 0.048, 0.020) * np.abs(z / S.END) ** 5


def crease_height(z):
    return 0.190 + 0.012 * np.asarray(z, float) / 2.3


def side_profile(z, y):
    line = crease_height(z)
    ends = 1.0 - 0.6 * smooth(1.7, 2.3, np.abs(z))
    x = -0.006 * ends * smooth(line - 0.012, line + 0.014, y)
    x = x - 0.020 * np.clip((y - line + 0.03) / 0.20, 0, 1.2) ** 1.7
    x = x - 0.006 * ends * np.exp(-((y - (line - 0.080)) / 0.050) ** 2)
    x = x - 0.062 * np.clip((-0.06 - y) / 0.46, 0, 1) ** 2.0
    return x + L.rolled_sill(z, y, 0.050) + L.wheel_lips(z, y)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.155, 0.075), np.where(front, 0.060, 0.030)
    return bow * (np.abs(x) / 0.90) ** 2.3 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def lid_height(x, z):
    ax = np.abs(x)
    nose = smooth(-2.30, -1.90, z)
    y = shoulder_height(z) - 0.010 + np.where(np.asarray(z) < 0, 0.034 * (1 - (ax / S.LID) ** 2) * (1 - 0.35 * smooth(-1.9, -2.3, z)), 0.0)
    return y + np.where(np.asarray(z) < 0, nose * 0.008 * (1 - smooth(0.330, 0.410, ax)), 0.0)


def deck_foot(end, x):
    return np.full(np.shape(x), 0.025)


def rear_door_gap():
    return L.door_over_arch(1.180)


PANES = (0.105, 0.845)


def side_windows():
    lo, hi = PANES
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    b0, b1 = S.cab_side_range(lo)[1], S.cab_side_range(hi)[1]
    front = [[a0 + 0.080, S.cab_y(lo)], [0.120, S.cab_y(lo)], [0.118, S.cab_y(hi)], [a1 + 0.062, S.cab_y(hi)]]
    middle = [[0.205, S.cab_y(lo)], [1.130, S.cab_y(lo)], [1.118, S.cab_y(hi)], [0.203, S.cab_y(hi)]]
    rear = [[1.232, S.cab_y(lo)], [b0 - 0.105, S.cab_y(lo)], [b1 - 0.085, S.cab_y(hi)], [1.218, S.cab_y(hi)]]
    return rounded(front, [0.05, 0.03, 0.04, 0.07]), rounded(middle, 0.035), rounded(rear, [0.035, 0.07, 0.07, 0.035])


def screen(end):
    lo, hi = (0.080, 0.868) if end < 0 else (0.110, 0.835)
    gap = 0.085 if end < 0 else 0.105
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], [0.07, 0.07, 0.08, 0.08])


GRILLE = (0.355, -0.008, 0.078)      # half its width, from, to


def nose_openings():
    w, lo, hi = GRILLE
    return [rounded([[-w + 0.02, lo], [w - 0.02, lo], [w, hi], [-w, hi]], 0.018, 4)]


def tail_openings():
    return []


LAMP = dict(inner=(0.420, 0.400), back=(2.075, 2.045), low=(-0.018, 0.012), high=(0.086, 0.112))
TAIL = dict(inner=(0.748, 0.748), back=(2.140, 2.140), low=(-0.010, 0.000), high=(0.262, 0.262))
_face, _flank = L.lamp_hole(-1, **LAMP)
_back, _quarter = L.lamp_hole(1, **TAIL)


def side_cuts():
    return [_flank, _quarter]


def face_cuts(end):
    return _face if end < 0 else _back


def side_details(z, v):
    # The rail the sliding door runs on, and the fuel filler's door.
    rail = L.box(z, v, (1.700, 0.258), (0.480, 0.010), 0.006)
    slot = 1 - smooth(-0.002, 0.002, rail)
    line, dark = L.groove(np.abs(L.box(z, v, (1.985, 0.130), (0.075, 0.072), 0.014)), 0.0014)
    return line - 0.005 * slot, np.maximum(dark, 0.8 * slot)


def cab_details(z, y):
    # Where the sliding door ends above the waist.
    line, dark = L.groove(np.where(y < S.cab_y(0.90), np.abs(z - 1.176), 1.0))
    return line, dark


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    # The tailgate, from the bumper up to the roof, with a hollow for the plate.
    top = S.cab_y(0.905)
    ax = np.abs(x)
    edge = np.where(y < S.cab_y(0.0), 0.738, 0.738 - 0.10 * (y - S.cab_y(0.0)))
    d = np.minimum(np.where((y > -0.055) & (y < top), np.abs(ax - edge), 1.0), np.where(ax < edge, np.abs(y - top), 1.0))
    line, dark = L.groove(d)
    plate = L.box(x, y, (0.0, 0.080), (0.260, 0.092), 0.03)
    return line - 0.011 * (1 - smooth(-0.014, 0.008, plate)), dark


L.use(shoulder_height=shoulder_height, bottom=bottom, half_width=half_width, crease_height=crease_height, side_profile=side_profile, end_shift=end_shift,
      lid_height=lid_height, deck_foot=deck_foot, rear_door_gap=rear_door_gap, side_windows=side_windows, screen=screen, nose_openings=nose_openings,
      tail_openings=tail_openings, side_cuts=side_cuts, face_cuts=face_cuts, side_details=side_details, cab_details=cab_details, end_details=end_details)

FRONT = L.Cover(-1, 2.465, (0.175, 2.4), 0.014, 0.16, -1.912,
                [[-0.150, -0.405], [-0.055, -0.412], [-0.022, -0.350], [0.0, -0.245], [0.0, -0.120], [-0.026, -0.060], [-0.150, -0.030]], ease=0.026, flank=0.26)
REAR = L.Cover(1, 2.465, (0.090, 2.4), 0.014, 0.13, 1.912,
               [[-0.150, -0.400], [-0.055, -0.407], [-0.022, -0.345], [0.0, -0.240], [0.0, -0.120], [-0.022, -0.062], [-0.150, -0.046]], ease=0.024, flank=0.26)
S.CHARTS["side"]["low"] = (-2.75, -0.555)
L.tall_charts(FRONT, REAR, ((-1.32, 0.235), (3.72, 0.86)), (0.235, 0.86), (-0.56, 2.80))


def own_sheet(chart):
    for cover in (FRONT, REAR):
        if chart == cover.chart:
            return cover.sheet()
    return None


S.own_sheet = own_sheet
