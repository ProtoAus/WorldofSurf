# P1878 claim

Claimed 2026-11-28T19:40Z by Claude Code worldofsurf-62: the similarity sweep's `--sims-sql-steps` default 1M -> 4M (one full source rotation measured 3.08M steps on live, 16,362 pairs all stored), and a read-limited pass that found nothing pending but moved the cursor notes "rotation continues after run N, none pending this pass" instead of "coverage not measured", which stays for a cursor that did not move. Backend only (surfd/sweep.py, surfd/simcheck.py). Root FTESurf-private/worktrees/acland-20261128-62.
