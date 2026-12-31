#!/usr/bin/env python3
"""P2837: a request thread keeps its database connection for its next requests, and nothing of a request stays on it."""
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest import mock

HOME = Path(tempfile.mkdtemp(prefix="surfd-kept-"))
(HOME / "surfd.env").write_text("SURFD_KEY=testkey\n")
DB = HOME / "surfd.db"
os.environ.update(SURFD_HOME=str(HOME), SURFD_DB=str(DB), SURFD_ENV=str(HOME / "surfd.env"), SURFD_KEY="testkey")
import surfd as S

LOCAL = dict(environ_base={"REMOTE_ADDR": "127.0.0.1"})


def beat(client, node="n1", **kw):
    return client.post("/api/heartbeat", data=dict(dict(key="testkey", node=node, port=27510, map="surf_a", max=32,
                                                        players=0), **kw), **LOCAL)


@unittest.skipUnless(os.name == "posix", "connections are kept on POSIX only")
class Kept(unittest.TestCase):
    def setUp(self):
        self.drop()

    def tearDown(self):
        self.drop()

    def drop(self):
        held, S._KEPT.held = getattr(S._KEPT, "held", None), None
        if held:
            held[0].close()

    def one(self, work=lambda db: None):
        with S.app.app_context():
            db = S.get_db()
            work(db)
            return db

    def counted(self):
        """[] that grows with every connection opened for a request"""
        opened, real = [], S.connect
        count = lambda **kw: opened.append(1) or real(**kw)
        for name, value in (("connect", count), ("_KEPT_OPENERS", (count, sqlite3.connect))):
            patch = mock.patch.object(S, name, value)
            patch.start()
            self.addCleanup(patch.stop)
        return opened

    def test_the_next_request_gets_it_again(self):
        opened = self.counted()
        a = self.one()
        b = self.one()
        for _ in range(5):
            self.assertEqual(beat(S.app.test_client()).status_code, 200)
        self.assertIs(a, b)
        self.assertEqual(len(opened), 1)

    def test_control_without_parking_every_request_opens(self):
        opened = self.counted()
        with mock.patch.object(S, "_kept_park", return_value=False):
            for _ in range(5):
                self.assertEqual(beat(S.app.test_client()).status_code, 200)
        self.assertEqual(len(opened), 5)

    def test_a_stand_in_for_connect_is_asked_for_every_request(self):
        self.one()
        for holder in (S, S.sqlite3):
            asked, real = [], holder.connect
            with mock.patch.object(holder, "connect", lambda *a, **kw: asked.append(1) or real(*a, **kw)):
                self.one(), self.one()
            self.assertGreaterEqual(len(asked), 2)

    def test_an_open_transaction_is_rolled_back(self):
        def work(db):
            db.execute("CREATE TABLE IF NOT EXISTS kept_t(x)")
            db.execute("INSERT INTO kept_t VALUES (1)")
            self.assertTrue(db.in_transaction)
        a = self.one(work)
        self.assertFalse(a.in_transaction)
        b = self.one(lambda db: self.assertEqual(db.execute("SELECT count(*) FROM kept_t").fetchone()[0], 0))
        self.assertIs(a, b)

    def test_settings_are_those_of_a_new_connection(self):
        names = ("busy_timeout", "synchronous", "query_only", "foreign_keys", "journal_mode", "journal_size_limit",
                 "cache_size", "temp_store", "locking_mode", "read_uncommitted", "recursive_triggers", "wal_autocheckpoint",
                 "automatic_index", "case_sensitive_like", "defer_foreign_keys", "ignore_check_constraints", "trusted_schema")
        look = lambda db: {n: [tuple(r) for r in db.execute("PRAGMA " + n)] for n in names}
        fresh = S.connect()
        try:
            want = look(fresh)
        finally:
            fresh.close()
        a = self.one(lambda db: db.execute("PRAGMA busy_timeout=1000"))     # as accounts' late unlink
        got = []
        b = self.one(lambda db: got.append(look(db)))
        self.assertIs(a, b)
        self.assertEqual(got[0], want)
        self.assertIs(b.row_factory, sqlite3.Row)

    def test_an_unread_select_does_not_hold_the_log(self):
        """With its snapshot held a checkpoint cannot finish and the log grows without end."""
        keep = []

        def work(db):
            db.execute("CREATE TABLE IF NOT EXISTS kept_u(x)")
            db.executemany("INSERT INTO kept_u VALUES (?)", [(i,) for i in range(500)])
            db.commit()
            cur = db.execute("SELECT x FROM kept_u")
            cur.fetchone()
            keep.append(cur)                    # a reference that outlives the request

        def left():
            w = sqlite3.connect(DB, timeout=0.2)
            try:
                w.execute("INSERT INTO kept_u VALUES (0)")
                w.commit()
                busy, log, done = w.execute("PRAGMA wal_checkpoint(TRUNCATE)").fetchone()
                return busy or log != done
            finally:
                w.close()
        a = self.one(work)
        self.assertFalse(left())
        self.assertIs(self.one(), a)
        # Control: the same cursor on a connection that does not know its cursors does hold it.
        plain = sqlite3.connect(DB)
        try:
            cur = plain.execute("SELECT x FROM kept_u")
            cur.fetchone()
            self.assertTrue(left())
        finally:
            plain.close()

    def test_a_failed_request_closes_it(self):
        a = self.one()
        with self.assertRaises(ZeroDivisionError):
            with S.app.app_context():
                self.assertIs(S.get_db(), a)
                1 / 0
        with self.assertRaises(sqlite3.ProgrammingError):
            a.execute("SELECT 1")
        self.assertIsNot(self.one(), a)

    def test_a_nested_context_has_its_own(self):
        with S.app.app_context():
            outer = S.get_db()
            outer.execute("BEGIN")
            with S.app.app_context():
                inner = S.get_db()
                self.assertIsNot(inner, outer)
            self.assertTrue(outer.in_transaction)
            outer.execute("SELECT 1")
        with self.assertRaises(sqlite3.ProgrammingError):
            outer.execute("SELECT 1")           # the slot was taken: closed, as before

    def test_threads_do_not_share(self):
        got, gate = [], threading.Barrier(3)

        def run():
            a = self.one()
            gate.wait(10)
            got.append((a, self.one()))
        ts = [threading.Thread(target=run) for _ in range(3)]
        for t in ts:
            t.start()
        for t in ts:
            t.join(20)
        self.assertEqual(len(got), 3)
        self.assertTrue(all(a is b for a, b in got))
        self.assertEqual(len({id(a) for a, _ in got}), 3)

    def test_another_file_at_the_path_is_opened(self):
        a = self.one()
        copy = HOME / "copy.db"
        src = sqlite3.connect(DB)
        dst = sqlite3.connect(copy)
        src.backup(dst)
        dst.execute("CREATE TABLE only_in_copy(x)")
        dst.commit(), dst.close(), src.close()
        for tail in ("-wal", "-shm"):
            Path(str(DB) + tail).unlink(missing_ok=True)
        os.replace(copy, DB)
        seen = []
        b = self.one(lambda db: seen.append(db.execute(
            "SELECT count(*) FROM sqlite_master WHERE name='only_in_copy'").fetchone()[0]))
        self.assertIsNot(a, b)
        self.assertEqual(seen, [1])

    def test_a_newer_schema_is_refused(self):
        self.one()
        with mock.patch.object(S, "SCHEMA_VERSION", S.SCHEMA_VERSION - 1):
            with self.assertRaises(RuntimeError):
                self.one()
        self.one()

    def test_it_is_opened_again_after_its_time(self):
        a = self.one()
        now = time.monotonic()
        with mock.patch.object(S.time, "monotonic", return_value=now + S.KEPT_SECONDS - 5):
            self.assertIs(self.one(), a)        # its time runs from the opening, not from the last use
        with mock.patch.object(S.time, "monotonic", return_value=now + S.KEPT_SECONDS + 5):
            self.assertIsNot(self.one(), a)

    def test_another_process_changes_the_tables(self):
        self.one(lambda db: db.execute("CREATE TABLE IF NOT EXISTS kept_v(x)"))
        self.one(lambda db: db.execute("SELECT * FROM kept_v").fetchall())
        subprocess.run([sys.executable, "-I", "-c", "import sqlite3,sys; c=sqlite3.connect(sys.argv[1]);"
                        "c.execute('ALTER TABLE kept_v ADD COLUMN y DEFAULT 7'); c.execute('INSERT INTO kept_v(x) VALUES (1)'); c.commit()",
                        str(DB)], check=True, timeout=30)
        row = []
        self.one(lambda db: row.append(dict(db.execute("SELECT * FROM kept_v").fetchone())))
        self.assertEqual(row, [{"x": 1, "y": 7}])


WSGI = """
import os, sys
sys.path.insert(0, %r)
import surfd
app = surfd.app
"""


@unittest.skipUnless(os.name == "posix" and shutil.which("gunicorn"), "needs gunicorn")
class Worker(unittest.TestCase):
    def test_the_side_files_outlive_a_worker(self):
        """The zone service reads the database from a read-only mount: that needs -wal and -shm, also between workers."""
        home = Path(tempfile.mkdtemp(prefix="surfd-kept-w-"))
        (home / "surfd.env").write_text("SURFD_KEY=testkey\n")
        (home / "app_kept.py").write_text(WSGI % str(Path(S.__file__).parent))
        env = dict(os.environ, SURFD_HOME=str(home), SURFD_DB=str(home / "w.db"), SURFD_ENV=str(home / "surfd.env"),
                   SURFD_KEY="testkey")
        import socket, urllib.parse, urllib.request
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        log = open(home / "log", "wb")
        p = subprocess.Popen([shutil.which("gunicorn"), "--bind", "127.0.0.1:%d" % port, "--workers", "1", "--threads", "4",
                              "--worker-class", "gthread", "--max-requests", "40", "--log-level", "info", "app_kept:app"],
                             cwd=home, env=env, stdout=log, stderr=log)
        body = urllib.parse.urlencode(dict(key="testkey", node="n1", port=27510, map="surf_a", max=32, players=0)).encode()
        ok = missing = 0
        try:
            end = time.monotonic() + 40
            while time.monotonic() < end and ok < 170:
                try:
                    with urllib.request.urlopen("http://127.0.0.1:%d/api/heartbeat" % port, body, timeout=5) as r:
                        ok += r.status == 200
                except OSError:
                    time.sleep(0.05)
                if ok and not all(Path(str(home / "w.db") + t).exists() for t in ("-wal", "-shm")):
                    missing += 1
        finally:
            p.terminate()
            p.wait(30)
            log.close()
        text = (home / "log").read_text()
        self.assertGreaterEqual(text.count("Booting worker"), 4, text[-600:])
        self.assertEqual((ok >= 170, missing), (True, 0), text[-600:])
        self.assertTrue(all(Path(str(home / "w.db") + t).exists() for t in ("-wal", "-shm")), "gone after the stop")
        self.assertNotIn("Traceback", text)


if __name__ == "__main__":
    try:
        unittest.main(verbosity=1)
    finally:
        shutil.rmtree(HOME, ignore_errors=True)
