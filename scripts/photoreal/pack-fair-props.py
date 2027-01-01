# SPDX-License-Identifier: GPL-3.0-or-later
"""Takes scanned props from Poly Haven down to what the game needs.

Usage: blender -b -P pack-fair-props.py -- <downloads> <game/assets/photoreal/fair/props>

Every prop becomes one mesh with fewer triangles, its foot at the origin;
its textures go to 1K with mipmaps and block compression.
"""
import pathlib
import subprocess
import sys

import bpy

# Triangles wanted, times as large, and the parts to take (all if none).
PROPS = {
    "old_tyre": (1500, 1.4, None), "covered_car": (5000, 1.0, None), "Barrel_01": (1400, 1.0, None), "barrel_03": (1100, 1.0, None),
    "metal_trash_can": (3000, 1.0, "rust"), "wooden_picnic_table": (2600, 1.0, None), "portable_generator": (7000, 1.0, None),
    "plastic_monobloc_chair_01": (1800, 1.0, None), "utility_box_01": (2000, 1.0, None),
    "wooden_crate_02": (1500, 1.0, None), "trashbag": (900, 1.0, None),
}
IMPORT = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/normal_map=%d
mipmaps/generate=true
detect_3d/compress_to=0
"""


def main():
    given = sys.argv[sys.argv.index("--") + 1:]
    source, out = pathlib.Path(given[0]), pathlib.Path(given[1])
    out.mkdir(parents=True, exist_ok=True)
    for name, (goal, size, only) in PROPS.items():
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.gltf(filepath=str(next((source / name).glob("*.gltf"))))
        parts = [o for o in bpy.data.objects if o.type == "MESH" and (only is None or only not in o.name)]
        if name == "metal_trash_can":
            for o in parts:
                if o.name.endswith("lid"):
                    o.location = (0.5, 0.0, 0.83)
                    o.rotation_mode = "XYZ"
                    o.rotation_euler = (0.0, 0.0, 0.0)
        bpy.ops.object.select_all(action="DESELECT")
        for o in parts:
            o.select_set(True)
        bpy.context.view_layer.objects.active = parts[0]
        bpy.ops.object.join()
        thing = bpy.context.view_layer.objects.active
        if name == "old_tyre":
            # Scanned standing; it's wanted on its side.
            thing.rotation_mode = "XYZ"
            thing.rotation_euler = (1.5707963, 0.0, 0.0)
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        count = sum(len(p.vertices) - 2 for p in thing.data.polygons)
        if count > goal:
            modifier = thing.modifiers.new("fewer", "DECIMATE")
            modifier.ratio = goal / count
            bpy.ops.object.modifier_apply(modifier="fewer")
        points = [v.co for v in thing.data.vertices]
        middle = [(min(p[i] for p in points) + max(p[i] for p in points)) / 2 for i in (0, 1)] + [min(p[2] for p in points)]
        for p in thing.data.vertices:
            p.co = [(p.co[i] - middle[i]) * size for i in range(3)]
        thing.name = thing.data.name = name.lower()
        bpy.ops.export_scene.gltf(filepath=str(out / f"{name.lower()}.glb"), export_format="GLB", use_selection=True, export_materials="NONE", export_animations=False)
        pictures = [f for f in sorted((source / name / "textures").iterdir()) if not (only and only in f.name)]
        for slot, made_of in enumerate(thing.data.materials):
            # A prop of two materials has a second set of textures.
            own = [f for f in pictures if len(thing.data.materials) == 1 or f.name.startswith(made_of.name.split(".")[0].replace("table_table", "table_top"))]
            for file in own:
                kind = next((k for t, k in (("_diff", "albedo"), ("_nor_gl", "normal"), ("_arm", "orm")) if t in file.name.lower()), None)
                if kind is None:
                    continue
                to = out / f"{name.lower()}{slot if slot else ''}_{kind}.jpg"
                subprocess.run(["magick", str(file), "-resize", "1024x1024", "-quality", "90", str(to)], check=True)
                to.with_name(to.name + ".import").write_text(IMPORT % (1 if kind == "normal" else 0))
        print("PROP", name, [m.name for m in thing.data.materials], sum(len(p.vertices) - 2 for p in thing.data.polygons), [round(d, 2) for d in thing.dimensions])


main()
