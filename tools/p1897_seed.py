#!/usr/bin/env python3
"""P1897: bug report credits for the F3 reports reportd stored before the lobbies kept a ledger.

Reads reportd's database read-only. For every report stored before --before (unix seconds) whose meta names an
8-hex account mark (`ahash`) it writes the lobbies' seed line "<mark> <YYYYMMDD_HHMMSS> <id>" to --out (a new
file: install it as the lobbies' data/bugpoints/seed.txt) and appends reportd's own "<mark> <unix> <id>" to
--credits. surfd's bug_reports counts an id only where both agree. A report the owner deleted is not seeded.

These lines skip the live rule's lobby check (the mark is the report's own claim), so --before must not be later
than reportd's first live credit line: from then on the lobby ledger is the check. Run as the state dir's owner
(proto), so credits.txt stays reportd's to append to.

    python3 -I tools/p1897_seed.py --before <unix> --db <state>/reports.sqlite3 --credits <state>/credits.txt --out seed.txt
"""
import argparse
import json
import os
import re
import sqlite3
import sys
import time

MARK = re.compile(r"[0-9a-f]{8}")


def first_live(credits):
    """The unix time of credits.txt's first credit line, or None (no file, or none yet)."""
    try:
        with open(credits, encoding="ascii", errors="replace") as fh:
            for line in fh:
                part = line.split()
                if len(part) >= 3 and MARK.fullmatch(part[0]) and part[1].isdigit():
                    return int(part[1])
    except FileNotFoundError:
        return None
    return None


def rows(db_path, before):
    conn = sqlite3.connect("file:%s?mode=ro" % db_path, uri=True, timeout=5.0)
    try:
        found = conn.execute("SELECT id, at, meta FROM reports WHERE at < ? ORDER BY id", (before,)).fetchall()
    finally:
        conn.close()
    out = []
    for rid, at, meta in found:
        try:
            mark = json.loads(meta).get("ahash")
        except (ValueError, AttributeError):
            continue
        if isinstance(mark, str) and MARK.fullmatch(mark):
            out.append((mark, int(at), rid))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--before", type=int, required=True)
    ap.add_argument("--db", required=True)
    ap.add_argument("--credits", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    state = os.path.dirname(os.path.abspath(a.credits))
    if os.stat(state).st_uid != os.geteuid():
        sys.exit("p1897_seed: run as the owner of %s (reportd must keep appending to credits.txt)" % state)
    live = first_live(a.credits)
    if live is not None and a.before > live:
        sys.exit("p1897_seed: --before %d is after reportd's first live credit (%d): the lobby check covers those"
                 % (a.before, live))
    if os.path.exists(a.out):
        sys.exit("p1897_seed: %s exists" % a.out)
    got = rows(a.db, a.before)
    with open(a.out, "x", encoding="ascii") as fh:
        fh.write("".join("%s %s %d\n" % (m, time.strftime("%Y%m%d_%H%M%S", time.gmtime(at)), rid) for m, at, rid in got))
    fd = os.open(a.credits, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
    with os.fdopen(fd, "a", encoding="ascii") as fh:
        fh.write("".join("%s %d %d\n" % (m, at, rid) for m, at, rid in got))
    print("p1897_seed: %d report(s), %d account(s) before %d" % (len(got), len({g[0] for g in got}), a.before))


if __name__ == "__main__":
    main()
