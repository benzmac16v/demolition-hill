# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds the photoreal 2000s sedan. Run by Blender, as sedan_mesh.py:

    blender -b -P scripts/photoreal/midsize_mesh.py -- game/assets/photoreal/midsize.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import midsize_shape as M  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from late_mesh import *  # noqa: E402,F403


def trim():
    flap_handles(DULL, MOULDED, (0.175, 0.046))
    moulded_mirrors(-0.700, MOULDED, (0.094, 0.062))
    black_post(S.DOOR_MIDDLE, 0.0315, 0.160, 0.850)


def bumpers():
    cover = M.FRONT
    fogs = [cover.slot(0.545, 0.705, -0.335, -0.245, 0.030, 5), cover.slot(-0.705, -0.545, -0.335, -0.245, 0.030, 5)]
    bumper_cover(cover, MOULDED, [cover.slot(-0.420, 0.420, -0.350, -0.225, 0.040, 6)] + fogs)
    slats(cover, -0.415, 0.415, -0.350, -0.225, 4)
    part = parts["FrontBumper"]
    for side_ in (-1, 1):
        # Fog lamps in black surrounds; the one on the right is gone.
        u = side_ * cover.u_at(0.625)
        at = cover.place(np.array([u]), np.array([cover.v_at(-0.290)]))[0]
        us = side_ * np.array([cover.u_at(x) for x in np.linspace(0.540, 0.710, 7)])
        grid = [cover.place(us, np.full(7, cover.v_at(y))) + [0, 0, 0.030] for y in (-0.338, -0.290, -0.242)]
        ribbon(part, np.array(grid), np.tile([0, 0, -1.0], (3, 7, 1)), DULL, False)
        if side_ < 0:
            seat = at + [0, 0, 0.026]
            disc(part, seat, [0, 0, -1], 0.042, 0.018, DULL, 22)
            # Never lit, so it's no lamp of its own to draw.
            disc(part, seat + [0, 0, -0.016], [0, 0, -1], 0.036, 0.004, (0.50, 0.50, 0.48, 0.6), 22, 0.007)
        else:
            disc(part, at + [0, 0, 0.029], [0, 0, -1], 0.038, 0.002, BLACK, 20)
            tube(part, [at + [0.0, 0.0, 0.030], at + [0.012, -0.020, 0.004], at + [0.010, -0.050, -0.006]], 0.0035, RUBBER, 6)
    bumper_cover(M.REAR, MOULDED)
    bumper_irons(2.455)
    # Reflectors low in the rear one.
    for side_ in (-1, 1):
        shape = M.REAR
        u = side_ * np.array([shape.u_at(x) for x in np.linspace(0.500, 0.690, 7)])
        p = shape.place(u, np.full(7, shape.v_at(-0.300)))
        sweep(parts["RearBumper"], p, np.tile([0, 0, 1.0], (7, 1)), [[-0.004, -0.018], [0.003, -0.016], [0.004, 0.0], [0.003, 0.016], [-0.004, 0.018]], RED)


def front():
    fit = parts["Fittings"]
    face = S.face(-1)
    for side_ in (-1, 1):
        lamp = Wrap(-1, **M.LAMP)
        lamp.housing(side_)
        lamp.pane(0.03, 0.30, TURN, side_, 0.0, 1.0, columns=7)
        lamp.pane(0.33, 1.40, HEADLIGHT, side_, glass=True, columns=20)
        lamp.pane(1.43, 1.97, AMBER[:3] + (0.03,), side_, columns=10)
        lamp.divider(0.315, side_, 0.003)
        lamp.divider(1.415, side_, 0.003)
    # A winged mouth: fine mesh behind three body-deep blades and a bright bow.
    at = lambda t, s: np.stack([(np.array(M.GRILLE[0])[0] * (1 - t) + np.array(M.GRILLE[3])[0] * t) * -s, 0.106 * t], -1)
    for t in (0.20, 0.44, 0.68):
        xs = np.linspace(-1, 1, 15)
        q = at(np.full(15, t), xs * 0.965)
        p = face(q[:, 0], q[:, 1]) + [0, 0, 0.014]
        sweep(fit, p, np.tile([0, 0, -1.0], (15, 1)), [[-0.026, -0.001], [0.0, -0.0055], [0.004, 0.0], [0.0, 0.0055], [-0.026, 0.007]], DULL, caps=False)
    for x in np.linspace(-0.25, 0.25, 11):
        a = face(np.array([x, x]), np.array([0.008 + max(0.0, abs(x) - 0.20), 0.100])) + [0, 0, 0.036]
        sweep(fit, a, np.tile([0, 0, -1.0], (2, 1)), [[-0.006, -0.002], [0.0, -0.002], [0.0, 0.002], [-0.006, 0.002]], DULL, caps=False)
    xs = np.linspace(-0.348, 0.348, 21)
    p = face(xs, np.full(21, 0.102)) + [0, 0, 0.001]
    sweep(fit, p, np.tile([0, 0, -1.0], (21, 1)), [[-0.014, -0.013], [0.004, -0.013], [0.010, -0.006], [0.010, 0.004], [0.004, 0.010], [-0.014, 0.010]], CHROME)
    badge = face(np.array([0.0]), np.array([0.066]))[0]
    disc(fit, badge + [0, 0, 0.006], [0, 0.1, -1], 0.036, 0.016, CHROME, 6, 0.003)
    disc(fit, badge + [0, 0, -0.008], [0, 0.1, -1], 0.026, 0.005, (0.03, 0.03, 0.035, 0.6), 6, 0.002)
    wipers(((-0.58, -0.06), (0.02, 0.54)))
    # Washer jets, and what's left of the aerial on the roof.
    for x in (-0.26, 0.26):
        q = S.top(np.array([x]), np.array([S.HOOD_BACK - 0.085]))[0]
        block(parts["Hood"], (0.024, 0.008, 0.016), q + [0, 0.002, 0], DULL, 0.003)
    top = S.roof(np.array([0.0]), np.array([0.900]))[0]
    tube(parts["Cabin"], [top, top + [0, 0.018, 0.013], top + [0, 0.045, 0.034]], 0.0045, DULL, 7)
    block(parts["Cabin"], (0.034, 0.018, 0.060), top + [0, 0.006, 0], DULL, 0.006)


def rear():
    fit = parts["Fittings"]
    face = S.face(1)
    for side_ in (-1, 1):
        lamp = Wrap(1, **M.TAIL)
        lamp.housing(side_)
        lamp.pane(0.03, 1.97, TAILLIGHT, side_, 0.52, 1.0, columns=26, rows=6)
        lamp.pane(0.03, 0.55, REVERSE, side_, 0.27, 0.50, columns=9, rows=4)
        lamp.pane(0.58, 1.97, TURN, side_, 0.27, 0.50, columns=20, rows=4)
        lamp.pane(0.03, 1.97, TAILLIGHT, side_, 0.0, 0.25, columns=24, rows=4)
    number_plate(fit, 0.112, 0.006)
    # The painted brow over the plate, where the handle is.
    xs = np.linspace(-0.300, 0.300, 15)
    p = face(xs, np.full(15, 0.236))
    sweep(fit, p, np.tile([0, 0, 1.0], (15, 1)), [[-0.006, -0.018], [0.014, -0.014], [0.019, -0.004], [0.014, 0.010], [-0.006, 0.018]], CHROME)
    disc(fit, face(np.array([0.0]), np.array([0.276]))[0] - [0, 0, 0.001], [0, 0.2, 1], 0.026, 0.006, CHROME, 6, 0.002)
    for start, strokes in ((-0.480, [0.021, 0.014, 0.014, 0.021, 0.014]), (0.400, [0.018, 0.018, 0.018])):
        for i, tall in enumerate(strokes):
            block(fit, (0.009, tall, 0.004), face(np.array([start + i * 0.018]), np.array([0.256 + tall / 2]))[0], CHROME, 0.002)
    high_brake_lamp(0.250)
    tailpipe(0.52, -0.440, 2.445, 0.027)


build_side()
build_top()
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
wheels = {"WheelAlloy": Part()}
# Five broad spokes that open out towards the rim.
build_wheel(wheels["WheelAlloy"], True, cast([0.0, 0.040, 0.058, 0.090, 0.130, 0.168, 0.1790], [0.070, 0.070, 0.066, 0.078, 0.086, 0.088, 0.082],
                                              windows_of(5, 0.163, 0.072, 0.960, 0.600, 0.018)))
finish("Demo Hill midsize_mesh.py", wheels)
