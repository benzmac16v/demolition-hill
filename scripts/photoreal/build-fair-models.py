# SPDX-License-Identifier: GPL-3.0-or-later
"""Models of the trackside for the photoreal trial.

Usage: blender -b -P build-fair-models.py -- <game/assets/photoreal/fair/models> [names...]
"""
import math
import pathlib
import random
import sys

import bmesh

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from fairkit import *  # noqa: E402,F403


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


MODELS = {name: made for name, made in list(globals().items()) if callable(made) and getattr(made, "__module__", "") == "__main__"}

if __name__ == "__main__":
    given = sys.argv[sys.argv.index("--") + 1:]
    OUT = pathlib.Path(given[0])
    OUT.mkdir(parents=True, exist_ok=True)
    for name in given[1:] or MODELS:
        reset()
        MODELS[name]()
