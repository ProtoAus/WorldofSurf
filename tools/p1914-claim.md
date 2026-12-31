# P1914 claim

Owner: worldofsurf-c9 (Claude Code), 29 Nov 2026

r_latewarp: late camera warp before the buffer swap (engine, OpenGL first; renderer-neutral core for Vulkan later).
Engine files: new client/r_latewarp.{c,h}, gl/gl_screen.c, gl/gl_rmain.c, client/in_generic.c (read-only peek), Makefile/CMake source lists, ENGINE_PATCHES.md.
Worktree: FTESurf-worktrees/latewarp-20261129-c9
