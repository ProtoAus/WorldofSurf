#!/usr/bin/env python3
"""P1806: tasindex files tasupd's shown uploads as the TAS board's rows, read back through surfd's own /api/board.
P1870: those rows carry a rep surfd serves (kind 'tasup'), read back through /api/replay."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
import types
import unittest

HOME = Path(tempfile.mkdtemp(prefix='surfd-tasindex-'))
(HOME / 'surfd.env').write_text('SURFD_KEY=testkey\n')
os.environ.update(SURFD_HOME=str(HOME), SURFD_DB=str(HOME / 'surfd.db'), SURFD_ENV=str(HOME / 'surfd.env'))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.modules['gunicorn'] = types.ModuleType('gunicorn')
import surfd as S          # noqa: E402
import accounts as A       # noqa: E402
import boardarchive as B   # noqa: E402
import recpublic as R      # noqa: E402
import tasupd as U         # noqa: E402
del sys.modules['gunicorn']
import tasindex as T       # noqa: E402

LEX, ROU, BAN, NOBODY = '76561198064721002', '76561198011849191', '76561198000000001', '76561198000000002'


class TasIndex(unittest.TestCase):
    def setUp(self):
        for p in HOME.glob('*.sqlite3*'):
            p.unlink()
        for d in (HOME / 'recs', Path(S.TASUP_DIR)):
            shutil.rmtree(d, ignore_errors=True)
        for p in HOME.glob('surfd.db*'):
            p.unlink()
        self.store, self.db = HOME / 'tasup.sqlite3', HOME / 'surfd.db'
        U.initialize(self.store)
        S.migrate()
        c = S.connect()
        c.executemany('INSERT INTO accounts(steamid, name, created_at, banned_at) VALUES (?, ?, 1, ?)',
                      [(LEX, 'Proto', 0), (ROU, 'Rounin', 0), (BAN, 'Banned', 5)])
        c.commit()
        c.close()
        self.n = 0
        S._rate.clear()
        self.client = S.app.test_client()

    def upload(self, sid, mapname, track, ticks, state='shown', at=1795528494, body=None, stored=None):
        """body: the .rec tasupd keeps (its sha256 names it); stored: other bytes at that path. None: no file."""
        self.n += 1
        sha = hashlib.sha256(body).hexdigest() if body is not None else '%064x' % self.n
        if body is not None:
            path = Path(U.rec_path(self.store, sha))
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(body if stored is None else stored)
        with sqlite3.connect(self.store) as s:
            cur = s.execute('INSERT INTO runs(sha, samples_sha, steamid, map, track, ticks, verdict, state, reasons, stats,'
                            " tool, size, uploaded_at, sig) VALUES (?, '', ?, ?, ?, ?, 'PASS', ?, '[]', '{}', 't', 1, ?, x'00')",
                            (sha, sid, mapname, track, ticks, state, at))
            return cur.lastrowid

    def rec(self, mapname, ticks, extra=''):
        return ('FTESURF-REC 5\nmap %s\ntrack 0\ntickrate 0.015\nforeign test\nmoves keys\nbegin\n'
                '%d 0 0 0 0 0 0 0 0 0 0 0 0 0%s\n' % (mapname, ticks, extra)).encode()

    def fetch(self, rep):
        S._rate.clear()
        r = self.client.get('/api/replay/%d' % rep)
        out = r.status_code, r.get_data()
        if r.status_code == 200:
            self.assertEqual(r.headers.get('X-Content-Type-Options'), 'nosniff')
        r.close()
        return out

    def copies(self):
        return sorted(str(p.relative_to(S.TASUP_DIR)) for p in Path(S.TASUP_DIR).rglob('*')
                      if p.is_file() and T.REFUSED not in p.parts and p.name != '.tasindex.lock')

    def tasreps(self):
        with sqlite3.connect(self.db) as c:
            return c.execute("SELECT id, map, track, player, runid, leaf, bytes, sha FROM replays WHERE kind = 'tasup'"
                             ' ORDER BY id').fetchall()

    def set_state(self, rid, state):
        with sqlite3.connect(self.store) as s:
            s.execute('UPDATE runs SET state = ? WHERE id = ?', (state, rid))

    def lobby(self, sid, mapname, track, ticks, at=1795400000, name='LobbyName', node='p27620', runid=''):
        with sqlite3.connect(self.db) as c:
            c.execute(S._UPSERT_RUN, (mapname, track, 0, 'community', 'tas', sid, name, ticks, 66.6667,
                                      int(round(ticks * 1000.0 / 66.6667)), 4718985, node, runid, at, 0, 0, 0, 0))

    def replay(self, sid, mapname, track, ticks, at=1795600000, rejected=False):
        """A lobby TAS recording surfd filed without a board row (slower than the row standing)."""
        with sqlite3.connect(self.db) as c:
            rid = c.execute("INSERT INTO replays (map, map_dir, track, leg, leaf, tier, style, player, name, ticks, tickrate,"
                            " millis, flags, node, submitted, kind) VALUES (?, ?, ?, 0, ?, 'community', 'tas', ?, 'RecName',"
                            " ?, 66.6667, ?, 4718985, 'p27620', ?, 'run')",
                            (mapname, mapname, track, '%07d_%s_%d.rec' % (ticks, sid[-4:], at), sid, ticks,
                             int(round(ticks * 1000.0 / 66.6667)), at)).lastrowid
            if rejected:
                c.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'reject', ?)", (rid, at + 1))
            return rid

    def recorded(self, sid, mapname, track, ticks, at=1795400000, name='Proto', marks='tas slow'):
        """A lobby TAS finish as submit_run files it: its recording and the board row naming it."""
        rid = self.replay(sid, mapname, track, ticks, at=at)
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE replays SET name = ?, marks = ?, plat = 1 WHERE id = ?', (name, marks, rid))
            c.execute(S._UPSERT_RUN, (mapname, track, 0, 'community', 'tas', sid, name, ticks, 66.6667,
                                      int(round(ticks * 1000.0 / 66.6667)), 4718985, 'p27620', '', at, rid, 1, 0, 0))
            c.execute('UPDATE runs SET marks = ? WHERE map = ? AND track = ? AND player = ?', (marks, mapname, track, sid))
        return rid

    def row(self, sid, mapname, track=0):
        """Every column of the player's TAS-board row (not its rowid), or None."""
        c = sqlite3.connect(self.db)
        c.row_factory = sqlite3.Row
        try:
            r = c.execute("SELECT * FROM runs WHERE map = ? AND track = ? AND leg = 0 AND tier = 'community'"
                          " AND style = 'tas' AND player = ?", (mapname, track, sid)).fetchone()
            return None if r is None else dict(r)
        finally:
            c.close()

    def restand(self, rid):
        """surfd's own rule after a review change on lobby replay `rid`: 'kept' means it agrees with the slot."""
        c = S.connect()
        try:
            with c:
                return S.restand(c, rid)
        finally:
            c.close()

    def sync(self, **kw):
        kw.setdefault('tasup_dir', S.TASUP_DIR)
        return T.sync(self.store, self.db, log=lambda s: None, **kw)

    def board(self, mapname, track=0, leg=0):
        S._rate.clear()
        r = self.client.get('/api/board', query_string=dict(map=mapname, track=track, leg=leg, tier='community',
                                                            style='tas', limit=50))
        self.assertEqual(r.status_code, 200, r.get_data(as_text=True))
        return [(x['player'], x['name'], x['ms'], x['rep']) for x in json.loads(r.get_data(as_text=True))['rows']]

    def rows(self):
        with sqlite3.connect(self.db) as c:
            return sorted(c.execute("SELECT map, track, tier, player, node, runid, millis, replay_id FROM runs"
                                    " WHERE style = 'tas'"))

    def test_isolated_service_release(self):
        with tempfile.TemporaryDirectory() as tmp:
            release = Path(tmp) / 'release'
            release.mkdir()
            for module in (T, R, T.boardarchive, T.moverboard):
                shutil.copyfile(module.__file__, release / Path(module.__file__).name)
            (Path(tmp) / 'recpublic.py').write_text('raise AssertionError("wrong helper")')
            body = self.rec('surf_x', 321)
            self.upload(LEX, 'surf_x', 0, 321, body=body)
            result = subprocess.run([sys.executable, '-I', '-B', str(release / 'tasindex.py'),
                                     '--store', str(self.store), '--db', str(self.db), '--dry-run',
                                     '--tasup-dir', str(S.TASUP_DIR)], cwd=tmp, text=True,
                                    env=dict(os.environ, PYTHONPATH=tmp), capture_output=True, timeout=15)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn('surf_x', result.stdout)
            self.assertEqual(self.tasreps(), [])

    def test_constants_match_their_owners(self):
        self.assertEqual((T.TF_TAS, T.TIER, T.STYLE, T.MAX_TRACK), (S.TF_TAS, S.TIER_COMMUNITY, S.STYLE_TAS, U.MAX_TRACK))
        self.assertEqual(T.MAPNAME.pattern, S._MAPNAME_OK.pattern)
        self.assertEqual(T.REJECTED_SQL, S._REJECTED_SQL)
        self.assertEqual(round(1 / U.TICK, 4), T.RATE)
        with sqlite3.connect(self.db) as c:
            # P2177: `marks` is surfd._set_marks' (after _UPSERT_RUN); a TAS row carries none.
            # P3045: so is `mover`, set by moverboard.set_mover.
            self.assertEqual(set(T.COLS) | {'momdemo', 'marks', 'mover'}, {r[1] for r in c.execute('PRAGMA table_info(runs)')})
        self.assertEqual(list(T.COLS), [w.strip() for w in S._UPSERT_RUN.split('(')[1].split(')')[0].split(',')])
        with sqlite3.connect(self.db) as c:
            self.assertLessEqual(set(T.RCOLS), {r[1] for r in c.execute('PRAGMA table_info(replays)')})
        self.assertEqual(T.rec_path(self.store, 'ab' * 32), str(U.rec_path(self.store, 'ab' * 32)))
        for track in (0, 1, 7):
            self.assertEqual(T.leg_dir(track), S.leg_dir(track, 0))
        self.assertEqual(T.LEAF_RE.pattern, S._TASLEAF_OK.pattern)
        leaf = T.LEAF % (2, 'f' * 16)
        self.assertTrue(S._TASLEAF_OK.match(leaf))
        self.assertFalse(S._LEAF_OK.match(leaf))             # never a lobby leaf: submit_run's leaf lookup
        self.assertFalse(S._TASLEAF_OK.match('0003211_1234abcd_run.rec'))
        self.assertEqual(T.default_tasup_dir(os.path.join(S.DATA_DIR, 'surfd.db')), S.TASUP_DIR)

    def test_new_and_old_ahop_uploads_stand_apart(self):
        """P3045: number 27 is another movement than the ones before it, with a board of its own (moverboard.py)."""
        def tiers(mapname='ahop_x'):
            with sqlite3.connect(self.db) as c:
                return sorted(c.execute("SELECT tier, player, runid, mover FROM runs WHERE style = 'tas' AND map = ?",
                                        (mapname,)))

        def number(rid, n):
            with sqlite3.connect(self.store) as s:
                s.execute('UPDATE runs SET mover = ? WHERE id = ?', (n, rid))
        old = self.upload(LEX, 'ahop_x', 0, 3000)
        new = self.upload(LEX, 'ahop_x', 0, 2900)
        only = self.upload(ROU, 'ahop_x', 0, 3500)
        surf = self.upload(LEX, 'surf_x', 0, 3000)
        for rid, n in ((old, 23), (new, 27), (only, 27), (surf, 26)):
            number(rid, n)
        shared = {}                                         # every other number shares its board with the one before
        for mapname, was, now in (('bhop_y', 18, 25), ('surf_y', 24, 26), ('surf_trick_y', 18, 28), ('kz_y', 18, 30)):
            a, b = self.upload(LEX, mapname, 0, 3000), self.upload(ROU, mapname, 0, 3100)
            number(a, was), number(b, now)
            shared[mapname] = [('community', LEX, 'tasup-%d' % a, was), ('community', ROU, 'tasup-%d' % b, now)]
        self.sync()
        self.assertEqual({m: tiers(m) for m in shared}, {m: sorted(v) for m, v in shared.items()})
        waiting = [('mode:ahop-27:community', LEX, 'tasup-%d' % new, 27), ('mode:ahop-27:community', ROU, 'tasup-%d' % only, 27)]
        self.assertEqual(tiers(), sorted([('community', LEX, 'tasup-%d' % old, 23)] + waiting))
        self.assertEqual(tiers('surf_x'), [('community', LEX, 'tasup-%d' % surf, 26)])
        again = lambda: {k: v for k, v in self.sync().items() if v and k != 'norep'}      # (no files: no replay)
        self.assertEqual(again(), {})
        c = S.connect()                                     # a lobby's first new run
        try:
            with c:
                T.moverboard.split(c, 'ahop_x')
        finally:
            c.close()
        after = sorted([('mode:ahop-old:community', LEX, 'tasup-%d' % old, 23), ('community', LEX, 'tasup-%d' % new, 27),
                        ('community', ROU, 'tasup-%d' % only, 27)])
        self.assertEqual(tiers(), after)
        self.assertEqual(again(), {})
        self.assertEqual(tiers(), after)
        faster_old = self.upload(ROU, 'ahop_x', 0, 1000)    # an old game's upload after the switch
        faster_new = self.upload(LEX, 'ahop_x', 0, 2800)
        number(faster_old, 23), number(faster_new, 27)
        self.sync()
        self.assertEqual(tiers(), sorted([
            ('mode:ahop-old:community', LEX, 'tasup-%d' % old, 23), ('mode:ahop-old:community', ROU, 'tasup-%d' % faster_old, 23),
            ('community', LEX, 'tasup-%d' % faster_new, 27), ('community', ROU, 'tasup-%d' % only, 27)]))
        self.set_state(old, 'removed')
        self.sync()
        self.assertEqual([t[:3] for t in tiers() if t[1] == LEX], [('community', LEX, 'tasup-%d' % faster_new)])

    def test_shown_upload_reaches_the_board(self):
        self.upload(ROU, 'surf_sandtrap2', 0, 3211)
        self.upload(LEX, 'surf_sandtrap2', 0, 3000, state='held')
        self.upload(LEX, 'surf_sandtrap2', 0, 2900, state='rejected')
        self.upload(NOBODY, 'surf_sandtrap2', 0, 2800)     # no account: tasupd's board does not show it either
        self.upload(BAN, 'surf_sandtrap2', 0, 2700)
        self.upload(ROU, 'surf_a..b', 0, 100)                # a name surfd's clean_map refuses
        self.assertEqual(self.board('surf_sandtrap2'), [])
        n = self.sync()
        self.assertEqual((n['added'], n['removed']), (1, 0))
        self.assertEqual(self.board('surf_sandtrap2'), [(ROU, 'Rounin', 48165, 0)])
        self.assertEqual(self.sync(), dict(added=0, displaced=0, updated=0, removed=0, refilled=0, kept_lobby=0, skipped=0,
                                           deferred=0, reps=0, unreps=0, norep=1, unchecked=0))

    def test_withdraw_restores_a_split_cleared_behind_an_upload(self):
        parent = self.replay(ROU, 'surf_y', 0, 1000)
        with sqlite3.connect(self.db) as db:
            db.execute("UPDATE replays SET runid='parent', bound=1 WHERE id=?", (parent,))
            db.execute(S._UPSERT_RUN, ('surf_y', 0, 1, 'community@parent', 'tas', ROU, 'Split', 450, 66.6667,
                                       6750, 4718985, 'p27620', 'parent', 1795400000, 0, 0, 0, 0))
        body = self.rec('surf_y', 300).replace(b'moves', b'leg 1\nstartseg 0\nmoves')
        self.upload(ROU, 'surf_y', 0, 300, body=body)
        with sqlite3.connect(self.store) as db: db.execute('UPDATE runs SET leg=1')
        self.assertEqual(self.sync()['added'], 1)
        with sqlite3.connect(self.db) as db:
            db.row_factory = sqlite3.Row
            S.restage(db, parent)
            self.assertEqual(db.execute("SELECT tier FROM runs WHERE runid='parent'").fetchone()[0], 'community^parent')
        self.assertEqual(self.sync(withdraw=True)['refilled'], 1)
        self.assertEqual(self.board('surf_y', leg=1), [(ROU, 'Split', 6750, 0)])

    def test_stage_slots_copies_recheck_and_withdrawal(self):
        bodies = {}
        for leg, ticks in [(0, 900), (1, 600), (2, 300)]:
            body = self.rec('surf_y', ticks).replace(b'moves', b'leg %d\nstartseg %d\nmoves' % (leg, max(leg - 1, 0)))
            rid = self.upload(ROU, 'surf_y', 0, ticks, body=body)
            with sqlite3.connect(self.store) as db: db.execute('UPDATE runs SET leg=? WHERE id=?', (leg, rid))
            bodies[leg] = body
        self.assertEqual(self.sync()['added'], 3)
        self.assertEqual(self.sync(recheck=True, full=True)['removed'], 0)
        for leg, ms in [(0, 13500), (1, 9000), (2, 4500)]:
            (sid, _, got, rep), = self.board('surf_y', leg=leg)
            self.assertEqual((sid, got), (ROU, ms))
            self.assertEqual(self.fetch(rep), (200, bodies[leg]))
        with sqlite3.connect(self.store) as db: db.execute("UPDATE runs SET state='rejected' WHERE leg=1")
        self.assertEqual(self.sync()['removed'], 1)
        self.assertFalse(self.board('surf_y', leg=1))
        self.assertEqual(len(self.board('surf_y')), 1)
        self.assertEqual(len(self.board('surf_y', leg=2)), 1)
        self.assertEqual(self.sync(withdraw=True)['removed'], 2)
        self.assertFalse(self.rows())
        self.assertFalse(list(Path(S.TASUP_DIR).rglob('*.rec')))

    def test_dry_run_writes_nothing(self):
        self.upload(ROU, 'surf_sandtrap2', 0, 3211)
        self.assertEqual(self.sync(dry_run=True)['added'], 1)
        self.assertEqual(self.board('surf_sandtrap2'), [])
        self.assertEqual(self.sync()['added'], 1)

    def test_best_upload_and_removal(self):
        a = self.upload(ROU, 'surf_x', 2, 900)
        b = self.upload(ROU, 'surf_x', 2, 800)
        self.sync()
        self.assertEqual(self.rows(), [('surf_x', 2, 'community', ROU, 'tasup', 'tasup-%d' % b, 12000, 0)])
        self.set_state(b, 'removed')
        n = self.sync()
        self.assertEqual((n['removed'], n['added']), (1, 1))
        self.assertEqual(self.board('surf_x', 2), [(ROU, 'Rounin', 13500, 0)])
        self.set_state(a, 'rejected')
        self.sync()
        self.assertEqual(self.rows(), [])

    def test_a_lobby_row_without_a_recording_is_never_touched(self):
        self.lobby(LEX, 'surf_y', 0, 500)                    # faster
        self.lobby(ROU, 'surf_y', 0, 900)                    # slower, but no recording to stand again from: kept
        self.upload(LEX, 'surf_y', 0, 600)
        self.upload(ROU, 'surf_y', 0, 600)
        with sqlite3.connect(self.db) as c:
            before = c.execute("SELECT * FROM runs WHERE style = 'tas' ORDER BY player").fetchall()
        n = self.sync()
        self.assertEqual((n['added'], n['kept_lobby']), (0, 2))
        with sqlite3.connect(self.db) as c:
            self.assertEqual(c.execute("SELECT * FROM runs WHERE style = 'tas' ORDER BY player").fetchall(), before)

    def test_a_set_aside_lobby_row_blocks_filing(self):
        self.lobby(LEX, 'surf_y', 0, 700)
        with sqlite3.connect(self.db) as c:
            c.execute("UPDATE runs SET tier = 'community^r7' WHERE player = ?", (LEX,))    # surfd set it aside
        self.upload(LEX, 'surf_y', 0, 600)
        self.assertEqual(self.sync()['kept_lobby'], 1)
        self.assertEqual(self.board('surf_y'), [])

    def test_a_lobby_node_named_tasup_is_not_ours(self):
        self.lobby(LEX, 'surf_y', 0, 700, node='tasup')
        rid = self.upload(LEX, 'surf_y', 0, 600)
        self.sync()
        self.set_state(rid, 'removed')
        self.sync(full=True)
        self.assertEqual(self.board('surf_y'), [(LEX, 'LobbyName', 10500, 0)])

    def test_lobby_goes_faster_later(self):
        rid = self.upload(LEX, 'surf_y', 0, 600)
        self.sync()
        self.lobby(LEX, 'surf_y', 0, 550, at=1795600000)     # submit_run's upsert over the upload's row
        self.assertEqual(self.sync()['kept_lobby'], 1)
        self.set_state(rid, 'removed')
        self.assertEqual(self.sync()['removed'], 0)
        self.assertEqual(self.board('surf_y'), [(LEX, 'LobbyName', 8250, 0)])

    def test_removal_refills_from_the_best_lobby_replay(self):
        rid = self.upload(LEX, 'surf_y', 0, 600)
        self.sync()
        self.replay(LEX, 'surf_y', 0, 640, rejected=True)
        keep = self.replay(LEX, 'surf_y', 0, 650)
        self.replay(LEX, 'surf_y', 0, 700)
        self.set_state(rid, 'removed')
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled']), (1, 1))
        self.assertEqual(self.board('surf_y'), [(LEX, 'RecName', 9750, keep)])
        self.assertEqual(self.rows()[0][5], '')              # restand's row: no runid

    def test_a_better_lobby_recording_wins_over_the_next_upload(self):
        a = self.upload(LEX, 'surf_y', 0, 600)
        self.sync()
        keep = self.replay(LEX, 'surf_y', 0, 650)             # filed with no row: the upload's 600 stood
        self.upload(LEX, 'surf_y', 0, 700)
        self.set_state(a, 'removed')
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled'], n['added'], n['kept_lobby']), (1, 1, 0, 1))
        self.assertEqual(self.board('surf_y'), [(LEX, 'RecName', 9750, keep)])
        self.assertEqual(self.sync()['kept_lobby'], 1)        # and it stays

    def test_only_a_faster_recording_blocks_filing(self):
        self.replay(LEX, 'surf_y', 0, 550)
        self.replay(ROU, 'surf_q', 0, 500, rejected=True)    # another course's reject changes nothing here
        self.replay(ROU, 'surf_y', 0, 650)                   # P2461: slower than the upload
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.upload(ROU, 'surf_y', 0, 600, body=self.rec('surf_y', 601))
        n = self.sync()
        self.assertEqual((n['added'], n['kept_lobby']), (1, 1))
        self.assertEqual([x[:3] for x in self.board('surf_y')], [(ROU, 'Rounin', 9000)])

    # P2461 (Lex, 19 Dec): the faster of a lobby TAS run and an uploaded one holds the slot.

    def test_backlog_falsifier_the_faster_upload_wins(self):
        u1 = self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))           # 9000 ms
        self.sync()
        lobby = self.replay(LEX, 'surf_y', 0, 650)          # 9750: submit_run files it with no row, the 9000 stands
        body = self.rec('surf_y', 500)
        u2 = self.upload(LEX, 'surf_y', 0, 500, body=body)  # 7500
        n = self.sync()
        self.assertEqual((n['removed'], n['added'], n['refilled'], n['kept_lobby']), (1, 1, 0, 0))
        [(p, name, ms, rep)] = self.board('surf_y')
        self.assertEqual((p, name, ms, self.fetch(rep)), (LEX, 'Proto', 7500, (200, body)))
        self.set_state(u2, 'removed')
        self.sync()
        self.assertEqual(self.board('surf_y')[0][:3], (LEX, 'Proto', 9000))            # u1 still beats the lobby run
        self.set_state(u1, 'removed')
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled']), (1, 1))
        self.assertEqual(self.board('surf_y'), [(LEX, 'RecName', 9750, lobby)])

    def test_a_faster_upload_takes_a_recorded_lobby_rows_place_and_gives_it_back(self):
        lobby = self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        body = self.rec('surf_y', 600)
        rid = self.upload(LEX, 'surf_y', 0, 600, body=body)
        n = self.sync(dry_run=True)
        self.assertEqual((n['displaced'], n['added']), (1, 1))
        self.assertEqual(self.row(LEX, 'surf_y'), before)
        n = self.sync()
        self.assertEqual((n['displaced'], n['added'], n['reps'], n['kept_lobby']), (1, 1, 1, 0))
        [(p, name, ms, rep)] = self.board('surf_y')
        self.assertEqual((p, name, ms, self.fetch(rep)), (LEX, 'Proto', 9000, (200, body)))
        now = self.row(LEX, 'surf_y')
        self.assertEqual((now['node'], now['runid'], now['marks'], now['momdemo'], now['plat']),
                         ('tasup', 'tasup-%d' % rid, '', '', 0))         # nothing of the lobby row's is left on it
        self.assertEqual(self.restand(lobby), 'kept')                    # surfd's own rule agrees
        self.assertEqual(self.row(LEX, 'surf_y'), now)
        self.assertEqual(sum(v for k, v in self.sync().items() if k != 'norep'), 0)     # settled
        self.set_state(rid, 'removed')
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled'], n['unreps']), (1, 1, 1))
        self.assertEqual(self.row(LEX, 'surf_y'), before)                # every column, marks and plat too
        self.set_state(rid, 'shown')
        self.assertEqual(self.sync()['displaced'], 1)
        n = self.sync(withdraw=True)                                     # the rollback gives it back too
        self.assertEqual((n['removed'], n['refilled']), (1, 1))
        self.assertEqual(self.row(LEX, 'surf_y'), before)

    def test_a_slower_or_tied_upload_leaves_a_recorded_lobby_row(self):
        self.recorded(LEX, 'surf_y', 0, 550)
        self.recorded(ROU, 'surf_y', 0, 600, at=1795400000)             # tied, posted before the upload: it stays
        self.recorded(LEX, 'surf_w', 0, 600, at=1795600000)             # tied, posted after it: it stays too
        self.recorded(ROU, 'surf_w', 0, 599)                            # faster by one tick
        self.recorded(LEX, 'surf_u', 0, 601, at=1795600000)             # slower by one tick: the upload wins
        self.recorded(LEX, 'surf_v', 0, 650)
        with sqlite3.connect(self.db) as c:                             # a row faster than its recording says
            c.execute("UPDATE runs SET ticks = 550, millis = 8250 WHERE map = 'surf_v'")
        keep = [(LEX, 'surf_y'), (ROU, 'surf_y'), (LEX, 'surf_w'), (ROU, 'surf_w'), (LEX, 'surf_v')]
        before = [self.row(sid, mapname) for sid, mapname in keep]
        for sid, mapname in keep + [(LEX, 'surf_u')]:
            self.upload(sid, mapname, 0, 600, body=self.rec(mapname, 600, ' ' + sid))
        n = self.sync()
        self.assertEqual((n['kept_lobby'], n['displaced'], n['added']), (5, 1, 1))
        self.assertEqual([self.row(sid, mapname) for sid, mapname in keep], before)
        self.assertEqual(self.row(LEX, 'surf_u')['node'], 'tasup')

    def test_a_tie_keeps_a_standing_upload(self):
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        tied = self.replay(LEX, 'surf_y', 0, 600, at=1795400000)          # e.g. its reject withdrawn
        self.assertEqual(sum(self.sync().values()), 0)
        self.assertEqual(self.restand(tied), 'kept')                       # surfd's tie rule too
        self.assertEqual(self.row(LEX, 'surf_y')['node'], 'tasup')

    def test_a_lobby_row_whose_recording_cannot_stand_again_keeps_the_slot(self):
        gone = self.recorded(LEX, 'surf_y', 0, 650)
        with sqlite3.connect(self.db) as c:
            c.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'reject', 1795400001)", (gone,))
        other = self.replay(ROU, 'surf_q', 0, 700)                    # another course's recording
        self.lobby(ROU, 'surf_y', 0, 700)
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE runs SET replay_id = ? WHERE player = ? AND map = ?', (other, ROU, 'surf_y'))
        before = (self.row(LEX, 'surf_y'), self.row(ROU, 'surf_y'))
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.upload(ROU, 'surf_y', 0, 600, body=self.rec('surf_y', 601))
        n = self.sync()
        self.assertEqual((n['kept_lobby'], n['displaced'], n['added']), (2, 0, 0))
        self.assertEqual((self.row(LEX, 'surf_y'), self.row(ROU, 'surf_y')), before)

    def test_a_set_aside_lobby_row_still_blocks_a_faster_upload_beside_a_recorded_one(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        self.lobby(LEX, 'surf_y', 0, 700, at=1795300000)
        with sqlite3.connect(self.db) as c:
            c.execute("UPDATE runs SET tier = 'community^-1795300000' WHERE player = ? AND ticks = 700", (LEX,))
        before = self.row(LEX, 'surf_y')
        self.upload(LEX, 'surf_y', 0, 600)
        self.assertEqual(self.sync()['kept_lobby'], 1)
        self.assertEqual(self.row(LEX, 'surf_y'), before)

    def test_a_lobby_recording_that_beats_a_standing_upload_takes_the_slot(self):
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        fast = self.replay(LEX, 'surf_y', 0, 550)            # e.g. its reject withdrawn: no row of its own yet
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled'], n['kept_lobby'], n['unreps']), (1, 1, 1, 1))
        self.assertEqual(self.board('surf_y'), [(LEX, 'RecName', 8250, fast)])
        self.assertEqual(self.restand(fast), 'kept')
        self.assertEqual(sum(v for k, v in self.sync().items() if k != 'kept_lobby'), 0)

    def test_a_faster_lobby_post_between_the_plan_and_the_lock(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        real, calls = T.plan, []

        def plan(db, key, *a, **kw):
            out = real(db, key, *a, **kw)
            if not calls:
                calls.append([x for x, _ in out])
                self.recorded(LEX, 'surf_y', 0, 550, at=1795600000)    # submit_run's upsert lands first
            return out
        T.plan = plan
        try:
            n = self.sync()
        finally:
            T.plan = real
        self.assertEqual(calls, [['displaced', 'added']])
        self.assertEqual((n['displaced'], n['added'], n['reps']), (0, 0, 0))
        self.assertEqual((self.row(LEX, 'surf_y')['ticks'], self.row(LEX, 'surf_y')['node']), (550, 'p27620'))
        self.assertEqual(self.tasreps(), [])

    def test_a_lobby_post_that_beats_the_upload_later_takes_the_slot(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        fast = self.recorded(LEX, 'surf_y', 0, 550, at=1795600000)    # submit_run: strictly faster, over our row
        n = self.sync()
        self.assertEqual((n['kept_lobby'], n['unreps'], n['displaced'], n['added']), (1, 1, 0, 0))
        self.assertEqual(self.board('surf_y'), [(LEX, 'Proto', 8250, fast)])

    def test_an_upload_the_game_cannot_play_never_beats_a_recorded_lobby_run(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        unplayable = self.rec('surf_y', 600).replace(b'begin', b'\nbegin')         # a blank line ends the scan
        self.upload(LEX, 'surf_y', 0, 600, body=unplayable)
        self.upload(ROU, 'surf_y', 0, 600, body=unplayable + b'1\n')                # an empty slot: as P1806
        n = self.sync()
        self.assertEqual((n['kept_lobby'], n['displaced'], n['added'], n['norep']), (1, 0, 1, 2))
        self.assertEqual(self.row(LEX, 'surf_y'), before)
        self.assertEqual(self.row(ROU, 'surf_y')['replay_id'], 0)
        keep = self.replay(ROU, 'surf_y', 0, 650)            # a recorded lobby run under the unwatchable upload
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled']), (1, 1))
        self.assertEqual(self.row(ROU, 'surf_y')['replay_id'], keep)

    def test_after_a_reject_uploads_only_fill_an_empty_slot(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        self.replay(LEX, 'surf_y', 0, 600, rejected=True)    # the faster run, rejected; restand stood the 650
        self.replay(ROU, 'surf_y', 0, 600, rejected=True)    # ROU's only run, rejected: an empty slot
        before = self.row(LEX, 'surf_y')
        for ticks in (600, 601, 500):                        # the same run, the run with its end edited, any other
            self.upload(LEX, 'surf_y', 0, ticks, body=self.rec('surf_y', ticks, ' edited'))
            n = self.sync()
            self.assertEqual((n['kept_lobby'], n['displaced'], n['added']), (1, 0, 0))
            self.assertEqual(self.row(LEX, 'surf_y'), before)
        self.upload(ROU, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.assertEqual(self.sync()['added'], 1)           # as since P1806 (BACKLOG P2461: tasupd's to refuse)

    def test_a_rejected_upload_copy_keeps_later_uploads_off_the_lobby_row(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        rep = self.row(LEX, 'surf_y')['replay_id']
        with sqlite3.connect(self.db) as c:
            c.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'reject', 1795528495)", (rep,))
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled']), (1, 1))
        self.assertEqual(self.row(LEX, 'surf_y'), before)
        self.upload(LEX, 'surf_y', 0, 599, body=self.rec('surf_y', 599, ' comment mine'))
        n = self.sync()
        self.assertEqual((n['kept_lobby'], n['displaced']), (1, 0))
        self.assertEqual(self.row(LEX, 'surf_y'), before)

    def test_a_reject_on_the_course_gives_the_slot_back_to_the_lobby_run(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        self.replay(LEX, 'surf_y', 0, 700, rejected=True)   # e.g. the lobby original of an edited upload
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled'], n['kept_lobby']), (1, 1, 1))
        self.assertEqual(self.row(LEX, 'surf_y'), before)
        self.upload(ROU, 'surf_q', 0, 600, body=self.rec('surf_q', 600))
        self.replay(ROU, 'surf_q', 0, 700, rejected=True)   # no lobby run to stand: the upload stays (P1806)
        self.assertEqual(self.sync()['added'], 1)

    def sneaky(self, mapname, ticks):
        """A header line the game's 4095-byte reads split into a `begin`; recpublic drops the line whole."""
        return (b'FTESURF-REC 5\nmap %s\ntrack 0\ntickrate 0.015\nplat ' % mapname.encode() + b'x' * 4090
                + b'Ybegin\n\nforeign test\nmoves recorded\nbegin\n%d 0 0 0 0 0 0 0 0 0 0 0 0 0\n' % ticks)

    def test_an_upload_whose_served_copy_the_game_cannot_play_gets_no_rep(self):
        body = self.sneaky('surf_y', 600)
        self.assertEqual((T.game_finds_begin(body), T.game_finds_begin(R.public_bytes(body, True)),
                          T.served_finds_begin(body)), (True, False, False))
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        self.upload(LEX, 'surf_y', 0, 600, body=body)
        self.assertEqual(self.sync()['kept_lobby'], 1)
        self.assertEqual(self.row(LEX, 'surf_y'), before)

    def test_an_oversize_rate_is_not_expanded_or_accepted(self):
        head = b'FTESURF-REC 5\nmap surf_y\ntickrate 0.015' + b'0' * 4078    # `movetickrate ` + this token: 4096
        body = head + b'\nmovetickrate 0\nbegin\n600\n'
        self.assertLessEqual(max(map(len, body.split(b'\n'))), T.LINE_MAX)
        # recpublic now drops the oversized numeric token before the clock rewrite.
        public = R.public_bytes(body, True)
        self.assertNotIn(b'\ntickrate ', public)
        self.assertEqual((T.game_finds_begin(body), T.game_finds_begin(public),
                          T.served_finds_begin(body)), (True, True, False))

    def test_a_blocked_faster_upload_leaves_the_one_standing(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        now = self.row(LEX, 'surf_y')
        with sqlite3.connect(self.db) as c:                 # a lobby row surfd set aside
            c.execute(S._UPSERT_RUN, ('surf_y', 0, 0, 'community^-1795300000', 'tas', LEX, 'LobbyName', 700, 66.6667,
                                      10500, 4718985, 'p27620', '', 1795300000, 0, 0, 0, 0))
        self.upload(LEX, 'surf_y', 0, 550, body=self.rec('surf_y', 550))
        n = self.sync()
        self.assertEqual((n['kept_lobby'], n['removed'], n['added']), (0, 0, 0))
        self.assertEqual(self.row(LEX, 'surf_y'), now)

    def test_real_recordings_are_served_playable(self):
        root = Path(__file__).resolve().parent.parent / 'ftesurf' / 'cfg' / 'test'
        recs = sorted(root.glob('p*.rec'))
        self.assertGreaterEqual(len(recs), 4)
        longest = 0
        for p in recs:
            data = p.read_bytes()
            head = data.split(b'\nbegin', 1)[0]
            longest = max([longest] + [len(line) for line in head.split(b'\n')])
            if T.game_finds_begin(data):
                self.assertTrue(T.served_finds_begin(data) and T.plays_as_checked(data), p.name)
                self.assertTrue(T.game_finds_begin(R.public_bytes(data, True)), p.name)
        self.assertGreater(longest, 1024)                     # p492voy.rec's pmpin line: 1032

    def test_finish_projection_preserves_integral_counter_and_position(self):
        for suffix in (b' 0.0 0 0', b' 0 malformed', b' 1' * 18):
            raw = self.rec('surf_x', 321) + b'end 321' + suffix + b'\n'
            self.assertTrue(T.plays_as_checked(raw))
            self.assertEqual(R.public_bytes(raw, True).splitlines()[-1].split()[:2], [b'end', b'321'])
        from unittest.mock import patch
        with patch.object(T.recpublic, 'pieces', return_value=iter(R.public_bytes(raw, True).splitlines(True)[:-1])):
            self.assertFalse(T.plays_as_checked(raw))

    def test_indexed_bot_placeholders_preserve_the_checked_line(self):
        hdr = self.rec('surf_x', 321).split(b'begin\n')[0] + b'begin\n'
        pose = b'1.01 2 3 4 5 6 7'
        raw = hdr + pose + b' - 87.5 1 na 300 -20 -\n\tend 321 1.0 0 0\n'
        self.upload(LEX, 'surf_x', 0, 321, body=raw)
        self.sync()
        rep = self.row(LEX, 'surf_x')['replay_id']
        self.assertEqual(self.fetch(rep), (200, hdr + pose + b' 0 87.5 1 0 1 -1 0\nend 321 1 0 0\n'))
        self.assertEqual(self.tasreps()[0][-1], hashlib.sha256(raw).hexdigest())
        self.assertFalse(T.plays_as_checked(raw.replace(b' 6 7 ', b' 6 - ')))

    def test_indented_events_are_not_indented_samples(self):
        rec = self.rec('surf_x', 321)
        for indent in (b'  ', b'\t'):
            raw = rec + indent + b'cp 1 3\n' + indent + b'end 321 1.0 0 0\n'
            self.assertTrue(T.plays_as_checked(raw))
            self.assertEqual(R.public_bytes(raw, True).splitlines()[-2:], [b'cp 1 3', b'end 321 1 0 0'])
            skipped = rec + indent + rec.splitlines()[-1] + b'\n'
            self.assertFalse(T.plays_as_checked(skipped))
            self.assertEqual(R.public_bytes(skipped, True), R.public_bytes(rec, True))

    def test_projected_upload_keeps_accepted_pose_prefixes(self):
        for n in (15, 16, 18):
            raw = self.rec('surf_x', 321, ' 7' * (n-14)).replace(b'begin\n', b'begin suffix\n')
            self.assertTrue(T.plays_as_checked(raw))
            shown = R.public_bytes(raw, True)
            self.assertTrue(T.game_finds_begin(shown))
            self.assertNotIn(b'suffix', shown)
            self.assertEqual(len(shown.splitlines()[-1].split()), 14 if n < 17 else 17)
        self.upload(LEX, 'surf_x', 0, 321, body=raw)
        self.sync()
        rep = self.row(LEX,'surf_x')['replay_id']
        self.assertEqual(self.fetch(rep), (200, shown))
        # Another pass keeps the old stored bytes; projection happens on the read.
        self.sync()
        self.assertEqual(self.fetch(rep), (200, shown))
        self.assertEqual(self.tasreps()[0][-1], hashlib.sha256(raw).hexdigest())

    def test_the_game_plays_the_samples_tasupd_checked(self):
        sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
        import tasplaus
        head = self.rec('surf_y', 600).split(b'begin\n')[0] + b'begin\n'
        good = b'1 0 0 0 0 0 0 0 0 0 0 0 0 0\n'
        cases = [(good * 3, True), (good + b'in 1 2 3\nend 600\n\r\n', True), (b'\r' + good, False),
                 (b'+1 0 0 0 0 0 0 0 0 0 0 0 0 0\n.5 0 0 0 0 0 0 0 0 0 0 0 0 0\n' + good, True),  # neither's sample
                 (b' ' + good, False),                       # indented: tasplaus checks it, the game skips it
                 (b'\t' + good, False), ('\u3000'.encode() + good, False),
                 (b'1 2 3 4 5 6 7 8 9 10 11 12 13\n' + good, False),      # 13 columns: played, never checked
                 (b'-x 0 0 0 0 0 0 0 0 0 0 0 0 0\n', False), (b'- 1 0 0 0 0 0 0 0 0 0 0 0 0 0\n', False),
                 (b'-.5 0 0 0 0 0 0 0 0 0 0 0 0 0\n' + good, False),      # a number, played; tasplaus wants a digit
                 (b'1 a 0 0 0 0 0 0 0 0 0 0 0 0\n', False), (b'1 1e999 0 0 0 0 0 0 0 0 0 0 0 0\n', False),
                 (b'1 ' + b'0' * 41 + b' 0 0 0 0 0 0 0 0 0 0 0 0\n', False),
                 (good + b'note ' + b'x' * 4096 + b'\n', False)]  # a line the game's reads split
        for body, want in cases:
            data = head + body
            self.assertEqual(T.plays_as_checked(data), want, body[:40])
            if want:
                game = sum(1 for line in data.split(b'begin\n', 1)[1].split(b'\n')
                           if line.replace(b'\r', b'')[:1] in (b'-', b'0', b'1', b'2', b'3', b'4', b'5', b'6', b'7',
                                                                 b'8', b'9') and line[:1] != b'')
                self.assertEqual(game, len(tasplaus.read(text=data.decode('utf-8', 'replace')).samples), body[:40])
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        self.upload(LEX, 'surf_y', 0, 600, body=head + b' ' + good)
        self.assertEqual(self.sync()['kept_lobby'], 1)       # an indented copy plays nothing: the lobby run stays
        self.assertEqual(self.row(LEX, 'surf_y'), before)

    def test_what_qc_tokenize_reads_otherwise_is_refused(self):
        head = self.rec('surf_y', 600).split(b'begin\n')[0]
        good = b'begin\n1 0 0 0 0 0 0 0 0 0 0 0 0 0\n'
        self.assertTrue(T.plays_as_checked(head + good))
        for extra in (b'"movetickrate" 0.0075\n', b'note a "b"\n', b'note a//b\n', b'note a:b\n', b'zone {1}\n',
                      b"note it's\n", b'note a,b\n', b'note \\x\n', b'note \x01\n', b'note \x7f\n'):
            self.assertFalse(T.plays_as_checked(head + extra + good), extra)
            self.assertFalse(T.plays_as_checked(head + good + extra.replace(b'note', b'end')), extra)
        for name in (b"owner [WoS] Proto\n", b"owner Jargon's: {x}, (y); \"z\" //\n",
                     b"propmiss 3 models\\props\\rock(2).mdl jim's_crate.mdl [x],y\n",
                     b'signed server [AU] World of Surf #1\n', b'endedge 9\n'):
            self.assertTrue(T.plays_as_checked(head + name + good), name)   # names are read to the line's end
        self.assertTrue(T.plays_as_checked(head + good + b"takeover 120 [WoS] Rounin's\nend 600\n"))
        self.assertFalse(T.plays_as_checked(head + b'"owner" x\n' + good))  # a quoted key is no name line
        for line in (b'tickrate 0.01_5\n', b'movetickrate 1_0\n', b'tickrate\n', b' tickrate 0x1\n'):
            self.assertFalse(T.plays_as_checked(head + line + good), line)    # stof stops at `_`; float() does not
        for line in (b'end 6_00\n', b'end\n', b'end 600.0\n', b'\tend 6_00\n', b'leg 1e0\n', b'startseg 2.0\n',
                     b'leg 0000000000000000001\n', b'startseg 0000000000000000002\n', b'track 0000000000000000003\n'):
            self.assertFalse(T.plays_as_checked(head + good + line), line)
        real = T.MAX_LINES
        T.MAX_LINES = 30
        try:
            self.assertEqual((T.plays_as_checked(head + good + b'in 1\n' * 20),
                              T.plays_as_checked(head + good + b'in 1\n' * 30)), (True, False))
        finally:
            T.MAX_LINES = real

    def test_a_refused_upload_is_read_once(self):
        body = self.rec('surf_z', 1000) + b'note a:b\n'
        self.upload(ROU, 'surf_z', 0, 1000, body=body)
        sha = hashlib.sha256(body).hexdigest()
        mark = Path(S.TASUP_DIR) / T.REFUSED / sha
        self.sync(dry_run=True)
        self.assertFalse(mark.exists())                      # a dry run writes no mark
        self.sync()
        self.assertTrue(mark.exists())
        self.assertEqual(self.row(ROU, 'surf_z')['replay_id'], 0)
        Path(U.rec_path(self.store, sha)).unlink()           # not read again: the mark answers
        logged = []
        T.sync(self.store, self.db, log=logged.append, tasup_dir=S.TASUP_DIR, warn_all=True)
        self.assertTrue(any(x.startswith('copy skipped surf_z/0') for x in logged), logged)
        self.sync(withdraw=True)                             # no shown upload names it: swept
        self.assertFalse(mark.exists())

    def p1870_copy(self, sid, mapname, ticks):
        """An upload filed with a copy the way P1870 checked it (begin found in the file only): self.sneaky's shape."""
        rid = self.upload(sid, mapname, 0, ticks, body=self.sneaky(mapname, ticks))
        real = T.plays_as_checked
        T.plays_as_checked = T.game_finds_begin
        try:
            self.assertEqual(self.sync()['reps'], 1)
        finally:
            T.plays_as_checked = real
        return rid, self.row(sid, mapname)['replay_id']

    def test_a_recheck_sticks_for_a_reviewed_copy(self):
        rid, rep = self.p1870_copy(LEX, 'surf_y', 600)
        with sqlite3.connect(self.db) as c:
            c.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'approve', 1795528495)", (rep,))
        keep = self.replay(LEX, 'surf_y', 0, 650)            # a slower lobby run under it
        logged = []
        n = T.sync(self.store, self.db, log=logged.append, tasup_dir=S.TASUP_DIR, dry_run=True, recheck=True)
        self.assertEqual((n['removed'], n['refilled']), (1, 1))
        self.assertTrue(any(x.startswith('recheck refused surf_y/0') for x in logged), logged)
        self.assertFalse((Path(S.TASUP_DIR) / T.REFUSED).exists())   # a dry run marks nothing
        n = self.sync(recheck=True)
        self.assertEqual((n['removed'], n['refilled'], n['unreps']), (1, 1, 1))   # refused: not kept for its review
        n = self.sync()
        self.assertEqual(sum(n.values()) - n['kept_lobby'] - n['norep'], 0)        # and it stays off
        self.assertEqual((self.row(LEX, 'surf_y')['replay_id'], self.fetch(rep)[0]), (keep, 404))

    def test_a_recheck_that_cannot_read_a_copy_says_so_and_fails(self):
        if os.geteuid() == 0:
            self.skipTest('root ignores the mode bits')
        import contextlib
        import io
        rid, rep = self.p1870_copy(ROU, 'surf_q', 600)
        keep = self.replay(ROU, 'surf_q', 0, 650)
        with sqlite3.connect(self.db) as c:                  # parked: the plan leaves it to the walk
            c.execute('UPDATE accounts SET banned_at = 9 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, True, S.TIERS_IMPORTED)
        path = next((Path(S.TASUP_DIR) / 'surf_q' / 'main').iterdir())
        args = ['--store', str(self.store), '--db', str(self.db), '--tasup-dir', S.TASUP_DIR, '--quiet', '--recheck']
        out = io.StringIO()
        os.chmod(path, 0)
        try:
            with contextlib.redirect_stdout(out):
                rc = T.main(args)
        finally:
            os.chmod(path, 0o644)
        self.assertEqual(rc, 1)
        self.assertIn('recheck unreadable', out.getvalue())
        self.assertIn('unchecked=1', out.getvalue())
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(T.main(args), 0)                # readable again: refused and marked
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 0 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, False, S.TIERS_IMPORTED)
        self.sync()
        self.assertEqual(self.row(ROU, 'surf_q')['replay_id'], keep)

    def test_a_recheck_that_cannot_mark_a_refused_copy_fails(self):
        if os.geteuid() == 0:
            self.skipTest('root ignores the mode bits')
        import contextlib
        import io
        self.p1870_copy(ROU, 'surf_q', 600)
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 9 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, True, S.TIERS_IMPORTED)
        marks = Path(S.TASUP_DIR) / T.REFUSED
        marks.mkdir()
        os.chmod(marks, 0o555)
        out = io.StringIO()
        try:
            with contextlib.redirect_stdout(out):
                rc = T.main(['--store', str(self.store), '--db', str(self.db), '--tasup-dir', S.TASUP_DIR, '--quiet',
                             '--recheck'])
        finally:
            os.chmod(marks, 0o755)
        self.assertEqual(rc, 1)
        self.assertIn('copy mark failed', out.getvalue())
        self.assertIn('unchecked=1', out.getvalue())

    def test_a_recheck_reaches_a_banned_players_copy(self):
        rid, rep = self.p1870_copy(ROU, 'surf_q', 600)
        keep = self.replay(ROU, 'surf_q', 0, 650)
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 9 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, True, S.TIERS_IMPORTED)
        self.sync(recheck=True)                              # the plan leaves a banned player alone; the walk does not
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 0 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, False, S.TIERS_IMPORTED)
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled']), (1, 1))
        self.assertEqual(self.row(ROU, 'surf_q')['replay_id'], keep)

    def test_a_recheck_sweeps_an_older_versions_unnamed_copy(self):
        orphan = Path(S.TASUP_DIR) / 'surf_q' / 'main' / ('tasup-7-%s.rec' % ('a' * 16))
        orphan.parent.mkdir(parents=True)
        orphan.write_bytes(self.sneaky('surf_q', 600))       # made, then left unnamed: not an hour old yet
        self.sync()
        self.assertTrue(orphan.exists())
        self.sync(recheck=True)
        self.assertFalse(orphan.exists())

    def test_a_mark_stays_while_a_parked_row_names_its_copy(self):
        rid, rep = self.p1870_copy(ROU, 'surf_q', 600)
        keep = self.replay(ROU, 'surf_q', 0, 650)
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 9 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, True, S.TIERS_IMPORTED)
        self.sync(recheck=True)
        mark = Path(S.TASUP_DIR) / T.REFUSED / self.tasreps()[0][7]
        os.utime(mark, (1, 1))
        self.set_state(rid, 'held')                          # no shown upload has the sha; the parked row's copy does
        self.sync()
        self.assertTrue(mark.exists())
        self.set_state(rid, 'shown')
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 0 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, False, S.TIERS_IMPORTED)
        self.sync()
        self.assertEqual(self.row(ROU, 'surf_q')['replay_id'], keep)

    def test_a_mark_that_cannot_be_written_is_logged(self):
        self.p1870_copy(ROU, 'surf_q', 600)
        Path(S.TASUP_DIR, T.REFUSED).write_bytes(b'')       # a file where the mark directory goes
        logged = []
        T.sync(self.store, self.db, log=logged.append, tasup_dir=S.TASUP_DIR, recheck=True)
        self.assertTrue(any(x.startswith('copy mark failed') for x in logged), logged)
        self.assertEqual(self.row(ROU, 'surf_q')['replay_id'], 0)   # refused all the same, this pass

    def test_a_physics_hold_never_beats_a_lobby_run_and_a_record_does(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        rid = self.upload(LEX, 'surf_y', 0, 500, body=self.rec('surf_y', 500))
        hold = self.upload(ROU, 'surf_y', 0, 500, body=self.rec('surf_y', 501))
        with sqlite3.connect(self.store) as s:                # tasplaus's HOLD, shown unapproved (P1871)
            s.execute("UPDATE runs SET verdict = 'HOLD', unchecked = 1 WHERE id IN (?, ?)", (rid, hold))
        n = self.sync()
        self.assertEqual((n['kept_lobby'], n['added'], n['displaced']), (1, 1, 0))    # an empty slot takes it (P1806)
        self.assertEqual(self.row(LEX, 'surf_y'), before)
        keep = self.replay(ROU, 'surf_y', 0, 650)            # a lobby recording under the standing HOLD
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled']), (1, 1))
        self.assertEqual(self.row(ROU, 'surf_y')['replay_id'], keep)
        with sqlite3.connect(self.store) as s:                # the owner approves it
            s.execute('UPDATE runs SET reviewed_at = 5 WHERE id = ?', (rid,))
        self.assertEqual(self.sync()['displaced'], 1)
        self.recorded(LEX, 'surf_w', 0, 650)
        rec = self.upload(LEX, 'surf_w', 0, 500, body=self.rec('surf_w', 500))
        with sqlite3.connect(self.store) as s:                # a record P1716 published with a note: PASS, unchecked
            s.execute('UPDATE runs SET unchecked = 1 WHERE id = ?', (rec,))
        self.assertEqual(self.sync()['displaced'], 1)

    def test_a_pass_defers_full_reads_past_its_budget(self):
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000))
        real = T.CHECK_BUDGET
        T.CHECK_BUDGET = -1
        try:
            n = self.sync()
        finally:
            T.CHECK_BUDGET = real
        self.assertEqual((n['deferred'], n['added'], self.rows()), (1, 0, []))
        self.assertEqual(self.sync()['added'], 1)            # the next pass, inside its budget

    def deferring(self):
        real = T.CHECK_BUDGET
        T.CHECK_BUDGET = -1
        try:
            return self.sync()
        finally:
            T.CHECK_BUDGET = real

    def test_a_deferred_course_still_takes_a_removed_upload_off(self):
        u1 = self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000))
        self.sync()
        self.set_state(u1, 'removed')
        self.upload(ROU, 'surf_z', 0, 900, body=self.rec('surf_z', 900))   # needs a read the pass has no time for
        n = self.deferring()
        self.assertEqual((n['deferred'], n['removed'], n['added']), (1, 1, 0))
        self.assertEqual(self.rows(), [])
        self.assertEqual(self.sync()['added'], 1)

    def test_a_deferred_course_keeps_its_standing_upload(self):
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000))
        self.sync()
        rows = self.rows()
        self.upload(ROU, 'surf_z', 0, 900, body=self.rec('surf_z', 900))
        n = self.deferring()
        self.assertEqual((n['deferred'], sum(n.values()) - n['deferred']), (1, 0))
        self.assertEqual(self.rows(), rows)

    def test_a_deferred_course_leaves_a_standing_upload_whose_copy_needs_a_read(self):
        body = self.rec('surf_z', 1000)
        self.upload(ROU, 'surf_z', 0, 1000, body=body, stored=b'not its sha')   # rep 0, as P1806 files it
        self.sync()
        self.recorded(LEX, 'surf_y', 0, 650)
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        rows = self.rows()
        for p in Path(S.TASUP_DIR).rglob('tasup-*.rec'):     # LEX's copy lost; its source is fine
            p.unlink()
        n = self.deferring()
        self.assertEqual((n['deferred'], n['removed'], n['refilled']), (2, 0, 0))
        self.assertEqual(self.rows(), rows)

    def test_a_copy_that_comes_and_goes_cannot_loop_a_deferral(self):
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000))
        self.upload(ROU, 'surf_z', 0, 900, body=self.rec('surf_z', 900))
        real, flip = T.has_copy, [True]                     # absent for copy_rec, then there, then absent...

        def has_copy(*a):
            flip[0] = not flip[0]
            return flip[0]
        T.has_copy = has_copy
        try:
            n = self.deferring()
        finally:
            T.has_copy = real
        self.assertEqual(n['deferred'], 1)

    def test_a_recheck_trusts_no_older_unnamed_copy_in_its_own_plan(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        body = self.sneaky('surf_y', 600)
        rid = self.upload(LEX, 'surf_y', 0, 600, body=body)
        old = Path(S.TASUP_DIR) / 'surf_y' / 'main' / (T.LEAF % (rid, hashlib.sha256(body).hexdigest()[:16]))
        old.parent.mkdir(parents=True)
        old.write_bytes(body)                                # an older version's unnamed copy of it
        dry = self.sync(recheck=True, dry_run=True)
        self.assertTrue(old.exists())
        n = self.sync(recheck=True)
        self.assertEqual((dry, n['displaced'], n['added']), (n, 0, 0))
        self.assertEqual(self.row(LEX, 'surf_y'), before)

    def test_a_dry_run_plans_past_a_refusal_as_the_real_pass_does(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        v = self.upload(LEX, 'surf_y', 0, 610, body=self.rec('surf_y', 610))
        self.sync()
        with sqlite3.connect(self.db) as c:                  # its copy is kept for the review below
            c.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'approve', 1795528495)",
                      (self.row(LEX, 'surf_y')['replay_id'],))
        w = self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        self.upload(LEX, 'surf_y', 0, 500, body=self.sneaky('surf_y', 500))
        self.set_state(w, 'removed')
        dry = self.sync(dry_run=True)
        real = self.sync()
        self.assertEqual((dry, real['added'], self.row(LEX, 'surf_y')['runid']), (real, 1, 'tasup-%d' % v))

    def test_a_recheck_trusts_no_older_copy_it_could_not_unlink(self):
        if os.geteuid() == 0:
            self.skipTest('root ignores the mode bits')
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        body = self.sneaky('surf_y', 600)
        rid = self.upload(LEX, 'surf_y', 0, 600, body=body)
        old = Path(S.TASUP_DIR) / 'surf_y' / 'main' / (T.LEAF % (rid, hashlib.sha256(body).hexdigest()[:16]))
        old.parent.mkdir(parents=True)
        old.write_bytes(body)
        os.chmod(old.parent, 0o555)                          # the unlink fails (EACCES)
        try:
            dry = self.sync(recheck=True, dry_run=True)
            n = self.sync(recheck=True)
        finally:
            os.chmod(old.parent, 0o755)
        self.assertEqual((dry, n['displaced'], n['added'], n['reps']), (n, 0, 0, 0))
        self.assertEqual((self.row(LEX, 'surf_y'), self.tasreps()), (before, []))

    def test_a_recheck_trusts_no_older_copy_in_a_directory_it_cannot_list(self):
        if os.geteuid() == 0:
            self.skipTest('root ignores the mode bits')
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        body = self.sneaky('surf_y', 600)
        rid = self.upload(LEX, 'surf_y', 0, 600, body=body)
        old = Path(S.TASUP_DIR) / 'surf_y' / 'main' / (T.LEAF % (rid, hashlib.sha256(body).hexdigest()[:16]))
        old.parent.mkdir(parents=True)
        old.write_bytes(body)
        os.chmod(old.parent, 0o111)                          # opened by name, never listed
        try:
            dry = self.sync(recheck=True, dry_run=True)
            n = self.sync(recheck=True)
        finally:
            os.chmod(old.parent, 0o755)
        self.assertEqual((dry, n['displaced'], n['added'], n['reps']), (n, 0, 0, 0))
        self.assertEqual((self.row(LEX, 'surf_y'), self.tasreps()), (before, []))

    def test_a_recheck_trusts_no_copy_a_row_names_with_another_sha(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        body = self.sneaky('surf_y', 600)
        rid = self.upload(LEX, 'surf_y', 0, 600, body=body)
        sha = hashlib.sha256(body).hexdigest()
        leaf = T.LEAF % (rid, sha[:16])
        old = Path(S.TASUP_DIR) / 'surf_y' / 'main' / leaf
        old.parent.mkdir(parents=True)
        old.write_bytes(body)
        with sqlite3.connect(self.db) as c:                  # a row naming it, its sha in another spelling
            c.execute("INSERT INTO replays (map, map_dir, track, leg, leaf, tier, style, player, name, ticks, tickrate,"
                      " millis, flags, node, submitted, kind, sha) VALUES ('surf_y', 'surf_y', 0, 0, ?, 'community^x', 'tas',"
                      " ?, 'n', 600, 66.6667, 9000, 0, 'tasup', 1, 'tasup', ?)", (leaf, LEX, sha.upper()))
        n = self.sync(recheck=True)
        self.assertEqual((n['displaced'], n['added'], n['reps']), (0, 0, 0))
        self.assertEqual(self.row(LEX, 'surf_y'), before)

    def test_a_recheck_keeps_trusting_the_copies_rows_name(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        body = self.rec('surf_y', 600)
        self.upload(LEX, 'surf_y', 0, 600, body=body)
        self.assertEqual(self.sync()['displaced'], 1)
        before = (self.row(LEX, 'surf_y'), self.tasreps())
        os.unlink(U.rec_path(self.store, hashlib.sha256(body).hexdigest()))    # tasupd's file goes, our copy stays
        n = self.sync(recheck=True)
        self.assertEqual(sum(n[k] for k in ('added', 'displaced', 'updated', 'removed', 'refilled', 'unreps')), 0)
        self.assertEqual((self.row(LEX, 'surf_y'), self.tasreps()), before)

    def test_a_recheck_sweeps_an_unnamed_copy_dated_ahead(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        body = self.sneaky('surf_y', 600)
        rid = self.upload(LEX, 'surf_y', 0, 600, body=body)
        old = Path(S.TASUP_DIR) / 'surf_y' / 'main' / (T.LEAF % (rid, hashlib.sha256(body).hexdigest()[:16]))
        old.parent.mkdir(parents=True)
        old.write_bytes(body)
        ahead = time.time() + 3600
        os.utime(old, (ahead, ahead))
        n = self.sync(recheck=True)
        self.assertEqual((n['displaced'], n['added'], old.exists()), (0, 0, False))
        self.assertEqual(self.row(LEX, 'surf_y'), before)

    def test_the_first_courses_checked_move_every_five_minutes(self):
        keys = {('surf_%02d' % i, 0, LEX) for i in range(12)}
        orders = [T.pass_order(keys, w * 300 + 7) for w in range(40)]
        for o in orders:
            i = o.index(min(keys))
            self.assertEqual(o[i:] + o[:i], sorted(keys))      # a rotation of key order
        self.assertGreater(len({o[0] for o in orders}), 4)
        self.assertEqual(T.pass_order(keys, 2700), T.pass_order(keys, 2999))
        self.assertGreater(sum(a != b for a, b in zip(orders, orders[1:])), 30)   # every window, not every other

    def test_a_marked_copy_in_place_gets_no_rep_when_the_lobby_run_goes_mid_pass(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        body = self.sneaky('surf_y', 600)
        u = self.upload(LEX, 'surf_y', 0, 600, body=body)
        sha = hashlib.sha256(body).hexdigest()
        old = Path(S.TASUP_DIR) / 'surf_y' / 'main' / (T.LEAF % (u, sha[:16]))
        old.parent.mkdir(parents=True)
        old.write_bytes(body)                                # an older version's copy of it, unnamed ...
        T.mark_refused(S.TASUP_DIR, sha, lambda s: None)     # ... and refused since
        self.upload(LEX, 'surf_y', 0, 610, body=self.rec('surf_y', 610))
        real, calls = T.plan, []

        def plan(db, key, *a, **kw):
            out = real(db, key, *a, **kw)
            if not calls:
                calls.append([x for x, _ in out])
                with sqlite3.connect(self.db) as c:          # the lobby run is deleted before the lock
                    c.execute("DELETE FROM runs WHERE map = 'surf_y' AND node <> 'tasup'")
                    c.execute("DELETE FROM replays WHERE map = 'surf_y' AND kind = 'run'")
            return out
        T.plan = plan
        try:
            self.sync()
        finally:
            T.plan = real
        self.assertEqual(calls[0][-2:], ['displaced', 'added'])
        row = self.row(LEX, 'surf_y')
        self.assertEqual((row['runid'], row['replay_id']), ('tasup-%d' % u, 0))   # faster, but nothing to watch
        self.assertNotIn(sha, [r[-1] for r in self.tasreps()])

    def test_a_pass_finding_another_running_changes_nothing(self):
        import fcntl
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000))
        os.makedirs(S.TASUP_DIR, exist_ok=True)
        logged = []
        with open(os.path.join(S.TASUP_DIR, '.tasindex.lock'), 'a') as held:
            fcntl.flock(held, fcntl.LOCK_EX)
            n = T.sync(self.store, self.db, log=logged.append, tasup_dir=S.TASUP_DIR)
        self.assertEqual((sum(n.values()), n['busy'], self.rows()), (1, 1, []))
        self.assertTrue(any(x.startswith('tasindex busy') for x in logged), logged)
        import contextlib
        import io
        with open(os.path.join(S.TASUP_DIR, '.tasindex.lock'), 'a') as held:
            fcntl.flock(held, fcntl.LOCK_EX)
            args = ['--store', str(self.store), '--db', str(self.db), '--tasup-dir', S.TASUP_DIR, '--quiet']
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual((T.main(args), T.main(args + ['--withdraw']), T.main(args + ['--recheck']),
                                  T.main(args + ['--dry-run']), T.main(args + ['--full'])), (0, 75, 75, 75, 75))
            self.assertEqual(out.getvalue().count(' busy=1'), 5)
        self.assertEqual(self.sync()['added'], 1)

    def test_the_budget_reaches_other_courses_first_each_pass(self):
        keys = {('a', 0, '1'), ('b', 0, '1'), ('c', 0, '1')}
        self.assertEqual(T.pass_order(keys, 0), T.pass_order(keys, 299))     # one order a 5-minute window
        self.assertEqual(sorted(T.pass_order(keys, 12345)), sorted(keys))
        self.assertEqual(T.pass_order(set(), 0), [])
        ten = sorted({('m%d' % i, 0, '1') for i in range(10)})
        starts = [ten.index(T.pass_order(set(ten), w * 300)[0]) for w in range(6)]
        self.assertNotEqual([b - a for a, b in zip(starts, starts[1:])], [1] * 5)   # not one course a window

    def test_a_marked_faster_upload_does_not_hide_a_playable_one(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.upload(LEX, 'surf_y', 0, 550, body=self.rec('surf_y', 550).replace(b'begin', b'\nbegin'))
        self.assertEqual(self.sync()['kept_lobby'], 1)       # the 550 is read and marked; the 600 waits its turn
        self.assertEqual(self.sync()['displaced'], 1)        # the mark answers without a read: the 600 is read
        self.assertEqual(self.row(LEX, 'surf_y')['ticks'], 600)

    def test_a_copy_made_before_the_served_check_loses_its_rep(self):
        self.upload(ROU, 'surf_z', 0, 1000, body=self.sneaky('surf_z', 1000))
        real = T.plays_as_checked
        T.plays_as_checked = T.game_finds_begin           # as P1870 made copies
        try:
            self.assertEqual(self.sync()['reps'], 1)
        finally:
            T.plays_as_checked = real
        self.assertEqual(self.sync()['updated'], 0)          # a pass trusts a copy by its sha256
        n = self.sync(recheck=True)                          # the upgrade's one --recheck pass
        self.assertEqual((n['updated'], n['unreps']), (1, 1))
        self.assertEqual((self.row(ROU, 'surf_z')['replay_id'], self.copies()), (0, []))

    def test_every_served_copy_tasindex_accepts_plays(self):
        import random
        rng = random.Random(2461)
        keys = [b'plat', b'pad', b'mc', b'flags', b'clock', b'movetickrate', b'tickrate', b'map', b'note', b'leg']
        lens = [0, 1, 5, 900, 1024, 1100, 2000, 4076, 4077, 4078, 4079, 4080, 4085, 4086, 4087, 4089, 4090, 4091,
                4094, 4095, 4096, 4100]
        accepted = split = 0
        for _ in range(4000):
            lines = [b'FTESURF-REC 5']
            for _ in range(rng.randrange(0, 7)):
                k, n = rng.choice(keys), rng.choice(lens)
                val = {b'tickrate': b'0.015' + b'0' * n, b'movetickrate': b'0', b'clock': b'sampled',
                       b'flags': b'4194304' + b' ' * n, b'leg': b'0'}.get(k, b'x' * n)
                lines.append(k + b' ' + val + rng.choice([b'', b'', b'Ybegin', b'begin', b' begin']))
                if rng.random() < 0.05:
                    lines.append(b'')
            data = rng.choice([b'\n', b'\r\n']).join(lines + [b'begin', b'1']) + b'\n'
            if T.game_finds_begin(data) and not T.game_finds_begin(R.public_bytes(data, True)):
                split += 1                                   # the corpus holds the shape served_finds_begin refuses
            if T.served_finds_begin(data):
                accepted += 1
                for own in (True, False):
                    self.assertTrue(T.game_finds_begin(R.public_bytes(data, own)), (own, data[:300]))
        self.assertGreater(accepted, 1000)
        self.assertGreater(split, 20)


    def test_a_refused_faster_upload_leaves_the_one_standing(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        body = self.rec('surf_y', 600)
        self.upload(LEX, 'surf_y', 0, 600, body=body)
        self.sync()
        now = self.row(LEX, 'surf_y')
        u2 = self.upload(LEX, 'surf_y', 0, 550, body=self.rec('surf_y', 550).replace(b'begin', b'\nbegin'))
        n = self.sync()                                      # unplayable: the 600 stays, with its replay
        self.assertEqual((n['removed'], n['refilled'], n['kept_lobby']), (0, 0, 0))
        self.assertEqual((self.row(LEX, 'surf_y'), self.fetch(now['replay_id'])), (now, (200, body)))
        self.set_state(u2, 'removed')
        self.upload(LEX, 'surf_y', 0, 550, body=self.rec('surf_y', 550, ' other'))   # playable, not yet tried
        for t in (540, 530, 520, 510):                       # unplayable, faster: only the fastest is read a pass
            self.upload(LEX, 'surf_y', 0, t, body=self.rec('surf_y', t).replace(b'begin', b'\nbegin'))
        real, read = T.copy_rec, []

        def copy_rec(store, tasup_dir, key, up, *a):
            read.append(up[1])
            return real(store, tasup_dir, key, up, *a)
        T.copy_rec = copy_rec
        try:
            n = self.sync()
        finally:
            T.copy_rec = real
        self.assertEqual((sorted(read), sum(n.values()) - n['norep'] - n['kept_lobby']), ([510, 600], 0))
        self.assertEqual(self.row(LEX, 'surf_y'), now)

    def test_a_rejected_newer_copy_leaves_the_lobby_run_over_the_older_upload(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        self.upload(LEX, 'surf_y', 0, 530, body=self.rec('surf_y', 530))
        self.sync()
        with sqlite3.connect(self.db) as c:
            c.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'reject', 1795528495)",
                      (self.row(LEX, 'surf_y')['replay_id'],))
        n = self.sync()                                      # the 600 is an upload after a reject: as P1806
        self.assertEqual((n['removed'], n['refilled'], n['added']), (1, 1, 0))
        self.assertEqual(self.row(LEX, 'surf_y'), before)

    def test_a_rejected_copy_gives_the_slot_to_the_players_next_upload(self):
        body = self.rec('surf_z', 1000)
        a = self.upload(ROU, 'surf_z', 0, 1000, body=body)
        self.sync()
        self.upload(ROU, 'surf_z', 0, 900, body=self.rec('surf_z', 900))
        self.sync()
        rep = self.board('surf_z')[0][3]
        with sqlite3.connect(self.db) as c:
            c.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'reject', 1795528495)", (rep,))
        n = self.sync()
        self.assertEqual((n['removed'], n['added'], n['reps']), (1, 1, 1))
        now = self.row(ROU, 'surf_z')
        self.assertEqual((now['runid'], self.fetch(now['replay_id'])), ('tasup-%d' % a, (200, body)))

    def test_the_standing_uploads_set_aside_row_is_left_to_surfd(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        u1 = self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        with sqlite3.connect(self.db) as c:                 # surfd sets the 600's row aside
            c.execute("UPDATE runs SET tier = 'community^tasup-%d' WHERE runid = ?" % u1, ('tasup-%d' % u1,))
        rows = self.rows()
        self.upload(LEX, 'surf_y', 0, 550, body=self.rec('surf_y', 550).replace(b'begin', b'\nbegin'))
        n = self.sync()                                      # the 550 cannot stand; the 600 is surfd's call
        self.assertEqual((n['skipped'], n['kept_lobby']), (1, 1))
        self.assertEqual(self.rows(), rows)

    def test_a_row_faster_than_its_recording_is_not_displaced(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        with sqlite3.connect(self.db) as c:
            c.execute("UPDATE runs SET ticks = 550, millis = 8250 WHERE map = 'surf_y'")
        before = self.row(LEX, 'surf_y')
        self.upload(LEX, 'surf_y', 0, 500, body=self.rec('surf_y', 500))           # beats both
        self.assertEqual(self.sync()['kept_lobby'], 1)                             # but 8250 could not come back
        self.assertEqual(self.row(LEX, 'surf_y'), before)

    def archive(self, *args):
        self.assertEqual(B.main(['--db', str(self.db)] + list(args) + ['--apply']), 0)

    def test_an_archived_map_keeps_a_displaced_lobby_row(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        u = self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        self.archive('archive', '--map', 'surf_y', '--label', 'old')
        self.assertEqual({k: v for k, v in self.sync().items() if v}, {'skipped': 1})    # parked: left as it is
        self.set_state(u, 'removed')                                         # the upload goes while parked
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled']), (1, 1))
        self.assertEqual((self.rows(), self.row(LEX, 'surf_y')), ([('surf_y', 0, 'mode:old:community', LEX,
                         'p27620', '', 9750, before['replay_id'])], None))
        self.archive('restore', '--map', 'surf_y', '--label', 'old')
        self.assertEqual(self.row(LEX, 'surf_y'), before)

    def test_a_better_upload_while_archived_keeps_the_lobby_row_parked(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        before = self.row(LEX, 'surf_y')
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        self.archive('archive', '--map', 'surf_y', '--label', 'old')
        u2 = self.upload(LEX, 'surf_y', 0, 550, body=self.rec('surf_y', 550))
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled'], n['added']), (1, 1, 1))     # as P1806 into the empty board
        self.archive('restore', '--map', 'surf_y', '--label', 'old', '--park-live-as', 'new')
        self.assertEqual(self.row(LEX, 'surf_y'), before)
        self.assertEqual(self.sync()['skipped'], 1)
        self.assertIn(('surf_y', 0, 'mode:new:community', LEX, 'tasup', 'tasup-%d' % u2, 8250,
                       self.tasreps()[-1][0]), self.rows())

    def test_a_row_parked_by_an_archive_does_not_hold_the_live_slot(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        self.archive('archive', '--map', 'surf_y', '--label', 'old')
        self.upload(LEX, 'surf_y', 0, 550, body=self.rec('surf_y', 550))
        self.sync()                                          # the 650 is refilled parked, the 550 filed live
        u3 = self.upload(LEX, 'surf_y', 0, 500, body=self.rec('surf_y', 500))
        n = self.sync()
        self.assertEqual((n['removed'], n['added'], n['kept_lobby']), (1, 1, 0))
        self.assertEqual(self.row(LEX, 'surf_y')['runid'], 'tasup-%d' % u3)
        self.recorded(ROU, 'surf_q', 0, 700)
        self.archive('archive', '--map', 'surf_q', '--label', 'old')
        live = self.recorded(ROU, 'surf_q', 0, 650, at=1795600000)     # a new lobby run on the emptied board
        self.upload(ROU, 'surf_q', 0, 600, body=self.rec('surf_q', 600))
        self.assertEqual(self.sync()['displaced'], 1)        # the parked 700 is no lobby row of this board
        self.assertEqual(self.restand(live), 'kept')

    def test_a_reject_on_an_archived_board_does_not_bar_the_live_one(self):
        self.replay(LEX, 'surf_y', 0, 600, rejected=True)
        self.archive('archive', '--map', 'surf_y', '--label', 'old')     # the old map version's runs, rejected too
        self.recorded(LEX, 'surf_y', 0, 650, at=1795600000)
        self.upload(LEX, 'surf_y', 0, 550, body=self.rec('surf_y', 550))
        self.assertEqual(self.sync()['displaced'], 1)

    def test_an_approved_copy_keeps_its_id_when_its_upload_comes_back(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        body = self.rec('surf_y', 600)
        self.upload(LEX, 'surf_y', 0, 600, body=body)
        self.sync()
        rep = self.row(LEX, 'surf_y')['replay_id']
        with sqlite3.connect(self.db) as c:
            c.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'approve', 1795528495)", (rep,))
        rej = self.replay(LEX, 'surf_y', 0, 700, rejected=True)      # any reject on the course: the upload comes off
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled'], n['unreps']), (1, 1, 0))
        with sqlite3.connect(self.db) as c:
            c.execute('DELETE FROM reviews WHERE replay_id = ?', (rej,))   # the reject cleared
        n = self.sync()
        self.assertEqual((n['displaced'], n['added'], n['reps']), (1, 1, 0))
        self.assertEqual((self.row(LEX, 'surf_y')['replay_id'], self.fetch(rep)), (rep, (200, body)))

    def test_an_approved_copy_goes_with_its_upload(self):
        rid = self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000))
        self.sync()
        rep = self.board('surf_z')[0][3]
        with sqlite3.connect(self.db) as c:
            c.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'approve', 1795528495)", (rep,))
        self.set_state(rid, 'removed')                       # the owner takes it down: no copy left to serve
        n = self.sync()
        self.assertEqual((n['removed'], n['unreps']), (1, 1))
        self.assertEqual((self.fetch(rep)[0], self.tasreps(), self.copies()), (404, [], []))
        rid = self.upload(ROU, 'surf_q', 0, 1000, body=self.rec('surf_q', 1000))
        self.sync()
        rep = self.board('surf_q')[0][3]
        with sqlite3.connect(self.db) as c:
            c.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'approve', 1795528495)", (rep,))
        self.assertEqual(self.sync(withdraw=True)['unreps'], 1)  # the rollback keeps only rejected copies
        self.assertEqual(self.fetch(rep)[0], 404)

    def test_withdraw_gives_back_displaced_rows_of_banned_players_and_archived_maps(self):
        self.recorded(LEX, 'surf_y', 0, 650)
        self.recorded(ROU, 'surf_q', 0, 650)
        before = (self.row(LEX, 'surf_y'), self.row(ROU, 'surf_q'))
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.upload(ROU, 'surf_q', 0, 600, body=self.rec('surf_q', 600))
        self.assertEqual(self.sync()['displaced'], 2)
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 9 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, True, S.TIERS_IMPORTED)
        self.archive('archive', '--map', 'surf_y', '--label', 'old')
        n = self.sync(withdraw=True)
        self.assertEqual((n['removed'], n['refilled'], n['unreps']), (2, 2, 2))
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 0 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, False, S.TIERS_IMPORTED)
        self.archive('restore', '--map', 'surf_y', '--label', 'old')
        self.assertEqual((self.row(LEX, 'surf_y'), self.row(ROU, 'surf_q')), before)

    def test_a_ban_between_the_plan_and_the_lock(self):
        self.upload(ROU, 'surf_z', 0, 1000)
        real, calls = T.plan, []

        def plan(db, key, *a, **kw):
            if not calls:
                calls.append(key)
                with sqlite3.connect(self.db) as c:
                    c.execute('UPDATE accounts SET banned_at = 9 WHERE steamid = ?', (ROU,))
            return real(db, key, *a, **kw)
        T.plan = plan
        try:
            self.sync()
        finally:
            T.plan = real
        self.assertEqual(calls, [('surf_z', 0, 0, ROU)])
        self.assertEqual(self.rows(), [])

    def test_withdraw_takes_a_banned_players_upload_row(self):
        self.upload(ROU, 'surf_z', 0, 1000)
        self.sync()
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 9 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, True, S.TIERS_IMPORTED)
        self.assertEqual(self.sync(withdraw=True)['removed'], 1)
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 0 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, False, S.TIERS_IMPORTED)
        self.assertEqual(self.rows(), [])

    def test_set_aside_upload_row_is_not_filed_again(self):
        rid = self.upload(ROU, 'surf_z', 0, 1000)
        self.sync()
        with sqlite3.connect(self.db) as c:
            c.execute("UPDATE runs SET tier = 'community^tasup-%d' WHERE runid = ?" % rid, ('tasup-%d' % rid,))
        self.assertEqual(self.sync()['skipped'], 1)
        self.assertEqual(self.board('surf_z'), [])
        self.set_state(rid, 'removed')
        self.assertEqual(self.sync()['removed'], 1)
        self.assertEqual(self.rows(), [])

    def test_banned_player_rows_are_left_to_surfd(self):
        rid = self.upload(ROU, 'surf_z', 0, 1000)
        self.sync()
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 9 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, True, S.TIERS_IMPORTED)
        self.set_state(rid, 'removed')
        self.sync()
        self.assertEqual(self.rows(), [('surf_z', 0, 'banned:community', ROU, 'tasup', 'tasup-%d' % rid, 15000, 0)])
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 0 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, False, S.TIERS_IMPORTED)
        self.assertEqual(self.sync()['removed'], 1)
        self.assertEqual(self.rows(), [])

    def test_rename_updates_the_row(self):
        self.upload(ROU, 'surf_z', 0, 1000)
        self.sync()
        with sqlite3.connect(self.db) as c:
            c.execute("UPDATE accounts SET name = 'Rounin2' WHERE steamid = ?", (ROU,))
        self.assertEqual(self.sync()['updated'], 1)
        self.assertEqual(self.board('surf_z'), [(ROU, 'Rounin2', 15000, 0)])

    def test_full_and_withdraw(self):
        self.upload(ROU, 'surf_z', 0, 1000)
        rid = self.upload(LEX, 'surf_y', 0, 600)
        self.sync()
        with sqlite3.connect(self.db) as c:                  # a stray: its course is in no store row
            c.execute("UPDATE runs SET map = 'surf_gone' WHERE runid = ?", ('tasup-%d' % rid,))
        n = self.sync()                                      # the store's own key is filed again; the stray stays
        self.assertEqual((n['removed'], n['added']), (0, 1))
        self.assertEqual(self.sync(full=True)['removed'], 1)
        n = self.sync(withdraw=True)
        self.assertEqual((n['removed'], n['added']), (2, 0))
        self.assertEqual(self.rows(), [])

    def test_upload_row_carries_a_replay_surfd_serves(self):
        body = self.rec('surf_sandtrap2', 3211)
        rid = self.upload(ROU, 'surf_sandtrap2', 0, 3211, body=body)
        n = self.sync()
        self.assertEqual((n['added'], n['reps']), (1, 1))
        [(p, name, ms, rep)] = self.board('surf_sandtrap2')
        self.assertEqual((p, name, ms), (ROU, 'Rounin', 48165))
        self.assertGreater(rep, 0)
        self.assertEqual(self.fetch(rep), (200, body))
        sha = hashlib.sha256(body).hexdigest()
        self.assertEqual(self.tasreps(), [(rep, 'surf_sandtrap2', 0, ROU, 'tasup-%d' % rid,
                                           'tasup-%d-%s.rec' % (rid, sha[:16]), len(body), sha)])
        self.assertEqual(self.sync()['reps'] + self.sync()['updated'], 0)        # settled: ours with a rep

    def test_a_bonus_copy_and_the_cli_default_dir(self):
        body = self.rec('surf_x', 900)
        self.upload(ROU, 'surf_x', 3, 900, body=body)
        self.assertEqual(T.main(['--store', str(self.store), '--db', str(self.db), '--tasup-dir', S.TASUP_DIR,
                                 '--quiet']), 0)
        self.assertEqual(self.copies(), ['surf_x/bonus_3/' + self.tasreps()[0][5]])
        self.assertEqual(self.fetch(self.board('surf_x', 3)[0][3]), (200, body))

    def test_a_row_filed_before_its_copy_gains_a_rep(self):
        body = self.rec('surf_z', 1000)
        rid = self.upload(ROU, 'surf_z', 0, 1000, body=body)
        path = Path(U.rec_path(self.store, hashlib.sha256(body).hexdigest()))
        path.rename(str(path) + '.away')                    # P1806's rows: filed with rep 0
        self.assertEqual(self.sync()['reps'], 0)
        self.assertEqual(self.board('surf_z'), [(ROU, 'Rounin', 15000, 0)])
        self.assertEqual(self.sync()['updated'], 0)         # a copy that cannot be made changes nothing
        Path(str(path) + '.away').rename(path)
        n = self.sync()
        self.assertEqual((n['updated'], n['reps'], n['added']), (1, 1, 0))
        self.assertEqual(self.fetch(self.board('surf_z')[0][3]), (200, body))
        self.assertEqual(self.rows()[0][5], 'tasup-%d' % rid)

    def test_a_stored_file_that_is_not_its_sha_is_not_served(self):
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000), stored=b'something else')
        logged = []
        T.sync(self.store, self.db, log=logged.append, tasup_dir=S.TASUP_DIR)
        self.assertEqual(self.board('surf_z'), [(ROU, 'Rounin', 15000, 0)])
        self.assertEqual((self.copies(), self.tasreps()), ([], []))
        self.assertTrue(any('not its sha256' in line for line in logged), logged)

    def test_removed_and_replaced_uploads_take_their_copies(self):
        a = self.upload(ROU, 'surf_x', 0, 900, body=self.rec('surf_x', 900))
        self.sync()
        old = self.board('surf_x')[0][3]
        b_body = self.rec('surf_x', 800)
        b = self.upload(ROU, 'surf_x', 0, 800, body=b_body)
        n = self.sync()
        self.assertEqual((n['removed'], n['added'], n['reps'], n['unreps']), (1, 1, 1, 1))
        new = self.board('surf_x')[0][3]
        self.assertNotEqual(new, old)
        self.assertEqual((self.fetch(old)[0], self.fetch(new)), (404, (200, b_body)))
        self.assertEqual(self.copies(), ['surf_x/main/tasup-%d-%s.rec' % (b, hashlib.sha256(b_body).hexdigest()[:16])])
        self.set_state(b, 'removed')
        self.set_state(a, 'removed')
        n = self.sync()
        self.assertEqual((n['removed'], n['unreps']), (1, 1))
        self.assertEqual((self.rows(), self.tasreps(), self.copies(), self.fetch(new)[0]), ([], [], [], 404))

    def test_a_lobby_upsert_over_the_row_frees_its_copy(self):
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.sync()
        self.lobby(LEX, 'surf_y', 0, 550, at=1795600000)    # submit_run's upsert takes the row
        n = self.sync()
        self.assertEqual((n['kept_lobby'], n['unreps']), (1, 1))
        self.assertEqual((self.tasreps(), self.copies()), ([], []))

    def test_no_copy_for_an_upload_kept_off_the_board(self):
        self.lobby(LEX, 'surf_y', 0, 500)
        self.replay(ROU, 'surf_y', 0, 550)
        self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        self.upload(ROU, 'surf_y', 0, 600, body=self.rec('surf_y', 601))
        self.assertEqual(self.sync()['kept_lobby'], 2)
        self.assertEqual((self.copies(), self.tasreps()), ([], []))

    def test_banned_or_rejected_copies_are_not_served(self):
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000))
        self.sync()
        rep = self.board('surf_z')[0][3]
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 9 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, True, S.TIERS_IMPORTED)
        self.sync()
        self.assertEqual((self.fetch(rep)[0], len(self.tasreps())), (404, 1))   # parked row still names it: kept
        with sqlite3.connect(self.db) as c:
            c.execute('UPDATE accounts SET banned_at = 0 WHERE steamid = ?', (ROU,))
            A.ban_rows(c, ROU, False, S.TIERS_IMPORTED)
        self.assertEqual(self.sync()['reps'], 0)
        self.assertEqual(self.fetch(rep)[0], 200)
        with sqlite3.connect(self.db) as c:
            c.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'reject', ?)", (rep, 1795528495))
        self.assertEqual(self.fetch(rep)[0], 404)

    def test_a_lobby_row_pointing_at_a_lobby_replay_is_not_ours(self):
        keep = self.replay(LEX, 'surf_y', 0, 700)
        rid = self.upload(LEX, 'surf_y', 0, 600, body=self.rec('surf_y', 600))
        with sqlite3.connect(self.db) as c:
            c.execute(S._UPSERT_RUN, ('surf_y', 0, 0, 'community', 'tas', LEX, 'LobbyName', 700, 66.6667, 10500,
                                      4718985, 'tasup', 'tasup-%d' % rid, 1795400000, keep, 0, 0, 0))
        self.set_state(rid, 'removed')
        self.sync(full=True)
        self.assertEqual(self.board('surf_y'), [(LEX, 'LobbyName', 10500, keep)])

    def test_dry_run_and_withdraw_with_copies(self):
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000))
        n = self.sync(dry_run=True)
        self.assertEqual((n['added'], n['reps']), (1, 1))
        self.assertEqual((self.rows(), self.tasreps(), self.copies()), ([], [], []))
        self.sync()
        self.assertEqual(len(self.copies()), 1)
        n = self.sync(withdraw=True)
        self.assertEqual((n['removed'], n['unreps']), (1, 1))
        self.assertEqual((self.rows(), self.tasreps(), self.copies()), ([], [], []))

    def test_a_rejected_copy_takes_the_row_off_and_stays_rejected(self):
        rid = self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000))
        self.sync()
        rep = self.board('surf_z')[0][3]
        keep = self.replay(ROU, 'surf_z', 0, 1100, at=1795400000)
        with sqlite3.connect(self.db) as c:
            c.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'reject', ?)", (rep, 1795528495))
        n = self.sync()
        self.assertEqual((n['removed'], n['refilled'], n['unreps']), (1, 1, 0))
        self.assertEqual(self.board('surf_z'), [(ROU, 'RecName', 16500, keep)])
        self.assertEqual([r[0] for r in self.tasreps()], [rep])                 # kept: the reject keys on its id
        self.set_state(rid, 'held')
        self.sync()
        self.set_state(rid, 'shown')
        self.assertEqual(self.sync()['added'], 0)                               # shown again: still rejected
        self.assertEqual(self.board('surf_z'), [(ROU, 'RecName', 16500, keep)])
        self.assertEqual(self.sync(withdraw=True)['unreps'], 0)                 # a rollback keeps the reject
        self.assertEqual(([r[0] for r in self.tasreps()], len(self.copies())), ([rep], 1))
        self.assertEqual(self.sync()['added'], 0)
        self.assertEqual(self.board('surf_z'), [(ROU, 'RecName', 16500, keep)])

    def test_a_lost_or_corrupt_copy_is_repaired(self):
        body = self.rec('surf_z', 1000)
        self.upload(ROU, 'surf_z', 0, 1000, body=body)
        self.sync()
        rep = self.board('surf_z')[0][3]
        copy = Path(S.TASUP_DIR) / self.copies()[0]
        copy.unlink()
        self.assertEqual(self.sync()['updated'], 0)
        self.assertEqual(self.fetch(rep), (200, body))
        copy.write_bytes(b'x' * len(body))                  # same size, other bytes
        self.sync()
        self.assertEqual(self.fetch(rep), (200, body))

    def test_a_lost_copy_without_its_source_drops_the_rep(self):
        body = self.rec('surf_z', 1000)
        self.upload(ROU, 'surf_z', 0, 1000, body=body)
        self.sync()
        (Path(S.TASUP_DIR) / self.copies()[0]).unlink()
        Path(U.rec_path(self.store, hashlib.sha256(body).hexdigest())).unlink()
        n = self.sync()
        self.assertEqual((n['updated'], n['unreps']), (1, 1))
        self.assertEqual((self.board('surf_z'), self.tasreps()), ([(ROU, 'Rounin', 15000, 0)], []))
        self.assertEqual(self.sync()['updated'] + self.sync()['reps'], 0)

    def test_orphan_copies_are_swept(self):
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000))
        self.sync()
        d = Path(S.TASUP_DIR) / 'surf_q' / 'main'
        d.mkdir(parents=True)
        old, young, part, other = (d / ('tasup-7-%s.rec' % ('a' * 16)), d / ('tasup-8-%s.rec' % ('b' * 16)),
                                   d / ('tasup-9-%s.rec.part' % ('c' * 16)), d / 'notes.txt')
        for f in (old, young, part, other):
            f.write_bytes(b'x')
        for f in (old, part):
            os.utime(f, (1, 1))
        self.sync()
        self.assertEqual(sorted(p.name for p in d.iterdir()), sorted([young.name, other.name]))
        self.assertEqual(len(self.copies()), 3)              # the filed copy stays
        self.sync(withdraw=True)
        self.assertEqual(self.copies(), ['surf_q/main/notes.txt'])

    def test_an_unlink_that_fails_is_retried_by_the_sweep(self):
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000))
        rid = self.n
        self.sync()
        real = T.os.unlink

        def refuse(path):
            raise PermissionError(13, 'refused', path)
        T.os.unlink = refuse
        try:
            self.set_state(rid, 'removed')
            logged = []
            n = T.sync(self.store, self.db, log=logged.append, tasup_dir=S.TASUP_DIR)
        finally:
            T.os.unlink = real
        self.assertEqual(n['unreps'], 1)
        self.assertTrue(any(line.startswith('unlink failed') for line in logged), logged)
        self.assertEqual(len(self.copies()), 1)
        os.utime(Path(S.TASUP_DIR) / self.copies()[0], (1, 1))
        self.sync()
        self.assertEqual(self.copies(), [])

    def test_dry_run_counts_only_copies_that_could_be_made(self):
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000), stored=b'other bytes')
        self.upload(LEX, 'surf_z', 0, 900, body=self.rec('surf_z', 900))
        n = self.sync(dry_run=True)
        self.assertEqual((n['added'], n['reps']), (2, 1))
        self.assertEqual(self.copies(), [])

    def test_a_header_the_game_cannot_read_gets_no_rep(self):
        sample = b'1 0 0 0 0 0 0 0 0 0 0 0 0 0\n'
        long_head = b'FTESURF-REC 5\n' + b'note x\n' * 63 + b'begin\n' + sample     # begin is line 65
        ok_head = b'FTESURF-REC 5\n' + b'note x\n' * 62 + b'begin\n' + sample       # begin is line 64
        self.upload(ROU, 'surf_z', 0, 1000, body=long_head)
        self.upload(LEX, 'surf_z', 0, 900, body=ok_head)
        logged = []
        T.sync(self.store, self.db, log=logged.append, tasup_dir=S.TASUP_DIR)
        self.assertEqual(sorted((p, rep > 0) for p, _, _, rep in self.board('surf_z')), [(ROU, False), (LEX, True)])
        self.assertTrue(any(line.startswith('copy skipped') for line in logged), logged)

    def test_the_header_scan_is_the_clients(self):
        head, v = 'FTESURF-REC 5\nmap surf_z\ntrack 0\n', 'FTESURF-REC 5\n'
        cases = [(head + 'begin\n1\n', True), (head.replace('\n', '\r\n') + 'begin\r\n', True),
                 (head + '\nbegin\n', False),                       # a blank line ends the client's scan
                 (head + '\r\nbegin\n', False),                     # so does a CRLF blank line
                 (head + '  begin  \n', True), ('', False), (head + 'beginx\n', False),
                 (v + 'note\n' * 62 + 'begin\n', True), (v + 'note\n' * 63 + 'begin\n', False),
                 (v + 'note\n' * 55 + 'x' * 40000 + '\nbegin\n', False),  # one long line uses up ten reads
                 (v + 'note\n' * 51 + 'x' * 40000 + '\nbegin\n', True),
                 (v + 'x' * 4095 + '\nbegin\n', True),             # fits one read exactly
                 (v + 'x' * 4096 + '\nbegin\n', False),            # the cap byte is dropped; the next read is ""
                 ('begin', False), ('FTESURF-REC 0\nbegin\n', False), ('FTESURF-REC v5\nbegin\n', False),
                 ('FTESURF-REC\nbegin\n', False), ('begin\nFTESURF-REC 5\n', False), ('FTESURF-REC 1\nbegin', True),
                 ('FTESURF-REC 1.5x\nbegin\n', True), ('FTESURF-REC 5\nFTESURF-REC 0\nbegin\n', False),
                 (v + 'note a\x00b\nbegin\n', False),
                 ('FTESURF-REC 5e-1\nbegin\n', False), ('FTESURF-REC 9E-1\nbegin\n', False),
                 ('FTESURF-REC 1e1\nbegin\n', True),
                 (v + 'FTESURF-REC:0\nbegin\n', False), (v + '"FTESURF-REC" 0\nbegin\n', False),
                 (v + "'FTESURF-REC' 0\nbegin\n", False), (v + 'FTESURF-REC\x01x\nbegin\n', False),
                 ('FTESURF-REC 0\n"begin"\nFTESURF-REC 5\nbegin\n', False), (v + 'begin:\n', False),
                 (v + 'map surf_beginner\nbegin\n', True), (v + '{FTESURF-REC 0\nbegin\n', True),
                 (v + 'note ]\\"x\nbegin\n', False), (v + '\\"begin"\nbegin\n', False),
                 ('FTESURF-REC 1d-5\nbegin\n', False), ('FTESURF-REC 5D\nbegin\n', False)]
        for text, want in cases:
            self.assertEqual(T.game_finds_begin(text.encode()), want, repr(text[:60]))
        self.upload(ROU, 'surf_z', 0, 1000, body=(head + '\nbegin\n1\n').encode())
        self.sync()
        self.assertEqual(self.board('surf_z'), [(ROU, 'Rounin', 15000, 0)])

    def test_an_old_named_copy_is_never_swept_and_dry_runs_never_sweep(self):
        body = self.rec('surf_z', 1000)
        self.upload(ROU, 'surf_z', 0, 1000, body=body)
        self.sync()
        rep = self.board('surf_z')[0][3]
        os.utime(Path(S.TASUP_DIR) / self.copies()[0], (1, 1))
        self.sync()
        self.assertEqual(self.fetch(rep), (200, body))
        orphan = Path(S.TASUP_DIR) / 'surf_q' / 'main' / ('tasup-7-%s.rec' % ('a' * 16))
        orphan.parent.mkdir(parents=True)
        orphan.write_bytes(b'x')
        os.utime(orphan, (1, 1))
        self.sync(dry_run=True)
        self.assertTrue(orphan.exists())
        self.sync(withdraw=True, dry_run=True)
        self.assertTrue(orphan.exists())

    def test_the_sweep_survives_unreadable_dirs_and_leaves_symlinks(self):
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000))
        self.sync()
        outside = HOME / 'outside' / 'main'
        outside.mkdir(parents=True, exist_ok=True)
        target = outside / ('tasup-7-%s.rec' % ('a' * 16))
        target.write_bytes(b'x')
        os.utime(target, (1, 1))
        os.symlink(HOME / 'outside', Path(S.TASUP_DIR) / 'surf_link')
        locked = Path(S.TASUP_DIR) / 'surf_locked'
        locked.mkdir()
        locked.chmod(0)
        logged = []
        try:
            T.sync(self.store, self.db, log=logged.append, tasup_dir=S.TASUP_DIR, withdraw=True)
        finally:
            locked.chmod(0o755)
            (Path(S.TASUP_DIR) / 'surf_link').unlink()
        self.assertTrue(target.exists())
        if os.geteuid() != 0:
            self.assertTrue(any(line.startswith('sweep failed') for line in logged), logged)

    def test_a_standing_rep0_row_whose_copy_fails_shows_without_quiet(self):
        import contextlib
        import io
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000), stored=b'tampered')
        self.sync()                                         # filed with rep 0 (as P1806 filed every row)
        for quiet, want in ((True, False), (False, True), (False, True)):
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                T.main(['--store', str(self.store), '--db', str(self.db), '--tasup-dir', S.TASUP_DIR]
                       + (['--quiet'] if quiet else []))
            self.assertEqual('copy refused surf_z/0' in out.getvalue(), want, out.getvalue())
            self.assertEqual('norep=1' in out.getvalue(), not quiet, out.getvalue())

    def test_a_copy_that_cannot_be_made_is_logged_once(self):
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000), stored=b'tampered')
        first, second = [], []
        T.sync(self.store, self.db, log=first.append, tasup_dir=S.TASUP_DIR)
        T.sync(self.store, self.db, log=second.append, tasup_dir=S.TASUP_DIR)
        self.assertEqual(([x for x in first if x.startswith('copy')], second),
                         (['copy refused surf_z/0 tasup-1: the stored file is not its sha256'], []))

    def test_cli_quiet(self):
        self.upload(ROU, 'surf_z', 0, 1000)
        self.assertEqual(T.main(['--store', str(self.store), '--db', str(self.db), '--quiet']), 0)
        self.assertEqual(len(self.rows()), 1)

    def test_cli_quiet_still_prints_copy_problems(self):
        import contextlib
        import io
        self.upload(ROU, 'surf_z', 0, 1000, body=self.rec('surf_z', 1000), stored=b'tampered')
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            T.main(['--store', str(self.store), '--db', str(self.db), '--tasup-dir', S.TASUP_DIR, '--quiet'])
        self.assertIn('copy refused surf_z/0', out.getvalue())


if __name__ == '__main__':
    unittest.main()
