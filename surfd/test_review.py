#!/usr/bin/env python3
"""P2292: check reasons are kept as marks; the admin review queue (/admin/review) lists ranked board rows with
marks, joined to their recording (their own, their run's, its stage evidence, or none), until an admin looks at one
(Approve: review_seen) or rejects it (a time with no recording: reject_row); a run with no journal stays held; the
admin run page says "held" / "marked" and a held run's would-be place; the sign-in page carries no mark words;
mode-board finishes keep the lobby's `why=` for the admin.
python3 test_review.py"""
import hashlib
import importlib
import json
import os
import shutil
import sqlite3
import sys
import tempfile

os.environ["SURFD_RANKED_LINKED"] = "0"
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
FAILED = []
HOMES = []
PW = "review review review"


def check(name, got, want):
    ok = got == want
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else ": got %r, want %r" % (got, want)))
    if not ok:
        FAILED.append(name)


def fresh():
    home = tempfile.mkdtemp(prefix="surfd-review-")
    HOMES.append(home)
    with open(os.path.join(home, "surfd.env"), "w") as fh:
        fh.write("SURFD_KEY=testkey\n")
    sys.modules.pop("admin", None)
    import admin
    os.environ.update(SURFD_HOME=home, SURFD_DB=os.path.join(home, "t.db"), SURFD_ENV=os.path.join(home, "surfd.env"),
                      SURFD_RUNS=os.path.join(home, "runs"), SURFD_ADMIN_HASH=admin.hash_password(PW, n=2 ** 10),
                      SURFD_ADMIN_SECRET="s" * 48, SURFD_ADMIN_INSECURE_COOKIE="1")
    os.makedirs(os.environ["SURFD_RUNS"])
    for k in ("SURFD_EVIDENCE", "SURFD_KEEP", "SURFD_PUBLIC_HOST", "SURFD_TRUSTED"):
        os.environ.pop(k, None)
    sys.modules.pop("surfd", None)
    sys.modules.pop("admin", None)
    mod = importlib.import_module("surfd")
    sys.modules["admin"].REVIEW_CACHE_SECONDS = 0      # most checks change the DB directly; the cache has its own
    sys.modules["admin"].REVIEW_FAIL_SECONDS = 0
    return mod


def rec(m, player, ticks, runid, flags, mapname="surf_test"):
    leaf = "%07d_%s_run.rec" % (ticks, hashlib.sha256(player.encode()).hexdigest()[:8])
    d = os.path.join(m.RUNS_DIR, mapname, "main")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, leaf), "w", newline="\n") as fh:
        fh.write("FTESURF-REC 9\nmap %s\ntrack 0\nleg 0\nowner %s\nrunid %s\ntickrate 0.01\nclock counted\n"
                 "flags %-10d\ninprof ok 15 1 0 0 3\nbegin\nmc 1 1 5 5 5 5 0\nprof ok\nend %d 0 0 0 0 0 0 0 0 0 1\n"
                 % (mapname, player, runid, flags, ticks))
    return leaf


def post(m, player, ticks, flags, leaf=None, runid=None, mapname="surf_test", status=False, **kw):
    form = dict(key="testkey", map=mapname, track="0", leg="0", player=player, name=player, ticks=str(ticks),
                tickrate="100", flags=str(flags), node="p27510", runid=runid or "r" + player)
    if leaf:
        form["rec"] = leaf
    form.update({k: str(v) for k, v in kw.items()})
    r = m.app.test_client().post("/api/run", data=form, environ_base={"REMOTE_ADDR": "127.0.0.1"})
    if status:
        return r.status_code
    return r.get_json() if r.status_code == 200 else r.status_code


def q(m, sql, args=()):
    c = sqlite3.connect(m.DB_PATH)
    try:
        return [tuple(r) for r in c.execute(sql, args).fetchall()]
    finally:
        c.close()


def rid_of(m, player, ms):
    return q(m, "SELECT id FROM replays WHERE player=? AND millis=?", (player, ms))[0][0]


def verdict(m, rid, word):
    db = sqlite3.connect(m.DB_PATH)
    sub = db.execute("SELECT submitted FROM replays WHERE id=?", (rid,)).fetchone()[0]
    db.execute("INSERT INTO verdicts (replay_id, verdict, reason, ticks, engine, progs, at) VALUES (?, ?, 'r', -1,"
               " 'e', 'p', ?)", (rid, word, sub + 1))
    db.commit()
    db.close()


def shape(reply):
    """A reply with its numbers replaced by their types (its keys and words)."""
    return {k: (v if k in ("ok", "stored", "tier", "why") else type(v).__name__) for k, v in reply.items()}


m = fresh()
P, SLOW, CUR, CLK, MAP, RULE = (m.TF_NOPROFILE, m.TF_SLOWCLOCK, m.TF_NOCOUNTS, m.TF_NOCLOCK, m.TF_NOMAP,
                                m.TF_NORULESET)
A = sys.modules["admin"]
clean = post(m, "clean", 3000, 0, rec(m, "clean", 3000, "rclean", 0))
cases = [("inp", 2000, P, dict(inwhy="changed", inlapse="1,2,0,8")), ("slo", 2100, SLOW, {}), ("cur", 2200, CUR, {}),
         ("clk", 2300, CLK, {}), ("nmp", 3100, MAP, {}), ("nrs", 3200, RULE, {}), ("bnk", 3300, 0, dict(why="bank,zzz")),
         ("all", 3400, P | SLOW | CUR | CLK | MAP | RULE, dict(inwhy="silent"))]
replies = {who: post(m, who, t, f, rec(m, who, t, "r" + who, f), **kw) for who, t, f, kw in cases}
check("control: the clean run ranks", (clean["tier"], clean["stored"], clean["why"]), ("ranked", True, ""))
check("marked runs are stored ranked: each reply has tier ranked, the control's keys and an empty why",
      {who: shape(r) for who, r in replies.items()}, {who: shape(clean) for who in replies})
check("...and stands on the ranked board, its reasons in its marks",
      q(m, "SELECT player, tier, marks FROM runs WHERE player <> 'clean' ORDER BY millis"),
      [("inp", "ranked", "in:changed lapse:1,2,0,8"), ("slo", "ranked", "slowclock"), ("cur", "ranked", "nocounts"),
       ("clk", "ranked", "noclock"), ("nmp", "ranked", "nomap"), ("nrs", "ranked", "noruleset"),
       ("bnk", "ranked", "why:bank why:other"),
       ("all", "ranked", "noruleset nomap noclock nocounts slowclock in:silent")])
check("...its recording too", q(m, "SELECT tier, marks FROM replays WHERE player = 'slo'"), [("ranked", "slowclock")])
check("the places count them (inp is first, the clean run fifth)",
      (replies["inp"]["rank"], clean["rank"]), (1, 1))
nj = post(m, "nj", 1000, m.TF_NOJOURNAL, rec(m, "nj", 1000, "rnj", m.TF_NOJOURNAL))
check("a run without its journal stays held (and the lobby is told: tier community)",
      (nj["tier"], q(m, "SELECT tier, marks FROM runs WHERE player='nj'")), ("community", [("community", "nojournal")]))
check("control: an inherited effect or a practice run is still not filed",
      (post(m, "inh", 900, m.TF_BANKTAINT, status=True), post(m, "pra", 900, m.TF_PRACTICE, status=True)), (204, 204))

# Public replies carry no marks.
board = m.app.test_client().get("/api/board?map=surf_test").get_json()
rows = {r["name"]: r for r in board["rows"]}
check("/api/board: each row's flags are the public bits only, and no row has a marks/plat/pad/oldgame/noev key",
      sorted((n, r["flags"], sorted(set(r) & {"marks", "plat", "pad", "oldgame", "noev", "noevbug"}))
             for n, r in rows.items()),
      sorted((n, 0, []) for n in rows))
check("control: the held run is on no public board", "nj" in rows, False)
web = m.app.test_client().get("/board/api/map?map=surf_test").get_json()
check("/board/api/map: the same", sorted(set().union(*(set(r) for r in web["rows"])) & {"marks", "plat", "pad",
                                                                                     "oldgame", "noev"}), [])
rid_all = rid_of(m, "all", 34000)
rep = m.app.test_client().get("/api/replay/%d" % rid_all)
body = rep.get_data()
check("/api/replay serves a marked run's recording, with no tag, mc or prof record and flags 0",
      (rep.status_code, [ln for ln in body.split(b"\n") if ln.split()[:1] in ([b"mc"], [b"prof"], [b"inprof"])],
       [ln for ln in body.split(b"\n") if ln.startswith(b"flags")]), (200, [], [b"flags 0         "]))
check("...with as many lines as the clean run's download",
      len(body.split(b"\n")), len(m.app.test_client().get("/api/replay/%d" % rid_of(m, "clean", 30000))
                                  .get_data().split(b"\n")))
check("/api/replay: a held run's recording is 404", m.app.test_client().get("/api/replay/%d" % rid_of(m, "nj", 10000))
      .status_code, 404)

# The admin side.
c = m.app.test_client()
page = c.get("/admin/login").get_data(as_text=True)
MARK_TEXT = ("MARK_WORDS", "PW_BIT_WORDS", "marksText", "nojournal", "slowclock", "nocounts", "in:changed", "in:move",
             "in:rawinput", "why:", "raw input", "raw-input", "injected", "key guard", "cursor-mode", "slow motion",
             "^lapse:", "guard lapse", "journal", "touchpad", "m_filter")
check("the sign-in page carries no mark word or check name (review #5)", [w for w in MARK_TEXT if w in page], [])
csrf = page.split('name="csrf" value="')[1].split('"')[0]
check("admin login", c.post("/admin/login", data={"csrf": csrf, "password": PW}).status_code, 302)
page = c.get("/admin/review").get_data(as_text=True)
csrf = page.split('name="csrf" value="')[1].split('"')[0]
check("the review page renders, with the menu's count hook and the mark words (control for the sign-in page)",
      ("Review queue" in page, 'id="navreview"' in page, "MARK_WORDS" in page, "why:retry" in page),
      (True, True, True, True))
check("every admin page's menu has the Review tab and its count hook",
      [p for p in ("/admin/runs", "/admin/top10", "/admin/board", "/admin/accounts")
       if 'href="/admin/review"' not in c.get(p).get_data(as_text=True)
       or 'id="navreview"' not in c.get(p).get_data(as_text=True)], [])


def queue(**args):
    return c.get("/admin/api/review", query_string=args).get_json()


def names(j=None):
    return [r["name"] for r in (j or queue())["rows"]]


j = queue()
check("the queue lists the marked runs, best place first; not the clean or the held one, and not the runs marked"
      " only other map copy / no ruleset (P2177's)",
      [(r["name"], r["pos"]) for r in j["rows"]],
      [("inp", 1), ("slo", 2), ("cur", 3), ("clk", 4), ("bnk", 8), ("all", 9)])
check("...the open count is the same, on its own route too",
      (j["open"], j["more"], c.get("/admin/api/review/count").get_json()),
      (6, False, {"ok": True, "open": 6, "more": False}))
ju = queue(unchecked="1")
check("the filter lists the other-map / no-ruleset runs too; the menu's count stays the default view's",
      ([(r["name"], r["pos"]) for r in ju["rows"]], ju["open"], ju["unchecked"],
       c.get("/admin/api/review/count").get_json()["open"]),
      ([("inp", 1), ("slo", 2), ("cur", 3), ("clk", 4), ("nmp", 6), ("nrs", 7), ("bnk", 8), ("all", 9)], 8, True, 6))
check("...each row with its marks, verdict, recording, board count and link id",
      {k: j["rows"][0][k] for k in ("marks", "verdict", "rid", "kind", "via_stages", "norec", "boards")},
      {"marks": "in:changed lapse:1,2,0,8", "verdict": None, "rid": rid_of(m, "inp", 20000), "kind": "run",
       "via_stages": False, "norec": False, "boards": 1})
check("a logged-out caller gets 401",
      (m.app.test_client().get("/admin/api/review").status_code,
       m.app.test_client().get("/admin/api/review/count").status_code,
       m.app.test_client().post("/admin/api/review/seen", data={"rid": "1", "submitted": "1"}).status_code),
      (401, 401, 401))


def act(rid, action):
    sub = q(m, "SELECT submitted FROM replays WHERE id=?", (rid,))[0][0]
    r = c.post("/admin/api/review", data={"csrf": csrf, "rid": str(rid), "action": action, "submitted": str(sub)})
    return r.status_code, (r.get_json() or {}).get("ok")


def seen(rid=None, row=None, note="", submitted=None):
    data = {"csrf": csrf, "note": note}
    if rid is not None:
        data.update(rid=str(rid), submitted=str(submitted if submitted is not None else
                                                 q(m, "SELECT submitted FROM replays WHERE id=?", (rid,))[0][0]))
    else:
        data.update({k: str(v) for k, v in row.items()})
    r = c.post("/admin/api/review/seen", data=data)
    return r.status_code, r.get_json() or {}


def ver(name):
    return [r["ver"] for r in m.app.test_client().get("/api/board?map=surf_test").get_json()["rows"] if r["name"] == name]


verdict(m, rid_of(m, "slo", 21000), "REFUSE")
check("control: a REFUSE run shows no VERIFIED badge", ver("slo"), [0])
st, rj = seen(rid_of(m, "slo", 21000), note="watched it")
check("the queue's Approve answers ok", (st, rj.get("ok"), rj.get("message")),
      (200, True, "replay %d looked at: 1 board row kept" % rid_of(m, "slo", 21000)))
check("...the run leaves the queue and keeps its place, and its badge does NOT change (review #3: no VERIFIED)",
      (names()[:2], ver("slo"), q(m, "SELECT decision FROM reviews WHERE replay_id = ?", (rid_of(m, "slo", 21000),))),
      (["inp", "cur"], [0], []))
check("...recorded in review_seen, per board row",
      q(m, "SELECT map, leg, style, player, note FROM review_seen"), [("surf_test", 0, "clean", "slo", "watched it")])
check("...a stale page's Approve (the run changed) is refused",
      seen(rid_of(m, "cur", 22000), submitted=1)[0], 409)
check("the run page's Approve keeps its meaning: VERIFIED, and the run leaves the queue",
      (act(rid_of(m, "clk", 23000), "approve"), ver("clk"), "clk" in names()), ((200, True), [1], False))
check("Reject answers ok", act(rid_of(m, "inp", 20000), "reject"), (200, True))
check("...the run leaves the queue and the board",
      ("inp" in names(),
       "inp" in [r["name"] for r in m.app.test_client().get("/api/board?map=surf_test").get_json()["rows"]]),
      (False, False))
check("Clear puts the rejected run back on the board and in the queue", (act(rid_of(m, "inp", 20000), "clear"),
      names()[0]), ((200, True), "inp"))
db = sqlite3.connect(m.DB_PATH)
db.execute("UPDATE runs SET marks = marks || ' admin:ranked' WHERE player = 'cur'")
db.execute("UPDATE replays SET marks = marks || ' admin:ranked' WHERE player = 'cur'")
db.commit()
db.close()
check("an admin-ranked run is not in the queue (that was a decision)", "cur" in names(), False)

# P2292 review #1: the queue is built from board rows, so a marked run stands in it whatever its recording.
post(m, "stg", 500, P, leg=2, runid="rstg", inwhy="changed")
post(m, "stg", 5000, P, rec(m, "stg", 5000, "rstg", P), runid="rstg", inwhy="changed")
post(m, "stgq", 4000, 0, rec(m, "stgq", 4000, "rstgq", 0, mapname="surf_test"), runid="rstgq")
db = sqlite3.connect(m.DB_PATH)
db.execute("DELETE FROM runs WHERE player='stg' AND leg=0")      # beaten on the main board: only its stage stands
db.commit()
db.close()
row = [r for r in queue()["rows"] if r["name"] == "stg"]
check("a recording standing only through its stage rows is listed, at its stage's place",
      [(r["via_stages"], r["bleg"], r["pos"], r["rid"]) for r in row], [(True, 2, 1, rid_of(m, "stg", 50000))])
# The reviewer's case: a trusted stage post (leg 1, TF_NOPROFILE, inwhy=rawinput) of a run abandoned after the stage.
RUNID = "20261212-101010-7-p27510"
n0 = c.get("/admin/api/review/count").get_json()["open"]
check("control: the stage post is filed ranked, marked", (post(m, "abn", 700, P, leg=1, runid=RUNID, inwhy="rawinput")
      ["tier"], q(m, "SELECT tier, marks, replay_id FROM runs WHERE player = 'abn'")),
      ("ranked", [("ranked", "in:rawinput", 0)]))
row = [r for r in queue()["rows"] if r["name"] == "abn"]
check("...with no recording at all it is in the queue, marked no recording, and in the count",
      ([(r["norec"], r["rid"], r["player"], r["leg"], r["marks"], r["pos"]) for r in row],
       c.get("/admin/api/review/count").get_json()["open"]), ([(True, None, "abn", 1, "in:rawinput", 1)], n0 + 1))
evd = os.path.join(m.EVIDENCE_DIR, "surf_test")
os.makedirs(evd, exist_ok=True)
with open(os.path.join(evd, RUNID + ".rec"), "w", newline="\n") as fh:
    fh.write("FTESURF-REC 9\nmap surf_test\ntrack 0\nleg 0\nowner abn\nrunid %s\ntickrate 0.01\nflags %-10d\n"
             "begin\nend 900 0 0 0 0 0 0 0 0 0 1\n" % (RUNID, P))
conn = m.connect()
try:
    indexed = m.index_evidence(conn)["indexed"]
finally:
    conn.close()
evid = q(m, "SELECT id FROM replays WHERE kind = 'evidence' AND runid = ?", (RUNID,))[0][0]
row = [r for r in queue()["rows"] if r["name"] == "abn"]
check("...once its stage evidence is indexed (evidence-only run) it is listed with that recording, via its stage",
      (indexed, [(r["norec"], r["rid"], r["kind"], r["via_stages"], r["bleg"]) for r in row],
       c.get("/admin/api/review/count").get_json()["open"]), (1, [(False, evid, "evidence", True, 1)], n0 + 1))
check("...Approve on the evidence covers its stage row", (seen(evid)[0], "abn" in names(),
      q(m, "SELECT leg, player FROM review_seen WHERE player = 'abn'")), (200, False, [(1, "abn")]))
post(m, "nrec", 650, P, leg=1, runid="20261212-101011-8-p27510", inwhy="move")
nrow = [r for r in queue()["rows"] if r["name"] == "nrec"][0]
key = {k: nrow[k] for k in ("map", "track", "leg", "style", "player", "submitted")}
check("a board row with no recording is approved by its row", (seen(row=key)[0], "nrec" in names()), (200, False))
check("...a second Approve of a row no longer marked-and-ranked is refused",
      seen(row=dict(key, submitted=key["submitted"] + 1))[0], 409)
post(m, "slg", 3600, 0, rec(m, "slg", 3600, "rslg", 0), why="startlag,bank,zzz")
check("why=startlag (comma list): one mark per known word, unknown as other, and the run is in the queue",
      (q(m, "SELECT marks FROM runs WHERE player = 'slg'"), [r["marks"] for r in queue()["rows"] if r["name"] == "slg"]),
      ([("why:bank why:other why:startlag",)], ["why:bank why:other why:startlag"]))

# review #6 / r2 #2: bounded reads, paged by a (submitted, rowid) cursor.
plan = q(m, "EXPLAIN QUERY PLAN " + A._REVIEW_ROWS_SQL.format(unchecked="", bounds=A._REVIEW_BELOW + A._REVIEW_FROM),
         (9, 9, 9, 1, 1, 1, A.REVIEW_SCAN))
top = [r[0] for r in plan if r[3] == "CO-ROUTINE c"]
check("the candidate scan reads the partial index runs_review in its order (no sort of the candidates)",
      ([r[3].split(" (")[0] for r in plan if top and r[1] == top[0] and r[3].startswith("SEARCH r")],
       [r for r in plan if top and r[1] == top[0] and "TEMP B-TREE" in r[3]]),
      (["SEARCH r USING INDEX runs_review"], []))
plan = " ".join(r[3] for r in q(m, "EXPLAIN QUERY PLAN " + A._REVIEW_FLOOR_SQL.format(bounds=A._REVIEW_BELOW),
                                (9, 9, 9, A.REVIEW_CHUNK - 1)))
check("...and a chunk's floor is an index-only walk of it", ("runs_review" in plan, "TEMP B-TREE" in plan),
      (True, False))
full = queue()
A.REVIEW_SCAN, scan = 2, A.REVIEW_SCAN
j = queue()
pages, got, before = 1, list(j["rows"]), j["next"]
while before and pages < 50:
    jn = queue(before=before)
    got += jn["rows"]
    before, pages = jn["next"], pages + 1
A.REVIEW_SCAN = scan
check("past REVIEW_SCAN board rows a page says there are more and where the next starts",
      (j["more"], j["open"] <= 2, bool(j["next"]), j["partial"]), (True, True, True, False))
check("...and following `next` lists every item once, the last page with no `next`",
      (sorted((r["name"], r["leg"]) for r in got) == sorted((r["name"], r["leg"]) for r in full["rows"]),
       len(got) == len(full["rows"]), before), (True, True, None))
check("a malformed cursor is refused", (c.get("/admin/api/review?before=1-x").status_code,
                                        c.get("/admin/api/review?before=12").status_code), (400, 400))
A.REVIEW_SQL_STEPS, steps = 1000, A.REVIEW_SQL_STEPS
r1, r2 = c.get("/admin/api/review"), c.get("/admin/api/review/count")
A.REVIEW_SQL_STEPS = steps
check("when not one chunk fits REVIEW_SQL_STEPS the queue and the count answer read_limit",
      (r1.status_code, r1.get_json()["state"], r2.status_code), (503, "read_limit", 503))
A.REVIEW_FAIL_SECONDS = 60
A.REVIEW_SQL_STEPS = 1000
r1 = c.get("/admin/api/review/count")
A.REVIEW_SQL_STEPS = steps
check("a failed read is answered from memory for REVIEW_FAIL_SECONDS (the budget is back, the answer still 503)",
      (r1.status_code, c.get("/admin/api/review/count").status_code), (503, 503))
check("...a review clears it", (seen(rid_of(m, "bnk", 33000))[0], c.get("/admin/api/review/count").status_code),
      (200, 200))
A.REVIEW_FAIL_SECONDS = 0
A.REVIEW_CACHE_SECONDS = 60
n1 = c.get("/admin/api/review/count").get_json()["open"]
db = sqlite3.connect(m.DB_PATH)
db.execute("UPDATE runs SET marks = 'in:changed' WHERE player = 'clean'")
db.commit()
db.close()
check("the count is kept REVIEW_CACHE_SECONDS (a direct DB change is not read again)",
      c.get("/admin/api/review/count").get_json()["open"], n1)
check("...a review clears it", (seen(rid_of(m, "slg", 36000))[0], c.get("/admin/api/review/count").get_json()["open"]),
      (200, n1))     # +1 clean, -1 slg
# r2 #5: a page read before a review lands is not kept over that review's clear.
real_items = A.review_items
stale = {}


def items_then_review(conn, unchecked=False, before=None):
    out = real_items(conn, unchecked, before)
    if not stale:
        stale["seen"] = seen(rid_of(m, "clean", 30000))[0]    # clears the cache while this read is in flight
    return out


A.review_items = items_then_review
try:
    j1 = queue(unchecked="1")           # not cached yet
finally:
    A.review_items = real_items
check("r2 #5: a page read while a review cleared the cache is answered but not kept: the next read is fresh",
      (stale.get("seen"), "clean" in names(j1), "clean" in names(queue(unchecked="1"))), (200, True, False))
A.REVIEW_CACHE_SECONDS = 0
db = sqlite3.connect(m.DB_PATH)
db.execute("UPDATE runs SET marks = '' WHERE player = 'clean'")
db.execute("DELETE FROM review_seen WHERE player = 'clean'")
db.commit()
db.close()
A.RUNS_PAGE, rp = 2, A.RUNS_PAGE
j = queue(unchecked="1", offset="1")
A.RUNS_PAGE = rp
check("r3 #2: the whole sorted page comes in one reply, `limit` (RUNS_PAGE) rows for the browser to show at a time;"
      " an offset is not read", (len(j["rows"]) == j["open"], j["open"] > 2, j["limit"], "offset" in j,
                                 names(j) == names(queue(unchecked="1"))), (True, True, 2, False, True))

# The run page: marked, held, would-be place (D2).
d = c.get("/admin/api/run/%d" % rid_of(m, "nrs", 32000)).get_json()
check("run page: a queued run is 'marked', on the board", (d["public"], d["standing"]["on_board"]), ("marked", True))
d = c.get("/admin/api/run/%d" % rid_of(m, "clk", 23000)).get_json()
check("run page: one approved there is 'verified'", d["public"], "verified")
verdict(m, rid_of(m, "nj", 10000), "PASS")
d = c.get("/admin/api/run/%d" % rid_of(m, "nj", 10000)).get_json()
check("run page: a held run is 'held', not 'verified', and says where it would stand",
      (d["public"], d["standing"]["on_board"], d["standing"]["held"], d["standing"]["rank"], d["standing"]["of"]),
      ("held", False, True, 1, 12))
lst = c.get("/admin/api/runs?state=pass").get_json()
check("runs list: the held PASS reads 'held'", [r["public"] for r in lst["rows"] if r["name"] == "nj"], ["held"])
d = c.get("/admin/api/run/%d" % rid_of(m, "slo", 21000)).get_json()
check("run page: a run the queue's Approve covered is not 'marked' (and not verified), and says so",
      (d["public"], d["review_seen"]["note"]), ("plain", "watched it"))
check("runs list: the same", [r["public"] for r in c.get("/admin/api/runs?state=all").get_json()["rows"]
                             if r["name"] == "slo"], ["plain"])
lst = c.get("/admin/api/runs?state=held").get_json()
check("runs list: the held state lists held runs (no journal, or held before P2292)",
      ([r["name"] for r in lst["rows"]], lst["counts"]["held"]), (["nj"], 1))
check("...and Rank moves one to the ranked board, out of the queue (admin:ranked)",
      (act(rid_of(m, "nj", 10000), "rank"), q(m, "SELECT tier, marks FROM runs WHERE player = 'nj'"),
       "nj" in names(queue(unchecked="1"))), ((200, True), [("ranked", "nojournal admin:ranked")], False))

# P2292 `inev`: the lobby's input facts for the admin, verbatim when well formed.
INEV = "pw:0,ch:3,dev:2,rej:0.5_x-y"
post(m, "iev", 3500, P, rec(m, "iev", 3500, "riev", P), inwhy="changed", inev=INEV)
post(m, "ibad", 3510, P, rec(m, "ibad", 3510, "ribad", P), inwhy="changed", inev="a+b")
post(m, "ilong", 3520, P, rec(m, "ilong", 3520, "rilong", P), inwhy="changed", inev="x" * 201)
post(m, "iok", 3530, P, rec(m, "iok", 3530, "riok", P), inwhy="changed", inev="y" * 200)
r = m.app.test_client().post("/api/run", data=dict(key="testkey", map="surf_test", track="0", leg="0", player="iout",
                             name="iout", ticks="3540", tickrate="100", flags=str(P), node="p27510", inev=INEV),
                             environ_base={"REMOTE_ADDR": "203.0.113.7"})
check("control: an untrusted post is stored", r.status_code, 200)
check("inev is stored verbatim; a `+`, 201 chars or an untrusted source drop it; 200 chars keep it",
      q(m, "SELECT player, inev FROM replays WHERE player IN ('iev', 'ibad', 'ilong', 'iok') ORDER BY player"),
      [("ibad", ""), ("iev", INEV), ("ilong", ""), ("iok", "y" * 200)])
check("...an untrusted post files no recording row to hold it",
      q(m, "SELECT COUNT(*) FROM replays WHERE player = 'iout'"), [(0,)])
rid_iev = rid_of(m, "iev", 35000)
check("the admin run page shows it", c.get("/admin/api/run/%d" % rid_iev).get_json()["run"]["inev"], INEV)
check("...and the queue", [r["inev"] for r in c.get("/admin/api/review").get_json()["rows"] if r["name"] == "iev"],
      [INEV])
pub = m.app.test_client()
blobs = [pub.get("/api/board?map=surf_test").get_data(), pub.get("/board/api/map?map=surf_test").get_data(),
         pub.get("/board/api/run/%d" % rid_iev).get_data(), pub.get("/board/api/run/%d/track" % rid_iev).get_data(),
         pub.get("/api/replay/%d" % rid_iev).get_data(), pub.get("/board/api/maps").get_data()]
check("no public reply or download carries it (board, site board, run page, track, recording, maps)",
      [i for i, b in enumerate(blobs) if b"pw:0,ch:3" in b or b"inev" in b], [])
check("control: those replies are real (the board lists iev)", b'"iev"' in blobs[0], True)
leaf_iev = "0003500_%s_run.rec" % hashlib.sha256(b"iev").hexdigest()[:8]
with open(os.path.join(m.RUNS_DIR, "surf_test", "main", leaf_iev), "a") as fh:
    fh.write("pause 1 2\n")                    # new bytes: new evidence on the same leaf
sub0 = q(m, "SELECT submitted FROM replays WHERE id = ?", (rid_iev,))[0][0]
check("a re-post with new evidence and no inev keeps the facts (review #9)",
      (post(m, "iev", 3500, P, leaf_iev, runid="riev", inwhy="changed", recbytes=os.path.getsize(
          os.path.join(m.RUNS_DIR, "surf_test", "main", leaf_iev)))["ok"],
       q(m, "SELECT inev, submitted >= ? FROM replays WHERE id = ?", (sub0, rid_iev))), (True, [(INEV, 1)]))
check("a re-post of the same evidence keeps the facts it was filed with",
      (post(m, "iev", 3500, P, leaf_iev, runid="riev", inwhy="changed", inev="other")["ok"],
       q(m, "SELECT inev FROM replays WHERE id = ?", (rid_iev,))), (True, [(INEV,)]))

# P2292 tournament: flagged scores listed for the admin, and Void.
import tournament_rules as TR  # noqa: E402
mt = TR.create("b" * 32, "n1", "Host", "127.0.0.1:27510", "host", "Host", dict(capacity=4, round_seconds=60))
mt.update(phase="live", generation=1, current_map="surf_test", _rate=100.0, _runs=["1" * 16, "2" * 16],
          _flagged=[dict(runid="2" * 16, who="host", name="Host", ticks=800, tickrate=100.0, generation=1,
                         map="surf_test", why="input startlag", void=0)])
mt["players"][0]["best_ticks"] = 800
db = sqlite3.connect(m.DB_PATH)
db.execute("INSERT INTO tournament_matches VALUES (?, ?, ?)", (mt["id"], "n1", json.dumps(mt)))
db.commit()
db.close()
j = c.get("/admin/api/review/tournament").get_json()
check("the review page lists the flagged tournament score, live",
      [(r["match"], r["runid"], r["why"], r["live"], r["void"]) for r in j["rows"]],
      [("b" * 32, "2" * 16, "input startlag", 1, 0)])
check("...a logged-out caller gets 401", m.app.test_client().get("/admin/api/review/tournament").status_code, 401)
r = c.post("/admin/api/tournament/void", data={"csrf": csrf, "match": "b" * 32, "runid": "2" * 16, "note": "demo ok"})
check("Void answers ok: a record only (review #4)", (r.status_code, r.get_json()),
      (200, {"ok": True, "message": "void recorded on the score; standings, settle and the lobby are unchanged"}))
state = json.loads(q(m, "SELECT state FROM tournament_matches WHERE id = ?", ("b" * 32,))[0][0])
check("...stored: the note on the score; best, players and revision untouched",
      (state["players"], state["_flagged"][0]["void"], state["_flagged"][0]["void_note"], state["revision"]),
      (mt["players"], 1, "demo ok", mt["revision"]))
check("...the admin page says Void is a record only", "Void is a record only" in c.get("/admin/review").get_data(
      as_text=True), True)
r = c.post("/admin/api/tournament/void", data={"csrf": csrf, "match": "b" * 32, "runid": "2" * 16})
check("a second Void is an admin error", (r.status_code, (r.get_json() or {}).get("error")),
      (400, "that score is already void"))
r = c.post("/admin/api/tournament/void", data={"csrf": "x", "match": "b" * 32, "runid": "2" * 16})
check("...and a forged form is refused", r.status_code, 400)

# public_state's table.
ps = m.public_state
check("public_state keeps its two-argument answers",
      [ps(None, None), ps("PASS", None), ps("HOLD", "approve"), ps("PASS", "reject")],
      ["plain", "verified", "verified", "hidden"])
check("public_state with the tier: held, marked, a TAS row and an admin-ranked one",
      [ps("PASS", None, "community", "clean"), ps("PASS", None, "ranked", "clean", "nomap"),
       ps("PASS", None, "community", "tas"), ps(None, None, "ranked", "clean", "nomap admin:ranked"),
       ps(None, "approve", "ranked", "clean", "nomap"), ps(None, "reject", "community", "clean"),
       ps("PASS", None, "ranked", "clean", "nomap", True), ps(None, None, "ranked", "clean", "in:move", True)],
      ["held", "marked", "verified", "plain", "verified", "hidden", "verified", "plain"])
check("lobby_why_of: allow-listed words (startlag too), the rest 'other', bounded",
      (m.lobby_why_of("unrec, retry,bank"), m.lobby_why_of("x,y" + ",z" * 50), m.lobby_why_of(""),
       m.lobby_why_of("bank,startlag")), (("bank", "retry", "unrec"), ("other",), (), ("bank", "startlag")))

# r2 #3: on a run the queue lists whose replay check is not a PASS, the run page's Approve is the queue's.
rid_all = rid_of(m, "all", 34000)
d = c.get("/admin/api/run/%d" % rid_all).get_json()
check("run page: a marked run with no PASS: Approve records review_seen (approve_seen)",
      (d["public"], d["approve_seen"]), ("marked", True))
verdict(m, rid_iev, "PASS")
d = c.get("/admin/api/run/%d" % rid_iev).get_json()
check("...with a PASS the old Approve stays (it is VERIFIED already)", (d["public"], d["approve_seen"]),
      ("marked", False))
check("...a run the queue's Approve covered still routes there (marked, looked at)",
      [(x["public"], x["approve_seen"]) for x in [c.get("/admin/api/run/%d" % rid_of(m, "slo", 21000)).get_json()]],
      [("plain", True)])
check("...a clean run, one approved on the run page, an admin-ranked one and a held one keep the old Approve",
      [c.get("/admin/api/run/%d" % rid_of(m, who, ms)).get_json()["approve_seen"]
       for who, ms in (("clean", 30000), ("clk", 23000), ("cur", 22000), ("nj", 10000))], [False] * 4)
page = open(os.path.join(HERE, "templates", "admin_run.html"), encoding="utf-8").read()
check("the run page posts that Approve to /admin/api/review/seen",
      ("RUN.approve_seen" in page, 'post("/admin/api/review/seen"' in page), (True, True))
check("...which leaves no review and no badge (the page's own post, replayed)",
      (seen(rid_all)[0], q(m, "SELECT COUNT(*) FROM reviews WHERE replay_id = ?", (rid_all,)), ver("all"),
       c.get("/admin/api/run/%d" % rid_all).get_json()["approve_seen"]), (200, [(0,)], [0], True))


def needs_review():
    j = c.get("/admin/api/runs?state=queue").get_json()
    return [r["id"] for r in j["rows"]], j["counts"]["queue"]


# r3 #1 (the reviewer's holdq.py): a marked HOLD run approved on its run page leaves Runs > "Needs review".
post(m, "hq", 3700, P, rec(m, "hq", 3700, "rhq", P), inwhy="changed")
rid_hq = rid_of(m, "hq", 37000)
verdict(m, rid_hq, "HOLD")
ids0, n0 = needs_review()
check("r3 #1 control: a marked HOLD run is in Runs > Needs review, and its run page routes Approve to the queue's",
      (rid_hq in ids0, c.get("/admin/api/run/%d" % rid_hq).get_json()["approve_seen"]), (True, True))
check("r3 #1: after that Approve (review_seen, no review) it leaves Needs review and its count",
      (seen(rid_hq)[0], rid_hq in needs_review()[0], needs_review()[1], q(m, "SELECT COUNT(*) FROM reviews WHERE"
                                                                           " replay_id = ?", (rid_hq,))),
      (200, False, n0 - 1, [(0,)]))

# r3 #4: a leg-0 recording with no marks of its own whose stage rows are marked is listed via those stages; its run
# page's Approve is the queue's, and covers them.
RS4 = "20261212-131313-4-p27510"
post(m, "s4", 420, P, leg=1, runid=RS4, inwhy="changed")
post(m, "s4", 5200, 0, rec(m, "s4", 5200, RS4, 0), runid=RS4)
rid_s4 = rid_of(m, "s4", 52000)
d = c.get("/admin/api/run/%d" % rid_s4).get_json()
check("r3 #4 control: the recording is unmarked, listed via its marked stage row",
      (d["run"]["marks"], [(r["rid"], r["via_stages"]) for r in queue()["rows"] if r["name"] == "s4"]),
      ("", [(rid_s4, True)]))
check("r3 #4: its run page's Approve is the queue's (approve_seen)", (d["approve_seen"], d["review_seen"]), (True, None))
st, rj = seen(rid_s4, note="stage ok")
d = c.get("/admin/api/run/%d" % rid_s4).get_json()
check("...which covers the stage row: the queue drops it, the run page says it was looked at, no review",
      (st, rj.get("message"), "s4" in names(), (d["review_seen"] or {}).get("note"), d["review"]),
      (200, "replay %d looked at: 1 board row kept" % rid_s4, False, "stage ok", None))

# r2: Reject for a board time with no recording (surfd.reject_row), and its undo.
post(m, "rj0", 4100, 0, rec(m, "rj0", 4100, "rrj0", 0), runid="rrj0")          # its recorded best: clean
db = sqlite3.connect(m.DB_PATH)
for t in ("runs", "replays"):       # set a minute earlier: the two times are told apart by `submitted`
    db.execute("UPDATE %s SET submitted = submitted - 60 WHERE player = 'rj0'" % t)
db.commit()
db.close()
post(m, "rj0", 3900, P, runid="rrj0b", inwhy="changed")                        # faster, no recording filed
row = [r for r in queue()["rows"] if r["name"] == "rj0"]
check("control: a faster time with no recording is in the queue, as no recording",
      [(r["norec"], r["millis"], r["leg"]) for r in row], [(True, 39000, 0)])
key = {k: row[0][k] for k in ("map", "track", "leg", "style", "player", "submitted")}
sub_rj = key["submitted"]


def rowpost(path, key, **kw):
    data = {"csrf": csrf}
    data.update({k: str(v) for k, v in key.items()})
    data.update(kw)
    r = c.post(path, data=data)
    return r.status_code, r.get_json() or {}


def board_ms(who):
    return [r["ms"] for r in m.app.test_client().get("/api/board?map=surf_test").get_json()["rows"]
            if r["name"] == who]


check("Reject refuses a logged-out caller and a forged form",
      (m.app.test_client().post("/admin/api/review/reject", data=dict(key, csrf=csrf)).status_code,
       rowpost("/admin/api/review/reject", dict(key), csrf="x")[0]), (401, 400))
check("...a stale page (the time changed)", rowpost("/admin/api/review/reject", dict(key, submitted=sub_rj - 1))[0],
      409)
st, rj = rowpost("/admin/api/review/reject", key, note="no file")
check("Reject answers ok: off the board, the next best stands",
      (st, rj.get("message")), (200, "board row surf_test/0/0 rejected: off the board, next best 41000 ms stands"))
check("...the time is kept in its own tier, marked admin:rejected; the live slot is the recorded 41000",
      q(m, "SELECT tier, millis, replay_id > 0, marks FROM runs WHERE player = 'rj0' ORDER BY tier"),
      [("ranked", 41000, 1, ""), ("ranked@!rej:%d" % sub_rj, 39000, 0, "in:changed admin:rejected")])
check("...review_seen records `reject` with the note",
      q(m, "SELECT decision, note FROM review_seen WHERE player = 'rj0'"), [("reject", "no file")])
check("...the public board shows the 41000, and the queue lists nothing of rj0", (board_ms("rj0"), "rj0" in names()),
      ([41000], False))
xr = c.get("/admin/api/review/rejected").get_json()
check("...the rejected list shows it, kept, with its note",
      [(r["player"], r["millis"], r["kept"], r["note"]) for r in xr["rows"]], [("rj0", 39000, True, "no file")])
check("a second Reject of that time is stale (409)", rowpost("/admin/api/review/reject", key)[0], 409)
rkey = dict(key, submitted=q(m, "SELECT submitted FROM runs WHERE player = 'rj0' AND tier = 'ranked'")[0][0])
check("a recorded time is not this route's: its run page's Reject is", rowpost("/admin/api/review/reject", rkey),
      (400, {"ok": False, "error": "that time has a recording: reject it on its run page"}))
check("a run post naming a runid that starts with '!' is refused",
      post(m, "bang", 3000, 0, runid="!rej:%d" % sub_rj, status=True), 400)

# Nothing puts it back: each path, run on purpose.
snap = q(m, "SELECT * FROM runs WHERE player = 'rj0' ORDER BY tier")
rr = rid_of(m, "rj0", 41000)
conn = m.connect()
try:
    with conn:
        conn.execute("BEGIN IMMEDIATE")
        paths = (m.restage(conn, rr), m.restand(conn, rr), m.stage_counts(conn, rr))
        m._stage_refill(conn, conn.execute("SELECT * FROM runs WHERE player = 'rj0' AND tier = 'ranked'").fetchone(),
                        "ranked")
    paths += (m.restage_rejected(conn),)
finally:
    conn.close()
check("restage, restand, stage_counts, _stage_refill and restage_rejected leave it where it is",
      (q(m, "SELECT * FROM runs WHERE player = 'rj0' ORDER BY tier") == snap, paths[0], paths[1]),
      (True, (0, 0), "kept"))

# A stage time whose run's recording was rejected with no file behind it (bound 0) -- r2 #6 -- shares its runid
# with that recording: restage's restore, the hidden slot and rank_run all look at that runid.
RNB = "20261212-121212-3-p27510"
post(m, "nb", 450, P, leg=1, runid=RNB, inwhy="changed")
post(m, "nb", 5100, P, rec(m, "nb", 5100, RNB, P), runid=RNB, inwhy="changed")
rid_nb = rid_of(m, "nb", 51000)
db = sqlite3.connect(m.DB_PATH)
db.execute("UPDATE replays SET bound = 0 WHERE id = ?", (rid_nb,))
db.commit()
db.close()
check("control: rejecting that recording (bound 0) leaves its stage time ranked",
      (act(rid_nb, "reject"), q(m, "SELECT tier FROM runs WHERE player = 'nb' AND leg = 1")),
      ((200, True), [("ranked",)]))
row = [r for r in queue()["rows"] if r["name"] == "nb"]
check("r2 #6: that stage time is in the queue, as no recording (its run's rejected recording has no file)",
      [(r["norec"], r["leg"], r["rid"]) for r in row], [(True, 1, None)])
nkey = {k: row[0][k] for k in ("map", "track", "leg", "style", "player", "submitted")}
check("...and Reject takes it off", (rowpost("/admin/api/review/reject", nkey)[0],
                                     q(m, "SELECT tier, runid FROM runs WHERE player = 'nb' AND leg = 1")),
      (200, [("ranked@!rej:%d" % nkey["submitted"], RNB)]))
snap = q(m, "SELECT * FROM runs WHERE player = 'nb' AND leg = 1")
conn = m.connect()
try:
    with conn:
        conn.execute("BEGIN IMMEDIATE")
        counts = m.stage_counts(conn, rid_nb)
        restored = m.restage(conn, rid_nb)
finally:
    conn.close()
check("restage's restore (rows named @<runid>) and stage_counts do not see it",
      (restored, counts, q(m, "SELECT * FROM runs WHERE player = 'nb' AND leg = 1") == snap), ((0, 0), (0, 0, 0), True))
check("clearing the recording's reject does not bring it back", (act(rid_nb, "clear"),
      q(m, "SELECT * FROM runs WHERE player = 'nb' AND leg = 1") == snap), ((200, True), True))
db = sqlite3.connect(m.DB_PATH)
db.execute("UPDATE replays SET bound = 1 WHERE id = ?", (rid_nb,))
db.commit()
db.close()
check("a bound reject of the recording parks the run's stage rows, not this one",
      (act(rid_nb, "reject"), q(m, "SELECT * FROM runs WHERE player = 'nb' AND leg = 1") == snap), ((200, True), True))
post(m, "nb", 460, P, leg=1, runid=RNB, inwhy="changed")
check("...a re-post of that stage goes to the run's hidden slot; the rejected time stays",
      q(m, "SELECT tier, millis FROM runs WHERE player = 'nb' AND leg = 1 ORDER BY tier"),
      [("ranked@!rej:%d" % nkey["submitted"], 4500), ("ranked@" + RNB, 4600)])
db = sqlite3.connect(m.DB_PATH)
db.execute("UPDATE replays SET tier = 'community' WHERE id = ?", (rid_nb,))
db.execute("UPDATE runs SET tier = 'community' WHERE player = 'nb' AND leg = 0")
db.execute("DELETE FROM reviews WHERE replay_id = ?", (rid_nb,))
db.commit()
db.close()
verdict(m, rid_nb, "PASS")
conn = m.connect()
try:
    with conn:
        conn.execute("BEGIN IMMEDIATE")
        ranked = m.rank_run(conn, rid_nb, "test")
finally:
    conn.close()
check("rank_run of its run (community@<runid> / ^<runid> rows) does not move it",
      (ranked.startswith("ranked"), q(m, "SELECT tier FROM runs WHERE player = 'nb' AND leg = 1 AND tier LIKE"
                                         " 'ranked@!%'")), (True, [("ranked@!rej:%d" % nkey["submitted"],)]))

# accounts.ranked_now / ban_rows and boardarchive, on a copy of the database.
import accounts  # noqa: E402
import boardarchive  # noqa: E402
cp = os.path.join(HOMES[0], "copy.db")
src, dst = sqlite3.connect(m.DB_PATH), sqlite3.connect(cp)
src.backup(dst)
src.close()
dst.row_factory = sqlite3.Row
ban = accounts.ban_rows(dst, "rj0", True, m.TIERS_FOREIGN)
t_ban = [r[0] for r in dst.execute("SELECT tier FROM runs WHERE player = 'rj0' ORDER BY tier")]
accounts.ban_rows(dst, "rj0", False, m.TIERS_FOREIGN)
t_back = [r[0] for r in dst.execute("SELECT tier FROM runs WHERE player = 'rj0' ORDER BY tier")]
dst.commit()
check("ban_rows only adds and strips the banned: prefix",
      (t_ban, t_back), (["banned:ranked", "banned:ranked@!rej:%d" % sub_rj], ["ranked", "ranked@!rej:%d" % sub_rj]))
accounts.ranked_now(dst, m.TIERS_IMPORTED)
dst.commit()
check("ranked_now (an install's rows leave ranked) moves it to community@!rej:, on no board",
      [r[0] for r in dst.execute("SELECT tier FROM runs WHERE player = 'rj0' AND replay_id = 0")],
      ["community@!rej:%d" % sub_rj])
dst.close()
cp2 = os.path.join(HOMES[0], "copy2.db")
src, dst = sqlite3.connect(m.DB_PATH), sqlite3.connect(cp2)
src.backup(dst)
src.close()
dst.close()
arch = (boardarchive.main(["--db", cp2, "archive", "--map", "surf_test", "--label", "t", "--apply"]),
        q_tiers := [r[0] for r in sqlite3.connect(cp2).execute("SELECT tier FROM runs WHERE player = 'rj0' ORDER BY tier")])
rest = boardarchive.main(["--db", cp2, "restore", "--map", "surf_test", "--label", "t", "--apply"])
check("boardarchive archives it with its map and restores it to its own tier",
      (arch, rest, [r[0] for r in sqlite3.connect(cp2).execute("SELECT tier FROM runs WHERE player = 'rj0'"
                                                               " ORDER BY tier")]),
      ((0, ["mode:t:ranked", "mode:t:ranked@!rej:%d" % sub_rj]), 0, ["ranked", "ranked@!rej:%d" % sub_rj]))
check("...and its stage-mismatch report does not name a rejected time with no recording",
      [k for k in boardarchive.stage_mismatch(sqlite3.connect(cp2), "surf_test")[0] if k[2].startswith("!")], [])

# Undo.
st, rj = rowpost("/admin/api/review/unreject", key)
check("Undo answers ok: back on the board (it is faster than the live 41000)",
      (st, rj.get("message")), (200, "board row surf_test/0/0: reject undone, back on the board"))
check("...the board shows it, its mark is gone, review_seen's reject is deleted, and it is in the queue again",
      (board_ms("rj0"), q(m, "SELECT marks FROM runs WHERE player = 'rj0' AND tier = 'ranked'"),
       q(m, "SELECT COUNT(*) FROM review_seen WHERE player = 'rj0'"), "rj0" in names()),
      ([39000], [("in:changed",)], [(0,)], True))
check("a second Undo is stale (409)", rowpost("/admin/api/review/unreject", key)[0], 409)
check("Reject again, a faster time with no recording arrives, then Undo: it waits aside behind that time",
      (rowpost("/admin/api/review/reject", key)[0], post(m, "rj0", 3800, P, runid="rrj0c", inwhy="changed")["ok"],
       rowpost("/admin/api/review/unreject", key)[1].get("message"),
       q(m, "SELECT tier, millis FROM runs WHERE player = 'rj0' AND replay_id = 0 ORDER BY tier")),
      (200, True, "board row surf_test/0/0: reject undone, set aside behind a faster time",
       [("ranked", 38000), ("ranked^rrj0b", 39000)]))
check("...the later time is a new row, in the queue", [r["millis"] for r in queue()["rows"] if r["name"] == "rj0"],
      [38000])

# The lobby's race finishes (mode boards): `why=` kept for the admin.
import tournament_rules as TR2  # noqa: E402
import time as _time  # noqa: E402
db = sqlite3.connect(m.DB_PATH)
db.execute("INSERT INTO lobbies (node, map, players, maxplayers, addr, name, last_seen, race, race_capable)"
           " VALUES ('p27599', 'bhop_rt', 0, 8, '127.0.0.1:27599', 'L', ?, 'goldsrc250', 1)", (int(_time.time()),))
db.commit()
db.close()
SLOWP, CLEANP = "b" * 32, "c" * 32


def race(player, ticks, **kw):
    form = dict(key="testkey", node="p27599", map="bhop_rt", race="goldsrc250", player=player,
                name={SLOWP: "Rslow", CLEANP: "Rclean"}[player], ticks=str(ticks))
    form.update(kw)
    r = m.app.test_client().post("/api/race-finish", data=form, environ_base={"REMOTE_ADDR": "127.0.0.1"})
    return r.status_code, r.get_data()


def race_board():
    conn = m.connect()
    try:
        return m.lobbyrace.board(conn, "goldsrc250", "bhop_rt", 0, 0)
    finally:
        conn.close()


def race_admin():
    return [(r["race"], r["map"], r["name"], r["millis"], r["marks"], r["pos"])
            for r in c.get("/admin/api/review/race").get_json()["rows"]]


check("a race finish with why=slowclock and a clean one: the same answer (204, empty)",
      (race(SLOWP, 2500, why="slowclock"), race(CLEANP, 2600)), ((204, b""), (204, b"")))
check("...the mode board lists both with the same keys (name, time)",
      race_board(), [{"name": "Rslow", "millis": 10000}, {"name": "Rclean", "millis": 10400}])
check("...the admin review page lists the marked one", race_admin(),
      [("goldsrc250", "bhop_rt", "Rslow", 10000, "slowclock", 1)])
check("...not for a logged-out caller", m.app.test_client().get("/admin/api/review/race").status_code, 401)
check("a slower marked finish changes nothing; a better clean one clears the marks",
      (race(SLOWP, 2550, why="bank")[0], race_admin(), race(SLOWP, 2400)[0], race_admin()),
      (204, [("goldsrc250", "bhop_rt", "Rslow", 10000, "slowclock", 1)], 204, []))
check("a better marked one is listed with its words (unknown as other)",
      (race(SLOWP, 2300, why="nomap,zzz")[0], race_admin()), (204, [("goldsrc250", "bhop_rt", "Rslow", 9200,
                                                                     "nomap other", 1)]))
db = sqlite3.connect(m.DB_PATH)
db.execute("UPDATE lobby_race_bests SET millis = 9000, achieved = achieved + 7 WHERE player = ?", (SLOWP,))
db.commit()
db.close()
check("a best an older generation's store replaced (its own `achieved`) carries none of the old marks",
      race_admin(), [])
check("why_of: the lobby's words, sorted; others 'other'; bounded; the tournament's word list",
      (m.lobbyrace.why_of("slowclock,zzz,bank"), m.lobbyrace.why_of(""), m.lobbyrace.why_of("x," * 99),
       m.lobbyrace.WHY_WORDS == TR2.SCORE_WHY), ("bank other slowclock", "", "other", True))

# Schema: review_seen and runs_review are a hand step on the live DB; with both there, migrate writes nothing.
conn = sqlite3.connect(m.DB_PATH)
try:
    conn.execute("PRAGMA query_only=1")
    m.review_seen_schema(conn)
    m.replays_inev(conn)
    ok = True
except sqlite3.Error as exc:
    ok = str(exc)
finally:
    conn.close()
check("with review_seen, runs_review and replays.inev present, the schema steps write nothing (query_only)", ok, True)
conn = sqlite3.connect(m.DB_PATH)
try:
    v0 = conn.execute("PRAGMA schema_version").fetchone()[0]
    m.lobbyrace.schema(conn)
    m.review_seen_schema(conn)
    m.replays_inev(conn)
    v1 = conn.execute("PRAGMA schema_version").fetchone()[0]
    sql = [r[0] for r in conn.execute("SELECT sql FROM sqlite_master WHERE name IN ('review_seen', 'lobby_race_marks')"
                                      " ORDER BY name")]
finally:
    conn.close()
check("...and with lobby_race_marks there too, a start changes no schema (lobbyrace.schema included)", v1, v0)
check("...each table is the hand step's DDL (surfd.REVIEW_SEEN_SQL, lobbyrace.MARKS_SQL)",
      sql, [m.lobbyrace.MARKS_SQL.replace(" IF NOT EXISTS", ""), m.REVIEW_SEEN_SQL.replace(" IF NOT EXISTS", "")])
try:
    q(m, "INSERT INTO review_seen (map, track, leg, style, player, submitted, decision, at)"
         " VALUES ('x', 0, 0, 'clean', 'p', 1, 'maybe', 1)")
    bad = "stored"
except sqlite3.IntegrityError:
    bad = "refused"
check("review_seen.decision is 'seen' or 'reject' only", bad, "refused")
fresh_db = os.path.join(HOMES[0], "bare.db")
conn = sqlite3.connect(fresh_db)
conn.executescript("CREATE TABLE runs (tier TEXT, marks TEXT, submitted INTEGER);"
                   "CREATE TABLE lobbies (node TEXT); CREATE TABLE assignments (node TEXT);")
m.review_seen_schema(conn)
m.lobbyrace.schema(conn)
check("...without them, they are created (a fresh or test database)",
      sorted(r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE name IN"
                                        " ('review_seen', 'runs_review', 'lobby_race_marks')")),
      ["lobby_race_marks", "review_seen", "runs_review"])
conn.close()

# r2 #1 and #2 at scale: synthetic board rows on their own map.
A.REVIEW_CACHE_SECONDS = 0
now = int(_time.time())
rid_clk = rid_of(m, "clk", 23000)        # approved on the run page: a current review
COLS = "map, track, leg, tier, style, player, name, ticks, tickrate, millis, flags, node, runid, submitted, replay_id, marks"
INS = "INSERT INTO runs (" + COLS + ") VALUES ('surf_syn', 0, 0, 'ranked', 'clean', ?, ?, 1, 100, ?, 0, 'p', '', ?, ?, ?)"
db = sqlite3.connect(m.DB_PATH)
db.executemany(INS, [("old%d" % i, "old%d" % i, 50000 + i, 1000 + i, 0, "in:changed") for i in range(5)])
db.executemany(INS, [("apr%d" % i, "apr%d" % i, 60000 + i, now + 10000 + i, rid_clk, "in:changed")
                     for i in range(2000)])
db.commit()
db.close()
newest = q(m, "SELECT COUNT(*) FROM (SELECT replay_id FROM runs WHERE tier = 'ranked' AND marks <> ''"
              " ORDER BY submitted DESC LIMIT ?) WHERE replay_id = ?", (A.REVIEW_SCAN, rid_clk))[0][0]
j = queue()
check("r2 #1 control: the newest REVIEW_SCAN marked ranked rows are all approved on the run page", newest,
      A.REVIEW_SCAN)
check("r2 #1: 5 older open rows behind 2000 newer approved ones are listed, and counted",
      (sorted(r["name"] for r in j["rows"] if r["map"] == "surf_syn"), j["more"],
       c.get("/admin/api/review/count").get_json()["open"] == j["open"]),
      (["old0", "old1", "old2", "old3", "old4"], False, True))
db = sqlite3.connect(m.DB_PATH)
db.execute("DELETE FROM runs WHERE map = 'surf_syn' AND player LIKE 'apr%'")
# The reviewer's mix of rows the queue skips, newer than everything: admin-ranked, looked at (review_seen), and
# approved on the run page.
db.executemany(INS, ((("skp%d" % i, "skp%d" % i, 70000 + i % 5000, now + 20000 + i,
                       rid_clk if i % 3 == 2 else 0, "in:changed admin:ranked" if i % 3 == 0 else "in:changed")
                      for i in range(120000))))
db.executemany("INSERT INTO review_seen (map, track, leg, style, player, submitted, decision, note, at)"
               " VALUES ('surf_syn', 0, 0, 'clean', ?, ?, 'seen', '', 1)",
               (("skp%d" % i, now + 20000 + i) for i in range(1, 120000, 3)))
db.commit()
db.close()


def walk(limit=40):
    t0 = _time.time()
    r1, r2 = c.get("/admin/api/review"), c.get("/admin/api/review/count")
    j = r1.get_json()
    pages, got, nxt, partial = 1, [r["name"] for r in j["rows"] if r["map"] == "surf_syn"], j.get("next"), j["partial"]
    while nxt and pages < limit:
        jn = queue(before=nxt)
        got += [r["name"] for r in jn["rows"] if r["map"] == "surf_syn"]
        nxt, pages, partial = jn["next"], pages + 1, partial or jn["partial"]
    print("  (120k skipped rows, %d steps a page: %d pages, %.1f s)" % (A.REVIEW_SQL_STEPS, pages, _time.time() - t0))
    return r1.status_code, r2.status_code, sorted(got), nxt, pages, partial


st = walk()
check("r2 #2: 120k skipped marked rows newer than everything: the queue and the count answer, and the pages reach"
      " the 5 older open rows", (st[0], st[1], st[2], st[3]), (200, 200, ["old0", "old1", "old2", "old3", "old4"], None))
A.REVIEW_SQL_STEPS, steps = 400000, A.REVIEW_SQL_STEPS
st = walk()
A.REVIEW_SQL_STEPS = steps
check("...with a tenth of the budget each page stops early (partial) and says where to go on; the pages still reach"
      " them", (st[0], st[1], st[2], st[3], st[4] > 2, st[5]),
      (200, 200, ["old0", "old1", "old2", "old3", "old4"], None, True, True))
db = sqlite3.connect(m.DB_PATH)
db.execute("DELETE FROM runs WHERE map = 'surf_syn'")
db.commit()
db.close()

# r3 #2 (the reviewer's reread.py, page size 5): the newest page holds 5 slow marked times (outside each top 10);
# the next 4 marked times are world records. The browser keeps each page's one reply and shows 3 rows at a time.
base = now + 500000
db = sqlite3.connect(m.DB_PATH)
INS = "INSERT INTO runs (" + COLS + ") VALUES (?, 0, 0, 'ranked', 'clean', ?, ?, 1, 100, ?, 0, 'p', '', ?, 0, ?)"
for i in range(6):
    db.executemany(INS, [("rr_a%d" % i, "rrf%d_%d" % (i, k), "rrf", 100 + k, 1000, "") for k in range(12)])
    db.execute(INS, ("rr_a%d" % i, "rrslow%d" % i, "rrslow%d" % i, 5000, base - i if i < 5 else base - 1000,
                     "in:changed"))
for i in range(4):
    db.execute(INS, ("rr_b%d" % i, "rrwr%d" % i, "rrwr%d" % i, 100, base - 5 - i, "in:changed"))
db.commit()
db.close()
RR = {"rrslow%d" % i for i in range(6)} | {"rrwr%d" % i for i in range(4)}
A.REVIEW_SCAN, A.RUNS_PAGE, scan, rp = 5, 3, A.REVIEW_SCAN, A.RUNS_PAGE
j1 = queue()
shown = j1["rows"][:j1["limit"]]
check("r3 #2 control: page 1 is the 5 slow times, in one reply", (names(j1), j1["limit"], bool(j1["next"])),
      (["rrslow%d" % i for i in range(5)], 3, True))
st = seen(row={k: shown[0][k] for k in ("map", "track", "leg", "style", "player", "submitted")})[0]
check("...after an Approve, a re-read of page 1 reaches a world record and sorts it first (an offset into it skips"
      " it)", (st, [(r["name"], r["pos"]) for r in queue()["rows"]][:1]), (200, [("rrwr0", 1)]))
got = [r["name"] for r in shown] + [r["name"] for r in j1["rows"][len(shown):]]   # Show more: the same reply
nxt, pages = j1["next"], 1
while nxt and pages < 200:
    jn = queue(before=nxt)
    got += [r["name"] for r in jn["rows"]]
    nxt, pages = jn["next"], pages + 1
got = [n for n in got if n in RR]
check("r3 #2: the browser's session lists every marked time once (the approved one before its Approve)",
      (sorted(got), len(got) == len(set(got)), nxt), (sorted(RR), True, None))
A.REVIEW_SCAN, A.RUNS_PAGE = scan, rp
page = open(os.path.join(HERE, "templates", "admin_review.html"), encoding="utf-8").read()
check("r3 #2/#3: the review page keeps each reply (no offset) and lists a recording split over two pages once",
      ('qs.set("offset"' in page, "items.slice(shown, shown + limit)" in page, "listed.has(x.rid)" in page),
      (False, True, True))
db = sqlite3.connect(m.DB_PATH)
db.execute("DELETE FROM runs WHERE map LIKE 'rr\\_%' ESCAPE '\\'")
db.commit()
db.close()



def js_parses(template):
    """`node --check` on a template's inline scripts (test_admin's js_parses); None without node."""
    import re
    import subprocess
    node = shutil.which("node")
    if not node:
        return None
    with open(os.path.join(HERE, "templates", template), encoding="utf-8") as f:
        src = f.read()
    js = "\n".join(re.sub(r"\{\{.*?\}\}", "null", re.sub(r"\{%.*?%\}", "", b))
                   for b in re.findall(r"<script>(.*?)</script>", src, re.S))
    fd, path = tempfile.mkstemp(suffix=".js")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(js)
        return subprocess.run([node, "--check", path], capture_output=True).returncode == 0
    finally:
        os.unlink(path)


for name in ("admin_review.html", "_admin_style.html", "_admin_marks.html", "admin_run.html", "admin_runs.html",
             "admin_board.html", "admin_top10.html"):
    ok = js_parses(name)
    if ok is None:
        print("skip the %s script parses: no node on PATH" % name)
    else:
        check("the %s script parses" % name, ok, True)

for h in HOMES:
    shutil.rmtree(h, ignore_errors=True)
print("%d failed" % len(FAILED))
sys.exit(1 if FAILED else 0)
