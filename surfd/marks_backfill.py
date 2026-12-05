#!/usr/bin/env python3
"""P2177: once the generation that adds runs/replays.marks is OPEN, mark the older runs with a certification hole and
move the community runs whose holes are now checking gaps onto the ranked board (Lex, 6 Dec 2026: "remove the
community board"; Markbeaton54's `changed` runs among them). Run in that generation's runtime dir, dry run first:
    flock -w 300 /tmp/surfd-sweep.lock /usr/bin/python3.11 -B marks_backfill.py [--apply]
Posts before P2175's lobby progs named no input reason, so TF_NOPROFILE's words come from the recording's verdicts
(surfd._rec_prof_words); a replay a P2175 post already marked keeps its marks. Moves only an account's run (ranked
means linked) through surfd.restand / _stage_move, which keep the faster time on each board."""
import json
import sys

import surfd as S

UNCERT = (S.TF_NOJOURNAL | S.TF_NORULESET | S.TF_NOPROFILE | S.TF_NOMAP | S.TF_NOCLOCK
          | S.TF_NOCOUNTS | S.TF_SLOWCLOCK)


def plan(db):
    """[(replay row, marks, inwhy, promote)] for every run replay with a certification hole."""
    out = []
    for r in db.execute("SELECT * FROM replays WHERE kind = 'run' AND (flags & ?) <> 0 ORDER BY id",
                        (UNCERT,)).fetchall():
        if r["marks"]:
            marks, inwhy = r["marks"], S.marks_inwhy(r["marks"])
        else:
            inwhy = ()
            if r["flags"] & S.TF_NOPROFILE:
                path, _why = S.replay_file(r)
                if path is not None:
                    inwhy = S._rec_prof_words(path)
            marks = S.run_marks(r["flags"], inwhy)
        promote = (r["tier"] == S.TIER_COMMUNITY and r["style"] != S.STYLE_TAS
                   and S.certifiable(r["flags"], inwhy)
                   and (not S.RANKED_LINKED or S.accounts.steam.is_steamid64(r["player"])))
        out.append((r, marks, inwhy, promote))
    return out


def _promote(db, r, marks, inwhy):
    """Move replay `r` and its run's stage rows from community to ranked; -> stage rows moved."""
    key = (r["map"], r["track"], r["leg"], S.TIER_COMMUNITY, r["style"], r["player"])
    where = " WHERE map=? AND track=? AND leg=? AND tier=? AND style=? AND player=?"
    db.execute("UPDATE replays SET tier = ? WHERE id = ?", (S.TIER_RANKED, r["id"]))
    cur = db.execute("SELECT replay_id FROM runs" + where, key).fetchone()
    if cur is not None and cur["replay_id"] == r["id"]:
        db.execute("DELETE FROM runs" + where, key)
        nxt = db.execute("SELECT p.id FROM replays p" + where.replace("map=", "p.map=")
                         + " AND p.kind = 'run' AND NOT " + S._REJECTED_SQL
                         + " ORDER BY p.millis, p.submitted, p.id LIMIT 1", key).fetchone()
        if nxt is not None:
            S.restand(db, nxt["id"])        # the community board keeps the player's next best there
    S.restand(db, r["id"])
    moved = 0
    if r["runid"] not in ("", "-"):
        for st in db.execute("SELECT * FROM runs WHERE map=? AND track=? AND player=? AND runid=? AND leg > 0"
                             " AND tier = ?", (r["map"], r["track"], r["player"], r["runid"],
                                               S.TIER_COMMUNITY)).fetchall():
            if S.certifiable(st["flags"], inwhy) and S._stage_move(db, st, S.TIER_RANKED):
                db.execute("UPDATE runs SET marks = ? WHERE map=? AND track=? AND leg=? AND tier=? AND style=?"
                           " AND player=? AND runid=?", (S.run_marks(st["flags"], inwhy), st["map"], st["track"],
                                                         st["leg"], S.TIER_RANKED, st["style"], st["player"],
                                                         st["runid"]))
                moved += 1
    return moved


def main(argv):
    apply = "--apply" in argv
    db = S.connect(existing_only=True, busy_timeout_ms=60000)
    try:
        items = plan(db)
        marked = [(r, m) for r, m, _w, _p in items if m != r["marks"]]
        promote = [(r, m, w) for r, m, w, p in items if p]
        stages = 0
        if apply:
            db.execute("BEGIN IMMEDIATE")
            for r, m in marked:
                db.execute("UPDATE replays SET marks = ? WHERE id = ?", (m, r["id"]))
                db.execute("UPDATE runs SET marks = ? WHERE replay_id = ?", (m, r["id"]))
            for r, m, w in promote:
                stages += _promote(db, r, m, w)
            db.execute("COMMIT")
        print(json.dumps({
            "mode": "APPLY" if apply else "DRY-RUN", "replays_with_holes": len(items),
            "marked": len(marked), "promoted": len(promote), "stage_rows_moved": stages,
            "promote": [{"replay": r["id"], "map": r["map"], "leg": r["leg"], "style": r["style"],
                         "name": r["name"], "ms": r["millis"], "marks": m} for r, m, _w in promote],
            "kept_off": sorted({m for r, m, _w, p in items if not p and r["tier"] == S.TIER_COMMUNITY
                                and r["style"] != S.STYLE_TAS}),
        }, indent=1))
    finally:
        db.close()


if __name__ == "__main__":
    main(sys.argv[1:])
