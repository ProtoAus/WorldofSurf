# Surf Adviser

**I came up short. What should I change on the next attempt?**

Pick a playable recording on the leaderboard and click **Compare**. In `hud_edit` → **Comparison**, enable **Surf Adviser**. After a matched ramp, the HUD suggests one experiment. For instance, if both players took off equally fast and flew for the same time, but you gained 14 u/s to their 39, try improving just that flight. If you took off 25 u/s slower and *gained the same amount*, the Adviser won't charge that deficit to your strafes.

## When the advice is universal

On an easy ramp good players ride many different lines, and a tip only tells you how one of them did it. On a brutal one they all do nearly the same thing: on surf_medley_fix Bonus 4 five different finishers enter four of the six ramps within 10 u/s of each other and the exit of one ramp sends all of them to the next within 27 to 70 units of height. So **tick Line on at least four finishes** of the same route, all on the map you are playing: a finish from surf_medley_fix does not count on surf_medley, which on 1 Jan 2027 had only three usable Bonus 4 finishes of one kind (Momentum) online. From four on, every limit below shrinks to 1.5 times the finishers' own spread (never under what a single tick can change), and the tip is about what everybody does, not about one player's taste.

When no launch can be compared, as on the first ramp of a route, a slow arrival is named first if it cost more height than the boarding did: entering 120 u/s slow is the mistake, boarding late is what follows from it.

## Controls

| Console | Purpose |
| --- | --- |
| `hud_compare_adviser 1` | Turn on tips in Comparison. Selecting Compare enables the parent HUD. |
| `hud_compare_report 1` | Replace the short summary with a **You / Line or range** table of launch, air gain, entry, board, ride, exit speed and exit angle. |
| `hud_compare_gap 1` | Opt into a static-map estimate of the next gap. No estimate means insufficient evidence. |
| `compare adviser` | Inspect the last eight ramp exits, newest first, before starting a new attempt. Includes ungraded contacts. |
| `compare adviser history` | Count diagnoses for the last matched ramp, including clean visits. |
| `scores lines` then `compare adviser 1 2` | Tick **Line** on two recordings first. Treat line 1 as yours, 2 as reference. This works without enabling the HUD and doesn't add to history. |

All three Adviser options default off. Set them back to `0` to disable. No new recording format, downloads, server processing, movement changes or automatic steering.

## Example: surf_hades2 B4

Use the map browser to obtain **surf_hades2**, not `surf_hades` or `surf_hades2_css`. Select **Bonus 4** (track 4, whole course, not stage 4). On the online leaderboard, include imports and select a playable normal-style completion; use **Get demo** if offered. A leaderboard time alone isn't enough. If several recordings are available, tick **Line** on more runs of the same route, style and port. Use a local WOS recording where possible. Playing against the clock lets the live trail and Comparison align their starts.

### Which runs count?

The pinned reference is the route to follow. An additional line only contributes to a range when it has a plausible finish trailer, matching sample count, identifying metadata, no reported abandonment or stitched attempt, and a comparable ride. Files with missing metadata can still be usable as a single reference. Distinct recordings, not slots or players, are counted. The inspected run is excluded. At least two qualifying references are needed for a range; otherwise the selected line supplies that number.

- Match exact map name, track, leg, tick interval and recorded or assumed gravity. Native groups use the recorded map CRC and available movement pin. Momentum demo imports use the importer's matching build tag. KSF imports are grouped separately by style and named port; their BSP build is unknown. Don't treat importer metadata as proof of the exact mounted map, style, or movement settings. Avoid mixing routes or physics when choosing lines.
- The selected reference and the first compatible loaded lines contribute up to eight distinct finishes in Line order, scanning at most twelve eligible candidates per ride. Compare the **observed range**, not an average or a minimum required for success. Each phase has its own evidence count. Positions and timing are relative to the selected line.
- Require a similar direction (cosine > 0.8) and both ends of a ride near the comparison points: within half the longer ride's length along the ramp (at least 192 units), and within 288 across and in height. Boarding 250 units late on a long ramp is a mistake to coach, not a different ramp. The ramp number and clock time are not used. Reject ambiguous repeated sections. Require a ride lasting at least 0.12 s. Gaps, resets, short brushes and thinned recordings can leave a ride ungraded. The Adviser can't assess a ramp you never touched.

## Reading the report

| Phase | What to look at |
| --- | --- |
| Run-up | Horizontal launch speed, plus gain and duration when at least 0.10 s of ground is recorded. A flying start or a one-tick brush isn't a measured run-up. |
| Flight | Horizontal gain from the last launch to the last air sample, duration and gain per second. A shorter flight may be a takeoff issue. Both launches must match. |
| Boarding | Horizontal speed before and after contact and energy change over that step alone. A clip can convert downward velocity to horizontal speed and still cost energy. |
| Ride | Net speed and energy change from first contact to departure. **Backturn** counts degrees turned against the net turn, including intentional corrections. **Rate change** is the time-weighted change between successive signed turn rates; compare similar sample rates. **Path bend** is horizontal heading change per 100 units of travel, not the shape of the brush. |
| Next ramp | The height you will have when the reference meets the next ramp, from your height and vertical speed at the exit. Strafing cannot change it. One degree at 1300 u/s with 1.5 s of air is 57 units. Ducking in the air is not modelled. |
| Ducking | Share of the flight and of the ride spent ducked. Only mentioned when all of four or more finishers agree and nothing else is wrong. |
| Exit | Horizontal speed, signed vertical speed, and velocity angle above horizontal in degrees, not camera pitch. Board and exit offsets are projected along the reference ride and to its left. Early/late means where along that line you were, not time lost. |

`e` is energy expressed as height: `z + (horizontal² + vertical²) / (2 × gravity)`. A downhill drop alone isn't counted as strafe gain. Missing gravity defaults to 800. Imported ramp contacts are inferred. A spread in successful runs is a reason **not** to chase a tiny difference to the fastest one.

**Turn and sync:** The console compares absolute yaw rate to the existing local strafe model over the same covered intervals. It withholds a model with less than 0.06 s or half the phase covered. Ramp targets need an actual plane and wish direction; imports often don't have them. Sync measures the fraction of committed turning time with side input pointing the right way (positive yaw = left, positive sidemove = right). Neutral or unavailable keys, turns under 15°/s and ambiguous repeated clocks don't vote. Repeated-clock yaw steps still count toward the next timed interval. Sync needs 0.06 s and at least a quarter of the phase. This is not a fraction of perfect movement or proof about a player's keystrokes.

**History:** Up to 20 live visits for each of 32 matched reference ramps in this client session. Counts are not wall-clock attempts at the whole map. An attempt missing before the ramp doesn't count. From four visits the exit trend compares mean horizontal exit speed in the newest half to the oldest half (discard the middle visit for odd counts). A diagnosis recurring at least three times is highlighted. Changing or reloading the reference starts a separate history.

**Gap model:** From the recorded exit velocity, try coasting and two sustained perpendicular air-strafe arcs. Use the live tick, gravity, air acceleration, maximum speed, rising friction and air cap, sweeping a standing player hull against solid and player-clip geometry each tick. A hit requires first contact near the next reference board (within 96 units) on a similarly oriented face. Stop on a hit or after at most 144 ticks per path. Skip unsupported or unclear flights, including recorded carriers, speed warps, ducking, changed gravity, missing faces and obstructed launches. No dynamic entities or trigger simulation. These are three sampled paths, **not** an engine resimulation, guarantee, or impossibility test. A different combination of strafes can still make a gap when all three miss.

## Validation and calibration

Run `python tools/test_surf_adviser.py <fteqcc> <qcvm>` for synthetic decision, reader, history and flight checks. The fixture supplies a simple collision plane, not a running game. For an in-game control, compare a recording to itself: matched rides should show no loss. Deliberately vary one phase in practice, check the response after a miss, and verify that mismatched ports don't get tips. See `lextest.md`.

With fewer than four finishes the limits are fixed: 15 u/s behind at entry, 10 u/s less air gain, 0.08 s less airtime, 15e board deficit, 20e ride deficit, 5° extra backturn, 48 units of position or 2° of exit angle. With four or more they are 1.5 times the range of the finishes, at most the fixed limit and at least 3 u/s, 5e, 1° and 16 units of height at the next ramp.

Measured on 1 Jan 2027 by leaving one real finish out and judging it by the others (distinct KSF finishes, forward style): a height tip on 0 of 25 ramps on Medley B4, 2% on Hades2 B4, 0% on Fiellu B4, Kvas B4 and Gigapede B4, 4% on Null B4, and 22% on the easier Hades2 B1, where finishers ride different lines. A Medley B4 finish changed to leave the third ramp lower is noticed from 15 u/s of vertical speed on, with the fixed limits from 30. On 33 staged maps with logged failures the tighter limits separate failed from passed attempts no better than the fixed ones; those maps are not precise enough to need them. Check false tips and missed matches against known successful completions on Hades2 B4, Fiellu B4, Kvas B4, Gigapede, Null and Anubis before tuning. Don't assume a diagnosis is a proven cause.
