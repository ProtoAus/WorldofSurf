# P2277 claim

Owner: Claude Code session (worldofsurf, tensor2 splash), claimed 2026-12-11T21:21Z UTC.
Task (Lex): surf_tensor2's waterfall splash draws as an upright ball, not across the water. tools/pcf.py:
render_animated_sprites orientation_type 2 -> `type udecal` (flat); Position Modify Offset Random translated
(local offsets -> new cl_emit.qc shape 4); the sphere initializer's local speed read. Rebake surf_tensor2.
Root: FTESurf-worktrees/splash-20261212-51. Files: tools/pcf.py, src/client/cl_emit.qc.
Review 1 (2026-12-12 ~03:10Z UTC, Lex: "can you fix these too"): the library rebake (124 maps) and three pcf.py fixes it
found; tools/p2277-bake.sha256 lists the bake the next release overlays.
