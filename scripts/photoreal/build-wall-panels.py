# SPDX-License-Identifier: GPL-3.0-or-later
"""The precast barrier's panels: six castings, each knocked about its own way.

Usage: blender -b -t 4 -P build-wall-panels.py -- <game/assets/photoreal/fair/walls>

Each starts as a box with its corners taken off. Blows then cut pieces away
from it, always inward, so nothing ever stands outside the solid wall. That's
done on a point for every texel of its unwrapped skin (up the one side, over
the top, down the other), which gives the relief map; the meshes are the same
points thinned out. Writes panels.glb (panel<k>_lod<n>), and for the lot of
them relief.webp (which way the surface faces, in the panel's own axes) and
damage.webp (r: broken open, down to the stones; g: light that gets into the
hollows; b: cement it was mended with).

Axes as in the game: X across the wall, Y up from the ground, Z along it.
"""
import math
import pathlib
import sys

import bmesh
import bpy
import numpy as np

LENGTH, THICK, TALL, FOOTING = 3.0, 0.7, 1.1, 0.35
PANELS = 6
COLUMNS, ROWS = 3, 2
SIZE = 1536       # texels a panel, both ways
EDGE = 12         # of them round it that only keep the neighbours apart
BURIED = 24       # rows that what's under the ground gets, each side
CHAMFER = 0.022
TRIANGLES = [2600, 700, 160]

OUT = pathlib.Path(sys.argv[sys.argv.index("--") + 1])


def noise(rng, slope, low=2.0, high=400.0, stretch=(1.0, 1.0)):
    """Seamless noise, 0 on average and 1 of deviation. `slope`: how fast the
    finer parts of it get fainter; `low`, `high`: waves a side."""
    fy = np.fft.fftfreq(SIZE, 1 / SIZE)[:, None] * stretch[0]
    fx = np.fft.rfftfreq(SIZE, 1 / SIZE)[None, :] * stretch[1]
    f = np.hypot(fx, fy)
    power = np.where((f >= low) & (f <= high), np.maximum(f, 1.0) ** -slope, 0.0)
    made = np.fft.irfft2(np.fft.rfft2(rng.standard_normal((SIZE, SIZE))) * power, (SIZE, SIZE))
    return (made / made.std()).astype(np.float32)


def blurred(a, texels):
    fy = np.fft.fftfreq(SIZE)[:, None]
    fx = np.fft.rfftfreq(SIZE)[None, :]
    return np.fft.irfft2(np.fft.rfft2(a) * np.exp(-2 * (math.pi * texels) ** 2 * (fx**2 + fy**2)), (SIZE, SIZE)).astype(np.float32)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def skin():
    """Where each texel lies on the sound panel, and its way out."""
    inner = SIZE - 2 * EDGE
    # Metres along the outline, from the footing on one side to the other's.
    low = np.linspace(0, FOOTING - 0.05, BURIED, endpoint=False)
    whole = 2 * (TALL + FOOTING) + THICK
    rest = np.linspace(FOOTING - 0.05, whole - (FOOTING - 0.05), inner - 2 * BURIED)
    around = np.concatenate([low, rest, whole - low[::-1]])
    around = np.pad(around, EDGE, mode="edge")
    along = np.pad(np.linspace(-LENGTH / 2, LENGTH / 2, inner), EDGE, mode="edge")
    up = TALL + FOOTING
    x = np.where(around < up, -THICK / 2, np.where(around < up + THICK, around - up - THICK / 2, THICK / 2))
    y = np.where(around < up, around - FOOTING, np.where(around < up + THICK, TALL, TALL - (around - up - THICK)))
    nx = np.where(around < up, -1.0, np.where(around < up + THICK, 0.0, 1.0))
    ny = np.where((around >= up) & (around < up + THICK), 1.0, 0.0)
    shape = (SIZE, SIZE)
    p = np.stack([np.broadcast_to(x[:, None], shape), np.broadcast_to(y[:, None], shape), np.broadcast_to(along[None, :], shape)], -1).astype(np.float32).copy()
    n = np.stack([np.broadcast_to(nx[:, None], shape), np.broadcast_to(ny[:, None], shape), np.zeros(shape)], -1).astype(np.float32).copy()
    return p, n


def cut(p, way, offset, along, middle, long, deep, rough):
    """Takes off what lies further than `offset` along `way`, in a scoop `long`
    metres long round `middle` (measured by `along`) and `deep` in its middle.
    Returns how much came off where."""
    way = np.asarray(way, np.float32)
    way = way / np.linalg.norm(way)
    far = p @ way
    scoop = np.sqrt(np.clip(1 - ((along - middle) / (long / 2)) ** 2, 0, None))
    if long < 9:  # no blow is as regular as that
        scoop *= np.clip(0.75 + 0.36 * np.sin((along - middle) / long * 9 + middle * 40), 0.2, 1.1)
    limit = offset - deep * scoop + rough * scoop
    off = np.where(scoop > 0, np.clip(far - limit, 0, None), 0).astype(np.float32)
    p -= off[..., None] * way
    return off


def panel(k):
    rng = np.random.default_rng(100 + k)
    p, out = skin()
    sound = p.copy()
    x, y, z = (sound[..., i].copy() for i in range(3))
    # Corners cast with a fillet in the mould, and the ends' as well.
    for side in (-1, 1):
        cut(p, (side, 1, 0), (THICK / 2 + TALL - CHAMFER) / math.sqrt(2), z, 0, 99, 0, 0)
        for end in (-1, 1):
            cut(p, (side, 0, end), (THICK / 2 + LENGTH / 2 - CHAMFER) / math.sqrt(2), y, 0, 99, 0, 0)
    for end in (-1, 1):
        cut(p, (0, 1, end), (TALL + LENGTH / 2 - CHAMFER) / math.sqrt(2), x, 0, 99, 0, 0)

    coarse = noise(rng, 1.5, 6, 300)
    stones = noise(rng, 0.7, 60, 420)
    rough = 0.0045 * coarse + 0.002 * stones
    gone = np.zeros((SIZE, SIZE), np.float32)

    # Chips along the top, where bumpers, chains and frost get at it.
    hard = [1.0, 0.7, 1.5, 0.5, 1.2, 0.9][k]
    for side in (-1, 1):
        for _ in range(int(5 + 6 * hard)):
            size = rng.pareto(1.7) * 0.05 + 0.025
            long = min(size * rng.uniform(1.5, 3.5), 0.75)
            deep = min(size * rng.uniform(0.2, 0.42), 0.055)
            lean = rng.uniform(0.45, 1.6)
            way = np.array([side * lean, 1.0, rng.uniform(-0.15, 0.15)])
            at = rng.uniform(-1.45, 1.45)
            edge = np.dot([side * (THICK / 2 - CHAMFER * 0.5), TALL - CHAMFER * 0.5, at], way / np.linalg.norm(way))
            gone = np.maximum(gone, cut(p, way, edge, z, at, long, deep, rough * min(1.0, deep * 40)))
    # Its corners: a few small bites, and a big one on some.
    for side in (-1, 1):
        for end in (-1, 1):
            deep = rng.uniform(0.01, 0.05) * hard
            if (k, side, end) in [(0, -1, 1), (2, 1, -1), (2, -1, 1), (4, -1, -1)]:
                deep = rng.uniform(0.09, 0.13)
            way = np.array([side * rng.uniform(0.5, 1.0), rng.uniform(0.6, 1.0), end * rng.uniform(0.7, 1.3)])
            edge = np.dot([side * THICK / 2, TALL, end * LENGTH / 2], way / np.linalg.norm(way))
            gone = np.maximum(gone, cut(p, way, edge, z, 0, 99, deep + 0.02, rough * 1.4))
            # Spalled up the joint from rubbing on its neighbour.
            for _ in range(rng.integers(1, 4)):
                at, long = rng.uniform(0.1, 1.0), rng.uniform(0.08, 0.5)
                way = np.array([side, 0.0, end * rng.uniform(0.6, 1.5)])
                edge = np.dot([side * (THICK / 2 - 0.008), 0, end * (LENGTH / 2 - 0.008)], way / np.linalg.norm(way))
                gone = np.maximum(gone, cut(p, way, edge, y, at, long, rng.uniform(0.008, 0.035), rough * 0.7))

    inward = np.zeros((SIZE, SIZE), np.float32)
    flat = (np.abs(out[..., 0]) > 0.5).astype(np.float32)
    # Scars where cars have gone in nose first, at bumper height. The shape is
    # noise pushed up in the middle of each.
    blotch = noise(rng, 1.9, 3, 200)
    for side in (-1, 1):
        for _ in range(rng.integers(1, 4)):
            at, high = rng.uniform(-1.3, 1.3), rng.uniform(0.35, 0.75)
            wide, tall = rng.uniform(0.12, 0.45), rng.uniform(0.07, 0.2)
            near = np.exp(-((z - at) / wide) ** 2 - ((y - high) / tall) ** 2) * (out[..., 0] * side > 0.5)
            pit = smooth(0.62, 0.72, near + blotch * 0.16)
            inward = np.maximum(inward, pit * (0.013 + 0.005 * np.clip(coarse, -2, 2) + 0.0025 * np.clip(stones, -2, 2)))
    broken = np.maximum(smooth(0.002, 0.006, gone), smooth(0.003, 0.007, inward))
    # Formwork: not quite flat, a step where two boards met, holes for the ties.
    inward += 0.004 + 0.0011 * noise(rng, 2.0, 1, 12)
    for board in (0.37, 0.74):
        level = y + 0.003 * blotch * 0.3 - board - rng.uniform(-0.04, 0.04)
        inward += flat * 0.0016 * smooth(0.002, -0.002, level) - flat * 0.0022 * np.exp(-(level / 0.0035) ** 2)
    shade = np.ones((SIZE, SIZE), np.float32)
    for side in (-1, 1):
        for at in (-0.95, 0.95):
            for high in (0.3, 0.86):
                far = np.hypot(z - at, y - high) + 0.0015 * blotch
                hole = smooth(0.017, 0.013, far) * (out[..., 0] * side > 0.5)
                inward += hole * 0.022
                shade *= 1 - 0.55 * hole
        # Slots a fork lift gets into, half silted up by now.
        for at in (-0.62, 0.62):
            inside = smooth(0.17, 0.155, np.abs(z - at) + 0.004 * coarse) * smooth(0.125, 0.11, y + 0.004 * coarse) * (out[..., 0] * side > 0.5)
            inward += inside * 0.085
            shade *= 1 - 0.75 * inside
    # Pockets in the top, with a loop of bar to hook a chain in.
    for at in (-0.9, 0.9):
        pocket = smooth(0.1, 0.088, np.hypot((z - at) * 0.9, x) + 0.004 * coarse) * (out[..., 1] > 0.5)
        inward += pocket * 0.05
        shade *= 1 - 0.5 * pocket
    # Air bubbles against the mould.
    bubble = noise(rng, 0.2, 90, 330)
    pores = smooth(3.0, 3.5, bubble + 0.35 * blotch) * (1 - broken)
    inward += pores * 0.0035
    shade *= 1 - 0.6 * pores
    # Cracks: along the steps of a noise, only where another lets them.
    crack = np.zeros((SIZE, SIZE), np.float32)
    for i in range(2):
        step = noise(rng, 2.1, 1, 200, (0.6, 1.3))
        leave = smooth(0.35, 0.8, noise(rng, 2.2, 1, 6) - 0.25 * (i == 1))
        gy, gx = np.gradient(step)
        wide = np.abs(step) / np.maximum(np.hypot(gx, gy), 1e-4)
        crack = np.maximum(crack, smooth(1.9, 0.7, wide) * leave)
    inward += crack * 0.003
    shade *= 1 - 0.75 * crack * (1 - broken)
    # Sliding cars have cut grooves along it.
    for side in (-1, 1):
        for _ in range(rng.integers(7, 15)):
            at, high, long = rng.uniform(-1.5, 1.5), rng.normal(0.55, 0.13), rng.uniform(0.2, 1.3)
            drift = rng.uniform(-0.05, 0.05)
            line = np.abs(y - high - drift * (z - at) - 0.0012 * blotch)
            wide = rng.uniform(0.0015, 0.006)
            inward += smooth(wide * 1.5, wide * 0.4, line) * smooth(long / 2, long / 2 * 0.6, np.abs(z - at) + 0.05 * blotch) * (out[..., 0] * side > 0.5) * rng.uniform(0.0008, 0.003)
    # Mended with a trowel: fuller than the wall, smeared out at the rim.
    mended = np.zeros((SIZE, SIZE), np.float32)
    for side in (-1, 1):
        for _ in range([1, 2, 0, 1, 1, 2][k]):
            at, high = rng.uniform(-1.1, 1.1), rng.uniform(0.3, 0.95)
            near = ((np.abs(z - at) / rng.uniform(0.14, 0.38)) ** 3 + (np.abs(y - high) / rng.uniform(0.08, 0.2)) ** 3) ** (1 / 3)
            mended = np.maximum(mended, smooth(1.04, 0.94, near + 0.17 * blotch) * (out[..., 0] * side > 0.5))
    trowel = noise(rng, 1.6, 3, 90, (1.0, 0.25))
    inward = inward * (1 - 0.75 * mended) - mended * (0.0022 + 0.0005 * trowel)
    broken *= 1 - mended
    inward += 0.00045 * (1 - broken) * (1 - mended) * noise(rng, 1.0, 40, 400)
    p -= out * np.maximum(inward, 0.0005)[..., None]

    # What the surface faces, from its neighbours.
    ahead = np.roll(p, -1, 1) - np.roll(p, 1, 1)
    upward = np.roll(p, -1, 0) - np.roll(p, 1, 0)
    face = np.cross(upward, ahead)
    long = np.linalg.norm(face, axis=-1, keepdims=True)
    face = np.where(long > 1e-9, face / np.maximum(long, 1e-9), out)
    face *= np.sign((face * out).sum(-1, keepdims=True) + 1e-6) if np.median((face * out).sum(-1)) < 0 else 1
    deep = np.maximum(((sound - p) * out).sum(-1), gone)
    for wide, strong in ((5, 90.0), (16, 32.0)):
        shade *= np.clip(1 - strong * np.clip(deep - blurred(deep, wide), 0, None), 0.35, 1)
    damage = np.stack([broken, shade, mended], -1)
    for a in (face, damage):  # the margins take their neighbour's
        a[:EDGE], a[-EDGE:] = a[EDGE], a[-EDGE - 1]
        a[:, :EDGE], a[:, -EDGE:] = a[:, EDGE:EDGE + 1], a[:, -EDGE - 1:-EDGE]
    return p, face * 0.5 + 0.5, damage


def place_in_sheet(k):
    return k % COLUMNS, k // COLUMNS


def loops(k, rng):
    """Steel in the pockets and out of broken corners: lists of points."""
    found = []
    for at in (-0.9, 0.9):
        found.append([(math.sin(a) * 0.012, TALL - 0.06 + math.sin(a) * 0.05, at + math.cos(a) * 0.05) for a in np.linspace(math.pi, 0, 7)])
    for side, end in {0: [(-1, 1)], 2: [(1, -1), (-1, 1)], 4: [(-1, -1)]}.get(k, []):
        for drop, bend in ((0.045, 0.02), (0.1, -0.03)):
            x = side * (THICK / 2 - 0.05)
            found.append([(x * (1 - 0.02 * i) + bend * 0.2 * i * i * 0.1, TALL - drop - 0.004 * i * (drop < 0.05), end * (1.3 + 0.045 * i)) for i in range(5)])
    return found


def mesh_of(k, p, level):
    """Every few texels' point, thinned out, with its ends closed."""
    every = [5, 7, 14][level]
    rows = np.unique(np.concatenate([[EDGE], np.arange(EDGE, SIZE - EDGE, every), [SIZE - EDGE - 1]]))
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    corners = [[bm.verts.new(p[i, j].tolist()) for j in rows] for i in rows]
    column, row = place_in_sheet(k)

    def spot(i, j):
        return ((column + (rows[j] + 0.5) / SIZE) / COLUMNS, 1 - (row + (rows[i] + 0.5) / SIZE) / ROWS)

    n = len(rows)
    for i in range(n - 1):
        for j in range(n - 1):
            at = [(i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j)]
            face = bm.faces.new([corners[a][b] for a, b in at])
            face.smooth = True
            for loop, (a, b) in zip(face.loops, at):
                loop[uv].uv = spot(a, b)
    mesh = bpy.data.meshes.new("panel")
    bm.to_mesh(mesh)
    bm.free()
    thing = bpy.data.objects.new("panel", mesh)
    bpy.context.collection.objects.link(thing)
    bpy.context.view_layer.objects.active = thing
    thin = thing.modifiers.new("thin", "DECIMATE")
    thin.ratio = TRIANGLES[level] / (2 * (n - 1) ** 2)
    bpy.ops.object.modifier_apply(modifier="thin")

    bm = bmesh.new()
    bm.from_mesh(thing.data)
    for v in bm.verts:  # thinning out may have rounded something outward
        v.co = (max(-THICK / 2, min(THICK / 2, v.co.x)), max(-FOOTING, min(TALL, v.co.y)), v.co.z)
    uv = bm.loops.layers.uv.active
    shade = bm.loops.layers.color.new("Color")
    for end in (-1, 1):
        open_ = [e for e in bm.edges if e.is_boundary and all(v.co.z * end > LENGTH / 2 - 0.3 for v in e.verts)]
        rim = bmesh.ops.contextual_create(bm, geom=open_ + [bm.edges.new((a, b)) for a, b in [feet(open_)]])
        for face in rim["faces"]:
            face.smooth = False
            around = {loop.vert: loop for loop in face.loops}
            for v, loop in around.items():
                known = [l for l in v.link_loops if l.face is not face]
                loop[uv].uv = known[0][uv].uv if known else (0, 0)
        bmesh.ops.triangulate(bm, faces=rim["faces"])
    for face in bm.faces:
        for loop in face.loops:
            loop[shade] = (0, 0, 0, 1)
    # The dark between two panels, and steel. Red marks the steel, green the dark.
    extra = []
    low, high, wide = -FOOTING, TALL - 0.2, THICK / 2 - 0.12
    a = [bm.verts.new((x, y, z)) for z in (-LENGTH / 2 - 0.03, LENGTH / 2 + 0.03) for x, y in ((-wide, low), (-wide, high), (wide, high), (wide, low))]
    for i in range(3):
        extra.append((bm.faces.new((a[i], a[i + 4], a[i + 5], a[i + 1])), (0, 1, 0, 1)))
    if level == 0:
        for line in loops(k, None):
            extra += [(face, (1, 0, 0, 1)) for face in tube(bm, line, 0.007)]
    for face, color in extra:
        for loop in face.loops:
            loop[shade] = color
            loop[uv].uv = (0.5, 0.5)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    # Blender has Z up; the exporter turns it back.
    for v in bm.verts:
        v.co = (v.co.x, -v.co.z, v.co.y)
    bm.to_mesh(thing.data)
    bm.free()
    thing.name = thing.data.name = f"panel{k}_lod{level}"
    thing.data.validate()
    thing.data.update()
    return thing


def feet(edges):
    """The two ends of a chain of edges."""
    count = {}
    for e in edges:
        for v in e.verts:
            count[v] = count.get(v, 0) + 1
    ends = [v for v, times in count.items() if times == 1]
    assert len(ends) == 2, f"a panel's end is torn: {len(ends)}"
    return ends


def tube(bm, line, radius, sides=5):
    rings = []
    line = [np.array(at) for at in line]
    for i, at in enumerate(line):
        way = line[min(i + 1, len(line) - 1)] - line[max(i - 1, 0)]
        way /= np.linalg.norm(way)
        a = np.cross(way, (1.0, 0.0, 0.0) if abs(way[0]) < 0.8 else (0.0, 1.0, 0.0))
        a /= np.linalg.norm(a)
        b = np.cross(way, a)
        rings.append([bm.verts.new((at + radius * (a * math.cos(math.tau * s / sides) + b * math.sin(math.tau * s / sides))).tolist()) for s in range(sides)])
    faces = []
    for one, two in zip(rings, rings[1:]):
        for s in range(sides):
            n = (s + 1) % sides
            faces.append(bm.faces.new((one[s], one[n], two[n], two[s])))
    faces.append(bm.faces.new(rings[0][::-1]))
    faces.append(bm.faces.new(rings[-1]))
    for face in faces:
        face.smooth = True
    return faces


def save(path, sheet, quality):
    """Blender writes webp too, which saves asking for another library."""
    image = bpy.data.images.new(path.stem, sheet.shape[1], sheet.shape[0], alpha=False, float_buffer=True)
    image.colorspace_settings.name = "Non-Color"
    flat = np.ones((*sheet.shape[:2], 4), np.float32)
    flat[..., :3] = sheet[::-1]
    image.pixels.foreach_set(flat.ravel())
    settings = bpy.context.scene.render.image_settings
    settings.file_format, settings.color_mode, settings.quality = "WEBP", "RGB", quality
    bpy.context.scene.view_settings.view_transform = "Raw"
    image.save_render(str(path))


bpy.ops.wm.read_factory_settings(use_empty=True)
OUT.mkdir(parents=True, exist_ok=True)
relief = np.zeros((ROWS * SIZE, COLUMNS * SIZE, 3), np.float32)
damage = np.zeros_like(relief)
for k in range(PANELS):
    points, face, harm = panel(k)
    column, row = place_in_sheet(k)
    here = np.s_[row * SIZE:(row + 1) * SIZE, column * SIZE:(column + 1) * SIZE]
    relief[here], damage[here] = face, harm
    for level in range(3):
        made = mesh_of(k, points, level)
        print("PANEL", made.name, len(made.data.polygons), "triangles", [round(v, 3) for v in points.reshape(-1, 3).min(0)], [round(v, 3) for v in points.reshape(-1, 3).max(0)])
save(OUT / "relief.webp", relief, 92)
save(OUT / "damage.webp", damage, 88)
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=str(OUT / "panels.glb"), export_format="GLB", export_vertex_color="ACTIVE", export_materials="NONE", export_animations=False)
