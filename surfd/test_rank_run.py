#!/usr/bin/env python3
"""P2177: admin's Rank (surfd.rank_run) moves a community run to the ranked board, marked, through restand and
_stage_move; it refuses rejected, TAS, already-ranked and (ranked means linked) unlinked runs. python3 test_rank_run.py"""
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


def rank(m, rid):
    db = m.connect()
    try:
        db.execute("BEGIN IMMEDIATE")
        try:
            out = m.rank_run(db, rid)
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
post(m, "chg", 900, P, leg=2, runid="rchg")                                          # its stage row
post(m, "fast", 2000, 0, rec(m, "fast", 2000, "rfast", 0))
post(m, "fast", 2500, P, rec(m, "fast", 2500, "rfast2", P, prof="changed"), runid="rfast2")
post(m, "acc", 3000, P, rec(m, "acc", 3000, "racc", P, prof="m_accel"))
post(m, "rej", 3100, P, rec(m, "rej", 3100, "rrej", P, prof="changed"))
post(m, "tas", 3200, m.TF_TAS, rec(m, "tas", 3200, "rtas", m.TF_TAS))
check("fixture: the TF_NOPROFILE runs with no posted reason are on community",
      q(m, "SELECT player, leg, marks FROM runs WHERE tier='community' AND style='clean' ORDER BY player, leg"),
      [("acc", 0, "in:m_accel"), ("chg", 0, "in:changed"), ("chg", 2, "in:?"), ("fast", 0, "in:changed"),
       ("rej", 0, "in:changed")])

check("rank moves chg and its stage row", rank(m, rid_of(m, "chg", 33540)), "ranked, board row moved, 1 stage row moved")
rows = {(p, t, leg): mk for p, t, leg, mk in q(m, "SELECT player, tier, leg, marks FROM runs")}
check("...ranked, marked with its reason and the admin's", rows.get(("chg", "ranked", 0)), "in:changed admin:ranked")
check("...its stage row too", rows.get(("chg", "ranked", 2)), "in:changed admin:ranked")
check("...and neither stays on community", (("chg", "community", 0) in rows, ("chg", "community", 2) in rows),
      (False, False))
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
post(m, "guid", 3300, P, rec(m, "guid", 3300, "rguid", P, prof="changed"))
m.RANKED_LINKED = True
check("ranked means linked: an install's run is refused", rank(m, rid_of(m, "guid", 33000)),
      "refused: ranked rows are accounts': this run is an unlinked install's")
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
