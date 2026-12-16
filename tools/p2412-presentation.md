# Robot carry, flight and shot presentation (P2412)

## Scope of the Source comparison

Reviewed Valve's [public Source SDK 2013](https://github.com/ValveSoftware/source-sdk-2013/tree/20709ee115380dea9bdab5da70243262d25ae1dd/src/game) and the model tables in local Steam installs. This is a presentation comparison, not an audit of the private CS:S, CS:GO or Portal branches. The game here runs on FTE. Don't infer gameplay timing or network compatibility from visual similarity.

- [C_BaseCombatWeapon](https://github.com/ValveSoftware/source-sdk-2013/blob/20709ee115380dea9bdab5da70243262d25ae1dd/src/game/client/c_basecombatweapon.cpp): `ShouldDraw`, `DrawModel` and `CalcOverrideModelIndex` separate the owner viewmodel, active world model and in-eye spectator. Its attachment lookup also distinguishes the two models. In WOS, `WP_Frame` owns first person, `QP_Pose` and `RM_ShowProp` own the articulated world body. Use its visibility and alpha, including external-only submission for the local body. Don't attach the first-person arm rig to a second skeleton.
- [C_BaseAnimating](https://github.com/ValveSoftware/source-sdk-2013/blob/20709ee115380dea9bdab5da70243262d25ae1dd/src/game/client/c_baseanimating.cpp): `SetupBones_AttachmentHelper` composes animated bone and local attachment transforms. Our robot has no matching human hand rig to merge. `RM_Grip` solves the arm, then reads the **achieved** wrist and applies a per-model basis. The HL2 plugin holds only the scoped world props in bind space; applying the first available sequence turned the pistols upright. The tip flash uses an estimated local offset, not Source muzzle attachments. No slide, magazine or finger animation on these rigid props.
- [CBaseCombatWeapon](https://github.com/ValveSoftware/source-sdk-2013/blob/20709ee115380dea9bdab5da70243262d25ae1dd/src/game/shared/basecombatweapon_shared.cpp): the viewmodel gets a sequence; a player reload is a separate activity. `SequenceDuration` matters. WOS uses the authored viewmodel clips plus procedural body motion. **Deliberate difference:** no ammo simulation, action lock or change to the map's firing cadence. `weapon_reload` requests a gesture. Switching or firing interrupts it.
- [Client effect dispatch](https://github.com/ValveSoftware/source-sdk-2013/blob/20709ee115380dea9bdab5da70243262d25ae1dd/src/game/client/c_te_effect_dispatch.cpp) and [impact FX](https://github.com/ValveSoftware/source-sdk-2013/blob/20709ee115380dea9bdab5da70243262d25ae1dd/src/game/client/fx_impact.cpp): Source can route effects with impact data and choose sound by surface. WOS's avatar event has just two bytes. `RM_ShotFX` follows the existing first-person convention: estimate a solid contact with a client trace, use generic impact audio and a capped spark effect. No surface-specific sound or guaranteed agreement on moving geometry. The server's knife player-contact bit takes precedence over a wall. Portal travel and arrival stay on the portal wire.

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
- `*held` is server-published public appearance: weapon bits 0–5, Legacy family bit 6, reload serial above. It contains neither position nor aim. Read state on first sight, don't replay old reloads. A late joiner should see an idle held model before the first shot. A drop should clear it.
- `cfg/test/p2412flight.cfg` is an offline smoke test from fresh `surf_pools`. Compare motion and settling in `ragdoll_status`, held model and support states, and the final empty hands. `cl_ragdoll_gear 0` disables robot carry. `cl_weapon_sfx`, `cl_weapon_muzzleflash` and `cl_ragdoll_sparks` control the new presentation.
- For two players, equip before the second connects. With both in view, fire once each with Glock, USP and Scout, then use both knife actions. Compare `ragdoll_status` local and remote counters; do not count `PB_SHOT` packets as events. Aim at nearby static geometry and compare the developer `robot wall FX` point with the server trace. Repeat with a miss. Check both banks while carrying: the right wrist should never reach for the face, the left may release the foregrip. Listening for mix, rapid camera switches, latency and visual feel still need human testing.
