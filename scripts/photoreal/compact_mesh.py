# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/compact.glb: the photoreal 90s two-door.

    blender -b -P scripts/photoreal/compact_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import compact_shape as C  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from late_mesh import *  # noqa: E402,F403


def trim():
    flap_handles(DULL)
    side_moulding(-0.120, [("WingF", -0.945, -0.898), ("Body", -0.882, 0.446), ("WingR", 0.462, 0.945)], high=0.019, out=0.011, color=DULL)
    moulded_mirrors(-0.610, DULL, (0.086, 0.054))


def bumpers():
    cover = C.FRONT
    bumper_cover(cover, MOULDED, [cover.slot(-0.400, 0.400, -0.300, -0.190, 0.030, 5), cover.slot(0.500, 0.640, -0.285, -0.215, 0.020, 4), cover.slot(-0.640, -0.500, -0.285, -0.215, 0.020, 4)])
    slats(cover, -0.395, 0.395, -0.300, -0.190, 3)
    # Blanks where a dearer model has fog lamps.
    for side_ in (-1, 1):
        u = side_ * np.array([cover.u_at(x) for x in np.linspace(0.497, 0.643, 7)])
        grid = [cover.place(u, np.full(7, cover.v_at(y))) + [0, 0, 0.012] for y in (-0.288, -0.250, -0.212)]
        ribbon(parts["FrontBumper"], np.array(grid), np.tile([0, 0, -1.0], (3, 7, 1)), DULL, False)
        for y in (-0.266, -0.250, -0.234):
            sweep(parts["FrontBumper"], cover.place(u[1:-1], np.full(5, cover.v_at(y))) + [0, 0, 0.011], np.tile([0, 0, -1.0], (5, 1)), [[-0.002, -0.004], [0.003, -0.003], [0.003, 0.003], [-0.002, 0.004]], DULL)
    bumper_cover(C.REAR, MOULDED)
    for shape in (C.FRONT, C.REAR):
        reach = shape.length - 0.010
        along_cover(shape, shape.v_at(-0.145), -reach, reach, [[-0.003, -0.017], [0.006, -0.015], [0.009, -0.008], [0.009, 0.008], [0.006, 0.015], [-0.003, 0.017]], DULL, 90)
    bumper_irons(2.285)


def front():
    fit = parts["Fittings"]
    face = S.face(-1)
    for side_ in (-1, 1):
        lamp = Wrap(-1, **C.LAMP)
        lamp.housing(side_)
        lamp.pane(0.03, 1.18, HEADLIGHT, side_, glass=True, columns=18)
        lamp.pane(1.22, 1.97, TURN, side_, columns=14)
        lamp.divider(1.20, side_)
        for y in (0.030, 0.044):
            face_strip(-1, 0.052 * side_, 0.360 * side_, y, [[-0.020, -0.0022], [0.0, -0.0022], [0.0, 0.0022], [-0.020, 0.0022]], DULL, back=0.016, steps=7)
    # A six-sided badge with nothing on it.
    at = face(np.array([0.0]), np.array([0.037]))[0]
    disc(fit, at + [0, 0, 0.004], [0, 0.1, -1], 0.033, 0.010, CHROME, 6, 0.002)
    disc(fit, at - [0, 0, 0.003], [0, 0.1, -1], 0.024, 0.005, (0.03, 0.05, 0.16, 0.6), 6, 0.002)
    wipers(((-0.56, -0.08), (0.02, 0.48)))
    aerial(-1.14, 0.720)


def rear():
    fit = parts["Fittings"]
    face = S.face(1)
    for side_ in (-1, 1):
        lamp = Wrap(1, **C.TAIL)
        lamp.housing(side_)
        lamp.pane(0.03, 1.97, TAILLIGHT, side_, 0.46, 1.0, columns=24, rows=6)
        lamp.pane(0.03, 0.46, REVERSE, side_, 0.0, 0.44, columns=8, rows=5)
        lamp.pane(0.49, 1.97, TURN, side_, 0.0, 0.44, columns=20, rows=5)
    number_plate(fit, 0.080, 0.006)
    disc(fit, face(np.array([0.0]), np.array([0.196]))[0] - [0, 0, 0.002], [0, 0.1, 1], 0.014, 0.006, CHROME, 16, 0.002)
    for i, tall in enumerate([0.018, 0.012, 0.012, 0.018, 0.012]):
        block(fit, (0.009, tall, 0.004), face(np.array([0.290 + i * 0.016]), np.array([0.196 + tall / 2]))[0], CHROME, 0.002)
    high_brake_lamp(0.215)
    tailpipe(0.48, -0.435, 2.270)


build_side()
build_top()
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
wheels = {"WheelPlastic": Part()}
# A domed plastic cover with seven softly rounded windows.
build_wheel(wheels["WheelPlastic"], True, cast([0.0, 0.045, 0.070, 0.110, 0.150, 0.1790], [0.104, 0.103, 0.100, 0.096, 0.093, 0.095],
                                               windows_of(7, 0.158, 0.092, 0.480, 0.420, 0.016, lean=0.05), color=RIM_STEEL, circles=(0.046, 0.070), nuts=0, cap=0.028))
finish("Demo Hill compact_mesh.py", wheels)
