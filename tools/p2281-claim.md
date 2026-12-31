# P2281 claim

Owner: Claude Code session (worldofsurf, quakedoll / cc), claimed 2026-12-12T03:12Z UTC.
Task (Lex): run the client ragdoll physics step off the main thread (worker thread, joined before anything touches
the physics world), and make solid (P2279 "freeze") pile bodies cost nothing per step and draw as cheaply as possible.
Root: FTESurf-worktrees/ragasync-20261212-cc (engine/ + wos/ worktrees).
Files: engine client/pr_csqc.c, client/pr_skelobj.c, common/com_phys_box3d.c, common/world.h, common/com_mesh.c (cvar),
ENGINE_PATCHES.md; WOS src/client/cl_quakepile.qc (if needed), tools/quake-player.md, PATCHNOTES.md, ENGINE.txt.
Status (2026-12-12T03:57Z UTC): engine pushed 7566ecc544f164370f85c89667cb18860982176a (tag patch-2281); WOS docs + ENGINE.txt in this commit (no QC change). Rides the next client release.
