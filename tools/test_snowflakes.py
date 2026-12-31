#!/usr/bin/env python3
"""Offline checks for the flake IQM and density contract, not a renderer test."""
from math import ceil, floor
from pathlib import Path
import re
from struct import unpack_from
import unittest

ROOT = Path(__file__).resolve().parents[1]
QC = (ROOT / 'src/client/cl_snow.qc').read_text()


def first_mesh(name, groups):
    data = (ROOT / 'ftesurf/models/christmas' / name).read_bytes()
    h = unpack_from('<27I', data, 16)
    assert data[:16] == b'INTERQUAKEMODEL\0' and h[:2] == (2, len(data))
    assert (h[5], h[7], h[8], h[10]) == (groups, 2, 48000 * groups, 16000 * groups)
    _, mat, *counts = unpack_from('<6I', data, h[6])
    assert counts == [0, 48000, 0, 16000]
    assert data[h[4] + mat:].startswith(b'ftesurf_snow\0')
    va = unpack_from('<10I', data, h[9])
    assert va[:4] == (0, 0, 7, 3) and va[5:9] == (1, 0, 7, 2)
    return (data[va[4]:va[4] + 48000 * 12], data[va[9]:va[9] + 48000 * 8],
            data[h[11]:h[11] + 16000 * 12])


class Snowflakes(unittest.TestCase):
    def test_quarter_is_first_mesh_including_seed_order(self):
        self.assertEqual(first_mesh('flakes16.iqm', 1), first_mesh('flakes.iqm', 4))

    def test_gl_programs_recognise_the_same_groups(self):
        for name in ('ftesurf_snow', 'ftesurf_snow2'):
            text = (ROOT / f'ftesurf/glsl/{name}.glsl').read_text()
            self.assertTrue(any(line.startswith('// FTESURF_SNOW_TIERS:')
                                for line in text.splitlines()[:32]))
            self.assertIn('float group = floor(e_glowmod.x) - 2.0;', text)
            self.assertIn('step(rnd.z, group >= 0.0 ? cvar_r_snow_density * 4.0 - group : cvar_r_snow_density)', text)

    def test_layers_and_expected_density_at_slider_and_tier_edges(self):
        frame = QC.split('void() Snow_Frame =', 1)[1].split('void() Snow_Info =', 1)[0]
        self.assertLess(frame.index('snow_active = FALSE;'), frame.index('density <= 0'))
        self.assertLess(frame.index('cvar("r_snow_alpha") <= 0'), frame.index('Snow_Load();'))
        self.assertLess(frame.index('addentity(snow_ent);'), frame.index('snow_active = TRUE;'))
        self.assertIn('snow_groups = ceil(density * 4);', frame)
        self.assertNotIn('cvar_set("r_snow_density"', frame)
        # Read the three packed shifts and the second layer offset from the submission site.
        shifts = [tuple(map(float, v.split())) for v in re.findall("'([0-9. ]+)'", frame.split('snow_ent.glowmod =', 1)[1])]
        first, full, second, third, offset = shifts
        self.assertEqual(full, (0, 0, 0))
        self.assertEqual(offset, (0.37, 0.61, 0.13))
        seeds = set()
        for layer in (0, 1):
            ids = []
            for base in (first, second, third):
                glow = tuple(a + b * layer for a, b in zip(base, offset))
                ids.append(floor(glow[0]) - 2)
                seeds.add(tuple(v % 1 for v in glow))
            self.assertEqual(ids, [0, 1, 2])
            for density in [i / 20 for i in range(1, 16)] + [0.0001, 0.2501, 0.5001]:
                groups = ids[:ceil(density * 4)]
                kept = sum(min(1, 4 * density - g) * 16000 for g in groups)
                self.assertAlmostEqual(kept, 64000 * density)
                self.assertLess(len(groups) * 16000, 64000)
        self.assertEqual(len(seeds), 6)


if __name__ == '__main__':
    unittest.main()
