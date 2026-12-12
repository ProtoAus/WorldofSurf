#!/usr/bin/env python3
"""P2287: write ftesurf/models/gibs/winterweather/snowpatch.iqm, the deformable snow's grid.
P2293: snowpatch2.iqm = --grid 128 --out ftesurf/models/gibs/winterweather/snowpatch2.iqm (XMAS_PN in cl_xmas.qc);
snowpatch.iqm (64) stays for older csprogs.

Under models/gibs/: the engine default sv_prop_hull_exclude skips convex hulls there (P1309).

A GRID x GRID vertex sheet. Texcoords run 0..1; glsl/ftesurf_snowpatch.glsl places each vertex at
the patch's corner + (u * width, v * depth) and lifts it by the patch's press/floor texture
(cl_xmas.qc), so one mesh serves every patch. Positions span 0..1024 on x/y, plus two unindexed
vertices at z -64 and +64, only so the engine's bounds (taken from the positions) cover what the shader
draws for a patch up to 1024 units wide; nothing reads the positions otherwise. Same layout and
16-bit index rule as tools/snowflakes.py. Deterministic: same bytes every run.
"""
import argparse
import struct
from pathlib import Path

IQM_POSITION, IQM_TEXCOORD, IQM_FLOAT = 0, 1, 7


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--grid", type=int, default=64)   # = XMAS_PN in cl_xmas.qc (one vertex a texel)
    ap.add_argument("--out", default=str(Path(__file__).resolve().parent.parent / "ftesurf/models/gibs/winterweather/snowpatch.iqm"))
    a = ap.parse_args()
    g = a.grid
    pos = bytearray(); tc = bytearray(); tri = bytearray()
    for j in range(g):
        for i in range(g):
            u, v = i / (g - 1), j / (g - 1)
            pos += struct.pack("<3f", u * 1024.0, v * 1024.0, 0.0)
            tc += struct.pack("<2f", u, v)
    for p in ((0.0, 0.0, -64.0), (1024.0, 1024.0, 64.0)):   # bounds only, no triangle uses them
        pos += struct.pack("<3f", *p)
        tc += struct.pack("<2f", 0.0, 0.0)
    nv = g * g + 2
    ntri = 0
    for j in range(g - 1):
        for i in range(g - 1):
            a0 = j * g + i
            b0, c0, d0 = a0 + 1, a0 + g, a0 + g + 1
            tri += struct.pack("<3I", a0, b0, d0) + struct.pack("<3I", a0, d0, c0)
            ntri += 2
    assert nv <= 65536

    text = b"\0"
    name = len(text); text += b"snowpatch\0"
    mat = len(text); text += b"ftesurf_snowpatch\0"
    while len(text) % 4:
        text += b"\0"
    hdr_size = 16 + 27 * 4
    ofs_text = hdr_size
    ofs_meshes = ofs_text + len(text)
    ofs_va = ofs_meshes + 24
    ofs_pos = ofs_va + 2 * 20
    ofs_tc = ofs_pos + len(pos)
    ofs_tri = ofs_tc + len(tc)
    size = ofs_tri + len(tri)
    meshes = struct.pack("<6I", name, mat, 0, nv, 0, ntri)
    va = struct.pack("<5I", IQM_POSITION, 0, IQM_FLOAT, 3, ofs_pos) + struct.pack("<5I", IQM_TEXCOORD, 0, IQM_FLOAT, 2, ofs_tc)
    hdr = b"INTERQUAKEMODEL\0" + struct.pack("<27I",
        2, size, 0,
        len(text), ofs_text,
        1, ofs_meshes,
        2, nv, ofs_va,
        ntri, ofs_tri, 0,
        0, 0, 0, 0, 0, 0,
        0, 0, 0, 0,
        0, 0, 0, 0)
    data = hdr + text + meshes + va + bytes(pos) + bytes(tc) + bytes(tri)
    assert len(data) == size
    out = Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(data)
    print("wrote %s: %dx%d grid, %d triangles, %d bytes" % (out, g, g, ntri, size))


if __name__ == "__main__":
    main()
