# SPDX-License-Identifier: GPL-3.0-or-later
"""Small modelling kit for build-fair-models.py, run inside Blender.

Everything is given in the game's axes (Y up, -Z forward, metres). Parts are
bevelled, unwrapped in metres so that any scanned texture fits, and joined to
one mesh. Its vertex colours say how the surface has aged: R = light that
reaches it (baked), G = 1 on corners and edges, where paint goes first,
B = how much dirt gathers.
"""
import math
import pathlib

import bmesh
import bpy
from mathutils import Matrix, Vector

parts = []


def to_blender(p):
    return Vector((p[0], -p[2], p[1]))


TURN = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    parts.clear()


def material(name):
    return bpy.data.materials.get(name) or bpy.data.materials.new(name)


def add(bm, mat, place=None, bevel=0.0, segments=1, smooth=False, dirt=0.0, uv=None):
    """Takes a bmesh in the game's axes and files it as a part."""
    if place is not None:
        bm.transform(place)
    edge = bm.verts.layers.float.new("edge")
    if bevel > 0.0:
        sharp = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > 0.6]
        done = bmesh.ops.bevel(bm, geom=sharp, offset=bevel, segments=segments, profile=0.6, affect="EDGES", clamp_overlap=True)
        for v in done["verts"]:
            v[edge] = 1.0
    layer = bm.loops.layers.uv.new("UVMap")
    if uv is None:
        for face in bm.faces:
            n = face.normal
            axis = max(range(3), key=lambda i: abs(n[i]))
            for loop in face.loops:
                p = loop.vert.co
                loop[layer].uv = {0: (p.z, p.y), 1: (p.x, p.z), 2: (p.x, p.y)}[axis]
    else:
        uv(bm, layer)
    dirty = bm.verts.layers.float.new("dirt")
    for v in bm.verts:
        v[dirty] = dirt(v.co) if callable(dirt) else dirt
    bm.transform(TURN)
    mesh = bpy.data.meshes.new(mat)
    for face in bm.faces:
        face.smooth = smooth
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(material(mat))
    thing = bpy.data.objects.new(mat, mesh)
    bpy.context.collection.objects.link(thing)
    parts.append(thing)
    return thing


def turned(at=(0, 0, 0), turn=(0, 0, 0)):
    """Euler degrees, YXZ like Godot."""
    x, y, z = (math.radians(a) for a in turn)
    return Matrix.Translation(at) @ Matrix.Rotation(y, 4, "Y") @ Matrix.Rotation(x, 4, "X") @ Matrix.Rotation(z, 4, "Z")


def box(size, at, mat, turn=(0, 0, 0), bevel=0.004, cut=0.0, **more):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    if cut:
        subdivide(bm, cut)
    return add(bm, mat, turned(at, turn), min(bevel, min(size) * 0.4), **more)


def subdivide(bm, longest):
    for _ in range(7):
        long = [e for e in bm.edges if e.calc_length() > longest]
        if not long:
            return
        bmesh.ops.subdivide_edges(bm, edges=long, cuts=1, use_grid_fill=True)


def aim(a, b):
    """Local Z runs from a to b."""
    a, b = Vector(a), Vector(b)
    z = (b - a).normalized()
    up = Vector((0, 1, 0)) if abs(z.y) < 0.98 else Vector((1, 0, 0))
    x = up.cross(z).normalized()
    y = z.cross(x)
    place = Matrix((x, y, z)).transposed().to_4x4()
    place.translation = (a + b) / 2
    return place, (b - a).length


def tube(a, b, radius, mat, radius2=None, sides=12, caps=True, rings=1, smooth=True, **more):
    place, length = aim(a, b)
    bm = bmesh.new()
    r2 = radius if radius2 is None else radius2
    bmesh.ops.create_cone(bm, cap_ends=caps, cap_tris=False, segments=sides, radius1=radius, radius2=r2, depth=length)
    if rings > 1:
        sides_ = [e for e in bm.edges if abs(e.verts[0].co.z - e.verts[1].co.z) > length * 0.5]
        bmesh.ops.subdivide_edges(bm, edges=sides_, cuts=rings - 1)

    def wrap(bm, layer):
        inverse = place.inverted()
        for face in bm.faces:
            local = [inverse @ l.vert.co for l in face.loops]
            if abs((inverse.to_3x3() @ face.normal).z) > 0.9:
                for l, p in zip(face.loops, local):
                    l[layer].uv = (p.x, p.y)
                continue
            angles = [math.atan2(p.y, p.x) for p in local]
            if max(angles) - min(angles) > math.pi:
                angles = [a + math.tau if a < 0 else a for a in angles]
            for l, p, a in zip(face.loops, local, angles):
                l[layer].uv = (a * max(radius, r2), p.z)

    thing = add(bm, mat, place, uv=wrap, smooth=smooth, **more)
    if smooth:
        for face in thing.data.polygons:
            face.use_smooth = len(face.vertices) == 4
    return thing


def bar(a, b, width, height, mat, bevel=0.004, cut=0.0, **more):
    """A square section from a to b."""
    place, length = aim(a, b)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(width, height, length), verts=bm.verts)
    if cut:
        subdivide(bm, cut)
    return add(bm, mat, place, min(bevel, min(width, height) * 0.4), **more)


def extrude(outline, a, b, mat, closed=True, bevel=0.0, steps=1, **more):
    """An open or closed 2D outline (x, y) run from a to b."""
    place, length = aim(a, b)
    bm = bmesh.new()
    rows = [[bm.verts.new((x, y, -length / 2 + length * i / steps)) for x, y in outline] for i in range(steps + 1)]
    count = len(outline)
    for i in range(steps):
        for k in range(count if closed else count - 1):
            n = (k + 1) % count
            bm.faces.new((rows[i][k], rows[i][n], rows[i + 1][n], rows[i + 1][k]))
    if closed:
        bm.faces.new(rows[0][::-1])
        bm.faces.new(rows[-1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()

    lengths = [0.0]
    for k in range(count):
        p, q = outline[k], outline[(k + 1) % count]
        lengths.append(lengths[-1] + math.dist(p, q))
    return add(bm, mat, place, bevel, **more)


def i_beam(a, b, width, height, web, mat, **more):
    w, h, t = width / 2, height / 2, web / 2
    outline = [(-w, -h), (w, -h), (w, -h + web), (t, -h + web), (t, h - web), (w, h - web), (w, h), (-w, h), (-w, h - web), (-t, h - web), (-t, -h + web), (-w, -h + web)]
    return extrude(outline, a, b, mat, **more)


def ring(center, radius, thick, mat, axis="Z", around=48, sides=8, arc=1.0, **more):
    """A torus, or part of one."""
    bm = bmesh.new()
    whole = arc >= 1.0
    count = around if whole else around + 1
    rows = []
    for i in range(count):
        a = math.tau * arc * i / around
        rows.append([bm.verts.new(((radius + thick * math.cos(math.tau * k / sides)) * math.cos(a), (radius + thick * math.cos(math.tau * k / sides)) * math.sin(a), thick * math.sin(math.tau * k / sides))) for k in range(sides)])
    for i in range(around):
        for k in range(sides):
            m, n = (i + 1) % count, (k + 1) % sides
            bm.faces.new((rows[i][k], rows[m][k], rows[m][n], rows[i][n]))
    bm.normal_update()
    turn = {"Z": Matrix.Identity(4), "X": Matrix.Rotation(math.pi / 2, 4, "Y"), "Y": Matrix.Rotation(math.pi / 2, 4, "X")}[axis]
    return add(bm, mat, Matrix.Translation(center) @ turn, smooth=True, **more)


def bolts(places, mat="galv", size=0.014):
    for at, axis in places:
        a = Vector(at)
        tube(a, a + Vector(axis) * size * 0.8, size, mat, sides=6, smooth=False)


def bead(a, b, mat="steel", size=0.007):
    """A weld."""
    tube(a, b, size, mat, sides=5, caps=False)


def finish(path, ao=1.5, samples=24, bake=True, least=None, stuff=None):
    """Joins the parts, bakes how much light reaches each corner, and exports.

    `least`: light a material always gets, for boards laid edge to edge, whose
    corners all touch a neighbour and would bake black. `stuff`: material names
    to make one surface of, with their place in the list in the colours' alpha.
    """
    bpy.ops.object.select_all(action="DESELECT")
    for thing in parts:
        thing.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    thing = bpy.context.view_layer.objects.active
    thing.name = thing.data.name = pathlib.Path(path).stem
    mesh = thing.data
    if "Color" not in mesh.color_attributes:
        mesh.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
    mesh.color_attributes.active_color = mesh.color_attributes["Color"]
    light = [1.0] * len(mesh.loops)
    if bake:
        scene = bpy.context.scene
        scene.render.engine = "CYCLES"
        scene.cycles.device = "CPU"
        scene.cycles.samples = samples
        scene.render.threads_mode = "FIXED"
        scene.render.threads = 5
        scene.world = bpy.data.worlds.new("World")
        scene.world.light_settings.distance = ao
        scene.render.bake.target = "VERTEX_COLORS"
        bpy.ops.object.bake(type="AO")
        colors = mesh.color_attributes["Color"].data
        light = [colors[i].color[0] for i in range(len(mesh.loops))]
    if stuff:
        # Slivers left by cutting shapes out bake unevenly; even them out.
        sums = {}
        for face in mesh.polygons:
            for i in face.loop_indices:
                total = sums.setdefault((mesh.loops[i].vertex_index, face.material_index), [0.0, 0])
                total[0] += light[i]
                total[1] += 1
        level = {key: total / count for key, (total, count) in sums.items()}
        for _ in range(2):
            around = {}
            for face in mesh.polygons:
                mean = sum(level[(v, face.material_index)] for v in face.vertices) / len(face.vertices)
                for v in face.vertices:
                    total = around.setdefault((v, face.material_index), [0.0, 0.0])
                    total[0] += mean * face.area
                    total[1] += face.area
            level = {key: 0.4 * level[key] + 0.6 * total / area if area > 0 else level[key] for key, (total, area) in around.items()}
        for face in mesh.polygons:
            for i in face.loop_indices:
                light[i] = level[(mesh.loops[i].vertex_index, face.material_index)]
    for face in mesh.polygons if least else ():
        floor = least.get(mesh.materials[face.material_index].name, 0.0)
        for i in face.loop_indices:
            light[i] = max(light[i], floor)
    edge, dirt = mesh.attributes["edge"].data, mesh.attributes["dirt"].data
    colors = mesh.color_attributes["Color"].data
    for loop in mesh.loops:
        colors[loop.index].color = (light[loop.index], edge[loop.vertex_index].value, dirt[loop.vertex_index].value, 1.0)
    if stuff:
        for face in mesh.polygons:
            name = mesh.materials[face.material_index].name
            for i in face.loop_indices if name in stuff else ():
                colors[i].color[3] = (stuff.index(name) + 0.5) / 16.0
        whole = [m.name in stuff for m in mesh.materials]
        glass = [m.name for m in mesh.materials if m.name not in stuff]
        chosen = [0 if whole[face.material_index] else 1 + glass.index(mesh.materials[face.material_index].name) for face in mesh.polygons]
        mesh.materials.clear()
        for name in ["parked_car_far" if pathlib.Path(path).stem.endswith("_far") else "parked_car", *["parked_" + g for g in glass]]:
            mesh.materials.append(material(name))
        for face, at in zip(mesh.polygons, chosen):
            face.material_index = at
    mesh.attributes.remove(mesh.attributes["edge"])
    mesh.attributes.remove(mesh.attributes["dirt"])
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_apply=True,
                              export_vertex_color="ACTIVE", export_materials="EXPORT", export_animations=False)
    print("MODEL", pathlib.Path(path).stem, sum(len(p.vertices) - 2 for p in mesh.polygons), "triangles", [m.name for m in mesh.materials])
