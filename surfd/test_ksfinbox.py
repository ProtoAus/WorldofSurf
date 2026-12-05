#!/usr/bin/env python3
"""Use real importer/linker and a fixture DB; no SSH, KSF fetches, or live data."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

parser = argparse.ArgumentParser()
parser.add_argument('--out', required=True, type=Path)
args, rest = parser.parse_known_args()
args.out = args.out.resolve()
if not any((p / 'OWNER.md').is_file() for p in (args.out, *args.out.parents)):
    parser.error('--out requires an ancestor OWNER.md')
args.out.mkdir(mode=0o700, exist_ok=True, parents=True)
clean = Path(tempfile.mkdtemp(prefix='ksfinbox-', dir=args.out))
os.environ.update(SURFD_HOME=str(clean), SURFD_DB=str(clean / 'test.db'), SURFD_RANKED_LINKED='1')
import ksfimport as K
import ksfgrab as G
import surfd as S


def binary(zone=0):
    touches = ((0, 2, zone or 1), (2, 3, zone or 1), (6, 2, zone or 99))
    data = struct.pack('<4i', 2, 99, 500, len(touches))
    for tick, action, ident in touches:
        data += struct.pack('<3i', tick, action, ident) + bytes(512)
    return data + b''.join(struct.pack('<i9f', 8, i * 3, 0, 40, 0, 90, 0, 200, 0, 0) for i in range(10))


class Inbox(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(dir=args.out)
        self.addCleanup(temp.cleanup)
        base = Path(temp.name).resolve()
        self.inbox, self.data, self.maps = (base / n for n in ('inbox', 'data', 'maps'))
        for path in (self.inbox, self.data, self.maps):
            path.mkdir(mode=0o700)
        self.cache = self.data / 'cache'
        self.cache.mkdir(mode=0o700)
        self.catalogue = self.data / 'mapdl.txt'
        self.catalogue.write_text('FTESURF-MAPDL 1\n'
                                  'dl surf_hallow surf - 5 100 2026-11-28 1 0 5\n'
                                  'dl surf_native surf m 4 100 2026-11-28 1 4 0\n'
                                  'dl surf_portbase surf - 5 100 2026-11-28 1 0 5\n'
                                  'dl surf_port surf k 5 100 2026-11-28 1 0 5 surf_portbase\n'
                                  'dl surf_no_zone surf k 3 100 2026-11-28 1 0 3\n')
        for name in ('surf_hallow', 'surf_native', 'surf_portbase', 'surf_port', 'surf_no_zone'):
            (self.maps / (name + '.bsp')).touch()
        self.db = self.data / 'test.db'
        for name, value in dict(DATA_DIR=str(self.data), DB_PATH=str(self.db), MAPS_DIR=str(self.maps),
                                KSF_DIR=str(self.data / 'ksfruns')).items():
            p = patch.object(S, name, value)
            p.start()
            self.addCleanup(p.stop)
        zone_index = patch.object(S, 'zone_file_index', return_value={'surf_hallow', 'surf_native', 'surf_portbase', 'surf_port'})
        zone_index.start()
        self.addCleanup(zone_index.stop)
        deny = patch.object(K, 'fetch', side_effect=AssertionError('publisher must never contact KSF'))
        deny.start()
        self.addCleanup(deny.stop)
        S.migrate()
        self.conn = S.connect(existing_only=True)
        self.addCleanup(self.conn.close)

    def put(self, path, body):
        old = os.umask(0o077)
        try:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(body)
        finally:
            os.umask(old)

    def stage(self, mapname='surf_hallow', player=7, *, zone=0, time=.06, when=1796144000, demo=False,
              corrupt=False, stages=0, time_file=True):
        leaf = f'replay_css_5_0_{player}_{when}.rec' if demo else ''
        row = dict(zone=zone, rank=1, playerID=player, steamID=f'STEAM_0:0:{player}', name='fixture', time=time,
                   date=when, record_id=player + 100, file=leaf)
        key = K.record_key(row)
        entry = self.inbox / mapname / 'mode0' / f'zone{zone}' / key
        doc = dict(v=1, source=K.KSF_BASE, game='css66', map=mapname, mode=0, stageCount=stages,
                   record=row, recordKey=key)
        if time_file:
            self.put(entry / 'time.json', json.dumps(doc).encode())
        if demo:
            body = binary(zone)
            manifest = doc | dict(sha256=hashlib.sha256(body).hexdigest() if not corrupt else 'b'*64,
                                  upstream=K.KSF_BASE + '/api/replays/' + leaf + '?game=66t', conversionError=None)
            self.put(entry / 'replay' / 'source.rec', body)
            self.put(entry / 'replay' / 'manifest.json', json.dumps(manifest).encode())
            self.put(entry / 'replay' / 'watch.rec', b'NEVER PUBLISH ME')
        return row, entry

    def tick(self, maximum=100, go=True, only=None, references=None):
        return K.inbox_tick(self.inbox, self.catalogue, self.cache, maximum, go=go, only=only, references=references)

    def native(self, row, mapname='surf_hallow'):
        r = K.rec_row(mapname, 0, 0, row)
        with self.conn:
            self.conn.execute('INSERT INTO runs(map,track,leg,tier,style,player,name,ticks,tickrate,'
                              "millis,flags,node,runid,submitted,replay_id) VALUES(?,0,0,'ranked','clean',?,'native',100,66,"
                              "1000,0,'lobby','ranked-fixture',1234,0)", (r['map'], r['player']))
        return tuple(self.conn.execute('SELECT * FROM runs WHERE tier = ?', (S.TIER_RANKED,)).fetchone())

    def test_preview_and_publish_exact_playback_ranked_unchanged(self):
        row, entry = self.stage(demo=True)
        self.stage(player=8, zone=31, demo=True)
        self.stage(player=9)
        native = self.native(row)
        self.assertEqual(self.tick(go=False), dict(checked=3, times=3, written=0, linked=0, invalid=0, raw_only=0))
        self.assertFalse(list(self.cache.iterdir()))
        self.assertEqual(self.conn.execute('SELECT count(*) FROM runs').fetchone()[0], 1)
        self.assertEqual(self.tick()['linked'], 2)
        self.assertEqual(self.conn.execute('SELECT count(*) FROM runs WHERE tier=?', (S.TIER_KSF,)).fetchone()[0], 3)
        self.assertEqual(tuple(self.conn.execute('SELECT * FROM runs WHERE tier=?', (S.TIER_RANKED,)).fetchone()), native)
        for p in self.conn.execute('SELECT * FROM replays ORDER BY track'):
            self.assertEqual((p['tier'], p['kind']), (S.TIER_KSF, 'ksf'))
            path, _ = S.replay_file(p)
            body = Path(path).read_bytes()
            self.assertTrue(body.startswith(b'FTESURF-REC '))
            self.assertIn(b'foreign ksf ', body)
            self.assertNotIn(b'NEVER PUBLISH ME', body)
        self.assertEqual(entry.joinpath('replay/watch.rec').read_bytes(), b'NEVER PUBLISH ME')
        counts = self.tick()
        self.assertEqual((counts['written'], counts['linked']), (0, 0))
        # Also prove the rows appear through the route the client uses.
        client = S.app.test_client()
        for tier, expected, other in [('ksf', 'fixture', 'native'), ('ranked', 'native', 'fixture')]:
            response = client.get('/api/board', query_string=dict(map='surf_hallow', tier=tier))
            self.assertEqual(response.status_code, 200, response.get_data(as_text=True))
            self.assertIn(expected, response.get_data(as_text=True))
            self.assertNotIn(other, response.get_data(as_text=True))

    def test_eligibility_is_exact_and_requires_zones(self):
        for name in ('surf_hallow', 'surf_native', 'surf_portbase', 'surf_port', 'surf_no_zone'):
            self.stage(name)
        self.assertEqual(self.tick()['written'], 2)
        self.assertEqual([r[0] for r in self.conn.execute('SELECT map FROM runs ORDER BY map')], ['surf_hallow', 'surf_port'])
        with self.assertRaisesRegex(ValueError, 'exact KSF'):
            self.tick(only='surf_portbase')

    def test_reference_imports_only_approved_courses_on_exact_archive_no_replay(self):
        name = 'surf_reference'
        body = b'VBSPexact archive bytes'
        target = self.maps / (name + '.bsp')
        target.write_bytes(body)
        pin = hashlib.sha256(body).hexdigest()
        opt = f'{name}:{pin}:0,31'
        row, _ = self.stage(name, demo=True)
        self.stage(name, player=8, zone=31, demo=True)
        self.stage(name, player=9, zone=32, demo=True)
        self.stage(name, player=10, demo=True, time_file=False)
        native = self.native(row, name)
        with patch.object(G, 'install', side_effect=AssertionError('reference cannot publish a replay')):
            self.assertEqual(self.tick()['written'], 0)  # no trusted tier or local zones
            refs = dict(K.parse_args(['--browser-inbox', str(self.inbox), '--inbox-reference', opt]).inbox_reference)
            self.assertEqual(self.tick(go=False, only=name, references=refs)['times'], 2)
            result = self.tick(only=name, references=refs)
        self.assertEqual((result['times'], result['written'], result['linked']), (2, 2, 0))
        self.assertEqual([tuple(r) for r in self.conn.execute("SELECT track, replay_id FROM runs WHERE tier='ksf' ORDER BY track")],
                         [(0, 0), (1, 0)])
        self.assertEqual(tuple(self.conn.execute("SELECT * FROM runs WHERE tier='ranked'").fetchone()), native)
        http = S.app.test_client()
        for route in ('/api/board', '/board/api/map'):
            for track in (0, 1):
                res = http.get(route, query_string=dict(map=name, tier='ksf', track=track))
                self.assertEqual(res.status_code, 200, res.get_data(as_text=True))
                self.assertEqual(len(res.get_json()['rows']), 1)
        target.write_bytes(b'VBSPother build')
        self.stage(name, player=11, zone=31)
        self.stage('surf_hallow', player=12)
        # Hash refusal applies to the named reference without freezing other maps.
        self.assertEqual(self.tick(references=refs)['written'], 1)
        with self.assertRaisesRegex(ValueError, 'matching reference BSP'):
            self.tick(only=name, references=refs)
        target.unlink()
        elsewhere = self.maps / 'original.bsp'
        elsewhere.write_bytes(body)
        target.symlink_to(elsewhere)
        with self.assertRaisesRegex(ValueError, 'matching reference BSP'):
            self.tick(only=name, references=refs)

    def test_reference_parsing_refuses_bad_scopes_and_cannot_enable_upstream(self):
        prefix = ['--browser-inbox', str(self.inbox)]
        good = f'surf_reference:{"a" * 64}:0,31'
        cases = [[], prefix + ['--watch'], prefix + ['--demos'], prefix + ['--inbox-reference', good]]
        for tokens in cases:
            with self.subTest(tokens=tokens), patch('sys.stderr'), self.assertRaises(SystemExit):
                K.parse_args(tokens + ['--inbox-reference', good])
        for named in ('surf_ref:foobar:0', f'../surf_ref:{"a" * 64}:0',
                      f'surf_ref:{"a" * 64}:0,0', f'surf_ref:{"a" * 64}:100'):
            with self.subTest(named=named), patch('sys.stderr'), self.assertRaises(SystemExit):
                K.parse_args(prefix + ['--inbox-reference', named])

    def test_corrupt_assets_and_slower_replacement_do_not_relink(self):
        row, entry = self.stage(demo=True)
        self.assertEqual(self.tick()['linked'], 1)
        before = tuple(self.conn.execute('SELECT * FROM runs').fetchone())
        self.stage(time=.075, when=1796144001, demo=True)
        self.stage(player=8, demo=True, corrupt=True)
        result = self.tick()
        self.assertEqual(result['invalid'], 1)
        self.assertEqual(result['linked'], 0)
        self.assertEqual(tuple(self.conn.execute('SELECT * FROM runs WHERE runid=?', (K.record_key(row),)).fetchone()), before)
        self.assertEqual(self.conn.execute('SELECT count(*) FROM replays').fetchone()[0], 1)

    def test_saved_record_cannot_bind_unidentified_pb(self):
        row, _ = self.stage(demo=True)
        existing = K.rec_row('surf_hallow', 0, 0, row | {'record_id': None})
        self.assertEqual(K.write_rows([existing]), 1)
        self.assertEqual(self.tick()['written'], 0)
        live = self.conn.execute('SELECT runid,replay_id FROM runs WHERE tier=?', (S.TIER_KSF,)).fetchone()
        self.assertEqual(tuple(live), ('', 0))
        self.assertEqual(self.conn.execute('SELECT COUNT(*) FROM ksf_unbound').fetchone()[0], 1)

    def test_file_permissions_alias_and_late_replay(self):
        _, entry = self.stage(demo=True, time_file=False)
        self.assertEqual(self.tick()['written'], 0)
        _, entry = self.stage(demo=True)
        entry.joinpath('time.json').chmod(0o644)
        self.assertEqual(self.tick()['invalid'], 1)
        entry.joinpath('time.json').chmod(0o600)
        alias = entry / 'alias.json'
        os.link(entry / 'time.json', alias)
        self.assertEqual(self.tick()['invalid'], 1)
        alias.unlink()
        self.assertEqual(self.tick()['linked'], 1)

    def test_replay_only_needs_exact_live_record(self):
        row, _ = self.stage(demo=True, time_file=False)
        other, _ = self.stage(player=8, demo=True, time_file=False)
        self.assertEqual(K.write_rows([K.rec_row('surf_hallow', 0, 0, row),
                                      K.rec_row('surf_hallow', 0, 0, other | {'time': .059})]), 2)
        result = self.tick()
        self.assertEqual((result['times'], result['written'], result['linked']), (0, 0, 1))
        self.assertEqual(self.conn.execute('SELECT count(*) FROM runs').fetchone()[0], 2)
        self.assertTrue(G.ready(self.conn, G.candidate('surf_hallow', 0, 0, row)))
        self.assertFalse(G.ready(self.conn, G.candidate('surf_hallow', 0, 0, other)))

    def child(self, db, *options, entrypoint=None, browser_args=None):
        zones = self.maps / 'zones'
        zones.mkdir(exist_ok=True)
        (zones / 'surf_hallow.json').write_text('{}')
        if browser_args is None:
            browser_args = ('--browser-inbox', str(self.inbox), '--inbox-catalogue', str(self.catalogue))
        cmd = [sys.executable, '-B', str(entrypoint or Path(K.__file__).resolve()), *browser_args,
               '--cache', str(self.cache), *options]
        env = os.environ | dict(SURFD_HOME=str(self.data), SURFD_DB=str(db), SURFD_MAPS=str(self.maps),
                                SURFD_ZONES=str(zones), SURFD_KSF_RUNS=str(self.data / 'ksfruns'))
        return subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=30)

    def test_fresh_cli_never_runs_native_policy_or_creates_db(self):
        row, _ = self.stage(demo=True)
        ranked = self.native(row)  # a non-account id the normal migration would demote
        for opts, written in [((), 0), (('--go',), 1)]:
            run = self.child(self.db, *opts)
            self.assertEqual(run.returncode, 0, run.stderr)
            self.assertEqual(json.loads(run.stdout)['written'], written)
            self.assertEqual(tuple(self.conn.execute('SELECT * FROM runs WHERE tier=?', (S.TIER_RANKED,)).fetchone()), ranked)
        for malformed in (['--browser-inbo', str(self.inbox)], ['--browser-inbox='], ['--inbox-map', 'surf_hallow'],
                          ['--browser-inbox', str(self.inbox), '--demos']):
            denied = self.child(self.db, '--go', browser_args=malformed)
            self.assertNotEqual(denied.returncode, 0, denied.stdout)
            self.assertEqual(tuple(self.conn.execute('SELECT * FROM runs WHERE tier=?', (S.TIER_RANKED,)).fetchone()), ranked)
        missing = self.data / 'must-not-exist.db'
        denied = self.child(missing, '--go')
        self.assertNotEqual(denied.returncode, 0)
        self.assertFalse(missing.exists())

    def test_pinned_source_refuses_closed_then_imports_under_open(self):
        source = Path(K.__file__).resolve().parent
        tools = source.parent / 'tools'
        sys.path.insert(0, str(tools))
        try:
            import surfd_import_dispatch as dispatch
            import surfd_transition_guard as guard
        finally:
            sys.path.remove(str(tools))
        home, state, legacy = (self.data / n for n in ('fixture-runtime', 'fixture-state', 'fixture-legacy'))
        for path in (home, state, legacy):
            path.mkdir(mode=0o700)
        def digest(path):
            return hashlib.sha256(path.read_bytes()).hexdigest()
        # P2110: social.py imports story_editor, which the legacy tour91 list predates.
        for name in sorted(guard.TOUR91_RUNTIME | {'story_editor.py'}):
            target = home / name
            target.parent.mkdir(exist_ok=True)
            if name in ('momfetch.py', 'msml.py'):
                origin = tools / name  # staged at the runtime root by the backend packager
            else:
                origin = (source.parent if name.startswith('tools/') else source) / name
            shutil.copyfile(origin, target)
        converters = {}
        ext = self.data / 'external'
        for name in ('momimport', 'momreimport', 'momreplay'):
            path = ext / (name + '.py')
            self.put(path, b'# Unused synthetic converter\n')
            converters[name] = dict(origin=str(path), sha256=digest(path))
        entrypoint = legacy / 'ksfimport.py'
        generation = 'd' * 40
        manifest = dict(generation=generation, source_home=str(home), target_schema=26, runtime_profile='members-v1',
                        hashes={name: digest(home / name) for name in guard.TOUR91_RUNTIME}, external_python=converters,
                        routes={'ksf_inbox': [str(Path(sys.executable).resolve()), str(entrypoint)]})
        self.put(state / 'manifest.json', json.dumps(manifest).encode())
        self.put(state / 'admission.lock', b'')
        options = dict(dispatch_path=dispatch.__file__, dispatch_sha256=digest(Path(dispatch.__file__)),
                       guard_path=guard.__file__, guard_sha256=digest(Path(guard.__file__)),
                       state_dir=str(state), generation=generation)
        self.put(entrypoint, dispatch.render_wrapper(source_relative='ksfimport.py', **options))
        row, _ = self.stage(demo=True)
        ranked = self.native(row)
        exact = self.maps / 'surf_reference.bsp'
        exact.write_bytes(b'VBSPfixture')
        self.stage('surf_reference', zone=31, demo=True)
        browser_args = ('--browser-inbox', str(self.inbox), '--inbox-catalogue', str(self.catalogue),
                        '--inbox-reference', f'surf_reference:{digest(exact)}:31')
        for admission in ('CLOSED', 'OPEN'):
            self.put(state / 'state.json', json.dumps(dict(admission=admission, generation=generation,
                                                         closure='e'*32)).encode())
            run = self.child(self.db, '--go', entrypoint=entrypoint, browser_args=browser_args)
            if admission == 'CLOSED':
                self.assertNotEqual(run.returncode, 0)
                self.assertIn('admission not OPEN', run.stderr)
                self.assertEqual(self.conn.execute('SELECT count(*) FROM runs WHERE tier=?', (S.TIER_KSF,)).fetchone()[0], 0)
                self.assertFalse(list(self.cache.iterdir()))
            else:
                self.assertEqual(run.returncode, 0, run.stderr)
                result = json.loads(run.stdout)
                self.assertEqual((result['written'], result['linked']), (2, 1))
                self.assertEqual(self.conn.execute("SELECT replay_id FROM runs WHERE map='surf_reference' AND tier='ksf'").fetchone()[0], 0)
            self.assertEqual(tuple(self.conn.execute('SELECT * FROM runs WHERE tier=?', (S.TIER_RANKED,)).fetchone()), ranked)

    def test_eligibility_rejects_bsp_directory_and_dangling_symlink(self):
        self.stage()
        bsp = self.maps / 'surf_hallow.bsp'
        bsp.unlink()
        bsp.mkdir()
        self.assertEqual(self.tick()['written'], 0)
        bsp.rmdir()
        bsp.symlink_to(self.maps / 'not-installed.bsp')
        self.assertEqual(self.tick()['written'], 0)

    def test_cache_overlap_and_unsafe_links_cannot_write_other_files(self):
        self.stage()
        sentinel = self.data / 'sentinel'
        sentinel.write_bytes(b'pinned native DB stand-in')
        self.cache.chmod(0o2755)  # production's cache can be listed, not written, by others
        with self.assertRaisesRegex(ValueError, 'separate'):
            K.inbox_tick(self.inbox, self.catalogue, self.inbox / 'cache', 4, go=True)
        self.assertFalse((self.inbox / 'cache').exists())
        (self.cache / '.lock').symlink_to(sentinel)
        with self.assertRaises(OSError):
            self.tick()
        (self.cache / '.lock').unlink()
        cursor = self.cache / 'browser-inbox.json'
        cursor.symlink_to(sentinel)
        with self.assertRaises(OSError):
            self.tick()
        cursor.unlink()
        predict = self.cache / 'browser-inbox.json.tmp'
        predict.symlink_to(sentinel)
        self.assertEqual(self.tick()['written'], 1)
        self.assertTrue(predict.is_symlink())
        self.assertEqual(sentinel.read_bytes(), b'pinned native DB stand-in')
        self.assertEqual(cursor.stat().st_mode & 0o777, 0o600)
        self.assertEqual(set(p.name for p in self.cache.iterdir()), {'.lock', cursor.name, predict.name})
        self.cache.chmod(0o2775)
        with self.assertRaisesRegex(ValueError, 'unsafe inbox directory'):
            self.tick()

    def test_bad_processed_inputs_do_not_pin_cursor(self):
        _, bad = self.stage(player=10, demo=True)
        bad.joinpath('replay/source.rec').unlink()
        bad.joinpath('replay/source.rec').symlink_to('/dev/null')
        _, bad = self.stage(player=11, demo=True)
        bad.joinpath('replay/manifest.json').write_text('['*1800 + ']'*1800)
        _, bad = self.stage(player=12)
        timefile = bad / 'time.json'
        doc = json.loads(timefile.read_text())
        doc['record']['name'] = '\ud800'
        timefile.write_text(json.dumps(doc))
        self.stage(player=13, demo=True)
        result = self.tick()
        self.assertEqual((result['invalid'], result['linked']), (3, 1))
        self.assertIn('ksf-113-', (self.cache / 'browser-inbox.json').read_text())

    def test_intermediate_link_swap_is_refused_after_enumeration(self):
        self.stage()
        original = K.inbox_publish
        impostor = self.inbox.parent / 'outside'
        zone = self.inbox / 'surf_hallow/mode0/zone0'
        def moved(*args):
            zone.rename(impostor)
            zone.symlink_to(impostor, target_is_directory=True)
            return original(*args)
        with patch.object(K, 'inbox_publish', side_effect=moved):
            res = self.tick()
        self.assertEqual((res['checked'], res['invalid'], res['written']), (1, 1, 0))

    def test_bounded_cursor_wrap_and_demo_budget(self):
        for player in range(10, 20):
            self.stage(player=player, demo=True)
        self.assertEqual(self.tick()['linked'], 8)
        self.assertEqual(self.tick(maximum=1)['linked'], 1)
        self.assertEqual(self.tick(maximum=1)['linked'], 1)
        self.assertEqual(self.tick(maximum=1)['linked'], 0)
        self.assertEqual(self.conn.execute('SELECT count(*) FROM replays').fetchone()[0], 10)


if __name__ == '__main__':
    unittest.main(argv=[sys.argv[0], *rest])
