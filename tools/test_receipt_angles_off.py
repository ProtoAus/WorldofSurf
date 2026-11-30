#!/usr/bin/env python3
"""P1954: no angle check gives a clean result, and the sweep stores none, as shipped.

Generated keys/evidence only. Real readers, real SQLite sweep. A stand-in reader that still answers OK (an older or a
changed one) is what the sweep's own guard is for. Each guard has its control: with the switches on, OK comes back.
"""
import ast
import os
import sys
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'surfd'))
import test_sweep as fixtures
import rcptcheck
import test_reccheck as rt
import test_receipt_ticks as ticks

HERE = os.path.dirname(os.path.abspath(__file__))
OFF = 'clean angle results are off'


class Base(unittest.TestCase):
    clear = False
    signed = ticks.FinishTicks.signed

    def setUp(self):
        self.assertIs(rcptcheck.ANGLES_CLEAR, False)        # as shipped, and no other suite left it on
        self.assertIs(fixtures.CLEAR_ANGLES, False)
        for holder, attr in ((fixtures, 'CLEAR_ANGLES'), (rcptcheck, 'ANGLES_CLEAR')):
            self.addCleanup(setattr, holder, attr, False)
            setattr(holder, attr, self.clear)
        self.m, self.sw, _runs = fixtures.fresh()
        self.sw.TOOLS = fixtures.TOOLS
        self.addCleanup(setattr, rcptcheck, 'GAME', rcptcheck.GAME)
        self.c = self.m.connect()
        self.addCleanup(self.c.close)

    def row(self):
        rows = self.c.execute('SELECT verdict, angles, angles_reason, journal, reason FROM receipts').fetchall()
        self.assertEqual(len(rows), 1)
        return tuple(rows[0])


class AsShipped(Base):
    def test_switches_are_constants_nothing_else_sets(self):
        self.assertIs(self.sw.ANGLES_CLEAR, False)
        for path in (os.path.join(HERE, 'rcptcheck.py'),
                     os.path.join(os.path.dirname(HERE), 'surfd', 'sweep.py')):
            with open(path, encoding='utf-8') as fh:
                tree = ast.parse(fh.read())
            stores = [n for n in ast.walk(tree) if isinstance(n, ast.Name) and n.id == 'ANGLES_CLEAR'
                      and not isinstance(n.ctx, ast.Load)]
            top = [n for n in tree.body if isinstance(n, ast.Assign)
                   and [getattr(t, 'id', '') for t in n.targets] == ['ANGLES_CLEAR']]
            self.assertEqual((len(stores), len(top)), (1, 1), path)
            self.assertIs(ast.literal_eval(top[0].value), False)
            others = [n for n in ast.walk(tree)
                      if (isinstance(n, ast.Constant) and n.value == 'ANGLES_CLEAR')
                      or (isinstance(n, ast.Attribute) and n.attr == 'ANGLES_CLEAR')
                      or (isinstance(n, ast.Global) and 'ANGLES_CLEAR' in n.names)]
            self.assertEqual(others, [], path)

    def test_honest_pair_is_blind_and_says_why(self):
        path, _rec, _ticks = self.signed()
        got = self.sw.read_receipt(path)
        self.assertEqual((got[0], got[3], got[5], got[6]), ('VALID', 'BLIND', 1, 'OK'))
        self.assertTrue(got[13].startswith(OFF + '; '), got[13])
        self.assertIn('held to the input journal', got[13])     # the measurement is kept
        self.assertEqual(self.sw.receipt_step(self.c), (1, 0))
        row = self.row()
        self.assertEqual((row[0], row[1], row[3], row[4]), ('VALID', 'BLIND', 'OK', ''))
        self.assertTrue(row[2].startswith(OFF + '; '))
        self.assertEqual(row[2].count(OFF), 1)

    def test_late_view_and_late_journal_reads_are_blind(self):
        path, _rec, _ticks = self.signed()
        for kw in ({'view_only': True}, {'rec_only': True}, {'journal_only': True}):
            got = self.sw.read_receipt(path, **kw)
            self.assertEqual((got[0], got[3]), ('VALID', 'BLIND'), kw)
            self.assertIn(OFF, got[13], kw)

    def test_settle_turns_any_ok_blind(self):
        for journal in ('OK', 'BLIND', 'ABSENT', ''):
            r = mock.Mock(angles='OK', journal=journal, angles_detail='measured')
            rcptcheck.settle_angles(r)
            self.assertEqual((r.angles, r.angles_detail), ('BLIND', OFF + '; measured'))
        for word in ('FAULT', 'BLIND', ''):
            r = mock.Mock(angles=word, journal='OK', angles_detail='measured')
            rcptcheck.settle_angles(r)
            self.assertEqual((r.angles, r.angles_detail), (word, 'measured'))

    def test_stored_word_is_fault_blind_or_none(self):
        for word in ('', 'BLIND', 'FAULT'):
            self.assertEqual(self.sw.stored_angles(word, 'why'), (word, 'why'))
        for word in ('OK', 'ok', 'CLEAN', 'VALID', None, 1, True):
            got = self.sw.stored_angles(word, 'why')
            self.assertEqual(got, ('BLIND', OFF + '; why'), repr(word))
        self.assertEqual(len(self.sw.stored_angles('OK', 'x' * 5000)[1]), 1000)


class OlderReader(Base):
    """A reader that still answers OK, at every place the sweep stores an angle word."""

    def answering(self, word, reason='measured by an older reader'):
        real = self.sw.read_receipt
        seen = []

        def read(path, **kw):
            got = real(path, **kw)
            if got is None:
                return None
            seen.append({k: v for k, v in kw.items() if k.endswith('_only') and v})
            return got[:3] + (word,) + got[4:13] + (reason,) + got[14:]
        patch = mock.patch.object(self.sw, 'read_receipt', read)
        patch.start()
        self.addCleanup(patch.stop)
        return seen

    def arrive(self, kind, stored=None):
        """Read once without the signed sibling, then again when it arrives; the two reads' kinds.  `stored`: an
        angle word and reason put in the row between them."""
        now = int(time.time())
        path, _rec, _ticks = self.signed()
        late = path[:-5] + '.' + kind
        os.utime(path, (now - 2 * self.m.EVIDENCE_SETTLE,) * 2)
        with open(late, 'rb') as fh:
            data = fh.read()
        os.remove(late)
        seen = self.answering('OK')
        self.sw.receipt_step(self.c, now=now)
        first = self.row()
        if stored:
            with self.c:
                self.c.execute('UPDATE receipts SET angles = ?, angles_reason = ?', stored)
        with open(late, 'wb') as fh:
            fh.write(data)
        os.utime(late, (now - 2 * self.m.EVIDENCE_SETTLE,) * 2)
        self.sw.receipt_step(self.c, now=now + 600)
        return seen, first

    def test_first_read(self):
        self.signed()
        seen = self.answering('OK')
        self.sw.receipt_step(self.c)
        self.assertEqual((seen, self.row()[1:3]), ([{}], ('BLIND', OFF + '; measured by an older reader')))

    def test_late_journal(self):
        seen, first = self.arrive('hid')
        self.assertEqual(seen, [{}, {'journal_only': True}])
        self.assertEqual((first[1], self.row()[1]), ('BLIND', 'BLIND'))
        self.assertTrue(self.row()[2].startswith(OFF))

    def test_late_view(self):
        seen, first = self.arrive('view')
        self.assertEqual(seen, [{}, {'view_only': True}])
        self.assertEqual((first[1], self.row()[1]), ('BLIND', 'BLIND'))
        self.assertTrue(self.row()[2].startswith(OFF))

    def test_recovery_does_not_bring_back_a_stored_ok(self):
        now = int(time.time())
        path, _rec, _ticks = self.signed()
        self.sw.receipt_step(self.c, now=now)
        key = 'receipt_partial:' + os.path.relpath(path, self.m.EVIDENCE_DIR)
        with self.c:
            self.c.execute("UPDATE receipts SET angles = 'OK', angles_reason = 'an older row', stale = 2")
            self.c.execute('INSERT INTO sweepmeta (k, v) VALUES (?, 1)', (key,))
        seen = self.answering('', '')
        self.sw.receipt_step(self.c, now=now + 600)
        self.assertEqual(seen, [{}])
        self.assertEqual(self.row()[1:3], ('BLIND', OFF + '; an older row'))

    def test_a_stored_fault_stays(self):
        for kind, kw in (('hid', 'journal_only'), ('view', 'view_only')):
            with self.subTest(kind):
                self.c.execute('DELETE FROM receipts')
                self.c.execute('DELETE FROM sweepmeta')
                self.c.commit()
                seen, _first = self.arrive(kind, ('FAULT', 'found before'))
                self.assertEqual(seen, [{}, {kw: True}])
                self.assertEqual(self.row()[1:3], ('FAULT', 'found before'))
                mock.patch.stopall()

    def test_a_stored_ok_becomes_blind_at_its_next_read(self):
        for kind in ('hid', 'view'):
            with self.subTest(kind):
                self.c.execute('DELETE FROM receipts')
                self.c.execute('DELETE FROM sweepmeta')
                self.c.commit()
                self.arrive(kind, ('OK', 'an older row'))
                self.assertEqual(self.row()[1], 'BLIND')
                mock.patch.stopall()

    def test_a_new_fault_is_stored_unchanged(self):
        self.signed()
        self.answering('FAULT', 'found now')
        self.sw.receipt_step(self.c)
        self.assertEqual(self.row()[1:3], ('FAULT', 'found now'))


class RealFaults(Base):
    """The two angle faults a real pair gives: its journal's (the view is not what the mouse did) and its recording's
    (the view is not what was sent).  Every field of every read is the same with the switches on or off."""

    KINDS = {'journal': dict(lie=True), 'recording': dict(rot=30.0)}

    def pair(self, runid, lie=False, rot=0.0):
        lines = [('runid ' + runid) if l.startswith('runid ') else l
                 for l in rt.build(sweep=600, packets=3000, cmdseq=1000)]
        view = rt.view_for(lines)
        journal = rt.journal_for(lines, view).encode('utf-8')
        if lie:
            lines, view = rt.drawn_lie(lines, view, set(range(100, 2400, 5)), round(30.0 / rt.QUANTUM))
        if rot:
            lines = rt.drawn_lie(lines, view, set(range(len(lines))), round(rot / rt.QUANTUM))[0]
        path, _pub = fixtures.make_receipt(self.m.EVIDENCE_DIR, runid, view=('\n'.join(view) + '\n').encode('utf-8'),
                                           hid=journal, age=1)
        fixtures.with_rec(self.m, self.sw, runid, '\n'.join(lines) + '\n')
        return path

    def test_same_reads_and_same_row(self):
        whys = {'journal': 'its signed input journal never recorded', 'recording': 'does not describe this recording'}
        for n, (kind, how) in enumerate(sorted(self.KINDS.items())):
            with self.subTest(kind):
                path = self.pair('20261130-00019%d-0' % n, **how)
                off = {}
                for kw in ({}, {'view_only': True}, {'rec_only': True}, {'journal_only': True}):
                    off[str(kw)] = self.sw.read_receipt(path, **kw)
                self.assertEqual(off['{}'][0], 'FAULT')
                self.assertEqual(off['{}'][3], 'FAULT')
                self.assertIn(whys[kind], off['{}'][4])
                self.assertNotIn(OFF, off['{}'][13])
                rcptcheck.ANGLES_CLEAR = self.sw.ANGLES_CLEAR = True
                try:
                    for kw in ({}, {'view_only': True}, {'rec_only': True}, {'journal_only': True}):
                        on = self.sw.read_receipt(path, **kw)
                        if on[3] == 'FAULT' or off[str(kw)][3] == 'FAULT':
                            self.assertEqual(on, off[str(kw)], (kind, kw))
                finally:
                    rcptcheck.ANGLES_CLEAR = self.sw.ANGLES_CLEAR = False
                self.c.execute('DELETE FROM receipts')
                self.c.execute('DELETE FROM sweepmeta')
                self.c.commit()
                for other in os.listdir(os.path.dirname(path)):
                    if not other.startswith(os.path.basename(path)[:-5]):
                        os.remove(os.path.join(os.path.dirname(path), other))
                self.assertEqual(self.sw.receipt_step(self.c), (1, 1))
                row = self.row()
                self.assertEqual((row[0], row[1], row[4][:300]), ('FAULT', 'FAULT', off['{}'][4]))
                self.assertNotIn(OFF, row[2])


class EachGuardAlone(Base):
    clear = True        # both switches on; each test turns one off

    def test_control_both_on_is_ok(self):
        self.signed()
        self.assertEqual(self.sw.receipt_step(self.c), (1, 0))
        self.assertEqual((self.row()[0], self.row()[1], self.row()[3]), ('VALID', 'OK', 'OK'))
        self.assertNotIn(OFF, self.row()[2])

    def test_older_reader_newer_sweep(self):
        self.sw.ANGLES_CLEAR = False
        self.signed()
        self.sw.receipt_step(self.c)
        self.assertEqual((self.row()[1], self.row()[2].startswith(OFF)), ('BLIND', True))

    def test_newer_reader_older_sweep(self):
        rcptcheck.ANGLES_CLEAR = False
        self.signed()
        self.sw.receipt_step(self.c)
        self.assertEqual((self.row()[1], self.row()[2].startswith(OFF)), ('BLIND', True))

    def test_faults_are_the_same_either_way(self):
        path, _rec, actual = self.signed()
        self.signed(ticks=actual + 1)
        on = self.sw.read_receipt(path)
        rcptcheck.ANGLES_CLEAR = False
        off = self.sw.read_receipt(path)
        self.assertEqual((on[0], on[4], on[5], on[6:13]), (off[0], off[4], off[5], off[6:13]))
        self.assertEqual((on[0], on[3], off[3]), ('FAULT', 'OK', 'BLIND'))


if __name__ == '__main__':
    unittest.main()
