#!/usr/bin/env python3
"""P2177: admin's Rank (surfd.rank_run) moves a community run to the ranked board, marked, through restand and
_stage_move; it refuses rejected, TAS, already-ranked and (ranked means linked) unlinked runs; since P2292 slow motion
and cursor input are the admin's call too. python3 test_rank_run.py"""
import hashlib
import importlib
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
PW = "rank rank rank"


def check(name, got, want):
    ok = got == want
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else ": got %r, want %r" % (got, want)))
    if not ok:
        FAILED.append(name)


def fresh():
    home = tempfile.mkdtemp(prefix="surfd-rank-")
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
    return importlib.import_module("surfd")


def rec(m, player, ticks, runid, flags, prof="ok"):
    leaf = "%07d_%s_run.rec" % (ticks, hashlib.sha256(player.encode()).hexdigest()[:8])
    d = os.path.join(m.RUNS_DIR, "surf_test", "main")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, leaf), "w", newline="\n") as fh:
        fh.write("FTESURF-REC 9\nmap surf_test\ntrack 0\nleg 0\nowner %s\nrunid %s\ntickrate 0.01\nclock counted\n"
                 "flags %-10d\ninprof ok 15 1 0 0 3\nbegin\nprof %s\nend %d 0 0 0 0 0 0 0 0 0 1\n"
                 % (player, runid, flags, prof, ticks))
    return leaf


def post(m, player, ticks, flags, leaf=None, runid=None, **kw):
    form = dict(key="testkey", map="surf_test", track="0", leg="0", player=player, name=player, ticks=str(ticks),
                tickrate="100", flags=str(flags), node="p27510", runid=runid or "r" + player)
    if leaf:
        form["rec"] = leaf
    # P2292: these rank now; the fixture files them held, as a pre-P2292 surfd did (a lobby may ask for a lower tier)
    if flags & (m.TF_NOPROFILE | m.TF_NOCOUNTS | m.TF_SLOWCLOCK):
        form["tier"] = "community"
    form.update({k: str(v) for k, v in kw.items()})
    r = m.app.test_client().post("/api/run", data=form, environ_base={"REMOTE_ADDR": "127.0.0.1"})
    return r.get_json() if r.status_code == 200 else r.status_code


def q(m, sql, args=()):
    c = sqlite3.connect(m.DB_PATH)
    try:
        return [tuple(r) for r in c.execute(sql, args).fetchall()]
    finally:
        c.close()


def rid_of(m, player, ms):
    return q(m, "SELECT id FROM replays WHERE player=? AND millis=?", (player, ms))[0][0]


def verdict(m, rid, word, at=None):
    db = sqlite3.connect(m.DB_PATH)
    sub = db.execute("SELECT submitted FROM replays WHERE id=?", (rid,)).fetchone()[0]
    db.execute("INSERT INTO verdicts (replay_id, verdict, reason, ticks, engine, progs, at) VALUES (?, ?, 'r', -1,"
               " 'e', 'p', ?)", (rid, word, sub + 1 if at is None else at))
    db.commit()
    db.close()


def rank(m, rid, **kw):
    db = m.connect()
    try:
        db.execute("BEGIN IMMEDIATE")
        try:
            out = m.rank_run(db, rid, **kw)
        except ValueError as exc:
            db.execute("ROLLBACK")
            return "refused: %s" % exc
        db.execute("COMMIT")
        return out
    finally:
        db.close()


m = fresh()
P = m.TF_NOPROFILE
post(m, "chg", 3354, P, rec(m, "chg", 3354, "rchg", P, prof="changed"))            # no inwhy: an older lobby
post(m, "chg", 900, P, leg=2, runid="rchg", inwhy="changed")                         # its stage, same reason
post(m, "chg", 800, P | m.TF_NOCOUNTS, leg=3, runid="rchg", inwhy="changed")         # a hole of its own: stays
post(m, "chg", 700, P, leg=4, runid="rchg", inwhy="m_accel")                         # its own banned reason: stays
post(m, "chg", 600, P, leg=5, runid="rchg", inwhy="changed")                         # filed before marks: stays (in:?)
post(m, "chg", 500, P, leg=6, runid="rchg", inwhy="changed")                         # set aside (^runid): moves
post(m, "chg", 990, P, leg=7, runid="rchg", inwhy="changed")                         # a faster ranked time stands
post(m, "chg", 950, 0, leg=7, runid="rother")
post(m, "chg", 4000, P, rec(m, "chg", 4000, "rchg2", P, prof="changed"), runid="rchg2")   # a slower community run
post(m, "fast", 2000, 0, rec(m, "fast", 2000, "rfast", 0))
post(m, "fast", 2500, P, rec(m, "fast", 2500, "rfast2", P, prof="changed"), runid="rfast2")
post(m, "acc", 3000, P, rec(m, "acc", 3000, "racc", P, prof="m_accel"))
post(m, "rej", 3100, P, rec(m, "rej", 3100, "rrej", P, prof="changed"))
post(m, "tas", 3200, m.TF_TAS, rec(m, "tas", 3200, "rtas", m.TF_TAS))
post(m, "slo", 3250, m.TF_SLOWCLOCK, rec(m, "slo", 3250, "rslo", m.TF_SLOWCLOCK))
post(m, "hld", 3260, P, rec(m, "hld", 3260, "rhld", P, prof="changed"))
# a stage row parked behind a reject on another recording of the run (surfd's `community@<runid>`)
db = sqlite3.connect(m.DB_PATH)
db.execute("UPDATE runs SET tier = 'community@rchg' WHERE player='chg' AND leg=2")
db.execute("UPDATE runs SET marks = '' WHERE player='chg' AND leg=5")
db.execute("UPDATE runs SET tier = 'community^rchg' WHERE player='chg' AND leg=6")
db.commit()
db.close()
for who, ms in (("chg", 33540), ("fast", 25000), ("acc", 30000), ("rej", 31000), ("tas", 32000), ("slo", 32500)):
    verdict(m, rid_of(m, who, ms), "PASS")
verdict(m, rid_of(m, "hld", 32600), "HOLD")
check("fixture: the TF_NOPROFILE runs with no posted reason are on community",
      q(m, "SELECT player, tier, leg, marks FROM runs WHERE tier LIKE 'community%' AND style='clean' AND player='chg'"
           " ORDER BY leg"),
      [("chg", "community", 0, "in:changed"), ("chg", "community@rchg", 2, "in:changed"),
       ("chg", "community", 3, "nocounts in:changed"), ("chg", "community", 4, "in:m_accel"),
       ("chg", "community", 5, ""), ("chg", "community^rchg", 6, "in:changed"), ("chg", "community", 7, "in:changed")])

check("rank moves chg, its parked and set-aside stage rows; keeps three; drops one behind a faster time",
      rank(m, rid_of(m, "chg", 33540)), "ranked, board row moved, 2 stage rows moved, 2 kept for their own reasons, "
      "1 kept: no reason recorded, 1 dropped behind a faster ranked time")
rows = {(t, leg): (ms, mk) for t, leg, ms, mk in q(m, "SELECT tier, leg, millis, marks FROM runs WHERE player='chg'")}
check("...ranked, marked with its reason and the admin's", rows.get(("ranked", 0)), (33540, "in:changed admin:ranked"))
check("...the parked stage row is parked on ranked, with its own marks", rows.get(("ranked@rchg", 2)),
      (9000, "in:changed admin:ranked"))
check("...the stage rows with their own reasons stay, unchanged",
      (rows.get(("community", 3)), rows.get(("community", 4))), ((8000, "nocounts in:changed"), (7000, "in:m_accel")))
check("...the one filed before marks stays: its reason is unknown", rows.get(("community", 5)), (6000, ""))
check("...the set-aside one is set aside on ranked", rows.get(("ranked^rchg", 6)), (5000, "in:changed admin:ranked"))
check("...the one behind a faster ranked time is gone", (rows.get(("community", 7)), rows.get(("ranked", 7))),
      (None, (9500, "")))
check("...and its slower community run now stands there", rows.get(("community", 0)), (40000, "in:changed"))
check("a slower run: the faster ranked time stands", rank(m, rid_of(m, "fast", 25000)),
      "ranked, board row kept, 0 stage rows moved")
check("...and its community row is gone", q(m, "SELECT tier, millis FROM runs WHERE player='fast' ORDER BY tier"),
      [("ranked", 20000)])
check("an admin may rank a banned-setting run by hand (marked)", rank(m, rid_of(m, "acc", 30000)),
      "ranked, board row moved, 0 stage rows moved")
check("...its marks say so", q(m, "SELECT marks FROM runs WHERE player='acc'"), [("in:m_accel admin:ranked",)])
check("ranking it twice is refused", rank(m, rid_of(m, "acc", 30000)),
      "refused: only a community run moves (this one is ranked clean)")
db = sqlite3.connect(m.DB_PATH)
db.execute("INSERT INTO reviews (replay_id, decision, note, at) VALUES (?, 'reject', '', ?)",
           (rid_of(m, "rej", 31000), 2000000000))
db.commit()
db.close()
check("a rejected run is refused", rank(m, rid_of(m, "rej", 31000)), "refused: rejected: clear the reject first")
check("a TAS run is refused", rank(m, rid_of(m, "tas", 32000)), "refused: only a community run moves (this one is community tas)")
check("P2292: an admin may rank slow motion by hand", rank(m, rid_of(m, "slo", 32500)),
      "ranked, board row moved, 0 stage rows moved")
check("...marked so", q(m, "SELECT tier, marks FROM runs WHERE player='slo'"), [("ranked", "slowclock admin:ranked")])
post(m, "cur", 3255, m.TF_NOCOUNTS, rec(m, "cur", 3255, "rcur", m.TF_NOCOUNTS))
verdict(m, rid_of(m, "cur", 32550), "PASS")
check("P2292: ...and cursor-mode input", rank(m, rid_of(m, "cur", 32550)), "ranked, board row moved, 0 stage rows moved")
post(m, "bnk", 3256, m.TF_BANKTAINT | m.TF_SEGMENT, rec(m, "bnk", 3256, "rbnk", m.TF_BANKTAINT | m.TF_SEGMENT))
check("control: an inherited effect is never filed at all", q(m, "SELECT COUNT(*) FROM replays WHERE player='bnk'"),
      [(0,)])
check("a held replay is refused until approved", rank(m, rid_of(m, "hld", 32600)),
      "refused: the replay check says HOLD: watch it and Approve first")
db = sqlite3.connect(m.DB_PATH)
db.execute("INSERT INTO reviews (replay_id, decision, note, at) VALUES (?, 'approve', '', ?)",
           (rid_of(m, "hld", 32600), 2000000000))
db.commit()
db.close()
check("...and ranks once approved", rank(m, rid_of(m, "hld", 32600)), "ranked, board row moved, 0 stage rows moved")
post(m, "old", 3280, P, rec(m, "old", 3280, "rold", P, prof="changed"))
verdict(m, rid_of(m, "old", 32800), "PASS", at=1000)      # a verdict and an approve on an earlier submission
db = sqlite3.connect(m.DB_PATH)
db.execute("INSERT INTO reviews (replay_id, decision, note, at) VALUES (?, 'approve', '', 1000)", (rid_of(m, "old", 32800),))
db.commit()
db.close()
check("a stale PASS or Approve does not count for new evidence", rank(m, rid_of(m, "old", 32800)),
      "refused: not checked yet: wait for the replay check, or watch it and Approve first")
post(m, "unk", 3290, P, rec(m, "unk", 3290, "runk", P, prof="changed"))
post(m, "unk", 400, P, leg=2, runid="runk")                                          # an older lobby's stage post
db = sqlite3.connect(m.DB_PATH)
db.execute("UPDATE runs SET marks = '' WHERE player='unk' AND leg=2")
db.commit()
db.close()
verdict(m, rid_of(m, "unk", 32900), "PASS")
check("the admin's second confirm moves a stage row with no recorded reason", rank(m, rid_of(m, "unk", 32900),
      unknown_stages=True), "ranked, board row moved, 1 stage row moved")
check("...marked as unknown", q(m, "SELECT tier, marks FROM runs WHERE player='unk' AND leg=2"),
      [("ranked", "in:? admin:ranked")])
post(m, "new", 3270, P, rec(m, "new", 3270, "rnew", P, prof="changed"))
check("a run the replay check has not seen is refused", rank(m, rid_of(m, "new", 32700)),
      "refused: not checked yet: wait for the replay check, or watch it and Approve first")
verdict(m, rid_of(m, "new", 32700), "REFUSE")
check("...so is one the checker could not replay (parks and saves can bring that about)",
      rank(m, rid_of(m, "new", 32700)), "refused: the replay check says REFUSE: watch it and Approve first")
verdict(m, rid_of(m, "new", 32700), "HOLD", at=1000)      # a HOLD from before its submission: stale
verdict(m, rid_of(m, "new", 32700), "PASS")
check("...a stale HOLD does not count; the current PASS does", rank(m, rid_of(m, "new", 32700)),
      "ranked, board row moved, 0 stage rows moved")
post(m, "guid", 3300, P, rec(m, "guid", 3300, "rguid", P, prof="changed"))
verdict(m, rid_of(m, "guid", 33000), "PASS")
db = sqlite3.connect(m.DB_PATH)                            # a SteamID-shaped player with no accounts row
db.execute("INSERT INTO replays (map, map_dir, track, leg, leaf, tier, style, player, name, ticks, tickrate, millis,"
           " flags, node, submitted, runid, kind) SELECT map, map_dir, track, leg, 'x' || leaf, tier, style,"
           " '76561198000000099', name, ticks, tickrate, millis + 1, flags, node, submitted, runid, kind FROM replays"
           " WHERE player = 'guid'")
db.commit()
db.close()
verdict(m, rid_of(m, "76561198000000099", 33001), "PASS")
m.RANKED_LINKED = True
check("ranked means linked: a SteamID with no account is refused too", rank(m, rid_of(m, "76561198000000099", 33001)),
      "refused: ranked rows are accounts': this run is not an account's")
check("ranked means linked: a run that is no account's is refused", rank(m, rid_of(m, "guid", 33000)),
      "refused: ranked rows are accounts': this run is not an account's")
m.RANKED_LINKED = False

# The admin route: login, csrf, the action, its reply.
c = m.app.test_client()
page = c.get("/admin/login").get_data(as_text=True)
csrf = page.split('name="csrf" value="')[1].split('"')[0]
check("admin login", c.post("/admin/login", data={"csrf": csrf, "password": PW}).status_code, 302)
csrf = c.get("/admin/runs").get_data(as_text=True).split('name="csrf" value="')[1].split('"')[0]
rid = rid_of(m, "guid", 33000)
sub = q(m, "SELECT submitted FROM replays WHERE id=?", (rid,))[0][0]
r = c.post("/admin/api/review", data={"csrf": csrf, "rid": str(rid), "action": "rank", "submitted": str(sub)})
check("POST action=rank answers ok", (r.status_code, (r.get_json() or {}).get("ok")), (200, True))
check("...and the run is ranked", q(m, "SELECT tier, marks FROM runs WHERE player='guid'"),
      [("ranked", "in:changed admin:ranked")])
r = c.post("/admin/api/review", data={"csrf": csrf, "rid": str(rid), "action": "rank", "submitted": str(sub)})
check("...a second rank is an admin error, not a 500", (r.status_code, (r.get_json() or {}).get("ok")), (400, False))

for h in HOMES:
    shutil.rmtree(h, ignore_errors=True)
print("%d failed" % len(FAILED))
sys.exit(1 if FAILED else 0)
