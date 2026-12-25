#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes the arcade items' sounds from scratch: tones, noise and envelopes.

Usage: build-arcade-sounds.py <output dir>

Nothing is recorded or sampled, and the same script always makes the same
files. Needs nothing but Python.
"""
import array
import math
import random
import sys
import wave
from pathlib import Path

RATE = 44100
rng = random.Random(4)


def make(seconds, f):
    return [f(i / RATE) for i in range(int(seconds * RATE))]


def noise(seconds, low, high):
    """White noise between two frequencies; either can change with time."""
    out, a, b = [], 0.0, 0.0
    for i in range(int(seconds * RATE)):
        t = i / RATE
        lo, hi = (v(t) if callable(v) else v for v in (low, high))
        a += (rng.uniform(-1, 1) - a) * (1 - math.exp(-2 * math.pi * hi / RATE))
        b += (a - b) * (1 - math.exp(-2 * math.pi * lo / RATE))
        out.append(a - b)
    return out


def shaped(x, envelope):
    return [v * envelope(i / RATE) for i, v in enumerate(x)]


def level(x, to=1.0):
    top = max(abs(v) for v in x)
    return [v / top * to for v in x]


def mix(*parts):
    out = [0.0] * max(len(p) for p in parts)
    for p in parts:
        for i, v in enumerate(p):
            out[i] += v
    return out


def hit(decay, attack=600.0):
    return lambda t: math.exp(-t * decay) * (1 - math.exp(-t * attack))


def sweep(seconds, hz):
    """A sine whose pitch follows hz(t)."""
    out, phase = [], 0.0
    for i in range(int(seconds * RATE)):
        phase += 2 * math.pi * hz(i / RATE) / RATE
        out.append(math.sin(phase))
    return out


def bell(notes, seconds, decay):
    parts = []
    for start, hz in notes:
        pad = [0.0] * int(start * RATE)
        parts.append(pad + make(seconds - start, lambda t, hz=hz: hit(decay)(t) * (
            math.sin(2 * math.pi * hz * t) + 0.35 * math.sin(2 * math.pi * hz * 2.76 * t) * math.exp(-t * 9))))
    return mix(*parts)


def clang():
    modes = [(410, 7), (873, 9), (1390, 11), (2210, 14), (3170, 20), (4530, 30)]
    ring = make(0.8, lambda t: sum(math.sin(2 * math.pi * hz * t + k) * math.exp(-t * d) / (1 + k * 0.4) for k, (hz, d) in enumerate(modes)))
    return mix(level(ring, 0.8), level(shaped(noise(0.08, 900, 9000), hit(60)), 0.7))


def bang():
    body = shaped(sweep(1.6, lambda t: 38 + 90 * math.exp(-t * 16)), hit(4.0))
    crack = shaped(noise(1.6, 60, lambda t: 300 + 7000 * math.exp(-t * 9)), hit(4.5))
    return [math.tanh(2.2 * v) for v in mix(level(body, 0.8), level(crack, 0.9))]


def crate():
    out = []
    for start, low, high, decay in [(0.0, 300, 3500, 22), (0.035, 500, 5200, 30), (0.08, 250, 2600, 24), (0.15, 700, 4200, 40)]:
        out.append([0.0] * int(start * RATE) + level(shaped(noise(0.35, low, high), hit(decay)), 0.8))
    return mix(*out)


def nitro():
    env = lambda t: (1 - math.exp(-t * 14)) * math.exp(-max(t - 1.3, 0) * 4.5)
    hiss = shaped(noise(2.2, lambda t: 250 + 500 * min(t, 1), lambda t: 1800 + 3500 * min(t * 1.6, 1)), env)
    roar = shaped(noise(2.2, 40, 260), env)
    return mix(level(hiss, 0.7), level(roar, 0.6))


def spill():
    gulps = make(0.7, lambda t: 0.0)
    for k in range(7):
        start = 0.02 + k * 0.075 + rng.uniform(0, 0.02)
        base = rng.uniform(170, 330)
        blob = shaped(sweep(0.12, lambda t, base=base: base * (1 + 5 * t)), hit(30, 200))
        gulps = mix(gulps, [0.0] * int(start * RATE) + blob)
    return mix(level(gulps, 0.6), level(shaped(noise(0.6, 200, 1700), hit(9, 80)), 0.55))


def hook():
    clicks = [0.0] * int(0.8 * RATE)
    for k in range(13):
        at = int((0.12 + k * 0.045) * RATE)
        for i, v in enumerate(level(shaped(noise(0.02, 1500, 7000), hit(220)), 0.5)):
            clicks[at + i] += v
    return mix(level(shaped(noise(0.25, 500, 3000), hit(18)), 0.6), clicks)


SOUNDS = {
    "crate": crate,
    "tick": lambda: bell([(0.0, 1180)], 0.07, 70),
    "got_it": lambda: bell([(0.0, 784), (0.08, 1175)], 0.55, 9),
    "throw": lambda: shaped(noise(0.35, lambda t: 300 + 900 * math.sin(min(t / 0.35, 1) * math.pi), lambda t: 700 + 2600 * math.sin(min(t / 0.35, 1) * math.pi)),
                            lambda t: math.sin(min(t / 0.35, 1) * math.pi) ** 2),
    "clang": clang,
    "bang": bang,
    "nitro": nitro,
    "spill": spill,
    "hook": hook,
}

if __name__ == "__main__":
    out = Path(sys.argv[1])
    for name, made in SOUNDS.items():
        x = level(made(), 0.85)
        fade = min(int(0.03 * RATE), len(x) // 3)
        for i in range(fade):
            x[-1 - i] *= i / fade
        with wave.open(str(out / f"{name}.wav"), "wb") as f:
            f.setnchannels(1)
            f.setsampwidth(2)
            f.setframerate(RATE)
            f.writeframes(array.array("h", (int(max(-1, min(1, v)) * 32767) for v in x)).tobytes())
        print(name, f"{len(x) / RATE:.2f} s")
