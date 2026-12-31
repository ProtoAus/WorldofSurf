#!/usr/bin/env python3
"""P1873: a checked .view/.hid/.rec replaced after its read is inspected again, alone.

The owner-safe rule: an inspection NEVER changes the receipt row (verdict, angles,
journal, reason) or key sightings. A later finish rewrites the .rec honestly (Patch
426 keeps the runid; equal ticks do not prove the same finish) and the collector
never replaces a .view/.hid, so the outcome is a host-integrity note for admin
(sweepmeta replaced:<runid>|<source>); a .rec is only described. Signed temporary fixtures;
independent rcptcheck reads are the controls. Attempts stay bounded and fair.
"""
import builtins
import contextlib
import hashlib
import io
import json
import os
import sqlite3
import sys
import time
import types
from unittest import mock

import test_sweep as suite
sys.path.insert(0, suite.TOOLS)
import rcptcheck
# P1954: a clean angle result tells a judged source from an unjudged one here, so this suite turns it on.
suite.CLEAR_ANGLES = rcptcheck.ANGLES_CLEAR = True
from test_receipt_late_view import row, keys, put as put_bytes, restore_game
from test_receipt_late_rec import resign

check = suite.check
MAP = 'bhop_eazy'
T = 400     # the fixture recording's finish (test_reccheck.build(packets=400))


def put(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    put_bytes(path, data)


def age(path, t):
    os.utime(path, (t, t))


def prints(conn, rid=None):
    out = {}
    for k, v in conn.execute("SELECT k, v FROM sweepmeta WHERE k GLOB 'receipt_print:*'"):
        rel, _bar, rest = k[len('receipt_print:'):].partition('|')
        digest, _bar, src = rest.partition('|')
        if rid is None or os.path.basename(rel) == rid + '.rcpt':
            out[src.split(':', 1)[0]] = (digest, v)
    return out


def value(conn, kind):
    return prints(conn).get(kind, ('', None))[1]


def preset(conn, kind, v):
    conn.execute("UPDATE sweepmeta SET v = ? WHERE k GLOB ?", (v, 'receipt_print:*|' + kind + '*'))
    conn.commit()


def meta(conn, glob):
    return conn.execute('SELECT COUNT(*) FROM sweepmeta WHERE k GLOB ?', (glob,)).fetchone()[0]


def waits(conn):
    return meta(conn, 'receipt_view_wait:*') + meta(conn, 'receipt_rec_wait:*')


def one(conn, rid):
    return dict(conn.execute('SELECT * FROM receipts WHERE runid = ?', (rid,)).fetchone())


def note(conn, rid, kind):
    got = conn.execute('SELECT v FROM sweepmeta WHERE k = ?', ('replaced:%s|%s' % (rid, kind),)).fetchone()
    return json.loads(got[0]) if got else None


def outcome(conn, rid, kind):
    n = note(conn, rid, kind)
    return n['outcome'] if n else None


def frozen(H):
    """Everything a replacement must leave alone: every receipt row and key sighting."""
    return ([tuple(r) for r in H.conn.execute('SELECT * FROM receipts ORDER BY runid')], keys(H.conn))


def rec_text(rid, packets=T, **kw):
    import test_reccheck as fx
    lines = fx.build(packets=packets, sweep=600, cmdseq=1000, **kw)   # P1872: the shape anchored_pair records
    return ('\n'.join(('runid ' + rid) if l.startswith('runid ') else l for l in lines) + '\n').encode('utf-8')


def anchored_pair(rid, journal_fault=False):
    """P1872: a numbered, turning recording, its view and the journal that describes it (angles can read OK only
    on a journal anchor that held).  journal_fault breaks one view record's counts: hidcheck faults the journal."""
    if suite.TOOLS not in sys.path:
        sys.path.insert(0, suite.TOOLS)
    import test_reccheck as fx
    lines = [('runid ' + rid) if l.startswith('runid ') else l for l in fx.build(packets=T, sweep=600, cmdseq=1000)]
    vlines = fx.view_for(lines)
    hid = fx.journal_for(lines, vlines)
    if journal_fault:
        k = hid.index('\nv ', hid.index('\nv ', len(hid) // 2) + 1)
        hid = hid[:k] + '\nv 30 7' + hid[hid.index(' ', k + 7):]
    return '\n'.join(lines) + '\n', '\n'.join(vlines) + '\n', hid.encode('utf-8')


def add_receipt(H, rid, ticks=T, journal_fault=False, missing_rec=False, missing_view=False, mapname=MAP,
                tamper=False):
    rec, view, hid = anchored_pair(rid, journal_fault)
    rc = suite.with_rec(H.surfd, H.sweep, rid, rec, mapname=mapname)
    recpath = os.path.join(rc.GAME, 'data', 'evidence', mapname, rid + '.rec')
    age(recpath, H.old)
    rp, _pub = suite.make_receipt(H.surfd.EVIDENCE_DIR, rid, mapname=mapname, age=H.old, hid=hid,
                                  view=view.encode('utf-8'), tamper=tamper)
    if ticks != -1:     # a kept finish (or 0, an abandon): the receipt signs it, the server counted it
        text = open(rp, encoding='utf-8').read()
        put(rp, resign(text.replace('signed ticks -1', 'signed ticks %d' % ticks)
                           .replace('svticks -1', 'svticks %d' % ticks)).encode('utf-8'))
        age(rp, H.old)
    if missing_rec:
        os.remove(recpath)
    if missing_view:
        os.remove(rp[:-5] + '.view')
    replay = suite.add_replay(H.conn, H.runs, MAP, '0000%d_p-2c8f36b6_run.rec' % len(H.files))
    H.conn.execute("UPDATE replays SET runid = ?, player = 'alice' WHERE id = ?", (rid, replay))
    H.conn.commit()
    H.rc = rc
    H.files[rid] = dict(rcpt=rp, view=rp[:-5] + '.view', hid=rp[:-5] + '.hid', rec=recpath, replay=replay,
                        bytes=dict(view=view.encode('utf-8'), hid=hid, rec=rec.encode('utf-8')))
    return H.files[rid]


def home(rids, **kw):
    surfd, sweep, runs = suite.fresh()
    sweep.TOOLS = suite.TOOLS
    now = int(time.time())
    H = types.SimpleNamespace(surfd=surfd, sweep=sweep, runs=runs, conn=surfd.connect(), now=now,
                              old=now - surfd.JOURNAL_WAIT - surfd.EVIDENCE_SETTLE - 60, files={}, rc=None)
    for rid in rids:
        add_receipt(H, rid, **kw)
    check('initial full reads ACT', sweep.receipt_step(H.conn, now=now), (len(rids), 0))
    partial = kw.get('missing_rec') or kw.get('missing_view')
    for rid in rids:
        r = one(H.conn, rid)
        # P1872: angles read OK only over a journal hidcheck passes, so a faulty journal leaves them BLIND.
        check(rid + ': CONTROL every source judged', (r['verdict'], r['angles'], r['journal']),
              ('VALID', '' if partial else 'BLIND' if kw.get('journal_fault') else 'OK',
               'FAULT' if kw.get('journal_fault') else 'OK'))
        want = [k for k in ('hid', 'rec', 'view') if not (k == 'rec' and kw.get('missing_rec'))
                and not (k == 'view' and kw.get('missing_view'))]
        check(rid + ': each checked source has a print', sorted(prints(H.conn, rid)), want)
    return H


def at(H, k):
    """A step time past the settle window of a file written now."""
    return H.now + H.surfd.EVIDENCE_SETTLE + 60 * k


def recnote(what, signed='400 ticks'):
    return ("replaced after it was checked: %s vs the receipt's %s; equal ticks do not prove the same finish"
            % (what, signed))


def replacement(kind, f, rid):
    if kind == 'view':
        return b'not the signed view\n'
    if kind == 'hid':
        return suite._journal_text(break_pitch=True).encode('utf-8') + b'\n'
    # The reviewer's probe: claims the signed finish, states another session's nonce.
    return f['bytes']['rec'].replace(b'\nbegin', b'\nnonce ' + b'0' * 32 + b'\nbegin', 1)


def control(rc, f, kind):
    """The actual readers on the current files: what an inspection of this source finds."""
    r = rc.read(f['rcpt'])
    if kind == 'hid':
        rc.join_hid(r)
        rc.join_uploaded(r, {'view': True})
    elif kind == 'view':
        rc.join_uploaded(r, {'hid': True})
    else:
        rc.join_rec(r)
        rc.join_ticks(r)
        rc.join_uploaded(r, {'hid': True})
        rc.join_angles(r, {})
    return r


@contextlib.contextmanager
def watched(H):
    with mock.patch.object(H.sweep, 'read_receipt', wraps=H.sweep.read_receipt) as entry, \
            mock.patch.object(H.rc, 'read', wraps=H.rc.read) as reads, \
            mock.patch.object(H.sweep, '_hash_print', create=True,     # absent before P1873 round 2
                              wraps=getattr(H.sweep, '_hash_print', lambda p: None)) as hashes:
        yield types.SimpleNamespace(entry=entry, reads=reads, hashes=hashes)


def kwargs(entry):
    return entry.call_args.kwargs if entry.call_args else {}


def mode(entry):
    return [m for m in ('view_only', 'journal_only', 'rec_only') if kwargs(entry).get(m)]


def step(H, k, limit=200, err=None):
    with contextlib.redirect_stderr(err if err is not None else io.StringIO()):
        return H.sweep.receipt_step(H.conn, limit=limit, now=at(H, k))


def eio_on(*paths):
    real_open = builtins.open

    def fail(p, *args, **kwargs):
        if p in paths:
            raise OSError(5, 'synthetic I/O error')
        return real_open(p, *args, **kwargs)
    return mock.patch('builtins.open', side_effect=fail)


class TailError:
    """A handle whose header lines read and whose body read fails (as in test_receipt_late_rec)."""
    def __init__(self, fh): self.fh = fh
    def __enter__(self): return self
    def __exit__(self, *args): return self.fh.__exit__(*args)
    def __iter__(self): return iter(self.fh)
    def __getattr__(self, attr): return getattr(self.fh, attr)
    def read(self, *args): raise OSError(5, 'Input/output error')


def admin_notes(H, rid):
    import admin
    return admin.receipt_for(H.conn, H.files[rid]['replay'], rid)['replaced']


def case_units():
    sweep = suite.fresh()[1]
    st = types.SimpleNamespace(st_size=5, st_mtime_ns=10, st_ctime_ns=20, st_ino=30)
    for term in ('st_size', 'st_mtime_ns', 'st_ctime_ns', 'st_ino'):
        moved = types.SimpleNamespace(**dict(vars(st), **{term: getattr(st, term) + 1}))
        check('print: %s moves it' % term, sweep.stat_print(moved) != sweep.stat_print(st), True)
    d = os.path.join(os.environ['SURFD_HOME'], 'units')
    os.makedirs(d)
    path = os.path.join(d, 'x.view')
    put(path, b'abcde')
    base = path[:-5]
    fake = lambda data: types.SimpleNamespace(recpath=None, recdata=None, file_bytes={path: data})
    got = sweep._checked_sources(fake(b'abcde'), base, ('view',), {path: os.stat(path)})
    check('checked: CONTROL stable capture keeps its stat and digest',
          got['view'][1:3], (hashlib.sha256(b'abcde').hexdigest(), sweep.stat_print(os.stat(path))))
    got = sweep._checked_sources(fake(b'ab'), base, ('view',), {path: os.stat(path)})
    check('checked: bytes not the stat\'s size print 0', got['view'][2], 0)
    before = {path: os.stat(path)}
    put(path, b'abcdef')
    check('checked: file changed during the read prints 0',
          sweep._checked_sources(fake(b'abcde'), base, ('view',), before)['view'][2], 0)
    check('hash: CONTROL a stable file hashes', sweep._hash_print(path)[0], hashlib.sha256(b'abcdef').hexdigest())
    real_fstat, real_stat = os.fstat, os.stat
    calls = []

    def moving_fstat(fd):
        calls.append(fd)
        st = real_fstat(fd)
        return st if len(calls) == 1 else types.SimpleNamespace(**{a: getattr(st, a) for a in (
            'st_dev', 'st_size', 'st_mtime_ns', 'st_ctime_ns', 'st_mode')}, st_ino=st.st_ino + 1)

    with mock.patch.object(sweep.os, 'fstat', side_effect=moving_fstat):
        check('hash: a file that moves while hashed is unknown', sweep._hash_print(path), None)
    with mock.patch.object(sweep.os, 'stat', side_effect=lambda p: types.SimpleNamespace(
            **{a: getattr(real_stat(p), a) for a in ('st_dev', 'st_size', 'st_mtime_ns', 'st_ctime_ns',
                                                     'st_mode')}, st_ino=real_stat(p).st_ino + 1)):
        check('hash: a path that no longer names the hashed file is unknown', sweep._hash_print(path), None)
    conn = sqlite3.connect(':memory:')
    conn.execute('CREATE TABLE sweepmeta (k TEXT PRIMARY KEY, v INTEGER NOT NULL)')
    entry = {'view': (path, 'd' * 64, 7, 0.0)}
    sweep.keep_prints(conn, 'map/x.rcpt', entry)
    sweep.keep_prints(conn, 'ma|p/x.rcpt', entry)
    check("keys: CONTROL stored; a '|' map dir is not watched",
          [r[0] for r in conn.execute('SELECT k FROM sweepmeta')], ['receipt_print:map/x.rcpt|' + 'd' * 64 + '|view'])


def case_replaced_notes():
    for kind in ('view', 'hid', 'rec'):
        rid = '20261129-000601-0'
        H = home([rid])
        f = H.files[rid]
        try:
            before = frozen(H)
            put(f[kind], replacement(kind, f, rid))
            new_sha = hashlib.sha256(replacement(kind, f, rid)).hexdigest()
            ctl = control(H.rc, f, kind)
            check(kind + ': CONTROL the readers fault the replaced bytes', bool(ctl.faults), True)
            with watched(H) as w:
                got = H.sweep.receipt_step(H.conn, now=H.now + 60)
            check(kind + ': unsettled write is not even hashed', (got, w.hashes.call_count, w.reads.call_count),
                  ((0, 0), 0, 0))
            err = io.StringIO()
            with watched(H) as w:
                got = step(H, 1, err=err)
            # A .rec is described, not read: equal ticks do not prove the same finish.
            want_mode = {'view': ['view_only'], 'hid': ['journal_only'], 'rec': []}[kind]
            check(kind + ': inspected alone, nothing counted as a read',
                  (got, w.reads.call_count, mode(w.entry)), ((0, 0), 0 if kind == 'rec' else 1, want_mode))
            check(kind + ': receipt row and key sightings byte-identical', frozen(H), before)
            want = recnote('finish 400 ticks') if kind == 'rec' else 'differs from the signed digest'
            n = note(H.conn, rid, kind) or {}
            check(kind + ': host-integrity note', (n.get('source'), n.get('outcome'), n.get('new', {}).get('sha256'),
                  n.get('old', {}).get('sha256') == prints(H.conn)[kind][0], n.get('at', '')[-1:]),
                  (kind, want, new_sha, True, 'Z'))
            check(kind + ': one log line', err.getvalue().count('replaced after it was checked (server-side)'), 1)
            check(kind + ': admin JSON carries the note', [(a['source'], a['outcome']) for a in admin_notes(H, rid)],
                  [(kind, want)])
            with watched(H) as w:
                got = step(H, 2)
            check(kind + ': inspected once', (got, w.hashes.call_count, w.reads.call_count), ((0, 0), 0, 0))
        finally:
            restore_game(H.rc)
            H.conn.close()


def case_later_finishes():
    rid = '20261129-000602-0'
    abandon = lambda f: f['bytes']['rec'].replace(b'\nend ', b'\nabandon 400\nend ', 1)
    for label, ticks, new, reader, want in (
            ('later finish', T, lambda f: rec_text(rid, packets=500), 'FAULT',
             recnote('a different finish or abandon (500 ticks)')),
            ('same-tick finish, other session nonce', T, lambda f: replacement('rec', f, rid), 'FAULT',
             recnote('finish 400 ticks')),
            ('forged rec with a bad line', T, lambda f: f['bytes']['rec'].replace(
                b'\nin 0 ', b'\n0.0100 0.00 0.00 64.00 x\nin 0 ', 1), 'unreadable', recnote('no readable finish')),
            ('abandon row', T, abandon, 'clean', recnote('an abandon row (400 ticks)')),
            ('unkept receipt', -1, lambda f: replacement('rec', f, rid), 'FAULT',
             recnote('a different finish or abandon (400 ticks)', 'unkept (-1)')),
            ('abandon receipt (ticks 0)', 0, lambda f: rec_text(rid, packets=0), 'FAULT',
             recnote('finish 0 ticks', 'abandon (0)')),
            ('no finish', T, lambda f: rec_text(rid, inend=False), 'unreadable', recnote('no readable finish')),
            ('another run', T, lambda f: rec_text('20261129-000699-0'), 'none', None)):
        H = home([rid], ticks=ticks)
        f = H.files[rid]
        try:
            before = frozen(H)
            data = new(f)
            put(f['rec'], data)
            ctl = control(H.rc, f, 'rec')
            state = ('none' if ctl.recpath is None else 'FAULT' if ctl.faults or ctl.angles == 'FAULT'
                     else 'unreadable' if not H.rc.recording_report(ctl).ok else 'clean')
            check(label + ': CONTROL what the readers say of it', state, reader)
            with watched(H) as w:
                got = step(H, 1)
            check(label + ': described without the reader; row and keys byte-identical',
                  (got, w.reads.call_count, frozen(H)), ((0, 0), 0, before))
            check(label + ': note says what it is', outcome(H.conn, rid, 'rec'), want)
        finally:
            restore_game(H.rc)
            H.conn.close()
    H = home([rid])
    f = H.files[rid]
    try:
        before = frozen(H)
        put(f['rec'], rec_text(rid, packets=500))
        put(f['view'], replacement('view', f, rid))
        for i in (1, 2):
            step(H, i, limit=1)
        check('view after a later finish: two notes, no receipt change',
              (outcome(H.conn, rid, 'rec'), outcome(H.conn, rid, 'view'), frozen(H)),
              (recnote('a different finish or abandon (500 ticks)'), 'differs from the signed digest', before))
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_own_findings():
    # A receipt whose signature does not verify, read first with the wrong view: the
    # signed view arriving later is described by its own join, not by the receipt's faults.
    rid = '20261129-000619-0'
    H = home([])
    try:
        f = add_receipt(H, rid, ticks=-1, tamper=True)
        put(f['view'], b'the wrong view first\n')
        age(f['view'], H.old)
        check('own: CONTROL the receipt is a FAULT for its signature', (step(H, 0), one(H.conn, rid)['sig']), ((1, 1), 0))
        before = frozen(H)
        put(f['view'], f['bytes']['view'])
        step(H, 1)
        check('own: the view note is the view\'s own finding', (outcome(H.conn, rid, 'view'), frozen(H)),
              ('matches the signed digest', before))
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_same_bytes():
    for kind in ('view', 'hid', 'rec'):
        for how in ('touch', 'copy', 'rewrite', 'restore', 'link'):
            rid = '20261129-000603-0'
            H = home([rid])
            f = H.files[rid]
            label = '%s/%s' % (kind, how)
            try:
                before, (digest, v) = frozen(H), prints(H.conn).get(kind, ('', 0))
                if how == 'touch':
                    age(f[kind], H.old + 11)
                elif how == 'rewrite':
                    put(f[kind], f['bytes'][kind])
                elif how == 'link':     # what KEEP does (Patch 425): ctime moves, bytes do not
                    os.link(f[kind], f[kind] + '.keep')
                else:
                    if how == 'restore':
                        put(f[kind], replacement(kind, f, rid))
                    put(f[kind] + '.tmp', f['bytes'][kind])
                    os.replace(f[kind] + '.tmp', f[kind])
                with watched(H) as w:
                    got = step(H, 1)
                check(label + ': hashed, same bytes, nothing read', (got, w.hashes.call_count, w.reads.call_count),
                      ((0, 0), 1, 0))
                after = prints(H.conn).get(kind, ('', v))
                check(label + ': no note, no change but the print',
                      (frozen(H), note(H.conn, rid, kind), after[0], after[1] != v), (before, None, digest, True))
                with watched(H) as w:
                    got = step(H, 2)
                check(label + ': settled', (got, w.hashes.call_count), ((0, 0), 0))
            finally:
                restore_game(H.rc)
                H.conn.close()
    rid = '20261129-000603-0'
    H = home([rid])
    f = H.files[rid]
    try:
        before = frozen(H)
        put(f['view'], replacement('view', f, rid))
        step(H, 1)
        put(f['view'], f['bytes']['view'])
        step(H, 2)
        check('restored after a replacement: the note says so', (outcome(H.conn, rid, 'view'), frozen(H)),
              ('the file matches the checked bytes again', before))
        noted = note(H.conn, rid, 'view')
        os.chmod(f['view'], 0o600)          # a stat-only change to a noted file
        with watched(H) as w:
            step(H, 3)
        check('noted, then a stat-only change: hashed, no reader, note kept', (w.hashes.call_count, w.reads.call_count,
              note(H.conn, rid, 'view')), (1, 0, noted))
        put(f['view'], replacement('view', f, rid))
        step(H, 4)
        noted = note(H.conn, rid, 'view')
        os.link(f['view'], f['view'] + '.keep')
        with watched(H) as w:
            step(H, 5)
        check('a noted replacement then KEEP-linked: no reader, note kept', (w.hashes.call_count, w.reads.call_count,
              note(H.conn, rid, 'view'), noted['outcome']), (1, 0, noted, 'differs from the signed digest'))
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_ctime_and_time():
    rid = '20261129-000604-0'
    H = home([rid])
    f = H.files[rid]
    try:
        st = os.stat(f['view'])
        data = bytearray(f['bytes']['view'])
        data[0] ^= 1
        with open(f['view'], 'r+b') as fh:     # in place, same size, mtime put back
            fh.write(bytes(data))
        os.utime(f['view'], ns=(st.st_atime_ns, st.st_mtime_ns))
        now_st = os.stat(f['view'])
        check('ctime: CONTROL only ctime differs',
              (now_st.st_size, now_st.st_mtime_ns, now_st.st_ino, now_st.st_ctime_ns != st.st_ctime_ns),
              (st.st_size, st.st_mtime_ns, st.st_ino, True))
        step(H, 1)
        check('ctime: in-place rewrite is inspected', outcome(H.conn, rid, 'view'), 'differs from the signed digest')
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([rid])
    f = H.files[rid]
    try:
        put(f['view'], replacement('view', f, rid))
        age(f['view'], H.now + 10 * 86400)
        step(H, 1)
        check('future mtime: settles by ctime', outcome(H.conn, rid, 'view'), 'differs from the signed digest')
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([rid])
    f = H.files[rid]
    try:
        put(f['view'], replacement('view', f, rid))
        real_join = H.rc.join_uploaded

        def swap_after_capture(r, want):
            real_join(r, want)
            put(f['view'], b'yet another view\n')

        with mock.patch.object(H.rc, 'join_uploaded', side_effect=swap_after_capture) as joined:
            step(H, 1)
        check('torn: inspected, no note, marked for another try',
              (joined.call_count, note(H.conn, rid, 'view'), value(H.conn, 'view')), (1, None, -1))
        step(H, 2)
        check('torn: the settled bytes are noted next pass', outcome(H.conn, rid, 'view'), 'differs from the signed digest')
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_absence():
    rid = '20261129-000605-0'
    H = home([rid])
    f = H.files[rid]
    try:
        before = frozen(H)
        put(f['rec'], replacement('rec', f, rid))
        step(H, 1)
        check('prune: CONTROL replaced rec noted', outcome(H.conn, rid, 'rec'), recnote('finish 400 ticks'))
        os.remove(f['rec'])
        with watched(H) as w:
            got = step(H, 2)
        check('prune: a missing rec is not looked at', (got, w.hashes.call_count, w.reads.call_count), ((0, 0), 0, 0))
        put(f['rec'], f['bytes']['rec'])
        step(H, 3)
        check('prune: the original back is noted as such', (outcome(H.conn, rid, 'rec'), frozen(H)),
              ('the file matches the checked bytes again', before))
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_bounds():
    a, b = '20261129-000606-0', '20261129-000607-0'
    H = home([a, b])
    try:
        for rid in (a, b):
            put(H.files[rid]['view'], replacement('view', H.files[rid], rid))
        reads = []
        for i in range(3):
            with watched(H) as w:
                step(H, i + 1, limit=1)
            reads.append(w.reads.call_count)
        check('bound: one attempt a pass, both reached', (reads, outcome(H.conn, a, 'view') is not None,
              outcome(H.conn, b, 'view') is not None), ([1, 1, 0], True, True))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([a, b])
    try:
        for rid in (a, b):
            put(H.files[rid]['view'], replacement('view', H.files[rid], rid))
        hashed, reads = [], []
        with eio_on(H.files[a]['view']):
            for i in range(3):
                with watched(H) as w:
                    step(H, i + 1, limit=1)
                hashed.append(w.hashes.call_count)
                reads.append(w.reads.call_count)
        check('io: one attempt a pass; the unreadable one is not read', (hashed, reads), ([1, 1, 1], [0, 1, 0]))
        check('io: the other is not starved', (note(H.conn, a, 'view'), outcome(H.conn, b, 'view')),
              (None, 'differs from the signed digest'))
        step(H, 4)
        check('io: error removal ACTS', outcome(H.conn, a, 'view'), 'differs from the signed digest')
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([a])
    try:
        before = frozen(H)
        put(H.files[a]['view'], replacement('view', H.files[a], a))
        err = io.StringIO()
        hashed = 0
        with eio_on(H.files[a]['view']):
            for i in range(H.sweep.REPLACE_TRIES + 2):
                with watched(H) as w:
                    step(H, i + 1, err=err)
                hashed += w.hashes.call_count
        check('tries: bounded, then noted as not inspected, said once',
              (hashed, err.getvalue().count('not inspected after'), outcome(H.conn, a, 'view'), frozen(H)),
              (H.sweep.REPLACE_TRIES, 1, 'replaced; not inspected after %d tries (unreadable or changing)'
               % H.sweep.REPLACE_TRIES, before))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([a])
    f = H.files[a]
    try:
        before = frozen(H)
        put(f['rec'], replacement('rec', f, a))
        reads = 0
        with eio_on(f['view']):
            for i in range(H.sweep.REPLACE_TRIES + 2):
                with watched(H) as w:
                    step(H, i + 1)
                reads += w.reads.call_count
        check('rec + unreadable view: the .rec is described alone, once',
              (reads, outcome(H.conn, a, 'rec'), frozen(H)), (0, recnote('finish 400 ticks'), before))
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_failure_paths():
    rid = '20261129-000616-0'

    def armed():
        H = home([rid])
        f = H.files[rid]
        put(f['view'], replacement('view', f, rid))
        return H, f

    H, f = armed()
    try:
        with mock.patch.object(H.sweep, 'read_receipt', return_value=None):
            step(H, 1)
        check('unread inspection counts a try', (value(H.conn, 'view'), note(H.conn, rid, 'view')), (-1, None))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H, f = armed()
    try:
        suite.make_receipt(H.surfd.EVIDENCE_DIR, rid, age=H.old,       # another key; the .hid left alone
                           view=replacement('view', f, rid), seed=bytes([2] * 32))
        err = io.StringIO()
        step(H, 1, err=err)
        check('identity change counts a try', ('receipt identity changed' in err.getvalue(), value(H.conn, 'view')),
              (True, -1))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H, f = armed()
    try:
        real = H.sweep._hash_print
        with mock.patch.object(H.sweep, '_hash_print', side_effect=lambda p: real(p)[:2] + (float('inf'),)), \
                mock.patch.object(H.rc, 'read', wraps=H.rc.read) as reads:
            step(H, 1)
        check('changed again since the due check: not read, a try', (reads.call_count, value(H.conn, 'view')), (0, -1))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H, f = armed()
    try:
        real = H.sweep.read_receipt

        def unsettled(*args, **kw):
            got = real(*args, **kw)
            return got[:16] + ({k: v[:3] + (float('inf'),) for k, v in got[16].items()},) + got[17:]

        with mock.patch.object(H.sweep, 'read_receipt', side_effect=unsettled):
            step(H, 1)
        check('a source captured unsettled notes nothing', (note(H.conn, rid, 'view'), value(H.conn, 'view')), (None, -1))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H, f = armed()
    try:
        preset(H.conn, 'view', -(H.sweep.REPLACE_TRIES - 1))

        def vanish(*args, **kw):
            os.remove(f['view'])
            return None

        err = io.StringIO()
        with mock.patch.object(H.sweep, 'read_receipt', side_effect=vanish):
            step(H, 1, err=err)
        check('cap reached as the file goes: kept, no step failure',
              ('receipt step failed' in err.getvalue(), value(H.conn, 'view')), (False, -H.sweep.REPLACE_TRIES))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([rid])
    f = H.files[rid]
    try:
        put(f['rec'], replacement('rec', f, rid))
        real = H.sweep._hash_print
        with mock.patch.object(H.sweep, '_hash_print', side_effect=lambda p: ('f' * 64,) + real(p)[1:]):
            step(H, 1)
        check('rec bytes not the hashed ones: no note, a try', (note(H.conn, rid, 'rec'), value(H.conn, 'rec')), (None, -1))
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_turns():
    rid = '20261129-000608-0'
    H = home([rid])
    f = H.files[rid]
    try:
        for kind in ('view', 'hid'):
            put(f[kind], replacement(kind, f, rid))
        order = []
        # 'hid' sorts first, so a scheduler without turns would retry it forever.
        with eio_on(f['hid']):
            for i in range(2):
                with watched(H) as w:
                    step(H, i + 1, limit=1)
                order += [os.path.splitext(c.args[0])[1] for c in w.hashes.call_args_list]
        check('turns: unreadable hid first, then the view', (order, outcome(H.conn, rid, 'view')),
              (['.hid', '.view'], 'differs from the signed digest'))
        step(H, 3)
        check('turns: hid recovery; no turn key left', (outcome(H.conn, rid, 'hid'), meta(H.conn, 'receipt_turn:*')),
              ('differs from the signed digest', 0))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([rid])
    f = H.files[rid]
    try:
        for kind in ('view', 'hid'):
            put(f[kind], replacement(kind, f, rid))
        with eio_on(f['hid']):
            step(H, 1, limit=1)
        check('turn cleanup: CONTROL turn key written', meta(H.conn, 'receipt_turn:*'), 1)
        os.remove(f['hid'])
        os.remove(f['view'])        # nothing due now
        check('turn cleanup: a receipt no longer due drops its key', (step(H, 2), meta(H.conn, 'receipt_turn:*')),
              ((0, 0), 0))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([rid])
    f = H.files[rid]
    try:
        put(f['hid'], replacement('hid', f, rid))
        with eio_on(f['view']), watched(H) as w:
            step(H, 1)
        check('one file: unreadable unchanged view does not block the hid',
              (mode(w.entry), outcome(H.conn, rid, 'hid')), (['journal_only'], 'differs from the signed digest'))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([rid])
    f = H.files[rid]
    try:
        put(f['view'], replacement('view', f, rid))
        real_open = builtins.open
        tail = lambda p, *a, **k: TailError(real_open(p, *a, **k)) if p == f['rec'] else real_open(p, *a, **k)
        with mock.patch('builtins.open', side_effect=tail):
            control_r = H.rc.read(f['rcpt'])
            H.rc.join_rec(control_r)
            check('one file: CONTROL the .rec body read fails', control_r.ioerror, True)
            step(H, 1)
        check('one file: an unreadable .rec does not block the view', outcome(H.conn, rid, 'view'),
              'differs from the signed digest')
    finally:
        restore_game(H.rc)
        H.conn.close()


def preset_turn(H, f, v=1):
    H.conn.execute('INSERT OR REPLACE INTO sweepmeta (k, v) VALUES (?, ?)',
                   ('receipt_turn:' + os.path.relpath(f['rcpt'], H.surfd.EVIDENCE_DIR), v))
    H.conn.commit()


def clean_variant(f):
    """Different bytes, same finish, still a clean pair."""
    return f['bytes']['rec'].replace(b'owner Nobody', b'owner Somebody')


def case_arrivals():
    rid = '20261129-000609-0'
    H = home([rid], missing_view=True)
    f = H.files[rid]
    try:
        check('arrival: CONTROL missing view captured', meta(H.conn, 'receipt_view_wait:*'), 1)
        put(f['view'], f['bytes']['view'])
        put(f['rec'], clean_variant(f))
        preset_turn(H, f)
        turns = []
        for i in (1, 2):
            with watched(H) as w:
                step(H, i, limit=1)
            turns.append((w.hashes.call_count, mode(w.entry)))
        check('arrival: inspection turn first, then the arrival', turns, [(1, []), (0, ['view_only'])])
        check('arrival: the arrival still records its pair; the inspection only noted',
              (row(H.conn)['angles'], waits(H.conn), outcome(H.conn, rid, 'rec')), ('OK', 0, recnote('finish 400 ticks')))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([rid])
    f = H.files[rid]
    try:
        os.remove(f['rec'])
        H.sweep.mark_receipts_stale(H.conn)
        check('same source: CONTROL full reread captures the missing rec', (step(H, 0), waits(H.conn)), ((1, 0), 1))
        put(f['rec'], clean_variant(f))
        preset_turn(H, f)
        reads = []
        for i in (1, 2):
            with watched(H) as w:
                step(H, i, limit=1)
            reads.append(w.reads.call_count)
        check('same source: an arrival is not also a replacement', (reads, note(H.conn, rid, 'rec')), ([1, 0], None))
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_one_rec_print():
    rid = '20261129-000610-0'
    H = home([rid])
    f = H.files[rid]
    try:
        put(os.path.join(H.rc.GAME, 'data', 'runs', MAP, 'main', '0000400_kept_run.rec'), f['bytes']['rec'])
        put(f['rec'], rec_text(rid, packets=500))      # the evidence copy: a later finish
        H.sweep.mark_receipts_stale(H.conn)
        check('one rec: CONTROL the full reread joins the kept signed finish', step(H, 0), (1, 0))
        check('one rec: its print is that file alone', (meta(H.conn, 'receipt_print:*|rec:*'),
              meta(H.conn, 'receipt_print:*|rec:*0000400_kept_run.rec')), (1, 1))
        with watched(H) as w:
            step(H, 1)
        check('one rec: the rewritten evidence copy is no longer watched', (w.hashes.call_count, note(H.conn, rid, 'rec')),
              (0, None))
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_headers():
    rid = '20261129-000612-0'
    H = home([rid])
    f = H.files[rid]
    try:
        put(f['rec'], rec_text('20261129-000699-0'))
        with watched(H) as w, mock.patch.object(H.sweep, '_rec_head_runid', wraps=H.sweep._rec_head_runid) as heads:
            step(H, 1)
        check('header: another run\'s rec is not hashed', (w.hashes.call_count, heads.call_count), (0, 1))
        with mock.patch.object(H.sweep, '_rec_head_runid', wraps=H.sweep._rec_head_runid) as heads:
            step(H, 2)
        check('header: and not looked at again', (heads.call_count, note(H.conn, rid, 'rec')), (0, None))
    finally:
        restore_game(H.rc)
        H.conn.close()
    for whose in ('other', 'this'):
        H = home([rid])
        f = H.files[rid]
        try:
            long_head = b''.join(b'note%d x\n' % i for i in range(70))
            data = (rec_text('20261129-000699-0') if whose == 'other' else replacement('rec', f, rid))
            put(f['rec'], data.replace(b'begin\n', long_head + b'begin\n', 1))
            check(whose + ': CONTROL the hint cannot tell', H.sweep._rec_head_runid(f['rec']), None)
            hashed = []
            for i in (1, 2):
                with watched(H) as w:
                    step(H, i)
                hashed.append(w.hashes.call_count)
            check(whose + ': long header is inspected once', (hashed, outcome(H.conn, rid, 'rec')),
                  ([1, 0], None if whose == 'other' else recnote('finish 400 ticks')))
        finally:
            restore_game(H.rc)
            H.conn.close()


def case_scope():
    rid = '20261129-000613-0'
    H = home([rid])
    f = H.files[rid]
    try:
        os.remove(f['view'])
        os.mkdir(f['view'])
        with watched(H) as w:
            got = step(H, 1)
        check('scope: a directory is not a replacement', (got, w.hashes.call_count, value(H.conn, 'view') > 0),
              ((0, 0), 0, True))
        os.rmdir(f['view'])
        put(f['view'], replacement('view', f, rid))
        H.sweep.mark_receipts_stale(H.conn)
        with watched(H) as w:
            got = step(H, 2)
        check('scope: an operator reread is the full read, not an inspection',
              (got, mode(w.entry), kwargs(w.entry).get('replaced'), row(H.conn)['stale'], note(H.conn, rid, 'view')),
              ((1, 1), [], None, 0, None))
        check('scope: and records prints', sorted(prints(H.conn)), ['hid', 'rec', 'view'])
        H.conn.execute("DELETE FROM sweepmeta WHERE k GLOB 'receipt_print:*'")
        H.conn.commit()
        put(f['hid'], replacement('hid', f, rid))
        with watched(H) as w:
            got = step(H, 3)
        check('scope: no print (read before P1873) is not watched', (got, w.hashes.call_count), ((0, 0), 0))
        H.sweep.mark_receipts_stale(H.conn)
        step(H, 4)
        check('scope: CONTROL a full reread stored prints again', sorted(prints(H.conn)), ['hid', 'rec', 'view'])
        os.remove(f['rcpt'])
        step(H, 5)
        check('scope: reaped receipt drops its prints', prints(H.conn), {})
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([])
    try:
        add_receipt(H, rid, mapname='bhop|eazy')
        check("scope: CONTROL a '|' map dir receipt is read", step(H, 0), (1, 0))
        check("scope: and not watched", meta(H.conn, 'receipt_print:*'), 0)
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_order():
    a, b = '20261129-000614-0', '20261129-000615-0'
    H = home([a])
    try:
        put(H.files[a]['view'], replacement('view', H.files[a], a))
        step(H, 1, limit=0)         # queued first
        check('order: CONTROL queued', meta(H.conn, 'receipt_retry:*'), 1)
        add_receipt(H, b)
        with watched(H) as w:
            step(H, 2, limit=2)
        check('order: a fresh receipt goes before a watched inspection',
              [os.path.basename(c.args[0]) for c in w.entry.call_args_list], [b + '.rcpt', a + '.rcpt'])
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([a])
    try:
        put(H.files[a]['view'], replacement('view', H.files[a], a))
        step(H, 1, limit=0)
        fresh = ['20261129-000620-0', '20261129-000621-0']
        for rid in fresh:
            add_receipt(H, rid)
        with watched(H) as w:
            step(H, 2, limit=2)
        check('share: the watched one takes the last slot of the pass, not the first',
              [os.path.basename(c.args[0]) for c in w.entry.call_args_list], [fresh[0] + '.rcpt', a + '.rcpt'])
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([a])
    try:
        put(H.files[a]['view'], replacement('view', H.files[a], a))
        fails = [add_receipt(H, rid)['rcpt'] for rid in ('20261129-000617-0', '20261129-000618-0')]
        with eio_on(*fails):
            for i in range(3):
                step(H, i + 1, limit=2)
        check('share: failing work ahead does not starve the watched one', outcome(H.conn, a, 'view'),
              'differs from the signed digest')
    finally:
        restore_game(H.rc)
        H.conn.close()


def main():
    for case in (case_units, case_replaced_notes, case_later_finishes, case_own_findings, case_same_bytes,
                 case_ctime_and_time,
                 case_absence, case_bounds, case_failure_paths, case_turns, case_arrivals, case_one_rec_print,
                 case_headers, case_scope, case_order):
        print(case.__name__ + ':')
        try:
            case()
        except Exception as exc:
            check(case.__name__ + ' ran to completion', '%s: %s' % (type(exc).__name__, exc), 'no exception')
    print('\n%d failed' % len(suite.FAILED))
    return 1 if suite.FAILED else 0


if __name__ == '__main__':
    sys.exit(main())
