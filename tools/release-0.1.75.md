# World of Surf 0.1.75 delivery

Published 29 Nov 2026 (UTC) at **10:37:18 UTC** (worldofsurf-97) from the Linux PC, one sealed candidate, no rebuild. Lex: "I need a
new update, there's a bug in the menu map selection libaray switch ... we need a fix implimented and relased" (P1924); c9 handed the
cut over with 0.1.74 fully done. Page: <https://proto.bar/ftesurf>.

- Version **0.1.75** (QC build 104). Frozen QC `f02a7412` = main at the cut (branch `release-0.1.75` in release0175-97; tag `v0.1.75`).
  Player-facing entries: P1924 (Maps Library switch), P1921 (ramp marks on by default), P1919 (Source model lighting). Also in:
  P1922/P1923 (worldofsurf-62; backend tools only).
- Progs (release build): qwprogs `1e6f0be0`, csprogs `5e04be4e`, menu `66412a26`.
- Engine **64ac7c1d0** (tag patch-1919; stamp `git-9191-patch-1916-5-g64ac7c1d0`). Engine main at the cut adds ENGINE_PATCHES
  records only (P1920-P1924). Linux drop from the bullseye chroot (gates all PASS, local tag patch-1919 so no build ref needed);
  win64 cross-build (TLS check passed); ui_imgui C++ build checked beforehand (P1919 grew model_t / entity_t).
- Launchers unchanged (13e73277 Linux / 8de13397 Windows bootstrap reused from 0.1.74).
- Prepared `0766355339e4199c16b639a50e316678749a521bd39a773dd99d3c9f86b6a4de`; previous feed 0.1.74; 1307 objects; `-MaxTotalMB 160`
  (stage 130.0 MB). Receipt `d85e582e`.

| Artifact | Bytes | SHA256 |
|---|---:|---|
| `ftesurf-0.1.75.7z` | 80,302,502 | `906f619e49a76c873f98a96e7d9049c7569d93903de66428b5375570594bfe31` |
| `ftesurf-0.1.75-linux-x86_64.tar.xz` | 80,768,728 | `55b0845255084948e3ce3bd3d37a961ca86001429a0270a4f66afb7e34cfaa91` |
| `WOS-Launcher-0.1.75.exe` | 3,600,384 | `c8ce46f06b53ed9f5cbb35e55948b52e17dbcf01b84e6668e8325a0df46f83ff` |
| `WOS-Launcher-0.1.75-linux-x86_64` | 4,091,480 | `7add78133cd4fd0ff1d716191c96ec70f4e81d9b1af553fed51401969c1b3bb9` |

## Acceptance

- Preflight PASS (3 patches). Prepare gates 1-4 PASS (ship set: 160 shipped, 371 denied, 138 runtime), 0 warnings in all three
  programs, Linux gates PASS (stamp = BUILDINFO, glibc 2.29). `-PublishPrepared -DryRun` 1307 objects; publish `-VerifyFull` rc 0;
  release_smoke linux64 1401 / win64 1400 managed files rehashed; live feed reads 0.1.75.
- Linux game smoke PASS (quit rc 0, stamp in log, surf_prelude eye 64 then bkz_goldbhop_gs eye 28). Wine smoke of the Windows
  stage: game rc 0 (outer rc 1, the known false alarm).
- P1924 on the STAGED release menu.dat (rig, held presses via ui_hover/ui_mouse): srcf 2 4 16 0 16 2 0, the same as the rig build.
  The staged cfg/default.cfg sets r_rampwear 1 / r_rampwear_dirt 0. P1919's rig checks are in ENGINE_PATCHES Patch 1919.

## Lobbies

Progs only, one restart, 11:01:13-11:01:33Z (tools/deploy0175.sh in release0175-97 = deploy0174.sh minus the engine pair). One
player stayed on through the 20 min wait, so the 60 s and 10 s notices went out. qwprogs `1e6f0be0` over `acb2b7c4`, csprogs
`5e04be4e` over `b478bcad`. Backups `*.pre0175-20261129T103926Z`; data tar
/srv/nvme/agent-work/release0175-97/data-pre0175-20261129T103926Z.tar (227 files, 324M). codes.txt: 0.1.75 csprogs appended (199
lines), cleared with worldofsurf-62 after gen1923. Engine pair unchanged (83b65d72 / b2358a53, b6603fe98): P1919 is client-only, so
gen1879/gen1923's pins stand. After: 12 ftesurf@N active, every server<N>.log since its restart on git-9188 with 0 error lines,
lobbies.json lists 12 with maps.

## Not in this release

- The pi.dev crew's unlanded engine/plugin commits c9 flagged (ea36a8455, fe5d35559, 299139c48): not on main, unreviewed.

Lex's dev install: the published Linux build at 10:39:54Z (install-dev0175.sh; *.pre0175-20261129T103954Z).
