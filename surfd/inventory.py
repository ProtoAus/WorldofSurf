"""Account cosmetics and badge grants, including Zoner and Mapper Admin permissions.

Caller owns BEGIN IMMEDIATE for grants/equipment. Account identity comes only
from social.session or the authenticated, CSRF-checked operator panel. Catalog
IDs and colour numbers are append-only; only fixed native/procedural models draw.
"""
import os
import secrets
import time

CAPACITY = 24  # UNL_MAX; page size is a display choice, not an ownership limit
DUNCE, STICK = 17, 18
BAT, LANCE = 19, 20   # P2485: the stick's bat and the admin lance, each its own gift
ROCKET = 21           # the rocket launcher, a gift (account_arms); only to a reader that asks with rl=1
PROPS = (STICK, BAT, LANCE, ROCKET)   # drawn with a game command (stick, bat, lance, rocket), never equipped
COLOURS = 12
CATALOG = {1: ("Ice outline", "aura"), 2: ("Paper party hat", "hat"), 3: ("Santa hat", "hat")}
# The default Red is implicit (including offline), not operator-removable. The
# other IDs follow chapter order: Black at 7, House at 8, Rainbow at 9.
RED, HOUSE = 4, 11
STORY = {1: (STICK, BAT), 2: (5,), 3: (6,), 4: (7,), 5: (8,), 6: (9,), 7: (10,), 8: (HOUSE,), 9: (12,)}
EVENTS = {1: (13,), 2: (14,), 3: (15,), 4: (16,)}
for item_id, name in enumerate(('Green', 'Blue', 'Cyan', 'Magenta', 'Yellow', 'Black',
                                'Beta House', 'Rainbow', 'Mint', 'Sky', 'Lilac', 'Peach'), 5):
    CATALOG[item_id] = (name, 'model') if item_id == HOUSE else (f'Spray Can ({name})', 'spray')
CATALOG[DUNCE] = ('Dunce cap', 'hat')
CATALOG[STICK] = ('Wooden stick', 'prop')
CATALOG[BAT] = ('Baseball bat', 'prop')
CATALOG[LANCE] = ('Jousting lance', 'prop')
CATALOG[ROCKET] = ('Rocket launcher', 'prop')
# One Santa-hat claim per account for every season, not a yearly key: a key per
# December would reopen eligibility and refill operator-revoked hats.
CHRISTMAS_EVENT = "christmas-2026"
ZONER = "zoner"
ROLES = {ZONER: 2, "developer": 4}
MAPPER_ADMIN = "mapper-admin"
TOURNAMENT_TESTER = "tournament-tester"
EXTRA_BADGES = {MAPPER_ADMIN: 8, TOURNAMENT_TESTER: 16}
BADGE_CATALOG = {
    ZONER: ("Zoner", "Allows this linked Steam account to publish zones from the zone editor. Removing the badge revokes future submissions."),
    "developer": ("Developer", "Allows Story/Event catalogue editing when enabled and changing lobby movement modes. Does not grant other game or site administration."),
    MAPPER_ADMIN: ("Mapper Admin", "Allows this linked Steam account to publish maps through F8. It does not grant zone editor or site administration. The legacy upload allowlist is managed separately."),
    TOURNAMENT_TESTER: ("Tournament Tester", "Recognition for playing a live round during the tournament beta. No permissions."),
}
SQL = """
CREATE TABLE IF NOT EXISTS account_cosmetics (
 steamid TEXT PRIMARY KEY, revision INTEGER NOT NULL DEFAULT 0
 CHECK(typeof(revision)='integer' AND revision BETWEEN 0 AND 16777215),
 badges INTEGER NOT NULL DEFAULT 0 CHECK(badges IN (0,2,4,6)));
CREATE TABLE IF NOT EXISTS account_items (
 steamid TEXT NOT NULL, item INTEGER NOT NULL, colour INTEGER NOT NULL,
 equipped INTEGER NOT NULL DEFAULT 0 CHECK(equipped IN (0,1)),
 PRIMARY KEY(steamid,item), CHECK(item IN (1,2)),
 CHECK(typeof(colour)='integer' AND colour BETWEEN 0 AND 11));
"""


# P1304: independently versioned ADDITIVE tables. Core schema stays unchanged:
# an older service can ignore event data without rejecting/downgrading the core
# DB or deleting gifts. Existing account/item/player/run/link tables are untouched.
SQL_EVENT = """
CREATE TABLE IF NOT EXISTS account_event_items (
 steamid TEXT NOT NULL REFERENCES account_cosmetics(steamid),
 item INTEGER NOT NULL CHECK(item=3),
 colour INTEGER NOT NULL DEFAULT 0 CHECK(typeof(colour)='integer' AND colour=0),
 equipped INTEGER NOT NULL DEFAULT 0 CHECK(equipped IN (0,1)),
 PRIMARY KEY(steamid,item));
CREATE TABLE IF NOT EXISTS account_event_grants (
 steamid TEXT NOT NULL REFERENCES account_cosmetics(steamid),
 event TEXT NOT NULL, recorded INTEGER NOT NULL,
 revoked INTEGER NOT NULL DEFAULT 0 CHECK(revoked IN (0,1)),
 PRIMARY KEY(steamid,event));
CREATE TABLE IF NOT EXISTS account_event_schema (
 version INTEGER PRIMARY KEY CHECK(version=1));
INSERT OR IGNORE INTO account_event_schema(version) VALUES(1);
"""


def ensure_event_schema(db):
    tables = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    required = {"account_event_items", "account_event_grants", "account_event_schema"}
    if "account_event_schema" in tables:
        versions = [r[0] for r in db.execute("SELECT version FROM account_event_schema")]
        columns = {"account_event_items": {"steamid", "item", "colour", "equipped"},
                   "account_event_grants": {"steamid", "event", "recorded", "revoked"}}
        if not required <= tables or versions != [1]:
            raise RuntimeError("Unsupported/incomplete event inventory schema")
        for table, expected in columns.items():
            if not expected <= {r[1] for r in db.execute(f"PRAGMA table_info({table})")}:
                raise RuntimeError("Unsupported/incomplete event inventory schema")
        return
    if tables & required:
        raise RuntimeError("Unversioned event inventory tables; preserve for inspection")
    try:
        db.executescript("BEGIN IMMEDIATE;\n" + SQL_EVENT + "\nCOMMIT;")
    except Exception:
        if db.in_transaction:
            db.rollback()
        raise


def ensure_reward_schema(db):
    # Additive: old services can still open the database with their original CHECKs.
    # A prop is drawn by a game command, never auto-equipped or worn as a hat.
    db.execute("""CREATE TABLE IF NOT EXISTS account_props (
        steamid TEXT NOT NULL REFERENCES account_cosmetics(steamid),
        item INTEGER NOT NULL CHECK(item=18), colour INTEGER NOT NULL DEFAULT 0 CHECK(colour=0),
        equipped INTEGER NOT NULL DEFAULT 0 CHECK(equipped=0),
        revoked INTEGER NOT NULL DEFAULT 0 CHECK(revoked IN (0,1)),
        PRIMARY KEY(steamid,item))""")
    db.execute("""CREATE TABLE IF NOT EXISTS account_accessories (
        steamid TEXT NOT NULL REFERENCES account_cosmetics(steamid),
        item INTEGER NOT NULL CHECK(item=17), colour INTEGER NOT NULL DEFAULT 0 CHECK(colour=0),
        equipped INTEGER NOT NULL DEFAULT 0 CHECK(equipped IN (0,1)),
        revoked INTEGER NOT NULL DEFAULT 0 CHECK(revoked IN (0,1) AND revoked+equipped<=1),
        PRIMARY KEY(steamid,item))""")
    db.execute("""CREATE TABLE IF NOT EXISTS account_rewards (
        steamid TEXT NOT NULL REFERENCES account_cosmetics(steamid),
        item INTEGER NOT NULL CHECK(typeof(item)='integer' AND item BETWEEN 5 AND 16),
        colour INTEGER NOT NULL DEFAULT 0 CHECK(colour=0),
        equipped INTEGER NOT NULL DEFAULT 0 CHECK(equipped IN (0,1)),
        revoked INTEGER NOT NULL DEFAULT 0 CHECK(revoked IN (0,1) AND revoked+equipped<=1),
        PRIMARY KEY(steamid,item))""")


# P2485: additive like account_props, whose CHECK(item=18) older services keep.
SQL_GEAR = """CREATE TABLE account_gear (
 steamid TEXT NOT NULL REFERENCES account_cosmetics(steamid),
 item INTEGER NOT NULL CHECK(item IN (19,20)), colour INTEGER NOT NULL DEFAULT 0 CHECK(colour=0),
 equipped INTEGER NOT NULL DEFAULT 0 CHECK(equipped=0),
 revoked INTEGER NOT NULL DEFAULT 0 CHECK(revoked IN (0,1)),
 PRIMARY KEY(steamid,item))"""


def ensure_gear_schema(db):
    """Until P2485 the wooden stick also drew the bat, so the table is born, in one transaction,
    with a bat row copied from every stick row (an operator revoke included)."""
    db.execute("BEGIN IMMEDIATE")
    try:
        if not db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='account_gear'").fetchone():
            db.execute(SQL_GEAR)
            db.execute("UPDATE account_cosmetics SET revision=revision+1 WHERE revision<16777215 AND steamid IN"
                       " (SELECT steamid FROM account_props WHERE item=? AND revoked=0)", (STICK,))
            db.execute("INSERT INTO account_gear(steamid,item,revoked)"
                       " SELECT steamid,?,revoked FROM account_props WHERE item=?", (BAT, STICK))
        db.execute("COMMIT")
    except BaseException:
        if db.in_transaction:      # SQLite may have rolled back itself (disk full, I/O)
            db.execute("ROLLBACK")
        raise


# The rocket launcher: additive like account_gear, whose CHECK(item IN (19,20)) older services keep.
SQL_ARMS = """CREATE TABLE IF NOT EXISTS account_arms (
 steamid TEXT NOT NULL REFERENCES account_cosmetics(steamid),
 item INTEGER NOT NULL CHECK(item=21), colour INTEGER NOT NULL DEFAULT 0 CHECK(colour=0),
 equipped INTEGER NOT NULL DEFAULT 0 CHECK(equipped=0),
 revoked INTEGER NOT NULL DEFAULT 0 CHECK(revoked IN (0,1)),
 PRIMARY KEY(steamid,item))"""


def ensure_arms_schema(db):
    db.execute("BEGIN IMMEDIATE")
    try:
        db.execute(SQL_ARMS)
        db.execute("COMMIT")
    except BaseException:
        if db.in_transaction:
            db.execute("ROLLBACK")
        raise


def chapter_rewards(calc, sid):
    for ladder in calc.get('lists', ()):
        awards = {'story': STORY, 'events': EVENTS}.get(ladder['id'])
        progress = ladder['mine'].get(sid)
        if not awards or not progress or not progress['t']:
            continue
        medals = {i for i, points, _ in progress['lv'] if points}
        for chapter, items in awards.items():
            if CATALOG[items[0]][1] == 'spray':
                # P2647 (Lex, 23 Dec 2026): any medal on every level the chapter offers, open or not.
                # No list: a missing/untimed catalogue offers nothing, so it grants nothing.
                need = ladder['need'][chapter - 1] if chapter <= len(ladder['need']) else ()
                if need and medals.issuperset(need):
                    yield from items
            # Stick and bat: the first Story medal. Beta House: its chapter open, on a real bar.
            elif chapter <= progress['open'] and (chapter == 1 or ladder['bars'][chapter - 1] > 0):
                yield from items


def grant_progress(db, sid, calc):
    """Caller holds the authenticated presence transaction. Keep earned items
    even when the ladder changes; an operator revoke leaves a tombstone."""
    due = sorted(set(chapter_rewards(calc, sid)))
    if not due:
        return []
    claimed = {r[0] for r in db.execute('SELECT item FROM account_rewards WHERE steamid=?'
                                        ' UNION ALL SELECT item FROM account_props WHERE steamid=?'
                                        ' UNION ALL SELECT item FROM account_gear WHERE steamid=?'
                                        ' UNION ALL SELECT item FROM account_arms WHERE steamid=?', (sid, sid, sid, sid))}
    new = [item for item in due if item not in claimed]
    if not new:
        return []
    ensure(db, sid)
    if db.execute('SELECT revision FROM account_cosmetics WHERE steamid=?', (sid,)).fetchone()[0] >= 16777215:
        return []
    bump(db, sid)
    for item in new:
        db.execute(f'INSERT INTO {item_table(item)}(steamid,item) VALUES(?,?)', (sid, item))
    return new


def ensure_badge_schema(db):
    """Additive, so older services keep reading the original CHECK-constrained mask."""
    if db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='account_badges'").fetchone():
        return False
    db.execute("CREATE TABLE account_badges (steamid TEXT NOT NULL REFERENCES accounts(steamid),"
               " badge TEXT NOT NULL, active INTEGER NOT NULL CHECK(active IN (0,1)),"
               " PRIMARY KEY(steamid,badge))")
    return True


def has_mapper_badge(db, sid):
    # The separately deployed upload service also supports a pre-badge surfd DB.
    if not db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='account_badges'").fetchone():
        return False
    return db.execute("SELECT 1 FROM account_badges WHERE steamid=? AND badge=? AND active=1",
                      (sid, MAPPER_ADMIN)).fetchone() is not None


def award_tournament_tester(db, sid):
    # A manual revoke leaves a tombstone so later tournaments cannot re-award it.
    db.execute("INSERT INTO account_badges(steamid,badge,active)"
               " SELECT steamid,?,1 FROM accounts WHERE steamid=?"
               " ON CONFLICT(steamid,badge) DO NOTHING", (TOURNAMENT_TESTER, sid))


def item_table(item):
    if type(item) is not int or item not in CATALOG:
        raise ValueError("Unknown item")
    if item == STICK:
        return 'account_props'
    if item in (BAT, LANCE):
        return 'account_gear'
    if item == ROCKET:
        return 'account_arms'
    if item == DUNCE:
        return 'account_accessories'
    if item > RED:
        return 'account_rewards'
    return "account_event_items" if item == 3 else "account_items"


def christmas_active(now=None, setting=os.environ.get):
    # P2287: SURFD_CHRISTMAS_EVENT 1/0 forces on/off; otherwise UTC Dec 1 .. Jan 8
    # every year. Never a client cvar/profile query. surfd passes its setting():
    # the guarded launcher execs gunicorn with only PATH/HOME, so surfd.env is the
    # operator's switch.
    flag = (setting("SURFD_CHRISTMAS_EVENT") or "").strip()
    if flag in ("0", "1"):
        return flag == "1"
    day = time.gmtime(time.time() if now is None else now)
    return day.tm_mon == 12 or (day.tm_mon == 1 and day.tm_mday <= 8)


def linked(db, sid):
    return db.execute("SELECT 1 FROM accounts a JOIN keylinks k ON k.steamid=a.steamid"
                      " WHERE a.steamid=? AND a.banned_at=0 LIMIT 1", (sid,)).fetchone() is not None


def has_zoner_badge(db, sid):
    """Stored operator grant; caller must verify linked, unbanned identity."""
    return db.execute("SELECT 1 FROM account_cosmetics WHERE steamid=? AND (badges & ?) != 0",
                      (sid, ROLES[ZONER])).fetchone() is not None


def bump(db, sid):
    row = db.execute("SELECT revision FROM account_cosmetics WHERE steamid=?", (sid,)).fetchone()
    if row is None or row[0] >= 16777215:
        raise ValueError("Inventory revision unavailable")
    db.execute("UPDATE account_cosmetics SET revision=revision+1 WHERE steamid=?", (sid,))


def grant(db, sid, item):
    if type(item) is not int or item not in CATALOG:
        raise ValueError("Unknown item")
    table = item_table(item)
    if db.execute(f"SELECT 1 FROM {table} WHERE steamid=? AND item=?", (sid, item)).fetchone():
        if item > RED and db.execute(f'UPDATE {table} SET revoked=0 WHERE steamid=? AND item=? AND revoked=1',
                                    (sid, item)).rowcount:
            bump(db, sid)
            return True
        return False
    if len(owned(db, sid)) >= CAPACITY:
        raise ValueError("Inventory is full")
    colour = secrets.randbelow(COLOURS) if item == 2 else 0
    bump(db, sid)
    db.execute(f"INSERT INTO {table}(steamid,item,colour) VALUES(?,?,?)", (sid, item, colour))
    return True


def starter_cap(db, sid):
    """After ensure(), on authenticated v4+ lobby presence only. Revoked rows count as claimed."""
    if db.execute('SELECT 1 FROM account_accessories WHERE steamid=? AND item=?', (sid, DUNCE)).fetchone():
        return
    if db.execute('SELECT revision FROM account_cosmetics WHERE steamid=?', (sid,)).fetchone()[0] < 16777215:
        grant(db, sid, DUNCE)


def ensure(db, sid):
    """One persistent starter grant, not a refill after an operator revokes it."""
    row = db.execute("SELECT revision FROM account_cosmetics WHERE steamid=?", (sid,)).fetchone()
    if row:
        # Older services can equip a hat without clearing newer hats. As in owned(),
        # their choice wins. Repair once on modern session activity, not on a profile read.
        if row[0] < 16777215:
            hats = db.execute('SELECT item FROM account_items WHERE steamid=? AND item=2 AND equipped=1'
                              ' UNION ALL SELECT item FROM account_event_items WHERE steamid=? AND equipped=1'
                              ' UNION ALL SELECT item FROM account_accessories WHERE steamid=? AND equipped=1'
                              ' ORDER BY item', (sid, sid, sid)).fetchall()
            if len(hats) > 1:
                bump(db, sid)
                for (item,) in hats[1:]:
                    db.execute(f'UPDATE {item_table(item)} SET equipped=0 WHERE steamid=? AND item=?', (sid, item))
        return
    db.execute("INSERT INTO account_cosmetics(steamid) VALUES(?)", (sid,))
    for item in (1, 2):
        grant(db, sid, item)


def owned(db, sid):
    items = [dict(id=r["item"], colour=r["colour"], equipped=r["equipped"])
             for r in db.execute("SELECT item,colour,equipped FROM account_items WHERE steamid=?"
                                 " UNION ALL SELECT item,colour,equipped FROM account_event_items WHERE steamid=?"
                                 " UNION ALL SELECT item,colour,equipped FROM account_rewards WHERE steamid=? AND revoked=0"
                                 " UNION ALL SELECT item,colour,equipped FROM account_accessories WHERE steamid=? AND revoked=0"
                                 " UNION ALL SELECT item,colour,equipped FROM account_props WHERE steamid=? AND revoked=0"
                                 " UNION ALL SELECT item,colour,equipped FROM account_gear WHERE steamid=? AND revoked=0"
                                 " UNION ALL SELECT item,colour,equipped FROM account_arms WHERE steamid=? AND revoked=0"
                                 " ORDER BY item", (sid, sid, sid, sid, sid, sid, sid))]
    # Also keep read-only profiles / saturated revisions coherent before ensure()
    # can reconcile equipment left by a service unaware of the newer hats.
    hat = False
    for r in items:
        if r['equipped'] and CATALOG[r['id']][1] == 'hat':
            if hat:
                r['equipped'] = 0
            hat = True
    return items


def public(db, sid):
    if not linked(db, sid):
        return {"roles": 0, "outline": 0, "hat": 0, "santa": 0, "items": []}
    row = db.execute("SELECT badges FROM account_cosmetics WHERE steamid=?", (sid,)).fetchone()
    result = {"roles": 1 | (row[0] if row else 0), "outline": 0, "hat": 0, "santa": 0, "items": owned(db, sid)}
    badges = sum(EXTRA_BADGES.get(r[0], 0) for r in db.execute(
        "SELECT badge FROM account_badges WHERE steamid=? AND active=1", (sid,)))
    if badges:
        result["badges"] = badges  # separate wire field; old VMs reject roles > 7
    for r in result["items"]:
        if r["equipped"]:
            if r["id"] == 1:
                result["outline"] = 1
            elif r["id"] == 2:
                result["hat"] = r["colour"] + 1
            elif r["id"] == 3:
                result["santa"] = 1
    if result["santa"]:
        result["hat"] = 0  # legacy first-three-field kit remains valid; only one head slot
    return result


def snapshot(db, sid):
    row = db.execute("SELECT revision FROM account_cosmetics WHERE steamid=?", (sid,)).fetchone()
    result = dict(revision=row[0] if row else 0, **public(db, sid))
    result["items"] = owned(db, sid)
    return result


def for_wire(value, version, gear=False, rl=False):
    # Old SSQC rejects unknown IDs. V3+ and public profiles also show the
    # guaranteed Red; no additional database grant on every old account.
    # P2485: the bat and lance only to a reader that asks (gear); `gear` in the
    # reply tells a new lobby that the stick no longer brings the bat.
    # The rocket launcher (21) only to a gear reader that also asks with rl: a lobby
    # before it refuses a whole inventory holding an id past 20.
    value = dict(value)
    if gear:
        value['gear'] = 1
    else:
        value['items'] = [r for r in value['items'] if r['id'] not in (BAT, LANCE)]
    if not (gear and rl):
        value['items'] = [r for r in value['items'] if r['id'] != ROCKET]
    if version in (3, '3', 4, '4', 5, '5'):
        if version not in (5, '5'):
            limit = DUNCE if version in (4, '4') else DUNCE - 1
            value['items'] = [r for r in value['items'] if r['id'] <= limit]
        if value['roles'] & 1:
            selected = any(r['equipped'] and CATALOG[r['id']][1] == 'spray' for r in value['items'])
            red = dict(id=RED, colour=0, equipped=int(not selected))
            value['items'] = sorted([*value['items'], red], key=lambda r: r['id'])
        return value
    limit = 3 if version in (2, '2') else 2
    if limit == 2:
        value.pop('santa', None)
    value['items'] = [r for r in value['items'] if r['id'] <= limit]
    return value


def grant_christmas_presence(db, sid, now, setting=os.environ.get):
    """Caller validated a trusted game roster/session or signed menu heartbeat
    and owns its transaction.

    A web/profile/inventory request never calls this. The marker survives revoke
    so later polls cannot refill an operator-removed event gift.
    """
    if not christmas_active(now, setting) or not linked(db, sid):
        return False
    ensure(db, sid)
    if db.execute("SELECT 1 FROM account_event_grants WHERE steamid=? AND event=?",
                  (sid, CHRISTMAS_EVENT)).fetchone():
        return False
    current = snapshot(db, sid)
    has_hat = any(r["id"] == 3 for r in current["items"])
    if not has_hat and (len(current["items"]) >= CAPACITY or current["revision"] >= 16777215):
        return False  # fail closed without consuming eligibility or breaking the roster
    changed = False if has_hat else grant(db, sid, 3)
    db.execute("INSERT INTO account_event_grants(steamid,event,recorded) VALUES(?,?,?)",
               (sid, CHRISTMAS_EVENT, int(now)))
    return changed


def equip(db, sid, item, on, revision):
    if item in PROPS:
        raise ValueError('Draw it in a lobby: type %s' % {STICK: 'stick', BAT: 'bat', LANCE: 'lance', ROCKET: 'rocket'}[item])
    if (type(item) is not int or (item != RED and item not in CATALOG)
            or type(on) is not int or on not in (0, 1)):
        raise ValueError("Invalid equipment")
    current = snapshot(db, sid)
    if current["revision"] != revision:
        return None
    if item == RED:
        if not on:
            raise ValueError('Select another spray can instead')
        if db.execute('UPDATE account_rewards SET equipped=0 WHERE steamid=? AND item<>? AND equipped=1',
                      (sid, HOUSE)).rowcount:
            bump(db, sid)
        return snapshot(db, sid)
    owned = next((r for r in current["items"] if r["id"] == item), None)
    if owned is None:
        raise ValueError("You do not own that item")
    conflicting = on and any(r["equipped"] and r["id"] != item and
                             CATALOG[r["id"]][1] == CATALOG[item][1] for r in current["items"])
    if owned["equipped"] != on or conflicting:
        bump(db, sid)
        for row in current['items']:
            other = row['id']
            if on and row['equipped'] and other != item and CATALOG[other][1] == CATALOG[item][1]:
                db.execute(f"UPDATE {item_table(other)} SET equipped=0 WHERE steamid=? AND item=?", (sid, other))
        db.execute(f"UPDATE {item_table(item)} SET equipped=? WHERE steamid=? AND item=?", (on, sid, item))
    return snapshot(db, sid)


def administer(db, sid, op, value):
    if not linked(db, sid):
        raise ValueError("Choose a linked, non-banned Steam account")
    if op in ("add-role", "remove-role") and value in EXTRA_BADGES:
        db.execute("INSERT INTO account_badges(steamid,badge,active) VALUES(?,?,?)"
                   " ON CONFLICT(steamid,badge) DO UPDATE SET active=excluded.active",
                   (sid, value, int(op == "add-role")))
        return snapshot(db, sid)
    ensure(db, sid)
    if op == "grant":
        grant(db, sid, value)
    elif op == "revoke":
        if type(value) is not int or value not in CATALOG:
            raise ValueError("Unknown item")
        table = item_table(value)
        if db.execute(f"SELECT 1 FROM {table} WHERE steamid=? AND item=?", (sid, value)).fetchone():
            bump(db, sid)
            if value > RED:
                db.execute(f'UPDATE {table} SET revoked=1,equipped=0 WHERE steamid=? AND item=?', (sid, value))
            else:
                db.execute(f"DELETE FROM {table} WHERE steamid=? AND item=?", (sid, value))
        elif value in (DUNCE, *PROPS):
            # A pre-emptive operator revoke also prevents the first automatic claim.
            db.execute(f'INSERT INTO {table}(steamid,item,revoked) VALUES(?,?,1)', (sid, value))
        if value == 3:
            db.execute("INSERT INTO account_event_grants(steamid,event,recorded,revoked) VALUES(?,?,?,1)"
                       " ON CONFLICT(steamid,event) DO UPDATE SET revoked=1",
                       (sid, CHRISTMAS_EVENT, int(time.time())))
    elif op in ("add-role", "remove-role"):
        if value not in ROLES:
            raise ValueError("Unknown badge")
        bit = ROLES[value]
        badges = db.execute("SELECT badges FROM account_cosmetics WHERE steamid=?", (sid,)).fetchone()[0]
        new = badges | bit if op == "add-role" else badges & ~bit
        if new != badges:
            bump(db, sid)
            db.execute("UPDATE account_cosmetics SET badges=? WHERE steamid=?", (new, sid))
    else:
        raise ValueError("Unknown inventory action")
    return snapshot(db, sid)
