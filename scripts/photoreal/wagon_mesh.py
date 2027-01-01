# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/wagon.glb: the photoreal station wagon.

    blender -b -P scripts/photoreal/wagon_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wagon_shape as G  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from car_mesh import *  # noqa: E402,F403
from chrome_mesh import *  # noqa: E402,F403

BIRCH = (0.200, 0.128, 0.062, 0.6)     # the pale frame round the printed wood, yellowed
# The wood itself is drawn by car_paint_photo.gdshader: PhotorealCar.BODIES has
# the same limits.
WOOD = (-2.420, -0.285, 0.128, 0.640)  # from, foot, top, half its width on the tailgate


def frame():
    """The moulding that hides the edge of the wood."""
    section = [[-0.003, -0.015], [0.006, -0.015], [0.011, -0.009], [0.012, 0.0], [0.011, 0.009], [0.006, 0.015], [-0.003, 0.015]]
    gap = S.rear_door_gap()
    seam = lambda y: float(np.interp(-y, -gap[:, 1], gap[:, 0]))
    far = S.END - 0.070
    for y in (WOOD[1], WOOD[2]):
        runs = [("WingF", WOOD[0] - 0.015, S.DOOR_FRONT - 0.006), ("Body", S.DOOR_FRONT + 0.006, S.DOOR_MIDDLE - 0.006), ("Body", S.DOOR_MIDDLE + 0.006, seam(y) - 0.006), ("WingR", seam(y) + 0.006, far)]
        if y < 0:
            lo, hi = S.AXLES[0] - 0.455, S.AXLES[0] + 0.455
            runs = [("WingF", WOOD[0] - 0.015, lo), ("WingF", hi, S.DOOR_FRONT - 0.006), runs[1], ("Body", S.DOOR_MIDDLE + 0.006, S.AXLES[1] - 0.490), ("WingR", S.AXLES[1] + 0.455, far)]
        for name, a, b in runs:
            zs = np.linspace(a, b, max(3, int((b - a) / 0.06)))
            p, n = outline_on(S.side, np.stack([zs, np.full(len(zs), y)], 1), right)
            sweep(half[name], p, n, section, BIRCH)
    for z, name in ((WOOD[0], "WingF"), (far, "WingR")):
        ys = np.linspace(WOOD[1], WOOD[2], 14)
        p, n = outline_on(S.side, np.stack([np.full(14, z), ys], 1), right)
        sweep(half[name], p, n, section, BIRCH)
    # And on the tailgate.
    wide = WOOD[3]
    ring = S.rounded([[-wide, -0.150], [wide, -0.150], [wide, WOOD[2]], [-wide, WOOD[2]]], 0.012, 3)
    ring = spaced(ring, 0.07, True)
    p, n = outline_on(S.face(1), ring, toward(1))
    sweep(parts["Fittings"], p, n, section, BIRCH, True)


def trim():
    frame()
    sill_strip(-1.050, 1.050, -0.462, 0.022)
    handles()
    side_lamp("WingR", 2.560, 0.215, (0.034, 0.070), RED)
    side_lamp("WingF", -2.545, 0.055, (0.130, 0.080), AMBER)
    load_floor(0.95, 2.58, -0.070, 0.86)
    roof_rack(0.560, 0.640, 2.280, (0.72, 1.46, 2.20), (0.90, 2.02))
    # Rubber along the foot of the load bay's glass, and the gate's hinges.
    for side_ in (-1, 1):
        at = S.face(1)(np.array([0.50 * side_]), np.array([G.GATE[1]]))[0]
        tube(parts["Fittings"], [at + [-0.045, 0, 0.006], at + [0.045, 0, 0.006]], 0.009, STEEL, 8)


def bumpers():
    section = pressed_section(0.084)
    bumper(-1, 2.800, 0.985, 0.20, -0.218, section, strip=0.010, guards=(0.385,), filler=0.075, turn=(0.640, -0.105, 0.075))
    bumper(1, 2.800, 0.985, 0.20, -0.218, section, strip=0.010, guards=(0.420,), filler=0.075)
    # A step for reaching the roof, its ribs worn smooth.
    block(parts["RearBumper"], (0.62, 0.010, 0.060), np.array([0.0, -0.131, 2.772]), DULL, 0.003)
    for x in np.linspace(-0.29, 0.29, 15):
        block(parts["RearBumper"], (0.010, 0.006, 0.050), np.array([x, -0.125, 2.772]), DULL, 0.002)


def front():
    wide, low, high = G.NOSE
    for side_ in (-1, 1):
        for x, y in G.LAMPS:
            cell = (G.CRATE + 0.010, wide - 0.010, 0.023 if y > 0 else low + 0.006, high - 0.006 if y > 0 else 0.023)
            square_lamp(side_, x, y, cell, (0.079, 0.050))
        bar(-1, (G.CRATE + 0.004) * side_, (G.CRATE + 0.004) * side_, low + 0.004, high - 0.004, [[-0.03, -0.006], [0.004, -0.006], [0.007, 0.0], [0.004, 0.006], [-0.03, 0.006]], steps=3)
    # An egg crate: cells as wide as a fist, one corner of it kicked in.
    reach = G.CRATE - 0.004
    push = lambda x, y: 0.034 * np.exp(-((x - 0.34) / 0.09) ** 2 - ((y + 0.02) / 0.09) ** 2) + 0.010 * np.exp(-((x + 0.20) / 0.05) ** 2)
    fin = [[-0.016, -0.0016], [0.0, -0.0022], [0.0024, 0.0], [0.0, 0.0022], [-0.016, 0.0016]]
    for x in np.linspace(-reach, reach, 23)[1:-1]:
        ys = np.linspace(low + 0.006, high - 0.006, 7)
        p = S.face(-1)(np.full(7, x) + 0.3 * push(x, ys), ys) + np.stack([0 * ys, 0 * ys, 0.014 + push(x, ys)], 1)
        sweep(parts["Fittings"], p, np.tile([0, 0, -1.0], (7, 1)), fin, CHROME, caps=False)
    for y in np.linspace(low, high, 7)[1:-1]:
        xs = np.linspace(-reach, reach, 31)
        p = S.face(-1)(xs, np.full(31, y)) + np.stack([0 * xs, 0 * xs, 0.013 + push(xs, y)], 1)
        sweep(parts["Fittings"], p, np.tile([0, 0, -1.0], (31, 1)), fin, CHROME, caps=False)
    radiator(parts["Fittings"], reach)
    # An upright badge over it, blank.
    at = S.top(np.array([0.0]), np.array([-S.U_END + 0.050]))[0]
    block(parts["Hood"], (0.022, 0.050, 0.014), at + [0, 0.022, 0], CHROME, 0.005)
    hood_lip(0.785)
    hood_spear(-2.60, -1.18, 0.007)
    wipers(((-0.62, -0.08), (0.02, 0.56)))
    aerial(-1.35, 0.875)


def rear():
    x0, x1, y0, y1 = G.CORNER
    middle, across = (x0 + x1) / 2, (x1 - x0) / 2 - 0.006
    for side_ in (-1, 1):
        lens(1, side_, middle, 0.146, (across, 0.073), TAILLIGHT, 0.010, 0.014)
        lens(1, side_, middle, 0.030, (across, 0.038), REVERSE, 0.012, 0.010)
        lens(1, side_, middle, -0.058, (across, 0.045), TAILLIGHT, 0.010, 0.012)
        for y in (0.070, -0.010):
            bar(1, (x0 + 0.004) * side_, (x1 - 0.004) * side_, y, y, [[-0.025, -0.003], [0.004, -0.003], [0.006, 0.0], [0.004, 0.003], [-0.025, 0.003]], steps=3)
    number_plate(parts["Fittings"], S.face(1)(np.array([0.0]), np.array([-0.010]))[0] + [0, 0, 0.008])
    # The gate's handle and lock.
    at = S.face(1)(np.array([0.0]), np.array([0.190]))[0]
    block(parts["Fittings"], (0.170, 0.030, 0.012), at, CHROME, 0.005)
    block(parts["Fittings"], (0.130, 0.014, 0.020), at + [0, 0.002, 0.008], CHROME, 0.006)
    disc(parts["Fittings"], at + [0.120, -0.002, -0.002], [0, 0, 1], 0.012, 0.007, CHROME, 14, 0.002)
    tailpipe(0.55, -0.455, 2.740)


build_side()
build_top()
cowl(((S.U_END, 1),))
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
build_mirror(-0.63)
wheels = {"WheelCover": Part()}
build_wheel(wheels["WheelCover"], True)
finish("Demo Hill wagon_mesh.py", wheels)
