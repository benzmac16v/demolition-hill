# SPDX-License-Identifier: GPL-3.0-or-later
"""How a driver sits and steers, for build-drivers.py: both hands on the
wheel through its whole turn, upright and thrown each way by a crash, and
feet on floors of any height.

The game's axes, as in crowd_poses.py, but the origin is between the hips, as
CabInterior's `hip` is, and the wheel is where CabInterior puts it.
"""
import math

import numpy as np
from mathutils import Matrix, Vector

from crowd_poses import BONES, PARENT, bent_arm, between, turn

WHEEL, RIM = Vector((0.0, 0.36, -0.45)), 0.175
COLUMN = Vector((0.0, 0.42, 0.9075)).normalized()  # as in car_interior.gdshader
ACROSS = Vector((1.0, 0.0, 0.0))
UP = COLUMN.cross(ACROSS)
# What the shader (photoreal/racer.gdshader) blends: a block of STEERS rows a
# lean, from the wheel hard right to hard left, then FLOORS rows for the legs,
# then the left arm out of the window (see WAVES), a block of GSTEERS rows each.
LEANS = ["upright", "left", "right", "forward", "back"]
STEERS, LOCK = 33, 2.0  # radians of the wheel each way; past that hands just hold on
FLOORS, FLOOR_LOW, FLOOR_HIGH, FLOOR = 9, -0.60, -0.12, -0.24  # of the floor from the hips; FLOOR: as built
GSTEERS = 9
# Bones of the mesh beyond BONES: a finger that's only seen when it's raised,
# and what stays with the car.
FINGER, STAYS = len(BONES), len(BONES) + 1
FINGER_HIDDEN = 0.25  # of its length, tucked in the fist, as the mesh is built
# The left arm on its way out of the window, and out there with the back of the
# hand turned to somebody off to the right and ahead, ahead, aside, behind, and
# behind and to the right: which way the upper arm, forearm and hand point,
# which way the palm faces and how much of the finger is out. The game's axes:
# the car's left is -x, ahead is -z. The elbow goes out over the sill and the
# forearm up and out, so the hand is well clear of the door.
AHEAD = ((-0.74, 0.69, -0.12), (-0.86, 0.45, -0.24), (-0.45, 0.89, -0.08))
BEHIND = ((-0.74, 0.69, 0.12), (-0.86, 0.45, 0.24), (-0.45, 0.89, 0.08))
WAVES = [((-0.54, 0.83, -0.15), (-0.66, 0.24, -0.72), (-0.2, 0.85, -0.5), (0.6, 0.0, 0.8), FINGER_HIDDEN),
         (*AHEAD, (-0.26, 0.0, 0.97), 1.0),
         (*AHEAD, (0.5, 0.0, 0.87), 1.0),
         ((-0.74, 0.69, 0.0), (-0.92, 0.40, 0.0), (-0.45, 0.89, 0.0), (1.0, 0.0, 0.0), 1.0),
         (*BEHIND, (0.5, 0.0, -0.87), 1.0),
         (*BEHIND, (-0.26, 0.0, -0.97), 1.0)]
SHRUG = 28.0  # degrees the left shoulder comes up, to clear the sill
# Whoever's arm is too short to get the wrist this far left of the hips leans
# the shoulder after it, by no more than LEAN_OUT, and past that stretches the
# arm a little, by no more than STRETCH.
WRIST_OUT, LEAN_OUT, STRETCH = -0.73, 0.035, 0.34
GRIP = 0.3  # how far above the middle of the wheel the hands start


def held_to(angle, limit):
    """`angle`, but it comes to rest at `limit`."""
    return limit * math.tanh(angle / limit)


def grips(steer):
    """Where on the rim each hand is, radians from its right-hand side: the
    one that pushes up goes over the top, the other lets the rim slide."""
    right = held_to(steer, 1.6 if steer > 0 else 0.85)
    left = held_to(steer, 1.6 if steer < 0 else 0.85)
    return {"_l": math.pi - GRIP + left, "_r": GRIP + right}


def drive(body, steer=0.0, lean="upright", floor=FLOOR, size=1.0):
    """World turn and place of every bone. `size`: of the body, if the matrices
    are to shrink it a little to fit. Whoever can't reach puts a shoulder
    forward, and then leans, until they can: nobody lets go of the wheel."""
    short = {"_l": 0.0, "_r": 0.0}
    for _ in range(40):
        world, wrists = seated(body, steer, lean, floor, size, short)
        off = {tag: (world[BONES.index("hand" + tag)][1] - wrists[tag][0]).length for tag in short}
        if max(off.values()) < 0.003:
            break
        for tag in short:
            short[tag] += off[tag] * 0.5
    return world


def seated(body, steer, lean, floor, size, short):
    """(the pose, where the wrists were to go). `short`: metres each arm is."""
    aims, bends, wrists, palms = {}, {}, {}, {}
    pitch, roll = {"forward": (13.0, 0.0), "back": (-5.0, 0.0), "left": (1.0, 9.0), "right": (1.0, -9.0)}.get(lean, (0.0, 0.0))
    # Shoulders follow the hands round a little.
    yaw = 5.0 * math.tanh(steer)
    yaw += (short["_r"] - short["_l"]) * 130.0
    pitch += (short["_r"] + short["_l"]) * 90.0
    for tag, side in (("_l", -1), ("_r", 1)):
        bends["clavicle" + tag] = turn(0.0, side * min(24.0, short[tag] * 330.0), 0.0)
    bends["pelvis"] = turn(-15.0)
    for name, share in (("spine_01", 0.35), ("spine_02", 0.35), ("spine_03", 0.3)):
        bends[name] = turn((7.0 + pitch) * share, yaw * share, (roll + yaw * 0.4) * share)
    bends["neck_01"] = turn(6.0 + pitch * 0.8, -yaw * 0.5, roll * 0.5)
    bends["head"] = turn(3.0 + pitch * 0.7, -yaw * 0.5, roll * 0.7)
    wheel = WHEEL / size
    for (tag, angle), side in zip(grips(steer).items(), (-1, 1)):
        out = ACROSS * math.cos(angle) + UP * math.sin(angle)
        thumb = COLUMN.cross(out) * side
        along = (-COLUMN * 0.9 + thumb * 0.3 - out * 0.2).normalized()
        palm = (-out + along * along.dot(out)).normalized()
        wrists[tag] = (wheel + out * (RIM / size) - along * 0.083 - palm * 0.03, (side * 0.75, -1.0, 0.25))
        aims["hand" + tag], palms[tag] = along, palm
    for tag, side in (("_l", -1), ("_r", 1)):
        hip = Vector((side * body.wide, 0.0, 0.0))
        down = floor / size + 0.085
        # As far as the pedals, or as far as the legs go.
        far = -math.sqrt(max((body.thigh + body.calf) ** 2 * 0.92 - down * down, 0.2))
        ankle = Vector((side * 0.13, down, max(far, -0.78 - 0.03 * side)))
        aims["thigh" + tag], aims["calf" + tag] = bent_arm(hip, ankle, body.thigh, body.calf, (side * 0.45, 1.0, -0.3))
        aims["foot" + tag] = Vector((side * 0.15, -0.25, -0.95))
    return body.rotations(aims, bends, Vector((0.0, body.hip_below, 0.0)), wrists, palms), wrists


def wave(body, world, upper, fore, hand, palm, lean=True):
    """`world` with the left arm put out. `lean`: after the hand if need be."""
    out = list(world)
    for name, aim in (("clavicle_l", None), ("upperarm_l", upper), ("lowerarm_l", fore), ("hand_l", hand)):
        i = BONES.index(name)
        p = PARENT[i]
        rotation, position = out[p][0], out[p][1] + out[p][0] @ (body.joints[i] - body.joints[p])
        if aim is None:
            out[i] = (turn(0.0, 0.0, -SHRUG) @ out[i][0], position)
            continue
        along = body.ends[i] - body.joints[i]
        rotation = between(rotation @ along, Vector(aim).normalized()) @ rotation
        if name != "upperarm_l":
            # Half the twist is in the forearm, as Body.rotations has it.
            axis = (rotation @ along).normalized()
            now, want = rotation @ body.palms["_l"], Vector(palm)
            now, want = now - axis * now.dot(axis), want - axis * want.dot(axis)
            if now.length > 1e-4 and want.length > 1e-4:
                angle = math.atan2(axis.dot(now.cross(want)), now.dot(want))
                rotation = Matrix.Rotation(angle * (0.5 if name == "lowerarm_l" else 1.0), 3, axis) @ rotation
        out[i] = (rotation, position)
    upper_at, fore_at, hand_at = (BONES.index(n) for n in ("upperarm_l", "lowerarm_l", "hand_l"))
    if lean:
        short = min(max(out[hand_at][1].x - WRIST_OUT, 0.0), LEAN_OUT)
        for k in range(BONES.index("clavicle_l"), hand_at + 1):
            out[k] = (out[k][0], out[k][1] - Vector((short, 0.0, 0.0)))
        shoulder, elbow, wrist = (out[k][1] for k in (upper_at, fore_at, hand_at))
        short, reach = max(wrist.x - WRIST_OUT, 0.0), max(shoulder.x - wrist.x, 0.05)
        more = min(short / reach, STRETCH)
        elbow_to = elbow + (elbow - shoulder) * more
        out[fore_at] = (out[fore_at][0], elbow_to)
        out[hand_at] = (out[hand_at][0], elbow_to + (wrist - elbow) * (1.0 + more))
    return out


def scaled_about(point, by):
    out = np.eye(4) * by
    out[:3, 3] = np.array(point) * (1.0 - by)
    out[3, 3] = 1.0
    return out


def matrices_of(body, world, size):
    """4x4 from how the body was modelled, for BONES, the finger, which goes
    with the left hand, and one that stays put."""
    out = [np.eye(4)] * (STAYS + 1)
    for i, ((rotation, position), joint) in enumerate(zip(world, body.joints)):
        offset = position - rotation @ joint
        out[i] = np.array([[*(rotation[r] * size), offset[r] * size] for r in range(3)] + [[0, 0, 0, 1]])
    out[FINGER] = out[BONES.index("hand_l")]
    return np.array(out)


def motions(body, size, knuckle):
    """(the pose the mesh is built in, [row, bone, 3, 4] from that pose).
    `knuckle`: of the left middle finger, as modelled."""
    built = matrices_of(body, drive(body, size=size), size)
    back = np.linalg.inv(built)
    worlds = [drive(body, LOCK * (k / (STEERS - 1) * 2 - 1), lean, size=size) for lean in LEANS for k in range(STEERS)]
    worlds += [drive(body, floor=FLOOR_LOW + (FLOOR_HIGH - FLOOR_LOW) * k / (FLOORS - 1), size=size) for k in range(FLOORS)]
    rows = [matrices_of(body, world, size) @ back for world in worlds]
    # The torso and the right arm go on steering: only the left arm is taken
    # from these.
    held = [drive(body, LOCK * (k / (GSTEERS - 1) * 2 - 1), size=size) for k in range(GSTEERS)]
    at = built[FINGER][:3] @ np.array([*knuckle, 1.0])
    for upper, fore, hand, palm, out in WAVES:
        for world in held:
            row = matrices_of(body, wave(body, world, upper, fore, hand, palm, out == 1.0), size) @ back
            row[FINGER] = row[FINGER] @ scaled_about(at, out / FINGER_HIDDEN)
            rows.append(row)
    return built, np.array(rows)[:, :, :3].astype(np.float32)
