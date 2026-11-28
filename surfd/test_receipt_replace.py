#!/usr/bin/env python3
"""P1873: a checked .view/.hid/.rec replaced after its read is read again, alone.

Signed temporary fixtures, no live evidence. Replacement can only add a FAULT;
identical bytes, pruned files and unsettled writes change nothing; the per-pass
attempt bound and queue fairness hold. Independent rcptcheck reads are the controls.
"""
import builtins
import contextlib
import io
import os
import sys
import time
from unittest import mock

import test_sweep as suite
from test_receipt_late_view import row, keys, put, restore_game

check = suite.check
MAP = 'bhop_eazy'


def prints(conn, rid=None):
    out = {}
    for k, v in conn.execute("SELECT k, v FROM sweepmeta WHERE k GLOB 'receipt_print:*'"):
        rel, _bar, src = k[len('receipt_print:'):].partition('|')
        if rid is None or os.path.basename(rel) == rid + '.rcpt':
            out[src.split(':', 1)[0]] = v
    return out


def one(conn, rid):
    return dict(conn.execute('SELECT * FROM receipts WHERE runid = ?', (rid,)).fetchone())


def age(path, t):
    os.utime(path, (t, t))


def home(rids, journal_fault=False, missing_rec=False):
    surfd, sweep, runs = suite.fresh()
    sweep.TOOLS = suite.TOOLS
    conn = surfd.connect()
    now = int(time.time())
    old = now - surfd.JOURNAL_WAIT - surfd.EVIDENCE_SETTLE - 60
    files = {}
    for i, rid in enumerate(rids):
        rec, view = suite.angle_pair(rid)
        rc = suite.with_rec(surfd, sweep, rid, rec)
        recpath = os.path.join(rc.GAME, 'data', 'evidence', MAP, rid + '.rec')
        age(recpath, old)
        hid = suite._journal_text(break_pitch=journal_fault).encode('utf-8')
        rp, _pub = suite.make_receipt(surfd.EVIDENCE_DIR, rid, age=old, hid=hid, view=view.encode('utf-8'))
        replay = suite.add_replay(conn, runs, MAP, '000066%d_p-2c8f36b6_run.rec' % i)
        conn.execute("UPDATE replays SET runid = ?, player = 'alice' WHERE id = ?", (rid, replay))
        files[rid] = dict(rcpt=rp, view=rp[:-5] + '.view', hid=rp[:-5] + '.hid', rec=recpath,
                          bytes=dict(view=view.encode('utf-8'), hid=hid, rec=rec.encode('utf-8')))
        if missing_rec:
            os.remove(recpath)
    conn.commit()
    check('initial full reads ACT', sweep.receipt_step(conn, now=now), (len(rids), 0))
    for rid in rids:
        r = one(conn, rid)
        check(rid + ': CONTROL every source judged', (r['verdict'], r['angles'], r['journal']),
              ('VALID', '' if missing_rec else 'OK', 'FAULT' if journal_fault else 'OK'))
        check(rid + ': each checked source has a print', sorted(prints(conn, rid)),
              ['hid', 'view'] if missing_rec else ['hid', 'rec', 'view'])
    return surfd, sweep, conn, rc, now, old, files


def replacement(kind, f):
    if kind == 'view':
        return b'not the signed view\n'
    if kind == 'hid':
        return suite._journal_text(break_pitch=True).encode('utf-8')
    return f['bytes']['rec'].replace(b'\nbegin', b'\nnonce ' + b'0' * 32 + b'\nbegin', 1)


def control(rc, f, kind):
    """The actual readers on the replaced bytes: what a re-read must find."""
    r = rc.read(f['rcpt'])
    if kind == 'hid':
        rc.join_hid(r)
        rc.join_uploaded(r, {'view': True})
    else:
        rc.join_rec(r)
        rc.join_ticks(r)
        rc.join_uploaded(r, {'hid': True})
        rc.join_angles(r, {})
    return r


@contextlib.contextmanager
def watched(sweep, rc):
    with mock.patch.object(sweep, 'read_receipt', wraps=sweep.read_receipt) as entry, \
            mock.patch.object(rc, 'read', wraps=rc.read) as reads:
        yield entry, reads


def mode(entry):
    kw = entry.call_args.kwargs if entry.call_args else {}
    return [m for m in ('view_only', 'journal_only', 'rec_only') if kw.get(m)]


def case_replaced_faults():
    for kind in ('view', 'hid', 'rec'):
        rid = '20261129-000501-0'
        surfd, sweep, conn, rc, now, old, files = home([rid])
        f = files[rid]
        try:
            before, before_keys = row(conn), keys(conn)
            put(f[kind], replacement(kind, f))
            ctl = control(rc, f, kind)
            check(kind + ': CONTROL replaced bytes are a fault to the readers', bool(ctl.faults), True)
            with watched(sweep, rc) as (_entry, reads):
                got = sweep.receipt_step(conn, now=now + 60)
            check(kind + ': unsettled write is not read yet', (got, reads.call_count), ((0, 0), 0))
            age(f[kind], old + 7)
            with watched(sweep, rc) as (entry, reads):
                got = sweep.receipt_step(conn, now=now + 120)
            want_mode = {'view': 'view_only', 'hid': 'journal_only', 'rec': 'rec_only'}[kind]
            check(kind + ': settled replacement re-read ACTS, that source alone',
                  (got, reads.call_count, mode(entry)), ((1, 1), 1, [want_mode]))
            expected = dict(before, verdict='FAULT', reason=ctl.faults[0][:300])
            if kind == 'hid':
                expected.update(journal='FAULT')
                got_row = row(conn)
                check('hid: journal FAULT names the signed digest',
                      got_row['journal_reason'].startswith('not the journal the receipt signed'), True)
                expected.update(journal_reason=got_row['journal_reason'], journal_metrics=got_row['journal_metrics'])
            elif ctl.angles == 'FAULT':
                expected.update(angles='FAULT', angles_reason=ctl.angles_detail[:1000])
            check(kind + ': only the FAULT moved; history, keys, waits kept',
                  (row(conn), keys(conn), suite_waits(conn)), (expected, before_keys, 0))
            with watched(sweep, rc) as (_entry, reads):
                got = sweep.receipt_step(conn, now=now + 180)
            check(kind + ': read once, then settled', (got, reads.call_count), ((0, 0), 0))
        finally:
            restore_game(rc)
            conn.close()


def suite_waits(conn):
    return conn.execute("SELECT COUNT(*) FROM sweepmeta WHERE k GLOB 'receipt_view_wait:*'"
                        " OR k GLOB 'receipt_rec_wait:*'").fetchone()[0]


def case_identical_bytes():
    for kind in ('view', 'hid', 'rec'):
        for how in ('touch', 'copy'):
            rid = '20261129-000502-0'
            surfd, sweep, conn, rc, now, old, files = home([rid], journal_fault=kind == 'hid')
            f = files[rid]
            label = '%s/%s' % (kind, how)
            try:
                before, before_keys, before_print = row(conn), keys(conn), prints(conn).get(kind)
                if how == 'copy':     # a new inode holding the same bytes
                    put(f[kind] + '.tmp', f['bytes'][kind])
                    os.replace(f[kind] + '.tmp', f[kind])
                age(f[kind], old + 11)
                with watched(sweep, rc) as (_entry, reads):
                    got = sweep.receipt_step(conn, now=now + 60)
                check(label + ': changed stat re-read ACTS', (got, reads.call_count), ((1, 0), 1))
                check(label + ': same bytes change no verdict, keys or waits',
                      (row(conn), keys(conn), suite_waits(conn)), (before, before_keys, 0))
                check(label + ': print follows the file', prints(conn).get(kind, before_print) != before_print, True)
                with watched(sweep, rc) as (_entry, reads):
                    got = sweep.receipt_step(conn, now=now + 120)
                check(label + ': not read again', (got, reads.call_count), ((0, 0), 0))
            finally:
                restore_game(rc)
                conn.close()


def case_pruned_rec_keeps_fault():
    rid = '20261129-000503-0'
    surfd, sweep, conn, rc, now, old, files = home([rid])
    f = files[rid]
    try:
        put(f['rec'], replacement('rec', f))
        age(f['rec'], old + 7)
        check('prune: CONTROL replaced rec FAULT ACTS', sweep.receipt_step(conn, now=now + 60), (1, 1))
        faulted, before_keys = row(conn), keys(conn)
        check('prune: CONTROL row is a FAULT', faulted['verdict'], 'FAULT')
        os.remove(f['rec'])
        with watched(sweep, rc) as (_entry, reads):
            got = sweep.receipt_step(conn, now=now + 120)
        check('prune: missing rec is not read and clears nothing', (got, reads.call_count, row(conn)),
              ((0, 0), 0, faulted))
        age(f['view'], old + 9)    # the view's own re-read now joins no rec
        ctl = control(rc, f, 'view')
        check('prune: CONTROL readers see no rec', (ctl.recpath, ctl.angles), (None, ''))
        with watched(sweep, rc) as (entry, reads):
            got = sweep.receipt_step(conn, now=now + 180)
        check('prune: view re-read ACTS without the rec', (got, reads.call_count, mode(entry)), ((1, 0), 1, ['view_only']))
        check('prune: absence cleared no fault', (row(conn), keys(conn)), (faulted, before_keys))
        put(f['rec'], f['bytes']['rec'])    # the clean original comes back
        age(f['rec'], old + 13)
        ctl = control(rc, f, 'rec')
        check('prune: CONTROL returned rec is clean', (bool(ctl.faults), ctl.angles), (False, 'OK'))
        with watched(sweep, rc) as (entry, reads):
            got = sweep.receipt_step(conn, now=now + 240)
        check('prune: returned rec re-read ACTS', (got, reads.call_count, mode(entry)), ((1, 0), 1, ['rec_only']))
        check('prune: a clean return clears no fault', (row(conn), keys(conn)), (faulted, before_keys))
    finally:
        restore_game(rc)
        conn.close()


def eio_on(path):
    real_open = builtins.open

    def fail(p, *args, **kwargs):
        if p == path:
            raise OSError(5, 'synthetic I/O error')
        return real_open(p, *args, **kwargs)
    return mock.patch('builtins.open', side_effect=fail)


def case_attempt_bound():
    a, b = '20261129-000504-0', '20261129-000505-0'
    surfd, sweep, conn, rc, now, old, files = home([a, b])
    try:
        for rid in (a, b):
            put(files[rid]['view'], replacement('view', files[rid]))
            age(files[rid]['view'], old + 7)
        per_pass = []
        for i in range(3):
            with watched(sweep, rc) as (_entry, reads):
                got = sweep.receipt_step(conn, limit=1, now=now + 60 * (i + 1))
            per_pass.append((got, reads.call_count))
        check('bound: one attempt a pass, both receipts reached',
              per_pass, [((1, 1), 1), ((1, 1), 1), ((0, 0), 0)])
        check('bound: both FAULT', (one(conn, a)['verdict'], one(conn, b)['verdict']), ('FAULT', 'FAULT'))
    finally:
        restore_game(rc)
        conn.close()
    surfd, sweep, conn, rc, now, old, files = home([a, b])
    try:
        before_a = one(conn, a)
        for rid in (a, b):
            put(files[rid]['view'], replacement('view', files[rid]))
            age(files[rid]['view'], old + 7)
        per_pass = []
        with eio_on(files[a]['view']), contextlib.redirect_stderr(io.StringIO()):
            for i in range(3):
                with watched(sweep, rc) as (_entry, reads):
                    sweep.receipt_step(conn, limit=1, now=now + 60 * (i + 1))
                per_pass.append(reads.call_count)
        check('io: every pass one attempt', per_pass, [1, 1, 1])
        check('io: unreadable replacement stores nothing; the other is not starved',
              (one(conn, a), one(conn, b)['verdict']), (before_a, 'FAULT'))
        check('io: error removal ACTS', sweep.receipt_step(conn, now=now + 300), (1, 1))
        check('io: recovered replacement FAULT', one(conn, a)['verdict'], 'FAULT')
    finally:
        restore_game(rc)
        conn.close()


def case_co_replaced_turns():
    rid = '20261129-000506-0'
    surfd, sweep, conn, rc, now, old, files = home([rid])
    f = files[rid]
    try:
        for kind in ('view', 'hid'):
            put(f[kind], replacement(kind, f))
            age(f[kind], old + 7)
        modes = []
        # 'hid' sorts first, so a scheduler without turns would retry it forever.
        with eio_on(f['hid']), contextlib.redirect_stderr(io.StringIO()):
            for i in range(2):
                with watched(sweep, rc) as (entry, _reads):
                    sweep.receipt_step(conn, limit=1, now=now + 60 * (i + 1))
                modes.extend(mode(entry))
        check('turns: unreadable hid first, then the view', modes, ['journal_only', 'view_only'])
        check('turns: unreadable hid does not hold the view back',
              (row(conn)['verdict'], row(conn)['angles'], row(conn)['journal']), ('FAULT', 'FAULT', 'OK'))
        check('turns: hid recovery ACTS', sweep.receipt_step(conn, now=now + 180), (1, 0))
        check('turns: journal FAULT added, angles kept', (row(conn)['journal'], row(conn)['angles']), ('FAULT', 'FAULT'))
        check('turns: nothing left due', sweep.receipt_step(conn, now=now + 240), (0, 0))
    finally:
        restore_game(rc)
        conn.close()
    surfd, sweep, conn, rc, now, old, files = home([rid])
    f = files[rid]
    try:
        put(f['hid'], replacement('hid', f))
        age(f['hid'], old + 7)
        with eio_on(f['view']), contextlib.redirect_stderr(io.StringIO()), watched(sweep, rc) as (entry, _reads):
            got = sweep.receipt_step(conn, now=now + 60)
        check('one file: unreadable unchanged view does not block the hid',
              (got, mode(entry), row(conn)['journal']), ((1, 1), ['journal_only'], 'FAULT'))
    finally:
        restore_game(rc)
        conn.close()


def case_never_downgrades():
    rid = '20261129-000508-0'
    surfd, sweep, conn, rc, now, old, files = home([rid])
    f = files[rid]
    try:
        before, before_keys = row(conn), keys(conn)
        legacy, _view = suite.angle_pair(rid, ver=8)
        put(f['rec'], legacy.encode('utf-8'))
        age(f['rec'], old + 7)
        ctl = control(rc, f, 'rec')
        check('downgrade: CONTROL legacy rec reads clean but BLIND', (bool(ctl.faults), ctl.angles), (False, 'BLIND'))
        with watched(sweep, rc) as (entry, reads):
            got = sweep.receipt_step(conn, now=now + 60)
        check('downgrade: re-read ACTS', (got, reads.call_count, mode(entry)), ((1, 0), 1, ['rec_only']))
        check('downgrade: measured OK is not replaced by BLIND', (row(conn), keys(conn)), (before, before_keys))
    finally:
        restore_game(rc)
        conn.close()
    surfd, sweep, conn, rc, now, old, files = home([rid], journal_fault=True)
    f = files[rid]
    try:
        first = row(conn)
        put(f['hid'], replacement('hid', f) + b'\n')
        age(f['hid'], old + 7)
        with watched(sweep, rc) as (_entry, reads):
            got = sweep.receipt_step(conn, now=now + 60)
        check('first fault: replaced journal re-read ACTS', (got, reads.call_count), ((1, 1), 1))
        after = row(conn)
        check('first fault: verdict FAULT, first journal finding kept',
              (after['verdict'], after['journal'], after['journal_reason'], after['journal_metrics']),
              ('FAULT', 'FAULT', first['journal_reason'], first['journal_metrics']))
    finally:
        restore_game(rc)
        conn.close()


def case_replaced_during_read():
    rid = '20261129-000509-0'
    surfd, sweep, conn, rc, now, old, files = home([rid])
    f = files[rid]
    try:
        before = row(conn)
        age(f['view'], old + 9)      # same bytes: a re-read that finds nothing
        real_join = rc.join_angles

        def swap_after_capture(r, want):
            real_join(r, want)
            put(f['view'], replacement('view', f))
            age(f['view'], old + 21)

        with mock.patch.object(rc, 'join_angles', side_effect=swap_after_capture) as joined:
            got = sweep.receipt_step(conn, now=now + 60)
        check('race: re-read judged the captured bytes', (got, joined.call_count, row(conn)), ((1, 0), 1, before))
        check('race: the print does not describe the later bytes', prints(conn)['view'], 0)
        with watched(sweep, rc) as (entry, reads):
            got = sweep.receipt_step(conn, now=now + 120)
        check('race: the later bytes are read next pass', (got, mode(entry), row(conn)['verdict']),
              ((1, 1), ['view_only'], 'FAULT'))
    finally:
        restore_game(rc)
        conn.close()


def case_arrival_keeps_its_turn():
    rid = '20261129-000510-0'
    surfd, sweep, conn, rc, now, old, files = home([rid], missing_rec=True)
    f = files[rid]
    try:
        check('arrival: CONTROL missing rec captured', suite_waits(conn), 1)
        put(f['rec'], f['bytes']['rec'])
        age(f['rec'], old + 5)
        age(f['view'], old + 9)        # same bytes: its re-read joins the rec but adds no FAULT
        conn.execute("INSERT INTO sweepmeta (k, v) VALUES (?, 1)",
                     ('receipt_turn:' + os.path.relpath(f['rcpt'], surfd.EVIDENCE_DIR),))
        conn.commit()
        modes = []
        for i in range(2):
            with watched(sweep, rc) as (entry, _reads):
                sweep.receipt_step(conn, limit=1, now=now + 60 * (i + 1))
            modes.extend(mode(entry))
        check('arrival: replacement turn first, then the arrival', modes, ['view_only', 'rec_only'])
        check('arrival: the arrival still records its pair', (row(conn)['angles'], suite_waits(conn)), ('OK', 0))
    finally:
        restore_game(rc)
        conn.close()


def case_scope():
    rid = '20261129-000507-0'
    surfd, sweep, conn, rc, now, old, files = home([rid])
    f = files[rid]
    try:
        before = row(conn)
        other = f['bytes']['rec'].replace(rid.encode(), b'20261129-000599-0')
        check('scope: CONTROL other run differs', other != f['bytes']['rec'], True)
        put(f['rec'], other)
        age(f['rec'], old + 7)
        with watched(sweep, rc) as (_entry, reads):
            got = sweep.receipt_step(conn, now=now + 60)
        check('scope: a rec naming another run is not this receipt\'s', (got, reads.call_count, row(conn)),
              ((0, 0), 0, before))
        conn.execute("DELETE FROM sweepmeta WHERE k GLOB 'receipt_print:*'")
        conn.commit()
        put(f['view'], replacement('view', f))
        age(f['view'], old + 7)
        with watched(sweep, rc) as (_entry, reads):
            got = sweep.receipt_step(conn, now=now + 120)
        check('scope: no print (read before P1873) is not watched', (got, reads.call_count, row(conn)),
              ((0, 0), 0, before))
        sweep.mark_receipts_stale(conn)
        check('scope: explicit full reread ACTS', sweep.receipt_step(conn, now=now + 180), (1, 1))
        check('scope: and records prints again', sorted(prints(conn)), ['hid', 'view'])
        os.remove(f['rcpt'])
        sweep.receipt_step(conn, now=now + 240)
        check('scope: reaped receipt drops its prints', prints(conn), {})
    finally:
        restore_game(rc)
        conn.close()


def main():
    for case in (case_replaced_faults, case_identical_bytes, case_pruned_rec_keeps_fault,
                 case_attempt_bound, case_co_replaced_turns, case_never_downgrades,
                 case_replaced_during_read, case_arrival_keeps_its_turn, case_scope):
        print(case.__name__ + ':')
        try:
            case()
        except Exception as exc:
            check(case.__name__ + ' ran to completion', '%s: %s' % (type(exc).__name__, exc), 'no exception')
    print('\n%d failed' % len(suite.FAILED))
    return 1 if suite.FAILED else 0


if __name__ == '__main__':
    sys.exit(main())
