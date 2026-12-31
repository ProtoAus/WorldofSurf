#!/usr/bin/env python3
"""P2455: a prediction report must reach the lobby WITH its native ring.

Owned dedicated server + rendered client in a private headless sway (llvmpipe; Linux only).
The client asks for an unpredicted move (sv_cheats setpos, ~300 u), its CSQC writes and uploads a
report in chunks, and the server QC stores it. Graded on the LOBBY's file: '== ring' with as many
rows as '# rows' declares. --expect-missing-ring grades the pre-P2455 control instead.

  python3 -B tools/test_prederr_upload.py --client <ftesurf64> --server <fteqw-sv64> \
      --progs <dir with qwprogs/csprogs/menu.dat> --engine-tree <ftequakers checkout> --work-dir <new dir>

--repeat exercises a second capture in the same VM after the 60 s cooldown (P2556).
--work-dir must be new and inside a task root with OWNER.md. Run under `wos-lock game`.
"""
import argparse, ast, os, re, shutil, socket, subprocess, sys, time
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
for name in ('client', 'server', 'progs', 'engine_tree', 'work_dir'):
    ap.add_argument('--' + name.replace('_', '-'), type=Path, required=True)
ap.add_argument('--expect-missing-ring', action='store_true')
ap.add_argument('--repeat', action='store_true')
args = ap.parse_args()
client_bin, server_bin, progs = args.client.resolve(), args.server.resolve(), args.progs.resolve()
wos = Path(__file__).resolve().parents[1]
root = args.work_dir.resolve()
assert any((p / 'OWNER.md').is_file() for p in root.parents), 'work dir must be under an OWNER.md task root'
root.mkdir(parents=True, exist_ok=False)

# The engine rig's synthetic Q3 floor (tools/test_ag_profile_runtime.py), without its Windows imports.
src = (args.engine_tree / 'tools/test_ag_profile_runtime.py').read_text()
fn = next(n for n in ast.parse(src).body if isinstance(n, ast.FunctionDef) and n.name == 'floor_bsp')
ns = {'struct': __import__('struct')}
exec(compile(ast.Module([fn], []), 'floor_bsp', 'exec'), ns)
bsp = ns['floor_bsp']()

port = None
for p in range(27583, 27620):
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s1, socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s2:
            s1.bind(('127.0.0.1', p)); s2.bind(('127.0.0.1', p + 1))
        port = p
        break
    except OSError:
        continue
assert port

SAFETY = """sys_colorconsole 0
cfg_save_auto 0
set fs_automount 0
sv_public 0
forceqmenu 0
cl_run_upload 0
run_resume 0
cl_board_url ""
update_enabled 0
update_autocheck 0
set lobby_dir_gen 999
set lobby_master ""
set lobby_master_key ""
set lobby_dir "http://127.0.0.1:1"
set cl_download_mapsrc "http://127.0.0.1:1"
set cl_download_zonesrc "http://127.0.0.1:1"
set sv_dlURL "http://127.0.0.1:1"
set cl_report_url ""
cl_download 0
""" + ''.join('set %s%d ""\n' % (pre, i) for pre in ('net_master', 'net_qwmaster', 'net_q2master', 'net_q3master') for i in range(1, 9))

def gamedir(base):
    game = base / 'ftesurf'
    (game / 'maps').mkdir(parents=True)
    shutil.copy2(wos / 'default.fmf', base / 'default.fmf')
    shutil.copytree(wos / 'ftesurf/cfg', game / 'cfg')
    for cfg in (game / 'cfg').rglob('*.cfg'):
        cfg.write_text(re.sub(r'https?://[^\s"]+', 'http://127.0.0.1:1', cfg.read_text()))
    (game / 'maps/pe_floor.bsp').write_bytes(bsp)
    for f in ('qwprogs.dat', 'csprogs.dat', 'menu.dat'):
        shutil.copy2(progs / f, game / f)
    return game

sgame = gamedir(root / 'srv')
cgame = gamedir(root / 'cli')
(sgame / 'rig-server.cfg').write_text('exec cfg/default.cfg\n' + SAFETY + 'log_enable 1\nlog_name rig-server\nset lobby_enable 0\n'
                                     'set tournament_enable 0\nsv_cheats 1\nmap pe_floor\n')
(cgame / 'rig-client.cfg').write_text(SAFETY + 'log_enable 1\nlog_name rig-client\nvid_renderer gl\nvid_fullscreen 0\n'
    'vid_width 640\nvid_height 480\ncl_netfps 66.6667\ncl_idlefps 0\ncl_maxfps 100\nset vid_headless_sleep 0\n'
    'set rec_terms 9\nset cl_prederror 4\nset cl_prederr_report 32\nset cl_prederr_ask 1\nset cl_prederr_http 0\n'
    'setinfo spectator 0\nconnect 127.0.0.1:%d\nwaitmap 60\nwaitms 6000\necho PE_RIG_KICK\ncmd setpos 0 0 300\n'
    % port + ('waitms 65000\necho PE_RIG_AGAIN\ncmd setpos 0 0 400\n' if args.repeat else '') +
    'waitms 12000\necho PE_RIG_DONE\nquit\n')

# Private headless compositor; its own child reports the socket (peers run nested compositors too).
(root / 'sway.cfg').write_text('output * resolution 1280x720\nexec sh -c \'printf %%s "$WAYLAND_DISPLAY" > %s\'\n'
                               % (root / 'sock.txt'))
senv = dict(os.environ, WLR_BACKENDS='headless', WLR_LIBINPUT_NO_DEVICES='1', WLR_RENDERER='pixman')
senv.pop('WAYLAND_DISPLAY', None); senv.pop('DISPLAY', None)
procs = []
try:
    swaylog = open(root / 'sway.log', 'wb')
    sway = subprocess.Popen(['sway', '-c', str(root / 'sway.cfg')], env=senv, stdout=swaylog, stderr=subprocess.STDOUT,
                            stdin=subprocess.DEVNULL, start_new_session=True)
    procs.append(sway)
    sock = None
    for _ in range(150):
        time.sleep(0.1)
        if (root / 'sock.txt').is_file() and (root / 'sock.txt').read_text().strip():
            sock = (root / 'sock.txt').read_text().strip()
            break
    assert sock, 'sway made no socket'
    time.sleep(0.5)

    env = dict(os.environ, WAYLAND_DISPLAY=sock, HOME=str(root), XDG_CONFIG_HOME=str(root / 'xdg-config'),
               XDG_DATA_HOME=str(root / 'xdg-data'), XDG_CACHE_HOME=str(root / 'xdg-cache'))
    env.pop('DISPLAY', None)
    env['WOS_NOERRORDIALOG'] = '1'
    common = ['-noreset', '-nobrowse', '-nohome', '-nosound', '-ip', '127.0.0.1', '+set', 'forceqmenu', '0',
              '+set', 'update_enabled', '0', '+set', 'update_autocheck', '0']
    sout = open(root / 'server-out.log', 'wb')
    server = subprocess.Popen([str(server_bin), *common, '-basedir', str(root / 'srv'), '-manifest', str(root / 'srv/default.fmf'),
                               '-port', str(port), '+exec', 'rig-server.cfg'], cwd=root / 'srv', env=env,
                              stdin=subprocess.PIPE, stdout=sout, stderr=subprocess.STDOUT, start_new_session=True)
    procs.append(server)
    time.sleep(4)
    cout = open(root / 'client-out.log', 'wb')
    client = subprocess.Popen([str(client_bin), *common, '-basedir', str(root / 'cli'), '-manifest', str(root / 'cli/default.fmf'),
                               '-port', str(port + 1), '+set', 'vid_renderer', 'gl', '+exec', 'rig-client.cfg'],
                              cwd=root / 'cli', env=env, stdin=subprocess.DEVNULL, stdout=cout, stderr=subprocess.STDOUT,
                              start_new_session=True)
    procs.append(client)
    try:
        client.wait(timeout=120)
    except subprocess.TimeoutExpired:
        print('client timed out')
    time.sleep(2)
    server.stdin.write(b'quit\n'); server.stdin.flush()
    try:
        server.wait(timeout=10)
    except subprocess.TimeoutExpired:
        pass
finally:
    for p in reversed(procs):   # TERM: sway removes its socket
        if p.poll() is None:
            p.terminate()
            try:
                p.wait(timeout=5)
            except subprocess.TimeoutExpired:
                p.kill()
                p.wait(timeout=10)
    for p in procs:
        assert p.poll() is not None

clog = (root / 'client-out.log').read_text(errors='replace')
for line in clog.splitlines():
    if any(k in line for k in ('prederr', 'GL_RENDERER')):
        print('client:', line[:200])
store = sgame / 'data/prederr'
reports = sorted(store.glob('pe_floor_*.txt')) if store.is_dir() else []
expected = 2 if args.repeat else 1
if args.repeat:
    assert 'PE_RIG_AGAIN' in clog and 'PE_RIG_DONE' in clog, 'client did not finish the second arm'
    assert clog.count('prederr: dump requested in ') == 2, 'expected two local captures'
assert len(reports) == expected, 'expected %d lobby report(s), got %d' % (expected, len(reports))
for report in reports:
    text = report.read_text(errors='replace').splitlines()
    sections = [l for l in text if l.startswith('== ')]
    assert '== context' in sections and sections[-1] == '== end', sections
    rows = declared = 0
    if '== ring' in text:
        ring = text[text.index('== ring') + 1:]
        declared = next(int(l.split()[2]) for l in ring if l.startswith('# rows '))
        rows = sum(1 for l in ring if l and l[0] in '0123456789')
    print('lobby report', report.name, 'sections', sections, 'ring rows', rows, 'declared', declared)
    if args.expect_missing_ring:
        assert '== ring' not in sections, 'control stored a ring: is this really the pre-P2455 CSQC?'
        print('CONTROL OK: lobby report has context but no ring')
    else:
        assert rows > 0 and rows == declared, 'ring missing or incomplete'
        print('PASS: lobby report carries the full native ring')
