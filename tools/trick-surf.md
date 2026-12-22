# Trick Surf practice

Choose **Trick Surf** and join a lobby running Christmas Jungle, Appreciation or Compact. The current map sets the catalogue. These are practice objectives: there is no race start zone, finish submission or external ranking.

- Type `!tricks` in game chat (or `tricks` in the console). Pick a row with the mouse, 1–6 or Enter. Left/right or wheel changes page; up/down changes the highlighted trick. Escape closes. `!tricks fish` searches, `!tricks t3` selects tier 3. Try `!tricks mine`, `!tricks unbeaten`, `!tricks fav` or `!tricks 2`.
- Use `!trick 14039` on Compact for an easy example: walk forward from Credit Room Floor through Credit Booster to Map Floor. Or try `!random`, `!trick <slug>` or `!fish` (Christmas Jungle). `!trick` alone selects the short warm-up from the original starter set.
- Touch the start, leave under the displayed horizontal speed limit and hit the named brushes in order. Aim for the **gold** box. Its tint and outline pulse every 2.6 seconds. A hit flashes **green**. **Blue** previews the following step and a gold edge arrow points back towards an offscreen goal. Boxes show bounding extents, not the exact slope of every brush; until someone finishes, the dotted connector shows order, not a path to follow. The first recorded finish replaces it with a solid line through the player's actual positions. Only a faster time replaces that recording, even when someone else has a higher exit speed. The geometry is depth-tested. If a wall hides the next step, use the bearing and height in the HUD. The line may break at a wall or teleporter. `!route` shows up to six steps starting at the next one, `!route 12` starts at step 12. `!r` goes back to the start, `!trick off` stops tracking. A blocked start falls back to manual approach. Some tricks require a particular launch or a run-up.
- Click **Route guide** at the bottom of the browser to cycle to **Boxes only**, **Guide off**, then back on. Console: `cl_trickguide 2`, `1`, `0` respectively. Hiding hints does not cancel tracking.
- `!fav` toggles the current route (`!fav 14039` also works); `!pb` reports finishes, fastest time and best horizontal exit speed. Warm-ups have their own recordings but do not count towards catalogue progress. Progress is local to the current map and lobby port for a verified account, or to the local listen server. Guests get session progress. A damaged save isn't treated as a blank file to overwrite.

## Records and replays

With a trick selected, open `!tricks` for **Records**, **Line**, **Ghost**, **Watch #1** and **Watch PB**. The first recording is the fastest **in this lobby**, not a global record. The default line is teal; personal bests (PBs) are purple. Trigger boxes and scoring stay the same. On long tricks you see the section near your current step.

- `!ttop` lists fastest times. Try `!ttop speed` for highest horizontal finish speeds or `!ttop count` for most completions. These can come from different attempts. The board starts with new completions; old PB times are still in `!pb` but cannot recreate an old run.
- `!tline` restores the fastest line. `!tline pb` uses your own recording. `!tline off` hides the line but keeps the boxes. Until the first lobby recording, the fastest setting shows the dotted guide. If you select PB without a recording, the line switches off. Pick **Route guide** to see lines if you previously hid them.
- `!tghost` races a translucent surfer from your start. Use `!tghost pb` to race yourself and `!tghost off` to hide it.
- `!twatch` watches the fastest run. `!twatch pb` plays yours. Watching cancels an attempt already in progress. Space pauses, C switches first person/chase, the arrow keys seek, Escape returns. `!r` retries. Console equivalents for changing camera, pausing and stopping: `trcam`, `trpause`, `trstop`.
- Your displayed name, best scores and fastest route can be seen by others here. Personal recordings follow the same ownership as `!pb`; anonymous guests have a 16-line session cache. A new guest connection counts as a new player.

## Operators

The packs are server-side data, not part of the player download or this repository. Supply the exact BSPs listed in `tools/trickpack.py` and corresponding JSON arrays from **trick.surf**, including the trigger definitions and full trick sequences. Keep both source exports and maps outside git. Run:

```
python -B tools/test_trickpack.py
python -B tools/trickpack.py EXPORTS MAPS NEW_OUTPUT_DIRECTORY
```

Compare the three hashes to `Trick_Digest` and check the counts before installing as `ftesurf/data/tricks/<map>.txt`. A revision needs a fresh geometry review, including the three warm-up indices and any exceptions, not a blind re-pin. Missing packs use the starter set; mismatched bytes, wrong map CRC, race zones or missing live brushes disable practice. Back up `ftesurf/data/trickstats-v1/` and `ftesurf/data/tricklines-v1/` with player data. Do not serve the raw files to clients. Recordings and boards are separated by server port, map, catalogue digest prefix and trick ID. The board retains up to 256 entries per trick, protecting the leaders of all three sorts. Guest PBs are memory-only; the lobby leader recording and score rows persist even for guests. Poses are sampled roughly every 40 ms and thinned on very long runs, with breaks at teleports. These are movement replays, not full game demos. Use matching server/client QC. `python -B tools/test_tricklines.py` runs synthetic checks; pass a completed trick directory to inspect a backed-up set without exporting names or account identifiers.

The December snapshot has 5,435 Christmas Jungle, 885 Appreciation and 614 Compact active ranked definitions. `find-beetle` (#6031) cannot bind on this build and is omitted. Titles and author credits are converted to plain, console-safe tokens. Ordered contacts include repeats; nonzero passthrough records are scoped exceptions, not extra steps. Practice uses WOS movement and selected-route scoring, not an emulation of every source server rule or an account sync with trick.surf.
