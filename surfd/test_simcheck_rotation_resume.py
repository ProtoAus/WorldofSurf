"""P1858: a pass that runs out of read budget mid-rotation resumes there (SQLite only).

Live 28 Nov: the source cursor sat at the newest run; each pass wrapped to id 0 and judged 653 complete runs before the
oldest incomplete one (~1.24M VM steps against the 1M pass budget), so 65 runs stayed incomplete for up to 23 days.
SIMCHECK_UNDER_TEST=<path> runs this against another simcheck.py (the parent must fail it)."""
import importlib.util
import os
import sqlite3
import unittest
from types import SimpleNamespace
from unittest import mock

import simcheck

if os.environ.get('SIMCHECK_UNDER_TEST'):
    spec = importlib.util.spec_from_file_location('simcheck_under_test', os.environ['SIMCHECK_UNDER_TEST'])
    simcheck = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(simcheck)

COMPLETE = 120          # complete runs on one map below the incomplete pair (7,140 stored pairs)


class RotationResume(unittest.TestCase):
    def setUp(self):
        self.conn = sqlite3.connect(':memory:')
        self.conn.row_factory = sqlite3.Row
        self.conn.execute('CREATE TABLE replays(id INTEGER PRIMARY KEY, kind TEXT, map TEXT, track INTEGER,'
                          ' leg INTEGER, leaf TEXT, tier TEXT, player TEXT)')
        self.conn.execute('CREATE UNIQUE INDEX replays_leg ON replays(map, track, leg, leaf)')   # live's autoindex
        simcheck.ensure_schema(self.conn)
        ids = list(range(1, COMPLETE + 1))
        rows = [(i, 'run', 'full', 0, 0, str(i), '', 'p') for i in ids]
        rows += [(COMPLETE + 1, 'run', 'gap', 0, 0, 'a', '', 'p'), (COMPLETE + 2, 'run', 'gap', 0, 0, 'b', '', 'p')]
        rows += [(i, 'momentum', 'full', 0, 0, str(i), '', 'p') for i in range(COMPLETE + 3, COMPLETE + 400)]
        top = COMPLETE + 400
        rows += [(top, 'run', 'alone', 0, 0, 't', '', 'p')]
        self.conn.executemany('INSERT INTO replays VALUES(?,?,?,?,?,?,?,?)', rows)
        self.conn.executemany("INSERT INTO sims(a_id,b_id,map,track,leg,verdict,at) VALUES(?,?,'full',0,0,'skip',0)",
                              [(a, b) for a in ids for b in ids if a < b])
        simcheck._checkpoint(self.conn, 'source', top)     # the live cursor: at the newest run
        self.conn.commit()
        self.compared = []
        self.mod = SimpleNamespace(BOUNDED_INPUT_VERSION=1, compare_paths=self.compare)
        self.surfd = SimpleNamespace(replay_file=lambda row: (row['id'], ''))

    def tearDown(self):
        self.conn.close()

    def compare(self, a, b, **limits):
        self.compared.append((a, b))
        return 'compared', {'compared': 1, 'match': .5, 'cover': 1., 'prefix': 1, 'offset': 0, 'moves_a': 80,
                            'moves_b': 80, 'tickrate_a': 100, 'tickrate_b': 100, 'who_a': 'a', 'who_b': 'b',
                            'same_who': False}

    def wrap_cost(self):
        """VM steps of one unbounded wrap read from the bottom to the incomplete pair."""
        steps = [0]
        self.conn.set_progress_handler(lambda: steps.__setitem__(0, steps[0] + 1) or 0, 1)
        try:
            self.conn.execute('SELECT r.* FROM replays r WHERE ' + simcheck._PENDING_WHERE
                              + ' AND r.id <= ? ORDER BY r.id LIMIT 1', (COMPLETE + 400,)).fetchall()
        finally:
            self.conn.set_progress_handler(None, 0)
        return steps[0]

    def step(self, steps):
        with mock.patch.object(simcheck, '_recsim', return_value=(self.mod, 'fake')):
            return simcheck.similarity_step(self.conn, self.surfd, limit=1, max_pairs=1, max_seconds=30,
                                           read_budget=simcheck.ReadBudget(self.conn, steps))

    def test_budget_limited_passes_reach_the_old_incomplete_run(self):
        cost = self.wrap_cost()
        budget = cost // 2
        self.assertGreater(budget, 20000, 'fixture too small to discriminate (wrap read %d steps)' % cost)
        notes = []
        for _ in range(6):
            out = self.step(budget)
            notes.append(out[2])
            if self.compared:
                break
        self.assertIn('SQL read limit', notes[0], 'the condition under test: the first pass runs out (%r)' % notes)
        self.assertEqual(self.compared, [(COMPLETE + 1, COMPLETE + 2)],
                         'the incomplete pair is reached within 6 passes of %d steps (wrap read: %d): %r'
                         % (budget, cost, notes))

    def test_a_rotation_that_fits_writes_nothing(self):
        self.conn.execute("INSERT INTO sims(a_id,b_id,map,track,leg,verdict,at) VALUES(?,?,'gap',0,0,'skip',0)",
                          (COMPLETE + 1, COMPLETE + 2))
        self.conn.commit()
        before = tuple(self.conn.iterdump())
        self.assertEqual(self.step(10 ** 7), (0, 0, ''))
        self.assertEqual(tuple(self.conn.iterdump()), before)

    def test_a_limited_pass_never_moves_the_cursor_past_an_eligible_run(self):
        # Whatever the budget, a pass that stops short leaves the incomplete pair at or after the cursor; and the
        # budgets that complete a batch or more do move it (the assertion is exercised, not vacuous).
        moved = 0
        for budget in range(8000, 200000, 4000):
            self.tearDown()
            self.setUp()
            self.step(budget)
            if self.compared:
                continue
            cur = simcheck._cursor(self.conn, 'source')
            self.assertTrue(cur <= COMPLETE or cur == COMPLETE + 400,
                            'budget %d left the cursor at %d, past the eligible run %d' % (budget, cur, COMPLETE + 1))
            moved += cur != COMPLETE + 400
        self.assertGreater(moved, 5, 'too few limited passes moved the cursor to test anything')

    def test_a_limited_pass_says_whether_the_rotation_moved(self):
        # P1878: a read-limited pass that found nothing pending and moved the cursor names where the rotation goes on;
        # one that could not judge a single batch (the cursor did not move: a real stall) keeps "coverage not measured".
        moved = stalled = 0
        original = simcheck._read
        for budget in range(2000, 200000, 3000):
            self.tearDown()
            self.setUp()
            probes = []

            def counted(conn, sql, parameters=(), read_budget=None):
                if sql.startswith("SELECT r.id FROM replays r WHERE r.kind = 'run'"):
                    probes.append(1)
                return original(conn, sql, parameters, read_budget)

            with mock.patch.object(simcheck, '_read', side_effect=counted):
                out = self.step(budget)
            if self.compared or 'SQL read limit' not in out[2]:
                continue
            cur = simcheck._cursor(self.conn, 'source')
            if cur != COMPLETE + 400:
                moved += 1
                self.assertEqual(out, (0, 0, 'sims SQL read limit reached (rotation continues after run %d, none pending'
                                             ' this pass)' % cur), 'budget %d' % budget)
            else:
                stalled += bool(probes)     # the stall inside source selection, not before it
                self.assertIn('coverage not measured', out[2], 'budget %d' % budget)
                self.assertNotIn('rotation continues', out[2], 'budget %d' % budget)
        self.assertGreater(moved, 5, 'too few limited passes moved the cursor to test anything')
        self.assertGreater(stalled, 0, 'no budget stalled inside source selection')

    def test_limited_passes_over_a_finished_fleet_go_round_the_ring(self):
        # P1878, live 28 Nov: every pair stored and one turn larger than the pass budget.  Each pass moves the cursor
        # and says so, and the cursor wraps from the newest run back to the oldest.
        self.conn.execute("INSERT INTO sims(a_id,b_id,map,track,leg,verdict,at) VALUES(?,?,'gap',0,0,'skip',0)",
                          (COMPLETE + 1, COMPLETE + 2))
        self.conn.commit()
        reads = simcheck.ReadBudget(self.conn, 10 ** 7)
        with mock.patch.object(simcheck, '_recsim', return_value=(self.mod, 'fake')):
            self.assertEqual(simcheck.similarity_step(self.conn, self.surfd, limit=1, max_pairs=1, max_seconds=30,
                                                      read_budget=reads), (0, 0, ''))
        turn = 10 ** 7 - reads.remaining
        prev, wrapped = simcheck._cursor(self.conn, 'source'), 0
        for _ in range(8):
            out = self.step(turn // 3)
            cur = simcheck._cursor(self.conn, 'source')
            self.assertEqual(out, (0, 0, 'sims SQL read limit reached (rotation continues after run %d, none pending'
                                         ' this pass)' % cur), 'turn %d steps' % turn)
            self.assertNotEqual(cur, prev)
            wrapped += cur < prev
            prev = cur
        self.assertEqual(self.compared, [])
        self.assertGreater(wrapped, 0, 'the cursor never wrapped (turn %d steps)' % turn)

    def test_a_deadline_between_reads_keeps_the_progress(self):
        clock = [0.0]
        reads = []
        original = simcheck._read

        def counted(conn, sql, parameters=(), read_budget=None):
            out = original(conn, sql, parameters, read_budget)
            if "kind = 'run'" in sql and 'EXISTS' in sql:
                reads.append(1)
                if len(reads) == 3:
                    clock[0] = 100.0     # the pass's cooperative deadline passes after a read, before the next
            return out

        with mock.patch.object(simcheck, '_read', side_effect=counted), \
                mock.patch.object(simcheck.time, 'monotonic', side_effect=lambda: clock[0]):
            self.step(10 ** 7)
        self.assertEqual(self.compared, [])
        self.assertEqual(simcheck._cursor(self.conn, 'source'), 3 * simcheck._SOURCE_PROBE,
                         'three ineligible batches judged before the deadline are kept')

    def test_a_deadline_after_the_finding_read_keeps_the_batches_before_it(self):
        # Round 2: the caller stops before admitting the found row; the ineligible batches before it stay judged.
        clock = [0.0]
        original = simcheck._read

        def counted(conn, sql, parameters=(), read_budget=None):
            out = original(conn, sql, parameters, read_budget)
            if sql.startswith('SELECT r.*') and 'EXISTS' in sql and out:
                clock[0] = 100.0
            return out

        with mock.patch.object(simcheck, '_read', side_effect=counted), \
                mock.patch.object(simcheck.time, 'monotonic', side_effect=lambda: clock[0]):
            self.step(10 ** 7)
        self.assertEqual(self.compared, [])
        self.assertEqual(simcheck._cursor(self.conn, 'source'), COMPLETE, 'cursor just before the found run')

    def test_a_long_stretch_of_other_rows_is_scanned_once_per_read(self):
        # Review: the eligibility read re-walked the probe's stretch of non-run rows; it starts at the first probed id.
        self.conn.executemany('INSERT INTO replays VALUES(?,?,?,?,?,?,?,?)',
                              [(i, 'evidence', 'x', 0, 0, str(i), '', 'p') for i in range(10 ** 6, 10 ** 6 + 60000)])
        self.conn.executemany('INSERT INTO replays VALUES(?,?,?,?,?,?,?,?)',
                              [(2 * 10 ** 6, 'run', 'late', 0, 0, 'a', '', 'p'), (2 * 10 ** 6 + 1, 'run', 'late', 0, 0, 'b', '', 'p')])
        self.conn.execute("INSERT INTO sims(a_id,b_id,map,track,leg,verdict,at) VALUES(?,?,'gap',0,0,'skip',0)",
                          (COMPLETE + 1, COMPLETE + 2))
        self.conn.commit()
        steps = [0]
        original = simcheck._read

        def counted(conn, sql, parameters=(), read_budget=None):
            if sql.startswith('SELECT r.*') and 'EXISTS' in sql:
                self.conn.set_progress_handler(lambda: steps.__setitem__(0, steps[0] + 1) or 0, 100)
                try:
                    return original(conn, sql, parameters, None)
                finally:
                    self.conn.set_progress_handler(None, 0)
            return original(conn, sql, parameters, read_budget)

        with mock.patch.object(simcheck, '_read', side_effect=counted):
            self.step(10 ** 7)
        self.assertEqual(self.compared, [(2 * 10 ** 6, 2 * 10 ** 6 + 1)])
        self.assertLess(steps[0] * 100, 60000, 'the eligibility reads did not re-walk 60,000 evidence rows')

if __name__ == '__main__':
    unittest.main()
