"""Synthesize the two original melee cues. No game samples or third-party DSP.

python3 tools/stick_sounds.py <output directory>  (writes new files only)
"""
import argparse
import math
import random
import struct
import wave
from pathlib import Path

RATE = 22050
TAU = 2 * math.pi


def swing(rng):
    # A moving band of air and a short descending whistle. The crest is
    # near the beginning of the drive, not the button press.
    low = high = phase = 0.0
    for i in range(round(0.38 * RATE)):
        t = i / RATE
        peak = math.exp(-((t - 0.165) / (0.078 if t < 0.165 else 0.107)) ** 2)
        noise = rng.uniform(-1, 1)
        low += 0.052 * (noise - low)
        high += (0.13 + 0.29 * peak) * (noise - high)
        phase += TAU * (520 - 830 * t) / RATE
        yield peak * (high - low + 0.26 * low + 0.058 * math.sin(phase))


def homerun(rng):
    # Three layers: a fast split-grain snap, a chesty barrel thump and
    # inharmonic metal modes. Detune the upper pair for a beating tail.
    modes = [(442, .50, .08), (936, .43, .32), (1572, .16, .23),
             (1580, .14, .20), (2711, .25, .095), (4280, .13, .052)]
    low = 0.0
    for i in range(round(1.08 * RATE)):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        low += 0.35 * (noise - low)
        crack = (noise - 0.64 * low) * (1.1 * math.exp(-t * 57) + 0.46 * math.exp(-abs(t - .009) * 330))
        thud = math.sin(TAU * (101 * t + 2.9 * (1 - math.exp(-t * 62)))) * math.exp(-t * 20)
        ring = sum(amp * math.sin(TAU * hz * t) * math.exp(-t / decay) for hz, amp, decay in modes)
        yield math.tanh(0.86 * (crack + thud + ring * min(1, t * 240)))


def render(path, generator, level):
    samples = list(generator(random.Random(8307)))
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
    render(folder / 'swing.wav', swing, .87)
    render(folder / 'homerun.wav', homerun, .92)
