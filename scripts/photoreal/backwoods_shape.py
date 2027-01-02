# SPDX-License-Identifier: GPL-3.0-or-later
"""The photoreal Backwoods' measurements and curves, put in sedan_shape's place.

A made-up two-door off-roader of the 90s that farms buy: a short wheelbase, a
long tail behind it, one wide mouth between square lamps, and everything aft of
the doors under a fibreglass top in its own colour that unbolts. Importing this
changes sedan_shape for the whole program (see muscle_shape.py). The cab keeps
the generated car's size and lean, so interior, cage and driver fit.
"""
import numpy as np

import sedan_shape as S
import late_shape as L
from sedan_shape import curve, rounded, smooth

S.END = 2.100
S.ROUND = 0.050
S.SHOULDER = 0.046
S.LID = 0.680
S.HOOD_BACK = -0.780
S.TRUNK_FRONT = 9.0        # none
S.AXLES = (-1.300, 1.300)
S.AXLE_Y = -0.328175
S.ARCH = 0.475
S.DOOR_FRONT = -0.635
S.DOOR_MIDDLE = None
S.HANDLES = [(0.320, 0.318)]
S.STRIP = (-0.590, 9.0)
S.ARCH_POWER = (2.5, 2.5)
S.ARCH_TALL = (0.96, 0.96)
S.LIP = (0.026, 0.034)
S.BRIGHT = False
S.CHROMED = False
S.RAIL = 0.95
S.HOOD_FOLDS = (-0.45, -0.40, 0.40, 0.45)
S.RIBS = (0.62, 1.90)
S.CAB = dict(length=2.84, z=0.7, height=0.72, front_rake=0.36, rear_rake=0.12, inset=0.11, bow=0.09, rear_bow=0.05, half=0.77501)
S.CAB_Y = 0.79739
S.CAB_FOOT = -0.140
S.CAB_STEP = 0.070
S.PILLAR = 0.036

TOP = 0.494                  # where the fibreglass starts
DOOR_BACK = 0.444


def shoulder_height(z):
    return curve([[-2.100, 0.362], [-1.88, 0.390], [-1.30, 0.418], [-0.80, 0.436], [-0.4, 0.445], [2.100, 0.445]], z)


def bottom(z):
    return curve([[-2.100, -0.270], [-1.92, -0.310], [-1.70, -0.400], [-1.00, -0.420], [1.00, -0.420], [1.70, -0.400], [1.92, -0.320], [2.100, -0.270]], z)


def half_width(z):
    z = np.asarray(z, float)
    return 0.840 - np.where(z < 0, 0.034, 0.014) * np.abs(z / S.END) ** 4


def crease_height(z):
    return 0.205 + 0.0 * np.asarray(z, float)


def side_profile(z, y):
    """A little belly to the doors, and one broad fold that runs nose to tail."""
    line = crease_height(z)
    x = -0.020 * np.clip((y - line) / 0.24, 0, 1.2) ** 1.6
    x = x + 0.007 * np.exp(-((y - line) / 0.030) ** 2)
    x = x - 0.030 * np.clip((-0.08 - y) / 0.36, 0, 1) ** 2.0
    return x + L.rolled_sill(z, y, 0.034) + L.wheel_lips(z, y)


def end_shift(x, y, end):
    front = np.asarray(end) < 0
    bow, lean = np.where(front, 0.045, 0.024), np.where(front, 0.020, 0.012)
    return bow * (np.abs(x) / 0.82) ** 2.2 + lean * np.clip((0.25 - y) / 0.62, 0, 1)


def lid_height(x, z):
    ax = np.abs(x)
    flat = shoulder_height(z) - 0.008
    # The middle stands proud, to clear a tall engine.
    ahead = smooth(-2.06, -1.86, z)
    return flat + np.where(np.asarray(z) < 0, 0.012 * (1 - (ax / S.LID) ** 2) + 0.016 * ahead * (1 - smooth(0.40, 0.45, ax)), 0.0)


def deck_foot(end, x):
    return np.full(np.shape(x), 0.022)


def rear_door_gap():
    return np.array([[DOOR_BACK, 0.60], [DOOR_BACK, 0.10], [DOOR_BACK, -0.30], [DOOR_BACK, -0.56]])


PANES = (0.115, 0.835)


def side_windows():
    lo, hi = PANES
    a0, a1 = S.cab_side_range(lo)[0], S.cab_side_range(hi)[0]
    b0, b1 = S.cab_side_range(lo)[1], S.cab_side_range(hi)[1]
    door = [[a0 + 0.075, S.cab_y(lo)], [0.395, S.cab_y(lo)], [0.395, S.cab_y(hi)], [a1 + 0.060, S.cab_y(hi)]]
    # One long pane in the top, lower than the door's: fibreglass needs its depth.
    back = [[0.610, S.cab_y(lo + 0.03)], [b0 - 0.170, S.cab_y(lo + 0.03)], [b1 - 0.165, S.cab_y(hi - 0.05)], [0.610, S.cab_y(hi - 0.05)]]
    return rounded(door, [0.035, 0.030, 0.030, 0.045]), rounded(back, 0.065)


def screen(end):
    lo, hi = (0.095, 0.850) if end < 0 else (0.150, 0.790)
    gap = 0.072 if end < 0 else 0.130
    a, b = S.cab_half(lo) - gap, S.cab_half(hi) - gap
    return rounded([[-a, S.cab_y(lo)], [a, S.cab_y(lo)], [b, S.cab_y(hi)], [-b, S.cab_y(hi)]], 0.045 if end < 0 else 0.070)


MOUTH = (0.395, 0.035, 0.232)       # half its width, from, to
LAMP = (0.555, 0.137)
LAMP_HALF = (0.100, 0.066)


def lamp_ring(grow):
    """Round the right lamp, `grow` outside its glass; always as many points."""
    w, h = LAMP_HALF[0] + grow, LAMP_HALF[1] + grow
    return rounded([[LAMP[0] - w, LAMP[1] - h], [LAMP[0] + w, LAMP[1] - h], [LAMP[0] + w, LAMP[1] + h], [LAMP[0] - w, LAMP[1] + h]], 0.020, 4)


def nose_openings():
    w, lo, hi = MOUTH
    return [rounded([[-w, lo], [w, lo], [w, hi], [-w, hi]], 0.030, 4)] + L.mirrored(lamp_ring(0.022))


def tail_openings():
    return []


def side_cuts():
    return []


def face_cuts(end):
    # It ends behind the bumper: under that there's only the frame.
    return [np.array([[-1.2, -0.50], [1.2, -0.50], [1.2, -0.270], [-1.2, -0.270]])]


DOOR = (-0.600, 0.640)       # the back door, from its lock to its hinges


def side_details(z, v):
    # The fuel filler's door, round.
    return L.groove(np.abs(np.hypot(z - 1.930, v - 0.290) - 0.066), 0.0014)


def end_details(end, x, y):
    if end < 0:
        return np.zeros_like(x), np.zeros_like(x)
    # The steel door ends at the waist; the window over it lifts with the top.
    top = 0.425
    d = np.where((y > -0.095) & (y < top), np.minimum(np.abs(x - DOOR[0]), np.abs(x - DOOR[1])), 1.0)
    d = np.minimum(d, np.where((x > DOOR[0]) & (x < DOOR[1]), np.minimum(np.abs(y + 0.095), np.abs(y - top)), 1.0))
    line, dark = L.groove(d)
    # Three ribs pressed across it.
    ribs = sum(np.exp(-((y - at) / 0.014) ** 2) for at in (0.060, 0.170, 0.280)) * (1 - smooth(0.44, 0.48, np.abs(x - 0.02)))
    return line + 0.004 * ribs, dark


L.use(shoulder_height=shoulder_height, bottom=bottom, half_width=half_width, crease_height=crease_height, side_profile=side_profile, end_shift=end_shift,
      lid_height=lid_height, deck_foot=deck_foot, rear_door_gap=rear_door_gap, side_windows=side_windows, screen=screen, nose_openings=nose_openings,
      tail_openings=tail_openings, side_cuts=side_cuts, face_cuts=face_cuts, side_details=side_details, end_details=end_details)
S.CHARTS["side"]["low"] = (-2.75, -0.515)
L.tall_charts(None, None, ((-0.90, 0.325), (3.20, 0.90)), (0.325, 0.88), (-0.60, 2.90))
