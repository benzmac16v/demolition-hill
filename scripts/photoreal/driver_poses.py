# SPDX-License-Identifier: GPL-3.0-or-later
"""How a driver sits and steers, for build-drivers.py: both hands on the
wheel through its whole turn, upright and thrown each way by a crash, and
feet on floors of any height.

The game's axes, as in crowd_poses.py, but the origin is between the hips, as
CabInterior's `hip` is, and the wheel is where CabInterior puts it.
"""
import math

import numpy as np
from mathutils import Vector

from crowd_poses import BONES, bent_arm, turn

WHEEL, RIM = Vector((0.0, 0.36, -0.45)), 0.175
COLUMN = Vector((0.0, 0.42, 0.9075)).normalized()  # as in car_interior.gdshader
ACROSS = Vector((1.0, 0.0, 0.0))
UP = COLUMN.cross(ACROSS)
# What the shader (photoreal/racer.gdshader) blends: a block of STEERS rows a
# lean, from the wheel hard right to hard left, then FLOORS rows for the legs.
LEANS = ["upright", "left", "right", "forward", "back"]
STEERS, LOCK = 33, 2.0  # radians of the wheel each way; past that hands just hold on
FLOORS, FLOOR_LOW, FLOOR_HIGH, FLOOR = 9, -0.60, -0.12, -0.24  # of the floor from the hips; FLOOR: as built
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


def matrices_of(body, world, size):
    """4x4 from how the body was modelled, for BONES and one that stays put."""
    out = [np.eye(4)] * (len(BONES) + 1)
    for i, ((rotation, position), joint) in enumerate(zip(world, body.joints)):
        offset = position - rotation @ joint
        out[i] = np.array([[*(rotation[r] * size), offset[r] * size] for r in range(3)] + [[0, 0, 0, 1]])
    return np.array(out)


def motions(body, size):
    """(the pose the mesh is built in, [row, bone, 3, 4] from that pose)"""
    built = matrices_of(body, drive(body, size=size), size)
    back = np.linalg.inv(built)
    worlds = [drive(body, LOCK * (k / (STEERS - 1) * 2 - 1), lean, size=size) for lean in LEANS for k in range(STEERS)]
    worlds += [drive(body, floor=FLOOR_LOW + (FLOOR_HIGH - FLOOR_LOW) * k / (FLOORS - 1), size=size) for k in range(FLOORS)]
    rows = np.array([matrices_of(body, world, size) @ back for world in worlds])
    return built, rows[:, :, :3].astype(np.float32)
