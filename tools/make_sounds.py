"""Synthesises the game's interface sounds into assets/audio/*.wav (16-bit mono, 44.1 kHz). Weapons, impacts,
aircraft and wind are recordings: see tools/import_sounds.py.

Run:  python tools/make_sounds.py [out_dir]
Built from filtered noise and struck-metal partials with a fixed seed, so a run reproduces the same files.
"""
import os
import sys

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, fftconvolve, sosfilt

RATE = 44100
OUT = sys.argv[1] if len(sys.argv) > 1 else "assets/audio"
rng = np.random.default_rng(7)


def times(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def noise(seconds):
    return rng.uniform(-1.0, 1.0, int(seconds * RATE))


def low(x, hz):
    return sosfilt(butter(2, hz, "low", fs=RATE, output="sos"), x)


def band(x, lo, hi):
    return sosfilt(butter(2, [lo, hi], "band", fs=RATE, output="sos"), x)


def unit(x):
    """Scaled to RMS 1, so bands of very different width can be mixed by sensible amounts."""
    return x / (np.sqrt(np.mean(x * x)) + 1e-9)


def layer(seconds, lo, hi, amount, tau, attack=0.0015):
    """A band of noise that bursts and dies away with time constant `tau`."""
    t = times(seconds)
    x = unit(band(noise(seconds), lo, hi)) if lo > 0 else unit(low(noise(seconds), hi))
    return x * amount * np.exp(-t / tau) * (1 - np.exp(-t / attack))


def mix(*parts):
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[:len(p)] += p
    return out


def delay(x, seconds):
    return np.concatenate([np.zeros(int(seconds * RATE)), x])


def fade(x, in_s=0.002, out_s=0.02):
    x = x.copy()
    a, b = int(in_s * RATE), int(out_s * RATE)
    if a:
        x[:a] *= np.linspace(0, 1, a)
    if b:
        x[-b:] *= np.linspace(1, 0, b)
    return x


def space(x, wet, length, tone=1400):
    """Open ground: a late, dark wash of reflections off hills and walls, no room sound."""
    ir = unit(low(noise(length), tone)) * np.exp(-times(length) * 5.5 / length)
    ir = delay(ir, 0.07)
    ir[int(0.16 * RATE):int(0.17 * RATE)] *= 3.0
    tail = fftconvolve(x, ir)
    tail = tail / (np.max(np.abs(tail)) + 1e-9) * np.max(np.abs(x))
    return mix(x, tail * wet)


def clank(partials, tau, amount=1.0):
    """Struck steel: inharmonic ringing with a tick on the front."""
    seconds = tau * 6
    t = times(seconds)
    ring = sum(np.sin(2 * np.pi * f * t) * a * np.exp(-t / (tau / (i + 1))) for i, (f, a) in enumerate(partials))
    return mix(ring * amount * 0.5, layer(seconds, 800, 6000, 0.9 * amount, 0.004, 0.0003))


def saw(freq, seconds, top=14):
    phase = 2 * np.pi * freq * times(seconds) + rng.uniform(0, 6.28)
    return sum(np.sin(phase * k) / k for k in range(1, top))


def horn(freq, seconds):
    """An air raid klaxon heard over the radio."""
    x = np.tanh((saw(freq, seconds) + saw(freq * 1.5, seconds) * 0.6) * 1.5)
    return fade(band(x, 280, 1900), 0.03, 0.06)


def swell(freqs, seconds, rumble):
    """A low swell for the end of a mission: detuned, slow, no melody."""
    t = times(seconds)
    x = sum(saw(f, seconds, 8) + saw(f * 1.006, seconds, 8) for f in freqs)
    env = np.sin(np.pi * np.minimum(t / seconds * 1.6, 1.0) * 0.5) * np.exp(-np.maximum(t - seconds * 0.55, 0) * 2.2)
    return space(mix(low(x, 700) * env, layer(seconds, 0, 90, rumble, seconds * 0.4, 0.3)), 0.3, 1.5, 700)


def zap(seconds):
    """Electric crack: bright noise chopped at random by a buzzing mains-like tone."""
    t = times(seconds)
    chop = np.repeat(rng.uniform(0.0, 1.0, int(seconds * 900) + 1), RATE // 900 + 1)[:len(t)] ** 3
    buzz = np.sign(np.sin(2 * np.pi * 120 * t)) * 0.3
    return space(mix(band(noise(seconds), 1800, 9000) * chop * np.exp(-t / 0.12) * 2.2, buzz * np.exp(-t / 0.09)), 0.15, 0.3, 3000)


SOUNDS = {
    "click": lambda: layer(0.03, 1200, 5000, 1.0, 0.003, 0.0002),
    "denied": lambda: mix(layer(0.2, 60, 260, 2.0, 0.03, 0.002), delay(layer(0.2, 60, 260, 2.0, 0.03, 0.002), 0.11)),
    "build": lambda: space(mix(layer(0.4, 50, 240, 2.4, 0.05, 0.003), clank([(233, 1.0), (377, 0.7), (641, 0.45)], 0.09)), 0.25, 0.5),
    "capture": lambda: space(mix(clank([(180, 1.0), (295, 0.7), (530, 0.4)], 0.12), delay(clank([(240, 1.0), (392, 0.7)], 0.14), 0.16)), 0.3, 0.7),
    "alert": lambda: space(mix(horn(138, 0.45), delay(horn(138, 0.45), 0.6)), 0.3, 0.8),
    "victory": lambda: swell([73.4, 110.0, 146.8, 220.0], 4.0, 0.4),
    "defeat": lambda: swell([65.4, 77.8, 98.0, 155.6], 4.5, 1.2),
    "zap": lambda: zap(0.35),
}


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for name, make in SOUNDS.items():
        x = make()
        x = np.tanh(x / np.max(np.abs(x)) * 1.7)
        x = x / np.max(np.abs(x)) * 0.89
        x = fade(x, 0.0, 0.015)
        wavfile.write(os.path.join(OUT, name + ".wav"), RATE, (x * 32767).astype(np.int16))
        print(name, round(len(x) / RATE, 2), "s")
