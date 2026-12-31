"""Paced, resumable walks of one player's Momentum personal bests (P1117).

Steam sign-in and steamsync queue linked accounts. The first scan walks the
profile with a persisted cursor and a hard page ceiling. Later automatic scans
check page one only; profile Fetch can still request a full walk. momwatch
shares its existing API budget. Both routes are public (probed 29 Oct):

    GET /v1/users?steamID=<sid64>                       Momentum's user id
    GET /v1/runs?userID=<id>&isPB=true&take=100&skip=N  newest first, totalCount

Rows file through momboards.flush, so they meet the board crawl's rows under one
key and a slower time never replaces a faster.  Only boards momtracks.tsv names
are filed: the map's own gamemode, style 0.  HTTP only queues; no handler asks.
"""
import json
import math
import sqlite3
import time

API = "https://api.momentum-mod.org/v1"
SQL = """
CREATE TABLE IF NOT EXISTS momprofiles (
 player TEXT PRIMARY KEY, momid INTEGER NOT NULL DEFAULT 0, cursor INTEGER NOT NULL,
 state TEXT NOT NULL, asked INTEGER NOT NULL, updated INTEGER NOT NULL,
 pages INTEGER NOT NULL DEFAULT 0, filed INTEGER NOT NULL DEFAULT 0,
 strikes INTEGER NOT NULL DEFAULT 0
);
"""
TTL = 86400
COMPLETE_TTL = 7 * 86400
FORCE_TTL = 3600
# Stored policy: an active HEAD is automatic; MANUAL_FULL means the history
# was already walked, but this job explicitly asked to walk it again.
INITIAL_FULL, HEAD, MANUAL_FULL = 0, 1, 2
SCAN_MODE_DDL = ("ALTER TABLE momprofiles ADD COLUMN scan_mode INTEGER NOT NULL DEFAULT 0"
                 " CHECK (scan_mode IN (0, 1, 2))")
SCAN_MODE_SEED = ("UPDATE momprofiles SET scan_mode = 1"
                  " WHERE state IN ('complete','limited') AND momid > 0 AND pages > 0")
MAX_ACTIVE = 32             # signed-in accounts' walks...
MAX_VIEWED = 8              # ...and, apart (P1448), other profiles' Fetch walks
STARVE = 3600               # one of those unasked for this long ranks with the accounts
ACCOUNT = "SELECT 1 FROM accounts a WHERE a.steamid = %s AND a.banned_at = 0"
TAKE = 100                  # the API's own cap
MAX_PAGES = 200             # 20,000 PBs; past it the walk is 'limited', not complete
ACTIVE = ("queued", "partial")
STRIKES = 3                 # refusals in a row before a walk is 'refused' (P1117 review 2)
# 'unknown' is Momentum knowing nobody of that SteamID: steamsync gives it a week;
# 'refused' (strikes, an unreadable reply) a day (P1117 review 4).


def status(db, player):
    r = db.execute("SELECT state, cursor, updated, pages, filed FROM momprofiles"
                   " WHERE player = ?", (player,)).fetchone()
    return ({"state": r[0], "next": r[1], "updated": r[2], "pages": r[3], "filed": r[4]}
            if r else {"state": "idle"})


def _has_scan_mode(db):
    return any(col[1] == "scan_mode" for col in db.execute("PRAGMA table_info(momprofiles)"))


def _add_scan_mode_locked(db):
    if _has_scan_mode(db):
        return False
    db.execute(SCAN_MODE_DDL)
    # Do not rewalk old conclusively finished imports after this upgrade. The
    # existing cap is terminal too; keep what it already filed.
    db.execute(SCAN_MODE_SEED)
    return True


def migrate_scan_mode(db):
    """Add and seed once, atomically. The guard applies this before live staging.

    A caller already in a transaction (enqueue) holds the write lock and owns
    the commit. Otherwise serialize two first writers around the recheck.
    """
    if db.in_transaction:
        return _add_scan_mode_locked(db)
    if _has_scan_mode(db):
        return False
    with db:
        db.execute("BEGIN IMMEDIATE")
        return _add_scan_mode_locked(db)


def enqueue(db, player, now, force=False):
    """Queue initial history or a head check; explicit Fetch requests history."""
    if (len(player) != 17 or not player.isascii() or not player.isdigit()
            or int(player) >> 32 != 0x01100001):
        return {"state": "ineligible"}
    wait = db.execute("PRAGMA busy_timeout").fetchone()[0]
    try:
        db.execute("PRAGMA busy_timeout=50")
        with db:
            db.execute("BEGIN IMMEDIATE")
            migrate_scan_mode(db)
            old = db.execute("SELECT state, updated, scan_mode, cursor, pages, filed, momid"
                             " FROM momprofiles WHERE player = ?", (player,)).fetchone()
            if old and old[0] in ACTIVE:
                if force and old[2] == HEAD:
                    # An explicit press while a head check is queued should
                    # get history, without creating another job or queue slot.
                    db.execute("UPDATE momprofiles SET scan_mode = ? WHERE player = ?",
                               (MANUAL_FULL, player))
                return status(db, player)
            ttl = FORCE_TTL if force else (COMPLETE_TTL if old and old[0] in
                                          ("complete", "limited", "unknown") else TTL)
            if old and now - old[1] < ttl:
                return status(db, player)
            mine = db.execute(ACCOUNT % "?", (player,)).fetchone() is not None
            n = db.execute("SELECT COUNT(*) FROM momprofiles p WHERE state IN (?, ?) AND %sEXISTS (%s)"
                           % ("" if mine else "NOT ", ACCOUNT % "p.player"), ACTIVE).fetchone()[0]
            if n >= (MAX_ACTIVE if mine else MAX_VIEWED):
                return {"state": "busy"}
            mid = db.execute("SELECT momid FROM momusers WHERE steamid = ?",
                             (player,)).fetchone()
            momid = mid[0] if mid else 0
            known = old and momid and momid == old[6] and old[2] != INITIAL_FULL
            mode = (MANUAL_FULL if force else HEAD) if known else INITIAL_FULL
            # A retry of the same full walk should keep its place. A head check
            # always starts at zero, and a changed account id gets a fresh start.
            continuing = (old and old[0] == "refused" and momid and momid == old[6]
                          and mode == old[2] and mode != HEAD)
            cursor, pages, filed = old[3:6] if continuing else (0, 0, 0)
            db.execute("INSERT INTO momprofiles (player, momid, cursor, state, asked, updated,"
                       " pages, filed, scan_mode) VALUES (?, ?, ?, 'queued', ?, ?, ?, ?, ?)"
                       " ON CONFLICT (player) DO UPDATE SET"
                       " momid = excluded.momid, cursor = excluded.cursor, state = 'queued',"
                       " asked = excluded.asked, updated = excluded.updated,"
                       " pages = excluded.pages, filed = excluded.filed,"
                       " strikes = 0, scan_mode = excluded.scan_mode",
                       (player, momid, cursor, now, now, pages, filed, mode))
        return status(db, player)
    except sqlite3.OperationalError as e:
        if "locked" not in str(e).lower() and "busy" not in str(e).lower():
            raise
        return {"state": "busy"}
    finally:
        db.execute("PRAGMA busy_timeout=%d" % wait)


def _json(body):
    try:
        doc = json.loads(body.decode("utf-8", "replace"))
    except RecursionError:
        raise ValueError("a Momentum reply nested too deep")
    if (not isinstance(doc, dict) or type(doc.get("totalCount")) is not int
            or not isinstance(doc.get("data"), list) or len(doc["data"]) > TAKE):
        raise ValueError("a Momentum reply of the wrong shape")
    return doc


def rows_of(data, player, alias, tracked, now, momid):
    """momboards.flush tuples for this user's PBs on boards we track.  Every field
    is checked for type and range: the reply is somebody else's data."""
    import momboards        # imports surfd: not at accounts' import time
    out = []
    for e in data:
        if not isinstance(e, dict) or e.get("isPB") is not True:
            continue
        key = tuple(e.get(k) for k in ("mapID", "gamemode", "trackType", "trackNum"))
        if (not all(type(x) is int for x in key) or type(e.get("style")) is not int
                or e["style"] != 0 or type(e.get("userID")) is not int or e["userID"] != momid):
            continue
        name, t = tracked.get(key), e.get("time")
        tick = momboards.TICK.get(key[1])
        if (name is None or tick is None or type(t) not in (int, float)
                or not 0.0005 <= t < 1e6 or not math.isfinite(t)):
            continue
        track, leg = momboards.track_leg(key[2], key[3])
        ms = int(round(t * 1000.0))
        if ms < 1:                  # 0.0005 s rounds to 0 ms (half to even)
            continue
        when = momboards.created_epoch(e.get("createdAt")) or 0
        if not 0 < when <= now + 86400:
            when = now             # same date bounds as the board fetcher
        out.append((name, track, leg, player, alias, int(round(ms / 1000.0 / tick)),
                    1.0 / tick, ms, when, ""))
    return out


def step(db, tracked, budget, get, delay=1.5, now=None, deferred=()):
    """Round-robin the queued walks, one request each in turn, at most `budget`.
    `tracked` is {(mapid, gamemode, trackType, trackNum): map}.  -> requests made.
    The caller's refusal handling applies: whatever `get` raises stops the walk
    with its cursor where the last answered page left it."""
    import momboards
    if budget <= 0:
        return 0
    migrate_scan_mode(db)
    now = int(time.time()) if now is None else now
    spent = 0
    while spent < budget:
        work = db.execute("SELECT player, momid, cursor, asked, pages, scan_mode FROM momprofiles p"
                          " WHERE state IN (?, ?) ORDER BY NOT EXISTS (%s) AND updated > ?,"
                          " updated, asked, player LIMIT 3" % (ACCOUNT % "p.player"),
                          ACTIVE + (now - STARVE,)).fetchall()
        if not work:
            break
        for player, momid, cursor, asked, pages, mode in work:
            if spent >= budget:
                break
            time.sleep(delay)
            spent += 1
            where = (" WHERE player = ? AND cursor = ? AND asked = ? AND scan_mode = ?"
                     " AND state IN (?, ?)", (player, cursor, asked, mode) + ACTIVE)
            url = ("%s/users?steamID=%s" % (API, player) if not momid else
                   "%s/runs?userID=%d&isPB=true&take=%d&skip=%d"
                   % (API, momid, TAKE, 0 if mode == HEAD else cursor))
            try:
                body = get(url)
            except deferred:
                raise  # shared host cooldown/budget says nothing about this profile
            except Exception:
                # P1117 review 2: a refused walk gives up its turn, and after STRIKES
                # in a row ends; the caller rests the walks and goes on.
                try:
                    with db:
                        db.execute("UPDATE momprofiles SET updated = ?, strikes = strikes + 1,"
                                   " state = CASE WHEN strikes + 1 >= ? THEN 'refused' ELSE state END"
                                   + where[0], (now, STRIKES) + where[1])
                except sqlite3.Error:
                    pass
                raise
            try:
                doc = _json(body)
                if not momid:
                    ids = [u.get("id") for u in doc["data"]
                           if isinstance(u, dict) and u.get("steamID") == player]
                    ok = len(ids) == 1 and type(ids[0]) is int and 0 < ids[0] < 2 ** 53
                    with db:
                        if ok:
                            db.execute("INSERT INTO momusers (steamid, momid) VALUES (?, ?)"
                                       " ON CONFLICT (steamid) DO UPDATE SET momid = excluded.momid",
                                       (player, ids[0]))
                        db.execute("UPDATE momprofiles SET momid = ?, state = ?, updated = ?, strikes = 0"
                                   + where[0], (ids[0] if ok else 0, "queued" if ok else "unknown",
                                                now) + where[1])
                    continue
                named = db.execute("SELECT name FROM runs WHERE player = ? AND tier = 'momentum'"
                                   " ORDER BY submitted DESC LIMIT 1", (player,)).fetchone() or \
                    db.execute("SELECT name FROM accounts WHERE steamid = ? AND name != ''",
                               (player,)).fetchone()
                rows = rows_of(doc["data"], player, named[0] if named else "?", tracked, now,
                               momid)
                filed = momboards.flush(db, rows)
                nxt = (0 if mode == HEAD else cursor) + len(doc["data"])
                state = ("complete" if mode == HEAD or len(doc["data"]) < TAKE
                         or nxt >= doc["totalCount"] else "limited" if pages + 1 >= MAX_PAGES
                         else "partial")
                next_mode = mode if state == "partial" else HEAD
                with db:
                    db.execute("UPDATE momprofiles SET cursor = ?, state = ?, updated = ?,"
                               " pages = pages + 1, filed = filed + ?, strikes = 0, scan_mode = ?"
                               + where[0], (nxt, state, now, filed, next_mode) + where[1])
                print("Momentum profile %s: page %d, %d PB(s) received, %d new/improved filed"
                      % ("recent" if mode == HEAD else "history", pages + 1, len(doc["data"]), filed))
            except (ValueError, TypeError, OverflowError):
                # Not a refusal: a reply this walk cannot read ends it, and steamsync
                # queues it again after TTL.
                try:
                    with db:
                        db.execute("UPDATE momprofiles SET state = 'refused', updated = ?"
                                   + where[0], (now,) + where[1])
                except sqlite3.Error:
                    return spent
            except sqlite3.Error:
                return spent        # the cursor stays; the next tick asks again
    return spent
