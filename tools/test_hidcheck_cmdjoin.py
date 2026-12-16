#!/usr/bin/env python3
"""P2391: the command join holds every REC command (cseq, sent angles, mover tick) to the journal frames labelled
with it; the accounting reads it. Synthetic frames/views/commands only. Every case of the P2391 round-1 reviews
(attack F1/S2 notes, honest H1-H5) has a test here or in the private real-file regression (attack_check.py)."""
import os
import sys
import time
import tracemalloc
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hidcheck
import rcptcheck

TICK = 0.01
U = 65536 / 360.0


def q(x):
    return round(x * U) / U


def view(line, yaw, pitch=0.0):
    return (line, 0, 0, 0, pitch, yaw, 0.0, 0.0, None)


def trace(moved=()):
    """An anglecause journal's trace with op-less moved baselines (line, or (line, pose)) (none: a plain journal)."""
    t = hidcheck.AngleCauseTrace()
    t.moved_baselines = lambda views: sorted((m if isinstance(m, tuple) else (m, (0.0, 0.0, 0.0)) for m in moved),
                                             key=lambda m: m[0])
    return t


class Run:
    """An honest client at 200 fps sending every second frame (100 Hz commands): frame k builds command 100 + k//2
    at time k*5 ms, turning `step` deg a frame; the server's mover tick of command c is its send time in ticks."""

    def __init__(self, n=400, step=0.1, every=2):
        self.frames, self.views, self.cmds = [], [], []
        line = 10
        for k in range(n):
            cmd = 100 + k // every
            self.frames.append([line, cmd, 1.0 + k * 0.005])
            yaw = (k * step + 180.0) % 360.0 - 180.0      # as CL_ClampPitch keeps an honest yaw
            self.views.append(view(line + 1, yaw))
            line += 3
            if k % every == every - 1:
                self.cmds.append([cmd, int(round((1.0 + k * 0.005) / TICK)), 0.0, q(yaw)])

    def join(self, tr="plain"):
        r = hidcheck.Report("synthetic")
        st = hidcheck.command_join(r, [tuple(f) for f in self.frames], self.views,
                                   trace() if tr == "plain" else tr, [tuple(c) for c in self.cmds], TICK)
        return r, st


class CommandJoin(unittest.TestCase):
    def test_honest_joins_every_inner_command(self):
        r, st = Run().join()
        self.assertEqual(r.info["cmdjoin_contradicted"] + r.info["cmdjoin_late"] + r.info["cmdjoin_unbounded"], 0)
        self.assertEqual(r.info["cmdjoin_open"], 2)       # the first and last have no frame on one side
        self.assertEqual(r.info["cmdjoin_joined"], len(st) - 2)

    def test_lied_angle_is_contradicted(self):
        run = Run()
        run.cmds[50][3] = q(run.cmds[50][3] + 27.0)
        r, st = run.join()
        self.assertEqual(st[run.cmds[50][0]], "contradicted")

    def test_review_h2_no_angle_trace_never_contradicts(self):
        run = Run()
        run.cmds[50][3] = q(run.cmds[50][3] + 27.0)
        r, st = run.join(tr=None)
        self.assertEqual(st[run.cmds[50][0]], "unknown")
        self.assertEqual(r.info["cmdjoin_contradicted"], 0)

    def test_review_h2_moved_baseline_in_the_window_is_unknown(self):
        run = Run()
        c = run.cmds[50][0]
        run.cmds[50][3] = q(run.cmds[50][3] + 27.0)
        inside = [f[0] for f in run.frames if f[1] == c][0] + 2
        r, st = run.join(tr=trace(moved=[inside]))
        self.assertEqual(st[c], "unknown")
        r, st = run.join(tr=trace(moved=[run.frames[-1][0] + 50]))   # one elsewhere does not excuse it
        self.assertEqual(st[c], "contradicted")

    def test_review_h2_predicted_snap_mid_command_mouse_against(self):
        """Honest review fixture 2: CL_AngleHistoryFollow rotates the P136 history at the snap and the command is the
        lerp of the rotated pre-snap sample and the first post-snap one; the predicted angleop is written ~RTT later,
        outside the window. With the snap's moved baseline in the trace, the command is unknown, not contradicted."""
        frames, views, cmds = [], [], []
        line, yaw, t, hist = 10, 0.0, 1.0, []
        snapk, rot, d = 5 * 40 + 3, 90.0, -0.3
        snapline = None
        for k in range(5 * 80):
            cmd = 100 + k // 5
            if k == snapk + 1:
                hist = [(ht, ha + rot) for ht, ha in hist]
                yaw += rot
                snapline = line + 2
            yaw += d if k > 5 * 30 else 0.05
            frames.append((line, cmd, t))
            views.append(view(line + 1, yaw))
            hist.append((t, yaw))
            line += 3
            if k % 5 == 4:
                when = t - 0.001
                (t0, a0), (t1, a1) = hist[-2], hist[-1]
                cmds.append((cmd, int(round(t / TICK)), 0.0, q(a0 + (a1 - a0) * (when - t0) / (t1 - t0))))
                hist = []
            t += 0.002
        for tr in (None, trace(moved=[snapline])):
            r = hidcheck.Report("synthetic")
            hidcheck.command_join(r, frames, views, tr, cmds, TICK)
            self.assertEqual(r.info["cmdjoin_contradicted"], 0)

    def test_relabel_stretching_one_window_leaves_commands_unjoined(self):
        run = Run()
        s = run.cmds[50][0]
        for f in run.frames:                    # review B F1: frames of s+1..s+9 relabelled s
            if s < f[1] < s + 10:
                f[1] = s
        r, st = run.join()
        self.assertTrue([c for c in range(s + 1, s + 10) if st.get(c) != "joined"], st)
        self.assertGreater(r.info["cmdjoin_unbounded"], 0)

    def test_relabel_with_lied_angles_is_off_the_clock(self):
        run = Run(step=0.0)                     # a still view: any window shows any of the commands' angles
        s = run.cmds[50][0]
        for f in run.frames:
            if s <= f[1] < s + 11:
                f[1] = s
        r, st = run.join()
        self.assertEqual(st[s], "late")
        self.assertTrue(all(st[c] in ("late", "unbounded") for c in range(s + 1, s + 11)), st)

    def test_documented_limit_two_command_relabel_on_a_still_view(self):
        """Below CMDJOIN_SPAN and CMDJOIN_LATE (two 10 ms commands): the join cannot see this relabel."""
        run = Run(step=0.0)
        s = run.cmds[50][0]
        for f in run.frames:
            if s < f[1] <= s + 2:
                f[1] = s
        r, st = run.join()
        self.assertEqual(r.info["cmdjoin_contradicted"] + r.info["cmdjoin_unbounded"] + r.info["cmdjoin_late"], 0)

    def test_gap_without_frames_is_unbounded_not_contradicted(self):
        run = Run()
        run.frames = [f for f in run.frames if not 150 <= f[1] < 160]
        r, st = run.join()
        self.assertEqual(r.info["cmdjoin_contradicted"], 0)
        self.assertGreater(r.info["cmdjoin_unbounded"], 0)

    def test_duplicate_command_number_joins_once(self):
        run = Run()
        run.cmds.insert(51, list(run.cmds[50]))
        r, st = run.join()
        self.assertEqual(r.info["cmdjoin_commands"], len(set(c[0] for c in run.cmds)))
        self.assertEqual(r.info["cmdjoin_contradicted"], 0)

    def test_send_moved_off_the_clock_is_late(self):
        run = Run()
        run.cmds[60][1] += 30
        r, st = run.join()
        self.assertEqual(st[run.cmds[60][0]], "late")

    def test_review_h1_labels_stepping_back_are_not_joined(self):
        """A backward label is the movesequence FAULT; the join (once O(segments x commands): 200 s) skips it."""
        run = Run(n=120000)
        for k, f in enumerate(run.frames):
            if k % 2:
                f[1] -= 1
        t0 = time.time()
        r, st = run.join()
        self.assertIsNone(st)
        self.assertEqual(r.info["cmdjoin_skipped"], "labels step back")
        self.assertLess(time.time() - t0, 5)

    def test_review_h1_budget(self):
        run = Run(n=40)
        r = hidcheck.Report("synthetic")
        with mock.patch.object(hidcheck, "CMDJOIN_MAX_COMMANDS", 5):
            self.assertIsNone(hidcheck.command_join(r, [tuple(f) for f in run.frames], run.views, trace(),
                                                    [tuple(c) for c in run.cmds], TICK))
        self.assertIn("budget", r.info["cmdjoin_skipped"])

    def test_review_h1_many_operations_stay_cheap(self):
        """Once commands x operations (300k x 30k: 267 s); operations are bisected per window now."""
        run = Run(n=100000)
        tr = trace()
        tr.operations = [{"line": 12 + 3 * (k * 20), "pre": (0.0, 0.0, 0.0), "post": (0.0, 0.0, 0.0)}
                         for k in range(4900)]
        t0 = time.time()
        r, st = run.join(tr=tr)
        self.assertLess(time.time() - t0, 20)
        self.assertEqual(r.info["cmdjoin_contradicted"], 0)

    def test_review_h3_last_session_only(self):
        """Honest review fixture 1: a resume restarts the netchan's numbers; the journal is the last session's.
        rec_commands keeps the last session: 1,498 joined / 0 contradicted (both sessions gave 2 / 1,496)."""
        def session(first, n, t0, yaw0, mt0, step):
            frames, views, cmds = [], [], []
            for k in range(n):
                cmd = first + k // 2
                frames.append([cmd, t0 + k * 0.005])
                views.append(yaw0 + k * step)
                if k % 2:
                    cmds.append((cmd, mt0 + int(round(k * 0.005 / TICK)), 0.0, q(yaw0 + k * step)))
            return frames, views, cmds
        _f1, _v1, c1 = session(3, 4000, 1.0, 10.0, 1000, 0.1)
        f2, v2, c2 = session(3, 3000, 60.0, -50.0, 9000, -0.07)
        frames, views, line = [], [], 10
        for (cmd, t), yaw in zip(f2, v2):
            frames.append((line, cmd, t))
            views.append(view(line + 1, yaw))
            line += 3

        class Rec:
            pass
        rec = Rec()
        both = c1 + c2
        rec.angles = ([c[1] for c in both], [c[3] for c in both], [c[2] for c in both])
        rec.angle_cmds = [c[0] for c in both]
        cmds = rcptcheck.rec_commands(rec)
        self.assertEqual(cmds, both)
        r = hidcheck.Report("synthetic")
        hidcheck.command_join(r, frames, views, trace(), cmds, TICK)
        self.assertEqual((r.info["cmdjoin_joined"], r.info["cmdjoin_contradicted"]), (1498, 0))
        # review 2: a journal of session one (labels 3..2002) is not held to the last session it overlaps
        frames1, views1, line = [], [], 10
        f1, v1, _c = session(3, 4000, 1.0, 10.0, 1000, 0.1)
        for (cmd, t), yaw in zip(f1, v1):
            frames1.append((line, cmd, t))
            views1.append(view(line + 1, yaw))
            line += 3
        r = hidcheck.Report("synthetic")
        self.assertIsNone(hidcheck.command_join(r, frames1, views1, trace(), cmds, TICK))
        self.assertEqual(r.info["cmdjoin_skipped"], "2 sessions overlap the journal's labels")

    def window_bomb(self, nviews, nops):
        """Review 2 B1: nviews views and nops operations inside one command's window."""
        run = Run(n=200)
        c = run.cmds[50][0]
        at = [f[0] for f in run.frames if f[1] == c][0]
        extra = [view(at + 1 + k / (nviews + nops + 2), 0.0) for k in range(nviews)]
        views = sorted(run.views + extra)
        tr = trace()
        tr.operations = [{"line": at + 1 + (nviews + k) / (nviews + nops + 2), "pre": (0.0, 0.0, 0.0),
                          "post": (0.0, 1.0, 0.0)} for k in range(nops)]
        r = hidcheck.Report("synthetic")
        tracemalloc.start()
        t0 = time.time()
        st = hidcheck.command_join(r, [tuple(f) for f in run.frames], views, tr, [tuple(x) for x in run.cmds], TICK)
        took = time.time() - t0
        peak = tracemalloc.get_traced_memory()[1]
        tracemalloc.stop()
        return st[c], took, peak

    def test_review2_b1_window_bombs_are_bounded(self):
        for nviews, nops in ((10000, 1000), (30000, 4900)):
            word, took, peak = self.window_bomb(nviews, nops)
            self.assertEqual(word, "unknown")
            self.assertLess(took, 5, (nviews, nops))
            self.assertLess(peak, 64 << 20, (nviews, nops))

    def test_review2_h1_angle_set_at_the_send_is_unknown(self):
        """CSQC set the angle at the send (!r, a save load): the next op-less moved baseline, after the window's
        closing `f` and before the following one, carries the sent angle."""
        run = Run()
        c = run.cmds[50][0]
        run.cmds[50][3] = q(77.0)
        nxt = [f[0] for f in run.frames if f[1] == c + 1]
        r, st = run.join(tr=trace(moved=[(nxt[0] + 2, (0.0, 77.0, 0.0))]))
        self.assertEqual(st[c], "unknown")
        r, st = run.join(tr=trace(moved=[(nxt[0] + 2, (0.0, 70.0, 0.0))]))        # another pose: no
        self.assertEqual(st[c], "contradicted")
        later = [f[0] for f in run.frames if f[1] == c + 2]
        r, st = run.join(tr=trace(moved=[(later[0] + 2, (0.0, 77.0, 0.0))]))      # past the next `f`: no
        self.assertEqual(st[c], "contradicted")

    def test_review_hitches_are_never_contradicted(self):
        """Honest review fixtures 3/4: a hitch over CL_SendCmd's 200 ms msec cap steps the clock; near the journal's
        end the local median still sits before it, so a few commands read late (never contradicted, never a fault)."""
        def plain(n, at, hitches):
            frames, views, cmds = [], [], []
            line, t, mt = 10, 1.0, 100.0
            for k in range(n):
                dt = hitches if k in at else 0.01
                t += dt
                frames.append((line, 100 + k, t))
                views.append(view(line + 1, 0.0))
                line += 3
                mt += min(dt, 0.2) / TICK
                cmds.append((100 + k, int(mt), 0.0, 0.0))
            return frames, views, cmds
        for at, h in (({1990}, 0.5), ({1000}, 0.5), ({1000, 1020}, 0.35)):
            r = hidcheck.Report("synthetic")
            f, v, c = plain(2000, at, h)
            hidcheck.command_join(r, f, v, trace(), c, TICK)
            self.assertEqual(r.info["cmdjoin_contradicted"], 0)
            self.assertLessEqual(r.info["cmdjoin_late"], 10)


class Accounting(unittest.TestCase):
    """P2391 step 3 reads the join through AngleCauseTrace.joined: every command in the range joined, 64 at most."""

    def trace(self, status):
        t = hidcheck.AngleCauseTrace()
        t.cmdjoin = status
        return t

    def test_all_joined(self):
        self.assertTrue(self.trace({c: "joined" for c in range(10, 20)}).joined(10, 19))

    def test_one_command_not_joined_refuses(self):
        for s in ("contradicted", "unknown", "unbounded", "late", "open"):
            st = {c: "joined" for c in range(10, 20)}
            st[15] = s
            self.assertFalse(self.trace(st).joined(10, 19), s)

    def test_a_command_the_server_never_ran_refuses(self):
        st = {c: "joined" for c in range(10, 20)}
        del st[12]
        self.assertFalse(self.trace(st).joined(10, 19))

    def test_too_wide_or_reversed_refuses(self):
        st = {c: "joined" for c in range(0, 200)}
        self.assertFalse(self.trace(st).joined(0, 100))
        self.assertFalse(self.trace(st).joined(20, 10))

    def test_no_join_refuses(self):
        self.assertFalse(self.trace(None).joined(10, 19))
        self.assertFalse(self.trace({}).joined(10, 19))


class PredictedSnap(unittest.TestCase):
    """Attack review F1: a predicted teleport snap at or before lastseq must land on the server's target; one after
    it (+1) needs lastseq's window and the view the snap left within STEER_MAX of lastcmd. Frames labelled 100+k at
    lines 10+10k, each with a view; lastseq 110, ack 113; yaw only."""
    LASTSEQ, ACK, T = 110, 113, 50.0

    def build(self, off, P, lastcmd, pose, spread=0.0, joined=True, wired=None):
        t = hidcheck.AngleCauseTrace()
        frames, views = [], []
        for k in range(20):
            line = 10 + 10 * k
            frames.append((line, 100 + k, 1.0 + 0.01 * k))
            yaw = lastcmd + (spread * (k % 2) if 100 + k in (self.LASTSEQ - 1, self.LASTSEQ) else 0.0)
            views.append(view(line + 1, yaw))
        ks = self.LASTSEQ + off - 100                 # the snap's frame: builds lastseq + off
        prev = view(10 + 10 * ks - 5, P)
        views.append(prev)
        views.sort()
        snap = (10 + 10 * ks + 2, prev, (0.0, pose, 0.0))
        oline = 10 + 10 * (self.ACK - 100 - 1) + 5
        op = {"line": oline, "nonce": "n", "opid": 1, "pre": (0.0, 0.0, 0.0), "post": (0.0, 0.0, 0.0)}
        t.frames = frames
        t._views = views
        t.operations = [op]
        t.snap_candidates = [snap]
        value = (0.0, self.T - lastcmd if wired is None else wired, 0.0)
        acct = (0.0, pose, 0)
        t.predicted_candidates = [(oline + 1, [(op, "delta", value)], acct)]
        t.authority = {("n", 1): {"lastseq": self.LASTSEQ, "ack": {"cmdseq": self.ACK}, "target": (0.0, self.T, 0.0),
                                  "lastcmd": (0, int(round(lastcmd * U)), 0)}}
        t.cmdjoin = {c: "joined" for c in range(90, 130)} if joined else {}
        r = hidcheck.Report("synthetic")
        r.info.update(anglecause_observations_complete=True, anglecause_accounted_operations=0,
                      anglecause_accounted_frames=0, anglecause_unbound_frames=2)
        bases, unbound = {}, {snap[0], oline + 1}
        t.account_predicted(r, bases, unbound)
        return r, bases, unbound

    def test_honest_on_target_at_label_0_and_minus_2(self):
        for off in (0, -2):
            r, bases, unbound = self.build(off, P=10.0, lastcmd=q(10.0), pose=self.T)
            self.assertEqual(r.info["anglecause_predicted_accounted"], 1, off)

    def test_f1_label_0_and_minus_2_off_target_refused(self):
        """A-label0-turn60-free25 / A-labelm2: lastcmd = P - F, the snap rotates by the wired T - lastcmd and lands
        at T + F; it matches the wired rotation exactly but not the target."""
        for off, F in ((0, 25.0), (0, 84.0), (-1, 25.0), (-2, 29.48)):
            lastcmd = q(10.0 - F)
            r, _b, _u = self.build(off, P=10.0, lastcmd=lastcmd, pose=10.0 + (self.T - lastcmd))
            self.assertEqual(r.info["anglecause_predicted_accounted"], 0, (off, F))

    def test_honest_plus_1(self):
        r, bases, unbound = self.build(1, P=10.0, lastcmd=q(10.0), pose=10.0 + (self.T - q(10.0)))
        self.assertEqual(r.info["anglecause_predicted_accounted"], 1)
        self.assertEqual(r.info["anglecause_accounted_operations"], 1)        # review: counters follow
        self.assertEqual(r.info["anglecause_unbound_frames"], len(unbound))
        self.assertEqual(r.info["anglecause_accounted_frames"], len(bases))

    def test_f1_plus_1_lastcmd_away_from_the_snapped_view_refused(self):
        lastcmd = q(10.0 - 25.0)
        r, _b, _u = self.build(1, P=10.0, lastcmd=lastcmd, pose=10.0 + (self.T - lastcmd))
        self.assertEqual(r.info["anglecause_predicted_accounted"], 0)

    def test_f1_plus_1_wide_lastseq_window_refused(self):
        """B-label1-flick100 / the min0 residual: lastseq's window spans 8.5 deg."""
        r, _b, _u = self.build(1, P=10.0, lastcmd=q(10.0), pose=10.0 + (self.T - q(10.0)), spread=8.5)
        self.assertEqual(r.info["anglecause_predicted_accounted"], 0)

    def test_not_joined_refused(self):
        r, _b, _u = self.build(0, P=10.0, lastcmd=q(10.0), pose=self.T, joined=False)
        self.assertEqual(r.info.get("anglecause_predicted_accounted", 0), 0)

    def test_review_h5_error_accounts_nothing(self):
        with mock.patch.object(hidcheck.AngleCauseTrace, "snap_licensed", side_effect=RuntimeError("x")):
            r, bases, unbound = self.build(0, P=10.0, lastcmd=q(10.0), pose=self.T)
        self.assertEqual(r.info["anglecause_predicted_accounted"], 0)
        self.assertEqual(bases, {})


class Gate(unittest.TestCase):
    """Review 2: journal OK requires cmdjoin_contradicted == 0 (fleet: 0 honest contradicted after H1/H2)."""

    def word(self, **info):
        h = hidcheck.Report("synthetic")
        h.info.update(identity_judged=10, identity_unresolved=0, **info)
        return rcptcheck.journal_word(h)

    def test_clean_join_reads_ok(self):
        self.assertEqual(self.word(cmdjoin_contradicted=0, cmdjoin_unknown=3), "OK")
        self.assertEqual(self.word(), "OK")             # no join ran: as before

    def test_a_contradicted_command_is_never_ok(self):
        self.assertEqual(self.word(cmdjoin_contradicted=1), "BLIND")


class ReaderErrors(unittest.TestCase):
    def test_review_h5_join_error_keeps_the_identity(self):
        import test_hidcheck as th
        j = th.Journal()
        yaw = 0.0
        for i in range(30):
            j.frame(3000 + i)
            j.mouse(1, 0)
            yaw += j.k
            j.view(1, 0, 10.0, yaw)
        data = j.end().encode()
        with mock.patch.object(hidcheck, "command_join", side_effect=RuntimeError("boom")):
            h = hidcheck.check_hid("synthetic.hid", data=data,
                                   angle_authority={"nonce": None, "operations": {}, "commands": [(1, 1, 0.0, 0.0)]})
        self.assertIn("identity_frames", h.info)
        self.assertEqual(h.info["cmdjoin_skipped"], "join error (RuntimeError)")


if __name__ == "__main__":
    unittest.main()
