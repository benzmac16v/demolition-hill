# SPDX-License-Identifier: GPL-3.0-or-later
"""Cuts Poly Haven's scanned grass, weeds and stones down to what a game can
draw by the ten thousand (PhotoCover).

usage: blender -t 4 -b -P build-ground-cover.py -- MODELS_DIR OUTPUT.glb [weeds]

MODELS_DIR holds each model's folder as downloaded. The meshes come out
without materials: tufts of grass, weeds, and stones that serve
as clods. With "weeds", a file of its own with what grows where nobody mows:
nettles, docks and sorrel.
"""
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

models, output, *which = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)


def load(name: str) -> dict:
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(Path(models) / name / (name + ".gltf")))
    return {o.name: o for o in set(bpy.data.objects) - before if o.type == "MESH"}


def cut(source, faces: int):
    """A copy of about that many triangles."""
    copy = source.copy()
    copy.data = source.data.copy()
    bpy.context.scene.collection.objects.link(copy)
    copy.matrix_world = Matrix(source.matrix_world.to_3x3().to_4x4())
    if len(copy.data.polygons) > faces:
        weld = bmesh.new()
        weld.from_mesh(copy.data)
        bmesh.ops.remove_doubles(weld, verts=weld.verts, dist=1e-5)
        weld.to_mesh(copy.data)
        weld.free()
        less = copy.modifiers.new("less", "DECIMATE")
        less.ratio = faces / len(copy.data.polygons)
        with bpy.context.temp_override(object=copy, active_object=copy, selected_objects=[copy]):
            bpy.ops.object.modifier_apply(modifier="less")
    return copy


def join(parts: list, title: str):
    with bpy.context.temp_override(active_object=parts[0], object=parts[0], selected_objects=parts, selected_editable_objects=parts):
        bpy.ops.object.join()
    made = parts[0]
    made.name = made.data.name = title
    made.data.transform(made.matrix_world)
    made.matrix_world = Matrix.Identity(4)
    made.data.materials.clear()
    while len(made.data.uv_layers) > 1:
        made.data.uv_layers.remove(made.data.uv_layers[-1])
    # The game tints each plant, and would multiply that by these.
    while made.data.color_attributes:
        made.data.color_attributes.remove(made.data.color_attributes[0])
    print("MADE", title, len(made.data.polygons), [round(x, 2) for x in made.dimensions])
    return made


def tuft(title: str, seed: int, plants: list, spread: float):
    """`plants`: (mesh, triangles, how many), strewn over a disc."""
    chance = random.Random(seed)
    parts = []
    for source, faces, count in plants:
        for i in range(count):
            part = cut(source, faces)
            out, turn = spread * math.sqrt(chance.random()), chance.random() * math.tau
            size = chance.uniform(0.8, 1.2)
            lean = Matrix.Rotation(chance.uniform(-0.2, 0.2), 4, "X")
            part.matrix_world = Matrix.Translation(Vector((math.cos(turn) * out, math.sin(turn) * out, 0.0))) \
                @ Matrix.Rotation(chance.random() * math.tau, 4, "Z") @ lean @ Matrix.Diagonal((size, size, size, 1.0)) @ part.matrix_world
            parts.append(part)
    return join(parts, title)


kept = []
if "weeds" in which:
    nettle = {n.replace("nettle_plant_", "").replace("_LOD0", ""): o for n, o in load("nettle_plant").items()}
    # Scanned young: stretched, they stand knee-high as nettles by a wall do.
    clump = tuft("Nettles", 4, [(nettle["tall_a"], 200, 3), (nettle["tall_b"], 200, 3), (nettle["medium_a"], 140, 2)], 0.11)
    clump.data.transform(Matrix.Diagonal((2.3, 2.3, 2.9, 1.0)))
    kept.append(clump)
    dock = {n.replace("weed_plant_02_", "").replace("_LOD0", ""): o for n, o in load("weed_plant_02").items()}
    kept.append(join([cut(dock["a"], 420), cut(dock["c"], 200)], "Dock"))
    sorrel = {n.replace("shrub_sorrel_01_", ""): o for n, o in load("shrub_sorrel_01").items()}
    kept.append(tuft("Sorrel", 6, [(sorrel["a"], 130, 2), (sorrel["b"], 130, 2), (sorrel["d"], 200, 2), (sorrel["e"], 150, 2), (sorrel["k"], 60, 3)], 0.13))
else:
    grass = {n.replace("grass_medium_01_", "").replace("_LOD0", ""): o for n, o in load("grass_medium_01").items()}
    kept.append(tuft("GrassNear", 1, [(grass["tall_a"], 60, 1), (grass["small_a"], 80, 1), (grass["small_b"], 80, 1), (grass["mid_b"], 110, 1), (grass["tiny_a"], 20, 6)], 0.4))

    dandelion = load("dandelion_01")
    kept.append(join([cut(dandelion["dandelion_01_e_LOD0"], 300)], "Weed"))

    for letter, title in zip("abde", "ABCD"):
        stones = [o for o in bpy.data.objects if o.name == "namaqualand_stones_01_" + letter]
        if not stones:
            load("namaqualand_stones_01")
            stones = [bpy.data.objects["namaqualand_stones_01_" + letter]]
        clod = join([cut(stones[0], 220)], "Clod" + title)
        corners = [v.co for v in clod.data.vertices]
        low = Vector([min(c[i] for c in corners) for i in range(3)])
        high = Vector([max(c[i] for c in corners) for i in range(3)])
        clod.data.transform(Matrix.Diagonal(Vector([1.0 / max(high - low)] * 3).to_4d()) @ Matrix.Translation(-(low + high) / 2))
        for polygon in clod.data.polygons:
            polygon.use_smooth = True
        kept.append(clod)

bpy.ops.object.select_all(action="DESELECT")
for made in kept:
    made.select_set(True)
Path(output).parent.mkdir(parents=True, exist_ok=True)
bpy.ops.export_scene.gltf(filepath=output, use_selection=True, export_materials="NONE", export_apply=False, export_tangents=False)
