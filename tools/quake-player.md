# Optional Quake remaster player

This requires the updated World of Surf engine and gamecode, and the Steam copy of Quake with `rerelease/id1/pak0.pak` installed. Turn it on in Settings > Controls > Quake player models, or at the World of Surf console:

```text
quake
```

This saves the selection, mounts the Quake player mesh, skin, animation and fallback weapon sounds, and activates the Box3D backend built into the released Windows and Linux x64 clients. No standalone physics plugin is required. It does not mount the entire remaster `id1` directory or load Quake's gamecode. Use `quake off` to return to the stock player, or `fs_unload quake-player` to stop remounting the add-on as well. You can run `quake` after joining a map: the client attaches Box3D to the running map when the backend is available. `quake_player_status` reports the model, animation, shots and crash effects while in a map.

The live body has blended idle/walk and upper-body weapon actions. First-person viewmodels and their sound path are unchanged. With Quake models on, every player you see is drawn as a Quake avatar in their own Body and Belt colours, whether or not they own Quake. Turn them off and every player is stock. The choice only changes your own screen; there is no server setting. On a lobby with the pose stream you see each player moving and firing, and hear positional weapon sounds. Gunfire follows accepted server shots, not clicks that the server rejects; cosmetic footsteps follow the received movement and prefer mounted CS:S samples, with a quiet Quake landing sample as a fallback. Portal shots keep their existing sound path. Players who don't own Quake can't turn it on, because the files come from your own Steam copy; they see every player stock. In `ghost` mode, when spectating, and in Jargon's preview, the body you left behind is drawn as the Quake avatar at `ghost_alpha`. Replay bodies and race ghosts are unchanged.

## Player height

`cl_quake_player_scale` defaults to `1.33` on updated clients, putting the standing avatar's visor nearer the Source standing eye height. Use `cl_quake_player_scale 1` for the original size, or tune it from `0.75` to `1.5`. The setting is saved locally and applies to all Quake avatars you see; it is not sent to other players. It does not change the player hull, first-person eye position, or stock avatars.

A crash uses the avatar's scale at impact for the body, the dropped gun and axe, their collision shapes, and the ragdoll's joints. Changing the cvar updates live avatars, not bodies or weapons already in a crash or pile. `quake_player_status` reports the effective standing scale and current local ragdoll scale. With an older engine, the live model and ragdolls both stay at the original size.

## Player colours

Choose **Body** and **Belt** in the player customizer. Like Quake's multiplayer shirt and pants colours, these replace only the two colour ramps in the original indexed skin: Body changes the uniform, Belt changes the waist, and both retain their light and dark shades. The rest of the skin, separate weapon models, and stock Surf avatars are unchanged. Each visible Quake avatar and its crash ragdoll use that player's own choices. You can change them without reconnecting. Online, this requires both an updated client and an updated lobby client-VM. Clients up to 0.1.90 do not load the original skin and paint the whole avatar in those two colours; the next client release fixes this.

## Camera modes

On an updated client and lobby, type `thirdperson` for a chase camera and `firstperson` to switch back. These commands do not require `sv_cheats`. The chase camera pulls in near walls and falls back to first person when there's no space. The choice is saved locally; `cl_surf_camera 0` restores the default of first person with the optional automatic crash view.

## Ragdoll physics settings

These are client-only and cosmetic; they don't change movement or runs.

- `r_ragdoll_timescale` (default `1`) is the ragdoll clock: `0.5` plays crashes at half speed, `0` freezes them (you can still orbit the camera).
- Physics runs at `r_ragdoll_rate` steps per second (default `100`, from `20` to `200`; saved) with gravity 800, and `physics_box3d_substeps` (default `4`) solver substeps per step. Bodies are drawn between their last two steps, so a lower rate still moves smoothly at any frame rate.
- `physics_box3d_ragdoll_angulardamp` (default `4`) and `physics_box3d_ragdoll_lineardamp` (default `0.4`) set how quickly limbs and the whole body lose speed. `physics_box3d_ragdoll_stiffness` (default `2`, in Hz) and `physics_box3d_ragdoll_springdamp` (default `1`) pull limbs back toward the rest pose. These four apply to ragdolls spawned after the change.
- `physics_box3d_maxlinearspeed` (default `0`, Box3D's own limit of about 16,000 units/s) caps body speed. Set it before loading a map.
- How fast the body leaves the wall comes from your impact, not a setting: up to 72% of 260 units/s along the wall, vertical speed held between -245 and 165, plus 30 to 105 units/s away from the wall for harder hits.

### CPU cost

A body costs physics time only while it moves: one falling crash body takes about 0.15 ms per step (about 1.5% of one core at 100 steps per second), and a settled pile costs nothing. The expensive moment is a new crash landing on a pile, because it wakes every body it touches. In the P2279 rig (one wall, 13 crash scenes, 202 bodies), a crash woke up to 169 bodies for 2-3 seconds at about 2 ms per step, a fifth of one core. Measured on Linux beside another session's rig, so treat these as ratios:

| Setting | Physics time per step, 120-179 bodies awake | Per second |
|---|---|---|
| defaults (100, 4 substeps, 1 thread) | 2.0 ms | 200 ms |
| `r_ragdoll_rate 50` | 1.9 ms | 94 ms |
| `physics_box3d_substeps 2` | 1.3 ms | 130 ms |
| `physics_box3d_threads 4` | 0.94 ms | 94 ms |

- `r_ragdoll_async` (default `1`, saved) runs that physics time on its own worker thread while the main thread draws the frame, so almost none of it lands on the main thread. Bodies are drawn one frame later; nothing else about them changes. In the P2281 rig (72 fps, 16 crashes into one fully pushable pile), the main thread's physics time over the run fell from 7.9 s to 0.13 s. The worst second fell from 294 ms to 42 ms, the one-time build of the map's collision when the first body appears; otherwise it stayed at or below 1.1 ms. `0` steps them on the main thread as before. `2` (worker) and `3` (main thread) print both threads' physics time once a second.
- `cl_quake_pileup_live` (default `4`, saved) is the main saving: only the newest four pile scenes stay pushable. Once an older scene has settled, its body, gun and axe turn static, so a new crash still lands on them but cannot move or wake them. A crash then wakes at most about 65 bodies. `0` sets every scene solid as soon as it settles; `16` keeps the whole pile pushable, as before P2279.
- `r_ragdoll_rate 50` halves the time per second. Fast bodies can pass through each other a little more at lower rates.
- `physics_box3d_substeps 2` saves about a third. The joints stretch slightly more.
- `physics_box3d_threads 2` to `8` spreads each step over more cores and changes nothing in how bodies move. At 4 threads the main thread's share dropped by about half with a large pile awake, and by about a fifth for one body. The setting also applies to Box3D props in local games, and idle worker threads sleep. With `r_ragdoll_async 1` this time is already off the main thread.
- Drawing a pile is cheap: 13 bodies in view (9 solid) cost about 0.3 ms of main-thread time per frame (0.2 ms of draw calls, 0.1 ms of game code) and 0.1 ms of GPU time on an RTX 2080 SUPER. Solid bodies are never stepped, captured or updated again until they are cleared.

## Third-person wall crashes

Type `quake` to enable the avatar. In the map or lobby, enable the crash joke:

```text
hud_jokes 1
hud_crash 3
```

Modes `1` (WASTED) and `2` (YOU DIED) also work. You do not have to enable `chase_active` or unmute the joke audio. A qualifying wall hit cuts from first person to a lower camera that follows the local Box3D ragdoll. Fail teleports can move the real player without pulling an active camera off the body. The camera returns when the joke finishes, or early on reset or save load. `firstperson` also cancels it and keeps future crashes in first person; use `cl_surf_camera 0` or `thirdperson` to re-enable the optional cut. With matching client and lobby gamecode, `sv_cheats` can stay off.

If it stays in first person, use `quake_player_status` in the map. Check `ready 1`, `chase 1` (permission, not `chase_active`), `Box3D plugin 1`, and `ragdoll enabled 1`. `hud_joke_debug 2` logs whether a wall hit was detected and whether the camera entered or retired. `joke_test wasted` previews the overlay only; it does not simulate a collision.

The ragdoll takes over from the last rendered pose. Its chest rebounds while the limbs keep some slide along the wall. The gun and axe separate and tumble as independent physics bodies with collision boxes fitted in the mesh's bone space. Like the ragdoll, they pass through map trigger volumes but still collide with solid geometry. The body and both props interpolate between Box3D ticks. The camera cuts immediately to about 145 units back in open space; move the mouse to orbit the ragdoll. Position and aim are smoothed, and the camera can pull closer to stay out of walls. The joke text uses linear filtering independently of the rest of the HUD. Ducked impacts still get the sound and decals but skip the standing-size doll.

No CS:GO mount is needed. If Steam CS:S is installed, the add-on mounts the shared `hl2` media packs that ship **with CS:S**. Blood textures preload when the Quake avatar activates. Wall hits can place several varied, speed-scaled splats (`vbsp_decals 1`). They use the same cached, surface-clipped decal path as paint, with a single clamped texture pass that modulates the already-lit wall. The CS:S body and flesh impacts play at the hit, with a crack on harder hits and a separate thud when the ragdoll falls onto the floor. Set `cl_quake_impact_volume` from `0` (off) to `1` (default `0.8`). Missing media simply skips the corresponding effect.

On an updated Source-movement lobby, Quake-enabled viewers in the server's potentially visible set (PVS) receive a one-shot event when another player hits a wall hard enough: any player since P2285, not only players with Quake on themselves. The lobby sends those crashes only to viewers that ask for them (userinfo `_qall 1`, set by P2285 client code), so a lobby whose client code is older than its server code sends nothing new. Each viewer creates the ragdoll, weapon drops, blood and positional impact sound locally using their own mounted assets and effect settings. The viewer's camera and HUD do not cut away. Only the impact seed is networked, so poses can differ slightly between clients. Use `cl_quake_remote_crashes 0` to opt out of receiving peer crashes without changing your avatar or own crash camera. Older clients and servers keep their previous behavior.

While your crash camera is active, local live-player footsteps, jumps, landings and water sounds are muted, along with the usual local teleport cues. The ragdoll impact and other players' sounds still play.

Set `cl_quake_pileup 1` to keep settled local and remote ragdolls, dropped weapons and blood until the map changes, you clear them, or the oldest effects are replaced. The client caps the pile at 16 crash scenes and 192 blood decals. A crash body joins the pile however its crash view ends: the joke finishing, a reset or save load, `ghost`, or another camera. A player's earlier body also joins when they crash again. Quiet piles sleep with their collision shapes intact, including bodies that keep nudging each other in a stack, and a new ragdoll or dropped weapon can wake them on contact. A sleeping pile costs no physics time. Older scenes beyond the newest `cl_quake_pileup_live` (default 4) turn solid once settled (see CPU cost above). At most four already-moving scenes are kept when a new scene joins the pile. Debris still moving after 5 seconds, or falling more than 1536 units below where it was kept, is discarded. The meshes are linked at their actual locations for PVS culling; the blood uses the world's clipped decal PVS. With pileup off (default), corpses expire with the crash and blood lasts 12 seconds. Switching it on keeps any splats that are still present, as well as new ones. Use `quake_clear` or set `cl_quake_clear 1` for a one-shot cleanup. Turning pileup off also clears accumulated effects.

Ordinary landings, ramp boards, and console previews do not spawn a doll. A local wall crash needs a nearly vertical face at body height and substantial speed loss into that face. The player can still have speed left along the wall. A fast redirect along or up a ramp is not a crash. This is local presentation: the player hull, damage, movement and run timer still behave normally. Without Box3D, the usual joke still plays without the doll or camera cut. Use `cl_quake_ragdoll 0`, `cl_quake_blood 0`, or `cl_quake_sfx 0` to disable the doll/camera, blood, or avatar footstep and weapon sounds respectively.
