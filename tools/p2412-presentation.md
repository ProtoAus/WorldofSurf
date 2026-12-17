# Robot carry, flight and shot presentation (P2412)

## P2419 update: model variants and knife contacts

The mounted CS:S USP uses separate plain and silenced world models. The robot brings the barrel to its free hand, switches props at the corresponding CS:S sound cue and returns to its firing stance. A first observation or weapon change snaps to the current variant. Missing silenced art falls back to the plain prop. As with the other pistols the remote model represents CS:S; a local Legacy USP-S uses the opposite mode convention. First-person animations are still the mounted clips.

The CS:S and Legacy world knives have a diagonal blade in bind space. Held pitch is limited to 39° up and 41° down independently of the camera. Primary sweeps across the body and secondary drives forward. A player hit uses the server's existing event; a surface contact or miss is cosmetic. A hard surface can show the short mounted `decals/manhackcut` with a small material response. This is an approximation, not verified retail particle or decal parity. `cl_weapon_impacts 0` disables new visuals without muting the sound. Try `exec cfg/test/p2419gear.cfg` offline.

## P2418 update: held props

The two Portal world models aren't interchangeable. In bind space the original's upper claw is on −X and its barrel faces −Z. The sequel uses +Y and +Z respectively. Only these mounted shells get the brightness adjustment. The local stand-in keeps its original axes and colour.

The robot uses the same mounted `effects/muzzleflash4` texture as first person, matching the base texture in the local CS:S `sprites/muzzleflash4` material. The Glock, USP and Scout world meshes have `muzzle_flash` at the `ValveBiped.flash` bone origin. Apply the submitted, scaled model axes **once** to that bind position: `gettaginfo` uses entity angles, not `RF_USEAXIS`. The sprite faces the viewer with normal world depth, not the first-person depth override. The 40 ms duration, scale and rotation are local presentation choices, not a claim of particle-system parity.

## P2416 update: material-aware impacts

The first-person and robot paths now call the same presentation helper for ordinary ranged contacts. It uses the same render-face lookup and `$surfaceprop` cache as footsteps. Concrete/tile uses flecks and dust, metal uses streaks, wood uses chips, glass uses shards and a cracked decal, and loose soil gets a dust puff without a hard-surface mark. Knife contacts now share this path with separate sounds and marks; Portal effects are separate. Surface sounds fall back to concrete when the requested sample is missing.

The viewer's mounted VMTs and textures supply the available art and decal dimensions. Missing assets don't get packaged or downloaded. Particles are approximations, not a port of the retail effect code. The trace is still visual, so a moving surface or late pose can disagree with the server. Only static world geometry gets marks (up to 32, lifetime 18 seconds); the particle pool has 64 slots. Sky and tool faces are ignored. `cl_weapon_impacts 0` stops new visuals, not sound. The camera settings and hand pose are documented in [quake-player.md](quake-player.md). Smoke test: `exec cfg/test/p2416aim.cfg` on a fresh offline `surf_pools`.

## Scope of the Source comparison

Reviewed Valve's [public Source SDK 2013](https://github.com/ValveSoftware/source-sdk-2013/tree/20709ee115380dea9bdab5da70243262d25ae1dd/src/game) and the model tables in local Steam installs. This is a presentation comparison, not an audit of the private CS:S, CS:GO or Portal branches. The game here runs on FTE. Don't infer gameplay timing or network compatibility from visual similarity.

- [C_BaseCombatWeapon](https://github.com/ValveSoftware/source-sdk-2013/blob/20709ee115380dea9bdab5da70243262d25ae1dd/src/game/client/c_basecombatweapon.cpp): `ShouldDraw`, `DrawModel` and `CalcOverrideModelIndex` separate the owner viewmodel, active world model and in-eye spectator. Its attachment lookup also distinguishes the two models. In WOS, `WP_Frame` owns first person, `QP_Pose` and `RM_ShowProp` own the articulated world body. Use its visibility and alpha, including external-only submission for the local body. Don't attach the first-person arm rig to a second skeleton.
- [C_BaseAnimating](https://github.com/ValveSoftware/source-sdk-2013/blob/20709ee115380dea9bdab5da70243262d25ae1dd/src/game/client/c_baseanimating.cpp): `SetupBones_AttachmentHelper` composes animated bone and local attachment transforms. Our robot has no matching human hand rig to merge. `RM_Grip` solves the arm, then reads the **achieved** wrist and applies a per-model basis. The HL2 plugin holds only the scoped world props in bind space; applying the first available sequence turned the pistols upright. The tip flash uses an estimated local offset, not Source muzzle attachments. No slide, magazine or finger animation on these rigid props.
- [CBaseCombatWeapon](https://github.com/ValveSoftware/source-sdk-2013/blob/20709ee115380dea9bdab5da70243262d25ae1dd/src/game/shared/basecombatweapon_shared.cpp): the viewmodel gets a sequence; a player reload is a separate activity. `SequenceDuration` matters. WOS uses the authored viewmodel clips plus procedural body motion. **Deliberate difference:** no ammo simulation, action lock or change to the map's firing cadence. `weapon_reload` requests a gesture. Switching or firing interrupts it.
- [Client effect dispatch](https://github.com/ValveSoftware/source-sdk-2013/blob/20709ee115380dea9bdab5da70243262d25ae1dd/src/game/client/c_te_effect_dispatch.cpp) and [impact FX](https://github.com/ValveSoftware/source-sdk-2013/blob/20709ee115380dea9bdab5da70243262d25ae1dd/src/game/client/fx_impact.cpp): Source can route effects with impact data and choose sound by surface. WOS's avatar event has just two bytes. `RM_ShotFX` follows the first-person convention: estimate a solid contact with a client trace. `CF_Contact` chooses the surface response locally. There is no guaranteed agreement on moving geometry. The server's knife player-contact bit takes precedence over a wall. Portal travel and arrival stay on the portal wire.

## Timing references

Seconds, from local model animation descriptors, `(frames - 1) / fps`. FTE's `frameduration` can include the terminal frame. For example, `weapon_info` showed 2.171, 2.703 and 2.933 for the three first-person reloads. The impulse is short; most of each gesture is recovery. Another event can start before recovery finishes.

| Local asset family | Action | Body duration (s) |
| --- | --- | --- |
| CS:S Glock | single / burst / reload | 0.500 / 0.750 total / 2.143 |
| CS:S USP | either mode / reload | 1.000 / 2.676 |
| CS:S Scout | fire / reload | 1.286 / 2.900 |
| CS:S knife | slash / stab miss | 1.182 / 1.500 |
| Legacy default knife | light / heavy | 1.167 / 1.167 |
| Portal and Portal 2 | fire / fizzle | 0.500 / 0.500 |

Legacy knife choices share one default world mesh, not an advertised reproduction of workshop paints. The viewmodel workshop is separate. These aliases use the viewer's mounted games; the build contains no extracted retail files. Missing portal content uses the existing stand-in. A viewer without the required CS:S models can still see the robot.

## WOS event path and controls

- `SV_WeaponEvent` already signals `Pose_WeaponEvent`. The owner has `STAT_QP_SHOT`, eligible visible remote bodies have `PB_SHOT`. A shot serial derived from `weaponframe` repeated on re-equip. Advance an independent avatar serial; retain kind and mode. On a slow listen host the first send could be 217 ms old (20 simulation ticks) and the 180 ms check discarded it. Bound freshness to the body's 350 ms discontinuity and require the same item to still be held. `QP_ReadShot` filters duplicate events. This is still best effort, not a reliable channel. No new pose bytes or per-frame bone transmission.
- `*held` is server-published public appearance: weapon bits 0–5, variant bit 6 (Legacy knife or silenced USP), reload serial above. Variant changes never advance the reload serial. It contains neither position nor aim. Read state on first sight, don't replay old reloads. A late joiner should see an idle held model before the first shot. A drop should clear it.
- `cfg/test/p2412flight.cfg` is an offline smoke test from fresh `surf_pools`. Compare motion and settling in `ragdoll_status`, held model and support states, and the final empty hands. `cl_ragdoll_gear 0` disables robot carry. `cl_weapon_sfx`, `cl_weapon_muzzleflash` and `cl_ragdoll_sparks` control the new presentation.
- For two players, equip before the second connects. With both in view, fire once each with Glock, USP and Scout, then use both knife actions. Compare `ragdoll_status` local and remote counters; do not count `PB_SHOT` packets as events. Aim at nearby static geometry and compare the developer `world contact:` material and mark on both clients. Repeat with a miss. Check both banks while carrying: the right wrist should never reach for the face, the left may release the foregrip. Listening for mix, rapid camera switches, latency and visual feel still need human testing.
