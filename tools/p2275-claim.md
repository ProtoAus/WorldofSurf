# P2275 claim

Owner: Claude Code session (worldofsurf, tick input), claimed 2026-12-11T21:04Z UTC.
Task (Lex): one usercmd per movement tick whatever the frame rate -- a frame that covers several 15 ms ticks
sends one command per tick, each with its own angle (resampled along the frame's turn), instead of one command
whose ticks all share one input; then lift the P1472/P1936 fps floor (cl_maxfps under the tick rate).
Files: engine client/cl_input.c, client/cl_main.c (CL_MaxFPSFloor), maybe client/sys_linux.c/sys_win.c;
ENGINE_PATCHES.md; WOS ENGINE.txt, PATCHNOTES.md (## next); possibly tools/reccheck.py if honest low-fps
runs read wrong.
Root: FTESurf-worktrees/tickinput-20261212-cl/
