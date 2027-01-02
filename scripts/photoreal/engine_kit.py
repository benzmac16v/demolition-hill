# SPDX-License-Identifier: GPL-3.0-or-later
"""Modelling kit for build-engines.py: castings, pressings, pipes, hoses, wires
and bolts as one mesh, in the game's axes (Y up, -Z forward, metres).

Everything is made of few corners with soft edges: flats keep their own normals
and a narrow bevel between them turns the light. What a corner carries besides
its place is read by game/shaders/engine_photo.gdshader:

COLOR    the tint, and in alpha how much light reaches the spot (baked)
TEXCOORD metres over the surface
TEXCOORD_1  x: the material's number, and after the point how far the corner
         goes along with the crushed nose; y: how far it hangs once the car is
         wrecked, 0 to 30 (31: it turns with the fan), and after the point how
         far it goes along with the engine
"""
import math

import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import tessellate_polygon

# Materials: the order is the shader's (`STUFF` there).
(ENGINE_PAINT, COVER_PAINT, IRON, ALLOY, STEEL, BLACK, RUBBER, PLASTIC, CORE, RIBBED, PLATED, EXHAUST, PAINTED, BODY, CLEAR, CHROME) = range(16)
WHITE = (1.0, 1.0, 1.0)
FAN = 31.0


def vec(*a):
    return np.array(a, float)


def unit(v):
    v = np.asarray(v, float)
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def frame(z, up=(0, 1, 0)):
    """Columns x, y, z of a right-handed set whose z runs along `z`."""
    z = unit(z)
    up = np.asarray(up, float)
    if abs(z @ unit(up)) > 0.98:
        up = vec(0, 0, -1) if abs(z[2]) < 0.9 else vec(1, 0, 0)
    x = unit(np.cross(up, z))
    return np.stack([x, np.cross(z, x), z], 1)


def place(at=(0, 0, 0), turn=None, scale=1.0):
    m = np.eye(4)
    m[:3, :3] = (np.eye(3) if turn is None else turn) * scale
    m[:3, 3] = at
    return m


def turned(x=0.0, y=0.0, z=0.0):
    """Degrees, as Godot's Euler angles."""
    a, b, c = (math.radians(v) for v in (x, y, z))
    rx = np.array([[1, 0, 0], [0, math.cos(a), -math.sin(a)], [0, math.sin(a), math.cos(a)]])
    ry = np.array([[math.cos(b), 0, math.sin(b)], [0, 1, 0], [-math.sin(b), 0, math.cos(b)]])
    rz = np.array([[math.cos(c), -math.sin(c), 0], [math.sin(c), math.cos(c), 0], [0, 0, 1]])
    return ry @ rx @ rz


def rounded(points, radius=0.004, steps=1, closed=True):
    """Corners of an outline rounded off: (points, normals to the right of the
    way round). `radius` may be a list, one for each corner."""
    p = np.asarray(points, float)
    n = len(p)
    radii = radius if isinstance(radius, (list, tuple)) else [radius] * n
    spots, outs = [], []
    for i in range(n):
        if not closed and i in (0, n - 1):
            d = unit(p[1] - p[0]) if i == 0 else unit(p[-1] - p[-2])
            spots.append(p[i])
            outs.append([d[1], -d[0]])
            continue
        a, b, c = p[i - 1], p[i], p[(i + 1) % n]
        la, lc = np.linalg.norm(a - b), np.linalg.norm(c - b)
        da, dc = (b - a) / max(la, 1e-9), (c - b) / max(lc, 1e-9)
        na, nc = np.array([da[1], -da[0]]), np.array([dc[1], -dc[0]])
        bend = math.acos(float(np.clip(da @ dc, -1, 1)))
        if bend < 0.02:
            spots.append(b)
            outs.append(unit(na + nc))
            continue
        t = min(radii[i] * math.tan(min(bend, 2.8) / 2), la * 0.45, lc * 0.45)
        start, end = b - da * t, b + dc * t
        for k in range(steps + 1):
            f = k / steps
            # A quadratic curve is near enough to an arc.
            spots.append((1 - f) ** 2 * start + 2 * f * (1 - f) * b + f * f * end)
            outs.append(unit(na * (1 - f) + nc * f))
    return np.array(spots), np.array(outs)


def smooth_path(points, per=6):
    """Catmull-Rom through the points."""
    p = np.asarray(points, float)
    if len(p) < 3 or per <= 1:
        return p
    q = np.concatenate([[2 * p[0] - p[1]], p, [2 * p[-1] - p[-2]]])
    out = []
    for i in range(1, len(q) - 2):
        # Centripetal, so that uneven spacing makes no loops.
        t = [0.0]
        for k in range(3):
            t.append(t[-1] + max(np.linalg.norm(q[i + k] - q[i + k - 1]), 1e-6) ** 0.5)
        for f in np.linspace(t[1], t[2], per, endpoint=False):
            a1 = (t[1] - f) / (t[1] - t[0]) * q[i - 1] + (f - t[0]) / (t[1] - t[0]) * q[i]
            a2 = (t[2] - f) / (t[2] - t[1]) * q[i] + (f - t[1]) / (t[2] - t[1]) * q[i + 1]
            a3 = (t[3] - f) / (t[3] - t[2]) * q[i + 1] + (f - t[2]) / (t[3] - t[2]) * q[i + 2]
            b1 = (t[2] - f) / (t[2] - t[0]) * a1 + (f - t[0]) / (t[2] - t[0]) * a2
            b2 = (t[3] - f) / (t[3] - t[1]) * a2 + (f - t[1]) / (t[3] - t[1]) * a3
            out.append((t[2] - f) / (t[2] - t[1]) * b1 + (f - t[1]) / (t[2] - t[1]) * b2)
    out.append(p[-1])
    return np.array(out)


class Kit:
    """One mesh being built. `near` is False for the version seen from afar,
    which leaves out the small parts and uses fewer corners for the rest."""

    def __init__(self, near=True):
        self.near = near
        self.p, self.n, self.uv, self.c, self.m, self.t = [], [], [], [], [], []
        self.w = []
        self.count = 0
        self.at = np.eye(4)
        self.follow = (0.0, 0.0, 0.0)  # with the nose, with the engine, hanging
        self.shell = []  # what stands in the light but isn't drawn: (p, tri)

    # --- Filing -------------------------------------------------------------------

    def add(self, p, n, uv, tri, stuff, tint=WHITE, follow=None):
        p, n = np.asarray(p, float), unit(n)
        uv = np.zeros((len(p), 2)) if uv is None else np.asarray(uv, float)
        tri = np.asarray(tri, int).reshape(-1, 3)
        if len(tri) == 0:
            return
        scale = np.linalg.norm(self.at[:3, 0])
        p = p @ self.at[:3, :3].T + self.at[:3, 3]
        n = unit(n @ self.at[:3, :3].T)
        a, b, c = p[tri[:, 0]], p[tri[:, 1]], p[tri[:, 2]]
        cross = np.cross(b - a, c - a)
        tri = tri[np.linalg.norm(cross, axis=1) > 1e-12]
        a, b, c = p[tri[:, 0]], p[tri[:, 1]], p[tri[:, 2]]
        wrong = (np.cross(b - a, c - a) * n[tri].mean(1)).sum(1) < 0
        tri[wrong] = tri[wrong][:, ::-1]
        follow = self.follow if follow is None else follow
        w = follow(p) if callable(follow) else np.asarray(follow, float)
        self.p.append(p)
        self.n.append(n)
        self.uv.append(uv * scale)
        self.c.append(np.broadcast_to(np.asarray(tint, float), (len(p), 3)))
        self.m.append(np.full(len(p), stuff))
        self.w.append(np.broadcast_to(w, (len(p), 3)))
        self.t.append(tri + self.count)
        self.count += len(p)

    def triangles(self):
        return sum(len(t) for t in self.t)

    # --- Shapes -------------------------------------------------------------------

    def prism(self, outline, z0, z1, stuff, tint=WHITE, radius=0.006, bevel=0.004, steps=None, at=None, turn=None, curve=1, scale_to=None, caps=(True, True), follow=None):
        """An outline in x and y run from z0 to z1. `scale_to`: (sx, sy, dx, dy)
        it has become at z1."""
        out = np.asarray(outline, float)
        area = np.sum(out[:, 0] * np.roll(out[:, 1], -1) - np.roll(out[:, 0], -1) * out[:, 1])
        if area < 0:
            out = out[::-1]
            if isinstance(radius, (list, tuple)):
                radius = list(radius)[::-1]
        q, qn = rounded(out, radius, curve if self.near else 1)
        count = len(q)
        length = z1 - z0
        bevel = min(bevel, abs(length) * 0.45)
        steps = steps or (max(1, int(abs(length) / 0.05)) if self.near else 1)
        zs = np.linspace(z0 + bevel, z1 - bevel, steps + 1)
        ring = np.arange(count + 1) % count
        along = np.concatenate([[0], np.cumsum(np.linalg.norm(q[ring[1:]] - q[ring[:-1]], axis=1))])

        def moved(pts, z):
            if scale_to is None:
                return pts
            f = (z - z0) / length
            sx, sy, dx, dy = scale_to
            return pts * [1 + (sx - 1) * f, 1 + (sy - 1) * f] + np.array([dx, dy]) * f
        p, n, uv, tri = [], [], [], []
        for z in zs:
            e = moved(q, z)[ring]
            p.append(np.column_stack([e, np.full(count + 1, z)]))
            n.append(np.column_stack([qn[ring], np.zeros(count + 1)]))
            uv.append(np.column_stack([along, np.full(count + 1, z)]))
        stride = count + 1
        for i in range(len(zs) - 1):
            k = np.arange(count) + i * stride
            tri += [np.column_stack([k, k + 1, k + stride + 1]), np.column_stack([k, k + stride + 1, k + stride])]
        for end, z, first, wanted in ((-1, z0, 0, caps[0]), (1, z1, (len(zs) - 1) * stride, caps[1])):
            if not wanted:
                continue
            inner = moved(q - qn * bevel, z)
            base = sum(len(a) for a in p)
            p.append(np.column_stack([inner[ring], np.full(count + 1, z)]))
            n.append(np.tile([0, 0, end], (count + 1, 1)))
            uv.append(inner[ring])
            k = np.arange(count)
            tri += [np.column_stack([k + first, k + first + 1, k + base + 1]), np.column_stack([k + first, k + base + 1, k + base])]
            face = tessellate_polygon([[Vector((x, y, 0)) for x, y in inner]])
            tri.append(np.array(face, int).reshape(-1, 3) + base)
        p, n = np.concatenate(p), np.concatenate(n)
        self._put(p, n, np.concatenate(uv), np.concatenate(tri), stuff, tint, at, turn, follow)

    def _put(self, p, n, uv, tri, stuff, tint, at, turn, follow):
        if turn is not None:
            p, n = p @ np.asarray(turn).T, n @ np.asarray(turn).T
        if at is not None:
            p = p + np.asarray(at, float)
        self.add(p, n, uv, tri, stuff, tint, follow)

    def box(self, size, at, stuff, tint=WHITE, turn=None, bevel=0.003, follow=None, steps=None):
        x, y, z = (s / 2 for s in size)
        bevel = min(bevel, x * 0.8, y * 0.8, z * 0.8)
        self.prism([(-x, -y), (x, -y), (x, y), (-x, y)], -z, z, stuff, tint, bevel, bevel, steps, at, turn, follow=follow)

    def lathe(self, profile, at, axis, stuff, tint=WHITE, sides=20, soft=0.002, follow=None, up=(0, 1, 0), squash=1.0):
        """(radius, height) pairs turned round `axis` from `at`."""
        sides = sides if self.near else max(6, min(sides, 10))
        q, qn = rounded(profile, soft, 1, closed=False)
        q[:, 0] = np.maximum(q[:, 0], 0.0)
        a = np.linspace(0, 2 * math.pi, sides + 1)
        ring = np.column_stack([np.cos(a), np.sin(a) * squash])
        p, n, uv = [], [], []
        along = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(q, axis=0), axis=1))])
        for (r, h), (nr, nh), s in zip(q, qn, along):
            p.append(np.column_stack([ring * r, np.full(sides + 1, h)]))
            n.append(np.column_stack([ring * nr, np.full(sides + 1, nh)]))
            uv.append(np.column_stack([a * max(r, 0.01), np.full(sides + 1, s)]))
        k = np.arange(sides)
        stride = sides + 1
        tri = [t for i in range(len(q) - 1) for t in (np.column_stack([k + i * stride, k + i * stride + 1, k + (i + 1) * stride + 1]), np.column_stack([k + i * stride, k + (i + 1) * stride + 1, k + (i + 1) * stride]))]
        p, n = np.concatenate(p), np.concatenate(n)
        # Outward: whichever way the profile was given.
        mid = sum(r for r, _ in profile) / len(profile)
        if mid > 0 and (qn[:, 0] * np.gradient(q[:, 1])).sum() < 0:
            n = -n
        self._put(p, n, np.concatenate(uv), np.concatenate(tri), stuff, tint, at, frame(axis, up), follow)

    def disc(self, at, axis, radius, height, stuff, tint=WHITE, sides=20, hole=0.0, soft=0.0015, follow=None):
        """A plain drum, standing on `at`."""
        self.lathe([(hole, 0), (radius, 0), (radius, height), (hole, height)], at, axis, stuff, tint, sides, soft, follow)

    def sweep(self, points, radius, stuff, tint=WHITE, sides=10, per=6, caps=False, squash=1.0, up=(0, 1, 0), ends=None, follow=None):
        """A pipe through the points. `radius`: one, or one for each point.
        `ends`: what the two ends follow; the rest lies in between."""
        near = self.near
        sides = sides if near else max(4, sides // 2)
        points = np.asarray(points, float)
        p = smooth_path(points, per if near else max(1, per // 3))
        t = unit(np.gradient(p, axis=0))
        s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
        if np.ndim(radius):
            # By the corners given, which the path goes through.
            r = np.interp(np.linspace(0, len(points) - 1, len(p)), np.arange(len(points)), radius)
        else:
            r = np.full(len(p), radius)
        x = frame(t[0], up)[:, 0]
        rows, outs, uvs = [], [], []
        a = np.linspace(0, 2 * math.pi, sides + 1)
        for i in range(len(p)):
            x = unit(x - t[i] * (x @ t[i]))
            y = np.cross(t[i], x)
            ring = np.cos(a)[:, None] * x + np.sin(a)[:, None] * y * squash
            out = unit(np.cos(a)[:, None] * x * squash + np.sin(a)[:, None] * y)
            rows.append(p[i] + ring * r[i])
            outs.append(out)
            uvs.append(np.column_stack([a * r.mean(), np.full(sides + 1, s[i])]))
        k = np.arange(sides)
        stride = sides + 1
        tri = [q for i in range(len(p) - 1) for q in (np.column_stack([k + i * stride, k + i * stride + 1, k + (i + 1) * stride + 1]), np.column_stack([k + i * stride, k + (i + 1) * stride + 1, k + (i + 1) * stride]))]
        if ends is not None:
            f = np.repeat(s / s[-1], stride)[:, None]
            follow = np.asarray(ends[0], float) * (1 - f) + np.asarray(ends[1], float) * f
            if len(ends) > 2:  # what it does in the middle
                follow = follow + np.asarray(ends[2], float) * 4 * f * (1 - f)
        self.add(np.concatenate(rows), np.concatenate(outs), np.concatenate(uvs), np.concatenate(tri), stuff, tint, follow)
        if caps:
            for i, way in ((0, -1), (-1, 1)):
                fan = np.column_stack([np.zeros(sides, int), k + 1, k + 2])
                w = None if ends is None else np.asarray(ends[0 if i == 0 else 1], float)
                self.add(np.concatenate([[p[i]], rows[i]]), np.tile(t[i] * way, (stride + 1, 1)), None, fan, stuff, tint, w if ends is not None else follow)
        return p

    def sheet(self, grid, stuff, tint=WHITE, follow=None, thick=0.0, uv=None):
        """A surface through a grid of places, [i][j]; smooth."""
        g = np.asarray(grid, float)
        a, b = g.shape[:2]
        n = unit(np.cross(np.gradient(g, axis=0), np.gradient(g, axis=1)))
        u = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(g[:, b // 2], axis=0), axis=1))])
        v = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(g[a // 2], axis=0), axis=1))])
        uvs = np.stack(np.meshgrid(u, v, indexing="ij"), -1).reshape(-1, 2) if uv is None else uv
        i, j = np.meshgrid(np.arange(a - 1), np.arange(b - 1), indexing="ij")
        k = (i * b + j).ravel()
        tri = np.concatenate([np.column_stack([k, k + 1, k + b + 1]), np.column_stack([k, k + b + 1, k + b])])
        p, q = g.reshape(-1, 3), n.reshape(-1, 3)
        self.add(p, q, uvs, tri, stuff, tint, follow)
        if thick:
            self.add(p - q * thick, -q, uvs, tri, stuff, tint, follow)

    # --- Small parts ----------------------------------------------------------------

    def bolt(self, at, axis, size=0.006, stuff=STEEL, tint=(0.62, 0.6, 0.55), washer=True, follow=None):
        """A hexagon head, `size` its radius, and the end of its thread."""
        if not self.near:
            return
        a = (np.arange(6) + 0.3) * math.pi / 3
        hexagon = np.column_stack([np.cos(a), np.sin(a)]) * size
        turn = frame(axis)
        if washer:
            self.lathe([(size * 1.45, 0), (size * 1.45, size * 0.25), (size * 0.5, size * 0.25)], at, axis, stuff, tint, 8, 0.0, follow)
        self.prism(hexagon, 0.0, size * 1.2, stuff, tint, 0.0003, size * 0.15, 1, at, turn, caps=(False, True), follow=follow)

    def bolts(self, places, axis, size=0.006, **more):
        for at in places:
            self.bolt(at, axis, size, **more)

    def clamp(self, at, axis, radius, follow=None):
        """A worm-drive hose clip."""
        r = radius + 0.0012
        self.lathe([(r, -0.005), (r + 0.0015, -0.005), (r + 0.0015, 0.005), (r, 0.005)], at, axis, STEEL, (0.7, 0.68, 0.64), 16, 0.0, follow)
        if self.near:
            f = frame(axis)
            self.box((0.009, 0.007, 0.013), np.asarray(at) + f[:, 0] * (r + 0.004), STEEL, (0.66, 0.64, 0.6), f, 0.001, follow)

    def hose(self, points, radius, ends=None, tint=(0.055, 0.055, 0.056), stuff=RUBBER, sides=14, clips=True, per=7, follow=None):
        p = self.sweep(points, radius, stuff, tint, sides, per, True, ends=ends, follow=follow)
        if clips:
            n = max(1, len(p) // 14)
            for i, way, w in ((n, p[n] - p[0], 0), (-1 - n, p[-1] - p[-1 - n], 1)):
                self.clamp(p[i], way, radius if not np.ndim(radius) else radius[0 if w == 0 else -1], ends[w] if ends is not None else follow)
        return p

    def wire(self, points, radius=0.0035, tint=(0.05, 0.05, 0.055), ends=None, per=7, stuff=RUBBER, follow=None):
        if self.near:
            self.sweep(points, radius, stuff, tint, 6, per, False, ends=ends, follow=follow)

    def loom(self, points, radius=0.009, ends=None, follow=None):
        """Wires in a ribbed sleeve."""
        self.sweep(points, radius, RIBBED, (0.05, 0.05, 0.052), 8, 7, False, ends=ends, follow=follow)

    def belt(self, pulleys, z, width=0.011, follow=None):
        """Round the outside of (x, y, radius) pulleys, in the plane at `z`."""
        pts = np.concatenate([np.column_stack([x + r * np.cos(a), y + r * np.sin(a)]) for x, y, r in pulleys for a in [np.linspace(0, 2 * math.pi, 40, endpoint=False)]])
        order = pts[np.lexsort((pts[:, 1], pts[:, 0]))]

        def half(seq):
            hull = []
            for q in seq:
                while len(hull) > 1 and (hull[-1] - hull[-2]) @ [q[1] - hull[-2][1], hull[-2][0] - q[0]] <= 0:
                    hull.pop()
                hull.append(q)
            return hull[:-1]
        loop = np.array(half(order) + half(order[::-1]))
        # Long straights get corners of their own, for the light.
        mid = loop.mean(0)
        out = unit(loop - mid)
        d = np.roll(loop, -1, 0) - np.roll(loop, 1, 0)
        out = unit(np.column_stack([d[:, 1], -d[:, 0]]))
        h, t = width / 2, 0.007
        section = [(0, -h), (t, -h), (t, h), (0, h)]
        ring = np.arange(len(loop) + 1) % len(loop)
        along = np.concatenate([[0], np.cumsum(np.linalg.norm(loop[ring[1:]] - loop[ring[:-1]], axis=1))])
        for k in range(4):
            (a, za), (b, zb) = section[k], section[(k + 1) % 4]
            if k == 3:
                continue
            p = np.concatenate([np.column_stack([loop[ring] + out[ring] * o, np.full(len(ring), z + w)]) for o, w in ((a, za), (b, zb))])
            way = np.column_stack([out[ring], np.zeros(len(ring))]) if k == 1 else np.tile([0, 0, -1.0 if k == 0 else 1.0], (len(ring), 1))
            i = np.arange(len(loop))
            m = len(ring)
            uv = np.concatenate([np.column_stack([np.full(m, v), along]) for v in (0.0, width)])
            self.add(p, np.tile(way, (2, 1)), uv, np.concatenate([np.column_stack([i, i + 1, i + m + 1]), np.column_stack([i, i + m + 1, i + m])]), RUBBER, (0.06, 0.06, 0.062), follow)

    def pulley(self, at, radius, width=0.022, grooves=1, stuff=BLACK, tint=(0.09, 0.09, 0.092), hub=STEEL, sides=28):
        """Faces -Z; `at` is the middle of its face."""
        prof = [(0.0, 0.006), (radius * 0.35, 0.006), (radius * 0.42, 0.010), (radius * 0.8, 0.010), (radius * 0.84, 0.0), (radius, 0.0)]
        for g in range(grooves):
            a, b = width * g / grooves, width * (g + 1) / grooves
            prof += [(radius, a + 0.0015), (radius - 0.009, (a + b) / 2 - 0.002), (radius - 0.009, (a + b) / 2 + 0.002), (radius, b - 0.0015)]
        prof += [(radius, width), (0.0, width)]
        self.lathe(prof, at, (0, 0, 1), stuff, tint, sides, 0.0008)
        self.bolt(np.asarray(at, float) + [0, 0, 0.006], (0, 0, -1), 0.010)
        if self.near and radius > 0.045:
            for k in range(4):
                a = math.pi / 4 + k * math.pi / 2
                self.bolt(np.asarray(at, float) + [math.cos(a) * radius * 0.6, math.sin(a) * radius * 0.6, 0.010], (0, 0, -1), 0.005)

    # --- Light ------------------------------------------------------------------------

    def bake(self, rays=40, reach=0.45, extra=()):
        """Each corner's share of open sky, into the tints' alpha."""
        p, n = np.concatenate(self.p), np.concatenate(self.n)
        t = np.concatenate(self.t)
        verts, faces = [p], [t]
        base = len(p)
        for q, f in [*self.shell, *extra]:
            verts.append(np.asarray(q, float))
            faces.append(np.asarray(f, int) + base)
            base += len(q)
        tree = BVHTree.FromPolygons(np.concatenate(verts).tolist(), np.concatenate(faces).tolist(), all_triangles=True)
        k = np.arange(rays) + 0.5
        z = np.sqrt(1 - k / rays)
        r = np.sqrt(k / rays)
        a = k * 2.399963
        cone = np.column_stack([r * np.cos(a), r * np.sin(a), z])
        # Corners in the same place looking the same way share an answer.
        key = np.round(np.concatenate([p * 2000, n * 20], 1)).astype(np.int64)
        _, first, back = np.unique(key, axis=0, return_index=True, return_inverse=True)
        light = np.ones(len(first))
        for i, j in enumerate(first):
            f = frame(n[j])
            start = Vector(p[j] + n[j] * 0.0015)
            total = 0.0
            for d in cone @ f.T:
                hit = tree.ray_cast(start, Vector(d), reach)
                # Light comes from above more than from the ground.
                weight = 0.65 + 0.35 * d[1]
                total += weight * (1.0 if hit[3] is None else (hit[3] / reach) ** 1.5 * 0.6)
            light[i] = total / sum(0.65 + 0.35 * d[1] for d in cone @ f.T)
        self.light = light[back.ravel()]
        return self.light

    def part(self):
        """What write_glb takes."""
        p, n, uv = np.concatenate(self.p), np.concatenate(self.n), np.concatenate(self.uv)
        tint, stuff, w = np.concatenate(self.c), np.concatenate(self.m), np.concatenate(self.w)
        nose, engine, hang = (np.clip(w[:, i], 0, 1) if i < 2 else w[:, i] for i in range(3))
        hang = np.where(hang >= FAN, FAN, np.round(np.clip(hang, 0, 1) * 30))
        second = np.column_stack([stuff + 0.05 + 0.9 * nose, hang + 0.05 + 0.9 * engine])
        return p, n, np.column_stack([tint, self.light]), uv, np.concatenate(self.t), second
