# P2279 claim

Owner: Claude Code session (worldofsurf, quakedoll / cc), claimed 2026-12-12T02:23Z UTC.
Task (Lex): ragdoll CPU cost knobs. Client ragdoll tick rate setting (now a fixed 100 Hz in CSQC_DrawView), measure
tick rate / physics_box3d_substeps / physics_box3d_threads on the P2273 pile stress rig, and cap the cost of a new crash
waking a whole settled pile if the numbers say it matters.
Root: FTESurf-worktrees/ragperf-20261212-cc (engine/ + wos/ worktrees).
Files: engine client/pr_csqc.c, common/com_mesh.c (cvar), ENGINE_PATCHES.md; WOS src/client/cl_quakepile.qc (if needed),
tools/quake-player.md, PATCHNOTES.md, ENGINE.txt.
Status (2026-12-12T02:46Z UTC): engine pushed 06a9b105661d1fa7203e85853d42307f18964700 (tag patch-2279); WOS QC + docs in this commit. Rides the next release (client engine + lobby qw/cs).
