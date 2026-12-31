#!/usr/bin/env python3
"""Build the P2705 tutorial ball and its velocity arrow (cl_ballplayer.qc): original meshes, no third-party files.

python3 tools/ball_model.py [--out DIR]   (writes ball.iqm, ball.png, ball_arrow.iqm, ball_arrow_tail.iqm, ball_arrow.png)

ball: radius 1, centre at the origin. ball_arrow: length 1 along +X, tail at the origin. Both are drawn fullbright and
scaled by the game; the shade is painted by how far a face looks up (texture v = (1 - normal z) / 2), so the light
stays overhead however the arrow turns about its own +Z.

The game draws the arrow with no depth test (over its own ball and a ramp it points into), so its two convex parts must
come in painting order: ball_arrow has the head last, for a view from the tip's side; ball_arrow_tail the shaft last.
"""
import argparse
import math
from pathlib import Path

from holiday_assets import iqm

LAT, LON = 24, 48
SEG, SHAFT, HEAD, NECK = 24, 0.05, 0.13, 0.68      # arrow: sides, shaft and head radius, where the head starts
BLUE = ((158, 216, 255), (98, 182, 246), (40, 98, 160))      # top, middle, bottom
RED = ((255, 92, 78), (236, 28, 28), (138, 8, 14))


def vert(p, n):
    return (p, (0.5, (1 - n[2]) / 2), n)


def ball():
    vertices, triangles = [], []
    for i in range(LAT + 1):
        la = -math.pi / 2 + math.pi * i / LAT
        for j in range(LON + 1):
            lo = 2 * math.pi * j / LON
            n = (math.cos(la) * math.cos(lo), math.cos(la) * math.sin(lo), math.sin(la))
            vertices.append(vert(n, n))
    for i in range(LAT):
        for j in range(LON):
            a, b = i * (LON + 1) + j, i * (LON + 1) + j + 1
            c, d = b + LON + 1, a + LON + 1
            if i > 0:
                triangles.append((a, c, b))        # clockwise from outside: FTE's IQM front (baseball_model.py)
            if i < LAT - 1:
                triangles.append((a, d, c))
    return vertices, triangles


def arrow(head_last):
    vertices, triangles = [], []

    def ring(x, r, normal):
        base = len(vertices)
        for j in range(SEG + 1):
            t = 2 * math.pi * j / SEG
            c, s = math.sin(t), math.cos(t)
            vertices.append(vert((x, r * c, r * s), normal(c, s)))
        return base

    def side(back, front):
        for j in range(SEG):
            a, b, c, d = back + j, back + j + 1, front + j + 1, front + j
            triangles.extend([(a, b, c), (a, c, d)])

    def disc(x, r):         # faces the tail
        base = ring(x, r, lambda c, s: (-1, 0, 0))
        vertices.append(vert((x, 0, 0), (-1, 0, 0)))
        for j in range(SEG):
            triangles.append((base + j + 1, base + j, len(vertices) - 1))

    slope = math.atan2(HEAD, 1 - NECK)
    cone = lambda c, s: (math.sin(slope), math.cos(slope) * c, math.cos(slope) * s)

    def shaft():
        side(ring(0, SHAFT, lambda c, s: (0, c, s)), ring(NECK, SHAFT, lambda c, s: (0, c, s)))
        disc(0, SHAFT)

    def head():
        side(ring(NECK, HEAD, cone), ring(1, 0, cone))
        disc(NECK, HEAD)

    for part in (shaft, head) if head_last else (head, shaft):
        part()
    return vertices, triangles


def check(name, vertices, triangles):
    """Every face clockwise from outside: its geometric normal must oppose its vertices' normals."""
    for t in triangles:
        p = [vertices[i][0] for i in t]
        u = [p[1][k] - p[0][k] for k in range(3)]
        v = [p[2][k] - p[0][k] for k in range(3)]
        g = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
        n = [sum(vertices[i][2][k] for i in t) for k in range(3)]
        if sum(x * x for x in g) > 1e-12 and sum(g[k] * n[k] for k in range(3)) >= 0:
            raise ValueError(f'{name}: face {t} is inside out')


def shade(stops):
    from PIL import Image
    img = Image.new('RGB', (4, 64))
    for y in range(64):
        t = (y + 0.5) / 32
        lo, hi, f = (stops[0], stops[1], t) if t < 1 else (stops[1], stops[2], t - 1)
        for x in range(4):
            img.putpixel((x, y), tuple(round(lo[k] + (hi[k] - lo[k]) * f) for k in range(3)))
    return img


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--out', type=Path, default=Path(__file__).resolve().parents[1] / 'ftesurf/models/ftesurf')
    out = ap.parse_args().out
    out.mkdir(parents=True, exist_ok=True)
    for name, (v, t), skin in (('ball', ball(), 'ball'), ('ball_arrow', arrow(True), 'ball_arrow'),
                               ('ball_arrow_tail', arrow(False), 'ball_arrow')):
        check(name, v, t)
        data = iqm(name, v, t, 'models/ftesurf/' + skin)
        (out / f'{name}.iqm').write_bytes(data)
        print(f'{name}: {len(v)} vertices, {len(t)} triangles, {len(data)} IQM bytes')
    shade(BLUE).save(out / 'ball.png')
    shade(RED).save(out / 'ball_arrow.png')


if __name__ == '__main__':
    main()
