# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/coupe.glb: the photoreal coupe.

    blender -b -P scripts/photoreal/coupe_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import coupe_shape as C  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from car_mesh import *  # noqa: E402,F403
from chrome_mesh import *  # noqa: E402,F403


def trim():
    handles()
    side_lamp("WingF", -2.330, 0.020, (0.060, 0.105), AMBER)
    side_lamp("WingR", 2.330, -0.020, (0.060, 0.105), RED)
    side_strip(-0.300, [("WingF", -1.000, S.DOOR_FRONT - 0.008), ("Body", S.DOOR_FRONT + 0.008, 0.805), ("WingR", 0.826, 0.985)], 0.017)
    sill_strip(-1.000, 0.990, -0.452, 0.024)
    # Bright frames round the slots in the wing.
    for at in C.LOUVRES:
        ring = S.rounded([[at - 0.014, -0.138], [at + 0.014, -0.138], [at + 0.014, -0.012], [at - 0.014, -0.012]], 0.008, 3)
        p, n = outline_on(S.side, ring, right)
        sweep(half["WingF"], p, n, [[-0.002, -0.004], [0.005, -0.003], [0.006, 0.0], [0.004, 0.004], [-0.002, 0.004]], CHROME, True)
    # A medallion behind the opera window.
    at, n = outline_on(S.cab_side, np.array([[1.205, S.cab_y(0.34)]]), right)
    disc(half["Cabin"], at[0] - n[0] * 0.002, n[0], 0.024, 0.005, CHROME, 20, 0.003)
    disc(half["Cabin"], at[0], n[0], 0.016, 0.006, (0.10, 0.012, 0.012, 0.6), 18, 0.002)
    # A bright band over the roof between the two windows.
    section = [[-0.002, -0.021], [0.004, -0.021], [0.006, -0.016], [0.006, 0.016], [0.004, 0.021], [-0.002, 0.021]]
    fs = np.linspace(0.055, 0.915, 9)
    p, n = outline_on(S.cab_side, np.stack([0.870 - 0.080 * fs, S.cab_y(fs)], 1), right)
    sweep(half["Cabin"], p, n, section, CHROME)
    xs = np.linspace(-0.735, 0.735, 25)
    p, n = normals_of(S.roof, xs, np.full(25, 0.796), up)
    sweep(parts["Cabin"], p, n, section, CHROME)


def bumpers():
    section = pressed_section(0.074)
    bumper(-1, 2.725, 0.965, 0.24, -0.230, section, strip=0.004, guards=(0.265,), guard_high=0.180, bow=0.020, filler=0.105)
    bumper(1, 2.725, 0.970, 0.24, -0.230, section, strip=0.004, guards=(0.300,), guard_high=0.180, filler=0.105)
    number_plate(parts["Fittings"], S.face(1)(np.array([0.0]), np.array([0.050]))[0] + [0, 0, 0.026])
    # Fog lamps hang under the front one.
    for side_ in (-1, 1):
        at = np.array([0.520 * side_, -0.352, -2.640])
        tube(parts["FrontBumper"], [at + [0, 0.085, 0.030], at + [0, 0.030, 0.030]], 0.008, STEEL, 8)
        disc(parts["FrontBumper"], at + [0, 0, 0.055], [0, 0, -1], 0.056, 0.055, DULL, 22)
        disc(parts["FrontBumperLamps"], at, [0, 0, -1], 0.050, 0.004, AMBER[:3] + (0.05,), 22, 0.010)
        parts["FrontBumperLamps"].uv = [np.broadcast_to(np.asarray(PLAIN_LENS, float), (len(p), 2)) for p in parts["FrontBumperLamps"].p]


def front():
    for side_ in (-1, 1):
        round_lamp(side_, C.LAMP, C.LAMP_RADIUS, (-0.068, 0.164))
        x0, x1, y0, y1 = C.TURN_LAMP
        lens(-1, side_, (x0 + x1) / 2, (y0 + y1) / 2, (0.045, 0.082), TURN, 0.012, 0.012)
        for y in (0.004, 0.047, 0.090):
            bar(-1, (x0 + 0.004) * side_, (x1 - 0.004) * side_, y, y, [[-0.014, -0.003], [0.004, -0.003], [0.006, 0.0], [0.004, 0.003], [-0.014, 0.003]], back=0.002, steps=3)
    # The radiator shell: a deep bright surround standing well off the nose.
    wide, low, high = C.GRILLE
    upright_bars(wide - 0.012, low + 0.010, high - 0.010, 17, CHROME, seed=3, back=-0.016, thick=0.0026, dents=((0.07, 0.026, 0.040),), snapped=(5,))
    radiator(parts["Fittings"], wide)
    ring = lambda grow, r: S.rounded([[-wide - grow, low - grow], [wide + grow, low - grow], [wide + grow, high + grow * 0.6], [-wide - grow, high + grow * 0.6]], r, 4)
    shell = ring(0.008, 0.018)
    p = S.face(-1)(shell[:, 0], shell[:, 1])
    sweep(parts["Fittings"], p, np.tile([0, 0, -1.0], (len(p), 1)), [[-0.02, -0.018], [0.028, -0.018], [0.042, -0.010], [0.045, 0.0], [0.040, 0.010], [0.026, 0.014], [-0.02, 0.014]], CHROME, True)
    hood_lip(0.720, tall=0.006)
    hood_spear(-2.52, -0.72)
    # The ornament that stood on it: a hoop on a spring, bent back.
    at = S.top(np.array([0.0]), np.array([-2.495]))[0]
    block(parts["Hood"], (0.026, 0.012, 0.070), at + [0, 0.008, 0], CHROME, 0.005)
    a = np.linspace(0, 2 * np.pi, 15)[:-1]
    hoop = at + np.stack([np.cos(a) * 0.021, 0.045 + np.sin(a) * 0.026, 0.014 + 0.5 * np.sin(a) * 0.026], 1)
    sweep(parts["Hood"], hoop, np.tile([0, -0.45, -0.9], (14, 1)), [[-0.002, -0.003], [0.002, -0.003], [0.002, 0.003], [-0.002, 0.003]], CHROME, True)
    wipers(((-0.60, -0.08), (0.02, 0.54)))
    aerial(-1.05, 0.845)


def rear():
    x0, x1, y0, y1 = C.BLADE
    for side_ in (-1, 1):
        middle = (x0 + x1) / 2
        lens(1, side_, middle, 0.100, (0.043, 0.106), TAILLIGHT, 0.006, 0.014)
        lens(1, side_, middle, -0.040, (0.043, 0.029), REVERSE, 0.010, 0.008)
        bar(1, x0 * side_, x1 * side_, -0.009, -0.009, [[-0.030, -0.003], [0.006, -0.003], [0.008, 0.0], [0.006, 0.003], [-0.030, 0.003]], back=-0.004, steps=3)
        bar(1, middle * side_, middle * side_, 0.000, y1 - 0.004, [[-0.030, -0.0035], [0.012, -0.003], [0.015, 0.0], [0.012, 0.003], [-0.030, 0.0035]], back=-0.004, steps=3)
    # Ribs of bright trim across the panel between them.
    for y in np.linspace(-0.030, 0.172, 7):
        for side_ in (-1, 1):
            bar(1, 0.185 * side_, 0.680 * side_, y, y, [[-0.010, -0.005], [-0.002, -0.004], [0.001, 0.0], [-0.002, 0.004], [-0.010, 0.005]], ARGENT, back=0.0, steps=7)
    for y in (-0.046, 0.188):
        bar(1, -0.690, 0.690, y, y, [[-0.004, -0.004], [0.004, -0.004], [0.006, 0.0], [0.004, 0.004], [-0.004, 0.004]], back=0.0, steps=19)
    for side_ in (-1, 1):
        bar(1, 0.690 * side_, 0.690 * side_, -0.046, 0.188, [[-0.004, -0.004], [0.004, -0.004], [0.006, 0.0], [0.004, 0.004], [-0.004, 0.004]], back=0.0, steps=3)
    tailpipe(0.55, -0.445, 2.680)


build_side()
build_top()
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
build_mirror(-0.22)
wheels = {"WheelRally": Part()}
build_wheel(wheels["WheelRally"], False, rally_face)
finish("Demo Hill coupe_mesh.py", wheels)
