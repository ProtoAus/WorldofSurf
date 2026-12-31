"""Synthesize the original melee cues. No game samples or third-party DSP.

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


def resonator(hz, q):
    # Two-pole band-pass (RBJ, constant peak gain): a struck body's ringing band.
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


def room(dry, taps, combs, feedback, mix, damp):
    # Early reflections plus a diffuse tail (Schroeder combs at unrelated
    # delays, so no single echo repeats as a flutter): the space a hit rings in.
    lp, soft = [], 0.0
    for x in dry:
        soft += damp * (x - soft)
        lp.append(soft)
    out = list(dry)
    for ms, gain in taps:
        d = round(ms * RATE / 1000)
        for i in range(d, len(out)):
            out[i] += gain * lp[i - d]
    for ms in combs:
        d, y, low = round(ms * RATE / 1000), [0.0] * len(dry), 0.0
        for i in range(d, len(dry)):
            low += 0.5 * (y[i - d] - low)
            y[i] = lp[i - d] + feedback * low
            out[i] += mix / len(combs) * y[i]
    return out


def crack_wood(rng):
    # P2485/P2488 stick and lance: a dry split-grain crack over a short hollow
    # knock and a chesty thump; wood damps its modes within tens of ms.
    n = round(0.46 * RATE)
    band, split = resonator(2300, 1.1), resonator(3900, 1.6)
    modes = [(190, .50, .050), (520, .42, .034), (930, .36, .024), (1460, .30, .017), (2380, .18, .011)]
    dry = []
    for i in range(n):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        click = noise * math.exp(-t * 2600)
        crack = band(noise) * (2.6 * math.exp(-t * 95) + 1.5 * math.exp(-abs(t - .0045) * 900))
        snap = split(noise) * 1.2 * math.exp(-abs(t - .0075) * 700)
        thump = math.sin(TAU * (88 * t + 1.25 * (1 - math.exp(-t * 55)))) * 0.9 * math.exp(-t * 26)
        knock = sum(a * math.sin(TAU * hz * t + k) * math.exp(-t / d) for k, (hz, a, d) in enumerate(modes))
        dry.append(click + crack + snap + thump + knock * min(1, t * 900))
    wet = room(dry, [(9, .2), (16, .15), (27, .1)], (23.3, 29.1, 33.7, 39.9), .5, .3, .35)
    return [math.tanh(1.35 * x) for x in wet]


def crack_pop(rng, boom=0.85, crackle=0.55, wood=0.35, taps=((7, .3), (13, .24), (21, .18), (34, .12)),
              combs=(19.7, 26.3, 31.1, 37.9), feedback=.55, mix=.36):
    # P2492 stick: a firecracker's report. An N-wave (a sharp overpressure falling through an
    # underpressure in ~1 ms) on a 4 ms bright burst, the casing's crackle over the next 15 ms,
    # a short low boom, a trace of wood, and a quick hard echo off the room.
    n = round(0.42 * RATE)
    hiss, knock = resonator(5200, 0.7), resonator(1850, 2.2)
    pops = sorted(rng.uniform(.002, .017) for _ in range(9))
    dry = []
    for i in range(n):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        nwave = 0.0
        if t < .0012:
            nwave = 3.2 * (1 - 2 * t / .0012) * (1 - math.exp(-t * 9000))
        burst = hiss(noise) * 3.0 * math.exp(-t * 260)
        crack = sum(rng.uniform(.5, 1) * math.exp(-abs(t - p) * 4200) for p in pops) * noise * crackle * 2.2
        thump = math.sin(TAU * (64 * t + 0.9 * (1 - math.exp(-t * 90)))) * boom * math.exp(-t * 38)
        tone = knock(noise) * wood * 2.4 * math.exp(-t * 140)
        dry.append(nwave + burst + crack + thump + tone)
    wet = room(dry, taps, combs, feedback, mix, .45)
    return [math.tanh(1.6 * x) for x in wet]


def crack_stick(rng):
    return crack_pop(rng)


def crack_bat(rng):
    # P2488 bat: the hard crack of the barrel meeting the ball, then the ting of
    # a hollow metal tube (inharmonic modes, detuned pairs beat as it rings out).
    n = round(1.05 * RATE)
    band, split = resonator(3100, 0.9), resonator(5200, 1.4)
    ring = [(1240, .26, .20), (1251, .20, .23), (2905, .52, .36), (2921, .26, .31),
            (4870, .30, .17), (4893, .12, .15), (7240, .12, .07)]
    dry = []
    for i in range(n):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        click = 1.2 * noise * math.exp(-t * 3200)
        crack = band(noise) * (3.0 * math.exp(-t * 120) + 1.4 * math.exp(-abs(t - .003) * 1100))
        snap = split(noise) * 0.9 * math.exp(-t * 260)
        thump = math.sin(TAU * (96 * t + 1.6 * (1 - math.exp(-t * 70)))) * 0.75 * math.exp(-t * 34)
        ting = sum(a * math.sin(TAU * hz * t + k) * math.exp(-t / d) for k, (hz, a, d) in enumerate(ring))
        dry.append(click + crack + snap + thump + 0.55 * ting * min(1, t * 700))
    wet = room(dry, [(13, .18), (23, .14), (37, .1)], (31.1, 37.3, 41.9, 47.3), .62, .34, .28)
    return [math.tanh(1.2 * x) for x in wet]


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
    render(folder / 'crack_wood.wav', crack_wood, .93)
    render(folder / 'crack_bat.wav', crack_bat, .93)
    render(folder / 'crack_stick.wav', crack_stick, .95)
