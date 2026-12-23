"""Keep the imported board fresh for the maps people are actually on.

  python surfd/momwatch.py --tracks dist/momtracks.tsv --boards dist/momboards \
                           [--go] [--stale 24] [--max 10]

THE POINT IS THAT NOBODY WAITS.  A player presses tab and the board is already
there, because the map they are on had its leaderboards refreshed while they
were playing it.  surfd already knows what every lobby is running -- the
`lobbies` table carries each node's current map -- so this needs no new protocol,
no hook in the game and no message from the client.  It reads what is already
recorded.

Queued player PB imports get one request first. Then serve explicit board
Fetch, followed by missing or stale boards on occupied lobbies or recently
viewed web maps (--want). No rotation when there is no demand. Each board's
own freshness determines whether to refresh page one.

THE WEB QUEUE IS A QUEUE AND NOT A FETCH, and that is the point of it.  A public
unauthenticated GET must never turn into an outbound request to somebody else's
API while the visitor waits -- that is how a board page becomes a way to spend
our rate limit, and it is the shape the "every request is downstream of a button"
rule exists to prevent.  So the page records a row and this spends it on our own
schedule, under our own cap.

All automated leaderboard attempts share a rolling limit of 10 per 15 minutes.
A 429/503 pauses map and leaderboard API requests without touching cached rows.
Existing cron arguments still parse, but --backfill no longer crawls deep ranks
and --depth -1 selects the normal first-page depth. Explicit Fetch still queues
deeper results. Cached boards and CDN replay downloads do not use this budget.
"""
import argparse
import io
import json
import logging
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
# In the repo, momfetch lives in ../tools.  On a deployed box everything is
# copied flat into one directory, so look there too -- and look BESIDE first,
# because that is the copy that shipped with this one.
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "tools"))
sys.path.insert(0, HERE)


def _momfetch_path():
    for d in (HERE, os.path.join(os.path.dirname(HERE), "tools")):
        p = os.path.join(d, "momfetch.py")
        if os.path.exists(p):
            return p
    raise SystemExit("cannot find momfetch.py beside %s or in ../tools" % HERE)

# Importing surfd logs "surfd ready" to surfd.log, which reads as a restart on
# every tick (sweep.py's fix): a handler on its logger first keeps it quiet.
if not logging.getLogger("surfd").handlers:
    _quiet = logging.StreamHandler(sys.stderr)
    _quiet.setLevel(logging.WARNING)
    logging.getLogger("surfd").addHandler(_quiet)

import surfd as S       # noqa: E402
import momfetch         # noqa: E402
import momprofile       # noqa: E402
import fetchq           # noqa: E402

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")

LOBBY_FRESH = 300        # heartbeat window in seconds
WEB_WANT_FRESH = 24 * 3600
QUIET = 3600
TOPUP_MAX = 4            # P1448: requests a tick for boards somebody pressed Fetch on
TOPUP_PAGES = 3          # per board: page 1 again (if older than TOPUP_FRESH) and deeper pages
TOPUP_FRESH = 600


def rest(boards, why, now=None):
    """Pause profile and explicit Fetch work after an ordinary refusal."""
    now = int(time.time()) if now is None else now
    try:
        momfetch.write_board(os.path.join(boards, ".quiet"), {"until": now + QUIET, "why": why})
    except OSError as e:
        print("could not record the rest (%s)" % e)
    return why


def resting(boards, now=None):
    """-> why the extras rest now, or ""."""
    now = int(time.time()) if now is None else now
    try:
        with io.open(os.path.join(boards, ".quiet"), encoding="utf-8") as fh:
            d = json.load(fh)
    except (OSError, ValueError):
        return ""
    until = d.get("until") if isinstance(d, dict) else None
    return str(d.get("why") or "a refusal") if type(until) is int and now < until else ""


def fetch(cmd):
    sys.stdout.flush()
    return subprocess.call(cmd)


def finish(a, rc, changed):
    if a.index and changed:
        index = fetch([sys.executable, os.path.join(HERE, "momboards.py"),
                       "--boards", a.boards, "--link", "--go"])
        if index:
            return index
    return 0 if rc == momfetch.DEFERRED_RC else rc


def profile_get(url, data=None):
    """A 404 is an answer: no such player, no PBs."""
    try:
        return momfetch.get(url, data) if data else momfetch.get(url)
    except momfetch.NoSuchBoard:
        return b'{"totalCount": 0, "data": []}'
    except momfetch.Refused as e:
        if e.code in momfetch.THROTTLED:
            raise momfetch.ApiDeferred(str(e)) from e
        raise


def fetch_cmd(a):
    return [sys.executable, _momfetch_path(), "--tracks", a.tracks, "--out", a.boards,
            "--take", str(a.take), "--delay", str(a.delay), "--api-state", S.DATA_DIR, "--go"]


def topup_step(a, budget):
    """Boards somebody pressed Fetch on. Return (slots allocated, exit status)."""
    conn = S.connect()
    try:
        fetchq.ensure_columns(conn)
        jobs = fetchq.mom_pending(conn)
    finally:
        conn.close()
    quiet = resting(a.boards)
    if not jobs or quiet or not budget:
        return 0, 0
    limit = left = min(TOPUP_MAX, budget)
    failed = 0
    for mp, track, leg, target, state in jobs:
        key, now = (mp, track, leg), int(time.time())
        b = fetchq.mom_board(a.tracks, mp, track, leg)
        conn = S.connect()
        try:
            if b is None:
                fetchq.mom_finish(conn, key, target, 0, 0, True, now)
                continue
        finally:
            conn.close()
        if left <= 0:
            break
        bk = fetchq.board_key(b)
        path = os.path.join(a.boards, bk + ".json")
        n = min(TOPUP_PAGES, left)
        cmd = fetch_cmd(a) + ["--depth", str(target), "--max", str(n), "--board", bk]
        try:
            refresh, missing = state == "queued" and time.time() - os.path.getmtime(path) > TOPUP_FRESH, False
        except OSError:
            refresh, missing = False, True  # never fetched: momfetch asks page 1 anyway
        if refresh:
            cmd.append("--refresh")         # page 1 again once per press
        judged = n > (1 if refresh or missing else 0)   # a tail page was planned: "gained nothing" is done
        before = _depth(momfetch.load_board(path))
        print("\n--- fetch: %s track %d leg %d to %d places (%s) ---" % (mp, track, leg, target, bk))
        rc = fetch(cmd)
        left -= n
        if rc == momfetch.DEFERRED_RC:
            return limit - left, rc
        conn = S.connect()
        try:
            fetchq.mom_touch(conn, key, target, now)
        finally:
            conn.close()
        if rc != 0:
            print("fetch stopped (%d) -- the board goes to the back of the queue" % rc)
            conn = S.connect()
            try:
                fetchq.mom_strike(conn, key, target, int(time.time()))
            finally:
                conn.close()
            rest(a.boards, "fetch refused")
            failed = rc
            break
        d = momfetch.load_board(path)
        held = _depth(d)
        total = min(int(d.get("total") or 0), momfetch.TOTAL_MAX) if d else 0
        conn = S.connect()
        try:
            st = fetchq.mom_finish(conn, key, target, held, total, d is None or bool(d.get("absent")),
                                   int(time.time()), held > before or not judged)
        finally:
            conn.close()
        print("fetch                %s: %d of %d places held -> %s" % (bk, held, total, st))
    return limit - left, failed


def _depth(d):
    """Places a board file holds, or its deepest rank where that is more (holes)."""
    if not d:
        return 0
    return max(len(d["rows"]), momfetch.deepest(d["rows"]))


def live_maps(conn, fresh=LOBBY_FRESH):
    """Only occupied lobbies count as demand, most players first."""
    cut = int(time.time()) - fresh
    rows = conn.execute(
        "SELECT lower(map) AS map, SUM(players) AS pop, COUNT(*) AS nodes FROM lobbies"
        " WHERE last_seen >= ? AND map != '' AND players > 0 GROUP BY lower(map)"
        " ORDER BY pop DESC, lower(map) ASC", (cut,)).fetchall()
    return [(r["map"].lower(), r["pop"] or 0, r["nodes"]) for r in rows]


def wanted_maps(conn, limit):
    """Only web demand from the last day; old interest does not recur."""
    if limit <= 0:
        return []
    try:
        rows = conn.execute(
            "SELECT map FROM mapwant WHERE map != '' AND last >= ?"
            " ORDER BY last DESC, asked DESC LIMIT ?", (int(time.time()) - WEB_WANT_FRESH, limit)).fetchall()
    except Exception:
        return []
    return [r["map"].lower() for r in rows]


def short_of_depth(path, depth, take):
    """Is this cached board holding fewer places than --depth asks for?

    False for a board with no readable file -- that is `missing`, which the mtime
    test has already called stale -- and False for a board SHORTER than depth: a
    40-place board is not thin at --depth 200, it is finished.  Getting that
    second one wrong is an infinite ask, which is the same trap momfetch's
    short-page clamp exists for.
    """
    d = momfetch.load_board(path)
    if d is None or d.get("absent"):
        return False
    total = d.get("total") or 0
    want = total if depth < 0 else min(total, depth if depth else take)
    return len(d["rows"]) < want


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--tracks", required=True)
    ap.add_argument("--boards", required=True)
    ap.add_argument("--stale", type=float, default=24.0, help="hours")
    ap.add_argument("--max", type=int, default=momfetch.BOARD_LIMIT,
                    help="lower the shared limit for this invocation")
    ap.add_argument("--delay", type=float, default=momfetch.API_SPACING)
    ap.add_argument("--take", type=int, default=momfetch.TAKE_MAX, help="places per request")
    ap.add_argument("--depth", type=int, default=0,
                    help="routine depth (0 or legacy -1 means one page)")
    ap.add_argument("--want", type=int, default=0,
                    help="also prepare up to N maps from the website's queue")
    ap.add_argument("--backfill", type=int, default=0,
                    help="legacy schedule argument; ignored (use explicit Fetch for depth)")
    ap.add_argument("--index", action="store_true",
                    help="run momboards afterwards so the rows land")
    ap.add_argument("--go", action="store_true")
    a = ap.parse_args()

    a.depth = max(0, a.depth)
    a.delay = max(0, a.delay)
    a.data = S.DATA_DIR
    a.fetch = fetch_cmd(a)
    try:
        left = min(max(0, a.max), momfetch.api_exchange(a.data)) if a.go else 0
    except momfetch.ApiDeferred as e:
        print(e)
        return 0
    if a.go and not left:
        print("Momentum board budget spent; cached boards unchanged")
        return 0

    cat = momfetch.read_tracks(a.tracks)
    by_lower = {n.lower(): m for n, m in cat.items()}
    profile_spent = 0
    conn = S.connect()
    try:
        pending = a.go and left and not resting(a.boards) and conn.execute(
            "SELECT 1 FROM momprofiles WHERE state IN ('queued','partial') LIMIT 1").fetchone()
        if pending:
            tracked = {}
            for name, m in cat.items():
                mp = S.clean_map(name)
                if mp:
                    for gm, tt, tn in momfetch.import_boards(m):
                        if gm != 3:  # profile walks remain on the legacy Momentum tier
                            tracked[(m["id"], gm, tt, tn)] = mp
            try:
                profile_spent = momprofile.step(conn, tracked, 1, lambda url: profile_get(url, a.data),
                                               a.delay, deferred=momfetch.ApiDeferred)
            except momfetch.ApiDeferred as e:
                print(e)
                return 0
            except Exception as e:
                print("player walk refused, nothing retried: %s: %s" % (type(e).__name__, e))
                rest(a.boards, "player walk refused")
                return 1
            if profile_spent:
                print("player walks         %d request(s)" % profile_spent)
            left -= profile_spent
        live = live_maps(conn)
        queued = wanted_maps(conn, a.want)
    finally:
        conn.close()

    used, failed = topup_step(a, left) if a.go and left else (0, 0)
    left -= used
    fetched = bool(used or profile_spent)
    if failed:
        return finish(a, failed, fetched)

    # Lobbies first: somebody is standing on those maps.  The website's queue is
    # appended, minus anything a lobby already covers.
    onlive = {n for n, _, _ in live}
    cand = [(n, pop) for n, pop, _ in live] + [(n, 0) for n in queued
                                               if n not in onlive]
    print("live maps          %d  %s" % (len(live), [n for n, _, _ in live[:6]]))
    if queued:
        print("queued by the web  %d  %s" % (len(queued), queued[:6]))
    cut = time.time() - a.stale * 3600.0
    want, refresh, fresh_n, unknown, thin = [], [], 0, [], 0
    for name, _pop in cand:
        m = by_lower.get(name)
        if m is None:
            unknown.append(name)
            continue
        for gm, tt, tn in momfetch.import_boards(m):
            key = momfetch.board_key(m["id"], gm, tt, tn)
            p = os.path.join(a.boards, key + ".json")
            try:
                stale = os.path.getmtime(p) < cut
            except OSError:
                stale = True
            if stale:
                refresh.append(key)
            elif short_of_depth(p, a.depth, a.take):
                thin += 1
            else:
                fresh_n += 1
                continue
            want.append(key)

    if unknown:
        print("  not in the catalogue: %s" % unknown[:6])
    print("boards already done  %d  (fresh inside %.0f h and deep enough)"
          % (fresh_n, a.stale))
    print("boards stale         %d  (older than %.0f h: page 1 is re-asked)"
          % (len(refresh), a.stale))
    print("boards fresh but thin %d  (--depth %d: only the missing pages)"
          % (thin, a.depth))
    print("boards to fetch      %d" % len(want))

    if not a.go:
        print("\nDRY RUN -- nothing fetched.  Pass --go.")
        return 0

    live_budget = min(len(want), left)
    if live_budget:
        cmd = a.fetch + ["--depth", str(a.depth), "--max", str(live_budget)]
        for key in want:
            cmd += ["--board", key]
        for key in refresh:
            cmd += ["--refresh-board", key]
        rc = fetch(cmd)
        if rc and rc != momfetch.DEFERRED_RC:
            rest(a.boards, "live refused")
        return finish(a, rc, True)

    return finish(a, 0, fetched)


if __name__ == "__main__":
    raise SystemExit(main())
