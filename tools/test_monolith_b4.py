"""Check a straight B4 launch from cfg/test/p2454monolith.cfg.

Pass a full-resolution run.rec prefix, not the save's sparse trail. --baseline
checks the pre-fix negative control; --ksf allows the recorded steering spread.
No files are modified. Positions alone must also reproduce the reference apex.
"""
import argparse
import math
from pathlib import Path
import re


def require(test, why):
    if not test:
        raise ValueError(why)


def check_launch(lines, *, baseline=False, ksf=False):
    require('map surf_monolith' in lines and 'track 4' in lines, 'not Monolith B4')
    require(any(s.startswith('foreign ksf ') for s in lines) == ksf, 'wrong replay family')
    rows = [list(map(float, s.split()[:7])) for s in lines if re.match(r'^-?\d+\.\d+ ', s)]
    starts = [i for i, (a, b) in enumerate(zip(rows, rows[1:]))
              if -10996.1 < a[1] <= -10992 and 15936 <= a[3] < 15938 and a[1]-b[1] > 20]
    require(len(starts) == 1, 'expected one grounded walk over the leading edge')
    i = starts[0]
    r = rows[i:i+45]
    require(len(r) == 45 and all(abs(b[0]-a[0]-0.015) < 0.0001 for a,b in zip(r,r[1:])),
            'need consecutive 15 ms samples through the apex')
    h = lambda n: math.hypot(r[n][4], r[n][5])
    rise = max(a[3] for a in r) - r[0][3]
    energy = r[7][3] - 15936 + (h(7)**2 + r[7][6]**2)/1600
    got = [r[0][1]-r[1][1], r[1][3]-r[0][3], r[1][1]-r[2][1], r[2][3]-r[1][3],
           h(2), r[2][6], h(7), r[7][6], rise, energy]
    target = ([21.942, 5.724, 23.552, 6.144, 1570.11, 403.59, 1662, 366.06, 125.13, 1851.88]
              if baseline else
              [23.435, 6.114, 25.033, 6.530, 1668.86, 429.36, 1662, 391.83, 140.06, 1867.10])
    tol = [0.025]*4 + [0.08, 0.08, 0.7 if ksf else 0.02, 0.08, 0.12, 2 if ksf else 1.2]
    names = 'dx1 dz1 dx2 dz2 H2 Vz2 H7 Vz7 rise energy'.split()
    detail = ' '.join(f'{name}={x:.3f}' for name,x in zip(names,got))
    require(all(abs(x-y) <= t for x,y,t in zip(got,target,tol)), 'launch mismatch: '+detail)
    for a,b in zip(r[4:], r[5:]):
        require(abs(b[6]-a[6]+12) < 0.02 and abs(b[3]-a[3]-0.015*(a[6]-6)) < 0.012,
                'non-ballistic after slope')
    return detail


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('replay', type=Path, nargs='+')
    family = parser.add_mutually_exclusive_group()
    family.add_argument('--baseline', action='store_true')
    family.add_argument('--ksf', action='store_true')
    args = parser.parse_args()
    for path in args.replay:
        print(check_launch(path.read_text(encoding='utf-8').splitlines(), baseline=args.baseline, ksf=args.ksf))
