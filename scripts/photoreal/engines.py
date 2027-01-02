# SPDX-License-Identifier: GPL-3.0-or-later
"""The engines under the hoods: generic ones, of no make, as American and
imported cars of the 1970s to 2000s had them. build-engines.py puts them in
the cars.

An engine stands with the middle of its crankshaft's front end at the origin,
pulleys towards -Z and gearbox towards +Z, metres. Each function builds one into
a Kit and returns where the car's own pipes and wires join it.
"""
import math

import numpy as np

from engine_kit import (ALLOY, BLACK, CHROME, COVER_PAINT, ENGINE_PAINT, EXHAUST, FAN, IRON, PAINTED, PLASTIC, PLATED, RIBBED, RUBBER, STEEL, frame, turned, unit, vec)

WITH = (0.0, 1.0, 0.0)  # goes where the engine goes
COPPER = (0.55, 0.28, 0.14)
GOLD = (0.72, 0.58, 0.30)   # zinc passivated yellow
DARK = (0.045, 0.045, 0.047)
RED = (0.42, 0.03, 0.02)
CAST = (0.56, 0.55, 0.53)


def mirrored(outline):
    """The right half of an outline, bottom to top, made whole."""
    return [*outline, *[(-x, y) for x, y in reversed(outline)]]


# --- Parts most of them have ------------------------------------------------------------

def sump(k, half, top, deep, z0, z1, well, back=True):
    """Pressed steel, with a deeper end and a flange full of bolts."""
    k.prism([(-half - 0.012, top - 0.008), (half + 0.012, top - 0.008), (half + 0.012, top), (-half - 0.012, top)], z0, z1, BLACK, DARK, 0.002, 0.001)
    k.prism(mirrored([(half * 0.8, top - deep * 0.45), (half, top - 0.005)]), z0 + 0.008, z1 - 0.008, BLACK, DARK, 0.02, 0.008, curve=3)
    a, b = (z1 - well, z1 - 0.02) if back else (z0 + 0.02, z0 + well)
    k.prism(mirrored([(half * 0.72, top - deep), (half * 0.86, top - deep * 0.3)]), a, b, BLACK, DARK, 0.022, 0.012, curve=3)
    k.bolt((half * 0.3, top - deep + 0.002, (a + b) / 2), (0, -1, 0), 0.009)
    for z in np.arange(z0 + 0.03, z1 - 0.02, 0.055):
        for s in (-1, 1):
            k.bolt((s * (half + 0.004), top - 0.008, z), (0, -1, 0), 0.005, washer=False)


def gearbox(k, z, half, length, tail=0.45, alloy=True):
    """Bell housing, case and tail shaft, for a lengthwise engine."""
    stuff, tint = (ALLOY, CAST) if alloy else (IRON, (0.2, 0.19, 0.18))
    k.lathe([(0.0, 0.0), (half, 0.0), (half, 0.014), (half - 0.012, 0.02), (half * 0.68, 0.15), (half * 0.6, 0.16), (0.0, 0.16)], (0, 0.03, z), (0, 0, 1), stuff, tint, 32, 0.003)
    for i in range(9):
        a = math.radians(-20 + i * 27.5)
        k.bolt((math.cos(a) * (half - 0.008), 0.03 + math.sin(a) * (half - 0.008), z), (0, 0, -1), 0.008)
    for i in range(7):  # ribs down the housing
        a = math.radians(i * 30)
        d = vec(math.cos(a), math.sin(a), 0)
        k.sweep([vec(0, 0.03, z + 0.02) + d * (half - 0.014), vec(0, 0.03, z + 0.15) + d * half * 0.69], 0.005, stuff, tint, 6, 1)
    k.prism(mirrored([(0.09, -0.10), (0.11, -0.06), (0.10, 0.05), (0.06, 0.10)]), z + 0.155, z + length, stuff, tint, 0.02, 0.008, curve=2)
    k.prism(mirrored([(0.12, -0.15), (0.125, -0.10)]), z + 0.17, z + length - 0.03, BLACK, DARK, 0.012, 0.006)
    k.lathe([(0.075, 0.0), (0.05, 0.06), (0.042, tail - 0.02), (0.05, tail - 0.01), (0.05, tail)], (0, 0, z + length), (0, 0, 1), stuff, tint, 18, 0.004)


def starter(k, at, way=1):
    k.lathe([(0.0, 0.0), (0.032, 0.0), (0.036, 0.004), (0.036, 0.13), (0.030, 0.136), (0.0, 0.136)], at, (0, 0, way), BLACK, DARK, 20, 0.002)
    k.lathe([(0.0, 0.0), (0.019, 0.0), (0.019, 0.07), (0.0, 0.07)], np.asarray(at) + [0.0, 0.05, 0.05 * way], (0, 0, way), STEEL, (0.5, 0.48, 0.44), 14)
    return np.asarray(at, float) + [0.0, 0.05, 0.05 * way]


def alternator(k, at, r=0.068):
    """Faces -Z; `at` is the middle of its pulley's face. Returns its stud."""
    at = np.asarray(at, float)
    k.pulley(at, 0.034, 0.02, 1, STEEL, (0.5, 0.48, 0.45), sides=20)
    for i in range(10 if k.near else 0):  # the fan behind the pulley
        a = i * math.tau / 10
        d = vec(math.cos(a), math.sin(a), 0)
        k.box((0.016, 0.028, 0.0015), at + d * 0.045 + [0, 0, 0.026], STEEL, (0.55, 0.53, 0.5), turned(0, 30, math.degrees(a) - 90), 0.0004)
    k.disc(at + [0, 0, 0.030], (0, 0, 1), r * 0.82, 0.002, STEEL, (0.5, 0.48, 0.45))
    k.lathe([(0.0, 0.0), (r * 0.55, 0.0), (r * 0.9, 0.008), (r, 0.02), (r, 0.044), (r * 0.965, 0.046), (r * 0.965, 0.066), (r, 0.068), (r, 0.088), (r * 0.9, 0.102), (r * 0.5, 0.108), (0.0, 0.108)], at + [0, 0, 0.034], (0, 0, 1), ALLOY, (0.62, 0.61, 0.59), 30, 0.002)
    k.lathe([(r * 0.97, 0.0), (r * 0.97, 0.02)], at + [0, 0, 0.080], (0, 0, 1), STEEL, (0.3, 0.27, 0.24), 30, 0)
    for i in range(12 if k.near else 0):  # slots let the heat out
        a = i * math.tau / 12
        d = vec(math.cos(a), math.sin(a), 0)
        k.box((0.007, 0.022, 0.004), at + d * r * 0.68 + [0, 0, 0.037], BLACK, (0.01, 0.01, 0.01), turned(0, 0, math.degrees(a) - 90), 0.0005)
        k.box((0.007, 0.018, 0.004), at + d * r * 0.68 + [0, 0, 0.139], BLACK, (0.01, 0.01, 0.01), turned(0, 0, math.degrees(a) - 90), 0.0005)
    for i in range(3):
        a = i * math.tau / 3 + 0.5
        k.bolt(at + [math.cos(a) * r * 0.93, math.sin(a) * r * 0.93, 0.036], (0, 0, -1), 0.0045, washer=False)
    for s, up in ((1, 1), (-1, -1)):  # ears
        k.box((0.022, 0.03, 0.014), at + [0, up * (r + 0.008), 0.05 if s > 0 else 0.06], ALLOY, CAST)
    stud = at + [r * 0.4, r * 0.3, 0.146]
    k.lathe([(0.006, 0), (0.006, 0.012), (0.003, 0.012), (0.003, 0.02), (0.0, 0.02)], stud, (0, 0, 1), PLATED, COPPER, 8)
    return stud + [0, 0, 0.014]


def bracket(k, a, b, z, width=0.03, thick=0.006):
    """A slotted strap between two places on the front of the engine."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = b - a
    k.box((width, np.linalg.norm(d) + width, thick), [*((a + b) / 2), z], BLACK, DARK, turned(0, 0, math.degrees(math.atan2(d[1], d[0])) - 90), 0.0015)
    for p in (a, b):
        k.bolt([*p, z - thick / 2], (0, 0, -1), 0.0075)


def power_steering(k, at):
    at = np.asarray(at, float)
    k.pulley(at, 0.06, 0.02, 1)
    k.lathe([(0.0, 0.0), (0.045, 0.0), (0.05, 0.008), (0.05, 0.07), (0.035, 0.085), (0.0, 0.088)], at + [0, 0, 0.028], (0, 0, 1), BLACK, DARK, 22, 0.003)
    k.lathe([(0.03, 0.0), (0.03, 0.05), (0.022, 0.052), (0.022, 0.058)], at + [0, 0.02, 0.065], (0, 1, 0), BLACK, DARK, 16)
    k.lathe([(0.024, 0.0), (0.026, 0.004), (0.024, 0.016), (0.0, 0.018)], at + [0, 0.078, 0.065], (0, 1, 0), PLASTIC, (0.03, 0.03, 0.03), 14)
    return at + [0, -0.03, 0.1]


def damper(k, at, r=0.085, grooves=2):
    """Crankshaft pulley with its rubber ring."""
    at = np.asarray(at, float)
    k.lathe([(r * 0.3, 0.02), (r * 0.72, 0.02), (r * 0.74, 0.004), (r * 0.8, 0.0), (r, 0.0), (r, 0.032), (r * 0.5, 0.034)], at + [0, 0, 0.016], (0, 0, 1), IRON, (0.16, 0.14, 0.12), 32, 0.0015)
    k.lathe([(r * 0.8, -0.001), (r * 0.845, -0.001)], at + [0, 0, 0.016], (0, 0, -1), RUBBER, (0.02, 0.02, 0.02), 32, 0)
    k.pulley(at - [0, 0, 0.018], r * 0.86, 0.034, grooves)
    k.lathe([(0.02, 0), (0.02, 0.014), (0.0, 0.014)], at - [0, 0, 0.010], (0, 0, -1), STEEL, (0.4, 0.37, 0.33), 6, 0.001)


def fan(k, at, radius, blades=5, clutch=True):
    """Everything here turns; `at` is its hub's front. Returns nothing."""
    at = np.asarray(at, float)
    turning = (0.0, 1.0, FAN)
    if clutch:
        k.lathe([(0.0, 0.0), (0.02, 0.0), (0.024, 0.008), (0.058, 0.014), (0.066, 0.022), (0.066, 0.034), (0.03, 0.04), (0.022, 0.07)], at, (0, 0, 1), ALLOY, (0.6, 0.59, 0.57), 24, 0.002, turning)
        for i in range(12 if k.near else 0):  # cooling fins
            a = i * math.tau / 12
            k.box((0.0025, 0.032, 0.007), at + [math.cos(a) * 0.045, math.sin(a) * 0.045, 0.010], ALLOY, (0.6, 0.59, 0.57), turned(0, 0, math.degrees(a) - 90), 0.0005, turning)
    else:
        k.disc(at + [0, 0, 0.012], (0, 0, 1), 0.05, 0.004, STEEL, (0.45, 0.43, 0.4), follow=turning)
    hub = 0.058 if clutch else 0.045
    steps = 5 if k.near else 2
    for i in range(blades):
        a = i * math.tau / blades
        out, side = vec(math.cos(a), math.sin(a), 0), vec(-math.sin(a), math.cos(a), 0)
        rows = []
        for r in np.linspace(hub * 0.7, radius, steps):
            f = (r - hub * 0.7) / (radius - hub * 0.7)
            wide = 0.018 + 0.035 * min(1.0, f * 1.8)
            pitch = math.radians(38 - 12 * f)
            row = []
            for u in np.linspace(-1, 1, 5 if k.near else 2):
                off = side * (u * wide * math.cos(pitch)) + vec(0, 0, 1) * (u * wide * math.sin(pitch) + 0.006 * (1 - u * u))
                row.append(at + out * r + off + [0, 0, 0.022])
            rows.append(row)
        k.sheet(rows, STEEL, (0.42, 0.41, 0.4), turning, 0.0018)


def belts(k, sets, z):
    for i, pulleys in enumerate(sets):
        k.belt(pulleys, z + i * 0.017, follow=WITH)


def oil_filter(k, at, axis, tint=(0.55, 0.16, 0.04)):
    k.lathe([(0.0, 0.0), (0.03, 0.0), (0.041, 0.006), (0.043, 0.012), (0.043, 0.088), (0.038, 0.1), (0.02, 0.104), (0.0, 0.104)], at, axis, PAINTED, tint, 24, 0.002)
    if k.near:
        d = unit(np.asarray(axis, float))
        k.lathe([(0.0438, 0.0), (0.0438, 0.008)], np.asarray(at) + d * 0.09, axis, PAINTED, (0.5, 0.5, 0.5), 12, 0)


def dipstick(k, low, high):
    low, high = np.asarray(low, float), np.asarray(high, float)
    mid = (low + high) / 2 + [0.012, 0, 0.01]
    k.sweep([low, mid, high], 0.0045, STEEL, (0.5, 0.48, 0.44), 8)
    up = unit(high - mid)
    k.sweep([high, high + up * 0.018, high + up * 0.03 + [0.012, 0.004, 0], high + up * 0.018 + [0.02, 0, 0], high + up * 0.004], 0.0022, PAINTED, (0.7, 0.5, 0.05), 6)


def filler_cap(k, at, axis, r=0.026, tint=(0.05, 0.05, 0.05), bright=False):
    k.lathe([(r * 0.8, 0.0), (r * 0.8, 0.008), (r, 0.010), (r * 1.04, 0.014), (r, 0.026), (r * 0.5, 0.030), (0.0, 0.030)], at, axis, CHROME if bright else PLASTIC, (0.75, 0.75, 0.75) if bright else tint, 20, 0.0015)
    f = frame(axis)
    k.box((r * 1.5, 0.008, 0.012), np.asarray(at) + unit(axis) * 0.032, CHROME if bright else PLASTIC, (0.75, 0.75, 0.75) if bright else tint, f, 0.002)


def spark_plug(k, at, out, boot=True):
    """`at` on the head, pointing `out`. Returns where its lead leaves."""
    at, out = np.asarray(at, float), unit(out)
    if k.near:
        k.lathe([(0.011, 0.0), (0.011, 0.012)], at, out, STEEL, (0.55, 0.53, 0.5), 6, 0.0006)
        k.lathe([(0.0055, 0.0), (0.005, 0.02)], at + out * 0.012, out, PLASTIC, (0.85, 0.83, 0.78), 10, 0)
    if boot:
        k.lathe([(0.0085, 0.0), (0.0085, 0.022), (0.0065, 0.032), (0.0045, 0.040)], at + out * 0.02, out, RUBBER, (0.07, 0.065, 0.06), 10)
    return at + out * 0.058


def distributor(k, at, axis, cylinders, lean=None):
    """Its foot is at `at`. Returns the tower tops and the way they point."""
    at, axis = np.asarray(at, float), unit(axis)
    f = frame(axis, (0, 0, -1) if abs(axis[1]) > 0.5 else (0, 1, 0))
    k.lathe([(0.016, -0.05), (0.016, 0.0), (0.024, 0.004), (0.024, 0.02), (0.044, 0.034), (0.046, 0.040), (0.046, 0.055)], at, axis, ALLOY, CAST, 24, 0.002)
    k.lathe([(0.047, 0.055), (0.048, 0.060), (0.044, 0.085), (0.034, 0.100), (0.012, 0.102), (0.0, 0.102)], at, axis, PLASTIC, (0.055, 0.03, 0.02), 26, 0.003)
    # The vacuum can, and the clips that hold the cap.
    k.lathe([(0.0, 0.0), (0.014, 0.0), (0.027, 0.006), (0.027, 0.012), (0.014, 0.020), (0.006, 0.024), (0.006, 0.034), (0.0, 0.034)], at + axis * 0.045 + f[:, 0] * 0.05, f[:, 0], PLATED, GOLD, 18)
    for s in (-1, 1):
        k.box((0.010, 0.004, 0.034), at + axis * 0.058 + f[:, 1] * s * 0.048, STEEL, (0.6, 0.58, 0.55), f, 0.001)
    tops = []
    for i in range(cylinders):
        a = (i + 0.5) * math.tau / cylinders
        foot = at + axis * 0.088 + (f[:, 0] * math.cos(a) + f[:, 1] * math.sin(a)) * 0.033
        k.lathe([(0.0075, 0.0), (0.0065, 0.026), (0.0, 0.026)], foot, axis, PLASTIC, (0.055, 0.03, 0.02), 10)
        if k.near:
            k.lathe([(0.0088, 0.016), (0.0088, 0.030), (0.0045, 0.040)], foot, axis, RUBBER, (0.05, 0.05, 0.05), 10)
        tops.append(foot + axis * 0.038)
    middle = at + axis * 0.100
    k.lathe([(0.009, 0.0), (0.008, 0.024), (0.0045, 0.036)], middle, axis, PLASTIC, (0.055, 0.03, 0.02), 10)
    return tops, axis, middle + axis * 0.034


def coil(k, at, axis=(0, 1, 0), tint=(0.03, 0.03, 0.032)):
    at, axis = np.asarray(at, float), unit(axis)
    k.lathe([(0.0, 0.0), (0.024, 0.0), (0.027, 0.003), (0.027, 0.10), (0.024, 0.104)], at, axis, PAINTED, tint, 20, 0.002)
    k.lathe([(0.0285, 0.03), (0.0285, 0.055)], at, axis, STEEL, (0.6, 0.58, 0.55), 20, 0)
    k.lathe([(0.025, 0.104), (0.022, 0.112), (0.010, 0.116), (0.009, 0.135), (0.0, 0.135)], at, axis, PLASTIC, (0.04, 0.025, 0.02), 16)
    f = frame(axis)
    for s in (-1, 1):
        k.lathe([(0.003, 0), (0.003, 0.012), (0, 0.012)], at + axis * 0.110 + f[:, 0] * 0.016 * s, axis, PLATED, COPPER, 8)
    return at + axis * 0.134


def lead(k, a, way, b, out, via, tint=(0.05, 0.05, 0.055)):
    """A plug lead from a distributor tower over `via` to a plug."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    k.wire([a, a + np.asarray(way) * 0.028, *via, b + np.asarray(out) * 0.018, b], 0.0042, tint, follow=WITH)


def carburettor(k, at, barrels=4, scale=1.0, side=1):
    """Stands on `at`, its front towards -Z. Returns its top and fuel inlet."""
    at = np.asarray(at, float)
    zinc = (0.60, 0.52, 0.36)
    s = scale
    half = 0.062 if barrels > 2 else 0.045
    long = 0.075 if barrels > 2 else 0.052
    def b(size, off, stuff=PLATED, tint=zinc, **more):
        k.box([v * s for v in size], at + np.asarray(off) * s, stuff, tint, bevel=0.003 * s, **more)
    b((half * 2.1, 0.012, long * 2.1), (0, 0.006, 0), ALLOY, (0.5, 0.49, 0.46))
    b((half * 1.9, 0.034, long * 1.9), (0, 0.030, 0))
    b((half * 1.5, 0.03, long * 1.2), (0, 0.060, 0))
    for z in (-1, 1) if barrels > 2 else (-1,):  # float bowls with their screws
        b((half * 1.55, 0.046, 0.03), (0, 0.046, z * (long + 0.006)))
        for x in (-1, 1):
            for y in (0.030, 0.062):
                k.bolt(at + np.array([x * half * 0.62, y, z * (long + 0.021)]) * s, (0, 0, z), 0.0035 * s, washer=False)
    k.lathe([(half * 0.98 * s, 0.0), (half * 1.02 * s, 0.006 * s), (half * 1.02 * s, 0.022 * s), (half * 0.9 * s, 0.024 * s), (half * 0.9 * s, 0.002 * s)], at + [0, 0.074 * s, 0], (0, 1, 0), PLATED, zinc, 26, 0.001)
    k.disc(at + [0, 0.078 * s, 0], (0, 1, 0), half * 0.9 * s, 0.001, PLATED, (0.12, 0.1, 0.08), 24)
    # Throttle shaft, lever, return spring and the rod to the choke.
    y = 0.016 * s
    k.sweep([at + [-half * 1.35 * s, y, 0.02 * s], at + [half * 1.35 * s, y, 0.02 * s]], 0.004 * s, STEEL, GOLD, 8, 1)
    x = side * half * 1.3 * s
    k.prism([(-0.008, -0.012), (0.010, -0.010), (0.034, 0.022), (0.022, 0.030), (-0.010, 0.012)], 0, 0.003, PLATED, GOLD, 0.005, 0.0006, 1, at + [x, y, 0.02 * s], turned(0, 90, 0))
    if k.near:
        spring = [at + [x + side * 0.006, y + 0.018, 0.0] + vec(0.0035 * math.cos(a * 1.9), 0.0035 * math.sin(a * 1.9), 0.0016 * a) for a in range(0, 36)]
        k.sweep(spring, 0.0008, STEEL, (0.6, 0.58, 0.55), 4, 1)
        k.sweep([at + [x, y + 0.01, 0.01], at + [x * 1.04, y + 0.05 * s, -0.012], at + [x * 0.9, y + 0.07 * s, -0.02]], 0.0018, PLATED, GOLD, 6, 3)
    # The choke's round housing on the other side.
    k.lathe([(0.0, 0.0), (0.02, 0.0), (0.024, 0.005), (0.024, 0.012), (0.02, 0.018), (0.0, 0.018)], at + [-side * half * 1.0 * s, 0.052 * s, 0.01], (-side, 0, 0), PLASTIC, (0.04, 0.04, 0.04), 20)
    inlet = at + [-side * half * 0.5 * s, 0.05 * s, -(long + 0.02) * s]
    k.lathe([(0.008, 0.0), (0.008, 0.012), (0.005, 0.012), (0.005, 0.02)], inlet, (0, 0, -1), PLATED, GOLD, 6, 0.0005)
    return at + [0, 0.098 * s, 0], inlet - [0, 0, 0.016], at + [x, y + 0.02, 0.03]


def air_cleaner(k, at, r=0.17, high=0.062, snout=None, stuff=BLACK, tint=DARK, open_element=False, lid=None):
    """The round pan over a carburettor; it tips once the car is wrecked.
    `snout`: the way its inlet points, with a length."""
    at = np.asarray(at, float)
    hang = lambda p: np.column_stack([np.zeros(len(p)), np.ones(len(p)), np.clip(0.5 - 0.5 * (p[:, 0] - p[:, 0].mean()) / 0.17, 0, 1) * 0.25])
    lid_stuff, lid_tint = lid or (stuff, tint)
    if open_element:
        k.lathe([(0.05, 0.0), (r * 0.97, 0.0), (r, 0.004), (r, 0.012), (r * 0.97, 0.012)], at, (0, 1, 0), CHROME, (0.72, 0.72, 0.73), 40, 0.002, hang)
        pleats = 72 if k.near else 20
        a = np.linspace(0, math.tau, pleats * 2 + 1)
        wave = np.where(np.arange(pleats * 2 + 1) % 2 == 0, r * 0.93, r * 0.90)
        rows = [np.column_stack([at[0] + np.cos(a) * wave, np.full(len(a), y + at[1]), at[2] + np.sin(a) * wave]) for y in (0.011, high - 0.010)]
        k.sheet(rows, PAINTED, (0.50, 0.42, 0.28), hang)
    else:
        k.lathe([(0.05, 0.004), (r * 0.9, 0.0), (r * 0.98, 0.006), (r, 0.014), (r, high - 0.014), (r * 1.012, high - 0.010)], at, (0, 1, 0), stuff, tint, 40, 0.004, hang)
    k.lathe([(r * 1.015, high - 0.014), (r * 1.02, high - 0.006), (r * 0.99, high), (r * 0.90, high + 0.002), (r * 0.86, high - 0.004), (r * 0.42, high - 0.003), (r * 0.36, high + 0.006), (r * 0.08, high + 0.008), (0.0, high + 0.008)], at, (0, 1, 0), lid_stuff, lid_tint, 44, 0.004, hang)
    k.lathe([(0.008, 0.0), (0.008, 0.008), (0.003, 0.009), (0.003, 0.016), (0.0, 0.016)], at + [0, high + 0.008, 0], (0, 1, 0), STEEL, (0.66, 0.64, 0.6), 8, 0.0005, hang)
    if k.near:
        for s in (-1, 1):  # wings of the nut
            k.box((0.016, 0.014, 0.003), at + [s * 0.011, high + 0.018, 0], STEEL, (0.66, 0.64, 0.6), turned(0, 0, -s * 20), 0.0012, hang)
    if snout is not None:
        way = unit(np.asarray(snout, float))
        long = np.linalg.norm(snout)
        turn = frame(way)
        k.prism([(-0.042, -0.02), (0.042, -0.02), (0.042, 0.02), (-0.042, 0.02)], r * 0.9, r + long, stuff, tint, 0.012, 0.002, 3, at + [0, high * 0.5, 0], turn, 2, scale_to=(0.85, 0.95, 0, 0), follow=hang)
        k.prism([(-0.033, -0.015), (0.033, -0.015), (0.033, 0.015), (-0.033, 0.015)], r + long - 0.001, r + long + 0.0006, BLACK, (0.004, 0.004, 0.004), 0.01, 0.0002, 1, at + [0, high * 0.5, 0], turn, follow=hang)
        k.lathe([(0.0, 0.0), (0.022, 0.0), (0.026, 0.005), (0.026, 0.012), (0.012, 0.018), (0.0, 0.018)], at + way * (r + long * 0.5) + [0, high * 0.5 + 0.02, 0], (0, 1, 0), PLATED, GOLD, 16, follow=hang)
        return at + way * (r + long) + [0, high * 0.5, 0]
    return at + [0, high, 0]


def oval(k, points, wide, tall, stuff, tint, up=(0, 1, 0), sides=14, per=5, follow=None):
    """A cast passage: a flattened tube."""
    k.sweep(points, wide, stuff, tint, sides, per, True, tall / wide, up, follow=follow)


def mount(k, at, side):
    """Engine mount: a rubber block between two plates."""
    at = np.asarray(at, float)
    turn = turned(0, 0, -side * 40)
    k.box((0.07, 0.008, 0.08), at, BLACK, DARK, turn)
    k.box((0.055, 0.035, 0.065), at + turn @ vec(0, -0.02, 0), RUBBER, (0.03, 0.03, 0.03), turn, 0.006)
    k.box((0.08, 0.008, 0.09), at + turn @ vec(0, -0.042, 0), BLACK, DARK, turn)
    k.bolt(at + turn @ vec(0.02, 0.004, 0), turn @ vec(0, 1, 0), 0.008)


def downpipe(k, points, r=0.028):
    """From a manifold, with its flange."""
    points = np.asarray(points, float)
    d = unit(points[1] - points[0])
    k.disc(points[0], d, r * 1.7, 0.010, IRON, (0.24, 0.15, 0.10), 16)
    k.sweep(points, r, EXHAUST, (0.30, 0.20, 0.14), 14, 7, True)


# --- Inline engines ------------------------------------------------------------------------

def inline(k, cylinders, pitch=0.105, deck=0.215, head=0.085, half=0.10, alloy_head=False, cams=0, ports=1, cross_flow=False, injected=False, fan_radius=0.19, lengthwise=True, box_length=0.42, cleaner=None, accessories=1, cover_stuff=COVER_PAINT, diesel=False):
    """`cams`: 0 pushrods and a tin cover, 1 a camshaft on top, 2 twin cams.
    `ports`: the side (1 right) the carburettor or injection is on; `cross_flow`
    puts the exhaust on the other. `diesel`: a pump in line and steel pipes to
    the injectors, and nothing that makes a spark."""
    k.follow = WITH
    length = cylinders * pitch + 0.035
    s = ports
    e = -s if cross_flow else s
    iron = (ENGINE_PAINT, (1, 1, 1))
    # Crankcase and block: a skirt, a waist and the water jacket above it.
    k.prism([(-half - 0.035, -0.06), (half + 0.035, -0.06), (half + 0.03, 0.0), (half * 0.93, 0.05), (half * 0.98, 0.075), (half * 0.98, deck), (-half * 0.98, deck), (-half * 0.98, 0.075), (-half * 0.93, 0.05), (-half - 0.03, 0.0)],
            0.0, length, *iron, [0.01, 0.01, 0.02, 0.015, 0.012, 0.004, 0.004, 0.012, 0.015, 0.02], 0.006, curve=2)
    for side in (-1, 1):
        x = side * half * 0.98
        # A rib along the jacket, core plugs, pads for the cylinders, the casting's rim.
        k.box((0.012, 0.012, length - 0.02), (x, deck - 0.012, length / 2), *iron, bevel=0.004)
        k.box((0.010, 0.014, length - 0.02), (side * (half + 0.033), -0.052, length / 2), *iron, bevel=0.004)
        for i in range(cylinders):
            z = (i + 0.5) * pitch + 0.0175
            k.prism([(-pitch * 0.36, 0.085), (pitch * 0.36, 0.085), (pitch * 0.36, deck - 0.024), (-pitch * 0.36, deck - 0.024)], 0, 0.006, *iron, 0.02, 0.003, 1, (x, 0, z), turned(0, 90 * side, 0), 3)
            if i % 2 == 0 or cylinders == 4:
                k.lathe([(0.021, 0.0), (0.021, 0.003), (0.017, 0.004), (0.016, 0.0015), (0.0, 0.0015)], (x + side * 0.006, 0.12, z), (side, 0, 0), STEEL, (0.45, 0.38, 0.28), 18, 0.0008)
        for z in np.linspace(0.05, length - 0.05, 3):
            k.box((0.02, 0.05, 0.014), (side * (half + 0.018), 0.015, z), *iron, turned(0, 0, side * 28), 0.005)
    sump(k, half * 0.92, -0.06, 0.13, 0.005, length - 0.005, 0.2, back=lengthwise)
    # Head, with its gasket.
    top = deck + head
    k.prism([(-half * 1.0, deck), (half * 1.0, deck), (half * 1.0, deck + 0.003), (-half * 1.0, deck + 0.003)], 0.004, length - 0.004, STEEL, (0.3, 0.27, 0.24), 0.001, 0.0005, 1)
    hs, ht = (ALLOY, CAST) if alloy_head else iron
    wide = half * (1.18 if cams == 2 else 1.0)
    k.prism([(-half * 0.93, deck + 0.003), (half * 0.93, deck + 0.003), (wide, deck + 0.03), (wide, top), (-wide, top), (-wide, deck + 0.03)], 0.002, length - 0.002, hs, ht, [0.004, 0.004, 0.012, 0.004, 0.004, 0.012], 0.005, curve=2)
    # Cover.
    cs, ct = cover_stuff if isinstance(cover_stuff, tuple) else (cover_stuff, (1, 1, 1))
    if cams == 2:
        rise = 0.062
        for side in (-1, 1):
            k.prism([(side * 0.022, top), (side * (wide + 0.002), top), (side * (wide + 0.002), top + 0.012), (side * (wide - 0.008), top + 0.045), (side * (wide - 0.03), top + rise), (side * 0.045, top + rise), (side * 0.028, top + 0.04)],
                    0.006, length - 0.004, cs, ct, [0.002, 0.004, 0.012, 0.02, 0.02, 0.012, 0.01], 0.008, curve=3)
            for z in np.linspace(0.03, length - 0.03, 5):
                k.lathe([(0.011, 0.0), (0.011, 0.018)], (side * (wide + 0.002), top, z), (0, 1, 0), cs, ct, 12)
                k.bolt((side * (wide + 0.002), top + 0.018, z), (0, 1, 0), 0.0055)
            for j in range(3):  # ribs cast along the top
                k.box((0.004, 0.005, length - 0.06), (side * (0.06 + j * 0.016), top + rise + 0.0015, length / 2), cs, ct, bevel=0.0015)
        k.prism([(-0.024, top + 0.018), (0.024, top + 0.018), (0.024, top + 0.026), (-0.024, top + 0.026)], 0.01, length - 0.008, cs, ct, 0.002)
        cover_top = top + rise
    else:
        rise = 0.085 if cams == 0 else 0.07
        w = half * (0.80 if cams == 0 else 0.84)
        k.prism([(-w - 0.010, top), (w + 0.010, top), (w + 0.010, top + 0.004), (w, top + 0.006), (w * 0.94, top + rise * 0.72), (w * 0.66, top + rise), (-w * 0.66, top + rise), (-w * 0.94, top + rise * 0.72), (-w, top + 0.006), (-w - 0.010, top + 0.004)],
                0.010, length - 0.010, cs, ct, [0.001, 0.001, 0.001, 0.003, 0.02, 0.03, 0.03, 0.02, 0.003, 0.001], 0.010, curve=3)
        for side in (-1, 1):
            for z in np.linspace(0.035, length - 0.035, 4 if cylinders == 4 else 5):
                k.box((0.022, 0.003, 0.026), (side * (w + 0.002), top + 0.006, z), cs, ct, bevel=0.001)
                k.bolt((side * (w + 0.004), top + 0.007, z), (0, 1, 0), 0.006)
        for z in np.linspace(pitch, length - pitch, cylinders - 1):  # pressed swages
            k.box((w * 1.15, 0.004, 0.02), (0, top + rise + 0.0005, z), cs, ct, bevel=0.002)
        cover_top = top + rise
    filler_cap(k, (0 if cams < 2 else -s * 0.066, cover_top, pitch * 0.55), (0, 1, 0))
    # Breather hose from the cover.
    pcv = vec(s * 0.02, cover_top, length - 0.07)
    k.lathe([(0.011, 0), (0.011, 0.012), (0.008, 0.012), (0.008, 0.03)], pcv, (0, 1, 0), PLASTIC, (0.03, 0.03, 0.03), 12)
    # Front: timing cover, water pump, pulleys.
    if cams:
        k.prism([(-half * 0.95, -0.05), (half * 0.95, -0.05), (half * 1.02, 0.1), (half * 1.0, top + 0.02), (half * 0.6, cover_top - 0.006), (-half * 0.6, cover_top - 0.006), (-half * 1.0, top + 0.02), (-half * 1.02, 0.1)], -0.042, 0.0, PLASTIC, (0.045, 0.045, 0.047), 0.03, 0.006, 1, curve=3)
        for x, y in ((-0.8, 0.0), (0.8, 0.0), (-0.85, 0.2), (0.85, 0.2), (0.0, top + 0.05), (0.0, 0.14)):
            k.bolt((x * half, y, -0.042), (0, 0, -1), 0.0055)
        for y in (0.07, 0.2):
            k.box((half * 1.5, 0.006, 0.004), (0, y, -0.043), PLASTIC, (0.045, 0.045, 0.047), bevel=0.0015)
        zf = -0.05
    else:
        k.prism([(-0.075, -0.06), (0.075, -0.06), (0.085, 0.0), (0.055, 0.11), (-0.055, 0.11), (-0.085, 0.0)], -0.02, 0.0, ALLOY, CAST, 0.025, 0.004, 1, curve=3)
        zf = -0.022
    damper(k, (0, 0, zf - 0.05), 0.08, 2)
    pump = vec(0.0, deck - 0.035, zf) if lengthwise else vec(s * 0.075, 0.10, zf)
    k.lathe([(0.06, 0.04), (0.06, 0.0), (0.05, -0.006), (0.032, -0.012), (0.026, -0.05)], pump - [0, 0, 0.0], (0, 0, 1), IRON if lengthwise else ALLOY, (0.25, 0.23, 0.21) if lengthwise else CAST, 24, 0.003)
    k.pulley(pump + [0, 0, -0.066 - (0.0 if lengthwise else 0.0)], 0.062, 0.030, 2)
    alt = vec(s * (half + 0.10), 0.10 if lengthwise else 0.17, zf - 0.066) if not (cams == 2) else vec(-s * (half + 0.085), 0.10, zf - 0.066)
    if lengthwise:
        alt[0] = -e * (half + 0.085) if cross_flow else -s * (half + 0.09)
        alt[1] = 0.13
    a_stud = alternator(k, alt, 0.062)
    side = math.copysign(1, alt[0])
    bracket(k, (side * half * 0.5, alt[1] + 0.07), (alt[0], alt[1] + 0.07), alt[2] + 0.045, 0.024)
    bracket(k, (side * half * 0.8, alt[1] - 0.075), (alt[0], alt[1] - 0.07), alt[2] + 0.06, 0.03)
    sets = [[(0, 0, 0.066), (pump[0], pump[1], 0.060), (alt[0], alt[1], 0.033)]]
    ps = None
    if accessories:
        steer = vec(-side * (half + 0.065), 0.055, zf - 0.050)
        ps = power_steering(k, steer)
        bracket(k, (-side * half * 0.6, 0.05), (steer[0], 0.055), steer[2] + 0.03, 0.05)
        sets.append([(0, 0, 0.066), (steer[0], steer[1], 0.058)])
    belts(k, sets, zf - 0.058)
    if fan_radius:
        fan(k, pump + [0, 0, -0.138], fan_radius, 5 if cylinders == 6 else 4, cylinders == 6)
    hub = pump + [0, 0, -0.138] if fan_radius else None
    # Thermostat housing and hoses.
    stat = vec(s * 0.02, top - 0.02, -0.004) if lengthwise else vec(-s * 0.03, top - 0.03, length + 0.02)
    way = vec(0, 0.35, -1.0) if lengthwise else vec(-s * 0.8, 0.5, 0.4)
    if cams and lengthwise:
        stat = vec(-e * half * 0.9, top - 0.02, 0.05)
        way = vec(-e * 1.0, 0.5, -0.5)
    k.lathe([(0.030, -0.03), (0.034, 0.0), (0.030, 0.014), (0.022, 0.022), (0.0195, 0.03), (0.0195, 0.055), (0.0215, 0.058), (0.0195, 0.062)], stat, way, ALLOY, CAST, 20, 0.002)
    water_out = stat + unit(way) * 0.045
    water_in = pump + [-s * 0.045, -0.025, 0.004]
    low = vec(-s * 1.0, -0.35, -0.15) if lengthwise else vec(-s, -0.2, 0.1)
    k.lathe([(0.019, 0.0), (0.019, 0.045), (0.021, 0.048), (0.019, 0.052)], water_in, low, IRON if lengthwise else ALLOY, (0.25, 0.23, 0.21) if lengthwise else CAST, 18)
    water_in = water_in + unit(low) * 0.035
    # Ports: exhaust manifold.
    zs = [(i + 0.5) * pitch + 0.0175 for i in range(cylinders)]
    face = wide if cams == 2 else half
    py = deck + head * 0.45
    log_y = py - (0.055 if cross_flow else 0.075)
    log_x = e * (face + 0.060)
    for z in zs:
        k.box((0.010, 0.05, 0.052), (e * (face + 0.005), py - 0.004, z), IRON, (0.30, 0.18, 0.12), bevel=0.004)
        oval(k, [(e * (face + 0.006), py - 0.004, z), (e * (face + 0.035), py - 0.012, z), (log_x, log_y, z + (length / 2 - z) * 0.12)], 0.021, 0.018, IRON, (0.30, 0.18, 0.12))
        k.bolts([(e * (face + 0.010), py + 0.016, z - 0.02), (e * (face + 0.010), py - 0.024, z + 0.02)], (e, 0, 0), 0.0065, tint=(0.35, 0.2, 0.12))
    k.sweep([(log_x, log_y, zs[0] - 0.02), (log_x, log_y - 0.004, zs[0] + 0.03), (log_x, log_y - 0.01, length * 0.5), (log_x, log_y - 0.004, zs[-1] - 0.03), (log_x, log_y, zs[-1] + 0.02)], [0.018, 0.024, 0.029, 0.024, 0.018], IRON, (0.30, 0.18, 0.12), 14, 5, True)
    if cross_flow and not lengthwise and cams == 2:
        # A pressed shield over it.
        rows = [[(log_x + e * 0.036 * math.cos(a) , log_y + 0.014 + 0.05 * math.sin(a), z) for z in np.linspace(zs[0] - 0.03, zs[-1] + 0.03, 9)] for a in np.linspace(-0.9, 2.1, 8)]
        k.sheet(rows, EXHAUST, (0.42, 0.36, 0.30), thick=0.0015)
        for z in (zs[0], zs[-1]):
            k.bolt((log_x + e * 0.022, log_y + 0.060, z), (e * 0.5, 1, 0), 0.007, tint=(0.35, 0.2, 0.12))
    low_end = vec(log_x, log_y - 0.03, length * (0.55 if lengthwise else 0.5))
    k.sweep([(log_x, log_y - 0.01, low_end[2]), (log_x, log_y - 0.055, low_end[2])], 0.026, IRON, (0.30, 0.18, 0.12), 14, 2)
    exhaust = [(low_end + [0, -0.03, 0], e)]
    # Intake.
    i_face = s * face
    res = {}
    if diesel:
        res.update(spray(k, s, half, deck, head, zs, pitch, length, (hs, ht)))
        mx, my = res["log"]
        k.sweep([pcv + [0, 0.026, 0], pcv + [s * 0.03, 0.045, -0.005], (mx - s * 0.03, my + 0.05, length - 0.10), (mx, my + 0.018, length - 0.11)], 0.008, RUBBER, DARK, 10)
    elif injected:
        plenum_x, plenum_y = s * (face + 0.155), py + (0.055 if cams < 2 else 0.045)
        for z in zs:
            k.box((0.012, 0.045, 0.06), (i_face + s * 0.006, py, z), ALLOY, CAST, bevel=0.004)
            oval(k, [(i_face + s * 0.008, py, z), (i_face + s * 0.05, py + 0.012, z), (i_face + s * 0.105, py + 0.02, z), (plenum_x, plenum_y, z + (length / 2 - z) * 0.1)], 0.020, 0.018, ALLOY, CAST)
            k.bolts([(i_face + s * 0.012, py + 0.014, z - 0.023), (i_face + s * 0.012, py - 0.014, z + 0.023)], (s, 0, 0), 0.006)
        k.prism([(-0.038, -0.034), (0.038, -0.034), (0.038, 0.034), (-0.038, 0.034)], zs[0] - 0.045, zs[-1] + 0.04, ALLOY, CAST, 0.022, 0.012, at=(plenum_x, plenum_y, 0), curve=3)
        for j in range(6):
            k.box((0.070, 0.006, 0.006), (plenum_x, plenum_y + 0.034, zs[0] + (zs[-1] - zs[0]) * j / 5), ALLOY, CAST, bevel=0.002)
        # Fuel rail and injectors.
        rx, ry = i_face + s * 0.042, py + 0.062
        k.sweep([(rx, ry, zs[0] - 0.05), (rx, ry, zs[-1] + 0.03)], 0.0085, STEEL, (0.66, 0.6, 0.45), 12, 1, True)
        for z in zs:
            d = unit(vec(-s * 0.35, -1, 0))
            k.lathe([(0.006, 0.0), (0.010, 0.006), (0.010, 0.03), (0.006, 0.034), (0.006, 0.05)], (rx, ry, z), d, PLASTIC, (0.03, 0.03, 0.03) if cams == 2 else (0.35, 0.2, 0.03), 12)
            k.box((0.014, 0.014, 0.02), (rx + s * 0.014, ry - 0.016, z), PLASTIC, (0.04, 0.04, 0.045))
            k.wire([(rx + s * 0.02, ry - 0.014, z), (rx + s * 0.035, ry + 0.012, z + 0.01), (rx + s * 0.03, ry + 0.022, z + 0.035)], 0.003)
        k.loom([(rx + s * 0.03, ry + 0.020, zs[0] - 0.01), (rx + s * 0.03, ry + 0.024, length * 0.5), (rx + s * 0.03, ry + 0.018, zs[-1] + 0.03), (rx, ry + 0.01, length + 0.06)], 0.008)
        k.lathe([(0.0, 0), (0.016, 0), (0.019, 0.006), (0.019, 0.02), (0.012, 0.028), (0.0, 0.028)], (rx, ry, zs[-1] + 0.03), (0, 0, 1), PLATED, GOLD, 16)
        # Throttle body at the end by the gearbox.
        tb = vec(plenum_x, plenum_y, zs[-1] + 0.038)
        k.lathe([(0.042, 0.0), (0.042, 0.010), (0.032, 0.012), (0.032, 0.05), (0.035, 0.052), (0.035, 0.06), (0.027, 0.06), (0.027, 0.02), (0.0, 0.02)], tb, (0, 0, 1), ALLOY, (0.62, 0.61, 0.59), 24, 0.001)
        k.prism([(-0.012, -0.018), (0.014, -0.018), (0.024, 0.018), (-0.012, 0.022)], 0, 0.004, PLATED, GOLD, 0.008, 0.001, 1, tb + [s * 0.036, 0, 0.03], turned(0, 90 * s, 0))
        k.box((0.03, 0.03, 0.026), tb + [-s * 0.045, 0, 0.032], PLASTIC, (0.03, 0.03, 0.032))
        res["throttle"] = (tb + [0, 0, 0.056], vec(0, 0, 1), 0.035)
        res["cable"] = tb + [s * 0.04, 0.01, 0.03]
        res["fuel"] = vec(rx, ry, zs[-1] + 0.055)
        res["top"] = max(cover_top + 0.03, plenum_y + 0.04)
        k.sweep([pcv + [0, 0.026, 0], pcv + [s * 0.02, 0.05, 0], (plenum_x - s * 0.02, plenum_y + 0.06, length - 0.09), (plenum_x, plenum_y + 0.03, length - 0.08)], 0.008, RUBBER, DARK, 10)
    else:
        mx, my = s * (face + 0.085), py + 0.016
        mz = length * 0.5
        for j, z in enumerate(zs):
            k.box((0.012, 0.045, 0.05), (i_face + s * 0.006, py + 0.008, z), ALLOY if alloy_head else IRON, CAST if alloy_head else (0.27, 0.24, 0.21), bevel=0.004)
        ms, mt = (ALLOY, CAST) if alloy_head else (IRON, (0.27, 0.24, 0.21))
        for z in (zs if cylinders == 4 else [(zs[i] + zs[i + 1]) / 2 for i in range(0, 6, 2)]):
            oval(k, [(i_face + s * 0.008, py + 0.008, z), (i_face + s * 0.045, py + 0.014, z + (mz - z) * 0.1), (mx, my, z + (mz - z) * 0.45)], 0.022, 0.018, ms, mt)
        k.sweep([(mx, my, zs[0] + 0.02), (mx, my, mz), (mx, my, zs[-1] - 0.02)], 0.024, ms, mt, 14, 4, True)
        k.box((0.085, 0.045, 0.10), (mx, my + 0.016, mz), ms, mt, bevel=0.01)
        k.box((0.088, 0.006, 0.105), (mx, my + 0.0425, mz), PLASTIC, (0.03, 0.025, 0.02), bevel=0.001)
        top_, inlet, lever = carburettor(k, (mx, my + 0.0455, mz), 2, 0.95, s)
        res["fuel_in"], res["cable"] = inlet, lever
        cleaner = cleaner or {}
        r = cleaner.get("r", 0.15)
        at = vec(mx - s * 0.02, max(top_[1] - 0.004, cover_top + 0.012 if r > 0.1 and abs(mx) - 0.02 - r < w else 0), mz)
        k.lathe([(0.046, 0.0), (0.046, at[1] - top_[1] + 0.014)], top_ - [s * 0.0, 0.008, 0], (0, 1, 0), BLACK, DARK, 22)
        res["snout"] = air_cleaner(k, at, r, cleaner.get("high", 0.058), cleaner.get("snout"), *cleaner.get("look", (BLACK, DARK)))
        res["top"] = at[1] + cleaner.get("high", 0.058) + 0.03
        k.sweep([pcv + [0, 0.026, 0], pcv + [s * 0.02, 0.04, -0.005], pcv + [s * 0.06, 0.0, -0.05], (mx, my + 0.03, mz + 0.06)], 0.008, RUBBER, DARK, 10)
        # Mechanical fuel pump low on the block, and its line up.
        fp = vec(-s * (half + 0.0), 0.045, pitch * 1.1)
        k.lathe([(0.018, 0.0), (0.018, 0.014), (0.034, 0.020), (0.036, 0.030), (0.034, 0.036), (0.026, 0.056), (0.0, 0.058)], fp, (-s, 0.25, 0), PLATED, (0.62, 0.55, 0.4), 22)
        k.sweep([fp + [-s * 0.045, 0.035, 0], fp + [-s * 0.05, 0.08, -0.03], (-s * half * 0.9, top - 0.03, -0.012), (0, top + 0.015, -0.016), (mx - s * 0.05, my + 0.07, zs[0] - 0.02), inlet + [0, 0, -0.04], inlet], 0.004, STEEL, (0.55, 0.52, 0.47), 8)
        res["fuel"] = fp + [-s * 0.04, 0.0, 0.03]
    # Plugs, distributor, leads.
    plug_side = s if diesel else -s if not cross_flow else e
    plugs = []
    for z in zs if not diesel else ():
        if cams == 2:
            at, out = vec(0, top + 0.022, z), vec(0, 1, 0)
            k.lathe([(0.015, 0.0), (0.015, 0.010), (0.012, 0.014), (0.005, 0.022)], at, out, RUBBER, (0.03, 0.03, 0.032), 14)
            plugs.append((at + [0, 0.022, 0], out))
        else:
            out = unit(vec(plug_side, 0.25, 0))
            at = vec(plug_side * half * 0.99, deck + 0.03 if not cross_flow else py + 0.018, z + (0.0 if not cross_flow else pitch * 0.28))
            plugs.append((spark_plug(k, at, out), out))
    if diesel:
        pass
    elif cams == 2:
        # Coils on one end of the cover, leads to the plugs.
        pack = vec(0, cover_top + 0.002, length - 0.035)
        k.box((0.10, 0.036, 0.055), pack + [0, 0.018, 0], PLASTIC, (0.035, 0.035, 0.037), bevel=0.006)
        for j, (p, out) in enumerate(plugs):
            tower = pack + [(j % 2 - 0.5) * 0.05, 0.036, (j // 2 - 0.5) * 0.026]
            k.lathe([(0.009, 0), (0.008, 0.018), (0.005, 0.024)], tower, (0, 1, 0), RUBBER, (0.04, 0.04, 0.042), 12)
            x = (j - 1.5) * 0.008
            k.wire([tower + [0, 0.022, 0], tower + [0, 0.036, -0.012], (x, cover_top + 0.016, length - 0.10 - 0.01 * j), (x, top + 0.052, p[2] + 0.03), p + [0, 0.012, 0.006], p], 0.0042, (0.05, 0.05, 0.055))
        res["coil"] = pack + [0.05, 0.02, 0]
    else:
        if cams == 1:
            tops, way, mid = distributor(k, (plug_side * half * 0.35, top - 0.015, length + 0.02), (0, 0.15, 1), cylinders)
        else:
            tops, way, mid = distributor(k, (plug_side * (half + 0.045), 0.16, length * 0.46), (plug_side * 0.35, 1, 0), cylinders)
        order = sorted(range(cylinders), key=lambda i: -tops[i][2] if cams == 0 else -tops[i][1])
        for j, (p, out) in enumerate(plugs):
            a = tops[order[(j * 2) % cylinders if cylinders % 2 else (cylinders - 1 - j)]]
            if cams == 1:
                via = [vec(plug_side * (half + 0.035 + j * 0.003), top + 0.030 + j * 0.006, length - 0.01), vec(plug_side * (half + 0.055), top + 0.012 + j * 0.005, (p[2] + length) / 2 + 0.01)] if p[2] < length - 0.1 else [vec(plug_side * (half + 0.05), top + 0.02, length + 0.01)]
            else:
                via = [vec(plug_side * (half + 0.075), 0.335 + 0.006 * (j % 3), (a[2] + p[2]) / 2)]
            lead(k, a, way, p, out, via)
        c_at = vec(-plug_side * half * 0.3, top - 0.05, length + 0.03) if cams == 1 else vec(plug_side * (half + 0.040), 0.115, length * 0.78)
        out_ = coil(k, c_at, (0, 1, 0.15) if cams == 1 else (plug_side * 0.3, 1, 0))
        k.wire([mid, mid + way * 0.025, (mid + out_) / 2 + [0, 0.05, 0.0], out_ + [0, 0.025, 0], out_], 0.0042)
        res["coil"] = out_ - [0, 0.02, 0]
    if diesel:  # behind the pump, away from the exhaust
        oil_filter(k, (s * half, 0.02, length - 0.13), (s, -0.25, 0), (0.05, 0.05, 0.055))
        dipstick(k, (s * (half + 0.03), 0.0, length - 0.05), (s * (half + 0.03), top + 0.03, length - 0.02))
    else:
        oil_filter(k, (-s * (half + 0.0), 0.02, length * 0.62 if lengthwise else length * 0.35), (-s, -0.25, 0))
        dipstick(k, (-s * (half + 0.03), 0.0, length * 0.36), (-s * (half + 0.045), top + 0.02, length * 0.30))
    st = starter(k, (-plug_side * (half + 0.045) if lengthwise else e * (half + 0.05), -0.015, length - 0.14), 1)
    if lengthwise:
        gearbox(k, length, 0.165, box_length)
        for side in (-1, 1):
            k.box((0.05, 0.05, 0.08), (side * (half + 0.045), -0.01, length * 0.42), BLACK, DARK, turned(0, 0, side * 25))
            mount(k, (side * (half + 0.085), -0.03, length * 0.42), side)
    res.update(length=length, water_out=water_out, out_way=unit(way) if not isinstance(way, list) else way, water_in=water_in, in_way=unit(low), exhaust=exhaust, alternator=a_stud, starter=st, hub=hub, front=zf - 0.145 if fan_radius else zf - 0.07, steering=ps,
               heater=[vec((-s if diesel else s) * half * 0.5, top - 0.03, length + 0.004), pump + [s * 0.05, 0.02, 0.01]], cover_top=cover_top, half=face)
    res["out_way"] = unit(stat_way(water_out, stat))
    return res


def stat_way(a, b):
    return np.asarray(a) - np.asarray(b)


def transaxle(k, length, side=1):
    """Gearbox and final drive of a front-driven car, beyond the engine's end;
    `side` (x) is towards the axle. Returns the final drive's middle."""
    k.follow = WITH
    k.prism([(-0.15, -0.09), (0.15, -0.09), (0.17, 0.02), (0.12, 0.15), (0.0, 0.18), (-0.12, 0.15), (-0.16, 0.02)], length, length + 0.11, ALLOY, CAST, 0.05, 0.006, 2, curve=3)
    k.prism([(-0.16, -0.10), (0.16, -0.10), (0.18, 0.02), (0.128, 0.16), (0.0, 0.19), (-0.128, 0.16), (-0.17, 0.02)], length - 0.002, length + 0.016, ALLOY, CAST, 0.05, 0.003, 1, curve=3)
    for a in np.linspace(0.3, 2.8, 6):
        k.bolt((math.cos(a) * 0.15, 0.03 + math.sin(a) * 0.142, length + 0.016), (0, 0, 1), 0.008)
    k.prism([(-0.11, -0.10), (0.12, -0.10), (0.14, 0.0), (0.09, 0.10), (-0.07, 0.12), (-0.13, 0.03)], length + 0.10, length + 0.30, ALLOY, CAST, 0.04, 0.012, 3, curve=3)
    for z in (length + 0.15, length + 0.20, length + 0.25):
        k.prism([(-0.118, -0.10), (0.128, -0.10), (0.147, 0.0), (0.097, 0.107), (-0.076, 0.127), (-0.137, 0.03)], z, z + 0.006, ALLOY, CAST, 0.04, 0.002, 1, curve=3)
    diff = vec(side * 0.17, -0.06, length + 0.09)
    k.lathe([(0.0, -0.10), (0.05, -0.10), (0.06, -0.075), (0.10, -0.05), (0.11, 0.0), (0.10, 0.05), (0.06, 0.075), (0.05, 0.10), (0.0, 0.10)], diff, (0, 0, 1), ALLOY, CAST, 26, 0.008)
    # Shift linkage and a speedometer cable.
    k.box((0.05, 0.006, 0.02), (0.02, 0.128, length + 0.2), PLATED, GOLD, turned(0, 25, 0))
    k.bolt((0.0, 0.13, length + 0.2), (0, 1, 0), 0.007)
    k.wire([(0.04, 0.132, length + 0.2), (side * 0.12, 0.15, length + 0.17), (side * 0.24, 0.12, length + 0.1)], 0.005, (0.04, 0.04, 0.04))
    return diff


# --- Diesels ---------------------------------------------------------------------------------

def injection_pump(k, at, count, s):
    """In line like the engine: one barrel for each cylinder, the governor's
    drum behind them. `at`: the middle of its front face; `s`: the side away
    from the engine. Returns the pipes' unions and the lever."""
    at = vec(*at)
    step = 0.032
    long = count * step + 0.026
    body = (ALLOY, CAST)
    k.lathe([(0.0, -0.045), (0.030, -0.045), (0.034, -0.035), (0.034, -0.012), (0.050, -0.010), (0.050, 0.004), (0.0, 0.004)], at, (0, 0, 1), IRON, (0.25, 0.23, 0.21), 24, 0.002)
    for i in range(3):
        a = i * math.tau / 3 + 0.5
        k.bolt(at + [math.cos(a) * 0.041, math.sin(a) * 0.041, -0.010], (0, 0, -1), 0.007)
    k.prism([(-0.034, -0.050), (0.034, -0.050), (0.036, 0.0), (0.030, 0.046), (-0.030, 0.046), (-0.036, 0.0)], 0.0, long, *body, 0.007, 0.004, 2, at, curve=2)
    # The side cover, with its screws and the maker's plate left blank.
    k.box((0.005, 0.040, long - 0.03), at + [s * 0.0365, 0.008, long / 2], *body, bevel=0.002)
    for z in (0.022, long - 0.022):
        for y in (-0.006, 0.022):
            k.bolt(at + [s * 0.039, y, z], (s, 0, 0), 0.005)
    k.box((0.002, 0.014, 0.036), at + [s * 0.040, 0.010, long / 2], STEEL, (0.5, 0.48, 0.42), bevel=0.0005)
    tops = []
    for i in range(count):
        p = at + [0, 0.044, 0.026 + step * (i + 0.1)]
        k.lathe([(0.0125, 0.0), (0.0125, 0.010), (0.010, 0.012), (0.010, 0.024), (0.0, 0.024)], p, (0, 1, 0), STEEL, (0.45, 0.43, 0.40), 12, 0.001)
        k.lathe([(0.0088, 0.020), (0.0088, 0.034), (0.005, 0.037)], p, (0, 1, 0), PLATED, GOLD, 6, 0.0006)
        tops.append(p + [0, 0.034, 0])
    back = at + [0, -0.004, long]
    k.lathe([(0.050, 0.0), (0.055, 0.006), (0.055, 0.040), (0.046, 0.054), (0.020, 0.060), (0.0, 0.060)], back, (0, 0, 1), *body, 28, 0.003)
    for i in range(6):
        a = i * math.tau / 6 + 0.3
        k.bolt(back + [math.cos(a) * 0.047, math.sin(a) * 0.047, 0.046], (0, 0, 1), 0.005)
    # Lever, its stop screw, and the little lift pump with its knob for priming.
    pivot = back + [s * 0.052, 0.026, 0.022]
    k.lathe([(0.0, 0.0), (0.010, 0.0), (0.010, 0.014), (0.0, 0.014)], pivot, (s, 0, 0), STEEL, (0.45, 0.43, 0.40), 14)
    k.box((0.004, 0.055, 0.013), pivot + [s * 0.016, 0.022, 0], PLATED, GOLD, bevel=0.0015)
    lever = pivot + [s * 0.019, 0.046, 0]
    k.bolt(lever, (s, 0, 0), 0.006)
    lift = at + [s * 0.036, -0.030, long * 0.55]
    k.lathe([(0.020, 0.0), (0.020, 0.024), (0.015, 0.028), (0.015, 0.040), (0.0, 0.040)], lift, (s, 0, 0), *body, 18, 0.002)
    k.lathe([(0.008, 0.0), (0.008, 0.030), (0.014, 0.032), (0.015, 0.046), (0.0, 0.049)], lift + [s * 0.016, 0.012, 0.0], (s * 0.35, 1, 0), BLACK, DARK, 14)
    return tops, lever, lift


def spray(k, s, half, deck, head, zs, pitch, length, metal):
    """What a diesel has on its intake side in place of plugs and carburettor."""
    top, py = deck + head, deck + head * 0.45
    face = s * half
    x, y = s * (half + 0.095), py + 0.045
    for z in zs:
        k.box((0.012, 0.045, 0.05), (face + s * 0.006, py, z), *metal, bevel=0.004)
        oval(k, [(face + s * 0.008, py, z), (face + s * 0.045, py + 0.012, z), (x, y, z)], 0.020, 0.017, ALLOY, CAST)
        k.bolts([(face + s * 0.012, py + 0.014, z - 0.02), (face + s * 0.012, py - 0.014, z + 0.02)], (s, 0, 0), 0.006)
    k.sweep([(x, y, zs[0] - 0.03), (x, y, length * 0.5), (x, y, zs[-1] + 0.03)], 0.026, ALLOY, CAST, 16, 4, True)
    mid = vec(x, y, (zs[1] + zs[2]) / 2)
    way = unit(vec(s, 0.1, 0))
    k.lathe([(0.030, 0.0), (0.030, 0.034), (0.033, 0.036), (0.033, 0.042), (0.030, 0.046), (0.026, 0.046), (0.026, 0.02), (0.0, 0.02)], mid, way, ALLOY, CAST, 22, 0.001)
    # Pump, low on the block, and its pipes: along under the intake, then up
    # between its branches. All end within a hand's breadth of each other.
    pump = vec(s * (half + 0.062), 0.105, 0.065)
    tops, lever, lift = injection_pump(k, pump, len(zs), s)
    steel = (STEEL, (0.52, 0.50, 0.46))
    spills = []
    for i, (z, a) in enumerate(zip(zs, tops)):
        zi = z + pitch * 0.45
        out = unit(vec(s * 0.45, 1, 0))
        nozzle = vec(face - s * 0.004, top - 0.010, zi)
        k.lathe([(0.013, 0.0), (0.013, 0.014), (0.010, 0.016), (0.010, 0.040), (0.0, 0.040)], nozzle, out, STEEL, (0.42, 0.40, 0.36), 6, 0.0008)
        k.lathe([(0.0085, 0.036), (0.0085, 0.050), (0.005, 0.053)], nozzle, out, PLATED, GOLD, 6, 0.0006)
        tip = nozzle + out * 0.052
        lane = deck - 0.022 + 0.0068 * (i % 3) - (0.007 if i > 2 else 0.0)
        run = s * (half + 0.040 + 0.008 * (i // 3))
        k.sweep([a, a + [0, 0.010, 0], (run, lane, a[2] + (zi - a[2]) * 0.25), (run, lane, a[2] + (zi - a[2]) * 0.8), (s * (half + 0.034), deck + 0.030, zi), (s * (half + 0.040), top + 0.030, zi), tip + out * 0.016, tip], 0.0033, *steel, 8, 6)
        spills.append(nozzle + out * 0.030 - [0, 0, 0.0])
        # Glow plug under the port.
        g = vec(face, deck + 0.020, z - pitch * 0.28)
        k.lathe([(0.008, 0.0), (0.008, 0.010), (0.005, 0.012), (0.005, 0.024), (0.0, 0.024)], g, (s, 0.1, 0), STEEL, (0.5, 0.47, 0.42), 6, 0.0006)
    for a, b in zip(spills, spills[1:]):  # what leaks past goes back to the tank
        k.wire([a, (a + b) / 2 + [0, 0.012, 0], b], 0.0028, (0.03, 0.03, 0.03))
    bar = [vec(face + s * 0.022, deck + 0.022, z - pitch * 0.28) for z in zs]
    k.sweep([bar[0], bar[-1]], 0.0026, PLATED, COPPER, 6, 1)
    # Filter: a can on an alloy head, ahead of the intake, and the pipes to it.
    can = vec(s * (half + 0.068), 0.285, 0.000)
    k.box((0.075, 0.020, 0.055), can, ALLOY, CAST, bevel=0.006)
    k.box((0.07, 0.030, 0.006), can + [-s * 0.050, -0.006, 0.006], BLACK, DARK, bevel=0.002)
    k.lathe([(0.033, 0.0), (0.033, 0.088), (0.027, 0.098), (0.0, 0.100)], can - [0, 0.010, 0], (0, -1, 0), PAINTED, (0.05, 0.13, 0.26), 24, 0.003)
    k.bolt(can + [0, 0.010, 0], (0, 1, 0), 0.010)
    k.wire([can + [s * 0.03, 0.004, 0.02], can + [s * 0.055, -0.03, 0.05], pump + [s * 0.058, 0.03, 0.05], pump + [s * 0.036, 0.034, 0.03]], 0.0048, (0.03, 0.03, 0.03))
    k.wire([can + [s * 0.03, 0.004, -0.02], can + [s * 0.060, -0.07, 0.01], lift + [s * 0.05, 0.02, -0.04], lift + [s * 0.030, 0.0, -0.012]], 0.0048, (0.03, 0.03, 0.03))
    # No vacuum in a diesel's intake: a pump on the end of the head makes it.
    vac = vec(s * half * 0.5, top - 0.035, length)
    k.lathe([(0.036, -0.002), (0.036, 0.012), (0.030, 0.016), (0.030, 0.034), (0.0, 0.036)], vac, (0, 0, 1), ALLOY, CAST, 24, 0.002)
    k.lathe([(0.008, 0.0), (0.008, 0.028)], vac + [s * 0.026, 0.0, 0.020], (s, 0.5, 0), STEEL, (0.5, 0.47, 0.42), 12)
    return {"log": (x, y), "breath": (mid + way * 0.040, way, 0.030), "cable": lever, "fuel": lift, "coil": bar[-1], "vacuum": vac + [s * 0.05, 0.012, 0.020], "top": top + 0.06}


# --- V engines -----------------------------------------------------------------------------

def vee(k, cylinders=8, pitch=0.112, lean=45.0, deck=0.222, head=0.082, size=1.0, feed="carburettor", headers=False, alloy_heads=False, cover=(COVER_PAINT, (1, 1, 1)), ribbed=False, wide=0.088, front_distributor=False, fan_radius=0.21, lengthwise=True, overhead=False, box_length=0.5, cleaner=None, accessories=True, iron_intake=True):
    """`feed`: carburettor, or injection under "runners" (late V8s) or a
    "plenum" (V6s). `overhead`: camshafts on the heads, so deeper covers."""
    k.follow = WITH
    each = cylinders // 2
    length = each * pitch + 0.075
    t = math.radians(lean)
    iron = (ENGINE_PAINT, (1, 1, 1))
    hs = (ALLOY, CAST) if alloy_heads else iron
    sn, cs = math.sin(t), math.cos(t)

    def bank(side):
        """Columns: across (outwards), along the bores, back."""
        return np.stack([vec(side * cs, -sn, 0), vec(side * sn, cs, 0), vec(0, 0, 1)], 1)

    def on(side, a, r, z):
        return bank(side) @ vec(a, r, z)
    # Crankcase: wide at the pan rail, drawn in under the banks.
    low = -0.065
    k.prism(mirrored([(0.128, low), (0.135, 0.0), (0.118, 0.05), (sn * 0.13 + cs * 0.07, cs * 0.13 - sn * 0.02)]) if lean < 60 else mirrored([(0.128, low), (0.135, 0.0), (0.12, 0.1)]), 0.0, length, *iron, 0.014, 0.006, curve=2)
    zc = {}
    for side in (-1, 1):
        shift = 0.0 if side < 0 else 0.022
        turn = bank(side)
        begin, end = 0.014 + shift, 0.014 + shift + each * pitch + 0.02
        zc[side] = [begin + 0.01 + (i + 0.5) * pitch for i in range(each)]
        # `turn` is left-handed for one side; the kit sorts the faces out.
        k.prism([(-0.074, 0.06), (0.074, 0.06), (0.074, deck), (-0.074, deck)], begin, end, *iron, 0.006, 0.005, turn=turn)
        for i, z in enumerate(zc[side]):
            k.prism([(-pitch * 0.38, 0.09), (pitch * 0.38, 0.09), (pitch * 0.38, deck - 0.012), (-pitch * 0.38, deck - 0.012)], 0, 0.006, *iron, 0.02, 0.003, 1, on(side, 0.074, 0, z), np.stack([vec(0, 0, 1), turn[:, 1], turn[:, 0]], 1), 3)
            if i % 2 == 0 or each == 3:
                k.lathe([(0.021, 0.0), (0.021, 0.003), (0.017, 0.004), (0.016, 0.0015), (0.0, 0.0015)], on(side, 0.080, 0.13, z), turn[:, 0], STEEL, (0.45, 0.38, 0.28), 18, 0.0008)
        # Head.
        k.prism([(-0.076, deck), (0.076, deck), (0.076, deck + 0.003), (-0.076, deck + 0.003)], begin + 0.002, end - 0.002, STEEL, (0.3, 0.27, 0.24), 0.001, 0.0005, 1, turn=turn)
        k.prism([(-0.074, deck + 0.003), (0.074, deck + 0.003), (0.080, deck + 0.02), (wide, deck + 0.035), (wide * 0.98, deck + head), (-0.068, deck + head), (-0.080, deck + 0.05)], begin, end, *hs, [0.003, 0.003, 0.01, 0.012, 0.006, 0.006, 0.01], 0.005, turn=turn, curve=2)
        for z in (begin, end):  # bosses on the ends, with bolts
            d = -1 if z == begin else 1
            for a, r in ((-0.03, deck + 0.035), (0.035, deck + 0.035)):
                k.lathe([(0.016, 0), (0.014, 0.004), (0, 0.004)], on(side, a, r, z), (0, 0, d), *hs, 12)
                k.bolt(on(side, a, r, z + d * 0.004), (0, 0, d), 0.008)
        # Valve cover.
        c0, c1 = deck + head, deck + head + (0.085 if overhead else 0.068)
        w = 0.074 if overhead else 0.060
        o = 0.008
        k.prism([(o - w - 0.008, c0), (o + w + 0.008, c0), (o + w + 0.008, c0 + 0.006), (o + w, c0 + 0.008), (o + w * 0.95, c0 + (c1 - c0) * 0.7), (o + w * 0.72, c1), (o - w * 0.72, c1), (o - w * 0.95, c0 + (c1 - c0) * 0.7), (o - w, c0 + 0.008), (o - w - 0.008, c0 + 0.006)],
                begin + 0.004, end - 0.004, *cover, [0.001, 0.001, 0.002, 0.003, 0.018, 0.022, 0.022, 0.018, 0.003, 0.002], 0.012, turn=turn, curve=3)
        if ribbed:
            for j in range(7):
                k.box((0.005, 0.006, end - begin - 0.06), on(side, o + (j - 3) * w * 0.19, c1 + 0.0015, (begin + end) / 2), *cover, turn, 0.002)
        else:
            k.prism([(-w * 0.4, -0.07 * each / 2), (w * 0.4, -0.07 * each / 2), (w * 0.4, 0.07 * each / 2), (-w * 0.4, 0.07 * each / 2)], 0, 0.003, *cover, 0.02, 0.002, 1, on(side, o, c1 - 0.0005, (begin + end) / 2), np.stack([turn[:, 0], vec(0, 0, 1), turn[:, 1]], 1), 3)
        for z in np.linspace(begin + 0.03, end - 0.03, each):
            for a in (-w - 0.003, w + 0.003):
                k.box((0.014, 0.003, 0.026), on(side, o + a, c0 + 0.0075, z), *cover, turn, 0.001)
                k.bolt(on(side, o + a, c0 + 0.009, z), turn[:, 1], 0.0055)
        if side > 0:
            filler_cap(k, on(side, o, c1, begin + 0.07), turn[:, 1], bright=ribbed)
        pc = on(side, o, c1, end - 0.06 if side < 0 else end - 0.05)
        k.lathe([(0.012, 0), (0.012, 0.010), (0.008, 0.012), (0.008, 0.034)], pc, turn[:, 1], PLASTIC, (0.03, 0.03, 0.03), 12)
        zc[(side, "pcv")] = pc + turn[:, 1] * 0.03
    sump(k, 0.112, low, 0.135, 0.005, length - 0.005, 0.22, back=lengthwise)
    valley = cs * deck + sn * 0.074  # height of the decks' inner edges
    inner = sn * deck - cs * 0.074
    port_y = cs * (deck + 0.05) + sn * 0.078
    port_x = sn * (deck + 0.05) - cs * 0.078
    cover_top = cs * (deck + head + 0.07) + sn * 0.05 + (0.012 if overhead else 0.0)
    for end_z, d in ((0.010, -1), (length - 0.010, 1)):  # end walls of the valley
        k.prism([(-inner * 0.9, valley * 0.55), (inner * 0.9, valley * 0.55), (port_x, port_y - 0.01), (-port_x, port_y - 0.01)], min(end_z, end_z + d * 0.008), max(end_z, end_z + d * 0.008), *iron, 0.004, 0.002, 1)
    k.prism([(-inner * 1.0, valley * 0.7), (inner * 1.0, valley * 0.7), (port_x, port_y - 0.02), (-port_x, port_y - 0.02)], 0.016, length - 0.016, BLACK if feed != "carburettor" else IRON, (0.10, 0.09, 0.08), 0.004, 0.002, 2)
    res = {}
    # --- Front
    k.prism([(-0.10, low), (0.10, low), (0.12, 0.02), (0.07, 0.14), (-0.07, 0.14), (-0.12, 0.02)], -0.018, 0.0, ALLOY if overhead else STEEL, CAST if overhead else (0.34, 0.31, 0.27), 0.03, 0.004, 1, curve=3)
    zf = -0.020
    if overhead:
        # One big cover over both camshaft drives.
        k.prism(mirrored([(0.12, low), (0.13, 0.05), (sn * (deck + head + 0.05) + cs * 0.05, cs * (deck + head + 0.05) - sn * 0.05), (sn * (deck + head + 0.06) - cs * 0.06, cover_top - 0.01), (0.05, port_y - 0.04)]), -0.045, 0.014, ALLOY, CAST, 0.03, 0.006, 1, curve=3)
        for side in (-1, 1):
            for x, y in ((0.10, 0.0), (0.125, 0.08), (0.20, 0.13), (0.06, port_y - 0.055)):
                k.bolt((side * x, y, -0.045), (0, 0, -1), 0.007)
        zf = -0.048
    damper(k, (0, 0, zf - 0.055), 0.086, 2)
    pump = vec(0, 0.155, zf)
    k.lathe([(0.062, 0.02), (0.066, 0.0), (0.058, -0.022), (0.034, -0.032), (0.028, -0.062)], pump, (0, 0, 1), IRON if not alloy_heads else ALLOY, (0.25, 0.22, 0.20) if not alloy_heads else CAST, 26, 0.004)
    for side in (-1, 1):
        oval(k, [pump + [side * 0.03, 0.0, -0.006], pump + [side * 0.085, -0.004, -0.008], pump + [side * 0.10, -0.012, 0.022]], 0.024, 0.022, IRON if not alloy_heads else ALLOY, (0.25, 0.22, 0.20) if not alloy_heads else CAST)
        k.bolts([pump + [side * 0.055, 0.035, -0.006], pump + [side * 0.055, -0.040, -0.006]], (0, 0, -1), 0.0075)
    k.pulley(pump + [0, 0, -0.082], 0.07, 0.034, 2)
    alt_y = min(port_y + 0.055, 0.30) if lengthwise else port_y + 0.02
    alt = vec(0.175 * size, alt_y, zf - 0.074) if lean > 35 else vec(0.165, 0.2, zf - 0.074)
    a_stud = alternator(k, alt, 0.066)
    bracket(k, (0.07, alt[1] + 0.02), (alt[0] - 0.01, alt[1] + 0.074), alt[2] + 0.045, 0.026)
    bracket(k, (0.11, alt[1] - 0.10), (alt[0], alt[1] - 0.074), alt[2] + 0.06, 0.034)
    sets = [[(0, 0, 0.071), (0, 0.155, 0.068), (alt[0], alt[1], 0.033)]]
    ps = None
    if accessories:
        steer = vec(-0.185, 0.12, zf - 0.060)
        ps = power_steering(k, steer)
        bracket(k, (-0.10, 0.06), (-0.185, 0.10), steer[2] + 0.03, 0.06)
        bracket(k, (-0.09, 0.18), (-0.185, 0.15), steer[2] + 0.03, 0.04)
        sets.append([(0, 0, 0.071), (0, 0.155, 0.068), (steer[0], steer[1], 0.058)])
    belts(k, sets, zf - 0.066)
    hub = None
    if fan_radius:
        hub = pump + [0, 0, -0.160]
        fan(k, hub, fan_radius, 6 if headers else 5, True)
    water_in = pump + [-0.05, -0.02, -0.015]
    way = unit(vec(-1, -0.5, -0.25))
    k.lathe([(0.021, 0.0), (0.021, 0.055), (0.023, 0.058), (0.021, 0.062)], water_in, way, IRON if not alloy_heads else ALLOY, (0.25, 0.22, 0.2) if not alloy_heads else CAST, 18)
    res["water_in"], res["in_way"] = water_in + way * 0.045, way
    # --- Intake
    ms, mt = (ENGINE_PAINT, (1, 1, 1)) if iron_intake else (ALLOY, CAST)
    mid = length * 0.5
    deck_y = port_y + 0.004
    if feed == "carburettor":
        k.prism([(-port_x - 0.004, port_y - 0.030), (port_x + 0.004, port_y - 0.030), (port_x + 0.016, port_y + 0.004), (port_x * 0.5, port_y + 0.012), (-port_x * 0.5, port_y + 0.012), (-port_x - 0.016, port_y + 0.004)], 0.02, length - 0.014, ms, mt, 0.008, 0.005, curve=2)
        pad = vec(0, port_y + (0.045 if not headers else 0.062), mid)
        for side in (-1, 1):
            for i, z in enumerate(zc[side]):
                oval(k, [(side * (port_x + 0.006), port_y + 0.002, z), (side * port_x * 0.8, port_y + 0.018, z + (mid - z) * 0.15), (side * 0.03, pad[1] - 0.02, mid + (z - mid) * 0.35)], 0.022, 0.017, ms, mt)
            for z in np.linspace(0.05, length - 0.05, each + 1):
                k.bolt((side * (port_x + 0.006), port_y + 0.004, z), (side * 0.2, 1, 0), 0.0075)
        k.box((0.13, 0.05, 0.16), pad - [0, 0.024, 0], ms, mt, bevel=0.012)
        k.box((0.136, 0.006, 0.165), pad + [0, 0.003, 0], PLASTIC, (0.03, 0.025, 0.02), bevel=0.001)
        top_, inlet, lever = carburettor(k, pad + [0, 0.006, 0], 4, 1.0, -1)
        res["cable"] = lever
        cleaner = cleaner or {}
        r = cleaner.get("r", 0.178)
        need = cover_top + 0.010
        seat = vec(0, max(top_[1] - 0.006, need), mid)
        k.lathe([(0.060, 0.0), (0.060, seat[1] - top_[1] + 0.016)], top_ - [0, 0.010, 0], (0, 1, 0), BLACK, DARK, 24)
        res["snout"] = air_cleaner(k, seat, r, cleaner.get("high", 0.064), cleaner.get("snout"), *cleaner.get("look", (BLACK, DARK)), open_element=cleaner.get("open", False), lid=cleaner.get("lid"))
        res["top"] = seat[1] + cleaner.get("high", 0.064) + 0.03
        fp = vec(0.105, 0.03, 0.05)
        k.lathe([(0.018, 0.0), (0.018, 0.018), (0.036, 0.024), (0.038, 0.034), (0.036, 0.040), (0.028, 0.062), (0.0, 0.064)], fp, (1, 0.1, -0.2), PLATED, (0.62, 0.55, 0.4), 22)
        k.sweep([fp + [0.03, 0.04, -0.01], (0.13, 0.11, -0.016), (0.10, port_y - 0.01, -0.006), (0.05, port_y + 0.05, 0.03), inlet + [0, 0.0, -0.045], inlet], 0.0042, STEEL, (0.55, 0.52, 0.47), 8)
        res["fuel"] = fp + [0.03, -0.01, 0.03]
        pc = zc[(1, "pcv")]
        k.sweep([pc, pc + [-0.02, 0.02, -0.01], (0.10, pad[1] + 0.03, mid + 0.06), (0.05, pad[1] + 0.02, mid + 0.07)], 0.008, RUBBER, DARK, 10)
        pc = zc[(-1, "pcv")]
        k.sweep([pc, pc + [0.005, 0.015, -0.01], seat + [-r * 0.9, 0.012, 0.06]], 0.009, RUBBER, DARK, 10)
        stat = vec(0.0, port_y + 0.012, 0.045)
    else:
        runners = feed == "runners"
        ps_, pt_ = (PLASTIC, (0.05, 0.05, 0.052)) if runners else (ALLOY, CAST)
        k.prism([(-port_x - 0.004, port_y - 0.030), (port_x + 0.004, port_y - 0.030), (port_x + 0.012, port_y + 0.008), (-port_x - 0.012, port_y + 0.008)], 0.02, length - 0.014, ALLOY, CAST, 0.006, 0.004)
        high = port_y + (0.085 if runners else 0.075)
        if runners:
            # Pipes arch over from a chest down the middle.
            k.prism(mirrored([(0.045, -0.03), (0.055, 0.0), (0.035, 0.035)]), 0.03, length - 0.02, ps_, pt_, 0.018, 0.012, at=(0, high, 0), curve=3)
            for side in (-1, 1):
                for z in zc[side]:
                    oval(k, [(side * 0.02, high + 0.012, z), (side * 0.065, high + 0.030, z), (side * 0.115, high + 0.012, z), (side * (port_x + 0.045), port_y + 0.035, z), (side * (port_x + 0.008), port_y + 0.002, z)], 0.026, 0.021, ps_, pt_, sides=16)
                    k.box((0.02, 0.012, 0.058), (side * (port_x + 0.012), port_y + 0.010, z), ALLOY, CAST, bevel=0.003)
            k.box((0.05, 0.005, length * 0.55), (0, high + 0.036, mid), ps_, pt_, bevel=0.002)
        else:
            k.prism([(-0.085, -0.03), (0.085, -0.03), (0.085, 0.028), (-0.085, 0.028)], 0.045, length - 0.045, ps_, pt_, 0.024, 0.012, at=(0, high, 0), curve=3)
            for j in range(7):
                k.box((0.006, 0.006, length - 0.13), ((j - 3) * 0.021, high + 0.0285, mid), ps_, pt_, bevel=0.002)
            for side in (-1, 1):
                for z in zc[side]:
                    oval(k, [(side * 0.07, high - 0.005, z), (side * (port_x * 0.5 + 0.06), high - 0.022, z), (side * (port_x + 0.006), port_y + 0.004, z)], 0.024, 0.019, ps_, pt_)
            for z in (0.06, length - 0.06):
                for x in (-0.07, 0.07):
                    k.bolt((x, high + 0.028, z), (0, 1, 0), 0.007)
        for side in (-1, 1):  # rails and injectors
            rx, ry = side * (port_x + 0.000 if runners else port_x + 0.018), port_y + 0.050
            if runners:
                rx = side * (port_x - 0.028)
                ry = port_y + 0.040
            k.sweep([(rx, ry, 0.03), (rx, ry, length - 0.03)], 0.008, STEEL, (0.66, 0.6, 0.45), 12, 1, True)
            for z in zc[side]:
                zi = z + pitch * 0.36
                k.lathe([(0.006, 0.0), (0.0095, 0.005), (0.0095, 0.026), (0.006, 0.030), (0.006, 0.045)], (rx, ry, zi), (side * 0.15, -1, 0), PLASTIC, (0.03, 0.03, 0.032), 12)
                k.box((0.013, 0.013, 0.02), (rx + side * 0.014, ry - 0.008, zi), PLASTIC, (0.3, 0.29, 0.27))
                k.wire([(rx + side * 0.02, ry - 0.006, zi), (rx + side * 0.028, ry + 0.018, zi + 0.01), (rx + side * 0.012, ry + 0.022, zi + 0.03)], 0.003)
            k.loom([(rx + side * 0.012, ry + 0.02, 0.05), (rx + side * 0.016, ry + 0.024, mid), (rx + side * 0.012, ry + 0.02, length - 0.05), (side * 0.05, ry + 0.01, length + 0.04)], 0.008)
        tb_way = vec(0, 0, -1) if lengthwise else vec(0, 0, 1)
        tb = vec(0, high, 0.034) if lengthwise else vec(0, high, length - 0.046)
        k.lathe([(0.046, 0.0), (0.046, 0.010), (0.036, 0.012), (0.036, 0.055), (0.039, 0.057), (0.039, 0.066), (0.031, 0.066), (0.031, 0.02), (0.0, 0.02)], tb, tb_way, ALLOY, (0.62, 0.61, 0.59), 26, 0.001)
        k.prism([(-0.012, -0.018), (0.014, -0.018), (0.024, 0.018), (-0.012, 0.022)], 0, 0.004, PLATED, GOLD, 0.008, 0.001, 1, tb + tb_way * 0.035 + [-0.042, 0, 0], turned(0, 90, 0))
        k.box((0.03, 0.03, 0.028), tb + tb_way * 0.035 + [0.05, 0, 0], PLASTIC, (0.03, 0.03, 0.032))
        res["throttle"] = (tb + tb_way * 0.060, tb_way, 0.039)
        res["cable"] = tb + tb_way * 0.035 + [-0.046, 0.01, 0]
        res["fuel"] = vec(-port_x, port_y + 0.045, length - 0.02)
        res["top"] = max(high + 0.07, cover_top + 0.03)
        pc = zc[(1, "pcv")]
        k.sweep([pc, pc + [-0.01, 0.022, -0.01], (0.07, high + 0.06, length - 0.11), (0.03, high + 0.035, length - 0.12)], 0.008, RUBBER, DARK, 10)
        stat = vec(0.075, port_y + 0.006, 0.040)
    up = unit(vec(0.15, 0.55, -1)) if feed == "carburettor" else unit(vec(0.7, 0.5, -1))
    k.lathe([(0.032, -0.02), (0.036, 0.004), (0.032, 0.018), (0.024, 0.026), (0.0205, 0.034), (0.0205, 0.062), (0.0225, 0.065), (0.0205, 0.069)], stat, up, ALLOY, CAST, 20, 0.002)
    res["water_out"], res["out_way"] = stat + up * 0.050, up
    # --- Exhaust
    hot = (0.30, 0.18, 0.12)
    res["exhaust"] = []
    for side in (-1, 1):
        turn = bank(side)
        ps2 = [on(side, wide, deck + 0.048, z) for z in zc[side]]
        out = turn[:, 0]
        for p in ps2:
            k.box((0.010, 0.044, 0.056), p + out * 0.005, IRON, hot, turn, 0.004)
            k.bolts([p + out * 0.010 + [0, 0, 0.034], p + out * 0.010 - [0, 0, 0.034]], out, 0.0065, tint=(0.35, 0.2, 0.12))
        if headers:
            col = vec(side * 0.245, -0.075, length * 0.80)
            for i, p in enumerate(ps2):
                spread = vec(side * (0.012 if i % 2 else -0.012), 0.012 if i < 2 else -0.012, 0)
                reach = 0.052 + 0.010 * (each - 1 - i)
                k.sweep([p + out * 0.008, p + out * reach, p + out * (reach + 0.018) + [0, -0.06, 0.02], [side * 0.262 + spread[0], 0.0 + spread[1] * 2, col[2] - 0.10 - 0.015 * (each - i)], col + spread + [0, 0, -0.02], col + spread * 0.8 + [0, -0.004, 0.03]], 0.0205, EXHAUST, (0.46, 0.36, 0.26), 14, 7)
            k.lathe([(0.042, -0.01), (0.044, 0.0), (0.040, 0.06), (0.036, 0.10), (0.036, 0.12)], col + [0, -0.004, 0.01], (0, -0.12, 1), EXHAUST, (0.40, 0.30, 0.21), 18)
            k.disc(col + [0, -0.018, 0.125], (0, -0.12, 1), 0.058, 0.010, IRON, hot, 6, 0.0)
            res["exhaust"].append((col + [0, -0.019, 0.13], side))
        else:
            drop = 0.030
            line = [p + out * 0.055 + [0, -drop * 0.4, 0] for p in ps2]
            for p, q in zip(ps2, line):
                oval(k, [p + out * 0.006, p + out * 0.032, q + [0, 0, 0.006]], 0.021, 0.018, IRON, hot)
            tail = line[-1] + [0, -0.01, 0.045]
            k.sweep([line[0] - [0, 0, 0.022], line[0], line[each // 2], line[-1], tail, tail + [side * 0.0, -0.06, 0.012], tail + [0, -0.10, 0.012]], [0.018, 0.024, 0.028, 0.029, 0.029, 0.028, 0.027], IRON, hot, 14, 5, True)
            res["exhaust"].append((tail + [0, -0.095, 0.012], side))
    # --- Ignition
    plugs = []
    for side in (-1, 1):
        turn = bank(side)
        for z in zc[side]:
            out = unit(turn[:, 0] - turn[:, 1] * 0.25)
            plugs.append((side, spark_plug(k, on(side, 0.078, deck + 0.016, z + pitch * 0.46), out), out))
    if overhead or feed == "plenum" and not lengthwise:
        # Coil packs on the front or the end of the covers.
        for side in (-1, 1):
            turn = bank(side)
            base = on(side, 0.0, deck + head + (0.087 if overhead else 0.070), 0.06)
            k.box((0.08, 0.034, 0.07), base + turn[:, 1] * 0.017, PLASTIC, (0.035, 0.035, 0.037), turn, 0.005)
            j = 0
            for s_, p, out in plugs:
                if s_ != side:
                    continue
                tower = base + turn[:, 1] * 0.034 + turn[:, 0] * (0.02 if j % 2 else -0.02) + [0, 0, 0.016 * (1 if j > 1 else -1)]
                k.lathe([(0.009, 0), (0.008, 0.016), (0.005, 0.022)], tower, turn[:, 1], RUBBER, (0.04, 0.04, 0.042), 12)
                edge = on(side, 0.098 + 0.005 * j, deck + head + 0.035, max(p[2] - 0.045, 0.02))
                k.wire([tower + turn[:, 1] * 0.02, tower + turn[:, 1] * 0.036 + turn[:, 0] * 0.01, edge - [0, 0, 0.02] + turn[:, 1] * 0.03, edge, p + out * 0.02, p], 0.0042)
                j += 1
            res["coil"] = base
    else:
        foot = vec(0, port_y + 0.006, 0.07 if front_distributor else length - 0.055)
        if feed != "carburettor":
            foot = vec(0, port_y - 0.01, length - 0.03)
        tops, way, mid_ = distributor(k, foot, (0, 1, 0.0 if front_distributor else 0.12), cylinders)
        count = {-1: 0, 1: 0}
        for side in (-1, 1):
            mine = sorted((t for t in tops if t[0] * side > -0.001), key=lambda t: t[2])
            own = [(p, out) for s_, p, out in plugs if s_ == side]
            turn = bank(side)
            for j, (p, out) in enumerate(own):
                a = mine[min(j, len(mine) - 1)]
                n = j
                c = deck + head + 0.068 + 0.010
                # Along the top of the cover through clips, then down its outer side.
                over = [on(side, -0.040 + 0.011 * n, c + 0.004, (a[2] + p[2]) / 2 if not front_distributor else (a[2] + p[2]) / 2), on(side, 0.045, c + 0.004, p[2] - 0.012), on(side, 0.088, deck + head + 0.04, p[2] - 0.004)]
                lead(k, a, way, p, out, over, (0.05, 0.05, 0.055) if not headers else (0.34, 0.03, 0.02))
            for z in np.linspace(0.09, length - 0.09, 2):
                k.box((0.05, 0.010, 0.008), on(side, -0.022, deck + head + 0.075, z), PLASTIC, (0.03, 0.03, 0.03), turn, 0.002)
        c_at = vec(0.075, port_y + 0.02, 0.07) if feed == "carburettor" else vec(-0.09, port_y + 0.02, length - 0.05)
        out_ = coil(k, c_at, (0.15, 1, 0.0))
        k.wire([mid_, mid_ + way * 0.02, (mid_ + out_) / 2 + [0.02, 0.012, 0], out_ + [0, 0.018, 0], out_], 0.0042)
        res["coil"] = out_ - [0, 0.02, 0]
    oil_filter(k, (-0.115, 0.01, length * 0.86), (-0.9, -0.5, 0))
    dipstick(k, (-0.13, -0.03, length * 0.45), on(-1, wide + 0.045, deck + head + 0.03, length * 0.30))
    st = starter(k, (0.115, -0.045, length - 0.15))
    if lengthwise:
        gearbox(k, length, 0.19, box_length)
        for side in (-1, 1):
            k.box((0.05, 0.06, 0.09), (side * 0.15, 0.0, length * 0.42), BLACK, DARK, turned(0, 0, side * 25))
            mount(k, (side * 0.19, -0.03, length * 0.42), side)
    half = max(abs(on(1, wide, deck + 0.05, 0)[0]) + 0.06, 0.28)
    res.update(length=length, alternator=a_stud, starter=st, hub=hub, front=zf - 0.165 if fan_radius else zf - 0.09, steering=ps, heater=[vec(0.08, port_y + 0.01, length - 0.02), pump + [0.06, 0.03, 0.0]], cover_top=cover_top, half=half)
    return res


# --- The family ------------------------------------------------------------------------------

LID = (CHROME, (0.72, 0.72, 0.73))


def inline_four(k):
    """Single camshaft and a carburettor: the small rear-driven cars and vans."""
    return inline(k, 4, 0.096, 0.20, 0.085, 0.092, True, 1, 1, True, False, 0.165, True, 0.36, {"r": 0.125, "high": 0.055, "snout": (0.06, 0, -0.06)}, 0)


def cross_four(k):
    """The same lying across a front-driven car of the 80s."""
    return inline(k, 4, 0.096, 0.205, 0.085, 0.095, True, 1, 1, True, True, None, False, 0, None, 0)


def twin_cam_four(k):
    """Sixteen valves, for the 90s and after."""
    return inline(k, 4, 0.096, 0.205, 0.090, 0.092, True, 2, 1, True, True, None, False, 0, None, 1, (ALLOY, CAST))


def inline_six(k):
    """Cast iron, pushrods, one barrel too few: base engine of every 70s sedan."""
    return inline(k, 6, 0.108, 0.215, 0.085, 0.10, False, 0, 1, False, False, 0.20, True, 0.45, {"r": 0.155, "high": 0.06, "snout": (0.02, 0, -0.10)}, 1)


def small_block(k):
    return vee(k, 8, 0.1115, 45, 0.222, 0.080, cleaner={"snout": (-0.05, 0, -0.07)})


def big_block(k):
    """Longer, taller and wider, headers and an open air cleaner."""
    return vee(k, 8, 0.122, 45, 0.248, 0.090, 1.06, headers=True, cover=(CHROME, (0.70, 0.70, 0.71)), wide=0.096, iron_intake=False, cleaner={"r": 0.175, "high": 0.07, "open": True, "lid": LID}, front_distributor=True, fan_radius=0.22)


def big_wagon(k):
    """The big one again as the factory sold it."""
    return vee(k, 8, 0.122, 45, 0.248, 0.090, 1.06, wide=0.096, cleaner={"r": 0.19, "high": 0.07, "snout": (-0.06, 0, -0.06)}, front_distributor=True, fan_radius=0.22)


def late_v8(k):
    """Overhead camshafts, injection, a plastic intake."""
    return vee(k, 8, 0.108, 45, 0.225, 0.085, feed="runners", alloy_heads=True, cover=(ALLOY, (0.50, 0.49, 0.47)), wide=0.092, overhead=True, fan_radius=0.20)


def port_v8(k):
    """A small block with the 80s injection on it."""
    return vee(k, 8, 0.1115, 45, 0.222, 0.080, feed="plenum", cover=(ALLOY, (0.52, 0.51, 0.49)), ribbed=True, iron_intake=False, fan_radius=0.20)


def v6(k):
    return vee(k, 6, 0.112, 30, 0.225, 0.080, feed="plenum", cover=(COVER_PAINT, (1, 1, 1)), iron_intake=False, fan_radius=0.19, wide=0.086, box_length=0.45)


def cross_v6(k):
    return vee(k, 6, 0.110, 30, 0.225, 0.080, feed="plenum", alloy_heads=True, cover=(ALLOY, (0.52, 0.51, 0.49)), ribbed=True, iron_intake=False, fan_radius=None, lengthwise=False, wide=0.084)


def diesel_five(k):
    """Cast iron and short of breath: the 80s off-roader's."""
    return inline(k, 5, 0.104, 0.232, 0.088, 0.100, False, 0, -1, True, True, 0.19, True, 0.42, None, 0, diesel=True)


def diesel_six(k):
    """Longer and taller, and it turns slower still."""
    return inline(k, 6, 0.110, 0.240, 0.090, 0.106, False, 0, -1, True, True, 0.20, True, 0.42, None, 1, diesel=True)


ENGINES = {f.__name__: f for f in (inline_four, cross_four, twin_cam_four, inline_six, small_block, big_block, big_wagon, late_v8, port_v8, v6, cross_v6, diesel_five, diesel_six)}
