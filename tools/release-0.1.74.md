# World of Surf 0.1.74 delivery

Published 29 Nov 2026 (UTC) at **06:25:31 UTC** (worldofsurf-c9) from the Linux PC, one sealed candidate, no rebuild. Lex:
"prepare all of the updates we've added to main, and the work trees, and combine them in a proper release and lobby rollout,
and whatever backend rollout that needs to happen"; he chose to wait for anti-cheat's P1879 only (97's model-lighting rework
P1919 rides the next release). Page: <https://proto.bar/ftesurf>.

- Version **0.1.74** (QC build 104). Frozen QC `dc21ab74` = main at the cut (branch `release-0.1.74` in release0174-c9; tag
  `v0.1.74`). Player-facing entries: P1920, P1918, P1917, P1916, P1915, P1914, P1912, P1911, P1910, P1907, P1909, P1908,
  P1906, P1905, P1904, P1901, P1900, P1899, P1898, P1897, P1896, P1893, P1879, P1874 (24 under the heading; preflight counted 23
  patches before P1920 landed). Also in: P1865's writer (rec_anglecause_delta off), P1875, P1872/P1877 readers (tools).
- Progs (release build): qwprogs `acb2b7c4`, csprogs `b478bcad`, menu `c6f27e4f`.
- Engine **b6603fe98** = 66321a71e (P1918) + "0.1.74 prep: Surf_ChainNote assigns qtrue" (P1911's inline assigned `true` to a
  qboolean in gl_model.h, which ui_imgui compiles as C++: both release builds stopped at plugins-rel until it was fixed); stamp
  `git-9188-patch-1916-2-gb6603fe98`. Engine main at the cut 1c25ba253 adds only ENGINE_PATCHES records (P1879, P1920).
  Linux drop from the bullseye chroot (gates all PASS; the commit is on no local branch or tag, so the build took
  FTESURF_ENGINE_REF=refs/ftesurf-build/<n>-<12 hex>, deleted after); win64 cross-build (TLS check 0 plain-address uses).
- Launchers unchanged (13e73277 Linux / 8de13397 Windows bootstrap reused from 0.1.73; P1913's SignPath CI launcher is not
  wired yet, so its icon waits).
- Prepared `9b52574f2479e1615dee47eb227e74a1c26ea4dbda3ba24cc04ca6f89f32e184`; previous feed 0.1.73; 1307 objects, 1408 files;
  `-MaxTotalMB 160` (stage 130.0 MB). Receipt `fcc3a0ff`.

| Artifact | Bytes | SHA256 |
|---|---:|---|
| `ftesurf-0.1.74.7z` | 80,298,221 | `df9faa91640139a0b0d8ec9715835b34965870a4b2f477beabefcf51983457b8` |
| `ftesurf-0.1.74-linux-x86_64.tar.xz` | 80,728,948 | `3d2a1b25c0c957df5546e55c53e83cac02816eeae7d89f2a3b2d052a30e2df60` |
| `WOS-Launcher-0.1.74.exe` | 3,600,384 | `c8ce46f06b53ed9f5cbb35e55948b52e17dbcf01b84e6668e8325a0df46f83ff` |
| `WOS-Launcher-0.1.74-linux-x86_64` | 4,091,480 | `7add78133cd4fd0ff1d716191c96ec70f4e81d9b1af553fed51401969c1b3bb9` |

## Acceptance

- Trial preflights: MISS `maps/mapupd/` (P1909's runtime edit files) -> shipguard DENY_PREFIX (main 9f346a67), then PASS on main
  and at P1879's tip. Prepare gates 1-4 PASS (ship set: 160 shipped, 371 denied, 138 runtime), 0 warnings in all three
  programs, Linux gates PASS (stamp = BUILDINFO, glibc 2.29). `-PublishPrepared -DryRun` 1307 objects; publish `-VerifyFull`
  rc 0; release_smoke linux64 1401 / win64 1400 managed files rehashed; live feed reads 0.1.74. Both mains unchanged from the
  freeze to the publish (62 and 97 held pushes; told "0.1.74 cut" at 06:26Z).
- Linux game smoke PASS (no Wayland abort, quit rc 0, stamp in log, surf_prelude eye 64 then bkz_goldbhop_gs eye 28). Wine
  smoke of the Windows stage: game rc 0 (outer rc 1, the known false alarm).
- Peer evidence on landed code: P1914/P1916 rigs + 62's independent review (journal check: hidcheck/reccheck/rcptcheck verdicts
  identical before and after P1916); P1879/P1920 62's own review and arms.

## Lobbies

ENGINE + plugin + progs in one restart, 06:28:11-06:28:29Z (0 players, so no wait; 10 s notice), tools/deploy0174.sh in
release0174-c9 (deploy0173.sh's flow + deploy0170.sh's engine pair).

- arm64 built at b6603fe98 in nanopi:/srv/nvme/agent-work/eng0174-20261129-c9 (copy of 62's eng1865.sh; blobs verified,
  dedicated_phy exit 0): fteqw-svarm64 `83b65d72`, fteplug_hl2_arm64.so `b2358a53`. Gate old (live df333e50 / 41611e48,
  7b08b0476) vs new: identical over 145 lines (pm_dettest 7 maps, 36 pm_verify lines, both canals saves EXACT REPLAY), extras
  identical (pm_sourceversion 17, canals mapcrc / libm).
- Progs: qwprogs `acb2b7c4` over `638934dd` (P1874/P1875), csprogs `b478bcad` over `cd1ae20d` (P1908). Backups
  `*.pre0174-20261129T062732Z`; data tar /srv/nvme/agent-work/release0174-c9/data-pre0174-20261129T062732Z.tar (220 files, 296M).
- codes.txt: 0.1.74 csprogs appended 06:27Z (198 lines; backup codes.txt.pre0174code-20261129T062732Z); told 62 before.
- After: 12 ftesurf@N active; every server<N>.log since its restart shows git-9188-patch-1916-2-gb6603fe98 and 0 error lines;
  12/12 answer UDP status; lobbies.json lists 12 with maps. Hashes sent to 62, whose P1879 generation pins this native.

## Backend

- P1909 mapupd upgrade (backend-pending "P1909 lobby map editor"): awaits Lex's root run (health still a0cf6968); 62 cleared
  the slot. Until then F8 lobby map edits do nothing (SV_MapEditOpen finds no maps/mapupd file).
- P1879's surfd/web half: 62's next generation (Lex's Root step), after this swap.

## Not in this release

- P1919 Source model lighting (97, local branch p1919-97): Lex's decision + review first.
- Three pi.dev crew engine/plugin commits found unlanded in FTESurf-worktrees/map-light-20261128-xen/engine-integrated (also
  map-shadows-20261127-zen, map-veg-20261128-ultra): ea36a8455 static-prop screen fading, fe5d35559 translucent detail atlas
  opacity, 299139c48 shallow-sun cap shadows. Not on main by content; unreviewed; flagged to 97 for 0.1.75.

Lex's dev install: the published Linux build at 06:29:34Z (install-dev0174.sh; *.pre0174-20261129T062934Z).
