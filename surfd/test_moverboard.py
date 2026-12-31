"""P3045: old and new ahop times never share a board (moverboard.py), through the real routes.

What must not break: which board a run is filed on follows the number it was made with (its recording's word above the
lobby's), nothing moves before the first new run a lobby posts, everything old moves with it, a set-aside time stays
readable and comes back exactly.  And only ahop is split: Surf, bhop, Trick, HL2 and every kind of play with number 30
keep one board for old and new times.  Run: python3 test_moverboard.py
"""
import atexit
import hashlib
import importlib
import os
import shutil
import sqlite3
import sys
import tempfile

os.environ.setdefault("SURFD_RANKED_LINKED", "0")
FAILED, HOMES = [], []
atexit.register(lambda: [shutil.rmtree(h, ignore_errors=True) for h in HOMES])
TF_TAS = 4194304


def check(name, got, want):
    ok = got == want
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else ": got %r, want %r" % (got, want)))
    if not ok:
        FAILED.append(name)


def fresh():
    home = tempfile.mkdtemp(prefix="surfd-moverboard-")
    HOMES.append(home)
    with open(os.path.join(home, "surfd.env"), "w") as fh:
        fh.write("SURFD_KEY=testkey\n")
    meta = os.path.join(home, "mapmeta.txt")
    with open(meta, "w") as fh:
        fh.write("meta momentum_example 1 1 0 0 - - - 9\n")
    os.environ.update(SURFD_HOME=home, SURFD_DB=os.path.join(home, "t.db"), SURFD_ENV=os.path.join(home, "surfd.env"),
                      SURFD_RUNS=os.path.join(home, "runs"), SURFD_MAPMETA=meta)
    os.makedirs(os.environ["SURFD_RUNS"])
    sys.modules.pop("surfd", None)
    return importlib.import_module("surfd")


def rec(m, mapname, player, ticks, mover, slopes, stage=0):
    leaf = "%07d_%s_run.rec" % (ticks, hashlib.sha256(player.encode()).hexdigest()[:8])
    d = os.path.join(m.RUNS_DIR, mapname, "main")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, leaf), "w", newline="\n") as fh:
        fh.write("FTESURF-REC 14\nmap %s\ntrack 0\nleg 0\nowner %s\nrunid r%s%d\ntickrate 0.01\nclock counted\nflags 0\n"
                 "pmpin pmsrcver=%d physmode=1 fixslopes=%d gravity=600\nbegin\nend %d 0 0 0 0 0 0 0 0 0 1\n"
                 % (mapname, player, player, ticks, mover, slopes, ticks))
    return leaf


def post(m, mapname, player, ticks, mover=None, slopes=3, made=None, leg=0, file=True, flags=0, **kw):
    """One finish.  mover: what the lobby says (None: a lobby from before P3045); made: what the recording says."""
    form = dict(key="testkey", map=mapname, track="0", leg=str(leg), player=player, name=player, ticks=str(ticks),
                tickrate="100", flags=str(flags), node="p27510", runid="r%s%d" % (player, ticks), tier="ranked")
    if mover is not None:
        form["mover"] = str(mover)
        if mover == 27:
            form["tier"] = "ahop-27"
    if file and not leg:
        form["rec"] = rec(m, mapname, player, ticks, made or mover or 23, slopes)
    form.update({k: str(v) for k, v in kw.items()})
    r = m.app.test_client().post("/api/run", data=form, environ_base={"REMOTE_ADDR": "127.0.0.1"})
    return r.get_json() if r.status_code == 200 else r.status_code


def page(m, mapname, **kw):
    r = m.app.test_client().get("/board/api/map", query_string=dict(map=mapname, **kw))
    return r.get_json() if r.status_code == 200 else r.status_code


def times(m, mapname, **kw):
    b = page(m, mapname, **kw)
    return b if isinstance(b, int) else [(r["name"], r["ms"]) for r in b["rows"]]


def q(m, sql, args=()):
    c = sqlite3.connect(m.DB_PATH)
    try:
        return [tuple(r) for r in c.execute(sql, args).fetchall()]
    finally:
        c.close()


def do(m, sql, args=()):
    c = sqlite3.connect(m.DB_PATH)
    with c:
        c.execute(sql, args)
    c.close()


m = fresh()
import moverboard                       # noqa: E402  (surfd's own copy)

# --- nothing moves before the first new run
for who, t in (("ann", 1000), ("bob", 1100)):
    check("an old ahop run by %s is ranked as ever" % who, post(m, "ahop_one", who, t)["tier"], "ranked")
post(m, "ahop_one", "ann", 400, leg=1)
post(m, "ahop_two", "ann", 2000)
post(m, "momentum_example", "ann", 3000)
post(m, "ahop_coast", "ann", 5000, mover=25, slopes=2)         # a bhop map by its zone file, whatever its name says
post(m, "ahop_coast", "bob", 5100, slopes=2)
post(m, "surf_x", "ann", 6000, mover=26, slopes=2)
post(m, "bhop_y", "ann", 7000, mover=25, slopes=2)
check("the page shows them", times(m, "ahop_one"), [("ann", 10000), ("bob", 11000)])
check("and names no old board", ("ahop_old" in page(m, "ahop_one")["counts"],
                                 [b.get("no") for b in page(m, "ahop_one")["boards"]]), (False, [None, None]))
check("every row before has number 0 unless its lobby or recording said one",
      q(m, "SELECT DISTINCT mover FROM runs WHERE map = 'ahop_one' AND leg = 1"), [(0,)])
check("the recording's number is kept with the row", q(m, "SELECT DISTINCT mover FROM replays WHERE map = 'ahop_one'"),
      [(23,)])

# --- the first new one
r = post(m, "ahop_one", "bob", 1200, mover=27)
check("the first new time is first, though slower than every old one",
      (r["stored"], r["rank"], r["of"], r["tier"], r["prevms"]), (True, 1, 1, "ranked", 0))
check("its map shows the new board alone", times(m, "ahop_one"), [("bob", 12000)])
check("the old one is beside it, as it was", times(m, "ahop_one", tier="ahop_old"), [("ann", 10000), ("bob", 11000)])
check("the page says there is one", (page(m, "ahop_one")["counts"]["ranked"], page(m, "ahop_one")["counts"]["ahop_old"],
                                     sum(b.get("no", 0) for b in page(m, "ahop_one")["boards"])), (1, 2, 3))
check("no stored spelling leaves the server", "mode:" in str(page(m, "ahop_one", tier="ahop_old")), False)
check("the old stage time moved too", (times(m, "ahop_one", leg=1), times(m, "ahop_one", leg=1, tier="ahop_old")),
      ([], [("ann", 4000)]))
check("every other ahop map went with it, so no total adds old and new",
      (times(m, "ahop_two"), times(m, "ahop_two", tier="ahop_old"), times(m, "momentum_example", tier="ahop_old")),
      ([], [("ann", 20000)], [("ann", 30000)]))
check("a map its recordings call bhop stayed, whatever its name",
      times(m, "ahop_coast"), [("ann", 50000), ("bob", 51000)])
check("surf and bhop stayed", (times(m, "surf_x"), times(m, "bhop_y")), ([("ann", 60000)], [("ann", 70000)]))

# --- later runs find their own board by their number
check("a faster new run is ranked among new ones", post(m, "ahop_one", "ann", 1150, mover=27)["rank"], 1)
r = post(m, "ahop_one", "cid", 900)
check("a lobby back on the old movement files on the old board",
      (r["tier"], r["rank"], r["of"], times(m, "ahop_one"), times(m, "ahop_one", tier="ahop_old")),
      ("ranked", 1, 3, [("ann", 11500), ("bob", 12000)], [("cid", 9000), ("ann", 10000), ("bob", 11000)]))
check("and so on a map with no new time yet", (post(m, "ahop_two", "bob", 1900)["rank"], times(m, "ahop_two")), (1, []))
check("a lobby from before this patch (it names no number) too", post(m, "ahop_one", "dan", 950, made=17)["rank"], 2)
check("a stage time goes with the number its lobby says",
      (post(m, "ahop_one", "bob", 500, mover=27, leg=1)["rank"], times(m, "ahop_one", leg=1)), (1, [("bob", 5000)]))
check("the recording's number stands above the lobby's",
      (post(m, "ahop_one", "eve", 100, mover=27, made=23)["of"], times(m, "ahop_one")[0]), (5, ("ann", 11500)))

# --- places it must not take
check("a new run on a map that is bhop by its recordings is kept aside, the board stays",
      (post(m, "ahop_coast", "cid", 100, mover=27)["tier"], times(m, "ahop_coast")),
      ("ranked", [("ann", 50000), ("bob", 51000)]))
check("bhop there goes on as before", post(m, "ahop_coast", "bob", 4900, mover=25, slopes=2)["rank"], 1)
check("asking for the new board with an old number is refused", post(m, "ahop_one", "x", 50, tier="ahop-27"), 400)

# --- reviews and bans stay inside each board
import accounts                         # noqa: E402
rid = q(m, "SELECT id FROM replays WHERE map='ahop_one' AND player='cid'")[0][0]
with m.app.app_context():
    db = m.get_db()
    with db:
        db.execute("INSERT INTO reviews (replay_id, decision, note, at) VALUES (?, 'reject', '', ?)", (rid, 2 ** 33))
        m.restand(db, rid)
        m.restage(db, rid)
check("an old recording rejected now leaves the old board and nothing else",
      (times(m, "ahop_one", tier="ahop_old"), times(m, "ahop_one")),
      ([("eve", 1000), ("dan", 9500), ("ann", 10000), ("bob", 11000)], [("ann", 11500), ("bob", 12000)]))
new = q(m, "SELECT id FROM replays WHERE map='ahop_one' AND player='ann' AND mover=27")[0][0]
post(m, "ahop_one", "ann", 1160, mover=27)
with m.app.app_context():
    db = m.get_db()
    with db:
        db.execute("INSERT INTO reviews (replay_id, decision, note, at) VALUES (?, 'reject', '', ?)", (new, 2 ** 33))
        m.restand(db, new)
check("a rejected new one leaves the player's next new one, not an old one",
      (times(m, "ahop_one"), q(m, "SELECT mover FROM runs WHERE map='ahop_one' AND player='ann' AND tier='ranked'"
                                  " AND leg=0")), ([("ann", 11600), ("bob", 12000)], [(27,)]))
watch = q(m, "SELECT id FROM replays WHERE map='ahop_one' AND player='bob' AND mover=23")[0][0]
r = m.app.test_client().get("/board/api/run/%d" % watch)
check("an old run can still be opened, named as one", (r.status_code, (r.get_json() or {}).get("tr")), (200, "ahop_old"))
check("and its recording fetched", m.app.test_client().get("/api/replay/%d" % watch).status_code, 200)

# --- undo by hand, exactly
import boardarchive                     # noqa: E402
before = times(m, "ahop_two", tier="ahop_old")
c = boardarchive.connect(m.DB_PATH)
boardarchive.main(["--db", m.DB_PATH, "restore", "--map", "ahop_two", "--label", "ahop-old", "--apply"])
check("boardarchive brings a map's old board back", times(m, "ahop_two"), before)
boardarchive.main(["--db", m.DB_PATH, "restore", "--map", "ahop_one", "--label", "ahop-old", "--park-live-as", "ahop-27",
                   "--apply"])
check("with new times on it too, which then wait", (times(m, "ahop_one")[0], times(m, "ahop_one", tier="ahop_old")),
      (("eve", 1000), []))
check("an old run is ranked there again", post(m, "ahop_one", "fay", 90)["rank"], 1)
check("and the next new one makes the new board stand again, the waiting times on it",
      (post(m, "ahop_one", "gus", 1300, mover=27)["of"], times(m, "ahop_one")),
      (3, [("ann", 11600), ("bob", 12000), ("gus", 13000)]))
c.close()

# --- everything but ahop keeps ONE board for old and new times (Lex, 30 Dec 2026: the kinds of play of number 30 too)
m = fresh()
KINDS = (("surf_x", 24, 26, 2), ("bhop_y", 18, 25, 2), ("surf_trick_compact_b04", 18, 28, 2.5), ("hl2_z", 18, 29, 0),
         ("kz_z", 18, 30, 2), ("climb_z", 18, 30, 2), ("rj_z", 18, 30, 2), ("conc_z", 18, 30, 2), ("df_z", 18, 30, 2),
         ("de_z", 18, 30, 2))
for mapname, old, new, slopes in KINDS:
    what = "%s, numbers %d and %d" % (mapname, old, new)
    post(m, mapname, "ann", 1000, mover=old, slopes=slopes)
    post(m, mapname, "bob", 1200, slopes=slopes, made=old)              # a lobby from before P3045
    r = post(m, mapname, "cid", 1100, mover=new, slopes=slopes)
    check(what + ": a new time takes its place among the old ones", (r["stored"], r["rank"], r["of"], r["tier"]),
          (True, 2, 3, "ranked"))
    r = post(m, mapname, "bob", 900, mover=new, slopes=slopes)
    check(what + ": a player's faster new time replaces the old one", (r["rank"], r["of"], r["prevms"]), (1, 3, 12000))
    r = post(m, mapname, "ann", 950, mover=new, slopes=slopes)
    r = post(m, mapname, "ann", 940, mover=old, slopes=slopes)          # a lobby that went back
    check(what + ": and an old one a new one", (r["rank"], r["of"], r["prevms"]), (2, 3, 9500))
    check(what + ": one board with all of them", (times(m, mapname), "ahop_old" in page(m, mapname)["counts"]),
          ([("bob", 9000), ("ann", 9400), ("cid", 11000)], False))
    post(m, mapname, "ann", 500, mover=old, leg=1)
    check(what + ": stages too", (post(m, mapname, "bob", 400, mover=new, leg=1)["of"], times(m, mapname, leg=1)),
          (2, [("bob", 4000), ("ann", 5000)]))
post(m, "ahop_one", "ann", 1000)
post(m, "ahop_one", "bob", 1200, mover=27)                              # the day ahop gets its new board
check("ahop's change moves none of them", ([times(m, k[0]) for k in KINDS], times(m, "ahop_one")),
      ([[("bob", 9000), ("ann", 9400), ("cid", 11000)]] * len(KINDS), [("bob", 12000)]))
check("no row of theirs was set aside", q(m, "SELECT count(*) FROM runs WHERE map <> 'ahop_one' AND tier <> 'ranked'"),
      [(0,)])

# --- the game names the same number, and no other
import re                               # noqa: E402
src = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "src")
defs = open(os.path.join(src, "shared", "sh_defs.qc"), encoding="utf-8").read()
check("game and website split the same number: ahop's", (re.search(r"FS_MoverAhop = \{ return \(v == (\d+)\); \};", defs).group(1),
                                                         moverboard.AHOP_NEW), ("27", (27,)))
lobby = open(os.path.join(src, "server", "sv_lobby.qc"), encoding="utf-8").read()
check("a lobby asks FS_MoverAhop for each of the two board names it sends",
      (len(re.findall(r'FS_MoverAhop\([^?;]*\? "ahop-27" : ', lobby)), lobby.count('? "ahop-27"')), (2, 2))

# --- a brand new database: a map whose first run is new
m = fresh()
check("a map with no old times just starts", (post(m, "ahop_new", "ann", 1000, mover=27)["rank"],
                                              times(m, "ahop_new"), page(m, "ahop_new")["counts"].get("ahop_old")),
      (1, [("ann", 10000)], None))
check("its old runs, if any come, never join", (post(m, "ahop_new", "bob", 500)["rank"], times(m, "ahop_new"),
                                                times(m, "ahop_new", tier="ahop_old")),
      (1, [("ann", 10000)], [("bob", 5000)]))
check("columns() twice is nothing new", moverboard.columns(sqlite3.connect(m.DB_PATH)), None)
r = m.app.test_client().post("/api/heartbeat", data=dict(key="testkey", node="p27510", map="ahop_new", players="0",
                                                         maxplayers="8", port="27510", name="x"),
                             environ_base={"REMOTE_ADDR": "127.0.0.1"})
check("a lobby reads in its heartbeat's answer that the board exists", r.get_data(as_text=True), "ok ahop-27")

print("\n%d failed" % len(FAILED) if FAILED else "\nall passed")
sys.exit(1 if FAILED else 0)
