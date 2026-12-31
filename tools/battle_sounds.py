"""Synthesize the original Battle Surf cues. No game samples or third-party DSP.

python3 tools/battle_sounds.py <output directory>  (writes the files it lacks only)
"""
import argparse
import math
import random
import struct
import wave
from pathlib import Path

RATE = 22050
TAU = 2 * math.pi
LENGTH = 3.0


def glide(points, u):
    # Piecewise-linear pitch through (u, hz) points, u in 0..1.
    for (u0, f0), (u1, f1) in zip(points, points[1:]):
        if u <= u1:
            return f0 + (f1 - f0) * (u - u0) / (u1 - u0)
    return points[-1][1]


def chirp(out, start, dur, points, amp, warble_hz, warble):
    # A whistled chirp: a near-pure tone along the glide with a fast warble
    # (the "twerp"), a faint second harmonic, a smooth bell envelope.
    phase = 0.0
    first = round(start * RATE)
    n = round(dur * RATE)
    for i in range(n):
        if first + i >= len(out):
            return
        u = i / n
        hz = glide(points, u) * (1 + warble * math.sin(TAU * warble_hz * i / RATE))
        phase += TAU * hz / RATE
        env = math.sin(math.pi * u) ** 1.6
        tone = math.sin(phase) + (0.12 * math.sin(2 * phase) if hz < 4900 else 0)
        out[first + i] += amp * env * tone


def dizzy_birds(rng):
    # P2533: three cartoon birds circling a dizzy head (cl_battle.qc draws three), each its own
    # pitch and call: a quick tweet-tweet, a dipping twerp, a short trill. Fades out by LENGTH.
    out = [0.0] * round(LENGTH * RATE)
    t = 0.02
    while t < LENGTH - 0.2:     # bird 1: tweet-tweet
        for k in range(2):
            s = 1 + rng.uniform(-.03, .03)
            chirp(out, t + k * 0.105, 0.075, [(0, 2700 * s), (.65, 4300 * s), (1, 3900 * s)], .55, 41, .045)
        t += rng.uniform(.42, .55)
    t = 0.27
    while t < LENGTH - 0.2:     # bird 2: twerp, lower
        s = 1 + rng.uniform(-.04, .04)
        chirp(out, t, 0.13, [(0, 3600 * s), (.45, 2350 * s), (1, 3350 * s)], .5, 53, .06)
        t += rng.uniform(.55, .7)
    t = 0.5
    while t < LENGTH - 0.4:     # bird 3: trill, higher
        s = 1 + rng.uniform(-.03, .03)
        for k in range(rng.choice((4, 5))):
            chirp(out, t + k * 0.044, 0.034, [(0, 3900 * s), (.5, 4650 * s), (1, 4100 * s)], .38, 0, 0)
        t += rng.uniform(.95, 1.25)
    return [x * min(1, (LENGTH - i / RATE) / 0.5) for i, x in enumerate(out)]


def resonator(hz, q):
    # Two-pole band-pass (RBJ, constant peak gain).
    w = TAU * hz / RATE
    alpha = math.sin(w) / (2 * q)
    a0 = 1 + alpha
    b0, a1, a2 = alpha / a0, -2 * math.cos(w) / a0, (1 - alpha) / a0
    x1 = x2 = y1 = y2 = 0.0

    def step(x):
        nonlocal x1, x2, y1, y2
        y = b0 * x - b0 * x2 - a1 * y1 - a2 * y2
        x1, x2, y1, y2 = x, x1, y, y1
        return y
    return step


def ball_catch(rng):
    # P2537: a ball into a glove: a leather slap (a mid band of noise), a short low thump and a faint bright tick.
    band, slap = resonator(950, 1.8), resonator(2300, 2.5)
    for i in range(round(0.26 * RATE)):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        hit = band(noise) * 2.2 * math.exp(-t * 90) + slap(noise) * 0.9 * math.exp(-t * 260)
        thump = math.sin(TAU * (150 * t + 0.6 * (1 - math.exp(-t * 80)))) * 0.8 * math.exp(-t * 34)
        tick = math.sin(TAU * 2650 * t) * 0.12 * math.exp(-t * 45)
        yield math.tanh(1.3 * (hit + thump + tick))


def stick_grab(rng):
    # P2538: a wooden knock as the stick is caught, then a soft rising shimmer.
    knock_lo, knock_hi = resonator(620, 6), resonator(1480, 7)
    for i in range(round(0.5 * RATE)):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        click = noise * math.exp(-t * 1800)
        knock = (knock_lo(click) * 3.2 + knock_hi(click) * 2.0) * math.exp(-t * 18)
        rise = min(1, t / 0.05) * math.exp(-max(0, t - 0.08) * 7)
        shimmer = sum(math.sin(TAU * f * (t + 0.9 * t * t)) for f in (880, 1320, 1760)) * 0.07 * rise
        yield math.tanh(1.2 * (knock + shimmer))


def ball_fire(rng):
    # P2563: a parried ball catching fire: a breathy whoomp (low noise bands, a fast swell and a slower fade) and crackles.
    lo, mid = resonator(170, 1.1), resonator(520, 0.9)
    cracks = sorted(rng.uniform(0.04, 0.45) for _ in range(9))
    for i in range(round(0.6 * RATE)):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        env = min(1, t / 0.035) * math.exp(-t * 5.5)
        whoomp = (lo(noise) * 1.7 + mid(noise) * 0.7 * math.exp(-t * 9)) * env
        crackle = sum(noise * 0.8 * math.exp(-(t - c) * 1100) for c in cracks if c <= t < c + 0.006)
        yield math.tanh(1.4 * (whoomp + crackle))


def dizzy_ring(rng):
    # P2901: ears ringing after a hit (dizzy, 3 s): two close high tones beating slowly, a fainter one above; in fast, long out.
    for i in range(round(LENGTH * RATE)):
        t = i / RATE
        env = min(1, t / 0.03) * (0.25 * math.exp(-t * 6) + 0.75 * math.exp(-t * 0.95)) * min(1, (LENGTH - t) / 0.5)
        yield env * (math.sin(TAU * 3730 * t) + 0.55 * math.sin(TAU * 3733.1 * t + 1) + 0.18 * math.sin(TAU * 5210 * t))


def render(path, generator, level):
    samples = list(generator(random.Random(2533)))
    scale = level * 32767 / max(map(abs, samples))
    pcm = [round(s * scale * min(1, i / 8, (len(samples) - 1 - i) / 380)) for i, s in enumerate(samples)]
    with path.open('xb') as stream, wave.open(stream, 'wb') as out:
        out.setparams((1, 2, RATE, len(pcm), 'NONE', 'not compressed'))
        out.writeframes(struct.pack(f'<{len(pcm)}h', *pcm))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=Path)
    folder = parser.parse_args().out
    folder.mkdir(parents=True, exist_ok=True)
    for name, gen, level in (('dizzy_birds.wav', dizzy_birds, .8), ('ball_catch.wav', ball_catch, .85),
                             ('stick_grab.wav', stick_grab, .8), ('ball_fire.wav', ball_fire, .8),
                             ('dizzy_ring.wav', dizzy_ring, .7)):
        if not (folder / name).exists():
            render(folder / name, gen, level)
