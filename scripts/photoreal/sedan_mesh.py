# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/sedan.glb: the photoreal trial's sedan.

    blender -b -P scripts/photoreal/sedan_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sedan_shape as S  # noqa: E402
from car_mesh import *  # noqa: E402,F403


def build_trim(rear_line):
    """What's bolted to the skin on the right side, mirrored to the left."""
    # Rub strip along the doors and wings: a chrome rail with a black insert.
    y = -0.205
    runs = [("WingF", -2.50, -1.975), ("WingF", -1.02, S.DOOR_FRONT - 0.008), ("Body", S.DOOR_FRONT + 0.008, S.DOOR_MIDDLE - 0.006), ("Body", S.DOOR_MIDDLE + 0.006, 0.985), ("WingR", 1.99, 2.52)]
    for name, a, b in runs:
        zs = np.linspace(a, b, max(3, int((b - a) / 0.07)))
        p, n = outline_on(S.side, np.stack([zs, np.full(len(zs), y)], 1), right)
        sweep(half[name], p, n, [[-0.003, -0.019], [0.006, -0.019], [0.010, -0.012], [0.010, 0.012], [0.006, 0.019], [-0.003, 0.019]], CHROME)
        sweep(half[name], p, n, [[0.0, -0.010], [0.015, -0.008], [0.017, 0.0], [0.015, 0.008], [0.0, 0.010]], RUBBER)
    # Bright sill between the wheels.
    zs = np.linspace(-1.015, 1.02, 30)
    p, n = outline_on(S.side, np.stack([zs, np.full(30, -0.452)], 1), right)
    sweep(half["Body"], p, n, [[-0.002, -0.026], [0.004, -0.026], [0.007, -0.014], [0.007, 0.014], [0.004, 0.026], [-0.002, 0.026]], CHROME)
    handles()
    markers((-2.36, 0.055), (2.36, 0.055))
    # A script on the front wing: strokes, no name.
    for i, tall in enumerate([0.030, 0.014, 0.018, 0.014, 0.026, 0.014, 0.016]):
        at, n = outline_on(S.side, np.array([[-1.86 + i * 0.019, 0.100 + tall / 2]]), right)
        block(half["WingF"], (0.006, tall, 0.007), at[0], CHROME, 0.002)
    zs = np.linspace(-1.87, -1.73, 6)
    p, n = outline_on(S.side, np.stack([zs, np.full(6, 0.097)], 1), right)
    sweep(half["WingF"], p, n, [[-0.001, -0.002], [0.003, -0.002], [0.003, 0.002], [-0.001, 0.002]], CHROME)


def build_bumpers():
    # The pressed section of a five-mph bumper, [out, up]: shelf, ridge, face, tuck.
    h = 0.086
    section = [[-0.075, h - 0.012], [-0.02, h], [0.012, h - 0.003], [0.026, h - 0.012], [0.034, h - 0.030], [0.036, 0.018], [0.034, -0.012], [0.027, -h + 0.030], [0.012, -h + 0.010], [-0.012, -h], [-0.060, -h + 0.004], [-0.066, -h + 0.012], [-0.030, -0.02], [-0.035, 0.03], [-0.075, h - 0.02]]
    for end, name in ((-1, "FrontBumper"), (1, "RearBumper")):
        part = parts[name]
        p, n = bumper_path(end, 2.755, 0.985, 0.20)
        p = p + [0, -0.215, 0]
        sec = np.array(section) * [1, 1 if np.cross(np.gradient(p, axis=0)[10], n[10])[1] > 0 else -1]
        soft_sweep(part, p, n, sec, CHROME)
        strip = np.array([[0.030, -0.020], [0.043, -0.017], [0.047, 0.0], [0.043, 0.017], [0.030, 0.020]])
        sweep(part, p[2:-2] + [0, 0.012, 0], n[2:-2], strip, RUBBER)
        for side_ in (-1, 1):
            x = 0.37 * side_
            z = end * (2.755 - 0.030 * (0.37 / 0.985) ** 2)
            block(part, (0.074, 0.205, 0.075), np.array([x, -0.205, z + end * 0.022]), CHROME, 0.016)
            block(part, (0.046, 0.180, 0.020), np.array([x, -0.200, z + end * 0.060]), RUBBER, 0.008)
            for bx in (0.18, 0.62):
                disc(part, np.array([bx * side_, -0.158, z + end * (0.028 + 0.008)]), [0, 0.25, end], 0.011, 0.006, CHROME, 12, 0.004)
        # Its mounts: a ram each side into the frame, on a rusty bracket.
        for side_ in (-1, 1):
            at = np.array([0.50 * side_, -0.250, 0.0])
            tube(part, [at + [0, 0, end * 2.56], at + [0, 0, end * 2.72]], 0.026, (0.10, 0.052, 0.030, 0.6), 10)
            block(part, (0.115, 0.090, 0.008), at + [0, 0, end * 2.712], (0.10, 0.052, 0.030, 0.6), 0.002)
        # The filler between it and the body.
        f, m = bumper_path(end, 2.69, 0.955, 0.10)
        f = f + [0, -0.135, 0]
        q = np.array([f, f + m * 0.055 + [0, 0.004, 0]])
        ribbon(part, q, np.tile([0.0, 1.0, 0.0], q.shape[:2] + (1,)), PLASTIC, False)
        if end < 0:
            for side_ in (-1, 1):
                at = np.array([0.66 * side_, -0.215, -(2.755 - 0.014) - 0.032])
                parts["FrontBumperLamps"].add(*plain_lens(at + [0, -0.052, 0], (0.075, 0.017), -1), TURN, PLAIN_LENS)
    # Number plate: a dented blank.
    block(parts["RearBumper"], (0.31, 0.155, 0.006), np.array([0.0, -0.085 + 0.012, 2.672]), (0.42, 0.42, 0.39, 0.6), 0.002)
    for x in (-0.09, 0.09):
        disc(parts["RearBumper"], np.array([x, -0.012, 2.675]), [0, 0, 1], 0.006, 0.003, CHROME, 8)


def bezel(fit, side_, x):
    """The moulded surround of one lamp: a funnel from the face down to the glass."""
    face = S.face(-1)
    corners = lambda w0, w1, h0, h1, r: S.rounded([[w0, h0], [w1, h0], [w1, h1], [w0, h1]], r, 3)
    lo, hi = (0.685, 0.872) if x > 0.7 else (0.500, 0.685)
    rings = [(corners(lo, hi, -0.105, 0.158, 0.006), 0.010), (corners(lo + 0.010, hi - 0.010, -0.080, 0.133, 0.014), 0.012),
             (corners(x - 0.091, x + 0.091, -0.040, 0.094, 0.018), 0.046)]
    points = []
    for ring, back in rings:
        q = face(ring[:, 0] * side_, ring[:, 1])
        points.append(q + [0, 0, back])
    for near, far in zip(points, points[1:]):
        step = far - near
        along = np.roll(near, -1, 0) - np.roll(near, 1, 0)
        n = np.cross(along, step)
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        n = np.where(n[:, 2:3] > 0, -n, n)
        ribbon(fit, np.array([near, far]), np.array([n, n]), ARGENT)
    # The screws that hold it.
    for y in (-0.090, 0.144):
        at = face(np.array([x * side_]), np.array([y]))[0] + [0, 0, 0.012]
        disc(fit, at, [0, 0, -1], 0.0055, 0.003, STEEL, 8, 0.001)


def build_front():
    fit = parts["Fittings"]
    face = S.face(-1)
    for side_ in (-1, 1):
        for x in (0.776, 0.594):
            at = face(np.array([x * side_]), np.array([0.027]))[0] + [0, 0, 0.052]
            headlamp(at, (0.078, 0.054))
            bezel(fit, side_, x)
    # Grille: a fine upright mesh behind three heavier bars, after some winters
    # of other people's tow hitches: a few of its bars pushed in, two snapped.
    wide = 0.488
    rng = np.random.default_rng(5)
    for i, x in enumerate(np.linspace(-wide, wide, 35)):
        shove = 0.020 * np.exp(-(((x + 0.21) / 0.05) ** 2)) + 0.012 * np.exp(-(((x - 0.33) / 0.035) ** 2))
        ys = np.linspace(-0.092, 0.146, 5 if shove > 0.002 else 2)
        if i in (12, 28):
            ys = np.linspace(-0.092 if i == 12 else 0.035, 0.020 if i == 12 else 0.146, 2)
        give = np.sin(np.clip((ys + 0.092) / 0.238, 0, 1) * np.pi)
        lean = shove * 0.5 * (1 if x > -0.21 else -1)
        a = face(x + lean * give, ys) + np.stack([0 * ys, 0 * ys, 0.024 + shove * give], 1)
        a[:, 0] += rng.normal(0, 0.0006)
        sweep(fit, a, np.tile([0, 0, -1.0], (len(ys), 1)), [[-0.018, -0.0018], [0.0, -0.0018], [0.0022, 0.0], [0.0, 0.0018], [-0.018, 0.0018]], ARGENT, caps=False)
    radiator(fit, wide)
    for y, size in ((-0.030, 0.0045), (0.027, 0.0045), (0.084, 0.0045)):
        xs = np.linspace(-wide, wide, 13)
        a = face(xs, np.full(13, y)) + [0, 0, 0.012]
        sweep(fit, a, np.tile([0, 0, -1.0], (13, 1)), [[-0.012, -size], [0.002, -size], [0.005, 0.0], [0.002, size], [-0.012, size]], CHROME)
    for x in (-wide - 0.008, wide + 0.008):
        a = face(np.array([x, x]), np.array([-0.100, 0.154])) + [0, 0, 0.004]
        sweep(fit, a, np.tile([0, 0, -1.0], (2, 1)), [[-0.02, -0.010], [0.002, -0.010], [0.006, 0.0], [0.002, 0.010], [-0.02, 0.010]], CHROME)
    # Bright lip along the front of the hood.
    xs = np.linspace(-0.785, 0.785, 27)
    p, n = normals_of(S.top, xs, np.full(27, -S.U_END + 0.018), up)
    sweep(parts["Hood"], p, n, [[-0.002, -0.008], [0.004, -0.008], [0.007, 0.0], [0.004, 0.008], [-0.002, 0.008]], CHROME)
    wipers(((-0.62, -0.08), (0.02, 0.56)))
    aerial(-1.30, 0.875)


def build_rear():
    fit = parts["Fittings"]
    face = S.face(1)
    for side_ in (-1, 1):
        cells = [(0.788, 0.071, TAILLIGHT), (0.630, 0.076, TAILLIGHT), (0.468, 0.074, TAILLIGHT)]
        for x, w, color in cells:
            at = face(np.array([x * side_]), np.array([0.040]))[0] + [0, 0, -0.022]
            if color is TAILLIGHT and x < 0.5:
                parts["Lamps"].add(*plain_lens(at + [0, 0.045, 0], (w, 0.050), 1, 0.010), TAILLIGHT, PLAIN_LENS)
                parts["Lamps"].add(*plain_lens(at + [0, -0.055, 0], (w, 0.042), 1, 0.010), REVERSE, PLAIN_LENS)
            else:
                parts["Lamps"].add(*plain_lens(at, (w, 0.098), 1, 0.012), color, PLAIN_LENS)
        for x in (0.713, 0.548):
            a = face(np.array([x * side_] * 2), np.array([-0.066, 0.146])) - [0, 0, 0.008]
            sweep(fit, a, np.tile([0, 0, 1.0], (2, 1)), [[-0.02, -0.005], [0.004, -0.005], [0.007, 0.0], [0.004, 0.005], [-0.02, 0.005]], CHROME)
    # Bright strip between the lamps, and the trunk lock.
    for y in (0.146, -0.066):
        xs = np.linspace(-0.335, 0.335, 9)
        p = face(xs, np.full(9, y))
        sweep(fit, p, np.tile([0, 0, 1.0], (9, 1)), [[-0.002, -0.005], [0.004, -0.005], [0.006, 0.0], [0.004, 0.005], [-0.002, 0.005]], CHROME)
    disc(fit, face(np.array([0.0]), np.array([0.105]))[0] - [0, 0, 0.002], [0, 0, 1], 0.015, 0.008, CHROME, 16, 0.003)
    # Tailpipe.
    pipe = parts["Exhaust"]
    tube(pipe, [[0.55, -0.44, 2.16], [0.55, -0.43, 2.40], [0.55, -0.45, 2.70]], 0.030, (0.16, 0.10, 0.07, 0.6), 14)
    disc(pipe, np.array([0.55, -0.4495, 2.699]), [0, -0.05, 1], 0.025, 0.002, BLACK, 14)


rear = build_side()
build_top()
build_ends()
build_cab()
build_trim(rear)
build_bumpers()
build_front()
build_rear()
build_mirror(-0.60)
wheels = {"WheelSteel": Part(), "WheelCover": Part()}
build_wheel(wheels["WheelSteel"], False)
build_wheel(wheels["WheelCover"], True)
finish("Demo Hill sedan_mesh.py", wheels)
