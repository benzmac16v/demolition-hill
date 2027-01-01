# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/wedge.glb: the photoreal 80s sport coupe.

    blender -b -P scripts/photoreal/wedge_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wedge_shape as W  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from late_mesh import *  # noqa: E402,F403
from late_shape import mirrored  # noqa: E402

BUMPER = (0.052, 0.052, 0.054, 0.6)


def trim():
    flap_handles()
    # Broad black strips, in line with the bumpers.
    side_moulding(-0.118, [("WingF", -0.905, -0.704), ("Body", -0.688, 0.674), ("WingR", 0.690, 0.900)], high=0.030, out=0.013, color=BUMPER)
    side_moulding(-0.452, [("WingF", -0.868, -0.704), ("Body", -0.688, 0.668), ("WingR", 0.684, 0.866)], high=0.038, out=0.008, color=DULL)
    moulded_mirrors(-0.455, MOULDED)
    # Louvres over the quarter windows.
    window = S.side_windows()[1]
    lo, hi = window[:, 1].min(), window[:, 1].max()
    for y in np.linspace(lo + 0.020, hi - 0.020, 8):
        cross = [a[0] + (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) for a, b in zip(window, np.roll(window, -1, 0)) if (a[1] > y) != (b[1] > y)]
        ends = np.linspace(min(cross) + 0.002, max(cross) - 0.002, 4)
        p, n = outline_on(S.cab_side, np.stack([ends, np.full(4, y)], 1), right)
        sweep(half["Cabin"], p - n * 0.006, n, [[-0.010, 0.020], [0.006, -0.016], [0.010, -0.018], [-0.006, 0.020]], DULL, caps=False)


def bumpers():
    bumper_cover(W.FRONT, BUMPER, [W.FRONT.slot(-0.47, 0.47, -0.262, -0.168, 0.012)])
    slats(W.FRONT, -0.465, 0.465, -0.262, -0.168, 3, BUMPER)
    bumper_cover(W.REAR, BUMPER)
    bumper_irons(2.335)


def front():
    fit = parts["Fittings"]
    face = S.face(-1)
    lo, hi = W.BAND
    for side_ in (-1, 1):
        for x in W.LAMPS:
            face_lens(-1, x * side_, 0.011, (0.084, 0.039), HEADLIGHT, 0.026, glass=True)
            ring = S.rounded([[-0.088, -0.043], [0.088, -0.043], [0.088, 0.043], [-0.088, 0.043]], 0.010, 3)
            path = face(x * side_ + ring[:, 0], 0.011 + ring[:, 1]) + [0, 0, 0.024]
            sweep(fit, path, np.tile([0, 0, -1.0], (len(path), 1)), [[-0.02, -0.004], [0.006, -0.003], [0.008, 0.001], [0.004, 0.006], [-0.02, 0.006]], DULL, True)
        corner = Wrap(-1, **W.CORNER)
        corner.housing(side_)
        corner.pane(0.03, 1.97, TURN, side_, columns=18, rows=5)
    # The panel between the lamps: thin slats with a slot above them.
    for y in np.linspace(lo + 0.014, hi - 0.030, 4):
        face_strip(-1, -0.350, 0.350, y, [[-0.030, -0.0030], [0.0, -0.0042], [0.002, 0.0], [0.0, 0.0030], [-0.030, 0.0030]], DULL, back=0.016)
    for x in (-0.545, 0.545, -0.358, 0.358, -0.736, 0.736):
        a = face(np.array([x, x]), np.array([lo + 0.002, hi - 0.002])) + [0, 0, 0.020]
        sweep(fit, a, np.tile([0, 0, -1.0], (2, 1)), [[-0.030, -0.005], [0.002, -0.005], [0.002, 0.005], [-0.030, 0.005]], DULL, caps=False)
    # A small blank badge, off to one side.
    block(fit, (0.060, 0.022, 0.006), face(np.array([0.285]), np.array([0.040]))[0] + [0, 0, 0.012], (0.30, 0.03, 0.025, 0.6), 0.002)
    # Rubber along the front of the hood, and louvres in its raised middle.
    xs = np.linspace(-0.690, 0.690, 25)
    for side_ in (-1, 1):
        for k in range(5):
            z = -1.420 + k * 0.052
            xs = np.linspace(0.175, 0.345, 6) * side_
            p, n = normals_of(S.top, xs, np.full(6, z), up)
            sweep(parts["Hood"], p, n, np.array([[-0.003, 0.020], [0.009, -0.014], [0.0105, -0.016], [0.007, -0.006], [-0.001, 0.022]]) * [1, side_], DULL)
    wipers(((-0.58, -0.08), (0.02, 0.50)))
    aerial(-0.98, 0.775)


def rear():
    fit = parts["Fittings"]
    face = S.face(1)
    lo, hi = W.TAIL_BAND
    mid, tall = (lo + hi) / 2, (hi - lo) / 2 - 0.008
    for side_ in (-1, 1):
        for x, w, color in ((0.668, 0.088, TAILLIGHT), (0.490, 0.082, TAILLIGHT), (0.353, 0.048, TURN), (0.254, 0.044, REVERSE)):
            face_lens(1, x * side_, mid, (w, tall), color, 0.024, 0.006, rows=5)
    # Ribs run right across it, lamps and all.
    for y in np.linspace(lo, hi, 7)[1:-1]:
        face_strip(1, -0.758, 0.758, y, [[-0.022, -0.0042], [0.0, -0.0042], [0.0025, 0.0], [0.0, 0.0042], [-0.022, 0.0042]], DULL, back=0.008, steps=19)
    face_strip(1, -0.200, 0.200, mid, [[-0.030, -tall], [0.0, -tall], [0.0, tall], [-0.030, tall]], DULL, back=0.016)
    disc(fit, face(np.array([0.0]), np.array([mid]))[0] - [0, 0, 0.010], [0, 0, 1], 0.014, 0.010, CHROME, 16, 0.002)
    number_plate(fit, 0.028)
    # The spoiler: a flat blade on two feet, bolted through the lid.
    lid = parts["Trunk"]
    xs = np.linspace(-0.672, 0.672, 21)
    z = 2.130 - 0.050 * (np.abs(xs) / 0.672) ** 2.4
    base = S.top(xs, z)
    drop = S.smooth(0.90, 1.0, np.abs(xs) / 0.672)
    path = base + np.stack([np.zeros(21), 0.055 - 0.040 * drop, np.zeros(21)], 1)
    ahead = np.tile([0, 1.0, 0], (21, 1))
    soft_sweep(lid, path, ahead, [[-0.007, -0.060], [0.002, -0.066], [0.011, -0.052], [0.016, 0.0], [0.024, 0.052], [0.021, 0.058], [0.010, 0.056], [-0.004, 0.0]], BUMPER)
    for x in (-0.44, 0.44):
        at = S.top(np.array([x]), np.array([2.115]))[0]
        block(lid, (0.050, 0.060, 0.085), at + [0, 0.026, 0], BUMPER, 0.010)
    tailpipe(0.50, -0.432, 2.330)


build_side()
build_top()
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
wheels = {"WheelAlloy": Part()}
# A flat disc cast with fifteen slanting slots, like a turbine.
build_wheel(wheels["WheelAlloy"], True, cast([0.0, 0.045, 0.060, 0.085, 0.100, 0.165, 0.1790], [0.072, 0.072, 0.064, 0.062, 0.074, 0.082, 0.078],
                                             windows_of(15, 0.160, 0.106, 0.190, 0.170, 0.006, lean=0.16), circles=(0.045, 0.060, 0.088), nuts=4, nut_ring=0.064))
finish("Demo Hill wedge_mesh.py", wheels)
