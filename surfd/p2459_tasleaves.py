#!/usr/bin/env python3
"""P2459: link the lobby TAS board rows filed without their recording to the _tas.rec they named.

  python3 p2459_tasleaves.py --db <surfd.db> --runs <RUNS_DIR> [--before EPOCH]
                             [--apply --live-surfd <the running surfd.py>]

Before P2459 surfd's _LEAF_OK had no `tas`, so every lobby slow-practice finish stood on the community/tas
board with rep 0 ("rejecting malformed rec leaf").  A row (lobby node, replay_id 0) is filled from the one `tas`
leaf in its leg directory whose stamp and `end` are its ticks, whose digest is the player's (its own guid or an
install of its account, as submit_run's digest check), whose header surfd's _rec_disagrees accepts for it (these
posts send no runid), and whose mtime is within MTIME_SLACK s of the post.  The replays row is the one P2459's
submit_run files for that post (test_replays.py section 17 compares them), less `inev` (the post's input facts,
never stored in runs).  Beaten or tied finishes get no replays row: their posts are gone.  Dry run (read-only)
unless --apply, which refuses unless --live-surfd's _LEAF_OK accepts `tas`: an older generation's /api/replay
cannot serve the leaf, and its sweep would REFUSE it for good (checked 1).  --before bounds the rows to posts
before P2459 went live.  --apply prints each row's earlier plat/pad/oldgame for a rollback.

surfd's own checks are imported from this directory under a throwaway SURFD_HOME (importing surfd migrates
SURFD_DB); --db is opened only here.
"""
import argparse
import ast
import hashlib
import logging
import os
import re
import shutil
import sqlite3
import sys
import tempfile
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
MTIME_SLACK = 120       # s; the lobby closes the file (SV_RecClose) just before it posts (Lobby_SubmitRun)
KEY = ("map", "track", "leg", "tier", "style", "player")
ROWS = ("SELECT map, track, leg, tier, style, player, name, ticks, tickrate, millis, flags, node, runid, submitted,"
        " plat, pad, oldgame, marks FROM runs WHERE tier = 'community' AND style = 'tas' AND replay_id = 0"
        " AND node <> 'tasup' AND submitted < ? ORDER BY submitted")
# submit_run's replays INSERT, column for column.
RCOLS = ("map", "map_dir", "track", "leg", "leaf", "tier", "style", "player", "name", "ticks", "tickrate", "millis",
         "flags", "node", "submitted", "bytes", "truncated", "runid", "bound", "sha", "sha_at", "plat", "pad",
         "oldgame", "marks", "inev")


def load_surfd(runs):
    home = tempfile.mkdtemp(prefix="p2459-surfd-")
    env = os.path.join(home, "surfd.env")
    with open(env, "w") as fh:
        fh.write("SURFD_KEY=p2459-unused\n")
    os.environ.update(SURFD_HOME=home, SURFD_DB=os.path.join(home, "scratch.db"), SURFD_RUNS=runs, SURFD_ENV=env)
    quiet = logging.StreamHandler(sys.stderr)
    quiet.setLevel(logging.ERROR)
    logging.getLogger("surfd").addHandler(quiet)
    sys.path.insert(0, HERE)
    sys.modules.pop("surfd", None)
    import surfd
    return surfd, home


# Lobby leaf shapes (SV_RecHistoryWho): slug-digest, and since e26b5768 slug-digest-<32 hex>.
LIVE_PROBES = ("0001599_proto-0123abcd_tas.rec", "0001599_proto-0123abcd-%s_tas.rec" % ("0123456789abcdef" * 2))


def live_accepts_tas(path):
    """Does the surfd.py at `path` accept lobby `tas` leaves?  Reads its last module-level
    `_LEAF_OK = re.compile(<literals>)`, never runs it; anything else is no.  Not an import: an older generation's
    plain assignment is what this tells apart."""
    try:
        if not os.path.isfile(path):
            return False
        with open(path, "rb") as fh:
            tree = ast.parse(fh.read())
        last = None
        for node in tree.body:
            if isinstance(node, ast.Assign) and any(isinstance(t, ast.Name) and t.id == "_LEAF_OK"
                                                    for t in node.targets):
                last = node.value
        if not (isinstance(last, ast.Call) and ast.unparse(last.func) == "re.compile" and not last.keywords
                and 1 <= len(last.args) <= 2):
            return False
        pat = re.compile(*[ast.literal_eval(a) for a in last.args])
        return all(pat.match(leaf) for leaf in LIVE_PROBES)
    except Exception:
        return False


def owned(db, player):
    """The leaf digests submit_run accepts on `player`'s rows: an account's installs', else a guid row's own.  A
    SteamID is never an install (accounts.install_ok's test), so one with no installs owns nothing."""
    have = {r[0] for r in db.execute("SELECT install FROM installs WHERE steamid = ?", (player,))}
    if not have and not (player.isdigit() and len(player) == 17):
        have = {player}
    return {hashlib.sha256(i.encode("utf-8", "replace")).hexdigest()[:8] for i in have}


def candidates(S, row, digests):
    """[(map_dir, leaf, path, stat key, meta, hdr)] for `row`'s files, as submit_run would bind them."""
    out = []
    try:
        dirs = [d for d in os.listdir(S.RUNS_DIR) if d.lower() == row["map"] and S._MAPNAME_OK.match(d)]
    except OSError:
        return out
    stamp = str(row["ticks"]).zfill(7)
    for md in dirs:
        try:
            names = sorted(os.listdir(os.path.join(S.RUNS_DIR, md, S.leg_dir(row["track"], row["leg"]))))
        except OSError:
            continue
        for leaf in names:
            shape = S._LEAF_OK.match(leaf)
            if not shape or shape.group("tag") != "tas" or leaf.split("_", 1)[0] != stamp:
                continue
            if shape.group("digest") not in digests:
                continue            # another player's, or no digest to say whose
            if len(leaf) > S.REC_LEAF_MAX:
                continue
            path, _why = S.replay_file({"map_dir": md, "track": row["track"], "leg": row["leg"], "leaf": leaf,
                                        "kind": "run"})
            if path is None:
                continue
            try:
                st = os.stat(path)
            except OSError:
                continue
            meta = S._rec_meta(path)
            if meta is None or meta[1] != row["ticks"] or abs(st.st_mtime - row["submitted"]) > MTIME_SLACK:
                continue
            hdr = dict(meta[0])
            if not row["runid"]:
                hdr.pop("runid", None)
            if S._rec_disagrees(hdr, row["map"], row["track"], row["leg"], row["runid"], row["flags"],
                                row["tickrate"]):
                continue
            out.append((md, leaf, path, S._stat_key(path, st), meta, hdr))
    return out


def filing(S, row, cand):
    """The replays values submit_run writes for `row`'s post naming `cand`, and the row's raised marks."""
    md, leaf, path, key0, meta, hdr = cand
    sha = S._file_sha(path, key0)
    if not sha:
        return None
    plat = max(row["plat"], S._rec_plat(hdr), S._rec_finish_plat(path))
    pad = 1 if row["pad"] or S._rec_finish_pad(path) else 0
    oldgame = 1 if row["oldgame"] or S._rec_finish_oldgame(path) else 0
    vals = dict(row, map_dir=md, leaf=leaf, bytes=meta[3], truncated=0, runid=row["runid"] or "-", bound=1,
                sha=sha, sha_at=row["submitted"], plat=plat, pad=pad, oldgame=oldgame, inev="")
    return [vals[c] for c in RCOLS], (plat, pad, oldgame)


def run(S, db_path, apply=False, log=print, before=1 << 62):
    """Plan (and with apply, file) every rep-0 lobby TAS row.  -> (linked or linkable, skipped)."""
    if apply:
        db = sqlite3.connect(db_path, timeout=15, isolation_level=None)
    else:
        db = sqlite3.connect("file:%s?mode=ro" % urllib.parse.quote(db_path), uri=True, timeout=15,
                             isolation_level=None)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA busy_timeout = 15000")
    done = skipped = 0
    try:
        for row in [dict(r) for r in db.execute(ROWS, (before,))]:
            what = "%s %s %s %d (%s)" % (row["map"], S.leg_dir(row["track"], row["leg"]), row["name"], row["ticks"],
                                         row["player"])
            cands = candidates(S, row, owned(db, row["player"]))
            if len(cands) != 1:
                log("skip %s: %d matching _tas.rec" % (what, len(cands)))
                skipped += 1
                continue
            got = filing(S, row, cands[0])
            if got is None:
                log("skip %s: %s changed while it was read" % (what, cands[0][1]))
                skipped += 1
                continue
            vals, marks = got
            if not apply:
                log("would link %s <- %s" % (what, cands[0][1]))
                done += 1
                continue
            db.execute("BEGIN IMMEDIATE")
            try:
                key = tuple(row[k] for k in KEY)
                if db.execute("SELECT 1 FROM runs WHERE map=? AND track=? AND leg=? AND tier=? AND style=?"
                              " AND player=? AND replay_id = 0 AND submitted = ?",
                              key + (row["submitted"],)).fetchone() is None:
                    log("skip %s: the row changed" % what)
                    skipped += 1
                    db.execute("ROLLBACK")
                    continue
                if db.execute("SELECT 1 FROM replays WHERE map=? AND track=? AND leg=? AND leaf=?",
                              (row["map"], row["track"], row["leg"], cands[0][1])).fetchone() is not None:
                    log("skip %s: %s is already a replay" % (what, cands[0][1]))
                    skipped += 1
                    db.execute("ROLLBACK")
                    continue
                rid = db.execute("INSERT INTO replays (%s) VALUES (%s)" % (", ".join(RCOLS), ",".join("?" * len(RCOLS))),
                                 vals).lastrowid
                db.execute("UPDATE runs SET replay_id = ?, plat = ?, pad = ?, oldgame = ? WHERE map=? AND track=?"
                           " AND leg=? AND tier=? AND style=? AND player=? AND replay_id = 0",
                           (rid,) + marks + key)
                db.execute("COMMIT")
            except BaseException:
                db.execute("ROLLBACK")
                raise
            log("linked %s <- %s as replay %d (row plat/pad/oldgame were %d/%d/%d)"
                % (what, cands[0][1], rid, row["plat"], row["pad"], row["oldgame"]))
            done += 1
    finally:
        db.close()
    return done, skipped


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--db", required=True, help="surfd.db")
    ap.add_argument("--runs", required=True, help="surfd's RUNS_DIR (the lobbies' data/runs)")
    ap.add_argument("--apply", action="store_true", help="write; without it, only print the plan")
    ap.add_argument("--before", type=int, default=1 << 62, help="only rows posted before this Unix time")
    ap.add_argument("--live-surfd", help="with --apply: the running service's surfd.py, which must accept `tas`")
    a = ap.parse_args(argv)
    if a.apply and not (a.live_surfd and live_accepts_tas(a.live_surfd)):
        print("refused: --apply needs --live-surfd naming a surfd.py whose _LEAF_OK accepts `tas` (P2459)")
        return 2
    S, home = load_surfd(os.path.abspath(a.runs))
    try:
        done, skipped = run(S, os.path.abspath(a.db), apply=a.apply, before=a.before)
    finally:
        shutil.rmtree(home, ignore_errors=True)
    print("%s %d, skipped %d" % ("linked" if a.apply else "would link", done, skipped))
    return 0


if __name__ == "__main__":
    sys.exit(main())
