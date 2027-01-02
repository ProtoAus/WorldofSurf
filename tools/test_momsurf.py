"""Offline controls for the original WOS Surf replay comparison. No game files needed."""
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import momsurf
import momsurf_stats as stats


class ComparisonTests(unittest.TestCase):
    def test_guard_main_track(self):
        header = dict(map='surf_test', tick_interval=.0149999997, game_mode=1, track_type=0,
                      track_number=1, ticks=3, map_sha1='ABC')
        rep = dict(header=header, ticks=[SimpleNamespace(tick=i, timer_state=2) for i in range(3)],
                   events=[(1, 0, None), (2, 1, None)])
        self.assertEqual(momsurf.check_run(rep, 'surf_test', 'abc'), (1, 2))
        for key, value in (('map', 'surf_a/..'), ('map_sha1', 'def'), ('tick_interval', .01),
                           ('game_mode', 2), ('track_type', 1), ('track_number', 2), ('ticks', 2)):
            with self.subTest(key=key), self.assertRaises(ValueError):
                wrong = dict(rep, header=dict(header, **{key: value}))
                momsurf.check_run(wrong, 'surf_test', 'abc')
        with self.assertRaises(ValueError):
            momsurf.check_run(dict(rep, events=[]), 'surf_test', 'abc')

    def test_zone_precedence(self):
        with tempfile.TemporaryDirectory() as tmp:
            top = Path(tmp)
            cfg = top / 'ftesurf/cfg/maps/map_surf_test.cfg'
            cfg.parent.mkdir(parents=True)
            cfg.write_text('set sv_maxvelocity 4000\n')
            for folder, cap in [('maps/zones/local', 4500), ('data/maps/zones/curated', 5000),
                                ('data/maps/zones/local', 0)]:
                zone = top / 'ftesurf' / folder / 'surf_test.json'
                zone.parent.mkdir(parents=True)
                zone.write_text('{"maxVelocity": %d}' % cap)
                self.assertEqual(momsurf.map_rules(top, 'surf_test', True)['maxvel'], cap or 4000)
                self.assertEqual(momsurf.map_rules(top, 'surf_test', False)['maxvel'], 4500)

    def test_native_output_must_be_complete(self):
        with tempfile.TemporaryDirectory() as tmp:
            top = Path(tmp)
            log = top / 'server.log'
            out = top / 'test.out.txt'
            head = '# pm_stepsim map surf_test ' + momsurf.PROFILE.format(cap=3500) + '\n'
            row = '1 0 0 0 1 0 0 0 0 1 0 0 0 0 0 0 0 64 0 64 0\n'
            log.write_text('Server spawned.\npm_stepsim: 1 ticks written to momstep/test.out.txt, 0 lines skipped\n')
            out.write_text(head + row)

            def read():
                return momsurf.results(top, 'test', 'surf_test', 1, 3500)

            self.assertEqual(read()[1]['v'], (1, 0, 0))
            for text in (head, row, head + head + row, head + row * 2, head + '2' + row[1:],
                         head + row.replace(' 1 ', ' 2 '), head + row.replace('64', 'nan'),
                         head + row[:-4], head.replace('3500', '5000') + row,
                         head.replace('surf_test', 'surf_other') + row):
                out.write_text(text)
                with self.assertRaises(ValueError):
                    read()
            out.write_text(head.replace('src 31 ', 'src 1024 ') + row)
            with self.assertRaises(ValueError):
                read()
            with self.assertRaises(ValueError):
                momsurf.results(top, 'test', 'surf_test', 1, 3500, trial=True)
            log.write_text('pm_mover_trial: runs on this map do not count.\n' + log.read_text())
            with self.assertRaises(ValueError):  # Older trial 1024 is not the ledge trial.
                momsurf.results(top, 'test', 'surf_test', 1, 3500, trial=True)
            out.write_text(head.replace('src 31 ', 'src 1026 ') + row)
            self.assertIn(1, momsurf.results(top, 'test', 'surf_test', 1, 3500, trial=True))
            out.write_text(head + row)
            with self.assertRaises(ValueError):
                momsurf.results(top, 'test', 'surf_test', 1, 3500, trial=True)
            log.write_text('Server spawned.\n')
            with self.assertRaises(ValueError):
                read()

    def test_speed_is_not_vector_error(self):
        sample = stats.Sample()
        for speed in (19, 30, 45):
            sample.add(dict(sp_mom=30, sp_ours=speed, dv=60, do=0, ground_ours=1, ground_mom=0))
        s = sample.summary()
        self.assertEqual(s['velocity']['50'], 60)
        self.assertEqual(s['speed']['50'], 11)
        self.assertEqual(s['speed']['95'], 15)
        self.assertEqual(s['ground'], 3)
        self.assertEqual((s['slower_over_10'], s['faster_over_10']), (1, 1))

    def test_ramp_and_ambiguity(self):
        slope = dict(kind='air', contact=1, cnz=.65)
        self.assertEqual(stats.phase(slope, None), 'board')
        self.assertEqual(stats.phase(slope, slope), 'ride')
        self.assertEqual(stats.phase(dict(slope, contact=0), slope), 'departure')
        self.assertEqual(stats.phase(dict(slope, contact=3), slope), 'ambiguous_contact')
        self.assertEqual(stats.phase(dict(slope, kind='jump'), slope), 'leave_ground')
        self.assertEqual(stats.cohort(dict(skip='transit'), None), 'excluded')
        self.assertEqual(stats.cohort(dict(skip=''), SimpleNamespace(wish_x=None)), 'no_wish')

    def test_projection_not_an_inferred_config(self):
        a = SimpleNamespace(flags=0, vx=1000, vy=2, vz=500)
        b = SimpleNamespace(flags=0, vx=1000, vy=30, vz=488, wish_x=0, wish_y=260)
        self.assertEqual(stats.projection(a, b), 30)
        b.vy = 56
        self.assertEqual(stats.projection(a, b), 56)
        b.vz = 500
        self.assertIsNone(stats.projection(a, b))


if __name__ == '__main__':
    unittest.main()
