#!/usr/bin/env python3
"""P2177: marks_backfill.py moves the community runs whose holes are now checking gaps onto the ranked board, marks
them, and leaves banned input, unknown reasons and TAS where they are. python3 test_marks_backfill.py"""
import contextlib
import hashlib
import importlib
import io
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


def check(name, got, want):
    ok = got == want
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else ": got %r, want %r" % (got, want)))
    if not ok:
        FAILED.append(name)


def fresh():
    home = tempfile.mkdtemp(prefix="surfd-marks-")
    HOMES.append(home)
    with open(os.path.join(home, "surfd.env"), "w") as fh:
        fh.write("SURFD_KEY=testkey\n")
    os.environ.update(SURFD_HOME=home, SURFD_DB=os.path.join(home, "t.db"), SURFD_ENV=os.path.join(home, "surfd.env"),
                      SURFD_RUNS=os.path.join(home, "runs"))
    os.makedirs(os.environ["SURFD_RUNS"])
    for k in ("SURFD_EVIDENCE", "SURFD_KEEP", "SURFD_PUBLIC_HOST", "SURFD_TRUSTED"):
        os.environ.pop(k, None)
    for name in ("surfd", "marks_backfill"):
        sys.modules.pop(name, None)
    return importlib.import_module("surfd")


def rec(m, player, ticks, runid, flags, inprof="ok", prof="ok", leg=0):
    """A minimal .rec carrying the header's and the finish's input verdicts (Patch 840)."""
    leaf = "%07d_%s_run.rec" % (ticks, hashlib.sha256(player.encode()).hexdigest()[:8])
    d = os.path.join(m.RUNS_DIR, "surf_test", m.leg_dir(0, leg))
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, leaf), "w", newline="\n") as fh:
        fh.write("FTESURF-REC 9\nmap surf_test\ntrack 0\nleg %d\nowner %s\nrunid %s\ntickrate 0.01\nclock counted\n"
                 "flags %-10d\ninprof %s 15 1 0 0 3\nbegin\nprof %s\nend %d 0 0 0 0 0 0 0 0 0 1\n"
                 % (leg, player, runid, flags, inprof, prof, ticks))
    return leaf


def post(m, player, ticks, flags, leaf=None, **kw):
    form = dict(key="testkey", map="surf_test", track="0", leg="0", player=player, name=player, ticks=str(ticks),
                tickrate="100", flags=str(flags), node="p27510", runid="r" + player)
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


def backfill(m, *argv):
    import marks_backfill as B
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        B.main(list(argv))
    return json.loads(out.getvalue())


m = fresh()
P, J = m.TF_NOPROFILE, m.TF_NOJOURNAL
old_rule = m.certifiable
# Files posted to the pre-P2177 surfd: every certification hole demoted, and no `inwhy`.
m.certifiable = lambda flags, inwhy=(): not (flags & (J | m.TF_NORULESET | P | m.TF_NOMAP | m.TF_NOCLOCK
                                                      | m.TF_NOCOUNTS | m.TF_SLOWCLOCK | m.TF_TAS | m.TF_BANKTAINT))
post(m, "chg", 3354, P, rec(m, "chg", 3354, "rchg", P, prof="changed"))
post(m, "acc", 3000, P, rec(m, "acc", 3000, "racc", P, inprof="m_accel", prof="m_accel"))
post(m, "pre", 3100, P, rec(m, "pre", 3100, "rpre", P))                  # a load's TF_NOPROFILE: no verdict says why
post(m, "jrn", 3200, J, rec(m, "jrn", 3200, "rjrn", J))
post(m, "fast", 2000, 0, rec(m, "fast", 2000, "rfast", 0))               # already ranked, faster
post(m, "fast", 2500, P, rec(m, "fast", 2500, "rfast2", P, prof="changed"), runid="rfast2")
post(m, "chg", 900, P, leg=2, runid="rchg")                              # the changed run's stage, community too
m.certifiable = old_rule
check("fixture: the old rule filed every hole on community",
      q(m, "SELECT player, leg FROM runs WHERE tier='community' ORDER BY player, leg"),
      [("acc", 0), ("chg", 0), ("chg", 2), ("fast", 0), ("jrn", 0), ("pre", 0)])

dry = backfill(m)
check("dry run moves nothing", q(m, "SELECT COUNT(*) FROM runs WHERE tier='ranked'"), [(1,)])
check("dry run lists the gap runs", sorted(p["name"] for p in dry["promote"]), ["chg", "fast", "jrn"])
check("...and what stays off", dry["kept_off"], ["in:?", "in:m_accel"])

done = backfill(m, "--apply")
check("apply: promoted 3, the stage row with them", (done["promoted"], done["stage_rows_moved"]), (3, 1))
rows = {(p, t, leg): (ms, mk) for p, t, leg, ms, mk in q(m, "SELECT player, tier, leg, millis, marks FROM runs")}
check("chg ranks, marked from its file's verdicts", rows.get(("chg", "ranked", 0)), (33540, "in:changed"))
check("...its stage row moved with it, marked", rows.get(("chg", "ranked", 2)), (9000, "in:changed"))
check("...and it left the community board", ("chg", "community", 0) in rows, False)
check("jrn ranks marked nojournal", rows.get(("jrn", "ranked", 0)), (32000, "nojournal"))
check("fast keeps its faster ranked time", rows.get(("fast", "ranked", 0)), (20000, ""))
check("...and its slower changed run no longer stands on community", ("fast", "community", 0) in rows, False)
check("acc stays off, marked m_accel", rows.get(("acc", "community", 0)), (30000, "in:m_accel"))
check("pre stays off: no verdict names a reason", rows.get(("pre", "community", 0)), (31000, "in:?"))
check("replays follow their boards",
      q(m, "SELECT player, tier, marks FROM replays ORDER BY player, millis"),
      [("acc", "community", "in:m_accel"), ("chg", "ranked", "in:changed"), ("fast", "ranked", ""),
       ("fast", "ranked", "in:changed"), ("jrn", "ranked", "nojournal"), ("pre", "community", "in:?")])
check("a second apply changes nothing", (backfill(m, "--apply")["promoted"], backfill(m)["marked"]), (0, 0))
check("the public board shows the marks",
      [(r["player"], r.get("marks")) for r in m.app.test_client().get(
          "/api/board?map=surf_test&track=0&leg=0&tier=ranked&style=clean").get_json()["rows"]],
      [("fast", None), ("jrn", "nojournal"), ("chg", "in:changed")])

for h in HOMES:
    shutil.rmtree(h, ignore_errors=True)
print("%d failed" % len(FAILED))
sys.exit(1 if FAILED else 0)
