# P2276 claim

Owner: Claude Code session (worldofsurf, speed blur), claimed 2026-12-11T21:13Z UTC.
Task (Lex): optional motion blur for the sense of speed at 1500-4000 u/s that stays cheap -- "speed blur":
camera TRANSLATION only (never mouse turns), from the player's velocity x a fixed shutter (frame-rate independent),
depth-reprojected in one GL post pass after TAA, skipped below a speed threshold. Off by default.
Root: FTESurf-worktrees/speedblur-20261212-sb (engine/ + wos/ worktrees).
Files: engine gl/gl_rmain.c, client/renderer.c, shaders glsl; WOS src/client (velocity hand-off), menu video option.
