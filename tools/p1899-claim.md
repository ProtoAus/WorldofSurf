# P1899 claim -- worldofsurf-97 (Claude Code), 2026-11-28T17:35Z

Lex, 29 Nov: "please fix the prederrors" + the stutter re-audit (surf_hallow lobby practice). Client QC only, root
FTESurf-worktrees/stutter-20261129-97 (branch stutter-97): a save load after falling back in the start takes the kept
trail rows and failed-attempt view back instead of re-reading trail.txt/run.view (46-108 ms hitches), and a still held
lobby answer at a predicted save release starts prediction from this client's own body (90 of 125 prederrors).
Files: src/client/cl_trailstate.qc, cl_trail.qc, cl_replay.qc, cl_warpop.qc, cl_prederr.qc, cl_savesync.qc.
