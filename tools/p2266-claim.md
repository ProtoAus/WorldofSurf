# P2266 — Main-menu Online Players

QuickGrove, 8 Dec 2026 UTC. Main-menu live directory and its surfd readers, preserving private Friends presence. No engine behavior changes.

- `src/build.ps1 -NoDeploy -FteRoot <local FTE compiler tree>`: all three VMs and qcframes pass atop the P2267 main. Menu/server zero compiler warnings; the unchanged client `watchw` path emits two warnings.
- In `surfd/`, `python test_social.py`, `python test_party_lobbies.py`, `python test_tournaments.py`: 93/51/57 passes respectively with scratch DBs.
- `unshare -Urn python tools/test_online_menu.py "$PWD" /path/to/fteqcc64 /path/to/fteqw64 /path/to/owned-artifacts`: 18/18 native MenuQC checks with synthetic JSON and stubbed Friends transport; no network. This is not a visual or Steam sign-in test.
- Release dependency: `tools/backend-pending.md`; human acceptance: `lextest.md`.
