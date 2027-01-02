# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/offroader.glb: the photoreal 80s off-roader.

    blender -b -P scripts/photoreal/offroader_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import offroader_shape as V  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from bush_mesh import *  # noqa: E402,F403


def trim():
    pull_handles()
    for z in (S.DOOR_FRONT, S.DOOR_MIDDLE):
        for y in (-0.130, 0.215):
            side_hinge(z, y)
    moulded_mirrors(-0.520, DULL, (0.072, 0.095))
    wing_lamp(-1.870, 0.765)
    step_bar(-0.86, 0.86, -0.455)


def front():
    fit = parts["Fittings"]
    for side_ in (-1, 1):
        round_lamp(side_, V.LAMP, V.LAMP_RADIUS, (0.045, 0.285))
    core(0.400, 0.165, 0.150, 0.075)
    for x in (-0.56, 0.56):
        hood_strap(x, -2.070)
    wipers(((-0.58, -0.08), (0.04, 0.54)))
    aerial(-1.25, 0.775)
    frame_ends(fit)


def rear():
    fit = parts["Fittings"]
    face = S.face(1)
    for side_ in (-1, 1):
        # Three square lamps to a black box.
        x = 0.765 * side_
        at = face(np.array([x]), np.array([0.120]))[0]
        block(fit, (0.108, 0.300, 0.036), at + [0, 0, 0.012], DULL, 0.006)
        for y, tall, color in ((0.216, 0.046, TURN), (0.120, 0.046, TAILLIGHT), (0.022, 0.044, REVERSE)):
            parts["Lamps"].add(*plain_lens(np.array([x, y, at[2] + 0.030]), (0.046, tall), 1, 0.006), color, PLAIN_LENS)
    for y in (0.050, 0.335):
        back_hinge(V.DOOR[0], y, -1)
    spare_bracket((-0.14, 0.27))
    door_grip(0.545, 0.335)
    off_centre_plate(0.420, 0.055)
    steel_tailpipe(0.55, -0.420, 2.190)


build_side()
build_top()
build_ends()
build_cab()
trim()
steel_bumpers(2.235, 0.852, -0.190, 0.070, IRON_BLACK)
front()
rear()
finish("Demo Hill offroader_mesh.py", {})
