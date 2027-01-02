# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds the Ultra preset's derby drivers out of the crowd's parts.

Usage: blender -b -P build-drivers.py -- <folder of unpacked CC0 asset packs> <work folder> [numbers...]

As build-crowd.py, whose bodies, tailor and hair these are, but everybody is
built in the seat of a car with their hands on the wheel (driver_poses.py), in
a helmet and a harness (driver_gear.py). For each of CAST it writes:
  driver_N.glb   near, mid and far meshes. UV2 packs four bone numbers, COLOR
                 their weights; the next set is how much light gets there and
                 what it is, one of KINDS.
  driver_N.json  which pictures go where, for paint-drivers.py, and the
                 motions as 3x4 matrices from the pose it was built in.
"""
import base64
import gzip
import importlib.util
import json
import math
import pathlib
import random
import sys

import addon_utils
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

HERE = pathlib.Path(__file__).parent
sys.path.insert(0, str(HERE))
spec = importlib.util.spec_from_file_location("build_crowd", HERE / "build-crowd.py")
crowd = importlib.util.module_from_spec(spec)
spec.loader.exec_module(crowd)
import crowd_hair  # noqa: E402
import crowd_poses  # noqa: E402
import driver_gear  # noqa: E402
import driver_poses  # noqa: E402
import glb  # noqa: E402
import tailor  # noqa: E402
from crowd_cast import BLACK, BROWN, DENIM, DARK_DENIM, TEE, WHITE, person, plaid  # noqa: E402
from crowd_poses import BONES  # noqa: E402

HEAD, BODY, CLOTHES, LOWER, SHOES, HAIR, EYES, GLASSES, HANDS = (crowd.HEAD, crowd.BODY, crowd.CLOTHES, crowd.LOWER, crowd.SHOES, crowd.HAIR, crowd.EYES, crowd.GLASSES, crowd.HANDS)
SHELL, LINING, TRIM, FRAME, LENS, WEBBING, BUCKLE = range(20, 27)
# As the crowd's, but for the bottom right corner.
crowd.RECTS.update({HAIR: (0.5, 0.5, 0.25, 0.25), SHELL: (0.5, 0.75, 0.25, 0.25), LENS: (0.75, 0.75, 0.125, 0.125), LINING: (0.875, 0.75, 0.125, 0.125), TRIM: (0.75, 0.875, 0.125, 0.0625),
                    FRAME: (0.75, 0.9375, 0.125, 0.0625), WEBBING: (0.875, 0.875, 0.0625, 0.125), BUCKLE: (0.9375, 0.875, 0.0625, 0.0625)})
# What the shader (photoreal/racer.gdshader) tells apart.
KINDS = {HEAD: 0, BODY: 0, HANDS: 0, CLOTHES: 1, LOWER: 1, SHOES: 2, HAIR: 3, EYES: 4, SHELL: 5, LINING: 6, TRIM: 6, FRAME: 6, LENS: 7, WEBBING: 8, BUCKLE: 9, GLASSES: 10}
# Triangles for each part near, a little way off and far away. The harness is
# made at each level as it is to be (driver_gear.band); WEBBING here is the
# goggles' elastic.
DETAIL = {HEAD: (1700, 420, 60), BODY: (300, 80, 0), CLOTHES: (2500, 720, 190), LOWER: (900, 260, 90), SHOES: (240, 90, 30), EYES: (110, 30, 0), HANDS: (1300, 340, 70), GLASSES: (160, 50, 0),
          SHELL: (1300, 420, 130), LINING: (260, 90, 0), TRIM: (420, 130, 0), FRAME: (330, 130, 0), LENS: (400, 60, 20), WEBBING: (380, 150, 40), BUCKLE: (160, 20, 0)}
BEARD = (150, 60, 20)  # locks
LONGER_HAIR = (260, 90, 30)
TALLEST = 0.905  # metres from the hips to the top of a helmet

# One-piece overalls take the car's own dye; "second" are their stripes'.
OVERALL = {"kind": "overall", "stripe": "none"}
RACING = {"kind": "overall", "stripe": "arms"}
YOKE = {"kind": "overall", "stripe": "yoke"}
CAST = [
    person(1, 45, 0.78, WHITE, "m_stubble", "overall", "trousers", "short", "dark", OVERALL, OVERALL, beard="moustache", belly=0.35, face="squint", helmet="open", eyewear="goggles", gloves=True, shoes="shoes03", height=0.5),
    person(1, 30, 0.5, WHITE, "m_young", "overall", "trousers", "crew", "brown", RACING, RACING, helmet="full", eyewear="visor", gloves=True, shoes="shoes03", height=0.5),
    person(1, 52, 0.62, WHITE, "m_weathered", "shirt", "jeans", "mullet", "salt", plaid((0.3, 0.035, 0.03), (0.03, 0.03, 0.035)), DARK_DENIM, beard="long_beard", face="squint", helmet="open", eyewear="lifted", gloves=False, shoes="shoes03", height=0.5),
    person(1, 26, 0.5, BROWN, "m_tanned", "overall", "trousers", "crew", "black", YOKE, YOKE, helmet="full", eyewear="goggles", gloves=True, shoes="shoes03", height=0.48),
    person(0, 34, 0.5, WHITE, "f_young", "overall", "slim", "long", "light", RACING, RACING, helmet="open", eyewear="glasses", glasses=2, gloves=True, height=0.55),
    person(1, 57, 0.6, BLACK, "m_black_mid", "long", "jeans", "crew", "salt", {**TEE, "print": "bolt"}, DENIM, beard="beard", helmet="open", eyewear="goggles", gloves=True, shoes="shoes03", height=0.5),
]


def by_bones(points, weights, matrices):
    """Moved by 4x4 matrices."""
    return tailor.moved(points, np.einsum("vb,bij->vij", weights, matrices[: weights.shape[1], :3]))


def nearest_weights(points, source, weights, many=3):
    tree = KDTree(len(source))
    for i, p in enumerate(source):
        tree.insert(Vector(p), i)
    tree.balance()
    out = np.zeros((len(points), weights.shape[1]))
    for i, p in enumerate(points):
        for _, k, d in tree.find_n(Vector(p), many):
            out[i] += weights[k] / (d + 1e-5)
    return out / out.sum(axis=1, keepdims=True)


def ready(part):
    """A part that's as it's to be, as crowd.joined wants one."""
    p = part["points"]
    normals = np.zeros_like(p)
    for f, _ in part["triangles"]:
        normals[list(f)] += np.cross(p[f[1]] - p[f[0]], p[f[2]] - p[f[0]])
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9)
    return {**crowd.finished(part), "normals": normals}


def finger(hand, moved, wrist, knuckle, gloved):
    """The left hand's middle finger held out straight, shrunk into the fist:
    a part for each level, coloured as the skin or glove over its knuckle."""
    base = moved[:3] @ np.array([*knuckle, 1.0])
    along = moved[:3, :3] @ (knuckle - wrist)
    along /= np.linalg.norm(along)
    across = np.cross(along, [0.0, 1.0, 0.0] if abs(along[1]) < 0.9 else [1.0, 0.0, 0.0])
    across /= np.linalg.norm(across)
    other = np.cross(along, across)
    near = {c for t, _ in hand["triangles"] for c in t}
    nearest = min(near, key=lambda c: np.linalg.norm(hand["points"][c] - base))
    place = next(np.array(uv[t.index(nearest)]) for t, uv in hand["triangles"] if nearest in t)
    thick = 1.15 if gloved else 1.0
    levels = []
    for sides in (8, 6, 4):
        turns = np.linspace(0, math.tau, sides, endpoint=False)
        rows, uvs = [], []
        for far, radius in ((-0.012, 0.012), (0.03, 0.0115), (0.036, 0.012), (0.062, 0.0105), (0.082, 0.0095), (0.09, 0.006), (0.092, 0.0005)):
            ring = np.cos(turns)[:, None] * across + np.sin(turns)[:, None] * other
            rows.append(base + (along * far + ring * radius * thick) * driver_poses.FINGER_HIDDEN)
            uvs.append(place + np.stack([np.cos(turns) * 0.004, np.full(sides, far * 0.08)], axis=1))
        made = driver_gear.part_of(rows, uvs)
        q = made["points"]
        f = made["triangles"][0][0]
        if np.cross(q[f[1]] - q[f[0]], q[f[2]] - q[f[0]]) @ (q[f[0]] - rows[0].mean(axis=0)) < 0:
            made["triangles"] = [(t[::-1], uv[::-1]) for t, uv in made["triangles"]]
        weights = np.zeros((len(q), driver_poses.STAYS + 1))
        weights[:, driver_poses.FINGER] = 1.0
        levels.append(ready({"points": q, "triangles": made["triangles"], "weights": weights, "rect": HANDS}))
    return {"rect": HANDS, "levels": levels, "triangles": levels[0]["triangles"], "points": levels[0]["points"], "weights": levels[0]["weights"]}


def dress(wearer, figure, own, one, size, number, out, pictures):
    """Top and bottom as they come to lie in the seat: parts, already posed."""
    end = driver_poses.drive(figure, size=size)
    steps = []
    for k in range(tailor.STEPS):
        steps.append(np.array(figure.skins(figure.part_way(end, k / (tailor.STEPS - 1)))))
    clothes = tailor.dress(wearer, one["top"], one["bottom"], steps)
    pairs, lows = [], {}
    for kind, rect in (("bottom", LOWER), ("top", CLOTHES)):
        high, w, box = clothes[kind]
        crowd.into_sheet(high.data, crowd.RECTS[rect])
        low = high.copy()
        low.data = high.data.copy()
        bpy.context.collection.objects.link(low)
        crowd.fewer(low, DETAIL[rect][0])
        fine = high.modifiers.new("round", "SUBSURF")
        fine.levels = fine.render_levels = 1
        pairs.append((high, low))
        lows[rect] = (low, high, w, box)
        pictures[rect] = {"kind": one[kind], "box": box}
    tailor.bake(pairs, out / f"driver_{number}")
    parts = []
    for rect, (low, high, w, box) in lows.items():
        source, share = crowd.by_place(high.data, low.data)
        mine = np.einsum("vk,vkb->vb", share, w[source])
        lies, whole = tailor.to_game(tailor.positions(low.data)), tailor.to_game(tailor.positions(high.data))
        mesh = low.data
        mesh.calc_loop_triangles()
        uv = mesh.uv_layers.active.data
        part = {"points": lies, "weights": mine, "rect": rect, "placed": True, "rises": np.zeros_like(lies),
                "triangles": [(tuple(t.vertices), [tuple(uv[l].uv) for l in t.loops]) for t in mesh.loop_triangles]}
        crowd.add_edges(part, high.data, whole, w, np.zeros_like(whole))
        del part["rises"]
        parts.append(part)
        if rect == CLOTHES:
            # Collars are made on somebody standing.
            stood, collars = crowd.stand_up(whole, w, steps[-1]), []
            crowd.finish_neck(collars, high.data, stood, wearer, one, pictures, None)
            for c in collars:
                c["points"] = tailor.moved(c["points"], tailor.shifts(c["weights"], steps[-1]))
                parts.append(c)
    return parts, size


def build(root, out, number, one):
    ways = random.Random(number + 500)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    addon_utils.enable("bl_ext.user_default.mpfb", default_set=True)
    body = crowd.HumanService.create_human(macro_detail_dict=one["macro"])
    crowd.own_face(body, one, ways)
    rig = crowd.HumanService.add_builtin_rig(body, "game_engine")
    groups = {g.name: g.index for g in body.vertex_groups}
    tights = {v.index for v in body.data.vertices if any(g.group == groups["helper-tights"] and g.weight > 0.5 for g in v.groups)}
    bones = {b.name: b for b in rig.data.bones}
    where = lambda n, end="head_local": Vector(crowd.to_game(rig.matrix_world @ getattr(bones[n], end)))
    joints = [np.array(where(n)) for n in BONES]
    pictures, pieces = {BODY: {"albedo": crowd.texture_of(root / one["skin"])}}, []

    def wear(path, kind, rect):
        thing = crowd.HumanService.add_mhclo_asset(str(path), body, asset_type=kind, subdiv_levels=0, material_type="MAKESKIN")
        for modifier in list(thing.modifiers):
            if modifier.type in ("SUBSURF", "ARMATURE"):
                thing.modifiers.remove(modifier)
        pictures[rect] = {"albedo": crowd.texture_of(path.parent)}
        pieces.append((thing, rect))

    wear(crowd.asset(root, one["shoes"], "clothes"), "Clothes", SHOES)
    wear(crowd.asset(root, "low-poly", "eyes"), "Eyes", EYES)
    if one.get("glasses"):
        wear(crowd.asset(root, "glasses01/clothes/spamrakuen_sagerfrogs_glasses_0%d" % one["glasses"], "clothes"), "Clothes", GLASSES)
    pictures[EYES] = {"albedo": str(root / ("sys/eyes/materials/%s_eye.png" % ("blue" if number == 2 else "brown")))}
    brows = crowd.brow_shapes(root, body, ways)
    every, weights = crowd.shaped(body), crowd.weights_of(body, body.data.vertices)
    used = sorted(tights)
    place = {c: i for i, c in enumerate(used)}
    shell = {"points": every[used], "weights": weights[used], "faces": [[place[v] for v in f.vertices] for f in body.data.polygons if all(v in tights for v in f.vertices)]}
    for modifier in list(body.modifiers):
        if modifier.type in ("SUBSURF", "ARMATURE"):
            body.modifiers.remove(modifier)
    skin = crowd.take(body, BODY, rig, grip=2.35)
    parts = [crowd.take(thing, rect) for thing, rect in pieces]
    palms = {tag: crowd.palm_of(where, tag) for tag in ("_l", "_r")}
    ends = []
    for i, name in enumerate(BONES):
        children = [k for k, p in enumerate(crowd_poses.PARENT) if p == i and BONES[k][-2:] == name[-2:]]
        ends.append(joints[children[0]] if children and name not in ("head", "pelvis") else np.array(where(name, "tail_local")))
    figure = crowd_poses.Body(joints, ends, palms)

    # --- The head and what's on it, as it was modelled
    within = lambda uv, box: all(box[0] <= u <= box[2] and box[1] <= v <= box[3] for u, v in uv)
    head_bone = BONES.index("head")
    wearer = tailor.Wearer(shell, joints)
    covered = crowd.under_cloth(skin["points"], skin["weights"], wearer, one)
    for side in tailor.ARMS:
        # You can look up a sleeve that's held out to a wheel.
        start, way = wearer.sleeve(side)
        mine = skin["weights"][:, tailor.ARMS[side]].sum(axis=1) >= 0.5
        covered &= ~(mine & (((skin["points"] - start) @ way) / (way @ way) > 0.8))
    shown = [(t, uv) for t, uv in skin["triangles"] if not all(covered[c] for c in t)
             and not (skin["weights"][t[0]][head_bone] > 0.2 and any(within(uv, box) for box in crowd.INSIDES))]
    faces = {HEAD: [], HANDS: [], BODY: []}
    for t, uv in shown:
        faces[HEAD if within(uv, crowd.HEAD_SKIN) else HANDS if within(uv, crowd.HANDS_SKIN) else BODY].append((t, uv))
    head_points = skin["points"][np.unique([c for t, _ in faces[HEAD] for c in t if skin["weights"][c][head_bone] > 0.5])]
    top = head_points[:, 1].max()
    skull = head_points[head_points[:, 1] > top - 0.13]
    low, high = skull.min(axis=0), skull.max(axis=0)
    eye_points = next(p for p in parts if p["rect"] == EYES)["points"]
    eyes = np.array([0.0, eye_points[:, 1].mean(), eye_points[:, 2].min()])
    jaw = head_points[(np.abs(head_points[:, 0]) < 0.02) & (head_points[:, 1] < eyes[1] - 0.085) & (head_points[:, 2] < eyes[2] + 0.04)]
    chin = (float(jaw[:, 1].min()), float(jaw[:, 2].min()))
    full = one["helmet"] == "full"
    helmet = driver_gear.Shell(low, high, eyes, chin, full)
    worn = helmet.parts()
    gear = [(SHELL, worn["shell"]), (LINING, worn["lining"]), (TRIM, worn["trim"])]
    solid = BVHTree.FromPolygons([Vector(p) for p in skin["points"]], [t for t, _ in faces[HEAD]])
    if one["eyewear"] == "visor":
        glass, frame = helmet.visor()
        gear += [(LENS, glass), (FRAME, frame)]
    elif one["eyewear"] in ("goggles", "lifted"):
        lifted = one["eyewear"] == "lifted"
        made = driver_gear.goggles(eyes, solid, 0.085, helmet if lifted else None)
        level = eyes[1] + (0.07 if lifted else 0.0)
        strap = helmet.strap(level, drop=-0.03 if lifted else 0.006)
        strap["triangles"] = [(f, [(0.02 + 0.96 * u, 0.3 * v) for u, v in uv]) for f, uv in strap["triangles"]]
        gear += [(FRAME, made["frame"]), (LENS, made["lens"]), (WEBBING, strap)]
    for rect, made in gear:
        parts.append({**made, "rect": rect, "weights": crowd.all_on("head", len(made["points"]))[:, : len(BONES)]})
    # Nothing of the head under the shell, or it might come through.
    inside = lambda c: helmet.opening(helmet.surface((skin["points"][c] - helmet.middle)[None]))[0] > 0.022 and skin["points"][c][1] > helmet.rim + 0.02
    hidden = {c for t, _ in faces[HEAD] for c in t if inside(c)}
    faces[HEAD] = [] if one["eyewear"] == "visor" else [(t, uv) for t, uv in faces[HEAD] if not all(c in hidden for c in t)]
    if one["eyewear"] == "visor":
        parts = [p for p in parts if p["rect"] != EYES]
        faces[HEAD] = [(t, uv) for t, uv in shown if within(uv, crowd.HEAD_SKIN) and all(skin["points"][c][1] < chin[0] + 0.01 for c in t)]
    for rect, box in ((HEAD, crowd.HEAD_SKIN), (HANDS, crowd.HANDS_SKIN), (BODY, None)):
        part = {"points": skin["points"], "weights": skin["weights"], "rect": rect, "triangles": faces[rect]}
        if box:
            lo, hi = np.array(box[:2]), np.array(box[2:])
            part["triangles"] = [(t, [tuple((np.array(u) - lo) / (hi - lo)) for u in uv]) for t, uv in faces[rect]]
            pictures[rect] = {"albedo": pictures[BODY]["albedo"], "crop": box}
        if faces[rect]:
            parts.append(part)

    # --- Into the seat, no taller than the lowest roof lets them be
    size = 1.0
    for _ in range(4):
        built, rows = driver_poses.motions(figure, size, where("middle_01_l"))
        crown = by_bones(worn["shell"]["points"], crowd.all_on("head", len(worn["shell"]["points"]))[:, : len(BONES)], built)[:, 1].max()
        size *= min(1.0, TALLEST / crown)
    for part in parts:
        part["weights"] = part["weights"][:, : len(BONES)]
        part["points"] = by_bones(part["points"], part["weights"], built)
    clothes, _ = dress(wearer, figure, None, one, size, number, out, pictures)
    for part in clothes:
        part["points"] = part["points"] * size
        part["weights"] = part["weights"][:, : len(BONES)]
        parts.append(part)

    # --- The finger, tucked in the fist until it's raised
    hand = next(p for p in parts if p["rect"] == HANDS)
    parts.append(finger(hand, built[driver_poses.FINGER], np.array(where("hand_l")), np.array(where("middle_01_l")), one["gloves"]))

    # --- Harness, over the clothes
    covers = [p for p in parts if p["rect"] in (CLOTHES, LOWER) and not p.get("collar")]
    cloth, cloth_weights = driver_gear.together(covers), np.concatenate([p["weights"] for p in covers])
    arms = cloth_weights[:, tailor.ARMS[-1][:2] + tailor.ARMS[1][:2]].sum(axis=1)
    torso = [t for t, _ in cloth["triangles"] if all(arms[c] < 0.6 for c in t)]
    at = lambda n: built[BONES.index(n)][:3, :3] @ joints[BONES.index(n)] + built[BONES.index(n)][:3, 3]
    straps = driver_gear.harness(cloth["points"], torso, float(at("upperarm_l")[1]) + 0.045, 0.05)
    firm, firm_weights = cloth["points"][arms < 0.5], cloth_weights[arms < 0.5]

    def strapped(points, fixed):
        """Weights for the harness: off the cloth under it, by no more than
        three bones, so there's room for the fourth that stays with the car."""
        w = nearest_weights(points, firm, firm_weights)
        # Straps don't turn with the head.
        for bone in ("neck_01", "head"):
            w[:, BONES.index("spine_03")] += w[:, BONES.index(bone)]
            w[:, BONES.index(bone)] = 0.0
        np.put_along_axis(w, np.argsort(-w, axis=1)[:, 3:], 0.0, axis=1)
        w /= w.sum(axis=1, keepdims=True)
        return np.concatenate([w * (1 - fixed[:, None]), np.zeros((len(w), 1)), fixed[:, None]], axis=1)

    # The webbing is made for every level as it is: thinned, its ends came to
    # points.
    levels_of = []
    for made in straps["webbing"]:
        levels_of.append(ready({"points": made["points"], "weights": strapped(made["root"], made["fixed"]), "rect": WEBBING,
                                "triangles": [(f, [(u, 0.34 + (v * 0.5) % 0.6) for u, v in uv]) for f, uv in made["triangles"]]}))
    parts.append({"rect": WEBBING, "levels": levels_of, "triangles": levels_of[0]["triangles"], "points": levels_of[0]["points"], "weights": levels_of[0]["weights"]})
    made = straps["buckle"]
    w = strapped(made["points"], made["fixed"])
    w[:] = w.mean(axis=0)
    parts.append({"points": made["points"], "triangles": made["triangles"], "weights": w, "rect": BUCKLE})
    for part in parts:
        if part["weights"].shape[1] == len(BONES):
            part["weights"] = np.pad(part["weights"], ((0, 0), (0, 2)))

    # --- Hair: what shows under the helmet
    hair = [[], [], []]
    grows = crowd.hair_places(root)
    np.savez(out / "hair_places.npz", **grows)
    bones_at = dict(zip(BONES, joints))
    middle = (np.array([0.0, top - 0.1, (low[2] + high[2]) / 2]), np.array([(high[0] - low[0]) / 2, 0.1, (high[2] - low[2]) / 2]))
    skin_faces = [(t, uv) for t, uv in skin["triangles"] if within(uv, crowd.HEAD_SKIN) and skin["weights"][t[0]][head_bone] + skin["weights"][t[0]][BONES.index("neck_01")] > 0.5]
    trunk = crowd_trunk(skin, covered, wearer)
    for style, region in ((one.get("hair") if one["hair"] in ("mullet", "long") else None, "scalp"), (one.get("beard"), "lip" if one.get("beard") == "moustache" else "jaw")):
        if not style or full:
            continue
        grower = crowd_hair.Head(skin["points"], skin_faces, crowd.looker(grows[region]), middle)
        for level in range(3):
            count = {"scalp": LONGER_HAIR, "jaw": BEARD, "lip": (60, 26, 8)}[region][level]
            segments = (5, 3, 1)[level] if region == "scalp" else (3, 2, 1)[level]
            made = crowd_hair.grow(grower, style, np.random.default_rng(number * 7 + len(style)), count, segments, trunk, bones_at)
            if region == "scalp":
                # Only what comes out below the helmet, and behind: in front
                # it's tucked in.
                points, each = made["points"], 2 * (segments + 1)
                behind = points[::each, 2] > middle[0][2] + 0.01
                made["triangles"] = [(t, uv) for t, uv in made["triangles"] if behind[t[0] // each] and min(points[c][1] for c in t) < helmet.rim + 0.03]
                below = np.clip((helmet.rim + 0.03 - made["points"][:, 1]) / 0.05, 0, 1)
                made["points"][:, 2] -= (1 - below) * 0.015
            w = made["weights"]
            matrix = np.einsum("vb,bij->vij", w, built[: len(BONES), :3])
            normals = np.einsum("vij,vj->vi", matrix[:, :, :3], made["normals"])
            hair[level].append({"points": tailor.moved(made["points"], matrix), "normals": normals / np.linalg.norm(normals, axis=1, keepdims=True), "weights": np.pad(w, ((0, 0), (0, 2))),
                                "triangles": made["triangles"], "rect": HAIR})
    pictures[HAIR] = {"locks": True}
    for rect, _ in gear:
        pictures.setdefault(rect, {"gear": True})
    pictures[WEBBING], pictures[BUCKLE] = {"gear": True}, {"gear": True}

    levels, kinds = [], []
    for level in range(3):
        pile = []
        for part in parts:
            if "levels" in part:
                pile.append(part["levels"][level])
            elif DETAIL[part["rect"]][level] and part["triangles"]:
                made = crowd.thinned({k: v for k, v in part.items() if k in ("points", "weights", "triangles", "rect", "placed", "collar")}, DETAIL[part["rect"]][level])
                pile.append({**made, "rect": part["rect"]})
        pile += [crowd.finished(h) for h in hair[level]]
        levels.append(crowd.joined(pile))
        kinds.append(kinds_of(pile))
    shades = light_on(levels)
    write(out / f"driver_{number}.glb", levels, kinds, shades)
    info = {"rects": {str(k): crowd.RECTS[k] for k in pictures}, "pictures": {str(k): v for k, v in pictures.items()}, **{k: one.get(k) for k in ("tone", "cloth", "lower", "beard", "hair", "gloves", "helmet", "eyewear")},
            "brows": brows, "woman": one["macro"]["gender"] < 0.5, "seed": number, "neck": [float(x) for x in joints[BONES.index("neck_01")]], "waist": float(joints[BONES.index("thigh_l")][1]),
            "pivot": [float(x) for x in at("neck_01")],
            "sleeve": [float(x) for n in ("upperarm_r", "hand_r") for x in joints[BONES.index(n)][:2]], "bones": rows.shape[1], "rows": rows.shape[0],
            "matrices": base64.b64encode(gzip.compress(rows.astype("<f2").tobytes(), 9)).decode()}
    (out / f"driver_{number}.json").write_text(json.dumps(info))
    box = levels[0][0]
    print("PERSON", number, [len(l[6]) for l in levels], [len(l[0]) for l in levels], "size %.3f" % size, "from", box.min(axis=0).round(2), "to", box.max(axis=0).round(2), flush=True)


def crowd_trunk(skin, covered, wearer):
    """What hair lies on: skin, and the shell clothes were cut from, a little out."""
    shell = bpy.data.meshes.new("shell")
    shell.from_pydata(tailor.to_blender(wearer.points).tolist(), [], [list(f) for f in wearer.faces])
    out = wearer.points + tailor.to_game(tailor.normals(shell)) * 0.02
    first = len(skin["points"])
    return (np.concatenate([skin["points"], out]), [t for t, _ in skin["triangles"] if not all(covered[c] for c in t)] + [tuple(c + first for c in f) for f in wearer.faces])


def kinds_of(pile):
    """What every corner of joined(pile) is."""
    out = []
    for part in pile:
        corners = {(c, round(u, 5), round(v, 5)) for t, uv in part["triangles"] for c, (u, v) in zip(t, uv)}
        out += [KINDS[part["rect"]]] * len(corners)
    return np.array(out, dtype=float)


def light_on(levels):
    """How much light gets to every corner, 0-1: in at the windows, little from
    the roof and less from the floor, past the seat and their own arms."""
    rays = crowd.sphere_of_rays(128)
    glow = np.interp(rays[:, 1], [-1.0, -0.35, 0.0, 0.3, 0.6, 1.0], [0.12, 0.3, 0.85, 1.0, 0.7, 0.4]) * np.where(rays[:, 2] > 0.5, 0.7, 1.0)
    p, n, tri = levels[1][0], levels[1][1], levels[1][6]
    corners, faces = [Vector(q) for q in p], [tuple(int(c) for c in t) for t in tri]
    for low, high in (((-0.21, -0.14, 0.17), (0.21, 0.6, 0.3)), ((-0.25, -0.2, -0.35), (0.25, -0.1, 0.3))):
        q, f = crowd.box_faces(low, high)
        faces += [tuple(k + len(corners) for k in g) for g in f]
        corners += [Vector(v) for v in q]
    tree = BVHTree.FromPolygons(corners, faces)
    found = np.zeros(len(p))
    for v in range(len(p)):
        cos, start, got, total = rays @ n[v], Vector(p[v] + n[v] * 0.006), 0.0, 0.0
        for r in np.nonzero(cos > 0.08)[0]:
            total += cos[r]
            got += cos[r] * glow[r] * (0.12 if tree.ray_cast(start, Vector(rays[r]), 1.0)[0] is not None else 1.0)
        found[v] = got / max(total, 1e-5)
    near = KDTree(len(p))
    for i, q in enumerate(p):
        near.insert(Vector(q), i)
    near.balance()
    out = []
    for level, (q, m, *_) in enumerate(levels):
        made = np.zeros(len(q))
        for v in range(len(q)):
            shares = [(found[i], max(0.02, float(m[v] @ n[i])) ** 2 / (d + 0.003)) for _, i, d in near.find_n(Vector(q[v]), 8)]
            made[v] = sum(a * b for a, b in shares) / sum(b for _, b in shares)
        out.append(found if level == 1 else made)
    return out


def write(path, levels, kinds, shades):
    parts = {}
    for level, (p, n, uv, _, b, share, tri, _) in enumerate(levels):
        packed = np.stack([(b[:, 0] + 32 * b[:, 1] + 0.5) / 1024.0, (b[:, 2] + 32 * b[:, 3] + 0.5) / 1024.0], axis=1)
        parts["lod%d" % level] = (p, n, share, uv, tri, packed, np.stack([shades[level], kinds[level]], axis=1))
    glb.write_glb(path, parts, "Demolition Hill build-drivers.py")


if __name__ == "__main__":
    given = sys.argv[sys.argv.index("--") + 1:]
    packs, work = pathlib.Path(given[0]), pathlib.Path(given[1])
    work.mkdir(parents=True, exist_ok=True)
    for n in [int(g) for g in given[2:]] or range(len(CAST)):
        build(packs, work, n, CAST[n])
