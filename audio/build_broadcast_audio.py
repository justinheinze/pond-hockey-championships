"""Synthesize Pass 5 reactive broadcast WAV cues (44.1 kHz, mono 16-bit PCM, <= -1.4 dBFS).
Never overwrites existing curated Foley WAVs; only writes the 6 new broadcast cues:
  - gasp_1.wav, gasp_2.wav: outdoor crowd near-miss gasps after wood post clangs
  - organ_sting_1.wav, organ_sting_2.wav: Hammond-style D-minor/F-major goal stings
  - countdown.wav: crisp broadcast final-10-seconds clock pip
  - buzzer.wav: warm outdoor tournament period/final air-horn buzzer
  - chime.wav: two-note bell for a completed Skills & Drills rep
"""
from array import array
from math import exp, pi, sin, tau, tanh
from pathlib import Path
import random
import wave

ROOT = Path(__file__).parent
RATE = 44100
TARGET_PEAK = 0.85  # -1.41 dBFS headroom


def write_wav(name: str, samples: list[float]) -> None:
    if not samples:
        raise ValueError(f"empty samples for {name}")
    # Remove any tiny DC offset and apply 6 ms de-click edge fades.
    mean = sum(samples) / len(samples)
    cleaned = [x - mean for x in samples]
    fade = min(len(cleaned) // 4, int(RATE * 0.006))
    for i in range(fade):
        w = 0.5 - 0.5 * sin(pi * (0.5 - i / max(1, fade)))
        cleaned[i] *= i / max(1, fade)
        cleaned[-1 - i] *= i / max(1, fade)
    peak = max(abs(x) for x in cleaned)
    gain = TARGET_PEAK / max(peak, 1e-9)
    pcm = array("h", (max(-32767, min(32767, round(32767 * gain * x))) for x in cleaned))
    out_path = ROOT / f"{name}.wav"
    with wave.open(str(out_path), "wb") as f:
        f.setparams((1, 2, RATE, 0, "NONE", ""))
        f.writeframes(pcm.tobytes())
    print(f"Rendered {out_path.name}: {len(samples)/RATE:.2f}s peak={20.0 * __import__('math').log10(TARGET_PEAK):+.2f} dBFS")


def bandpass_noise(n: int, rng: random.Random, f_hz: float, q: float) -> list[float]:
    """Simple 2-pole resonant bandpass filter on white noise for vocal crowd formants."""
    w0 = tau * f_hz / RATE
    alpha = sin(w0) / (2.0 * q)
    cos_w0 = sin(pi * 0.5 - w0)
    b0 = alpha
    b2 = -alpha
    a0 = 1.0 + alpha
    a1 = -2.0 * cos_w0
    a2 = 1.0 - alpha
    b0 /= a0
    b2 /= a0
    a1 /= a0
    a2 /= a0
    x1 = x2 = y1 = y2 = 0.0
    out = [0.0] * n
    for i in range(n):
        x0 = rng.uniform(-1.0, 1.0)
        y0 = b0 * x0 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1 = x1, x0
        y2, y1 = y1, y0
        out[i] = y0
    return out


def build_gasp(name: str, seed_val: int, pitch_shift: float) -> None:
    rng = random.Random(seed_val)
    dur = 0.92
    n = int(RATE * dur)
    # Outdoor crowd "OOOH!" vocal formants (F1 ~360 Hz, F2 ~780 Hz, airy shimmer ~1950 Hz)
    f1 = bandpass_noise(n, rng, 355.0 * pitch_shift, 4.2)
    f2 = bandpass_noise(n, rng, 770.0 * pitch_shift, 5.0)
    f3 = bandpass_noise(n, rng, 1920.0 * pitch_shift, 3.2)
    # Layer 10 slightly detuned crowd voices gliding down a half-step ("oooh...")
    voices = [
        (rng.uniform(165.0, 265.0) * pitch_shift, rng.uniform(0.0, tau), rng.uniform(4.2, 6.8))
        for _ in range(10)
    ]
    phases = [v[1] for v in voices]
    out = [0.0] * n
    for i in range(n):
        t = i / RATE
        # Sharp gasp swell (~75 ms attack), held breathy reaction, gentle outdoor snow decay
        attack = 1.0 - exp(-t * 28.0)
        decay = exp(-max(0.0, t - 0.14) * 3.9)
        env = attack * decay
        glide = 1.0 - 0.10 * min(1.0, t / 0.55)
        vocal = 0.0
        for idx, (freq, _ph, vib) in enumerate(voices):
            f_now = freq * glide * (1.0 + 0.012 * sin(tau * vib * t))
            phases[idx] += tau * f_now / RATE
            p = phases[idx]
            vocal += (sin(p) + 0.45 * sin(p * 2.0) + 0.18 * sin(p * 3.0))
        vocal *= 0.032
        breath = f1[i] * 1.15 + f2[i] * 0.72 + f3[i] * 0.24
        out[i] = tanh((breath * 1.65 + vocal) * env * 1.45)
    write_wav(name, out)


def build_organ_sting(name: str, notes: list[tuple[float, float, list[int]]]) -> None:
    """Classic Hammond drawbar stadium goal organ fanfare (key of D minor / F major)."""
    dur = max(start + length for start, length, _ in notes) + 0.35
    n = int(RATE * dur)
    out = [0.0] * n
    # Drawbar ratios: 16' (0.5x), 8' (1x), 5-1/3' (1.5x), 4' (2x), 2-2/3' (3x), 2' (4x)
    drawbars = [(0.5, 0.24), (1.0, 0.85), (1.5, 0.28), (2.0, 0.52), (3.0, 0.22), (4.0, 0.14)]
    for start, length, midis in notes:
        i0 = int(start * RATE)
        seg = int((length + 0.26) * RATE)
        for k in range(seg):
            idx = i0 + k
            if idx >= n:
                break
            t = k / RATE
            # Fast percussive key-click + warm hold + release
            att = min(1.0, t * 140.0)
            rel = exp(-max(0.0, t - length) * 14.0) if t > length else (1.0 - 0.14 * (t / max(length, 0.01)))
            leslie = 1.0 + 0.09 * sin(tau * 6.1 * (start + t))
            env = att * rel * leslie
            s = 0.0
            for m in midis:
                base_hz = 440.0 * (2.0 ** ((m - 69.0) / 12.0))
                vibr = 1.0 + 0.0028 * sin(tau * 5.8 * (start + t))
                for mult, amp in drawbars:
                    s += amp * sin(tau * base_hz * mult * vibr * t)
                # Subtle 3rd harmonic key-click percussion on onset
                s += 0.35 * sin(tau * base_hz * 3.0 * t) * exp(-t * 48.0)
            out[idx] += tanh(s * 0.22) * env
    # Soft outdoor air shimmer
    for i in range(n):
        out[i] = tanh(out[i] * 1.1)
    write_wav(name, out)


def build_countdown() -> None:
    """Crisp broadcast arena countdown pip (short, dry, unmistakable)."""
    dur = 0.12
    n = int(RATE * dur)
    out = [0.0] * n
    for i in range(n):
        t = i / RATE
        att = min(1.0, t * 450.0)
        body = (sin(tau * 1046.5 * t) * 0.78 + sin(tau * 2093.0 * t) * 0.28) * exp(-t * 42.0)
        click = sin(tau * 3136.0 * t) * 0.22 * exp(-t * 140.0)
        out[i] = (body + click) * att
    write_wav("countdown", out)


def build_buzzer() -> None:
    """Warm, authentic outdoor rink end-of-game horn/buzzer."""
    dur = 1.18
    n = int(RATE * dur)
    out = [0.0] * n
    rng = random.Random(2026)
    # Rich low brassy arena horn triad with slight outdoor grit
    freqs = [130.81, 131.45, 164.81, 196.0, 261.63, 392.0]
    amps = [0.85, 0.72, 0.44, 0.56, 0.38, 0.20]
    for i in range(n):
        t = i / RATE
        att = min(1.0, t * 38.0)
        rel = exp(-max(0.0, t - 0.80) * 9.5)
        env = att * rel
        wob = 0.0018 * sin(tau * 18.0 * t)
        s = 0.0
        for f, a in zip(freqs, amps):
            s += a * sin(tau * f * (t + wob))
        grit = rng.uniform(-0.08, 0.08) * exp(-t * 2.5)
        out[i] = tanh((s * 0.52 + grit) * 1.35) * env
    write_wav("buzzer", out)


def build_chime() -> None:
    """Crisp two-note bell for a finished drill rep: A5 then D6, in the organ's key."""
    dur = 0.8
    n = int(RATE * dur)
    out = [0.0] * n
    # Bell partials: (multiple of the note, level, decay per second)
    partials = [(1.0, 1.0, 7.5), (2.0, 0.42, 11.0), (2.76, 0.16, 16.0), (4.07, 0.08, 24.0)]
    for start, hz, level in [(0.0, 880.0, 0.82), (0.105, 1174.66, 1.0)]:
        i0 = int(start * RATE)
        for k in range(n - i0):
            t = k / RATE
            att = min(1.0, t * 900.0)
            s = 0.0
            for mult, amp, decay in partials:
                s += amp * sin(tau * hz * mult * t) * exp(-t * decay)
            # The mallet's tick on the strike
            s += 0.18 * sin(tau * hz * 5.4 * t) * exp(-t * 180.0)
            out[i0 + k] += s * att * level
    write_wav("chime", out)


if __name__ == "__main__":
    build_gasp("gasp_1", 701, 1.00)
    build_gasp("gasp_2", 702, 1.07)
    # Sting 1: classic hockey "Charge!" bright fanfare resolving to F major / D minor
    build_organ_sting("organ_sting_1", [
        (0.00, 0.11, [62, 69]),
        (0.12, 0.11, [65, 72]),
        (0.24, 0.11, [69, 74]),
        (0.36, 0.18, [72, 77]),
        (0.56, 0.11, [69, 74]),
        (0.68, 0.44, [65, 69, 72, 77]),
    ])
    # Sting 2: punchy arena goal celebratory riff in D minor -> F major
    build_organ_sting("organ_sting_2", [
        (0.00, 0.13, [62, 65, 69]),
        (0.15, 0.13, [65, 69, 72]),
        (0.30, 0.15, [67, 70, 74]),
        (0.47, 0.52, [65, 69, 72, 77]),
    ])
    build_countdown()
    build_buzzer()
    build_chime()
