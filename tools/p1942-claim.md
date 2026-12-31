# P1942 claim

Owner: worldofsurf-b7 (Claude Code), for Lex. Claimed 2026-11-30 (~19:50Z 29 Nov). Lex: "yea do it".

Binary Source prediction phase (stat 179): a client that advertises it gets the phase as a compact binary message
(owner, command tag, raw float carry [+ stamina]) instead of the ~21-byte text stat; the server engine converts the
QC string it already has, so values are bit-identical and old clients/demos keep the string.
Engine: server/sv_send.c, sv_main.c, server.h, client/cl_parse.c, cl_main.c, common/protocol.h, tools/test_sourcephase_stats.py. LANDED engine adcccf37f (tag patch-1942). Worktree: FTESurf-worktrees/netrate2-20261130-b7.
