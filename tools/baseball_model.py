#!/usr/bin/env python3
"""Build the P2537 baseball: an original UV sphere IQM and its seam texture (no third-party mesh or image).

python3 tools/baseball_model.py [--out DIR]   (writes baseball.iqm and baseball.png)

The sphere's radius is the drawn ball's (cl_battle.qc Battle_DrawBall: 2.6 x 1.2), the seam the same closed
figure-eight (Battle_SeamDir) with stitches across it, mapped equirectangular.
"""
import argparse
import math
from pathlib import Path

from holiday_assets import iqm

RADIUS = 2.6 * 1.2
LAT, LON = 12, 24
TEX_W, TEX_H = 256, 128
CREAM, RED = (255, 248, 232), (214, 30, 20)


def seam(t):
    x = 0.75 * math.cos(t) + 0.25 * math.cos(3 * t)
    y = 0.75 * math.sin(t) - 0.25 * math.sin(3 * t)
    z = 0.866 * math.sin(2 * t)
    n = math.sqrt(x * x + y * y + z * z)
    return (x / n, y / n, z / n)


def mesh():
    vertices, triangles = [], []
    for i in range(LAT + 1):
        la = -math.pi / 2 + math.pi * i / LAT
        for j in range(LON + 1):
            lo = 2 * math.pi * j / LON
            n = (math.cos(la) * math.cos(lo), math.cos(la) * math.sin(lo), math.sin(la))
            vertices.append((tuple(RADIUS * c for c in n), (j / LON, 1 - i / LAT), n))
    for i in range(LAT):
        for j in range(LON):
            a, b = i * (LON + 1) + j, i * (LON + 1) + j + 1
            c, d = b + LON + 1, a + LON + 1
            # FTE's IQM front faces are clockwise (holiday_assets.py); a, b, c, d run counter-clockwise outside
            if i > 0:
                triangles.append((a, c, b))
            if i < LAT - 1:
                triangles.append((a, d, c))
    return vertices, triangles


def texture():
    from PIL import Image
    samples = [seam(k * 2 * math.pi / 720) for k in range(720)]
    img = Image.new('RGB', (TEX_W, TEX_H))
    px = img.load()
    for y in range(TEX_H):
        la = math.pi / 2 - (y + 0.5) * math.pi / TEX_H
        for x in range(TEX_W):
            lo = (x + 0.5) * 2 * math.pi / TEX_W
            d = (math.cos(la) * math.cos(lo), math.cos(la) * math.sin(lo), math.sin(la))
            best, bk = -2, 0
            for k, s in enumerate(samples):
                dot = d[0] * s[0] + d[1] * s[1] + d[2] * s[2]
                if dot > best:
                    best, bk = dot, k
            ang = math.acos(max(-1, min(1, best)))
            ink = 1 if ang < 0.035 else 0                                       # the seam line
            if not ink and ang < 0.12 and (bk % 12) < 3:                        # a stitch across it
                ink = 1
            px[x, y] = RED if ink else CREAM
    return img


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out', type=Path, default=Path(__file__).resolve().parents[1] / 'ftesurf/models/ftesurf')
    out = ap.parse_args().out
    out.mkdir(parents=True, exist_ok=True)
    v, t = mesh()
    data = iqm('baseball', v, t, 'models/ftesurf/baseball')
    (out / 'baseball.iqm').write_bytes(data)
    texture().save(out / 'baseball.png')
    print(f'baseball: {len(v)} vertices, {len(t)} triangles, {len(data)} IQM bytes')


if __name__ == '__main__':
    main()
