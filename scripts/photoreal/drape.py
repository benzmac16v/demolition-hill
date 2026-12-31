# SPDX-License-Identifier: GPL-3.0-or-later
"""Hangs the crowd's clothes like cloth, for build-crowd.py.

MakeHuman's clothes sit on the body like paint. Here each garment is cut a
little too big, sat down on the bench with its owner and left to fall for a
second and a half. The near mesh takes on its new shape; the folds too small
for it are baked to pictures in the crowd's own texture layout.
"""
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

SIZE = 1024
FALL = 38  # frames
# Upper and lower arms, thighs and calves, as build-crowd.py numbers them.
LIMBS = [7, 8, 11, 12, 14, 15, 17, 18]


def weights_of(mesh):
    """Bone numbers and shares of every corner, out of what pack_bones() packed."""
    corner = np.zeros(len(mesh.loops), dtype=int)
    mesh.loops.foreach_get("vertex_index", corner)
    packed = np.zeros(len(mesh.loops) * 2, dtype=np.float32)
    mesh.uv_layers["Bones"].data.foreach_get("uv", packed)
    packed = packed.reshape(-1, 2)
    shares = np.zeros(len(mesh.loops) * 4, dtype=np.float32)
    mesh.color_attributes["Color"].data.foreach_get("color", shares)
    a, b = np.floor(packed[:, 0] * 1024).astype(int), np.floor((1.0 - packed[:, 1]) * 1024).astype(int)
    bones, share = np.zeros((len(mesh.vertices), 4), dtype=int), np.zeros((len(mesh.vertices), 4))
    bones[corner] = np.stack([a % 32, a // 32, b % 32, b // 32], axis=1)
    share[corner] = shares.reshape(-1, 4)
    return bones, share


def positions(mesh):
    p = np.zeros(len(mesh.vertices) * 3)
    mesh.vertices.foreach_get("co", p)
    return p.reshape(-1, 3)


def to_blender(p):
    return np.stack([p[:, 0], -p[:, 2], p[:, 1]], axis=1)


def to_game(p):
    return np.stack([p[:, 0], p[:, 2], -p[:, 1]], axis=1)


def is_cloth(mesh):
    """Which faces are shirt or trousers, by where they are in the texture."""
    uv = mesh.uv_layers["UVMap"].data
    def cloth(face):
        middle = sum((uv[i].uv for i in face.loop_indices), Vector((0, 0))) / len(face.loop_indices)
        down = 1.0 - middle.y
        return middle.x < 0.5 and (down < 0.5 or (middle.x < 0.25 and down < 0.75))
    return np.array([cloth(face) for face in mesh.polygons])


def picked(name, mesh, faces, points):
    """A copy of some faces at other places, and which corner each of its was."""
    used = sorted({v for f in faces for v in mesh.polygons[f].vertices})
    where = {v: i for i, v in enumerate(used)}
    new = bpy.data.meshes.new(name)
    new.from_pydata(points[used].tolist(), [], [[where[v] for v in mesh.polygons[f].vertices] for f in faces])
    source = mesh.uv_layers["UVMap"].data
    new.uv_layers.new(name="UVMap").data.foreach_set("uv", [n for f in faces for i in mesh.polygons[f].loop_indices for n in source[i].uv])
    new.polygons.foreach_set("use_smooth", [True] * len(new.polygons))
    thing = bpy.data.objects.new(name, new)
    bpy.context.collection.objects.link(thing)
    return thing, np.array(used)


def limbs_near(at, rest, bones, share):
    """How much of the nearest corner hangs on an arm or a leg."""
    near = np.argmin(np.linalg.norm(rest - np.array([at[0], at[2], -at[1]]), axis=1))
    return share[near][np.isin(bones[near], LIMBS)].sum()


def edges_of_cloth(mesh):
    count = {}
    for face in mesh.polygons:
        for key in face.edge_keys:
            count[key] = count.get(key, 0) + 1
    return {v for key, n in count.items() if n == 1 for v in key}


def hang(near, others, matrices, spare, path):
    """`matrices`: a 3x4 matrix a bone, sitting. `spare`: how much too big the
    clothes are cut. Moves the meshes and writes `path`_folds.png (which way
    the cloth leans) and `path`_shade.png (how deep in a fold it is)."""
    mesh = near.data
    bones, share = weights_of(mesh)
    rest = to_game(positions(mesh))
    skin = np.einsum("vk,vkij->vij", share, matrices[bones])
    seated = to_blender(np.einsum("vij,vj->vi", skin[:, :, :3], rest) + skin[:, :, 3])
    faces = np.nonzero(is_cloth(mesh))[0]

    # What it lies on: itself, a little further in.
    under, used = picked("under", mesh, faces, seated)
    normals = np.array([v.normal for v in under.data.vertices])
    under.data.vertices.foreach_set("co", (seated[used] - normals * 0.012).ravel())
    under.modifiers.new("solid", "COLLISION")
    under.collision.thickness_outer = 0.003
    under.collision.cloth_friction = 12.0

    cloth, used = picked("cloth", mesh, faces, seated)
    bpy.context.view_layer.objects.active = cloth
    # Its true size, before it was bent into a sitting person.
    cloth.shape_key_add(name="seated")
    cut = cloth.shape_key_add(name="cut")
    size = to_blender(rest[used])
    cut.data.foreach_set("co", size.ravel())
    cut.value = 0.0
    fine = cloth.modifiers.new("fine", "SUBSURF")
    fine.subdivision_type, fine.levels, fine.render_levels = "SIMPLE", 2, 2
    originals = len(cloth.data.vertices)
    # The simulation wants its finer mesh for real, both shapes of it.
    shapes = []
    for value in (0.0, 1.0):
        cut.value = value
        bpy.context.view_layer.update()
        evaluated = cloth.evaluated_get(bpy.context.evaluated_depsgraph_get())
        shapes.append(bpy.data.meshes.new_from_object(evaluated, preserve_all_data_layers=True, depsgraph=bpy.context.evaluated_depsgraph_get()))
    falling = bpy.data.objects.new("falling", shapes[0])
    bpy.context.collection.objects.link(falling)
    wanted = positions(shapes[1])
    falling.shape_key_add(name="seated")
    key = falling.shape_key_add(name="cut")
    key.data.foreach_set("co", wanted.ravel())
    key.value = 0.0


    bpy.data.objects.remove(cloth)
    # Collars and waistbands keep their place; sleeves and legs hang.
    falling.vertex_groups.clear()
    held = [v for v in edges_of_cloth(shapes[0]) if limbs_near(wanted[v], rest, bones, share) < 0.5]
    falling.vertex_groups.new(name="pins").add(held, 1.0, "REPLACE")
    # Cut to size there, and roomier away from it, or they'd ruffle.
    tree = KDTree(max(len(held), 1))
    for v in held:
        tree.insert(Vector(wanted[v]), v)
    tree.balance()
    roomy = falling.vertex_groups.new(name="roomy")
    for v, at in enumerate(wanted):
        away = tree.find(Vector(at))[2] if held else 1.0
        roomy.add([v], min(1.0, away / 0.09), "REPLACE")
    modifier = falling.modifiers.new("Cloth", "CLOTH")
    s = modifier.settings
    s.quality, s.mass, s.air_damping = 7, 0.25, 4.0
    s.tension_stiffness = s.compression_stiffness = 14.0
    s.shear_stiffness, s.bending_stiffness = 6.0, 2.5
    s.vertex_group_shrink, s.shrink_min, s.shrink_max = "roomy", 0.0, -spare
    s.vertex_group_mass, s.pin_stiffness = "pins", 1.0
    s.rest_shape_key = falling.data.shape_keys.key_blocks["cut"]
    c = modifier.collision_settings
    c.collision_quality, c.distance_min, c.use_self_collision = 3, 0.002, False
    modifier.point_cache.frame_start, modifier.point_cache.frame_end = 1, FALL
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end = 1, FALL
    for frame in range(1, FALL + 1):
        scene.frame_set(frame)
    evaluated = falling.evaluated_get(bpy.context.evaluated_depsgraph_get())
    draped = positions(evaluated.data)
    moved = draped[:originals] - seated[used]
    far = np.linalg.norm(moved, axis=1)
    print("DRAPED moved %.1f mm, at most %.0f" % (np.median(far) * 1000, far.max() * 1000))
    if not np.isfinite(draped).all() or np.percentile(far, 99) > 0.09:
        raise ValueError("the cloth got away")
    moved = decent(moved, seated[used], normals, under.data)
    # Nothing further than a loose shirt would hang.
    moved *= np.minimum(1.0, 0.045 / np.maximum(far, 1e-6))[:, None]

    high = bpy.data.objects.new("high", bpy.data.meshes.new_from_object(evaluated))
    bpy.context.collection.objects.link(high)
    bpy.data.objects.remove(falling)
    bpy.data.objects.remove(under)
    settled = seated.copy()
    settled[used] += moved
    low, _ = picked("low", mesh, faces, settled)
    bake(high, low, path)
    for thing in (high, low):
        bpy.data.objects.remove(thing)

    # Back to how it was modelled, standing with the arms out.
    change = np.einsum("vij,vj->vi", np.linalg.inv(skin[used][:, :, :3]), to_game(moved))
    change = np.clip(change, -0.05, 0.05)
    tree = KDTree(len(used))
    for i, v in enumerate(used):
        tree.insert(Vector(rest[v]), i)
    tree.balance()
    for thing in [near, *others]:
        places = to_game(positions(thing.data))
        cloth_corners = {v for f in np.nonzero(is_cloth(thing.data))[0] for v in thing.data.polygons[f].vertices}
        for v in cloth_corners:
            found = tree.find_n(Vector(places[v]), 1 if thing is near else 4)
            shares = np.array([1.0 / (d + 1e-4) for _, _, d in found])
            places[v] += (change[[i for _, i, _ in found]] * shares[:, None]).sum(axis=0) / shares.sum()
        thing.data.vertices.foreach_set("co", to_blender(places).ravel())
        thing.data.update()


def decent(moved, points, normals, mesh):
    """Without what would show skin through a shirt, or a shirt through the
    coat over it: the near mesh is too coarse to follow every fold."""
    inward = np.minimum((moved * normals).sum(axis=1), 0.0)
    moved = moved - normals * inward[:, None]
    over = BVHTree.FromPolygons([Vector(p) for p in points], [tuple(f.vertices) for f in mesh.polygons])
    for i, (at, up) in enumerate(zip(points, normals)):
        if over.ray_cast(Vector(at + up * 0.0015), Vector(up), 0.035)[0] is not None:
            moved[i] = 0.0
    # Hems lie on the skin next to them.
    hem = list(edges_of_cloth(mesh))
    tree = KDTree(len(hem))
    for i in hem:
        tree.insert(Vector(points[i]), i)
    tree.balance()
    away = np.array([tree.find(Vector(p))[2] for p in points])
    return moved * np.clip((away - 0.004) / 0.05, 0.0, 1.0)[:, None]


def bake(high, low, path):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.render.threads_mode, scene.render.threads = "FIXED", 5
    scene.world = scene.world or bpy.data.worlds.new("World")
    material = bpy.data.materials.new("bake")
    material.use_nodes = True
    node = material.node_tree.nodes.new("ShaderNodeTexImage")
    material.node_tree.nodes.active = node
    low.data.materials.append(material)
    bpy.ops.object.select_all(action="DESELECT")
    high.select_set(True)
    low.select_set(True)
    bpy.context.view_layer.objects.active = low
    settings = scene.render.bake
    settings.use_selected_to_active, settings.cage_extrusion, settings.max_ray_distance, settings.margin = True, 0.012, 0.024, 6
    for kind, name, samples in (("NORMAL", "folds", 1), ("AO", "shade", 24)):
        image = bpy.data.images.new(name, SIZE, SIZE, alpha=True, is_data=True)
        image.generated_color = (0.5, 0.5, 1.0, 0.0)
        node.image = image
        scene.cycles.samples = samples
        scene.world.light_settings.distance = 0.03
        bpy.ops.object.bake(type=kind)
        image.filepath_raw = str(path) + "_%s.png" % name
        image.file_format = "PNG"
        image.save()
