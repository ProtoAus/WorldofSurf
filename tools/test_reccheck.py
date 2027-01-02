#!/usr/bin/env python3
"""
test_reccheck.py -- the falsifier for reccheck.py's build-82 input trace (v6).

    python3 test_reccheck.py

WHY THIS EXISTS.  reccheck.py passing every file in data/runs proves nothing on
its own: a checker that always says "ok" also passes every clean file.  What has
to be shown is that each new check FAILS on the thing it claims to catch, and
that it stays QUIET on the legitimate shapes that look similar -- of which v6 has
two that a careless check would fault, and both are here.

BUILT FROM THE GRAMMAR, NOT FROM THE WRITER, which is the rule reccheck.py itself
is written under and the reason it has caught anything.  The recording below is
assembled from the block comment over SV_RecOpen in src/server/sv_timer.qc and
from nothing else; it never reads a real .rec, so this file runs on a fresh clone
with an empty data/ and keeps working when the recorder is rewritten.  If the two
ever disagree, that disagreement is the finding.

NOTHING HERE IS WRITTEN UNDER data/.  Everything lands in a temporary directory
and is removed, so no synthetic file can be mistaken for a run somebody made.
"""
import math
import random
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
# $RECCHECK runs the suite against another copy (the pre-patch control).
RECCHECK = os.environ.get("RECCHECK") or os.path.join(HERE, "reccheck.py")

CHECKS = 0
FAILED = []


def check(cond, what):
    global CHECKS
    CHECKS += 1
    if not cond:
        FAILED.append(what)
        print("  FAIL  %s" % what)
    else:
        print("  ok    %s" % what)


# ---------------------------------------------------------------------------
# A v6 recording, assembled from the grammar.
#
# THE NUMBERS ARE CHOSEN TO BE UNREMARKABLE, deliberately: the point of the
# control is that a mutation is the only thing that can fault it, so the base
# must not be sitting on any boundary.  One tick is 0.01 s; the mover advances
# one or two ticks per command, which is what a ~62 Hz client against a 100 Hz
# mover actually produces; the carry oscillates inside [0, 0.01) as it must.
# ---------------------------------------------------------------------------
TICK = 0.01
HORIZON = 606           # run_movetick when the recording opened
PAD = 4                 # pre-start padding samples, t < 0
PACKETS = 40
# One 16-bit wire quantum, the unit `sweep` counts in (protocol.h:1496).
QUANTUM = 360.0 / 65536.0
# v9: a pin with an exponent-form value, as %.9g prints one.
PIN = "pmsrcver=1 gravity=800 maxspeed=320 ticrate=0.00999999978 bounce=1e-05"


def build(instart=True, inputs=True, ver=9, startjit=None, warps=(),
          rides=(), inend=True, pmpin=True, seed=True, pms=(), pes=(),
          portals=(), sessions=(), sweep=0.0, packets=None, cmdseq=None):
    """-> list of lines.  A finished, well-formed recording, v9 by default.

    BUILD 87 (v9): `pmpin`/`seed` default on (off below v9); a `warp` may carry a
    fourth item, its <row>, defaulting to its pk (one `in` row per packet here);
    `pms` is (pk, row), `pes` (pk, row, crc), `portals` (pk, row, n), all
    appended after the packet loop, so every row they name is already written.

    BUILD 83: `ver` EXISTS SO THE TRAILER WIDTH IS DERIVED AND NEVER TYPED.  v6
    ends with five fields and v7 with six, and the fixtures below used to reach
    into that line by position -- `l.split()[5]` was the last field, and the
    moment a sixth was appended the same expression silently DROPPED it.  The
    test then failed on trailer WIDTH while claiming to be about the input
    count, which is a failure that reports the wrong cause: exactly the class of
    bug this suite exists to catch, one level up, in the suite itself.

    `startjit` is None (no key) or a 4-tuple; `warps` is a sequence of
    (pk, mt, kind) inserted into the body in order.

    BUILD 85: `rides` is a sequence of (pk, mt, what, bx, by, bz); `inend`
    defaults ON because v8 writes it whenever the trace exists, so a fixture
    without one would fault for a reason it is not about.

    PATCH 364 (v10): `sessions` is a sequence of (after_pk, new_mt, why): after
    that packet the builder writes `pause`, `session` and (with the pin) a
    `seed`, and the rows go on from new_mt.  A drop/rotate/server reason sets
    TF_MULTISESSION; the trailer gains <sessions>.
    """
    L = ["FTESURF-REC %d" % ver,
         "map bhop_eazy",
         "track 0",
         "startseg 0",
         "leg 0",
         "tickrate %g" % TICK,
         "movetickrate %g" % TICK,
         "clock counted",
         "owner Nobody",
         "runid 20260914-000000-0",
         "mapcrc 676de275",
         "zonesrc online",
         "zonecrc c50cfd70",
         "zonerule 1 1 0"]
    if instart:
        L.append("instart %d %d" % (HORIZON, HORIZON))
    if startjit is not None:
        L.append("startjit %g %g %g %g" % tuple(startjit))
    ms = any(w in ("drop", "rotate", "server") for _p, _m, w in sessions)
    L.append("flags %d" % (16384 if ms else 0))
    v9 = ver >= 9
    if v9 and pmpin:
        L.append("pmpin " + PIN)
    if cmdseq is not None:
        L.append("cmdseq 1")            # P1613: `cseq <cmdseq>` before the first `in` row, then one a row
    L.append("begin")
    if v9 and seed:
        L.append("seed 0 0 64 0 0 0 0 ducked=0 ducktime=0 msec_carry=0.003")

    def sample(t):
        # t ox oy oz  vx vy vz  pit yaw  fl keys  fwd side up  nx ny nz
        #
        # fl 0 -- AIRBORNE, and that is not laziness.  fl bit 1 (onground) with
        # an all-zero normal draws reccheck's "grounded with no plane recorded"
        # note, and a control that emits notes makes the note arms below
        # ambiguous.  keys 0 with an all-zero movement triple is the only pair
        # that satisfies the mask/movement agreement check for a still player.
        return ("%.4f 0.00 0.00 64.00 0.00 0.00 0.00 0.0 90.0 "
                "0 0 0 0 0 0.0000 0.0000 0.0000" % t)

    for i in range(PAD):
        L.append(sample(-(PAD - i) * TICK))

    mt, carry, n_in, n_sess = HORIZON, 0.003, 0, 0
    np_ = PACKETS if packets is None else packets
    for pk in range(np_):
        if inputs:
            # `sweep` turns the camera, in whole 16-bit quanta so the
            # off-grid arm above stays clean: the angle cross-check divides by
            # the tick's own sweep, so a fixture that never turns is BLIND and
            # cannot tell a matching sidecar from any other.
            yaw = 90.0 + n_in * sweep * QUANTUM
            if cmdseq is not None and n_in == 0:
                L.append("cseq %d" % cmdseq)      # as the recorder: just before the first `in` row
            if v9:
                L.append("in %d %d %.9g 0 0 0 0.0000 %.4f 0.0000 0 0" %
                         (pk, mt, carry, yaw))
            else:
                L.append("in %d %d %.5f 0 0 0 0.0000 %.4f 0.0000 0" %
                         (pk, mt, carry, yaw))
            n_in += 1
            carry += 0.016 - TICK * (2 if carry + 0.016 >= 2 * TICK else 1)
            mt += 2 if carry < 0.003 else 1
            carry = round(carry % TICK, 5)
        L.append(sample(pk * TICK))
        for spk, smt, why in sessions:
            if spk == pk:
                L.append("pause %d %.9g %d %s" % (mt, carry, pk + 1, why))
                L.append("session %d %d %.9g %d" % (n_sess + 2, smt, carry, pk + 1))
                if v9 and seed:
                    L.append("seed 0 0 64 0 0 0 0 ducked=0 ducktime=0 msec_carry=0.003")
                mt = smt
                n_sess += 1

    # Build 83.  Appended AFTER the loop so a fixture can state them without
    # having to model the interleave; `warp` is not per-packet and the grammar
    # imposes no position on it beyond being in the body.
    for w in warps:
        if v9:
            wrow = w[3] if len(w) > 3 else w[0]
            L.append("warp %d %d %d %s 0 0 64 0 0 0 0"
                     % (w[0], w[1], wrow, w[2]))
        else:
            L.append("warp %d %d %s 0.00 0.00 64.00 0.00 0.00 0.00"
                     % tuple(w[:3]))

    # Build 85, appended after the warps for the same reason: the grammar imposes
    # no position on a `ride` beyond being in the body, and modelling the real
    # interleave would tie every fixture to the packet loop's arithmetic.
    for rd in rides:
        L.append(("ride %d %d %s %.9g %.9g %.9g" if v9 else
                  "ride %d %d %s %.2f %.2f %.2f") % tuple(rd))

    for ppk, prow in pms:
        L.append("pm %d %d %s" % (ppk, prow, PIN))
    for ppk, prow, crc in pes:
        L.append("pe %d %d %d" % (ppk, prow, crc))
    for ppk, prow, n in portals:
        L.append("portal %d %d %d 0 0 64 0 0 0" % (ppk, prow, n))

    # Build 85.  Before the trailer, where SV_RecClose writes it, and gated on
    # the trace as `instart` is -- one without the other means TRUNCATED.
    if ver >= 8 and inend and inputs:
        L.append(("inend %d %.9g" if v9 else "inend %d %.5f") % (mt, carry))

    tail = [np_, PAD + np_, PAD, 0]
    if ver >= 6:
        tail.append(n_in)            # <inputs>, build 82
    if ver >= 7:
        tail.append(len(warps))      # <warps>, build 83
    if ver >= 8:
        tail.append(len(rides))      # <rides>, build 85
    if v9:
        tail += [len(pms), len(pes), len(portals)]   # build 87
    if ver >= 10:
        tail.append(n_sess)                          # Patch 364
    L.append("end " + " ".join(str(x) for x in tail))
    return L


# The trailer's fields BY NAME, so a fixture never reaches into it by position.
# See build()'s docstring for what that cost the first time.
END_FIELD = {"ticks": 1, "samples": 2, "padding": 3, "cp": 4,
             "inputs": 5, "warps": 6, "rides": 7,
             "pms": 8, "pes": 9, "portals": 10, "sessions": 11, "clocks": 12}


def bump_end(lines, field, delta=1):
    """Add `delta` to one named field of the `end` record."""
    ix = [i for i, l in enumerate(lines) if l.startswith("end ")][0]
    f = lines[ix].split()
    n = END_FIELD[field]
    if n >= len(f):
        raise AssertionError(
            "the trailer in this fixture has no %r field (%d tokens): %r"
            % (field, len(f), lines[ix]))
    f[n] = str(int(f[n]) + delta)
    lines = list(lines)
    lines[ix] = " ".join(f)
    return lines


def view_for(lines, rot=0.0, lo=0.0, hi=1.0, dense=1, dense_lo=0.0,
             dense_hi=1.0, nan_at=None, shift=0):
    """A sidecar that agrees with `lines`, optionally rotated over a window.

    BUILT FROM THE RECORDING'S OWN ROWS, which is the only way an arm for this
    check can be honest: the thing under test is whether the two files describe
    one run, so the control has to be a sidecar that genuinely does.  Frames are
    written at %.2f exactly as Rec_ViewSample does, so the residual the checker
    sees here is the same print rounding it sees on a real pair.

    ONE FRAME PER MOVE by default, which is the WORST case for the sweep rule
    -- a real client renders several per tick and the checker takes the best of
    them -- and the BEST case for the one-frame rule, which only has something
    to say about a tick that held exactly one.  `dense` writes that many frames
    per tick instead, which is what a client above the mover rate produces and
    what takes the one-frame rule's coverage to nothing.

    `shift` moves the whole tick column, which is what a PING does to a real
    sidecar: the column is a server stat the client reads out of the last
    snapshot it got, so on a connection it LAGS the recording by the round trip
    and reads LOWER -- a negative shift.  CLAMPED AT ZERO, because that is the
    honest shape: `SV_TimerTicks` never returns a negative, so a lagging client
    pins its clock at 0 until the first post-gate snapshot arrives rather than
    counting backwards.  A sidecar that does count backwards is a forgery and
    reccheck faults it as one.  `dense_lo`/`dense_hi` put the extra frames over a WINDOW rather than the
    whole file, which is the shape a forger wants: leave the honest stretch at
    one frame a tick so the rule arms on it, and pad the stretch you are lying
    about so it is never examined.  `nan_at` puts a NaN in one row's tick
    column -- the same file, one token different.
    """
    rows = [l.split() for l in lines if l.startswith("in ")]
    ticks = [int(f[2]) - HORIZON for f in rows]
    # The trailer's tick count is the sidecar's ceiling: check_view faults a
    # .view that runs past the recording, and that is a different finding.
    end = [l.split() for l in lines if l.startswith("end ")]
    top = int(end[0][1]) if end else max(ticks)
    # The command column is the move's row number from 1000 (cl.movesequence counts commands; build(cmdseq=1000)).
    keep = [(tk, f, j) for j, (tk, f) in enumerate(zip(ticks, rows)) if 0 <= tk <= top]
    out = ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"]
    n = len(keep)
    for i, (tk, f, j) in enumerate(keep):
        yaw = float(f[8])
        if lo * n <= i < hi * n:
            yaw = ((yaw + rot) + 180.0) % 360.0 - 180.0
        d = dense if dense_lo * n <= i < dense_hi * n else 1
        for k in range(d):
            col = "nan" if (nan_at is not None and i == nan_at and k == 0) \
                else "%d" % max(0, tk + shift)
            out.append("%.4f %d %s %.2f %.2f 0"
                       % (10.0 + (tk + k / float(d)) * TICK,
                          1000 + j, col, float(f[7]), yaw))
    return out


def run(lines, name="t.rec", view=None, report=False):
    """-> (faults, notes), optionally with the complete reader report."""
    d = tempfile.mkdtemp(prefix="reccheck_t")
    try:
        p = os.path.join(d, name)
        with open(p, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        if view is not None:
            with open(os.path.splitext(p)[0] + ".view", "w", encoding="utf-8") as f:
                f.write("\n".join(view) + "\n")
        proc = subprocess.run([sys.executable, "-X", "utf8", RECCHECK, "-v", p],
                              capture_output=True, text=True, encoding="utf-8")
        if (proc.returncode not in (0, 1) or "Traceback" in proc.stderr
                or "file(s) checked" not in proc.stdout):
            raise AssertionError("reader did not complete: %s\n%s" % (proc.stdout, proc.stderr))
        out = proc.stdout
        faults = [l.strip()[2:] for l in out.splitlines()
                  if l.strip().startswith("! ")]
        notes = [l.strip()[2:] for l in out.splitlines()
                 if l.strip().startswith("- ")]
        return (faults, notes, out) if report else (faults, notes)
    finally:
        shutil.rmtree(d, ignore_errors=True)


def row(lines, which=10, **kw):
    """Mutate the `which`-th `in` row in place.  Field names per the grammar."""
    ix = [i for i, l in enumerate(lines) if l.startswith("in ")][which]
    f = lines[ix].split()
    for k, v in kw.items():
        f[{"pk": 1, "mt": 2, "carry": 3, "fwd": 4, "pit": 7,
           "yaw": 8, "bt": 10, "fl": 11}[k]] = str(v)
    lines[ix] = " ".join(f)
    return lines


def edit(lines, kind, pos, value, which=0):
    """Set token `pos` (keyword = 0) of the `which`-th `kind` line; kind
    "sample" picks sample lines."""
    ix = [i for i, l in enumerate(lines)
          if (l[:1].isdigit() or l[:1] == "-" if kind == "sample"
              else l.split()[0] == kind)][which]
    f = lines[ix].split()
    f[pos] = str(value)
    lines = list(lines)
    lines[ix] = " ".join(f)
    return lines


def after_row(lines, which, text):
    """Insert `text` directly after the `which`-th `in` row."""
    ix = [i for i, l in enumerate(lines) if l.startswith("in ")][which]
    return lines[:ix + 1] + [text] + lines[ix + 1:]


def ok_clean(lines, what):
    """Assert a fixture produces NO faults, and print them when it does.

    Build 83.  The pattern was already written inline twice; a version bump adds
    a third and a fourth, and a compatibility claim that is only ever asserted in
    prose is the thing this file exists to replace.
    """
    f, _ = run(lines)
    check(not f, what)
    if f:
        print("        %s" % f)


def head(lines, key, value):
    """Replace a header key, or remove it when value is None."""
    ix = [i for i, l in enumerate(lines) if l.split()[0] == key][0]
    if value is None:
        lines.pop(ix)
    else:
        lines[ix] = "%s %s" % (key, value)
    return lines


def faults_with(lines, want, what):
    f, _ = run(lines)
    check(any(want in x for x in f), what)
    if not any(want in x for x in f):
        print("        got: %s" % (f or "NO FAULT"))


def notes_with(lines, want, what):
    f, n = run(lines)
    check(not f and any(want in x for x in n), what)
    if f or not any(want in x for x in n):
        print("        faults=%s notes=%s" % (f, n))


# ---------------------------------------------------------------------------


def case_control():
    """THE ARM EVERY OTHER ARM RESTS ON.  Without it, "the checker faulted"
    says nothing about whether the mutation is what it faulted on."""
    f, n = run(build())
    check(not f, "a well-formed v9 recording passes with 0 faults")
    if f:
        print("        %s" % f)
    check(not n, "and emits no notes, so the note arms below are unambiguous")
    if n:
        print("        %s" % n)


def case_no_horizon():
    """Rows without a key.  A FAULT: the rows are meaningless without a
    horizon, because a reader cannot tell whether the trace starts at the run's
    start or somewhere after it."""
    faults_with(head(build(), "instart", None),
                "no 'instart' key",
                "'in' rows with no instart key are a fault")


def case_horizon_without_rows():
    """The other direction, and it is NOT a fault.  A key with no rows is what a
    recording that opened and closed inside one packet would look like; faulting
    it would assert something about the engine's packet scheduling that this
    tool has no business asserting."""
    f, n = run(build(inputs=False))
    check(not f, "instart with no rows is not a fault")
    check(any("no 'in' records" in x for x in n),
          "instart with no rows is a note")
    if f:
        print("        %s" % f)


def case_trailer_width():
    """Each rung DEMANDS its own width; one short is a fault.

    BUILD 85: every rung names its version explicitly now.  The v7 arm used to
    build the default and assert "in a v7 file", true only while the default was
    7 -- so the v8 bump made it fail about v8 while claiming to be about v7.
    """
    for ver, want in ((6, 5), (7, 6), (8, 7), (9, 10)):
        b = [l if not l.startswith("end ") else " ".join(l.split()[:want])
             for l in build(ver=ver)]
        faults_with(b, "'end' takes %d fields in a v%d file, has %d"
                    % (want, ver, want - 1),
                    "a v%d trailer with %d fields is a fault" % (ver, want - 1))


def case_trailer_count():
    faults_with(bump_end(build(), "inputs"),
                "input records, the file has",
                "a trailer that over-counts the input rows is a fault")


def case_v6_trailer_still_five_fields():
    # The sibling of case_v5_trailer_still_four_fields, and it exists for the
    # same reason: a version bump must not retroactively fault every file
    # written before it.  A v6 file has five trailer fields and no `warp`
    # records, and that is a complete and correct recording.
    ok_clean(build(ver=6), "a v6 file with a five-field trailer still passes")


def case_row_width():
    """v9 appends <fl>, so the v8 width is a short v9 row."""
    for ver, want in ((8, 10), (9, 11)):
        b = build(ver=ver)
        ix = [i for i, l in enumerate(b) if l.startswith("in ")][10]
        b[ix] = " ".join(b[ix].split()[:want])
        faults_with(b, "'in' takes %d fields" % want,
                    "a v%d 'in' row with %d fields is a fault" % (ver, want - 1))


def case_movetick_backwards():
    faults_with(row(build(), mt=1), "movetick goes backwards",
                "a movetick that goes backwards is a fault")


def case_packet_backwards():
    faults_with(row(build(), pk=0), "packet ordinal goes backwards",
                "a packet ordinal that goes backwards is a fault")


def case_below_horizon():
    faults_with(row(build(), which=0, mt=HORIZON - 5),
                "below the trace's own horizon",
                "a row before the stated horizon is a fault")


def case_carry_bound():
    """THE BOUNDARY, PINNED FROM BOTH SIDES, because the sensitivity of this
    check is set by the file's %.5f rendering and not by the mover.  A legal
    remainder of 0.0099996 prints as 0.01000, so the bound itself is undecidable
    from the file and must not fault; one printed step higher cannot be a
    rounding of anything legal and must."""
    f, _ = run(row(build(), carry="0.01000"))
    check(not f, "a carry printed at exactly one tick does NOT fault "
                 "(it is a legal rounding)")
    if f:
        print("        %s" % f)
    faults_with(row(build(), carry="0.01001"), "is at or above one tick",
                "a carry one printed step above a tick is a fault")


def case_button_width():
    """<bt> carries exactly the three bits pm_source.c reads.  A fourth would
    mean the writer and this reader disagree about what the column IS, which is
    worse than a wrong value."""
    faults_with(row(build(), bt=8), "is outside 0..7",
                "a fourth button bit is a fault")
    import re
    import reccheck as rc
    def pinned(ver, key):   # P3045: ahop with the new movement has a fourth key, if its server has it on
        return [re.sub(r"pmsrcver=\S+", "pmsrcver=%d" % ver, l) + (" walkkeyspeed=%s" % key if key else "")
                if l.startswith("pmpin ") else l for l in build()]
    for ver, key, bt, good in ((27, "0.789473712", 8, True), (27, "0.789473712", 15, True), (27, "0.789473712", 16, False),
                               (27, "0", 8, False), (27, "", 8, False), (18, "0.789473712", 8, False), (26, "0.5", 8, False)):
        lines = row(pinned(ver, key), bt=bt)
        check(rc.has_walk_key(next(l for l in lines if l.startswith("pmpin ")).split()[1:]) == (bt > 16 or ver == 27 and key not in ("", "0")),
              "walk key known for mover %d with %s" % (ver, key or "none"))
        f, n = run(lines)
        check(any("is outside 0.." in x for x in f) != good, "bt %d for mover %d with walkkeyspeed %s" % (bt, ver, key or "absent"))


def case_instart_ordering():
    """A run cannot start after its own recording.  The two numbers are equal on
    a fresh start and the run tick only ever moves DOWN, on a resume."""
    faults_with(head(build(), "instart", "%d %d" % (HORIZON, HORIZON + 3)),
                "a run cannot start after its own recording",
                "a start tick above the horizon is a fault")
    faults_with(head(build(), "instart", str(HORIZON)),
                "instart takes 2 fields",
                "a one-field instart is a fault")


def case_resume_is_not_a_fault():
    """THE SECOND LEGITIMATE SHAPE, and no config in this tree can produce it: a
    save-state resume rebases run_t_starttick while the mover's counter keeps
    running, so the run's start tick sits BELOW the horizon.  A checker that
    treated "start != horizon" as the fault would refuse every resumed run."""
    notes_with(head(build(), "instart", "%d %d" % (HORIZON, HORIZON - 40)),
               "was resumed from a save state",
               "a start tick below the horizon is a note, not a fault")


def case_offgrid_angle_is_a_note():
    """Usercmd angles are 16-bit, so every one the protocol can deliver is a
    multiple of 360/65536.  An angle off that grid was written by something
    else -- ordinarily setpos, which writes .v_angle straight from atof and is
    exactly what a test harness does.  A NOTE with a count, because a checker
    that faulted every scripted run is one nobody could test this feature with."""
    notes_with(row(build(ver=8), yaw="12.3456789"),
               "not a multiple of the 16-bit wire quantum",
               "an off-grid angle is a note with a count (v8)")


def case_v9_offgrid_angle_is_a_fault():
    """v9 angles are input_angles, which only SHORT2ANGLE ever sets, so setpos
    no longer excuses one.  The worst legal %.4f print is 0.0091 quanta."""
    faults_with(row(build(), yaw="12.3456789"), "off the 16-bit wire quantum",
                "a v9 off-grid angle is a fault")
    ok_clean(row(build(), yaw="-21.0938"),
             "a v9 on-grid angle at the %.4f print limit (0.0091) passes")


def case_v5_trailer_still_four_fields():
    """THE COMPATIBILITY CLAIM, TESTED RATHER THAN ASSERTED.  v6's whole
    justification for being a version bump at all is that `end` grew a field --
    so a v5 file must still be read with four, and SV_StageWrite and
    cl_lobbytime.qc both still write v5 after build 82."""
    ok_clean(build(ver=5, instart=False, inputs=False),
             "a v5 file with a four-field trailer still passes")


def case_warp_shape():
    """Build 83.  `warp <pk> <mt> <kind> <ox oy oz> <vx vy vz>` -- nine fields;
    v9 adds <row> and <fl> for eleven."""
    for ver, want in ((8, 9), (9, 11)):
        b = build(ver=ver, warps=[(5, HORIZON + 5, "tele")])
        ok_clean(b, "a well-formed v%d warp record passes" % ver)
        short = [l if not l.startswith("warp ") else " ".join(l.split()[:want])
                 for l in b]
        faults_with(short, "'warp' takes %d fields" % want,
                    "a short v%d warp record is a fault" % ver)


def case_warp_count():
    """The trailer's sixth field is EXACT and a disagreement is unambiguous.

    It matters more than <inputs> does: a missing input row is one move of a
    thousand, but a missing warp is a discontinuity with nothing in the file to
    explain it -- which is what a verifier would otherwise read as tampering.
    """
    b = build(warps=[(5, HORIZON + 5, "tele"), (9, HORIZON + 9, "push")])
    ok_clean(b, "two warp records counted correctly in the trailer pass")
    faults_with(bump_end(b, "warps"), "warp records, the file has",
                "a trailer that over-counts the warp records is a fault")
    # And the direction that matters: the records are there, the count is not.
    dropped = [l for l in b if not l.startswith("warp ")]
    faults_with(dropped, "warp records, the file has",
                "a trailer counting warps a truncated body does not have "
                "is a fault")


def case_warp_below_horizon():
    """The horizon binds the warps as well as the `in` rows, and for the same
    reason: nothing in the body can predate the tick the recording opened on."""
    faults_with(build(warps=[(5, HORIZON - 3, "tele")]),
                "below the trace's horizon",
                "a warp stamped before the horizon is a fault")


def case_warp_unknown_kind_is_a_note():
    """A word this tool has not heard of is a NEWER SERVER, not a broken file.

    The writers are five today and the set is expected to grow -- the
    basevelocity family is named in sv_timer.qc's grammar as the next one.  A
    checker written from the grammar that faulted an unknown word would fault
    every file a newer build wrote, which is the failure this tool exists on the
    other side of.
    """
    b = build(warps=[(5, HORIZON + 5, "basevel")])
    f, n = run(b)
    check(not f, "an unknown warp kind is not a fault")
    check(any("not one this tool knows" in x for x in n),
          "an unknown warp kind is reported as a note")
    # v9 adds lift and zone; a v8 file keeps the five.
    ok_clean(build(warps=[(5, HORIZON + 5, "lift"), (9, HORIZON + 9, "zone")]),
             "v9 warp kinds lift and zone pass")
    f, n = run(build(warps=[(5, HORIZON + 5, "lift")]))
    check(not n, "and draw no note in a v9 file")
    notes_with(build(ver=8, warps=[(5, HORIZON + 5, "lift")]),
               "not one this tool knows",
               "lift in a v8 file is still an unknown-kind note")


def case_ride_shape():
    """Build 85.  `ride <pk> <mt> <what> <bx by bz>` -- six fields."""
    b = build(rides=[(5, HORIZON + 5, "arm", 0.0, 0.0, 650.0)])
    ok_clean(b, "a well-formed ride record passes")

    short = [l if not l.startswith("ride ") else " ".join(l.split()[:6])
             for l in b]
    faults_with(short, "'ride' takes 6 fields",
                "a short ride record is a fault")


def case_ride_what_vocabulary_is_closed():
    """AND `warp`'s IS NOT -- the one place the two records are checked
    differently.  A <kind> names which HANDLER imposed state (a growing set, so an
    unknown one is a newer server and gets a note); a <what> names which half of a
    mechanism that has exactly two, so a third word is a fault.
    """
    ok_clean(build(rides=[(5, HORIZON + 5, "arm", 0.0, 0.0, 650.0)]),
             "ride what 'arm' passes")
    ok_clean(build(rides=[(5, HORIZON + 5, "pay", 0.0, 0.0, 650.0)]),
             "ride what 'pay' passes")
    faults_with(build(rides=[(5, HORIZON + 5, "held", 0.0, 0.0, 650.0)]),
                "not 'arm' or 'pay'",
                "an unknown ride what is a fault, unlike an unknown warp kind")


def case_ride_count():
    """The seventh field is EXACT, and its loss costs the most: a `ride` track is
    a STATE track, so a dropped record is a WRONG carrier held for an unbounded
    span rather than one missing fact, and that error does not heal.
    """
    b = build(rides=[(5, HORIZON + 5, "arm", 0.0, 0.0, 650.0),
                     (9, HORIZON + 9, "pay", 0.0, 0.0, 650.0)])
    ok_clean(b, "two ride records counted correctly in the trailer pass")
    faults_with(bump_end(b, "rides"), "ride records, the file has",
                "a trailer that over-counts the ride records is a fault")
    dropped = [l for l in b if not l.startswith("ride ")]
    faults_with(dropped, "ride records, the file has",
                "a trailer counting rides a truncated body does not have "
                "is a fault")


def case_bare_pay_is_the_addoutput_shape():
    """A `pay` with no `arm` before it is CORRECT.

    Mid-run it is `AddOutput basevelocity` (789 outputs / 139 zoned maps), which
    writes the carrier WITHOUT the armed flag, so the mover is never handed it and
    there is no span to open.  At the horizon it is a run that began mid-ride and
    ended it on the first recorded command -- what build 85's capture arm actually
    measured, after pre-registering the opposite.
    """
    ok_clean(build(rides=[(0, HORIZON, "pay", -1700.0, 0.0, 0.0),
                          (0, HORIZON, "arm", 0.0, 0.0, 0.0)]),
             "a pay before any arm is not a fault (the inherited-ride shape)")
    ok_clean(build(rides=[(5, HORIZON + 5, "arm", 0.0, 0.0, 250.0),
                          (9, HORIZON + 9, "pay", 0.0, 0.0, 250.0),
                          (9, HORIZON + 9, "arm", 0.0, 0.0, 0.0),
                          (20, HORIZON + 20, "pay", 0.0, 0.0, 650.0)]),
             "a ride span followed by a bare AddOutput pay is not a fault")
    # Build 87 corrected the grammar: `arm 0` follows a pay only after a
    # non-zero arm (or none since open), so a lone mid-run pay has none.
    ok_clean(build(rides=[(12, HORIZON + 12, "pay", 0.0, 0.0, 650.0)]),
             "a lone mid-run pay with no arm 0 after it is not a fault")


def case_ride_below_horizon():
    """The horizon binds the carrier track too."""
    faults_with(build(rides=[(5, HORIZON - 3, "arm", 0.0, 0.0, 650.0)]),
                "below the trace's horizon",
                "a ride stamped before the horizon is a fault")


def case_ride_monotone():
    """A ride cannot go backwards in <mt>, and a warp can: several warps share a
    packet and arrive in touch order, while these are written once per command.
    """
    faults_with(build(rides=[(9, HORIZON + 9, "arm", 0.0, 0.0, 650.0),
                             (5, HORIZON + 5, "pay", 0.0, 0.0, 650.0)]),
                "cannot go backwards",
                "a ride track that steps backwards in movetick is a fault")


def case_inend_shape():
    """Build 85.  `inend <mt> <carry>`, written at close."""
    ok_clean(build(), "a well-formed inend record passes")

    b = build()
    short = [l if not l.startswith("inend ") else "inend 700" for l in b]
    faults_with(short, "'inend' takes 2 fields",
                "a one-field inend is a fault")


def case_inend_is_required_beside_a_trailer():
    """`inend` and `end` come from one function, so a trailer without a closing
    horizon is a writer that has gone wrong."""
    faults_with(build(inend=False), "a writer that has gone wrong",
                "a v8 file with a trace, a trailer and no inend is a fault")


def case_inend_not_demanded_of_a_part():
    """AND A .part LEGITIMATELY HAS NEITHER -- the arm that keeps the check honest.

    SV_RecClose writes `inend` and `end` together or not at all.  The first cut of
    this check keyed off the `in` rows alone and faulted build 85's own capture
    arm: a false note about a correct file, which this tool may not produce.
    """
    b = [l for l in build(inend=False) if not l.startswith("end ")]
    f, n = run(b, name="t.part")
    check(not any("inend" in x for x in f),
          "a .part with no trailer is not faulted for having no inend")
    check(any("interrupted .part" in x for x in n),
          "a .part is still reported as interrupted")


def case_inend_not_below_the_last_row():
    """The final move's duration is inend minus the last `in` row's <mt>; a
    negative one is not a rounding question."""
    b = build()
    bad = [l if not l.startswith("inend ") else "inend %d 0.00300" % (HORIZON - 1)
           for l in b]
    faults_with(bad, "below the trace's horizon",
                "an inend below the horizon is a fault")


def case_v7_needs_no_inend_and_keeps_six_fields():
    """A version bump must not retroactively fault every file already on disk.
    v7 files are the corpus this build inherits: no `inend`, six trailer fields,
    and still correct.  Same claim case_v6_trailer_still_five_fields makes.
    """
    ok_clean(build(ver=7), "a v7 file with no inend and six trailer fields "
                           "still passes")


def case_v7_carrier_silence_is_not_a_claim():
    """AND THE REASON v8 EXISTS: v7 silence about boosters is a limit of the
    format, not a statement.  E5 measured a v7 PB with zero warps across ten
    boosters, so a v7 file with no carrier track must not fault.
    """
    ok_clean(build(ver=7, warps=()),
             "a v7 file with no warp and no ride records is not faulted")


def case_startjit_shape():
    """Build 83.  `startjit <units> <dx> <dy> <dz>`."""
    ok_clean(build(startjit=(2, 1.37, -0.82, 0)),
             "a well-formed startjit key passes")
    faults_with(head(build(startjit=(2, 1.37, -0.82, 0)), "startjit", "2 1 2"),
                "startjit takes 4 fields",
                "a three-field startjit is a fault")


def case_startjit_outside_its_own_rule():
    """The rule is written beside the outcome precisely so this is checkable
    without the tool knowing what run_startjitter was set to."""
    faults_with(build(startjit=(2, 3.5, 0, 0)),
                "outside the rule of 2 it states",
                "an offset larger than the rule it states is a fault")


def case_startjit_vertical_is_a_fault():
    """dz is structurally 0 -- the rule is horizontal, because a vertical nudge
    changes GROUND CONTACT and that is a much larger felt change than the
    anti-replay property needs.  A non-zero one means the writer grew a
    component this block does not know about."""
    faults_with(build(startjit=(2, 0.5, 0.5, 0.5)),
                "the rule is horizontal",
                "a vertical startjit component is a fault")


def case_startjit_blocked_is_a_note_not_a_fault():
    """ALL ZEROES IS A LEGAL AND EXPECTED FILE, and this is the check that says
    so.  Every candidate can be blocked -- a start box flush against a wall, a
    player in a corner -- and the server then applies nothing and says so.  A
    checker that faulted that would fault a correct recording of a correct
    refusal, which is the same shape as build 82's `carry printed at exactly one
    tick` fixture two cases up."""
    b = build(startjit=(2, 0, 0, 0))
    f, n = run(b)
    check(not f, "a startjit that applied nothing is not a fault")
    check(any("applied nothing" in x for x in n),
          "a startjit that applied nothing is reported as a note")
    # P1100: a TAS start's rule is 0 -- not a blocked roll, and not a fault.
    f, n = run(head(build(startjit=(0, 0, 0, 0)), "flags", str(4194304 | 256 | 1)))
    check(not f, "a TAS start's startjit 0 0 0 0 is not a fault")
    check(any("TAS start" in x for x in n) and not any("blocked" in x for x in n),
          "a TAS start's startjit reads as a TAS start, not a blocked roll")
    f, n = run(head(build(startjit=(0, 0.5, 0, 0)), "flags", str(4194304 | 256 | 1)))
    check(f, "a rule of 0 with an offset is a fault")
    f, n = run(build(startjit=(0, 0, 0, 0)))
    check(any("only a TAS start" in x for x in f), "a rule of 0 on a non-TAS file is a fault")


# ---------------------------------------------------------------------------
# v9 (build 87): exact state.
# ---------------------------------------------------------------------------
V9_ALL = dict(warps=[(5, HORIZON + 6, "tele", 5)],
              rides=[(3, HORIZON + 3, "arm", 0.0, 0.0, 250.0)],
              pms=[(7, 7)], pes=[(0, 0, 1948226), (9, 9, 0xFFFFFF)],
              portals=[(12, 12, 1)])


def case_v9_every_record_clean():
    f, n = run(build(**V9_ALL))
    check(not f and not n, "a v9 file with seed, pmpin, warp, ride, pm, pe and "
                           "portal passes with no faults and no notes")
    if f or n:
        print("        faults=%s notes=%s" % (f, n))


def case_v9_exponent_is_legal_in_float_columns():
    """%.9g switches to exponent form below 1e-4; those columns must not fault."""
    for kind, pos, v in (("warp", 9, "-4.37113883e-08"),
                         ("in", 3, "9.99999975e-05"),
                         ("ride", 6, "7.26431608e-08"),
                         ("seed", 4, "-1.25664083e-04"),
                         ("portal", 8, "-4.37113883e-08"),
                         ("inend", 2, "9.99999975e-05")):
        ok_clean(edit(build(**V9_ALL), kind, pos, v),
                 "v9 %s column %d in exponent form (%s) passes" % (kind, pos, v))


def case_v9_exponent_still_faults_elsewhere():
    """Integer columns, and the fixed-point sample columns, keep EXP_RE's rule."""
    for kind, pos, v in (("pe", 3, "1.9e+06"), ("warp", 3, "5e+00"),
                         ("in", 2, "6.06e+02"), ("end", 1, "4e+01"),
                         ("sample", 1, "0e+00")):
        faults_with(edit(build(**V9_ALL), kind, pos, v), "in exponent form",
                    "v9 %s column %d in exponent form is a fault" % (kind, pos))


def case_v9_trailer_counts():
    b = build(**V9_ALL)
    for field, kind in (("pms", "pm"), ("pes", "pe"), ("portals", "portal")):
        for d, how in ((1, "over"), (-1, "under")):
            faults_with(bump_end(b, field, d), "%s records, the file has" % kind,
                        "a trailer that %s-counts %s is a fault" % (how, field))


def case_v9_row_must_be_written_already():
    """Every row-bound record is written after its row's move."""
    faults_with(build(warps=[(5, HORIZON + 6, "tele", PACKETS)]),
                "names row %d" % PACKETS, "a warp naming a row past the end "
                                          "is a fault")
    ok_clean(build(warps=[(5, HORIZON + 6, "tele", -1)]),
             "a warp naming row -1 (imposed on the seed) passes")
    faults_with(build(warps=[(5, HORIZON + 6, "tele", -2)]),
                "names row -2", "a warp naming row -2 is a fault")
    faults_with(build(pes=[(1, -1, 7)]), "'pe' names row -1",
                "only a warp may name row -1")
    # Row 6 exists later in the file, but not yet.
    faults_with(after_row(build(), 5, "warp 5 %d 6 tele 0 0 64 0 0 0 0"
                          % (HORIZON + 6)),
                "names row 6 and 6", "a warp naming a row not yet written "
                                     "is a fault")
    ok_clean(bump_end(after_row(build(), 5, "warp 5 %d 5 tele 0 0 64 0 0 0 0"
                                % (HORIZON + 6)), "warps"),
             "a warp naming the row just written passes")
    for kind, kw in (("pm", dict(pms=[(1, PACKETS)])),
                     ("pe", dict(pes=[(1, PACKETS, 7)])),
                     ("portal", dict(portals=[(1, PACKETS, 1)]))):
        faults_with(build(**kw), "'%s' names row %d" % (kind, PACKETS),
                    "a %s naming a row past the end is a fault" % kind)


def case_v9_seed():
    b = build()
    ix = [i for i, l in enumerate(b) if l.startswith("seed ")][0]
    faults_with(b[:ix + 1] + [b[ix]] + b[ix + 1:], "a second 'seed'",
                "a second seed is a fault")
    faults_with(build(pmpin=False), "with no 'pmpin'",
                "a seed without pmpin is a fault")
    faults_with(b[:ix] + [b[ix + 1], b[ix]] + b[ix + 2:],
                "not the first line after 'begin'",
                "a seed that is not right after begin is a fault")
    notes_with(build(seed=False), "there is no 'seed'",
               "pmpin with no seed is a note")
    ok_clean(build(pmpin=False, seed=False),
             "no pmpin and no seed (engine before Patch 346) passes")


def case_v9_field_values():
    for lines, want, what in (
            (row(build(), fl=16), "is outside 0..15", "'in' fl 16"),
            (row(build(), fwd="450.5"), "non-integer", "'in' fwd 450.5"),
            (edit(build(**V9_ALL), "warp", 11, 2), "is not 0 or 1", "warp fl 2"),
            (edit(build(**V9_ALL), "pe", 3, 0x1000000), "24-bit", "pe crc 2^24"),
            (edit(build(**V9_ALL), "portal", 3, 0), "positive", "portal n 0"),
            (edit(build(**V9_ALL), "pm", 3, "gravity"), "name=value",
             "a pm token with no value"),
            (edit(build(**V9_ALL), "pm", 5, "gravity=1"), "appears twice",
             "a pm naming a value twice"),
            (head(build(), "pmpin", PIN + " maxspeed"), "name=value",
             "a pmpin token with no value"),
            (head(build(), "pmpin", ""), "carries no values", "an empty pmpin")):
        faults_with(lines, want, "%s is a fault" % what)
    notes_with(row(build(), fl=4), "never occur on a clean run",
               "'in' fl 4 is a note, not a fault")
    ok_clean(row(build(), fl=8), "'in' fl 8 (a later part of a split usercmd, Patch 893) passes")


def case_v8_as_before():
    """The v8 contract is untouched: blanket exponent rule, v9 records unknown."""
    f, n = run(build(ver=8))
    check(not f and not n, "a v8 file passes with no faults and no notes")
    faults_with(row(build(ver=8), carry="9.99999975e-05"), "in exponent form",
                "a v8 carry in exponent form is still a fault")
    b = build(ver=8)
    notes_with(b[:-1] + ["pe 1 1 7"] + b[-1:], "unknown record 'pe'",
               "a pe record in a v8 file is still an unknown-record note")


def case_v9_zseed():
    """build 88: the timer latches for pm_verify -- once, before the first row."""
    z = "zseed evzone=-1 azone=0 cpzone=-1 track=0 startseg=0 stagerun=0 twarp=1"
    b = build(**V9_ALL)
    k = b.index("begin") + 2          # after `begin` and `seed`
    ok_clean(b[:k] + [z] + b[k:], "a zseed after the seed and before row 0 passes")
    faults_with(b[:k] + [z, z] + b[k:], "a second 'zseed'", "two zseeds is a fault")
    faults_with(after_row(build(**V9_ALL), 3, z), "'zseed' after",
                "a zseed after a row is a fault")
    faults_with(b[:k] + [z.replace(" twarp=1", "")] + b[k:], "'zseed' lacks twarp",
                "a zseed missing a latch is a fault")


# ---------------------------------------------------------------------------
# Patch 360: stagepost / abandon (additive, no version bump).
# ---------------------------------------------------------------------------
# A main run crossing 4 stages; the trailer's ticks are PACKETS (40).  Stage 0
# posts from the run's start (base 0); stage 2 is flown through (no stagestart,
# so never primed); stage 3 posts at the finish.
STAGED = ["stagepost 0 10 280", "stage 1 10",
          "stagestart 1 14", "stagepost 1 8 250", "stage 2 22",
          "stage 3 30",
          "stagestart 3 31", "stagepost 3 9 270"]


def staged(recs=STAGED, pre=(), **kw):
    """build() with stage records (and `pre`) spliced in before the trailer."""
    b = build(**kw)
    ix = [i for i, l in enumerate(b) if l.split()[0] in ("inend", "end")][0]
    return b[:ix] + list(recs) + list(pre) + b[ix:]


def swap(recs, old, new):
    return [new if r == old else r for r in recs]


def case_stagepost():
    f, n = run(staged())
    check(not f and not n, "a main run posting stages 0, 1 and 3 passes clean")
    if f or n:
        print("        faults=%s notes=%s" % (f, n))
    # The print tuple has no other falsifier (see emit()).
    d = tempfile.mkdtemp(prefix="reccheck_t")
    try:
        p = os.path.join(d, "t.rec")
        with open(p, "w", encoding="utf-8") as fh:
            fh.write("\n".join(staged()) + "\n")
        out = subprocess.run([sys.executable, RECCHECK, "-v", p],
                             capture_output=True, text=True).stdout
    finally:
        shutil.rmtree(d, ignore_errors=True)
    check("stageposts     3" in out, "-v prints stageposts 3")
    for recs, want, what in (
            (swap(STAGED, "stagepost 1 8 250", "stagepost 1 9 250"),
             "says 9 ticks, but its stage ran 8", "a post off by one tick"),
            (swap(STAGED, "stagepost 3 9 270", "stagepost 3 10 270"),
             "ran 9 to the finish", "a finish post off by one tick"),
            (STAGED[:5] + ["stagepost 2 8 0"] + STAGED[5:],
             "never left its box", "a post for a flown-through stage"),
            (STAGED[:4] + ["stagepost 1 8 250"] + STAGED[4:],
             "a second 'stagepost' for stage 1", "two posts for one stage"),
            (swap(STAGED, "stagepost 1 8 250", "stagepost 2 8 250"),
             "not the open one (1)", "a post naming the wrong stage"),
            (STAGED[:4] + ["restart 1 20"] + STAGED[4:],
             "'restart' after stage 1 was posted", "a restart after a post"),
            (swap(STAGED, "stagepost 1 8 250", "stagepost 1 8"),
             "takes 3 fields", "a two-field post")):
        faults_with(staged(recs), want, "%s is a fault" % what)
    b = head(staged(), "leg", 2)
    faults_with(b, "only a main run posts", "a post in a stage run (leg 2) is a fault")


def case_abandon():
    ok_clean(staged(pre=["abandon %d" % PACKETS]),
             "an abandoned run with posts, abandon at the trailer's ticks, passes")
    faults_with(staged(pre=["abandon %d" % (PACKETS - 1)]),
                "but the trailer says", "an abandon off the trailer's ticks is a fault")
    faults_with(staged(pre=["abandon %d" % PACKETS] * 2), "a second 'abandon'",
                "two abandons is a fault")
    # A save-load rewinds the clock before the keep: abandon/end below the stages.
    b = bump_end(staged(pre=["abandon 25"]), "ticks", 25 - PACKETS)
    faults_with(b, "before the stage record at 31",
                "an abandon earlier than its own stage records is a fault")
    notes_with(staged(recs=(), pre=["abandon %d" % PACKETS]), "with no 'stagepost'",
               "an abandon with nothing posted is a note")


# ---------------------------------------------------------------------------
# Patch 364: v10 -- `pause` / `session`, a run across a counter restart.
# ---------------------------------------------------------------------------
V10 = dict(ver=10, sessions=[(15, 3, "drop")])


def drop_kinds(lines, kinds):
    return [l for l in lines if l.split()[0] not in kinds]


def insert_before(lines, kind, text):
    ix = [i for i, l in enumerate(lines) if l.split()[0] == kind][0]
    return lines[:ix] + [text] + lines[ix:]


def savejoin_fixture(why="load"):
    b = build(ver=10, sessions=[(15, 3, why)])
    at = next(i for i, line in enumerate(b) if line.startswith("pause "))
    count = sum(line.startswith(("in ", "fzin ")) for line in b[:at])
    v = ["0"] * 58
    for j, value in {0: 1, 1: 15, 2: 1, 3: 632, 4: TICK, 5: 4294967295,
                     16: -16, 17: -16, 18: -24, 19: 16, 20: 16, 21: 32,
                     36: 1, 40: 0.003, 43: 0.015}.items():
        v[j] = str(value)
    b.insert(at, "savejoin %d PMS1 %s" % (count, " ".join(v)))
    at = next(i for i, line in enumerate(b) if line.startswith("session "))
    b.insert(at, "retry 16" if why == "retry" else "resume 1 16")
    return b


def case_savejoin():
    b = savejoin_fixture()
    f, n = run(b)
    check(not f and any("native endpoint verification required" in x for x in n),
          "PMS1 load join shape is accepted with explicit no-proof note")
    if f: print("        faults=%s" % f)
    f, n = run(savejoin_fixture("retry"))
    check(not f, "PMS1 retry join shape is accepted")
    faults_with(edit(b, "savejoin", 1, 15), "retained input count", "join ordinal binds retained movement inputs")
    faults_with(edit(b, "savejoin", 2, "PMS2"), "58 numbers", "unknown snapshot capability faults")
    for col, value in ((3, "nan"), (7, "0"), (11, "2"), (43, "0.02"), (41, "0.5")):
        faults_with(edit(b, "savejoin", col, value), "savejoin", "malformed snapshot field %d faults" % col)
    join = next(x for x in b if x.startswith("savejoin "))
    for before, after in ((" ", ""), ("\t", ""), ("", " "), ("", "\t")):
        faults_with([before + x + after if x == join else x for x in b],
                    "canonical decimal", "savejoin physical surrounding whitespace faults %r/%r" % (before, after))
    faults_with(insert_before(b, "pause", join), "savejoin", "duplicate join faults")
    faults_with(insert_before(b, "pause", "cp 1 16"), "immediate load/retry pause", "record between join and pause faults")
    faults_with(drop_kinds(b, ("resume",)), "matching restore", "missing restore faults")
    faults_with(edit(b, "pause", 4, "drop"), "load/retry pause", "Multi-Session pause cannot claim savejoin")
    faults_with(drop_kinds(b, ("session",)), "new session", "warm join still requires explicit session")
    # Preserve initial seed; omit only the restore session's seed.
    pos = next(i for i, line in enumerate(b) if line.startswith("session "))
    no_seed = b[:pos + 1] + [x for x in b[pos + 1:] if not x.startswith("seed ")]
    faults_with(no_seed, "requires immediate seed", "unseeded restored epoch faults")
    faults_with(b + [join], "savejoin", "join after trailer faults")
    # Frozen movement rows count too: parser ownership is movement, not pose rows.
    frozen = list(b)
    ix = next(i for i, line in enumerate(frozen) if line.startswith("in "))
    frozen[ix] = frozen[ix].replace("in ", "fzin ", 1)
    # v10 itself disallows fzin, but the join count must not be reported wrong.
    f, _ = run(frozen)
    check(not any("retained input count" in x for x in f), "fzin participates in retained ordinal")


def case_savejoin_native_float_domains():
    b = savejoin_fixture()

    def fields(values):
        out = b
        for field, value in values.items():
            out = edit(out, "savejoin", field + 3, str(value))
        return out

    # Indices follow PMS_MINS/MAXS and PMS_STATE in sv_pm_snapshot.h.
    for axis in range(3):
        faults_with(fields({16 + axis: 16777216, 19 + axis: 16777217}),
                    "converted hull", "PMS1 hull axis %d cannot collapse after float conversion" % axis)
        f, n = run(fields({16 + axis: 16777216, 19 + axis: 16777218}))
        check(not f and any("native endpoint verification required" in x for x in n),
              "PMS1 representably ordered hull axis %d remains shape-only" % axis)
        faults_with(fields({16 + axis: -3e38, 19 + axis: 3e38}),
                    "converted hull", "PMS1 hull axis %d difference must fit native float" % axis)
    for field in (31, 44, 45):
        faults_with(fields({field: 2147483647}), "converted integer domain",
                    "PMS1 field %d cannot round INT_MAX to 2^31" % field)
        for value in (2147483520, -2147483648):
            ok_clean(fields({field: value}), "PMS1 field %d representable int32 boundary %d accepted" % (field, value))
    faults_with(fields({4: 0.015625, 40: 0.0156249999}), "converted carry",
                "PMS1 carry below decimal tick cannot round up to converted tick")
    faults_with(fields({4: "1e-50", 40: 0}), "converted carry",
                "PMS1 positive tick cannot underflow to native zero")
    ok_clean(fields({4: 0.015625, 40: 0.015624999068677425}),
             "PMS1 carry one float below tick accepted")
    ok_clean(fields({4: "1.401298464324817e-45", 40: 0}),
             "PMS1 smallest positive float tick with zero carry accepted")
    ok_clean(fields({16: 0, 19: "3.4028234663852886e38"}),
             "PMS1 maximum representable hull extent accepted")
    faults_with(fields({19: "3.4028235e38"}), "native float range",
                "PMS1 decimal above FLT_MAX faults even if conversion rounds down")
    faults_with(fields({19: "3.5e38"}), "finite decimals",
                "PMS1 float conversion overflow faults structurally")


def case_v10_session():
    f, n = run(build(**V10))
    check(not f and not n, "a v10 run with a drop pause and session 2 passes clean")
    if f or n:
        print("        faults=%s notes=%s" % (f, n))
    d = tempfile.mkdtemp(prefix="reccheck_t")
    try:
        p = os.path.join(d, "t.rec")
        with open(p, "w", encoding="utf-8") as fh:
            fh.write("\n".join(build(**V10)) + "\n")
        out = subprocess.run([sys.executable, RECCHECK, "-v", p],
                             capture_output=True, text=True).stdout
    finally:
        shutil.rmtree(d, ignore_errors=True)
    check("sessions       1" in out and "pauses         drop" in out,
          "-v prints sessions 1 and the pause reason")

    # THE CONTROL: the same body without the two records must fault.
    b = bump_end(drop_kinds(build(**V10), ("pause", "session")), "sessions", -1)
    faults_with(b, "movetick goes backwards",
                "the same body minus pause/session faults (control)")

    b = build(**V10)
    faults_with(bump_end(b, "sessions", 1), "'end' says 2 sessions",
                "a trailer over-counting sessions is a fault")
    faults_with(edit(b, "session", 4, 99), "the clock does not run while parked",
                "session ticks off the pause's is a fault")
    faults_with(drop_kinds(b, ("pause",)), "with no 'pause' before it",
                "a session with no pause is a fault")
    faults_with(edit(b, "session", 1, 3), "where session 2 comes next",
                "a session numbered out of order is a fault")
    faults_with(insert_before(b, "session", "in 15 3 0.003 0 0 0 0.0000 90.0000 0.0000 0 0"),
                "an 'in' row inside the pause", "an in row inside a pause is a fault")
    faults_with(edit(b, "inend", 1, 2), "below the trace's horizon 3",
                "an inend below the last session's horizon is a fault")
    faults_with([l for l in b if not l.startswith("end ")]
                + ["pause 50 0.003 41 drop", [l for l in b if l.startswith("end ")][0]],
                "a run does not finish while parked", "a trailer while paused is a fault")
    faults_with(bump_end(b, "sessions", 0)[:-1] + [" ".join(b[-1].split()[:-1])],
                "'end' takes 11 fields in a v10 file", "a v10 trailer of 10 fields is a fault")
    # <carry> is %.9g: a tiny one prints in exponent form (p364rewind arm C).
    ok_clean(edit(edit(b, "pause", 2, "2.81259418e-07"), "session", 3, "2.81259418e-07"),
             "a %.9g carry in exponent form on pause/session is legal")
    faults_with(edit(b, "pause", 3, "1.6e+01"), "in exponent form",
                "an exponent in a pause's <ticks> is a fault")


def case_v10_horizons_restart():
    # A warp below the new horizon faults; a ride and a board may restart.
    b = build(**V10)
    ix = [i for i, l in enumerate(b) if l.startswith("session ")][0]
    w = b[:ix + 2] + ["warp 16 1 16 tele 0 0 64 0 0 0 0"] + b[ix + 2:]
    faults_with(bump_end(w, "warps"), "warp at movetick 1 is below the trace's horizon 3",
                "a warp below the session's horizon is a fault")
    rides = b[:ix - 1] + ["ride 14 %d arm 0 0 250" % (HORIZON + 20)] + b[ix - 1:ix + 2] \
        + ["ride 16 5 pay 0 0 250"] + b[ix + 2:]
    ok_clean(bump_end(rides, "rides", 2),
             "a ride track restarts with the session (mt 5 after %d)" % (HORIZON + 20))
    boards = b[:ix - 1] + ["board 0.1 7 0 0 1 0 0 0"] + b[ix - 1:ix + 2] \
        + ["board 0.2 1 0 0 1 0 0 0"] + b[ix + 2:]
    f, _ = run(boards)
    check(not any("board counter" in x for x in f),
          "the board counter restarts with the session")
    if any("board counter" in x for x in f):
        print("        %s" % f)


def case_v10_flag():
    faults_with(head(build(**V10), "flags", 0), "does not say multi-session",
                "a drop pause without TF_MULTISESSION is a fault")
    ok_clean(build(ver=10, sessions=[(15, 3, "retry")]),
             "a retry session sets no bit and passes")
    faults_with(head(build(ver=10, sessions=[(15, 3, "retry")]), "flags", 16384),
                "says multi-session, but there is no",
                "TF_MULTISESSION with only a retry pause is a fault")


def case_mc():
    """Patch 376: the client's mouse counts, additive in v9."""
    b = build()
    ok_clean(insert_before(b, "inend", "mc 3 3 234 0 234 0 0"),
             "an mc whose ring equals its read passes clean")
    notes_with(insert_before(b, "inend", "mc 3 3 234 0 235 0 0"),
               "the view used counts the device did not send",
               "an mc whose read differs from its ring is a note")
    faults_with(insert_before(b, "inend", "mc 3 3 234 0 234 0"),
                "'mc' takes 7 fields", "a short mc is a fault")


def case_v9_session_is_unknown():
    b = build()
    notes_with(insert_before(b, "inend", "session 2 3 0.003 20"),
               "unknown record 'session'", "a session in a v9 file is an unknown-record note")


# ---------------------------------------------------------------------------
# Patch 382: `spec` -- a spectate hold (additive, no bump).
# ---------------------------------------------------------------------------
TF_SPEC = 32768
SPEC_WHY = ("leave", "drop", "rotate", "server", "retry", "load", "zone",
            "setpos", "respawn", "move", "notarget")
# <ox oy oz> <vx vy vz> <fl>, %.9g.  Plain by default, so the pre-patch control
# faults nothing for an unrelated reason; EXP_BODY is what %.9g prints near 0.
SPEC_BODY = "-123.456001 4.5 64.03125 250.5 -1 0 0"
EXP_BODY = "-123.456001 4.5e-05 64.03125 250.5 -7.26431608e-08 0 0"


def spec_edges(ticks, mt, carry, why="leave", wall=(812.5, 815.25), body=SPEC_BODY):
    return ["spec 1 %s %s %s %s %.3f" % (ticks, mt, carry, body, wall[0]),
            "spec 0 %s %s %s %s %.3f %s" % (ticks, mt, carry, body, wall[1], why)]


def set_spec_flag(lines):
    fx = [i for i, l in enumerate(lines) if l.startswith("flags ")][0]
    lines = list(lines)
    lines[fx] = "flags %d" % (int(lines[fx].split()[1]) | TF_SPEC)
    return lines


def spectated(lines=None, which=12, flag=True, **kw):
    """A window between packets, before the `which`-th `in` row: its edges state
    that row's <mt> <carry>, the counter after the last move."""
    b = build() if lines is None else list(lines)
    ix = [i for i, l in enumerate(b) if l.startswith("in ")][which]
    f = b[ix].split()
    b = b[:ix] + spec_edges(which, f[2], f[3], **kw) + b[ix:]
    return set_spec_flag(b) if flag else b


def spec_line(lines, on, which=0):
    return [i for i, l in enumerate(lines) if l.startswith("spec %d " % on)][which]


def spec_edit(lines, on, pos, value, which=0):
    """Set token `pos` (keyword = 0, state = 1) of a `spec <on>` line."""
    lines = list(lines)
    ix = spec_line(lines, on, which)
    f = lines[ix].split()
    f[pos] = str(value)
    lines[ix] = " ".join(f)
    return lines


def verbose_out(lines, name="t.rec"):
    d = tempfile.mkdtemp(prefix="reccheck_t")
    try:
        p = os.path.join(d, name)
        with open(p, "w", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
        return subprocess.run([sys.executable, RECCHECK, "-v", p],
                              capture_output=True, text=True).stdout
    finally:
        shutil.rmtree(d, ignore_errors=True)


def case_spec_clean():
    f, n = run(spectated())
    check(not f and not n, "a spectated v9 file passes with no faults and no notes")
    if f or n:
        print("        faults=%s notes=%s" % (f, n))
    out = verbose_out(spectated())
    for want in ("spectated      yes", "spec_windows   1", "spec_held      2.750",
                 "spec_why       leave"):
        check(want in out, "-v prints %r (the r.info tuple)" % want)
    check("spectated      no" in verbose_out(build()),
          "-v prints 'spectated no' for a file without the bit")
    ok_clean(spectated(body=EXP_BODY),
             "a %.9g origin and velocity in exponent form pass")
    ok_clean(spectated(lines=row(build(), which=12, carry="9.99999975e-05")),
             "a %.9g <carry> in exponent form on both edges and the row passes")
    two = spectated()
    ix = spec_line(two, 1)
    e = two[ix].split()
    two = two[:ix] + spec_edges(e[2], e[3], e[4], why="zone") + two[ix:]
    ok_clean(spectated(two, which=30, flag=False, why="notarget"),
             "three windows, two back to back before one row, pass")
    for why in SPEC_WHY:
        f, n = run(spectated(why=why))
        check(not f and not n, "reason %r passes with no note" % why)
    ok_clean(spectated(lines=build(ver=10, sessions=[(15, 3, "drop")]), which=25),
             "a window in the second session of a v10 Multi-Session file passes")


def case_spec_malformed():
    b = spectated()
    ix = spec_line(b, 1)
    for lines, want, what in (
            (spec_edit(b, 1, 1, 2), "state '2' is not 0 or 1", "a spec state 2"),
            (b[:ix] + [" ".join(b[ix].split()[:-1])] + b[ix + 1:],
             "'spec 1' takes 11 fields", "a spec 1 with 10 fields"),
            (b[:ix] + [b[ix] + " leave"] + b[ix + 1:],
             "'spec 1' takes 11 fields", "a spec 1 with a <why>"),
            (b[:ix + 1] + [" ".join(b[ix + 1].split()[:-1])] + b[ix + 2:],
             "'spec 0' takes 12 fields", "a spec 0 with no <why>"),
            (spec_edit(b, 0, 6, "x"), "has a non-numeric field", "a non-numeric origin"),
            (spec_edit(b, 0, 7, "nan"), "has a non-numeric field", "a nan origin"),
            (spec_edit(spec_edit(b, 0, 3, "618.5"), 1, 3, "618.5"),
             "a non-integer <mt>", "a non-integer <mt>"),
            (spec_edit(spec_edit(b, 0, 11, 2), 1, 11, 2), "an <fl> other than 0 or 1",
             "an <fl> of 2"),
            (spec_edit(b, 1, 3, "6.18e+02"), "in exponent form",
             "an <mt> in exponent form")):
        faults_with(lines, want, "%s is a fault" % what)


def case_spec_alternation():
    b = spectated()
    faults_with([l for l in b if not l.startswith("spec 1 ")],
                "'spec 0' with no window open", "a spec 0 with no 1 open is a fault")
    ix = spec_line(b, 1)
    faults_with(b[:ix] + [b[ix]] + b[ix:], "while the window opened at line",
                "a spec 1 inside an open window is a fault")


def case_spec_nothing_inside():
    b = spectated()
    ix = spec_line(b, 0)
    row = [l for l in b if l.startswith("in ")][12]
    smp = [l for l in b if l[:1].isdigit()][12]
    for text, what in ((row, "an 'in' row"), (smp, "a sample"),
                       ("ghost 1 12", "a 'ghost' line"), ("foo 1 2", "a 'foo' line")):
        faults_with(b[:ix] + [text] + b[ix:], "%s inside the spec window" % what,
                    "%s between a 1 and its 0 is a fault" % what)


def case_spec_edges_agree():
    b = spectated()
    for pos, name, value in ((2, "ticks", 13), (3, "mt", 999), (4, "carry", 0.00499),
                             (6, "oy", 16), (9, "vy", 5), (11, "fl", 1)):
        faults_with(spec_edit(b, 0, pos, value), "disagree on %s" % name,
                    "a spec 0 whose <%s> differs from its 1 is a fault" % name)
    ok_clean(spec_edit(spec_edit(spectated(body=EXP_BODY), 0, 7, "64.031250"),
                       0, 6, "0.000045"),
             "the same numbers in other text (64.031250, 0.000045) pass")
    ok_clean(spec_edit(b, 0, 12, "9999.000"),
             "a different <wall> is not part of the edge identity")
    notes_with(spec_edit(b, 0, 12, "800.000"), "<wall> runs backwards",
               "a window whose <wall> runs backwards is a note")


def case_spec_next_row_restates():
    base = build()
    ix = [i for i, l in enumerate(base) if l.startswith("in ")][12]
    mt, carry = base[ix].split()[2:4]
    for emt, ecarry, what in ((int(mt) - 1, carry, "mt"), (mt, "0.00123", "carry")):
        b = set_spec_flag(base[:ix] + spec_edges(12, emt, ecarry) + base[ix:])
        faults_with(b, "the 'in' row after the 'spec 0' at line",
                    "a next 'in' row not restating the edge's <%s> is a fault" % what)
    b = set_spec_flag(base[:ix] + spec_edges(12, int(mt) - 1, carry)
                      + spec_edges(12, mt, carry) + base[ix:])
    faults_with(b, "the 'in' row after the 'spec 0' at line",
                "a row restating only the second of two windows before it is a fault")
    # A Multi-Session pause is counter-bearing; a retry/load pause ends the check.
    for why in ("drop", "retry"):
        v = build(ver=10, sessions=[(15, 3, why)])
        px = [i for i, l in enumerate(v) if l.startswith("pause ")][0]
        p = v[px].split()
        good = v[:px] + spec_edges(16, p[1], p[2]) + v[px:]
        bad = v[:px] + spec_edges(16, int(p[1]) + 5, p[2]) + v[px:]
        ok_clean(set_spec_flag(good), "a window before a '%s' pause stating its "
                                      "counter passes" % why)
        if why == "drop":
            faults_with(set_spec_flag(bad), "the 'drop' pause after the 'spec 0'",
                        "a 'drop' pause not restating the edge's <mt> is a fault")
            faults_with(set_spec_flag(v[:px] + spec_edges(16, p[1], "0.00777") + v[px:]),
                        "the 'drop' pause after the 'spec 0'",
                        "a 'drop' pause not restating the edge's <carry> is a fault")
            f, _ = run(set_spec_flag(v[:px] + spec_edges(16, int(p[1]) + 5, p[2])
                                     + ["resume 1 16"] + v[px:]))
            check(any("'drop' pause" in x and "the rewind at line" in x for x in f),
                  "a 'drop' pause past a rewind, below the edge's <mt>, is a fault")
            if not f:
                print("        got: NO FAULT")
        else:
            ok_clean(set_spec_flag(bad), "a 'retry' pause after a window is not "
                                         "read as restating it")
    # A warm rewind whose mark sat right after the 0: the rows run on from the
    # live counter, so only >= holds.  (The control is the mt-1 arm above.)
    for rec in ("resume 1 12", "retry 12"):
        kw = rec.split()[0]
        ok_clean(set_spec_flag(base[:ix] + spec_edges(12, int(mt) - 1, carry) + [rec]
                               + base[ix:]),
                 "a '%s' between the 0 and the next row: a counter that ran on passes" % kw)
        faults_with(set_spec_flag(base[:ix] + spec_edges(12, int(mt) + 5, carry) + [rec]
                                  + base[ix:]), "and the rewind at line",
                    "...and a row below the edge's <mt> after a '%s' is a fault" % kw)


def case_spec_where():
    """Positions SV_SpecStart never writes a window in.  The clean twins pass on
    the pre-381 reccheck too: they show the fault is the position, not the edges."""
    base = build()
    ii = [i for i, l in enumerate(base) if l.startswith("inend ")][0]
    ie = [i for i, l in enumerate(base) if l.startswith("end ")][0]
    s1, s0 = spec_edges(PACKETS, *base[ii].split()[1:3])
    ok_clean(set_spec_flag(base[:ii] + [s1, s0] + base[ii:]),
             "its clean twin: a window just before the trailer passes")
    for lines, what in (
            (base[:ii] + [s1, base[ii], s0] + base[ii + 1:], "a window spanning 'inend'"),
            (base[:ii] + [s1] + base[ii:ie + 1] + [s0] + base[ie + 1:],
             "a window spanning 'inend' and 'end'"),
            (base[:ii + 1] + [s1, s0] + base[ii + 1:], "a window between 'inend' and 'end'"),
            (base + [s1, s0], "a window after 'end'")):
        faults_with(set_spec_flag(lines), "after the trailer", "%s is a fault" % what)
    f, _ = run(set_spec_flag(base[:ii] + [s1] + base[ii:]))
    check(len(f) == 1 and "never closed" in f[0],
          "a window open across the trailer is one fault, 'never closed'")
    if len(f) != 1:
        print("        got: %s" % (f or "NO FAULT"))

    # pm_verify refuses this one too (sv_ccmds.c "a spec edge inside a ghost window").
    def ghosted(lines):
        fx = [i for i, l in enumerate(lines) if l.startswith("flags ")][0]
        lines[fx] = "flags %d" % (int(lines[fx].split()[1]) | 64)     # TF_GHOST
        return lines
    b = spectated()
    i1, i0 = spec_line(b, 1), spec_line(b, 0)
    faults_with(ghosted(b[:i1] + ["ghost 1 12"] + b[i1:i0 + 1] + ["ghost 0 12"] + b[i0 + 1:]),
                "inside the ghost window opened at line",
                "a spec window inside a ghost window is a fault")
    ok_clean(ghosted(b[:i1] + ["ghost 1 12", "ghost 0 12"] + b[i1:]),
             "its clean twin: a ghost window just before the spec window passes")

    # Clean twins: case_spec_next_row_restates' windows just before the pause.
    for why in ("drop", "retry"):
        v = build(ver=10, sessions=[(15, 3, why)])
        sx = [i for i, l in enumerate(v) if l.startswith("session ")][0]
        s = v[sx].split()
        faults_with(set_spec_flag(v[:sx] + spec_edges(16, s[2], s[3]) + v[sx:]),
                    "between the 'pause' at line",
                    "a window between a '%s' pause and its session is a fault" % why)


def case_spec_flag_and_finish():
    faults_with(set_spec_flag(build()), "says spectated, but there is no 'spec' window",
                "TF_SPEC with no window is a fault")
    faults_with(spectated(flag=False), "does not say spectated",
                "a window with TF_SPEC clear is a fault")
    faults_with([l for l in spectated() if not l.startswith("spec 0 ")],
                "'spec 1' is never closed", "a window left open at the finish is a fault")
    # A live part file copied during a hold ends at its `spec 1`; its flags line
    # is still the `flags 0` reserved at open.
    b = spectated(flag=False)
    f, n = run(b[:spec_line(b, 1) + 1], name="t.part")
    check(not f, "a part file (no end) with an open window: no fault")
    if f:
        print("        %s" % f)
    check(any("still open" in x for x in n), "...and the open window is a note")
    f, _ = run([l for l in b if l.split()[0] not in ("inend", "end")], name="t.part")
    check(not f, "a part file with a closed window and flags 0: no fault")
    if f:
        print("        %s" % f)


def case_spec_unknown_why_is_a_note():
    notes_with(spectated(why="max"), "spec reason 'max' is not one this tool knows",
               "an unknown <why> is a note, not a fault")


def case_spec_below_v9_is_unknown():
    b = build(ver=8)
    ix = [i for i, l in enumerate(b) if l.startswith("in ")][12]
    notes_with(b[:ix] + spec_edges(12, 1, 0) + b[ix:],
               "unknown record 'spec'",
               "a spec record in a v8 file stays an unknown-record note")


# Patch 416.  32 lowercase hex, and deliberately not a round number or a
# repeating pattern: a fixture whose value would still parse after a truncation
# tests the truncation less than it looks like it does.
NONCE = "1bf8d0a2e3c94f6712ab34cd56ef7890"


def case_nonce_header():
    """THE KEY IS ADDITIVE AND ITS SHAPE IS EXACT.  Patch 416.

    The shape arm is the one that matters: the failure this will actually have
    is a half-applied patch writing an empty or truncated key, which reads to
    every later consumer as a run that simply had no nonce."""
    b = insert_before(build(), "begin", "nonce " + NONCE)
    ok_clean(b, "a v9 file with a nonce header key passes with 0 faults")
    _, n = run(b)
    check(not n, "...and emits no notes")
    if n:
        print("        %s" % n)

    # THE CONTROL, and it is the whole reason absence may not be a finding:
    # every recording written before Patch 416 is this file.
    f, n = run(build())
    check(not f and not n, "no nonce key at all is neither a fault nor a note")

    faults_with(insert_before(build(), "begin", "nonce " + NONCE[:31]),
                "not 32 lowercase hex", "a 31-digit nonce is a fault")
    faults_with(insert_before(build(), "begin", "nonce " + NONCE.upper()),
                "not 32 lowercase hex", "an uppercase nonce is a fault")
    faults_with(insert_before(build(), "begin", "nonce"),
                "not 32 lowercase hex", "an empty nonce key is a fault")
    notes_with(insert_before(build(ver=8), "begin", "nonce " + NONCE),
               "is not part of v8",
               "the key in a v8 file is a note: v9 is where it was added")


def case_nonce_record():
    """The resumed session's own nonce, in the body.

    IT SITS INSIDE THE OPEN PAUSE, which for a sample or an `in` row is a fault
    -- those say something moved.  This says a client attached, which is exactly
    what happens between the park and the first move of the new session."""
    b = insert_before(build(**V10), "session", "nonce 3 " + NONCE)
    ok_clean(b, "a body nonce between the pause and its session passes clean")
    _, n = run(b)
    check(not n, "...and emits no notes: a resume re-issues by design")
    if n:
        print("        %s" % n)

    faults_with(insert_before(build(**V10), "session", "nonce 3 " + NONCE[:31]),
                "not 32 lowercase hex", "a short nonce record is a fault")
    faults_with(insert_before(build(**V10), "session", "nonce " + NONCE),
                "takes <mt> <hex32>", "a nonce record without <mt> is a fault")
    faults_with(insert_before(build(**V10), "session", "nonce x " + NONCE),
                "takes <mt> <hex32>", "a non-integer <mt> is a fault")

    # A NOTE AND NOT A FAULT.  The writer only reaches the body form from a
    # resume, so a `nonce` written where no pause is open -- here, after the
    # `session` that closed it -- is a writer that has drifted from its grammar.
    # It is still a file a reader can use, which is what keeps it a note.
    #
    # THE FIRST CUT OF THIS ARM TESTED THE WRONG THING: it put the record in a
    # file with no pause at all, which the v10 gate now makes an unknown record
    # -- so it passed while saying nothing about position.  Review caught the
    # predicate; this catches it staying fixed.
    notes_with(insert_before(build(**V10), "end", "nonce 3 " + NONCE),
               "outside an open 'pause'",
               "a body nonce after its session closed the pause is a note")

    notes_with(insert_before(build(), "end", "nonce 3 " + NONCE),
               "unknown record 'nonce'",
               "a nonce record in a v9 file stays an unknown-record note: the "
               "record can only come from a resume, and a resume makes it v10")


def case_nonce_flag():
    """The answer bit against the number it answers.  ONE WAY ONLY.

    Patch 416.  A file carrying TF_NONCE must state a nonce; a file stating one
    need not carry the bit, and that asymmetry is the whole design -- every
    recording written before 416 states nothing and answers nothing, and a
    client that simply did not answer is not a finding."""
    b = head(build(), "flags", str(131072))
    faults_with(b, "states no nonce",
                "TF_NONCE with no nonce anywhere is a fault")

    ok_clean(insert_before(head(build(), "flags", str(131072)), "begin",
                           "nonce " + NONCE),
             "TF_NONCE with a header nonce passes clean")

    # The bit answered by a BODY record, which is what a resumed session writes.
    ok_clean(insert_before(head(build(**V10), "flags", str(131072 + 16384)),
                           "session", "nonce 3 " + NONCE),
             "TF_NONCE answered by a body nonce alone passes clean")

    # THE CONVERSE, and it may never become a fault.
    ok_clean(insert_before(build(), "begin", "nonce " + NONCE),
             "a nonce with the bit clear is not a finding")

    # The version gate: a v5 file takes its flags from a stat and has no header
    # key to state (a lifted stage, or cl_lobbytime.qc's client-side writer), so
    # the pair cannot be checked there.
    ok_clean(head(build(ver=5), "flags", str(131072)),
             "TF_NONCE in a v5 file is not checked against a key it cannot have")


def over_bound(lines, val=5000):
    """-> the same lines with the first `in` row's move triple over any bound.

    THE ROW IS EDITED AND NOT APPENDED because the check is about the rows the
    file already carries: `in <pk> <mt> <carry> <fwd side up> ...`, so columns 4
    to 6 are the move triple.  A fixture that appended a row of its own would
    also have to model the packet ordinal and the movetick, and would then be
    testing the builder's arithmetic rather than the cross-check."""
    out, done = [], False
    for l in lines:
        t = l.split()
        if not done and t and t[0] == "in":
            t[4] = t[5] = t[6] = str(val)
            l = " ".join(t)
            done = True
        out.append(l)
    return out


def case_movebnd():
    """THE BOUND, THE ROWS AND THE BIT HAVE TO AGREE.  Patch 493.

    Three properties, and the arms below are in that order because each one is
    what makes the next safe:

    ABSENCE ABSTAINS.  No `movebnd` key means no bound was applied -- the server
    runs `run_movebound 0`, or its progs predate the check -- and then NEITHER
    direction may run.  That is not a hole: this tree's own Patch 358 fixtures
    carry `side=2325 / fwd=-1067` and no TF_MOVEOOR, because a harness drove
    them, and a reader that could not tell "no rule" from "no such rule yet"
    would fault honest files for predating the rule.

    THE STRONG DIRECTION IS A FAULT.  The rows and the marker are written by the
    same command, so a file holding rows over its own stated bound with the bit
    clear was either written by a recorder that stopped checking or edited by
    somebody who did not know the values are in the trace beside the bit.

    THE WEAK DIRECTION IS A NOTE.  Two honest writers produce a bit with no row
    over it -- SV_TimerInFrame stops writing rows at its line cap while
    SV_MoveBoundFrame keeps counting commands, and a `pause` epoch can hold the
    rows a marker was set beside -- and this tool can see neither.  A forger also
    has no reason to set a marker that demotes nothing."""
    # THE CONTROL, and it is every recording written before Patch 493.
    f, n = run(build())
    check(not f and not n, "no movebnd key at all is neither a fault nor a note")

    ok_clean(insert_before(build(), "begin", "movebnd 2000"),
             "a v9 file stating movebnd, with no row over it, passes clean")

    b = over_bound(insert_before(build(), "begin", "movebnd 2000"))
    faults_with(b, "does not say TF_MOVEOOR",
                "a row over the stated bound with the bit clear is a fault")
    ok_clean(head(b, "flags", str(262144)),
             "...and the same file with TF_MOVEOOR set passes clean")

    # P1083: a row above the standard 450 with TF_NOPROFILE clear is a note.
    notes_with(over_bound(build(), 451), "above the standard 450",
               "a row above the standard move size, bit clear, is a note")
    f, n = run(head(over_bound(build(), 451), "flags", str(2048)))
    check(not f and not any("above the standard" in x for x in n),
          "...and with TF_NOPROFILE set it is not")
    f, n = run(over_bound(build(), 450))
    check(not any("above the standard" in x for x in n), "exactly 450 draws no note")
    b = [l for l in over_bound(build(), 451) if not l.startswith("end ")]
    f, n = run(b, name="run.rec")
    check(not any("above the standard" in x for x in n),
          "an unclosed file (park, prefix) draws no move note -- its flags are 0")

    # The row over the bound is not judged at all when the file states no bound.
    f, n = run(over_bound(build()))
    check(not f, "an over-bound row in a file with no movebnd key is not judged")

    notes_with(head(insert_before(build(), "begin", "movebnd 2000"),
                    "flags", str(262144)),
               "line cap",
               "the bit with no row over the bound is a note that names the cap")

    # THE GATE THAT COST A RUN TO FIND.  A Multi-Session park and a save-state
    # prefix are CLOSED files whose header flags word is still the 0 written at
    # open: SV_RecFlagLine reserves a fixed width and only SV_RecClose /
    # SV_RecKeepEvidence seek back to it.  So a marker set mid-run is not in them,
    # and this arm's own first file was exactly that -- 284 rows over the stated
    # bound beside `flags 0`, which the ungated check read as tampering.
    # `run.rec` is what is_prefix() recognises, and the file has no `end`, which is
    # the same gate every other header-bit cross-check in reccheck sits behind.
    b = over_bound(insert_before(build(), "begin", "movebnd 2000"))
    b = [l for l in b if not l.startswith("end ")]
    f, n = run(b, name="run.rec")
    check(not any("TF_MOVEOOR" in x for x in f),
          "an unclosed file (a park, a save-state prefix) is not judged against "
          "its flags word at all -- it still holds the 0 written at open")
    f, n = run(b, name="t.rec")
    check(any("no 'end' record" in x for x in f),
          "...and the same rows in a file that is not a prefix FAULT on the "
          "missing trailer, so the gate is about the flags word and not a blanket "
          "exemption (%d fault(s))" % len(f))

    # SHAPE.  A non-number, and a 0 -- the writer states a bound only when it
    # applied one, so a stated 0 is a writer that drifted from its own grammar.
    faults_with(insert_before(build(), "begin", "movebnd x"),
                "not a number", "a non-numeric movebnd is a fault")
    faults_with(insert_before(build(), "begin", "movebnd 0"),
                "should be absent", "movebnd 0 is a fault: 0 means none applied")
    notes_with(insert_before(build(ver=8), "begin", "movebnd 2000"),
               "is not part of v8",
               "the key in a v8 file is a note: v9 is where it was added")


def case_profile_verdict():
    """Patch 840: the header's `inprof` and the body's `prof` name the profile
    verdict that SV_TimerProfile acts on in the same packet, so a known verdict
    that is not ok beside a clear TF_NOPROFILE is a fault (after `end`); the
    converse is a note (a loaded save carries the bit), and so is anything this
    tool does not know -- a later writer's word, a NaN the player typed."""
    ok_clean(insert_before(build(), "begin", "inprof ok 15 1 0 0 1"),
             "an ok start verdict with the bit clear passes clean")
    b = insert_before(build(), "begin", "inprof m_accel 15 1 0 1 1")
    faults_with(b, "does not say TF_NOPROFILE",
                "a bad start verdict with the bit clear is a fault")
    ok_clean(head(b, "flags", str(2048)),
             "...and the same file with TF_NOPROFILE passes clean")
    b = insert_before(insert_before(build(), "begin", "inprof ok 15 1 0 0 1"),
                      "inend", "prof changed")
    faults_with(b, "does not say TF_NOPROFILE",
                "a bad finish verdict with the bit clear is a fault")
    ok_clean(head(b, "flags", str(2048)),
             "...and with the bit set passes clean")
    notes_with(head(insert_before(build(), "begin", "inprof ok 15 1 0 0 1"),
                    "flags", str(2048)),
               "loaded save",
               "the bit with every verdict ok is a note, not a fault")
    # P1083: the server-measured move verdict is a known word, judged like the rest.
    b = insert_before(insert_before(build(), "begin", "inprof ok 15 1 0 0 1"),
                      "inend", "prof move")
    faults_with(b, "does not say TF_NOPROFILE",
                "a move finish verdict with the bit clear is a fault")
    ok_clean(head(b, "flags", str(2048)),
             "...and with the bit set passes clean, with no unknown-word note")
    # P1573/P1576: injected clicks or keys allowed, touchpad on: known words, at the start and the finish.
    for word in ("clicks", "touchpad", "keys", "keyguard"):
        b = insert_before(build(), "begin", "inprof %s 15 1 0 0 1" % word)
        faults_with(b, "does not say TF_NOPROFILE",
                    "a %s start verdict with the bit clear is a fault" % word)
        ok_clean(head(b, "flags", str(2048)),
                 "...and with the bit set passes clean")
        b = insert_before(insert_before(build(), "begin", "inprof ok 15 1 0 0 1"),
                          "inend", "prof %s" % word)
        faults_with(b, "does not say TF_NOPROFILE",
                    "a %s finish verdict with the bit clear is a fault" % word)
        ok_clean(head(b, "flags", str(2048)),
                 "...and with the bit set passes clean")
    # P1581: missing prop models are named, never faulted; a malformed line is a note.
    ok_clean(insert_before(build(), "begin", "propmiss 0"), "propmiss 0 passes clean")
    notes_with(insert_before(build(), "begin", "propmiss 2 models/a.mdl models/b.mdl"),
               "may be content skew", "missing prop models are named as possible content skew")
    notes_with(insert_before(build(), "begin", "propmiss 12 m1 m2 m3 m4 m5 m6 m7 m8"), ", ...",
               "more missing than listed says so")
    notes_with(insert_before(build(), "begin", "propmiss 1 a b"), "malformed",
               "more names than the count is malformed (a note)")
    # P1604: whether static props were checked, and how many of n are static; a malformed line is a note.
    for line in ("propstatic 0", "propstatic 1 0", "propstatic 1 2"):
        f, n = run(insert_before(insert_before(build(), "begin", "propmiss 2 models/a.mdl models/b.mdl"), "begin", line))
        check(not f and not any("propstatic" in x for x in n),
              "%r beside propmiss 2 is a known key with a known shape (no fault, no note about it)" % line)
    for line in ("propstatic 1", "propstatic 2 0", "propstatic 1 3", "propstatic 1 -1", "propstatic 0 1"):
        notes_with(insert_before(insert_before(build(), "begin", "propmiss 2 models/a.mdl models/b.mdl"), "begin", line),
                   "'propstatic' is malformed", "%r beside propmiss 2 is malformed (a note)" % line)
    # Review round 2: a propstatic beside an unreadable or absent propmiss crashed (int vs str) or passed unchecked.
    for pm in ("propmiss 215x", "propmiss 1 a b", None):
        b = insert_before(build(), "begin", "propstatic 1 1")
        if pm:
            b = insert_before(b, "begin", pm)
        notes_with(b, "no readable 'propmiss'", "propstatic 1 1 beside %s is a note, not a crash" % (pm or "no propmiss"))
    f, n = run(insert_before(insert_before(build(), "begin", "propmiss 1 models/rail x.mdl"), "begin", "propstatic 1 1"))
    check(not f and not any("malformed" in x for x in n) and any("rail x.mdl" in x for x in n),
          "a name with a no-break space is one name, as the writer joined it (split on space/tab only)")
    # P1576: the guard values beside the verdict; a malformed line is a note.
    ok_clean(insert_before(insert_before(build(), "begin", "inprof ok 15 1 0 0 1"), "begin", "inguard 1 11 1 0 1"),
             "an inguard header with five numbers passes clean")
    notes_with(insert_before(build(), "begin", "inguard 1 11"), "not five numbers",
               "a short inguard header is a note")
    notes_with(insert_before(build(), "begin", "inprof bogus 15 1 0 0 1"),
               "not one this tool knows", "an unknown start verdict is a note")
    notes_with(insert_before(build(), "inend", "prof bogus"),
               "not one this tool knows", "an unknown finish verdict is a note")
    ok_clean(head(insert_before(build(), "begin", "inprof m_accel 15 1 0 nan 1"),
                  "flags", str(2048)),
             "a NaN in the report is not a fault of its own")
    notes_with(insert_before(build(), "begin", "inprof ok 15 1 0"),
               "fields after its verdict", "a short inprof is a note")
    faults_with(insert_before(build(), "inend", "prof"),
                "'prof' takes one verdict word", "a bare prof is a fault")
    b = insert_before(build(), "begin", "inprof m_accel 15 1 0 1 1")
    b = [l for l in b if not l.startswith("end ")]
    f, n = run(b, name="run.rec")
    check(not any("TF_NOPROFILE" in x for x in f),
          "an unclosed file is not judged against its flags word")


def case_controller_mark():
    """P1694: `pad 1`, a finish record (the run used a controller). Display only: every oddity is a note,
    never a fault; a header `pad` is not part of the format."""
    def pad_notes(lines):
        f, n = run(lines)
        return f, [x for x in n if "pad" in x]

    def fin(b, *recs):
        b = insert_before(b, "inend", "prof ok")
        for x in recs:
            b = insert_before(b, "inend", x)
        return b

    f, n = pad_notes(fin(build(), "pad 1"))
    check(not f and not n, "a finish with pad 1 passes clean, no pad note")
    _f, _n, out = run(fin(build(), "pad 1"), report=True)
    check("pad_end" in out, "the report prints the finish's controller mark")
    f, _n = run(insert_before(build(), "begin", "pad 1"))
    check(not f, "a header pad (not written by any build) is not a fault")
    notes_with(fin(build(), "pad 2"), "only as 'pad 1'", "a finish pad 2 is a note, not a fault")
    f, _n = run(fin(build(), "pad"))
    check(not f, "a bare pad record is not a fault")
    notes_with(fin(build(), "pad 1", "pad 1"), "'pad' records", "two finish pad records are a note")


def case_platform_mark():
    """P1603: the header's `plat` is the start's platform mark, latched with `inprof` in one packet
    (1 = spoke without in_rawinput); the finish's `plat` record is the run's, which only rises.
    Every disagreement is a note; only a record this writer cannot produce is a fault."""
    win, lin = "inprof ok 15 1 0 0 1", "inprof ok 14 0 0 0 1"

    def plat_notes(lines):
        f, n = run(lines)
        return f, [x for x in n if "plat" in x]

    def linux(head_plat=True, end_plat="plat 1"):
        b = insert_before(build(), "begin", lin)
        if head_plat:
            b = insert_before(b, "begin", "plat 1")
        b = insert_before(b, "inend", "prof ok")
        if end_plat:
            b = insert_before(b, "inend", end_plat)
        return b

    f, n = plat_notes(linux())
    check(not f and not n, "a Linux run (header plat 1, finish plat 1, verdict ok) passes clean, no plat note")
    if f or n:
        print("        faults=%s notes=%s" % (f, n))
    _f, _n, out = run(linux(), report=True)
    check("plat_end" in out and "plat " in out, "the report prints the start's and the run's mark")
    f, n = plat_notes(insert_before(insert_before(build(), "begin", win), "inend", "prof ok"))
    check(not f and not n, "a Windows run with no plat anywhere passes clean")
    f, n = plat_notes(head(insert_before(build(), "begin", "inprof platform 14 0 0 0 1"),
                           "flags", str(2048)))
    check(not f and not n, "a pre-P1603 Linux file (verdict platform, no plat) is not compared")
    notes_with(linux(head_plat=False, end_plat=None), "one packet wrote both",
               "a spoken report without in_rawinput and no header plat is a note")
    notes_with(insert_before(insert_before(build(), "begin", win), "begin", "plat 1"),
               "one packet wrote both", "header plat 1 over an in_rawinput report is a note")
    f, n = plat_notes(head(insert_before(insert_before(build(), "begin", "inprof silent 0 0 0 0 0"),
                                         "begin", "plat 1"), "flags", str(2048)))
    check(not f and not n, "an all-0 silent report is not compared (the file cannot say it arrived)")
    f, n = plat_notes(head(insert_before(insert_before(build(), "begin", "inprof silent 14 0 0 0 1"),
                                         "begin", "plat 1"), "flags", str(2048)))
    check(not f and not n, "silent with numbers (no inguard) and plat 1 passes clean: the report arrived")
    notes_with(head(insert_before(build(), "begin", "inprof silent 14 0 0 0 1"), "flags", str(2048)),
               "one packet wrote both", "silent with numbers, no in_rawinput, no plat is a note")
    f, n = plat_notes(insert_before(insert_before(build(), "begin", "inprof ok 0 0 0 0 0"), "begin", "plat 1"))
    check(not f and not n, "a non-silent verdict with an all-0 report and plat 1 passes clean (writer's rule)")
    f, n = plat_notes(head(insert_before(insert_before(build(), "begin", "inprof platform 14 0 0 0 1"),
                                         "begin", "plat 1"), "flags", str(2048)))
    check(not f and not n, "sv_rank_linux 0: verdict platform beside plat 1 passes clean")
    notes_with(head(insert_before(insert_before(build(), "begin", "inprof platform 15 1 0 0 1"),
                                  "begin", "plat 1"), "flags", str(2048)),
               "one packet wrote both", "platform beside plat 1 over an in_rawinput report is a note")
    notes_with(insert_before(build(), "begin", "inprof ok 14 0 0 nan 1"), "one packet wrote both",
               "a NaN in the report does not stop the comparison")
    notes_with(linux(end_plat=None), "a mark only rises",
               "header plat 1 with a finish that wrote no plat is a note")
    f, n = plat_notes(insert_before(insert_before(insert_before(build(), "begin", win), "inend", "prof ok"),
                                    "inend", "plat 1"))
    check(not f and not n, "a Windows start raised by a later session (finish plat 1 only) passes clean")
    b = insert_before(build(), "begin", lin)
    b = insert_before(b, "begin", "plat 1")
    f, n = plat_notes(b)
    check(not f and not n, "kept evidence (no finish prof) is not judged for the finish's mark")
    notes_with(insert_before(build(), "begin", "plat 0"), "only when it is non-zero",
               "a header plat 0 is a note")
    notes_with(insert_before(build(), "begin", "plat x"), "not an integer",
               "a header plat that is not an integer is a note")
    faults_with(linux(end_plat="plat x"), "'plat' takes one integer", "a finish plat x is a fault")
    faults_with(linux(end_plat="plat"), "'plat' takes one integer", "a bare finish plat is a fault")
    notes_with(linux(end_plat="plat 0"), "only when it is non-zero", "a finish plat 0 is a note")
    _f, n = run(linux())
    check(not any("not part of v9" in x for x in n), "plat is a v9 header key")


def clk(behind, wall=60.0, stalls=0, cred=0.0, debt=None, bound=1):
    """A `clk` line.  `debt` defaults to `behind`."""
    if debt is None:
        debt = behind
    return "clk %g 0.2 0.5 %.3f %d %.3f %.3f %.3f" % (bound, wall, stalls, cred, debt, behind)


def case_slow_clock():
    """Patch 840: the finish's `clk` states its bound and the measure (summed
    debt rises), so the bit is judged from the file alone: clearly behind with
    TF_SLOWCLOCK clear is a fault, clearly not with it set is a note, bound 0
    judges nothing.  What the measure means is the writer's (SV_ClockFrame)."""
    slow = clk(48.8, 99.0)
    honest = clk(0.0, 9.6, 1, 0.5, -0.32)
    ok_clean(insert_before(build(), "inend", honest),
             "an honest clk (one stall, surplus after it) with the bit clear passes clean")
    b = insert_before(build(), "inend", slow)
    faults_with(b, "does not say TF_SLOWCLOCK", "48.8 s behind with the bit clear is a fault")
    ok_clean(head(b, "flags", str(524288)), "...and with TF_SLOWCLOCK set passes clean")
    notes_with(head(insert_before(build(), "inend", honest), "flags", str(524288)),
               "under its own bound", "the bit over an honest clk is a note")
    ok_clean(insert_before(build(), "inend", clk(48.8, 99.0, bound=0)),
             "bound 0 (off) judges nothing")
    faults_with(insert_before(build(), "inend", clk(1.3, 300.0, debt=0.0)),
                "does not say TF_SLOWCLOCK",
                "1.3 s behind after the debt was repaid (debt 0) is still slow")
    ok_clean(insert_before(build(), "inend", clk(1.0)),
             "exactly at the bound is not judged slow with the bit clear")
    ok_clean(head(insert_before(build(), "inend", clk(1.0)), "flags", str(524288)),
             "...nor judged honest with the bit set")
    ok_clean(insert_before(build(), "inend", "clk 1 0.2 0.5 9 1 0.5 -0.4 0"),
             "a negative debt (surplus) is legal")
    faults_with(insert_before(build(), "inend", "clk 1 0.2 0.5 99 0 0"),
                "'clk' takes 8", "a short clk is a fault")
    faults_with(insert_before(build(), "inend", "clk 1 0.2 0.5 -9 0 0 0 0"),
                "'clk' takes 8", "a negative wall is a fault")
    faults_with(insert_before(build(), "inend", "clk 1 0.2 0.5 9 0 0 nan 0"),
                "'clk' takes 8", "a NaN clk field is a fault")
    f, n, out = run(insert_before(build(), "inend", slow), report=True)
    check("clk" in out and "behind 48.800" in out, "-v prints the clk line with how far behind")
    b = [l for l in insert_before(build(), "inend", slow) if not l.startswith("end ")]
    f, n = run(b, name="run.rec")
    check(not any("TF_SLOWCLOCK" in x for x in f),
          "an unclosed file is not judged against its flags word")


def case_angle_control():
    """THE PAIR THAT MUST PASS.  Everything below is a mutation of this one, so
    a fault here would make every arm under it unreadable."""
    L = build(sweep=128)                # 0.70 deg a move, 28 deg over the run
    f, n = run(L, view=view_for(L))
    check(not f, "a sidecar built from the recording's own rows passes clean")
    if f:
        print("        %s" % f)
    check(any("0.00% of joined moves" in x for x in n)
          or not any("BLIND" in x for x in n),
          "...and the check says it actually compared something")


def case_angle_blind_is_said_out_loud():
    """A FIXTURE THAT CANNOT FAIL MUST SAY SO.  build()'s default camera never
    turns, and a still run agrees with every other still run to 0.003 deg --
    three files in data/ are in exactly that state.  Reporting that as a pass
    is how a check that discriminates nothing gets believed."""
    L = build()                         # sweep 0: the camera is nailed down
    f, n = run(L, view=view_for(L))
    check(not f, "a still run with a matching sidecar is not a fault")
    check(any("down to a flat" in x for x in n),
          "...and the checker says what the sweep rule is reduced to (a flat "
          "3 deg cut), not that it passed")
    if not any("down to a flat" in x for x in n):
        print("        notes=%s" % n)


def case_angle_rotated():
    """The whole sidecar turned. 5 deg against a 0.70 deg/move sweep is 7x the
    tick's own travel; 2 deg would be under the cut and is not claimed."""
    L = build(sweep=128)
    f, _ = run(L, view=view_for(L, rot=5.0))
    check(any("does not describe this recording" in x for x in f),
          "a sidecar rotated 5 deg is caught")
    if not any("does not describe this recording" in x for x in f):
        print("        got: %s" % (f or "NO FAULT"))


def case_angle_one_frame_rule():
    """THE HOLE THE SWEEP RULE LEAVES, AND WHAT CLOSES IT.

    Normalising by the tick's own sweep makes a lie smaller than that sweep
    invisible -- 0.5 deg against 0.70 deg a move is 0.71x, and the cut is 3.
    A tick that held exactly one rendered frame does not need the normalisation
    at all: the usercmd was built from that frame, so the two files carry the
    same number and the difference is the print rounding plus the wire quantum.

    THIS ARM USED TO ASSERT THE OPPOSITE and passed after the rule existed,
    because it matched one fault STRING rather than the verdict -- the new rule
    words its finding differently.  Assert the verdict.
    """
    L = build(sweep=128, packets=400)
    clean, _ = run(L, view=view_for(L))
    check(not clean, "400 moves and a matching sidecar is still clean")
    f, _ = run(L, view=view_for(L, rot=0.5))
    check(any("the sidecar is not this recording's" in x for x in f),
          "a 0.5 deg rotation is caught on the ticks that held one frame")
    if not f:
        print("        NO FAULT")


def case_split_part_rows_are_not_joined():
    """Patch 893: the server runs a usercmd of several ticks one tick per part, and a later part's
    row (fl 8) carries the COMMAND's angles at a tick where the client drew a later frame.  The
    one-frame rule must skip those rows -- and the same rows without the bit must fault, or the bit
    is not what passes them."""
    L = build(sweep=128, packets=400)
    view = view_for(L)

    def split(bit, keep="", step=1, header=True):
        # A later part repeats its usercmd (packet, moves, angles, buttons) one tick on; `keep` names
        # what the forged row keeps of its own instead ("angles" -- the fixture turns every row -- or
        # "packet").
        out, prev, k = [], None, 0
        for l in L:
            if header and l == "begin":
                out.append("tickparts 1")
            if l.startswith("in "):
                f = l.split()
                if prev is not None:
                    k += 1
                    if k % 2 == 0:
                        own = f[:]
                        f[1] = prev[1]
                        f[4:11] = prev[4:11]
                        if keep == "angles":
                            f[7:10] = own[7:10]
                            f[8] = "%.4f" % (float(own[8]) + 5.0)   # and off its frames: joined, it faults
                        elif keep == "packet":
                            f[1] = own[1]
                        f[2] = str(int(prev[2]) + step)
                        f[11] = str(int(f[11]) | bit)
                        l = " ".join(f)
                prev = f
            out.append(l)
        return out

    def joined(f, n=()):
        # P1877: every other row a tick or two stale is a delay wobbling between two offsets, so the one-frame rule
        # joins at both (BLIND) where it used to fault; either way the rows were joined.
        return any("not this recording" in x or "does not describe" in x for x in f) or \
            any("(P1877)" in x and "so it joined at +0/" in x for x in n)

    f, n = run(split(8), view=view)
    check(not joined(f, n), "a later part's row (fl 8) with the command's angles is not joined to its tick's frame")
    if f:
        print("        %s" % f)
    check(not any("not a split's later part" in x for x in n), "...and draws no note")
    for what, kw in (("whose angles differ from the row before and its frames", dict(keep="angles")),
                     ("whose packet differs from the row before", dict(keep="packet")),
                     ("two ticks after the row before", dict(step=2)),
                     ("in a file without `tickparts 1`", dict(header=False))):
        f, n = run(split(8, **kw), view=view)
        check(joined(f, n) and any("not a split's later part" in x for x in n),
              "an fl 8 row %s is joined (and faults, or joins at two offsets: P1877) and is noted" % what)
    f, n = run(split(0), view=view)
    check(joined(f, n), "...and the same rows without fl 8 are joined (the control)")

    def chain(length, at=100):
        # One usercmd's later parts: rows at+1 .. at+length repeat row `at` one tick apart.
        out, rows, head = [], 0, None
        for l in L:
            if l == "begin":
                out.append("tickparts 1")
            if l.startswith("in "):
                f = l.split()
                if rows == at:
                    head = f
                elif head is not None and at < rows <= at + length:
                    f[1] = head[1]
                    f[4:11] = head[4:11]
                    f[2] = str(int(head[2]) + rows - at)
                    f[11] = str(int(f[11]) | 8)
                    l = " ".join(f)
                rows += 1
            out.append(l)
        return out

    # A hostile header rate must fault, not raise: the cap divides by it (reviews 5 and 6).
    def header(L2, key, val):
        return [("%s %s" % (key, val)) if l.startswith(key + " ") else l for l in L2]
    for bad, says in (("nan", "is not a usable rate"), ("inf", "is not a usable rate"),
                      ("1e-320", "is not a usable rate"), ("1e308", "is not a usable rate"),
                      ("abc", "is not positive")):
        try:
            f, _ = run(header(chain(5), "tickrate", bad), view=view)
            check(any(x.startswith("tickrate ") and says in x for x in f),
                  "a header tickrate of %s is a fault (%s), not a crash" % (bad, says))
        except Exception as ex:          # noqa: BLE001 -- the finding is that it raised
            check(False, "a header tickrate of %s is a fault, not a crash (raised %s)" % (bad, type(ex).__name__))
    f, _ = run(header(chain(5), "movetickrate", "abc"), view=view)
    check(any("movetickrate 'abc' is not a number" in x for x in f), "a non-number movetickrate is a fault")
    # A sample time no run tick can hold (a file with no `in` rows reads its angles off the samples).
    Ls = build(inputs=False, instart=False, inend=False)
    k = next(i for i, l in enumerate(Ls) if l[:1].isdigit() and not l.startswith("-") and float(l.split()[0]) >= 0)
    Ls[k] = "1e12" + Ls[k][len(Ls[k].split()[0]):]
    try:
        f, _ = run(Ls)
        check(any("cannot be a run tick" in x for x in f), "a sample at 1e12 s is a fault, not a crash")
    except Exception as ex:              # noqa: BLE001
        check(False, "a sample at 1e12 s is a fault, not a crash (raised %s)" % type(ex).__name__)

    # The cap does not rise with a forged rate: at 1 ms a chain of 100 still passes the 128 Hz cap of 64.
    Lf = header(header(chain(100), "tickrate", "0.001"), "movetickrate", "0.001")
    f, n = run(Lf, view=view)
    check(any(x.startswith("36 'in' row(s) flagged fl 8 are not") for x in n),
          "a header rate of 1 ms does not lift the chain cap past 64")

    cap = math.ceil(0.5 / TICK)
    f, n = run(chain(cap), view=view)
    check(not any("not a split's later part" in x for x in n),
          "a chain of %d later parts (one 500 ms usercmd) is a split" % cap)
    f, n = run(chain(cap + 1), view=view)
    check(any(x.startswith("1 'in' row(s) flagged fl 8 are not") for x in n),
          "...and the row past it is joined and noted")
    f, _ = run(insert_before(build(), "inend", "in 0 0 0 0 0 0 0 0 0 0 16"))
    check(any("fl 16 is outside 0..15" in x for x in f), "fl 16 is still outside the grammar")


def case_angle_one_frame_rule_reaches_a_still_camera():
    """AND IT WORKS WHERE THE SWEEP RULE CANNOT WORK AT ALL.

    build()'s default camera never turns, which is every 416-419 fixture and
    nearly every run the fleet records.  The sweep rule has nothing to divide
    by and says BLIND; the one-frame rule does not care whether anything moved.
    Before this existed the checker returned early on BLIND and a sidecar from
    another still run at another heading drew no finding of any kind.
    """
    L = build(packets=400)              # sweep 0: the camera is nailed down
    clean, n = run(L, view=view_for(L))
    check(not clean, "a still run with its own sidecar is still not a fault")
    check(any("one-frame rule is what discriminated" in x for x in n),
          "...and the checker names which rule did the discriminating")
    f, _ = run(L, view=view_for(L, rot=0.5))
    check(any("the sidecar is not this recording's" in x for x in f),
          "a 0.5 deg rotation IS caught on a camera that never turned")
    if not f:
        print("        NO FAULT")


def case_angle_one_frame_rule_needs_v9():
    """AND THE EXEMPTION IS LOAD-BEARING.  Below v9 the `in` row carries
    .v_angle, which SV_RunCmd leaves stale while fixangle is set: ahop_coast's
    saves put honest one-frame ticks 176 deg out.  Applying a 0.05 deg cut to
    those files would fault the corpus, not a cheat."""
    L = build(sweep=128, packets=400, ver=7)
    f, _ = run(L, view=view_for(L, rot=0.5))
    check(not f, "the same rotation is NOT claimed on a pre-v9 recording")
    if f:
        print("        got: %s" % f)


def case_angle_one_frame_rule_says_when_it_is_thin():
    """A FAST CLIENT TAKES THE RULE'S COVERAGE AWAY, and the checker has to say
    that rather than report a quiet pass.  Three frames a tick is what 250 fps
    against a 100 Hz mover looks like; on the real pair it left 5 one-frame
    ticks of 1740, and 5 samples is not a verdict."""
    L = build(sweep=128, packets=400)
    f, n = run(L, view=view_for(L, rot=0.5, dense=3))
    check(not f, "three frames a tick leaves nothing for the one-frame rule "
                 "and it does not guess")
    check(any("what is left is the sweep rule" in x for x in n),
          "...and it says the pair is being judged by the loose rule only")
    if not any("what is left is the sweep rule" in x for x in n):
        print("        notes=%s" % n)


def case_angle_one_frame_rule_cannot_be_armed_on_a_slice():
    """THE DISARM A REVIEWER FOUND, AND IT IS THE INTERESTING ONE.

    `len(solo)` counts ticks that held one frame IN THE .view, and the .view is
    the attacker's file.  So a count alone is a number they set: keep enough
    honest one-frame ticks to satisfy it, put two frames on every tick you lie
    about, and the rule arms, looks only at the honest ones, and prints the
    cleanest line it can produce while most of the sidecar is never examined.
    Measured before the fix: 150 solo of 334 joined, the other 184 two degrees
    out, verdict `ok`, no fault, NO NOTE.  The fix is that coverage is a
    fraction and the fraction arms the rule.
    """
    L = build(sweep=128, packets=400)
    f, n = run(L, view=view_for(L, rot=2.0, lo=0.3, dense=2, dense_lo=0.3))
    check(not any("the sidecar is not this recording's" in x for x in f),
          "the padded ticks are still not examined -- that part is physics")
    check(any("held one rendered frame" in x and "under the" in x
              and "it needs" in x for x in n),
          "...but the pair no longer passes quietly: the coverage is said, and "
          "the note names the gate that bit")
    if not any("it needs" in x for x in n):
        print("        notes=%s" % n)
    # CONTROL: the same lie WITHOUT the padding is caught, so the arm is about
    # the padding and not about 2 degrees being too small to see.
    f2, _ = run(L, view=view_for(L, rot=2.0, lo=0.45))
    check(any("the sidecar is not this recording's" in x for x in f2),
          "CONTROL: the same 2 deg lie with one frame a tick is caught")


def case_angle_nan_is_a_fault_not_a_skip():
    """NOT COMPARABLE IS NOT A PASS.  `nan` parses as a float, survives the
    numeric check, and then raises inside the tick join -- which rcptcheck
    catches as "the cross-check did not run", leaving the receipt VALID and the
    review page with no angle verdict at all.  One token, in a file the client
    writes and signs, suppressing the whole comparison."""
    L = build(sweep=128, packets=400)
    f, _ = run(L, view=view_for(L, rot=5.0, nan_at=3))
    check(any("not a finite number" in x for x in f),
          "a NaN in the tick column is a fault of its own")
    check(any("does not describe this recording" in x
              or "the sidecar is not this recording's" in x for x in f),
          "...and the rest of the sidecar is still compared, not abandoned")
    if not f:
        print("        NO FAULT")


def with_ghost(lines, a, b):
    """Declare a ghost window over run ticks [a, b] in an existing fixture.

    A HELPER RATHER THAN A build() ARGUMENT because the two records and the
    flag bit are all it takes, and threading a parameter through the builder
    for one arm is how build() got fifteen of them.
    """
    out = []
    for l in lines:
        if l.startswith("flags "):
            out.append("flags %d" % (int(l.split()[1]) | 64))      # TF_GHOST
            continue
        if l.startswith("end "):
            out.append("ghost 1 %d" % a)
            out.append("ghost 0 %d" % b)
        out.append(l)
    return out


def view_for_samples(lines, rot=0.0):
    """A sidecar built from the SAMPLE rows, for a file with no `in` records.

    check_rec falls back to that stream whenever a recording carries no inputs,
    and the fallback's angles are .v_angle at every version -- which is the
    thing the tight rule must not be pointed at.
    """
    out = ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"]
    for l in lines:
        tok = l.split()
        if len(tok) < 9:
            continue
        try:
            st = float(tok[0])
        except ValueError:
            continue        # a record line, not a sample
        if st < 0:
            continue
        tk = int(round(st / TICK))
        yaw = ((float(tok[8]) + rot) + 180.0) % 360.0 - 180.0
        out.append("%.4f %d %d %.2f %.2f 0"
                   % (10.0 + st, 1000 + tk, tk, float(tok[7]), yaw))
    return out


def case_angle_omission_does_not_read_as_cover():
    """THE CHEAPER DISARM, AND THE ONE A COUNT OR A RATIO OVER `joined` MISSES.

    Coverage was `len(solo) / joined` and `joined` only counts moves the
    sidecar put a frame on -- so DELETING frames shrank both sides and the
    ratio stayed at 100%.  Measured by a reviewer on p417/s with the middle 40%
    of the sidecar removed: `399 of 399 joined ticks held one frame (100%)`,
    verdict ok, no note, for a file describing 60% of the run.  The denominator
    is now the RECORDING's move count, which the client does not write.
    """
    L = build(sweep=128, packets=400)
    full = view_for(L)
    head, body = full[:4], full[4:]
    thin = head + body[:int(0.45 * len(body))]      # the rest simply not there
    f, n = run(L, view=thin)
    check(not any("the sidecar is not this recording's" in x for x in f),
          "the missing stretch is not examined -- that part is physics")
    check(any("it needs" in x for x in n),
          "...but dropping frames no longer reads as full cover")
    if not any("it needs" in x for x in n):
        print("        notes=%s" % n)


def case_angle_tight_rule_abstains_where_the_epoch_moves():
    """A RESUME, A RETRY, A PAUSE OR A SESSION MOVES THE TICK EPOCH.

    The join is `view.ticks == in.mt - instart`, but the sidecar's column is
    STAT_FS_TIMERTICKS, which subtracts frozen ticks and carries restored ones
    (SV_TickCounted).  After one of those records the header's `instart` no
    longer describes the epoch, and a mis-joined row is an arbitrary angle
    difference -- which the loose rule survives and a 0.05 deg rule does not.
    NOT MEASURED ON A REAL PAIR: no v9 file in the corpus has one, so this
    abstains on a mechanism read out of the recorder rather than on data.
    """
    L = build(sweep=128, packets=400)
    good, _ = run(L, view=view_for(L, rot=0.5))
    check(any("the sidecar is not this recording's" in x for x in good),
          "CONTROL: without a resume the 0.5 deg lie is caught")
    R = [l for l in L]
    R.insert(next(i for i, l in enumerate(R) if l.startswith("in ")),
             "resume 20260101-000000-0")
    f, n = run(R, view=view_for(R, rot=0.5))
    check(not any("the sidecar is not this recording's" in x for x in f),
          "a recording carrying a resume is not judged by the tight rule")
    check(any("resume" in x and "tight" in x for x in n),
          "...and the note says that is why")
    if not any("resume" in x and "tight" in x for x in n):
        print("        notes=%s" % n)


def case_angle_tight_rule_is_keyed_on_the_source_not_the_version():
    """THE EXEMPTION HAS TO FOLLOW THE ANGLES, NOT THE VERSION NUMBER.

    check_rec falls back to the `samples` stream whenever a file carries no
    `in` rows, and SV_RecOpen allows that at ANY version -- so a v9 file of
    that shape would have armed a 0.05 deg cut against .v_angle, which
    SV_RunCmd leaves stale under fixangle.  Measured by a reviewer with only
    the version gate lifted: 11 honest pre-v9 pairs fault, worst 176.19 deg.
    """
    L = build(sweep=128, packets=400, inputs=False)
    clean, _ = run(L, view=view_for_samples(L))
    check(not clean, "CONTROL: the samples-built sidecar pairs cleanly")
    if clean:
        print("        got: %s" % clean)
    f, n = run(L, view=view_for_samples(L, rot=0.5))
    check(not any("the sidecar is not this recording's" in x for x in f),
          "a v9 file with no `in` rows is not judged by the tight rule")
    check(any("samples" in x for x in n),
          "...and the note names the stream it fell back to")
    if not any("samples" in x for x in n):
        print("        notes=%s  faults=%s" % (n, f))


def run_inproc(lines, view):
    """The same pair, checked IN THIS PROCESS, so a case can reach into
    reccheck's constants.  run() shells out, which is right for everything else
    -- it tests the tool a user invokes -- but it means a monkeypatch here does
    nothing, and the first cut of the control below `passed` while measuring
    the ordinary behaviour it was supposed to be the control for.
    """
    import reccheck as rc
    d = tempfile.mkdtemp(prefix="reccheck_i")
    try:
        p = os.path.join(d, "t.rec")
        with open(p, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        v = os.path.splitext(p)[0] + ".view"
        with open(v, "w", encoding="utf-8") as f:
            f.write("\n".join(view) + "\n")
        return rc.check_view(v, rc.check_rec(p)).faults
    finally:
        shutil.rmtree(d, ignore_errors=True)


def report_inproc(lines, view):
    """run_inproc, returning the whole report (faults, notes, info)."""
    import reccheck as rc
    d = tempfile.mkdtemp(prefix="reccheck_i")
    try:
        p = os.path.join(d, "t.rec")
        with open(p, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        v = os.path.splitext(p)[0] + ".view"
        with open(v, "w", encoding="utf-8") as f:
            f.write("\n".join(view) + "\n")
        return rc.check_view(v, rc.check_rec(p))
    finally:
        shutil.rmtree(d, ignore_errors=True)


def report_rec_inproc(lines):
    """check_rec on `lines` in this process (the recording's own report: angles, angle_cmds)."""
    import reccheck as rc
    d = tempfile.mkdtemp(prefix="reccheck_r")
    try:
        p = os.path.join(d, "t.rec")
        with open(p, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        return rc.check_rec(p)
    finally:
        shutil.rmtree(d, ignore_errors=True)


def case_angle_lag_is_recovered():
    """THE CHECK DID NOT WORK OVER A NETWORK, AND EVERY LOBBY CLIENT IS REMOTE.

    The sidecar's join column is STAT_FS_TIMERTICKS -- a server stat read out
    of the last snapshot -- while the recording stamps `in.mt` when the server
    ran the move, so the two are separated by the round trip.  Measured with
    `cl_delay_packets 30` against a control run minutes apart on the same
    route: an HONEST pair read 30.2 deg max, 49.6% of one-frame ticks past cut
    and 19.9% of joined moves past the sweep cut, BOTH RULES FAULTING A CLEAN
    RUN.  The control read 0.008 deg.
    """
    L = build(sweep=128, packets=400)
    f, _ = run(L, view=view_for(L, shift=-3))
    check(not f, "a sidecar three ticks behind the recording is not a fault")
    if f:
        print("        got: %s" % f)
    # CONTROL: the shift has to be REAL, or the arm is about nothing.  Without
    # the search this same pair faults.
    L2 = build(sweep=128, packets=400)
    import reccheck as _rc
    keep = _rc.ANG_LAG_FLOOR
    _rc.ANG_LAG_FLOOR = -1.0            # no offset can ever be accepted
    try:
        r2 = report_inproc(L2, view_for(L2, shift=-3))
    finally:
        _rc.ANG_LAG_FLOOR = keep
    # P1877: it used to fault at the fallback 0; now the one-frame rule joins within a tick of the +3 the frames name.
    check(not r2.faults and "NO EXACT ALIGNMENT, NOT CLEARED (P1877)" in r2.info.get("angle_solo", ""),
          "CONTROL: with the search switched off the same pair has no exact alignment and is not cleared (%s)"
          % r2.info.get("angle_solo", "")[-40:])
    r3 = report_inproc(L2, view_for(L2, shift=-3))
    check(not r3.faults and r3.info.get("angle_rule") == "tight",
          "...and with it back on, in the same process, it is cleared at +3")


def case_angle_lag_has_no_window():
    """THE CLIFF A REVIEWER MEASURED, REMOVED RATHER THAN MOVED.

    The offset used to be searched over a fixed window, so at 12 ticks of lag
    an honest pair was clean and at 13 it drew both faults -- and widening the
    window only moved the edge.  Worse, the score is a delta function (0.00% at
    the true offset, ~50% one tick away), so a coarse scan over a wider range
    steps straight over it.  The offset is read off the files now: every frame
    is indexed by its printed angles and the moves vote.  There is no range.
    """
    L = build(sweep=128, packets=1200)
    for shift in (13, 40, 120):
        f, _ = run(L, view=view_for(L, shift=-shift))
        check(not f, "a sidecar %d ticks behind the recording is not a fault"
                     % shift)
        if f:
            print("        got: %s" % f[:1])


def case_angle_lag_does_not_rescue_a_lie():
    """AND THE SEARCH MUST NOT BE A SECOND CHANCE.  Fifteen offsets is fifteen
    opportunities to fit, so the arm that matters is the one where none of them
    helps: a rotated sidecar is wrong at every offset and has to stay wrong."""
    L = build(sweep=128, packets=400)
    f, _ = run(L, view=view_for(L, rot=0.5, shift=-3))
    check(any("the sidecar is not this recording's" in x for x in f),
          "a rotated sidecar is not rescued by the offset search")
    if not f:
        print("        NO FAULT")


def case_angle_lag_is_not_invented_on_a_still_camera():
    """A TIE IS NOT A MEASUREMENT.  A camera that never turned agrees equally
    well at every offset -- the same degeneracy that made a corpus of
    nailed-down fixtures agree with each other's sidecars -- so the search has
    to come back with zero rather than pick one and call it a ping."""
    L = build(packets=400)                  # sweep 0
    f, n = run(L, view=view_for(L))
    check(not f, "a still pair is still not a fault")
    check(not any("ticks (" in x and "next best offset" in x for x in n),
          "...and no lag is claimed for it")


def case_angle_ghost_is_not_a_fault():
    """THE FALSE FAULT A REVIEWER FOUND BEFORE THIS SHIPPED ANYWHERE.

    Across a ghost the two files disagree BY DESIGN and the sidecar's own
    writer says so (cl_replay.qc:1730): Ghost_InputFrame pins input_angles to
    the body's frozen aim while Rec_ViewSample keeps writing the flying camera.
    TF_GHOST is not a taint -- reccheck.py:336, "a ghosted run is still a run"
    -- so without an exemption a 0.6 s detach in a 60 s run is a FAULT on an
    honest recording, which is the patch being worse than no patch.

    The window comes from the .rec and never from the .view: a forger who could
    declare his own would exempt the whole run with two lines.
    """
    L = with_ghost(build(packets=400), 120, 260)
    f, _ = run(L, view=view_for(L, rot=90.0, lo=0.30, hi=0.65))
    check(not f, "a sidecar that disagrees only inside a declared ghost window "
                 "draws no fault")
    if f:
        print("        got: %s" % f)
    # CONTROL: the same disagreement one window over IS a fault, so the arm is
    # about the ghost and not about the rotation being invisible.
    f2, _ = run(L, view=view_for(L, rot=90.0, lo=0.70, hi=0.95))
    check(any("the sidecar is not this recording's" in x for x in f2),
          "CONTROL: the same 90 deg lie outside the window is still caught")
    # AND THE .view CANNOT DECLARE ONE.  Same lie, no ghost in the recording.
    L2 = build(packets=400)
    f3, _ = run(L2, view=["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin",
                          "ghost 1 0.0 120", "ghost 0 0.0 260"]
                + view_for(L2, rot=90.0, lo=0.30, hi=0.65)[4:])
    check(any("the sidecar is not this recording's" in x for x in f3),
          "a ghost the SIDECAR declares exempts nothing")


def case_view_latewarp_declared():
    """Patch 1938: a run's .view may declare the r_latewarp shown on top of it, between `hid` and `begin`.  NOTES
    ONLY: the same run with and without the declaration draws identical faults, and a declared warp exempts a lying
    sidecar from nothing -- the frame lines are still the simulated angles."""
    L = build(packets=400)
    v = view_for(L)
    f1, n1 = run(L, view=v)
    f2, n2 = run(L, view=v[:3] + ["latewarp 2 6", "positional 1"] + v[3:])
    check(f1 == f2, "the declaration changes no fault (%s vs %s)" % (f1[:1], f2[:1]))
    check(any("r_latewarp 2 6 declared for this run, positional" in x for x in n2), "the declaration is noted")
    check(not any("unknown .view header key" in x for x in n2), "and no longer as an unknown key")
    full, notes = run(L, view=v[:3] + ["latewarp 2 -1", "positional 1"] + v[3:])
    check(full == f1 and any("r_latewarp 2 -1 declared for this run, positional" in x for x in notes),
          "P2375: the uncapped turn marker is also display-only")
    L2 = build(packets=400)
    lie = view_for(L2, rot=90.0, lo=0.30, hi=0.65)
    f3, _ = run(L2, view=lie[:3] + ["latewarp 1 6"] + lie[3:])
    check(any("the sidecar is not this recording's" in x for x in f3), "a declared warp exempts a lying sidecar from nothing")


def case_angle_negative_run_clock_is_a_fault():
    """`SV_TimerTicks` RETURNS A COUNT OR ZERO, NEVER A NEGATIVE, so a sidecar
    whose run clock counts backwards did not get it from the server.  It is the
    cheapest form of the head amnesty: put the rows you lied about at a tick
    below the start and they fall out of range, taking the lie with them."""
    L = build(sweep=128, packets=400)
    f, _ = run(L, view=view_for(L, rot=90.0, lo=0.0, hi=0.05, shift=-12))
    check(not any("never negative" in x for x in f),
          "CONTROL: a sidecar clamped at zero, as a real one is, draws no "
          "negative-clock fault")
    v = view_for(L, rot=90.0, lo=0.0, hi=0.05)
    head, body = v[:4], v[4:]
    body = [" ".join([t[0], t[1], "-3"] + t[3:]) for t in (l.split() for l in body)]
    f2, _ = run(L, view=head + body)
    check(any("never negative" in x for x in f2),
          "a negative run clock in the sidecar is a fault")
    if not any("never negative" in x for x in f2):
        print("        got: %s" % f2)


def case_angle_head_amnesty_costs_coverage():
    """THE AMNESTY A REVIEWER FOUND, REDUCED TO WHAT IS INTRINSIC.

    Deciding `tk < 0` on the SHIFTED tick dropped the moves a forger had buried
    from the comparison AND from the coverage denominator, so a 90 degree lie
    over the first 2% of a run went from a fault at 2.10% past cut to `ok,
    0.00%, worst 0.0050` -- no numeric trace anywhere.  The range is decided on
    the recording's own tick now.  The moves still cannot be CHECKED, because
    the sidecar does not describe them, but they are counted.
    """
    L = build(sweep=128, packets=400)
    clean, n = run(L, view=view_for(L, shift=-12))
    check(not clean, "an honest sidecar 12 ticks behind is still not a fault")
    # The moves the shift hides are UNCOVERED, not absent: they stay in the
    # count the coverage figure divides by.
    import reccheck as _rc
    d = tempfile.mkdtemp(prefix="reccheck_a")
    try:
        p = os.path.join(d, "t.rec")
        open(p, "w", encoding="utf-8").write("\n".join(L) + "\n")
        vp = os.path.splitext(p)[0] + ".view"
        open(vp, "w", encoding="utf-8").write(
            "\n".join(view_for(L, shift=-12)) + "\n")
        info = _rc.check_view(vp, _rc.check_rec(p)).info
    finally:
        shutil.rmtree(d, ignore_errors=True)
    check("did not" in info.get("angle_joined", ""),
          "the buried moves are reported as uncovered rather than vanishing")
    check("no frame under it" in info.get("angle_lag", ""),
          "...and the offset, and what it hides, is on the report")
    if "no frame under it" not in info.get("angle_lag", ""):
        print("        angle_lag=%r" % info.get("angle_lag"))


def case_angle_lag_is_not_claimed_when_the_winner_is_bad():
    """A RATIO HAS NO OPINION ABOUT THE WINNER BEING BAD.  At a wrong offset
    the runner-up is naturally 70-85%, so a 4x margin is nearly free, and the
    corpus accepted offsets whose own score was 15-20% past cut.  The winner has
    to align, not merely align least badly.  P1599 moves only the SWEEP rules
    to the offset the frames name, which says so in its own note."""
    L = build(sweep=128, packets=400)
    f, n = run(L, view=view_for(L, rot=90.0, lo=0.25, hi=0.9, shift=-3))
    check(not any(("-3 ticks" in x or "+3 ticks" in x) and "the sweep rules judge at" not in x and "(P1877)" not in x
                  for x in n),
          "no offset is claimed for a sidecar that is wrong at all of them")
    check(any("lines these two files up" in x for x in n),
          "...and the checker says the search found nothing, not nothing at all")
    if not any("lines these two files up" in x for x in n):
        print("        notes=%s" % n)
    check(any("the sidecar is not this recording's" in x for x in f)
          and any("the sidecar does not describe this recording" in x for x in f),
          "...and both rules still fault it, joined within a tick of the named offset")


def wobble_view(lines, a=-3, b=-4, stretch=40, **kw):
    """A sidecar whose delay changes between `a` and `b` ticks every `stretch` frames, the shape of a lobby
    client's (P1599): the tick column only repeats or skips at a change, never runs backwards."""
    va, vb = view_for(lines, shift=a, **kw), view_for(lines, shift=b, **kw)
    per = kw.get("dense", 1)            # frames a move: switch only between moves
    return va[:4] + [la if (i // per // stretch) % 2 == 0 else lb for i, (la, lb) in enumerate(zip(va[4:], vb[4:]))]


def snapped(lines, every, deg=10.0, run=1, start=None, col=8):
    """`lines` with `run` consecutive `in` rows' yaw (col 7: pitch) moved `deg` (whole wire quanta) every `every` rows."""
    q, out, k = round(deg / QUANTUM) * QUANTUM, [], 0
    s0 = every // 2 if start is None else start
    for l in lines:
        if l.startswith("in "):
            if k >= s0 and (k - s0) % every < run:
                f = l.split(" ")
                f[col] = "%.4f" % (float(f[col]) + q)
                l = " ".join(f)
            k += 1
        out.append(l)
    return out


def leads(lines, every, moves, col=8):
    """Every `every`-th `in` row's yaw (col 7: pitch) moved `moves` moves along the fixture's constant turn."""
    rows = [l for l in lines if l.startswith("in ")]
    step = float(rows[2].split()[col]) - float(rows[1].split()[col])
    return snapped(lines, every, deg=step * moves, col=col)


def recmd(view, fn):
    """`view` with each frame's command column passed through fn(cmd, frame index)."""
    out = view[:4]
    for k, ln in enumerate(view[4:]):
        p = ln.split()
        p[1] = "%d" % fn(int(p[1]), k)
        out.append(" ".join(p))
    return out


def dropped_cs(lines, base=1000, every=60, bursts=((700, 3), (1400, 2), (2100, 4))):
    """build(cmdseq=base) without the `in` rows of commands the server never ran, each gap re-anchored with the
    `cseq` the recorder writes there."""
    gone = set(range(every // 2, 10 ** 6, every))
    for s, n in bursts:
        gone.update(range(s, s + n))
    out, k, gap = [], 0, False
    for l in lines:
        if l.startswith("in "):
            if k in gone:
                k += 1
                gap = True
                continue
            if gap:
                out.append("cseq %d" % (base + k))
                gap = False
            k += 1
        out.append(l)
    return out


def between_view(lines):
    """Odd commands built between two drawn frames (40% and 80% of the way from the previous move's angle), so their
    sent angle is never drawn; even commands draw it (lobby clients: ~78% drawn exactly, ~20% between)."""
    rows = [l.split() for l in lines if l.startswith("in ")]
    end = [l.split() for l in lines if l.startswith("end ")]
    top = int(end[0][1]) if end else 10 ** 9
    out, prev = ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"], None
    for j, f in enumerate(rows):
        tk, pt, yw = int(f[2]) - HORIZON, float(f[7]), float(f[8])
        if prev is not None and 0 <= tk <= top:
            for k, w in enumerate((0.4, 0.8) if j % 2 else (0.5, 1.0)):
                dy = ((yw - prev[1] + 180.0) % 360.0) - 180.0
                out.append("%.4f %d %d %.2f %.2f 0" % (10.0 + (tk + k / 2.0) * TICK, 1000 + j, tk,
                                                       prev[0] + w * (pt - prev[0]),
                                                       ((prev[1] + w * dy) + 180.0) % 360.0 - 180.0))
        prev = (pt, yw)
    return out


def late_stamp_view(lines):
    """Commands c = 1 mod 4 built between frames, and the next command's frames stamped one high: the drawn path
    past the sent angle runs to command c+2's first frame (one lobby pair needed it: 0.01% -> 0.91% without)."""
    v = view_for(lines)
    body = [ln.split() for ln in v[4:]]
    out = []
    for k, p in enumerate(body):
        c = int(p[1])
        q = list(p)
        if c % 4 == 1 and 0 < k:
            y0, y1 = float(body[k - 1][4]), float(p[4])
            dy = ((y1 - y0 + 180.0) % 360.0) - 180.0
            for w in (0.4, 0.8):
                r = list(p)
                r[4] = "%.2f" % ((((y0 + w * dy) + 180.0) % 360.0) - 180.0)
                out.append(r)
            continue
        if c % 4 == 2:
            q[1] = "%d" % (c + 1)
        out.append(q)
    return v[:4] + [" ".join(r) for r in out]


def held_view(lines, a, b):
    """view_for, but frames a..b-1 show frame a-1's angle and clock: a held view (a save's tail draws one)."""
    v = view_for(lines)
    body = [ln.split() for ln in v[4:]]
    out = [list(r) for r in body]
    for k in range(a, min(b, len(body))):
        out[k][2], out[k][3], out[k][4] = body[a - 1][2], body[a - 1][3], body[a - 1][4]
    return v[:4] + [" ".join(r) for r in out]


def split_cs(lines, every=3):
    """build(cmdseq=1000) with every `every`-th `in` row made a later part (fl 8) of the command before it, the way
    a server splits one usercmd over ticks (Patch 893, `tickparts 1`): same packet, moves and angles, one tick on.
    -> (rec, view): the view numbers frames by COMMAND, so a later part's command has the frames of its first row."""
    out, prev, k, cmd, cmds = [], None, 0, 999, []
    for l in lines:
        if l == "begin":
            out.append("tickparts 1")
        if l.startswith("in "):
            f = l.split()
            if prev is not None and k % every == every - 1:
                f[1] = prev[1]
                f[4:11] = prev[4:11]
                f[2] = str(int(prev[2]) + 1)
                f[11] = str(int(f[11]) | 8)
                l = " ".join(f)
            else:
                cmd += 1
            cmds.append(cmd)
            prev = f
            k += 1
        out.append(l)
    v = view_for(out)
    rows = [l.split() for l in out if l.startswith("in ")]
    byrow = {}
    for j, r in enumerate(rows):
        byrow[1000 + j] = cmds[j]
    vv = v[:4] + [" ".join([p[0], "%d" % byrow[int(p[1])]] + p[2:]) for p in (ln.split() for ln in v[4:])]
    return out, vv


def case_angle_frameless_moves_cannot_clear():
    """P1860.  A MOVE THE COMMAND RULE CANNOT SEE MAY NOT HELP CLEAR A RUN.  A sidecar that leaves out the frames for
    the ticks it lies about leaves those moves uncovered -- normal under the tick rate -- so the one-frame rule's 75%
    floor let it lie on a quarter of a run and keep a tight OK.  On a numbered run, moves with no number or no frame
    of their own command are counted; over ANG_CMD_FRAMELESS the run is never tight (BLIND), and never a fault."""
    import reccheck as _rc
    L = build(sweep=600, packets=3000, cmdseq=1000)
    rows = [l for l in L if l.startswith("in ")]
    yaw = [float(l.split()[8]) for l in rows]

    def lie(lines, moves, deg):
        out, k = [], 0
        for l in lines:
            if l.startswith("in "):
                if k in moves:
                    p = l.split(" ")
                    p[8] = "%.4f" % ((((yaw[k] + deg) + 180.0) % 360.0) - 180.0)
                    l = " ".join(p)
                k += 1
            out.append(l)
        return out

    def drop(view, moves):
        return view[:4] + [ln for ln in view[4:] if int(ln.split()[1]) - 1000 not in moves]

    def verdict(rep):
        return "FAULT" if rep.faults else ("OK" if rep.info.get("angle_rule") == "tight" else "BLIND")

    v = view_for(L)
    n = len(v) - 4                       # one frame per in-run move
    honest = report_inproc(L, v)
    check(verdict(honest) == "OK" and "0 unnumbered, 0 with no frame" in honest.info.get("angle_cmd", ""),
          "honest, one frame a move: tight OK, nothing unseen (%s)" % honest.info.get("angle_cmd", "")[-60:])
    # The round-4 hole: 300 contiguous moves 30 deg off, their frames left out (cover stays near 88%).
    blk = set(range(1500, 1800))
    hole = report_inproc(lie(L, blk, 30.0), drop(v, blk))
    check(verdict(hole) == "BLIND" and "NOT CLEARED (P1860)" in hole.info.get("angle_solo", ""),
          "300 moves +30 deg with their frames left out: BLIND, not a clean OK (%s; %s)"
          % (verdict(hole), hole.info.get("angle_solo", "")[-40:]))
    check(any("(P1860)" in x for x in hole.notes), "...and the note says why (P1860)")
    # The same lie behind a sequence jump: past 2^24 the recorder writes `cseq -1` and every later move is unnumbered.
    ix = [i for i, l in enumerate(L) if l.startswith("in ")]
    Lj = lie(L, blk, 30.0)
    Lj = Lj[:ix[140]] + ["cseq -1"] + Lj[ix[140]:]
    jump = report_inproc(Lj, drop(v, blk))
    check(verdict(jump) == "BLIND" and "NOT CLEARED (P1860)" in jump.info.get("angle_solo", ""),
          "the same lie after a sequence jump (`cseq -1` from move 140): unnumbered moves count too, BLIND (%s)"
          % jump.info.get("angle_cmd", "")[-50:])
    # A jump alone, no lie and every frame present: the run cannot be held to its commands, so it is not cleared.
    jonly = report_inproc(L[:ix[140]] + ["cseq -1"] + L[ix[140]:], v)
    check(verdict(jonly) == "BLIND", "a sequence jump alone: not cleared (%s)" % verdict(jonly))
    # Honest frames missing, no lie: the cap, from both sides.
    under = set(range(200, 200 + int(0.045 * n) * 20, 20))
    over = set(range(200, 200 + int(0.055 * n) * 18, 18))
    ru, ro = report_inproc(L, drop(v, under)), report_inproc(L, drop(v, over))
    check(verdict(ru) == "OK", "%d of %d frames missing (4.5%%), no lie: still tight OK (%s)"
          % (len(under), n, ru.info.get("angle_cmd", "")[-30:]))
    check(verdict(ro) == "BLIND" and not ro.faults, "%d of %d frames missing (5.5%%), no lie: BLIND, not a fault"
          % (len(over), n))
    # The cap's stated limit: a lie on under 5% of moves with its frames left out still clears.
    small = set(range(1500, 1500 + int(0.04 * n)))
    rs = report_inproc(lie(L, small, 30.0), drop(v, small))
    check(verdict(rs) == "OK", "the stated limit: %d moves (4%%) +30 deg with their frames left out still clear (%s)"
          % (len(small), verdict(rs)))
    # Round 1: frames KEPT but relabelled. Each lied move keeps its own command's frame with its real angle; the
    # frames' tick label is set to the block's first tick (monotone, so the parser accepts it). The command rule
    # finds them out of step, not frameless, and a count of frameless moves alone let 24% of a run clear.
    def relabel(view, s0, e0, lab):
        out = list(view[:4])
        for ln in view[4:]:
            p = ln.split()
            if s0 <= int(p[1]) - 1000 < e0:
                p[2] = "%d" % lab
            out.append(" ".join(p))
        return out
    t0 = int(rows[1500].split()[2]) - HORIZON
    for deg in (30.0, 90.0):
        rr = report_inproc(lie(L, blk, deg), relabel(v, 1500, 1800, t0))
        check(verdict(rr) == "BLIND" and "NOT CLEARED (P1860)" in rr.info.get("angle_solo", ""),
              "300 moves +%g deg, frames kept but relabelled to one tick: BLIND (%s)" % (deg, verdict(rr)))
    big = set(range(1000, 1600))
    rb = report_inproc(lie(L, big, 30.0), relabel(v, 1000, 1600, int(rows[1000].split()[2]) - HORIZON))
    check(verdict(rb) == "BLIND", "600 moves (24%%) relabelled: BLIND (%s)" % verdict(rb))
    # One real frame copied under every lied command number (its angle and tick): out of step, so counted.
    body = [ln.split() for ln in v[4:]]
    src = next(p for p in body if int(p[1]) - 1000 == 1499)
    dup = v[:4] + [" ".join([p[0], p[1]] + src[2:]) if 1500 <= int(p[1]) - 1000 < 1800 else " ".join(p)
                   for p in body]
    rd = report_inproc(lie(L, blk, 30.0), dup)
    check(verdict(rd) == "BLIND", "one real frame duplicated under 300 lied commands: BLIND (%s)" % verdict(rd))
    # The .rec's own numbers step back over the lie (the recorder writes any change): those moves join old commands'
    # frames out of step.
    Lb = lie(L, blk, 30.0)
    Lb = Lb[:ix[1500]] + ["cseq 1000"] + Lb[ix[1500]:ix[1800]] + ["cseq 1800"] + Lb[ix[1800]:]
    rsb = report_inproc(Lb, drop(v, blk))
    check(verdict(rsb) == "BLIND", "the recording's numbers step back over a dropped-frame lie: BLIND (%s)"
          % verdict(rsb))
    # A held view (a save's tail) over the last 23% with a lie on it: not cleared. Its price: an honest held view over
    # more than ANG_CMD_FRAMELESS of a run is BLIND too, never a fault; a short one still clears.
    a = n - int(0.23 * n)
    rh = report_inproc(lie(L, set(range(a, len(rows))), 30.0), held_view(L, a, n))
    check(verdict(rh) == "BLIND", "a lie under a held-view tail over the last 23%%: BLIND (%s)" % verdict(rh))
    rhc = report_inproc(L, held_view(L, a, n))
    check(verdict(rhc) == "BLIND" and not rhc.faults, "honest held-view tail over 23%%: BLIND, not a fault (%s)"
          % verdict(rhc))
    rhs = report_inproc(L, held_view(L, 1000, 1030))
    check(verdict(rhs) == "OK", "honest 30-move held view mid-run: still tight OK (%s)" % verdict(rhs))
    # Round 1: the header declares `cmdseq 1` but no row is numbered (a client invalid from its first command): every
    # move is unnumbered, so the dropped-frame lie is not cleared either.
    Ln = [l for l in lie(L, big, 30.0) if not l.startswith("cseq ")]
    rn = report_inproc(Ln, drop(v, big))
    check(verdict(rn) == "BLIND", "`cmdseq 1` declared, no `cseq` record, 24%% lie with frames dropped: BLIND (%s)"
          % verdict(rn))
    # Only in-run moves count: `cseq -1` before the first move past the run's end (rows n.. are post-end here) leaves
    # every in-run move numbered, so the run still clears; a count taken before the in-run filter would blind it.
    check(len(rows) > n, "the fixture has post-end moves (%d rows, %d in-run)" % (len(rows), n))
    re_ = report_inproc(L[:ix[n]] + ["cseq -1"] + L[ix[n]:], v)
    check(verdict(re_) == "OK" and "%d unnumbered" % 0 in re_.info.get("angle_cmd", ""),
          "`cseq -1` from the first post-end move: still tight OK, 0 unnumbered (%s)" % verdict(re_))
    # A recording without `cseq` is not touched: the round-4 shape there keeps main's verdict.
    L0 = build(sweep=600, packets=3000)
    r0 = report_inproc(lie(L0, blk, 30.0), drop(v, blk))
    check(not r0.info.get("angle_cmd") and "(P1860)" not in r0.info.get("angle_solo", ""),
          "a recording without `cseq`: no command rule, no P1860 (%s)" % verdict(r0))


def journal_for(lines, view, anglecause=True, start=2, stop=None, keyboard=(), sets=None, keys=(), targets=None):
    """P1872: the input journal that goes with `view` (a view_for of `lines`), from test_hidcheck's writer: one input
    frame per rendered frame from frame `start` (the journal opens a frame or two after the sidecar) up to `stop`,
    labelled with the command it built (a frame drawn just after a send carries the next number), turning by exact
    mouse counts.  Frames in `keyboard` turn by keyboard and drain no input, so they write no `f`.  A `stop` is the
    cap: the journal is truncated there.  `sets` {frame: deg}: a server set turned the yaw by deg after that frame's
    input (the caller draws the frame turned); the next frame's counts turn it back, and with anglecause the
    journal records the set angle as that frame's baseline.  A frame in `keys` that did not turn drained a key
    press: an `f`, no `v`.  `targets` {command: exact yaw} (P1927's segmented()) replaces the row-per-command
    lookup; a frame of a command it lacks turns to its own printed yaw.  -> text."""
    import struct
    from test_hidcheck import Journal
    rows = [l.split() for l in lines if l.startswith("in ")]
    exact = [round(float(f[8]) / QUANTUM) * QUANTUM for f in rows]   # build() turns in whole quanta
    j = Journal(sens=1.0, myaw=2.0 ** -7)       # k = -2^-7: a whole-quantum turn is an exact count
    if anglecause:
        j.lines.insert(j.lines.index("begin"), "anglecause 1")
    body = [ln.split() for ln in view[4:]]
    stop = len(body) if stop is None else stop
    last, yaw = None, None
    sets = sets or {}
    f32 = lambda x: struct.pack(">f", ((x + 180.0) % 360.0) - 180.0).hex()
    for i, p in enumerate(body):
        c = int(p[1])
        label = c - 1 if last is not None and c != last else c
        last = c
        target = exact[c - 1000] if targets is None else \
            targets.get(c, round(float(p[4]) / QUANTUM) * QUANTUM)
        if i == stop:
            j.truncate()
        if i < start or i >= stop:
            yaw = target
            continue
        d = 0.0 if yaw is None else target - yaw
        wrapped = ((target + 180.0) % 360.0) - 180.0
        if i in keyboard:
            if d:
                j.view(0, 0, 0.0, wrapped, kyaw=d)
        elif not d and i in keys and yaw is not None and i != start:
            j.frame(label)
            j.key(True, 30, prev=1)
        elif d or yaw is None or i == start:
            j.frame(label)
            if d:
                j.mouse(d / j.k, 0)
            j.view(d / j.k, 0, 0.0, wrapped)
            if i - 1 in sets and anglecause:
                n = sum(1 for x in j.lines if x.startswith("v "))
                j.lines += ["anglebaseline 0 %d 00000000 %s 00000000" % (i, f32(yaw)),
                            "angleend 0 %d 00000000 %s 00000000 %d" % (i, f32(target), n)]
        yaw = target + sets.get(i, 0.0)
    return j.end()


def drawn_lie(lines, view, moves, dq, deg=None):
    """P1872: the moves' sent yaw dq whole quanta off (as the recorder writes it), and after each lied move's frame one
    more frame of the same command and tick drawn `deg` degrees off (default: at the lie).  -> (lines, view)"""
    out, k = [], 0
    for l in lines:
        if l.startswith("in "):
            if k in moves and dq:
                p = l.split(" ")
                p[8] = "%.4f" % ((round(float(p[8]) / QUANTUM) + dq) * QUANTUM)
                l = " ".join(p)
            k += 1
        out.append(l)
    deg = dq * QUANTUM if deg is None else deg
    drawn = list(view[:4])
    for ln in view[4:]:
        drawn.append(ln)
        p = ln.split()
        if int(p[1]) - 1000 in moves:
            p[0] = "%.4f" % (float(p[0]) + 0.0001)
            p[4] = "%.2f" % ((((float(p[4]) + deg) + 180.0) % 360.0) - 180.0)
            drawn.append(" ".join(p))
    return out, drawn


def anchor_run(lines, view, journal=None):
    """P1872: reccheck's CLI on a .rec, its .view and (when given) the .hid beside them -> (verdict, info, faults,
    notes).  The verdict is rcptcheck's word: a tight pair clears only on a journal anchor that held."""
    d = tempfile.mkdtemp(prefix="reccheck_j")
    try:
        p = os.path.join(d, "t.rec")
        for path, text in ((p, "\n".join(lines) + "\n"), (p[:-4] + ".view", "\n".join(view) + "\n"),
                           (p[:-4] + ".hid", journal)):
            if text is not None:
                with open(path, "w", encoding="utf-8") as f:
                    f.write(text)
        proc = subprocess.run([sys.executable, "-X", "utf8", RECCHECK, "-v", p],
                              capture_output=True, text=True, encoding="utf-8")
        if "Traceback" in proc.stderr or "file(s) checked" not in proc.stdout:
            raise AssertionError("reader did not complete: %s\n%s" % (proc.stdout, proc.stderr))
        out = proc.stdout.split("\nok   t.view")[-1].split("\nFAIL t.view")[-1]
        info = {}
        for l in out.splitlines():
            t = l.split(None, 1)
            if len(t) == 2 and t[0].startswith("angle_"):
                info[t[0]] = t[1]
        faults = [l.strip()[2:] for l in out.splitlines() if l.strip().startswith("! ")]
        notes = [l.strip()[2:] for l in out.splitlines() if l.strip().startswith("- ")]
        verdict = "FAULT" if faults else (
            "OK" if info.get("angle_rule") == "tight" and info.get("angle_anchor") == "held" else "BLIND")
        return verdict, info, faults, notes
    finally:
        shutil.rmtree(d, ignore_errors=True)


def case_journal_anchor():
    """P1872.  A sidecar that draws its altered angles passes every rule that holds the .view to the .rec, since
    the client writes the .view.  The input journal anchors it: each frame must show an angle the journal recorded
    for its command window.  Honest shapes stay clean; a journal that cannot anchor is BLIND, never a fault."""
    L = build(sweep=600, packets=3000, cmdseq=1000)
    v = view_for(L)
    J = journal_for(L, v)
    rows = [l for l in L if l.startswith("in ")]
    qlie = lambda moves, dq: drawn_lie(L, v, moves, dq)[0]
    drawn = lambda view, moves, deg: drawn_lie(L, view, moves, 0, deg)[1]
    lie = lambda f: "never recorded" in " ".join(f)
    hv, hi, hf, _hn = anchor_run(L, v, J)
    check(hv == "OK" and hi.get("angle_anchor") == "held" and "0 of " in hi.get("angle_journal", "")
          and "commands show an angle" in hi.get("angle_journal", ""),
          "honest swept pair with its journal: tight OK, anchor held (%s; %s)" % (hv, hi.get("angle_journal")))
    d30, d90 = round(30.0 / QUANTUM), round(90.0 / QUANTUM)
    one_in_5 = set(range(100, 2400, 5))
    block = set(range(1500, 1800))
    for name, moves, dq in (("+30 deg on 1 move in 5", one_in_5, d30), ("+90 deg on 1 move in 5", one_in_5, d90),
                            ("+30 deg on 300 contiguous moves", block, d30)):
        Ll, vl = qlie(moves, dq), drawn(v, moves, dq * QUANTUM)
        bv, bi, _bf, _bn = anchor_run(Ll, vl)
        check(bv == "BLIND" and bi.get("angle_rule") == "tight",
              "%s, an extra frame drawn at the lie, no journal: every other rule clears it, so BLIND (%s)"
              % (name, bv))
        av, ai, af, _an = anchor_run(Ll, vl, J)
        check(av == "FAULT" and lie(af) and ai.get("angle_anchor") == "fault",
              "...and with the honest journal beside it: FAULT (%s; %s)" % (av, af[:1]))
    # An extra frame PAST the lie (F2: the sent angle reads as between two frames): its far end is no recorded angle.
    Lf = qlie(one_in_5, d30)
    fv, _fi, ff, _fn = anchor_run(Lf, drawn(v, one_in_5, 2 * d30 * QUANTUM), J)
    check(fv == "FAULT" and lie(ff), "extra frame past a +30 deg lie on 1 move in 5: FAULT (%s)" % fv)
    # The extra frame at a REAL angle from later in the run: recorded, but not in this command's window.
    rv, _ri, rf, _rn = anchor_run(qlie(one_in_5, 18 * 600), drawn(v, one_in_5, 18 * 600 * QUANTUM), J)
    check(rv == "FAULT" and lie(rf), "extra frame at the run's own angle 18 moves later: FAULT (%s)" % rv)
    # Two lied commands: under ANCHOR_MIN, so not a fault -- and not cleared either.
    two = {700, 1900}
    sv, si, sf, _sn = anchor_run(qlie(two, d30), drawn(v, two, d30 * QUANTUM), J)
    check(sv == "BLIND" and not sf and si.get("angle_anchor") == "unexplained",
          "two lied commands: BLIND, not a fault (%s; %s)" % (sv, si.get("angle_anchor")))
    # Honest shapes.
    kb = set(range(400, 700))
    kv, ki, kf, _kn = anchor_run(L, v, journal_for(L, v, keyboard=kb))
    check(kv == "OK" and not kf, "keyboard turning over 300 frames, no `f` among them: OK (%s; %s)"
          % (kv, ki.get("angle_journal")))
    vd = view_for(L, dense=4)
    dv, di, df, _dn = anchor_run(L, vd, journal_for(L, vd))
    check(not df and di.get("angle_anchor") == "held",
          "four frames a move (high fps): anchor held, no fault (%s; %s)" % (dv, di.get("angle_journal")))
    vs = view_for(L, shift=-3)
    lv, li, lf, _ln = anchor_run(L, vs, journal_for(L, vs))
    check(not lf and li.get("angle_anchor") == "held",
          "a remote client (tick column 3 behind): anchor held, no fault (%s)" % lv)
    ov, oi, of_, _on = anchor_run(L, v, journal_for(L, v, anglecause=False))
    check(ov == "BLIND" and not of_ and oi.get("angle_anchor") == "blind",
          "an honest journal without anglecause: BLIND, never OK or a fault (%s)" % ov)
    Ln, vn = drawn_lie(L, v, set(range(100, 2400)), round(2.9 / QUANTUM))
    gv, _gi, gf, _gn = anchor_run(Ln, vn, journal_for(L, v, anglecause=False))
    check(gv == "BLIND", "+2.9 deg on every move against a journal without anglecause: BLIND, not OK (%s)" % gv)
    gv, _gi, gf, _gn = anchor_run(Ln, vn, J)
    check(gv == "FAULT", "...and against the anglecause journal: FAULT (%s)" % gv)
    # A journal that cannot anchor: BLIND, never a fault.
    n = len(v) - 4
    tv, ti, tf, tn = anchor_run(L, v, journal_for(L, v, stop=n // 2))
    check(tv == "BLIND" and not tf and ti.get("angle_anchor") == "blind" and any("P1872" in x for x in tn),
          "a journal covering half the sidecar: BLIND, not a fault (%s; %s)" % (tv, ti.get("angle_journal")))
    bad = J.replace("\nv ", "\nv x ", 1)
    uv, ui, uf, _un = anchor_run(L, v, bad)
    check(uv == "BLIND" and not uf and ui.get("angle_journal", "").startswith("NOT JUDGED"),
          "a malformed journal view record: BLIND, not a fault (%s; %s)" % (uv, ui.get("angle_journal")))
    other = "\n".join("f %s %s %d" % (l.split()[1], l.split()[2], int(l.split()[3]) + 50000) if l.startswith("f ")
                      else l for l in J.split("\n"))
    xv, xi, xf, _xn = anchor_run(L, v, other)
    check(xv == "BLIND" and not xf, "another run's journal (its command numbers elsewhere): BLIND (%s; %s)"
          % (xv, xi.get("angle_journal")))
    # A server set landing after a frame's input, before it is drawn: the sidecar shows it a frame early.
    def turned(view, frame, deg):
        out = list(view)
        p = out[4 + frame].split()
        p[4] = "%.2f" % ((((float(p[4]) + deg) + 180.0) % 360.0) - 180.0)
        out[4 + frame] = " ".join(p)
        return out
    sets = {900: 40.0, 1400: -60.0, 2100: 90.0}
    vt = v
    for fr, deg in sets.items():
        vt = turned(vt, fr, deg)
    for ac, want in ((True, "held"), (False, "blind")):
        ev, ei, ef, _en = anchor_run(L, vt, journal_for(L, v, anglecause=ac, sets=sets))
        check(not ef and ei.get("angle_anchor") == want,
              "three server sets drawn before the next input, %s: anchor %s, no fault (%s; %s)"
              % ("anglecause records them" if ac else "no anglecause", want, ev, ei.get("angle_anchor")))
    nv_, _ni, nf, _nn = anchor_run(L, v)
    check(nv_ == "BLIND" and not nf, "no journal: never OK, never a fault (%s)" % nv_)
    # Without `cseq` the command rule cannot pin the .view's command column, so nothing is anchored (stated limit).
    L0 = build(sweep=600, packets=3000)
    v0 = view_for(L0)
    Ll0, vl0 = drawn_lie(L0, v0, one_in_5, d30)
    zv, zi, zf, _zn = anchor_run(Ll0, vl0, journal_for(L0, v0))
    check(zv == "BLIND" and not zf and "angle_anchor" not in zi,
          "a recording without `cseq`: not anchored, BLIND (%s)" % zv)
    # The honest still camera with a journal that holds one `v`: OK.
    Ls = build(sweep=0, packets=400, cmdseq=1000)
    vss = view_for(Ls)
    cv, ci, cf, _cn = anchor_run(Ls, vss, journal_for(Ls, vss))
    check(not cf and ci.get("angle_anchor") == "held", "a still camera: anchor held (%s; %s)"
          % (cv, ci.get("angle_journal")))
    check(len(rows) == 3000, "the fixture has 3000 moves")


def case_journal_anchor_records():
    """P1872: what the anchor reads off a journal.  A server angle set that lands after a frame's input and before
    it is drawn shows on the sidecar first; anglecause records it as the next frame's baseline, written after that
    frame's v -- it must be read as the angle that frame started from, not the one it ended on."""
    import struct
    import hidcheck as hc
    J = ["FTESURF-HID 1", "anglecause 1", "begin"]
    f32 = lambda x: struct.pack(">f", x).hex()
    J += ["f 1000 0.001000 100", "m 0 0 1 0", "v 10 1 0 0 0.000000 10.000000 0 0",
          "f 1000 0.002010 101", "m 0 0 1 0", "v 10 1 0 0 0.000000 45.500000 0 0",
          "anglebaseline 0 1 %s %s 00000000" % (f32(0.0), f32(45.0)),
          "angleend 0 1 %s %s 00000000 2" % (f32(0.0), f32(45.5)),
          "f 1000 0.003020 101", "m 0 0 1 0", "v 10 1 0 0 0.000000 46.000000 0 0", "end 10 0.003030 6 3 0 0 0 0"]
    a = hc.view_anchor(("\n".join(J) + "\n").encode())
    check(a.why is None and list(a.yaw) == [10.0, 45.0, 45.5, 46.0],
          "the baseline goes before its own frame's v (%s; %s)" % (a.why, list(a.yaw)))
    check(list(a.lo) == [100, 101, 101, 101] and list(a.hi) == [101, 101, 101, 2 ** 62],
          "each record's command bounds: last `f` before, first after (%s %s)" % (list(a.lo), list(a.hi)))
    back = [x.replace("f 1000 0.003020 101", "f 1000 0.003020 99") for x in J]
    check(hc.view_anchor(("\n".join(back) + "\n").encode()).why == "the journal's command numbers go backwards",
          "command numbers going backwards: unusable")
    lone = [x for x in J if not x.startswith("angleend")]
    check(hc.view_anchor(("\n".join(lone) + "\n").encode()).why is not None, "a baseline without its end: unusable")
    check(hc.view_anchor(b"FTESURF-HID 1\nbegin\nf 1 0.000001 5\nend 1 0.000002 0 1 0 0 0 0\n").why is not None,
          "no v records: unusable")


def journal_ops(text, view, ops):
    """P1872: `text` (a journal_for of `view`) with a server ABS set recorded only as its `angleop`: {frame: deg}
    turns the yaw by deg after that frame's input; the next frame's counts turn it back, no baseline is written."""
    import struct
    f32 = lambda x: struct.pack(">f", ((x + 180.0) % 360.0) - 180.0).hex()
    lines, vix, out = text.split("\n"), 0, []
    body = [ln.split() for ln in view[4:]]
    starts = [i for i, l in enumerate(lines) if l.startswith("v ")]
    want = {}
    for fr, deg in ops.items():
        want[fr - 2] = deg              # journal_for opens at frame 2, one `v` a turning frame
    for i, l in enumerate(lines):
        out.append(l)
        if l.startswith("v "):
            if vix in want:
                y = float(l.split()[6])
                out.append("angleop 0 %032x %d 0 qwabs4n 0a%s direct 00000000 %s 00000000 00000000 %s 00000000 %d"
                           % (1, vix + 1, "00" * 12, f32(y), f32(y + want[vix]), vix + 1))
            vix += 1
    return "\n".join(out)


def case_journal_anchor_budget():
    """P1872 round 2: one record budget covers the frames and the moves with no frame together, and stops both
    loops (a short sidecar beside many frameless moves must not cost a scan per move)."""
    import importlib.util
    import types
    spec = importlib.util.spec_from_file_location("reccheck_budget", RECCHECK)
    rcm = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(rcm)
    a = types.SimpleNamespace(pitch=[], yaw=[], lo=[], hi=[], first=0, last=2099, anglecause=True, ended=True,
                              why=None)
    for c in range(2100):       # one record a command up to 99, then a hundred (a dense keyboard turn)
        for j in range(1 if c < 100 else 100):
            a.pitch.append(0.0)
            a.yaw.append(c + j / 100.0)
            a.lo.append(c)
            a.hi.append(c)
    frames = [(0.01 * c, c, c, 0.0, float(c), 0) for c in range(10, 50)]
    calls = [0]
    real = rcm.angdelta

    def counted(x, y):
        calls[0] += 1
        return real(x, y)

    rcm.angdelta = counted

    class R:
        def __init__(self):
            self.info, self.faults, self.notes = {}, [], []

        def fault(self, m):
            self.faults.append(m)

        def note(self, m):
            self.notes.append(m)

    for moves, want, most in ((3, "unexplained", 5000), (1997, "blind", 20000)):
        r, calls[0] = R(), 0
        rcm.journal_anchor(r, frames, a, {"run": list(range(2100)),
                                          "unframed": [(c, 0.0, c + 90.0) for c in range(102, 102 + moves)]})
        check(r.info.get("angle_anchor") == want and not r.faults and calls[0] < most,
              "40 frames and %d frameless moves in ~400-record windows: %s after %d comparisons (%s)"
              % (moves, want, calls[0], r.info.get("angle_anchor")))


def case_journal_anchor_opening():
    """P1872 round 4: a move with no frame of its own is judged from the journal's first `f` (its c-2..c+1 window
    reaches the first records); only moves from the sidecar's first frame up to that `f` are drops, and moves before
    both files opened are the opening."""
    import importlib.util
    spec = importlib.util.spec_from_file_location("reccheck_opening", RECCHECK)
    rcm = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(rcm)
    import hidcheck
    a = hidcheck.ViewAnchor()
    for c in range(1000, 3000):     # one `f` a command from 1000, each followed by its frame's angle
        a.pitch.append(0.0)
        a.yaw.append(c * 0.1 % 360)
        a.lo.append(c)
    a.hi.extend(list(a.lo[1:]) + [2 ** 62])
    a.first, a.last, a.anglecause, a.ended = 1000, 2999, True, True
    for name, start, c, deg, want in (
            ("at the journal's first command + 1, its recorded angle", 999, 1001, 0.0, "held"),
            ("at the journal's first command, its recorded angle", 999, 1000, 0.0, "held"),
            ("at the journal's first command + 1, 45 deg off", 999, 1001, 45.0, "unexplained"),
            ("one command before the journal, the sidecar running", 998, 999, 0.0, "unexplained"),
            ("before the sidecar and the journal opened", 999, 998, 0.0, "held")):
        frames = [[0.0, float(k), 0.0, 0.0, (k * 0.1) % 360, 0.0] for k in range(start, 3000) if k != c]
        r = rcm.Report("x")
        rcm.journal_anchor(r, frames, a, {"unframed": [(c, 0.0, (c * 0.1 + deg) % 360)],
                                          "run": list(range(990, 3000))})
        check(r.info.get("angle_anchor") == want and not r.faults,
              "one frameless move %s: %s (%s; %s)" % (name, want, r.info.get("angle_anchor"),
                                                       r.info.get("angle_journal", "")[150:260]))


def case_journal_anchor_edges():
    """P1872, round 1: the branches the first arms did not reach."""
    L = build(sweep=600, packets=3000, cmdseq=1000)
    v = view_for(L)
    J = journal_for(L, v)
    n = len(v) - 4
    d30 = round(30.0 / QUANTUM)
    one_in_5 = set(range(100, 2400, 5))
    lie = lambda f: "never recorded" in " ".join(f)
    # B1: one frame drawn five commands back (the .view reader allows one backward step) must not switch it off.
    Ll, vl = drawn_lie(L, v, one_in_5, d30)
    last = vl[-1].split()
    back = vl + ["%.4f %d %s %s %s 0" % (float(last[0]) + 0.01, int(last[1]) - 5, last[2], last[3], last[4])]
    bv, _bi, bf, _bn = anchor_run(Ll, back, J)
    check(bv == "FAULT" and lie(bf), "a lie plus one trailing frame five commands back: still FAULT (%s)" % bv)
    # The window is the frame's own command: a frame two commands stale (with the sent angle) is no recorded angle.
    Ls2, vs2 = drawn_lie(L, v, one_in_5, -2 * 600)
    sv2, _si2, sf2, _sn2 = anchor_run(Ls2, vs2, J)
    check(sv2 == "FAULT" and lie(sf2), "a frame and sent angle two commands stale on 1 move in 5: FAULT (%s)" % sv2)
    # The record in force: a still mouse across commands while key presses keep writing `f`, then a turn.
    still = range(1000, 1100)
    rows = [i for i, l in enumerate(L) if l.startswith("in ")]
    Lh = list(L)
    held = L[rows[999]].split()[8]
    for k in still:
        f = Lh[rows[k]].split()
        f[8] = held
        Lh[rows[k]] = " ".join(f)
    vh = view_for(Lh)
    hv, hi, hf, _hn = anchor_run(Lh, vh, journal_for(Lh, vh, keys=set(range(1000 - 2, 1100))))
    check(hv == "OK" and hi.get("angle_anchor") == "held",
          "a still mouse over 100 commands of key presses, then a turn: held by the angle in force (%s; %s)"
          % (hv, hi.get("angle_journal")))
    # A server set recorded only as its angleop (no baseline): explained by the angleop's result.
    def turned(view, frame, deg):
        out = list(view)
        p = out[4 + frame].split()
        p[4] = "%.2f" % ((((float(p[4]) + deg) + 180.0) % 360.0) - 180.0)
        out[4 + frame] = " ".join(p)
        return out
    Jo = journal_ops(journal_for(L, v, sets={900: 40.0}, anglecause=False).replace(
        "\nbegin\n", "\nanglecause 1\nbegin\n", 1), v, {900: 40.0})
    ov, oi, of_, _on = anchor_run(L, turned(v, 900, 40.0), Jo)
    check(ov == "OK" and oi.get("angle_anchor") == "held",
          "a 40 deg server set recorded only as its angleop: held (%s; %s)" % (ov, oi.get("angle_journal")))
    # ANCHOR_MIN on a short run, where two commands are already past ANCHOR_HOLD.
    Ls = build(sweep=600, packets=400, cmdseq=1000)
    vs = view_for(Ls)
    Js = journal_for(Ls, vs)
    for moves, want in (({100, 200}, "BLIND"), ({100, 200, 300}, "FAULT")):
        Lm, vm = drawn_lie(Ls, vs, moves, d30)
        mv, mi, _mf, _mn = anchor_run(Lm, vm, Js)
        check(mv == want, "%d lied commands of %d: %s (%s; %s)" % (len(moves), len(vs) - 4, want, mv,
                                                                   mi.get("angle_anchor")))
    # The window cap and the total budget: wide keyboard-only windows are not judged.
    vk = view_for(L, dense=4)
    kv, ki, _kf, _kn = anchor_run(L, vk, journal_for(L, vk, keyboard=set(range(4 * 600, 4 * 1120))))
    check(ki.get("angle_anchor") == "blind" and "7908 of 10004 frames" in ki.get("angle_journal", ""),
          "frames whose window holds 520 keyboard records: not judged, so BLIND (%s; %s)"
          % (kv, ki.get("angle_journal")))
    kv, ki, _kf, kn = anchor_run(L, v, journal_for(L, v, keyboard=set(range(600, 1100))))
    judged_ = int(ki.get("angle_journal", "0").split()[0])
    check(ki.get("angle_anchor") == "blind" and any("too wide" in x for x in kn) and judged_ < 2000,
          "500 keyboard frames each scanning ~500 records: over the budget, BLIND, judging stopped (%s; %d)"
          % (kv, judged_))
    # Round 2: frameless moves in a window too wide to judge (520 keyboard records) are unexplained, never passed.
    gone_k = set(range(600, 1120))
    vgk = v[:4] + [ln for ln in v[4:] if int(ln.split()[1]) - 1000 not in gone_k]
    Lk = drawn_lie(L, v, set(range(600, 720)), round(120.0 / QUANTUM))[0]
    gv_, gi_, gf_, _gn_ = anchor_run(Lk, vgk, journal_for(L, v, keyboard=set(range(600, 1120))))
    check(gv_ == "BLIND" and gi_.get("angle_anchor") == "unexplained",
          "frameless moves inside a 520-record keyboard window: unexplained, BLIND (%s; %s)"
          % (gv_, gi_.get("angle_journal")))
    # ...and on a run long enough that P1860's frameless share alone would not stop it.
    Lb = build(sweep=600, packets=12600, cmdseq=1000)   # ~10.5k numbered moves in the run
    vb = view_for(Lb)
    kb = set(range(5000, 5514))
    vbk = vb[:4] + [ln for ln in vb[4:] if int(ln.split()[1]) - 1000 not in kb]
    bv_, bi_, bf_, _bn_ = anchor_run(drawn_lie(Lb, vb, kb, round(120.0 / QUANTUM))[0], vbk,
                                     journal_for(Lb, vb, keyboard=kb))
    check(bv_ == "BLIND" and bi_.get("angle_anchor") == "unexplained" and not bf_,
          "10.5k moves, 514 frameless in one keyboard window sending +120 deg: BLIND, not OK (%s; %s)"
          % (bv_, bi_.get("angle_journal")))
    # Frameless moves are held by the path c-2..c+1: between two recorded angles, and three commands stale / two ahead.
    few = set(range(300, 2300, 50))
    vfew = v[:4] + [ln for ln in v[4:] if int(ln.split()[1]) - 1000 not in few]
    for name_, dq_ in (("halfway to the next command's angle", 300), ("three commands stale", -3 * 600),
                       ("two commands ahead", 2 * 600)):
        Lp = drawn_lie(L, v, few, dq_)[0]
        pv_, pi_, pf_, _pn_ = anchor_run(Lp, vfew, J)
        check(pv_ == "OK" and pi_.get("angle_anchor") == "held",
              "%d frameless moves sending the angle %s: on the path, OK (%s; %s)"
              % (len(few), name_, pv_, pi_.get("angle_journal")))
    Lp = drawn_lie(L, v, few, 4 * 600)[0]
    pv_, pi_, _pf_, _pn_ = anchor_run(Lp, vfew, J)
    check(pv_ == "BLIND" and pi_.get("angle_anchor") == "unexplained",
          "...four commands ahead: off the path, BLIND (%s)" % pv_)
    # Command numbers below the sidecar's (the journal closed by its `end`): BLIND, never judged against its tail.
    low = "\n".join("f %s %s %d" % (l.split()[1], l.split()[2], int(l.split()[3]) - 2600) if l.startswith("f ")
                    else l for l in J.split("\n"))
    lv, li, lf, _ln = anchor_run(L, v, low)
    check(lv == "BLIND" and not lf, "a journal whose command numbers all lie below the sidecar's: BLIND (%s; %s)"
          % (lv, li.get("angle_journal")))
    # Coverage against the run's moves: a journal that opens late never clears.
    for start, want in ((n // 5, "BLIND"), (110, "BLIND"), (40, "OK"), (2, "OK")):
        cv, ci, cf, _cn = anchor_run(L, v, journal_for(L, v, start=start))
        check(cv == want and not cf, "a journal opening at frame %d of %d: %s (%s; %s)"
              % (start, n, want, cv, ci.get("angle_journal")))
    # A remote client: the view and the journal both open when it hears of the start, a round trip late.
    for late, want in ((40, "OK"), (70, "BLIND")):
        vl_ = v[:4] + [ln for ln in v[4:] if int(ln.split()[1]) - 1000 >= late]
        lv_, li_, lf_, _ln_ = anchor_run(L, vl_, journal_for(L, vl_))
        check(lv_ == want and not lf_, "view and journal opening %d moves into the run: %s (%s; %s)"
              % (late, want, lv_, li_.get("angle_journal")))
    # Round 2: a 90-move opening (93 before the journal) with a lie sent in it is past the allowance.
    vl_ = v[:4] + [ln for ln in v[4:] if int(ln.split()[1]) - 1000 >= 90]
    Lo = drawn_lie(L, v, set(range(90)), round(45.0 / QUANTUM))[0]
    ov_, oi_, of_, _on_ = anchor_run(Lo, vl_, journal_for(L, vl_))
    check(ov_ == "BLIND" and oi_.get("angle_anchor") == "blind",
          "the first 90 frames gone, the journal opening there, +45 deg sent before it: BLIND (%s; %s)"
          % (ov_, oi_.get("angle_journal")))
    # Round 2: frames dropped from a running view before the journal opens are no opening.
    vdrop = v[:4] + [ln for i, ln in enumerate(v[4:]) if i < 10 or i >= 40]
    dv_, di_, df_, _dn_ = anchor_run(L, vdrop, journal_for(L, vdrop, start=10))
    check(dv_ == "BLIND" and di_.get("angle_anchor") == "unexplained",
          "the view running, then 30 moves without frames before the journal opens: BLIND (%s; %s)"
          % (dv_, di_.get("angle_journal")))
    # Cut short ten frames before the end (truncated): never cleared, though it judged nearly every frame.
    tv_, ti_, tf_, _tn_ = anchor_run(L, v, journal_for(L, v, stop=n - 10))
    check(tv_ == "BLIND" and not tf_ and ti_.get("angle_anchor") == "blind",
          "a journal truncated ten frames before the end: BLIND (%s; %s)" % (tv_, ti_.get("angle_journal")))
    # Moves with no frame of their own (P1860 lets up to 5% through) are held by their sent angle.
    gone = set(range(300, 2400, 26))
    vg = v[:4] + [ln for ln in v[4:] if int(ln.split()[1]) - 1000 not in gone]
    gv, gi, gf, _gn = anchor_run(L, vg, J)
    check(gv == "OK" and gi.get("angle_anchor") == "held",
          "%d moves (%.1f%%) with no frame, nothing lied: OK (%s)" % (len(gone), 100.0 * len(gone) / n, gv))
    Lg = drawn_lie(L, v, gone, round(90.0 / QUANTUM))[0]
    gv, gi, gf, _gn = anchor_run(Lg, vg, J)
    check(gv == "BLIND" and not gf and gi.get("angle_anchor") == "unexplained",
          "...+90 deg sent on them: unexplained, BLIND (%s; %s)" % (gv, gi.get("angle_journal")))


def case_angle_command_rule():
    """P1613.  THE COMMAND RULE: the recorder numbers each move's usercmd (`cseq`) and the .view stamps each frame
    with its usercmd (`cmdframe`), so each move is held against exactly its own command's frames -- no snapshot tick,
    no network delay, no inferred offset.  Honest clients pass however their delay or their losses behave."""
    import reccheck as _rc
    L = build(sweep=600, packets=400, cmdseq=1000)
    cmdf = lambda rep: [x for x in rep.faults if "does not show what this recording sent" in x]
    import re as _re
    def ok(rep, n_min=300):
        m = _re.match(r"(\d+) of \d+ numbered moves joined.*?, ([\d.]+)% on no drawn path", rep.info.get("angle_cmd", ""))
        return not rep.faults and m is not None and int(m.group(1)) >= n_min and float(m.group(2)) < 0.5
    for name, view, n_min in (("aligned", view_for(L), 300), ("12 ticks behind", view_for(L, shift=-12), 300),
                              ("3 frames a tick", view_for(L, dense=3), 300), ("between frames", between_view(L), 300),
                              ("the next command stamped one high (a quarter of commands frameless)",
                               late_stamp_view(L), 240)):
        rep = report_inproc(L, view)
        check(ok(rep, n_min), "honest, %s: every numbered move joins its own command and passes (%s)"
              % (name, rep.info.get("angle_cmd", "")[:70]))
    rc0 = report_inproc(build(sweep=600, packets=400), view_for(L))
    check(not rc0.info.get("angle_cmd"), "a recording without `cseq` gets no command rule (main's verdicts)")
    # Losses: the recorder re-anchors each gap, so the join needs no inference (P1610's broke here).
    L3 = build(sweep=97, packets=3000, cmdseq=1000)
    lossy = report_inproc(dropped_cs(L3), view_for(L3))
    check(ok(lossy, 2000), "commands the server never ran (1 in 60, bursts of 2-4), each gap re-anchored: no fault (%s)"
          % lossy.info.get("angle_cmd", "")[:60])
    nogap = report_inproc([l for l in dropped_cs(L3) if not l.startswith("cseq ") or l == "cseq 1000"], view_for(L3))
    check(bool(cmdf(nogap)), "CONTROL: the same losses without the re-anchoring `cseq` records are the rule's fault")
    # Assists, on a delayed client at three frames a tick: the one-frame rule cannot judge it, the sweep misses snaps.
    v3 = view_for(L, shift=-3, dense=3)
    for every, deg, rn, col in ((50, 10.0, 1, 8), (50, 3.0, 1, 7), (50, 1.0, 1, 7), (200, 1.0, 20, 7)):
        a = report_inproc(snapped(L, every, deg, rn, col=col), v3)
        check(bool(cmdf(a)), "%g deg %s on %d move(s) in %d, delayed, 3 frames a tick: convicted by command (%s)"
              % (deg, "yaw" if col == 8 else "pitch", rn, every, a.info.get("angle_cmd", "")[60:110]))
    # Leads along the turn past the window, on a few moves or a burst: nothing can move the join to absorb them.
    for every, rn, why in ((10, 1, "1 move in 10"), (300, 16, "a burst of 16")):
        ld = report_inproc(leads(L, every, 2.5) if rn == 1 else snapped(L, 300, 3.3 * 2.5, 16, start=150), view_for(L))
        check(bool(cmdf(ld)), "2.5-move leads along the turn, %s: convicted (%s)" % (why, ld.info.get("angle_cmd", "")[60:110]))
    # ...within the window (the commands either side) they are on the drawn path: the rule's stated limit.
    s1 = report_inproc(leads(L, 10, 1.0), view_for(L))
    check(not cmdf(s1), "a 1-move lead along the turn lies on the drawn path (the rule's stated limit)")
    # Held views: past the frames' clock (a save's tail) or out of step mid-run, not judged.
    n = len(view_for(L)) - 4
    check(not report_inproc(L, held_view(L, n - 20, n)).faults, "a held view over the last 20 moves is not judged")
    L2 = build(sweep=97, packets=2400, cmdseq=1000)
    check(not report_inproc(L2, held_view(L2, 1000, 1030)).faults, "a 30-move held view mid-run: out of step, not judged")
    # `cseq -1`: the rows after it have no number and are not judged; numbers resume at the next `cseq`.
    rows = [i for i, l in enumerate(L) if l.startswith("in ")]
    Lm = L[:rows[100]] + ["cseq -1"] + L[rows[100]:rows[140]] + ["cseq %d" % (1000 + 140)] + L[rows[140]:]
    rm = report_inproc(Lm, view_for(L))
    m = _re.match(r"(\d+) of (\d+) numbered", rm.info.get("angle_cmd", ""))
    check(not rm.faults and m is not None and int(m.group(2)) <= 334 - 40 + 6,
          "`cseq -1` leaves the rows until the next `cseq` unnumbered and unjudged (%s)" % rm.info.get("angle_cmd", "")[:40])
    # A later part of a split usercmd (fl 8) keeps its command's number: the count does not move.
    Ls, vs = split_cs(L)
    rs = report_inproc(Ls, vs)
    check(not cmdf(rs) and "NOT JUDGED" not in rs.info.get("angle_cmd", ""),
          "every 3rd row a later part of a split usercmd: numbers stay on their commands (%s)" % rs.info.get("angle_cmd", "")[:60])
    # A `cseq` names the very next row even when it is a later part (fl 8): the command after it counts on.
    rows = [i for i, l in enumerate(Ls) if l.startswith("in ")]
    lp = next(j for j in range(1, len(rows)) if int(Ls[rows[j]].split()[11]) & 8)
    # Exact numbers: write the anchor the recorder would write before that later part, and read them back.
    cmd_of = []
    c = 999
    for j, ri in enumerate(rows):
        if not int(Ls[ri].split()[11]) & 8:
            c += 1
        cmd_of.append(c)
    Lc = Ls[:rows[lp]] + ["cseq %d" % cmd_of[lp]] + Ls[rows[lp]:]
    rr = report_rec_inproc(Lc)
    want = [cmd_of[j] for j in range(len(rows)) if not (int(Ls[rows[j]].split()[11]) & 8)]
    got = list(rr.angle_cmds or [])
    check(got[-5:] == want[-5:] and len(got) == len(want),
          "a `cseq` before a later part numbers that part, and the next command counts on from it (%s vs %s)"
          % (got[-3:], want[-3:]))
    # A frame cannot show a clock past the move's own tick: numbers 200 apart (an NQ client after a map change, in
    # small) join every move to frames drawn later, and none is judged.
    far = report_inproc(L, recmd(view_for(L), lambda cc, k: cc - 200))
    check(not cmdf(far) and "NOT JUDGED" in far.info.get("angle_cmd", ""),
          "numbers 200 apart join moves to frames drawn later: not judged (%s)" % far.info.get("angle_cmd", "")[:60])
    # Another run's sidecar.
    o = report_inproc(L, view_for(build(sweep=450, packets=400, cmdseq=1000)))
    check(bool(o.faults), "another run's sidecar still faults")
    # Grammar.
    bad = [l if l != "cseq 1000" else "cseq 0" for l in L]
    check(any("'cseq' takes one usercmd number" in x for x in run(bad, view=view_for(L))[0]), "`cseq 0` is a fault")
    big = [l if l != "cseq 1000" else "cseq 16777216" for l in L]
    check(any("'cseq' takes one usercmd number" in x for x in run(big, view=view_for(L))[0]), "`cseq 2^24` is a fault, not a crash")
    clean = report_rec_inproc(L)
    check(not clean.faults, "a build(cmdseq=) recording is itself clean (%s)" % clean.faults[:1])
    bad2 = [l if l != "cseq 1000" else "cseq 1e3" for l in L]
    check(any("'cseq' takes one usercmd number" in x for x in run(bad2, view=view_for(L))[0]), "`cseq 1e3` is a fault")
    nohead = [l for l in L if l != "cmdseq 1"]
    check(any("does not declare `cmdseq 1`" in x for x in run(nohead, view=view_for(L))[1]), "`cseq` without `cmdseq 1` is noted")
    nobody = [l for l in L if not l.startswith("cseq ")]
    check(any("carries no `cseq` record" in x for x in run(nobody, view=view_for(L))[1]), "`cmdseq 1` with no `cseq` is noted")
    # The drawn path and the window are part of the rule.
    keep = _rc._onseg
    _rc._onseg = lambda x, a, b: False
    try:
        f3 = run_inproc(L, between_view(L))
    finally:
        _rc._onseg = keep
    check(any("does not show what this recording sent" in x for x in f3),
          "CONTROL: without the drawn path the between-frames client faults")


def forge_cmds(lines, lies, shift=2):
    """P1856 round 3's forger: tick labels ALIGNED, frame j carries move j+shift's command number (a median command
    delay of `shift`), and lies {m: (a, b, t)}: frames m+a..m+b carry move m's number and move m sends frame m+t's yaw.
    With a <= -3 one extra frame keeps the two honest moves before the block on their drawn path."""
    rows = [l.split() for l in lines if l.startswith("in ")]
    ticks = [int(f[2]) - HORIZON for f in rows]
    yaws = [float(f[8]) for f in rows]
    top = int([l.split() for l in lines if l.startswith("end ")][0][1])
    stamp = [1000 + j + shift for j in range(len(rows))]
    newyaw, extra = {}, {}
    for m, (a, b, t) in lies.items():
        for j in range(m + a, m + b + 1):
            stamp[j] = 1000 + m
        newyaw[m] = yaws[m + t]
        if a <= -3:
            extra[m + a] = (1000 + m + a + 2, yaws[m + a + 2])
    view = ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"]
    for j, (tk, f) in enumerate(zip(ticks, rows)):
        if 0 <= tk <= top:
            if j in extra:
                view.append("%.4f %d %d %.2f %.2f 0" % (10.0 + tk * TICK - 0.001, extra[j][0], tk, float(f[7]), extra[j][1]))
            view.append("%.4f %d %d %.2f %.2f 0" % (10.0 + tk * TICK, stamp[j], tk, float(f[7]), yaws[j]))
    out, k = [], 0
    for l in lines:
        if l.startswith("in "):
            if k in newyaw:
                f = l.split(" ")
                f[8] = "%.4f" % newyaw[k]
                l = " ".join(f)
            k += 1
        out.append(l)
    return out, view


def case_angle_command_excuses_a_remote_clients_clock_join():
    """P1856.  ON A REMOTE CLIENT THE CLOCK-JOIN RULES DEFER, MOVE BY MOVE, TO THE COMMAND RULE.

    28 Nov fleet: 19 of the 20 angle-faulted lobby runs since 20 Nov were judged clean by the command rule; the
    one-frame and sweep rules join by a tick label a remote client draws late.  Only a move the command rule joined
    and accepted on its own command's drawn path is excused, only when the run's median command delay says remote.
    The first design (a wholesale overrule) was broken three ways in review: an unnumbered tail, renumbered chunks and
    leads on an aligned pair.  Each is an arm here and must still fault."""
    fault = lambda rep: bool([m for m in rep.faults if "does not describe this recording" in m or "does not match its sidecar" in m
                              or "the sidecar is not this recording's" in m or "does not show what this recording sent" in m])
    excused = lambda rep: "excused" in rep.info.get("angle_cmd", "")
    def unnumbered_tail(lines, after):
        rows = [i for i, l in enumerate(lines) if l.startswith("in ")]
        return lines[:rows[after]] + ["cseq -1"] + lines[rows[after]:]
    noalign = lambda rep: "NO EXACT ALIGNMENT, NOT CLEARED (P1877)" in rep.info.get("angle_solo", "")
    L = build(sweep=600, packets=400, cmdseq=1000)
    w = wobble_view(L)
    h = report_inproc(L, w)
    # P1877: the one-frame rule now joins within a tick of the +3 the frames name, so nothing needs excusing.
    check(not fault(h) and noalign(h), "an honest remote pair (delay 3-4 ticks, one frame a tick): no fault, joined "
          "within a tick of the named delay (P1877) (%s | %s)" % (h.faults[:1], h.info.get("angle_solo", "")[-60:]))
    # Review round 2: an excused tick was never checked to 0.05 deg, so it is no cover -- the pair is BLIND, not OK.
    tight = lambda rep: rep.info.get("angle_rule") == "tight"
    check(not tight(h), "...and the tight rule did not clear it (%s)" % h.info.get("angle_solo", "")[-80:])
    st = view_for(L, shift=-3)
    hs = report_inproc(L, st)
    check(not fault(hs) and not excused(hs) and tight(hs),
          "an honest steady 3-tick delay needs no excusal and keeps its tight OK")
    def within(lines, frac, seed=1856):
        # A strafe optimiser inside one frame interval: each move's yaw moved w * (one move of turn), w in [0, frac].
        rnd = random.Random(seed)
        rows = [l for l in lines if l.startswith("in ")]
        step = float(rows[2].split()[8]) - float(rows[1].split()[8])
        out, k = [], 0
        for l in lines:
            if l.startswith("in "):
                if k > 2:
                    f = l.split(" ")
                    f[8] = "%.4f" % (float(f[8]) + round(rnd.uniform(0, frac) * step / QUANTUM) * QUANTUM)
                    l = " ".join(f)
                k += 1
            out.append(l)
        return out
    for vname, v in (("steady 3-tick delay", st), ("lobby wobble", w)):
        for frac in (1.0, 0.5):
            rep = report_inproc(within(L, frac), v)
            check(fault(rep) or not tight(rep), "round 2: yaw led by up to %g of a move every move, %s: never a tight OK (%s)"
                  % (frac, vname, rep.info.get("angle_rule")))
        for moves, every in ((1.0, 4), (1.5, 1), (2.0, 1)):
            rep = report_inproc(leads(L, every, moves), v)
            check(fault(rep) or not tight(rep), "F3 remote: a %g-move lead on 1 move in %d, %s: never a tight OK (%s)"
                  % (moves, every, vname, rep.info.get("angle_rule")))
    plain = build(sweep=600, packets=400)
    pr = report_inproc(plain, wobble_view(plain))
    check(not fault(pr) and noalign(pr) and not tight(pr),
          "the same pair without command numbers: BLIND too (P1877; it faulted at the fallback 0 before)")
    al = report_inproc(L, view_for(L))
    check(not fault(al) and not excused(al), "an aligned honest pair needs and gets no excusal")
    # Review F1: an unnumbered tail (a forward sequence jump past 2^24 writes `cseq -1`) excuses nothing.
    tail = unnumbered_tail(L, 140)
    for name, lie in (("30 deg on moves 145-394", snapped(tail, 10 ** 6, 30.0, 250, start=145)),
                      ("a 90 deg snap on 1 move in 7", snapped(tail, 7, 90.0, 1, start=145))):
        check(fault(report_inproc(lie, w)), "F1: unnumbered tail + %s, remote: still a fault" % name)
    # Review F2: frames renumbered so 4 chunks of 60 lied moves never join; they keep their disagreements.
    L3 = build(sweep=97, packets=3000, cmdseq=1000)
    w3 = wobble_view(L3)
    starts = (500, 1100, 1700, 2300)
    lied = L3
    for st in starts:
        lied = snapped(lied, 10 ** 6, 45.0, 60, start=st)
    renum = recmd(w3, lambda cc, k: cc + 100000 if any(st <= k < st + 60 for st in starts) else cc)
    check(fault(report_inproc(lied, renum)), "F2: 4 x 60 moves 45 deg off with their frames renumbered, remote: still a fault")
    check(not fault(report_inproc(L3, recmd(view_for(L3), lambda cc, k: cc + 100000 if any(st <= k < st + 60 for st in starts) else cc))),
          "...the same renumbering on an honest ALIGNED run is not a fault (renumbering alone is not judged)")
    rr = report_inproc(L3, renum)
    check(not excused(rr) and not tight(rr), "...while on a remote run renumbered moves are not excused, so the clock "
          "join's verdict stands (BLIND since P1877) (%s)" % rr.info.get("angle_cmd", "")[-70:])
    # Review F3: on an aligned pair the one-frame rule keeps its force against leads along the turn.
    for moves, every in ((1.0, 4), (1.5, 1), (2.0, 1)):
        check(fault(report_inproc(leads(L, every, moves), view_for(L))),
              "F3: a %g-move lead on 1 move in %d, aligned: still a fault" % (moves, every))
    # A snap the client never drew, on a remote client: off the drawn path, so never excused.  On 3 moves in 300 it is
    # under both rules' 1% (0.96% of moves, 0.91% of one-frame ticks within a tick of +3): the parent faulted it only
    # at the fallback 0, which faults the honest pair too (P1877).  On 4 in 300 it faults.
    s3 = report_inproc(snapped(L3, 300, 30.0, 3), w3)
    check(not excused(s3) and (fault(s3) or not tight(s3)), "a 30 deg snap on 3 moves in 300, remote: never excused, "
          "never a tight OK")
    check(fault(report_inproc(snapped(L3, 300, 30.0, 4), w3)), "a 30 deg snap on 4 moves in 300, remote: a fault")
    # Round 3 (attack): the command column and frame grouping are the client's.  Aligned labels with commands
    # stamped two ahead, and one number on many frames, each turned a parent FAULT into a tight OK.
    F = build(sweep=600, packets=3000, cmdseq=1000)
    n = len([l for l in F if l.startswith("in ")])
    # These turned a parent FAULT into a tight OK on v4; the cap keeps every one below OK.  (They may land BLIND: the
    # parent gives the same lies BLIND at a high frame rate, review rounds 3-4.)
    for name, lies in (("S1: stamps +2, 1 in 5 moves 2 moves stale", {m: (-2, -2, -2) for m in range(40, n - 40, 5)}),
                       ("A: 1 in 8 moves led 3 moves", {m: (-2, 3, 3) for m in range(40, n - 40, 8)}),
                       ("B: 1 in 25 moves 17 moves stale", {m: (-17, -2, -17) for m in range(100, n - 100, 25)}),
                       ("B: 1 in 80 moves 62 moves stale", {m: (-62, -2, -62) for m in range(100, n - 100, 80)})):
        rep = report_inproc(*forge_cmds(F, lies))
        check(fault(rep) or not tight(rep), "round 3, %s: never a tight OK (%s)" % (name, rep.info.get("angle_rule")))
    rep = report_inproc(*forge_cmds(F, {}))
    check(not fault(rep) and tight(rep) and not excused(rep), "...the forger's honest pair (labels aligned, stamps +2): "
          "tight OK, nothing excused (no rule would fault)")
    # Round 3 (predicate): a steady delay that lines the clock join up, with leads on 1 move in 60.  The column is the
    # client's, so no per-move test keeps this a FAULT (round 4); the cap keeps it from OK.
    for sh in (-3, -2):
        rep = report_inproc(leads(L3, 60, 1.0), view_for(L3, shift=sh))
        check(fault(rep) or not tight(rep), "round 3: steady %d-tick delay, a 1-move lead on 1 move in 60: never a "
              "tight OK (%s)" % (-sh, rep.info.get("angle_rule")))
    # Round 5 (predicate): an excusal that does not clear its rule is dropped -- a fault that stands keeps the
    # parent's figures; and a run with too few one-frame ticks keeps that as its reason.
    import reccheck as _rcp
    big = snapped(L, 10 ** 6, 30.0, 250, start=60)
    rep = report_inproc(big, w)
    par = _rcp.ANG_CMD_REMOTE
    _rcp.ANG_CMD_REMOTE = 10 ** 6
    try:
        base = report_inproc(big, w)
    finally:
        _rcp.ANG_CMD_REMOTE = par
    check(fault(rep) and not excused(rep) and rep.info.get("angle_solo") == base.info.get("angle_solo")
          and rep.faults == base.faults, "round 5: 30 deg on 250 moves of a remote run still faults, with the parent's "
          "figures and no excusal (%s)" % rep.info.get("angle_solo", "")[:90])
    D = build(sweep=600, packets=400, cmdseq=1000)
    rep = report_inproc(D, wobble_view(D, a=-3, b=-9, dense=2))
    check(int(rep.info.get("angle_solo", "0 ").split()[0]) < 100 and "NOT ENOUGH TO JUDGE" in rep.info.get("angle_solo", "")
          and "EXCUSALS" not in rep.info.get("angle_solo", ""),
          "round 5: a dense remote run with too few one-frame ticks keeps NOT ENOUGH TO JUDGE, not the excusal label (%s)"
          % rep.info.get("angle_solo", "")[-60:])
    # Round 6: when the command rule itself faults, no excusal touches the other rules' stored detail.
    cm = report_inproc(snapped(L3, 10, 45.0, 3), w3)
    par = _rcp.ANG_CMD_REMOTE
    _rcp.ANG_CMD_REMOTE = 10 ** 6
    try:
        cb = report_inproc(snapped(L3, 10, 45.0, 3), w3)
    finally:
        _rcp.ANG_CMD_REMOTE = par
    check(any("does not show what this recording sent" in f for f in cm.faults) and not excused(cm)
          and cm.faults == cb.faults and cm.info.get("angle_solo") == cb.info.get("angle_solo")
          and cm.info.get("angle_off") == cb.info.get("angle_off"),
          "round 6: a run the command rule faults keeps the parent's one-frame and sweep detail (no excusal)")
    # Round 7: a sidecar that already carries a validation fault faults anyway; no excusal touches its angle detail.
    top = int([l.split() for l in L if l.startswith("end ")][0][1])
    wv = w + [w[-1].split()[0] + "1 " + " ".join([w[-1].split()[1], str(top + 5)] + w[-1].split()[3:])]
    par = _rcp.ANG_CMD_REMOTE
    _rcp.ANG_CMD_REMOTE = 10 ** 6
    try:
        vb = report_inproc(L, wv)
    finally:
        _rcp.ANG_CMD_REMOTE = par
    vr = report_inproc(L, wv)
    check(any("reaches tick" in f for f in vr.faults) and not excused(vr) and vr.faults == vb.faults
          and vr.info.get("angle_solo") == vb.info.get("angle_solo"),
          "round 7: a validation-faulted sidecar keeps the parent's angle faults and detail (%s)" % vr.faults[:1])
    # Round 4 (predicate): excusals apply only where a rule would fault, so a stray late stamp costs no OK.
    G = build(sweep=600, packets=1000, cmdseq=1000)
    gv = view_for(G, shift=-3)
    gv = gv[:4] + [" ".join(ln.split()[:2] + [str(max(0, int(ln.split()[2]) - 1))] + ln.split()[3:])
                   if i >= 20 and (i - 20) % 200 in (0, 1) else ln for i, ln in enumerate(gv[4:])]
    rep = report_inproc(G, gv)
    check(not fault(rep) and tight(rep) and not excused(rep),
          "round 4: an honest steady-delay pair with one late stamp in 200 frames keeps its tight OK")
    # Round 4 (attack): the format's one backward step in the command column put a far frame in a lie command's group
    # (frames at tick-3, two picks per early tick), excusing 300 contiguous moves 30 deg off.  Groups must be contiguous.
    rs = [l.split() for l in F if l.startswith("in ")]
    yaw = [float(f[8]) for f in rs]
    ticks = [int(f[2]) - HORIZON for f in rs]
    top = int([l.split() for l in F if l.startswith("end ")][0][1])
    lies = list(range(2000, 2300))
    ok = lambda t, m: 31.0 <= (yaw[t] - yaw[m - 1] + 180.0) % 360.0 - 180.0 <= 175.0
    pairs, t, k = [], 100, 0
    while k < len(lies) and t < 1900:
        if k + 1 < len(lies) and ok(t, lies[k]) and ok(t, lies[k + 1]):
            pairs.append((t, lies[k], lies[k + 1]))
            k += 2
        t += 1
    pt = {q[0]: q for q in pairs}
    fr = lambda j, c, dt=0.0: "%.4f %d %d %.2f %.2f 0" % (10.0 + ticks[j] * TICK + dt, c, max(0, ticks[j] - 3),
                                                          float(rs[j][7]), yaw[j])
    ev = ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"]
    for j in range(len(rs)):
        if 0 <= ticks[j] <= top:
            if pairs[0][0] <= j <= pairs[-1][0]:
                if j in pt:
                    ev += [fr(j, 1000 + pt[j][1]), fr(j, 1000 + pt[j][2], 0.004)]
                continue
            ev.append(fr(j, 1000 + j + 1))
    erec = [l for l in F]
    k = 0
    for idx, l in enumerate(erec):
        if l.startswith("in "):
            if k in set(lies):
                f = l.split(" ")
                f[8] = "%.4f" % (float(f[8]) + 30.0)
                erec[idx] = " ".join(f)
            k += 1
    rep = report_inproc(erec, ev)
    check(k == len(rs) and len(pairs) == 150 and fault(rep),
          "round 4: 300 contiguous moves 30 deg off behind a command-column reset: still a fault (%s)"
          % rep.info.get("angle_rule"))
    import reccheck as _rc
    keep = _rc.ANG_CMD_REMOTE
    _rc.ANG_CMD_REMOTE = 10 ** 6
    try:
        f = report_inproc(L, w)
    finally:
        _rc.ANG_CMD_REMOTE = keep
    check(not fault(f) and not excused(f) and noalign(f), "with the remote gate unreachable the honest remote pair "
          "is still no fault: the one-frame rule joins within a tick of the named delay (P1877)")


def case_angle_sweep_joins_at_the_named_offset():
    """P1599.  A SWEEP JUDGED AT THE WRONG OFFSET MEASURES NOTHING.

    Lobby sidecars lag by a delay that changes by a tick within a run, so no
    offset holds to 0.05 deg and the join stayed at zero -- where the sweep rule
    faults any delayed pair whatever it holds.  148 of 234 lobby angle FAULTs
    (17 Nov) came from that alone.  The sweep rules now join at the offset the
    frames' own angles name; the one-frame rule keeps its join and verdicts.
    `dense` gives the high-frame-rate shape (few one-frame ticks) of those 148."""
    L = build(sweep=600, packets=400)    # ~1.3 deg a tick: a 4-tick error is past the 3x cut
    view = wobble_view(L, dense=3)
    f, n = run(L, view=view)
    check(not f, "a dense sidecar whose delay changes between three and four ticks is not a fault")
    check(any("the sweep rules judge at +3 ticks" in x or "the sweep rules judge at +4 ticks" in x for x in n),
          "...and the sweep rules say where they joined")
    if f:
        print("        got: %s" % f[:2])
    import reccheck as _rc
    keep, keepn = _rc.ANG_LAG_VOTE, getattr(_rc, "ANG_LAG_NAMES", None)
    _rc.ANG_LAG_VOTE, _rc.ANG_LAG_NAMES = float("inf"), -1.0     # neither the vote nor P1877's score names it
    try:
        f2 = run_inproc(L, view)
    finally:
        _rc.ANG_LAG_VOTE, _rc.ANG_LAG_NAMES = keep, keepn
    check(any("the sidecar does not describe this recording" in x for x in f2),
          "CONTROL: without the named offset the same pair is the sweep rule's fault")
    check(not run_inproc(L, view), "...and with it back, in the same process, it is not")
    # One frame a tick, the same wobble: the one-frame rule joins within a tick of the named offset too (P1877).
    f3, n3 = run(L, view=wobble_view(L))
    check(not f3 and any("so it joined at +" in x and "(P1877)" in x for x in n3),
          "with one frame a tick the one-frame rule joins within a tick of the named offset, no fault (P1877)")
    # Still faults: a 90 deg block, and another run's sidecar.
    f4, _ = run(L, view=wobble_view(L, dense=3, rot=90.0, lo=0.4, hi=0.7))
    check(any("the sidecar does not describe this recording" in x for x in f4),
          "a dense wobbling sidecar with a 90 deg block is still the sweep rule's fault")
    f5, _ = run(L, view=wobble_view(build(sweep=450, packets=400), dense=3))
    check(bool(f5), "a dense wobbling sidecar from another run is still a fault")
    # A sidecar ahead of the recording is no delay: no named-offset join.
    f6, n6 = run(L, view=view_for(L, shift=3, dense=3))
    check(not any("the sweep rules judge at" in x for x in n6), "a sidecar AHEAD of the recording gets no named-offset join")
    # ...and one whose lead WOBBLES (no offset aligns, so only `vlag > 0` keeps the sweep at 0): review round 2.
    f7, n7 = run(L, view=wobble_view(L, a=3, b=4, dense=3))
    check(not any("the sweep rules judge at" in x for x in n7)
          and any("the sidecar does not describe this recording" in x for x in f7),
          "a dense sidecar whose LEAD wobbles between three and four ticks keeps the sweep fault at offset 0")
    # The stored detail names both offsets and the vote (rcptcheck stores angle_off and angle_solo, not notes).
    rep = report_inproc(L, view)
    off, solo = rep.info.get("angle_off", ""), rep.info.get("angle_solo", "")
    check(re.search(r"joined at \+[34] ticks: of \d+ sampled matched moves, \d+ name it exactly and \d+ lie within "
                    r"a tick of it; the one-frame figures are within a tick of it too \(P1877\)$", off) is not None
          and re.search(r"one-frame join at \+\d/\+\d/\+\d ticks \(P1877\)", solo) is not None,
          "angle_off names the sweep's offset and its vote, angle_solo the one-frame rule's offsets")
    check("the sweep's join, at +" in rep.info.get("angle_joined", "")
          and "the sweep's join, at +" in rep.info.get("angle_dev", ""),
          "...and angle_joined and angle_dev say they are the sweep's join")
    if not off.endswith("(P1599)"):
        print("        angle_off=%r angle_solo=%r" % (off, solo))


def case_angle_sweep_offset_gate():
    """P1599 REVIEW ROUND 2: three of the sweep join's predicates could be deleted without a test failing.
    Each one, against sweep_offset directly: moves to +3 in the base case, and each predicate alone keeps it."""
    import reccheck as rc
    hold = lambda n: (lambda off: n)                     # noqa: E731
    fl, vm = rc.ANG_LAG_FLOOR, rc.ANG_LAG_VOTE_MIN
    m = [{3}] * vm
    check(rc.sweep_offset(0, fl + 1, m, hold(vm))[0] == 3, "base: ten matched moves name +3 and it joins there")
    check(rc.sweep_offset(0, fl, m, hold(vm))[0] == 0, "...not when an offset aligns to 0.05 deg (bestsc at the floor)")
    check(rc.sweep_offset(0, fl + 1, m[1:], hold(vm))[0] == 0, "...not on one matched move fewer than the minimum")
    check(rc.sweep_offset(0, fl + 1, [{-3}] * vm, hold(vm))[0] == 0, "...not for a sidecar AHEAD (negative offset)")
    check(rc.sweep_offset(0, fl + 1, [{0}] * vm, hold(vm))[0] == 0, "...not at offset zero")
    check(rc.sweep_offset(0, fl + 1, m, hold(vm - 1))[0] == 0,
          "...not where the sweep would join fewer moves than the minimum (an empty join lost the one-frame fault)")
    few = [{3}] * 4 + [{100 + k} for k in range(vm - 4)]
    check(rc.sweep_offset(0, fl + 1, few, hold(vm))[0] == 0, "...not when under half the matched moves name it")
    half = [{2}] * 2 + [{3}] * 3 + [{100 + k} for k in range(vm - 5)]
    check(rc.sweep_offset(0, fl + 1, half, hold(vm))[:3] == (3, 3, 5),
          "...a tick either side counts toward the half, and the exact count is reported apart")
    for tie in ([{-3}] * vm + [{3}] * vm, [{3}] * vm + [{-3}] * vm):
        check(rc.sweep_offset(0, fl + 1, tie, hold(vm))[0] == 3, "a tie between -3 and +3 goes to +3, either order")
    cov = lambda at: (lambda off: 100 if off == 0 else at)     # noqa: E731
    F = rc.ANG_LAG_FREE
    far = [{F + 1}] * vm
    check(rc.sweep_offset(0, fl + 1, far, cov(75))[0] == F + 1 and rc.sweep_offset(0, fl + 1, far, cov(74))[0] == 0,
          "...and past ANG_LAG_FREE only where the sweep joins ANG_LAG_COVER of what offset 0 joins (75 of 100 yes, "
          "74 no)")
    check(rc.sweep_offset(0, fl + 1, [{F}] * vm, cov(vm))[0] == F and rc.sweep_offset(0, fl + 1, m, cov(vm))[0] == 3,
          "...but within ANG_LAG_FREE the shortfall is the delay's residue: +%d and +3 join on 10 of 100" % F)


def tail_view(lines, n, pad=0, rot=90.0, dense=3):
    """A dense sidecar 90 deg off everywhere, plus exact frames at run ticks 0.. for the last `n` in-range moves
    (and `pad` moves past the end): every exact match sits in one short stretch, at one far offset."""
    base = view_for(lines, rot=rot, dense=dense)
    rows = [l.split() for l in lines if l.startswith("in ")]
    E = int([l for l in lines if l.startswith("end ")][0].split()[1])
    tail = [f for f in rows if E - n < int(f[2]) - HORIZON <= E + pad]
    first = int(tail[0][2]) - HORIZON           # one offset for all of them: a move's tick minus this
    extra = ["0 0 %d %.2f %.2f 0" % (int(f[2]) - HORIZON - first, float(f[7]), float(f[8])) for f in tail]
    merged = sorted((ln.split() for ln in base[4:] + extra), key=lambda f: (int(f[2]), float(f[0])))
    return base[:4] + ["%.4f %d %s" % (10.0 + i * 0.002, 1000 + i, " ".join(f[2:])) for i, f in enumerate(merged)]


def case_angle_join_must_cover_the_run():
    """REVIEW ROUND 3 (P1599).  An offset at which few moves join judges few moves.  Exact matches confined to a
    short stretch named a far offset; the sweep then joined only that stretch.  P1599's named-offset join took 10
    such moves, and the lag search already accepted one on 50.  Both now need ANG_LAG_COVER of offset 0's join."""
    L = build(sweep=600, packets=1400)
    rep = report_inproc(L, tail_view(L, 20))
    check(not any("the sweep rules judge at" in x for x in rep.notes)
          and any("the sidecar does not describe this recording" in x for x in rep.faults),
          "20 exact moves in one stretch do not move the sweep; it judges the run at 0 and faults")
    rows = sum(1 for l in L if l.startswith("in "))
    E = int([l for l in L if l.startswith("end ")][0].split()[1])
    rep2 = report_inproc(L, tail_view(L, 60, pad=rows))
    check(rep2.info.get("angle_lag", "").startswith("+0 ticks")
          and any("the sidecar does not describe this recording" in x for x in rep2.faults),
          "60 exact moves plus the padding past the end are not an accepted lag either (%s)"
          % rep2.info.get("angle_lag", "")[:40])
    check(any(x.startswith("an offset of +") and "(ANG_LAG_COVER)" in x for x in rep2.notes)
          and not any(x.startswith("no tick offset lines") for x in rep2.notes),
          "...and the report says an offset aligned and was turned down for coverage, not that none aligned")
    check(E > 1000, "fixture: the run is long enough that the stretch is a small part of it (%d ticks)" % E)
    honest = report_inproc(L, view_for(L, dense=3))
    check(not honest.faults, "CONTROL: the same recording with an honest dense sidecar passes")


def until_seen_view(packets, S, dense=1, wobble=False, ghost=None, sweep=128):
    """(rec, view) for an honest client whose tick column lags by S (S/S+1 every 40 ticks with `wobble`) and that
    draws until it sees the finish, so its labels reach the run's end: offset 0 joins the first S moves and +S
    cannot.  view_for stops its frames at E - S, which is how round 3's cover floor passed the suite (round 4)."""
    rec = build(sweep=sweep, packets=packets)
    full = build(sweep=sweep, packets=packets + 4 * S + 50)
    M = max(int(l.split()[2]) - HORIZON for l in rec if l.startswith("in "))
    rec = bump_end(rec, "ticks", M - int([l for l in rec if l.startswith("end ")][0].split()[1]))
    if ghost:
        rec = with_ghost(rec, *ghost)
    byraw = {}
    for f in (l.split() for l in full if l.startswith("in ")):
        byraw.setdefault(int(f[2]) - HORIZON, (float(f[7]), float(f[8])))
    ticks = sorted(byraw)

    def ang(raw):
        if raw in byraw:
            return byraw[raw]
        lo, hi = max(t for t in ticks if t < raw), min(t for t in ticks if t > raw)
        (p0, y0), (p1, y1), w = byraw[lo], byraw[hi], (raw - lo) / (hi - lo)
        return p0 + (p1 - p0) * w, y0 + (y1 - y0) * w
    out, last = ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"], -1
    for raw in range(ticks[-1] + 1):
        lab = max(last, raw - (S + 1 if wobble and (raw // 40) % 2 else S))   # the column repeats, never steps back
        if lab < 0:
            continue
        if lab > M:
            break
        last = lab
        p, y = ang(raw)
        out += ["%.4f %d %d %.2f %.2f 0" % (10.0 + (raw + k / dense) * 0.01, 1000 + raw, lab, p, y)
                for k in range(dense)]
    return rec, out, M


def case_angle_delay_residue_is_not_thin_cover():
    """REVIEW ROUND 4 (P1599).  ANG_LAG_COVER measured a delay's own residue as thin cover: on a short run, or one
    mostly in ghost windows, an honest delayed pair fell back to offset 0 and faulted.  Within ANG_LAG_FREE ticks
    the floor does not apply; the far offsets it exists for are case_angle_join_must_cover_the_run's."""
    rec, view, M = until_seen_view(108, 34)
    rep = report_inproc(rec, view)
    check(not rep.faults and rep.info.get("angle_lag", "").startswith("+34 ticks"),
          "one frame a tick, 340 ms, a %d-tick run: the lag search accepts +34 and nothing faults (%s)"
          % (M, [x[:60] for x in rep.faults[:2]]))
    rec, view, M = until_seen_view(100, 40, dense=3, wobble=True, sweep=600)
    rep = report_inproc(rec, view)
    check(not rep.faults and any("the sweep rules judge at +4" in x for x in rep.notes),
          "dense, delay wobbling 40/41, a %d-tick run: the sweep joins at the named offset and passes (%s)"
          % (M, [x[:60] for x in rep.faults[:2]]))
    rec, view, M = until_seen_view(1500, 30, dense=3, wobble=True, ghost=(60, 1780), sweep=600)
    rep = report_inproc(rec, view)
    check(not rep.faults and any("the sweep rules judge at +3" in x for x in rep.notes),
          "dense, wobbling 30/31, ghost window over ticks 60-1780 of %d: the sweep joins and passes (%s)"
          % (M, [x[:60] for x in rep.faults[:2]]))


def early_view(lines, every, w=0.6, dense=1):
    """view_for, but every `every`-th move's tick holds ONE frame, drawn before that tick's turn was all in: it shows
    the angle `w` of the way from the previous move's.  The command sampled later, so its sent angle lies between that
    frame and the next command's first (a hitch on a fast client; a frame drawn early on a slow one).  Other ticks
    hold `dense` frames of the move's own angle."""
    rows = [l.split() for l in lines if l.startswith("in ")]
    end = [l.split() for l in lines if l.startswith("end ")]
    top = int(end[0][1]) if end else 10 ** 9
    out, prev = ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"], None
    for j, f in enumerate(rows):
        tk, pt, yw = int(f[2]) - HORIZON, float(f[7]), float(f[8])
        if 0 <= tk <= top:
            if prev is not None and j % every == 0:
                dy = ((yw - prev[1] + 180.0) % 360.0) - 180.0
                fr = [(prev[0] + w * (pt - prev[0]), ((prev[1] + w * dy) + 180.0) % 360.0 - 180.0)]
            else:
                fr = [(pt, yw)] * dense
            for k, (a, b) in enumerate(fr):
                out.append("%.4f %d %d %.2f %.2f 0" % (10.0 + (tk + k / float(len(fr))) * TICK, 1000 + j, tk, a, b))
        prev = (pt, yw)
    return out


def case_angle_one_frame_rule_needs_an_alignment():
    """P1877.  THE ONE-FRAME RULE JOINS WHERE THE FRAMES LINE UP, AND CONVICTS ONLY A CLIENT IT COVERS.

    Live 28 Nov: 84 of the 87 stored angle FAULTs were this rule -- judged at offset 0 after the frames had named
    another, or on a fast LAN client at 1-27% cover.  Each subject arm faulted on the parent reader; each control
    shows which gate acted, and that a lie still faults: at an exact alignment, or off every frame within a tick of
    the delay the frames name (review round 1: judging nothing there let the lie that broke the alignment escape)."""
    verdict = lambda rep: "FAULT" if rep.faults else ("OK" if rep.info.get("angle_rule") == "tight" else "BLIND")
    solo = lambda rep: rep.info.get("angle_solo", "")
    # A lagged honest client: 350 ms, the delay wobbling a tick, one frame a tick.  No offset aligns to 0.05 deg; the
    # frames name +23, where the sweep passes.  The parent judged the one-frame rule at the fallback 0.
    L = build(sweep=128, packets=1200)
    w = wobble_view(L, a=-23, b=-24)
    lagged = report_inproc(L, w)
    check(verdict(lagged) == "BLIND" and "NO EXACT ALIGNMENT, NOT CLEARED (P1877)" in solo(lagged),
          "a lagged honest pair (+23/+24, vote failing): BLIND, not FAULT (%s; %s)"
          % (verdict(lagged), solo(lagged)[-50:]))
    check(any("so it joined at +22/+23/+24 ticks" in x for x in lagged.notes),
          "...and the note says it joined within a tick of the offset the frames name")
    steady = view_for(L, shift=-23)
    check(verdict(report_inproc(L, steady)) == "OK", "CONTROL: the same delay held steady aligns at +23 and clears")
    q = 128 * QUANTUM                    # one move of the fixture's turn
    C = build(sweep=128, packets=1200, cmdseq=1000)
    for name, rec, view in (("1 deg snaps on 1 move in 70, steady +23", snapped(L, 70, 1.0), steady),
                            ("1 deg snaps on 1 move in 30, steady +23", snapped(L, 30, 1.0), steady),
                            ("half-move leads on 1 move in 4, steady +23", snapped(L, 4, deg=0.5 * q), steady),
                            ("1.5-move lags on 1 move in 4, steady +23", snapped(L, 4, deg=-1.5 * q), steady),
                            ("2-move leads on 1 move in 10, steady +23", snapped(L, 10, deg=2.0 * q), steady),
                            ("half-move leads on 1 move in 4, steady +23, numbered", snapped(C, 4, deg=0.5 * q),
                             view_for(C, shift=-23)),
                            ("1 deg snaps on 1 move in 30, +23/+24 wobble", snapped(L, 30, 1.0), w)):
        rep = report_inproc(rec, view)
        check(any("the sidecar is not this recording's" in x for x in rep.faults)
              and not any("the tight angle rule did not judge" in x for x in rep.notes),
              "%s: still the one-frame rule's fault, and no 'did not judge' note beside it (%s)"
              % (name, solo(rep)[-40:]))
    # The window's stated limit: a lead of exactly one move lands on the next tick's frame.
    lim = report_inproc(snapped(L, 10, deg=q), steady)
    check(verdict(lim) == "BLIND", "the stated limit: 1-move leads on 1 move in 10 at a steady +23 land within the "
          "window: BLIND (%s)" % verdict(lim))
    # A covered client at a confident 0 stays under the exact rule, command numbers or not: a command built after an
    # early frame faults (none in the fleet), so a one-move lead does too (P1856 review F3).
    P, Cl = build(sweep=128, packets=600), build(sweep=128, packets=600, cmdseq=1000)
    for name, rep in (("early frames on 1 tick in 5", report_inproc(P, early_view(P, 5))),
                      ("the same, numbered, command rule clean", report_inproc(Cl, early_view(Cl, 5))),
                      ("2-move leads on 1 move in 5, numbered", report_inproc(leads(Cl, 5, 2.0), view_for(Cl))),
                      ("1 deg snaps on 5% of moves", report_inproc(snapped(P, 20, 1.0), view_for(P)))):
        check(verdict(rep) == "FAULT", "covered, confident 0, %s: FAULT (%s)" % (name, verdict(rep)))
    # A fast client (three frames a tick) whose hitch ticks hold one early frame: 33% cover.  The parent faulted it.
    fast = report_inproc(P, early_view(P, 3, dense=3))
    check(verdict(fast) == "BLIND" and "PARTIAL COVER, NOT JUDGED (P1877)" in solo(fast),
          "a low-cover pair (33%% of moves held one frame, all off): BLIND, not FAULT (%s; %s)"
          % (verdict(fast), solo(fast)[:60]))
    fastc = report_inproc(Cl, early_view(Cl, 3, dense=3))
    check(verdict(fastc) == "BLIND", "...numbered, with the command rule clean: BLIND (%s)" % verdict(fastc))
    # 60% cover (two frames on 2 ticks in 5) is still under ANG_SOLO_COVER.
    ev = early_view(P, 3)
    mid = ev[:4]
    for ln in ev[4:]:
        mid.append(ln)
        f = ln.split()
        if int(f[2]) % 5 in (1, 2):
            mid.append(" ".join(["%.4f" % (float(f[0]) + 0.3 * TICK)] + f[1:]))
    m60 = report_inproc(P, mid)
    check(verdict(m60) == "BLIND" and "PARTIAL COVER" in solo(m60), "60%% cover, the same early frames: BLIND (%s)"
          % solo(m60)[:40])
    full = report_inproc(P, ev)
    check(verdict(full) == "FAULT", "CONTROL: the same early frames at full cover fault (%s)" % verdict(full))
    # STALE ANGLES INTERLEAVED ARE NOT A DELAY STEP (review round 2: a second offset with no distance or contiguity
    # bound let k-back stale angles on 1 move in 4 explain themselves, for any k).
    for k in (1, 2, 5, 20, 40):
        rep = report_inproc(snapped(P, 4, deg=-k * q, start=2), view_for(P))
        check(verdict(rep) == "FAULT", "%d-move-stale angles on 1 move in 4 at a confident 0: FAULT (%s)"
              % (k, verdict(rep)))
    rows, out = [l.split() for l in P if l.startswith("in ")], []
    k = 0
    for l in P:
        if l.startswith("in "):
            if k % 2:
                f = l.split()
                f[7:9] = rows[k - 1][7:9]
                l = " ".join(f)
            k += 1
        out.append(l)
    check(verdict(report_inproc(out, view_for(P))) == "FAULT", "every other move a tick stale: FAULT")
    # AN HONEST DELAY STEP (ANG_STEP_SEGS): a covered client whose delay steps mid-run, or spikes, for a stretch.
    # The parent faulted every one; the join takes the second offset over the stretch, one-frame and sweep alike.
    H = build(sweep=600, packets=1200)

    def relabel(lines, spans, base=0, dup=None, stray=None):
        """view_for with the tick column lowered by `base`, and by k more over each (k, first, end) frame span (labels
        hold, never step back); `dup(j)`: frame j is drawn twice; `stray`: that frame came late and the one 2 before
        it shows its angle."""
        body = [ln.split() for ln in view_for(lines)[4:]]
        top, end = 0, max(int(f[2]) for f in body)
        for j, f in enumerate(body):
            t = int(f[2]) - base - sum(k for k, a, b in spans if a <= j < b)
            top = min(end, max(top, t, 0))
            f[2] = "%d" % top
        if stray is not None:
            body[stray - 2][3:5], body[stray][3:5] = body[stray][3:5], body[stray - 3][3:5]
        out = view_for(lines)[:4]
        for j, f in enumerate(body):
            out.append(" ".join(f))
            if dup and dup(j):
                out.append(" ".join(["%.4f" % (float(f[0]) + 0.3 * TICK)] + f[1:]))
        return out

    def step_view(lines, k, lo, hi, stray=None, base=0):
        n = len(view_for(lines)) - 4
        return relabel(lines, [(k, lo * n, hi * n)], base=base, stray=stray)

    def stale_ticks(lines, ticks, which):
        """The `in` rows numbered in `which` carry the angles of the row `ticks` run ticks before them."""
        rows = [l.split() for l in lines if l.startswith("in ")]
        bytick = {int(f[2]): f for f in rows}
        out, k = [], 0
        for l in lines:
            if l.startswith("in "):
                src = bytick.get(int(l.split()[2]) - ticks)
                if k in which and src:
                    f = l.split()
                    f[7:9] = src[7:9]
                    l = " ".join(f)
                k += 1
            out.append(l)
        return out
    for k, lo, hi, base in ((4, 0.5, 1.0, 0), (-2, 0.5, 1.0, 4), (2, 0.49, 0.51, 0), (5, 0.49, 0.51, 0),
                            (2, 0.985, 1.0, 0), (8, 0.5, 1.0, 0)):
        rep = report_inproc(H, step_view(H, k, lo, hi, base=base))
        check(verdict(rep) == "BLIND" and "over run ticks" in solo(rep),
              "an honest delay step of %+d over %g-%g of the run, from +%d: BLIND, not FAULT (%s; %s)"
              % (k, lo, hi, base, verdict(rep), rep.faults[:1] or solo(rep)[-60:]))
    sp = report_inproc(H, step_view(H, 2, 0.49, 0.51, stray=300))
    check(verdict(sp) == "BLIND", "...a spike beside one stray frame drawn late: BLIND (ANG_STEP_RUN) (%s)"
          % verdict(sp))
    for k in (9, 12):
        far = report_inproc(H, step_view(H, k, 0.5, 1.0))
        check(verdict(far) == "FAULT", "a step of +%d, past ANG_CMD_STEP: FAULT (%s)" % (k, verdict(far)))
    # The bound, and its price: three spikes change places six times, over ANG_STEP_SEGS, so even an honest client
    # spiking three times faults.  (A lie that is exactly a constant tick delay over one stretch reads as one step.)
    def spikes(lines, k, at):
        n = len(view_for(lines)) - 4
        return relabel(lines, [(k, a * n, (a + 0.02) * n) for a in at])
    three = report_inproc(H, spikes(H, 2, (0.2, 0.5, 0.8)))
    check(verdict(three) == "FAULT", "three 2-tick delay spikes: FAULT, the bound's price (%s)" % verdict(three))
    two = report_inproc(H, spikes(H, 2, (0.5, 0.98)))
    check(verdict(two) == "BLIND", "...a spike and a step at the end (3 change places): BLIND (%s)" % verdict(two))
    # The step offset applies over its stretches only: angles 4 ticks stale on 1 move in 10 of the first half, which +4
    # would explain anywhere, stay a fault beside an honest +4 step over the second half.
    hn = len(view_for(H)) - 4
    out1 = report_inproc(stale_ticks(H, 4, set(range(100, 550, 10))), relabel(H, [(4, hn // 2, hn)]))
    check(verdict(out1) == "FAULT", "a +4 step over the second half beside 4-tick-stale angles on 1 in 10 of the first "
          "half: FAULT (%s)" % verdict(out1))
    two = report_inproc(H, spikes(H, 2, (0.3, 0.6)))
    check(verdict(two) == "FAULT", "two spikes back to base (4 change places, over ANG_STEP_SEGS): FAULT, a price (%s)"
          % verdict(two))
    # ANG_STEP_RUN from both sides: a 5-tick spike on a short run is a step; a 4-tick stray beside a spike is not.
    Hs = build(sweep=600, packets=400)
    sh = report_inproc(Hs, relabel(Hs, [(2, 150, 159)]))
    check(verdict(sh) == "BLIND", "a spike of 5 one-frame ticks (1.5%% of a short run): BLIND (%s)" % solo(sh)[:50])
    st4 = report_inproc(H, relabel(H, [(2, 300, 308), (2, int(0.5 * hn), int(0.52 * hn))]))
    check(verdict(st4) == "BLIND", "a 4-tick stray at the spike's offset beside the spike: BLIND (%s)" % verdict(st4))
    # A stray clean only at the first offset inside a spike does not split it (review 3) -- but a delay toggling by 2
    # for 30 frames in every 34 is too many places to be one step.
    sv = relabel(H, [(2, int(0.4 * hn), int(0.45 * hn))])
    mid = [ln.split() for ln in sv[4:]][int(0.425 * hn)]
    st1 = [(" ".join(f[:7] + mid[3:5] + f[9:])
            if l.startswith("in ") and int(f[2]) - HORIZON == int(mid[2]) else l)
           for l, f in ((l, l.split()) for l in H)]
    sp1 = report_inproc(st1, sv)
    check(verdict(sp1) == "BLIND", "a spike with one tick inside it clean only at offset 0: BLIND (%s)" % verdict(sp1))
    tg = report_inproc(H, relabel(H, [(2, a, a + 30) for a in range(300, 700, 34)]))
    check(verdict(tg) == "FAULT", "a delay toggling 2 ticks for 30 frames in 34: FAULT (%s)" % verdict(tg))
    # A step is a delay: from a confident 0 an earlier offset is a lead (review 3).
    for t, m0, m1 in ((-6, 400, 600), (-1, 400, 440)):
        ld = report_inproc(stale_ticks(H, t, set(range(m0, m1))), view_for(H))
        check(verdict(ld) == "FAULT", "a %d-tick lead over moves %d-%d at a confident 0: FAULT (%s)"
              % (-t, m0, m1, verdict(ld)))
    # Its edges: a 1-move lead over 40 consecutive moves is no step (c >= 0, not -1); a step back to 0 from a
    # delay the frames name is one (c may be 0); a stray splits a step when the stretch on either side of it is under
    # ten times its length (the smaller side counts), and a run of 5 at the first offset always does.
    l40 = report_inproc(snapped(H, 10 ** 6, deg=600 * QUANTUM, run=40, start=300), view_for(H))
    check(verdict(l40) == "FAULT", "a 1-move lead over moves 300-339: FAULT (%s)" % verdict(l40))
    back = report_inproc(H, relabel(H, [(2, 3, 300), (2, 600, 800)]))
    check(verdict(back) == "BLIND", "a delay of +2 over most of the run, back to 0 twice: BLIND (%s)" % verdict(back))
    sv2 = relabel(H, [(2, 400, 440)])
    mid2 = [ln.split() for ln in sv2[4:]][432]
    st2 = [(" ".join(f[:7] + mid2[3:5] + f[9:])
            if l.startswith("in ") and int(f[2]) - HORIZON == int(mid2[2]) else l)
           for l, f in ((l, l.split()) for l in H)]
    check(verdict(report_inproc(st2, sv2)) == "FAULT", "a stray 8 ticks before a spike's end splits it: FAULT")
    check(verdict(report_inproc(H, relabel(H, [(2, 300, 400), (2, 407, 507)]))) == "FAULT",
          "two 100-frame spikes 7 frames apart are two spikes: FAULT")
    # The search runs when only the sweep would fault: a +4 step over 15% of the run drawn twice a tick but on 1 tick
    # in 20 (its one-frame ticks under ANG_SOLO_HOLD) is the sweep's to clear.
    a15, b15 = int(0.6 * hn), int(0.75 * hn)
    so = report_inproc(H, relabel(H, [(4, a15, b15)], dup=lambda j: a15 <= j < b15 and j % 20))
    check(verdict(so) == "BLIND" and "over run ticks" in solo(so), "a step only the sweep would fault on: BLIND (%s)"
          % verdict(so))
    # No P1856 excusal on a stepped join: a remote +3 pair with a 12-frame spike and half-move leads on 1 move in 100
    # (on their own command's drawn path) keeps its fault.
    C3 = build(sweep=600, packets=1200, cmdseq=1000)
    pe = report_inproc(snapped(C3, 100, deg=0.5 * 600 * QUANTUM), relabel(C3, [(3, 500, 512)], base=3))
    check(verdict(pe) == "FAULT", "a stepped remote pair's leads are not excused (P1856 at an exact join only) (%s)"
          % verdict(pe))
    # The step needs cover too: on a fast client (2 frames on 2 ticks in 3) the same stale stretch, 4 ticks back, is
    # past the sweep's cut and stays its fault.
    dv2 = view_for(H, dense=2)
    fast = dv2[:4] + [ln for j, ln in enumerate(dv2[4:]) if not (j % 2 and int(ln.split()[2]) % 3 == 0)]
    fs = report_inproc(stale_ticks(H, 4, set(range(400, 700))), fast)
    check(any("does not describe this recording" in x or "does not match its sidecar" in x for x in fs.faults),
          "a 4-tick-stale stretch at 33%% cover stays the sweep's fault (no step under ANG_SOLO_COVER) (%s)"
          % verdict(fs))
    # A sidecar 0.3 deg off everywhere (under the sweep's cut) plus exact frames replaying the last 60 moves at run
    # ticks 0..: the far offset the replay names joins little (ANG_LAG_COVER), so the one-frame rule convicts at 0.
    F = build(sweep=600, packets=1400)
    far = report_inproc(F, tail_view(F, 60, rot=0.3, dense=1))
    check(verdict(far) == "FAULT" and any("the sidecar is not this recording's" in x for x in far.faults),
          "a 0.3 deg rotation behind a replayed tail naming a far, thin offset: still the one-frame rule's fault (%s)"
          % solo(far)[-50:])
    # The same rotation with three 12-move stretches replayed at +20, +30 and +40: no offset (or pair) lines the
    # files up, so the one-frame rule still convicts at 0.
    byraw = {int(f[2]) - HORIZON: (float(f[7]), float(f[8])) for f in (l.split() for l in F if l.startswith("in "))}
    v = view_for(F, rot=0.3)
    body = [ln.split() for ln in v[4:]]
    for at, off in ((200, 20), (500, 30), (800, 40)):
        for k in range(at, at + 12):
            src = byraw.get(int(body[k][2]) + off)
            if src:
                body[k][3], body[k][4] = "%.2f" % src[0], "%.2f" % src[1]
    spread = report_inproc(F, v[:4] + [" ".join(r) for r in body])
    check(any("the sidecar is not this recording's" in x for x in spread.faults),
          "a 0.3 deg rotation with stretches replayed at three offsets: still the one-frame rule's fault (%s)"
          % solo(spread)[-50:])
    # THE SWEEP'S HALF (ANG_LAG_NAMES): a dense sidecar 6 ticks late whose frames print 0.03 deg off (no exact key, so
    # the vote sees a handful of moves), 0.2 deg on 1 tick in 10: +6 misses 10% (refused), 0 misses all.  The parent
    # judged the sweep at 0 and faulted it (3 live runs); +6 names the delay and the sweep passes there.
    D = build(sweep=128, packets=400)
    dv = view_for(D, shift=-6, dense=3)
    db = [ln.split() for ln in dv[4:]]
    for k, f in enumerate(db):
        if k % 150:
            f[4] = "%.2f" % (float(f[4]) + (0.2 if int(f[2]) % 10 == 5 else 0.03))
    thin = report_inproc(D, dv[:4] + [" ".join(f) for f in db])
    check(not thin.faults and any("the sweep rules judge at +6 ticks" in x for x in thin.notes),
          "a 6-tick delay with a thin exact vote: the sweep joins at +6 and passes (%s)" % thin.faults[:1])
    d3 = [ln.split() for ln in dv[4:]]
    for k, f in enumerate(d3):
        if k % 150:
            f[4] = "%.2f" % (float(f[4]) + (0.2 if int(f[2]) % 10 in (1, 5, 8) else 0.03))
    thin3 = report_inproc(D, dv[:4] + [" ".join(f) for f in d3])
    check(not thin3.faults, "...and with 0.2 deg on 3 ticks in 10 (+6 misses 30%%, as the live runs' 15-37%%) (%s)"
          % thin3.faults[:1])
    d7 = [ln.split() for ln in dv[4:]]
    for k, f in enumerate(d7):
        if k % 150:
            f[4] = "%.2f" % (float(f[4]) + (0.2 if int(f[2]) % 10 < 7 else 0.03))
    thin7 = report_inproc(D, dv[:4] + [" ".join(f) for f in d7])
    check(any("does not describe this recording" in x for x in thin7.faults),
          "CONTROL: with 0.2 deg on 7 ticks in 10 (+6 misses 70%% of what 0 misses) the join stays at 0 (%s)"
          % [x[:60] for x in thin7.faults[:1]])
    # As in sweep_offset, the join moves only when nothing aligns: with offset 0's misses under ANG_LAG_FLOOR (here
    # raised over them, the winner refused by ANG_LAG_EDGE) the same pair keeps its join at 0.
    import reccheck as _rg
    kf, ke = _rg.ANG_LAG_FLOOR, _rg.ANG_LAG_EDGE
    _rg.ANG_LAG_FLOOR, _rg.ANG_LAG_EDGE = 150.0, 100.0
    try:
        gu = report_inproc(D, dv[:4] + [" ".join(f) for f in db])
    finally:
        _rg.ANG_LAG_FLOOR, _rg.ANG_LAG_EDGE = kf, ke
    check(any("does not describe this recording" in x for x in gu.faults)
          and not any("the sweep rules judge at" in x for x in gu.notes),
          "with offset 0's misses under ANG_LAG_FLOOR the join does not move (%s)" % [x[:50] for x in gu.notes[:1]])
    blk = report_inproc(snapped(D, 10 ** 6, 30.0, 60, start=150), dv[:4] + [" ".join(f) for f in db])
    check(any("does not describe this recording" in x or "does not match its sidecar" in x for x in blk.faults),
          "CONTROL: the same pair with 60 moves 30 deg off: the sweep still faults at +6")


def case_angle_sweep_join_keeps_the_one_frame_fault():
    """P1599 REVIEW ROUND 2.  Every sampled move voted, including those after the clock stopped, so a sidecar
    whose frames carry post-end moves' angles named an offset at which no in-range move had a frame: the empty
    sweep join returned before the one-frame rule, and its fault became missing evidence."""
    L = build(sweep=600, packets=1400)
    rows = [l.split() for l in L if l.startswith("in ")]
    E = int([l for l in L if l.startswith("end ")][0].split()[1])
    view = ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"]
    k = 0
    for f in rows:
        raw = int(f[2]) - HORIZON
        if E < raw <= E + 200:
            yaw = float(f[8]) if k % 2 == 0 else ((float(f[8]) + 1.5) + 180.0) % 360.0 - 180.0
            view.append("%.4f %d %d %.2f %.2f 0" % (10.0 + (raw - 200) * TICK, 1000 + raw - 200, raw - 200,
                                                     float(f[7]), yaw))
            k += 1
    check(k > 100, "fixture: the recording pads past its end (%d moves after it)" % k)
    rep = report_inproc(L, view)
    check(any("the sidecar does not describe this recording" in x for x in rep.faults)
          and "PARTIAL COVER, NOT JUDGED (P1877)" in rep.info.get("angle_solo", ""),
          "frames carrying post-end moves' angles still fault (the sweep; the one-frame rule at 11% cover: P1877)")
    check(not any("the sweep rules judge at" in x for x in rep.notes) and rep.info.get("angle_rule") is not None,
          "...the sweep does not move to an offset only skipped moves name, and the rule is reported")
    if not rep.faults:
        print("        notes=%s" % rep.notes[:3])
    # Skipped moves must not OUTVOTE the in-range ones either: a dense, delayed sidecar whose in-range frames are
    # 0.5 deg off on 90% of moves (inside the sweep's tolerance, so few exact matches), plus frames carrying the
    # post-end moves' angles 200 ticks early. The in-range moves name +3/+4 and the sweep passes there; counting
    # the post-end moves would name +200, where nothing in range matches.
    w = wobble_view(L, dense=3, rot=0.5, lo=0.0, hi=0.9)
    merged = sorted((ln.split() for ln in w[4:] + view[4:]), key=lambda f: (int(f[2]), float(f[0])))
    # All three clocks must run forward in file order: renumber cltime and the command frame in run-clock order.
    w2 = w[:4] + ["%.4f %d %s" % (10.0 + i * 0.002, 1000 + i, " ".join(f[2:])) for i, f in enumerate(merged)]
    rep2 = report_inproc(L, w2)
    check(not rep2.faults and any("the sweep rules judge at +3 ticks" in x or "the sweep rules judge at +4 ticks" in x
                                  for x in rep2.notes),
          "post-end moves do not outvote the in-range moves: the sweep joins at the in-range delay and passes")
    if rep2.faults:
        print("        faults=%s notes=%s" % (rep2.faults[:2], [x[:120] for x in rep2.notes[:3]]))
    # The same with GHOST-WINDOW moves in place of post-end ones (review round 3: only post-end was tested).
    G = with_ghost(L, 300, 900)
    wg = wobble_view(G, dense=3, rot=0.5, lo=0.0, hi=0.9)
    planted = ["0 0 %d %s %s 0" % (int(f[2]) - HORIZON - 200, "%.2f" % float(f[7]), "%.2f" % float(f[8]))
               for f in (l.split() for l in G if l.startswith("in "))
               if 300 <= int(f[2]) - HORIZON <= 900 and int(f[2]) - HORIZON - 200 >= 0]
    merged = sorted((ln.split() for ln in wg[4:] + planted), key=lambda f: (int(f[2]), float(f[0])))
    wg2 = wg[:4] + ["%.4f %d %s" % (10.0 + i * 0.002, 1000 + i, " ".join(f[2:])) for i, f in enumerate(merged)]
    rep3 = report_inproc(G, wg2)
    check(len(planted) > 300 and not rep3.faults
          and any("the sweep rules judge at +3 ticks" in x or "the sweep rules judge at +4 ticks" in x
                  for x in rep3.notes),
          "ghost-window moves do not outvote the in-range ones either (%d planted)" % len(planted))
    if rep3.faults:
        print("        faults=%s" % [x[:120] for x in rep3.faults[:2]])


def case_angle_sweep_join_is_v9_only():
    """P1599 REVIEW ROUND 3.  A `.v_angle` (pre-v9) source has no one-frame rule, so "the one-frame figures are at
    +0" would describe nothing, and the named-offset join was calibrated on v9 pairs: such a source keeps main's
    join.  And angle_lag's share is the share of the offset it names, not of the winner a fallback rejected."""
    L8 = build(ver=8, sweep=600, packets=400)
    rep = report_inproc(L8, wobble_view(L8, dense=3))
    check(not any("the sweep rules judge at" in x for x in rep.notes) and "P1599" not in rep.info.get("angle_off", ""),
          "a pre-v9 recording's sweep keeps its join (%s)" % rep.info.get("angle_source"))
    L = build(sweep=600, packets=400)
    rep9 = report_inproc(L, wobble_view(L, dense=3))
    m = re.match(r"\+0 ticks.*named by (\d+)% of sampled moves", rep9.info.get("angle_lag", ""))
    check(m is not None and int(m.group(1)) < 10 and any("the sweep rules judge at" in x for x in rep9.notes),
          "angle_lag at +0 gives +0's own share, not the delay's (%s)" % rep9.info.get("angle_lag"))


def retry_clock_pair(retries=2, resets=2):
    """Server retry markers; client-local clocks reset while run ticks increase."""
    base = head(build(sweep=128), "flags", 1)
    out, pending = [], [2 + 2 * n for n in range(retries)]
    for line in base:
        if line.startswith("in "):
            tick = int(line.split()[2]) - HORIZON
            while pending and tick >= pending[0]:
                out.append("retry %d" % pending.pop(0))
        out.append(line)
    assert not pending
    view = ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin",
            "10.0 100 0 0 0 0", "11.0 101 1 0 0 0"]
    for n in range(resets):
        view += ["1.0 1 %d 0 0 0" % (2 + 2 * n),
                 "2.0 2 %d 0 0 0" % (3 + 2 * n)]
    return out, view


def cold_clock_pair(why="load", resets=2, restore=True):
    lines = build(ver=10, sessions=((10, 3, why), (20, 3, why)))
    out = []
    for line in lines:
        out.append(line)
        if restore and line.startswith("pause "):
            ticks = line.split()[3]
            out.append("retry %s" % ticks if why == "retry" else "resume 1 %s" % ticks)
    boundaries = [int(float(l.split()[4])) for l in lines if l.startswith("session ")]
    _unused, view = retry_clock_pair(0, resets)
    ticks = [0, boundaries[0] - 1]
    for n in range(resets):
        t = boundaries[n] if n < len(boundaries) else boundaries[-1] + 2 * (n - 1)
        ticks += [t, t + 1]
    for i, tick in enumerate(ticks):
        f = view[i + 4].split(); f[2] = str(tick); view[i + 4] = " ".join(f)
    return out, view


def case_view_resume_slot_history():
    base, view = retry_clock_pair()
    for slot, valid in (("1", True), ("0", True), ("999", True),
                        ("bad", False), ("1000", False), ("-1", False),
                        ("1.0", False), ("\u0662", False), ("1" * 129, False)):
        lines = ["resume %s %s" % (slot, l.split()[1]) if l.startswith("retry ") else l
                 for l in base]
        f, _notes, report = run(lines, view=view, report=True)
        acted = (not f and "angle_rule     unavailable" in report) if valid else any(
            "goes backwards" in x for x in f)
        check(acted, "resume slot %s: valid history only grants reset allowance" % ascii(slot[:20]))


def frame_rows(ticks, t0=0.0, c0=0, yaw=None):
    """.view frames over `ticks` in order: cltime and command numbers run on, as one client session."""
    return ["%.4f %d %d 3.00 %.2f 0" % (t0 + k * TICK, c0 + k, tk,
                                         90.0 if yaw is None else (yaw + 0.5 * k + 180.0) % 360.0 - 180.0)
            for k, tk in enumerate(ticks)]


def restart_view(lines, attempts=(300,), land=0, rot=0.0, upto=None):
    """P1922: the five live receipts' shape (bhop runs of 21 Sep - 14 Oct, receipt FAULT "run clock goes backwards
    at frame N: 0 after N" / "1 after N"): one sidecar across passes back through the start box.  Each earlier
    attempt's frames from tick 0, other angles; then the run clock back to `land` with cltime and command numbers
    running on, and this recording's attempt ending a tick short of its end.  `upto` cuts that attempt."""
    final = [f for f in view_for(lines, rot=rot)[4:] if int(f.split()[2]) >= land
             and (upto is None or int(f.split()[2]) <= upto)]
    early, c = [], 0
    for n in attempts:
        early += frame_rows(range(n), t0=c * TICK, c0=c, yaw=37.0)
        c += n
    assert c < 1000, "earlier attempts must precede view_for's cltime 10.0 and command 1000"
    return ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"] + early + final


def rewind_pair(view_ticks, restore="resume 1 %s", at=(10,), why=None):
    """P1922: a rewind go / TAS back the client did not trim.  Real pairs: rig1872 (resume 1 341, the .view 475
    -> 343) and round8 (resume 2 30, 35 -> 30).  A cold load's `pause`/restore/`session` after each packet in
    `at`, at run tick packet + 1 (11 by default)."""
    why = why or ("retry" if restore and restore.startswith("retry") else "load" if restore else "drop")
    out = []
    for line in build(ver=10, sessions=tuple((pk, 3, why) for pk in at)):
        out.append(line)
        if line.startswith("pause ") and restore:
            out.append(restore % line.split()[3])
    return out, ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"] + frame_rows(view_ticks, t0=10.0, c0=100)


def dropped(notes):
    """-> [(restore tick, frames dropped)] from view_run_clock's notes, in note order (the walk runs from the end)."""
    return [(int(m.group(1)), int(m.group(2))) for m in
            (re.search(r"restore at tick (\d+): the (\d+) frame", x) for x in notes) if m]


def case_view_clock_restart():
    """P1922: a run clock back to where a run begins, the frames after it this recording to its end."""
    base = build(sweep=128, packets=600)
    f, _n, report = run(base, view=view_for(base), report=True)
    check(not f and "angle_rule     tight" in report, "CONTROL: the attempt alone joins under the tight rule")
    for label, view, restarts in (("one earlier attempt, back to 0", restart_view(base), 1),
                                  ("two earlier attempts, back to 1", restart_view(base, attempts=(200, 150), land=1), 2),
                                  ("an earlier attempt longer than this run", restart_view(base, attempts=(900,)), 1)):
        f, n, report = run(base, view=view, report=True)
        check(not f and "angle_rule     tight" in report and any("earlier attempt" in x for x in n)
              and "view_restarts  %d" % restarts in report,
              "%s: not a fault, the angle rules still judge this recording's attempt, %d restart(s) counted"
              % (label, restarts))
        if f:
            print("        %s" % f)
    f, _ = run(base, view=restart_view(base, rot=5))
    check(any("sidecar" in x or "does not describe" in x for x in f),
          "a rotated final attempt still faults: the restart excuses only the frames before it")
    copy = []
    for line in view_for(base)[4:]:
        t = line.split()
        copy.append(" ".join(["%.4f" % (float(t[0]) - 10.0), str(int(t[1]) - 1000)] + t[2:]))
    f, _ = run(base, view=view_for(base)[:4] + copy + view_for(base, rot=5)[4:])
    check(any("sidecar" in x or "does not describe" in x for x in f),
          "FORGED: an honest copy before the restart cannot stand in for the rotated attempt after it (never joined)")
    f, _ = run(base, view=restart_view(base, upto=400))
    check(any("run clock goes backwards" in x for x in f),
          "FORGED: a restart whose frames stop 200 ticks short of the end is not this recording's start")
    view = restart_view(base)
    i = next(k for k, l in enumerate(view) if len(l.split()) == 6 and float(l.split()[0]) >= 10.0
             and int(l.split()[2]) >= 300)
    fields = view[i].split()
    fields[2] = "8"
    f, _ = run(base, view=view[:i] + [" ".join(fields)] + view[i:])
    check(any("run clock goes backwards" in x for x in f),
          "FORGED: a step back to tick 8 mid-attempt is no run start, even with an earlier restart explained")
    bad = head(base[:], "flags", 1)
    bad.append(next(l for l in bad if l.startswith("end ")))
    f, _ = run(bad, view=restart_view(base))
    check(any("run clock goes backwards" in x and "own faults leave no reset history" in x for x in f),
          "a recording with its own fault grants no restart (the reset-history guard), and says so")
    f, _ = run(restart_view(base), name="t.view")
    check(any("a sidecar alone has no recording to explain it" in x for x in f),
          "a standalone sidecar has no recording to explain it, and says so")


def lag_restart(base, lag):
    """P1922: a numbered run restarted through the start box on a client `lag` ticks behind: frames keep the old
    clock until the restart's snapshot arrives, then show the move's tick - lag, and drawing goes on to the finish."""
    early = frame_rows(range(300), yaw=37.0)
    out, old = [], 300
    for line in view_for(base)[4:]:
        t = line.split()
        tk = int(t[2])
        t[2] = str(old if tk < lag else tk - lag)
        old += tk < lag
        out.append(" ".join(t))
    last = out[-1].split()
    for k in range(1, lag + 1):
        out.append("%.4f %d %d %s %s 0" % (float(last[0]) + k * TICK, int(last[1]) + k, int(last[2]) + k,
                                           last[3], last[4]))
    return ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"] + early + out


def case_view_clock_restart_commands():
    """P1922: where the recording numbers its moves, a restart's dropped frames must come before them."""
    base = build(sweep=128, packets=600, cmdseq=1000)
    honest = view_for(base)
    f, _ = run(base, view=honest)
    check(not f, "CONTROL: a numbered recording and its sidecar")
    f, n = run(base, view=restart_view(base))
    check(not f and any("earlier attempt" in x for x in n), "earlier attempt's commands (0..299) before 1000: a restart")
    # Latency: the first frames after the start command still show the old clock.
    lag = restart_view(base)
    body = [k for k, l in enumerate(lag) if len(l.split()) == 6 and float(l.split()[0]) >= 10.0]
    for n_old, k in enumerate(body[:6]):
        t = lag[k].split()
        t[2] = str(300 + n_old)
        lag[k] = " ".join(t)
    f, n = run(base, view=lag)
    check(not f and any("earlier attempt" in x for x in n),
          "old-clock frames on commands 1000-1005 (one round trip) are still the earlier attempt")
    still = build(packets=600, cmdseq=1000)
    f, n = run(still, view=lag_restart(still, 45))
    check(not f and any("earlier attempt" in x for x in n),
          "a client 45 ticks behind: old-clock frames on the first 45 ticks' commands are still the earlier attempt")
    f, _ = run(still, view=lag_restart(still, 60))
    check(any("run clock goes backwards" in x for x in f),
          "60 ticks behind: the dropped frames reach commands past tick 57 (VIEW_OPEN_TICK + ANG_LAG_FREE): a fault")
    probe = honest[:]
    i = next(k for k, l in enumerate(probe) if len(l.split()) == 6 and int(l.split()[2]) >= 300)
    t = probe[i].split()
    t[2] = "5"
    probe.insert(i, " ".join(t))
    f, _ = run(base, view=probe)
    check(any("run clock goes backwards" in x for x in f),
          "FORGED: a step to tick 5 mid-run drops this run's own commands: not a restart")
    plain = build(sweep=128, packets=600)
    f, n = run(plain, view=view_for(plain)[:i] + [" ".join(t)] + view_for(plain)[i:])
    check(not f and any("earlier attempt" in x for x in n),
          "LIMIT: with no command numbers (the five old runs) the same probe reads as a restart")


def case_view_clock_restore():
    """P1922: a step back explained by the recording's restore; the abandoned frames from it on are not judged."""
    R = lambda a, b: list(range(a, b))
    L, view = rewind_pair(R(0, 31))
    f, _ = run(L, view=view)
    check(not f, "CONTROL: a trimmed sidecar beside a cold load (no step)")
    for label, ticks, kw, want in (
            ("lands on the restore (round8 35 -> 30)", R(0, 36) + R(11, 41), {}, [(11, 25)]),
            ("lands 2 ticks after it (rig1872 475 -> 343)", R(0, 31) + R(13, 41), {}, [(11, 20)]),
            ("lands 7 ticks after it", R(0, 31) + R(18, 41), {}, [(11, 20)]),
            ("the abandoned attempt ran past the recording's end", R(0, 61) + R(11, 41), {}, [(11, 50)]),
            ("the same save loaded twice, each frame from its tick (the first resume cut by the second)",
             R(0, 31) + R(11, 21) + R(11, 41), {}, [(11, 30)]),
            ("an earlier untrimmed load inside the abandoned stretch", R(0, 31) + R(25, 36) + R(11, 41), {},
             [(11, 31)]),
            ("two restores, each step its own (latest first)", R(0, 31) + R(11, 26) + R(18, 41),
             {"at": (10, 17), "restore": "resume 1 %s"}, [(18, 8), (11, 20)]),
            ("a retry", R(0, 31) + R(11, 41), {"restore": "retry %s"}, [(11, 20)])):
        L, view = rewind_pair(ticks, **kw)
        f, n, report = run(L, view=view, report=True)
        check(not f and dropped(n) == want and "angle_rule     unavailable" in report,
              "%s: not a fault, %s dropped, never an angle OK" % (label, want))
        if f or dropped(n) != want:
            print("        %s %s" % (f, dropped(n)))
    for label, ticks, restore in (
            ("lands 8 ticks after the restore", R(0, 31) + R(19, 41), "resume 1 %s"),
            ("lands below the restore", R(0, 31) + R(8, 41), "resume 1 %s"),
            ("two steps, one restore", R(0, 31) + R(11, 26) + R(20, 41), "resume 1 %s"),
            ("an invalid resume slot grants nothing", R(0, 31) + R(11, 41), "resume bad %s"),
            ("no restore at all (a drop session)", R(0, 31) + R(11, 41), None)):
        L, view = rewind_pair(ticks, restore)
        f, _ = run(L, view=view)
        check(any("run clock goes backwards" in x for x in f), "FORGED: %s still faults" % label)
    L, view = rewind_pair(R(0, 31) + R(20, 26) + R(24, 41))
    f, _ = run(L, view=view)
    check(any("run clock goes backwards at frame 31: 20 after 30" in x and "(2 such steps)" in x for x in f),
          "the fault names the first unexplained step in file order, and how many there are")
    L, view = rewind_pair(R(0, 31) + R(11, 41))
    f, _ = run(view, name="t.view")
    check(any("a sidecar alone has no recording to explain it" in x for x in f),
          "a standalone sidecar has no restore to follow")


def case_view_restore_history():
    for why, restore in (("load", True), ("retry", True), ("drop", False)):
        L, view = cold_clock_pair(why, restore=restore)
        f, _ = run(L)
        check(not f, "CONTROL: %s session history parses without faults" % why)
        f, _notes, report = run(L, view=view, report=True)
        check(not f and "angle_rule     unavailable" in report,
              "%s client restarts stay unavailable, not a clock conviction" % why)
        L, view = cold_clock_pair(why, resets=3, restore=restore)
        f, _ = run(L, view=view)
        check(any("goes backwards" in x for x in f),
              "%s restore + session is one boundary, not two reset permissions" % why)


def case_view_retry_history():
    L, view = retry_clock_pair()
    f, _ = run(L)
    check(not f, "CONTROL: two authoritative retry markers parse without faults")
    f, _notes, report = run(L, view=view, report=True)
    check(not f and "angle_rule     unavailable" in report,
          "two declared retries permit two client-local resets, never an angle OK")
    for retries, resets in ((0, 2), (1, 2), (2, 3)):
        L, view = retry_clock_pair(retries, resets)
        f, _ = run(L, view=view)
        check(any("goes backwards" in x for x in f),
              "%d retries cannot authorize %d client-local resets" % (retries, resets))
    L, view = retry_clock_pair()
    f, _ = run(view, name="t.view")
    check(any("goes backwards" in x for x in f),
          "a standalone sidecar has no authority for a second reset")
    for token in ("--1", "\u0662", "2.5", "nan", "1" * 129):
        bad = ["retry %s" % token if l.startswith("retry ") else l for l in L]
        f, _ = run(bad, view=view)
        check(any("goes backwards" in x for x in f),
              "invalid server marker %s cannot grant additional resets" % ascii(token[:20]))


def held_clock_pair(holds=((150, 73), (350, 137)), sessions=()):
    """Independent run-clock view; only raw server counters acquire held time."""
    base = head(build(sweep=128, packets=600, ver=10 if sessions else 9,
                      sessions=sessions), "flags", 1)
    view = view_for(base)
    out, n, frozen = [], 0, 0
    for line in base:
        f = line.split()
        if f[0] == "session":
            frozen = 0
        if f[0] == "begin":
            out.append("holdclock 1")
        if f[0] == "in":
            for at, gap in holds:
                if n == at:
                    frozen += gap
                    out.append("hold %d %d" % (int(f[2]) + frozen, frozen))
            f[2] = str(int(f[2]) + frozen)
            line = " ".join(f)
            n += 1
        elif f[0] in ("inend", "pause"):
            f[1] = str(int(f[1]) + frozen)
            line = " ".join(f)
        out.append(line)
    return out, view


def view_validation_cases():
    """Independent sidecar faults while the unchanged angle join still ACTS."""
    lines, good = held_clock_pair(holds=((0, 73),))
    yield "valid", lines, good, ""
    base = head(build(sweep=128, packets=600), "flags", 1)
    rotated = view_for(base, rot=5)
    yield "rotation", lines, rotated, "angular"
    yield "rotation-ghost", lines, rotated + ["ghost 2 10 0"] * 30, "ghost' state"
    end = int(next(line.split()[1] for line in lines if line.startswith("end ")))
    for label, reason in (("nonfinite", "finite number"), ("width", "columns"),
                          ("negative-tick", "never negative"), ("past-end", "recording ends"),
                          ("run-clock", "run clock goes backwards"),
                          ("local-resets", "cltime goes backwards"),
                          ("ghost", "ghost' state")):
        view = good[:]
        if label == "ghost":
            view.append("ghost 2 10 0")
        elif label == "local-resets":
            for i in range(4, len(view)):
                fields = view[i].split()
                fields[0] = "%.5f" % (float(fields[0]) - (100 if i >= 150 else 0)
                                      - (100 if i >= 350 else 0))
                view[i] = " ".join(fields)
        else:
            i = len(view) - 1 if label in ("past-end", "run-clock") else 4
            fields = view[i].split()
            if label == "nonfinite":
                fields[3] = "nan"
            elif label == "width":
                fields = fields[:-1]
            elif label == "negative-tick":
                fields[2] = "-1"
            elif label == "past-end":
                fields[2] = str(end + 1)
            elif label == "run-clock":
                fields[2] = "0"
            view[i] = " ".join(fields)
        yield label, lines, view, reason


def case_angle_hold_clock():
    L, view = held_clock_pair()
    f, n, report = run(L, view=view, report=True)
    check(not f, "two held intervals join the independent run-clock sidecar")
    check("angle_rule     tight" in report,
          "held-clock correction retains an acting one-frame comparison")
    if f:
        print("        %s" % f)
    missing = [l for l in L if not l.startswith("hold ")]
    f, _ = run(missing, view=view)
    check(any("sidecar" in x for x in f),
          "removing clock edges reproduces the mismatch, not a blanket exemption")
    base = head(build(sweep=128, packets=600), "flags", 1)
    for lo, what in ((0.0, "whole"), (0.65, "post-hold")):
        f, _ = run(L, view=view_for(base, rot=5, lo=lo))
        check(any("sidecar" in x or "does not describe" in x for x in f),
              "%s sidecar rotation still faults with honest server clock edges" % what)
    injected = view[:4] + ["hold 999999 999999"] + view[4:]
    f, _, report = run(L, view=injected, report=True)
    check(any("3 columns, expected 6" in x for x in f),
          "a sidecar hold is a format fault even with an otherwise matching clock")
    check("angle_rule     tight" in report,
          "rejecting a sidecar hold does not suppress the remaining angle comparison")
    f, _ = run(missing, view=injected)
    check(any("sidecar" in x for x in f),
          "a sidecar-supplied edge cannot repair the authoritative clock")


def case_angle_hold_legacy():
    L, view = held_clock_pair()
    legacy = [l for l in L if not l.startswith(("hold ", "holdclock "))]
    for unclosed in (False, True):
        part = [l for l in legacy if not l.startswith(("end ", "inend "))] if unclosed else legacy
        if unclosed:
            part = head(part, "flags", 0)  # a prefix's placeholder, NOT a clean verdict
        f, n = run(part, name="run.rec" if unclosed else "t.rec", view=view)
        check(not f and any("legacy hold clock not stated" in x for x in n),
              "legacy %s clock is explicitly unavailable, never an angle conviction"
              % ("prefix" if unclosed else "practice"))
    ranked = build(sweep=128, packets=600)
    f, _ = run(ranked, view=view_for(ranked, rot=5))
    check(any("sidecar" in x or "does not describe" in x for x in f),
          "legacy closed ranked no-hold records retain their existing comparison")
    future = head(L[:], "holdclock", 2)
    f, n = run(future, view=view)
    check(not f and any("unsupported hold clock" in x for x in n),
          "an unknown future clock cannot claim an angle OK or a conviction")


def case_angle_hold_origins():
    L, _ = held_clock_pair(holds=((150, 73), (161, 37)),
                           sessions=((160, 10, "retry"),))
    f, _ = run(L)
    check(not f, "a session resets cumulative exclusion and its prior-origin floor")
    if f:
        print("        %s" % f)
    L = build(sweep=128, packets=600)
    R = L[:]
    R.insert(next(i for i, l in enumerate(R) if l.startswith("in ")),
             "resume 001 0")
    f, n, report = run(R, view=view_for(L, rot=90), report=True)
    check(not f and "angle_rule     unavailable" in report,
          "an unknown restored origin cannot produce even a loose-rule conviction")
    bad = view_for(L)
    bad[4] = "10.01 1 nan 0 0 0"
    f, _ = run(R, view=bad)
    check(any("not a number" in x or "NaN" in x or "finite" in x for x in f),
          "clock abstention does not suppress independent sidecar format faults")


def case_angle_initial_origin():
    L, view = held_clock_pair(holds=((0, 73),))
    faults, _, report = run(L, view=view, report=True)
    check(not faults and "angle_rule     tight" in report,
          "a first hold projecting exactly to the initial origin still ACTS")
    ix = next(i for i, line in enumerate(L) if line.startswith("hold "))
    fields = L[ix].split()
    fields[2] = str(int(fields[2]) + 1)
    bad = L[:]
    bad[ix] = " ".join(fields)
    faults, _, report = run(bad, view=view, report=True)
    check(any("initial timer origin" in x for x in faults),
          "a first exclusion cannot consume ticks before the initial origin")
    check("angle_rule     unavailable" in report,
          "an impossible first exclusion cannot judge either angular rule")
    bad = L[:]
    bad[ix] = "hold %d 0" % (HORIZON - 1)
    faults, _, report = run(bad, view=view, report=True)
    check(any("trace's own horizon" in x for x in faults),
          "a hold cannot precede the recording's raw trace horizon")
    check("angle_rule     unavailable" in report,
          "an impossible raw hold horizon also withholds both angle rules")
    base = head(build(sweep=128, packets=600), "flags", 1)
    faults, _ = run(L, view=view_for(base, rot=5))
    check(any("sidecar" in x for x in faults),
          "trusted initial clock accounting still detects a rotated sidecar")


def case_closing_carry_exact_sign():
    """Underflow is not signed zero; exponent magnitude cannot erase sign."""
    for ver in (9, 10):
        base = build(ver=ver, sweep=128, packets=600)
        for value, negative in (("-1e-999", True), ("-0e-999", False),
                                ("-1e-323", True), ("1e-999", False),
                                ("-1e-999999999999999999999999999", True),
                                ("-0e-999999999999999999999999999", False)):
            faults, _ = run(edit(base, "inend", 2, value))
            check((len(faults) == 1 and "inend carry" in faults[0]) if negative
                  else not faults,
                  "v%d closing carry %s keeps exact sign and genuine zero" % (ver, value))
    base = build(ver=8, sweep=128, packets=600)
    for value, negative in (("-0." + "0" * 400 + "1", True),
                            ("-0." + "0" * 400, False),
                            ("0." + "0" * 400 + "1", False)):
        faults, _ = run(edit(base, "inend", 2, value))
        check((len(faults) == 1 and "inend carry" in faults[0]) if negative
              else not faults,
              "v8 decimal closing carry preserves exact nonzero sign=%s" % negative)


def case_closing_carry_nonnegative():
    """The native mover clamps its remainder; this is not a timer equality."""
    for ver in (8, 9, 10):
        base = build(ver=ver, sweep=128, packets=600)
        for value in ("0", "-0", "0.003", "0.000000001"):
            faults, _ = run(edit(base, "inend", 2, value))
            check(not faults, "v%d closing carry %s remains legal" % (ver, value))
        for value in ("-0.001", "-1", "-0.000000001"):
            faults, _ = run(edit(base, "inend", 2, value))
            check(len(faults) == 1 and "inend carry" in faults[0]
                  and "negative" in faults[0],
                  "v%d rejects only the negative closing carry %s" % (ver, value))
    old = build(ver=7, sweep=128, packets=600)
    end = int(next(l.split()[2] for l in reversed(old) if l.startswith("in "))) + 1
    faults, _ = run(insert_before(old, "end", "inend %d -0.001" % end))
    check(not faults, "pre-v8 closing record has no new carry assertion")
    for label, pair in (("warm retries", retry_clock_pair()),
                        ("cold loads", cold_clock_pair("load"))):
        lines, view = pair
        lower = edit(lines, "inend", 2, "-0.001")
        faults, _notes, report = run(lower, view=view, report=True)
        check(len(faults) == 1 and "inend carry" in faults[0],
              "negative carry with two %s preserves source resets" % label)
        check("angle_rule     unavailable" in report,
              "negative carry with %s does not invent an angle judgement" % label)
        bad = view[:]
        f = bad[-1].split(); f[2] = "-1"; bad[-1] = " ".join(f)
        faults, _ = run(lower, view=bad)
        check(len(faults) == 2 and any("never negative" in x for x in faults)
              and any("inend carry" in x for x in faults),
              "negative carry with %s preserves only the independent view fault" % label)
        end = int(next(l.split()[1] for l in lines if l.startswith("inend ")))
        for kind in ("warp", "ride"):
            marker = ("warp %d %d %d tele 0 0 64 0 0 0 0"
                      % (PACKETS - 1, end + 1, PACKETS - 1) if kind == "warp"
                      else "ride %d %d arm 0 0 0" % (PACKETS - 1, end + 1))
            live = lines
            for row in STAGED + [marker]:
                live = insert_before(live, "inend", row)
            live = bump_end(live, "warps" if kind == "warp" else "rides")
            faults, _ = run(live, view=view)
            check(len(faults) == 1 and "'%s' observation" % kind in faults[0],
                  "existing %s closer fault with %s is an acting control" % (kind, label))
            lower = edit(live, "inend", 2, "-0.001")
            faults, _ = run(lower, view=view)
            check(len(faults) == 2 and any("inend carry" in x for x in faults)
                  and any("'%s' observation" % kind in x for x in faults),
                  "both independent closer faults with %s/%s preserve resets" % (kind, label))
            faults, _ = run(lower, view=bad)
            check(len(faults) == 3 and any("inend carry" in x for x in faults)
                  and any("'%s' observation" % kind in x for x in faults)
                  and any("never negative" in x for x in faults),
                  "both closer faults with %s/%s retain independent view fault" % (kind, label))


def case_imposition_closing_horizon():
    """A post-move warp / frozen carrier can outlive the final input row."""
    def with_marker(kind, mt, ver=9, **kw):
        if kind == "warp":
            kw["warps"] = ((PACKETS - 1, mt, "tele"),)
        else:
            kw["rides"] = ((PACKETS - 1, mt, "arm", 0, 0, 0),)
        return build(ver=ver, **kw)

    for ver in (8, 9, 10):
        end = int(next(l.split()[1] for l in build(ver=ver) if l.startswith("inend ")))
        for kind in ("warp", "ride"):
            tail = with_marker(kind, end, ver)
            ok_clean(tail, "v%d closing exactly on the final %s passes" % (ver, kind))
            ok_clean(edit(tail, "inend", 1, end + 1),
                     "v%d closing after the final %s passes" % (ver, kind))
            faults_with(edit(tail, "inend", 1, end - 1), "'%s' observation" % kind,
                        "v%d closing before the final %s faults specifically" % (ver, kind))

    end = int(next(l.split()[1] for l in build() if l.startswith("inend ")))
    # Warp touch order is not a sorted track. A later lower stamp cannot erase
    # the earlier observation, whether or not this writer emits that ordering.
    many = build(warps=((PACKETS - 1, end + 2, "tele"),
                       (PACKETS - 1, end + 1, "tele")))
    ok_clean(edit(many, "inend", 1, end + 2), "closing reaches the maximum warp, not just the last")
    faults_with(edit(many, "inend", 1, end + 1), "'warp' observation",
                "an earlier larger warp still bounds closing")

    for kind in ("warp", "ride"):
        tail = with_marker(kind, end + 1)
        part = [l for l in tail if not l.startswith(("inend ", "end "))]
        faults, _ = run(part, name="t.part")
        check(not faults, "a final %s in a live prefix needs no invented closer" % kind)
        late = with_marker(kind, end)
        marker = next(l for l in late if l.startswith(kind + " "))
        late.remove(marker)
        close = next(i for i, l in enumerate(late) if l.startswith("inend "))
        late.insert(close + 1, marker)
        ok_clean(late, "a %s row after the closer still permits equal raw counters" % kind)
        faults_with(edit(late, "inend", 1, end - 1), "'%s' observation" % kind,
                    "moving a %s row after the closer cannot erase its observation" % kind)
        for boundary in ("resume 3 40", "retry 40"):
            reset = insert_before(tail, "inend", boundary)
            ok_clean(reset, "a prior %s does not constrain closing across %s"
                     % (kind, boundary.split()[0]))

        reset = with_marker(kind, end, ver=10, sessions=((PACKETS - 2, 10, "retry"),))
        marker = next(l for l in reset if l.startswith(kind + " "))
        reset.remove(marker)
        pause_mt = int(next(l.split()[1] for l in reset if l.startswith("pause ")))
        f = marker.split()
        f[1:3] = [str(PACKETS - 2), str(pause_mt)]
        if kind == "warp":
            f[3] = str(PACKETS - 2)
        reset = insert_before(reset, "pause", " ".join(f))
        current = int(next(l.split()[1] for l in reset if l.startswith("inend ")))
        check(pause_mt > current, "the %s session control actually resets to a smaller counter" % kind)
        ok_clean(reset, "an old-session %s cannot bound the new session's closer" % kind)
        f[1:3] = [str(PACKETS - 1), str(current)]
        if kind == "warp":
            f[3] = str(PACKETS - 1)
        new = insert_before(reset, "inend", " ".join(f))
        new = bump_end(new, "warps" if kind == "warp" else "rides")
        ok_clean(new, "a current-session %s can equal its closer" % kind)
        faults_with(edit(new, "inend", 1, current - 1), "'%s' observation" % kind,
                    "the new session's own %s still bounds closing" % kind)

        # `inend` itself is not declared before v8. Do not invent a new
        # counter contract from records under a version that cannot state it.
        old = with_marker(kind, end + 1, ver=7)
        old = insert_before(old, "end", "inend %d 0.003" % end)
        ok_clean(old, "a v7 %s with an undeclared closer keeps legacy handling" % kind)
        malformed = edit(tail, kind, 2, "bad")
        faults, _ = run(malformed)
        check(any("pk/mt are not integers" in x for x in faults)
              and not any("observation" in x for x in faults),
              "a malformed %s is not promoted to a closing observation" % kind)

    unknown = build(warps=((PACKETS - 1, end, "newhandler"),))
    faults, notes = run(unknown)
    check(not faults and any("newhandler" in x for x in notes),
          "an unknown warp kind retains open vocabulary at a valid raw boundary")
    faults_with(edit(unknown, "inend", 1, end - 1), "'warp' observation",
                "an unknown warp handler still carries the known raw counter field")
    ok_clean(build(pms=((end + 1000, PACKETS - 1),)),
             "a pm packet ordinal is not a raw closing-horizon observation")


def case_imposition_abandon_horizon():
    """Kept frozen evidence closes at the freeze latch, not its later state."""
    for ver in (8, 9, 10):
        end = int(next(l.split()[1] for l in build(ver=ver) if l.startswith("inend ")))
        for kind in ("warp", "ride"):
            kw = ({"warps": ((PACKETS - 1, end + 1, "tele"),)} if kind == "warp"
                  else {"rides": ((PACKETS - 1, end + 1, "arm", 0, 0, 0),)})
            kept = head(staged(ver=ver, pre=["abandon %d" % PACKETS], **kw), "flags", 1)
            ok_clean(kept, "v%d frozen kept %s may exceed the latched closer" % (ver, kind))
            faults_with(drop_kinds(kept, ("abandon",)), "'%s' observation" % kind,
                        "v%d the same %s still faults at an ordinary live closer" % (ver, kind))
            if ver == 9:
                faults_with(edit(kept, kind, 2, "bad"), "pk/mt are not integers",
                            "kept evidence still validates %s fields" % kind)
                if kind == "warp":
                    faults_with(edit(kept, "abandon", 1, PACKETS - 1), "trailer says",
                                "the frozen exception does not hide an invalid abandon")

    for label, pair in (("warm retries", retry_clock_pair()),
                        ("cold loads", cold_clock_pair("load"))):
        lines, view = pair
        end = int(next(l.split()[1] for l in lines if l.startswith("inend ")))
        for kind in ("warp", "ride"):
            marker = ("warp %d %d %d tele 0 0 64 0 0 0 0"
                      % (PACKETS - 1, end + 1, PACKETS - 1) if kind == "warp"
                      else "ride %d %d arm 0 0 0" % (PACKETS - 1, end + 1))
            kept = lines[:]
            for rec in STAGED + [marker, "abandon %d" % PACKETS]:
                kept = insert_before(kept, "inend", rec)
            kept = bump_end(kept, "warps" if kind == "warp" else "rides")
            faults, _notes, report = run(kept, view=view, report=True)
            check(not faults and "angle_rule     unavailable" in report,
                  "frozen kept %s with two %s stays unavailable, not a false fault" % (kind, label))
            bad = view[:]
            f = bad[-1].split(); f[2] = "-1"; bad[-1] = " ".join(f)
            faults, _ = run(kept, view=bad)
            check(any("never negative" in x for x in faults),
                  "a frozen %s with %s preserves an independent sidecar fault" % (kind, label))


def case_imposition_restore_allowance():
    """An independent closer fault cannot revoke valid client clock resets."""
    for label, pair in (("warm retries", retry_clock_pair()),
                        ("cold loads", cold_clock_pair("load"))):
        lines, view = pair
        end = int(next(l.split()[1] for l in lines if l.startswith("inend ")))
        for kind in ("warp", "ride"):
            marker = ("warp %d %d %d tele 0 0 64 0 0 0 0"
                      % (PACKETS - 1, end + 1, PACKETS - 1) if kind == "warp"
                      else "ride %d %d arm 0 0 0" % (PACKETS - 1, end + 1))
            live = edit(lines, "inend", 1, end + 1)
            for rec in STAGED + [marker]:
                live = insert_before(live, "inend", rec)
            live = bump_end(live, "warps" if kind == "warp" else "rides")
            faults, _notes, report = run(live, view=view, report=True)
            check(not faults and "angle_rule     unavailable" in report,
                  "ordinary %s with two %s has a clean unavailable control" % (kind, label))
            lower = edit(live, "inend", 1, end)
            faults, _notes, report = run(lower, view=view, report=True)
            check(len(faults) == 1 and "'%s' observation" % kind in faults[0],
                  "ordinary %s closer fault preserves two %s without sidecar faults" % (kind, label))
            check("angle_rule     unavailable" in report,
                  "faulting %s closer with %s does not invent an angular judgement" % (kind, label))
            bad = view[:]
            f = bad[-1].split(); f[2] = "-1"; bad[-1] = " ".join(f)
            faults, _ = run(lower, view=bad)
            check(len(faults) == 2 and any("never negative" in x for x in faults)
                  and any("'%s' observation" % kind in x for x in faults),
                  "faulting %s closer with %s preserves only the independent view fault" % (kind, label))


def case_imposition_boundary_authority():
    end = int(next(l.split()[1] for l in build() if l.startswith("inend ")))
    for kind in ("warp", "ride"):
        kw = ({"warps": ((PACKETS - 1, end + 1, "tele"),)} if kind == "warp"
              else {"rides": ((PACKETS - 1, end + 1, "arm", 0, 0, 0),)})
        for ver in (8, 9):
            tail = build(ver=ver, **kw)
            for rec in ("session", "session 2 10 0.003 40"):
                faults_with(insert_before(tail, "inend", rec), "'%s' observation" % kind,
                            "v%d unknown %s cannot erase the %s bound" % (ver, rec, kind))
        for rec in ("resume bad 40", "resume 1000 40", "retry nan"):
            faults_with(insert_before(build(**kw), "inend", rec), "'%s' observation" % kind,
                        "invalid %s cannot erase the %s bound" % (rec, kind))
        for rec in ("session", "session 2 10 0.003 40"):
            faults_with(insert_before(build(ver=10, **kw), "inend", rec), "'%s' observation" % kind,
                        "a malformed/unpaired v10 %s cannot erase the %s bound" % (rec, kind))


def case_hold_closing_horizon():
    """A final thaw is a raw observation even without another input row."""
    base = insert_before(head(build(), "flags", 1), "begin", "holdclock 1")
    end = int(next(l.split()[1] for l in base if l.startswith("inend ")))
    for frozen in (0, 1):
        tail = insert_before(base, "inend", "hold %d %d" % (end, frozen))
        ok_clean(tail, "closing exactly on the final hold (%d frozen) passes" % frozen)
        ok_clean(edit(tail, "inend", 1, end + 1),
                 "closing after the final hold (%d frozen) passes" % frozen)
        bad = edit(tail, "inend", 1, end - 1)
        faults_with(bad, "last 'hold' horizon",
                    "closing before the final hold (%d frozen) faults specifically" % frozen)
        future = head(bad, "holdclock", 2)
        faults, _ = run(future)
        check(not faults, "an unsupported hold clock does not acquire v1 horizon semantics")
        part = [l for l in tail if not l.startswith(("inend ", "end "))]
        faults, _ = run(part, name="t.part")
        check(not faults, "a final hold in a live prefix needs no invented closing horizon")

    # The old raw counter is larger than the new session's closing horizon.
    reset, _ = held_clock_pair(holds=((150, 73),), sessions=((299, 10, "drop"),))
    reset = head(reset, "flags", 16385)
    end = int(next(l.split()[1] for l in reset if l.startswith("inend ")))
    old = int(next(l.split()[1] for l in reset if l.startswith("hold ")))
    check(old > end, "the reset control actually has an earlier-origin hold beyond this footer")
    ok_clean(reset, "an earlier-origin hold cannot bound the new session's footer")
    current = insert_before(reset, "inend", "hold %d 1" % end)
    ok_clean(current, "a final hold in the new session can equal its closing horizon")
    faults_with(edit(current, "inend", 1, end - 1), "last 'hold' horizon",
                "the current-origin final hold still bounds a reset session")


def case_angle_initial_restore():
    base = build(sweep=128, packets=600)
    for declared in (False, True):
        L = insert_before(base[:], "begin", "holdclock 1") if declared else base[:]
        L = head(L, "instart", "%d %d" % (HORIZON, HORIZON - 50))
        faults, _, report = run(L, view=view_for(base, rot=5), report=True)
        check(not faults and "angle_rule     unavailable" in report
              and "initial timer origin unavailable" in report,
              "%s initial restored origin cannot silently convict"
              % ("declared" if declared else "legacy"))
        bad = view_for(base)
        bad[4] = "10.01 1 nan 0 0 0"
        faults, _ = run(L, view=bad)
        check(any("not a number" in x or "NaN" in x or "finite" in x for x in faults),
              "initial-origin abstention preserves independent sidecar faults")


def case_integer_tokens():
    cases = []
    S = build(ver=10, sessions=((5, 10, "retry"),))
    for kind, positions in (("pause", (1, 3)), ("session", (1, 2, 4))):
        for pos in positions:
            cases.append((S, kind, pos))
    cases += [(build(), "instart", 1), (build(), "zonerule", 1),
              (build(), "inend", 1),
              (build(warps=((0, HORIZON, "tele"),)), "warp", 1),
              (build(rides=((0, HORIZON, "arm", 0, 0, 0),)), "ride", 1)]
    for L, kind, pos in cases:
        for token in ("--1", "\u00b2", "1" * 5000):
            bad = edit(L, kind, pos, token)
            faults, _ = run(bad)
            check(any(kind in x for x in faults),
                  "%s field %d rejects malformed integer %s without a reader crash"
                  % (kind, pos, ascii(token[:16])))


def case_angle_hold_restore_boundaries():
    # Frozen ticks belong to a timer origin, not to the whole file. Keep the
    # raw mover counter continuous but start a smaller total after each restore.
    for kind in ("resume", "retry"):
        lines, _ = held_clock_pair(holds=((150, 73), (350, 13)))
        out, n = [], 0
        for line in lines:
            fields = line.split()
            if fields[0] == "in":
                if n == 300:
                    out.append("resume slot 300" if kind == "resume" else "retry 300")
                n += 1
            elif fields[0] == "hold" and n > 300:
                fields[2] = "13"
                line = " ".join(fields)
            out.append(line)
        faults, _ = run(out)
        check(not faults, "%s resets frozen totals before the next hold" % kind)
        if faults:
            print("        got: %s" % faults)

    # No preceding input/hold in this session can lend its floor to this check.
    lines, _ = held_clock_pair(holds=(), sessions=((299, 2000, "drop"),))
    lines = head(lines, "flags", 16385)       # TF_CHEAT | TF_MULTISESSION
    session = next(i for i, line in enumerate(lines) if line.startswith("session "))
    first = next(i for i in range(session + 1, len(lines))
                 if lines[i].startswith("in "))
    lines.insert(first, "hold 2000 0")
    faults, _ = run(lines)
    check(not faults, "a first hold at the new session horizon is clean")
    if faults:
        print("        got: %s" % faults)
    lines[first] = "hold 1999 0"
    faults, _ = run(lines)
    check(any("'hold' is below the trace's own horizon" in f for f in faults),
          "a hold before the first session input still obeys that session's horizon")


def case_angle_hold_conversion():
    for token in ("--1", "\u00b2", "1" * 5000):
        L = build()
        ix = next(i for i, l in enumerate(L) if l.startswith("inend "))
        L.insert(ix, "hold %s 0" % token)
        f, _ = run(L)
        check(any("'hold'" in x for x in f),
              "noncanonical hold counter %r completes with a format fault" % token[:20])
    for mt in (-2147483648, 2147483648):
        L = insert_before(build(), "begin", "holdclock 1")
        ix = next(i for i, l in enumerate(L) if l.startswith("in "))
        f = L[ix].split()
        f[2] = str(mt)
        L[ix] = " ".join(f)
        if mt < 0:
            L.insert(ix, "hold 2147483647 %d" % (2147483647 - HORIZON))
        faults, _notes, report = run(L, view=view_for(build()), report=True)
        check(any("projected angle tick" in x for x in faults),
              "projected counter %s reports instead of overflowing the angle array" % mt)
        check("angle_rule     unavailable" in report,
              "an unrepresentable projection cannot produce an angle judgment")


def case_angle_hold_shape():
    L, view = held_clock_pair()
    for bad in ("hold x 3", "hold 1", "hold 100 -1", "hold 20 21",
                "hold 99999999999999999 3", "hold 10 0"):
        mutant = L[:]
        ix = next(i for i, l in enumerate(mutant) if l.startswith("hold "))
        mutant[ix] = bad
        f, _ = run(mutant, view=view)
        check(any("'hold'" in x for x in f), "invalid clock edge %r cannot remap angles" % bad)
    mutant = L[:]
    ix = [i for i, l in enumerate(mutant) if l.startswith("hold ")][1]
    f = mutant[ix].split()
    mutant[ix] = "hold %s 1" % f[1]
    faults_with(mutant, "counters go backwards", "cumulative exclusions cannot decrease")
    mutant = L[:]
    ix = next(i for i, l in enumerate(mutant) if l.startswith("hold "))
    f = mutant[ix].split()
    mutant[ix] = "hold %d %s" % (int(f[1]) + 50, f[2])
    faults_with(mutant, "below the preceding hold horizon", "a clock edge cannot cover earlier input")


def case_angle_splice():
    """A CONTIGUOUS BLOCK FROM SOMEWHERE ELSE, which the fraction rule alone
    misses: --tamper-view put a tenth of surf_kitsune 90 deg out and scored
    9.98%, under a 10% cut.  The run-length rule is what catches it."""
    L = build(sweep=128, packets=900)
    f, _ = run(L, view=view_for(L, rot=90.0, lo=0.3, hi=0.75))
    check(any("does not match its sidecar" in x or
              "does not describe this recording" in x for x in f),
          "a spliced stretch is caught")
    if not f:
        print("        NO FAULT")


def case_angle_no_sidecar_is_silent():
    """A .rec with no .view beside it must say nothing about angles at all."""
    L = build(sweep=128)
    f, n = run(L)
    check(not f and not any("angle" in x for x in n),
          "a recording with no sidecar draws no angle finding")


def v11_fixture(*, frozen=0, **kw):
    """Synthetic grammar-only declaration, not a native replay/hardware pass."""
    lines = build(**kw)
    lines[0] = "FTESURF-REC 11"
    close = next(i for i, l in enumerate(lines) if l.startswith("inend "))
    mt = int(lines[close].split()[1])
    lines.insert(close, "clockend counted %d 0 %d" % (HORIZON, frozen))
    ix = next(i for i, l in enumerate(lines) if l.startswith("end "))
    tail = lines[ix].split()
    tail[1] = str(mt - HORIZON - frozen)
    if len(tail) == 11:
        tail.append("0")                  # v9 builder had no session column
    tail.append("1")                      # exactly one closing declaration
    lines[ix] = " ".join(tail)
    return lines


def case_v11_clock():
    base = v11_fixture()
    ok_clean(base, "v11 counted declaration acts on a matched footer")
    faults_with(bump_end(base, "ticks"), "clockend predicts",
                "one changed rank tick contradicts declared clock state")
    faults_with(bump_end(base, "clocks"), "clockend count",
                "closing declaration count is independently bound")
    faults_with(drop_kinds(base, ("clockend",)), "exactly one",
                "dropping the required witness is not absence-as-zero")
    doubled = insert_before(base[:], "inend", "clockend counted %d 0 0" % HORIZON)
    faults_with(doubled, "exactly one", "duplicate clock witnesses have no authority")
    ok_clean(v11_fixture(frozen=10),
             "unthawed final exclusion needs no invented thaw hold (grammar only)")
    for value in ("-1e-99999", "1e-99999", "nan", "inf", "1e100"):
        faults_with(edit(base, "clockend", 3, value), "invalid clockend",
                    "impossible source tickcarry %s is rejected" % value)
    for value in ("0", "-0", "0.0", "-0e-99999"):
        ok_clean(edit(base, "clockend", 3, value),
                 "mathematical zero tickcarry %s stays valid" % value)
    # Large integer additions really round in QC float32, unlike Python ints.
    rounded = edit(base, "inend", 1, 16777216)
    rounded = edit(rounded, "clockend", 2, 0)
    rounded = edit(rounded, "clockend", 3, 1)
    rounded = edit(rounded, "end", 1, 16777216)
    ok_clean(rounded, "declared clock emulates float32 addition, not integer algebra")
    faults_with(bump_end(rounded, "ticks"), "clockend predicts",
                "integer-algebra neighbor does not pass the float32 model")
    faults_with(edit(base, "clockend", 2, 16777217), "invalid clockend",
                "an impossible float32 origin is not rounded into acceptance")
    faults_with(edit(base, "clockend", 1, "other"), "invalid clockend",
                "unknown closing-clock modes are not guessed")
    bad = base[:]
    ix = next(i for i, l in enumerate(bad) if l.startswith("clockend "))
    bad[ix] = "clockend counted"
    faults_with(bad, "invalid clockend", "missing native components report, not crash")
    for suffix in ("0", "1e0"):
        extra = base[:]
        ix = next(i for i, l in enumerate(extra) if l.startswith("end "))
        extra[ix] += " " + suffix
        faults, _ = run(extra)
        check(len(faults) == 1 and "clockend" in faults[0],
              "counted footer extra %s adds no false equation fault" % suffix)
        faults, _ = run(bump_end(extra, "inputs"))
        check(any("input records" in f for f in faults),
              "counted footer extra %s still validates old input count" % suffix)


def case_v11_closing_restore_authority():
    """Every closing-only failure stays separate from validated clock resets."""
    bad = "clockend counted bad 0 0"
    variants = (("word origin", bad, None, 1),
                ("exponent origin", "clockend counted 1e0 0 0", None, 1),
                ("exponent frozen", "clockend counted 0 0 0e0", None, 1),
                ("exponent kind", "clockend 1e0", None, 1),
                ("exponent extra", "clockend counted 0 0 0 1e0", None, 1),
                ("missing count", bad, "missing", 2),
                ("word count", bad, "bad", 2),
                ("exponent count", bad, "1e0", 2),
                ("wrong count", bad, "0", 2),
                ("extra token", bad, "1 0", 2),
                ("extra exponent token", bad, "1 1e0", 2))
    for label, pair in (("warm retries", retry_clock_pair()),
                        ("cold loads", cold_clock_pair("load"))):
        base, view = pair
        faults, _notes, report = run(base, view=view, report=True)
        check(not faults and "angle_rule     unavailable" in report,
              "%s control actually consumes both validated resets" % label)
        for name, closer, count, expected in variants:
            lines = base[:]
            lines[0] = "FTESURF-REC 11"
            lines = insert_before(lines, "inend", closer)
            ix = next(i for i, l in enumerate(lines) if l.startswith("end "))
            tail = lines[ix].split()
            if len(tail) == 11:
                tail.append("0")
            if count != "missing":
                tail.append("1" if count is None else count)
            lines[ix] = " ".join(tail)
            faults, _notes, report = run(lines, view=view, report=True)
            check(len(faults) == expected and all("clockend" in f for f in faults),
                  "%s preserves both %s without sidecar blame" % (name, label))
            check("angle_rule     unavailable" in report,
                  "%s grants no angular judgement for %s" % (name, label))
            badview = view[:]
            fields = badview[-1].split(); fields[2] = "-1"; badview[-1] = " ".join(fields)
            faults, _ = run(lines, view=badview)
            check(len(faults) == expected + 1 and any("never negative" in f for f in faults),
                  "%s preserves an independent VIEW fault for %s" % (name, label))
            if name in ("missing count", "extra token", "extra exponent token"):
                faults, _ = run(bump_end(lines, "inputs"), view=view)
                check(any("input records" in f for f in faults)
                      and any("goes backwards" in f for f in faults),
                      "%s does not hide old input-count damage for %s" % (name, label))
                tail = lines[ix].split(); tail[11] = str(int(tail[11]) + 1)
                wrong = lines[:]; wrong[ix] = " ".join(tail)
                faults, _ = run(wrong, view=view)
                check(any("sessions" in f for f in faults)
                      and any("goes backwards" in f for f in faults),
                      "%s does not hide old session-count damage for %s" % (name, label))


def case_v11_closing_spectate_authority():
    """A closing declaration cannot become an authoritative spectate boundary."""
    for label, pair in (("warm retries", retry_clock_pair()),
                        ("cold loads", cold_clock_pair("load"))):
        base, view = pair
        base = spectated(base)
        faults, _notes, report = run(base, view=view, report=True)
        check(not faults and "angle_rule     unavailable" in report,
              "%s spectate control consumes both validated resets" % label)
        for closer, expected in (("clockend sampled", 0),
                                 ("clockend counted bad 0 0", 1)):
            lines = base[:]
            lines[0] = "FTESURF-REC 11"
            lines = insert_before(lines, "spec", closer)
            ix = next(i for i, l in enumerate(lines) if l.startswith("end "))
            tail = lines[ix].split()
            if len(tail) == 11:
                tail.append("0")
            tail.append("1")
            lines[ix] = " ".join(tail)
            faults, _notes, report = run(lines, view=view, report=True)
            check(len(faults) == expected and all("clockend" in f for f in faults),
                  "%s before spectate does not reclassify %s history" % (closer, label))
            check("angle_rule     unavailable" in report,
                  "closing-only placement keeps %s angular judgement unavailable" % label)
            faults, _ = run(bump_end(lines, "inputs"), view=view)
            check(any("input records" in f for f in faults)
                  and any("goes backwards" in f for f in faults),
                  "closing placement still exposes independent count damage for %s" % label)


def case_v11_closing_session_seed_authority():
    """Closing declarations are transparent at initial and restored seed boundaries."""
    from reccheck import check_rec, check_view

    base, view = cold_clock_pair("load")
    base[0] = "FTESURF-REC 11"
    base = insert_before(base, "inend", "clockend sampled")
    ix = next(i for i, l in enumerate(base) if l.startswith("end "))
    tail = base[ix].split()
    if len(tail) == 11:
        tail.append("0")
    tail.append("1")
    base[ix] = " ".join(tail)
    control = check_rec("session.rec", data=("\n".join(base) + "\n").encode())
    check(not control.faults and control.view_reset_budget == 2,
          "session boundary control validates exactly two reset allowances")
    variants = (("relocated", ["clockend sampled"], False, 0),
                ("duplicate", ["clockend sampled"], True, 1),
                ("malformed relocated", ["clockend counted bad 0 0"], False, 1),
                ("malformed duplicate", ["clockend counted bad 0 0"], True, 1),
                ("consecutive", ["clockend sampled", "clockend counted bad 0 0"], True, 1))
    # -1 is the initial begin/seed boundary; the rest are restored sessions.
    for session in range(-1, sum(l.startswith("session ") for l in base)):
        for name, closers, keep_terminal, expected in variants:
            lines = [l for l in base if keep_terminal or not l.startswith("clockend ")]
            sl = (lines.index("begin") if session < 0 else
                  [i for i, l in enumerate(lines) if l.startswith("session ")][session])
            lines[sl + 1:sl + 1] = closers
            ix = next(i for i, l in enumerate(lines) if l.startswith("end "))
            tail = lines[ix].split()
            tail[-1] = str(len(closers) + int(keep_terminal))
            lines[ix] = " ".join(tail)
            rec = check_rec("session.rec", data=("\n".join(lines) + "\n").encode())
            check(rec.view_reset_budget == control.view_reset_budget,
                  "%s at session %d preserves exact reset budget" % (name, session))
            faults, _notes, report = run(lines, view=view, report=True)
            check(len(faults) == expected and all("clockend" in f for f in faults)
                  and "angle_rule     unavailable" in report,
                  "%s at session %d adds no VIEW blame or angular grant" % (name, session))
            badview = view[:]
            fields = badview[-1].split(); fields[2] = "-1"; badview[-1] = " ".join(fields)
            faults, _ = run(lines, view=badview)
            check(len(faults) == expected + 1 and any("never negative" in f for f in faults),
                  "%s at session %d preserves independent VIEW damage" % (name, session))
            faults, _ = run(bump_end(lines, "inputs"), view=view)
            check(any("input records" in f for f in faults)
                  and any("goes backwards" in f for f in faults),
                  "%s at session %d cannot hide legacy damage" % (name, session))
        intervening = base[:]
        sl = (intervening.index("begin") if session < 0 else
              [i for i, l in enumerate(intervening) if l.startswith("session ")][session])
        sample = next(l for l in base if l and l[0] in "-0123456789")
        intervening.insert(sl + 1, sample)
        faults, _ = run(intervening, view=view)
        placement = "not the first line" if session < 0 else "second 'seed'"
        check(any(placement in f for f in faults),
              "a real intervening sample still breaks session %d seed adjacency" % session)

    # Check every body boundary, not just the two adjacency sites already found.
    view_bytes = ("\n".join(view) + "\n").encode()
    for label, source in (("restores", base), ("spectate/restores", spectated(base))):
        baseline = check_rec("positions.rec", data=("\n".join(source) + "\n").encode())
        bv = check_view("positions.view", baseline, data=view_bytes)
        check(not baseline.faults and not bv.faults and baseline.view_reset_budget == 2,
              "%s all-position control actually validates two resets" % label)
        bare = [l for l in source if not l.startswith("clockend ")]
        for kind, original, closer, count, expected in (
                ("relocated", bare, "clockend sampled", 1, 0),
                ("malformed", bare, "clockend counted bad 0 0", 1, 1),
                ("duplicate", source, "clockend counted bad 0 0", 2, 1)):
            failures, acted = [], 0
            for pos in range(original.index("begin") + 1, len(original) + 1):
                lines = original[:]
                lines.insert(pos, closer)
                ix = next(i for i, l in enumerate(lines) if l.startswith("end "))
                tail = lines[ix].split(); tail[-1] = str(count); lines[ix] = " ".join(tail)
                rec = check_rec("positions.rec", data=("\n".join(lines) + "\n").encode())
                vr = check_view("positions.view", rec, data=view_bytes)
                acted += 1
                if (len(rec.faults) != expected or any("clockend" not in f for f in rec.faults)
                        or rec.view_reset_budget != baseline.view_reset_budget or vr.faults
                        or vr.info.get("angle_rule") != bv.info.get("angle_rule")):
                    failures.append((pos, rec.faults, vr.faults, rec.view_reset_budget))
            check(not failures and acted > 0,
                  "%s %s stays outside lifecycle authority at all %d body positions"
                  % (label, kind, acted))
            if failures:
                print("        first boundary failures=%s" % failures[:3])


def case_v11_fzin():
    base = v11_fixture(sweep=128, packets=300)
    excluded = edit(base, "in", 0, "fzin", which=10)
    faults, _notes, out = run(excluded, view=view_for(base), report=True)
    check(not faults, "excluded-clock input counts as a real input without a fake angle tick")
    check("angle_rule     unavailable" in out,
          "release-phase clock joins abstain explicitly pending a sound model")
    badview = view_for(base, nan_at=20)
    faults, _ = run(excluded, view=badview)
    check(bool(faults), "excluded phase does not hide independently malformed VIEW metadata")
    faults_with(bump_end(excluded, "inputs"), "'end' says",
                "fzin participates in the existing exact input count")
    old = edit(build(), "in", 0, "fzin", which=10)
    faults_with(old, "requires format 11", "old prefixes cannot silently claim new input semantics")


def v12_fixture(seconds=0.0, **kw):
    from reccheck import viewing_ticks, qc_float
    seconds = qc_float(seconds)
    lines = v11_fixture(**kw)
    lines[0] = "FTESURF-REC 12"
    lines.insert(lines.index("begin"), "viewclock 1")
    close = next(i for i, l in enumerate(lines) if l.startswith("clockend "))
    edges = []
    if seconds:
        edges = ["viewclock replay 1 0 0", "viewclock replay 0 %.9g %.9g" % (seconds, seconds)]
    lines[close:close] = edges
    close += len(edges)
    lines[close] = lines[close].replace("clockend counted", "clockend viewing") + " %.9g" % seconds
    ix = next(i for i, l in enumerate(lines) if l.startswith("end "))
    tail = lines[ix].split()
    tail[1] = str(int(tail[1]) + viewing_ticks(seconds, TICK))
    tail.append(str(len(edges)))
    lines[ix] = " ".join(tail)
    return lines


def v13_fixture(gap=None):
    from reccheck import viewing_ticks
    lines = v12_fixture(ver=10, sessions=[(15, 3, "drop")] if gap is not None else ())
    if gap is not None:
        lines = [l.replace("clockend viewing %d 0 0" % HORIZON,
                           "clockend viewing 3 16 0") for l in lines]
        ix = next(i for i, l in enumerate(lines) if l.startswith("end "))
        tail = lines[ix].split()
        mt = int(next(l for l in lines if l.startswith("inend ")).split()[1])
        tail[1] = str(mt - 3 + 16)
        lines[ix] = " ".join(tail)
    lines[0] = "FTESURF-REC 13"
    ix = next(i for i, l in enumerate(lines) if l.startswith("end "))
    tail = lines[ix].split()
    tail.append(str(int(gap is not None)))
    if gap is not None:
        tail[1] = str(int(tail[1]) + viewing_ticks(gap, TICK))
        close = next(i for i, l in enumerate(lines) if l.startswith("clockend "))
        lines[close] = lines[close].rsplit(" ", 1)[0] + " %.9g" % gap
        lines.insert(close, "parkclock %.9g %.9g" % (gap, gap))
        ix += 1
    lines[ix] = " ".join(tail)
    return lines


def case_sv_resume_parkclock():
    for gap in (None, 0, 5, 86401):
        ok_clean(v13_fixture(gap), "v13 explicit offline carry %s" % gap)
    for label, old, new, diagnostic in (
            ("negative", "parkclock 5 5", "parkclock -5 -5", "non-negative"),
            ("fractional", "parkclock 5 5", "parkclock 0.5 0.5", "integral"),
            ("nonfinite", "parkclock 5 5", "parkclock inf inf", "finite"),
            ("wrong carry", "parkclock 5 5", "parkclock 5 4", "shared carry"),
            ("duplicate session", "parkclock 5 5", "parkclock 5 5\nparkclock 1 6", "new matched session"),
            ("wrong version", "FTESURF-REC 13", "FTESURF-REC 12", "requires format 13")):
        lines = [l.replace(old, new) for l in v13_fixture(5)]
        faults_with(lines, diagnostic, "v13 refuses " + label)
    lines = v13_fixture(5)
    ix = next(i for i, l in enumerate(lines) if l.startswith("end "))
    lines[ix] = lines[ix].rsplit(" ", 1)[0] + " 0"
    faults_with(lines, "parkclock edge count", "v13 counts landed park edges")
    lines = v13_fixture()
    ix = next(i for i, l in enumerate(lines) if l.startswith("clockend "))
    lines.insert(ix, "parkclock 0 0")
    faults_with(lines, "new matched session", "v13 requires pause/session before park")


def case_sv_timer_viewclock():
    for seconds in (0.0, 5.0, 5.0049, 5.0051, 0.004999999888):
        ok_clean(v12_fixture(seconds), "explicit v12 cumulative viewing seconds %.4f closes" % seconds)
    base = v12_fixture(5.0)
    faults, notes = run(base, view=view_for(base, rot=90))
    check(not faults and any('held camera join not modelled' in n for n in notes),
          'v12 positive carry sidecar abstention survives epoch initialization')
    faults, _ = run(v12_fixture().copy() + ['viewclock replay 0 nan 0'])
    check(bool(faults), 'v12 malformed nonfinite wall is not silently ignored')
    mutations = [
        ("negative carry", "viewclock replay 0 5 5", "viewclock replay 0 5 -5"),
        ("wrong delta", "viewclock replay 0 5 5", "viewclock replay 0 5 4"),
        ("wrong owner", "viewclock replay 0 5 5", "viewclock spec 0 5 5"),
        ("wall backwards", "viewclock replay 0 5 5", "viewclock replay 0 -1 5"),
        ("nonfinite carry", "viewclock replay 0 5 5", "viewclock replay 0 5 nan"),
        ("no opener", "viewclock replay 1 0 0", ""),
        ("open at finish", "viewclock replay 0 5 5", ""),
        ("missing capability", "viewclock 1", ""),
        ("old header", "FTESURF-REC 12", "FTESURF-REC 11"),
    ]
    for name, a, b in mutations:
        faults, _ = run([l.replace(a, b) for l in base])
        check(bool(faults), "v12 refuses " + name)
    ix = next(i for i,l in enumerate(base) if l.startswith("end "))
    wrong = base[:]; t=wrong[ix].split();t[-1]="0";wrong[ix]=" ".join(t)
    faults_with(wrong, "edge count", "v12 exact viewing edge trailer")
    wrong = base[:]; t=wrong[ix].split();t[1]=str(int(t[1])-1);wrong[ix]=" ".join(t)
    faults_with(wrong, "clockend predicts", "v12 exact inclusive closing equation")
    repeated = v12_fixture(0)
    ix=next(i for i,l in enumerate(repeated) if l.startswith("clockend "))
    repeated[ix:ix]=["viewclock spec 1 0 0", "viewclock spec 0 0.004 0.004", "viewclock replay 1 0.004 0.004", "viewclock replay 0 0.008 0.008"]
    ix=next(i for i,l in enumerate(repeated) if l.startswith("clockend "))
    repeated[ix]=repeated[ix][:-1]+"0.008"
    ix=next(i for i,l in enumerate(repeated) if l.startswith("end "))
    t=repeated[ix].split();t[1]=str(int(t[1])+1);t[-1]="4";repeated[ix]=" ".join(t)
    ok_clean(repeated, "v12 rounds cumulative windows, not each tiny window")


def case_sv_timer_viewclock_review():
    from reccheck import qc_float
    for start, end in (("16384", "16384.0156"), ("16384.0156", "16384.0312")):
        lines = [l.replace("viewclock replay 1 0 0", "viewclock replay 1 %s 0" % start)
                 .replace("viewclock replay 0 0.015625 0.015625",
                          "viewclock replay 0 %s 0.015625" % end)
                 for l in v12_fixture(0.015625)]
        ok_clean(lines, "v12 float32 world endpoints round-trip at " + start)
        faults_with([l.replace("%s 0.015625" % end, "%s 0.015624" % end) for l in lines],
                    "closed carry", "v12 independently changed carry still faults")
    total = qc_float(qc_float(0.008) + qc_float(0.015625))
    lines = v12_fixture(total)
    ix = next(i for i, l in enumerate(lines) if l.startswith("viewclock replay 1"))
    lines[ix:ix+2] = ["viewclock replay 1 0 0", "viewclock replay 0 0.008 0.008",
                      "viewclock replay 1 16384 0.008",
                      "viewclock replay 0 16384.0156 %.9g" % total]
    t = lines[-1].split(); t[-1] = "4"; lines[-1] = " ".join(t)
    ok_clean(lines, "v12 subtracts endpoints before adding prior carry")
    for marker in ("resume 1 2", "retry 2"):
        lines = v12_fixture(2)
        ix = next(i for i,l in enumerate(lines) if l.startswith("viewclock replay 1"))
        lines[ix:ix+2] = ["viewclock replay 1 100 0", "viewclock replay 0 101 1", marker,
                          "viewclock replay 1 2 1", "viewclock replay 0 3 2"]
        t = lines[-1].split(); t[-1] = "4"; lines[-1] = " ".join(t)
        ok_clean(lines, "v12 validated restore starts new closed-owner wall epoch: " + marker)
        faults_with([l for l in lines if l != marker], "wall runs backwards",
                    "v12 no arbitrary backwards wall without restore")
        faults_with([l.replace(marker, "resume -1 2") for l in lines], "wall runs backwards",
                    "v12 malformed restore cannot authorize wall epoch")
    lines = v12_fixture(1)
    ix = next(i for i,l in enumerate(lines) if l.startswith("viewclock replay 0"))
    lines.insert(ix, "resume 1 2")
    faults_with(lines, "open across resume", "v12 restore cannot bridge an open owner")
    lines = v12_fixture(33554432)
    edges = [l for l in lines if l.startswith("viewclock replay ")]
    lines = [l for l in lines if l not in edges]
    ix = next(i for i,l in enumerate(lines) if l.startswith("in "))
    lines[ix:ix] = edges
    faults_with(lines, "projected angle tick", "v12 full angle projection is bounded, not OverflowError")


def case_sparse_practice_board():
    """Optional poses cannot disprove contact; they never certify physics."""
    b = head(build(), "flags", 1)
    b = edit(b, "sample", 9, 16, PAD + 10)
    b = edit(b, "sample", 14, .8, PAD + 10)
    b = edit(b, "sample", 16, .6, PAD + 10)
    b = after_row(b, 10, "board 0.1 1 0.8 0 0.6 0 0 0")
    ok_clean(b, "dense practice board has an observed contact pose (acting control)")

    dense = edit(edit(edit(b, "sample", 9, 0, PAD + 10),
                      "sample", 14, 0, PAD + 10), "sample", 16, 0, PAD + 10)
    faults_with(dense, "no sample has the ramp-contact bit",
                "complete practice poses still contradict a missing contact bit")
    other = [i for i, line in enumerate(dense) if line.startswith("0.1100 ")][0]
    unrelated = bump_end(dense[:other] + dense[other + 1:], "samples", -1)
    faults_with(unrelated, "no sample has the ramp-contact bit",
                "an unrelated packet omission cannot excuse an observed board packet")
    ix = [i for i, line in enumerate(b) if line.startswith("0.1000 ")][0]
    sparse = bump_end(b[:ix] + b[ix + 1:], "samples", -1)
    f, n = run(sparse)
    check(not f and any("unobserved in sparse poses" in x for x in n),
          "missing packet pose makes practice contact unobserved, not absent")
    check(any("not verified contact" in x for x in n),
          "structural acceptance explicitly does not certify native contact")
    faults_with(head(list(sparse), "flags", 0), "no sample has the ramp-contact bit",
                "the same sparse contradiction still faults a finished ranked file")
    faults_with(head(list(sparse), "pmpin", None), "no sample has the ramp-contact bit",
                "sparse poses without a native pin never acquire the exception")
    faults_with(edit(sparse, "board", 3, 2), "normal has length",
                "unobserved pose never excuses a malformed board normal")
    for column in (6, 7, 8):
        faults_with(edit(sparse, "board", column, "bad"), "non-numeric",
                    "sparse board velocity column%d must be numeric" % column)
    for value in ("nan", "inf", "-inf"):
        for column in range(1, 9):
            faults_with(edit(sparse, "board", column, value), "non-finite",
                        "sparse board field%d rejects %s" % (column, value))
    faults_with(edit(sparse, "board", 1, -.01), "negative time",
                "sparse board timestamp cannot precede the run")
    for value in (-1, 1.5):
        faults_with(edit(sparse, "board", 2, value), "non-negative integer",
                    "sparse board counter %s cannot be a malformed integer" % value)
    multi = after_row(sparse, 11, "board 0.11 2 0.8 0 0.6 0 0 0")
    ok_clean(multi, "multiple shaped board records retain the structural unknown control")
    for which in (0, 1):
        for value in ("nan", "inf", "-inf"):
            faults_with(edit(multi, "board", 2, value, which=which), "non-finite",
                        "multi-board counter%d %s faults without crashing diagnostics" % (which, value))
    bad = after_row(sparse, 11, "board 0.11 0 0.8 0 0.6 0 0 0")
    faults_with(bad, "board counter", "unobserved pose never excuses a backwards board counter")
    prefix = head(drop_kinds(list(sparse), ("end", "inend")), "flags", 0)
    f, n = run(prefix)
    check(any("no 'end' record" in x for x in f)
          and any("unobserved in sparse poses" in x for x in n),
          "unfinished .rec stays faulted; provisional contact is only unobserved")
    no_trace = head(build(inputs=False), "flags", 1)
    no_trace = insert_before(no_trace, "end", "board 0.1 1 0.8 0 0.6 0 0 0")
    faults_with(no_trace, "no sample has the ramp-contact bit",
                "missing raw inputs never grant the sparse-pose exception")


def case_sparse_release_board():
    """v11 moving release grammar, not a native contact/physics pass."""
    for packet in (10, PACKETS - 1):
        b = head(v11_fixture(frozen=1), "flags", 1)
        b = after_row(b, packet, "board %.4f 1 0.8 0 0.6 0 0 0"
                      % ((packet - 1) * TICK))
        b = edit(b, "in", 0, "fzin", which=packet)
        b = edit(b, "sample", 9, 16, PAD + packet)
        b = edit(b, "sample", 14, .8, PAD + packet)
        b = edit(b, "sample", 16, .6, PAD + packet)
        ok_clean(b, "v11 moving-release observed-contact control packet%d" % packet)
        stamp = "%.4f " % (packet * TICK)
        ix = next(i for i, line in enumerate(b) if line.startswith(stamp))
        sparse = bump_end(b[:ix] + b[ix + 1:], "samples", -1)
        f, n = run(sparse)
        check(not f and any("unobserved in sparse poses" in x for x in n)
              and any("not verified contact" in x for x in n),
              "moving-release omitted board pose is unknown at packet%d (includes EOF)" % packet)
        faults_with(head(list(sparse), "flags", 0), "no sample has the ramp-contact bit",
                    "moving release does not exempt ranked contact contradiction")
        faults_with(edit(sparse, "board", 6, "bad"), "non-numeric",
                    "moving release does not excuse malformed board velocity")
        prefix = head(drop_kinds(list(sparse), ("end", "inend", "clockend")), "flags", 0)
        f, n = run(prefix)
        check(any("no 'end' record" in x for x in f)
              and any("unobserved in sparse poses" in x for x in n),
              "moving-release unfinished file remains faulted without certifying contact")


def case_sv_sample_fresh_cursor():
    """Static source contract, NOT a substitute for native execution."""
    p = os.path.join(HERE, "..", "src", "server", "sv_timer.qc")
    with open(p, encoding="utf-8") as fh:
        source = fh.read()
    line = source.split("void(entity e, float t, vector org", 1)[1].split("void(", 1)[0]
    check("if (e.rec_rec_samplet == -2)" in line,
          "QC source distinguishes fresh cursor from restored prefix")
    check("e.rec_rec_samplet = -2;" in source and "e.rec_rec_samplet = -1;" in source,
          "QC source initializes fresh and restored paths with distinct sentinels")


def case_bank_taint():
    bank, practice, segment, shadow = 8388608, 1, 128, 8
    for style in (0, segment, shadow, segment | shadow):
        flags = bank | practice | style
        f, _, report = run(head(build(), "flags", flags), report=True)
        check(not f and "practice" in report
              and re.search(r"\bbank_taint\s+declared\b", report),
              "bank-tainted style %d remains valid unranked practice" % style)
    faults_with(head(build(), "flags", bank), "bank taint without practice",
                "bank signal requires its practice envelope")
    for style in (segment, shadow):
        f, _, report = run(head(build(), "flags", practice | style), report=True)
        check(not f and "segmented" in report
              and re.search(r"\bbank_taint\s+not declared\b", report),
              "ordinary/legacy style %d is not retroactively bank-tainted" % style)
    for ancestry, label in ((256, "cheated"), (4194304 | 256, "TAS")):
        f, _, report = run(head(build(), "flags", bank | practice | ancestry), report=True)
        check(not f and label in report, "bank signal preserves " + label + " ancestry")


def case_tas_ancestry():
    tas, practice, cheat = 4194304, 1, 256
    f, _, report = run(head(build(), "flags", tas | practice | cheat), report=True)
    check(not f and "TAS" in report, "TAS practice envelope is accepted and labeled TAS")
    f, _, report = run(head(build(), "flags", tas | practice | cheat),
                       name="0000040_local-0123456789abcdef_tas.rec", report=True)
    check(not f and "TAS" in report, "a unique TAS-history leaf retains its assisted class")
    f, _ = run(build(), name="0000040_local-0123456789abcdef_tas.rec")
    check(any("named tas history" in x for x in f), "a TAS filename cannot promote an unassisted header")
    f, _ = run(head(build(), "flags", tas | practice | cheat), name="cheat.rec")
    check(not f, "legacy TAS cheat.rec remains valid without renaming historical evidence")
    for flags in (tas, tas | practice, tas | cheat, tas | 128):
        faults_with(head(build(), "flags", flags), "TAS without practice/cheat",
                    "TAS flags %d cannot omit the practice/cheat envelope" % flags)
    ok_clean(build(), "unassisted control remains structurally valid")



TF_HELPED = 1048576


def case_takeover():
    """P1567: `takeover <ticks> <name>` after the `resume` where a shared save passed the run on;
    the finish's flags carry TF_HELPED. Notes, not faults, when the two disagree."""
    def handed(lines, rec="takeover 16 Bob Smith"):
        lines = after_row(lines, 10, "resume 1 16")
        ix = lines.index("resume 1 16")
        return lines[:ix + 1] + [rec] + lines[ix + 1:]
    helped = lambda lines: head(lines, "flags", str(TF_HELPED))
    f, n, out = run(helped(handed(build())), report=True)
    check(not [x for x in f + n if "takeover" in x or "with help" in x or "held" in x]
          and re.search(r"taken_over_by\s+Bob Smith", out) is not None,
          "a takeover after its resume, flags saying with help: reported, nothing else")
    if not re.search(r"taken_over_by\s+Bob Smith", out):
        print("        faults=%s notes=%s" % (f, n))
    _, n = run(handed(build()))
    check(any("does not say with help" in x for x in n), "a takeover with flags not saying with help is a note")
    _, n = run(helped(build()))
    check(any("no 'takeover'" in x for x in n), "flags saying with help with no takeover is a note")
    lines = after_row(helped(build()), 12, "takeover 16 Bob")
    _, n = run(lines)
    check(any("not directly after a 'resume'" in x for x in n), "a takeover not after a resume is a note")
    f, _ = run(helped(handed(build(), "takeover 16")))
    check(any("'takeover' takes <ticks> <name>" in x for x in f), "a takeover with no name is a fault")

def input_cadence_fixture(joins=(), *, zero=False, optional=False):
    """Public synthetic ordinary REC14 chronology; NOT native replay proof.

    Three received inputs per mover tick, with genuine positive-duration
    zero-tick intervals. Joins use outgoing PMS1 horizons, never pause's older
    pre-move horizon. No private map/run/input material is used here.
    """
    import reccheck as rc
    q = rc.qc_float
    rate = q(TICK)
    lines = build(ver=10, packets=30)
    lines[0] = "FTESURF-REC 14"
    lines = head(lines, "pmpin", "pmsrcver=17 physmode=1 ticrate=%.9g gravity=800" % rate)
    lines = head(lines, "flags", "129" if joins else "0")
    lines.insert(lines.index("begin"), "holdclock 1")
    lines.insert(lines.index("begin"), "viewclock 1")
    names = ("surfacefriction", "ducktime", "ducking", "ducked", "msec_carry",
             "oldbuttons", "stamina", "rampoff", "boardcount", "rampcontact",
             "srcladder", "ladnx", "ladny", "ladnz", "landticks", "wjtime", "wjx", "wjy")

    def seed(carry):
        return "seed 0 0 0 0 0 0 0 " + " ".join(
            "%s=%.9g" % (k, 1 if k == "surfacefriction" else carry if k == "msec_carry" else 0)
            for k in names)

    begin = lines.index("begin")
    prefix = lines[:begin + 1] + [seed(0)]
    padding = [s for s in lines[begin + 1:] if s.startswith("-")]
    sample = next(s for s in lines if s.startswith("0.0000 ")).split()
    # This chronology fixture's fresh seed and later PMS1 states are all zero.
    # Do not inherit build()'s unrelated z=64 bootstrap body.
    sample[1:7] = ["0.00"] * 6
    prefix += padding
    origin = q(q(HORIZON) * rate)
    base, counted = HORIZON, 0
    out = prefix
    retained = 0
    nposes = len(padding)
    sessions = 0
    for i in range(31):
        # Optional exact zero-duration input is followed by a real boundary.
        step = max(0, i - 1) if zero else i
        h = (base + step // 3 - counted, q((step % 3) * rate / 3))
        physical = q(q(q(h[0]) * rate) + h[1])
        elapsed = q(physical - origin)
        if not optional or i % 2 == 0:
            out.append(" ".join([format(elapsed, ".4f")] + sample[1:]))
            nposes += 1
        if i in joins:
            v = [0.0] * 58
            for j, value in {0: 1, 1: 17, 2: 1, 3: h[0], 4: rate, 5: 1,
                             16: -16, 17: -16, 18: -24, 19: 16, 20: 16, 21: 32,
                             31: -1, 36: 1, 40: h[1]}.items():
                v[j] = value
            saved_ticks = counted + h[0] - base
            out.append("savejoin %d PMS1 %s" % (retained, " ".join(format(x, ".17g") for x in v)))
            # The legacy pause restates the retained input, not PMS1.
            last = next(s.split() for s in reversed(out) if s.startswith("in "))
            out += ["pause %s %s %d load" % (last[2], last[3], saved_ticks),
                    "resume 1 %d" % saved_ticks]
            sessions += 1
            newbase = 0 if sessions == 1 else 80
            out += ["session %d %d %.9g %d" % (sessions + 1, newbase, h[1], saved_ticks), seed(h[1])]
            base, counted = newbase, saved_ticks
            h = (newbase, h[1])
            origin = q(q(q(q(h[0]) * rate) + h[1]) - elapsed)
        if i == 30:
            out += ["clockend viewing %d %d 0 0" % (base, counted),
                    "inend %d %.9g" % h]
        else:
            out.append("in %d %d %.9g 450 0 0 0.0000 0.0000 0.0000 0 0" % (i + 1, h[0], h[1]))
            retained += 1
    ticks = counted + h[0] - base
    out.append("end %d %d %d 0 %d 0 0 0 0 0 %d 1 0 0" %
               (ticks, nposes, len(padding), retained, sessions))
    return out


def case_input_cadence_startlag():
    import reccheck as rc
    b = input_cadence_fixture()
    at = next(i for i, s in enumerate(b) if s.startswith("0.0000 "))
    for k in (0, 4):
        metadata = "startlag %d %.4f -1" % (k, rc.qc_float(rc.qc_float(k) * rc.qc_float(TICK)))
        ok_clean(b[:at] + [metadata] + b[at:], "untimed startlag %d never changes consumed origin (not native proof)" % k)
    # P2291: a lobby reports a lag above <max> and leaves the run clean (flags 0 here); <max> is no reader policy.
    metadata = "startlag 9 %.4f 0.06" % rc.qc_float(rc.qc_float(9) * rc.qc_float(TICK))
    ok_clean(b[:at] + [metadata] + b[at:], "a clean run may carry a startlag above its stated maximum")
    metadata = "startlag 0 0.0000 0.06"
    good = b[:at] + [metadata] + b[at:]
    for tok in ("startlag 0 0.0000", "startlag -1 0.0000 0.06",
                "startlag 0 nan 0.06", "startlag 0 0.0000 nan",
                "startlag 1 0.0000 0.06", "startlag 0 0.00000 0.06"):
        faults_with(b[:at] + [tok] + b[at:], "ABOVE the tick rate", "bad startlag never waives density: " + tok)
    faults_with(after_row(b, 1, metadata), "startlag outside", "late startlag has no bootstrap authority")
    faults_with(good[:at] + [metadata] + good[at:], "startlag outside", "duplicate startlag refuses")
    faults_with(b[:at-1] + [metadata] + b[at-1:], "startlag outside", "startlag before final padding refuses")
    joined = input_cadence_fixture((10,))
    ix = next(i for i, s in enumerate(joined) if s.startswith("session ")) + 2
    faults_with(joined[:ix] + [metadata] + joined[ix:], "startlag outside", "restored startlag cannot reanchor origin")


def case_input_cadence():
    for joins in ((), (10,), (10, 20)):
        for optional in (False, True):
            b = input_cadence_fixture(joins, optional=optional)
            f, n = run(b)
            check(not f and any("cadence COMPLETE" in x for x in n),
                  "structural ordinary14 cadence joins=%s optional=%s (not NativePASS)" % (joins, optional))
            if f: print("        %s" % f)
    ok_clean(input_cadence_fixture(zero=True), "true zero-duration input owns its later same-time boundary")
    b = input_cadence_fixture()
    v18 = [row.replace("pmsrcver=17", "pmsrcver=18") for row in b]
    f, n = run(v18)
    check(not f and any("cadence COMPLETE" in x for x in n), "Source mover 18 uses the same input clock as 17")
    v19 = [row.replace("pmsrcver=18", "pmsrcver=19") for row in v18]
    f, n = run(v19)
    check(not f and any("cadence COMPLETE" in x for x in n), "Source mover 19 (P2150) uses the same input clock as 17")
    v20 = [row.replace("pmsrcver=19", "pmsrcver=20") for row in v19]
    f, n = run(v20)
    check(not f and any("cadence COMPLETE" in x for x in n), "Source mover 20 uses the same input clock as 17")
    v21 = [row.replace("pmsrcver=20", "pmsrcver=21") for row in v20]
    f, n = run(v21)
    check(not f and any("cadence COMPLETE" in x for x in n), "Source mover 21 uses the same input clock as 17")
    v22 = [row.replace("pmsrcver=21", "pmsrcver=22") for row in v21]
    f, n = run(v22)
    check(not f and any("cadence COMPLETE" in x for x in n), "Source mover 22 keeps 17's input clock")
    v23 = [row.replace("pmsrcver=22", "pmsrcver=23") for row in v22]
    f, n = run(v23)
    check(not f and any("cadence COMPLETE" in x for x in n), "Source mover 23 keeps 17's input clock")
    v24 = [row.replace("pmsrcver=23", "pmsrcver=24") for row in v23]
    f, n = run(v24)
    check(not f and any("cadence COMPLETE" in x for x in n), "Surf mover 24 keeps 17's input clock")
    v25 = [row.replace("pmsrcver=24", "pmsrcver=25") for row in v24]
    f, n = run(v25)
    check(not f and any("cadence COMPLETE" in x for x in n), "the new movement for bhop (25) keeps 17's input clock")
    v26 = [row.replace("pmsrcver=25", "pmsrcver=26") for row in v25]
    f, n = run(v26)
    check(not f and any("cadence COMPLETE" in x for x in n), "the new movement for Surf (26) keeps 17's input clock")
    v27 = [row.replace("pmsrcver=26", "pmsrcver=27") for row in v26]
    f, n = run(v27)
    check(not f and any("cadence COMPLETE" in x for x in n), "the new movement for ahop (27) keeps 17's input clock")
    for v, kind in ((28, "Trick maps"), (29, "HL2"), (30, "all other maps")):
        f, n = run([row.replace("pmsrcver=27", "pmsrcver=%d" % v) for row in v27])
        check(not f and any("cadence COMPLETE" in x for x in n), "the new movement for %s (%d) keeps 17's input clock" % (kind, v))
    def fine(rows, yaw):
        """P3088: the file of movement 31, its rows ending with the yaw the move went by."""
        return [row.replace("pmsrcver=27", "pmsrcver=31") + (" " + yaw if yaw and row.startswith("in ") else "") for row in rows]
    f, n = run(fine(v27, "0.00123"))
    check(not f and any("cadence COMPLETE" in x for x in n), "today's Surf (31), with its whole yaws, keeps 17's input clock")
    faults_with(fine(v27, ""), "'in' takes 12 fields", "a file of movement 31 needs the yaw at the end of each row")
    faults_with([row + (" 0" if row.startswith("in ") else "") for row in v27], "'in' takes 11 fields", "other movements have no such column")
    for yaw in ("0.0056", "-0.0056", "90", "nan", "x"):
        f, n = run(fine(v27, yaw))
        check(f, "a whole yaw of another step is a fault: %s" % yaw)
    beyond = [row.replace("pmsrcver=27", "pmsrcver=%d" % (int(re.search(r"^PMSRC_LAST = (\d+)", open(RECCHECK, encoding="utf-8").read(), re.M)[1]) + 1)) for row in v27]
    faults_with(beyond, "ABOVE the tick rate", "unknown future mover cannot use the cadence rule")
    # Native exact replay seeds directly and does not compare this pre-input
    # pose: every printed position/velocity component needs an explicit join.
    for col in range(1, 7):
        faults_with(edit(b, "sample", col, 1, which=PAD), "bootstrap body",
                    "fresh bootstrap component %d must restate seed" % col)
    import reccheck as rc
    physical = ("1.23456", "-2.34567", "3.45678", "4.56789", "-5.67891", "6.78912")
    rounded = b[:]
    si = next(i for i, s in enumerate(rounded) if s.startswith("seed "))
    pi = next(i for i, s in enumerate(rounded) if s.startswith("0.0000 "))
    fields = rounded[si].split()
    fields[1:7] = physical
    rounded[si] = " ".join(fields)
    fields = rounded[pi].split()
    fields[1:7] = [format(rc.qc_float(float(x)), ".2f") for x in physical]
    rounded[pi] = " ".join(fields)
    ok_clean(rounded, "bootstrap joins seed at writer two-decimal precision (not native proof)")
    finish_metadata = insert_before(insert_before(b, "inend", "plat 1"), "inend", "pad 1")
    ok_clean(finish_metadata, "non-clock plat/pad finish metadata preserves dense chronology")
    faults_with(edit(finish_metadata, "plat", 1, "nan"), "'plat' takes one integer",
                "malformed platform finish remains a fault, not an inert exemption")
    for col, val in ((0, "0.0001"), (0, "0.00500"), (0, "0.0049")):
        faults_with(edit(b, "sample", col, val, which=PAD + 1), "input cadence", "retimed/noncanonical pose refuses %s" % val)
    # Equal-time extra poses, even with truthful trailer counts, have no owner.
    ix = [i for i, s in enumerate(b) if s[:1].isdigit()][1]
    extra = b[:ix] + [b[ix]] + b[ix:]
    faults_with(bump_end(extra, "samples"), "multiple poses", "consecutive duplicate cannot hide in native sample selection")
    joined = input_cadence_fixture((10,))
    ix = next(i for i, s in enumerate(joined) if s.startswith("session ")) + 2
    join_at = next(i for i, s in enumerate(joined) if s.startswith("savejoin "))
    endpoint = joined[join_at - 1]
    assert endpoint[:1].isdigit()  # Actual outgoing endpoint, not a fitted time.
    bad = joined[:ix] + [endpoint] + joined[ix:]
    faults_with(bump_end(bad, "samples"), "no new owner", "P1 restored seed cannot mint a second outgoing pose owner")
    for kind, pos, value in (("in", 2, HORIZON + 20), ("in", 3, 0.014),
                              ("pmpin", 3, "ticrate=%.9g" % (TICK * 2)), ("clockend", 2, 0),
                              ("inend", 1, HORIZON + 100), ("clockend", 3, 1)):
        mutant = edit(b, kind, pos, value)
        if kind == "pmpin":
            before = next(s.split() for s in b if s.startswith("pmpin "))
            after = next(s.split() for s in mutant if s.startswith("pmpin "))
            assert before[pos] != after[pos] and before[:pos] + before[pos+1:] == after[:pos] + after[pos+1:]
        f, _ = run(mutant)
        check(bool(f), "cadence counter/carry/pin/final mutant refuses %s/%d" % (kind, pos))
    for kind, pos, value in (("savejoin", 1, 1), ("savejoin", 6, HORIZON + 20),
                              ("savejoin", 7, TICK * 2), ("savejoin", 43, 0.014),
                              ("pause", 3, 0), ("resume", 2, 0), ("session", 4, 0),
                              ("session", 3, 0), ("seed", 1, 1)):
        mutant = edit(joined, kind, pos, value, which=1 if kind == "seed" else 0)
        if kind == "savejoin" and pos == 7:
            before = next(s.split() for s in joined if s.startswith("savejoin "))
            after = next(s.split() for s in mutant if s.startswith("savejoin "))
            assert before[pos] != after[pos] and before[:pos] + before[pos+1:] == after[:pos] + after[pos+1:]
            assert float(after[43]) < float(after[7])  # Not a carry-domain falsifier.
        f, _ = run(mutant)
        check(bool(f), "cadence snapshot/phase/seed mutant refuses %s/%d" % (kind, pos))
    matching = bump_end(after_row(b, 1, "pm 2 1 physmode=1 pmsrcver=17 ticrate=%.9g" % TICK), "pms")
    bad = edit(matching, "pm", 5, "ticrate=%.9g" % (TICK * 2))
    before = next(s.split() for s in matching if s.startswith("pm "))
    after = next(s.split() for s in bad if s.startswith("pm "))
    assert before[5] != after[5] and before[:5] == after[:5]
    faults_with(bad, "pm ticrate", "every active pm divisor is fixed, not header alone")
    for kind in ("hold 0 0", "viewclock 1 1 0 0", "parkclock 0 0", "ghost 1 0", "spec 1", "fzin 1 631 0", "futureclock 1"):
        faults_with(after_row(b, 1, kind), "ABOVE the tick rate", "excluded/unknown clock context retains old density rule: " + kind)
    for key in ("pmpin", "instart", "movetickrate"):
        f, _ = run(head(b[:], key, None))
        check(bool(f), "missing bootstrap refuses " + key)
    for ver in (9, 11, 13, 15):
        old = b[:]
        old[0] = "FTESURF-REC %d" % ver
        f, n = run(old)
        check(bool(f) and not any("cadence COMPLETE" in s for s in n), "other version %d never gains ordinary14 cadence exemption" % ver)


# ---------------------------------------------------------------------------
# P1927: the attempt after a restore, judged on its own.
# ---------------------------------------------------------------------------
P1927_SEED = "seed 0 0 64 0 0 0 0 ducked=0 ducktime=0 msec_carry=0.003"


def segmented(shape="load", restores=(300,), ticks=900, abandon=60, jump=40, lag=0, land=0, hold=36,
              trimmed=False, rot=None, cmdseq=True, final_cs=None, gap=3, sweep=64, tail=(), cs_restart=None,
              abandoned_cmds=None, park_at=None, fresh_cs=True, holdclock="1", viewing=None, extra_fzin=False,
              late_cs=None):
    """P1927: a numbered recording the server cut back at each restore (SV_RecRewind), and its .view.  The run is
    ticks 0..ticks-1 at one move a tick; `restores` are the ticks the loaded saves were made at.  Before each, an
    abandoned attempt of `abandon` ticks: its rows are gone, its frames stay unless `trimmed` (a trimmed client keeps
    the old clock's frames up to the restore's tick); the commands count on, `jump` more sent over the load.
      load  -- a cold load (rig1872; live receipts): pause <mt> load, resume, session, seed
      warm  -- a warm save-lock load (live receipts): resume, a held row (fl 4), fzin, hold <mt> <frozen>, rows on
               the thawed clock (v11, holdclock 1, clockend counted)
      retry -- P1692 (v13): pause <mt> retry, retry, session on the restarted map's counter, parkclock <gap>
    Each restore is followed by `cseq` (SV_RecRestore re-anchors it): the next number, `final_cs` instead for the
    last (-1: an unnumbered command), or from `cs_restart` after a retry.  Frames: one a tick at the move's run tick
    minus `lag`, from `land` past each restore, turning `sweep` quanta a tick (64: under a turn over 900 ticks, so no
    angle recurs to name a false delay); `rot` {segment: deg} turns a segment's frames (0 the prefix, k the
    attempt after restore k, "abandoned" the abandoned attempts).  `park_at` parks the run (a Multi-Session drop)
    at that tick.  Review 1's abstentions: `fresh_cs` False writes no `cseq` after the last restore (`late_cs`: one
    at that tick instead, inside the attempt); `holdclock` states the warm shape's header key; `viewing` (retry
    shape) closes a replay-viewing window of that many seconds after the attempt's last move; `extra_fzin` (warm
    shape) ends the attempt with a release row no hold follows.  `abandoned_cmds` (k: first command) numbers the
    abandoned frames from there instead (a client still sending after its load request).  `tail` goes before
    `inend`.  -> (lines, view, fx): fx["targets"] {command: the exact yaw it sent} for journal_for, fx["cut"] the
    view index of the last attempt's first frame."""
    from reccheck import viewing_ticks
    rot = rot or {}
    ver = {"load": 10, "warm": 11, "retry": 13}[shape]
    G = viewing_ticks(gap, TICK) if shape == "retry" else 0
    L = ["FTESURF-REC %d" % ver, "map bhop_eazy", "track 0", "startseg 0", "leg 0", "tickrate %g" % TICK,
         "movetickrate %g" % TICK, "clock counted", "owner Nobody", "runid 20260914-000000-0", "mapcrc 676de275",
         "zonesrc online", "zonecrc c50cfd70", "zonerule 1 1 0", "instart %d %d" % (HORIZON, HORIZON), "flags 0",
         "pmpin " + PIN] + {"warm": ["holdclock " + holdclock], "retry": ["viewclock 1"]}.get(shape, []) + \
        (["cmdseq 1"] if cmdseq else []) + ["begin", P1927_SEED]
    sample = lambda t: "%.4f 0.00 0.00 64.00 0.00 0.00 0.00 0.0 90.0 0 0 0 0 0 0.0000 0.0000 0.0000" % t
    L += [sample(-(PAD - i) * TICK) for i in range(PAD)]
    yaw = lambda r: ((90.0 + r * sweep * QUANTUM + 180.0) % 360.0) - 180.0   # both files print -180..180
    V = ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"]
    fx = {"targets": {}, "cut": None}
    clt = [10.0]

    def frame(cmd, label, y, seg):
        y = ((y + rot.get(seg, 0.0) + 180.0) % 360.0) - 180.0
        V.append("%.4f %d %d 0.00 %.2f 0" % (clt[0], cmd, max(0, label), y))
        clt[0] += TICK

    def row(kind, pk, mt, y, fl=0):
        return "%s %d %d %.9g 0 0 0 0.0000 %.4f 0.0000 0 %d" % (kind, pk, mt, carry, y, fl)

    pk, mt, cmd, n_in, n_sess, seg, frozen, carry = 0, HORIZON, 1000, 0, 0, 0, 0, 0.003
    start, floor, off = (HORIZON, 0), 0, 0      # clockend's origin; the attempt's first framed tick; run tick - r
    if cmdseq:
        L.append("cseq %d" % cmd)
    marks, r = list(restores), 0
    while r < ticks:
        if park_at is not None and r == park_at:     # a Multi-Session park inside the attempt
            n_sess += 1
            L += ["pause %d %.9g %d drop" % (mt, carry, r + off),
                  "session %d %d %.9g %d" % (n_sess + 1, 5, carry, r + off), P1927_SEED]
            L[L.index("flags 0")] = "flags 16384"
            mt = 5
        restored = False
        while marks and r == marks[0]:
            restored = True
            t = marks.pop(0)
            seg += 1
            a0 = (abandoned_cmds or {}).get(seg, cmd)
            for a in range(abandon):        # the abandoned attempt: its frames only
                if not trimmed or t + a - lag <= t:
                    frame(a0 + a, t + off + a - lag, 37.0 + 0.5 * a, "abandoned")
            cmd += abandon + jump
            pk += abandon
            if shape == "load":
                n_sess += 1
                L += ["pause %d %.9g %d load" % (mt - 1, carry, t + off), "resume 1 %d" % (t + off),
                      "session %d %d %.9g %d" % (n_sess + 1, mt + abandon + 37, carry, t + off), P1927_SEED]
                mt += abandon + 37
            elif shape == "retry":
                n_sess += 1
                L += ["pause %d %.9g %d retry" % (mt - 1, carry, t + off), "retry %d" % (t + off),
                      "session %d %d %.9g %d" % (n_sess + 1, 3, carry, t + off), P1927_SEED,
                      "parkclock %.9g %.9g" % (gap, gap * n_sess)]
                mt, off = 3, off + G
                cmd = cs_restart if cs_restart is not None else cmd
            else:
                L.append("resume 1 %d" % (t + off))
                mt += abandon
            floor = t + off + land
            if cmdseq and (marks or fresh_cs):
                L.append("cseq %d" % (final_cs if (not marks and final_cs is not None) else cmd))
            start = (mt, t + off - (off if shape == "retry" else 0))
            if not marks:
                fx["cut"] = len(V)
        if restored:
            if shape == "warm":
                # the save-lock hold: one held row at the restore's tick, the hold's commands write none, the release
                # moves before the thaw (fzin), and the clock runs on with the frozen ticks taken off
                L.append(row("in", pk, mt, yaw(r), 4))
                fx["targets"][cmd] = yaw(r)
                if r - lag >= floor:
                    frame(cmd, r - lag, yaw(r), seg)
                if cmdseq:
                    L.append("cseq %d" % (cmd + hold))
                L += [row("fzin", pk + hold, mt + hold, yaw(r)), "hold %d %d" % (mt + hold + 1, hold)]
                n_in, frozen = n_in + 2, hold
                cmd, pk, mt, r = cmd + hold + 1, pk + hold + 1, mt + hold + 1, r + 1
                continue
        if late_cs is not None and r == late_cs:
            L.append("cseq %d" % cmd)
        L += [row("in", pk, mt, yaw(r)), sample((r + off) * TICK)]
        fx["targets"][cmd] = yaw(r)
        n_in += 1
        if seg == 0 or r + off - lag >= floor:
            frame(cmd, r + off - lag, yaw(r), seg)
        pk, mt, cmd, r = pk + 1, mt + 1, cmd + 1, r + 1
    L += list(tail)
    if extra_fzin:
        L.append(row("fzin", pk, mt, yaw(r - 1)))
        n_in += 1
    total = gap * n_sess
    if viewing:
        L += ["viewclock replay 1 100 %.9g" % total, "viewclock replay 0 %.9g %.9g" % (100 + viewing, total + viewing)]
        off, total = viewing_ticks(total + viewing, TICK), total + viewing
    if shape == "warm":
        L.append("clockend counted %d %d %d" % (start[0], start[1], frozen))
    elif shape == "retry":
        L.append("clockend viewing %d %d 0 %.9g" % (start[0], start[1], total))
    L.append("inend %d %.9g" % (mt, carry))
    trail = [ticks + off, sum(1 for l in L if l[:1].isdigit() or l[:1] == "-"), PAD, 0, n_in, 0, 0, 0, 0, 0, n_sess]
    trail += [1] * (ver >= 11) + [2 * bool(viewing)] * (ver >= 12) + [n_sess] * (ver >= 13)
    L.append("end " + " ".join(str(x) for x in trail))
    if fx["cut"] is None:
        fx["cut"] = len(V)
    return L, V, fx


def turned(view, cut, deg, upto=None):
    """The view's frames from index `cut` (to `upto`) turned by `deg`: a lie drawn into that stretch."""
    out = list(view)
    for i in range(cut, len(view) if upto is None else upto):
        p = out[i].split()
        p[4] = "%.2f" % ((((float(p[4]) + deg) + 180.0) % 360.0) - 180.0)
        out[i] = " ".join(p)
    return out


def p1927_lie(lines, view, cmds, dq):
    """P1872's drawn lie in a segmented() pair: the moves of commands `cmds` sent dq quanta off (as the recorder
    writes it), and after each one's frame a second frame of that command and tick drawn at the lie.  Every rule
    that holds the .view to the .rec passes it; only the journal can tell.  -> (lines, view)"""
    out, nxt = [], 0
    for l in lines:
        p = l.split(" ")
        if p[0] == "cseq":
            nxt = max(int(p[1]), 0)
        elif p[0] in ("in", "fzin"):
            if p[0] == "in" and nxt in cmds:
                p[8] = "%.4f" % ((round(float(p[8]) / QUANTUM) + dq) * QUANTUM)
                l = " ".join(p)
            nxt = nxt + 1 if nxt else 0
        out.append(l)
    drawn = list(view[:4])
    for ln in view[4:]:
        drawn.append(ln)
        p = ln.split()
        if int(p[1]) in cmds:
            p[0] = "%.4f" % (float(p[0]) + 0.0001)
            p[4] = "%.2f" % ((((float(p[4]) + dq * QUANTUM) + 180.0) % 360.0) - 180.0)
            drawn.append(" ".join(p))
    return out, drawn


def case_final_attempt():
    """P1927: the attempt after a declared restore is judged on its own, re-anchored at the restore's tick, in the
    three shapes the server writes.  What precedes it is this run's own prefix (SV_RecRewind cut the abandoned rows);
    P1927b joins it on its own too, so a lie on either side convicts and the abandoned attempt is never joined."""
    for shape in ("load", "warm", "retry"):
        L, V, fx = segmented(shape)
        f, _n = run(L)
        check(not f, "CONTROL %s: the restored recording parses without faults" % shape)
        if f:
            print("        %s" % f)
        verdict, info, faults, notes = anchor_run(L, V)
        check(verdict == "BLIND" and not faults and info.get("angle_rule") == "tight"
              and "judged alone" in info.get("angle_final", "")
              and "earlier pieces: 1 judged tight" in info.get("angle_final", ""),
              "%s: the attempt after the restore and the moves before it are each judged (P1927b)" % shape)
        if faults or info.get("angle_rule") != "tight":
            print("        %s %s %s" % (faults, info.get("angle_rule"), [n for n in notes if "P1927" in n]))
        for deg, rule in ((0.5, "the sidecar is not this recording's"), (20.0, "does not show what this recording sent")):
            verdict, info, faults, _n = anchor_run(L, turned(V, fx["cut"], deg))
            check(verdict == "FAULT" and any(rule in x for x in faults),
                  "%s: the attempt drawn %g deg off faults (%s)" % (shape, deg, rule))
            if verdict != "FAULT" or not any(rule in x for x in faults):
                print("        %s %s" % (faults, info.get("angle_solo")))
        L2, V2, _fx = segmented(shape, rot={"abandoned": 40.0})
        verdict, info, faults, _n = anchor_run(L2, V2)
        check(verdict == "BLIND" and not faults and info.get("angle_rule") == "tight",
              "%s: the abandoned attempt's frames, drawn 40 deg off, are never joined" % shape)
        for deg in (0.5, 20.0):
            L3, V3, _fx = segmented(shape, rot={0: deg})
            verdict, info, faults, _n = anchor_run(L3, V3)
            check(verdict == "FAULT" and faults and all(": before the restore at tick 300: " in x for x in faults)
                  and info.get("angle_rule") == "partial",
                  "%s: the moves before the restore drawn %g deg off fault, named by where they are (P1927b)"
                  % (shape, deg))
            if verdict != "FAULT":
                print("        %s %s" % (faults, info.get("angle_final")))


def case_final_attempt_restores():
    """P1927: several restores (the last one's attempt is judged), the same save loaded again at one tick, and a
    retry's command count restarting: the attempt's frames are the tail whose numbers run on from its first."""
    L, V, fx = segmented(restores=(250, 600))
    verdict, info, faults, _n = anchor_run(L, V)
    check(verdict == "BLIND" and not faults and "restore at tick 600" in info.get("angle_final", ""),
          "two loads: the attempt after the second is judged")
    verdict, _i, faults, _n = anchor_run(L, turned(V, fx["cut"], 0.5))
    check(verdict == "FAULT", "two loads: a lie after the second faults")
    for seg, where in ((0, "before the restore at tick 250"), (1, "between the restores at ticks 250 and 600")):
        L2, V2, _fx = segmented(restores=(250, 600), rot={seg: 0.5})
        verdict, _i, faults, _n = anchor_run(L2, V2)
        check(verdict == "FAULT" and faults and all(": " + where + ": " in x for x in faults),
              "two loads: a lie %s faults (P1927b)" % where)
    for shape in ("load", "warm"):
        L, V, fx = segmented(shape, restores=(300, 300))
        verdict, info, faults, notes = anchor_run(L, V)
        check(verdict == "BLIND" and not faults and info.get("angle_rule") == "tight"
              and dropped(notes) == [(300, 120)],
              "%s: one save loaded twice at one tick, both abandoned attempts dropped, the last judged" % shape)
        verdict, _i, faults, _n = anchor_run(L, turned(V, fx["cut"], 0.5))
        check(verdict == "FAULT", "%s: ...and a lie after the second load faults" % shape)
    for kw, what in (({"cs_restart": 5}, "a retry restarting the command count"),
                     ({"restores": (250, 600)}, "two retries, each charged its time away")):
        L, V, fx = segmented("retry", **kw)
        verdict, info, faults, _n = anchor_run(L, V)
        check(verdict == "BLIND" and not faults and info.get("angle_rule") == "tight", "%s: judged" % what)
        if faults or info.get("angle_rule") != "tight":
            print("        %s %s" % (faults, info.get("angle_final")))
        verdict, _i, faults, _n = anchor_run(L, turned(V, fx["cut"], 0.5))
        check(verdict == "FAULT", "%s: a lie after it faults" % what)


def case_final_attempt_frames():
    """P1927: which frames are the attempt's.  A trimmed client (the live shape: the old clock's frames kept below the
    restore's tick and on it, on earlier commands) 21 ticks behind; a landing P1922 accepts at +7 and one it refuses
    at +8; and an abandoned attempt that never passed the landing, drawn on the attempt's own command numbers (a
    client still sending after its load request), which no step marks: frames up to VIEW_RESTORE_LAND past the
    restore are not joined there."""
    for shape in ("load", "warm"):
        L, V, fx = segmented(shape, trimmed=True, lag=21, land=1)
        verdict, info, faults, _n = anchor_run(L, V)
        check(verdict == "BLIND" and not faults and info.get("angle_rule") == "partial"
              and "no step marks it" in info.get("angle_final", "") and "+21 ticks" in info.get("angle_lag", ""),
              "%s: a trimmed client 21 ticks behind: judged at +21, nothing marks the restore" % shape)
        if faults:
            print("        %s %s" % (faults, info.get("angle_lag")))
        verdict, _i, faults, _n = anchor_run(L, turned(V, fx["cut"], 0.5))
        check(verdict == "FAULT", "%s: ...and a lie in that attempt faults" % shape)
    L, V, fx = segmented(land=7)
    verdict, info, faults, notes = anchor_run(L, V)
    check(verdict == "BLIND" and not faults and dropped(notes) == [(300, 60)]
          and "judged alone" in info.get("angle_final", "") and "no step marks it" not in info["angle_final"]
          and "593 frames" in info["angle_final"],
          "a landing at +7 (P1922's bound): the step marks the restore, the frames from the landing are joined")
    L, V, fx = segmented(land=8)
    verdict, info, faults, _n = anchor_run(L, V)
    check(any("run clock goes backwards" in x for x in faults) and "angle_final" not in info,
          "a landing at +8: P1922's fault stands and no attempt is joined over it")
    # Each of these leaves frames of the abandoned attempt (drawn 37 deg off) where a 150-move attempt's join would
    # take them; any one let in faults it (each rule of final_attempt has its own).
    for kw, what in (({"abandon": 3, "land": 3, "abandoned_cmds": {1: 1343}},
                      "on the attempt's first commands inside the landing, no step (the landing window)"),
                     ({"abandon": 11, "land": 10},
                      "past the landing window on earlier commands, a slow landing at +10, no step (the command floor)"),
                     ({"shape": "retry", "gap": 0, "cs_restart": 5, "abandon": 11, "land": 10},
                      "of a retry whose command count restarts below them, no step (the count runs on)"),
                     ({"trimmed": True, "lag": 21, "abandon": 10, "land": 1, "abandoned_cmds": {1: 1350}},
                      "below the tick, on the attempt's commands: a client 21 ticks behind loading 10 ticks after "
                      "its save (the tick floor)")):
        L, V, fx = segmented(restores=(300,), ticks=450, **kw)
        f, _n = run(L)
        verdict, info, faults, _n = anchor_run(L, V)
        check(not f and verdict == "BLIND" and not faults and "judged alone" in info.get("angle_final", ""),
              "abandoned frames %s: not joined, no fault" % what)
        if f or faults:
            print("        %s %s %s" % (f, faults, info.get("angle_final")))


def case_final_attempt_abstains():
    """P1927: where the attempt cannot be measured the pair stays unavailable (BLIND), as before: no command numbers
    (the local TAS runs write `cseq -1` after each resume), a Multi-Session park inside the attempt, a malformed
    restore after it.  A short attempt is judged but the sweep rule does not convict it under ANG_ATTEMPT_MIN."""
    for kw, why in (({"cmdseq": False}, "its first move carries no command number"),
                    ({"final_cs": -1}, "its first move carries no command number"),
                    ({"park_at": 500}, "a pause follows it"),
                    ({"tail": ["resume bad 7"]}, "a restore record after it is malformed"),
                    # review 1: each guard below had no arm
                    ({"fresh_cs": False}, "no `cseq` re-anchors its first move"),
                    ({"fresh_cs": False, "late_cs": 450}, "no `cseq` re-anchors its first move"),
                    ({"shape": "warm", "holdclock": "2"}, "unsupported hold clock"),
                    ({"shape": "retry", "viewing": 2}, "the viewing clock moves after its first move"),
                    ({"shape": "warm", "extra_fzin": True}, "a release input follows it outside its own hold"),
                    ({"trimmed": True, "tail": None}, "the recording's own faults leave no reset history")):
        dup = kw.get("tail", ()) is None
        L, V, fx = segmented(**dict(kw, tail=()) if dup else kw)
        if dup:     # a second trailer: a recording fault closes the reset-history guard (no view step to explain)
            L = L + [next(l for l in L if l.startswith("end "))]
        f, _n = run(L)
        verdict, info, faults, notes = anchor_run(L, turned(V, fx["cut"], 20.0))
        check((not f or dup and f == ["line %d: a second 'end' record" % len(L)])
              and verdict == "BLIND" and info.get("angle_rule") == "unavailable" and any(why in x for x in notes),
              "%s: unavailable even under a 20 deg lie, and says why (%s)" % (" ".join(sorted(kw)), why))
        if (f and not dup) or verdict != "BLIND":
            print("        %s %s" % (f, faults))
    L, V, fx = segmented()
    verdict, info, faults, notes = anchor_run(L, V[:fx["cut"]])
    check(verdict == "BLIND" and info.get("angle_rule") == "unavailable" and any("no frame of it" in x for x in notes),
          "no frame after the restore: unavailable as before, not a missing verdict")
    L, V, fx = segmented(ticks=330)
    verdict, info, faults, notes = anchor_run(L, turned(V, fx["cut"], 20.0))
    check(verdict == "BLIND" and not faults and any("needs %d joined moves" % 100 in x for x in notes),
          "a 30-move attempt drawn 20 deg off: the sweep rule does not convict it (ANG_ATTEMPT_MIN)")


def case_final_attempt_journal():
    """P1927: the input journal is one stream across a load (command numbers run on), so the anchor holds the
    attempt's frames to it unchanged.  Only an attempt with no in-run move before it can clear (a save loaded at
    tick 0), and a drawn lie in the attempt -- invisible to the .view/.rec rules -- faults on the journal."""
    L, V, fx = segmented(restores=(0,))
    J = journal_for(L, V, targets=fx["targets"])
    verdict, info, faults, _n = anchor_run(L, V, J)
    check(verdict == "OK" and info.get("angle_anchor") == "held",
          "a save loaded at tick 0: nothing precedes the attempt, its angles clear on the journal")
    if verdict != "OK":
        print("        %s %s %s" % (faults, info.get("angle_rule"), info.get("angle_journal")))
    Lw, Vw, fxw = segmented("warm")
    Jw = journal_for(Lw, Vw, targets=fxw["targets"])
    verdict, info, faults, _n = anchor_run(Lw, Vw, Jw)
    check(verdict == "OK" and info.get("angle_anchor") == "held" and "1 anchor: held" in info.get("angle_final", ""),
          "a warm load at tick 300: the anchor holds over the attempt and over the moves before it (P1927b)")
    if verdict != "OK":
        print("        %s %s" % (faults[:1], info.get("angle_final")))
    L, V, fx = segmented()
    J = journal_for(L, V, targets=fx["targets"])
    verdict, info, faults, _n = anchor_run(L, V, J)
    check(verdict == "BLIND" and not faults and "1 anchor: another connection" in info.get("angle_final", ""),
          "a cold load at tick 300: the moves before it are not held to the journal (a pause follows them; P1927b)")
    lied = set(range(1450, 1850, 4))
    L2, V2 = p1927_lie(L, V, lied, round(30.0 / QUANTUM))
    verdict, info, faults, _n = anchor_run(L2, V2, J)
    check(verdict == "FAULT" and info.get("angle_anchor") == "fault"
          and not any("not this recording's" in x or "does not show" in x or "does not describe" in x for x in faults),
          "a lie drawn into the attempt passes the .view/.rec rules and faults on the journal")
    if info.get("angle_anchor") != "fault":
        print("        %s %s" % (faults, info.get("angle_journal")))


def case_earlier_pieces():
    """P1927b: each earlier piece of a restored run is joined on its own, with the same abstentions as the last
    attempt: a Multi-Session park inside it leaves it unavailable (and its moves uncleared, never faulted on); a retry
    that restarts the command count into the earlier piece's numbers does not lend it the attempt's frames; a lie the
    .view/.rec rules cannot see in the earlier piece faults on the journal; a journal that does not reach the earlier
    piece keeps the anchor from reading held."""
    L, V, fx = segmented(park_at=100)
    for deg in (0.0, 20.0):
        verdict, info, faults, _n = anchor_run(L, turned(V, 4, deg, upto=204) if deg else V)
        check(verdict == "BLIND" and not faults and info.get("angle_rule") == "partial"
              and "1 not judged: a pause falls inside it" in info.get("angle_final", ""),
              "a park inside the moves before the restore: not judged, never faulted (%g deg drawn into it)" % deg)
        if faults or "a pause falls inside it" not in info.get("angle_final", ""):
            print("        %s %s" % (faults, info.get("angle_final")))
    for cs, lag, trimmed in ((1000, 0, False), (1100, 0, False), (1250, 21, True), (1150, 21, False)):
        L, V, fx = segmented("retry", cs_restart=cs, lag=lag, trimmed=trimmed, land=1 if lag else 0)
        verdict, info, faults, _n = anchor_run(L, V)
        check(not faults and "earlier pieces: " in info.get("angle_final", "") and "not judged" not in info.get("angle_final", ""),
              "a retry restarting the count at %d (lag %d%s): the earlier piece keeps its own frames"
              % (cs, lag, ", trimmed" if trimmed else ""))
        if faults:
            print("        %s %s" % (faults, info.get("angle_final")))
        verdict, info, faults, _n = anchor_run(L, turned(V, fx["cut"], 0.5))
        check(verdict == "FAULT" and not any(": before the restore" in x for x in faults),
              "...and a lie after that retry faults the attempt, not the earlier piece (count at %d)" % cs)
    L, V, fx = segmented("warm")
    J = journal_for(L, V, targets=fx["targets"])
    L2, V2 = p1927_lie(L, V, set(range(1050, 1250, 4)), round(30.0 / QUANTUM))
    verdict, info, faults, _n = anchor_run(L2, V2, J)
    check(verdict == "FAULT" and any(": before the restore at tick 300: " in x and "never recorded" in x
                                     for x in faults)
          and not any("not this recording's" in x or "does not show" in x for x in faults),
          "a lie drawn into the moves before the restore passes the .view/.rec rules and faults on the journal")
    if verdict != "FAULT":
        print("        %s %s" % (faults, info.get("angle_final")))
    J2 = journal_for(L, V, targets=fx["targets"], start=fx["cut"] + 2)
    verdict, info, faults, _n = anchor_run(L, V, J2)
    check(verdict == "BLIND" and not faults and info.get("angle_anchor") not in (None, "held")
          and "an earlier piece is not anchored" in info.get("angle_journal", ""),
          "a journal that opens after the restore: the attempt's anchor holds, the earlier piece's does not, not held")
    if verdict != "BLIND" or info.get("angle_anchor") == "held":
        print("        %s %s %s" % (faults, info.get("angle_anchor"), info.get("angle_journal")))


def case_earlier_pieces_reviews():
    """P1927b review 1: an earlier piece is never held to a journal from another connection (a later session's cold
    load restarts the command count into its numbers); its anchor fault reaches the run's anchor word even when the
    last attempt's own anchor is not held; a piece no vote establishes a delay for (a 1-tick client whose camera snaps
    between held angles) convicts only by the command rule; a lie in a piece whose moves vote for its delay still
    faults on the delay rules (a zero-delay client, or a remote one whose ticks were shifted to look zero-delay); and
    rcptcheck's stored reason keeps where the fault is."""
    def cross(restores, cs, lag=0, land=0):
        L, V, fx = segmented("load", restores=restores, lag=lag, land=land)
        cut = fx["cut"]
        last = max(i for i, l in enumerate(L) if l.startswith("cseq "))
        c0 = int(L[last].split()[1])
        V2 = V[:cut] + [" ".join([p[0], str(int(p[1]) - c0 + cs)] + p[2:]) for p in (x.split() for x in V[cut:])]
        L2 = list(L)
        L2[last] = "cseq %d" % cs
        return L2, V2, journal_for(L2, V2, start=cut + 2, targets={})
    for cs, lag, land in ((900, 0, 0), (1100, 0, 0), (1150, 21, 1)):
        L, V, J = cross((150, 300), cs, lag, land)
        verdict, info, faults, _n = anchor_run(L, V, J)
        check(not faults and "anchor: another connection" in info.get("angle_final", ""),
              "a later session's journal (count restarted at %d): the earlier pieces are not held to it" % cs)
        if faults:
            print("        %s" % faults[:1])
    L, V, fx = segmented("warm")
    body = len(V) - 4
    J = journal_for(L, V, targets=fx["targets"], stop=body - 40)
    L2, V2 = p1927_lie(L, V, set(range(1050, 1250, 4)), round(30.0 / QUANTUM))
    verdict, info, faults, _n = anchor_run(L2, V2, J)
    check(verdict == "FAULT" and info.get("angle_anchor") == "fault",
          "a journal lie before the restore, the last attempt's journal cut short: the anchor word is fault")
    import inspect
    ns = dict(globals())
    exec(inspect.getsource(segmented).replace(
        "yaw = lambda r: ((90.0 + r * sweep * QUANTUM + 180.0) % 360.0) - 180.0", "yaw = lambda r: YAWF(r)")
        .replace("def segmented(", "def segmented_y("), ns)
    ns["YAWF"] = lambda r: ((round((90.0 + 10.0 * (((r + 13) // 40) % 2)) / QUANTUM) * QUANTUM + 180.0) % 360.0) - 180.0
    L, V, fx = ns["segmented_y"]("load", restores=(105,), ticks=705, lag=1, land=1)
    verdict, info, faults, _n = anchor_run(L, V)
    check(not faults, "a 1-tick client snapping between held angles: no delay established, no fault")
    if faults:
        print("        %s" % faults[:1])
    for lag, shift in ((0, 0), (21, 21)):
        L, V, fx = segmented(lag=lag, trimmed=bool(lag), land=1 if lag else 0)
        lied = set(range(1000, 1300, 10))
        out = []
        for l in L:                     # piece 0 SENT +0.5 deg on 10% of its moves; the .view stays honest
            q = l.split(" ")
            if q[0] == "cseq":
                nxt = int(q[1])
            elif q[0] == "in":
                if nxt in lied:
                    q[8] = "%.4f" % ((round(float(q[8]) / QUANTUM) + round(0.5 / QUANTUM)) * QUANTUM)
                    l = " ".join(q)
                nxt += 1
            out.append(l)
        V2 = list(V)
        for i in range(4, fx["cut"]):   # the remote client's frames before the restore shifted to look zero-delay
            q = V2[i].split()
            q[2] = str(int(q[2]) + shift)
            V2[i] = " ".join(q)
        verdict, info, faults, _n = anchor_run(out, V2)
        check(verdict == "FAULT" and any(": before the restore at tick 300: " in f for f in faults),
              "a lie sent before the restore, delay %d%s: faults" % (lag, " shifted to 0" if shift else ""))
        if verdict != "FAULT":
            print("        %s %s" % (faults[:1], info.get("angle_final")))
    check(all("before the restore" in f.split(": ", 1)[-1] for f in faults if "before the restore" in f),
          "rcptcheck's stored reason (the text after the first ': ') keeps where the fault is")
    # review A R2-1: a journal already open on a later connection when that player cold-loads an earlier
    # connection's save runs on across the load (no step back anywhere); its earlier play sits at the prefix's numbers
    def spans(restores, cs, j0):
        L, V, fx = segmented("load", restores=restores, trimmed=True)
        cut = fx["cut"]
        last = max(i for i, l in enumerate(L) if l.startswith("cseq "))
        c0 = int(L[last].split()[1])
        V2 = V[:cut] + [" ".join([p[0], str(int(p[1]) - c0 + cs)] + p[2:]) for p in (x.split() for x in V[cut:])]
        L2 = list(L)
        L2[last] = "cseq %d" % cs
        pre = ["%.4f %d %d 0.00 %.2f 0" % (1.0 + k * 0.01, c, 0, ((-30.0 + 0.25 * k + 180.0) % 360.0) - 180.0)
               for k, c in enumerate(range(j0, cs))]
        return L2, V2, journal_for(L2, V[:4] + pre + V2[cut:], start=2, targets={})
    for restores, cs, j0 in (((300,), 5000, 900), ((150, 300), 2000, 500), ((300,), 1400, 1000)):
        L, V, J = spans(restores, cs, j0)
        verdict, info, faults, _n = anchor_run(L, V, J)
        check(not faults, "a journal open before a cold load of an earlier connection's save (from %d): no fault" % j0)
        if faults:
            print("        %s" % faults[:1])
    # review B R2-A: "another connection" is the recording's count restarting, never one forged backwards frame
    L, V, fx = segmented("warm", sweep=16)
    J = journal_for(L, V, targets=fx["targets"])
    L2, V2 = p1927_lie(L, V, set(range(1050, 1250, 4)), round(30.0 / QUANTUM))
    # (the backwards frame also cuts the last attempt's tail, so the honest pair reads BLIND: never a fault)
    for label, lines, view, want in (("drawn lie before the restore", L2, V2, "FAULT"), ("honest", L, V, "BLIND")):
        q = view[-1].split()
        stepped = view + [" ".join([q[0][:-1] + "9", str(int(q[1]) - 5)] + q[2:])]
        verdict, info, faults, _n = anchor_run(lines, stepped, J)
        check(verdict == want, "%s + one backwards frame at the end: %s, the earlier piece still anchored" % (label, want))
        if verdict != want:
            print("        %s %s %s" % (verdict, faults[:1], info.get("angle_final")))

    # review B R3-1: the journal's first `f` is client-written; opening it late or prepending a fake one skips nothing
    def fake_first(J, label):
        lines = J.split("\n")
        i = lines.index("begin")
        t = next(l for l in lines[i + 1:] if l.startswith("f ")).split()
        t[3] = str(label)
        return "\n".join(lines[:i + 1] + [" ".join(t)] + lines[i + 1:])
    L, V, fx = segmented("warm", sweep=16)
    L2, V2 = p1927_lie(L, V, set(range(1050, 1250, 4)), round(30.0 / QUANTUM))
    J = journal_for(L, V, targets=fx["targets"])
    for label, JJ in (("the journal opened 70 frames in", journal_for(L, V, targets=fx["targets"], start=70)),
                      ("a fake first f 100 commands early", fake_first(J, 900))):
        verdict, info, faults, _n = anchor_run(L2, V2, JJ)
        check(verdict == "FAULT" and info.get("angle_anchor") == "fault",
              "drawn lie before a warm restore, %s: FAULT, the earlier piece still anchored" % label)
        if verdict != "FAULT":
            print("        %s %s" % (verdict, info.get("angle_final")))
    verdict, info, faults, _n = anchor_run(L, V, fake_first(J, 900))
    check(not faults, "honest warm run, a fake first f: no fault")
    # the recording's own count restarting after a piece, with no pause row: the journal is not held to that piece
    L, V, fx = segmented("warm")
    cut = fx["cut"]
    last = max(i for i, l in enumerate(L) if l.startswith("cseq "))
    c0, cs = int(L[last].split()[1]), 1100
    V2 = V[:cut] + [" ".join([q[0], str(int(q[1]) - c0 + cs)] + q[2:]) for q in (x.split() for x in V[cut:])]
    L2 = list(L)
    L2[last] = "cseq %d" % cs
    pre = ["%.4f %d %d 0.00 %.2f 0" % (1.0 + k * 0.01, c, 0, ((-30.0 + 0.25 * k + 180.0) % 360.0) - 180.0)
           for k, c in enumerate(range(900, cs))]
    J = journal_for(L2, V[:4] + pre + V2[cut:], start=2, targets={})
    verdict, info, faults, _n = anchor_run(L2, V2, J)
    check(not any("journal" in f for f in faults) and "anchor: another connection" in info.get("angle_final", ""),
          "a warm run whose recorded count restarts after the piece: not held to the journal")
    if any("journal" in f for f in faults) or "anchor: another connection" not in info.get("angle_final", ""):
        print("        %s %s" % (faults[:1], info.get("angle_final")))


def case_trial_mover():
    """P3042: a trial's mover number is refused in the header and in a later pin; every real one stays clean."""
    said = "is a trial's mover number"
    ok_clean(build(), "a pin with a real mover number is clean (the control)")
    for real in (17, 18, 19, 23, 24, 25, 26, 999):
        ok_clean(head(build(), "pmpin", PIN.replace("pmsrcver=1 ", "pmsrcver=%d " % real)), "mover %d is no trial's" % real)
    for trial in (1000, 1018, 1019, 1023, 1024, 2018, 2024):
        faults_with(head(build(), "pmpin", PIN.replace("pmsrcver=1 ", "pmsrcver=%d " % trial)), said,
                    "mover %d in the header is a trial's" % trial)
    faults_with(after_row(build(), 1, "pm 2 1 " + PIN.replace("pmsrcver=1 ", "pmsrcver=1024 ")), said,
                "a trial's mover in a later pin (a run carried into a trial map)")
    faults_with(input_cadence_fixture_as("1024"), said, "a dense run whose every pin says 1024")


def input_cadence_fixture_as(mover):
    return [row.replace("pmsrcver=17", "pmsrcver=" + mover) for row in input_cadence_fixture()]


def main():
    for fn in (case_trial_mover, case_takeover, case_bank_taint, case_tas_ancestry, case_sparse_practice_board, case_sparse_release_board, case_sv_sample_fresh_cursor, case_sv_resume_parkclock, case_sv_timer_viewclock, case_sv_timer_viewclock_review, case_control,
               case_no_horizon, case_horizon_without_rows,
               case_trailer_width, case_trailer_count,
               case_row_width,
               case_movetick_backwards, case_packet_backwards,
               case_below_horizon, case_carry_bound, case_button_width,
               case_instart_ordering, case_resume_is_not_a_fault,
               case_offgrid_angle_is_a_note, case_v9_offgrid_angle_is_a_fault,
               case_split_part_rows_are_not_joined,
               case_v5_trailer_still_four_fields,
               case_v6_trailer_still_five_fields,
               case_warp_shape, case_warp_count, case_warp_below_horizon,
               case_warp_unknown_kind_is_a_note,
               case_ride_shape, case_ride_what_vocabulary_is_closed,
               case_ride_count, case_bare_pay_is_the_addoutput_shape,
               case_ride_below_horizon, case_ride_monotone,
               case_inend_shape, case_inend_is_required_beside_a_trailer,
               case_inend_not_demanded_of_a_part,
               case_inend_not_below_the_last_row,
               case_v7_needs_no_inend_and_keeps_six_fields,
               case_v7_carrier_silence_is_not_a_claim,
               case_startjit_shape, case_startjit_outside_its_own_rule,
               case_startjit_vertical_is_a_fault,
               case_startjit_blocked_is_a_note_not_a_fault,
               case_v9_every_record_clean,
               case_v9_exponent_is_legal_in_float_columns,
               case_v9_exponent_still_faults_elsewhere,
               case_v9_trailer_counts, case_v9_row_must_be_written_already, case_v9_zseed,
               case_v9_seed, case_v9_field_values, case_v8_as_before,
               case_stagepost, case_abandon,
               case_savejoin, case_savejoin_native_float_domains, case_v10_session, case_v10_horizons_restart, case_v10_flag,
               case_v9_session_is_unknown, case_mc,
               case_spec_clean, case_spec_malformed, case_spec_alternation,
               case_spec_nothing_inside, case_spec_edges_agree,
               case_spec_next_row_restates, case_spec_where, case_spec_flag_and_finish,
               case_spec_unknown_why_is_a_note, case_spec_below_v9_is_unknown,
               case_nonce_header, case_nonce_record, case_nonce_flag,
               case_movebnd, case_profile_verdict, case_platform_mark, case_controller_mark, case_slow_clock,
               case_angle_control, case_angle_blind_is_said_out_loud,
               case_angle_rotated, case_angle_one_frame_rule,
               case_angle_one_frame_rule_reaches_a_still_camera,
               case_angle_one_frame_rule_needs_v9,
               case_angle_one_frame_rule_says_when_it_is_thin,
               case_angle_one_frame_rule_cannot_be_armed_on_a_slice,
               case_angle_nan_is_a_fault_not_a_skip,
               case_angle_ghost_is_not_a_fault,
               case_angle_lag_is_recovered,
               case_angle_lag_has_no_window,
               case_angle_lag_does_not_rescue_a_lie,
               case_angle_lag_is_not_invented_on_a_still_camera,
               case_angle_negative_run_clock_is_a_fault,
               case_angle_head_amnesty_costs_coverage,
               case_angle_lag_is_not_claimed_when_the_winner_is_bad,
               case_angle_sweep_joins_at_the_named_offset,
               case_angle_command_rule,
               case_angle_command_excuses_a_remote_clients_clock_join,
               case_angle_frameless_moves_cannot_clear,
               case_journal_anchor, case_journal_anchor_records, case_journal_anchor_edges, case_journal_anchor_budget,
               case_journal_anchor_opening,
               case_angle_sweep_offset_gate,
               case_angle_sweep_join_keeps_the_one_frame_fault,
               case_angle_sweep_join_is_v9_only,
               case_angle_join_must_cover_the_run,
               case_angle_delay_residue_is_not_thin_cover,
               case_angle_one_frame_rule_needs_an_alignment,
               case_angle_omission_does_not_read_as_cover,
               case_angle_tight_rule_abstains_where_the_epoch_moves,
               case_angle_tight_rule_is_keyed_on_the_source_not_the_version,
               case_angle_hold_clock, case_angle_hold_legacy, case_angle_hold_origins,
               case_angle_hold_shape, case_angle_hold_restore_boundaries,
               case_angle_hold_conversion,
               case_angle_initial_origin, case_angle_initial_restore, case_integer_tokens,
               case_hold_closing_horizon, case_closing_carry_nonnegative,
               case_closing_carry_exact_sign,
               case_v11_clock, case_v11_closing_restore_authority,
               case_v11_closing_spectate_authority,
               case_v11_closing_session_seed_authority, case_v11_fzin,
               case_imposition_closing_horizon,
               case_imposition_abandon_horizon, case_imposition_restore_allowance,
               case_imposition_boundary_authority,
               case_view_retry_history,
               case_view_restore_history, case_view_resume_slot_history,
               case_view_clock_restart, case_view_clock_restart_commands, case_view_clock_restore,
               case_input_cadence, case_input_cadence_startlag,
               case_final_attempt, case_final_attempt_restores, case_final_attempt_frames,
               case_final_attempt_abstains, case_final_attempt_journal, case_earlier_pieces, case_earlier_pieces_reviews,
               case_angle_splice, case_angle_no_sidecar_is_silent, case_view_latewarp_declared):
        # argv: case-name prefixes to run (default all).
        if sys.argv[1:] and not fn.__name__.startswith(tuple(sys.argv[1:])):
            continue
        print("%s:" % fn.__name__)
        fn()
        print("")
    print("%d checks, %d failed" % (CHECKS, len(FAILED)))
    for f in FAILED:
        print("  FAILED: %s" % f)
    return 1 if FAILED else 0


if __name__ == "__main__":
    sys.exit(main())
