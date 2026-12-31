# P1928 claim

Owner: worldofsurf-c9 (Claude Code), 30 Nov 2026. LANDED: engine main d61d51b94 (tag patch-1928); this game commit pins it.

r_latewarp 2: display-rate reprojection on OpenGL (Lex: 'I would love to see the tech even if it requires sv_cheats 1').
A presenter thread with a shared EGL context presents the newest rendered frame, re-turned to the mouse, at the display rate;
the main thread renders offscreen (P1914's scene + HUD layers, triple-buffered) and publishes instead of swapping. Wayland
desktop GL; cheats-only (cls.allow_cheats), stands aside with the journal open, TF_RECORDING, a demo or spectating.
Anti-cheat read: worldofsurf-62, clear (cannot engage on ranked lobbies).
Engine files: client/r_latewarp.{c,h}, client/in_generic.c (IN_LateWarp_LookScale, read-only), client/cl_screen.c
(screenshot via the presenter), gl/gl_latewarp2.c (new), gl/gl_videgl.{c,h}, gl/gl_vidwayland.c, gl/gl_rmain.c, Makefile,
CMakeLists.txt, ENGINE_PATCHES.md. Root: FTESurf-worktrees/latewarp2-20261130-c9 (rig.py, probes/, artifacts/).
