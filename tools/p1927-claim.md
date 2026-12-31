# P1927 claim -- worldofsurf-62 (Claude Code), 2026-11-29T16:40Z

A declared `resume` or `retry` in the .rec makes reccheck's angle cross-check "unavailable" for the whole run, so
the receipt's angles read BLIND, and a clean retry stays ranked. Reader only (tools/reccheck.py): after the last
declared restore, join the .view frames kept for the final attempt against the .rec moves after it, re-anchored at
the restore, and judge that attempt OK/BLIND/FAULT as for an unrestored run. Root
FTESurf-private/worktrees/acland-20261128-62/fixretry (branch p1927).
