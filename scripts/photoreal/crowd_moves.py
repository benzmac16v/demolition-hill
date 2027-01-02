# SPDX-License-Identifier: GPL-3.0-or-later
"""How the crowd gets from one thing it does to another, for build-crowd.py.

Everything starts and ends at one of two rests, sitting with the hands in the
lap or standing with them down, so the game can put moves end to end and never
has to mix two poses (mixing matrices shortens and flattens limbs). A move is a
row of bone matrices a frame:
  loops     what somebody does for a while; its first row comes again at the end
  takes     from a rest into that, and backwards out of it again
  gestures  something they do once, out of a loop and back into it
"""
import math

import numpy as np
from mathutils import Vector

import crowd_poses
from crowd_poses import BONES, FRAMES, HOLDS, LIT_AS, PARENT, bent_arm, between, posed

SIT, STAND = "sit_lap", "stand"
IDLE = ["sit_knees", "sit_lap", "sit_drink", "sit_folded", "sit_talk", "sit_phone", "sit_chin", "sit_back", "sit_ankle", "sit_film",
        "stand", "stand_folded", "stand_drink", "stand_hips", "stand_film"]
CHEERS = ["cheer_arms", "cheer_fist", "cheer_clap", "cheer_yell", "cheer_point", "cheer_head"]
ROUSED = ["sit_clap", "sit_fist", "sit_gasp"] + CHEERS
# Hands go this far before the rest: things are picked up first.
REACH = {"sit": "sit_reach", "sta": "stand_reach"}


def eased(u):
    """Starts and stops as people do: with no jerk."""
    u = max(0.0, min(1.0, u))
    return u * u * u * (u * (u * 6 - 15) + 10)


def over(u, start, end):
    return eased((u - start) / (end - start))


def there_and_back(u, up, down):
    """0, 1 between `up` and `down` (parts of the whole), 0."""
    return over(u, 0.0, up) * (1.0 - over(u, down, 1.0))


def locals_of(world):
    return [(r if PARENT[i] < 0 else world[PARENT[i]][0].transposed() @ r).to_quaternion() for i, (r, _) in enumerate(world)]


def when(name, rises):
    """Which part of a take a bone moves in: the back leads and hands trail."""
    if name.startswith("clavicle"):
        return 0.05, 0.85
    if name.startswith("upperarm"):
        return (0.2, 0.92) if rises else (0.04, 0.9)
    if name.startswith("lowerarm"):
        return (0.25, 0.97) if rises else (0.08, 0.96)
    if name.startswith("hand"):
        return (0.3, 1.0) if rises else (0.12, 1.0)
    if name in ("neck_01", "head"):
        return 0.1, 0.95
    return 0.0, 0.9


def part_way(body, a, b, u, rises=False):
    """Between two poses, every limb as long as it is and the feet on the
    step. `rises`: gets up, weight over the feet first and then up."""
    from_, to = locals_of(a), locals_of(b)
    pelvis = a[0][1].lerp(b[0][1], over(u, 0.0, 0.9))
    lean = 0.0
    if rises:
        across, up = over(u, 0.0, 0.72), over(u, 0.16, 0.95)
        pelvis = Vector((a[0][1].x + (b[0][1].x - a[0][1].x) * across, a[0][1].y + (b[0][1].y - a[0][1].y) * up, a[0][1].z + (b[0][1].z - a[0][1].z) * across))
        lean = math.sin(math.pi * over(u, 0.0, 0.85))
    out = []
    for i, name in enumerate(BONES):
        p = PARENT[i]
        turned = from_[i].slerp(to[i], over(u, *when(name, rises))).to_matrix()
        if lean:
            bow = {"pelvis": 20.0, "spine_01": 8.0, "spine_02": 6.0, "neck_01": -8.0, "head": -14.0}.get(name)
            if bow:
                turned = turned @ crowd_poses.turn(bow * lean)
        if p < 0:
            out.append((turned, pelvis))
        else:
            out.append((out[p][0] @ turned, out[p][1] + out[p][0] @ (body.joints[i] - body.joints[p])))
    for side, tag in ((-1, "_l"), (1, "_r")):
        thigh, calf, foot = (BONES.index(n + tag) for n in ("thigh", "calf", "foot"))
        start, end = a[foot][1], b[foot][1]
        far = (end - start).length
        # One foot, then the other, and a step is lifted.
        s = over(u, *((0.0, 0.75) if side < 0 else (0.2, 0.95))) if far > 0.02 else over(u, 0.0, 0.9)
        ankle = start.lerp(end, s) + Vector((0.0, min(0.05, far * 0.35) * math.sin(math.pi * s), 0.0))
        bend = lambda w: (w[calf][1] - (w[thigh][1] + w[foot][1]) * 0.5)
        poles = [bend(w) if bend(w).length > 0.01 else Vector((0.1 * side, 0.0, -1.0)) for w in (a, b)]
        pole = poles[0].normalized().lerp(poles[1].normalized(), over(u, 0.0, 0.9))
        hip = out[thigh][1]
        upper, lower = (body.joints[calf] - body.joints[thigh]).length, (body.joints[foot] - body.joints[calf]).length
        knee, shin = bent_arm(hip, ankle, upper, lower, pole)
        for bone, way, at in ((thigh, knee, hip), (calf, shin, hip + knee)):
            # Turned about its own length as it would have been, then aimed.
            rotation = out[bone][0]
            out[bone] = (between(rotation @ (body.ends[bone] - body.joints[bone]), way) @ rotation, at)
        sole = a[foot][0].to_quaternion().slerp(b[foot][0].to_quaternion(), s).to_matrix()
        out[foot] = (sole, hip + knee + shin)
    return out


def listed():
    """Every move: [name, kind, rows, seconds, lit as at its start, at its end]."""
    lit = lambda clip: LIT_AS.get(clip, clip)
    moves = [[c, "loop", FRAMES, 14.0, c, c] for c in IDLE]
    moves += [[c, "loop", 72, 2.45, lit(c), lit(c)] for c in ROUSED]
    for c in IDLE + ROUSED:
        for rest in (SIT, STAND):
            up, rises = not c.startswith("sit"), rest == SIT
            if c == rest or (rest == STAND and not up) or (rises and up and c in IDLE and c != STAND):
                continue
            rises = rises and up
            picks = c in HOLDS
            moves.append(["%s>%s" % (rest, c), "take", 40 if picks else 38 if rises else 28, 1.9 if picks else 1.6 if rises else 1.1, rest, lit(c)])
    for name, clip, rows, seconds in (("sip", "sit_drink", 56, 3.0), ("sip_up", "stand_drink", 56, 3.0), ("show", "sit_talk", 72, 3.6), ("point", "sit_lap", 52, 2.6),
                                      ("face", "sit_lap", 60, 3.0), ("shift", "sit_lap", 48, 2.4)):
        moves.append([name, "gesture", rows, seconds, clip, clip])
    return moves


def frames_of(body, own, name, kind, rows):
    """The world of every bone, and what's held, row by row."""
    if kind == "loop":
        return [(posed(body, name, FRAMES * k / rows, own), HOLDS.get(name)) for k in range(rows)]
    out = []
    steps = [k / (rows - 1) for k in range(rows)]
    if kind == "take":
        rest, clip = name.split(">")
        a, b = posed(body, rest, 0, own), posed(body, clip, 0, own)
        if clip not in HOLDS:
            return [(part_way(body, a, b, u, rest == SIT and not clip.startswith("sit")), None) for u in steps]
        reach = posed(body, REACH[clip[:3]], 0, own)
        for u in steps:
            first = u < 0.45
            out.append((part_way(body, a, reach, u / 0.45) if first else part_way(body, reach, b, (u - 0.45) / 0.55), None if first else HOLDS[clip]))
        return out
    clip = {"sip": "sit_drink", "sip_up": "stand_drink", "show": "sit_talk"}.get(name, SIT)
    for u in steps:
        if name.startswith("sip"):
            out.append((posed(body, clip, 0, own, sip=there_and_back(u, 0.36, 0.6)), HOLDS[clip]))
        elif name == "show":
            beat = 0.5 + 0.5 * math.sin(math.tau * 2.5 * u) * math.sin(math.pi * u)
            out.append((posed(body, clip, 0, own, show=there_and_back(u, 0.28, 0.68), beat=beat), None))
        else:
            much = there_and_back(u, *{"point": (0.34, 0.66), "face": (0.33, 0.66), "shift": (0.45, 0.5)}[name])
            # Backwards on the way back, so each bone is where it was.
            out.append((part_way(body, posed(body, SIT, 0, own), posed(body, "sit_" + name, 0, own), _undone(much)), None))
    return out


def _undone(y):
    """The u that eased(u) makes y of: a gesture is eased once, not twice."""
    low, high = 0.0, 1.0
    for _ in range(30):
        mid = (low + high) / 2
        low, high = (mid, high) if eased(mid) < y else (low, mid)
    return (low + high) / 2


def table():
    """What the game is told: each move's name, kind, seconds, which row it
    starts on, how many it has, and whose light it borrows."""
    told, first = [], 0
    for name, kind, rows, seconds, a, b in listed():
        whole = rows + (kind == "loop")
        told.append({"name": name, "kind": kind, "seconds": seconds, "first": first, "rows": whole, "lit": [crowd_poses.CLIPS.index(a), crowd_poses.CLIPS.index(b)]})
        first += whole
    return told


def all_rows(body, own):
    """[row, bone, 2, 4], in the order of table(): Body.packed for every row.
    A quaternion and its opposite are the same turn; each is written on the
    side of the row before, so the game can mix neighbouring rows."""
    out = []
    for name, kind, rows, *_ in listed():
        made = [body.packed(world, held) for world, held in frames_of(body, own, name, kind, rows)]
        out += made + (made[:1] if kind == "loop" else [])
    out = np.array(out, dtype=np.float32)
    for row in range(1, len(out)):
        against = np.einsum("bk,bk->b", out[row, :, 0], out[row - 1, :, 0]) < 0.0
        out[row, against, 0] *= -1.0
    return out


def stills(body, own):
    """[clip, bone, 3, 4]: each clip as the light and the far pictures see it."""
    return np.array([body.skins(posed(body, clip, 8, own), HOLDS.get(clip)) for clip in crowd_poses.CLIPS], dtype=np.float32)
