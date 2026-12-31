# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds the photoreal trial's crowd with MPFB (MakeHuman for Blender).

Usage: blender -b -P build-crowd.py -- <folder of unpacked CC0 asset packs> <work folder> [numbers...]

Needs the MPFB extension installed. For each of CAST it makes a person, puts
clothes and hair on them, and writes to the work folder:
  person_N.glb   near, mid and far meshes on one shared texture layout. UV2
                 packs four bone numbers, COLOR their weights.
  person_N.json  which pictures go where in that texture, for paint-crowd.py,
                 and the motions as 3x4 matrices.
Everything is in the game's axes: Y up, facing -Z, the seat at the origin.
"""
import base64
import json
import math
import pathlib
import sys

import addon_utils
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import drape  # noqa: E402

addon_utils.enable("bl_ext.user_default.mpfb", default_set=True)
from bl_ext.user_default.mpfb.services.humanservice import HumanService  # noqa: E402

# Rectangles in the texture, as fractions: x, y (from the top), width, height.
HEAD, BODY, CLOTHES, LOWER, SHOES, HAIR, EYES, BROWS, HAT, BEARD, HANDS = range(11)
RECTS = {
    CLOTHES: (0.0, 0.0, 0.5, 0.5), HEAD: (0.5, 0.0, 0.25, 0.5), BODY: (0.75, 0.0, 0.25, 0.25), LOWER: (0.0, 0.5, 0.25, 0.25), SHOES: (0.25, 0.5, 0.25, 0.25),
    HAIR: (0.5, 0.5, 0.5, 0.5), EYES: (0.75, 0.25, 0.125, 0.125), BROWS: (0.875, 0.25, 0.125, 0.125), BEARD: (0.75, 0.375, 0.125, 0.125),
    HAT: (0.875, 0.375, 0.125, 0.125), HANDS: (0.0, 0.75, 0.5, 0.25),
}
# Where MakeHuman's skins have the head and hands, and the insides nobody will see:
# u and v from, u and v to.
HEAD_SKIN = (0.632, 0.142, 1.0, 0.826)
HANDS_SKIN = (0.355, 0.004, 0.765, 0.205)
INSIDES = [(0.75, 0.0, 0.93, 0.142), (0.0, 0.54, 0.158, 0.64), (0.25, 0.16, 0.44, 0.365)]
SYS = "sys/clothes/"
WHITE, BLACK, ASIAN = {"caucasian": 1.0, "african": 0.0, "asian": 0.0}, {"caucasian": 0.0, "african": 1.0, "asian": 0.0}, {"caucasian": 0.0, "african": 0.0, "asian": 1.0}


def person(gender, age, weight, muscle, height, race, skin, clothes, hair, **more):
    return {"macro": {"gender": gender, "age": age, "muscle": muscle, "weight": weight, "proportions": 0.55, "height": height,
                      "cupsize": 0.5, "firmness": 0.5, "race": race}, "skin": skin, "clothes": clothes, "hair": hair, **more}


# MakeHuman's ages: 0.5 is 25 years, 1.0 is 90.
CAST = [
    person(1.0, 0.55, 0.55, 0.6, 0.55, WHITE, "sys/skins/young_caucasian_male", ["male_casualsuit04"], "short02", idle="knees"),
    person(1.0, 0.68, 0.92, 0.5, 0.6, WHITE, "skins02/skins/jartur69_middleage_slavic_male_with_genitals_and_beard", ["male_casualsuit06"], "short04", hat="cap", idle="lap", tone=[0.3, 0.2, 0.13]),
    person(0.0, 0.52, 0.5, 0.45, 0.55, WHITE, "sys/skins/young_caucasian_female", ["female_casualsuit01"], "long01", idle="lap"),
    person(0.0, 0.64, 0.66, 0.45, 0.5, WHITE, "sys/skins/middleage_caucasian_female", ["female_casualsuit02"], "ponytail01", idle="cup"),
    person(1.0, 0.78, 0.6, 0.5, 0.6, WHITE, "skins02/skins/jartur69_old_slavic_male_with_genitals_and_beard", ["male_casualsuit03"], "short04", hat="cowboy", plaid=[0.32, 0.03, 0.025], idle="knees", tone=[0.55, 0.53, 0.5]),
    person(1.0, 0.52, 0.5, 0.65, 0.62, BLACK, "sys/skins/young_african_male", ["male_casualsuit04"], "afro01", idle="cup"),
    person(0.0, 0.6, 0.62, 0.5, 0.52, BLACK, "sys/skins/middleage_african_female", ["female_casualsuit01"], "braid01", idle="lap"),
    person(1.0, 0.76, 0.72, 0.5, 0.5, WHITE, "sys/skins/old_caucasian_male", ["male_worksuit01"], "short04", hat="cap", idle="lap", tone=[0.66, 0.64, 0.61]),
    person(1.0, 0.56, 0.5, 0.5, 0.5, ASIAN, "sys/skins/young_asian_male", ["male_casualsuit02"], "short01", idle="knees"),
    person(0.0, 0.8, 0.62, 0.4, 0.45, WHITE, "sys/skins/old_caucasian_female", ["shirts01/clothes/toigo_fisherman_sweater", "pants01/clothes/toigo_wool_pants"], "bob02", idle="lap"),
    person(1.0, 0.66, 0.68, 0.6, 0.65, WHITE, "sys/skins/middleage_caucasian_male", ["male_casualsuit05"], "short02", idle="cup"),
    person(0.0, 0.55, 0.45, 0.45, 0.45, ASIAN, "sys/skins/young_asian_female", ["female_casualsuit01"], "bob01", idle="knees"),
    person(1.0, 0.7, 0.97, 0.45, 0.55, WHITE, "sys/skins/middleage_caucasian_male", ["male_casualsuit03"], "short04", hat="cap", plaid=[0.05, 0.1, 0.24], idle="cup", tone=[0.38, 0.22, 0.12]),
    person(0.0, 0.52, 0.52, 0.5, 0.5, WHITE, "skins01/skins/toigo_light_skin_female_freckles", ["female_casualsuit02"], "ponytail01", hat="cap", idle="knees"),
]

BONES = ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "head", "clavicle_l", "upperarm_l", "lowerarm_l", "hand_l",
         "clavicle_r", "upperarm_r", "lowerarm_r", "hand_r", "thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r"]
PARENT = [-1, 0, 1, 2, 3, 4, 3, 6, 7, 8, 3, 10, 11, 12, 0, 14, 15, 0, 17, 18]
FRAMES = 32
CLIPS = ["sit", "sit_clap", "stand", "stand_cheer", "stand_clap", "sit_back", "sit_talk", "stand_hips"]
SEAT_TO_FLOOR = 0.46
# Triangles for each part near, a little way off and far away.
DETAIL = {HEAD: (1900, 560, 150), BODY: (900, 260, 90), CLOTHES: (2700, 800, 230), LOWER: (900, 280, 90), SHOES: (420, 130, 40),
          HAIR: (1100, 420, 110), EYES: (120, 40, 0), BROWS: (60, 30, 0), HAT: (700, 220, 70), BEARD: (96, 48, 20), HANDS: (1100, 260, 60)}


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


# --- Motions ----------------------------------------------------------------

def between(a, b):
    a, b = Vector(a).normalized(), Vector(b).normalized()
    return a.rotation_difference(b).to_matrix()


def turn(pitch=0.0, yaw=0.0, roll=0.0):
    """Pitch down, yaw to the left, roll, in degrees."""
    return (Matrix.Rotation(math.radians(yaw), 3, "Y") @ Matrix.Rotation(math.radians(-pitch), 3, "X") @ Matrix.Rotation(math.radians(roll), 3, "Z"))


def mirrored(direction, side):
    return Vector((direction[0] * side, direction[1], direction[2]))


def bent_arm(shoulder, wrist, upper, lower, pole):
    """Which way each half of an arm points to put its wrist there, elbow toward `pole`."""
    way = Vector(wrist) - shoulder
    reach = min(way.length, (upper + lower) * 0.995)
    way.normalize()
    aside = Vector(pole) - way * way.dot(Vector(pole))
    aside.normalize()
    along = (upper * upper - lower * lower + reach * reach) / (2 * reach)
    elbow = way * along + aside * math.sqrt(max(upper * upper - along * along, 0.0))
    return elbow, way * reach - elbow


def pose(joints, ends, aims, bends, pelvis, wrists):
    """World matrices: `aims` point a bone somewhere, `bends` turn it from its
    parent and `wrists` go to a place, elbow toward a direction."""
    aims = dict(aims)
    out = []
    for i, name in enumerate(BONES):
        p = PARENT[i]
        if p < 0:
            rotation = bends.get(name, Matrix.Identity(3))
            position = Vector(pelvis)
        else:
            rotation = out[p][0] @ bends.get(name, Matrix.Identity(3))
            position = out[p][1] + out[p][0] @ (Vector(joints[i]) - Vector(joints[p]))
        if name.startswith("upperarm") and name[-2:] in wrists:
            tag = name[-2:]
            place, pole = wrists[tag]
            lower = Vector(joints[i + 1]), Vector(joints[i + 2])
            aims[name], aims["lowerarm" + tag] = bent_arm(position, place, (lower[0] - Vector(joints[i])).length, (lower[1] - lower[0]).length, pole)
        if name in aims:
            rotation = between(rotation @ (Vector(ends[i]) - Vector(joints[i])), aims[name]) @ rotation
        out.append((rotation, position))
    skins = []
    for (rotation, position), joint in zip(out, joints):
        offset = position - rotation @ Vector(joint)
        skins.append([[*rotation[r], offset[r]] for r in range(3)])
    return skins


def motions(joints, ends, idle):
    index = BONES.index
    hip, knee, ankle = (np.array(joints[index(n)]) for n in ("thigh_l", "calf_l", "foot_l"))
    thigh, calf, sole = np.linalg.norm(knee - hip), np.linalg.norm(ankle - knee), ankle[1]
    hip_below = joints[0][1] - hip[1]
    floor = -SEAT_TO_FLOOR
    # Sitting on a bench: hips a hand above it, feet flat on the step.
    seat = 0.105
    drop = math.asin(max(-0.5, min(0.6, (seat - (floor + sole + calf * 0.985)) / thigh)))
    clips = {}
    for clip in CLIPS:
        frames = []
        for f in range(FRAMES):
            t = math.tau * f / FRAMES
            s, c = math.sin(t), math.cos(t)
            aims, bends, wrists = {}, {}, {}
            standing = clip.startswith("stand")
            if standing:
                bounce = 0.035 * abs(math.sin(t * 2.0)) if clip == "stand_cheer" else 0.0
                pelvis = (0.012 * s, floor + sole + thigh * 0.996 + calf * 0.996 + hip_below + bounce, -0.36)
                for side, tag in ((-1, "_l"), (1, "_r")):
                    aims["thigh" + tag] = mirrored((0.07, -1.0, -0.05 - bounce * 2.0), side)
                    aims["calf" + tag] = mirrored((0.03, -1.0, 0.05 + bounce * 2.0), side)
                    aims["foot" + tag] = mirrored((0.16, -0.42 - bounce * 6.0, -0.9), side)
                lean, arch = 2.0, 0.0
            else:
                pelvis = (0.0, seat + hip_below, 0.02)
                spread = 0.3 if idle != "lap" else 0.16
                for side, tag in ((-1, "_l"), (1, "_r")):
                    aims["thigh" + tag] = mirrored((spread, -math.tan(drop) * 1.05, -1.0), side)
                    aims["calf" + tag] = mirrored((0.02, -1.0, 0.1 if side > 0 else -0.04), side)
                    aims["foot" + tag] = mirrored((0.22, -0.42, -0.9), side)
                lean, arch = 7.0, 4.0
            # Where the knees are, for hands to rest by.
            knees = {}
            if not standing:
                for side, tag in ((-1, "_l"), (1, "_r")):
                    way = aims["thigh" + tag].normalized()
                    knees[tag] = Vector((side * abs(hip[0]), seat, 0.02)) + way * thigh
            if clip == "sit_back":
                # Slouched, arms folded, a foot stretched out.
                aims["thigh_l"] = Vector((-0.22, -math.tan(drop) - 0.12, -1.0))
                aims["calf_l"] = Vector((-0.05, -1.0, -0.42))
                aims["foot_l"] = Vector((-0.2, -0.05, -0.95))
                bends["pelvis"] = turn(-11.0)
                bends["spine_01"] = turn(5.0 + 0.4 * s, 0.0, 2.0)
                bends["spine_02"] = turn(7.0 + 0.6 * s, 3.0 + c)
                bends["spine_03"] = turn(6.0 + 0.8 * s, 2.0)
                bends["neck_01"] = turn(2.0, 2.0 * s)
                bends["head"] = turn(-4.0 + math.sin(2 * t), 4.0 * s, 4.0)
                for side, tag in ((-1, "_l"), (1, "_r")):
                    if idle == "cup" and side > 0:
                        aims["upperarm" + tag] = mirrored((0.22, -0.9, -0.35), side)
                        aims["lowerarm" + tag] = mirrored((-0.4, 0.35, -0.8), side)
                        aims["hand" + tag] = mirrored((-0.45, 0.2, -0.85), side)
                        continue
                    aims["upperarm" + tag] = mirrored((0.17, -0.88, -0.4), side)
                    aims["lowerarm" + tag] = mirrored((-0.9, 0.06 + 0.12 * side, -0.36 - 0.08 * side), side)
                    aims["hand" + tag] = mirrored((-0.95, 0.12, -0.05), side)
            elif clip == "sit_talk":
                # Turned to a neighbour, one hand making the point.
                bends["pelvis"] = turn(-2.0, 6.0)
                bends["spine_01"] = turn(5.0, 7.0, 2.0)
                bends["spine_02"] = turn(6.0 + 0.7 * s, 9.0 + 2.0 * c)
                bends["spine_03"] = turn(5.0, 9.0 + 2.0 * s)
                bends["neck_01"] = turn(0.0, 10.0)
                bends["head"] = turn(-2.0 + 3.0 * math.sin(3 * t), 14.0 + 5.0 * s, 5.0 * c)
                root = Vector((-abs(hip[0]), seat, 0.02))
                wrists["_l"] = (root.lerp(knees["_l"], 0.75) + Vector((-0.04, 0.1, 0.0)), (-0.9, -0.2, 0.7))
                aims["hand_l"] = Vector((0.1, -0.35, -0.9))
                aims["upperarm_r"] = Vector((0.24, -0.88, -0.36))
                aims["lowerarm_r"] = Vector((-0.3 + 0.18 * s, 0.3 + 0.2 * math.sin(3 * t), -0.85))
                aims["hand_r"] = Vector((-0.35 + 0.2 * s, 0.45, -0.75))
            elif clip == "stand_hips":
                # Weight on one leg, thumbs in the belt.
                bends["pelvis"] = turn(0.0, 6.0, -4.0)
                bends["spine_01"] = turn(-1.0, 0.0, 4.0)
                bends["spine_02"] = turn(2.0 + 0.5 * c, -3.0 + 1.5 * s, 1.0)
                bends["spine_03"] = turn(2.0 + 0.6 * c, -3.0)
                bends["neck_01"] = turn(3.0, 2.0 * s)
                bends["head"] = turn(2.0, 4.0 * s, 2.0)
                aims["thigh_l"], aims["calf_l"] = Vector((-0.2, -1.0, -0.16)), Vector((-0.1, -1.0, 0.1))
                for side, tag in ((-1, "_l"), (1, "_r")):
                    if idle == "cup" and side > 0:
                        aims["upperarm" + tag] = mirrored((0.2, -0.93, -0.2), side)
                        aims["lowerarm" + tag] = mirrored((-0.3, 0.3 + 0.02 * s, -0.9), side)
                        aims["hand" + tag] = mirrored((-0.35, 0.2, -0.9), side)
                        continue
                    wrists[tag] = (Vector((pelvis[0] + side * 0.2, pelvis[1] + 0.03, pelvis[2] - 0.1)), (side * 0.9, 0.0, 0.5))
                    aims["hand" + tag] = mirrored((-0.5, -0.75, -0.3), side)
            elif clip == "sit":
                forward = {"knees": 27.0, "lap": 6.0, "cup": 9.0}[idle]
                bends["pelvis"] = turn(-6.0 if idle != "knees" else 6.0)
                bends["spine_01"] = turn(forward * 0.35 + 0.5 * s)
                bends["spine_02"] = turn(forward * 0.4 + 0.6 * s, 1.5 * c)
                bends["spine_03"] = turn(forward * 0.35 + 0.8 * s, 1.0 * c)
                bends["neck_01"] = turn(-forward * 0.35 + 3.0, 2.0 * s)
                bends["head"] = turn(-forward * 0.5 + 1.5 * math.sin(2 * t), 4.0 * s, 1.5 * c)
                for side, tag in ((-1, "_l"), (1, "_r")):
                    if idle == "knees":
                        # Forearms on the knees, hands together.
                        wrists[tag] = (Vector((side * 0.055, knees[tag].y + 0.07 + 0.004 * s, knees[tag].z - 0.09)), (side * 0.8, -0.5, 0.2))
                        aims["hand" + tag] = mirrored((-0.75, -0.35, -0.55), side)
                    elif idle == "cup" and side > 0:
                        aims["upperarm" + tag] = mirrored((0.2, -0.93, -0.2), side)
                        aims["lowerarm" + tag] = mirrored((-0.25, 0.22 + 0.02 * s, -0.95), side)
                        aims["hand" + tag] = mirrored((-0.35, 0.05, -0.93), side)
                    else:
                        # Hands flat on the thighs.
                        root = Vector((side * abs(hip[0]), seat, 0.02))
                        wrists[tag] = (root.lerp(knees[tag], 0.6) + Vector((side * 0.02, 0.105, 0.0)), (side * 0.9, -0.2, 0.7))
                        aims["hand" + tag] = mirrored((-0.12, -0.22, -0.95), side)
            elif clip == "stand":
                sway = 1.6 * s
                bends["pelvis"] = turn(0.0, 0.0, sway)
                bends["spine_01"] = turn(1.0, 0.0, -sway)
                bends["spine_02"] = turn(1.0 + 0.5 * c, 1.5 * s)
                bends["spine_03"] = turn(1.0 + 0.6 * c, 1.5 * s)
                bends["neck_01"] = turn(4.0, 2.0 * s)
                bends["head"] = turn(3.0, 3.0 * s, c)
                for side, tag in ((-1, "_l"), (1, "_r")):
                    if idle == "cup" and side > 0:
                        aims["upperarm" + tag] = mirrored((0.18, -0.95, -0.12), side)
                        aims["lowerarm" + tag] = mirrored((-0.3, 0.12 + 0.02 * s, -0.95), side)
                        aims["hand" + tag] = mirrored((-0.35, 0.1, -0.93), side)
                    elif idle == "knees":
                        # Arms folded.
                        aims["upperarm" + tag] = mirrored((0.16, -0.9, -0.36), side)
                        aims["lowerarm" + tag] = mirrored((-0.9, 0.1 + 0.12 * side, -0.32 - 0.08 * side), side)
                        aims["hand" + tag] = mirrored((-0.95, 0.12, -0.05), side)
                    else:
                        aims["upperarm" + tag] = mirrored((0.19, -0.98, 0.03 + 0.02 * s), side)
                        aims["lowerarm" + tag] = mirrored((0.05, -0.97, -0.24), side)
                        aims["hand" + tag] = mirrored((-0.02, -0.97, -0.2), side)
            elif clip.endswith("clap"):
                apart = 0.5 + 0.5 * math.cos(t * 4.0)
                bends["pelvis"] = turn(-4.0 if not standing else 0.0)
                for name, share in (("spine_01", 0.3), ("spine_02", 0.35), ("spine_03", 0.35)):
                    bends[name] = turn((lean + 1.5 * math.cos(t * 4.0)) * share, 3.0 * s * share)
                bends["neck_01"] = turn(-2.0)
                bends["head"] = turn(-3.0 + 2.0 * math.cos(t * 4.0), 4.0 * s)
                for side, tag in ((-1, "_l"), (1, "_r")):
                    chest = pelvis[1] + (joints[BONES.index("spine_03")][1] - joints[0][1])
                    wrists[tag] = (Vector((side * (0.035 + 0.13 * apart), chest + 0.1, pelvis[2] - 0.33)), (side * 0.8, -0.9, 0.0))
                    aims["hand" + tag] = mirrored((-0.12 + 0.2 * apart, 0.72, -0.62), side)
            else:
                # Both arms up and pumping, one a little behind the other.
                bends["pelvis"] = turn(-2.0, 0.0, 2.0 * s)
                bends["spine_01"] = turn(-2.0, 0.0, -2.0 * s)
                bends["spine_02"] = turn(-3.0, 4.0 * s)
                bends["spine_03"] = turn(-3.0, 4.0 * s)
                bends["neck_01"] = turn(-3.0)
                bends["head"] = turn(-6.0 + 4.0 * math.sin(2 * t), 5.0 * s)
                for side, tag in ((-1, "_l"), (1, "_r")):
                    pump = math.sin(t * 2.0 + (0.7 if side > 0 else 0.0))
                    bends["clavicle" + tag] = turn(0.0, 0.0, 14.0 * side)
                    if idle == "cup" and side < 0:
                        aims["upperarm" + tag] = mirrored((0.35, -0.85, -0.3), side)
                        aims["lowerarm" + tag] = mirrored((-0.2, 0.55 + 0.1 * pump, -0.75), side)
                        aims["hand" + tag] = mirrored((-0.2, 0.6, -0.7), side)
                    else:
                        aims["upperarm" + tag] = mirrored((0.52 - 0.08 * pump, 0.72 + 0.16 * pump, -0.38), side)
                        aims["lowerarm" + tag] = mirrored((0.16, 0.95, -0.3 + 0.26 * pump), side)
                        aims["hand" + tag] = mirrored((0.05, 0.97, -0.2 + 0.2 * pump), side)
            frames.append(pose(joints, ends, aims, bends, pelvis, wrists))
        clips[clip] = frames
    return np.array([clips[c] for c in CLIPS], dtype=np.float32)


# --- Building ---------------------------------------------------------------

def asset(root, name, kind):
    folder = root / (name if "/" in name else ("sys/" + kind + "/" + name))
    return next(folder.glob("*.mhclo"))


def texture_of(folder, words=("diff",)):
    pictures = [p for p in sorted(folder.glob("*.png")) if not any(w in p.name.lower() for w in ("normal", "norm", "_ao", "bump", "rough", "height", "spec", "nrm"))]
    named = [p for p in pictures if any(w in p.name.lower() for w in words)]
    return str((named or pictures)[0]) if pictures else ""


def normal_of(folder):
    found = [p for p in sorted(folder.glob("*.png")) if "norm" in p.name.lower()]
    return str(found[0]) if found else ""


def take(thing, rect, rig=None, tight=False):
    """An object as arrays: corners in the game's axes, faces, UVs, weights."""
    bpy.context.view_layer.update()
    evaluated = thing.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.to_mesh()
    mesh.calc_loop_triangles()
    points = to_game([thing.matrix_world @ v.co for v in mesh.vertices])
    if rig is not None:
        curl_fingers(thing, mesh, rig, points, tight)
    weights = np.zeros((len(mesh.vertices), len(BONES)))
    names = {g.index: g.name for g in thing.vertex_groups}
    real = {"pelvis", "Root", *BONES}
    for v in mesh.vertices:
        for g in v.groups:
            name = names.get(g.group, "")
            if name in real or name.startswith(("ball", "thumb", "index", "middle", "ring", "pinky")):
                weights[v.index][bone_number(name)] += g.weight
    layer = mesh.uv_layers.active.data
    triangles = [(tuple(t.vertices), [tuple(layer[l].uv) for l in t.loops]) for t in mesh.loop_triangles]
    evaluated.to_mesh_clear()
    return {"points": points, "weights": weights, "triangles": triangles, "rect": rect}


def curl_fingers(thing, mesh, rig, points, tight):
    """Hands at rest are never flat."""
    groups = {g.index: g.name for g in thing.vertex_groups}
    where = lambda n, end="head_local": Vector(to_game(rig.matrix_world @ getattr(rig.data.bones[n], end)))
    for tag in ("_l", "_r"):
        wrist, knuckle = where("hand" + tag), where("middle_01" + tag)
        across = where("index_01" + tag) - where("pinky_01" + tag)
        palm = (knuckle - wrist).cross(across).normalized()
        if palm.dot(where("thumb_03" + tag, "tail_local") - knuckle) < 0:
            palm = -palm
        turns = {}
        for finger in ("index", "middle", "ring", "pinky", "thumb"):
            carried = Matrix.Identity(4)
            for joint, angle in (("_01", 18), ("_02", 30), ("_03", 20)):
                name = finger + joint + tag
                angle = angle * (1.7 if tight and tag == "_r" else 1.0) * (0.5 if finger == "thumb" else 1.0)
                pivot = where(name)
                axis = (where(name, "tail_local") - pivot).cross(palm).normalized()
                swing = Matrix.Translation(pivot) @ Matrix.Rotation(math.radians(angle), 4, axis) @ Matrix.Translation(-pivot)
                carried = carried @ swing
                turns[name] = carried
        for v in mesh.vertices:
            shares = [(turns[groups[g.group]], g.weight) for g in v.groups if groups.get(g.group) in turns]
            if shares:
                at, total = Vector(points[v.index]), sum(w for _, w in shares)
                moved = sum(((m @ at) * w for m, w in shares), Vector()) + at * max(0.0, 1.0 - total)
                points[v.index] = moved / max(1.0, total)


def cap(points, kind):
    """A baseball cap or a cowboy hat sized to the head it goes on."""
    top = points[:, 1].max()
    skull = points[points[:, 1] > top - 0.13]
    low, high = skull.min(axis=0), skull.max(axis=0)
    middle = (low + high) / 2
    rx, rz = (high[0] - low[0]) / 2 + 0.011, (high[2] - low[2]) / 2 + 0.013
    around = 28
    corners, uvs, faces = [], [], []

    def row(ry, y, u0, v, squash=lambda a: (1.0, 0.0)):
        start = len(corners)
        for k in range(around + 1):
            a = math.tau * k / around
            grow, lift = squash(a)
            corners.append((middle[0] + rx * ry * grow * math.sin(a), y + lift, middle[2] - rz * ry * grow * math.cos(a)))
            uvs.append((k / around, v))
        return start

    brim = top - (0.092 if kind == "cap" else 0.085)
    rows = []
    if kind == "cap":
        crown = [(1.0, 0.0), (1.02, 0.03), (0.985, 0.06), (0.88, 0.085), (0.66, 0.104), (0.35, 0.114), (0.02, 0.117)]
        rows = [row(r, brim + h, 0, 0.45 + 0.5 * i / 6) for i, (r, h) in enumerate(crown)]
    else:
        def crease(a, amount):
            return (1.0, -amount * (0.6 + 0.4 * math.cos(2 * a)))
        wide = lambda a: (1.0, 0.055 * math.sin(a) ** 2 - 0.012 * math.cos(a) ** 2)
        shape = [(1.62, 0.0, wide), (1.58, 0.004, wide), (1.3, -0.004, lambda a: (1.0, 0.014 * math.sin(a) ** 2)), (1.03, 0.0, None), (1.0, 0.03, None), (0.95, 0.09, None),
                 (0.84, 0.125, None), (0.62, 0.128, lambda a: crease(a, 0.012)), (0.3, 0.112, lambda a: crease(a, 0.02)), (0.02, 0.1, None)]
        rows = [row(r, brim + h, 0, 0.05 + 0.9 * i / 9, s or (lambda a: (1.0, 0.0))) for i, (r, h, s) in enumerate(shape)]
    for a, b in zip(rows, rows[1:]):
        for k in range(around):
            faces += [(a + k, a + k + 1, b + k + 1), (a + k, b + k + 1, b + k)]
    if kind == "cap":
        # The visor, curved down at the sides, with an underside.
        for under in (0, 1):
            start = len(corners)
            steps = 12
            for i in range(steps + 1):
                t = i / steps * 2 - 1
                a = t * 1.12
                for out in (0.0, 0.5, 1.0):
                    reach = out * 0.072 * math.sqrt(max(0.0, 1 - (t * 0.97) ** 2)) ** 0.7
                    corners.append((middle[0] + (rx + reach * 0.35) * math.sin(a), brim + 0.008 - 0.004 * under - 0.022 * t * t * (0.4 + out) - 0.012 * out, middle[2] - rz * math.cos(a) - reach))
                    uvs.append((i / steps, 0.02 + 0.36 * out))
            for i in range(steps):
                for j in range(2):
                    a, b = start + i * 3 + j, start + (i + 1) * 3 + j
                    quad = [(a, b, b + 1), (a, b + 1, a + 1)]
                    faces += quad if under else [q[::-1] for q in quad]
    weights = np.zeros((len(corners), len(BONES)))
    weights[:, BONES.index("head")] = 1.0
    return {"points": np.array(corners), "weights": weights, "triangles": [(f, [uvs[c] for c in f]) for f in faces], "rect": HAT}, brim


def cup(hand, palm_out):
    """A paper cup for whoever holds one."""
    corners, uvs, faces = [], [], []
    around = 12
    for r, h, v in ((0.0, 0.0, 0.1), (0.029, 0.0, 0.1), (0.041, 0.115, 0.9), (0.037, 0.113, 0.95), (0.0, 0.098, 0.99)):
        for k in range(around + 1):
            a = math.tau * k / around
            corners.append((r * math.sin(a), h, r * math.cos(a)))
            uvs.append((k / around, v))
    for i in range(4):
        for k in range(around):
            a, b = i * (around + 1) + k, (i + 1) * (around + 1) + k
            faces += [(a, a + 1, b + 1), (a, b + 1, b)]
    return np.array(corners), uvs, faces


def build(root, out, number, one):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    addon_utils.enable("bl_ext.user_default.mpfb", default_set=True)
    body = HumanService.create_human(macro_detail_dict=one["macro"])
    rig = HumanService.add_builtin_rig(body, "game_engine")
    pictures = {}
    skin = root / one["skin"]
    pictures[BODY] = {"albedo": texture_of(skin)}
    pieces = []

    def wear(path, kind, rect):
        thing = HumanService.add_mhclo_asset(str(path), body, asset_type=kind, subdiv_levels=0, material_type="MAKESKIN")
        for modifier in list(thing.modifiers):
            if modifier.type == "SUBSURF":
                thing.modifiers.remove(modifier)
        pictures[rect] = {"albedo": texture_of(path.parent), "normal": normal_of(path.parent)}
        pieces.append((thing, rect))
        return thing

    for i, name in enumerate(one["clothes"]):
        wear(asset(root, name, "clothes"), "Clothes", CLOTHES if i == 0 else LOWER)
    wear(asset(root, one.get("shoes", "shoes04" if number % 3 else "shoes01"), "clothes"), "Clothes", SHOES)
    wear(asset(root, one["hair"], "hair"), "Hair", HAIR)
    wear(asset(root, "low-poly", "eyes"), "Eyes", EYES)
    shades = ["brown", "blue", "green", "brownlight", "grey"]
    eye = next(iter(sorted((root / "sys/eyes/materials").glob("%s_eye.png" % (shades[0] if one["macro"]["race"] is not WHITE else shades[number % 5])))), None)
    if eye is not None:
        pictures[EYES] = {"albedo": str(eye)}
    wear(asset(root, "eyebrow%03d" % (1 + number % 9), "eyebrows"), "Eyebrows", BROWS)
    for modifier in list(body.modifiers):
        if modifier.type in ("SUBSURF", "ARMATURE"):
            body.modifiers.remove(modifier)
    for thing, _ in pieces:
        for modifier in list(thing.modifiers):
            if modifier.type == "ARMATURE":
                thing.modifiers.remove(modifier)

    parts = [take(body, BODY, rig, one["idle"] == "cup")] + [take(thing, rect) for thing, rect in pieces]
    # The head's skin gets a patch of its own, twice as fine as the rest.
    skin_part = parts[0]
    def within(uv, box):
        return all(box[0] <= u <= box[2] and box[1] <= v <= box[3] for u, v in uv)

    low, high = np.array(HEAD_SKIN[:2]), np.array(HEAD_SKIN[2:])
    face = [(t, uv) for t, uv in skin_part["triangles"] if within(uv, HEAD_SKIN)]
    rest = [(t, uv) for t, uv in skin_part["triangles"] if not within(uv, HEAD_SKIN)
            and not (skin_part["weights"][t[0]][BONES.index("head")] > 0.2 and any(within(uv, box) for box in INSIDES))]
    pictures[HEAD] = {"albedo": pictures[BODY]["albedo"], "crop": HEAD_SKIN}
    skin_part["triangles"] = rest
    if len(one["clothes"]) > 1:
        # Clothes that don't say what they cover: no skin under them to poke
        # through, and the top worn over the trousers.
        shown = [BONES.index(b) for b in ("hand_l", "hand_r", "neck_01", "head", "foot_l", "foot_r")]
        skin_part["triangles"] = [(t, uv) for t, uv in rest if any(skin_part["weights"][c][shown].sum() > 0.3 for c in t)]
        loosen(parts[1], 0.012)
    parts.append({"points": skin_part["points"], "weights": skin_part["weights"], "rect": HEAD,
                  "triangles": [(t, [tuple((np.array(u) - low) / (high - low)) for u in uv]) for t, uv in face]})

    # And so do the hands, or a finger would be three dots wide.
    low, high = np.array(HANDS_SKIN[:2]), np.array(HANDS_SKIN[2:])
    hands = [(t, uv) for t, uv in skin_part["triangles"] if within(uv, HANDS_SKIN)]
    skin_part["triangles"] = [(t, uv) for t, uv in skin_part["triangles"] if not within(uv, HANDS_SKIN)]
    pictures[HANDS] = {"albedo": pictures[BODY]["albedo"], "crop": HANDS_SKIN}
    parts.append({"points": skin_part["points"], "weights": skin_part["weights"], "rect": HANDS,
                  "triangles": [(t, [tuple((np.array(u) - low) / (high - low)) for u in uv]) for t, uv in hands]})

    if one.get("hat"):
        head = skin_part["points"][np.unique([c for t, _ in face for c in t])]
        hat, brim = cap(head, one["hat"])
        for part in parts:
            if part["rect"] == HAIR:
                # Hair flattened under it, not through it.
                part["triangles"] = [(t, uv) for t, uv in part["triangles"] if min(part["points"][c][1] for c in t) < brim + 0.004]
                middle = (head.min(axis=0) + head.max(axis=0)) / 2
                over = part["points"][:, 1] > brim - 0.02
                part["points"][over] = middle + (part["points"][over] - middle) * np.array([0.93, 1.0, 0.93])
        parts.append(hat)
        pictures[HAT] = {"hat": one["hat"]}

    bones = {b.name: b for b in rig.data.bones}
    world = rig.matrix_world
    joints = [to_game(world @ bones[n].head_local) for n in BONES]
    ends = []
    for i, name in enumerate(BONES):
        children = [k for k, p in enumerate(PARENT) if p == i and BONES[k][-2:] == name[-2:]]
        ends.append(joints[children[0]] if children and name not in ("head", "pelvis") else to_game(world @ bones[name].tail_local))

    if one["idle"] == "cup":
        corners, uv, faces = cup(None, None)
        wrist, knuckles = joints[BONES.index("hand_r")], to_game(world @ bones["middle_01_r"].head_local)
        along = (knuckles - wrist) / np.linalg.norm(knuckles - wrist)
        # Upright once the hand is held out: across the palm, by the thumb.
        thumb = to_game(world @ bones["thumb_02_r"].head_local)
        up = thumb - wrist
        up = up - along * np.dot(up, along)
        up /= np.linalg.norm(up)
        side = np.cross(up, along)
        palm = 1.0 if np.dot(side, to_game(world @ bones["middle_03_r"].tail_local) - knuckles) > 0 else -1.0
        basis = np.stack([along, up, side * palm], axis=1)
        points = (basis @ corners.T).T + wrist + along * 0.085 + side * palm * 0.045 - up * 0.045
        weights = np.zeros((len(points), len(BONES)))
        weights[:, BONES.index("hand_r")] = 1.0
        parts.append({"points": points, "weights": weights, "rect": BEARD, "triangles": [(f, [uv[c] for c in f]) for f in faces]})
        pictures[BEARD] = {"cup": True}

    matrices = motions([tuple(j) for j in joints], [tuple(e) for e in ends], one["idle"])
    meshes = lods(parts)
    # Knitwear and coats are cut looser than what's under a pair of braces.
    drape.hang(meshes[0], meshes[1:], matrices[CLIPS.index("sit"), 0], one.get("spare", 0.08), out / f"person_{number}")
    bpy.ops.object.select_all(action="DESELECT")
    for mesh in meshes:
        mesh.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(out / f"person_{number}.glb"), export_format="GLB", use_selection=True, export_vertex_color="ACTIVE",
                              export_materials="NONE", export_animations=False, export_apply=False)
    info = {"rects": {str(k): RECTS[k] for k in pictures}, "pictures": {str(k): v for k, v in pictures.items()}, "plaid": one.get("plaid"), "tone": one.get("tone"),
            "clothes": one["clothes"], "hair": one["hair"], "bones": len(BONES), "frames": FRAMES, "clips": CLIPS, "woman": one["macro"]["gender"] < 0.5,
            "neck": [float(x) for x in joints[BONES.index("neck_01")]],
            "matrices": base64.b64encode(matrices.astype("<f4").tobytes()).decode()}
    (out / f"person_{number}.json").write_text(json.dumps(info))
    print("PERSON", number, [len(m.data.polygons) for m in meshes], "height %.2f" % max(p["points"][:, 1].max() for p in parts))


def loosen(part, by):
    """Moves a garment out along its normals."""
    corners = np.array([t for t, _ in part["triangles"]])
    p = part["points"]
    faces = np.cross(p[corners[:, 1]] - p[corners[:, 0]], p[corners[:, 2]] - p[corners[:, 0]])
    normals = np.zeros_like(p)
    for k in range(3):
        np.add.at(normals, corners[:, k], faces)
    part["points"] = p + normals / np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9) * by


def lods(parts):
    made = []
    for level in range(3):
        pieces = []
        for part in parts:
            goal = DETAIL[part["rect"]][level]
            if goal == 0 or not part["triangles"]:
                continue
            pieces.append(thinned(part, goal))
        bpy.ops.object.select_all(action="DESELECT")
        for piece in pieces:
            piece.select_set(True)
        bpy.context.view_layer.objects.active = pieces[0]
        bpy.ops.object.join()
        thing = bpy.context.view_layer.objects.active
        thing.name = thing.data.name = "lod%d" % level
        pack_bones(thing)
        made.append(thing)
    return made


def thinned(part, goal):
    used = sorted({c for t, _ in part["triangles"] for c in t})
    where = {c: i for i, c in enumerate(used)}
    x, y, w, h = RECTS[part["rect"]]
    inside = lambda n: min(max(n % 1.0 if not 0 <= n <= 1 else n, 0.002), 0.998)
    mesh = bpy.data.meshes.new("part")
    mesh.from_pydata([(p[0], -p[2], p[1]) for p in part["points"][used]], [], [[where[c] for c in t] for t, _ in part["triangles"]])
    uvs = [(x + inside(u) * w, 1.0 - (y + (1.0 - inside(v)) * h)) for _, uv in part["triangles"] for u, v in uv]
    if len(uvs) != len(mesh.loops):
        raise ValueError("faces went missing")
    mesh.uv_layers.new(name="UVMap").data.foreach_set("uv", np.array(uvs, dtype=np.float32).ravel())
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    thing = bpy.data.objects.new("part", mesh)
    bpy.context.collection.objects.link(thing)
    for name in BONES:
        thing.vertex_groups.new(name=name)
    for v, row in enumerate(part["weights"][used]):
        for b in np.nonzero(row > 0.01)[0]:
            thing.vertex_groups[int(b)].add([v], float(row[b]), "REPLACE")
    if goal < len(mesh.polygons):
        modifier = thing.modifiers.new("fewer", "DECIMATE")
        modifier.ratio = goal / len(mesh.polygons)
        bpy.context.view_layer.objects.active = thing
        bpy.ops.object.modifier_apply(modifier="fewer")
    return thing


def pack_bones(thing):
    """Bone numbers and weights where a shader without a skeleton can read them."""
    mesh = thing.data
    packed = mesh.uv_layers.new(name="Bones")
    color = mesh.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
    mesh.color_attributes.active_color = color
    names = {g.index: g.name for g in thing.vertex_groups}
    table = []
    for v in mesh.vertices:
        found = sorted(((g.weight, BONES.index(names[g.group])) for g in v.groups), reverse=True)[:4]
        found += [(0.0, 0)] * (4 - len(found))
        if sum(w for w, _ in found) == 0.0:
            found[0] = (1.0, 0)
        total = sum(w for w, _ in found)
        table.append(([b for _, b in found], [w / total for w, _ in found]))
    for loop in mesh.loops:
        b, w = table[loop.vertex_index]
        # glTF turns V over.
        packed.data[loop.index].uv = ((b[0] + 32 * b[1] + 0.5) / 1024.0, 1.0 - (b[2] + 32 * b[3] + 0.5) / 1024.0)
        color.data[loop.index].color = w
    thing.vertex_groups.clear()


if __name__ == "__main__":
    given = sys.argv[sys.argv.index("--") + 1:]
    packs, work = pathlib.Path(given[0]), pathlib.Path(given[1])
    work.mkdir(parents=True, exist_ok=True)
    for n in [int(g) for g in given[2:]] or range(len(CAST)):
        build(packs, work, n, CAST[n])
