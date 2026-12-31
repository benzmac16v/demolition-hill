# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/truck.glb: the photoreal trial's tow truck.

    blender -b -P scripts/photoreal/truck_mesh.py -- OUT.glb [AO.png]

It never dents and nothing comes off it (it tows the round), so all its metal
is in Body and Cabin, and all its trim in Fittings: four meshes to draw.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import truck_shape as T  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
import car_mesh as K  # noqa: E402
from car_mesh import *  # noqa: E402,F403

IRON = (0.075, 0.045, 0.030, 0.6)
BUMPER = (0.40, 0.385, 0.34, 0.6)       # white once
LINER = (0.040, 0.039, 0.037, 0.6)      # what's left of the paint in the bed
YELLOW = (0.46, 0.25, 0.022, 0.6)
ALLOY = (0.235, 0.235, 0.232, 0.6)
MARKER = (1.0, 0.549, 0.098, 0.698)
BEACON = (1.0, 0.498, 0.0588, 0.498)

fit = parts["Fittings"]
K.HUNG["Body.wing"] = (0.0, 0.0015, 0.0)
K.HUNG["Body.door"] = (-0.0020, 0.0030, 0.003)
FLOOR = np.array([0.0, 1.0, 0.0])


def arch_well(rear, part, place, chart):
    """The folded lip of a wheel opening and the well behind it."""
    line = S.arch_line(rear)
    line = line[line[:, 1] > S.bottom(line[:, 0]) + 0.004]
    foot = lambda p: [p[0], float(S.bottom(p[0])) + 1e-4]
    line = np.vstack([foot(line[0]), line, foot(line[-1])])
    p, n = outline_on(place, line, right)
    axle = np.array([0, S.AXLE_Y, S.AXLES[int(rear)]])
    hub = (axle - p) * [0, 1, 1]
    hub /= np.linalg.norm(hub, axis=1, keepdims=True)
    inner = p - [0.022, 0, 0]
    flat = S.uv(chart, line[:, 0], line[:, 1])
    ribbon(part, np.array([p, inner]), np.array([hub, hub]), PAINT, False, np.concatenate([flat, flat]))
    well = inner - hub * 0.035
    deep = np.stack([np.full(len(p), 0.56), well[:, 1] + 0.015, well[:, 2]], 1)
    ribbon(part, np.array([inner, well]), np.array([-n, -n]), WELL, False)
    ribbon(part, np.array([well, deep]), np.array([hub, hub]), WELL, False)
    back = np.vstack([deep, [[0.56, -0.56, axle[2]]]])
    part.add(back, np.tile([1.0, 0, 0], (len(back), 1)), [(i, i + 1, len(back) - 1) for i in range(len(back) - 2)], WELL)
    return line


def cab_side():
    """The wing, the door and the corner of the cab."""
    body = half["Body"]
    zs = np.concatenate([np.linspace(-S.U_END, -S.END + S.ROUND, 4), np.linspace(-S.END + S.ROUND, T.CAB_BACK, 56)[1:]])
    real = np.clip(zs, -S.END, S.END)
    top = lambda z: float(S.side_top(np.float64(z), S.strip_width(z)))
    marks = np.sort(np.concatenate([zs, [S.STRIP[0] - 1e-4, S.STRIP[0] + 1e-4]]))[::-1]
    outline = np.concatenate([np.stack([zs, S.bottom(real)], 1), [[u, top(max(u, -S.END))] for u in marks]])
    outline = spaced(outline, 0.05, True)  # its upright ends curve too
    arch = arch_well(False, body, S.side, "side")
    gaps = [np.stack([np.full(18, z), np.linspace(float(S.bottom(z)) + 1e-4, top(z) - 1e-4, 18)], 1) for z in (S.DOOR_FRONT, 0.150)]
    # Nothing may stick out of the outline.
    inside_ = lambda line: line[(line[:, 1] > S.bottom(line[:, 0]) + 0.004) & (line[:, 1] < np.array([top(z) for z in line[:, 0]]) - 0.004)]
    crease = np.stack([zs, S.crease_height(real)], 1)[3:-1]
    lines = [(crease - [0, 0.008], False), (crease + [0, 0.011], False), (arch, False)] + [(gap, False) for gap in gaps]
    for t in (0.0, 0.33, 0.67, 1.0):
        lines.append((np.stack([zs, S.shoulder_height(real) - S.SHOULDER + S.SHOULDER * np.pi / 2 * t], 1), False))
    us = np.linspace(-S.END + S.ROUND + 0.03, T.CAB_BACK - 0.03, 58)
    rows = [S.crease_height(us) + d for d in (0.050, 0.090, -0.036, -0.062, -0.090, -0.118, -0.150, -0.190, -0.240, -0.300, -0.360, -0.405, -0.430, -0.470, -0.530, -0.600, -0.680)]
    rows += [S.bottom(us) + d for d in (0.014, 0.032, 0.055)]
    rows += [np.array([top(u) for u in us]) - 0.025]
    grid = np.concatenate([np.stack([us, r], 1) for r in rows])
    grid = inside_(grid)

    def sort(m):
        name = np.where(m[:, 0] < S.DOOR_FRONT, "Body.wing", np.where(m[:, 0] < 0.150, "Body.door", "Body.corner")).astype(object)
        name[(S.arch_reach(m[:, 0], m[:, 1]) < 0) & (m[:, 0] < -1.0)] = ""
        return name
    skin("side", S.side, outline, lines, right, sort, (0.050, 0.020), grid=grid, seams=gaps)
    for gap in gaps:
        backing(body, S.side, gap, right)
    # The corner is turned in behind the cab.
    ys = np.linspace(float(S.bottom(T.CAB_BACK)), top(T.CAB_BACK), 14)
    p = S.side(np.full(14, T.CAB_BACK), ys)
    ribbon(body, np.array([p, p * [0, 1, 1]]), np.tile([0, 0, 1.0], (2, 14, 1)), WELL, False)


def bed():
    """A box of its own: sides, floor, front wall, tailgate."""
    body = half["Body"]
    a, b = T.BED
    zs = np.concatenate([np.linspace(a, b - S.ROUND, 46), np.linspace(b - S.ROUND, b - S.ROUND + S.ROUND * np.pi / 2, 5)[1:]])
    real = np.clip(zs, a, S.END)
    end = T.BED_TOP
    outline = np.concatenate([np.stack([zs, S.bottom(real)], 1), np.stack([zs[::-1], np.full(len(zs), end)], 1)])
    outline = spaced(outline, 0.035, True)
    arch = arch_well(True, body, T.bed_side, "bed")
    crease = np.stack([zs, S.crease_height(real)], 1)
    foot = T.RAIL - T.BED_ROLL
    roll = T.BED_ROLL * np.pi / 2
    rows = [foot, foot + roll * 0.33, foot + roll * 0.67, foot + roll, foot + roll + 0.058, foot + roll * 1.5 + 0.058]
    lines = [(crease[1:-1] - [0, 0.008], False), (crease[1:-1] + [0, 0.011], False), (arch, False)]
    lines += [(np.stack([zs[1:-1], np.full(len(zs) - 2, r)], 1), False) for r in rows]
    us = np.linspace(a + 0.03, b - S.ROUND - 0.02, 48)
    at = [S.crease_height(us) + d for d in (0.05, 0.10, 0.17, 0.25, 0.34, 0.45, 0.55, 0.585, 0.60, -0.036, -0.062, -0.090, -0.118, -0.150, -0.190, -0.240, -0.300, -0.360, -0.405, -0.430, -0.470, -0.530, -0.600, -0.680)]
    at += [S.bottom(us) + d for d in (0.014, 0.032, 0.055)]
    grid = np.concatenate([np.stack([us, r], 1) for r in at])
    grid = grid[grid[:, 1] > S.bottom(grid[:, 0]) + 0.006]

    def sort(m):
        name = np.full(len(m), "Body", object)
        name[(S.arch_reach(m[:, 0], m[:, 1]) < 0) & (m[:, 0] > 1.0) & (m[:, 1] < 0.3)] = ""
        return name

    def outward(p):
        # Up on the rail, out everywhere else.
        return np.stack([np.where(p[:, 0] > 0.91, 1.0, -1.0), np.where(p[:, 1] > T.RAIL - 0.02, 2.0, -0.05), np.zeros(len(p))], 1)
    skin("bed", T.bed_side, outline, lines, outward, sort, (0.055, 0.03), grid=grid)
    # Its front edge is folded round a wall.
    ys = np.linspace(float(S.bottom(a)), foot, 16)
    p = T.bed_side(np.full(16, a), ys)
    ribbon(body, np.array([p, p * [0, 1, 1]]), np.tile([0, 0, -1.0], (2, 16, 1)), PAINT, False, np.concatenate([S.uv("bed", np.full(16, a + 0.004), ys)] * 2))
    # The inner skin, down from the rail to the floor, with a post at each stake pocket.
    inner = float(T.bed_side(np.array([1.0]), np.array([end]))[0, 0])
    q = np.array([[[inner, T.RAIL - T.BED_ROLL, z] for z in (a, b)], [[inner + 0.012, T.DECK, z] for z in (a, b)]])
    ribbon(body, q, np.tile([-1.0, 0, 0], (2, 2, 1)), LINER, False)
    for z in (0.62, 1.62, 2.62):
        block(body, (0.030, 0.42, 0.085), np.array([inner + 0.004, T.DECK + 0.21, z]), LINER, 0.008)
        block(body, (0.036, 0.004, 0.062), np.array([inner + 0.026, T.RAIL + 0.0005, z]), BLACK, 0.001)
    # The box over the wheel.
    block(body, (0.24, 0.17, 0.92), np.array([inner - 0.10, T.DECK + 0.085, S.AXLES[1]]), LINER, 0.045)
    # Floor: pressed ribs along it.
    xs, ys = [], []
    for i in range(6):
        x = 0.075 + i * 0.150
        for dx, dy in ((-0.060, 0.0), (-0.050, 0.013), (0.050, 0.013), (0.060, 0.0)):
            xs.append(x + dx)
            ys.append(T.DECK + dy)
    row = np.stack([xs, ys, np.full(len(xs), a + 0.02)], 1)
    ribbon(body, np.array([row, row * [1, 1, 0] + [0, 0, b - 0.03]]), np.tile(FLOOR, (2, len(xs), 1)), LINER, False)


def bed_ends():
    body = parts["Body"]
    a, b = T.BED
    wide = float(T.bed_side(np.array([1.0]), np.array([T.BED_TOP]))[0, 0])
    # The wall behind the cab, seen over the gap from both sides.
    block(body, (wide * 2 + 0.03, T.RAIL - T.DECK, 0.030), np.array([0, (T.RAIL + T.DECK) / 2, a + 0.020]), PAINT, 0.008, uv=S.uv("gate", 0.3, 0.5))
    tube(body, [[-wide, T.RAIL - 0.008, a + 0.022], [wide, T.RAIL - 0.008, a + 0.022]], 0.022, PAINT, 10)
    # Tail: the panel under the gate and the posts beside it, one sheet.
    slot = 0.800
    ys = np.linspace(-0.40, T.RAIL - T.BED_ROLL, 36)
    edge = T.bed_side(np.full(36, S.END - S.ROUND + S.ROUND * np.pi / 2), ys)[:, :2]
    post = np.stack([np.linspace(edge[-1, 0], slot, 6)[1:], np.full(5, ys[-1] + 0.004)], 1)
    drop = np.stack([np.full(9, slot), np.linspace(ys[-1] + 0.004, 0.400, 10)[1:]], 1)
    half_ = np.concatenate([edge, post, drop])
    sill = np.stack([np.linspace(slot, -slot, 25)[1:-1], np.full(23, 0.400)], 1)
    low = np.stack([np.linspace(-edge[0, 0], edge[0, 0], 26)[1:-1], np.full(24, ys[0])], 1)
    outline = np.concatenate([half_, sill, half_[::-1] * [-1, 1], low])
    flat = lambda x, y: np.stack([x, y, np.full(np.shape(x), S.END)], -1)
    skin("tail", flat, outline, [], toward(1), lambda m: ["Body"] * len(m))
    # The gate stands in its slot: a frame, a sunken panel with two folds.
    gate = lambda x, y: np.stack([x, y, S.END + 0.004 - 0.016 * sunk(x, y) + 0.007 * folds(x, y)], -1)
    x1, y0, y1 = slot - 0.006, T.DECK + 0.004, T.RAIL + 0.006
    ring = lambda d, r: spaced(S.rounded([[-x1 + d, y0 + d], [x1 - d, y0 + d], [x1 - d, y1 - d], [-x1 + d, y1 - d]], r, 3), 0.07, True)
    loops = [(ring(d, r), True) for d, r in ((0.052, 0.03), (0.066, 0.025))]
    rows = [(np.stack([np.linspace(-0.66, 0.66, 20), np.full(20, y)], 1), False) for y in (0.560, 0.574, 0.606, 0.620, 0.650, 0.664, 0.696, 0.710)]
    skin("gate", gate, ring(0.0, 0.012), loops + rows, toward(1), lambda m: ["Body"] * len(m), 0.07, rim=True)
    back = [[-x1, y0, S.END - 0.045], [x1, y0, S.END - 0.045], [x1, y1, S.END - 0.045], [-x1, y1, S.END - 0.045]]
    body.add(back, np.tile([0, 0, -1.0], (4, 1)), [(0, 1, 2), (0, 2, 3)], LINER)
    top_ = np.array([[[x, y1 - 0.005, S.END - 0.002], [x, y1 - 0.005, S.END - 0.045]] for x in np.linspace(-x1, x1, 5)]).transpose(1, 0, 2)
    ribbon(body, top_, np.tile(FLOOR, (2, 5, 1)), PAINT, False, S.uv("gate", 0.2, y1 - 0.02))
    block(body, (1.62, 0.050, 0.040), np.array([0, 0.392, S.END - 0.035]), LINER, 0.004)
    # Handle, chains.
    block(fit, (0.21, 0.050, 0.012), np.array([0, y1 - 0.075, S.END - 0.006]), RUBBER, 0.004)
    block(fit, (0.150, 0.020, 0.020), np.array([0, y1 - 0.066, S.END + 0.004]), CHROME, 0.006)
    for side_ in (-1, 1):
        links = np.array([[side_ * (slot + 0.02), 0.800, S.END - 0.06], [side_ * (slot - 0.05), 0.71, S.END - 0.075], [side_ * (slot - 0.03), 0.62, S.END - 0.055]])
        tube(fit, links, 0.006, STEEL, 5)
    # Lamps in the posts, a plate, reflectors.
    for side_ in (-1, 1):
        x = side_ * 0.874
        for y, tall, color in ((0.690, 0.056, TAILLIGHT), (0.592, 0.038, TURN), (0.512, 0.036, REVERSE)):
            parts["Lamps"].add(*plain_lens(np.array([x, y, S.END - 0.002]), (0.052, tall), 1, 0.012), color, PLAIN_LENS)
        edge_ = S.rounded([[x - 0.060, 0.466], [x + 0.060, 0.466], [x + 0.060, 0.756], [x - 0.060, 0.756]], 0.012, 3)
        ring_ = np.stack([edge_[:, 0], edge_[:, 1], np.full(len(edge_), S.END)], 1)
        sweep(fit, ring_, np.tile([0, 0, 1.0], (len(ring_), 1)), [[-0.004, -0.007], [0.010, -0.007], [0.013, 0.0], [0.010, 0.006], [-0.004, 0.006]], CHROME, True)
    block(fit, (0.31, 0.155, 0.006), np.array([-0.40, 0.200, S.END - 0.006]), (0.42, 0.42, 0.39, 0.6), 0.002)


def sunk(x, y):
    x1, y0, y1 = 0.794, T.DECK + 0.004, T.RAIL + 0.006
    d = np.minimum(x1 - np.abs(x), np.minimum(y - y0, y1 - y))
    return S.smooth(0.052, 0.066, d)


def folds(x, y):
    ridge = lambda m: S.smooth(m - 0.030, m - 0.016, y) * (1 - S.smooth(m + 0.016, m + 0.030, y))
    return (ridge(0.590) + ridge(0.680)) * (1 - S.smooth(0.62, 0.68, np.abs(x)))


def front():
    face = S.face(-1)
    for side_ in (-1, 1):
        at = face(np.array([0.669 * side_]), np.array([0.0425]))[0] + [0, 0, 0.036]
        headlamp(at, (0.128, 0.064))
        # A flat dull surround, wrinkled where something leaned on it.
        for y in (-0.062, 0.148):
            xs = np.linspace(0.505, 0.862, 7) * side_
            p = face(xs, np.full(7, y)) + [0, 0, 0.026]
            sweep(fit, p, np.tile([0, 0, -1.0], (7, 1)), [[-0.02, -0.036], [0.0, -0.036], [0.004, 0.0], [0.0, 0.036], [-0.02, 0.036]], ARGENT)
        for x in (0.522, 0.836):
            p = face(np.array([x, x]) * side_, np.array([-0.095, 0.180])) + [0, 0, 0.024]
            sweep(fit, p, np.tile([0, 0, -1.0], (2, 1)), [[-0.02, -0.024], [0.002, -0.022], [0.004, 0.0], [0.002, 0.022], [-0.02, 0.024]], ARGENT)
    # Four heavy pressed bars, one of them no longer straight.
    for i, y in enumerate((-0.070, 0.005, 0.080, 0.155)):
        xs = np.linspace(-0.494, 0.494, 21)
        knock = 0.030 * np.exp(-(((xs - 0.16) / 0.09) ** 2)) if i == 1 else 0 * xs
        p = face(xs, y - 0.4 * knock) + np.stack([0 * xs, 0 * xs, 0.012 + knock], 1)
        sweep(fit, p, np.tile([0, 0, -1.0], (21, 1)), [[-0.030, -0.015], [0.0, -0.015], [0.006, -0.006], [0.006, 0.006], [0.0, 0.015], [-0.030, 0.015]], ARGENT)
    for x in (-0.25, 0.0, 0.25):
        p = face(np.array([x, x]), np.array([-0.100, 0.185])) + [0, 0, 0.040]
        sweep(fit, p, np.tile([0, 0, -1.0], (2, 1)), [[-0.010, -0.007], [0.0, -0.007], [0.0, 0.007], [-0.010, 0.007]], RUBBER)
    radiator(fit, 0.49)
    wipers(((-0.72, -0.10), (0.02, 0.64)))
    aerial(-1.60, 0.955)
    fit.take(parts["WingFR"])
    parts["WingFR"] = Part()


def bumpers():
    h = 0.100
    section = [[-0.070, h - 0.004], [-0.006, h], [0.016, h - 0.005], [0.026, h - 0.018], [0.026, 0.022], [0.012, 0.010], [0.012, -0.010], [0.026, -0.022], [0.026, -h + 0.018], [0.016, -h + 0.005], [-0.006, -h], [-0.070, -h + 0.004], [-0.070, -h + 0.012], [0.004, -h + 0.014], [0.004, h - 0.014], [-0.070, h - 0.012]]
    for end, name in ((-1, "FrontBumper"), (1, "RearBumper")):
        p, n = bumper_path(end, 3.022, 1.012, 0.10)
        p = p + [0, -0.270, 0]
        sec = np.array(section) * [1, 1 if np.cross(np.gradient(p, axis=0)[10], n[10])[1] > 0 else -1]
        soft_sweep(fit, p, n, sec, BUMPER if end < 0 else DARKER)
        for side_ in (-1, 1):
            for bx in (0.30, 0.52):
                disc(fit, np.array([bx * side_, -0.215, end * (3.022 - 0.030 * (bx / 1.012) ** 2 + 0.025)]), [0, 0, end], 0.013, 0.008, STEEL, 12, 0.004)
            at = np.array([0.46 * side_, -0.290, 0.0])
            tube(fit, [at + [0, 0, end * 2.60], at + [0, 0, end * 3.0]], 0.035, IRON, 8)
            if end < 0:
                at = np.array([0.750 * side_, -0.270, -(3.022 - 0.030 * (0.750 / 1.012) ** 2 + 0.018)])
                parts["Lamps"].add(*plain_lens(at, (0.068, 0.025), -1), TURN, PLAIN_LENS)
                # Two hooks to be pulled out by.
                hook = np.array([0.40 * side_, -0.395, -2.96])
                tube(fit, [hook + [0, 0, 0.25], hook, hook + [0, 0.020, -0.050], hook + [0, 0.058, -0.055], hook + [0, 0.072, -0.020]], 0.013, YELLOW, 8)
    # The step along the top of the rear one, its tread worn shiny.
    block(fit, (1.50, 0.010, 0.120), np.array([0.0, -0.166, 2.975]), STEEL, 0.004)
    for x in np.linspace(-0.68, 0.68, 18):
        block(fit, (0.050, 0.006, 0.010), np.array([x, -0.159, 2.975]), STEEL, 0.002)
    # The hitch: a square bar out of the frame and the ball the trailer sits on.
    block(fit, (0.075, 0.075, 0.55), np.array([0, -0.372, 2.90]), IRON, 0.010)
    block(fit, (0.090, 0.022, 0.160), np.array([0, -0.322, 3.125]), IRON, 0.008)
    disc(fit, np.array([0, -0.312, 3.150]), [0, 1, 0], 0.016, 0.030, STEEL, 12)
    ball = np.array([[0.028 * np.sin(a), -0.250 - 0.028 * np.cos(a)] for a in np.linspace(0.3, np.pi, 8)])
    turn = np.linspace(0, 2 * np.pi, 16, endpoint=False)
    rows = np.array([np.stack([np.cos(turn) * r, np.full(16, y), 3.150 + np.sin(turn) * r], 1) for r, y in ball])
    ribbon(fit, rows, rows - [0, -0.250, 3.150], CHROME)


DARKER = (0.055, 0.054, 0.052, 0.6)


def mirrors():
    """Tall ones on arms, to see past the trailer."""
    glass = (0.62, 0.64, 0.66, 0.8)
    side_part = Part()
    at = np.array([1.135, 0.530, -1.285])
    for y in (0.455, 0.610):
        door = S.cab_side(np.array([-1.18]), np.array([max(y, 0.45)]))[0]
        tube(side_part, [door, at + [0, y - 0.530, 0.012]], 0.008, CHROME, 7)
    tube(side_part, [at + [0, -0.100, 0.012], at + [0, 0.105, 0.012]], 0.008, CHROME, 7)
    block(side_part, (0.150, 0.215, 0.034), at, CHROME, 0.014)
    block(side_part, (0.134, 0.198, 0.004), at + [0, 0, 0.0175], glass, 0.001)
    half["Cabin"].take(side_part)


def rack():
    """The rack that guards the back window, with the beacon on it."""
    roof = float(S.cab_y(1.0)) + 0.045
    z, wide = 0.430, 0.860
    for side_ in (-1, 1):
        tube(fit, [[side_ * wide, T.RAIL - 0.01, z], [side_ * wide, roof - 0.05, z], [side_ * (wide - 0.05), roof, z]], 0.028, LINER, 10)
        block(fit, (0.11, 0.012, 0.09), np.array([side_ * wide, T.RAIL + 0.006, z + 0.012]), LINER, 0.004)
    for y in (1.035, roof):
        tube(fit, [[-wide + 0.04, y, z], [wide - 0.04, y, z]], 0.026, LINER, 10)
    for x in np.linspace(-0.70, 0.70, 11):
        tube(fit, [[x, 1.035, z], [x, roof, z]], 0.008, LINER, 6)
    block(fit, (0.20, 0.018, 0.20), np.array([0, roof + 0.035, z]), LINER, 0.004)
    # A dome turned out of one piece of amber plastic.
    turn = np.linspace(0, 2 * np.pi, 20, endpoint=False)
    rows, ns = [], []
    for r, y, up_ in ((0.070, 1.328, 0.1), (0.070, 1.350, 0.1), (0.066, 1.400, 0.15), (0.057, 1.436, 0.5), (0.034, 1.455, 1.4), (0.001, 1.460, 9.0)):
        rows.append(np.stack([np.cos(turn) * r, np.full(20, y), z + np.sin(turn) * r], 1))
        ns.append(np.stack([np.cos(turn), np.full(20, up_), np.sin(turn)], 1))
    ribbon(parts["Lamps"], np.array(rows), np.array(ns), BEACON, True, PLAIN_LENS)
    disc(fit, np.array([0, 1.318, z]), [0, 1, 0], 0.076, 0.012, CHROME, 20)
    for x in (-0.45, -0.15, 0.15, 0.45):
        front_ = S.roof(np.array([x]), np.array([-1.030]))[0]
        block(fit, (0.116, 0.014, 0.070), front_ + [0, 0.004, 0], CHROME, 0.004)
        block(parts["Lamps"], (0.098, 0.032, 0.052), front_ + [0, 0.024, 0], MARKER, 0.012, uv=PLAIN_LENS)


def load():
    """What a recovery truck carries, all of it lower than the bed's sides."""
    deck = T.DECK + 0.013
    # Toolbox across the front, its lid sprung.
    block(fit, (1.50, 0.330, 0.40), np.array([0, deck + 0.165, 0.68]), ALLOY, 0.012)
    block(fit, (1.53, 0.026, 0.43), np.array([0, deck + 0.350, 0.682]), ALLOY, 0.008, [[1, 0, 0], [0, 0.9998, -0.02], [0, 0.02, 0.9998]])
    for x in (-0.45, 0.45):
        block(fit, (0.09, 0.050, 0.014), np.array([x, deck + 0.290, 0.886]), STEEL, 0.004)
    # The boom, folded down along the bed, and its winch.
    tip = np.array([0, 0.785, 2.66])
    for side_ in (-1, 1):
        foot = np.array([0.34 * side_, 0.555, 1.24])
        tube(fit, [foot, foot * 0.5 + tip * 0.5 + [0.03 * side_, 0, 0], tip + [0.045 * side_, 0, 0]], 0.036, YELLOW, 10)
        block(fit, (0.055, 0.21, 0.20), np.array([0.34 * side_, deck + 0.10, 1.22]), YELLOW, 0.010)
    tube(fit, [[-0.20, 0.655, 1.86], [0.20, 0.655, 1.86]], 0.022, YELLOW, 8)
    disc(fit, tip + [-0.055, 0, 0], [1, 0, 0], 0.060, 0.110, IRON, 18)
    disc(fit, np.array([-0.20, 0.555, 1.24]), [1, 0, 0], 0.062, 0.400, (0.115, 0.108, 0.100, 0.6), 18)
    for x in (-0.205, 0.195):
        disc(fit, np.array([x, 0.555, 1.24]), [1, 0, 0], 0.100, 0.012, IRON, 22)
    tube(fit, [[0.02, 0.615, 1.25], tip + [0, 0.055, -0.03], tip + [0, 0.052, 0.03], tip + [0, -0.06, 0.070], tip + [0, -0.20, 0.070]], 0.007, (0.13, 0.125, 0.12, 0.6), 6)
    tube(fit, [tip + [0, -0.20, 0.070], tip + [0, -0.255, 0.070], tip + [0, -0.285, 0.040], tip + [0, -0.270, 0.005], tip + [0, -0.235, 0.0]], 0.014, IRON, 8)
    # A heap of chain in the corner.
    rng = np.random.default_rng(3)
    a = np.linspace(0, 6 * np.pi, 60)
    r = 0.13 - 0.05 * a / a[-1] + rng.normal(0, 0.010, 60)
    tube_ = np.stack([-0.52 + np.cos(a) * r, deck + 0.012 + 0.045 * a / a[-1] + rng.normal(0, 0.004, 60), 2.45 + np.sin(a) * r * 1.3], 1)
    up_ = np.tile(FLOOR, (60, 1))
    turn = np.linspace(0, 2 * np.pi, 6, endpoint=False)
    soft_sweep(fit, tube_, up_, np.stack([np.cos(turn), np.sin(turn)], 1) * 0.013, IRON)


cab_side()
build_top()
build_ends(False)
build_cab()
bed()
bed_ends()
handles()
half["Body"].take(half["WingF"])
half["WingF"] = Part()
# Side marker lamps, on the wing and the bed.
for z, y, color, place in ((-2.60, 0.090, AMBER, S.side), (2.72, 0.090, RED, T.bed_side)):
    at, n = outline_on(place, np.array([[z, y]]), right)
    block(half["Body"], (0.010, 0.056, 0.136), at[0], CHROME, 0.003)
    block(half["Body"], (0.018, 0.042, 0.122), at[0] + n[0] * 0.002, color, 0.004)
front()
bumpers()
mirrors()
rack()
load()
tube(fit, [[0.62, -0.46, 1.00], [0.62, -0.46, 1.15], [0.80, -0.47, 1.23], [0.985, -0.48, 1.25]], 0.032, (0.16, 0.10, 0.07, 0.6), 12)
parts["Body"].take(parts["Hood"])
parts["Hood"] = Part()
finish("Demo Hill truck_mesh.py", {})
