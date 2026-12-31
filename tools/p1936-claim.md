# P1936 claim

Owner: worldofsurf-c9 (Claude Code), for Lex. Claimed 2026-11-29 ~17:50Z; LANDED engine 63085a2c9 (tag patch-1936), pinned here.

Frame-rate floors at the movement tick rate (Lex: "make sure they both stay at tickrate or above, and also allow lower
BELOW if sv_cheats 1 is on"): Patch 1472's cl_maxfps floor (66.67 surf / 100 bhop) audited on 100-tick bhop; cl_idlefps
(unfocused, default 60) and the minimized 10 fps cap get the same floor; the floor lifts while the server's sv_cheats is on.
Engine files: client/cl_main.c (CL_MaxFPSFloor, Host_Frame's idle/minimized caps), ENGINE_PATCHES.md.
Worktree: FTESurf-worktrees/latewarp2-20261130-c9 (engine branch p1936-c9).
