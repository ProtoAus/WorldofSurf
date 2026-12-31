#!/usr/bin/env python3
"""P2298: steamsync.full_pictures (the linked accounts' 184 px Steam picture) and surfd's ?avatar=<mark>&size=full."""
import atexit
import io
import os
import shutil
import sqlite3
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
HOME = tempfile.mkdtemp(prefix="surfd-fullpics-")
atexit.register(shutil.rmtree, HOME, True)
with open(os.path.join(HOME, "surfd.env"), "w") as fh:
    fh.write("SURFD_KEY=testkey\n")
os.environ.update(SURFD_HOME=HOME, SURFD_DB=os.path.join(HOME, "test.db"), SURFD_ENV=os.path.join(HOME, "surfd.env"),
                  SURFD_RANKED_LINKED="1", SURFD_AVATARS=os.path.join(HOME, "avatars"),
                  SURFD_TOOLS=os.path.join(os.path.dirname(HERE), "tools"))
import steam            # noqa: E402
import steamsync        # noqa: E402
from PIL import Image   # noqa: E402

HA, HB, HC, HX = "aa" * 20, "bb" * 20, "cc" * 20, "dd" * 20


def jpeg(size):
    out = io.BytesIO()
    Image.new("RGB", size, (200, 40, 40)).save(out, "JPEG")
    return out.getvalue()


class FullPictures(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="avatars-", dir=HOME)
        self.conn = sqlite3.connect(":memory:")
        self.conn.execute("CREATE TABLE accounts(steamid TEXT, avatar TEXT, banned_at INTEGER)")
        self.conn.executemany("INSERT INTO accounts VALUES(?,?,?)",
                              [("1", HA, 0), ("2", HB, 0), ("3", HC, 0), ("4", HX, 99)])
        self.urls = []

    def http(self, url, data=None, timeout=0):
        self.urls.append(url)
        if HB in url:
            return b"not a picture"
        if HC in url:
            return jpeg((600, 600))         # over FULL_PX
        return jpeg((184, 184))

    def files(self):
        return sorted(os.listdir(self.dir))

    def run_pass(self, go, now, http=None):
        return steamsync.full_pictures(self.conn, http or self.http, go, out=lambda s: None, directory=self.dir, now=now)

    def test_fetch_refuse_retry_prune(self):
        self.assertEqual(self.run_pass(False, 1000), (3, 3, 0))            # dry: counts, asks nothing, writes nothing
        self.assertEqual((self.urls, self.files()), ([], []))
        self.assertEqual(self.run_pass(True, 1000), (3, 1, 0))
        self.assertEqual(self.urls, [steamsync.FULL_URL % h for h in (HA, HB, HC)])   # banned HX never asked
        self.assertEqual(self.files(), [HA + ".full.jpg", HB + ".full.bad", HC + ".full.bad"])
        n = len(self.urls)
        self.assertEqual(self.run_pass(True, 1000 + 3600), (3, 0, 0))     # kept: never again; bad: not for a day
        self.assertEqual(len(self.urls), n)
        self.run_pass(True, 1000 + steamsync.BAD_RETRY + 1)
        self.assertEqual(len(self.urls), n + 2)
        # A medium picture (the 64 px pass's own files) is never this pass's to prune; a full one nobody names is.
        for name in (HX + ".full.jpg", HX + ".jpg", HX + ".txt"):
            open(os.path.join(self.dir, name), "wb").close()
        self.assertEqual(self.run_pass(False, 1000 + steamsync.BAD_RETRY + 2)[2], 0)
        self.assertEqual(self.run_pass(True, 1000 + steamsync.BAD_RETRY + 3)[2], 1)
        self.assertEqual([f for f in self.files() if f.startswith(HX)], [HX + ".jpg", HX + ".txt"])

    def test_throttle_stops_and_marks_nothing(self):
        def throttled(url, data=None, timeout=0):
            self.urls.append(url)
            raise steam.Unavailable("status 429")
        self.assertEqual(self.run_pass(True, 1000, throttled), (3, 0, 0))
        self.assertEqual((len(self.urls), self.files()), (1, []))

    def test_budget(self):
        self.assertEqual(steamsync.full_pictures(self.conn, self.http, True, out=lambda s: None, directory=self.dir,
                                                 now=1000, budget=1), (3, 1, 0))
        self.assertEqual(len(self.urls), 1)


class Endpoint(unittest.TestCase):
    def test_full_is_served_as_jpeg_and_missing_is_404(self):
        import surfd as m
        os.makedirs(m.AVATAR_DIR, exist_ok=True)
        body = jpeg((184, 184))
        with open(os.path.join(m.AVATAR_DIR, HA + ".full.jpg"), "wb") as fh:
            fh.write(body)
        with m.app.test_request_context("/api/board?avatar=abcd1234&size=full"):
            m.avatars = lambda now, db=None: {"who": {"abcd1234": HA, "ffff0000": HB}, "handle": {}, "site": {}}
            r = m.game_avatar("abcd1234", 0)
            self.assertEqual((r.status_code, r.mimetype, r.get_data()), (200, "image/jpeg", body))
        with m.app.test_request_context("/api/board?avatar=ffff0000&size=full"):
            r = m.game_avatar("ffff0000", 0)       # an account with no full picture kept
            self.assertEqual(r[1] if isinstance(r, tuple) else r.status_code, 404)


if __name__ == "__main__":
    unittest.main()
