"""Steam-account friendships and lobby-mediated presence/private chat.

Lobby capabilities are minted only by accounts.register's VERIFIED proof path
and stay on the lobby. Menu proofs use a separate fixed signature domain;
message proofs additionally bind recipient and exact UTF-8 body hash. Every use rechecks the
key link and ban, and binds the capability to that lobby's node. Presence and
join addresses are never supplied by clients. Messages are operator-readable,
not E2E encrypted, and bounded: P1200 (Lex) keeps them MESSAGE_TTL, the room's
last ROOM_KEEP lines and each sender's last DM_KEEP to each friend.
"""
import hashlib
import hmac
import importlib.util
import json
import logging
from pathlib import Path
import re
import secrets
import sqlite3
import time
from flask import Response, request
import accounts
import viewmodel
import inventory
import playstats
import story_editor

MAX_FRIENDS = 128
PRESENCE_TTL = 16
SESSION_TTL = 86400
MESSAGE_TTL = 30 * 86400        # P1200: saved, so a DM to an offline friend waits for them
LOBBY_DM_TTL = 120              # a lobby relays only DMs this recent; older ones wait in the menu
ROOM_KEEP = 128
DM_KEEP = 50                    # per sender and recipient
MESSAGES_MAX = 20000            # every saved line; past it the heaviest sender's oldest go (make_room)
# P1206: a read mark is a row like the room's: sender = the reader, recipient =
# READ + reader + ":" + friend (a (recipient,id) index range per reader), body = the newest
# id read. Every message read names its recipient or excludes '@...'.
READ = "@read:"
READ_FORM = re.compile(r"[0-9a-f]{8}:[0-9]{1,10}\Z")
PURGE_EVERY = 600               # s between expiry sweeps in a worker; the TTL is 30 days
# What menus before P1200 accept (they refuse more than 32), and `hist=1` (a P1200 menu);
# DMs also per conversation, so a chatty friend cannot push a quiet one out of the snapshot.
SNAP_ROOM, SNAP_DM, SNAP_PEER = 24, 32, 16
HIST_ROOM, HIST_DM, HIST_PEER = 50, 120, DM_KEEP
SNAP_BYTES = 120000
TOKEN = re.compile(r"[0-9a-f]{64}\Z")
MARK = re.compile(r"[0-9a-f]{8}(?:[0-9a-f]{4})?\Z")
MENU_NONCE = re.compile(r"[0-9a-f]{32}\Z")
MENU_SIG = re.compile(r"[0-9a-f]{128}\Z")
MENU_EXP = re.compile(r"[0-9]{10}\Z")
MENU_TTL = 30
MENU_PRESENCE_TTL = 35
MENU_CHAT_SQL = """
CREATE TABLE IF NOT EXISTS social_menu_messages (
 proof TEXT PRIMARY KEY, until INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS social_menu_messages_until ON social_menu_messages(until);
"""
CHAT_ROOM = "@menu"
CHAT_TARGET = re.compile(r"(?:-|[0-9a-f]{8}):[0-9a-f]{64}\Z")
MENU_PRESENCE_SQL = """
CREATE TABLE IF NOT EXISTS social_menu_presence (
 pub TEXT PRIMARY KEY, steamid TEXT NOT NULL, seen INTEGER NOT NULL,
 challenge_until INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS social_menu_presence_seen ON social_menu_presence(seen);
CREATE INDEX IF NOT EXISTS social_menu_presence_account ON social_menu_presence(steamid);
"""
MENU_STATEMENT = "FTESURF-FRIENDS 1\nserver play.proto.bar:443\nnonce %s\nop %s\nwho %s\n"
# P2270 (Lex): everyone playing is listed; 0.1.90 menus still offer these two buttons.
ONLINE_WRITES = ("online-show", "online-hide")
ONLINE_SCOPES = ("online", *ONLINE_WRITES)
ONLINE_EVERYONE = "Online Players lists everyone who is playing. There is nothing to switch on or off."
ONLINE_PAGE = 48
# P2266's opt-in table: unread since P2270, still created so either generation starts on this DB.
ONLINE_SQL = """
CREATE TABLE IF NOT EXISTS social_online_sharing (
 steamid TEXT PRIMARY KEY, visible INTEGER NOT NULL, changed_until INTEGER NOT NULL);
"""


def online_schema(db):
    db.execute(ONLINE_SQL)
    db.execute("CREATE TABLE IF NOT EXISTS online_samples (at INTEGER PRIMARY KEY, players INTEGER NOT NULL)")
    db.execute("CREATE TABLE IF NOT EXISTS online_guests (node TEXT PRIMARY KEY, seen INTEGER NOT NULL, players INTEGER NOT NULL)")


def menu_target(op, who):
    return ((op in ("list", "presence", "chat") and who == "-")
            or (op == "join" and len(who) == 8 and bool(MARK.fullmatch(who)))
            or (op == "message" and bool(CHAT_TARGET.fullmatch(who)))
            or (op == "add" and bool(MARK.fullmatch(who)))      # P2328: the menu profile's "Add friend"
            or (op == "storyedit" and bool(TOKEN.fullmatch(who))))
SQL = """
CREATE TABLE IF NOT EXISTS social_friends (
 lo TEXT NOT NULL, hi TEXT NOT NULL, asker TEXT NOT NULL,
 accepted INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(lo,hi));
CREATE INDEX IF NOT EXISTS social_friends_hi ON social_friends (hi);
CREATE TABLE IF NOT EXISTS social_sessions (
 token TEXT PRIMARY KEY, pub TEXT NOT NULL, steamid TEXT NOT NULL,
 node TEXT NOT NULL, issued INTEGER NOT NULL, seen INTEGER NOT NULL DEFAULT 0,
 ack INTEGER NOT NULL DEFAULT 0);
CREATE INDEX IF NOT EXISTS social_sessions_seen ON social_sessions (steamid,seen);
CREATE TABLE IF NOT EXISTS social_messages (
 id INTEGER PRIMARY KEY AUTOINCREMENT, sender TEXT NOT NULL,
 recipient TEXT NOT NULL, body TEXT NOT NULL, sent INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS social_messages_recipient ON social_messages (recipient,id);
"""


# Activity is volatile presence, not run history or a schema migration. A worker
# without this poll's sample shows no stage, never a guessed/stale one. The lobby
# refreshes every five seconds; SQL remains the authority for online/visibility.
_activities = {}  # session digest -> (SQL seen, lobby map, bounded label)
_ACTIVITY_MAX = 16384  # more than the directory's 200 nodes x 64 players


def remember_activity(token, seen, label, mapname=""):
    _activities.pop(token, None)
    if len(_activities) >= _ACTIVITY_MAX:
        _activities.pop(next(iter(_activities)))
    _activities[token] = (seen, mapname, label)


def digest(token):
    return hashlib.sha256(token.encode("ascii")).hexdigest()


def issue(db, pub, sid, node, now, old_token=""):
    """Called only after connect/confirm proof validation, never from a social POST."""
    token = secrets.token_hex(32)
    ack = 0
    if TOKEN.fullmatch(old_token):
        old = db.execute("SELECT ack,steamid FROM social_sessions WHERE token=? AND pub=? AND node=?",
                         (digest(old_token), pub, node)).fetchone()
        if old and old["steamid"] == sid:
            ack = old["ack"]
        db.execute("DELETE FROM social_sessions WHERE token=? AND pub=? AND node=?",
                   (digest(old_token), pub, node))
    # P1200 review 1: past every saved DM a lobby would not relay anyway, so the poll's walk
    # from `ack` is the last LOBBY_DM_TTL seconds, not the whole 30-day inbox.
    floor = db.execute("SELECT MAX(id) FROM social_messages WHERE recipient=? AND sent<?",
                       (sid, now - LOBBY_DM_TTL)).fetchone()[0]
    ack = max(ack, floor or 0)
    db.execute("DELETE FROM social_sessions WHERE issued<?", (now - SESSION_TTL,))
    # Per-CONNECTION capability, not UNIQUE(pub,node): copied installations can
    # legitimately prove the same key on two simultaneous connections.
    db.execute("INSERT INTO social_sessions(token,pub,steamid,node,issued,ack) VALUES(?,?,?,?,?,?)",
               (digest(token), pub, sid, node, now, ack))
    return {"social": token, "social_who": accounts.who_of(sid),
            "activity_binding": playstats.binding(db, pub, sid)}


def session(db, token, node, now):
    if not TOKEN.fullmatch(token):
        return None
    return db.execute(
        "SELECT s.* FROM social_sessions s JOIN keylinks k ON k.pub=s.pub"
        " AND k.steamid=s.steamid JOIN accounts a ON a.steamid=s.steamid"
        " WHERE s.token=? AND s.node=? AND s.issued>? AND a.banned_at=0",
        (digest(token), node, now - SESSION_TTL)).fetchone()


def pair(a, b):
    return tuple(sorted((a, b)))


def rel_of(row, me):
    # P788: accepted 0 is a one-way add -- 1 I added them, 2 they added me -- until
    # the other adds back (3, friends). P770 blocks: accepted -1 is the asker's
    # block, -2 both sides'. 4 blocked by me, 5 by them only.
    if row["accepted"] == -2:
        return 4
    if row["accepted"] < 0:
        return 4 if row["asker"] == me else 5
    return 3 if row["accepted"] else (1 if row["asker"] == me else 2)


def slots(db, who):
    # Another account's block of `who`, or add that `who` has not returned, was
    # not `who`'s choice, so it takes no slot.
    return db.execute("SELECT COUNT(*) FROM social_friends WHERE (lo=? OR hi=?)"
                      " AND NOT (accepted IN (-1,0) AND asker<>?)", (who, who, who)).fetchone()[0]


def relation(db, a, b):
    row = db.execute("SELECT asker,accepted FROM social_friends WHERE lo=? AND hi=?",
                     pair(a, b)).fetchone()
    return rel_of(row, a) if row else 0


def resolve(db, mark, owner=None):
    # Never guess an ambiguous truncated identifier or give a GUID namespace authority.
    if not MARK.fullmatch(mark):
        return None
    if owner is None:
        candidates = [r["steamid"] for r in db.execute("SELECT steamid FROM accounts WHERE banned_at=0")]
    else:
        # Removal addresses ONLY this account's graph, even after the other
        # account is banned/deleted. Hidden rows must not trap the quota forever.
        candidates = set()
        for r in db.execute("SELECT lo,hi FROM social_friends WHERE lo=? OR hi=?", (owner, owner)):
            candidates.add(r["hi"] if r["lo"] == owner else r["lo"])
    rows = [sid for sid in candidates if
            (accounts.who_of(sid) if len(mark) == 8 else hashlib.sha256(sid.encode("ascii")).hexdigest()[:12]) == mark]
    return rows[0] if len(rows) == 1 else None


def presence(db, sid, now, lobby_ttl):
    row = db.execute(
        "SELECT l.addr,l.name,l.map,s.token,s.seen FROM social_sessions s"
        " JOIN keylinks k ON k.pub=s.pub AND k.steamid=s.steamid"
        " JOIN accounts a ON a.steamid=s.steamid JOIN lobbies l ON l.node=s.node"
        " WHERE s.steamid=? AND s.seen>? AND s.issued>? AND a.banned_at=0"
        " AND l.last_seen>? ORDER BY s.seen DESC,s.node LIMIT 1",
        (sid, now - PRESENCE_TTL, now - SESSION_TTL, now - lobby_ttl)).fetchone()
    if not row:
        menu = db.execute(
            "SELECT 1 FROM social_menu_presence m JOIN keylinks k ON k.pub=m.pub"
            " JOIN accounts a ON a.steamid=k.steamid"
            " WHERE m.steamid=? AND k.steamid=m.steamid AND a.banned_at=0"
            " AND m.seen>? AND m.seen<=? LIMIT 1",
            (sid, now - MENU_PRESENCE_TTL, now)).fetchone()
        return {"online": 0, "menu_online": int(menu is not None), "addr": "", "server": "", "map": "", "activity": ""}
    sample = _activities.get(row["token"])
    activity = sample[2] if sample and sample[0] == row["seen"] and sample[1] == row["map"] else ""
    return {"online": 1, "menu_online": 0, "addr": row["addr"], "server": row["name"], "map": row["map"],
            "activity": activity}


ONLINE_INTERVAL = 300
ONLINE_WINDOW = 86400


def online_count(db, now, lobby_ttl):
    # Online Players without viewer filters or pagination. UNION folds installs
    # and overlapping menu/lobby leases before counting; no names or locations.
    return db.execute("""
        WITH live AS (
            SELECT s.steamid FROM social_sessions s JOIN lobbies l ON l.node=s.node
            JOIN keylinks k ON k.pub=s.pub AND k.steamid=s.steamid
            WHERE s.seen>? AND s.seen<=? AND s.issued>? AND s.issued<=?
              AND l.last_seen>? AND l.last_seen<=?
            UNION
            SELECT m.steamid FROM social_menu_presence m
            JOIN keylinks k ON k.pub=m.pub AND k.steamid=m.steamid
            WHERE m.seen>? AND m.seen<=?
        )
        SELECT COUNT(*) + (SELECT COALESCE(SUM(g.players), 0) FROM online_guests g
                           JOIN lobbies l ON g.node=l.node
                           WHERE g.seen>? AND g.seen<=? AND l.last_seen>? AND l.last_seen<=?)
        FROM live JOIN accounts USING(steamid) WHERE banned_at=0
    """, (now - PRESENCE_TTL, now, now - SESSION_TTL, now, now - lobby_ttl, now,
          now - MENU_PRESENCE_TTL, now, now - PRESENCE_TTL, now, now - lobby_ttl, now)).fetchone()[0]


def sample_online(db, lobby_ttl):
    # Both heartbeat writers hold BEGIN IMMEDIATE. Record the first observation
    # per interval across workers, never backfill downtime or sample on page views.
    # The clock is read under the lock: a request that waited for it would leave out
    # everyone seen since it began, a false dip to zero.
    now = int(time.time())
    try:
        start = now - now % ONLINE_INTERVAL
        if db.execute("SELECT 1 FROM online_samples WHERE at>=? AND at<? LIMIT 1",
                      (start, start + ONLINE_INTERVAL)).fetchone():
            return
        count = online_count(db, now, lobby_ttl)
        db.execute("INSERT INTO online_samples VALUES(?,?)", (now, count))
        db.execute("DELETE FROM online_samples WHERE at<=?", (now - ONLINE_WINDOW,))
    except sqlite3.Error:
        if not db.in_transaction:  # SQLite may already have rolled back the heartbeat.
            raise
        logging.getLogger("surfd").exception("online sample unavailable")


def online_players(db, sid, now, lobby_ttl, page):
    """Latest verified lobby or menu presence per linked account. P2296: each row's
    public mark (`who`, as Friends and the boards give it) and, in a public lobby, its
    join address -- the lobby list already shows; never a tournament's private game."""
    # Start at fresh presence, not all accounts/install history. A live lobby
    # wins over a menu heartbeat still expiring from this or another install.
    rows = db.execute("""
        WITH live AS (
            SELECT s.steamid,s.token,s.seen,l.map,l.addr,1 AS in_game,
                   EXISTS (SELECT 1 FROM tournament_reservations t WHERE t.node=l.node) AS private_game
            FROM social_sessions s JOIN lobbies l ON l.node=s.node
            JOIN keylinks k ON k.pub=s.pub AND k.steamid=s.steamid
            WHERE s.seen>? AND s.seen<=? AND s.issued>? AND l.last_seen>?
            UNION ALL
            SELECT m.steamid,m.pub,m.seen,'','',0,0 FROM social_menu_presence m
            JOIN keylinks k ON k.pub=m.pub AND k.steamid=m.steamid
            WHERE m.seen>? AND m.seen<=?
        ), ranked AS (
            SELECT *, ROW_NUMBER() OVER (
                PARTITION BY steamid ORDER BY in_game DESC,seen DESC,token) AS picked
            FROM live
        )
        SELECT r.steamid,r.token,r.seen,r.map,r.addr,r.in_game,r.private_game,a.name,
               COUNT(*) OVER () AS total
        FROM ranked r JOIN accounts a ON a.steamid=r.steamid
        WHERE r.picked=1 AND a.banned_at=0
          AND NOT EXISTS (SELECT 1 FROM social_friends f
              WHERE f.lo=min(?,r.steamid) AND f.hi=max(?,r.steamid) AND f.accepted<0)
        ORDER BY a.name COLLATE NOCASE,a.steamid LIMIT ? OFFSET ?
    """, (now - PRESENCE_TTL, now, now - SESSION_TTL, now - lobby_ttl,
          now - MENU_PRESENCE_TTL, now, sid, sid, ONLINE_PAGE, page * ONLINE_PAGE)).fetchall()
    if not rows and page:
        # Someone left and this page no longer exists. Return the first page.
        return online_players(db, sid, now, lobby_ttl, 0)
    players = []
    for row in rows:
        status, mapname, activity, addr = "Main menu", "", "", ""
        if row["in_game"]:
            status = "Playing"
            if not row["private_game"]:
                mapname = row["map"][:64]
                addr = (row["addr"] or "")[:64]
                sample = _activities.get(row["token"])
                if sample and sample[:2] == (row["seen"], row["map"]):
                    if sample[2] == "Spectating":
                        status = "Spectating"
                    else:
                        activity = sample[2]
        players.append(dict(name=accounts.game_name(row["name"]), status=status,
                            map=mapname, activity=activity, who=accounts.who_of(row["steamid"]),
                            addr=addr))
    total = rows[0]["total"] if rows else 0
    # visible=1: a 0.1.90 menu requires the field.
    return dict(ok=1, visible=1, players=players, page=page,
                pages=max(1, (total + ONLINE_PAGE - 1) // ONLINE_PAGE), total=total)


def friend_rows(db, sid, now, lobby_ttl):
    rows = []
    for r in db.execute("SELECT lo,hi,asker,accepted FROM social_friends WHERE lo=? OR hi=?",
                        (sid, sid)):
        other = r["hi"] if r["lo"] == sid else r["lo"]
        account = db.execute("SELECT name,banned_at FROM accounts WHERE steamid=?", (other,)).fetchone()
        available = account is not None and not account["banned_at"]
        rel = rel_of(r, sid)
        if rel == 5:
            continue                # being blocked is not shown
        if rel == 2 and not available:
            continue                # P788: a banned or deleted account's add is not offered
        # P788: presence is for friendships only -- an add I have not returned
        # must not let its author watch where I play.
        live = presence(db, other, now, lobby_ttl) if rel == 3 and available else {
            "online": 0, "menu_online": 0, "addr": "", "server": "", "map": "", "activity": ""}
        rows.append(dict(who=accounts.who_of(other), name=accounts.game_name(account["name"]) if available else "Unavailable account",
                         relation=rel, **live))
    # Incoming adds last ("at the bottom", Lex). They take no slot, so the list
    # is cut at the 128 rows a reader takes; only incoming adds are ever cut.
    group = {3: 0, 1: 0, 4: 1, 2: 2}
    rows.sort(key=lambda r: (group[r["relation"]], -r["online"], r["name"].casefold(), r["who"]))
    return rows[:MAX_FRIENDS]


def befriend(db, sid, other):
    """P788's add: one-way until the other account adds back. (ok, note|error, status)."""
    rel = relation(db, sid, other)
    lo, hi = pair(sid, other)
    if rel == 3:
        return 0, "You are already friends", 409
    if rel == 1:
        return 0, "You already added them", 409
    if rel == 4:
        return 0, "Unblock them first", 409
    if rel == 5:
        return 0, "Could not add that player", 409
    if slots(db, sid) >= MAX_FRIENDS:
        return 0, "Friends list is full", 409
    if rel == 2:
        db.execute("UPDATE social_friends SET accepted=1 WHERE lo=? AND hi=?", (lo, hi))
        return 1, "Friend added back", 200
    db.execute("INSERT INTO social_friends(lo,hi,asker,accepted) VALUES(?,?,?,0)", (lo, hi, sid))
    return 1, "Friend added", 200


def level_cut(counts, excess, first=(), oldest=None):
    """{key: rows to drop} removing `excess`: keys in `first` emptied first, then the largest
    counts cut to one level (within one row), so no key is emptied while another keeps more.
    Equal counts lose by age, the key with the oldest row (`oldest`: key -> min id) first: by
    key, a new room line from a low steamid was deleted as it was posted (review 1)."""
    cut, live = {}, []
    for key, count in counts.items():
        if key in first:
            cut[key] = max(0, min(count, excess - sum(cut.values())))
        else:
            live.append((count, (oldest or {}).get(key, 0), key))    # equal counts: newest first
    excess -= sum(cut.values())
    live.sort(reverse=True)
    total = 0
    for k in range(1, len(live) + 1):
        total += live[k - 1][0]
        floor = live[k][0] if k < len(live) else 0
        if excess > 0 and total - k * floor >= excess:
            level = (total - excess) // k
            spare = total - excess - level * k
            for i, (count, _, key) in enumerate(live[:k]):
                cut[key] = count - level - (1 if i < spare else 0)    # larger, then newer, keep the spare
            break
    return {key: k for key, k in cut.items() if k > 0}


def fair_pick(rows, key, total, cap=None):
    """Up to `total` rows (newest first in each group), dealt round-robin across groups so every
    sender or conversation is shown before any shows more (P1206). Newest first."""
    groups, order = {}, []
    for row in rows:
        k = key(row)
        if k not in groups:
            groups[k] = []
            order.append(k)
        groups[k].append(row)
    picked, depth = [], 0
    while len(picked) < total:
        took = False
        for k in order:
            if depth < len(groups[k]) and (cap is None or depth < cap) and len(picked) < total:
                picked.append(groups[k][depth])
                took = True
        if not took:
            break
        depth += 1
    picked.sort(key=lambda r: -r["id"])
    return picked


def read_marks(db, sid):
    """{friend steamid: newest id read} for `sid`."""
    lo = READ + sid + ":"
    return {r["recipient"][len(lo):]: int(r["body"]) for r in db.execute(
        "SELECT recipient, body FROM social_messages WHERE recipient>? AND recipient<?",
        (lo, READ + sid + ";")) if r["body"].isdigit()}


def set_read(db, sid, other, upto, now):
    """Raise sid's read mark on `other` to `upto`, capped at the newest line `other` sent sid."""
    newest = db.execute("SELECT MAX(id) FROM social_messages WHERE recipient=? AND sender=?",
                        (sid, other)).fetchone()[0] or 0
    upto = min(int(upto), newest)
    if upto <= read_marks(db, sid).get(other, 0):
        return
    key = READ + sid + ":" + other
    db.execute("DELETE FROM social_messages WHERE recipient=?", (key,))
    db.execute("INSERT INTO social_messages(sender,recipient,body,sent) VALUES(?,?,?,?)", (sid, key, str(upto), now))


def chat_snapshot(db, sid, now, lobby_ttl, hist=False):
    """Bounded saved text only; neither Steam IDs nor other people's inboxes."""
    room_max, dm_max = (HIST_ROOM, HIST_DM) if hist else (SNAP_ROOM, SNAP_DM)
    room, messages = [], []
    seen, lines = {}, []
    for row in db.execute("SELECT m.*,a.name FROM social_messages m JOIN accounts a ON a.steamid=m.sender"
                          " WHERE a.banned_at=0 AND m.sent>=? AND m.recipient=?"
                          " ORDER BY m.id DESC LIMIT ?", (now - MESSAGE_TTL, CHAT_ROOM, ROOM_KEEP)):
        if row["sender"] not in seen:
            seen[row["sender"]] = relation(db, sid, row["sender"]) not in (4, 5)
        if seen[row["sender"]]:
            lines.append(row)
    for row in fair_pick(lines, lambda r: r["sender"], room_max):
        room.append(dict(id=str(row["id"]), who=accounts.who_of(row["sender"]),
                         name=accounts.game_name(row["name"]), text=row["body"], sent=row["sent"]))
    # Received through the (recipient,id) index; sent by a newest-first scan, which the
    # MESSAGES_MAX table makes cheap (through each friend's inbox index it cost ~10x, review 2).
    pick = "SELECT m.*,a.name FROM social_messages m JOIN accounts a ON a.steamid=m.sender WHERE a.banned_at=0 AND m.sent>=?"
    rows = list(db.execute(pick + " AND m.recipient=? ORDER BY m.id DESC LIMIT 1024", (now - MESSAGE_TTL, sid)))
    rows += db.execute(pick + " AND m.sender=? AND substr(m.recipient,1,1)<>'@' ORDER BY m.id DESC LIMIT 1024",
                       (now - MESSAGE_TTL, sid)).fetchall()
    rows.sort(key=lambda r: -r["id"])
    other = lambda r: r["sender"] if r["recipient"] == sid else r["recipient"]
    friendly = {}
    for row in rows:
        if other(row) not in friendly:
            friendly[other(row)] = relation(db, sid, other(row)) == 3
    marks = read_marks(db, sid)
    for row in reversed(fair_pick([r for r in rows if friendly[other(r)]], other, dm_max,
                                  HIST_PEER if hist else SNAP_PEER)):
        item = dict(id=str(row["id"]), who=accounts.who_of(row["sender"]),
                    name=accounts.game_name(row["name"]), text=row["body"], sent=row["sent"],
                    peer=accounts.who_of(other(row)))
        if row["recipient"] == sid and row["id"] > marks.get(row["sender"], 0):
            item["new"] = 1
        messages.append(item)
    messages.reverse()
    # `keep`: how long lines are saved, which the P1200 menu words its note from.
    # `reads`: this server keeps read marks per account (P1206) and flags unread lines `new`.
    out = dict(ok=1, me=accounts.who_of(sid), keep=MESSAGE_TTL, reads=1, room=list(reversed(room)),
               messages=list(reversed(messages)),
               friends=[r for r in friend_rows(db, sid, now, lobby_ttl) if r["relation"] == 3])
    # The menu refuses a body over 131072 (m_chat.qc MC_Reply): the oldest lines give way.
    while len(json.dumps(out, separators=(",", ":"), ensure_ascii=False).encode("utf-8")) > SNAP_BYTES:
        longer = out["messages"] if len(out["messages"]) >= len(out["room"]) else out["room"]
        if not longer:
            break
        longer.pop(0)
    return out


def keep_dms(db, sender, recipient):
    """P1200: a sender's oldest DMs to one friend go past DM_KEEP."""
    db.execute("DELETE FROM social_messages WHERE sender=? AND recipient=? AND id NOT IN"
               " (SELECT id FROM social_messages WHERE sender=? AND recipient=? ORDER BY id DESC LIMIT ?)",
               (sender, recipient, sender, recipient, DM_KEEP))


def keep_room(db, sid):
    """Past ROOM_KEEP the senders holding the most lines lose their oldest (level_cut), so a few
    spam accounts push out only each other, never someone with fewer lines (P1206)."""
    rows = db.execute("SELECT m.id, m.sender, a.banned_at FROM social_messages m LEFT JOIN accounts a"
                      " ON a.steamid=m.sender WHERE m.recipient=? ORDER BY m.id", (CHAT_ROOM,)).fetchall()
    if len(rows) <= ROOM_KEEP:
        return
    counts, gone, oldest = {}, set(), {}
    for r in rows:
        counts[r[1]] = counts.get(r[1], 0) + 1
        oldest.setdefault(r[1], r[0])
        if r[2] is None or r[2]:
            gone.add(r[1])
    need = level_cut(counts, len(rows) - ROOM_KEEP, gone, oldest)
    doomed = []
    for r in rows:
        if need.get(r[1]):
            doomed.append(r[0])
            need[r[1]] -= 1
    db.execute("DELETE FROM social_messages WHERE id IN (%s)" % ",".join("?" * len(doomed)), doomed)


_purged = {"at": 0}


def purge(db, now):
    """Expiry needs a full scan (no index on `sent`); a 30-day TTL needs it only every PURGE_EVERY s."""
    if 0 <= now - _purged["at"] < PURGE_EVERY:
        return
    _purged["at"] = now
    db.execute("DELETE FROM social_messages WHERE sent<?", (now - MESSAGE_TTL,))


def make_room(db):
    """At MESSAGES_MAX, oldest lines go: banned or deleted senders' first, then the heaviest
    senders' down to one level, so nobody is emptied while others keep more (review 2).
    Refusing instead let a group of accounts block every chat path for 30 days (review 1)."""
    n = db.execute("SELECT COUNT(*) FROM social_messages").fetchone()[0]
    if n < MESSAGES_MAX:
        return
    excess = n - MESSAGES_MAX + 100
    counts, gone, oldest = {}, set(), {}
    for sender, count, first, banned in db.execute(
            "SELECT m.sender, COUNT(*), MIN(m.id), a.banned_at FROM social_messages m"
            " LEFT JOIN accounts a ON a.steamid=m.sender GROUP BY m.sender").fetchall():
        counts[sender] = count
        oldest[sender] = first
        if banned is None or banned:
            gone.add(sender)
    cut = level_cut(counts, excess, gone, oldest)
    # One oldest-first scan picks every id; a DELETE per sender scanned once each (244 ms with
    # 100 tied senders at 20,000 rows, review 3).
    need = {sender: k for sender, k in cut.items() if k > 0}
    doomed = []
    scan = db.execute("SELECT id, sender FROM social_messages ORDER BY id")
    for rid, sender in scan:
        if need.get(sender):
            doomed.append(rid)
            need[sender] -= 1
            if not need[sender]:
                del need[sender]
                if not need:
                    break
    scan.close()
    for i in range(0, len(doomed), 500):
        chunk = doomed[i:i + 500]
        db.execute("DELETE FROM social_messages WHERE id IN (%s)" % ",".join("?" * len(chunk)), chunk)


# P996: a board line in the public room -- a world record or personal best, said
# from the player's account (surfd's submit_run).  A typed message may not start so.
ANNOUNCE = "* "
ANNOUNCE_GAP = 120                  # one personal-best line per player per two minutes (the old room lifetime)


def announce(db, sid, body, now, always=False):
    """Post `body` as sid's board line; `always` (a world record) skips the per-player
    gap except for the same record line on the same board -- a record improved on
    again inside it.  Never raises: the run it reports is already answered.  -> posted."""
    try:
        with db:
            db.execute("BEGIN IMMEDIATE")
            recent = [r[0] for r in db.execute(
                "SELECT body FROM social_messages WHERE sender=? AND recipient=? AND sent>=?"
                " AND substr(body,1,2)=?", (sid, CHAT_ROOM, now - ANNOUNCE_GAP, ANNOUNCE))]
            what = (ANNOUNCE + body).split(" -- ")[0]
            if recent and not always:
                return False
            if any(r.split(" -- ")[0] == what for r in recent):
                return False
            purge(db, now)
            make_room(db)
            db.execute("INSERT INTO social_messages(sender,recipient,body,sent) VALUES(?,?,?,?)",
                       (sid, CHAT_ROOM, ANNOUNCE + body[:300], now))
            keep_room(db, sid)
        return True
    except sqlite3.Error:
        return False


def room_since(db, sid, rack, node, now):
    """P1010: the public room's lines after `rack` for a player in lobby `node`, and the
    new cursor (the lobby keeps it; nothing is stored).  -1 is a new connection: it
    joins at the newest id, no backlog.  Own lines are echoed by the game, a board
    line from someone in this lobby was already said there (Patch 371)."""
    if rack < 0:
        seq = db.execute("SELECT seq FROM sqlite_sequence WHERE name='social_messages'").fetchone()
        return [], str(seq[0] if seq else 0)
    room = []
    for m in db.execute("SELECT m.id,m.sender,m.body,a.name FROM social_messages m JOIN accounts a"
                        " ON a.steamid=m.sender WHERE m.recipient=? AND m.id>? AND a.banned_at=0"
                        " ORDER BY m.id LIMIT 6", (CHAT_ROOM, rack)):
        rack = m["id"]
        if m["sender"] == sid or relation(db, sid, m["sender"]) in (4, 5):
            continue
        if m["body"].startswith(ANNOUNCE) and db.execute(
                "SELECT 1 FROM social_sessions WHERE steamid=? AND node=? AND seen>?",
                (m["sender"], node, now - PRESENCE_TTL)).fetchone():
            continue
        room.append(dict(id=str(m["id"]), who=accounts.who_of(m["sender"]),
                         name=accounts.game_name(m["name"]), text=m["body"]))
    return room, str(rack)


def menu_message(db, sid, nonce, expires, target, text, now, lobby_ttl):
    """Called under BEGIN IMMEDIATE: consume and insert atomically across workers."""
    peer, _, body_sha = target.partition(":")
    if not hmac.compare_digest(hashlib.sha256(text.encode("utf-8")).hexdigest(), body_sha):
        return {"ok": 0, "error": "Message changed; send again"}, 400
    text = text.strip()
    if not text or len(text) > 160 or len(text.encode("utf-8")) > 320 or any(
            ord(c) < 32 or ord(c) == 127 for c in text):
        return {"ok": 0, "error": "Use 1-160 characters on one line"}, 400
    if text.startswith(ANNOUNCE):
        return {"ok": 0, "error": "Lines starting with '* ' are the board's"}, 400
    other = CHAT_ROOM if peer == "-" else resolve(db, peer)
    if other != CHAT_ROOM:
        if not other or other == sid or relation(db, sid, other) != 3:
            return {"ok": 0, "error": "Add each other as friends first"}, 403
    db.execute("DELETE FROM social_menu_messages WHERE until<?", (now,))
    proof = digest(sid + "\n" + nonce)
    if db.execute("SELECT 1 FROM social_menu_messages WHERE proof=?", (proof,)).fetchone():
        return {"ok": 0, "error": "Message already sent"}, 409
    purge(db, now)
    make_room(db)
    serial = db.execute("SELECT seq FROM sqlite_sequence WHERE name='social_messages'").fetchone()
    if serial and serial[0] >= 2147483647:
        return {"ok": 0, "error": "Chat is busy"}, 429
    db.execute("INSERT INTO social_menu_messages(proof,until) VALUES(?,?)", (proof, int(expires)))
    row = db.execute("INSERT INTO social_messages(sender,recipient,body,sent) VALUES(?,?,?,?)",
                     (sid, other, text, now))
    if other == CHAT_ROOM:
        keep_room(db, sid)
    else:
        keep_dms(db, sid, other)
    return {"ok": 1, "id": str(row.lastrowid), "note": "Message sent"}, 200


def register(app, d):
    # The same verifier as account proofs, not a new Ed25519 implementation.
    try:
        tools = d.setting("SURFD_TOOLS") or str(Path(d.setting("SURFD_GAME") or "/srv/nvme/ftesurf-server/game") / "tools")
        spec = importlib.util.spec_from_file_location("social_ed25519", Path(tools) / "ed25519.py")
        ed = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(ed)
    except (OSError, ImportError, AttributeError):
        ed = None

    def reply(payload, status=200):
        # FTE's URI builtin does not retain bodies on HTTP errors. A keyed game
        # action therefore carries its status INSIDE the reply, like /api/account;
        # public/unkeyed callers and ordinary HTTP tests keep normal status codes.
        key = request.form.get("key", "")
        if request.path in ("/api/social/action", "/api/social/viewmodel") and request.form.get("game") == "1":
            if d.secret() and hmac.compare_digest(key, d.secret()):
                payload = dict(payload, status=status)
                status = 200
        if request.path.startswith("/api/social/menu"):
            # URI callbacks discard non-2xx bodies. Keep refusal details without
            # granting authority: ok=0/status still denote a failed request.
            payload = dict(payload, status=status)
            status = 200
        response = Response(d.game_json(dict(v=1, **payload)), status=status, mimetype="application/json")
        response.headers["Cache-Control"] = "no-store"
        return response

    def auth():
        now = int(d.clock())
        key = request.form.get("key", "")
        if not d.secret() or not hmac.compare_digest(key, d.secret()):
            return now, "", reply({"ok": 0, "error": "forbidden"}, 403)
        node = d.clean_text(request.form.get("node"))
        if not node or len(node) > 128:
            return now, "", reply({"ok": 0, "error": "bad node"}, 400)
        if not d.rate_ok(request.remote_addr or "?", now, 4000, "social-lobby"):
            return now, node, reply({"ok": 0, "error": "rate limited"}, 429)
        return now, node, None

    def sharing_link(pub, sid, linked_at):
        # A 0.1.90 menu refuses a list without this 64-hex field.
        fields = ["online-sharing-link-v1", pub, sid, linked_at]
        msg = json.dumps(fields, separators=(",", ":"))
        return hmac.new(d.secret().encode("utf-8"), msg.encode("utf-8"), hashlib.sha256).hexdigest()

    def menu_ticket(nonce, op, who, expires, peer, scope, link):
        secret = d.secret()
        if not secret:
            return ""
        fields = ["friends-menu-v1", nonce, op, who, expires, peer]
        # The signed nonce comes from this challenge. Its ticket binds the
        # scope to that nonce: an old list proof cannot be used to opt in.
        if scope:
            fields.extend((scope, link))
        msg = json.dumps(fields, separators=(",", ":"))
        return hmac.new(secret.encode("utf-8"), msg.encode("utf-8"), hashlib.sha256).hexdigest()

    @app.get("/api/social/menu/challenge")
    def menu_challenge():
        now = int(d.clock())
        peer = d.rate_key()
        op, who = request.args.get("op", ""), request.args.get("who", "")
        scope = request.args.get("scope", "")
        link = request.args.get("link", "")
        budget = "social-menu-online-challenge" if scope else (
            "social-menu-presence-challenge" if op == "presence" else "social-menu-challenge")
        if not d.rate_ok(peer, now, 30, budget):
            return reply({"ok": 0, "error": "Friends: try again shortly"}, 429)
        if not menu_target(op, who) or (scope and (op != "list" or scope not in ONLINE_SCOPES)):
            return reply({"ok": 0, "error": "Bad Friends action"}, 400)
        if scope in ONLINE_WRITES:
            return reply({"ok": 0, "error": ONLINE_EVERYONE})
        if link:
            return reply({"ok": 0, "error": "Bad Friends action"}, 400)
        if op == "storyedit" and not (getattr(d, "story_editor_on", None) and d.story_editor_on()):
            return reply({"ok": 0, "error": "Story editing is not enabled"}, 403)
        nonce, expires = secrets.token_hex(16), str(now + MENU_TTL)
        ticket = menu_ticket(nonce, op, who, expires, peer, scope, link)
        if not ed or not ticket:
            return reply({"ok": 0, "error": "Friends unavailable"}, 503)
        result = dict(ok=1, nonce=nonce, expires=expires, ticket=ticket)
        if scope:
            result["scope"] = scope
        return reply(result)

    @app.post("/api/social/menu")
    def menu_read():
        now = int(d.clock())
        peer = d.rate_key()
        f = request.form
        op, who = f.get("op", ""), f.get("who", "")
        scope = f.get("scope", "")
        link = f.get("link", "")
        budget = "social-menu-online-read" if scope else (
            "social-menu-presence-read" if op == "presence" else "social-menu-read")
        if not d.rate_ok(peer, now, 30, budget):
            return reply({"ok": 0, "error": "Friends: try again shortly"}, 429)
        nonce, expires, ticket = f.get("nonce", ""), f.get("expires", ""), f.get("ticket", "")
        pub, sig = f.get("pub", ""), f.get("sig", "")
        if scope and (op != "list" or scope not in ONLINE_SCOPES):
            return reply({"ok": 0, "error": "Bad Online Players request"}, 400)
        if scope in ONLINE_WRITES:
            return reply({"ok": 0, "error": ONLINE_EVERYONE})
        if link:
            return reply({"ok": 0, "error": "Bad Online Players request"}, 400)
        if not (menu_target(op, who) and MENU_NONCE.fullmatch(nonce) and
                MENU_EXP.fullmatch(expires) and TOKEN.fullmatch(ticket) and
                TOKEN.fullmatch(pub) and MENU_SIG.fullmatch(sig)):
            return reply({"ok": 0, "error": "Bad Friends proof"}, 400)
        expected = menu_ticket(nonce, op, who, expires, peer, scope, link)
        if not expected or not now <= int(expires) <= now + MENU_TTL or not hmac.compare_digest(ticket, expected):
            return reply({"ok": 0, "error": "Friends request expired; try again"}, 403)
        if not ed:
            return reply({"ok": 0, "error": "Friends unavailable"}, 503)
        if not d.rate_ok("all", now, 240, "social-menu-verify"):
            return reply({"ok": 0, "error": "Friends busy; try again shortly"}, 503)
        msg = (MENU_STATEMENT % (nonce, op, who)).encode("ascii")
        if not ed.verify(bytes.fromhex(pub), msg, bytes.fromhex(sig)):
            return reply({"ok": 0, "error": "Friends identity could not be verified"}, 403)
        if op == "storyedit":
            if not (getattr(d, "story_editor_on", None) and d.story_editor_on()):
                return reply({"ok": 0, "error": "Story editing is not enabled"}, 403)
            raw = f.get("payload", "").encode("utf-8")
            if len(raw) > story_editor.PAYLOAD_MAX or hashlib.sha256(raw).hexdigest() != who:
                return reply({"ok": 0, "error": "Story edit does not match the signed request"}, 400)
            try:
                payload = json.loads(raw)
                if not isinstance(payload, dict):
                    raise ValueError()
            except (ValueError, RecursionError):
                return reply({"ok": 0, "error": "Invalid Story edit"}, 400)
            write = payload.get("action") not in ("read", "preset")
            try:
                db = d.get_db()
                with db:
                    db.execute("BEGIN IMMEDIATE" if write else "BEGIN")
                    if not story_editor.allowed(db, pub):
                        return reply({"ok": 0, "error": "A linked Developer account is required"}, 403)
                    if write:
                        db.execute("DELETE FROM social_menu_messages WHERE until<?", (now,))
                        proof = digest("storyedit:" + nonce + pub)
                        used = db.execute("INSERT OR IGNORE INTO social_menu_messages(proof,until) VALUES(?,?)",
                                          (proof, int(expires)))
                        if not used.rowcount:
                            return reply({"ok": 0, "error": "That Story edit has already been submitted"}, 409)
                    result = d.story_edit(payload)
                return reply(result)
            except story_editor.Rejected as exc:
                return reply({"ok": 0, "error": str(exc)}, exc.status)
            except (sqlite3.Error, OSError):
                return reply({"ok": 0, "error": "Story catalogue unavailable; reload before retrying"}, 503)
        if not scope and op == "list" and f.get("story") == "1" and getattr(d, "story_who", None):
            # P854: the Story screen asks who this key plays as, on the same
            # read-only proof; an unlinked install answers too.
            try:
                db = d.get_db()
                can_edit = bool(getattr(d, "story_editor_on", None) and d.story_editor_on()
                                and story_editor.allowed(db, pub))
                result = {"ok": 1, "who": d.story_who(db, pub)}
                if can_edit:
                    result["story_edit"] = 1
                return reply(result)
            except sqlite3.Error:
                return reply({"ok": 0, "error": "Story unavailable"}, 503)
        try:
            db = d.get_db()
            # A menu heartbeat is not a lobby session/capability or join target.
            with db:
                mark = f.get("read", "") if op == "chat" else ""
                if not READ_FORM.fullmatch(mark):
                    mark = ""               # malformed: read only, no write lock (review 1)
                db.execute("BEGIN IMMEDIATE" if op in ("presence", "message", "add") or mark else "BEGIN")
                account = db.execute("SELECT k.steamid,k.linked_at FROM keylinks k JOIN accounts a USING(steamid)"
                                     " WHERE k.pub=? AND a.banned_at=0", (pub,)).fetchone()
                if not account:
                    error = "Link Steam to see Online Players. Start in the Friends tab." if scope else "Link Steam on a lobby once to use Friends here"
                    return reply({"ok": 0, "error": error}, 403)
                sid = account["steamid"]
                budget = "social-menu-online-account" if scope else (
                    "social-menu-presence-account" if op == "presence" else "social-menu-account")
                if not d.rate_ok(sid, now, 20, budget):
                    return reply({"ok": 0, "error": "Friends: try again shortly"}, 429)
                if scope:
                    page = f.get("page", "0")
                    if not re.fullmatch(r"[0-9]{1,6}", page):
                        page = "0"
                    result = online_players(db, sid, now, d.lobby_ttl, int(page))
                    result["sharing_link"] = sharing_link(pub, sid, account["linked_at"])
                    return reply(result)
                if op == "presence":
                    # SQL-backed across workers; an old/same challenge cannot renew.
                    db.execute("DELETE FROM social_menu_presence WHERE seen<=?", (now - MENU_PRESENCE_TTL,))
                    db.execute(
                        "INSERT INTO social_menu_presence(pub,steamid,seen,challenge_until) VALUES(?,?,?,?)"
                        " ON CONFLICT(pub) DO UPDATE SET steamid=excluded.steamid,seen=excluded.seen,"
                        " challenge_until=excluded.challenge_until"
                        " WHERE excluded.challenge_until>social_menu_presence.challenge_until",
                        (pub, sid, now, int(expires)))
                    sample_online(db, d.lobby_ttl)
                    # P2287: signing in at the main menu earns the season's Santa hat.
                    # A failed grant rolls back alone; presence still answers.
                    db.execute("SAVEPOINT menu_christmas")
                    try:
                        granted = inventory.grant_christmas_presence(db, sid, now, d.setting)
                    except (ValueError, sqlite3.Error):
                        db.execute("ROLLBACK TO menu_christmas")
                        granted = False
                    db.execute("RELEASE menu_christmas")
                    gifts = [3] if granted else []
                    gifts.extend(inventory.grant_progress(db, sid, d.story_reward_ladder(now)))
                    # Older menus accept unknown IDs as seen. Do not spend their
                    # notification; the next capable profile/lobby will show it.
                    if request.form.get('inventory_version') != '5':
                        gifts = [item for item in gifts if item not in inventory.PROPS]
                    elif request.form.get('gear') != '1':      # P2485: menus before it
                        gifts = [item for item in gifts if item not in (inventory.BAT, inventory.LANCE, inventory.ROCKET)]
                    elif request.form.get('rl') != '1':
                        gifts = [item for item in gifts if item != inventory.ROCKET]
                    return reply({"ok": 1, "granted": gifts} if gifts else {"ok": 1})
                if op == "list":
                    # Menus before P770 refuse a list holding relation 4.
                    rows = [r for r in friend_rows(db, sid, now, d.lobby_ttl) if r["relation"] <= 3]
                    return reply({"ok": 1, "friends": rows})
                if op == "chat":
                    # P1206: "<friend mark>:<id>", the newest line the menu showed in that thread.
                    if mark:
                        peer, _, upto = mark.partition(":")
                        other = resolve(db, peer, sid)      # among the reader's own (review 1)
                        if other and relation(db, sid, other) == 3:
                            set_read(db, sid, other, upto, now)
                    return reply(chat_snapshot(db, sid, now, d.lobby_ttl, f.get("hist") == "1"))
                if op == "message":
                    if not d.rate_ok(sid, now, 20, "social-action"):
                        return reply({"ok": 0, "error": "Slow down; try again shortly"}, 429)
                    body, status = menu_message(db, sid, nonce, expires, who,
                                                f.get("text", ""), now, d.lobby_ttl)
                    return reply(body, status)
                if op == "add":
                    # P2328: the menu profile's "Add friend" -- the lobby action's add (befriend). Refusals answer 200
                    # with ok 0 so the menu shows the reason ("You already added them") instead of "unavailable".
                    if not d.rate_ok(sid, now, 20, "social-action"):
                        return reply({"ok": 0, "error": "Slow down; try again shortly"})
                    other = resolve(db, who)
                    if not other or other == sid:
                        return reply({"ok": 0, "error": "That Steam account is unavailable"})
                    ok, note, _status = befriend(db, sid, other)
                    return reply({"ok": 1, "note": note} if ok else {"ok": 0, "error": note})
                other = resolve(db, who)
                if not other or relation(db, sid, other) != 3:
                    return reply({"ok": 0, "error": "Add them as a friend first"}, 403)
                live = presence(db, other, now, d.lobby_ttl)
                if not live["online"]:
                    why = "Your friend is at the main menu" if live["menu_online"] else "Your friend is offline"
                    return reply({"ok": 0, "error": why}, 409)
                return reply({"ok": 1, "addr": live["addr"], "map": live["map"]})
        except sqlite3.Error:
            return reply({"ok": 0, "error": "Friends unavailable"}, 503)

    @app.post("/api/social/poll")
    def poll():
        now, node, early = auth()
        if early is not None:
            return early
        try:
            roster = json.loads(request.form.get("roster", ""))
            if not isinstance(roster, list) or len(roster) > 64:
                raise ValueError()
            # Lobby_PlayerCount includes bots. Only the lobby knows how many
            # authenticated, unlinked humans are outside this exact snapshot.
            guests = request.form.get("guests", "0")
            if not re.fullmatch(r"[0-9]{1,2}", guests) or int(guests) + len(roster) > 64:
                raise ValueError()
            guests = int(guests)
            seen = set()
            for r in roster:
                if not isinstance(r, dict) or not TOKEN.fullmatch(r.get("token", "")):
                    raise ValueError()
                if r["token"] in seen:
                    raise ValueError()
                seen.add(r["token"])
                ack = r.get("ack", 0)
                if isinstance(ack, str):
                    if not re.fullmatch(r"[0-9]{1,10}", ack):
                        raise ValueError()
                    ack = int(ack)
                if type(ack) is not int or not 0 <= ack <= 2147483647:
                    raise ValueError()
                r["ack"] = ack
                if "rack" in r:             # P1010: the room cursor; a lobby without it gets no room
                    rack = r["rack"]
                    if isinstance(rack, str):
                        if not re.fullmatch(r"-1|[0-9]{1,10}", rack):
                            raise ValueError()
                        rack = int(rack)
                    if type(rack) is not int or not -1 <= rack <= 2147483647:
                        raise ValueError()
                    r["rack"] = rack
                activity = r.get("activity", "")
                if not isinstance(activity, str):
                    raise ValueError()
                if activity and not re.fullmatch(r"(?:Stage|Bonus) [1-9][0-9]{0,2}|Spectating", activity):
                    raise ValueError()
                if not isinstance(r.get("hash", ""), str) or len(r.get("hash", "")) > 64:
                    raise ValueError()
        except (ValueError, TypeError):
            return reply({"ok": 0, "error": "bad roster"}, 400)
        db = d.get_db()
        out = []
        updated = set()
        for token, sample in list(_activities.items()):
            if not now - PRESENCE_TTL < sample[0] <= now:
                _activities.pop(token, None)
        try:
            with db:
                db.execute("BEGIN IMMEDIATE")
                location = db.execute("SELECT map FROM lobbies WHERE node=?", (node,)).fetchone()
                mapname = location[0] if location else ""
                purge(db, now)
                db.execute("DELETE FROM social_sessions WHERE issued<?", (now - SESSION_TTL,))
                db.execute("DELETE FROM social_menu_presence WHERE seen<=?", (now - MENU_PRESENCE_TTL,))
                # Full-node snapshot. Retire both disconnected slots and old guest totals.
                db.execute("DELETE FROM online_guests WHERE node=? OR seen<=?", (node, now - PRESENCE_TTL))
                if guests and location:
                    db.execute("INSERT INTO online_guests VALUES (?,?,?)", (node, now, guests))
                db.execute("UPDATE social_sessions SET seen=0 WHERE node=?", (node,))
                for r in roster:
                    s = session(db, r["token"], node, now)
                    if s is not None:
                        db.execute("UPDATE social_sessions SET seen=?,ack=MAX(ack,?) WHERE token=?",
                                   (now, r.get("ack", 0), s["token"]))
                        remember_activity(s["token"], now, r.get("activity", ""), mapname)
                        updated.add(s["token"])
                ladder = d.story_reward_ladder(now) if updated else {}
                for r in roster:
                    s = session(db, r["token"], node, now)
                    if s is None:
                        out.append({"token": r["token"], "invalid": 1})
                        continue
                    sid = s["steamid"]
                    # P1304: this authenticated roster and (P2287) the signed menu
                    # heartbeat earn the event gift. Web/profile/inventory reads cannot.
                    inventory.grant_christmas_presence(db, sid, now, d.setting)
                    inventory.grant_progress(db, sid, ladder)
                    friends = friend_rows(db, sid, now, d.lobby_ttl)
                    body = json.dumps(friends, ensure_ascii=False, separators=(",", ":"))
                    revision = hashlib.sha256(body.encode("utf-8")).hexdigest()
                    messages = []
                    for m in db.execute(
                            "SELECT m.* FROM social_messages m JOIN accounts a ON a.steamid=m.sender"
                            " JOIN social_friends f ON ((f.lo=m.sender AND f.hi=m.recipient) OR"
                            " (f.hi=m.sender AND f.lo=m.recipient))"
                            " WHERE m.recipient=? AND m.id>? AND m.sent>=? AND a.banned_at=0 AND f.accepted=1"
                            " ORDER BY m.id LIMIT 2", (sid, s["ack"], now - LOBBY_DM_TTL)).fetchall():
                        if relation(db, sid, m["sender"]) != 3:
                            continue
                        sender = db.execute("SELECT name,banned_at FROM accounts WHERE steamid=?",
                                            (m["sender"],)).fetchone()
                        if sender and not sender["banned_at"]:
                            messages.append(dict(id=str(m["id"]), who=accounts.who_of(m["sender"]),
                                                 name=accounts.game_name(sender["name"]), text=m["body"]))
                            # P1206: shown in the game -- unless an older line from them is
                            # still unread (the relay skips lines over two minutes old, review 1).
                            prev = db.execute("SELECT MAX(id) FROM social_messages WHERE recipient=? AND sender=?"
                                              " AND id<?", (sid, m["sender"], m["id"])).fetchone()[0]
                            if prev is None or prev <= read_marks(db, sid).get(m["sender"], 0):
                                set_read(db, sid, m["sender"], m["id"], now)
                    row = dict(token=r["token"], hash=revision, messages=messages)
                    if r.get("inventory") == 1:
                        inventory.ensure(db, sid)
                        if r.get('inventory_version') in (4, '4', 5, '5'):
                            inventory.starter_cap(db, sid)
                        row["inventory"] = inventory.for_wire(inventory.snapshot(db, sid),
                                                              r.get("inventory_version"), request.form.get("gear") == "1",
                                                              request.form.get("rl") == "1")
                    if "rack" in r:
                        row["room"], row["rack"] = room_since(db, sid, r["rack"], node, now)
                    if r.get("hash", "") != revision:
                        row["friends"] = friends
                    out.append(row)
        except sqlite3.Error:
            # A rolled-back SQL poll cannot leave an acted activity sample.
            for token in updated:
                _activities.pop(token, None)
            return reply({"ok": 0, "error": "friends unavailable"}, 503)
        return reply({"ok": 1, "players": out})

    @app.post("/api/social/playstats")
    def play_statistics():
        now, node, early = auth()
        if early is not None:
            return early
        # The lobby's own record of the player's online answer (FS_TERMS_ONLINE, 8 since P923).
        consent = request.form.get('consent', '')
        if re.fullmatch(r'[0-9]{1,3}', consent) is None or int(consent) < 8:
            return reply({'ok': 0, 'error': 'Accept the online terms in the game'}, 403)
        try:
            stream = request.form.get('stream', '')
            seconds, attempts = playstats.parse(stream, request.form.get('seconds', ''),
                                                request.form.get('attempts', ''))
            mapname = d.clean_map(request.form.get('map', ''))
            if not mapname:
                raise ValueError('Bad statistics map')
            db = d.get_db()
            with db:
                db.execute('BEGIN IMMEDIATE')
                owner = session(db, request.form.get('token', ''), node, now)
                if owner is None:
                    return reply({'ok': 0, 'error': 'Link Steam on this lobby first'}, 403)
                capture = request.form.get('binding', '')
                if (re.fullmatch(r'[0-9a-f]{32}', capture) is None or
                        not hmac.compare_digest(capture, playstats.binding(
                            db, owner['pub'], owner['steamid']))):
                    raise ValueError('Activity belongs to an earlier account association')
                if not d.rate_ok(owner['steamid'], now, 240, 'play-statistics'):
                    return reply({'ok': 0, 'error': 'Statistics busy; retry later'}, 429)
                playstats.store(db, owner['steamid'], node, stream, mapname, seconds, attempts, now)
        except ValueError as error:
            return reply({'ok': 0, 'error': str(error)}, 400)
        except sqlite3.Error:
            return reply({'ok': 0, 'error': 'Statistics unavailable'}, 503)
        return reply({'ok': 1})

    @app.post("/api/social/viewmodel")
    def viewmodel_settings():
        now, node, early = auth()
        if early is not None:
            return early
        op = request.form.get("op", "")
        if op not in ("get", "set"):
            return reply({"viewmodel": 1, "ok": 0, "error": "Bad setup action"}, 400)
        token = request.form.get("token", "")
        db = d.get_db()
        try:
            with db:
                db.execute("BEGIN IMMEDIATE")
                owner = session(db, token, node, now)
                if owner is None:
                    return reply({"viewmodel": 1, "ok": 0, "error": "Link Steam on this lobby first"}, 403)
                if not d.rate_ok(owner["steamid"], now, 120, "viewmodel-settings"):
                    return reply({"viewmodel": 1, "ok": 0, "error": "Setup is busy; try shortly"}, 429)
                if op == "get":
                    value = viewmodel.load(db, owner["steamid"])
                else:
                    revision = request.form.get("revision", "")
                    if not re.fullmatch(r"[0-9]{1,10}", revision, re.ASCII):
                        raise ValueError("Invalid setup revision")
                    value = viewmodel.save(db, owner["steamid"], request.form.get("setup", ""),
                                           int(revision), now)
                    if value is None:
                        return reply({"viewmodel": 1, "ok": 0, "error": "Setup changed on another connection; reload before saving"}, 409)
        except ValueError as error:
            return reply({"viewmodel": 1, "ok": 0, "error": str(error)}, 400)
        except sqlite3.Error:
            return reply({"viewmodel": 1, "ok": 0, "error": "Account setup unavailable"}, 503)
        return reply(dict(viewmodel=1, ok=1, **value))

    @app.post("/api/social/inventory")
    def inventory_settings():
        now, node, early = auth()
        if early is not None:
            return early
        db = d.get_db()
        try:
            with db:
                db.execute("BEGIN IMMEDIATE")
                owner = session(db, request.form.get("token", ""), node, now)
                if owner is None:
                    return reply({"inventory": 1, "ok": 0, "error": "Link Steam on this lobby first"}, 403)
                if not d.rate_ok(owner["steamid"], now, 60, "inventory"):
                    return reply({"inventory": 1, "ok": 0, "error": "Inventory is busy; try shortly"}, 429)
                inventory.ensure(db, owner["steamid"])
                op = request.form.get("op", "")
                if op == "get":
                    value = inventory.snapshot(db, owner["steamid"])
                elif op == "equip":
                    fields = [request.form.get(k, "") for k in ("item", "on", "revision")]
                    if any(not re.fullmatch(r"[0-9]{1,8}", v, re.ASCII) for v in fields):
                        raise ValueError("Invalid inventory action")
                    if int(fields[0]) >= inventory.DUNCE and request.form.get('inventory_version') not in ('4', '5'):
                        raise ValueError('Update the lobby to equip this item')
                    value = inventory.equip(db, owner["steamid"], *map(int, fields))
                    if value is None:
                        return reply({"inventory": 1, "ok": 0, "error": "Inventory changed; reload and try again"}, 409)
                else:
                    raise ValueError("Unknown inventory action")
        except ValueError as error:
            return reply({"inventory": 1, "ok": 0, "error": str(error)}, 400)
        except sqlite3.Error:
            return reply({"inventory": 1, "ok": 0, "error": "Inventory unavailable"}, 503)
        return reply(dict(inventory=1, ok=1, **inventory.for_wire(
            value, request.form.get("inventory_version"), request.form.get("gear") == "1",
            request.form.get("rl") == "1")))

    @app.post("/api/social/action")
    def action():
        now, node, early = auth()
        if early is not None:
            return early
        db = d.get_db()
        token = request.form.get("token", "")
        op = request.form.get("op", "")
        if op not in ("add", "accept", "remove", "message", "join", "block", "unblock"):
            return reply({"ok": 0, "error": "bad action"}, 400)
        try:
            with db:
                db.execute("BEGIN IMMEDIATE")
                s = session(db, token, node, now)
                if s is None:
                    return reply({"ok": 0, "error": "Link Steam on this lobby first"}, 403)
                sid = s["steamid"]
                if not d.rate_ok(sid, now, 20, "social-action"):
                    return reply({"ok": 0, "error": "Slow down; try again shortly"}, 429)
                if op == "message" and request.form.get("who", "") == "-":
                    # P1010: a line to the main menu's public room from a lobby's chat.
                    text = request.form.get("text", "").strip()
                    if not text or len(text) > 160 or len(text.encode("utf-8")) > 320 or any(
                            ord(c) < 32 or ord(c) == 127 for c in text):
                        return reply({"ok": 0, "error": "Use 1-160 characters on one line"}, 400)
                    if text.startswith(ANNOUNCE):
                        return reply({"ok": 0, "error": "Lines starting with '* ' are the board's"}, 400)
                    if not d.rate_ok(sid, now, 12, "social-room"):
                        return reply({"ok": 0, "error": "Slow down; try again shortly"}, 429)
                    purge(db, now)
                    make_room(db)
                    serial = db.execute("SELECT seq FROM sqlite_sequence WHERE name='social_messages'").fetchone()
                    if serial and serial[0] >= 2147483647:
                        return reply({"ok": 0, "error": "Chat is busy"}, 429)
                    db.execute("INSERT INTO social_messages(sender,recipient,body,sent) VALUES(?,?,?,?)",
                               (sid, CHAT_ROOM, text, now))
                    keep_room(db, sid)
                    return reply({"ok": 1, "note": ""})      # the line is its own receipt
                other = resolve(db, request.form.get("who", ""), sid if op in ("remove", "unblock") else None)
                if not other or other == sid:
                    return reply({"ok": 0, "error": "That Steam account is unavailable"}, 400)
                rel = relation(db, sid, other)
                lo, hi = pair(sid, other)
                asked = op
                if op == "remove" and rel in (4, 5):
                    op = "unblock"          # only my own block is mine to lift
                if op == "add" or (op == "accept" and rel == 2):
                    ok, note, status = befriend(db, sid, other)
                    if not ok:
                        return reply({"ok": 0, "error": note}, status)
                elif op == "accept":
                    return reply({"ok": 0, "error": "They have not added you"}, 409)
                elif op == "remove":
                    db.execute("DELETE FROM social_friends WHERE lo=? AND hi=?", (lo, hi))
                    db.execute("DELETE FROM social_messages WHERE (sender=? AND recipient=?) OR"
                               " (sender=? AND recipient=?) OR recipient IN (?,?)",
                               (sid, other, other, sid, READ + sid + ":" + other, READ + other + ":" + sid))
                    note = "Friend / request removed"
                elif op == "block":
                    # Block is how an account refuses another: it ends a
                    # friendship or an add and refuses their adds and messages.
                    # Their block does not stand in for mine: they could lift it.
                    if rel == 5:
                        if slots(db, sid) >= MAX_FRIENDS:
                            return reply({"ok": 0, "error": "Friends list is full"}, 409)
                        db.execute("UPDATE social_friends SET accepted=-2 WHERE lo=? AND hi=?", (lo, hi))
                    elif rel in (1, 2, 3):
                        # Their add took none of my slots; my block of it takes one.
                        if rel == 2 and slots(db, sid) >= MAX_FRIENDS:
                            return reply({"ok": 0, "error": "Friends list is full"}, 409)
                        db.execute("UPDATE social_friends SET asker=?,accepted=-1 WHERE lo=? AND hi=?",
                                   (sid, lo, hi))
                    elif rel == 0:
                        if slots(db, sid) >= MAX_FRIENDS:
                            return reply({"ok": 0, "error": "Friends list is full"}, 409)
                        db.execute("INSERT INTO social_friends(lo,hi,asker,accepted) VALUES(?,?,?,-1)",
                                   (lo, hi, sid))
                    db.execute("DELETE FROM social_messages WHERE (sender=? AND recipient=?) OR"
                               " (sender=? AND recipient=?) OR recipient IN (?,?)",
                               (sid, other, other, sid, READ + sid + ":" + other, READ + other + ":" + sid))
                    note = "Blocked: they cannot add or message you"
                elif op == "unblock":
                    if rel == 5 and asked == "remove":
                        note = "Friend / request removed"
                    elif rel != 4:
                        return reply({"ok": 0, "error": "Not blocked"}, 409)
                    else:
                        both = db.execute("SELECT accepted FROM social_friends WHERE lo=? AND hi=?",
                                          (lo, hi)).fetchone()["accepted"] == -2
                        if both:            # theirs stays
                            db.execute("UPDATE social_friends SET asker=?,accepted=-1 WHERE lo=? AND hi=?",
                                       (other, lo, hi))
                        else:
                            db.execute("DELETE FROM social_friends WHERE lo=? AND hi=?", (lo, hi))
                        note = "Unblocked"
                else:
                    if rel == 1:            # P788: a join or message waits for theirs
                        return reply({"ok": 0, "error": "They have not added you back yet"}, 403)
                    if rel != 3:
                        return reply({"ok": 0, "error": "Add them as a friend first"}, 403)
                    if op == "join":
                        live = presence(db, other, now, d.lobby_ttl)
                        if not live["online"]:
                            return reply({"ok": 0, "error": "Your friend is offline"}, 409)
                        return reply({"ok": 1, "addr": live["addr"], "note": "Joining friend"})
                    text = request.form.get("text", "").strip()
                    if not text or len(text) > 160 or len(text.encode("utf-8")) > 320 or any(
                            ord(c) < 32 or ord(c) == 127 for c in text):
                        return reply({"ok": 0, "error": "Use 1-160 characters on one line"}, 400)
                    purge(db, now)
                    make_room(db)
                    serial = db.execute("SELECT seq FROM sqlite_sequence WHERE name='social_messages'").fetchone()
                    if serial and serial[0] >= 2147483647:
                        return reply({"ok": 0, "error": "Private chat is busy"}, 429)
                    db.execute("INSERT INTO social_messages(sender,recipient,body,sent) VALUES(?,?,?,?)",
                               (sid, other, text, now))
                    keep_dms(db, sid, other)
                    note = "Private message sent"
        except sqlite3.Error:
            return reply({"ok": 0, "error": "Friends unavailable"}, 503)
        return reply({"ok": 1, "note": note})
