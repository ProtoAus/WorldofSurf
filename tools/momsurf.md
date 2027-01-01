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

## How to interpret results

- Every tick starts from recorded state, not the last prediction. Commands, friction and duck timing are approximations. This is not client prediction, a complete map entity timeline, a measure of latency, or an estimate of finish times. Avoid mixing independent players, game builds or map revisions into a single claim.
- `all` is the final timed start/stop interval, stop exclusive. `excluded` combines overlapping `skip_*` reasons: horizontal displacement inconsistent with final velocity × tick interval by >0.05 units, wish disagreement, duck transition, no-interpolation change. Real collisions may fail the horizontal check. `no_wish` lacks a recorded wish vector; `uncertain_yaw` cannot successfully refine a nonzero movement command from it. The rest are `matched` **input candidates**, not guaranteed identical state.
- `moving` and `high_speed` are matched samples starting at ≥260 and ≥2,000 units/s horizontally. `horizontal_stop` is <0.01 both before and after in Momentum. Do not discard the raw results or assume every stop is a bug. `no_model_warning` removes maps with selected missing-model/physics warnings, not a guarantee of complete assets.
- Ramp phases are proxies. Both Momentum endpoints must be airborne, WOS must report a single or repeated contact, and the contact normal must satisfy 0 < z < 0.7. Consecutive such observations give `ride`; otherwise `board`. `departure` is no contact after a ramp. Multiple distinct contacts stay ambiguous. Rising is determined by positive end vertical speed. `leave_ground` includes walking off an edge, not just jumps. No phase label proves which brush Momentum touched.
- Percentiles are nearest rank over ticks. `speed` = absolute difference of horizontal speeds; `velocity` = magnitude of the 3D velocity difference; `position` = 3D displacement error. Signed `mean_speed_delta` is WOS minus Momentum. `projections` are the most frequent final horizontal velocities along the recorded wish direction on airborne pairs with −12 ±0.001 vertical change and ≥1 horizontal vector change, rounded to 0.01. They can flag non-comparable recordings but are not recorded physics settings.
