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
          1 hand; on hair 1 where a hat or longer hair covers it, on a beard how far out of
          the skin, on gear which of GEAR), b how far along with the head,
          a what it is (KINDS)
Hair that doesn't come with the person is on a second sheet, with 1 added to U;
a beard's UVs are in tiles of its own picture.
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
KINDS = {"skin": 1.0, "shirt": 0.85, "trousers": 0.7, "eye": 0.55, "gear": 0.47, "hair": 0.4, "beard": 0.33, "belt": 0.25, "cap": 0.1, "metal": 0.0}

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

# Green of what's worn on the head: a hard hat's shell, a beer can, black plastic,
# dark glass, a straw, cigarette paper, brass.
GEAR = {"shell": 0.0, "can": 0.15, "plastic": 0.3, "glass": 0.45, "straw": 0.6, "paper": 0.75, "brass": 0.9}
# Hair more than one of them wears: its place on the second sheet, and what is
# cut off of it, in metres from between the eyes (up, and out of the face).
LONGER = {
    "Long": ("long01", ((0.0, 0.0, 1.0, 1.0), (0, 0, 1024, 1024)), lambda p: p[:, 1] > -0.235),
    "Mullet": ("long01", ((0.0, 0.0, 1.0, 1.0), (0, 0, 1024, 1024)), lambda p: (p[:, 1] > -0.200) & (p[:, 2] < -0.085 - 0.25 * np.clip(p[:, 1] + 0.02, 0, 1))),
    "Afro": ("afro01", ((0.0, 0.0, 1.0, 1.0), (1024, 0, 1024, 1024)), lambda p: p[:, 1] > -1),
}
WEARS = {"Young": ("Long", "Mullet"), "Old": ("Long", "Mullet"), "Dark": ("Afro",), "Stout": ("Long", "Mullet")}
BEARD_TILE = 0.050  # metres
BEARD_LAYERS = 6
BEARDS = {"Moustache": 0.0075, "Horseshoe": 0.0080, "Goatee": 0.0110, "Full": 0.0140}  # length, metres


def beard_fields(p):
    """How thick each beard grows (0-1) at places on the head, measured from
    between the eyes."""
    x, y, z = np.abs(p[:, 0]), p[:, 1], p[:, 2]
    soft = lambda inside, width=0.004: np.clip(inside / width + 0.5, 0, 1)
    front = soft(z + 0.012, 0.01)
    lips = np.hypot(x / 0.0255, (y + 0.0635) / 0.0095)
    clear = soft((lips - 1.0) * 0.009, 0.003)
    droop = 0.0535 + 0.26 * np.clip(x - 0.012, 0, 1)
    lip = front * soft(y + droop, 0.003) * soft(-0.0465 - 0.15 * x - y + 0.004, 0.004) * soft(0.036 - x) * clear
    lip = np.maximum(lip, front * clear * soft(0.034 - x) * soft(x - 0.0225, 0.003) * soft(y + 0.070) * soft(-0.053 - y))
    down = front * soft(0.0385 - x) * soft(x - 0.0235) * soft(-0.055 - y) * soft(y + 0.108, 0.008)
    below = np.where(y < -0.0635, soft((np.hypot(x / 0.029, (y + 0.0635) / 0.0145) - 1.0) * 0.012, 0.003), 1.0)
    chin = below * soft(z + 0.030, 0.01) * soft(0.0315 - x, 0.006) * soft(-0.0795 - y, 0.004) * soft(y + 0.124, 0.006) * clear
    # Along the jaw, from the sideburns down; the cheek above it stays bare.
    line = np.interp(-z, [-0.035, -0.010, 0.030, 0.055, 0.070], [-0.052, -0.058, -0.046, -0.030, 0.012])
    ear = np.maximum(soft(-z - 0.052, 0.006) * soft(y + 0.075, 0.010), soft(x - 0.066, 0.004))
    jaw = (1 - ear) * soft(line - y, 0.009) * soft(y + 0.125, 0.010) * soft(z + 0.084, 0.008) * clear * below
    return {"Moustache": lip, "Horseshoe": np.maximum(lip, down), "Goatee": np.maximum(np.maximum(lip, down * soft(y + 0.10)), chin), "Full": np.maximum(np.maximum(lip, jaw), chin)}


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


def shared_hair(path):
    """The second sheet, every head of hair made equally dark: the person's own
    colour comes over it."""
    colour = np.full((1024, 2048, 4), (0.2, 0.2, 0.2, 0.0), np.float32)
    for name, patch, _ in LONGER.values():
        folder = os.path.join(SYSTEM, "hair", name)
        hair = load(os.path.join(folder, next(f for f in sorted(os.listdir(folder)) if f.endswith("diffuse.png"))))
        piece = np.clip(cut(bleed(hair, hair[..., 3]), patch), 0, 1)
        # Strands stand out more than the picture has them.
        tone = piece[..., :3].mean(-1) + 0.01
        piece[..., :3] *= np.clip((tone / np.maximum(blur(tone, 14), 0.01)) ** 1.8, 0.3, 2.2)[..., None]
        light = (piece[..., :3] ** 2.2 @ [0.3, 0.59, 0.11])[piece[..., 3] > 0.5].mean()
        piece[..., :3] *= (0.048 / light) ** (1 / 2.2)
        x, y, w, h = patch[1]
        colour[y:y + h, x:x + w] = piece
    save(path, colour)


def bristles(path, size=512):
    """Hairs lying down the face; alpha is how far out of the skin each still is."""
    rng = np.random.default_rng(8)
    tall, light = np.zeros((size, size)), np.full((size, size), 0.45)
    for _ in range(5200):
        x, y = rng.uniform(0, size, 2)
        long_, bend, grey = rng.uniform(45, 120), rng.normal(0, 0.30), rng.uniform(0.35, 1.0)
        most = rng.uniform(0.45, 1.0)
        t = np.linspace(0, 1, int(long_))
        xs = (x + bend * long_ * t ** 1.5).astype(int) % size
        ys = (y + long_ * t).astype(int) % size
        for wide in (0, 1):
            k = (xs + wide) % size
            high = most * (1 - 0.75 * t)
            over = high > tall[ys, k]
            tall[ys[over], k[over]], light[ys[over], k[over]] = high[over], grey
    save(path, np.dstack([light, light, light, tall]))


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

    def tube(self, points, radius, kind="gear", flag=0.0, sides=7, close=False):
        points = np.asarray(points, float)
        way = unit(np.gradient(points, axis=0)) if not close else unit(np.roll(points, -1, 0) - np.roll(points, 1, 0))
        first = unit(np.cross(way, [0.31, 0.93, 0.17]))
        other = np.cross(way, first)
        a = np.linspace(0, 2 * math.pi, sides, endpoint=False)
        radius = np.broadcast_to(radius, len(points))
        rings = points[:, None] + (first[:, None] * np.cos(a)[None, :, None] + other[:, None] * np.sin(a)[None, :, None]) * radius[:, None, None]
        if close:
            rings = np.concatenate([rings, rings[:1]])
        else:  # capped
            rings = np.concatenate([np.repeat(points[:1, None], sides, 1), rings, np.repeat(points[-1:, None], sides, 1)])
        p = rings.reshape(-1, 3)
        middle = np.repeat(np.concatenate([points, points[:1]]) if close else np.concatenate([points[:1], points, points[-1:]]), sides, 0)
        self.add(p, grid_faces(len(rings), sides, True), web_place(np.full(len(p), 0.08), np.full(len(p), 0.5), "crown"), kind, np.full(len(p), flag), outward=lambda q: q - middle)

    def lathe(self, at, axis, profile, flags, sides=20):
        """Turned round an axis: rows of (radius, height)."""
        axis = unit(axis)
        first = unit(np.cross(axis, [0.31, 0.13, 0.93]))
        other = np.cross(axis, first)
        a = np.linspace(0, 2 * math.pi, sides, endpoint=False)
        ring = np.cos(a)[:, None] * first + np.sin(a)[:, None] * other
        p = np.concatenate([at + ring * r + axis * h for r, h in profile])
        middle = at + axis * np.mean([h for _, h in profile])
        self.add(p, grid_faces(len(profile), sides, True), web_place(np.full(len(p), 0.08), np.full(len(p), 0.5), "crown"), "gear", np.repeat(flags, sides), outward=lambda q: q - middle)

    def shades(self, head, r):
        """Aviators: brass wire, dark glass bowed round the face."""
        z = lambda x: 0.0365 - 4.6 * x * x
        for s in (-1.0, 1.0):
            a = np.linspace(0, 2 * math.pi, 28, endpoint=False)
            # A drop: flat along the brow, deepest towards the cheek.
            x = 0.0315 + 0.0255 * np.sign(np.cos(a)) * np.abs(np.cos(a)) ** 0.85 + 0.003 * np.clip(-np.sin(a), 0, 1)
            y = np.where(np.sin(a) > 0, 0.0125 * np.abs(np.sin(a)) ** 0.7, -0.0275 * np.abs(np.sin(a)) ** 0.9) - 0.002
            rim = np.stack([s * x, y, z(x)], 1)
            rows = [np.array([0.0315 * s, -0.007, 0]) * [1, 1, 0] + (rim - [0.0315 * s, -0.007, 0]) * [f, f, 1] + [0, 0, 0.0025 * (1 - f * f)] for f in (1.0, 0.66, 0.33, 0.01)]
            p = np.concatenate(rows) @ r.T + head
            self.add(p, grid_faces(4, 28, True), web_place(np.full(len(p), 0.08), np.full(len(p), 0.5), "crown"), "gear", np.full(len(p), GEAR["glass"]), outward=lambda q: np.broadcast_to(r @ [0, 0, 1.0], q.shape))
            self.tube(rim @ r.T + head, 0.0011, flag=GEAR["brass"], sides=5, close=True)
            temple = np.array([[0.0585, 0.002, z(0.0585)], [0.070, 0.002, 0.004], [0.079, 0.000, -0.035], [0.083, -0.004, -0.085], [0.082, -0.022, -0.100]]) * [s, 1, 1]
            self.tube(temple @ r.T + head, 0.0012, flag=GEAR["brass"], sides=5)
        for y in (0.0095, 0.001):
            self.tube(np.array([[-0.0105, y, 0.0355], [0, y + 0.002, 0.0385], [0.0105, y, 0.0355]]) @ r.T + head, 0.0010, flag=GEAR["brass"], sides=5)

    def cigarette(self, head, r):
        lips = np.array([-0.012, -0.0635, 0.026])
        way = unit(np.array([-0.35, -0.22, 1.0]))
        at = lambda d: (lips + way * d) @ r.T + head
        self.tube([at(0), at(0.024)], 0.0040, flag=GEAR["paper"] + 0.02, sides=10)
        self.tube([at(0.024), at(0.071)], 0.0039, flag=GEAR["paper"], sides=10)
        self.tube([at(0.071), at(0.078)], [0.0038, 0.0028], flag=GEAR["paper"] + 0.06, sides=10)

    def helmet(self, head, up, forward, lips):
        """A hard hat with a beer can on each side and a straw from both."""
        side, wide, deep, middle, high = self.measure(head, up, forward, 0.010)
        wide, deep, high = wide + 0.014, deep + 0.015, high + 0.025
        a = np.linspace(0, 2 * math.pi, 49)
        rows = []
        for reach, level in ((0.0, 0.028), (0.4, 0.027), (1.0, 0.0245), (1.02, 0.028), (0.4, 0.0315), (0.0, 0.033)):
            out = 0.011 + 0.034 * np.clip((np.sin(a) - 0.35) / 0.6, 0, 1) ** 1.3
            rows.append((1 + reach * out / wide, 1 + reach * out / deep, level))
        crown = [(np.full(49, math.cos(i / 14 * math.pi / 2) ** 0.80 + 1e-4),) * 2 + (0.033 + (high - 0.033) * math.sin(i / 14 * math.pi / 2),) for i in range(1, 15)]
        p = np.concatenate([head + side * (np.cos(a) * wide * kx)[:, None] + forward * (middle + np.sin(a) * deep * kz)[:, None] + up * h for kx, kz, h in rows + crown])
        # Three ribs over the top.
        q = p - head
        rib = np.exp(-((np.abs(q @ side) / 0.006) ** 2)) + 0.7 * np.exp(-(((np.abs(q @ side) - 0.030) / 0.005) ** 2))
        p = p + up * (0.006 * rib * np.clip((q @ up - 0.06) / 0.04, 0, 1))[:, None]
        self.add(p, grid_faces(len(rows + crown), 49), web_place(np.full(len(p), 0.08), np.full(len(p), 0.5), "crown"), "gear", np.zeros(len(p)), outward=lambda k: k - head)
        for s in (-1.0, 1.0):
            foot = head + side * s * (wide + 0.036) + up * 0.012 + forward * (middle + 0.004)
            can, brass = GEAR["can"], GEAR["brass"]
            self.lathe(foot, up, [(0.001, 0.003), (0.022, 0.0), (0.026, 0.002), (0.0325, 0.012), (0.033, 0.013), (0.033, 0.104), (0.0325, 0.105), (0.027, 0.118), (0.0275, 0.121), (0.025, 0.121), (0.024, 0.117), (0.001, 0.117)], [brass] * 4 + [can] * 2 + [brass] * 6, 24)
            for h in (0.022, 0.078):  # the cradle
                ring = np.linspace(0, 2 * math.pi, 24, endpoint=False)
                self.tube([foot + up * h + (side * math.cos(b) + forward * math.sin(b)) * 0.0345 for b in ring], 0.0024, flag=GEAR["plastic"], sides=5, close=True)
                self.tube([foot + up * h - side * s * 0.034, foot + up * (h + 0.004) - side * s * 0.052], 0.0040, flag=GEAR["plastic"], sides=6)
            corner = np.array([foot + up * 0.112, foot + up * 0.140 + forward * 0.010, foot + up * 0.142 + forward * 0.040, foot + up * 0.095 + forward * 0.100 - side * s * 0.010,
                               foot + up * 0.020 + forward * 0.122 - side * s * 0.030, foot - up * 0.045 + forward * 0.118 - side * s * 0.062, lips + side * s * 0.020 - up * 0.010 + forward * 0.018, lips + side * s * 0.005])
            far = np.r_[0, np.cumsum(np.linalg.norm(np.diff(corner, axis=0), axis=1))]
            steps = np.linspace(0, far[-1], 40)
            straw = np.stack([np.interp(steps, far, corner[:, i]) for i in range(3)], 1)
            for _ in range(8):
                straw[1:-1] = (straw[:-2] + straw[1:-1] * 2 + straw[2:]) / 4
            self.tube(straw, 0.0027, flag=GEAR["straw"], sides=6)

    def stetson(self, head, up, forward):
        """Felt, sweated through and sat on."""
        side, wide, deep, middle, high = self.measure(head, up, forward, 0.010)
        a = np.linspace(0, 2 * math.pi, 49)
        rows, flag = [], []
        brim = lambda f, lift: head + side * (np.cos(a) * (wide + 0.003 + 0.078 * f * (1 - 0.22 * np.abs(np.cos(a)) * f)))[:, None] + forward * (middle + np.sin(a) * (deep + 0.003 + 0.083 * f))[:, None] + up * (0.030 + lift + 0.052 * f * f * np.cos(a) ** 2 - 0.018 * f * np.sin(a) ** 2)[:, None]
        for f, lift in [(0.0, -0.002), (0.35, -0.002), (0.7, -0.002), (1.0, -0.002), (1.0, 0.002), (0.7, 0.002), (0.35, 0.002), (0.0, 0.002)]:
            rows.append(brim(f, lift))
            flag.append(0.0)
        for t in np.linspace(0.0, 1, 20):
            # Straight up the sides, rolled over at the top, then down into the
            # crease that runs along the crown; pinched in front by the fingers.
            wall = min(t / 0.70, 1.0)
            over = np.clip((t - 0.55) / 0.45, 0, 1)
            shrink = (1.02 - 0.13 * wall) * (1 - over ** 1.9) + 0.002
            front = np.clip(np.sin(a), 0, 1)
            pinch = 1 - 0.30 * front ** 1.5 * np.clip(wall * 1.6 - 0.75, 0, 1) * (1 - over)
            level = 0.030 + (high - 0.012) * math.sin(min(wall, 1.0) * math.pi / 2) ** 0.95 - 0.004 * over
            dip = 0.026 * over ** 1.5 * (0.6 + 0.4 * np.abs(np.sin(a)))
            slope = -0.012 * np.sin(a) * wall * (1 - over)  # higher behind than in front
            rows.append(head + side * (np.cos(a) * wide * shrink * pinch)[:, None] + forward * (middle + np.sin(a) * deep * shrink)[:, None] + up * (level - dip + slope)[:, None])
            flag.append(1.0 if t < 0.17 else 0.0)
        p = np.concatenate(rows)
        self.add(p, grid_faces(len(rows), 49), web_place(np.tile(np.linspace(0.05, 0.11, 49), len(rows)), np.repeat(np.linspace(0.2, 0.8, len(rows)), 49), "crown").reshape(-1, 2), "cap", np.repeat(flag, 49), outward=lambda q: q - head)

    def measure(self, head, up, forward, tilt):
        """How far the head (and hair) reaches where a hat's band sits."""
        side = np.cross(up, forward)
        out = []
        for a in np.radians(np.arange(0, 360, 10.0)):
            way = side * math.cos(a) + forward * math.sin(a)
            base = head + up * (0.026 + tilt * math.sin(a))
            at = self.ray(base + way * 0.3, -way, 0.3)
            out.append([(at - head) @ side, (at - head) @ forward])
        out = np.array(out)
        top = self.ray(head + up * 0.4, -up, 0.4)
        return side, (out[:, 0].max() - out[:, 0].min()) / 2 + 0.004, (out[:, 1].max() - out[:, 1].min()) / 2 + 0.005, (out[:, 1].max() + out[:, 1].min()) / 2, (top - head) @ up + 0.016

    def cap(self, head, up, forward, tilt=0.012, peaked=True):
        """A baseball cap, pulled down to just over the brows; without its peak, a
        bandana knotted at the back."""
        side, wide, deep, middle, high = self.measure(head, up, forward, tilt * 0.83)
        if not peaked:
            wide, deep, high = wide - 0.001, deep - 0.001, high - 0.011
        steps, rings = 48, 12
        a = np.arange(steps + 1) / steps * 2 * math.pi + math.pi / 2
        rows = []
        for i in range(rings + 1):
            t = i / rings
            lift = math.sin(t * math.pi / 2) ** 0.92
            shrink = max(1 - lift ** 2.7, 0) ** (1 / 2.5)
            front = np.clip(np.sin(a), 0, 1)
            shrink_ = shrink * (1 + 0.05 * front ** 2 * lift * (1 - lift) * 4)
            low = 0.022 + tilt * np.sin(a)  # lower at the back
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
        if not peaked:
            knot = head + forward * (middle - deep - 0.004) + up * (0.022 - tilt)
            self.lathe(knot, forward, [(0.001, -0.009), (0.009, -0.006), (0.011, 0.0), (0.007, 0.008)], [0.0] * 4, 10)
            self.pieces[-1] = (*self.pieces[-1][:4], np.full(len(self.pieces[-1][4]), KINDS["cap"]), self.pieces[-1][5])
            for s, long_ in ((-1.0, 0.085), (1.0, 0.070)):
                t = np.linspace(0, 1, 7)[:, None]
                spine = knot + side * s * 0.030 * t - up * long_ * t - forward * 0.010 * np.sin(t * 3)
                broad = side * (0.006 + 0.010 * np.sin(t * 2.4)) + up * s * 0.004 * t
                for face in (1, -1):
                    self.add(np.concatenate([spine - broad, spine + broad]), grid_faces(2, 7), web_place(np.full(14, 0.08), np.full(14, 0.5), "crown"), "cap", np.zeros(14), outward=lambda q, face=face: np.broadcast_to(-forward * face, q.shape))
            return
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
                level = 0.0235 + tilt * np.cos(b) + drop + lift * edge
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


def halved(tri, *fields):
    """Every triangle cut into four, for whatever is known at the corners."""
    edges = np.sort(np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]]), 1)
    unique, index = np.unique(edges, axis=0, return_inverse=True)
    ab, bc, ca = len(fields[0]) + index.reshape(3, -1)
    a, b, c = tri.T
    out = np.concatenate([np.stack(t, 1) for t in ((a, ab, ca), (ab, b, bc), (ca, bc, c), (ab, bc, ca))])
    return (out, *(np.concatenate([f, (f[unique[:, 0]] + f[unique[:, 1]]) / 2]) for f in fields))


def grow(body, weights, tri, groups, bones, between):
    """Beards: layers of the face's own skin, each a little further out, that show
    fewer and fewer hairs."""
    rest = body * SCALE
    local = rest - between
    face = tri[(groups == "body")]
    face = face[(np.abs(local[face]) < [0.1, 0.15, 0.13]).all((1, 2)) & (local[face, 2] > -0.095).all(1)]
    # Not the inside of the mouth.
    n_rest = normals(rest, tri[groups == "body"])
    q, _ = bones.bend(rest, n_rest, weights)
    n = normals(q, tri[groups == "body"])
    down = bones.whole("head")[0] @ np.array([0, -1.0, 0.25])
    mouth = (np.hypot(local[:, 0] / 0.0245, (local[:, 1] + 0.0635) / 0.0085) < 1) | ((local[:, 2] < 0.024 - 10 * local[:, 0] ** 2) & (np.abs(local[:, 0]) < 0.022) & (local[:, 1] < -0.045) & (local[:, 1] > -0.090) & (n_rest[:, 2] < 0.2))
    face = face[~mouth[face].any(1)]
    coarse = face, q, n, local
    fine = halved(face, q, n, local)
    out = {}
    for name in BEARDS:
        # A moustache's edge is finer than the face's own triangles.
        face, q, n, local = coarse if name == "Full" else fine
        uv = np.stack([np.arctan2(local[:, 0], local[:, 2] + 0.055) * 0.085, -local[:, 1]], 1) / BEARD_TILE
        long_ = BEARDS[name]
        grows = beard_fields(local)[name]
        keep = face[(grows[face] > 0.02).any(1)]
        used, index = np.unique(keep, return_inverse=True)
        index = index.reshape(-1, 3)
        p, nn, colors, uvs, faces = [], [], [], [], []
        for layer in range(BEARD_LAYERS):
            t = layer / (BEARD_LAYERS - 1)
            push = unit(n[used] + down * 0.9 * t) * (0.0004 + long_ * t * (0.35 + 0.65 * grows[used]))[:, None]
            p.append(q[used] + push)
            nn.append(n[used])
            # Shows where the hair is taller than this; thin growth is short.
            colors.append(np.stack([np.full(len(used), 0.45 + 0.55 * t), 1 - (1 - 0.92 * t) * np.clip(grows[used], 0, 1), np.ones(len(used)), np.full(len(used), KINDS["beard"])], 1))
            uvs.append(uv[used] - [0, 0.10 * t])
            faces.append(index + layer * len(used))
        out[name] = tuple(np.concatenate(k) for k in (p, nn, uvs, colors, faces))
    return out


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

    between = ((bones.head["eye.L"] + bones.head["eye.R"]) / 2)

    def add(p, w, faces, uv_faces, places, kind, layer, name_of=""):
        p = p * SCALE
        q, n = bones.bend(p, normals(p, faces), w)
        n = normals(q, faces)
        at, uv_at, index = flat_list(faces, uv_faces)
        wheel = share_of(bones, w, ("lowerarm", "wrist", "finger", "metacarpal")) + 0.5 * share_of(bones, w, ("upperarm",))
        head = 1.0 - np.clip(w[:, [i for i, b in enumerate(bones.names) if b.startswith(("spine", "clavicle", "shoulder", "root", "pelvis", "upper", "lower", "wrist", "finger", "metacarpal", "breast", "foot", "toe"))]].sum(1) + share_of(bones, w, ("neck",)) * 0.6, 0, 1)
        if layer == "hair" and kind == KINDS["hair"] and name_of == "hair":
            wheel = np.ones(len(p))  # their own: all of it goes under longer hair
        elif layer not in ("solid", "hair"):
            wheel = np.clip((p[:, 1] - between[1] - 0.030) / 0.008, 0, 1)  # goes under a hat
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

    def dress(folder, name, area, kind, layer, keep=None):
        fit, scales, _ = read_fit(os.path.join(SYSTEM, folder), name)
        _, t, f, tf, _ = read_obj(os.path.join(SYSTEM, folder, name, name + ".obj"))
        at, w = hang(body, weights, fit, scales)
        if keep is not None:
            stays = keep(at * SCALE - between)[f].all(1)
            f, tf = f[stays], tf[stays]
            # It hangs from the head, whatever the back is doing.
            w = np.zeros_like(w)
            w[:, bones.names.index("head")] = 1.0
        aside = [1.0, 0.0] if keep is not None else [0.0, 0.0]
        size = [1.0, 2.0] if keep is not None else [1.0, 1.0]  # the second sheet is half as high
        add(at, w, f, tf, lambda k: place_on(t[k], area) * size + aside, kind, layer, folder)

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

    for style in WEARS[title]:
        name, area, keep = LONGER[style]
        dress("hair", name, area, KINDS["hair"], style, keep)
    beards = grow(body, weights, tri, groups, bones, between)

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
    head_and_hair = np.concatenate([everything[0]] + [q["p"] for q in hairy]), np.concatenate([everything[1]] + [q["tri"] + s for q, s in zip(hairy, shift)])
    r = bones.whole("head")[0]
    eyes = (bones.at("head", bones.head["eye.L"]) + bones.at("head", bones.head["eye.R"])) / 2
    crown, up, forward = eyes + r @ np.array([0, 0.0, -0.075]), r @ np.array([0, 1.0, 0]), r @ np.array([0, 0, 1.0])
    for name, make in {
        "Cap": lambda on: on.cap(crown, up, forward),
        "CapBack": lambda on: on.cap(crown + up * 0.004, up, -forward, -0.004),
        "Bandana": lambda on: on.cap(crown, up, forward, 0.014, False),
        "Cowboy": lambda on: on.stetson(crown, up, forward),
        "BeerHelmet": lambda on: on.helmet(crown, up, forward, eyes + r @ np.array([0, -0.0635, 0.030])),
        "Shades": lambda on: on.shades(eyes, r),
        "Cigarette": lambda on: on.cigarette(eyes, r),
    }.items():
        extras = Extras(*head_and_hair)
        make(extras)
        p, n, uv, kind, flag, faces = extras.joined()
        parts[title + name] = p * half, n * half, np.stack([np.ones(len(p)), flag, np.ones(len(p)), kind], 1), uv, faces
    for name, (p, n, uv, color, faces) in beards.items():
        parts[title + name] = p * half, n * half, color, uv, faces
    for layer in ("solid", "hair", *WEARS[title]):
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
        parts[title + {"solid": "", "hair": "Hair"}.get(layer, layer)] = (p * half, n * half, color, uv, faces)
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
    if not os.environ.get("NO_SHEETS"):
        shared_hair(os.path.join(OUT, "driver_hair.png"))
        bristles(os.path.join(OUT, "driver_bristles.png"))
    write_glb(os.path.join(OUT, "drivers.glb"), parts, "Demo Hill driver_mesh.py")


main()
