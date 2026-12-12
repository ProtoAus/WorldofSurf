#!/usr/bin/env python3
"""P1699: a WOS top-10 main-course or bonus run whose evidence never arrived carries `noev` on the board rows
(the reason: receipt, view or journal), once the receipt reader's watermark has passed it.
P1879: the journal is required on every platform; runs from 21 Nov to the 0.1.72 upload fix carry `noevbug`
(a notice) instead; the Linux `plat` mark is independent of both; no row is ever dropped.
Since 7 Dec these are admin-only: board_rows(tags=True) (/admin/board) carries them, no public board does.

    python surfd/test_noev.py
"""
import atexit
import calendar
import importlib
import os
import re
import shutil
import sqlite3
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
os.environ.setdefault("SURFD_RANKED_LINKED", "0")
# P1879 review: its own harness, not test_board's, whose import runs that whole suite (and its migrate-race flake).
FAILS = []
_HOMES = []
atexit.register(lambda: [shutil.rmtree(h, ignore_errors=True) for h in _HOMES])


def check(what, ok, detail=""):
    print(("ok    " if ok else "FAIL  ") + what + (("  [%s]" % (detail,)) if detail and not ok else ""))
    if not ok:
        FAILS.append(what)


def eq(label, got, want):
    check(label, got == want, (got, want))


def fresh(key="testkey"):
    """surfd imported against a throwaway home, as test_board.fresh."""
    home = tempfile.mkdtemp(prefix="surfd-noev-")
    _HOMES.append(home)
    db = os.path.join(home, "test.db")
    with open(os.path.join(home, "surfd.env"), "w") as fh:
        fh.write("SURFD_KEY=%s\n" % key)
    os.environ.update(SURFD_HOME=home, SURFD_DB=db, SURFD_ENV=os.path.join(home, "surfd.env"),
                      SURFD_RUNS=os.path.join(home, "runs"))
    os.makedirs(os.environ["SURFD_RUNS"], exist_ok=True)
    for k in ("SURFD_EVIDENCE", "SURFD_KEEP", "SURFD_PUBLIC_HOST", "SURFD_TRUSTED"):
        os.environ.pop(k, None)
    sys.modules.pop("surfd", None)
    mod = importlib.import_module("surfd")
    mod._test_home, mod._test_db = home, db
    return mod


def submit(mod, key="testkey", **kw):
    form = {"key": key, "map": "surf_test", "track": "0", "leg": "0", "player": "alice", "name": "Alice",
            "ticks": "4108", "tickrate": "66.666667", "flags": "0", "node": "p27510", "runid": "r1"}
    form.update({k: str(v) for k, v in kw.items() if v is not None})
    resp = mod.app.test_client().post("/api/run", data=form, environ_base={"REMOTE_ADDR": "127.0.0.1"})
    return resp.get_json() if resp.status_code == 200 else "HTTP %d" % resp.status_code


def board(mod, **kw):
    """One board page with each run's tags: board_rows(tags=True), what /admin/board reads."""
    with mod.app.app_context():
        return {"rows": mod.board_rows(mod.get_db(), kw.get("map", "surf_test"), int(kw.get("track", 0)),
                                       int(kw.get("leg", 0)), kw.get("tier", "ranked"), kw.get("style", "clean"),
                                       int(kw.get("limit", mod.BOARD_LIMIT_DEF)), int(kw.get("offset", 0)),
                                       tags=True)}


def public(mod, **kw):
    """/api/board, what the game reads."""
    args = {"map": "surf_test"}
    args.update({k: str(v) for k, v in kw.items()})
    resp = mod.app.test_client().get("/api/board", query_string=args, environ_base={"REMOTE_ADDR": "127.0.0.1"})
    return resp.get_json() if resp.status_code == 200 else "HTTP %d" % resp.status_code


def sql(mod, query, args=()):
    conn = sqlite3.connect(mod._test_db)
    try:
        with conn:
            return conn.execute(query, args).fetchall()
    finally:
        conn.close()


def setup(mod):
    conn = sqlite3.connect(mod._test_db)
    try:
        conn.executescript(mod.RECEIPTS_SQL)
        mod.receipts_v8(conn)
        conn.execute("CREATE TABLE IF NOT EXISTS sweepmeta (k TEXT PRIMARY KEY, v)")
        conn.commit()
    finally:
        conn.close()


def receipt(mod, runid, angles="OK", journal="OK", ticks=-2):
    sql(mod, "INSERT INTO receipts (runid, map, pub, verdict, angles, reason, at, sig, signed_at, journal, ticks)"
             " VALUES (?, 'surf_test', ?, 'VALID', ?, '', 1, 1, 1, ?, ?)", (runid, "a" * 64, angles, journal, ticks))


def watermark(mod, v):
    sql(mod, "INSERT OR REPLACE INTO sweepmeta (k, v) VALUES ('receipts_through', ?)", (v,))


def marks(body):
    rows = body.get("rows", []) if isinstance(body, dict) else []
    return {r["player"]: r.get("noev") for r in rows}


T21 = calendar.timegm((2026, 11, 21, 0, 0, 0))      # NOEV_SINCE's default
T072 = calendar.timegm((2026, 11, 28, 5, 48, 0))    # 0.1.72 published (P1854's Windows upload fix)
T055 = calendar.timegm((2026, 11, 21, 10, 0, 18))   # 0.1.55 published (P1703: the journal is part of online play)
WHYS = ("receipt", "finish", "view", "journal")
HERE = os.path.dirname(os.path.abspath(__file__))


def tags(rows, by="player"):
    """{row: (noev, noevbug, plat)} with None for an absent key."""
    return {r[by]: (r.get("noev"), r.get("noevbug"), r.get("plat")) for r in rows}


def bare(rows, by="player"):
    """Rows without the two evidence keys: what the mark must never change."""
    return [{k: v for k, v in r.items() if k not in ("noev", "noevbug")} for r in rows]


def p1879_bands():
    mod = fresh()
    setup(mod)
    # ranks 1-10: each reason on Windows (w-) and Linux (l-), then a complete pair; 11 and 12 are never judged
    seed = [("w-%s" % w, None) for w in WHYS] + [("l-%s" % w, "1") for w in WHYS] \
        + [("w-ok", None), ("l-ok", "1"), ("l-r11", "1"), ("w-r12", None)]
    for i, (player, plat) in enumerate(seed):
        body = submit(mod, player=player, name=player.upper(), ticks=str(4000 + i * 100),
                                 runid="r-" + player, plat=plat)
        if not (isinstance(body, dict) and body.get("stored")):
            check("P1879 seed %s stored" % player, False, body)
    for i, (player, _plat) in enumerate(seed[:10]):
        why = player[2:]
        if why == "receipt":
            continue
        receipt(mod, "r-" + player, angles="" if why == "view" else "OK",
                journal="ABSENT" if why == "journal" else "OK",
                ticks=4000 + i * 100 + (7 if why == "finish" else 0))
    watermark(mod, 2000000000)
    players = [p for p, _ in seed]
    linux = {p: (1 if plat else None) for p, plat in seed}

    def page(**kw):
        return board(mod, limit="50", **kw)["rows"]

    mod.NOEV_ON = False
    off = page()
    eq("P1879 control: all 12 runs listed in time order with the switch off", [r["player"] for r in off], players)
    eq("P1879: the Linux tag with the switch off is plat 1 on every Linux row, ranks 11 included",
       {p: t[2] for p, t in tags(off).items()}, linux)
    eq("P1879 control: no evidence key with the switch off", {t[:2] for t in tags(off).values()}, {(None, None)})

    mod.NOEV_ON = True
    eq("P1879 review: the journal is required from 0.1.55 by default (SURFD_NOEV=1 alone)",
       mod.NOEV_JOURNAL_SINCE, T055)
    mod.NOEV_JOURNAL_SINCE = T21
    until = getattr(mod, "NOEV_BUGFIX_UNTIL", None)
    eq("P1879: the notice ends at the 0.1.72 release by default", until, T072)
    eq("P1879: NOEV_SINCE stays 21 Nov by default", mod.NOEV_SINCE, T21)
    want_reason = {p: (p[2:] if i < 8 else None) for i, p in enumerate(players)}
    bands = (("before 21 Nov", T21 - 1, None), ("21 Nov exactly", T21, "noevbug"),
             ("a second before 0.1.72", T072 - 1, "noevbug"), ("0.1.72 exactly", T072, "noev"),
             ("after 0.1.72", T072 + 86400, "noev"))
    for label, at, key in bands:
        sql(mod, "UPDATE runs SET submitted = ?", (at,))
        for tier in ("ranked", "combined"):
            mod.NOEV_ON = False
            control = page(tier=tier)
            mod.NOEV_ON = True
            rows = page(tier=tier)
            # review 1: "finish" is no upload loss, so it is `noev` in the notice band too
            lost = {p: key == "noevbug" and want_reason[p] != "finish" for p in players}
            want = {p: ((want_reason[p] if key and not lost[p] else None),
                        (want_reason[p] if lost[p] else None), linux[p]) for p in players}
            eq("P1879 %s, %s board: %s" % (label, tier, key or "nothing judged"), tags(rows), want)
            eq("P1879 %s, %s board: every run still listed, in order, nothing else changed" % (label, tier),
               (len(rows), bare(rows)), (len(players), control))
    # the public routes, with the same marked rows (the website's has no `player`; names are the players upper-cased)
    sql(mod, "UPDATE runs SET submitted = ?", (T072 - 1,))
    eq("control: the admin board has the notice, the reasons and the Linux tags here",
       sum(1 for t in tags(page()).values() if t != (None, None, None)), 10)
    resp = mod.app.test_client().get("/board/api/map", query_string={"map": "surf_test", "track": "0", "leg": "0",
                                                                     "style": "clean"})
    web = resp.get_json().get("rows", []) if resp.status_code == 200 else []
    eq("7 Dec: /board/api/map lists every run with no notice, reason or Linux tag",
       (len(web), set(tags(web, "name").values())), (len(players), {(None, None, None)}))
    for tier in ("ranked", "combined"):
        rows = public(mod, limit="50", tier=tier)["rows"]
        eq("7 Dec: /api/board (%s) lists every run with no notice, reason or Linux tag" % tier,
           ([r["player"] for r in rows if r.get("tr", "ranked") == "ranked"], set(tags(rows).values())),
           (players, {(None, None, None)}))
    return mod


def p1879_settings():
    names = ("SURFD_NOEV_SINCE", "SURFD_NOEV_BUGFIX_UNTIL", "SURFD_NOEV_JOURNAL_SINCE")
    saved = {k: os.environ.get(k) for k in names}
    try:
        os.environ.update({"SURFD_NOEV_SINCE": "1795000000", "SURFD_NOEV_BUGFIX_UNTIL": "1795900000",
                           "SURFD_NOEV_JOURNAL_SINCE": "1795255218"})
        mod = fresh()
        eq("P1879: SURFD_NOEV_SINCE / _BUGFIX_UNTIL / _JOURNAL_SINCE are read as epoch seconds",
           (mod.NOEV_SINCE, getattr(mod, "NOEV_BUGFIX_UNTIL", None), mod.NOEV_JOURNAL_SINCE),
           (1795000000, 1795900000, 1795255218))
        os.environ.update({"SURFD_NOEV_SINCE": "28 Nov", "SURFD_NOEV_BUGFIX_UNTIL": "-1",
                           "SURFD_NOEV_JOURNAL_SINCE": "soon"})
        mod = fresh()
        eq("P1879: a value that is not epoch seconds keeps the default",
           (mod.NOEV_SINCE, getattr(mod, "NOEV_BUGFIX_UNTIL", None), mod.NOEV_JOURNAL_SINCE), (T21, T072, T055))
        os.environ.update({"SURFD_NOEV_SINCE": "1795900000", "SURFD_NOEV_BUGFIX_UNTIL": "1795800000",
                           "SURFD_NOEV_JOURNAL_SINCE": "0"})
        mod = fresh()
        eq("P1879 review: a notice that ends before judging starts is refused (both defaults); 0 = never required",
           (mod.NOEV_SINCE, getattr(mod, "NOEV_BUGFIX_UNTIL", None), mod.NOEV_JOURNAL_SINCE), (T21, T072, 0))
    finally:
        for k, v in saved.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v


def p1879_boards_read_every_word():
    """Every reason word the API can carry has its words on the site and in the lobby's board (csprogs)."""
    with open(os.path.join(HERE, "web", "board.js"), encoding="utf-8") as fh:
        js = fh.read()

    def keys(var):
        m = re.search(r"var %s = \{(.*?)\};" % var, js, re.S)
        return set(re.findall(r"(\w+):", m.group(1))) if m else set()
    eq("7 Dec: the site reads no run tag", [k for k in ("noev", "plat", "oldgame", "marks", "o.pad", "r.pad")
                                            if k in js], [])
    with open(os.path.join(HERE, "templates", "admin_board.html"), encoding="utf-8") as fh:
        adm = fh.read()
    m = re.search(r"const NOEV_HELP = \{(.*?)\};", adm, re.S)
    eq("admin board: words for every reason, and it reads `noev` and `noevbug`",
       (set(WHYS) <= set(re.findall(r"(\w+):", m.group(1))) if m else False, "r.noev" in adm, "r.noevbug" in adm),
       (True, True, True))
    qc = {}
    for f in ("client/cl_online.qc", "menu/m_board.qc", "shared/sh_boardstyle.qc"):
        with open(os.path.join(HERE, "..", "src", f), encoding="utf-8") as fh:
            qc[f] = fh.read()
    eq("P1879 lobby and menu boards read `noevbug`; their shared code knows every reason word",
       ('"noevbug"' in qc["client/cl_online.qc"], '"noevbug"' in qc["menu/m_board.qc"],
        all('"%s"' % w in qc["shared/sh_boardstyle.qc"] for w in WHYS)), (True, True, True))


def main():
    mod = fresh()
    setup(mod)
    # twelve WOS runs, p00 fastest; p11, p10 slowest (ranks 11, 12 -> never judged)
    for i in range(12):
        body = submit(mod, player="p%02d" % i, name="P%02d" % i, ticks=str(4000 + i * 100),
                                 runid="r-p%02d" % i, plat="1" if i == 4 else None)
        if not (isinstance(body, dict) and body.get("stored")):
            check("seed run %d stored" % i, False, body)
    for i in (0, 1, 5, 6, 7, 8, 9):
        receipt(mod, "r-p%02d" % i)
    receipt(mod, "r-p02", angles="")                     # no view
    receipt(mod, "r-p03", journal="ABSENT")              # a Windows run without its journal
    receipt(mod, "r-p04", journal="ABSENT")              # a Linux run (plat 1): P1879, the journal is expected too
    # p10 and p11 (ranks 11 and 12) have no receipt
    m = marks(board(mod))
    eq("no watermark: nothing is marked", [k for k, v in m.items() if v], [])

    sub = max(r[0] for r in sql(mod, "SELECT submitted FROM runs"))
    watermark(mod, sub + mod.NOEV_MARGIN - 1)
    m = marks(board(mod))
    eq("the reader has not passed them: nothing is marked", [k for k, v in m.items() if v], [])

    watermark(mod, sub + mod.NOEV_MARGIN + 10)
    sql(mod, "DELETE FROM receipts WHERE runid = 'r-p09'")   # rank 10, no receipt
    m = marks(board(mod))
    eq("SURFD_NOEV unset (the default): nothing is marked", [k for k, v in m.items() if v], [])
    mod.NOEV_ON = True
    m = marks(board(mod))
    eq("P1879 review: SURFD_NOEV=1 alone marks a missing journal (0.1.55 default)", m.get("p03"), "journal")
    mod.NOEV_JOURNAL_SINCE = 0
    m = marks(board(mod))
    eq("a journal date of 0: a missing journal is not required", m.get("p03"), None)
    mod.NOEV_JOURNAL_SINCE = sub + 1
    m = marks(board(mod))
    eq("runs before the journal date are accepted without one (P1703)", m.get("p03"), None)
    mod.NOEV_JOURNAL_SINCE = 1
    m = marks(board(mod))
    eq("ranked board: the missing pieces are named",
          {k: v for k, v in m.items() if v}, {"p02": "view", "p03": "journal", "p04": "journal", "p09": "receipt"})
    eq("P1879: a Linux run without a journal is marked like a Windows one", m.get("p04"), "journal")
    eq("ranks 11 and 12 (no receipts) are not judged", (m.get("p10"), m.get("p11")), (None, None))
    eq("complete evidence carries no key", "noev" in [r for r in board(mod)["rows"]
                                                         if r["player"] == "p00"][0], False)

    # P1868: a receipt signing another finish of the same runid (a save-load after a finish) is not this run's
    sql(mod, "UPDATE receipts SET ticks = 4600 WHERE runid = 'r-p05'")      # p05 finished at 4500
    sql(mod, "UPDATE receipts SET ticks = 4600 WHERE runid = 'r-p06'")      # p06 finished at 4600: its own
    sql(mod, "UPDATE receipts SET ticks = -1 WHERE runid = 'r-p07'")        # unkept: that very finish (review 2)
    sql(mod, "UPDATE receipts SET ticks = 0 WHERE runid = 'r-p08'")         # an abandon signs no finish
    m = marks(board(mod))
    eq("P1868: only the run whose finish the receipt is for is covered by it",
       (m.get("p05"), m.get("p06"), m.get("p07"), m.get("p08")), ("finish", None, None, "finish"))
    sql(mod, "UPDATE receipts SET ticks = -2 WHERE runid = 'r-p08'")
    # review 1: two rows sharing a runid are judged by their own ticks (p08 takes p06's runid, finishing at 4800)
    sql(mod, "UPDATE runs SET runid = 'r-p06' WHERE player = 'p08'")
    m = marks(board(mod))
    eq("P1868: rows sharing a runid are marked by their own finish", (m.get("p06"), m.get("p08")), (None, "finish"))
    sql(mod, "UPDATE runs SET runid = 'r-p08' WHERE player = 'p08'")
    sql(mod, "UPDATE receipts SET ticks = -2 WHERE runid IN ('r-p05', 'r-p06', 'r-p07')")

    # the combined board: an imported run ahead pushes p09 (WOS #10) to place 11 there; it is still marked
    sql(mod, "INSERT INTO runs (map, track, leg, tier, style, player, name, ticks, tickrate, millis, flags, node,"
             " runid, submitted, replay_id) VALUES ('surf_test', 0, 0, 'momentum', 'clean', '7656', 'Imp', 100,"
             " 66.666667, 1000, 0, '', '', 1, 0)")
    m = marks(board(mod, tier="combined", limit="20"))
    eq("combined board: the same WOS runs are marked, p09 at place 11 included",
          {k: v for k, v in m.items() if v}, {"p02": "view", "p03": "journal", "p04": "journal", "p09": "receipt"})

    # runs before NOEV_SINCE are not judged
    old = mod.NOEV_SINCE
    mod.NOEV_SINCE = sub + 1
    try:
        m = marks(board(mod))
        eq("runs before NOEV_SINCE are not marked", [k for k, v in m.items() if v], [])
    finally:
        mod.NOEV_SINCE = old

    # a stage board is not judged
    submit(mod, player="st", name="St", ticks="500", leg="2", runid="r-st")
    m = marks(board(mod, leg=2))
    eq("a stage row is not marked", m.get("st"), None)

    p1879_bands()
    p1879_settings()
    p1879_boards_read_every_word()

    print("%d failed" % len(FAILS))
    sys.exit(1 if FAILS else 0)


if __name__ == "__main__":
    main()
