# SPDX-License-Identifier: GPL-3.0-or-later
"""Gives people built before their twist bones, without building them again.

Usage: python3 reskin-crowd.py <folder of person_N.glb and crowd_*.json>

build-crowd.py now shares the skin of every upper arm, forearm and thigh with
a twist bone (crowd_twist.py) as it writes a person. This does the same to the
person_N.glb files written before that, in place: only the four bone numbers
(the second texture places) and their shares (the colours) of each corner
change. People who have theirs already are left alone.
"""
import json
import pathlib
import struct
import sys

import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import crowd_twist  # noqa: E402

# As crowd_poses.py, which needs Blender to read.
BONES = ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "head", "clavicle_l", "upperarm_l", "lowerarm_l", "hand_l",
         "clavicle_r", "upperarm_r", "lowerarm_r", "hand_r", "thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r"]
PROPS = 2


def reskin(path, joints):
    """True if `path` was changed."""
    data = bytearray(path.read_bytes())
    length = struct.unpack_from("<I", data, 12)[0]
    told = json.loads(data[20:20 + length])
    start = 20 + length + 8
    first = len(BONES) + PROPS

    def view(accessor, kind, width):
        entry = told["accessors"][accessor]
        at = start + told["bufferViews"][entry["bufferView"]].get("byteOffset", 0)
        return at, np.frombuffer(data, dtype=kind, count=entry["count"] * width, offset=at).reshape(-1, width)

    changed = False
    for mesh in told["meshes"]:
        attributes = mesh["primitives"][0]["attributes"]
        _, points = view(attributes["POSITION"], "<f4", 3)
        bones_at, packed = view(attributes["TEXCOORD_1"], "<f4", 2)
        shares_at, shares = view(attributes["COLOR_0"], "<u2", 4)
        packed = np.floor(packed.astype(np.float64) * 1024.0).astype(int)
        bones = np.stack([packed[:, 0] % 32, packed[:, 0] // 32, packed[:, 1] % 32, packed[:, 1] // 32], axis=1)
        if (bones >= first).any():
            continue
        weights = np.zeros((len(points), first))
        np.add.at(weights, (np.arange(len(points))[:, None], bones), shares / 65535.0)
        weights /= np.maximum(weights.sum(axis=1, keepdims=True), 1e-6)
        most, share = crowd_twist.four(crowd_twist.shared(points.astype(np.float64), weights, joints, BONES, first))
        again = np.stack([(most[:, 0] + 32 * most[:, 1] + 0.5) / 1024.0, (most[:, 2] + 32 * most[:, 3] + 0.5) / 1024.0], axis=1)
        data[bones_at:bones_at + again.size * 4] = again.astype("<f4").tobytes()
        data[shares_at:shares_at + share.size * 2] = np.round(np.clip(share, 0, 1) * 65535).astype("<u2").tobytes()
        changed = True
    if changed:
        path.write_bytes(data)
    return changed


if __name__ == "__main__":
    folder = pathlib.Path(sys.argv[1])
    for crowd in sorted(folder.glob("crowd_*.json")):
        for person in json.loads(crowd.read_text())["people"]:
            number = int(person["number"])
            done = reskin(folder / f"person_{number}.glb", np.array(person["joints"], dtype=np.float64))
            print("person", number, "reskinned" if done else "had twist bones already")
