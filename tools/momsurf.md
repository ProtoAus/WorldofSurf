# Original Surf: offline Momentum movement comparison

Use this to find specific ticks to reproduce, not to certify a whole game or a player. `momstep.py` can still make and grade a single file. `momsurf.py` batches **local**, trusted 15 ms main-track Surf demos, checks that each map matches by content, and runs original WOS `pm_stepsim` once per tick. No external service or live server is used.

## Run

On the project's Linux layout (Python 3.11+, `bwrap`, merged `/usr` with `/usr/lib` and bubblewrap namespaces enabled; `zstandard` for zstd demos), use the matching standalone `fteqw-sv64`, not the graphical launcher. Install is the release folder containing `default.fmf`, `fteplug_hl2_amd64.so` and `ftesurf/` with progs, defaults, maps, cfg and zones. This harness targets Surf mover 26. Revisit `PROFILE` and settings checks deliberately for new versions; don't silently accept a changed profile.

```sh
python -IB tools/test_momsurf.py
python -IB tools/momsurf.py --server /path/to/fteqw-sv64 --install /path/to/WOS-Client \
  --out /path/to/new-results --jobs 2 /path/to/demos/*.mtv
```

For a paired test, repeat the same invocation with the same installation and demos, add `--trial` and specify another output directory. This sets `pm_mover_trial 1` before map start and requires the unranked warning and Surf trial ID 1026 instead of 26. The previous Surf trial (1024) is not interchangeable. **An ID is not a build identity.** Use a binary containing the intended change, record its hash, and require a positive control that actually changes. The normal run uses `pm_mover_trial 0`.

Each map gets its own disposable filesystem and network namespace. The engine sees only selected installation files read-only, system libraries and its new writable per-map output directory. A single map may have several replays. Use `--shipped-only` as a **control**, not as the locally hosted default: normally the runner sets `sv_zones_curated 1` like the menu and includes the map's downloaded curated and local override zone files. No player config, external game mounts or optional packs are loaded. Check each `server.log` for missing assets and effective rules. Don't infer the rules on a remote lobby from this test.

A successful run writes `manifest.json` last (server, plugin, progs and config identities; map and zone identities; per-map cap; replay content IDs; timed windows). A mismatch, incomplete demo/response, duplicate, non-finite, missing or multi-step row or wrong settings aborts the batch. Inspect partial logs, then use a new output directory. Each `<map>/<demo-sha1>.in.txt` is a seed list; the matching `.out.txt` holds native one-step results. `summary.json` includes per-demo metadata and aggregate groups. `outliers.csv` includes **every timed row** with a ground mismatch, 3D velocity error >10 units/s or 3D position error >1 unit, even if excluded from higher-confidence groups. To inspect all rows of one replay:

```sh
python -IB tools/momstep.py grade demo.mtv results/surf_example/DEMO_SHA1.out.txt --tol 0.05 --csv all.csv
```

## Continuous comparisons

`momchain.py` uses the same isolated server and map checks, but seeds once and runs `pm_stepsim ... chain`. **Do not use the one-step grader on these files.** All later positions are for comparison only. Tick 1 is the first command after the seed. `summary.json` is written last; each CSV gives position and velocity errors (3D magnitudes), ground and crouch disagreements and the WOS contact type. Check the server logs too. A completed measurement is not a pass/fail verdict.

### Estimate commands from physical keys

```sh
python -IB tools/test_momchain.py
python -IB tools/momchain.py --server /path/to/fteqw-sv64 --install /path/to/WOS-Client \
  --mtv demo.mtv --start 0 --length 67 --out new-window
```

This takes a v2 main-track Surf replay. Start is a zero-based offset from the first timed command, length defaults to 67 ticks (1.005 seconds). There are four comparisons, all using the **same stock mover**. No recorded wish direction or later position steers the simulation.

- `legacy` and `uniform` convert the 11-bit eye index using 360/2047 and 360/2048 respectively. The raw index is read before angle wrapping can merge 2047 and 0.
- `middle` estimates the midpoint of the angles that could have produced each index. The model assumes a signed angle truncated to a 16-bit word, reinterpreted unsigned, then scaled by 0.9999 and rounded into 2048 bins. This is an empirical model, not an exact user command or a change to the viewer.
- These three use the last observed press for opposed directions. Two directions first appearing together cancel because order is unknown. `cancel` keeps the midpoint estimate but always cancels opposing directions.

To write only the input file: `python -IB tools/momphysical.py demo.mtv new.in.txt --length 67`. The initial velocity, ground flag, duck flag, previous buttons and approximate rising grip are used; movement axes are estimated at full key strength (450), pitch and up are zero. Physical buttons can miss short taps and do not tell us analog strength, sub-tick order or when the camera was sampled. A small steering difference can change a later contact. The recorded camera can lag movement, and chain simulation does not run map triggers. Do not realign the recording or reset the seed to hide those discrepancies.

### Compare a synthetic command/state pair

```sh
python -IB tools/momchain.py --server /path/to/fteqw-sv64 --install /path/to/WOS-Client \
  --commands sample.cmd.tsv --states sample.state.tsv --out new-pair
```

This accepts the `surf-cmd-v1` and `surf-state-v1` test format. Use trusted local captures and an initial state with grip 1, no held keys and no crouch transition. ASCII, LF, tab-separated, one header per file, no column labels. The map is its lowercase basename; the hash is the lowercase SHA-256 of the BSP. Use binary32 values with enough digits to round-trip, 0/1 for flags. The cap must match the installed map's max velocity.

```text
surf-cmd-v1  map  hash  dt  gravity  airaccel  accel  friction  stopspeed  maxspeed  cap
tick  pitch  yaw  forward  side  up  jump  duck  walk

surf-state-v1  map  hash
tick  x  y  z  vx  vy  vz  grounded  ducked
```

Commands are pre-movement controls (degrees and axes before speed scaling), ticks 1..N. States are feet position and velocity, ticks 0..N. `wire` applies normal integer axis and angle packing. `delay` moves the controls one command late as a sensitivity check.

Optional: apply `tools/momchain.patch` with `git apply` **only in a spare engine checkout** matching the stock build (tested on `patch-3075`). Build a separate standalone Linux server there and add `--probe /path/to/test/fteqw-sv64`. Never ship or host this binary. Its `pairinput` option passes floating-point axes and view to the mover for the offline comparison. `axes` preserves only axes, `view` only angles, `exact` both. The probe must reproduce both stock controls, and its full-precision output must survive a repeat and replacing all state columns after tick 1 with dummy values. These mode names describe input precision, not a guarantee of matching movement. This tests the commands as supplied, not the code sampling a mouse or controller.

## How to interpret one-step results

- Every tick starts from recorded state, not the last prediction. Commands, friction and duck timing are approximations. This is not client prediction, a complete map entity timeline, a measure of latency, or an estimate of finish times. Avoid mixing independent players, game builds or map revisions into a single claim.
- `all` is the final timed start/stop interval, stop exclusive. `excluded` combines overlapping `skip_*` reasons: horizontal displacement inconsistent with final velocity × tick interval by >0.05 units, wish disagreement, duck transition, no-interpolation change. Real collisions may fail the horizontal check. `no_wish` lacks a recorded wish vector; `uncertain_yaw` cannot successfully refine a nonzero movement command from it. The rest are `matched` **input candidates**, not guaranteed identical state.
- `moving` and `high_speed` are matched samples starting at ≥260 and ≥2,000 units/s horizontally. `horizontal_stop` is <0.01 both before and after in Momentum. Do not discard the raw results or assume every stop is a bug. `no_model_warning` removes maps with selected missing-model/physics warnings, not a guarantee of complete assets.
- Ramp phases are proxies. Both Momentum endpoints must be airborne, WOS must report a single or repeated contact, and the contact normal must satisfy 0 < z < 0.7. Consecutive such observations give `ride`; otherwise `board`. `departure` is no contact after a ramp. Multiple distinct contacts stay ambiguous. Rising is determined by positive end vertical speed. `leave_ground` includes walking off an edge, not just jumps. No phase label proves which brush Momentum touched.
- Percentiles are nearest rank over ticks. `speed` = absolute difference of horizontal speeds; `velocity` = magnitude of the 3D velocity difference; `position` = 3D displacement error. Signed `mean_speed_delta` is WOS minus Momentum. `projections` are the most frequent final horizontal velocities along the recorded wish direction on airborne pairs with −12 ±0.001 vertical change and ≥1 horizontal vector change, rounded to 0.01. They can flag non-comparable recordings but are not recorded physics settings.
