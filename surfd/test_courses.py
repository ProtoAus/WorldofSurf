"""P2411: both read-only catalogue routes against a synthetic library and database."""
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

home = tempfile.TemporaryDirectory(prefix='wos-courses-')
root = Path(home.name)
for key in list(os.environ):
    if key.startswith('SURFD_'):
        del os.environ[key]
os.environ.update(SURFD_HOME=home.name, SURFD_GAME=home.name, SURFD_MAPS=str(root / 'maps'),
                  SURFD_RUNS=str(root / 'runs'), SURFD_MAPMETA=str(root / 'meta.txt'),
                  SURFD_ZONES_LOCAL=str(root / 'overrides'), SURFD_RANKED_LINKED='1')
(root / 'surfd.env').write_text('SURFD_KEY=testkey\n')
import surfd as S

ME, FIRST, SECOND = 'rider-c', 'rider-a', 'rider-b'
HANDLE = S.web_handle(ME)
GAME, WEB = '/api/board?courses=1', '/board/api/courses'


def course(*checkpoints):
    region = dict(points=[[0, 0], [0, 8], [8, 8]], bottom=0, height=8)
    gate = dict(regions=[region, region])
    return dict(zones=dict(segments=[dict(checkpoints=[gate] * (1 + n)) for n in checkpoints], end=gate))


def zone(main, *bonuses):
    return json.dumps(dict(formatVersion=1, tracks=dict(main=main, bonuses=bonuses)))


class Courses(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        maps = Path(S.MAPS_DIR)
        zones = Path(S.ZONES_DIR)
        local = Path(S.ZONES_LOCAL_DIR)
        for path in (zones, local, Path(S.mapmanifest.LIST_PATH).parent):
            path.mkdir(parents=True)
        # The two builds share neither counts nor completions. A higher
        # priority local document replaces (not augments) the online one.
        for name in ('surf_mixed', 'surf_mixed_css', 'surf_unknown', 'surf_disabled', 'bhop_unzoned',
                     'bhop_empty', 'surf_bad', 'surf_partial', 'surf_override', 'random_unlisted'):
            (maps / (name + '.bsp')).touch()
        linear = course(2)
        for name in ('surf_mixed', 'surf_mixed_css', 'bhop_empty', 'surf_override', 'kz_mode9'):
            (zones / (name + '.json')).write_text(zone(linear))
        (local / 'Surf_Mixed.json').write_text(zone(course(2, 0, 1), linear, None, course(0, 0)))
        (local / 'surf_override.json').write_text('{')
        (zones / 'surf_partial.json').write_text(zone(linear, {}, {'zones': {}}, linear))
        bad = course(0)
        bad['zones']['end']['regions'][0]['height'] = 0
        (zones / 'surf_bad.json').write_text(zone(bad))
        Path(S.mapmanifest.LIST_PATH).write_text(
            'FTESURF-MAPDL 1\n'
            'dl surf_mixed_css surf k 4 1 - 0 0 4 surf_mixed\n'
            'dl kz_mode9 bhop - 1 1 - 0 1 0 - ahop-only\n'
            'dl ph_other surf m 2 1 - 0 2 0\n')
        Path(S.MAPWATCH_CATALOGUE).write_text(json.dumps({'maps': {
            'surf_mixed': {'mtier': 3, 'ktier': 6}, 'surf_mixed_css': {'of': 'surf_mixed', 'ktier': 4}}}))
        Path(S.MOMTRACKS_PATH).write_text('surf_mixed\t1\t5\n')
        Path(S._race_mapmeta()).write_text(
            'FTESURF-MAPMETA 1\n'
            'meta surf_mixed 5 1 0 6 - - - 1 rank - A_B.2c_M.c3.bc.5fC - -\n'
            'meta surf_unknown 2 0 3 0 - - - 1 rank - - - -\n')
        db = S.connect()
        db.execute("INSERT INTO map_pool VALUES ('surf_disabled',0,1)")

        def put(name, who=ME, track=0, leg=0, ms=1100, submitted=10, tier='ranked', style='clean'):
            db.execute('INSERT INTO runs(map,track,leg,tier,style,player,name,ticks,tickrate,millis,flags,'
                       'node,runid,submitted) VALUES (?,?,?,?,?,?,?,100,100,?,0,?,?,?)',
                       (name, track, leg, tier, style, who, 'private-name', ms, 'private-node', 'private-id', submitted))
        put('surf_mixed')
        put('surf_mixed', FIRST, ms=900)
        put('surf_mixed', SECOND)  # equal time and date: board's player tie-break
        put('surf_mixed', 'rider-d', submitted=11)
        put('surf_mixed', leg=1)
        put('surf_mixed', leg=3)
        put('surf_mixed', track=1)
        put('surf_mixed', track=3, leg=1)
        put('surf_mixed', track=3, tier='momentum')
        put('surf_mixed', leg=2, style='segmented')
        put('surf_mixed', leg=2, tier='ksf')
        put('surf_mixed_css', tier='community')
        put('surf_mixed_css', style='tas')
        put('surf_mixed_css', tier='ranked@!rej:1')
        put('surf_mixed_css', ms=0)
        put('surf_disabled')
        put('bhop_unzoned')
        put('surf_old', FIRST)
        put('surf_old', leg=3)
        put('surf_old', track=1)
        put('surf_not_public', tier='community')
        put('surf_import_only', 'imported-player', tier='ksf')
        db.commit()
        db.close()

    def get(self, route=GAME, who=HANDLE, status=200, **args):
        if who is not None:
            args['player'] = who
        with S.app.test_client() as client:
            path, _, query = route.partition('?')
            if query:
                args['courses'] = 1
            response = client.get(path, query_string=args)
        self.assertEqual(response.status_code, status)
        for word in (ME, FIRST, SECOND, 'private-', 'steamid', 'submitted', 'flags', 'runid'):
            self.assertNotIn(word.encode(), response.data)
        return response.json

    def test_contract_rank_and_exact_build(self):
        game = self.get()
        self.assertEqual(game, self.get(WEB))
        self.assertEqual({k: v for k, v in game.items() if k != 'rows'},
                         dict(v=1, source='wos', style='clean', requested_player=HANDLE,
                              player_known=True, offset=0, more=False))
        rows = {r['map']: r for r in game['rows']}
        self.assertEqual(set(rows), {'surf_mixed', 'surf_mixed_css', 'surf_unknown', 'surf_bad', 'surf_old',
                                     'surf_override', 'surf_partial', 'bhop_empty', 'ph_other'})
        self.assertEqual(rows['surf_mixed'], dict(map='surf_mixed', board=True, type='staged', cp=3, tier=3,
                         author='A B, Mü_C', finishers=4, wr=900, rank=3, pb=1100, main='1',
                         stages='101', bonuses='1-0'))
        self.assertEqual(rows['surf_mixed_css'], dict(map='surf_mixed_css', board=True, type='linear', cp=2, tier=4,
                         author='', finishers=0, wr=0, rank=0, pb=0, main='0', stages='', bonuses=''))
        self.assertEqual(rows['bhop_empty']['main'], '0')
        self.assertEqual(rows['ph_other']['tier'], 2)
        self.assertFalse(rows['ph_other']['board'])
        self.assertFalse(rows['surf_unknown']['board'])
        self.assertTrue(rows['surf_old']['board'])
        self.assertTrue(rows['bhop_empty']['board'])

    def test_board_reference_uses_exact_build_and_tie_order(self):
        for route in ('/api/board', '/board/api/map'):
            q = dict(summary=1, viewer=HANDLE, map='surf_mixed', tier='ranked', offset=2)
            def board(**changes):
                with S.app.test_client() as client:
                    response = client.get(route, query_string=dict(q, **changes))
                self.assertEqual(response.status_code, 200)
                return response.json
            data = board()
            self.assertEqual(data['summary'], dict(leader_ms=900, leader_name='private-name',
                                                    total=4, pb_ms=1100, pb_rank=3, ahead_ms=1100))
            self.assertEqual(data['rows'][0]['r'], 3)
            build = board(map='surf_mixed_css', offset=0)
            self.assertEqual(build['summary']['pb_rank'], 0)
            leg = board(leg=1, offset=0)
            self.assertEqual(leg['summary']['pb_rank'], 1)
            self.assertEqual(leg['summary']['ahead_ms'], 0)

    def test_unresolved_and_numbered_courses(self):
        rows = {r['map']: r for r in self.get()['rows']}
        for name in ('surf_bad', 'surf_override', 'ph_other'):
            self.assertEqual([rows[name][k] for k in ('main', 'stages', 'bonuses')], ['?', '?', '?'])
        self.assertEqual(rows['surf_partial']['bonuses'], '-?0')
        self.assertEqual(rows['surf_unknown']['stages'], '???')
        self.assertEqual(rows['surf_unknown']['type'], 'staged')
        self.assertEqual(rows['surf_unknown']['tier'], 2)
        self.assertEqual([rows['surf_old'][k] for k in ('main', 'stages', 'bonuses')], ['0', '??1', '1?'])

    def test_guests_handles_and_privacy(self):
        for token in (None, '', 'abcdefabcdef'):
            data = self.get(WEB, token)
            self.assertFalse(data['player_known'])
            self.assertEqual(data['requested_player'], token or '')
            row = next(r for r in data['rows'] if r['map'] == 'surf_mixed')
            self.assertEqual((row['wr'], row['finishers'], row['pb'], row['rank']), (900, 4, 0, 0))
            self.assertEqual((row['main'], row['stages'], row['bonuses']), ('u', 'uuu', 'u-u'))
            old = next(r for r in data['rows'] if r['map'] == 'surf_old')
            self.assertEqual(old['bonuses'], 'u?')
        self.assertEqual(self.get(who=HANDLE[:8])['rows'], self.get()['rows'])
        with patch.object(S, 'RANKED_LINKED', False):
            self.assertFalse(self.get(who=HANDLE[:8])['player_known'])
        self.get(WEB, HANDLE[:8], 400)
        self.get(GAME, 'a' * 32, 400)

    def test_known_empty_player_and_read_budget(self):
        data = self.get(WEB, S.web_handle('imported-player'))
        self.assertTrue(data['player_known'])
        row = next(r for r in data['rows'] if r['map'] == 'surf_mixed')
        self.assertEqual((row['main'], row['stages'], row['bonuses']), ('0', '000', '0-0'))
        self.assertEqual((row['pb'], row['rank']), (0, 0))
        with patch.object(S, 'rate_ok', return_value=False), patch.object(S, '_course_build') as scan:
            self.get(GAME, status=429)
            self.get(WEB, status=429)
            scan.assert_not_called()
        with S.app.test_client() as client:
            self.assertEqual(client.post(WEB).status_code, 405)
            self.assertEqual(client.post(GAME).status_code, 405)

    def test_dedicated_mount_order(self):
        game = root / 'ftesurf'
        dirs = [game / 'data/maps/zones/local', Path(S.ZONES_MOMLOCAL_DIR), Path(S.ZONES_CURATED_DIR)]
        docs = [d / 'bhop_empty.json' for d in dirs]
        try:
            for i, f in enumerate(docs):
                f.parent.mkdir(exist_ok=True, parents=True)
                f.write_text(zone(course(0), *([course(0)] * (i + 1))))
            for expect, f in zip(('0', '00', ''), docs):
                S.maps_reset()
                result = next(r for r in self.get()['rows'] if r['map'] == 'bhop_empty')
                self.assertEqual(result['bonuses'], expect)
                f.unlink()
        finally:
            for f in docs:
                f.unlink(missing_ok=True)
            S.maps_reset()

    def test_zone_refresh_and_bounded_geometry(self):
        path = Path(S.ZONES_DIR) / 'surf_bad.json'
        original = path.read_bytes()
        S.maps_reset()
        try:
            data = self.get()
            initial = S._course_zone.cache_info()
            self.assertGreater(initial.misses, 0)
            path.write_text(zone(course(0, 0)))
            self.assertEqual(self.get(), data)
            self.assertEqual(S._course_zone.cache_info(), initial)
            S._courses['at'] -= S.COURSE_TTL + 1
            rows = {r['map']: r for r in self.get()['rows']}
            self.assertEqual(rows['surf_bad']['stages'], '00')
            refresh = S._course_zone.cache_info()
            self.assertEqual(refresh.misses, initial.misses + 1)
            self.assertGreater(refresh.hits, 0)
            for malformed in (zone(course(127)), zone(course(1)).replace('{', '{"tracks":{},', 1),
                              ' ' * 262145, zone(course(0)).replace('1, "tracks"', 'true, "tracks"')):
                path.write_text(malformed)
                S._courses['at'] -= S.COURSE_TTL + 1
                rows = {r['map']: r for r in self.get()['rows']}
                self.assertEqual(rows['surf_bad']['main'], '?')
        finally:
            path.write_bytes(original)
            S.maps_reset()

    def test_bounded_pages_and_shared_snapshot(self):
        extra = ['surf_p%04d' % i for i in range(805)]
        listing = root / 'many.txt'
        listing.write_text(Path(S.mapmanifest.LIST_PATH).read_text() + ''.join(
            'dl %s surf m 1 1 - 0 1 0\n' % name for name in extra))
        S.maps_reset()
        try:
            with patch.object(S.mapmanifest, 'LIST_PATH', str(listing)), \
                    patch.object(S, '_course_build', wraps=S._course_build) as build:
                a = self.get(limit=9999)
                b = self.get(WEB, offset=400)
                c = self.get(who=None, offset=800)
                self.assertEqual([len(r['rows']) for r in (a, b, c)], [400, 400, 14])
                self.assertEqual([r['more'] for r in (a, b, c)], [True, True, False])
                names = [r['map'] for page in (a, b, c) for r in page['rows']]
                self.assertEqual(names, sorted(set(names)))
                self.assertTrue(set(extra) <= set(names))
                self.assertFalse(self.get(offset=10000)['rows'])
                self.assertEqual(build.call_count, 1)
        finally:
            S.maps_reset()


if __name__ == '__main__':
    unittest.main()
