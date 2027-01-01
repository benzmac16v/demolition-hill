# SPDX-License-Identifier: GPL-3.0-or-later
"""What bake-tree-views.py and build-near-trees.py share, so the pictures of a
tree and its mesh stand in exactly the same place."""
from pathlib import Path

import bpy
import numpy as np


def sort_of(material: str) -> int:
    """What wears it: 0 leaves, 1 the trunk, 2 branches."""
    material = material.lower()
    if any(word in material for word in ("leaves", "leaf", "needle", "twig")):
        return 0
    return 2 if "branch" in material or "bark" in material else 1


def undress(tree) -> None:
    """Winter: takes the leaves off."""
    import bmesh
    leafy = [i for i, slot in enumerate(tree.material_slots) if slot.material and sort_of(slot.material.name) == 0]
    shape = bmesh.new()
    shape.from_mesh(tree.data)
    bmesh.ops.delete(shape, geom=[f for f in shape.faces if f.material_index in leafy], context="FACES")
    shape.to_mesh(tree.data)
    shape.free()


def open_tree(model: str, wanted: str):
    """The tree alone in the scene. `wanted` is its object, "-" for the first."""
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
    return tree


def frame(tree) -> dict:
    """Where the tree stands, how tall it is, and so on; points are in metres."""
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
    return {"points": points, "low": low, "middle": middle, "reach": reach, "tall": tall, "side": side, "core": core}


def set_up_pictures(size: int, shade_distance: float):
    """Cycles giving colour, normals and how open a place is, without light."""
    scene = bpy.context.scene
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
    scene.render.resolution_x = scene.render.resolution_y = size
    scene.render.resolution_percentage = 100
    layer = bpy.context.view_layer
    layer.use_pass_diffuse_color = True
    layer.use_pass_normal = True
    layer.use_pass_ambient_occlusion = True
    scene.world = scene.world or bpy.data.worlds.new("World")
    scene.world.light_settings.distance = shade_distance
    scene.render.image_settings.media_type = "MULTI_LAYER_IMAGE"
    scene.render.image_settings.file_format = "OPEN_EXR_MULTILAYER"
    scene.render.image_settings.color_depth = "16"
    eye = bpy.data.objects.new("Eye", bpy.data.cameras.new("Eye"))
    scene.collection.objects.link(eye)
    eye.data.type = "ORTHO"
    scene.camera = eye
    return eye


def take_picture(path: Path) -> dict:
    """Colour, normal (world), light and alpha of what the camera sees."""
    bpy.context.scene.render.filepath = str(path)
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
    alpha = pick("Combined.A")
    colour = pick("DiffuseColor.R", "DiffuseColor.G", "DiffuseColor.B")
    normal = pick("Normal.X", "Normal.Y", "Normal.Z")
    light = pick("AmbientOcclusion.R") if any("AmbientOcclusion" in k.replace(" ", "") for k in names) else pick("AO.R")
    cover = np.maximum(alpha, 1e-3)
    colour, normal, light = colour / cover, normal / cover, light / cover
    return {"alpha": alpha, "colour": colour, "normal": normal, "light": light}


def octahedral(normal):
    """Blender's normals as the two numbers the shaders unfold, in Godot's axes."""
    godot = np.dstack([normal[..., 0], normal[..., 2], -normal[..., 1]])
    flat = godot / np.abs(godot).sum(-1, keepdims=True)
    fold = (1.0 - np.abs(flat[..., [2, 0]])) * np.where(flat[..., [0, 2]] >= 0, 1.0, -1.0)
    return np.where(flat[..., 1:2] >= 0, flat[..., [0, 2]], fold)


def save_pictures(look, shape, output: Path):
    """look.png (colour, cover) and shape.png in `output`."""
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
        picture = bpy.data.images.new(name, look.shape[1], look.shape[0], alpha=True)
        picture.colorspace_settings.name = "Non-Color"
        picture.alpha_mode = "CHANNEL_PACKED"
        picture.pixels.foreach_set(np.flipud(image).astype(np.float32).ravel())
        picture.filepath_raw = str(output / (name + ".png"))
        picture.file_format = "PNG"
        picture.save()
