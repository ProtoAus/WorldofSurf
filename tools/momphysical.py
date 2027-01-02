#!/usr/bin/env python3
"""Produce a movement-only pm_stepsim chain from a local v2 Surf replay.

Use the physical button mask and raw eye-angle index, not the recorded wish vector.
This is an estimate, never evidence of the exact command and not a playable recording.
See momsurf.md for an end-to-end comparison and the limitations of this model.
"""
import argparse
import math
from pathlib import Path
import struct
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import momreplay  # noqa: E402

STEP = 360 / 65536


def f32(x):
    return struct.unpack('<f', struct.pack('<f', x))[0]


def wire_angle(degrees):
    word = math.trunc(f32(degrees) * (65536 / 360)) & 65535
    return (word if word < 32768 else word - 65536) * STEP


def eye_table():
    # Empirical double-quantization model. Do not change the general-purpose
    # replay decoder: the same 11 bits have a separate use in the viewer.
    scale = f32(f32(2048 / 360) * f32(.9999))
    boundaries = []
    for word in range(65536):
        index = min(2047, round(f32(word * STEP * scale)))
        if index == len(boundaries):
            boundaries.append(word)
    boundaries.append(65536)
    centers = []
    for low, stop in zip(boundaries, boundaries[1:]):
        high = stop - 1
        # Signed conversion truncates towards zero. The zero code spans both signs.
        if low == 0 or low > 32768:
            low -= 1
        if high < 32768:
            high += 1
        middle = (low + high) * STEP / 2
        centers.append(middle - 360 if middle >= 180 else middle)
    return tuple(centers)


CENTERS = eye_table()


def axis(keys, previous, value, positive, negative):
    if keys & positive and keys & negative:
        # When both first appear in one snapshot, there is no order evidence.
        added = keys & ~previous & (positive | negative)
        return int(bool(added & positive)) - int(bool(added & negative)) if added else value
    return int(bool(keys & positive)) - int(bool(keys & negative))


def commands(samples, mode='middle', *, cancel=False):
    """Rows are x y z vx vy vz flags keys raw_eye_code [optional extra fields]."""
    previous = forward = side = 0
    for sample in samples:
        keys, code = map(int, sample[7:9])
        if not 0 <= code < 2048:
            raise ValueError('expected unsigned 11-bit eye index')
        prior = 0 if cancel else previous
        forward = axis(keys, prior, forward, 8, 16)
        side = axis(keys, prior, side, 1024, 512)
        buttons = ((keys >> 1) & 3) | (4 if keys & ((1 << 17) | (1 << 18)) else 0)
        if mode == 'middle':
            angle = CENTERS[code]
        elif mode in ('legacy', 'uniform'):
            angle = code * 360 / (2047 if mode == 'legacy' else 2048)
            if angle >= 180:
                angle -= 360
        else:
            raise ValueError('expected middle, uniform or legacy')
        previous = keys
        yield 450 * forward, 450 * side, 0, buttons, 0, wire_angle(angle)


def chain(initial, inputs, *, grip=None):
    """Only the pre-step state of the first command crosses this boundary."""
    if not all(math.isfinite(x) and abs(x) < 1e6 for x in initial[:6]):
        raise ValueError('invalid initial state')
    old = int(initial[7])
    flags = int(initial[6])
    ground, duck = flags & 1, (flags >> 1) & 1
    if grip is None:
        grip = .25 if not ground and 0 < initial[5] + 6 <= 140 else 1
    seed = (*initial[:6], ground, duck, 0, 0, grip, (old >> 1) & 3)
    lines = []
    for tick, cmd in enumerate(inputs, 1):
        row = (tick, *(seed if tick == 1 else (0,) * 12), *cmd)
        lines.append(' '.join(format(value, '.12g') for value in row))
    if not lines:
        raise ValueError('no movement commands')
    return '\n'.join(lines) + '\n'


def timed_samples(replay):
    h = replay.header
    if (h['version'], h['game_mode'], h['track_type'], h['track_number']) != (2, 1, 0, 1):
        raise ValueError('requires a v2 main-track Surf recording')
    if not math.isclose(replay.tick_interval, .015, abs_tol=1e-8):
        raise ValueError('requires a 15 ms tick')
    span = momreplay.run_window(replay.events)
    if not span or not 0 < span[0] < span[1] < h['ticks']:
        raise ValueError('no complete run')
    lo, hi = span
    timer = replay._timer_ent()
    if timer is None:
        raise ValueError('timer missing')
    timer_field = replay.ent_dec[timer].index['m_state'], None
    idx = replay.ent_dec[replay.player_ent].index
    fields = [(idx[name], None) for name in ('m_vecOrigin', 'm_vecOrigin[2]', 'm_vecVelocity[0]',
              'm_vecVelocity[1]', 'm_vecVelocity[2]', 'm_fFlags', 'm_nPhysicalButtons', 'm_angEyeAngles[1]')]
    samples = []
    count = 0
    for tick, entities, _ in replay.frames():
        if tick != count:
            raise ValueError('nonconsecutive tick')
        count += 1
        if not lo - 1 <= tick < hi:
            continue
        if tick >= lo and entities[timer].get(timer_field) != 2:
            raise ValueError('timer interrupted')
        state = entities[replay.player_ent]
        xy, z, vx, vy, vz, flags, buttons, angle = (state.get(key, 0) for key in fields)
        # Read before conversion to signed degrees: a decoded 360 represents 2047, not zero.
        code = round(angle * 2047 / 360)
        samples.append((*(xy or (0, 0)), z, vx, vy, vz, flags, buttons, code))
    if count != h['ticks'] or len(samples) != hi - lo + 1:
        raise ValueError('incomplete replay')
    return samples


def window(samples, start, length, mode, *, cancel=False):
    end = start + length
    if not 0 <= start < end < len(samples):
        raise ValueError('outside timed window')
    # Carry the observed order of presses across the window boundary.
    moves = commands(samples[:end + 1], mode, cancel=cancel)
    return chain(samples[start], list(moves)[start + 1:])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('replay', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--start', type=int, default=0, help='offset from start of timed run')
    parser.add_argument('--length', type=int, default=67, help='number of commands (default: 67)')
    parser.add_argument('--angle', choices=['middle', 'legacy', 'uniform'], default='middle')
    parser.add_argument('--cancel', action='store_true', help='cancel opposing keys even if order is known')
    args = parser.parse_args()
    replay = momreplay.Replay(args.replay)
    samples = timed_samples(replay)
    rows = window(samples, args.start, args.length, args.angle, cancel=args.cancel)
    with args.output.open('x', encoding='ascii', newline='\n') as stream:
        stream.write(rows)
    print(f'{args.length} estimated commands; pm_stepsim requires chain mode and matching BSP/profile.')


if __name__ == '__main__':
    main()
