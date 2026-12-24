#!/usr/bin/env python3
"""recpublic: the public copy of a .rec (Lex, 7 Dec 2026: run tags are admin-only).

On a real lobby recording (ftesurf/cfg/test/p492voy.rec, v9): a tagged and an untagged variant, each with the
records sv_timer.qc writes for them, give byte-identical public copies with no tag record; the readers that take
downloaded files read the stored file and both copies alike -- recplot (the site's run page and 3D viewer),
tools/onlinecache.py (the game's Online_RecName and Watch_StageWindow, modelled) and tools/tasplaus.py (tasupd's
checker, runcompare.py's reader). Check display fields, not the evidence counters.

    python3 -E -s surfd/test_recpublic.py
"""
import hashlib
import io
import os
import sys
import tempfile
import tracemalloc

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import onlinecache  # noqa: E402
import recplot  # noqa: E402
import recpublic  # noqa: E402
import tasplaus  # noqa: E402

FIXTURE = os.path.join(HERE, "..", "ftesurf", "cfg", "test", "p492voy.rec")
FAILS = []


def check(what, got, want):
    ok = got == want
    print(("ok    " if ok else "FAIL  ") + what + ("" if ok else "  [got %r, want %r]" % (got, want)))
    if not ok:
        FAILS.append(what)


def variant(src, flags, clock, head, tail, mtr=None):
    """`src` with its header flags, clock (and movetickrate) replaced and `head` / `tail` records added where the
    recorder puts them: the start's before `begin`, the finish's before `inend`, `clockend` before `end`."""
    out = []
    for ln in src.split(b"\n"):
        if ln.startswith(b"flags "):
            ln = b"flags %-10d" % flags
        elif ln.startswith(b"clock "):
            ln = b"clock " + clock
        elif ln.startswith(b"movetickrate ") and mtr is not None:
            ln = b"movetickrate " + mtr
        elif ln == b"begin":
            out += head
        elif ln.startswith(b"inend "):
            out += [t for t in tail if not t.startswith(b"clockend")]
        elif ln.startswith(b"end "):
            out += [t for t in tail if t.startswith(b"clockend")]
        out.append(ln)
    return b"\n".join(out)


def readers(data, rep=4242):
    """What each reader makes of one file."""
    d = tempfile.mkdtemp(prefix="recpublic-")
    path = os.path.join(d, "r.rec")
    with open(path, "wb") as fh:
        fh.write(data)
    try:
        p = recplot.parse(path)
        t = recplot.track(path, ("map", "track", "leg", "startseg", "tickrate", "movetickrate", "momdemo"))
        run = tasplaus.read(path)
        return {"plot": (p["n"], p["t"], p["x"], p["y"], p["z"], p["spd"], p["marks"], p["splits"], p["end"][:4],
                         p["stats"]),
                "track": t.get("rec"), "name": onlinecache.rec_name(path, rep), "windows": onlinecache.windows(path),
                "tasplaus": (len(run.samples), run.end, tasplaus.check(run)["verdict"])}
    finally:
        os.remove(path)
        os.rmdir(d)


def main():
    with open(FIXTURE, "rb") as fh:
        src = fh.read()
    nonce, havepb = 131072, 4
    uncert = 512 | 1024 | 2048 | 4096 | 8192 | 65536 | 524288
    # SV_RecOpen / SV_TimerSlowClock / SV_RecClockEnd: a counted run states `movetickrate <rate>`, `clock counted`,
    # a finish `clk` and `clockend counted`; a sampled one (TF_NOCLOCK: run_movetickrate 0) `movetickrate 0`,
    # `clock sampled`, no `clk`, `clockend sampled`.
    untagged = variant(src, nonce | havepb, b"counted",
                       [b"inprof ok 15 1 0 0 1", b"inguard 1 9 1 0 1"],
                       [b"startlag 0 0.000 0.060", b"mc 900 12 4410 -230 4410 -230 0",
                        b"prof ok", b"clk 2.000 0.050 0.250 66.300 0 0.000 0.012 0.000",
                        b"clockend counted 642 0.011 0"])
    tagged = variant(src, nonce | havepb | uncert | 262144, b"sampled",
                     [b"inprof platform 14 0 0 0 -1", b"inguard 1 8 1 1 2", b"plat 1"],
                     [b"startlag 5 0.075 0.060", b"prof platform", b"plat 1", b"pad 1", b"oldgame 1",
                      b"clockend sampled"], mtr=b"0")
    pu, pt = recpublic.public_bytes(untagged, True), recpublic.public_bytes(tagged, True)
    check("control: the variants differ, and between them hold every dropped record", (untagged != tagged,
          sorted({ln.split()[0] for ln in (tagged + b"\n" + untagged).split(b"\n") if ln.split()} & recpublic.DROP)),
          (True, sorted(recpublic.DROP)))
    check("a tagged and an untagged run's public copies are byte-identical", pt == pu, True)
    check("...and hold no tag record", sorted({ln.split()[0] for ln in pt.split(b"\n") if ln.split()}
                                             & recpublic.DROP), [])
    head = pt.split(b"\nbegin\n")[0].split(b"\n")
    check("...their flags keep only the public bits, at the line's width",
          [ln for ln in head if ln.startswith(b"flags")], [b"flags 0         "])
    check("...and their clock reads counted, the sampled run's movetickrate 0 as its tickrate",
          [ln for ln in head if ln.split()[:1] in ([b"clock"], [b"movetickrate"], [b"tickrate"])],
          [b"tickrate 0.015", b"movetickrate 0.015", b"clock counted"])
    check("control: the sampled variant's stored header says movetickrate 0 and no clk",
          ([ln for ln in tagged.split(b"\n") if ln.startswith(b"movetickrate")],
           any(ln.startswith(b"clk ") for ln in tagged.split(b"\n"))), ([b"movetickrate 0"], False))

    def poses(data):
        return [line.split() for line in data.splitlines() if line[:1] and line[:1] in b"-0123456789"]

    before, after = poses(src), poses(pt)
    check("control: real commands, seeds and non-digital sample moves", (src.count(b"\nin ") > 1000,
          b"\nseed " in src, any(abs(float(v)) > 1 for row in before for v in row[11:14])), (True, True, True))
    check("all pose times, positions, angles, flags, keys and normals survive in order",
          [r[:11] + r[14:] for r in before] == [r[:11] + r[14:] for r in after], True)
    check("every sample direction becomes a sign", [r[11:14] for r in after] == [
          [str((float(v) > 0) - (float(v) < 0)).encode() for v in r[11:14]] for r in before], True)
    check("real recording: no command or seed rows", {ln.split()[0] for ln in pt.splitlines() if ln.split()}
          & set(b"in fzin inend instart pe pm seed zseed nonce".split()), set())
    check("an import keeps its clock (a KSF/Momentum demo's sampled clock is not a tag)",
          [ln for ln in recpublic.public_bytes(tagged, False).split(b"\n")
           if ln.split()[:1] in ([b"clock"], [b"movetickrate"])], [b"movetickrate 0", b"clock sampled"])
    slice_ = b"FTESURF-REC 5\nmap m\ntrack 0\nstartseg 1\nleg 2\ntickrate 0.015\nmovetickrate 0\nclock sampled\nflags 64\nbegin \n"
    check("a stage slice keeps its clock (sampled for viewing seconds too); an unpadded flags stays unpadded;"
          " `begin ` ends the header", recpublic.public_bytes(slice_ + b"flags 512\n", True),
          b"FTESURF-REC 5\nmap m\ntrack 0\nstartseg 1\nleg 2\ntickrate 0.015\nmovetickrate 0.015\nclock sampled\n"
          b"flags 0\nmoves keys\nbegin \n")
    check("size() is the copy's length, read from a file object", recpublic.size(io.BytesIO(tagged), True), len(pt))
    crlf = tagged.replace(b"\n", b"\r\n")
    check("CRLF lines keep their terminator", recpublic.public_bytes(crlf, True), pu.replace(b"\n", b"\r\n"))
    check("an invalid pose width, unknown warp or disguised command cannot pass as a display record",
          recpublic.public_bytes(b"begin\n1 2 3 4 5 6 7 8 9 10 11 12 13\nwarp 1 2 future 1 2 3 4 5 6\n"
                                 b"  in 1 2 3 4 5 6\n\tfzin 1 2 3 4 5 6\n", True), b"moves keys\nbegin\n")
    check("a header flags value that is not a number is left out",
          recpublic.public_bytes(b"FTESURF-REC 9\nflags 12x\nbegin\nend 1 0\n", True), b"FTESURF-REC 9\nmoves keys\nbegin\nend 1 0\n")
    check("no flags after begin", recpublic.public_bytes(b"begin\nflags 512\n", True), b"moves keys\nbegin\n")
    hdr = (b"FTESURF-REC 14\nmap surf_example\nmapcrc 42ab\nowner ^3A  B\nrunid r-1\nflags 0\n"
           b"pmpin pmsrcver=24 gravity=800 airaccelerate=150 maxspeed=320 maxairspeed=30 physmode=2 viewheight=64 duckviewheight=47")
    pose = b"-0.001 1 2 3 4 5 6 7 8 17 9 450 -2e2 -0.0 0.1 -0.2 0.3"
    events = (b"board 0.1 1 2 3 4 5 6 7\ncp 1 2\nstage 1 3\nrestart 1 4\nstagestart 1 5\nstagepost 1 2 3\n"
              b"stagepost 2 3\nresume 3 6\nretry 7\ntakeover 7 A  B\nghost 1 8\nsplit 1 9\nabandon 9\n")
    private = b"".join(k + b" 123456 secret\n" for k in
                       b"in fzin seed zseed pm pe cseq savejoin cmdseq tickinput anglecause hold pause session "
                       b"inend instart nonce startjit viewclock parkclock future".split())
    data = (hdr + b" future=secret gravity=nan\n" + private + b"begin\n" + private + pose + b"\n" + events
            + b"ride 123 456 arm 0 0 1\nwarp 123 456 8 tele 1 2 3 4 5 6 1\nwarp 123 456 lift 1 2 3 4 5 6\n"
            b"portal 123 456 1 1 2 3 4 5 6\nspec 0 2 123 0.02 1 2 3 4 5 6 1 9 leave\nend 9 1 1 1 123456 2 3 4 5 6")
    expected = (hdr + b"\nmoves keys\nbegin\n" + pose.replace(b"450 -2e2 -0.0", b"1 -1 0") + b"\n" + events
                + b"ride 0 0 arm 0 0 1\nwarp 0 0 0 tele 1 2 3 4 5 6 1\nwarp 0 0 lift 1 2 3 4 5 6\n"
                b"portal 0 0 1 1 2 3 4 5 6\nspec 0 2 0 0 1 2 3 4 5 6 1 9 leave\nend 9 1 1 1")
    check("native display grammar, including stage/retry, HUD, eye heights and event positions",
          recpublic.public_bytes(data, True), expected)
    check("imports keep their own grammar and moves", recpublic.public_bytes(data, False), data)
    bad = (b"owner bad\rin secret\nflags 7 extra\n flags 512\nclock sampled secret\nmap bad\x00name\nbegin\n" + pose + b" secret\n"
           + pose.replace(b"450", b"nan") + b"\n" + pose.replace(b"450", b"1e500") + b"\n"
           b"stage 1 2 secret\nride 1\nend 1 secret\nretry 2\n")
    with open(os.path.join(os.path.dirname(FIXTURE), "p545graphgap.rec"), "rb") as fh:
        gap = fh.read()
    check("the graph fixture keeps its retry break, not the extra field",
          recpublic.public_bytes(gap, True), gap.replace(b"retry 5 1", b"retry 5").replace(b'begin\n', b'moves keys\nbegin\n'))
    check("preserve valid poses and finish; neutralize non-finite moves and omit suffixes",
          recpublic.public_bytes(bad, True), b"moves keys\nbegin\n"
          + pose.replace(b"450 -2e2 -0.0", b"1 -1 0") + b"\n"
          + (pose.replace(b"450 -2e2 -0.0", b"0 -1 0") + b"\n") * 2 + b"end 1\nretry 2\n")
    for field in range(7):
        broken = pose.split()
        broken[field] = b'nan'
        check('invalid time/position/velocity rejected at column %d' % field,
              recpublic.public_bytes(b'begin\n' + b' '.join(broken) + b'\n', True), b'moves keys\nbegin\n')
    hd = {"tickrate": "0.01", "leg": "0"}
    check("head_value: flags masked, plat/prof/inprof left out, own sampled clock counted, an import's or a stage"
          " slice's kept, movetickrate 0 as the tickrate",
          (recpublic.head_value("flags", "407044  ", True), recpublic.head_value("plat", "1", True),
           recpublic.head_value("inprof", "ok 1", True), recpublic.head_value("clock", "sampled", True, hd),
           recpublic.head_value("clock", "sampled", False, hd), recpublic.head_value("clock", "sampled", True,
                                                                                 {"leg": "3"}),
           recpublic.head_value("movetickrate", "0", True, hd), recpublic.head_value("movetickrate", "0", False, hd),
           recpublic.head_value("movetickrate", "0.01", True, hd), recpublic.head_value("map", "surf_x", True)),
          ("0", None, None, "counted", "sampled", "sampled", "0.01", "0", "0.01", "surf_x"))
    longrec = (b"FTESURF-REC 9\nflags " + b"5" * 3 + b" " * 9000 + b"\nbegin\n" + b"plat " + b"1 " * 4000000 + b"\n"
               + b"in " + b"7 " * 4000000 + b"\nend 1 0\n")
    tracemalloc.start()
    got = recpublic.size(io.BytesIO(longrec), True)
    peak = tracemalloc.get_traced_memory()[1]
    tracemalloc.stop()
    out = recpublic.public_bytes(longrec, True)
    check("overlong lines discarded in full with bounded memory", (got == len(out), out, peak < (1 << 20)),
          (True, b"FTESURF-REC 9\nmoves keys\nbegin\nend 1 0\n", True))
    # A slowed packet changes carry halfway through a stretch. Only its three
    # first poses use the modal value; the following two and their boards move.
    ident = b'0123456789abcdef' * 2
    check('only the opaque local camera association is projected',
          recpublic.public_bytes(b'nonce ' + ident + b'\nviewkey bogus\nnonce ../bad\nbegin\n', True),
          b'viewkey ' + hashlib.sha256(b'WOS-view-v1:' + ident).hexdigest().encode() + b'\nmoves keys\nbegin\n')
    check('imported display capabilities survive without arbitrary suffixes',
          recpublic.public_bytes(b'foreign ksf private\nksfdemo 2 93 615 FW secret\nksfground 0\n'
                                 b'momdemo private\nmomquality 1 2 suffix\ndemodata 0\nbegin\nend 42 1.0 0.0 0 secret\n', True),
          b'foreign ksf\nksfdemo 2 93 615 FW\nksfground 0\nmomdemo 1\nmomquality 1 2\ndemodata 0\n'
          b'moves keys\nbegin\nend 42 1 0 0\n')
    # A TAS upload may name any source; what follows the name (a hash, an account id) stays private.
    check('an import from any other game keeps its label, never the rest of the line',
          [recpublic.public_bytes(b'foreign ' + rest + b'\nbegin\n', True) for rest in
           (b'othergame', b'othergame 0123abcd 76561198000000001', b'momentum 0123abcd 0 0', b'bad\xffname x',
            b'n' * 129 + b' x', b'')],
          [b'foreign othergame\nmoves keys\nbegin\n', b'foreign othergame\nmoves keys\nbegin\n',
           b'foreign momentum\nmoves keys\nbegin\n'] + [b'moves keys\nbegin\n'] * 3)
    hdr = b'FTESURF-REC 14\ntickrate 0.015\nflags 4194304\nmoves recorded\nbegin\n'
    def row(t, c):
        return (b'board %s 1 0 0 1 100 10 0\n%s 1 2 3 4 5 6 7 8 0 0 300 -50 0\nin 0 2 %s 0 0 0 0 0 0 4 0\n'
                % (t, t, c))
    timed = b''.join(row(t, c) for t, c in [(b'0.0000', b'0'), (b'0.0150', b'0'), (b'0.0300', b'0'),
                                            (b'0.0500', b'.005'), (b'0.0650', b'.005')])
    sample = hdr + timed + b'retry 5\n' + row(b'0.0700', b'.010') + b'end 6\n'
    display = recpublic.public_bytes(sample, True)
    check('TAS times and boards change together; no commands or carry published',
          [ln.split()[1] for ln in display.splitlines() if ln.startswith(b'board ')],
          [b'0.0000', b'0.0150', b'0.0300', b'0.0450', b'0.0600', b'0.0700'])
    check('corrected pose; one audio marker; idempotent public copy',
          (b'\n0.0450 1 ' in display, b'\nin ' not in display, display.count(b'moves keys'),
           b'moves recorded' not in display, recpublic.public_bytes(display, True)==display),
          (True, True, 1, True, True))
    check('non-TAS times unchanged', b'\n0.0500 ' in recpublic.public_bytes(sample.replace(b'4194304', b'0'), True), True)
    check('chunks() joins pieces to CHUNK-sized writes, the same bytes',
          (b"".join(recpublic.chunks(io.BytesIO(tagged), True)) == pt,
           max(len(c) for c in recpublic.chunks(io.BytesIO(longrec), True)) <= recpublic.CHUNK + recpublic.PREFIX),
          (True, True))
    check("PUBLIC_FLAGS: FS_RunClass's bits and the helped/multi-session/spectate markers, nothing else",
          sorted(b for b in range(24) if recpublic.PUBLIC_FLAGS & (1 << b)), [0, 3, 7, 8, 14, 15, 20, 22, 23])
    stored, ru, rt, rs = readers(src), readers(pu), readers(pt), readers(tagged)
    for k in ("plot", "track", "name", "windows", "tasplaus"):
        check("reader %s: the stored file and both public copies read alike" % k, (ru[k] == stored[k],
              rt[k] == stored[k]), (True, True))
    # the sampled run's own stored file (movetickrate 0, so every reader falls back to the tickrate) against its copy
    # (movetickrate = that tickrate): the same rate, so the same timing
    rs["track"] = rs["track"].split("\nbegin\n", 1)[1]
    st = dict(stored, track=stored["track"].split("\nbegin\n", 1)[1])
    check("readers: the sampled run's stored file plays as its public copy (movetickrate 0 vs its tickrate)",
          {k: rs[k] == st[k] for k in rs}, {k: True for k in rs})
    check("control: the readers read something", (stored["plot"][0] > 1000, stored["name"] not in ("", None),
                                                  stored["tasplaus"][0] > 1000), (True, True, True))
    print("%d failed" % len(FAILS))
    sys.exit(1 if FAILS else 0)


if __name__ == "__main__":
    main()
