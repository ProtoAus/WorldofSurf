# Ragdoll Man and the optional Quake player

In **Settings > Ragdoll**, choose **Stock**, **Quake** (try the mounted player, otherwise Ragdoll Man) or **Ragdoll Man** (built in, default on new installs). This changes the players you see, not anyone else's setting. The **Crash ragdoll** switch works for both jointed models without joke screens. `cl_surf_camera 0` allows the automatic crash camera. Try `thirdperson` to see yourself, or `hud_player` to change Body and Belt colours.

## Ragdoll Man

No Steam purchase or mount required. Type `ragdoll on` to select the robot.

- Each player gets one of three chest emblems (Breaker, Pulse, Impact), seeded by the map, connection and slot. The old `cl_ragman_skin` and `cl_ragdoll_skin` preferences no longer select a lobby-wide paint. Body and Belt still tint the shells and trim. Live eyes blink and can short out briefly on bumps. Crashes go to Xs, even with reactive eyes disabled.
- The visor sits about 62 units above the feet at rest, 45 when crouching on Source maps. The knees and hips bend rather than shrinking the body. A single stride phase drives all eight directions. Two-link IK plants and banks each sole on walkable slopes, lowers the hips to reach the downhill boot, lifts the passing boot and bends each elbow toward its own wall contact. This is not a surface magnet during a surf or jump. Head and torso follow pitch. The crouch transition takes about 0.18 s. At rest the shoulders breathe and the eyes blink every 5–7 s, including Customize. Different movement profiles retain their standing scale. Neither the animation nor the brief handholds on falling bodies affect movement.
- Look about 35° left or right while standing still. The visor follows your view, the shoulders turn partway and both boots stay planted. Beyond 52° the inside foot opens, then the other steps around. Crouching shortens the lift. Big turns can take another pair of steps. The shoulders follow farther when carrying a prop.
- The legs use the direction you actually travel. On diagonals the hips turn into the step, but a backpedal stays a backpedal. Sidestepping shortens the stride and turns the toes out. The same pose code runs on visible lobby robots, without changing anyone's view, movement or aim. Try `exec cfg/test/p2413turn.cfg` from a fresh offline `surf_pools`; `ragdoll_status` reports look, hip and turn angles and each boot's lift fraction.
- Jumping blends out of the current step with no delay to movement. Duck jumps gather the heels together below the seat instead of folding the legs twice. The knees tuck then extend, the torso banks and the arms circle faster with stronger strafing. Reversing strafe reverses the orbit. When key information is unavailable for a remote player, the pose estimates direction from lateral travel.
- A grounded wreck can spit one or two sparks from exposed elbows or knees after it comes to rest. With `cl_ragdoll_eyes 1` only a broken zig-zag can interrupt the Xs. These effects never wake sleeping bodies.
- A robot falling into map water kicks up a small spray. Submerged parts (including loose ones) drag and sink under a fifth of normal gravity. No change to live swimming or surf physics. The drag requires engine patch 2399.
- Walks and runs keep the hips steady over the ground instead of following the lifted boot. On steep surf ramps the near boot banks into the face and the glove braces flat against it when in reach, even in a crouch. Each contact can throw its own bright sparks. Faster contact makes more sparks (`cl_ragdoll_sparks 0` disables them). These are poses, not a change to surf grip. Stand still to see the robot glance around, scratch a shoulder or brush a boot.
- In `ghost`, the runner keeps opaque legs. In third person the flying camera has its own translucent robot and waving tail. Ordinary noclip gets the same tail but stays fully opaque, including on streamed players. `ghost_alpha` defaults to 0.55; `ghost_body 0` hides the runner. A detached camera is local to its owner; it isn't a second network player. Spectating and race ghosts are separate.
- During a running timer `noclip` requests `ghost` instead. Press it again to return. The runner can still coast or fall while you're away, and the usual ghost rules still apply. Outside a run `noclip` moves your actual body as before.
- A wall hit can break an elbow and a knee. A hard landing can break the others. The robot spills dark oil instead of blood, with metallic impacts, sparking joints, wires, boards and gears. `cl_ragdoll_break 0` keeps limbs attached. `cl_ragdoll_sparks 0` disables the spark bursts and crackle. `cl_ragdoll_impact_volume 0` mutes both impact and spark sounds. Rebuild these assets with `python -B tools/ragman_fx.py`.
- Other players' live bodies disappear for the first two seconds of their wall crash. The local camera blends out over 0.17 s and holds the last safe eye through obstructions. Fresh installs use a 300 u/s minimum speed, 20 Hz physics and pile-up with a five-body limit. Saved settings take priority.
- **Settings > Ragdoll > Effects > Robot spills** (`cl_ragdoll_blood`): `0` off, `1` oil only (default), `2` oil with occasional blue or green coolant. Both on settings keep the Quake player's original blood. **Oil thickness** (`cl_ragdoll_oil_thickness`, default `0.75`) ranges from `0` for a thin spray to `1` for thick pools. This changes the shape, spread, opacity and droplets of new decals, not liquid physics. Type `ragdoll_clear` to remove existing spills.
- `python -B tools/ragman.py --apply` rebuilds the original IQM, key poses and colour maps with Python and Pillow, without reading any retail assets. Omit `--apply` to check the generated files; `python -B tools/test_ragman.py` checks the exported mesh, rig and release list. The single surface uses rigid bone weights. The 11-body `scripts/ragman.doll` shares the existing warm-up, impact, camera and pile limits. There are no separate dropped props for Ragdoll Man. The older Quake CPU figures below are not Ragdoll Man timings.

### Live chase view

Use `cl_surf_camera 1`. The centred defaults are `chase_back 96`, `chase_right 0`, `chase_up 12` and `chase_down 0`. Try `chase_right 24` for a right shoulder view or `-24` for the other side. Height is **up minus down**, in world units. Use `chase_up 0; chase_down 8` for eight units below eye height. The live camera sweeps the whole offset and comes closer at walls. Back distance is limited to 0–256, and lateral and net vertical offsets to ±96. This doesn't move the aim direction, change the crash orbit or enable third person on a server that doesn't allow it.

Quick opposite strafes cancel part of the stride instead of repeatedly snapping the swinging foot from one side to the other. Holding a direction restores the full step. The prop follows the wrist in front of the torso even at steep pitch.

### Two-handed poses and flashes

The robot seats the Scout near its right shoulder, supporting the fore-end with the left palm until a reload. Portal props sit lower, with the rear housing around the right hand. Pistols keep a slight elbow bend. Right-click the USP to fit or remove the silencer. The world model changes under the left hand, or stays on the plain USP if the mounted variant is unavailable. Knife poses follow a smaller pitch arc, with a sideways slash or a straight stab. Ranged poses follow view pitch up to 48°, then ease to a maximum of 58°. At extreme angles the prop no longer points exactly along the sight line. The camera, input and actual shot are unchanged.

Both views use the mounted CS:S muzzle texture. `cl_weapon_muzzleflash 0` turns it off independently of the wall effects. There is no flash for the silenced USP. Compare both camera modes with `exec cfg/test/p2418pose.cfg` on a fresh solo `surf_pools`.

### Flight and carried models

The ghost's tail and arms follow travel (including climbing and diving), not just mouse turns. Stop to see the idle breathing and glances. Noclip shares the motion, not the transparency.

`cl_ragdoll_gear 1` shows equipped props on the walking robot, including other players in view. Use `glock`, `usp`, `scout`, `knife`, `portalgun` or `portalgun2`; `weapon_drop` frees both hands. The left hand can still skim a ramp. Select the default Legacy knife in the workshop for the CS:GO version. Use `weapon_reload` for a cosmetic reload with a pistol or Scout. No key is rebound. See [timing, content and network limits](p2412-presentation.md).

## Optional Quake remaster player

The remaster look requires the Steam copy of Quake with `rerelease/id1/pak0.pak` installed. Choose **Quake** or at the World of Surf console:

```text
quake
```

This saves the selection, mounts the Quake player mesh, skin, animation and fallback weapon sounds, and activates the Box3D backend built into the released Windows and Linux x64 clients. No standalone physics plugin is required. It does not mount the entire remaster `id1` directory or load Quake's gamecode. Use `quake off` to return to the stock player, or `fs_unload quake-player` to stop remounting the add-on as well. You can run `quake` after joining a map: the client attaches Box3D to the running map when the backend is available. `quake_player_status` reports the model, animation, shots and crash effects while in a map.

The live body has blended idle/walk and upper-body weapon actions. First-person viewmodels and their sound path are unchanged. With Quake models on, every player you see is drawn as a Quake avatar in their own Body and Belt colours, whether or not they own Quake. Turn them off and every player is stock. The choice only changes your own screen; there is no server setting. On a lobby with the pose stream you see each player moving and firing, and hear positional weapon sounds. Gunfire follows accepted server shots, not clicks that the server rejects; cosmetic footsteps follow the received movement and prefer mounted CS:S samples, with a quiet Quake landing sample as a fallback. Portal shots keep their existing sound path. Without a usable Quake mount you see Ragdoll Man instead; `quake_player_status` shows the resolved model. In `ghost` mode, when spectating, and in Jargon's preview, the body you left behind is drawn as the selected avatar at `ghost_alpha`. Replay bodies and race ghosts are unchanged.

## Items and the skin

Quake avatars wear the same `hud_player` items as stock bodies: the ice aura, the paper crown (sized to the Quake head) or the Santa hat. That includes your own avatar in a third-person view, the body left behind in `ghost`, and crash bodies (the aura; a crash knocks the hat off, see below). With Quake models on, the `hud_player` card shows your Quake avatar in your Body and Belt colours, idle, wearing your items.

The card's body is anti-aliased like the 3D view: `vid_multisample` only multisamples views that draw the world, so with MSAA on the card is drawn at twice its pixel size and filtered down.

The Quake skin is point-filtered (nearest texels), as in Quake. `r_quake_nearest 0` smooths it like other models; the change applies after `vid_reload` or a map change. This needs the updated client engine.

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
- Physics runs at `r_ragdoll_rate` steps per second (default `20`, from `20` to `200`; saved) with gravity 800, and `physics_box3d_substeps` (default `4`) solver substeps per step. Bodies are drawn between their last two steps, so a lower rate still moves smoothly at any frame rate.
- `physics_box3d_ragdoll_angulardamp` (default `4`) and `physics_box3d_ragdoll_lineardamp` (default `0.4`) set how quickly limbs and the whole body lose speed. `physics_box3d_ragdoll_stiffness` (default `2`, in Hz) and `physics_box3d_ragdoll_springdamp` (default `1`) pull limbs back toward the rest pose. These four apply to ragdolls spawned after the change.
- `physics_box3d_maxlinearspeed` (default `0`, Box3D's own limit of about 16,000 units/s) caps body speed. Set it before loading a map.
- How fast the body leaves the wall comes from your impact, not a setting: up to 72% of 260 units/s along the wall, vertical speed held between -245 and 165, plus 30 to 105 units/s away from the wall for harder hits.

### CPU cost of the Quake model

A body costs physics time only while it moves: one falling crash body takes about 0.15 ms per step (about 1.5% of one core at 100 steps per second), and a settled pile costs nothing. The expensive moment is a new crash landing on a pile, because it wakes every body it touches. In the P2279 rig (one wall, 13 crash scenes, 202 bodies), a crash woke up to 169 bodies for 2-3 seconds at about 2 ms per step, a fifth of one core. Measured on Linux beside another session's rig, so treat these as ratios:

| Setting | Physics time per step, 120-179 bodies awake | Per second |
|---|---|---|
| defaults (100, 4 substeps, 1 thread) | 2.0 ms | 200 ms |
| `r_ragdoll_rate 50` | 1.9 ms | 94 ms |
| `physics_box3d_substeps 2` | 1.3 ms | 130 ms |
| `physics_box3d_threads 4` | 0.94 ms | 94 ms |

- `r_ragdoll_async` (default `1`, saved) runs that physics time on its own worker thread while the main thread draws the frame, so almost none of it lands on the main thread. Bodies are drawn one frame later; nothing else about them changes. In the P2281 rig (72 fps, 16 crashes into one fully pushable pile), the main thread's physics time over the run fell from 7.9 s to 0.13 s. The worst second fell from 294 ms to 42 ms, the one-time build of the map's collision when the first body appears; otherwise it stayed at or below 1.1 ms. `0` steps them on the main thread as before. `2` (worker) and `3` (main thread) print both threads' physics time once a second.
- `cl_quake_pileup_live` (default `16`, saved) limits how many pile scenes stay pushable. At `4`, only the newest four stay pushable. Once an older scene has settled, its body, gun and axe turn static, so a new crash still lands on them but cannot move or wake them. A crash then wakes at most about 65 bodies. `0` sets every scene solid as soon as it settles; `16` keeps the whole pile pushable, as before P2279.
- `r_ragdoll_rate 50` halves the time per second compared with 100. Fast bodies can pass through each other a little more at lower rates.
- `physics_box3d_substeps 2` saves about a third. The joints stretch slightly more.
- `physics_box3d_threads 2` to `8` spreads each step over more cores and changes nothing in how bodies move. At 4 threads the main thread's share dropped by about half with a large pile awake, and by about a fifth for one body. The setting also applies to Box3D props in local games, and idle worker threads sleep. With `r_ragdoll_async 1` this time is already off the main thread.
- Drawing a pile is cheap: 13 bodies in view (9 solid) cost about 0.3 ms of main-thread time per frame (0.2 ms of draw calls, 0.1 ms of game code) and 0.1 ms of GPU time on an RTX 2080 SUPER. Solid bodies are never stepped, captured or updated again until they are cleared.

## Third-person wall crashes

Type `quake` to enable the avatar. In the map or lobby, enable the crash joke:

```text
hud_jokes 1
hud_crash 3
```

Modes `1` (WASTED) and `2` (YOU DIED) also work. You do not have to enable `chase_active` or unmute the joke audio.

Without the joke text: `cl_quake_crash 1` (the default, Settings > Controls > Crash ragdoll) ragdolls a wall crash and cuts to the crash camera even with the joke screens off, with no WASTED / YOU DIED, grey screen or sting. With the joke screens on, the text plays as before. `cl_quake_crash 0` crashes only with the joke screens.

Any key or mouse button (not a held key's repeat, not mouse motion) leaves the crash camera at once and puts you back on your player; the body stays, and joins the pile when pile-up is on. The first 0.4 seconds are kept, so a strafe key held into the wall does not skip it. `hud_crash_skip 0` turns this off. It also ends a text-only crash screen.

The Quake avatar crashes at its ducked size (0.85 of standing); Ragdoll Man keeps its full scale. An older engine without scaled ragdolls still skips the doll for ducked hits. A qualifying wall hit cuts from first person to a lower camera that follows the local Box3D ragdoll. Fail teleports can move the real player without pulling an active camera off the body. With **Hold camera** on, the view stays on the body until you dismiss it. `firstperson` returns to **Auto** (`cl_surf_camera 0`): first person during play, with the next crash still able to switch views. To skip crash views entirely, choose **Settings > Ragdoll > Crashes > Camera > Always first** (`cl_surf_camera 2`). If an older client saved `2`, choose **Auto** once to restore crash views. With matching client and lobby gamecode, `sv_cheats` can stay off.

If it stays in first person, use `quake_player_status` in the map. Check `ready 1`, `chase 1` (permission, not `chase_active`), `Box3D plugin 1`, and `ragdoll enabled 1`. `hud_joke_debug 2` logs whether a wall hit was detected and whether the camera entered or retired. `joke_test wasted` previews the overlay only; it does not simulate a collision.

The first wall crash on a map no longer hitches: as soon as the avatar is ready on a map, the client precaches the crash sounds, builds a throwaway doll far below the map (Box3D builds the map's collision then, about 40 ms once a map, instead of at the crash), and draws the crash body, gun, axe, crown, Santa hat, blood and the joke text once into a small hidden target, so their skins, shader programs and glyphs exist before the first crash. `cl_quake_warm 0` skips this (for comparisons).

The ragdoll takes over from the last rendered pose. Its chest rebounds while the limbs keep some slide along the wall. The gun and axe separate and tumble as independent physics bodies with collision boxes fitted in the mesh's bone space. Like the ragdoll, they pass through map trigger volumes but still collide with solid geometry. The body and both props interpolate between Box3D ticks. The camera eases to about 145 units back in open space; move the mouse to orbit the ragdoll. Position and aim are smoothed, and the camera can pull closer to stay out of walls. The joke text uses linear filtering independently of the rest of the HUD.

No CS:GO mount is needed. If Steam CS:S is installed, the add-on mounts the shared `hl2` media packs that ship **with CS:S**. Blood textures preload when the Quake avatar activates. Wall hits can place several varied, speed-scaled splats (`vbsp_decals 1`). They use the same cached, surface-clipped decal path as paint, with a single clamped texture pass that modulates the already-lit wall. The CS:S body and flesh impacts play at the hit, with a crack on harder hits and a separate thud when the ragdoll falls onto the floor. Set `cl_quake_impact_volume` from `0` (off) to `1` (default `0.8`). Missing media simply skips the corresponding effect.

Other players' crashes: with Quake models on you see any player crash into a wall, Quake or not. Your client finds those crashes itself in their movement (the body's drawn speed drops into a near-vertical face it hit, found as for your own crashes, with your own `hud_crash_speed` and `hud_crash_loss`), because the live lobbies' engine reports none. The test runs only on bodies in view, on surf maps.

On an updated Source-movement lobby, Quake-enabled viewers in the server's potentially visible set (PVS) receive a one-shot event when another player hits a wall hard enough: any player since P2285, not only players with Quake on themselves. When both the event and your own detection see the same crash, one ragdoll is made (a player gets at most one new scene per 1.5 seconds). The lobby sends those crashes only to viewers that ask for them (userinfo `_qall 1`, set by P2285 client code), so a lobby whose client code is older than its server code sends nothing new. Each viewer creates the ragdoll, weapon drops, blood and positional impact sound locally using their own mounted assets and effect settings. The viewer's camera and HUD do not cut away. Only the impact seed is networked, so poses can differ slightly between clients. Use `cl_quake_remote_crashes 0` to opt out of receiving peer crashes without changing your avatar or own crash camera. Older clients and servers keep their previous behavior.

While your crash camera is active, local live-player footsteps, jumps, landings and water sounds are muted, along with the usual local teleport cues. The ragdoll impact and other players' sounds still play.

Set `cl_quake_pileup 1` to keep settled local and remote ragdolls, dropped weapons and blood until the map changes, you clear them, or the oldest effects are replaced. The client caps the pile at 16 crash scenes and 192 blood decals. `cl_quake_ragdoll_max` (1 to 16, default 5) caps how many crash bodies exist at once, counting the pile, your crash body and other players' moving ones: past it the oldest kept body goes first, then the oldest moving one. For example `cl_quake_ragdoll_max 5` keeps at most five.

A crash knocks the hat off (the Santa hat or the paper crown; `r_xmas_hatfall 0` keeps it on). It pops up off the wall and lands near the body, and it stays exactly as long as the body: with pile-up it is kept with the body and goes when the body is cleared or replaced; without pile-up it goes when the body does. The hat is worn again once the crash is over. A stock body's crash (seen with Quake models off) drops its hat for 12 seconds as before.

`cl_ragdoll_fail 1` (default `0`, saved; alias `cl_quake_failragdoll`) follows the falling body for 3.4 seconds after a stage fail or a failed return to the start. `2` also includes other large teleports. The timer and live player continue at the destination. Loading a save leaves no body. Forced first person leaves a body without moving the view; remote crashes never take your camera. A crash body joins the pile however its crash view ends: the joke finishing, a reset or save load, `ghost`, or another camera. A player's earlier body also joins when they crash again. Quiet piles sleep with their collision shapes intact, including bodies that keep nudging each other in a stack, and a new ragdoll or dropped weapon can wake them on contact. A sleeping pile costs no physics time. Older scenes beyond the newest `cl_quake_pileup_live` (default 16) turn solid once settled (see CPU cost above). At most four already-moving scenes are kept when a new scene joins the pile. Debris still moving after 5 seconds, or falling more than 1536 units below where it was kept, is discarded. The meshes are linked at their actual locations for PVS culling; the blood uses the world's clipped decal PVS. With pileup off, corpses expire with the crash and blood lasts 12 seconds. Switching it on keeps any splats that are still present, as well as new ones. Use `quake_clear` or set `cl_quake_clear 1` for a one-shot cleanup. Turning pileup off also clears accumulated effects.

Ordinary landings, ramp boards, and console previews do not spawn a doll. A local wall crash needs substantial speed loss into a nearly vertical face that the move hit, anywhere on the body (P2481): a ledge at the feet, a beam at head height, the corner of a pillar or a wall struck at an angle all count. Floors, steps the player walks up, ramp faces and the seams between ramp brushes do not. The player can still have speed left along the wall. A fast redirect along or up a ramp is not a crash. This is local presentation: the player hull, damage, movement and run timer still behave normally. Without Box3D, the usual joke still plays without the doll or camera cut. Use `cl_quake_ragdoll 0`, `cl_quake_blood 0`, or `cl_quake_sfx 0` to disable the doll/camera, blood, or avatar footstep and weapon sounds respectively.

Test switches: `r_xmas_hattest 1` puts a Santa hat on everyone, `inv_kittest "1 1 5"` gives everyone the aura and crown colour 5 (the lobby's `*kit` otherwise), and `joke_test skip` acts as a key press for the crash skip.
