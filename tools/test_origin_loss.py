#!/usr/bin/env python3
"""P2462: does a lost warp snapshot leave the local player's position stale? (P2455's origin refresh)

Owned dedicated server + rendered client (private headless sway, llvmpipe; Linux only). Server and client
run in a private network namespace (`unshare -rn`) where netem drops and delays only server->client
packets, so every setpos the client sends arrives. The client warps between two resting spots and dumps
its prediction ring after each. setpos rides the reliable channel, so the server, not the client, says when
it ran: the server's qwprogs is rebuilt from this tree with one rig-only print in the setpos branch,
`RIGWARP <input_sequence> <warp>`. Stale rows: ring rows (one per received snapshot) acking a later command
whose decoded origin is not yet the new spot. A server sending the local origin in every snapshot must show
none; one without that shows them whenever the warp's own snapshot was lost (--expect-stale grades that control).

  python3 -B tools/test_origin_loss.py --client <fteqw64> --server <fteqw-sv64> --progs <dir> --qcc <fteqcc64> \
      --engine-tree <ftequakers checkout> --work-dir <new dir> [--warps 40] [--loss 25] [--delay 100]

--work-dir must be new and inside a task root with OWNER.md. Run under `wos-lock game`.
"""
import argparse, ast, os, re, shutil, subprocess, sys, time
from pathlib import Path

PORT = 27583
SPOTS = ((200.0, 0.0), (-200.0, 0.0))

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
for name in ('client', 'server', 'progs', 'qcc', 'engine_tree', 'work_dir'):
    ap.add_argument('--' + name.replace('_', '-'), type=Path, required=True)
ap.add_argument('--warps', type=int, default=40)
ap.add_argument('--loss', type=float, default=25, help='server->client loss, percent')
ap.add_argument('--delay', type=int, default=100, help='server->client delay, ms')
ap.add_argument('--expect-stale', action='store_true')
ap.add_argument('--inner', action='store_true', help=argparse.SUPPRESS)
args = ap.parse_args()
root = args.work_dir.resolve()

if args.inner:
    # Inside the namespace: loopback up, netem on the server's outgoing port only, then the two processes.
    def run(*cmd):
        subprocess.run(cmd, check=True, timeout=10)
    run('ip', 'link', 'set', 'lo', 'up')
    run('tc', 'qdisc', 'add', 'dev', 'lo', 'root', 'handle', '1:', 'prio')
    run('tc', 'qdisc', 'add', 'dev', 'lo', 'parent', '1:3', 'handle', '30:', 'netem',
        'loss', '%g%%' % args.loss, 'delay', '%dms' % args.delay)
    run('tc', 'filter', 'add', 'dev', 'lo', 'parent', '1:0', 'protocol', 'ip', 'prio', '1', 'u32',
        'match', 'ip', 'protocol', '17', '0xff', 'match', 'ip', 'sport', str(PORT), '0xffff', 'flowid', '1:3')
    env = dict(os.environ, HOME=str(root), XDG_CONFIG_HOME=str(root / 'xdg-config'), XDG_DATA_HOME=str(root / 'xdg-data'),
               XDG_CACHE_HOME=str(root / 'xdg-cache'), WOS_NOERRORDIALOG='1')
    env.pop('DISPLAY', None)
    common = ['-noreset', '-nobrowse', '-nohome', '-nosound', '-ip', '127.0.0.1', '+set', 'forceqmenu', '0',
              '+set', 'update_enabled', '0', '+set', 'update_autocheck', '0']
    procs = []
    try:
        server = subprocess.Popen([str(args.server.resolve()), *common, '-basedir', str(root / 'srv'),
                                   '-manifest', str(root / 'srv/default.fmf'), '-port', str(PORT), '+exec', 'rig-server.cfg'],
                                  cwd=root / 'srv', env=env, stdin=subprocess.PIPE, stdout=open(root / 'server-out.log', 'wb'),
                                  stderr=subprocess.STDOUT)
        procs.append(server)
        time.sleep(4)
        client = subprocess.Popen([str(args.client.resolve()), *common, '-basedir', str(root / 'cli'),
                                   '-manifest', str(root / 'cli/default.fmf'), '-port', str(PORT + 1),
                                   '+set', 'vid_renderer', 'gl', '+exec', 'rig-client.cfg'],
                                  cwd=root / 'cli', env=env, stdin=subprocess.DEVNULL,
                                  stdout=open(root / 'client-out.log', 'wb'), stderr=subprocess.STDOUT)
        procs.append(client)
        try:
            client.wait(timeout=70 + args.warps * 3)
        except subprocess.TimeoutExpired:
            print('client timed out')
        server.stdin.write(b'quit\n'); server.stdin.flush()
        try:
            server.wait(timeout=10)
        except subprocess.TimeoutExpired:
            pass
    finally:
        for p in reversed(procs):
            if p.poll() is None:
                p.terminate()
                try:
                    p.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    p.kill()
                    p.wait(timeout=10)
        (root / 'tc.txt').write_text(subprocess.run(['tc', '-s', 'qdisc', 'show', 'dev', 'lo'], capture_output=True,
                                                    text=True, timeout=10).stdout)
    sys.exit(0)

wos = Path(__file__).resolve().parents[1]
assert any((p / 'OWNER.md').is_file() for p in root.parents), 'work dir must be under an OWNER.md task root'
root.mkdir(parents=True, exist_ok=False)

src = (args.engine_tree / 'tools/test_ag_profile_runtime.py').read_text()
fn = next(n for n in ast.parse(src).body if isinstance(n, ast.FunctionDef) and n.name == 'floor_bsp')
ns = {'struct': __import__('struct')}
exec(compile(ast.Module([fn], []), 'floor_bsp', 'exec'), ns)
bsp = ns['floor_bsp']()   # floor plane z 0, +-1024; the default hull's origin is at the feet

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
        shutil.copy2(args.progs.resolve() / f, game / f)
    return game

sgame = gamedir(root / 'srv')
cgame = gamedir(root / 'cli')
# The rig-only print (see the docstring); the client keeps the subject progs.
qsrc = root / 'qc'
shutil.copytree(wos / 'src', qsrc / 'src')
pl = qsrc / 'src/server/sv_player.qc'
anchor = '\t\tSV_SetPosSelf([stof(argv(1)), stof(argv(2)), stof(argv(3))], cmdargc >= 7,'
code = pl.read_text()
assert code.count(anchor) == 1, 'setpos branch moved: update the rig print'
pl.write_text('float input_sequence;\n' + code.replace(
    anchor, '\t\tprint(sprintf("RIGWARP %g %s\\n", input_sequence, argv(5)));\n' + anchor))
(qsrc / 'ftesurf').mkdir()
subprocess.run([str(args.qcc.resolve()), '-max_strings', '4194304', '-srcfile', 'sv_progs.src'], cwd=qsrc / 'src',
               check=True, timeout=300, stdout=open(root / 'qcc.log', 'wb'), stderr=subprocess.STDOUT)
shutil.copy2(qsrc / 'ftesurf/qwprogs.dat', sgame / 'qwprogs.dat')
(sgame / 'rig-server.cfg').write_text('exec cfg/default.cfg\n' + SAFETY + 'log_enable 1\nlog_name rig-server\nset lobby_enable 0\n'
                                     'set tournament_enable 0\nsv_cheats 1\nmap pe_floor\n')
steps = []
for w in range(args.warps):
    x, y = SPOTS[w % 2]
    steps.append('echo PE_LOSS_WARP %d\ncmd setpos %g %g 0 0 %d 0\nwaitms 1250\n'
                 'prederr_dump loss_%02d.txt 0\nwaitms 150\n' % (w, x, y, w, w))   # yaw = warp, for RIGWARP
(cgame / 'rig-client.cfg').write_text(SAFETY + 'log_enable 1\nlog_name rig-client\nvid_renderer gl\nvid_fullscreen 0\n'
    'vid_width 640\nvid_height 480\ncl_netfps 66.6667\ncl_idlefps 0\ncl_maxfps 100\nset vid_headless_sleep 0\n'
    'set rec_terms 9\nset cl_prederror 4\nset cl_prederr_report 0\nsetinfo spectator 0\nconnect 127.0.0.1:%d\n'
    'waitmap 60\nwaitms 15000\n%secho PE_LOSS_DONE\nquit\n' % (PORT, ''.join(steps)))

(root / 'sway.cfg').write_text('output * resolution 1280x720\nexec sh -c \'printf %%s "$WAYLAND_DISPLAY" > %s\'\n'
                               % (root / 'sock.txt'))
senv = dict(os.environ, WLR_BACKENDS='headless', WLR_LIBINPUT_NO_DEVICES='1', WLR_RENDERER='pixman')
senv.pop('WAYLAND_DISPLAY', None); senv.pop('DISPLAY', None)
procs = []
try:
    sway = subprocess.Popen(['sway', '-c', str(root / 'sway.cfg')], env=senv, stdout=open(root / 'sway.log', 'wb'),
                            stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, start_new_session=True)
    procs.append(sway)
    sock = None
    for _ in range(150):
        time.sleep(0.1)
        if (root / 'sock.txt').is_file() and (root / 'sock.txt').read_text().strip():
            sock = (root / 'sock.txt').read_text().strip()
            break
    assert sock, 'sway made no socket'
    time.sleep(0.5)
    ienv = dict(os.environ, WAYLAND_DISPLAY=sock)
    inner = subprocess.Popen(['unshare', '-rn', sys.executable, '-B', str(Path(__file__).resolve()), '--inner',
                              *sys.argv[1:]], env=ienv, start_new_session=True)
    procs.append(inner)
    inner.wait(timeout=130 + args.warps * 3)
    assert inner.returncode == 0, 'inner rig failed: %s' % inner.returncode
finally:
    for p in reversed(procs):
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
assert 'PE_LOSS_DONE' in clog, 'client did not finish the warps'
tc = (root / 'tc.txt').read_text()
m = re.search(r'qdisc netem 30:.*?Sent (\d+) bytes (\d+) pkt \(dropped (\d+)', tc, re.S)
assert m, tc
sent, pkts, dropped = map(int, m.groups())
print('netem server->client: sent %d bytes in %d packets, dropped %d (%.1f%%)'
      % (sent, pkts, dropped, 100.0 * dropped / max(1, pkts + dropped)))
assert dropped > 0, 'netem dropped nothing: the loss did not act'

def rows(path):
    out = []
    for line in path.read_text(errors='replace').splitlines():
        f = line.split()
        if len(f) == 33 and line[0] in '0123456789-':
            out.append((int(f[1]), float(f[5]), float(f[6]), float(f[7])))   # seq, server origin
    return out

slog = (root / 'server-out.log').read_text(errors='replace')
warpseq = {}
for m in re.finditer(r'RIGWARP (\d+) (\d+)', slog):
    assert int(m[2]) not in warpseq, 'warp %s ran twice' % m[2]
    warpseq[int(m[2])] = int(m[1])
total = lost = found = noarr = 0
per = []
for w in range(args.warps):
    x, y = SPOTS[w % 2]
    path = cgame / 'data/prederr' / ('loss_%02d.txt' % w)
    if w not in warpseq:
        per.append('%d:noserver' % w)        # setpos before the client spawned
        continue
    if not path.is_file():
        per.append('%d:nodump' % w)
        continue
    first = warpseq[w] + 1                   # the first command the server ran after the warp
    after = [t for t in sorted(rows(path)) if t[0] >= first]
    arrive = next((i for i, t in enumerate(after) if abs(t[1] - x) < 1 and abs(t[2] - y) < 1), None)
    if arrive is None:
        per.append('%d:noarrival' % w)  # stale for the whole dump: the worst case, never a pass
        noarr += 1
        continue
    found += 1
    stale = arrive                           # snapshots built after the warp that still showed the old spot
    gap = after[0][0] - first                # commands acked before the first snapshot received after the warp
    lost += gap > 2                          # a packet carries one or two commands at these rates
    total += stale
    if stale or gap > 2:
        per.append('%d:%d/+%d' % (w, stale, gap))
    z = after[arrive][3]
    assert abs(z) < 0.5, 'warp %d did not land at rest (z %.3f)' % (w, z)
print('warps %d graded %d, a lost snapshot right after the warp in %d, stale rows %d, never arrived %d'
      % (args.warps, found, lost, total, noarr))
print('per warp (stale rows / commands before the first row after the warp):', ' '.join(per) or '-')
assert found + noarr >= args.warps - 2, 'too few warps graded'
assert lost > 0, 'no warp lost its first snapshot: nothing was tested'
if args.expect_stale:
    assert total + noarr > 0, 'control showed no stale rows: is the refresh really absent?'
    print('CONTROL OK: lost warp snapshots left stale positions')
else:
    assert total == 0 and noarr == 0, 'stale rows after a lost warp snapshot'
    print('PASS: no stale position after any lost warp snapshot')
