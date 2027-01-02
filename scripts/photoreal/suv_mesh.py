# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/suv.glb: the photoreal 90s off-roader.

    blender -b -P scripts/photoreal/suv_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import suv_shape as V  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from late_mesh import *  # noqa: E402,F403

CLADDING = (0.100, 0.100, 0.104, 0.6)
WAIST = -0.175            # where the grey starts
# A white lens that is bright enough to see lit (REVERSE is meant not to be), but
# not so bright that CarLights takes it for a headlamp and moves the beam there.
FOG = (1.0, 0.94, 0.80, 0.28)
FLARE = 0.058             # how wide it runs round the wheels


def trim():
    flap_handles(DULL)
    clad_sides(WAIST, CLADDING, 0.013, FLARE, (-1.905, 1.905))
    moulded_mirrors(-0.560, DULL, (0.098, 0.074))
    lo, hi = V.PANES
    for z, wide in ((0.2540, 0.0360), (1.1870, 0.0440)):
        black_post(z, wide, lo + 0.012, hi - 0.010)
    roof_rack(0.600, 0.05, 1.98, (0.15, 1.02, 1.88), (0.50, 1.50), high=0.042)


def bumpers():
    lamp_at = ((0.555, 0.700), (-0.700, -0.555))
    cover = V.FRONT
    bumper_cover(cover, CLADDING, [cover.slot(-0.400, 0.400, -0.300, -0.235, 0.016, 4)] + [cover.slot(a, b, -0.290, -0.200, 0.040, 6) for a, b in lamp_at])
    slats(cover, -0.395, 0.395, -0.300, -0.235, 1)
    for a, b in lamp_at:
        x = (a + b) / 2
        at = cover.place(np.sign(x) * cover.u_at(abs(x)), cover.v_at(-0.245))
        disc(parts["FrontBumper"], at + [0, 0, 0.032], [0, 0, -1], 0.044, 0.016, DULL, 20, 0.004)
        parts["Lamps"].add(*plain_lens(at + [0, 0, 0.014], (0.037, 0.032), -1, 0.005), FOG, PLAIN_LENS)
    bumper_cover(V.REAR, CLADDING)
    # Ribs to stand on along the top of the rear one.
    for v in np.linspace(V.REAR.height - 0.085, V.REAR.height - 0.030, 4):
        along_cover(V.REAR, v, -V.REAR.u_at(0.50), V.REAR.u_at(0.50), [[-0.002, -0.004], [0.003, -0.002], [0.003, 0.002], [-0.002, 0.004]], DULL, 21)
    bumper_irons(2.450)


def front():
    fit = parts["Fittings"]
    face = S.face(-1)
    wide, lo, hi = V.GRILLE
    for side_ in (-1, 1):
        lamp = Wrap(-1, **V.LAMP)
        lamp.housing(side_)
        lamp.pane(0.04, 0.965, HEADLIGHT, side_, glass=True, columns=18)
        lamp.divider(0.99, side_, 0.005)
        lamp.pane(1.02, 1.96, TURN, side_, columns=16)
    # Three thick bars in a heavy frame, a fine mesh behind them.
    for y in np.linspace(lo, hi, 5)[1:-1]:
        face_strip(-1, -wide + 0.010, wide - 0.010, y, [[-0.026, -0.011], [0.000, -0.011], [0.006, -0.006], [0.006, 0.006], [0.000, 0.011], [-0.026, 0.011]], ARGENT, back=0.006)
    for x in np.linspace(-wide, wide, 36)[1:-1]:
        a = face(np.array([x, x]), np.array([lo + 0.002, hi - 0.002])) + [0, 0, 0.045]
        sweep(fit, a, np.tile([0, 0, -1.0], (2, 1)), [[-0.010, -0.0018], [0.0, -0.0018], [0.0, 0.0018], [-0.010, 0.0018]], DULL, caps=False)
    ring = spaced(S.nose_openings()[0], 0.05, True)
    p = face(ring[:, 0], ring[:, 1])
    sweep(fit, p, np.tile([0, 0, -1.0], (len(p), 1)), [[-0.012, -0.012], [0.004, -0.011], [0.009, -0.004], [0.009, 0.004], [0.004, 0.011], [-0.012, 0.012]], CHROME, True)
    wipers(((-0.64, -0.06), (0.04, 0.56)))
    aerial(-1.10, 0.790)


def rear():
    fit = parts["Fittings"]
    face = S.face(1)
    for side_ in (-1, 1):
        lamp = Wrap(1, **V.TAIL)
        lamp.housing(side_)
        lamp.pane(0.05, 1.96, TAILLIGHT, side_, 0.46, 1.0, columns=20)
        lamp.pane(0.05, 1.96, TURN, side_, 0.240, 0.445, columns=20, rows=5)
        lamp.pane(0.05, 1.96, REVERSE, side_, 0.0, 0.225, columns=20, rows=5)
    tail_plate(fit, 0.104, 0.006)
    # The grip above the plate, with the lock over it.
    face_strip(1, -0.205, 0.205, 0.226, [[-0.004, -0.016], [0.014, -0.014], [0.020, 0.0], [0.014, 0.014], [-0.004, 0.018]], DULL)
    disc(fit, face(np.array([0.0]), np.array([0.275]))[0] - [0, 0, 0.002], [0, 0, 1], 0.014, 0.006, CHROME, 16, 0.002)
    waist_band()
    rear_wiper(0.115)
    high_brake_lamp(0.850, 0.030)
    tailpipe(0.52, -0.400, 2.420)


build_side()
build_top()
build_ends()
build_cab()
trim()
bumpers()
front()
rear()
wheels = {"WheelAlloy": Part()}
# Six stout spokes.
build_wheel(wheels["WheelAlloy"], True, cast([0.0, 0.045, 0.060, 0.090, 0.150, 0.1790], [0.086, 0.086, 0.072, 0.080, 0.086, 0.080],
                                             windows_of(6, 0.156, 0.090, 0.560, 0.360, 0.018), circles=(0.045, 0.062), nut_ring=0.060))
finish("Demo Hill suv_mesh.py", wheels)
