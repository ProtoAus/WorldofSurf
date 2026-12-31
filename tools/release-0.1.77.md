# World of Surf 0.1.77 delivery

Published 30 Nov 2026 (UTC) at **00:09:41 UTC** (worldofsurf-b7) from the Linux PC, one sealed candidate, no rebuild. Lex: "bundle all
newest updates and make a new release, update the backend, and update the lobbies". Page: <https://proto.bar/ftesurf>.

- Version **0.1.77** (QC build 104). Frozen QC `93d20738` = main at the cut (branch `release-0.1.77` in release0177-b7; tag `v0.1.77`).
  Player-facing entries: P1942 (binary prediction phase), P1941 (lobby pose stagger, stable shared colours), P1940 (Momentum BHOP-HL1
  board), P1939 (old clients' rate lifted on lobbies, cmd rate choke causes, cl_status rates), P1938/P1937/P1928 (r_latewarp), P1936
  (fps floors at the tick rate), P1935 (200,000 B/s rate defaults, net_graph choke), P1932 (Source episode mounts), P1931 (finish
  messages).
- Unmerged worktree work left out: the pi.dev crew branches crew/task-2-shadow-integration and crew/task-6-lightmapped-selfillum are
  marked active/unpublished by their owners. P1894 (stutter-97) shipped folded into P1899 earlier.
- Progs (release build): qwprogs `1d4c4934`, csprogs `5851689c`, menu `d7536396`.
- Engine **adcccf37f** (tag patch-1942; stamp `git-9208-patch-1942-0-gadcccf37f`). Linux drop from the bullseye chroot (gates all PASS);
  win64 cross-build.
- Launchers unchanged (13e73277 Linux / 8de13397 Windows bootstrap reused).
- Prepared `cc1ba9c005ae3d0738aabe8c4b21c56ced474034e91198ed960871db273f59a7`; previous feed 0.1.76; 1307 objects; `-MaxTotalMB 160`
  (stage 130.1 MB). Receipt `a5b202ef`.

| Artifact | Bytes | SHA256 |
|---|---:|---|
| `ftesurf-0.1.77.7z` | 80,310,148 | `b18d4d908724c4ae7d73c0983f17c6214b7d1ab83f8d6617d006cc22d28e0e5e` |
| `ftesurf-0.1.77-linux-x86_64.tar.xz` | 80,743,532 | `2e7f5879f97307e4db00ed746a6485d21bed743debd65e3dbefb178831dd78b0` |
| `WOS-Launcher-0.1.77.exe` | 3,600,384 | `c8ce46f06b53ed9f5cbb35e55948b52e17dbcf01b84e6668e8325a0df46f83ff` |
| `WOS-Launcher-0.1.77-linux-x86_64` | 4,091,480 | `7add78133cd4fd0ff1d716191c96ec70f4e81d9b1af553fed51401969c1b3bb9` |

## Acceptance

- Preflight PASS (11 patches) after splitting P1942's 260-char point and ordering `## next` by patch (main 93d20738). Prepare gates 1-4
  PASS, 0 warnings in all three programs, Linux gates PASS. `-PublishPrepared -DryRun` 1307 objects; publish `-VerifyFull` rc 0;
  release_smoke linux64 1401 / win64 1400 managed files rehashed; live feed reads 0.1.77.
- Linux game smoke PASS (stamp in log, eye 64 then 28). Wine smoke: game rc 0 (outer rc 1, the known false alarm).
- Live check after the lobby swap: the published client on lobby 1 read `Effective rate 200000`, the P1939 choke line, and svc 95
  (P1942 binary phase) in place of the text stat.

## Lobbies

Engine + plugin + progs, all 12 restarted 00:17:10-00:17:30Z (tools/deploy0177.sh, lobbies empty): fteqw-svarm64 `7c9d3818` over
`83b65d72`, fteplug_hl2_arm64.so `c94db873` over `b2358a53`, qwprogs `1d4c4934` over `454e7a27` (P1941 lobby build), csprogs `5851689c`
over `808c08a7`. Gate (nanopi:/srv/nvme/agent-work/eng0177-20261130-b7, worldofsurf-62's recipe via c9's eng0174.sh): 7-map
pm_dettest + 36 pm_verify lines identical, both canals saves EXACT REPLAY (785/785, 20162/20162), extras identical. codes.txt 201 lines.
After: 0 restarts, `Exe: FTE git-9208-patch-1942-0-gadcccf37f` and 0 error lines in every server<N>.log, lobbies.json lists 12.

## Backend

No generation for 0.1.77: Lex folded the native re-pin into the next generation with real changes (worldofsurf-62); gen1940 stays
live with the new lobby binary. Lex's dev install: the published Linux build at 00:12:14Z (install-dev0177.sh; *.pre0177-20261130T001214Z).
