#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Cuts the game's sound effects from CC0 field recordings.

Usage: build-sounds.py <dir with <freesound id>.ogg files> <output dir>

Every source is CC0 (see ASSETS.md for titles and authors). One-shots are
trimmed to their attack and levelled; textures become seamless loops, either
by cross-fading a steady stretch or by scattering short grains of a brief
recording. Needs ffmpeg and numpy.
"""
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np

RATE = 44100
PUNCH = 0.2  # one-shot loudness, RMS over the loudest 150 ms
rng = np.random.default_rng(20)


def load(src: Path, sound: int, start=0.0, end=None) -> np.ndarray:
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(src / f"{sound}.ogg"), "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"],
        capture_output=True, check=True).stdout
    x = np.frombuffer(raw, np.float32).astype(np.float64)
    return x[int(start * RATE):None if end is None else int(end * RATE)]


def bandpass(x, low, high):
    """Zero-phase band limit with soft (one-octave-ish) edges."""
    spectrum = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / RATE)
    gain = 1 / np.sqrt(1 + (low / np.maximum(f, 1e-3)) ** 6) / np.sqrt(1 + (f / high) ** 6)
    return np.fft.irfft(spectrum * gain, len(x))


def soft_clip(x, drive):
    return np.tanh(x / np.abs(x).max() * drive) / np.tanh(drive)


def one_shot(x, length, peak=0.95, drive=1.0, thump=0.0, thump_hz=58.0, low=30.0, high=17000.0):
    """Trim to the attack, optionally add a body thump, fade the tail out."""
    x = bandpass(x, low, high)
    onset = np.argmax(np.abs(x) > 0.12 * np.abs(x).max())
    x = x[max(0, onset - int(0.003 * RATE)):][:int(length * RATE)].copy()
    x = soft_clip(x, drive)
    if thump > 0.0:
        t = np.arange(len(x)) / RATE
        # Pitch drops as the shell gives: a chassis taking the hit.
        phase = 2 * np.pi * np.cumsum(thump_hz * (1 + 1.2 * np.exp(-t * 30))) / RATE
        x = x + thump * np.sin(phase) * np.exp(-t * 13) * (1 - np.exp(-t * 900))
    fade = int(min(0.35 * length, 0.6) * RATE)
    fade = min(fade, len(x) // 2)
    x[-fade:] *= np.linspace(1, 0, fade) ** 2
    x[:64] *= np.linspace(0, 1, 64)
    # Level by the loudest 150 ms, not the peak, so every take of a kind lands
    # equally hard and the game alone decides how loud a hit is.
    n = min(int(0.15 * RATE), len(x))
    power = np.convolve(x ** 2, np.ones(n) / n, "valid").max()
    x = x * (PUNCH / np.sqrt(power))
    return np.where(np.abs(x) > 0.6, np.sign(x) * (0.6 + (peak - 0.6) * np.tanh((np.abs(x) - 0.6) / (peak - 0.6))), x)


def rms_level(x, rms):
    x = x * (rms / np.sqrt(np.mean(x ** 2)))
    return np.tanh(x * 0.9) / 0.9


def even_out(x, window=0.4):
    """Flatten slow level changes so a loop doesn't pump."""
    n = int(window * RATE)
    padded = np.pad(x ** 2, n, mode="reflect")
    window = np.zeros(len(padded))
    window[:n] = np.hanning(n) / np.hanning(n).sum()
    # Averaged through the spectrum: a plain convolution takes minutes.
    smooth = np.fft.irfft(np.fft.rfft(padded) * np.fft.rfft(np.roll(window, -(n // 2))), len(padded))
    env = np.sqrt(np.maximum(smooth[n:-n], 0.0))
    return x / np.maximum(env, 0.15 * env.max())


def loop(x, seconds, rms, fade=0.5, low=40.0, high=16000.0, even=True):
    """Cross-fade the end of a steady stretch into its start."""
    x = bandpass(x, low, high)
    if even:
        x = even_out(x)
    n, f = int(seconds * RATE), int(fade * RATE)
    if len(x) < n + f:
        raise ValueError(f"need {seconds + fade} s, have {len(x) / RATE:.2f} s")
    y = x[:n].copy()
    k = np.linspace(0, np.pi / 2, f)
    y[:f] = x[:f] * np.sin(k) + x[n:n + f] * np.cos(k)
    return rms_level(y, rms)


def grain_loop(x, seconds, rms, grain=0.28, overlap=5, low=40.0, high=16000.0):
    """Scatter short windowed grains round a circle: endless texture from a
    recording too short to loop."""
    x = even_out(bandpass(x, low, high), 0.2)
    n, g = int(seconds * RATE), int(grain * RATE)
    y = np.zeros(n)
    window = np.sin(np.linspace(0, np.pi, g)) ** 2
    count = int(seconds / grain * overlap)
    for i in range(count):
        at = int((i + rng.uniform(-0.4, 0.4)) * n / count)
        start = rng.integers(0, len(x) - g)
        y[(at + np.arange(g)) % n] += x[start:start + g] * window * rng.uniform(0.7, 1.1)
    return rms_level(y, rms)


def smear(x, seconds, window=0.7):
    """Keep a crowd's colour and lose its words.

    Each output frame has the spectrum of a stretch of the recording but
    random phases, so nothing shorter than the window survives: no syllables,
    no single voices, only the roar. Wraps round, so it loops.
    """
    n, size = int(seconds * RATE), int(window * RATE) // 2 * 2
    hop = size // 4
    frames = int(np.ceil(n / hop))
    n = frames * hop
    y = np.zeros(n)
    w = np.hanning(size + 1)[:size]
    for i in range(frames):
        start = int((len(x) - size) * i / frames)
        magnitude = np.abs(np.fft.rfft(x[start:start + size] * w))
        # Average neighbouring bins: a held vowel is a comb of thin lines.
        magnitude = np.convolve(magnitude, np.ones(31) / 31, "same")
        turned = np.fft.irfft(magnitude * np.exp(2j * np.pi * rng.random(len(magnitude))), size)
        y[(i * hop + np.arange(size)) % n] += turned * w
    return y


def road_noise(seconds, rms):
    """Tyres on asphalt: pink-ish noise with the bump near 900 Hz where tread
    and texture meet, and the 210 Hz ring of the air inside the tyre."""
    n = int(seconds * RATE)
    f = np.maximum(np.fft.rfftfreq(n, 1 / RATE), 1.0)
    gain = f ** -0.45 * (1 + 1.6 * np.exp(-np.log2(f / 900.0) ** 2 / 0.7) + 0.9 * np.exp(-((f - 210.0) / 28.0) ** 2))
    gain *= 1 / np.sqrt(1 + (50.0 / f) ** 6) / np.sqrt(1 + (f / 5000.0) ** 6)
    x = np.fft.irfft(gain * np.exp(2j * np.pi * rng.random(len(f))), n)  # periodic, so it loops
    return rms_level(x, rms)


def rain(seconds, rms):
    """Steady rain: a wash of far-off drops with nearer ones pattering over it."""
    dice = np.random.default_rng(61)
    n = int(seconds * RATE)
    f = np.fft.rfftfreq(n, 1 / RATE)
    gain = 1 / np.sqrt(1 + (500.0 / np.maximum(f, 1.0)) ** 3) / np.sqrt(1 + (f / 5200.0) ** 3)
    wash = np.fft.irfft(gain * np.exp(2j * np.pi * dice.random(len(f))), n)
    x = wash / np.sqrt(np.mean(wash ** 2))
    for _ in range(int(110 * seconds)):
        length = int(dice.uniform(0.004, 0.014) * RATE)
        t = np.arange(length) / RATE
        drop = np.sin(2 * np.pi * dice.uniform(900, 4200) * t) * np.exp(-t * dice.uniform(300, 900)) * dice.uniform(0.6, 3.2) ** 1.4
        x[(np.arange(length) + dice.integers(n)) % n] += drop  # wraps, so it loops
    return rms_level(x, rms)


def save(out: Path, name, x):
    with wave.open(str(out / f"{name}.wav"), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes((np.clip(x, -1, 1) * 32000).astype("<i2").tobytes())


def save_ogg(out: Path, name, x):
    """Long crowd recordings: Vorbis."""
    save(out, name, x)
    wav = out / f"{name}.wav"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(wav), "-c:a", "libvorbis", "-q:a", "5",
                    "-map_metadata", "-1", str(out / f"{name}.ogg")], check=True)
    wav.unlink()


def main():
    src, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)

    # Crashes: whole-car hits.
    heavy = [(237375, 0.43, 2.6), (592388, 0.0, 2.2), (420356, 0.0, 2.0), (807437, 0.0, 0.95), (859154, 0.0, 1.8), (545692, 0.0, 0.57)]
    for i, (sound, start, length) in enumerate(heavy):
        save(out, f"crash_heavy_{i + 1}", one_shot(load(src, sound, start), length, drive=1.8, thump=0.75, thump_hz=48 + 4 * i))
    medium = [(340598, 0.0, 0.42), (340598, 1.05, 0.75), (340598, 1.85, 0.8), (340495, 0.75, 0.6), (344592, 0.73, 0.9), (406197, 0.25, 1.0), (488589, 0.0, 0.9)]
    for i, (sound, start, length) in enumerate(medium):
        save(out, f"crash_medium_{i + 1}", one_shot(load(src, sound, start), length, drive=1.4, thump=0.45, thump_hz=66 + 5 * i))
    light = [(262516, 0.0, 0.5), (626811, 0.0, 0.75), (263620, 1.5, 0.8), (86236, 1.0, 0.7), (638613, 0.0, 0.7), (340495, 0.1, 0.5)]
    for i, (sound, start, length) in enumerate(light):
        save(out, f"crash_light_{i + 1}", one_shot(load(src, sound, start), length, drive=1.2))
    for i, (sound, start, length) in enumerate([(587928, 0.0, 1.2), (336425, 0.0, 1.8), (613879, 0.0, 1.6)]):
        save(out, f"glass_{i + 1}", one_shot(load(src, sound, start), length, low=300.0))
    for i, (sound, start, length) in enumerate([(703247, 0.0, 2.4), (703248, 0.0, 2.2), (874532, 0.0, 1.2)]):
        save(out, f"debris_{i + 1}", one_shot(load(src, sound, start), length, low=120.0))

    # Tyres and bodywork.
    save(out, "roll_dirt", loop(load(src, 251662, 1.0), 7.0, 0.2))
    save(out, "slide_dirt", grain_loop(np.concatenate([load(src, 637161, 0.2, 0.9), load(src, 536760, 0.3, 1.0)]), 4.0, 0.26))
    save(out, "gravel_spray", grain_loop(load(src, 567249, 0.0, 2.6), 5.0, 0.22, grain=0.35, overlap=3, low=250.0))
    save(out, "roll_asphalt", road_noise(5.0, 0.2))
    save(out, "roll_snow", grain_loop(load(src, 251662, 1.0, 9.0), 5.0, 0.2, grain=0.12, overlap=4, low=90.0, high=1500.0))
    save(out, "squeal_1", grain_loop(load(src, 76804, 7.75, 9.35), 4.0, 0.2, grain=0.55, overlap=4, low=300.0))
    save(out, "squeal_2", loop(load(src, 71739, 5.0, 11.5), 5.0, 0.2, low=300.0))
    save(out, "squeal_3", grain_loop(load(src, 71740, 3.3, 5.5), 4.0, 0.2, grain=0.6, overlap=4, low=300.0))
    save(out, "scrape_metal", grain_loop(load(src, 452647, 1.15, 2.5), 4.0, 0.24, grain=0.4, overlap=4, low=80.0))
    save(out, "roll_steel", grain_loop(load(src, 62332, 4.0, 11.0), 4.0, 0.2, grain=0.3, overlap=3, low=60.0))

    # The car itself.
    gusts = np.fft.rfftfreq(5 * RATE, 1 / RATE)
    gain = 1 / np.sqrt(1 + (90.0 / np.maximum(gusts, 1.0)) ** 4) / np.sqrt(1 + (gusts / 420.0) ** 3)
    save(out, "wind", rms_level(np.fft.irfft(gain * np.exp(2j * np.pi * rng.random(len(gusts))), 5 * RATE), 0.2))
    save(out, "rain", rain(8.0, 0.2))
    save(out, "rattle", loop(load(src, 344610, 0.3), 7.5, 0.2, low=180.0, high=9000.0))
    save(out, "steam", loop(load(src, 413475, 5.0, 12.0), 5.0, 0.2, low=400.0, high=12000.0))
    save(out, "starter", one_shot(load(src, 32416, 0.75), 1.3, low=90.0))
    for i, (sound, start, length) in enumerate([(552026, 4.1, 1.1), (508281, 1.85, 0.7), (878048, 3.0, 1.6)]):
        save(out, f"creak_{i + 1}", rms_level(one_shot(load(src, sound, start), length, low=90.0, high=9000.0), 0.15))
    for i, (sound, start, length) in enumerate([(263620, 1.5, 0.35), (86236, 1.0, 0.3), (406197, 0.25, 0.4)]):
        # Suspension: the thud of a slammed door or hood without its ring.
        save(out, f"clunk_{i + 1}", one_shot(load(src, sound, start), length, thump=0.6, thump_hz=70 + 9 * i, high=900.0))

    # Crowd: heard across a track, never understood.
    save_ogg(out, "crowd_murmur", rms_level(smear(bandpass(load(src, 706497, 1.0), 160.0, 2200.0), 24.0), 0.16))
    save_ogg(out, "crowd_excited", rms_level(smear(bandpass(load(src, 480765, 1.0), 180.0, 3500.0), 24.0, 0.5), 0.2))
    cheers = [(397434, 0.0, 9.0), (449915, 2.4, 9.0), (139972, 0.0, 6.8), (182571, 0.4, 6.0)]
    for i, (sound, start, length) in enumerate(cheers):
        x = bandpass(load(src, sound, start, start + length), 160.0, 4000.0)
        # A short window keeps the swell of the cheer but no single shout.
        x = smear(x, len(x) / RATE, 0.2)
        n = int(0.25 * RATE)
        x[:n] *= np.linspace(0, 1, n)
        x[-6 * n:] *= np.linspace(1, 0, 6 * n) ** 1.5
        save_ogg(out, f"crowd_cheer_{i + 1}", rms_level(x, 0.2))
    for i, (sound, start, length) in enumerate([(324898, 0.6, 2.8), (635110, 0.0, 1.2)]):
        x = one_shot(load(src, sound, start), length, low=160.0, high=3500.0)
        save(out, f"crowd_gasp_{i + 1}", rms_level(smear(x, len(x) / RATE, 0.12), 0.18))
    save(out, "horn", rms_level(one_shot(load(src, 131930, 0.3), 1.9), 0.25))


if __name__ == "__main__":
    main()
