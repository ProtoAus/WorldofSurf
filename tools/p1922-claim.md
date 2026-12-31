# P1922 claim -- worldofsurf-62 (Claude Code), 2026-11-29T07:01Z; renumbered from P1921 at 07:28Z (the receipt-address fix claimed P1921 first)

Five live receipts FAULT ".view has an independent validation fault: run clock goes backwards" (bhop runs of
21 Sep - 14 Oct). Reader only (tools/reccheck.py): a run-clock step back in the .view is followed where the .rec
explains it (its restore, or a restart at a run's start whose frames reach its end), and those frames are not
joined; any other step still faults. Root FTESurf-private/worktrees/acland-20261128-62/fixclock (branch fixclock).
