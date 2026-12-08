#!/usr/bin/env python3
"""Linux dedicated/client smoke for replay classification on a synthetic BSP.

Supply native binaries, a directory with all three compiled QC VMs, and a new
runtime directory under an owned task root. --baseline expects the old taint.
This checks local timing and saving, not leaderboard admission.
"""
import argparse
import json
import os
from pathlib import Path
import pty
import re
import shutil
import socket
import struct
import subprocess
import time

from p690brushfixture import bsp_bytes
from test_required_checkpoints import box, segment, zones

ROOT = Path(__file__).resolve().parents[1]

def course_bsp():
    base = bsp_bytes(0)
    lumps = [base[start:start+size] for start, size in struct.iter_unpack('<2i', base[4:124])]
    lumps[0] = (b'{ "classname" "worldspawn" }\n'
                b'{ "classname" "info_player_start" "origin" "-360 0 48" "angle" "0" }\n\0')
    starts = [124]
    for lump in lumps:
        starts.append(starts[-1] + len(lump))
    return base[:4] + b''.join(struct.pack('<2i', s, len(x)) for s, x in zip(starts, lumps)) + b''.join(lumps)

args = argparse.ArgumentParser(description=__doc__)
for name in ('runtime', 'server', 'client', 'progs'):
    args.add_argument(f'--{name}', type=Path, required=True)
args.add_argument('--baseline', action='store_true')
a = args.parse_args()
rig = a.runtime.resolve()
if not any((d / 'OWNER.md').is_file() for d in rig.parents):
    args.error('--runtime must be under an owned task root')
rig.mkdir()
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
    udp.bind(('127.0.0.1', 0))
    port = udp.getsockname()[1]
actors = []

def start(role, exe, cfg, flags):
    base = rig / role
    game = base / 'ftesurf'
    for dirname in ('maps/zones/local', 'models/ftesurf', 'cfg/test'):
        (game / dirname).mkdir(parents=True)
    (base / 'home').mkdir()
    (game / 'cfg/default.cfg').write_text('cfg_save_auto 0\n')
    (game / 'maps/course.bsp').write_bytes(course_bsp())
    (game / 'maps/zones/local/course.json').write_text(json.dumps(zones(segment(box(-360)), end=box(-210))))
    (game / 'cfg/test/demo.rec').write_text('FTESURF-REC 10\nmap course\nowner viewer_probe\n'
        'tickrate 0.015\ntrack 0\nleg 0\nstartseg 0\nsegs 0\ngravity 800\ntimerflags 128\nbegin\n'
        '0 -360 0 24 100 0 0 0 0 0 0 0 0 0 1\n'
        '1.5 -210 0 24 100 0 0 0 0 0 0 0 0 0 1\n'
        '3 -60 0 24 100 0 0 0 0 0 0 0 0 0 1\nend 200 3 0 0 0 0 0\n')
    shutil.copy2(ROOT / 'default.fmf', base)
    shutil.copy2(ROOT / 'ftesurf/models/ftesurf/muzzle.md3', game / 'models/ftesurf')
    for leaf in ('qwprogs.dat', 'csprogs.dat', 'menu.dat'):
        shutil.copy2(a.progs / leaf, game / leaf)
    (game / 'test.cfg').write_text(cfg)
    log = rig / (role + '.log')
    master, slave = pty.openpty()
    with log.open('wb') as out:
        proc = subprocess.Popen([str(exe.resolve()), '-basedir', str(base), '-nohome',
            '-ip', '127.0.0.1', '-nobrowse', '-noplugins', '-nosound', '-noreset', *flags,
            '+set', 'update_enabled', '0', '+set', 'update_autocheck', '0', '+exec', 'test.cfg'],
            cwd=base, stdin=slave, stdout=out, stderr=subprocess.STDOUT,
            env=dict(os.environ, HOME=str(base / 'home')))
    os.close(slave)
    actor = proc, log, master
    actors.append(actor)
    return actor

def text(actor):
    return re.sub(r'\x1b\[[0-9;]*m', '', actor[1].read_text(errors='replace'))

def wait(actor, regex, offset=0, timeout=8):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline and actor[0].poll() is None:
        if m := re.search(regex, text(actor)[offset:], re.S):
            return m
        time.sleep(.04)
    raise AssertionError((actor[1].name, regex, text(actor)[offset:][-5000:]))

def cmd(actor, s):
    os.write(actor[2], (s + '\n').encode())

try:
    server = start('server', a.server, 'sv_public 0\nset lobby_enable 0\nset rec_enable 1\n'
        'set run_startrest 0\nset run_startlag 0\nset run_startjitter 0\nset pm_physicsmode 1\nset pm_ticrate 0.015\nset pm_maxairspeed 30\n'
        'set sv_maxspeed 30\nset sv_gravity 0.001\nset sv_dlURL http://127.0.0.1:1\nmap course\n',
        ['-port', str(port)])
    wait(server, r'zones\(sv\): 2 on course')
    client = start('client', a.client, f'name ViewerProbe\ncl_maxfps 66.6667\nset cl_discord 0\ncl_forwardspeed 450\n'
        f'set lobby_dir http://127.0.0.1:1\nconnect 127.0.0.1:{port}\n',
        ['-headless', '+set', 'vid_renderer', 'headless'])
    wait(client, 'welcome to World of Surf', timeout=20)
    time.sleep(.7)
    def state(label, status, practice, owner, frozen, recorded=True):
        offset = len(text(client))
        cmd(client, 'cmd timer')
        m = wait(client, r'timer: (\w+) on course,.*?practice ([01])  recording ([01]).*?'
            r'clock: want freeze ([01]), frozen ([01]).*?viewing: owner ([0-2]) seconds (\S+) '
            r'ticks (-?\d+) total (-?\d+) physical (-?\d+) elapsed (\S+)', offset)
        g = m.groups()
        print(label, *g, flush=True)
        assert g[:6] == (status, str(practice), str(int(recorded)), str(frozen),
            str(int(bool(frozen and status == 'running'))), str(owner)), g
        return float(g[6]), int(g[7]), int(g[8]), int(g[9])

    def replay_open():
        offset = len(text(client))
        cmd(client, 'replay cfg/test/demo.rec')
        wait(client, r'replay: cfg/test/demo\.rec  viewer_probe', offset)

    def leave_start():
        cmd(client, 'ui_close; +forward')
        time.sleep(2.5)
        cmd(client, '-forward; cmd viewpos')
        time.sleep(.2)

    state('armed', 'armed', 0, 0, 0, False)
    replay_open()
    time.sleep(.45)
    state('armed viewing', 'armed', 0, 0, 1, False)
    cmd(client, 'replay stop')
    time.sleep(.25)
    state('armed after viewing', 'armed', 0, 0, 0, False)
    leave_start()
    state('before', 'running', 0, 0, 0)
    replay_open()
    time.sleep(.55)
    early = state('viewing', 'running', int(a.baseline), 2, 1)
    time.sleep(.45)
    late = state('still viewing', 'running', int(a.baseline), 2, 1)
    assert late[0] > early[0] + .2 and late[3] == early[3]
    cmd(client, 'replay stop')
    time.sleep(.25)
    resumed = state('after', 'running', int(a.baseline), 0, 0)
    assert resumed[0] >= late[0] and resumed[2] == resumed[1]+resumed[3] and resumed[3] > 0
    if not a.baseline:
        cmd(client, '+forward')
        time.sleep(4.6)
        cmd(client, '-forward')
        state('clean finish', 'finished', 0, 0, 0, False)
        archives = list((rig / 'server/ftesurf/data/runs/course/main').glob('*_pb.rec'))
        assert len(archives) == 1, archives
        data = archives[0].read_text()
        assert len(re.findall(r'^viewclock replay [01] ', data, re.M)) == 2
        assert re.search(r'^clockend viewing ', data, re.M)
        cmd(client, 'say !r')
        time.sleep(.45)
        leave_start()
        state('next run before rewind', 'running', 0, 0, 0)
        cmd(client, 'cmd rec_watch 1 rw 4 2 0')
        time.sleep(.4)
        state('rewind taints', 'running', 1, 2, 1)
        cmd(client, 'cmd rec_watch 0')
        time.sleep(.2)
        cmd(client, 'say !r')
        time.sleep(.45)
        leave_start()
        state('next run before save-lock', 'running', 0, 0, 0)
        cmd(client, 'cmd sl_save; cmd sl_load; cmd sl_hold')
        time.sleep(.23)
        state('save-lock taints', 'running', 1, 0, 1)
        cmd(client, 'cmd sl_holdoff')
        time.sleep(.15)
        replay_open()
        time.sleep(.4)
        state('watch does not clean dirty run', 'running', 1, 2, 1)
    else:
        print('Baseline acts and exposes old practice taint.')
    for actor in actors:
        assert not re.search('QC VM error|stack overflow|Cannot call', text(actor))
finally:
    for proc, _, master in actors:
        if proc.poll() is None:
            proc.terminate()
            proc.wait(timeout=10)
        os.close(master)
