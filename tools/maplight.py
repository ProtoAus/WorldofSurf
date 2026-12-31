#!/usr/bin/env python3
"""maplight.py -- how bright each Source map's baked light is (Patch 2882).

Writes ftesurf/scripts/maplight.txt, which the map list shows as "light 57". A map's number is the level its lit
surfaces (those over 2) stay under for half of their area, as a white wall would show it on screen, 0 to 255; the
second number is where the brightest tenth starts. The engine's light_here works the same out for the map you are on.

    python3 tools/maplight.py MAPDIR... [--out ftesurf/scripts/maplight.txt] [--jobs 4] [--print]

Reads only the lumps it needs. Lines of maps that MAPDIR lacks are kept. Left out: maps with no baked light at all, and
GoldSrc maps, whose light has another scale. HDR light comes first, as in the game.
"""
import argparse
import lzma
import os
import struct
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np

FACE = np.dtype([("plane", "<u2"), ("side", "u1"), ("node", "u1"), ("edge", "<i4"), ("edges", "<i2"), ("ti", "<i2"),
                 ("disp", "<i2"), ("fog", "<i2"), ("style", "4u1"), ("ofs", "<i4"), ("area", "<f4"),
                 ("mins", "<2i4"), ("size", "<2i4"), ("rest", "V12")])
# Strata's version 25 maps: the same with 32-bit fields.
WIDE = np.dtype([("plane", "<u4"), ("side", "u1"), ("node", "u1"), ("pad", "V2"), ("edge", "<i4"), ("edges", "<i4"),
                 ("ti", "<i4"), ("disp", "<i4"), ("fog", "<i4"), ("style", "4u1"), ("ofs", "<i4"), ("area", "<f4"),
                 ("mins", "<2i4"), ("size", "<2i4"), ("rest", "V16")])
TEXINFO = np.dtype([("vecs", "V64"), ("flags", "<i4"), ("data", "<i4")])
HIDDEN = 0x2 | 0x4 | 0x80 | 0x400               # sky, sky, nodraw, no lightmap


def lump(fh, head, i):
    ofs, size, ver, _ = head[i]
    fh.seek(ofs)
    d = fh.read(size)
    if d[:4] == b"LZMA":
        full, packed = struct.unpack_from("<II", d, 4)
        d = lzma.LZMADecompressor(lzma.FORMAT_ALONE).decompress(d[12:17] + struct.pack("<Q", full) + d[17:17 + packed])
    return d, ver


def level(lin):
    """Linear light to the sRGB level the game draws a white wall with."""
    return np.where(lin <= 0.0031308, lin * 12.92, 1.055 * np.maximum(lin, 1e-9) ** (1 / 2.4) - 0.055)


def table():
    """level() of every exponent and channel value, weighted for the three channels, as mod_vbsp.c tabulates it."""
    exp = np.arange(256, dtype="u1").view("i1").astype("f8")
    lin = np.minimum(np.exp2(np.minimum(exp, 60))[:, None] * np.arange(256) / 255, 1e4)
    return [(level(lin) * w).astype("f4").ravel() for w in (0.2126, 0.7152, 0.0722)]


TABLE = table()


def measure(path):
    with open(path, "rb") as fh:
        raw = fh.read(8 + 64 * 16)
        if raw[:4] != b"VBSP" or len(raw) < 8 + 64 * 16:
            return None
        head = [struct.unpack_from("<4I", raw, 8 + 16 * i) for i in range(64)]
        hdr = head[53][1] > 0
        light = lump(fh, head, 53 if hdr else 8)[0]
        faces, ver = lump(fh, head, 58 if hdr and head[58][1] else 7)
        flags = np.frombuffer(lump(fh, head, 6)[0], TEXINFO)["flags"]
        models = lump(fh, head, 14)[0]
    kind = WIDE if ver >= 2 else FACE
    if not light or len(faces) % kind.itemsize:
        return None
    face = np.frombuffer(faces, kind)
    first, count = struct.unpack_from("<2i", models, 40)        # the world, without doors and the like
    face = face[first:first + count]
    face = face[(face["ti"] >= 0) & (face["ti"] < len(flags))]
    face = face[(face["ofs"] >= 0) & (face["style"][:, 0] == 0) & ((flags[face["ti"]] & HIDDEN) == 0)]
    n = (face["size"].astype("i8") + 1).prod(axis=1)
    ok = ((face["size"] >= 0) & (face["size"] < 4096)).all(axis=1) & (face["ofs"] + 4 * n <= len(light)) & (face["ofs"] % 4 == 0)
    face, n = face[ok], n[ok]
    if not len(face):
        return None
    px = np.frombuffer(light, "<u4", len(light) // 4)
    row = (px >> 24) << 8
    lum = sum(TABLE[c].take(row | ((px >> (8 * c)) & 255)) for c in range(3))
    sums = np.concatenate([[0.0], np.cumsum(lum, dtype="f8")])
    at = face["ofs"].astype("i8") // 4
    mean = (sums[at + n] - sums[at]) / n
    lit = mean > 2 / 255                        # what nobody can see (walls' far sides) comes out all but black
    if not lit.any():
        return None
    mean, area = mean[lit], np.maximum(face["area"][lit].astype("f8"), 0)
    if not area.sum() > 0:                      # old compilers leave it out: the lightmap's own size instead
        area = n[lit].astype("f8")
    order = np.argsort(mean)
    part = np.cumsum(area[order]) / area.sum()
    return [int(round(255 * min(1.0, float(mean[order][min(np.searchsorted(part, q), len(order) - 1)]))))
            for q in (0.5, 0.9)]


def one(path):
    name = os.path.basename(path)[:-4].lower()
    try:
        return name, measure(path), ""
    except Exception as e:                      # a broken file costs its own line only
        return name, None, "%s: %s" % (type(e).__name__, e)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dirs", nargs="+")
    ap.add_argument("--out", default=os.path.join(os.path.dirname(__file__), "..", "ftesurf", "scripts", "maplight.txt"))
    ap.add_argument("--jobs", type=int, default=4)
    ap.add_argument("--print", action="store_true", dest="show")
    a = ap.parse_args()
    paths = {}
    for d in a.dirs:
        for f in sorted(os.listdir(d)):
            if f.lower().endswith(".bsp"):
                paths.setdefault(f.lower(), os.path.join(d, f))
    rows, none, bad = {}, 0, []
    if not a.show and os.path.exists(a.out):
        for ln in open(a.out, encoding="ascii"):
            w = ln.split()
            if len(w) == 4 and w[0] == "light":
                rows[w[1]] = [int(w[2]), int(w[3])]
    with ProcessPoolExecutor(a.jobs) as ex:
        for name, r, err in ex.map(one, paths.values(), chunksize=2):
            if err:
                bad.append("%s (%s)" % (name, err))
            elif r is None:
                none += 1
                rows.pop(name, None)
            elif " " not in name:
                rows[name] = r
    text = ("FTESURF-MAPLIGHT 1\n# written by tools/maplight.py -- do not edit\n# light <name> <typical> <brightest tenth>\n"
            + "".join("light %s %d %d\n" % (k, *rows[k]) for k in sorted(rows)))
    if a.show:
        sys.stdout.write(text)
    else:
        with open(a.out, "w", encoding="ascii", newline="\n") as fh:
            fh.write(text)
    print("%d maps read, %d lines, %d without baked light, %d unreadable %s"
          % (len(paths), len(rows), none, len(bad), "; ".join(bad[:8])), file=sys.stderr)


if __name__ == "__main__":
    main()
