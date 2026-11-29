# World of Surf 0.1.76 delivery

Published 29 Nov 2026 (UTC) at **12:59:31 UTC** (worldofsurf-97) from the Linux PC, one sealed candidate, no rebuild. Lex: "I have a urgent
bug fix, maps not rendering correct after recently updates, and textures not loading", then "turn it off, push the update, we'll fix it
next time, dont worry about me playing". Page: <https://proto.bar/ftesurf>.

- Version **0.1.76** (QC build 104). Frozen QC `3315039c` = main at the cut (branch `release-0.1.76` in release0176-97; tag `v0.1.76`).
  Player-facing entries: P1926 (missing walls / other stages through walls: r_chainlist off), P1925 (CS:S content automount).
- Progs (release build): qwprogs `f2e38062`, csprogs `808c08a7`, menu `9825990a` (QC source unchanged since 0.1.75; the version differs).
- Engine **3a89ddf29** (tag patch-1926; stamp `git-9196-patch-1916-10-g3a89ddf29`). Linux drop from the bullseye chroot (gates all PASS);
  win64 cross-build.
- Launchers unchanged (13e73277 Linux / 8de13397 Windows bootstrap reused).
- Prepared `66b161b27cfc96d2cc6a13ab568ed0e5c99e305e82bafe50784b6bfbe135f7d0`; previous feed 0.1.75; 1307 objects; `-MaxTotalMB 160`
  (stage 130.0 MB). Receipt `36d1bb00`.

| Artifact | Bytes | SHA256 |
|---|---:|---|
| `ftesurf-0.1.76.7z` | 80,303,157 | `fe353e0f4779a8e8804e1e1f098c0482ff4e5ca75e6589dce0675d53ff67d84f` |
| `ftesurf-0.1.76-linux-x86_64.tar.xz` | 80,733,192 | `8884c00db2064e1832603150143a3e8126f561fc6f647996bca8d1427f60f52e` |
| `WOS-Launcher-0.1.76.exe` | 3,600,384 | `c8ce46f06b53ed9f5cbb35e55948b52e17dbcf01b84e6668e8325a0df46f83ff` |
| `WOS-Launcher-0.1.76-linux-x86_64` | 4,091,480 | `7add78133cd4fd0ff1d716191c96ec70f4e81d9b1af553fed51401969c1b3bb9` |

## Acceptance

- Preflight PASS (2 patches). Prepare gates 1-4 PASS, 0 warnings in all three programs, Linux gates PASS. `-PublishPrepared -DryRun`
  1307 objects; publish `-VerifyFull` rc 0; release_smoke linux64 1401 / win64 1400 managed files rehashed; live feed reads 0.1.76.
- Linux game smoke PASS (quit rc 0, stamp in log, eye 64 then 28). Wine smoke: game rc 0 (outer rc 1, the known false alarm).
- P1926 rig (ENGINE_PATCHES Patch 1926): surf_cement save 2 fresh load in noclip, r_chainlist 1 = left wall, floor and far wall missing at
  50 fps; the new default (0) = whole corridor at 631 fps. P1925 rig: surf_beginner with fs_addons.txt lacking CS:S, 0 unresolved
  materials and 0 missing models (5 and 4 with fs_cssauto 0).
- Built and published while Lex played, on his word.

## Lobbies

Progs only, all 12 restarted 13:23Z (tools/deploy0176.sh). Lex said "force update now" during the 20 min empty wait; the wait had just
run out, so the deploy went on itself: 60 s and 10 s notices to the 2 players on. qwprogs `f2e38062` over `1e6f0be0`, csprogs `808c08a7`
over `5e04be4e`. Backups `*.pre0176-20261129T130114Z`; data tar /srv/nvme/agent-work/release0176-97/data-pre0176-20261129T130114Z.tar
(232 files, 299M). codes.txt: 0.1.76 csprogs appended (200 lines). Engine pair unchanged (83b65d72 / b2358a53). After: 0 error lines in
every server<N>.log since its restart, lobbies.json lists 12.

## Open

- P1911's world batch list is off, not fixed: a batch filled outside the list after a map load is still to be found (r_chainlist 1 shows
  it). Lex: "we'll fix it next time".

Lex's dev install: the published Linux build at 13:01:23Z (install-dev0176-playing.sh, the open-game check skipped on his word;
*.pre0176-20261129T130123Z).
