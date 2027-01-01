# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/econobox.glb: the photoreal 80s family car.

    blender -b -P scripts/photoreal/econobox_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import econobox_shape as E  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from late_mesh import *  # noqa: E402,F403

BUMPER = (0.170, 0.170, 0.172, 0.6)


def trim():
    flap_handles(CHROME, CHROME, (0.150, 0.044))
    side_moulding(-0.226, [("WingF", -1.872, -1.640), ("Body", -0.884, 0.177), ("Body", 0.189, 0.846), ("WingR", 1.640, 1.872)], high=0.022, out=0.012, bright=True)
    moulded_mirrors(-0.655, DULL, (0.082, 0.050))
    # The post between the doors is blacked out.
    black_post(S.DOOR_MIDDLE, 0.0315, 0.125, 0.860)
    # A name in chrome strokes on the front wing, that says nothing.
    for i, tall in enumerate([0.024, 0.016, 0.016, 0.024, 0.016]):
        at, n = outline_on(S.side, np.array([[-0.985 + i * 0.016, 0.100 + tall / 2]]), right)
        block(half["WingF"], (0.005, tall, 0.009), at[0], CHROME, 0.002)


def bumpers():
    for shape in (E.FRONT, E.REAR):
        bumper_cover(shape, BUMPER)
        v = shape.v_at(-0.226)
        long = shape.length - 0.012
        along_cover(shape, v, -long, long, [[-0.004, -0.024], [0.005, -0.024], [0.009, -0.016], [0.009, 0.016], [0.005, 0.024], [-0.004, 0.024]], RUBBER, 90)
        along_cover(shape, v, -long, long, [[0.006, -0.0045], [0.0115, -0.003], [0.0115, 0.003], [0.006, 0.0045]], CHROME, 90)
    bumper_irons(2.262, (-0.235, -0.235))
    # A rubber lip along the bottom of the valance under the front one.
    xs = np.linspace(-0.700, 0.700, 21)
    p = S.face(-1)(xs, np.full(21, -0.352)) + [0, 0, 0.004]
    sweep(parts["Fittings"], p, np.tile([0, 0, -1.0], (21, 1)), [[-0.040, -0.058], [-0.030, -0.060], [0.004, 0.0], [0.004, 0.012], [-0.010, 0.016]], DULL)


def front():
    fit = parts["Fittings"]
    face = S.face(-1)
    lo, hi = E.FACE
    for side_ in (-1, 1):
        x, y = E.LAMP[0] * side_, E.LAMP[1]
        face_lens(-1, x, y, (0.130, 0.071), HEADLIGHT, 0.034, 0.012, glass=True)
        # Its surround, silver once: a funnel, and a thin bright edge.
        ring = lambda w, h: S.rounded([[-w, -h], [w, -h], [w, h], [-w, h]], 0.012, 3)
        near, far = ring(0.147, 0.083), ring(0.131, 0.072)
        a = face(x + near[:, 0], y + near[:, 1]) + [0, 0, 0.006]
        b = face(x + far[:, 0], y + far[:, 1]) + [0, 0, 0.034]
        inward = np.stack([-near[:, 0], -near[:, 1] * 2, np.full(len(near), -0.10)], 1)
        ribbon(fit, np.array([a, b]), np.array([inward, inward]), ARGENT)
        sweep(fit, a, np.tile([0, 0, -1.0], (len(a), 1)), [[-0.006, -0.003], [0.002, -0.003], [0.003, 0.0], [0.002, 0.003], [-0.006, 0.003]], CHROME, True)
        corner = Wrap(-1, **E.CORNER)
        corner.housing(side_)
        corner.pane(0.04, 1.97, TURN, side_, columns=18)
    # A louvred grille: broad blades tipped down, three thin posts behind them.
    for k, y in enumerate(np.linspace(lo + 0.017, hi - 0.014, 6)):
        broken = k == 2
        for x0, x1 in (((-0.405, 0.120), (0.190, 0.405)) if broken else ((-0.405, 0.405),)):
            xs = np.linspace(x0, x1, 11)
            sag = np.where(broken & (x0 > 0), -0.016 * (1 - (xs - x0) / (x1 - x0)), 0.0)
            p = face(xs, np.full(11, y) + sag) + [0, 0, 0.012]
            sweep(fit, p, np.tile([0, 0, -1.0], (11, 1)), [[-0.030, 0.008], [0.001, -0.0075], [0.0035, -0.006], [-0.026, 0.0105]], ARGENT, caps=False)
    for x in (-0.20, 0.0, 0.20):
        a = face(np.array([x, x]), np.array([lo + 0.004, hi - 0.004])) + [0, 0, 0.038]
        sweep(fit, a, np.tile([0, 0, -1.0], (2, 1)), [[-0.012, -0.003], [0.0, -0.003], [0.0, 0.003], [-0.012, 0.003]], DULL, caps=False)
    back = float(face(np.array([0.0]), np.array([0.0]))[0, 2]) + 0.100
    for x in np.linspace(-0.36, 0.36, 21):
        block(fit, (0.010, 0.150, 0.012), np.array([x, 0.014, back]), (0.050, 0.047, 0.043, 0.6), 0.002)
    for y in (lo, hi):
        face_strip(-1, -0.712, 0.712, y, [[-0.010, -0.0035], [0.003, -0.0035], [0.0045, 0.0], [0.003, 0.0035], [-0.010, 0.0035]], CHROME, steps=17)
    block(fit, (0.110, 0.020, 0.008), face(np.array([0.0]), np.array([0.138]))[0], CHROME, 0.003)
    wipers(((-0.56, -0.08), (0.02, 0.50)))
    aerial(-1.10, 0.742)


def rear():
    fit = parts["Fittings"]
    face = S.face(1)
    for side_ in (-1, 1):
        # Brake lamp over turn lamp, then the white one inboard.
        for x, w, y, h, color in ((0.648, 0.110, 0.145, 0.045, TAILLIGHT), (0.648, 0.110, 0.055, 0.036, TURN), (0.440, 0.084, 0.145, 0.045, TAILLIGHT), (0.440, 0.084, 0.055, 0.036, REVERSE)):
            face_lens(1, x * side_, y, (w, h), color)
        for x in (0.531,):
            a = face(np.array([x * side_] * 2), np.array([0.016, 0.196])) - [0, 0, 0.006]
            sweep(fit, a, np.tile([0, 0, 1.0], (2, 1)), [[-0.02, -0.005], [0.004, -0.005], [0.006, 0.0], [0.004, 0.005], [-0.02, 0.005]], DULL)
        face_strip(1, 0.350 * side_, 0.766 * side_, 0.0945, [[-0.02, -0.0045], [0.003, -0.0045], [0.005, 0.0], [0.003, 0.0045], [-0.02, 0.0045]], DULL, back=0.006)
        ring = S.rounded([[0.345, 0.012], [0.770, 0.012], [0.770, 0.200], [0.345, 0.200]], 0.016, 4)
        p = face(ring[:, 0] * side_, ring[:, 1])
        sweep(fit, p, np.tile([0, 0, 1.0], (len(p), 1)), [[-0.010, -0.006], [0.003, -0.006], [0.005, 0.0], [0.003, 0.006], [-0.010, 0.006]], DULL, True)
    number_plate(fit, 0.092)
    disc(fit, face(np.array([0.0]), np.array([0.222]))[0] - [0, 0, 0.002], [0, 0, 1], 0.014, 0.008, CHROME, 16, 0.002)
    for i, tall in enumerate([0.020, 0.013, 0.013, 0.020, 0.013, 0.013]):
        block(fit, (0.008, tall, 0.005), face(np.array([0.560 + i * 0.015]), np.array([0.220 + tall / 2]))[0], CHROME, 0.002)
    high_brake_lamp(0.165)
    tailpipe(0.50, -0.440, 2.240)


build_side()
build_top()
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
wheels = {"WheelPlastic": Part()}
# A pressed plastic cover: shallow, a ring of ten slots, a plain middle.
build_wheel(wheels["WheelPlastic"], True, cast([0.0, 0.040, 0.052, 0.092, 0.105, 0.165, 0.1790], [0.098, 0.098, 0.092, 0.090, 0.082, 0.086, 0.094],
                                               windows_of(10, 0.158, 0.116, 0.330, 0.290, 0.010), color=RIM_STEEL, circles=(0.046, 0.056, 0.094), nuts=0, cap=0.030))
finish("Demo Hill econobox_mesh.py", wheels)
