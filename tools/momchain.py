"""Compare one continuous, single-seed Surf window with a local standalone server.

Supply either a trusted v2 .mtv or matching surf-cmd-v1 / surf-state-v1 files.
No downloads, live game or network. See momsurf.md for assumptions and examples.
"""
import argparse
import csv
import json
import math
from pathlib import Path
import re
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import momphysical as physical
import momreplay
import momsurf


def number(token):
    if len(token) > 24 or not re.fullmatch(r'-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d{1,3})?', token):
        raise ValueError('invalid decimal')
    value = float(token)
    if not math.isfinite(value) or abs(value) > 1e6:
        raise ValueError('out of range')
    return physical.f32(value)


def read_tsv(path, role):
    if not path.is_file() or not 0 < path.stat().st_size <= 32_000_000:
        raise ValueError('invalid capture size')
    text = path.read_bytes().decode('ascii')
    if not text.endswith('\n') or '\r' in text:
        raise ValueError('expected ASCII with LF line endings')
    lines = text[:-1].split('\n')
    header = lines[0].split('\t')
    cmd = role == 'cmd'
    first = int(cmd)  # Commands start at 1, states include seed 0.
    if (not 2 <= len(lines) <= 100002 - first or len(header) != (11 if cmd else 3)
            or header[0] != f'surf-{role}-v1' or not re.fullmatch(r'surf_[a-z0-9_-]{1,58}', header[1])
            or not re.fullmatch('[a-f0-9]{64}', header[2])):
        raise ValueError('invalid capture header or count')
    rows = []
    for tick, line in enumerate(lines[1:], first):
        fields = line.split('\t')
        end = 6 if cmd else 7
        if (len(fields) != 9 or fields[0] != str(tick)
                or any(x not in ('0', '1') for x in fields[end:])):
            raise ValueError(f'invalid {role} tick {tick}')
        values = tuple(map(number, fields[1:end]))
        if cmd:
            if abs(values[0]) > 90 or abs(values[1]) > 360 or max(map(abs, values[2:])) > 32767:
                raise ValueError(f'invalid angle or axis at tick {tick}')
        elif max(map(abs, values[:3])) > 65536 or max(map(abs, values[3:])) > 100000:
            raise ValueError(f'invalid state at tick {tick}')
        rows.append(values + tuple(map(int, fields[end:])))
    return header, rows


def pair(cmd, state):
    header, moves = read_tsv(cmd, 'cmd')
    other, truth = read_tsv(state, 'state')
    if header[1:3] != other[1:] or len(truth) != len(moves) + 1:
        raise ValueError('unpaired captures')
    settings = tuple(map(number, header[3:]))
    if settings[:-1] != tuple(map(physical.f32, (.015, 800, 150, 5, 4, 75, 260))):
        raise ValueError('unexpected Surf profile')
    return header[1], header[2], settings[-1], moves, truth


def encode(moves, mode):
    for pitch, yaw, forward, side, up, jump, duck, walk in moves:
        if mode not in ('exact', 'view'):
            pitch, yaw = physical.wire_angle(pitch), physical.wire_angle(yaw)
        if mode not in ('exact', 'axes'):
            forward, side, up = int(forward), int(side), int(up)
        yield forward, side, up, jump + 2 * duck + 4 * walk, pitch, yaw


def pair_cases(moves, initial, probe):
    # A fresh segment: grip 1, no input history, no crouch transition in progress.
    seed = (*initial[:6], initial[6] + 2 * initial[7], 0)
    delayed = [(0,) * 8, *moves[:-1]]
    cases = {mode: physical.chain(seed, encode(commands, mode), grip=1)
             for mode, commands in [('wire', moves), ('delay', delayed)]}
    if probe:
        for mode in ('axes', 'view', 'exact'):
            cases[mode] = physical.chain(seed, encode(moves, mode), grip=1)
        cases['repeat'] = cases['exact']
        # In chain mode later state columns must be ignored, even if nonzero.
        lines = cases['exact'].splitlines()
        for i in range(1, len(lines)):
            fields = lines[i].split()
            lines[i] = ' '.join([fields[0], '0 0 15000 345 -265 450 1 1 0 0 .25 3', *fields[13:]])
        cases['poison'] = '\n'.join(lines) + '\n'
    return cases


def compare(folder, key, predicted, reference):
    if len(predicted) + 1 != len(reference):
        raise ValueError('state count mismatch')
    errors = []
    with (folder / f'{key}.csv').open('x', newline='') as f:
        writer = csv.writer(f)
        writer.writerow(['tick', 'position', 'velocity', 'ground_mismatch', 'duck_mismatch', 'contact'])
        for i, row in predicted.items():
            state = reference[i]
            pos = math.dist(row['o'], state[:3])
            vel = math.dist(row['v'], state[3:6])
            if not math.isfinite(pos + vel):
                raise ValueError(f'non-finite error at tick {i}')
            values = pos, vel, int(row['ground'] != state[6]), int(row['ducked'] != state[7])
            errors.append(values)
            writer.writerow([i, *values, row['contact']])
    return dict(ticks=len(errors), endpoint=errors[-1][0], peak_position=max(e[0] for e in errors),
                peak_velocity=max(e[1] for e in errors), ground=sum(e[2] for e in errors),
                duck=sum(e[3] for e in errors))


def simulate(folder, server, install, name, cases, cap, paired=()):
    folder.mkdir(mode=0o700)
    for key, text in cases.items():
        (folder / f'{key}.in.txt').write_text(text, encoding='ascii', newline='\n')
    momsurf.simulate(server, install, name, folder, cases, chain=True, paired=paired)
    return {key: momsurf.results(folder, key, name, text.count('\n'), cap) for key, text in cases.items()}


def run(args):
    install, server, out = args.install.resolve(), args.server.resolve(), args.out.resolve()
    files = {'server': server, **{k: install / k for k in momsurf.FILES}}
    if args.probe:
        files['probe'] = args.probe.resolve()
    if args.mtv:
        files['replay'] = args.mtv
    else:
        files.update(commands=args.commands, states=args.states)
    hashes = {k: momsurf.digest(p) for k, p in files.items()}
    if args.mtv:
        replay = momreplay.Replay(args.mtv)
        name = momsurf.check_demo(replay.header)
        bsp = replay.header['map_sha1'].lower()
        algorithm = 'sha1'
        samples = physical.timed_samples(replay)
        start, count = args.start, args.length
        cases = {mode: physical.window(samples, start, count, mode) for mode in ('legacy', 'uniform', 'middle')}
        cases['cancel'] = physical.window(samples, start, count, 'middle', cancel=True)
        truth = [(*s[:6], int(s[6]) & 1, (int(s[6]) >> 1) & 1) for s in samples[start:start + count + 1]]
    else:
        name, bsp, velocity_limit, moves, truth = pair(args.commands, args.states)
        algorithm = 'sha256'
        cases = pair_cases(moves, truth[0], False)
    path = install / 'ftesurf/maps' / (name + '.bsp')
    rules = momsurf.map_rules(install, name, True)
    if momsurf.digest(path, algorithm) != bsp or (not args.mtv and rules['maxvel'] != velocity_limit):
        raise ValueError('map content or velocity limit differs')
    out.mkdir(mode=0o700)
    results = simulate(out / 'stock', server, install, name, cases, rules['maxvel'])
    if args.probe:
        inputs = pair_cases(moves, truth[0], True)
        paired = ('view', 'axes', 'exact', 'repeat', 'poison')
        extra = simulate(out / 'probe', files['probe'], install, name, inputs, rules['maxvel'], paired)
        if any(extra[key] != results[key] for key in cases):
            raise ValueError('probe control disagrees with stock server')
        if not extra['exact'] == extra['repeat'] == extra['poison']:
            raise ValueError('probe is nondeterministic or used a later state')
        results.update({k: extra[k] for k in ('view', 'axes', 'exact')})
    if (hashes != {k: momsurf.digest(p) for k, p in files.items()} or momsurf.digest(path, algorithm) != bsp
            or momsurf.map_rules(install, name, True) != rules):
        raise ValueError('inputs changed during comparison')
    scores = {k: compare(out, k, rows, truth) for k, rows in results.items()}
    summary = dict(files=hashes, map=name, bsp={algorithm: bsp}, rules=rules,
                   source='estimated' if args.mtv else 'paired', start=args.start, results=scores)
    (out / 'summary.json').write_text(json.dumps(summary, indent=2, allow_nan=False) + '\n')
    print(json.dumps(scores, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--install', type=Path, required=True)
    parser.add_argument('--server', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument('--mtv', type=Path)
    source.add_argument('--commands', type=Path)
    parser.add_argument('--states', type=Path, help='matching state TSV for --commands')
    parser.add_argument('--probe', type=Path, help='optional paired input test server, never a client')
    parser.add_argument('--start', type=int, help='offset from start of timed run, MTV only')
    parser.add_argument('--length', type=int, help='number of commands, MTV only (default 67)')
    args = parser.parse_args()
    if args.mtv:
        if args.states or args.probe:
            parser.error('--states and --probe require --commands')
        args.start = 0 if args.start is None else args.start
        args.length = 67 if args.length is None else args.length
    elif not args.states or args.start is not None or args.length is not None:
        parser.error('--commands requires --states and a complete segment, not --start/--length')
    run(args)


if __name__ == '__main__':
    main()
