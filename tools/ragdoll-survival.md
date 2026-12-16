# Survival ragdoll (`cl_ragdoll_survive`)

A crashed robot tries to survive instead of flopping. Client-only and cosmetic, **off by default**:
`cl_ragdoll_survive 1` turns it on. No movement, timing, netcode, recording or anti-cheat code is touched.
Everything is QuakeC steering the existing Box3D doll with `skel_ragupdate impulsebody`, like P2382's reflexes:
no engine change.

## What he does

- **Falls scared:** windmills, scared/terrified eyes, and screams (one of two voices, his own pitch,
  rising up to 20% as the floor nears). Says "ow" on each hit, in the same voice.
- **Braces** before impact: feet first, arms out at a wall, or curls up.
- **Grabs ledges** in reach, hangs, and pulls up and climbs over. Up to four tries, tiring each time; a retry
  can find **super strength** (15%, 45% on the last), zap eyes, and gets him over.
- **Lands and gets up** by himself (dazed, hands and knees, one knee, up), wobbles, shakes it off, turns to the
  camera and waves. No room to stand: he poses where he lies.
- **Too broken** (lost limbs + a hard fall): rocks, tries to roll face up, twitches, and dies with a flatline.
- Lost limbs are compensated everywhere (one-armed grabs and get-ups, stumps twitch, not the loose parts).

## Trying it

`cl_ragdoll_survive 1`, then crash. `hud_joke_debug 2` prints his story (and, per crash, why the ledge search
missed); `3` adds look/turn numbers; `4` adds a per-sample pose line that `tools/survive_frames.py` draws as
stick-figure sheets (`python3 tools/survive_frames.py ftesurf/logs/qconsole.log <out-prefix>`).
Art and sound changes need a full game restart; QC-only changes just a `map` reload.

## Your files this touches

- `src/client/cl_reflex.qc`: one line, `if (!RS_Survive(...)) RM_Brace(...)`.
- `src/client/cl_quakeplayer.qc`: registers the cvar. `src/cl_progs.src`: adds `cl_survive.qc` before `cl_reflex.qc`.
- `tools/ragman.py`: six mood faces (scared, terrified, strain, dizzy, relieved, happy) after your lid and blink,
  so skins 15-32; `ragman.iqm` and 54 PNGs regenerated with it (moods: 97 KiB of PNG, 876 bytes of skin table).
- `tools/test_ragman.py`: your budgets kept, plus 100 KiB for the moods.
- `tools/ragman_fx.py`: `scream()`, `ow()` and `flatline()`; six WAVs (476 KiB), gain-matched to 76 dB(A).
  Your existing sounds regenerate byte-identical.
- `src/release/release.ps1`: the new PNGs and WAVs in the ship list.

## Not tested

- **Performance.** Not measured. Each robot traces for ledges and footing at the reflex rate (20 Hz); a full
  pile-up with it on has not been timed against it off.
- Multiplayer (other players' wrecks surviving), and most maps: tried on a few, mostly `surf_colin_blaster_69000`.
- `cl_ragdoll_survive 0` returns before doing anything, but no A/B against main was run.

## Rough edges

- The get-up still looks a bit awkward, and the standing knee bends forward.
- Grab settings are deliberately overboard (reach 72 u, tops up to 60 u above the shoulders, up to 1200 u/s,
  a short-range magnet), to tune down from.
- Your P2385 settle spark/flicker can fire while a survivor lies dazed, before he gets up.
- The "slid off while posing" test (no ground within 14 u under the seat) may be strict; its log line
  gives its numbers.
- On surf maps he rarely grabs anything: crashes are into tall walls with no top in reach, and at a 500 u/s
  break setting every crash costs him a forearm first.

## Ideas not in this branch

- **Speech:** "I'm okay" / "I'm fine" when he survives, built from phonemes in the same voice (formant
  synthesis; the "k" as a velar click). Auditioned, intelligible-ish; shelved.
- **Vowel personalities:** each robot screams "ooo", "aaa" or "eee". Made and gain-matched, not added.
- **Grabbing ramp edges:** hang from a ramp's top edge (he could not stand on it after). The debug counts
  showed no ramp-only misses on the test map, so it was left out.
- **Real muscles:** an engine joint motor (`jointmotor` for `skel_ragupdate`) would let legs carry weight and
  the head turn properly; velocity steering can only approximate it. A Box3D sandbox found motors need a
  torque cap (springs have none) and that a pull-up takes about half the strength a 2D prototype used.
  That would move the engine pin, so it is your call.
