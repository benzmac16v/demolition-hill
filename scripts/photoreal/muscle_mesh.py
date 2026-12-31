# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/muscle.glb: the photoreal trial's muscle car.

    blender -b -P scripts/photoreal/muscle_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import muscle_shape as M  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from car_mesh import *  # noqa: E402,F403

LAMP_BOWL = 4.5       # added to the glass's UV: a round lamp, for car_lamp_photo.gdshader
DULL = (0.030, 0.030, 0.031, 0.6)


def scoop():
    """The air intake riveted to the hood: open in front, sinking into it behind."""
    part = parts["Hood"]
    steps = 15
    zs = np.linspace(-1.72, -0.72, steps)
    rows, flat = [], []
    for i, z in enumerate(zs):
        f = i / (steps - 1)
        rise = 0.070 * (1 - S.smooth(0.30, 1.0, f)) + 0.002
        half_ = 0.235 - 0.055 * f
        outline = [(1.0, -0.004, 0.030), (1.0, 0.18, 0.006), (1.0, 0.62, 0.0), (0.97, 0.86, 0.0), (0.88, 0.98, 0.0), (0.60, 1.0, 0.0), (0.0, 1.03, 0.0)]
        xs = np.array([w * half_ + foot for w, _, foot in outline])
        ups = np.array([up_ for _, up_, _ in outline])
        xs, ups = np.concatenate([xs, -xs[-2::-1]]), np.concatenate([ups, ups[-2::-1]])
        # Its lip leans forward over the opening.
        back = np.full(len(xs), z) - 0.030 * ups * (1 - S.smooth(0.0, 0.12, f))
        base = S.top(xs, back)
        rows.append(np.stack([xs, base[:, 1] + ups * rise, base[:, 2]], 1))
        flat.append(S.uv("top", back, xs))
    p = np.array(rows)
    n = np.cross(np.gradient(p, axis=0), np.gradient(p, axis=1))
    n /= np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-9)
    n[n[..., 1] < -0.05] *= -1
    ribbon(part, p, n, PAINT, False, np.array(flat).reshape(-1, 2))
    # The mouth: a rolled lip, then a dark throat.
    lip, inner = p[0], p[0] * [0.955, 1, 1] + [0, -0.007, 0.004]
    ahead = np.tile([0, 0.1, -1.0], (len(lip), 1))
    ribbon(part, np.array([lip, inner]), np.array([ahead, ahead]), PAINT, False, np.tile(np.array(flat)[0], (2, 1)))
    deep = inner + [0, -0.012, 0.16]
    ribbon(part, np.array([inner, deep]), np.array([[-1, -1, 0] * np.sign(inner - [0, 9, 0])] * 2), BLACK, False)
    floor = deep.copy()
    floor[:, 1] = S.lid_height(deep[:, 0], deep[:, 2]) - 0.01
    ribbon(part, np.array([deep, floor]), np.array([ahead, ahead]), BLACK, False)
    sweep(part, np.array([[0, float(lip[len(lip) // 2, 1]) - 0.004, lip[len(lip) // 2, 2] + 0.012], [0, float(S.lid_height(0.0, -1.72)), -1.712]]),
          np.tile([0, 0, -1.0], (2, 1)), [[-0.05, -0.006], [0.0, -0.006], [0.004, 0.0], [0.0, 0.006], [-0.05, 0.006]], PAINT)
    for z in np.linspace(-1.60, -0.86, 5):
        for side_ in (-1, 1):
            x = side_ * (np.interp(z, [zs[0], zs[-1]], [0.235, 0.180]) + 0.022)
            disc(part, np.array([x, float(S.lid_height(x, z)) + 0.003, z]), [0, 1, 0], 0.0055, 0.003, STEEL, 8, 0.001)


def trim():
    handles()
    markers((-2.27, 0.020), (2.28, 0.115))
    # A slim mirror-bright line under the doors, what the scrapyard left of it.
    zs = np.linspace(-0.98, 0.86, 26)
    p, n = outline_on(S.side, np.stack([zs, np.full(26, -0.447)], 1), right)
    sweep(half["Body"], p[8:], n[8:], [[-0.002, -0.013], [0.004, -0.013], [0.007, 0.0], [0.004, 0.013], [-0.002, 0.013]], CHROME)
    # The blades between the gills, and what is dark behind them.
    for at in M.GILLS:
        vs = np.linspace(-0.026, 0.066, 5)
        p, n = outline_on(S.side, np.stack([M.gill_line(at, vs) - 0.0125, vs], 1), right)
        sweep(half["WingF"], p, n, [[-0.003, -0.0050], [0.005, -0.0035], [0.0085, 0.0040], [0.002, 0.0070], [-0.003, 0.0060]], PAINT)
        p, n = outline_on(S.side, np.stack([M.gill_line(at, vs), vs], 1), right)
        across = np.array([0, 0, 0.0065])
        ribbon(half["WingF"], np.array([p - across + n * 0.0012, p + across + n * 0.0012]), np.array([n, n]), BLACK, False)


def bumpers():
    # A slim chromed blade, [out, up]: no rubber and no shock absorbers yet.
    h = 0.054
    section = [[-0.052, h - 0.010], [-0.012, h], [0.010, h - 0.004], [0.026, h - 0.017], [0.034, 0.012], [0.034, -0.010], [0.026, -h + 0.018], [0.010, -h + 0.004], [-0.012, -h], [-0.050, -h + 0.006], [-0.046, -h + 0.014], [-0.014, -0.022], [-0.014, 0.022], [-0.046, h - 0.016]]
    for end, name, reach in ((-1, "FrontBumper", 2.612), (1, "RearBumper", 2.640)):
        part = parts[name]
        p, n = bumper_path(end, reach, 0.905 if end < 0 else 0.930, 0.26)
        p = p + [0, -0.185, 0]
        sec = np.array(section) * [1, 1 if np.cross(np.gradient(p, axis=0)[10], n[10])[1] > 0 else -1]
        soft_sweep(part, p, n, sec, CHROME)
        for side_ in (-1, 1):
            z = end * (reach - 0.030 * (0.30 / 0.945) ** 2)
            block(part, (0.040, 0.150, 0.050), np.array([0.30 * side_, -0.180, z + end * 0.024]), CHROME, 0.014)
            for bx in (0.16, 0.56):
                disc(part, np.array([bx * side_, -0.185, z + end * 0.031]), [0, 0, end], 0.010, 0.005, CHROME, 12, 0.004)
            # Its irons.
            at = np.array([0.46 * side_, -0.215, 0.0])
            tube(part, [at + [0, 0, end * 2.38], at + [0, 0, end * (reach - 0.03)]], 0.017, (0.10, 0.052, 0.030, 0.6), 8)
            if end < 0:
                # Turn lamps hang under it in their own little housings.
                at = np.array([0.585 * side_, -0.272, -(reach - 0.085)])
                block(part, (0.150, 0.060, 0.045), at, DULL, 0.010)
                parts["FrontBumperLamps"].add(*plain_lens(at + [0, 0, -0.024], (0.064, 0.021), -1), TURN, PLAIN_LENS)
    block(parts["RearBumper"], (0.31, 0.155, 0.006), np.array([0.0, 0.004, 2.545]), (0.42, 0.42, 0.39, 0.6), 0.002)
    for x in (-0.09, 0.09):
        disc(parts["RearBumper"], np.array([x, 0.066, 2.548]), [0, 0, 1], 0.006, 0.003, CHROME, 8)


def round_lamp(side_):
    """A sealed beam in a deep painted bucket, a chromed ring round the glass."""
    fit = parts["Fittings"]
    x, y = M.LAMP[0] * side_, M.LAMP[1]
    at = S.face(-1)(np.array([x]), np.array([y]))[0] + [0, 0, 0.050]
    r = M.LAMP_RADIUS
    rings, around = np.linspace(0, 1, 7), np.linspace(0, 2 * np.pi, 32, endpoint=False)
    a, b = np.cos(around), np.sin(around)
    p, n, uv = [], [], []
    for k in rings:
        p.append(at + np.stack([a * r * k, b * r * k, np.full(32, -0.024 * (1 - k * k))], 1))
        n.append(np.stack([a * k * 0.5, b * k * 0.5, -np.ones(32)], 1))
        uv.append(np.stack([a * k + LAMP_BOWL, b * k], 1))
    tri = [t for i in range(6) for j in range(32) for t in ((i * 32 + j, i * 32 + (j + 1) % 32, (i + 1) * 32 + j), (i * 32 + (j + 1) % 32, (i + 1) * 32 + (j + 1) % 32, (i + 1) * 32 + j))]
    parts["Lamps"].add(np.concatenate(p), np.concatenate(n), tri, HEADLIGHT, np.concatenate(uv))
    # Listed the way `sweep` wants them, whichever side this is.
    ring = at + np.stack([a * (r + 0.004), b * (r + 0.004), np.zeros(32)], 1)
    sweep(fit, ring, np.tile([0, 0, -1.0], (32, 1)), [[-0.03, -0.006], [0.006, -0.006], [0.013, 0.0], [0.011, 0.007], [0.003, 0.011], [-0.03, 0.011]], CHROME, True)
    # The bucket: from the ring out to the edge of the opening.
    rim = S.face(-1)(x + a * (r + 0.020), np.clip(y + b * (r + 0.020), -0.070, 0.142)) + [0, 0, 0.006]
    foot = at + np.stack([a * (r + 0.008), b * (r + 0.008), np.full(32, 0.004)], 1)
    inward = np.stack([-a, -b, np.full(32, -0.7)], 1)
    ribbon(fit, np.array([rim, foot]), np.array([inward, inward]), ARGENT)
    for turn in (0.8, 2.4, 3.9, 5.5):
        disc(fit, at + [np.cos(turn) * (r + 0.007), np.sin(turn) * (r + 0.007), -0.010], [0, 0, -1], 0.0045, 0.003, STEEL, 8, 0.001)


def front():
    fit = parts["Fittings"]
    face = S.face(-1)
    rng = np.random.default_rng(11)
    for side_ in (-1, 1):
        round_lamp(side_)
        # Thin horizontal slats over a few uprights, knocked about in places.
        inner, outer = 0.052, 0.574
        for k, y in enumerate(np.linspace(-0.048, 0.120, 9)):
            xs = np.linspace(inner, outer, 9)
            shove = 0.020 * np.exp(-((xs - (0.40 if side_ < 0 else 0.20)) / 0.07) ** 2) * np.exp(-((y - 0.02) / 0.05) ** 2)
            if k in ((2, 6) if side_ < 0 else (5,)):
                xs, shove = xs[: 6 + k % 3], shove[: 6 + k % 3]    # snapped off
            sag = -0.006 * np.linspace(0, 1, len(xs)) * (rng.random() < 0.4)
            a = face(xs * side_, y + sag - 0.4 * shove) + np.stack([0 * xs, 0 * xs, 0.022 + shove], 1)
            sweep(fit, a, np.tile([0, 0, -1.0], (len(xs), 1)), [[-0.020, -0.0022], [0.0, -0.0026], [0.0026, 0.0], [0.0, 0.0026], [-0.020, 0.0022]], ARGENT, caps=False)
        for x in np.linspace(0.14, 0.50, 5):
            a = face(np.array([x * side_] * 2), np.array([-0.056, 0.128])) + [0, 0, 0.034]
            sweep(fit, a, np.tile([0, 0, -1.0], (2, 1)), [[-0.012, -0.0025], [0.0, -0.0025], [0.0, 0.0025], [-0.012, 0.0025]], DULL, caps=False)
        # The divider beside the lamp.
        a = face(np.array([0.580 * side_] * 2), np.array([-0.064, 0.136])) + [0, 0, 0.014]
        sweep(fit, a, np.tile([0, 0, -1.0], (2, 1)), [[-0.05, -0.006], [0.004, -0.006], [0.007, 0.0], [0.004, 0.006], [-0.05, 0.006]], ARGENT)
        # Radiator core and its rusty panel, either side of the nose's middle bar.
        back = float(face(np.array([0.2]), np.array([0.03]))[0, 2]) + 0.115
        for x in np.linspace(0.07, 0.36, 11):
            block(fit, (0.010, 0.175, 0.014), np.array([x * side_, 0.036, back]), (0.050, 0.047, 0.043, 0.6), 0.002)
        for y in (-0.045, 0.118):
            block(fit, (0.33, 0.022, 0.040), np.array([0.215 * side_, y, back]), (0.055, 0.050, 0.044, 0.6), 0.006)
        block(fit, (0.150, 0.190, 0.010), np.array([0.465 * side_, 0.036, back - 0.02]), (0.085, 0.046, 0.028, 0.6), 0.004)
    # Bright lip along the front of the hood, on this side of the dent in it.
    xs = np.linspace(-0.735, 0.735, 25)
    p, n = normals_of(S.top, xs, np.full(25, -S.U_END + 0.020), up)
    sweep(parts["Hood"], p, n, [[-0.002, -0.006], [0.004, -0.006], [0.006, 0.0], [0.004, 0.006], [-0.002, 0.006]], CHROME)
    # Hood pins with their washers.
    for side_ in (-1, 1):
        at = S.top(np.array([0.58 * side_]), np.array([-2.24]))[0]
        disc(parts["Hood"], at - [0, 0.001, 0], [0, 1, 0], 0.026, 0.003, CHROME, 18, 0.001)
        disc(parts["Hood"], at, [0, 1, 0], 0.006, 0.022, STEEL, 8, 0.002)
        tube(parts["Hood"], [at + [-0.020, 0.013, -0.004], at + [0.022, 0.013, 0.003]], 0.0018, CHROME, 5)
    wipers(((-0.60, -0.08), (0.02, 0.54)))
    aerial(-1.05, 0.845)


def rear():
    fit = parts["Fittings"]
    face = S.face(1)
    for side_ in (-1, 1):
        # One long lamp a side behind ribs, the white one at its inner end.
        for x, w, color in ((0.706, 0.080, TAILLIGHT), (0.540, 0.080, TAILLIGHT), (0.374, 0.080, TAILLIGHT), (0.246, 0.042, REVERSE)):
            at = face(np.array([x * side_]), np.array([0.140]))[0] - [0, 0, 0.024]
            parts["Lamps"].add(*plain_lens(at, (w, 0.062), 1, 0.010), color, PLAIN_LENS)
        for x in (0.623, 0.457, 0.292):
            a = face(np.array([x * side_] * 2), np.array([0.074, 0.208])) - [0, 0, 0.008]
            sweep(fit, a, np.tile([0, 0, 1.0], (2, 1)), [[-0.02, -0.005], [0.004, -0.005], [0.007, 0.0], [0.004, 0.005], [-0.02, 0.005]], CHROME)
        for y in (0.115, 0.165):
            xs = np.linspace(0.205, 0.785, 9)
            a = face(xs * side_, np.full(9, y)) - [0, 0, 0.009]
            sweep(fit, a, np.tile([0, 0, 1.0], (9, 1)), [[-0.006, -0.0025], [0.003, -0.0025], [0.004, 0.0], [0.003, 0.0025], [-0.006, 0.0025]], DULL)
    # The fuel filler sits in the middle, a big round cap.
    at = face(np.array([0.0]), np.array([0.165]))[0]
    disc(fit, at - [0, 0, 0.002], [0, 0.03, 1], 0.058, 0.012, CHROME, 28, 0.004)
    disc(fit, at + [0, 0, 0.010], [0, 0.03, 1], 0.040, 0.008, DULL, 24, 0.002)
    # Two pipes under the right side.
    pipe = parts["Exhaust"]
    for x in (0.50, 0.59):
        tube(pipe, [[x, -0.425, 2.08], [x, -0.415, 2.30], [x, -0.430, 2.58]], 0.027, (0.16, 0.10, 0.07, 0.6), 12)
        disc(pipe, np.array([x, -0.4297, 2.579]), [0, -0.05, 1], 0.022, 0.002, BLACK, 12)


def mag(part):
    """A cast five-spoke wheel, dulled by brake dust."""
    radii = [0.0, 0.040, 0.060, 0.100, 0.150, 0.170, 0.1790]
    depths = [0.066, 0.066, 0.058, 0.052, 0.046, 0.050, 0.056]

    def place(y, z):
        return np.stack([np.interp(np.hypot(y, z), radii, depths), y, z], 1)

    out = np.linspace(0, 2 * np.pi, WHEEL_STEPS, endpoint=False)
    rim = np.stack([np.cos(out), np.sin(out)], 1) * 0.179
    windows = []
    for turn in np.linspace(0, 2 * np.pi, 5, endpoint=False) + 0.3:
        wide, narrow = np.linspace(-0.42, 0.42, 9), np.linspace(0.26, -0.26, 5)
        shape = np.concatenate([np.stack([np.cos(turn + wide), np.sin(turn + wide)], 1) * 0.160, np.stack([np.cos(turn + narrow), np.sin(turn + narrow)], 1) * 0.082])
        windows.append(S.rounded(shape[[0, 4, 8, 9, 11, 13]], [0.012, 0.09, 0.012, 0.012, 0.03, 0.012], 4))
    circles = [(np.stack([np.cos(out[::3]), np.sin(out[::3])], 1) * r, True) for r in (0.040, 0.060)]
    v, f, middle = fill(rim, [(w, True) for w in windows] + circles, 0.022)
    keep = np.ones(len(middle), bool)
    for w in windows:
        keep &= ~inside(middle, w)
    face = lambda q: np.tile([1.0, 0, 0], (len(q), 1))
    p, n = normals_of(place, v[:, 0], v[:, 1], face)
    colors = np.tile(RIM_CHROME, (len(v), 1))
    colors[:, 2] = np.interp(np.hypot(v[:, 0], v[:, 1]), [0, 0.05, 0.065, 0.12, 0.17], [0.8, 0.8, 0.5, 1.0, 0.6])
    part.add(p, n, f[keep], colors, v * 2.0 + 0.5)
    for w in windows:
        p, n = outline_on(place, w, face)
        ribbon(part, np.array([p, p - n * 0.034]), np.array([-inward_of(p, n)] * 2), (0.0, 0.0, 0.35, 0.6), True, np.tile(w * 2.0 + 0.5, (2, 1)))
    # The dark drum behind the windows, the rim's lip, the cap and nuts.
    lathe(part, [[0.176, 0.016], [0.0004, 0.014]], RIM_DARK, [0.15, 0.3], steps=28)
    lathe(part, [[0.176, 0.016], [0.1790, 0.056], [0.1850, 0.072]], RIM_CHROME, [0.3, 0.6, 0.8])
    for turn in np.linspace(0, 2 * np.pi, 5, endpoint=False) + 0.3 + np.pi / 5:
        disc(part, np.array([0.054, np.cos(turn) * 0.0560, np.sin(turn) * 0.0560]), [1.0, 0, 0], 0.0100, 0.018, (0.0, 0.0, 0.9, 0.8), 6, 0.002)
    lathe(part, [[0.0350, 0.064], [0.0335, 0.082], [0.0290, 0.0880], [0.0150, 0.0900], [0.0004, 0.0905]], RIM_CHROME, [0.5, 0.9, 1, 1, 1], steps=20)


build_side()
build_top()
scoop()
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
build_mirror(-0.17)
wheels = {"WheelMag": Part()}
build_wheel(wheels["WheelMag"], True, mag)
finish("Demo Hill muscle_mesh.py", wheels)
