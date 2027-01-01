# SPDX-License-Identifier: GPL-3.0-or-later
"""A small binary glTF writer: one node per part, no materials (the game puts
its own on)."""
import json
import struct

import numpy as np


def write_glb(path, parts, generator):
    """`parts` is {name: (positions, normals, colours 0-1, texture places,
    triangles wound counter-clockwise from outside, then any more sets of
    texture places)}."""
    buffers, views, accessors, meshes, nodes = [], [], [], [], []

    def accessor(data, kind, target, component, normalized=False, bounds=False):
        raw = data.tobytes()
        at = sum(len(b) for b in buffers)
        raw += b"\0" * (-len(raw) % 4)
        buffers.append(raw)
        views.append({"buffer": 0, "byteOffset": at, "byteLength": len(raw), "target": target})
        entry = {"bufferView": len(views) - 1, "componentType": component, "count": len(data), "type": kind}
        if normalized:
            entry["normalized"] = True
        if bounds:
            entry["min"], entry["max"] = data.min(0).tolist(), data.max(0).tolist()
        accessors.append(entry)
        return len(accessors) - 1

    total = [0, 0]
    for name, (p, n, c, uv, tri, *more) in parts.items():
        print(f"{name:12s} {len(p):6d} vertices {len(tri):6d} triangles")
        total[0] += len(p)
        total[1] += len(tri)
        attributes = {
            "POSITION": accessor(p.astype("<f4"), "VEC3", 34962, 5126, bounds=True),
            "NORMAL": accessor(n.astype("<f4"), "VEC3", 34962, 5126),
            "TEXCOORD_0": accessor(uv.astype("<f4"), "VEC2", 34962, 5126),
            "COLOR_0": accessor(np.round(np.clip(c, 0, 1) * 65535).astype("<u2"), "VEC4", 34962, 5123, True),
            **{"TEXCOORD_%d" % (k + 1): accessor(extra.astype("<f4"), "VEC2", 34962, 5126) for k, extra in enumerate(more)},
        }
        meshes.append({"name": name, "primitives": [{"attributes": attributes, "indices": accessor(tri.astype("<u2").ravel(), "SCALAR", 34963, 5123) if len(p) < 65535 else accessor(tri.astype("<u4").ravel(), "SCALAR", 34963, 5125)}]})
        nodes.append({"name": name, "mesh": len(meshes) - 1})
    print("total", *total)
    blob = b"".join(buffers)
    head = json.dumps({"asset": {"version": "2.0", "generator": generator}, "scene": 0, "scenes": [{"nodes": list(range(len(nodes)))}], "nodes": nodes,
                       "meshes": meshes, "accessors": accessors, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}).encode()
    head += b" " * (-len(head) % 4)
    with open(path, "wb") as out:
        out.write(struct.pack("<III", 0x46546C67, 2, 28 + len(head) + len(blob)))
        out.write(struct.pack("<II", len(head), 0x4E4F534A) + head)
        out.write(struct.pack("<II", len(blob), 0x004E4942) + blob)
