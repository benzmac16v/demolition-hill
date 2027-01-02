# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal Offroader's measurements and curves, put in sedan_shape's place.

A made-up early-80s five-door off-roader: a steel box on a steel box, flat glass
all round, its door hinges on the outside where a hammer reaches them, two rows
of square holes for the radiator and the spare on the back door. Importing this
changes sedan_shape for the whole program (see muscle_shape.py). The cab keeps
the generated car's size and lean, so interior, cage and driver fit.
"""
import numpy as np

import sedan_shape as S
import late_shape as L
from sedan_shape import curve, rounded, smooth

S.END = 2.150
S.ROUND = 0.030
S.SHOULDER = 0.026
S.LID = 0.700
S.HOOD_BACK = -0.790
S.TRUNK_FRONT = 9.0        # none
S.AXLES = (-1.425, 1.425)
S.AXLE_Y = -0.3574
S.ARCH = 0.460
S.DOOR_FRONT = -0.643
S.DOOR_MIDDLE = 0.227
S.HANDLES = [(0.095, 0.325), (0.965, 0.325)]
S.STRIP = (-0.600, 9.0)
S.ARCH_POWER = (3.0, 3.0)
S.ARCH_TALL = (0.94, 0.94)
S.LIP = (0.020, 0.022)
S.BRIGHT = False
S.CHROMED = False
S.RAIL = 1.15
S.HOOD_FOLDS = (-0.47, -0.43, -0.17, -0.13, 0.13, 0.17, 0.43, 0.47)
S.RIBS = (-0.35, 1.95)
S.CAB = dict(length=2.9, z=0.72, height=0.76, front_rake=0.24, rear_rake=0.06, inset=0.085, bow=0.05, rear_bow=0.03, half=0.800202)
S.CAB_Y = 0.824792
S.CAB_FOOT = -0.140
S.CAB_STEP = 0.070
S.PILLAR = 0.028


def shoulder_height(z):
    return curve([[-2.150, 0.398], [-1.90, 0.408], [-1.30, 0.426], [-0.80, 0.442], [-0.4, 0.452], [2.150, 0.452]], z)


def bottom(z):
    return curve([[-2.150, -0.262], [-1.95, -0.300], [-1.60, -0.392], [-1.10, -0.402], [1.10, -0.402], [1.60, -0.392], [1.95, -0.320], [2.150, -0.262]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 0.846 - np.where(z < 0, 0.012, 0.004) * np.abs(z / S.END) ** 4


def crease_height(z):
    return 0.262 + 0.0 * np.asarray(z, float)


def side_profile(z, y):
    """Flat sheet, stiffened by one pressed line under the glass and one at the sill."""
    line = crease_height(z)
    x = -0.007 * smooth(line - 0.008, line + 0.009, y)
    x = x - 0.005 * np.exp(-((y + 0.235) / 0.011) ** 2)
    x = x - 0.016 * np.clip((-0.22 - y) / 0.20, 0, 1) ** 1.6
    return x + L.rolled_sill(z, y, 0.026) + L.wheel_lips(z, y)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.016, 0.010), np.where(front, 0.008, 0.006)
    return bow * (np.abs(x) / 0.84) ** 2.0 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def lid_height(x, z):
    ax = np.abs(x)
    flat = shoulder_height(z) - 0.006
    ahead = smooth(-2.12, -1.98, z) * (1 - smooth(-0.90, -0.82, z))
    # Two long trays pressed into the hood, and a low spine between them.
    tray = smooth(0.13, 0.17, ax) * (1 - smooth(0.43, 0.47, ax))
    return flat + np.where(np.asarray(z) < 0, 0.010 * (1 - (ax / S.LID) ** 2) - 0.010 * ahead * tray, 0.0)


def deck_foot(end, x):
    return np.full(np.shape(x), 0.020)


def rear_door_gap():
    return L.door_over_arch(1.097, clear=0.045)


PANES = (0.110, 0.845)


def side_windows():
    lo, hi = PANES
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    b0, b1 = S.cab_side_range(lo)[1], S.cab_side_range(hi)[1]
    front = [[a0 + 0.070, S.cab_y(lo)], [0.187, S.cab_y(lo)], [0.187, S.cab_y(hi)], [a1 + 0.060, S.cab_y(hi)]]
    middle = [[0.267, S.cab_y(lo)], [1.052, S.cab_y(lo)], [1.052, S.cab_y(hi)], [0.267, S.cab_y(hi)]]
    rear = [[1.145, S.cab_y(lo)], [b0 - 0.125, S.cab_y(lo)], [b1 - 0.115, S.cab_y(hi)], [1.145, S.cab_y(hi)]]
    return rounded(front, 0.022), rounded(middle, 0.022), rounded(rear, 0.022)


def screen(end):
    lo, hi = (0.100, 0.850) if end < 0 else (0.130, 0.830)
    gap = 0.070 if end < 0 else 0.120
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], 0.035)


LAMP = (0.625, 0.165)
LAMP_RADIUS = 0.088
HOLE = 0.026                 # half a hole's side
HOLES = [(x, y) for y in (0.118, 0.212) for x in np.linspace(-0.370, 0.370, 9)]


def nose_openings():
    a = np.linspace(0, 2 * np.pi, 28, endpoint=False)
    ring = np.stack([LAMP[0] + np.cos(a) * 0.110, LAMP[1] + np.sin(a) * 0.110], 1)
    holes = [rounded([[x - HOLE, y - HOLE], [x + HOLE, y - HOLE], [x + HOLE, y + HOLE], [x - HOLE, y + HOLE]], 0.007, 2) for x, y in HOLES]
    return L.mirrored(ring) + holes


def tail_openings():
    return []


def side_cuts():
    return []


def face_cuts(end):
    # It ends behind the bumper: under that there's only the frame.
    return [np.array([[-1.2, -0.50], [1.2, -0.50], [1.2, -0.262], [-1.2, -0.262]])]


DOOR = (-0.690, 0.620)       # the back door, from its hinges to its lock


def side_details(z, v):
    # The fuel filler's door.
    return L.groove(np.abs(L.box(z, v, (1.985, 0.130), (0.070, 0.070), 0.006)), 0.0014)


def cab_details(z, y):
    # Where the back door of the cab ends above the waist.
    return L.groove(np.where(y < S.cab_y(0.90), np.abs(z - 1.097), 1.0))


def end_details(end, x, y):
    if end < 0:
        # A frame pressed round the holes.
        d = L.box(x, y, (0.0, 0.165), (0.450, 0.110), 0.012)
        return 0.004 * (1 - smooth(-0.006, 0.004, d)), np.zeros_like(x)
    top = S.cab_y(0.900)
    lean = np.where(y < S.cab_y(0.0), 0.0, 0.085 * (y - S.cab_y(0.0)))
    left, right = DOOR[0] + lean, DOOR[1] - lean
    inside = (y > -0.085) & (y < top)
    d = np.where(inside, np.minimum(np.abs(x - left), np.abs(x - right)), 1.0)
    d = np.minimum(d, np.where((x > left) & (x < right), np.minimum(np.abs(y + 0.085), np.abs(y - top)), 1.0))
    line, dark = L.groove(d)
    # A cross pressed into it, so that it doesn't drum.
    panel = L.box(x, y, (-0.035, 0.170), (0.575, 0.185), 0.03)
    return line - 0.006 * (1 - smooth(-0.010, 0.010, panel)), dark


L.use(shoulder_height=shoulder_height, bottom=bottom, half_width=half_width, crease_height=crease_height, side_profile=side_profile, end_shift=end_shift,
      lid_height=lid_height, deck_foot=deck_foot, rear_door_gap=rear_door_gap, side_windows=side_windows, screen=screen, nose_openings=nose_openings,
      tail_openings=tail_openings, side_cuts=side_cuts, face_cuts=face_cuts, side_details=side_details, cab_details=cab_details, end_details=end_details)
S.CHARTS["side"]["low"] = (-2.75, -0.515)
L.tall_charts(None, None, ((-0.90, 0.325), (3.20, 0.90)), (0.325, 0.88), (-0.60, 2.90))
