"""P3045: old and new ahop times are never on one board.

The game's new movement code has a number of its own for ahop, 27, and Lex gave it a fresh leaderboard: the two
movements do not give the same times.  Surf (26, 31), bhop (25), Trick (28), HL2 (29) and every other kind of play (30) share
their boards with the movement before them, so nothing here touches those.

WHAT DECIDES is the number a run was made with (`mover=` on the lobby's post, checked against the recording's own
`pmsrcver` pin; the pin alone for a TAS upload) -- no date, no map list, no command on the switch day.

HOW.  The board key is `runs.tier`, and every reader names the tiers it wants, so a set-aside board is a tier nobody
names, exactly as boardarchive.py parks one ("mode:<label>:<tier>", inside any "banned:"):

  "<tier>"                  the board every page shows.  Until the first new run of a map: its old times.  After: new only.
  "mode:ahop-old:<tier>"    the old board.  /board/map?tier=ahop_old shows it ("Ahop before Dec 2026" on the page).
  "mode:ahop-27:<tier>"     new runs that arrived while the map's board is still the old one: a TAS upload before any
                            lobby has switched, or a new run on a map whose own recordings say it is not an ahop map.

split() is the one moment the boards change place: the first number-27 run a LOBBY posts on the map.  With the first
one of all, every map whose recordings show the ahop rules is split at once, so a player's page or a total never
adds old and new ahop times together.  A lobby that goes back to the old movement files on the old board.

UNDO, per map, when a switch is taken back for good:
    boardarchive.py restore --map M --label ahop-old --park-live-as ahop-27 --apply
after which the map's old times are its board again, as if no new run had come.
"""
import re

import boardarchive

AHOP_NEW = (27,)                    # pmove.h PMSRC_NEWAHOP
MOVER_MAX = 9999                    # above any number: trial maps are 1000 + n and post nothing
OLD, WAIT = "ahop-old", "ahop-27"
VIEW = "ahop_old"                   # what a reader asks for; never stored
AHOP_SLOPES = 3                     # pm_fixslopes of the ahop rules (mode_ahop.cfg), in every recording's pmpin
LOOK_AT = 12                        # recordings of one map read to learn its rules

_PIN = re.compile(r"(?:^|\s)%s=(-?[0-9]+(?:\.[0-9]+)?)(?=\s|$)")


_IS_NEW = "mover = %d" % AHOP_NEW[0]                                          # both spelled as in the indexes below, or
_IS_OLD = "tier >= 'mode:%s:' AND tier < 'mode:%s;'" % (OLD, OLD)           # SQLite does not use them


def columns(conn):
    """IDEMPOTENT: runs.mover and replays.mover, the movement's number; 0 for every row before it (an old one).  And two
    small indexes, so that asking whether a map is split reads only ahop rows."""
    for table in ("runs", "replays"):
        if "mover" not in {r[1] for r in conn.execute("PRAGMA table_info(%s)" % table)}:
            try:
                conn.execute("ALTER TABLE %s ADD COLUMN mover INTEGER NOT NULL DEFAULT 0" % table)
            except Exception as exc:                    # sqlite3.OperationalError: another worker was first
                if "duplicate column" not in str(exc):
                    raise
    conn.execute("CREATE INDEX IF NOT EXISTS runs_ahopnew ON runs (map) WHERE " + _IS_NEW)
    conn.execute("CREATE INDEX IF NOT EXISTS runs_ahopold ON runs (map) WHERE " + _IS_OLD)
    conn.commit()


def ready(db):
    """A surfd with columns() has run on this database (tasindex runs beside whichever generation is live)."""
    return all("mover" in {r[1] for r in db.execute("PRAGMA table_info(%s)" % t)} for t in ("runs", "replays"))


def pin(pmpin, name):
    """The number `name` has in a recording's pmpin line, or None."""
    m = re.search(_PIN.pattern % re.escape(name), pmpin or "")
    return float(m.group(1)) if m else None


def number(posted, header=None):
    """The run's number: its recording's pin when there is one (what it was made with), else the lobby's word; 0 unknown."""
    seen = pin((header or {}).get("pmpin"), "pmsrcver")
    if seen is not None:
        return int(seen)
    return int(posted) if re.fullmatch(r"[0-9]{1,4}", posted or "") else 0


def is_new(mover):
    return mover in AHOP_NEW


def stored_tier(view, style):
    """The tier rows of the old board stand on, for the reader's `style`."""
    return boardarchive.park("community" if style == "tas" else "ranked", OLD)


def base_tier(tier):
    """`tier` without a label of ours: what the run is, whichever board holds it."""
    label = boardarchive.parked_label(tier)
    return boardarchive.unpark(tier, label) if label in (OLD, WAIT) else tier


def family(tier, tiers):
    """`tiers` as they are spelled on the board `tier` stands on (surfd._family)."""
    label = boardarchive.parked_label(tier)
    return tuple(boardarchive.park(t, label) for t in tiers) if label in (OLD, WAIT) else tuple(tiers)


def set_mover(db, key, mover):
    """runs.mover of the row `key` (map, track, leg, tier, style, player) just written, as surfd._set_marks."""
    db.execute("UPDATE runs SET mover = ? WHERE map=? AND track=? AND leg=? AND tier=? AND style=? AND player=?",
               (int(mover or 0),) + tuple(key))


def is_split(db, mapname):
    """The map's shown board is the new one: a new run stands on it, or old times wait beside it."""
    return (db.execute("SELECT 1 FROM runs WHERE map = ? AND " + _IS_OLD + " LIMIT 1", (mapname,)).fetchone() is not None
            or any(boardarchive.is_live_wos(r[0]) for r in db.execute(
                "SELECT tier FROM runs WHERE map = ? AND " + _IS_NEW, (mapname,))))


def ahop_rules(db, mapname, header):
    """Whether the map's own newest old recordings were made with the ahop rules: True, False, or None (none can be
    read).  `header(row)` -> the recording's header dict, or None."""
    for row in db.execute("SELECT * FROM replays WHERE map = ? AND kind = 'run' AND leg = 0"
                          " AND tier NOT LIKE '%mode:%' ORDER BY submitted DESC, id DESC LIMIT ?", (mapname, LOOK_AT)):
        slopes = pin((header(row) or {}).get("pmpin"), "fixslopes")
        if slopes is not None:
            return slopes == AHOP_SLOPES
    return None


def split(db, mapname):
    """The map's old times become its old board and what waited its board.  The caller's write transaction.
    -> (old rows and recordings moved, waiting ones moved)."""
    live = {}
    for table, extra, key in (("runs", "", "rowid"), ("replays", " AND kind = 'run'", "id")):
        live[table] = db.execute("SELECT %s, tier, mover FROM %s WHERE map = ?%s" % (key, table, extra),
                                 (mapname,)).fetchall()
    old = waited = 0
    for table, key in (("runs", "rowid"), ("replays", "id")):
        for rid, tier, mover in live[table]:
            if boardarchive.is_live_wos(tier) and mover not in AHOP_NEW:
                db.execute("UPDATE %s SET tier = ? WHERE %s = ?" % (table, key), (boardarchive.park(tier, OLD), rid))
                old += 1
        for rid, tier, mover in live[table]:            # the slots are free now
            if boardarchive.parked_label(tier) == WAIT and mover in AHOP_NEW:
                db.execute("UPDATE %s SET tier = ? WHERE %s = ?" % (table, key), (boardarchive.unpark(tier, WAIT), rid))
                waited += 1
    return old, waited


def first_ever(db):
    """No lobby's new ahop run is on any board yet."""
    return not any(boardarchive.is_live_wos(r[0]) for r in db.execute("SELECT tier FROM runs WHERE " + _IS_NEW))


def place(db, mapname, tier, mover, header, maps=tuple, log=None, lobby=True):
    """The tier a run of `mover` on this map is filed under.  Inside the caller's write transaction (BEGIN IMMEDIATE:
    two lobbies may post at once); a lobby's first new run splits the boards.  maps(): the names worth a look with the
    first one of all."""
    if not is_new(mover):
        return boardarchive.park(tier, OLD) if is_split(db, mapname) else tier
    if is_split(db, mapname):
        return tier
    if not lobby:
        return boardarchive.park(tier, WAIT)
    if ahop_rules(db, mapname, header) is False:
        if log:
            log.warning("a number %d run on %s, whose recordings are not ahop: kept aside as mode:%s:, the board stays",
                        mover, mapname, WAIT)
        return boardarchive.park(tier, WAIT)
    todo = [mapname]
    if first_ever(db):
        todo += [m for m in sorted(set(maps()) - {mapname}) if ahop_rules(db, m, header)]
    for name in todo:
        old, waited = split(db, name)
        if log:
            log.warning("ahop boards: %s has the new board now; %d old rows and recordings are its old board, %d waited",
                        name, old, waited)
    return tier


def needs_lock(db, mapname, mover):
    """Cheap, outside the lock: whether this run's board could be anything but the ordinary one."""
    return is_new(mover) or is_split(db, mapname)
