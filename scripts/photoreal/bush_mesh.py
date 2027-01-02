# SPDX-License-Identifier: GPL-3.0-or-later
"""What the two old off-roaders are fitted with over what late_mesh.py has:
things bolted on from outside, where they can be got at.
"""
import numpy as np

import sedan_shape as S
from late_mesh import *  # noqa: F401,F403

IRON_BLACK = (0.052, 0.053, 0.056, 0.6)     # enamelled steel, chalked by the sun
GLOVE = (0.060, 0.058, 0.054, 0.6)


def upright(n):
    """Axes of something standing on a skin with normal `n`: out, up, back."""
    up_ = np.cross([0, 0, 1.0], n)
    up_ /= np.linalg.norm(up_)
    return np.stack([n, up_, np.cross(n, up_)], 1)


def on_side(z, y):
    p, n = outline_on(S.side, np.array([[z, y]]), right)
    return p[0], n[0]


def pull_handles():
    """A bar to pull and a button to press."""
    for z, y in S.HANDLES:
        at, n = on_side(z, y)
        turn = upright(n)
        for end in (-0.062, 0.062):
            block(half["Body"], (0.030, 0.020, 0.018), at + n * 0.014 + [0, 0, end], DULL, 0.004, turn)
        block(half["Body"], (0.012, 0.022, 0.150), at + n * 0.033, DULL, 0.005, turn)
        disc(half["Body"], at + n * 0.036 + [0, 0, 0.056], n, 0.0085, 0.007, CHROME, 12, 0.002)


def side_hinge(z, y, tall=0.066):
    """Two leaves and the pin between them, painted over with the car."""
    at, n = on_side(z, y)
    turn = upright(n)
    flat = S.uv("side", z, y)
    for way in (-1, 1):
        block(half["Body"], (0.007, tall * 0.86, 0.046), at + n * 0.003 + [0, 0, 0.029 * way], PAINT, 0.002, turn, flat)
        for up_ in (-0.018, 0.018):
            disc(half["Body"], at + n * 0.006 + [0, up_, 0.036 * way], n, 0.0050, 0.003, STEEL, 6)
    top = turn[:, 1] * tall * 0.5
    tube(half["Body"], [at + n * 0.010 - top, at + n * 0.010 + top], 0.0085, STEEL, 10)


def wing_lamp(z, x):
    """The turn lamp stands on the wing, and goes where the wing goes."""
    wing = half["WingF"]
    at = S.side(np.array([z]), np.array([S.side_top(np.float64(z), x)]))[0]
    block(wing, (0.052, 0.040, 0.118), at + [0, 0.016, 0], DULL, 0.010)
    block(wing, (0.044, 0.030, 0.020), at + [0, 0.018, -0.064], AMBER, 0.008)
    block(wing, (0.014, 0.022, 0.070), at + [0.024, 0.018, -0.016], AMBER, 0.006)


def step_bar(z0, z1, y):
    """A tube under the doors to climb in by, which has met a few rocks."""
    x = S.half_width(0.0) - 0.030
    zs = np.linspace(z0, z1, 11)
    path = np.stack([x + 0.004 * np.sin(zs * 5.0), y + 0.006 * np.cos(zs * 7.0), zs], 1)
    tube(half["Body"], path, 0.022, IRON_BLACK, 10)
    for z in (z0 + 0.12, 0.0, z1 - 0.12):
        tube(half["Body"], [[x - 0.20, y + 0.055, z], [x, y, z]], 0.014, IRON_BLACK, 8)


def steel_bumpers(reach, wide, h, tall, color):
    """A folded channel across each end, its ends turned back."""
    section = np.array([[-0.055, tall - 0.004], [-0.004, tall], [0.010, tall - 0.004], [0.015, tall - 0.012], [0.015, -tall + 0.012], [0.010, -tall + 0.004], [-0.004, -tall], [-0.055, -tall + 0.004],
                        [-0.055, -tall + 0.009], [0.004, -tall + 0.011], [0.008, 0.0], [0.004, tall - 0.011], [-0.055, tall - 0.009]])
    for end, name in ((-1, "FrontBumper"), (1, "RearBumper")):
        part = parts[name]
        p, n = bumper_path(end, reach, wide, 0.03)
        p = p + [0, h, 0]
        sec = section * [1, 1 if np.cross(np.gradient(p, axis=0)[10], n[10])[1] > 0 else -1]
        soft_sweep(part, p, n, sec, color)
        for side_ in (-1, 1):
            for x in (0.33, 0.47):
                out = np.array([x * side_, h + 0.020, end * (reach - 0.030 * (x / wide) ** 2 + 0.012)])
                disc(part, out, [0, 0, end], 0.013, 0.007, STEEL, 6, 0.003)
            # Its bracket, back to the frame.
            block(part, (0.055, 0.090, 0.110), np.array([0.40 * side_, h, end * (reach - 0.070)]), IRON, 0.006)
        # An eye to be dragged out of a ditch by.
        for side_ in ((-1, 1) if end < 0 else (1,)):
            a = np.linspace(0, 2 * np.pi, 13)
            eye = np.array([0.40 * side_, h - tall - 0.020, end * (reach - 0.030)]) + np.stack([np.zeros(13), np.sin(a) * 0.030, np.cos(a) * 0.030], 1)
            soft_sweep(part, eye[:-1], np.tile([1.0, 0, 0], (12, 1)), np.stack([np.cos(a[:-1][::2]), np.sin(a[:-1][::2])], 1) * 0.008, IRON, True)


def frame_ends(part):
    """The ladder frame's rails, seen under each bumper, and a crossmember."""
    for end in (-1, 1):
        for side_ in (-1, 1):
            block(part, (0.060, 0.095, 0.62), np.array([0.40 * side_, -0.235, end * (S.END - 0.33)]), IRON, 0.006)
        xs = np.linspace(-0.40, 0.40, 2)
        tube(part, [[x, -0.245, end * (S.END - 0.16)] for x in xs], 0.030, IRON, 10)


def core(wide, y, tall, back):
    """The radiator behind holes in the nose."""
    z = float(S.face(-1)(np.array([0.0]), np.array([y]))[0, 2]) + back
    for x in np.linspace(-wide, wide, 27):
        block(parts["Fittings"], (0.010, tall * 1.5, 0.010), np.array([x, y, z]), (0.050, 0.047, 0.043, 0.6), 0.002)


def hood_strap(x, z):
    """A rubber toggle that holds the hood down, hooked over the nose."""
    hood = parts["Hood"]
    y = float(S.lid_height(np.float64(x), np.float64(z)))
    block(hood, (0.050, 0.010, 0.060), np.array([x, y + 0.006, z]), STEEL, 0.003)
    block(hood, (0.026, 0.014, 0.090), np.array([x, y + 0.014, z - 0.012]), RUBBER, 0.005)


def back_hinge(x, y, way):
    """A strap on the back door and its pin; `way` is the side it hangs on."""
    fit = parts["Fittings"]
    at = S.face(1)(np.array([x]), np.array([y]))[0]
    block(fit, (0.130, 0.032, 0.009), at + [-0.062 * way, 0, 0.005], IRON_BLACK, 0.003)
    block(fit, (0.044, 0.046, 0.011), at + [0.026 * way, 0, 0.005], IRON_BLACK, 0.003)
    tube(fit, [at + [0, -0.030, 0.014], at + [0, 0.030, 0.014]], 0.0095, STEEL, 10)
    for k in (-0.040, -0.095):
        disc(fit, at + [k * way, 0, 0.009], [0, 0, 1], 0.007, 0.004, STEEL, 6)


def spare_bracket(at):
    """What the spare wheel bolts to (the wheel itself is the game's)."""
    fit = parts["Fittings"]
    hub = S.face(1)(np.array([at[0]]), np.array([at[1]]))[0]
    for a in (0.6, 0.6 + 2 * np.pi / 3, 0.6 + 4 * np.pi / 3):
        foot = hub + [np.cos(a) * 0.150, np.sin(a) * 0.150, 0.0]
        tube(fit, [foot, hub + [np.cos(a) * 0.050, np.sin(a) * 0.050, 0.040]], 0.011, IRON_BLACK, 8)
        disc(fit, foot, [0, 0, 1], 0.024, 0.005, IRON_BLACK, 10)
    disc(fit, hub + [0, 0, 0.034], [0, 0, 1], 0.072, 0.014, IRON_BLACK, 20)


def door_grip(x, y):
    """The back door's handle, with its lock."""
    fit = parts["Fittings"]
    at = S.face(1)(np.array([x]), np.array([y]))[0]
    block(fit, (0.120, 0.044, 0.008), at + [0, 0, 0.003], DULL, 0.003)
    block(fit, (0.096, 0.018, 0.014), at + [0, 0.006, 0.014], DULL, 0.005)
    disc(fit, at + [0.046, -0.010, 0.006], [0, 0, 1], 0.0085, 0.005, CHROME, 12, 0.001)


def off_centre_plate(x, y):
    """The plate where the spare leaves room for it, with a lamp over it."""
    fit = parts["Fittings"]
    at = S.face(1)(np.array([x]), np.array([y]))[0]
    number_plate(fit, at + [0, 0, 0.006])
    block(fit, (0.090, 0.022, 0.030), at + [0, 0.098, 0.014], DULL, 0.006)


def steel_tailpipe(x, y, back):
    tailpipe(x, y, back, 0.026)


def bolted_top(z, color):
    """Everything of the cab behind `z` is another material: cuts its panels
    there, and runs a rubber strip with its bolts over the joint."""
    for part in (half["Cabin"], parts["Cabin"]):
        old, part.p, part.n, part.c, part.uv, part.tri, part.count = list(zip(part.p, part.n, part.c, part.uv, part.tri)), [], [], [], [], [], 0
        start = 0
        for p, n, c, uv, tri in old:
            tri = tri - start
            start += len(p)
            if c[0, 3] < 0.99:
                part.add(p, n, tri, c, uv)
                continue
            every = np.column_stack([p, n, uv])
            for way, tint in ((-1, c[0]), (1, np.asarray(color))):
                made, faces = [], []
                for t in tri:
                    shape = clipped(every[t], z, way)
                    if len(shape) > 2:
                        faces += [(len(made), len(made) + i, len(made) + i + 1) for i in range(1, len(shape) - 1)]
                        made += shape
                if made:
                    # Corners that are the same again become one.
                    made, which = np.unique(np.round(made, 7), axis=0, return_inverse=True)
                    part.add(made[:, :3], made[:, 3:6], which.ravel()[np.array(faces)], tint, made[:, 6:])
    ys = S.cab_y(np.linspace(0.03, S.ROOF_AT, 14))
    p, n = outline_on(S.cab_side, np.stack([np.full(14, z), ys], 1), right)
    seal = [[-0.003, -0.011], [0.004, -0.009], [0.006, 0.0], [0.004, 0.009], [-0.003, 0.011]]
    sweep(half["Cabin"], p, n, seal, RUBBER)
    xs = np.linspace(-S.cab_half(S.ROOF_AT) + 0.02, S.cab_half(S.ROOF_AT) - 0.02, 33)
    p, n = outline_on(S.roof, np.stack([xs, np.full(33, z)], 1), up)
    sweep(parts["Cabin"], p, n, seal, RUBBER)
    for zs in np.linspace(z + 0.10, S.cab_side_range(0.05)[1] - 0.14, 6):
        p, n = outline_on(S.cab_side, np.array([[zs, S.cab_y(0.075)]]), right)
        disc(half["Cabin"], p[0] - n[0] * 0.001, n[0], 0.011, 0.005, STEEL, 6, 0.001)


def clipped(corners, z, way):
    """What of a triangle lies on one side of `z`: its corners in turn."""
    out = []
    for a, b in zip(corners, np.roll(corners, -1, 0)):
        da, db = (a[2] - z) * way, (b[2] - z) * way
        if da >= 0:
            out.append(a)
        if da * db < 0:
            out.append(a + (b - a) * da / (da - db))
    return out
