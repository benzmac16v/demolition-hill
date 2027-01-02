# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds the arm the drivers of driver_mesh.py put out of the window: their own
left arm again, in the same sleeve and skin, held out with a finger up.

usage: python3 build-window-arm.py -- MAKEHUMAN_DATA SYSTEM_ASSETS OUT_FOLDER
(the same folders as for driver_mesh.py)

Writes window_arms.glb, a part for each person in the seat's space, and
window_arms.json with where the joints are. As in driver_mesh.py, but UV2.x says
what a vertex goes with: 0 the body, 1 the upper arm, 2 the forearm, 3 the hand,
and in between both. WindowArm in the game makes bones of that. A vertex the
shader takes off the seated body (ARM_FROM in driver_photo.gdshaderinc) is in
here, so the two meet at the shoulder.
"""
import json
import math
import os
import sys
import types

import numpy as np

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
# driver_mesh.py is a program: everything in it but the run.
source = open(os.path.join(here, "driver_mesh.py"), encoding="utf-8").read().rstrip()
assert source.endswith("\nmain()")
dm = types.ModuleType("driver_mesh")
dm.__file__ = os.path.join(here, "driver_mesh.py")
exec(compile(source[:-len("main()")], dm.__file__, "exec"), dm.__dict__)

ARM_FROM = 0.06
HALF = np.array([-1.0, 1.0, -1.0])  # into the car's directions: facing -Z
# The pose it's built in, in MakeHuman's directions (left is +X, ahead +Z).
# Nearest to how it's mostly seen, so that it bends least from there.
UPPER = dm.unit([0.84, 0.50, 0.19])
FORE = dm.unit([0.75, 0.66, 0.0])
HAND = dm.unit([0.20, 0.97, 0.06])
PALM = dm.unit([-0.95, 0.0, -0.3])  # back of the hand to whoever it's for


def reach_out(bones):
    name = lambda bone: bone + ".L"
    shoulder = bones.at(name("shoulder01"), bones.head[name("upperarm01")])
    grip = bones.at(name("wrist"), bones.head[name("wrist")])
    bent = bones.at(name("lowerarm01"), bones.head[name("lowerarm01")])
    r_elbow, r_wrist = bones.head[name("lowerarm01")], bones.head[name("wrist")]
    upper, lower = r_elbow - bones.head[name("upperarm01")], r_wrist - r_elbow
    elbow = shoulder + UPPER * np.linalg.norm(upper)
    wrist = elbow + FORE * np.linalg.norm(lower)
    hinge, r_hinge = np.cross(UPPER, FORE + np.array([0.0, 0.4, 0.0])), np.cross(upper, lower)
    high, low = dm.aim(upper, r_hinge, UPPER, hinge), dm.aim(lower, r_hinge, FORE, hinge)
    knuckles = np.array([bones.head[name("finger%d-1" % i)] for i in (2, 3, 4, 5)])
    hand = dm.aim(knuckles.mean(0) - r_wrist, knuckles[0] - knuckles[3], HAND, np.cross(PALM, HAND))
    palm = dm.unit(PALM - HAND * np.dot(PALM, HAND))
    socket = bones.whole(name("shoulder01"))[0]
    bones.set(name("upperarm01"), dm.part_way(high @ socket.T, -0.5, UPPER) @ high)
    bones.set(name("upperarm02"), high)
    bones.set(name("lowerarm01"), low, elbow)
    bones.set(name("lowerarm02"), dm.part_way(hand @ low.T, 0.6, FORE) @ low)
    bones.set(name("wrist"), hand, wrist)
    curl = np.cross(HAND, palm)
    for finger, bends in ((2, (72, 168, 232)), (3, (-4, 2, 6)), (4, (74, 170, 234)), (5, (78, 172, 234))):
        for i, degrees in enumerate(bends):
            bones.set(name("finger%d-%d" % (finger, i + 1)), dm.turn(curl, math.radians(degrees)) @ hand)
    # The thumb over the fingers that are down.
    for i, (over, down) in enumerate(((34, 20), (52, 44), (62, 92))):
        bones.set(name("finger1-%d" % (i + 1)), dm.turn(HAND, math.radians(over)) @ dm.turn(palm, math.radians(-down)) @ hand)
    return {"shoulder": shoulder, "elbow": elbow, "wrist": wrist, "hand": HAND, "palm": palm, "grip": grip, "bent": bent}


def build(title, person, weights, base):
    rest, vt, tri, uv_index, groups = base
    body = rest.copy()
    for target, amount in person["targets"].items():
        for line in open(os.path.join(dm.BODY, target + ".target")):
            if line[0] not in "#\n":
                part = line.split()
                body[int(part[0])] += amount * np.array([float(x) for x in part[1:4]])
    bones = dm.Skeleton(body * dm.SCALE)
    dm.sit(bones)
    joints = reach_out(bones)
    pieces = []

    def add(p, w, faces, uv_faces, places, kind):
        p = p * dm.SCALE
        left = p[:, 0] > 0
        part = lambda names: dm.share_of(bones, w, names)
        upper, fore, hand = part(("upperarm",)), part(("lowerarm",)), part(("wrist", "finger", "metacarpal"))
        taken = (0.5 * upper + fore + hand) * left
        faces_in = (taken[faces] > ARM_FROM).any(1)
        q, n = bones.bend(p, dm.normals(p, faces), w)
        n = dm.normals(q, faces)
        goes = upper + 2 * fore + 3 * hand
        low = 2 * ARM_FROM
        goes = np.where(goes < 1, np.clip((goes - low) / (1 - low), 0, 1), goes) * left
        at, uv_at, index = dm.flat_list(faces[faces_in], uv_faces[faces_in])
        color = np.stack([np.full(len(at), 0.95), np.zeros(len(at)), np.zeros(len(at)), np.full(len(at), kind)], 1)
        pieces.append((q[at] * HALF, n[at] * HALF, color, places(uv_at), index, np.stack([goes[at], np.zeros(len(at))], 1)))

    _, _, gone = dm.read_fit(os.path.join(dm.SYSTEM, "clothes"), person["suit"])
    skin = (groups == "body") & ~np.isin(tri, list(gone)).any(1)
    patch = dm.patch_of(vt[uv_index])
    for i, area in enumerate((dm.ARM_PATCH, dm.HAND_PATCH)):
        chosen = skin & (patch == i)
        if chosen.any():
            add(body, weights, tri[chosen], uv_index[chosen], lambda k, area=area: dm.place_on(vt[k], area), dm.KINDS["skin"])
    fit, scales, _ = dm.read_fit(os.path.join(dm.SYSTEM, "clothes"), person["suit"])
    _, t, f, tf, _ = dm.read_obj(os.path.join(dm.SYSTEM, "clothes", person["suit"], person["suit"] + ".obj"))
    at, w = dm.hang(body, weights, fit, scales)
    add(at, w, f, tf, lambda k: dm.place_on(t[k], dm.CLOTH_PATCH), dm.KINDS["trousers" if person["suit"] == "male_worksuit01" else "shirt"])
    shift = np.cumsum([0] + [len(piece[0]) for piece in pieces])
    joined = [np.concatenate([piece[i] for piece in pieces]) for i in (0, 1, 2, 3, 5)]
    faces = np.concatenate([piece[4] + s for piece, s in zip(pieces, shift)])
    return (*joined[:4], faces, joined[4]), {k: [round(float(x), 4) for x in v * HALF] for k, v in joints.items()}


base = dm.read_obj(os.path.join(dm.BODY, "base.obj"))
names = list(json.load(open(os.path.join(dm.BODY, "default.mhskel")))["bones"])
weights = np.zeros((len(base[0]), len(names)))
for bone, pairs in json.load(open(os.path.join(dm.BODY, "default_weights.mhw")))["weights"].items():
    pairs = np.array(pairs)
    weights[pairs[:, 0].astype(int), names.index(bone)] = pairs[:, 1]
weights[weights.sum(1) == 0, names.index("root")] = 1.0
weights /= weights.sum(1, keepdims=True)
parts, joints = {}, {}
for title, person in dm.PEOPLE.items():
    parts[title], joints[title] = build(title, person, weights, base)
dm.write_glb(os.path.join(dm.OUT, "window_arms.glb"), parts, "Demo Hill build-window-arm.py")
with open(os.path.join(dm.OUT, "window_arms.json"), "w") as out:
    json.dump(joints, out, indent="\t")
    out.write("\n")
