#!/usr/bin/env python3
"""Build the original P1304 low-poly Santa hat (no third-party mesh or runtime work)."""
import argparse
import math
from pathlib import Path

from holiday_assets import iqm


def mesh():
    vertices, triangles = [], []

    def face(a, b, c, white=False):
        ab, ac = [b[i] - a[i] for i in range(3)], [c[i] - a[i] for i in range(3)]
        n = (ab[1]*ac[2]-ab[2]*ac[1], ab[2]*ac[0]-ab[0]*ac[2], ab[0]*ac[1]-ab[1]*ac[0])
        length = math.sqrt(sum(x*x for x in n))
        if not math.isfinite(length) or length < 1e-8:
            raise ValueError('degenerate/nonfinite hat face')
        n = tuple(x / length for x in n)
        start = len(vertices)
        vertices.extend((tuple(p), (0.75 if white else 0.25, 0.5), n) for p in (a, b, c))
        # P2287: outward normal from a,b,c, but the engine's front face is clockwise (P1319 reversed the
        # imported props the same way); a,b,c order drew the hat inside out.
        triangles.append((start, start + 2, start + 1))

    def tube(rings, sides, white=False, top=True):
        points = [[(x + r*math.cos(i*math.tau/sides), r*math.sin(i*math.tau/sides), z)
                   for i in range(sides)] for x, z, r in rings]
        for lower, upper in zip(points, points[1:]):
            for i in range(sides):
                j = (i + 1) % sides
                face(lower[i], lower[j], upper[j], white)
                face(lower[i], upper[j], upper[i], white)
        for i in range(sides):
            j = (i + 1) % sides
            face((rings[0][0], 0, rings[0][1]), points[0][j], points[0][i], white)
            if top:
                face((rings[-1][0], 0, rings[-1][1]), points[-1][i], points[-1][j], white)

    def sweep(rings, sides, base):
        # P2636: each ring square to the path (x, z) through its centre, so the bent tip is a round tube. The old
        # cone kept its rings level: where it turned sideways it folded flat and its faces crossed at the top (34
        # crossings at z 17.3-17.8) and through the brim (z 4.8-5.0), a crease that crawled. Starts on `base`.
        points = [base]
        for k in range(1, len(rings)):
            x, z, r = rings[k]
            px, pz = rings[k - 1][:2]
            nx, nz = rings[min(k + 1, len(rings) - 1)][:2]
            tx, tz = nx - px, nz - pz
            ln = math.hypot(tx, tz)
            tx, tz = tx / ln, tz / ln
            points.append([(x + r*math.cos(i*math.tau/sides)*tz, r*math.sin(i*math.tau/sides),
                            z - r*math.cos(i*math.tau/sides)*tx) for i in range(sides)])
        for lower, upper in zip(points, points[1:]):
            for i in range(sides):
                j = (i + 1) % sides
                face(lower[i], lower[j], upper[j])
                face(lower[i], upper[j], upper[i])
        x, z = rings[-1][:2]
        for i in range(sides):
            face((x, 0, z), points[-1][i], points[-1][(i + 1) % sides])

    # the brim, open at the top: the cone goes on from its top ring, so nothing inside it shows through a faded hat
    brim = [(0, 0, 10), (0, 2, 10.6), (0, 4, 10.6), (0, 5, 9.4)]
    tube(brim, 12, True, top=False)
    x, z, r = brim[-1]
    sweep([brim[-1], (0.4, 9, 8.1), (1.6, 13, 5.6), (3.8, 15.6, 3.6), (7, 16.2, 2.3), (10.2, 15.5, 1.4),
           (12.2, 14.75, 0.75)], 12, [(x + r*math.cos(i*math.tau/12), r*math.sin(i*math.tau/12), z) for i in range(12)])
    tube([(14, 14 - math.sqrt(4.5), math.sqrt(4.5)), (14, 14, 3),
          (14, 14 + math.sqrt(4.5), math.sqrt(4.5))], 8, True)
    assert len(triangles) <= 300
    return vertices, triangles


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out', type=Path, default=Path(__file__).resolve().parents[1] / 'ftesurf/models/christmas')
    out = ap.parse_args().out
    out.mkdir(parents=True, exist_ok=True)
    v, t = mesh()
    data = iqm('santa', v, t, 'models/christmas/santa')
    (out / 'santa.iqm').write_bytes(data)
    from PIL import Image
    palette = Image.new('RGB', (8, 4), (210, 24, 34))
    palette.paste((248, 248, 244), (4, 0, 8, 4))
    palette.save(out / 'santa.png')
    print(f'Santa: {len(v)} vertices, {len(t)} triangles, {len(data)} IQM bytes; original mesh')


if __name__ == '__main__':
    main()
