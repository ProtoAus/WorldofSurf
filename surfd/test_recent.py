"""P2395: linked play without a finish, public PB/WR chronology and pagination."""
import os
import tempfile
import unittest
from unittest.mock import patch

home = tempfile.TemporaryDirectory(prefix='wos-recent-')
os.environ.update(SURFD_HOME=home.name, SURFD_DB=os.path.join(home.name, 'test.db'),
                  SURFD_MAPS=os.path.join(home.name, 'maps'))
os.mkdir(os.environ['SURFD_MAPS'])
import surfd as S
import playstats

ME, OTHER = '76561198000000042', '76561198000000043'


class Recent(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        db = S.connect()
        db.executemany('INSERT INTO accounts(steamid, created_at) VALUES (?, 1)',
                       [(ME,), (OTHER,), ('76561198000000044',)])
        playstats.store(db, '76561198000000044', 'private-node', '1' * 32, 'surf_new', 10, {}, 300)
        # Same player and map, two different sessions. No run on either played map.
        for i, (who, m, secs) in enumerate([(ME, 'surf_lost', 33), (ME, 'surf_other', 10),
                                           (ME, 'surf_lost', 67), (OTHER, 'surf_theirs', 99)]):
            playstats.store(db, who, 'private-node', '%032x' % i, m, secs, {}, 100 + i)
        for i, (m, tier, who, ms, submitted, style, rep) in enumerate([
            ('surf_a', 'ranked', ME, 600, 1000, 'clean', 123),
            ('surf_a', 'ranked', OTHER, 500, 950, 'clean', 0),
            ('surf_a', 'ranked', ME, 550, 1000, 'segmented', 0),
            ('bhop_b', 'ranked', ME, 400, 900, 'clean', 0),
            ('surf_older', 'ranked', OTHER, 200, 800, 'clean', 0),
            ('surf_other_game', S.TIER_KSF, ME, 1, 1100, 'clean', 0),
            ('surf_not_public', S.TIER_COMMUNITY, ME, 1, 1200, 'clean', 0)]):
            db.execute('INSERT INTO runs(map,track,leg,tier,style,player,name,ticks,tickrate,millis,flags,'
                       'node,runid,submitted,replay_id) VALUES (?,0,0,?,?,?,?,100,100,?,0,?,?,?,?)',
                       (m, tier, style, who, 'Rider', ms, 'private-node', 'secret%d' % i, submitted, rep))
        db.commit()
        db.close()
        S.people_reset()

    def get(self, query, status=200):
        with S.app.test_client() as client:
            res = client.get('/api/board?recent=' + query)
        self.assertEqual(res.status_code, status, res.data[:240])
        for secret in (ME, OTHER, 'private-node', 'secret', 'stream', 'steamid', 'updated'):
            self.assertNotIn(secret.encode(), res.data)
        return res.json

    def test_unfinished_maps_latest_visit_and_totals(self):
        with patch.object(S, 'RANKED_LINKED', True):
            data = self.get('played&player=' + S.web_handle(ME)[:8])
        self.assertEqual(data['rows'], [{'map': 'surf_lost', 'seconds': 100},
                                        {'map': 'surf_other', 'seconds': 10}])
        self.assertFalse(data['more'])

    def test_before_first_finish(self):
        with patch.object(S, 'RANKED_LINKED', True):
            q = 'played&player=' + S.web_handle('76561198000000044')
            self.assertEqual(self.get(q)['rows'], [{'map': 'surf_new', 'seconds': 10}])

    def test_pbs_world_records_and_no_private_or_imported_rows(self):
        rows = self.get('records')['rows']
        self.assertEqual([r['ms'] for r in rows], [550, 600, 500, 400, 200])
        self.assertEqual([r['wr'] for r in rows], [1, 0, 1, 1, 1])
        self.assertEqual([r['rep'] for r in rows], [0, 123, 0, 0, 0])
        self.assertEqual(rows[1]['date'], '1970-01-01 00:16')
        self.assertEqual((rows[1]['name'], rows[1]['who']), ('Rider', S.web_handle(ME)))
        self.assertEqual([r['ms'] for r in self.get('records&only=wr')['rows']], [550, 500, 400, 200])

    def test_stage_demo_cuts_only_a_parent_run(self):
        db = S.connect()
        try:
            db.execute('BEGIN')
            db.execute("UPDATE runs SET leg=2 WHERE player=? AND map='surf_a'", (ME,))
            db.execute('INSERT INTO replays (id,map,map_dir,track,leg,leaf,tier,style,player,name,'
                       'ticks,tickrate,millis,flags,node,submitted,runid) '
                       "VALUES (987,'surf_a','surf_a',0,0,'demo.rec','ranked','segmented',?,"
                       "'Rider',100,100,500,0,'private-node',1000,'secret2')", (ME,))
            rows = S._recent_records(db, ME, False, 2, 0)
            self.assertEqual([(r['rep'], r['leg'], r['cut']) for r in rows],
                             [(987, 2, 2), (123, 2, 0)])
        finally:
            db.rollback()
            db.close()

    def test_page_boundaries_player_scope_and_equal_dates(self):
        q = 'records&player=' + S.web_handle(ME) + '&limit=1&offset='
        pages = [self.get(q + str(i)) for i in range(3)]
        self.assertEqual([p['rows'][0]['ms'] for p in pages], [550, 600, 400])
        self.assertEqual([bool(p['more']) for p in pages], [True, True, False])
        self.assertEqual(self.get(q + '3')['rows'], [])

    def test_invalid_scope_cannot_become_global(self):
        for args in ('played', 'played&player=no', 'records&player=', 'records&player=1',
                     'records&only=other', 'other'):
            self.get(args, 400)
        self.get('records&player=123456789abc', 404)
        with patch.object(S, 'RANKED_LINKED', False):
            self.get('played&player=' + S.web_handle(ME)[:8], 404)


if __name__ == '__main__':
    unittest.main()
