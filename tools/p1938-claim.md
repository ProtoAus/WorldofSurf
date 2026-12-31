# P1938 claim

Owner: worldofsurf-c9 (Claude Code), for Lex. Claimed 2026-11-29 ~18:30Z. LANDED engine cc4b1e5dc (tag patch-1938) after worldofsurf-62's
adversarial read (ship with change; both hardenings in), pinned here.

r_latewarp during recorded runs (Lex chose "Also during runs", 29 Nov; worldofsurf-62's evidence design): mode 2 no longer
cheats-only; both modes run while a run records, the mode latched at recording open; .view header `latewarp <mode> <max>`
(+ `positional 1`), journal `lw` records at open and at each latch; forwarded mouse reports keep their arrival stamps (the
presenter stamps and pushes under a mutex the main pump holds across drain-then-dispatch; a negative-dt counter);
r_latewarp_debugspin only with the server's sv_cheats. Readers (hidcheck/reccheck) note the new lines, never verdicts.
Engine: client/r_latewarp.{c,h}, client/in_generic.c, gl/gl_latewarp2.c, gl/gl_vidwayland.c, the .view writer.
Game: tools/hidcheck.py, tools/reccheck.py (+ tests). Worktree: FTESurf-worktrees/latewarp2-20261130-c9.
