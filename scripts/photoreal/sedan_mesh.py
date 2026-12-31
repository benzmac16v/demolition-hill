# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/sedan.glb: the photoreal trial's sedan.

    blender -b -P scripts/photoreal/sedan_mesh.py -- OUT.glb [AO.png]

Blender is used for its triangulator and, with a second argument, for baking
ambient occlusion in Cycles; the shapes are all in sedan_shape.py. Vertex
colours say what a surface is, for car_paint_photo.gdshader: alpha 1 paint, 0.8
chrome, 0.6 plastic or rubber (in the vertex's own colour), 0.33 bare rust,
0 flat black.
"""
import os
import sys

import numpy as np
from mathutils import Vector
from mathutils.geometry import delaunay_2d_cdt

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sedan_shape as S  # noqa: E402
from glb import write_glb  # noqa: E402

PAINT = (1.0, 1.0, 1.0, 1.0)
CHROME = (0.78, 0.78, 0.80, 0.8)
BLACK = (0.0, 0.0, 0.0, 0.0)
RUBBER = (0.022, 0.022, 0.022, 0.6)
PLASTIC = (0.045, 0.045, 0.047, 0.6)
ARGENT = (0.150, 0.150, 0.152, 0.6)     # silver-painted plastic, gone dull
STEEL = (0.16, 0.14, 0.125, 0.6)
AMBER = (0.75, 0.24, 0.02, 0.6)
RED = (0.45, 0.015, 0.012, 0.6)
HEADLIGHT = (1.0, 0.95, 0.85, 0.55)
TAILLIGHT = (0.9, 0.04, 0.03, 0.4)
REVERSE = (0.95, 0.95, 0.9, 0.03)
TURN = (1.0, 0.5, 0.08, 0.15)
PLAIN_LENS = (9.0, 9.0)
BLANK = tuple(S.uv("blank", 0.15, 0.15))


class Part:
    """A growing triangle mesh."""

    def __init__(self):
        self.p, self.n, self.c, self.uv, self.tri = [], [], [], [], []
        self.count = 0

    def add(self, p, n, tri, color, uv=BLANK):
        p, n = np.asarray(p, float), np.asarray(n, float)
        tri = np.asarray(tri, int).reshape(-1, 3)
        n = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        # Counter-clockwise seen from where the normals point.
        flat = np.cross(p[tri[:, 1]] - p[tri[:, 0]], p[tri[:, 2]] - p[tri[:, 0]])
        flip = (flat * n[tri].sum(1)).sum(1) < 0
        tri = np.where(flip[:, None], tri[:, ::-1], tri)
        tri = tri[np.linalg.norm(flat, axis=1) > 1e-10]
        self.p.append(p)
        self.n.append(n)
        self.c.append(np.broadcast_to(np.asarray(color, float), (len(p), 4)))
        self.uv.append(np.broadcast_to(np.asarray(uv, float), (len(p), 2)))
        self.tri.append(tri + self.count)
        self.count += len(p)

    def take(self, other, mirror=False):
        m = np.array([-1.0 if mirror else 1.0, 1.0, 1.0])
        for p, n, c, uv in zip(other.p, other.n, other.c, other.uv):
            self.p.append(p * m)
            self.n.append(n * m)
            self.c.append(c)
            self.uv.append(uv)
        for tri in other.tri:
            self.tri.append((tri[:, ::-1] if mirror else tri) + self.count)
        self.count += other.count

    def arrays(self):
        p, n, c, uv, tri = (np.concatenate(x) for x in (self.p, self.n, self.c, self.uv, self.tri))
        used = np.unique(tri)
        back = np.full(len(p), -1)
        back[used] = np.arange(len(used))
        return p[used], n[used], c[used], uv[used], back[tri]


# --- Skins --------------------------------------------------------------------------

def inside(points, outline):
    x, y = points[:, 0], points[:, 1]
    hit = np.zeros(len(points), bool)
    a = outline
    b = np.roll(outline, -1, 0)
    for (x1, y1), (x2, y2) in zip(a, b):
        cross = (y1 > y) != (y2 > y)
        if not cross.any():
            continue
        hit ^= cross & (x < (x2 - x1) * (y - y1) / (y2 - y1 if y2 != y1 else 1e-12) + x1)
    return hit


def spaced(line, step, closed=False):
    """The same line with points no further apart than `step`."""
    line = np.asarray(line, float)
    out = []
    pairs = zip(line, np.roll(line, -1, 0)) if closed else zip(line[:-1], line[1:])
    for a, b in pairs:
        n = max(1, int(np.ceil(np.linalg.norm(b - a) / step - 1e-6)))
        out += [a + (b - a) * i / n for i in range(n)]
    if not closed:
        out.append(line[-1])
    return np.array(out)


def fill(outline, lines, step, clear=0.55, grid=None):
    """Triangulates a drawing: `outline` and `lines` become edges, with an even
    grid of points (or `grid`) between them. Returns points and triangles inside it."""
    pts, edges = [], []

    def line(points, closed):
        at = len(pts)
        pts.extend(points)
        n = len(points)
        edges.extend((at + i, at + (i + 1) % n) for i in range(n if closed else n - 1))

    line(outline, True)
    for points, closed in lines:
        line(points, closed)
    fixed = np.array(pts)
    lo, hi = fixed.min(0), fixed.max(0)
    sx, sy = (step, step) if np.isscalar(step) else step
    if grid is None:
        gx = np.arange(lo[0] + sx / 2, hi[0], sx)
        gy = np.arange(lo[1] + sy / 2, hi[1], sy)
        grid = np.stack(np.meshgrid(gx, gy, indexing="ij"), -1).reshape(-1, 2)
    grid = grid[inside(grid, np.asarray(outline))]
    scale = np.array([sx, sy])
    near = np.concatenate([(((g[:, None] - fixed) / scale) ** 2).sum(-1).min(1) for g in np.array_split(grid, max(1, len(grid) // 500))]) if len(grid) else np.zeros(0)
    grid = grid[near > clear**2]
    everything = [Vector(p) for p in np.concatenate([fixed, grid])]
    v, _, f, *_ = delaunay_2d_cdt(everything, edges, [], 0, 1e-6)
    v = np.array([tuple(p) for p in v])
    f = np.array([t for t in f if len(t) == 3], int)
    middle = v[f].mean(1)
    keep = inside(middle, np.asarray(outline))
    return v, f[keep], middle[keep]


def normals_of(place, a, b, outward):
    e = 6e-4
    n = np.cross(place(a + e, b) - place(a - e, b), place(a, b + e) - place(a, b - e))
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    p = place(a, b)
    out = outward(p)
    n[(n * out).sum(1) < 0] *= -1
    return p, n


def ribbon(part, p, n, color, closed=True, uv=BLANK):
    """Joins rows of points (rows, along, 3), with a normal each, into a strip."""
    rows, along = p.shape[:2]
    tri = []
    for r in range(rows - 1):
        for i in range(along if closed else along - 1):
            j = (i + 1) % along
            a, b, c, d = r * along + i, r * along + j, (r + 1) * along + i, (r + 1) * along + j
            tri += [(a, b, c), (b, d, c)]
    part.add(p.reshape(-1, 3), n.reshape(-1, 3), tri, color, uv)


def sweep(part, path, normal, section, color, closed=False, caps=True):
    """Runs `section` ([out, across] points, closed) along a path on a surface."""
    path, normal = np.asarray(path, float), np.asarray(normal, float)
    ahead = np.roll(path, -1, 0) - np.roll(path, 1, 0) if closed else np.gradient(path, axis=0)
    ahead /= np.linalg.norm(ahead, axis=1, keepdims=True)
    normal = normal - (normal * ahead).sum(1, keepdims=True) * ahead
    normal /= np.linalg.norm(normal, axis=1, keepdims=True)
    across = np.cross(ahead, normal)
    sec = np.asarray(section, float)
    area = 0.5 * np.sum(sec[:, 0] * np.roll(sec[:, 1], -1) - np.roll(sec[:, 0], -1) * sec[:, 1])
    rows_p, rows_n = [], []
    for k in range(len(sec)):
        q, r = sec[k], sec[(k + 1) % len(sec)]
        d = r - q
        m = np.array([d[1], -d[0]]) * np.sign(area)
        m /= max(np.linalg.norm(m), 1e-9)
        for end in (q, r):
            rows_p.append(path + normal * end[0] + across * end[1])
            rows_n.append(normal * m[0] + across * m[1])
    for k in range(len(sec)):
        ribbon(part, np.array(rows_p[2 * k:2 * k + 2]), np.array(rows_n[2 * k:2 * k + 2]), color, closed)
    if caps and not closed:
        for i, way in ((0, -1), (-1, 1)):
            p = path[i] + normal[i] * sec[:, :1] + across[i] * sec[:, 1:]
            part.add(p, np.repeat([ahead[i] * way], len(p), 0), [(0, k, k + 1) for k in range(1, len(p) - 1)], color)


def soft_sweep(part, path, normal, section, color, closed=False):
    """The same with a smooth section, for bumpers and tubes."""
    path, normal = np.asarray(path, float), np.asarray(normal, float)
    ahead = np.roll(path, -1, 0) - np.roll(path, 1, 0) if closed else np.gradient(path, axis=0)
    ahead /= np.linalg.norm(ahead, axis=1, keepdims=True)
    normal = normal - (normal * ahead).sum(1, keepdims=True) * ahead
    normal /= np.linalg.norm(normal, axis=1, keepdims=True)
    across = np.cross(ahead, normal)
    sec = np.asarray(section, float)
    area = 0.5 * np.sum(sec[:, 0] * np.roll(sec[:, 1], -1) - np.roll(sec[:, 0], -1) * sec[:, 1])
    d = np.roll(sec, -1, 0) - np.roll(sec, 1, 0)
    m = np.stack([d[:, 1], -d[:, 0]], 1) * np.sign(area)
    m /= np.linalg.norm(m, axis=1, keepdims=True)
    p = np.array([path + normal * s[0] + across * s[1] for s in np.vstack([sec, sec[:1]])])
    n = np.array([normal * s[0] + across * s[1] for s in np.vstack([m, m[:1]])])
    ribbon(part, p, n, color, closed)
    if not closed:
        for i, way in ((0, -1), (-1, 1)):
            q = path[i] + normal[i] * sec[:, :1] + across[i] * sec[:, 1:]
            part.add(q, np.repeat([ahead[i] * way], len(q), 0), [(0, k, k + 1) for k in range(1, len(q) - 1)], color)


def tube(part, points, radius, color, sides=8):
    path = np.asarray(points, float)
    ahead = path[-1] - path[0]
    up = np.array([0.0, 1.0, 0.0]) if abs(ahead[1]) < 0.9 * np.linalg.norm(ahead) else np.array([1.0, 0.0, 0.0])
    a = np.linspace(0, 2 * np.pi, sides, endpoint=False)
    soft_sweep(part, path, np.repeat([up], len(path), 0), np.stack([np.cos(a), np.sin(a)], 1) * radius, color)


def block(part, size, at, color, radius=0.004, turn=None, uv=None):
    """A box with rolled edges."""
    half = np.asarray(size, float) / 2
    r = min(radius, half.min() * 0.95)
    lines = [np.array([-h, -(h - r), h - r, h]) for h in half]
    turn = np.eye(3) if turn is None else np.asarray(turn)
    for axis in range(3):
        for sign in (-1, 1):
            i, j = [k for k in range(3) if k != axis]
            a, b = np.meshgrid(lines[i], lines[j], indexing="ij")
            p = np.zeros((16, 3))
            p[:, axis] = sign * half[axis]
            p[:, i], p[:, j] = a.ravel(), b.ravel()
            core = np.clip(p, -(half - r), half - r)
            n = p - core
            n /= np.linalg.norm(n, axis=1, keepdims=True)
            tri = [t for x in range(3) for y in range(3) for t in ((x * 4 + y, x * 4 + y + 1, x * 4 + y + 4), (x * 4 + y + 1, x * 4 + y + 5, x * 4 + y + 4))]
            part.add((core + n * r) @ turn.T + at, n @ turn.T, tri, color, BLANK if uv is None else uv)


def disc(part, at, axis, radius, height, color, sides=20, dome=0.0):
    """A short cylinder standing on a surface, its top domed by `dome`."""
    axis = np.asarray(axis, float) / np.linalg.norm(axis)
    side = np.cross(axis, [0, 1, 0] if abs(axis[1]) < 0.9 else [1, 0, 0])
    side /= np.linalg.norm(side)
    other = np.cross(axis, side)
    a = np.linspace(0, 2 * np.pi, sides, endpoint=False)
    ring = np.cos(a)[:, None] * side + np.sin(a)[:, None] * other
    ribbon(part, np.array([at + ring * radius, at + ring * radius + axis * height]), np.array([ring, ring]), color)
    rows = [1.0, 0.6, 0.0]
    p = np.array([at + ring * radius * f + axis * (height + dome * (1 - f * f)) for f in rows])
    n = np.array([axis + ring * f * (2 * dome / radius) for f in rows])
    ribbon(part, p, n, color)


def outline_on(place, outline, outward):
    outline = np.asarray(outline, float)
    return normals_of(lambda a, b: place(a, b), outline[:, 0], outline[:, 1], outward)


def right(p):
    # The side chart runs on over the wings at the top and under the sill.
    return np.stack([np.ones(len(p)), np.where(p[:, 1] > 0, 0.6, -0.6), np.zeros(len(p))], 1)


def up(p):
    return np.stack([p[:, 0] * 0.4, np.ones(len(p)), np.sign(p[:, 2]) * 0.5], 1)


def toward(end):
    return lambda p: np.tile([0.0, 0.0, float(end)], (len(p), 1))


# --- The car ------------------------------------------------------------------------

STEP = 0.062
parts = {name: Part() for name in ("Body", "Cabin", "Hood", "Trunk", "WingFR", "WingRR", "FrontBumper", "FrontBumperLamps", "RearBumper", "Fittings", "Lamps", "MirrorL", "Exhaust")}
half = {name: Part() for name in ("Body", "Cabin", "WingF", "WingR")}   # the right side, mirrored later


WELL = (0.030, 0.027, 0.024, 0.6)     # undersealed steel
FLANGE = 0.020                        # how far a panel's edge is turned in


def hem(part, p, n, edges, color, uv):
    """Turns the edges of a panel inwards, so a gap shows the metal's thickness."""
    a, b = p[edges[:, 0]], p[edges[:, 1]]
    side_ = np.cross(b - a, n[edges[:, 0]])
    side_ /= np.maximum(np.linalg.norm(side_, axis=1, keepdims=True), 1e-9)
    count = len(edges)
    q = np.concatenate([a, b, a - n[edges[:, 0]] * FLANGE, b - n[edges[:, 1]] * FLANGE])
    i = np.arange(count)
    tri = np.concatenate([np.stack([i, i + count, i + 2 * count], 1), np.stack([i + count, i + 3 * count, i + 2 * count], 1)])
    part.add(q, np.tile(side_, (4, 1)), tri, color, np.concatenate([uv[edges[:, 0]], uv[edges[:, 1]]] * 2))


def backing(part, place, line, outward, closed=False):
    """A dark strip behind a gap, or daylight would show through it."""
    p, n = outline_on(place, line, outward)
    ahead = np.roll(p, -1, 0) - np.roll(p, 1, 0) if closed else np.gradient(p, axis=0)
    across = np.cross(ahead, n)
    across /= np.linalg.norm(across, axis=1, keepdims=True)
    low = p - n * (FLANGE - 0.001)
    ribbon(part, np.array([low - across * 0.012, low + across * 0.012]), np.array([n, n]), BLACK, closed)


def off_line(points, line):
    """Distance from points to a polyline."""
    best = np.full(len(points), 9.0)
    for a, b in zip(line[:-1], line[1:]):
        d = b - a
        t = np.clip(((points - a) @ d) / max(d @ d, 1e-12), 0, 1)
        best = np.minimum(best, np.linalg.norm(points - a - t[:, None] * d, axis=1))
    return best


# How far panels stand out at their front, at their back, and per metre of height.
HUNG = {"Body.front": (-0.0015, 0.0030, 0.003), "Body.rear": (-0.0025, 0.0015, -0.004), "WingF": (0.0, 0.0010, 0.0), "Hood": (0.0010, 0.0045, 0.0), "Trunk": (0.0030, 0.0, 0.0)}


def skin(chart, place, outline, lines, outward, sort, step=STEP, swap=False, grid=None, seams=(), rim=False):
    """Triangulates a chart and hands each triangle to the part `sort` names
    (what follows a "." only tells panels of one part apart). Panels stand a
    little apart along `seams`, and with `rim` round the outline, with their
    edges turned in."""
    v, f, middle = fill(outline, lines, step, grid=grid)
    a, b = v[:, 0], v[:, 1]
    p, n = normals_of(place, a, b, outward)
    uv = S.uv(chart, b, a) if swap else S.uv(chart, a, b)
    owner = np.array(sort(middle))
    on_seam = np.zeros(len(v), int)
    for k, seam in enumerate(seams):
        on_seam[off_line(v, seam) < 2e-5] = k + 1
    for name in sorted(set(owner) - {""}):
        title = name.split(".")[0]
        target = half[title] if title in half and chart in ("side", "cab") else parts[title]
        mine = f[owner == name]
        if not len(seams) and not rim:
            target.add(p, n, mine, PAINT, uv)
            continue
        # Edges with a triangle of this panel on one side only are its border.
        all_edges = np.concatenate([mine[:, [0, 1]], mine[:, [1, 2]], mine[:, [2, 0]]])
        third = np.concatenate([mine[:, 2], mine[:, 0], mine[:, 1]])
        _, first, count = np.unique(np.sort(all_edges, 1), axis=0, return_index=True, return_counts=True)
        border, inner = all_edges[first[count == 1]], third[first[count == 1]]
        keep = np.ones(len(border), bool) if rim else (on_seam[border[:, 0]] > 0) & (on_seam[border[:, 0]] == on_seam[border[:, 1]])
        border, inner = border[keep], inner[keep]
        # Draw the border in from the seam, in the flat.
        d = v[border[:, 1]] - v[border[:, 0]]
        away = np.stack([-d[:, 1], d[:, 0]], 1) / np.maximum(np.linalg.norm(d, axis=1, keepdims=True), 1e-9)
        away *= np.sign(((v[inner] - v[border[:, 0]]) * away).sum(1))[:, None]
        shift = np.zeros_like(v)
        for k in (0, 1):
            np.add.at(shift, border[:, k], away)
        shift /= np.maximum(np.linalg.norm(shift, axis=1, keepdims=True), 1e-9)
        # Nobody hung these doors with a gauge: the gap opens and closes along
        # itself, and each panel stands a little in or out of the next.
        gap = S.SEAM * (1.25 + 0.75 * np.sin(v[:, 0] * 2.3 + 1.7 * v[:, 1] + 2.0 * len(name)))
        w = v + shift * gap[:, None]
        q, m = normals_of(place, w[:, 0], w[:, 1], outward)
        low, high, slope = HUNG.get(name, (0.0, 0.0, 0.0))
        along = (q[:, 2] - q[mine, 2].min()) / max(np.ptp(q[mine, 2]), 1e-6)
        q = q + m * (low + (high - low) * along + slope * (q[:, 1] - 0.0))[:, None]
        target.add(q, m, mine, PAINT, uv)
        hem(target, q, m, border, PAINT, uv)


def build_side():
    zs = np.concatenate([np.linspace(-S.U_END, -S.END + S.ROUND, 4), np.linspace(-S.END + S.ROUND, S.END - S.ROUND, 88)[1:-1], np.linspace(S.END - S.ROUND, S.U_END, 4)])
    bottom = np.stack([zs, S.bottom(np.clip(zs, -S.END, S.END))], 1)
    pts = []
    zr = zs[::-1]
    steps = [-0.80, 1.35]
    marks = np.sort(np.concatenate([zr, [s - 1e-4 for s in steps], [s + 1e-4 for s in steps]]))[::-1]
    for u in marks:
        z = float(np.clip(u, -S.END, S.END))
        pts.append([u, float(S.side_top(np.float64(z), S.strip_width(z)))])
    outline = np.concatenate([bottom, pts])
    fa, ra = S.arch_line(False), S.arch_line(True)
    fa[[0, -1], 1] = -0.62
    ra[[0, -1], 1] = -0.62
    door = np.array([[S.DOOR_FRONT, -0.6], [S.DOOR_FRONT, 0.55]])
    rear = S.rear_door_gap()[::-1]
    crease = np.stack([zs, S.crease_height(np.clip(zs, -S.END, S.END))], 1)[3:-3]
    lines = []
    for line in (crease - [0, 0.008], crease + [0, 0.011]):          # both edges of the pressed shelf
        lines.append((line, False))
    # Rows where the shoulder rolls over.
    for t in (0.0, 0.33, 0.67, 1.0):
        z = np.clip(zs, -S.END, S.END)
        lines.append((np.stack([zs, S.shoulder_height(z) - S.SHOULDER + S.SHOULDER * np.pi / 2 * t], 1), False))
    # Drawn past the outline they'd add triangles outside it: clip them.
    low = lambda z: S.bottom(z) + 1e-4
    high = lambda z: S.side_top(np.float64(z), S.strip_width(z)) - 1e-4
    def clip(line, step):
        line = spaced(line, step)
        return line[(line[:, 1] > low(line[:, 0]) + 0.004) & (line[:, 1] < high(line[:, 0]) - 0.004)]
    def footed(line, step):
        line = clip(line, step)
        return np.vstack([[line[0, 0], low(line[0, 0])], line, [line[-1, 0], low(line[-1, 0])]])
    front_arch, rear_arch = footed(fa[1:-1], 0.032), footed(ra[1:-1], 0.032)
    lines += [(front_arch, False), (rear_arch, False)]
    front_line = np.vstack([[S.DOOR_FRONT, low(S.DOOR_FRONT)], clip(door, 0.055), [S.DOOR_FRONT, high(S.DOOR_FRONT)]])
    middle = np.stack([np.full(20, S.DOOR_MIDDLE), np.linspace(low(S.DOOR_MIDDLE), high(S.DOOR_MIDDLE), 20)], 1)
    lines += [(front_line, False), (middle, False)]
    rear_line = clip(rear, 0.045)
    rear_line = np.vstack([[rear_line[0, 0], low(rear_line[0, 0])], rear_line, [rear_line[-1, 0], high(rear_line[-1, 0])]])
    lines += [(rear_line, False)]
    lines += [(np.array([[u, S.bottom(S.END) + 0.02 + 0.045 * i] for i in range(14)]), False) for u in (-S.U_END + 0.012, -S.END + S.ROUND, S.END - S.ROUND, S.U_END - 0.012)]

    def sort(m):
        gap = np.interp(m[:, 1], rear_line[:, 1], rear_line[:, 0])
        cut = S.arch_reach(m[:, 0], m[:, 1]) < 0
        name = np.where(m[:, 0] < S.DOOR_FRONT, "WingF", np.where(m[:, 0] > gap, "WingR", np.where(m[:, 0] < S.DOOR_MIDDLE, "Body.front", "Body.rear"))).astype(object)
        name[cut] = ""
        return name
    # Rows that follow the crease, closest where the side curves most: a grid
    # that cut across it would make its highlight ragged.
    us = np.linspace(-S.END + S.ROUND + 0.03, S.END - S.ROUND - 0.03, 92)
    rows = [S.crease_height(us) + d for d in (0.045, 0.085, 0.120, -0.036, -0.062, -0.088, -0.118, -0.155, -0.200, -0.255, -0.31, -0.365)]
    rows += [S.bottom(us) + d for d in (0.014, 0.032, 0.055, 0.10)]
    rows += [S.side_top(us, S.strip_width(us)) - d for d in (0.028, 0.060)]
    grid = np.concatenate([np.stack([us, r], 1) for r in rows])
    skin("side", S.side, outline, lines, right, sort, (0.050, 0.020), grid=grid, seams=[front_line, middle, rear_line])
    for seam in (front_line, middle, rear_line):
        backing(half["Body"], S.side, seam, right)
    for line, name in ((front_arch, "WingF"), (rear_arch, "WingR")):
        part = half[name]
        p, n = outline_on(S.side, line, right)
        axle = np.array([0, S.AXLE_Y, S.AXLES[0 if name == "WingF" else 1]])
        hub = (axle - p) * [0, 1, 1]
        hub /= np.linalg.norm(hub, axis=1, keepdims=True)
        # The folded lip, and the well behind it.
        inner = p - [0.022, 0, 0]
        ribbon(part, np.array([p, inner]), np.array([hub, hub]), PAINT, False, S.uv("side", line[:, 0], line[:, 1])[None].repeat(2, 0).reshape(-1, 2))
        out = -hub * [0, 1, 1]
        well = inner + out * 0.035
        deep = np.stack([np.full(len(p), 0.56), well[:, 1] + 0.015, well[:, 2]], 1)
        ribbon(part, np.array([inner, well]), np.array([-n, -n]), WELL, False)
        ribbon(part, np.array([well, deep]), np.array([hub, hub]), WELL, False)
        back = np.vstack([deep, [[0.56, -0.52, axle[2]]]])
        part.add(back, np.tile([1.0, 0, 0], (len(back), 1)), [(i, i + 1, len(back) - 1) for i in range(len(back) - 2)], WELL)
        # Bright lip round it.
        section = np.array([[-0.004, -0.007], [0.004, -0.007], [0.0065, 0.0], [0.004, 0.007], [-0.004, 0.007]])
        ring = p + hub * 0.002
        sweep(part, ring[1:-1], n[1:-1], section, CHROME)
    return rear_line


def build_top():
    """Hood, cowl, rear deck, trunk lid."""
    us = np.concatenate([np.linspace(-S.U_END, -S.END + S.ROUND, 4), np.linspace(-S.END + S.ROUND, S.HOOD_BACK, 25)[1:]])
    outline = np.concatenate([np.stack([np.full(len(us), S.LID), us], 1), np.stack([np.linspace(S.LID, -S.LID, 25)[1:-1], np.full(23, S.HOOD_BACK)], 1),
                              np.stack([np.full(len(us), -S.LID), us[::-1]], 1), np.stack([np.linspace(-S.LID, S.LID, 25)[1:-1], np.full(23, -S.U_END)], 1)])
    creases = [(np.stack([np.full(24, x), np.linspace(-S.END + S.ROUND + 0.02, S.HOOD_BACK - 0.02, 24)], 1), False) for x in (-0.375, -0.335, -0.012, 0.012, 0.335, 0.375)]
    creases += [(np.stack([np.linspace(-S.LID + 0.03, S.LID - 0.03, 24), np.full(24, u)], 1), False) for u in (-S.U_END + 0.012, -S.END + S.ROUND)]
    place = lambda x, u: S.top(x, u)
    skin("top", place, outline, creases, up, lambda m: ["Hood"] * len(m), swap=True, rim=True)
    backing(parts["Body"], place, outline, up, True)
    # Trunk lid.
    us = np.concatenate([np.linspace(S.TRUNK_FRONT, S.END - S.ROUND, 18), np.linspace(S.END - S.ROUND, S.U_END, 4)[1:]])
    outline = np.concatenate([np.stack([np.full(len(us), S.LID), us], 1), np.stack([np.linspace(S.LID, -S.LID, 25)[1:-1], np.full(23, S.U_END)], 1),
                              np.stack([np.full(len(us), -S.LID), us[::-1]], 1), np.stack([np.linspace(-S.LID, S.LID, 25)[1:-1], np.full(23, S.TRUNK_FRONT)], 1)])
    creases = [(np.stack([np.full(16, x), np.linspace(S.TRUNK_FRONT + 0.03, S.END - S.ROUND - 0.02, 16)], 1), False) for x in (-0.50, -0.46, 0.46, 0.50)]
    creases += [(np.stack([np.linspace(-S.LID + 0.03, S.LID - 0.03, 24), np.full(24, u)], 1), False) for u in (S.U_END - 0.012, S.END - S.ROUND)]
    skin("top", place, outline, creases, up, lambda m: ["Trunk"] * len(m), swap=True, rim=True)
    backing(parts["Body"], place, outline, up, True)
    # Cowl, between the hood and the windscreen, and the deck behind the glass.
    xs = np.linspace(-S.LID, S.LID, 25)
    for edge, end, dip in ((S.HOOD_BACK, -1, -0.02), (S.TRUNK_FRONT, 1, 0.02)):
        glass = S.cab_end(end, xs, 0.03) - end * 0.03
        outline = np.concatenate([np.stack([xs, np.full(25, edge)], 1), np.stack([xs, glass], 1)[::-1]])
        skin("top", place, outline, [], up, lambda m: ["Body"] * len(m), swap=True)


def build_ends():
    for end, name, openings in ((-1, "nose", [S.NOSE_OPENING]), (1, "tail", list(S.tail_openings()))):
        ys = np.linspace(-0.36, float(S.shoulder_height(end * S.END)) - S.SHOULDER, 13)
        u = np.full(len(ys), end * S.U_END)
        edge = S.side(u, ys)[:, :2]
        v0 = float(S.shoulder_height(end * S.END)) - S.SHOULDER
        vs = np.linspace(v0, float(S.side_top(np.float64(end * S.END), S.LID)), 7)
        over = S.side(np.full(7, end * S.U_END), vs)[1:, :2]
        xs = np.linspace(S.LID, -S.LID, 25)[1:-1]
        lid = S.top(xs, np.full(23, end * S.U_END))[:, :2]
        rightside = np.concatenate([edge, over])
        left = rightside[::-1] * [-1, 1]
        low = np.stack([np.linspace(-edge[0, 0], edge[0, 0], 26)[1:-1], np.full(24, edge[0, 1])], 1)
        outline = np.concatenate([rightside, lid, left, low])
        loops = [(spaced(o, 0.06, True), True) for o in openings]

        def sort(m):
            keep = np.ones(len(m), bool)
            for o in openings:
                keep &= ~inside(m, np.asarray(o))
            return np.where(keep, "Body", "")
        skin(name, S.face(end), outline, loops, toward(end), sort)
        for o in openings:
            loop = spaced(o, 0.06, True)
            p, n = outline_on(S.face(end), loop, toward(end))
            centre = p.mean(0)
            inward = np.roll(p, -1, 0) - np.roll(p, 1, 0)
            inward = np.cross(inward, n)
            inward /= np.linalg.norm(inward, axis=1, keepdims=True)
            if ((centre - p) * inward).sum() < 0:
                inward = -inward
            depth = 0.150 if end < 0 else 0.035  # room for a radiator behind the grille
            back = p - [0, 0, end * depth]
            ribbon(parts["Body"], np.array([p, back]), np.array([inward, inward]), BLACK)
            # Chrome frame standing a little proud.
            sweep(parts["Fittings"], p + inward * 0.004, n, [[-0.02, -0.011], [0.004, -0.011], [0.010, -0.006], [0.010, 0.006], [0.004, 0.011], [-0.02, 0.011]], CHROME, True)
            lo, hi = loop.min(0), loop.max(0)
            gx, gy = np.meshgrid(np.linspace(lo[0], hi[0], 25 if end < 0 else 9), np.linspace(lo[1], hi[1], 4), indexing="ij")
            q = S.face(end)(gx.ravel(), gy.ravel()) - [0, 0, end * depth]
            nx, ny = gx.shape
            tri = [t for i in range(nx - 1) for j in range(ny - 1) for t in ((i * ny + j, i * ny + j + 1, (i + 1) * ny + j), (i * ny + j + 1, (i + 1) * ny + j + 1, (i + 1) * ny + j))]
            parts["Fittings"].add(q, np.tile([0, 0, float(end)], (len(q), 1)), tri, BLACK)
    # Floor, so the road doesn't show through from above.
    p = np.array([[-0.62, -0.50, -1.0], [0.62, -0.50, -1.0], [0.62, -0.50, 1.0], [-0.62, -0.50, 1.0]])
    parts["Body"].add(p, np.tile([0, -1.0, 0], (4, 1)), [(0, 1, 2), (0, 2, 3)], BLACK)


def reveal(part, p, n, depth, inward, color=BLACK):
    """The inner edge of an opening."""
    rim = p - n * 0.008
    ribbon(part, np.array([p, rim]), np.array([inward, inward]), PAINT)
    ribbon(part, np.array([rim, p - n * depth]), np.array([inward, inward]), color)


def inward_of(p, n):
    way = np.cross(np.roll(p, -1, 0) - np.roll(p, 1, 0), n)
    way /= np.linalg.norm(way, axis=1, keepdims=True)
    return -way if ((p.mean(0) - p) * way).sum() < 0 else way


def build_cab():
    top_y = S.cab_y(S.ROOF_AT)
    fs = np.linspace(-0.03, S.ROOF_AT, 12)
    front, back = S.cab_side_range(fs)
    ys = S.cab_y(fs)
    zs_top = np.linspace(front[-1], back[-1], 22)[1:-1]
    zs_low = np.linspace(front[0], back[0], 34)[1:-1]
    outline = np.concatenate([np.stack([zs_low, np.full(32, ys[0])], 1), np.stack([back, ys], 1), np.stack([zs_top[::-1], np.full(20, top_y)], 1), np.stack([front, ys], 1)[::-1]])
    windows = [spaced(w, 0.05, True) for w in S.side_windows()]
    near = [(np.stack([front + d, ys], 1)[1:-1], False) for d in (0.012, 0.034)] + [(np.stack([back - d, ys], 1)[1:-1], False) for d in (0.012, 0.034)]

    def sort(m):
        keep = np.ones(len(m), bool)
        for w in windows:
            keep &= ~inside(m, w)
        return np.where(keep, "Cabin", "")
    skin("cab", S.cab_side, outline, [(w, True) for w in windows] + near, right, sort, 0.055)
    part = half["Cabin"]
    for w in windows:
        p, n = outline_on(S.cab_side, w, right)
        into = inward_of(p, n)
        reveal(part, p, n, 0.034, into, RUBBER)
        # Bright moulding round the glass, with the rubber channel inside it.
        sweep(part, p - into * 0.007, n, [[-0.002, -0.0065], [0.004, -0.0065], [0.0065, 0.0], [0.004, 0.0065], [-0.002, 0.0065]], CHROME, True)
    # Drip rail along the edge of the roof, down both screen pillars.
    zs = np.linspace(front[-1] + 0.01, back[-1] - 0.01, 22)
    line = np.concatenate([np.stack([front[2:] + 0.012, ys[2:]], 1)[:-1], np.stack([zs, np.full(22, top_y - 0.004)], 1), np.stack([back[2:] - 0.012, ys[2:]], 1)[::-1][1:]])
    p, n = outline_on(S.cab_side, line, right)
    sweep(part, p, n, [[-0.003, -0.006], [0.011, -0.006], [0.014, 0.0], [0.011, 0.005], [-0.003, 0.006]], CHROME)
    # Moulding where the cab meets the body, over the join.
    zs = np.linspace(front[0] + 0.02, back[0] - 0.03, 30)
    line = np.stack([zs, np.full(30, S.cab_y(0.028))], 1)
    p, n = outline_on(S.cab_side, line, right)
    sweep(part, p, n, [[-0.004, -0.009], [0.004, -0.009], [0.008, -0.004], [0.008, 0.005], [0.003, 0.009], [-0.004, 0.009]], CHROME)
    for end, chart in ((-1, "front_glass"), (1, "rear_glass")):
        edge = S.cab_half(fs) - 0.55 * S.PILLAR
        xs = np.linspace(-edge[-1], edge[-1], 25)[1:-1]
        lows = np.linspace(-edge[0], edge[0], 25)[1:-1]
        outline = np.concatenate([np.stack([lows, np.full(23, ys[0])], 1), np.stack([edge, ys], 1), np.stack([xs[::-1], np.full(23, top_y)], 1), np.stack([-edge, ys], 1)[::-1]])
        hole = spaced(S.screen(end), 0.06, True)
        keep_in = lambda m, hole=hole: np.where(inside(m, hole), "", "Cabin")
        # Rows where the frame rolls round into the pillar.
        rolls = [(np.stack([sign * (edge - d), ys], 1)[1:-1], False) for sign in (-1, 1) for d in (0.010, 0.022, 0.036, 0.050)]
        skin(chart, S.cab_glass(end), outline, [(hole, True)] + rolls, toward(end), keep_in, 0.05)
        p, n = outline_on(S.cab_glass(end), hole, toward(end))
        into = inward_of(p, n)
        reveal(parts["Cabin"], p, n, 0.03, into, RUBBER)
        sweep(parts["Cabin"], p - into * 0.010, n, [[-0.002, -0.011], [0.004, -0.011], [0.008, -0.003], [0.008, 0.004], [0.003, 0.011], [-0.002, 0.011]], CHROME, True)
        if end > 0:
            # What's left of the high shelf behind the seat.
            shelf = np.linspace(-0.72, 0.72, 9)
            q = np.concatenate([np.stack([shelf, np.full(9, S.CAB_LOW + 0.012), S.cab_end(1, shelf, 0.02) - d], 1) for d in (0.02, 0.24)])
            parts["Cabin"].add(q, np.tile([0, 1.0, 0], (18, 1)), [t for i in range(8) for t in ((i, i + 1, i + 9), (i + 1, i + 10, i + 9))], PLASTIC)
    right_edge = S.roof_outline(24)
    outline = np.concatenate([right_edge, (right_edge * [-1, 1])[::-1][1:-1]])
    middle = outline.mean(0)
    rings = [(spaced(middle + (outline - middle) * k, 0.07, True), True) for k in (0.982, 0.94, 0.89)]
    skin("roof", S.roof, spaced(outline, 0.07, True), rings, up, lambda m: ["Cabin"] * len(m), 0.085, swap=True)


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
    # Door handles with their locks: a paddle in a chrome surround.
    for z in (S.DOOR_MIDDLE - 0.17, 0.95):
        at, n = outline_on(S.side, np.array([[z, 0.215]]), right)
        at, n = at[0], n[0]
        up_ = np.cross([0, 0, 1.0], n)
        turn = np.stack([n, up_ / np.linalg.norm(up_), [0, 0, 1.0]], 1)
        block(half["Body"], (0.012, 0.036, 0.158), at, CHROME, 0.005, turn)
        block(half["Body"], (0.030, 0.017, 0.118), at + n * 0.012, CHROME, 0.007, turn)
        block(half["Body"], (0.004, 0.024, 0.142), at + n * 0.0055, (0.05, 0.05, 0.05, 0.6), 0.001, turn)
        lock, m = outline_on(S.side, np.array([[z + 0.045, 0.175]]), right)
        disc(half["Body"], lock[0] - m[0] * 0.002, m[0], 0.0105, 0.006, CHROME, 14, 0.002)
    # Side marker lamps.
    for name, z, color in (("WingF", -2.36, AMBER), ("WingR", 2.36, RED)):
        at, n = outline_on(S.side, np.array([[z, 0.055]]), right)
        up_ = np.cross([0, 0, 1.0], n[0])
        turn = np.stack([n[0], up_ / np.linalg.norm(up_), np.cross(n[0], up_ / np.linalg.norm(up_)) * -1], 1)
        if np.linalg.det(turn) < 0:
            turn[:, 2] *= -1
        block(half[name], (0.010, 0.052, 0.132), at[0], CHROME, 0.003, turn)
        block(half[name], (0.018, 0.040, 0.120), at[0] + n[0] * 0.002, color, 0.004, turn)
    # A script on the front wing: strokes, no name.
    for i, tall in enumerate([0.030, 0.014, 0.018, 0.014, 0.026, 0.014, 0.016]):
        at, n = outline_on(S.side, np.array([[-1.86 + i * 0.019, 0.100 + tall / 2]]), right)
        block(half["WingF"], (0.006, tall, 0.007), at[0], CHROME, 0.002)
    zs = np.linspace(-1.87, -1.73, 6)
    p, n = outline_on(S.side, np.stack([zs, np.full(6, 0.097)], 1), right)
    sweep(half["WingF"], p, n, [[-0.001, -0.002], [0.003, -0.002], [0.003, 0.002], [-0.001, 0.002]], CHROME)


def bumper_path(end, reach, wide, wrap):
    """Across the car and back round both corners, from +x to -x."""
    r = 0.13
    a = np.linspace(0, np.pi / 2, 7)
    face = reach
    corner = np.stack([wide - r + r * np.cos(a), face - r + r * np.sin(a)], 1)
    side_ = np.stack([np.full(4, wide), np.linspace(face - r - wrap, face - r, 5)[:-1]], 1)
    xs = np.linspace(wide - r, -(wide - r), 15)[1:-1]
    middle = np.stack([xs, np.full(13, face)], 1)
    half_ = np.concatenate([side_, corner])
    path = np.concatenate([half_, middle, half_[::-1] * [-1, 1]])
    depth = path[:, 1] - 0.030 * (np.abs(path[:, 0]) / wide) ** 2
    p = np.stack([path[:, 0], np.zeros(len(path)), end * depth], 1)
    t = np.gradient(p, axis=0)
    n = np.cross(t, [0, 1, 0])
    n /= np.linalg.norm(n, axis=1, keepdims=True)
    if (n[len(n) // 2] @ [0, 0, end]) < 0:
        n = -n
    return p, n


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


def plain_lens(at, half_size, end, dome=0.008):
    xs, ys = np.linspace(-1, 1, 7), np.linspace(-1, 1, 5)
    x, y = (g.ravel() for g in np.meshgrid(xs, ys, indexing="ij"))
    out = dome * (1 - x**4) * (1 - y**4)
    p = at + np.stack([x * half_size[0], y * half_size[1], end * out], 1)
    n = np.stack([x**3 * 4 * dome / half_size[0], y**3 * 4 * dome / half_size[1], np.full(len(x), float(end))], 1)
    tri = [t for i in range(6) for j in range(4) for t in ((i * 5 + j, i * 5 + j + 1, i * 5 + j + 5), (i * 5 + j + 1, i * 5 + j + 6, i * 5 + j + 5))]
    return p, n, tri


def headlamp(at, half_size):
    """A sealed beam: domed glass whose UV runs -1..1 across it."""
    xs, ys = np.linspace(-1, 1, 11), np.linspace(-1, 1, 9)
    x, y = (g.ravel() for g in np.meshgrid(xs, ys, indexing="ij"))
    # Squares to a rounded rectangle.
    k = 1 - 0.09 * (x * y) ** 4
    x, y = x * k, y * k
    dome = 0.016
    out = dome * (1 - 0.5 * (x**2 + y**2))
    p = at + np.stack([x * half_size[0], y * half_size[1], -out], 1)
    n = np.stack([x * dome / half_size[0], y * dome / half_size[1], -np.ones(len(x))], 1)
    tri = [t for i in range(10) for j in range(8) for t in ((i * 9 + j, i * 9 + j + 1, i * 9 + j + 9), (i * 9 + j + 1, i * 9 + j + 10, i * 9 + j + 9))]
    parts["Lamps"].add(p, n, tri, HEADLIGHT, np.stack([x, y], 1))
    ring = S.rounded([[-half_size[0], -half_size[1]], [half_size[0], -half_size[1]], [half_size[0], half_size[1]], [-half_size[0], half_size[1]]], 0.016, 4)
    path = np.stack([at[0] + ring[:, 0], at[1] + ring[:, 1], np.full(len(ring), at[2])], 1)
    sweep(parts["Fittings"], path, np.tile([0, 0, -1.0], (len(path), 1)), [[-0.02, -0.004], [0.004, -0.004], [0.012, 0.002], [0.012, 0.008], [0.006, 0.013], [-0.02, 0.013]], CHROME, True)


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


def radiator(fit, wide):
    """What shows between the bars: core, tanks, the panel that carries them, a horn."""
    z = lambda x: float(S.face(-1)(np.array([x]), np.array([0.03]))[0, 2])
    back = z(0.0) + 0.120
    for x in np.linspace(-0.30, 0.30, 21):
        block(fit, (0.010, 0.215, 0.014), np.array([x, 0.026, back]), (0.050, 0.047, 0.043, 0.6), 0.002)
    block(fit, (0.66, 0.026, 0.045), np.array([0, 0.128, back]), (0.055, 0.050, 0.044, 0.6), 0.008)
    block(fit, (0.66, 0.026, 0.045), np.array([0, -0.082, back]), (0.055, 0.050, 0.044, 0.6), 0.008)
    # The latch post is body metal, long since rusty; so are the side panels.
    block(fit, (0.034, 0.250, 0.020), np.array([0.02, 0.025, back - 0.045]), (0.11, 0.050, 0.026, 0.6), 0.004)
    for side_ in (-1, 1):
        block(fit, (0.120, 0.250, 0.010), np.array([0.415 * side_, 0.025, back - 0.020]), (0.075, 0.045, 0.030, 0.6), 0.004)
    disc(fit, np.array([-0.22, 0.052, back - 0.012]), [0, 0, -1], 0.044, 0.030, (0.028, 0.027, 0.026, 0.6), 18, 0.008)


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
    # Wipers, parked.
    for x0, x1 in ((-0.62, -0.08), (0.02, 0.56)):
        z = lambda x: float(S.cab_end(-1, np.float64(x), 0.05))
        foot = np.array([x0 + 0.48, S.shoulder_height(-0.98) + 0.012, z(x0 + 0.48) - 0.075])
        arm = np.array([(x0 + x1) / 2 - 0.02, S.cab_y(0.075), z((x0 + x1) / 2) - 0.012])
        tube(fit, [foot, (foot + arm) / 2 + [0, 0.012, 0], arm], 0.004, STEEL, 6)
        disc(fit, foot - [0, 0.014, 0], [0, 1, 0], 0.011, 0.018, STEEL, 10)
        xs = np.linspace(x0, x1, 7)
        blade = np.stack([xs, S.cab_y(0.045 + 0.05 * (xs - x0) / (x1 - x0)), S.cab_end(-1, xs, 0.07) - 0.008], 1)
        tube(fit, blade, 0.0035, RUBBER, 5)
    # Aerial on the right wing.
    base = S.side(np.array([-1.30]), np.array([S.side_top(np.float64(-1.30), 0.875)]))[0]
    whip = Part()
    disc(whip, base - [0, 0.003, 0], [0, 1, 0], 0.014, 0.012, CHROME, 12, 0.005)
    tube(whip, [base, base + [0, 0.35, 0.07], base + [0, 0.70, 0.17]], 0.0018, CHROME, 5)
    parts["WingFR"].take(whip)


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


def build_mirror():
    part = parts["MirrorL"]
    foot = S.side(np.array([-0.60]), np.array([S.shoulder_height(-0.60) + 0.02]))[0] * [-1, 1, 1]
    block(part, (0.045, 0.012, 0.085), foot + [0.004, 0.002, 0], CHROME, 0.005)
    tube(part, [foot, foot + [-0.035, 0.040, 0.01], foot + [-0.075, 0.085, 0.015]], 0.009, CHROME, 8)
    # A round-cornered bright shell, open to the driver.
    at = foot + [-0.095, 0.125, 0.015]
    xs = S.rounded([[-0.078, -0.047], [0.078, -0.047], [0.078, 0.047], [-0.078, 0.047]], 0.030, 5)
    rows = [(1.0, 0.030, 1.0, 0.0), (1.0, 0.0, 1.0, -0.1), (0.95, -0.020, 0.8, -0.6), (0.78, -0.036, 0.5, -0.9), (0.42, -0.046, 0.2, -1.0), (0.02, -0.049, 0.0, -1.0)]
    out = np.stack([xs[:, 0] / 0.078, xs[:, 1] / 0.047, np.zeros(len(xs))], 1)
    out /= np.linalg.norm(out, axis=1, keepdims=True)
    p = np.array([at + np.stack([xs[:, 0] * k, xs[:, 1] * k, np.full(len(xs), z)], 1) for k, z, _, _ in rows])
    n = np.array([out * a + [0, 0, b] for _, _, a, b in rows])
    ribbon(part, p, n, CHROME)
    q = at + np.stack([xs[:, 0] * 0.95, xs[:, 1] * 0.95, np.full(len(xs), 0.024)], 1)
    part.add(np.vstack([q, at + [0, 0, 0.024]]), np.tile([0, 0, 1.0], (len(q) + 1, 1)), [(i, (i + 1) % len(q), len(q)) for i in range(len(q))], (0.62, 0.64, 0.66, 0.8))


# --- Wheels: centred on their hub, X pointing out of the car --------------------------
# Their vertex colours are read by car_tire_photo.gdshader: alpha 1 rubber (red the
# tread, green how far across), 0.8 chrome, 0.6 painted steel, 0.4 dark; blue is
# how open a spot is to the sky.

WHEEL_STEPS = 56


def lathe(part, profile, color, shade=None, uv=None, steps=WHEEL_STEPS):
    """Turns [radius, x] points round the axle; `color` for all or each point."""
    profile = np.asarray(profile, float)
    a = np.linspace(0, 2 * np.pi, steps + 1)
    along = np.gradient(profile, axis=0)
    out = np.stack([along[:, 1], -along[:, 0]], 1)
    out /= np.linalg.norm(out, axis=1, keepdims=True)
    ring = np.stack([np.zeros_like(a), np.cos(a), np.sin(a)], 1)
    p = profile[:, None, :1] * ring + profile[:, None, 1:] * [1.0, 0, 0]
    n = out[:, None, :1] * ring + out[:, None, 1:] * [1.0, 0, 0]
    colors = np.broadcast_to(np.asarray(color, float), (len(profile), 4)).copy()
    if shade is not None:
        colors[:, 2] = shade
    if uv is None:
        flat = p[..., 1:] * 2.0 + 0.5
    else:
        flat = np.stack(np.broadcast_arrays(a[None] / (2 * np.pi), np.asarray(uv)[:, None]), -1)
    ribbon(part, p, n, np.repeat(colors, steps + 1, 0), False, flat.reshape(-1, 2))


RIM_STEEL = (0.0, 0.0, 1.0, 0.6)
RIM_CHROME = (0.0, 0.0, 1.0, 0.8)
RIM_DARK = (0.0, 0.0, 0.3, 0.4)


def build_wheel(part, cover):
    side = [[0.203, 0.086], [0.214, 0.099], [0.232, 0.113], [0.256, 0.1235], [0.284, 0.1275], [0.310, 0.1245], [0.330, 0.1165], [0.344, 0.105], [0.353, 0.089]]
    # From the inner bead over the tread to the outer one.
    profile = np.array([[r, -x] for r, x in side] + [[0.3585, -0.052], [0.360, 0.0], [0.3585, 0.052]] + side[::-1])
    colors = np.zeros((len(profile), 4))
    colors[:, 0] = profile[:, 0] > 0.350
    colors[:, 1] = 0.5 + profile[:, 1] / 0.26
    colors[:, 2] = np.clip((profile[:, 0] - 0.190) / 0.03, 0.35, 1.0)
    colors[:, 3] = 1.0
    length = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(profile, axis=0), axis=1))])
    lathe(part, profile, colors, uv=length)
    # The rim: rolled edge, bead seat and the well behind it.
    lathe(part, [[0.2035, 0.084], [0.2115, 0.090], [0.2145, 0.096], [0.2130, 0.1005], [0.2085, 0.1015], [0.2030, 0.098], [0.1985, 0.091], [0.1930, 0.087], [0.1875, 0.078], [0.1800, 0.050], [0.1740, 0.024]],
          RIM_STEEL if not cover else RIM_CHROME, [0.5, 0.7, 0.9, 1, 1, 1, 0.9, 0.8, 0.65, 0.45, 0.3])
    lathe(part, [[0.1740, 0.0], [0.180, -0.060], [0.1930, -0.080], [0.2030, -0.094], [0.2110, -0.100], [0.2145, -0.095], [0.2035, -0.084]], RIM_STEEL, [0.2, 0.3, 0.5, 0.7, 0.8, 0.8, 0.5], steps=28)
    a = np.linspace(0, 2 * np.pi, 20, endpoint=False)
    for x, way in ((-0.004, 1), (-0.006, -1)):  # the drum behind it
        q = np.stack([np.full(20, x), np.cos(a) * 0.178, np.sin(a) * 0.178], 1)
        part.add(q, np.tile([way, 0, 0], (20, 1)), [(0, k, k + 1) for k in range(1, 19)], RIM_DARK)
    if cover:
        lathe(part, [[0.1965, 0.090], [0.1945, 0.0985], [0.1890, 0.1020], [0.1790, 0.1010], [0.1725, 0.0960], [0.1690, 0.0850], [0.1660, 0.0800]], RIM_CHROME, [0.6, 1, 1, 1, 0.9, 0.5, 0.3])
        lathe(part, [[0.1660, 0.0800], [0.130, 0.0815], [0.0960, 0.0840]], RIM_DARK, [0.25, 0.4, 0.3])
        lathe(part, [[0.0965, 0.0830], [0.0940, 0.0960], [0.0890, 0.1000], [0.0780, 0.1000], [0.0735, 0.0960], [0.0700, 0.0960], [0.0620, 0.1040], [0.0400, 0.1100], [0.0180, 0.1130], [0.0004, 0.1135]],
              RIM_CHROME, [0.4, 0.9, 1, 1, 0.7, 0.7, 1, 1, 1, 1], steps=40)
        for turn in np.linspace(0, 2 * np.pi, 36, endpoint=False):
            out = np.array([0, np.cos(turn), np.sin(turn)])
            path = np.array([out * 0.0940 + [0.0860, 0, 0], out * 0.130 + [0.0845, 0, 0], out * 0.1685 + [0.0850, 0, 0]])
            sweep(part, path, np.tile([1.0, 0, 0], (3, 1)), [[-0.006, -0.0040], [0.0060, -0.0022], [0.0060, 0.0022], [-0.006, 0.0040]], RIM_CHROME, caps=False)
        return
    # The disc, pressed out of one plate, with a ring of slots to cool the drum.
    radii = [0.000, 0.038, 0.066, 0.076, 0.088, 0.104, 0.120, 0.142, 0.156, 0.166, 0.1745]
    depths = [0.038, 0.038, 0.038, 0.043, 0.056, 0.0625, 0.0610, 0.0480, 0.0340, 0.0270, 0.0250]
    fine = np.linspace(0, 0.1745, 200)
    depth = np.convolve(np.pad(np.interp(fine, radii, depths), 5, "edge"), np.ones(11) / 11, "valid")

    def place(y, z):
        return np.stack([np.interp(np.hypot(y, z), fine, depth), y, z], 1)

    def circle(r, count, shift=0.0):
        t = np.linspace(0, 2 * np.pi, count, endpoint=False) + shift
        return np.stack([np.cos(t), np.sin(t)], 1) * r

    slots = []
    t = np.linspace(0, 2 * np.pi, 12, endpoint=False)
    for turn in np.linspace(0, 2 * np.pi, 10, endpoint=False):
        out, across = np.array([np.cos(turn), np.sin(turn)]), np.array([-np.sin(turn), np.cos(turn)])
        slots.append(out * 0.139 + np.outer(np.cos(t) * 0.0095, out) + np.outer(np.sign(np.sin(t)) * np.abs(np.sin(t)) ** 0.7 * 0.0215, across))
    rings = [(circle(r, n, r * 40), True) for r, n in ((0.164, 48), (0.120, 40), (0.104, 36), (0.088, 32), (0.076, 28), (0.066, 24), (0.036, 16))]
    v, f, middle = fill(circle(0.1745, WHEEL_STEPS), [(s, True) for s in slots] + rings, 0.03)
    keep = np.ones(len(middle), bool)
    for slot in slots:
        keep &= ~inside(middle, slot)
    face = lambda q: np.tile([1.0, 0, 0], (len(q), 1))
    p, n = normals_of(place, v[:, 0], v[:, 1], face)
    r = np.hypot(v[:, 0], v[:, 1])
    colors = np.tile(RIM_STEEL, (len(v), 1))
    colors[:, 2] = np.interp(r, [0, 0.06, 0.075, 0.1, 0.15, 0.1745], [0.7, 0.7, 0.6, 1.0, 0.75, 0.3])
    part.add(p, n, f[keep], colors, v * 2.0 + 0.5)
    for slot in slots:
        p, n = outline_on(place, slot, face)
        ribbon(part, np.array([p, p - n * 0.011]), np.array([inward_of(p, n)] * 2), (0.0, 0.0, 0.45, 0.6), True, np.tile(slot * 2.0 + 0.5, (2, 1)))
    for turn in np.linspace(0, 2 * np.pi, 5, endpoint=False):
        at = np.array([0.037, np.cos(turn) * 0.0572, np.sin(turn) * 0.0572])
        disc(part, at, [1.0, 0, 0], 0.0110, 0.017, (0.0, 0.0, 0.9, 0.8), 6, 0.002)
    lathe(part, [[0.0350, 0.037], [0.0335, 0.060], [0.0300, 0.0660], [0.0150, 0.0690], [0.0004, 0.0700]], RIM_STEEL, [0.5, 0.9, 1, 1, 1], steps=20)


def bake_ao(path):
    """Ambient occlusion of the whole car on the charts, right side only (the
    left one shares its texels), with the road under it."""
    import bpy
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 48
    scene.render.threads_mode = "FIXED"
    scene.render.threads = 5
    scene.world = bpy.data.worlds.new("World")
    scene.world.light_settings.distance = 0.45
    image = bpy.data.images.new("ao", 2048, 2048, alpha=False, float_buffer=False)
    image.colorspace_settings.name = "Non-Color"
    image.generated_color = (1, 1, 1, 1)
    material = bpy.data.materials.new("ao")
    material.use_nodes = True
    node = material.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = image
    material.node_tree.nodes.active = node
    plain = bpy.data.materials.new("plain")
    objects = []

    def add(name, p, n, uv, tri, chosen):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([(x, -z, y) for x, y, z in p], [], tri.tolist())
        layer = mesh.uv_layers.new(name="uv")
        flat = uv[tri.ravel()].copy()
        flat[:, 1] = 1 - flat[:, 1]
        layer.data.foreach_set("uv", flat.ravel())
        mesh.normals_split_custom_set_from_vertices([(x, -z, y) for x, y, z in n])
        mesh.materials.append(material if chosen else plain)
        thing = bpy.data.objects.new(name, mesh)
        scene.collection.objects.link(thing)
        if chosen:
            objects.append(thing)

    for name, part in parts.items():
        if name.startswith("Wheel"):
            continue
        p, n, c, uv, tri = part.arrays()
        skin_ = (np.abs(uv - np.array(BLANK)).max(1) > 1e-6) & (c[:, 3] > 0.99)
        charted = skin_[tri].all(1)
        # Mirrored charts: bake the right side of them only.
        row = uv[:, 1] * S.SHEET
        shared = (row < 822) | ((row > 2048) & (row < 2500) & (uv[:, 0] * S.SHEET < 1940))
        left = (shared & (p[:, 0] < 0))[tri].any(1)
        baked = charted & ~left
        for chosen, label in ((baked, "baked"), (~baked, "rest")):
            if chosen.any():
                add(f"{name}_{label}", p, n, uv, tri[chosen], label == "baked")
    road = bpy.data.meshes.new("road")
    road.from_pydata([(-9, -9, -0.78), (9, -9, -0.78), (9, 9, -0.78), (-9, 9, -0.78)], [], [(0, 1, 2, 3)])
    scene.collection.objects.link(bpy.data.objects.new("road", road))
    for thing in objects:
        thing.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    scene.render.bake.margin = 12
    scene.render.bake.use_clear = True
    bpy.ops.object.bake(type="AO")
    image.filepath_raw = path
    image.file_format = "PNG"
    image.save()


rear = build_side()
build_top()
build_ends()
build_cab()
build_trim(rear)
build_bumpers()
build_front()
build_rear()
build_mirror()
for name, part in half.items():
    if name in ("Body", "Cabin"):
        parts[name].take(part)
        parts[name].take(part, True)
parts["WingFR"].take(half["WingF"])
parts["WingRR"].take(half["WingR"])
parts["WingFL"], parts["WingRL"] = Part(), Part()
parts["WingFL"].take(half["WingF"], True)
parts["WingRL"].take(half["WingR"], True)
parts["WheelSteel"], parts["WheelCover"] = Part(), Part()
build_wheel(parts["WheelSteel"], False)
build_wheel(parts["WheelCover"], True)
args = sys.argv[sys.argv.index("--") + 1:]
write_glb(args[0], {k: v.arrays() for k, v in parts.items()}, "Demo Hill sedan_mesh.py")
if len(args) > 1:
    bake_ao(args[1])
