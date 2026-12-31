# SPDX-License-Identifier: GPL-3.0-or-later
"""A scanned tree light enough to stand beside the track (PhotoTrees): its own
trunk and limbs with far fewer triangles, and for its millions of leaves
pictures of clumps of them, hung where the scan has leaves.

usage: blender -t 4 -b -P build-near-trees.py -- MODEL OBJECT OUTPUT_DIR [bare] [CLUMPS]

MODEL, OBJECT and bare are as for bake-tree-views.py; a bare tree has clumps of
twigs for its leaves. CLUMPS is how many to hang, 420 if left out. Writes:
  mesh.glb    one metre tall, standing where the tree in the pictures stands.
              UV2 is what a triangle is (0 leaves, 1 trunk, 2 branches) and how
              much light gets there.
  look.png    four by two clumps of leaves: colour and coverage
  shape.png   which way the leaves in them face on the card (octahedral, in red
              and green) and how much light gets in there (blue)
"""
import math
import random
import sys
from pathlib import Path

import bpy
import mathutils
import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
import scanned_tree

COLUMNS, ROWS, SIZE = 4, 2, 512
CLUMPS, TRUNK_FACES, BRANCH_FACES = 420, 2600, 2600
model, wanted, output, *more = sys.argv[sys.argv.index("--") + 1:]
bare = "bare" in more
CLUMPS = next((int(word) for word in more if word.isdigit()), CLUMPS)
output = Path(output)
output.mkdir(parents=True, exist_ok=True)
chance = random.Random(4)

tree = scanned_tree.open_tree(model, wanted)
home = scanned_tree.frame(tree)
points, tall, core = home["points"], home["tall"], home["core"]
foot = np.array([home["middle"][0], home["middle"][1], home["low"]])
data = tree.data
data.calc_loop_triangles()
triangles = np.empty(len(data.loop_triangles) * 3, np.int32)
data.loop_triangles.foreach_get("vertices", triangles)
triangles = triangles.reshape(-1, 3)
loops = np.empty(len(data.loop_triangles) * 3, np.int32)
data.loop_triangles.foreach_get("loops", loops)
if data.uv_layers.active:
    uvs = np.empty(len(data.loops) * 2, np.float32)
    data.uv_layers.active.data.foreach_get("uv", uvs)
    uvs = uvs.reshape(-1, 2)
else:  # the .blend files keep them as plain vectors
    uvs = np.empty(len(data.loops) * 3, np.float32)
    data.attributes["UVMap"].data.foreach_get("vector", uvs)
    uvs = uvs.reshape(-1, 3)[:, :2]
uvs = uvs[loops].reshape(-1, 3, 2)
wears = np.empty(len(data.loop_triangles), np.int32)
data.loop_triangles.foreach_get("material_index", wears)


names = [m.name if m else "" for m in data.materials]
sorts = np.array([scanned_tree.sort_of(n) for n in names])[wears]
if bare:
    kept = sorts != 0
    triangles, uvs, wears, sorts = triangles[kept], uvs[kept], wears[kept], sorts[kept]

# What hangs together: each leaf and each branch is a piece of its own.
piece = np.arange(len(points))
while True:
    lowest, before = piece[triangles].min(1), piece.copy()
    np.minimum.at(piece, triangles.ravel(), np.repeat(lowest, 3))
    piece = piece[piece]
    if (piece == before).all():
        break
_, piece = np.unique(piece[triangles[:, 0]], return_inverse=True)
corners = points[triangles]
centre = np.zeros((piece.max() + 1, 3))
for axis in range(3):
    centre[:, axis] = np.bincount(piece, corners[:, :, axis].mean(1)) / np.bincount(piece)
first = np.unique(piece, return_index=True)[1]
sort_of_piece = sorts[first]
# Where there's something to hang: the leaves, or in winter the twigs.
leaves = centre[sort_of_piece == (2 if bare else 0)]


def mesh_of(faces, title: str):
    """Those triangles as an object."""
    used, index = np.unique(triangles[faces], return_inverse=True)
    made = bpy.data.meshes.new(title)
    made.from_pydata(points[used].tolist(), [], index.reshape(-1, 3).tolist())
    made.uv_layers.new(name="UVMap").data.foreach_set("uv", uvs[faces].astype(np.float32).ravel())
    for painted in data.color_attributes:  # some materials multiply by it
        white = made.color_attributes.new(painted.name, "FLOAT_COLOR", "POINT")
        white.data.foreach_set("color", np.ones(len(used) * 4, np.float32))
    for material in data.materials:
        made.materials.append(material)
    made.polygons.foreach_set("material_index", wears[faces])
    thing = bpy.data.objects.new(title, made)
    bpy.context.scene.collection.objects.link(thing)
    return thing


# --- Where the clumps hang: one for each box that has leaves in it -------------
small, large = tall * 0.01, tall * 0.5
for _ in range(24):
    cell = math.sqrt(small * large)
    boxes, box_of, counts = np.unique(np.floor(leaves / cell).astype(np.int64), axis=0, return_inverse=True, return_counts=True)
    enough = counts > np.median(counts) * 0.12
    if enough.sum() > CLUMPS:
        small = cell
    else:
        large = cell
box_of = box_of.ravel()
hang = np.stack([np.bincount(box_of, leaves[:, i]) / counts for i in range(3)], 1)[enough]
full = counts[enough]
card = cell * 1.9
print("%d clumps of %.2f of the height" % (len(hang), card / tall))

# --- The pictures ----------------------------------------------------------------
tree.hide_render = True
eye = scanned_tree.set_up_pictures(SIZE, card * 0.3)
eye.data.ortho_scale = card
eye.data.clip_end = card * 10
look = np.zeros((SIZE * ROWS, SIZE * COLUMNS, 4), np.float32)
shape = np.ones((SIZE * ROWS, SIZE * COLUMNS, 4), np.float32)
order = np.argsort(full)
chosen = [order[int(len(order) * share)] for share in np.linspace(0.55, 0.97, COLUMNS * ROWS)]
for number, which in enumerate(chosen):
    middle = hang[which]
    near = np.linalg.norm((centre - middle), axis=1) < card * 0.42
    near &= sort_of_piece != 1
    clump = mesh_of(near[piece], "Clump")
    out = middle - core
    out = mathutils.Vector((out[0], out[1], max(out[2], 0.0) + card * 0.3)).normalized()
    eye.location = mathutils.Vector(middle) + out * card * 4
    eye.rotation_euler = (-out).to_track_quat("-Z", "Y").to_euler()
    bpy.context.view_layer.update()
    turned = np.array(eye.matrix_world.to_3x3())
    seen = scanned_tree.take_picture(output / "view.exr")
    bpy.data.objects.remove(clump, do_unlink=True)
    # As the card has it: right, up, and out toward the camera.
    normal = seen["normal"] @ turned
    normal = np.where(normal[..., 2:3] < 0, -normal, normal) + np.array([0.0, 0.0, 0.2])
    normal /= np.maximum(np.linalg.norm(normal, axis=-1, keepdims=True), 1e-3)
    # octahedral() swaps Blender's axes for Godot's: here "up" is out of the card.
    octa = scanned_tree.octahedral(normal)
    row, column = divmod(number, COLUMNS)
    where = (slice(row * SIZE, (row + 1) * SIZE), slice(column * SIZE, (column + 1) * SIZE))
    look[where] = np.dstack([np.clip(seen["colour"], 0, 1), seen["alpha"]])
    shape[where] = np.dstack([octa * 0.5 + 0.5, np.clip(seen["light"], 0, 1), np.ones((SIZE, SIZE))])
scanned_tree.save_pictures(look, shape, output)

# --- The wood ----------------------------------------------------------------------
reach = np.array([home["reach"], home["reach"], tall * 0.42])


def openness(at):
    """How much light gets there: little deep in the crown."""
    away = np.linalg.norm((at - core) / reach, axis=-1)
    return np.clip(0.3 + 0.75 * away ** 1.5, 0.0, 1.0)


def fewer(thing, faces: int):
    if len(thing.data.polygons) > faces:
        less = thing.modifiers.new("less", "DECIMATE")
        less.ratio = faces / len(thing.data.polygons)
        with bpy.context.temp_override(object=thing, active_object=thing, selected_objects=[thing]):
            bpy.ops.object.modifier_apply(modifier="less")


parts = []
extent = np.zeros(len(centre))
np.maximum.at(extent, piece, np.linalg.norm(corners.mean(1) - centre[piece], axis=1))
for sort, faces, most in ((1, TRUNK_FACES, 24), (2, BRANCH_FACES, 160)):
    ours = np.where(sort_of_piece == sort)[0]
    if len(ours) == 0:
        continue
    longest = np.zeros(len(centre), bool)
    longest[ours[np.argsort(-extent[ours])[:most]]] = True
    wood = mesh_of(longest[piece], "Wood%d" % sort)
    fewer(wood, faces)
    for polygon in wood.data.polygons:
        polygon.use_smooth = True
    second = wood.data.uv_layers.new(name="Light")
    spots = np.empty(len(wood.data.vertices) * 3, np.float32)
    wood.data.vertices.foreach_get("co", spots)
    light = openness(spots.reshape(-1, 3))
    corner = np.empty(len(wood.data.loops), np.int32)
    wood.data.loops.foreach_get("vertex_index", corner)
    # glTF counts v from the top.
    second.data.foreach_set("uv", np.stack([np.full(len(corner), float(sort)), 1.0 - light[corner]], 1).astype(np.float32).ravel())
    parts.append(wood)

# --- The leaves: two cards crossing for each clump ---------------------------------
places, faces, card_uvs, facing = [], [], [], []
for at, count in zip(hang, full):
    out = mathutils.Vector((at - core) / reach)
    size = card * 0.5 * min(max((count / np.median(full)) ** 0.3, 0.7), 1.25)
    for turn in (0.0, 1.0):
        aim = (out.normalized() + mathutils.Vector([chance.gauss(0.0, 0.45) for _ in range(3)])).normalized()
        if turn:
            aim = aim.cross(mathutils.Vector((chance.gauss(0, 1), chance.gauss(0, 1), chance.gauss(0, 1)))).normalized()
        basis = aim.to_track_quat("Z", "Y").to_matrix() @ mathutils.Matrix.Rotation(chance.uniform(-0.5, 0.5), 3, "Z")
        number = chance.randrange(COLUMNS * ROWS)
        row, column = divmod(number, COLUMNS)
        start = len(places)
        for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            places.append(mathutils.Vector(at) + basis @ mathutils.Vector((x * size, y * size, 0.0)))
            card_uvs.append(((column + 0.5 + x * 0.495) / COLUMNS, 1.0 - (row + 0.5 - y * 0.495) / ROWS))
            # Lit as part of the crown, not each card by itself.
            facing.append((out.normalized() + 0.35 * (places[-1] - mathutils.Vector(at)) / size).normalized())
        faces.append((start, start + 1, start + 2, start + 3))
made = bpy.data.meshes.new("Leaves")
made.from_pydata([tuple(p) for p in places], [], faces)
made.uv_layers.new(name="UVMap").data.foreach_set("uv", np.array(card_uvs, np.float32).ravel())
light = openness(np.array(places))
made.uv_layers.new(name="Light").data.foreach_set("uv", np.stack([np.zeros(len(light)), 1.0 - light], 1).astype(np.float32).ravel())
for polygon in made.polygons:
    polygon.use_smooth = True
made.normals_split_custom_set_from_vertices([tuple(n) for n in facing])
hung = bpy.data.objects.new("Leaves", made)
bpy.context.scene.collection.objects.link(hung)
parts.append(hung)

bpy.data.objects.remove(tree, do_unlink=True)
with bpy.context.temp_override(active_object=hung, object=hung, selected_objects=parts, selected_editable_objects=parts):
    bpy.ops.object.join()
hung.data.transform(mathutils.Matrix.Diagonal((1.0 / tall, 1.0 / tall, 1.0 / tall, 1.0)) @ mathutils.Matrix.Translation(mathutils.Vector(-foot)))
hung.data.materials.clear()
while hung.data.color_attributes:
    hung.data.color_attributes.remove(hung.data.color_attributes[0])
hung.name = hung.data.name = "Tree"
bpy.ops.object.select_all(action="DESELECT")
hung.select_set(True)
bpy.context.view_layer.objects.active = hung
bpy.ops.export_scene.gltf(filepath=str(output / "mesh.glb"), use_selection=True, export_materials="NONE", export_tangents=False)
hung.data.calc_loop_triangles()
print("MADE", output.name, len(hung.data.loop_triangles), "triangles", [round(x, 2) for x in hung.dimensions])
