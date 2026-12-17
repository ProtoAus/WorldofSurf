"""Demo controls and recorded yaw: generate fixtures in an EMPTY private folder.

python tools/p2441_replay.py make <empty-dir>
Copy the three files into a scratch gamedir with surf_kitsune. Run the client
with +exec p2441.cfg, then: python tools/p2441_replay.py check <gamedir>
Inspect the three screenshots too (test data only; no real run needed).
"""
import argparse
from pathlib import Path
import re


def recording(ksf):
    rows = ['FTESURF-REC 5', 'map surf_kitsune', 'track 0', 'startseg 0', 'leg 0',
            'owner Very long name for a replay, still not allowed to cover the buttons',
            'tickrate 0.015', 'movetickrate 0.015', 'clock sampled']
    if ksf:
        rows += ['foreign ksf fixture', 'mapbuild unknown', 'ksfdemo 3 0 649 FW', 'moves buttons 1']
    rows += ['begin']
    yaw = 20
    for i in range(650):
        if i < 180:
            rate, keys = 140, 64
        elif i < 310:
            rate, keys = -210, 128
        elif i < 400:
            rate, keys = 0, 64
        elif i < 500:
            rate, keys = 30 + i * 57 % 250, 64
        elif i < 550:
            rate, keys = 90, 192
        else:
            rate, keys = 75, 0
        if ksf:
            rows.append(f'ksfbuttons {i} {keys * 2}')
        else:
            keys = 0
        # Cross the yaw seam, with a seven-degree mouse correction every seventh tick.
        yaw = (yaw + rate * .015 + (7 if i % 7 == 2 and i < 310 else 0) + 180) % 360 - 180
        rows.append(f'{i*.015:.4f} 0 {-1280+i*.8:.3f} 80 0 53.33 0 0 {yaw:.1f} 1 {keys} 0 0 0 0 0 1')
    return '\n'.join(rows + ['end 649 650 0 0', ''])


CFG = '''cfg_save_auto 0
log_enable 1
log_dir logs
log_name p2441
con_notifytime 0
cl_idlefps 0
cl_maxfps 100
hud_watch_scale 1
hud_watch_skipidle 0
spec_dist 110
sensitivity 1
m_yaw 0.022
m_pitch 0.022
waitms 600
map surf_kitsune
waitmap 30
waitms 1500
menu_restart
ui_close
waitms 500
replay p2441_ksf.rec
waitms 500
replay pause
replay seek 0.75
wait 4
replay status
screenshot p2441_first.png
vote key 32 1
vote key 32 1
vote key 32 0
wait 4
replay status
screenshot p2441_third.png
vote key 513 1
spectate look 120 -10
wait 4
replay status
vote key 513 0
vote key 32 1
vote key 32 0
wait 4
replay status
+moveleft
waitms 350
-moveleft
wait 4
replay status
vote key 32 1
vote key 32 0
replay speed 4
replay seek 3.9
wait 4
replay status
hud_watch_scale 4
wait 4
screenshot p2441_scaled.png
hud_watch_scale 1
replay seek 5.25
wait 4
replay status
replay seek 6.25
wait 4
replay status
replay seek 7.75
wait 4
replay status
replay seek 9
wait 4
replay status
replay seek 0.75
replay speed 1
wait 4
replay status
vote key 13 1
vote key 13 0
vote key 32 1
vote key 32 0
waitms 350
replay status
replay p2441_blind.rec
replay pause
replay seek 0.75
wait 4
replay status
replay seek 6.25
wait 4
replay status
replay stop
echo P2441-DONE
quit
'''


def check(gd):
    log = (gd / 'logs/p2441.log').read_text(errors='replace')
    assert log.count('P2441-DONE') == 1
    assert not any(s in log for s in ('QC VM error', 'Unknown command', 'Cannot call', 'stack overflow', 'Host_Error'))
    cams = re.findall(r'  camera (.*?)  eye (.*?)  aim (.*?)  look (\d)  turn estimate: *(.*)$', log, re.M)
    clocks = re.findall(r'  t ([-.\d]+)  span .*?  rate ([.\d]+)  paused (\d)', log)
    assert len(cams) == len(clocks) == 14, (cams, clocks)
    first, third, free = 'First person', 'Third person', 'Noclip'
    assert [c[0] for c in cams] == [first, third, third, free, free] + [first]*6 + [third, first, first]
    assert all(float(t) == .75 and p == '1' for t, r, p in clocks[:5]), clocks
    assert cams[0][1] != cams[1][1] and cams[1][2] != cams[2][2] and cams[2][3] == '1', cams
    assert cams[3][3] == '0' and cams[3][1] != cams[4][1], cams
    assert clocks[5][1] == '4.00' and cams[5][4] == 'Bind R ~210 deg/s', cams
    assert all(c[4] == 'Bind L ~140 deg/s' for c in cams[:5] + cams[10:11]), cams
    assert all(not c[4] for c in cams[6:10]), cams  # stationary, irregular, opposed, mouse-only
    assert clocks[11][2] == '0' and float(clocks[11][0]) > .75, clocks
    assert cams[12][4] == 'Steady L ~140 deg/s' and not cams[13][4], cams
    print('PASS: 14 replay probes, camera cycle, orbit, free flight, pause, seek and turn labels')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=('make', 'check'))
    parser.add_argument('directory', type=Path)
    args = parser.parse_args()
    if args.mode == 'check':
        check(args.directory)
    else:
        args.directory.mkdir(exist_ok=True)
        if any(args.directory.iterdir()):
            parser.error('make requires an empty scratch directory')
        for name, text in [('p2441.cfg', CFG), ('p2441_ksf.rec', recording(True)), ('p2441_blind.rec', recording(False))]:
            (args.directory / name).write_text(text)
