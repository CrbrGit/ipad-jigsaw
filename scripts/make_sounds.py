#!/usr/bin/env python3
"""Synthesises the app's two sound effects, so nothing has to be licensed."""
import math
import pathlib
import random
import struct
import wave

RATE = 44100
OUT = pathlib.Path(__file__).resolve().parent.parent / "App" / "Sounds"


def write(name, samples):
    peak = max(abs(s) for s in samples)
    OUT.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUT / name), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(b"".join(struct.pack("<h", int(s / peak * 0.7 * 32767)) for s in samples))


def snap():
    """A short wooden click: two damped tones and a touch of noise."""
    rnd = random.Random(1)
    out = []
    for i in range(int(RATE * 0.11)):
        t = i / RATE
        s = 0.8 * math.sin(2 * math.pi * 1150 * t) * math.exp(-t * 75)
        s += 0.6 * math.sin(2 * math.pi * 420 * t) * math.exp(-t * 48)
        s += 0.5 * rnd.uniform(-1, 1) * math.exp(-t * 420)
        out.append(s * min(1, i / 20))
    return out


def finish():
    """A rising major arpeggio with bell-like tones."""
    notes = [(0.00, 523.25), (0.13, 659.25), (0.26, 783.99), (0.39, 1046.5), (0.62, 1318.5), (0.62, 783.99)]
    out = [0.0] * int(RATE * 2.6)
    for start, f in notes:
        first = int(start * RATE)
        for i in range(len(out) - first):
            t = i / RATE
            tone = sum(a * math.sin(2 * math.pi * f * h * t) * math.exp(-t * d)
                       for h, a, d in ((1, 1.0, 2.6), (2, 0.35, 4.5), (3.01, 0.12, 7)))
            out[first + i] += tone * min(1, i / 200)
    fade = int(RATE * 0.3)
    for i in range(fade):
        out[-1 - i] *= i / fade
    return out


write("snap.wav", snap())
write("finish.wav", finish())
