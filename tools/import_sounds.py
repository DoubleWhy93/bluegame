"""Cuts CC0 Freesound recordings into assets/audio/*.wav: picks the loudest moment of each, trims, levels.

Run:  python tools/import_sounds.py <downloads_dir> [out_dir] [--audition]
Needs the `soundfile` package. <downloads_dir> holds <id>.mp3, each sound's HQ preview. Every id below is
licensed CC0 on its Freesound page; assets/CREDITS.md lists them. --audition writes every candidate as
<slot>__<id>.wav and prints measurements instead of writing the slots from the first id only.
"""
import os
import sys

import numpy as np
import soundfile
from scipy.io import wavfile
from scipy.signal import resample_poly

RATE = 44100
# Slot -> (mode, seconds, candidate ids). `shot` takes one hit out of a take, up to that long; `pass` takes
# a window with the loudest moment `seconds[0]` in and `seconds[1]` after it; `loop` crossfades into a loop.
SLOTS = {
    "explosion_l": ("shot", 3.5, [609587, 417691, 703485, 568140]),
    "explosion_m": ("shot", 2.5, [737321, 568140, 563010, 609587]),
    "explosion_s": ("shot", 1.6, [784163, 337298, 621003, 757038]),
    "hit": ("shot", 0.5, [693421, 472007, 732089, 563015]),
    "cannon": ("shot", 1.6, [239135, 127845, 853281, 448002]),
    "artillery": ("shot", 2.2, [239137, 702245, 853281, 175430]),
    "gun": ("shot", 1.0, [187767, 239135, 339976, 448002]),
    "mg": ("shot", 0.9, [239138, 482122, 482121, 165394]),
    "flak": ("shot", 1.0, [854186, 342184, 39071]),
    "flame": ("shot", 0.9, [831929, 757844, 831738, 395039]),
    "missile": ("shot", 1.4, [398213, 521377, 458669, 857959]),
    "ricochet": ("shot", 0.7, [148840, 392975, 30932]),
    "jet": ("pass", (1.4, 3.6), [401255, 189446, 721250]),
    "bomber": ("pass", (7.0, 7.0), [221899, 213099, 71692]),
    "rotor": ("pass", (3.5, 3.5), [420442, 825475, 241190]),
    "ack": ("shot", 0.3, [522164, 760245]),
    "ack_attack": ("shot", 0.45, [47646, 760245, 522164]),
    "wind": ("loop", 20.0, [675710]),
}
# Fine-tuning after measuring: a slot's chosen id when it isn't the first candidate.
CHOSEN = {"explosion_l": 417691, "explosion_m": 737321, "explosion_s": 784163, "hit": 732089, "cannon": 127845, "artillery": 239137, "gun": 239135, "mg": 239138, "flak": 854186, "flame": 395039, "missile": 398213, "ricochet": 392975, "jet": 721250, "bomber": 221899, "rotor": 825475, "ack": 522164, "ack_attack": 47646, "wind": 675710}


def load(path):
    x, rate = soundfile.read(path, always_2d=True)
    x = x.mean(axis=1)
    if rate != RATE:
        x = resample_poly(x, RATE, rate)
    return x - x.mean()


def envelope(x, ms=5):
    n = max(1, int(RATE * ms / 1000))
    total = np.concatenate([np.zeros(n), np.cumsum(np.abs(x))])
    return ((total[n:] - total[:-n]) / n)[:len(x)]


def cut_shot(x, seconds):
    """The loudest hit: from just before it rises to where it dies or the next hit starts."""
    env = envelope(x)
    peak = int(np.argmax(env))
    level = env[peak]
    start = peak
    while start > 0 and env[start] > level * 0.03 and peak - start < RATE * 0.25:
        start -= 1
    end = min(len(x), start + int(seconds * RATE))
    # Slow envelope: a blast's rumble churns a lot, and only a real second hit should end the cut.
    slow = envelope(x, 40)
    top = slow[peak]
    after = peak + int(0.15 * RATE)
    tail = slow[after:end]
    if len(tail):
        floor = np.minimum.accumulate(tail)
        again = np.nonzero((tail > floor * 3) & (tail > top * 0.4))[0]
        if len(again):
            end = after + int(again[0]) - int(0.02 * RATE)
    alive = np.nonzero(slow[peak:end] > top * 0.01)[0]
    if len(alive):
        end = min(end, peak + int(alive[-1]) + int(0.05 * RATE))
    y = x[max(0, start - int(0.002 * RATE)):end].copy()
    fade = min(len(y) // 3, int(0.12 * RATE))
    y[-fade:] *= np.linspace(1, 0, fade) ** 2
    return y


def cut_pass(x, before, after):
    env = envelope(x, 250)
    peak = int(np.argmax(env))
    y = np.zeros(int((before + after) * RATE))
    a = max(0, peak - int(before * RATE))
    b = min(len(x), peak + int(after * RATE))
    part = x[a:b]
    at = int(before * RATE) - (peak - a)
    y[at:at + len(part)] = part
    edge = int(0.4 * RATE)
    y[:edge] *= np.linspace(0, 1, edge)
    y[-edge:] *= np.linspace(1, 0, edge)
    return y


def cut_loop(x, seconds):
    n, m = int(seconds * RATE), int(1.5 * RATE)
    n = min(n, len(x) - m)
    y = x[:n].copy()
    r = np.linspace(0, 1, m)
    y[:m] = x[n:n + m] * np.sqrt(1 - r) + x[:m] * np.sqrt(r)
    return y


def cut(x, mode, seconds):
    if mode == "shot":
        return cut_shot(x, seconds)
    if mode == "pass":
        return cut_pass(x, *seconds)
    return cut_loop(x, seconds)


def write(path, y):
    y = y / (np.max(np.abs(y)) + 1e-9) * 0.89
    wavfile.write(path, RATE, (y * 32767).astype(np.int16))


def describe(y):
    """Length, level, brightness over time, and low-end share: enough to tell a boom from a pop."""
    n = len(y)
    spec = np.abs(np.fft.rfft(y)) ** 2
    f = np.fft.rfftfreq(n, 1 / RATE)
    bass = spec[f < 200].sum() / spec.sum()
    centroid = (spec * f).sum() / spec.sum()
    rms = 20 * np.log10(np.sqrt(np.mean(y * y)) / (np.max(np.abs(y)) + 1e-9) + 1e-9)
    return f"{n / RATE:5.2f}s crest {-rms:4.1f}dB bass {bass * 100:3.0f}% centroid {centroid:5.0f}Hz"


if __name__ == "__main__":
    src = sys.argv[1]
    audition = "--audition" in sys.argv
    args = [a for a in sys.argv[2:] if not a.startswith("--")]
    out = args[0] if args else "assets/audio"
    os.makedirs(out, exist_ok=True)
    for slot, (mode, seconds, ids) in SLOTS.items():
        for sid in ids if audition else [CHOSEN.get(slot, ids[0])]:
            path = os.path.join(src, f"{sid}.mp3")
            if not os.path.exists(path):
                print(slot, sid, "missing")
                continue
            y = cut(load(path), mode, seconds)
            write(os.path.join(out, f"{slot}__{sid}.wav" if audition else slot + ".wav"), y)
            print(f"{slot:12} {sid:>7} {describe(y)}")
