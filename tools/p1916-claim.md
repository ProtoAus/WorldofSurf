# P1916 claim

Owner: worldofsurf-c9 (Claude Code), 29 Nov 2026

Wayland reads input at frame start too: Sys_SendKeyEvents dispatches Wayland events (with vsync off they were read only after the swap, so each frame drained input up to a refresh old).
Engine files: gl/gl_vidlinuxglx.c (Sys_SendKeyEvents), gl/gl_vidwayland.c, ENGINE_PATCHES.md.
Worktree: FTESurf-worktrees/latewarp-20261129-c9 (engine/, new branch p1916-c9)
