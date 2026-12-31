"""Verify both generated snow grids, no holes/T-junctions at mixed-LOD seams."""
import collections
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class PatchGrid(unittest.TestCase):
    def test_shipped_meshes(self):
        for suffix, triangles in [('', 32258), ('_far', 8444)]:
            with self.subTest(suffix=suffix), tempfile.TemporaryDirectory() as td:
                name = 'snowpatch2' + suffix + '.iqm'
                blob = (ROOT / 'ftesurf/models/gibs/winterweather' / name).read_bytes()
                path = Path(td) / name
                subprocess.run([sys.executable, str(ROOT / 'tools/snowpatch.py'), '--grid', '128',
                                '--out', str(path)] + (['--far'] if suffix else []), check=True)
                self.assertEqual(blob, path.read_bytes())
                h = struct.unpack_from('<27I', blob, 16)
                self.assertEqual(h[10], triangles)
                fmt, _, _, _, uv = struct.unpack_from('<5I', blob, h[9] + 20)
                self.assertEqual(fmt, 1)
                pts = [tuple(round(v * 127) for v in struct.unpack_from('<2f', blob, uv + 8*i))
                       for i in range(h[8] - 2)]  # final two bound points are never indexed
                self.assertEqual(len(set(pts)), len(pts))
                area = 0
                edges = collections.Counter()
                for i in range(h[10]):
                    a, b, c = (pts[k] for k in struct.unpack_from('<3I', blob, h[11] + 12*i))
                    cross = (b[0]-a[0])*(c[1]-a[1]) - (b[1]-a[1])*(c[0]-a[0])
                    self.assertGreater(cross, 0)
                    area += cross
                    edges.update([(a,b), (b,c), (c,a)])
                self.assertEqual(area, 2 * 127**2)
                self.assertEqual(max(edges.values()), 1)
                border = {(a,b) for a,b in edges if (b,a) not in edges}
                self.assertEqual(len(border), 4*127)
                for a,b in border:
                    self.assertEqual(abs(a[0]-b[0]) + abs(a[1]-b[1]), 1)
                    self.assertTrue(any(x == y and x in (0,127) for x,y in zip(a,b)))


if __name__ == '__main__':
    unittest.main()
