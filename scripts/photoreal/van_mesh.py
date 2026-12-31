# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/van.glb: the photoreal trial's panel van.

    blender -b -P scripts/photoreal/van_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import van_shape as V  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from car_mesh import *  # noqa: E402,F403

DULL = (0.030, 0.030, 0.031, 0.6)
WHITE = (0.33, 0.315, 0.28, 0.6)      # bumpers, painted with whatever was left over
IRON = (0.10, 0.052, 0.030, 0.6)


def trim():
    handles()
    markers((-2.30, 0.080), (2.36, 0.060))
    # The post between the vent and the window that winds down.
    lo, hi = S.cab_y(0.105), S.cab_y(0.830)
    p, n = outline_on(S.cab_side, np.array([[-1.115, lo], [-1.095, (lo + hi) / 2], [-1.075, hi]]), right)
    sweep(half["Cabin"], p - n * 0.012, n, [[-0.010, -0.008], [0.010, -0.008], [0.013, 0.0], [0.010, 0.008], [-0.010, 0.008]], CHROME)
    # Rail of the side door, and three vents nobody asked for.
    for i in range(3):
        p, n = outline_on(S.cab_side, np.array([[2.36, S.cab_y(0.74 + 0.045 * i)], [2.445, S.cab_y(0.74 + 0.045 * i)]]), right)
        sweep(half["Cabin"], p, n, [[-0.002, -0.010], [0.009, 0.002], [0.007, 0.007], [-0.002, 0.009]], PAINT)


def bumpers():
    h = 0.080
    # A plain channel of thick steel, [out, up].
    section = [[-0.060, h - 0.004], [-0.004, h], [0.014, h - 0.004], [0.022, h - 0.014], [0.022, -h + 0.014], [0.014, -h + 0.004], [-0.004, -h], [-0.060, -h + 0.004], [-0.060, -h + 0.010], [0.008, -h + 0.012], [0.012, 0.0], [0.008, h - 0.012], [-0.060, h - 0.010]]
    for end, name, reach in ((-1, "FrontBumper", 2.655), (1, "RearBumper", 2.660)):
        part = parts[name]
        p, n = bumper_path(end, reach, 0.965, 0.14)
        p = p + [0, -0.250, 0]
        sec = np.array(section) * [1, 1 if np.cross(np.gradient(p, axis=0)[10], n[10])[1] > 0 else -1]
        soft_sweep(part, p, n, sec, WHITE)
        for side_ in (-1, 1):
            for bx in (0.24, 0.58):
                disc(part, np.array([bx * side_, -0.235, end * (reach - 0.030 * (bx / 0.965) ** 2 + 0.019)]), [0, 0, end], 0.012, 0.007, STEEL, 12, 0.004)
            at = np.array([0.50 * side_, -0.270, 0.0])
            tube(part, [at + [0, 0, end * 2.40], at + [0, 0, end * (reach - 0.02)]], 0.020, IRON, 8)
            if end < 0:
                at = np.array([0.735 * side_, -0.245, -(reach - 0.030 * (0.735 / 0.965) ** 2 + 0.022)])
                block(part, (0.150, 0.062, 0.016), at, DULL, 0.006)
                parts["FrontBumperLamps"].add(*plain_lens(at + [0, 0, -0.009], (0.064, 0.022), -1), TURN, PLAIN_LENS)
    # Rear step, with the pattern worn off it.
    block(parts["RearBumper"], (0.80, 0.012, 0.120), np.array([0.0, -0.166, 2.610]), STEEL, 0.004)
    at = S.face(1)(np.array([-0.36]), np.array([0.020]))[0]
    block(parts["Fittings"], (0.31, 0.155, 0.006), at + [0, 0, 0.006], (0.42, 0.42, 0.39, 0.6), 0.002)


def front():
    fit = parts["Fittings"]
    face = S.face(-1)
    for side_ in (-1, 1):
        round_lamp(side_, V.LAMP, V.LAMP_RADIUS, (-0.066, 0.150))
    # Behind the slots: the radiator, brown with dead insects and rust.
    back = float(face(np.array([0.0]), np.array([0.03]))[0, 2]) + 0.050
    for x in np.linspace(-0.44, 0.44, 23):
        block(fit, (0.012, 0.170, 0.012), np.array([x, 0.036, back]), (0.050, 0.047, 0.043, 0.6), 0.002)
    # A round badge with nothing on it, and rubber stops for the hood.
    at = face(np.array([0.0]), np.array([0.158]))[0]
    disc(fit, at + [0, 0, 0.002], [0, 0.05, -1], 0.030, 0.007, CHROME, 24, 0.003)
    disc(fit, at - [0, 0, 0.004], [0, 0.05, -1], 0.022, 0.004, (0.28, 0.030, 0.022, 0.6), 24, 0.002)
    wipers(((-0.70, -0.08), (0.04, 0.66)))
    aerial(-1.95, 0.905)


def rear():
    fit = parts["Fittings"]
    face = S.face(1)
    for side_ in (-1, 1):
        for y, tall, color in ((0.156, 0.052, TAILLIGHT), (0.060, 0.038, TURN), (-0.002, 0.021, REVERSE)):
            at = face(np.array([0.8035 * side_]), np.array([y]))[0] - [0, 0, 0.022]
            parts["Lamps"].add(*plain_lens(at, (0.055, tall), 1, 0.010), color, PLAIN_LENS)
        # Strap hinges, with a pin each.
        for y in (-0.140, 0.225):
            at = face(np.array([0.705 * side_]), np.array([y]))[0]
            block(fit, (0.095, 0.034, 0.010), at + [-0.030 * side_, 0, 0.004], WHITE, 0.003)
            tube(fit, [at + [0.012 * side_, -0.024, 0.010], at + [0.012 * side_, 0.024, 0.010]], 0.008, STEEL, 8)
        for f in (0.20, 0.78):
            x = 0.742 * side_
            at = S.cab_glass(1)(np.array([x]), np.array([S.cab_y(f)]))[0]
            block(fit, (0.075, 0.034, 0.010), at + [-0.010 * side_, 0, 0.005], WHITE, 0.003)
    # The post the two doors close on.
    lo, hi = S.cab_y(0.125), S.cab_y(0.815)
    ys = np.linspace(lo, hi, 7)
    for side_ in (-1, 1):
        p = S.cab_glass(1)(np.full(7, 0.036 * side_), ys)
        flat = S.uv("rear_glass", np.full(7, 0.036 * side_), ys)
        rows = np.array([p + [-0.032, 0, -0.030], p + [-0.032, 0, -0.004], p + [-0.026, 0, 0.0], p + [0.026, 0, 0.0], p + [0.032, 0, -0.004], p + [0.032, 0, -0.030]])
        ns = np.array([np.tile(v, (7, 1)) for v in ([-1.0, 0, 0], [-1.0, 0, 0.4], [-0.3, 0, 1.0], [0.3, 0, 1.0], [1.0, 0, 0.4], [1.0, 0, 0])])
        ribbon(parts["Cabin"], rows, ns, PAINT, False, np.tile(flat, (6, 1)))
    # Handle and lock rods on the right-hand door.
    at = face(np.array([0.075]), np.array([0.165]))[0]
    block(fit, (0.034, 0.070, 0.014), at + [0, 0, 0.006], CHROME, 0.005)
    block(fit, (0.110, 0.018, 0.016), at + [0.040, 0.0, 0.022], CHROME, 0.006)
    pipe = parts["Exhaust"]
    tube(pipe, [[0.55, -0.45, 2.16], [0.55, -0.44, 2.36], [0.55, -0.46, 2.60]], 0.028, (0.16, 0.10, 0.07, 0.6), 12)
    disc(pipe, np.array([0.55, -0.4595, 2.599]), [0, -0.05, 1], 0.023, 0.002, BLACK, 12)


build_side()
build_top()
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
build_mirror(-1.42)
finish("Demo Hill van_mesh.py", {})
