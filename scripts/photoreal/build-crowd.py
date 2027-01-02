# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds the photoreal look's crowd with MPFB (MakeHuman for Blender).

Usage: blender -b -P build-crowd.py -- <folder of unpacked CC0 asset packs> <work folder> [--moves] [numbers...]

With --moves only how they move is worked out again, for people built before.

Needs the MPFB extension installed. For each of CAST it makes a person, cuts
and hangs their clothes (tailor.py), grows their hair (crowd_hair.py), works
out how they move (crowd_poses.py, crowd_moves.py) and how much light reaches them in each
pose, and writes to the work folder:
  person_N.glb        near, mid and far meshes on one shared texture layout.
                      UV2 packs four bone numbers, COLOR their weights. The
                      next two sets number the corners and say how far each
                      is from there when they're on their feet.
  person_N_shade.png  that light: a block of rows a clip, a dot a corner.
  person_N.json       which pictures go where, for paint-crowd.py, and what
                      moves there are.
  person_N_moves.bin  every bone in every row of them, a quaternion and a place
                      (crowd_poses.Body.packed), half floats, for
                      pack-crowd-moves.gd.
Everything is in the game's axes: Y up, facing -Z, the seat at the origin.
"""
import json
import math
import pathlib
import random
import sys

import addon_utils
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import crowd_hair  # noqa: E402
import crowd_moves  # noqa: E402
import crowd_poses  # noqa: E402
import crowd_twist  # noqa: E402
import glb  # noqa: E402
import tailor  # noqa: E402
from crowd_poses import ALL_BONES, BONES, CLIPS, SKIN_BONES  # noqa: E402
from crowd_cast import CAST  # noqa: E402

addon_utils.enable("bl_ext.user_default.mpfb", default_set=True)
import bl_ext.user_default.mpfb as mpfb  # noqa: E402
from bl_ext.user_default.mpfb.services.humanservice import HumanService  # noqa: E402
from bl_ext.user_default.mpfb.services.targetservice import TargetService  # noqa: E402

# Rectangles in the texture, as fractions: x, y (from the top), width, height.
HEAD, BODY, CLOTHES, LOWER, SHOES, HAIR, EYES, GLASSES, HAT, PROP, HANDS = range(11)
RECTS = {
    CLOTHES: (0.0, 0.0, 0.5, 0.5), HEAD: (0.5, 0.0, 0.25, 0.5), BODY: (0.75, 0.0, 0.25, 0.25), LOWER: (0.0, 0.5, 0.25, 0.25), SHOES: (0.25, 0.5, 0.25, 0.25),
    HAIR: (0.5, 0.5, 0.5, 0.5), EYES: (0.75, 0.25, 0.125, 0.125), GLASSES: (0.875, 0.25, 0.125, 0.125), PROP: (0.75, 0.375, 0.125, 0.125),
    HAT: (0.875, 0.375, 0.125, 0.125), HANDS: (0.0, 0.75, 0.5, 0.25),
}
# Where MakeHuman's skins have the head and hands, and the insides nobody will see:
# u and v from, u and v to.
HEAD_SKIN = (0.632, 0.142, 1.0, 0.826)
HANDS_SKIN = (0.355, 0.004, 0.765, 0.205)
INSIDES = [(0.75, 0.0, 0.93, 0.142), (0.0, 0.54, 0.158, 0.64), (0.25, 0.16, 0.44, 0.365)]
# Triangles for each part near, a little way off and far away.
DETAIL = {HEAD: (1800, 480, 130), BODY: (460, 150, 50), CLOTHES: (2000, 640, 190), LOWER: (820, 260, 90), SHOES: (340, 110, 36),
          EYES: (110, 30, 0), GLASSES: (160, 50, 16), HAT: (460, 170, 60), HANDS: (800, 210, 56)}
LOOSE = ("parka", "raincoat", "hoodie")
MOST = (8900, 2900, 780)  # triangles in all
# Locks of hair, as (how many on a head, what share of that a beard has), the
# best first: whichever the body leaves room for. And their joints.
LOCKS = ((((600, 0.5), (480, 0.5), (400, 0.42), (340, 0.36), (285, 0.3)), 3), (((150, 0.45), (115, 0.3)), 2), (((42, 0.3),), 1))


def to_game(p):
    """MakeHuman faces -Y with Z up."""
    p = np.asarray(p, dtype=np.float64)
    return np.stack([-p[..., 0], p[..., 2], p[..., 1]], axis=-1)


def bone_number(name):
    if name in BONES:
        return BONES.index(name)
    if name.startswith("ball"):
        return BONES.index("foot" + name[-2:])
    if name.startswith(("thumb", "index", "middle", "ring", "pinky")):
        return BONES.index("hand" + name[-2:])
    return 0


# --- The body and what's ready-made ------------------------------------------

def asset(root, name, kind):
    folder = root / (name if "/" in name else ("sys/" + kind + "/" + name))
    return next(folder.glob("*.mhclo"))


def texture_of(folder):
    pictures = [p for p in sorted(folder.glob("*.png")) if not any(w in p.name.lower() for w in ("normal", "norm", "_ao", "bump", "rough", "height", "spec", "nrm"))]
    named = [p for p in pictures if "diff" in p.name.lower()]
    return str((named or pictures)[0]) if pictures else ""


def weights_of(thing, vertices):
    weights = np.zeros((len(vertices), len(ALL_BONES)))
    names = {g.index: g.name for g in thing.vertex_groups}
    for v in vertices:
        for g in v.groups:
            name = names.get(g.group, "")
            if name in BONES or name == "Root" or name.startswith(("ball", "thumb", "index", "middle", "ring", "pinky")):
                weights[v.index][bone_number(name)] += g.weight
    total = weights.sum(axis=1)
    weights[total < 1e-4, 0] = 1.0
    return weights / np.maximum(weights.sum(axis=1, keepdims=True), 1e-6)


def take(thing, rect, rig=None, tight=False, grip=None):
    """An object as arrays: corners in the game's axes, faces, UVs, weights."""
    bpy.context.view_layer.update()
    evaluated = thing.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.to_mesh()
    mesh.calc_loop_triangles()
    points = to_game([thing.matrix_world @ v.co for v in mesh.vertices])
    if rig is not None:
        curl_fingers(thing, mesh, rig, points, tight, grip)
    layer = mesh.uv_layers.active.data
    triangles = [(tuple(t.vertices), [tuple(layer[l].uv) for l in t.loops]) for t in mesh.loop_triangles]
    out = {"points": points, "weights": weights_of(thing, mesh.vertices), "triangles": triangles, "rect": rect}
    evaluated.to_mesh_clear()
    return out


def curl_fingers(thing, mesh, rig, points, tight, grip=None):
    """Hands at rest are never flat; the right one holds something. `grip`: how
    much further than that both are closed."""
    groups = {g.index: g.name for g in thing.vertex_groups}
    where = lambda n, end="head_local": Vector(to_game(rig.matrix_world @ getattr(rig.data.bones[n], end)))
    for tag in ("_l", "_r"):
        palm = palm_of(where, tag)
        turns = {}
        for k, finger in enumerate(("index", "middle", "ring", "pinky", "thumb")):
            carried = Matrix.Identity(4)
            for joint, angle in (("_01", 14 + 3 * k), ("_02", 26 + 3 * k), ("_03", 16)):
                name = finger + joint + tag
                angle = angle * (grip or (1.55 if tight and tag == "_r" else 1.0)) * (0.5 if finger == "thumb" else 1.0)
                pivot = where(name)
                axis = (where(name, "tail_local") - pivot).cross(palm).normalized()
                carried = carried @ (Matrix.Translation(pivot) @ Matrix.Rotation(math.radians(angle), 4, axis) @ Matrix.Translation(-pivot))
                turns[name] = carried
        for v in mesh.vertices:
            shares = [(turns[groups[g.group]], g.weight) for g in v.groups if groups.get(g.group) in turns]
            if shares:
                at, total = Vector(points[v.index]), sum(w for _, w in shares)
                moved = sum(((m @ at) * w for m, w in shares), Vector()) + at * max(0.0, 1.0 - total)
                points[v.index] = moved / max(1.0, total)


def palm_of(where, tag):
    """Which way a palm faces."""
    wrist, knuckle = where("hand" + tag), where("middle_01" + tag)
    palm = (knuckle - wrist).cross(where("index_01" + tag) - where("pinky_01" + tag)).normalized()
    return -palm if palm.dot(where("thumb_03" + tag, "tail_local") - knuckle) < 0 else palm


# --- Things made here ---------------------------------------------------------

def all_on(bone, count):
    weights = np.zeros((count, len(ALL_BONES)))
    weights[:, ALL_BONES.index(bone)] = 1.0
    return weights


def turned(points, middle, pitch, yaw):
    spin = np.array(crowd_poses.turn(pitch, yaw))
    return (points - middle) @ spin.T + middle


def hat(points, kind, rng):
    """A hat sized to the head it goes on, and how low it comes."""
    top = points[:, 1].max()
    skull = points[points[:, 1] > top - 0.12]
    low, high = skull.min(axis=0), skull.max(axis=0)
    middle = (low + high) / 2
    spare = {"beanie": 0.009, "cowboy": 0.012, "bucket": 0.012}.get(kind, 0.008)
    rx, rz = (high[0] - low[0]) / 2 + spare, (high[2] - low[2]) / 2 + spare + 0.002
    around = 28
    corners, uvs, faces = [], [], []

    def row(r, y, v, squash=None):
        for k in range(around + 1):
            a = math.tau * k / around
            grow, lift = squash(a) if squash else (1.0, 0.0)
            corners.append((middle[0] + rx * r * grow * math.sin(a), y + lift, middle[2] - rz * r * grow * math.cos(a)))
            uvs.append((k / around, v))

    brim = top - {"cowboy": 0.078, "beanie": 0.082, "bucket": 0.07}.get(kind, 0.08)
    # A cap's front stands up, its back sits lower.
    front = lambda much: (lambda a: (1.0, much * max(0.0, math.cos(a)) ** 1.5))
    if kind in ("cap", "backwards"):
        for i, (r, h, f) in enumerate([(1.0, -0.004, 0.0), (1.012, 0.02, 0.006), (0.985, 0.045, 0.012), (0.9, 0.068, 0.012), (0.74, 0.084, 0.006), (0.45, 0.094, 0.0), (0.02, 0.097, 0.0)]):
            row(r, brim + h, 0.45 + 0.5 * i / 6, front(f))
    elif kind == "beanie":
        for i, (r, h) in enumerate([(1.0, -0.006), (1.05, -0.002), (1.055, 0.03), (1.02, 0.036), (1.02, 0.055), (0.93, 0.08), (0.72, 0.1), (0.4, 0.112), (0.02, 0.115)]):
            row(r, brim + h, 0.05 + 0.9 * i / 8)
    elif kind == "bucket":
        for i, (r, h) in enumerate([(1.34, -0.03), (1.3, -0.027), (1.02, 0.008), (1.0, 0.03), (0.96, 0.07), (0.9, 0.082), (0.5, 0.088), (0.02, 0.09)]):
            row(r, brim + h, 0.05 + 0.9 * i / 7)
    else:
        crease = lambda amount: (lambda a: (1.0, -amount * (0.6 + 0.4 * math.cos(2 * a))))
        wide = lambda a: (1.0, 0.055 * math.sin(a) ** 2 - 0.012 * math.cos(a) ** 2)
        shape = [(1.62, 0.0, wide), (1.58, 0.004, wide), (1.3, -0.004, lambda a: (1.0, 0.014 * math.sin(a) ** 2)), (1.03, 0.0, None), (1.0, 0.03, None), (0.95, 0.085, None),
                 (0.84, 0.115, None), (0.62, 0.118, crease(0.012)), (0.3, 0.102, crease(0.02)), (0.02, 0.09, None)]
        for i, (r, h, s) in enumerate(shape):
            row(r, brim + h, 0.05 + 0.9 * i / 9, s)
    for a in range(0, len(corners) - around - 1, around + 1):
        b = a + around + 1
        for k in range(around):
            faces += [(a + k, a + k + 1, b + k + 1), (a + k, b + k + 1, b + k)]
    if kind in ("cap", "backwards"):
        # The visor, bent down at the sides, with an underside.
        for under in (0, 1):
            start, steps = len(corners), 12
            for i in range(steps + 1):
                t = i / steps * 2 - 1
                a = t * 1.05
                for out in (0.0, 0.5, 1.0):
                    reach = out * 0.078 * math.sqrt(max(0.0, 1 - (t * 0.96) ** 2)) ** 0.6
                    corners.append((middle[0] + (rx + reach * 0.25) * math.sin(a), brim + 0.002 - 0.003 * under - 0.026 * t * t * (0.3 + out) - 0.014 * out, middle[2] - rz * math.cos(a) - reach))
                    uvs.append((i / steps, 0.02 + 0.36 * out))
            for i in range(steps):
                for j in range(2):
                    a, b = start + i * 3 + j, start + (i + 1) * 3 + j
                    quad = [(a, b, b + 1), (a, b + 1, a + 1)]
                    faces += quad if under else [q[::-1] for q in quad]
    points = turned(np.array(corners), middle, rng.uniform(-3, 5), (180 if kind == "backwards" else 0) + rng.uniform(-9, 9))
    return {"points": points, "weights": all_on("head", len(points)), "triangles": [(f, [uvs[c] for c in f]) for f in faces], "rect": HAT}, brim


def raised_hood(head_points, neck, rect):
    """A hood that's up: open in front, resting on the forehead."""
    low, high = head_points.min(axis=0), head_points.max(axis=0)
    middle = np.array([0.0, high[1] - 0.1, (low[2] + high[2]) / 2 + 0.012])
    rx, ry, rz = (high[0] - low[0]) / 2 + 0.018, 0.128, (high[2] - low[2]) / 2 + 0.03
    corners, uvs, faces = [], [], []
    rings, around = 9, 24
    for i in range(rings):
        # From round the face to the back of the head.
        a = math.radians(50 + 128 * i / (rings - 1))
        for k in range(around + 1):
            b = math.tau * k / around
            x, y, z = math.sin(a) * math.sin(b), math.sin(a) * math.cos(b), -math.cos(a)
            drop = max(0.0, -y)
            # Below the ears it runs down into the collar.
            p = middle + np.array([rx * x * (1 + 0.25 * drop), ry * y * (1 + 0.55 * drop), rz * z + 0.02 * drop])
            if i == 0:
                p = p + np.array([0.0, 0.0, 0.014]) - np.array([x, y, 0]) * 0.012
            corners.append(p)
            uvs.append((k / around, i / (rings - 1)))
    for i in range(rings - 1):
        for k in range(around):
            a, b = i * (around + 1) + k, (i + 1) * (around + 1) + k
            faces += [(a, b + 1, b), (a, a + 1, b + 1)]
    points = np.array(corners)
    weights = all_on("head", len(points))
    down = np.clip((neck[1] + 0.05 - points[:, 1]) / 0.06, 0, 1) * 0.7
    weights[:, BONES.index("head")] -= down
    weights[:, BONES.index("spine_03")] = down
    return {"points": points, "weights": weights, "triangles": [(f, [uvs[c] for c in f]) for f in faces], "rect": rect}


def props(where):
    """A paper cup and a phone in the right hand, each on a bone of its own."""
    wrist, knuckles = np.array(where("hand_r")), np.array(where("middle_01_r"))
    along = (knuckles - wrist) / np.linalg.norm(knuckles - wrist)
    palm = np.array(palm_of(where, "_r"))
    palm = palm - along * (palm @ along)
    palm /= np.linalg.norm(palm)
    up = np.cross(palm, along)
    thumb = np.array(where("thumb_02_r")) - wrist
    up = up if up @ thumb > 0 else -up
    made = []
    corners, uvs, faces, around = [], [], [], 12
    for r, h, v in ((0.0, 0.0, 0.1), (0.029, 0.0, 0.1), (0.041, 0.115, 0.9), (0.037, 0.113, 0.95), (0.0, 0.098, 0.99)):
        for k in range(around + 1):
            a = math.tau * k / around
            corners.append((r * math.sin(a), h, r * math.cos(a)))
            uvs.append((k / around * 0.7, v))
    for i in range(4):
        for k in range(around):
            a, b = i * (around + 1) + k, (i + 1) * (around + 1) + k
            faces += [(a, a + 1, b + 1), (a, b + 1, b)]
    place = lambda p, at: np.array(p) @ np.stack([along, up, np.cross(along, up)]) + at
    made.append(("cup", place(corners, wrist + along * 0.082 + palm * 0.046 - up * 0.05), uvs, faces))
    # The phone stands along the fingers, its back to them.
    x, y, z = 0.036, 0.076, 0.005
    box = [(sx * x, sy * y, sz * z) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    corners, uvs, faces = [], [], []
    for face, picture in (((0, 2, 6, 4), 0), ((1, 5, 7, 3), 1), ((0, 1, 3, 2), 0), ((4, 6, 7, 5), 0), ((2, 3, 7, 6), 0), ((0, 4, 5, 1), 0)):
        start = len(corners)
        corners += [box[c] for c in face]
        uvs += [(0.72 + 0.13 * (box[c][0] > 0) + 0.14 * picture, 0.1 + 0.8 * (box[c][1] > 0)) for c in face]
        faces += [(start, start + 1, start + 2), (start, start + 2, start + 3)]
    basis = np.stack([np.cross(along, palm), along, palm])
    made.append(("phone", np.array(corners) @ basis + wrist + along * 0.105 + palm * 0.03, uvs, faces))
    return [{"points": p, "weights": all_on(title, len(p)), "rect": PROP, "triangles": [(f, [uv[c] for c in f]) for f in faces]} for title, p, uv, faces in made]


# --- One person ---------------------------------------------------------------

def skin_map(root, name):
    """Where on MakeHuman's skins hair grows, 0-1 by place: out of two that
    have it drawn on."""
    image = bpy.data.images.load(str(root / name))
    wide, high = image.size
    px = np.array(image.pixels[:], dtype=np.float32).reshape(high, wide, 4)[..., :3] @ np.array([0.3, 0.6, 0.1])
    px = px[: high // 8 * 8, : wide // 8 * 8].reshape(high // 8, 8, wide // 8, 8).mean(axis=(1, 3))
    return px


def hair_places(root):
    bearded = skin_map(root, "skins02/skins/jartur69_middleage_slavic_male_with_genitals_and_beard/Jartur_mid_old_Slavic_Male_with_Genitals_and_Beard_lsdif_lighter.png")
    u = (np.arange(bearded.shape[1]) + 0.5) / bearded.shape[1]
    v = (np.arange(bearded.shape[0]) + 0.5) / bearded.shape[0]
    u, v = np.meshgrid(u, v)
    # The head's picture: crown left, chin right, ears above and below.
    x, y = (u - HEAD_SKIN[0]) / (HEAD_SKIN[2] - HEAD_SKIN[0]), 1.0 - (v - HEAD_SKIN[1]) / (HEAD_SKIN[3] - HEAD_SKIN[1])
    aside = np.abs(y - 0.5)
    line = np.interp(aside, [0, 0.05, 0.1, 0.135, 0.16, 0.172, 0.2, 0.235, 0.26, 0.5], [0.315, 0.32, 0.345, 0.42, 0.54, 0.5, 0.49, 0.53, 0.68, 0.7])
    # An arm and some fingers have the picture's corners.
    scalp = (x > -0.02) & (x < line) & ((aside < 0.42) | (x > 0.36))
    jaw = (x > 0.6) & (y > 0.3) & (y < 0.7) & (bearded < 0.585) & ~((aside < 0.05) & (x < 0.685)) & ~((aside < 0.036) & (x < 0.79) & (x > 0.72))
    lip = (x > 0.688) & (x < 0.716) & (aside < 0.042)
    return {"scalp": scalp, "jaw": jaw, "lip": lip}


def looker(grid):
    def look(uv):
        h, w = grid.shape
        return float(grid[min(h - 1, max(0, int(uv[1] * h))), min(w - 1, max(0, int(uv[0] * w)))])
    return look


def build(root, out, number, one, moves_only=False):
    rng, ways = np.random.default_rng(number + 100), random.Random(number)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    addon_utils.enable("bl_ext.user_default.mpfb", default_set=True)
    body = HumanService.create_human(macro_detail_dict=one["macro"])
    own_face(body, one, ways)
    rig = HumanService.add_builtin_rig(body, "game_engine")
    groups = {g.name: g.index for g in body.vertex_groups}
    tights = {v.index for v in body.data.vertices if any(g.group == groups["helper-tights"] and g.weight > 0.5 for g in v.groups)}
    bones = {b.name: b for b in rig.data.bones}
    world = rig.matrix_world
    where = lambda n, end="head_local": Vector(to_game(world @ getattr(bones[n], end)))
    joints = [np.array(where(n)) for n in BONES]
    pictures = {BODY: {"albedo": texture_of(root / one["skin"])}}
    pieces = []

    def wear(path, kind, rect):
        thing = HumanService.add_mhclo_asset(str(path), body, asset_type=kind, subdiv_levels=0, material_type="MAKESKIN")
        for modifier in list(thing.modifiers):
            if modifier.type in ("SUBSURF", "ARMATURE"):
                thing.modifiers.remove(modifier)
        pictures[rect] = {"albedo": texture_of(path.parent)}
        pieces.append((thing, rect))

    wear(asset(root, one["shoes"], "clothes"), "Clothes", SHOES)
    wear(asset(root, "low-poly", "eyes"), "Eyes", EYES)
    if one.get("glasses"):
        wear(asset(root, "glasses01/clothes/spamrakuen_sagerfrogs_glasses_0%d" % one["glasses"], "clothes"), "Clothes", GLASSES)
    shade = "brown" if one["macro"]["race"]["caucasian"] < 1 else ways.choice(["brown", "blue", "green", "brownlight", "grey", "blue"])
    pictures[EYES] = {"albedo": str(root / ("sys/eyes/materials/%s_eye.png" % shade))}
    brows = brow_shapes(root, body, ways)

    # The shell for the tailor, out of the body before it's hidden.
    every = shaped(body)
    weights = weights_of(body, body.data.vertices)
    used = sorted(tights)
    place = {c: i for i, c in enumerate(used)}
    shell = {"points": every[used], "weights": weights[used], "faces": [[place[v] for v in f.vertices] for f in body.data.polygons if all(v in tights for v in f.vertices)]}
    for modifier in list(body.modifiers):
        if modifier.type in ("SUBSURF", "ARMATURE"):
            body.modifiers.remove(modifier)
    skin = take(body, BODY, rig, True)
    parts = [take(thing, rect) for thing, rect in pieces]

    palms = {tag: palm_of(where, tag) for tag in ("_l", "_r")}
    ends = []
    for i, name in enumerate(BONES):
        children = [k for k, p in enumerate(crowd_poses.PARENT) if p == i and BONES[k][-2:] == name[-2:]]
        ends.append(joints[children[0]] if children and name not in ("head", "pelvis") else np.array(where(name, "tail_local")))
    figure = crowd_poses.Body(joints, ends, palms)
    own = crowd_poses.habits(ways, one["macro"]["weight"])
    (out / f"person_{number}_moves.bin").write_bytes(crowd_moves.all_rows(figure, own).astype("<f2").tobytes())
    moving = {"bones": len(SKIN_BONES), "moves": crowd_moves.table(), "clips": CLIPS,
              # Where every bone begins, and after those where the two hands end.
              "joints": [[round(float(x), 5) for x in j] for j in joints + [ends[BONES.index("hand_l")], ends[BONES.index("hand_r")]]]}
    if moves_only:
        info = out / f"person_{number}.json"
        known = {k: v for k, v in json.loads(info.read_text()).items() if k not in ("matrices", "frames")}
        info.write_text(json.dumps({**known, **moving}))
        print("PERSON", number, "moves", flush=True)
        return

    # --- Clothes
    wearer = tailor.Wearer(shell, joints)
    def steps_to(clip, ways_of):
        end = crowd_poses.posed(figure, clip, 8, ways_of)
        return [np.array(figure.skins(figure.part_way(end, k / (tailor.STEPS - 1)))) for k in range(tailor.STEPS)]
    steps, upright = steps_to("sit_drink", {**own, "knees": 0.2, "tuck": 0.0}), steps_to("stand", {**own, "hand": -1.0})
    clothes = tailor.dress(wearer, one["top"], one["bottom"], steps)
    # And once more on their feet, where the same cloth hangs differently.
    on_feet = tailor.dress(wearer, one["top"], one["bottom"], upright)
    pairs, lows = [], {}
    for kind, rect in (("bottom", LOWER), ("top", CLOTHES)):
        high, w, box = clothes[kind]
        into_sheet(high.data, RECTS[rect])
        low = high.copy()
        low.data = high.data.copy()
        bpy.context.collection.objects.link(low)
        fewer(low, DETAIL[rect][0])
        fine = high.modifiers.new("round", "SUBSURF")
        fine.levels = fine.render_levels = 1
        pairs.append((high, low))
        lows[rect] = (low, high, w, box)
        pictures[rect] = {"kind": one[kind], "box": box}
    tailor.bake(pairs, out / f"person_{number}")
    flesh = solid_of(skin["points"], [t for t, _ in skin["triangles"]])
    for rect, (low, high, w, box) in lows.items():
        lies = tailor.to_game(tailor.positions(low.data))
        from_high = tailor.to_game(tailor.positions(high.data))
        source, share = by_place(high.data, low.data)
        mine = np.einsum("vk,vkb->vb", share, w[source])
        if one["top"] in LOOSE and rect == CLOTHES:
            # So much cloth under the arms that a raised one would pull it out
            # in spikes: shared out, it goes up as a sheet.
            mine = ironed(low.data, mine, times=14)
            mine /= mine.sum(axis=1, keepdims=True)
        back = stand_up(lies, mine, steps[-1])
        whole = stand_up(from_high, w, steps[-1])
        standing = stand_up(tailor.to_game(tailor.positions(on_feet["top" if rect == CLOTHES else "bottom"][0].data)), w, upright[-1])
        rises = standing - whole
        mesh = low.data
        mesh.calc_loop_triangles()
        uv = mesh.uv_layers.active.data
        triangles = [(tuple(t.vertices), [tuple(uv[l].uv) for l in t.loops]) for t in mesh.loop_triangles]
        part = {"points": back, "weights": mine, "triangles": triangles, "rect": rect, "placed": True,
                "rises": np.einsum("vk,vkj->vj", share, standing[source]) - back}
        # What it mustn't cut through when its owner is on their feet.
        part["over"] = [flesh] + [solid_of(p["points"] + p["rises"], [t for t, _ in p["triangles"]]) for p in parts if p["rect"] == LOWER and rect == CLOTHES and "rises" in p]
        add_edges(part, high.data, whole, w, rises)
        parts.append(part)
        if rect == CLOTHES:
            finish_neck(parts, high.data, whole, wearer, one, pictures, skin)

    # --- Skin, without what's covered
    covered = under_cloth(skin["points"], skin["weights"], wearer, one)
    within = lambda uv, box: all(box[0] <= u <= box[2] and box[1] <= v <= box[3] for u, v in uv)
    head_bone = BONES.index("head")
    shown = [(t, uv) for t, uv in skin["triangles"] if not all(covered[c] for c in t)
             and not (skin["weights"][t[0]][head_bone] > 0.2 and any(within(uv, box) for box in INSIDES))]
    faces = {HEAD: [], HANDS: [], BODY: []}
    for t, uv in shown:
        faces[HEAD if within(uv, HEAD_SKIN) else HANDS if within(uv, HANDS_SKIN) else BODY].append((t, uv))
    for rect, box in ((HEAD, HEAD_SKIN), (HANDS, HANDS_SKIN), (BODY, None)):
        part = {"points": skin["points"], "weights": skin["weights"], "rect": rect, "triangles": faces[rect]}
        if box:
            low, high = np.array(box[:2]), np.array(box[2:])
            part["triangles"] = [(t, [tuple((np.array(u) - low) / (high - low)) for u in uv]) for t, uv in faces[rect]]
            pictures[rect] = {"albedo": pictures[BODY]["albedo"], "crop": box}
        if faces[rect]:
            parts.append(part)

    # --- Hats and hair
    head_points = skin["points"][np.unique([c for t, _ in faces[HEAD] for c in t if skin["weights"][c][head_bone] > 0.5])]
    top = head_points[:, 1].max()
    skull_points = head_points[head_points[:, 1] > top - 0.13]
    low, high = skull_points.min(axis=0), skull_points.max(axis=0)
    skull = (np.array([0.0, top - 0.1, (low[2] + high[2]) / 2]), np.array([(high[0] - low[0]) / 2, 0.1, (high[2] - low[2]) / 2]))
    brim = None
    if one.get("hat"):
        made, brim = hat(head_points, one["hat"], rng)
        parts.append(made)
        pictures[HAT] = {"hat": one["hat"]}
    if one.get("hood"):
        parts.append(raised_hood(head_points, joints[BONES.index("neck_01")], HAT))
        pictures[HAT] = {"hat": "hood"}
        brim = top - 0.07
    parts += props(where)
    pictures[PROP] = {"cup": True}
    grows = hair_places(root)
    np.savez(out / "hair_places.npz", **grows)
    torso = next(p for p in parts if p["rect"] == CLOTHES)
    solid = (np.concatenate([skin["points"], torso["points"]]), [t for t, _ in faces[HEAD] + faces[BODY]] + [tuple(c + len(skin["points"]) for c in t) for t, _ in torso["triangles"]])
    # The head's part of the skin has bits of hands and feet in its corners.
    skin_faces = [(t, uv) for t, uv in skin["triangles"] if within(uv, HEAD_SKIN) and skin["weights"][t[0]][head_bone] + skin["weights"][t[0]][BONES.index("neck_01")] > 0.5]
    bones_at = {**dict(zip(BONES, joints)), **{p: joints[BONES.index("hand_r")] for p in crowd_poses.PROPS}}
    hair = [[[] for _ in choices] for choices, _ in LOCKS]
    for style, region in ((one.get("hair"), "scalp"), (one.get("beard"), "lip" if one.get("beard") == "moustache" else "jaw")):
        # Under a hood it's tucked away, or it would come through.
        if not style or (region == "scalp" and one.get("hood")):
            continue
        head = crowd_hair.Head(skin["points"], skin_faces, looker(grows[region]), skull)
        for level, (choices, segments) in enumerate(LOCKS):
            longer = 1 if crowd_hair.STYLES[style]["long"][1] > 0.1 and level < 2 else 0
            for choice, (count, jaw) in enumerate(choices):
                some = {"scalp": 1.0, "jaw": jaw, "lip": 0.11}[region] * (0.55 if one.get("hat") or one.get("hood") else 1.0)
                made = crowd_hair.grow(head, style, np.random.default_rng(number * 7 + len(style)), max(3, int(count * some)), segments + longer, solid, bones_at, brim if region == "scalp" else None)
                if len(made["points"]):
                    hair[level][choice].append({**made, "rect": HAIR})
    pictures[HAIR] = {"locks": True}

    # --- Together
    levels = []
    for level in range(3):
        # Seams stop some parts getting as simple as asked: ask for less.
        for asked in (1.0, 0.8, 0.6, 0.4):
            pile = [thinned(part, int(DETAIL.get(part["rect"], (9999, 9999, 40))[level] * asked)) for part in parts if DETAIL.get(part["rect"], (1, 1, 1))[level] > 0]
            room = MOST[level] - sum(len(part["triangles"]) for part in pile)
            # Thinner hair before rougher hands and faces.
            locks = next((some for some in hair[level] if sum(len(part["triangles"]) for part in some) < room), None)
            if locks is not None:
                break
        pile += [finished(part) for part in (locks if locks is not None else hair[level][-1])]
        levels.append(joined(pile, joints))
    write(out / f"person_{number}.glb", levels)
    shade = shades(levels, crowd_moves.stills(figure, own))
    save_grey(out / f"person_{number}_shade.png", shade)
    info = {"rects": {str(k): RECTS[k] for k in pictures}, "pictures": {str(k): v for k, v in pictures.items()}, **{k: one.get(k) for k in ("tone", "cloth", "lower", "beard", "hair", "stubble", "print", "season")},
            "brows": brows, **moving, "woman": one["macro"]["gender"] < 0.5, "seed": number,
            "neck": [float(x) for x in joints[BONES.index("neck_01")]], "waist": float(joints[BONES.index("thigh_l")][1]),
            "corners": sum(len(l[0]) for l in levels)}
    (out / f"person_{number}.json").write_text(json.dumps(info))
    print("PERSON", number, [len(l[6]) for l in levels], "height %.2f" % levels[0][0][:, 1].max(), flush=True)


def shaped(body):
    """Where the whole body is, hidden helpers and all, with its shape on."""
    hidden = [(m, m.show_viewport) for m in body.modifiers]
    for m, _ in hidden:
        m.show_viewport = False
    bpy.context.view_layer.update()
    evaluated = body.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.to_mesh()
    points = to_game([body.matrix_world @ v.co for v in mesh.vertices])
    evaluated.to_mesh_clear()
    for m, was in hidden:
        m.show_viewport = was
    return points


OWN = {"nose": ["nose-scale-horiz", "nose-scale-vert", "nose-scale-depth", "nose-hump", "nose-point-width", "nose-volume"],
       "head": ["head-fat", "head-scale-horiz", "head-scale-vert", "head-age"],
       "mouth": ["mouth-scale-horiz", "mouth-lowerlip-volume", "mouth-upperlip-volume"],
       "chin": ["chin-width", "chin-height", "chin-prominent", "chin-jaw-drop"],
       "forehead": ["forehead-scale-vert", "forehead-trans"]}
SHAPES = ["head/head-oval", "head/head-round", "head/head-rectangular", "head/head-square", "head/head-triangular", "head/head-diamond"]


def own_face(body, one, ways):
    """Sliders, each pushed a little, so nobody has the same face."""
    folder = pathlib.Path(mpfb.__file__).parent / "data/targets"
    def push(path, much):
        found = folder / (path + ".target.gz")
        if found.exists():
            TargetService.load_target(body, str(found), weight=much)
    push(ways.choice(SHAPES), ways.uniform(0.3, 0.8))
    for group, sliders in OWN.items():
        for slider in sliders:
            much = ways.gauss(0, 0.4)
            ends = ("incr", "decr") if "trans" not in slider else ("forward", "backward")
            push("%s/%s-%s" % (group, slider, ends[0 if much > 0 else 1]), min(0.8, abs(much)))
    race = max(one["macro"]["race"], key=one["macro"]["race"].get)
    face = one.get("face", "")
    units = {"smile": [("mouth-corner-puller", 0.8), ("mouth-open", 0.12)], "laugh": [("mouth-corner-puller", 0.9), ("mouth-open", 0.45), ("eye-left-slit", 0.5), ("eye-right-slit", 0.5)],
             "squint": [("eye-left-slit", 0.8), ("eye-right-slit", 0.8), ("eyebrows-left-down", 0.6), ("eyebrows-right-down", 0.6), ("nose-compression", 0.4)],
             "gape": [("mouth-open", 0.5), ("eyebrows-left-up", 0.6), ("eyebrows-right-up", 0.6)], "": [("mouth-corner-puller", 0.25)]}[face]
    for unit, much in units:
        push("expression/units/%s/%s" % (race, unit), much)
    if one.get("belly"):
        push("stomach/stomach-pregnant-incr", one["belly"])


def brow_shapes(root, body, ways):
    """The eyebrows as triangles on the skin's picture, to be painted there:
    [[place on the skin x 3, place in the brows' picture x 3]...]."""
    which = ways.randint(1, 9)
    path = asset(root, "eyebrow%03d" % which, "eyebrows")
    thing = HumanService.add_mhclo_asset(str(path), body, asset_type="Eyebrows", subdiv_levels=0, material_type="MAKESKIN")
    bpy.context.view_layer.update()
    evaluated = thing.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.to_mesh()
    mesh.calc_loop_triangles()
    spots = [thing.matrix_world @ v.co for v in mesh.vertices]
    layer = mesh.uv_layers.active.data
    triangles = [(tuple(t.vertices), [tuple(layer[l].uv) for l in t.loops]) for t in mesh.loop_triangles]
    evaluated.to_mesh_clear()
    points, source = shaped(body), body.data
    source.calc_loop_triangles()
    uv = source.uv_layers.active.data
    low, high = np.array(HEAD_SKIN[:2]), np.array(HEAD_SKIN[2:])
    faces = []
    for t in source.loop_triangles:
        places = np.array([uv[l].uv for l in t.loops])
        if (places > low).all() and (places < high).all():
            faces.append((tuple(t.vertices), places))
    tree = BVHTree.FromPolygons([Vector(p) for p in points], [f for f, _ in faces])
    on_skin = []
    for spot in spots:
        at, _, index, _ = tree.find_nearest(Vector(to_game(np.array(spot))))
        f, places = faces[index]
        a, b, c = (Vector(points[v]) for v in f)
        v0, v1, v2 = b - a, c - a, at - a
        d00, d01, d11, d20, d21 = v0.dot(v0), v0.dot(v1), v1.dot(v1), v2.dot(v0), v2.dot(v1)
        under = max(d00 * d11 - d01 * d01, 1e-12)
        v, w = (d11 * d20 - d01 * d21) / under, (d00 * d21 - d01 * d20) / under
        on_skin.append(((places[0] * (1 - v - w) + places[1] * v + places[2] * w) - low) / (high - low))
    bpy.data.objects.remove(thing)
    return {"albedo": texture_of(path.parent), "triangles": [[[float(n) for c in t for n in on_skin[c]], [float(n) for u in places for n in u]] for t, places in triangles]}


def stand_up(points, weights, matrices):
    """Back to how the body was modelled, out of a pose."""
    by = tailor.shifts(weights, matrices)
    turn_back = np.linalg.inv(by[:, :, :3] + np.eye(3) * 1e-6)
    return np.einsum("vij,vj->vi", turn_back, points - by[:, :, 3])


def ironed(mesh, points, times=3):
    """Cloth that lay folded in a lap opens out when its owner gets up: each
    corner drawn to its neighbours, but for the hems."""
    edges = np.array([e.vertices[:] for e in mesh.edges])
    loose = np.ones(len(points))
    loose[list({v for key in tailor.rims(mesh) for v in key})] = 0.0
    many = np.bincount(edges.ravel(), minlength=len(points))
    for _ in range(times):
        total = np.zeros_like(points)
        np.add.at(total, edges[:, 0], points[edges[:, 1]])
        np.add.at(total, edges[:, 1], points[edges[:, 0]])
        points = points + (total / np.maximum(many, 1)[:, None] - points) * (0.6 * loose * (many > 0))[:, None]
    return points


def solid_of(points, triangles):
    return BVHTree.FromPolygons([Vector(p) for p in points], [tuple(int(c) for c in t) for t in triangles])


def clear_of(solids, points, gap=0.011):
    """Cloth out of whatever is under it: a body, or another garment."""
    points = points.copy()
    for solid in solids:
        for i, p in enumerate(points):
            near, normal, _, _ = solid.find_nearest(Vector(p), 0.06)
            if near is not None:
                inside = (Vector(p) - near) @ normal
                # Far in is the back of an arm or the other leg, not this.
                if -0.045 < inside < gap:
                    points[i] = p + np.array(normal) * (gap - inside)
    return points


def corner_places(mesh):
    """One place in the picture for every corner of a mesh."""
    uv, which = np.zeros(len(mesh.loops) * 2, dtype=np.float32), np.zeros(len(mesh.loops), dtype=int)
    mesh.uv_layers.active.data.foreach_get("uv", uv)
    mesh.loops.foreach_get("vertex_index", which)
    return uv.reshape(-1, 2), which


def by_place(old, new):
    """Which corners of `old` lie round each of `new`'s, and how much of each.
    Cloth in layers can't be told apart by where it is, nor one leg from the
    other, side by side in the picture: so by both."""
    tree = KDTree(len(old.loops))
    for i, (u, v) in enumerate(corner_places(old)[0]):
        tree.insert((u, v, 0.0), i)
    tree.balance()
    from_uv, which = corner_places(old)
    spots, others = tailor.positions(new), tailor.positions(old)
    source, share = np.zeros((len(new.vertices), 24), dtype=int), np.zeros((len(new.vertices), 24))
    for (u, v), c in zip(*corner_places(new)):
        near = tree.find_n((u, v, 0.0), 24)
        source[c] = which[[i for _, i, _ in near]]
        away = np.linalg.norm(others[source[c]] - spots[c], axis=1)
        aside = np.array([d for _, _, d in near])
        share[c] = np.exp(-((away - away.min()) / 0.008) ** 2) / (aside + 1e-4) ** 2
    # Thinning leaves corners no face has. Nobody sees them, but their
    # neighbours are smoothed with them: nothing over nothing, and cloth with
    # holes in it.
    for c in np.nonzero(share.sum(axis=1) <= 0)[0]:
        source[c] = np.linalg.norm(others - spots[c], axis=1).argmin()
        share[c] = 1.0
    return source, share / share.sum(axis=1, keepdims=True)


def into_sheet(mesh, rect):
    x, y, w, h = rect
    layer = mesh.uv_layers.active.data
    uv = np.zeros(len(mesh.loops) * 2, dtype=np.float32)
    layer.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2)
    uv = np.stack([x + np.clip(uv[:, 0], 0.002, 0.998) * w, 1.0 - (y + (1.0 - np.clip(uv[:, 1], 0.002, 0.998)) * h)], axis=1)
    layer.foreach_set("uv", uv.astype(np.float32).ravel())


def fewer(thing, goal):
    count = sum(len(f.vertices) - 2 for f in thing.data.polygons)
    if goal < count:
        edge = {v for key in tailor.rims(thing.data) for v in key}
        group = thing.vertex_groups.new(name="inside")
        group.add([v.index for v in thing.data.vertices if v.index not in edge], 1.0, "REPLACE")
        group.add(list(edge), 0.35, "REPLACE")
        modifier = thing.modifiers.new("fewer", "DECIMATE")
        modifier.ratio, modifier.vertex_group = goal / count, "inside"
        bpy.context.view_layer.objects.active = thing
        bpy.ops.object.modifier_apply(modifier="fewer")


def add_edges(part, mesh, points, weights, rises):
    """Hems and cuffs are turned in: seen from below, cloth has a thickness."""
    extra, faces, w, up = [], [], [], []
    start = len(part["points"])
    uv_of = {}
    layer = mesh.uv_layers.active.data
    for loop in mesh.loops:
        uv_of[loop.vertex_index] = tuple(layer[loop.index].uv)
    for ring in tailor.rim_loops(mesh):
        ring = ring[::max(1, len(ring) // 22)]
        p = points[ring]
        middle = p.mean(axis=0)
        inward = middle - p
        inward /= np.maximum(np.linalg.norm(inward, axis=1, keepdims=True), 1e-5)
        others = points[np.linalg.norm(points - middle, axis=1) < 0.25]
        deep = others.mean(axis=0) - middle
        deep /= max(np.linalg.norm(deep), 1e-5)
        rows = [p, p + inward * 0.005 + deep * 0.001, p + inward * 0.008 + deep * 0.03]
        n = len(ring)
        base = start + sum(len(e) for e in extra)
        extra.append(np.concatenate(rows))
        w.append(np.concatenate([weights[ring]] * 3))
        up.append(np.concatenate([rises[ring]] * 3))
        for r in range(2):
            for k in range(n):
                a, b = base + r * n + k, base + r * n + (k + 1) % n
                u0, u1 = uv_of[ring[k]], uv_of[ring[(k + 1) % n]]
                if math.dist(u0, u1) > 0.05:
                    u1 = u0
                faces += [((a, b, b + n), [u0, u1, u1]), ((a, b + n, a + n), [u0, u1, u0])]
    if extra:
        part["points"] = np.concatenate([part["points"], *extra])
        part["weights"] = np.concatenate([part["weights"], *w])
        part["rises"] = np.concatenate([part["rises"], *up])
        part["triangles"] = part["triangles"] + faces


def finish_neck(parts, mesh, points, wearer, one, pictures, skin):
    """Collars and hoods round the neckline."""
    kind = tailor.TOPS[one["top"]].get("collar")
    rings = [points[r] for r in tailor.rim_loops(mesh)]
    neck = wearer.joint["neck_01"]
    if not kind or not rings:
        return
    ring = min(rings, key=lambda r: np.linalg.norm(r.mean(axis=0) - neck))
    if one.get("hood"):
        kind = "high"
    p, faces, uv = tailor.collar(ring, kind, neck)
    triangles = []
    x, y, w, h = RECTS[CLOTHES]
    for f, places in zip(faces, uv):
        # A strip of plain cloth under the front's hem, which has none there.
        places = [(x + (0.03 + 0.94 * u) * w, 1.0 - (y + (0.47 + 0.028 * v) * h)) for u, v in places]
        triangles += [((f[0], f[1], f[2]), [places[0], places[1], places[2]]), ((f[0], f[2], f[3]), [places[0], places[2], places[3]])]
    weights = wearer.weigh(p)
    parts.append({"points": p, "weights": weights, "triangles": triangles, "rect": CLOTHES, "placed": True, "collar": True})


def under_cloth(points, weights, wearer, one):
    """Which of the skin nobody can see."""
    top, bottom = tailor.TOPS[one["top"]], tailor.BOTTOMS[one["bottom"]]
    hip, ankle, knee = (wearer.joint[n][1] for n in ("thigh_l", "foot_l", "calf_l"))
    neck = wearer.joint["neck_01"]
    rise, dip = top["neck"]
    line = (points[:, 1] - neck[1] - rise) - dip * (points[:, 2] - neck[2])
    arms = weights[:, tailor.ARMS[-1] + tailor.ARMS[1]].sum(axis=1)
    hidden = (points[:, 1] > hip) & (line < -0.03) & (arms < 0.5)
    for side in tailor.ARMS:
        at, way = wearer.sleeve(side)
        along = ((points - at) @ way) / (way @ way)
        mine = weights[:, tailor.ARMS[side]].sum(axis=1) >= 0.5
        hidden |= mine & (along < top["sleeve"] - 0.07)
    stop = ankle + 0.06 if "hem" in bottom else hip + (knee - hip) * (bottom["thigh"] - 0.16)
    hidden |= (points[:, 1] <= hip + 0.02) & (points[:, 1] > stop) & (arms < 0.3)
    # Socks and shoes.
    hidden |= (points[:, 1] < ankle + 0.03)
    head = weights[:, BONES.index("head")] > 0.3
    return hidden & ~head


def thinned(part, goal):
    """A part with no more than `goal` triangles, its places in the sheet."""
    used = sorted({c for t, _ in part["triangles"] for c in t})
    where = {c: i for i, c in enumerate(used)}
    x, y, w, h = RECTS[part["rect"]]
    inside = lambda n: min(max(n % 1.0 if not 0 <= n <= 1 else n, 0.002), 0.998)
    mesh = bpy.data.meshes.new("part")
    mesh.from_pydata(tailor.to_blender(part["points"][used]).tolist(), [], [[where[c] for c in t] for t, _ in part["triangles"]])
    if part.get("placed"):
        uvs = [p for _, uv in part["triangles"] for p in uv]
    else:
        uvs = [(x + inside(u) * w, 1.0 - (y + (1.0 - inside(v)) * h)) for _, uv in part["triangles"] for u, v in uv]
    if len(uvs) != len(mesh.loops):
        raise ValueError("faces went missing")
    mesh.uv_layers.new(name="UVMap").data.foreach_set("uv", np.array(uvs, dtype=np.float32).ravel())
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    thing = bpy.data.objects.new("part", mesh)
    bpy.context.collection.objects.link(thing)
    if part.get("collar"):
        goal = goal // 4
    source, before = tailor.positions(mesh), mesh.copy()
    fewer(thing, goal)
    mesh = thing.data
    near = KDTree(len(source))
    for i, p in enumerate(source):
        near.insert(Vector(p), i)
    near.balance()
    spots = tailor.positions(mesh)
    nearest = [near.find(Vector(p))[1] for p in spots]
    weights, rises = part["weights"][used][nearest], np.zeros((len(spots), 3))
    if "rises" in part:
        corner, share = by_place(before, mesh)
        weights = np.einsum("vk,vkb->vb", share, part["weights"][used][corner])
        rises = np.einsum("vk,vkj->vj", share, (part["points"] + part["rises"])[used][corner]) - tailor.to_game(spots)
    mesh.calc_loop_triangles()
    uv = mesh.uv_layers.active.data
    triangles = [(tuple(t.vertices), [tuple(uv[l].uv) for l in t.loops]) for t in mesh.loop_triangles]
    normals = tailor.to_game(tailor.normals(mesh))
    if "rises" in part:
        hanging = clear_of(part.get("over", []), ironed(mesh, tailor.to_game(spots) + rises))
        rises = hanging - tailor.to_game(spots)
        # Halfway between how it lies in a lap and how it hangs, or the folds of
        # the one are black pits in the other.
        hung = mesh.copy()
        hung.vertices.foreach_set("co", tailor.to_blender(tailor.to_game(spots) + rises).astype(np.float32).ravel())
        hung.update()
        normals = normals + tailor.to_game(tailor.normals(hung))
        normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-5)
    made = {"points": tailor.to_game(spots), "normals": normals, "weights": weights, "triangles": triangles, "rises": rises}
    bpy.data.objects.remove(thing)
    return made


def finished(part):
    """Hair, its places in the sheet."""
    x, y, w, h = RECTS[part["rect"]]
    return {**part, "triangles": [(t, [(x + u * w, 1.0 - (y + (1.0 - v) * h)) for u, v in uv]) for t, uv in part["triangles"]]}


def joined(pile, joints=None):
    """One mesh: a corner for every point and place in the picture. With
    `joints` the four bones of each corner are out of SKIN_BONES, the upper
    arms, forearms and thighs shared with their twist bones."""
    points, normals, uvs, weights, triangles, rises = [], [], [], [], [], []
    for part in pile:
        known = {}
        for t, uv in part["triangles"]:
            three = []
            for c, place in zip(t, uv):
                key = (c, round(place[0], 5), round(place[1], 5))
                if key not in known:
                    known[key] = len(points)
                    points.append(part["points"][c])
                    normals.append(part["normals"][c])
                    uvs.append((place[0], 1.0 - place[1]))
                    weights.append(part["weights"][c])
                    rises.append(part["rises"][c] if "rises" in part else (0.0, 0.0, 0.0))
                three.append(known[key])
            triangles.append(three)
    weights = np.array(weights)
    skin = weights if joints is None else crowd_twist.shared(np.array(points), weights, joints, BONES, len(ALL_BONES))
    most, share = crowd_twist.four(skin)
    return [np.array(points), np.array(normals), np.array(uvs), weights, most, share, np.array(triangles), np.array(rises)]


def write(path, levels):
    parts, first = {}, 0
    for level, (p, n, uv, _, b, share, tri, rises) in enumerate(levels):
        packed = np.stack([(b[:, 0] + 32 * b[:, 1] + 0.5) / 1024.0, (b[:, 2] + 32 * b[:, 3] + 0.5) / 1024.0], axis=1)
        count = np.stack([np.arange(len(p)) + first, rises[:, 0]], axis=1)
        parts["lod%d" % level] = (p, n, share, uv, tri, packed, count, rises[:, 1:])
        first += len(p)
    glb.write_glb(path, parts, "Demolition Hill build-crowd.py")


# --- The light that reaches them ----------------------------------------------

def sphere_of_rays(count):
    k = np.arange(count) + 0.5
    y = 1 - 2 * k / count
    a = math.pi * (1 + 5 ** 0.5) * k
    r = np.sqrt(1 - y * y)
    return np.stack([np.cos(a) * r, y, np.sin(a) * r], axis=1)


def box_faces(low, high):
    (x0, y0, z0), (x1, y1, z1) = low, high
    p = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]
    return p, [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (3, 2, 6, 7), (0, 3, 7, 4), (1, 2, 6, 5)]


def shades(levels, matrices):
    """How much light gets to every corner in every clip, 0-1: from the open
    front of the stand most, from the roof and the rows behind less, and only
    past their own arms, the bench and whoever sits beside them."""
    rays = sphere_of_rays(96)
    # What they'd see that way: the bright track and sky in front, a dark roof.
    front, up = -rays[:, 2], rays[:, 1]
    glow = 0.3 + 0.75 * np.clip(front * 0.8 + 0.35, 0, 1) * np.where(up > -0.2, 1.0, 0.6) + 0.12 * np.clip(up, 0, 1)
    p, n, _, weights, _, _, tri, rises = levels[1]
    floor = -crowd_poses.SEAT_TO_FLOOR
    solid = [box_faces((-2, floor - 0.1, -0.9), (2, floor, 0.33)), box_faces((-2, floor, 0.33), (2, floor + 0.6, 1.6))]
    bench = box_faces((-2, -0.045, -0.17), (2, -0.008, 0.17))
    found = np.zeros((len(CLIPS), len(p)))
    for c, clip in enumerate(CLIPS):
        by = tailor.shifts(weights, matrices[c])
        at = tailor.moved(p + rises * (not clip.startswith("sit")), by)
        facing = np.einsum("vij,vj->vi", by[:, :, :3], n)
        facing /= np.maximum(np.linalg.norm(facing, axis=1, keepdims=True), 1e-5)
        corners, faces = [Vector(q) for q in at], [tuple(t) for t in tri]
        sits = clip.startswith("sit")
        for q, f in solid + ([bench] if sits else []):
            faces += [tuple(k + len(corners) for k in g) for g in f]
            corners += [Vector(v) for v in q]
        body = BVHTree.FromPolygons(corners, faces)
        beside, others = [], []
        z = (-0.3, 0.16) if sits else (-0.5, -0.24)
        for x in (-0.62, 0.62):
            q, f = box_faces((x - 0.2, floor, z[0]), (x + 0.2, 0.72 if sits else 1.15, z[1]))
            others += [tuple(k + len(beside) for k in g) for g in f]
            beside += [Vector(v) for v in q]
        neighbours = BVHTree.FromPolygons(beside, others)
        for v in range(len(p)):
            cos = rays @ facing[v]
            start = Vector(at[v] + facing[v] * 0.006)
            got = total = 0.0
            for r in np.nonzero(cos > 0.08)[0]:
                share = cos[r] * glow[r]
                total += cos[r]
                ray = Vector(rays[r])
                if body.ray_cast(start, ray, 1.2)[0] is not None:
                    got += share * 0.13
                elif neighbours.ray_cast(start, ray, 0.8)[0] is not None:
                    got += share * 0.55
                else:
                    got += share
            found[c, v] = got / max(total, 1e-5)
    # The other meshes take it from the nearest corners that face the same way.
    near = KDTree(len(p))
    for i, q in enumerate(p):
        near.insert(Vector(q), i)
    near.balance()
    out = []
    for level, (q, m, *_) in enumerate(levels):
        if level == 1:
            out.append(found)
            continue
        made = np.zeros((len(CLIPS), len(q)))
        for v in range(len(q)):
            total = 0.0
            for _, i, d in near.find_n(Vector(q[v]), 8):
                w = max(0.02, float(m[v] @ n[i])) ** 2 / (d + 0.003)
                made[:, v] += found[:, i] * w
                total += w
            made[:, v] /= total
        out.append(made)
    return np.concatenate(out, axis=1)


def save_grey(path, shade):
    """Rows of 1024 corners, clip after clip."""
    rows = math.ceil(shade.shape[1] / 1024)
    sheet = np.zeros((shade.shape[0], rows * 1024))
    sheet[:, :shade.shape[1]] = shade
    sheet = (sheet.reshape(-1, 1024).clip(0, 1) * 255).round().astype(np.uint8)
    np.save(path.with_suffix(".npy"), sheet)


if __name__ == "__main__":
    given = sys.argv[sys.argv.index("--") + 1:]
    packs, work = pathlib.Path(given[0]), pathlib.Path(given[1])
    work.mkdir(parents=True, exist_ok=True)
    numbers = [int(g) for g in given[2:] if g != "--moves"]
    for n in numbers or range(len(CAST)):
        build(packs, work, n, CAST[n], "--moves" in given)
