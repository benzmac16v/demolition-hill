# SPDX-License-Identifier: GPL-3.0-or-later
"""Fills the engine bays of the modelled cars: each style with every engine it
may have (`engines` in game/scripts/vehicle/car_specs.gd), together with its
radiator, battery, brake servo, inner wings, hoses and wires, as one mesh in
the car's own axes.

    blender -b -P scripts/photoreal/build-engines.py -- game/assets/photoreal [STYLE ...]

Writes engines/STYLE_ENGINE.glb with two meshes: `Near`, and `Far` for a distance.
The room there is comes from the car's own model (STYLE.glb) and from CARS.
"""
import json
import math
import pathlib
import struct
import sys

import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import engines
from engine_kit import (ALLOY, BLACK, BODY, CHROME, CLEAR, CORE, EXHAUST, IRON, PAINTED, PLASTIC, PLATED, RIBBED, RUBBER, STEEL, WHITE, Kit, place, rounded, turned, unit, vec)
from engines import COPPER, DARK, GOLD, RED, CAST
from glb import write_glb

# From the game: the firewall's place, its top and bottom, the front axle's z and
# y, how far its arches reach from it, and half the car's width.
CARS = {
    "sedan": (-1.035, 0.270, -0.464, -1.500, -0.370, 0.450, 0.990),
    "coupe": (-0.656, 0.261, -0.468, -1.460, -0.350, 0.445, 0.980),
    "wagon": (-1.085, 0.271, -0.464, -1.540, -0.378, 0.450, 0.990),
    "hatch": (-0.814, 0.267, -0.464, -1.200, -0.339, 0.380, 0.800),
    "van": (-1.860, 0.310, -0.440, -1.600, -0.356, 0.450, 1.000),
    "muscle": (-0.533, 0.271, -0.469, -1.475, -0.339, 0.435, 0.960),
    "fleet": (-1.074, 0.257, -0.464, -1.460, -0.353, 0.435, 0.980),
    "wedge": (-0.828, 0.256, -0.465, -1.275, -0.334, 0.405, 0.875),
    "econobox": (-0.998, 0.263, -0.463, -1.250, -0.350, 0.385, 0.845),
    "cruiser": (-1.152, 0.273, -0.463, -1.460, -0.356, 0.435, 0.985),
    "compact": (-1.052, 0.275, -0.462, -1.315, -0.334, 0.390, 0.855),
    "minivan": (-1.360, 0.308, -0.460, -1.480, -0.363, 0.415, 0.960),
    "midsize": (-1.170, 0.324, -0.462, -1.360, -0.339, 0.415, 0.920),
    "suv": (-1.003, 0.396, -0.413, -1.425, -0.350, 0.465, 0.925),
    "offroader": (-0.790, 0.398, -0.334, -1.425, -0.357, 0.460, 0.850),
    "backwoods": (-0.780, 0.388, -0.354, -1.300, -0.328, 0.475, 0.845),
}
FITTED = {
    "sedan": ["small_block", "inline_six"], "coupe": ["small_block", "inline_six"], "wagon": ["big_wagon", "inline_six"],
    "hatch": ["inline_four"], "van": ["small_block", "inline_six", "inline_four"], "muscle": ["big_block"], "fleet": ["small_block"],
    "wedge": ["port_v8", "v6"], "econobox": ["cross_four"], "cruiser": ["late_v8"], "compact": ["twin_cam_four"], "minivan": ["cross_v6"],
    "midsize": ["twin_cam_four"], "suv": ["late_v8"],
    "offroader": ["diesel_five"], "backwoods": ["diesel_six"],
}
LATE = ("cruiser", "compact", "minivan", "midsize", "suv", "backwoods")  # plastic tanks, airbox, relays
DRUM = 0.56     # the wheel housings' inner faces
WALL = 0.546    # the inner wings, just inside them
CLEARANCE = 0.022


def model(path):
    raw = open(path, "rb").read()
    size = struct.unpack("<I", raw[12:16])[0]
    head, body = json.loads(raw[20:20 + size]), raw[28 + size:]

    def read(i):
        a = head["accessors"][i]
        v = head["bufferViews"][a["bufferView"]]
        kind = {5126: "<f4", 5123: "<u2", 5125: "<u4"}[a["componentType"]]
        wide = {"SCALAR": 1, "VEC3": 3}[a["type"]]
        return np.frombuffer(body, kind, a["count"] * wide, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, wide)
    return {m["name"]: read(m["primitives"][0]["attributes"]["POSITION"]).astype(float) for m in head["meshes"]}


class Bay:
    """The room under one car's hood."""

    def __init__(self, folder, style):
        self.style = style
        self.wall, self.high, self.low, self.axle, self.hub, self.reach, half = CARS[style]
        self.face = self.wall - 0.0135
        parts = model(folder / f"{style}.glb")
        self.hood = parts["Hood"]
        fittings = parts["Fittings"]
        front = self.hood[:, 2].min()
        near = fittings[(fittings[:, 2] < front + 0.6) & (abs(fittings[:, 0]) < 0.5) & (abs(fittings[:, 1]) < 0.2)]
        self.nose = near[:, 2].max() + 0.012
        self.lid = abs(self.hood[:, 0]).max()
        self.late = style in LATE
        self.shelf = self.hub + self.reach + 0.060  # over the wheel housings

    def under(self, x, z):
        """How low the hood comes round these places."""
        x, z = np.atleast_1d(x), np.atleast_1d(z)
        out = np.empty(len(x))
        h = self.hood
        for i in range(0, len(x), 500):
            a, b = x[i:i + 500, None], z[i:i + 500, None]
            d = np.hypot(h[None, :, 0] - a, h[None, :, 2] - b)
            close = d < 0.055
            y = np.where(close, h[None, :, 1], np.inf).min(1)
            nearest = h[d.argmin(1), 1]
            out[i:i + 500] = np.where(np.isfinite(y), y, nearest)
        return out

    def top(self, x, z):
        return float(self.under(x, z)[0]) - CLEARANCE

    def give(self, z):
        """How far something at `z` goes along with a crushed nose, 0 to 1."""
        return np.clip((self.face - 0.05 - np.asarray(z)) / (self.face - 0.05 - self.nose), 0.0, 1.0)

    def sits(self, z, hang=0.0):
        return (float(self.give(z)), 0.0, hang)

    def rides(self, p):
        g = self.give(p[:, 2])
        return np.column_stack([g, np.zeros(len(p)), np.zeros(len(p))])


def hanging(bay, z, at, hang=0.3):
    """Tips to one side once the car is wrecked."""
    g = float(bay.give(z))
    return lambda p: np.column_stack([np.full(len(p), g), np.zeros(len(p)), np.clip(0.5 + (p[:, 0] - at) * 2.5, 0, 1) * hang])


# --- What the body itself has there ------------------------------------------------------

def shell(k, b, support):
    """Inner wings, the panel the radiator hangs from, and what casts shade."""
    shelf = b.shelf
    zs = np.linspace(b.nose - 0.01, b.face, 15 if k.near else 6)
    for side in (-1, 1):
        rows = []
        for z in zs:
            edge = min(b.top(side * (b.lid - d), z) for d in (0.06, 0.03, 0.0)) - 0.006
            at = min(shelf, edge - 0.03)
            foot = 0.0 if abs(z - b.axle) < b.reach + 0.03 else b.hub + 0.03
            out = b.lid - 0.022
            section = [(WALL, foot), (WALL, (foot + at) / 2), (WALL, at - 0.02), (WALL + 0.008, at - 0.005), (WALL + 0.025, at), ((WALL + out) / 2, at + 0.006), (out - 0.018, at + 0.012), (out - 0.004, at + 0.022), (out, edge - 0.004), (out + 0.012, edge)]
            rows.append([(side * x, y, z) for x, y in section])
        k.sheet(rows, BODY, WHITE, b.rides, 0.0015)
        if k.near:
            for z in np.linspace(zs[1], zs[-2], 6):  # bolts that hold the outer wing
                edge = b.top(side * (b.lid - 0.03), z) - 0.006
                k.bolt((side * (b.lid - 0.012), edge, z), (0, 1, 0), 0.0065, follow=b.sits(z))
            z = b.axle
            k.sweep([(side * (WALL + 0.06), shelf + 0.006, z - b.reach * 0.9), (side * (WALL + 0.06), shelf + 0.012, z), (side * (WALL + 0.06), min(shelf + 0.006, 0.2), min(z + b.reach * 0.9, b.face - 0.02))], 0.006, BODY, WHITE, 6, 3, follow=b.rides)
        if b.style in ("econobox", "compact", "minivan", "midsize", "wedge"):
            z = min(b.axle, b.face - 0.13)
            x = side * min(WALL + 0.055, b.lid - 0.10)
            k.lathe([(0.088, 0.0), (0.082, 0.016), (0.062, 0.030), (0.045, 0.033), (0.030, 0.033)], (x, shelf + 0.002, z), (0, 1, 0), BODY, WHITE, 28, 0.004, b.sits(z))
            k.lathe([(0.030, 0.030), (0.030, 0.040), (0.018, 0.046), (0.0, 0.046)], (x, shelf + 0.002, z), (0, 1, 0), RUBBER, DARK, 18, follow=b.sits(z))
            for i in range(3):
                a = i * math.tau / 3 + 0.4
                k.bolt((x + math.cos(a) * 0.054, shelf + 0.033, z + math.sin(a) * 0.054), (0, 1, 0), 0.007, follow=b.sits(z))
    # The panel: a tie bar over the radiator, posts and a lower member.
    w = b.lid - 0.05
    f = b.sits(support)
    xs = np.linspace(-w, w, 13 if k.near else 5)
    tops = [b.top(x, support - 0.02) - 0.004 for x in xs]
    rows = [[(x, y + dy, support + dz) for dz, dy in ((-0.045, -0.006), (-0.040, 0.0), (0.014, 0.0), (0.020, -0.005), (0.020, -0.035))] for x, y in zip(xs, tops)]
    k.sheet(rows, BODY, WHITE, f, 0.0015)
    for side in (-1, 1):
        k.box((0.05, 0.40, 0.012), (side * 0.37, -0.16, support + 0.002), BODY, WHITE, follow=f)
        foot = b.hub + 0.03
        high = b.top(side * 0.47, support) - 0.03
        k.box((WALL - 0.37, high - foot, 0.003), (side * (WALL + 0.37) / 2, (high + foot) / 2, support + 0.004), BODY, WHITE, follow=f, steps=1)
    k.box((0.80, 0.045, 0.05), (0, b.hub + 0.01, support), BODY, WHITE, follow=f)
    # A shelf of sheet metal from there to the lip over the grille.
    lip = b.hood[:, 2].min() + 0.045
    if support - lip > 0.07:
        rows = []
        for z in np.linspace(lip, support - 0.035, 5):
            # No wider than the hood already is there: its corners are swept back.
            out = abs(b.hood[b.hood[:, 2] < z - 0.01][:, 0]).max() - 0.05
            rows.append([(x, min(b.top(x, z), b.top(x, support)) - 0.014 - 0.03 * max(0.0, 1 - (z - lip) / 0.08), z) for x in np.linspace(-out, out, 13)])
        k.sheet(rows, BODY, WHITE, b.rides, 0.0015)
        for x in np.linspace(-w * 0.8, w * 0.8, 6):
            k.bolt((x, b.top(x, support - 0.05) - 0.012, support - 0.055), (0, 1, 0), 0.0065, follow=f)
    # The latch, and its striker's hole.
    y = b.top(0, support) - 0.012
    k.box((0.085, 0.05, 0.03), (0, y - 0.02, support - 0.030), PLATED, GOLD, follow=f)
    k.box((0.018, 0.012, 0.034), (0.0, y + 0.004, support - 0.030), BLACK, (0.01, 0.01, 0.01), follow=f)
    k.wire([(0.03, y - 0.02, support - 0.02), (0.2, y - 0.03, support + 0.03), (-WALL + 0.04, 0.06, support + 0.12), (-WALL + 0.03, 0.10, b.axle), (-WALL + 0.05, b.high - 0.12, b.face)], 0.0035, (0.05, 0.05, 0.05), follow=b.rides)
    # Nothing to draw, but in the light's way.
    def wall(*corners):
        k.shell.append((corners, [(0, 1, 2), (0, 2, 3)]))
    wall((-1, b.low, b.wall), (1, b.low, b.wall), (1, b.high + 0.04, b.wall), (-1, b.high + 0.04, b.wall))
    wall((-1, -0.45, b.nose - 0.02), (1, -0.45, b.nose - 0.02), (1, 0.15, b.nose - 0.02), (-1, 0.15, b.nose - 0.02))
    for side in (-1, 1):
        wall((side * 0.57, -0.5, b.nose), (side * 0.57, -0.5, b.wall), (side * 0.57, 0.05, b.wall), (side * 0.57, 0.05, b.nose))
        wall((side * (b.lid + 0.01), -0.4, b.nose), (side * (b.lid + 0.01), -0.4, b.wall), (side * (b.lid + 0.01), 0.22, b.wall), (side * (b.lid + 0.01), 0.22, b.nose))


def radiator(k, b, support, upper, lower, hub, fan):
    """Hangs behind the panel. `upper` and `lower`: which side its pipes are on.
    Returns where the hoses fit: [(place, way), ...] and the overflow's spigot."""
    f = b.sits(support)
    wide = 0.64 if b.lid > 0.68 else 0.58
    top = b.top(0.0, support + 0.03) - 0.012
    top = min(top, *(b.top(s * wide / 2, support + 0.035) for s in (-1, 1)))
    low = b.hub + 0.02
    z = support + 0.050
    thick = 0.05
    metal = (ALLOY, CAST) if b.late else (BLACK, DARK)
    if b.late or fan == "electric":
        # Tanks at the sides, plastic and ribbed.
        k.box((wide - 0.09, top - low - 0.02, thick * 0.8), (0, (top + low) / 2 - 0.006, z), CORE, (0.42, 0.42, 0.43) if b.late else (0.16, 0.15, 0.14), bevel=0.001, follow=f, steps=1)
        for side in (-1, 1):
            k.prism([(-0.026, -0.032), (0.026, -0.032), (0.026, 0.032), (-0.026, 0.032)], low, top - 0.012, PLASTIC if b.late else BLACK, DARK, 0.012, 0.006, None, (side * (wide / 2 - 0.022), 0, z), np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]]).T, 2, follow=f)
            for y in np.arange(low + 0.05, top - 0.04, 0.05) if k.near else ():
                k.box((0.054, 0.005, 0.068), (side * (wide / 2 - 0.022), y, z), PLASTIC if b.late else BLACK, DARK, bevel=0.0015, follow=f)
        k.box((wide - 0.08, 0.016, thick), (0, top - 0.014, z), *metal, follow=f)
        out = [(vec(upper * (wide / 2 - 0.022), top - 0.055, z + 0.030), vec(0, 0.1, 1)), (vec(lower * (wide / 2 - 0.022), low + 0.06, z + 0.030), vec(0, 0, 1))]
        neck = vec(wide / 2 - 0.022, top - 0.020, z)  # on the overflow bottle's side
    else:
        # Brass tanks over and under the core, painted black.
        k.box((wide, top - low - 0.13, thick * 0.8), (0, (top + low) / 2 - 0.012, z), CORE, (0.17, 0.155, 0.14), bevel=0.001, follow=f, steps=1)
        k.prism([(-wide / 2, -0.030), (wide / 2, -0.030), (wide / 2, 0.018), (wide / 2 - 0.03, 0.036), (-wide / 2 + 0.03, 0.036), (-wide / 2, 0.018)], -0.034, 0.034, BLACK, DARK, 0.012, 0.010, 1, (0, top - 0.048, z), curve=2, follow=f)
        k.box((wide, 0.055, 0.06), (0, low + 0.022, z), BLACK, DARK, bevel=0.01, follow=f)
        for s in (-1, 1):
            k.box((0.012, top - low - 0.03, 0.062), (s * (wide / 2 + 0.004), (top + low) / 2, z), BLACK, DARK, follow=f)
        for y in (top - 0.082, low + 0.052):
            k.box((wide + 0.004, 0.008, 0.064), (0, y, z), BLACK, (0.16, 0.12, 0.05), follow=f)  # solder
        out = [(vec(upper * wide * 0.33, top - 0.052, z + 0.032), vec(0, 0.1, 1)), (vec(lower * wide * 0.33, low + 0.022, z + 0.028), vec(0, 0, 1))]
        neck = vec(wide * 0.12, top - 0.018, z)
    for p, way in out:
        k.lathe([(0.024, 0.0), (0.021, 0.006), (0.0205, 0.05), (0.0225, 0.053), (0.0205, 0.057)], p, way, *(metal if not b.late else (PLASTIC, DARK)), 18, follow=f)
    # Filler with its cap a finger's breadth under the hood.
    k.lathe([(0.020, -0.01), (0.020, 0.0)], neck, (0, 1, 0), *metal, 18, follow=f)
    k.lathe([(0.030, -0.006), (0.033, 0.0), (0.033, 0.005), (0.026, 0.007), (0.024, 0.011), (0.010, 0.012), (0.0, 0.012)], neck, (0, 1, 0), CHROME, (0.66, 0.64, 0.58), 24, 0.001, f)
    for s in (-1, 1):
        k.box((0.020, 0.004, 0.018), neck + [s * 0.034, 0.003, 0], CHROME, (0.66, 0.64, 0.58), bevel=0.0015, follow=f)
    spigot = neck + [0, -0.002, 0.022]
    k.sweep([spigot - [0, 0, 0.004], spigot + [0, 0, 0.012]], 0.004, *metal, 8, 1, follow=f)
    back = z + thick / 2 + 0.008
    if fan == "electric":
        fh = min(top - low - 0.05, 0.36)
        r = fh / 2 - 0.02
        cy = low + 0.03 + fh / 2
        cx = -upper * 0.05
        a = np.linspace(0, math.tau, 49 if k.near else 17)
        side_ = np.maximum(abs(np.cos(a)), abs(np.sin(a)))
        rows = [np.column_stack([cx + np.cos(a) * rr, cy + np.sin(a) * rr, np.full(len(a), zz)]) for rr, zz in ((np.minimum((fh / 2 + 0.012) / side_, 1.25 * fh / 2), back - 0.004), ((r + 0.02) * np.ones(len(a)), back + 0.018), ((r + 0.008) * np.ones(len(a)), back + 0.024), ((r + 0.006) * np.ones(len(a)), back + 0.048))]
        k.sheet(rows, PLASTIC, DARK, f, 0.002)
        k.lathe([(0.0, 0.0), (0.040, 0.0), (0.044, 0.005), (0.044, 0.045), (0.036, 0.052), (0.0, 0.054)], (cx, cy, back + 0.020), (0, 0, 1), BLACK, DARK, 22, follow=f)
        for i in range(4):
            g = i * math.pi / 2 + 0.6
            k.box((0.016, r + 0.01, 0.008), (cx + math.cos(g) * r / 2, cy + math.sin(g) * r / 2, back + 0.044), PLASTIC, DARK, turned(0, 0, math.degrees(g) - 90), follow=f)
        for i in range(7):
            g = i * math.tau / 7
            o, s = vec(math.cos(g), math.sin(g), 0), vec(-math.sin(g), math.cos(g), 0)
            rows = [[vec(cx, cy, back + 0.022) + o * rr + s * (u * 0.032 + 0.1 * (rr - 0.04) ** 1.3 * 2) + [0, 0, u * 0.010] for u in (-1, 0, 1)] for rr in np.linspace(0.04, r - 0.004, 5)]
            k.sheet(rows, PLASTIC, (0.06, 0.06, 0.062), f, 0.0015)
        k.wire([(cx + 0.03, cy + 0.02, back + 0.07), (cx + 0.10, cy + r * 0.8, back + 0.055), (cx + 0.16, top - 0.02, back + 0.02), (WALL - 0.05, top - 0.03, back)], 0.005, follow=f)
        rear = back + 0.076
    elif hub is not None:
        # Shroud: from the radiator's edges in to a ring round the fan.
        r = fan + 0.018
        a = np.linspace(0, math.tau, 57 if k.near else 17)
        c, s = np.cos(a), np.sin(a)
        cy = (top + low) / 2
        hw, hh = wide / 2 - 0.004, (top - low) / 2 - 0.01
        square = np.minimum(hw / np.maximum(abs(c), 1e-6), hh / np.maximum(abs(s), 1e-6))
        edge = np.column_stack([c * square, cy + s * square])
        ring = np.column_stack([hub[0] + c * r, np.clip(hub[1] + s * r, low - 0.07, top + 0.02)])
        end = hub[2] + 0.012
        rows = []
        for t, zz in ((0.0, back - 0.004), (0.0, back + 0.010), (0.55, back + 0.010 + (end - 0.05 - back) * 0.45), (0.94, end - 0.045), (1.0, end - 0.030), (1.0, end)):
            p = edge * (1 - t) + ring * t
            rows.append(np.column_stack([p, np.full(len(a), zz)]))
        g = np.array([b.sits(support)] * 1)
        k.sheet(rows, PLASTIC if b.style not in ("sedan", "wagon") else BLACK, DARK, f, 0.002)
        for s_ in (-1, 1):
            k.bolt((s_ * (hw - 0.02), top - 0.03, back + 0.012), (0, 0, 1), 0.0065, follow=f)
        rear = end
    return out, spigot, rear, top


def battery(k, b, x, z, top, side, starter, block):
    """`x`, `z` its middle and `top` the height of its posts' tips."""
    high, wide, long = 0.170, 0.165, 0.225
    f = hanging(b, z, x, 0.35)
    base = top - 0.022 - high
    case = (PLASTIC, (0.04, 0.04, 0.042))
    k.box((wide, high, long), (x, base + high / 2, z), *case, bevel=0.005, follow=f)
    k.box((wide + 0.006, 0.022, long + 0.006), (x, base + high - 0.011, z), *(case if b.style not in ("econobox", "compact", "sedan") else (PLASTIC, (0.32, 0.30, 0.27))), bevel=0.003, follow=f)
    for dz in (-0.055, 0.055):  # the two strips of caps
        k.box((0.045, 0.012, 0.088), (x - side * 0.012, base + high + 0.005, z + dz), PLASTIC, (0.45, 0.32, 0.02) if b.style in ("sedan", "wagon", "van") else (0.05, 0.05, 0.05), bevel=0.004, follow=f)
    k.box((0.004, 0.07, 0.15), (x - side * (wide / 2 + 0.0005), base + high * 0.5, z), PAINTED, (0.5, 0.48, 0.42), bevel=0.0005, follow=f)
    k.box((0.0046, 0.018, 0.13), (x - side * (wide / 2 + 0.0006), base + high * 0.62, z), PAINTED, (0.38, 0.04, 0.03), bevel=0.0005, follow=f)
    # Tray, and the strap with its two long bolts.
    k.box((wide + 0.03, 0.005, long + 0.03), (x, base - 0.004, z), BLACK, DARK, follow=b.sits(z))
    k.box((0.02, 0.06, long * 0.8), (x + side * 0.05, base - 0.036, z), BLACK, DARK, follow=b.sits(z))
    k.box((0.022, 0.008, long + 0.05), (x + side * 0.05, base + high + 0.005, z), BLACK, DARK, follow=f)
    for s in (-1, 1):
        k.sweep([(x + side * 0.05, base - 0.004, z + s * (long / 2 + 0.014)), (x + side * 0.05, base + high + 0.022, z + s * (long / 2 + 0.014))], 0.0035, STEEL, GOLD, 8, 1, follow=f)
        k.bolt((x + side * 0.05, base + high + 0.009, z + s * (long / 2 + 0.014)), (0, 1, 0), 0.007, follow=f)
    for s, tint, aim in ((-1, RED, starter), (1, (0.02, 0.02, 0.02), block)):
        post = vec(x - side * 0.052, base + high, z + s * 0.085)
        k.lathe([(0.0095, 0.0), (0.0085, 0.020), (0.0, 0.021)], post, (0, 1, 0), STEEL, (0.33, 0.32, 0.31), 14, follow=f)
        k.lathe([(0.0098, 0.004), (0.017, 0.004), (0.017, 0.016), (0.0098, 0.016)], post, (0, 1, 0), PLATED, (0.42, 0.42, 0.38), 14, follow=f)
        k.box((0.022, 0.011, 0.014), post + [-side * 0.02, 0.010, 0], PLATED, (0.42, 0.42, 0.38), follow=f)
        # White and green bloom where the acid got at it.
        k.lathe([(0.021, 0.0), (0.019, 0.004), (0.011, 0.007)], post, (0, 1, 0), PAINTED, (0.45, 0.55, 0.50), 9, follow=f)
        if aim is not None:
            aim = np.asarray(aim, float)
            w0 = (float(b.give(z)), 0.0, 0.25)
            k.sweep([post + [-side * 0.03, 0.010, 0], post + [-side * 0.065, 0.008, s * 0.012], post + [-side * 0.085, -0.06, s * 0.03], (post + aim) / 2 + [0, -0.05, 0.02], aim], 0.0065, RUBBER, tint, 8, 7, ends=(w0, (0, 1, 0), (0, 0, 0.35)))


def bottle(k, b, x, z, top, high=0.17, long=0.13, wide=0.10, tint=(0.66, 0.66, 0.58), cap=(0.03, 0.06, 0.2), pump=True):
    """Milky plastic, for the washers or the overflow. Returns its spout."""
    f = hanging(b, z, x, 0.3)
    base = top - high - 0.022
    q = [(-wide / 2, -long / 2), (wide / 2, -long / 2), (wide / 2, long / 2), (-wide / 2, long / 2)]
    k.prism(q, -high, 0.0, CLEAR, tint, 0.022, 0.014, 4, (x, top - 0.022, z), np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]]).T, 3, follow=f)
    k.box((wide + 0.003, 0.006, long + 0.003), (x, base + high * 0.52, z), CLEAR, tint, bevel=0.002, follow=f)
    k.lathe([(0.022, 0.0), (0.022, 0.010), (0.025, 0.011), (0.025, 0.018), (0.0, 0.020)], (x, top - 0.022, z - long * 0.2), (0, 1, 0), PLASTIC, cap, 18, follow=f)
    if pump:
        k.lathe([(0.0, 0.0), (0.015, 0.0), (0.015, 0.05), (0.0, 0.05)], (x - math.copysign(wide / 2 + 0.008, x), base + 0.03, z), (0, 1, 0), PLASTIC, DARK, 14, follow=f)
    return vec(x - math.copysign(wide / 2, x), base + 0.03, z + long * 0.3)


def brakes(k, b, vacuum):
    """Servo and master cylinder on the driver's side of the firewall."""
    r = 0.112 if b.lid > 0.72 else 0.098
    at = vec(-0.42 if b.lid > 0.68 else -0.40, min(b.high, b.top(-0.42, b.face - 0.1)) - r - 0.012, b.face)
    gold = (PLATED, (0.62, 0.52, 0.28)) if b.style in ("sedan", "wagon", "van", "coupe", "muscle") else (BLACK, DARK)
    k.lathe([(r * 0.9, 0.0), (r * 0.97, 0.008), (r * 0.97, 0.034), (r * 1.03, 0.038), (r * 1.03, 0.046), (r * 0.95, 0.050), (r * 0.9, 0.075), (r * 0.55, 0.098), (r * 0.5, 0.104), (0.0, 0.104)], at, (0, 0, -1), *gold, 40, 0.004)
    for i in range(6):
        a = i * math.tau / 6
        k.box((0.016, 0.012, 0.020), at + [math.cos(a) * r, math.sin(a) * r, -0.042], *gold, turned(0, 0, math.degrees(a)), 0.002)
    k.lathe([(0.011, 0.0), (0.011, 0.016), (0.007, 0.018), (0.007, 0.034)], at + [r * 0.45, r * 0.5, -0.082], (0.3, 0.3, -1), PLASTIC, DARK, 12)
    if vacuum is not None:
        p = at + [r * 0.45, r * 0.5, -0.082] + unit(vec(0.3, 0.3, -1)) * 0.03
        k.sweep([p, p + [0.03, 0.022, -0.02], (p + vacuum) / 2 + [0, 0.03, 0.0], vacuum], 0.0075, RUBBER, DARK, 10, 7, ends=((0, 0, 0), (0, 1, 0), (0, 0, 0.15)))
    m = at + [0, 0, -0.104]
    long = 0.145
    k.prism([(-0.040, -0.03), (0.040, -0.03), (0.040, 0.03), (-0.040, 0.03)], -0.012, 0.0, IRON, (0.25, 0.2, 0.16), 0.012, 0.002, at=m)
    for s in (-1, 1):
        k.bolt(m + [s * 0.030, 0, -0.012], (0, 0, -1), 0.008)
    metal = (ALLOY, CAST) if b.late else (IRON, (0.25, 0.2, 0.16))
    k.lathe([(0.026, 0.0), (0.024, 0.02), (0.024, long - 0.01), (0.018, long), (0.0, long)], m, (0, 0, -1), *metal, 20)
    if b.late:
        k.prism([(-0.036, 0.0), (0.036, 0.0), (0.038, 0.045), (-0.038, 0.045)], -long + 0.012, -0.018, CLEAR, (0.62, 0.58, 0.42), 0.010, 0.006, at=m + [0, 0.024, 0], curve=2)
        k.lathe([(0.026, 0.0), (0.026, 0.016), (0.0, 0.018)], m + [0, 0.068, -0.06], (0, 1, 0), PLASTIC, DARK, 18)
    else:
        k.box((0.062, 0.042, long - 0.03), m + [0, 0.028, -long * 0.5], *metal, bevel=0.005)
        k.box((0.070, 0.010, long - 0.022), m + [0, 0.053, -long * 0.5], STEEL, GOLD, bevel=0.003)
        k.sweep([m + [-0.040, 0.02, -long * 0.5], m + [-0.040, 0.058, -long * 0.5], m + [-0.02, 0.064, -long * 0.5], m + [0.02, 0.064, -long * 0.5], m + [0.040, 0.058, -long * 0.5], m + [0.040, 0.02, -long * 0.5]], 0.0025, STEEL, (0.6, 0.58, 0.5), 6, 2)
    valve = vec(-0.36, b.hub + 0.16, b.face - 0.07)
    k.box((0.03, 0.055, 0.028), valve, PLATED, (0.55, 0.42, 0.2))
    for i, d in enumerate((-0.045, -0.105)):
        p = m + [0.024, -0.004, d]
        k.lathe([(0.008, 0.0), (0.008, 0.012)], p, (1, 0, 0), PLATED, GOLD, 6, 0.0005)
        k.sweep([p, p + [0.025, 0.0, 0.0], p + [0.035, -0.035, 0.01 * i], valve + [0.01 + 0.01 * i, 0.07, 0], valve + [0.0, 0.03 - 0.015 * i, 0]], 0.0032, STEEL, (0.52, 0.50, 0.45), 8, 6)
    for x in (-0.335, 0.34):
        k.sweep([valve - [0, 0.02, 0], valve + [0.03 if x > 0 else -0.01, -0.07, -0.01], (x, b.hub + 0.05, b.face - 0.12), (x, b.hub + 0.045, b.axle + 0.12)], 0.0032, STEEL, (0.45, 0.42, 0.37), 6, 5)
    return at


def heater(k, b, ports, M):
    """Fan housing and hoses on the other side, and the wiper's motor."""
    x = 0.36 if b.lid > 0.68 else 0.34
    top = b.high - 0.028
    hw, hh = 0.155 if b.lid > 0.68 else 0.13, 0.20
    k.prism([(-hw, -hh / 2), (hw, -hh / 2), (hw, hh / 2), (-hw, hh / 2)], -0.085, 0.0, PLASTIC, DARK, 0.03, 0.010, 2, (x, top - hh / 2, b.face), curve=3)
    c = vec(x + 0.04, top - hh / 2 - 0.005, b.face - 0.085)
    k.lathe([(0.075, 0.0), (0.072, 0.010), (0.050, 0.014), (0.050, 0.022), (0.042, 0.050), (0.0, 0.053)], c, (0, 0, -1), BLACK, DARK, 28, 0.003)
    for i in range(5):
        a = i * math.tau / 5
        k.bolt(c + [math.cos(a) * 0.063, math.sin(a) * 0.063, -0.012], (0, 0, -1), 0.005)
    k.wire([c + [0.0, 0.03, -0.045], c + [-0.05, 0.07, -0.03], (x - hw + 0.01, top + 0.01, b.face - 0.03)], 0.004)
    for i, port in enumerate(ports):
        p = vec(x - hw + 0.022 + i * 0.045, top - hh + 0.045 - 0.02 * i, b.face - 0.085)
        k.lathe([(0.0085, 0.0), (0.0085, 0.02)], p, (0, 0, -1), STEEL, (0.5, 0.42, 0.25), 12)
        k.hose([p - [0, 0, 0.006], p + [0, 0.006, -0.05], (p * 0.55 + port * 0.45) + [0.0, 0.03, 0], port + [0, 0.02, 0.03], port], 0.0115, ((0, 0, 0), (0, 1, 0), (0, 0, 0.12)), sides=10)
    w = vec(-0.16, top - 0.045, b.face)
    k.box((0.085, 0.07, 0.035), w - [0, 0, 0.018], ALLOY, CAST, bevel=0.008)
    k.lathe([(0.0, 0.0), (0.030, 0.0), (0.031, 0.006), (0.031, 0.075), (0.024, 0.084), (0.0, 0.085)], w + [0.035, 0.0, -0.045], (1, -0.1, 0), BLACK if b.late else PAINTED, DARK if b.late else (0.35, 0.36, 0.36), 20)
    k.wire([w + [-0.02, 0.02, -0.03], w + [-0.05, 0.045, -0.02], (-0.24, top + 0.01, b.face - 0.02)], 0.005)
    if b.late or b.style in ("fleet", "coupe"):
        # The air conditioning's can, long empty.
        q = vec(x + hw + 0.005 if b.lid > 0.68 else x - hw - 0.03, top - 0.20, b.face - 0.055)
        q[0] = min(q[0], WALL - 0.05)
        q[2] = b.face - 0.15
        k.lathe([(0.0, 0.0), (0.036, 0.0), (0.040, 0.005), (0.040, 0.13), (0.036, 0.142), (0.012, 0.150), (0.0, 0.150)], q, (0, 1, 0), ALLOY, (0.60, 0.59, 0.57), 22)
        k.sweep([q + [0, 0.15, 0], q + [0, 0.172, 0], q + [-0.03, 0.178, 0.02], (q[0] - 0.05, top - 0.05, b.face - 0.05)], 0.008, ALLOY, (0.60, 0.59, 0.57), 10, 5)


def wiring(k, b, res, spots, support):
    """The loom along the firewall with its branches, and small electrics."""
    y = b.high - 0.018
    z = b.face - 0.016
    k.loom([(-WALL + 0.03, y - 0.10, z), (-0.46, y, z), (-0.2, y + 0.006, z), (0.05, y - 0.004, z), (0.28, y + 0.004, z), (WALL - 0.04, y - 0.05, z)], 0.0115)
    for x in (-0.3, -0.06, 0.18):
        k.box((0.012, 0.03, 0.006), (x, y, z + 0.006), STEEL, (0.5, 0.48, 0.44), bevel=0.001)
    for p in spots:  # to the engine
        start = vec(np.clip(p[0] * 0.5, -0.2, 0.22), y - 0.003, z - 0.004)
        d = np.linalg.norm(p - start)
        k.sweep([start, start + [0, 0.006, -0.03], (start * 0.45 + p * 0.55) + [0, min(0.04, d * 0.1), 0], p + [0, 0.03, 0.015], p], 0.0062, RIBBED, (0.045, 0.045, 0.048), 8, 7, ends=((0, 0, 0), (0, 1, 0), (0, 0, 0.2)))
    shelf = b.shelf
    for side in (-1, 1):  # along the inner wings to the lamps
        x = side * (WALL + 0.030)
        line = [(side * (WALL - 0.03), y - 0.08, z), (x, shelf + 0.016, b.face - 0.10), (x, shelf + 0.016, b.axle), (x, shelf + 0.014, (b.axle + support) / 2), (side * (WALL - 0.02), shelf - 0.01, support + 0.05), (side * (WALL - 0.03), shelf - 0.05, support - 0.03)]
        k.sweep(line, 0.008, RIBBED, (0.045, 0.045, 0.048), 8, 6, follow=b.rides)
    # Ground strap, bare and braided.
    k.sweep([(0.10, y - 0.06, b.face), (0.09, y - 0.05, b.face - 0.05), vec(0.06, res["water_out"][1] - 0.05, res["back"] + 0.02)], 0.005, STEEL, (0.42, 0.33, 0.22), 6, 6, squash=0.35, ends=((0, 0, 0), (0, 1, 0), (0, 0, 0.1)))
    zc = min(b.axle + 0.16, b.face - 0.16)
    f = b.sits(zc)
    edge = b.top(-(b.lid - 0.06), zc)
    if b.late:
        # Fuses and relays under a lid.
        k.box((0.10, 0.06, 0.17), (-(WALL + 0.055), min(shelf + 0.042, edge - 0.034), zc - 0.04), PLASTIC, DARK, bevel=0.006, follow=f)
        k.box((0.108, 0.014, 0.178), (-(WALL + 0.055), min(shelf + 0.074, edge - 0.006), zc - 0.04), PLASTIC, DARK, bevel=0.005, follow=f)
    else:
        # Voltage regulator and the starter's relay.
        k.box((0.075, 0.030, 0.095), (-(WALL + 0.055), shelf + 0.024, zc), ALLOY, (0.5, 0.49, 0.47), bevel=0.003, follow=f)
        for i in range(6 if k.near else 0):
            k.box((0.072, 0.010, 0.004), (-(WALL + 0.055), shelf + 0.043, zc - 0.035 + i * 0.014), ALLOY, (0.5, 0.49, 0.47), bevel=0.001, follow=f)
        r = vec(WALL + 0.055, shelf + 0.014, zc - 0.05)
        k.lathe([(0.0, 0.0), (0.026, 0.0), (0.026, 0.032), (0.022, 0.036), (0.0, 0.036)], r, (0, 1, 0), PLATED, (0.5, 0.46, 0.36), 18, follow=f)
        for s in (-1, 1):
            k.bolt(r + [0, 0.036, s * 0.012], (0, 1, 0), 0.005, PLATED, COPPER, follow=f)
        k.wire([r + [0, 0.045, 0.012], r + [0, 0.055, 0.05], (WALL + 0.03, shelf + 0.02, zc + 0.08)], 0.0045, RED, follow=f)


def intake(k, b, res, late_side):
    """Ribbed duct and filter box of an injected engine."""
    start, way, r = res["throttle"]
    cross = abs(way[0]) > 0.5
    if cross:
        zc = start[2]
        x = -(WALL - 0.105)
        # Between the battery and the brakes.
        first, last = res["battery_z"] + 0.132, b.face - 0.262
        box = (0.17, 0.15, min(0.20, last - first))
        zc = min(max(zc, first + box[2] / 2), last - box[2] / 2)
        top = min(b.top(x, zc), b.top(x - 0.05, zc - 0.08), b.top(x - 0.07, zc + 0.08)) - 0.012
        mouth = vec(x + box[0] / 2, top - 0.045, zc)
        pts = [start, start + way * 0.035, (start + way * 0.05 + mouth + [0.05, 0, 0]) / 2, mouth + [0.02, 0, 0], mouth]
    else:
        x = late_side * (WALL - 0.115)
        zc = res["airbox_z"]
        box = (0.19, 0.16, 0.22)
        top = min(b.top(x, zc - 0.1), b.top(x + late_side * 0.09, zc), b.top(x + late_side * 0.08, zc - 0.1)) - 0.012
        mouth = vec(x - late_side * box[0] / 2, top - 0.05, zc + 0.04)
        pts = [start, start + way * 0.05, start + way * 0.10 + [late_side * 0.05, -0.005, 0], mouth - [late_side * 0.06, 0, -0.005], mouth]
    f = b.sits(zc)
    low, high = top - box[1], top
    k.prism([(-box[0] / 2, -box[2] / 2), (box[0] / 2, -box[2] / 2), (box[0] / 2, box[2] / 2), (-box[0] / 2, box[2] / 2)], low, high - 0.055, PLASTIC, DARK, 0.016, 0.006, 2, (x, 0, zc), np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]]).T, 2, follow=f)
    k.prism([(-box[0] / 2 - 0.004, -box[2] / 2 - 0.004), (box[0] / 2 + 0.004, -box[2] / 2 - 0.004), (box[0] / 2 + 0.004, box[2] / 2 + 0.004), (-box[0] / 2 - 0.004, box[2] / 2 + 0.004)], high - 0.056, high, PLASTIC, DARK, 0.018, 0.012, 2, (x, 0, zc), np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]]).T, 2, follow=f)
    for i in range(5 if k.near else 0):
        k.box((box[0] * 0.8, 0.004, 0.006), (x, high + 0.001, zc + (i - 2) * 0.035), PLASTIC, DARK, bevel=0.0015, follow=f)
    for s in (-1, 1):
        for t in (-0.05, 0.05):
            k.box((0.004, 0.030, 0.014), (x + s * (box[0] / 2 + 0.007), high - 0.056, zc + t), STEEL, (0.6, 0.58, 0.53), bevel=0.001, follow=f)
    # The duct: its folds are modelled, they're big enough to see.
    from engine_kit import smooth_path
    path = smooth_path(pts, 14 if k.near else 3)
    wave = np.where(np.arange(len(path)) % 2 == 0, 1.10, 0.97) if k.near else np.full(len(path), 1.03)
    n = len(path)
    wave[:max(2, n // 7)] = 1.06
    wave[-max(2, n // 7):] = 1.06
    k.sweep(path, r * wave, PLASTIC if b.late else RUBBER, DARK, 20, 1, ends=((0, 1, 0), f, (0, 0, 0.2)))
    k.clamp(path[1], path[2] - path[0], r * 1.06, (0, 1, 0))
    k.clamp(path[-2], path[-1] - path[-3], r * 1.06, f)


def canister(k, b, res, first, last):
    """A diesel's air cleaner: a steel drum strapped to the inner wing, with room
    for it between `first` and `last`, and a short hose to the intake."""
    start, way, r = res["breath"]
    side = math.copysign(1, way[0])
    x, big = side * (WALL - 0.118), 0.088
    long = min(0.32, last - first)
    zc = min(max(start[2] - 0.03, first + long / 2), last - long / 2)
    f = b.sits(zc)
    y = min(b.top(x + side * dx, zc + dz * long / 2) - math.sqrt(big ** 2 - dx ** 2) for dx in (-0.06, 0.0, 0.06) for dz in (-1, 0, 1)) - 0.008
    y = min(y, start[1] + 0.02)
    at = vec(x, y, zc - long / 2)
    k.lathe([(0.0, 0.0), (big - 0.012, 0.0), (big, 0.008), (big, 0.030), (big + 0.003, 0.033), (big + 0.003, 0.039), (big, 0.042), (big, long - 0.046), (big + 0.004, long - 0.043), (big + 0.004, long - 0.034), (big, long - 0.030), (big - 0.004, long - 0.008), (big - 0.018, long), (0.0, long)], at, (0, 0, 1), BLACK, DARK, 40, 0.002, f)
    k.lathe([(0.008, 0.0), (0.008, 0.008), (0.0, 0.009)], at + [0, 0, long], (0, 0, 1), PLATED, GOLD, 10, follow=f)
    k.box((0.040, 0.010, 0.006), at + [0, 0, long + 0.007], PLATED, GOLD, bevel=0.002, follow=f)
    for z in (long * 0.28, long * 0.70):  # straps, and the legs they're bolted to
        k.lathe([(big + 0.0005, -0.011), (big + 0.0025, -0.010), (big + 0.0025, 0.010), (big + 0.0005, 0.011)], at + [0, 0, z], (0, 0, 1), STEEL, (0.45, 0.43, 0.38), 40, follow=f)
        k.box((WALL - abs(x) + 0.004, 0.030, 0.005), (side * (WALL + abs(x)) / 2, y - big * 0.72, at[2] + z), BLACK, DARK, follow=f)
        k.bolt((x - side * 0.02, y + big + 0.003, at[2] + z), (0, 1, 0), 0.006, follow=f)
    # Breathes from the wing, through a pipe at the front.
    k.sweep([at + [0, 0, 0.004], at + [0, 0, -0.03], at + [side * 0.035, -0.01, -0.06], (side * (WALL + 0.01), y - 0.02, at[2] - 0.075)], 0.030, RUBBER, DARK, 18, 6, follow=f)
    mouth = vec(x - side * (big + 0.020), y, min(max(start[2], at[2] + 0.06), at[2] + long - 0.08))
    k.lathe([(0.031, -0.03), (0.031, 0.02)], mouth, (-side, 0, 0), BLACK, DARK, 20, follow=f)
    k.sweep([start - way * 0.016, start + way * 0.010, mouth + [-side * 0.008, 0, 0], mouth + [side * 0.014, 0, 0]], r + 0.004, RUBBER, DARK, 20, 6, ends=((0, 1, 0), f, (0, 0, 0.1)))
    k.clamp(start - way * 0.006, way, r + 0.004, (0, 1, 0))
    k.clamp(mouth + [side * 0.006, 0, 0], vec(side, 0, 0), r + 0.004, f)


def exhausts(k, b, res, cross):
    for i, (p, side) in enumerate(res["exhaust"]):
        if cross:
            over = res["rear_exhaust"]
            pts = [p, p + [0, -0.06, 0], [p[0] * 0.5, -0.475, p[2] + (0.06 if not over else 0.02)], [0.05, -0.49, (p[2] + b.face) / 2], [0.05, -0.485, b.face + 0.10]]
        else:
            x = math.copysign(0.235, p[0])
            pts = [p, p + [0, -0.03 if res.get("headers") else -0.06, 0.05 if res.get("headers") else 0.01], [x, max(-0.46, b.low - 0.02), max(p[2] + 0.16, b.face - 0.22)], [x, -0.475, b.face + 0.12]]
        k.follow = (0.0, 0.6, 0.0)
        engines.downpipe(k, pts, 0.026)
    k.follow = (0, 0, 0)


def shafts(k, b, diff):
    """Driveshafts from the final drive out to the front wheels."""
    for side in (-1, 1):
        a = diff + [side * 0.10, 0, 0]
        c = vec(side * (DRUM - 0.056), b.hub, b.axle)  # at the wheel housing
        w0, w1 = (0, 1, 0), (0, 0, 0)
        k.sweep([a, c], 0.0125, STEEL, (0.33, 0.25, 0.19), 12, 1, ends=(w0, w1))
        for at, way, w in ((a, c - a, w0), (c, a - c, w1)):
            k.lathe([(0.0, -0.03), (0.042, -0.03), (0.044, 0.0), (0.042, 0.02)], at, way, STEEL, (0.32, 0.27, 0.22), 20, follow=w)
            prof = [(0.043, 0.014)]
            for i in range(5):
                f = i / 4
                prof += [(0.043 - 0.022 * f, 0.022 + i * 0.016), (0.034 - 0.018 * f, 0.030 + i * 0.016)]
            k.lathe(prof, at, way, RUBBER, DARK, 20, 0.001, w)


# --- All of it ------------------------------------------------------------------------------

def clip(k, limit):
    """Drops what would be behind the firewall, in the cab."""
    for i in range(len(k.p)):
        p = k.p[i]
        first = sum(len(q) for q in k.p[:i])
        t = k.t[i]
        keep = (p[t - first][:, :, 2] < limit).any(1)
        k.t[i] = t[keep]
        k.p[i] = np.column_stack([p[:, :2], np.minimum(p[:, 2], limit)])
    total = sum(len(t) for t in k.t)
    return total


def fill(b, name, near, seat=None):
    """Everything under one hood. `seat`: the engine's height, if known."""
    make = engines.ENGINES[name]
    cross = "cross" in name or "twin" in name
    trial = Kit(near)
    res = make(trial)
    length = res["length"]
    diff = engines.transaxle(trial, length, 1) if cross else None
    pts = np.concatenate(trial.p)
    flip = "twin" in name  # its exhaust faces the radiator
    size = 1.0
    deep = b.face - b.nose
    if cross:
        turn = turned(0, -90, 0)
        tilt = turned(-8 if not flip else 6, 0, 0)
        turn = tilt @ turn
        q = pts @ turn.T
        support = b.nose + 0.045
        back = support + 0.075 + 0.076
        room = b.face - 0.055 - back
        wide = np.ptp(q[:, 2])
        # Above the shafts only the top is as deep as that.
        size = min(1.0, room / wide, 1.0 / np.ptp(q[:, 0]))
        q = q * size
        x = -(q[:, 0].max() + q[:, 0].min()) / 2
        z = back + 0.5 * (room - wide * size) - q[:, 2].min()
    else:
        turn = np.eye(3)
        front = pts[:, 2].min()
        # Long noses: the radiator moves back a bit, and so does the engine.
        need = -front + length + 0.10
        spare = max(0.0, deep - need - 0.14)
        if b.style == "van":
            spare = 0.0
        support = b.nose + 0.035 + min(0.22 * spare, 0.14)
        gap = 0.030 + min(0.40 * spare, 0.20)
        z = support + 0.085 + gap - front
        x = 0.0
        q = pts
    at = q + [x, 0, z]
    if seat is None:
        inside = at[:, 2] < b.face
        room = b.under(at[inside, 0], at[inside, 2]) - CLEARANCE - 0.012
        seat = min((room - at[inside, 1]).min(), b.hub + 0.235)
    M = place((x, seat, z), turn, size)

    k = Kit(near)
    k.at = M
    res = make(k)
    if cross:
        diff = engines.transaxle(k, length, 1)
    clip_at = b.wall + (0.0 if b.style == "van" else 0.10)
    k.at = np.eye(4)

    def moved(p):
        return M[:3, :3] @ np.asarray(p, float) + M[:3, 3]

    def aimed(d):
        return unit(M[:3, :3] @ np.asarray(d, float))
    for key in ("water_out", "water_in", "alternator", "starter", "coil", "fuel", "cable", "vacuum"):
        if res.get(key) is not None:
            res[key] = moved(res[key])
    res["out_way"], res["in_way"] = aimed(res["out_way"]), aimed(res["in_way"])
    res["heater"] = [moved(p) for p in res["heater"]]
    res["exhaust"] = [(moved(p), s) for p, s in res["exhaust"]]
    hub = moved(res["hub"]) if res["hub"] is not None else None
    res["headers"] = name == "big_block"
    res["back"] = float(moved((0, 0, length))[2]) if not cross else float((q[:, 2] + z).max())
    for key in ("throttle", "breath"):
        if key in res:
            p, d, r = res[key]
            res[key] = (moved(p), aimed(d), r * size)
    k.follow = (0.0, 0.0, 0.0)

    shell(k, b, support)
    upper = math.copysign(1, res["water_out"][0]) if abs(res["water_out"][0]) > 0.03 else 1.0
    fan_r = {"inline_four": 0.165, "inline_six": 0.20, "big_block": 0.22, "big_wagon": 0.22, "late_v8": 0.20, "port_v8": 0.20, "v6": 0.19, "diesel_five": 0.19, "diesel_six": 0.20}.get(name, 0.21)
    pipes, spigot, rear, rad_top = radiator(k, b, support, upper, -1.0 if not cross else -upper, hub, "electric" if cross else fan_r)
    nose = b.sits(support)
    for (p, way), end, d in ((pipes[0], res["water_out"], res["out_way"]), (pipes[1], res["water_in"], res["in_way"])):
        top_hose = end is res["water_out"]
        start = p + way * 0.040
        gap = np.linalg.norm(end - start)
        bend = min(0.11, gap * 0.35)
        ways = [start, p + way * (0.055 + bend * 0.6), (start + end) / 2 + d * 0.02, end + d * bend * 0.8, end]
        if top_hose:
            limit = [b.top(w[0], w[2]) - 0.030 for w in ways]
            ways = [vec(w[0], min(w[1], lim), w[2]) for w, lim in zip(ways, limit)]
        else:
            ways[2][1] -= 0.03
        k.hose(ways, 0.0235 if size > 0.9 else 0.021, ((nose[0], 0, 0.55 if top_hose else 0.0), (0, 1, 0), (0, 0, 0.1)))
    # Battery, bottles and the filter box share the corners.
    if cross:
        bx, bz = -(WALL - 0.095), support + 0.05 + 0.155
        res["battery_z"] = bz
        side = -1
    else:
        bx, bz = WALL - 0.100, min(support + 0.20, b.face - 0.16)
        side = 1
    top = min(b.top(bx, bz - 0.11), b.top(bx + side * 0.08, bz), b.top(bx + side * 0.08, bz - 0.11)) - 0.006
    shelf = b.shelf
    low_block = vec(0.12 if not cross else x - 0.1, seat + 0.02, res["back"] - 0.2 if not cross else z)
    if b.style != "van":
        battery(k, b, bx, bz, top, side, res["starter"], low_block)
    else:
        bz = b.nose + 0.20
        battery(k, b, bx, bz, min(top, b.top(bx + 0.08, bz - 0.11)), side, None, None)
    wx = -side * (WALL - 0.065)
    wz = bz if "throttle" not in res or cross else min(b.axle + 0.05, b.face - 0.30)
    if "throttle" in res and not cross:
        res["airbox_z"] = support + 0.21
    wtop = min(b.top(wx, wz), b.top(wx - side * 0.05, wz - 0.06)) - 0.006
    spout = bottle(k, b, wx, wz, wtop)
    k.wire([spout, spout + [side * 0.01, 0.06, 0.03], (wx, shelf + 0.0, min(wz + 0.2, b.face - 0.05)), (-side * 0.45, b.high - 0.01, b.face - 0.02)], 0.003, (0.03, 0.03, 0.03), follow=b.rides)
    if cross:  # the overflow fits beside the fan, lower down
        ox, oz = WALL - 0.055, min(wz + 0.17, b.axle - 0.02)
    else:
        ox, oz = bx + 0.045, bz + 0.19
    if oz < b.face - 0.12:
        otop = min(b.top(ox, oz), b.top(ox + 0.04, oz)) - 0.006
        o = bottle(k, b, ox, oz, otop, 0.14, 0.10, 0.075, (0.60, 0.62, 0.55), (0.03, 0.03, 0.03), False)
        k.wire([spigot + [0, 0, 0.008], spigot + [0.03, 0.006, 0.02], spigot + [0.10, 0.006, 0.045], ((spigot[0] + ox) / 2 + 0.04, max(otop, rad_top - 0.03) + 0.0, (spigot[2] + oz) / 2), (ox - 0.02, otop + 0.0, oz - 0.02)], 0.0045, (0.03, 0.03, 0.03), follow=b.rides)
    if "throttle" in res:
        intake(k, b, res, -1)
    if "breath" in res:
        canister(k, b, res, wz + 0.075, b.face - 0.265)
    vac = vec(0.0, res["water_out"][1] - 0.01, res["back"] - 0.16) if not cross else res["throttle"][0] + [0.10, 0.0, 0.02]
    if "vacuum" in res:
        vac = res["vacuum"]
    if b.style != "van":
        brakes(k, b, vac)
        heater(k, b, res["heater"], M)
    else:
        # The engine reaches under the floor: a frame round the hole it goes through.
        w, h0, h1 = 0.37, b.hub - 0.03, b.high - 0.03
        for p, s in (((0, h1, b.face - 0.008), (w * 2 + 0.05, 0.05, 0.016)), ((-w, (h0 + h1) / 2, b.face - 0.008), (0.05, h1 - h0, 0.016)), ((w, (h0 + h1) / 2, b.face - 0.008), (0.05, h1 - h0, 0.016))):
            k.box(s, p, BODY, WHITE)
        for y in np.linspace(h0 + 0.05, h1 - 0.03, 5):
            for s in (-1, 1):
                k.bolt((s * w, y, b.face - 0.016), (0, 0, -1), 0.007)
    spots = [res["alternator"], res["coil"]] + ([res["throttle"][0] + [0.05, -0.02, 0.0]] if "throttle" in res else [res["water_out"] + [0.02, 0.0, 0.03]])
    if b.style != "van":
        wiring(k, b, res, spots, support)
        if res.get("cable") is not None:
            c = res["cable"]
            s = vec(-0.25, b.high - 0.10, b.face)
            k.wire([s, s + [0, 0.02, -0.05], (s + c) / 2 + [0, 0.05, 0], c + [0, 0.01, 0.03], c], 0.0035, (0.04, 0.04, 0.04), ends=((0, 0, 0), (0, 1, 0), (0, 0, 0.15)))
    res["rear_exhaust"] = cross and res["exhaust"][0][0][2] > z
    exhausts(k, b, res, cross)
    if cross:
        shafts(k, b, moved(diff))
    clip(k, clip_at)
    front = float((hub[2] if hub is not None else (q[:, 2] + z).min()))
    return k, seat, {"hub": [round(float(v), 4) for v in hub] if hub is not None else [], "gap": round(float(max(front - support - 0.085, 0.01)), 3), "room": round(float(max(b.face - res["back"] + 0.02, 0.03)), 3)}, M


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    folder = pathlib.Path(args[0])
    out = folder / "engines"
    out.mkdir(exist_ok=True)
    bake = "--flat" not in args
    chosen = [a for a in args[1:] if not a.startswith("--")] or list(CARS)
    # For EngineBay: where the fan turns (nothing if it's electric), how far the
    # radiator is from the engine and the engine from the firewall.
    places_at = out / "bays.json"
    places = json.loads(places_at.read_text()) if places_at.exists() else {}
    for style in chosen:
        b = Bay(folder, style)
        for name in FITTED[style]:
            near, seat, place_, _ = fill(b, name, True)
            far, *_ = fill(b, name, False, seat)
            for k in (near, far):
                if bake:
                    k.bake(48 if k is near else 32)
                else:
                    k.light = np.ones(sum(len(p) for p in k.p))
            write_glb(out / f"{style}_{name}.glb", {"Near": near.part(), "Far": far.part()}, "Demolition Hill build-engines.py")
            key = f"{style}_{name}"
            places[key] = place_
            print("BAY", key, "engine at", round(seat, 3), "deep", round(b.face - b.nose, 2), near.triangles(), far.triangles(), flush=True)
    places_at.write_text(json.dumps(places, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
