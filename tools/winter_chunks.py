#!/usr/bin/env python3
"""P2293: give surf_colin_blaster_69000's winter snow meshes PVS chunks.

Each -lit.iqm is one model over the whole map, so the engine cannot cull the stages you cannot see, and Source's sky
(a hole) shows them all. This writes <map>-<group>-lit2.iqm: the same bytes but each vertex's texcoord u gains its
polygon's chunk (a --cell grid cell of the polygon's centre) as a whole number -- u is the roof mask's 0..1 coordinate;
the engine passes colour alpha to the shader as 1 -- and gfx/winter/<map>-chunks.txt with every chunk's tight box (.txt: the release ships gfx/winter/*.txt).
cl_winter.qc asks the PVS about those boxes and ftesurf_snowcover_v4.glsl drops the chunks it cannot see.

winter_chunks.py --gamedir WOS/ftesurf [--map surf_colin_blaster_69000] [--cell 4096]
"""
import argparse, struct, sys
from pathlib import Path

import numpy as np

MAP = 'surf_colin_blaster_69000'


def chunk(src, cell):
    d = bytearray(src)
    if d[:16] != b'INTERQUAKEMODEL\0':
        raise ValueError('not an IQM')
    h = struct.unpack_from('<27I', d, 16)
    nva, nvert, ova, ntri, otri = h[7], h[8], h[9], h[10], h[11]
    vas = [struct.unpack_from('<5I', d, ova + 20 * i) for i in range(nva)]
    pos = [v for v in vas if v[0] == 0 and v[2] == 7 and v[3] == 3]
    tc = [v for v in vas if v[0] == 1 and v[2] == 7 and v[3] == 2]
    if len(pos) != 1 or len(tc) != 1:
        raise ValueError('expected float3 positions and float2 texcoords')
    P = np.frombuffer(bytes(d), dtype='<f4', count=nvert * 3, offset=pos[0][4]).reshape(-1, 3)
    T = np.frombuffer(bytes(d), dtype='<u4', count=ntri * 3, offset=otri).reshape(-1, 3)
    # Polygons: triangles joined by shared vertices (winter_theme.py gives every polygon and skirt its own).
    parent = np.arange(nvert)
    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a
    for a, b, c in T:
        ra, rb, rc = find(a), find(b), find(c)
        parent[rb] = ra
        parent[find(rc)] = ra
    root = np.array([find(v) for v in range(nvert)])
    groups = {}
    for t in T:
        groups.setdefault(root[t[0]], []).append(t)
    cells, ids = {}, np.zeros(nvert, dtype=np.int64)
    for r, tris in groups.items():
        verts = np.unique(np.array(tris).ravel())
        key = tuple(np.floor(P[verts].mean(axis=0) / cell).astype(int))
        cid = cells.setdefault(key, len(cells))
        ids[verts] = cid
    if len(cells) > 256:
        raise ValueError(f'{len(cells)} chunks: more than cl_winter.qc WI_CHUNKS (raise --cell)')
    boxes = []
    for cid in range(len(cells)):
        V = P[ids == cid]
        used = np.isin(np.arange(nvert)[ids == cid], T.ravel())
        V = V[used] if used.any() else V
        boxes.append((V.min(axis=0) - 8, V.max(axis=0) + 8))
    U = np.frombuffer(bytes(d), dtype='<f4', count=nvert * 2, offset=tc[0][4]).reshape(-1, 2).copy()
    if U[:, 0].min() < 0 or U[:, 0].max() >= 1:
        raise ValueError('texcoord u outside [0, 1): no room for the chunk')
    U[:, 0] += ids
    d[tc[0][4]:tc[0][4] + nvert * 8] = U.astype('<f4').tobytes()
    return bytes(d), boxes


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--gamedir', type=Path, required=True)
    ap.add_argument('--map', default=MAP)
    ap.add_argument('--cell', type=float, default=4096)
    a = ap.parse_args()
    lines = [f'chunks 1 {a.map}']
    for group in ('caps', 'grass'):
        src = a.gamedir / 'models/gibs/winterweather' / f'{a.map}-{group}-lit.iqm'
        out = src.with_name(f'{a.map}-{group}-lit2.iqm')
        data, boxes = chunk(src.read_bytes(), a.cell)
        out.write_bytes(data)
        lines.append(f'group {group} models/gibs/winterweather/{out.name} {len(boxes)}')
        for i, (mn, mx) in enumerate(boxes):
            lines.append('c %d %.0f %.0f %.0f %.0f %.0f %.0f' % (i, *mn, *mx))
        print(f'{group}: {len(boxes)} chunks -> {out}', file=sys.stderr)
    (a.gamedir / 'gfx/winter' / f'{a.map}-chunks.txt').write_text('\n'.join(lines) + '\n', encoding='ascii')


if __name__ == '__main__':
    main()
