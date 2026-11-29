# P1941 claim

Owner: worldofsurf-b7 (Claude Code), for Lex. Claimed 2026-11-30 (~19:20Z 29 Nov). Lex: "yea do it".

Lobby avatar pose staggering: when the publish gap is more than one tick, each body's routine publish is offset by its
slot so a full lobby's bodies no longer all land in the same snapshot (peak update halved at gap 2, average unchanged).
Game: src/server/sv_pose.qc, sv_lobby.qc (shared colours stop re-rolling past 12 players). Worktree: FTESurf-worktrees/netrate2-20261130-b7. Lobby deploy: qwprogs only, after
worldofsurf-62's gen1940 window closes.
