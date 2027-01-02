"""Offline chain controls. No map, server, replay or network required."""
import math
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import momchain
import momphysical as physical


class PhysicalTests(unittest.TestCase):
    def test_angle_cells(self):
        self.assertEqual(len(physical.CENTERS), 2048)
        self.assertGreater(physical.CENTERS[0], 0)
        self.assertLess(physical.CENTERS[-1], 0)
        self.assertNotEqual(physical.wire_angle(180.024), physical.wire_angle(-179.976))
        self.assertEqual(physical.wire_angle(-3.3), -600 * physical.STEP)
        scale = physical.f32(physical.f32(2048 / 360) * physical.f32(.9999))
        for code, center in enumerate(physical.CENTERS):
            word = physical.wire_angle(center) % 360
            self.assertEqual(min(round(physical.f32(word * scale)), 2047), code)
        for word in range(-32768, 32768):
            self.assertEqual(physical.wire_angle(word * physical.STEP), word * physical.STEP)

    def test_opposing_keys(self):
        keys = [0, 1536, 512, 1536, 1536, 1024, 1536, 0]
        rows = [(0,) * 7 + (k, 0) for k in keys]
        self.assertEqual([x[1] for x in physical.commands(rows)], [0, 0, -450, 450, 450, 450, -450, 0])
        self.assertEqual([x[1] for x in physical.commands(rows, cancel=True)], [0, 0, -450, 0, 0, 450, 0, 0])
        # The order of presses precedes this window. It still matters on tick 1.
        self.assertEqual(physical.window(rows, 3, 1, 'middle').split()[14], '450')
        with self.assertRaises(ValueError):
            physical.window(rows, 0, len(rows), 'middle')

    def test_seed_only(self):
        states = [(1, 2, 3, 4, 5, 90, 2, 6, 8), (0,) * 7 + (8, 2047), (0,) * 7 + (10, 0)]
        middle = physical.window(states, 0, 2, 'middle')
        self.assertNotEqual(middle, physical.window(states, 0, 2, 'legacy'))
        states[1] = (98,) * 7 + states[1][7:]
        self.assertEqual(middle, physical.window(states, 0, 2, 'middle'))
        a, b = [list(map(float, line.split())) for line in middle.splitlines()]
        self.assertEqual(a[7:13], [0, 1, 0, 0, .25, 3])
        self.assertEqual(b[1:13], [0] * 12)
        self.assertEqual(b[16], 1)
        self.assertLess(a[-1], 0)
        self.assertGreater(b[-1], 0)

    def test_raw_index_and_timer(self):
        props = ('m_vecOrigin', 'm_vecOrigin[2]', 'm_vecVelocity[0]', 'm_vecVelocity[1]',
                 'm_vecVelocity[2]', 'm_fFlags', 'm_nPhysicalButtons', 'm_angEyeAngles[1]')
        frames = [(i, {1: {(7, None): angle}, 2: {(0, None): 2}}, None)
                  for i, angle in enumerate((0, 360, 0, 1))]
        replay = SimpleNamespace(header=dict(version=2, game_mode=1, track_type=0, track_number=1, ticks=4),
                                 tick_interval=.015, events=[(1, 0, None), (3, 1, None)],
                                 player_ent=1, _timer_ent=lambda: 2, frames=lambda: iter(frames),
                                 ent_dec={1: SimpleNamespace(index={p: i for i, p in enumerate(props)}),
                                          2: SimpleNamespace(index={'m_state': 0})})
        self.assertEqual([r[-1] for r in physical.timed_samples(replay)], [0, 2047, 0])
        frames[2][1][2][0, None] = 1
        with self.assertRaisesRegex(ValueError, 'interrupted'):
            physical.timed_samples(replay)
        replay.header['version'] = 1
        with self.assertRaisesRegex(ValueError, 'v2'):
            physical.timed_samples(replay)


class PairTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.top = Path(tmp.name)
        self.cmd = self.top / 'test.cmd.tsv'
        self.state = self.top / 'test.state.tsv'
        prefix = 'surf_test\t' + '0' * 64
        self.commands = (f'surf-cmd-v1\t{prefix}\t0.015\t800\t150\t5\t4\t75\t260\t3500\n'
                         '1\t0\t184.123\t21.5\t-30.25\t0\t1\t0\t1\n'
                         '2\t0\t-1.7\t0\t0\t0\t0\t0\t0\n')
        self.states = f'surf-state-v1\t{prefix}\n' + ''.join(f'{i}\t0\t0\t0\t0\t0\t0\t0\t0\n' for i in range(3))
        self.state.write_bytes(self.states.encode())
        self.cmd.write_bytes(self.commands.encode())

    def test_precision_controls(self):
        name, _, cap, moves, truth = momchain.pair(self.cmd, self.state)
        self.assertEqual((name, cap), ('surf_test', 3500))
        cases = momchain.pair_cases(moves, truth[0], True)
        r = {k: list(map(float, v.splitlines()[0].split())) for k, v in cases.items()}
        self.assertEqual(r['wire'][13:17], [21, -30, 0, 5])
        self.assertEqual(r['axes'][13:17], [21.5, -30.25, 0, 5])
        self.assertEqual(r['wire'][-1], r['axes'][-1])
        self.assertEqual(r['exact'][-1], r['view'][-1])
        self.assertNotEqual(r['wire'][-1], r['exact'][-1])
        self.assertEqual(r['delay'][13:], [0] * 6)
        self.assertEqual(r['poison'], r['exact'])
        self.assertNotEqual(cases['poison'], cases['exact'])
        self.assertEqual(cases['repeat'], cases['exact'])

    def test_reject_bad_pair(self):
        text = self.commands
        for bad in [text.rstrip(), text.replace('\n', '\r\n'), text.replace('0.015', '0.01'),
                    text.replace('184.123', 'nan'), text.replace('21.5', '1e310'), text.replace('21.5', '35000'),
                    text.replace('\n2\t', '\n1\t'), text.replace('surf_test', '../test'),
                    text.replace('0' * 64, '1' * 64), text[:-2] + '2\n']:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                self.cmd.write_bytes(bad.encode())
                momchain.pair(self.cmd, self.state)
        self.cmd.write_bytes(text.encode())
        self.state.write_bytes(self.states.split('2\t')[0].encode())
        with self.assertRaisesRegex(ValueError, 'unpaired'):
            momchain.pair(self.cmd, self.state)

    def test_results_require_controls_and_map_match(self):
        server = self.top / 'stock'
        server.touch()
        for file in (*momchain.momsurf.FILES, 'ftesurf/maps/surf_test.bsp'):
            target = self.top / file
            target.parent.mkdir(parents=True, exist_ok=True)
            target.touch()
        args = SimpleNamespace(install=self.top, server=server, out=self.top / 'new', probe=server,
                               mtv=None, commands=self.cmd, states=self.state, start=None)
        with self.assertRaisesRegex(ValueError, 'map content'):
            momchain.run(args)
        for path in (self.cmd, self.state):
            path.write_bytes(path.read_bytes().replace(b'0' * 64, momchain.momsurf.digest(server).encode()))
        for key in ('wire', 'poison', 'repeat'):
            args.out = self.top / key
            stock = dict(wire={}, delay={})
            probe = dict(stock, axes={}, view={}, exact={}, repeat={}, poison={})
            probe[key] = {1: 'different'}
            with patch.object(momchain, 'simulate', side_effect=[stock, probe]), self.assertRaises(ValueError):
                momchain.run(args)
            self.assertFalse((args.out / 'summary.json').exists())

    def test_grade_every_row(self):
        reference = [(0,) * 8] * 3
        out = {i: dict(o=(x, 4, 0), v=(0, 0, 2), ground=0, ducked=1, contact=0)
               for i, x in enumerate((3, 0), 1)}
        report = momchain.compare(self.top, 'wire', out, reference)
        self.assertEqual(report, dict(ticks=2, endpoint=4, peak_position=5, peak_velocity=2, ground=0, duck=2))
        out[1]['v'] = (math.nan, 0, 0)
        with self.assertRaises(ValueError):
            momchain.compare(self.top, 'invalid', out, reference)


if __name__ == '__main__':
    unittest.main()
