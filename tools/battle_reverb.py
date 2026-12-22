"""Bigger Battle Surf hits (Lex 23 Dec: "reverb on the hit, baseball and hitting other player, make it sound bigger").

python3 tools/battle_reverb.py [--src ftesurf/sound/ragman] [--out DIR]

Reads the shipped hit sounds and writes <name>_big.wav beside them: the dry hit with a little more low end, plus a
stadium-sized tail (pre-delay, early reflections, Freeverb-style damped combs into allpasses). Mono, the source's rate,
16-bit. cl_weapon.qc Stick_BigFile plays these when the install has them and falls back to the dry sound with a few
echoes when it does not (a lobby's csprogs ahead of the client release).
"""
import argparse
import wave
from pathlib import Path

import numpy as np

NAMES = ['crack_bat', 'crack_wood', 'crack_stick', 'homerun', 'impact2', 'ball_fire']
TAIL = 1.6          # seconds added after the dry sound
WET = 0.2           # tail level against the dry hit
PREDELAY = 0.028


def read(path):
    with wave.open(str(path)) as w:
        assert w.getnchannels() == 1 and w.getsampwidth() == 2, path
        rate = w.getframerate()
        x = np.frombuffer(w.readframes(w.getnframes()), dtype='<i2').astype(np.float64) / 32768
    return x, rate


def comb(x, delay, feedback, damp):
    y = np.zeros_like(x)
    buf = np.zeros(delay)
    low = 0.0
    j = 0
    for i in range(len(x)):
        out = buf[j]
        low = out * (1 - damp) + low * damp
        buf[j] = x[i] + low * feedback
        y[i] = out
        j = (j + 1) % delay
    return y


def allpass(x, delay, g=0.5):
    y = np.zeros_like(x)
    buf = np.zeros(delay)
    j = 0
    for i in range(len(x)):
        b = buf[j]
        y[i] = -x[i] + b
        buf[j] = x[i] + b * g
        j = (j + 1) % delay
    return y


def big(x, rate):
    n = len(x) + int(TAIL * rate)
    dry = np.zeros(n)
    dry[:len(x)] = x
    # a little more body: a one-pole low band added back
    low = np.zeros(n)
    a = 1 - np.exp(-2 * np.pi * 180 / rate)
    acc = 0.0
    for i in range(n):
        acc += a * (dry[i] - acc)
        low[i] = acc
    dry = dry + 0.25 * low
    k = rate / 44100
    pre = np.zeros(n)
    d = int(PREDELAY * rate)
    pre[d:] = dry[:n - d]
    early = np.zeros(n)
    for t, g in ((0.011, .5), (0.019, .36), (0.031, .28), (0.047, .2)):
        s = int(t * rate)
        early[s:] += pre[:n - s] * g
    tail = sum(comb(pre, max(1, int(c * k)), 0.86, 0.32) for c in (1557, 1617, 1491, 1422, 1277, 1356)) / 6
    for ap in (556, 441, 341, 225):
        tail = allpass(tail, max(1, int(ap * k)))
    y = dry + WET * (0.6 * early + tail * 1.3)
    y *= np.concatenate([np.ones(n - int(0.25 * rate)), np.linspace(1, 0, int(0.25 * rate))])     # no click at the end
    return 0.97 * np.tanh(y / 0.97)     # a soft limit keeps the crack's level (scaling it all down lost the punch)


def main():
    ap = argparse.ArgumentParser()
    root = Path(__file__).resolve().parents[1]
    ap.add_argument('--src', type=Path, default=root / 'ftesurf/sound/ragman')
    ap.add_argument('--out', type=Path)
    args = ap.parse_args()
    out = args.out or args.src
    out.mkdir(parents=True, exist_ok=True)
    for name in NAMES:
        x, rate = read(args.src / f'{name}.wav')
        y = big(x, rate)
        with wave.open(str(out / f'{name}_big.wav'), 'wb') as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(rate)
            w.writeframes((np.clip(y, -1, 1) * 32767).astype('<i2').tobytes())
        print(f'{name}_big.wav {len(y) / rate:.2f} s')


if __name__ == '__main__':
    main()
