#!/usr/bin/env python3
"""
test_momwatch.py -- the falsifier for P1117's Momentum rotation and re-walk.

    python surfd/test_momwatch.py

No network: momfetch.get is a fake leaderboard that records every page asked,
and momwatch's momfetch children are captured rather than run.  surfd is
imported against a throwaway home.
"""

import contextlib
import io
import json
import logging
import os
import re
import shutil
import sys
import tempfile
import time
import types
from unittest.mock import patch

FAILED = []
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)


def check(label, got, want):
    ok = got == want
    print("%-4s %-66s %r" % ("ok" if ok else "FAIL", label, got))
    if not ok:
        FAILED.append("%s: got %r, want %r" % (label, got, want))


HOME = tempfile.mkdtemp(prefix="surfd-momw-")
os.environ.update(SURFD_HOME=HOME, SURFD_DB=os.path.join(HOME, "test.db"))
import surfd as S          # noqa: E402
import momwatch as MW      # noqa: E402
import momfetch as MF      # noqa: E402

# P1117 review 4: no case reaches the network; a fake missed is an error, not a request.
import socket as _socket    # noqa: E402
_create = _socket.create_connection


def _local_only(addr, *a, **k):
    if addr[0] not in ("127.0.0.1", "localhost"):
        raise OSError("test: no network to %s:%s" % addr[:2])
    return _create(addr, *a, **k)


_socket.create_connection = _local_only

# map -> (mapid, [(gamemode, trackType, trackNum)]); the gm-2 rows of surf_a are
# boards momfetch must never ask for (gm_of says surf).
CAT = {"surf_a": (1, [(1, 0, 1), (1, 1, 1), (1, 1, 2), (2, 0, 1)]),
       "surf_b": (2, [(1, 0, 1), (1, 2, 1)]),
       "bhop_c": (3, [(2, 0, 1)])}


def home(tag):
    d = tempfile.mkdtemp(prefix=tag + "-", dir=HOME)
    tsv = os.path.join(d, "momtracks.tsv")
    with io.open(tsv, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("# map\tmapid\ttier\tgamemode\ttrackType\ttrackNum\n")
        for name, (mid, boards) in sorted(CAT.items()):
            for gm, tt, tn in boards:
                fh.write("%s\t%d\t1\t%d\t%d\t%d\n" % (name, mid, gm, tt, tn))
    boards = os.path.join(d, "boards")
    os.makedirs(boards)
    return tsv, boards


def place(mid, tt, tn, rank):
    return {"rank": rank, "time": 10.0 + rank * 0.1,
            "hash": "%040x" % (mid * 10 ** 9 + tt * 10 ** 7 + tn * 10 ** 5 + rank),
            "steamid": str(76561198000000000 + rank), "alias": "p%d" % rank,
            "created": "2026-10-01T00:00:00.000Z", "url": ""}


def write_board(boards, mid, gm, tt, tn, ranks, total, mtime=None, **extra):
    rec = {"map": next(n for n, (i, _) in CAT.items() if i == mid), "mapid": mid,
           "gamemode": gm, "trackType": tt, "trackNum": tn, "total": total,
           "fetched": int(mtime or time.time()),
           "rows": [place(mid, tt, tn, r) for r in ranks]}
    rec.update(extra)
    p = os.path.join(boards, MF.board_key(mid, gm, tt, tn) + ".json")
    with io.open(p, "w", encoding="utf-8") as fh:
        json.dump(rec, fh)
    if mtime:
        os.utime(p, (mtime, mtime))
    return p


class FakeMomentum(object):
    """Every board has `size[(mid, tt, tn)]` places (default 10), ranked by time."""

    def __init__(self, size=None):
        self.size, self.asked = size or {}, []

    def __call__(self, url):
        m = re.match(r".*/maps/(\d+)/leaderboard\?gamemode=(\d)&trackType=(\d)"
                     r"&trackNum=(\d+)&style=0&take=(\d+)&skip=(\d+)$", url)
        mid, gm, tt, tn, take, skip = (int(x) for x in m.groups())
        self.asked.append((mid, tt, tn, skip))
        if (mid, tt, tn, skip) in getattr(self, "gone", ()) or                 (mid, tt, tn) in getattr(self, "ends", {}) and skip >= self.ends[(mid, tt, tn)]:
            raise MF.NoSuchBoard("HTTP 404")
        n = self.size.get((mid, tt, tn), 10)
        data = []
        for r in range(skip + 1, min(n, skip + take) + 1):
            p = place(mid, tt, tn, r)
            data.append({"rank": r, "time": p["time"], "replayHash": p["hash"],
                         "createdAt": p["created"], "mapID": mid, "gamemode": gm,
                         "trackType": tt, "trackNum": tn, "style": 0,
                         "user": {"id": r, "steamID": p["steamid"], "alias": p["alias"]}})
        return json.dumps({"totalCount": n, "data": data}).encode()


def fetch(fake, argv):
    with patch.object(MF, "get", fake), patch.object(sys, "argv", ["momfetch.py"] + argv), \
            contextlib.redirect_stdout(io.StringIO()):
        return MF.main()


def walk_state(boards, key):
    """(re-walk cursor or None, when last walked) from momfetch's state file."""
    st = MF.rewalk_state(boards)
    return st["walking"].get(key), st["walked"].get(key, 0)


def set_walk(boards, walking=None, walked=None):
    MF.write_board(os.path.join(boards, MF.REWALK), {"walking": walking or {}, "walked": walked or {}})


def board(boards, mid, gm, tt, tn):
    return MF.load_board(os.path.join(boards, MF.board_key(mid, gm, tt, tn) + ".json"))


def case_tail_past_the_deepest_rank():
    """surf_believe: 661 rows held ranks to 861 of 861, and the tail re-asked 662-861."""
    tsv, boards = home("tail")
    # every board complete except surf_a main: 7 rows, ranks to 10, total 10
    for name, (mid, bl) in CAT.items():
        for gm, tt, tn in bl:
            write_board(boards, mid, gm, tt, tn, range(1, 11), 10)
    write_board(boards, 1, 1, 0, 1, [1, 2, 3, 6, 7, 9, 10], 10)
    fake = FakeMomentum()
    fetch(fake, ["--tracks", tsv, "--out", boards, "--take", "2", "--depth", "-1",
                 "--delay", "0", "--max", "10", "--go"])
    check("a board holding its deepest rank asks no tail page (the stuck loop)", fake.asked, [])
    write_board(boards, 1, 1, 0, 1, [1, 2, 3, 4], 10)
    fetch(fake, ["--tracks", tsv, "--out", boards, "--take", "2", "--depth", "-1",
                 "--delay", "0", "--max", "10", "--go"])
    check("...and a board that really is short still pages its tail",
          fake.asked, [(1, 0, 1, 4), (1, 0, 1, 6), (1, 0, 1, 8)])


def case_rewalk():
    tsv, boards = home("rewalk")
    now = int(time.time())
    for name, (mid, bl) in CAT.items():
        for gm, tt, tn in bl:
            write_board(boards, mid, gm, tt, tn, range(1, 11), 10)
    # two holed boards; surf_b main was walked longer ago, so it goes first
    write_board(boards, 1, 1, 0, 1, [1, 2, 3, 6, 7, 9, 10], 10)
    write_board(boards, 2, 1, 0, 1, [1, 5, 10], 10)
    set_walk(boards, walked={"1_g1_t01": now - 100, "2_g1_t01": now - 1000})
    args = ["--tracks", tsv, "--out", boards, "--take", "2", "--depth", "-1",
            "--delay", "0", "--rewalk", "--go"]
    fake = FakeMomentum()
    fetch(fake, args + ["--max", "2"])
    check("--rewalk walks the holed board walked longest ago, from rank 1",
          fake.asked, [(2, 0, 1, 0), (2, 0, 1, 2)])
    check("...and keeps its cursor in its own state, not the board file (P1117r3)",
          (walk_state(boards, "2_g1_t01")[0], "rewalk" in board(boards, 2, 1, 0, 1)), (4, False))
    fake.asked = []
    fetch(fake, args + ["--max", "10"])
    check("the next run resumes the same board where it stopped",
          fake.asked, [(2, 0, 1, 4), (2, 0, 1, 6), (2, 0, 1, 8)])
    b = board(boards, 2, 1, 0, 1)
    w = walk_state(boards, "2_g1_t01")
    check("...which then holds every place, walked and no longer under re-walk",
          (sorted(r["rank"] for r in b["rows"]), w[0], w[1] >= now),
          (list(range(1, 11)), None, True))
    fake.asked = []
    fetch(fake, args + ["--max", "10"])
    check("then the other holed board", [s for _, _, _, s in fake.asked], [0, 2, 4, 6, 8])
    fake.asked = []
    fetch(fake, args + ["--max", "10"])
    check("and with no hole left, nothing", fake.asked, [])
    fake.asked = []
    write_board(boards, 1, 1, 0, 1, [1, 2, 3, 6, 7, 9, 10], 10)
    fetch(fake, ["--tracks", tsv, "--out", boards, "--take", "2", "--depth", "-1",
                 "--delay", "0", "--max", "10", "--go"])
    check("without --rewalk a holed board is left alone", fake.asked, [])


def case_board_selector():
    tsv, boards = home("sel")
    for name, (mid, bl) in CAT.items():
        for gm, tt, tn in bl:
            write_board(boards, mid, gm, tt, tn, range(1, 11), 10)
    fake = FakeMomentum()
    fetch(fake, ["--tracks", tsv, "--out", boards, "--take", "2", "--depth", "0",
                 "--delay", "0", "--max", "3", "--refresh", "--go",
                 "--board", "1_g1_t11", "--board", "2_g1_t21", "--board", "1_g2_t01"])
    check("--board --refresh --depth 0 asks page 1 of exactly the boards named (gm-2 of a "
          "surf map is never one)", sorted(fake.asked), [(1, 1, 1, 0), (2, 2, 1, 0)])


def stale_home(tag):
    tsv, boards = home(tag)
    now = time.time()
    ages = {(2, 0, 1): 10, (2, 2, 1): 9, (1, 0, 1): 5, (1, 1, 1): 3, (1, 1, 2): 4,
            (3, 0, 1): 1.0 / 24}
    for name, (mid, bl) in CAT.items():
        for gm, tt, tn in bl:
            if (mid, tt, tn) in ages and MF.gm_of(name) == gm:
                write_board(boards, mid, gm, tt, tn, range(1, 11), 10,
                            mtime=now - ages[(mid, tt, tn)] * 86400)
    return tsv, boards, now


def run_tick(argv, call):
    with patch.object(MW.subprocess, "call", call), patch.object(sys, "argv", argv), \
            contextlib.redirect_stdout(io.StringIO()):
        return MW.main()


def opt(cmd, name):
    return [cmd[i + 1] for i, c in enumerate(cmd) if c == name]


def case_demand_only():
    tsv, boards, now = stale_home("demand")
    S.migrate()
    now = int(now)
    db = S.connect()
    try:
        with db:
            db.executemany("INSERT INTO lobbies (node, map, players, maxplayers, addr, name, last_seen)"
                           " VALUES (?, ?, ?, 12, '', '', ?)",
                           [("empty", "surf_a", 0, now), ("expired", "surf_b", 5, now - 600)])
            db.execute("INSERT INTO mapwant(map, asked, first, last) VALUES ('surf_a', 99, ?, ?)",
                       (now - 90000, now - 90000))
        calls = []
        call = lambda cmd: calls.append(cmd) or 0
        argv = ["momwatch.py", "--tracks", tsv, "--boards", boards, "--stale", "24",
                "--max", "40", "--delay", "0", "--depth", "-1", "--want", "25",
                "--backfill", "15", "--index", "--go"]
        rc = run_tick(argv, call)
        check("no background work from empty lobbies, stale heartbeats, expired views or legacy --backfill",
              (rc, calls), (0, []))
        with db:
            db.execute("INSERT INTO mapwant(map, asked, first, last) VALUES ('surf_b', 1, ?, ?)", (now, now))
        rc = run_tick(argv, call)
        check("a recent view asks only that map's stale board keys",
              (rc, len(calls), opt(calls[0], "--refresh-board"), opt(calls[0], "--api-state")),
              (0, 2, ["2_g1_t01", "2_g1_t21"], [S.DATA_DIR]))
        with db:
            db.execute("UPDATE lobbies SET players=2 WHERE node='empty'")
        calls[:] = []
        rc = run_tick(argv, call)
        check("occupied lobbies outrank recent web demand, neither implies rotation",
              (rc, len(calls), opt(calls[0], "--board")),
              (0, 2, ["1_g1_t01", "1_g1_t11", "1_g1_t12", "2_g1_t01", "2_g1_t21"]))
    finally:
        with db:
            db.execute("DELETE FROM lobbies WHERE node IN ('empty','expired')")
            db.execute("DELETE FROM mapwant WHERE map IN ('surf_a','surf_b')")
        db.close()


def case_stale_sibling():
    tsv, boards, now = stale_home("sibling")
    S.migrate()
    write_board(boards, 2, 1, 2, 1, range(1, 11), 10, mtime=now)
    calls = []
    argv = ["momwatch.py", "--tracks", tsv, "--boards", boards, "--delay", "0", "--depth", "-1",
            "--max", "40", "--backfill", "15", "--index", "--go"]
    # The child performs a real fetch plan with a fake transport below.
    by_id = {v["id"]: name for name, v in MF.read_tracks(tsv).items()}
    def defer(cmd):
        calls.append(cmd)
        return 0 if "momboards.py" in cmd[1] else MF.DEFERRED_RC
    with patch.object(MW, "live_maps", return_value=[(by_id[2].lower(), 5, now)]):
        rc = run_tick(argv, defer)
    live = calls[0]
    check("stale sibling: only the stale key, no blanket refresh or next phase on deferral",
          (rc, opt(live, "--board"), opt(live, "--refresh-board"), "--refresh" in live,
           opt(live, "--depth"), len(calls), "momboards.py" in calls[-1][1]),
          (0, ["2_g1_t01"], ["2_g1_t01"], False, ["0"], 2, True))
    args = live[2:]
    i = args.index("--api-state")
    fake = FakeMomentum()
    fetch(fake, args[:i] + args[i + 2:] + ["--board", "2_g1_t21", "--max", "2"])
    check("even if listed, the fresh board does not re-fetch page one with its sibling",
          fake.asked, [(2, 0, 1, 0)])


def case_mixed_tick_cap():
    tsv, boards = home("mixed-budget")
    S.migrate()
    db = S.connect()
    player = "76561197960265742"
    with db:
        db.execute("INSERT INTO momprofiles(player,momid,cursor,state,asked,updated)"
                   " VALUES (?, 0, 0, 'queued', 1, 1)", (player,))
    try:
        calls = []
        argv = ["momwatch.py", "--tracks", tsv, "--boards", boards, "--max", "40",
                "--backfill", "15", "--depth", "-1", "--go"]
        live = [(name, 5, 1800000000) for name in CAT]
        phases = []
        with patch.object(MW, "live_maps", return_value=live), \
                patch.object(MW, "topup_step", side_effect=lambda *a: phases.append("fetch") or (4, 0)) as top, \
                patch.object(MW.momprofile, "step", side_effect=lambda *a, **k: phases.append("pb") or 1) as profile:
            rc = run_tick(argv, lambda cmd: phases.append("live") or calls.append(cmd) or 0)
        check("profile runs first and the legacy flags still offer 10 slots across all work",
              (rc, phases, top.call_args.args[1], [opt(cmd, "--max") for cmd in calls],
               profile.call_args.args[2]), (0, ["pb", "fetch", "live"], 9, [["5"]], 1))
    finally:
        with db:
            db.execute("DELETE FROM momprofiles WHERE player=?", (player,))
        db.close()


class Chunked(object):
    """A urlopen reply: `chunks` a read1 each, `length` its Content-Length, `clock`
    the monotonic seconds each read takes."""
    status = 200

    def __init__(self, chunks, length=None, clock=0.0):
        self.chunks, self.clock = list(chunks), clock
        self.headers = {"Content-Length": str(length)} if length is not None else {}

    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False

    def read1(self, n):
        Chunked.now += self.clock
        return self.chunks.pop(0) if self.chunks else b""


def case_p1117r2_momfetch_replies():
    import http.client
    import urllib.request

    class Reply(object):
        status = 200
        def __init__(self, body=b"", fail=None): self.body, self.fail = body, fail
        def __enter__(self): return self
        def __exit__(self, *a): return False
        def read(self, n=-1):
            Reply.asked = n
            if self.fail:
                raise self.fail
            return self.body[:n] if n >= 0 else self.body
    got = []
    for label, reply in (("over MAX_BYTES", Reply(b"x" * (MF.MAX_BYTES + 5))),
                         ("cut short", Reply(fail=http.client.IncompleteRead(b"p", 9))),
                         ("a read timing out", Reply(fail=TimeoutError("read timed out")))):
        with patch.object(urllib.request, "build_opener",
                          lambda *h, r=reply: types.SimpleNamespace(open=lambda req, timeout=None: r)):
            try:
                MF.get("https://api.momentum-mod.org/v1/x")
                got.append((label, "returned"))
            except MF.Refused:
                got.append((label, "refused"))
            except Exception as e:
                got.append((label, type(e).__name__))
    check("P1117r2: momfetch.get refuses an oversized, cut or timed-out reply, never crashes",
          [g[1] for g in got], ["refused"] * 3)
    tsv, boards = home("deep")
    write_board(boards, 1, 1, 0, 1, range(1, 11), 20)
    rc = fetch(lambda url: b"[" * 200000, ["--tracks", tsv, "--out", boards, "--take", "2",
                                           "--depth", "-1", "--delay", "0", "--max", "1",
                                           "--board", "1_g1_t01", "--go"])
    check("P1117r2: a reply nested past recursion is 'did not parse' (exit 1), not a crash", rc, 1)
    for name, (mid, bl) in CAT.items():
        for gm, tt, tn in bl:
            write_board(boards, mid, gm, tt, tn, range(1, 11), 10)
    write_board(boards, 1, 1, 0, 1, [1, 2, 3, 6, 7, 9, 10], 10)
    write_board(boards, 2, 1, 0, 1, [1, 5, 10], 10)
    old = time.time() - 5 * 86400
    os.utime(os.path.join(boards, "1_g1_t01.json"), (old, old))
    args = ["--tracks", tsv, "--out", boards, "--take", "2", "--depth", "-1", "--delay", "0",
            "--max", "10", "--rewalk", "--go"]

    def refuse4(code):
        def get(url):
            if "maps/1/" in url and url.endswith("skip=4"):
                raise MF.Refused("HTTP %d" % code, code)
            return FakeMomentum()(url)
        return get
    set_walk(boards, walking={"1_g1_t01": 4})
    fetch(refuse4(429), args)
    check("P1117r3: a host-wide 429 keeps the re-walk's cursor", walk_state(boards, "1_g1_t01")[0], 4)
    fetch(refuse4(500), args)
    fake = FakeMomentum()
    fetch(fake, args)
    w = walk_state(boards, "1_g1_t01")
    check("P1117r2: a re-walk refused by its board ends, and the next run walks another board",
          (w[0], w[1] > 0, sorted({m for m, _, _, _ in fake.asked})), (None, True, [2]))
    check("P1117r3: ...without touching that board's file, which the live refresh reads",
          os.path.getmtime(os.path.join(boards, "1_g1_t01.json")) < time.time() - 86400, True)
    got = []
    for label, reply in (("a trickle past the deadline", Chunked([b"x"] * 100, clock=1.0)),
                         ("a body short of its Content-Length", Chunked([b"[1,"], length=10)),
                         ("a whole one", Chunked([b"[1,", b"2]"], length=5))):
        Chunked.now = 0.0
        with patch.object(urllib.request, "build_opener",
                          lambda *h, r=reply: types.SimpleNamespace(open=lambda req, timeout=None: r)), \
                patch.object(MF.time, "monotonic", lambda: Chunked.now):
            try:
                got.append(MF.get("https://api.momentum-mod.org/v1/x"))
            except MF.Refused as e:
                got.append(("refused", e.code))
    check("P1117r3: momfetch reads a whole reply in its deadline, and slow or short is no answer",
          got, [("refused", 0), ("refused", 0), b"[1,2]"])


def drip_server(reply=b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n[]", gap=0.2, head=b""):
    """A local server sending `reply` a byte every `gap` s.  -> (port, stop)."""
    import socket
    import threading
    srv = socket.socket()
    srv.bind(("127.0.0.1", 0))
    srv.listen(8)
    stop = []

    def drip(c):
        try:
            c.recv(65536)
            if head:
                c.sendall(head)
            for b in reply:
                if stop:
                    break
                c.sendall(bytes([b]))
                time.sleep(gap)
        except OSError:
            pass
        finally:
            c.close()

    def serve():
        while not stop:
            try:
                c, _ = srv.accept()
            except OSError:
                return
            hits.append(1)
            threading.Thread(target=drip, args=(c,), daemon=True).start()
    threading.Thread(target=serve, daemon=True).start()

    def close():
        stop.append(1)
        srv.close()
    hits = close.hits = []
    return srv.getsockname()[1], close


def case_p1117r4_momfetch_bounds():
    port, close = drip_server()
    t0 = time.time()
    try:
        with patch.object(MF, "DEADLINE", 1):
            MF.get("http://127.0.0.1:%d/v1/x" % port)
        got = "returned"
    except MF.Refused as e:
        got = ("refused", e.code)
    finally:
        close()
    check("P1117r4: momfetch: a reply dripped from its status line on is no answer at the deadline",
          (got, time.time() - t0 < 5), (("refused", 0), True))
    tsv, boards = home("cap")
    for name, (mid, bl) in CAT.items():
        for gm, tt, tn in bl:
            write_board(boards, mid, gm, tt, tn, [1], 100000)
    write_board(boards, 1, 1, 0, 1, [1, 5], 100000)       # holed: its re-walk is capped too
    out = io.StringIO()
    with patch.object(sys, "argv", ["momfetch.py", "--tracks", tsv, "--out", boards, "--take", "100",
                                    "--depth", "-1", "--max", "3", "--rewalk"]), \
            contextlib.redirect_stdout(out):
        MF.main()
    n = int(re.search(r"pages to ask for\s+(\d+)", out.getvalue()).group(1))
    check("P1117r4: a board plans no more pages than a run may ask (6 boards and a re-walk, --max 3)",
          n, 6 * 3 + 3)
    tsv, boards = home("strike")
    for name, (mid, bl) in CAT.items():
        for gm, tt, tn in bl:
            write_board(boards, mid, gm, tt, tn, range(1, 11), 10)
    write_board(boards, 1, 1, 0, 1, [1, 2, 3, 6, 7, 9, 10], 10)
    set_walk(boards, walking={"1_g1_t01": 4})

    def busy(url):
        if "maps/1/" in url and url.endswith("skip=4"):
            raise MF.Refused("HTTP 429", 429)
        return FakeMomentum()(url)
    args = ["--tracks", tsv, "--out", boards, "--take", "2", "--depth", "-1", "--delay", "0",
            "--max", "10", "--rewalk", "--go"]
    states = []
    for _ in range(MF.REWALK_STRIKES):
        fetch(busy, args)
        states.append(walk_state(boards, "1_g1_t01")[0])
    check("P1117r4: a re-walk refused by the host on one page ends after REWALK_STRIKES",
          states, [4] * (MF.REWALK_STRIKES - 1) + [None])


def case_p1117r5_momfetch():
    def timed(url):
        t0 = time.time()
        try:
            with patch.object(MF, "DEADLINE", 1):
                MF.get(url)
            got = "returned"
        except MF.Refused as e:
            got = ("refused", e.code)
        return got, time.time() - t0 < 5
    import socket as so
    out = []
    port, close = drip_server(b"[" + b" " * 199, 0.2, b"HTTP/1.1 200 OK\r\nContent-Length: 200\r\n\r\n")
    out.append(timed("http://127.0.0.1:%d/v1/x" % port))
    close()
    port, close = drip_server(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n[]", 0.3)       # 12 s, once connected
    real = so.create_connection
    so.create_connection = lambda *a, **k: (time.sleep(1.5), real(*a, **k))[1]
    try:
        out.append(timed("http://127.0.0.1:%d/v1/x" % port))
    finally:
        so.create_connection = real
        close()
    port, close = drip_server(b"\x00" * 60, 0.25, b"\x16\x03\x03\x40\x00")
    out.append(timed("https://127.0.0.1:%d/v1/x" % port))
    close()
    target, tclose = drip_server(b"", 0, b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n[]")
    port, close = drip_server(b"", 0, b"HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:%d/x"
                              b"\r\nContent-Length: 0\r\n\r\n" % target)
    out.append(timed("http://127.0.0.1:%d/v1/x" % port))
    close()
    tclose()
    check("P1117r5: momfetch cuts a dripped body and a late connect, and follows no redirect",
          (out, tclose.hits), ([(("refused", 0), True)] * 3 + [(("refused", 302), True)], []))
    tsv, boards = home("deep")
    p = write_board(boards, 1, 1, 0, 1, range(1, 301), 300)
    held = board(boards, 1, 1, 0, 1)["rows"]
    sid, fast = held[150]["steamid"], dict(held[150], time=0.5, hash="%040x" % 7)
    reset = held[200]           # a faster run, older: reset upstream, then re-run slower
    doc = dict(board(boards, 1, 1, 0, 1), rows=held + [dict(
        reset, time=0.4, hash="%040x" % 8, created="2025-01-01T00:00:00.000Z")])
    with io.open(p, "w", encoding="utf-8") as fh:
        json.dump(doc, fh)

    def low(url):
        return json.dumps({"totalCount": 5, "data": [{
            "rank": 1, "time": 0.5, "replayHash": fast["hash"], "createdAt": "2026-10-29T00:00:00.000Z",
            "mapID": 1, "gamemode": 1, "trackType": 0, "trackNum": 1, "style": 0,
            "user": {"id": 151, "steamID": sid, "alias": "x"}}]}).encode()
    fetch(low, ["--tracks", tsv, "--out", boards, "--take", "100", "--depth", "0", "--delay", "0",
                "--max", "1", "--refresh", "--go", "--board", "1_g1_t01"])
    rows = board(boards, 1, 1, 0, 1)["rows"]
    check("P1117r5: a page with a low totalCount keeps the depth held; a player keeps one row, the newest",
          (len(rows), [r["hash"] for r in rows if r["steamid"] == sid],
           [r["hash"] for r in rows if r["steamid"] == reset["steamid"]]), (300, [fast["hash"]], [reset["hash"]]))
    got = MF.parse_board({"totalCount": 5, "data": [
        {"replayHash": "%040x" % 1, "time": 10 ** 400, "user": {}},
        {"replayHash": "%040x" % 2, "time": True},
        {"replayHash": "zz", "time": 1.0},
        {"replayHash": "%040x" % 3, "time": 1.0, "user": [1]},
        {"replayHash": "%040x" % 4, "time": 2.0, "user": {"alias": ["x"], "steamID": "7656"}}]})
    check("P1117r5: parse_board skips what it cannot take, never raises",
          [(r["hash"][-1], r["alias"], r["steamid"]) for r in got[1]], [("3", "?", ""), ("4", "?", "")])
    tsv, boards = home("badstate")
    for name, (mid, bl) in CAT.items():
        for gm, tt, tn in bl:
            write_board(boards, mid, gm, tt, tn, range(1, 11), 10)
    write_board(boards, 1, 1, 0, 1, [1, 2, 3, 6, 7, 9, 10], 10)
    MF.write_board(os.path.join(boards, MF.REWALK), {"walking": {"1_g1_t01": 4},
                                                     "strikes": {"1_g1_t01": [4, "x"]}, "walked": []})

    def busy(url):
        if "maps/1/" in url and url.endswith("skip=4"):
            raise MF.Refused("HTTP 429", 429)
        return FakeMomentum()(url)
    fetch(busy, ["--tracks", tsv, "--out", boards, "--take", "2", "--depth", "-1", "--delay", "0",
                 "--max", "10", "--rewalk", "--go"])
    check("P1117r5: a malformed .rewalk entry is reset, not a TypeError",
          MF.rewalk_state(boards)["strikes"].get("1_g1_t01"), [4, 1])


def tls_parts(M):
    """(an SSL socket keeps its SSL object through Deadline.shut, what a Handshake
    raises for a connect finished past the deadline) -- socket pairs, no network."""
    import ssl
    ctx = ssl.create_default_context()
    a, b = _socket.socketpair()
    s = ctx.wrap_socket(a, server_hostname="x", do_handshake_on_connect=False)
    try:
        M.Deadline.shut(s)
        kept = s._sslobj is not None
    finally:
        s.close()
        b.close()
    dl = M.Deadline(60)
    dl.fired = True
    c, d = _socket.socketpair()
    try:
        M.Handshake(ctx, dl).wrap_socket(c, server_hostname="x")
        raised = None
    except Exception as e:
        raised = type(e).__name__
    finally:
        for x in dl.socks + [c, d]:
            x.close()
    return kept, raised


def case_p1117r6_momfetch():
    import socket as so

    def timed(url):
        t0 = time.time()
        try:
            with patch.object(MF, "DEADLINE", 1):
                MF.get(url)
            got = "returned"
        except MF.Refused as e:
            got = ("refused", e.code)
        return got, time.time() - t0 < 5
    port, close = drip_server(b"", 0)
    real = so.create_connection
    so.create_connection = lambda *a, **k: (time.sleep(1.5), real(*a, **k))[1]
    try:
        out = timed("https://127.0.0.1:%d/v1/x" % port)
    finally:
        so.create_connection = real
        close()
    check("P1117r6: momfetch: a TLS connect finishing past the deadline is no answer, not AttributeError",
          out, (("refused", 0), True))
    check("P1117r6: momfetch: shut() keeps the SSL object; a connect past the deadline skips its handshake",
          tls_parts(MF), (True, "TimeoutError"))
    got = []
    for fired, exc in ((True, AttributeError), (True, ValueError), (False, ValueError)):
        def broken(url, dl, fired=fired, exc=exc):
            if fired:
                dl.fire()
            raise exc("an SSL object shut under it")
        try:
            with patch.object(MF, "_get", broken):
                MF.get("http://127.0.0.1:1/v1/x")
            got.append("returned")
        except MF.Refused:
            got.append("no answer")
        except (AttributeError, ValueError) as e:
            got.append(type(e).__name__)
    check("P1117r6: momfetch: past the deadline AttributeError/ValueError is no answer; before it, a bug",
          got, ["no answer", "no answer", "ValueError"])

    now = time.time()
    iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%S.000Z", time.gmtime(t))

    def one(rows, total):
        ident = dict(mapID=1, gamemode=1, trackType=0, trackNum=1, style=0)
        return lambda url: json.dumps({"totalCount": total,
                                       "data": [{**ident, **r} for r in rows]}).encode()

    def ask(boards, tsv, reply):
        fetch(reply, ["--tracks", tsv, "--out", boards, "--take", "100", "--depth", "0", "--delay", "0",
                      "--max", "1", "--refresh", "--go", "--board", "1_g1_t01"])
        return board(boards, 1, 1, 0, 1)["rows"]

    def entry(row, t, h, created):
        return {"rank": row["rank"], "time": t, "replayHash": "%040x" % h, "createdAt": created,
                "user": {"id": row["rank"], "steamID": row["steamid"], "alias": row["alias"]}}

    def times(rows, row):
        return [r["time"] for r in rows if r["steamid"] == row["steamid"]]
    tsv, boards = home("pin")
    write_board(boards, 1, 1, 0, 1, range(1, 11), 10)
    v = board(boards, 1, 1, 0, 1)["rows"][4]
    ask(boards, tsv, one([entry(v, 70.0, 901, "2999-12-31T00:00:00.000Z")], 10))
    pinned = times(ask(boards, tsv, one([entry(v, 9.0, 902, iso(now - 3600))], 10)), v)
    tsv, boards = home("pinheld")
    p = write_board(boards, 1, 1, 0, 1, range(1, 11), 10)
    doc = board(boards, 1, 1, 0, 1)
    doc["rows"][4] = dict(v, time=70.0, created="2999-12-31T00:00:00.000Z")    # written before the bound
    MF.write_board(p, doc)
    held = times(ask(boards, tsv, one([entry(v, 9.0, 902, iso(now - 3600))], 10)), v)
    check("P1117r6: a far-future createdAt, served or held, does not hold a player's row against an improvement",
          (pinned, held), ([9.0], [9.0]))
    tsv, boards = home("nodate")
    write_board(boards, 1, 1, 0, 1, range(1, 11), 10)
    v, w = board(boards, 1, 1, 0, 1)["rows"][4], board(boards, 1, 1, 0, 1)["rows"][6]
    rows = ask(boards, tsv, one([entry(v, 9.0, 903, iso(now - 3600) + "x" * 30),
                                 entry(w, 11.0, 904, w["created"])], 10))
    check("P1117r6: the page's own row wins over a held one where it has no date or they tie",
          (times(rows, v), times(rows, w)), ([9.0], [11.0]))

    tsv, boards = home("over")
    write_board(boards, 1, 1, 0, 1, range(1, 301), 100)          # more rows held than its totalCount
    slow = {"rank": 100, "time": 1000.0, "replayHash": "%040x" % 905, "createdAt": iso(now - 60),
            "user": {"id": 905, "steamID": "76561198100000905", "alias": "slow"}}
    rows = ask(boards, tsv, one([slow], 100))
    check("P1117r6: a run the page served is kept on a board holding more rows than its totalCount; no url",
          (len(rows), rows[-1]["hash"][-3:], any("url" in r for r in rows)), (301, "389", False))
    forged = [{"rank": 100000, "time": 1.0 + k / 100.0, "replayHash": "%040x" % (10 ** 6 + k),
               "createdAt": iso(now - 60),
               "user": {"id": 5000 + k, "steamID": str(76561198200000000 + k), "alias": "f"}} for k in range(100)]
    real = lambda rows: [r for r in rows if r["steamid"].startswith("765611980")]
    tsv, boards = home("forged")
    write_board(boards, 1, 1, 0, 1, range(1, 301), 300)
    rows = ask(boards, tsv, one(forged, 1))
    first = (len(rows), len(real(rows)))
    tsv, boards = home("ceiling")
    write_board(boards, 1, 1, 0, 1, range(1, 301), 300)
    with patch.object(MF, "TOTAL_MAX", 350):
        rows = ask(boards, tsv, one(forged, 1))
    check("P1117r6: a hostile page cannot push real rows out; past the ceiling held rows go, slowest first",
          (first, len(rows), len(real(rows)), max(r["time"] for r in real(rows))),
          ((400, 300), 350, 250, 10.0 + 250 * 0.1))

    worst = {"rank": MF.TOTAL_MAX, "time": 1.2345678901234567e-05, "replayHash": "f" * 40,
             "createdAt": iso(now - 60)[:-5] + ".123456789Z",
             "user": {"id": 2 ** 53 - 1, "steamID": str(MF.STEAM64 + 2 ** 32 - 1), "alias": "\U0001F600" * 9000}}
    r = MF.parse_board({"totalCount": 1, "data": [worst]})[1][0]
    n = len(json.dumps(r, separators=(",", ":")))
    check("P1117r6: a row is at most 460 bytes as written (this one %d), its alias %d escaped"
          % (n, len(json.dumps(r["alias"])) - 2),
          (n <= 460, len(json.dumps(r["alias"])) - 2 <= MF.ALIAS_BYTES, len(r["created"])), (True, True, 30))

    tsv, boards = home("newcount")
    p = write_board(boards, 1, 1, 0, 1, range(1, 11), 10)
    doc = board(boards, 1, 1, 0, 1)
    page = [entry(r, r["time"], int(r["hash"], 16), r["created"]) for r in doc["rows"]]
    doc["rows"] += [dict(doc["rows"][k], hash="%040x" % (906 + k), time=50.0 + k,
                         created="2025-01-01T00:00:00.000Z") for k in (3, 4)]
    MF.write_board(p, doc)
    buf = io.StringIO()
    with patch.object(MF, "get", one(page, 10)), contextlib.redirect_stdout(buf), \
            patch.object(sys, "argv", ["momfetch.py", "--tracks", tsv, "--out", boards, "--take", "100",
                                       "--depth", "0", "--delay", "0", "--max", "1", "--refresh", "--go",
                                       "--board", "1_g1_t01"]):
        MF.main()
    new = re.search(r"rows NEW to cache\s+(-?\d+)", buf.getvalue())
    check("P1117r6: 'rows NEW to cache' counts the page's new rows, never negative after a dedupe",
          new and int(new.group(1)), 0)

    arabic = "".join(chr(0x660 + int(c)) for c in "76561198000000001")
    rows = MF.parse_board({"totalCount": 4, "data": [
        {"replayHash": "%040x" % (20 + k), "time": 1.0 + k, "createdAt": c, "user": {"steamID": s}}
        for k, (s, c) in enumerate((
            ("76561198000000001", "2026-10-01T00:00:00e3Z"),
            (arabic, "2026-10-01T00:00:00.000Z"),
            ("10000000000000000", "2026-10-01T00:00:00Z "),
            ("76561198000000002", "2026-10-01T00:00:00.5Z")))]})[1]
    check("P1117r6: only an ASCII SteamID64 in range and an ISO createdAt are kept",
          [(r["steamid"][-1:], r["created"]) for r in rows],
          [("1", ""), ("", "2026-10-01T00:00:00.000Z"), ("", ""), ("2", "2026-10-01T00:00:00.5Z")])


def case_404s():
    tsv, boards = home("gone")
    for name, (mid, bl) in CAT.items():
        for gm, tt, tn in bl:
            write_board(boards, mid, gm, tt, tn, range(1, 11), 10)
    write_board(boards, 1, 1, 0, 1, [1, 2, 3, 6, 7, 9, 10], 10)          # holed
    write_board(boards, 2, 1, 0, 1, [1, 5, 10], 10)                      # holed, walked later
    fake = FakeMomentum()
    fake.ends = {(1, 0, 1): 4}         # surf_a main 404s from skip 4 on: it ends there
    args = ["--tracks", tsv, "--out", boards, "--take", "2", "--depth", "-1", "--delay", "0",
            "--rewalk", "--go"]
    fetch(fake, args + ["--max", "10"])
    b, w = board(boards, 1, 1, 0, 1), walk_state(boards, "1_g1_t01")
    check("P1117r1: a 404 past page 1 ends the re-walk there", (w[0], w[1] > 0, b["total"]),
          (None, True, 4))
    fake.asked = []
    fetch(fake, args + ["--max", "10"])
    check("...and the next run re-walks another board", sorted({(m, s) for m, _, _, s in fake.asked}),
          [(2, 0), (2, 2), (2, 4), (2, 6), (2, 8)])
    fake.ends, fake.gone, fake.asked = {}, {(1, 1, 1, 0)}, []
    fetch(fake, ["--tracks", tsv, "--out", boards, "--take", "2", "--depth", "0", "--delay", "0",
                 "--max", "1", "--refresh", "--go", "--board", "1_g1_t11"])
    b = board(boards, 1, 1, 1, 1)
    check("P1117r1: a page-1 404 on a board we hold rows of keeps them and records it",
          (fake.asked, len(b["rows"]), b.get("absent"), b.get("missing", 0) > 0),
          ([(1, 1, 1, 0)], 10, None, True))
    check("a totalCount past TOTAL_MAX is clamped, a bool is no count",
          (MF.parse_board({"totalCount": 10 ** 12, "data": []})[0],
           MF.parse_board({"totalCount": True, "data": []})[0]), (MF.TOTAL_MAX, 0))


def main():
    try:
        for case in (case_tail_past_the_deepest_rank, case_rewalk, case_board_selector,
                     case_demand_only, case_stale_sibling, case_mixed_tick_cap,
                     case_404s,
                     case_p1117r2_momfetch_replies, case_p1117r4_momfetch_bounds,
                     case_p1117r5_momfetch, case_p1117r6_momfetch):
            print("\n%s:" % case.__name__)
            case()
    finally:
        logging.shutdown()      # the logger holds a file in HOME on Windows
        shutil.rmtree(HOME, ignore_errors=True)
    print("\n%d failed" % len(FAILED))
    for f in FAILED:
        print("  " + f)
    return 1 if FAILED else 0


if __name__ == "__main__":
    raise SystemExit(main())
