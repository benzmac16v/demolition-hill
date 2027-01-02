#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes the cars' horns from scratch, and says what came out.

Usage: build-horns.py     (from anywhere: writes into game/ and community/)

Nothing is recorded or sampled. Notes, partials and timing follow what was
measured in recordings of real ones (docs/AUDIO.md, Horns). Each .wav is the
attack followed by a part that repeats for as long as the horn is held; the
.json beside it says where that is. All pitches are whole numbers of hertz and
the loop a whole number of seconds, so it ends exactly where it begins.
Needs numpy.
"""
import json
import wave
from pathlib import Path

import numpy as np

RATE = 44100


def a_weight(f):
    f2 = np.maximum(f, 1.0) ** 2
    r = 12194 ** 2 * f2 ** 2 / ((f2 + 20.6 ** 2) * np.sqrt((f2 + 107.7 ** 2) * (f2 + 737.9 ** 2)) * (f2 + 12194 ** 2))
    return r * 10 ** (2.0 / 20)


def level_a(x):
    """A-weighted level, dB below full scale."""
    s = np.fft.rfft(x) * a_weight(np.fft.rfftfreq(len(x), 1 / RATE))
    return 10 * np.log10(2 * np.sum(np.abs(s) ** 2) / len(x) ** 2)


def note(hz, glide, tone, t, rng, attack, wobble=None):
    """One trumpet or diaphragm. `hz` once it's steady, `glide` its pitch over
    that by time, `tone` how loud a partial is (Hz, dB) by where it falls, and
    `attack` how long the lowest take to come; higher ones take longer."""
    bend = np.interp(t, *glide) if glide else np.ones_like(t)
    turns = np.cumsum(bend * hz) / RATE
    if wobble is not None:
        turns = turns + wobble(t) * hz
    out = np.zeros_like(t)
    for k in range(1, int(11000 / hz) + 1):
        loud = np.interp(np.log(k * hz * bend), np.log([p[0] for p in tone]), [p[1] for p in tone]) + rng.uniform(-3, 3)
        rise = 1 - np.exp(-t / (attack * (0.3 + 0.05 * min(k, 14))))
        out += 10 ** (loud / 20) * rise * np.sin(2 * np.pi * k * turns + rng.uniform(0, 2 * np.pi))
    return out


def hiss(t, rng, low, high, every):
    """Noise that repeats every `every` seconds: many sines that fit in it."""
    size = every * RATE
    f = np.fft.rfftfreq(size, 1 / RATE)
    s = np.where((f > low) & (f < high), np.exp(2j * np.pi * rng.random(len(f))), 0)
    x = np.fft.irfft(s, size)
    return np.resize(x / np.sqrt(np.mean(x ** 2)), len(t))


# What a partial's loudness is by where it falls, dB.
STEEL_DISC = [(150, -14), (300, -7), (600, -2), (900, 0), (1300, -9), (2000, -11), (2800, -9), (3500, -15), (5000, -27), (11000, -50)]
THIN_DISC = [(300, 0), (480, 0), (900, -20), (1400, -17), (1900, -10), (2600, -4), (3300, -4), (4200, -14), (6000, -24), (11000, -44)]
BRASS = [(150, -5), (250, -2), (600, 0), (1200, -3), (1800, -9), (2600, -13), (4000, -21), (11000, -50)]
KLAXON = [(200, -10), (400, 0), (650, -4), (800, -9), (1200, -3), (2000, -10), (3200, -13), (5000, -24), (11000, -50)]
RUSTED = [(150, -9), (300, 0), (600, -5), (1000, -8), (1500, -18), (2500, -22), (4000, -34), (11000, -60)]


def steady(seconds, start):
    return np.arange(int((start + seconds) * RATE)) / RATE


def two_tone(rng):
    t = steady(1, 0.2)
    return sum(note(hz, ([0, 0.05], [0.97, 1]), STEEL_DISC, t, rng, 0.03) for hz in (312, 390)) + 0.02 * hiss(t, rng, 500, 5000, 1)


def import_beep(rng):
    t = steady(1, 0.15)
    return note(470, ([0, 0.02], [0.985, 1]), THIN_DISC, t, rng, 0.012)


def land_yacht(rng):
    t = steady(1, 0.25)
    return sum(note(hz, ([0, 0.06], [0.96, 1]), STEEL_DISC, t, rng, 0.04) for hz in (277, 349, 440)) + 0.02 * hiss(t, rng, 500, 5000, 1)


def air_horn(rng):
    t = steady(1, 0.4)
    parts = [note(hz, ([0, late, 0.12 + late], [0.93, 0.95, 1]), BRASS, t, rng, 0.06) * np.clip((t - late) / 0.01, 0, 1) for hz, late in ((185, 0.0), (233, 0.018))]
    return sum(parts) + 0.06 * hiss(t, rng, 800, 9000, 1) * (1 - np.exp(-t / 0.01))


def ahooga(rng):
    """A toothed wheel rattles the diaphragm: "ah" as it gets going, "oo" once
    the diaphragm jumps an octave up. The "gah" is the game letting it run down."""
    t = steady(1, 0.4)
    x = note(396, ([0, 0.16, 0.205, 0.3], [0.52, 0.56, 0.95, 1]), KLAXON, t, rng, 0.03)
    return x * (1 + 0.14 * np.sin(2 * np.pi * 69 * t) + 0.08 * np.sin(2 * np.pi * 138 * t)) + 0.05 * hiss(t, rng, 600, 6000, 1)


def dying(rng):
    """Flat battery, water in the horn: two notes that sag and cut out."""
    t = steady(2, 0.3)
    turn = 2 * np.pi * t
    sag = lambda t: 0.0045 * np.sin(2 * np.pi * t) + 0.0011 * np.sin(2 * np.pi * 3.5 * t) * np.sin(2 * np.pi * 0.5 * t)
    x = sum(note(hz, ([0, 0.25], [0.8, 1]), RUSTED, t, rng, 0.08, sag) for hz in (287, 352))
    weak = 0.72 + 0.2 * np.sin(turn * 1.5 + 1) + 0.08 * np.sin(turn * 11)
    cut = 1 - 0.85 * np.exp(-((((t - 0.3) % 2.0) - 1.18) / 0.045) ** 2) - 0.6 * np.exp(-((((t - 0.3) % 2.0) - 1.5) / 0.03) ** 2)
    return x * weak * cut + 0.16 * hiss(t, rng, 300, 3000, 2) * cut


# A tune of our own for five trumpets: semitones over C, and sixteenths.
TUNE = [(7, 1), (12, 1), (7, 1), (4, 1), (9, 2), (5, 1), (11, 1), (12, 3)]


def trumpets(rng):
    beat, out = 0.125, []
    for step, long_ in TUNE:
        t = steady(0, long_ * beat)
        x = note(261.63 * 2 ** (step / 12), ([0, 0.02], [0.97, 1]), BRASS, t, rng, 0.012)
        out.append(x * np.clip((t[-1] - t) / 0.018, 0, 1))
    return np.concatenate([*out, np.zeros(int(0.2 * RATE))])


def goose(rng):
    """Two honks, each breaking upwards: for the example mod."""
    t = steady(0, 0.62)
    x = np.zeros_like(t)
    for start, long_, hz in ((0.0, 0.2, 400), (0.27, 0.3, 430)):
        on = t - start
        bend = ([0, start, start + 0.03, start + 0.05, start + long_], [0.7, 0.7, 0.78, 1, 0.88])
        x += note(hz, bend, GOOSE, t, rng, 0.004) * np.clip(on / 0.008, 0, 1) * np.clip((long_ - on) / 0.05, 0, 1)
    return x * (1 + 0.25 * np.sin(2 * np.pi * 47 * t))


def squeeze_bulb(rng):
    """A reed with a rubber bulb behind it: in, and the gasp as it fills again."""
    t = steady(0, 0.55)
    bulb = ([0, 0.05, 0.22, 0.3, 0.5], [0.85, 1.04, 0.92, 1.2, 1.1])
    push = np.interp(t, [0, 0.012, 0.18, 0.25, 0.3, 0.42, 0.53], [0, 1, 0.8, 0, 0.3, 0.2, 0])
    return note(247, bulb, REED, t, rng, 0.005) * push + 0.03 * hiss(t, rng, 700, 5000, 1) * push


def ferry(rng):
    t = steady(1, 0.5)
    return sum(note(hz, ([0, 0.3], [0.94, 1]), BRASS, t, rng, 0.12) for hz in (147, 196)) + 0.04 * hiss(t, rng, 300, 4000, 1)


GOOSE = [(300, -8), (800, 0), (1200, 0), (1900, -6), (3000, -14), (5000, -28), (11000, -50)]
REED = [(200, -6), (700, 0), (1500, -3), (2600, -8), (4000, -16), (11000, -45)]

# make, loop begins (s), loop length (s), release (s), how far the pitch falls in it,
# level against the two-tone one (dB, A-weighted), car styles it's fitted to, and words.
HORNS = {
    "two_tone": (two_tone, 0.2, 1, 0.06, 0.03, 0, ["sedan", "coupe", "wagon", "muscle", "wedge"], "Two-tone", "Two notes a third apart, like most things built in the 70s."),
    "land_yacht": (land_yacht, 0.25, 1, 0.07, 0.03, 1, ["cruiser", "fleet"], "Land yacht", "Three notes. Somebody paid extra for that."),
    "import_beep": (import_beep, 0.15, 1, 0.03, 0.0, -5, ["hatch", "econobox", "compact", "midsize", "minivan"], "Import beep", "One thin note. Excuse me. Excuse me."),
    "air_horn": (air_horn, 0.4, 1, 0.22, 0.06, 3, ["van", "suv", "offroader", "backwoods"], "Air horn", "Off a cattle truck, tank and all."),
    "ahooga": (ahooga, 0.4, 1, 0.34, 0.46, 0, [], "Ahooga", "Older than the track."),
    "dying": (dying, 0.3, 2, 0.3, 0.2, -7, [], "Dying", "There's water in it, and not much battery."),
    "trumpets": (trumpets, 0.0, None, 0.08, 0.0, 0, [], "Five trumpets", "Plays the same little tune for as long as you let it."),
}


# The same for mods: an example, and one in the community's list.
GOOSE_MOD = {"goose": (goose, None, None, 0.05, 0.0, 0, [], "Goose", "Somebody else's pond.")}
COMMUNITY = {
    "squeeze_bulb": (squeeze_bulb, None, None, 0.05, 0.0, 0, [], "Squeeze bulb", "Off a tricycle, or a clown."),
    "ferry": (ferry, 0.5, 1, 0.3, 0.05, 1, [], "Ferry", "Docking in five minutes."),
}


def main(horns, out):
    out.mkdir(parents=True, exist_ok=True)
    print(out)
    print("name         notes: attack ms, seam / biggest step inside, peak, level dB(A), loudest partials Hz:dB")
    for number, (name, (make, begin, long_, release, sag, louder, suits, title, about)) in enumerate(horns.items()):
        x = make(np.random.default_rng(100 + number))
        first = int(round((begin or 0) * RATE))
        last = len(x) if long_ is None else first + long_ * RATE
        x = x[:last]
        held = x[first:last]
        x = x * 10 ** ((-17 + louder - level_a(held)) / 20)
        held = x[first:last]
        assert np.abs(x).max() < 0.95, (name, "clips", np.abs(x).max())
        data = np.round(x * 32767).astype("<i2")
        with wave.open(str(out / f"{name}.wav"), "wb") as f:
            f.setnchannels(1)
            f.setsampwidth(2)
            f.setframerate(RATE)
            f.writeframes(data.tobytes())
        recipe = {"name": title, "about": about, "file": f"{name}.wav", "loop": [round(begin or 0, 4), round(last / RATE, 4)], "release": release, "sag": sag, "suits": suits}
        if begin is None:
            recipe = {"name": title, "about": about, "file": f"{name}.wav", "once": True}
        (out / f"{name}.json").write_text(json.dumps(recipe, indent="\t") + "\n")
        # The step over the seam, in kind with those next to it: none of them a click.
        seam = abs(held[0] - held[-1])
        size = np.convolve(x ** 2, np.ones(220) / 220, "same")
        usual = np.median(size[first:last])
        rise = (np.argmax(size > usual * 0.81) - np.argmax(size > usual * 0.01)) / RATE * 1000
        s = np.abs(np.fft.rfft(held * np.hanning(len(held))))
        f = np.fft.rfftfreq(len(held), 1 / RATE)
        tops = [i for i in range(20, len(s) - 20) if s[i] == s[i - 20:i + 21].max() and s[i] > s.max() * 0.1]
        print(f"{name:12s} {rise:4.0f} {seam:.4f} / {np.abs(np.diff(held)).max():.4f} {np.abs(x).max():.2f} {level_a(held):6.1f}  "
              + " ".join(f"{f[i]:.0f}:{20 * np.log10(s[i] / s.max()):.0f}" for i in tops[:12]))


ROOT = Path(__file__).resolve().parent.parent
main(HORNS, ROOT / "game/assets/horns")
main(GOOSE_MOD, ROOT / "game/assets/mods/example/horns")
main(COMMUNITY, ROOT / "community/src/roadside-horns/horns")
