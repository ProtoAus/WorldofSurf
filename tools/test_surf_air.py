"""P2676: check actual Surf input strength, posture edges and friction timing.

Run on an isolated install in an empty scratch gamedir with surf_fruits mounted:
  python tools/test_surf_air.py make ftesurf/momstep
  map surf_fruits
  pm_stepsim momstep/air.txt momstep/old.txt mover 18
  pm_stepsim momstep/air.txt momstep/live.txt
  python tools/test_surf_air.py check ftesurf/momstep

The chosen box must be in empty air. A contact, wrong mode, skipped row or
unsupported version is not a comparison. No player recordings required.
"""
import argparse
import math
from pathlib import Path

import momstep


# Initial duck, held now, incoming friction, vertical speed. The two states at
# -2 have the same velocity and different friction deliberately. Recomputing
# from current vz instead of carrying the preceding tick's value conflates them.
CASES = [(0, 0, 1, 139.5), (1, 0, 1, 139.5), (0, 1, 1, 139.5),
         (1, 1, 1, 139.5), (1, 1, .25, -2), (1, 1, 1, -2), (1, 1, .25, 139.5)]


def make(directory):
    directory.mkdir(parents=True, exist_ok=True)
    with (directory / 'air.txt').open('x') as f:
        for i, (duck, held, friction, vz) in enumerate(CASES, 1):
            print(i, 897.9245, -6075.2178, 1039.0516, -350, 0, vz, 0, duck,
                  0, 0, friction, 2 * duck, 400, 0, 0, 2 * held, 0, 0, file=f)


def check(directory):
    for name, version in [('old', 18), ('live', 24)]:
        path = directory / (name + '.txt')
        header, rows = momstep.read_out(path)
        if (f'map surf_fruits mode 1 src {version} profile 0 ' not in header or
                ' airacc 150 ' not in header or ' tic 0.015 ' not in header or
                ' maxspd 260 ' not in header or list(rows) != list(range(1, len(CASES)+1)) or
                len(path.read_text().splitlines()) != len(CASES)+1):
            raise ValueError(f'wrong settings or incomplete {path}: {header}')
        for i, (duck, held, friction, vz) in enumerate(CASES, 1):
            row = rows[i]
            if (row['ticks'] != 1 or row['contact'] or row['ground'] or row['ducked'] != held):
                raise ValueError(f'{name} case {i}: not the expected single air tick: {row}')
            # A hull change recategorizes at current height, even on mover 24.
            if version == 18 or duck != held:
                friction = .25 if 0 < vz <= 140 else 1
            wish = 88.4 if version == 24 and (duck or held) else 260
            vx = min(30, -350 + 150 * .015 * friction * wish)
            if math.dist(row['v'], (vx, 0, vz - 12)) > .001:
                raise ValueError(f'{name} case {i}: expected vx={vx}, got {row["v"]}')
    print(f'PASS: {len(CASES)} air cases on both mover 18 and live Surf 24')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['make', 'check'])
    parser.add_argument('directory', type=Path)
    args = parser.parse_args()
    (make if args.action == 'make' else check)(args.directory)
