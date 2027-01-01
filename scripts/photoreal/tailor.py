# SPDX-License-Identifier: GPL-3.0-or-later
"""Cuts the crowd's clothes to fit each of them, for build-crowd.py.

MakeHuman's body carries a pair of tights that nobody sees: a smooth shell
just outside the skin. Shirts, coats, jeans and shorts are cut out of it, made
as wide as such things are, put on someone standing with the arms out, and
then that person sits down while the cloth falls. So the folds are where
sitting down puts them. The near mesh takes on the big ones; the rest are
baked to pictures in the crowd's texture layout.

Points are in the game's axes (Y up, facing -Z); Blender's are (x, -z, y).
"""
import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

from crowd_poses import BONES

SIZE = 1024
MOVE, SETTLE, STEPS = 30, 16, 10
ARMS = {side: [BONES.index(n + tag) for n in ("upperarm", "lowerarm", "hand")] for side, tag in ((-1, "_l"), (1, "_r"))}
LEGS = {side: [BONES.index(n + tag) for n in ("thigh", "calf", "foot")] for side, tag in ((-1, "_l"), (1, "_r"))}

# sleeve: shares of the way from shoulder to wrist. hem: metres above the hip
# joint. ease: metres off the skin. hang: how straight it falls from the chest.
# wide: of the sleeves. spare: how much too big the cloth is. stiff: how badly
# it bends. neck: height of the neckline above the base of the neck, and how
# far it dips in front.
TOPS = {
    "tee": {"sleeve": 0.47, "hem": 0.0, "ease": 0.016, "hang": 1.06, "wide": 0.45, "spare": 0.05, "stiff": 0.3, "neck": (0.004, 0.55)},
    "fitted": {"sleeve": 0.34, "hem": 0.015, "ease": 0.007, "hang": 0.9, "wide": 0.14, "spare": 0.03, "stiff": 0.3, "neck": (-0.006, 0.85)},
    "long": {"sleeve": 0.97, "hem": 0.01, "ease": 0.014, "hang": 1.02, "wide": 0.3, "spare": 0.07, "stiff": 0.4, "neck": (0.008, 0.5)},
    "shirt": {"sleeve": 0.97, "hem": -0.02, "ease": 0.017, "hang": 1.07, "wide": 0.42, "spare": 0.07, "stiff": 0.4, "neck": (0.012, 0.6), "collar": "shirt"},
    "rolled": {"sleeve": 0.58, "hem": -0.02, "ease": 0.017, "hang": 1.07, "wide": 0.45, "spare": 0.06, "stiff": 0.4, "neck": (0.012, 0.6), "collar": "shirt"},
    "hoodie": {"sleeve": 0.99, "hem": 0.01, "ease": 0.024, "hang": 1.05, "wide": 0.45, "spare": 0.1, "stiff": 1.5, "neck": (0.014, 0.5), "collar": "hood"},
    "jacket": {"sleeve": 1.0, "hem": 0.0, "ease": 0.026, "hang": 1.07, "wide": 0.42, "spare": 0.07, "stiff": 2.5, "neck": (0.014, 0.7), "collar": "stand"},
    "overall": {"sleeve": 1.03, "hem": 0.035, "ease": 0.016, "hang": 1.03, "wide": 0.22, "spare": 0.05, "stiff": 1.0, "neck": (0.016, 0.4), "collar": "stand"},
    "parka": {"sleeve": 1.02, "hem": -0.05, "ease": 0.04, "hang": 1.08, "wide": 0.5, "spare": 0.06, "stiff": 5.0, "neck": (0.02, 0.4), "collar": "high"},
    "raincoat": {"sleeve": 1.02, "hem": -0.05, "ease": 0.034, "hang": 1.1, "wide": 0.55, "spare": 0.07, "stiff": 2.0, "neck": (0.02, 0.4), "collar": "high"},
}
# hem: metres above the ankle joint, or a share of the thigh for shorts.
BOTTOMS = {
    "jeans": {"hem": 0.0, "ease": 0.009, "leg": 0.86, "spare": 0.03, "stiff": 1.2},
    "slim": {"hem": 0.02, "ease": 0.005, "leg": 0.68, "spare": 0.02, "stiff": 0.8},
    "trousers": {"hem": 0.0, "ease": 0.012, "leg": 0.95, "spare": 0.045, "stiff": 0.5},
    "shorts": {"thigh": 0.86, "ease": 0.014, "leg": 1.0, "spare": 0.04, "stiff": 0.5},
    "cutoffs": {"thigh": 0.45, "ease": 0.008, "leg": 1.0, "spare": 0.02, "stiff": 1.0},
}


def to_blender(p):
    return np.stack([p[:, 0], -p[:, 2], p[:, 1]], axis=1)


def to_game(p):
    return np.stack([p[:, 0], p[:, 2], -p[:, 1]], axis=1)


def positions(mesh):
    p = np.zeros(len(mesh.vertices) * 3)
    mesh.vertices.foreach_get("co", p)
    return p.reshape(-1, 3)


def normals(mesh):
    n = np.zeros(len(mesh.vertices) * 3)
    mesh.vertex_normals.foreach_get("vector", n)
    return n.reshape(-1, 3)


def shifts(weights, matrices):
    """A 3x4 matrix for every point."""
    return np.einsum("vb,bij->vij", weights, matrices[:weights.shape[1]])


def moved(points, by):
    return np.einsum("vij,vj->vi", by[:, :, :3], points) + by[:, :, 3]


class Wearer:
    """The shell clothes are cut from, and the measures of who's in it.
    `shell`: {"points", "faces", "weights"}."""

    def __init__(self, shell, joints):
        self.points, self.faces, self.weights = shell["points"], shell["faces"], shell["weights"]
        self.joint = {n: np.array(j) for n, j in zip(BONES, joints)}
        self.tree = KDTree(len(self.points))
        for i, p in enumerate(self.points):
            self.tree.insert(Vector(p), i)
        self.tree.balance()

    def weigh(self, points):
        out = np.zeros((len(points), self.weights.shape[1]))
        for i, p in enumerate(points):
            for _, k, d in self.tree.find_n(Vector(p), 4):
                out[i] += self.weights[k] / (d + 1e-4)
        return out / out.sum(axis=1, keepdims=True)

    def sleeve(self, side):
        tag = "_l" if side < 0 else "_r"
        a, b = self.joint["upperarm" + tag], self.joint["hand" + tag]
        return a, b - a


def cut(wearer, kind, name):
    """A garment as a Blender object, standing, and where its picture goes:
    half its width and its bottom and top, metres."""
    top = name in TOPS
    spec = TOPS[name] if top else BOTTOMS[name]
    w = wearer.weights
    arm = sum(w[:, ARMS[s]].sum(axis=1) for s in ARMS)
    leg_low = wearer.joint["foot_l"][1]
    hip, chest = wearer.joint["thigh_l"][1], wearer.joint["spine_03"][1]
    if top:
        hem = hip + spec["hem"]
        keep = wearer.points[:, 1] > hem - 0.07
    else:
        hem = leg_low + spec["hem"] if "hem" in spec else hip + (wearer.joint["calf_l"][1] - hip) * spec["thigh"]
        waist = hip + 0.1
        keep = (wearer.points[:, 1] < waist + 0.07) & (wearer.points[:, 1] > hem - 0.09) & (arm < 0.5)
    faces = [f for f in wearer.faces if all(keep[c] for c in f)]
    used = sorted({c for f in faces for c in f})
    where = {c: i for i, c in enumerate(used)}
    mesh = bpy.data.meshes.new(kind)
    mesh.from_pydata(to_blender(wearer.points[used]).tolist(), [], [[where[c] for c in f] for f in faces])
    thing = bpy.data.objects.new(kind, mesh)
    bpy.context.collection.objects.link(thing)
    subdivided(thing, "CATMULL_CLARK", 1)
    mesh = thing.data

    def slice_off(at, normal, chosen=None):
        """Nothing is left on the side the normal points to."""
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bm.faces.ensure_lookup_table()
        pick = [f for f in bm.faces if chosen is None or chosen[f.index]]
        parts = list({e for f in pick for e in f.verts}) + list({e for f in pick for e in f.edges}) + pick
        a, n = to_blender(np.array([at]))[0], to_blender(np.array([normal]))[0]
        bmesh.ops.bisect_plane(bm, geom=parts, plane_co=a, plane_no=n, clear_outer=True, dist=0.0005)
        bm.to_mesh(mesh)
        bm.free()

    def faces_where(test):
        p = to_game(positions(mesh))
        mine = test(p, wearer.weigh(p))
        return [all(mine[v] for v in f.vertices) for f in mesh.polygons]

    if top:
        slice_off((0, hem, 0), (0, -1, 0))
        rise, dip = spec["neck"]
        base = wearer.joint["neck_01"]
        slice_off(base + np.array([0, rise + 0.012, 0]), (0, 1, -dip), faces_where(lambda p, w: w[:, ARMS[-1] + ARMS[1]].sum(axis=1) < 0.4))
        for side in ARMS:
            at, way = wearer.sleeve(side)
            slice_off(at + way * spec["sleeve"], way, faces_where(lambda p, w, s=side: (w[:, ARMS[s]].sum(axis=1) > (0.25 if spec["sleeve"] > 0 else 0.1)) & (p[:, 0] * s > 0.03)))
    else:
        slice_off((0, waist, 0), (0, 1, 0))
        slice_off((0, hem, 0), (0, -1, 0))
    loose_ends(mesh)
    subdivided(thing, "SIMPLE", 1)
    mesh = thing.data
    p, n = to_game(positions(mesh)), to_game(normals(mesh))
    weights = wearer.weigh(p)
    p = p + n * spec["ease"]
    if top:
        p = hung_straight(p, weights, chest, spec["hang"])
        for side in ARMS:
            at, way = wearer.sleeve(side)
            long = np.linalg.norm(way)
            way = way / long
            mine = weights[:, ARMS[side]].sum(axis=1)
            along = (p - at) @ way
            out = p - at - along[:, None] * way
            grow = spec["wide"] * np.clip(along / (long * max(spec["sleeve"], 0.1)), 0, 1) * np.clip(mine * 1.5 - 0.5, 0, 1)
            if spec["sleeve"] > 0.9:
                # Gathered at the cuff.
                grow *= 1.0 - 0.75 * np.clip((along / long - spec["sleeve"] + 0.1) / 0.09, 0, 1)
            p = p + out * grow[:, None]
    else:
        for side in LEGS:
            tag = "_l" if side < 0 else "_r"
            knee, foot = wearer.joint["calf" + tag], wearer.joint["foot" + tag]
            hipside = wearer.joint["thigh" + tag]
            mine = (p[:, 0] * side > 0)
            t = np.clip((knee[1] - p[:, 1]) / (knee[1] - foot[1]), -1.2, 1.1)
            axis = np.where(t[:, None] > 0, knee + (foot - knee) * t[:, None], knee + (hipside - knee) * -t[:, None])
            out = (p - axis) * [1, 0, 1]
            r = np.linalg.norm(out, axis=1)
            at_knee = np.median(r[mine & (np.abs(t) < 0.12)]) if (mine & (np.abs(t) < 0.12)).any() else 0.07
            want = at_knee * (spec["leg"] + 0.05) if "hem" in spec else r * 1.08
            wider = np.where(t > 0, np.maximum(r, want), r)
            p[mine] = (p + out * (wider / np.maximum(r, 1e-4) - 1.0)[:, None])[mine]
    mesh.vertices.foreach_set("co", to_blender(p).ravel())
    mesh.update()
    box = (np.abs(p[:, 0]).max() + 0.012, p[:, 1].min() - 0.012, p[:, 1].max() + 0.012)
    lay_out(mesh, box, top)
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    return thing, weights, box


def subdivided(thing, kind, levels):
    modifier = thing.modifiers.new("fine", "SUBSURF")
    modifier.subdivision_type, modifier.levels = kind, levels
    bpy.context.view_layer.objects.active = thing
    bpy.ops.object.modifier_apply(modifier="fine")


def loose_ends(mesh):
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0015)
    # Only the biggest piece: slicing leaves slivers.
    left, pieces = set(bm.verts), []
    while left:
        stack, piece = [left.pop()], []
        while stack:
            v = stack.pop()
            piece.append(v)
            for e in v.link_edges:
                o = e.other_vert(v)
                if o in left:
                    left.discard(o)
                    stack.append(o)
        pieces.append(piece)
    most = max(len(p) for p in pieces)
    bmesh.ops.delete(bm, geom=[v for p in pieces if len(p) < most * 0.3 for v in p], context="VERTS")
    bm.to_mesh(mesh)
    bm.free()


def hung_straight(p, weights, chest, much):
    """Cloth drops from the chest and shoulder blades; it doesn't go in again
    at the waist."""
    arms = weights[:, ARMS[-1] + ARMS[1]].sum(axis=1)
    middle = np.array([0.0, 0.0, np.median(p[np.abs(p[:, 1] - chest) < 0.05][:, 2])])
    flat = (p - middle) * [1, 0, 1]
    angle, r = np.arctan2(flat[:, 0], flat[:, 2]), np.linalg.norm(flat, axis=1)
    bins = 36
    which = ((angle / np.pi + 1) * 0.5 * bins).astype(int) % bins
    ring = np.zeros(bins)
    band = (np.abs(p[:, 1] - chest - 0.03) < 0.06) & (arms < 0.15)
    for b in range(bins):
        here = band & (which == b)
        ring[b] = r[here].max() if here.any() else 0
    filled = np.nonzero(ring)[0]
    ring = np.interp(np.arange(bins), filled, ring[filled], period=bins)
    ring = (ring + np.roll(ring, 1) + np.roll(ring, -1)) / 3
    want = ring[which] * much
    under = np.clip((chest - p[:, 1]) / 0.1, 0, 1) * (arms < 0.3)
    grown = np.maximum(r, want * 0.985)
    return p + flat * ((grown / np.maximum(r, 1e-4) - 1.0) * under)[:, None]


def lay_out(mesh, box, top):
    """The pattern on the table: front and back, seen square on."""
    wide, low, high = box
    p = to_game(positions(mesh))
    layer = mesh.uv_layers.new(name="UVMap")
    out = np.zeros((len(mesh.loops), 2))
    for face in mesh.polygons:
        front = face.normal.y > 0  # Blender's y is the game's -z
        for l in face.loop_indices:
            x, y, _ = p[mesh.loops[l].vertex_index]
            u, v = (x / wide * 0.5 + 0.5), (y - low) / (high - low)
            if not front:
                u = 1.0 - u
            out[l] = (u, v * 0.5 + (0.5 if front else 0.0)) if top else (u * 0.5 + (0.0 if front else 0.5), v)
    layer.data.foreach_set("uv", out.astype(np.float32).ravel())


def in_steps(thing, shapes):
    """Shape keys one after the other, for `MOVE` frames."""
    for k, shape in enumerate(shapes):
        key = thing.shape_key_add(name="step%d" % k)
        key.interpolation = "KEY_LINEAR"
        key.data.foreach_set("co", to_blender(shape).ravel())
    keys = thing.data.shape_keys
    keys.use_relative = False
    first, last = keys.key_blocks[0].frame, keys.key_blocks[-1].frame
    for frame, at in ((1, first), (1 + MOVE, last)):
        keys.eval_time = at
        keys.keyframe_insert("eval_time", frame=frame)
    action = keys.animation_data.action
    curves = action.fcurves if hasattr(action, "fcurves") else [c for layer in action.layers for strip in layer.strips for bag in strip.channelbags for c in bag.fcurves]
    for curve in curves:
        for point in curve.keyframe_points:
            point.interpolation = "LINEAR"


def dress(wearer, top, bottom, steps):
    """Puts them on and sits the person down. `steps`: matrices for every bone
    from standing to sitting, STEPS of them. Gives {"top" and "bottom":
    (object as it came to lie, weights, box)}."""
    out = {}
    for kind, name in (("bottom", bottom), ("top", top)):
        thing, weights, box = cut(wearer, kind, name)
        spec = (TOPS if kind == "top" else BOTTOMS)[name]
        rest = to_game(positions(thing.data))
        by_step = [shifts(weights, m) for m in steps]
        in_steps(thing, [moved(rest, s) for s in by_step])

        under = bpy.data.meshes.new("under")
        under.from_pydata(to_blender(wearer.points).tolist(), [], [list(f) for f in wearer.faces])
        body = bpy.data.objects.new("under", under)
        bpy.context.collection.objects.link(body)
        legs = sum(wearer.weights[:, LEGS[s]].sum(axis=1) for s in LEGS) + wearer.weights[:, 0]
        puff = np.where(legs > 0.4, 0.011 if kind == "top" else 0.0, 0.0)[:, None] * to_game(normals(under))
        in_steps(body, [moved(wearer.points + puff, shifts(wearer.weights, m)) for m in steps])
        body.modifiers.new("solid", "COLLISION")
        body.collision.thickness_outer, body.collision.cloth_friction = 0.004, 8.0

        fall(thing, weights, rest, spec, kind)
        evaluated = thing.evaluated_get(bpy.context.evaluated_depsgraph_get())
        settled = bpy.data.objects.new("settled_" + kind, bpy.data.meshes.new_from_object(evaluated, preserve_all_data_layers=True, depsgraph=bpy.context.evaluated_depsgraph_get()))
        bpy.context.collection.objects.link(settled)
        lies = to_game(positions(settled.data))
        skinned = moved(rest, by_step[-1])
        far = np.linalg.norm(lies - skinned, axis=1)
        print("DRAPED %s %s: %d points, %.0f mm, at most %.0f" % (kind, name, len(lies), np.median(far) * 1000, far.max() * 1000), flush=True)
        if not np.isfinite(lies).all() or np.percentile(far, 99) > 0.16:
            raise ValueError("the cloth got away")
        # A few corners always do a little.
        lies = skinned + (lies - skinned) * np.minimum(1.0, 0.13 / np.maximum(far, 1e-6))[:, None]
        lies = outside(lies, moved(wearer.points, shifts(wearer.weights, steps[-1])), wearer.faces, 0.005 if kind == "bottom" else 0.009)
        settled.data.vertices.foreach_set("co", to_blender(lies).ravel())
        settled.data.update()
        bpy.data.objects.remove(thing)
        bpy.data.objects.remove(body)
        out[kind] = (settled, weights, box)
    return out


def outside(points, body, faces, least):
    """Pushed out to where no skin shows through."""
    tree = BVHTree.FromPolygons([Vector(p) for p in body], [tuple(f) for f in faces])
    out = points.copy()
    for i, p in enumerate(points):
        at, normal, _, _ = tree.find_nearest(Vector(p), 0.06)
        if at is not None:
            depth = (Vector(p) - at).dot(normal)
            if depth < least:
                out[i] = p + np.array(normal) * (least - depth)
    return out


def rims(mesh):
    count = {}
    for face in mesh.polygons:
        for key in face.edge_keys:
            count[key] = count.get(key, 0) + 1
    return [key for key, n in count.items() if n == 1]


def fall(thing, weights, rest, spec, kind):
    """Collars and waistbands go where the body does; the rest hangs."""
    edge = {v for key in rims(thing.data) for v in key}
    high = rest[:, 1].max()
    if kind == "top":
        held = [v for v in edge if weights[v, ARMS[-1] + ARMS[1]].sum() < 0.3 and rest[v, 1] > high - 0.2]
    else:
        held = [v for v in range(len(rest)) if rest[v, 1] > high - 0.035]
    thing.vertex_groups.new(name="pins").add([int(v) for v in held], 1.0, "REPLACE")
    tree = KDTree(len(held))
    for v in held:
        tree.insert(Vector(rest[v]), int(v))
    tree.balance()
    roomy = thing.vertex_groups.new(name="roomy")
    for v, at in enumerate(rest):
        roomy.add([v], min(1.0, tree.find(Vector(at))[2] / 0.12), "REPLACE")
    modifier = thing.modifiers.new("Cloth", "CLOTH")
    s = modifier.settings
    s.quality, s.mass, s.air_damping = 7, 0.25, 2.0
    s.tension_stiffness = s.compression_stiffness = 15.0
    s.shear_stiffness, s.bending_stiffness = 5.0, spec["stiff"]
    s.vertex_group_shrink, s.shrink_min, s.shrink_max = "roomy", 0.0, -spec["spare"]
    s.vertex_group_mass, s.pin_stiffness = "pins", 1.0
    c = modifier.collision_settings
    c.collision_quality, c.distance_min, c.use_self_collision = 3, 0.003, False
    modifier.point_cache.frame_start, modifier.point_cache.frame_end = 1, MOVE + SETTLE
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end = 1, MOVE + SETTLE
    for frame in range(1, MOVE + SETTLE + 1):
        scene.frame_set(frame)


def bake(pairs, path):
    """`pairs`: [as it hangs, the near mesh of it] with their places in the
    shared picture. Writes `path`_folds.png and `path`_shade.png."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.render.threads_mode, scene.render.threads = "FIXED", 5
    scene.world = scene.world or bpy.data.worlds.new("World")
    scene.world.light_settings.distance = 0.06
    material = bpy.data.materials.new("bake")
    material.use_nodes = True
    node = material.node_tree.nodes.new("ShaderNodeTexImage")
    material.node_tree.nodes.active = node
    settings = scene.render.bake
    settings.use_selected_to_active, settings.cage_extrusion, settings.max_ray_distance, settings.margin, settings.use_clear = True, 0.014, 0.03, 6, False
    for kind, name, samples in (("NORMAL", "folds", 1), ("AO", "shade", 20)):
        image = bpy.data.images.new(name, SIZE, SIZE, alpha=True, is_data=True)
        image.generated_color = (0.5, 0.5, 1.0, 0.0) if kind == "NORMAL" else (1.0, 1.0, 1.0, 0.0)
        node.image = image
        scene.cycles.samples = samples
        for high, low in pairs:
            low.data.materials.clear()
            low.data.materials.append(material)
            bpy.ops.object.select_all(action="DESELECT")
            high.select_set(True)
            low.select_set(True)
            bpy.context.view_layer.objects.active = low
            for other in scene.objects:
                other.hide_render = other not in (high, low)
            bpy.ops.object.bake(type=kind)
        image.filepath_raw = str(path) + "_%s.png" % name
        image.file_format = "PNG"
        image.save()


# --- Collars and hoods ------------------------------------------------------

def rim_loops(mesh):
    """The open edges as rings of points, in order."""
    beside = {}
    for a, b in rims(mesh):
        beside.setdefault(a, []).append(b)
        beside.setdefault(b, []).append(a)
    loops, left = [], set(beside)
    while left:
        at = start = left.pop()
        ring = [at]
        while True:
            step = [n for n in beside[at] if n in left]
            if not step:
                break
            at = step[0]
            left.discard(at)
            ring.append(at)
        if len(ring) > 8:
            loops.append(ring)
        del start
    return loops


def collar(ring, kind, middle):
    """Strips that stand on a neckline. `ring`: points of it in order, game
    axes, standing; `middle`: of the neck. Gives (points, faces, uv, which of
    the ring each came from)."""
    count = 30
    far = np.cumsum([0.0] + [np.linalg.norm(ring[(i + 1) % len(ring)] - ring[i]) for i in range(len(ring))])
    closed = np.vstack([ring, ring[:1]])
    at = np.linspace(0, far[-1], count, endpoint=False)
    even = np.stack([np.interp(at, far, closed[:, k]) for k in range(3)], axis=1)
    # Begin at the front, go round one way.
    even = np.roll(even, -int(np.argmin(even[:, 2])), axis=0)
    out = (even - middle) * [1, 0, 1]
    out /= np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-5)
    back = np.clip((even[:, 2] - even[:, 2].min()) / max(np.ptp(even[:, 2]), 1e-4), 0, 1)[:, None]
    up = np.array([0.0, 1.0, 0.0])
    if kind == "shirt":
        rows = [even - up * 0.004, even + up * (0.012 + 0.016 * back) - out * 0.004, even + up * (0.014 + 0.02 * back) + out * 0.008,
                even - up * (0.03 - 0.018 * back) + out * (0.022 + 0.004 * back)]
    elif kind == "stand":
        rows = [even - up * 0.004, even + up * (0.022 + 0.02 * back) - out * 0.002, even + up * (0.024 + 0.022 * back) + out * 0.012, even - up * (0.03 - 0.01 * back) + out * 0.03]
    elif kind == "high":
        rows = [even - up * 0.01 + out * 0.004, even + up * (0.04 + 0.015 * back) + out * 0.006, even + up * (0.055 + 0.02 * back) - out * 0.004, even + up * (0.035 + 0.01 * back) - out * 0.016]
    else:  # a hood, thrown back: a soft roll, fat behind
        fat = 0.012 + 0.05 * back ** 1.6
        rows = [even - out * 0.006, even + up * fat * 0.9 + out * fat * 0.1, even + up * fat * 0.95 + out * fat * 0.9,
                even + up * fat * 0.1 + out * fat * 1.45, even - up * fat * 1.1 + out * fat * 1.15, even - up * fat * 1.5 * back + out * 0.01]
    points, faces, uv = np.concatenate(rows), [], []
    # A shirt's is open at the front.
    last = count - 1 if kind in ("shirt", "stand") else count
    for r in range(len(rows) - 1):
        for k in range(last):
            a, b = r * count + k, r * count + (k + 1) % count
            faces.append((a, a + count, b + count, b))
            v0, v1 = r / (len(rows) - 1), (r + 1) / (len(rows) - 1)
            uv.append([(k / count, v0), (k / count, v1), ((k + 1) / count, v1), ((k + 1) / count, v0)])
    return points, faces, uv
