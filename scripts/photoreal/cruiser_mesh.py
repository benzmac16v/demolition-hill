# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds the photoreal big 90s sedan. Run by Blender, as sedan_mesh.py:

    blender -b -P scripts/photoreal/cruiser_mesh.py -- game/assets/photoreal/cruiser.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cruiser_shape as C  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from late_mesh import *  # noqa: E402,F403


def trim():
    flap_handles(DULL)
    gap = S.rear_door_gap()[::-1]
    seam = float(np.interp(-0.130, gap[:, 1], gap[:, 0]))
    side_moulding(-0.130, [("Body", -1.034, 0.206), ("Body", 0.222, seam - 0.008)], high=0.027, out=0.013, color=DULL, bright=True)
    moulded_mirrors(-0.690, DULL, (0.090, 0.056))
    black_post(S.DOOR_MIDDLE, 0.0315, 0.135, 0.850)


def bumpers():
    cover = C.FRONT
    bumper_cover(cover, MOULDED, [cover.slot(-0.470, 0.470, -0.345, -0.265, 0.026, 5)])
    slats(cover, -0.465, 0.465, -0.345, -0.265, 2)
    bumper_cover(C.REAR, MOULDED)
    for shape in (C.FRONT, C.REAR):
        reach = shape.length - 0.010
        along_cover(shape, shape.v_at(-0.168), -reach, reach, [[-0.003, -0.026], [0.006, -0.024], [0.011, -0.014], [0.011, 0.014], [0.006, 0.024], [-0.003, 0.026]], DULL, 90)
        along_cover(shape, shape.v_at(-0.168), -reach, reach, [[0.008, -0.0045], [0.0135, -0.003], [0.0135, 0.003], [0.008, 0.0045]], CHROME, 90)
    bumper_irons(2.712)


def front():
    fit = parts["Fittings"]
    face = S.face(-1)
    for side_ in (-1, 1):
        lamp = Wrap(-1, **C.LAMP)
        lamp.housing(side_)
        lamp.pane(0.03, 1.02, HEADLIGHT, side_, glass=True, columns=18)
        lamp.pane(1.06, 1.97, TURN, side_, columns=16)
        lamp.divider(1.04, side_)
    # A shallow mouth of thin bright bars in a chromed frame.
    wide, low, high = C.GRILLE
    for k, y in enumerate(np.linspace(low + 0.014, high - 0.014, 5)):
        reach = wide - 0.012 - 0.012 * (1 - k / 4)
        runs = ((-reach, 0.110), (0.205, reach)) if k == 3 else ((-reach, reach),)
        for x0, x1 in runs:
            xs = np.linspace(x0, x1, 13)
            p = face(xs, np.full(13, y)) + [0, 0, 0.010]
            sweep(fit, p, np.tile([0, 0, -1.0], (13, 1)), [[-0.022, -0.003], [0.0, -0.0045], [0.003, 0.0], [0.0, 0.0045], [-0.022, 0.003]], CHROME, caps=False)
    for x in (-0.17, 0.0, 0.17):
        a = face(np.array([x, x]), np.array([low + 0.004, high - 0.004])) + [0, 0, 0.034]
        sweep(fit, a, np.tile([0, 0, -1.0], (2, 1)), [[-0.010, -0.003], [0.0, -0.003], [0.0, 0.003], [-0.010, 0.003]], DULL, caps=False)
    ring = spaced(S.rounded([[-wide + 0.020, low], [wide - 0.020, low], [wide, high], [-wide, high]], 0.030, 5), 0.04, True)
    p = face(ring[:, 0], ring[:, 1])
    sweep(fit, p, np.tile([0, 0, -1.0], (len(p), 1)), [[-0.016, -0.006], [0.003, -0.008], [0.009, -0.003], [0.008, 0.004], [-0.016, 0.006]], CHROME, True)
    at = face(np.array([0.0]), np.array([0.100]))[0]
    disc(fit, at + [0, 0, 0.003], [0, 0.35, -1], 0.024, 0.008, CHROME, 6, 0.002)
    wipers(((-0.62, -0.08), (0.02, 0.56)))
    aerial(-1.30, 0.815)
    # Some had a spotlight on the pillar: its bracket and a plugged hole are left.
    z = -0.735
    at = S.cab_side(np.array([z]), np.array([S.cab_y(0.10)]))[0] * [-1, 1, 1]
    block(fit, (0.016, 0.040, 0.034), at + [-0.006, 0, 0], STEEL, 0.003)
    tube(fit, [at + [-0.010, 0.0, 0.0], at + [-0.040, 0.022, -0.030]], 0.009, CHROME, 8)


def rear():
    fit = parts["Fittings"]
    face = S.face(1)
    for side_ in (-1, 1):
        lamp = Wrap(1, **C.TAIL)
        lamp.housing(side_)
        lamp.pane(0.03, 1.97, TAILLIGHT, side_, 0.40, 1.0, columns=24, rows=6)
        lamp.pane(0.03, 0.48, REVERSE, side_, 0.0, 0.38, columns=8, rows=5)
        lamp.pane(0.51, 1.97, TURN, side_, 0.0, 0.38, columns=20, rows=5)
    # The band between them is only a reflector: red plastic in rounded ribs,
    # with a chrome edge. It's no lamp, so it stays when those are smashed.
    wide, low, high = C.BAND
    tall = (high - low) / 4
    for i in range(4):
        rib = [[-0.012, -tall * 0.5], [-0.004, -tall * 0.5], [-0.001, -tall * 0.25], [0.0, 0.0], [-0.001, tall * 0.25], [-0.004, tall * 0.5], [-0.012, tall * 0.5]]
        face_strip(1, -wide, wide, low + tall * (i + 0.5), rib, RED, steps=23)
    for y in (low, high):
        face_strip(1, -wide, wide, y, [[-0.010, -0.0035], [0.003, -0.0035], [0.005, 0.0], [0.003, 0.0035], [-0.010, 0.0035]], CHROME, steps=23)
    number_plate(fit, 0.020, 0.006)
    disc(fit, face(np.array([0.0]), np.array([0.206]))[0] - [0, 0, 0.002], [0, 0.2, 1], 0.015, 0.006, CHROME, 16, 0.002)
    for i, tall in enumerate([0.020, 0.014, 0.014, 0.020, 0.014, 0.014, 0.014]):
        block(fit, (0.009, tall, 0.004), face(np.array([0.370 + i * 0.017]), np.array([0.196 + tall / 2]))[0], CHROME, 0.002)
    high_brake_lamp(0.220)
    for x in (-0.52, 0.52):
        tailpipe(x, -0.450, 2.690, 0.027)


build_side()
build_top()
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
wheels = {"WheelPlastic": Part()}
# A plastic cover with a ring of sixteen slots round a broad plain middle.
build_wheel(wheels["WheelPlastic"], True, cast([0.0, 0.050, 0.064, 0.105, 0.118, 0.165, 0.1790], [0.100, 0.099, 0.091, 0.092, 0.083, 0.086, 0.094],
                                               windows_of(16, 0.160, 0.124, 0.215, 0.185, 0.008), color=RIM_STEEL, circles=(0.050, 0.064, 0.108), nuts=0, cap=0.034))
finish("Demo Hill cruiser_mesh.py", wheels)
