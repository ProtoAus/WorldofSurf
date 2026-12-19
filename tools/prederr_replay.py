#!/usr/bin/env python3
"""prederr_replay.py -- P1404: replay a prederror report on a rig and say whether the error comes back.

    python -I tools/prederr_replay.py REPORT --rigroot DIR --progs BUILD_DIR [--before N] [--after N]
                                      [--start SEQ] [--ping MS] [--clexe EXE] [--plan]

REPORT is a lobby-stored report (data/prederr/<map>_<utc>_p<port>_s<slot>.txt). The replay starts at
report command START (default: the worst command minus --before), from the lobby's state after
START-1 as the report's ring recorded it, and feeds the recorded angles, moves and buttons of every
command after it (cl_prederr.qc pe_replay; the lobby side is sv_prederr.qc pe_state, sv_cheats only).
Warp state is not restored (192..199), and CSQC skips impulses >=200.
Plans with gaps or incomplete provenance are diagnostic only, never graded.

Verdicts (three, because a replay that leaves the recorded path measures nothing):
  REPRODUCED      a prediction error of 8+ units within 3 commands of the worst command ("(smaller)"
                  when under half the report's), the server path having matched the report up to
                  there and at the error. "(expected: ...)" when today's client files it under a
                  not-reported rule.
  NOT REPRODUCED  the server path matched (origin within PATH_TOL, velocity within VEL_TOL of the
                  report's) before and at the worst command, and no such error
  CANNOT TELL     the replayed path left the report's before the worst command (or the state never
                  landed, or the rows were not all replayed)

The rig: fteqwsv64 + one windowed client, C:/FTEQuake/fteqw64.exe (or --clexe), under C:/FTESurf-worktrees/rig.lock,
in RIGROOT/<report stem>/. Nothing is written outside RIGROOT.
"""
import argparse, datetime, hashlib, os, pathlib, re, shutil, socket, subprocess, sys, time

# -I omits the script's own directory.
if str(pathlib.Path(__file__).resolve().parent) not in sys.path:
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import prederr_report as reports

LOCK = pathlib.Path(r'C:\FTESurf-worktrees\rig.lock')
PORT = 27931
PATH_TOL = 32.0         # units: the replayed server origin against the report's (one hull width)
VEL_TOL = 10.0          # u/s: its velocity; a step or an edge offsets the origin, not the velocity
SETTLE = 12             # commands after the state lands before an error counts (ping + margin)


def _vector(row, prefix):
    return tuple(row[prefix + axis] for axis in 'xyz')


def _context(rep, report):
    acks = False
    seen = set()
    for ln in report.ctx:
        if ln.startswith('# acks:'):
            if acks:
                report.issue('duplicate-ack-section')
            acks = True
            continue
        if acks:
            if not ln or ln.startswith('#'):
                continue
            fields = 'rt t seq sent ox oy oz vx vy vz gp gen'.split()
            if len(ln.split()) == 11:     # P1403, before name generations
                fields.pop()
            row = reports.numbers(ln, fields)
            if not row or not row['seq'].is_integer() or not row.get('gen', 0.).is_integer():
                report.issue('invalid-ack-row')
                continue
            seq = int(row['seq'])
            if seq in rep['acks']:
                report.issue('duplicate-ack-seq')
                continue
            rep['acks'][seq] = {'org': _vector(row, 'o'), 'vel': _vector(row, 'v'),
                                'gen': int(row['gen']) if 'gen' in row else None}
            continue
        key = ln.partition(' ')[0]
        if key not in ('activator', 'names', 'ping', 'cvars'):
            continue
        if key in seen:
            report.issue('duplicate-context-field')
            continue
        seen.add(key)
        m = re.fullmatch(r'activator name "([^"]*)"(?: fs_tn "([^"]*)")?', ln)
        if m:
            rep['name'], rep['fs_tn'] = m.groups()
        elif key == 'names':
            if not re.fullmatch(r'names(?: \d{1,10} "[^"]*")+', ln):
                report.issue('invalid-name-generations')
                continue
            for g, name in re.findall(r'(\d{1,10}) "([^"]*)"', ln):
                if int(g) in rep['names']:
                    report.issue('duplicate-name-generation')
                rep['names'][int(g)] = name
        elif key == 'ping':
            m = re.match(r'ping (\d{1,6})(?: |$)', ln)
            if m:
                rep['ping'] = int(m[1])
            else:
                report.issue('invalid-replay-ping')
        elif key == 'cvars':
            m = re.match(r'cvars cl_netfps (\S+) rate \S+ cl_maxfps (\S+)', ln)
            fps = reports.numbers(' '.join(m.groups()), ['netfps', 'maxfps']) if m else None
            if fps and 1 <= fps['netfps'] <= 10000 and 0 <= fps['maxfps'] <= 100000:
                rep.update({k: '%g' % v for k, v in fps.items()})
            else:
                report.issue('invalid-replay-fps')


def parse(path):
    return parse_report(reports.load(path))


def parse_report(report):
    rep = {'srv': {}, 'ring': {}, 'acks': {}, 'name': None, 'names': {}, 'fs_tn': None,
           'map': report.map, 'ping': None, 'worst': report.peak, 'worst_seq': report.peak_seq,
           'netfps': '66.6667', 'maxfps': '1000', 'report': report}
    _context(rep, report)
    for r in report.rows:
        seq = int(r['seq'])
        rep['ring'].setdefault(seq, {'porg': _vector(r, 'p'), 'sorg': _vector(r, 's'),
                                    'svel': _vector(r, 'sv'), 'msec': r['msec'],
                                    'ang': (r['pitch'], r['yaw'], r['roll']),
                                    'mv': (r['fwd'], r['side'], r['up']), 'btn': int(r['buttons']),
                                    'cmdvalid': r.get('cmdvalid', 1)})
    # SV_RunCmdPart clears impulse after the first piece. The final piece
    # supplies the last body sample, not the impulse for the whole command.
    previous = None
    for r in report.server_rows:
        if not r['kind']:
            previous = None
            continue
        seq = int(r['seq'])
        cmd = rep['srv'].setdefault(seq, {'msec': r['msec'], 'impulse': int(r['impulse']),
                                          'kind': r['kind'], 'pieces': 0, 'end': 0., 'valid': True})
        if ((cmd['pieces'] and previous != seq) or abs(r['off'] - cmd['end']) > .001 or r['piece'] < 0 or r['off'] < 0
                or r['msec'] != cmd['msec'] or r['kind'] != cmd['kind']
                or (cmd['pieces'] and r['impulse'])):
            cmd['valid'] = False
        previous = seq
        cmd.update(org=_vector(r, 'o'), vel=_vector(r, 'v'), end=r['off'] + r['piece'], pieces=cmd['pieces'] + 1)
    for cmd in rep['srv'].values():
        if abs(cmd['end'] - cmd['msec']) > .001 or not 0 < cmd['msec'] <= 500:
            cmd['valid'] = False
    rep['issues'] = list(report.issues)
    return rep


def coverage(rep, rows):
    """Reasons a diagnostic plan cannot support a reproduction verdict."""
    report = rep['report']
    # A rejected sibling is not evidence against a complete fallback. Two
    # different, correctly paired payloads, on the other hand, are ambiguous.
    ignored = {'invalid-http-header', 'http-token-mismatch'} if report.delivery == 'inline' else set()
    reasons = [reason for reason in rep['issues'] if reason not in ignored]
    if report.delivery not in ('inline', 'http'):
        reasons.append('unconfirmed-lobby-report')
    if rep['ping'] is None:
        reasons.append('missing-replay-ping')
    if not report.binding or report.ring_version != 2:
        reasons.append('unqualified-command-identity')
    if not rows:
        return reasons + ['missing-inputs']
    if any(not rep['ring'].get(s, {}).get('cmdvalid') for s, _, _ in rows):
        reasons.append('interpolated-inputs')
    if any(s not in rep['srv'] for s, _, _ in rows):
        reasons.append('missing-server-commands')
    if any(not rep['srv'][s]['valid'] for s, _, _ in rows if s in rep['srv']):
        reasons.append('ambiguous-server-pieces')
    if any(imp >= 192 for _, _, imp in rows):
        reasons.append('unreplayed-warp-state')
    w = rep['worst_seq']
    if (rows[0][0] + rep['settle'] > w - 3 or rows[-1][0] < w + 3
            or any(s != rows[0][0] + i for i, (s, _, _) in enumerate(rows))):
        reasons.append('incomplete-peak-window')
    return reasons


def dist(a, b):
    return sum((x - y) ** 2 for x, y in zip(a, b)) ** 0.5


def settle(rep):
    # the restored state and name reach the client a round trip after the state lands (sv_minping = ping)
    return max(SETTLE, int(2 * (rep['ping'] or 0) / 15.0) + 6)


def plan(rep, a):
    ring = rep['ring']
    if not ring or rep['worst_seq'] is None:
        raise SystemExit('CANNOT TELL: no ring or no worst line; ' + ', '.join(rep['issues']))
    w = rep['worst_seq']
    lo = min(ring)
    rep['settle'] = settle(rep)
    if getattr(a, 'ping', None) is not None:
        rep['settle'] = max(rep['settle'], settle({'ping': a.ping}))
    if w not in ring:
        raise SystemExit('CANNOT TELL: reported peak absent from the ring')
    start = a.start if a.start is not None else max(lo + 1, w - max(a.before, rep['settle'] + 48))
    if start + rep['settle'] > w:
        raise SystemExit('CANNOT TELL: the error is at command %d, %d after the recording starts: no lead-in to replay'
                         % (w, w - lo))
    # Find the previous retained state without iterating an untrusted sequence gap.
    anchor = max((seq for seq in ring if seq < start), default=None)
    if anchor is None:
        raise SystemExit('CANNOT TELL: no ring row for the state before command %d' % start)
    start = anchor + 1
    end = min(max(ring), w + a.after)
    if end - start + 1 > 1024:  # PE_RPMAX
        raise SystemExit('CANNOT TELL: more commands than the client can load')
    good = sorted(s for s, r in ring.items() if r['cmdvalid'])
    rows, filled, msfix = [], 0, 0
    for s in range(start, end + 1):
        r = ring.get(s)
        if r is None or not r['cmdvalid']:
            # a command the ring skipped: hold the moves and buttons, interpolate the view
            prv = max((g for g in good if g < s), default=None)
            nxt = min((g for g in good if g > s), default=None)
            if prv is None:
                raise SystemExit('CANNOT TELL: no valid inputs at or before command %d' % s)
            p = ring[prv]
            ang = p['ang']
            if nxt is not None:
                q, t = ring[nxt], (s - prv) / float(nxt - prv)
                ang = tuple(x + ((y - x + 180) % 360 - 180) * t for x, y in zip(p['ang'], q['ang']))
            r = dict(p, ang=ang)
            filled += 1
        imp = rep['srv'].get(s, {}).get('impulse', 0)
        sm = rep['srv'].get(s, {}).get('msec')
        if sm is not None and abs(sm - r['msec']) > 0.01:
            r = dict(r, msec=sm)            # the lobby ran this long (review 3: 200 ms filled as 15)
            msfix += 1
        rows.append((s, r, imp))
    if not rows:
        raise SystemExit('CANNOT TELL: no ring rows from command %d' % start)
    if msfix:
        print('note: %d command durations taken from the lobby\'s rows' % msfix)
    if filled:
        print('note: %d of %d commands were not in the ring; their inputs are held/interpolated' % (filled, len(rows)))
    rep['start_name'] = None
    if rep['fs_tn'] is not None and rep['fs_tn'] != '1':
        print('note: the lobby did not publish names; name filters were server-side')
    if start - 1 in rep['acks']:     # P1403 rows carry the state to 0.001
        st = rep['acks'][start - 1]
        print('start state from the ack rows (full precision)')
        g = st.get('gen')
        if g is not None and g in rep['names']:
            name = rep['names'][g]
            if not re.fullmatch(r'[a-zA-Z0-9_. -]*', name):
                raise SystemExit('CANNOT TELL: unsafe name for replay')
            rep['start_name'] = name
        elif g is not None:
            rep['start_name_why'] = 'its generation (%d) is older than the report keeps' % g
        return start, st['org'], st['vel'], rows
    return start, ring[start - 1]['sorg'], ring[start - 1]['svel'], rows


def write_replay(path, start, org, vel, rows, name=None):
    with open(path, 'w', newline='\n', encoding='utf-8') as f:
        f.write('FTESURF-PEREPLAY 1\n')
        f.write('start %d %.3f %.3f %.3f %.3f %.3f %.3f%s\n' % ((start,) + tuple(org) + tuple(vel) +
                ((' "%s"' % name) if name is not None else '',)))
        for s, r, imp in rows:
            f.write('%d %.2f %.3f %.3f %.3f %g %g %g %d %d\n' % ((s, r['msec']) + r['ang'] + r['mv'] + (r['btn'], imp)))


def take_lock(what):
    while True:
        if LOCK.exists():
            time.sleep(5)
            continue
        try:
            LOCK.mkdir()
        except FileExistsError:
            continue
        (LOCK / 'owner.txt').write_text('prederr_replay pid=%d since=%s for=%s\n' % (
            os.getpid(), datetime.datetime.utcnow().strftime('%Y-%m-%dT%H:%M:%SZ'), what))
        return


def drop_lock():
    (LOCK / 'owner.txt').unlink()
    LOCK.rmdir()


def run(rep, a, rig, rows):
    secs_play = (len(rows) + 30) / float(rep['netfps']) + 4
    ping = a.ping if a.ping is not None else (rep['ping'] or 0)
    (rig / 'ftesurf' / 'cfg' / 'test').mkdir(parents=True)
    shutil.copyfile(r'C:\FTEQuake\fteqwsv64.exe', rig / 'fteqwsv64.exe')
    shutil.copyfile(r'C:\FTEQuake\fteplug_hl2_x64.dll', rig / 'fteplug_hl2_x64.dll')
    shutil.copyfile(r'C:\FTESurf\default.fmf', rig / 'default.fmf')
    shutil.copyfile(a.progs / 'qwprogs.dat', rig / 'ftesurf' / 'qwprogs.dat')
    shutil.copyfile(a.progs / 'csprogs.dat', rig / 'ftesurf' / 'csprogs.dat')
    shutil.copyfile(r'C:\FTESurf\ftesurf\fs_addons.default.txt', rig / 'ftesurf' / 'fs_addons.txt')
    shutil.copyfile(r'C:\FTESurf\ftesurf\cfg\default.cfg', rig / 'ftesurf' / 'cfg' / 'default.cfg')
    total = 120 + secs_play       # map load (the client quits itself after the replay)
    (rig / 'ftesurf' / 'cfg' / 'test' / 'arm.cfg').write_text(
        'set plug_loaddefault 3\nplug_load hl2\nexec cfg/default.cfg\ncfg_save_auto 0\nsv_cheats 1\n'
        'sv_minping %d\nmap %s\nwaitms %d\nquit\n' % (ping, rep['map'], int((total + 20) * 1000)))
    ch = rig / 'clhome'
    (ch / 'ftesurf' / 'cfg' / 'test').mkdir(parents=True)
    (ch / 'ftesurf' / 'data' / 'prederr').mkdir(parents=True)
    shutil.copyfile(rig / 'replay.rpl', ch / 'ftesurf' / 'data' / 'prederr' / 'replay.rpl')
    shutil.copyfile(a.progs / 'csprogs.dat', ch / 'ftesurf' / 'csprogs.dat')
    shutil.copyfile(r'C:\FTESurf\ftesurf\fs_addons.default.txt', ch / 'ftesurf' / 'fs_addons.txt')
    (ch / 'ftesurf' / 'cfg' / 'test' / 'cl.cfg').write_text(
        'cfg_save_auto 0\ncl_idlefps 0\ncl_maxfps %s\ncl_netfps %s\nset cl_prederror 4\n'
        'set cl_prederr_report 8\nset cl_prederr_ask 0\nset cl_trigdebug 1\n'
        'set pe_replay_auto replay.rpl\nconnect 127.0.0.1:%d\n' % (rep['maxfps'], rep['netfps'], PORT))
    take_lock('prederr_replay ' + rig.name)
    p = c = None
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:   # after the lock: the last holder has quit
            s.bind(('127.0.0.1', PORT))
        with open(rig / 'stdout.log', 'w') as out:
            p = subprocess.Popen([str(rig / 'fteqwsv64.exe'), '-basedir', str(rig), '-manifest',
                                  str(rig / 'default.fmf'), '-homedir', str(rig / 'home'), '-port', str(PORT),
                                  '+sv_public', '0', '+log_enable', '1', '+log_name', 'arm', '+cfg_save_auto', '0',
                                  '+exec', 'cfg/test/arm.cfg'], cwd=str(rig), stdout=out, stderr=subprocess.STDOUT)
            time.sleep(10)
            clexe = str(a.clexe)
            if a.clexe.name != 'fteqw64.exe' or a.clexe.parent != pathlib.Path(r'C:\FTEQuake'):
                cd = rig / 'clbin'
                cd.mkdir()
                shutil.copyfile(a.clexe, cd / 'fteqw64.exe')
                for d in a.clexe.parent.glob('fteplug_*.dll'):
                    shutil.copyfile(d, cd / d.name)
                clexe = str(cd / 'fteqw64.exe')
            print('client %s sha256 %s' % (clexe, hashlib.sha256(open(clexe, 'rb').read()).hexdigest()[:8]))
            c = subprocess.Popen([clexe, '-basedir', r'C:\FTEQuake', '-homedir', str(ch), '-nosound', '-window',
                                  '-width', '960', '-height', '540', '+set', 'cfg_save_auto', '0',
                                  '+log_enable', '1', '+log_name', 'cl', '+exec', 'cfg/test/cl.cfg'],
                                 cwd=str(rig), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            try:
                c.wait(timeout=total + 30)
            except subprocess.TimeoutExpired:
                c.kill()
                c.wait()
            p.kill()
            p.wait()
    finally:
        for q in (c, p):
            if q is not None and q.poll() is None:
                q.kill()
                q.wait()
        drop_lock()
    for f in rig.rglob('identity.pfx'):
        f.unlink()


def grade(rep, rig, start, rows):
    reasons = coverage(rep, rows)
    if reasons:
        return 'CANNOT TELL', reasons
    cl = rig / 'clhome' / 'ftesurf' / 'logs' / 'cl.log'
    txt = cl.read_text(encoding='utf-8', errors='replace') if cl.exists() else ''
    out = []
    starts = re.findall(r'pe_replay: (\d+) rows, state on command (\d+)', txt)
    landed = re.findall(r'pe_state: on command (\d+) at', txt)
    if len(starts) != 1 or len(landed) != 1:
        return 'CANNOT TELL', ['missing or ambiguous replay start/state']
    count, s0 = map(int, starts[0])
    if count != len(rows):
        return 'CANNOT TELL', ['the client loaded %d of %d rows' % (count, len(rows))]
    land = int(landed[0])
    if land != s0:      # rows s0..land-1 ran from the idle spot: the path is not the report's
        return 'CANNOT TELL', ['the state landed on command %d, %d after the first row' % (land, land - s0)]
    done = re.findall(r'pe_replay: done at command (\d+)', txt)
    if done != [str(s0 + len(rows))]:
        return 'CANNOT TELL', ['replay unfinished or ambiguous']
    shift = start - s0                  # report seq = replay seq + shift (row r runs on command s0 + r)
    errs = []
    for mm in re.finditer(r'prederr: seq (\d+) origin off by ([\d.]+) \(predicted', txt):
        rs = int(mm.group(1))
        if rs >= land + rep['settle']:
            errs.append((rs + shift, float(mm.group(2))))
    ring = rig / 'clhome' / 'ftesurf' / 'data' / 'prederr' / 'replay_ring.txt'
    dev, vdev, measured = {}, {}, {}
    if not ring.is_file():
        return 'CANNOT TELL', ['no replay ring']
    replay = reports.load(ring)
    if replay.delivery != 'local' or replay.issues or replay.declared_rows is None:
        return 'CANNOT TELL', ['invalid replay ring'] + replay.issues
    for sample in replay.rows:
        rseq = int(sample['seq']) + shift
        r = rep['ring'].get(rseq)
        if r:
            measured[rseq] = reports.err(sample)
            dev[rseq] = dist(_vector(sample, 's'), r['sorg'])
            vdev[rseq] = dist(_vector(sample, 'sv'), r['svel'])
    w, worst = rep['worst_seq'], rep['worst']
    span = range(start + rep['settle'], w)
    if not span or any(x not in dev for x in range(span.start, w + 4)):
        return 'CANNOT TELL', ['incomplete replay comparison coverage through the peak window']
    first_bad = next((x for x in span if dev[x] > PATH_TOL or vdev[x] > VEL_TOL), None)
    out.append('path: %d commands compared before the worst, max deviation %.1f units / %.1f u/s%s' % (
        len(span), max(dev[x] for x in span), max(vdev[x] for x in span),
        '' if first_bad is None else ', first over %.0f units or %.0f u/s at report command %d' % (PATH_TOL, VEL_TOL, first_bad)))
    out.append('errors after settling: ' + (', '.join('%d:%.1f' % (x, e) for x, e in errs[:12]) or 'none'))
    why = {}                          # report seq -> today's report decision for its error
    for mm in re.finditer(r'pe note \d+: prederr \d+ (\d+) [\d.]+[^\n]*\n[^\n]*pe note \d+: (not reported: [^\n]*)', txt):
        why[int(mm.group(1)) + shift] = mm.group(2)
    if first_bad is not None:
        return 'CANNOT TELL', out + ['the replay left the recorded path before the error']
    if any(dev[x] > PATH_TOL or vdev[x] > VEL_TOL for x in range(w, w + 4)):
        return 'CANNOT TELL', out + ['the replay left the recorded path at the error']
    hits = sorted(((x, e) for x, e in errs if abs(x - w) <= 3 and e >= 8.0), key=lambda t: -t[1])
    # Silence is not a negative control if the comparison ring saw the error.
    # Allow for hundredth-unit rounding of the two origins and the log distance.
    if (any(abs(measured[x] - e) > .03 for x, e in hits)
            or any(measured[x] >= 8.03 and not any(h == x for h, _ in hits) for x in range(w - 3, w + 4))):
        return 'CANNOT TELL', out + ['replay log and comparison ring disagree']
    nf = re.findall(r'(\d+) name-filtered\)', txt)
    if rep.get('start_name') is None and nf and int(nf[-1]) > 0:
        return 'CANNOT TELL', out + ['unknown start name on a map with name-filtered triggers']
    if hits:
        h, e = hits[0]
        v = 'REPRODUCED' + (' (smaller)' if e < 0.5 * worst else '') + \
            (' (expected: %s)' % why[h][len('not reported: '):] if h in why else '')
        return v, out + ['%.1f units at report command %d (report: %.1f at %d)' % (e, h, worst, w)]
    return 'NOT REPRODUCED', out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('report', type=pathlib.Path)
    ap.add_argument('--rigroot', type=pathlib.Path)
    ap.add_argument('--progs', type=pathlib.Path, help='build dir with qwprogs.dat and csprogs.dat (P1404 or later)')
    ap.add_argument("--before", type=int, default=60)
    ap.add_argument('--after', type=int, default=60)
    ap.add_argument('--start', type=int)
    ap.add_argument('--ping', type=int)
    # P1411: fteqw64.exe is that install's live client; its ftesurf64.exe was a stale 5 Nov build.
    ap.add_argument('--clexe', type=pathlib.Path, default=pathlib.Path(r'C:\FTEQuake\fteqw64.exe'))
    ap.add_argument('--plan', action='store_true', help='write the replay file and stop')
    a = ap.parse_args()
    rep = parse(a.report)
    start, org, vel, rows = plan(rep, a)
    reasons = coverage(rep, rows)
    if not re.fullmatch(r'[a-zA-Z0-9_][a-zA-Z0-9_.-]*', rep['map'] or ''):
        raise SystemExit('CANNOT TELL: invalid or absent map')
    print('report %s: map %s, worst %.1f at %d, ping %s; replay %d..%d (%d rows) from %s vel %s' % (
        a.report.name, rep['map'], rep['worst'], rep['worst_seq'], rep['ping'], start, rows[-1][0], len(rows),
        ' '.join('%.1f' % x for x in org), ' '.join('%.1f' % x for x in vel)))
    if rep['issues']:
        print('integrity/coverage:', ', '.join(rep['issues']))
    if reasons:
        print('VERDICT CANNOT TELL:', ', '.join(reasons))
        if not a.plan:
            return
    if not a.rigroot:
        raise SystemExit('--rigroot is required')
    rig = a.rigroot / a.report.stem
    if rig.exists():
        raise SystemExit('rig exists: %s' % rig)
    rig.mkdir(parents=True)
    write_replay(rig / 'replay.rpl', start, org, vel, rows, rep.get('start_name'))
    if rep.get('start_name') is None:
        print('note: the player\'s name at the start is not known (%s): not restored' % rep.get(
            'start_name_why', 'the report predates the name rows'))
    if a.plan:
        print('wrote', rig / 'replay.rpl')
        return
    if not a.progs:
        raise SystemExit('--progs is required to run')
    run(rep, a, rig, rows)
    verdict, notes = grade(rep, rig, start, rows)
    print('VERDICT', verdict)
    for n in notes:
        print('  ' + n)


if __name__ == '__main__':
    main()
