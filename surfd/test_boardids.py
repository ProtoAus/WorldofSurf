#!/usr/bin/env python3
"""
test_boardids.py -- P2212: a game board row (/api/board) names only public ids.

`runs.player` is an install's guid for an unlinked player's row, and a guid is
a credential (surfd.web_handle has why).  The game's board rows carry `player`
because the game keys a row's picture, profile link and own-row mark on its
digest; board_player() lets a SteamID64 through and withholds the rest.

Borrows test_board.py's harness (a fresh surfd per case, throwaway homes):

    python3 test_boardids.py
"""

import json
import sqlite3
import sys

import test_board as B      # sets SURFD_RANKED_LINKED=0 unless the caller set it

GUID = "0123456789abcdef0123456789abcdef"
STEAM = "76561197960265999"


def rows(mod, **kw):
    body = B.public_board(mod, **kw)
    return body, ([(r["player"], r["name"]) for r in body["rows"]] if isinstance(body, dict) else body)


def sql(mod, query, args=()):
    conn = sqlite3.connect(mod._test_db)
    try:
        out = conn.execute(query, args).fetchall()
        conn.commit()
        return out
    finally:
        conn.close()


m = B.fresh()
B.check("1a guid-keyed run stored", (B.submit(m, player=GUID, name="", runid="g1") or {}).get("ok"), True)
B.check("1b named run stored", (B.submit(m, player="alice-install", name="Alice", ticks="5000", runid="a1") or {}).get("ok"), True)
B.check("1c second run stored", (B.submit(m, player="bob", name="Bob", ticks="6000", runid="b1") or {}).get("ok"), True)
sql(m, "UPDATE runs SET player=? WHERE player='bob'", (STEAM,))

# A blank name is "player", never the install it came from.
B.check("2a a blank name is stored as 'player'",
        sql(m, "SELECT name FROM runs WHERE player=?", (GUID,)), [("player",)])

body, got = rows(m)
B.check("3a ranked-means-linked off: only the guid-shaped install is withheld",
        got, [("", "player"), ("alice-install", "Alice"), (STEAM, "Bob")])
B.check("3b the guid is nowhere in the body", GUID in json.dumps(body), False)

# A row filed before 2a kept the guid as its name: that name is withheld with it.
sql(m, "UPDATE runs SET name=? WHERE player=?", (GUID.upper(), GUID))
body, got = rows(m)
B.check("4a an old row named by its guid reads 'player'", got[0], ("", "player"))
B.check("4b ...and the guid is nowhere in the body", GUID in json.dumps(body).lower(), False)

# The live setting: an install is only ever a guid, so all but a SteamID64 is withheld.
m.RANKED_LINKED = True
body, got = rows(m)
B.check("5a ranked-means-linked on: only the SteamID64 is shown",
        [p for p, _ in got], ["", "", STEAM])
B.check("5b names other than a guid stay", [n for _, n in got], ["player", "Alice", "Bob"])
B.check("5c the guid is nowhere in the body", GUID in json.dumps(body).lower(), False)

# The board's bookkeeping is unchanged: same counts, same order.
B.check("6a counts unchanged", body["counts"]["ranked"], 3)
B.check("6b board_player keeps an imported row's id", m.board_player(STEAM), STEAM)
B.check("6c board_player withholds a guid in either mode",
        [m.board_player(GUID), (setattr(m, "RANKED_LINKED", False), m.board_player(GUID))[1]], ["", ""])
B.check("6d board_player of nothing is ''", m.board_player(None), "")

if B.FAILED:
    print("\n%d FAILED" % len(B.FAILED))
    for f in B.FAILED:
        print("  " + f)
    sys.exit(1)
print("\nall passed")
