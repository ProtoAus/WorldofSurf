#!/usr/bin/env python3
"""Check a release server/client exercise; do not ship or download the three BSPs.

Pass a directory of <arm>-sv.log and <arm>-cl.log socket runs. For each map
enter !trick from normal movement, stand for one second, then hold Forward for
five seconds. On xmas also enter !fish, stand, run forward through the booster,
!r, then setpos away and !trick off. The dune control gets !trick too.
"""
import argparse
import re
from pathlib import Path


DRILLS = {
    'xmas': ('surf_trick_xmasjungle_b16_v4', 'Rooftop Launch',
             ['SE Rooftops', 'SE Rooftops Booster']),
    'appreciation': ('surf_trick_appreciation_b09', 'Double Drop',
                     ['Spawn Top Floor', 'Spawn Front Ramp', 'Spawn Middle Floor',
                      'Spawn Bottom Ramp', 'Spawn Bottom Floor']),
    'compact': ('surf_trick_compact_b04', 'Thread the Towers',
                ['Spawn Platform', 'Under Stage 8 Ramp 1', 'Stage 1 Ramp 1', 'Between Spawn Towers']),
}


def require(ok, what):
    if not ok:
        raise ValueError(what)


def check(folder, arm):
    def read(side):
        path = folder / f'{arm}-{side}.log'
        text = re.sub(r'\x1b\[[0-9;]*m', '', path.read_text(errors='replace'))
        require(not re.search('QC error|PR_RunError|Sys_Error|segmentation fault|Host_Error', text, re.I), path)
        return text
    sv, cl = read('sv'), read('cl')
    require('Server spawned.' in sv, 'server did not spawn')
    if arm == 'dune':
        require('60 on surf_dune' in sv and 'Trick Surf:' not in sv, 'normal zones')
        require(': !trick\n' in cl and 'Trick Surf |' not in cl, 'normal chat')
        return
    name, title, steps = DRILLS[arm]
    n = len(steps)
    require(f'Trick Surf: ready on {name} (' in sv and f'0 on {name} ' in sv, name)
    require('welcome to World of Surf -- on ' + name in cl, 'socket map')
    got = [s.partition('Trick Surf | ')[2] for s in cl.splitlines() if 'Trick Surf | ' + title in s]
    expected = [f'{title} practice: start on {steps[0]}']
    expected.extend(f'{title} {i}/{n}  Next: {s}' for i, s in enumerate(steps[1:], 1))
    expected.append(f'{title} practice complete! {n}/{n}.  !r to retry.')
    require(got == expected, (name, got, expected))
    if arm == 'xmas':
        rest = cl.partition(expected[-1])[2]
        for msg in ('Fish 1/19  Next: SE Rooftops Booster', 'Fish 2/19  Next: S Upper Ground',
                    'Fish 1/19  Next: SE Rooftops Booster', 'Attempt interrupted.', 'Free surf.'):
            _, found, rest = rest.partition('Trick Surf | ' + msg)
            require(found, msg)
        require(cl.count('Fish 1/19 ') == 2 and 'Fish practice complete!' not in cl, 'premature finish')


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('folder', type=Path)
    args = ap.parse_args()
    for arm in (*DRILLS, 'dune'):
        check(args.folder, arm)
        print(arm, 'OK')
