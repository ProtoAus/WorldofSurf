# P2270 — Online Players lists everyone playing (no opt-in)

worldofsurf-63, 11 Dec 2026 20:22Z UTC. Lex: everyone in the main menu or a lobby shows in Online Players; playing = agreeing, no Share box.
surfd/social.py online_players + menu src/menu/m_friends.qc. Root FTESurf-worktrees/online-everyone-20261211-63.

- `surfd/test_social.py` 92/92 (the four Online Players tests fail on P2266's social.py: control), `test_party_lobbies.py` 51/51,
  `test_tournaments.py` 57/57.
- `src/build.ps1 -NoDeploy`: all three VMs and qcframes pass; menu and server 0 warnings, client the two inherited `watchw` ones.
- `unshare -Urn python tools/test_online_menu.py`: 19/19 native MENU checks; the same test on P2266's menu (c71a4371 src)
  fails exactly the two P2270 checks (no sharing fields needed, no link in the challenge).
- Pi: `test_social.py` on generation 35937d65's runtime (live d195b68e + this social.py) 92/92; control (live social.py,
  P2266 tests) 93/93.
