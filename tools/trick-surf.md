# Trick Surf practice

Choose **Trick Surf** and join a lobby running Christmas Jungle, Appreciation or Compact. The current map sets the catalogue. These are practice objectives: there is no race start zone, finish submission or external ranking. Trick Surf maps run at 100 ticks a second (`cfg/maps/map_surf_trick_*.cfg`, P2618), as trick.surf's CS:S servers do, with `sv_accelerate 10` and `sv_airaccelerate 1000` (P2716). A ground strafe tops out at 404.8 u/s, turning at about 294 degrees a second; at surf's 118 it still gives 290. `pm_fixslopes 2.5` (engine P2716) lets a wedge you run up and leave without a jump boost you, as in Source; `sv_stopspeed` is 100.

- Press the stage wheel key (**B** by default; Trick Surf maps have no stages) to open the trick browser, or hold **Tab** for the overview. It is one long list in tier order (P2801): scroll with the wheel, drag the bar, or click a tier on the left to go to it. Just start typing to search titles, authors and ids; several words may stand in any order, and `t5` keeps to a tier. The menu's own key closes it, so press `/` (or click the box) first for a word that starts with that letter. Click a row to go to its start, or its star to keep it. Keys: up/down and Enter pick, PgUp/PgDn, Home/End, left/right for the next tier, Tab for the next filter, Escape clears the search and then closes. **Random trick** picks any route. Chat still works: `!tricks fish` searches, `!tricks t3` goes to tier 3, and `!tricks mine`, `!tricks unbeaten` or `!tricks fav` filter.
- Use `!trick 14039` on Compact for an easy example: walk forward from Credit Room Floor through Credit Booster to Map Floor. Or try `!random`, `!trick <slug>` or `!fish` (Christmas Jungle). `!trick` alone selects the short warm-up from the original starter set.
- Touch the start, leave under the displayed horizontal speed limit and hit the named brushes in order. Aim for the **gold** shape. Each step is drawn from the trigger brush's own faces (curved ramps and beams included); a box appears only if the client can't read a brush. Its tint and outline pulse every 2.6 seconds. A hit flashes **green**. **Blue** previews the following step and a gold edge arrow points back towards an offscreen goal. Until someone finishes, the dotted connector shows order, not a path to follow. The first recorded finish replaces it with a solid line through the player's actual positions. Only a faster time replaces that recording, even when someone else has a higher exit speed. Every step left shows through walls for the whole attempt (P2800, Lex, 27 Dec: without a line it was next to impossible to know where to go): the goal strongest, the one after it next, later ones as thin outlines that fade with their place in the route. What is in plain sight is brighter, and a label behind a wall says how far on it is. On the start the later steps breathe one after another in route order, with their numbers. After a failed attempt the step you missed stays in sight, dimmer. The line may break at a teleporter.
- **Reset (R)** retries; `!r` too. It puts you where you stood on the start about half a second before you last left it, facing the way you left (P2802), so a large start is not a walk each time. Picking the trick again starts from its automatic spot, on the floor in the middle of the start. To keep one spot, stand on the start and type `!startpos` (or `!startmark`, `!setstart`, console `startmark`), or make a save there: retries then always use that. `!startpos clear` forgets both, `!startpos status` lists them in the console. Other tricks from the same start brush use the spot too, aimed at their own next step. Before you leave the start, a save-lock load, noclip, teleport or death re-arms the start instead of failing the attempt.
- For a prestrafe with turn keys, **Ground turn speed** (Settings, under Turn speed; console `cl_yawspeed_ground`, client engine P2803) is what `+left` and `+right` turn at while you stand; in the air they keep Turn speed. 0 is the same everywhere. About 294 is the best rate here.
- Click **Triggers** at the bottom of the browser to cycle between **all**, **next** (the goal alone) and **off**. Console: `cl_trickguide 2`, `1`, `0` respectively. Hiding hints does not cancel tracking.
- `!fav` toggles the current route (`!fav 14039` also works); `!pb` reports finishes, fastest time and best horizontal exit speed. Warm-ups have their own recordings but do not count towards catalogue progress. Progress is shared by every lobby on the host for a verified account (P2618; before that it was per lobby port, and an older port's file is still read until the shared one exists), or local to the listen server. Guests get session progress. A damaged save isn't treated as a blank file to overwrite.
- Messages appear in a strip under the trick panel for a few seconds, with a copy in the console. None go to chat.

## Changing the map (P2638)

`!maps`, `!map`, `.map`, `/map` or plain `map` / `maps` opens a menu on the left in any mode, starting with this map's own kind (here: the Trick Surf maps). `maps surf`, `bhop`, `ahop`, `trick`, `all`, `t1`-`t10` or part of a name filter it; a full name picks it. Alone the map changes in 3 seconds; with others it is a 15 second vote. Lobbies that run a single map (Battle Surf, Bomb Surf) refuse. Code: `sv_mapmenu.qc`, `cl_mapmenu.qc`; the vote is `VOTE_MAP` in `sv_vote.qc`.

## Tab overview (P2618)

Holding **Tab** on a Trick Surf map shows the Trick Surf overview instead of the race leaderboard; right click for the mouse.

- **In this lobby**: every player's current trick, where they are on it (to start, on start, step n/m, done, failed), how many of the map's routes they have finished, and ping. Each player's row comes from the `*trk` key the server keeps on them (route, cleared, steps, phase, routes finished, title).
- **Current trick**: the route's id, tier, steps and cap; your best time, exit speed and finishes; the lobby's three fastest and your place; the steps, with the next one in gold.
- **Cameras** (P2804): beside the board, the next steps of your trick (four at 1080p, fewer where there is less room). Each camera faces its trigger's largest face from the side you come from, swings 30 degrees about it and back over 11 seconds, and shows the trigger gold (next) or blue (later) with its step number and name. With the mouse out, the wheel moves the cameras along the route. `cl_trickcams.qc`: a spot is searched once per step (30 directions, a few a frame) so that the whole swing is clear of walls, and once more from outside when the trigger sits in a prop; the map is drawn once as it loads so that the first Tab hitches less; one picture is drawn per frame, 120 a second at most. `hud_trick_cams 0` turns them off and gives the board its old width.
- **Your progress on this map**: routes finished of the catalogue, and per tier.
- **Recent finishes here**: the lobby's last eight catalogue finishes, marked PB or #1.
- Click a run in the top three or in Recent finishes to watch it (P2631). It picks that trick first if you were on another. A run whose recording is gone has no Watch mark.
- Buttons: Choose trick, Retry, Random trick, Save or Forget start spot, Stop.

## Chat command audit (P2618)

Lex, 22 Dec: the mode leaned on CS:S-style chat. Every word still works; the table says what each was for and where that is done without typing now.

| Chat / console | Use case | Without chat |
|---|---|---|
| `!tricks [words, t1-t9, mine, unbeaten, fav]` | open the browser, search, filter | stage wheel key (B), then type; the list on its left |
| `!trick <id or slug>`, `!fish`, `!random` | pick a route | browser rows, Random (browser and Tab) |
| `!trick off` | stop tracking | browser Stop, Tab Stop |
| `!r` | retry | reset key (R), browser Retry, Tab Retry |
| `!route [n]` | list steps | Tab's route list; the HUD's next step |
| `!pb` | your finishes and best | Tab's current trick; browser rows show PB |
| `!fav [id]` | favourite | the star on a browser row |
| `!ttop [speed, count]` | lobby records | browser Records (all three sorts); Tab top three |
| `!tline`, `!tghost`, `!twatch` `[pb, off]` | line, ghost, replay | browser Line, Ghost, Watch #1 / Watch PB |
| `!startpos [set, clear, status]`, `startmark`, `!setstart` | keep a start spot | a save on the start; Tab Save / Forget start spot |
| `!trickhelp` | help | key hints on the HUD and idle card; the full list prints to the console |

Server messages went to chat (PRINT_CHAT): help on join, every step's "Next:", pick details, completion and failures. Step and pick lines are now console only (the HUD shows them); results, failures, saved spots and help are a HUD note plus a console copy.

## The browser's list (P2801)

The packs are in tier order and then by name, and the headings and jumps stand on that. `cmd trlist <search> <first row> <filter> <words or ->` with a new search number makes the server search (`Trick_Search`, 0 all, 1 finished, 2 unbeaten, 3 favourites) and keep the result for that player; it answers `wos_trlist` once, with the size, then per tier how many are listed and how many the player has finished. The same number again asks for `TR_WINDOW` (24) rows from the first given, one `wos_trrow` each. `cl_tricklist.qc` has the list's full height from the first answer, asks for what comes into view and one screen either side, keeps every row it has had, and on reopening shows those while it asks again.

## Records and replays

With a trick selected, open `!tricks` for **Records**, **Line**, **Ghost**, **Watch #1** and **Watch PB**. The first recording is the fastest **in this lobby**, not a global record. The default line is teal; personal bests (PBs) are purple. Trigger boxes and scoring stay the same. On long tricks you see the section near your current step.

- `!ttop` lists fastest times. Try `!ttop speed` for highest horizontal finish speeds or `!ttop count` for most completions. These can come from different attempts. Click a row to watch that player's fastest recorded run (P2631). The board starts with new completions; old PB times are still in `!pb` but cannot recreate an old run.
- `!tline` restores the fastest line. `!tline pb` uses your own recording. `!tline off` hides the line but keeps the boxes. Until the first lobby recording, the fastest setting shows the dotted guide. If you select PB without a recording, the line switches off. Pick **Route guide** to see lines if you previously hid them.
- `!tghost` races a translucent surfer from your start. Use `!tghost pb` to race yourself and `!tghost off` to hide it.
- `!twatch` watches the fastest run. `!twatch pb` plays yours. Watching cancels an attempt already in progress. The standard replay bar shows the surfer, trick, elapsed time and current step. Click the camera button or press C to switch between first and third person. Drag the timeline to seek, tap an arrow to move a second, or hold a strafe key to scrub. Drag the speed slider from 0.1x to 4x and click the speed readout to reset it. Space, Jump or Enter pauses and resumes. Playback holds at the finish; press play again to restart. Escape or X returns to surfing. `!r` retries. Console controls: `trcam`, `trpause`, `trstop`. Set `hud_watch_scale` to resize the bar, just like other demos.
- Your displayed name, best scores and recorded runs can be seen by others here (P2631: any run on the board or in Recent finishes, not only the fastest). Personal recordings follow the same ownership as `!pb`; anonymous guests have a 16-line session cache. A new guest connection counts as a new player.

## Operators

The packs are server-side data, not part of the player download or this repository. Supply the exact BSPs listed in `tools/trickpack.py` and corresponding JSON arrays from **trick.surf**, including the trigger definitions and full trick sequences. Keep both source exports and maps outside git. Run:

```
python -B tools/test_trickpack.py
python -B tools/trickpack.py EXPORTS MAPS NEW_OUTPUT_DIRECTORY
```

Compare the three hashes to `Trick_Digest` and check the counts before installing as `ftesurf/data/tricks/<map>.txt`. A revision needs a fresh geometry review, including the three warm-up indices and any exceptions, not a blind re-pin. Missing packs use the starter set; mismatched bytes, wrong map CRC, race zones or missing live brushes disable practice. Back up `ftesurf/data/trickstats-v1/` and `ftesurf/data/tricklines-v1/` with player data. Do not serve the raw files to clients. Recordings and boards are separated by room (`lobby` for every lobby on the host since P2618, else the server port), map, catalogue digest prefix and trick ID; a room without a file reads an older per-port copy in place. The board retains up to 256 entries per trick, protecting the leaders of all three sorts. Guest PBs are memory-only; the lobby leader recording and score rows persist even for guests. Poses are sampled every 10 ms with a ground flag (P2631; 40 ms and none before, and those files still play) and thinned on very long runs, with breaks at teleports. These are movement replays, not full game demos. Use matching server/client QC. `python -B tools/test_tricklines.py` runs synthetic checks; pass a completed trick directory to inspect a backed-up set without exporting names or account identifiers.

The December snapshot has 5,435 Christmas Jungle, 885 Appreciation and 614 Compact active ranked definitions. `find-beetle` (#6031) cannot bind on this build and is omitted. Titles and author credits are converted to plain, console-safe tokens. Ordered contacts include repeats; nonzero passthrough records are scoped exceptions, not extra steps. Practice uses WOS movement and selected-route scoring, not an emulation of every source server rule or an account sync with trick.surf.
