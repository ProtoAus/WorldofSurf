#!/usr/bin/env python3
"""Grade scores status after exec test/p2395activity.cfg on a loaded map.

Pass --menu for the title menu arm in the same log: ui_cursor on each
history view, ui_board_test after each transition, click the enabled Demo
and replay status on the destination. Use an isolated synthetic lobby only.
"""
import argparse
import re
from pathlib import Path


def ordered(rows, expected):
    it = iter(rows)
    for row in expected:
        if row not in it:
            raise AssertionError(f'missing or out of order: {row} in {rows}')


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('log', type=Path)
    p.add_argument('--menu', action='store_true')
    args = p.parse_args()
    text = args.log.read_text(errors='replace')
    if 'P2395 SCORES END' not in text or 'ui_hover: no control' in text:
        raise AssertionError('missing run or click target')
    if args.menu:
        ordered(re.findall(r'open: \S+ tab (\w+) style (\w+), ok ', text),
                [('ranked', 'segmented'), ('momentum', 'clean'), ('ranked', 'tas'),
                 ('ksf', 'clean'), ('ksf', 'hsw'), ('ranked', 'clean')])
        for target in ('recent_0who', 'recent_0play', 'recent_1demo', 'pf_recent1',
                       'pf_recent2', 'recent_scope1', 'cs_race0', 'cs_sort0'):
            if f'[{target}]' not in text:
                raise AssertionError('missing menu control ' + target)
        if not re.search(r'replay: data/online/\S+\.rec +\S+ +\d+:\d+\.\d+ +\d+ samples', text):
            raise AssertionError('no recording opened')
        print('PASS: menu controls, game changes and playback')
    # The style and tier are separate lines within one status report.
    runs = []
    reports = re.split(r'style (\w+) +direction \d+', text.partition('P2395 SCORES END')[0])
    for style, report in zip(reports[1::2], reports[2::2]):
        tier = re.search(r'list \d+ +tier (\w+) +holds', report)
        if tier:
            runs.append((style, tier[1]))
    ordered(runs, [('segmented', 'ranked'), ('clean', 'momentum'), ('tas', 'community'),
                   ('clean', 'ksf'), ('hsw', 'ksf'), ('clean', 'ranked')])
    print('PASS: WOS Segmented -> Momentum, WOS TAS -> CS:S, CS:S HSW -> WOS')


if __name__ == '__main__':
    main()
