#!/usr/bin/env python3
"""P1873: a checked .view/.hid/.rec replaced after its read is read again, alone.

Signed temporary fixtures, no live evidence; independent rcptcheck reads are the
controls. A replacement can only add a FAULT. Not judged: the same bytes, a .rec
that does not claim the receipt's signed finish (the lobby rewrites it on a later
finish of the same runid), pruned, unsettled or torn files. Attempts stay bounded.
"""
import builtins
import contextlib
import hashlib
import io
import os
import sqlite3
import sys
import time
import types
from unittest import mock

import test_sweep as suite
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


def meta(conn, glob):
    return conn.execute('SELECT COUNT(*) FROM sweepmeta WHERE k GLOB ?', (glob,)).fetchone()[0]


def waits(conn):
    return meta(conn, 'receipt_view_wait:*') + meta(conn, 'receipt_rec_wait:*')


def one(conn, rid):
    return dict(conn.execute('SELECT * FROM receipts WHERE runid = ?', (rid,)).fetchone())


def rec_text(rid, packets=T, **kw):
    import test_reccheck as fx
    lines = fx.build(packets=packets, sweep=0.0, **kw)
    return ('\n'.join(('runid ' + rid) if l.startswith('runid ') else l for l in lines) + '\n').encode('utf-8')


def add_receipt(H, rid, ticks=T, journal_fault=False, missing_rec=False, missing_view=False, mapname=MAP):
    rec, view = suite.angle_pair(rid)
    rc = suite.with_rec(H.surfd, H.sweep, rid, rec, mapname=mapname)
    recpath = os.path.join(rc.GAME, 'data', 'evidence', mapname, rid + '.rec')
    age(recpath, H.old)
    hid = suite._journal_text(break_pitch=journal_fault).encode('utf-8')
    rp, _pub = suite.make_receipt(H.surfd.EVIDENCE_DIR, rid, mapname=mapname, age=H.old, hid=hid,
                                  view=view.encode('utf-8'))
    if ticks != -1:     # a kept finish: the receipt signs it and the server counted it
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
    H.files[rid] = dict(rcpt=rp, view=rp[:-5] + '.view', hid=rp[:-5] + '.hid', rec=recpath,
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
        check(rid + ': CONTROL every source judged', (r['verdict'], r['angles'], r['journal']),
              ('VALID', '' if partial else 'OK', 'FAULT' if kw.get('journal_fault') else 'OK'))
        want = [k for k in ('hid', 'rec', 'view') if not (k == 'rec' and kw.get('missing_rec'))
                and not (k == 'view' and kw.get('missing_view'))]
        check(rid + ': each checked source has a print', sorted(prints(H.conn, rid)), want)
    return H


def at(H, k):
    """A step time past the settle window of a file written now."""
    return H.now + H.surfd.EVIDENCE_SETTLE + 60 * k


def mark(ext, t0):
    return 'replaced %s read %s: ' % (ext, time.strftime('%Y-%m-%d %H:%MZ', time.gmtime(t0)))


def replacement(kind, f, rid):
    if kind == 'view':
        return b'not the signed view\n'
    if kind == 'hid':
        return suite._journal_text(break_pitch=True).encode('utf-8') + b'\n'
    # claims the signed finish, states a nonce the receipt did not sign
    return f['bytes']['rec'].replace(b'\nbegin', b'\nnonce ' + b'0' * 32 + b'\nbegin', 1)


def control(rc, f, kind):
    """The actual readers on the current files: what judging this source finds."""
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
    conn = sqlite3.connect(':memory:')
    conn.execute('CREATE TABLE sweepmeta (k TEXT PRIMARY KEY, v INTEGER NOT NULL)')
    entry = {'view': (path, 'd' * 64, 7, 0.0)}
    sweep.keep_prints(conn, 'map/x.rcpt', entry)
    sweep.keep_prints(conn, 'ma|p/x.rcpt', entry)
    check("keys: CONTROL stored; a '|' map dir is not watched",
          [r[0] for r in conn.execute('SELECT k FROM sweepmeta')], ['receipt_print:map/x.rcpt|' + 'd' * 64 + '|view'])


def case_replaced_faults():
    for kind in ('view', 'hid', 'rec'):
        rid = '20261129-000601-0'
        H = home([rid])
        f = H.files[rid]
        try:
            before, before_keys = row(H.conn), keys(H.conn)
            put(f[kind], replacement(kind, f, rid))
            ctl = control(H.rc, f, kind)
            check(kind + ': CONTROL replaced bytes are a fault to the readers', bool(ctl.faults), True)
            with watched(H) as w:
                got = H.sweep.receipt_step(H.conn, now=H.now + 60)
            check(kind + ': unsettled write is not even hashed', (got, w.hashes.call_count, w.reads.call_count),
                  ((0, 0), 0, 0))
            err = io.StringIO()
            with watched(H) as w:
                got = step(H, 1, err=err)
            want_mode = {'view': 'view_only', 'hid': 'journal_only', 'rec': 'rec_only'}[kind]
            check(kind + ': settled replacement re-read ACTS, that source alone',
                  (got, w.reads.call_count, mode(w.entry), (kwargs(w.entry).get('replaced') or '').split(':')[0]),
                  ((1, 1), 1, [want_mode], kind))
            m = mark('.' + kind, at(H, 1))
            expected = dict(before, verdict='FAULT', reason=(m + ctl.faults[0])[:300])
            after = row(H.conn)
            if kind == 'hid':
                check('hid: journal FAULT says a replacement read made it',
                      after['journal_reason'].startswith(m + 'not the journal the receipt signed'), True)
                expected.update(journal='FAULT', journal_reason=after['journal_reason'],
                                journal_metrics=after['journal_metrics'])
            elif ctl.angles == 'FAULT':
                expected.update(angles='FAULT', angles_reason=(m + ctl.angles_detail)[:1000])
            check(kind + ': only the FAULT moved, marked; at/keys/waits kept',
                  (after, keys(H.conn), waits(H.conn)), (expected, before_keys, 0))
            check(kind + ': logged', ('%s: %s FAULT' % (rid, m.rstrip(': '))) in err.getvalue(), True)
            with watched(H) as w:
                got = step(H, 2)
            check(kind + ': read once, then settled', (got, w.hashes.call_count, w.reads.call_count),
                  ((0, 0), 0, 0))
        finally:
            restore_game(H.rc)
            H.conn.close()


def case_refinish_not_judged():
    rid = '20261129-000602-0'
    for variant in ('later finish', 'unkept receipt', 'no finish'):
        H = home([rid], ticks=-1 if variant == 'unkept receipt' else T)
        f = H.files[rid]
        try:
            before, before_keys = row(H.conn), keys(H.conn)
            new = (rec_text(rid, packets=500) if variant == 'later finish'
                   else rec_text(rid, inend=False) if variant == 'no finish' else replacement('rec', f, rid))
            put(f['rec'], new)
            ctl = control(H.rc, f, 'rec')
            check(variant + ': CONTROL judging this .rec would FAULT', bool(ctl.faults or ctl.angles == 'FAULT'
                  or variant == 'no finish'), True)
            err = io.StringIO()
            with watched(H) as w:
                got = step(H, 1, err=err)
            check(variant + ': looked at, not judged', (got, w.reads.call_count, row(H.conn), keys(H.conn)),
                  ((0, 0), 1, before, before_keys))
            check(variant + ': said so', 'replaced .rec not judged' in err.getvalue(), True)
            check(variant + ': print now names these bytes', prints(H.conn).get('rec', ('',))[0],
                  hashlib.sha256(new).hexdigest())
            with watched(H) as w:
                got = step(H, 2)
            check(variant + ': not looked at again', (got, w.hashes.call_count, w.reads.call_count), ((0, 0), 0, 0))
        finally:
            restore_game(H.rc)
            H.conn.close()
    # A view re-read must not join a .rec rewritten by a later finish.
    H = home([rid])
    f = H.files[rid]
    try:
        put(f['rec'], rec_text(rid, packets=500))
        put(f['view'], replacement('view', f, rid))
        ctl = control(H.rc, f, 'view')
        for i in (1, 2):
            step(H, i, limit=1)
        after = row(H.conn)
        check('view after a later finish: FAULT for the view digest alone',
              (after['verdict'], after['reason'], after['angles']),
              ('FAULT', (mark('.view', at(H, 2)) + ctl.faults[0])[:300], 'OK'))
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
                before, before_keys, (digest, value) = row(H.conn), keys(H.conn), prints(H.conn).get(kind, ('', 0))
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
                check(label + ': hashed, same bytes, not judged', (got, w.hashes.call_count, w.reads.call_count),
                      ((0, 0), 1, 0))
                check(label + ': nothing changed but the print', (row(H.conn), keys(H.conn), waits(H.conn),
                      prints(H.conn).get(kind, ('', value))[0], prints(H.conn).get(kind, ('', value))[1] != value),
                      (before, before_keys, 0, digest, True))
                with watched(H) as w:
                    got = step(H, 2)
                check(label + ': settled', (got, w.hashes.call_count), ((0, 0), 0))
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
        check('ctime: in-place rewrite is read and FAULTs', step(H, 1), (1, 1))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([rid])
    f = H.files[rid]
    try:
        put(f['view'], replacement('view', f, rid))
        age(f['view'], H.now + 10 * 86400)
        check('future mtime: settles by ctime and FAULTs', step(H, 1), (1, 1))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([rid])
    f = H.files[rid]
    try:
        before = row(H.conn)
        put(f['view'], replacement('view', f, rid))
        real_join = H.rc.join_uploaded

        def swap_after_capture(r, want):
            real_join(r, want)
            put(f['view'], b'yet another view\n')

        with mock.patch.object(H.rc, 'join_uploaded', side_effect=swap_after_capture) as joined:
            got = step(H, 1)
        check('torn: the read ran, its FAULT is not stored', (got, joined.call_count, row(H.conn)),
              ((0, 0), 1, before))
        check('torn: marked for another try', prints(H.conn).get('view', ('', None))[1], -1)
        check('torn: the settled bytes FAULT next pass', step(H, 2), (1, 1))
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_pruned_rec_keeps_fault():
    rid = '20261129-000605-0'
    H = home([rid])
    f = H.files[rid]
    try:
        put(f['rec'], replacement('rec', f, rid))
        check('prune: CONTROL claiming replaced rec FAULT ACTS', step(H, 1), (1, 1))
        faulted, before_keys = row(H.conn), keys(H.conn)
        os.remove(f['rec'])
        with watched(H) as w:
            got = step(H, 3)
        check('prune: missing rec is not read and clears nothing',
              (got, w.hashes.call_count, w.reads.call_count, row(H.conn)), ((0, 0), 0, 0, faulted))
        put(f['rec'], f['bytes']['rec'])    # the clean original, claiming the signed finish
        ctl = control(H.rc, f, 'rec')
        check('prune: CONTROL returned rec is clean', (bool(ctl.faults), ctl.angles), (False, 'OK'))
        with watched(H) as w:
            got = step(H, 4)
        check('prune: returned rec re-read ACTS', (got, mode(w.entry)), ((1, 0), ['rec_only']))
        check('prune: a clean return clears no fault', (row(H.conn), keys(H.conn)), (faulted, before_keys))
        put(f['view'], replacement('view', f, rid))
        err = io.StringIO()
        check('already FAULT: view finding read', step(H, 5, err=err), (1, 0))
        check('already FAULT: original kept, finding logged', (row(H.conn), 'row already FAULT, kept' in err.getvalue()),
              (faulted, True))
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_bounds():
    a, b = '20261129-000606-0', '20261129-000607-0'
    H = home([a, b])
    try:
        for rid in (a, b):
            put(H.files[rid]['view'], replacement('view', H.files[rid], rid))
        per_pass = [step(H, i + 1, limit=1) for i in range(3)]
        check('bound: one attempt a pass, both reached', per_pass, [(1, 1), (1, 1), (0, 0)])
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([a, b])
    try:
        before_a = one(H.conn, a)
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
        check('io: unread stores nothing; the other is not starved', (one(H.conn, a), one(H.conn, b)['verdict']),
              (before_a, 'FAULT'))
        check('io: error removal ACTS', step(H, 4), (1, 1))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([a])
    try:
        before = one(H.conn, a)
        put(H.files[a]['view'], replacement('view', H.files[a], a))
        err = io.StringIO()
        hashed = 0
        with eio_on(H.files[a]['view']):
            for i in range(H.sweep.REPLACE_TRIES + 2):
                with watched(H) as w:
                    step(H, i + 1, err=err)
                hashed += w.hashes.call_count
        check('tries: bounded, then accepted unjudged and said once',
              (hashed, err.getvalue().count('accepted unjudged'), one(H.conn, a)), (H.sweep.REPLACE_TRIES, 1, before))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([a])
    f = H.files[a]
    try:
        put(f['rec'], replacement('rec', f, a))
        reads, results = 0, []
        with eio_on(f['view']):
            for i in range(H.sweep.REPLACE_TRIES + 2):
                with watched(H) as w:
                    results.append(step(H, i + 1))
                reads += w.reads.call_count
        check('rec + unreadable view: measured FAULT lands, retries bounded',
              (results[0], one(H.conn, a)['verdict'], reads), ((1, 1), 'FAULT', H.sweep.REPLACE_TRIES))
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
        check('turns: unreadable hid first, then the view', order, ['.hid', '.view'])
        check('turns: unreadable hid does not hold the view back', (row(H.conn)['verdict'], row(H.conn)['journal']),
              ('FAULT', 'OK'))
        check('turns: hid recovery ACTS', step(H, 3), (1, 0))
        check('turns: journal FAULT added; no turn key left', (row(H.conn)['journal'], meta(H.conn, 'receipt_turn:*')),
              ('FAULT', 0))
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
            got = step(H, 1)
        check('one file: unreadable unchanged view does not block the hid',
              (got, mode(w.entry), row(H.conn)['journal']), ((1, 1), ['journal_only'], 'FAULT'))
    finally:
        restore_game(H.rc)
        H.conn.close()


def preset_turn(H, f, value=1):
    H.conn.execute('INSERT OR REPLACE INTO sweepmeta (k, v) VALUES (?, ?)',
                   ('receipt_turn:' + os.path.relpath(f['rcpt'], H.surfd.EVIDENCE_DIR), value))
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
        modes = []
        for i in (1, 2):
            with watched(H) as w:
                step(H, i, limit=1)
            modes.append((mode(w.entry), bool(kwargs(w.entry).get('replaced'))))
        check('arrival: replacement turn first, then the arrival', modes,
              [(['rec_only'], True), (['view_only'], False)])
        check('arrival: the arrival still records its pair', (row(H.conn)['angles'], waits(H.conn)), ('OK', 0))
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
        check('same source: an arrival is not also a replacement', reads, [1, 0])
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_one_rec_print():
    rid = '20261129-000610-0'
    H = home([rid])
    f = H.files[rid]
    try:
        other = os.path.join(H.rc.GAME, 'data', 'runs', MAP, 'main', '0000400_kept_run.rec')
        put(other, f['bytes']['rec'])       # a second kept copy of the signed finish
        put(f['rec'], rec_text(rid, packets=500))      # the evidence copy: a later finish
        reads = []
        for i in (1, 2, 3):
            with watched(H) as w:
                step(H, i)
            reads.append(w.reads.call_count)
        check('one rec: the signed finish is joined once, then left', (reads, row(H.conn)['verdict']), ([1, 0, 0], 'VALID'))
        check('one rec: its print is the joined file', [k for k in prints(H.conn) if k == 'rec'], ['rec'])
        check('one rec: and names the joined path', meta(H.conn, 'receipt_print:*|rec:*0000400_kept_run.rec'), 1)
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_never_downgrades():
    rid = '20261129-000611-0'
    H = home([rid])
    f = H.files[rid]
    try:
        before, before_keys = row(H.conn), keys(H.conn)
        legacy, _view = suite.angle_pair(rid, ver=8)
        put(f['rec'], legacy.encode('utf-8'))
        ctl = control(H.rc, f, 'rec')
        check('downgrade: CONTROL legacy rec claims the finish, reads BLIND', (bool(ctl.faults), ctl.angles),
              (False, 'BLIND'))
        with watched(H) as w:
            got = step(H, 1)
        check('downgrade: judged', (got, mode(w.entry)), ((1, 0), ['rec_only']))
        check('downgrade: measured OK is not replaced by BLIND', (row(H.conn), keys(H.conn)), (before, before_keys))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([rid], journal_fault=True)
    f = H.files[rid]
    try:
        first = row(H.conn)
        put(f['hid'], replacement('hid', f, rid))
        check('first fault: replaced journal re-read ACTS', step(H, 1), (1, 1))
        after = row(H.conn)
        check('first fault: verdict FAULT, first journal finding kept',
              (after['verdict'], after['journal'], after['journal_reason'], after['journal_metrics']),
              ('FAULT', 'FAULT', first['journal_reason'], first['journal_metrics']))
    finally:
        restore_game(H.rc)
        H.conn.close()
    H = home([rid])
    f = H.files[rid]
    try:
        H.conn.execute("UPDATE receipts SET journal = 'BLIND'")
        (k,) = H.conn.execute("SELECT k FROM sweepmeta WHERE k GLOB 'receipt_print:*|hid'").fetchone()
        rel = k[len('receipt_print:'):].partition('|')[0]
        H.conn.execute('UPDATE sweepmeta SET k = ? WHERE k = ?', ('receipt_print:%s|%s|hid' % (rel, 'f' * 64), k))
        H.conn.commit()
        before = row(H.conn)
        age(f['hid'], H.old + 3)        # signed bytes; the stored digest says otherwise
        with watched(H) as w:
            got = step(H, 1)
        check('non-FAULT journal: re-read, nothing written', (got, mode(w.entry), row(H.conn)),
              ((1, 0), ['journal_only'], before))
    finally:
        restore_game(H.rc)
        H.conn.close()


def case_headers():
    rid = '20261129-000612-0'
    H = home([rid])
    f = H.files[rid]
    try:
        before = row(H.conn)
        put(f['rec'], rec_text('20261129-000699-0'))
        with watched(H) as w, mock.patch.object(H.sweep, '_rec_head_runid', wraps=H.sweep._rec_head_runid) as heads:
            got = step(H, 1)
        check('header: another run\'s rec is not read', (got, w.hashes.call_count, w.reads.call_count, heads.call_count),
              ((0, 0), 0, 0, 1))
        with mock.patch.object(H.sweep, '_rec_head_runid', wraps=H.sweep._rec_head_runid) as heads:
            step(H, 2)
        check('header: and not looked at again', (heads.call_count, row(H.conn)), (0, before))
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
            reads = []
            for i in (1, 2):
                with watched(H) as w:
                    got = step(H, i)
                reads.append((got, w.reads.call_count))
            check(whose + ': long header is read once', reads,
                  [((0, 0), 1), ((0, 0), 0)] if whose == 'other' else [((1, 1), 1), ((0, 0), 0)])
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
        check('scope: a directory is not a replacement', (got, w.hashes.call_count, prints(H.conn).get('view', ('', 0))[1] > 0),
              ((0, 0), 0, True))
        os.rmdir(f['view'])
        put(f['view'], replacement('view', f, rid))
        H.sweep.mark_receipts_stale(H.conn)
        with watched(H) as w:
            got = step(H, 2)
        check('scope: an operator reread is the full read, not a replacement',
              (got, mode(w.entry), kwargs(w.entry).get('replaced'), row(H.conn)['stale']),
              ((1, 1), [], None, 0))
        check('scope: and records prints', sorted(prints(H.conn)), ['hid', 'rec', 'view'])
        H.conn.execute("DELETE FROM sweepmeta WHERE k GLOB 'receipt_print:*'")
        H.conn.commit()
        before = row(H.conn)
        put(f['hid'], replacement('hid', f, rid))
        with watched(H) as w:
            got = step(H, 3)
        check('scope: no print (read before P1873) is not watched', (got, w.hashes.call_count, row(H.conn)),
              ((0, 0), 0, before))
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
            step(H, 2, limit=1)
        check('order: a fresh receipt goes before a watched re-read',
              ([os.path.basename(c.args[0]) for c in w.entry.call_args_list], one(H.conn, a)['verdict']),
              ([b + '.rcpt'], 'VALID'))
        check('order: the re-read follows', (step(H, 3, limit=1), one(H.conn, a)['verdict']), ((1, 1), 'FAULT'))
    finally:
        restore_game(H.rc)
        H.conn.close()


def main():
    for case in (case_units, case_replaced_faults, case_refinish_not_judged, case_same_bytes,
                 case_ctime_and_time, case_pruned_rec_keeps_fault, case_bounds, case_turns, case_arrivals,
                 case_one_rec_print, case_never_downgrades, case_headers, case_scope, case_order):
        print(case.__name__ + ':')
        try:
            case()
        except Exception as exc:
            check(case.__name__ + ' ran to completion', '%s: %s' % (type(exc).__name__, exc), 'no exception')
    print('\n%d failed' % len(suite.FAILED))
    return 1 if suite.FAILED else 0


if __name__ == '__main__':
    sys.exit(main())
