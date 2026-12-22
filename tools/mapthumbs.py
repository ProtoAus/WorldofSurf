#!/usr/bin/env python3
"""
mapthumbs.py -- pack every map's picture into the atlas pages the menu draws its
map thumbnails from, and write each map's page/cell into data/mapmeta.txt.

ONE SET, GPU-COMPRESSED (P2630).  gfx/mapthumbs/hd<N>.dds: 160x90 cells, 12 x 21 on
a 96 px pitch (the 6 rows under a cell repeat its bottom row, so filtering never
reaches the next map), BC1, no mipmaps (2D pics load with IF_NOMIPMAP), 1920 wide
and only as tall as its used rows.  Cells are mapmeta columns 13/14.  BC1 is 4 bits
a pixel on disk and in VRAM alike: the old pair -- 11 x 2048^2 PNG pages of 128x72
cells (columns 6/7) plus 17 x 1920x2016 JPEGs -- was 53 MB of the 0.2.5 archive and
~450 MB of textures once the menu had loaded them.  Measured on 462 real pictures
(160x90 cells): BC1 37.6 dB / SSIM .981 from the source, JPEG q92 40.2 / .981,
BC7 46 / .998 at twice the bytes (`--format bc7`).  The encoder is quicktex's
(rgbcx port, level 18, four-colour blocks only: a three-colour block's index 3 is
transparent black); Pillow's and etcpak's BC1 measured 33 dB.

Columns 6/7 stay in the table untouched: menus up to 0.2.5 read them.

PAGE IDENTITY.  A table names a page's layout; the menu draws a page only when the
table it reads agrees with the file.  Each page's DDS header carries, in dwReserved1,
'WOSM', 1, a layout key (24 bits of the sha256 of its "cell name" rows) and the byte
size of the legacy hd<N>.jpg of the same layout (0 for none).  page_lines() turns
the pages on disk into the table's header lines:
    # hdds <page> <bytes> <height> <key>     every DDS page
    # hd <page> <jpeg bytes>                 a page converted from that JPEG (--convert)
`# hd` is what menus up to 0.2.5 check their JPEG against, and what lets a newer menu
trust a table that predates `# hdds` (the Pi's, until it is republished).

SOURCE PRECEDENCE, per map:

    _cache/images/<uuid>-small.jpg      Momentum's own, already 480x270
    _cache/images/<uuid>-large.jpg      when only the large one was cached
    gfx/mapshots/<uuid>-small.jpg       fetched from the CDN by tools/mapfetch.py
    gfx/mapshots/ksf/<map>.jpg          KSF's picture, fetched by tools/ksfshots.py
    ftesurf/screenshots/<map>.<ext>     your own F5 grabs

then the row's existing cell (a DDS or legacy JPEG page, else its old 128x72 cell,
scaled).  Anything with no picture keeps `-` and the menu draws its placeholder.

Usage:
    python mapthumbs.py --fill-missing   # cells for rows with none, on NEW pages (a release step)
    python mapthumbs.py                  # re-lay every page: also a release step, and the
                                         # shipped pages and the published table must agree
    python mapthumbs.py --convert        # the hd<N>.jpg layout as hd<N>.dds, every cell kept
    python mapthumbs.py --cell-width 512 # OFFLINE export layout (PNG + layout.json), never the game's
    --gamedir DIR, --meta, --atlasdir, --images, --report as before; --hd is accepted and ignored.

Needs Pillow and numpy, and for the pages `pip install quicktex==0.3.1` (BC1) or
`pip install etcpak==0.9.15` (BC7).
"""

import argparse
import glob
import hashlib
import io
import json
import os
import re
import struct
import sys

try:
    from PIL import Image
except ImportError:
    raise SystemExit(
        "mapthumbs.py needs Pillow for the JPEG decode:  python -m pip install Pillow")

MOMENTUM = r"C:\Program Files (x86)\Steam\steamapps\common\Momentum Mod Playtest\momentum"
SURFDIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # C:\FTESurf
GAMEDIR = os.path.join(SURFDIR, "ftesurf")
# The picture sources under the gamedir; main() repoints them at --gamedir.
SHOTS = os.path.join(GAMEDIR, "screenshots")
FETCHED = os.path.join(GAMEDIR, "gfx", "mapshots")              # tools/mapfetch.py
KSFSHOTS = os.path.join(FETCHED, "ksf")                         # tools/ksfshots.py

# 16:9, and an exact divisor of PAGE on the x axis so a cell never straddles a
# texel boundary the sampler would then have to guess at.
CELL_W, CELL_H = 128, 72
PAGE = 2048
COLS = PAGE // CELL_W                 # 16
ROWS = PAGE // CELL_H                 # 28
PER_PAGE = COLS * ROWS                # 448

SHOT_EXTS = (".png", ".jpg", ".jpeg", ".tga", ".bmp")
# A KSF name whose BSP is byte-identical to another map's, with no picture of its
# own (ksf.surf 404): it shows that map's.  sha1 72c859a2 for both (P1174).
SAME_BSP = {"surf_parrot_selector_h": "surf_parrot_selector"}
FALLBACK_IMAGES = None
THUMB_IDS = {}

# mapmeta.txt column indices, matching what mapmeta.py writes
C_NAME, C_PAGE, C_CELL, C_THUMB = 1, 6, 7, 8
C_HPAGE, C_HCELL = 13, 14
NCOLS = 15

# The menu's HD_* constants (m_main.qc) say the same.
HD_W, HD_H, HD_PITCH = 160, 90, 96
HD_COLS, HD_ROWS = 12, 21
HD_PAGE_W, HD_PAGE_H = HD_COLS * HD_W, HD_ROWS * HD_PITCH     # 1920 x 2016, the most a page is
HD_PER_PAGE = HD_COLS * HD_ROWS                                 # 252
HD_BG = (18, 18, 22)
HD_FORMATS = ("bc1", "bc7")
HD_PAGE = re.compile(r"hd([0-9]{1,2})\.(dds|jpg)")
DDS_TAG = 0x4D534F57                                            # 'WOSM' in dwReserved1[0]


def read_meta(path):
    """Return (header_lines, [token_list, ...]) preserving order and comments."""
    head, rows = [], []
    with open(path, "r", encoding="utf-8") as f:
        for raw in f:
            s = raw.rstrip("\n")
            if s.startswith("meta "):
                rows.append(s.split())
            else:
                head.append(s)
    return head, rows


def source_for(name, uuid, momentum):
    """The best available image file for one map, or None."""
    if uuid and uuid != "-":
        uuid = THUMB_IDS.get(uuid, uuid)
        candidates = []
        for directory in (os.path.join(momentum, "_cache", "images"), FETCHED, FALLBACK_IMAGES):
            if not directory: continue
            for suffix in ("-small.jpg", "-medium.jpg", "-large.jpg", "-xl.jpg"):
                p = os.path.join(directory, uuid + suffix)
                try:
                    with Image.open(p) as im:
                        w, h = im.size
                    candidates.append((p, w, h))
                except (OSError, ValueError): continue
        # Pick a source large enough for the requested cell, not a small image
        # upscaled merely because it was encountered first. Decode only once.
        enough = [(p,w,h) for p,w,h in candidates if w >= CELL_W and h >= CELL_H]
        if enough: return min(enough, key=lambda c: c[1]*c[2])[0]
        if candidates: return max(candidates, key=lambda c: c[1]*c[2])[0]
    p = os.path.join(KSFSHOTS, name.lower() + ".jpg")
    if os.path.exists(p):
        return p
    for ext in SHOT_EXTS:
        p = os.path.join(SHOTS, name + ext)
        if os.path.exists(p):
            return p
    if name.lower() in SAME_BSP:
        return source_for(SAME_BSP[name.lower()], "-", momentum)
    return None


def fit_169(im):
    w, h = im.size
    want = 16 / 9
    have = w / h if h else want
    if abs(have - want) > 0.001:
        if have > want:
            nw = int(round(h * want))
            im = im.crop(((w - nw) // 2, 0, (w - nw) // 2 + nw, h))
        else:
            nh = int(round(w / want))
            im = im.crop((0, (h - nh) // 2, w, (h - nh) // 2 + nh))
    return im


def load_hd(path):
    """One 160x90 picture: centre-crop to 16:9, Lanczos (sharper than BOX at this
    size; a 480x270 source is exactly 3:1).  None on failure."""
    try:
        im = Image.open(path)
        im.load()
    except Exception as e:                                      # noqa: BLE001
        print("  ! %s: %s" % (os.path.basename(path), e), file=sys.stderr)
        return None
    return fit_169(im.convert("RGB")).resize((HD_W, HD_H), Image.LANCZOS)


def bc_encode(img, fmt):
    """An RGB page as BC1 or BC7 blocks (width and height multiples of 4)."""
    w, h = img.size
    rgba = img.convert("RGBA").tobytes()
    if fmt == "bc1":
        try:
            import quicktex
            import quicktex.s3tc.bc1 as bc1
        except ImportError:
            raise SystemExit("BC1 pages need quicktex:  python -m pip install quicktex==0.3.1")
        enc = bc1.BC1Encoder(18, bc1.BC1Encoder.ColorMode.FourColor)
        return enc.encode(quicktex.RawTexture.frombytes(rgba, w, h)).tobytes()
    try:
        import etcpak
    except ImportError:
        raise SystemExit("BC7 pages need etcpak:  python -m pip install etcpak==0.9.15")
    prm = etcpak.BC7CompressBlockParams()
    prm.init_perceptual_weights()
    prm.m_uber_level = 4
    return etcpak.compress_bc7(rgba, w, h, prm)


def dds_bytes(blocks, w, h, fmt, key, legacy):
    """The DDS FTE's Image_ReadDDSFile takes: one level, LINEARSIZE = its bytes (FTE refuses
    anything else; Pillow's writer puts a pitch there).  dwReserved1: the page identity."""
    size = (w // 4) * (h // 4) * (8 if fmt == "bc1" else 16)
    if len(blocks) != size:
        raise ValueError("%s blocks: %d bytes for %dx%d" % (fmt, len(blocks), w, h))
    fourcc = b"DXT1" if fmt == "bc1" else b"DX10"
    reserved = struct.pack("<4I", DDS_TAG, 1, key, legacy) + bytes(28)
    head = (b"DDS " + struct.pack("<7I", 124, 0x1 | 0x2 | 0x4 | 0x1000 | 0x80000, h, w, size, 0, 0)
            + reserved + struct.pack("<2I", 32, 0x4) + fourcc + bytes(20)
            + struct.pack("<5I", 0x1000, 0, 0, 0, 0))
    if fmt == "bc7":
        head += struct.pack("<5I", 98, 3, 0, 1, 0)        # BC7_UNORM, TEXTURE2D, one layer
    return head + blocks


def read_page(path):
    """{width, height, fmt, key, legacy, bytes} of a DDS page this tool wrote, else None."""
    try:
        with open(path, "rb") as f:
            head = f.read(148)
        n = os.path.getsize(path)
    except OSError:
        return None
    if len(head) < 128 or head[:4] != b"DDS " or struct.unpack_from("<I", head, 4)[0] != 124:
        return None
    h, w, size = struct.unpack_from("<3I", head, 12)
    tag, ver, key, legacy = struct.unpack_from("<4I", head, 32)
    fourcc = head[84:88]
    fmt = "bc1" if fourcc == b"DXT1" else "bc7" if fourcc == b"DX10" and struct.unpack_from("<I", head, 128)[0] == 98 else None
    if tag != DDS_TAG or ver != 1 or fmt is None:
        return None
    if n != (128 if fmt == "bc1" else 148) + size or size != (w // 4) * (h // 4) * (8 if fmt == "bc1" else 16):
        return None
    return dict(width=w, height=h, fmt=fmt, key=key, legacy=legacy, bytes=n)


def disk_pages(atlasdir, ext):
    """{page: path} of hd<N>.<ext> in atlasdir."""
    out = {}
    for p in glob.glob(os.path.join(glob.escape(atlasdir), "hd*." + ext)):
        m = HD_PAGE.fullmatch(os.path.basename(p))
        if m and m.group(2) == ext:
            out[int(m.group(1))] = p
    return out


def page_lines(atlasdir):
    """The table's page lines for the DDS pages on disk (see PAGE IDENTITY); a page this tool
    did not write is an error, not a page left out."""
    out = []
    for page, path in sorted(disk_pages(atlasdir, "dds").items()):
        info = read_page(path)
        if info is None:
            raise ValueError("%s is not a page mapthumbs.py wrote" % path)
        if info["legacy"]:
            out.append("# hd %d %d" % (page, info["legacy"]))
        out.append("# hdds %d %d %d %d" % (page, info["bytes"], info["height"], info["key"]))
    return out


def layout_key(cells):
    """24 bits naming which map sits in which cell of a page: [(cell, name)]."""
    text = "".join("%d %s\n" % (c, n.lower()) for c, n in sorted(cells))
    return int.from_bytes(hashlib.sha256(text.encode()).digest()[:3], "big")


def read_table(path):
    """(lines, rows): every line in order, meta rows as token lists padded to NCOLS (shared
    with `lines`, so a cell set on a row is written back in place)."""
    lines, rows = [], []
    with open(path, "r", encoding="utf-8") as f:
        for raw in f:
            s = raw.rstrip("\n")
            if s.startswith("meta "):
                t = s.split()
                t.extend(["-"] * (NCOLS - len(t)))
                rows.append(t)
                lines.append(t)
            else:
                lines.append(s)
    return lines, rows


def write_table(path, lines, atlasdir):
    """The table with its page lines rebuilt from the pages on disk, where the old ones were
    (else after the magic and stamp lines); `# atlas` lines go: no 128x72 page ships."""
    pl = page_lines(atlasdir)
    out, placed = [], False
    for ln in lines:
        if isinstance(ln, list):
            out.append(" ".join(ln))
        elif ln.startswith(("# atlas ", "# hd ", "# hdds ")):
            if not placed:
                out += pl
                placed = True
        else:
            out.append(ln)
    if not placed:
        at = next((i + 1 for i, ln in enumerate(out) if ln.startswith("# stamp ")),
                  1 if out and out[0].startswith("FTESURF-") else 0)
        out[at:at] = pl
    with open(path + ".tmp", "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    os.replace(path + ".tmp", path)


class Prior:
    """A row's picture as the pages on disk hold it: its DDS or legacy JPEG cell, else its
    128x72 cell scaled up.  Pages decode once."""

    def __init__(self, atlasdir):
        self.atlasdir, self.cache = atlasdir, {}

    def page(self, name):
        if name not in self.cache:
            try:
                with Image.open(os.path.join(self.atlasdir, name)) as im:
                    self.cache[name] = im.convert("RGB")
            except (OSError, ValueError):
                self.cache[name] = None
        return self.cache[name]

    def cell(self, r):
        if r[C_HPAGE].isdigit() and r[C_HCELL].isdigit() and int(r[C_HCELL]) < HD_PER_PAGE:
            c = int(r[C_HCELL])
            x, y = (c % HD_COLS) * HD_W, (c // HD_COLS) * HD_PITCH
            for ext in ("dds", "jpg"):
                im = self.page("hd%s.%s" % (r[C_HPAGE], ext))
                if im is not None and im.size[1] >= y + HD_H:
                    return im.crop((x, y, x + HD_W, y + HD_H))
        if r[C_PAGE].isdigit() and r[C_CELL].isdigit():
            im = self.page("atlas%s.png" % r[C_PAGE])
            if im is not None:
                c = int(r[C_CELL])
                x, y = (c % 16) * 128, (c // 16) * 72
                return im.crop((x, y, x + 128, y + 72)).resize((HD_W, HD_H), Image.LANCZOS)
        return None


def paste_cell(canvas, cell, c):
    x, y = (c % HD_COLS) * HD_W, (c // HD_COLS) * HD_PITCH
    canvas.paste(cell, (x, y))
    edge = cell.crop((0, HD_H - 1, HD_W, HD_H))
    for k in range(HD_H, HD_PITCH):
        canvas.paste(edge, (x, y + k))


def psnr(a, b):
    import numpy as np
    d = np.asarray(a, dtype=np.float64) - np.asarray(b, dtype=np.float64)
    m = float((d * d).mean())
    return 99.0 if m == 0 else 10 * np.log10(255 * 255 / m)


def encode_pages(atlasdir, pages, fmt, report=False):
    """pages: {page: (RGB canvas, [(cell, name)], legacy jpeg bytes)}.  Every page is encoded,
    decoded back and checked (opaque, no cell lost) before any replaces a file."""
    made = []
    try:
        for p in sorted(pages):
            canvas, cells, legacy = pages[p]
            rows = max(c for c, _ in cells) // HD_COLS + 1
            img = canvas.crop((0, 0, HD_PAGE_W, rows * HD_PITCH))
            data = dds_bytes(bc_encode(img, fmt), img.size[0], img.size[1], fmt, layout_key(cells), legacy)
            with Image.open(io.BytesIO(data)) as back:
                back.load()
                # bc7enc's mode 6 keeps alpha in 7 bits and a p-bit: 254 where the p-bit went to colour.
                if back.mode == "RGBA" and back.getchannel("A").getextrema()[0] < (255 if fmt == "bc1" else 254):
                    raise ValueError("page %d decodes with transparent texels" % p)
                q = psnr(back.convert("RGB"), img)
            if q < 25:
                raise ValueError("page %d decodes at %.1f dB" % (p, q))
            out = os.path.join(atlasdir, "hd%d.dds" % p)
            with open(out + ".new", "wb") as f:
                f.write(data)
            made.append(p)
            if report:
                print("  hd%d.dds: %d cells, %dx%d %s, %d bytes, %.2f dB" % (p, len(cells), img.size[0], img.size[1],
                                                                            fmt.upper(), len(data), q))
    except BaseException:
        for p in made:
            os.remove(os.path.join(atlasdir, "hd%d.dds.new" % p))
        raise
    for p in made:
        out = os.path.join(atlasdir, "hd%d.dds" % p)
        os.replace(out + ".new", out)
        print("  wrote %s (%d bytes)" % (out, os.path.getsize(out)))
    return made


def build_hd(momentum, meta_path, atlasdir, fill_missing=False, report=False, fmt="bc1"):
    """The DDS pages; returns (cells written, pages written).  A full build re-lays every
    cell (legacy `# hd` identities go); --fill-missing packs rows with no cell onto pages past
    every page on disk or in the table."""
    lines, rows = read_table(meta_path)
    os.makedirs(atlasdir, exist_ok=True)
    have = [int(r[C_HPAGE]) for r in rows if r[C_HPAGE].isdigit() and r[C_HCELL].isdigit()]
    have += list(disk_pages(atlasdir, "dds")) + list(disk_pages(atlasdir, "jpg"))
    first_page = (max(have) + 1 if have else 0) if fill_missing else 0
    prior = Prior(atlasdir)
    todo, fallback, none = [], 0, 0
    for r in rows:
        if fill_missing and r[C_HPAGE].isdigit() and r[C_HCELL].isdigit():
            continue
        src = source_for(r[C_NAME], r[C_THUMB], momentum)
        if src is None:
            src = prior.cell(r)
            fallback += src is not None
        if src is None:
            r[C_HPAGE] = r[C_HCELL] = "-"
            none += 1
            continue
        todo.append((r, src))
    print("  hd: %d rows to pack (%d from an existing cell, no source left), %d with no picture"
          % (len(todo), fallback, none))
    if fill_missing and not todo:
        print("  hd: no row is missing a cell; pages and table unchanged")
        return 0, 0
    pages, failed, slot = {}, 0, 0
    for r, src in todo:
        cell = src if isinstance(src, Image.Image) else load_hd(src)
        if cell is None:
            r[C_HPAGE] = r[C_HCELL] = "-"
            failed += 1
            continue
        p, c = first_page + slot // HD_PER_PAGE, slot % HD_PER_PAGE
        if p not in pages:
            pages[p] = (Image.new("RGB", (HD_PAGE_W, HD_PAGE_H), HD_BG), [], 0)
        paste_cell(pages[p][0], cell, c)
        pages[p][1].append((c, r[C_NAME]))
        r[C_HPAGE], r[C_HCELL] = str(p), str(c)
        slot += 1
    if failed:
        raise RuntimeError('%d image decodes failed; pages and metadata not replaced' % failed)
    made = encode_pages(atlasdir, pages, fmt, report)
    if not fill_missing:
        for p, path in disk_pages(atlasdir, "dds").items():
            if p not in made:
                os.remove(path)
                print("  removed stale %s" % path)
    write_table(meta_path, lines, atlasdir)
    if report:
        print("\n  hd: %d cells over %d page(s), %dx%d on a %d pitch" % (slot, len(made), HD_W, HD_H, HD_PITCH))
    return slot, len(made)


def convert_hd(momentum, meta_path, atlasdir, fmt="bc1", report=False, min_db=30.0):
    """The legacy hd<N>.jpg layout as hd<N>.dds: every row keeps its cell.  A cell is drawn
    again from its source when that source is the picture already there (>= min_db against
    the JPEG cell), else the JPEG cell is kept.  Returns (cells, pages, cells from source)."""
    lines, rows = read_table(meta_path)
    bypage = {}
    for r in rows:
        if r[C_HPAGE].isdigit() and r[C_HCELL].isdigit():
            c = int(r[C_HCELL])
            if c >= HD_PER_PAGE:
                raise ValueError("%s: cell %d is not on a page" % (r[C_NAME], c))
            bypage.setdefault(int(r[C_HPAGE]), []).append((c, r))
    jpgs = disk_pages(atlasdir, "jpg")
    missing = sorted(set(bypage) - set(jpgs))
    if missing:
        raise ValueError("no legacy page for %s" % ", ".join("hd%d.jpg" % p for p in missing))
    pages, fresh, worst = {}, 0, []
    for p, entries in sorted(bypage.items()):
        with Image.open(jpgs[p]) as im:
            legacy = im.convert("RGB")
        if legacy.size != (HD_PAGE_W, HD_PAGE_H):
            raise ValueError("%s is %dx%d" % (jpgs[p], legacy.size[0], legacy.size[1]))
        canvas = legacy.copy()
        for c, r in entries:
            x, y = (c % HD_COLS) * HD_W, (c // HD_COLS) * HD_PITCH
            old = legacy.crop((x, y, x + HD_W, y + HD_H))
            src = source_for(r[C_NAME], r[C_THUMB], momentum)
            cell = load_hd(src) if src else None
            if cell is not None:
                q = psnr(cell, old)
                worst.append(q)
                if q >= min_db:
                    paste_cell(canvas, cell, c)
                    fresh += 1
        pages[p] = (canvas, [(c, r[C_NAME]) for c, r in entries], os.path.getsize(jpgs[p]))
    made = encode_pages(atlasdir, pages, fmt, report)
    write_table(meta_path, lines, atlasdir)
    if report and worst:
        worst.sort()
        print("  convert: %d of %d cells drawn again from their source; source vs JPEG cell: "
              "%d under %.0f dB, median %.1f dB" % (fresh, sum(len(e) for e in bypage.values()),
                                                   sum(q < min_db for q in worst), min_db, worst[len(worst) // 2]))
    return sum(len(e) for e in bypage.values()), len(made), fresh


def load_cell(path):
    """Decode, centre-crop to 16:9, box-downscale to one cell.  None on failure.

    Centre-crop rather than letterbox: the row is a fixed 16:9 slot, and a black
    bar inside it reads as a rendering bug rather than as an aspect mismatch.  Every
    Momentum image is already 16:9 so this only ever fires on your own screenshots.
    """
    try:
        im = Image.open(path)
        im.load()
    except Exception as e:                                      # noqa: BLE001
        print("  ! %s: %s" % (os.path.basename(path), e), file=sys.stderr)
        return None

    im = im.convert("RGB")
    w, h = im.size
    want = CELL_W / CELL_H
    have = w / h if h else want
    if abs(have - want) > 0.001:
        if have > want:                       # too wide -- trim the sides
            nw = int(round(h * want))
            x = (w - nw) // 2
            im = im.crop((x, 0, x + nw, h))
        else:                                 # too tall -- trim top and bottom
            nh = int(round(w / want))
            y = (h - nh) // 2
            im = im.crop((0, y, w, y + nh))
    # BOX is the right filter going down by ~4x: it averages every source texel
    # exactly once, which is the mip the GPU will not be building for us.
    return im.resize((CELL_W, CELL_H), Image.BOX)


def build(momentum, meta_path, atlasdir, limit=0, report=False, fill_missing=False, start_page=None):
    head, rows = read_meta(meta_path)
    os.makedirs(atlasdir, exist_ok=True)
    occupied = [int(r[C_PAGE]) for r in rows if r[C_PAGE].isdigit() and r[C_CELL].isdigit()]
    first_page = max(occupied) + 1 if occupied and fill_missing else 0
    if start_page is not None:
        if not fill_missing or start_page < first_page: raise ValueError('start-page overlaps existing cells')
        first_page = start_page

    resolved = []          # (row, source path)
    missing_uuid = 0
    missing_file = 0
    for r in rows:
        if fill_missing and r[C_PAGE].isdigit() and r[C_CELL].isdigit(): continue
        name = r[C_NAME]
        uuid = r[C_THUMB] if len(r) > C_THUMB else "-"
        src = source_for(name, uuid, momentum)
        if src is None:
            if uuid == "-":
                missing_uuid += 1
            else:
                missing_file += 1
            if not fill_missing: r[C_PAGE] = r[C_CELL] = "-"
            continue
        resolved.append((r, src))
        if limit and len(resolved) >= limit:
            break

    print("  %d maps with an image (%d of them KSF's), %d have no thumbnail id, "
          "%d id but no cached file"
          % (len(resolved),
             sum(1 for _, s in resolved if os.path.dirname(s) == KSFSHOTS),
             missing_uuid, missing_file))

    if fill_missing and not resolved:
        print('  no missing cells with available sources; existing metadata/pages unchanged')
        return 0, 0
    npages = (len(resolved) + PER_PAGE - 1) // PER_PAGE
    written = 0
    failed = 0
    slot = 0
    page_img = None
    page_no = -1

    for row, src in resolved:
        cell = load_cell(src)
        if cell is None:
            row[C_PAGE] = row[C_CELL] = "-"
            failed += 1
            continue

        p, c = first_page + slot // PER_PAGE, slot % PER_PAGE
        if p != page_no:
            if page_img is not None:
                out = os.path.join(atlasdir, "atlas%d.png" % page_no)
                page_img.save(out, optimize=True)
                print("  wrote %s" % out)
            page_img = Image.new("RGB", (PAGE, PAGE), (18, 18, 22))
            page_no = p

        page_img.paste(cell, ((c % COLS) * CELL_W, (c // COLS) * CELL_H))
        row[C_PAGE], row[C_CELL] = str(p), str(c)
        slot += 1
        written += 1

    if page_img is not None:
        out = os.path.join(atlasdir, "atlas%d.png" % page_no)
        page_img.save(out, optimize=True)
        print("  wrote %s" % out)

    # Remove stale pages from a previous, larger run so the menu cannot draw from
    # an atlas no row points into any more.
    for extra in ([] if fill_missing else range(page_no + 1, page_no + 16)):
        stale = os.path.join(atlasdir, "atlas%d.png" % extra)
        if os.path.exists(stale):
            os.remove(stale)
            print("  removed stale %s" % stale)

    if failed:
        raise RuntimeError('%d image decodes failed; metadata not replaced' % failed)
    with open(meta_path, "w", encoding="utf-8", newline="\n") as f:
        for h in head:
            f.write(h + "\n")
        for r in rows:
            f.write(" ".join(r) + "\n")

    if report:
        print("\n  %d cells over %d page(s), %d decode failures"
              % (written, npages, failed))
        print("  cell %dx%d, page %d, %d per page" % (CELL_W, CELL_H, PAGE, PER_PAGE))
        print("  an offline export: no game build reads these pages")
    return written, npages


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[1])
    ap.add_argument("--momentum", default=MOMENTUM)
    ap.add_argument("--gamedir", default=GAMEDIR,
                    help="the ftesurf/ dir: pictures are read from its screenshots/ "
                         "and gfx/mapshots/, and it holds the two below by default")
    ap.add_argument("--meta", help="mapmeta.txt to patch (<gamedir>/data/mapmeta.txt)")
    ap.add_argument("--atlasdir", help="atlas output (<gamedir>/gfx/mapthumbs)")
    ap.add_argument("--report", action="store_true")
    ap.add_argument("--images", help="picture directory (<uuid>-small.jpg ...), default <gamedir>/gfx/mapshots")
    ap.add_argument("--fallback-images", help="additional existing picture directory")
    ap.add_argument("--coverage", help="mapmedia coverage.json (deleted-thumbnail alternatives)")
    ap.add_argument("--fill-missing", action="store_true",
                    help="cells for rows that have none, on new pages; existing cells and pages untouched")
    ap.add_argument("--convert", action="store_true",
                    help="the legacy hd<N>.jpg layout as hd<N>.dds, every cell kept")
    ap.add_argument("--format", choices=HD_FORMATS, default="bc1", help="page encoding (default bc1)")
    ap.add_argument("--hd", action="store_true", help=argparse.SUPPRESS)    # the only game set now
    ap.add_argument("--cell-width", type=int, choices=(256, 512),
                    help="an OFFLINE export layout (PNG pages, layout.json); never the game's")
    ap.add_argument("--limit", type=int, default=0, help="offline export: only pack the first N maps")
    ap.add_argument("--start-page", type=int, help="offline export: first new page")
    a = ap.parse_args()

    global SHOTS, FETCHED, KSFSHOTS, FALLBACK_IMAGES, THUMB_IDS
    global CELL_W, CELL_H, COLS, ROWS, PER_PAGE
    FALLBACK_IMAGES = a.fallback_images
    if a.coverage:
        with open(a.coverage, encoding='utf-8') as f: coverage = json.load(f)
        for row in coverage['images']:
            if row.get('state') == 'ok' and row.get('requested_uuid'):
                if all(re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}', row[k]) for k in ('uuid','requested_uuid')):
                    THUMB_IDS[row['requested_uuid']] = row['uuid']
    SHOTS = os.path.join(a.gamedir, "screenshots")
    FETCHED = a.images or os.path.join(a.gamedir, "gfx", "mapshots")
    KSFSHOTS = os.path.join(FETCHED, "ksf")
    meta = a.meta or os.path.join(a.gamedir, "data", "mapmeta.txt")
    atlasdir = a.atlasdir or os.path.join(a.gamedir, "gfx", "mapthumbs")

    if not os.path.exists(meta):
        raise SystemExit("%s not found -- run mapmeta.py first" % meta)

    print("packing from %s" % os.path.join(a.momentum, "_cache", "images"))
    if a.cell_width:
        if a.fill_missing or a.convert:
            ap.error("an offline export takes no --fill-missing or --convert")
        CELL_W, CELL_H = a.cell_width, a.cell_width * 9 // 16
        COLS, ROWS = PAGE // CELL_W, PAGE // CELL_H
        PER_PAGE = COLS * ROWS
        n, pages = build(a.momentum, meta, atlasdir, a.limit, a.report, False, a.start_page)
        with open(os.path.join(atlasdir, 'layout.json'), 'w', encoding='utf-8') as f:
            json.dump(dict(cell_width=CELL_W, cell_height=CELL_H, page=PAGE, columns=COLS,
                           per_page=PER_PAGE, pages=pages, game_compatible=False), f, indent=2)
        print("\npacked %d thumbnails, patched %s" % (n, meta))
        return
    if a.limit or a.start_page is not None:
        ap.error("--limit and --start-page are for an offline export (--cell-width)")
    CELL_W, CELL_H = HD_W, HD_H     # source_for: the smallest image this size or larger
    if a.convert:
        if a.fill_missing:
            ap.error("--convert keeps every cell; run --fill-missing after it")
        n, pages, fresh = convert_hd(a.momentum, meta, atlasdir, a.format, a.report)
        print("\nconverted %d cells on %d page(s), %d drawn again from their source; patched %s"
              % (n, pages, fresh, meta))
        return
    n, pages = build_hd(a.momentum, meta, atlasdir, a.fill_missing, a.report, a.format)
    print("\npacked %d thumbnails on %d page(s), patched %s" % (n, pages, meta))


if __name__ == "__main__":
    main()
