# SPDX-License-Identifier: GPL-3.0-or-later
"""Cuts Poly Haven's scanned grass, weeds and stones down to what a game can
draw by the ten thousand (PhotoCover).

usage: blender -t 4 -b -P build-ground-cover.py -- MODELS_DIR OUTPUT.glb

MODELS_DIR holds each model's folder as downloaded. The meshes come out
without materials: tufts of grass, weeds, and stones that serve
as clods.
"""
import math
import random
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

models, output = sys.argv[sys.argv.index("--") + 1:]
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
grass = {n.replace("grass_medium_01_", "").replace("_LOD0", ""): o for n, o in load("grass_medium_01").items()}
kept.append(tuft("GrassNearA", 1, [(grass["tall_a"], 80, 1), (grass["small_a"], 130, 3), (grass["mid_c"], 200, 1), (grass["tiny_a"], 26, 9)], 0.42))
kept.append(tuft("GrassNearB", 2, [(grass["mid_b"], 170, 2), (grass["tall_c"], 80, 1), (grass["small_b"], 120, 2), (grass["tiny_c"], 20, 9)], 0.42))

dandelion = load("dandelion_01")
kept.append(join([cut(dandelion["dandelion_01_c_LOD0"], 500)], "WeedA"))
kept.append(join([cut(dandelion["dandelion_01_e_LOD0"], 350)], "WeedB"))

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
