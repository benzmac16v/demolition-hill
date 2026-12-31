# SPDX-License-Identifier: GPL-3.0-or-later
"""Pictures of a scanned tree from sixteen sides, for the far-off trees of the
photoreal ground (PhotoTrees): a real one has millions of leaves, and none of
them is ever nearer than 60 metres.

usage: blender -t 4 -b -P bake-tree-views.py -- MODEL OBJECT OUTPUT_DIR

MODEL is Poly Haven's .gltf or .blend; OBJECT the tree in it, or "-" for the
first. Writes, each four by four views of 512 pixels:
  look.png    colour and coverage
  shape.png   the way it faces in tree space (octahedral, in red and green) and
              how much light gets in there (blue)
Prints how wide a view is for the height of the tree.
"""
import math
import sys
from pathlib import Path

import bpy
import mathutils
import numpy as np

VIEWS, COLUMNS, SIZE = 16, 4, 512
model, wanted, output = sys.argv[sys.argv.index("--") + 1:]
output = Path(output)
output.mkdir(parents=True, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
if model.endswith(".blend"):
    bpy.ops.wm.open_mainfile(filepath=model, use_scripts=False)
else:
    bpy.ops.import_scene.gltf(filepath=model)
scene = bpy.context.scene
meshes = [o for o in scene.objects if o.type == "MESH"]
tree = next(o for o in meshes if wanted in ("-", o.name))
for o in list(scene.objects):
    if o != tree:
        bpy.data.objects.remove(o, do_unlink=True)
tree.hide_render = False
tree.hide_viewport = False
if tree.name not in scene.collection.all_objects:
    scene.collection.objects.link(tree)
for layer in bpy.context.view_layer.layer_collection.children:
    layer.exclude = False
    layer.collection.hide_render = False
bpy.context.view_layer.update()

# The .gltf leaves out the leaves' outlines, which are pictures of their own: put
# X_alpha_2k.png, if there is one, beside X_diff_2k.jpg.
for material in (slot.material for slot in tree.material_slots if slot.material and slot.material.use_nodes):
    nodes, links = material.node_tree.nodes, material.node_tree.links
    shader = next((n for n in nodes if n.type == "BSDF_PRINCIPLED"), None)
    source = next((n for n in nodes if n.type == "TEX_IMAGE" and n.image and "_diff_" in Path(n.image.filepath).name), None)
    if shader is None or source is None:
        continue
    diffuse = Path(bpy.path.abspath(source.image.filepath))
    outline = diffuse.with_name(diffuse.name.replace("_diff_", "_alpha_")).with_suffix(".png")
    if model.endswith(".blend") or not outline.exists():
        continue
    mask = nodes.new("ShaderNodeTexImage")
    mask.image = bpy.data.images.load(str(outline))
    mask.image.colorspace_settings.name = "Non-Color"
    links.new(mask.outputs["Color"], shader.inputs["Alpha"])
    print("outline for", material.name)

world = tree.matrix_world
points = np.empty(len(tree.data.vertices) * 3, np.float32)
tree.data.vertices.foreach_get("co", points)
points = points.reshape(-1, 3) @ np.array(world.to_3x3()).T + np.array(world.translation)
low, high = np.percentile(points[:, 2], 0.0), points[:, 2].max()
low = max(low, high - (high - np.percentile(points[:, 2], 0.05)))  # a stray root doesn't count
trunk = points[points[:, 2] < low + (high - low) * 0.08]
middle = trunk[:, :2].mean(0)
reach = np.percentile(np.hypot(*(points[:, :2] - middle).T), 99.95)
tall = high - low
side = max(tall, reach * 2.0) * 1.02
crown = points[points[:, 2] > low + tall * 0.35]
core = np.array([middle[0], middle[1], crown[:, 2].mean()])

scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 48
scene.cycles.use_denoising = False
scene.cycles.use_adaptive_sampling = False
scene.cycles.max_bounces = 0
scene.cycles.transparent_max_bounces = 24
scene.cycles.pixel_filter_type = "BOX"
scene.cycles.filter_width = 1.0
scene.render.film_transparent = True
scene.render.resolution_x = scene.render.resolution_y = SIZE
scene.render.resolution_percentage = 100
layer = bpy.context.view_layer
layer.use_pass_diffuse_color = True
layer.use_pass_normal = True
layer.use_pass_ambient_occlusion = True
scene.world = scene.world or bpy.data.worlds.new("World")
scene.world.light_settings.distance = tall * 0.14
scene.render.image_settings.media_type = "MULTI_LAYER_IMAGE"
scene.render.image_settings.file_format = "OPEN_EXR_MULTILAYER"
scene.render.image_settings.color_depth = "16"

eye = bpy.data.objects.new("Eye", bpy.data.cameras.new("Eye"))
scene.collection.objects.link(eye)
eye.data.type = "ORTHO"
eye.data.ortho_scale = side
eye.data.clip_end = side * 10
scene.camera = eye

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
    path = output / "view.exr"
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    import OpenImageIO as oiio
    file = oiio.ImageInput.open(str(path))
    names = {}
    part = 0
    while file.seek_subimage(part, 0):
        spec = file.spec()
        pixels = file.read_image(part, 0, 0, spec.nchannels, "float")
        for i, name in enumerate(spec.channelnames):
            names[name.split(".", 1)[-1] if name.count(".") > 1 else name] = pixels[..., i]
        part += 1
    file.close()
    path.unlink()
    pick = lambda *ends: np.dstack([next(v for k, v in names.items() if k.replace(" ", "").endswith(e)) for e in ends])
    if view == 0:
        print("channels", sorted(names))
    alpha = pick("Combined.A")
    colour = pick("DiffuseColor.R", "DiffuseColor.G", "DiffuseColor.B")
    normal = pick("Normal.X", "Normal.Y", "Normal.Z")
    light = pick("AmbientOcclusion.R") if any("AmbientOcclusion" in k.replace(" ", "") for k in names) else pick("AO.R")
    cover = np.maximum(alpha, 1e-3)
    colour, normal, light = colour / cover, normal / cover, light / cover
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
    godot = np.dstack([normal[..., 0], normal[..., 2], -normal[..., 1]])
    flat = godot / np.abs(godot).sum(-1, keepdims=True)
    fold = (1.0 - np.abs(flat[..., [2, 0]])) * np.where(flat[..., [0, 2]] >= 0, 1.0, -1.0)
    octa = np.where(flat[..., 1:2] >= 0, flat[..., [0, 2]], fold)
    row, column = divmod(view, COLUMNS)
    where = (slice(row * SIZE, (row + 1) * SIZE), slice(column * SIZE, (column + 1) * SIZE))
    look[where] = np.dstack([np.clip(colour, 0, 1), alpha])
    shape[where] = np.dstack([octa * 0.5 + 0.5, np.clip(light, 0, 1), np.ones((SIZE, SIZE))])

# Spread the colours out under the gaps, or the smaller mipmaps get dark edges.
cover = look[..., 3:4]
for image in (look, shape):
    total, weight = image[..., :3] * (cover > 0.3), (cover > 0.3).astype(np.float32)
    filled = np.where(weight > 0, total, 0)
    for step in (1, 2, 4, 8, 16, 32):
        summed, count = np.zeros_like(filled), np.zeros_like(weight)
        for dy, dx in ((0, step), (0, -step), (step, 0), (-step, 0)):
            summed += np.roll(filled * weight, (dy, dx), (0, 1))
            count += np.roll(weight, (dy, dx), (0, 1))
        new = (weight == 0) & (count > 0)
        filled = np.where(new, summed / np.maximum(count, 1), filled)
        weight = np.maximum(weight, (count > 0).astype(np.float32))
    image[..., :3] = np.where(cover > 0.3, image[..., :3], filled)

encoded = np.where(look[..., :3] <= 0.0031308, look[..., :3] * 12.92, 1.055 * np.maximum(look[..., :3], 1e-6) ** (1 / 2.4) - 0.055)
look[..., :3] = encoded
for name, image in (("look", look), ("shape", shape)):
    picture = bpy.data.images.new(name, SIZE * COLUMNS, SIZE * COLUMNS, alpha=True)
    picture.colorspace_settings.name = "Non-Color"
    picture.alpha_mode = "CHANNEL_PACKED"
    picture.pixels.foreach_set(np.flipud(image).astype(np.float32).ravel())
    picture.filepath_raw = str(output / (name + ".png"))
    picture.file_format = "PNG"
    picture.save()
solid = look[..., 3] > 0.5
print("%s: a view is %.3f of the height wide, mean colour %s" % (output.name, side / tall, (look[..., :3][solid] ** 2.2).mean(0).round(3)))
