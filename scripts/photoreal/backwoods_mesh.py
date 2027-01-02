# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds game/assets/photoreal/backwoods.glb: the photoreal two-door off-roader.

    blender -b -P scripts/photoreal/backwoods_mesh.py -- OUT.glb [AO.png]
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import backwoods_shape as V  # noqa: E402  (first: it changes sedan_shape)
import sedan_shape as S  # noqa: E402
from bush_mesh import *  # noqa: E402,F403

FIBREGLASS = (0.560, 0.530, 0.440, 0.6)     # cream gelcoat, thirty summers old


def trim():
    pull_handles()
    for y in (-0.140, 0.255):
        side_hinge(S.DOOR_FRONT, y, 0.074)
    moulded_mirrors(-0.510, DULL, (0.078, 0.088))
    step_bar(-0.74, 0.74, -0.478)
    # Louvres behind the front wheels let the heat of a big diesel out.
    for k in range(5):
        at, n = on_side(-0.752, 0.070 + 0.034 * k)
        block(half["WingF"], (0.014, 0.011, 0.080), at + n * 0.003, DULL, 0.003, upright(n) @ tilt(0.45))
    # The bar its back windows slide along.
    lo, hi = V.PANES
    ys = S.cab_y(np.linspace(lo + 0.035, hi - 0.055, 5))
    p, n = outline_on(S.cab_side, np.stack([np.full(5, 1.245), ys], 1), right)
    sweep(half["Cabin"], p - n * 0.016, n, [[-0.008, -0.013], [0.006, -0.013], [0.006, 0.013], [-0.008, 0.013]], RUBBER)


def tilt(a):
    return np.array([[np.cos(a), -np.sin(a), 0], [np.sin(a), np.cos(a), 0], [0, 0, 1.0]])


def front():
    fit = parts["Fittings"]
    face = S.face(-1)
    wide, lo, hi = V.MOUTH
    for side_ in (-1, 1):
        x, y = V.LAMP[0] * side_, V.LAMP[1]
        at = face(np.array([x]), np.array([y]))[0] + [0, 0, 0.030]
        headlamp(at, V.LAMP_HALF)
        # A painted tray between the glass and the edge of the hole.
        rings = [V.lamp_ring(g) * [side_, 1] for g in (0.022, 0.010)]
        rim = face(rings[0][:, 0], rings[0][:, 1]) + [0, 0, 0.004]
        foot = np.column_stack([rings[1], np.full(len(rings[1]), at[2] + 0.002)])
        inward = np.column_stack([at[:2] - rings[1], np.full(len(rim), -0.08)])
        ribbon(fit, np.array([rim, foot]), np.array([inward, inward]), ARGENT)
        # The turn lamp beside it, upright in a black box.
        x = 0.742 * side_
        at = face(np.array([x]), np.array([y]))[0]
        block(fit, (0.072, 0.150, 0.034), at + [0, 0, 0.004], DULL, 0.006)
        parts["Lamps"].add(*plain_lens(at + [0, 0, -0.014], (0.029, 0.066), -1, 0.006), TURN, PLAIN_LENS)
    # Two slats in the car's own colour across the mouth, mesh behind them.
    for y in np.linspace(lo, hi, 4)[1:-1]:
        face_strip(-1, -wide - 0.004, wide + 0.004, y, [[-0.030, -0.014], [-0.004, -0.015], [0.004, -0.008], [0.004, 0.008], [-0.004, 0.015], [-0.030, 0.014]], PAINT, back=0.004)
    for x in np.linspace(-wide, wide, 40)[1:-1]:
        a = face(np.array([x, x]), np.array([lo + 0.002, hi - 0.002])) + [0, 0, 0.050]
        sweep(fit, a, np.tile([0, 0, -1.0], (2, 1)), [[-0.008, -0.0016], [0.0, -0.0016], [0.0, 0.0016], [-0.008, 0.0016]], DULL, caps=False)
    core(0.380, 0.133, 0.150, 0.095)
    wipers(((-0.56, -0.08), (0.04, 0.52)))
    aerial(-0.98, 0.760)
    frame_ends(fit)


def round_tail(x, y, r, color):
    """A lens like a saucer, screwed to a rubber ring."""
    fit = parts["Fittings"]
    at = S.face(1)(np.array([x]), np.array([y]))[0]
    disc(fit, at - [0, 0, 0.004], [0, 0, 1], r + 0.010, 0.022, DULL, 28, 0.0)
    lens = Part()
    disc(lens, at + [0, 0, 0.016], [0, 0, 1], r, 0.010, color, 28, 0.007)
    lens.uv = [np.broadcast_to(PLAIN_LENS, uv.shape) for uv in lens.uv]
    parts["Lamps"].take(lens)


def rear():
    for side_ in (-1, 1):
        x = 0.732 * side_
        round_tail(x, 0.245, 0.046, TURN)
        round_tail(x, 0.125, 0.046, TAILLIGHT)
        block(parts["Fittings"], (0.070, 0.036, 0.022), S.face(1)(np.array([x]), np.array([0.030]))[0] + [0, 0, 0.006], DULL, 0.004)
        parts["Lamps"].add(*plain_lens(S.face(1)(np.array([x]), np.array([0.030]))[0] + [0, 0, 0.018], (0.029, 0.013), 1, 0.003), REVERSE, PLAIN_LENS)
    for y in (0.000, 0.345):
        back_hinge(V.DOOR[1], y, 1)
    spare_bracket((0.20, 0.25))
    door_grip(-0.520, 0.350)
    off_centre_plate(-0.400, 0.060)
    steel_tailpipe(-0.52, -0.420, 2.150)


build_side()
build_top()
build_ends()
build_cab()
bolted_top(V.TOP, FIBREGLASS)
trim()
steel_bumpers(2.190, 0.846, -0.190, 0.075, IRON_BLACK)
front()
rear()
finish("Demo Hill backwoods_mesh.py", {})
