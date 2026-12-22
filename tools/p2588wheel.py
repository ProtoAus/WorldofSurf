"""Check a fresh rendered +exec cfg/test/p2588-wheel.cfg console log (both map fixtures required)."""
import re
import sys
from pathlib import Path


def check(log):
    text = re.sub(r'\x1b\[[0-9;]*m', '', log)
    markers = re.findall(r'^WHEEL_(\w+)', text, re.M)
    expected = 'CONTROL CENTRE CANCEL STAGE BONUS FIRST MAIN MAPCHANGE REPAGE PAGES PANEL DONE'.split()
    if markers != expected:
        raise ValueError('incomplete fixture: ' + str(markers))
    error = re.search(r'Unknown command.*|runaway loop.*|program error.*', text, re.I)
    if error:
        raise ValueError(error.group())
    if '"b" = "+stagewheel"' not in text or ';B|Stages;' not in text:
        raise ValueError('default bind or hint missing')
    # The server may print viewpos after the next echo. Check the entire ordered sequence.
    targets = re.findall(r'^![sbm] -- ([^(\n]+?) \(', text, re.M)
    if targets != ['stage 3', 'stage 2', 'bonus 1', 'stage 1', 'start of the map', 'stage 15']:
        raise ValueError('unexpected warps: ' + str(targets))
    positions = [tuple(map(float, row.split()[:3])) for row in re.findall(r'^setpos (.*)', text, re.M)]
    if (len(positions) != 10 or positions[:3] != [positions[0]] * 3 or positions[5] != positions[6]
            or positions[8] != positions[9] or len(set(positions)) != 6):
        raise ValueError('wrong landings or cancellation: ' + str(positions))
    if re.findall(r'spectate look: took (\d)', text) != ['0'] + ['1'] * 9 + ['0']:
        raise ValueError('unexpected mouse capture')
    for scan in (27, 515, 516):
        if f'vote key: scan {scan} down 1 took 1' not in text:
            raise ValueError(f'missed key {scan}')
    print('PASS: stage and bonus wheel, Main vs Stage 1, cancel, pages, panel exclusion')


if __name__ == '__main__':
    check(Path(sys.argv[1]).read_text(errors='replace'))
