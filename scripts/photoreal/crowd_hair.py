# SPDX-License-Identifier: GPL-3.0-or-later
"""Grows hair and beards on the crowd, for build-crowd.py: locks as narrow
strips that start on the scalp, are combed, fall, and lie on whatever is under
them. Points are in the game's axes, the body standing as it was modelled."""
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

COLUMNS = 8  # of locks in the picture paint-crowd.py draws

# long: metres, the front's and the back's. lift: how much it stands off.
# fall: how soon it hangs. comb: how strongly it's combed, and which way.
# hugs: how close it lies to the head. curl: metres it winds about. wide: of a lock.
STYLES = {
    "crew": {"long": (0.016, 0.013), "lift": 0.55, "fall": 0.05, "comb": (0.5, "forward"), "curl": 0.0, "wide": 0.013},
    "short": {"long": (0.045, 0.026), "lift": 0.42, "fall": 0.16, "comb": (0.9, "side"), "curl": 0.002, "wide": 0.016},
    "back": {"long": (0.07, 0.035), "lift": 0.35, "fall": 0.12, "comb": (1.0, "back"), "curl": 0.002, "wide": 0.017},
    "messy": {"long": (0.055, 0.045), "lift": 0.35, "fall": 0.35, "comb": (0.5, "side"), "curl": 0.006, "wide": 0.018},
    "mullet": {"long": (0.05, 0.13), "hugs": 0.8, "lift": 0.2, "fall": 0.8, "comb": (0.7, "back"), "curl": 0.006, "wide": 0.02},
    "fringe": {"long": (0.03, 0.028), "lift": 0.35, "fall": 0.25, "comb": (0.6, "side"), "curl": 0.002, "wide": 0.015, "bald": True},
    "bob": {"long": (0.17, 0.17), "hugs": 0.75, "lift": 0.15, "fall": 1.0, "comb": (1.0, "side"), "curl": 0.006, "wide": 0.024},
    "long": {"long": (0.33, 0.35), "hugs": 0.85, "lift": 0.1, "fall": 1.4, "comb": (1.0, "middle"), "curl": 0.009, "wide": 0.028},
    "wavy": {"long": (0.27, 0.28), "hugs": 0.8, "lift": 0.2, "fall": 1.1, "comb": (0.9, "side"), "curl": 0.016, "wide": 0.028},
    "perm": {"long": (0.1, 0.12), "hugs": 0.6, "lift": 0.28, "fall": 0.95, "comb": (0.6, "side"), "curl": 0.016, "wide": 0.024},
    "afro": {"long": (0.055, 0.05), "lift": 1.0, "fall": 0.0, "comb": (0.0, "side"), "curl": 0.008, "wide": 0.024},
    "ponytail": {"long": (0.14, 0.13), "hugs": 0.9, "lift": 0.05, "fall": 0.0, "comb": (1.0, "tied"), "curl": 0.002, "wide": 0.02, "tail": 0.26},
    "bun": {"long": (0.14, 0.13), "hugs": 0.9, "lift": 0.05, "fall": 0.0, "comb": (1.0, "tied"), "curl": 0.002, "wide": 0.02, "tail": 0.07},
    # Beards.
    "beard": {"long": (0.02, 0.028), "lift": 0.45, "fall": 0.6, "comb": (0.2, "back"), "curl": 0.003, "wide": 0.013},
    "long_beard": {"long": (0.03, 0.075), "lift": 0.35, "fall": 0.8, "comb": (0.1, "back"), "curl": 0.006, "wide": 0.016},
    "moustache": {"long": (0.013, 0.013), "lift": 0.35, "fall": 0.5, "comb": (1.0, "apart"), "curl": 0.001, "wide": 0.008},
}


class Head:
    """What hair grows on. `chance(uv)`: 0-1, whether any does there."""

    def __init__(self, points, triangles, chance, skull):
        """`triangles`: [(three corners, their places on the skin)]."""
        self.corners = np.array([points[list(t)] for t, _ in triangles])
        self.uv = np.array([uv for _, uv in triangles])
        self.skull = skull  # middle of it, and half its size
        cross = np.cross(self.corners[:, 1] - self.corners[:, 0], self.corners[:, 2] - self.corners[:, 0])
        self.area = np.linalg.norm(cross, axis=1) / 2
        self.normal = cross / np.maximum(self.area[:, None] * 2, 1e-12)
        self.chance = chance

    def roots(self, rng, count):
        share = self.area * np.array([self.chance(uv.mean(axis=0)) for uv in self.uv])
        if share.sum() <= 0:
            return []
        out = []
        # Evenly: of a few tries the one furthest from the rest.
        which = rng.choice(len(share), size=count * 5, p=share / share.sum())
        a, b = rng.random(len(which)), rng.random(len(which))
        flip = a + b > 1
        a[flip], b[flip] = 1 - a[flip], 1 - b[flip]
        c = self.corners[which]
        tries = c[:, 0] + (c[:, 1] - c[:, 0]) * a[:, None] + (c[:, 2] - c[:, 0]) * b[:, None]
        for k in range(count):
            some = range(k * 5, k * 5 + 5)
            best = max(some, key=lambda i: min((np.sum((tries[i] - o) ** 2) for o, _ in out[-160:]), default=1.0))
            out.append((tries[best], self.normal[which[best]]))
        return out


def combed(way, p, root, skull, part, tie):
    """Which way the comb went over a place on the head."""
    middle, half = skull
    at = (p - middle) / half
    if way == "back":
        return np.array([at[0] * 0.2, 0.25, 1.0]) if at[2] < 0.2 and at[1] > -0.1 else np.array([at[0] * 0.15, -1.0, 0.25])
    if way == "forward":
        return np.array([0.0, -0.3, -1.0])
    if way == "tied":
        d = tie - p
        return d / max(np.linalg.norm(d), 1e-4)
    if way == "apart":
        return np.array([1.0 if root[0] > 0 else -1.0, -0.45, 0.1])
    side = 1.0 if root[0] > part else -1.0
    top = np.clip(at[1], 0, 1)
    return np.array([side * (0.4 + 0.8 * top), -0.9 + 0.6 * top, (0.2 if way == "middle" else 0.35) * (1 if at[2] > -0.5 else -0.4)])


def grow(head, style, rng, count, segments, under, joints, brim=None):
    """Locks as a part for build-crowd.py: points, normals, weights, triangles.
    `under`: what they lie on, (points, faces). `brim`: height of a hat's."""
    spec = STYLES[style]
    tree = BVHTree.FromPolygons([Vector(p) for p in under[0]], [tuple(f) for f in under[1]])
    middle, half = head.skull
    part = {"side": rng.choice([-0.03, 0.03]), "middle": 0.0}.get(spec["comb"][1], 0.0)
    tie = middle + np.array([0.0, half[1] * (0.35 if spec.get("tail", 0) > 0.1 else 0.55), half[2] * 1.12])
    points, normals, uvs, triangles = [], [], [], []

    def lock(root, normal, long, wide, lift, steps, comb=True, gravity=spec["fall"], start=None):
        p = np.array(root) - normal * 0.002
        d = np.array(start) if start is not None else None
        wind, pace = rng.random() * 6.28, rng.uniform(1.2, 2.6)
        least = 0.002 + rng.random() * (0.006 + 0.012 * lift)
        column = rng.integers(COLUMNS)
        mirror = rng.random() < 0.5
        first = len(points)
        for s in range(steps + 1):
            t = s / steps
            out = normal
            near, n, _, _ = tree.find_nearest(Vector(p), 0.12)
            if near is not None:
                out = np.array(n)
                depth = (p - np.array(near)) @ out
                want = least * min(1.0, t * 3 + 0.2)
                if depth < want:
                    p = p + out * (want - depth)
                elif spec.get("hugs") and p[1] > middle[1] - half[1] * 0.3:
                    # Its own weight keeps long hair down on the head.
                    p = p - out * max(0.0, depth - want - 0.012 * t) * spec["hugs"]
            if brim is not None and p[1] > brim - 0.012:
                flat = (p - middle) * [1, 0, 1]
                p = middle + flat * 0.93 + np.array([0, p[1] - middle[1], 0])
            way = combed(spec["comb"][1], p, root, head.skull, part, tie) if comb else np.zeros(3)
            way = way - out * (way @ out)
            way /= max(np.linalg.norm(way), 1e-4)
            noise = rng.normal(0, 0.1, 3)
            if d is None:
                d = out * lift + way * spec["comb"][0] * (1 - lift * 0.5) + noise
            else:
                d = d * 0.55 + way * spec["comb"][0] * 0.45 * (1 - t) + np.array([0, -1, 0]) * gravity * (0.35 + t) + noise * 0.5
            d /= max(np.linalg.norm(d), 1e-4)
            across = np.cross(d, out)
            across /= max(np.linalg.norm(across), 1e-4)
            curl = spec["curl"] * min(1.0, t * 2)
            at = p + across * np.sin(wind + t * pace * 6.28) * curl + out * np.cos(wind + t * pace * 6.28) * curl * 0.6
            broad = wide * (1.0 - 0.45 * t * t)
            shade = out * 0.72 + np.cross(across, d) * 0.28 + across * rng.normal(0, 0.1)
            shade /= max(np.linalg.norm(shade), 1e-4)
            for e in (-0.5, 0.5):
                points.append(at + across * broad * e)
                normals.append(shade + across * e * 0.5)
                u = e + 0.5 if not mirror else 0.5 - e
                uvs.append(((column + 0.04 + 0.92 * u) / COLUMNS, 1.0 - t * 0.985 - 0.005))
            if s:
                a = first + s * 2
                triangles.extend([(a - 2, a - 1, a + 1), (a - 2, a + 1, a)])
            p = p + d * long / steps

    for root, normal in head.roots(rng, int(count * (0.84 if spec.get("tail") else 1.0))):
        at = (root - middle) / half
        behind = np.clip((at[2] + 0.35) / 0.9, 0, 1) * np.clip(1.0 - at[1] * 0.6, 0, 1)
        if style in ("beard", "long_beard"):
            behind = np.clip((-at[1] - 0.45) / 0.5, 0, 1)  # longest on the chin
        if spec.get("bald") and at[1] > 0.3:
            continue
        if brim is not None and root[1] > brim + 0.006:
            continue
        long = (spec["long"][0] * (1 - behind) + spec["long"][1] * behind) * rng.uniform(0.75, 1.15)
        if spec["comb"][1] == "tied":
            long = np.linalg.norm(tie - root) * 1.15
        lock(root, normal, long, spec["wide"] * rng.uniform(0.75, 1.25) * wider(count), spec["lift"] * rng.uniform(0.7, 1.2), segments)
    if spec.get("tail"):
        bun = spec["tail"] < 0.1
        for k in range(max(4, count // (9 if not bun else 7))):
            aim = np.array([rng.normal(0, 0.35), rng.normal(0.5 if not bun else 0.0, 0.3 if not bun else 1.0), rng.uniform(0.3, 1.0)])
            lock(tie + rng.normal(0, 0.008, 3), np.array([0, 0, 1.0]), spec["tail"] * rng.uniform(0.8, 1.1), 0.026 * wider(count), 0.6, max(segments, 3), comb=False, gravity=0.55 if not bun else 0.1, start=aim / np.linalg.norm(aim))
    points, normals = np.array(points), np.array(normals)
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-5)
    weights = np.zeros((len(points), len(joints)))
    names = list(joints)
    chin = joints["head"][1] - 0.03
    low = np.clip((chin - points[:, 1]) / 0.13, 0, 1) * 0.8
    if style in ("beard", "long_beard", "moustache"):
        low *= 0
    weights[:, names.index("head")] = 1.0 - low
    weights[:, names.index("spine_03")] = low
    return {"points": points, "normals": normals, "weights": weights, "triangles": [(t, [uvs[c] for c in t]) for t in triangles]}


def wider(count):
    """Fewer locks, each broader."""
    return float(np.clip((260 / max(count, 1)) ** 0.5, 0.62, 2.2))
