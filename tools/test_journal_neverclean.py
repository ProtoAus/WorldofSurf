#!/usr/bin/env python3
"""P2170: journal shapes that are judged frame by frame as before (their faults stand) but never read clean.

Each case is a journal the parent reader called OK although nothing in it shows the turn came from the counts: a
scale changed around one frame, a view past pitch 90, a view that moved on a frame the identity does not govern, a
pre-312 header with a view delta no raw report backs, and (relative allowance) a header gain large enough that a
fraction of a count turns degrees. Controls: the same journals without the edit read OK.
"""
import unittest

import hidcheck
import rcptcheck
from test_hidcheck import Journal

INPUT = [("in_xflip", "0", "0"), ("sensitivity", "0.3", "0.5"), ("m_yaw", "0.022", "0.022"),
         ("m_pitch", "0.022", "0.022"), ("m_filter", "0", "0"), ("m_accel", "0", "0")]


def word(text):
    h = hidcheck.check_hid("_neverclean.hid", data=text.encode())
    return rcptcheck.journal_word(h), h


def turning(j, frames, start=(0.0, 30.0), dx=10, dy=0, label=0, edit=None):
    """`frames` ordinary mouse frames; edit(i, j, pose) may write extra lines before frame i and return the view
    pose that frame shows instead."""
    p, y = start
    if label == 0:
        j.view(0, 0, p, y)
    for i in range(frames):
        j.frame(label + i + 1)
        j.mouse(dx, dy)
        p, y = p + j.kp * dy, y + j.k * dx
        if edit is not None:
            got = edit(i, j, (p, y))
            if got is not None:
                p, y = got
        j.view(dx, dy, p, y)
    return p, y


class NeverClean(unittest.TestCase):
    def assertWord(self, text, want, why=None):
        got, h = word(text)
        self.assertEqual(got, want, (h.faults, h.info.get("identity_blind")))
        if why is not None:
            self.assertEqual(h.info.get("identity_blind"), why)
        return h

    def test_control_reads_ok(self):
        for inputcvars in (None, INPUT):
            j = Journal(inputcvars=inputcvars)
            turning(j, 20)
            self.assertWord(j.end(), "OK")

    def test_scale_changed_around_one_frame(self):
        # one `c m_yaw` before a frame and its undo after: the counts explain a 1.5 deg turn they could not make
        def edit(i, j, pose):
            if i == 10:
                j.lines.insert(len(j.lines) - 2, 'c 0 m_yaw "0.5"')     # before this frame's f
                return pose[0], pose[1] - j.k * 10 - 0.5 * 0.3 * 10
            if i == 11:
                j.lines.insert(len(j.lines) - 2, 'c 0 m_yaw "0.022"')
            return None
        j = Journal()
        turning(j, 20, edit=edit)
        self.assertWord(j.end(), "BLIND", "the input scale or sign changed during the journal")

    def test_scale_set_to_zero(self):
        j = Journal()
        turning(j, 5)
        j.lines.append('c 0 m_yaw "0"')
        j.frame(6)
        j.view(0, 0, 0.0, 75.0)          # a 45 deg jump the zero scale leaves unjudged
        turning(j, 5, start=(0.0, 75.0), label=6, dx=0)
        self.assertWord(j.end(), "BLIND")

    def test_faults_stand_beside_a_scale_change(self):
        def edit(i, j, pose):
            if i == 3:
                j.lines.insert(len(j.lines) - 2, 'c 0 sensitivity "0.3"')
            if i == 12:
                return pose[0], pose[1] + 5.0      # the pitch holds, the yaw does not: a fault
            return None
        j = Journal()
        turning(j, 20, edit=edit)
        got, h = word(j.end())
        self.assertEqual(got, "FAULT")
        self.assertTrue(any("YAW IDENTITY BROKEN" in f for f in h.faults), h.faults)

    def test_view_past_pitch_90(self):
        j = Journal()
        turning(j, 4)
        j.frame(5)
        j.mouse(0, 14394)
        p = j.kp * 14394                      # 95.0004
        j.view(0, 14394, p, 30.0 + j.k * 40)
        turning(j, 6, start=(p, 30.0 + j.k * 40), label=5)
        self.assertWord(j.end(), "BLIND", "a view at or past pitch 90")

    def test_view_moved_on_an_ungoverned_frame(self):
        for moved, want in ((True, "BLIND"), (False, "OK")):
            with self.subTest(moved=moved):
                j = Journal()
                p, y = turning(j, 8)
                j.frame(9)
                j.view(0, 0, p, y + (20.0 if moved else 0.0), flags=hidcheck.VF_FREE)   # out on a free frame...
                j.frame(10)
                j.view(0, 0, p, y, flags=hidcheck.VF_FREE)                              # ...and back
                turning(j, 8, start=(p, y), label=10)
                self.assertWord(j.end(), want)

    def test_pre312_view_delta_with_no_report(self):
        # the 30 Nov review C old-header shape: a frame whose view delta no raw report backs. Before, a note and OK.
        j = Journal()
        turning(j, 6)
        j.frame(7)
        j.view(10, 0, 0.0, 30.0 + j.k * 70)       # 10 counts, no `m` for them
        turning(j, 6, start=(0.0, 30.0 + j.k * 70), label=7)
        self.assertWord(j.end(), "BLIND", "counts join unanswerable: no Patch 312 input header")

    def test_fraction_of_a_count_under_a_huge_gain(self):
        # 30 Nov review C: sensitivity 1e6 makes 1e-4 of a count a 2.2 deg turn; no raw report backs it. The fixed
        # 1e-3-count allowance passed it; the allowance relative to the sum does not.
        j = Journal(sens=1e6, inputcvars=INPUT)
        p, y = 0.0, 30.0
        j.view(0, 0, p, y)
        for i in range(12):
            j.frame(i + 1)
            y += j.k * 1e-4
            j.view(1e-4, 0, p, y)
        got, h = word(j.end())
        self.assertEqual(got, "FAULT")
        self.assertTrue(any("COUNTS JOIN BROKEN" in f for f in h.faults), h.faults)

    def test_large_sums_round_in_print_without_breaking(self):
        # seven reports of 333333 sum to 2333331, which %g prints as 2.33333e+06: one count apart, well inside
        # the print's own six digits. The fixed allowance called that a break.
        j = Journal(sens=1e-6, inputcvars=INPUT)
        p, y = 0.0, 30.0
        j.view(0, 0, p, y)
        for i in range(6):
            j.frame(i + 1)
            for _ in range(7):
                j.mouse(333333, 0)
            y += j.k * 2333331
            j.view(2333331, 0, p, y)
        got, h = word(j.end())
        self.assertNotEqual(got, "FAULT", h.faults)
        self.assertEqual(h.info.get("join_broke"), 0, h.info)

    def test_declared_transform_or_absolute_input(self):
        # one added `d` declaring the reports' sum frees the view's own count (here 50 counts claimed from 10 reported);
        # one `a` makes the frame unjoinable. The identity then holds on the claimed count: before, OK.
        for kind in ("d", "a", None):
            with self.subTest(kind=kind):
                j = Journal(inputcvars=INPUT)
                p, y = turning(j, 6)
                j.frame(7)
                j.mouse(10, 0)
                claimed = 10
                if kind == "d":
                    j.lines.append("d 0 10 0")
                    claimed = 50
                elif kind == "a":
                    j.abspos(0.5, 0.5)
                    claimed = 50
                y += j.k * claimed
                j.view(claimed, 0, p, y)
                turning(j, 6, start=(p, y), label=7)
                got, h = word(j.end())
                self.assertEqual(got, "OK" if kind is None else "BLIND", (h.faults, h.info.get("identity_blind")))

    def test_view_exactly_at_pitch_90(self):
        j = Journal()
        turning(j, 4)
        j.frame(5)
        j.mouse(0, 0)
        j.view(0, 0, 90.0, 30.0 + j.k * 40)
        turning(j, 6, start=(90.0, 30.0 + j.k * 40), label=5, dy=0)
        self.assertWord(j.end(), "BLIND", "a view at or past pitch 90")

    def test_gain_no_mouse_setting_makes(self):
        # sensitivity 1e12: a 1.1e-10-count delta is a 5 deg turn under the counts join's floor
        j = Journal(sens=1e12, inputcvars=INPUT)
        p, y = 0.0, 30.0
        j.view(0, 0, p, y)
        for i in range(12):
            j.frame(i + 1)
            j.mouse(1e-10, 0)
            y += j.k * 1e-10
            j.view(1e-10, 0, p, y)
        self.assertWord(j.end(), "BLIND", "a gain past 3 deg per count")

    def test_first_view_not_the_chain_start(self):
        j = Journal()
        j.view(0, 0, 0.0, 30.0, flags=hidcheck.VF_FREE)
        turning(j, 10, start=(0.0, 60.0), label=0)       # its own first view is the seed, 30 deg from the real first
        self.assertWord(j.end(), "BLIND", "the view moved before the first governed frame")

    def test_pitch_moved_where_it_is_not_judged(self):
        # +strafe on the y axis (counts go to forwardmove), and a journal whose pitch scale is 0
        j = Journal()
        p, y = turning(j, 6)
        j.frame(7)
        j.mouse(10, 0)
        y += j.k * 10
        j.view(10, 0, p + 8.0, y, flags=hidcheck.VF_STRAFE_Y)
        j.frame(8)
        j.mouse(10, 0)
        y += j.k * 10
        j.view(10, 0, p, y, flags=hidcheck.VF_STRAFE_Y)
        turning(j, 6, start=(p, y), label=8)
        self.assertNotEqual(word(j.end())[0], "OK")
        j = Journal()
        j.lines[j.lines.index("m_pitch 0.022")] = "m_pitch 0"
        p, y = turning(j, 6)
        j.frame(7)
        j.mouse(10, 0)
        y += j.k * 10
        j.view(10, 0, p + 8.0, y)
        turning(j, 6, start=(p + 8.0, y), label=7)
        self.assertNotEqual(word(j.end())[0], "OK")

    def test_pitch_clamp_gate_needs_a_bound(self):
        # honest: pushing up at 89 stays at 89 (abstains). Forged: from 60, counts that would cross 89 but a view
        # that lands at 75 -- no bound -- is judged, not waved through
        for land, want_fault in ((89.0, False), (75.0, True)):
            with self.subTest(land=land):
                j = Journal()
                p, y = turning(j, 6, start=(60.0 if land != 89.0 else 88.9, 30.0), dy=0)
                j.frame(7)
                j.mouse(0, 5000)
                y += 0.0
                j.view(0, 5000, land, y)
                turning(j, 6, start=(land, y), label=7, dy=0)
                got, h = word(j.end())
                self.assertEqual(got == "FAULT", want_fault, (h.faults, h.info.get("identity_blind")))

    def test_fractional_reports_round_honestly(self):
        # review A F1: Wayland delivers counts in 1/256 steps; several per frame, each printed to six digits
        j = Journal(inputcvars=INPUT)
        p, y = 0.0, 30.0
        j.view(0, 0, p, y)
        for i in range(300):
            j.frame(i + 1)
            # large reports that nearly cancel: each loses up to 5e-6 of itself to %g, the small sum does not
            parts = [(30000 + (i * 37 + n * 101) % 997) / 256.0 * (1 if n % 2 == 0 else -1) + 1.0 / 3.0
                     for n in range(5)]
            for part in parts:
                j.mouse(part, 0)
            total = float("%g" % sum(parts))      # the engine prints the unrounded sum; each report prints rounded
            y += j.k * total
            j.view(total, 0, p, y)
        got, h = word(j.end())
        self.assertNotEqual(got, "FAULT", h.faults)
        self.assertEqual(h.info.get("join_broke"), 0, h.info)

    def test_reports_that_reverse_within_a_frame(self):
        # review A R4-1: 1/256-step reports of both signs in one frame (a strafe switch, jitter) keep each report's
        # print rounding however much they cancel: never a fault; past what the net sum carries, never clean
        import math, random, struct
        f32 = lambda v: struct.unpack("<f", struct.pack("<f", v))[0]
        kyw = f32(-f32(0.022) * f32(f32(0.3) * f32(1.0)))
        rng = random.Random(5)
        j = Journal(inputcvars=INPUT)
        p, y = 5.0, 30.0
        j.view(0, 0, p, y)
        for i in range(600):
            j.frame(i + 1)
            xs = [round(rng.uniform(-30, 30) * 256) / 256.0 for _ in range(8)]
            for v in xs:
                j.mouse(v, 0)
            y = f32(y + f32(kyw * f32(sum(xs))))
            j.view(sum(xs), 0, p, y)
        got, h = word(j.end())
        self.assertNotEqual(got, "FAULT", h.faults[:1])
        self.assertEqual(h.info.get("join_broke"), 0, h.info)
        self.assertGreater(h.info.get("join_rounded"), 0, h.info)
        self.assertIn("within the print's rounding", h.info.get("identity_blind"))

    def test_print_rounding_tiers(self):
        # +-900.996 cancelling beside 10.5 counts: the net carries 3e-4 counts (clean), the prints 1.1e-3 (never
        # clean), past that broken. A pair whose net still carries the print's loss: clean (pins the net bound's +8).
        for pair, extra, want in ((900.996, 1e-4, "OK"), (900.996, 9e-4, "BLIND"), (900.996, 3e-3, "FAULT")):
            with self.subTest(pair=pair, extra=extra):
                j = Journal(inputcvars=INPUT)
                p, y = turning(j, 6)
                j.frame(7)
                j.mouse(10, 0)
                j.mouse(pair, 0)
                j.mouse(-pair, 0)
                j.mouse(0.5, 0)
                claimed = 10.5 + extra
                y += j.k * claimed
                j.view(claimed, 0, p, y)
                turning(j, 6, start=(p, y), label=7)
                got, h = word(j.end())
                self.assertEqual(got, want, (h.faults[:1], h.info.get("identity_blind")))
        j = Journal(inputcvars=INPUT)        # true 10.00390625 and -10: prints 10.0039 and -10, the sum 0.00390625
        p, y = turning(j, 6)
        j.frame(7)
        j.mouse(10.00390625, 0)
        j.mouse(-10, 0)
        y += j.k * 0.00390625
        j.view(0.00390625, 0, p, y)
        turning(j, 6, start=(p, y), label=7)
        self.assertWord(j.end(), "OK")
        # the delta's own print: 100, +-1000 (whole-looking, each up to 5e-3 off in a fractional frame) and 0.5; the
        # view's 100.511 is 0.011 over, inside the reports' 0.0105 only with the delta's 5e-4
        j = Journal(inputcvars=INPUT)
        p, y = turning(j, 6)
        j.frame(7)
        for v in (100, 1000, -1000, 0.5):
            j.mouse(v, 0)
        y += j.k * 100.511
        j.view(100.511, 0, p, y)
        turning(j, 6, start=(p, y), label=7)
        self.assertWord(j.end(), "BLIND", "1 frame(s) join only within the print's rounding of reports that cancel")

    def test_cancelling_reports_widen_nothing(self):
        # review B R2 M1: +P and -P add nothing to the sum; whole reports print exactly, so they widen no allowance.
        # A 5 deg turn on 10 reported counts faults however large the pair. Fractional pairs past FRACTION_MAX in
        # one frame: never clean.
        # (a report of 1e6 or more prints rounded, so it counts as fractional: past the cap, never clean; "1e+09"
        # can be 5000 counts off what was sent, so a turn inside its print rounding is never clean, not a fault,
        # review A R4-1; 999.5's pair: 5e-4 of a count rounded off each)
        for pair, turn, want in ((2e7, 5.0, "FAULT"), (99999, 5.0, "FAULT"), (1500.5, 5.0, "FAULT"),
                                 (1e9, 5.0, "BLIND"), (1e6 + 0.5, 0.05, "BLIND"), (2e4 + 0.5, 5.0, "FAULT"),
                                 (999.5, 0.0005 * 0.0066, "BLIND"), (999.5, 0.002 * 0.0066, "FAULT"),
                                 (900, 0.005 * 0.0066, "FAULT")):     # whole pair under the cap, 0.005 of a count
            with self.subTest(pair=pair, turn=turn):
                j = Journal(inputcvars=INPUT)
                p, y = turning(j, 6)
                j.frame(7)
                j.mouse(10, 0)
                j.mouse(pair, 0)
                j.mouse(-pair, 0)
                claimed = 10 + turn / -j.k
                y += j.k * claimed
                j.view(claimed, 0, p, y)
                turning(j, 6, start=(p, y), label=7)
                got, h = word(j.end())
                self.assertEqual(got, want, (h.faults[:1], h.info.get("identity_blind")))

    def test_fractional_reports_past_the_cap(self):
        # one frame of 2500.5 fractional counts that joins exactly: past FRACTION_MAX, never clean
        j = Journal(inputcvars=INPUT)
        p, y = turning(j, 3)
        j.frame(4)
        j.mouse(2500.5, 0)
        y += j.k * 2500.5
        j.view(2500.5, 0, p, y)
        turning(j, 4, start=(p, y), label=4)
        self.assertWord(j.end(), "BLIND", "fractional reports past 2000 counts in one frame")
        j = Journal(inputcvars=INPUT)          # 1999.5 is under the cap: clean (pins the cap from above)
        p, y = turning(j, 3)
        j.frame(4)
        j.mouse(1999.5, 0)
        y += j.k * 1999.5
        j.view(1999.5, 0, p, y)
        turning(j, 4, start=(p, y), label=4)
        self.assertWord(j.end(), "OK")

    def test_counts_not_in_the_engine_form(self):
        # the engine prints m and v counts with %g; "10.0" or "1000.004" is not its output
        j = Journal(inputcvars=INPUT)
        p, y = turning(j, 3)
        j.frame(4)
        j.mouse(10, 0)
        j.lines[-1] = j.lines[-1].replace(" 10 0", " 10.0 0")
        y += j.k * 10
        j.view(10, 0, p, y)
        turning(j, 4, start=(p, y), label=4)
        self.assertWord(j.end(), "BLIND", "1 count(s) not in the engine's %g form")
        # one field alone: a mouse line's y, a view line's x
        for kind, src, dst in (("m", " 10 0", " 10 0.0"), ("v", "v 30 10 0", "v 30 10.0 0")):
            with self.subTest(kind=kind):
                j = Journal(inputcvars=INPUT)
                p, y = turning(j, 3)
                j.frame(4)
                j.mouse(10, 0)
                if kind == "m":
                    j.lines[-1] = j.lines[-1].replace(src, dst)
                y += j.k * 10
                j.view(10, 0, p, y)
                if kind == "v":
                    assert j.lines[-1].startswith(src), j.lines[-1]
                    j.lines[-1] = j.lines[-1].replace(src, dst, 1)
                turning(j, 4, start=(p, y), label=4)
                self.assertWord(j.end(), "BLIND", "1 count(s) not in the engine's %g form")

    def test_whole_reports_print_exactly(self):
        # review B R2 M2: 1000 whole counts and a view 0.004 counts above them: broken (whole sums print exactly)
        # (the line is written by hand: a client may print more digits than the engine's %g)
        j = Journal(inputcvars=INPUT)
        p, y = 0.0, 30.0
        j.view(0, 0, p, y)
        for i in range(6):
            j.frame(i + 1)
            j.mouse(1000, 0)
            dx = 1000.004 if i == 3 else 1000
            y += j.k * dx
            j.lines.append("v 30 %.3f 0 0 %.6f %.6f 0.000000 0.000000" % (dx, p, y))
        got, h = word(j.end())
        self.assertEqual(got, "FAULT", h.info.get("identity_blind"))
        self.assertTrue(any("COUNTS JOIN BROKEN" in f for f in h.faults), h.faults)

    def test_old_form_views_mid_journal(self):
        # review B R2 M3: two seven-field views in a current journal hide a pitch move out and back
        j = Journal()
        p, y = turning(j, 6)
        j.frame(7)
        j.view_pre305(0, 0, p + 30.0, y)
        j.frame(8)
        j.view_pre305(0, 0, p, y)
        turning(j, 6, start=(p, y), label=8)
        self.assertWord(j.end(), "BLIND", "views in both the old and the current form")

    def test_first_view_off_the_pitch_chain(self):
        # review B R2 M4: a first view flagged +strafe-y leaves the pitch chain; the next view's pitch would be its seed
        j = Journal()
        j.view(0, 0, 0.0, 30.0, flags=hidcheck.VF_STRAFE_Y)
        turning(j, 10, start=(30.0, 30.0), label=0)
        self.assertWord(j.end(), "BLIND", "the pitch moved before the first frame that governs it")

    def test_pitch_clamp_bound_is_signed(self):
        # review B R2 M5: pushing down (+) from 60 may stop at +80 or +89, never at -70's magnitude on the other side
        for land, want_fault in ((80.0, False), (70.0, True)):
            with self.subTest(land=land):
                j = Journal()
                p, y = turning(j, 6, start=(60.0, 30.0), dy=0)
                j.frame(7)
                j.mouse(0, 5000)
                j.view(0, 5000, land, y)
                turning(j, 6, start=(land, y), label=7, dy=0)
                got, h = word(j.end())
                self.assertEqual(got == "FAULT", want_fault, (h.faults[:1], h.info.get("identity_blind")))

    def test_restore_at_the_pitch_limit(self):
        # review A R2 G1: a save restored at the lobby's 89 comes over the wire as 89.000244; the client clamps it back
        # to 89 while the player pushes on: not a fault
        import struct
        from test_anglecause import NONCE, bits, server
        f32 = lambda v: struct.unpack("<f", struct.pack("<f", v))[0]
        j = Journal()
        j.lines.insert(1, "anglecause 1")
        pose = (80.0, 30.0, 0.0)
        j.view(0, 0, pose[0], pose[1])
        j.lines += ["anglebaseline 0 1 " + bits(pose), "angleend 0 1 " + bits(pose) + " 1"]
        raw = "0a" + struct.pack("<hhh", 16202, 5461, 0).hex()       # 89.000244, 29.998169
        target = hidcheck.angle_wire("qwabs2n", raw)
        j.lines.append("angleop 0 %s 1 7 qwabs2n %s direct %s %s 2" % (NONCE, raw, bits(pose), bits(target)))
        j.frame(1)
        j.mouse(0, 50)
        out = (89.0, f32(target[1]), 0.0)
        j.view(0, 50, out[0], out[1])
        j.lines += ["anglebaseline 0 2 " + bits(target), "angleend 0 2 %s 2" % bits(out)]
        turning(j, 6, start=(89.0, out[1]), label=1, dy=0)
        text = j.end()
        h = hidcheck.check_hid("_neverclean.hid", data=text.encode(),
                               angle_authority={"nonce": NONCE, "operations": {(NONCE, 1): server("qwabs2n", raw, 1)}})
        self.assertFalse(h.faults, h.faults)
        self.assertEqual(h.info.get("anglecause_accounted_operations"), 1, h.info)
        # review A R3 H1: the same restore with no pitch counts on that frame: clamped on the side it started on
        j2 = text.replace("m 0 0 0 50", "m 0 0 0 0").replace("v 30 0 50 0 89.000000", "v 30 0 0 0 89.000000")
        h2 = hidcheck.check_hid("_neverclean.hid", data=j2.encode(),
                                angle_authority={"nonce": NONCE, "operations": {(NONCE, 1): server("qwabs2n", raw, 1)}})
        self.assertFalse(h2.faults, h2.faults)
        self.assertEqual(rcptcheck.journal_word(h2), "OK", h2.info.get("identity_blind"))

    def test_restore_at_the_client_ceiling(self):
        # review A R4-3: a save restored at 89.9 comes over the wire as 89.901123 (0.0011 past); the client clamps it
        # to float32 89.9 while the player pushes down: not a fault (pins the overshoot cap above 0.0011)
        import struct
        from test_anglecause import NONCE, bits, server
        f32 = lambda v: struct.unpack("<f", struct.pack("<f", v))[0]
        j = Journal()
        j.lines.insert(1, "anglecause 1")
        pose = (20.0, 30.0, 0.0)
        j.view(0, 0, pose[0], pose[1])
        j.lines += ["anglebaseline 0 1 " + bits(pose), "angleend 0 1 " + bits(pose) + " 1"]
        raw = "0a" + struct.pack("<hhh", int(round(89.9 * 65536 / 360)), 5461, 0).hex()
        target = hidcheck.angle_wire("qwabs2n", raw)
        self.assertGreater(target[0] - f32(89.9), 0.001)
        j.lines.append("angleop 0 %s 1 7 qwabs2n %s direct %s %s 2" % (NONCE, raw, bits(pose), bits(target)))
        j.frame(1)
        j.mouse(0, 50)
        out = (f32(89.9), f32(target[1]), 0.0)
        j.view(0, 50, out[0], out[1])
        j.lines += ["anglebaseline 0 2 " + bits(target), "angleend 0 2 %s 2" % bits(out)]
        turning(j, 6, start=(out[0], out[1]), label=1, dy=0)
        h = hidcheck.check_hid("_neverclean.hid", data=j.end().encode(),
                               angle_authority={"nonce": NONCE, "operations": {(NONCE, 1): server("qwabs2n", raw, 1)}})
        self.assertFalse(h.faults, h.faults)

    def test_client_ceiling_89_9(self):
        # a server whose maxpitch is past the client's 89.9 limits: pushing down there stays at float32 89.9, pushing
        # up at -89.9 stays at -89.9 (review A R3 H5)
        import struct
        for sign in (1, -1):
            with self.subTest(sign=sign):
                top = struct.unpack("<f", struct.pack("<f", 89.9 * sign))[0]
                j = Journal()
                p, y = turning(j, 4, start=(89.8 * sign, 30.0), dy=0)
                for n in range(4):
                    j.frame(5 + n)
                    j.mouse(5, 30 * sign)
                    y += j.k * 5
                    j.view(5, 30 * sign, top, y)
                got, h = word(j.end())
                self.assertNotEqual(got, "FAULT", h.faults)

    def test_restore_overshoot_is_capped(self):
        # review B R3 Q1: from the 89.9 ceiling a push down must stay there; dropping to 89 is 0.9 deg against the
        # counts, far past any wire overshoot (<= 0.0012 deg), and is judged
        import struct
        top = struct.unpack("<f", struct.pack("<f", 89.9))[0]
        j = Journal()
        p, y = turning(j, 4, start=(top, 30.0), dy=0)
        j.frame(5)
        j.mouse(5, 30)
        y += j.k * 5
        j.view(5, 30, 89.0, y)
        turning(j, 4, start=(89.0, y), label=5, dy=0)
        got, h = word(j.end())
        self.assertEqual(got, "FAULT", h.info.get("identity_blind"))

    def test_clamp_only_against_the_push(self):
        # at -89 (looking up) a push down far past the envelope must move the view; staying on -89 is counts ignored,
        # not a clamp (a bound counts only on the side the counts push toward)
        j = Journal()
        p, y = turning(j, 4, start=(-89.0, 30.0), dy=0)
        j.frame(5)
        j.mouse(5, 30000)
        y += j.k * 5
        j.view(5, 30000, -89.0, y)
        turning(j, 4, start=(-89.0, y), label=5, dy=0)
        got, h = word(j.end())
        self.assertEqual(got, "FAULT", h.info.get("identity_blind"))

    def test_absolute_record_that_fed_nothing(self):
        # a pointer-enter/warp 'a' record in a window whose view still equals its relative reports: checked as usual
        j = Journal(inputcvars=INPUT)
        p, y = turning(j, 3)
        j.frame(4)
        j.abspos(0.5, 0.5)
        j.mouse(10, 0)
        y += j.k * 10
        j.view(10, 0, p, y)
        turning(j, 6, start=(p, y), label=4)
        got, h = word(j.end())
        self.assertEqual(got, "OK", (h.faults, h.info.get("identity_blind")))
        self.assertEqual(h.info.get("join_unjoinable"), 1, h.info)       # still counted unjoinable


if __name__ == "__main__":
    unittest.main()
