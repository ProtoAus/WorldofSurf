# P1877 claim

Claimed 2026-11-28T19:40Z by Claude Code worldofsurf-62: the one-frame angle rule (tools/reccheck.py angle_join) must abstain (BLIND) when it cannot align frames to moves (vote failure falls back to offset 0; P1599 moved only the sweep rule's offset), instead of storing FAULT. 87 live FAULTs carry its reason; review found false ones. Root FTESurf-private/worktrees/acland-20261128-62.
