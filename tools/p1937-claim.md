# P1937 claim

Owner: worldofsurf-c9 (Claude Code), for Lex. Claimed 2026-11-29 ~18:15Z; LANDED engine feb3d08f4 (tag patch-1937), pinned here.

r_latewarp 2 positional reprojection (Lex: "it works well! just not in 3d motion"; chose "Try it"): the presenter lifts
each frame into 3D with its depth buffer (a grid mesh) and re-projects it from the extrapolated camera (drawn origin +
velocity x time since the frame started) as well as the turned angles. Experimental, off by default (r_latewarp_pos).
Engine files: gl/gl_latewarp2.c, client/r_latewarp.{c,h}, ENGINE_PATCHES.md.
Worktree: FTESurf-worktrees/latewarp2-20261130-c9 (engine branch p1937-c9).
