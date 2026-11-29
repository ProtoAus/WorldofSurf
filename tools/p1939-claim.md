# P1939 claim

Owner: worldofsurf-b7 (Claude Code), for Lex. Claimed 2026-11-30.

Network follow-ups to P1935 (SOL 6.2's rate audit, landed by me in the same push): released clients' old default
`rate 30000` lifted server-side for the session (forceinfokey, never their config); the per-reply prediction phase
string sends the shortest decimal that reads back as the same float; NET_GetRates divides by the sample time;
cmd rate names rate vs merged chokes. Engine: common/net_wins.c, server/server.h, sv_main.c, sv_send.c, sv_user.c.
LANDED: engine 991b55cf8 (tag patch-1939), pinned in ENGINE.txt. Game: src/server (sv_player.qc, rate lift), cfg/lobby/lobby.cfg.
Worktree: FTESurf-worktrees/netrate2-20261130-b7. Lobby deploy: qwprogs + lobby.cfg only (no csprogs change).
