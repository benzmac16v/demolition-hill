# SPDX-License-Identifier: GPL-3.0-or-later
"""The spectators' cars for build-fair-models.py, run inside Blender.

Nobody's design in particular: a saloon, an estate and a hatchback of the
eighties and nineties and a pickup, each from a handful of measurements. The
body is a skin over cross-sections with the wheel arches and the cabin cut
out of it, so light runs along it as on pressed steel. Everything but the
panes is one surface; which stuff each corner is made of is in the vertex
colours' alpha (see STUFF and parked_car.gdshader).

Axes as in fairkit: Y up, the nose toward -Z, metres.
"""
import math
import random

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.geometry import delaunay_2d_cdt

import fairkit
from fairkit import TURN, add, bar, box, finish, ring, tube, turned

STUFF = ["paint", "black", "tyre", "bright", "alloy", "lamp", "amber", "red", "white", "seat", "plate", "gap", "bed", "pane", "lining", "stripe"]


def smooth(a, b, t):
    """0 at a to 1 at b, whichever is the greater."""
    t = min(1.0, max(0.0, (t - a) / (b - a)))
    return t * t * (3 - 2 * t)


def along(points, z):
    """A smooth line through (z, y) points."""
    if z <= points[0][0]:
        return points[0][1]
    for i, ((z0, y0), (z1, y1)) in enumerate(zip(points, points[1:])):
        if z <= z1:
            before = points[i - 1] if i else (2 * z0 - z1, 2 * y0 - y1)
            after = points[i + 2] if i + 2 < len(points) else (2 * z1 - z0, 2 * y1 - y0)
            m0 = (y1 - before[1]) / (z1 - before[0]) * (z1 - z0)
            m1 = (after[1] - y0) / (after[0] - z0) * (z1 - z0)
            t = (z - z0) / (z1 - z0)
            return y0 * (2 * t**3 - 3 * t**2 + 1) + m0 * (t**3 - 2 * t**2 + t) + y1 * (3 * t**2 - 2 * t**3) + m1 * (t**3 - t**2)
    return points[-1][1]


def grid(fn, us, vs, mat, back=False, **more):
    """A sheet through fn(u, v); `mat` may be a function of u and v."""
    named = mat if callable(mat) else lambda u, v: mat
    for name in sorted({named((a + b) / 2, (c + d) / 2) for a, b in zip(us, us[1:]) for c, d in zip(vs, vs[1:])}):
        bm = bmesh.new()
        made = [[bm.verts.new(fn(u, v)) for v in vs] for u in us]
        for i in range(len(us) - 1):
            for j in range(len(vs) - 1):
                if named((us[i] + us[i + 1]) / 2, (vs[j] + vs[j + 1]) / 2) == name:
                    face = (made[i][j], made[i + 1][j], made[i + 1][j + 1], made[i][j + 1])
                    bm.faces.new(face[::-1] if back else face)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        bm.normal_update()
        add(bm, name, smooth=True, **more)


def steps(a, b, n):
    return [a + (b - a) * i / n for i in range(n + 1)]


def rounded(points, radius, n=4):
    """A closed outline with its corners taken round."""
    out = []
    for i, p in enumerate(points):
        p = Vector(p)
        a, b = Vector(points[i - 1]) - p, Vector(points[(i + 1) % len(points)]) - p
        r = min(radius, a.length * 0.45, b.length * 0.45)
        a, b = p + a.normalized() * r, p + b.normalized() * r
        for k in range(n + 1):
            t = k / n
            out.append(tuple(a * (1 - t) ** 2 + p * 2 * t * (1 - t) + b * t * t))
    return out


def shrunk(points, by):
    """The outline moved in by `by` all round; it runs counter-clockwise."""
    out = []
    area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(points, points[1:] + points[:1]))
    for i, p in enumerate(points):
        d = Vector(points[(i + 1) % len(points)]) - Vector(points[i - 1])
        n = Vector((-d.y, d.x)).normalized() * (1 if area > 0 else -1)
        out.append((p[0] + n.x * by, p[1] + n.y * by))
    return out


def within(p, outline):
    hit = False
    for a, b in zip(outline, outline[1:] + outline[:1]):
        if (a[1] > p[1]) != (b[1] > p[1]) and p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0]:
            hit = not hit
    return hit


def sheet(fn, outline, holes, mat, step=0.09, back=False, **more):
    """A flat drawing with holes, bent into place by fn(a, b)."""
    points, edges = [], []
    for loop in [outline, *holes]:
        at = len(points)
        points += loop
        edges += [(at + i, at + (i + 1) % len(loop)) for i in range(len(loop))]
    low = [min(p[i] for p in outline) for i in (0, 1)]
    high = [max(p[i] for p in outline) for i in (0, 1)]
    for i in range(1, int((high[0] - low[0]) / step) + 1):
        for j in range(1, int((high[1] - low[1]) / step) + 1):
            p = (low[0] + i * step, low[1] + j * step)
            if within(p, outline) and not any(within(p, h) for h in holes) and min(math.dist(p, q) for q in points[:at + len(loop)]) > step * 0.4:
                points.append(p)
    verts, _, faces, *_ = delaunay_2d_cdt([Vector(p) for p in points], edges, [], 0, 1e-6)
    bm = bmesh.new()
    made = [bm.verts.new(fn(v.x, v.y)) for v in verts]
    for f in faces:
        middle = sum((verts[i] for i in f), Vector((0, 0))) / len(f)
        if within(middle, outline) and not any(within(middle, h) for h in holes):
            bm.faces.new([made[i] for i in f])
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.normal_update()
    # Outward is away from the middle of the car.
    out = sum((f.normal.x * f.calc_center_median().x * f.calc_area() for f in bm.faces))
    if (out < 0) != back:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
        bm.normal_update()
    add(bm, mat, smooth=True, **more)


class Car:
    def __init__(self, name, **m):
        self.name = name
        self.__dict__.update(m)
        self.front, self.back = -self.long / 2, self.long / 2
        self.axles = (self.front + self.overhang[0], self.back - self.overhang[1])

    # --- Shape ---

    def bent(self, x, y, z):
        """Nose and tail bow out in plan and lean back above the bumper."""
        for end, way in ((self.front, -1), (self.back, 1)):
            near = 1.0 - min(1.0, abs(z - end) / 0.75)
            if near > 0.0:
                # Tucked in under the bumper, out of the sun.
                z -= way * near * 0.45 * max(0.0, self.bump_at - 0.03 - y)
                z -= way * near * near * (self.bow * (x / self.half) ** 2 + self.rake[0 if way < 0 else 1] * max(0.0, y - 0.5))
        return Vector((x, y, z))

    def side_x(self, y, z):
        """How far out the body is at a height."""
        top = along(self.top, z)
        t = (y - self.sill) / max(0.1, top - self.sill)
        ends = max(0.0, abs(z) / (self.long / 2) - 0.45) / 0.55
        wide = self.half * (1.0 - self.taper * ends * ends)
        x = wide * (1.0 - 0.075 * max(0.0, 0.42 - t) ** 1.6 / 0.25 - 0.085 * max(0.0, t - 0.55) ** 1.8 / 0.24)
        # One pressed line along the flank.
        return x - 0.011 * smooth(0.70, 0.73, t) + 0.006 * smooth(0.62, 0.70, t) * (1 - smooth(0.70, 0.73, t))

    def section(self, z, rich):
        """Half a cross-section, sill to middle, as (x, y)."""
        r_end = self.round_end
        gap = min(z - self.front, self.back - z)
        d = r_end - math.sqrt(max(0.0, r_end**2 - max(0.0, r_end - gap) ** 2))
        top = along(self.top, z)
        r = self.shoulder
        rows = [0.0, 0.03, 0.1, 0.25, 0.42, 0.56, 0.66, 0.72, 0.75, 0.85, 1.0] if rich else [0.0, 0.1, 0.42, 0.72, 1.0]
        line = []
        high = top - r - d
        for t in rows:
            y = self.sill + (high - self.sill) * t
            line.append((self.side_x(y, z) - d - (0.012 if t == 0.0 else 0.0), max(y, self.sill + d)))
        x0 = line[-1][0]
        for k in range(1, 6 if rich else 3):
            a = math.pi / 2 * k / (5 if rich else 2)
            line.append((x0 - r * (1 - math.cos(a)), high + r * math.sin(a)))
        x1, y1 = line[-1]
        across = [0.93, 0.8, 0.62, 0.55, 0.5, 0.25, 0.0] if rich else [0.6, 0.0]
        for f in across:
            # A bonnet a little higher in the middle, with a crease either side.
            raised = self.crown * (1 - f * f) + (0.008 * (1 - smooth(0.52, 0.6, f)) if z < self.foot else 0.0)
            line.append((x1 * f, y1 + raised))
        return line

    def body(self, rich):
        n = 78 if rich else 26
        zs = [self.front + self.round_end * (1 - math.cos(math.pi / 2 * k / 5)) for k in range(5 if rich else 1)]
        zs += steps(self.front + self.round_end, self.back - self.round_end, n)
        zs += [self.back - self.round_end * (1 - math.cos(math.pi / 2 * k / 5)) for k in range(4 if rich else 0, -1, -1)]
        bm = bmesh.new()
        rings = []
        for z in zs:
            half = self.section(z, rich)
            whole = [(x, y) for x, y in half] + [(-x, y) for x, y in half[-2::-1]]
            rings.append([bm.verts.new(self.bent(x, y, z)) for x, y in whole])
        count = len(rings[0])
        for a, b in zip(rings, rings[1:]):
            for i in range(count):
                j = (i + 1) % count
                bm.faces.new((a[i], a[j], b[j], b[i]))
        # Ends: strips straight across from side to side, which follow the bow.
        for z, end in ((zs[0], rings[0]), (zs[-1], rings[-1])):
            half = count // 2
            cols = steps(1.0, -1.0, 10 if rich else 4)
            rows = [[end[i], *[bm.verts.new(self.bent(end[i].co.x * c, end[i].co.y, z)) for c in cols[1:-1]], end[count - 1 - i]] for i in range(half)]
            for a, b in zip(rows, rows[1:]):
                for k in range(len(cols) - 1):
                    bm.faces.new((a[k], a[k + 1], b[k + 1], b[k]))
            last = rows[-1]
            for k in range(len(cols) - 1):
                bm.faces.new((last[k], last[k + 1], end[half]))
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
        bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if bm.calc_volume() < 0:
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
        cuts = []
        for z in self.axles:
            for s in (-1, 1):
                cut = bmesh.new()
                bmesh.ops.create_cone(cut, cap_ends=True, segments=40 if rich else 18, radius1=self.arch, radius2=self.arch, depth=0.8)
                cut.transform(turned((s * (self.half + 0.08), self.wheel + 0.015, z), (0, 90, 0)))
                cuts.append(cut)
        self.tub = (self.half - 0.13, 0.36, self.foot + 0.1, min(self.tail - 0.06, self.back - 0.3))
        if rich:
            cuts.append(self.hole(*self.tub))
        if self.bed:
            cuts.append(self.hole(self.half - 0.13, self.bed[2], self.bed[0], self.bed[1]))
        self.cut_out(bm, cuts)

    def hole(self, half, floor, z0, z1):
        cut = bmesh.new()
        bmesh.ops.create_cube(cut, size=1.0)
        bmesh.ops.scale(cut, vec=(half * 2, 2.0, z1 - z0), verts=cut.verts)
        bmesh.ops.translate(cut, vec=(0, floor + 1.0, (z0 + z1) / 2), verts=cut.verts)
        return cut

    def stuff_at(self, p, n):
        """What the body is made of at p, facing n."""
        for z in self.axles:
            if abs(p.x) > self.half - 0.36 and math.hypot(p.y - self.wheel - 0.015, p.z - z) < self.arch + 0.003 and (abs(n.x) > 0.95 or n.y < 0.99) and \
                    (math.hypot(p.y - self.wheel - 0.015, p.z - z) < self.arch - 0.03 or n.x * p.x < 0.2):
                return "gap"
        half, floor, z0, z1 = self.tub
        inner = lambda half, floor, z0, z1: abs(p.x) < half + 0.002 and p.y > floor - 0.002 and z0 - 0.002 < p.z < z1 + 0.002
        if self.bed and inner(self.half - 0.13, self.bed[2], self.bed[0], self.bed[1]):
            return "bed"
        if inner(half, floor, z0, z1) and not (n.y > 0.5 and p.y > 0.6):
            return "lining"
        return "gap" if n.y < -0.8 else "paint"

    def cut_out(self, bm, cuts):
        things = []
        for part in [bm, *cuts]:
            mesh = bpy.data.meshes.new("shape")
            part.to_mesh(mesh)
            part.free()
            thing = bpy.data.objects.new("shape", mesh)
            bpy.context.collection.objects.link(thing)
            things.append(thing)
        whole = things[0]
        for face in whole.data.polygons:
            face.use_smooth = True
        uncut = whole.copy()
        uncut.data = whole.data.copy()
        bpy.context.collection.objects.link(uncut)
        for cut in things[1:]:
            modifier = whole.modifiers.new("cut", "BOOLEAN")
            modifier.object, modifier.operation, modifier.solver = cut, "DIFFERENCE", "EXACT"
        bpy.context.view_layer.update()
        done = bmesh.new()
        done.from_mesh(whole.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh())
        done.normal_update()
        kinds = {}
        for face in done.faces:
            kinds.setdefault(self.stuff_at(face.calc_center_median(), face.normal), set()).add(face.index)
        for kind, chosen in sorted(kinds.items()):
            bm = done.copy()
            bm.faces.ensure_lookup_table()
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in chosen], context="FACES")
            thing = add(bm, kind, smooth=kind == "paint", dirt=self.mud)
            if kind != "paint":
                continue
            # Cutting left slivers whose own normals would show as smears;
            # take them from the whole skin.
            uncut.matrix_world = turned().__class__(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
            bpy.context.view_layer.update()
            bpy.context.view_layer.objects.active = thing
            modifier = thing.modifiers.new("skin", "DATA_TRANSFER")
            modifier.object, modifier.use_loop_data = uncut, True
            modifier.data_types_loops, modifier.loop_mapping = {"CUSTOM_NORMAL"}, "POLYINTERP_NEAREST"
            bpy.ops.object.select_all(action="DESELECT")
            thing.select_set(True)
            bpy.ops.object.modifier_apply(modifier="skin")
        done.free()
        for thing in [*things, uncut]:
            bpy.data.objects.remove(thing)

    def mud(self, p):
        behind = max(math.exp(-((p.z - z - 0.42) / 0.3) ** 2) for z in self.axles)
        return max(0.0, 0.85 - (p.y - 0.2) * 1.5) + 0.3 * behind * max(0.0, 1.0 - p.y)

    # --- On the skin ---

    def flank(self, s, y, z, out=0.0):
        p = self.bent(self.side_x(y, z) + out, y, z)
        return Vector((p.x * s, p.y, p.z))

    def seam(self, line, wide=0.006, mat="gap", out=0.0012):
        """A strip along (y, z) points of both flanks."""
        points = []
        for (y0, z0), (y1, z1) in zip(line, line[1:]):
            n = max(1, int(math.hypot(y1 - y0, z1 - z0) / 0.07))
            points += [(y0 + (y1 - y0) * i / n, z0 + (z1 - z0) * i / n) for i in range(n)]
        points.append(line[-1])
        for s in (-1, 1):
            def at(u, v):
                i = int(round(u))
                a, b = points[max(0, i - 1)], points[min(len(points) - 1, i + 1)]
                d = math.hypot(b[0] - a[0], b[1] - a[1])
                ny, nz = (b[1] - a[1]) / d, -(b[0] - a[0]) / d
                return self.flank(s, points[i][0] + ny * v * wide / 2, points[i][1] + nz * v * wide / 2, out * (1.0 if wide < 0.01 or abs(v) < 0.9 else 0.0))
            bend = [-1.0, 1.0] if wide < 0.01 else [-1.0, -0.8, 0.8, 1.0]
            self.facing(at, [float(i) for i in range(len(points))], bend, mat, lambda p: Vector((p.x, 0, 0)))

    def facing(self, fn, us, vs, mat, way, **more):
        """A grid turned to face `way`(point)."""
        a, b, c = fn(us[0], vs[0]), fn(us[1], vs[0]), fn(us[0], vs[1])
        grid(fn, us, vs, mat, back=(b - a).cross(c - a).dot(way(a)) < 0, **more)

    def on_top(self, x, z, up=0.0):
        y = along(self.top, z) + self.crown * (1 - min(1.0, (x / (self.half * 0.86))) ** 2) + (0.008 if abs(x) < 0.4 and z < self.foot else 0.0)
        return self.bent(x, y + up, z)

    def top_seam(self, line, wide=0.007):
        points = []
        for (x0, z0), (x1, z1) in zip(line, line[1:]):
            n = max(1, int(math.hypot(x1 - x0, z1 - z0) / 0.07))
            points += [(x0 + (x1 - x0) * i / n, z0 + (z1 - z0) * i / n) for i in range(n)]
        points.append(line[-1])

        def at(u, v):
            i = int(round(u))
            a, b = points[max(0, i - 1)], points[min(len(points) - 1, i + 1)]
            d = math.hypot(b[0] - a[0], b[1] - a[1])
            return self.on_top(points[i][0] - (b[1] - a[1]) / d * v * wide / 2, points[i][1] + (b[0] - a[0]) / d * v * wide / 2, 0.0015)
        self.facing(at, [float(i) for i in range(len(points))], [-1.0, 1.0], "gap", lambda p: Vector((0, 1, 0)))

    def end_at(self, way, x, y, out=0.0):
        """On the face of the nose (way -1) or tail (1)."""
        p = self.bent(x, y, self.front if way < 0 else self.back)
        return Vector((p.x, p.y, p.z + way * out))

    def on_end(self, way, x, y, wide, high, thick, mat, bevel=0.006, sink=0.02, **more):
        """A block that follows the nose or tail."""
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, vec=(wide, high, thick + sink), verts=bm.verts)
        if wide > 0.2:
            for k in range(1, 8):
                bmesh.ops.bisect_plane(bm, geom=[*bm.verts, *bm.edges, *bm.faces], plane_co=(wide * (k / 8 - 0.5), 0, 0), plane_no=(1, 0, 0))
        for v in bm.verts:
            v.co = self.end_at(way, x + v.co.x, y + v.co.y, way * v.co.z + (thick - sink) / 2)
        bm.normal_update()
        add(bm, mat, bevel=bevel, segments=2, **more)

    def bumper(self, way, mat, y, high, thick, strip):
        """Runs round the corner to the wheel arch."""
        end = self.front if way < 0 else self.back
        reach = self.overhang[0 if way < 0 else 1] - self.arch - 0.06
        wide = self.half * (1 - self.taper) - 0.05
        path = []
        for k in range(4):
            path.append((wide + 0.05 + 0.03, end - way * (reach - (reach - 0.1) * k / 4)))
        for k in range(5):
            a = math.pi / 2 * k / 4
            path.append((wide - 0.02 + 0.1 * math.cos(a), end - way * (0.1 - 0.1 * math.sin(a))))
        path += [(wide * f, end) for f in (0.8, 0.55, 0.28, 0.0)]
        path += [(-x, z) for x, z in path[-2::-1]]
        h, r = high / 2, min(0.022, high * 0.3)
        section = [(-0.03, -h), (thick - r, -h), (thick - r * 0.3, -h + r * 0.3), (thick, -h + r), (thick + 0.004, 0.0), (thick, h - r), (thick - r * 0.3, h - r * 0.3), (thick - r, h), (-0.03, h)]
        ring_at = []
        for i, (x, z) in enumerate(path):
            a, b = path[max(0, i - 1)], path[min(len(path) - 1, i + 1)]
            d = Vector((b[0] - a[0], b[1] - a[1])).normalized()
            n = Vector((d.y, -d.x)) * (1 if way < 0 else -1)
            if n.dot(Vector((x, z * 0.0 + way * 0.001))) < 0 and abs(x) > 0.2 * wide:
                n = -n
            elif abs(x) <= 0.2 * wide:
                n = Vector((0, way))
            ring_at.append((x, z, n))

        def at(u, v):
            x, z, n = ring_at[int(round(u))]
            o, up = section[int(round(v))]
            p = self.bent(min(self.half, max(-self.half, x)), 0.5, z)
            return Vector((x + n.x * o, y + up, p.z + n.y * o))
        for k in (0, len(path) - 1):  # its ends, shut
            bm = bmesh.new()
            face = bm.faces.new([bm.verts.new(at(k, v)) for v in range(len(section))])
            bm.normal_update()
            if face.normal.z * way > 0:
                face.normal_flip()
            add(bm, mat, dirt=0.45)
        middle = len(path) // 2
        us, vs = [float(i) for i in range(len(path))], [float(i) for i in range(len(section))]
        a, b, c = at(middle, 4), at(middle + 1, 4), at(middle, 5)
        grid(at, us, vs, mat, back=(b - a).cross(c - a).z * way < 0, dirt=0.45)
        if strip:
            low = [(thick + 0.001, -0.018), (thick + 0.012, -0.014), (thick + 0.012, 0.014), (thick + 0.001, 0.018)]
            section = low
            grid(at, us, [0.0, 1.0, 2.0, 3.0], strip, back=(b - a).cross(c - a).z * way < 0, dirt=0.3)

    # --- Cabin ---

    def pane_x(self, y, z):
        """The cabin's sides lean in toward the roof."""
        base, t = self.belt, max(0.0, (y - self.belt) / (self.roof - self.belt))
        middle, reach = (self.foot + self.tail) / 2, (self.tail - self.foot) / 2
        return self.half * 0.925 - (self.half * 0.925 - self.wide_roof) * t ** 1.2 - 0.05 * ((z - middle) / reach) ** 2

    def cabin(self, rich):
        belt, roof = self.belt - 0.03, self.roof
        lean_a = lambda y: self.foot + (self.roof0 - self.foot) * ((y - belt) / (roof - belt)) ** 0.94
        lean_d = lambda y: self.tail + (self.roof1 - self.tail) * ((y - belt) / (roof - belt)) ** 0.9
        ys = steps(belt, roof, 6)
        outline = [(lean_a(y), y) for y in ys] + [(z, roof) for z in steps(self.roof0, self.roof1, 8)[1:-1]] + [(lean_d(y), y) for y in ys[::-1]] + [(z, belt) for z in steps(self.tail, self.foot, 10)[1:-1]]
        low, high = self.belt + 0.012, roof - 0.045
        windows = []
        for a, b in self.windows:
            # Ends given as z on the belt, or None to follow the pillar.
            left = [(lean_a(low) + 0.09, low), (lean_a(high) + 0.075, high)] if a is None else [(a, low), (a + 0.015, high)]
            right = [(lean_d(low) - self.c_post[0], low), (lean_d(high) - self.c_post[1], high)] if b is None else [(b, low), (b - 0.005, high)]
            windows.append(rounded([left[0], left[1], right[1], right[0]], 0.035))
        for s in (-1, 1):
            place = lambda out: lambda z, y: Vector((s * (self.pane_x(y, z) + out), y, z))
            if not rich:
                sheet(place(0.0), outline, windows, "paint", step=0.5)
                for w in windows:
                    sheet(place(-0.004), w, [], "pane", step=0.5)
                continue
            sheet(place(0.0), outline, windows, "paint")
            sheet(place(-0.03), outline, windows, "lining", back=True, step=0.2)
            for w in windows:
                # Rubber round the glass, and a bright strip outside of it.
                sheet(place(0.002), shrunk(w, -0.012), [shrunk(w, 0.012)], self.frame, step=0.5)
                sheet(place(-0.006), shrunk(w, 0.004), [], "glass", step=0.12)
        # Roof.
        def over(u, v):
            z0, z1 = self.roof0 - 0.05 * (1 - u * u), self.roof1 + 0.035 * (1 - u * u)
            z = z0 + (z1 - z0) * v
            a = u * math.pi / 2
            edge = 1 - 0.55 * (smooth(0.06, 0.0, v) + smooth(0.94, 1.0, v))
            drop = 0.02 * (smooth(0.03, 0.0, v) + smooth(0.97, 1.0, v))
            x = math.sin(a) * abs(math.sin(a)) ** 0.25 * (self.pane_x(roof, z) + 0.004)
            return Vector((x, roof - 0.006 - drop + self.roof_up * math.cos(a) ** 0.7 * edge, z))
        us = [-1, -0.97, -0.9, -0.8, -0.65, -0.35, 0, 0.35, 0.65, 0.8, 0.9, 0.97, 1] if rich else [-1, -0.8, 0, 0.8, 1]
        vs = [0, 0.02, 0.05, 0.1, 0.3, 0.5, 0.7, 0.9, 0.95, 0.98, 1] if rich else [0, 0.06, 0.94, 1]
        self.facing(over, us, vs, "paint", lambda p: Vector((0, 1, 0)), dirt=0.1)
        if rich:
            self.facing(lambda u, v: over(u, v) - Vector((0, 0.03, 0)), us[::2], [0, 0.5, 1], "lining", lambda p: Vector((0, -1, 0)))
        # Windscreen and back window, edge to edge between the pillars.
        for lean, bow_low, bow_high, way in ((lean_a, 0.13, 0.05, -1), (lean_d, self.back_bow, 0.035, 1)):
            def pane(u, v, out=0.0):
                y = belt + (roof - belt) * v
                z = lean(y)
                bow = bow_low + (bow_high - bow_low) * v
                return Vector((u * self.pane_x(y, z), y + 0.012 * (1 - u * u) * (1 - v), z + way * (bow * (1 - u * u) + out)))
            m, foot, head = 0.055, 0.1 if way < 0 else self.sill_back, 0.94
            us = [-1, -1 + m, *steps(-0.8, 0.8, 8 if rich else 2), 1 - m, 1]
            vs = [0, foot, *([0.35, 0.55, 0.75] if rich else []), head, 1]
            out = lambda p: Vector((0, 0.2, way))
            rim = lambda u, v: "paint" if abs(u) > 1 - m or v > head or (way > 0 and v < foot) else ("black" if v < foot else "none")
            self.facing(pane, us, vs, lambda u, v: "skip" if rim(u, v) == "none" else rim(u, v), out)
            inner = steps(-1 + m, 1 - m, 10 if rich else 2)
            high = steps(foot, head, 5 if rich else 1)
            self.facing(lambda u, v: pane(u, v, -0.004), inner, high, "glass" if rich else "pane", out)
            if rich:
                e, f = 0.018, 0.022
                self.facing(lambda u, v: pane(u, v, 0.002), [-1 + m, -1 + m + e, *steps(-0.85, 0.85, 8), 1 - m - e, 1 - m], [foot, foot + f, *steps(foot + 0.1, head - 0.1, 3), head - f, head],
                            lambda u, v: "black" if abs(u) > 1 - m - e or v < foot + f or v > head - f else "skip", out)
                self.facing(lambda u, v: pane(u, v, -0.03), us, vs, lambda u, v: "skip" if rim(u, v) == "none" else "lining", lambda p: Vector((0, -0.2, -way)))
        for thing in [t for t in bpy.data.objects if t.name.startswith("skip")]:
            fairkit.parts.remove(thing)
            bpy.data.objects.remove(thing)

    def inside(self):
        half, floor, z0, z1 = self.tub
        wide = 0.5
        up = max(0.0, self.belt - 1.055)  # who sits in a truck sits higher
        # Dashboard, wheel, seats.
        box((half * 2, 0.24, 0.32), (0, self.belt - 0.13, z0 + 0.12), "black", bevel=0.05, segments=3)
        ring((-0.36, self.belt - 0.03, z0 + 0.42), 0.18, 0.014, "black", axis="Z", around=24, sides=6)
        bar((-0.36, self.belt - 0.03, z0 + 0.42), (-0.36, self.belt - 0.1, z0 + 0.25), 0.07, 0.07, "black")
        box((0.3, 0.035, 0.02), (-0.36, self.belt - 0.03, z0 + 0.42), "black")
        rows = [z0 + 1.02] if self.bed else [z0 + 1.02, min(z0 + 1.92, z1 - 0.22)]
        for k, z in enumerate(rows):
            seats = [(-0.36, wide), (0.36, wide)] if k == 0 and not self.bed else [(0.0, half * 2 - 0.16)]
            for x, w in seats:
                box((w, 0.17, 0.5), (x, 0.52 + up, z - 0.28), "seat", bevel=0.05, segments=3)
                box((w, 0.56, 0.15), (x, 0.82 + up, z + 0.03), "seat", turn=(-14, 0, 0), bevel=0.055, segments=3)
            for x in (-0.36, 0.36):
                box((0.25, 0.15, 0.09), (x, 1.15 + up, z + 0.13), "seat", turn=(-14, 0, 0), bevel=0.035, segments=3)
        if not self.bed and self.tail - rows[-1] > 0.35:
            box((half * 2, 0.03, self.tail - rows[-1] - 0.12), (0, self.belt - 0.06, (self.tail + rows[-1]) / 2 + 0.06), "lining")
        box((0.2, 0.055, 0.03), (0, self.roof - 0.09, self.roof0 + 0.12), "black", bevel=0.01, segments=2)

    def wheels(self, rich):
        around = 32 if rich else 12
        r, w = self.wheel, 0.098
        rim = r * 0.63
        tread = [(rim, -w * 0.92), (rim + 0.02, -w), (r - 0.045, -w * 1.06), (r - 0.012, -w * 0.9), (r, -w * 0.7), (r, w * 0.7), (r - 0.012, w * 0.9), (r - 0.045, w * 1.06), (rim + 0.02, w), (rim, w * 0.92)]
        dish = {"cap": [(rim, 0.09), (rim - 0.008, 0.096), (rim - 0.022, 0.08), (rim - 0.05, 0.075), (rim - 0.052, 0.088), (rim * 0.45, 0.103), (rim * 0.42, 0.095), (0.05, 0.106), (0.001, 0.112)],
                "steel": [(rim, 0.09), (rim - 0.01, 0.094), (rim - 0.02, 0.07), (rim - 0.045, 0.045), (rim * 0.62, 0.058), (rim * 0.4, 0.075), (0.062, 0.07), (0.058, 0.1), (0.001, 0.104)],
                "alloy": [(rim, 0.09), (rim - 0.012, 0.096), (rim - 0.024, 0.085), (rim - 0.03, 0.05), (rim * 0.5, 0.06), (0.06, 0.082), (0.03, 0.09), (0.001, 0.09)]}[self.rims]
        for z in self.axles:
            for s in (-1, 1):
                place = turned((s * (self.half - 0.125), r, z))
                for mat, line in (("tyre", tread if rich else tread[2:8:5] + tread[7:]), ("alloy" if self.rims != "cap" else "bright", dish if rich else [dish[0], dish[4], dish[-1]])):
                    bm = bmesh.new()
                    made = [[bm.verts.new((s * h, q * math.cos(math.tau * k / around), q * math.sin(math.tau * k / around))) for k in range(around)] for q, h in line]
                    for a, b in zip(made, made[1:]):
                        for k in range(around):
                            n = (k + 1) % around
                            bm.faces.new((a[k], a[n], b[n], b[k])[::s])
                    bm.normal_update()
                    if sum(f.normal.dot(Vector((s * 0.7, *(f.calc_center_median().yz.normalized() * (1.0 if mat == "tyre" else 0.0))))) * f.calc_area() for f in bm.faces) < 0:
                        bmesh.ops.reverse_faces(bm, faces=bm.faces)
                        bm.normal_update()
                    add(bm, mat, place, smooth=True, dirt=0.6)
                if not rich:
                    continue
                # Slots, or the gaps between spokes.
                slots, size, at, depth = {"cap": (12, (0.012, 0.016, 0.03), rim - 0.07, 0.09), "steel": (8, (0.02, 0.035, 0.035), rim * 0.74, 0.044), "alloy": (5, (0.02, 0.055, 0.075), rim * 0.7, 0.05)}[self.rims]
                for k in range(slots):
                    a = math.tau * (k + 0.3) / slots
                    box(size, (s * (self.half - 0.125 + depth), r + at * math.cos(a), z + at * math.sin(a)), "gap", turn=(-math.degrees(a), 0, 0), bevel=0.004)
                if self.rims != "cap":
                    for k in range(5):
                        a = math.tau * k / 5
                        box((0.012, 0.016, 0.016), (s * (self.half - 0.125 + (0.08 if self.rims == "steel" else 0.088)), r + 0.045 * math.cos(a), z + 0.045 * math.sin(a)), "bright", bevel=0.003)
                # The lip of the arch, folded in.
                reach = math.asin(max(-1.0, (self.sill + 0.02 - r - 0.015) / self.arch))
                centre = r + 0.015

                def lip(u, v):
                    a, out = u, self.arch + 0.009 * math.sin(v)
                    y, at = centre + out * math.sin(a), z + out * math.cos(a)
                    p = self.bent(self.side_x(y, at) - 0.004 + 0.009 * math.cos(v), y, at)
                    return Vector((s * p.x, p.y, p.z))
                self.facing(lip, steps(reach, math.pi - reach, 36), steps(-math.pi, math.pi / 2, 6), "paint", lambda p: Vector((-s, 0, 0)), dirt=0.6)

    # --- Trim ---

    def dressed(self):
        f, b, half = self.front, self.back, self.half
        doors = self.doors
        low, line = self.sill + 0.1, self.belt - 0.035
        # Doors: down from the belt, back along the sill, up again.
        for i, (z0, z1) in enumerate(doors):
            self.seam([(line, z0), (0.62, z0 - 0.015), (low, z0 + 0.0)])
            self.seam([(low, z0), (low, z1 - 0.06), (low + 0.06, z1), (line, z1)])
            for s in (-1, 1):
                p = self.flank(s, self.belt - 0.13, z1 - 0.14)
                box((0.034, 0.028, 0.15), (p.x + s * 0.008, p.y, p.z), self.handles, bevel=0.01, segments=2)
                box((0.006, 0.045, 0.12), (p.x + s * 0.001, p.y, p.z), "gap", bevel=0.002)
        self.seam([(self.sill + 0.085, self.axles[0] + self.arch + 0.02), (self.sill + 0.085, self.axles[1] - self.arch - 0.02)], wide=0.009)
        if self.rub:
            for a, c in ((self.axles[0] + self.arch + 0.04, doors[0][0] - 0.02), *((d0 + 0.015, d1 - 0.015) for d0, d1 in doors), (max(doors[-1][1] + 0.02, self.axles[1] + self.arch + 0.04), b - 0.24)):
                if c - a > 0.12 and c < b - 0.3 and not (a < self.axles[1] - self.arch < c):
                    self.seam([(0.53, a), (0.53, c)], wide=0.042, mat="black", out=0.013)
        # Bonnet and boot.
        wide = half * 0.8
        self.top_seam([(-wide, self.foot - 0.1), (-wide * 0.97, f + 0.1), (wide * 0.97, f + 0.1), (wide, self.foot - 0.1)])
        self.top_seam([(-wide, self.foot - 0.1), (wide, self.foot - 0.1)])
        if self.boot:
            self.top_seam([(-wide, self.tail + 0.1), (-wide * 0.98, b - 0.1), (wide * 0.98, b - 0.1), (wide, self.tail + 0.1), (-wide, self.tail + 0.1)])
        # Wipers, mirrors, filler.
        for x0, x1 in ((-0.58, -0.02), (0.08, 0.6)):
            a, c = Vector((x0, self.belt + 0.012, self.foot - 0.1)), Vector((x1, self.belt + 0.05, self.foot - 0.055))
            bar(a, c, 0.012, 0.014, "black")
        for s in (-1, 1):
            z = self.foot + 0.33
            x = self.pane_x(self.belt + 0.07, z)
            bar((s * x, self.belt + 0.045, z), (s * (x + 0.08), self.belt + 0.07, z - 0.01), 0.05, 0.035, "black", bevel=0.01)
            box((0.17, 0.115, 0.08), (s * (x + 0.145), self.belt + 0.09, z - 0.015), self.mirrors, turn=(0, s * 8, 0), bevel=0.028, segments=3)
            box((0.14, 0.085, 0.006), (s * (x + 0.147), self.belt + 0.09, z + 0.028), "bright", turn=(0, s * 8, 0), bevel=0.0)
        # Bumpers with the plate's plinth.
        chrome = self.bumpers == "bright"
        for way in (-1, 1):
            self.bumper(way, self.bumpers, self.bump_at, self.bump_high, 0.075, "black" if chrome else None)
        z = self.end_at(-1, 0, 0.3).z
        bar((half * 0.5, self.sill + 0.0, b - 0.35), (half * 0.5, self.sill - 0.01, b + 0.02), 0.045, 0.045, "alloy", bevel=0.015, dirt=0.9)
        self.face()
        self.rump()
        # A plate that says nothing anybody could read.
        y, out = self.plate
        self.on_end(1, 0, y, 0.33, 0.165, out, "black", bevel=0.004)
        self.on_end(1, 0, y, 0.305, 0.15, out + 0.004, "plate", bevel=0.002)
        for k, (w, h) in enumerate(((0.02, 0.062), (0.028, 0.062), (0.022, 0.062), (0.028, 0.062), (0.024, 0.062), (0.018, 0.062))):
            self.on_end(1, -0.105 + k * 0.041 + (0.012 if k > 2 else 0), y - 0.008, w, h, out + 0.0052, "gap", bevel=0.0, sink=0.004)

    def face(self):
        y, high = self.lamps_at, self.lamp[1]
        w = self.lamp[0]
        x = self.half * (1 - self.taper) - 0.1 - w / 2
        inner = x - w / 2 - 0.015
        self.on_end(-1, 0, y, inner * 2 + w * 2 + 0.05, high + 0.03, 0.002, "black", bevel=0.004)
        for s in (-1, 1):
            self.on_end(-1, s * x, y, w, high, 0.012, "bright", bevel=0.008)
            count = 2 if self.lamp[2] == "pair" else 1
            for k in range(count):
                cx = s * (x + (k - (count - 1) / 2) * w / count)
                if self.lamp[2] == "round":
                    p = self.end_at(-1, cx, y)
                    for r, out, mat in ((w * 0.47, 0.02, "bright"), (w * 0.4, 0.03, "lamp")):
                        tube((p.x, p.y, p.z + 0.03), (p.x, p.y, p.z - out), r, mat, radius2=r * 0.94, sides=24)
                    continue
                self.on_end(-1, cx, y, w / count - 0.022, high - 0.022, 0.02, "lamp", bevel=0.014)
            self.on_end(-1, s * (x + w / 2 + 0.035), y, 0.06, high, 0.012, "amber", bevel=0.01)
        if self.grille == "bars":
            self.on_end(-1, 0, y, inner * 2, high, 0.012, "bright", bevel=0.005)
            self.on_end(-1, 0, y, inner * 2 - 0.03, high - 0.03, 0.0135, "gap", bevel=0.0)
            for k in range(6):
                self.on_end(-1, 0, y + (k / 5 - 0.5) * (high - 0.04), inner * 2 - 0.03, 0.007, 0.022, "bright", bevel=0.0)
        elif self.grille == "eggs":
            self.on_end(-1, 0, y, inner * 2, high, 0.014, "black", bevel=0.005)
            for k in range(3):
                self.on_end(-1, 0, y + (k - 1) * high * 0.3, inner * 2 - 0.03, 0.012, 0.028, "alloy", bevel=0.002)
            for k in range(9):
                self.on_end(-1, (k - 4) * inner * 0.22, y, 0.01, high - 0.02, 0.024, "alloy", bevel=0.0)
        else:  # a slot under a painted panel
            self.on_end(-1, 0, y + 0.015, inner * 2, high * 0.72, 0.012, "paint", bevel=0.01)
            self.on_end(-1, 0, y - high * 0.4, inner * 1.7, 0.045, 0.016, "gap", bevel=0.004)

    def rump(self):
        s_x = self.half * (1 - self.taper) - 0.07
        w, h, y = self.tails
        for s in (-1, 1):
            x = s * (s_x - w / 2)
            self.on_end(1, x, y, w, h, 0.006, "black", bevel=0.004)
            if h > w:
                for k, (mat, share) in enumerate((("red", 0.42), ("amber", 0.26), ("white", 0.2))):
                    at = y + h / 2 - 0.012 - h * (sum((0.42, 0.26, 0.2)[:k]) + share / 2) - k * 0.012
                    self.on_end(1, x, at, w - 0.024, h * share, 0.018, mat, bevel=0.008)
            else:
                for k, (mat, share) in enumerate((("red", 0.5), ("white", 0.17), ("red", 0.22))):
                    at = x + s * (w / 2 - 0.012 - w * (sum((0.5, 0.17, 0.22)[:k]) + share / 2) - k * 0.012)
                    self.on_end(1, at, y, w * share, h - 0.024, 0.018, mat, bevel=0.008)
        if self.hatch:
            # The door in the back: down either side and along the bumper.
            y0, y1 = self.bump_at + self.bump_high / 2 + 0.03, self.belt - 0.05
            side = s_x - w - 0.03
            for s in (-1, 1):
                self.on_end(1, s * side, (y0 + y1) / 2, 0.007, y1 - y0, 0.0012, "gap", bevel=0.0, sink=0.004)
            self.on_end(1, 0, y0, side * 2, 0.007, 0.0012, "gap", bevel=0.0, sink=0.004)
            self.on_end(1, 0, y + 0.1, 0.18, 0.025, 0.02, "black", bevel=0.006)
        elif self.bed:
            for s in (-1, 1):
                self.on_end(1, s * (s_x - w - 0.02), 0.74, 0.008, 0.42, 0.0012, "gap", bevel=0.0, sink=0.004)
            self.on_end(1, 0, 0.8, 0.2, 0.05, 0.008, "black", bevel=0.006)
        else:
            self.on_end(1, 0, y - h / 2 - 0.02, s_x * 1.7, 0.007, 0.0012, "gap", bevel=0.0, sink=0.004)

    def extras(self):
        if self.rack:
            for s in (-1, 1):
                x = self.wide_roof - 0.09
                a, b = Vector((s * x, self.roof + 0.075, self.roof0 + 0.35)), Vector((s * x, self.roof + 0.075, self.roof1 - 0.2))
                bar(a, b, 0.03, 0.022, "black", bevel=0.008)
                for k in range(4):
                    p = a.lerp(b, k / 3)
                    box((0.03, 0.06, 0.06), (p.x, p.y - 0.03, p.z), "black", bevel=0.008)
            for k in range(2):
                z = self.roof0 + 0.6 + k * 0.9
                bar((-self.wide_roof + 0.09, self.roof + 0.085, z), (self.wide_roof - 0.09, self.roof + 0.085, z), 0.05, 0.014, "alloy")
        if self.bed:
            z0, z1, floor = self.bed
            x = self.half - 0.13
            for k in range(9):
                box((0.05, 0.014, z1 - z0 - 0.02), (-0.6 + k * 0.15, floor + 0.006, (z0 + z1) / 2), "bed", bevel=0.004, dirt=0.8)
            for s in (-1, 1):
                for z in self.axles[1:]:
                    box((0.2, 0.3, 0.86), (s * (x - 0.09), floor + 0.14, z), "bed", bevel=0.05, segments=3, dirt=0.7)

    def build(self, out):
        self.body(True)
        self.cabin(True)
        self.inside()
        self.wheels(True)
        self.dressed()
        self.extras()
        if self.fitted:
            self.fitted(self, True)
            self.knock_about()
        finish(out / ("parked_%s.glb" % self.name), ao=0.5, stuff=STUFF, least={"paint": 0.5, "glass": 1.0, "bright": 0.6, "lamp": 0.7, "seat": 0.35, "lining": 0.3})

    def knock_about(self):
        """Dents in the flanks, the corners and the tail, in whatever's there:
        trim goes in with the sheet metal it's on."""
        rng = random.Random(self.name)
        dents = []
        for k in range(11):
            s, way = rng.choice((-1, 1)), rng.choice((-1, 1))
            if k < 8:
                at, push = (s * self.half, rng.uniform(0.5, 1.25), rng.uniform(self.front + 0.2, self.back - 0.1)), (-s, rng.uniform(-0.3, 0.1), 0)
            else:
                at, push = (s * rng.uniform(0.3, self.half), rng.uniform(0.5, 0.85), self.front if way < 0 else self.back), (0, -0.2, -way)
            dents.append((TURN.to_3x3() @ Vector(at), (TURN.to_3x3() @ Vector(push)).normalized() * rng.uniform(0.018, 0.05), rng.uniform(0.16, 0.4)))
        for thing in fairkit.parts:
            mesh = thing.data
            if mesh.materials[0].name in ("glass", "tyre", "seat", "lining"):
                continue
            normals = [Vector(n.vector) for n in mesh.corner_normals] if mesh.has_custom_normals else None
            turns = [Matrix.Identity(3) for _ in mesh.vertices] if normals else None
            for i, v in enumerate(mesh.vertices):
                start = v.co.copy()
                for at, push, radius in dents:
                    off = start - at
                    near = off.length / radius
                    if near >= 1.0:
                        continue
                    v.co += push * (1 - near * near) ** 2
                    if turns:
                        slope = off * (-4 * (1 - near * near) / radius ** 2)
                        turns[i] += Matrix([[push[a] * slope[b] for b in range(3)] for a in range(3)])
            if normals:
                # Light has to run into the dent as well.
                mesh.normals_split_custom_set([(turns[loop.vertex_index].inverted_safe().transposed() @ n).normalized() for loop, n in zip(mesh.loops, normals)])

    def build_far(self, out):
        """Across the lot: the same outline in a tenth of the triangles."""
        self.body(False)
        self.cabin(False)
        self.wheels(False)
        for way in (-1, 1):
            z = self.end_at(way, 0, 0.5).z
            box((self.half * 1.86, self.bump_high, 0.1), (0, self.bump_at, z + way * 0.02), self.bumpers, bevel=0.0)
        y, w = self.lamps_at, self.lamp[0]
        x = self.half * (1 - self.taper) - 0.08 - w / 2
        self.on_end(-1, 0, y, x * 2 - w, self.lamp[1], 0.012, "paint" if self.grille == "slot" else "black", bevel=0.0)
        for s in (-1, 1):
            self.on_end(-1, s * x, y, w + 0.04, self.lamp[1], 0.014, "lamp", bevel=0.0)
            self.on_end(1, s * (self.half * (1 - self.taper) - 0.07 - self.tails[0] / 2), self.tails[2], self.tails[0], self.tails[1], 0.012, "red", bevel=0.0)
        self.on_end(1, 0, self.plate[0], 0.3, 0.15, self.plate[1], "plate", bevel=0.0)
        if self.fitted:
            self.fitted(self, False)
        finish(out / ("parked_%s_far.glb" % self.name), ao=0.5, stuff=STUFF, least={"paint": 0.5, "pane": 1.0, "bright": 0.6, "lamp": 0.7})


# --- What stands by on the infield --------------------------------------------

def beacons(y, z, half, lens, rich):
    """A bar of lights across the roof."""
    box((half * 2, 0.035, 0.2), (0, y + 0.02, z), "alloy", bevel=0.008 if rich else 0.0)
    for s in (-1, 1):
        box((half * 0.62, 0.12, 0.18), (s * half * 0.66, y + 0.095, z), lens, bevel=0.03 if rich else 0.0, segments=2)
    box((half * 0.6, 0.1, 0.15), (0, y + 0.085, z), "alloy", bevel=0.01 if rich else 0.0)


def wrecker(car, rich):
    """Lockers either side of a deck, and an A-shaped boom with its winch."""
    z0, z1, half = car.tail + 0.46, car.back + 0.02, car.half + 0.07
    fine = 0.012 if rich else 0.0
    box((2 * half - 0.1, 0.1, z1 - z0), (0, 1.0, (z0 + z1) / 2), "bed", bevel=fine, cut=0.4 if rich else 0.0, dirt=0.8)
    axle, arch = car.axles[1], car.arch + 0.05
    for s in (-1, 1):
        # Lockers before and behind the wheel, and along over it.
        for a, b, low in ((z0, axle - arch, 0.52), (axle + arch, z1, 0.55), (axle - arch, axle + arch, 1.0)):
            box((0.34, 1.32 - low, b - a), (s * (half - 0.17), (1.32 + low) / 2, (a + b) / 2), "paint", bevel=fine, segments=2, cut=0.16 if rich else 0.0, dirt=car.mud)
            if rich and low < 0.9:
                box((0.008, 1.22 - low, b - a - 0.1), (s * (half + 0.001), (1.3 + low) / 2, (a + b) / 2), "paint", bevel=0.004, dirt=car.mud)
                box((0.014, 0.05, 0.1), (s * (half + 0.007), 1.1, (a + b) / 2), "bright", bevel=0.004)
        if rich:
            box((0.3, 0.012, z1 - z0 - 0.06), (s * (half - 0.17), 1.326, (z0 + z1) / 2), "bright", bevel=0.003, dirt=0.5)
            for z in (z0 + 0.12, z1 - 0.1):
                box((0.012, 0.035, 0.09), (s * (half + 0.008), 0.66, z), "amber" if z < 1 else "red", bevel=0.004)
            # Rims and chains thrown up there, and a fire extinguisher.
            ring((s * (half - 0.17), 1.37, axle + 0.1), 0.13, 0.022, "gap", axis="Y", around=18, sides=6)
            tube((s * (half - 0.2), 1.34, z0 + 0.3), (s * (half - 0.2), 1.74, z0 + 0.3), 0.07, "red", sides=12)
        # The boom: two legs from behind the cab to a head past the tail.
        bar((s * 0.5, 1.05, z0 + 0.35), (s * 0.07, 2.25, z1 - 0.35), 0.1, 0.13, "stripe", bevel=fine)
        bar((s * 0.5, 1.05, z1 - 0.5), (s * 0.28, 1.68, z0 + 1.08), 0.08, 0.08, "stripe", bevel=fine)
        bar((s * 0.46, 1.0, z1 - 0.1), (s * 0.46, 0.5, z1 + 0.08), 0.09, 0.09, "black", bevel=fine)
    tube((-0.14, 2.27, z1 - 0.33), (0.14, 2.27, z1 - 0.33), 0.09, "black", sides=14 if rich else 6)
    tube((0, 2.2, z1 - 0.25), (0, 1.15, z1 - 0.2), 0.009, "alloy", sides=5 if rich else 3)
    if rich:
        box((0.07, 0.12, 0.05), (0, 1.12, z1 - 0.2), "stripe", bevel=0.01)
        ring((0, 1.0, z1 - 0.2), 0.05, 0.014, "gap", axis="Z", around=12, sides=6, arc=0.78)
        tube((-0.24, 1.2, z0 + 0.6), (0.24, 1.2, z0 + 0.6), 0.11, "gap", sides=16)
        for x in (-0.25, 0.25):
            tube((x - 0.012, 1.2, z0 + 0.6), (x + 0.012, 1.2, z0 + 0.6), 0.19, "black", sides=18)
        tube((0, 1.28, z0 + 0.62), (0, 2.34, z1 - 0.4), 0.009, "alloy", sides=5)
    # What it's towed with: a bar across under the tail, and a bumper to push.
    box((1.3, 0.12, 0.14), (0, 0.5, z1 + 0.12), "black", bevel=fine, dirt=0.9)
    nose = car.front
    for s in (-1, 1):
        box((0.09, 0.62, 0.05), (s * 0.34, 0.66, nose - 0.13), "black", bevel=fine, dirt=0.7)
    for y in (0.46, 0.86):
        box((1.15, 0.1, 0.05), (0, y, nose - 0.14), "black", bevel=fine, dirt=0.7)
    beacons(car.roof + 0.05, (car.roof0 + car.roof1) / 2, 0.58, "amber", rich)
    # Headboard, so what it carries stays out of the cab.
    for s in (-1, 1):
        bar((s * 0.72, 1.3, z0 + 0.05), (s * 0.66, 1.84, z0 + 0.05), 0.05, 0.05, "black")
    for y in ((1.5, 1.66, 1.82) if rich else (1.82,)):
        bar((-0.69, y, z0 + 0.05), (0.69, y, z0 + 0.05), 0.035, 0.035, "black")


def ambulance(car, rich):
    """A box body behind the cab, a stripe round it and lights on its corners."""
    z0, z1, half, low, high = car.tail + 0.35, car.back + 0.14, 1.04, 0.62, 2.55
    fine = 0.035 if rich else 0.0
    middle, long = (z0 + z1) / 2, z1 - z0
    axle, arch = car.axles[1], car.arch + 0.06
    box((2 * half, high - 1.02, long), (0, (high + 1.02) / 2, middle), "paint", bevel=fine, segments=3, cut=0.15 if rich else 0.0, dirt=car.mud)
    for a, b in ((z0, axle - arch), (axle + arch, z1)):
        box((2 * half, 1.06 - low, b - a), (0, (1.06 + low) / 2, (a + b) / 2), "paint", bevel=0.01 if rich else 0.0, dirt=car.mud)
    for s in (-1, 1):
        x = s * (half + 0.003)
        box((0.006, 0.24, long - 0.08), (x, 1.34, middle), "stripe", bevel=0.0, cut=0.15 if rich else 0.0, dirt=car.mud)
        box((0.006, 0.05, long - 0.08), (x, 1.55, middle), "stripe", bevel=0.0, cut=0.15 if rich else 0.0)
        # Slanted bars. Not a cross: that emblem is protected by law.
        for k in range(3):
            box((0.007, 0.4, 0.09), (x, 2.02, z0 + 0.32 + k * 0.18), "stripe", turn=(28, 0, 0), bevel=0.0)
        box((0.012, 0.44, 0.7), (x, 1.98, z1 - 0.72), "black", bevel=0.004)
        box((0.016, 0.38, 0.64), (x, 1.98, z1 - 0.72), "pane", bevel=0.004)
        for z in (z0 + 0.14, z1 - 0.14):
            box((0.03, 0.1, 0.17), (x, high - 0.13, z), "red", bevel=0.01 if rich else 0.0)
        if rich:
            for z, mat in ((z0 + 0.02 + 0.85, "gap"), (z1 - 1.18, "gap"), (z1 - 0.28, "gap")):
                box((0.004, high - low - 0.35, 0.008), (x, (high + low) / 2 - 0.05, z), mat, bevel=0.0)
            box((0.03, 0.03, 0.14), (s * (half + 0.015), 1.2, z1 - 0.36), "bright", bevel=0.008)
            box((0.05, 0.03, long - 0.3), (s * (half + 0.02), 1.085, middle), "alloy", bevel=0.006, dirt=0.5)
            for z in (axle - arch, axle + arch):
                box((0.03, 0.44, 0.03), (s * (half + 0.006), 0.84, z), "black", bevel=0.006)
        # Back doors.
        box((half * 0.82, high - low - 0.34, 0.01), (s * half * 0.45, (high + low) / 2 - 0.03, z1 + 0.005), "paint", bevel=0.004 if rich else 0.0, dirt=car.mud)
        box((half * 0.5, 0.46, 0.014), (s * half * 0.45, 1.98, z1 + 0.008), "pane", bevel=0.004 if rich else 0.0)
        box((half * 0.82, 0.24, 0.004), (s * half * 0.45, 1.34, z1 + 0.012), "stripe", bevel=0.0)
        box((0.13, 0.13, 0.03), (s * (half - 0.1), high - 0.14, z1 + 0.01), "red", bevel=0.01 if rich else 0.0)
        box((0.1, 0.26, 0.03), (s * (half - 0.07), 0.86, z1 + 0.01), "red", bevel=0.01 if rich else 0.0)
        if rich:
            tube((s * 0.07, 1.1, z1 + 0.05), (s * 0.07, 1.55, z1 + 0.05), 0.012, "bright", sides=8)
    box((1.9, 0.07, 0.3), (0, 0.53, z1 + 0.14), "alloy", bevel=0.01 if rich else 0.0, dirt=0.9)
    box((half * 1.5, 0.3, 0.02), (0, high - 0.2, z0 - 0.005), "stripe", bevel=0.0)
    if rich:
        box((0.5, 0.16, 0.6), (0.3, high + 0.07, middle + 0.3), "alloy", bevel=0.03, segments=2)
        tube((-0.6, high - 0.02, z0 + 0.3), (-0.6, high + 0.8, z0 + 0.42), 0.006, "black", sides=5)
    beacons(car.roof + 0.05, (car.roof0 + car.roof1) / 2, 0.6, "red", rich)


def fire_pickup(car, rich):
    """A tank, a pump and a reel of hose in the bed of a pickup."""
    z0, z1, floor = car.bed
    half = car.half - 0.15
    fine = 0.03 if rich else 0.0
    box((2 * half - 0.06, 0.78, 1.0), (0, floor + 0.41, z0 + 0.55), "white", bevel=fine, segments=3, dirt=0.3)
    if rich:
        for z in (z0 + 0.3, z0 + 0.8):
            bar((-half + 0.02, floor + 0.82, z), (half - 0.02, floor + 0.82, z), 0.05, 0.012, "gap")
        tube((0.3, floor + 0.78, z0 + 0.55), (0.3, floor + 0.88, z0 + 0.55), 0.13, "black", sides=18)
    # The reel stands across the back with its frame.
    at = (0, floor + 0.55, z1 - 0.42)
    tube((-0.34, at[1], at[2]), (0.34, at[1], at[2]), 0.27, "stripe", sides=24 if rich else 8)
    for s in (-1, 1):
        tube((s * 0.35 - 0.012, at[1], at[2]), (s * 0.35 + 0.012, at[1], at[2]), 0.36, "bright", sides=28 if rich else 8)
        bar((s * 0.41, floor, at[2] - 0.22), (s * 0.41, at[1], at[2]), 0.045, 0.045, "black")
        bar((s * 0.41, floor, at[2] + 0.22), (s * 0.41, at[1], at[2]), 0.045, 0.045, "black")
        if rich:
            for k in range(3):
                tube((s * 0.62, floor + 0.02, z1 - 0.2 - k * 0.2), (s * 0.62, floor + 0.55, z1 - 0.2 - k * 0.2), 0.075, "red", sides=12)
                tube((s * 0.62, floor + 0.55, z1 - 0.2 - k * 0.2), (s * 0.62, floor + 0.64, z1 - 0.2 - k * 0.2), 0.025, "black", sides=8)
        # A rack over it all, with the ladder on one side.
        for z in (z0 + 0.06, z1 - 0.06):
            bar((s * half, 1.05, z), (s * half, 1.86, z), 0.05, 0.05, "black")
        bar((s * half, 1.86, z0 - 0.5), (s * half, 1.86, z1), 0.05, 0.05, "black")
    if rich:
        for k in range(6):
            ring((-0.28 + k * 0.11, at[1], at[2]), 0.285, 0.028, "stripe", axis="X", around=24, sides=6)
        box((0.5, 0.4, 0.34), (-0.3, floor + 0.2, z0 + 1.26), "gap", bevel=0.03)
        for x in (0.35, 0.68):
            bar((x, 1.92, z0 - 0.6), (x, 1.92, z1 + 0.25), 0.03, 0.07, "alloy")
        for k in range(9):
            bar((0.35, 1.92, z0 - 0.45 + k * 0.29), (0.68, 1.92, z0 - 0.45 + k * 0.29), 0.028, 0.028, "alloy")
    else:
        box((0.36, 0.06, z1 - z0 + 0.8), (0.52, 1.92, (z0 + z1) / 2 - 0.15), "alloy", bevel=0.0)
    beacons(car.roof + 0.05, (car.roof0 + car.roof1) / 2, 0.58, "red", rich)


COMMON = dict(sill=0.21, crown=0.03, shoulder=0.04, round_end=0.045, bow=0.09, rake=(0.12, 0.1), taper=0.06, wheel=0.315, arch=0.37, bed=None, fitted=None, hatch=False, boot=False, rack=False, rub=True,
              frame="black", handles="black", mirrors="paint", back_bow=0.1, sill_back=0.1, roof_up=0.05, plate=(0.62, 0.004))

CARS = {
    "saloon": dict(long=4.78, half=0.885, overhang=(0.9, 1.12), top=[(-2.39, 0.74), (-2.2, 0.8), (-1.6, 0.865), (-0.95, 0.92), (0.2, 0.935), (1.45, 0.95), (2.1, 0.93), (2.39, 0.885)], belt=0.945, foot=-0.98, tail=1.5,
                   roof=1.355, roof0=-0.28, roof1=0.98, wide_roof=0.6, windows=[(None, 0.12), (0.2, None)], c_post=(0.42, 0.3), doors=[(-0.72, 0.16), (0.18, 0.98)], rims="cap", boot=True, bumpers="bright", bump_at=0.45, bump_high=0.13,
                   lamps_at=0.655, lamp=(0.36, 0.14, "pair"), grille="bars", tails=(0.42, 0.16, 0.74), frame="bright", handles="bright", plate=(0.72, 0.004)),
    "estate": dict(long=4.72, half=0.87, overhang=(0.88, 1.04), top=[(-2.36, 0.76), (-2.15, 0.83), (-1.55, 0.89), (-0.95, 0.94), (0.2, 0.955), (1.6, 0.965), (2.2, 0.965), (2.36, 0.95)], belt=0.96, foot=-1.02, tail=2.2,
                   roof=1.4, roof0=-0.3, roof1=1.93, wide_roof=0.61, windows=[(None, 0.1), (0.18, 0.98), (1.08, None)], c_post=(0.17, 0.16), doors=[(-0.74, 0.14), (0.16, 1.0)], rims="alloy", hatch=True, rack=True, bumpers="black",
                   bump_at=0.46, bump_high=0.2, lamps_at=0.69, lamp=(0.3, 0.15, "one"), grille="eggs", tails=(0.13, 0.34, 0.77), back_bow=0.05, rake=(0.1, 0.16)),
    "hatch": dict(long=3.96, half=0.84, overhang=(0.78, 0.66), top=[(-1.98, 0.68), (-1.82, 0.76), (-1.4, 0.86), (-0.86, 0.94), (0.2, 0.965), (1.3, 0.975), (1.8, 0.965), (1.98, 0.93)], belt=0.965, foot=-0.95, tail=1.72,
                  roof=1.385, roof0=-0.16, roof1=1.22, wide_roof=0.58, windows=[(None, 0.42), (0.52, None)], c_post=(0.4, 0.2), doors=[(-0.66, 0.47)], rims="steel", hatch=True, bumpers="paint", bump_at=0.45, bump_high=0.23,
                  lamps_at=0.67, lamp=(0.3, 0.135, "one"), grille="slot", tails=(0.17, 0.28, 0.76), shoulder=0.065, round_end=0.075, bow=0.17, taper=0.1, rake=(0.3, 0.14), wheel=0.295, arch=0.345, crown=0.045, roof_up=0.06),
    "pickup": dict(long=5.15, half=0.92, overhang=(0.92, 1.16), top=[(-2.575, 0.92), (-2.45, 0.955), (-1.8, 1.0), (-1.1, 1.04), (0.0, 1.05), (1.0, 1.05), (2.2, 1.05), (2.575, 1.045)], belt=1.055, foot=-1.0, tail=0.52, sill=0.3,
                   roof=1.6, roof0=-0.42, roof1=0.4, wide_roof=0.66, windows=[(None, None)], c_post=(0.13, 0.12), doors=[(-0.76, 0.32)], rims="steel", bed=(0.66, 2.42, 0.62), bumpers="bright", bump_at=0.53, bump_high=0.17,
                   lamps_at=0.8, lamp=(0.25, 0.17, "one"), grille="eggs", tails=(0.12, 0.36, 0.84), wheel=0.36, arch=0.425, back_bow=0.03, plate=(0.56, 0.085), handles="black", mirrors="black", crown=0.035, shoulder=0.05),
}


# What works for the fair, on longer frames.
_LONG = dict(CARS["pickup"], long=5.9, overhang=(0.92, 1.3), bed=None, tails=(0.12, 0.2, 0.72),
             top=[(-2.95, 0.92), (-2.8, 0.955), (-2.15, 1.0), (-1.45, 1.04), (-0.2, 1.05), (0.5, 1.05), (0.62, 0.9), (2.95, 0.88)], foot=-1.36, tail=0.2, roof0=-0.78, roof1=0.08, doors=[(-1.12, 0.0)])
# An older, heavier truck with a tall square cab and round lamps.
CARS["wrecker"] = dict(CARS["pickup"], long=6.0, half=0.99, overhang=(0.98, 1.3), bed=None, tails=(0.12, 0.2, 0.74), fitted=wrecker, rub=False,
                       top=[(-3.0, 1.1), (-2.88, 1.15), (-2.1, 1.19), (-1.3, 1.215), (-0.2, 1.215), (0.5, 1.215), (0.62, 0.95), (3.0, 0.93)], belt=1.22, foot=-1.22, tail=0.35, sill=0.37,
                       roof=1.87, roof0=-0.86, roof1=0.24, wide_roof=0.77, doors=[(-1.02, 0.16)], c_post=(0.12, 0.11), bump_at=0.6, bump_high=0.2, lamps_at=0.92, lamp=(0.25, 0.25, "round"), grille="bars",
                       wheel=0.4, arch=0.47, crown=0.05, shoulder=0.07, round_end=0.07, bow=0.04, rake=(0.03, 0.1), taper=0.02, roof_up=0.08, handles="bright", mirrors="bright", plate=(0.6, 0.085))
# A van's front: hardly any bonnet, and the driver over the wheels.
CARS["ambulance"] = dict(_LONG, long=6.1, half=0.99, overhang=(0.84, 1.35), fitted=ambulance, rub=False,
                         top=[(-3.05, 0.94), (-2.93, 1.03), (-2.5, 1.12), (-2.05, 1.175), (-0.3, 1.195), (0.3, 1.195), (0.42, 0.9), (3.05, 0.88)], belt=1.2, foot=-2.08, tail=0.1, sill=0.33,
                         roof=2.02, roof0=-1.36, roof1=0.0, wide_roof=0.8, doors=[(-1.5, -0.2)], c_post=(0.16, 0.14), bumpers="black", bump_at=0.52, bump_high=0.2, lamps_at=0.8, lamp=(0.25, 0.16, "one"), grille="eggs",
                         round_end=0.09, bow=0.12, rake=(0.16, 0.1), taper=0.05, shoulder=0.08, roof_up=0.1)
CARS["fire"] = dict(CARS["pickup"], fitted=fire_pickup, rub=False)


def builders(out):
    """{model's name: what makes it} for build-fair-models.py."""
    made = {}
    for name, measures in CARS.items():
        car = lambda name=name, measures=measures: Car(name, **{**COMMON, **measures})
        made["parked_" + name] = lambda car=car: car().build(out())
        made["parked_%s_far" % name] = lambda car=car: car().build_far(out())
    return made
