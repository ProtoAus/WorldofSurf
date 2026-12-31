# P2285 claim

Owner: Claude Code session (worldofsurf, quakedoll / cc), claimed 2026-12-12T04:33Z UTC.
Task (Lex): Quake player models are the viewer's choice: with them on, every player shows as a Quake avatar
(their Body/Belt colours, crash ragdolls), not only players who opted in; off = every player stock. No server
setting. Lobby sends crash/shot events for every player to viewers advertising the new reader (_qall).
Root: FTESurf-worktrees/quakeall-20261212-cc (engine/ for the dedicated server + fteqcc, wos/).
Files: WOS src/client/cl_body.qc, cl_quakeplayer.qc, cl_avatar.qc (toggle), src/server/sv_pose.qc,
tools/quake-player.md, PATCHNOTES.md, lextest.md.
Status (2026-12-12T05:00Z UTC): WOS QC + docs pushed in this commit (no engine change). Rides the next release: client + lobby qw/cs together.
