#!/usr/bin/env python3
"""Offline tests of the Momentum API gate, including both map collectors.

Set MAPWATCH_UNDER_TEST to an exact held deployment candidate to run the
integration cases against those bytes. No real request is made.
"""
import contextlib
from email.utils import formatdate
import importlib.util
import io
import json
import os
from pathlib import Path
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

import test_mapwatch as T

if os.environ.get("MAPWATCH_UNDER_TEST"):
    spec = importlib.util.spec_from_file_location("mapwatch", os.environ["MAPWATCH_UNDER_TEST"])
    T.W = sys.modules["mapwatch"] = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(T.W)

import test_mapnew as N
import momwatch as MW

W, MF = T.W, T.W.momfetch


class Rate(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(dir=T.HOME)
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name)
        self.state = self.path / ".momentum-api.json"
        self.now = 1_800_000_000.0
        self.sleeps = []
        self.enterContext(patch.object(W.S, "DATA_DIR", str(self.path)))
        self.enterContext(patch.object(MF.time, "time", lambda: self.now))
        self.enterContext(patch.object(MF.time, "sleep", self.advance))

    def advance(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds

    def gate(self, *args, **kwargs):
        return MF.api_exchange(str(self.path), *args, **kwargs)

    def test_rolling_budget_includes_attempts_and_profile_transport(self):
        self.assertEqual(self.gate(), 10)
        asks = []
        def retryable(url):
            asks.append((self.now, url))
            raise MF.Refused("fixture timeout")
        with patch.object(MF, "_timed_get", retryable):
            for i in range(10):
                get = MW.profile_get if i == 9 else MF.get
                with self.assertRaises(MF.Refused):
                    get("fixture", str(self.path))
            self.assertEqual(self.gate(), 0)
            self.now = asks[0][0] + 899
            with self.assertRaises(MF.ApiDeferred):
                MF.get("must not reach transport", str(self.path))
            self.assertEqual(len(asks), 10)
            self.assertEqual(self.gate(lambda: "maps are not boards"), "maps are not boards")
            self.now = asks[0][0] + 900
            with self.assertRaises(MF.Refused):
                MF.get("eligible again", str(self.path))
            self.assertEqual(len(asks), 11)
        self.assertTrue(all(b[0] - a[0] >= MF.API_SPACING for a, b in zip(asks, asks[1:])))

    def test_retry_after_and_repeat_throttle(self):
        def refusal(code, header):
            error = HTTPError("fixture", code, "fixture", {"Retry-After": header}, None)
            def exchange():
                raise error
            try:
                with self.assertRaises(HTTPError):
                    self.gate(exchange)
            finally:
                error.close()
            return json.loads(self.state.read_text())["until"]
        self.assertEqual(refusal(429, "5400"), self.now + 5400)
        self.now += 5400
        self.assertEqual(refusal(503, formatdate(self.now + 10800, usegmt=True)), self.now + 10800)
        self.now += 10800
        self.assertEqual(self.gate(lambda: "OK"), "OK")
        self.assertEqual(refusal(429, "malformed"), self.now + 3600)

    def test_broken_state_never_opens_network(self):
        self.state.write_text('{"last":NaN}')
        with self.assertRaises(MF.ApiDeferred):
            self.gate(lambda: self.fail("malformed state allowed a request"))
        self.state.unlink()
        with self.assertRaises(KeyboardInterrupt):
            self.gate(lambda: (_ for _ in ()).throw(KeyboardInterrupt()))
        with self.assertRaises(MF.ApiDeferred):
            self.gate(lambda: self.fail("interrupted exchange allowed an immediate request"))

    def test_p2213_every_wait_is_bounded_by_a_day(self):
        day = MF.API_HOLD_MAX
        def refusal(header):
            error = HTTPError("fixture", 429, "fixture", {"Retry-After": header}, None)
            def exchange():
                raise error
            try:
                with self.assertRaises(HTTPError):
                    self.gate(exchange)
            finally:
                error.close()
            return json.loads(self.state.read_text())["until"]
        self.assertEqual(refusal("9999999999"), self.now + day)
        self.now += day
        self.assertEqual(refusal(formatdate(self.now + 400 * day, usegmt=True)), self.now + day)

    def test_p2213_unreadable_state_pauses_a_day_then_opens(self):
        for raw in (b'{"last":NaN}', b"not json", b'{"strikes":7}', b'[1]', b'\xff\xfe{"until":0}'):
            self.state.write_bytes(raw)
            with self.assertRaises(MF.ApiDeferred):
                self.gate(lambda: self.fail("unreadable state allowed a request"))
            self.assertEqual(json.loads(self.state.read_text()),
                             {"until": self.now + MF.API_HOLD_MAX, "last": self.now, "boards": [], "strikes": 0})
        self.now += MF.API_HOLD_MAX - 1
        with self.assertRaises(MF.ApiDeferred):
            self.gate(lambda: self.fail("paused state allowed a request"))
        self.now += 1
        self.assertEqual(self.gate(lambda: "OK"), "OK")

    def test_p2213_state_that_cannot_be_read_admits_nothing(self):
        self.state.mkdir()
        with self.assertRaises(MF.ApiDeferred):
            self.gate(lambda: self.fail("an unreadable file allowed a request"))
        self.assertTrue(self.state.is_dir())

    def test_p2213_future_stamps_pulled_back_to_a_day(self):
        far = self.now + 30 * MF.API_HOLD_MAX
        self.state.write_text(json.dumps({"until": far, "last": far, "boards": [far] * 10, "strikes": 0}))
        with self.assertRaises(MF.ApiDeferred):
            self.gate(lambda: self.fail("future pause allowed a request"))
        cap = self.now + MF.API_HOLD_MAX
        self.assertEqual(json.loads(self.state.read_text()),
                         {"until": cap, "last": cap, "boards": [cap] * 10, "strikes": 0})
        self.now = cap + MF.BOARD_WINDOW
        self.assertEqual(self.gate(), MF.BOARD_LIMIT)
        self.assertEqual(self.gate(lambda: "OK", boards=True), "OK")

    def test_waiter_sees_first_collectors_429(self):
        entered, waiting, release = (threading.Event() for _ in range(3))
        outcomes = []
        def throttle():
            entered.set()
            release.wait(2)
            raise MF.Refused("HTTP 429", 429)
        def run_first():
            try:
                self.gate(throttle, boards=True)
            except MF.Refused:
                outcomes.append("429")
        def run_waiter():
            waiting.set()
            try:
                self.gate(lambda: outcomes.append("leaked"))
            except MF.ApiDeferred:
                outcomes.append("paused")
        first, second = threading.Thread(target=run_first), threading.Thread(target=run_waiter)
        first.start()
        try:
            self.assertTrue(entered.wait(2))
            second.start()
            self.assertTrue(waiting.wait(2))
        finally:
            release.set()
            first.join(3)
            if second.ident is not None:
                second.join(3)
        self.assertCountEqual(outcomes, ["429", "paused"])

    def test_board_throttle_stops_both_map_jobs_not_ksf(self):
        world, maps, state = N.setup({"surf_a": T.M("a")}, {"surf_k": T.Z("surf_k", "k")})
        with patch.object(MF, "_timed_get", side_effect=MF.Refused("HTTP 429", 429, "7200")):
            with self.assertRaises(MF.Refused):
                MF.get("fixture", str(self.path))
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(T.tick(maps, state, "--go"), 0)
            self.assertEqual(N.new(maps, state), 0)
        self.assertFalse(any(u.startswith(W.MOM_API) for u in world.asked))
        self.assertTrue(any(u.startswith(W.KSF_BASE) for u in world.asked))
        self.assertNotIn("api", json.loads(Path(state, "mapnew.json").read_text()).get("hosts", {}))
        self.assertEqual(json.loads(self.state.read_text())["until"], self.now + 7200)

    def test_map_retry_after_reaches_profile_and_watch(self):
        world, maps, state = N.setup({"surf_a": T.M("a")}, {})
        actual_open = W.opener
        error = HTTPError(W.MOM_API, 429, "fixture", {"Retry-After": "7200"}, None)
        def opener(url):
            if url.startswith(W.MOM_API + "/"):
                world.asked.append(url)
                raise error
            return actual_open(url)
        try:
            with patch.object(W, "opener", opener), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(N.new(maps, state), 0)
                self.assertEqual(T.tick(maps, state, "--go"), 0)
        finally:
            error.close()
        self.assertEqual(sum(u.startswith(W.MOM_API) for u in world.asked), 1)
        self.assertEqual(json.loads(self.state.read_text())["until"], self.now + 7200)
        with patch.object(MF, "_timed_get", side_effect=AssertionError("contacted Momentum")):
            with self.assertRaises(MF.ApiDeferred):
                MW.profile_get("fixture", str(self.path))

    def test_profile_deferral_leaves_job_and_strikes_untouched(self):
        db = W.S.connect()
        self.addCleanup(db.close)
        player = "76561197960265742"
        with db:
            db.execute("INSERT INTO momprofiles(player, momid, cursor, state, asked, updated)"
                       " VALUES (?, 7, 10, 'partial', 1, 2)", (player,))
        def defer(url):
            raise MF.ApiDeferred("fixture cooldown")
        with self.assertRaises(MF.ApiDeferred):
            MW.momprofile.step(db, {}, 1, defer, 0, deferred=MF.ApiDeferred)
        self.assertEqual(tuple(db.execute("SELECT state, cursor, strikes, updated FROM momprofiles"
                                          " WHERE player=?", (player,)).fetchone()),
                         ("partial", 10, 0, 2))


if __name__ == "__main__":
    unittest.main()
