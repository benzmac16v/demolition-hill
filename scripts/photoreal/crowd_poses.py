# SPDX-License-Identifier: GPL-3.0-or-later
"""What the crowd does with its bodies, for build-crowd.py: a loop of bone
matrices for every clip, and how they get from one to another, worked out for
each person's own arms and legs (crowd_moves.py puts them in a row).

Everything is in the game's axes: Y up, facing -Z, left is -X. The seat is at
the origin and the feet are SEAT_TO_FLOOR below it.
"""
import math

import numpy as np
from mathutils import Matrix, Quaternion, Vector

BONES = ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "head", "clavicle_l", "upperarm_l", "lowerarm_l", "hand_l",
         "clavicle_r", "upperarm_r", "lowerarm_r", "hand_r", "thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r"]
PARENT = [-1, 0, 1, 2, 3, 4, 3, 6, 7, 8, 3, 10, 11, 12, 0, 14, 15, 0, 17, 18]
# What's in the right hand, each a bone that's shrunk to nothing when it's not used.
PROPS = ["cup", "phone"]
ALL_BONES = BONES + PROPS
FRAMES = 32
SEAT_TO_FLOOR = 0.46
SEAT = 0.105  # of the hips above the bench
CLAPS = 9  # to a loop

# In the order of the constants in crowd_common.gdshaderinc.
CLIPS = ["sit_knees", "sit_lap", "sit_drink", "sit_folded", "sit_talk", "sit_phone", "sit_chin", "sit_back", "sit_ankle", "sit_film",
         "sit_clap", "sit_fist",
         "stand", "stand_folded", "stand_drink", "stand_hips", "stand_film",
         "cheer_arms", "cheer_fist", "cheer_clap", "cheer_yell", "cheer_point"]
# Nobody's light is worked out in these: they borrow another's.
LIT_AS = {"sit_gasp": "sit_chin", "sit_point": "sit_fist", "sit_face": "sit_chin", "sit_shift": "sit_knees", "sit_reach": "sit_lap",
          "cheer_head": "cheer_yell", "stand_reach": "stand"}
HOLDS = {"sit_drink": "cup", "stand_drink": "cup", "sit_phone": "phone", "sit_film": "phone", "stand_film": "phone"}


def between(a, b):
    return Vector(a).normalized().rotation_difference(Vector(b).normalized()).to_matrix()


def turn(pitch=0.0, yaw=0.0, roll=0.0):
    """Pitch down, yaw to the left, roll, in degrees."""
    return (Matrix.Rotation(math.radians(yaw), 3, "Y") @ Matrix.Rotation(math.radians(-pitch), 3, "X") @ Matrix.Rotation(math.radians(roll), 3, "Z"))


def bent_arm(shoulder, wrist, upper, lower, pole):
    """Which way each half of an arm points to put its wrist there, elbow toward `pole`."""
    way = Vector(wrist) - shoulder
    reach = max(min(way.length, (upper + lower) * 0.992), abs(upper - lower) * 1.05)
    way.normalize()
    aside = Vector(pole) - way * way.dot(Vector(pole))
    aside.normalize()
    along = (upper * upper - lower * lower + reach * reach) / (2 * reach)
    elbow = way * along + aside * math.sqrt(max(upper * upper - along * along, 0.0))
    return elbow, way * reach - elbow


class Body:
    """One person's measures: where every joint is, and the palms face."""

    def __init__(self, joints, ends, palms):
        self.joints = [Vector(j) for j in joints]
        self.ends = [Vector(e) for e in ends]
        self.palms = {k: Vector(v) for k, v in palms.items()}
        at = lambda n: self.joints[BONES.index(n)]
        self.hip = at("thigh_l")
        self.wide = abs(self.hip.x)
        self.thigh, self.calf = (at("calf_l") - self.hip).length, (at("foot_l") - at("calf_l")).length
        self.sole = at("foot_l").y
        self.hip_below = self.joints[0].y - self.hip.y
        self.chest = at("spine_03").y - self.joints[0].y
        self.shoulder = abs(at("upperarm_l").x)
        self.to_mouth = at("head").y - self.joints[0].y + 0.075
        self.head_forward = at("head").z

    def rotations(self, aims, bends, pelvis, wrists, palms):
        """World turn and place of every bone. `aims` point a bone somewhere,
        `bends` turn it from its parent, `wrists` go to a place with the elbow
        toward a direction, `palms` face one."""
        aims, out = dict(aims), []
        for i, name in enumerate(BONES):
            p = PARENT[i]
            if p < 0:
                rotation, position = bends.get(name, Matrix.Identity(3)), Vector(pelvis)
            else:
                rotation = out[p][0] @ bends.get(name, Matrix.Identity(3))
                position = out[p][1] + out[p][0] @ (self.joints[i] - self.joints[p])
            tag = name[-2:]
            if name.startswith("upperarm") and tag in wrists:
                place, pole = wrists[tag]
                place = place(out) if callable(place) else place
                j = self.joints
                aims[name], aims["lowerarm" + tag] = bent_arm(position, place, (j[i + 1] - j[i]).length, (j[i + 2] - j[i + 1]).length, pole)
            if name in aims:
                rotation = between(rotation @ (self.ends[i] - self.joints[i]), aims[name]) @ rotation
            if tag in palms and name.startswith(("lowerarm", "hand")):
                # Half the twist is in the forearm, or the wrist would wring.
                axis = (rotation @ (self.ends[i] - self.joints[i])).normalized()
                now, want = rotation @ self.palms[tag], Vector(palms[tag])
                now, want = (now - axis * now.dot(axis)), (want - axis * want.dot(axis))
                if now.length > 1e-4 and want.length > 1e-4:
                    angle = math.atan2(axis.dot(now.cross(want)), now.dot(want))
                    rotation = Matrix.Rotation(angle * (0.5 if name.startswith("lowerarm") else 1.0), 3, axis) @ rotation
            out.append((rotation, position))
        return out

    def skins(self, world, held=None):
        """3x4 matrices from where the body was modelled, the props' last."""
        out = []
        for (rotation, position), joint in zip(world, self.joints):
            offset = position - rotation @ joint
            out.append([[*rotation[r], offset[r]] for r in range(3)])
        hand = BONES.index("hand_r")
        for prop in PROPS:
            out.append(out[hand] if prop == held else [[0.0, 0.0, 0.0, world[hand][1][r]] for r in range(3)])
        return out

    def part_way(self, world, share):
        """The same pose when only `share` of the way there from standing with
        the arms out, as clothes are put on."""
        out = []
        for i, (rotation, position) in enumerate(world):
            p = PARENT[i]
            local = rotation if p < 0 else world[p][0].transposed() @ rotation
            local = Quaternion().slerp(local.to_quaternion(), share).to_matrix()
            if p < 0:
                out.append((local, self.joints[0].lerp(position, share)))
            else:
                out.append((out[p][0] @ local, out[p][1] + out[p][0] @ (self.joints[i] - self.joints[p])))
        return out


def posed(body, clip, f, habit, sip=0.0, show=0.0, beat=0.5):
    """One frame of a clip. `habit`: how this person differs from others.
    What they only do now and then: `sip`, 0-1, is a cup on its way to the
    mouth, `show` a hand that's up while they talk, `beat` where it is."""
    share = f / FRAMES
    t = math.tau * share
    s, c, s2, c2, s3 = math.sin(t), math.cos(t), math.sin(2 * t), math.cos(2 * t), math.sin(3 * t)
    aims, bends, wrists, palms = {}, {}, {}, {}
    both = ((-1, "_l"), (1, "_r"))
    way = lambda v, side: Vector((v[0] * side, v[1], v[2]))
    own = habit
    standing = clip.startswith(("stand", "cheer"))
    spine = lambda pitch, yaw=0.0, roll=0.0: bends.update({name: turn(pitch * k, yaw * k, roll * k) for name, k in (("spine_01", 0.35), ("spine_02", 0.35), ("spine_03", 0.3))})
    breath = 0.7 * s2

    if standing:
        knee = 0.05
        pelvis = Vector((0.012 * s, -SEAT_TO_FLOOR + body.sole + body.thigh * 0.995 + body.calf * 0.995 + body.hip_below - 0.004, -0.36))
        for side, tag in both:
            aims["thigh" + tag] = way((0.07 + own["feet"] * 0.07, -1.0, -knee), side)
            aims["calf" + tag] = way((0.03, -1.0, knee), side)
            aims["foot" + tag] = way((0.12 + 0.2 * own["feet"], -0.42, -0.9), side)
    else:
        pelvis = Vector((0.0, SEAT + body.hip_below, 0.02))
        drop = math.tan(math.asin(max(-0.5, min(0.6, (SEAT - (-SEAT_TO_FLOOR + body.sole + body.calf * 0.985)) / body.thigh))))
        spread = {"sit_knees": 0.34, "sit_lap": 0.12, "sit_back": 0.3, "sit_phone": 0.2, "sit_folded": 0.24,
                  "sit_reach": 0.12, "sit_face": 0.12, "sit_point": 0.12, "sit_shift": 0.12}.get(clip, 0.2) + own["knees"] * 0.14
        for side, tag in both:
            out = 0.07 * own["tuck"] * side
            aims["thigh" + tag] = way((spread, -drop * 1.05, -1.0), side)
            aims["calf" + tag] = way((0.03, -1.0, 0.1 * own["tuck"] + out), side)
            aims["foot" + tag] = way((0.22, -0.42, -0.9), side)
    hips = {tag: Vector((side * body.wide, SEAT, 0.02)) for side, tag in both}
    stretch = None
    if clip == "sit_back":
        stretch = (-0.28, -0.72)
    elif clip == "sit_folded":
        stretch = (0.1, -0.42)
    if stretch:
        # Feet out in front, one further than the other.
        for (side, tag), reach in zip(both, stretch):
            aims["calf" + tag] = way((0.06, -1.0, reach), side)
            aims["foot" + tag] = way((0.25, -0.12, -0.95), side)
            lower = math.sqrt(1 + reach * reach)
            need = SEAT + SEAT_TO_FLOOR - body.sole - body.calf / lower
            aims["thigh" + tag] = way((spread, -math.tan(math.asin(max(-0.5, min(0.6, need / body.thigh)))) * 1.04, -1.0), side)
    knees = {tag: hips[tag] + aims["thigh" + tag].normalized() * body.thigh for _, tag in both} if not standing else {}
    if clip == "sit_ankle":
        aims["thigh_r"] = Vector((0.62, 0.0, -0.8))
        knees["_r"] = hips["_r"] + aims["thigh_r"].normalized() * body.thigh
        aims["calf_r"] = knees["_l"] + Vector((0.05, 0.085, 0.07)) - knees["_r"]
        aims["foot_r"] = Vector((-0.5, -0.15, -0.9))

    def thigh_at(tag, share, above=0.095, out=0.0):
        side = -1 if tag == "_l" else 1
        return hips[tag].lerp(knees[tag], share) + Vector((side * out, above, 0.0))

    def rest_hand(tag, share=0.62, out=0.01):
        """A hand flat on its own thigh."""
        side = -1 if tag == "_l" else 1
        wrists[tag] = (thigh_at(tag, share, 0.1, out), (side * 0.9, -0.25, 0.6))
        aims["hand" + tag] = way((-0.16, -0.22, -0.95), side)
        palms[tag] = (0.0, -1.0, 0.0)

    def arm(tag, upper, lower, hand=None, palm=None):
        side = -1 if tag == "_l" else 1
        aims["upperarm" + tag], aims["lowerarm" + tag] = way(upper, side), way(lower, side)
        aims["hand" + tag] = way(hand or lower, side)
        if palm:
            palms[tag] = way(palm, side)

    def mouth(world, out=0.0, up=0.0, across=0.0):
        """Just in front of the lips, wherever the head has got to."""
        neck = BONES.index("neck_01")
        rotation, position = world[neck] if len(world) > neck else world[-1]
        return position + rotation @ Vector((across, 0.11 + up, -0.11 - out))

    def fold_arms():
        for side, tag in both:
            over = 1.0 if tag == ("_r" if own["hand"] > 0 else "_l") else 0.0
            chest = lambda w, side=side, over=over: w[3][1] + w[3][0] @ Vector((-side * 0.075, 0.015 + 0.035 * over, -0.215 - 0.03 * over - own["girth"] * 0.08))
            wrists[tag] = (chest, (side * 0.75, -1.0, 0.1))
            aims["hand" + tag] = way((-0.93, 0.18 - 0.3 * over, 0.05), side)
            palms[tag] = (0.0, 0.1, 1.0)

    def drinking(base):
        def place(world):
            return Vector(base(world) if callable(base) else base).lerp(mouth(world, 0.03, -0.045, 0.095), sip)
        wrists["_r"] = (place, (0.75, -0.8, 0.2))
        aims["hand_r"] = Vector((-0.45 - 0.35 * sip, 0.12 + 0.1 * sip, -0.9 + 0.75 * sip))
        palms["_r"] = (-0.9, 0.05 + 0.35 * sip, 0.25 * sip)

    look = (own["look"] * 4, 0.0, 0.0)
    if clip == "sit_knees":
        lean = 33.0 + own["lean"] * 6
        bends["pelvis"] = turn(8.0)
        spine(lean + breath * 0.6, 1.5 * c, own["tilt"] * 2)
        bends["neck_01"], bends["head"] = turn(-lean * 0.35), turn(-lean * 0.45 + 1.5 * s2, 3 * s, 2 * c)
        for side, tag in both:
            # Forearms across the knees, the hands hanging between, clasped.
            wrists[tag] = (Vector((side * 0.045, knees[tag].y + 0.075 + 0.004 * s, knees[tag].z - 0.1 - 0.02 * own["lean"])), (side * 1.0, -0.35, 0.3))
            aims["hand" + tag] = way((-0.3, -0.8, -0.5), side)
            palms[tag] = way((-1.0, 0.1, 0.25), side)
    elif clip in ("sit_lap", "sit_reach", "sit_face", "sit_point", "sit_shift"):
        bends["pelvis"] = turn(-7.0)
        spine(9 + breath, 2.5 * s, own["tilt"] * 3)
        bends["neck_01"], bends["head"] = turn(3.0), turn(-4 + 2 * s2, 5 * s, 3 * c + own["tilt"] * 4)
        rest_hand("_l", 0.55 + 0.1 * own["lean"])
        rest_hand("_r", 0.68 - 0.1 * own["lean"])
        if clip == "sit_reach":
            # For what stands beside them on the bench.
            spine(13, -5.0, -6.0)
            wrists["_r"] = (Vector((body.wide + 0.16, 0.1, -0.03)), (0.6, -0.1, 0.8))
            aims["hand_r"], palms["_r"] = Vector((-0.05, -0.55, -0.8)), (-1.0, 0.0, 0.0)
        elif clip == "sit_face":
            bends["head"] = turn(2.0, -4.0, -5.0)
            wrists["_r"] = (lambda w: mouth(w, -0.02, -0.02, 0.1), (0.7, -1.0, -0.1))
            aims["hand_r"], palms["_r"] = Vector((-0.45, 0.85, 0.25)), (-0.9, -0.1, 0.35)
        elif clip == "sit_point":
            spine(16, 9.0, 0.0)
            del wrists["_r"]
            arm("_r", (0.2, -0.28, -1.0), (0.02, 0.0, -1.0), (0.0, -0.03, -1.0), (-0.6, -0.8, 0.0))
        elif clip == "sit_shift":
            # Forward and on to one side, to sit down again more comfortably.
            bends["pelvis"] = turn(7.0, 0.0, 3.0)
            spine(21, -4.0, 5.0 if own["tilt"] > 0 else -5.0)
            bends["neck_01"], bends["head"] = turn(-5.0), turn(-12.0, 3.0)
    elif clip in ("sit_drink",):
        bends["pelvis"] = turn(-4.0)
        drinking(thigh_at("_r", 0.72, 0.17 + 0.004 * s, 0.0))
        spine(14 - 10 * sip + breath, 3 * s, own["tilt"] * 3)
        bends["neck_01"], bends["head"] = turn(0.0), turn(-6 - 9 * sip + 2 * s2, 5 * s * (1 - sip), 2 * c)
        rest_hand("_l", 0.6)
    elif clip == "sit_folded":
        bends["pelvis"] = turn(-15.0)
        spine(16 + breath, 2 * s, own["tilt"] * 4)
        bends["neck_01"], bends["head"] = turn(4.0), turn(-5 + 1.5 * s2, 5 * s, 3 * c + own["tilt"] * 5)
        fold_arms()
    elif clip == "sit_talk":
        bends["pelvis"] = turn(-3.0, 9.0)
        spine(12 + breath, 27 + 3 * s, 4.0)
        bends["neck_01"], bends["head"] = turn(0.0, 12.0), turn(-3 + 3 * s2 + 5 * show * (beat - 0.5), 20 + 4 * s, 5 * c + 3)
        rest_hand("_l", 0.7)
        base = thigh_at("_r", 0.55, 0.12)
        wrists["_r"] = (lambda w: base.lerp(Vector((0.1, pelvis.y + body.chest * 0.75 + 0.08 * beat, -0.34 - 0.05 * beat)), show), (0.9, -0.6, 0.3))
        aims["hand_r"] = Vector((-0.3, 0.35 * show - 0.2, -0.9))
        palms["_r"] = (-0.5, -1.0 + 1.6 * show, 0.2)
    elif clip == "sit_phone":
        bends["pelvis"] = turn(-8.0)
        spine(22 + breath * 0.5, 2 * s, own["tilt"] * 2)
        bends["neck_01"], bends["head"] = turn(14.0), turn(17 + 1.5 * s2, 2 * s, 2 * c)
        place = Vector((0.06, pelvis.y + body.chest * 0.42, -0.31 + 0.005 * s))
        wrists["_r"] = (place, (0.7, -1.0, 0.25))
        aims["hand_r"] = Vector((-0.25, 0.55, -0.75))
        palms["_r"] = (-0.25, 0.75, 0.7)
        wrists["_l"] = (place + Vector((-0.14, -0.02 + 0.006 * s3, 0.0)), (-0.7, -1.0, 0.25))
        aims["hand_l"], palms["_l"] = Vector((0.45, 0.5, -0.7)), (0.5, 0.6, 0.7)
    elif clip == "sit_chin":
        lean = 31.0 + own["lean"] * 4
        bends["pelvis"] = turn(8.0)
        spine(lean + breath * 0.4, -4.0 + 1.5 * s, 4.0)
        bends["neck_01"], bends["head"] = turn(-lean * 0.3), turn(-lean * 0.35 + 1.5 * s2, 3 * s, 7.0)
        wrists["_r"] = (lambda w: mouth(w, -0.03, -0.125, 0.045), (0.55, -1.0, -0.35))
        aims["hand_r"], palms["_r"] = Vector((-0.35, 0.85, 0.1)), (-0.5, 0.1, 0.85)
        wrists["_l"] = (Vector((0.03, knees["_l"].y + 0.085, knees["_l"].z + 0.06)), (-1.0, -0.3, 0.2))
        aims["hand_l"], palms["_l"] = Vector((0.95, -0.25, -0.1)), (0.0, -1.0, 0.0)
    elif clip == "sit_back":
        # Propped on his arms, feet out.
        bends["pelvis"] = turn(-20.0)
        spine(10 + breath, 3 * s, own["tilt"] * 3)
        bends["neck_01"], bends["head"] = turn(7.0), turn(4 + 2 * s2, 5 * s, 3 * c)
        for side, tag in both:
            wrists[tag] = (Vector((side * (body.wide + 0.19), 0.055, 0.2)), (side * 0.5, 0.1, 1.0))
            aims["hand" + tag], palms[tag] = way((0.55, -0.35, 0.5), side), (0.0, -1.0, 0.0)
    elif clip == "sit_ankle":
        bends["pelvis"] = turn(-11.0)
        spine(13 + breath, -3 + 2 * s, own["tilt"] * 3)
        bends["neck_01"], bends["head"] = turn(3.0), turn(-4 + 2 * s2, 5 * s, 3 * c)
        shin = knees["_r"].lerp(knees["_l"] + Vector((0.05, 0.085, 0.07)), 0.55) + Vector((0.0, 0.075, 0.03))
        wrists["_r"] = (knees["_r"] + Vector((-0.03, 0.09, 0.09)), (1.0, -0.3, 0.4))
        aims["hand_r"], palms["_r"] = Vector((-0.4, -0.25, -0.85)), (0.0, -1.0, 0.0)
        wrists["_l"] = (shin, (-1.0, -0.4, 0.3))
        aims["hand_l"], palms["_l"] = Vector((0.75, -0.3, -0.5)), (0.0, -1.0, 0.0)
    elif clip in ("sit_film", "stand_film"):
        # Filming it, the phone held up with both hands or one.
        bends["pelvis"] = turn(-3.0 if not standing else 0.0, 0.0, 0.0)
        spine((8 if not standing else -1) + breath * 0.5, 6 * s, 0.0)
        bends["neck_01"], bends["head"] = turn(0.0), turn(0 + s2, 4 * s, 3.0)
        place = lambda w: mouth(w, 0.24, 0.0, 0.03 + 0.03 * s)
        wrists["_r"] = (place, (0.6, -1.0, 0.1))
        aims["hand_r"], palms["_r"] = Vector((-0.15, 0.93, -0.3)), (-0.3, 0.2, 1.0)
        if own["hand"] > 0.5:
            wrists["_l"] = (lambda w: place(w) + Vector((-0.12, -0.005, 0.0)), (-0.6, -1.0, 0.1))
            aims["hand_l"], palms["_l"] = Vector((0.25, 0.9, -0.3)), (0.4, 0.2, 1.0)
        elif standing:
            arm("_l", (0.17, -0.98, 0.03), (0.02, -0.96, -0.26))
        else:
            rest_hand("_l", 0.6)
    elif clip in ("sit_clap", "cheer_clap"):
        # Nine to a loop, no two quite as wide. One hand does most of it.
        apart = (0.5 + 0.5 * math.cos(CLAPS * t)) * (0.8 + 0.2 * math.sin(2 * t + 1.0))
        high = own["high"] * 0.16 * standing
        bends["pelvis"] = turn(0.0 if standing else -2.0)
        spine((2 if standing else 12) + 0.8 * s2, 2 * s, 2 * c)
        bends["neck_01"], bends["head"] = turn(-2.0), turn(-3 + 1.5 * s2, 4 * s, 1.5 * c)
        middle = Vector((0.025 * own["hand"], pelvis.y + body.chest + 0.05 + high + 0.01 * s, pelvis.z - (0.29 if standing else 0.34)))
        for side, tag in both:
            much = 1.0 if side > 0 else 0.35
            wrists[tag] = (middle + Vector((side * (0.03 + 0.095 * apart * much), 0.025 * side + 0.02 * apart * much, 0.0)), (side * 0.9, -0.9, 0.15))
            aims["hand" + tag], palms[tag] = way((-0.12 + 0.2 * apart * much, 0.55, -0.8), side), way((-1.0, 0.0, 0.05), side)
    elif clip == "sit_fist":
        pump = (0.65 + 0.35 * s) * math.sin(4 * t)
        bends["pelvis"] = turn(0.0)
        spine(8 + 1.2 * pump, -5 + 2 * s, -3.0)
        bends["neck_01"], bends["head"] = turn(-3.0), turn(-7 + 1.5 * pump, 3 * s, 2 * c)
        arm("_r", (0.42, 0.45 + 0.17 * pump, -0.5), (0.02, 0.97, -0.1 - 0.15 * pump), (0.0, 1.0, -0.15), (-0.5, 0.0, -0.8))
        rest_hand("_l", 0.7)
    elif clip in ("sit_gasp", "cheer_head"):
        # Both hands on their head: did you see that?
        sits = not standing
        bends["pelvis"] = turn(2.0 if sits else 0.0)
        spine((15 if sits else 5) + breath, 3 * s, 2 * c)
        bends["neck_01"], bends["head"] = turn(0.0), turn(-5 + 1.5 * s2, 4 * s, 2 * c)
        for side, tag in both:
            wrists[tag] = (lambda w, side=side: mouth(w, -0.105, 0.13 + 0.006 * s, side * 0.135), (side * 1.0, -0.25, -0.45))
            aims["hand" + tag], palms[tag] = way((-0.8, 0.5, 0.3), side), way((-0.6, -0.8, 0.0), side)
    elif clip == "cheer_arms":
        bends["pelvis"] = turn(-2.0, 0.0, 2 * s)
        spine(-7 + 2 * s2, 6 * s, -3 * s)
        bends["neck_01"], bends["head"] = turn(-4.0), turn(-7 + 4 * s2, 6 * s)
        for side, tag in both:
            pump = 0.7 * math.sin(2 * t + (0.8 if side > 0 else 0.0)) + 0.3 * math.sin(5 * t + side)
            bends["clavicle" + tag] = turn(0.0, 0.0, 16.0 * side)
            arm(tag, (0.5 + own["high"] * 0.2 - 0.08 * pump, 0.75 + 0.16 * pump, -0.3), (0.16 + own["high"] * 0.1, 0.95, -0.25 + 0.24 * pump), None, (0.0, 0.1, -1.0))
    elif clip == "cheer_fist":
        pump = (0.65 + 0.35 * s) * math.sin(4 * t)
        bends["pelvis"] = turn(0.0, 5.0)
        spine(3 + 1.5 * pump, 10 + 3 * s, 4.0)
        bends["neck_01"], bends["head"] = turn(-3.0, -5.0), turn(-5 + 1.5 * pump, -8 + 3 * s)
        bends["clavicle_r"] = turn(0.0, 0.0, 14.0)
        arm("_r", (0.3, 0.8 + 0.2 * pump, -0.5), (0.0, 0.98, -0.1 - 0.25 * pump), (0.0, 1.0, -0.15), (-0.5, 0.0, -0.8))
        arm("_l", (0.3, -0.9, 0.0), (-0.1, -0.45 + 0.12 * pump, -0.85), None, (-1.0, 0.0, 0.0))
    elif clip == "cheer_yell":
        # Hands round the mouth.
        bends["pelvis"] = turn(2.0)
        spine(9 + 4 * s2, 5 * s, 0.0)
        bends["neck_01"], bends["head"] = turn(-4.0), turn(-10 + 4 * s2, 5 * s)
        for side, tag in both:
            wrists[tag] = (lambda w, side=side: mouth(w, 0.01, -0.055, side * 0.085), (side * 0.9, -0.75, -0.25))
            aims["hand" + tag], palms[tag] = way((-0.05, 0.75, -0.6), side), way((-1.0, 0.0, 0.1), side)
    elif clip == "cheer_point":
        bends["pelvis"] = turn(0.0, 3.0)
        spine(7 + 2 * s2, 11 + 3 * s, 2.0)
        bends["neck_01"], bends["head"] = turn(0.0, -4.0), turn(-3 + 2 * s2, -6 + 3 * s, 2 * c)
        arm("_r", (0.16 + 0.08 * s, -0.12 + 0.04 * s3, -1.0), (0.02 + 0.1 * s, 0.03 + 0.04 * s3, -1.0), (0.02 + 0.1 * s, 0.0, -1.0), (-0.6, -0.8, 0.0))
        arm("_l", (0.2, -0.98, 0.03), (-0.1, -0.85, -0.5))
    elif clip == "stand_folded":
        bends["pelvis"] = turn(0.0, 0.0, 3 * own["tilt"] + 0.8 * s)
        spine(-3 + breath, 3 * s, -3 * own["tilt"])
        bends["neck_01"], bends["head"] = turn(4.0), turn(3 + 1.5 * s2, 5 * s, 2 * c)
        fold_arms()
    elif clip == "stand_drink":
        bends["pelvis"] = turn(0.0, 4.0, 3.0 + 0.7 * s)
        drinking(lambda w: w[3][1] + w[3][0] @ Vector((0.15, -0.14 + 0.01 * s, -0.27)))
        spine(1 - 6 * sip + breath, 3 * s, -3.0)
        bends["neck_01"], bends["head"] = turn(3.0), turn(2 - 11 * sip, 5 * s * (1 - sip), 2 * c)
        if own["hand"] > 0:
            # The other hand in a pocket.
            wrists["_l"] = (Vector((-body.wide - 0.1, pelvis.y - 0.02, pelvis.z - 0.06)), (-0.7, 0.0, 0.9))
            aims["hand_l"], palms["_l"] = Vector((0.12, -0.95, -0.2)), (1.0, 0.0, 0.3)
        else:
            arm("_l", (0.17, -0.98, 0.03 + 0.03 * s), (0.04, -0.97, -0.2))
    elif clip == "stand_hips":
        bends["pelvis"] = turn(0.0, 5.0, -4.0)
        spine(-2 + breath, -5 + 2 * s, 5.0)
        bends["neck_01"], bends["head"] = turn(4.0), turn(2 + 1.5 * s2, 5 * s, 2.0)
        aims["thigh_l"], aims["calf_l"] = Vector((-0.2, -1.0, -0.16)), Vector((-0.1, -1.0, 0.1))
        for side, tag in both:
            wrists[tag] = (Vector((side * (body.wide + 0.115), pelvis.y + 0.045, pelvis.z - 0.07)), (side * 1.0, 0.0, 0.55))
            aims["hand" + tag], palms[tag] = way((-0.55, -0.6, -0.45), side), way((-1.0, 0.0, 0.35), side)
    else:  # stand, stand_reach: hands in pockets, or just hanging
        bends["pelvis"] = turn(0.0, 0.0, 2.5 * own["tilt"] + 1.2 * s)
        spine(1 + breath, 3 * s, -2.5 * own["tilt"] - 1.2 * s)
        bends["neck_01"], bends["head"] = turn(5.0), turn(2 + 1.5 * s2, 5 * s, 2 * c)
        for side, tag in both:
            if own["hand"] > 0:
                wrists[tag] = (Vector((side * (body.wide + 0.1), pelvis.y - 0.02, pelvis.z - 0.06)), (side * 0.7, 0.0, 0.9))
                aims["hand" + tag], palms[tag] = way((-0.12, -0.95, -0.2), side), way((-1.0, 0.0, 0.3), side)
            else:
                arm(tag, (0.17, -0.98, 0.03 + 0.02 * s), (0.04, -0.97, -0.22), None, (-1.0, 0.0, 0.0))
        if clip == "stand_reach":
            wrists["_r"] = (Vector((body.wide + 0.1, pelvis.y - 0.0, pelvis.z + 0.02)), (0.7, 0.0, 0.9))
            aims["hand_r"], palms["_r"] = Vector((-0.1, -0.95, -0.25)), (-1.0, 0.0, 0.3)
    del look
    return body.rotations(aims, bends, pelvis, wrists, palms)


def habits(rng, girth):
    """How one person's ways differ from the next one's, -1 to 1 each."""
    own = {k: rng.uniform(-1, 1) for k in ("knees", "tuck", "lean", "tilt", "look", "hand", "high", "feet")}
    own["feet"], own["high"], own["girth"] = abs(own["feet"]), abs(own["high"]), girth
    return own
