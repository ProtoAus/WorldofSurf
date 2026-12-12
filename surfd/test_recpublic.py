#!/usr/bin/env python3
"""recpublic: the public copy of a .rec (Lex, 7 Dec 2026: run tags are admin-only).

On a real lobby recording (ftesurf/cfg/test/p492voy.rec, v9): a tagged and an untagged variant, each with the
records sv_timer.qc writes for them, give byte-identical public copies with no tag record; the readers that take
downloaded files read the stored file and both copies alike -- recplot (the site's run page and 3D viewer),
tools/onlinecache.py (the game's Online_RecName and Watch_StageWindow, modelled) and tools/tasplaus.py (tasupd's
checker, runcompare.py's reader).  P2292: `in`/`fzin` move values are normalised to the client range (+-450) on
our own recordings.

    python3 -E -s surfd/test_recpublic.py
"""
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
        return {"plot": (p["n"], p["t"], p["x"], p["y"], p["z"], p["spd"], p["marks"], p["splits"], p["end"],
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
    kept = [ln for ln in src.split(b"\n") if ln.split()[:1] not in ([b"mc"], [b"startlag"])]
    check("control: the stored fixture has mc records", len(kept) < len(src.split(b"\n")), True)
    check("the stored fixture's copy differs from it only in its flags (NONCE|NOJOURNAL|HAVEPB -> 0) and its"
          " dropped mc/startlag records",
          [(a, b) for a, b in zip(kept, recpublic.public_bytes(src, True).split(b"\n")) if a != b]
          + [len(kept) - len(recpublic.public_bytes(src, True).split(b"\n"))],
          [(b"flags 131588    ", b"flags 0         "), 0])
    check("an import keeps its clock (a KSF/Momentum demo's sampled clock is not a tag)",
          [ln for ln in recpublic.public_bytes(tagged, False).split(b"\n")
           if ln.split()[:1] in ([b"clock"], [b"movetickrate"])], [b"movetickrate 0", b"clock sampled"])
    slice_ = b"FTESURF-REC 5\nmap m\ntrack 0\nstartseg 1\nleg 2\ntickrate 0.015\nmovetickrate 0\nclock sampled\nflags 64\nbegin \n"
    check("a stage slice keeps its clock (sampled for viewing seconds too); an unpadded flags stays unpadded;"
          " `begin ` ends the header", recpublic.public_bytes(slice_ + b"flags 512\n", True),
          b"FTESURF-REC 5\nmap m\ntrack 0\nstartseg 1\nleg 2\ntickrate 0.015\nmovetickrate 0.015\nclock sampled\n"
          b"flags 0\nbegin \nflags 512\n")
    check("size() is the copy's length, read from a file object", recpublic.size(io.BytesIO(tagged), True), len(pt))
    crlf = tagged.replace(b"\n", b"\r\n")
    check("CRLF lines keep their terminator", recpublic.public_bytes(crlf, True), pu.replace(b"\n", b"\r\n"))
    check("a header flags value that is not a number is left out",
          recpublic.public_bytes(b"FTESURF-REC 9\nflags 12x\nbegin\nend 1 0\n", True), b"FTESURF-REC 9\nbegin\nend 1 0\n")
    check("a `flags` record after begin is not touched (only the header has one)",
          recpublic.public_bytes(b"begin\nflags 512\n", True), b"begin\nflags 512\n")
    # P2292: `in`/`fzin` move values are normalised to the client range on our own recordings; a row in it is kept.
    inrec = (b"FTESURF-REC 14\nflags 0         \nbegin\nin 1 2 0.000000001 450 -450 0 1.5 2 3 1 0\n"
             b"in 1 3 0 450 -2325 451.5 1 2 3 1 8\nfzin 1 4 0  -1067   10 9e9 0 0 0 0 0\r\n"
             b"in 1 5 0 nan -inf 7\ninend 5 0\n0.1 1 2 3 4 5 6 7 8 1 0\n")
    check("in/fzin move values are normalised to +-450, every other byte as it was (spacing, CRLF, other columns)",
          recpublic.public_bytes(inrec, True),
          b"FTESURF-REC 14\nflags 0         \nbegin\nin 1 2 0.000000001 450 -450 0 1.5 2 3 1 0\n"
          b"in 1 3 0 450 -450 450 1 2 3 1 8\nfzin 1 4 0  -450   10 450 0 0 0 0 0\r\nin 1 5 0 nan -450 7\n"
          b"inend 5 0\n0.1 1 2 3 4 5 6 7 8 1 0\n")
    check("...an import's rows are not touched", recpublic.public_bytes(inrec, False), inrec)
    honest = b"\n".join(ln for ln in src.split(b"\n") if ln.split()[:1] in ([b"in"], [b"fzin"]))
    check("control: the stored fixture has in rows, all within 450",
          (honest.count(b"\n") > 1000, max(abs(float(t)) for ln in honest.split(b"\n") for t in ln.split()[4:7])
           <= 450), (True, True))
    check("...so its rows are byte-identical in the copy", recpublic.public_bytes(honest + b"\n", True), honest + b"\n")
    over = b"begin\nin 1 2 0 999 " + b"7 " * 3000 + b"\nin " + b"1" * 5000 + b" 2 3 999 0 0 0\nend 1 0\n"
    out = recpublic.public_bytes(over, True)
    check("a long in row is clamped from its first piece; one whose move values do not end in it is left out",
          (out.startswith(b"begin\nin 1 2 0 450 7 7 "), out.endswith(b"7 \nend 1 0\n"), b"999" in out,
           recpublic.size(io.BytesIO(over), True) == len(out)), (True, True, False, True))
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
    check("an 8 MB line is judged from its first PREFIX bytes: a dropped one goes, a body one passes whole, a long"
          " header flags line goes; memory stays bounded", (got == len(out), out[:30], out.endswith(b"7 \nend 1 0\n"),
          len(out) == len(b"FTESURF-REC 9\nbegin\nin \nend 1 0\n") + 8000000, peak < (1 << 20)),
          (True, b"FTESURF-REC 9\nbegin\nin 7 7 7 7", True, True, True))
    check("chunks() joins pieces to CHUNK-sized writes, the same bytes",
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
