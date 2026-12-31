# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds the photoreal trial's drivers (--photoreal=car) out of MakeHuman's CC0
body, skins, hair and clothes: shapes a body, dresses it, bends it into the seat
with its hands on the wheel, and packs what shows of its pictures into one sheet.

usage: blender -b -P driver_mesh.py -- MAKEHUMAN_DATA SYSTEM_ASSETS OUT_FOLDER
  MAKEHUMAN_DATA  base.obj, default.mhskel, default_weights.mhw and *.target
                  from makehuman/data of the MakeHuman repository, in one folder
  SYSTEM_ASSETS   the unpacked makehuman_system_assets_cc0.zip
The files are only read as data. See ASSETS.md for where they come from.

Vertices, in the seat's space (origin between the hips, facing -Z, metres):
  UV      place on the person's sheet
  COLOR   r how open to the light, g how far along with the wheel (0 shoulder,
          1 hand), b how far along with the head, a what it is (KINDS)
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from glb import write_glb  # noqa: E402

BODY, SYSTEM, OUT = sys.argv[sys.argv.index("--") + 1:][:3]
SCALE = 0.1  # MakeHuman works in decimetres
# Alpha of the vertex colour; driver_photo.gdshader goes by it.
KINDS = {"skin": 1.0, "shirt": 0.85, "trousers": 0.7, "eye": 0.55, "hair": 0.4, "belt": 0.25, "cap": 0.1, "metal": 0.0}

# Shape (targets and weights), skin, clothes, hair and the colour of the eyes.
PEOPLE = {
    "Young": {"targets": {"caucasian-male-young": 1.0, "universal-male-young-averagemuscle-averageweight": 1.0},
              "skin": "young_caucasian_male", "suit": "male_casualsuit01", "hair": "short02", "brows": "eyebrow001", "eyes": "brownlight"},
    "Old": {"targets": {"caucasian-male-old": 1.0, "universal-male-old-averagemuscle-maxweight": 0.75},
            "skin": "old_caucasian_male", "suit": "male_casualsuit03", "hair": None, "brows": "eyebrow008", "eyes": "brownlight"},
    "Dark": {"targets": {"african-male-young": 1.0, "universal-male-young-averagemuscle-averageweight": 1.0},
             "skin": "young_african_male", "suit": "male_casualsuit06", "hair": None, "brows": "eyebrow001", "eyes": "brown"},
    "Stout": {"targets": {"caucasian-male-young": 0.45, "caucasian-male-old": 0.55, "universal-male-young-averagemuscle-maxweight": 0.8},
              "skin": "middleage_caucasian_male", "suit": "male_worksuit01", "hair": "short04", "brows": "eyebrow008", "eyes": "brown"},
}

# Where the seat puts them, in MakeHuman's directions (facing +Z, left is +X).
WHEEL = np.array([0.0, 0.36, 0.45])
COLUMN = np.array([0.0, 0.42, -0.9075])
FLOOR = -0.30  # below the hips
RIM = 0.175
LAP = 0.135  # the middle of the lap belt

# What of the pictures goes where on the 2048 sheet: source rectangle as a share
# of the picture (from the top left), then place and size in texels.
SHEET = 2048
HEAD_PATCH = ((0.630, 0.170, 1.000, 0.870), (0, 0, 758, 1434))
HAND_PATCH = ((0.400, 0.780, 0.790, 1.000), (0, 1444, 799, 451))
ARM_PATCH = ((0.000, 0.000, 0.770, 0.290), (806, 1032, 1236, 465))
CLOTH_PATCH = ((0.0, 0.0, 1.0, 1.0), (1016, 0, 1024, 1024))
HAIR_PATCH = ((0.0, 0.0, 1.0, 1.0), (1504, 1504, 540, 540))
BROW_PATCH = ((0.0, 0.0, 1.0, 1.0), (806, 1504, 256, 256))
LASH_PATCH = ((0.0, 0.0, 1.0, 1.0), (1070, 1504, 256, 256))
EYE_PATCH = ((0.0, 0.0, 1.0, 1.0), (806, 1768, 270, 270))
PLAIN_PATCH = ((0.0, 0.0, 1.0, 1.0), (1100, 1780, 390, 260))  # belts and caps: scanned weave


def unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


# --- Reading ---------------------------------------------------------------------

def read_obj(path):
    """Vertices, texture places, and faces as (vertex, texture) index triangles
    with the group each came from."""
    v, vt, tri, uvs, groups, group = [], [], [], [], [], ""
    for line in open(path, encoding="utf-8", errors="replace"):
        part = line.split()
        if not part:
            continue
        if part[0] == "v":
            v.append([float(x) for x in part[1:4]])
        elif part[0] == "vt":
            vt.append([float(x) for x in part[1:3]])
        elif part[0] == "g":
            group = part[1] if len(part) > 1 else ""
        elif part[0] == "f":
            corners = [[int(x or 0) - 1 for x in c.split("/")[:2]] for c in part[1:]]
            for i in range(1, len(corners) - 1):
                chosen = (corners[0], corners[i], corners[i + 1])
                tri.append([c[0] for c in chosen])
                uvs.append([c[1] for c in chosen])
                groups.append(group)
    return np.array(v), np.array(vt), np.array(tri), np.array(uvs), np.array(groups)


def read_fit(folder, title):
    """How a garment (or hair, or an eye) hangs on the body it was made for."""
    path = os.path.join(folder, title, title + ".mhclo")
    scales, fit, gone, section = {}, [], set(), ""
    for line in open(path, encoding="utf-8", errors="replace"):
        part = line.split()
        if not part or part[0] == "#":
            continue
        if part[0] in ("x_scale", "y_scale", "z_scale"):
            scales[part[0][0]] = (int(part[1]), int(part[2]), float(part[3]))
        elif part[0] in ("verts", "delete_verts", "weights", "vertexboneweights_file"):
            section = part[0]
        elif part[0][0].isalpha():
            continue  # one of its settings: these may stand among the numbers
        elif section == "verts":
            if len(part) == 1:
                fit.append([int(part[0])] * 3 + [1.0, 0.0, 0.0, 0.0, 0.0, 0.0])
            else:
                fit.append([int(x) for x in part[:3]] + [float(x) for x in part[3:9]])
        elif section == "delete_verts":
            numbers = " ".join(part).replace(" - ", "-").split()
            for item in numbers:
                ends = [int(x) for x in item.split("-")]
                gone.update(range(ends[0], ends[-1] + 1))
    return np.array(fit), scales, gone


def hang(body, weights, fit, scales):
    corner = fit[:, :3].astype(int)
    share = fit[:, 3:6]
    size = [abs(body[scales[a][0], i] - body[scales[a][1], i]) / scales[a][2] for i, a in enumerate("xyz")]
    at = (body[corner] * share[:, :, None]).sum(1) + fit[:, 6:9] * size
    held = np.clip(share, 0.0, None)
    held /= held.sum(1, keepdims=True)
    return at, (weights[corner] * held[:, :, None]).sum(1)


# --- Posing ----------------------------------------------------------------------

def turn(axis, angle):
    x, y, z = unit(axis)
    c, s = math.cos(angle), math.sin(angle)
    k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return np.eye(3) * c + s * k + (1 - c) * np.outer([x, y, z], [x, y, z])


def frame(along, hinge):
    along = unit(along)
    hinge = unit(hinge - along * np.dot(hinge, along))
    return np.stack([along, hinge, np.cross(along, hinge)], 1)


def aim(rest_along, rest_hinge, along, hinge):
    return frame(along, hinge) @ frame(rest_along, rest_hinge).T


def quaternion(m):
    w = np.array([1 + m[0, 0] + m[1, 1] + m[2, 2], 1 + m[0, 0] - m[1, 1] - m[2, 2], 1 - m[0, 0] + m[1, 1] - m[2, 2], 1 - m[0, 0] - m[1, 1] + m[2, 2]])
    i = int(np.argmax(w))
    r = math.sqrt(w[i]) * 2
    if i == 0:
        q = [r / 4, (m[2, 1] - m[1, 2]) / r, (m[0, 2] - m[2, 0]) / r, (m[1, 0] - m[0, 1]) / r]
    elif i == 1:
        q = [(m[2, 1] - m[1, 2]) / r, r / 4, (m[0, 1] + m[1, 0]) / r, (m[0, 2] + m[2, 0]) / r]
    elif i == 2:
        q = [(m[0, 2] - m[2, 0]) / r, (m[0, 1] + m[1, 0]) / r, r / 4, (m[1, 2] + m[2, 1]) / r]
    else:
        q = [(m[1, 0] - m[0, 1]) / r, (m[0, 2] + m[2, 0]) / r, (m[1, 2] + m[2, 1]) / r, r / 4]
    return np.array(q)


def multiply(a, b):
    w1, x1, y1, z1 = np.moveaxis(a, -1, 0)
    w2, x2, y2, z2 = np.moveaxis(b, -1, 0)
    return np.stack([w1 * w2 - x1 * x2 - y1 * y2 - z1 * z2, w1 * x2 + x1 * w2 + y1 * z2 - z1 * y2,
                     w1 * y2 - x1 * z2 + y1 * w2 + z1 * x2, w1 * z2 + x1 * y2 - y1 * x2 + z1 * w2], -1)


def part_way(m, share, axis):
    """The share of a turn that goes round an axis."""
    q = quaternion(m)
    angle = 2 * math.atan2(np.dot(q[1:], unit(axis)), q[0])
    return turn(axis, ((angle + math.pi) % (2 * math.pi) - math.pi) * share)


class Skeleton:
    def __init__(self, rest):
        data = json.load(open(os.path.join(BODY, "default.mhskel")))
        self.names = list(data["bones"])
        self.parent = {n: data["bones"][n]["parent"] for n in self.names}
        joint = {n: rest[ids].mean(0) for n, ids in data["joints"].items()}
        self.head = {n: joint[data["bones"][n]["head"]] for n in self.names}
        self.tail = {n: joint[data["bones"][n]["tail"]] for n in self.names}
        self.pose = {}  # bone -> (turn, shift) from where it was built

    def at(self, bone, point):
        r, t = self.whole(bone)
        return r @ point + t

    def whole(self, bone):
        while bone not in self.pose:
            bone = self.parent[bone]
            if bone is None:
                return np.eye(3), np.zeros(3)
        return self.pose[bone]

    def set(self, bone, r, head=None):
        """Gives a bone its turn, about its joint (where its parent takes it)."""
        if head is None:
            parent = self.parent[bone]
            head = self.at(parent, self.head[bone]) if parent else self.head[bone]
        self.pose[bone] = (r, head - r @ self.head[bone])

    def dual(self):
        real = np.array([quaternion(self.whole(n)[0]) for n in self.names])
        shift = np.array([np.r_[0.0, self.whole(n)[1]] for n in self.names])
        return real, 0.5 * multiply(shift, real)

    def bend(self, p, n, weights):
        """Dual quaternions: elbows and wrists keep their thickness."""
        real, dual = self.dual()
        main = real[weights.argmax(1)]
        sign = np.where(main @ real.T < 0, -1.0, 1.0) * weights
        r, d = sign @ real, sign @ dual
        size = np.linalg.norm(r, axis=1, keepdims=True)
        r, d = r / size, d / size
        back = r * [1, -1, -1, -1]
        moved = multiply(multiply(r, np.c_[np.zeros(len(p)), p]), back)[:, 1:] + 2 * multiply(d, back)[:, 1:]
        return moved, multiply(multiply(r, np.c_[np.zeros(len(n)), n]), back)[:, 1:]


def two_bones(start, end, first, second, pole):
    """Where the elbow (or knee) goes."""
    line = end - start
    far = min(np.linalg.norm(line), (first + second) * 0.999)
    line = unit(line)
    along = (first ** 2 - second ** 2 + far ** 2) / (2 * far)
    out = unit(pole - line * np.dot(pole, line))
    return start + line * along + out * math.sqrt(max(first ** 2 - along ** 2, 0.0)), start + line * far


def sit(bones):
    x = np.array([1.0, 0.0, 0.0])
    lean = lambda degrees: turn(x, math.radians(degrees))
    middle = (bones.head["upperleg01.L"] + bones.head["upperleg01.R"]) / 2
    bones.pose["root"] = (lean(-20), -lean(-20) @ middle)
    for bone, degrees in (("spine05", -19), ("spine04", -15), ("spine03", -9), ("spine02", -5), ("spine01", 0), ("neck01", 8), ("neck02", 6), ("neck03", 2), ("head", -3)):
        bones.set(bone, lean(degrees))
    for side, s in (("L", 1.0), ("R", -1.0)):
        leg(bones, side, s)
        arm(bones, side, s)


def leg(bones, side, s):
    hip = bones.at("pelvis." + side, bones.head["upperleg01." + side])
    knee, ankle = bones.head["lowerleg01." + side], bones.head["foot." + side]
    upper, lower = knee - bones.head["upperleg01." + side], ankle - knee
    x = np.array([1.0, 0.0, 0.0])
    want = np.array([s * 0.13, FLOOR + 0.09, 0.74])
    bend, end = two_bones(hip, want, np.linalg.norm(upper), np.linalg.norm(lower), np.array([s * 0.2, 1.0, 0.3]))
    thigh = aim(upper, x, bend - hip, x)
    bones.set("upperleg01." + side, thigh)
    bones.set("upperleg02." + side, thigh)
    shin = aim(lower, x, end - bend, x)
    bones.set("lowerleg01." + side, shin)
    bones.set("lowerleg02." + side, shin)
    bones.set("foot." + side, turn(x, math.radians(-28)))


def arm(bones, side, s):
    name = lambda bone: bone + "." + side
    # Reaching out brings the shoulders forward a little, and down from the
    # pose the body was built in.
    girdle = turn([0, 1, 0], math.radians(-s * 9)) @ bones.whole("spine01")[0]
    bones.set(name("clavicle"), girdle)
    bones.set(name("shoulder01"), turn([0, 1, 0], math.radians(-s * 9)) @ girdle)
    shoulder = bones.at(name("shoulder01"), bones.head[name("upperarm01")])
    r_elbow, r_wrist = bones.head[name("lowerarm01")], bones.head[name("wrist")]
    upper, lower = r_elbow - bones.head[name("upperarm01")], r_wrist - r_elbow
    knuckles = np.array([bones.head[name("finger%d-1" % i)] for i in (2, 3, 4, 5)])
    palm_middle = knuckles.mean(0)
    r_along, r_across = palm_middle - r_wrist, knuckles[0] - knuckles[3]
    # The rim lies in the crook of the fingers, thumb on the near side.
    grip = WHEEL + np.array([s * RIM * 0.985, RIM * 0.17 * 0.9075, RIM * 0.17 * 0.42])
    across = unit(np.cross(COLUMN, [-1.0, 0, 0]) + np.array([-s * 0.17, 0, 0]))
    along = unit(np.array([-s * 0.30, 0.10, 1.0]))
    hand = aim(r_along, r_across, along, across)
    along, across = hand @ unit(r_along), hand @ unit(r_across - unit(r_along) * np.dot(r_across, unit(r_along)))
    inward = np.cross(along, across) * s
    if inward[0] * s > 0:
        inward = -inward
    knuckle_at = grip - inward * 0.027 - along * 0.002
    wrist = knuckle_at - along * np.linalg.norm(r_along)
    elbow, wrist = two_bones(shoulder, wrist, np.linalg.norm(upper), np.linalg.norm(lower), np.array([s * 0.55, -1.0, -0.15]))
    hinge = np.cross(elbow - shoulder, wrist - elbow)
    r_hinge = np.cross(upper, lower)
    high = aim(upper, r_hinge, elbow - shoulder, hinge)
    low = aim(lower, r_hinge, wrist - elbow, hinge)
    # The turn of the arm in its socket and of the wrist is shared out along it.
    socket = bones.whole(name("shoulder01"))[0]
    bones.set(name("upperarm01"), part_way(high @ socket.T, -0.5, elbow - shoulder) @ high)
    bones.set(name("upperarm02"), high)
    bones.set(name("lowerarm01"), low, elbow)
    bones.set(name("lowerarm02"), part_way(hand @ low.T, 0.6, wrist - elbow) @ low)
    bones.set(name("wrist"), hand, wrist)
    curl = np.cross(along, inward)
    for finger, bends in ((2, (52, 118, 160)), (3, (58, 128, 172)), (4, (62, 134, 178)), (5, (66, 138, 180))):
        for i, degrees in enumerate(bends):
            bones.set(name("finger%d-%d" % (finger, i + 1)), turn(curl, math.radians(degrees)) @ hand)
    # The thumb lies along the near side of the rim.
    for i, (over, down) in enumerate(((10, 14), (16, 22), (24, 40))):
        bones.set(name("finger1-%d" % (i + 1)), turn(along, math.radians(s * over)) @ turn(inward, math.radians(-s * down)) @ hand)


# --- Pictures ----------------------------------------------------------------------

def load(path):
    """A picture as floats, first row at the top."""
    import bpy
    image = bpy.data.images.load(path)
    image.colorspace_settings.name = "Non-Color"
    w, h = image.size
    data = np.empty(w * h * 4, np.float32)
    image.pixels.foreach_get(data)
    bpy.data.images.remove(image)
    return data.reshape(h, w, 4)[::-1]


def save(path, data):
    import bpy
    h, w = data.shape[:2]
    image = bpy.data.images.new("out", w, h, alpha=True)
    image.alpha_mode = "CHANNEL_PACKED"  # colours stay under what's see-through
    image.colorspace_settings.name = "Non-Color"
    image.pixels.foreach_set(np.clip(data[::-1], 0, 1).astype(np.float32).ravel())
    image.filepath_raw = path
    image.file_format = "PNG"
    image.save()
    bpy.data.images.remove(image)


def cut(picture, patch):
    """The part of a picture a patch shows, at the patch's size (area mean)."""
    (u0, v0, u1, v1), (_, _, w, h) = patch
    H, W = picture.shape[:2]
    many = 3
    xs = np.clip(((u0 + (np.arange(w * many) + 0.5) / (w * many) * (u1 - u0)) * W), 0, W - 1).astype(int)
    ys = np.clip(((v0 + (np.arange(h * many) + 0.5) / (h * many) * (v1 - v0)) * H), 0, H - 1).astype(int)
    return picture[ys][:, xs].reshape(h, many, w, many, -1).mean((1, 3))


def blur(a, r):
    kernel = np.exp(-0.5 * (np.arange(-3 * r, 3 * r + 1) / r) ** 2)
    kernel /= kernel.sum()
    size = a.shape
    for axis in (0, 1):
        f = np.fft.rfft(a, axis=axis)
        k = np.zeros(size[axis])
        k[:len(kernel)] = kernel
        k = np.fft.rfft(np.roll(k, -(len(kernel) // 2)))
        a = np.fft.irfft(f * (k[:, None] if axis == 0 else k[None]), size[axis], axis=axis)
    return a


def bleed(picture, solid):
    """Colour spreads out from what's drawn, so nothing dark creeps in at seams
    and round hairs when it's seen from a distance."""
    rgb, a = picture[..., :3] * solid[..., None], solid.astype(float)
    out, done = picture[..., :3].copy(), solid > 0.5
    for r in (2, 6, 18, 50):
        near = blur(a, r)
        fill = np.stack([blur(rgb[..., i], r) for i in range(3)], -1) / np.maximum(near, 1e-4)[..., None]
        take = ~done & (near > 0.01)
        out[take] = fill[take]
        done |= take
    return np.concatenate([out, picture[..., 3:]], -1)


def relief(height, strength):
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * strength
    n = unit(np.stack([-dx, dy, np.ones_like(dx)], -1))
    return n * 0.5 + 0.5


def without_lettering(diffuse):
    """The T-shirt has the MakeHuman project's name on it; plain cloth instead."""
    top = diffuse[:int(0.42 * len(diffuse))]
    bright = top[..., :3]
    odd = (bright.max(-1) - bright.min(-1) > 0.05) | (bright.mean(-1) < 0.66)
    odd = blur(odd.astype(float), 4) > 0.02
    top[odd, :3] = np.median(bright[~odd].reshape(-1, 3), 0)
    return diffuse


def sheet(person, path):
    colour = np.zeros((SHEET, SHEET, 4), np.float32)
    colour[..., :3], colour[..., 3] = 0.3, 1.0
    normal = np.full((SHEET, SHEET, 4), (0.5, 0.5, 1.0, 1.0), np.float32)

    def paste(patch, rgba, bumps=None):
        x, y, w, h = patch[1]
        colour[y:y + h, x:x + w] = rgba
        if bumps is not None:
            normal[y:y + h, x:x + w, :3] = bumps[..., :3]

    folder = os.path.join(SYSTEM, "skins", person["skin"])
    skin = load(os.path.join(folder, next(f for f in os.listdir(folder) if f.endswith(".png"))))
    for patch in (HEAD_PATCH, HAND_PATCH, ARM_PATCH):
        piece = cut(skin, patch)
        light = piece[..., :3].mean(-1)
        # Pores, creases and stubble are darker than the skin round them.
        fine = light - blur(light, 5)
        paste(patch, piece, relief(np.clip(fine, -0.06, 0.06), 9.0))
    folder = os.path.join(SYSTEM, "clothes", person["suit"], person["suit"])
    diffuse = load(folder + "_diffuse.png").copy()
    if person["suit"] == "male_casualsuit06":
        diffuse = without_lettering(diffuse)
    shade = load(folder + "_ao.png")[..., :3].mean(-1)
    diffuse[..., :3] *= (0.35 + 0.65 * shade)[..., None]
    diffuse = bleed(diffuse, diffuse[..., 3] * (diffuse[..., :3].max(-1) > 0.03))
    piece = cut(diffuse, CLOTH_PATCH)
    piece[..., 3] = 1.0
    paste(CLOTH_PATCH, piece, cut(load(folder + "_normal.png"), CLOTH_PATCH))
    if person["hair"]:
        hair = load(os.path.join(SYSTEM, "hair", person["hair"], person["hair"] + "_diffuse.png"))
        piece = cut(bleed(hair, hair[..., 3]), HAIR_PATCH)
        light = piece[..., :3].mean(-1)
        paste(HAIR_PATCH, piece, relief(light - blur(light, 6), 6.0))
    for patch, kind, title in ((BROW_PATCH, "eyebrows", person["brows"]), (LASH_PATCH, "eyelashes", "eyelashes01")):
        hairs = load(os.path.join(SYSTEM, kind, title, title + ".png"))
        paste(patch, cut(bleed(hairs, hairs[..., 3]), patch))
    eye = cut(load(os.path.join(SYSTEM, "eyes", "materials", person["eyes"] + "_eye.png")), EYE_PATCH)
    eye[..., 3] = 1.0
    paste(EYE_PATCH, eye)
    paste(PLAIN_PATCH, *web())
    save(path + "_color.png", colour)
    save(path + "_normal.png", normal)


def place_on(uv, patch):
    (u0, v0, u1, v1), (x, y, w, h) = patch
    top = np.stack([uv[:, 0], 1.0 - uv[:, 1]], 1)
    return (np.array([x, y]) + (top - [u0, v0]) / [u1 - u0, v1 - v0] * [w, h]) / SHEET


def patch_of(uv):
    """Which piece of the skin's picture each triangle is on, -1 for none."""
    top = np.stack([uv[..., 0], 1.0 - uv[..., 1]], -1)
    found = np.full(len(uv), -1)
    for i, patch in enumerate((ARM_PATCH, HAND_PATCH, HEAD_PATCH)):
        u0, v0, u1, v1 = patch[0]
        inside = ((top >= [u0, v0]) & (top <= [u1, v1])).all((1, 2))
        found[inside] = i
    return found


# --- Putting together -----------------------------------------------------------------

def normals(p, tri):
    n = np.zeros_like(p)
    face = np.cross(p[tri[:, 1]] - p[tri[:, 0]], p[tri[:, 2]] - p[tri[:, 0]])
    for i in range(3):
        np.add.at(n, tri[:, i], face)
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)


def flat_list(tri, uv_index):
    """One vertex per pair of place and texture place."""
    pairs = np.stack([tri.ravel(), uv_index.ravel()], 1)
    unique, index = np.unique(pairs, axis=0, return_inverse=True)
    return unique[:, 0], unique[:, 1], index.reshape(-1, 3)


def share_of(bones, weights, names):
    return weights[:, [i for i, n in enumerate(bones.names) if n.split(".")[0].rstrip("0123456789-") in names]].sum(1)


def openness(solid_p, solid_tri, p, n, reach=0.25, rays=48):
    from mathutils import Vector
    from mathutils.bvhtree import BVHTree
    tree = BVHTree.FromPolygons([Vector(q) for q in solid_p], solid_tri.tolist())
    rng = np.random.default_rng(3)
    way = unit(rng.normal(size=(rays, 3)))
    out = np.ones(len(p))
    for i in range(len(p)):
        aims = way * np.where(way @ n[i] < 0, -1.0, 1.0)[:, None]
        start = Vector(p[i] + n[i] * 0.002)
        hit = 0.0
        for d in aims:
            found = tree.ray_cast(start, Vector(d), reach)
            if found[0] is not None:
                hit += float(d @ n[i]) * 2.0 * (1.0 - 0.6 * found[3] / reach)
        out[i] = 1.0 - hit / rays
    return np.clip(out, 0.0, 1.0)


def web():
    """The straps' weave, brushed metal beside it and a cap's crown below."""
    x, y, w, h = PLAIN_PATCH[1]
    rows, cols = np.mgrid[0:h, 0:w].astype(float)
    rng = np.random.default_rng(5)
    grain = blur(rng.normal(size=(h, w)), 1)
    grain /= grain.std()
    height = 0.5 + 0.5 * np.sin(cols * 2.1) * np.where((rows // 3) % 2 == 0, 1, -1)
    light = 0.62 + 0.2 * height + 0.05 * grain
    metal = cols > w * 0.62
    streak = np.repeat(blur(rng.normal(size=(h, w)), 1).mean(1, keepdims=True), w, 1)
    light = np.where(metal, 0.62 + 0.6 * streak + 0.02 * grain, light)
    height = np.where(metal, 0.5, height)
    crown = rows > h * 0.5
    round_ = cols / w * 6 % 1.0
    seam = np.minimum(round_, 1 - round_) * w / 6
    stitch = np.exp(-((seam - 4) / 1.0) ** 2) * (rows % 4 < 2.6)
    height = np.where(crown, 1 - np.exp(-(seam / 1.6) ** 2) + 0.5 * stitch, height)
    light = np.where(crown, 0.8 - 0.4 * np.exp(-(seam / 1.4) ** 2) + 0.15 * stitch + 0.03 * grain, light)
    return np.dstack([light] * 3 + [np.ones_like(light)]), relief(height, 0.7)


def web_place(u, v, area):
    """`area` picks the weave, the metal or the crown; u and v run 0-1 in it."""
    x, y, w, h = PLAIN_PATCH[1]
    x0, x1, y0, y1 = {"weave": (0.02, 0.58, 0.02, 0.48), "metal": (0.66, 0.97, 0.04, 0.46), "crown": (0.0, 1.0, 0.54, 0.99)}[area]
    return np.stack([x + (x0 + np.asarray(u) * (x1 - x0)) * w, y + (y0 + np.asarray(v) * (y1 - y0)) * h], -1) / SHEET


def cross(a, b):
    return a[0] * b[1] - a[1] * b[0]


def hull_path(points, start, end):
    """The way a taut strap takes from start to end over points (2D), kept on the
    outside of them; the points run anticlockwise."""
    chain = []
    for q in [start, *points, end]:
        while len(chain) > 1 and cross(chain[-1] - chain[-2], q - chain[-1]) <= 0:
            chain.pop()
        chain.append(np.asarray(q, float))
    chain = np.array(chain)
    far = np.r_[0, np.cumsum(np.linalg.norm(np.diff(chain, axis=0), axis=1))]
    steps = np.linspace(0, far[-1], 34)
    return np.stack([np.interp(steps, far, chain[:, i]) for i in (0, 1)], 1), far[-1]


def grid_faces(rows, cols, closed=False):
    out = []
    for i in range(rows - 1):
        for k in range(cols if closed else cols - 1):
            a, b = i * cols + k, i * cols + (k + 1) % cols
            out += [[a, b, b + cols], [a, b + cols, a + cols]]
    return np.array(out)


class Extras:
    """Harness and cap, modelled on whoever wears them."""

    def __init__(self, p, tri):
        from mathutils import Vector
        from mathutils.bvhtree import BVHTree
        self.vector = Vector
        self.tree = BVHTree.FromPolygons([Vector(q) for q in p], tri.tolist())
        self.pieces = []

    def ray(self, start, way, reach=1.2):
        found = self.tree.ray_cast(self.vector(start), self.vector(unit(way)), reach)
        return None if found[0] is None else np.array(found[0])

    def add(self, p, faces, uv, kind, flag=None, outward=None):
        n = normals(p, faces)
        if outward is not None and (n * outward(p)).sum() < 0:
            faces, n = faces[:, ::-1], -n
        self.pieces.append((p, n, faces, uv, np.full(len(p), KINDS[kind]), np.zeros(len(p)) if flag is None else flag))

    def strap(self, columns, length, middle):
        """Webbing through columns of points side by side, with an edge."""
        grid = np.stack(columns, 1)  # along, across
        rows, cols = grid.shape[:2]
        flat = grid.reshape(-1, 3)
        out = normals(flat, grid_faces(rows, cols))
        if (out * (flat - middle)).sum() < 0:
            out = -out
        out = out.reshape(grid.shape)
        top = grid + out * 0.0055
        ring = np.concatenate([(grid - out * 0.001)[:, :1], top, (grid - out * 0.001)[:, -1:]], 1)
        across = np.r_[0.0, np.linspace(0.03, 0.97, cols), 1.0]
        # Mirrored back and forth, for the patch doesn't repeat.
        along = np.abs((np.linspace(0, length / 0.16, rows) + 1) % 2 - 1)
        uv = web_place(np.tile(across, (rows, 1)), np.tile(along[:, None], (1, cols + 2)), "weave")
        self.add(ring.reshape(-1, 3), grid_faces(rows, cols + 2), uv.reshape(-1, 2), "belt", outward=lambda p: p - middle)

    def harness(self):
        centre = np.array([0.0, 0.30, -0.02])
        for s in (-1.0, 1.0):
            columns = []
            for k in np.linspace(-0.024, 0.024, 5):
                x = s * 0.092 + k
                hits = []
                for a in np.radians(np.arange(-32, 128, 4.0)):  # from the belly up and over
                    way = np.array([0, math.sin(a), math.cos(a)])
                    at = self.ray(np.array([x, centre[1], centre[2]]) + way * 0.34, -way, 0.3)
                    if at is not None and at[2] < 0.22:  # not the knees
                        hits.append([at[2], at[1]])
                low = self.ray([x * 0.45, LAP, 0.6], [0, 0, -1])
                path, length = hull_path([h for h in hits if h[1] > LAP + 0.06], [low[2] + 0.006, LAP], [-0.395, 0.47])
                # They come together at the buckle.
                lean = np.clip((LAP + 0.225 - path[:, 1]) / 0.22, 0, 1) * (path[:, 0] > 0)
                columns.append(np.stack([x - s * 0.055 * lean, path[:, 1], path[:, 0]], 1))
            self.strap(columns, length, centre)
        columns = []
        for k in np.linspace(-0.024, 0.024, 5):
            hits = []
            for a in np.radians(np.arange(4, 178, 4.0)):
                way = np.array([math.cos(a), 0, math.sin(a)])
                high = LAP + k - 0.11 * abs(math.cos(a)) ** 2
                at = self.ray(np.array([0, high, -0.02]) + way * 0.235, -way, 0.2)
                if at is not None and abs(at[0]) < 0.2:
                    hits.append([at[0], at[2]])
            path, length = hull_path(hits, [0.225, -0.07], [-0.225, -0.07])
            columns.append(np.stack([path[:, 0], LAP + k - 0.11 * np.clip(np.abs(path[:, 0]) / 0.2, 0, 1.3) ** 2, path[:, 1] + 0.002], 1))
        self.strap(columns, length, np.array([0, 0.08, -0.05]))
        front = self.ray([0, LAP + 0.003, 0.6], [0, 0, -1])
        self.box(front + [0, 0, 0.010], np.array([0.031, 0.029, 0.009]))

    def box(self, at, half):
        """A buckle with rounded edges."""
        a = np.linspace(0, 2 * math.pi, 24, endpoint=False)
        shape = np.stack([np.sign(np.cos(a)) * np.abs(np.cos(a)) ** 0.35, np.sign(np.sin(a)) * np.abs(np.sin(a)) ** 0.35], 1)
        rings = []
        for size, deep in ((1.0, -1.0), (1.0, 0.45), (0.95, 0.85), (0.88, 1.0), (0.45, 1.0), (0.42, 0.8), (0.01, 0.8)):
            rings.append(np.c_[shape * size * half[:2], np.full(24, deep * half[2])])
        p = np.concatenate(rings)
        uv = web_place(p[:, 0] / half[0] * 0.5 + 0.5, p[:, 1] / half[1] * 0.5 + 0.5, "metal")
        self.add(p + at, grid_faces(len(rings), 24, True), uv, "metal", outward=lambda q: q - at + [0, 0, half[2]])

    def cap(self, head, up, forward):
        """A baseball cap, pulled down to just over the brows."""
        side = np.cross(up, forward)
        out = []
        for a in np.radians(np.arange(0, 360, 10.0)):
            way = side * math.cos(a) + forward * math.sin(a)
            base = head + up * (0.026 + 0.010 * math.sin(a))
            at = self.ray(base + way * 0.3, -way, 0.3)
            out.append([(at - head) @ side, (at - head) @ forward])
        out = np.array(out)
        wide = (out[:, 0].max() - out[:, 0].min()) / 2 + 0.004
        deep = (out[:, 1].max() - out[:, 1].min()) / 2 + 0.005
        middle = (out[:, 1].max() + out[:, 1].min()) / 2
        top = self.ray(head + up * 0.4, -up, 0.4)
        high = (top - head) @ up + 0.016
        steps, rings = 48, 12
        a = np.arange(steps + 1) / steps * 2 * math.pi + math.pi / 2
        rows = []
        for i in range(rings + 1):
            t = i / rings
            lift = math.sin(t * math.pi / 2) ** 0.92
            shrink = max(1 - lift ** 2.7, 0) ** (1 / 2.5)
            front = np.clip(np.sin(a), 0, 1)
            shrink_ = shrink * (1 + 0.05 * front ** 2 * lift * (1 - lift) * 4)
            low = 0.022 + 0.012 * np.sin(a)  # lower at the back
            level = low + (high - low) * lift
            rows.append(head + side * (np.cos(a) * wide * shrink_)[:, None] + forward * (middle + np.sin(a) * deep * shrink_)[:, None] + up * level[:, None])
        # Turned in at the band.
        rows.insert(0, rows[0] - (rows[0] - head - forward * middle) * 0.05 + up * 0.012)
        p = np.concatenate(rows)
        u = np.tile(np.arange(steps + 1) / steps, len(rows))
        v = np.repeat(np.r_[0, np.arange(rings + 1) / rings], steps + 1)
        # The two panels in front are another colour on some.
        flag = ((u < 1 / 6 + 0.001) | (u > 5 / 6 - 0.001)).astype(float)
        self.add(p, grid_faces(len(rows), steps + 1), web_place(u, v, "crown").reshape(-1, 2), "cap", flag, outward=lambda q: q - head)
        crown = rows[1]
        # The peak, bent down at both sides.
        across, out_steps = 21, 8
        angles = np.linspace(-57, 57, across)
        for face, lift in ((1, 0.0016), (-1, -0.0016)):
            peak = []
            for i in range(out_steps):
                t = i / (out_steps - 1)
                b = np.radians(angles)
                reach = 0.072 * t * np.cos(b * 1.575).clip(0.0) ** 0.5
                start = side * (np.sin(b) * wide * 0.985)[:, None] + forward * (middle + np.cos(b) * deep * 0.985)[:, None]
                edge = 1 - 0.8 * t ** 12
                out = reach / 0.072  # none at the corners, where it runs into the band
                drop = -0.016 * out - 0.55 * (np.sin(b) * wide) ** 2 * out ** 0.8 / wide
                level = 0.0235 + 0.012 * np.cos(b) + drop + lift * edge
                peak.append(head + start + forward * reach[:, None] + up * level[:, None])
            q = np.concatenate(peak)
            uv = web_place(np.tile(np.linspace(0.02, 0.146, across), out_steps), np.repeat(np.linspace(0.1, 0.9, out_steps), across), "crown").reshape(-1, 2)
            self.add(q, grid_faces(out_steps, across), uv, "cap", np.zeros(len(q)), outward=lambda q, face=face: np.broadcast_to(up * face, q.shape))
        knob = np.stack([np.r_[[side * math.cos(b) * r + forward * math.sin(b) * r + up * h for b in np.linspace(0, 2 * math.pi, 12, endpoint=False)]] for r, h in ((0.008, 0.0), (0.0075, 0.003), (0.004, 0.005), (0.0002, 0.0055))])
        q = knob.reshape(-1, 3) + head + up * (high - 0.001) + forward * middle
        self.add(q, grid_faces(4, 12, True), web_place(np.full(48, 0.08), np.full(48, 0.5), "crown"), "cap", np.zeros(48), outward=lambda q: q - head)

    def joined(self):
        shift = np.cumsum([0] + [len(q[0]) for q in self.pieces])
        out = [np.concatenate([q[i] for q in self.pieces]) for i in (0, 1, 3, 4, 5)]
        return (*out, np.concatenate([q[2] + s for q, s in zip(self.pieces, shift)]))


def build(title, person, weights, base):
    rest_dm, vt, tri, uv_index, groups = base
    body = rest_dm.copy()
    for target, amount in person["targets"].items():
        for line in open(os.path.join(BODY, target + ".target")):
            if line[0] not in "#\n":
                part = line.split()
                body[int(part[0])] += amount * np.array([float(x) for x in part[1:4]])
    bones = Skeleton(body * SCALE)
    sit(bones)
    pieces = []

    def add(p, w, faces, uv_faces, places, kind, layer):
        p = p * SCALE
        q, n = bones.bend(p, normals(p, faces), w)
        n = normals(q, faces)
        at, uv_at, index = flat_list(faces, uv_faces)
        wheel = share_of(bones, w, ("lowerarm", "wrist", "finger", "metacarpal")) + 0.5 * share_of(bones, w, ("upperarm",))
        head = 1.0 - np.clip(w[:, [i for i, b in enumerate(bones.names) if b.startswith(("spine", "clavicle", "shoulder", "root", "pelvis", "upper", "lower", "wrist", "finger", "metacarpal", "breast", "foot", "toe"))]].sum(1) + share_of(bones, w, ("neck",)) * 0.6, 0, 1)
        pieces.append({"p": q[at], "n": n[at], "tri": index, "uv": places(uv_at), "arm": wheel[at], "head": head[at], "kind": np.broadcast_to(kind(q, p)[at] if callable(kind) else kind, len(at)), "layer": layer})

    fit, scales, gone = read_fit(os.path.join(SYSTEM, "clothes"), person["suit"])
    # The body, without what the clothes hide.
    hidden = np.isin(tri, list(gone)).any(1)
    skin = (groups == "body") & ~hidden
    patch = patch_of(vt[uv_index])
    for i, area in enumerate((ARM_PATCH, HAND_PATCH, HEAD_PATCH)):
        chosen = skin & (patch == i)
        if chosen.any():
            add(body, weights, tri[chosen], uv_index[chosen], lambda k, area=area: place_on(vt[k], area), KINDS["skin"], "solid")
    print(title, "skin off the sheet:", int((skin & (patch < 0)).sum()), "of", int(skin.sum()))

    def dress(folder, name, area, kind, layer, texture=None):
        fit, scales, _ = read_fit(os.path.join(SYSTEM, folder), name)
        _, t, f, tf, _ = read_obj(os.path.join(SYSTEM, folder, name, name + ".obj"))
        at, w = hang(body, weights, fit, scales)
        add(at, w, f, tf, lambda k: place_on(t[k], area), kind, layer)

    waist = 1.55  # decimetres above MakeHuman's middle
    cloth = lambda q, p: np.where(p[:, 1] > waist * SCALE, KINDS["shirt"], KINDS["trousers"])
    if person["suit"] == "male_worksuit01":
        cloth = KINDS["trousers"]
    dress("clothes", person["suit"], CLOTH_PATCH, cloth, "solid")
    dress("eyes", "low-poly", EYE_PATCH, KINDS["eye"], "solid")
    dress("eyebrows", person["brows"], BROW_PATCH, KINDS["hair"], "hair")
    dress("eyelashes", "eyelashes01", LASH_PATCH, KINDS["hair"], "hair")
    if person["hair"]:
        dress("hair", person["hair"], HAIR_PATCH, KINDS["hair"], "hair")

    solid = [q for q in pieces if q["layer"] == "solid"]
    shift = np.cumsum([0] + [len(q["p"]) for q in solid])
    everything = np.concatenate([q["p"] for q in solid]), np.concatenate([q["tri"] + s for q, s in zip(solid, shift)])
    parts = {}
    half = np.array([-1.0, 1.0, -1.0])  # into the car's directions: facing -Z
    worn = everything[1][(np.concatenate([q["kind"] for q in solid]) < 0.95)[everything[1]].all(1)]
    belts = Extras(everything[0], worn)
    belts.harness()
    p, n, uv, kind, _, faces = belts.joined()
    opened = openness(*everything, p, n)
    harness = p, n, uv, np.stack([opened, 0 * kind, 0 * kind, kind], 1), faces
    hairy = [q for q in pieces if q["layer"] == "hair"]
    shift = np.cumsum([len(everything[0])] + [len(q["p"]) for q in hairy])
    hatted = Extras(np.concatenate([everything[0]] + [q["p"] for q in hairy]), np.concatenate([everything[1]] + [q["tri"] + s for q, s in zip(hairy, shift)]))
    r = bones.whole("head")[0]
    eyes = (bones.at("head", bones.head["eye.L"]) + bones.at("head", bones.head["eye.R"])) / 2
    hatted.cap(eyes + r @ np.array([0, 0.0, -0.075]), r @ np.array([0, 1.0, 0]), r @ np.array([0, 0, 1.0]))
    p, n, uv, kind, flag, faces = hatted.joined()
    parts[title + "Cap"] = p * half, n * half, np.stack([np.ones(len(p)), flag, np.ones(len(p)), kind], 1), uv, faces
    for layer in ("solid", "hair"):
        chosen = [q for q in pieces if q["layer"] == layer]
        shift = np.cumsum([0] + [len(q["p"]) for q in chosen])
        p, n, uv = (np.concatenate([q[k] for q in chosen]) for k in ("p", "n", "uv"))
        opened = openness(*everything, p, n) if layer == "solid" else np.full(len(p), 0.85)
        color = np.stack([opened] + [np.concatenate([q[k] for q in chosen]) for k in ("arm", "head", "kind")], 1)
        faces = np.concatenate([q["tri"] + s for q, s in zip(chosen, shift)])
        # What's all under the clothes goes.
        faces = faces[(opened[faces] > 0.04).any(1) | (color[faces, 3] < 0.99).any(1)]
        used, faces = np.unique(faces, return_inverse=True)
        p, n, uv, color, faces = p[used], n[used], uv[used], color[used], faces.reshape(-1, 3)
        if layer == "solid":
            faces = np.concatenate([faces, harness[4] + len(p)])
            p, n, uv, color = (np.concatenate([a, b]) for a, b in zip((p, n, uv, color), harness))
        parts[title + ("" if layer == "solid" else "Hair")] = (p * half, n * half, color, uv, faces)
    return parts


def main():
    base = read_obj(os.path.join(BODY, "base.obj"))
    names = list(json.load(open(os.path.join(BODY, "default.mhskel")))["bones"])
    weights = np.zeros((len(base[0]), len(names)))
    for bone, pairs in json.load(open(os.path.join(BODY, "default_weights.mhw")))["weights"].items():
        pairs = np.array(pairs)
        weights[pairs[:, 0].astype(int), names.index(bone)] = pairs[:, 1]
    weights[weights.sum(1) == 0, names.index("root")] = 1.0
    weights /= weights.sum(1, keepdims=True)
    chosen = os.environ.get("ONLY", ",".join(PEOPLE)).split(",")
    parts = {}
    for title in chosen:
        parts.update(build(title, PEOPLE[title], weights, base))
        if not os.environ.get("NO_SHEETS"):
            sheet(PEOPLE[title], os.path.join(OUT, "driver_" + title.lower()))
    write_glb(os.path.join(OUT, "drivers.glb"), parts, "Demo Hill driver_mesh.py")


main()
