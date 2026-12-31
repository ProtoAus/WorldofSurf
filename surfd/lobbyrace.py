"""Public lobby mode catalogue and standalone personal bests."""

import functools
import os
import re

import mapmanifest

MODES = {"default", "goldsrc250", "ahop", "cs16"}
CS16_PROFILE = "cs16-v1"
CS16_CAPABLE = 2  # 1 is the older lobby race protocol, without Source CS16 timing.
# Mover ticks per second. Do not accept a duration supplied by a client.
RATES = {"goldsrc250": 250.0, "ahop": 1 / 0.015, "cs16": 100.0}
# P3045: ahop on the new movement (mover 27) is a board of its own.  A lobby that runs it names the board with the time;
# the mode stays "ahop" everywhere else.  From the first new time on, the new board is the one shown (moverboard.py has
# the same rule for the ordinary lobbies' boards), and the old times are listed beside it.
AHOP_NEW = "ahop-27"


def finish_race(named):
    """What a mode finish names as `race` -> (the mode, the board its time goes to)."""
    return ("ahop", AHOP_NEW) if named == AHOP_NEW else (named, named)


def ahop_shown(db):
    return AHOP_NEW if db.execute("SELECT 1 FROM lobby_race_bests WHERE race = ? LIMIT 1",
                                  (AHOP_NEW,)).fetchone() else "ahop"


NAME = re.compile(r"[a-z0-9_][a-z0-9_.-]{0,62}")
COURSE = re.compile(r"([a-f0-9]{8}):([a-f0-9]{64})")
# P2292: the lobby's `why=w1,w2` on a mode finish (sv_timer.qc SV_GapWords, tournament_rules.SCORE_WHY's words);
# any other word is "other".  Kept in lobby_race_marks for the admin review page only.
WHY_WORDS = frozenset(("input", "slowclock", "nocounts", "noclock", "nomap", "noruleset", "nojournal", "bank",
                       "retry", "unrec", "startlag"))
# P2292: the marks of a standing personal best, keyed as lobby_race_bests and stamped with its `achieved`, so a best
# a later write replaced (an older generation's store, which knows no marks) matches none.  Its own table: the
# older generations' store inserts lobby_race_bests positionally.  ON THE LIVE DATABASE A HAND STEP BEFORE STAGING.
MARKS_SQL = ("CREATE TABLE IF NOT EXISTS lobby_race_marks (race TEXT NOT NULL, map TEXT NOT NULL,"
             " track INTEGER NOT NULL, leg INTEGER NOT NULL, player TEXT NOT NULL, marks TEXT NOT NULL,"
             " achieved INTEGER NOT NULL, PRIMARY KEY (race, map, track, leg, player))")


def schema(db):
    # Older service generations ignore these additive columns and the mode boards.
    with db:
        db.execute("BEGIN IMMEDIATE")
        for table, col, definition in (
            ("lobbies", "race", "TEXT NOT NULL DEFAULT 'default'"),
            ("lobbies", "race_capable", "INTEGER NOT NULL DEFAULT 0"),
            ("lobbies", "race_course", "TEXT NOT NULL DEFAULT ''"),
            ("assignments", "race", "TEXT NOT NULL DEFAULT 'default'"),
        ):
            if col not in {r[1] for r in db.execute(f"PRAGMA table_info({table})")}:
                db.execute(f"ALTER TABLE {table} ADD COLUMN {col} {definition}")
        db.execute("""CREATE TABLE IF NOT EXISTS lobby_race_bests (
            race TEXT NOT NULL, map TEXT NOT NULL, track INTEGER NOT NULL,
            leg INTEGER NOT NULL, player TEXT NOT NULL, name TEXT NOT NULL,
            millis INTEGER NOT NULL, achieved INTEGER NOT NULL,
            PRIMARY KEY (race, map, track, leg, player)
        )""")
        db.execute("""CREATE INDEX IF NOT EXISTS lobby_race_order
            ON lobby_race_bests (race, map, track, leg, millis, achieved, player)""")
        db.execute("""CREATE TABLE IF NOT EXISTS lobby_cs16_courses (
            map TEXT NOT NULL, board TEXT NOT NULL, first_seen INTEGER NOT NULL,
            PRIMARY KEY (map, board)
        )""")
        # P2292: a hand step on the live database (MARKS_SQL), so a start that finds it writes nothing.
        if not db.execute("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'lobby_race_marks'").fetchone():
            db.execute(MARKS_SQL)


def source_surf(mapname):
    return not mapname.endswith("_gs") and mapmanifest.map_mode(mapname) == "surf"


def source_bsp(path):
    if not path:
        return False
    try:
        with open(path, "rb") as source:
            return source.read(4) == b"VBSP"
    except OSError:
        return False


def cs16_current(db, mapname, since):
    # Prefer the course served by most live, ordinary lobbies. Ties are stable;
    # after they switch away, use the most recently introduced known course.
    row = db.execute("""SELECT race_course FROM lobbies
        WHERE lower(map)=? AND race='cs16' AND race_capable=? AND race_course<>'' AND last_seen>?
          AND NOT EXISTS (SELECT 1 FROM tournament_reservations r WHERE r.node=lobbies.node)
        GROUP BY race_course ORDER BY count(*) DESC, race_course LIMIT 1""",
        (mapname, CS16_CAPABLE, since)).fetchone()
    if not row:
        row = db.execute("""SELECT board FROM lobby_cs16_courses WHERE map=?
            ORDER BY first_seen DESC, rowid DESC LIMIT 1""", (mapname,)).fetchone()
    return row[0] if row else ""


def cs16_board_key(course):
    match = COURSE.fullmatch(course)
    return f"{CS16_PROFILE}:{course}" if match and match[1] != "00000000" else ""


@functools.lru_cache(maxsize=4)
def _ahop_maps(path, stamp):
    with open(path, encoding="utf-8") as source:
        return frozenset(fields[1].lower() for line in source
                         if len(fields := line.split()) >= 10 and fields[0] == "meta"
                         and fields[9] == "9" and NAME.fullmatch(fields[1].lower()))


def ahop_maps(path):
    try:
        st = os.stat(path)
        if st.st_size <= 8 * 1024 * 1024:
            return _ahop_maps(path, (st.st_ino, st.st_mtime_ns, st.st_ctime_ns, st.st_size))
    except (OSError, UnicodeError):
        pass
    return frozenset()


def allows(race, mapname, mapmeta):
    if race == "default":
        return True
    if mapname.endswith("_gs"):
        return race in ("goldsrc250", "cs16")
    if race == "goldsrc250":
        return mapname.startswith("bhop_") or mapname == "agtricks"
    if race == "cs16":
        return source_surf(mapname)
    return race == "ahop" and (mapname.startswith("ahop_") or mapname in ahop_maps(mapmeta))


def why_of(raw):
    """P2292: a mode finish's `why=w1,w2` as space-separated sorted WHY_WORDS ('other' for the rest), '' for none."""
    words = {w if w in WHY_WORDS else "other" for w in str(raw or "")[:256].replace(" ", "").split(",")[:16] if w}
    return " ".join(sorted(words))


def store(db, race, mapname, track, leg, player, name, millis, now, marks=""):
    """Keep the player's best; -> True when this finish is it now.  P2292: its `marks` (why_of) go with it into
    lobby_race_marks, and a new best without marks clears the old one's."""
    stored = db.execute("""INSERT INTO lobby_race_bests (race, map, track, leg, player, name, millis, achieved)
        VALUES (?,?,?,?,?,?,?,?)
        ON CONFLICT(race, map, track, leg, player) DO UPDATE SET
        name=excluded.name, millis=excluded.millis, achieved=excluded.achieved
        WHERE excluded.millis < lobby_race_bests.millis""",
        (race, mapname, track, leg, player, name, millis, now)).rowcount > 0
    if stored and marks:
        db.execute("""INSERT INTO lobby_race_marks (race, map, track, leg, player, marks, achieved)
            VALUES (?,?,?,?,?,?,?) ON CONFLICT(race, map, track, leg, player) DO UPDATE SET
            marks=excluded.marks, achieved=excluded.achieved""", (race, mapname, track, leg, player, marks, now))
    elif stored:
        db.execute("DELETE FROM lobby_race_marks WHERE race=? AND map=? AND track=? AND leg=? AND player=?",
                   (race, mapname, track, leg, player))
    return stored


def marked(db, limit):
    """P2292, admin only: standing mode bests that carry marks, newest first, each with its board place."""
    return [dict(row) for row in db.execute("""SELECT k.race, k.map, k.track, k.leg, k.player, k.marks,
            b.name, b.millis, b.achieved,
            (SELECT COUNT(*) FROM lobby_race_bests o WHERE o.race = b.race AND o.map = b.map AND o.track = b.track
               AND o.leg = b.leg AND (o.millis < b.millis OR (o.millis = b.millis AND (o.achieved < b.achieved
               OR (o.achieved = b.achieved AND o.player < b.player))))) + 1 AS pos
          FROM lobby_race_marks k JOIN lobby_race_bests b ON b.race = k.race AND b.map = k.map AND b.track = k.track
           AND b.leg = k.leg AND b.player = k.player AND b.achieved = k.achieved
         WHERE k.marks <> '' ORDER BY k.achieved DESC, k.race, k.map, k.player LIMIT ?""", (limit,))]


def board(db, race, mapname, track, leg):
    return [dict(row) for row in db.execute("""SELECT name, millis FROM lobby_race_bests
        WHERE race=? AND map=? AND track=? AND leg=?
        ORDER BY millis, achieved, player LIMIT 20""", (race, mapname, track, leg))]
