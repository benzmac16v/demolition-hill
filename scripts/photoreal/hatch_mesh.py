# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds the photoreal hatchback. Run by Blender, as sedan_mesh.py:

    blender -b -P scripts/photoreal/hatch_mesh.py -- game/assets/photoreal/hatch.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hatch_shape as H  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from car_mesh import *  # noqa: E402,F403
from chrome_mesh import *  # noqa: E402,F403


def trim():
    handles()
    side_strip(-0.120, [("WingF", -0.805, S.DOOR_FRONT - 0.007), ("Body", S.DOOR_FRONT + 0.007, 0.482), ("WingR", 0.497, 0.800)], 0.013)
    side_lamp("WingF", -1.790, 0.030, (0.046, 0.090), AMBER, 0.008)
    side_lamp("WingR", 1.820, -0.060, (0.040, 0.085), RED, 0.008)
    # Three slots behind the quarter window that let the stale air out.
    for z in (1.315, 1.345, 1.375):
        fs = np.linspace(0.26, 0.56, 7)
        p, n = outline_on(S.cab_side, np.stack([z - 0.25 * (fs - 0.26), S.cab_y(fs)], 1), right)
        sweep(half["Cabin"], p, n, [[-0.003, -0.008], [0.003, -0.008], [0.008, 0.005], [0.006, 0.008], [-0.003, 0.008]], DULL)
    load_floor(0.75, 1.840, -0.055, 0.68)
    # The tailgate's hinges, at the back of the roof.
    for side_ in (-1, 1):
        at, n = normals_of(S.roof, np.array([0.38 * side_]), np.array([1.262]), up)
        block(parts["Cabin"], (0.070, 0.012, 0.050), at[0], PAINT, 0.004)


def bumpers():
    # A thin chromed blade, its corners capped with rubber.
    section = [[-0.050, 0.054], [0.004, 0.060], [0.018, 0.052], [0.023, 0.024], [0.016, 0.0], [0.023, -0.026], [0.017, -0.052], [0.002, -0.060], [-0.045, -0.054], [-0.012, -0.03], [-0.012, 0.03]]
    for end, inset in ((-1, 0.060), (1, 0.060)):
        bumper(end, 2.000, 0.798, 0.230, -0.240, section, strip=0.0, guards=(0.330,), guard_high=0.150, filler=inset)
        part = parts["FrontBumper" if end < 0 else "RearBumper"]
        p, n = bumper_path(end, 2.000, 0.798, 0.230)
        p = p + [0, -0.240, 0]
        corner = np.array([[-0.035, 0.068], [0.018, 0.068], [0.030, 0.056], [0.034, 0.0], [0.030, -0.056], [0.018, -0.068], [-0.035, -0.068]])
        corner = corner * [1, 1 if np.cross(np.gradient(p, axis=0)[10], n[10])[1] > 0 else -1]
        for side_ in (-1, 1):
            here = np.flatnonzero(p[:, 0] * side_ > 0.655)
            soft_sweep(part, p[here], n[here], corner, DULL)
    # Turn lamps hang under the front one, white ones under the rear.
    for end in (-1, 1):
        part = parts["FrontBumper" if end < 0 else "RearBumper"]
        for side_ in (-1, 1):
            at = np.array([0.480 * side_, -0.332, end * 1.975])
            block(part, (0.150, 0.060, 0.045), at, DULL, 0.008)
            (parts["FrontBumperLamps"] if end < 0 else parts["Lamps"]).add(*plain_lens(at + [0, 0, end * 0.024], (0.064, 0.021), end), TURN if end < 0 else REVERSE, PLAIN_LENS)


def front():
    wide, low, high = H.NOSE
    x, y = H.LAMP
    fit = parts["Fittings"]
    for side_ in (-1, 1):
        square_lamp(side_, x, y, (0.438, wide - 0.008, low + 0.006, high - 0.006), (0.090, 0.064))
    # A black face of level slots, one blade cracked and hanging.
    xs = np.linspace(-0.430, 0.430, 23)
    for k, h in enumerate(np.linspace(low + 0.018, high - 0.018, 7)):
        for a, b in (((0, 15), (16, 23)) if k == 2 else ((0, 23),)):
            line = xs[a:b]
            sag = -0.014 * (line - line[0]) / 0.3 * (1.0 if a else 0.0)
            p = S.face(-1)(line, np.full(len(line), h) + sag) + [0, 0, 0.010]
            sweep(fit, p, np.tile([0, 0, -1.0], (len(line), 1)), [[-0.026, 0.005], [0.0, -0.0055], [0.003, -0.004], [0.002, 0.001], [-0.024, 0.009]], DULL, caps=False)
    for x in (-0.285, -0.143, 0.0, 0.143, 0.285):
        bar(-1, x, x, low + 0.006, high - 0.006, [[-0.012, -0.004], [0.0, -0.004], [0.0, 0.004], [-0.012, 0.004]], DULL, back=0.030, steps=3)
    radiator(fit, 0.42)
    # A thin bright line round the whole face.
    ring = S.rounded([[-wide, low], [wide, low], [wide, high], [-wide, high]], 0.018, 4)
    p = S.face(-1)(*spaced(ring, 0.05, True).T)
    sweep(fit, p, np.tile([0, 0, -1.0], (len(p), 1)), [[-0.010, -0.005], [0.003, -0.005], [0.006, 0.0], [0.003, 0.005], [-0.010, 0.005]], CHROME, True)
    # Its badge, off to one side: a plain bar.
    block(fit, (0.085, 0.020, 0.008), S.face(-1)(np.array([-0.345]), np.array([0.072]))[0] + [0, 0, -0.002], CHROME, 0.003)
    wipers(((-0.50, -0.06), (0.02, 0.45)))
    aerial(-0.92, 0.690)


def rear():
    x0, x1, y0, y1 = H.TAIL
    fit = parts["Fittings"]
    for side_ in (-1, 1):
        # Amber outside, two reds, each with a rib through it.
        for a, b, color in ((x0, 0.500, TAILLIGHT), (0.500, 0.625, TAILLIGHT), (0.625, x1, TURN)):
            lens(1, side_, (a + b) / 2, (y0 + y1) / 2, ((b - a) / 2 - 0.004, (y1 - y0) / 2 - 0.006), color, 0.005, 0.014)
        for x in (0.500, 0.625):
            bar(1, x * side_, x * side_, y0 + 0.004, y1 - 0.004, [[-0.025, -0.0035], [0.006, -0.003], [0.008, 0.0], [0.006, 0.003], [-0.025, 0.0035]], back=0.0, steps=3)
        ring = spaced(S.rounded([[x0, y0], [x1, y0], [x1, y1], [x0, y1]], 0.018, 4), 0.05, True)
        p = S.face(1)(ring[:, 0] * side_, ring[:, 1])
        sweep(fit, p, np.tile([0, 0, 1.0], (len(p), 1)), [[-0.010, -0.004], [0.003, -0.004], [0.006, 0.0], [0.003, 0.004], [-0.010, 0.004]], CHROME, True)
    number_plate(fit, S.face(1)(np.array([0.0]), np.array([0.052]))[0] + [0, 0, 0.012])
    # The lamp over the plate, and the gate's push button.
    block(fit, (0.120, 0.022, 0.030), S.face(1)(np.array([0.0]), np.array([0.158]))[0], DULL, 0.006)
    disc(fit, S.face(1)(np.array([0.0]), np.array([0.212]))[0] - [0, 0, 0.002], [0, 0, 1], 0.016, 0.012, CHROME, 16, 0.003)
    for i, tall in enumerate([0.022, 0.015, 0.015, 0.022, 0.015]):
        block(fit, (0.008, tall, 0.005), S.face(1)(np.array([-0.340 - i * 0.016]), np.array([0.212 + tall / 2]))[0], CHROME, 0.002)
    tailpipe(0.42, -0.425, 1.990, 0.022)


build_side()
build_top()
cowl(((S.U_END, 1),))
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
build_mirror(-0.42)
wheels = {"WheelCap": Part()}
build_wheel(wheels["WheelCap"], False)
dish_cap(wheels["WheelCap"], 0.068)
finish("Demo Hill hatch_mesh.py", wheels)
