# Backend handoff delivered together — 10 November 2026 UTC

## 2 Jan 2027: LIVE 02:37:47 UTC — 0.2.28 on the lobbies, P3082 to P3084 (Claude Code, kit FTESurf-private/worktrees/rel0228-cc)

The lobbies' qwprogs.dat (sha256 fd72ec50, before it c63b7318) and csprogs.dat (bb00e022, before it 3f43e53b), and the csprogs line in codes.txt. 0.2.28 was public from 02:26 UTC; eleven empty lobbies changed between 02:29:37 and 02:30:05 UTC, and lobby 8 at 02:37:47 UTC, restarted under its one idle player at the owner's word. The server program stays 0c8c431a and the HL2 plugin af6d7689. No setting or website change.
- **Way back:** `roll.sh back yes` in that kit puts the two files and the old codes.txt back; then restart the empty lobbies. Never run live. Clients of both versions play on either set.

## 1 Jan 2027: LIVE 19:51:45 UTC — 0.2.27 on the lobbies, P3071 and P3078 (Claude Code, kit FTESurf-private/worktrees/rel0227-cc)

The lobbies' HL2 plugin (sha256 af6d7689, before it d6f5d330), qwprogs.dat (c63b7318, before it 8dca8114) and csprogs.dat (3f43e53b, before it 22a8b6d1), and the csprogs line in codes.txt. 0.2.27 was public from 19:29 UTC; eleven empty lobbies changed between 19:36:55 and 19:37:24 UTC, and lobby 12 at 19:51:45 UTC, after its player had left. The server program stays 0c8c431a, so the opt-in movement trial of P3075 (1026) is not on the lobbies. No setting or website change.
- **Maps:** the 11 maps with an empty game lump (bhop_corrida and ten more) now load; before, a request for one of them ended the lobby, and lobbies 6, 8 and 12 were down for over two hours on 1 Jan.
- **Asking a lobby:** 15 status or rcon packets within 30 s from one address and it blocks that address for 24 hours (`SV_DetectAmplificationDDOS`). A rollout watch did that to 127.0.0.1, which the directory's rcon uses too; a restart clears it. Wait on `/lobbies.json` and give a script its own source address.
- **Way back:** `roll.sh back yes` in that kit puts the three files and the old codes.txt back; then restart the empty lobbies. Never run live. Clients of both versions play on either set.

## 1 Jan 2027: LIVE 09:39:49 UTC — 0.2.26 on the lobbies, P3067 and P3068 (Claude Code, kit FTESurf-private/worktrees/rel0226-cc)

Only the lobbies' csprogs.dat (sha256 22a8b6d1, before it 821ef435 of 0.2.25) and its line in codes.txt. 0.2.26 was public from 09:35 UTC; the lobbies changed between 09:39:20 and 09:39:49 UTC, all with nobody on them. No engine, qwprogs, setting or website change: 0.2.26 has the engine programs of 0.2.25, and the lobbies' qwprogs.dat is P3066's, which differs from the release's only in the date it was compiled.
- **Way back:** `roll.sh back yes` in that kit puts 0.2.25's csprogs.dat and the old codes.txt back; then restart the empty lobbies. Never run live. Clients of both versions play on either file.

## 31 Dec 2026: LIVE 20:55:28 UTC — P3066 a run continued from a save keeps its replay (Claude Code, kit FTESurf-private/worktrees/lob3066-cc)

Only the lobbies' qwprogs.dat (sha256 8dca8114, before it 0ec85995 of 0.2.25). No client, engine, setting or website change. The file came at 20:45:33 UTC; 11 empty lobbies ran it by 20:46:03 UTC, lobby 1 had a player and followed once it was empty.
- **Before it:** all 266 recordings came out the same with the old and the new file, on x86 and ARM; a player with the public client stayed on a private lobby while the file changed and through three map changes.
- **Still to look at:** the first real run continued from a save on these lobbies: its replay has to be on the website.
- **Way back:** `roll.sh back yes` in that kit puts the file of 0.2.25 back and restarts all 12, only while nobody is on any of them. Never run live. The way back to 0.2.24 below needs this one first.
- **Learned:** a lobby stops answering an address that asks for its status too often in a row, for a day or more. The CPU-core script asks from the same address, so repeated checks on the Pi left it blind on five lobbies; they were restarted empty by 20:58:33 UTC. Count players with the site's lobby list instead.

## 31 Dec 2026: LIVE 14:26:15 UTC — 0.2.25 on the lobbies, P3062 to P3065 (Claude Code, kit FTESurf-private/worktrees/rel0225-cc)

0.2.25 was public from 14:14 UTC; the lobbies changed between 14:25:44 and 14:26:15 UTC, all 12 in one go while nobody was on any of them. No website generation, no lobby setting.
- **Movement changed at linked doors, for a stuck player and when crouch is let go**, in the lobbies and in the checker, which is the same program. Right before the change every recording of the new movement came out the same with the old and the new program, on x86 and ARM.
- **Way back:** the 0.2.24 files, `rollout.sh back yes` in that kit. It only goes ahead while nobody is on a lobby and no run waits for its check, and changes the checker and all 12 lobbies together: the old checker would put good runs of a new lobby on HOLD. It was tried with a stand-in only.

## 31 Dec 2026: LIVE 04:50:30 UTC — 0.2.24 on the lobbies, P3055 to P3061 (Claude Code, kit FTESurf-private/worktrees/rel0224-cc)

0.2.24 was public from 04:47 UTC; the lobbies changed between 04:49:53 and 04:50:30 UTC, empty ones first and without an announcement. No website generation, no lobby setting.
- **Still to look at:** the first finished runs of real players in cs16-v1 and ag-*-v1. There were none before the change, so no old run needs the code that went.
- **Way back:** the 0.2.23 files, `delivery.py rollback` in the stage folder of kit rel0224-cc on the Pi, then restart the lobbies. Kept until nobody needs them.

## 31 Dec 2026: LIVE 02:58:43 UTC — P3057 the website's replay viewer is our own code (Claude Code, kit FTESurf-private/worktrees/backend1231-cc)

surfd generation 384bafb9 follows 9b70e937. Closed for 18.5 s with nobody on a lobby; the public page has the new files since 03:00:10 UTC at the latest.
- **Changed, against the live files:** web/watch.html and web/watch.js as on main (7e72e111), and templates/admin_watch.js, the admin review page's own build of the
  same viewer (not in this repository, sha256 01dfa04f). No server code, job, reader or database change. Main's other surfd differences are not live, as before.
- **Checked on the real site:** the eight page files from outside at both addresses, plain and compressed; security headers unchanged; in Chromium one run each on
  surf_utopia, bhop_everfast and surf_starlight (103 MB): map, playback, seek, all four cameras, no console error; the board and its 3D link; no error in the site's log.
  The admin's page only by the hash of its script (it needs a login). It logs one 404 for /viewer-index.json, which its host does not serve, as the old one did.
- **Way back:** on the Pi `agent-work/backend1231-cc/way-back.sh go` (this kit's `cutover.py rollback` to 9b70e937, by itself at the first moment with nobody on a
  lobby). Tested in the drills and with a private page folder, never run live. Going further back starts with this step. Keep agent-work/backend1230-cc on the Pi.
- **The page files are nginx's:** a switch or a way back shows on the public page only when ftesurf-board-follow.timer has run (every 5 minutes).
- `publish_board.py --commit` refuses: generations built from the live files name no source commit. It would take a true record of where the page files come from
  and a matching rule in the publisher; do not fill in a guess.
- **Next generation:** build it from the live files again, or the old third-party viewer comes back on the admin page. Also open there: doubled words in
  REVIEW_VIEWER_CSP, and board.css names a font the admin page cannot load.

## 30 Dec 2026: LIVE 20:21:58 UTC — P3054 a lobby engine without the older movement (Claude Code, kit FTESurf-private/worktrees/rel0223-cc)

The movement with numbers up to 24 is gone from the lobbies too. 0.2.23 was public from 20:08 UTC; the lobbies changed between 20:21:21 and 20:21:58 UTC, empty
ones first and without an announcement. No website generation changed.
- **Gone live without real runs, by Lex's word:** at the change only Surf (26) had finished runs of real players, all PASS. bhop (25) followed at 21:54:56 UTC
  (bhop_everfast, PASS). The first ones of ahop (27), Trick (28) and the rest (30) still have to be looked at on the website. HL2 (29) cannot be replayed by any version.
- **After it `sv_newmovement 0` is no way back.** The way back is the 0.2.22 files: `delivery.py rollback`
  in the stage folder of kit rel0223-cc on the Pi, then restart the lobbies. Kept until nobody needs them.
- lobby.cfg does not name `sv_newmovement` any more. With the 0.2.22 engine that is the same: 1 is its default.
- SURFD_VERIFIER_OLD must stay set. A server from here answers every run up to number 24 with "needs the older build". ftesurf-ops/verifier-p3039
  on the Pi and Archive/wos-verifier-p3044 on the PC are the only programs that can still replay those runs: do not delete them.
- Acceptance: tools/pigate.sh (see its header), surfd/test_sweep.

## 30 Dec 2026: LIVE 12:03:20 UTC — P3046 the new movement is on (FTESurf-worktrees/mover-1229-cc)

All 12 lobbies run it (kit FTESurf-private/worktrees/rel0222-cc). 0.2.22 was public from 10:39:46 UTC. Nobody was on a lobby, so nothing was announced:
the new files went in with `sv_newmovement 0`, each lobby was restarted and checked, then the setting became 1 and each was restarted again.

**The way back has a fixed order**, because each step holds the next one up. All three steps have never been run in a row.
Since 0.2.23 the lobbies' own way back comes first (kit rel0223-cc, above): it brings the 0.2.22 files, and only from those can step 1 begin.
This kit's `delivery.py rollback` refuses as long as anything newer is live.
1. Lobby files: `switch.py off`, `delivery.py rollback`, restart the lobbies (kit rel0222-cc, stage folder on the Pi).
2. The recording reader and SURFD_VERIFIER_OLD: `after-swap.sh undo` (kit backend1230-cc). It was run once on the live Pi, by itself.
   The TAS index goes back with `tasindex-live.sh undo`, at any point.
3. The website: `activation/cutover.py rollback`, with nobody on a lobby. It refuses while the new tools/reccheck.py is in place, and so does
   its `audit`; pi/audit-reader.py in the kit is the same audit for the new reader. After the first new ahop run, before this step:
   boardarchive.py restore per map, see P3045 below.

The movement alone goes back without any of this, but only on a 0.2.22 engine: `sv_newmovement 0`, see "Back" below.

`sv_newmovement` is 1 by default in the engine and in lobby.cfg. No days of notice (Lex, 30 Dec): website, release and lobbies follow each other.
- Order: the website of P3045 below, then the release, then the lobbies. A game up to 0.2.21 cannot join a lobby with the new movement.
- **An engine from P3046 on switches a lobby by itself**, also when its lobby.cfg does not name the setting (the one of 0.2.21 does not). To
  swap the engine first and the movement later, the lobby's cfg needs `set sv_newmovement 0` until then.
- **Release first, then wait, then switch.** A 0.2.21 game that a lobby refuses goes back to its title screen without a word; the
  reason stands only in its console, and whoever is on a lobby while it changes over may not get even that. The server cannot
  change it. But that game asks for a new version every ten minutes while it plays and then shows "World of Surf ... is out, F2:
  update now, and come straight back here". So let the release be out for at least 15 minutes, say it in the lobbies
  (tools/lobby_announce.py), and change over after that.
- The website's checker starts its server without naming the setting. Its answers do not depend on it. tools/tasverify.py does
  name it now, by the number in the project.
- Paused runs from before stay on the disk, their players are told on the map; `run_resume_notice` stays empty. Going back to 0 lets them go on.
- Back: `sv_newmovement 0` in lobby.cfg and a restart, or by rcon and a map change. It needs no other program.

## 30 Dec 2026: LIVE 11:53:41 UTC — P3045 a board of its own for the new ahop (generation 9b70e937; Claude Code, kit FTESurf-private/worktrees/backend1230-cc)

OPEN at 0 players in 17.5 s, audit PASS. The two columns and two indexes were made at 09:26 UTC. The new tools/reccheck.py and SURFD_VERIFIER_OLD
went in at 11:58 UTC, and the check job of 12:00 ran through. SURFD_VERIFIER_OLD is ftesurf-ops/verifier-p3039 on the Pi: the lobbies' own
server of 0.2.21 (patch-3039), not the patch-3044 build named below; for numbers 18 to 24 both give the same bits. tasupd, tasrevd and tasindex
run this commit.

The new movement code has number 27 on ahop, and its times go on a fresh board; the old times stay as "WOS, before the new
ahop". Which board a run is on follows the number it was made with (surfd/moverboard.py): until a lobby posts the first new
ahop run nothing looks different, with that run every ahop map's old times step aside. Every other board
stays one for old and new times: Surf (26), bhop (25), Trick (28), HL2 (29) and every kind of play with number 30 (Lex, 30 Dec 2026); test_moverboard holds that.
- **This must be live before any lobby runs `sv_newmovement 1`.** A lobby that finds an older surfd goes back to today's ahop
  movement by itself (`sv_newahop_hold`), so the wrong order loses nothing; a new run posted anyway is refused, not mixed in.
- Runtime members: surfd.py, lobbyrace.py, moverboard.py (NEW), boardarchive.py; web/board.js. surfd imports moverboard and
  boardarchive at startup, so both must be in the manifest.
- Hand schema step BEFORE staging, as for P2292 (backup, sweep lock, nobody on a lobby; the two indexes read the whole runs
  table once): ALTER TABLE runs ADD COLUMN mover INTEGER NOT NULL DEFAULT 0; the same on replays; CREATE INDEX runs_ahopnew and
  runs_ahopold (the exact DDL is moverboard.columns; it writes nothing when all four are there).
- Then tasupd (surfd/tasupd.py; its store gets a `mover` column at start, read from the stored files) and tasindex (with
  recpublic.py, moverboard.py and boardarchive.py beside it, tools/tas-uploads.md).
- Acceptance: surfd/test_moverboard, test_join, test_board, test_tasindex, test_tasupd, test_boardarchive; tools/test_surfd_deploy.
- Back for good, per map: `boardarchive.py restore --map M --label ahop-old --park-live-as ahop-27 --apply`.
- **Old recordings.** The P3045 server no longer replays movement numbers below 18 exactly (our own box sweep). Before it
  becomes SURFD_VERIFIER on the Pi: keep the server built from patch-3044 (8938d4bab, the last one that replays every number)
  with the qwprogs.dat and cfg/ of game commit 6aa85210 in a folder of its own, and set SURFD_VERIFIER_OLD to it or to a small
  script that starts it there. The line goes into surfd.env, not into the environment of the sweep job: the guard that starts
  the job passes only three variables on. surfd/sweep.py then sends every run up to number 24 to it. Without it nothing is lost: such a
  run answers "needs the older build", keeps the verdict it has; one without a verdict stays unverified until an admin Re-check after the old server is set.
  A Linux x86-64 build of it with all it needs is kept on the PC in Archive/wos-verifier-p3044, with hashes, a start script
  and the two sources; an arm64 one is not in it (no such compiler there), USE.txt says how to build it on the Pi.
  Members: surfd/sweep.py, surfd/admin.py. Acceptance: surfd/test_sweep, surfd/test_admin_explain; tools/pigate.sh
  (its older values do not hold any more, see its header).
- **Slow walk.** tools/reccheck.py (beside the game) and tools/tasrev.py (with tasrevd) must be of this commit before a lobby
  runs 27: they know the fourth key bit. Acceptance: tools/test_reccheck, tools/test_tasrev, surfd/test_tasrevd.

## 27 Dec 2026: LIVE 08:03:53 UTC — P2870 sweep asks once a pass, P2872 momgrab reads its state when it changed, P2874 room for a slow core (generation 594eb750; Claude Code, kit FTESurf-private/worktrees/backend1227b-cc)

OPEN at 0 players in 14.75 s, audit PASS. A sweep pass on a small core went from 189 s to 22 s. `surfd/surfd.py`, `surfd/momgrab.py` (d6c722a7) and `surfd/simcheck.py`. No schema, table, wire, route or reader change; rollback is code only. The demo watcher (momrequests.service) already runs the new momgrab.py under an admission folder of its own. P2873, on the Pi only: every background job of the account runs at nice 19 on cores 0-3; keep `nice -n 19 taskset -c 0-3` in a new crontab row.

## 27 Dec 2026: LIVE 06:21:30 UTC — P2837 surfd keeps its database open between requests (generation b1afb2cd; Claude Code, kit FTESurf-private/worktrees/backend1227-cc)

OPEN at 0 players in 13.8 s, audit PASS. `surfd/surfd.py` only (b16283b6, merged onto the live generation 78975a47's own file), and the server route's `--max-requests` 5000 -> 50000, jitter 500 -> 5000. No schema, table, wire or reader change. The live worker went from 22.5% to 9.2% of a small core at the same 16 requests a second. Rollback is code only.

## P2676 — pending: Surf 24 and replay viewing copies

Coordinate the matching client, recording readers (`tools/reccheck.py`) and native
verifier before changing lobbies. Rehearse old and new recordings on the target
machines first. Old clients cannot play on mover 24. Allow runs to finish on the
previous version: exact saves require their original mover. Preserve the original
files and binaries; do not relabel or convert old saves.

The board, TAS downloads and indexer share `surfd/recpublic.py`. Ship it with
`tasupd.py` and `tasindex.py` from the same commit. Follow `tools/tas-uploads.md`
for isolated Python packaging and an offline recheck of existing copies before
switching. Verify temporary spool space, conditional requests, response lengths,
normal and slow playback, and local camera recovery. Refresh download caches;
previous downloads cannot be recalled. The viewing copy is not a verification
input. Check the current live generation separately; do not replace it wholesale.

## 23 Dec 2026: NOTHING TO DEPLOY — P2212 source is on main (live since 6 Dec)

`surfd/surfd.py` (`board_player`, the `/api/board` rows, `submit_run`'s blank name) with `surfd/test_boardids.py`. A generation built from main no longer drops it, but main's `surfd.py` still differs from the live one elsewhere: keep starting from the live files.

## 23 Dec 2026: NOTHING TO DEPLOY — P2208, P2209 and P2213 source is on main (live since 6 Dec)

`surfd/momwatch.py`, `surfd/momprofile.py`, `surfd/mapnew.py` and `tools/momfetch.py` are now the live runtime's own bytes; until today main still had the versions without the shared request budget. `surfd/mapwatch.py` is main's copy plus P2208's hunks, NOT the live one: the server keeps its held `mapwatch.py`, so a generation still starts from the live files. `momprofiles.scan_mode` already exists on the live database.

## 23 Dec 2026: LIVE 03:31:31 UTC — P2647 a chapter's spray can or Beta House for a medal on every level of it (generation 4e5c124d; Claude Code, kit FTESurf-private/worktrees/backend1223c-cc)

OPEN at 0 players in 14.3 s, audit PASS. Story and profile replies are the same as before the swap, no reward was removed, and there were no 503s after opening through two sweeps. New items appear when a player next signs in; nobody had by 03:41 UTC, so no grant under the new rule has been seen live yet.

**Generation 6ca9769c (kit backend1223b-cc) is SUPERSEDED: never install or activate it.** It was built from 98b03da7, before Beta House was included, and was never installed.

`surfd/inventory.py` (`chapter_rewards`) and `surfd/surfd.py` (`_story_calc` adds `need` per chapter), 98b03da7 + cd6958b6 merged onto the live generation 47d1fbe7's own files. No schema, table, wire, reader or route change: `need` is not served. Any medal on every level the chapter offers earns its spray can (Story 2-7 and 9, Events 1-4) or Beta House (Story 8), whatever the trophy gate says; a level without a map, without timing zones or without a decidable challenge is not asked for. Items already granted stay; the stick and bat still come with the first Story medal. Note: Events 4 offers only one such level today, so that one medal earns its can until more of its maps are named and zoned. Before this a can or Beta House came when its chapter opened. Rollback: at 0 players, code only, to 47d1fbe7; items granted meanwhile stay. Check: `cd surfd && python3 -m unittest test_inventory` (38) and `python3 -m unittest test_story` (59).

## 22 Dec 2026: LIVE 23 Dec 02:26:30 UTC — P2641 rocket launcher gift, item 21 (generation 47d1fbe7; Claude Code, kit FTESurf-private/worktrees/backend1223-cc)

OPEN at 0 players in 13.5 s, audit PASS. `account_arms` exists and is empty: nobody has been given the launcher yet (Admin > Accounts > Give). On the live database, every linked account's inventory reply without `rl=1` is byte-identical to a61387db's. a61387db stays OPEN as the rollback target and was rehearsed on a migrated copy; rollback is code only and keeps `account_arms`. Was pending:

`surfd/inventory.py`, `surfd/social.py`, `surfd/surfd.py` (3-way merge into the live runtime's files). New item 21 Rocket launcher, a prop (Admin > Accounts gets Give/Revoke for it from the catalogue). Startup runs `inventory.ensure_arms_schema` once, in its own transaction: it creates the additive `account_arms` table (CHECK item=21); no other table changes, no copy. 21 goes only to a reader that asks with both `gear=1` and `rl=1` (the poll, inventory and menu presence forms; public profiles always, their readers skip ids they lack); the menu's gift list drops it without `rl=1`; equip refuses it (the player types `rocket`). Old lobbies and menus get exactly what they got before, so the generation, the lobby progs and the client release can go in any order (a P2641 lobby against the old service: the launcher stays admin-only there). Rollback: the old service ignores `account_arms`; keep the table. Check: `cd surfd && python3 -m unittest test_inventory` (36) and `python3 -m unittest test_social` (93).

## 22 Dec 2026: LIVE 23 Dec 02:26:30 UTC — P2628 profile rows `legs=main` (generation 47d1fbe7; Claude Code, kit FTESurf-private/worktrees/backend1223-cc)

Checked from outside: `legs=main` echoes `rows_legs` "main" and returns exactly the unfiltered list minus its stage rows (359 of 1,460 on one profile); without it the rows are as before, plus the empty `rows_legs` key; a bad value is a 400. Was pending:

`surfd/surfd.py` only (the /api/board?player= branch): `legs=main` keeps track rows with leg 0 (main and bonuses), anything else but "" is a 400, and the reply echoes `rows_legs`. Not urgent: a client without the echo filters the rows itself and stops at the first stage row (surfd sorts stages last), so profiles are right before and after the swap. Test: `surfd/test_profile_filters.py` (class Legs).

## 20 Dec 2026: LIVE 11:46:30 UTC — P2485 bat, stick and lance as three gifts (generation a61387db, 0.2.2; Claude Code, kit FTESurf-private/worktrees/backend0202-cc)

OPEN at 0 players in 13.5 s, audit PASS with the P2485 smoke (a stick owner holds the bat, gear 1). Was pending:

`surfd/inventory.py`, `surfd/social.py`, `surfd/surfd.py` (3-way merge into the live runtime's files). New items 19 Baseball bat and 20 Jousting lance (Admin > Accounts gets Give/Revoke for them from the catalogue); Story chapter 1 now grants the stick and the bat. Startup runs `inventory.ensure_gear_schema` once, in one transaction: it creates the additive `account_gear` table (account_props keeps its CHECK(item=18) for older services) and copies every stick row to a bat row, an operator revoke included, bumping those accounts' revisions. Read-only count at 2026-12-20T04:52:04Z: 7 accounts hold the stick, none revoked. 19/20 go only to a reader that asks with the form field `gear=1` (on /api/social/poll once per request, not inside roster rows; on the inventory and menu presence forms); the reply's inventory objects then carry `"gear": 1`; old lobbies and menus get exactly what they got before, so the generation and the lobby progs can go in either order (a new lobby against the old service keeps "the stick brings the bat"; the lance then stays sv_adminstick_account-only). Rollback: the old service ignores `account_gear`; keep the table. While it serves, P2485 lobbies get no `gear` and treat the stick as bringing the bat (a bat revoke on a stick owner does nothing, lance gifts vanish), and operator stick gifts or revokes made then are not mirrored into `account_gear` (the copy runs once, when the table is born): after rolling forward again, give or revoke the bat on Admin > Accounts for any account whose stick an operator changed meanwhile (a stick earned by a Story medal then gets its bat on the next poll). Check: `cd surfd && python3 -m unittest test_inventory` (35) and `python3 test_story.py` (58).

## 19 Dec 2026: LIVE 16:48 UTC — P2468 Ahop maps in the library (Pi data only, no generation)

71 Momentum Ahop maps (VividWolf's 7 Dec stage, `ftesurf-ops/ahop-staging-20261207-vividwolf`) are in `momentum/maps`, `zones/online` and `ftesurf-site/zones`, placed with mapwatch's publish rule under its locks (receipt and scripts: Pi `agent-work/gsahop-1219-cc`). The lobby race table `ftesurf/data/mapmeta.txt` (SURFD_MAPMETA) has gamemode 9 on 64 more rows and two new rows (df_dfwc2021-2, df_poon-tech); old file `mapmeta.txt.pre2468-20261219T164827Z`. That column is what admits a non-`ahop_` map to the Ahop lobbies and its mapdl row: **anything that replaces this file must keep those rows** (never give a `bhop_` name mode 9: the client reads the ahop flag as Ahop-only). mapnew listed them at 16:58 UTC (98 Ahop rows).

Still pending for the next surfd generation (BACKLOG "Ahop and GoldSrc maps after P2468"): census Momentum gamemode 9 in mapwatch/mapnew and accept Ahop Beta rows, so new Ahop maps arrive without a hand install.

## 19 Dec 2026: P2468 GoldSrc maps on the lobbies (Pi data + surfd.env)

All 1,308 GoldSrc catalogue packages are staged in `ftesurf/downloads/goldsrc` (1,017 added from the R2 objects, xz and pk3 SHA-256 checked). Half-Life's valve/cstrike/czero assets (WADs, models, sprites, sounds, gfx; no configs, binaries or maps) are in `/srv/nvme/ftesurf-server/goldsrc-stock/Half-Life` (mode 700, proto). LIVE 17:43:04 UTC: `/srv/nvme/ftesurf-server/game/steam_libraries.txt` names that folder (lobbies resolve `steam:Half-Life/*` through it; their own gamedirs are unaffected), and `SURFD_GOLDSRC_STOCK='7'` in surfd.env (was '0'; backup Pi `agent-work/gsahop-1219-cc/surfd.env.pre2468-20261219T174304Z`; surfd reads it per request, no restart). The live `_join_goldsrc_installed` admits all 1,308 rows (was 291). Measured 19 Dec: a dedicated server runs a map whose stock files are missing (warns only), so a lobby that has not re-read steam_libraries.txt yet still hosts it. Roll back: '0' again and remove the file.

## 19 Dec 2026: LIVE 20 Dec 11:46:30 UTC — P2480 tournament draft clock waits out a surfd stall (generation a61387db, 0.2.2; Claude Code, root FTESurf-worktrees/lexlist-1219-cc/tourcrash)

Was pending:

`surfd/party_lobbies.py` only: `stall_pause` (new), `clock()` takes the room's `touched`, and `action()` selects it. A party room's draft turn (45 s) or blind stage (30 s) is lengthened by any silence longer than 15 s since the last signed member request, so a surfd stall or restart no longer uses up the turn and bans or picks a map for the player on turn (Lex's room, 19 Dec 12:44:34-12:45:15 UTC). Generation 412435dd's runtime `party_lobbies.py` (sha256 `7039be003c5b3d8569b51d02f4a33e95da5c68a9bd8ad809535fdc252e523616`) is byte-identical to main before P2480, so main's file can be taken as is; 3-way merge if the live file has changed since. No schema, lobby or client change; rooms drafting at the swap keep working (the new code reads only existing fields). Check: `cd surfd && python3 -m unittest test_party_lobbies` (55 tests).

## 19 Dec 2026: LIVE 11:31:29 UTC — P2459 lobby slow-practice replays on the TAS board (generation 412435dd)

Generation 412435dd (P2445, P2450, P2459) OPEN 11:31:29 UTC at 0 players, audit PASS. The backfill below ran with `--apply` at 11:32:57 UTC: linked 4 (replays 91435-91438), skipped 0.

### Was pending:

`surfd.py`: `_LEAF_OK` gains `tas`; submit_run keeps a `tas` leaf on the TAS board only. `admin.py`: the default review queue leaves out TAS replays, as its other lists do (`hold` still lists them). 3-way merge these hunks into the live runtime's files. No schema, lobby or client change. Until this is live, every lobby `host_timescale` finish still files with rep 0 (surfd.log "rejecting malformed rec leaf ..._tas.rec").

What changes besides the replay: the sweep verifies each lobby TAS finish, slower ones included (a replays row is filed for every finish). tasindex's code is unchanged, but its existing rule now has lobby replays to act on: a player's unrejected lobby TAS replay keeps an upload off that course's TAS slot, even a faster upload (BACKLOG "P2459").

After the generation is live, link the rows filed before it, from a checkout of this commit, in bash as proto. Pass the running service's surfd.py (the tool refuses one whose `_LEAF_OK` lacks `tas`) and the swap time:
`L="$(readlink -e /proc/$(systemctl show -p MainPID --value surfd)/cwd)/surfd.py"; B=$(date -d "$(systemctl show -p ActiveEnterTimestamp --value surfd)" +%s); test -f "$L" && echo "$L $B"`, then
`python3.11 -B surfd/p2459_tasleaves.py --db /srv/nvme/surfd/data/surfd.db --runs /srv/nvme/ftesurf-server/game/ftesurf/data/runs --before "$B" --apply --live-surfd "$L"`.
Without `--apply` it only reads. The read-only dry run at 2026-12-19T01:48:46Z found 4 rows to link, 0 skipped (all Proto's: monolith bonus 4, medley bonus 4, anubis stages 2 and 3; each file's digest is one of the account's installs). `--apply` prints each replay id and the row's earlier plat/pad/oldgame. Rollback: set those rows' `replay_id` to 0 and their marks back, then delete those `replays` rows and their `verdicts` rows. If a run ever went in before the generation, the sweep stored REFUSE "file missing or unusable name" with checked 1: set `checked = 0` on that replay to re-check it. lextest.md has the click check.

## 18 Dec 2026: LIVE 19 Dec 11:31:29 UTC (generation 412435dd, lobbies 11:37 UTC) — P2445 wooden stick

Apply the `surfd/inventory.py`, `surfd/social.py` and `surfd/surfd.py` changes to the serving generation **before** rolling out lobby progs. Startup adds `account_props` without changing existing item tables or the core schema version. Keep that table on rollback. The previous service does not understand inventory v5: roll back dependent progs first. The existing Accounts page gets Give/Revoke from the catalogue; no manual grants or database backfill are needed. Verify an earned item, a gift and a revoke with test accounts as in `tools/p2441-sticks.md`.

## 17 Dec 2026: LIVE 11:04:16 UTC — inventory, Story and Events (0.1.99)

The backend now serves the updated inventory, Story and Events progress, catalogue editor and Clean group presets together. The existing editor setting and catalogue were preserved. No schema change. The logged-out admin page redirected and its API refused access. Preset preview passed in isolation. See `surfd/STORY-EDITOR.md` and `lextest.md` for the signed-in preview without publishing.

The board followed the API deployment. All eight static files matched on both public aliases. Both ladders returned no-store responses for guests and known and unknown players. Chromium checks covered name search, saved player, Trophy leaders, My pick, opening a bonus and returning to Events, phone-width chapter jumps and clearing the selection across reloads. Rapid requests can hit HTTP 429; paced checks passed. Compare your own results with the game as in `tools/p2429-board.md`.

All 12 warned lobbies finished restarting at 11:06:10 UTC. Windows and Linux 0.1.99 went live at 11:20:10 UTC.

## 17 Dec 2026: LIVE 06:01:45 UTC — P2411 courses, P2414 leaderboards and P2415 rewards

The backend now serves course progress, leaderboard summaries and inventory rewards. Verified both public course feeds and all eight board files on both site aliases. For the same ranked course, the game and web APIs preserved the original rank, PB, leader and time ahead through a name filter. Check the rendered comparisons in the menu, lobby and browser as listed in lextest.md.

All 12 warned lobbies finished restarting at 06:04:42 UTC. Windows and Linux 0.1.98 went live at 06:08:27 UTC.

## 14 Dec 2026: LIVE 12:11:37Z UTC — P2332 Story progress and P2339 website viewer

Generation 5a45f313 includes the P2332 `surfd.py` delta merged into live 84ea9069 and the three P2339 `web/watch.{html,css,js}` files. Other runtime members unchanged, no schema change. The staged Story suite passed 55/55. Health, all six scheduled jobs and the live board publication were checked after activation. The 0.1.94 site supplies `viewer-index.json`; the index and all three viewer files matched over HTTPS. Chromium played record 90897 with no folders selected, both on first load and reload.

The matching 0.1.94 client and all 12 lobbies are live, including the P2331 engine and game code and both sides of P2334. The last lobby restarted at 12:17:06Z UTC.

## 14 Dec 2026: LIVE 02:51:14Z UTC — P2328 menu "Add friend" (worldofsurf-db): surfd generation 84ea9069 (Pi agent-work/gen2328-20261214-db; rollback swap2328.sh rollback -> 10b3f56e). Was:

surfd/social.py (WorldofSurf main, P2328): menu_target accepts op `add` with an 8/12-hex mark and menu_read runs befriend()
for it (refusals answer 200 with ok 0); surfd/test_social.py 93/93. Needs the next generation -- 3-way merge into the LIVE
social.py (start from 10b3f56e's runtime file; diff it against the main commit it came from first). The client half
(engine CL_FriendsSign op add, menu chip) rides the next client release; until both ship, the chip says so and works
on a lobby (cmd friend add).

## 13 Dec 2026: NOTE — lobby native is now 5b418b57 (worldofsurf-db)

Since 12:18:43Z UTC all 12 lobbies (and so the surfd sweep's verifier) run fteqw-svarm64 5b418b57 + fteplug_hl2_arm64.so
8427ac60, built from public ftequakers d768458c0 (patch-2315). Live vs candidate verdicts were identical on the known-good
set (13 maps) and the 39 newest recordings before the swap. The next generation records this native as its pin. Lobby
serverinfo fs_tickinput2 1 is on (lobby_local.cfg): main-course recordings now declare `tickinput 1` (P2280 readers,
live since gen0192, read them).

## 13 Dec 2026: LIVE 11:03:19Z UTC — 0.1.92 backend: P2292, P2296, P2298, P2280/P2289/P2305 readers (worldofsurf-db)

surfd runs generation 10b3f56e414cb45de27d4d3490b71e3ea6cdd19e = /srv/nvme/agent-work/gen0192-20261213-db/primary: live 971aa908's
runtime plus 21 members from WorldofSurf b1181fb0 (17 replaced, 4 added: recpublic.py, templates/_admin_marks.html,
admin_review.html, admin_board.html); surfd.py, admin.py and templates/admin_maps.html were merged with the live runtime's
own copies (see the Pi root's OWNER.md; the next generation must start from the live files, not main's). P2292 hand SQL
done 10:39Z with nobody on a lobby (DB backup surfd.db.bak-pre0192-20261213T103850Z). Readers reccheck/hidcheck/rcptcheck
from b1181fb0 in game/tools and reportd's two templates installed by the swap (backups in the root's swap/). Lex's Root
step 10:58:35Z (drop-in 76b6e1da). Postflight: no 5xx after reopen. 971aa908 (gen2287) stays OPEN as the rollback target:
`flock /tmp/surfd-sweep.lock sh /srv/nvme/agent-work/gen0192-20261213-db/swap0192.sh rollback`. Acceptance on the staged
runtime: test_admin, test_board, test_rank_run, test_tournaments, test_sweep, test_surfd, test_social, test_fullpics,
test_accounts, test_ksfimport, test_party_lobbies, test_tournament_pool, test_hidcheck, test_rcptcheck on the Pi; test_review,
test_recpublic, test_boardarchive, test_tasupd, test_web, test_sitenav, test_reccheck in a repo copy (the rest fail on the
live runtime too). Lobby game code (P2291) followed at 11:08Z. tasupd upgraded to b1181fb0 by Lex 12:43:14Z (install_tasupd.py
--upgrade-from 50366cf3..., run from a copy in /root; health ok). The three sections below are delivered.
`serverinfo fs_tickinput2 1` is now possible (readers live) and stays Lex's call. Next generation starts from 10b3f56e.

## 13 Dec 2026: LIVE 11:03Z (gen0192) — P2305 reccheck knows the `softbarrier` header key (worldofsurf-29)

Not live. The game tools copy of tools/reccheck.py (and the sweep's) must come from WorldofSurf main at or after the P2305
records commit in the same generation as the lobby progs that write `softbarrier 1` (P2305's run latch). Until then
the live reccheck logs "header key 'softbarrier' is not part of v9" per run (reccheck.py ~1110; logged, nothing
escalates it). No schema change. Acceptance: tools/test_reccheck.py (1505/0).

## 13 Dec 2026: LIVE 11:03Z (gen0192) — P2296 Online Players marks/links, P2298 champion full picture (worldofsurf-29)

Not live. Rides the next generation (from live 971aa908, with P2292's members); runtime members from WorldofSurf main at or
after this commit: surfd/social.py (online_players adds `who` and a public lobby's `addr`), surfd/steamsync.py
(full_pictures: the linked accounts' Steam `_full.jpg` as avatars/<hash>.full.jpg, its own pass inside the existing cron
run, budget = --pictures), surfd/surfd.py (game_avatar `size=full` serves it as image/jpeg). No schema change, no new
route (it rides /api/board), no new member file. Acceptance: surfd/test_social, test_fullpics, test_accounts,
test_inventory; test_ranked (its blueprint ban-route check fails on the base too). Older menus ignore the new fields.

## 12 Dec 2026: LIVE 11:03Z 13 Dec (gen0192) — P2292 admin review queue; run tags admin-only (worldofsurf-20; staged by worldofsurf-77 with the next update)

Not live. One generation from live 971aa908 (with P2289's and P2280's readers copied to the game tools folder in the same step).
- Runtime members from WorldofSurf main (this commit or later): surfd.py, admin.py, recpublic.py (NEW), lobbyrace.py,
  boardarchive.py, tournament_rules.py, tournaments.py, templates/_admin_style.html, templates/_admin_marks.html (NEW),
  templates/admin_review.html (NEW), templates/admin_board.html (NEW), templates/admin.html, admin_accounts.html,
  admin_maps.html, admin_run.html, admin_runs.html, admin_top10.html; web/board.js, web/board.css. surfd imports
  recpublic at startup, so the four NEW members must be added to the manifest.
- Hand schema step BEFORE staging, after the DB backup, under the sweep lock, with nobody on a lobby and no tournament live
  (the partial index reads the whole runs table, ~7-10 s holding the write lock): ALTER TABLE replays ADD COLUMN inev;
  CREATE TABLE review_seen; CREATE TABLE lobby_race_marks; CREATE INDEX runs_review (the exact DDL is surfd.py's
  replays_inev / REVIEW_SEEN_SQL / RUNS_REVIEW_SQL and lobbyrace.py's marks table; one transaction, refuses if any part
  exists). Afterwards the primary's startup writes nothing (test_review's query_only check).
- Reinstalls (Root): tasupd from this commit (its /run copy uses recpublic), reportd only for the Reports page nav tab.
- Acceptance on the staged runtime: surfd/test_review, test_recpublic, test_admin, test_board, test_boardarchive,
  test_rank_run, test_tournaments, test_tasupd, test_schema_compat, test_sweep, test_surfd; tools/test_sitenav.
- Order for the update: this generation first, then the lobby game code (P2291), then the client (P2289).

## 12 Dec 2026: LIVE 08:26:37Z UTC — P2287 Santa hat for signing in at the main menu (worldofsurf-77)

surfd runs generation 971aa908 (/srv/nvme/agent-work/gen2287-20261212-77/primary = 35937d65's runtime + inventory.py
e002a5b2 (live file + P2287 only, without P1903's Developer text) + social.py 2eaf2bf6), drop-in installed by Lex 08:26:07Z,
35937d65 stays OPEN as the rollback target (swap2287.sh rollback). The next generation starts from 971aa908. Postflight:
no 5xx after reopen; test_inventory (26) + test_social (92) passed on the staged runtime on the Pi. The section below is delivered.

Lex: everyone who starts the game and reaches the main menu with a linked account gets the Santa hat, Dec 1..Jan 8.
Deploy `surfd/inventory.py` + `surfd/social.py` from WorldofSurf 2e5708c8 (or later main) on top of the live 35937d65
runtime; no schema step. The signed menu presence heartbeat now calls `inventory.grant_christmas_presence` (in a
savepoint, presence still answers ok if it fails) and replies `{"ok":1,"granted":[3]}` once; older menus read only `ok`.
`christmas_active()` reads SURFD_CHRISTMAS_EVENT through surfd's `setting()` (process env, then /srv/nvme/surfd/surfd.env;
the live guarded launcher passes no env, so a systemd Environment= line never reached it): "1" on, "0" off, unset = on
1 Dec..8 Jan UTC every year. Live check 12 Dec: the variable is set nowhere, so the window applies by itself after the swap.
inventory.py: main's file also carries P1903's Developer badge text; the live copy lacks it (either is fine).
Acceptance: `surfd/test_inventory.py` (26), `surfd/test_social.py` (92) with the live runtime. The client half (the
unlock card that shows the grant) rides the next client release; the grant itself works without it.

## 11 Dec 2026: LIVE 20:40:52Z UTC — P2270 Online Players lists everyone (worldofsurf-63)

surfd runs generation 35937d65 (/srv/nvme/agent-work/gen2270-20261211-63/primary = d195b68e's runtime + bfeaed50 social.py),
drop-in block installed by Lex 20:37:36Z; d195b68e stays OPEN as the rollback target (swap2270.sh rollback). The next
generation starts from 35937d65. Postflight: no 5xx after reopen, an online-hide challenge answers the P2270 text.


Lex: everyone in the main menu or a lobby shows, no opt-in. Only `surfd/social.py` changes (live d195b68e runtime + this file);
no schema step: `social_online_sharing` is still created and no longer read. Its rows are left as they are. 0.1.90 menus keep
working: lists still carry `visible` (now always 1) and `sharing_link`; their Share/Hide button gets a 200 reply with ok=0 and
the text "Online Players lists everyone who is playing ...". Acceptance: `surfd/test_social.py` (92) with the live runtime.

## 11 Dec 2026: LIVE 19:52:53Z UTC — P2266 Online Players, P2267 and P2217 surfd members

surfd runs generation d195b68e (keencastle staged pair: the live P2258 runtime + be315345 social.py, party_lobbies.py,
tournament_rules.py, tournament_pool.py, tournaments.py and the one-line `social.online_schema(conn)` in surfd.py). The new
table social_online_sharing exists (60 tables, user_version 26). P2258 primary ffa16e9b stays OPEN as the rollback target.
The two sections below are delivered; kept for their acceptance notes.

## 8 Dec 2026: P2266 Online Players (delivered 11 Dec, see above)

Deploy `social.py` and `surfd.py` together before or with the P2266 menu. Startup's idempotent `social.online_schema()` creates `social_online_sharing`; no `user_version` bump, backfill, proxy route, or lobby protocol change. Use the paired generation's SQLite migration/startup on a same-schema shadow DB before promotion. Keep the empty-by-default table on rollback; old clients do not ask for a scope, and a new client will not submit an Online Players action if the service does not echo the requested scope.

In generation acceptance, run `surfd/test_social.py` with isolated synthetic accounts. Verify menu and lobby presence (including spectating), account-wide hide, that an ordinary Friends read still works, that a reserved node yields no location, and that a changed link invalidates an in-flight sharing toggle. No production changes performed for this feature.

## 7 Dec 2026: P2217 surfd members (delivered 11 Dec, see above) (worldofsurf-a1, root FTESurf-worktrees/tourney-audit-20261206-a1)
Lex, 7 Dec: tournament rounds died right after the draft. Live cause (no backend change needed): P2194 (0.1.86 lobbies)
moved every zone pin, so `arrive` is refused "wrong zonepin"; the fix is re-qualifying the registry (see the P2217 record).
surfd members for a generation, no schema: tournament_rules.py (score accepts 250 ms of packet-arrival jitter,
JITTER_MS; the unqualified_loaded_table abort note says "since it was qualified"), tournaments.py + tournament_pool.py
(a round's start/autostart revalidates only its own map, so a later map's changed stamp no longer blocks the current
round). test_tournaments 57, test_tournament_pool 9, test_party_lobbies 51. Lobby QC P2217 works with the live surfd
(it uses the existing reason key). REF main at or after the P2217 commit.

## 6 Dec 2026: P2199 waiting for the next generation (worldofsurf-20, root FTESurf-worktrees/adminlogin-20261206-20)
Lex, 6 Dec: a run link opened while logged out lands on the panel after the login, not the run; and "I thought I
removed community board? I don't even know what that means anymore". surfd members only: admin.py (safe_next/to_login:
the login returns to the page a GET asked for, a local /admin path only) and templates admin_login.html, _admin_style.html
(tierText), admin_run.html, admin_runs.html (the stored tier `community` reads "held"). Follow-up (Lex: "do the left
over"): surfd.py /api/board served held runs for tier=community with a non-TAS style (43 board rows on 6 Dec; on
loopback only: nginx's P2088 rule 404s that tier publicly), and every public board's counts said how many; now an empty board and a 0 count (TAS unchanged), and web/board.js names
the TAS section "TAS" (was "Community") and opens an old held link on the ranked board. No schema, engine or QC change;
test_admin/test_board/test_ranked cover it. Rides the generation after gen2192 (ef), REF main at or after this commit.

## 6 Dec 2026: P2175 + P2176 + P2177 (worldofsurf-20, root FTESurf-worktrees/runmarks-20261206-20) -- (1)-(3) DONE
(1) lobby native d7222b2b on all 12 by 23:01Z 5 Dec UTC, 155 HOLDs PASS; (2) gen2177 live 03:27:50Z 6 Dec UTC (ef);
(3) Lex ranked the seven ~04:00Z. (4) rides P2192's lobby QC (WOS d9475af6 descends from 778882a1). Original plan:
Lex, 6 Dec: record why `changed` fired; "remove the community board" (holes the player cannot open rank, marked; banned
input stays off); rank Markbeaton54's seven `changed` runs. ORDER (ef): (1) after gen2170 has been sat: the P2176 lobby
native (FTESurf-private/worktrees/lobbyeng-main-20261205-47/rebuild-pair.sh <public engine commit with P2176>, smoke-pair.sh,
deploy-lobbies.sh; never an older engine); the sweep verifies with it at once, so queue the 155 P1827 HOLDs for re-check
then (admin Re-check, or checked=0, recheck_at=now; ~40 min at 20 a pass) and confirm each new verdict's engine md5 is the
new native's; (2) a schema-step generation pinning that native, with surfd P2177: hand ALTER under the sweep lock,
`ALTER TABLE %s ADD COLUMN marks TEXT NOT NULL DEFAULT ''` on runs and replays (runs_marks' exact DDL, as gen1710's
oldgame_columns), schema_rehearsal and postflight grading it; (3) Lex clicks Rank on replays 89294 89295 89296 89298 89300
89310 89783 (each has a PASS); (4) lobby qwprogs+csprogs with P2175 built from main at or after the P2177 records commit
(the `inlapse` grammar changed during review), csprogs line in codes.txt on Lex's yes. Lobby QC before (2) would lose the
lapse detail (the old surfd ignores the fields and the .rec does not carry them).

## 30 Nov 2026 03:12Z: lobby csprogs = 0.1.77 + P1943 (hud_edit scrolls, strafe bar size) LIVE (worldofsurf-83)
All 12 lobbies: csprogs 0ba7b73f over 5851689c; qwprogs 1d4c4934 and the arm64 pair 7c9d3818/c94db873 unchanged. Built from
main 64a2dbe2 (v0.1.77's src + P1943 only, NOT the P1902/P1944 src that landed after it) with release 0.1.77's fteqcc, which
rebuilds v0.1.77's live pair exactly; 0 warnings, qcframes clean. Backup csprogs.dat.pre1943-20261130T031241Z; data tar
/srv/nvme/agent-work/hudedit-20261130-83/data-pre1943-20261130T031241Z.tar (230 files). codes.txt 202 (csprogs appended on
Lex's yes; backup codes.txt.pre1943code-20261130T031241Z). 0 players, so no notice was sent; restarts 03:12:52-03:13:12Z.
Afterwards: 12 active, 0 systemd auto-restarts, all 12 answer a status query; every server<N>.log since its last progs load
(126-640 lines each): 0 SIGSEGV/Host_Error/PR_ExecuteProgram/runaway/boundcheck. No real client has joined to download it yet.
Script FTESurf-worktrees/hudedit-20261130-83/tools/deploy1943.sh. Next lobby build: from main 64a2dbe2's src or later.

## 30 Nov 2026 00:17Z: lobbies = 0.1.77 engine + plugin + progs LIVE (worldofsurf-b7)
All 12 lobbies restarted 00:17:10-00:17:30Z (tools/deploy0177.sh in release0177-b7, one restart, lobbies empty): fteqw-svarm64
7c9d3818 + fteplug_hl2_arm64.so c94db873 (release engine adcccf37f, git-9208-patch-1942-0-gadcccf37f; built and gated old == new in
nanopi:/srv/nvme/agent-work/eng0177-20261130-b7: 145 lines identical, both canals saves EXACT REPLAY, extras identical), qwprogs
1d4c4934, csprogs 5851689c (release 0.1.77; codes.txt 201 lines, cleared with worldofsurf-62). Backups *.pre0177-20261130T001633Z;
data tar /srv/nvme/agent-work/release0177-b7/data-pre0177-20261130T001633Z.tar. lobby.cfg unchanged (7de89a38, P1939's).
Lex chose (in 62's session) to FOLD the native re-pin into the next backend generation with real changes: gen1940 keeps running
with the new lobby binary; 62 records 7c9d3818/c94db873 as that generation's pin (with P1938's readers).

## 29 Nov 2026 19:47Z: gen1940 LIVE (P1940 Momentum BHOP-HL1 board + P1927 restore-attempt angles) (worldofsurf-62)
Guarded generation gen1940-20261130-62 from main 7b040502 (13 P1940 members: accounts, admin, fetchq, mapwatch [held: live
3fa1b596 + six declared hunks = 42179d7b], momboards, momfetch, momgrab, momindex, momrequest, momwatch, steamsync, surfd,
web/board.js), primary 3cb799a2, manifest 256efbeb; fallback = gen1923 code; readers rcptcheck eae70c2a + reccheck 726fca0b
hand-installed 19:22:40Z (backups .pre1940-20261129T192240Z); native 83b65d72; no schema change. Lex chose "Review, push,
then deploy" + bundle P1927 (30 Nov); P1940 independent review round 1 BLOCKING (runs_live index) fixed, re-check CLEAR.
Lex's Root install 19:22:17Z; swap launched 19:44:15Z, returned 19:47Z; POSTFLIGHT PASS (mapwatch due after 00:23Z). No
receipt re-read (P1927 moves no live verdict). Next: pi-WorldofSurf's four-board HL1 backfill. P1938's readers (lw/latewarp
notes) ride the next generation. DB backup surfd.db.bak-pre1940-20261129T190217Z.

## 29 Nov 2026 13:23Z: lobbies = 0.1.76 progs LIVE, engine + plugin unchanged (worldofsurf-97)
All 12 lobbies restarted 13:23Z (tools/deploy0176.sh in release0176-97, progs only, forced after the 20 min wait on Lex's word):
qwprogs f2e38062, csprogs 808c08a7 (release 0.1.76). Engine pair stays 83b65d72 / b2358a53 (b6603fe98). Backups
*.pre0176-20261129T130114Z; data tar /srv/nvme/agent-work/release0176-97/data-pre0176-20261129T130114Z.tar (232 files, 299M).
codes.txt: 0.1.76 csprogs appended (200 lines), cleared with worldofsurf-62.

## 29 Nov 2026 10:27Z: gen1923 LIVE (P1922 .view run clock + P1923 stand-in receipt address) + receipts re-read (worldofsurf-62)
Guarded generation gen1923-20261129-62 from main edf94af3 (members sweep.py, templates/admin_run.html, admin_top10.html),
primary 03ec149d, manifest aab60512; fallback = gen1879 code; native 83b65d72 unchanged; readers rcptcheck fcedbaef +
reccheck 33855bfd hand-installed 10:01:33Z (backups .pre1923-20261129T100133Z); no schema change. Lex's Root install
10:01:10Z; swap launched 10:24:15Z, returned 10:27Z; POSTFLIGHT PASS (mapwatch due after 12:23Z). SURFD_NOEV=1 unchanged.
Receipt re-read 10:28-11:03Z (Lex chose it 29 Nov; export receipts-before-reread-20261129T102820Z.tsv): exactly the 7
expected moves -- 5 ".view run clock goes backwards" FAULTs (21 Sep-14 Oct) -> VALID with angles BLIND, 1 proxy-address
FAULT -> VALID with its note (admin shows it amber), 1 LAN receipt reason-only -- nothing else. All 3,106 receipts VALID.
DB backup surfd.db.bak-pre1923-20261129T095343Z.

## 29 Nov 2026 11:01Z: lobbies = 0.1.75 progs LIVE, engine + plugin unchanged (worldofsurf-97)
All 12 lobbies restarted 11:01:13-11:01:33Z (tools/deploy0175.sh in release0175-97, progs only): qwprogs 1e6f0be0, csprogs 5e04be4e
(release 0.1.75). Engine pair stays fteqw-svarm64 83b65d72 + fteplug_hl2_arm64.so b2358a53 (b6603fe98; P1919 is client-only), so
gen1879/gen1923's native pins stand. Backups *.pre0175-20261129T103926Z; data tar
/srv/nvme/agent-work/release0175-97/data-pre0175-20261129T103926Z.tar (227 files, 324M). codes.txt: 0.1.75 csprogs appended (199
lines; backup codes.txt.pre0175code-20261129T103926Z), cleared with worldofsurf-62 after gen1923.

## 29 Nov 2026 06:57Z: gen1879 LIVE (P1879 evidence marks) + SURFD_NOEV=1 ON 06:58Z (worldofsurf-62)
Guarded generation gen1879-20261129-62 from main dc21ab74 (3 members: surfd.py, web/board.js, web/board.css), primary 9a06aefd,
manifest f423c1cd; fallback = gen1877 code; native pinned to the 0.1.74 lobby binary 83b65d72; readers unchanged; no schema
change. Lex's Root install 06:49:07Z (after P1909's); swap launched 06:54:15Z, returned 06:57Z; POSTFLIGHT PASS (mapwatch due
after 12:23Z). surfd.env gained `SURFD_NOEV=1` at 06:58Z (backup surfd.env.pre1879-20261129T065800Z) and a HUP; board
published live-9a06aefd0f51 at 07:00Z with the new board.js/css. First sweep 07:00:33Z clean.
Top 10s of the 113 maps with ranked runs since 21 Nov: 41 "upload lost" notices (36 view, 5 journal), 7 "no evidence"
(3 view, 3 journal, 1 receipt), 35 Linux tags. Off again: restore the env backup and HUP surfd (no generation needed).
DB backup surfd.db.bak-pre1879-20261129T063248Z.

## 29 Nov 2026 06:48:54Z: P1909 mapupd LIVE (Lex's root run; verified by worldofsurf-c9)
POST /mapup/api/health: 200, X-Mapupd-Source d56f7d5cbae79986fb010e7b3bf6d01e7f954290 (was a0cf6968, kept in /opt/ftesurf-mapupd as
the way back); ftesurf-mapupd active, NeedDaemonReload=no. Run before worldofsurf-62's gen1879 Root, as agreed. The lobby half
rode release 0.1.74 (qwprogs acb2b7c4, csprogs b478bcad, 06:28Z), so in-game F8 map edits are live with a 0.1.74 client.
Still owed per the P1909 entry below: exercise a signed edit on a test map (or with the owner) before changing real map values.

## 29 Nov 2026 06:28Z: lobbies = 0.1.74 engine + plugin + progs LIVE (worldofsurf-c9)
All 12 lobbies restarted 06:28:11-06:28:29Z (tools/deploy0174.sh in release0174-c9): fteqw-svarm64 83b65d72 + fteplug_hl2_arm64.so
b2358a53 (b6603fe98, git-9188-patch-1916-2-gb6603fe98; gated identical vs df333e50 in nanopi:/srv/nvme/agent-work/eng0174-20261129-c9),
qwprogs acb2b7c4, csprogs b478bcad (release 0.1.74). Backups *.pre0174-20261129T062732Z; data tar in
/srv/nvme/agent-work/release0174-c9; codes.txt 198 (b478bcad appended).
- For worldofsurf-62: P1879's generation pins this native (hashes sent).
- P1909's mapupd upgrade still awaits Lex's root run (health a0cf6968): the entry below has the commands.

## P1879 evidence marks for every platform, upload-bug notice, Linux tag -- NEXT generation (worldofsurf-62, 29 Nov)
Lex 29 Nov: runs stay up, tagged; the journal is expected from every lobby run; Linux runs say what Linux cannot prove;
"leave their runs, with place a notice for the reason. as long as we have the history". Members: surfd/surfd.py
(noev_reasons on every platform; `noevbug` before SURFD_NOEV_BUGFIX_UNTIL, `noev` after; SURFD_NOEV_SINCE and
SURFD_NOEV_BUGFIX_UNTIL settings), web/board.js + board.css (Linux tag, per-reason tooltips, the notice). No new files,
no schema change. board.js/css alone could go ahead via publish_board.py (it reads `plat`, and `noev` as before).
Lobby QC (cl_online/cl_scores: Linux tag, reasons, the notice) rides a lobby progs deploy; menu.dat's Linux tooltip
rides a release (0.1.74: Linux word, evidence tags and tooltips). Switch-on is the owner's, in surfd.env, after
the generation (README "Evidence marks"): SURFD_NOEV=1 alone (round 2: the journal date defaults to 0.1.55,
1795255218; SURFD_NOEV_SINCE 21 Nov and SURFD_NOEV_BUGFIX_UNTIL 1795844880 = 0.1.72 are defaults too).
Pi, 29 Nov ~05:10Z (read-only): Linux ranked rows since 21 Nov with a receipt have a journal read (BLIND/OK) in 94 of
115 before 0.1.72 and 12 of 12 after; Linux replays with a receipt: 80 of 80. Windows rows: 60 of 229 before, 100 of
139 after. Simulated top 10 (a read-only script, not surfd) from 0.1.72: Windows 35 complete, 3 journal, 3 view,
2 receipt; Linux 3 complete, 1 receipt.
Check: surfd/test_noev.py (subject 0 failed; control 19 failed).

## 29 Nov 2026 04:27:50Z: gen1877 LIVE (primary 236fa666, source ba7c18b6) -- P1872 + P1877 readers, P1873, P1876, P1878, P1897, P1904 (worldofsurf-62)
Lex Root 04:09:49Z (backup .owner-backup-p1877-hhyazfix; observe 39b2b81f / policy 6508780b / proposal c70e574a). Readers
hand-installed 04:10:17Z (hidcheck 4ace77ed, rcptcheck 0aed5b64, reccheck 62fe8ddb; *.pre1877-20261129T041017Z). PIN f5507eff,
REF d9f5b371, independent token CLEAR (REV ad9e0fd6). run_window 04:24 slot: ACTUAL_TRANSITION_RETURNED 04:27:50Z, all 12
lobbies back. POSTFLIGHT PASS (mapwatch: rerun --mapwatch-only after 06:23Z). record_built: primary 236fa666 / manifest
15737a22 = next CURRENT. First sweep 04:30 clean ("nothing to verify": P1878's budget, no false read-limit note).
- For pi-WorldofSurf: P1904 is LIVE; SURFD_GOLDSRC_NODES opt-in and catalogue staging may proceed (tell the generation owner
  first if it needs a surfd restart or daemon-reload).
- For worldofsurf-4f: P1897's surfd profile fields are LIVE.
- 15f (Lex approved): verdicts exported to gen1877-20261129-62/receipts-before-reread-20261129T043039Z.tsv (3,081 rows);
  --reread-receipts marked 3,081 at 04:33Z; DONE ~05:05Z (stale 0): exactly 87 FAULT -> VALID/BLIND (Akatosh 36, DRAGON 25,
  Proto 9, Markbeaton54 4, nodsnotter 3, linguini15 2, 4 unnamed keys, Mark, G0Dz, MetalGio, Yesh M'Lord) and 2 VALID/OK ->
  VALID/BLIND; nothing else moved (changes in gen1877-20261129-62/reread-changes-20261129.json). 6 FAULTs remain: 5 are the
  .view "run clock goes backwards" fault on segmented/rewound runs (honest per BACKLOG; separate fix), 1 is an address check
  ("signed on '198.19.0.15:27620', none of this host's server addresses") to investigate.

## 29 Nov 2026 03:50Z: gen1877 STAGED inert (worldofsurf-62) -- P1872 + P1877 readers, P1873/P1876/P1878, P1897, P1904; waits for Lex's Root
Kit FTESurf-private/worktrees/gen1877-20261129-62 at REF ba7c18b6 (PIN f4d949da, owner-install.sh 4691cbac), staged inert,
PREOWNER-PREVIEW PASS, banks green, REHEARSAL PASS (no schema change: receipts.ticks exists since gen1859). DB backup
surfd.db.bak-pre1877-20261129T034732Z (sha 80a06549, quick_check ok, 3,081 receipts). Independent kit review running.
- Readers (step 6 hand install after the Root): hidcheck 4ace77ed, rcptcheck 0aed5b64, reccheck 62fe8ddb.
- After LIVE (Lex approved, 28 Nov ~22:30Z): export receipts, then --reread-receipts; expect the 87 one-frame/sweep false
  FAULTs -> VALID/BLIND and 2 VALID/OK -> BLIND; report the list. Then tell pi-WorldofSurf (P1904 opt-in may follow).
- No daemon-reload (system or --user) and no surfd.env / served-path edits on the Pi from the window launch to postflight.

## 28 Nov 2026: P1909 lobby map editor — source merged, activation pending

Game source `d56f7d5cbae79986fb010e7b3bf6d01e7f954290`, staged as a clean detached checkout in
`/srv/nvme/ftesurf-ops/mapupd-src-p1909`. 51 mapupd tests passed on Linux and the NanoPi; all three QC
programs built without warnings; the isolated Source lobby consumed first publish, replacement and removal
without a map restart. `surf_hallow` exists in the mounted Momentum library; no changes were submitted to it.

Public `/mapup/api/health` still serves `a0cf69682ea08fd2b9bdab3adc4f8468f8e734fb`. Installing the root-owned
installer failed with `sudo: a password is required`; no service, nginx or lobby QC was changed. From the NanoPi,
with an authorized root session, follow [the mapupd upgrade procedure](mapupd.md), using this exact detached source:

```sh
src=/srv/nvme/ftesurf-ops/mapupd-src-p1909
rev=d56f7d5cbae79986fb010e7b3bf6d01e7f954290
prev=a0cf69682ea08fd2b9bdab3adc4f8468f8e734fb
install -m 700 "$src/tools/install_mapupd.py" /root/install_mapupd-p1909.py
python3 -I /root/install_mapupd-p1909.py --source "$src" --commit "$rev" --upgrade-from "$prev"
# If the above dry run passes and the live predecessor still matches:
python3 -I /root/install_mapupd-p1909.py --source "$src" --commit "$rev" --upgrade-from "$prev" --apply
```

After readback of health's source and `POST /mapup/api/edit-info` for `surf_hallow`, deploy the lobby pair through
preserved rollout (not main's wholesale server QC): local `8e95cbb8` is P1909 only on the 19:57Z P1908 set
`5e340e2b`. Recheck the actual fleet predecessor before rollout. In-game F8 requires the updated client menu;
exercise the signed publish with a test map or the owner before changing real map values. No native engine update.

## 28 Nov 2026 19:57Z: lobby csprogs = + P1908 (Maps switches, ink-centred kit labels) LIVE (worldofsurf-4f)
All 12 lobbies: csprogs cd1ae20d over b14b5f87; qwprogs 638934dd unchanged (P1908 is client/menu only). Built from
deploy/p1906-lobby (6fc82e4e, rebuilt the live pair exactly) + the src of 88b712fb applied with `git apply --3way` (m_goldsrc.qc
differs from main on the 0.1.73 base), release 0.1.73's fteqcc; 0 warnings, qcframes clean. Set kept as local branch
deploy/p1908-lobby (5e340e2b). Backups *.pre1908-20261128T195620Z; data tar
/srv/nvme/agent-work/uikit-20261129-4f/data-pre1908-20261128T195620Z.tar (217 files); codes.txt 197 (csprogs appended).
0 players; notices sent; restarts 19:56:56-57:16Z; every server<N>.log since its last progs load: 0
SIGSEGV/Host_Error/PR_ExecuteProgram/runaway; 12 active. Script FTESurf-worktrees/uikit-20261129-4f/tools/deploy1908.sh.
Next lobby build: start from deploy/p1908-lobby.

## 28 Nov 2026 19:26Z: lobby csprogs = + P1906 (tabs and keycaps on the kit) LIVE (worldofsurf-4f)
All 12 lobbies: csprogs b14b5f87 over e629ad35; qwprogs 638934dd unchanged (P1906 is client/menu only). Built from
worldofsurf-62's set (WOS branch deploy/p1875-lobby 7ba59d36, which rebuilt the live 638934dd / e629ad35 exactly) + the src of
c80b4826, release 0.1.73's fteqcc; 0 warnings, qcframes clean. Set kept as local branch deploy/p1906-lobby (6fc82e4e). Backups
*.pre1906-20261128T192504Z; data tar /srv/nvme/agent-work/uikit-20261129-4f/data-pre1906-20261128T192504Z.tar (217 files);
codes.txt 196 (csprogs appended, backup codes.txt.pre1906lobby-20261128T192504Z). 0 players; notices sent; restarts
19:25:40-26:00Z; every server<N>.log loaded the progs once since, 0 SIGSEGV/Host_Error/PR_ExecuteProgram/runaway; 12 active.
Script FTESurf-worktrees/uikit-20261129-4f/tools/deploy1906.sh (log in artifacts/). Next lobby build: start from this set.

## 28 Nov 2026 19:21Z: lobby qwprogs = + P1874 (map-state reset at restarts) + P1875 (save/recording seal) LIVE (9f141c55 subagent)
All 12 lobbies: qwprogs 638934dd over 9ab42595; csprogs e629ad35 unchanged (both patches are server-only). Built from v0.1.73 +
the src of d1c253de, 4ceaf4de, fc55c646 (that base alone rebuilds the live 9ab42595 / e629ad35 exactly) + the src of c60a8841,
1e4a903d, 8f8798a6, 3e8489d8, 5685abfd, f1675a22, 74903245 (no conflicts; patch-ids equal main's), release 0.1.73's fteqcc; 0
warnings, qcframes clean. Main's P1865 writer (96cf85ba, needs a newer lobby engine), P1893, P1899, P1904 menu are NOT live.
Backup qwprogs.dat.pre1875-20261128T191925Z; data tar /srv/nvme/agent-work/lobby1875-20261128-9f/data-pre1875-20261128T191925Z.tar
(217 files); codes.txt 195 (nothing appended). 0 players; 60 s + 10 s notices; swap 19:21:06Z, restarts 19:21:08-28Z; every
server<N>.log loaded the progs with 0 SIGSEGV/Host_Error/PR_ExecuteProgram/runaway; 12 active, lobbies.json 12. Lobby engine unchanged.
Smoke on these bytes (listen lobby, lobby.cfg, pinned client a84f78e2): surf_666 walk finishes; rec_retry restores ("retry: seal
check", "run restored at") and finishes; save + warm load and a cold load in a fresh process resume ("save 1 -- run resumed at
0:01.440"); surf_heaven !r clears a map-given name ("mapstate: ... name 'ericpass' cleared"; the base keeps it).
Script FTESurf-worktrees/lobby1875-20261128-9f/tools/deploy1875.sh (log in artifacts/). Next lobby build: start from this set.

## 28 Nov 2026 18:56Z: lobby csprogs = + P1900 (one button style) LIVE (worldofsurf-4f)
All 12 lobbies: csprogs e629ad35 over 078143a0; qwprogs 9ab42595 unchanged (P1900 is client/menu only). Built as before
(v0.1.73 + the src of d1c253de, 4ceaf4de, fc55c646 with 0.1.73's fteqcc): main's P1865 writer, P1874, P1893, P1899 are NOT
live. Backups *.pre1900-20261128T185500Z; data tar /srv/nvme/agent-work/uikit-20261129-4f/data-pre1900-20261128T185500Z.tar;
codes.txt 195. Restarted 18:56:07-27Z (one player had left by then); every server<N>.log spawned clean.
Script FTESurf-worktrees/uikit-20261129-4f/tools/deploy1900.sh. Next lobby build: include fc55c646 (worldofsurf-62's P1874/P1875 will).

## 28 Nov 2026: P1904 GoldSrc lobby joins, pending activation

`surfd/surfd.py` only, no schema change. Carry it into the next guarded successor
from the live source, not a copied main-tree daemon. The NanoPi dedicated binary
has GoldSrc automount/profile support; as checked it has no GoldSrc catalogue or
package library in its game basedir. Follow [GoldSrc lobby setup](../surfd/README.md#enable-goldsrc-on-public-lobbies).
Start with the published `bkz_goldbhop_gs` (stock mask 0) on one verified ordinary
node. Do not turn on GoldSrc admission before staging packages. No new lobby
progs or native binaries are required by this change; updated menu is in the
next client release. Isolated native smoke proved picker → idle lobby → AG
movement and untimed signon, missing-package refusal, and Source reassignment.

## 28 Nov 2026 17:39Z: lobby progs = 0.1.73 + P1896 + P1897 LIVE; reportd P1897 17:41Z (worldofsurf-4f)
All 12 lobbies: qwprogs 9ab42595 / csprogs 078143a0 over the 0.1.73 pair bed635e8 / 9d0dd4ae (backups
*.pre1897-20261128T173856Z; data tar /srv/nvme/agent-work/uikit-20261129-4f/data-pre1897-20261128T173856Z.tar, 214 files).
Built from v0.1.73 + the src of d1c253de and 4ceaf4de with 0.1.73's fteqcc (it reproduces the live 0.1.73 pair but the
date byte): main's P1865 writer and P1893 are NOT live. Lobby engine unchanged. codes.txt 194 (+078143a0). Restarted
17:39:35-55Z with 0 players; every server<N>.log spawned clean. Script FTESurf-worktrees/uikit-20261129-4f/tools/deploy1897.sh.
- Next lobby progs build: start from these (P1896/P1897 are on main), so they are not lost.
- reportd: app/reportd.py b2afec44 (= 4ceaf4de) over bb46e2e2 (backup reportd.py.pre1897-20261128T174127Z), kill -HUP,
  new worker; it now appends credits.txt (reportd-state, proto 0600). Seed (tools/p1897_seed.py --before 1795887694, the
  swap): 1 report (5 stored, 3 with no account) -> data/bugpoints/seed.txt and credits.txt.
- Lex's dev install (WOS/ftesurf): the same qw/cs + menu.dat 9696abf3 (0.1.73 dev string), backups *.pre1897-20261128T174223Z.

## 28 Nov 2026: P1897 profile figures ride the NEXT surfd generation (worldofsurf-4f; no generation of mine)
surfd's player profile answer gains `tournaments` {played, wins, shared, best, rating} and `bug_reports`.
- Changed surfd files: surfd.py (bug_reports, BUGPOINTS_DIR / REPORT_CREDITS / BUG_DAY, game_player), party_lobbies.py
  (standings lifted to module level, profile_tournaments), test_web.py, test_party_lobbies.py, test_reportd.py.
  NO new file under surfd/; NO table, column or other DDL (read-only: tournament_matches/accounts, two text files).
- New read paths: /srv/nvme/ftesurf-server/game/ftesurf/data/bugpoints/*.txt (the lobbies' P1897 ledger) and
  /srv/nvme/ftesurf-ops/reportd-state/credits.txt (proto 0600; surfd runs as proto). An unreadable one omits the field.
- reportd.py's half (credits.txt lines, revokes on the source delete) is NOT generation-managed: it deploys by file
  replace + HUP (ftesurf-reportd.service header). Until the generation, the game shows tournaments from
  /api/tournament-lobbies?stats=1 and bug reports as "--".

## 28 Nov 2026: P1865 writer LANDED, deploys with the NEXT release (worldofsurf-62)
Engine main 957309de8..49bbbff22 + ledger 34f2a800d; game main 96cf85ba (server angle-operation context for relative
angle sets; `rec_anglecause_delta` OFF by default). The readers are live since 13:48. For the release session: ship it as
the lobby engine + plugin AND the release's lobby progs in one warned restart (as deploy0170.sh). The arm64 pair is
already built at /srv/nvme/agent-work/eng1865-20261128-62 from 34f2a800d: fteqw-svarm64 e9b9f3ab, fteplug_hl2_arm64.so
6d3c7890; run `sh eng1865.sh gate` there first (the lobby binary is also surfd's verifier). ENGINE.txt still pins
77b1937dc. Then the client release; switching it on (and a review-only threshold on unresolved frames only) comes after.

## 28 Nov 2026 16:55:45Z: gen1859 LIVE (primary 38933f28) -- finished by hand after the 14:25 hold (worldofsurf-62)
Lex chose to finish the held swap by hand (option A) rather than build a new generation. promote1859-r3.py
(FTESurf-private/worktrees/acland-20261128-62/hand1859, sha256 4b223566; 3 review rounds x 2 lenses, REVIEW.md there)
drives the kit's own operator (successor.py at its PIN ee2fa658, REF 399bb44e, REV 50da6a7b): park cron, close_stop
fallback 80fe56e1, drained capture, close_unused + start_closed('primary', 'primary-admission'), accept_closed, finish.
Launched 16:54:16Z (slot :54), lobbies 503 16:54:19-16:55:44 (~85 s), all 12 back 16:56Z. Evidence
gen1859-20261128-62/backend/operator/hand-promote-20261128T165418Z (completed.json). Postflight (hand-path copy
tools/postflight_hand.py: same live checks, evidence graded from the hand dir) PASS, failures []; mapwatch PENDING
(rerun --mapwatch-only after 18:23Z). record_built filled: primary 38933f28 / manifest 5c946cbc = next CURRENT, so
genkit/advance.py works as usual for the next kit.
- LIVE now: P1868 (receipts.ticks filled by the sweep; top-10/NOEV attach a receipt only to its own finish), P1862
  (viewmodel hands 32-63), plus the step-6 readers (P1867, P1865 readers, P1869) live since 13:48.
- 15f: verdicts exported to gen1859-20261128-62/receipts-before-reread-20261128T170054Z.tsv (2,967 rows);
  --reread-receipts marked 2,967 at 17:03Z; DONE 17:29Z (stale 0): exactly the 6 P1867 FAULTs -> VALID, no other
  verdict/angles/journal moved, every row (2,968) has its ticks; Top 10 shows exactly 3 'other finish' rows (bhop_g3
  2767, ahop_coast 17130, ahop_coast 16704), as the shadow predicted.

## 28 Nov 2026 14:25Z: gen1859 HELD; 7-min lobby outage; surfd back 14:32Z on its FALLBACK 80fe56e1 (worldofsurf-62)
run_window 14:24:15Z: current gen1858 closed and drained, fallback 80fe56e1 qualified CLOSED (pid 3814905, 14:25:03Z), then
close_stop('fallback') refused "unknown service actor; no stop": a systemd daemon-reload (tasupd root upgrade, same
minutes) reset surfd's ExecStart start_time/pid fields, so service() no longer equalled the bound snapshot for the SAME
process. Recovery also refused, so all three fences were CLOSED: heartbeats/board/lobbies.json 503 from 14:25 to 14:32Z
(~1000 heartbeats, 612 tournament polls; no /api/run in the gap, no tournament rows). Fixed by hand
(/srv/nvme/agent-work/acland-20261128-62/hold_recover.py, = accept_closed + finish for the qualified fallback): receipt
fallback/state/fallback-qualification-receipt.json -> guard reopen OPEN; run.sh = fallback-launch.sh (ac4ca28c); the five
cron guard routes rebound to fallback/state and the temporary producer holds lifted (= entry.json cron); momrequests
started. Canonical stubs already = stubs/fallback. Sweep PASS 14:35:40Z through the fallback.
- LIVE now: gen1858's surfd code as generation 80fe56e1 (state gen1859-20261128-62/backend/fallback/state = next CURRENT);
  the step-6 readers (rcptcheck 1b20b7ed, reccheck 24920a3a, hidcheck 5cca8703: P1867, P1865 readers, P1869) stay, as
  Lex's Root pins that cohort (reader reversal was refused and must NOT be done by hand). receipts.ticks exists (all -2).
- NOT live: P1868 (sweep svticks, 'other finish') and P1862 (viewmodel hands 32-63: rigs 50-62 still refused). Both need a
  NEW generation from 80fe56e1; gen1859's kit is spent (never replay --execute). No completed.json in its execution dir.
- Lesson: nothing that daemon-reloads the Pi (Root installs, unit edits) between a window's launch and its postflight.

## 28 Nov 2026 12:43Z: lobby progs = release 0.1.73 LIVE (worldofsurf-33)
All 12 lobbies: qwprogs bed635e8 / csprogs 9d0dd4ae (= release 0.1.73, tag v0.1.73 = 22eb439e; P1862 VM_Range 50-62 + P1863)
over e7884e33 / bd41fc6c; backups *.pre0173-20261128T122102Z; codes.txt 193 (+0.1.73 csprogs). Lobby engine UNCHANGED
(fteqw-svarm64 df333e50 = 7b08b0476, gen1858's verifier pin). Record tools/release-0.1.73.md.

## 28 Nov 2026: P1862 rides generation 1859 (Claude Code efb4d888; gen1858 was already frozen at 9b5d96fe, worldofsurf-62)
surfd/viewmodel.py only: account setup field 3 (hands) accepts rows 32-63, matching sh_viewmodel.qc VM_HANDS (the 13
CS:GO faction rigs are rows 50-62). No schema change; tools/test_viewmodel_ranges.py checks every field against the QC.
Order: either. The 0.1.73 client + lobby progs may go first; until gen1859 is live a rig in 50-62 is
refused by the account store (lobby VM_SVError, nothing saved); after it, old clients spectating such a player drop that
player's mirrored setup (VM_Normalize rejects the whole payload).

## 28 Nov 2026 11:28Z: P1870 tasindex LIVE (worldofsurf-33) -- uploaded TAS runs are watchable from the TAS board
proto user unit ftesurf-tasindex.service repointed d8c49533 -> 39294036 (/srv/nvme/ftesurf-ops/tasindex/39294036.../tasindex.py,
sha256 77a6d500; unit backup ftesurf-tasindex.service.pre1870-20261128T112837Z). First pass by hand: updated=2 reps=2 (Rounin
surf_sandtrap2 main rep 87439, Proto bonus 4 rep 87440; copies in /srv/nvme/surfd/data/tasup/); /api/replay/87439 + 87440 200,
bytes = the store's sha256; /api/board rows carry the reps. ROLLBACK ORDER: 39294036's tasindex --withdraw FIRST, then repoint
the unit at d8c49533 (an older tasindex ignores rows with a rep; gen1857 surfd cannot serve 'tasup').

## 28 Nov 2026: gen1859 (worldofsurf-62) -- P1868 + the P1867/P1865/P1869 readers + P1862 viewmodel, waiting for Lex's Root
Kit FTESurf-private/worktrees/gen1859-20261128-62 at REF de682bac (PIN 0c8c8aaa, owner-install.sh b5ad0557), STAGED inert
12:29Z, preview PASS, independent kit review running; DB backup surfd.db.bak-pre1859-20261128T122753Z (sha 31629df5).
- P1868 (main e494aab4..114bdd07): receipts.ticks (additive, receipts_v8 at startup); the sweep stores svticks; admin top-10,
  the run page and NOEV attach a receipt only to the finish it is for (-1/-2 as before). 3 review rounds x 2 lenses.
- Readers hand-installed at step 6: rcptcheck (P1867 4c341454 + P1869), reccheck + hidcheck (P1865 51ddf7e7 + P1869
  de682bac: non-finite/out-of-range journal views can no longer stop or empty the journal check; a raising check is BLIND).
- P1862 (worldofsurf-28): surfd/viewmodel.py limits() hands 32-63.
- After LIVE: export receipts, then --reread-receipts (expect the 6 P1867 FAULTs -> VALID; 3 top-10 rows read 'other
  finish'). P1865's writer (lobby engine + game QC, switch off; client) lands on main after this, deploys after LIVE.

## 28 Nov 2026 UTC: generation 1858 LIVE since 11:27:19Z -- P1864 + P1870's surfd half (worldofsurf-62)
Lex Root 10:59:44Z (backup .owner-backup-p1864-_kdexbfm; proposal conf ca1aaed8, observe 159c5ad9, policy a6da89e7, probe
50a8a3b7 unchanged). PIN a501e834, REF 2cb308fd, independent token CLEAR (REV 02475b24). run_window launched 11:24:15Z,
ACTUAL_TRANSITION_RETURNED 11:27:19Z; primary 5180d72f, manifest 836ffda8; surfd up 11:26:23Z. POSTFLIGHT PASS: readers
unchanged (rcptcheck 32c88865, reccheck 651abe91, recsim b5890190), native df333e50, crontab, 56 tables, routes. mapnew PASS 11:31Z,
mapwatch PASS 12:26Z. Live from source 9b5d96fe: P1864 (heartbeat 503 +
Retry-After on a held write lock; /api/run 10 s, /api/tournaments/game 8 s) and P1870's surfd half ('tasup' replays).
Told worldofsurf-33: it repoints tasindex (P1870's other half). Rollback after that: tasindex --withdraw FIRST.

## 28 Nov 2026: P1867 waits for the next reader pins (worldofsurf-62)
Reader only: tools/rcptcheck.py at 4c341454 (main 014e8e08..4c341454). A save-load after a finish keeps the runid
(Patch 426), so one runid can have several kept finishes (live: 88 runids, 403 files, up to 39 for one); join_rec took
the first recording carrying the runid, and 6 live receipts FAULT "the receipt signs ticks X but the recording finish
is Y" against another finish of their runid (each has its own finish on disk). Now the one whose last `end` finishes at
the signed ticks is joined (stop at the first match; at most two recordings held); an unreadable recording that may be
the signed finish defers. Shadow of all 2,917 live receipts (Pi, read-only): exactly those 6 FAULT -> VALID (two also
angles FAULT -> BLIND), nothing else moves. Four review rounds x two lenses: r1 BLOCKING (memory: every recording held),
r2-r4 NON-BLOCKING. Accepted limit (same class as main's first-recording defer): a recording that opens but fails
mid-read (a disk fault) and may be the signed finish holds the receipt, and so receipts_through, until it reads; a
retry cap that stores "unmeasured" would bound it. DEPLOY WITH P1868 (surfd attaches a receipt to every run of its
runid, so without it a later save-load finish shows the earlier finish's VALID/angles in admin and NOEV). Do NOT run
--reread-receipts for these 6 before P1868 is live.

## 28 Nov 2026: P1870 waits for the next generation; then tasindex (worldofsurf-33)
Runtime member: surfd/surfd.py only. Serves replays kind 'tasup' (leaf tasup-<id>-<sha16>.rec, _TASLEAF_OK) from
TASUP_DIR = DATA_DIR/tasup = /srv/nvme/surfd/data/tasup (code default; SURFD_TASUP optional, NOT needed: no surfd.env
change, no new setting). /api/replay hides it for a banned owner or a current reject like a run, and adds
X-Content-Type-Options: nosniff to every replay. No schema change (replays.kind is TEXT; a new value), no reader pin.
Inert until tasindex files 'tasup' rows. Then, NOT part of the generation (no root): install surfd/tasindex.py of
39294036 (sha256 77a6d500386950ba...) at /srv/nvme/ftesurf-ops/tasindex/39294036.../ and repoint the proto user unit
ftesurf-tasindex.service's ExecStart path at it (arguments unchanged: --tasup-dir defaults to tasup/ beside --db).
Rehearsed on copies of the 28 Nov 08:35Z live surfd.db + tasup store: pass 1 updated=2 reps=2 (Rounin's
surf_sandtrap2 main tasup-2 and Proto's bonus 4 tasup-1), pass 2 nothing, --quiet silent; surfd served both byte-exact
(sha matches tasupd's). In game, the TAS-tab click on those rows plays the upload. Order matters: tasindex before
the generation would file reps the live surfd 404s. Rollback: run THIS tasindex with --withdraw first (an older
tasindex does not recognise rows with a rep), then repoint the unit at d8c4953325c9c4bc844a921eb09eed8c6e39714b, which
refiles the rows with rep 0; rejected 'tasup' rows and copies are kept on purpose (their reject keys on the id).

## 28 Nov 2026 07:42Z: lobbies on 0.1.72 + P1863 (qwprogs only; worldofsurf-62)
All 12 ftesurf@N restarted 07:42:00-02Z on qwprogs e7884e33 (0.1.72 source f3af055e + P1863 5d783c21, built with the
0.1.72 compiler), replacing e5ad4e89; csprogs unchanged bd41fc6c (codes.txt needs nothing). 0 players at the swap; boot
logs clean; heartbeats flowing. Rollback: game/ftesurf/qwprogs.dat.pre1863-20261128T074143Z; pre-swap data tar
/srv/nvme/agent-work/acland-20261128-62/lobby1863/data-pre1863-20261128T074143Z.tar (parts+resume, 3,751 entries). A
later release must carry P1863 (it is on main) so the lobbies do not regress.

## 28 Nov 2026: P1864 waits for the next generation (worldofsurf-62) -- LIVE in gen1858 11:27:19Z
surfd/surfd.py + surfd/tournaments.py (runtime members). A sweep holding the write lock past connect()'s 5 s busy wait
no longer turns lobby writes into 500 tracebacks: heartbeat answers 503 + Retry-After at once (it repeats), /api/run waits
up to 10 s (a lobby never resends a run) and restores the normal wait after its commit, /api/tournaments/game waits up to
8 s (a 'storage' reply aborts a live match). Busy is classified by sqlite result code. Known limit (measured): 12
heartbeats x 5 s waits fill the 4 request threads during a long lock, so reads stall on parent and P1864 alike.

## 28 Nov 2026 UTC: tasrevd codes.txt gains 0.1.71's csprogs; heartbeat lock follow-up (worldofsurf-62)
0.1.71's lobby/client csprogs 6fc76828082b3747... (lobbies 26 Nov 05:38Z to 28 Nov 06:04Z) was never appended at its
rollout. worldofsurf-33 appended it at 06:09:07Z on Lex's yes (backup codes.txt.pre0171code-20261128T060907Z; 192 lines,
the old 12,415 bytes identical; verified by worldofsurf-62). Release rollouts must append their csprogs here (0.1.72 =
bd41fc6c, line 191). Follow-up: surfd's heartbeat/tournament writes use BEGIN IMMEDIATE and return 500 "database is
locked" when a sweep pass holds the write lock past their busy timeout (04:50:25Z, 06:05:24Z while 12 lobbies booted);
rare, a missed heartbeat retries, but a tournament game post could be lost: consider a retry or a longer busy timeout.

## 28 Nov 2026 UTC: generation 1857 LIVE since 05:26:24Z -- reader pins installed (worldofsurf-62)
Lex's Root install 04:59:05Z; step 6 hand-installed rcptcheck 32c88865, reccheck 651abe91, census/recsim b5890190 (REF
4a3123dd: P1613, P1855, P1856, P1859, P1860) at 04:59:32Z (.pre1857-20261128T045932Z copies); primary eef5c7e7 (manifest
d9312fa7) admitted 05:26:24Z; POSTFLIGHT PASS; token CLEAR. Ships P1857 (season-flag admin card), P1858 (collector
rotation resume), P1859 (sims.reader/tried appended by the first sweep; re-measure running). DB backup
surfd.db.bak-pre1857-20261128T044142Z. --reread-receipts marked 2,917 at 05:41Z, all re-read by 06:51Z: exactly 17
FAULT -> VALID (angles FAULT -> BLIND), the shadow's 17, nothing else (old verdicts exported to
/srv/nvme/agent-work/gen1857-20261128-62/receipts-before-reread-20261128.tsv); a full shadow predicted exactly 17
FAULT -> VALID (angles FAULT -> BLIND, P1856) and nothing else. NEXT CURRENT = primary eef5c7e7. P1856, P1857, P1858,
P1859, P1860 and the reader pins above are no longer pending. KSF still stopped.

## 28 Nov 2026: P1860 waits for the reader pins (worldofsurf-62)
tools/reccheck.py only (a reader pin change). On a numbered recording, more than 5% of in-run moves the command rule
did not join (no number, no frame of their own command, or frames out of step) keeps the angle result below tight:
BLIND, never FAULT. Fleet: 0 of 232 verdicts change; honest share median 0.67%, max 4.75% (39 numbered runs). Ships in
gen1857 with P1856/P1858/P1859.

## 28 Nov 2026: P1856 waits for the reader pins (worldofsurf-62)
tools/reccheck.py only (a reader pin change; no runtime/schema change). Remote lobby players' false angle FAULTs
(17 of 232 fleet runs) become BLIND; never OK, 0 new faults. Ship it with the reader-pin generation (gen1857 kit,
REF >= this commit) together with P1858/P1859; re-read the fleet after the swap and expect 17 FAULT -> BLIND.

## 28 Nov 2026: P1859 waits for the next generation AND the reader update (worldofsurf-62)
surfd/simcheck.py + surfd/sweep.py (runtime) and tools/census/recsim.py (READER_REVISION = 2; a reader pin change).
Schema: simcheck.ensure_schema ADDs sims.reader (INTEGER NOT NULL DEFAULT 1) and sims.tried (INTEGER NOT NULL DEFAULT 0)
on the first cron pass, exactly like P1855's yaw columns: an empty-DB CREATE puts them before `at`, the live table gets
them last -- never compare sims table text. With the installed (revisionless) recsim nothing is re-measured; once the
revision-2 recsim is pinned, ~15k unmodelled/malformed skips are re-measured once, in place, at ~110 pairs a pass
(~11 h; note "sims re-measured N (M unjudgeable)"). `sweep.py --dry-run` prints the backlog. Ship it together with
the reader pins (P1613 reccheck, P1671/P1689/P1855 recsim).

## 28 Nov 2026: P1858 waits for the next generation (worldofsurf-62)
surfd/simcheck.py only (source selection). Live, the collector's rotation starved: the cursor sat at the newest run, each
pass's wrap read judged ~650 complete runs before the oldest incomplete one and overran the 1M-step budget ("sims SQL read
limit reached" on 251 of 300 sweeps; 65 runs incomplete for 4-23 days). P1858 judges 8 run ids a read and commits the
cursor past ineligible runs when a pass stops short; on a live-DB snapshot it reaches them on pass 3. No schema change.
After the swap expect a few passes with "SQL read limit reached" while the rotation catches up, then "sims +N".

## 28 Nov 2026: P1857 admin card waits for the next generation (worldofsurf-62)
surfd/admin.py (`/admin/api/seasonflag`, SEASONFLAG_BYTES) and templates/admin_top10.html (a "Season strafe flag" card).
It reads /srv/nvme/surfd/data/seasonflag.json (override SURFD_SEASONFLAG), written daily by the proto user timer
ftesurf-seasonflag (tools/ftesurf-seasonflag.{service,timer}; release /srv/nvme/ftesurf-ops/seasonflag/<commit>/, cache and
log beside it). The timer is outside the generation (not crontab) and can run before the card is live.

## 28 Nov 2026 UTC: generation 1855 LIVE since 03:56:23Z (worldofsurf-62)
Lex's Root install 03:20:41Z; primary fc0efb6b admitted 03:56:23Z (source pin e4bf27e0, reference f33f1577, token
735b9078); POSTFLIGHT PASS (mapwatch graded after its next :23 run); P1845 badge backfill (tournament-tester x5);
sims.yaw_agree/yaw_turning added by the first sweep. NEXT CURRENT = primary fc0efb6b: any kit must advance from gen1855.
Still NOT live: the reader pins and P1856-P1859 (next generation, gen1857). KSF still stopped.
Earlier staging record:
### 27-28 Nov 2026 UTC: generation 1855 STAGED, waiting for Lex's Root install (worldofsurf-62; not live)
Kit FTESurf-private/worktrees/gen1855-20261128-62 (RUNBOOK.md), advanced from gen1837 with genkit; Pi root
/srv/nvme/agent-work/gen1855-20261128-62 (inert, both roles INITIALIZED CLOSED 19:40Z). Ships main 9ee36b2b's 13 changed
surfd members: P1838 surfd half, P1845 (mapper access + badges), site defaults 466fd394/23e2f3ae, P1850, P1855. No added
member; guard, five routes, six readers and native (df333e50 = lobby engine 7b08b0476) unchanged.
LIVE DB ALREADY CHANGED (step 2c, 19:39Z, under the sweep lock): P1845's empty `account_badges` table exists (56 tables,
user_version 26); backup surfd.db.bak-pre1855-20261127T193815Z (sha256 490d1703). gen1837's code never names it. Any other
kit advanced from gen1837 (GoldQuartz's gen1849) must re-advance from gen1855 once it is live and expect 56 tables.
P1855's sims.yaw_agree/yaw_turning arrive on the first collector sweep after the swap. The reader pins (P1613 reccheck,
P1671/P1689/P1855 recsim) are still NOT in any generation: the kit's reader publication path is disabled and untested.

## 28 Nov 2026: P1855 waits for the next generation (worldofsurf-62; not live)
surfd/admin.py, surfd/simcheck.py, surfd/sweep.py, surfd/templates/admin_run.html, surfd/web/board.js and the reader
tools/census/recsim.py (+ tools/simcheck_runtime.py package v2, which now pins heldmeta.py with the paired readers).
Schema: simcheck.ensure_schema ADDs two nullable sims columns (yaw_agree, yaw_turning) on its first cron pass; older
readers/writers keep working (store_yaw checks the columns). No backfill. The P1613 reccheck and P1671/P1689 recsim
pins are still the pending reader pins from 21 Nov; this generation should carry them together with P1855.

## 25 Nov 2026: generation 1837 LIVE — current base for the next generation (QuickPhoenix; public web performance)
Primary d1ba8efa (members-v1/93), manifest6211197c, public application REF5cbebf3c: generation 1820 plus ONLY
surfd.py, web/board.html and web/board.js. Fallback5b9ac3d9 is the exact generation 1820 runtime, CLOSED/qualified;
old primary b80a84f5 is CLOSED. Native190160f1 and all six readers unchanged; schema26/55 unchanged; no lobby restart,
new runtime members, database restore, peer reader/native changes or P1838 batch in this generation.
Private kit FTESurf-private/worktrees/gen1837-20261125-phoenix; remote primary runtime
/srv/nvme/agent-work/gen1837-20261125-phoenix/backend/primary/runtime. Lex installed the checked three-file Root guard
package at11:40Z (reload only). Initial waiting scheduler expired before any gate or execute; independently reviewed
prelaunch-only recovery preserved that failure, corrected the native runtime limit, then used the unchanged launcher:
12:44 DEFER-BUSY, 12:54 GO, one execute12:54:15, rc0/completedprimary, independent POSTFLIGHT PASS. No transaction replay.
Genkit built metadata recorded AFTER acceptance. generation.json.current remains the construction predecessor;
freshly acquire the LIVE primary for any successor—do not literal-advance or reuse this kit's phase refs/clearance.
Mapwatch and mapnew scheduled functional observations are separately pending their normal ticks, not credited by the
core postflight or unchanged-module compilation. Owner-stopped KSF remains a comment; existing producer bytes and
five canonical schedules preserved. Native/reader/backend coordination hold explicitly released after acceptance.
Board-follow/current now publishes the accepted primary's eight files with matching CSP. zoning.js is live from5cb
through the tested site-only asset publisher; signed client feed/version bytes remain unchanged (0.1.70 retained).
Live Chromium browser-cold observations: board list-ready3.48s->0.20s, player directory1.64s->0.38s; zoning~0.2s,
no demonstrated improvement there. Initial board DOM11301->862. These are individual observations, not p95 or a
cold-server/recycle claim. Public API cache expiry/background refresh observed without blocking on a fresh build.
Existing GC remains fail-closed on unreadable root-owned nginx backup directories, untouched; required generation-code
protection is deployed. See tools/p1837-claim.md for qualification, publication safety and retained failure details.

## Historical: 25 Nov 2026 05:27Z — generation 1820 (superseded by generation 1837; worldofsurf-47, Lex "can you push the new update?")
Primary b80a84f5 (members-v1, 93) = gen1745's files + at REF 281b7417: P1820's admin.py, eight admin templates, five
web/ files, ADDED templates/_admin_brand.html; mapwatch.py stays at its held live bytes (held_patch empty); fallback
47436076 = gen1745's 92 exactly; guard 4b6a9fb3 unchanged; native 190160f1 (0.1.70's lobby engine, mover 17). Root
/srv/nvme/agent-work/gen1820-20261125-47; private kit FTESurf-private/worktrees/gen1820-20261125-47 (OWNER.md, RUNBOOK.md);
genkit "built" recorded. Root install (Lex) 05:07:55Z (rotation kept p1820 + p1745, removed p1710); kit review: no
blocking (fixes applied); token review CLEAR (PIN 21dd13da, REF_SHA b426f22d, REV c6a8fdda); swap 05:24:15-05:27:19Z
(rc 0); POSTFLIGHT PASS, MAPNEW PASS (mapwatch's functional grade waits for the 06:23Z run). The board-follow timer's
05:25 run published the FALLBACK's web files mid-swap (state.json 47436076, the old board without download buttons) and
its 05:30:22 run corrected to b80a84f5 (as at gen1702): check state.json after a swap, not during it. Live: /admin/login serves the new page,
health ok/12, lobbies.json and /api/board 200. Next kit: CURRENT b80a84f5 (members-v1, 93), crontab 9ce3cfe9, native =
the lobby engine live when it is built (190160f1 today), reader pins still pending, retention keeps gen1745 + gen1820
(gen1710's root goes by the 14-day rule). main had no surfd change after 281b7417 at the swap.

## P1820 admin half -- LIVE in gen1820 (25 Nov 05:27Z; worldofsurf-47, Lex's site list)
LIVE 24 Nov UTC (game main cbefd439, engine record 0a01afc05): site 19:08Z (src/release/sitepage.ps1 into releases/0.1.68;
backups /srv/nvme/ftesurf-site/.sitepage-prev/0.1.68-20261124T190746Z), board 19:09Z (publish_board.py --commit e0905e56,
cut from gen1745's source_ref c2cbe46f; holds until the next generation, which carries the same web/ bytes from main),
reportd's reportd_reports.html + _admin_style.html + _admin_brand.html 19:09Z (HUP; backups templates/*.pre1820-20261124T190919Z).
tasupd: LIVE at cbefd439 (Lex's root upgrade, 25 Nov 00:51Z). The admin half went live with gen1820 (entry above).
surfd/admin.py (runs list SQL ~10x faster, same rows: 88 state/search/page combos identical to gen1745's on the Pi's
surfd.db.bak-pre1710, worst 2.55 s -> 0.19 s; key_for 0.55 -> 0.07 s; `reason` + `why` = explain_verdict on each row and
verdict), templates/_admin_style.html, admin*.html (site look, sitenav admin menu, tooltips), ADDED
templates/_admin_brand.html (generation.json ship_added) and surfd/test_admin_explain.py; test_admin.py,
test_verifier_counts.py changed. No schema change. reportd's copy of the three templates goes live without a generation
(AGENT_NOTES "P1820 site pages and tabs"). The board/watch web files publish ahead with publish_board.py.

## 24 Nov 2026: P1806 tasindex LIVE 18:37:22Z; tasupd cbefd439 (P1806 + 47's P1820 chrome) INSTALLED 25 Nov 00:51:44Z by Lex's root upgrade (worldofsurf-8b)
tasindex (no root, no surfd generation): /srv/nvme/ftesurf-ops/tasindex/d8c4953325c9c4bc844a921eb09eed8c6e39714b/tasindex.py
(sha256 158af723...), proto user units ftesurf-tasindex.{service,timer} (every 5 min; NOT crontab, so the generation kits'
crontab hash is unchanged), log /srv/nvme/ftesurf-ops/tasindex/tasindex.log. First pass filed 2 rows: Rounin's
surf_sandtrap2 main 48.165 (tasup-2) and Proto's bonus 4 7.830 (tasup-1); the site and /api/board TAS tab show them.
Rollback: `systemctl --user disable --now ftesurf-tasindex.timer`, then the same command with --withdraw.
tasupd upgrade (P1806 30-day sign-in, Sign out everywhere -- signs everyone out once; P1820 the site's dark look and
tabs): re-staged at cbefd439 (carries d8c49533; 47's diff is CSS/header/SITE_NAV only), source
/srv/nvme/ftesurf-ops/tasupd-src-cbefd439 (clean), proto dry run passed, test_tasupd 447 + test_tasindex 18 at that
commit; installer sha256 4f8b2769bf0f205e83acb771a4ab7c2886447d3231201bb5916e533a7e605454 (= a0cf6968's). The d8c49533
checkout was removed. Lex, on the Pi:
  sudo install -m 700 /srv/nvme/ftesurf-ops/tasupd-src-cbefd439/tools/install_tasupd.py /root/install_tasupd-cbefd439.py
  sudo python3 -I /root/install_tasupd-cbefd439.py --source /srv/nvme/ftesurf-ops/tasupd-src-cbefd439 \
      --commit cbefd4396935a3d3b3484b63d7da1db165690c31 --upgrade-from a0cf69682ea08fd2b9bdab3adc4f8468f8e734fb --apply
Check after: `curl -sI https://play.proto.bar/tasup/api/health` shows X-Tasupd-Source cbefd439...; next upgrade
--upgrade-from cbefd4396935a3d3b3484b63d7da1db165690c31.

## P1746 map upload service -- LIVE 23 Nov 07:24Z (ftesurf-cb; Lex's root install, release /opt/ftesurf-mapupd/99171e80)
Checked live: unit active, public POST /mapup/api/health 200 with X-Mapupd-Source 99171e807f56 and accounts 1, a
challenge answers, a 20 KB body to begin gets nginx's 413, GET is refused; `grant-zone-admins` gave the map role to the
2 zone admins (Proto, Markbeaton54). No upload yet. The install record as it was staged:
New isolated service (tools/mapupd.md): surfd/mapupd.py on 127.0.0.1:8096, nginx /mapup/api/ + /ftesurf/media/uploads/,
store /srv/nvme/ftesurf-ops/mapupd-state, release /opt/ftesurf-mapupd/<commit>. No surfd generation, no lobby restart.
Staged 23 Nov: source /srv/nvme/ftesurf-ops/mapupd-src-99171e80 (clean, HEAD 99171e807f5673000056a5665b7f7b7a181420ba),
dry run as proto passed; nginx predecessor 8b932846e87527431b41e6b3e765e7619f2e7615501c618a92fd2e59d35f2826. Lex, on the Pi:
  sudo install -m 700 /srv/nvme/ftesurf-ops/mapupd-src-99171e80/tools/install_mapupd.py /root/install_mapupd.py
  sudo python3 -I /root/install_mapupd.py --source /srv/nvme/ftesurf-ops/mapupd-src-99171e80 \
      --commit 99171e807f5673000056a5665b7f7b7a181420ba \
      --expected-nginx-sha256 8b932846e87527431b41e6b3e765e7619f2e7615501c618a92fd2e59d35f2826 --apply
then as proto: `python3 /opt/ftesurf-mapupd/99171e807f5673000056a5665b7f7b7a181420ba/mapupd.py --store
/srv/nvme/ftesurf-ops/mapupd-state grant-zone-admins` (Proto and Markbeaton54 hold the zone role). If nginx changed
since, re-take its sha256 and re-run the dry run first. Rollback: `systemctl disable --now ftesurf-mapupd`, put
/etc/nginx/play.proto.bar.conf.pre-mapupd-99171e807f56 back over the site file, remove
/etc/nginx/snippets/ftesurf-mapupd.conf and /etc/nginx/conf.d/ftesurf-mapupd-zones.conf, `nginx -t && systemctl reload
nginx`. Pi task root /srv/nvme/agent-work/mapupd-20261123-cb (OWNER.md).
## 24 Nov 2026 21:01Z: lobby ENGINE + plugin + progs = release 0.1.70 LIVE (worldofsurf-67) -- MOVER 17
All 12 lobbies: arm64 engine 190160f1 + hl2 plugin 4f3208f5 (9fc09ffcb patch-1799-22, P1812 mover 17; = surfd's
verifier) over the patch-1747 pair 54421115 / f642ceec; qwprogs 7dde97db / csprogs a6ec5be0 (= release 0.1.70, tag
v0.1.70 = 89e2b7a1) over 2b8bfc7f / 1dd36f2c; backups *.pre0170-20261124T205537Z; codes.txt 190. Gated in
nanopi:/srv/nvme/agent-work/eng1812-20261124-67 (delete once settled). Any future arm64 lobby engine starts from >= 9fc09ffcb.

## 24 Nov 2026 19:50Z: lobby progs = release 0.1.69 LIVE (worldofsurf-67)
All 12 lobbies: qwprogs 2b8bfc7f / csprogs 1dd36f2c (= release 0.1.69, tag v0.1.69 = 65bb87b5; rebuilt for the version),
over b442b030 / e5fb3ab9; backups *.pre0169-20261124T192817Z; codes.txt 189. Engine unchanged (patch-1747 arm64). See
tools/release-0.1.69.md. The next lobby build starts from main (v0.1.69).

## 24 Nov 2026 18:13Z: lobby progs = release 0.1.68 LIVE (worldofsurf-67)
All 12 lobbies: qwprogs b442b030 / csprogs e5fb3ab9 (= release 0.1.68, tag v0.1.68 = 6518d999; P1803 lit smoke, P1804
sun fade csprogs), over b0760514 / 33515a70; backups *.pre0168-20261124T180353Z; codes.txt 188. Engine unchanged
(patch-1747 arm64). See tools/release-0.1.68.md. The next lobby build starts from main (v0.1.68).

## 24 Nov 2026 13:40Z: lobby progs = release 0.1.67 LIVE (worldofsurf-67)
All 12 lobbies: qwprogs b0760514 / csprogs 33515a70 (= release 0.1.67, tag v0.1.67 = ba2eea35; P1772 smoke volumes,
a3's P1796-P1799 client/server QC), over 3dc34294 / d92f8394; backups *.pre0167-20261124T133754Z; codes.txt 187. Engine
unchanged (patch-1747 arm64). See tools/release-0.1.67.md. The next lobby build starts from main (v0.1.67).

## 24 Nov 2026 08:46Z: lobby progs = release 0.1.66 LIVE (worldofsurf-67)
All 12 lobbies: qwprogs 3dc34294 / csprogs d92f8394 (= release 0.1.66, tag v0.1.66 = cd272b43; P1776/P1778/P1780
csprogs), over c0c66e9f / 63f62701; backups *.pre0166-20261124T084506Z; codes.txt 186. Engine unchanged (patch-1747
arm64). See tools/release-0.1.66.md. The next lobby build starts from main (v0.1.66).

## 24 Nov 2026 04:57Z: lobby progs = release 0.1.65 LIVE (worldofsurf-67)
All 12 lobbies: qwprogs c0c66e9f / csprogs 63f62701 (= release 0.1.65, tag v0.1.65 = 3d14e91f; P1767/P1769 csprogs),
over 3cf79c3c / 1799fdf7; backups *.pre0165-20261124T045615Z; codes.txt 185. Engine unchanged (patch-1747 arm64
54421115 / plugin f642ceec). See tools/release-0.1.65.md. The next lobby build starts from main (v0.1.65).

## 24 Nov 2026 01:53Z: lobby progs = release 0.1.64 LIVE (worldofsurf-67)
All 12 lobbies: qwprogs 3cf79c3c / csprogs 1799fdf7 (= release 0.1.64, tag v0.1.64 = a36bcdef; P1762/P1764 csprogs),
over 4b6c2c15 (P1760's lobby qwprogs, 23 Nov 18:38Z) / 29439f65; backups *.pre0164-20261124T015235Z; codes.txt 184.
Engine unchanged: fteqw-svarm64 54421115 / fteplug_hl2_arm64.so f642ceec (patch-1747); 0.1.64's engine changes are
client-side, so the next surfd kit can keep pinning patch-1747. See tools/release-0.1.64.md. The next lobby build starts
from main (v0.1.64).

## 23 Nov 2026 11:44Z: lobby progs = v0.1.63 + P1754-P1757 LIVE (worldofsurf-08)
All 12 lobbies: qwprogs 6b48b32b / csprogs 29439f65 (deploy/p1757-lobby efb40572; its 14 src files byte-identical to
main 5d2b1d48), over 0.1.63's 1e85d160 / d3f29f23; backups *.pre1757-20261123T114331Z; codes.txt 183; engine
unchanged; script coastperf-20261122-08/deploy1757.sh. New string stat STAT_FS_WOPCLK (213). After: 12 active, no
error lines. Lex's dev install has the same qw/cs (menu stays 0.1.63's). The released-client check on a lobby waits
(Lex was playing when it landed).

## 23 Nov 2026 10:01Z: lobbies on 0.1.63 (engine e000687bf + its progs) LIVE (worldofsurf-08)
All 12 lobbies: fteqw-svarm64 54421115 / fteplug_hl2_arm64.so f642ceec (patch-1747 records, mover 16 unchanged) and
qwprogs 1e85d160 / csprogs d3f29f23 (= release 0.1.63), over be372f27 / b96bb483 / 2f45684a / 6d6c5bb6; backups
*.pre0163-20261123T100006Z; codes.txt 182. See tools/release-0.1.63.md. The next surfd kit should pin this engine.

## 23 Nov 2026 08:22Z: lobby progs = v0.1.62 + P1750 fix + P1752 + P1753 LIVE (worldofsurf-08)
All 12 lobbies: qwprogs 2f45684a / csprogs 6d6c5bb6 (deploy/p1752-lobby; the four touched files byte-identical to
main's P1753 tip), over fd61f951 / 65de9276; backups *.pre1752-20261123T082144Z; codes.txt 181; engine be372f27
unchanged; script coastperf-20261122-08/deploy1752.sh. Lobby saves now append to spines (data/saves/<map>/@<guid>/
spines/) and every timed lobby save keeps its run (999); a step right after a save is predicted. After: 12 active,
patch-1748 / pm 16, no errors in server<N>.log; released 0.1.62 client on lobby 12: 0 prederr, noclip ON/OFF.
ROLLBACK LOSES SAVED RUNS: older progs cannot load a spine save (it loads as "run lost").

## 23 Nov 2026 06:58Z: lobby qwprogs = v0.1.62 + P1750 review fix LIVE (worldofsurf-08)
All 12 lobbies: qwprogs fd61f951 (deploy/p1752-lobby cd5c6cde = v0.1.62 + main b8d696da; the "position only" line no
longer follows rewind resumes, replay points, synced saves or gifts), over 0.1.62's d2bd004d; csprogs 65de9276, engine
be372f27 and plugin unchanged; backups *.pre1750r-20261123T065737Z; script coastperf-20261122-08/deploy1750r.sh.
After: 12 active, patch-1748 / pm_sourceversion 16, no errors in server<N>.log since the restart. The next lobby build
must start from main (or include b8d696da).

## 23 Nov 2026 05:39Z: lobby engine patch-1748 (mover 16) + 0.1.62 progs LIVE (worldofsurf-08)
All 12 lobbies: fteqw-svarm64 be372f27 + fteplug_hl2_arm64.so b96bb483 (3e7ad92da, git-9039-patch-1748-0-g3e7ad92da) and
0.1.62's progs (qw d2bd004d / cs 65de9276); backups *.pre0162-20261123T053830Z; gate in
/srv/nvme/agent-work/eng1748-20261123-08. The lobby binary is surfd's verifier: THE NEXT GENERATION'S KIT MUST PIN
be372f27 (gen1745 recorded 049f7062; 0.1.61's b94f7365 was never pinned either). Record: tools/release-0.1.62.md.

## 23 Nov 2026 02:27Z: gen1745 LIVE -- the base for the NEXT generation (ftesurf-e4, Lex "can you please deploy the new UA we have please.")
Primary 570cc70a (members-v1, 92) = gen1710's files + at REF c2cbe46f: ksfimport.py (P1734 + P1745), surfd.py (P1737's
report_points), mapnew.py, momgrab.py, steam.py, momfetch.py (P1745), and mapwatch.py = its held live bytes + the one UA
line (generation.json `held_patch`); fallback 71413555 = gen1710's 92 exactly; guard 4b6a9fb3 unchanged. Root
/srv/nvme/agent-work/gen1745-20261123-e4; private kit FTESurf-private/worktrees/gen1745-20261123-e4 (OWNER.md has every
step); genkit "built" recorded. Root install (Lex) 22 Nov 23:16:16Z; swap 02:24:15-02:27:19Z; POSTFLIGHT PASS and
mapnew's functional PASS (mapwatch's waits for the 06:23Z run); live UA lines WOS only; the board follows 570cc70a
since 02:30Z. The first window (23:44Z) refused CANNOT-MEASURE on a desktop file-manager SFTP mount of the Pi, whose
sftp-server processes the gate cannot read: `pgrep -c -x sftp-server` on the Pi must print 0 before a window. KSF stays
stopped (crontab 9ce3cfe9 keeps the commented row). A supervised probe as `WOS/0.1 mapnew` after the swap still got
403 `proof_required`, and mapnew asks KSF only within 7 h of a mapwatch reading of both lists (mapwatch.py
`len(read) == 2`; catalogue.json `at` is 11 Nov 06:23Z). Next kit: CURRENT 570cc70a (members-v1, 92), crontab 9ce3cfe9,
native b94f7365 (the 0.1.61 lobby ENGINE entry below; gen1745 pinned 049f7062); reader pins still pending (READERS
empty); retention keeps gen1710 + gen1745 (gen1702's root goes by the 14-day rule).

## P1745 WOS User-Agents -- LIVE in gen1745 23 Nov 02:27Z (ftesurf-e4)
Every fetcher User-Agent is the WOS label with no URL (Lex 23 Nov). Ships as CHANGED: surfd/ksfimport.py (with P1734),
mapnew.py (derives `WOS/0.1 mapnew` from mapwatch's UA), momgrab.py, steam.py and tools/momfetch.py (a live member).
mapwatch.py stays held at its live bytes (the P1600 rule below) except its one UA line: the gen1745 kit's
generation.json `held_patch` refuses unless REF's change to it is exactly that line, and applies the same line to the
live bytes. tasupd.py's `WOS-tasupd` stays out of generations: the TAS upload service took it and steam.py's
label in its own upgrade to 45aab35b, 23 Nov (tools/tas-uploads.md). Check after: `grep -n '^UA ='
<primary>/runtime/*.py`.

## KSF STOPPED 22 Nov 2026 16:29Z UTC (23 Nov local; Lex, worldofsurf-2f) -- crontab changed outside a generation
proto's crontab: the `13,43` ksfimport row is commented out (crontab 628583d6 -> 414b8566; the next kit's freshness
check must re-acquire it). /srv/nvme/surfd/data/ksf/.refused is an open-ended park (until 2036), so the mapwatch and
mapnew routes skip KSF as well. Backups and resume steps: /srv/nvme/agent-work/ksfstop-20261123-2f (OWNER.md, RETAIN).

## P1734 KSF demo budget -- LIVE in gen1745 23 Nov 02:27Z, inert while KSF is stopped (worldofsurf-2f)
surfd/ksfimport.py only (ships as CHANGED; nothing added, no schema, no cron/env change). The `13,43` row's `--max 8`
then splits 4 board requests (walks 1, unblock 1, refresh 1, sweep >= 1) + 4 demo downloads a tick instead of 8 + 0.
Inert while KSF is stopped (above) and while ksf.surf refuses us (403 since 11 Nov). Since gen1710's REF 8bbc3700 the
only other surfd/ changes on main are tasupd files (excluded from generations). Check after a resume: the first
unparked tick's ksfwatch.log reads `KSF demos: N request(s)` with N up to 4 and `watch: <=4 request(s)`.

## 21 Nov 2026 23:57Z: gen1710 LIVE -- the base for the NEXT generation (worldofsurf-2c, Lex "pre-pare an update? do it if you need.")
Primary e4dbc744 (members-v1, 92) = gen1702's files + P1710's surfd half at REF 8bbc3700 (admin.py, recplot.py, surfd.py,
templates/admin_run.html, templates/admin_top10.html, web/board.js); fallback 6297635d = gen1702's 92 exactly; guard
4b6a9fb3 unchanged. Root /srv/nvme/agent-work/gen1710-20261122-2c; private kit FTESurf-private/worktrees/gen1710-20261122-2c
(OWNER.md has every step); genkit generation.json "built" recorded. runs/replays.oldgame added by hand 22:51Z (backup
surfd.db.bak-pre1710-20261121T225001Z). Root install (Lex) 23:36:57Z; swap 23:54:15-23:57:19Z; POSTFLIGHT PASS. P1710
backfill: 4 bound runs since the lobby progs, none with `oldgame 1` (no-op). Next kit: CURRENT e4dbc744 (members-v1, 92),
native 59bc2e04 (lobby patch-1709); retention now keeps gen1702 + gen1710 (gen1674 still named by gen1702's code; the 47
roots only gen1674's untrimmed proposal named go by the 14-day rule -- Lex, 22 Nov: "Let retention remove them").

## 21 Nov 2026 11:27Z: gen1702 LIVE -- the base for the NEXT generation (worldofsurf-47, Lex "Release + lobbies now")
Primary 74bb6404 (members-v1, 92 members) = gen1674's files + REF 4fa70237's surfd changes (admin.py, hidupload.py,
recplot.py, surfd.py, sweep.py, templates/admin{,_accounts,_maps,_run,_runs}.html, web/board.{css,html,js}, added
templates/admin_top10.html); fallback 759e3931 = gen1674's 91. Root /srv/nvme/agent-work/gen1702-20261121-a03; private kit
FTESurf-private/worktrees/gen1702-20261121-a03 (OWNER.md has every step); generation.json "built" recorded for advance.py.
Carries P1694 surfd half, P1697, P1699 (OFF), P1700, P1703, P1704. runs.pad/replays.pad added by hand 10:07Z (backup
surfd.db.bak-pre1702-20261121T100658Z). Root: trimmed drop-in 4d92f72e (139 lines, 2 preflights) -> each surfd start
took ~2 s (was ~280 s), so the next kit may lower START_TIMEOUT. POSTFLIGHT PASS (mapwatch graded after 12:23Z).
Readers stay pinned (P1671 recsim, P1694 reccheck NOT in SURFD_TOOLS yet). The static board follows 74bb6404 (11:30Z).
Native for the next kit: lobby engine patch-1705 fteqw-svarm64 0ac1d567efeedb534dede8088cc6e60551df00c71e193d03b0c8174ceb2d4bb1
(swapped 12:49Z; patch-1704 820137cd 11:28Z; gen1702 checked 1753f9d4 only inside its transition, not at surfd start).
Ordering note: 0.1.55 (engine 1694) reached the lobbies at 10:03Z, before this generation; one run was posted in
10:03-11:27Z, so at most that run lacks a controller tag (no backfill).

## 21 Nov 2026 01:36Z: gen1674 (P1674) LIVE -- the base for the NEXT generation (tools/p1672-delivery.md)
Primary cd1965f1 = gen1650's files + party_lobbies/surfd/tournament_pool/tournament_rules at main 9ccec5dc (pool keeps
one build per map family; tournament standings on GET /api/tournament-lobbies?stats=1). The next generation takes
CURRENT = cd1965f1 (root /srv/nvme/agent-work/gen1674-20261121-e3; kit FTESurf-private/worktrees/gen1674-20261121-e3),
pins native fteqw-svarm64 1753f9d4 (lobby engine patch-1683, swapped 01:38Z), and keeps the consumer's 900 s
`systemctl start` (its drop-in will have 18 ExecStartPre blocks, ~280 s; or the owner prunes retired blocks).

## P1727 own long replays -- lobby csprogs LIVE 22 Nov 09:47Z (worldofsurf-08)
LIVE: all 12 lobbies on qw e0fa1b80 (unchanged) / cs f1c57d33 = tag v0.1.57 + P1727's cl_watch.qc (aa43a77a, 39ee29a0,
b75b37fc; branch deploy/p1727-lobby 7c908dc0; 0.1.57's fteqcc in FTESurf-worktrees/release0157-88, which rebuilds the
live e0fa1b80 / fb427ec1 exactly). All 12 were empty; one restart each; backups *.pre1727-20261122T094655Z; codes.txt
175; engine patch-1717 untouched. Checked: 12 active, 12 answer status, 0 SIGSEGV/Host_Error/PR_ExecuteProgram/runaway
since each lobby's last "Loaded progs". Next lobby progs build: start from deploy/p1727-lobby, or a release carrying P1727.

## 0.1.61 lobby ENGINE -- LIVE 23 Nov 02:32Z (worldofsurf-08; record tools/release-0.1.61.md)
LIVE: all 12 lobbies on arm64 fteqw-svarm64 b94f7365 + fteplug_hl2_arm64.so b9d76a46 (engine 6e3a1d3f0 = 0.1.61's,
git-9033-patch-1739-0-g6e3a1d3f0) over patch-1717 (049f7062 / 55778b14); backups *.pre0161e-20261123T022906Z; gated
old = new on the Pi. It is surfd's verifier (sweep.py ENGINE): the NEXT generation's kit must pin b94f7365 (gen1745,
live since 02:27Z, pinned 049f7062 before this swap).

## 0.1.61 lobby half -- LIVE 23 Nov 00:35Z (worldofsurf-08; record tools/release-0.1.61.md)
LIVE: all 12 lobbies on the release's progs (tag v0.1.61 = 97d76ecc; qw bd9ec782 / cs 59b63f13 = P1743's, already in
codes.txt) over P1743's (qw e6b34850). Backups *.pre0161-20261123T003429Z. Engine still patch-1717 049f7062: the swap to
6e3a1d3f0 (arm64 build + gate on the Pi) waits for ftesurf-e4's gen1745 postflight, which pins that native as the
verifier. Any later lobby build: base v0.1.61 or main.

## P1743 lobby half -- LIVE 22 Nov 19:08Z (worldofsurf-08, Lex's standing go-ahead; recipe worldofsurf-88's deploy0160.sh)
LIVE: all 12 lobbies on v0.1.60 + P1743 (deploy/p1743-lobby 7e6ad049 = v0.1.60 71155428 + cherry-pick of 5f28f6c8),
built with the release's own fteqcc (release0160-88/engine; 0 warnings, qcframes clean): qw e6b34850 / cs 59b63f13
(byte-identical to the rig-tested build), over v0.1.60's 033412f1 / 186e76bb; codes.txt appended (.pre1743lobby-*);
backups *.pre1743-20261122T184659Z. One player on lobby 4 for the whole 20 min wait: 60 s + 10 s notices, then one
restart each 19:08:38-19:09:00Z. After: all 12 active, patch-1717, pm_sourceversion 15; journal since the swap has no
program errors; the released 0.1.60 Linux client on lobby 12 (p1706arm.py rel --sections live) downloaded cs 59b63f13,
0 prederr, noclip ON/OFF. Script + logs: FTESurf-worktrees/coastperf-20261122-08 (deploy1743.sh, artifacts/).
Engine and plugin unchanged. The next lobby build's base must include P1743 (main has it since 0710a595).

## 0.1.60 lobby half -- LIVE 22 Nov 18:24Z (worldofsurf-88; record tools/release-0.1.60.md)
LIVE: all 12 lobbies on the release's progs (tag v0.1.60 = 71155428; qw 033412f1 / cs 186e76bb, codes.txt appended) over
v0.1.59's, with P1737's data/reportpoints/seed.txt (145 reports, 7 accounts; the lobbies append p<port>.txt there).
Engine patch-1717 049f7062 + plugin 55778b14 unchanged. Backups *.pre0160-20261122T182356Z. Next lobby progs build: start
from v0.1.60. surfd's report_points (P1737) LIVE in gen1745 (23 Nov 02:27Z).

## 0.1.59 lobby half -- LIVE 22 Nov 12:50Z (worldofsurf-88; record tools/release-0.1.59.md)
LIVE: all 12 lobbies on the release's progs (tag v0.1.59 = 125fd7f0; qw 45b97cc5 / cs e01610d8, codes.txt appended) over
v0.1.58's. Engine patch-1717 049f7062 + plugin 55778b14 unchanged. Backups *.pre0159-20261122T124927Z. Next lobby progs
build: start from v0.1.59.

## 0.1.58 lobby half -- LIVE 22 Nov 10:10Z (worldofsurf-88; record tools/release-0.1.58.md)
LIVE: all 12 lobbies on the release's progs (tag v0.1.58 = 3d6624f8; qw 1ab03d45 / cs 0b99ceff, codes.txt appended) over
v0.1.57 + P1727 (deploy/p1727-lobby, now obsolete). Engine patch-1717 049f7062 + plugin 55778b14 unchanged. Backups
*.pre0158-20261122T100921Z. Next lobby progs build: start from v0.1.58.

## 0.1.57 lobby half -- LIVE 22 Nov 03:47Z (worldofsurf-88; record tools/release-0.1.57.md)
LIVE: all 12 lobbies on engine patch-1717 (fteqw-svarm64 049f7062 + fteplug_hl2_arm64 55778b14, engine main e4f48ac0e,
stamp git-9001-patch-1717-0-ge4f48ac0e; also the surfd verifier) and the release's qw e0fa1b80 / cs fb427ec1 (tag
v0.1.57 = 701c4e07). No cfg change. Backups *.pre0157-20261122T034612Z; codes.txt appended. Mover 15 (P1713) is live.
Next lobby progs build: start from v0.1.57.

## P1715 run lines native -- lobby csprogs LIVE 22 Nov 01:52Z (worldofsurf-08)
LIVE: all 12 lobbies on qw 8bbf41ba (unchanged) / cs 20be3cff = tag v0.1.56 + 2aa72543 + 7d97c6b8 + P1715's cl_lines.qc
(branch deploy/p1715-lobby 12f060dc; 0.1.56's fteqcc in FTESurf-worktrees/release0156-88, which rebuilds the live
8bbf41ba / 36fbd89c exactly); backups *.pre1715-20261122T015158Z; codes.txt 173; engine patch-1709 59bc2e04 untouched.
Checked: 12 active, 12 in lobbies.json, 0 SIGSEGV/Host_Error/PR_ExecuteProgram since each lobby's last "Loaded progs".
SUPERSEDED 22 Nov 03:47Z by 0.1.57 (section above): deploy/p1715-lobby is obsolete.

## P1710 "unchecked" mark -- LIVE end to end 21 Nov 23:57Z (lobby side 21:23Z; surfd half in gen1710) (worldofsurf-2c)
LIVE: all 12 lobbies on qw 8bbf41ba / cs 36fbd89c = tag v0.1.56 (a0c594f3) + 2aa72543 + 7d97c6b8 only (built with 0.1.56's
fteqcc, which rebuilds the tag's bb26775e / b5dc2419 exactly; NOT main, so worldofsurf-5a's later sv_tasautosurf.qc
is not on the lobbies); backups *.pre1710-20261121T212240Z; codes.txt 172; engine patch-1709 untouched. From now on a
finished run from a too-old game writes `oldgame 1` and posts `oldgame=1` (the live surfd ignores the field).
Lex, 22 Nov: no record removed; a run that could not be verified stays up, marked. Files: surfd/surfd.py
(runs_oldgame: runs.oldgame / replays.oldgame INTEGER NOT NULL DEFAULT 0, no schema bump; intake `oldgame=1`; the
finish's `oldgame 1` raises a lower post; replay upsert/merge; restand; board rows and the maps WR), recplot.py,
admin.py (Top 10 query), templates/admin_run.html, admin_top10.html, web/board.js; test surfd/test_oldgame.py.
Generation: a HAND ALTER before staging exactly like pad's (an oldgame_columns.remote.py beside pad_columns.remote.py,
the schema_rehearsal case, a db_oldgame_columns reference check), else the primary alters in its CLOSED phase and
holds. After the swap: the one-off backfill (BACKLOG P1710). Before it: the lobby progs post `oldgame=1` (ignored) and
write the record; board.js shows nothing until surfd sends `oldgame`.

## P1704 views over HTTPS -- LIVE 21 Nov 11:28Z (all three steps; worldofsurf-47)
DONE: 1 in gen1702; 2 nginx --view-only 10:11Z (surfd.conf 91769a88, ratelimit f05ef5db; empty POST -> 413); 3 lobby
engine patch-1704 (820137cd / plugin 04933baf, agent-work eng1704-20261121-47, gate identical) swapped 11:28:26Z with
`set sv_recupload_https 1` in lobby_local.cfg (backup .pre1704-20261121T112821Z); rcon reads 1 on all 12. STILL TO
SEE: the first `stored view for <map>/<runid>` in surfd.log from a 0.1.55 client. Steps as written:
1. surfd/hidupload.py: POST /api/view (`FTESURF-VIEW 1`, exactly the receipt's signed view, finished runs,
   min(4 MiB, 256 KiB + 4 KiB/tick), 30/min, statement names the receipt's server; a refused mismatch leaves
   <map>/<runid>.viewrefused). Check: surfd/test_hidupload.py (29).
2. nginx: `sudo sh surfd/setup_public.sh --view-only BACKUP_DIR SNIPPET_SHA256 ZONES_SHA256` adds `location =
   /api/view` and its three zones (surfdview, surfdviewip, surfdviewglobal) the way --hid-only added the journal's.
   Check: surfd/test_hid_proxy_install.py (10). Then `curl -X POST` an empty body to /api/view: 413 from surfd.
3. Then the lobby engine at engine >= the P1704 commit; then add `set sv_recupload_https 1` to the Pi-only
   cfg/lobby_local.cfg (exec'd last, run.sh) and rcon it to the running lobbies -- not the repo lobby.cfg, which ships
   0 and is exec'd by ~14 test cfgs whose clients would then post to the live collector. Before 1-2 it would send new clients' views to a route that
   does not exist. ORDER FOR THE CLIENT: release a P1704 client only AFTER step 1 is live -- it retries 503s, and
   today's collector answers 503 to every community server's journal (no receipt), so each would be re-sent up to six
   times, up to 64 MiB each, holding the lobby's next upload behind it. Old clients are unaffected by order. ROLLBACK: before taking surfd or
   nginx back past P1704, rcon `sv_recupload_https 0` on every running lobby AND remove the line from lobby_local.cfg
   (every lobby restart runs the file; clients retry a 404 for ~36 minutes, then drop the view). After enabling, check the
   surfd log shows `stored view for <map>/<runid>` for a real run. A wrong evidence root answers 503 while it is
   empty or unreadable, but a wrong POPULATED root answers 410 to every run, and three 410s cut that lobby off for
   the rest of each player's session: check the log right after enabling.
   surfd/sweep.py reads <runid>.viewrefused (no .view beside it) as the digest FAULT the netchan route gave. install_board_endpoint.sh writes the view zones too (surfd.nginx uses them).
   The collector now answers a missing receipt 410 on /api/hid too (it was 503): final, so clients do not re-send.

## P1703 journal in online play -- surfd part LIVE in gen1702 (21 Nov 11:27Z); SURFD_NOEV_JOURNAL_SINCE unset (owner)
surfd/surfd.py: SURFD_NOEV_JOURNAL_SINCE (epoch seconds; unset = a missing Windows journal never counts toward P1699's
mark). Set it to the release time of the build whose menu asks for terms 10. Check: surfd/test_noev.py.

## gen1702 kit (session a03de808, 21 Nov) -- RAN 21 Nov 11:24Z (worldofsurf-47); see the top entry
Private kit FTESurf-private/worktrees/gen1702-20261121-a03 (RUNBOOK.md), made with the one maintained tool
FTESurf-private/genkit/advance.py. It resolves both blockers below (ships the members-v1 guard and
templates/admin_top10.html, excludes tasupd*.py), adds hand step 2c for P1694's runs.pad/replays.pad (as gen1603 did
plat), installs a TRIMMED drop-in (1303 -> 139 lines, 17 -> 2 preflights) and gives the owner installer keep-two
rotation. Its step 4 requires the deployed tools/pi_retention.py to keep what the newest two generations' code names.
Dry build at main 4caa1ad7 passes every bank; two independent reviews + a fix round. Waits for Lex's go.

## BLOCKERS for a generation at current main -- RESOLVED by gen1702 (kept for the reasoning)
1. surfd/tasupd.py + tasupd_wsgi.py (P1640/P1696/P1700) are a separate service (tools/install_tasupd.py), not surfd
   runtime, but sit in surfd/: the kit's build_candidate.py asserts "REF adds modules outside the 91-member runtime".
   The kit must exclude tasupd*.py (they never ship in a generation).
2. P1697's admin.py renders templates/admin_top10.html (admin.py:1856), a file outside tour91-v1's 91 members:
   build_candidate classes it as config and does NOT ship it, so /admin/top10 would raise TemplateNotFound.
   RESOLVED IN THE GUARD (P1702, three review rounds): tools/surfd_transition_guard.py profile `members-v1` takes the
   manifest's own member list (tools/surfd-transition-guard.md). The next generation is therefore a GUARD-CHANGING
   one (guard != live 32af9ea2): its kit must ship the new guard, write `"runtime_profile":"members-v1"` manifests,
   add templates/admin_top10.html, and keep excluding surfd/tasupd*.py (P1702 kit work).
Also: the guard re-hashes all 91 members at every `launch` (surfd_transition_guard.py verify_hashes), so a member
edited in place in a live generation stops the next surfd start. Never hand-edit a generation's files.

## P1700 board menu link -- LIVE in gen1702 (21 Nov 11:27Z)
- surfd/web/board.html: one `<a href="https://play.proto.bar/tasup/">TAS uploads</a>` after Anti-Cheat in the site
  nav (the static pages and tasupd carry it already), and a "TAS uploads for this map" button under each map's title,
  which board.js showMap points at /tasup/board?map=<map>[&track=<n> for a whole course]. Markup and two lines of
  board.js; no surfd code or schema change. Lex (21 Nov) asked for both on the Players and Leaderboard tabs.

## P1699 "no evidence" mark -- LIVE in gen1702, switched OFF (SURFD_NOEV unset; owner turns it on)
surfd/surfd.py (noev_reasons, board_rows' `noev`), web/board.js + board.css; the lobby QC (cl_online/cl_scores) shows
it once the JSON carries it. Leave SURFD_NOEV unset until top-10 evidence uploads are reliable (21 Nov, live db: of
239 WOS main/bonus rows from 14 days, 33 had no receipt, 167 no view, 188 Windows rows no journal; 13 complete).
Check: surfd/test_noev.py; live, /api/board rows carry no `noev` while the switch is off.

## P1697 top-10 review page -- LIVE in gen1702 (21 Nov 11:27Z; /admin/top10 behind login)
surfd/admin.py (list_top10, rec_startlag, /admin/top10, /admin/api/top10), surfd/recplot.py (the `startlag` record into
the admin cert), templates/admin_top10.html (new), admin_run.html (start lag row), the "Top 10" nav link in admin.html,
admin_runs.html, admin_run.html, admin_maps.html, admin_accounts.html and reportd_reports.html. Read-only: no schema,
no board or verdict change. Check: surfd/test_admin.py (section 9t); live, /admin/top10 lists rows after login.

## P1694 controller tag -- surfd half LIVE in gen1702 (11:27Z; columns 10:07Z); reccheck pin and sv_rank_padcount pending
Game main 9841756b. Files: surfd/surfd.py (`runs_pad`: `ALTER TABLE runs|replays ADD COLUMN pad INTEGER NOT NULL
DEFAULT 0`, idempotent, no schema bump; post `pad=1` and the finish record `pad 1` raise it like `plat`; board and
maps JSON `pad: 1`), surfd/recplot.py, surfd/web/board.js + board.css, surfd/templates/admin_run.html; SURFD_TOOLS
tools/reccheck.py (the `pad` record and the `padcount` verdict: notes only on an older copy). Order: this generation
before the release that carries engine 1694 (an older surfd drops `pad=1` and there is no backfill); the lobby QC
(9841756b or later) may go before or after it. Check: surfd/test_pad.py before; live, `PRAGMA table_info(runs)` and
`(replays)` list `pad`. After the release: sv_rank_padcount 1 in lobby.cfg (unranks engines that send no count).

## P1671 pending: simcheck reads current (REC 14) recordings -- NEXT generation (queued 21 Nov, worldofsurf-6f)
- Pin tools/census/recsim.py at or after the P1671 commit in SURFD_TOOLS. Effect: the stored, never-acted-on
  similarity scores start covering lobby runs from 10 Nov on (REC 14); no player-visible change. The surfd similarity
  and admin tests pass with it on the Pi (scratch run 21 Nov). Expect more same-player near-1.0 pairs (BACKLOG P1671).
- P1689 rides the same pin (shared-runid pairs skipped by the census; yaw_agreement). For simcheck to STORE the yaw
  figure its projection must allow the key first (surfd change, not written yet).

## P1659 follow-up pending: lobbies show their movement style (20 Nov 2026, worldofsurf-4a)
Lex: "is it possible for the Lobbys to state their movement style (Surf/Bhop/AG250) with the map they are playing? and have
an ability to swap per map?" Since P1659 the style follows the map on any server (a BSP-30 map runs sv_goldsrcprofile,
default ag-250; the next Source map its own movement), and every server publishes `*movementprofile` (empty = default).
Not built: the directory field. Needs, in one change: sv_lobby.qc's heartbeat body (`&style=` from serverkey
*movementprofile, empty -> the mode from `gamemode`), surfd heartbeat (`clean_text(request.form.get("style"))`, a
column, the lobby list JSON), and the menu's lobby tile (m_lobby.qc / m_home.qc: "AG 250" beside the map). Lobbies
host no GoldSrc map today (the packages are not on the NanoPi and the lobby engine predates P1656), so this waits for
GoldSrc lobbies. Tournament lobbies (tournament_enable) never switch (P1659 skips them; worldofsurf-ed).

## 20 Nov 2026 06:05Z: gen1635 (P1634 + P1639) LIVE, tournaments ON 06:11Z (tools/p1639-delivery.md)
Primary ef0d1c7c = the previous live code with surfd.py + P1634's 36 lines and four added tournament modules (game
448c6832). surfd.py carries NOTHING else from main: P1615 and P1622 below are still pending for the next generation.
A surfd stop/start under the guarded drop-in takes about 4 minutes (ExecStartPre checks).

## P1623 host tooling ready (19 November 2026)

PowerShell7.7 now works on the Linux workstation; it is not required on the Pi. Native QC NoDeploy and the
actual read-only SSH transport pass. Prior missing-shell/general-sudo probes were not a complete deployment
eligibility test. Current per-command grants, exact packet/caller binding and owner-authenticated Root steps
remain distinct. This tooling task did not promote any generation, catalogue or progs. The legacy helper's
Linux WorkRoot support is not a route around sealed-generation controls. Details: `p1623-linux-deploy.md`.

## P1622 pending: course-aware Story catalogue (19 November 2026)

- Include current `surfd.py`'s opt-in `course zones` Story parser and effective-bonus-zone gate in the next guarded
  backend generation. No schema/native/recording change. Missing/malformed/unreadable effective zones fail closed;
  previously earned credit is independent of playability, and normal Story TTL refresh notices later zone edits.
- Only AFTER that generation passes its existing fleet/backend gates, validate/promote `surfd/story.txt` with
  `tools/story_push.py` and its current live-hash compare-and-swap; the old parser does not know `course zones`.
  Do not directly scp the catalogue/code into the live sealed generation or bypass generation/fence guards.
- Catalogue: 73 occupied ordinary Story levels, 71 real G4/G2 target pairs, all bronze finishes; eight requested
  Story additions (autumn_fix exact KSF identity), autosave/gary_barlow and Nightingale B4/B5 Event additions.
  The two Nightingale bonuses stay unavailable until Lex publishes their actual zones; finish-only, no invented
  times. Audit/provenance: `tools/story-catalogue-audit.md`, `tools/story-groups.json`.
- P1619–P1621 QC UI/chat/Splits changes are independent of this backend promotion. Local verification and actual
  install/deployment boundaries are recorded in `tools/p1619-1622-delivery.md`; no public-fleet deployment was
  performed by this task.

The requested P1447/P1448 entries were activated together in the accepted primary
backend, with the corresponding QC on all12 NanoPi lobbies. Public frontend assets
and a real single-leg Fetch were verified. See the
[dated delivery and rollback provenance](p1447-p1448-delivery.md).

Both local Windows DAT/LNO copies were promoted and hash-verified03:20:55 UTC
10Nov after the peer fixture window opened. In-game download/rendering and human
acceptance remain pending; native smoke was not launched through low-memory or
renewed-fixture admission blockers. The activated
backend entries have been removed from this queue, not relabelled as pending.
Do not redeploy a healthy backend merely to refresh this handoff.

## P1615 segment count on segmented rows -- NEXT generation (queued 19 Nov, worldofsurf-15)
Runtime surfd.py (rec_segments / row_segments, board_rows adds `segs`), web/board.js, web/board.css at game main;
surfd/test_segs.py beside them (14 checks pass on the Pi, Flask 2.2.2). No schema object, no cron, no reader change.
The lobby csprogs that shows it in game is independent (an older surfd just sends no `segs`). Check after: a
segmented board's /api/board rows carry `segs` (surf_joutsenlaulu, Proto: 56) and a clean board's bytes are unchanged.
Rides with P1604's reader pin (reccheck.py 059246f0..., below); P1613's reader is ready (merged 21 Nov; see below).

## P1613 reader -- READY for the NEXT generation (merged to main 21 Nov, worldofsurf-6f)
Main's tools/reccheck.py now carries the command rule (branch p1613-cseq's reader, three review rounds on 19 Nov;
its recorder has been on the lobbies since 20 Nov). Real-data condition met 21 Nov: 5 runs, three players (3 local
pairs, 4 lobby evidence pairs, two runs in both), all judged, 0.00% on no drawn path, worst 0.00 deg (tools/p1613-fleet.md). A sidecar
with more than 1% of at least 100 joined moves on no drawn path FAULTs ("the sidecar does not show what this
recording sent"). Pin tools/reccheck.py (+ tools/rcptcheck.py) at game main with the next generation. Check after:
a recent evidence pair (e.g. surf_happyhands 20261120-140615-0-p27590) reads `angle_cmd ... 0.00% on no drawn
path` under the pinned reccheck -v, and the sweep's fault rate is unchanged.

## P1603 Linux runs rank, marked `plat` -- DONE 18 Nov 07:24Z (all three steps live)
Steps 1-2 rode gen1603 and the P1604 lobby progs. Step 2's check, Lex's Linux run bhop_2hrs 0:17.520 (runid
20261118-071933-0-p27610, lobby 27610): .rec `plat 1` in the header and after `prof platform`; community board
row `"plat":1`; reccheck no faults (sweep 0.00%). The scoreboard's sky blue is Lex's to see. Step 3: lobby.cfg
line 217 set to 1 on the Pi (backup cfg/lobby/lobby.cfg.pre-ranklinux-20261118T072335Z; the file equals main's),
then rcon on all 12 lobbies, each read back 1. Rollback as below; the rcon step reads surfd.env's password in a
loopback script (rcon.Rcon("127.0.0.1", port, pw).execute(["set", "sv_rank_linux", "0"]), then read it back).
RULE: never run a surfd without `runs_plat` while any lobby has `sv_rank_linux 1` -- it drops `plat`, so
Linux runs rank unmarked, and its upserts leave stale marks.
1. surfd generation carrying `runs_plat()` (surfd.py; recplot.py, web/board.js, web/board.css,
   templates/admin_run.html beside it). Additive: `ALTER TABLE runs|replays ADD COLUMN plat INTEGER NOT NULL
   DEFAULT 0`, no schema bump; older progs post no `plat` and an older generation ignores the column.
   Check: surfd/test_plat.py before; live, `PRAGMA table_info(runs)` and `(replays)` list `plat`. No test
   POST onto a real board: the live posting check is step 2's real Linux run.
2. Lobby qwprogs + csprogs, with `ftesurf/cfg/lobby/lobby.cfg` (`set sv_rank_linux 0`; unset also reads 0
   on a lobby): Linux runs still do not rank (PW_PLATFORM) but are recorded and posted with `plat 1`.
   Check: a real Linux run lands on the COMMUNITY board, its /api/board row says `"plat":1`, its .rec has
   `plat 1` in the header and after `prof`, and the scoreboard's community tab draws it sky blue.
3. `rcon set sv_rank_linux 1` on every lobby and `set sv_rank_linux 1` in lobby.cfg: Linux runs rank, marked.
Rollback, in reverse and in this order: FIRST `rcon set sv_rank_linux 0` on every lobby AND lobby.cfg back to
`0` (no restart; a restart with lobby.cfg at 1 would rank them again); then the progs' .prev; then the previous
surfd generation. Already-ranked Linux runs show unmarked under an older surfd (it does not read the column),
and its upserts leave `plat` stale (a Windows best over a Linux row keeps 1; a Linux best over a Windows row,
or a new replay row, gets 0). Repair once the runs_plat generation is back: (a) replays, raise-only, from each
file the window filed (`max(header plat, finish plat)`, as surfd's `_rec_plat` / `_rec_finish_plat` read
it); (b) runs with `replay_id > 0` take their replay's `plat`; (c) stage rows (`replay_id 0`) take the plat of
the leg-0 replay with their `runid`. A run a new progs posted to an older surfd is repaired the same way. Raise-only
cannot clear the stale 1 an older surfd leaves when a Windows run re-files a Linux run's leaf (an exact tie):
recompute those replays from their file (`max(header, finish)`) and lower them by hand.

## 17 Nov 2026 04:04Z: P1600 LIVE (tools/p1600-delivery.md)
tascontent.py sealed (mapwatch works again), guard tas86-v1, sweep.py/test_sweep.py at main (P1580; P1469 was
already live). mapwatch stays at the live bytes and `23 */6`; main's mapwatch.py cadence commits must not ship. Next
generation: ftesurf-a8's readers in the Root policy (then P1580's address check and the env activation), P1601
(ftesurf-29's 30-minute new-map route), CURRENT 85->86 constants.

## 16 Nov 2026 22:43Z: the P1592+P1595 generation shipped surfd.py + mapmanifest.py ONLY

LIVE (tools/p1592-delivery.md): runtime delta surfd.py + mapmanifest.py at main 6d228cb1; `sweep.py`, `test_sweep.py`,
`test_replays.py`, `test_mappool.py` stay at the previous bytes, so **P1469 and P1580 below are still pending**.
The next generation should also carry:
- `tascontent.py` as a new sealed runtime member: mapwatch has failed `ModuleNotFoundError: tascontent` under every
  sealed generation since 15 Nov, so the map list (data/mapwatch/mapdl.txt) has not been rewritten since then;
- mapwatch's canonical cron schedule `23,53 * * * *` (scan every 30 min) as a reviewed contract change;
- main's sweep.py/test_sweep.py (P1469, P1580); ftesurf-a8 reviews that lens and later does P1580's env activation.

## 16 Nov 2026: the P1590 generation shipped surfd.py ONLY

The generation that went live 16 Nov 14:12Z (P1590, tools/p1590-delivery.md) changed one runtime file, `surfd.py`
(main f052b3ec). Its identity names f052b3ec as source_ref, but `sweep.py` and `test_sweep.py` are the bytes the
previous generation ran: **the two entries below are still pending**. Compare runtime bytes with main when
building the next generation.

## Next qualified generation — P1469 unavailable similarity reporting

Include the published one-line `surfd/sweep.py` reporting fix from P1469: setup or
collector exceptions retain stderr and return an explicit unavailable/coverage-
not-measured tick-summary note. No schema, evidence, metric, verdict, threshold,
scheduling or resource-limit change. Existing test_simcheck passes79 checks on
Windows and79 on NanoPi Linux; [verification and limits](p1469-sweep-unavailable.md).
Not live yet: accepted runtime source bindings and namespace/Root prerequisites
must be qualified normally. Do not hot-patch an immutable serving generation,
reset grants, restore old data or reopen it to ship this small reporting change.

## Next qualified generation — P1580 receipt server address and account key

`surfd/sweep.py` + `tools/rcptcheck.py` (deploy the new rcptcheck to `SURFD_TOOLS`
too; an older one is skipped, not fatal). A first full receipt read now faults
(admin-only: `receipts.verdict`/`reason`, `sig` untouched, no schema change) a
signed server address that is not the Pi's, and a run credited to an account
whose receipt key is in none of that account's keylinks/installs/runpins
(ROADMAP 14.3 b). README "Receipt address and account-key checks".

Set at activation, in `surfd.env`:

    SURFD_RCPT_HOSTS=180.150.62.57
    SURFD_RCPT_LAN=192.168.1.102
    SURFD_RCPT_PORTS=27510,27520,27530,27540,27550,27560,27570,27580,27590,27600,27610,27620

Unset, the HOST check notes "not configured" -- but the svport rule below applies as soon as main's rcptcheck is in SURFD_TOOLS, env or no env (P1600 review): run it over a copy of the live receipts before copying rcptcheck. The account-key check lives in sweep.py and starts with the generation (dry run 0 of 2,299). DONE 17 Nov (main's rcptcheck, read-only on the Pi, deleted after): all 2,322 receipts carry `svport`, every one
equal to the signed port -- 0 svport faults; with the planned HOSTS/LAN/PORTS, 2,321 match the public address,
1 is the LAN note, 0 faults.
THE ROOT OBSERVER POLICY PINS THE EXTERNAL TOOLS BY HASH (ftesurf-4a, 17 Nov): each context requires its single
pin, so installing new tools before a Root install carries them makes the observer refuse every context and a
controller rollback refuse on reader drift. P1600 does NOT carry them. The generation AFTER P1600 pins these
(game main 8a17053d): rcptcheck.py 4d4837fe6529d060..., reccheck.py 10a9a469e0b41c18..., hidcheck.py
0962bf561bfbed27... DO NOT copy them to SURFD_TOOLS until that generation is live and ftesurf-4a (or its
successor) says go. 18 Nov: PIN reccheck.py 8ab35f6d63263bdd... (game main 00e2d9a5: P1603's `plat` and P1599's
angle join, both reviewed) instead of 10a9a469; rcptcheck.py and hidcheck.py are unchanged. P1599 clears the
false angle FAULTs (lobby evidence 18 Nov: 150 of 240 same-run FAULTs -> BLIND, none newly faulted); stored rows
change only with P1580's export + `--reread-receipts` below. P1604 (18 Nov) changes reccheck.py again (it knows the new header `propstatic`): gen1603 keeps 8ab35f6d; the generation after it pins reccheck.py 059246f0b7395fba... from game main. Until then the Pi's reccheck notes "header key 'propstatic' is not part of v14" on runs from P1604 lobby QC: a note, never a fault. Until then P1580's address check is skipped (getattr); its account-key check runs from P1600. The 16 Nov corpus (2,296
receipts) has 2,295 on the public address and 1 on the LAN one. A LAN address is reported as a note, never
passed or faulted (AGENT_NOTES: "a private address is nobody's" -- another network's server at that address
reads the same). The signed port must also equal the unsigned `svport` the writing lobby recorded, which
catches a nonce relayed between two of the Pi's own lobbies; that rule needs no setting. DTLS/TLS/TCP/
WebSocket clients sign the address with a scheme (`dtls://` etc., net_wins.c); it is stripped first.
If the public address changes, ADD the new one and keep the old in `SURFD_RCPT_HOSTS`: without the old
one, every new receipt faults, and `--reread-receipts` faults every older receipt signed on it.
Existing rows are judged only after `--reread-receipts` (200 a pass).
BEFORE `--reread-receipts`: export every receipt's (runid, verdict, reason, angles, angles_reason) to a dated
file. The re-read overwrites in place with no history and its summary does not count FAULT -> VALID; 231 rows
hold angle FAULTs the current reader repeats on honest lobby clients (BACKLOG, P1599 parked). Owner: Lex said
yes to activation on 17 Nov.
DONE 18 Nov 2026 (P1580 ACTIVE; gen1603 runbook step 15 -- 15a/15b by lex-90, 15c/15d by worldofsurf-43 on Lex's
"ok, go"): exports receipts/pubkeys-pre1580-20261117T191110Z.jsonl (with the backup surfd.db.bak-pre1580-...) and
receipts/pubkeys-pre1580r-20261117T215426Z.jsonl (one receipt arrived after the first); surfd.env.bak-pre1580-20261117T191110Z;
the three lines appended (sweep.server_allowlist: 1 host, 12 ports, 1 LAN, no error); marking pass 21:54Z marked 2,332,
re-read complete 22:50Z. Result = the 15b rehearsal: 152 FAULT -> VALID (151 angle FAULT -> BLIND, P1599), 6 VALID ->
FAULT (5 Lex's Sep/Oct bhop runs whose .view spans an earlier attempt -- BACKLOG; 1 borobongo surf_4am angle fault),
sig/pub/map unchanged, 0 svport/address faults, 0 "receipt server check off". 18 rows went angles BLIND -> "" (not
measured): their .view remains but no .rec names the run any more (a later best replaced it); verdicts unchanged.
POSTFLIGHT HTTP CHECKS (lex-90, 18 Nov): gen1600's postflight_readonly.py and the runbook's 2d check fetched
127.0.0.1:8080, which on the Pi is File Browser; surfd binds 8084. P1600's postflight HTTP section proved nothing;
gen1603's copy is fixed -- start the next generation's tooling from it.

BEFORE ACTIVATION, run `sweep.join_account_key` over a COPY of the live DB (each receipt's runid and pub;
never the live file) and record the fault count here. Expected sources of honest-looking faults: the
owner's ranked rows moved to his account by hand on 11 Oct (signed by his old install's key), and runs
older than the 90-day `runpins` prune whose key was unlinked when the account already had 64 `installs`.
DONE 16 Nov (ftesurf-31, main 363ab0eb's sweep.py, SQLite backup of the live DB into agent-work, deleted after):
2,299 receipts, all signed; **0 faults**; 1,147 "the receipt's key is one of the credited account's", 1,152
"no account is credited with this run". Discriminates: each of the 1,147 with its key swapped for a made-up one,
or for another receipt's real key, faults (1,147 of 1,147 both ways).

Windows only, not run on the Pi: test_rcptcheck 827 checks/0 failed (was 800),
test_sweep 427 ok/0 failed (was 388), test_receipt_{identity,initial_partial,
late_hid,late_rec,late_view,metrics} 0 failed. Mutants fail a named arm: 8 of 8 in
the first round, 5 of 5 in the review round (runpins without `pub = ?`, checks
before the other joins, svport only when configured, no scheme strip, no `runs`
credit). test_receipt_angle_reasons fails one check ("epoch: reader detail names
the measurement/abstention") identically at f5d4450f without this patch.
