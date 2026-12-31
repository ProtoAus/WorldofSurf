# P2272 claim

Owner: worldofsurf-4a (Claude Code), claimed 2026-12-11T20:35Z UTC.
Task: Lex's ask -- replay video ("record video", P1747) gets a "Failed attempts: Keep / Skip" option so a video records
only the successful stage attempts (the replay bar's Patch 778/820 "successful only" skip, which MVR_Start forced off).
Files: src/menu/m_vidrec.qc, src/client/cl_vidrec.qc, src/client/cl_watch.qc (the skip line), PATCHNOTES.md, AGENT_NOTES.md,
lextest.md, ENGINE.txt (patch line only); engine ENGINE_PATCHES.md entry (no engine code).
Root: FTESurf-worktrees/vidrec-skipfail-20261212-4a/

- `src/build.ps1 -NoDeploy`: all three VMs, menu and server 0 warnings, client the two inherited `watchw`; qcframes clean.
- Rig (headless sway, 0.1.90 Linux engine, local surf_kitsune, synthetic 20 s three-stage .rec, one failed stage-2
  attempt, span 5.00..10.00): vidrec_replay `surf_kitsune 20 4.5 1`; Skip 495 frames / 16.5 s, Keep 630 / 21.0 s
  (ffprobe); follow-the-bar = Skip, Keep only with hud_watch_path_fails 1; the take put hud_watch_skipfail back to 0.
  0.1.90 csprogs (lobbies' 9e818f7b) + new menu: still 495 frames, no count shown, full-length estimate.
