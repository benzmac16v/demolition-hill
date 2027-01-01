# SPDX-License-Identifier: GPL-3.0-or-later
"""Models of the trackside for the photoreal trial.

Usage: blender -b -P build-fair-models.py -- <game/assets/photoreal/fair/models> [names...]
"""
import math
import pathlib
import random
import sys

import bmesh
from mathutils import Vector

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from fairkit import *  # noqa: E402,F403
import parked_cars  # noqa: E402


# --- The trailer (the same measures as scripts/vehicle/trailer.gd) -----------

def trailer():
    top, half, end = 0.125, 1.5, 6.0
    low = lambda p: 0.25 + 0.75 * max(0.0, min(1.0, (0.05 - p.y) / 0.35))
    # Tread plate in sheets, welded down with a finger's gap.
    sheets = 5
    for i in range(sheets):
        z = -end + (i + 0.5) * 2 * end / sheets
        box((2 * half - 0.2, 0.008, 2 * end / sheets - 0.006), (0, top - 0.004, z), "plate", bevel=0.002, cut=0.6, dirt=0.4)
        for side in (-1, 1):
            for k in range(8):
                bz = z + (k - 3.5) * 0.28
                bead((side * (half - 0.103), top, bz - 0.04), (side * (half - 0.103), top, bz + 0.04))
    # Side rails: channel, painted yellow along the top.
    for side in (-1, 1):
        x = side * half
        c = [(0, -0.125), (0, 0.125), (-0.1, 0.125), (-0.1, 0.113), (-0.012, 0.113), (-0.012, -0.113), (-0.1, -0.113), (-0.1, -0.125)]
        extrude([(p[0] if side > 0 else -p[0], p[1]) for p in (c if side > 0 else c[::-1])], (x, 0, -end), (x, 0, end), "steel", steps=24, dirt=low)
        box((0.098, 0.003, 2 * end), (x - side * 0.05, top + 0.001, 0), "yellow", bevel=0.0, cut=0.5, dirt=0.3)
        # Rub rail on spacers.
        box((0.01, 0.06, 2 * end - 0.1), (x + side * 0.022, 0.02, 0), "steel", bevel=0.003, cut=0.7, dirt=low)
        for k in range(13):
            z = -end + 0.35 + k * (2 * end - 0.7) / 12
            box((0.022, 0.16, 0.08), (x + side * 0.011, 0.02, z), "steel", bevel=0.003, dirt=low)
        # Tie-down rings laid flat in the deck's edge.
        for k in range(5):
            z = -end + 1.2 + k * 2.4
            box((0.07, 0.006, 0.12), (x - side * 0.15, top + 0.002, z), "galv", bevel=0.002, dirt=0.5)
            ring((x - side * 0.15, top + 0.006, z + 0.03), 0.032, 0.006, "galv", axis="Y", around=14, sides=6, dirt=0.4)
        for z in (-end + 0.3, 0.0, end - 0.3):
            box((0.012, 0.035, 0.1), (x + side * 0.03, 0.075, z), "amber" if z < end - 1 else "red_lens", bevel=0.004)
        # Reflecting tape.
        for k in range(6):
            box((0.001, 0.05, 0.3), (x + side * 0.0275, 0.02, -end + 1.0 + k * 2.0), "tape", bevel=0.0, dirt=low)
    # Ends.
    for z in (-end, end):
        box((2 * half - 0.02, 0.24, 0.012), (0, -0.001, z - math.copysign(0.006, z)), "steel", cut=0.6, dirt=low)
    for x in (-1.2, 1.2):
        box((0.26, 0.09, 0.02), (x, -0.01, end + 0.008), "red_lens", bevel=0.006)
        box((0.3, 0.12, 0.014), (x, -0.01, end + 0.002), "steel", dirt=0.8)
    # Cross members and the two beams they sit on.
    for k in range(25):
        z = -end + 0.3 + k * (2 * end - 0.6) / 24
        i_beam((-half + 0.02, 0.055, z), (half - 0.02, 0.055, z), 0.055, 0.1, 0.008, "steel", steps=4, dirt=0.75)
    for x in (-0.55, 0.55):
        i_beam((x, -0.085, -end), (x, -0.085, end), 0.12, 0.18, 0.012, "steel", steps=24, dirt=0.85)
    # Springs and their hangers over the two axles.
    for x in (-0.62, 0.62):
        for axle in (0.8, 2.0):
            for z, drop in ((axle - 0.42, 0.13), (axle + 0.42, 0.13)):
                box((0.07, drop, 0.05), (x, -0.175 - drop / 2, z), "steel", dirt=0.9)
            for leaf in range(4):
                reach = 0.42 - leaf * 0.09
                points = [(-reach, 0.0), (-reach / 2, -0.028), (0.0, -0.038), (reach / 2, -0.028), (reach, 0.0)]
                for p, q in zip(points, points[1:]):
                    bar((x, -0.29 - leaf * 0.011 + p[1], axle + p[0]), (x, -0.29 - leaf * 0.011 + q[1], axle + q[0]), 0.055, 0.009, "rust", bevel=0.0, dirt=0.9)
    # Mud flaps, and wiring along a beam.
    for x in (-1.0, 1.0):
        box((0.3, 0.32, 0.008), (x, -0.29, 2.62), "rubber", turn=(6, 0, 0), dirt=1.0, cut=0.2)
    tube((0.49, -0.02, -end), (0.49, -0.02, end), 0.011, "rubber", sides=6, dirt=0.6)
    finish(OUT / "trailer.glb", ao=0.7)


def ramp():
    top, half, z0, run, drop = 0.125, 1.4, 6.0, 3.4, 0.75
    slope = math.atan2(drop, run)
    length = math.hypot(drop, run)
    down = (0, -math.sin(slope), math.cos(slope))
    out = (0, math.cos(slope), math.sin(slope))
    at = lambda s, h, x=0.0: (x, top + down[1] * s + out[1] * h, z0 + down[2] * s + out[2] * h)
    deg = math.degrees(slope)
    rng = random.Random(4)
    boards = 17
    pitch = (length - 0.1) / boards
    for i in range(boards):
        s = 0.05 + (i + 0.5) * pitch
        thick = 0.034 if i < boards - 2 else 0.02
        lift = rng.uniform(-0.003, 0.0)
        thing = box((2 * half - 0.06 - rng.uniform(0, 0.015), thick, pitch - rng.uniform(0.006, 0.014)), at(s, -thick / 2 + lift, rng.uniform(-0.006, 0.006)), "planks",
                    turn=(deg, rng.uniform(-0.15, 0.15), 0), bevel=0.005, cut=0.5, dirt=lambda p: 0.55)
        # Every board from another part of the tree.
        for loop in thing.data.uv_layers[0].data:
            loop.uv = (loop.uv[1] * 1.0 + i * 0.37, loop.uv[0] + i * 0.71)
        for x in (-1.2, -0.45, 0.45, 1.2):
            bolts([(at(s, lift, x + rng.uniform(-0.01, 0.01)), out)], "rust", 0.008)
    # Steel under the boards, tapering toward the toe.
    for x in (-half + 0.015, -0.45, 0.45, half - 0.015):
        for s0, s1, deep in ((0.0, 1.2, 0.13), (1.2, 2.3, 0.09), (2.3, length - 0.05, 0.045)):
            bar(at(s0, -0.034 - deep / 2 + (0.034 if abs(x) > 1 else 0), x), at(s1, -0.034 - deep / 2 + (0.034 if abs(x) > 1 else 0), x), 0.03, deep, "steel", dirt=0.8)
    bar(at(length - 0.06, -0.012, -half), at(length - 0.06, -0.012, half), 0.02, 0.1, "steel", dirt=0.9, cut=0.4)
    tube((-half, top - 0.03, z0 + 0.03), (half, top - 0.03, z0 + 0.03), 0.026, "steel", rings=6, dirt=0.4)
    for k in range(7):
        x = -half + 0.2 + k * (2 * half - 0.4) / 6
        tube((x - 0.07, top - 0.03, z0 + 0.03), (x + 0.07, top - 0.03, z0 + 0.03), 0.034, "rust", dirt=0.3)
    # Strips of angle iron the tyres can bite on.
    for side in (-1, 1):
        for i in range(boards):
            s = 0.05 + (i + 0.5) * pitch
            if i % 2:
                bar(at(s, 0.002, side * 0.78 - 0.3), at(s, 0.002, side * 0.78 + 0.3), 0.03, 0.005, "steel", dirt=0.5)
    finish(OUT / "ramp.glb", ao=0.5)


def tongue():
    hitch = (0, -0.25, -8.0)
    for side in (-1, 1):
        bar((side * 0.95, -0.09, -5.95), (side * 0.06, -0.22, -7.62), 0.075, 0.13, "steel", cut=0.4, dirt=0.6)
        bead((side * 0.95 - side * 0.04, -0.02, -6.0), (side * 0.95 + side * 0.04, -0.02, -6.0))
    bar((0, -0.09, -5.95), (0, -0.23, -7.8), 0.1, 0.12, "steel", cut=0.4, dirt=0.6)
    # Tread plate step and a tool box on the frame.
    box((0.9, 0.006, 0.4), (0, -0.045, -6.25), "plate", turn=(4.5, 0, 0), bevel=0.001, dirt=0.5)
    box((0.62, 0.26, 0.3), (0, 0.09, -6.24), "yellow", bevel=0.01, segments=2, dirt=0.5)
    box((0.66, 0.02, 0.34), (0, 0.225, -6.24), "yellow", bevel=0.006, dirt=0.4)
    box((0.06, 0.07, 0.014), (0, 0.18, -6.4), "galv", bevel=0.003)
    # Coupler.
    box((0.11, 0.09, 0.32), (0, hitch[1] + 0.02, -7.86), "steel", bevel=0.02, segments=2, dirt=0.4)
    tube((0, hitch[1] - 0.05, -8.0), (0, hitch[1] + 0.07, -8.0), 0.062, "steel", sides=16, dirt=0.4)
    bar((0, hitch[1] + 0.08, -7.98), (0, hitch[1] + 0.13, -7.8), 0.03, 0.012, "galv")
    # Jack, wound up.
    tube((0.24, -0.38, -7.1), (0.24, 0.32, -7.1), 0.032, "galv", dirt=0.3)
    tube((0.24, 0.32, -7.1), (0.24, 0.37, -7.1), 0.042, "galv")
    bar((0.24, 0.35, -7.1), (0.4, 0.35, -7.1), 0.015, 0.015, "galv")
    tube((0.4, 0.35, -7.1), (0.4, 0.44, -7.1), 0.013, "rubber")
    box((0.13, 0.012, 0.13), (0.24, -0.385, -7.1), "galv", dirt=0.8)
    box((0.2, 0.1, 0.09), (0.15, -0.14, -7.1), "steel")
    # Safety chains.
    for side in (-1, 1):
        for k in range(16):
            t = k / 15
            y = -0.27 - 0.12 * math.sin(math.pi * t)
            link = ring((side * (0.09 + 0.03 * math.sin(math.pi * t)), y, -7.5 - 0.52 * t), 0.017, 0.0045, "galv", axis="X" if k % 2 else "Y", around=10, sides=5, dirt=0.4)
    tube((-0.05, -0.12, -6.0), (-0.05, -0.2, -7.9), 0.012, "rubber", sides=6)
    finish(OUT / "tongue.glb", ao=0.4)


# --- The grandstand, in bays (Z runs back from the track, the first tier's middle at 0) ---

TIERS = 6


def seat(tier):
    """The same heights as FairDressing._seat_height."""
    return 0.8 + tier * 0.6


# Where the boards of the weathered_planks scan have their middles, 0-1.
SCANNED_BOARDS = (0.114, 0.224, 0.336, 0.449, 0.56, 0.672, 0.784, 0.895)


def plank(x0, x1, y, z, deep, thick, mat, rng, dirt):
    """A board laid by hand along X: no two quite level or quite as long. Each
    wears one board of the scan, whose own joints stay out of it."""
    gap = rng.uniform(0.002, 0.007)
    middle, along, tall = 2.0 * rng.choice(SCANNED_BOARDS), rng.uniform(0, 2), y - thick / 2

    def grain(bm, layer):
        for face in bm.faces:
            level = abs(face.normal.y) > 0.5
            across = deep if level else thick
            fit = 0.2 / max(across, 0.2)
            for loop in face.loops:
                p = loop.vert.co
                loop[layer].uv = (middle + (p.z - z if level else p.y - tall) * fit, p.x + along)

    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=(x1 - x0 - gap, thick, deep), verts=bm.verts)
    subdivide(bm, 0.75)
    place = turned(((x0 + x1) / 2, tall + rng.uniform(-0.003, 0.003), z), (rng.uniform(-0.5, 0.5), 0, rng.uniform(-0.07, 0.07)))
    add(bm, mat, place, 0.005, uv=grain, dirt=dirt)


def angle(a, b, size, mat, flip=1, **more):
    """Angle iron, a corner of it along a to b."""
    t = 0.007
    extrude([(0, 0), (flip * size, 0), (flip * size, t), (flip * t, t), (flip * t, size), (0, size)], a, b, mat, **more)


def stand_frame(x, rng):
    """One of the steel frames that carry it, across the rows at x."""
    back = TIERS * 1.2 - 0.66
    for tier in range(TIERS):
        z, top = tier * 1.2, seat(tier)
        # The treads' bearer, and the bracket for the seat.
        angle((x, top - 0.1, z - 0.6), (x, top - 0.1, z + 0.6), 0.06, "primer", dirt=0.5)
        for zl, lean in ((z + 0.16, 0.0), (z + 0.45, 0.05)):
            angle((x, top - 0.04, zl), (x, top + 0.4, zl - lean), 0.045, "primer", dirt=0.5)
        angle((x, top + 0.362, z + 0.12), (x, top + 0.362, z + 0.5), 0.045, "primer", dirt=0.3)
        bolts([((x + 0.01, top + 0.03, zl - 0.012), (0, 0, -1)) for zl in (z + 0.16, z + 0.45)], size=0.011)
        # A leg, a plate under it, and a brace to the next.
        if tier % 2 or tier == 0:
            tube((x, 0.0, z + 0.5), (x, top - 0.1, z + 0.5), 0.03, "primer", sides=8, caps=False, dirt=lambda p: max(0.3, 1.0 - p.y))
            box((0.16, 0.012, 0.16), (x, 0.012, z + 0.5), "galv", bevel=0.002, dirt=1.0)
    low = lambda z: 0.8 + 0.5 * z - 0.24
    angle((x + 0.035, low(-0.55), -0.55), (x + 0.035, low(back), back), 0.075, "primer", dirt=0.5)
    for a, b in ((0.5, 1.7), (1.7, 4.1), (4.1, 6.5)):
        angle((x - 0.035, 0.15, a), (x - 0.035, low(b) - 0.05, b), 0.04, "primer", dirt=0.6)


def stand_rows(wide, rng, gap=0.0):
    """Treads, kick boards and seats; `gap`: an aisle up the middle."""
    half = wide / 2
    for tier in range(TIERS):
        z, top = tier * 1.2, seat(tier)
        # Feet wear the middle clean; what falls stays at the back.
        worn = lambda p, z=z: 0.25 + 0.55 * max(0.0, (p.z - z) / 0.6)
        for k in range(5):
            plank(-half, half, top, z - 0.475 + k * 0.243, 0.232, 0.04, "treads", rng, worn)
        # A strip of ribbed steel on the edge, rubbed bright.
        box((wide - 0.006, 0.045, 0.006), (0, top - 0.02, z - 0.598), "nosing", bevel=0.001, cut=0.5, dirt=0.3)
        box((wide - 0.006, 0.005, 0.045), (0, top + 0.003, z - 0.577), "nosing", bevel=0.001, cut=0.5, dirt=0.25)
        # Under the next row's feet: boards, then the gap bottles fall through.
        if tier:
            plank(-half, half, top - 0.05, z - 0.575, 0.03, 0.3, "kicks", rng, lambda p, top=top: 0.35 + 1.2 * max(0.0, top - 0.3 - p.y))
        for x0, x1 in (((-half, half),) if not gap else ((-half, -gap / 2), (gap / 2, half))):
            for k, deep in ((-1, 0.185), (1, 0.185)):
                plank(x0, x1, top + 0.446, z + 0.3 + k * 0.1, deep, 0.042, "seat_boards", rng, 0.12)
            y = top + 0.446
            bolts([((x, y, z + 0.3 + k * 0.1 + dz), (0, 1, 0)) for x in (x0 + 0.06, x1 - 0.06) for k in (-1, 1) for dz in (-0.045, 0.045)], size=0.009)


def stand_back(wide, rng):
    """What's behind and in front: no daylight through it, and a skirt."""
    half, back, top = wide / 2, TIERS * 1.2 - 0.66, seat(TIERS - 1)
    for y in (0.35, 0.72, 1.08):
        tube((-half, top + y, back), (half, top + y, back), 0.021, "galv", caps=False)
    for x in (-wide / 4, wide / 4):
        tube((x, top - 0.25, back), (x, top + 1.08, back), 0.024, "galv")
        for y in (0.35, 0.72, 1.08):
            ring((x, top + y, back), 0.0245, 0.0045, "galv", axis="X", around=10, sides=5, dirt=0.3)
    box((wide + 0.01, top - 0.02, 0.03), (0, (top - 0.02) / 2, back + 0.035), "kicks", cut=0.8, dirt=lambda p: 0.8 - p.y * 0.2)
    for k in range(3):
        y = 0.14 + k * 0.235
        plank(-half, half, y + 0.112, -0.585, 0.028, 0.225, "skirt", rng, lambda p: max(0.25, 0.95 - p.y * 1.3))


def stand_bay():
    """Three metres of seating: boards on steel frames."""
    rng = random.Random(3)
    stand_rows(3.0, rng)
    for x in (-0.75, 0.75):
        stand_frame(x, rng)
    stand_back(3.0, rng)
    finish(OUT / "stand_bay.glb", ao=1.2)


def stand_aisle():
    """A bay with steps up the middle and a rail to hold."""
    rng = random.Random(8)
    gap = 1.1
    stand_rows(3.0, rng, gap)
    for x in (-0.95, 0.95):
        stand_frame(x, rng)
    for tier in range(1, TIERS):
        z, top = tier * 1.2, seat(tier)
        # Half a step up to each row, its edge painted to be seen.
        box((gap - 0.06, 0.04, 0.34), (0, top - 0.3, z - 0.78), "treads", bevel=0.005, cut=0.4, dirt=0.4)
        box((gap - 0.06, 0.005, 0.05), (0, top - 0.2775, z - 0.925), "yellow", bevel=0.0, cut=0.4, dirt=0.7)
        box((gap - 0.06, 0.005, 0.05), (0, top + 0.007, z - 0.575), "yellow", bevel=0.0, cut=0.4, dirt=0.7)
        for x in (-gap / 2 + 0.05, gap / 2 - 0.05):
            box((0.03, 0.28, 0.32), (x, top - 0.46, z - 0.78), "primer", dirt=0.6)
    for tier in range(0, TIERS - 1, 2):
        z, top = tier * 1.2 + 0.25, seat(tier)
        # A hoop to hold, bent from one pipe and welded to a plate.
        rise = 0.6
        points = [(0, top, z), (0, top + 0.78, z), (0, top + 0.88, z + 0.06), (0, top + 0.9 + rise * 0.55, z + 1.2), (0, top + 0.82 + rise * 0.55, z + 1.27), (0, top + rise, z + 1.27)]
        for a, b in zip(points, points[1:]):
            tube(a, b, 0.021, "galv", sides=10, dirt=0.15)
        box((0.12, 0.01, 0.12), (0, top + 0.006, z), "galv", bevel=0.002, dirt=0.7)
        box((0.12, 0.01, 0.12), (0, top + rise + 0.006, z + 1.27), "galv", bevel=0.002, dirt=0.7)
        ring((0, top + 0.014, z), 0.0225, 0.006, "galv", axis="Y", around=10, sides=5, dirt=0.5)
    stand_back(3.0, rng)
    finish(OUT / "stand_aisle.glb", ao=1.2)


def stand_end():
    """The boarded side and rail that close it off, on the -X end."""
    rng = random.Random(4)
    for tier in range(TIERS):
        z, top = tier * 1.2, seat(tier)
        for k in range(int((top + 0.1) / 0.24) + 1):
            y = 0.13 + k * 0.24
            if y < top + 0.16:
                box((0.03, 0.232, 1.2), (-0.03 + rng.uniform(-0.002, 0.002), y, z), "kicks", bevel=0.004, cut=0.6, dirt=lambda p: max(0.2, 0.8 - p.y * 0.6))
        tube((-0.09, 0.0, z - 0.5), (-0.09, top + 1.2, z - 0.5), 0.024, "galv", dirt=lambda p: max(0.1, 0.9 - p.y))
        ring((-0.09, top + 0.45, z - 0.5), 0.025, 0.005, "galv", axis="X", around=10, sides=5, dirt=0.3)
    rise = (seat(TIERS - 1) - seat(0)) / (TIERS * 1.2 - 0.16)
    for y in (0.45, 0.8, 1.17):
        z0, z1 = -0.5, TIERS * 1.2 - 0.66
        tube((-0.09, seat(0) + y, z0), (-0.09, seat(0) + y + rise * (z1 - z0), z1), 0.021, "galv", rings=4)
    finish(OUT / "stand_end.glb", ao=0.8, least={"kicks": 0.7})


def roof_bay():
    """Six metres of roof and the column that holds it."""
    y, front, back, col = 7.9, -1.0, 8.2, 7.5
    # Box-profile sheet, both faces.
    pitch, high = 0.25, 0.034
    line = []
    for i in range(24):
        x = -3.0 + i * pitch
        line += [(x, 0.0), (x + 0.07, 0.0), (x + 0.1, high), (x + 0.21, high), (x + 0.24, 0.0)]
    line.append((3.0, 0.0))
    for up in (1, -1):
        bm = bmesh.new()
        rows = [[bm.verts.new((px, y + 0.06 + py - (0.0 if up > 0 else 0.002), front + (back - front) * k / 5)) for px, py in line] for k in range(6)]
        for a, b in zip(rows, rows[1:]):
            for i in range(len(line) - 1):
                if line[i][0] >= 0.99 and line[i + 1][0] <= 2.01 and a is not rows[0] and b is not rows[-1]:
                    continue  # clear sheet, below
                face = (a[i], b[i], b[i + 1], a[i + 1])
                bm.faces.new(face if up > 0 else face[::-1])
        bm.normal_update()
        add(bm, "roofing", dirt=0.25 if up > 0 else 0.1)
    # A sheet that lets some light in, gone yellow and green.
    clear = [p for p in line if 0.99 <= p[0] <= 2.01]
    bm = bmesh.new()
    rows = [[bm.verts.new((px, y + 0.059 + py, front + (back - front) * k / 15)) for px, py in clear] for k in range(3, 13)]
    for a, b in zip(rows, rows[1:]):
        for i in range(len(clear) - 1):
            bm.faces.new((a[i], a[i + 1], b[i + 1], b[i]))
    bm.normal_update()
    add(bm, "skylight", dirt=0.3)
    # Purlins on a rafter that deepens toward its column.
    for k in range(9):
        z = front + 0.12 + k * (back - front - 0.24) / 8
        c = [(-0.03, -0.07), (0.03, -0.07), (0.03, -0.055), (-0.02, -0.055), (-0.02, 0.055), (0.03, 0.055), (0.03, 0.07), (-0.03, 0.07)]
        extrude(c, (-3.0, y - 0.012, z), (3.0, y - 0.012, z), "primer", steps=6, dirt=0.3)
    low = lambda z: y - 0.1 - (0.16 + 0.42 * max(0.0, (z - front) / (col - front)))
    points = [front + 0.05 + i * (col - front - 0.05) / 9 for i in range(10)]
    bar((0, y - 0.13, front + 0.05), (0, y - 0.13, back - 0.05), 0.12, 0.09, "primer", cut=1.0, dirt=0.3)
    for i, (a, b) in enumerate(zip(points, points[1:])):
        bar((0, low(a), a), (0, low(b), b), 0.09, 0.07, "primer", dirt=0.3)
        first, last = ((y - 0.13, low(b)) if i % 2 == 0 else (low(a), y - 0.13))
        bar((0, first, a), (0, last, b), 0.05, 0.05, "primer", dirt=0.3)
        box((0.014, 0.16, 0.16), (0, low(b) + 0.05, b), "primer", bevel=0.002, dirt=0.3)
    # Column, base plate, gusset.
    i_beam((0, 0.03, col), (0, y - 0.1, col), 0.2, 0.2, 0.014, "primer", steps=10, dirt=lambda p: max(0.15, 1.0 - p.y))
    box((0.4, 0.025, 0.4), (0, 0.03, col), "primer", dirt=1.0)
    bolts([((x, 0.045, col + z), (0, 1, 0)) for x in (-0.15, 0.15) for z in (-0.15, 0.15)], size=0.022)
    bar((0, y - 1.7, col - 0.08), (0, y - 0.62, col - 1.3), 0.08, 0.08, "primer", dirt=0.3)
    # Two lamps in wire guards, and the cable that feeds them, clipped up.
    for z in (1.2, 5.2):
        under = y - 0.17
        box((1.25, 0.055, 0.11), (-1.5, under - 0.04, z), "lining", bevel=0.006, dirt=0.4)
        for zl in (z - 0.03, z + 0.03):
            tube((-2.08, under - 0.085, zl), (-0.92, under - 0.085, zl), 0.014, "strip_lamp", sides=8, caps=False)
        for k in range(6):
            x = -2.05 + k * 0.22
            path = [(x, under - 0.02, z - 0.07), (x, under - 0.12, z - 0.045), (x, under - 0.12, z + 0.045), (x, under - 0.02, z + 0.07)]
            for a, b in zip(path, path[1:]):
                tube(a, b, 0.0025, "galv", sides=4, caps=False)
        for x in (-2.0, -1.0):
            tube((x, under - 0.02, z), (x, y - 0.08, z), 0.006, "galv", sides=5, caps=False)
        last = None
        for k in range(13):
            x = -3.0 + k * 0.5
            here = (x, y - 0.1 - 0.05 * abs(math.sin(k * math.pi / 4)), z + 0.16)
            if last:
                tube(last, here, 0.007, "rubber", sides=5, caps=False)
            last = here
    tube((0.07, y - 0.2, col - 0.13), (0.07, 1.4, col - 0.13), 0.012, "galv", sides=6, caps=False)
    box((0.16, 0.24, 0.09), (0.09, 1.35, col - 0.15), "lining", bevel=0.008, dirt=0.5)
    # Gutter and fascia.
    box((6.0, 0.26, 0.03), (0, y + 0.0, front - 0.015), "fascia", bevel=0.004, cut=0.7, dirt=0.35)
    box((6.0, 0.03, 0.07), (0, y + 0.135, front - 0.005), "fascia", bevel=0.004, dirt=0.3)
    c = [(-0.07, 0.06), (-0.065, -0.04), (0.065, -0.04), (0.07, 0.06), (0.06, 0.06), (0.056, -0.03), (-0.056, -0.03), (-0.06, 0.06)]
    extrude(c, (-3.0, y, back + 0.07), (3.0, y, back + 0.07), "galv", steps=4, dirt=0.5)
    finish(OUT / "roof_bay.glb", ao=1.0)


def press_box():
    """The announcer's box on the roof over the middle of the stand, with horns, flags and a name board."""
    # Clear of the ribs, or its walls would show from below.
    y, z = 8.0, 1.4
    w, h, d = 5.4, 2.3, 2.6
    sill, head = 0.95, 1.95
    boxy = lambda x0, x1, y0, y1, zz: box((x1 - x0, y1 - y0, 0.06), ((x0 + x1) / 2, y + (y0 + y1) / 2, zz), "boards", bevel=0.006, cut=0.7, dirt=0.2)
    front, back = z - d / 2, z + d / 2
    boxy(-w / 2, w / 2, 0.0, sill, front)
    boxy(-w / 2, w / 2, head, h, front)
    boxy(-w / 2, w / 2, 0.0, h, back)
    for x in (-w / 2, w / 2):
        box((0.06, sill, d), (x, y + sill / 2, z), "boards", bevel=0.006, cut=0.7, dirt=0.2)
        box((0.06, h - head, d), (x, y + (h + head) / 2, z), "boards", bevel=0.006, cut=0.7, dirt=0.2)
        for zz in (front, z, back):
            box((0.09, h, 0.09), (x, y + h / 2, zz), "boards", bevel=0.006, dirt=0.2)
    for k in range(5):
        x = -w / 2 + k * w / 4
        box((0.07, head - sill, 0.07), (x, y + (sill + head) / 2, front), "boards", bevel=0.006)
        if k < 4 and k != 1:
            box((w / 4 - 0.07, head - sill, 0.01), (x + w / 8, y + (sill + head) / 2, front + 0.01), "window", bevel=0.0)
    for x in (-w / 2, w / 2):
        box((0.01, head - sill, d - 0.1), (x, y + (sill + head) / 2, z), "window", bevel=0.0)
    box((w - 0.1, 0.03, 0.5), (0, y + sill, front + 0.3), "planks")
    box((w - 0.1, h - 0.1, 0.02), (0, y + h / 2, back - 0.05), "lining", bevel=0.0, cut=0.8)
    # Roof with an overhang.
    pitch, line = 0.2, []
    n = int((w + 0.8) / pitch)
    for i in range(n):
        x = -n * pitch / 2 + i * pitch
        line += [(x, 0.0), (x + 0.06, 0.0), (x + 0.08, 0.025), (x + 0.17, 0.025), (x + 0.19, 0.0)]
    extrude(line + [(n * pitch / 2, 0.0), (n * pitch / 2, -0.01), (-n * pitch / 2, -0.01)], (0, y + h + 0.05, back + 0.3), (0, y + h + 0.22, front - 0.5), "galv", steps=3, dirt=0.4)
    # The name along the roof's edge, on struts.
    box((9.4, 0.96, 0.05), (0, 8.62, -0.96), "boards", bevel=0.01, cut=0.8, dirt=0.25)
    for k in range(6):
        x = -4.4 + k * 1.76
        bar((x, 8.05, -0.9), (x, 9.05, -0.92), 0.05, 0.05, "primer")
        bar((x, 8.05, -0.1), (x, 8.85, -0.9), 0.04, 0.04, "primer")
    bm = bmesh.new()
    bm.faces.new([bm.verts.new(p) for p in ((4.62, 8.18, -0.9875), (-4.62, 8.18, -0.9875), (-4.62, 9.06, -0.9875), (4.62, 9.06, -0.9875))])
    bm.normal_update()

    def whole(bm, layer):
        for face in bm.faces:
            for loop, uv in zip(face.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
                loop[layer].uv = uv
    add(bm, "stand_name", uv=whole)
    # Horns, each on a bracket, turned out over the crowd's heads.
    for x, turn in ((-2.9, 25), (-2.65, -10), (2.65, 10), (2.9, -25)):
        a = math.radians(turn)
        way = Vector((-math.sin(a) * 0.95, -0.2, -math.cos(a) * 0.95))
        at = Vector((x, y + h + 0.35, front - 0.1))
        tube(at, at + way * 0.3, 0.05, "horn", radius2=0.09, sides=20, caps=False)
        tube(at + way * 0.3, at + way * 0.48, 0.09, "horn", radius2=0.23, sides=20, caps=False)
        tube(at + way * 0.4795, at + way * 0.3, 0.226, "horn", radius2=0.088, sides=20, caps=False)
        tube(at - way * 0.16, at, 0.075, "steel", sides=14)
        bar((x, y + h, front), at, 0.03, 0.03, "galv")
    # Flag poles at the ends of the board.
    for x in (-4.75, 4.75):
        tube((x, 7.9, -0.85), (x, 12.2, -0.85), 0.03, "galv", radius2=0.02, sides=10)
        tube((x, 12.2, -0.85), (x, 12.26, -0.85), 0.045, "yellow", sides=10)
    finish(OUT / "press_box.glb", ao=0.8, least={"boards": 0.75, "horn": 0.5})


def pennant():
    """A long flag flying toward +X from its pole; the shader waves it."""
    bm = bmesh.new()
    across, up = 24, 6
    rows = [[bm.verts.new((1.7 * i / across, (j / up - 1.0) * (0.9 - 0.62 * i / across) - 0.31 * i / across * 0.5, 0.0)) for i in range(across + 1)] for j in range(up + 1)]
    for a, b in zip(rows, rows[1:]):
        for i in range(across):
            bm.faces.new((a[i], a[i + 1], b[i + 1], b[i]))
    bm.normal_update()

    def spread(bm, layer):
        for face in bm.faces:
            for loop in face.loops:
                loop[layer].uv = (loop.vert.co.x / 1.7, loop.vert.co.y)
    add(bm, "flag", uv=spread, smooth=True)
    finish(OUT / "pennant.glb", bake=False)


# --- Lamps, fence, gantry ---------------------------------------------------

def tower():
    """The pole; the head that turns to the track is another model."""
    box((0.95, 0.5, 0.95), (0, 0.1, 0), "concrete", bevel=0.03, segments=2, cut=0.4, dirt=0.7)
    box((0.62, 0.03, 0.62), (0, 0.365, 0), "galv", dirt=0.7)
    bolts([((x, 0.38, z), (0, 1, 0)) for x in (-0.24, 0.24) for z in (-0.24, 0.24)], size=0.028)
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        bar((math.cos(a) * 0.19, 0.38, math.sin(a) * 0.19), (math.cos(a) * 0.19, 0.62, math.sin(a) * 0.19), 0.012, 0.14, "galv", dirt=0.5)
    for y0, y1, r0, r1 in ((0.38, 7.0, 0.2, 0.17), (6.9, 13.0, 0.163, 0.135), (12.9, 18.5, 0.128, 0.105)):
        tube((0, y0, 0), (0, y1, 0), r0, "galv", radius2=r1, sides=20, rings=5, dirt=lambda p: max(0.0, 0.8 - p.y * 0.5))
    for y in (6.95, 12.95):
        tube((0, y - 0.05, 0), (0, y + 0.02, 0), 0.178 if y < 8 else 0.143, "galv", sides=20)
    # Rungs up both sides, from out of reach.
    for k in range(48):
        y = 3.0 + k * 0.31
        side = 1 if k % 2 else -1
        r = 0.2 - (y / 18.0) * 0.095
        tube((side * (r - 0.02), y, 0), (side * (r + 0.17), y, 0), 0.011, "galv", sides=6)
    tube((0.05, 0.5, 0.2), (0.03, 17.9, 0.115), 0.018, "rubber", sides=6)
    box((0.32, 0.5, 0.18), (0, 1.45, 0.29), "galv", bevel=0.012, segments=2, dirt=0.3)
    box((0.34, 0.03, 0.22), (0, 1.71, 0.3), "galv", bevel=0.006)
    finish(OUT / "tower.glb", ao=0.8)


def tower_head():
    aim_at = (0.0, -0.5, -0.866)
    for y in (-0.42, 0.42):
        bar((-1.65, y, 0.0), (1.65, y, 0.0), 0.08, 0.08, "galv", cut=0.8)
    for x in (-0.09, 0.09):
        bar((x, -0.55, 0.02), (x, 0.55, 0.02), 0.05, 0.1, "galv")
    for x in (-1.0, 1.0):
        bar((x, -0.42, 0.0), (0, -0.95, 0.02), 0.045, 0.045, "galv")
    for y in (-0.42, 0.42):
        for k in range(4):
            x = -1.32 + k * 0.88
            at = lambda s, x=x, y=y: (x, y + 0.12 + aim_at[1] * s, -0.2 + aim_at[2] * s)
            # A bowl, a ballast box behind, a bracket and a visor.
            tube(at(-0.2), at(0.0), 0.1, "galv", radius2=0.27, sides=24, caps=False)
            tube(at(0.0), at(0.07), 0.29, "steel", sides=24, caps=False)
            tube(at(0.045), at(0.055), 0.275, "lamp", sides=24)
            tube(at(-0.42), at(-0.2), 0.1, "steel", sides=12)
            tube(at(0.055), at(0.075), 0.298, "galv", sides=24, caps=False)
            for side in (-1, 1):
                bar((x + side * 0.3, y + 0.04, 0.0), (x + side * 0.3, y + 0.1, -0.2), 0.012, 0.05, "galv")
            bar((x - 0.3, y + 0.04, 0.0), (x + 0.3, y + 0.04, 0.0), 0.05, 0.012, "galv")
    finish(OUT / "tower_head.glb", ao=0.5)


def fence_post():
    """2.8 m above the wall, its foot bolted to the wall's top."""
    tube((0, -0.02, 0), (0, 2.84, 0), 0.036, "galv", sides=14, rings=4, dirt=lambda p: max(0.0, 0.7 - p.y))
    tube((0, 2.84, 0), (0, 2.88, 0), 0.042, "galv", radius2=0.018, sides=14)
    box((0.16, 0.014, 0.16), (0, 0.007, 0), "galv", bevel=0.003, dirt=0.8)
    bolts([((x, 0.014, z), (0, 1, 0)) for x in (-0.058, 0.058) for z in (-0.058, 0.058)], size=0.011)
    for y in (0.12, 0.7, 1.3, 1.9, 2.5, 2.76):
        tube((0, y - 0.012, 0), (0, y + 0.012, 0), 0.041, "galv", sides=14)
        bolts([((0.04, y, 0), (1, 0, 0))], size=0.008)
    finish(OUT / "fence_post.glb", ao=0.3)


def rail():
    """A metre of tube along Z, to stretch: fence rails, gantry bars."""
    tube((0, 0, -0.5), (0, 0, 0.5), 0.5, "galv", sides=12, dirt=0.15)
    finish(OUT / "rail.glb", bake=False)


# --- Food stalls ------------------------------------------------------------

def booth():
    """The front is -Z, with a hatch over the counter."""
    rng = random.Random(3)
    w, h, d = 4.0, 2.6, 3.0
    low = lambda p: max(0.0, 0.95 - p.y * 1.1)

    def boards(x0, x1, y0, y1, place, turn):
        """Upright boards with battens over the joints."""
        count = max(1, round((x1 - x0) / 0.19))
        step = (x1 - x0) / count
        for i in range(count):
            x = x0 + (i + 0.5) * step
            c, s = math.cos(math.radians(turn)), math.sin(math.radians(turn))
            put = lambda x, out: (place[0] + x * c + out * s, (y0 + y1) / 2, place[1] - x * s + out * c)
            thing = box((step - 0.004, y1 - y0, 0.022), put(x, rng.uniform(-0.002, 0.002)), "boards", turn=(0, turn, 0), bevel=0.003, cut=0.7, dirt=low)
            for loop in thing.data.uv_layers[0].data:
                loop.uv = (loop.uv[1] + i * 0.37, loop.uv[0] + i * 0.71)
            if i:
                box((0.04, y1 - y0, 0.014), put(x0 + i * step, 0.017), "boards", turn=(0, turn, 0), bevel=0.003, dirt=low)

    half, deep = w / 2, d / 2
    boards(-half, half, 0.12, 1.06, (0, -deep), 180)
    boards(-half, -1.62, 1.06, h, (0, -deep), 180)
    boards(1.62, half, 1.06, h, (0, -deep), 180)
    boards(-1.62, 1.62, 2.2, h, (0, -deep), 180)
    boards(-half, half, 0.12, h, (0, deep), 0)
    boards(-deep, deep, 0.12, h, (-half, 0), -90)
    boards(-deep, deep, 0.12, h, (half, 0), 90)
    for x in (-half, half):
        for z in (-deep, deep):
            box((0.1, h - 0.1, 0.1), (x, h / 2 + 0.05, z), "boards", bevel=0.008, cut=0.8, dirt=low)
    for x in (-1.3, 0.0, 1.3):
        box((0.14, 0.13, d + 0.1), (x, 0.065, 0), "planks", dirt=1.0)
    box((w - 0.06, 0.03, d - 0.06), (0, 0.14, 0), "planks", dirt=0.5)
    # Inside: lining, a back bench, shelves with stock, a strip lamp.
    for size, at in (((w - 0.1, h - 0.2, 0.01), (0, 1.35, deep - 0.03)), ((0.01, h - 0.2, d - 0.1), (-half + 0.03, 1.35, 0)), ((0.01, h - 0.2, d - 0.1), (half - 0.03, 1.35, 0)),
                     ((w - 0.1, 0.01, d - 0.1), (0, h - 0.08, 0))):
        box(size, at, "lining", bevel=0.0, cut=0.7, dirt=0.05)
    box((w - 0.3, 0.05, 0.6), (0, 0.95, deep - 0.36), "aluminium", bevel=0.006)
    box((w - 0.4, 0.8, 0.5), (0, 0.53, deep - 0.36), "aluminium", bevel=0.006)
    for y in (1.5, 1.88):
        box((w - 0.7, 0.025, 0.28), (0, y, deep - 0.2), "planks", dirt=0.0)
        x = -half + 0.5
        while x < half - 0.5:
            wide, high = rng.uniform(0.09, 0.26), rng.uniform(0.14, 0.27)
            if rng.random() < 0.55:
                box((wide, high, 0.18), (x, y + 0.013 + high / 2, deep - 0.2), rng.choice(["carton", "goods_red", "goods_white"]), turn=(0, rng.uniform(-8, 8), 0), bevel=0.004)
            else:
                wide = 0.11
                tube((x, y + 0.013, deep - 0.2), (x, y + 0.2, deep - 0.2), 0.05, rng.choice(["goods_red", "goods_white", "aluminium"]), sides=12)
            x += wide + rng.uniform(0.03, 0.1)
    box((0.62, 0.72, 0.5), (1.1, 1.33, deep - 0.4), "aluminium", bevel=0.02, segments=2)
    box((0.5, 0.5, 0.01), (1.1, 1.38, deep - 0.655), "lining_glass", bevel=0.0)
    box((2.4, 0.05, 0.12), (0, h - 0.13, -0.4), "strip_lamp", bevel=0.01)
    # Counter, with what stands on it.
    box((3.5, 0.045, 0.62), (0, 1.09, -deep - 0.12), "planks", bevel=0.008, cut=0.5, dirt=0.15)
    for x in (-1.5, -0.5, 0.5, 1.5):
        bar((x, 0.78, -deep - 0.02), (x, 1.06, -deep - 0.36), 0.04, 0.04, "boards")
    for x in (-1.25, -1.13):
        tube((x, 1.113, -deep - 0.2), (x, 1.27, -deep - 0.2), 0.03, "goods_red" if x < -1.2 else "yellow", radius2=0.022, sides=12)
        tube((x, 1.27, -deep - 0.2), (x, 1.33, -deep - 0.2), 0.014, "goods_white", radius2=0.004, sides=8)
    box((0.16, 0.13, 0.13), (-0.85, 1.178, -deep - 0.16), "aluminium", bevel=0.008)
    for k in range(5):
        tube((0.9 + k * 0.004, 1.113 + k * 0.022, -deep - 0.15), (0.9, 1.22 + k * 0.022, -deep - 0.15), 0.032, "goods_white", radius2=0.043, sides=14)
    # Awning: canvas over a frame, sagging, with a scalloped edge.
    drop = math.tan(math.radians(15.0))
    stripes, reach = 9, 1.6
    for i in range(stripes):
        mat = "canvas_a" if i % 2 == 0 else "canvas_b"
        x0, x1 = -2.2 + i * 4.4 / stripes, -2.2 + (i + 1) * 4.4 / stripes
        for up in (1, -1):
            bm = bmesh.new()
            rows = []
            across = 6
            for k in range(9):
                t = min(k / 6, 1.0)
                row = []
                for j in range(across + 1):
                    x = x0 + (x1 - x0) * j / across
                    sag = 0.05 * math.sin(math.pi * t) * (0.6 + 0.4 * abs(math.sin(x * math.pi / 1.1)))
                    if k <= 6:
                        p = (x, 2.72 - drop * reach * t - sag, -deep + 0.02 - reach * t)
                    else:
                        scallop = 0.13 + 0.07 * math.sin(math.pi * j / across)
                        p = (x, 2.72 - drop * reach - scallop * (k - 6) / 2, -deep + 0.02 - reach - 0.012 * (k - 6) * math.sin(x * 9))
                    row.append(bm.verts.new((p[0], p[1] - (0.0 if up > 0 else 0.004), p[2])))
                rows.append(row)
            for a, b in zip(rows, rows[1:]):
                for j in range(across):
                    face = (a[j], a[j + 1], b[j + 1], b[j])
                    bm.faces.new(face if up > 0 else face[::-1])
            bm.normal_update()
            add(bm, mat, smooth=True, dirt=0.2)
    front = (2.72 - drop * reach - 0.02, -deep + 0.02 - reach)
    tube((-2.2, front[0], front[1]), (2.2, front[0], front[1]), 0.016, "galv")
    for x in (-2.15, 0.0, 2.15):
        tube((x, 2.68, -deep), (x, front[0], front[1]), 0.013, "galv", sides=8)
        if x:
            tube((x * 0.92, 1.7, -deep), (x, front[0], front[1]), 0.013, "galv", sides=8)
    # Roof sheet.
    pitch, line = 0.2, []
    for i in range(22):
        x = -2.2 + i * pitch
        line += [(x, 0.0), (x + 0.06, 0.0), (x + 0.08, 0.025), (x + 0.17, 0.025), (x + 0.19, 0.0)]
    extrude(line + [(2.2, 0.0), (2.2, -0.004), (-2.2, -0.004)], (0, h + 0.03, deep + 0.16), (0, h + 0.09, -deep - 0.1), "galv", steps=3, dirt=0.4)
    # Sign board on two posts, bulbs round it.
    box((3.1, 0.7, 0.05), (0, 3.2, -1.38), "boards", bevel=0.01, dirt=0.1)
    for x in (-1.2, 1.2):
        bar((x, 2.6, -1.33), (x, 3.5, -1.33), 0.05, 0.06, "boards")
        bar((x, 2.7, -0.7), (x, 3.25, -1.31), 0.04, 0.04, "boards")
    bm = bmesh.new()
    corners = [bm.verts.new((x, y, -1.4075)) for x, y in ((1.5, 2.9), (-1.5, 2.9), (-1.5, 3.5), (1.5, 3.5))]
    bm.faces.new(corners)
    bm.normal_update()

    def whole(bm, layer):
        for face in bm.faces:
            for loop, uv in zip(face.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
                loop[layer].uv = uv
    add(bm, "lettering", uv=whole)
    places = [(-1.5 + k * 0.2, y) for k in range(16) for y in (2.875, 3.525)] + [(x, 2.875 + k * 0.1625) for x in (-1.525, 1.525) for k in range(1, 4)]
    for x, y in places:
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.024)
        bmesh.ops.translate(bm, verts=bm.verts, vec=(x, y, -1.425))
        add(bm, "bulb", smooth=True)
    finish(OUT / "booth.glb", ao=0.9, least={"boards": 0.75, "planks": 0.55, "canvas_a": 0.6, "canvas_b": 0.6})


def tent():
    """A round-ended marquee, 14 by 9 m, two king poles, red and white gores."""
    eave, peak, half_l, half_w = 2.5, 6.4, 7.0, 4.5
    poles = (-2.5, 2.5)
    gores = 28

    def edge(a):
        # A stadium: straight sides, half-round ends.
        x, z = math.cos(a), math.sin(a)
        reach = 2.5 / 0.3
        flat = abs(x) < 0.3
        along = x * reach if flat else math.copysign(2.5 + (abs(x) - 0.3) / 0.7 * (half_l - 2.5), x)
        return Vector((along, eave, half_w * (math.copysign(1.0, z) if flat else z / math.sqrt(1.0 - 0.09))))

    def ridge(p):
        x = max(poles[0], min(poles[1], p.x))
        t = (x - poles[0]) / (poles[1] - poles[0])
        return Vector((x, peak - 0.55 * math.sin(math.pi * t), 0))

    fine = 5
    for g in range(gores):
        mat = "tent_red" if g % 2 == 0 else "tent_white"
        for up in (1, -1):
            bm = bmesh.new()
            rows = []
            for k in range(10):
                t = k / 9
                row = []
                for j in range(fine + 1):
                    a = math.tau * (g + j / fine) / gores
                    low = edge(a)
                    p = ridge(low).lerp(low, t)
                    # Canvas hangs in a curve between ridge and eave, and between ropes.
                    p.y -= 0.75 * math.sin(math.pi * t) * (0.8 + 0.2 * t) + 0.09 * math.sin(math.pi * j / fine) * t
                    row.append(p)
                rows.append(row)
            # Valance, scalloped.
            for d in (0.17, 0.34):
                rows.append([Vector((p.x * 1.004, eave - 0.09 * math.sin(math.pi * j / fine) - d * (1.0 if d < 0.3 else 0.65 + 0.45 * math.sin(math.pi * j / fine)), p.z * 1.004)) for j, p in enumerate(rows[9])])
            made = [[bm.verts.new((p.x, p.y - (0 if up > 0 else 0.006), p.z)) for p in row] for row in rows]
            for a, b in zip(made, made[1:]):
                for j in range(fine):
                    face = (a[j], a[j + 1], b[j + 1], b[j])
                    bm.faces.new(face[::-1] if up > 0 else face)
            bm.normal_update()
            if (bm.faces[:][fine * 3].normal.y > 0) != (up > 0):
                bmesh.ops.reverse_faces(bm, faces=bm.faces)
                bm.normal_update()
            add(bm, mat, smooth=True, dirt=0.25)
        # Side walls, left open at the front.
        a0, a1 = math.tau * g / gores, math.tau * (g + 1) / gores
        middle = (a0 + a1) / 2
        if not (math.pi * 1.32 < middle < math.pi * 1.68):
            for side in (1, -1):
                bm = bmesh.new()
                rows = []
                for k in range(4):
                    row = []
                    for j in range(9):
                        p = edge(a0 + (a1 - a0) * j / 8)
                        fold = 1.0 - 0.012 * (1 + math.sin(j * math.pi / 2)) * (k / 3) - 0.006
                        row.append(bm.verts.new((p.x * fold, eave - 0.05 - (eave - 0.08) * k / 3, p.z * fold)))
                    rows.append(row)
                for a, b in zip(rows, rows[1:]):
                    for j in range(8):
                        face = (a[j], a[j + 1], b[j + 1], b[j])
                        bm.faces.new(face if side > 0 else face[::-1])
                bm.normal_update()
                add(bm, "tent_white", smooth=True, dirt=lambda p: max(0.1, 0.95 - p.y))
        # Poles, guys and stakes.
        p = edge(a0)
        tube((p.x * 0.985, 0, p.z * 0.985), (p.x * 0.985, eave, p.z * 0.985), 0.035, "planks", sides=8)
        if g % 2 == 0:
            out = Vector((p.x, 0, p.z)).normalized() * 1.7
            tube((p.x, eave, p.z), (p.x + out.x, 0.12, p.z + out.z), 0.009, "twine", sides=5, caps=False)
            tube((p.x + out.x * 1.02, -0.05, p.z + out.z * 1.02), (p.x + out.x * 1.05, 0.28, p.z + out.z * 1.05), 0.018, "steel", sides=6)
    for x in poles:
        tube((x, 0, 0), (x, peak + 0.5, 0), 0.07, "planks", radius2=0.05)
        tube((x, peak + 0.5, 0), (x, peak + 0.6, 0), 0.06, "yellow")
    # Bulbs along the eaves and three lamps inside.
    for k in range(72):
        p = edge(math.tau * k / 72)
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=1, radius=0.045)
        bmesh.ops.translate(bm, verts=bm.verts, vec=(p.x * 1.012, eave + 0.02, p.z * 1.012))
        add(bm, "tent_lamp", smooth=True)
    for x in (-4.0, 0.0, 4.0):
        box((0.9, 0.06, 0.16), (x, 3.3, 0), "tent_lamp", bevel=0.01)
    # Trestle tables inside.
    for x in (-4.2, -1.4, 1.4, 4.2):
        box((2.2, 0.04, 0.75), (x, 0.76, 0.6), "tent_white", bevel=0.005, dirt=0.1)
        for s in (-0.9, 0.9):
            bar((x + s, 0, 0.35), (x + s, 0.75, 0.85), 0.04, 0.04, "planks")
            bar((x + s, 0, 0.85), (x + s, 0.75, 0.35), 0.04, 0.04, "planks")
    finish(OUT / "tent.glb", ao=1.2, least={"tent_white": 0.45, "tent_red": 0.45})


# --- Behind the fence ---

def toilet():
    """A portable toilet: moulded panels, a domed roof, a vent and a skid."""
    w, d, h = 1.12, 1.2, 2.1
    for x in (-w / 2 + 0.1, w / 2 - 0.1):
        box((0.1, 0.12, d + 0.06), (x, 0.06, 0), "planks", dirt=0.9)
    box((w, 0.05, d), (0, 0.145, 0), "toilet", bevel=0.01, dirt=0.9)
    low = lambda p: max(0.12, 0.95 - p.y * 0.9)
    for x in (-1, 1):
        box((0.03, h, d - 0.06), (x * (w / 2 - 0.03), 0.17 + h / 2, 0), "toilet", bevel=0.004, cut=0.5, dirt=low)
        for k in range(4):  # moulded ribs
            box((0.03, h - 0.3, 0.07), (x * (w / 2 - 0.012), 0.17 + h / 2, -0.4 + k * 0.265), "toilet", bevel=0.012, cut=0.6, dirt=low)
        for k in range(5):  # louvres
            box((0.012, 0.02, 0.5), (x * (w / 2 + 0.004), 2.0 + k * 0.04, 0), "underside", bevel=0.0)
    box((w - 0.06, h, 0.03), (0, 0.17 + h / 2, d / 2 - 0.03), "toilet", bevel=0.004, cut=0.5, dirt=low)
    for x in (-w / 2 + 0.05, w / 2 - 0.05):
        for z in (-d / 2 + 0.05, d / 2 - 0.05):
            box((0.1, h, 0.1), (x, 0.17 + h / 2, z), "toilet", bevel=0.02, cut=0.6, dirt=low)
    # The door, a hand's width in from the corners, with its latch and sign.
    box((w - 0.24, h - 0.12, 0.035), (0, 0.17 + h / 2, -d / 2 + 0.04), "toilet_door", bevel=0.008, cut=0.5, dirt=low)
    for y in (0.62, 1.38):
        box((w - 0.42, 0.6, 0.014), (0, y, -d / 2 + 0.017), "toilet_door", bevel=0.006, cut=0.4, dirt=low)
    box((0.1, 0.14, 0.04), (w / 2 - 0.22, 1.05, -d / 2 + 0.01), "underside", bevel=0.006)
    box((0.045, 0.03, 0.012), (w / 2 - 0.22, 1.08, -d / 2 - 0.014), "red_lens", bevel=0.002)
    box((0.2, 0.2, 0.006), (0, 1.88, -d / 2 + 0.018), "goods_white", bevel=0.001)
    for y in (0.5, 1.2, 1.95):
        tube((-w / 2 + 0.12, y - 0.06, -d / 2 + 0.015), (-w / 2 + 0.12, y + 0.06, -d / 2 + 0.015), 0.014, "steel", sides=8)
    # Roof that lets the light in.
    bm = bmesh.new()
    rows = []
    for t, y in ((1.04, 2.27), (1.03, 2.33), (0.9, 2.42), (0.6, 2.47), (0.0, 2.48)):
        rows.append([bm.verts.new((sx * w / 2 * t, y, sz * d / 2 * t)) for sx, sz in ((-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0))])
    for a, b in zip(rows, rows[1:]):
        for i in range(8):
            j = (i + 1) % 8
            bm.faces.new((a[j], a[i], b[i], b[j]))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.001)
    bm.normal_update()
    add(bm, "toilet_roof", smooth=True, dirt=0.35)
    tube((0.38, 2.3, 0.45), (0.38, 2.72, 0.45), 0.055, "toilet_roof", sides=14)
    finish(OUT / "toilet.glb", ao=0.7, least={"toilet_door": 0.6, "toilet": 0.6})


def barn():
    """The livestock barn: 20 by 11 m, boarded, a tin roof with a raised ridge and big doors in the end walls."""
    l, w, eave, peak = 20.0, 11.0, 3.6, 6.6
    low = lambda p: max(0.1, 0.9 - p.y * 0.6)
    slope = math.hypot(w / 2, peak - eave)
    # Side walls in boards a hand and a half wide, no two quite alike.
    count = int(l / 0.25)
    for x in (-1, 1):
        for k in range(count):
            z = -l / 2 + (k + 0.5) * l / count
            if k % 16 in (7, 8, 9, 10):  # a window with its shutter up
                box((0.03, 1.15, l / count - 0.012), (x * w / 2, 0.58, z), "barn_red", bevel=0.0, dirt=low)
                box((0.03, eave - 2.25, l / count - 0.012), (x * w / 2, (eave + 2.25) / 2, z), "barn_red", bevel=0.0, dirt=0.1)
                continue
            box((0.03 + 0.012 * (k * 7 % 3), eave - 0.05 * (k * 5 % 2), l / count - 0.012), (x * w / 2, eave / 2, z), "barn_red", bevel=0.0, cut=1.2, dirt=low)
        for g in range(5):
            z = -l / 2 + (g * 16 + 9) * l / count
            box((0.06, 0.09, 1.1), (x * (w / 2 + 0.01), 1.17, z), "goods_white", bevel=0.004)
            box((0.06, 0.09, 1.1), (x * (w / 2 + 0.01), 2.23, z), "goods_white", bevel=0.004)
    # End walls, open in the middle, and the frame that shows inside.
    across = int(w / 0.25)
    for z in (-1, 1):
        for k in range(across):
            x = -w / 2 + (k + 0.5) * w / across
            top = eave + (peak - eave) * (1 - abs(x) / (w / 2)) - 0.05
            foot = 3.3 if abs(x) < 1.9 else 0.0
            box((w / across - 0.012, top - foot, 0.03 + 0.012 * (k * 7 % 3)), (x, (top + foot) / 2, z * l / 2), "barn_red", bevel=0.0, cut=1.2, dirt=low)
        for x in (-1.95, 1.95):
            box((0.14, 3.4, 0.08), (x, 1.7, z * (l / 2 + 0.02)), "goods_white", bevel=0.005, dirt=0.3)
        box((4.04, 0.16, 0.08), (0, 3.38, z * (l / 2 + 0.02)), "goods_white", bevel=0.005, dirt=0.2)
        # The doors stand open against the wall.
        for x in (-3.0, 3.0):
            box((1.9, 3.2, 0.05), (x, 1.68, z * (l / 2 + 0.07)), "barn_red", bevel=0.006, cut=0.9, dirt=low)
            bar((x - 0.85, 0.2, z * (l / 2 + 0.11)), (x + 0.85, 3.1, z * (l / 2 + 0.11)), 0.12, 0.03, "goods_white", dirt=0.3)
    for k in range(6):
        z = -l / 2 + 0.3 + k * (l - 0.6) / 5
        for x in (-w / 2 + 0.12, -2.4, 2.4, w / 2 - 0.12):
            box((0.16, eave + (peak - eave) * (1 - abs(x) / (w / 2)) - 0.1, 0.16), (x, (eave + (peak - eave) * (1 - abs(x) / (w / 2)) - 0.1) / 2, z), "planks", bevel=0.006, cut=1.5, dirt=low)
        bar((-w / 2, eave - 0.06, z), (w / 2, eave - 0.06, z), 0.1, 0.2, "planks")
    # Tin roof, both faces, rusting from its laps.
    for x in (-1, 1):
        for up in (1, -1):
            bm = bmesh.new()
            rows = []
            for k in range(6):
                t = k / 5 * 1.07
                rows.append([bm.verts.new((x * w / 2 * t, peak - (peak - eave) * t + (0.03 if up > 0 else 0.0), -l / 2 - 0.4 + (l + 0.8) * j / 20)) for j in range(21)])
            for a, b in zip(rows, rows[1:]):
                for j in range(20):
                    face = (a[j], a[j + 1], b[j + 1], b[j])
                    bm.faces.new(face if (x > 0) == (up > 0) else face[::-1])
            bm.normal_update()
            if (bm.faces[:][0].normal.y > 0) != (up > 0):
                bmesh.ops.reverse_faces(bm, faces=bm.faces)
                bm.normal_update()

            def fall(bm, layer):
                for face in bm.faces:
                    for loop in face.loops:
                        loop[layer].uv = (loop.vert.co.z, abs(loop.vert.co.x) * slope / (w / 2))
            add(bm, "barn_tin", uv=fall, dirt=0.3)
        for k in range(28):  # standing seams
            z = -l / 2 - 0.35 + k * (l + 0.7) / 27
            bar((x * 0.05, peak + 0.045, z), (x * w / 2 * 1.07, peak - (peak - eave) * 1.07 + 0.045, z), 0.03, 0.035, "barn_tin", bevel=0.0, dirt=0.3)
    # Raised ridge that lets the heat out.
    box((1.3, 0.5, l * 0.6), (0, peak + 0.12, 0), "barn_red", bevel=0.0, cut=1.5)
    for x in (-1, 1):
        box((1.0, 0.04, l * 0.6 + 0.5), (x * 0.45, peak + 0.52, 0), "barn_tin", turn=(0, 0, -x * 24), bevel=0.0, cut=1.5, dirt=0.3)
    box((l * 0 + w - 0.4, 0.02, l - 0.4), (0, 0.012, 0), "straw", bevel=0.0, cut=1.5, dirt=0.6)
    finish(OUT / "barn.glb", ao=2.5, least={"barn_red": 0.55, "barn_tin": 0.6})


def road_wheel(x, y, z, r=0.36, wide=0.2):
    side = 1 if x > 0 else -1
    tube((x - wide / 2, y, z), (x + wide / 2, y, z), r, "rubber", sides=28, dirt=0.6)
    tube((x + side * (wide / 2 - 0.02), y, z), (x + side * (wide / 2 + 0.004), y, z), r * 0.6, "wheel_white", radius2=r * 0.56, sides=24, dirt=0.4)
    tube((x + side * wide / 2, y, z), (x + side * (wide / 2 + 0.035), y, z), 0.05, "steel", sides=12)
    bolts([((x + side * (wide / 2 + 0.008), y + 0.1 * math.sin(math.tau * k / 5), z + 0.1 * math.cos(math.tau * k / 5)), (side, 0, 0)) for k in range(5)], size=0.014)


def box_trailer():
    """An enclosed race trailer, 6 m on two axles, its tongue toward -Z."""
    w, h, l, floor = 2.3, 2.15, 6.0, 0.52
    front, back = -l / 2, l / 2
    low = lambda p: max(0.1, 1.05 - (p.y - floor) * 1.3)
    # Skin in sheets, riveted to posts.
    for x in (-1, 1):
        for k in range(5):
            z = front + (k + 0.5) * l / 5
            box((0.02, h - 0.1, l / 5 - 0.006), (x * w / 2, floor + h / 2, z), "trailer_skin", bevel=0.002, cut=0.6, dirt=low)
            for y in range(12):
                box((0.008, 0.014, 0.014), (x * (w / 2 + 0.012), floor + 0.12 + y * (h - 0.24) / 11, z - l / 10 + 0.03), "aluminium", bevel=0.004)
        box((0.04, 0.09, l + 0.04), (x * (w / 2), floor + h, 0), "aluminium", bevel=0.01, cut=1.0, dirt=0.3)
        box((0.045, 0.14, l + 0.04), (x * (w / 2), floor + 0.03, 0), "aluminium", bevel=0.008, cut=1.0, dirt=0.9)
        box((0.02, 0.18, l), (x * (w / 2 + 0.004), floor + 0.72, 0), "trailer_stripe", bevel=0.002, cut=0.6, dirt=0.4)
        for z in (front + 0.1, 0.0, back - 0.1):
            box((0.02, 0.05, 0.1), (x * (w / 2 + 0.015), floor + 0.04, z), "amber" if z < back - 0.2 else "red_lens", bevel=0.004)
        # Mudguard over the pair.
        for k in range(8):
            a0, a1 = math.pi * k / 8, math.pi * (k + 1) / 8
            p = lambda a: (x * (w / 2 + 0.12), 0.42 + 0.44 * math.sin(a), 0.35 - 0.86 * math.cos(a))
            bar(p(a0), p(a1), 0.26, 0.012, "aluminium", bevel=0.002, dirt=0.7)
        for z in (-0.06, 0.76):
            road_wheel(x * (w / 2 + 0.11), 0.36, z)
    for z in (-0.06, 0.76):
        bar((-w / 2, 0.36, z), (w / 2, 0.36, z), 0.07, 0.07, "steel")
    # Rounded roof, slightly crowned.
    bm = bmesh.new()
    line = [(-w / 2, 0.0), (-w / 2 + 0.05, 0.05), (-w / 4, 0.09), (0, 0.105), (w / 4, 0.09), (w / 2 - 0.05, 0.05), (w / 2, 0.0)]
    rows = [[bm.verts.new((x, floor + h + y, z)) for x, y in line] for z in (front, front / 2, 0, back / 2, back)]
    for a, b in zip(rows, rows[1:]):
        for i in range(len(line) - 1):
            bm.faces.new((a[i], b[i], b[i + 1], a[i + 1]))
    bm.normal_update()
    add(bm, "trailer_skin", smooth=True, dirt=0.45)
    box((0.36, 0.09, 0.36), (0, floor + h + 0.13, -1.2), "toilet_roof", bevel=0.02)
    # Nose, tread plate below; ramp door behind with its bars and hinges.
    box((w, h, 0.03), (0, floor + h / 2, front), "trailer_skin", bevel=0.006, cut=0.6, dirt=low)
    box((w - 0.02, 0.62, 0.012), (0, floor + 0.33, front - 0.02), "aluminium", bevel=0.002, cut=0.6, dirt=0.8)
    box((w - 0.12, h - 0.12, 0.04), (0, floor + h / 2, back + 0.01), "trailer_skin", bevel=0.01, cut=0.6, dirt=low)
    for x in (-0.75, 0.75):
        tube((x, floor + 0.05, back + 0.05), (x, floor + h - 0.08, back + 0.05), 0.014, "galv", sides=8)
        box((0.1, 0.04, 0.05), (x, floor + 1.0, back + 0.06), "galv")
    for x in (-w / 2 + 0.08, w / 2 - 0.08):
        box((0.1, 0.16, 0.03), (x, floor + 0.2, back + 0.035), "red_lens", bevel=0.006)
    # Side door with a step.
    box((0.02, 1.8, 0.78), (w / 2 + 0.014, floor + 1.02, -2.1), "trailer_skin", bevel=0.012, cut=0.6, dirt=low)
    box((0.03, 0.05, 0.14), (w / 2 + 0.035, floor + 1.0, -1.8), "steel")
    box((0.3, 0.03, 0.6), (w / 2 + 0.18, 0.3, -2.1), "galv", dirt=0.9)
    # Tongue, coupler and jack.
    for x in (-0.62, 0.62):
        bar((x, floor - 0.06, front + 0.2), (0, floor - 0.06, front - 1.25), 0.09, 0.06, "steel", dirt=0.7)
    box((0.1, 0.09, 0.26), (0, floor - 0.02, front - 1.34), "steel")
    tube((0, 0.05, front - 0.95), (0, floor + 0.36, front - 0.95), 0.028, "galv", sides=10)
    box((0.2, 0.02, 0.2), (0, 0.02, front - 0.95), "steel", dirt=1.0)
    box((w - 0.1, 0.08, l - 0.1), (0, floor - 0.06, 0), "underside", bevel=0.0, cut=1.2, dirt=0.8)
    finish(OUT / "box_trailer.glb", ao=1.0, least={"trailer_skin": 0.7, "trailer_stripe": 0.7})


def lot_lamp():
    """A work light on a tripod: a caged bulb under a tin shade, 2.6 m up."""
    for k in range(3):
        a = math.tau * k / 3 + 0.4
        tube((0, 0.95, 0), (0.55 * math.cos(a), 0.02, 0.55 * math.sin(a)), 0.013, "galv", sides=8)
        tube((0, 0.4, 0), (0.37 * math.cos(a), 0.32, 0.37 * math.sin(a)), 0.008, "galv", sides=6)
    tube((0, 0.35, 0), (0, 1.6, 0), 0.02, "galv", sides=10)
    tube((0, 1.5, 0), (0, 2.62, 0), 0.014, "galv", sides=10)
    box((0.05, 0.07, 0.05), (0, 1.58, 0), "underside", bevel=0.01)
    tube((0, 2.6, 0), (0, 2.6, -0.3), 0.012, "galv", sides=8)
    tube((0, 2.62, -0.3), (0, 2.54, -0.3), 0.04, "underside", sides=14)
    for up in (1, -1):
        tube((0, 2.56, -0.3), (0, 2.48, -0.3), 0.05 if up > 0 else 0.047, "galv", radius2=0.17 if up > 0 else 0.166, sides=24, caps=False)
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=10, radius=0.055)
    bmesh.ops.scale(bm, vec=(1, 1.25, 1), verts=bm.verts)
    bmesh.ops.translate(bm, vec=(0, 2.475, -0.3), verts=bm.verts)
    add(bm, "tent_lamp", smooth=True)
    for k in range(4):
        a = math.pi * k / 4
        tube((0.07 * math.cos(a), 2.49, -0.3 + 0.07 * math.sin(a)), (0, 2.39, -0.3), 0.003, "galv", sides=5)
    finish(OUT / "lot_lamp.glb", ao=0.3)


def stock_rack():
    """A rack of worn tyres and wheels, for whoever is short of one."""
    for x in (-0.9, 0.9):
        for z in (-0.28, 0.28):
            box((0.05, 1.5, 0.05), (x, 0.75, z), "primer", dirt=0.5)
    for y in (0.3, 1.0):
        for z in (-0.2, 0.2):
            tube((-0.92, y, z), (0.92, y, z), 0.022, "galv", sides=8)
        for k in range(7):
            x = -0.72 + k * 0.235
            lean = 0.03 * math.sin(k * 5.1 + y * 9)
            ring((x, y + 0.31, lean), 0.235, 0.085, "rubber", axis="X", around=26, sides=8, dirt=0.6)
            tube((x - 0.06, y + 0.31, lean), (x + 0.06, y + 0.31, lean), 0.165, "wheel_white" if k % 3 else "steel", sides=18, dirt=0.6)
    finish(OUT / "stock_rack.glb", ao=0.4)


def barrier():
    """A steel crowd barrier, 2.3 m."""
    w, r = 1.12, 0.018
    corners = [(-w, 0.24), (-w, 1.0), (-w + 0.1, 1.1), (w - 0.1, 1.1), (w, 1.0), (w, 0.24), (-w, 0.24)]
    for a, b in zip(corners, corners[1:]):
        tube((*a, 0), (*b, 0), r, "galv", sides=8, dirt=0.3)
    for k in range(1, 18):
        x = -w + k * 2 * w / 18
        tube((x, 0.24, 0), (x, 1.1, 0), 0.007, "galv", sides=5, caps=False, dirt=0.3)
    for x in (-0.75, 0.75):
        bar((x, 0.02, -0.3), (x, 0.02, 0.3), 0.04, 0.012, "galv", dirt=1.0)
        tube((x, 0.02, -0.24), (x, 0.24, 0), 0.014, "galv", sides=6)
        tube((x, 0.02, 0.24), (x, 0.24, 0), 0.014, "galv", sides=6)
    finish(OUT / "barrier.glb", ao=0.3)


def spool():
    """A cable drum lying on its side, some cable left on it."""
    for y in (0.03, 0.63):
        for k in range(6):
            x = -0.5 + k * 0.2
            half = math.sqrt(max(0.02, 0.6 ** 2 - x * x))
            box((0.192, 0.045, half * 2), (x, y, 0), "planks", bevel=0.005, cut=0.5, dirt=0.4)
        for z in (-0.25, 0.25):
            box((1.0, 0.035, 0.12), (0, y + (0.04 if y < 0.3 else -0.04), z), "planks", bevel=0.004, dirt=0.3)
    tube((0, 0.08, 0), (0, 0.6, 0), 0.24, "planks", sides=16)
    for k in range(9):
        ring((0, 0.12 + k * 0.03, 0), 0.33 - 0.02 * (k % 2), 0.017, "rubber", axis="Y", around=28, sides=5)
    finish(OUT / "spool.glb", ao=0.5)


def tote():
    """A thousand litres of water in a cage on a pallet."""
    for x in (-0.42, 0.0, 0.42):
        box((0.14, 0.1, 1.0), (x, 0.06, 0), "planks", dirt=0.9)
    box((1.18, 0.03, 0.98), (0, 0.125, 0), "galv", dirt=0.6)
    box((1.08, 0.94, 0.9), (0, 0.63, 0), "tote", bevel=0.07, segments=3, cut=0.4, dirt=lambda p: max(0.1, 0.8 - p.y))
    tube((0, 1.1, 0), (0, 1.15, 0), 0.1, "goods_red", sides=16)
    for y in (0.2, 0.44, 0.68, 0.92, 1.08):
        for a, b in (((-0.58, -0.48), (0.58, -0.48)), ((0.58, -0.48), (0.58, 0.48)), ((0.58, 0.48), (-0.58, 0.48)), ((-0.58, 0.48), (-0.58, -0.48))):
            tube((a[0], y, a[1]), (b[0], y, b[1]), 0.009, "galv", sides=6, caps=False)
    for k in range(7):
        x = -0.58 + k * 1.16 / 6
        for z in (-0.49, 0.49):
            tube((x, 0.14, z), (x, 1.09, z), 0.009, "galv", sides=6, caps=False)
    for k in range(1, 6):
        z = -0.48 + k * 0.16
        for x in (-0.59, 0.59):
            tube((x, 0.14, z), (x, 1.09, z), 0.009, "galv", sides=6, caps=False)
    tube((0, 0.2, -0.44), (0, 0.2, -0.56), 0.035, "underside", sides=10)
    finish(OUT / "tote.glb", ao=0.5, least={"tote": 0.6})


def cone():
    """A traffic cone with a pale band, run over at least once."""
    box((0.36, 0.03, 0.36), (0, 0.016, 0), "underside", bevel=0.01, dirt=0.9)
    tube((0, 0.03, 0), (0.005, 0.3, 0), 0.125, "cone", radius2=0.075, sides=20, dirt=0.6)
    tube((0.005, 0.3, 0), (0.01, 0.44, 0.0), 0.075, "goods_white", radius2=0.051, sides=20, dirt=0.4)
    tube((0.01, 0.44, 0), (0.02, 0.68, 0.01), 0.051, "cone", radius2=0.018, sides=20, dirt=0.3)
    finish(OUT / "cone.glb", ao=0.2)


def fuel_can():
    """A 20-litre plastic can with a bent spout, knocked about."""
    box((0.17, 0.36, 0.33), (0, 0.185, 0), "goods_red", bevel=0.035, segments=3, dirt=0.6)
    for s in (-1, 1):  # the ribs pressed into its sides
        for turn in (-42, 42):
            box((0.008, 0.3, 0.022), (s * 0.085, 0.19, 0), "goods_red", turn=(turn, 0, 0), bevel=0.003, dirt=0.5)
    for x in (-0.05, 0.05):
        bar((x, 0.36, -0.07), (x, 0.425, -0.05), 0.022, 0.026, "goods_red", bevel=0.005)
        bar((x, 0.36, 0.13), (x, 0.425, 0.11), 0.022, 0.026, "goods_red", bevel=0.005)
        bar((x, 0.425, -0.06), (x, 0.425, 0.12), 0.024, 0.024, "goods_red", bevel=0.007)
    tube((0, 0.35, -0.115), (0, 0.395, -0.125), 0.032, "underside", sides=14)
    tube((0, 0.39, -0.124), (0, 0.5, -0.17), 0.016, "yellow", sides=10)
    tube((0, 0.495, -0.168), (0, 0.54, -0.26), 0.014, "yellow", radius2=0.011, sides=10)
    finish(OUT / "fuel_can.glb", ao=0.25)


def site_fence():
    """A panel of temporary fence on two rubber feet, 2.6 m, its mesh sprung."""
    w, h, r = 1.3, 1.9, 0.02
    for x in (-w, w):
        tube((x, 0.06, 0), (x, h, 0), r, "galv", sides=8, dirt=0.4)
        box((0.18, 0.11, 0.62), (x, 0.055, 0), "rubber", bevel=0.025, segments=2, dirt=1.0)
    for y in (0.2, h - 0.01):
        tube((-w, y, 0), (w, y, 0), r * 0.9, "galv", sides=8, dirt=0.3)
    # Somebody backed into it.
    sprung = lambda x, y: 0.09 * math.exp(-((x - 0.35) / 0.45) ** 2 - ((y - 0.75) / 0.4) ** 2)
    rows = [0.2 + (h - 0.21) * k / 7 for k in range(8)]
    for k in range(1, 26):
        x = -w + 2 * w * k / 26
        for a, b in zip(rows, rows[1:]):
            tube((x, a, sprung(x, a)), (x, b, sprung(x, b)), 0.0025, "galv", sides=3, caps=False, dirt=0.3)
    for y in rows[1:-1]:
        for k in range(8):
            a, b = -w + 2 * w * k / 8, -w + 2 * w * (k + 1) / 8
            tube((a, y, sprung(a, y)), (b, y, sprung(b, y)), 0.0025, "galv", sides=3, caps=False, dirt=0.3)
    finish(OUT / "site_fence.glb", ao=0.3)


# --- Ferris wheel -----------------------------------------------------------

def wheel():
    """The part that turns, about Z."""
    r, spokes = 16.0, 16
    on = lambda a, radius, z: (math.cos(a) * radius, math.sin(a) * radius, z)
    for z in (-1.0, 1.0):
        for radius, thick in ((r, 0.075), (r - 1.5, 0.05), (r * 0.5, 0.045)):
            ring((0, 0, z), radius, thick, "wheel_white", around=64, sides=8)
        for i in range(spokes):
            a = math.tau * i / spokes
            tube(on(a, 0.7, z * 0.9), on(a, r, z), 0.07, "wheel_white", sides=8, caps=False)
            for t in (-1, 1):
                b = a + t * math.tau / spokes / 2
                tube(on(a, r - 1.5, z), on(b, r, z), 0.03, "wheel_white", sides=6, caps=False)
                tube(on(a, r * 0.5, z), on(b, r - 1.5, z), 0.028, "wheel_white", sides=6, caps=False)
    for i in range(spokes):
        a = math.tau * i / spokes
        tube(on(a, r, -1.12), on(a, r, 1.12), 0.05, "steel", sides=10)
        for radius in (r - 1.5, r * 0.5):
            tube(on(a, radius, -1.0), on(a, radius, 1.0), 0.03, "wheel_white", sides=6, caps=False)
        tube(on(a, r - 1.5, -1.0), on(a, r * 0.5, 1.0), 0.016, "galv", sides=5, caps=False)
        tube(on(a, r - 1.5, 1.0), on(a, r * 0.5, -1.0), 0.016, "galv", sides=5, caps=False)
    tube((0, 0, -1.2), (0, 0, 1.2), 0.5, "wheel_red", sides=32)
    for z in (-0.95, 0.95):
        tube((0, 0, z - 0.06), (0, 0, z + 0.06), 0.95, "wheel_red", sides=32)
        bolts([(on(math.tau * k / 24, 0.85, z + math.copysign(0.06, z)), (0, 0, math.copysign(1, z))) for k in range(24)], size=0.03)
    finish(OUT / "wheel.glb", bake=False)


def wheel_frame():
    """Two A-frames of lattice, a platform, stairs and a fence. The hub is 18 m up."""
    hub = 18.0
    for z in (-2.0, 2.0):
        for lean in (-1, 1):
            foot, top = (lean * 7.0, 0.3, z * 1.5), (lean * 0.35, hub, z)
            legs = []
            for dx, dz in ((-0.3, -0.3), (0.3, -0.3), (0.3, 0.3), (-0.3, 0.3)):
                a = (foot[0] + dx, foot[1], foot[2] + dz)
                b = (top[0] + dx * 0.5, top[1], top[2] + dz * 0.5)
                tube(a, b, 0.055, "wheel_white", sides=8, caps=False, rings=6, dirt=lambda p: max(0.0, 0.8 - p.y * 0.5))
                legs.append((a, b))
            mix = lambda leg, t: tuple(p + (q - p) * t for p, q in zip(*leg))
            for k in range(22):
                for s in range(4):
                    m, n = legs[s], legs[(s + 1) % 4]
                    a, b = (m, n) if k % 2 else (n, m)
                    tube(mix(a, k / 22), mix(b, (k + 1) / 22), 0.02, "wheel_white", sides=5, caps=False)
            box((1.4, 0.45, 1.4), (foot[0], 0.15, foot[2]), "concrete", bevel=0.03, dirt=0.8)
        tube((-3.55, 9.3, z * 1.25), (3.55, 9.3, z * 1.25), 0.07, "wheel_white", sides=8)
    tube((0, hub, -2.35), (0, hub, 2.35), 0.22, "steel", sides=20)
    for z in (-2.05, 2.05):
        box((1.1, 0.6, 0.36), (0, hub, z), "wheel_red", bevel=0.05, segments=2)
    box((7.5, 0.12, 5.2), (0, 0.72, 0), "plate", bevel=0.01, cut=1.2, dirt=0.4)
    box((7.4, 0.6, 5.1), (0, 0.36, 0), "wheel_red", bevel=0.01, cut=1.2, dirt=0.7)
    for i in range(4):
        box((1.8, 0.04, 0.3), (0, 0.18 + i * 0.17, 3.7 - i * 0.29), "plate", dirt=0.6)
    for x0, x1 in ((-3.7, -1.0), (1.0, 3.7)):
        for y in (1.2, 1.75):
            tube((x0, y, 2.5), (x1, y, 2.5), 0.022, "galv", sides=8)
        for k in range(4):
            x = x0 + (x1 - x0) * k / 3
            tube((x, 0.78, 2.5), (x, 1.75, 2.5), 0.024, "galv", sides=8)
    # The operator's box, and the motor.
    box((1.1, 2.1, 1.1), (3.0, 1.83, 1.6), "wheel_red", bevel=0.02, cut=0.9, dirt=0.3)
    box((0.8, 0.8, 1.14), (3.0, 2.25, 1.6), "lining_glass", bevel=0.0)
    box((1.3, 0.08, 1.3), (3.0, 2.92, 1.6), "wheel_white", bevel=0.02)
    box((1.4, 0.8, 0.8), (-2.6, 1.18, -1.7), "steel", bevel=0.03, dirt=0.6)
    finish(OUT / "wheel_frame.glb", ao=1.0)


def gondola():
    """Hangs from its axle at the origin."""
    around = 20

    def lathe(profile, mat, dirt=0.1, inside=False):
        bm = bmesh.new()
        rows = [[bm.verts.new((r * math.cos(math.tau * k / around), y, r * 0.85 * math.sin(math.tau * k / around))) for k in range(around)] for r, y in profile]
        for a, b in zip(rows, rows[1:]):
            for k in range(around):
                n = (k + 1) % around
                bm.faces.new((a[k], b[k], b[n], a[n]))
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
        bm.normal_update()
        add(bm, mat, smooth=True, dirt=dirt)

    lathe([(0.0, -2.02), (0.5, -2.0), (0.74, -1.9), (0.86, -1.7), (0.92, -1.25), (0.95, -1.22), (0.95, -1.18), (0.9, -1.17), (0.86, -1.24), (0.8, -1.68), (0.66, -1.84), (0.0, -1.86)], "gondola", 0.25)
    lathe([(1.12, -0.28), (1.13, -0.24), (0.8, -0.05), (0.4, 0.07), (0.0, 0.12)][::1], "gondola")
    lathe([(0.0, 0.08), (0.4, 0.03), (0.8, -0.09), (1.1, -0.27), (1.12, -0.28)], "wheel_white")
    tube((0, -1.86, 0), (0, 0.1, 0), 0.03, "galv")
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        tube((0.9 * math.cos(a), -1.2, 0.76 * math.sin(a)), (0.95 * math.cos(a), -0.18, 0.81 * math.sin(a)), 0.018, "galv", sides=8)
    ring((0, -1.05, 0), 0.24, 0.015, "galv", axis="Y", around=20, sides=6)
    for side in (-1, 1):
        box((0.36, 0.06, 1.1), (side * 0.55, -1.48, 0), "goods_red", bevel=0.02, segments=2)
    bar((0, 0.0, -1.1), (0, 0.0, 1.1), 0.06, 0.06, "steel")
    finish(OUT / "gondola.glb", ao=0.7)


BALE = (0.5, 0.48, 1.05)
GROUND = -0.24  # bales have their middle at 0


def pressed(rng, size=BALE, place=None, strings=(-0.27, 0.27), loose=0.0, straws=260):
    """Pressed straw: bent, sagging, in flakes, with what sticks out of it.
    `loose`: 0 as it left the baler, 1 about to come apart."""
    from mathutils import noise
    place = place or turned()
    own = Vector([rng.uniform(0, 90) for _ in range(3)])
    bend, twist = rng.uniform(-0.05, 0.05), rng.uniform(-0.07, 0.07)
    bulge = rng.uniform(0.015, 0.04) + 0.05 * loose

    def shape(p):
        u = [2 * c / e for c, e in zip(p, size)]
        pinch = sum(math.exp(-((p.z - s) / 0.04) ** 2) for s in strings)
        round_off = 0.085 * max(0, abs(u[0]) * abs(u[1]) - 0.55) / 0.45 + (0.05 if abs(u[2]) > 0.9 else 0.0)
        fat = 1 + bulge * 2 * (1 - u[2] ** 2) - 0.06 * pinch - round_off * (0.6 + loose)
        # The baler packs it in flakes a hand wide, none quite as the next.
        flake = math.floor((p.z + own.x) / 0.085)
        slip = Vector((noise.noise(Vector((flake * 3.7, own.y, 0))), noise.noise(Vector((flake * 3.7, own.z, 5))), 0)) * (0.022 + 0.05 * loose)
        rough = noise.noise_vector(p * 9 + own) * 0.022 + noise.noise_vector(p * 31 + own) * 0.011
        q = Vector((p.x * fat, p.y * fat, p.z)) + slip + rough * (1 + loose)
        q.x += bend * u[2] ** 2
        turn = twist * u[2]
        q = Vector((q.x * math.cos(turn) - q.y * math.sin(turn), q.x * math.sin(turn) + q.y * math.cos(turn), q.z))
        q.y -= 0.02 * (1 + loose) * (u[1] + 1) * (1 - u[0] ** 2) * 0.5  # sags on top
        return q
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    subdivide(bm, 0.075)
    for v in bm.verts:
        v.co = shape(v.co.copy())
    bm.normal_update()
    add(bm, "hay", place, smooth=True, dirt=lambda p: 0.7 * max(0.0, 1 - (p.y - GROUND) / 0.16) if p.y < 0 else 0.0)
    for z in strings:
        hw, hh = size[0] / 2, size[1] / 2
        loop = [(-hw, -hh), (0, -hh), (hw, -hh), (hw, 0), (hw, hh), (0, hh), (-hw, hh), (-hw, 0)]
        loop = [place @ (shape(Vector((x * 0.97, y * 0.97, z))) * 1.015) for x, y in loop]
        for a, b in zip(loop, loop[1:] + loop[:1]):
            tube(a, b, 0.0035, "twine", sides=4, caps=False)
    bm = bmesh.new()
    for _ in range(int(straws * (1 + loose))):
        axis = rng.choice((0, 0, 1, 1, 1, 2))
        side = rng.choice((-1, 1)) if axis != 1 else 1
        p = [rng.uniform(-e / 2, e / 2) * 0.98 for e in size]
        p[axis] = side * size[axis] / 2 * 0.95
        out = [rng.uniform(-1, 1) for _ in range(3)]
        out[axis] = side * rng.uniform(0.08, 0.7)
        strand(bm, rng, shape(Vector(p)), Vector(out).normalized() * rng.uniform(0.05, 0.15))
    bm.normal_update()
    add(bm, "straws", place)


def strand(bm, rng, a, way, thick=0.0022):
    wide = way.cross(Vector([rng.uniform(-1, 1) for _ in range(3)])).normalized() * thick
    bm.faces.new([bm.verts.new(q) for q in (a - wide, a + wide, a + way + wide, a + way - wide)])


def strewn(rng, middle, radius, count, floor=GROUND):
    """Loose straw on the ground, thick in the middle."""
    bm = bmesh.new()
    for _ in range(count):
        out, turn = radius * rng.random() ** 0.8, rng.uniform(0, math.tau)
        a = Vector((middle[0] + out * math.cos(turn), floor + rng.uniform(0.004, 0.02) + 0.03 * max(0.0, 1 - out / radius * 2), middle[1] + out * math.sin(turn)))
        way = Vector((rng.uniform(-1, 1), rng.uniform(-0.06, 0.1), rng.uniform(-1, 1))).normalized() * rng.uniform(0.06, 0.2)
        wide = Vector((-way.z, 0, way.x)).normalized() * rng.uniform(0.0018, 0.0034)
        bm.faces.new([bm.verts.new(q) for q in (a - wide, a + way - wide, a + way + wide, a + wide)])
    bm.normal_update()
    add(bm, "straws")


def heap(rng, middle, size, high, floor=GROUND, straws=300):
    """A low pile of loose straw."""
    from mathutils import noise
    own = Vector((rng.uniform(0, 50), 0, rng.uniform(0, 50)))
    bm = bmesh.new()
    rings, around = 7, 26
    rows = []
    for i in range(rings + 1):
        r = i / rings
        row = []
        for j in range(around):
            way = Vector((math.cos(j * math.tau / around), 0, math.sin(j * math.tau / around)))
            edge = 1 + 0.45 * noise.noise(way * 1.6 + own)
            at = Vector((way.x * size[0] * r * edge, 0, way.z * size[1] * r * edge))
            up = high * (1 - r * r) ** 1.3 * (1 + 0.7 * noise.noise(at * 6 + own)) + 0.03 * noise.noise(at * 22 + own) * (1 - r)
            row.append(bm.verts.new((middle[0] + at.x, floor + max(0.0, up) - 0.015 * r, middle[1] + at.z)))
        rows.append(row)
    for low, out in zip(rows, rows[1:]):
        for j in range(around):
            k = (j + 1) % around
            bm.faces.new((low[j], low[k], out[k], out[j]))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.normal_update()
    add(bm, "hay", smooth=True, dirt=0.2)
    strands = bmesh.new()
    for _ in range(straws):
        r, turn = math.sqrt(rng.random()), rng.uniform(0, math.tau)
        at = Vector((middle[0] + size[0] * r * math.cos(turn), floor + high * (1 - r * r) ** 1.3 + 0.01, middle[1] + size[1] * r * math.sin(turn)))
        strand(strands, rng, at, Vector((rng.uniform(-1, 1), rng.uniform(-0.1, 0.45), rng.uniform(-1, 1))).normalized() * rng.uniform(0.06, 0.18))
    strands.normal_update()
    add(strands, "straws")


def bale():
    """Half a metre by 1.05: pressed straw, two strings, and what sticks out."""
    pressed(random.Random(8))
    finish(OUT / "bale.glb", ao=0.3)


def bale_loose():
    """One of its strings has gone, and that end has fanned out."""
    rng = random.Random(31)
    pressed(rng, strings=(-0.25,), loose=0.55)
    strewn(rng, (0.05, 0.55), 0.5, 160)
    finish(OUT / "bale_loose.glb", ao=0.3)


def bale_open():
    """Broken open: a stump, flakes fallen over like books, and a heap."""
    rng = random.Random(12)
    pressed(rng, size=(0.5, 0.46, 0.42), place=turned((0, -0.01, -0.32), (3, 4, 0)), strings=(), loose=0.6, straws=160)
    for k, (x, y, z, lean, turn) in enumerate(((0.02, -0.035, 0.02, 24, 5), (-0.03, -0.085, 0.2, 48, -8), (0.05, -0.165, 0.46, 78, 14))):
        pressed(rng, size=(0.48, 0.45, 0.09), place=turned((x, y, z), (lean, turn, rng.uniform(-6, 6))), strings=(), loose=0.5, straws=90)
    heap(rng, (0.12, 0.62), (0.42, 0.36), 0.13)
    strewn(rng, (0.05, 0.4), 1.05, 520)
    finish(OUT / "bale_open.glb", ao=0.3)


def bales_tarped():
    """Three of them under a tarpaulin: it hangs in folds, hollow where nothing
    holds it up, and two ropes pull it in."""
    from mathutils import noise
    rng = random.Random(5)
    for x, y in ((-0.26, 0), (0.27, 0), (-0.31, 0.455)):
        pressed(rng, place=turned((x, y, 0), (0, rng.uniform(-3, 3), 0)), straws=0)
    half, around, rings = (0.6, 0.63), 168, 34
    ropes = (-0.25, 0.29)

    def over(x, z):
        """How high it lies, taut from the upper bale down to the lower."""
        t = min(1, max(0, (x - 0.1) / 0.34))
        y = 0.765 + (0.285 - 0.765) * (0.35 * t + 0.65 * t * t * (3 - 2 * t))
        return y - 0.03 * math.exp(-((x - 0.14) / 0.1) ** 2) * math.cos(z * 2.2)
    bm = bmesh.new()
    rows = []
    for i in range(rings + 1):
        t = i / rings
        row = []
        for j in range(around):
            turn = j * math.tau / around
            c, s = math.cos(turn), math.sin(turn)
            edge = 1 / (abs(c) ** 5 + abs(s) ** 5) ** 0.2
            x, z = c * edge * half[0], s * edge * half[1]
            r = min(1, t / 0.45)
            at = Vector((x * r, 0, z * r))
            at.y = over(at.x, at.z) - 0.05 * r ** 10
            # Creases run out from the middle and deepen down the sides.
            fold = 1 - 2 * abs(noise.noise(Vector((c * 3.1, s * 3.1, 4)))) ** 0.7 * 1.6
            fine = 1 - 2 * abs(noise.noise(Vector((c * 8, s * 8, 2 + t)))) ** 0.8 * 1.5
            d = max(0, (t - 0.45) / 0.55)
            if d > 0:
                hem = -0.1 + 0.16 * noise.noise(Vector((c * 1.3, s * 1.3, 8))) + 0.04 * fold
                out = 1 + (0.03 + 0.1 * fold + 0.03 * fine) * d ** 0.7 + 0.1 * d * d * abs(c * s) * 2
                at = Vector((x * out, over(x, z) * (1 - d) - 0.05 * (1 - d) + hem * d, z * out))
            at.y += (0.014 * fold + 0.008 * fine) * r * (1 - d)
            tied = max(math.exp(-((at.z - q) / 0.05) ** 2) for q in ropes)
            at.x *= 1 - 0.05 * tied * d
            at.y -= 0.016 * tied * (1 - d)
            at += noise.noise_vector(at * 7) * 0.014 + noise.noise_vector(at * 21) * 0.005
            at.y = max(at.y, GROUND + 0.02)
            row.append(bm.verts.new(at))
        rows.append(row)
    for low, out in zip(rows, rows[1:]):
        for j in range(around):
            k = (j + 1) % around
            bm.faces.new((low[j], low[k], out[k], out[j]))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    add(bm, "tarpaulin", smooth=True, dirt=lambda p: 0.35 * max(0.0, 1 - (p.y + 0.1) / 0.3))
    for z in ropes:
        for side in (-1, 1):
            way = [(side * x, over(side * x, z) + 0.016 - 0.012 * (x / 0.5) ** 8, z) for x in (0, 0.1, 0.18, 0.26, 0.34, 0.42, 0.5)]
            way += [(side * 0.61, over(side * 0.58, z) - 0.06, z), (side * 0.645, -0.04, z), (side * 0.67, GROUND, z + 0.03 * side)]
            for a, b in zip(way, way[1:]):
                tube(a, b, 0.006, "twine", sides=5, caps=False)
    strewn(rng, (0, 0), 1.1, 420)
    finish(OUT / "bales_tarped.glb", ao=0.4)


def straw_litter():
    """What's left where one lay."""
    rng = random.Random(3)
    heap(rng, (0.1, -0.2), (0.5, 0.62), 0.05, floor=0.0, straws=160)
    strewn(rng, (0, 0), 1.25, 900, 0.0)
    strewn(rng, (0.35, 0.5), 0.5, 260, 0.0)
    finish(OUT / "straw_litter.glb", bake=False)


# --- What people came in: no make in particular, from when cars were square ---

def clod():
    """A lump of clay about a metre across, worn round."""
    from mathutils import noise
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=4, radius=0.5)
    for v in bm.verts:
        p = v.co.normalized()
        out = 0.42 + 0.17 * noise.noise(p * 1.4 + Vector((3.1, 0, 0))) + 0.09 * noise.noise(p * 3.7) + 0.05 * noise.noise(p * 9.0) + 0.03 * noise.noise(p * 19.0)
        v.co = Vector((p.x * out, p.y * out * 0.8, p.z * out)) * 1.1
    add(bm, "concrete", smooth=True)
    finish(OUT / "clod.glb", bake=False)


def litter():
    """A paper cup on its side and a napkin, dropped between the rows."""
    tube((-0.06, 0.042, 0), (0.055, 0.036, 0), 0.041, "goods_white", radius2=0.029, sides=12, caps=False)
    tube((-0.02, 0.0405, 0), (0.02, 0.0385, 0), 0.0385, "goods_red", radius2=0.0345, sides=12, caps=False)
    bm = bmesh.new()
    rng = random.Random(5)
    grid = [[bm.verts.new((0.14 + i * 0.035, 0.004 + rng.uniform(0, 0.022), -0.02 + j * 0.035)) for i in range(5)] for j in range(5)]
    for j in range(4):
        for i in range(4):
            bm.faces.new((grid[j][i], grid[j + 1][i], grid[j + 1][i + 1], grid[j][i + 1]))
    bm.normal_update()
    add(bm, "goods_white")
    finish(OUT / "litter.glb", bake=False)


def litter_mixed():
    """What else gets left: a trodden can, a bottle, a popcorn bag and ends."""
    rng = random.Random(9)
    tube((-0.1, 0.026, 0.02), (0.005, 0.03, 0.05), 0.029, "galv", sides=12)
    tube((-0.104, 0.026, 0.019), (-0.1, 0.026, 0.02), 0.025, "galv", sides=12)
    tube((0.1, 0.031, -0.05), (0.2, 0.031, 0.05), 0.03, "bottle", sides=12)
    tube((0.2, 0.031, 0.05), (0.235, 0.031, 0.085), 0.029, "bottle", radius2=0.012, sides=12)
    tube((0.235, 0.031, 0.085), (0.26, 0.031, 0.11), 0.012, "bottle", sides=8)
    # The bag, flat and crumpled.
    bm = bmesh.new()
    grid = [[bm.verts.new((-0.03 + i * 0.026 + rng.uniform(-0.006, 0.006), 0.004 + rng.uniform(0, 0.03) * (1 - abs(i - 3) / 4), -0.24 + j * 0.03)) for i in range(7)] for j in range(7)]
    for j in range(6):
        for i in range(6):
            bm.faces.new((grid[j][i], grid[j + 1][i], grid[j + 1][i + 1], grid[j][i + 1]))
    bm.normal_update()
    add(bm, "goods_red")
    for _ in range(14):
        x, z = rng.uniform(-0.2, 0.25), rng.uniform(-0.28, 0.2)
        box((0.013, 0.01, 0.012), (x, 0.005, z), "goods_white", turn=(rng.uniform(0, 90), rng.uniform(0, 360), 0), bevel=0.004)
    for _ in range(5):
        x, z, a = rng.uniform(-0.25, 0.3), rng.uniform(-0.3, 0.25), rng.uniform(0, 6.28)
        tube((x, 0.004, z), (x + 0.028 * math.cos(a), 0.004, z + 0.028 * math.sin(a)), 0.004, "goods_white", sides=6)
    finish(OUT / "litter_mixed.glb", bake=False)


MODELS = {name: made for name, made in list(globals().items()) if callable(made) and name in {"trailer", "ramp", "tongue", "stand_bay", "stand_aisle", "stand_end", "roof_bay", "tower", "tower_head", "fence_post", "rail",
                                                                         "booth", "wheel", "wheel_frame", "gondola", "bale", "bale_loose", "bale_open", "bales_tarped", "straw_litter",
                                                                         "clod", "litter", "litter_mixed", "press_box", "pennant", "tent", "toilet", "box_trailer", "barrier", "spool", "lot_lamp", "stock_rack", "tote", "cone", "fuel_can", "site_fence", "barn"}}

MODELS.update(parked_cars.builders(lambda: OUT))

if __name__ == "__main__":
    given = sys.argv[sys.argv.index("--") + 1:]
    OUT = pathlib.Path(given[0])
    OUT.mkdir(parents=True, exist_ok=True)
    for name in given[1:] or MODELS:
        reset()
        MODELS[name]()
