# World of Surf 0.1.73 delivery

Published 28 Nov 2026 (UTC; 28 Nov in Lex's time zone too), completing at **12:19:03 UTC** (worldofsurf-33) from the Linux
PC, one sealed candidate, no rebuild. Lex: "wrap them all up (Weapon Workshop, Canals performance, anti-cheat, and anything
else), make new version and push a release to the lobbies and website and launcher". Page: <https://proto.bar/ftesurf>.

- Version **0.1.73** (QC build 104). Frozen QC `22eb439e` = main at the cut (branch `release-0.1.73` in release0173-33;
  tag `v0.1.73`). Player-facing entries: P1890 (menu highlights, sky-room sun; another session), P1880 (bhop_canals
  all-effects performance, P1880-P1892 by worldofsurf-97, incl. BrightZenith's bundle as P1892 on Lex's "include all"),
  P1870 (watch uploaded TAS runs; backend, live since 11:28Z), P1863 (save while a load is opening; worldofsurf-62, lobby
  half live since 07:42Z), P1862 (CS:GO weapon workshop; worldofsurf-28), P1861 (CS:GO glove crash).
- Progs (release build): qwprogs `bed635e8`, csprogs `9d0dd4ae`, menu `29f49da8`.
- Engine **957174a81** (patch-1799 + 80: P1880-P1892 records over the P1862 merge cbedfd9d6 and P1861/P1867 records);
  stamp `git-9150-patch-1799-80-g957174a81`; Windows cross-build (hl2 plugin links; 97 could not link it locally) and the
  bullseye Linux drop (gates G7-G10 PASS).
- Launchers unchanged (13e73277 Linux / 8de13397 Windows bootstrap, reused from 0.1.72).
- Prepared `579b2abd78dc098bd94e2befcc6e1e75213f50f93fef4a17502a67d7732c79f9`; previous feed 0.1.72 `897b3b7c`;
  1306 objects, 1407 files; `-MaxTotalMB 160` (stage 129.8 MB). Receipt `2da5773b`.

| Artifact | Bytes | SHA256 |
|---|---:|---|
| `ftesurf-0.1.73.7z` | 80,258,781 | `a2e42408089ce321ee9bd72dc202b555197ecbd856f5020461ac1af903b32fc1` |
| `ftesurf-0.1.73-linux-x86_64.tar.xz` | 80,681,640 | `6f30296e72ae2fc4237bc93a5ddff6590ab6ad971a68870ff97c03dc466ee4cc` |
| `WOS-Launcher-0.1.73.exe` | 3,600,384 | `c8ce46f06b53ed9f5cbb35e55948b52e17dbcf01b84e6668e8325a0df46f83ff` |
| `WOS-Launcher-0.1.73-linux-x86_64` | 4,091,480 | `7add78133cd4fd0ff1d716191c96ec70f4e81d9b1af553fed51401969c1b3bb9` |

## Acceptance

- Trial preflight PASS on main before canals (5 patches); final preparation gates 1-4 PASS (ship set: 160 shipped, 370
  denied, 137 runtime), Linux gates PASS; P1862's weapon_catalog/glove_catalog glsl in both stages; `-PublishPrepared
  -DryRun` 1306 objects; publish `-VerifyFull` rc 0; release_smoke linux64 1400 / win64 1399 managed files rehashed; live
  feed reads 0.1.73; game and engine main unchanged at the publish (peers held pushes from the freeze to "0.1.73 cut").
- Linux game smoke PASS (no Wayland abort, quit rc 0, stamp in log, surf_prelude eye 64 then bkz_goldbhop_gs eye 28).
  Wine smoke of the Windows stage: game rc 0 (outer rc 1, the known false alarm).
- Peer evidence on the landed code: P1862 two review rounds + fix round, 14 arms on the merged bytes, graded silencer
  arms (a dropped right-click under load is pre-existing, SV_ShootFrame, not this merge); P1880-P1892 two review passes
  (fixed: a `far` <windows.h> macro clash, portal+water shadow state, map-change flushes), BIH physics check vs the lobby
  engine 7b08b0476: pm_dettest 9 maps, 82 pm_verify verdicts, 10 of Lex's canals saves through pm_recsim, all identical.
- The release patch notes lacked a canals entry (97 landed none); this record adds "P1880 Faster bhop_canals with every
  effect on" under 0.1.73 so later feeds list it.
- Builds and smokes ran at nice 19 beside Lex's Half-Life on his say-so ("don't wait for my HL ... lower priority").

## Lobbies

Restarted 12:42:47-12:43:06Z (after the 20 min wait for empty lobbies ran out with 3 players on; they got the 1 min and
10 s notices); tools/deploy0173.sh in release0173-33.

- PROGS ONLY: the release's qwprogs `bed635e8` (carries P1862's shared VM_Range for faction arms 50-62 and P1863) / csprogs
  `9d0dd4ae` over `e7884e33` (0.1.72 + P1863) / `bd41fc6c`; backups `*.pre0173-20261128T122102Z` (rollback line in
  artifacts/deploy0173.log); data tar `/srv/nvme/agent-work/release0173-33/data-pre0173-20261128T122102Z.tar` (213 files,
  281 MB). Lobby engine unchanged: fteqw-svarm64 `df333e50` (7b08b0476, patch-1799-39) -- gen1858 pins it as surfd's verifier.
- codes.txt: 0.1.73 csprogs appended at 12:21:03Z (193 lines; backup `codes.txt.pre0173code-20261128T122102Z`); hash named
  to worldofsurf-62.
- After: 12 lobbies answering (a player back within a minute); every server<N>.log tail clean, stamp patch-1799-39.
