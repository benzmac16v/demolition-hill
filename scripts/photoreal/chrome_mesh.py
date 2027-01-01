# SPDX-License-Identifier: GPL-3.0-or-later
"""What the photoreal cars of the 70s and early 80s are fitted with, over what
car_mesh.py builds for any car: chromed bumpers on shock absorbers, recessed
lamps in moulded bezels, bright strips, hub caps and roof racks.
"""
import numpy as np

import sedan_shape as S
from car_mesh import *  # noqa: F401,F403

DULL = (0.030, 0.030, 0.031, 0.6)
IRON = (0.10, 0.052, 0.030, 0.6)
PIPE = (0.16, 0.10, 0.07, 0.6)
PLATE = (0.42, 0.42, 0.39, 0.6)
FLAT = [[-0.02, -0.005], [0.004, -0.005], [0.007, 0.0], [0.004, 0.005], [-0.02, 0.005]]     # a slim bright bar


def pressed_section(h, deep=0.036):
    """The section of a five-mph bumper, [out, up]: shelf, ridge, face, tuck."""
    return [[-0.075, h - 0.012], [-0.02, h], [deep - 0.024, h - 0.003], [deep - 0.010, h - 0.012], [deep - 0.002, h - 0.030], [deep, 0.018], [deep - 0.002, -0.012], [deep - 0.009, -h + 0.030],
            [deep - 0.024, -h + 0.010], [-0.012, -h], [-0.060, -h + 0.004], [-0.066, -h + 0.012], [-0.030, -0.02], [-0.035, 0.03], [-0.075, h - 0.02]]


def bumper(end, reach, wide, wrap, y, section, strip=None, guards=(), guard_high=0.195, bow=0.0, filler=0.060, turn=None, lit=True, bolts=(0.18, 0.62)):
    """One chromed bumper with what holds it. `strip` is the height of its rubber
    strip, `guards` where its uprights stand, `filler` how far back the body is,
    `turn` the (x, height, half width) of turn lamps under it, which only shine
    if `lit`: that makes them one more thing to draw."""
    part = parts["FrontBumper" if end < 0 else "RearBumper"]
    p, n = bumper_path(end, reach, wide, wrap)
    # Pointed a little in the middle on some.
    p = p + np.stack([np.zeros(len(p)), np.full(len(p), y), end * bow * np.exp(-(p[:, 0] / 0.30) ** 2)], 1)
    section = np.array(section) * [1, 1 if np.cross(np.gradient(p, axis=0)[10], n[10])[1] > 0 else -1]
    soft_sweep(part, p, n, section, CHROME)
    face, high = section[:, 0].max(), np.abs(section[:, 1]).max()
    at_x = lambda x: reach - 0.030 * (x / wide) ** 2 + bow * np.exp(-(x / 0.30) ** 2)
    if strip is not None:
        sweep(part, p[2:-2] + [0, strip, 0], n[2:-2], [[face - 0.006, -0.019], [face + 0.007, -0.016], [face + 0.011, 0.0], [face + 0.007, 0.016], [face - 0.006, 0.019]], RUBBER)
    for side_ in (-1, 1):
        for x in guards:
            at = np.array([x * side_, y + 0.008, end * (at_x(x) + face * 0.6)])
            block(part, (0.072, guard_high, 0.075), at, CHROME, 0.016)
            block(part, (0.044, guard_high - 0.030, 0.020), at + [0, 0.003, end * 0.038], RUBBER, 0.008)
        for x in bolts:
            disc(part, np.array([x * side_, y + high * 0.66, end * (at_x(x) + face - 0.007)]), [0, 0.25, end], 0.011, 0.006, CHROME, 12, 0.004)
        # A ram each side into the frame, on a rusty bracket.
        at = np.array([0.50 * side_, y - 0.035, 0.0])
        tube(part, [at + [0, 0, end * (reach - 0.20)], at + [0, 0, end * (reach - 0.03)]], 0.026, IRON, 10)
        block(part, (0.115, 0.090, 0.008), at + [0, 0, end * (reach - 0.043)], IRON, 0.002)
        if turn is not None:
            x, under, half_ = turn
            at = np.array([x * side_, y + under, end * (at_x(x) + face * 0.3)])
            block(part, (half_ * 2 + 0.022, 0.046, 0.040), at, DULL, 0.008)
            if not lit:
                block(part, (half_ * 2, 0.032, 0.010), at + [0, 0, end * 0.020], AMBER, 0.004)
                continue
            (parts["FrontBumperLamps"] if end < 0 else parts["Lamps"]).add(*plain_lens(at + [0, 0, end * 0.021], (half_, 0.016), end), TURN if end < 0 else REVERSE, PLAIN_LENS)
    if filler:
        # The plastic that closes the gap to the body, cracked by now.
        f, m = bumper_path(end, reach - filler, wide - 0.030, max(wrap - 0.10, 0.02))
        f = f + [0, y + high - 0.006, 0]
        q = np.array([f, f + m * (filler - 0.008) + [0, 0.004, 0]])
        q[..., 0] = np.clip(q[..., 0], *(np.array([-1, 1]) * (float(S.half_width(end * (S.END - 0.12))) + 0.006)))
        ribbon(part, q, np.tile([0.0, 1.0, 0.0], q.shape[:2] + (1,)), PLASTIC, False)


def number_plate(part, at):
    """A blank, as the sheriff kept the real one."""
    at = np.asarray(at, float)
    block(part, (0.31, 0.155, 0.006), at, PLATE, 0.002)
    # Its face in small squares, so that it bends with the metal behind it.
    xs, ys = np.meshgrid(np.linspace(-0.153, 0.153, 13), np.linspace(-0.0755, 0.0755, 7))
    ribbon(part, at + np.stack([xs, ys, np.full(xs.shape, 0.0036)], -1), np.tile([0, 0, 1.0], xs.shape + (1,)), PLATE, False)
    for x in (-0.09, 0.09):
        disc(part, at + [x, 0.062, 0.003], [0, 0, 1], 0.006, 0.003, CHROME, 8)


def tailpipe(x, y, back, radius=0.030):
    pipe = parts["Exhaust"]
    tube(pipe, [[x, y + 0.012, back - 0.50], [x, y + 0.020, back - 0.26], [x, y, back]], radius, PIPE, 14)
    disc(pipe, np.array([x, y + 0.0005, back - 0.001]), [0, -0.05, 1], radius - 0.005, 0.002, BLACK, 14)


def side_strip(y, runs, tall=0.019, insert=True):
    """A bright rail along the doors and wings, rubber in it: (piece, from, to)."""
    for name, a, b in runs:
        zs = np.linspace(a, b, max(3, int((b - a) / 0.07)))
        p, n = outline_on(S.side, np.stack([zs, np.full(len(zs), y)], 1), right)
        sweep(half[name], p, n, [[-0.003, -tall], [0.006, -tall], [0.010, -tall * 0.63], [0.010, tall * 0.63], [0.006, tall], [-0.003, tall]], CHROME)
        if insert:
            sweep(half[name], p, n, [[0.0, -tall * 0.53], [0.015, -tall * 0.42], [0.017, 0.0], [0.015, tall * 0.42], [0.0, tall * 0.53]], RUBBER)


def sill_strip(a, b, y, tall=0.026):
    zs = np.linspace(a, b, 30)
    p, n = outline_on(S.side, np.stack([zs, np.full(30, y)], 1), right)
    sweep(half["Body"], p, n, [[-0.002, -tall], [0.004, -tall], [0.007, -tall * 0.55], [0.007, tall * 0.55], [0.004, tall], [-0.002, tall]], CHROME)


def script(name, z, y, strokes, lean=0.0):
    """Chromed handwriting that says nothing: strokes joined by a line."""
    for i, tall in enumerate(strokes):
        at, _ = outline_on(S.side, np.array([[z + i * 0.019 + lean * tall, y + tall / 2]]), right)
        block(half[name], (0.006, tall, 0.007), at[0], CHROME, 0.002)
    zs = np.linspace(z - 0.010, z + 0.019 * len(strokes) - 0.003, 6)
    p, n = outline_on(S.side, np.stack([zs, np.full(6, y - 0.003)], 1), right)
    sweep(half[name], p, n, [[-0.001, -0.002], [0.003, -0.002], [0.003, 0.002], [-0.001, 0.002]], CHROME)


def side_lamp(name, z, y, size, color, frame=0.012):
    """A lamp on the side of a wing, (height, length)."""
    at, n = outline_on(S.side, np.array([[z, y]]), right)
    up_ = np.cross([0, 0, 1.0], n[0])
    up_ /= np.linalg.norm(up_)
    turn = np.stack([n[0], up_, np.cross(n[0], up_)], 1)
    block(half[name], (0.012, size[0] + frame, size[1] + frame), at[0], CHROME, 0.003, turn)
    block(half[name], (0.020, size[0], size[1]), at[0] + n[0] * 0.002, color, 0.005, turn)


def funnel(end, side_, outer, inner, deep, color=ARGENT, lift=0.008, r=(0.008, 0.016)):
    """A moulded surround from the face down to a lamp: boxes are (x0, x1, y0, y1)."""
    face = S.face(end)
    ring = lambda q, radius: S.rounded([[q[0], q[2]], [q[1], q[2]], [q[1], q[3]], [q[0], q[3]]], radius, 3)
    step = 0.010
    rows = [(ring(outer, r[0]), lift), (ring((outer[0] + step, outer[1] - step, outer[2] + step, outer[3] - step), r[0]), lift + 0.003), (ring(inner, r[1]), deep)]
    points = [face(q[:, 0] * side_, q[:, 1]) - [0, 0, end * back] for q, back in rows]
    for near, far in zip(points, points[1:]):
        n = np.cross(np.roll(near, -1, 0) - np.roll(near, 1, 0), far - near)
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        n = np.where(n[:, 2:3] * end < 0, -n, n)
        ribbon(parts["Fittings"], np.array([near, far]), np.array([n, n]), color)


def square_lamp(side_, x, y, cell, half_size=(0.078, 0.054)):
    """A rectangular sealed beam in its funnel; `cell` is (x0, x1, y0, y1)."""
    at = S.face(-1)(np.array([x * side_]), np.array([y]))[0] + [0, 0, 0.050]
    headlamp(at, half_size)
    w, h = half_size[0] + 0.013, half_size[1] + 0.013
    funnel(-1, side_, cell, (x - w, x + w, y - h, y + h), 0.044)
    for v in (cell[2] + 0.014, cell[3] - 0.014):
        p = S.face(-1)(np.array([x * side_]), np.array([v]))[0] + [0, 0, 0.011]
        disc(parts["Fittings"], p, [0, 0, -1], 0.0055, 0.003, STEEL, 8, 0.001)


def lens(end, side_, x, y, half_size, color, back=0.020, dome=0.012):
    at = S.face(end)(np.array([x * side_]), np.array([y]))[0] - [0, 0, end * back]
    parts["Lamps"].add(*plain_lens(at, half_size, end, dome), color, PLAIN_LENS)


def bar(end, x0, x1, y0, y1, section=FLAT, color=CHROME, back=0.008, steps=9, part="Fittings", caps=True):
    """A straight piece of trim across the nose or tail, from one point to another."""
    p = S.face(end)(np.linspace(x0, x1, steps), np.linspace(y0, y1, steps)) - [0, 0, end * back]
    sweep(parts[part], p, np.tile([0, 0, float(end)], (steps, 1)), section, color, caps=caps)


def upright_bars(wide, y0, y1, count, color=ARGENT, seed=5, back=0.024, thick=0.0018, dents=(), snapped=(), deep=0.009):
    """A grille's fine bars after some winters of other people's tow hitches:
    `dents` are (x, depth, width), `snapped` which are broken off. Kept shallow: deep ones
    close up into a wall when seen from the side."""
    rng = np.random.default_rng(seed)
    face = S.face(-1)
    for i, x in enumerate(np.linspace(-wide, wide, count)):
        shove = sum(far * np.exp(-((x - at) / over) ** 2) for at, far, over in dents)
        ys = np.linspace(y0, y1, 5 if shove > 0.002 else 2)
        if i in snapped:
            ys = np.linspace(y0, y0 + (y1 - y0) * (0.35 + 0.3 * rng.random()), 2)
        give = np.sin(np.clip((ys - y0) / (y1 - y0), 0, 1) * np.pi)
        a = face(x + shove * 0.5 * give, ys) + np.stack([0 * ys, 0 * ys, back + shove * give], 1)
        a[:, 0] += rng.normal(0, 0.0006)
        sweep(parts["Fittings"], a, np.tile([0, 0, -1.0], (len(ys), 1)), [[-deep, -thick], [0.0, -thick], [0.0022, 0.0], [0.0, thick], [-deep, thick]], color, caps=False)


def hood_lip(reach, count=27, tall=0.008):
    xs = np.linspace(-reach, reach, count)
    p, n = normals_of(S.top, xs, np.full(count, -S.U_END + 0.018), up)
    sweep(parts["Hood"], p, n, [[-0.002, -tall], [0.004, -tall], [0.007, 0.0], [0.004, tall], [-0.002, tall]], CHROME)


def hood_spear(z0, z1, high=0.010):
    """A bright rib down the middle of the hood."""
    zs = np.linspace(z0, z1, 15)
    p, n = normals_of(S.top, np.zeros(15), zs, up)
    sweep(parts["Hood"], p, n, [[-0.003, -0.007], [high * 0.6, -0.004], [high, 0.0], [high * 0.6, 0.004], [-0.003, 0.007]], CHROME)


def dish_cap(part, r=0.080):
    """The plain hub cap of taxis and police cars, over the nuts of a steel wheel."""
    lathe(part, [[r, 0.046], [r + 0.002, 0.052], [r - 0.004, 0.057], [r - 0.014, 0.060], [r - 0.019, 0.066], [0.045, 0.076], [0.022, 0.081], [0.0004, 0.082]], RIM_CHROME, [0.5, 0.8, 1, 0.9, 1, 1, 1, 1], steps=36)


def trim_ring(part):
    """A bright ring pressed into the rim."""
    lathe(part, [[0.2030, 0.1000], [0.1985, 0.1030], [0.1920, 0.1000], [0.1860, 0.0880], [0.1800, 0.0700], [0.1765, 0.0600]], RIM_CHROME, [0.9, 1, 1, 0.9, 0.7, 0.5])


def rally_face(part):
    """A styled steel wheel: five long slots round a deep dish, a bright ring and
    a small cap with the nuts showing round it."""
    radii = [0.000, 0.040, 0.072, 0.084, 0.104, 0.124, 0.150, 0.166, 0.1790]
    depths = [0.044, 0.044, 0.044, 0.052, 0.074, 0.078, 0.066, 0.052, 0.046]
    fine = np.linspace(0, 0.179, 200)
    depth = np.convolve(np.pad(np.interp(fine, radii, depths), 5, "edge"), np.ones(11) / 11, "valid")

    def place(y, z):
        return np.stack([np.interp(np.hypot(y, z), fine, depth), y, z], 1)
    around = np.linspace(0, 2 * np.pi, WHEEL_STEPS, endpoint=False)
    ring = lambda r, step: np.stack([np.cos(around[::step]), np.sin(around[::step])], 1) * r
    slots = []
    for turn in np.linspace(0, 2 * np.pi, 5, endpoint=False) + 0.3:
        far, near = np.linspace(-0.27, 0.27, 5) + turn, np.linspace(0.22, -0.22, 5) + turn
        shape = np.concatenate([np.stack([np.cos(far), np.sin(far)], 1) * 0.152, np.stack([np.cos(near), np.sin(near)], 1) * 0.112])
        slots.append(S.rounded(shape, [0.014, 0.09, 0.09, 0.09, 0.014] * 2, 3))
    v, f, middle = fill(ring(0.179, 1), [(s, True) for s in slots] + [(ring(r, 2), True) for r in (0.084, 0.104)] + [(ring(0.072, 2), True), (ring(0.040, 4), True)], 0.026)
    keep = np.ones(len(middle), bool)
    for slot in slots:
        keep &= ~inside(middle, slot)
    face = lambda q: np.tile([1.0, 0, 0], (len(q), 1))
    p, n = normals_of(place, v[:, 0], v[:, 1], face)
    colors = np.tile(RIM_STEEL, (len(v), 1))
    colors[:, 2] = np.interp(np.hypot(v[:, 0], v[:, 1]), [0, 0.06, 0.08, 0.11, 0.15, 0.179], [0.7, 0.7, 0.6, 1.0, 0.8, 0.35])
    part.add(p, n, f[keep], colors, v * 2.0 + 0.5)
    for slot in slots:
        p, n = outline_on(place, slot, face)
        ribbon(part, np.array([p, p - n * 0.014]), np.array([-inward_of(p, n)] * 2), (0.0, 0.0, 0.40, 0.6), True, np.tile(slot * 2.0 + 0.5, (2, 1)))
    lathe(part, [[0.176, 0.016], [0.0004, 0.014]], RIM_DARK, [0.15, 0.3], steps=28)
    lathe(part, [[0.1740, 0.024], [0.1790, 0.046], [0.1850, 0.070]], RIM_STEEL, [0.3, 0.5, 0.7])
    for turn in np.linspace(0, 2 * np.pi, 5, endpoint=False) + 0.3 + np.pi / 5:
        disc(part, np.array([0.042, np.cos(turn) * 0.0575, np.sin(turn) * 0.0575]), [1.0, 0, 0], 0.0105, 0.018, (0.0, 0.0, 0.9, 0.8), 6, 0.002)
    lathe(part, [[0.0420, 0.042], [0.0405, 0.066], [0.0360, 0.0740], [0.0180, 0.0770], [0.0004, 0.0780]], RIM_CHROME, [0.5, 0.9, 1, 1, 1], steps=20)
    trim_ring(part)


def roof_rack(x, z0, z1, feet, cross, high=0.045):
    """Two bright rails on feet and bars between them, part of the cab so they
    bend with its roof."""
    part = parts["Cabin"]
    roof_ = lambda a, z: S.roof(np.atleast_1d(np.asarray(a, float)), np.atleast_1d(np.asarray(z, float)))
    ring = np.linspace(0, 2 * np.pi, 9)[:-1]
    tube_ = np.stack([np.sin(ring), np.cos(ring)], 1)
    tops = {}
    for way in (-1, 1):
        zs = np.linspace(z0, z1, 15)
        sag = S.smooth(0.0, 0.07, np.linspace(0, 1, 15)) * (1 - S.smooth(0.93, 1.0, np.linspace(0, 1, 15)))
        rail = roof_(np.full(15, x), zs) * [way, 1, 1] + np.stack([np.zeros(15), 0.008 + high * sag, np.zeros(15)], 1)
        tops = dict(z=rail[:, 2], y=rail[:, 1])
        soft_sweep(part, rail, np.tile([0, 1.0, 0], (15, 1)), tube_ * [0.009, 0.012], CHROME)
        for z in feet:
            block(part, (0.026, high + 0.010, 0.060), roof_(x, z)[0] * [way, 1, 1] + [0, high * 0.45, 0], CHROME, 0.008)
    for z in cross:
        xs = np.linspace(-x, x, 9)
        high_ = float(np.interp(z, tops["z"], tops["y"]))
        slat = np.stack([xs, high_ + 0.010 * (1 - (xs / x) ** 2), np.full(9, z)], 1)
        soft_sweep(part, slat, np.tile([0, 1.0, 0], (9, 1)), tube_ * [0.006, 0.014], CHROME)
    # Strips of stainless the luggage once slid on.
    for at in np.linspace(-x * 0.72, x * 0.72, 5):
        zs = np.linspace(z0 + 0.06, z1 - 0.06, 12)
        sweep(part, roof_(np.full(12, at), zs), np.tile([0, 1.0, 0], (12, 1)), [[-0.002, -0.011], [0.004, -0.009], [0.005, 0.0], [0.004, 0.009], [-0.002, 0.011]], CHROME)


def load_floor(z0, z1, y, wide):
    """The bare steel floor behind the seats of a car you can see right into."""
    xs, zs = np.linspace(-wide, wide, 11), np.linspace(z0, z1, 11)
    x, z = (g.ravel() for g in np.meshgrid(xs, zs, indexing="ij"))
    tri = [t for i in range(10) for j in range(10) for t in ((i * 11 + j, i * 11 + j + 1, i * 11 + j + 11), (i * 11 + j + 1, i * 11 + j + 12, i * 11 + j + 11))]
    ribs = 0.006 * (np.arange(121) % 11 % 2)
    parts["Body"].add(np.stack([x, y + ribs, z], 1), np.tile([0, 1.0, 0], (121, 1)), tri, STEEL)
    front = np.stack([xs, np.full(11, y), np.full(11, z0)], 1)
    ribbon(parts["Body"], np.array([front, front + [0, -0.42, -0.04]]), np.tile([0, 0, -1.0], (2, 11, 1)), STEEL, False)
