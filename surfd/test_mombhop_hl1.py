#!/usr/bin/env python3
"""Offline catalogue, leaderboard and replay isolation for Momentum BHOP-HL1."""
import json
import os
from pathlib import Path
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

ROOT = tempfile.TemporaryDirectory(prefix='mombhop-hl1-')
HOME = Path(ROOT.name)
os.environ.update(SURFD_HOME=str(HOME), SURFD_DB=str(HOME / 'test.sqlite'), SURFD_RUNS=str(HOME / 'runs'),
                  SURFD_MOMENTUM=str(HOME / 'momentum'), SURFD_RANKED_LINKED='0')

import fetchq
import mapwatch
import momboards
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
import momfetch
import momgrab
import momindex
import momrequest
import steamsync
import surfd as S

MAP = 'ahop_fixture'
SID = '76561198000000001'
H2, H3, WRONG = '2' * 40, '3' * 40, '4' * 40
NOW = int(time.time())


class Modes(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        S.migrate()

    def setUp(self):
        self.db = S.connect()
        self.client = S.app.test_client()
        with self.db:
            for table in ('runs', 'replays', 'momrequests', 'accounts'):
                self.db.execute('DELETE FROM ' + table)

    def tearDown(self):
        self.db.close()

    def test_catalogue_is_not_inferred_from_filename_or_placeholders(self):
        def board(gm, typ, tt=0, st=0):
            return dict(gamemode=gm, type=typ, trackType=tt, trackNum=1, style=st, tier=2)

        m = {'name': MAP, 'id': 42, 'currentVersion': {'bspHash': 'a' * 40,
             'downloadURL': mapwatch.MOM_CDN + '12345678-1234-5678-aaaa-000000000000.bsp'},
             'leaderboards': [board(1, 2), board(2, 0), board(3, 1), board(3, 2, 2),
                              board(3, 0, 1, 5)]}
        row = mapwatch.mom_row(m, 2)
        self.assertIsNotNone(row)
        self.assertEqual(row['offered'], [(2, 0, 1), (3, 0, 1)])
        p = HOME / 'momtracks.tsv'
        p.write_text(mapwatch.TRACKS_HEAD + ''.join(mapwatch.tracks_rows({MAP: row}, {MAP: MAP}, [])))
        cat = momfetch.read_tracks(p)
        self.assertEqual(momfetch.import_boards(cat[MAP]), [(2, 0, 1), (3, 0, 1)])
        self.assertEqual(fetchq.mom_board(p, MAP, 0, 0), (42, 2, 0, 1))
        self.assertNotIn(S.TIER_MOMENTUM_HL1, S.TIERS)

    def test_wrong_mode_cannot_replace_cached_pb(self):
        p = HOME / 'mixed.tsv'
        p.write_text(''.join(f'{MAP}\t42\t0\t{gm}\t0\t1\t1\n' for gm in (2, 3)))
        dest = HOME / 'mixed-cache'
        def get(board_mode):
            return json.dumps(dict(totalCount=1, data=[dict(mapID=42, gamemode=board_mode,
                trackType=0, trackNum=1, style=0, time=3.0, rank=1, replayHash=str(board_mode) * 40,
                user={'steamID': SID, 'alias': 'Fixture'})])).encode()
        for gm in (2, 3):
            key = f'42_g{gm}_t01'
            args = ['momfetch', '--tracks', str(p), '--out', str(dest), '--go', '--refresh',
                    '--delay', '0', '--board', key, '--max', '1']
            with patch('sys.argv', args), patch.object(momfetch, 'get', return_value=get(gm)):
                self.assertEqual(momfetch.main(), 0)
            f = dest / (key + '.json')
            before = f.read_bytes()
            with patch('sys.argv', args), patch.object(momfetch, 'get', return_value=get(5 - gm)):
                self.assertNotEqual(momfetch.main(), 0)
            self.assertEqual(f.read_bytes(), before)

    def test_board_and_replay_ids_do_not_collide_even_at_same_time(self):
        cache = HOME / 'boards'
        cache.mkdir(exist_ok=True)
        for gm, h in ((2, H2), (3, H3)):
            (cache / f'42_g{gm}_t01.json').write_text(json.dumps(dict(map=MAP, mapid=42,
                gamemode=gm, trackType=0, trackNum=1, total=1, rows=[dict(steamid=SID,
                time=3.0, alias='Fixture', rank=1, hash=h)])))
        with patch('sys.argv', ['momboards', '--boards', str(cache), '--all', '--go', '--link']):
            self.assertEqual(momboards.main(), 0)
        std, hl1 = S.TIER_MOMENTUM, S.TIER_MOMENTUM_HL1
        got = {r['tier']: r for r in self.db.execute('SELECT rowid,* FROM runs')}
        self.assertEqual({k: (v['millis'], v['momdemo']) for k, v in got.items()},
                         {std: (3000, H2), hl1: (3000, H3)})
        with patch.object(S, 'MAX_RUNS', 1):
            self.assertFalse(S._runs_full(self.db, 0))
        self.assertNotIn(MAP, mapwatch.played())

        def add(tier, leaf):
            info = dict(player=SID, name='Fixture', ticks=300, rate=100., millis=3000,
                        bytes=1, runid='fixture', tier=tier)
            with self.db:
                momindex.index_one(self.db, MAP, 0, 0, leaf, info, NOW, board=False)
            return self.db.execute('SELECT id FROM replays WHERE leaf=?', (leaf,)).fetchone()[0]

        native_rid = add(std, '0000300_abcdef01_run.rec')
        wrong_leaf = f'momhl1-{WRONG}.rec'
        wrong_rid = add(hl1, wrong_leaf)
        with self.db:
            self.assertEqual(momgrab.link_exact(self.db, wrong_rid, MAP, 0, 0, SID, 3000, hl1, wrong_leaf), 0)
            self.assertEqual(momboards.link_demos(self.db), 1)
        self.assertEqual(self.db.execute('SELECT replay_id FROM runs WHERE tier=?', (hl1,)).fetchone()[0], 0)
        response = self.client.get(f'/board/api/map?map={MAP}&tier={hl1}')
        self.assertEqual(response.status_code, 200, response.get_data(as_text=True))
        web = response.get_json()
        self.assertEqual((web['n'], web['counts'][hl1], web['boards'][0]['nh']), (1, 1, 1))
        game = self.client.get(f'/api/board?map={MAP}&tier={hl1}').get_json()
        self.assertEqual(game['counts'][hl1], 1)
        self.assertEqual(game['rows'][0]['get'], f'{got[hl1]["rowid"]}/{H3}')
        old = self.client.get(f'/api/board?map={MAP}&tier=imported').get_json()
        self.assertEqual([r['rep'] for r in old['rows']], [native_rid])

        self.assertEqual(self.client.post('/api/momentum/' + game['rows'][0]['get']).get_json()['state'], 'queued')
        leaf = f'momhl1-{H3}.rec'
        right_rid = add(hl1, leaf)
        with self.db:
            self.assertEqual(momboards.link_demos(self.db), 1)
            momrequest.finish(self.db, H3, NOW)
        self.assertEqual(self.db.execute('SELECT state FROM momrequests').fetchone()[0], 'ready')
        self.assertEqual({r[0]: r[1] for r in self.db.execute('SELECT tier,replay_id FROM runs')},
                         {std: native_rid, hl1: right_rid})
        path = Path(S.MOMENTUM_DIR) / MAP / S.leg_dir(0, 0) / leaf
        path.parent.mkdir(exist_ok=True, parents=True)
        rec = (f'FTESURF-REC 4\nmap {MAP}\ntrack 0\nleg 0\nstartseg 0\n'
               'tickrate 0.01\nmovetickrate 0.01\nclock sampled\nowner Fixture\n'
               f'foreign momentum {H3} 3 0 1 {SID}\nflags 0\nbegin\n'
               '0.0000 0 0 100 300 400 0 0 0 0 0 0 0 0 0 0 0\n'
               '0.0100 3 4 100 300 400 0 0 0 0 0 0 0 0 0 0 0\nend 300 2 0 0\n')
        path.write_text(rec)
        self.assertEqual(momindex.read_one(path)[0]['tier'], hl1)
        with self.client.get(f'/api/replay/{right_rid}') as found:
            self.assertEqual((found.status_code, found.data), (200, rec.encode()))
        with self.client.get(f'/board/api/run/{right_rid}') as found:
            self.assertEqual(found.status_code, 200)
            self.assertEqual(found.get_json()['tr'], hl1)
            self.assertNotIn(SID, found.get_data(as_text=True))

    def test_startup_and_admin_counts_keep_runs_live(self):
        raw_connect, queries = S.connect, []
        def traced():
            conn = raw_connect()
            conn.set_trace_callback(queries.append)
            return conn
        with patch.object(S, 'connect', side_effect=traced), patch.object(S, 'RANKED_LINKED', True):
            S.migrate()
        (ranked,) = [q for q in queries if 'FROM runs WHERE tier NOT IN (' in q
                     and "tier LIKE 'ranked@%'" in q]
        counts = S.accounts.ban_counts_sql(S.TIERS_FOREIGN, index_imported=S.TIERS_IMPORTED)
        for q in (ranked, counts):
            self.assertTrue(any('INDEX runs_live' in r[3]
                                for r in self.db.execute('EXPLAIN QUERY PLAN ' + q)), q)

    def test_account_counts_and_steam_refresh_skip_both_momentum_tiers(self):
        with self.db:
            self.db.execute('INSERT INTO accounts (steamid,name,created_at) VALUES (?,?,?)',
                            (SID, 'Steam Name', NOW))
        tiers = (S.TIER_MOMENTUM, S.TIER_MOMENTUM_HL1, S.TIER_RANKED, 'banned:community')
        momboards.flush(self.db, [(MAP, 0, 0, SID, 'Momentum Alias', 300, 100., 3000, NOW, '', tier)
                                  for tier in tiers])
        counts = S.accounts.ban_list(self.db, S.TIERS_FOREIGN, index_imported=S.TIERS_IMPORTED)
        self.assertEqual((counts[0]['shown'], counts[0]['hidden']), (1, 1))
        self.assertEqual(steamsync.sync(self.db, None, None, True, 0), (0, 0, 2))
        names = dict(self.db.execute('SELECT tier,name FROM runs'))
        for tier in tiers:
            self.assertEqual(names[tier], 'Momentum Alias' if tier in S.TIERS_FOREIGN else 'Steam Name')

    def test_prune_preserves_existing_legacy_hl1_files(self):
        leaf, gone = '0000300_abcdef01_run.rec', '0000310_abcdef02_run.rec'
        info = dict(player=SID, name='Fixture', ticks=300, rate=100., millis=3000,
                    bytes=1, runid='legacy', tier=S.TIER_MOMENTUM)
        with self.db:
            momindex.index_one(self.db, MAP, 0, 0, leaf, info, NOW, board=True)
            momindex.index_one(self.db, MAP, 0, 0, gone, dict(info, player='76561198000000002'), NOW, board=True)
        root = HOME / 'prune-fixture'
        file = root / MAP / S.leg_dir(0, 0) / leaf
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(f'FTESURF-REC 4\nmap {MAP}\ntrack 0\nleg 0\ntickrate 0.01\n'
                        f'foreign momentum {H3} 3 0 1 {SID}\nbegin\nend 300 2 0 0\n')
        with patch('sys.argv', ['momindex', '--root', str(root), '--prune']):
            momindex.main()
        self.assertEqual([r[0] for r in self.db.execute('SELECT leaf FROM replays')], [leaf])
        self.assertEqual([r[0] for r in self.db.execute('SELECT player FROM runs')], [SID])

    def test_converter_refuses_other_mode_and_other_build(self):
        demo = HOME / (H3 + '.mtv')
        demo.write_bytes(b'demo')
        head = dict(steam_id=int(SID), map=MAP, game_mode=3, track_type=0, track_number=1,
                    run_time=3.0, tick_interval=.01, map_sha1='A' * 40)
        b = dict(map=MAP, track=0, leg=0, player=SID, gamemode=2)
        args = (3000, str(HOME), str(HOME / 'bsp.json'), str(HOME / 'recs'))
        with patch.object(momgrab.momreplay, 'read_header', return_value=head):
            self.assertEqual(momgrab.convert_demo(str(demo), b, *args), ('othermode', None))
            b['gamemode'] = 3
            with patch.object(momgrab, 'bsp_sha1', return_value='B' * 40):
                self.assertEqual(momgrab.convert_demo(str(demo), b, *args), ('otherbuild', None))


if __name__ == '__main__':
    unittest.main()
