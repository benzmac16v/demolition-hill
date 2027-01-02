# SPDX-License-Identifier: GPL-3.0-or-later
"""What a derby driver has on besides clothes, for build-drivers.py: an open or
a full helmet with its lining and trim, goggles or a dark visor, and the
harness. No maker's shapes, only the ones they all have in common.

Points are in the game's axes, the body standing as it was modelled, but for
the harness, which is laid on somebody already in the seat. Every part is
{"points", "triangles": [(corners, their places in the part's picture)]}.
"""
import math

import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def part_of(rows, uvs, closed=True, flip=False):
    """Rings of points, joined up. `uvs`: a place for each point."""
    count = len(rows[0])
    faces = []
    for i in range(len(rows) - 1):
        for k in range(count if closed else count - 1):
            a, b = i * count + k, i * count + (k + 1) % count
            quad = [(a, b, b + count), (a, b + count, a + count)]
            faces += [q[::-1] for q in quad] if flip else quad
    uv = np.concatenate(uvs)
    return {"points": np.concatenate(rows), "triangles": [(f, [tuple(uv[c]) for c in f]) for f in faces]}


class Shell:
    """A helmet round a head. `low`, `high`: the corners of the skull's box,
    ears and all; `eyes`: the middle of them; `chin`: how low and how far
    forward it is."""

    LINING = 0.017  # how thick it is

    def __init__(self, low, high, eyes, chin, full):
        self.middle = np.array([0.0, high[1] - 0.105, (low[2] + high[2]) / 2 + 0.004])
        self.half = np.array([(high[0] - low[0]) / 2 + 0.027, 0.105 + 0.03, (high[2] - low[2]) / 2 + 0.031])
        self.eyes, self.chin, self.full = eyes, chin, full
        self.rim = max(chin[0], eyes[1] - 0.132) + (0.0 if full else 0.045)

    def surface(self, ways, out=0.0):
        """Where the shell is, that way from the middle of it."""
        ways = ways / np.linalg.norm(ways, axis=-1, keepdims=True)
        below = np.clip(-ways[..., 1], 0, 1)
        half = np.broadcast_to(self.half, ways.shape).copy()
        half[..., 1] *= 1.0 + 0.62 * np.clip(below * 2.5, 0, 1)  # the sides run straight down
        half[..., 0] *= 1.0 - 0.10 * below ** 2
        half[..., 2] *= 1.0 - 0.14 * below ** 2 * (ways[..., 2] > 0)
        if self.full:
            # The bar before the chin.
            front = np.clip(-ways[..., 2], 0, 1)
            half[..., 2] += front * np.clip(below * 3.0, 0, 1) * max(0.0, self.middle[2] - self.half[2] - self.chin[1] + 0.045)
        power = 2.25
        reach = (np.abs(ways / half) ** power).sum(axis=-1) ** (-1 / power)
        return self.middle + ways * (reach + out)[..., None]

    def opening(self, p):
        """Over 0 where there's shell, in metres from the edge."""
        x, y, z = np.abs(p[..., 0]), p[..., 1], p[..., 2]
        brow = self.eyes[1] + 0.045 - 0.35 * np.clip(x - 0.045, 0, 1)
        if self.full:
            sill = self.eyes[1] - 0.05 + 0.25 * np.clip(x - 0.04, 0, 1)
            back = self.middle[2] - self.half[2] * 0.42
            port = np.minimum(np.minimum(brow - y, y - sill), (back - z) * 0.8)
            return np.minimum(-port, y - self.rim - 0.03 * np.clip((z - self.middle[2]) / 0.1, -0.4, 1))
        # Open from the brow down, past the corners of the eyes and the jaw.
        back = self.middle[2] - 0.045 + 0.32 * np.clip(self.eyes[1] - 0.02 - y, 0, 0.2)
        port = np.minimum(brow - y, back - z)
        return np.minimum(-port, y - self.rim - 0.02 * np.clip((z - self.middle[2]) / 0.1, 0, 1))

    def cut(self, keep, out=0.0, around=72, down=44):
        """The shell where `keep` of a place on it is over 0, with clean edges."""
        points = [np.array([0.0, 1.0, 0.0])]
        for i in range(1, down):
            a = math.pi * 0.86 * i / (down - 1)
            points += [np.array([math.sin(a) * math.sin(math.tau * k / around), math.cos(a), -math.sin(a) * math.cos(math.tau * k / around)]) for k in range(around)]
        ways = np.array(points)
        at = list(self.surface(ways, out))
        ways = list(ways)
        value = list(keep(np.array(self.surface(np.array(ways)))))
        ring = lambda i, k: 1 + (i - 1) * around + k % around
        faces = [(0, ring(1, k + 1), ring(1, k)) for k in range(around)]
        for i in range(1, down - 1):
            for k in range(around):
                a, b, c, d = ring(i, k), ring(i, k + 1), ring(i + 1, k + 1), ring(i + 1, k)
                faces += [(a, b, c), (a, c, d)]
        made, known = [], {}

        def between(a, b):
            key = (min(a, b), max(a, b))
            if key not in known:
                lo, hi = 0.0, 1.0
                # The edge isn't straight between two corners: look for it.
                for _ in range(12):
                    mid = (lo + hi) / 2
                    here = float(keep(self.surface((ways[a] * (1 - mid) + ways[b] * mid)[None]))[0])
                    if (here > 0) == (value[a] > 0):
                        lo = mid
                    else:
                        hi = mid
                way = ways[a] * (1 - lo) + ways[b] * lo
                known[key] = len(at)
                ways.append(way / np.linalg.norm(way))
                at.append(self.surface(ways[-1][None], out)[0])
                value.append(0.0)
            return known[key]
        for f in faces:
            inside = [value[c] > 0 for c in f]
            if all(inside):
                made.append(f)
            elif any(inside):
                lone = inside.index(True) if sum(inside) == 1 else inside.index(False)
                a, b, c = f[lone], f[(lone + 1) % 3], f[(lone + 2) % 3]
                ab, ac = between(a, b), between(a, c)
                made += [(a, ab, ac)] if sum(inside) == 1 else [(ab, b, c), (ab, c, ac)]
        used = sorted({c for f in made for c in f})
        where = {c: i for i, c in enumerate(used)}
        p, w = np.array([at[c] for c in used]), np.array([ways[c] for c in used])
        # Seen from above, and opened out: the crown's in the middle, the front
        # at the top, and there's no seam.
        polar = np.arccos(np.clip(w[:, 1], -1, 1)) / (math.pi * 0.86) * 0.49
        flat = w[:, [0, 2]] / np.maximum(np.linalg.norm(w[:, [0, 2]], axis=1, keepdims=True), 1e-6)
        uv = np.stack([0.5 + flat[:, 0] * polar, 0.5 - flat[:, 1] * polar], axis=1)
        triangles = [tuple(where[c] for c in f) for f in made]
        # Slivers along the cut only confuse what makes it simpler.
        triangles = [f for f in triangles if np.linalg.norm(np.cross(p[f[1]] - p[f[0]], p[f[2]] - p[f[0]])) > 1e-8]
        return {"points": p, "triangles": [(f, [tuple(uv[c]) for c in f]) for f in triangles]}

    def parts(self):
        """{"shell", "lining", "trim"}"""
        outer = self.cut(self.opening)
        inner = self.cut(self.opening, -self.LINING, 40, 24)
        inner["triangles"] = [(f[::-1], uv[::-1]) for f, uv in inner["triangles"]]
        trims = [self.trim(ring, outer["points"]) for ring in rings(outer["triangles"]) if len(ring) > 12]
        return {"shell": outer, "lining": inner, "trim": together(trims)}

    def trim(self, ring, points, keep=None):
        """Rubber over the edge, from the shell to the lining. `keep`: what the
        ring was cut along, if not the helmet's own opening."""
        p = points[ring]
        far = np.concatenate([[0], np.cumsum(np.linalg.norm(np.roll(p, -1, axis=0) - p, axis=1))])
        count = max(24, int(far[-1] / 0.016))
        closed = np.vstack([p, p[:1]])
        p = np.stack([np.interp(np.linspace(0, far[-1], count, endpoint=False), far, closed[:, k]) for k in range(3)], axis=1)
        out = p - self.middle
        out /= np.linalg.norm(out, axis=1, keepdims=True)
        along = np.roll(p, -1, axis=0) - np.roll(p, 1, axis=0)
        away = np.cross(along, out)
        away /= np.maximum(np.linalg.norm(away, axis=1, keepdims=True), 1e-9)
        # Away from the shell, whichever way round the ring goes.
        if np.mean((keep or self.opening)(self.surface(p + away * 0.004 - self.middle))) > 0:
            away = -away
        rows = [p - away * 0.006 + out * 0.0015, p - away * 0.004 + out * 0.004, p + away * 0.002 + out * 0.003, p + away * 0.004 - out * 0.003,
                p + away * 0.003 - out * (self.LINING - 0.002), p - away * 0.004 - out * (self.LINING + 0.001)]
        flip = np.einsum("ij,ij->i", np.cross(along, rows[2] - rows[1]), out).mean() < 0
        return part_of(rows, [np.stack([np.arange(count) / count, np.full(count, i / 5)], axis=1) for i in range(6)], flip=not flip)

    def visor(self):
        """What closes the port of a full one: dark, a little proud of it, and
        its frame."""
        keep = lambda p: np.minimum(0.007 - self.opening(p), p[..., 1] - self.eyes[1] + 0.064)
        glass = self.cut(keep, 0.0058, 72, 44)
        frames = [self.trim(ring, glass["points"], keep) for ring in rings(glass["triangles"]) if len(ring) > 12]
        return glass, together(frames)

    def strap(self, height, wide=0.021, drop=0.0):
        """Elastic round the back of it, from one edge of the port to the other."""
        spots = []
        for k in range(61):
            a = math.tau * k / 60  # from the front, round by the right
            way = np.array([math.sin(a), 0.0, -math.cos(a)])
            # Level with the eyes in front, a little higher behind.
            y = height + drop * (1 - math.cos(a)) / 2 - self.middle[1]
            at = self.surface((way * 0.13 + np.array([0, y, 0]))[None])[0]
            if self.opening(at[None])[0] > -0.004:
                spots.append(at)
        p = np.array(spots)
        out = (p - self.middle) * [1, 0.3, 1]
        out /= np.linalg.norm(out, axis=1, keepdims=True)
        up = np.array([0, wide / 2, 0])
        rows = [p + up + out * 0.0005, p + up * 0.94 + out * 0.0035, p - up * 0.94 + out * 0.0035, p - up + out * 0.0005]
        u = np.linspace(0, 1, len(p))
        return part_of(rows, [np.stack([u, np.full(len(p), v)], axis=1) for v in (1.0, 0.95, 0.05, 0.0)], closed=False, flip=True)


def goggles(eyes, face, lift=0.0, shell=None):
    """{"frame", "lens"}. `eyes`: the middle of them; `face`: a BVHTree of the
    head. `lift`: pushed up on to the brow of `shell`, by so much."""
    around = 40
    angle = np.linspace(0, math.tau, around, endpoint=False)

    def ring(wide, high, reach, notch=0.014):
        x = np.sign(np.cos(angle)) * np.abs(np.cos(angle)) ** 0.62 * wide
        y = np.sign(np.sin(angle)) * np.abs(np.sin(angle)) ** 0.72 * high
        y = np.where(np.sin(angle) < 0, y + notch * np.exp(-(x / 0.017) ** 2), y)
        bend = x * x * 4.2
        return np.stack([x, y, bend - reach], axis=1)

    def put(points, seat=0.0):
        """Before the eyes, or up on the helmet."""
        if shell is None:
            return points + eyes + [0, -0.002, -0.014 - seat]
        tip = math.radians(-32)
        c, s = math.cos(tip), math.sin(tip)
        turned = points @ np.array([[1, 0, 0], [0, c, s], [0, -s, c]])
        at = shell.surface((eyes + [0, lift, -0.03] - shell.middle)[None])[0]
        return turned + at + [0, 0.004, -0.004 - seat]

    back = ring(0.079, 0.036, 0.0)
    rows = [back, ring(0.081, 0.038, 0.011), ring(0.078, 0.0355, 0.019), ring(0.0715, 0.0295, 0.0205), ring(0.069, 0.027, 0.017)]
    rows = [put(r) for r in rows]
    if shell is None:
        # Foam down to the face, wherever that is.
        for i, p in enumerate(rows[0]):
            near = face.ray_cast(Vector(p + [0, 0, -0.03]), Vector((0, 0, 1)), 0.09)[0]
            if near is not None:
                rows[0][i][2] = min(near[2] + 0.002, p[2] + 0.045)
    places = [np.stack([np.arange(around) / around, np.full(around, i / 4)], axis=1) for i in range(5)]
    frame = part_of(rows, places)
    glass = [ring(0.0700 * s, 0.028 * s, 0.0175 + 0.003 * (1 - s), 0.014 * s) for s in (1.0, 0.66, 0.33, 0.01)]
    lens = part_of([put(r) for r in glass], [0.5 + r[:, :2] / 0.16 for r in glass])
    return {"frame": outward(frame), "lens": outward(lens)}


def outward(part):
    """Turned to face forward, most of it."""
    p = part["points"]
    total = sum(np.cross(p[f[1]] - p[f[0]], p[f[2]] - p[f[0]])[2] for f, _ in part["triangles"][-40:])
    return part if total < 0 else {**part, "triangles": [(f[::-1], uv[::-1]) for f, uv in part["triangles"]]}


def rings(triangles):
    """The open edges of a mesh, as corners in order."""
    count = {}
    for f, _ in triangles:
        for a, b in ((f[0], f[1]), (f[1], f[2]), (f[2], f[0])):
            count[(a, b)] = count.get((a, b), 0) + 1
    after = {a: b for a, b in count if (b, a) not in count}
    out, left = [], set(after)
    while left:
        at = left.pop()
        ring = [at]
        while after.get(at) in left:
            at = after[at]
            left.discard(at)
            ring.append(at)
        out.append(ring)
    return out


def together(parts):
    points, triangles, first = [], [], 0
    for part in parts:
        points.append(part["points"])
        triangles += [(tuple(c + first for c in f), uv) for f, uv in part["triangles"]]
        first += len(part["points"])
    return {"points": np.concatenate(points), "triangles": triangles}


# --- The harness ----------------------------------------------------------------

# Where the straps are made fast, from the hips; the car's +x and -x alike. The
# shoulder straps end just inside the seat back, at its slots, and CabInterior
# takes them on from there to the bar (PhotorealRacer.SLOT is the same point).
# The lap belt's go into the sides of the seat.
SLOT = (0.075, 0.535, 0.25)
LAP_END = (0.225, -0.12, 0.1)
WIDE, THICK = 0.047, 0.004
# Every how many'th ring each level keeps, and how its cross-section goes:
# (so much of the half width, so much of the thickness under).
SECTIONS = [(1, [(-1, 1), (-1, 0), (0, 0), (1, 0), (1, 1), (0, 1)]), (2, [(-1, 0), (0, 0), (1, 0)]), (4, [(-1, 0), (1, 0)])]
TAIL = 4  # rings of the free run from the body to where it's fast


def band(body, outs, end):
    """A strap along `body` (places, `outs` which way is out at each), then free
    to `end`. For each level {"points", "root", "fixed", "triangles"}: "root"
    is where a point takes its weights from, "fixed" 0-1 how much of it stays
    with the car. The free run is shared between the two by how far along it a
    point is, so it pulls straight from wherever the body has got to."""
    off = body[-1]
    along = [(k + 1) / TAIL for k in range(TAIL)]
    path = np.concatenate([body, [off + (end - off) * t for t in along]])
    roots = np.concatenate([body, np.tile(off, (TAIL, 1))])
    fixed = np.concatenate([np.zeros(len(body)), along])
    ways = np.concatenate([outs, [outs[-1] * (1 - t) + np.array([0.0, 1.0, 0.0]) * t for t in along]])
    ways /= np.linalg.norm(ways, axis=1, keepdims=True)
    run = np.gradient(path, axis=0)
    across = np.cross(run, ways)
    across *= WIDE / 2 / np.linalg.norm(across, axis=1, keepdims=True)
    # Square to the car where it's made fast.
    across[-1] = [WIDE / 2 * np.sign(across[-1][0]), 0.0, 0.0]
    shift = np.where(np.arange(len(path)) < len(body), 0, np.arange(len(path)) - len(body) + 1)
    base = np.where(shift > 0, len(body) - 1, np.arange(len(path)))
    far = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    levels = []
    for step, section in SECTIONS:
        keep = sorted({*range(0, len(path), step), len(body) - 1, len(path) - 1})
        rows, root, uv = [], [], []
        around = section + section[:1] if len(section) > 3 else section
        for side, under in around:
            rows.append(path[keep] + across[keep] * side - ways[keep] * THICK * under)
            # A free point takes its weights from the same place across the
            # strap where it leaves the body.
            root.append(roots[keep] + across[base[keep]] * side - ways[base[keep]] * THICK * under)
            uv.append(np.stack([np.full(len(keep), 0.5 + 0.48 * side + 0.02 * under * (1 - abs(side))), far[keep] * 2.0], axis=1))
        made = part_of(rows, uv, closed=False, flip=True)
        made["root"], made["fixed"] = np.concatenate(root), np.tile(fixed[keep], len(around))
        # The same way out as `ways`.
        q, middle = made["points"], len(keep) // 2
        top = section.index((-1, 0)) * len(keep) + middle
        face = next(f for f, _ in made["triangles"] if min(f) == top)
        if np.cross(q[face[1]] - q[face[0]], q[face[2]] - q[face[0]]) @ ways[keep][middle] < 0:
            made["triangles"] = [(t[::-1], u[::-1]) for t, u in made["triangles"]]
        levels.append(made)
    return levels


def harness(points, triangles, shoulder, belly):
    """Straps over whoever sits there, and the buckle: {"webbing", "buckle"}.
    `shoulder`: how high theirs are, `belly`: where the lap belt goes.
    "webbing" is one part for each level of detail (see band); "buckle" has
    "fixed": 0, it goes with the body."""
    body = BVHTree.FromPolygons([Vector(p) for p in points], [tuple(int(c) for c in t) for t in triangles])

    def front(x, y, lift=0.006):
        hit, normal, _, _ = body.ray_cast(Vector((x, y, -0.6)), Vector((0, 0, 1)), 0.9)
        if hit is None:
            return None, None
        return np.array(hit) + np.array(normal) * lift, np.array(normal)

    def over(x, z, lift=0.007):
        hit, normal, _, _ = body.ray_cast(Vector((x, shoulder + 0.14, z)), Vector((0, -1, 0)), 0.4)
        if hit is None:
            return None, None
        return np.array(hit) + np.array(normal) * lift, np.array(normal)

    buckle, facing = front(0.0, belly + 0.045, 0.012)
    straps = []

    def strap(spots, end):
        p, n = np.array([s[0] for s in spots]), np.array([s[1] for s in spots])
        # Evenly, and slack enough not to follow every fold.
        for _ in range(3):
            mid = (p[:-2] + p[2:]) / 2
            away = np.einsum("ij,ij->i", mid - p[1:-1], n[1:-1])
            p[1:-1] += n[1:-1] * np.clip(away, 0, 0.02)[:, None]  # over hollows, never in
            n[1:-1] = (n[:-2] + n[1:-1] * 2 + n[2:])
            n /= np.linalg.norm(n, axis=1, keepdims=True)
        straps.append(band(p, n, end))

    for side in (-1, 1):
        spots = [(buckle + [side * 0.02, 0.012, 0], facing)]
        steps = 15
        for k in range(1, steps):
            t = k / (steps - 1)
            y = buckle[1] + 0.02 + (shoulder - 0.02 - buckle[1]) * t
            at, n = front(side * (0.026 + 0.064 * min(1.0, t * 1.5)), y)
            # The hands and the wheel are in front of some of it.
            if at is not None and at[2] > buckle[2] - 0.05:
                spots.append((at, n))
        # Back over the shoulder as far as where a straight run to the slot
        # clears everything: the one that looks most steeply down at it.
        end = np.array([side * SLOT[0], SLOT[1], SLOT[2]])
        last, crest = spots[-1][0][2], []
        for k in range(8):
            at, n = over(side * 0.09, last + 0.02 + 0.02 * k)
            if at is not None and abs(at[1] - shoulder) < 0.08 and at[2] < end[2] - 0.08:
                crest.append((at, n))
        if crest:
            steep = [(at[1] - end[1]) / (end[2] - at[2]) for at, _ in crest]
            spots += crest[: int(np.argmax(steep)) + 1]
        strap(spots, end)
        spots = [(buckle + [side * 0.02, -0.01, 0], facing)]
        for k in range(1, 9):
            # In the crease between belly and thighs, then round the hip.
            t = k / 8
            way = np.array([-side * 0.9 * t ** 3, -0.75, 0.6])
            way /= np.linalg.norm(way)
            aim = np.array([side * (0.03 + 0.14 * t), buckle[1] - 0.02 - 0.03 * t, buckle[2] + 0.02 + 0.09 * t * t])
            hit, normal, _, _ = body.ray_cast(Vector(aim - way * 0.3), Vector(way), 0.5)
            if hit is not None and np.linalg.norm(np.array(hit) - aim) < 0.12:
                spots.append((np.array(hit) + np.array(normal) * 0.008, np.array(normal)))
        strap(spots, np.array([side * LAP_END[0], LAP_END[1], LAP_END[2]]))
    webbing = []
    for level in range(len(SECTIONS)):
        mine = [s[level] for s in straps]
        webbing.append({**together(mine), "root": np.concatenate([m["root"] for m in mine]), "fixed": np.concatenate([m["fixed"] for m in mine])})
    # A round one with a lever, as racing harnesses have.
    right = np.cross(facing, [0, 1, 0])
    right /= np.linalg.norm(right)
    up = np.cross(right, facing)
    a = np.linspace(0, math.tau, 16, endpoint=False)
    disc = lambda r, out: buckle + (np.cos(a)[:, None] * right + np.sin(a)[:, None] * up) * r + facing * out
    rows = [disc(0.033, -0.006), disc(0.033, 0.005), disc(0.029, 0.009), disc(0.017, 0.009), disc(0.015, 0.006), disc(0.001, 0.006)]
    made = part_of(rows, [np.stack([0.5 + 0.5 * np.cos(a) * r, 0.5 + 0.5 * np.sin(a) * r], axis=1) for r in (1, 0.97, 0.85, 0.5, 0.45, 0.02)])
    f = made["triangles"][-3][0]
    q = made["points"]
    if np.cross(q[f[1]] - q[f[0]], q[f[2]] - q[f[0]]) @ facing < 0:
        made["triangles"] = [(t[::-1], u[::-1]) for t, u in made["triangles"]]
    made["fixed"] = np.zeros(len(q))
    return {"webbing": webbing, "buckle": made}
