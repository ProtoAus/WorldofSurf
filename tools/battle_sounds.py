"""Synthesize the original Battle Surf cues. No game samples or third-party DSP.

python3 tools/battle_sounds.py <output directory>  (writes new files only)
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
    render(folder / 'dizzy_birds.wav', dizzy_birds, .8)
