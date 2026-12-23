# SPDX-License-Identifier: GPL-3.0-or-later
"""Brings the Godot game's textures and sounds into Unreal and makes materials.

Runs inside the Unreal editor: see import-assets.sh. Everything goes to
/Game/Generated and is made again from scratch each time, so change it here
and not in the editor. The names are the ones DhAssets.cpp and DhStage.cpp ask
for.
"""

import os
from pathlib import Path

import unreal

ASSETS = Path(os.environ.get("DH_ASSETS") or Path(unreal.Paths.project_dir()).resolve().parent / "game" / "assets")
GENERATED = "/Game/Generated"
LOOPS = {"roll_dirt", "roll_steel", "slide_dirt", "gravel_spray", "squeal", "scrape_metal", "crowd_murmur"}

# Lying on the ground: name -> texture set, metres a repeat of it covers.
GROUNDS = {
    "track_dirt": ("ground037", 4.0),
    "track_asphalt": ("asphalt031", 4.0),
    "track_snow": ("snow010a", 4.0),
    "grass": ("grass004", 3.0),
    "snow": ("snow006", 5.0),
}
# On things with texture coordinates: name -> texture set, repeats, metal.
TEXTURED = {
    "diamondplate008c": ("diamondplate008c", 6.0, 0.9),
    "planks023a": ("planks023a", 1.0, 0.0),
    "rust009": ("rust009", 1.0, 0.3),
}
# Coloured by their vertices: name -> roughness, metal.
PLAIN = {"trim": (0.8, 0.0), "interior": (0.9, 0.0), "chrome": (0.18, 1.0)}

Property = unreal.MaterialProperty
Library = unreal.MaterialEditingLibrary


def import_files(files: list[Path], folder: str) -> None:
    tasks = []
    for file in files:
        task = unreal.AssetImportTask()
        task.filename = str(file)
        task.destination_path = f"{GENERATED}/{folder}"
        # Every texture set has the same three file names.
        task.destination_name = f"T_{file.parent.name}_{file.stem}" if folder == "Textures" else file.stem
        task.automated = True
        task.replace_existing = True
        task.save = False
        tasks.append(task)
    unreal.AssetToolsHelpers.get_asset_tools().import_asset_tasks(tasks)


def load(folder: str, name: str):
    asset = unreal.EditorAssetLibrary.load_asset(f"{GENERATED}/{folder}/{name}")
    if asset is None:
        raise RuntimeError(f"{folder}/{name} was not imported")
    return asset


def import_textures() -> None:
    files = sorted((ASSETS / "textures").glob("*/*.jpg"))
    import_files(files, "Textures")
    for file in files:
        texture = load("Textures", f"T_{file.parent.name}_{file.stem}")
        if file.stem == "normal":
            texture.set_editor_property("srgb", False)
            texture.set_editor_property("compression_settings", unreal.TextureCompressionSettings.TC_NORMALMAP)
            # Godot's have green pointing up, Unreal's down.
            texture.set_editor_property("flip_green_channel", True)
        elif file.stem == "orh":
            texture.set_editor_property("srgb", False)
            texture.set_editor_property("compression_settings", unreal.TextureCompressionSettings.TC_MASKS)
        unreal.EditorAssetLibrary.save_loaded_asset(texture)


def import_sounds() -> None:
    files = sorted(p for p in (ASSETS / "audio").iterdir() if p.suffix in {".wav", ".ogg"})
    import_files(files, "Audio")
    for file in files:
        sound = load("Audio", file.stem)
        sound.set_editor_property("looping", file.stem in LOOPS)
        unreal.EditorAssetLibrary.save_loaded_asset(sound)


class Material:
    """A new material M_<name>, with a few shorthands for wiring it up."""

    def __init__(self, name: str):
        path = f"{GENERATED}/Materials/M_{name}"
        if unreal.EditorAssetLibrary.does_asset_exist(path):
            unreal.EditorAssetLibrary.delete_asset(path)
        self.asset = unreal.AssetToolsHelpers.get_asset_tools().create_asset(
            f"M_{name}", f"{GENERATED}/Materials", unreal.Material, unreal.MaterialFactoryNew()
        )

    def node(self, kind, **properties):
        node = Library.create_material_expression(self.asset, kind)
        for name, value in properties.items():
            node.set_editor_property(name, value)
        return node

    def number(self, value: float):
        return self.node(unreal.MaterialExpressionConstant, r=value)

    def join(self, kind, *inputs, **properties):
        """A node with (node, output name, input name) wired into it."""
        node = self.node(kind, **properties)
        for source, output, name in inputs:
            Library.connect_material_expressions(source, output, node, name)
        return node

    def mix(self, a, b, amount, amount_output: str = ""):
        return self.join(unreal.MaterialExpressionLinearInterpolate, (a, "", "A"), (b, "", "B"), (amount, amount_output, "Alpha"))

    def texture(self, texture_set: str, kind: str, at):
        sampler = {
            "normal": unreal.MaterialSamplerType.SAMPLERTYPE_NORMAL,
            "orh": unreal.MaterialSamplerType.SAMPLERTYPE_MASKS,
        }.get(kind, unreal.MaterialSamplerType.SAMPLERTYPE_COLOR)
        return self.join(
            unreal.MaterialExpressionTextureSample,
            (at, "", "UVs"),
            texture=load("Textures", f"T_{texture_set}_{kind}"),
            sampler_type=sampler,
        )

    def result(self, prop, node, output: str = "") -> None:
        Library.connect_material_property(node, output, prop)

    def finish(self) -> None:
        Library.recompile_material(self.asset)
        unreal.EditorAssetLibrary.save_loaded_asset(self.asset)


def make_ground(name: str, texture_set: str, metres: float) -> None:
    """Projected from above, so it needs neither texture coordinates nor tangents."""
    m = Material(name)
    m.asset.set_editor_property("tangent_space_normal", False)
    place = m.node(unreal.MaterialExpressionWorldPosition)
    flat = m.join(unreal.MaterialExpressionComponentMask, (place, "", ""), r=True, g=True, b=False, a=False)
    at = m.join(unreal.MaterialExpressionDivide, (flat, "", "A"), (m.number(metres * 100.0), "", "B"))
    surface = m.texture(texture_set, "orh", at)
    m.result(Property.MP_BASE_COLOR, m.texture(texture_set, "albedo", at), "RGB")
    m.result(Property.MP_NORMAL, m.texture(texture_set, "normal", at), "RGB")
    m.result(Property.MP_AMBIENT_OCCLUSION, surface, "R")
    m.result(Property.MP_ROUGHNESS, surface, "G")
    m.finish()


def make_concrete() -> None:
    """The walls: upright, so projected from the side."""
    m = Material("concrete")
    m.asset.set_editor_property("used_with_instanced_static_meshes", True)
    place = m.node(unreal.MaterialExpressionWorldPosition)

    def axis(**which):
        return m.join(unreal.MaterialExpressionComponentMask, (place, "", ""), **({"r": False, "g": False, "b": False, "a": False} | which))

    along = m.join(unreal.MaterialExpressionAdd, (axis(r=True), "", "A"), (axis(g=True), "", "B"))
    flat = m.join(unreal.MaterialExpressionAppendVector, (along, "", "A"), (axis(b=True), "", "B"))
    at = m.join(unreal.MaterialExpressionDivide, (flat, "", "A"), (m.number(250.0), "", "B"))
    m.result(Property.MP_BASE_COLOR, m.texture("concrete034", "albedo", at), "RGB")
    m.result(Property.MP_ROUGHNESS, m.texture("concrete034", "orh", at), "G")
    m.finish()


def make_textured(name: str, texture_set: str, repeats: float, metal: float) -> None:
    m = Material(name)
    m.asset.set_editor_property("two_sided", True)
    at = m.node(unreal.MaterialExpressionTextureCoordinate, u_tiling=repeats, v_tiling=repeats)
    m.result(Property.MP_BASE_COLOR, m.texture(texture_set, "albedo", at), "RGB")
    m.result(Property.MP_ROUGHNESS, m.texture(texture_set, "orh", at), "G")
    m.result(Property.MP_METALLIC, m.number(metal))
    m.finish()


def make_plain(name: str, roughness: float, metal: float) -> None:
    m = Material(name)
    m.asset.set_editor_property("two_sided", True)
    m.result(Property.MP_BASE_COLOR, m.node(unreal.MaterialExpressionVertexColor))
    m.result(Property.MP_ROUGHNESS, m.number(roughness))
    m.result(Property.MP_METALLIC, m.number(metal))
    m.finish()


def make_paint() -> None:
    """Car paint. The second texture coordinates are the damage: x bent, y scraped."""
    m = Material("paint")
    m.asset.set_editor_property("two_sided", True)
    damage = m.node(unreal.MaterialExpressionTextureCoordinate, coordinate_index=1)
    bent = m.join(unreal.MaterialExpressionComponentMask, (damage, "", ""), r=True, g=False, b=False, a=False)
    scraped = m.join(unreal.MaterialExpressionComponentMask, (damage, "", ""), r=False, g=True, b=False, a=False)
    paint = m.node(unreal.MaterialExpressionVectorParameter, parameter_name="Paint", default_value=unreal.LinearColor(0.6, 0.1, 0.07, 1.0))
    tinted = m.join(unreal.MaterialExpressionMultiply, (paint, "", "A"), (m.node(unreal.MaterialExpressionVertexColor), "", "B"))
    primer = m.node(unreal.MaterialExpressionConstant3Vector, constant=unreal.LinearColor(0.12, 0.12, 0.12, 1.0))
    steel = m.node(unreal.MaterialExpressionConstant3Vector, constant=unreal.LinearColor(0.55, 0.55, 0.57, 1.0))
    m.result(Property.MP_BASE_COLOR, m.mix(m.mix(tinted, primer, bent), steel, scraped))
    m.result(Property.MP_ROUGHNESS, m.mix(m.mix(m.number(0.35), m.number(0.8), bent), m.number(0.45), scraped))
    m.result(Property.MP_METALLIC, m.mix(m.number(0.0), m.number(0.55), scraped))
    m.finish()


def make_lamps() -> None:
    """Vertex alpha is how bright a lamp is; it goes to 0 when the lamp is broken."""
    m = Material("lamps")
    color = m.node(unreal.MaterialExpressionVertexColor)
    glow = m.join(unreal.MaterialExpressionMultiply, (color, "", "A"), (color, "A", "B"))
    m.result(Property.MP_BASE_COLOR, color)
    m.result(Property.MP_EMISSIVE_COLOR, m.join(unreal.MaterialExpressionMultiply, (glow, "", "A"), (m.number(8.0), "", "B")))
    m.result(Property.MP_ROUGHNESS, m.number(0.2))
    m.finish()


def make_tire() -> None:
    """Rubber, and where the vertex alpha is 1 the painted steel wheel."""
    m = Material("tire")
    part = m.node(unreal.MaterialExpressionVertexColor)
    rubber = m.node(unreal.MaterialExpressionConstant3Vector, constant=unreal.LinearColor(0.022, 0.022, 0.022, 1.0))
    rim = m.node(unreal.MaterialExpressionVectorParameter, parameter_name="Rim", default_value=unreal.LinearColor(0.35, 0.35, 0.36, 1.0))
    m.result(Property.MP_BASE_COLOR, m.mix(rubber, rim, part, "A"))
    m.result(Property.MP_ROUGHNESS, m.mix(m.number(0.85), m.number(0.45), part, "A"))
    m.finish()


def main() -> None:
    first = ASSETS / "textures" / "grass004" / "albedo.jpg"
    if first.read_bytes()[:7] == b"version":
        raise RuntimeError("the assets are Git LFS pointers: run git lfs pull")
    import_textures()
    import_sounds()
    for name, (texture_set, metres) in GROUNDS.items():
        make_ground(name, texture_set, metres)
    for name, (texture_set, repeats, metal) in TEXTURED.items():
        make_textured(name, texture_set, repeats, metal)
    for name, (roughness, metal) in PLAIN.items():
        make_plain(name, roughness, metal)
    make_concrete()
    make_paint()
    make_lamps()
    make_tire()
    unreal.log("Demo Hill: the assets are in " + GENERATED)


main()
