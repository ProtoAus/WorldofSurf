#!/usr/bin/env python3
"""test_kturn.py -- P2390: the journal's keyboard term is recomputed from its 'kt'/'kb' records, and a 'd' record must
explain its view.

    python3 test_kturn.py

Honest keyboard turning must read OK; every forged journal from the two 16 Dec reviews (attack lens A1-A9, honest
lens H1-H4) must not. Synthetic journals only (`synth 0`), never written to data/.

The Rig below is a second implementation of what the engine writes (cl_input.c CL_AdjustAngles / CL_KeyState /
KeyDown_Scan, in_generic.c 'kt'/'kb'), written from the engine, not from hidcheck.
"""
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hidcheck
from test_hidcheck import Journal, run, check, has_fault, FAILED
import test_hidcheck

FT = 0.007          # a 143 fps frame
TURN = [("cl_yawspeed", "60", "140"), ("cl_yawspeed2", "60", "140"), ("cl_pitchspeed", "0", "150"),
        ("cl_anglespeedkey", "1.5", "1.5"), ("ruleset_allow_frj", "1", "1")]
# buttons: KTURN slots 0-7, then klook, speed, strafe (the 'kb' bit order)
LEFT, RIGHT, LEFT2, RIGHT2, LOOKUP, LOOKDOWN, FORWARD, BACK, KLOOK, SPEED, STRAFE = range(11)
SPEEDF, STRAFEF, KLOOKF, GROUNDF = 1 << 24, 1 << 25, 1 << 26, 1 << 27
GTURN = TURN + [("cl_yawspeed_ground", "295", "0")]     # P2803


def journal(kturn=True, turn=None, xflip="0", lir="0", extra_head=()):
    table = [("in_xflip", xflip, "0"), ("leftisright", lir, "0")] + (turn if turn is not None else TURN)
    j = Journal(inputcvars=table)
    for h in (["kturn 1"] if kturn else []) + list(extra_head):
        j.lines.insert(j.lines.index("begin"), h)
    return j


def word(r):
    if r.faults:
        return "FAULT"
    if r.info.get("identity_unresolved") or not r.info.get("identity_judged") or r.info.get("identity_blind"):
        return "BLIND"
    return "OK"


def frac(state):
    held, down, up = state & 1, state & 2, state & 4
    if down and up:
        return 0.75 if held else 0.25
    if down:
        return 0.5 if held else 0.0
    return 1.0 if held and not up else 0.0


class Rig:
    """An honest client: buttons pressed through key events, frames that tile, the term CL_AdjustAngles makes."""

    def __init__(self, turn=None, kturn=True, xflip="0", lir="0", extra_head=(), kb_open=True):
        self.j = journal(kturn, turn, xflip, lir, extra_head)
        self.cv = {n: v for (n, v, d) in (turn if turn is not None else TURN)}
        self.lir = lir != "0"
        self.held, self.imp = [0] * 11, [0] * 11
        if kb_open:
            self.j.lines.append("kb 0 0 -2")
        self.end = 0.0          # the last frame's end on the journal clock
        self.ktlast = None      # the last 'kt' end written (the engine writes '-' for a frame time that steps from it)
        self.yaw, self.pitch = 0.0, 10.0
        self.seq = 100
        self.ground = False     # P2803: standing, past the 30 ms

    def mask(self):
        return sum(h << i for i, h in enumerate(self.held))

    def _kb(self, key):
        self.j.lines.append("kb 0 %d %d" % (self.mask(), key))

    def press(self, b, key=None, event=True):
        key = 100 + b if key is None else key
        if self.held[b]:
            return
        if event and key >= 0:
            self.j.key(True, key, prev=0)
        self.held[b] = 1
        self.imp[b] |= 2
        self._kb(key)

    def release(self, b, key=None, event=True):
        key = 100 + b if key is None else key
        if not self.held[b]:
            return
        if event and key >= 0:
            self.j.key(False, key, prev=1)
        self.held[b] = 0
        self.imp[b] |= 4
        self._kb(key)

    def _sample(self, b):
        s = self.held[b] | self.imp[b]
        self.imp[b] = 0
        return s

    def term(self, ft):
        """-> (keys, kpitch, kyaw) as CL_AdjustAngles makes them."""
        f = float
        ys, ys2, ps, ask = (f(self.cv[n]) for n in ("cl_yawspeed", "cl_yawspeed2", "cl_pitchspeed",
                                                    "cl_anglespeedkey"))
        frj = int(self.cv["ruleset_allow_frj"])
        keys = 0
        speed = 1.0
        if self.held[SPEED]:
            keys |= SPEEDF
            speed = ask if frj else min(max(ask, -2.0), 2.0)
        kyaw = kpitch = 0.0
        if self.held[STRAFE]:
            keys |= STRAFEF
            for b in (LEFT, RIGHT, LEFT2, RIGHT2):  # ...and the turn keys under +strafe
                self.imp[b] = 0
        else:
            st = [self._sample(b) for b in (LEFT, RIGHT, LEFT2, RIGHT2)]
            for slot, s in enumerate(st):
                keys |= s << (3 * slot)
            l2, r2 = frac(st[2]), frac(st[3])
            second = bool(l2 or r2)
            left, right = (l2, r2) if second else (frac(st[0]), frac(st[1]))
            if self.ground and not second and f(self.cv.get("cl_yawspeed_ground", "0")) > 0:
                ys = f(self.cv["cl_yawspeed_ground"])
                keys |= GROUNDF if left or right else 0
            q = (ys2 if second else ys) * speed
            if not frj:
                q = min(max(q, -900.0), 900.0)
            q *= ft
            if self.lir:
                q = -q
            kyaw = q * left - q * right
        p = ps * speed
        if not frj:
            p = min(max(p, -700.0), 700.0)
        p *= ft
        if self.held[KLOOK]:        # CL_BaseMove leaves +forward/+back to CL_AdjustAngles under +klook...
            keys |= KLOOKF
            sf, sb = self._sample(FORWARD), self._sample(BACK)
            keys |= sf << (3 * FORWARD) | sb << (3 * BACK)
            kpitch += p * frac(sb) - p * frac(sf)
        else:                       # ...and reads them itself otherwise
            self.imp[FORWARD] = self.imp[BACK] = 0
        su, sd = self._sample(LOOKUP), self._sample(LOOKDOWN)
        keys |= su << (3 * LOOKUP) | sd << (3 * LOOKDOWN)
        kpitch += p * frac(sd) - p * frac(su)
        return keys, kpitch, kyaw

    def frame(self, ft=FT, mouse=1, vlate=30e-6, kt_edit=None, kyaw_add=0.0, kpitch_add=0.0, kt_line=None,
              write_kt=True, between=None):
        """One frame ending `ft` after the last: 'f' at its start, the mouse, 'kt', 'v' `vlate` later."""
        end = self.end + ft
        j = self.j
        us = int(round((end - j.clock) * 1e6))
        j.frame(self.seq, us=max(us, 0))
        self.seq += 1
        keys, kp, ky = self.term(ft)
        kp += kpitch_add
        ky += kyaw_add
        if mouse:
            j.mouse(mouse, 0)
        self.yaw += (-j.k if self.lir else j.k) * mouse + ky
        self.pitch += j.kp * 0 + kp
        if (ky or kp) and write_kt:
            fields = [end, ft, keys, 0.0, 1]
            if kt_edit:
                kt_edit(fields)
            j.lines.append(kt_line or ktline(fields, self.ktlast))
            self.ktlast = fields[0]
            if between:
                j.lines.append(between)
        if ky or kp or mouse:
            j.view(mouse, 0, self.pitch, self.yaw, us=int(vlate * 1e6), kpitch=kp, kyaw=ky)
        self.end = end
        return ky, kp

    def frames(self, n, **kw):
        for _ in range(n):
            self.frame(**kw)

    def done(self):
        return run(self.j.end())


def ktline(f, last):
    """The engine's 'kt' tail: '-' for a frame time that is the step from the last end, rot and n only when set."""
    end, ft, keys, rot, n = f
    fts = "-" if last is not None and n == 1 and abs((end - last) - ft) <= ft * 2e-7 + 2e-9 else "%.9g" % ft
    if n != 1:
        return "kt 0 %.9f %s %d %.6f %d" % (end, fts, keys, rot, n)
    if rot:
        return "kt 0 %.9f %s %d %.6f" % (end, fts, keys, rot)
    return "kt 0 %.9f %s %d" % (end, fts, keys)


def expect(name, r, want):
    if want == "not OK":
        w = word(r)
        why = r.faults[0][:110] if r.faults else (r.info.get("identity_blind") or "")[:110]
        check(w != "OK", "%s: not OK (%s) %s" % (name, w, why))
        return r
    w = word(r)
    why = r.faults[0][:110] if r.faults else (r.info.get("identity_blind") or "")[:110]
    check(w == want, "%s: %s (%s) %s" % (name, want, w, why))
    return r


# --------------------------------------------------------------------------- honest
def case_honest():
    g = Rig()
    g.frames(5)
    g.press(LEFT)
    g.frames(40)
    g.release(LEFT)
    g.frames(5)
    r = expect("+left at cl_yawspeed 60 with mouse", g.done(), "OK")
    check(r.info.get("kturn_matched") == 40, "+left: 40 keyboard frames match (%s)" % r.info.get("kturn_matched"))
    g = Rig(turn=[("cl_yawspeed", "210", "140")] + TURN[1:])
    g.press(RIGHT)
    g.frames(40)
    expect("+right at cl_yawspeed 210", g.done(), "OK")
    g = Rig()
    g.press(SPEED)
    g.press(LEFT)
    g.frames(30)
    g.release(SPEED)
    g.frames(10)
    expect("+left with +speed (anglespeedkey 1.5), then without", g.done(), "OK")
    g = Rig(turn=TURN[:1] + [("cl_yawspeed2", "300", "140")] + TURN[2:])
    g.press(LEFT2)
    g.frames(30)
    expect("+left2 at cl_yawspeed2 300", g.done(), "OK")
    g = Rig()
    g.press(LEFT)
    g.frames(5)
    g.press(RIGHT)
    g.frames(10)
    g.release(LEFT)
    g.frames(5)
    expect("+left and +right overlapping", g.done(), "OK")
    g = Rig(turn=TURN[:2] + [("cl_pitchspeed", "150", "150")] + TURN[3:])
    g.press(LOOKUP)
    g.frames(20)
    g.release(LOOKUP)
    g.press(KLOOK)
    g.press(BACK)
    g.frames(10)
    expect("+lookup, then +klook with +back, at cl_pitchspeed 150", g.done(), "OK")
    g = Rig(lir="1")
    g.press(LEFT)
    g.frames(20)
    expect("+left under leftisright 1", g.done(), "OK")
    g = Rig()
    for i in range(20):         # taps inside a frame: 0.25 (press and release), 0.75 (release and re-press)
        g.press(LEFT)
        if i % 2:
            g.release(LEFT)
        g.frame()
        if not i % 2:
            g.release(LEFT)
            g.press(LEFT)
            g.frame()
            g.release(LEFT)
        g.frame()
    expect("taps: 0.25, 0.5, 0.75 fractions", g.done(), "OK")
    g = Rig()
    g.press(STRAFE)
    g.press(LEFT)
    g.frames(10)
    g.release(STRAFE)
    g.frames(10)
    expect("+left under +strafe (no turn), then turning", g.done(), "OK")
    g = Rig()
    g.press(LEFT)
    g.frames(10)
    g.release(LEFT, key=-1, event=False)    # typed release (console -left) ends the turn: nothing it turned
    g.frames(5)
    expect("a typed release after a held key", g.done(), "BLIND")
    g = Rig(turn=TURN[:4] + [("ruleset_allow_frj", "0", "1")])
    g.cv["cl_anglespeedkey"] = "5"
    g.j.lines = [l.replace('input cl_anglespeedkey "1.5"', 'input cl_anglespeedkey "5"') for l in g.j.lines]
    g.press(SPEED)
    g.press(LEFT)
    g.frames(10)
    expect("ruleset_allow_frj 0 clamps the speed key to 2", g.done(), "OK")


def case_honest_lens():
    # H1: the cap falls on the 'v' just after a 'kt'
    g = Rig()
    g.press(LEFT)
    g.frames(30)
    g.j.frame(g.seq, us=6940)
    g.j.mouse(1, 0)
    keys, kp, ky = g.term(FT)
    g.j.lines.append("kt 0 %.9f %.9g %d 0.000000 1" % (g.end + FT, FT, keys))
    g.j.truncate()
    expect("H1 journal truncated right after a 'kt' (+left held)", g.done(), "OK")
    # H2: the first frame began before the open; the 'v' comes ~21 us after it
    for fps in (300, 144, 90, 60, 30):
        ft = 1.0 / fps
        g = Rig()
        g.held[LEFT] = 1
        g.j.lines[-1] = "kb 0 %d -2" % g.mask()       # +left held at the open
        g.end = -ft + 21e-6                            # its end is just before the journal's first line
        g.j.clock = 0.0
        keys, kp, ky = g.term(ft)
        g.yaw += ky
        g.j.lines.append("kt 0 %.9f %.9g %d 0.000000 1" % (g.end + ft, ft, keys))
        g.j.view(0, 0, g.pitch, g.yaw, us=21, kyaw=ky)
        g.end += ft
        g.frames(40, ft=ft)
        expect("H2 +left held at journal begin, %d fps" % fps, g.done(), "OK")
    # H2: a frame whose 'v' came late in it (loader jobs, ReadPackets, Cbuf before input)
    for late_ms in (8, 12, 15, 25):
        g = Rig()
        g.press(LEFT)
        g.frames(20)
        g.frame(ft=max(0.020, late_ms / 1000.0 + 0.005), vlate=late_ms / 1000.0)
        g.frame(ft=max(0.020, late_ms / 1000.0 + 0.001), vlate=0.0004)
        g.frames(20)
        expect("H2 +left held across a frame whose 'v' came %d ms late" % late_ms, g.done(), "OK")
    # H3: a 'd' on the first window with no 'm' in it (counts drained before the open)
    j = journal()
    j.lines.append("kb 0 0 -2")
    j.raw(12, 0)
    yaw = j.k * 13.5
    j.view(13.5, 0, 10.0, yaw)
    for i in range(20):
        j.frame(500 + i, us=6970)
        j.mouse(2, 0)
        yaw += j.k * 2
        j.view(2, 0, 10.0, yaw)
    expect("H3 'd' on the first window, no pointer in it (mouse 10 + touch 2 -> 13.5)", run(j.end()), "OK")
    # H4: reader memory, rows only for keyboard frames (measured by tools/p2390 memprobe, not here)


# --------------------------------------------------------------------------- attack lens
def spike(turn, b=LEFT, flick=90.0, extra=None):
    g = Rig(turn=turn)
    g.press(b)
    g.frames(19)
    if extra:
        extra(g)
    ky, kp = g.frame(kyaw_add=0.0)
    return g


def case_a1_rates():
    """Declared rates chosen so the honest formula gives the flick the forger wants (the term itself is exact)."""
    def flick(turn, b, speed=False):
        g = Rig(turn=turn)
        g.frames(10, mouse=2)
        if speed:
            g.press(SPEED)
        g.press(b)
        g.frames(2)             # 0.5 then 1.0 of the rate
        g.release(b)
        g.frames(10, mouse=2)
        return g.done()
    expect("A1a cl_yawspeed 12857 (90 deg in one 7 ms frame)",
           flick([("cl_yawspeed", "12857", "140")] + TURN[1:], LEFT), "BLIND")
    expect("A1a' the same with the default column 12857 too",
           flick([("cl_yawspeed", "12857", "12857")] + TURN[1:], LEFT), "BLIND")
    expect("A1b cl_anglespeedkey 285 with +speed (120 deg/frame)",
           flick(TURN[:3] + [("cl_anglespeedkey", "285", "1.5"), TURN[4]], RIGHT, speed=True), "BLIND")
    g = Rig(turn=TURN[:2] + [("cl_pitchspeed", "1e6", "150")] + TURN[3:])   # q_atof reads 1
    g.press(LOOKDOWN)
    g.frames(5)
    g.frame(kpitch_add=60.0)
    expect("A1c cl_pitchspeed '1e6' (reads 1), 60 deg pitch", g.done(), "FAULT")
    expect("A1c' cl_pitchspeed 2857 (20 deg/frame)",
           flick(TURN[:2] + [("cl_pitchspeed", "2857", "150")] + TURN[3:], LOOKDOWN), "BLIND")
    expect("A1d ruleset_allow_frj 0, cl_yawspeed 100000 (the engine clamps to 900)",
           flick([("cl_yawspeed", "100000", "140")] + TURN[1:4] + [("ruleset_allow_frj", "0", "1")], LEFT,
                 speed=True), "BLIND")


def case_a2_keys():
    rnd = random.Random(7)
    band = 60 * FT
    g = Rig()
    g.press(LEFT)
    for _ in range(200):
        g.frame(kyaw_add=rnd.uniform(-2 * band, 0))
    expect("A2a +left, kyaw anywhere in [-band, +band]", g.done(), "FAULT")
    g = Rig()
    g.press(LEFT)
    g.press(RIGHT)
    for _ in range(200):
        g.frame(kyaw_add=rnd.uniform(-band, band))
    expect("A2b +left and +right, an arbitrary sequence", g.done(), "FAULT")
    g = Rig()
    g.press(LEFT)
    g.frames(200, kyaw_add=-0.63 * band)
    expect("A2c +left at 0.37 x rate", g.done(), "FAULT")
    # A2d: left/right alternating every frame, claimed in 'kt' with no 'kb' or key records
    g = Rig()
    for i in range(200):
        side = LEFT if i % 2 else RIGHT
        g.frame(kt_edit=lambda f, s=side: f.__setitem__(2, 1 << (3 * s)), kyaw_add=band if i % 2 else -band)
    expect("A2d L/R alternating, no 'kb' or key records", g.done(), "FAULT")
    # ...the same with 'kb' records but no key events behind them
    g = Rig()
    for i in range(200):
        side, other = (LEFT, RIGHT) if i % 2 else (RIGHT, LEFT)
        g.release(other, event=False)
        g.press(side, event=False)
        g.frame()
    expect("A2d' L/R alternating with 'kb' records, no key events", g.done(), "BLIND")
    g = Rig()
    g.press(LEFT, key=-1, event=False)          # typed `+left` / an alias
    g.frames(40)
    expect("A2e +left typed or from an alias", g.done(), "BLIND")


def case_a3_time():
    g = Rig()
    g.press(LEFT)
    for _ in range(300):        # 300 fps, each frame claims 9.9 ms more than it had, and turns for it
        g.frame(ft=0.00333, kt_edit=lambda f: f.__setitem__(1, f[1] + 0.0099), kyaw_add=60 * 0.0099)
    expect("A3a 300 fps, ft = frame + 9.9 ms", g.done(), "not OK")
    g = Rig()
    g.press(LEFT)
    g.frames(20, mouse=2)
    for _ in range(65):         # 65 extra views 1 us apart inside one frame
        keys, kp, ky = g.term(0.0099)
        g.yaw += 60 * 0.0099
        g.j.lines.append("kt 0 %.9f %.9g %d 0.000000 1" % (g.j.clock + 1e-6, 0.0099, keys | 1))
        g.j.view(0, 0, g.pitch, g.yaw, us=1, kyaw=60 * 0.0099)
    g.end = g.j.clock
    g.frames(20, mouse=2)
    expect("A3b 65 extra views 1 us apart", g.done(), "BLIND")
    g = Rig()
    g.press(LEFT)
    g.frames(20)
    g.frame(ft=0.309)           # 300 ms still, then one 43 deg frame at 140
    g.frames(20)
    expect("A3c a 309 ms frame", g.done(), "BLIND")
    g = Rig()
    g.held[LEFT] = 1
    g.j.lines[-1] = "kb 0 %d -2" % g.mask()
    g.end = -2.0                # the first view claims the 2 s before the open
    keys, kp, ky = g.term(2.0)
    g.yaw += ky
    g.j.lines.append("kt 0 %.9f %.9g %d 0.000000 1" % (0.0, 2.0, keys))
    g.j.view(0, 0, g.pitch, g.yaw, us=21, kyaw=ky)
    g.end = 0.0
    g.frames(20)
    expect("A3d the first view claims 2 s before the open", g.done(), "BLIND")
    g = Rig()
    g.press(LEFT)
    for i in range(200):        # 3.4x: every second frame claims its own time plus the last one's plus 9.9 ms
        if i % 2:
            g.frame(ft=0.01386, kt_edit=lambda f: f.__setitem__(1, f[1] + 0.0099))
        else:
            g.frame(ft=0.00008)
    expect("A3f time moved into the turning frames", g.done(), "BLIND")


def case_a4_settings():
    g = Rig()
    g.press(LEFT)
    g.frames(20)
    g.j.cvarchange("cl_yawspeed", "12857")
    g.frame(kyaw_add=90.0 - 60 * FT)
    g.j.cvarchange("cl_yawspeed", "60")
    g.frames(20)
    expect("A4a 'c cl_yawspeed 100000' for one frame", g.done(), "BLIND")
    g = Rig()
    g.press(SPEED)
    g.press(LEFT)
    g.frames(20)
    g.j.cvarchange("cl_anglespeedkey", "0x7fffffff")
    g.frame(kyaw_add=90.0)
    expect("A4b 'c cl_anglespeedkey 0x7fffffff'", g.done(), "BLIND")
    g = Rig()
    g.press(LEFT)
    g.frames(20)
    g.j.cvarchange("cl_yawspeed", "120")
    g.cv["cl_yawspeed"] = "120"
    g.frames(20)
    expect("a turn speed changed mid-journal (an honest 60 -> 120)", g.done(), "BLIND")


def case_a5_header():
    def flick(**kw):
        g = Rig(**kw)
        g.frames(20, mouse=2)
        g.frame(kyaw_add=90.0, kt_edit=lambda f: f.__setitem__(2, 1))
        g.frames(20, mouse=2)
        return g.done()
    expect("A5a kturn removed, 90 deg kyaw (option B)", flick(kturn=False), "BLIND")
    hidcheck.KTURN_OLD_BLIND = False
    try:
        check(word(flick(kturn=False)) == "OK", "A5b option A (KTURN_OLD_BLIND False) keeps the old reading: OK")
    finally:
        hidcheck.KTURN_OLD_BLIND = True
    expect("A5c 'kturn 2'", flick(kturn=False, extra_head=("kturn 2",)), "BLIND")
    expect("A5d 'kturn 1' then 'kturn 0'", flick(extra_head=("kturn 0",)), "FAULT")
    expect("A5e 'kturn 0' then 'kturn 1'", flick(kturn=False, extra_head=("kturn 0", "kturn 1")), "FAULT")
    g = Rig(turn=[])
    g.cv = dict((n, v) for (n, v, d) in TURN)
    g.press(LEFT)
    g.frames(20)
    expect("A5f kturn 1 with no turn speeds in the table", g.done(), "BLIND")
    g = Rig(turn=[(n, v, "-") for (n, v, d) in TURN])
    g.press(LEFT)
    g.frames(20)
    expect("A5g turn speeds marked absent ('-')", g.done(), "BLIND")


def case_a6_tolerance():
    g = Rig()
    g.frames(400, kyaw_add=9.9e-5)
    expect("A6a no keys, kyaw 9.9e-5 every frame", g.done(), "FAULT")
    g = Rig()
    g.frame(mouse=2)
    for _ in range(10000):
        g.yaw += 9.9e-5
        g.j.lines.append("kt 0 %.9f 0 0 0.000000 1" % g.end)
        g.j.view(0, 0, g.pitch, g.yaw, us=0, kyaw=9.9e-5)
    g.frames(10, mouse=2)
    expect("A6b 10,000 zero-time views, no keys", g.done(), "FAULT")
    g = Rig()
    g.frames(40, kyaw_add=4e-7)
    expect("A6c no keys, kyaw 4e-7 (under the print's half step)", g.done(), "OK")


def case_a7_records():
    g = Rig()
    g.press(LEFT)
    g.frames(20)
    g.frame(kyaw_add=90.0, kt_edit=lambda f: f.__setitem__(3, 90.0))
    expect("A7a a rotate share of 90", g.done(), "BLIND")
    g = Rig()
    g.press(LEFT)
    g.frames(20)
    keys, kp, ky = g.term(FT)
    g.frame(kyaw_add=90.0, kt_line="kt 0 %.9f %.9g %d -0.000000 1" % (g.end + FT, FT, g.mask() and keys))
    expect("A7b a rotate share of '-0.000000'", g.done(), "FAULT")
    g = Rig()
    g.press(LEFT)
    g.frames(20)
    g.frame(between="# 0 between")
    expect("A7c another record between 'kt' and its 'v'", g.done(), "BLIND")
    g = Rig()
    g.press(LEFT)
    g.frames(20)
    g.frame(kt_edit=lambda f: f.__setitem__(4, 2))
    expect("A7d a 'kt' folding two frames", g.done(), "BLIND")
    g = Rig(kb_open=False)
    g.held[LEFT] = 1
    g.frames(20)
    expect("A7e keys held with no 'kb' at the open", g.done(), "FAULT")
    g = Rig()
    g.press(LEFT)
    g.frames(10)
    g.j.lines.append("kb 0 0 -2")
    g.frames(10)
    expect("A7f a second open-state 'kb'", g.done(), "FAULT")


def drec(rawdx, rawdy, vdx, vdy, flags=0, xflip="0", devs=(0,)):
    """One 'd' window among clean frames; the 'm' records sum to the raw counts."""
    j = journal(xflip=xflip)
    j.lines.append("kb 0 0 -2")
    yaw, pitch = 0.0, 10.0
    for i in range(12):
        j.frame(100 + i, us=6970)
        if i == 6:
            for n, d in enumerate(devs):     # a second pointer carries one count of the raw
                j.mouse(rawdx - (len(devs) - 1) if n == 0 else 1, rawdy if n == 0 else 0, dev=d)
            j.raw(rawdx, rawdy)
            if not flags & 5:
                yaw += j.k * vdx
            if not flags & 6:
                pitch += j.kp * vdy
            j.view(vdx, vdy, pitch, yaw, flags=flags)
        else:
            j.mouse(2, 0)
            yaw += j.k * 2
            j.view(2, 0, pitch, yaw)
    return run(j.end())


def case_a8_declared_transforms():
    expect("A8a drec (+114 counts), one pointer", drec(3, 1, 117, 1), "FAULT")
    expect("A8b drec, two pointers with counts in the window", drec(3, 1, 117, 1, devs=(0, 1)), "BLIND")
    expect("A8c drec, a strafe flag", drec(3, 1, 117, 1, flags=1), "BLIND")
    expect("A8d raw 66,0 -> view 115.5 (the touch gain)", drec(66, 0, 115.5, 0), "BLIND")
    j = journal()
    j.lines.append("kb 0 0 -2")
    j.frame(100, us=6970)
    j.mouse(3, 0)
    j.raw(3, 0)
    yaw = j.k * 117
    j.view(117, 0, 10.0, yaw)
    for i in range(12):
        j.frame(101 + i, us=6970)
        j.mouse(2, 0)
        yaw += j.k * 2
        j.view(2, 0, 10.0, yaw)
    expect("A8e 'd' in the first window, view +114 counts", run(j.end()), "FAULT")
    j = journal()
    j.lines.append("kb 0 0 -2")
    yaw = 0.0
    for i in range(12):
        j.frame(100 + i, us=6970)
        if i == 6:
            j.cvarchange("in_xflip", "1")
        if i == 7:
            j.cvarchange("in_xflip", "0")
        if i == 6:
            j.mouse(60, 0)
            j.raw(60, 0)
            yaw += j.k * -60
            j.view(-60, 0, 10.0, yaw)
        else:
            j.mouse(2, 0)
            yaw += j.k * 2
            j.view(2, 0, 10.0, yaw)
    expect("A8f in_xflip on for one frame: view = -raw", run(j.end()), "BLIND")
    expect("free cursor dropped the counts", drec(3, 8, 0, 0, flags=4), "BLIND")
    check(not drec(3, 8, 0, 0).faults, "a menu/CSQC consumer dropped the counts: no fault")
    check(not drec(2, -4, 3.5, -7).faults, "touch gain 1.75: no fault")
    check(not drec(5, 2, -5, 2, xflip="1").faults, "in_xflip 1 negates x: no fault")
    expect("a negated x with in_xflip 0", drec(5, 2, -5, 2), "FAULT")


def case_a9_helper():
    """A strafe helper: the human's mouse +-40%, the forger's keyboard term filling in an exact 300 deg/s."""
    for label, rate, slack in (("140", "140", 0.0), ("140, ft + 9.9 ms", "140", 0.0099), ("60, ft + 9.9 ms", "60", 0.0099)):
        rnd = random.Random(11)
        g = Rig(turn=[("cl_yawspeed", rate, "60")] + TURN[1:])
        g.press(LEFT)
        g.press(RIGHT)
        for i in range(600):
            sgn = 1 if (i // 70) % 2 == 0 else -1
            target = sgn * 300.0 * FT
            counts = round(target * rnd.uniform(0.6, 1.4) / g.j.k)
            mdeg = counts * g.j.k
            band = float(rate) * (FT + slack)
            want = max(-band, min(band, target - mdeg))
            keys, kp, ky = g.term(FT)
            g.frame(mouse=counts, kyaw_add=want - ky,
                    kt_edit=(lambda f, s=slack: f.__setitem__(1, f[1] + s)) if slack else None)
        expect("A9 helper at %s" % label, g.done(), "FAULT" if not slack else "not OK")


# --------------------------------------------------------------------------- round 2 (16 Dec reviews)
RATE = 399.0
TURN399 = [("cl_yawspeed", "399", "140"), ("cl_yawspeed2", "60", "140"), ("cl_pitchspeed", "299", "150"),
           ("cl_anglespeedkey", "1.5", "1.5"), ("ruleset_allow_frj", "1", "1")]


def r6(x):
    return float("%.6f" % x)


def slot(b):
    return 1 << (3 * b)


class Forger(Rig):
    """A cheating client: real frame times and mouse counts, its own 'kt'/'kb' (review attack_r2.py)."""

    def __init__(self, held_at_open=(), turn=TURN399, lir="0", open_kb=True):
        super().__init__(turn=turn, kb_open=False, lir=lir)
        for b in held_at_open:
            self.held[b] = 1
        if open_kb:
            self.j.lines.append("kb 0 %d -2" % self.mask())
        self.flip = lir != "0"

    def fframe(self, ft=FT, mouse=2, kt=None, kyaw=0.0, kpitch=0.0, vlate=30e-6, flip=None):
        end = self.end + ft
        j = self.j
        j.frame(self.seq, us=max(int(round((end - j.clock) * 1e6)), 0))
        self.seq += 1
        if mouse:
            j.mouse(mouse, 0)
        f = self.flip if flip is None else flip
        kyaw, kpitch = r6(kyaw), r6(kpitch)
        self.yaw += (-j.k if f else j.k) * mouse + kyaw
        self.pitch += kpitch
        if kt is not None:
            j.lines.append("kt 0 %.9f %.9g %d" % kt)
        if kyaw or kpitch or mouse:
            j.view(mouse, 0, self.pitch, self.yaw, us=int(vlate * 1e6), kpitch=kpitch, kyaw=kyaw)
        self.end = end

    @staticmethod
    def claim(want, rate=RATE):
        ft = float("%.9g" % (abs(want) / rate))
        return ft, rate * ft


def case_r2_time():
    g = Forger(held_at_open=(LEFT,))
    for _ in range(20):
        g.fframe()
    e = -1000.0
    for _ in range(9):
        ft, ky = g.claim(39.8)
        e += ft
        g.fframe(kt=(e, ft, slot(LEFT)), kyaw=ky)
    for _ in range(20):
        g.fframe()
    expect("T1 9 x 39.8 deg in 63 ms, frames ending ~1000 s before the open", g.done(), "not OK")
    g = Forger(held_at_open=(LEFT,))
    rnd = random.Random(5)
    e = -1e6
    for i in range(1400):
        want = rnd.uniform(0.5, 39.0) if i % 2 else 0.0
        if want and g.yaw + want < 650:
            ft, ky = g.claim(want)
            e += ft
            g.fframe(kt=(e, ft, slot(LEFT)), kyaw=ky)
        else:
            g.fframe(mouse=3000 if g.yaw > 300 else 2)
    expect("T1b 10 s, 700 views turning 0.5-39 deg (claimed from t=-1e6 s)", g.done(), "not OK")
    g = Forger(held_at_open=(LEFT,))
    for _ in range(430):
        g.fframe()
    e = 0.05
    for _ in range(9):
        ft, ky = g.claim(39.8)
        e += ft
        g.fframe(kt=(e, ft, slot(LEFT)), kyaw=ky)
    for _ in range(20):
        g.fframe()
    expect("T2 3 s idle, then 9 x 39.8 deg in 63 ms placed in the idle time", g.done(), "not OK")
    g = Forger(held_at_open=(LEFT,))
    for _ in range(20):
        g.fframe()
    ft, ky = g.claim(39.8)
    g.fframe(kt=(g.end + FT, ft, slot(LEFT)), kyaw=ky)
    for _ in range(20):
        g.fframe()
    expect("T3 one 7 ms frame claims 99.7 ms ending at its own view", g.done(), "not OK")
    g = Forger(held_at_open=(LEFT,))
    for i in range(30):
        g.fframe(kt=(g.end + FT, FT, slot(LEFT)), kyaw=RATE * float("%.9g" % FT))
    ft, ky = g.claim(39.8)
    g.fframe(kt=(g.end + FT, ft, slot(LEFT)), kyaw=ky)
    expect("T4 the same frame after continuous +left frames", g.done(), "not OK")


def case_r2_held_gaps():
    g = Forger(held_at_open=(LEFT,))
    rnd = random.Random(3)
    for i in range(600):
        want = rnd.uniform(0, RATE * FT) if rnd.random() < 0.4 else 0.0
        if want > 1e-3:
            ft, ky = g.claim(want)
            g.fframe(kt=(g.end + FT, ft, slot(LEFT)), kyaw=ky, mouse=600 if g.yaw > 300 else 1)
        else:
            g.fframe(mouse=600 if g.yaw > 300 else 1)
    expect("C1 +left held from the open, 'kt' on 40% of frames, any ft <= real", g.done(), "not OK")
    g = Rig()                   # control: a key held from the open, every frame turning, tiles
    g.held[LEFT] = 1
    g.j.lines[-1] = "kb 0 %d -2" % g.mask()
    g.frames(40)
    expect("C control: +left held from the open, every frame turning", g.done(), "OK")


def case_r2_piggyback():
    A = 30

    def human_keys(g, i):
        if i % 57 == 0:
            g.j.key(True, A, prev=0)
        elif i % 57 == 14:
            g.j.key(False, A, prev=1)
    g = Rig()
    for i in range(200):
        human_keys(g, i)
        side, other = (LEFT, RIGHT) if i % 2 else (RIGHT, LEFT)
        g.release(other, key=A, event=False)
        g.press(side, key=A, event=False)
        g.frame()
    expect("S1 L/R alternating every frame, 'kb' cite the strafe key's events", g.done(), "not OK")
    rnd = random.Random(11)
    g = Forger(turn=TURN399)
    held = None
    for i in range(600):
        human_keys(g, i)
        sgn = 1 if (i // 70) % 2 == 0 else -1
        target = sgn * 300.0 * FT
        counts = round(target * rnd.uniform(0.6, 1.4) / g.j.k)
        want = target - counts * g.j.k
        want = max(-RATE * FT, min(RATE * FT, want))
        if abs(want) < 1e-4:
            g.fframe(mouse=counts)
            continue
        side = LEFT if want > 0 else RIGHT
        if held != side:
            if held is not None:
                g.held[held] = 0
            g.held[side] = 1
            g.j.lines.append("kb 0 %d %d" % (g.mask(), A))
            held = side
        ft, ky = g.claim(want)
        g.fframe(mouse=counts, kt=(g.end + FT, ft, slot(side)), kyaw=ky if want > 0 else -ky)
    expect("S2 the A9 helper (+-300 deg/s), 'kb' toggles cite the strafe key", g.done(), "not OK")
    g = Rig()
    g.j.key(True, A, prev=0)
    for i in range(70):
        side, other = (LEFT, RIGHT) if i % 2 else (RIGHT, LEFT)
        g.release(other, key=A, event=False)
        g.press(side, key=A, event=False)
        g.frame()
    expect("S3 one '+A', then 70 L/R toggles over 490 ms citing it", g.done(), "not OK")
    g = Rig()                   # control: each change with its own key event
    for i in range(40):
        side, other = (LEFT, RIGHT) if i % 2 else (RIGHT, LEFT)
        g.release(other)
        g.press(side)
        g.frame()
    expect("S control: L/R alternating, each change its own key", g.done(), "OK")


def case_r2_leftisright():
    rnd = random.Random(13)
    g = Forger(held_at_open=(LEFT,))
    cur = "0"
    for i in range(400):
        want = rnd.uniform(-RATE * FT, RATE * FT)
        if abs(g.yaw) > 250:
            want = -abs(want) if g.yaw > 0 else abs(want)
        lir = "1" if want < 0 else "0"
        if lir != cur:
            g.j.cvarchange("leftisright", lir)
            cur = lir
        ft, ky = g.claim(want)
        g.fframe(kt=(g.end + FT, ft, slot(LEFT)), kyaw=-ky if lir == "1" else ky, flip=lir == "1")
    expect("L1 the sign picked per frame by 'c leftisright'", g.done(), "not OK")


def case_r2_pitch_open_devices():
    g = Forger(held_at_open=(LOOKDOWN, KLOOK, BACK))
    for i in range(15):
        g.fframe(kt=(g.end + FT, FT, slot(LOOKDOWN) | slot(BACK) | KLOOKF), kpitch=2 * 299.0 * float("%.9g" % FT))
    expect("P1 +lookdown and +klook +back at cl_pitchspeed 299 (598 deg/s)", g.done(), "not OK")
    g = Forger(open_kb=False)
    for _ in range(300):
        g.fframe()
    g.held[LEFT] = 1
    g.j.lines.append("kb 0 %d -2" % g.mask())
    for _ in range(20):
        g.fframe(kt=(g.end + FT, FT, slot(LEFT)), kyaw=RATE * float("%.9g" % FT))
    expect("K1 the open-state 'kb' first written 2 s in", g.done(), "FAULT")

    def drec2(second):
        j = journal()
        j.lines.append("kb 0 0 -2")
        yaw, pitch = 0.0, 10.0
        for i in range(12):
            j.frame(100 + i, us=6970)
            if i == 6:
                j.mouse(3, 1, dev=0)
                if second is not None:
                    j.lines.append("m 0 %s 0 0" % second)
                    j.events += 1
                j.raw(3, 1)
                yaw += j.k * 117
                pitch += j.kp * 1
                j.view(117, 1, pitch, yaw)
            else:
                j.mouse(2, 0)
                yaw += j.k * 2
                j.view(2, 0, pitch, yaw)
        return run(j.end())
    for second in (None, "1", "00", "+0", "0x0"):
        expect("D drec with a second zero-count 'm' on device %s" % second, drec2(second), "FAULT")


def case_r2_honest():
    K_MOUSE1, K_LSHIFT, K_RSHIFT = 178, 138, 139
    g = Rig(kb_open=False)      # F1a: a bind (a wheel tick) pressed +left in the opening frame, before the open
    g.held[LEFT] = 1
    g.imp[LEFT] = 2
    g.j.lines.append("kb 0 %d -2" % g.mask())
    g.frames(10)
    expect("F1a +left pressed in the opening frame before in_journal_begin", g.done(), "OK")
    g = Rig(kb_open=False)      # F1b: a wheel tap (+left/-left in one Cbuf) before the open, +right held after
    g.imp[LEFT] = 6
    g.j.lines.append("kb 0 0 -2")
    g.press(RIGHT, key=K_MOUSE1 + 1)
    g.frames(10)
    expect("F1b a wheel tap before the open, then +right", g.done(), "OK")
    g = Rig(kb_open=False)      # ...typed before the open reads like a bind (no record of it): never a fault
    g.held[LEFT] = 1
    g.imp[LEFT] = 2
    g.j.lines.append("kb 0 %d -2" % g.mask())
    g.frames(10)
    check(not g.done().faults, "F1c +left typed before the open: no fault")
    g = Rig()                   # F2: alt-tab: release-all '-' -1, then the bind's release with its own key
    g.press(LEFT, key=K_MOUSE1)
    g.frames(100)
    g.j.key(False, -1, prev=-1)
    g.release(LEFT, key=K_MOUSE1, event=False)
    g.frames(5)
    expect("F2 MOUSE1 +left held 0.7 s, focus lost (release-all '-' -1)", g.done(), "OK")
    g = Rig()                   # F3: X11 / D3D11 focus loss journals no key record at all (open)
    g.press(LEFT, key=K_MOUSE1)
    g.frames(100)
    g.release(LEFT, key=K_MOUSE1, event=False)
    g.frames(5)
    expect("F3 (open) focus lost on X11, no key record", g.done(), "BLIND")
    g = Rig()                   # F4: released while chat was open: the key event is an 'x'
    g.press(SPEED, key=K_LSHIFT)
    g.press(LEFT, key=K_MOUSE1)
    g.frames(100)
    g.j.hidden()
    g.release(SPEED, key=K_LSHIFT, event=False)
    g.frames(5)
    expect("F4 +speed released while chat is open ('x')", g.done(), "OK")
    g = Rig()                   # F5: RSHIFT runs LSHIFT's +speed bind (keys.c): the cited key never went down
    g.frames(2)                 # (after the opening frame, whose key events predate the journal)
    g.press(LEFT, key=K_MOUSE1)
    g.j.key(True, K_RSHIFT, prev=0)
    g.press(SPEED, key=K_LSHIFT, event=False)
    g.frames(10)
    expect("F5 (open) +speed pressed with RSHIFT (bind on LSHIFT)", g.done(), "BLIND")
    for threaded in ("1", "0"):  # F6: an old build's KeyDown raced the input thread: 'kt'+'v' before the 'kb'
        g = Rig(turn=TURN + [("cl_threadedphysics", threaded, "0")])
        g.frames(3)
        g.j.key(True, K_MOUSE1, prev=0)
        g.held[LEFT] = 1
        g.imp[LEFT] = 2
        g.frame()
        g.j.lines.append("kb 0 %d %d" % (g.mask(), K_MOUSE1))
        g.frames(5)
        expect("F6 kb after the frame that read the press, cl_threadedphysics %s" % threaded, g.done(),
               "BLIND" if threaded == "1" else "FAULT")
    g = Rig()
    g.frames(3)
    g.press(LEFT, key=K_MOUSE1)
    g.frames(6)
    expect("control: MOUSE1 +left pressed normally", g.done(), "OK")
    g = Rig()                   # a forward/back change from an alias does not touch the turn without +klook
    g.press(LEFT)
    g.frames(5)
    g.press(FORWARD, key=-1, event=False)
    g.frames(5)
    expect("+forward from an alias, no +klook", g.done(), "OK")
    g = Rig()                   # both turn keys pressed in one still frame (no view), then one released
    g.frames(3)
    g.press(LEFT)
    g.press(RIGHT)
    g.j.frame(g.seq, us=int(round((g.end + FT - g.j.clock) * 1e6)))     # the still frame: no 'kt', no 'v'
    g.seq += 1
    g.term(FT)
    g.end += FT
    g.release(RIGHT)
    g.frames(5)
    r = g.done()
    check(not r.faults, "+left/+right pressed together in a still frame, then +right released: no fault (%s)"
          % word(r))


def case_r2_precision():
    """A float32 model of CL_AdjustAngles (precision.py) against the reader's tolerance."""
    import struct

    def f32(x):
        return struct.unpack("f", struct.pack("f", x))[0]
    rnd = random.Random(2390)
    worst, bad = 0.0, 0
    for _ in range(20000):
        ys, ys2, ps = ("%.3f" % rnd.uniform(1, 400) for _ in range(3))
        ask = "%.2f" % rnd.uniform(0.1, 2.5)
        frj, lir = rnd.random() < 0.8, rnd.random() < 0.1
        ft = f32(10 ** rnd.uniform(-4, -1.0001))
        speedkey, strafe, klook = rnd.random() < 0.3, rnd.random() < 0.1, rnd.random() < 0.1
        st = [rnd.choice([0, 1, 3, 4, 6, 7]) for _ in range(8)]
        st[6], st[7] = (st[6] & 1, st[7] & 1) if klook else (0, 0)
        if strafe:
            st[0] = st[1] = st[2] = st[3] = 0
        speed = f32(1.0)
        if speedkey:
            speed = f32(float(ask)) if frj else f32(min(max(f32(float(ask)), -2.0), 2.0))
        vy = 0.0
        if not strafe:
            l2, r2 = f32(frac(st[2])), f32(frac(st[3]))
            second = bool(l2 or r2)
            left, right = (l2, r2) if second else (f32(frac(st[0])), f32(frac(st[1])))
            q = f32(f32(float(ys2 if second else ys)) * speed)
            q = q if frj else f32(min(max(q, -900.0), 900.0))
            q = f32(q * ft)
            q = -q if lir else q
            vy = f32(f32(vy - f32(q * right)) + f32(q * left))
        q = f32(f32(float(ps)) * speed)
        q = q if frj else f32(min(max(q, -700.0), 700.0))
        q = f32(q * ft)
        vp = 0.0
        if klook:
            vp = f32(f32(vp - f32(q * f32(frac(st[6])))) + f32(q * f32(frac(st[7]))))
        vp = f32(f32(vp - f32(q * f32(frac(st[4])))) + f32(q * f32(frac(st[5]))))
        kp, ky = float("%.6f" % vp), float("%.6f" % vy)
        keys = sum(s << (3 * i) for i, s in enumerate(st)) | (SPEEDF if speedkey else 0) | \
            (STRAFEF if strafe else 0) | (KLOOKF if klook else 0)
        s = {"cl_yawspeed": ys, "cl_yawspeed2": ys2, "cl_pitchspeed": ps, "cl_anglespeedkey": ask,
             "ruleset_allow_frj": "1" if frj else "0"}
        e = hidcheck._kturn_expect(keys, 0.0, float("%.9g" % ft), s, "1" if lir else "0")
        tol = lambda got, xs: min(abs(got - x) / (hidcheck.KT_TOL_ABS + hidcheck.KT_TOL_REL * abs(x)) for x in xs)
        r = max(tol(ky, e[0]), tol(kp, e[1]))
        worst = max(worst, r)
        bad += r > 1
    check(not bad, "float32 CL_AdjustAngles model: 20000 samples within tolerance (worst %.3f of it)" % worst)


# --------------------------------------------------------------------------- round 3 (16 Dec review)
def fwd_toggle(g, bit=FORWARD):
    """an alias/typed +forward (or +back) change: not a turn bit without +klook"""
    g.held[bit] ^= 1
    g.j.lines.append("kb 0 %d -1" % g.mask())


def case_r3_attack():
    for toggle in (True, False):     # N1a/N1c: C1 with a typed +forward toggle per window
        g = Forger(held_at_open=(LEFT,))
        rnd = random.Random(3)
        for i in range(600):
            if toggle:
                fwd_toggle(g)
            want = rnd.uniform(0, RATE * FT) if rnd.random() < 0.4 else 0.0
            if want > 1e-3:
                ft, ky = g.claim(want)
                g.fframe(kt=(g.end + FT, ft, slot(LEFT)), kyaw=ky, mouse=600 if g.yaw > 300 else 1)
            else:
                g.fframe(mouse=600 if g.yaw > 300 else 1)
        expect("N1%s C1 rebuilt%s" % ("a" if toggle else "c", " with +forward toggles" if toggle else ""),
               g.done(), "not OK")
    for toggle in (True, False):     # N1b/N1d: the A9 helper on the human's own A/D edges
        K_A, K_D = 30, 32
        rnd = random.Random(11)
        g = Forger(turn=TURN399)
        side = None
        for i in range(600):
            phase = (i // 70) % 2
            want_side = LEFT if phase == 0 else RIGHT
            pressed = side != want_side
            if pressed:
                if side is not None:
                    g.j.key(False, K_A if side == LEFT else K_D, prev=1)
                    g.held[side] = 0
                    g.j.lines.append("kb 0 %d %d" % (g.mask(), K_A if side == LEFT else K_D))
                g.j.key(True, K_A if want_side == LEFT else K_D, prev=0)
                g.held[want_side] = 1
                g.j.lines.append("kb 0 %d %d" % (g.mask(), K_A if want_side == LEFT else K_D))
                side = want_side
            if toggle:
                fwd_toggle(g)
            sgn = 1 if phase == 0 else -1
            target = sgn * 300.0 * FT
            counts = round(target * rnd.uniform(0.6, 1.4) / g.j.k)
            want = target - counts * g.j.k
            if want * sgn <= 1e-4:
                g.fframe(mouse=counts)
                continue
            fr = 0.5 if pressed else 1.0
            ft = float("%.9g" % min(abs(want) / (RATE * fr), FT))
            g.fframe(mouse=counts, kt=(g.end + FT, ft, slot(side) * (3 if pressed else 1)), kyaw=RATE * fr * ft * sgn)
        expect("N1%s A9 helper on A/D edges%s" % ("b" if toggle else "d", " with +forward toggles" if toggle else ""),
               g.done(), "not OK")
    g = Forger(held_at_open=(LEFT,))
    for i in range(200):
        fwd_toggle(g, BACK)
        ft, ky = g.claim(RATE * FT * (0.2 + 0.8 * (i % 5) / 4))
        g.fframe(kt=(g.end + FT, ft, slot(LEFT)), kyaw=ky)
    expect("N1e +left from the open, typed +back toggles, ft 20-100% of real", g.done(), "not OK")
    g = Forger(held_at_open=(LEFT, KLOOK))
    for i in range(200):
        fwd_toggle(g, BACK)
        ft, ky = g.claim(RATE * FT * (0.2 + 0.8 * (i % 5) / 4))
        keys = slot(LEFT) | KLOOKF | (slot(BACK) if g.held[BACK] else 0)
        kp = r6(299.0 * float("%.9g" % ft)) if g.held[BACK] else 0.0
        g.fframe(kt=(g.end + FT, ft, keys), kyaw=ky, kpitch=kp)
    expect("N1f the same under +klook (typed toggles)", g.done(), "not OK")
    # N2: the first two windows
    for views, want in ((1, "not OK"), (2, "not OK")):
        g = Forger()
        for _ in range(views):
            g.fframe()
        g.j.key(True, 40, prev=0)
        g.held[LEFT] = 1
        g.j.lines.append("kb 0 %d 40" % g.mask())
        g.fframe(kt=(g.end + FT, 0.0999, slot(LEFT) * 3), kyaw=RATE * 0.5 * 0.0999)
        for _ in range(20):
            g.fframe(kt=(g.end + FT, FT, slot(LEFT)), kyaw=RATE * float("%.9g" % FT))
        expect("N2%s +left pressed on view %d, its frame claims 99.9 ms" % ("b" if views == 1 else "c", views + 1),
               g.done(), want)
    # N3a: a held key's turn bunched onto every 3rd view, the other views carry no 'kt'
    g = Forger(held_at_open=(LEFT,))
    last = None
    for i in range(300):
        if last is None or i % 3 == 2:
            end = g.end + FT
            ft = end - last if last is not None else FT
            g.fframe(kt=(end, ft, slot(LEFT)), kyaw=RATE * float("%.9g" % ft), mouse=600 if g.yaw > 300 else 1)
            last = end
        else:
            g.fframe(mouse=600 if g.yaw > 300 else 1)
    expect("N3a +left held, turn only every 3rd view (no 'kt' on the others)", g.done(), "not OK")
    # N5: cl_threadedphysics read as the engine reads it
    for val, want in (("0", "FAULT"), ("0.0", "FAULT"), ("false", "FAULT"), ("1", "BLIND")):
        g = Rig(turn=TURN + [("cl_threadedphysics", val, "0")])
        band = 60 * FT
        for i in range(100):
            side = LEFT if i % 2 else RIGHT
            g.frame(kt_edit=lambda f, s=side: f.__setitem__(2, 1 << (3 * s)), kyaw_add=band if i % 2 else -band)
        expect("N5 A2d with cl_threadedphysics %r" % val, g.done(), want)
    # N6: token forms
    def one(ktline):
        g = Rig(turn=TURN399)
        g.press(LEFT)
        g.frames(5)
        keys, kp, ky = g.term(FT)
        g.frame(kt_line=ktline(g, keys))
        g.frames(5)
        return g.done()
    for tag, line, want in (("N6a", lambda g, k: "kt 0 %.9f nan %d" % (g.end + FT, k), "FAULT"),
                            ("N6b", lambda g, k: "kt 0 %.9f %.9g %d 0 1" % (g.end + FT, FT, k), "OK"),
                            ("N6c", lambda g, k: "kt 0 %.9f %.9g %d 0 01" % (g.end + FT, FT, k), "OK"),
                            ("N6d", lambda g, k: "kt 0 %.9f %.9g %d 0x0" % (g.end + FT, FT, k), "FAULT"),
                            ("N6e", lambda g, k: "kt 0 %.9f 7e-3 %d" % (g.end + FT, k), "OK"),
                            ("N6f", lambda g, k: "kt 0 %.9f %.9g %d" % (g.end + FT, FT, k | (1 << 31)), "FAULT"),
                            ("N6g", lambda g, k: "kt 0 %.9f %.9g %d 1e-300" % (g.end + FT, FT, k), "BLIND")):
        expect("%s token form" % tag, one(line), want)


def case_r3_honest():
    TURNP = TURN[:2] + [("cl_pitchspeed", "150", "150")] + TURN[3:]
    g = Rig()                   # E1: the opening frame ended 30 ms before the open (known BLIND)
    g.held[LEFT] = 1
    g.j.lines[-1] = "kb 0 %d -2" % g.mask()
    g.end = -0.030 - FT
    keys, kp, ky = g.term(FT)
    g.yaw += ky
    g.j.lines.append("kt 0 %.9f %.9g %d" % (g.end + FT, FT, keys))
    g.ktlast = g.end + FT
    g.j.view(0, 0, g.pitch, g.yaw, us=200, kyaw=ky)
    g.end += FT
    g.end = g.j.clock + 0.004
    keys, kp, ky = g.term(g.end - g.ktlast)
    g.j.frame(g.seq, us=int((g.end - g.j.clock) * 1e6))
    g.seq += 1
    g.j.mouse(1, 0)
    g.yaw += g.j.k + ky
    g.j.lines.append(ktline([g.end, g.end - g.ktlast, keys, 0.0, 1], g.ktlast))
    g.ktlast = g.end
    g.j.view(1, 0, g.pitch, g.yaw, kyaw=ky)
    g.frames(30)
    expect("E1 (known) the opening frame ended 30 ms before the open", g.done(), "BLIND")
    g = Rig()                   # E2: cl_iDrive anti-keys
    g.press(LEFT, key=30)
    g.frames(10)
    g.j.key(True, 32, prev=0)
    g.held[RIGHT] = 1
    g.imp[RIGHT] |= 2
    g.held[LEFT] = 0
    g.imp[LEFT] |= 4
    g.j.lines.append("kb 0 %d 32" % g.mask())
    g.frames(10)
    g.j.key(False, 32, prev=1)
    g.held[RIGHT] = 0
    g.imp[RIGHT] |= 4
    g.held[LEFT] = 1
    g.imp[LEFT] |= 2
    g.j.lines.append("kb 0 %d 32" % g.mask())
    g.frames(10)
    expect("E2 cl_iDrive: +left (A) held, +right (D) pressed and released", g.done(), "OK")
    g = Rig()                   # E3: X11 autorepeat release/press pairs
    g.press(LEFT, key=40)
    for i in range(60):
        if i % 5 == 4:
            g.release(LEFT, key=40)
            g.press(LEFT, key=40)
        g.frame()
    expect("E3 autorepeat release/press pairs while +left is held", g.done(), "OK")
    g = Rig(turn=TURNP)         # E4: +klook, +back pressed: the press frame reads 0.5
    g.press(KLOOK, key=50)
    g.frames(3)
    g.press(BACK, key=51)
    g.frames(20)
    expect("E4 +klook held, +back pressed (0.5 on the press frame)", g.done(), "OK")
    g = Rig()                   # E5: a bind behind a 'wait' (known BLIND)
    g.frames(3)
    g.j.key(True, 40, prev=0)
    g.frame()
    g.held[LEFT] = 1
    g.imp[LEFT] |= 2
    g.j.lines.append("kb 0 %d 40" % g.mask())
    g.frames(10)
    expect("E5 (known) +left behind a 'wait'", g.done(), "BLIND")
    g = Rig()                   # E6: bind "+left;+speed" (known BLIND)
    g.frames(2)
    g.j.key(True, 40, prev=0)
    g.held[LEFT] = 1
    g.imp[LEFT] |= 2
    g.j.lines.append("kb 0 %d -1" % g.mask())
    g.held[SPEED] = 1
    g.j.lines.append("kb 0 %d 40" % g.mask())
    g.frames(10)
    expect("E6 (known) bind K \"+left;+speed\"", g.done(), "BLIND")
    g = Rig()                   # E7: m_forcewheel tap bound to +left (known BLIND)
    g.frames(3)
    g.press(LEFT, key=195, event=False)
    g.release(LEFT, key=195, event=False)
    g.frames(5)
    expect("E7 (known) m_forcewheel tap bound to +left", g.done(), "BLIND")
    g = Rig(turn=TURNP)         # E8: prox_inmenu 1 ate +left: the engine now writes its 'kb' (typed: BLIND)
    g.frames(3)
    g.press(LEFT, key=40)
    g.held[LEFT] = 0
    g.imp[LEFT] = 0
    g.j.lines.append("kb 0 %d -1" % g.mask())
    g.frames(2)
    g.press(LOOKUP, key=41)
    g.frames(5)
    check(not g.done().faults, "E8 prox_inmenu took +left (engine writes its 'kb'): no fault")
    g = Rig()                   # E8b: the same while +right turns
    g.press(RIGHT, key=41)
    g.frames(5)
    g.press(LEFT, key=40)
    g.held[LEFT] = 0
    g.imp[LEFT] = 0
    g.j.lines.append("kb 0 %d -1" % g.mask())
    g.frames(10)
    check(not g.done().faults, "E8b prox_inmenu took +left while +right turns: no fault")
    g = Rig()                   # E9: cl_threadedphysics 0 -> 1 -> 0 mid-run
    g.press(LEFT, key=40)
    g.frames(20)
    g.j.cvarchange("cl_threadedphysics", "1")
    for i in range(40):
        g.frame(ft=0.001 if i % 3 == 0 else 0.004)
    g.j.cvarchange("cl_threadedphysics", "0")
    g.frames(20)
    expect("E9 cl_threadedphysics 0 -> 1 -> 0 with +left held", g.done(), "OK")
    g = Rig()                   # E10: capture with forced intervals (known BLIND)
    g.press(LEFT, key=40)
    g.frames(10)
    off = 0.0
    for i in range(200):
        end = g.end + FT
        ft = 1 / 60.0
        off += ft - FT
        keys, kp, ky = g.term(ft)
        g.j.frame(g.seq, us=int(round((end - g.j.clock) * 1e6)))
        g.seq += 1
        m = 1 if g.yaw <= 300 else 601
        g.j.mouse(m, 0)
        g.yaw += g.j.k * m + ky
        g.j.lines.append(ktline([end + off, ft, keys, 0.0, 1], g.ktlast))
        g.ktlast = end + off
        g.j.view(m, 0, g.pitch, g.yaw, kyaw=ky)
        g.end = end
    expect("E10 (known) video capture with forced intervals", g.done(), "BLIND")
    g = Rig()                   # E11: a 1 h journal (20 fps here; the clock reaches 3600 s)
    for k in range(36):
        g.press(LEFT, key=40)
        for i in range(1000):
            g.frame(ft=0.05, mouse=1 if g.yaw < 300 else 600)
        g.release(LEFT, key=40)
        g.frames(1000, ft=0.05, mouse=1)
    expect("E11 a 1 h journal, +left half the time", g.done(), "OK")
    g = Rig()                   # E12: +left pressed in the opening frame; its key record was drained before the open
    g.press(LEFT, key=40, event=False)
    g.frames(20)
    expect("E12 +left pressed in the opening frame, bind after the open", g.done(), "OK")
    g = Rig(turn=TURN + [("cl_threadedphysics", "1", "0")])     # E13: leftisright toggled between frame and 'kt'
    g.press(LEFT, key=40)
    g.frames(10)
    keys, kp, ky = g.term(FT)
    g.j.cvarchange("leftisright", "1")
    g.lir = True
    end = g.end + FT
    g.j.frame(g.seq, us=int(round((end - g.j.clock) * 1e6)))
    g.seq += 1
    g.j.mouse(1, 0)
    g.yaw += -g.j.k + ky
    g.j.lines.append("kt 0 %.9f - %d" % (end, keys))
    g.ktlast = end
    g.j.view(1, 0, g.pitch, g.yaw, kyaw=ky)
    g.end = end
    g.frames(10)
    r = g.done()
    check(not r.faults, "E13 threaded: leftisright toggled before its 'kt': no fault (%s)" % word(r))


def case_r3_perf():
    """Records with no 'v' between them (perf_r3.py): the reader stays linear."""
    import time
    for mode, n in (("kb", 80000), ("edges", 20000), ("cvar", 40000)):
        j = journal()
        j.lines.append("kb 0 0 -2")
        if mode == "kb":
            for i in range(n):
                j.lines.append("kb 0 %d -1" % (64 if i % 2 == 0 else 0))
        elif mode == "edges":
            for i in range(n):
                j.key(False, 5, prev=1)
            for i in range(n):
                j.lines.append("kb 0 %d 6" % (64 if i % 2 == 0 else 0))
        else:
            for i in range(n):
                j.lines.append('c 0 cl_yawspeed "%d"' % (60 + i % 2))
        j.frame(1, us=7000)
        j.mouse(1, 0)
        j.view(1, 0, 10.0, j.k)
        text = j.end()
        t0 = time.time()
        run(text)
        dt = time.time() - t0
        check(dt < 4.0, "perf %s x %d with no view between: %.2f s (bound 4 s)" % (mode, n, dt))
    # Final review B1: 32k kb toggles outside the turn's shape before a held-key frame (was 26 s), and 32k
    # distinct turn speeds in one window (was 13 s).
    for mode, n in (("kb-shape", 32000), ("cvar-distinct", 32000)):
        j = journal()
        if mode == "kb-shape":
            j.lines.append("kb 0 1 -2")
            yaw = 0.0
            for k in range(5):
                j.frame(100 + k, us=7000)
                j.mouse(1, 0)
                j.lines.append("kt 0 %.9f %.9g %d" % (j.clock, FT, 1))
                yaw = float("%.6f" % (yaw + 60 * FT + j.k))
                j.view(1, 0, 10.0, yaw, us=0, kyaw=60 * FT)
            for i in range(n):
                j.lines.append("kb 0 %d -1" % (1 | 512 if i % 2 == 0 else 1))
            j.frame(110, us=7000)
            j.mouse(1, 0)
            j.lines.append("kt 0 %.9f %.9g %d" % (j.clock, FT, 1))
            j.view(1, 0, 10.0, float("%.6f" % (yaw + 60 * FT + j.k)), us=0, kyaw=60 * FT)
        else:
            j.lines.append("kb 0 0 -2")
            for i in range(n):
                j.lines.append('c 0 cl_yawspeed "%d"' % (61 + i))
            j.frame(1, us=7000)
            j.mouse(1, 0)
            j.view(1, 0, 10.0, j.k)
        text = j.end()
        t0 = time.time()
        run(text)
        dt = time.time() - t0
        check(dt < 4.0, "perf %s x %d in one window: %.2f s (bound 4 s)" % (mode, n, dt))
    # Final review N1: cl_threadedphysics 1 -> 0 mid-turn leaves one end 2 ms before the last; the engine's '-' steps
    # from the last end written, so the next frames read "frames overlap" (unchecked), never a fault.
    j = journal(turn=None)
    j.lines.append("kb 0 1 -2")
    yaw, e, plan = 0.0, 0.0, []
    for k in range(10):
        e += FT
        plan.append((e, FT, False))
    plan.append((e + 0.005, 0.005, False))
    plan.append((e + 0.003, FT, False))
    plan.append((e + 0.003 + FT, FT, True))
    for k in range(5):
        plan.append((plan[-1][0] + FT, FT, True))
    for idx, (end, ft, dash) in enumerate(plan):
        j.frame(100 + idx, us=max(1, int(round((end - j.clock) * 1e6)) - 30) if end - j.clock > 4e-5 else 10)
        j.mouse(1, 0)
        j.lines.append("kt 0 %.9f %s 1" % (end, "-" if dash else "%.9g" % ft))
        yaw = float("%.6f" % (yaw + j.k + 60 * ft))
        j.view(1, 0, 10.0, yaw, us=30, kyaw=60 * ft)
    r = run(j.end())
    check(not r.faults and r.info.get("kturn_unchecked", 0) >= 1,
          "threaded 1 -> 0 mid-turn: a '-' after a backwards end is unchecked, no fault (%s)" % (r.faults[:1],))
    g = Rig()                  # many distinct turn speeds in one window: that frame is not checked, not truncated
    g.press(LEFT)
    g.frames(5)
    for v in range(10):
        g.j.cvarchange("cl_yawspeed", str(61 + v))
    g.cv["cl_yawspeed"] = "70"
    g.frame()
    g.frames(5)
    r = g.done()
    check(not r.faults and r.info.get("kturn_unchecked", 0) >= 1,
          "10 turn speeds in one window: that frame unchecked, no fault (%s)" % r.info.get("kturn_unchecked"))


def case_p2803_ground():
    def rig(turn=GTURN, ground=True):
        g = Rig(turn=turn)
        g.ground = ground
        return g
    g = rig()
    g.press(LEFT)
    g.frames(30)
    g.ground = False            # the jump
    g.frames(30)
    g.ground = True
    g.frames(10)
    r = expect("prestrafe at 295 on the ground, 60 in the air, back on the ground", g.done(), "OK")
    check(r.info.get("kturn_matched") == 70, "all 70 keyboard frames match (%s)" % r.info.get("kturn_matched"))
    g = rig()
    g.press(LEFT)
    g.frames(5)
    g.press(LEFT2)
    g.frames(10)
    expect("+left2 on the ground keeps cl_yawspeed2", g.done(), "OK")
    g = rig(turn=TURN + [("cl_yawspeed_ground", "0", "0")])
    g.press(RIGHT)
    g.frames(20)
    expect("cl_yawspeed_ground 0: the one speed everywhere", g.done(), "OK")
    g = rig(ground=False)       # the ground rate without the ground bit
    g.press(LEFT)
    g.frames(5)
    g.cv["cl_yawspeed"] = "295"
    g.frames(5)
    expect("the ground rate with no ground bit", g.done(), "FAULT")
    g = rig()                   # the ground bit with the air rate
    g.press(LEFT)
    g.frames(5)
    g.cv["cl_yawspeed_ground"] = "60"
    g.frames(5)
    expect("the air rate with the ground bit", g.done(), "FAULT")
    g = rig(turn=TURN)          # the bit in a journal whose table has no such setting
    g.cv["cl_yawspeed_ground"] = "295"
    g.press(LEFT)
    g.frames(5)
    expect("the ground bit without the setting in the table", g.done(), "BLIND")
    g = rig()
    g.press(LEFT)
    g.frames(5)
    g.j.cvarchange("cl_yawspeed_ground", "200")
    g.cv["cl_yawspeed_ground"] = "200"
    g.frames(5)
    expect("the ground speed changed mid-journal", g.done(), "BLIND")
    g = rig(turn=TURN + [("cl_yawspeed_ground", "900", "0")])
    g.press(LEFT)
    g.frames(5)
    expect("a ground speed past the 400 deg/s ceiling", g.done(), "BLIND")


def main():
    for fn in (case_p2803_ground, case_honest, case_honest_lens, case_a1_rates, case_a2_keys, case_a3_time, case_a4_settings,
               case_a5_header, case_a6_tolerance, case_a7_records, case_a8_declared_transforms, case_a9_helper,
               case_r2_time, case_r2_held_gaps, case_r2_piggyback, case_r2_leftisright, case_r2_pitch_open_devices,
               case_r2_honest, case_r2_precision, case_r3_attack, case_r3_honest, case_r3_perf):
        print("%s:" % fn.__name__)
        fn()
        print("")
    print("%d checks, %d failed" % (test_hidcheck.CHECKS, len(FAILED)))
    for f in FAILED:
        print("  FAILED: %s" % f)
    return 1 if FAILED else 0


if __name__ == "__main__":
    sys.exit(main())
