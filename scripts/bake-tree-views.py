# SPDX-License-Identifier: GPL-3.0-or-later
"""Pictures of a scanned tree from sixteen sides, for the far-off trees of the
photoreal ground (PhotoTrees): a real one has millions of leaves, and none of
them is ever nearer than 60 metres.

usage: blender -t 4 -b -P bake-tree-views.py -- MODEL OBJECT OUTPUT_DIR [bare]

MODEL is Poly Haven's .gltf or .blend; OBJECT the tree in it, or "-" for the
first; "bare" takes its leaves off. Writes, each four by four views of 512 pixels:
  look.png    colour and coverage
  shape.png   the way it faces in tree space (octahedral, in red and green) and
              how much light gets in there (blue)
Prints how wide a view is for the height of the tree.
"""
import math
import sys
from pathlib import Path

import mathutils
import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
import scanned_tree

VIEWS, COLUMNS, SIZE = 16, 4, 512
model, wanted, output, *bare = sys.argv[sys.argv.index("--") + 1:]
output = Path(output)
output.mkdir(parents=True, exist_ok=True)

scene_tree = scanned_tree.open_tree(model, wanted)
at_home = scanned_tree.frame(scene_tree)
if bare:  # after measuring it, so it's as big as it is in leaf
    scanned_tree.undress(scene_tree)
low, middle, reach, tall, side, core = (at_home[k] for k in ("low", "middle", "reach", "tall", "side", "core"))
eye = scanned_tree.set_up_pictures(SIZE, tall * 0.14)
eye.data.ortho_scale = side
eye.data.clip_end = side * 10

look = np.zeros((SIZE * COLUMNS, SIZE * COLUMNS, 4), np.float32)
shape = np.zeros((SIZE * COLUMNS, SIZE * COLUMNS, 4), np.float32)
shape[..., 3] = 1.0
grid = (np.arange(SIZE) + 0.5) / SIZE - 0.5
for view in range(VIEWS):
    # View 0 is seen from +Z in Godot, which is -Y in Blender, then on round
    # toward +X.
    turn = math.tau * view / VIEWS
    toward = mathutils.Vector((math.sin(turn), -math.cos(turn), 0.0))
    aim = mathutils.Vector((middle[0], middle[1], low + side * 0.5))
    eye.location = aim + toward * side * 3
    eye.rotation_euler = (-toward).to_track_quat("-Z", "Y").to_euler()
    seen = scanned_tree.take_picture(output / "view.exr")
    alpha, colour, normal, light = (seen[k] for k in ("alpha", "colour", "normal", "light"))
    # Half the leaf's own way, half the crown's: single leaves are too small to
    # see from there, and shading by them alone looks like noise.
    right = np.array([math.cos(turn), math.sin(turn), 0.0])
    at = aim_at = np.array(aim)[None, None] + grid[None, :, None] * side * right + np.dstack([np.zeros((SIZE, SIZE, 2)), np.repeat(-grid[:, None], SIZE, 1)]) * side
    out = (at - core) / np.array([reach, reach, tall * 0.42])
    depth = np.sqrt(np.maximum(1.0 - (out ** 2).sum(-1, keepdims=True), 0.0))
    out = out + depth * np.array(toward)
    out /= np.maximum(np.linalg.norm(out, axis=-1, keepdims=True), 1e-3)
    normal = normal * 0.55 + out * 0.6
    normal /= np.maximum(np.linalg.norm(normal, axis=-1, keepdims=True), 1e-3)
    octa = scanned_tree.octahedral(normal)
    row, column = divmod(view, COLUMNS)
    where = (slice(row * SIZE, (row + 1) * SIZE), slice(column * SIZE, (column + 1) * SIZE))
    look[where] = np.dstack([np.clip(colour, 0, 1), alpha])
    shape[where] = np.dstack([octa * 0.5 + 0.5, np.clip(light, 0, 1), np.ones((SIZE, SIZE))])

scanned_tree.save_pictures(look, shape, output)
solid = look[..., 3] > 0.5
print("%s: a view is %.3f of the height wide, mean colour %s" % (output.name, side / tall, (look[..., :3][solid] ** 2.2).mean(0).round(3)))
