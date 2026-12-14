# Timer compatibility and installation · {{tag}}

**Source audit, not live server certification.** These are independent review files. Keep an untouched backup, use a test server without public records, and check the actual map revision. Reusing a map name does not guarantee the same geometry.

## Pick one reader

| Server | Full collection | Individual pack | How progress is represented |
|---|---|---|---|
| World of Surf | `native/` | Original JSON in every pack | Original tracks, segments and checkpoints, unchanged |
| [Shavit-Surf-Timer](https://github.com/bhopppp/Shavit-Surf-Timer) · CS:S | `z/` | `shavit-surf-timer.7z` → `z/` | Stages from 2 or linear checkpoints from 1; up to 12 bonus tracks |
| [bhoptimer](https://github.com/shavitush/bhoptimer) | `bhoptimer/z/` | `bhoptimer.7z` → `z/` | Numbered **stage splits** from 1 for every subsequent segment start and checkpoint, up to 8 bonus tracks |
| [wrldspawn/surf-zones](https://github.com/wrldspawn/surf-zones) | Surf rows marked + | `wrldspawn-additions.7z` → `z/` | Surf fork format; missing map names only at the audited revision |
| [Healthy Zones](https://github.com/ManifestManah/Shavit-Timer-Healthy-Zones) | Choose the underlying timer above | No separate file | Plugin listens for entering a start zone |

Never mix the two Shavit folders. An individual pack puts its own files at the top-level `z/`. Use `report.json` to look up `map`: top-level `status`, `warnings` and `candidate_sha256` describe **Surf**; `bhoptimer.status`, `warnings`, `split_count` and `sha256` inside the bhoptimer object describe **stock**. `wrldspawn_addon` marks the missing-only set. If any required route cannot be represented, that timer gets **no file** for the map. No automatic track truncation or map aliases.

## Local test (recommended)

1. Use the matching timer, SourceMod plugins `shavit-zones` and `shavit-zones-json` from the same build and their dependencies. Enable the JSON plugin if it shipped disabled. Folder mode uses **RIPExt** (`JSONArray.FromFile`) even if another HTTP backend is selected. Check `sm plugins list` and `sm exts list`. These downloads do not install software or database tables.
2. Back up the current configuration and files. For a JSON-only test edit the corresponding lines in `cfg/sourcemod/plugin.shavit-zones.cfg`:

   ```cfg
   shavit_zones_usesql 0
   shavit_zones_useprebuilt 0
   shavit_zones_enforcetracks 1
   ```

   In `cfg/sourcemod/plugin.shavit-zones-json.cfg` set:

   ```cfg
   shavit_zones_json_enable 1
   shavit_zones_json_folder 1
   ```

3. Copy **one** lowercase `<map>.json` from the selected `z/` to `addons/sourcemod/data/zones-cstrike/z/<map>.json` on CS:S. Stock also chooses `zones-csgo` or `zones-tf2` according to the game; a zone for one map build is not automatically portable to another. Never copy `native/` into a Shavit folder. Change to another map and back to clear the per-map cache.
4. Verify all starts and finishes, stages, checkpoint order, bonus restarts and stage teleports. Test both sides of each boundary while standing, crouched and moving quickly. Check speed limits, start positions, yaw, map I/O, gravity and server-specific fixes. Compare against the original and check for missing or duplicate triggers. Restore the prior configs and zone files to roll back. Do not transfer records across changed layouts without review.

## Optional HTTP source for an isolated test

Instead of folder mode, set `shavit_zones_json_folder 0`, `shavit_zones_json_ripext 1` and **one** URL in the JSON config. Keep `{map}` literal. The tag is pinned so a future release cannot silently change your zones.

**Surf fork**

```cfg
shavit_zones_json_url "https://raw.githubusercontent.com/ProtoAus/world-of-surf-zones/refs/tags/{{tag}}/z/{map}.json"
```

**Stock bhoptimer**

```cfg
shavit_zones_json_url "https://raw.githubusercontent.com/ProtoAus/world-of-surf-zones/refs/tags/{{tag}}/bhoptimer/z/{map}.json"
```

These are public static files, not a managed game service. A missing map, HTTP outage or rate limit can mean **no zones**. Prefer a reviewed local copy. A loaded array replaces the timer's current zones, not a merge. Stock supports folder mode `2` (local first if the file exists, otherwise HTTP); the Surf fork treats every nonzero value as local-only.

## Why the files differ

- **World of Surf:** [Zone_AddTrack](https://github.com/ProtoAus/WorldofSurf/blob/c7fdef0d3e3744de414063f0e32dc26ad2d098f1/src/shared/sh_zones.qc#L1542) assigns types by segment/checkpoint position. All regions of one logical marker share an ordinal. Generated IDs distinguish physical boxes. The native JSON remains the source of truth, including checkpoint requirements.
- **Surf fork** ([71e4beb reader](https://github.com/bhopppp/Shavit-Surf-Timer/blob/71e4beb680407870239c9fd889ac5d29d527536d/addons/sourcemod/scripting/shavit-zones-json.sp#L390), [touch logic](https://github.com/bhopppp/Shavit-Surf-Timer/blob/71e4beb680407870239c9fd889ac5d29d527536d/addons/sourcemod/scripting/shavit-zones.sp#L6871)): starts the first staged segment as stage 1. Entering the next stage can finish the preceding stage and report a split. Checkpoints are ignored on staged tracks. The editor excludes bonus stages/checkpoints; [core stage changes](https://github.com/bhopppp/Shavit-Surf-Timer/blob/71e4beb680407870239c9fd889ac5d29d527536d/addons/sourcemod/scripting/shavit-core.sp#L3295) can signal a change back to main. We refuse mixed layouts and bonus splits, and keep data below 64.
- **Stock** ([4d8e3cc reader](https://github.com/shavitush/bhoptimer/blob/4d8e3ccbca145b1fa1cf798bc491e81e456e3f70/addons/sourcemod/scripting/shavit-zones-json.sp#L391), [stage handling](https://github.com/shavitush/bhoptimer/blob/4d8e3ccbca145b1fa1cf798bc491e81e456e3f70/addons/sourcemod/scripting/shavit-zones.sp#L5434)): unknown `checkpoint` types are skipped. The practice checkpoint plugin does not add this JSON type. Each run resets the last split to zero. Stock reports increasing `stage` numbers on the active track and [uses the number as an index](https://github.com/shavitush/bhoptimer/blob/4d8e3ccbca145b1fa1cf798bc491e81e456e3f70/addons/sourcemod/scripting/shavit-wr.sp#L3155) in a 69-entry array, so we use 1–68 per track. Example: start → checkpoint → next segment → checkpoint → end becomes start → split 1 → split 2 → split 3 → end. **No independent stage clock or enforced checkpoint order.** Stock stage commands may allow teleporting to new split markers; test them or restrict access before use.
- **Both** load arrays with `id`, `type`, `track`, `point_a`, `point_b` and optional `data`, `dest`. They can hold 128 physical zones. Neither guarantees native touch timing, ordered checkpoints or matching restart rules. Non-rectangular regions use enclosing boxes. The [Surf trigger builder](https://github.com/bhopppp/Shavit-Surf-Timer/blob/71e4beb680407870239c9fd889ac5d29d527536d/addons/sourcemod/scripting/shavit-zones.sp#L6722) always shrinks Z; thin regions are raised to 73 units. [Stock](https://github.com/shavitush/bhoptimer/blob/4d8e3ccbca145b1fa1cf798bc491e81e456e3f70/addons/sourcemod/scripting/shavit-zones.sp#L5301) shrinks only when there is room, so its files retain positive native heights. `shavit_zones_box_offset` has different meanings; do not copy its value between timers.

## Existing wrldspawn installation

[5102563](https://github.com/wrldspawn/surf-zones/tree/51025635e19b833c00bb69c88559cea087434e0d) is a dataset, not another timer. The add-on excludes the 81 `z/` names in that snapshot. It has no upstream JSON, Stripper files, style changes, mapfixes or velocity settings. Preserve your existing fixes. Compare against **your current files** and add only missing names to a **copy** of your local folder. If you use their HTTP feed, prepare a combined local mirror first or select a single reviewed source per map. Simply extracting an add-on does not extend a remote URL.

## Healthy Zones

[The plugin source](https://github.com/ManifestManah/Shavit-Timer-Healthy-Zones/blob/b33c1ec77d9cfb38f7b446fb0ce1fd781f774d28/addons/sourcemod/scripting/custom_HealthyZones.sp#L22) targets CS:GO and listens to the six-argument `Shavit_OnEnterZone`. Both audited timers declare that forward and enumerate `Zone_Start` as 0. Our files preserve those starts on main and bonus tracks. This is **source-level event compatibility**, not proof the old compiled plugin runs on CS:S. Compile against the installed timer's matching includes and test on a separate server. With the plugin loaded, entering a main or bonus start below 100 HP should restore 100; entering a split or end should not. Health above 100 should not be lowered. No plugin binary is bundled.
