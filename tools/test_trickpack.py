"""P2600: synthetic catalogue tests. No maps, accounts or network required."""
import unittest

import trickpack


def hit(i, gate, flag=0):
    return dict(order=i, trigger_id=gate, passthrough=flag)


def record(i, seq):
    return dict(id=i, map_id=9, slug=f'test-{i}', active=True, ranked=True, name='Example',
                tier=3, subtier=2, max_prestrafe=None, author='Anon', sequence=seq)


class PackTests(unittest.TestCase):
    def setUp(self):
        self.brushes = {'Start': [2], 'Gap': [17]}
        self.triggers = [dict(map_id=9, id=i, name=name, passthrough=int(i == 41))
                         for i, name in enumerate(['Start', 'Gap', 'Removed'], 40)]

    def pack(self, *routes):
        return trickpack.pack(9, self.brushes, self.triggers, routes)

    def test_ordinal_not_array_index(self):
        path, flags = trickpack.route([hit(1, 57), hit(1, 11, 1), hit(0, 11), hit(2, 57),
                                       hit(3, 57, 2), hit(3, 11)], {11: 685, 57: 4})
        self.assertEqual(path, '685004004685')
        self.assertEqual(flags, '_016851_030042')

    def test_reject_ambiguous(self):
        for seq in ([hit(0, 1), hit(2, 1)], [hit(0, 1), hit(1, 1), hit(1, 1)],
                    [hit(0, 1), hit(1, 1), hit(1, 1, 1), hit(1, 1, 2)],
                    [hit(0, 1), hit(1, 1), hit(1, 1, 3)]):
            with self.assertRaises(ValueError):
                trickpack.route(seq, {1: 1})

    def test_pins_are_deterministic_and_text_is_not_script(self):
        seq = [hit(0, 40), hit(1, 41)]
        a, b = record(74, seq), record(71, seq)
        a.update(max_prestrafe=0, name='line\n";echo hi', author='^2a/b')
        payload, skipped = self.pack(a, b, record(75, seq + [hit(2, 42)]), dict(b, id=76, ranked=False))
        self.assertEqual(payload, self.pack(b, a)[0])
        self.assertEqual([x[0] for x in skipped], [75])
        self.assertEqual(payload.decode().splitlines()[1:], [
            '2 0 Start', '17 1 Gap', '71 3 2 -1 test-71 Example Anon 001002 -',
            '74 3 2 0 test-74 line_echo_hi 2a_b 001002 -', 'END'])
        self.brushes['Gap'].append(18)
        with self.assertRaisesRegex(ValueError, 'ambiguous'):
            self.pack(a)


if __name__ == '__main__':
    unittest.main()
