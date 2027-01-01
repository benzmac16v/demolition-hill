# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/minivan.glb: the photoreal 90s people carrier.

    blender -b -P scripts/photoreal/minivan_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import minivan_shape as V  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from late_mesh import *  # noqa: E402,F403

CLADDING = (0.100, 0.100, 0.104, 0.6)
WAIST = -0.245            # where the grey starts


def trim():
    flap_handles(DULL)
    clad_sides(WAIST, CLADDING, 0.008)
    side_moulding(WAIST + 0.006, [("WingF", -1.060, -0.979), ("Body", -0.963, 0.156), ("Body", 0.168, 0.990)], high=0.016, out=0.013, color=DULL)
    moulded_mirrors(-0.690, DULL, (0.096, 0.066))
    lo, hi = V.PANES
    for z, wide in ((0.1615, 0.0355), (1.1750, 0.0435)):
        black_post(z, wide, lo + 0.012, hi - 0.010)
    roof_rack(0.600, 0.20, 1.92, (0.30, 1.06, 1.82), (0.62, 1.50), high=0.040)


def bumpers():
    cover = V.FRONT
    bumper_cover(cover, MOULDED, [cover.slot(-0.460, 0.460, -0.322, -0.238, 0.020, 4)])
    slats(cover, -0.455, 0.455, -0.322, -0.238, 2)
    bumper_cover(V.REAR, MOULDED)
    for shape in (V.FRONT, V.REAR):
        reach = shape.length - 0.010
        along_cover(shape, shape.v_at(-0.170), -reach, reach, [[-0.003, -0.023], [0.007, -0.021], [0.011, -0.012], [0.011, 0.012], [0.007, 0.021], [-0.003, 0.023]], CLADDING, 90)
    # A scuff plate where the shopping went over the rear one.
    xs = np.linspace(-0.44, 0.44, 15)
    u = np.sign(xs) * np.array([V.REAR.u_at(abs(x)) for x in xs])
    rows = np.array([V.REAR.place(u, np.full(15, v)) for v in np.linspace(V.REAR.height - 0.115, V.REAR.height - 0.035, 6)]) + [0, 0.004, 0.001]
    ribbon(parts["RearBumper"], rows, np.tile([0, 1.0, 0.15], (6, 15, 1)), DULL, False)
    bumper_irons(2.465)


def front():
    fit = parts["Fittings"]
    face = S.face(-1)
    wide, lo, hi = V.GRILLE
    for side_ in (-1, 1):
        lamp = Wrap(-1, **V.LAMP)
        lamp.housing(side_)
        lamp.pane(0.03, 1.10, HEADLIGHT, side_, glass=True, columns=18)
        lamp.divider(1.12, side_)
        lamp.pane(1.14, 1.97, TURN, side_, columns=16)
    # An egg-crate grille in a frame that was chromed once.
    for y in np.linspace(lo, hi, 5)[1:-1]:
        face_strip(-1, -wide + 0.012, wide - 0.012, y, [[-0.022, -0.0025], [0.0, -0.0025], [0.002, 0.0], [0.0, 0.0025], [-0.022, 0.0025]], ARGENT, back=0.012)
    for x in np.linspace(-wide, wide, 20)[1:-1]:
        if abs(x + 0.168) < 0.02:
            continue  # somebody's tow ball
        a = face(np.array([x, x]), np.array([lo + 0.002, hi - 0.002])) + [0, 0, 0.014]
        sweep(fit, a, np.tile([0, 0, -1.0], (2, 1)), [[-0.022, -0.0020], [0.0, -0.0020], [0.0, 0.0020], [-0.022, 0.0020]], ARGENT, caps=False)
    ring = spaced(S.nose_openings()[0], 0.05, True)
    p = face(ring[:, 0], ring[:, 1])
    sweep(fit, p, np.tile([0, 0, -1.0], (len(p), 1)), [[-0.012, -0.007], [0.003, -0.006], [0.006, 0.0], [0.003, 0.006], [-0.012, 0.007]], CHROME, True)
    at = face(np.array([0.0]), np.array([0.036]))[0]
    disc(fit, at + [0, 0, 0.004], [0, 0.1, -1], 0.034, 0.013, CHROME, 6, 0.002)
    wipers(((-0.68, -0.06), (0.04, 0.60)))
    aerial(-1.50, 0.800)


def rear():
    fit = parts["Fittings"]
    face = S.face(1)
    for side_ in (-1, 1):
        lamp = Wrap(1, **V.TAIL)
        lamp.housing(side_)
        lamp.pane(0.06, 1.96, TAILLIGHT, side_, 0.44, 1.0, columns=20)
        lamp.pane(0.06, 1.96, TURN, side_, 0.215, 0.425, columns=20, rows=5)
        lamp.pane(0.06, 1.96, REVERSE, side_, 0.0, 0.200, columns=20, rows=5)
    number_plate(fit, 0.074, 0.006)
    # The grip above the plate, with the lock in it.
    face_strip(1, -0.245, 0.245, 0.188, [[-0.004, -0.016], [0.014, -0.014], [0.020, 0.0], [0.014, 0.014], [-0.004, 0.018]], DULL)
    disc(fit, face(np.array([0.0]), np.array([0.235]))[0] - [0, 0, 0.002], [0, 0, 1], 0.014, 0.006, CHROME, 16, 0.002)
    waist_band()
    rear_wiper(0.10)
    high_brake_lamp(0.855, 0.030)
    tailpipe(0.52, -0.435, 2.440)


build_side()
build_top()
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
wheels = {"WheelAlloy": Part()}
# Five broad flat spokes, as simple as cast wheels came.
build_wheel(wheels["WheelAlloy"], True, cast([0.0, 0.045, 0.060, 0.090, 0.150, 0.1790], [0.078, 0.078, 0.070, 0.076, 0.082, 0.080],
                                             windows_of(5, 0.158, 0.086, 0.700, 0.400, 0.014), circles=(0.045, 0.062), nut_ring=0.060))
finish("Demo Hill minivan_mesh.py", wheels)
