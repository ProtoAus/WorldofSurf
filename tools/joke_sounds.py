#!/usr/bin/env python3
"""P2216: generate the joke cues (no sampled/third-party audio).

  joke_ghey.wav    a formant-synthesised "ghey" (Klatt-style cascade over a Rosenberg
                   glottal pulse); CSQC pitches it up per wrong-side board in a row
  joke_wasted.wav  a low impact and a falling tone, for the WASTED screen
  joke_died.wav    a slow low A-minor swell, for the YOU DIED screen

16-bit mono PCM, 22050 Hz, deterministic (seeded noise). A real recording can replace
joke_ghey.wav at the same path. --check verifies the committed files.
"""
from pathlib import Path
import argparse
import io
import math
import random
import struct
import wave

RATE = 22050
T = 1.0 / RATE
ROOT = Path(__file__).resolve().parents[1]


def lerp_track(points, t):
    """Piecewise-linear value of [(time, value), ...] at t."""
    if t <= points[0][0]:
        return points[0][1]
    for (t0, v0), (t1, v1) in zip(points, points[1:]):
        if t <= t1:
            return v0 + (v1 - v0) * (t - t0) / (t1 - t0)
    return points[-1][1]


class Resonator:
    """Klatt's two-pole resonator, coefficients updated per sample."""
    def __init__(self):
        self.y1 = self.y2 = 0.0

    def __call__(self, x, f, bw):
        c = -math.exp(-2 * math.pi * bw * T)
        b = 2 * math.exp(-math.pi * bw * T) * math.cos(2 * math.pi * f * T)
        a = 1 - b - c
        y = a * x + b * self.y1 + c * self.y2
        self.y2, self.y1 = self.y1, y
        return y


def ghey():
    rnd = random.Random(2216)
    burst_at, voice_at, end = 0.030, 0.046, 0.43
    n = round(end * RATE)
    # Velar onset (F2/F3 pinched together), /e/, then the glide to /I/.
    f1 = [(0.046, 220), (0.095, 520), (0.20, 490), (0.36, 340)]
    f2 = [(0.046, 2250), (0.095, 1980), (0.20, 2040), (0.36, 2330)]
    f3 = [(0.046, 2450), (0.095, 2640), (0.20, 2660), (0.36, 2950)]
    f0 = [(0.046, 118), (0.12, 136), (0.43, 92)]
    res = [Resonator() for _ in range(5)]
    burst = [Resonator(), Resonator()]
    out, phase, prev_flow = [], 0.0, 0.0
    period_jit = 1.0
    for i in range(n):
        t = i * T
        x = 0.0
        if burst_at <= t < burst_at + 0.022:
            k = (t - burst_at) / 0.022
            noise = rnd.uniform(-1, 1) * (1 - k) ** 2
            x += 2.4 * (burst[0](noise, 2300, 500) + 0.5 * burst[1](noise, 1600, 400))
        if t >= voice_at:
            hz = lerp_track(f0, t) * period_jit
            phase += hz * T
            if phase >= 1:
                phase -= 1
                period_jit = 1 + rnd.uniform(-0.01, 0.01)
            # Rosenberg flow: open 40%, close 16%, then closed.
            if phase < 0.40:
                flow = 0.5 - 0.5 * math.cos(math.pi * phase / 0.40)
            elif phase < 0.56:
                flow = math.cos(math.pi * (phase - 0.40) / 0.32)
            else:
                flow = 0.0
            src = (flow - prev_flow) * 40      # lip radiation: the derivative
            prev_flow = flow
            src += flow * rnd.uniform(-1, 1) * 0.25     # breath on the open phase
            amp = min(1.0, (t - voice_at) / 0.012) * min(1.0, (end - t) / 0.09)
            v = src * amp
            v = res[0](v, lerp_track(f1, t), 80)
            v = res[1](v, lerp_track(f2, t), 110)
            v = res[2](v, lerp_track(f3, t), 170)
            v = res[3](v, 3450, 260)
            v = res[4](v, 4300, 320)
            x += v
        out.append(x)
    return out


def wasted():
    rnd = random.Random(2217)
    n = round(1.7 * RATE)
    out, lp, phase = [], 0.0, 0.0
    for i in range(n):
        t = i * T
        hz = 38 + 70 * math.exp(-t / 0.25)
        phase += hz * T
        boom = math.sin(2 * math.pi * phase) * math.exp(-t / 0.55)
        lp += 0.08 * (rnd.uniform(-1, 1) - lp)          # one-pole low-passed noise
        hit = lp * 3.0 * math.exp(-t / 0.09)
        tone = 0.25 * math.sin(2 * math.pi * (220 - 60 * min(t, 1.2)) * t) * min(1, t / 0.2) * math.exp(-t / 0.7)
        out.append(boom + hit + tone)
    return out


def died():
    n = round(3.2 * RATE)
    notes = (55.0, 82.41, 110.0, 130.81)     # A1 E2 A2 C3
    out = []
    for i in range(n):
        t = i * T
        env = min(1.0, t / 0.35) * math.exp(-max(0.0, t - 0.5) / 1.1)
        v = 0.0
        for j, hz in enumerate(notes):
            vib = 1 + 0.004 * math.sin(2 * math.pi * (4.5 + j * 0.3) * t)
            for k in range(1, 15):              # a soft saw: 1/k^1.6 partials
                v += math.sin(2 * math.pi * hz * vib * k * t + j) / k ** 1.6
        out.append(v * env)
    # Three feedback combs for a cathedral tail.
    tail = list(out)
    for delay, g in ((1557, 0.62), (1867, 0.58), (2251, 0.55)):
        buf = [0.0] * n
        for i in range(n):
            buf[i] = out[i] + (g * buf[i - delay] if i >= delay else 0.0)
        tail = [a + 0.35 * b for a, b in zip(tail, buf)]
    return tail


CUES = {"ghey": ghey, "wasted": wasted, "died": died}


def encode(samples, peak):
    taper = round(0.02 * RATE)
    m = max(map(abs, samples)) or 1.0
    pcm = bytearray()
    for i, x in enumerate(samples):
        edge = min(1.0, (len(samples) - 1 - i) / taper)
        pcm += struct.pack("<h", max(-32767, min(32767, round(x / m * peak * 32767 * edge))))
    out = io.BytesIO()
    with wave.open(out, "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(RATE)
        wav.writeframes(bytes(pcm))
    return out.getvalue()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--output-dir", type=Path, default=ROOT / "ftesurf/sound/ftesurf")
    args = parser.parse_args()
    for name, make in CUES.items():
        path = args.output_dir / ("joke_" + name + ".wav")
        data = encode(make(), 0.7)
        if args.check:
            if not path.is_file() or path.read_bytes() != data:
                raise SystemExit("Missing or changed generated cue: " + str(path))
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        print(f"{name}: {len(data)} bytes, {'verified' if args.check else 'generated'}")


if __name__ == "__main__":
    main()
