#!/usr/bin/env python3
"""The engine's particle converter (plugins/hl2/mapfx.c) against tools/pcf.py, and against damaged and hostile files.

  python3 tools/test_mapfx.py --engine <engine checkout> --workdir <empty folder>
      made-up files only: names that try to be commands, limits, damage. Needs a C compiler, no game.
  ... --bsp <file or folder> [--content <vpk or folder> ...] [--pcf <file or folder>]
      also converts real maps with both and compares looks and rows as text (comments of pcf.py's aside).

--lib uses a library built elsewhere (the mingw one under wine's python, for example).
"""
import argparse
import contextlib
import ctypes as C
import io
import os
import re
import struct
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pcf                                                                   # noqa: E402
import sourceassets                                                          # noqa: E402
from sourceassets import BspSource, Content, ResourceError, content_source   # noqa: E402

REFERENCE = 1


class File(C.Structure):
    _fields_ = [("file", C.c_void_p), ("size", C.c_size_t), ("data", C.c_void_p)]


OPEN = C.CFUNCTYPE(C.c_int, C.c_void_p, C.c_char_p, C.c_int, C.POINTER(File))
FILL = C.CFUNCTYPE(C.c_int, C.c_void_p, C.POINTER(File), C.c_size_t)
CLOSE = C.CFUNCTYPE(None, C.c_void_p, C.POINTER(File))
NOTE = C.CFUNCTYPE(None, C.c_void_p, C.c_char_p)


class Host(C.Structure):
    _fields_ = [("ctx", C.c_void_p), ("Open", OPEN), ("Fill", FILL), ("Close", CLOSE), ("Note", NOTE)]


class Result(C.Structure):
    _fields_ = [("looks", C.c_void_p), ("lookslen", C.c_size_t), ("rows", C.c_void_p), ("rowslen", C.c_size_t),
                ("row", C.POINTER(C.c_char_p)), ("numrows", C.c_uint), ("files", C.c_uint), ("badfiles", C.c_uint),
                ("systems", C.c_uint), ("skipped", C.c_uint)]


class Converter:
    def __init__(self, lib):
        self.lib = C.CDLL(str(lib))
        self.lib.MapFX_Convert.argtypes = [C.POINTER(Host), C.c_char_p, C.POINTER(C.c_char_p), C.c_size_t, C.c_int,
                                           C.POINTER(Result)]
        self.lib.MapFX_Free.argtypes = [C.POINTER(Result)]

    def convert(self, name, names, read, flags=0):
        """names: the pak's files; read(path, pak) -> bytes or None."""
        held, notes, opened = {}, [], [0, 0]

        def do_open(_ctx, path, pak, f):
            data = read(path.decode("latin-1"), bool(pak))
            if data is None:
                return 0
            buf = C.create_string_buffer(data, len(data) or 1)
            opened[0] += 1
            held[opened[0]] = buf
            f[0].file, f[0].size, f[0].data = opened[0], len(data), C.addressof(buf)
            return 1

        def do_close(_ctx, f):
            opened[1] += 1
            del held[f[0].file]
        host = Host(None, OPEN(do_open), FILL(lambda _c, _f, _n: 1), CLOSE(do_close),
                    NOTE(lambda _c, t: notes.append(t.decode("latin-1"))))
        arr = (C.c_char_p * (len(names) or 1))(*[n.encode("latin-1") for n in names])
        r = Result()
        start = time.perf_counter()
        ok = self.lib.MapFX_Convert(C.byref(host), name.encode("latin-1"), arr, len(names), flags, C.byref(r))
        took = time.perf_counter() - start
        looks = C.string_at(r.looks, r.lookslen).decode("latin-1") if r.looks else ""
        rows = [r.row[i].decode("latin-1") for i in range(r.numrows)]
        out = dict(ok=ok, looks=looks, rows=rows, notes=notes, files=r.files, bad=r.badfiles, systems=r.systems,
                   skipped=r.skipped, seconds=took)
        self.lib.MapFX_Free(C.byref(r))
        assert opened[0] == opened[1], "a file was left open"
        return out


def build(engine, work, cc):
    lib = Path(work) / "mapfx.so"
    subprocess.run([cc, "-std=gnu99", "-O2", "-Wall", "-Wextra", "-Wno-unused-parameter", "-Werror", "-shared", "-fPIC", "-o",
                    str(lib), str(Path(engine) / "plugins/hl2/mapfx.c"), "-lm"], check=True)
    return lib


# ---------------------------------------------------------------- the same map with both

def strip(text):
    lines = [re.sub(r"[ \t]*//.*$", "", ln).rstrip() for ln in text.split("\n")]
    return "\n".join(lines).strip("\n")


def python_bake(args, work):
    """pcf.py's own main(): (looks, rows, report)."""
    for f in ("data/mapparticles.txt",):
        if (Path(work) / f).exists():
            (Path(work) / f).unlink()
    out, argv = io.StringIO(), sys.argv
    sys.argv = ["pcf.py", "--gamedir", str(work)] + args
    try:
        with contextlib.redirect_stdout(out):
            pcf.main()
    except SystemExit as ex:
        return None, None, str(ex.code)
    finally:
        sys.argv = argv
    name = args[args.index("--map") + 1]
    looks = (Path(work) / "particles" / (name + ".cfg")).read_text(encoding="utf-8")
    rows = (Path(work) / "data/mapparticles.txt").read_text(encoding="utf-8").split("\n")
    return strip(looks), [r for r in rows if r], out.getvalue()


def compare(conv, name, py, c, verbose):
    looks, rows, report = py
    if looks is None:
        same = not c["ok"]
        what = "both refuse" if same else "pcf.py refuses (%s), C has %d systems" % (report.strip()[:90], c["systems"])
        return same, what
    if not c["ok"]:
        return False, "C refuses, pcf.py has %d rows: %s" % (len(rows), c["notes"][:3])
    diffs = []
    a, b = looks.split("\n"), c["looks"].rstrip("\n").split("\n")
    if a != b:
        n = [i for i in range(min(len(a), len(b))) if a[i] != b[i]]
        diffs.append("looks: %d of %d lines (%d in C), first: %r / %r" % (
            len(n) + abs(len(a) - len(b)), len(a), len(b), a[n[0]] if n else "", b[n[0]] if n else ""))
    if rows != c["rows"]:
        n = [i for i in range(min(len(rows), len(c["rows"]))) if rows[i] != c["rows"][i]]
        diffs.append("rows: %d of %d (%d in C), first: %r / %r" % (
            len(n) + abs(len(rows) - len(c["rows"])), len(rows), len(c["rows"]),
            rows[n[0]] if n else "", c["rows"][n[0]] if n else ""))
    if diffs and verbose:
        diffs += c["notes"][:5]
    return not diffs, "; ".join(diffs) if diffs else "%d systems, %d rows, %d bytes, C %.1f ms" % (
        c["systems"], len(rows), len(c["looks"]), c["seconds"] * 1000)


def real(conv, args, work):
    held = {p: content_source(p) for p in args.content}
    sources = list(held.values())
    sourceassets.content_source = held.get                  # pcf.py's too: a VPK's index takes seconds
    more = []
    for p in args.content:
        more += ["--content", p]
    same = different = none = 0
    for top in args.bsp:
        for bsp in ([Path(top)] if Path(top).is_file() else sorted(Path(top).rglob("*.bsp"))):
            try:
                own = BspSource(bsp)
            except ResourceError:
                none += 1
                continue
            names = own.zip.namelist() if own.zip else []
            if not any(n.lower().endswith(".pcf") for n in names):
                none += 1
                own.close()
                continue
            whole = Content([own] + sources)

            def read(path, pak):
                try:
                    return own.zip.read(path) if pak else whole.read(path).data
                except (ResourceError, KeyError):
                    return None
            c = conv.convert(bsp.stem, names, read, REFERENCE)
            ok, what = compare(conv, bsp.stem, python_bake(["--map", bsp.stem, "--mapsdir", str(bsp.parent)] + more, work), c, args.verbose)
            own.close()
            same, different = same + ok, different + (not ok)
            print("%-9s %-32s %s" % ("same" if ok else "DIFFERENT", bsp.stem, what))
    whole = Content(sources)
    for top in args.pcf:
        for f in ([Path(top)] if Path(top).is_file() else sorted(Path(top).rglob("*.pcf"))):
            data = f.read_bytes()

            def read(path, pak):
                try:
                    return data if pak else whole.read(path).data
                except ResourceError:
                    return None
            c = conv.convert("t", ["particles/t.pcf"], read, REFERENCE)
            try:
                py = python_bake(["--map", "t", "--pcf", str(f)] + more, work)
            except Exception as ex:                             # pcf.py falls over what it does not expect
                py = None, None, "%s: %s" % (type(ex).__name__, ex)
            ok, what = compare(conv, f.stem, py, c, args.verbose)
            same, different = same + ok, different + (not ok)
            if not ok or args.verbose:
                print("%-9s %-32s %s" % ("same" if ok else "DIFFERENT", f.name, what))
    print("same %d, different %d, without .pcf %d" % (same, different, none))
    return different


# ---------------------------------------------------------------- made-up files

ELEMENT, INT, FLOAT, BOOL, STRING, COLOR, VEC3 = 1, 2, 3, 4, 5, 8, 10


def dmx(systems, version=2, extra=b""):
    """systems: [(name, {attribute: value}, {list: [(function, {..})]}, [child index])]; bytes of a .pcf."""
    elems = [("DmElement", "root", [("particleSystemDefinitions", ELEMENT + 14, list(range(1, len(systems) + 1)))])]
    later = []
    for name, attrs, lists, kids in systems:
        a = [(k,) + typed(v) for k, v in attrs.items()]
        for lname, items in lists.items():
            ids = []
            for fn, at in items:
                ids.append(len(systems) + 1 + len(later))
                later.append(("DmeParticleOperator", fn, [("functionName", STRING, fn)] + [(k,) + typed(v) for k, v in at.items()]))
            a.append((lname, ELEMENT + 14, ids))
        if kids:
            ids = []
            for k in kids:
                ids.append(len(systems) + 1 + len(later))
                later.append(("DmeParticleChild", "child", [("child", ELEMENT, k + 1)]))
            a.append(("children", ELEMENT + 14, ids))
        elems.append(("DmeParticleSystemDefinition", name, a))
    elems += later
    table = []

    def s(t):
        if t not in table:
            table.append(t)
        return table.index(t)
    idx = "<i" if version >= 5 else "<H"

    def value(t, v, array=False):
        if t == STRING:
            return struct.pack(idx, s(v)) if version >= 4 and not array else v.encode("latin-1") + b"\0"
        if t in (ELEMENT, INT):
            return struct.pack("<i", v)
        if t == FLOAT:
            return struct.pack("<f", v)
        if t == BOOL:
            return bytes([v])
        if t == COLOR:
            return bytes(v)
        return struct.pack("<3f", *v)
    head = struct.pack("<i", len(elems))
    for cls, name, _ in elems:
        head += struct.pack(idx, s(cls)) + (struct.pack(idx, s(name)) if version >= 4 else name.encode("latin-1") + b"\0") + bytes(16)
    for _, _, attrs in elems:
        head += struct.pack("<i", len(attrs))
        for k, t, v in attrs:
            head += struct.pack(idx, s(k)) + bytes([t])
            if t > 14:
                head += struct.pack("<i", len(v)) + b"".join(value(t - 14, x, True) for x in v)
            else:
                head += value(t, v)
    strings = struct.pack("<i" if version >= 4 else "<H", len(table)) + b"".join(t.encode("latin-1") + b"\0" for t in table)
    return b"<!-- dmx encoding binary %d format pcf 1 -->\n\0" % version + strings + head + extra


def typed(v):
    if isinstance(v, bool):
        return BOOL, v
    if isinstance(v, int):
        return INT, v
    if isinstance(v, float):
        return FLOAT, v
    if isinstance(v, str):
        return STRING, v
    return (COLOR, v) if len(v) == 4 else (VEC3, v)


PLAIN = dict(emitters=[("emit_continuously", {"emission_rate": 10.0})], renderers=[("render_animated_sprites", {})],
             initializers=[("Lifetime Random", {"lifetime_min": 1.0, "lifetime_max": 2.0})])


def system(name="fire", material="particle/a.vmt", lists=None, kids=(), **attrs):
    a = {"material": material, "max_particles": 50, "radius": 4.0, "color": (255, 128, 0, 255)}
    a.update({k.replace("_", " ") if k.startswith("maximum") else k: v for k, v in attrs.items()})
    return name, a, dict(PLAIN, **(lists or {})), list(kids)


VMT = b'"SpriteCard"\n{\n\t"$basetexture" "particle/a"\n\t"$additive" 1\n}\n'


class Made:
    """A pak and a game folder in memory."""
    def __init__(self, conv, files, game=None):
        self.conv, self.files, self.game = conv, files, game or {"materials/particle/a.vmt": VMT}

    def run(self, name="surf_made", flags=0):
        low = {k.lower(): v for k, v in self.files.items()}

        def read(path, pak):
            v = self.files.get(path) if pak else low.get(path, self.game.get(path))
            return v
        return self.conv.convert(name, list(self.files), read, flags)


ROWWORDS = dict(psys=(26, 27), burst=(29, 30), rope=(25,), orbit=(40,), trail=(16,), particles=(3,))
KEYS = set("texture type tcoords texframe texanim blend scale scalefactor scaledelta rgb rgbrand rgbrandsync rgbdelta "
           "rgbdeltatime rotationstart rotationspeed orbit alpha alpharand alphadelta die count orgbias spawnmode spawnorg "
           "spawnvel veladd orientdir gravity friction clipbounce stretchfactor".split())


def grammar(r):
    """Every line of a result is one the game reads as data."""
    open_ = False
    blocks = set()
    for ln in r["looks"].split("\n"):
        if not ln:
            continue
        if ln.startswith("r_part "):
            assert not open_ and re.fullmatch(r"r_part [A-Za-z0-9_~-]{1,127}", ln), ln
            blocks.add(ln[7:])
        elif ln == "{":
            open_ = True
        elif ln == "}":
            open_ = False
        else:
            assert open_ and ln[0] == "\t" and ln[1:].split()[0] in KEYS, ln
            assert re.fullmatch(r"[A-Za-z]+( -?[0-9.]+(e[+-][0-9]+)?| [a-z]+)*", ln[1:]) or \
                re.fullmatch(r"texture \"[A-Za-z0-9_\-./ ()'`!@~]{1,120}\"", ln[1:]), ln
    assert not open_
    for i, row in enumerate(r["rows"]):
        w = re.findall(r'"[^"]*"|[^\s"]+', row)
        assert " ".join(w) == row and len(w) in ROWWORDS[w[0]] and (w[0] == "particles") == (i == 0), row
        if i and w[0] not in ("rope", "orbit"):
            assert w[1].strip('"') in blocks or w[0] == "burst", row
        for x in w[1:]:
            assert x[0] == '"' or x == "-" or re.fullmatch(r"-?[0-9.]+(e[+-][0-9]+)?", x), row
    return r


def made_up(conv):
    n = 0

    def check(what, cond, extra=""):
        nonlocal n
        n += 1
        if not cond:
            sys.exit("FAILED: %s %s" % (what, extra))

    def one(*systems, **kw):
        return grammar(Made(conv, {"particles/a.pcf": dmx(list(systems), **kw)}).run())
    for v in (2, 3, 4, 5):
        r = one(system(), system("smoke", kids=[0]), version=v)
        check("encoding %d" % v, r["systems"] == 2 and r["rows"][1].startswith('psys "surf_made_fire" "fire" 10 0 0 0 50 2 '), r)
        check("additive image", "blend adda" in r["looks"] and '\ttexture "particle/a"' in r["looks"])
        check("child row", r["rows"][3].split()[2] == '"fire"' and '"smoke"' in r["rows"][3], r["rows"])
        check("count", r["rows"][0] == "particles - 3")
    # names that would be commands or other words
    for name in ("a\nquit", "a;quit", 'a"b', "a\rb", "a\\", "a" * 97, "\x01"):
        r = one(system(name), system())
        check("name %r" % name, "quit" not in r["looks"].replace("surf_made_a-quit", "") and r["systems"] in (1, 2))
        check("name %r in rows" % name, ";quit" not in "".join(r["rows"]) or '"a;quit"' in "".join(r["rows"]))
    r = one(system("fire 2"), system("fire-2"), system("1.5_blue"), system("FIRE 2"), system(""), system("$x{}"))
    names = re.findall(r"^r_part (.*)$", r["looks"], re.M)
    check("odd names are apart", len({x.lower() for x in names}) == 6 and "surf_made_fire-2" in names, names)
    check("odd names stay in the rows", any('"1.5_blue"' in x for x in r["rows"]) and any('"fire 2"' in x for x in r["rows"]))
    r = grammar(Made(conv, {"particles/a.pcf": dmx([system()])}).run('x"; quit\n'))
    check("a map's name", re.search(r"^r_part x---quit-_fire$", r["looks"], re.M), r["looks"][:80])
    # images
    for bad in ("a\";quit", "a\nb", "a{", "$whiteimage", "../../cfg/x", "c:/x", "/etc/x", "a//b\0", "a#b", "x" * 97, " a"):
        bad = bad.replace("\0", "")
        r = one(system(material=bad), system("ok"))
        check("material %r" % bad, r["systems"] == (2 if bad == "a//b" else 1), r["notes"])
        r = grammar(Made(conv, {"particles/a.pcf": dmx([system()])},
                         {"materials/particle/a.vmt": b'x\n{\n$basetexture "' + bad.encode() + b'"\n}\n'}).run())
        check("image %r" % bad, '"particle/a"' in r["looks"] or bad in ("a//b", " a"), r["looks"])     # pcf.py trims a space
    # .vmt syntax: what cannot be read is drawn by its name, blended
    for text, additive in ((b'patch\n{\ninclude materials/b.vmt\ninsert\n{\n$additive 1\n}\n}', True),
                           (b'patch\n{\ninclude materials/b.vmt\nreplace\n{\n$additive 1\n}\n}', False),
                           (b'patch\n{\ninclude materials/particle/a.vmt\n}', False), (b'x\n{\n$additive 1\n$additive 1\n}', False),
                           (b'x\n{\n$additive 1', False), (b'x\n{\n$additive 1 [$WIN32]\n}', False), (b'x { $additive " 1 " }', True),
                           (b'x { $additive 0x1 }', False), (b'x { a { ' * 40 + b'}' * 80, False), (b'', False), (b'"', False),
                           (b'sprite { $spriterendermode 5 }', True), (b'sprite { $spriterendermode 4 }', False),
                           (b'x { $additive 1 } //', True), (b'x { "k' + b'y' * 5000 + b'" 1 $additive 1 }', True)):
        r = grammar(Made(conv, {"particles/a.pcf": dmx([system()])},
                         {"materials/particle/a.vmt": text, "materials/b.vmt": b"x { }"}).run())
        check("vmt %r" % text[:50], ("blend adda" in r["looks"]) == additive and r["systems"] == 1, r["looks"])
    # numbers
    for v in (float("nan"), float("inf"), -float("inf"), 1e30):
        for key in ("radius", "maximum_draw_distance"):
            r = one(system(**{key: v}), system("ok"))
            check("%s %r" % (key, v), r["systems"] == 1 and r["skipped"] == 1, r["rows"])
        r = one(system(lists=dict(initializers=[("Lifetime Random", {"lifetime_min": v, "lifetime_max": v})])), system("ok"))
        check("life %r" % v, r["systems"] == 1)
    r = one(system(lists=dict(initializers=[("Lifetime Random", {"lifetime_min": 1e-38, "lifetime_max": 1e-38})],
                              operators=[("Color Fade", {"color_fade": (0, 0, 0, 255)})])), system("ok"))
    check("a tiny life", r["systems"] >= 1)
    r = one(system(max_particles="many"), system(radius="x"), system(color=5), system("ok"))
    check("wrong types", r["systems"] == 1 and r["skipped"] == 3, r["notes"])
    # which files
    sysa, sysb = dmx([system("a")]), dmx([system("b")])
    files = {"particles/a.pcf": sysa, "particles/b.pcf": sysb, "particles/sub/c.pcf": sysb}
    man = 'particles_manifest\n{\n\t"file"\t"!particles/B.pcf"\n\tfile particles/sub/c.pcf // no\n\tfile particles/gone.pcf\n}\n'
    r = grammar(Made(conv, dict(files, **{"maps/surf_made_particles.txt": man.encode()})).run())
    check("the map's list", r["files"] == 1 and "surf_made_b" in r["looks"] and "surf_made_a" not in r["looks"], r)
    r = grammar(Made(conv, files).run())
    check("no list", r["files"] == 3 and r["systems"] == 2, r)
    twice = {"particles/a.pcf": dmx([system("a", radius=1.0)]), "particles/b.pcf": dmx([system("A", radius=2.0)])}
    r = grammar(Made(conv, twice).run())
    check("the later definition", r["systems"] == 1 and "scale 11.3" in r["looks"], r["looks"])
    r = grammar(Made(conv, {"particles/a.pcf": sysa[:-1], "particles/b.pcf": sysb}).run())
    check("one damaged file", r["bad"] == 1 and r["systems"] == 1, r)
    check("nothing", not Made(conv, {}).run()["ok"] and not Made(conv, {"particles/a.pcf": b""}).run()["ok"])
    # limits
    r = one(*[system("s%d" % i) for i in range(5000)], version=5)
    check("many systems", r["systems"] <= 4096 and len(r["looks"]) <= 1 << 20 and r["seconds"] < 1, (r["systems"], r["seconds"]))
    r = one(*[system("s%d" % i, kids=list(range(200))) for i in range(400)], version=5)
    check("many children", len(r["rows"]) <= 2 * 4096 + 1 and r["seconds"] < 1, (len(r["rows"]), r["seconds"]))
    print("made-up files: %d checks passed" % n)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--engine")
    ap.add_argument("--workdir", required=True)
    ap.add_argument("--cc", default="cc")
    ap.add_argument("--lib")
    ap.add_argument("--bsp", action="append", default=[])
    ap.add_argument("--pcf", action="append", default=[])
    ap.add_argument("--content", action="append", default=[])
    ap.add_argument("--verbose", action="store_true")
    args = ap.parse_args()
    if not args.lib and not args.engine:
        ap.error("need --engine or --lib")
    os.makedirs(args.workdir, exist_ok=True)
    conv = Converter(args.lib or build(args.engine, args.workdir, args.cc))
    made_up(conv)
    if args.bsp or args.pcf:
        sys.exit(1 if real(conv, args, args.workdir) else 0)


if __name__ == "__main__":
    main()
