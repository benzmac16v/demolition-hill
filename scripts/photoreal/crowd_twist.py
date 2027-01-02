# SPDX-License-Identifier: GPL-3.0-or-later
"""Twist bones for the crowd and the drivers: plain numpy, so build-crowd.py
and reskin-crowd.py share it.

MakeHuman's game rig has one bone for an upper arm, a forearm and a thigh. A
limb that turns about its own length then turns all at once at the joint, and
the skin there wrings like a sweet wrapper. Each of those gets a second bone
that takes the turn at one end only, and the skin between goes gradually from
the one to the other by where along the limb it is.
"""
import numpy as np

# After the props, in this order (person.gdshader, crowd_poses.py).
TWISTS = ["upperarm_twist_l", "upperarm_twist_r", "lowerarm_twist_l", "lowerarm_twist_r", "thigh_twist_l", "thigh_twist_r"]
# What each shares the skin of, the joint at that one's far end, and whether
# the twist bone has the near end (shoulder, hip) or the far one (wrist).
SHARES = {"upperarm_twist": ("upperarm", "lowerarm", True), "lowerarm_twist": ("lowerarm", "hand", False), "thigh_twist": ("thigh", "calf", True)}
# Parts of the way along that are all one bone's.
ENDS = (0.08, 0.92)


def along(points, start, end):
    """0 at `start` of a limb to 1 at its `end`, eased, for every point."""
    way = np.asarray(end, dtype=np.float64) - start
    t = np.clip(((points - start) @ way / max(float(way @ way), 1e-9) - ENDS[0]) / (ENDS[1] - ENDS[0]), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def shared(points, weights, joints, bones, first):
    """`weights` [points, bones so far] with a column more for each of TWISTS,
    from column `first`. `joints`: where each of `bones` begins, as modelled."""
    out = np.zeros((len(points), first + len(TWISTS)))
    out[:, : weights.shape[1]] = weights
    for k, twist in enumerate(TWISTS):
        limb, far, near_end = SHARES[twist[:-2]]
        tag = twist[-2:]
        bone = bones.index(limb + tag)
        t = along(points, joints[bone], joints[bones.index(far + tag)])
        share = (1.0 - t) if near_end else t
        out[:, first + k] = weights[:, bone] * share
        out[:, bone] = weights[:, bone] * (1.0 - share)
    return out


def four(weights):
    """The four bones that count most for every point, and their shares."""
    most = np.argsort(-weights, axis=1)[:, :4]
    share = np.take_along_axis(weights, most, axis=1)
    return most, share / np.maximum(share.sum(axis=1, keepdims=True), 1e-6)
