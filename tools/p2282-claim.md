# P2282 claim

Owner: Claude Code session (worldofsurf, asset status / an), claimed 2026-12-12T03:28Z UTC.
Task (Lex): on the TAB scoreboard, warm red text top left naming the Steam games a requested asset needs (knife, gun,
gloves/arms, player model, map content) when that game is not loaded or the asset did not load; cvars to extend it
(requested + loaded in green, per-mount breakdown) and a console listing.
Root: FTESurf-worktrees/assetnote-20261212-an (wos/ worktree; engine/ only if CSQC lacks a needed query).
Files: WOS src/client (new cl_assetnote.qc, cl_scores.qc draw hook, cl_progs.src), PATCHNOTES.md, lextest.md;
engine only if needed.
