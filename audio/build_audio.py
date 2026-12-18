"""Render original mono PCM effects and an eight-bar title loop. Python standard library."""
from array import array
from math import exp, sin, tau, tanh
from pathlib import Path
import random
import wave

ROOT = Path(__file__).parent
RATE = 24000
rng = random.Random(612)


def render(name, data):
    gain = 0.84 / max(abs(x) for x in data)
    pcm = array("h", (round(32767 * gain * x) for x in data))
    with wave.open(str(ROOT / (name + ".wav")), "wb") as f:
        f.setparams((1, 2, RATE, 0, "NONE", ""))
        f.writeframes(pcm.tobytes())


def noise(duration, smoothing):
    low = 0
    for _ in range(round(RATE * duration)):
        low += (rng.uniform(-1, 1) - low) * smoothing
        yield low


def hit(name, modes, decay, grain):
    out = []
    for i, n in enumerate(noise(0.4, 0.85)):
        t = i / RATE
        ring = sum(sin(tau * hz * t) / (1 + k * 0.55) for k, hz in enumerate(modes))
        out.append((grain * n * exp(-t * 170) + ring * exp(-t * decay)) * min(t * 3000, 1))
    render(name, out)


hit("slap", [228, 705, 1583, 3902], 49, 4)
hit("catch", [363, 771, 2037], 92, 2)
hit("post", [147, 332, 686, 1186], 22, 1.9)
hit("tick", [660, 990], 43, 0.24)
hit("snow", [77, 148], 32, 4)

for name, length, alpha in [("wind", 8, 0.013), ("edge", 2, 0.58), ("crowd", 2.6, 0.16)]:
    out = []
    prev = 0
    for i, n in enumerate(noise(length, alpha)):
        t = i / RATE
        a = min(t * 9, 1, (length - t) * 4)
        if name == "wind":
            a *= 0.7 + 0.18 * sin(tau * t / 4) + 0.12 * sin(tau * t / 1.6)
        elif name == "edge":
            n, prev = n - prev * 0.65, n
            a *= 0.55 + 0.27 * sin(tau * t * 2) + 0.12 * sin(tau * t * 41)
        else:
            a *= exp(-t * 0.84)
            n += 0.055 * sum(sin(tau * (382 + 31 * k) * t + 9 * sin(t * (5 + k))) for k in range(8))
        out.append(a * n)
    render(name, out)

horn = []
for i in range(RATE * 2):
    t = i / RATE
    swell = min(1, t * 14) * exp(-5 * max(0, t - 0.9))
    brass = sum(sin(tau * f * (t + 0.002 * exp(-17 * t))) for f in (146.83, 147.2, 220, 293.66))
    horn.append(tanh(brass * 0.68) * swell)
render("horn", horn)

# A muted, syncopated organ riff above a short bass and snare pattern.
step = RATE // 4
song = [0.0] * (64 * step)
for i in range(64):
    root = [38, 34, 41, 36, 38, 34, 36, 33][i // 8]
    notes = []
    if i % 8 in (0, 3, 4, 6):
        notes.append((root, 0.43, 6))
    if i % 8 in (1, 4, 7):
        notes += [(root + n, 0.12, 10) for n in [12, 19, 26]]
    if i % 16 in (0, 2, 5, 6, 9, 12, 14):
        notes.append(([62, 65, 69, 72, 69, 67, 65][[0, 2, 5, 6, 9, 12, 14].index(i % 16)], 0.24, 7))
    for j in range(4 * step):
        t = j / RATE
        sample = 0
        for midi, gain, decay in notes:
            phase = tau * 440 * 2 ** ((midi - 69) / 12) * t
            sample += gain * (sin(phase) + 0.27 * sin(phase * 2)) * exp(-t * decay) * min(1, t * 200)
        if i % 4 == 0:
            sample += 0.55 * sin(tau * 56 * t + 9 * (1 - exp(-t * 45))) * exp(-t * 16)
        sample += rng.uniform(-1, 1) * (0.29 * exp(-t * 24) if i % 4 == 2 else 0.08 * exp(-t * 90))
        song[(i * step + j) % len(song)] += sample
render("organ", song)

# Lake ice "singing" as it shifts: falling chirps over a low boom, with echoes.
ice = [0.0] * round(RATE * 2.6)
for start, gain, high in [(0.0, 1.0, 2600), (0.09, 0.5, 1900), (0.33, 0.3, 2300), (0.62, 0.16, 2000), (0.98, 0.08, 2400)]:
    phase = 0.0
    for i in range(round(RATE * 1.5)):
        t = i / RATE
        phase += tau * (230 + (high - 230) * exp(-t * 15)) / RATE
        j = round(start * RATE) + i
        if j < len(ice):
            ice[j] += gain * sin(phase) * min(t * 500, 1) * exp(-t * 5.2)
for i in range(round(RATE * 1.2)):
    t = i / RATE
    ice[i] += 0.7 * sin(tau * (52 + 34 * exp(-t * 18)) * t) * exp(-t * 5)
render("ice", ice)

# A freighter's horn from far out on the lake: one long, soft blast and its echo.
ship = [0.0] * round(RATE * 4.6)
for start, gain in [(0.0, 1.0), (1.15, 0.2)]:
    for i in range(round(RATE * 3.2)):
        t = i / RATE
        swell = min(1, t * 2.6) * min(1, max(0.0, 2.9 - t) * 2.2)
        tone = sum(sin(tau * f * t + 0.6 * sin(tau * 0.7 * t)) / (1 + k * 1.4) for k, f in enumerate((92.5, 138.6, 185, 277.2, 370)))
        j = round(start * RATE) + i
        if j < len(ship):
            ship[j] += gain * tanh(tone * 0.6) * swell
render("ship", ship)

# Arcade rules. A body check that puts someone on the ice: a low thud with a crunch of snow.
boom = []
for i, n in enumerate(noise(0.7, 0.5)):
    t = i / RATE
    thud = sin(tau * (46 * t + 9 * (1 - exp(-t * 26)))) * exp(-t * 7.5)
    boom.append((thud * 1.3 + n * 1.1 * exp(-t * 30) + n * 0.25 * exp(-t * 6)) * min(t * 2500, 1))
render("boom", boom)

# A special going off: a quick rising sweep under a bright chord.
power = []
phase = 0.0
for i, n in enumerate(noise(0.9, 0.3)):
    t = i / RATE
    phase += tau * (150 + 1250 * min(1, t / 0.28) ** 2) / RATE
    sweep = sin(phase) * min(1, t * 60) * exp(-max(0, t - 0.26) * 16)
    chord = sum(sin(tau * f * t) for f in (523.25, 659.25, 783.99, 1046.5)) * 0.2 * min(1, max(0, t - 0.2) * 40) * exp(-max(0, t - 0.24) * 5.5)
    power.append(sweep * 0.7 + chord + n * 0.25 * exp(-t * 9))
render("power", power)

# The cannon: a crack, a falling roar and a rumble underneath.
cannon = []
phase = 0.0
for i, n in enumerate(noise(1.1, 0.34)):
    t = i / RATE
    phase += tau * (60 + 320 * exp(-t * 11)) / RATE
    crack = rng.uniform(-1, 1) * exp(-t * 85)
    cannon.append((crack * 1.2 + tanh(sin(phase) * 2.2) * exp(-t * 5.5) + n * 1.5 * exp(-t * 6.5)) * min(t * 4000, 1))
render("cannon", cannon)
