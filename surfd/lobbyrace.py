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
NAME = re.compile(r"[a-z0-9_][a-z0-9_.-]{0,62}")
COURSE = re.compile(r"([a-f0-9]{8}):([a-f0-9]{64})")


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


def store(db, race, mapname, track, leg, player, name, millis, now):
    db.execute("""INSERT INTO lobby_race_bests VALUES (?,?,?,?,?,?,?,?)
        ON CONFLICT(race, map, track, leg, player) DO UPDATE SET
        name=excluded.name, millis=excluded.millis, achieved=excluded.achieved
        WHERE excluded.millis < lobby_race_bests.millis""",
        (race, mapname, track, leg, player, name, millis, now))


def board(db, race, mapname, track, leg):
    return [dict(row) for row in db.execute("""SELECT name, millis FROM lobby_race_bests
        WHERE race=? AND map=? AND track=? AND leg=?
        ORDER BY millis, achieved, player LIMIT 20""", (race, mapname, track, leg))]
