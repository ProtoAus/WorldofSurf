#!/usr/bin/env python3
"""P2280: reccheck's tick rule (a recording declaring `tickinput 1`, whose journal's `tk` lines say how each frame
longer than a command slot aimed its commands).  Honest pairs at any frame rate stay clean; moves off their recomputed
angle, frames contradicting their line, and lazy forgeries with the journal cut short fault; without the key nothing
changes (the 0.1.90 rules fault an honest 40 fps pair, which is the control showing the rule acts).

The pairs are simulated from the engine's own arithmetic (cl_input.c CL_SendCmd / CL_TickSlotCmd): a msecs
accumulator over jittered frames, one command per 10 ms slot, slot k of a frame aimed at
LerpAngles360(from, to, bound(0, (framems - (lag - k*slot)) / framems, 1)) and quantised by ANGLE2SHORT.
"""
import bisect
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import test_reccheck as T                       # noqa: E402
from test_reccheck import build, check, report_inproc, anchor_run, HORIZON   # noqa: E402

S = 10.0            # ms, one slot = one 10 ms tick (bhop)
R = 0.0             # msecsround: zeroed with the carry as the journal opens (P2280), and whole-ms slots keep it so
MOST = 20           # bound(2, 200 / slot, 32)


def q(yaw):
    """ANGLE2SHORT then SHORT2ANGLE at the .rec's four decimals."""
    s = int(yaw * 65536.0 / 360.0) & 65535
    a = s * 360.0 / 65536.0
    return a - 360.0 if a >= 180.0 else a


def lerp360(a, b, f):
    d = b - a
    if d > 180:
        d -= 360
    if d < -180:
        d += 360
    return a + f * d


def wrap(a):
    return ((a + 180.0) % 360.0) - 180.0


def simulate(nrows, frame_ms, turn=None, snaps=(), snapdeg=0.0, undrawn=(), jopen=0, minimised=(), vlead=2, stopped=(),
             idle=None):
    """-> (yaw per command index, view frame rows, journal records, snapped command indices, journal open).  `idle`, a
    set, gets the commands built while minimised (keys let go: no move, no button).
    frame_ms(j) is frame j's length on the msecs clock.  The journal opens at command `jopen`; its tick window opens
    (CL_SendCmd drops its carry, `tkon 1`) in the first frame after one that sent, and until then commands are built
    as before; before the journal, tick input batches unjournalled.  Inside the window every frame that sends writes a
    tk line (aimed 1 a frame CL_TickSlotCmd aimed, 0 one it built unaimed, 2 one built as before) after its `v`.  A
    frame in `snaps` is turned by `snapdeg` after its send and before its draw (a predicted teleport), and the next
    frame is unaimed.  A frame in `undrawn` sends but draws no .view row (Wayland's frame callback); one in `minimised`
    draws none and its view holds still (no mouse look, keys let go); one in `stopped` holds still and may draw.  The .view starts `vlead` frames before the
    journal opens (Rec_ViewBegin and Rec_HidBegin share a frame; the journal opens two later)."""
    turn = turn or (lambda t: 90.0 + 0.12 * t + 25.0 * math.sin(t / 700.0))
    M, t, j, fsum = 0.0, 0.0, 0, 0.0
    prevA = turn(0.0)           # the client was playing before the journal opened: the frame before it is valid
    cmd = 0
    off = 0.0
    snapped = False
    sent_prev = True
    yaws = {}
    frames = []                 # (t ms, cmdframe index, angle)
    early = [(0.0, 0, prevA)]   # rows drawn before the journal opened: the .view keeps its last `vlead`
    held = None
    recs = []           # ("v", yaw), ("tkon", state, cmd, frame) or ("tk", fields)
    snapcmds = []
    snapto = []                 # where each snap left the view (its server row's target)
    opened = None
    winopen = False
    tkstate = None
    while cmd < nrows:
        if opened is None and cmd >= jopen:
            opened = cmd
            frames += early[len(early) - vlead:] if vlead else []
        if opened is not None and not winopen and sent_prev:    # the window opens: the carry dropped
            M, fsum, winopen = 0.0, 0.0, True
        live = opened is None or winopen
        F = frame_ms(j)
        t += F
        A = turn(t) + off
        if j in minimised or j in stopped:
            held = prevA if held is None else held      # input stopped: the view holds where the last frame left it
            off += held - A
            A = held
        else:
            held = None
        M += F
        fsum += F
        aimed = lag0 = None
        if live and M >= 2 * S:
            if int(M // S) > MOST:              # the slot cap: time past it is dropped
                M -= (int(M // S) - MOST) * S
            n = int(M // S)
            lag0, aimed = M - S + R, 0 if snapped else 1
        elif M > S:                             # CL_FilterTimeMS: one command, at most 1.5 slots kept
            n = 1
            spare = min(M - S, 1.5 * S)
            lag0 = spare + R
            M = spare + S
            if live and F > S and sent_prev:    # the lone command CL_TickSlotCmd aims
                aimed = 0 if snapped else 1
            else:
                aimed = 2
        else:
            n = 0
        snapped = False
        ease = min(1.0, max(0.0, (F - S) / (0.5 * S))) if n == 1 else 1.0
        for k in range(n):
            if cmd + k >= nrows:
                break
            if idle is not None and j in minimised:
                idle.add(cmd + k)
            if aimed == 1:
                f = 1.0 - ease * (1.0 - min(1.0, max(0.0, (F - (lag0 - k * S)) / F)))
                yaws[cmd + k] = q(lerp360(prevA, A, f))
            else:
                yaws[cmd + k] = q(A)
        if opened is not None:
            recs.append(("v", A))
            if tkstate != winopen:
                recs.append(("tkon", int(winopen), cmd, j))
                tkstate = winopen
            if n and winopen:
                recs.append(("tk", (j, cmd, n, S, F, fsum, lag0, aimed, 0.0, prevA, 0.0, A)))
                fsum = 0.0
        cmd += n
        M -= n * S
        if j in snaps and n:
            off += snapdeg
            A += snapdeg
            if held is not None:
                held += snapdeg     # a set while minimised moves the held view
            snapped = True
            snapcmds.append(cmd - 1)
            snapto.append(A)
        if j not in undrawn and j not in minimised:
            (frames if opened is not None else early).append((t, cmd, A))   # drawn at realtime: no carry while active
        sent_prev = n > 0
        prevA = A
        j += 1
    return yaws, frames, recs, (snapcmds, snapto), opened


def abswire(yaw):
    """a qwabs4n server row's wire: svc_setangle (10) and float32 pitch 0, yaw, roll 0"""
    import struct
    return "0a" + struct.pack("<fff", 0.0, wrap(yaw), 0.0).hex()


def f32(x):
    import struct
    return struct.unpack("<f", struct.pack("<f", x))[0]


def pair(fps=40.0, rows=600, jitter=0.15, declare=True, schedule=None, turn=None, snaps=(), snapdeg=0.0,
         serverops=True, undrawn=(), maptime=10.0, jopen=0, minimised=(), vlead=2, stopped=(), keys=None):
    """A tick-input pair: (.rec lines, .view lines, journal text) -- honest, simulated.  With `snaps`, the server
    records an angle operation at each snap's command (`serverops`), as it does for a teleport's set.  Every move
    strafes (side 400) but those built minimised; `keys(k, idle)` -> True gives command k a move anyway."""
    base = (lambda j: 1000.0 / fps * (1.0 + jitter * math.sin(j * 2.399))) if schedule is None else schedule
    idle = set()
    yaws, frames, recs, (snapcmds, snapto), opened = simulate(rows, base, turn, snaps, snapdeg, undrawn, jopen, minimised,
                                                              vlead, stopped, idle)
    L = build(sweep=0, packets=rows, cmdseq=1000)
    from test_anglecause import NONCE, wire
    b = L.index("begin")
    L[b:b] = ["nonce " + NONCE, "anglecause 1"]
    if declare:
        L.insert(L.index("begin"), "tickinput 1")
    if serverops and snapcmds:
        rows_at = [i for i, l in enumerate(L) if l.startswith("in ")]
        for opid, (c, to) in sorted(enumerate(zip(snapcmds, snapto), 1), key=lambda x: -x[1][0]):
            p = L[rows_at[c]].split()
            L.insert(rows_at[c] + 1, "angleop %s %s %d %s %d 7 qwabs4n %s" % (p[1], p[2], c, NONCE, opid, abswire(to)))
    out, k = [], 0
    ticks = []
    for l in L:
        if l.startswith("in "):
            p = l.split(" ")
            p[8] = "%.4f" % yaws.get(k, 90.0)
            if (keys(k, k in idle) if keys is not None else k not in idle):
                p[5] = "400" if (k // 30) % 2 else "-400"
            ticks.append(int(p[2]) - HORIZON)
            l = " ".join(p)
            k += 1
        out.append(l)
    top = int([l for l in out if l.startswith("end ")][0].split()[1])
    view = ["FTESURF-VIEW 2", "map bhop_eazy", "hid 1", "begin"]
    for tm, c, A in frames:
        label = ticks[min(c, len(ticks)) - 1] if c else 0
        view.append("%.4f %d %d %.2f %.2f 0" % (f32(maptime + tm / 1000.0), 1000 + c, max(0, min(label, top)), 0.0,
                                                 wrap(A)))     # cltime: a QC float, `maptime` s into the map
    from test_hidcheck import Journal
    J = Journal(sens=1.0, myaw=2.0 ** -7)
    J.lines.insert(J.lines.index("begin"), "anglecause 1")
    for rec in recs:
        kind, x = rec[0], rec[1]
        if kind == "v":
            J.view(0, 0, 0.0, wrap(x))
        elif kind == "tkon":
            J.lines.append("tkon 0 %d %d %d" % (x, 1000 + rec[2], rec[3]))
        else:
            fr, c, n, slot, F, fsum, lag, aimed, fp, fy, tp, ty = x
            J.lines.append("tk 0 %d %d %d %g %.6f %.6f %.6f %d %.6f %.6f %.6f %.6f"
                           % (fr, 1000 + c, n, slot, F, fsum, lag, aimed, fp, wrap(fy), tp, wrap(ty)))
    return out, view, J.end()


def lie_rows(L, moves, deg):
    """The `in` rows of command indices `moves` turned `deg` (as the recorder would write the altered sent angle)."""
    out, k = [], 0
    for l in L:
        if l.startswith("in "):
            if k in moves:
                p = l.split(" ")
                p[8] = "%.4f" % q(float(p[8]) + deg + 1e-7)
                l = " ".join(p)
            k += 1
        out.append(l)
    return out


def tk_edit(J, which, field, fn):
    """Edit field `field` (0 = frame .. 10 = tyaw) of the `which`-th tk lines (a set of indices)."""
    lines, k = J.split("\n"), 0
    for i, l in enumerate(lines):
        if l.startswith("tk "):
            if k in which:
                p = l.split(" ")
                p[2 + field] = fn(p[2 + field])
                lines[i] = " ".join(p)
            k += 1
    return "\n".join(lines)


def tk_moves(J, which):
    """Command indices (from 0) the `which`-th tk lines cover."""
    out, k = [], 0
    for l in J.split("\n"):
        if l.startswith("tk "):
            if k in which:
                p = l.split()
                out += list(range(int(p[3]) - 1000, int(p[3]) - 1000 + int(p[4])))
            k += 1
    return out


def tick_info(info):
    """-> (recomputed, past, lines, contradicted, not recomputed, on a drawn path, off it), or None."""
    import re
    line = info.get("angle_tick")
    if line is None:
        return None
    a = re.search(r"(\d+) recomputed from tk lines, (\d+) past", line)
    b = re.search(r"(\d+) lines, (\d+) contradicted", line)
    c = re.search(r"(\d+) not recomputed: (\d+) on a drawn path, (\d+) off", line)
    return tuple(int(x) for x in (a.groups() if a else (0, 0)) + (b.groups() if b else (0, 0)) +
                 (c.groups() if c else (0, 0, 0)))


def rows_of(L):
    return [i for i, l in enumerate(L) if l.startswith("in ")]


def set_yaw(L, new):
    """{command index: yaw} -> the recording with those moves sent at that yaw (on the wire quantum)."""
    out, r = list(L), rows_of(L)
    for k, y in new.items():
        if not 0 <= k < len(r):
            continue
        p = out[r[k]].split(" ")
        p[8] = "%.4f" % q(y + 1e-7)
        out[r[k]] = " ".join(p)
    return out


def yaw_of(L, k):
    return float(L[rows_of(L)[k]].split(" ")[8])


def tk_lines(J):
    return [(i, l.split(" ")) for i, l in enumerate(J.split("\n")) if l.startswith("tk ")]


def put_tk(J, edits):
    lines = J.split("\n")
    for i, w in edits.items():
        lines[i] = " ".join(w)
    return "\n".join(lines)


def back_step(v):
    """One extra frame at the end stamped with the first frame's command (the one step back a .view may take)."""
    p = v[4].split()
    last = v[-1].split()
    return v + ["%.4f %s %s %s %s 0" % (float(last[0]) + 0.0001, p[1], last[2], p[3], p[4])]


def at_cap(L, v, J):
    """tick_rule in-process on a journal the engine truncated at the default cap (in_generic.c IN_JRN_TICKMAX,
    256 MB): its size, not its text, is what the reader reads -> True when it counts nothing against the run."""
    import reccheck
    import hidcheck
    a = hidcheck.view_anchor(J.encode())
    a.nbytes = reccheck.TICK_JRN_FULL
    t = reccheck.tick_rule(report_rec(L), [[float(x) for x in ln.split()] for ln in v[4:]], a)
    return t is not None and t["framebad"] == 0 and t["bad"] == 0 and t["pathbad"] == 0, t


def verdict(L, v, J):
    verdict, info, faults, notes = anchor_run(L, v, J)
    return faults, tick_info(info), info, notes


def case_honest_frame_rates():
    for fps in (10.0, 25.0, 40.0, 60.0, 80.0):
        faults, t, info, _ = verdict(*pair(fps))
        check(not faults and t and t[0] > 100 and t[1] == 0 and t[3] == 0,
              "honest %g fps: no fault, every aimed move on its recomputed angle (%s)" % (fps, info.get("angle_tick")))
    for fps in (25.0, 10.0):    # 2000 deg/s: 80 and 200 deg a frame, LerpAngles360 taking the short way, both sides
        L, v, J = pair(fps, turn=lambda t: 90.0 + 2.0 * t)
        faults, t, info, _ = verdict(L, v, J)
        check(not faults and t and t[0] > 100 and t[1] == 0 and t[3] == 0,
              "honest %g fps turning 2000 deg/s: no fault (%s)" % (fps, info.get("angle_tick")))
        faults, t, info, _ = verdict(L, v, None)
        check(not faults and t and t[5] > 100 and t[6] == 0,
              "...and with no journal, every move on its drawn path, in order (%s)" % info.get("angle_tick"))
    sched = lambda j: 1000.0 / (30.0 if 200 <= j < 320 else 150.0)
    faults, t, info, _ = verdict(*pair(schedule=sched, rows=900))
    check(not faults and t and t[0] > 100 and t[1] == 0 and t[3] == 0,
          "honest dip 150 -> 30 -> 150 fps: no fault (%s; %s)" % (info.get("angle_tick"), info.get("angle_cmd", "")[:60]))
    sched = lambda j: 350.0 if j == 30 else 100.0       # a hitch past 200 ms: CL_SendCmd drops the slots past 20
    faults, t, info, _ = verdict(*pair(schedule=sched, rows=500))
    check(not faults and t and t[3] == 0 and t[1] == 0,
          "honest 10 fps with a 350 ms hitch (slots dropped): no fault, nothing contradicted (%s)" % info.get("angle_tick"))


def case_teleports():
    """A predicted teleport turns the view after the send, before the draw: the frame's line ends where the commands
    went, the drawn frame shows the snap, the next line is unaimed; the server records the set beside it."""
    turn = lambda t: 90.0 + 0.12 * t
    for fps, rows in ((40.0, 3000), (20.0, 2000), (40.0, 600)):
        faults, t, info, _ = verdict(*pair(fps, rows=rows, turn=turn, snaps=(40, 90, 140), snapdeg=-60.0))
        check(not faults and t and t[3] == 0 and t[6] == 0,
              "honest %g fps, %d moves, three teleports turning against the turn, server sets recorded: no fault, "
              "nothing contradicted (%s)" % (fps, rows, info.get("angle_tick")))
    L, v, J = pair(20.0, rows=600, turn=turn, snaps=(40, 70, 100), snapdeg=-60.0)
    faults, t, info, _ = verdict(L, v, None)
    check(not faults and t and t[6] == 0, "honest 20 fps, 600 moves, three teleports, no journal: no fault (%s)"
          % info.get("angle_tick"))
    faults, t, info, notes = verdict(*pair(40.0, rows=3000, turn=turn, snaps=(40, 90, 140), snapdeg=-60.0,
                                           serverops=False))
    check(t and t[3] >= 3, "...with no server record of them: their lines contradicted (%s)" % info.get("angle_tick"))
    L, v, J = pair(40.0, rows=3000, turn=turn, snaps=(40, 90, 140), snapdeg=-60.0, serverops=False)
    L = [l for l in L if l != "anglecause 1" and not l.startswith("nonce ")]
    faults, t, info, _ = verdict(L, v, J)
    check(not faults and t and t[3] == 0 and t[4] > 0,
          "...on a server that records no angle operations: those lines not judged either way (%s)" % info.get("angle_tick"))


def case_without_the_key():
    """No `tickinput 1`: the server never let this client batch (STAT_FS_TICKINPUT), so nothing is read but the old
    rules -- byte for byte as before, tk lines and all."""
    L, v, J = pair(40.0, declare=False)
    faults, t, info, notes = verdict(L, v, J)
    check("angle_tick" not in info and any("does not show what this recording sent" in f for f in faults),
          "batched moves on an undeclared recording: the tick rule does not run, the old rules fault them (%s)"
          % faults[:1])
    L2, v2, J2 = pair(150.0, declare=False, jitter=0.05)
    faults, t, info, notes = verdict(L2, v2, J2)
    check("angle_tick" not in info and not faults, "an honest 150 fps run with tkon lines, undeclared: as before (%s)"
          % faults[:1])


def case_lies_fault():
    L, v, J = pair(40.0)
    moves = list(range(40, 340, 60))[:5]
    faults, t, info, _ = verdict(set_yaw(L, {k: yaw_of(L, k) + 0.3 for k in moves}), v, J)
    check(any("(P2280)" in f and "does not show what this recording sent" in f for f in faults),
          "five aimed moves sent 0.3 deg off: FAULT, worded as the command rule's for rcptcheck (%s)" % faults[:1])
    check(all(len(f) < 160 for f in faults), "...in a short fault line (%s)" % [len(f) for f in faults])
    faults, t, info, _ = verdict(set_yaw(L, {k: yaw_of(L, k) + 0.05 for k in moves}), v, J)
    check(any("(P2280)" in f for f in faults), "...and at 0.05 deg (%s)" % faults[:1])
    faults, t, info, notes = verdict(set_yaw(L, {k: yaw_of(L, k) + 0.3 for k in moves[:2]}), v, J)
    check(not faults and any("under the tick rule's fault bar" in n for n in notes),
          "two lied moves: under the bar, noted, never cleared")
    tks = tk_lines(J)
    def edit(which, field, fn):
        e = {}
        for k in which:
            i, w = tks[k]
            w = list(w)
            w[2 + field] = fn(w[2 + field])
            e[i] = w
        return put_tk(J, e)
    for what, field, fn in (("ending 2 deg from the frame drawn after them", 11, lambda x: "%.6f" % (float(x) + 2.0)),
                            ("starting 2 deg from their chained predecessor", 9, lambda x: "%.6f" % (float(x) + 2.0)),
                            ("with three times the lag (a chain that does not carry over)", 6,
                             lambda x: "%.6f" % (float(x) * 3.0)),
                            ("unaimed with no server set beside them", 7, lambda x: "0")):
        faults, t, info, _ = verdict(L, v, edit({41, 61, 81, 101, 121}, field, fn))
        check(any("(P2280)" in f for f in faults) and t and t[3] >= 5,
              "five tk lines %s: contradicted, FAULT (%s)" % (what, info.get("angle_tick")))


def case_reviewer_escapes():
    """Round 1's cheater lens: each of these turned a FAULT into BLIND or clean."""
    L, v, J = pair(40.0)
    vv = back_step(v)
    lied = set_yaw(L, {k: yaw_of(L, k) + 30.0 for k in range(20, 400, 3)})
    faults, t, info, _ = verdict(lied, vv, None)
    check(any("(P2280)" in f for f in faults), "1: a .view stepping back once, no journal, 30 deg on every third "
          "move: FAULT (%s)" % info.get("angle_tick"))
    tks = tk_lines(J)
    broke = put_tk(J, {i: w[:8] + ["%.6f" % (float(w[8]) + 0.5)] + w[9:] for k, (i, w) in enumerate(tks) if k % 2})
    faults, t, info, _ = verdict(lied, vv, broke)
    check(any("(P2280)" in f for f in faults), "1+3: ...and its timing chain broken on every other line: FAULT")
    cut = "\n".join(J.split("\n")[:tks[5][0] + 1] + ["truncated 0 1.0"])
    faults, t, info, _ = verdict(lied, vv, cut)
    check(any("(P2280)" in f for f in faults), "1: ...and its journal truncated after five lines: FAULT (%s)"
          % info.get("angle_tick"))
    # 2: frame counters two apart (no chain), each line's framems free: every slot but the last held at `from`
    free = {}
    for k, (i, w) in enumerate(tks):
        w = list(w)
        w[2] = str(int(w[2]) * 2)
        n, lag = int(w[4]), float(w[8])
        w[6] = w[7] = "%.6f" % max(0.5, lag - (n - 1) * float(w[5]) + 0.01)
        free[i] = w
    faults, t, info, _ = verdict(L, v, put_tk(J, free))
    check(any("(P2280)" in f for f in faults), "2: counters two apart with a free frame length: contradicted, FAULT "
          "(%s)" % info.get("angle_tick"))
    a0 = put_tk(J, {i: w[:9] + ["0"] + w[10:] for i, w in tks})
    to_all = {}
    for i, w in tks:
        for c in range(int(w[3]) - 1000, int(w[3]) - 1000 + int(w[4])):
            to_all[c] = float(w[13])
    faults, t, info, _ = verdict(set_yaw(L, to_all), v, a0)
    check(any("(P2280)" in f for f in faults), "2: every line unaimed, every slot at the frame's angle: FAULT (%s)"
          % info.get("angle_tick"))
    # 3: each batch sent in reverse, the chain broken so no line is judged
    rev = {}
    for i, w in tks:
        cs = list(range(int(w[3]) - 1000, int(w[3]) - 1000 + int(w[4])))
        for c, d in zip(cs, reversed(cs)):
            rev[c] = yaw_of(L, d)
    faults, t, info, _ = verdict(set_yaw(L, rev), v, broke)
    check(any("(P2280)" in f for f in faults), "3: batches sent in reverse with the chain broken: FAULT (%s)"
          % info.get("angle_tick"))
    # 4: at 150 fps (frames shorter than the 10 ms tick) one move in two sent a frame late, behind fabricated n=1 lines
    L2, v2, J2 = pair(150.0, jitter=0.05)
    late = {k: yaw_of(L2, k - 1) for k in range(41, 401, 2)}
    fab = {}
    for i, w in tk_lines(J2):
        k = int(w[3]) - 1000
        if k in late:
            fab[i] = w[:6] + ["10.500000", "10.500000", "1.000000", "1", "0.000000", "%.6f" % late[k], w[12], w[13]]
    J2f = put_tk(J2, fab)
    faults, t, info, _ = verdict(set_yaw(L2, late), v2, J2f)
    check(bool(faults), "4: 150 fps, every other move a frame late behind fabricated lines: FAULT (%s)" % faults[:1])
    # (with no journal a frame-late move still lies on its frame's drawn segment, where an aimed lone command may
    # honestly sit: only the journal tells them apart -- a run without one is demoted, TF_NOJOURNAL)
    # 5: two lines' end moved 20 deg with their commands following it
    e, moved = {}, {}
    for k in (60, 140):
        i, w = tks[k]
        w = list(w)
        w[13] = "%.6f" % (float(w[13]) + 20.0)
        e[i] = w
        fms, lag, n, slot = float(w[6]), float(w[8]), int(w[4]), float(w[5])
        for kk in range(n):
            f = min(1.0, max(0.0, (fms - (lag - kk * slot)) / fms))
            moved[int(w[3]) - 1000 + kk] = lerp360(float(w[11]), float(w[13]), f)
    faults, t, info, _ = verdict(set_yaw(L, moved), v, put_tk(J, e))
    check(any("(P2280)" in f for f in faults), "5: two lines' end and commands moved 20 deg: FAULT (%s)"
          % info.get("angle_tick"))


def case_undrawn_frames():
    """The engine sends while minimised (10 fps under tick input) and on Wayland while the frame callback is not due,
    drawing no .view row: the chain and the journal's own view carry those lines."""
    sched = lambda j: 100.0 if 100 <= j < 130 else 25.0
    faults, t, info, _ = verdict(*pair(schedule=sched, rows=900, minimised=set(range(100, 130))))
    check(not faults and t and t[3] == 0 and t[1] == 0, "40 fps minimised for 3 s (30 undrawn 10 fps frames): no fault, "
          "nothing contradicted (%s)" % info.get("angle_tick"))
    faults, t, info, _ = verdict(*pair(60.0, rows=1500, undrawn=set(range(7, 2000, 150))))
    check(not faults and t and t[3] == 0, "60 fps, one frame in 150 undrawn: no fault, nothing contradicted (%s)"
          % info.get("angle_tick"))
    faults, t, info, _ = verdict(*pair(60.0, rows=1500, undrawn=set(range(7, 2000, 33))))
    check(not faults and t and t[3] == 0, "...one in 33: the same (%s)" % info.get("angle_tick"))


def case_reviewer2_escapes():
    """Round 2's cheater lens."""
    # 1: lone lines claimed aimed on alternate frames at 140 fps (frames just under the 10 ms tick), each such command
    # sent a frame late, every per-line test met
    L, v, J = pair(140.0, jitter=0.05, rows=800)
    tks = tk_lines(J)
    late, fab = {}, {}
    for k, (i, w) in enumerate(tks):
        c = int(w[3]) - 1000
        if 40 < c < 700 and k % 2 and int(w[4]) == 1:
            prev = tks[k - 1][1]
            late[c] = float(prev[13])
            fab[i] = w[:6] + ["10.200000", "10.200000", "0.500000", "1", "0.000000", prev[13], w[12], w[13]]
    faults, t, info, _ = verdict(set_yaw(L, late), v, put_tk(J, fab))
    check(any("(P2280)" in f for f in faults), "1: alternate lone lines claimed aimed at 140 fps, a frame late: FAULT "
          "(%s)" % info.get("angle_tick"))
    # 2: an undeclared recording whose journal turns tick input on late: before it the old rules judge
    L2, v2, J2 = pair(150.0, jitter=0.05, declare=False, rows=800)
    J2 = J2.replace("tkon 0 1 1000", "tkon 0 1 1700")
    lied = set_yaw(L2, {k: yaw_of(L2, k - 1) for k in range(41, 601, 2)})
    faults, t, info, _ = verdict(lied, v2, J2)
    check("angle_tick" not in info, "2: undeclared with a tkon claimed late: the tick rule does not run, the old rules "
          "read it as before (%s)" % faults[:1])
    # 3: a forged end beside each of three server sets, its commands following it
    turn = lambda t: 90.0 + 0.12 * t
    L3, v3, J3 = pair(10.0, rows=900, turn=turn, snaps=(20, 40, 60), snapdeg=-60.0)
    tks = tk_lines(J3)
    e, moved = {}, {}
    for k, (i, w) in enumerate(tks):
        if int(w[2]) in (20, 40, 60):
            w = list(w)
            w[13] = "%.6f" % (float(w[13]) + 25.0)
            e[i] = w
            fms, lag, n, slot = float(w[6]), float(w[8]), int(w[4]), float(w[5])
            for kk in range(n):
                f = min(1.0, max(0.0, (fms - (lag - kk * slot)) / fms))
                moved[int(w[3]) - 1000 + kk] = lerp360(float(w[11]), float(w[13]), f)
    faults, t, info, _ = verdict(set_yaw(L3, moved), v3, put_tk(J3, e))
    check(any("(P2280)" in f for f in faults), "3: three forged ends beside server sets, commands following: FAULT "
          "(%s)" % info.get("angle_tick"))


def case_restored_attempts():
    """P1927's attempt after a restore: the server writes no angle operation there, so a snap is judged neither way."""
    import reccheck
    import hidcheck
    turn = lambda t: 90.0 + 0.12 * t
    L, v, J = pair(40.0, rows=3000, turn=turn, snaps=(40, 90, 140), snapdeg=-60.0, serverops=False)
    rec = report_rec(L)
    rec.angle_restored = True
    frames = [[float(x) for x in ln.split()] for ln in v[4:]]
    t = reccheck.tick_rule(rec, frames, hidcheck.view_anchor(J.encode()))
    check(t is not None and t["framebad"] == 0 and t["unseen"] > 0,
          "three snaps in a restored attempt: no line contradicted, theirs unjudged (%s unseen)"
          % (t["unseen"] if t else None))


def case_round3():
    """Round 3's findings (logic, evidence, cheater lenses)."""
    L, v, J = pair(40.0, rows=3000)
    tks = tk_lines(J)
    i, w = tks[300]
    faults, t, info, _ = verdict(L, v, put_tk(J, {i: w[:8] + ["%.6f" % (float(w[8]) + 1.0)] + w[9:]}))
    check(t and 1 <= t[3] <= 3, "one line's lag 1 ms off its chain: it and its neighbour contradicted, not every later "
          "line (%s)" % info.get("angle_tick"))
    for what, und in (("one undrawn frame that sent nothing", {402}), ("every other frame undrawn", set(range(1, 9000, 2)))):
        faults, t, info, _ = verdict(*pair(144.0, rows=3000, undrawn=und))
        check(not faults and t and t[3] == 0, "144 fps, %s: no fault, nothing contradicted (%s)" % (what, info.get("angle_tick")))
    for fps in (40.0, 80.0):
        for mt in (4500.0, 7000.0):
            faults, t, info, _ = verdict(*pair(fps, rows=2000, maptime=mt))
            check(not faults and t and t[3] == 0, "%g fps, %g s into the map (cltime's float32): no fault (%s)"
                  % (fps, mt, info.get("angle_tick")))
    # cheater 1: a tkon 0/1 pair before every line, every line unaimed with its commands at `to`
    lines, to_all = [], {}
    for ln in J.split("\n"):
        if ln.startswith("tk "):
            w = ln.split(" ")
            lines += ["tkon 0 0 %s %s" % (w[3], w[2]), "tkon 0 1 %s %s" % (w[3], w[2])]
            for c in range(int(w[3]) - 1000, int(w[3]) - 1000 + int(w[4])):
                to_all[c] = float(w[13])
            ln = " ".join(w[:9] + ["0"] + w[10:])
        lines.append(ln)
    faults, t, info, _ = verdict(set_yaw(L, to_all), v, "\n".join(lines))
    check(any("(P2280)" in f for f in faults), "cheater 1: windows restarted before every line, every line unaimed: FAULT "
          "(%s)" % info.get("angle_tick"))
    # cheater 2: the journal opens at the run's last command, with no tk line: its commands count against the run
    late = "\n".join(ln for ln in J.split("\n") if not ln.startswith("tk ")).replace("tkon 0 1 1000", "tkon 0 1 3990")
    faults, t, info, _ = verdict(L, v, late)
    check(any("(P2280)" in f for f in faults), "a journal opening at the run's end: FAULT (%s)" % info.get("angle_tick"))
    cut = J.split("\n")
    k = [n for n, ln in enumerate(cut) if ln.startswith("tk ")][10]
    clean, t = at_cap(L, v, "\n".join(cut[:k + 1] + ["truncated 0 1.0"]))
    check(clean and t["unseen"] > 1000, "a journal the engine's default cap truncated after its 10th line: the rest "
          "gets the frame checks, nothing counted (%d lines, %d unseen)" % (t["frames"], t["unseen"]))
    faults, t, info, _ = verdict(set_yaw(L, {k: yaw_of(L, k) + 3.0 for k in range(100, 300, 4)}), v,
                                 "\n".join(cut[:k + 1] + ["truncated 0 1.0"]))
    check(any("(P2280)" in f for f in faults), "...one truncated there below the default cap (a lowered "
          "in_journal_maxkb, which the engine overrides on a per-tick server): FAULT (%s)" % faults[:1])
    faults, t, info, _ = verdict(L, v, "\n".join(cut[:k + 1]))
    check(any("(P2280)" in f for f in faults), "one that just stops (no end, no truncated: only an edit does that): its "
          "tail counts against the run, FAULT (%s)" % info.get("angle_tick"))
    # cheater 3: steady 100 fps (frames at the tick), every other frame relabelled lone-aimed with its command a frame
    # late, framems nudged +-0.5 ms so the chain and the summed time hold
    L3, v3, J3 = pair(99.8, rows=800, jitter=0.0)
    tks = tk_lines(J3)
    e, lied = {}, {}
    for k, (i, w) in enumerate(tks):
        c = int(w[3]) - 1000
        if 40 < c < 700 and int(w[4]) == 1 and k % 2:
            prev = tks[k - 1][1]
            e[i] = w[:6] + ["10.500000", "10.500000", "10.400000", "1", "0.000000", prev[13], w[12], w[13]]
            lied[c] = float(prev[13])
    faults, t, info, _ = verdict(set_yaw(L3, lied), v3, put_tk(J3, e))
    check(any("(P2280)" in f for f in faults) or bool(faults), "cheater 3: relabelled lone lines at 100 fps, a frame "
          "late: FAULT (%s)" % (info.get("angle_tick"),))


def case_round4():
    """Round 4's cheater lens."""
    # 1: an undrawn frame that sent nothing claimed before every batch line, its framems small
    L, v, J = pair(10.0, rows=600)
    tks, e, moved, off = tk_lines(J), {}, {}, 0
    for k, (i, w) in enumerate(tks):
        w = list(w)
        if int(w[4]) > 1 and k:
            off += 1
            fms = 0.6 * float(w[7])
            w[6] = "%.6f" % fms
            lag, n, slot = float(w[8]), int(w[4]), float(w[5])
            for kk in range(n):
                f = min(1.0, max(0.0, (fms - (lag - kk * slot)) / fms))
                moved[int(w[3]) - 1000 + kk] = lerp360(float(w[11]), float(w[13]), f)
        w[2] = str(int(w[2]) + off)
        e[i] = w
    faults, t, info, _ = verdict(set_yaw(L, moved), v, put_tk(J, e))
    check(any("(P2280)" in f for f in faults), "1: an extra undrawn frame claimed before each batch, framems 0.6 of its "
          "time: FAULT (%s)" % info.get("angle_tick"))
    # 2: off/on pairs at different commands before every tenth line
    L, v, J = pair(40.0, rows=1000)
    out, k = [], 0
    for ln in J.split("\n"):
        if ln.startswith("tk "):
            k += 1
            w = ln.split(" ")
            if k % 10 == 0:
                out += ["tkon 0 0 %d %s" % (int(w[3]) - 1, w[2]), "tkon 0 1 %s %s" % (w[3], w[2])]
        out.append(ln)
    faults, t, info, _ = verdict(L, v, "\n".join(out))
    check(any("(P2280)" in f for f in faults), "2: tick input claimed off and on again before every tenth line: FAULT (%s)"
          % info.get("angle_tick"))
    # 3: steady 100 fps; every lag raised by 5 ms (the chain kept) and every other line relabelled lone-aimed, its
    # command where that lag puts it
    L, v, J = pair(100.0, rows=800, jitter=0.0)
    tks, e, moved = tk_lines(J), {}, {}
    for k, (i, w) in enumerate(tks):
        w = list(w)
        w[8] = "%.6f" % (float(w[8]) + 5.0)
        if k % 2 and int(w[4]) == 1 and k:
            prev = tks[k - 1][1]
            w[9], w[10], w[11] = "1", "0.000000", prev[13]
            fms, lag = float(w[6]), float(w[8])
            moved[int(w[3]) - 1000] = lerp360(float(prev[13]), float(w[13]), min(1.0, max(0.0, (fms - lag) / fms)))
        e[i] = w
    faults, t, info, _ = verdict(set_yaw(L, moved), v, put_tk(J, e))
    check(any("(P2280)" in f for f in faults), "3: every lag raised 5 ms and lines relabelled at 100 fps: FAULT (%s)"
          % info.get("angle_tick"))
    # honest: truncated by the cap, opened late, never active
    L, v, J = pair(40.0, rows=1500)
    cut = J.split("\n")
    k = [n for n, ln in enumerate(cut) if ln.startswith("tk ")][300]
    clean, t = at_cap(L, v, "\n".join(cut[:k + 1] + ["truncated 0 1.0"]))
    check(clean, "honest, the journal truncated at the cap at 60%%: nothing counted (%d lines)" % t["frames"])
    faults, t, info, _ = verdict(L, v, "\n".join(cut[:k + 1] + ["truncated 0 1.0"]))
    check(any("(P2280)" in f for f in faults), "...truncated there below the default cap: FAULT (%s)"
          % info.get("angle_tick"))
    for fps, jo in ((40.0, 48), (10.0, 90), (150.0, 64)):
        faults, t, info, _ = verdict(*pair(fps, rows=1500, jopen=jo))
        check(not faults and t and t[3] == 0, "honest %g fps, the journal opened %d moves into the run: no fault, "
              "nothing contradicted (%s)" % (fps, jo, info.get("angle_tick")))
    for fps, jo in ((40.0, 120), (100.0, 150)):
        faults, t, info, _ = verdict(*pair(fps, rows=1500, jopen=jo))
        check(not faults and t and t[3] == 0, "honest %g fps, %d moves of latency before the .view and journal "
              "start together: no fault (%s)" % (fps, jo, info.get("angle_tick")))
    faults, t, info, _ = verdict(*pair(40.0, rows=1500, jopen=120, vlead=10))
    check(any("(P2280)" in f for f in faults), "40 fps, the journal opened ten frames after the .view: FAULT (%s)"
          % faults[:1])
    L, v, J = pair(150.0, rows=1500, jitter=0.05)
    never = "\n".join(ln for ln in J.split("\n") if not ln.startswith("tk ")).replace("tkon 0 1 1000", "tkon 0 0 1000")
    cut = never.split("\n")
    clean, t = at_cap(L, v, "\n".join(cut[:len(cut) * 6 // 10] + ["truncated 0 1.0"] + cut[-1:]))
    check(clean, "honest, tick input never active, the journal truncated at the cap: nothing counted")


def aim_of(w, k):
    """the reader's recomputed yaw for command k of tk line words w (CL_TickSlotCmd, the lone command eased in)"""
    n, slot, fms, lag, aimed = int(w[4]), float(w[5]), float(w[6]), float(w[8]), int(w[9])
    if aimed != 1:
        return float(w[13])
    ease = min(1.0, max(0.0, (fms - slot) / (0.5 * slot))) if n == 1 else 1.0
    f = 1.0 - ease * (1.0 - min(1.0, max(0.0, (fms - (lag - k * slot)) / fms)))
    return lerp360(float(w[11]), float(w[13]), f)


def case_round5():
    """Round 5's findings (cheater, logic lenses)."""
    import time
    # cheater 1: every aimed line whose commands start within 64 ticks after a server set turned 25 deg (to, its `v`
    # and the next line's from), each excused by the same set
    turn = lambda t: 90.0 + 0.12 * t
    L, v, J = pair(40.0, rows=900, turn=turn, snaps=(40, 120, 200), snapdeg=-60.0)
    faults, t, info, _ = verdict(L, v, J)
    check(not faults, "honest 40 fps, three teleports the server recorded: no fault (%s)" % info.get("angle_tick"))
    lines = J.split("\n")
    tks = tk_lines(J)
    snapc = [k for k, (i, w) in enumerate(tks) if w[9] == "0" and k]     # the unaimed line after each snap
    shift = set()
    for k0 in snapc:
        c0 = int(tks[k0][1][3])
        shift.update(k for k, (i, w) in enumerate(tks) if k > k0 and w[9] == "1" and c0 < int(w[3]) <= c0 + 60)
    moved = {}
    for k, (i, w) in enumerate(tks):
        w = list(w)
        if k in shift:
            w[13] = "%.6f" % (float(w[13]) + 25.0)
            if k - 1 in shift:
                w[11] = "%.6f" % (float(w[11]) + 25.0)
            j = i - 1
            while not lines[j].startswith("v "):
                j -= 1
            pv = lines[j].split(" ")
            pv[6] = "%.6f" % (float(pv[6]) + 25.0)
            lines[j] = " ".join(pv)
            lines[i] = " ".join(w)
            for kk in range(int(w[4])):
                moved[int(w[3]) - 1000 + kk] = aim_of(w, kk)
    faults, t, info, _ = verdict(set_yaw(L, moved), v, "\n".join(lines))
    check(len(shift) > 20 and any("(P2280)" in f for f in faults), "1: %d aimed lines after three server sets turned "
          "25 deg, each set explaining one: FAULT (%s)" % (len(shift), info.get("angle_tick")))
    # cheater 2: the window's first line's time raised 3 ms, its lag and every later one with it (the chain held)
    for fps in (99.5, 40.0):
        L, v, J = pair(fps, rows=900)
        tks = tk_lines(J)
        e, moved = {}, {}
        for k, (i, w) in enumerate(tks):
            w = list(w)
            if k == 0:
                w[7] = "%.6f" % (float(w[7]) + 3.0)
            w[8] = "%.6f" % (float(w[8]) + 3.0)
            e[i] = w
            for kk in range(int(w[4])):
                moved[int(w[3]) - 1000 + kk] = aim_of(w, kk)
        faults, t, info, _ = verdict(set_yaw(L, moved), v, put_tk(J, e))
        check(any("(P2280)" in f for f in faults), "2: %g fps, the first line's time and every lag raised 3 ms: FAULT "
              "(%s)" % (fps, info.get("angle_tick")))
    # cheater 3: an undrawn frame that sent nothing claimed before every batch line, framems at the new floor
    for fps in (10.0, 40.0):
        L, v, J = pair(fps, rows=900)
        tks = tk_lines(J)
        e, moved, off = {}, {}, 0
        for k, (i, w) in enumerate(tks):
            w = list(w)
            if k and int(w[4]) > 1:
                pw = tks[k - 1][1]
                floor = float(w[7]) - (float(pw[5]) * int(pw[4]) - float(pw[8]))
                off += 1
                w[6] = "%.6f" % max(floor + 0.01, float(w[7]) - float(w[5]) + 0.01)
                for kk in range(int(w[4])):
                    moved[int(w[3]) - 1000 + kk] = aim_of(w, kk)
            w[2] = str(int(w[2]) + off)
            e[i] = w
        faults, t, info, _ = verdict(set_yaw(L, moved), v, put_tk(J, e))
        check(any("(P2280)" in f for f in faults), "3: %g fps, an undrawn frame claimed before each batch: FAULT (%s)"
              % (fps, info.get("angle_tick")))
    # logic 1: one .view stamp of 10^12 (the batch-wide span read every number up to it)
    L, v, J = pair(40.0, rows=600)
    m = len(v) // 2
    p = v[m].split()
    p[1] = str(10 ** 12)
    t0 = time.time()
    faults, t, info, _ = verdict(L, v[:m] + [" ".join(p)] + v[m + 1:], None)
    check(time.time() - t0 < 60, "a .view stamp of 10^12 reads in %.1f s" % (time.time() - t0))
    # honest at the tick: 100 fps exactly (nothing at msecs == slot, then two), 99.8 (lone commands eased in)
    for fps, jit in ((100.0, 0.0), (99.8, 0.0), (100.0, 0.15), (66.0, 0.05)):
        faults, t, info, _ = verdict(*pair(fps, rows=1200, jitter=jit))
        check(not faults and t and t[1] == 0 and t[3] == 0, "honest %g fps (jitter %g): no fault, nothing contradicted "
              "(%s)" % (fps, jit, info.get("angle_tick")))


def case_round6():
    """Round 6's findings (cheater, logic, evidence lenses)."""
    # cheater 1: every other aimed line's own row deleted from the .view, its `to` and `v` turned 30 deg
    for fps in (10.0, 40.0, 60.0):
        L, v, J = pair(fps, rows=900)
        lines = J.split("\n")
        tks = tk_lines(J)
        drop, moved = set(), {}
        for k, (i, w) in enumerate(tks):
            if k % 2 or k < 4 or w[9] != "1" or k + 1 >= len(tks):
                continue
            w = list(w)
            w[13] = "%.6f" % (float(w[13]) + 30.0)
            j = i - 1
            while not lines[j].startswith("v "):
                j -= 1
            pv = lines[j].split(" ")
            pv[6] = "%.6f" % (float(pv[6]) + 30.0)
            lines[j] = " ".join(pv)
            lines[i] = " ".join(w)
            nw = list(tks[k + 1][1])
            if nw[9] == "1":
                nw[11] = w[13]
                lines[tks[k + 1][0]] = " ".join(nw)
                for kk in range(int(nw[4])):
                    moved[int(nw[3]) - 1000 + kk] = aim_of(nw, kk)
            for kk in range(int(w[4])):
                moved[int(w[3]) - 1000 + kk] = aim_of(w, kk)
            drop.add(int(w[3]) + int(w[4]))
        vv = v[:4] + [r for r in v[4:] if int(r.split()[1]) not in drop]
        faults, t, info, _ = verdict(set_yaw(L, moved), vv, "\n".join(lines))
        check(len(drop) > 10 and any("(P2280)" in f for f in faults), "1: %g fps, %d rows deleted and their lines' ends "
              "turned 30 deg: FAULT (%s)" % (fps, len(drop), info.get("angle_tick")))
    # cheater 2: the line after a server set's own aimed from the excused end (the engine leaves it unaimed)
    turn = lambda t: 90.0 + 0.12 * t
    L, v, J = pair(40.0, rows=900, turn=turn, snaps=(40, 120, 200), snapdeg=-60.0)
    tks = tk_lines(J)
    e, moved = {}, {}
    for k, (i, w) in enumerate(tks):
        if w[9] == "0" and k and k + 1 < len(tks):
            pw = tks[k - 1][1]
            w = list(w)
            w[9], w[11] = "1", "%.6f" % (float(pw[13]) + 20.0)
            pe = list(pw)
            pe[13] = w[11]
            e[tks[k - 1][0]], e[i] = pe, w
            for kk in range(int(w[4])):
                moved[int(w[3]) - 1000 + kk] = aim_of(w, kk)
            for kk in range(int(pe[4])):
                moved[int(pe[3]) - 1000 + kk] = aim_of(pe, kk)
    faults, t, info, _ = verdict(set_yaw(L, moved), v, put_tk(J, e))
    check(t and t[3] >= 3, "2: each snap line's end moved 20 deg and the next line aimed from it: contradicted (%s)"
          % info.get("angle_tick"))
    # cheater 3: an unusable tkon -- reccheck alone counts the run, not only hidcheck
    L, v, J = pair(40.0, rows=600)
    faults, t, info, _ = verdict(set_yaw(L, {k: yaw_of(L, k) + 3.0 for k in range(100, 300, 4)}), v,
                                 J.replace("tkon 0 1 1000 0", "tkon 0 1 1000"))
    check(any("cannot be read" in f for f in faults), "3: a 4-field tkon: FAULT in reccheck itself (%s)" % faults[:1])
    # honest: Wayland-style skips with turning (80 fps, a 60 Hz display: every fourth frame undrawn), a stutter after
    # an undrawn frame at 300 fps, a hidden window drawing ten frames a second while input is stopped
    faults, t, info, _ = verdict(*pair(80.0, rows=1500, undrawn=set(range(3, 4000, 4))))
    check(not faults and t and t[3] == 0, "honest 80 fps, every fourth frame undrawn: no fault, nothing contradicted "
          "(%s)" % info.get("angle_tick"))
    sched = lambda j: 30.0 if j % 97 == 50 else 1000.0 / 300.0
    faults, t, info, _ = verdict(*pair(schedule=sched, rows=2500, undrawn={j - 1 for j in range(50, 9000, 97)}))
    check(not faults and t and t[3] <= 2, "honest 300 fps, a 30 ms stutter after an undrawn frame every 97: no fault "
          "(%s)" % info.get("angle_tick"))
    faults, t, info, _ = verdict(*pair(60.0, rows=1500, stopped=set(range(200, 260)),
                                       undrawn=set(range(200, 260)) - set(range(200, 260, 6))))
    check(not faults and t and t[3] <= 1, "honest 60 fps, hidden for 1 s (a forced draw every 100 ms, WL_MayRefresh; "
          "input stopped): no fault, the edge's stall at most (%s)" % info.get("angle_tick"))


def delete_and_turn(L, v, J, pick, deg):
    """Delete the .view row each picked aimed line drew, turn its `to` and `v` by `deg` (the next line's from with it)
    and send its commands where the reader recomputes them -> (rec lines, view, journal, rows deleted)."""
    lines = J.split("\n")
    tks = tk_lines(J)
    drop, moved = set(), {}
    for k, (i, w) in enumerate(tks):
        if not pick(k, w) or k + 1 >= len(tks):
            continue
        w = list(w)
        w[13] = "%.6f" % (float(w[13]) + deg)
        j = i - 1
        while not lines[j].startswith("v "):
            j -= 1
        pv = lines[j].split(" ")
        pv[6] = "%.6f" % (float(pv[6]) + deg)
        lines[j] = " ".join(pv)
        lines[i] = " ".join(w)
        nw = list(tks[k + 1][1])
        if nw[9] == "1":
            nw[11] = w[13]
            lines[tks[k + 1][0]] = " ".join(nw)
            for kk in range(int(nw[4])):
                moved[int(nw[3]) - 1000 + kk] = aim_of(nw, kk)
        for kk in range(int(w[4])):
            moved[int(w[3]) - 1000 + kk] = aim_of(w, kk)
        drop.add(int(w[3]) + int(w[4]))
    vv = v[:4] + [r for r in v[4:] if int(r.split()[1]) not in drop]
    return set_yaw(L, moved), vv, "\n".join(lines), drop


def display_undrawn(fps, hz, jitter=0.15, n=20000):
    """the frames a display slower than the game leaves undrawn: Wayland draws the first frame after each vblank"""
    und, t, last = set(), 0.0, 0.0
    for j in range(n):
        t += 1000.0 / fps * (1.0 + jitter * math.sin(j * 2.399))
        if math.floor(t * hz / 1000.0) > math.floor(last * hz / 1000.0):
            last = t
        else:
            und.add(j)
    return und


def delete_runs(L, v, J, runs):
    """Delete the .view rows of the lines in `runs` ((first line, count) pairs), moving every aimed line in a run to
    the farther kept row's angle around it (its `v` with it, each `from` following) -> (rec lines, view, journal)."""
    rows = [(int(r.split()[1]), float(r.split()[4])) for r in v[4:]]
    stamps = [st for st, _y in rows]
    lines = J.split("\n")
    tks = tk_lines(J)
    drop = set()
    for k0, n in runs:
        run = tks[k0:k0 + n]
        ends = [int(w[3]) + int(w[4]) for _i, w in run]
        ia = bisect.bisect_left(stamps, ends[0]) - 1
        ib = bisect.bisect_right(stamps, ends[-1])
        if ia < 0 or ib >= len(rows):
            continue
        A, B = rows[ia][1], rows[ib][1]
        for k, (i, w) in enumerate(run):
            drop.add(ends[k])
            if w[9] != "1":
                continue
            w = list(w)
            far = A if abs(wrap(A - float(w[13]))) > abs(wrap(B - float(w[13]))) else B
            dy = wrap(far - float(w[13]))
            w[13] = "%.6f" % (float(w[13]) + dy)
            lines[i] = " ".join(w)
            j = i - 1
            while not lines[j].startswith("v "):
                j -= 1
            pv = lines[j].split(" ")
            pv[6] = "%.6f" % (float(pv[6]) + dy)
            lines[j] = " ".join(pv)
    tks2 = tk_lines("\n".join(lines))
    for k in range(1, len(tks2)):
        i, w = tks2[k]
        if w[9] == "1" and tks2[k - 1][1][13] != w[11]:
            w = list(w)
            w[11] = tks2[k - 1][1][13]
            lines[i] = " ".join(w)
    moved = {}
    for i, w in tk_lines("\n".join(lines)):
        for kk in range(int(w[4])):
            moved[int(w[3]) - 1000 + kk] = aim_of(w, kk)
    return set_yaw(L, moved), v[:4] + [r for r in v[4:] if int(r.split()[1]) not in drop], "\n".join(lines)


def merge_freeze(L, v, J, starts, group=4, freeze=True):
    """At each start: two groups of `group` consecutive lines each merged into one (n, framems and fmsum summed, the
    lag chained, later frame counters renumbered), their rows deleted, both ends frozen at the row before the gap --
    a turning gap claimed as long undrawn frames (a minimise) -> (rec lines, view, journal, rows deleted)."""
    lines = J.split("\n")
    tks = tk_lines(J)
    rows = [(int(r.split()[1]), float(r.split()[4])) for r in v[4:]]
    stamps = [st for st, _y in rows]
    keep, drop, shift = {}, set(), 0
    out = []
    k = 0
    pick = set()
    for s0 in starts:
        pick.update(range(s0, s0 + 2 * group))
    prevw = None
    while k < len(tks):
        i, w = tks[k]
        if k in pick and k + group <= len(tks) and all(x in pick for x in range(k, k + group)):
            grp = [list(tks[x][1]) for x in range(k, k + group)]
            for g in (grp if freeze else grp[:-1]):
                drop.add(int(g[3]) + int(g[4]))
            ia = bisect.bisect_left(stamps, int(grp[0][3]) + 1) - 1
            A = rows[ia][1] if ia >= 0 else float(grp[0][13])
            m = list(grp[-1])
            m[2] = str(int(grp[0][2]) - shift)
            m[3] = grp[0][3]
            m[4] = str(sum(int(g[4]) for g in grp))
            m[6] = "%.6f" % sum(float(g[6]) for g in grp)
            m[7] = "%.6f" % sum(float(g[7]) for g in grp)
            pl, pn, sl = float(prevw[8]), int(prevw[4]), float(prevw[5])
            m[8] = "%.6f" % (pl - pn * sl + float(m[7]))
            m[9] = "1"
            m[11] = prevw[13]
            if freeze:
                m[13] = "%.6f" % A
            shift += group - 1
            out.append((tks[k][0], m, [tks[x][0] for x in range(k + 1, k + group)]))
            prevw = m
            k += group
            continue
        w = list(w)
        w[2] = str(int(w[2]) - shift)
        if prevw is not None and w[9] == "1" and prevw[13] != w[11]:
            w[11] = prevw[13]
        out.append((i, w, []))
        prevw = w
        k += 1
    gone = set()
    for i, w, dels in out:
        lines[i] = " ".join(w)
        gone.update(dels)
    lines = [ln for n, ln in enumerate(lines) if n not in gone]
    J2 = "\n".join(lines)
    moved = {}
    for i, w in tk_lines(J2):
        for kk in range(int(w[4])):
            moved[int(w[3]) - 1000 + kk] = aim_of(w, kk)
    return set_yaw(L, moved), v[:4] + [r for r in v[4:] if int(r.split()[1]) not in drop], J2, drop


def gap_fault(t):
    """the tick rule's gap bar (_tick_report): 3 gap lines or more, and over TICK_GAP_RATE a second of the run"""
    import reccheck
    return t["gapbad"] >= reccheck.ANG_TICK_MIN and t["gapbad"] > reccheck.TICK_GAP_RATE * t["seconds"]


def case_round14():
    """Round 14's findings (cheater, logic, evidence lenses)."""
    import reccheck
    import hidcheck
    # cheater 1: a strafe pattern -- 375 ms pans at 225 deg/s, each before a 100 ms flick at 600 deg/s -- each pan's
    # frames claimed as two long undrawn lines, frozen: quick alt-tabs, but a run gets two at the stall price
    def strafe(t):
        k, r = divmod(t, 475.0)
        return 90.0 + k * (0.225 * 375.0 + 0.6 * 100.0) + (0.225 * min(r, 375.0) + 0.6 * max(0.0, r - 375.0))
    L, v, J = pair(40.0, rows=3000, turn=strafe, jitter=0.0)
    starts = tuple(range(38, 38 + 19 * 14, 19))      # each gap the frames of one pan (the period is 19 frames)
    L2, v2, J2, drop = merge_freeze(L, v, J, starts, group=7)
    tr = reccheck.tick_rule(report_rec(L2), [[float(x) for x in ln.split()] for ln in v2[4:]],
                            hidcheck.view_anchor(J2.encode()))
    check(gap_fault(tr), "1: 14 quick gaps before flicks, frames claimed long, frozen: past the gap bar (%d gap lines in "
          "%.0f s)" % (tr["gapbad"], tr["seconds"]))
    # cheater 2: every other row deleted for 16 rows either side of a 218 ms gap (free short gaps stretching the rows'
    # median): the gap still priced by length
    L, v, J = pair(40.0, rows=900, jitter=0.0)
    rows = [int(r.split()[1]) for r in v[4:]]
    mid = len(rows) // 2
    thin = set(rows[mid - 32:mid - 1:2]) | set(rows[mid + 9:mid + 41:2]) | set(rows[mid:mid + 8])
    vv = v[:4] + [r for r in v[4:] if int(r.split()[1]) not in thin]
    tr = reccheck.tick_rule(report_rec(L), [[float(x) for x in ln.split()] for ln in vv[4:]],
                            hidcheck.view_anchor(J.encode()))
    check(tr["gapbad"] >= 4, "2: a 218 ms gap with the rows near it thinned: priced by length (%d gap lines)"
          % tr["gapbad"])
    # evidence 1 / logic 1: stalls where the game slows inside (144 -> 40 fps), and stalls with heavy jitter
    sched = lambda j: 25.0 if (j % 432) in range(200, 206) else 1000.0 / 144.0
    und = {j for j in range(0, 5000) if (j % 432) in range(200, 206)}
    faults, t, info, _ = verdict(*pair(schedule=sched, rows=3000, undrawn=und))
    check(not any("(P2280)" in f for f in faults), "honest 144 fps, ten stalls the game slows to 40 fps in: no tick-rule "
          "fault (%s)" % info.get("angle_tick"))
    for fps, jit, n in ((60.0, 0.45, 5), (40.0, 0.30, 3), (25.0, 0.45, 2)):
        stalls = set()
        for s0 in range(60, 60 + 10 * int(3.0 * fps), int(3.0 * fps)):
            stalls.update(range(s0, s0 + n))
        faults, t, info, _ = verdict(*pair(fps, rows=3000, jitter=jit, undrawn=stalls))
        check(not any("(P2280)" in f for f in faults), "honest %g fps, jitter %g, ten stalls: no tick-rule fault (%s)"
              % (fps, jit, info.get("angle_tick")))


def tick_of(L, v, J):
    import reccheck
    import hidcheck
    return reccheck.tick_rule(report_rec(L), [[float(x) for x in ln.split()] for ln in v[4:]],
                              hidcheck.view_anchor(J.encode()))


def case_round18():
    """Round 18's findings (logic, evidence lenses)."""
    # evidence 1: a hold mid-attempt, its rows back a round trip after the thaw: priced by its in-run tail
    for H, T in ((1000, 2), (200, 2)):
        L, v, J = pair(144.0, rows=4000)
        L2, v2 = server_hold(L, v, 1500, H, T)
        tr = tick_of(L2, v2, J)
        check(tr["gapbad"] <= 1 and not tr["framebad"], "144 fps, a %.0f s hold mid-attempt, rows back %d commands after "
              "the thaw: its tail at most a stall (%d gap lines, %d contradicted)"
              % (H / 100.0, T, tr["gapbad"], tr["framebad"]))
    # ...a 200 ms tail (a high ping's round trip): priced by that, not the 10 s hold (the stated cost)
    L, v, J = pair(144.0, rows=4000)
    L2, v2 = server_hold(L, v, 1500, 1000, 20)
    tr = tick_of(L2, v2, J)
    check(0 < tr["gapbad"] < 10, "144 fps, a 10 s hold mid-attempt, rows back 200 ms after the thaw: priced by the "
          "tail (%d gap lines)" % tr["gapbad"])
    # logic 1: a key down from a long restoring frame on -- drawn (200 ms) or undrawn (150 ms, the next frame drawing):
    # its whole batch is an edge
    for rf, und in ((150.0, False), (200.0, False), (150.0, True), (200.0, True)):
        sched = lambda j, rf=rf: 100.0 if 200 <= j < 220 else rf if j == 220 else 25.0
        tr = tick_of(*pair(schedule=sched, rows=2400, minimised=set(range(200, 220)), undrawn={220} if und else ()))
        check(tr["gapbad"] == 0, "40 fps, a 2 s alt-tab restored by %s %.0f ms frame with a key down: an edge, free "
              "(%d gap lines)" % ("an undrawn" if und else "a drawn", rf, tr["gapbad"]))
    # ...but a key held through the middle of it still makes it live
    tr = tick_of(*pair(schedule=lambda j: 100.0 if 200 <= j < 220 else 200.0 if j == 220 else 25.0, rows=2400,
                       minimised=set(range(200, 220)), keys=lambda k, idle: True))
    check(tr["gapbad"] >= 40, "the same alt-tab with a key held throughout: charged by its length (%d)" % tr["gapbad"])


def trapezoid(V, R, P, base=90.0):
    """a strafe: yaw rate +-V deg/s, reversing over R ms, period P ms"""
    step = 0.05
    n = int(P / step)
    tab, y = [0.0], 0.0
    for k in range(n):
        x = k * step
        h = P / 2.0
        ph = x % h
        r = V if ph >= R else -V + 2.0 * V * ph / R
        y += (r if x < h else -r) * step / 1000.0
        tab.append(y)
    return lambda t: base + tab[int((t % P) / step)]


def case_round19():
    """Round 19's findings (logic lens)."""
    import time
    # logic 1: honest strafes at 300 and 144 fps on 60 Hz: frameless commands built as before held to the band
    for fps, hz, f, amp in ((300.0, 60.0, 3.0, 20.0), (300.0, 60.0, 1.5, 30.0), (144.0, 60.0, 3.0, 20.0),
                            (144.0, 60.0, 5.0, 15.0), (300.0, 75.0, 4.0, 25.0)):
        turn = lambda t, f=f, amp=amp: 90.0 + amp * math.sin(2.0 * math.pi * f * t / 1000.0)
        tr = tick_of(*pair(fps, rows=2500, turn=turn, undrawn=display_undrawn(fps, hz)))
        check(tr["pathbad"] == 0 and tr["path"] > 0, "honest %g fps on %g Hz, a %g Hz +-%g deg strafe: its frameless "
              "commands on the drawn turn (%d of %d off)" % (fps, hz, f, amp, tr["pathbad"], tr["path"]))
    # evidence 1: trapezoid strafes (a mouse's finite reversal) at 240 fps on 75 Hz
    for V, R in ((500.0, 40.0), (700.0, 30.0)):
        tr = tick_of(*pair(240.0, rows=2500, turn=trapezoid(V, R, 420.0), undrawn=display_undrawn(240.0, 75.0)))
        check(tr["pathbad"] == 0 and tr["path"] > 0, "honest 240 fps on 75 Hz, %g deg/s strafes with %g ms reversals: "
              "its frameless commands on the drawn turn (%d of %d off)" % (V, R, tr["pathbad"], tr["path"]))
    # logic 2: one long gap is read in linear time
    L, v, J = pair(40.0, rows=16000)
    v2 = v[:4] + v[4:54] + v[-50:]
    t0 = time.time()
    tick_of(L, v2, J)
    dt = time.time() - t0
    check(dt < 4.0, "16000 commands in one gap: read in %.2f s (round 19: about 12)" % dt)


def case_round19_cheater():
    """Round 19's cheater findings: built-as-before commands freed by moving the .view's tick labels, and commands the
    server leaves unnumbered."""
    import random
    rnd = random.Random(19)
    # 1: each target command's last frame labelled 5 ticks past its move (labels after it raised to stay in order),
    # its angle then anything
    L, v, J = pair(144.0, rows=2500, jitter=0.1)
    ticks = [int(l.split()[2]) - HORIZON for l in L if l.startswith("in ")]
    rows = [r.split() for r in v[4:]]
    last = {}
    for k, r in enumerate(rows):
        last[int(r[1]) - 1000] = k
    pick = sorted(c for c in last if 20 < c < len(ticks) and ticks[c] + 5 < 2400 and c % 2 == 0)   # labels stop at the end tick
    for c in pick:
        rows[last[c]][2] = str(ticks[c] + 5)
    lab = 0
    for r in rows:
        lab = max(lab, int(r[2]))
        r[2] = str(lab)
    vl = v[:4] + [" ".join(r) for r in rows]
    faults, t, info, notes = verdict(set_yaw(L, {c: yaw_of(L, c) + rnd.uniform(-90.0, 90.0) for c in pick}), vl, J)
    check(any("no drawn path" in x for x in faults), "144 fps, every other command's last frame relabelled 5 ticks on, "
          "its angle random: FAULT, joined to its own frames (%s)" % ((faults or ["no fault"])[0][:120]))
    # 2: every third in-run command unnumbered (cseq -1) and turned: the old rules count it (P1860), so BLIND
    L, v, J = pair(40.0, rows=900)
    out, k = [], 0
    for l in L:
        if l.startswith("in "):
            if 10 < k < 860 and k % 3 == 0:
                p_ = l.split(" ")
                p_[8] = "%.4f" % q(float(p_[8]) + rnd.uniform(-90.0, 90.0))
                out += ["cseq -1", " ".join(p_), "cseq %d" % (1000 + k + 1)]
                k += 1
                continue
            k += 1
        out.append(l)
    faults, t, info, notes = verdict(out, v, J)
    check(any("(P2280)" in x for x in faults), "40 fps, every third command unnumbered and turned: numbered from the "
          "count, FAULT (%s)" % info.get("angle_tick"))


def unnumber(L, picks, turn=None, lose=False, fill=False, before=False):
    """`in` rows of command indices `picks` written as the recorder writes kind 0 (`cseq -1`, then `cseq N` for the
    next numbered): turned by turn(), or repeating the move before (a fill); with `lose` the command after each (or
    `before` it) is ignored by the server (no row), so the count alone cannot place it"""
    rows = [l for l in L if l.startswith("in ")]
    out, k = [], 0
    for l in L:
        if l.startswith("in "):
            if lose and ((k + 1 in picks) if before else (k - 1 in picks)):
                k += 1
                continue
            if k in picks:
                p_ = l.split(" ")
                if fill:            # a burst's fills all repeat the last command run before it
                    src = k - 1
                    while src in picks:
                        src -= 1
                    p_[7:10] = rows[src].split(" ")[7:10]
                elif turn is not None:
                    p_[8] = "%.4f" % q(float(p_[8]) + turn())
                out += ["cseq -1", " ".join(p_), "cseq %d" % (1000 + k + (2 if lose and not before else 1))]
                k += 1
                continue
            k += 1
        out.append(l)
    return out


def case_round20_cheater():
    """Round 20's cheater finding: unnumbered commands (a client can ask a millisecond past its msec budget)."""
    import random
    rnd = random.Random(20)
    L, v, J = pair(40.0, rows=1200)
    few = set(range(30, 1150, 29))                  # 3.4%
    faults, t, info, notes = verdict(unnumber(L, few, lambda: rnd.uniform(-90.0, 90.0)), v, J)
    check(any("(P2280)" in x for x in faults), "40 fps, 3.4%% of commands unnumbered and turned: numbered from the "
          "count, FAULT (%s)" % info.get("angle_tick"))
    lost = set(range(30, 1150, 20))
    faults, t, info, notes = verdict(unnumber(L, lost, lambda: rnd.uniform(-90.0, 90.0), lose=True), v, J)
    check(any("(P2280)" in x for x in faults), "40 fps, 5%% unnumbered and turned, a number skipped after each (the "
          "count cannot place them): placed by angle and judged, FAULT (%s)" % info.get("angle_tick"))
    # honest: fills (a lost packet's lastcmd repeated), countable or not, and shortened commands with their own angle
    for name, Lx in (("fills the count places", unnumber(L, lost, fill=True)),
                     ("fills beside a lost command", unnumber(L, lost, fill=True, lose=True)),
                     ("shortened commands", unnumber(L, lost))):
        faults, t, info, notes = verdict(Lx, v, J)
        check(not any("(P2280)" in x for x in faults), "40 fps, 5%% %s: no tick-rule fault (%s)"
              % (name, info.get("angle_tick")))
    # logic r21: the budget shortens one command and ignores the next (or the one before): honest angles, placed
    for before in (False, True):
        for n_ in (5, 12):
            picks = set(range(60, 60 + 90 * n_, 90))
            faults, t, info, notes = verdict(unnumber(L, picks, lose=True, before=before), v, J)
            check(not faults, "40 fps, %d commands shortened, the one %s each ignored: placed by angle, no fault (%s)"
                  % (n_, "before" if before else "after", (faults or [info.get("angle_tick")])[0][:120]))
    # logic r20: bursts of three fills (net_drop > 2 repeats lastcmd) stay out of the old rules' clock join
    for fps, starts in ((40.0, (200, 500, 800)), (40.0, tuple(range(100, 1100, 120))), (15.0, tuple(range(100, 1100, 120)))):
        L, v, J = pair(fps, rows=1200)
        burst = set(k for s0 in starts for k in range(s0, s0 + 3))
        faults, t, info, notes = verdict(unnumber(L, burst, fill=True), v, J)
        check(not faults, "%g fps, %d bursts of three loss fills: no fault (%s)"
              % (fps, len(starts), (faults or ["none"])[0][:110]))


def case_round21_cheater():
    """Round 21's cheater findings: unnumbered runs at a run's ends, placed numbers above the tick rate, fill chains."""
    import random
    rnd = random.Random(21)
    turn = lambda: rnd.uniform(-90.0, 90.0)
    L, v, J = pair(40.0, rows=1200)
    for name, picks in (("its first 30", set(range(0, 30))), ("all from 970 to the file's end (the run ends near 1000)", set(range(970, 1200))),
                        ("all but its last 5", set(range(0, 1195)))):
        faults, t, info, notes = verdict(unnumber(L, picks, turn), v, J)
        check(any("(P2280)" in x for x in faults), "40 fps, %s commands unnumbered and turned: placed from the one "
              "numbered side, FAULT (%s)" % (name, info.get("angle_tick")))
    # above the tick rate the placed numbers reach the command rule
    L1, v1, J1 = pair(144.0, rows=2500, jitter=0.1)
    for frac, step in (("30%", 3), ("3.5%", 29)):
        faults, t, info, notes = verdict(unnumber(L1, set(range(40, 2400, step)), turn), v1, J1)
        check(bool(faults), "144 fps, %s of commands unnumbered and turned: placed and joined to their own frames, "
              "FAULT (%s)" % (frac, (faults or ["no fault"])[0][:100]))
    # a lie, then exact repeats of it (no server-numbered move behind them: no fill chain), a number skipped after
    rows = [l for l in L if l.startswith("in ")]
    out, k = [], 0
    lie = None
    for l in L:
        if l.startswith("in "):
            if k == 449 + 40:
                k += 1
                continue
            if 448 <= k < 448 + 41:
                p_ = l.split(" ")
                if lie is None:
                    lie = q(float(p_[8]) + 60.0)
                p_[8] = "%.4f" % lie
                out += ["cseq -1", " ".join(p_)]
                k += 1
                continue
            if k == 448 + 42:
                out.append("cseq %d" % (1000 + k))
            k += 1
        out.append(l)
    faults, t, info, notes = verdict(out, v, J)
    check(any("(P2280)" in x for x in faults), "40 fps, one lie and 40 exact repeats of it, a number skipped: no fill "
          "chain, FAULT (%s)" % info.get("angle_tick"))


def case_round25():
    """Round 25's findings: an earlier piece of a restored run took the recording's end as its own (its last batch read
    'after the sidecar stopped short'); a .view stopped by the client's line cap read the same."""
    import reccheck
    import hidcheck
    for fps, P in ((10.0, 300), (10.0, 600), (20.0, 300)):
        L, v, J = pair(fps, rows=1500)
        rec = report_rec(L)
        mts, yaws, pits, instart, src, ver = rec.angles
        cmds = rec.angle_cmds
        rec.angle_final = {"prior": 0}
        rec.angle_pieces = [{"start": 0, "end": P, "instart": instart, "restore": -1, "cmd": cmds[0],
                             "last_cmd": cmds[P - 1], "end_tick": mts[P - 1] - instart + 2, "tick": 0, "why": None,
                             "paused_after": False, "line": 0, "inrun": P}]
        r = reccheck.Report("piece")
        reccheck.earlier_attempts(r, rec, [[float(x) for x in ln.split()] for ln in v[4:]],
                                  hidcheck.view_anchor(J.encode()))
        check(not r.faults, "%g fps, an earlier piece of %d moves: its own end, its last batch not 'stopped short' (%s)"
              % (fps, P, (r.faults or ["none"])[0][:100]))
    L, v, J = pair(40.0, rows=3000)
    vt = v[:4] + v[4:4 + int(0.8 * (len(v) - 4))]
    tr = tick_of(L, vt, J)
    check(tr.get("short", 0) > 0, "40 fps, the .view stopping at 80%%: the moves past it count (%d)" % tr.get("short", 0))
    rec = report_rec(L)
    rec.view_capped = True
    tr = reccheck.tick_rule(rec, [[float(x) for x in ln.split()] for ln in vt[4:]], hidcheck.view_anchor(J.encode()))
    check(tr.get("short", 0) == 0 and tr["unseen"] >= 50 and tr.get("capped", 0) >= 50, "...stopped there by the "
          "client's line cap: none counted against the run, unmeasured and not cleared (%d short, %d unseen, %d past "
          "the cap)" % (tr.get("short", 0), tr["unseen"], tr.get("capped", 0)))


def case_round26():
    """Round 26's logic finding: with the floor reached only through a passing head's fills, the command rule judged a
    handful of real moves, and one miss among them was past 1%."""
    L, v, J = pair(66.0, rows=3000, schedule=lambda j: 8.0 if j % 50 == 0 else 15.0)
    a2 = []
    for ln in J.split("\n"):
        w = ln.split()
        if w and w[0] == "tk" and w[9] == "2" and w[4] == "1":
            a2.append(int(w[3]) - 1000)
    a2 = [c for c in a2 if 100 < c < 2400]
    head, miss = a2[len(a2) // 2], a2[len(a2) // 3]
    out, k = [], 0
    for l in L:
        if l.startswith("in "):
            p_ = l.split(" ")
            if k == miss:                       # a stand-in for an honest miss
                p_[8] = "%.4f" % q(float(p_[8]) + 10.0)
                l = " ".join(p_)
            out.append(l)
            if k == head:                       # a silence behind another: 120 anti-hover rows
                out += ["cseq -1"] + [l] * 120 + ["cseq %d" % (1000 + k + 1)]
            k += 1
            continue
        out.append(l)
    faults, t, info, notes = verdict(out, v, J)
    check(not any("no drawn path" in x for x in faults), "66 fps, %d built-as-before lines, one miss and 120 fills "
          "behind another: the floor reached through fills needs three bad moves (%s)"
          % (len(a2), (faults or [info.get("angle_cmd")])[0][:100]))


def case_round26_cheater():
    """Round 26's cheater finding: a .view padded to the client's line cap (blank lines, or one row repeated) read as
    capped, so the run's tail went unseen.  Blank lines are no rows; rows the client could have written (round 28: no
    test on them held for honest files) claim the cap, and the tail past it is not cleared."""
    import random
    import reccheck
    rnd = random.Random(26)
    L, v, J = pair(144.0, rows=2500)
    ticks = [int(l.split()[2]) - HORIZON for l in L if l.startswith("in ")]
    end = int([l for l in L if l.startswith("end ")][0].split()[1])
    lastin = max(k for k, t in enumerate(ticks) if t <= end)
    cut = lastin - 40
    rowsk = [r for r in v[4:] if int(r.split()[1]) - 1000 <= cut]
    lies = set_yaw(L, {c: yaw_of(L, c) + rnd.uniform(-90.0, 90.0) for c in range(cut + 1, lastin + 1)})
    n_ = reccheck.VIEW_LINE_CAP - 4 - len(rowsk)
    for how, vp in (("blank lines", v[:4] + rowsk + [""] * n_),
                    ("header keys", v[:3] + ["k%d" % k for k in range(n_)] + v[3:4] + rowsk)):
        faults, t, info, notes = verdict(lies, vp, J)
        check(any("(P2280)" in x for x in faults), "144 fps, the .view cut 40 commands early and padded to the line cap "
              "with %s: no cap, FAULT (%s)" % (how, (faults or ["no fault"])[0][:90]))
    vp = v[:4] + rowsk[:1] + [rowsk[0]] * n_ + rowsk[1:]
    faults, t, info, notes = verdict(lies, vp, J)
    check(any("line cap" in x and "not cleared" in x for x in notes) and not any("(P2280)" in x for x in faults),
          "...with its first row repeated after it: rows, so the cap; the 40 commands past it not cleared (%s)"
          % ([x[:110] for x in notes if "P2280" in x] or faults or ["nothing"])[0])
    # ...or with invented frames whose clock advances (with the journal's frame counters, round 27's cheater): the cap
    import hidcheck
    fr = [[float(x) for x in r.split()] for r in rowsk]
    t0, t1 = fr[0][0], fr[1][0]
    pad = [[t0 + (t1 - t0) * (k + 1) / 400001.0] + fr[0][1:] for k in range(400000)]
    rec = report_rec(L)
    rec.view_capped = True
    tr = reccheck.tick_rule(rec, fr[:1] + pad + fr[1:], hidcheck.view_anchor(J.encode()))
    check(tr.get("capped", 0) >= 20 and tr.get("short", 0) == 0, "...a .view claiming the cap with 400000 invented, "
          "advancing frames: the moves past it not cleared (%d past the cap, %d short)"
          % (tr.get("capped", 0), tr.get("short", 0)))


def case_round27():
    """Round 27's findings: the cap's tests on the rows' clock failed honest files (float32 ties late in a map, a clock
    restarted by a resumed run), its test on the journal failed a run with none, and a fill-reached floor counted a
    failing head's fills toward its three bad moves."""
    import reccheck
    L, v, J = pair(144.0, rows=2500)
    ticks = [int(l.split()[2]) - HORIZON for l in L if l.startswith("in ")]
    end = int([l for l in L if l.startswith("end ")][0].split()[1])
    lastin = max(k for k, t in enumerate(ticks) if t <= end)
    rowsk = [r for r in v[4:] if int(r.split()[1]) - 1000 <= lastin - 40]
    n_ = reccheck.VIEW_LINE_CAP - 4 - len(rowsk)
    r0 = rowsk[0].split(" ")
    back = " ".join(["%.4f" % (float(r0[0]) - 900.0)] + r0[1:])
    for how, vp, j in (("clock tied (float32 late in a map)", v[:4] + rowsk[:1] + [rowsk[0]] * n_ + rowsk[1:], J),
                       ("clock restarted (a resumed run)", v[:4] + [back] * n_ + rowsk, J),
                       ("no journal", v[:4] + rowsk[:1] + [rowsk[0]] * n_ + rowsk[1:], None)):
        faults, t, info, notes = verdict(L, vp, j)
        check(not any("(P2280)" in x for x in faults) and any("line cap" in x for x in notes),
              "144 fps, an honest run's .view at the line cap, %s: no fault, the moves past it not cleared (%s)"
              % (how, (faults or [x[:110] for x in notes if "line cap" in x] or ["no note"])[0][:110]))
    L, v, J = pair(66.0, rows=3000, schedule=lambda j: 8.0 if j % 50 == 0 else 15.0)
    a2 = []
    for ln in J.split("\n"):
        w = ln.split()
        if w and w[0] == "tk" and w[9] == "2" and w[4] == "1":
            a2.append(int(w[3]) - 1000)
    a2 = [c for c in a2 if 100 < c < 2400]
    head, miss = a2[len(a2) // 2], a2[len(a2) // 3]
    out, k = [], 0
    for l in L:
        if l.startswith("in "):
            p_ = l.split(" ")
            if k == miss:                       # an honest miss, then a lost packet's two fills repeating it
                p_[8] = "%.4f" % q(float(p_[8]) + 10.0)
                l = " ".join(p_)
                out += [l, "cseq -1", l, l, "cseq %d" % (1000 + k + 1)]
                k += 1
                continue
            out.append(l)
            if k == head:
                out += ["cseq -1"] + [l] * 120 + ["cseq %d" % (1000 + k + 1)]
            k += 1
            continue
        out.append(l)
    faults, t, info, notes = verdict(out, v, J)
    check(not any("no drawn path" in x for x in faults), "66 fps, the floor reached through fills, one miss with two "
          "fills behind it: one failing move, not three (%s)" % (faults or [info.get("angle_cmd")])[0][:110])


def case_round28_cheater():
    """Round 28's cheater findings: a .view cut short and padded to the cap with rows shorter than the client writes,
    or with ghost lines, read capped, its tail only not cleared; and the fill-reached floor's three failing moves counted
    a lie its fills held once."""
    import random
    import reccheck
    rnd = random.Random(28)
    L, v, J = pair(144.0, rows=2500)
    ticks = [int(l.split()[2]) - HORIZON for l in L if l.startswith("in ")]
    end = int([l for l in L if l.startswith("end ")][0].split()[1])
    lastin = max(k for k, t in enumerate(ticks) if t <= end)
    rowsk = [r for r in v[4:] if int(r.split()[1]) - 1000 <= lastin - 40]
    lies = set_yaw(L, {c: yaw_of(L, c) + rnd.uniform(-90.0, 90.0) for c in range(lastin - 24, lastin + 1)})
    n_ = reccheck.VIEW_LINE_CAP - 4 - len(rowsk)
    for how, pad in (("14-byte rows before the run", ["0 999 0 0 0 0"] * n_),
                     ("ghost lines", ["ghost %d 0 0" % (1 - k % 2) for k in range(n_)])):
        faults, t, info, notes = verdict(lies, v[:4] + pad + rowsk, J)
        check(any("stopped short" in x for x in faults), "144 fps, the .view cut 40 commands early, the last 25 lies, "
              "padded to the cap with %s: no cap, FAULT (%s)" % (how, (faults or ["no fault"])[0][:90]))
    L, v, J = pair(144.0, rows=1150)       # under 100 joined: the floor reached through the honest heads' fills
    ins = [k for k, l in enumerate(L) if l.startswith("in ")]
    B = 20
    heads = list(range(10, len(ins) - B - 10, B))
    for nl in (0, 2):
        liars = set(heads[1:1 + nl * 2:2])
        out = list(L)
        for h in heads:
            hp = out[ins[h]].split(" ")
            if h in liars:
                hp[8] = "%.4f" % q(float(hp[8]) + rnd.uniform(-90.0, 90.0))
            out[ins[h]] = " ".join(hp)
            for j in range(h + 1, h + B):
                p_ = out[ins[j]].split(" ")
                p_[7], p_[8] = hp[7], hp[8]
                out[ins[j]] = " ".join(p_)
        for h in heads:
            out[ins[h + 1]] = "cseq -1\n" + out[ins[h + 1]]
            out[ins[h + B]] = "cseq %d\n" % (1000 + h + B) + out[ins[h + B]]
        out = "\n".join(out).split("\n")
        faults, t, info, notes = verdict(out, v, J)
        if nl:
            check(any("no drawn path" in x for x in faults), "144 fps, blocks of a head and %d fills, %d heads lying "
                  "and held by their fills: FAULT (%s)" % (B - 1, nl, (faults or [info.get("angle_cmd")])[0][:110]))
        else:
            check(not any("no drawn path" in x for x in faults), "144 fps, blocks of an honest head and %d fills: no "
                  "command-rule fault (%s)" % (B - 1, (faults or [info.get("angle_cmd")])[0][:110]))

def case_round29():
    """Round 29's logic finding: ghost lines the recording has no window for (a predicted ghost the server refused, an
    abandoned attempt's edges) put an honest capped .view under a cap counted to the recording's ghost edges.  The cap
    is now its buffer lines in the client's bytes, which no upload route takes."""
    import os
    import re
    import reccheck
    L, v, J = pair(144.0, rows=2500)
    ticks = [int(l.split()[2]) - HORIZON for l in L if l.startswith("in ")]
    end = int([l for l in L if l.startswith("end ")][0].split()[1])
    lastin = max(k for k, t in enumerate(ticks) if t <= end)
    rowsk = [r for r in v[4:] if int(r.split()[1]) - 1000 <= lastin - 40]
    r0 = rowsk[0].split(" ")
    gl = ["ghost %d %s %s" % (1 - k % 2, r0[0], r0[2]) for k in range(8)]
    n_ = reccheck.VIEW_LINE_CAP - 4 - len(rowsk) - len(gl)
    vp = v[:4] + rowsk[:1] + [rowsk[0]] * (n_ // 2) + gl + [rowsk[0]] * (n_ - n_ // 2) + rowsk[1:]
    faults, t, info, notes = verdict(L, vp, J)
    check(not any("(P2280)" in x for x in faults) and any("line cap" in x for x in notes),
          "144 fps, an honest .view at the line cap with four ghost pairs the recording has no window for: no fault, "
          "the moves past it not cleared (%s)" % (faults or [x[:110] for x in notes if "line cap" in x] or ["no note"])[0])
    path = os.path.join(os.path.dirname(os.path.abspath(reccheck.__file__)), "..", "surfd", "hidupload.py")
    m = re.search(r"^MAX_VIEW = ([0-9][0-9 ]*(?:\*[0-9 ]+)*)\s*(?:#.*)?$", open(path).read(), re.M) \
        if os.path.exists(path) else None
    mv = 1
    for x in (m.group(1).split("*") if m else ()):
        mv *= int(x)
    check(m is not None and reccheck.VIEW_CAP_BYTES > max(mv + 1024, 8000000), "a capped .view (%d bytes at least) "
          "passes neither MAX_VIEW (%s) nor sv_uploadmax's default (8000000, engine sv_main.c)"
          % (reccheck.VIEW_CAP_BYTES, "%d, surfd/hidupload.py" % mv if m else "not read from surfd/hidupload.py beside tools"))

def case_round25_cheater():
    """Round 25's cheater finding: fills behind honest heads (unseen) starved the command rule below its 100-move floor,
    so numbered lies above the tick rate went unjudged."""
    import random
    rnd = random.Random(25)
    L, v, J = pair(144.0, rows=2500)
    rows = [l for l in L if l.startswith("in ")]
    out, k = [], 0
    for l in L:
        if l.startswith("in "):
            b = k % 8
            p_ = l.split(" ")
            if 1 <= b <= 6 and k > 8:          # fills of the block's honest head
                p_[7:10] = rows[k - b].split(" ")[7:10]
                out += ["cseq -1", " ".join(p_)]
                k += 1
                continue
            if b == 7 and k > 8:               # a numbered lie with nothing behind it
                p_[8] = "%.4f" % q(float(p_[8]) + rnd.uniform(-90.0, 90.0))
                out += ["cseq %d" % (1000 + k), " ".join(p_)]
                k += 1
                continue
            if b == 0 and k > 8:
                out.append("cseq %d" % (1000 + k))
            k += 1
        out.append(l)
    faults, t, info, notes = verdict(out, v, J)
    check(bool(faults), "144 fps, blocks of an honest head, six fills of it and a numbered lie: the fills count toward "
          "the command rule's floor, FAULT (%s)" % (faults or ["no fault"])[0][:110])


def case_round24():
    """Round 24's logic finding: fills shared a passing head's verdict too, and fills outside the run: both thinned the
    bars (three lies hidden by 499 anti-hover rows after the finish, or 500 mid-run)."""
    for where in ("after the finish", "mid-run"):
        L, v, J = pair(40.0, rows=3000, jitter=0.0)
        lies = set(range(400, 1300, 300))       # three: the bar's least
        out, k, headrow = [], 0, None
        for l in L:
            if l.startswith("in "):
                p_ = l.split(" ")
                if k in lies:
                    p_[8] = "%.4f" % q(float(p_[8]) + 2.0)
                    l = " ".join(p_)
                if where == "after the finish":
                    if k == 2500:
                        headrow = p_
                    if 2500 < k <= 2999:        # past the end tick, each at its own tick: the head's angles
                        p_[7:10] = headrow[7:10]
                        l = " ".join(p_)
                        if k == 2501:
                            out.append("cseq -1")
                elif k == 1600:                 # a silence: 500 anti-hover rows repeating move 1600 at its tick
                    out.append(l)
                    out += ["cseq -1"] + [" ".join(p_)] * 500 + ["cseq %d" % (1000 + k + 1)]
                    k += 1
                    continue
                k += 1
            out.append(l)
        faults, t, info, notes = verdict(out, v, J)
        check(any("(P2280)" in x for x in faults), "40 fps, three lies of 2 deg and 500 fills of an honest move %s: "
              "the fills thin no bar, FAULT (%s)" % (where, info.get("angle_tick")))


def case_round23():
    """Round 23's logic finding: placement ranked numbers by raw angle, but a command built as before sits up to a degree
    off its `to` (an aimed neighbour is held to 0.02): near the tick rate it landed on the aimed number."""
    for fps in (95.0, 105.0):
        for off in (0.3, 0.9):
            L, v, J = pair(fps, rows=1500, jitter=0.15, turn=lambda t: 90.0 + 0.05 * t)
            aim = {}
            for ln in J.split("\n"):
                w = ln.split()
                if w and w[0] == "tk":
                    for c in range(int(w[3]), int(w[3]) + int(w[4])):
                        aim[c] = int(w[9])
            picks = [c - 1000 for c in sorted(aim) if aim[c] == 2 and 100 < c - 1000 < 1400][::40][:8]
            out, k = [], 0
            for l in L:
                if l.startswith("in "):
                    if k - 1 in picks:      # the command after each, ignored by the budget
                        k += 1
                        continue
                    if k in picks:          # shortened: unnumbered, its angle a built-as-before spread off `to`
                        p_ = l.split(" ")
                        p_[8] = "%.4f" % q(float(p_[8]) + off)
                        out += ["cseq -1", " ".join(p_), "cseq %d" % (1000 + k + 2)]
                        k += 1
                        continue
                    k += 1
                out.append(l)
            tr = tick_of(out, v, J)
            check(tr["bad"] == 0, "%g fps, 8 shortened built-as-before commands %.1f deg off `to`, the next ignored: "
                  "placed on their own numbers (%d off a tk angle)" % (fps, off, tr["bad"]))


def case_round22():
    """Round 22's logic finding: fills repeat the last command the server received -- which may have run shortened
    (unnumbered) or been ignored (no row) -- so a chain is judged by its first move."""
    L, v, J = pair(40.0, rows=1200)
    rows = [l for l in L if l.startswith("in ")]
    for kind in ("shortened", "ignored"):
        for nf in (2, 3):
            out, k, fills = [], 0, {}
            starts = (200, 500, 800)
            for s0 in starts:           # s0: shortened or ignored; s0+1..s0+nf: fills of it (their commands lost)
                fills.update({s0 + d: s0 for d in range(1, nf + 1)})
            for l in L:
                if l.startswith("in "):
                    if k in starts:
                        if kind == "shortened":
                            out += ["cseq -1", l]
                        k += 1
                        continue
                    if k in fills:
                        p_ = l.split(" ")
                        p_[7:10] = rows[fills[k]].split(" ")[7:10]
                        out += ["cseq -1", " ".join(p_)]
                        k += 1
                        continue
                    if k - 1 in fills or (kind == "ignored" and k - 1 in starts):
                        out.append("cseq %d" % (1000 + k))
                    k += 1
                out.append(l)
            faults, t, info, notes = verdict(out, v, J)
            check(not faults, "40 fps, 3 commands %s, each followed by %d fills of it: no fault (%s)"
                  % (kind, nf, (faults or [info.get("angle_tick")])[0][:120]))


def case_round24_cheater():
    """Round 24's cheater findings: a .view stopping short of the recording left the run's last commands held by
    nothing; fills behind a server set's (unheld) line inherited its good verdict."""
    import random
    rnd = random.Random(24)
    L, v, J = pair(40.0, rows=1200)
    ticks = [int(l.split()[2]) - HORIZON for l in L if l.startswith("in ")]
    end = int([l for l in L if l.startswith("end ")][0].split()[1])
    lastin = max(k for k, t in enumerate(ticks) if t <= end)
    cut = lastin - 60
    vt = v[:4] + [r for r in v[4:] if int(r.split()[1]) - 1000 <= cut]
    tr = tick_of(L, vt, J)
    check(tr.get("short", 0) >= 40, "40 fps, the .view stopping 60 commands before the recording's end: those moves "
          "count against the run (%d)" % tr.get("short", 0))
    faults, t, info, notes = verdict(set_yaw(L, {c: yaw_of(L, c) + rnd.uniform(-60.0, 60.0)
                                               for c in range(cut + 1, lastin + 1)}), vt, J)
    check(any("(P2280)" in x for x in faults), "...and their angles turned: FAULT (%s)" % info.get("angle_tick"))
    tr = tick_of(L, v, J)
    check(tr.get("short", 0) == 0, "the honest .view, reaching the end: none counted (%d)" % tr.get("short", 0))
    # fills behind a server set's line: that line is not held, so they are contradicted lines
    L, v, J = pair(40.0, rows=1500, turn=lambda t: 90.0 + 0.12 * t, snaps=(400, 900), snapdeg=-60.0)
    sets = [int(l.split()[3]) for l in L if l.startswith("angleop ")]
    rows = [l for l in L if l.startswith("in ")]
    fills = {}
    for c in sets:
        fills.update({c + d: c for d in range(1, 101)})
    out, k = [], 0
    for l in L:
        if l.startswith("in "):
            if k in fills:
                p_ = l.split(" ")
                p_[7:10] = rows[fills[k]].split(" ")[7:10]
                out += ["cseq -1", " ".join(p_)]
                k += 1
                continue
            if k - 1 in fills and k not in fills:
                out.append("cseq %d" % (1000 + k))
            k += 1
        out.append(l)
    tr = tick_of(out, v, J)
    check(tr["framebad"] >= 90, "40 fps, 100 fills behind each of two server sets' lines: contradicted lines where the "
          "set's line was excused (%d)" % tr["framebad"])


def case_round23_cheater():
    """Round 23's cheater finding: a numbered command turned, then held by exact unnumbered repeats (fills behind a
    server-numbered head were free whatever that head's verdict)."""
    for fps, heads, nf in ((40.0, 2, 60), (40.0, 2, 140), (144.0, 3, 75)):
        L, v, J = pair(fps, rows=1200 if fps == 40.0 else 2500)
        starts = [200 + i * (nf + 100) for i in range(heads)]
        out, k, lie = [], 0, None
        for l in L:
            if l.startswith("in "):
                p_ = l.split(" ")
                s0 = next((s_ for s_ in starts if s_ <= k <= s_ + nf), None)
                if s0 == k:
                    lie = q(float(p_[8]) + 40.0)
                    p_[8] = "%.4f" % lie
                    out.append(" ".join(p_))
                    k += 1
                    continue
                if s0 is not None:
                    p_[8] = "%.4f" % lie
                    out += ["cseq -1", " ".join(p_)]
                    k += 1
                    continue
                if any(k == s_ + nf + 1 for s_ in starts):
                    out.append("cseq %d" % (1000 + k))
                k += 1
            out.append(l)
        faults, t, info, notes = verdict(out, v, J)
        check(bool(faults), "%g fps, %d numbered commands turned 40 deg, each held by %d exact unnumbered repeats: the "
              "repeats share the head's verdict, FAULT (%s)" % (fps, heads, nf, (faults or ["no fault"])[0][:110]))


def case_round22_cheater():
    """Round 22's cheater finding: at a recording's end the placement slack reached journal numbers past its last move
    (the client journals on after the finish), so the run's last commands could take any angle."""
    import random
    rnd = random.Random(22)
    L, v, J = pair(40.0, rows=1200)
    ticks = [int(l.split()[2]) - HORIZON for l in L if l.startswith("in ")]
    end = int([l for l in L if l.startswith("end ")][0].split()[1])
    lastin = max(k for k, t in enumerate(ticks) if t <= end)
    keep = lastin + 1                       # the .rec stops at the run's last move; the journal runs on
    picks = set(range(lastin - 19, keep))
    lie = q(float([l for l in L if l.startswith("in ")][lastin].split()[8]) + 60.0)
    out, k = [], 0
    for l in L:
        if l.startswith("in "):
            if k >= keep:
                k += 1
                continue
            if k in picks:
                p_ = l.split(" ")
                p_[8] = "%.4f" % lie
                out += ["cseq -1", " ".join(p_)]
                k += 1
                continue
            k += 1
        out.append(l)
    # ...the journal past the finish turned to the lie's angle (its chain kept), the .view ending at the finish
    jl, first = J.split("\n"), True
    for n_, ln in enumerate(jl):
        w = ln.split(" ")
        if w[0] == "tk" and int(w[3]) - 1000 >= keep:
            if not first:
                w[11] = "%.6f" % wrap(lie)
            w[13] = "%.6f" % wrap(lie)
            first = False
            jl[n_] = " ".join(w)
    J2 = "\n".join(jl)
    v2 = v[:4] + [r for r in v[4:] if int(r.split()[1]) - 1000 <= keep]
    tr = tick_of(out, v2, J2)
    check(tr["bad"] + tr["framebad"] >= 15, "40 fps, the run's last 20 commands unnumbered and turned to one angle, "
          "the journal (turned to it) running on past them: placed at their count and judged there (%d off their tk "
          "angle, %d contradicted)" % (tr["bad"], tr["framebad"]))


def server_hold(L, v, h, H, T):
    """A TF_FROZEN hold over commands h..h+H-1 (the server writes no `in` row for them: a `hold` record, the run clock
    stopped, `holdclock 1`) whose .view rows stop until T commands after it (the client sees the thaw a round trip
    late) -> (rec lines, view)."""
    out, k = [], 0
    mt = {}
    for l in L:
        if l.startswith("in "):
            mt[k] = int(l.split()[2])
            k += 1
    frozen = mt[h + H] - mt[h - 1] - 1
    k = 0
    for l in L:
        if l == "begin":
            out.append("holdclock 1")
        if l.startswith("in "):
            if h <= k < h + H:
                k += 1
                continue
            if k == h + H:
                out.append("hold %d %d" % (mt[k], frozen))
                out.append("cseq %d" % (1000 + k))
            k += 1
        out.append(l)
    return out, v[:4] + [r for r in v[4:] if not h <= int(r.split()[1]) - 1000 < h + H + T]


def case_round18_cheater():
    """Round 18's cheater finding: above the tick rate every line is built as before; a command whose rows are deleted
    (frameless to the old rules) could carry any angle."""
    import random
    rnd = random.Random(18)
    for fps in (144.0, 250.0):
        L, v, J = pair(fps, rows=3000, jitter=0.1)
        stamps = sorted({int(r.split()[1]) - 1000 for r in v[4:]})
        pick = {c for c in stamps[20:-20:2] if c < 3000}
        vt = v[:4] + [r for r in v[4:] if int(r.split()[1]) - 1000 not in pick]
        faults, t, info, _ = verdict(L, vt, J)
        check(not any("(P2280)" in f for f in faults), "%g fps, every other command's rows deleted, angles honest: no "
              "tick-rule fault (%s)" % (fps, info.get("angle_tick")))
        for name, turn in (("40 deg", lambda: 40.0), ("random", lambda: rnd.uniform(-90.0, 90.0))):
            Ll = set_yaw(L, {c: yaw_of(L, c) + turn() for c in pick})
            faults, t, info, _ = verdict(Ll, vt, J)
            check(any("(P2280)" in f for f in faults), "%g fps, every other command's rows deleted and its angle turned "
                  "%s: FAULT (%s)" % (fps, name, info.get("angle_tick")))
        # every third, 40 deg
        pick3 = {c for c in stamps[20:-20:3] if c < 3000}
        v3 = v[:4] + [r for r in v[4:] if int(r.split()[1]) - 1000 not in pick3]
        faults, t, info, _ = verdict(set_yaw(L, {c: yaw_of(L, c) + 40.0 for c in pick3}), v3, J)
        check(any("(P2280)" in f for f in faults), "%g fps, every third command frameless and turned 40 deg: FAULT (%s)"
              % (fps, info.get("angle_tick")))


def case_round17():
    """Round 17's findings (logic, cheater, evidence lenses)."""
    import reccheck
    import hidcheck
    # logic 1 / evidence 1: alt-tabs past two -- keys let go, so the moves carry nothing: free, however many
    starts = (200, 500, 800, 1100, 1400)
    sched = lambda j: 100.0 if any(s0 <= j < s0 + 20 for s0 in starts) else 25.0
    mins = set()
    for s0 in starts:
        mins.update(range(s0, s0 + 20))
    idle5 = set()
    simulate(5200, sched, None, (), 0.0, (), 0, mins, 2, (), idle5)
    restore = {k for k in range(5200) if k not in idle5 and any(k - d in idle5 for d in range(1, 4))}
    tr = tick_of(*pair(schedule=sched, rows=5200, minimised=mins, keys=lambda k, idle: not idle and k not in restore))
    check(tr["gapbad"] == 0, "40 fps, five 2 s alt-tabs in a ~55 s run, keys back after the restoring frame drew: no "
          "gap lines (%d)" % tr["gapbad"])
    # ...the restoring frame's batch carrying input (a key down as focus came back): two free, then three lines each
    tr = tick_of(*pair(schedule=sched, rows=5200, minimised=mins))
    check(tr["gapbad"] == 9, "40 fps, five 2 s alt-tabs each restored with a key down: the last three three lines "
          "each (%d)" % tr["gapbad"])
    # ...a key held into the first frames minimised (focus went late): two free, the third three lines
    mins3 = set().union(*[range(s0, s0 + 20) for s0 in starts[:3]])
    idle0 = set()
    simulate(4300, sched, None, (), 0.0, (), 0, mins3, 2, (), idle0)
    edge = {k for k in idle0 if any(k - d not in idle0 for d in range(1, 7))}
    L, v, J = pair(schedule=sched, rows=4300, minimised=mins3,
                   keys=lambda k, idle: (not idle and k not in restore) or k in edge)
    tr = tick_of(L, v, J)
    check(tr["gapbad"] == 3, "40 fps, three 2 s alt-tabs each with a key held 60 ms into it: the third three lines "
          "(%d)" % tr["gapbad"])
    # ...a key held through it (no backend lets a key stay down unfocused): charged by its length
    L, v, J = pair(schedule=sched, rows=4300, minimised=set(range(200, 220)), keys=lambda k, idle: True)
    tr = tick_of(L, v, J)
    check(tr["gapbad"] >= 40, "a 2 s still gap whose moves strafe throughout: charged by its length (%d gap lines)"
          % tr["gapbad"])
    # cheater 1: two still gaps of 8 s, strafe cycles deleted whole, their lines held 50 deg off: the moves strafe
    strafe = lambda t: 90.0 + 30.0 * math.sin(2.0 * math.pi * t / 425.0)
    L, v, J = pair(40.0, rows=2000, turn=strafe, jitter=0.0)
    L2, v2, J2, drop = merge_freeze(L, v, J, tuple(range(17, 17 + 322, 14)) + tuple(range(476, 476 + 322, 14)),
                                    group=7)
    tr = tick_of(L2, v2, J2)
    check(gap_fault(tr), "cheater 1: two 8 s strafe stretches deleted and claimed as minimises: charged (%d gap lines "
          "in %.0f s)" % (tr["gapbad"], tr["seconds"]))
    # cheater 2: every other row deleted (free at 40 fps): the run's frame is still 40 fps's
    L, v, J = pair(40.0, rows=2000, jitter=0.0)
    vt = v[:4] + [r for i, r in enumerate(v[4:]) if i % 2 == 0]
    tr = tick_of(L, vt, J)
    check(abs(tr.get("runframe", 0) - 25.0) < 1.0, "cheater 2: 40 fps with every other row deleted: the run's frame "
          "is 25 ms (%.2f)" % tr.get("runframe", 0))
    # ...and with 2 s claimed at 10 fps (lines of four frames) beside the thinning
    L2, v2, J2, _d = merge_freeze(L, vt, J, tuple(range(100, 260, 8)), group=4, freeze=False)
    tr = tick_of(L2, v2, J2)
    check(tr.get("runframe", 100) < 30.0, "cheater 2: thinned, 2 s claimed at 10 fps: the run's frame stays 40 fps's "
          "(%.2f ms)" % tr.get("runframe", 0))
    # ...the attack whole: thinned, 4 s claimed at 10 fps, then 14 gaps of ~375 ms frozen (round 17: 14 lines, no fault)
    L, v, J = pair(40.0, rows=3000, jitter=0.0, turn=lambda t: 90.0 + 0.12 * t)
    vt = v[:4] + [r for i, r in enumerate(v[4:]) if i % 2 == 0]
    L2, v2, J2, _d = merge_freeze(L, vt, J, tuple(range(60, 220, 8)), group=4, freeze=False)
    L3, v3, J3, _d = merge_freeze(L2, v2, J2, tuple(range(300, 300 + 14 * 50, 50)), group=6)
    tr = tick_of(L3, v3, J3)
    check(gap_fault(tr), "cheater 2: thinned, 4 s claimed at 10 fps, 14 frozen ~375 ms gaps: charged (%d gap lines in "
          "%.0f s)" % (tr["gapbad"], tr["seconds"]))
    # ...144 fps on a 60 Hz display (two frames in three undrawn) with 2 s claimed at 10 fps: the run's frame is 144 fps's
    L, v, J = pair(144.0, rows=3000, jitter=0.0, undrawn={j for j in range(20000) if j % 12 not in (0, 5, 10)})
    L2, v2, J2, _d = merge_freeze(L, v, J, tuple(range(100, 400, 15)), group=14, freeze=False)
    tr = tick_of(L2, v2, J2)
    check(tr.get("runframe", 100) < 10.0, "cheater 2: 144 fps on 60 Hz, 2 s claimed at 10 fps: the run's frame stays "
          "144 fps's (%.2f ms)" % tr.get("runframe", 0))
    # a gap whose commands the server excluded from the run (a hold, a ghost window): no price
    L, v, J = pair(40.0, rows=1500)
    rows = [int(r.split()[1]) for r in v[4:]]
    drop = set(rows[200:280])           # 2 s of rows
    vv = v[:4] + [r for r in v[4:] if int(r.split()[1]) not in drop]
    rec = report_rec(L)
    mts, _y, _p, instart, _s, _v = rec.angles
    c0, c1 = rows[199] - 1000, rows[280] - 1000
    rec.angle_ghosts = [(mts[c0] - instart, mts[c1] - instart)]
    tr = reccheck.tick_rule(rec, [[float(x) for x in ln.split()] for ln in vv[4:]], hidcheck.view_anchor(J.encode()))
    check(tr["gapbad"] == 0, "a 2 s gap of moves the server left out of the run: no gap lines (%d)" % tr["gapbad"])


def case_round16():
    """Round 16's findings (cheater, logic lenses)."""
    import reccheck
    import hidcheck
    # cheater 1: whole strafe cycles deleted (rows either side at the same angle: "still"), each claimed as two long
    # undrawn lines frozen near the row before -- two a run are free, the rest charged by length
    strafe = lambda t: 90.0 + 30.0 * math.sin(2.0 * math.pi * t / 425.0)
    L, v, J = pair(40.0, rows=3000, turn=strafe, jitter=0.0)
    L2, v2, J2, drop = merge_freeze(L, v, J, tuple(range(40, 40 + 34 * 20, 34)), group=8)
    tr = reccheck.tick_rule(report_rec(L2), [[float(x) for x in ln.split()] for ln in v2[4:]],
                            hidcheck.view_anchor(J2.encode()))
    check(gap_fault(tr), "1: 20 strafe cycles deleted whole and claimed as a minimise: past two, charged (%d gap lines "
          "in %.0f s)" % (tr["gapbad"], tr["seconds"]))
    # logic 1: compositor stalls at 12 and 15 fps (one undrawn frame each): a line each
    for fps in (12.0, 15.0):
        stalls = set(range(30, 30 + 10 * int(3 * fps), int(3 * fps)))
        faults, t, info, _ = verdict(*pair(fps, rows=1500, undrawn=stalls))
        check(not any("(P2280)" in f for f in faults), "honest %g fps, ten stalls: no tick-rule fault (%s)"
              % (fps, info.get("angle_tick")))


def case_round15():
    """Round 15's findings (cheater, logic lenses)."""
    import reccheck
    import hidcheck
    # cheater 1: the run claimed at 10 fps (four frames to each drawn line), and a gap of 150 ms undrawn lines frozen
    turn = lambda t: 90.0 + 0.12 * t
    L, v, J = pair(40.0, rows=1500, turn=turn, jitter=0.0)
    # (claimed around the gaps only: a run claimed at 10 fps throughout is an honest 10 fps run's price, its every
    # command pinned to that interpolation -- the stated residual)
    L2, v2, J2, _d = merge_freeze(L, v, J, tuple(range(100, 260, 8)), group=4, freeze=False)
    L3, v3, J3, drop = merge_freeze(L2, v2, J2, (104, 112, 120, 128), group=1)     # inside the claimed stretch
    tr = reccheck.tick_rule(report_rec(L3), [[float(x) for x in ln.split()] for ln in v3[4:]],
                            hidcheck.view_anchor(J3.encode()))
    check(gap_fault(tr), "1: the run claimed at 10 fps around four frozen gaps: priced against at most a display "
          "period (two as quick alt-tabs, the rest dearer), past the gap bar (%d gap lines in %.0f s)"
          % (tr["gapbad"], tr["seconds"]))
    # logic 1: the run's frame -- every other frame undrawn at 144 fps: still the 144 fps frame
    L, v, J = pair(144.0, rows=1500, jitter=0.0, undrawn=set(range(1, 9000, 2)))
    tr = reccheck.tick_rule(report_rec(L), [[float(x) for x in ln.split()] for ln in v[4:]],
                            hidcheck.view_anchor(J.encode()))
    check(abs(tr.get("runframe", 0) - 1000.0 / 144) < 1.0, "logic 1: 144 fps, every other frame undrawn: the run's "
          "frame is 144 fps's (%.2f ms)" % tr.get("runframe", 0))


def case_round13():
    """Round 13's findings (cheater, logic lenses)."""
    # cheater 1: three ~417 ms gaps a kept row apart at 60 fps, each 24 frames claimed as two undrawn lines, frozen
    L, v, J = pair(60.0, rows=1500)
    L2, v2, J2, drop = merge_freeze(L, v, J, (80, 105, 130), group=12)
    faults, t, info, _ = verdict(L2, v2, J2)
    check(any("(P2280)" in f for f in faults), "1: three adjacent ~417 ms gaps claimed as long undrawn lines, frozen: "
          "FAULT (%s)" % info.get("angle_tick"))
    # cheater 2: quick gaps -- 250 ms at 40 fps and 267 ms at 60 fps, frames claimed as two long lines each, frozen
    for fps, starts, group in ((40.0, (40, 120), 5), (60.0, (60, 160, 260), 8)):
        L, v, J = pair(fps, rows=900 if fps == 40.0 else 1100, turn=lambda t: 90.0 + 0.12 * t)
        L2, v2, J2, drop = merge_freeze(L, v, J, starts, group=group)
        import reccheck
        import hidcheck
        tr = reccheck.tick_rule(report_rec(L2), [[float(x) for x in ln.split()] for ln in v2[4:]],
                                hidcheck.view_anchor(J2.encode()))
        check(tr["gapbad"] >= 4 * len(starts) and gap_fault(tr), "2: %g fps, %d quick gaps claimed as long undrawn "
              "lines, frozen: charged by length, past the gap bar (%d gap lines in %.0f s)"
              % (fps, len(starts), tr["gapbad"], tr["seconds"]))


def case_round13_evidence():
    """Round 13's evidence lens: several server sets in one minimise, each row with the view's real target."""
    for nsets in (1, 2, 3):
        start, n = 300, 30
        sch = lambda j: 100.0 if start <= j <= start + n else 1000.0 / 144.0
        snaps = tuple(start + 5 + 8 * k for k in range(nsets))
        faults, t, info, _ = verdict(*pair(schedule=sch, rows=1000, minimised=set(range(start, start + n)), snaps=snaps,
                                           snapdeg=-70.0))
        check(not faults and t and t[3] == 0, "144 fps, %d teleport(s) in a 3 s minimise, a 10 s run: no fault, nothing "
              "contradicted (%s)" % (nsets, info.get("angle_tick")))


def case_round12():
    """Round 12's findings (cheater, logic, evidence lenses)."""
    import reccheck
    import hidcheck
    # cheater 1: a 2.25 s gap of deleted rows, and the .view's clock stretched by one row 200 s later
    L, v, J = pair(40.0, rows=1500)
    L2, v2, J2 = delete_runs(L, v, J, ((20, 90),))
    last = v2[-1].split()
    v3 = v2 + ["%.4f %s %s %s %s 0" % (float(last[0]) + 200.0, last[1], last[2], last[3], last[4])]
    faults, t, info, _ = verdict(L2, v3, J2)
    check(any("(P2280)" in f for f in faults), "1: a 2.25 s gap, the .view's clock stretched 200 s by one row: FAULT "
          "(the run's length is the recording's) (%s)" % faults[:1])
    # cheater 2: a 1.5 s gap of deleted rows around each of three teleports, every line moved
    turn = lambda t: 90.0 + 0.12 * t
    L, v, J = pair(40.0, rows=1200, turn=turn, snaps=(80, 200, 320), snapdeg=-60.0)
    tks = tk_lines(J)
    snapk = [k for k, (i, w) in enumerate(tks) if w[9] == "0" and k]
    faults, t, info, _ = verdict(*delete_runs(L, v, J, [(k - 30, 60) for k in snapk]))
    check(any("(P2280)" in f for f in faults), "2: 1.5 s of rows deleted around each of three teleports, lines at the "
          "farther kept row: FAULT (%s)" % info.get("angle_tick"))
    # ...and a 2 s gap in a restored attempt (its server sets unrecorded)
    L, v, J = pair(40.0, rows=1500)
    L2, v2, J2 = delete_runs(L, v, J, ((40, 80),))
    rec = report_rec(L2)
    rec.angle_restored = True
    tr = reccheck.tick_rule(rec, [[float(x) for x in ln.split()] for ln in v2[4:]], hidcheck.view_anchor(J2.encode()))
    check(gap_fault(tr), "2: a 2 s gap in a restored attempt: charged by length, past the gap bar (%d gap lines in %.0f s)"
          % (tr["gapbad"], tr["seconds"]))
    # logic 1: GPU-bound stalls (render, the 100 ms forced redraw, the frame that draws)
    for fps, n in ((25.0, 3), (40.0, 5), (60.0, 7)):
        stalls = set()
        for s0 in range(60, 60 + 10 * int(3.0 * fps), int(3.0 * fps)):
            stalls.update(range(s0, s0 + n))
        faults, t, info, _ = verdict(*pair(fps, rows=3500, undrawn=stalls))
        check(not any("(P2280)" in f for f in faults), "honest %g fps, ten GPU-bound stalls of %d frames: no "
              "tick-rule fault (%s)" % (fps, n, info.get("angle_tick")))
    # evidence 1: a 300 ms alt-tab while turning (the minimising frame turns), in a 10 s run at 144 fps
    for live in (7.0, 30.0):
        start, n = 600, 3
        tstart = start * 1000.0 / 144.0
        tlive = tstart + n * 100.0 + 100.0 - live
        def calm(t, tstart=tstart, tlive=tlive):
            if t <= tstart + 7.0:
                return 90.0 + 0.06 * t
            if t <= tlive:
                return 90.0 + 0.06 * (tstart + 7.0)
            return 90.0 + 0.06 * (tstart + 7.0 + t - tlive)
        sch = lambda j: 100.0 if start + 1 <= j <= start + n + 1 else 1000.0 / 144.0
        faults, t, info, _ = verdict(*pair(schedule=sch, rows=1000, turn=calm, undrawn={start},
                                           minimised=set(range(start + 1, start + n + 1))))
        check(not faults, "144 fps, a 300 ms alt-tab while turning, %g ms of turn on the restore frame, 10 s run: no "
              "fault (%s)" % (live, info.get("angle_tick")))


def case_round11():
    """Round 11's findings (cheater, logic, evidence lenses)."""
    # cheater 1: a turning gap claimed as a minimise -- frames grouped into long undrawn lines, ends frozen
    for fps, starts in ((40.0, (30, 90, 150, 210, 270, 330)), (25.0, (30, 80, 130, 180))):
        L, v, J = pair(fps, rows=1200)
        L2, v2, J2, drop = merge_freeze(L, v, J, starts)
        faults, t, info, _ = verdict(L2, v2, J2)
        check(len(drop) >= 8 * len(starts) - 2 and any("(P2280)" in f for f in faults), "1: %g fps, %d turning gaps "
              "claimed as long undrawn frames, ends frozen: FAULT (%s)" % (fps, len(starts), info.get("angle_tick")))
    # logic 1: ten ~100 ms compositor stalls while turning or strafing at 40 fps: a line each
    strafe = lambda t: 90.0 + 15.0 * math.sin(2.0 * math.pi * t / 600.0)
    for tr, what in ((None, "turning"), (strafe, "strafing")):
        stalls = set()
        for s0 in range(100, 1100, 100):
            stalls.update(range(s0, s0 + 3))
        faults, t, info, _ = verdict(*pair(40.0, rows=1500, turn=tr, undrawn=stalls))
        check(not any("(P2280)" in f for f in faults) and t and t[3] <= 10, "honest 40 fps %s, ten ~100 ms stalls: no "
              "tick-rule fault, a line each (%s)" % (what, info.get("angle_tick")))
    # evidence 1: a teleport while minimised (1.5, 3 and 5 s at 144 fps)
    for secs in (1.5, 3.0, 5.0):
        n = int(secs * 10)
        start = 400
        sch = lambda j, n=n: 100.0 if start <= j <= start + n else 1000.0 / 144.0
        faults, t, info, _ = verdict(*pair(schedule=sch, rows=3000, minimised=set(range(start, start + n)),
                                           snaps=(start + n // 2,), snapdeg=-90.0))
        check(not faults and t and t[3] <= 1, "144 fps, a teleport %g s into... minimised %g s with a teleport in it: no "
              "fault, at most one line (%s)" % (secs / 2, secs, info.get("angle_tick")))
    # evidence 2: one ~125 ms stall while turning in a 10 s run at 40 fps
    faults, t, info, _ = verdict(*pair(40.0, rows=1000, undrawn={300, 301, 302, 303}))
    check(not faults and t and t[3] <= 1, "honest 40 fps, one 125 ms stall in a 10 s run: no fault, one line (%s)"
          % info.get("angle_tick"))


def case_round10():
    """Round 10's findings (cheater, logic, evidence lenses)."""
    # cheater 1: ~240 ms of rows deleted starting 50 or 300 ms after each server set, every command in them 90 deg off
    turn = lambda t: 90.0 + 0.12 * t
    for after in (2, 12):                       # frames at 40 fps
        L, v, J = pair(40.0, rows=900, turn=turn, snaps=(40, 120, 200), snapdeg=-60.0)
        tks = tk_lines(J)
        snapk = [k for k, (i, w) in enumerate(tks) if w[9] == "0" and k]
        runs = [(k + after, 10) for k in snapk]
        drop, moved = set(), {}
        for k0, n in runs:
            for i, w in tks[k0:k0 + n]:
                drop.add(int(w[3]) + int(w[4]))
                for kk in range(int(w[4])):
                    moved[int(w[3]) - 1000 + kk] = yaw_of(L, int(w[3]) - 1000 + kk) + 90.0
        vv = v[:4] + [r for r in v[4:] if int(r.split()[1]) not in drop]
        faults, t, info, _ = verdict(set_yaw(L, moved), vv, J)
        check(any("(P2280)" in f for f in faults), "1: 250 ms of rows deleted %d frames after each of three server "
              "sets, commands 90 deg off: FAULT (%s)" % (after, info.get("angle_tick")))
    # cheater 2: two 225 ms gaps (journal untouched), every command in each at one end of its drawn turn
    L, v, J = pair(40.0, rows=600)
    tks = tk_lines(J)
    rows = [(int(r.split()[1]), float(r.split()[4])) for r in v[4:]]
    stamps = [st for st, _y in rows]
    drop, moved = set(), {}
    for k0 in (40, 120):
        run = tks[k0:k0 + 9]
        ends = [int(w[3]) + int(w[4]) for _i, w in run]
        ib = bisect.bisect_right(stamps, ends[-1])
        for (i, w), e in zip(run, ends):
            drop.add(e)
            for kk in range(int(w[4])):
                moved[int(w[3]) - 1000 + kk] = rows[ib][1]
    vv = v[:4] + [r for r in v[4:] if int(r.split()[1]) not in drop]
    faults, t, info, _ = verdict(set_yaw(L, moved), vv, J)
    check(any("(P2280)" in f for f in faults), "2: two 225 ms gaps, every command at one end: FAULT (%s)"
          % info.get("angle_tick"))
    # logic 1 / evidence 1: a minimise whose restore frame is as long as its minimised frames (the 10 fps floor; the
    # loop sleeps through the restore), the turn resuming in it
    sched = lambda j: 100.0 if 100 <= j <= 130 else 25.0
    faults, t, info, _ = verdict(*pair(schedule=sched, rows=900, minimised=set(range(100, 130))))
    check(not faults and t and t[3] <= 1, "40 fps, minimised 3 s at 10 fps, the 100 ms restore frame turning: no "
          "fault, at most one line (%s)" % info.get("angle_tick"))
    for secs in (3, 5):
        n = int(secs * 10)
        start = 400
        tstart = start * 1000.0 / 144.0
        tlive = tstart + n * 100.0 + 70.0       # the restore frame: input live for its last 30 ms
        def calm(t, tstart=tstart, tlive=tlive):
            if t <= tstart:
                return 90.0 + 0.06 * t
            if t <= tlive:
                return 90.0 + 0.06 * tstart
            return 90.0 + 0.06 * (tstart + t - tlive)
        sch = lambda j, n=n: 100.0 if start <= j <= start + n else 1000.0 / 144.0
        faults, t, info, _ = verdict(*pair(schedule=sch, rows=2500, turn=calm, minimised=set(range(start, start + n))))
        check(not faults and t and t[3] <= 1, "144 fps, an alt-tab of %d s, the mouse moving in the restore frame's "
              "last 30 ms: no fault, at most one line (%s)" % (secs, info.get("angle_tick")))


def case_round9():
    """Round 9's findings (cheater, logic lenses)."""
    # cheater 1: a few very long gaps of deleted rows (one gap a line was free)
    for fps, runs in ((40.0, ((20, 90),)), (40.0, ((20, 40), (80, 40))), (60.0, ((20, 100), (150, 100), (280, 100)))):
        L, v, J = pair(fps, rows=1500)
        faults, t, info, _ = verdict(*delete_runs(L, v, J, runs))
        check(any("(P2280)" in f for f in faults), "1: %g fps, %s rows deleted in %d gap(s), lines at the farther kept "
              "row: FAULT (%s)" % (fps, "+".join(str(n) for _k, n in runs), len(runs), info.get("angle_tick")))
    # cheater 2: the row of the line beside each teleport deleted, its end moved 25 deg
    turn = lambda t: 90.0 + 0.12 * t
    L, v, J = pair(40.0, rows=900, turn=turn, snaps=(40, 120, 200), snapdeg=-60.0)
    tks = tk_lines(J)
    snapk = [k for k, (i, w) in enumerate(tks) if w[9] == "0" and k]
    pick = set(k + 1 for k in snapk) | set(k + 2 for k in snapk)
    L2, v2, J2, drop = delete_and_turn(L, v, J, lambda k, w: k in pick and w[9] == "1", 25.0)
    faults, t, info, _ = verdict(L2, v2, J2)
    check(any("(P2280)" in f for f in faults), "2: the rows of %d lines beside three teleports deleted, ends moved 25 "
          "deg: FAULT (%s)" % (len(drop), info.get("angle_tick")))
    # logic 2: a 20 Hz tremor over a slow turn (small extrema at the rows)
    tr = lambda t: 90.0 + 0.02 * t + 0.5 * math.sin(2.0 * math.pi * 20.0 * t / 1000.0)
    faults, t, info, _ = verdict(*pair(90.0, rows=2000, turn=tr, undrawn=set(range(2, 7000, 3))))
    check(not any("(P2280)" in f for f in faults) and t and t[3] <= 3, "a 20 Hz tremor over a slow turn at 90 fps, one "
          "frame in three undrawn: no tick-rule fault (%s)" % info.get("angle_tick"))
    # logic A: compositor stalls a fast turn stops in (classed still), input live through them
    def stallturn(t):
        k, r = divmod(t, 1500.0)    # each 1.5 s: 300 deg/s until 1000 ms, then 20 deg/s
        return 90.0 + k * (300.0 + 10.0) + (0.3 * min(r, 1000.0) + 0.02 * max(0.0, r - 1000.0))
    stalls = set()
    for s0 in (84, 219, 354):       # each period is 135 frames at 90 fps; the turn slows at frame 90 of it
        stalls.update(range(s0, s0 + 13))
    faults, t, info, _ = verdict(*pair(90.0, rows=2000, turn=stallturn, undrawn=stalls))
    check(not any("(P2280)" in f for f in faults) and t and t[3] <= 9, "three 145 ms stalls a fast turn stops in, at 90 "
          "fps: no tick-rule fault, a line per display period each, less one (%s)" % info.get("angle_tick"))


def case_round8():
    """Round 8's findings (cheater, logic, evidence lenses)."""
    # cheater 1: runs of seven rows deleted (each frame under a display period), every later line's end moved to the
    # farther kept row's angle
    for fps in (40.0, 60.0, 100.0):
        L, v, J = pair(fps, rows=1500)
        rows = [(int(r.split()[1]), float(r.split()[4])) for r in v[4:]]
        tks = tk_lines(J)
        lines = J.split("\n")
        drop, moved = set(), {}
        for k0 in range(6, len(tks) - 9, 8):
            run = tks[k0:k0 + 7]
            ends = [int(w[3]) + int(w[4]) for _i, w in run]
            stamps = [st for st, _y in rows]
            ia = bisect.bisect_left(stamps, ends[0]) - 1
            ib = bisect.bisect_right(stamps, ends[-1])
            if ia < 0 or ib >= len(rows):
                continue
            A, B = rows[ia][1], rows[ib][1]
            for k, (i, w) in enumerate(run):
                drop.add(ends[k])
                if k == 0 or w[9] != "1":
                    continue
                w = list(w)
                far = A if abs(wrap(A - float(w[13]))) > abs(wrap(B - float(w[13]))) else B
                dy = wrap(far - float(w[13]))
                w[13] = "%.6f" % (float(w[13]) + dy)
                pw = list(tks[k0 + k - 1][1]) if k else None
                lines[i] = " ".join(w)
                j = i - 1
                while not lines[j].startswith("v "):
                    j -= 1
                pv = lines[j].split(" ")
                pv[6] = "%.6f" % (float(pv[6]) + dy)
                lines[j] = " ".join(pv)
        tks2 = tk_lines("\n".join(lines))
        for k in range(1, len(tks2)):           # each `from` follows the moved end before it
            i, w = tks2[k]
            if w[9] == "1" and tks2[k - 1][1][13] != w[11]:
                w = list(w)
                w[11] = tks2[k - 1][1][13]
                lines[i] = " ".join(w)
        for i, w in tk_lines("\n".join(lines)):
            for kk in range(int(w[4])):
                moved[int(w[3]) - 1000 + kk] = aim_of(w, kk)
        vv = v[:4] + [r for r in v[4:] if int(r.split()[1]) not in drop]
        faults, t, info, _ = verdict(set_yaw(L, moved), vv, "\n".join(lines))
        check(any("(P2280)" in f for f in faults), "1: %g fps, runs of seven rows deleted, ends at the farther kept row: "
              "FAULT (%s)" % (fps, info.get("angle_tick")))
    # logic 1: minimised with input live on its first frame, the turn reversed on restoring: one line at most
    T0 = 2500.0 + 3000.0
    rev = lambda t: 90.0 + 0.12 * min(t, T0) - 0.12 * max(0.0, t - T0)
    sched = lambda j: 100.0 if 101 <= j < 130 else 25.0
    faults, t, info, _ = verdict(*pair(schedule=sched, rows=900, turn=rev, undrawn={100}, minimised=set(range(101, 130))))
    check(not faults and t and t[3] <= 1, "minimised, input live on its first frame, turn reversed on restoring: no "
          "fault, at most one line (%s)" % info.get("angle_tick"))
    # logic 2: a 20 Hz tremor of 0.5 deg at 90 fps, one frame in three undrawn
    tremor = lambda t: 90.0 + 0.5 * math.sin(2.0 * math.pi * 20.0 * t / 1000.0)
    faults, t, info, _ = verdict(*pair(90.0, rows=1500, turn=tremor, undrawn=set(range(2, 5000, 3))))
    check(not any("(P2280)" in f for f in faults) and t and t[3] <= 3, "a 20 Hz tremor at 90 fps, one frame in three "
          "undrawn: no tick-rule fault (%s)" % info.get("angle_tick"))
    # evidence 1: short flicks (2 deg in 8 ms, seven a second) with the view still between them
    flicks = lambda t: 90.0 + 2.0 * (t // 143.0) + 2.0 * min(1.0, (t % 143.0) / 8.0)
    for fps, hz in ((90.0, 60.0), (100.0, 60.0), (45.0, 30.0), (50.0, 40.0)):
        faults, t, info, _ = verdict(*pair(fps, rows=1500, turn=flicks, undrawn=display_undrawn(fps, hz)))
        check(not any("(P2280)" in f for f in faults) and t and t[3] <= 3, "short flicks at %g fps on %g Hz: no "
              "tick-rule fault (%s)" % (fps, hz, info.get("angle_tick")))
    # evidence 2: a teleport a second at 90 fps on 60 Hz, a short run
    faults, t, info, _ = verdict(*pair(90.0, rows=1000, snaps=tuple(range(50, 1100, 90)), snapdeg=-60.0,
                                       undrawn=display_undrawn(90.0, 60.0)))
    check(not any("(P2280)" in f for f in faults) and t and t[3] <= 2, "a teleport a second at 90 fps on 60 Hz: no "
          "tick-rule fault (%s)" % info.get("angle_tick"))
    # evidence 3: 24 and 25 Hz displays
    for fps, hz in ((26.0, 24.0), (28.0, 24.0), (27.0, 25.0)):
        faults, t, info, _ = verdict(*pair(fps, rows=1500, undrawn=display_undrawn(fps, hz)))
        check(not any("(P2280)" in f for f in faults) and t and t[3] == 0, "honest %g fps on a %g Hz display: no "
              "tick-rule fault, nothing contradicted (%s)" % (fps, hz, info.get("angle_tick")))


def case_round7():
    """Round 7's findings (cheater, logic lenses)."""
    # cheater 1: 40 fps flicks (600 deg/s for 75 ms, still for 75 ms), the rows aimed lines drew in the still part
    # deleted (gaps held still), their ends moved 8 deg
    flick = lambda t: 90.0 + 0.6 * (75.0 * (t // 150.0) + min(t % 150.0, 75.0))
    L, v, J = pair(40.0, rows=900, turn=flick, jitter=0.0)
    faults, t, info, _ = verdict(L, v, J)
    check(not faults, "honest 40 fps flicks: no fault (%s)" % info.get("angle_tick"))
    rows = {int(r.split()[1]): float(r.split()[4]) for r in v[4:]}
    still = lambda k, w: k > 4 and k % 2 == 0 and w[9] == "1" and \
        abs(rows.get(int(w[3]) + int(w[4]), 0.0) - rows.get(int(w[3]), 1e9)) < 0.01
    L2, v2, J2, drop = delete_and_turn(L, v, J, still, 8.0)
    faults, t, info, _ = verdict(L2, v2, J2)
    check(len(drop) > 10 and any("(P2280)" in f for f in faults), "1: %d rows deleted where the view held still beside "
          "flicks, their ends moved 8 deg: FAULT (%s)" % (len(drop), info.get("angle_tick")))
    # cheater 2: every other aimed line's row deleted at 60 and 100 fps (short gaps), ends moved 5 deg -- past the
    # gap's own turn (inside it is the stated residual: an undrawn frame may lie anywhere on its drawn turn)
    for fps in (60.0, 100.0):
        L, v, J = pair(fps, rows=1500)
        L2, v2, J2, drop = delete_and_turn(L, v, J, lambda k, w: k > 4 and k % 2 == 0 and w[9] == "1", 5.0)
        faults, t, info, _ = verdict(L2, v2, J2)
        check(len(drop) > 10 and any("(P2280)" in f for f in faults), "2: %g fps, %d rows deleted (short gaps), "
              "ends moved 5 deg: FAULT (%s)" % (fps, len(drop), info.get("angle_tick")))
    # cheater 3: an undrawn frame claimed before lone aimed lines at 80 fps, framems cut 3 ms, `from` moved 1.5 deg
    L, v, J = pair(80.0, rows=1500)
    tks = tk_lines(J)
    e, moved, off = {}, {}, 0
    for k, (i, w) in enumerate(tks):
        w = list(w)
        if k > 4 and k % 3 == 0 and w[9] == "1" and int(w[4]) == 1:
            off += 1
            w[6] = "%.6f" % (float(w[6]) - 3.0)
            w[11] = "%.6f" % (float(w[11]) + 1.5)
            moved[int(w[3]) - 1000] = aim_of(w, 0)
        w[2] = str(int(w[2]) + off)
        e[i] = w
    faults, t, info, _ = verdict(set_yaw(L, moved), v, put_tk(J, e))
    check(off > 10 and any("(P2280)" in f for f in faults), "3: 80 fps, %d stutters claimed with `from` moved 1.5 deg: "
          "FAULT (%s)" % (off, info.get("angle_tick")))
    # honest: Wayland skips at 80 and 100 fps while flicking, and a compositor stall
    for fps in (80.0, 100.0):
        faults, t, info, _ = verdict(*pair(fps, rows=1500, turn=flick, undrawn=set(range(3, 4000, 4))))
        check(not faults and t and t[3] == 0, "honest %g fps flicking, every fourth frame undrawn: no fault, nothing "
              "contradicted (%s)" % (fps, info.get("angle_tick")))
    faults, t, info, _ = verdict(*pair(40.0, rows=1000, undrawn={300, 301, 302, 303, 304}))
    check(not faults and t and t[3] <= 3, "honest 40 fps, one 150 ms compositor stall while turning: no fault, a line "
          "for each display period it spans, less one (%s)" % info.get("angle_tick"))
    # evidence: a display slower than the game (Steam Deck 40/30 Hz, a 30 Hz TV), drawing the first frame after each
    # vblank
    for hz, fps in ((30.0, 35.0), (30.0, 45.0), (40.0, 45.0), (60.0, 90.0), (48.0, 70.0)):
        base = lambda j, fps=fps: 1000.0 / fps * (1.0 + 0.15 * math.sin(j * 2.399))
        und, t, last = set(), 0.0, 0.0
        for j in range(20000):
            t += base(j)
            if math.floor(t * hz / 1000.0) > math.floor(last * hz / 1000.0):
                last = t
            else:
                und.add(j)
        faults, tk, info, _ = verdict(*pair(fps, rows=1500, undrawn=und))
        # (at 90 fps on 60 Hz the old command rule faults the simulator's built-as-before moves: outside this rule,
        # and older than it -- the same at 144 fps)
        check(not any("(P2280)" in f for f in faults) and tk and tk[3] == 0 and tk[1] == 0, "honest %g fps on a %g Hz "
              "display (%d frames undrawn): no tick-rule fault, nothing contradicted (%s)"
              % (fps, hz, len([j for j in und if j < 3000]), info.get("angle_tick")))


def case_journal_cut_short():
    L, v, J = pair(40.0)
    faults, t, info, _ = verdict(L, v, None)
    check(not faults and t and t[0] == 0 and t[5] > 300 and t[6] == 0,
          "honest pair, no journal: every move held to its drawn path, in order, no fault (%s)" % info.get("angle_tick"))
    faults, t, info, _ = verdict(set_yaw(L, {k: yaw_of(L, k) + 3.0 for k in range(100, 140, 4)}), v, None)
    check(any("(P2280)" in f for f in faults), "no journal, ten moves 3 deg off their drawn path: FAULT (%s)" % faults[:1])
    lines = J.split("\n")
    i = [k for k, l in enumerate(lines) if l.startswith("tk ")][30]
    lines.insert(i + 1, lines[i])
    faults, t, info, _ = verdict(L, v, "\n".join(lines))
    check(any("(P2280)" in f for f in faults) and t and t[0] == 0 and "overlap" in info.get("angle_tick", ""),
          "overlapping tk lines (the engine cannot write them): none read, and reccheck alone FAULTs the run, as "
          "hidcheck does the journal (%s)" % faults[:1])
    import hidcheck
    import tempfile
    d = tempfile.mkdtemp()
    p = os.path.join(d, "t.hid")
    with open(p, "w") as f:
        f.write("\n".join(lines))
    rep = hidcheck.check_hid(p, False)
    check(any("overlap" in x for x in rep.faults), "...and hidcheck faults the journal (%s)" % rep.faults[:1])


def case_older_journal_reader():
    import reccheck
    L, v, J = pair(40.0)
    rec = report_rec(L)

    class Old:                  # a ViewAnchor from a hidcheck before P2280: no ticks, fseqs or tickwhy
        why, anglecause, ended, first, last = "x", True, True, 1, 2
    frames = [[float(x) for x in ln.split()] for ln in v[4:]]
    t = reccheck.tick_rule(rec, frames, Old())
    check(t is not None and t["why"] == "the journal reader predates tk lines" and not t["judged"],
          "a journal read by an older hidcheck: no tk line, no exception, the frame checks instead")


def report_rec(L):
    from test_reccheck import report_rec_inproc
    return report_rec_inproc(L)


def case_hidcheck_shape():
    import hidcheck
    good = "tk 0 12 340 3 10 29.866667 29.866667 22.409239 1 0.000000 3.171655 0.000000 6.755655".split()
    check(hidcheck.tick_slot_fields(good) is not None, "a written tk line parses")
    long = list(good)
    long[6] = long[7] = "70000.000000"
    check(hidcheck.tick_slot_fields(long) is not None, "a frame over 60 s parses (host_frametime is not clamped)")
    check(hidcheck.tick_slot_fields(good[:9] + ["2"] + good[10:]) is not None, "aimed 2 (built as before) parses")
    for what, i, v in (("a nonzero dt", 1, "5"), ("no commands", 4, "0"), ("33 commands", 4, "33"),
                       ("aimed 3", 9, "3"), ("a NaN lag", 8, "nan"), ("a yaw past 720", 13, "721"),
                       ("a negative frame", 2, "-1"), ("a unicode digit", 3, "\u0663"),
                       ("a negative time since the last line", 7, "-1")):
        bad = list(good)
        bad[i] = v
        check(hidcheck.tick_slot_fields(bad) is None, "a tk line with %s does not parse" % what)
    check(hidcheck.tick_slot_fields(good[:-1]) is None, "eleven fields do not parse")
    check(hidcheck.tick_slot_fields(good[:5] + ["5e-324"] + good[6:]) is None, "a subnormal slot does not parse")
    check(hidcheck.tick_state_fields(("tkon 0 1 " + "9" * 5000).split()) is None, "a 5000-digit tkon command does not "
          "parse (and does not raise)")
    check(hidcheck.tick_state_fields("tkon 0 1 340 77".split()) == (1, 340, 77), "a tkon line parses")
    for bad in ("tkon 5 1 340 77", "tkon 0 2 340 77", "tkon 0 1 -3 77", "tkon 0 1 340", "tkon 0 1 340 -1",
                "tkon 0 1 340 4294967296", "tkon 0 1 340 7 7"):
        check(hidcheck.tick_state_fields(bad.split()) is None, "%r does not parse" % bad)


def main():
    for name, fn in sorted(globals().items()):
        if name.startswith("case_") and callable(fn):
            print("== %s" % name)
            fn()
    print("\n%d checks, %d failed" % (T.CHECKS, len(T.FAILED)))
    sys.exit(1 if T.FAILED else 0)


if __name__ == "__main__":
    main()
