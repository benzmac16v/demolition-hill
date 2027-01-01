# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/fleet.glb: the photoreal fleet car.

    blender -b -P scripts/photoreal/fleet_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fleet_shape as F  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from car_mesh import *  # noqa: E402,F403
from chrome_mesh import *  # noqa: E402,F403


def trim():
    side_strip(-0.140, [("WingF", -2.47, -1.925), ("WingF", -0.990, S.DOOR_FRONT - 0.008), ("Body", S.DOOR_FRONT + 0.008, S.DOOR_MIDDLE - 0.006), ("Body", S.DOOR_MIDDLE + 0.006, 0.965), ("WingR", 1.940, 2.49)], 0.022)
    sill_strip(-0.985, 0.985, -0.462, 0.022)
    handles()
    # The parking lamp folds round the corner of the wing, tall and narrow.
    side_lamp("WingF", -2.495, 0.040, (0.205, 0.085), AMBER)
    side_lamp("WingR", 2.430, 0.060, (0.050, 0.120), RED)
    # Square capitals on the wing, filed smooth.
    for i in range(5):
        at, _ = outline_on(S.side, np.array([[-1.86 + i * 0.045, 0.105]]), right)
        block(half["WingF"], (0.006, 0.026, 0.030), at[0], CHROME, 0.002)
        block(half["WingF"], (0.007, 0.010, 0.014), at[0] + [0.0005, 0.0, 0.004 * (-1) ** i], DULL, 0.001)


def bumpers():
    section = pressed_section(0.080)
    bumper(-1, 2.720, 0.975, 0.20, -0.215, section, strip=0.008, guards=(0.335,), filler=0.085, turn=(0.640, -0.100, 0.070), lit=False)
    bumper(1, 2.720, 0.975, 0.20, -0.215, section, strip=0.008, guards=(0.335,), filler=0.085)
    number_plate(parts["Fittings"], S.face(1)(np.array([0.0]), np.array([0.048]))[0] + [0, 0, 0.020])


def front():
    x0, x1, y0, y1 = F.LAMPS
    middle = (x0 + x1) / 2
    for side_ in (-1, 1):
        square_lamp(side_, 0.776, 0.068, (middle, x1 - 0.008, -0.030, y1 - 0.006), (0.080, 0.053))
        square_lamp(side_, 0.504, 0.068, (x0 + 0.008, middle, -0.030, y1 - 0.006), (0.080, 0.053))
        # Turn lamps in a strip under them.
        funnel(-1, side_, (x0 + 0.008, x1 - 0.008, y0 + 0.006, -0.032), (x0 + 0.022, x1 - 0.022, y0 + 0.016, -0.042), 0.018)
        for a in (0, 1):
            lens(-1, side_, (x0 + middle) / 2 + 0.006 + a * (middle - x0 - 0.012), -0.066, (0.121, 0.021), TURN if a else AMBER, 0.016, 0.008)
        bar(-1, (x0 + 0.01) * side_, (x1 - 0.01) * side_, -0.032, -0.032, [[-0.02, -0.004], [0.004, -0.004], [0.006, 0.0], [0.004, 0.004], [-0.02, 0.004]], back=0.006)
    # The grille: fine uprights in a heavy bright shell that stands off the nose.
    wide, low, high = F.GRILLE
    upright_bars(wide - 0.012, low + 0.010, high - 0.010, 27, CHROME, back=0.000, dents=((-0.13, 0.024, 0.045),), snapped=(16,))
    for y in (-0.010, 0.094):
        bar(-1, -wide + 0.01, wide - 0.01, y, y, [[-0.010, -0.003], [0.001, -0.003], [0.001, 0.003], [-0.010, 0.003]], ARGENT, back=0.016)
    radiator(parts["Fittings"], wide)
    shell = S.rounded([[-wide - 0.006, low - 0.006], [wide + 0.006, low - 0.006], [wide + 0.006, high + 0.006], [-wide - 0.006, high + 0.006]], 0.014, 4)
    p = S.face(-1)(shell[:, 0], shell[:, 1])
    sweep(parts["Fittings"], p, np.tile([0, 0, -1.0], (len(p), 1)), [[-0.02, -0.014], [0.020, -0.014], [0.027, -0.007], [0.027, 0.006], [0.020, 0.012], [-0.02, 0.012]], CHROME, True)
    bar(-1, 0.0, 0.0, low + 0.01, high - 0.01, [[-0.016, -0.006], [0.006, -0.005], [0.012, 0.0], [0.006, 0.005], [-0.016, 0.006]], back=-0.002, steps=3)
    hood_lip(0.785)
    hood_spear(-2.545, -1.16, 0.008)
    # What's left of a stand-up ornament: its foot and spring.
    at = S.top(np.array([0.0]), np.array([-2.47]))[0]
    block(parts["Hood"], (0.030, 0.014, 0.062), at + [0, 0.007, 0], CHROME, 0.006)
    tube(parts["Hood"], [at + [0, 0.008, 0], at + [0.004, 0.030, 0.006]], 0.0045, STEEL, 8)
    wipers(((-0.62, -0.08), (0.02, 0.56)))
    aerial(-1.28, 0.870)


def rear():
    for side_ in (-1, 1):
        for i, x in enumerate(F.CELLS):
            if i == 0:
                lens(1, side_, x, 0.078, (0.064, 0.034), TAILLIGHT)
                lens(1, side_, x, 0.014, (0.064, 0.022), REVERSE)
                bar(1, (x - 0.066) * side_, (x + 0.066) * side_, 0.040, 0.040, [[-0.016, -0.003], [0.002, -0.003], [0.002, 0.003], [-0.016, 0.003]], back=0.010, steps=3)
            else:
                lens(1, side_, x, 0.052, (0.064, 0.060), TAILLIGHT, dome=0.014)
    for y in (0.148, -0.045):
        bar(1, -0.865, 0.865, y, y, [[-0.002, -0.005], [0.004, -0.005], [0.006, 0.0], [0.004, 0.005], [-0.002, 0.005]], back=0.0, steps=25)
    disc(parts["Fittings"], S.face(1)(np.array([0.0]), np.array([0.185]))[0] - [0, 0, 0.002], [0, 0, 1], 0.015, 0.008, CHROME, 16, 0.003)
    tailpipe(0.55, -0.450, 2.680)


build_side()
build_top()
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
build_mirror(-0.62, pair=True)
wheels = {"WheelDish": Part()}
build_wheel(wheels["WheelDish"], False)
dish_cap(wheels["WheelDish"])
finish("Demo Hill fleet_mesh.py", wheels)
