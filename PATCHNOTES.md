# World of Surf patch notes

<!--
  What each update changes, written for players. The release turns this file into
  patchnotes.json beside update.json (src/release/releaselib.ps1 ConvertFrom-PatchNotes);
  the download page lists it down its right-hand side and the game shows it on F2's
  Patch notes page.

  Every patch a player can see or feel gets an entry under "## next" in the commit
  that lands it. The release names "next" (release.ps1 refuses one without it), and
  the release record commit adds "## <version> <yyyy-mm-dd>" under the patches that
  shipped. The newest 12 releases are published.

  Lines the release reads, starting at column 0, and nothing else:
    "## next" or "## <version> <yyyy-mm-dd>"   newest release first
    "### P<number> <title>"                    highest patch first, title up to 80 characters
    "- <point>"                                one line each, up to 250 characters
  Printable ASCII only and no caret (the game reads it as a colour code). Say what
  changed for the player; no file names, hashes or anti-cheat details.
-->

## next

### P3088 Your exact aim counts
- Surf moves by exactly where you look. Before, your view was rounded a tiny bit on its way to the server, so every tick in the air came out slightly off.

### P3087 Surf moves like Momentum Mod
- Surf now matches Momentum Mod almost exactly. Against 618 recorded Momentum runs on 117 maps, 99.6% of all moving ticks are the same; before, it was 17%.
- Ramp edges and props are hit where Momentum hits them, and you no longer get caught by the lip of a flat ledge you are about to clear.
- Your times and the boards stay. Bhop, ahop, Trick maps, Battle Surf and everything else move as before.
- A Surf run you paused before this update cannot be continued. To join Surf lobbies you need this version; the game updates itself.

## 0.2.28 2027-01-02

### P3086 See your ball in Battle Surf wherever you look
- Looking up or down, the ball you tossed was off your screen, so you could not time the hit. It now flies where you see it when you look straight ahead. The timing is the same.

### P3085 Noclip speed on a high ping
- Scrolling your noclip speed on a high ping could make you stutter for seconds afterwards. It stays smooth now.

### P3084 Resets land right the first time
- Setting your start position and resetting straight after no longer shows you the old spot first.
- Resets into a start that sends you on by itself (surf_ace's bonus) no longer snap.

### P3083 Bhop blocks send you back without a jolt
- Blocks that send you back when you stand on them too long or land on them twice (bhop_3d, kz_bhop_avantura, bhop_orgrimmar and many more) now do so at once on your screen. On a high ping you used to stand there and then snap back.

### P3082 Boosters no longer stutter on a high ping
- Boosters that switch themselves off for a moment after you touch them (surf_interference, surf_dune, surf_ab, surf_anubis and some 60 more maps) now launch you at once on any ping, without a small jump back.
- Two players on the same booster no longer take it from each other. Everybody has their own.

### P3081 A load lost in a connection dropout repairs itself
- When your connection dropped out for a moment, a load, a next or previous save, a reset or letting go of a save could get lost: you hung, or snapped back, until you pressed again. The game now notices and sends it again by itself.
- A save held in place because letting go got lost lets go on its own, and a lost step no longer leaves you one save off.
- A save pressed during a dropout can still be lost. The game tells you, as before.

## 0.2.27 2027-01-01

### P3080 Quick saves are instant at high ping
- At high ping, a second save pressed right after the first was made up to a full ping late, further along your path, and a load after it waited too. Each save now keeps the place where you pressed it.
- The same goes for a save while you still hold the load key, a save right after !r, and !r pressed twice.

### P3079 A new standard HUD layout
- The HUD starts in a new layout: speed lower on the screen, a thinner strafe bar, keys and mouse at the bottom right, players and spectators near the top right, the run comparison on the left.
- The split list and the key hints start off, and the run comparison starts on. All three are in the HUD editor (hud_edit).
- On small screens the players list stays clear of the map info, and the spectators clear of both.
- A part of your HUD that is still on the old standard moves once; what you placed or set yourself stays.
- The game cannot tell if you chose an old standard value on purpose. If the split list or key hints go off, or the comparison comes on, and you want it back, switch it in the HUD editor: type hud_edit in the console.

### P3078 Eleven maps that would not open load again
- bhop_corrida, bhop_corrida2, bhop_halloween16, bkz_junglebhop, kz_cg_venice, kz_cnd_flasherhop, smk_trainstation, speedrun_artakey, speedrun_backrooms, speedrun_trasher2 and uss_tubiega_bhop open again, on your PC and in the lobbies.
- Asking for one of them could take a public lobby offline. It no longer does.

### P3077 Finer sliders in the key bindings list
- In the new key bindings list the sensitivity slider goes from 0 to 1 and the turn speed slider from 20 to 420, so a small move is a small change. Click the number to type a value outside that.

### P3076 A simpler HUD editor
- The HUD editor has 14 rows instead of 21, and most of them only a few settings. Only what is switched on has an outline.
- Right-click a part of the HUD, or its name in the list, to put it back how it shipped: its place, its size and its settings.
- Demo lines is one row for every run's line: how much of them you see, the run labels and the ghost. Its box hides or shows them all.
- The timer, the chat, the run graph and the Surf Adviser are switches in Display Info now.
- What you had set stays as it was. Settings without a row still work from the console, and reset all puts them back too.

### P3075 Try skimming the edge of a platform without losing speed
- For a local Surf test, enter pm_mover_trial 1 in the console before starting the map. On a low pass over a flat edge, you can carry your speed past it instead of slowing down as if you had landed.
- Trial runs don't count. Enter pm_mover_trial 0 and start the map again to go back. Normal Surf and ranked times are unchanged.

### P3074 Loading a save right after a fail is smooth at high ping
- At high ping, loading a save right after falling (or loading twice quickly) turned your view back a moment later. Your view now stays where you turn it.

### P3073 surf_interference: portals without edges
- The portals on surf_interference no longer have a dark square or a rectangle around them, and you can see the course through the second one as you come near.
- Its lamps are orange instead of white and their glow is no longer cut off, its crystals glow, and the disk at the end is calmer.
- Maps with HDR light: walls and floors with surface relief are now as bright as the flat ones beside them. They were often a little too dark, with a visible step between the two.
- OpenGL: glass, water and other see-through surfaces that take the map's light now follow the automatic brightness and your map brightness setting.

### P3072 Key bindings: one clear list
- Press K, or open Settings, Key bindings: every action is a line with a primary key and two alternates, in one list with headings. Click a key to change it, right-click to clear it.
- Scroll up from the top of the list for sensitivity and turn speed. Drag a slider, or click its number and type the value you want.
- A key that already does something else asks before it moves. With K nothing changes until you press Apply; Cancel or Esc leaves your keys as they were. In Settings each change counts at once.
- The drawn keyboard is still there, behind the Keyboard button of the K menu. Turn speed on the ground is in Settings, General. Controller buttons stay under Settings, Controller.

### P3071 surf_bossfight: the bed, the trains and the sky doors work
- Step into the bed and the map's intro plays: through all its rooms, then onto the real start. Before, you walked across the bed and nothing happened, on joining and after every !r.
- Press use in the bedroom to switch the intro off, and again to switch it back on. Your choice stays until you rejoin or the map changes.
- Both big trains race round their loops in turn, and the two sky doors at the end swing open as you come and close behind you.
- On surf_apollonian, surf_vegetables and some other maps a few doors you can pass through move now as well. Nothing you can stand on or bump into has changed.

### P3070 A mouse pointer you can see, at any resolution
- The mouse pointer in the menus was a tiny, nearly black arrow, and at 4K almost impossible to find. It is now a bright arrow with a dark edge and a soft shadow, almost twice as large at 1080p.
- It grows with your resolution and stays sharp: twice as large at 4K as at 1080p. For a bigger or smaller one type cl_cursor_scale 1.5 or cl_cursor_scale 0.8 in the console; it is remembered.

### P3069 Separate TAS times for each stage
- Upload a single stage to the WOS TAS board and compare it with other runs of that stage. Stage 1 has its own times, separate from the full map.

## 0.2.26 2027-01-01

### P3068 Surf Analyser: see where a run went wrong, on the ramp itself
- After a try a small "Surf Analyser H" tag shows at the right. Press H: a camera shows the ramp with your line in white, a good run in blue and the space between them shaded, and both of you ride it in slow motion.
- The run is split into parts: Start, Air, Ramp 1, Air, Ramp 2 and so on. Each says in plain words what went wrong and what to try, and "Fix this first" marks the one that cost you most. Click a part or use the arrow keys.
- Tick Line on a few good runs in the leaderboard to compare with them. "Compare with" at the top right, or Up and Down, switches between all of them, one run by name and your PB, and stays for your next tries.
- It is on by default. Turn it off or move the tag in the HUD editor, or set hud_breakdown 0.

### P3067 Surf Adviser: one tip after each ramp, for the hardest maps
- New and off by default: tick Line on good runs of the same route, choose Compare on one and turn on Surf Adviser in the Comparison HUD settings. After each ramp you get one tip on what cost you most.
- It looks at your entry speed, air gain, boarding, ride, exit angle and ducking, and says how high or low you will reach the next ramp. With four or more runs it goes by what they have in common.
- It is made for hard bonuses where all good runs look alike, such as surf_medley_fix bonus 4. On easier maps a tip may only be another player's way of riding the ramp.

### P3066 Runs continued from a save keep their replay
- Load a save after a map change, a restart or another run and finish: your time now has its replay on the website and is checked like any other. Before, the time counted but often had nothing to watch.

## 0.2.25 2026-12-31

### P3065 Letting go of duck never puts you into a ramp
- Let go of duck close above some ramps and ground, on surf_kitsune2 for example, and you could end up inside and stop dead until you ducked again. Now you stay ducked until there is room, as everywhere else.
- A TAS project from an older version opens as a copy with -new2 at the end of its name. The old project stays as it is.

### P3064 You no longer hang on a wall
- Far out in a map you could hang on a wall or at the side of a door, and no key got you away. Now you come loose by yourself. Nothing changes for anybody who is not stuck.

### P3063 The ground in front of a map's door is solid
- On bhop_canals you no longer sink into the ground and get stuck when you turn back through a canal door, and on ahop_medieval you no longer end up inside a pillar. Nothing changes at doors with nothing solid right in front of them.

## 0.2.24 2026-12-31

### P3058 Maps from other games show the right textures and shadows
- Maps that were converted from another game, such as df_dfwc2021-2, df_kool_frost, df_skate12 and df_xsc2026-round5, are no longer a jumble of wrong textures, lights and shadows. Their curved walls and ramps look curved too.
- All other maps look as before, and how you move does not change.

### P3057 The website's 3D replays are drawn by our own viewer
- Maps in the website's replay viewer look much closer to the game: right skies, no black shapes, and light and textures in the right places. It also draws maps the old one could not, such as bhop_4tele and df_kool_frost.
- It loads faster and runs smoother. Playback, cameras, racing the record and maps from your own disk work as before.
- Flames, glows, particles, ropes and grass are not drawn yet, and doors and fans stand still. A few dark maps, such as surf_demise, are darker than in the game.

### P3056 AG and CS 1.6: crouching, ladders and tiredness by new code
- In the AG and Counter-Strike 1.6 styles, crouching, ladders, climbing out of water and getting tired from jumping are new code of our own. They are meant to feel exactly as before.
- A TAS project in one of these styles can end a little differently where it touches a wall by a hair. Play it through once before you build on it.

### P3055 Every map's own particle effects
- Fires, smoke, sparks, snow and glows that a map brings with it are now made by the game itself when it loads the map. Before, only about 125 maps that we had prepared showed them.
- surf_hallow, surf_ambiguous, surf_boreas_css and surf_monolith_css are among the maps that show them for the first time. The prepared maps look as before.
- surf_boreas starts with its snow already in the air.

## 0.2.23 2026-12-30

### P3054 The old movement is gone
- The player movement from before 0.2.22 is no longer in the game, so sv_newmovement 0 does nothing any more. Nothing else about how you move changes.
- Your times and recordings from before stay, and you can still watch them. Only checking such a run again needs an older version, and the game says so.

### P3051 The weapon sways a little differently while you walk
- The sway of the weapon in your hands while you walk is new. The setting for its strength works as before.

### P3050 Rain, snow, explosions, fish and glow by new code
- Rain, snow, explosions, fish, electric arcs and the glow of bright things are drawn by new code of our own. They look alike, not exactly the same: single drops, sparks and fish take other ways.
- Fish now use the whole pond and keep more distance from each other. Before, they stayed near the middle.

### P3048 Explosions on maps are back
- Explosions that a map sets off can be seen and heard again. They had been missing since 0.1.91.

## 0.2.22 2026-12-30

### P3045 The new movement in ahop, Trick Surf, HL2 and every other mode
- In ahop a jump now drops the keys you hold until you press them again, as in Momentum.
- New ahop times start on a fresh leaderboard. Online, the old times have a list of their own. On your PC they stand below the new ones, marked "old ahop" and without a place.
- Ahop has Momentum's slow walk now: 150 u/s instead of 190 while you hold its key. No key is set for it, pick one in Settings, Keys, Movement, "Slow walk (ahop)".
- The Trick maps, HL2, climb, kz, rocket jumping, conc, defrag, Battle and Bomb have the new movement too. How they play stays as it was.
- Only ahop starts new boards. Everywhere else old and new times share one leaderboard, and your times stay.
- The door from stage 7 to 8 of surf_kitsune no longer catches you when you come through it high. You keep your speed, as in Momentum.
- Runs made with the game as it was before early December 2026 can still be watched and keep their place. Only checking such a run again needs an older build now, and says so.

### P3044 Water and glass written anew
- The code that draws water, glass, glowing signs and reflections on Source maps was written anew. Walls, ground, signs and props look the same as before.
- Moving ripples on some water have slightly different shapes, and shallow water is a little denser. Blurred glass blurs a little differently.

### P3043 Share a TAS project from your own game
- Sharing or opening a shared TAS project works again when you host the game yourself. Before, it always told you to host this game locally first, even though you did.
- The TAS optimizer's preview draws more lines when you host and turn tas_viz_rate above 4.

### P3042 A new player movement
- The player movement is our own code now, written anew and measured step by step against Momentum Mod. It is on from this version, in the lobbies and in your own games.
- You need this update to join the lobbies. An older game goes back to its title screen instead. If updates are on, it updates itself there or when you restart it.
- A paused run from before this update cannot go on, because one run cannot have both movements. Your finished times all stay.
- In bhop the speed limit is 100000 now instead of 3500, as in Momentum. Maps with a limit of their own keep it.
- Saved positions from before open with position and speed only, as practice. TAS projects from before open as a new project, and the old one stays as it was.
- To play your own games with the old movement, type sv_newmovement 0 in the console and start the map again. The game remembers it, 1 goes back.

### P3040 Lamps light props more exactly
- Spotlights no longer light props outside their beam. Nearly everything looks the same, but a few props in dark corners are a little darker, like a crate on bhop_canals.
- A few lamps with broken settings lit props almost pure white. They don't any more.
- OpenGL: some thin edges and corners of props that were black are lit now, as on Vulkan.

## 0.2.21 2026-12-29

### P3038 Settings: pages, and grey for what your PC can't do
- General and Graphics are split into pages, so there is far less to scroll through. Every setting is still there, and Search looks through all of them.
- What your PC can't use is now grey, can't be clicked and says what it needs. That goes for DLSS, DLSS 5 NR, frame generation, FSR 3.1 and FSR 4, HDR, Reflex and more, in Settings and in the Graphics panel (X).
- FSR 4 is always in the list, so you can see what it needs. Before, it was simply missing on most PCs.
- FPS limit, VSync and Shader warm-up moved from General to Graphics. Volume and Surf sounds are in Audio.
- Smooth Motion is now called Frame generation. It is the same NVIDIA feature.

## 0.2.20 2026-12-29

### P3039 Christmas is over
- The snow, decorations, bells and fog are off for everyone now, instead of on 9 January. They come back by themselves next December.
- Want to keep them? Turn Christmas on in Settings, General. Santa hats stay yours.

### P3037 No more sun shadows inside surf_anubis
- The statues on surf_anubis threw long, sharp shadows on the floor and walls, from a sun that cannot get into the map. They are gone, on OpenGL and Vulkan.

### P3035 No hitch when a swarm comes into view
- Jumping to a spot full of moving things, like the flying skulls on surf_centipedes, could cost one long frame of 7 to 13 ms. Their light is now worked out over a few frames, and that frame takes about 4 ms.

## 0.2.19 2026-12-29

### P3032 Glass no longer flickers
- Thick glass, like the floor at the start of surf_calzone, bent the picture behind it twice. It flickered whenever you turned and was far too green. Now it is bent once, and it runs a little faster.

### P3030 Fewer stops on maps with a lot going on at once
- surf_funhouse_v1 switches hundreds of things in the same moment, every few seconds, and the frame that did it took about 14 ms. It takes about 9 ms now.

### P3029 A little less work for the processor
- Text, settings, surf marks, grass and hills take less processor time in every frame. Where your processor is the limit, that is 6 to 12% more fps on the maps tried. Where your graphics card is the limit you will not notice.

### P3028 Vulkan: the frame time graph shows what you see
- The graph and its 1% lows were measured while the HUD was drawn, not when the frame was shown, so with an FPS cap they looked worse than they were.

### P3027 Vulkan: even frames with Reflex on
- With NVIDIA Reflex on and an FPS cap that your PC can hold, frames are now shown at even times. In tests at 340 fps the slowest 1% went from 3.5 to 4.1 ms down to 3.1 to 3.4 ms.
- The price is input lag: about 0.5 to 1 ms more while you are at the cap. Below the cap Reflex works as before.
- To have it as it was, type vk_reflex_pace 0 in the console.
- We measured this on one PC without a real monitor, so tell us how it feels on yours.

### P3025 New setting: Half-rate shading
- For a graphics card that struggles: Settings, Graphics, Half-rate shading draws walls, props and water with a quarter of the work. It is off unless you turn it on, and it needs Vulkan.
- Textures get a little softer. Edges, fences, text and menus stay sharp.
- On an RTX 2080 SUPER surf_demise gains about 65% more fps, surf_olivia and bhop_canals about 20%. Maps full of leaves, like surf_garden, gain only about 4%.

### P3024 Vulkan: no stop at portal doors
- On a first visit to a map with portal doors, like surf_kitsune, the game could stop for a moment when a wall first showed through one. Those are ready before you start now.

### P3023 Vulkan: waterfalls without small hitches
- Waterfalls and glass in one colour took far more graphics memory than they needed, and getting it could cost a frame. You could notice it on surf_anomaly.

### P3022 Vulkan: maps with a 3D sky run faster
- The far scenery of a map's 3D sky is only drawn where walls leave it visible. surf_garden gains up to 40% more fps and ahop_coast about 25%. It looks the same.

### P3021 Vulkan: no stop when fog comes up
- On a first visit to a map that turns its fog on along the way, like surf_ambiguous, the game could stop several times in a row for a tenth of a second. It keeps running now, and the fog is there a moment later.

### P3018 Vulkan: less graphics memory
- Bloom, sharpening and the other full-screen effects share one depth buffer now, and so do the window's own pictures, where each had its own.

### P3017 Vulkan: a stopped graphics card says why
- When the graphics driver gives up, the log now names what the card was drawing at that moment. Please send it with a report.

### P3016 Vulkan: AMD Anti-Lag
- The Reflex row in Settings, Graphics works on Radeon cards whose driver has Anti-Lag 2. Your mouse is read later, so the game answers sooner.
- We have no Radeon to try this on. If something feels wrong, turn the row off again and tell us.

### P3015 Vulkan: no stop at the first decal in the sun
- On your first visit to a map, a sign, crack or stain on a sunlit wall could stop the game for a moment when it came into sight. Most are ready before you start now, and the rest show up a moment later without a stop.

### P3014 Vulkan: FSR 3.1 and DLSS know how players move
- Players, doors, trains and thrown things keep clean edges while they move. Until now both upscalers were only told how you move, so everything else smeared.
- FSR 3.1 no longer crashes in a game you built yourself with a new compiler.
- We tried this with FSR 3.1, but not with DLSS yet. If something smears or flickers with DLSS, vk_object_motion 0 in the console brings the old way back.

### P3013 Vulkan: textures reach the graphics card in groups
- While a map loads, and when something new comes into sight, the game talks to the graphics driver far less often.

### P3012 HDR monitors
- Vulkan can use an HDR monitor: lamps, the sun and glow shine brighter than white, and the rest looks as it always did. Turn it on in Settings, Graphics, HDR monitor. HDR must be on in your desktop too.
- HDR white level and HDR peak fit it to your monitor. Screenshots and recorded videos stay normal pictures.
- We could not try this on a real HDR monitor yet. If the picture looks wrong, turn it off again and tell us which monitor you have.

### P3011 Vulkan on AMD cards: shaders are kept
- On Linux with a Radeon, the game made most of its shaders again at every start although they were saved. It finds them now, so starts and first visits to a map stutter less.
- We have no Radeon to try this on, so please tell us if it stutters more than before.

## 0.2.18 2026-12-28

### P3005 DLSS 5 Neural Rendering: three models to choose from
- Settings has DLSS 5 NR model, with A, B and C, while Neural Rendering runs. They look different from map to map, so try them. Until now it was always A.
- You need to run the DLSS setup script once more for B and C. The setting tells you if that is still to do.
- vk_dlss_nr_network in the console picks NVIDIA's network: 0 their default, 1 their first one, 2 the light one. Compare your fps too.

### P3004 DLSS 5 Neural Rendering shows what it does
- Pick Full. Subtle is only a third of the effect and hard to see. The settings now say how much Neural Rendering changes your picture, in percent.
- vk_dlss_nr_split 0.5 in the console shows the picture without it on the left and with it on the right.
- When it can't run, the setting says why in plain words, for example that the driver is too old or a file is damaged.
- The Windows version starts on Vulkan by itself when you have the Neural Rendering files and never picked a renderer.

### P3002 Vulkan: one shadow, not two
- With shadow maps on, your player had the round blob under the real shadow each time you started the game. Only the real shadow is there now.

### P3001 A friendlier console window
- The bars along the side and the bottom are gone. Grab any edge or corner to change its size, drag it by its title, and double-click the title to fill the screen or go back.
- The line you type in is a box of its own, and the suggestions open right under it instead of far below at the window's edge.
- The console stays where you put it, also after a restart of the game, and always fits the game's window when you start.
- Opening the console again only empties the line you were typing. Everything it printed stays there.

### P3000 New items come together
- When you have more than one new item, they show up on one card with one "Accept all" button. In a lobby you can click an item on the card to use it right away.

### P2999 Vulkan: no freeze at the first knockout
- With shadow maps on, the game stopped for up to 0.8 s at the first knockout of a Battle Surf match, when its replay came up. It keeps running now.
- The same kind of stop is gone where water first comes into view, on maps like surf_courtyard. Its mirror picture may take a moment to be complete.

### P2998 Keys and locks on surf_ambiguous
- They stand upright and solid with their black outline, as in Counter-Strike: Source. Some of them were see-through, tilted or missing.

### P2997 Your ghost flies at your own speed
- Shift and the mouse wheel change the speed in ghost mode too, as in noclip.
- The speed and energy in the middle of the screen now show your ghost while you fly it.

## 0.2.17 2026-12-28

### P2995 Vulkan: no needless rebuild of the display
- The game could rebuild its whole display setup although it was only a moment too early for the next picture. That could cause a hitch, mostly after the start or a change of resolution.

### P2994 Vulkan: driver errors are in the log
- When the graphics driver reports an error, the log now says which one and where. Until now a picture stayed black or the game crashed later, and nothing told why. Please send the log with a report.

### P2993 Vulkan: VSync no longer tears
- With VSync on, a frame that came late was shown at once and tore the picture. It now waits for the screen, as on OpenGL. vid_vsync -1 brings the old way back.

### P2981 No false report when a portal opens under you
- With the portal gun, a portal that opened or moved just as you went through could be reported as a movement error. Your movement was right, so it is no longer reported.

### P2980 Restarting right after you delete all your saves
- If one of them was your start and you restarted at once, your view went to the old spot and then moved. It now waits for the lobby.

### P2979 Battle Surf: no more hop when you are hit
- If you were jumping when a ball hit you, your view kept hopping for a moment, longer on a high ping. It now stays on the floor, as the lobby has it.

### P2977 Loading a save while a run is being resumed
- Pressing load while a paused run was being put back moved you to the save and back again. The load now waits for the lobby's answer.

### P2976 Crashes can be reported
- When the game crashes, the next start offers to send a report, on Windows and Linux. It holds the version, the map, the console's last lines and where in the program it crashed. Nothing is sent unless you say yes.
- On Linux the window no longer stays frozen for a while after some crashes.

### P2975 surf_ab and 53 more maps: teleports that give you a name
- Some teleports work only for a player with a certain name, and change it as you pass. The game left those to the lobby, so on a high ping you flew on and were pulled back. They are now instant.

### P2974 Fewer false movement reports
- A respawn, !m or the start of a tournament round is no longer reported as a movement error.

### P2973 Smoother saves at a low frame rate
- Below about 60 frames a second, letting go of a loaded save could start you a tick ahead of or behind the lobby, which looked like a small jerk. It no longer does.

### P2972 No more snap in some doorways
- A doorway you run or fall through fast, such as the ones on surf_kitsune, no longer seems to stop you for a moment before it lets you through.

### P2971 No more snap after !r in a busy lobby
- In a full lobby the message that puts you back at the start could arrive without your own position in it. You were shown at the old spot for a moment. Your position is now always in it.

### P2970 Your movement matches the lobby exactly
- Your game now gets your exact speed from the lobby. After a correction it could stay a hair off, and now and then a teleport or a boost then went off a moment early or late.
- In our tests every position was the same on both sides at 5, 150 and 300 ms, also with lost packets. Before, 5 to 6 out of 10 were.

## 0.2.16 2026-12-28

### P2960 Vulkan: corrections before the release
- If your graphics card and your PC both run out of memory while a map loads, a texture stays missing and the game goes on.
- surf_citypop: a surface whose reflection picture is of the wrong kind is drawn without one. Some graphics cards could show anything there.

### P2959 Vulkan: the faster 3D view on every map, and a switch for it
- Maps with HDR light, such as surf_garden and surf_mesa, are drawn in 10-bit colour too now. At 4K on our test PC that makes frames up to 22% shorter.
- Bright edges glow a little less there. Colour depth in Settings, Graphics puts 16-bit back.

### P2953 No more hitch the first time you see some props
- On maps with more than 255 models, such as surf_olivia and surf_monolith, some props worked out their lighting in the middle of a run. That now happens while the map loads.
- On our test PC the first look at such a spot on surf_olivia went from 14 to about 8 ms on Vulkan, and from about 29 to 16 ms on OpenGL.
- It works in local games now. The lobbies get it with a later server update.

### P2952 Big maps load faster from the second visit on
- The lighting of big maps is unpacked once and then kept on your disk. Together with the faster unpacking, bhop_canals loads again in 2.8 seconds instead of about 4.2, and surf_affliction in 3.4 instead of 3.9.
- The copies are in the lightcache folder and take 1000 MB at most. hl2_lightcache changes that, and 0 keeps none.

### P2951 Vulkan: less work for the processor
- Drawing takes the processor 5 to 10% less work: things that are drawn the same way go together, and the driver is not told twice what it already knows. Frames in heavy views are up to 11% shorter. OpenGL gains up to 2%.

### P2950 The title menu no longer runs at full speed
- It is limited to 120 frames a second, which saves power and heat. fps_max_menu changes it, and 0 uses the same limit as in a map.

### P2949 Vulkan: no work for an empty shadow map
- On maps with sun shadows the graphics card cleared a big shadow map every frame, even with nothing in it. It no longer does.

### P2948 Vulkan: faster glass and water next to vines and light beams
- Each layer of water or bending glass copied the whole screen when a see-through model was near it. Now it copies only the part it covers.

### P2947 Vulkan: faster sun shadows
- The soft edges of sun shadows cost the graphics card less, on bhop_canals up to a third of the 3D view. The picture is the same.

### P2946 Vulkan: faster 3D view on maps without HDR light
- The view is drawn in 10-bit colour there, half the graphics memory for the same picture. surf_whiteout runs about 10% faster.

### P2945 Vulkan: shorter first loads
- The first time you load a map, it no longer waits up to 4 seconds for shaders. bhop_canals loads in about 4.2 seconds instead of 8.1, surf_affliction in about 4.4 instead of 8 to 9. A few objects can appear half a second late that first time.
- vk_source_world_warm_wait sets how many seconds a first load waits for shaders.

### P2944 Maps are unpacked faster
- Unpacking a compressed map takes about a quarter less time, also on the first visit. Most maps are compressed.

### P2943 The scripts are ready sooner
- Loading a map takes 35 ms less from the second map on.

### P2942 Waterfalls no longer slow the game down
- Curved water and glass, such as surf_rookie's waterfall, copied the whole screen again for each of its parts. surf_rookie is about 40% faster when you look at it.

### P2941 Eyes and mouths are moved by the graphics card
- The game is faster when other players or characters are close to you: up to 16% on Vulkan and 34% on OpenGL.

### P2940 Vulkan: live sun shadows cost less
- On maps with live sun shadows, such as bhop_canals, the game works out much less for every shadow. The shadows look the same.

### P2938 OpenGL: no freezes on the first visit to a map with a slow processor
- The first time you load a map, OpenGL may now take up to 10 seconds to prepare its graphics effects instead of 4. The rest used to be built while you were already playing.
- With two processor cores, the first run on bhop_canals froze for up to 90 ms before. Now no frame took longer than 7 ms.
- Only that first load gets longer, by about 6 seconds in that test. Vulkan does not change.

### P2937 Your own body costs less with shadows on
- While it casts a shadow, your body is moved 100 times a second instead of every frame. bhop_canals is about 20% faster, other maps 3 to 8%.
- cl_body_shadowrate 0 moves it every frame, as before.

### P2936 The game's scripts run as machine code
- The menus in play, the HUD and your prediction take less of every frame: 5 to 22% less time on Vulkan. Your movement is exactly the same.
- pr_csqc_jit 0 turns it off, at once.

### P2933 Linux: very old Intel graphics use OpenGL
- Intel graphics from 2012 to 2014 (HD 2500 to HD 5200, Bay Trail) have an unfinished Vulkan driver on Linux. The game picks OpenGL there by itself.

### P2932 Pick your graphics card
- On a PC with two graphics cards, Settings, Graphics has a Graphics card row on Vulkan. Automatic takes the fast one; the one built into the processor saves battery.

### P2930 Vulkan: a crash no longer brings the stutters back
- Shaders the game has built are saved at map changes, not only when you quit. After a crash or a power cut the next start still has them.
- A shader file damaged by a power cut could close the game at every start. It is thrown away and built again now.

### P2929 Vulkan: faster map changes
- Going to a map with other water or bloom settings built all shaders again behind the loading screen, up to about a second. It no longer does.

### P2928 Vulkan: less work in the first seconds of a map
- On maps with live sun shadows, such as bhop_canals, the light on many props was worked out twice, the second time while you were already playing.

### P2927 Vulkan: a full graphics card no longer breaks the picture
- With no graphics memory left, props and walls turned white or the game closed. Now the biggest textures get less sharp first, and what does not fit goes to normal memory.
- The game tells you when it happens. A lower render scale or less anti-aliasing leaves more memory.
- vk_memory_saver 0 keeps all textures sharp.

### P2926 Linux: a desktop crash no longer hangs the game
- When the desktop crashed or froze, the game on Vulkan stayed behind, used a whole processor core and had to be killed, and settings changed since the start were lost. Now it saves them and closes, or carries on when the desktop comes back.

### P2923 Everyone has the rocket launcher
- Type rocket, linked account or not, on every server and in your own games. Not in Battle Surf or Bomb Surf.
- Without Quake on your PC you see Half-Life 2's launcher, which comes with Counter-Strike: Source, Portal, Team Fortress 2 and Garry's Mod.

### P2921 Your weapons load with the map
- Taking out your knife froze the game for up to a second the first time on a map. Your knife, gloves, sleeves and guns now load behind the loading screen, with the ones other players carry.
- The very first time you take out a weapon there can still be one short hitch. From then on it loads with the map.

### P2920 Your rocket jumps no longer get corrected
- Your own blast is now worked out on your PC exactly as on the server, also in the middle of a crouch. The small jerk after a rocket jump is gone, at any ping.

### P2919 Duck for a higher rocket jump, on every map
- Ducking when your rocket goes off gives you about half as much push again, as in Team Fortress 2. Before, only jump_ and rj_ maps did that.

### P2918 The Terrorist hands no longer have black fingers
- With the CS:GO "Terrorist (complete)" hands, the fingers and forearms were black. They have their skin back, on OpenGL and Vulkan.

### P2917 The game updates itself
- At the title screen a new version downloads by itself, counts down 15 seconds and restarts into it. "Later" puts it off.
- While you play, a note tells you once when a new version is out. F2, then "Update now", restarts the game, installs it and brings you straight back to the server or map you were on.
- "Install updates by itself" in Settings, Online & privacy turns the countdown off.

### P2916 Rocket jump maps can be played: jump_beef and the others
- Maps named jump_ or rj_ were made for Team Fortress 2's rocket launcher. On them you now start with the rocket launcher in hand.
- It pushes as hard there as it does in Team Fortress 2, so the first wall of jump_beef can be cleared.
- Doors there that open when a button is shot open for your rocket.
- Runs on them with the rocket launcher are practice for now.

### P2915 Your own legs: see-through, more of them, and a switch
- Looking down now shows more of your upper legs, and the legs are drawn at 20% so they stay out of the way.
- Settings, General has a slider for how solid they are and a switch that turns them off.

### P2914 The Quake player acts like the Quake player
- He holds the axe and swings it when you have the knife out, and holds your real gun, portal gun or rocket launcher otherwise. His own gun is gone.
- He grunts when he jumps and when he is hit, with the sounds from your own copy of Quake.

### P2913 Story mode shows your progress right after you link Steam
- Maps you had beaten stayed unbeaten in Story until the game was restarted. The page now follows the account you are signed in to.

### P2912 Map flames look like flames
- Fires on surf_joutsenlaulu were drawn as faint rings that looked like snowflakes, because every picture of the flame was drawn at once. They burn now.
- 14 more maps with animated particles are fixed too, such as surf_monolith, surf_sofia and surf_ace.

### P2911 Portals sit over paint, and never on another portal
- Paint no longer shows on top of a portal.
- A portal can't be placed over any portal that is already there, yours or another player's.

### P2910 Sharing portals works both ways
- When you share portals, each of you can walk through the other's. Before, only one of you could.

### P2909 Noclip is noclip in practice
- In practice mode the noclip key moves you for real. It only makes a ghost while you have a run to protect.

### P2908 startpos, on N
- startpos is a console command now, it is in the Keys list, and it starts on N: stand in the start zone and press it, and restart puts you there. startpos clear forgets it.

### P2907 gun or guns, with ! / or .
- !gun, !guns, /gun, /guns, .gun and .guns all open the weapon workshop.

### P2906 Tab after exec finds your cfg files
- Completing "exec binds" gave cfg/cfg/binds.cfg, which could not be run. It gives the name that works.

### P2903 The bomb's beeps change pitch as it flies
- A bomb coming at you beeps higher the faster it closes in, and lower as it flies away. It works with the Doppler setting off too.

### P2902 Dizzy: the camera leaves your body
- When you are dizzy the camera eases out behind and above you, as in a crash, and back in as you stand up. Players watching you see the same.

### P2901 Dizzy: a ringing in your ears
- Getting dizzy adds a soft ringing under the birds, for you only.

### P2900 The bat no longer swings by itself
- It swung when you spawned and each time the view moved to another player. Now it only swings when somebody swings.

### P2899 Battle and Bomb Surf: far less glow
- Players keep a slight halo in their team's colour, about a third as strong, and no longer shine like a bulb in the distance.
- Trails are thinner, fainter and gone after 0.6 seconds. Balls glow about a quarter as much.

### P2898 Knockout replays
- You see a replay each time you are knocked out, not only at the end of a round: the last 2 seconds (1.5 before) through the eyes of who hit you, then from outside as you fly off.
- In Bomb Surf the camera follows the bomb from behind and above as it closes in, then shows the body. Everyone sees it, also while still playing.
- The body in a replay always starts from the hit. It could jump ahead before.

### P2897 Bomb Surf: a stick where somebody blew up
- Whoever the bomb takes leaves a stick by their body for anyone to pick up.

### P2896 Free for all uses the map's deathmatch spawns
- When a map has enough of them for everyone. Team games use the terrorist and counter-terrorist spawns.

### P2895 Bomb Surf: hit players with your bat
- A hit makes them dizzy for 3 seconds. Not whoever has the bomb, and not again until 1.5 seconds after they stand up.

### P2894 Battle Surf: the fireball
- An orange, burning ball that flies 50% faster and homes in twice as hard as a baseball. It lies where a map has an HE grenade, and with full hands it takes a baseball's place. Fireballs are thrown first.

### P2893 Battle Surf: hit balls drift towards players
- A ball you hit bends a little towards the player you hit it at, until its first bounce. You still have to aim: it does nothing for a wild shot.

### P2892 Battle Surf: five baseballs
- You start each round with five and can carry five (two and three before).

### P2891 Battle Surf: sticks and lances
- You keep your stick or lance when the round ends, until you are knocked out.
- A stick no longer costs you your balls. A lance does.
- Sticks lie where a map has a Scout, lances where it has an AWP.

### P2890 Battle Surf: the last word
- If you had already swung when you were knocked out, your swing still counts and both of you go down. Before, when two players swung at once, the one with the lower ping won every time.

### P2889 Battle Surf: hitting takes timing again
- The bat hits from 0.10 to 0.24 seconds after your click (almost from the click before), and its reach is shorter.
- At high ping, a hit your screen shows on somebody flying at you now counts. Some were refused when you stood still.

### P2858 Invisible map surfaces cost nothing any more
- Some maps have thousands of completely transparent surfaces. The game drew them all though you never saw any. Now it skips them.
- surf_trick_xmasjungle_b16_v4 gains the most, about 1.2 to 1.6 ms a frame at the spawn. surf_sofia gains a little.

### P2857 A screenshot no longer prints a red error
- The Vulkan screenshot command could print "framebuffer is not valid" into the console and onto the picture.

### P2856 Glass, zones and trails are drawn in the right order
- Everything see-through on a map now goes in one correct order, back to front, from every angle: glass, grids, zones, zone lines and trails. Before, far glass could cover a near wall, and floors and grids could swap as you moved.
- It works on every map and looks the same on OpenGL and Vulkan. surf_kitsune and surf_gigapede were the worst.
- Glass now also bends the glass behind it.
- r_blendtree 0 is the old order.

## 0.2.15 2026-12-27

### P2887 Vulkan: sun shadows stay together while you move
- On maps with live sun shadows, such as bhop_canals, the shadows shifted and were cut apart while you moved. They stay where they belong now.

### P2886 The console's list no longer covers the description
- When the list opens above the typing line, the description of the picked setting stays readable.

### P2885 The console finds commands by any part of their name
- Type "max" and the list shows fps_max, cl_maxfps and every other name with "max" in it, best matches first, with your letters in white.
- Commands show what they do, and short names such as fps_max show the setting they stand for.

### P2884 The console opens empty
- Closing the console and opening it again clears it, the typing line too. Scroll up to see the earlier text. con_openclean 0 keeps it as it was.

### P2883 Dark maps look as they do in Momentum
- Maps made without HDR light, such as surf_anubis, are lit as Source lights them. Dark places get brighter, the darker the more: 10 to 20% on surf_anubis, nearly double on surf_driftless. Bright places stay the same.
- About half of all maps are like that. For the old look: hl2_ldrlight 0, then load another map and come back.

### P2882 The map list says how bright a map is
- Each map shows the level of its own light, 0 to 255, and "dark" when it is under 40. Half of all maps are at 77 or above.

### P2881 light_here in plain words
- light_here in the console says how much light the spot you look at has, and what is typical for the map.

### P2880 Brightness for dark maps
- Settings, Graphics has a Brightness slider that scales the map's own light, from 0.5x to 3x. Black stays black, so a dark map gets brighter without going grey.
- It is also in the graphics panel in a game, under Lighting.

### P2855 Vulkan: the sea out to the horizon
- Maps that keep their far water in the 3D sky, such as ahop_coast, show it on Vulkan as well.

### P2854 Vulkan: trails have soft edges
- Trails are smooth at their edges on Vulkan, as on OpenGL.
- Players without a character model (plain blocks) have their colours and fade when close. They were black.

### P2853 Vulkan: even frames with an fps limit
- With an fps limit, frames now come at even times and are started late, for less input delay, as on OpenGL (sys_framepacing).

### P2852 Vulkan: less to send for flickering lights
- Only the part of a wall's light that changed goes to the graphics card.

### P2851 Vulkan: sharp props and trees
- Props and trees at a distance are as sharp as on OpenGL. They were coarse, with dark edges.
- Post effects off, map reflections off, and see-through weapons now work on Vulkan as on OpenGL.
- OpenGL: ahop_outlands, and other maps whose colour table is not installed, are no longer half as bright as they should be.

### P2850 Vulkan is the default on Linux
- World of Surf now starts in Vulkan on Linux, and in OpenGL if Vulkan does not work on your card. Your setup is moved over once.
- To go back: Settings, Renderer, OpenGL. If the picture is wrong and you cannot reach the menu, start the game with WOS_OPENGL=1.
- If the game closes while Vulkan starts, the next start uses OpenGL.
- Windows is unchanged: OpenGL unless you pick Vulkan.

### P2849 Grass: distance, soft blades and shade
- The grass distance setting works on Vulkan too, and grass has soft blades there where it was drawn in dots.
- On OpenGL, grass in the shade is dark again; it was drawn as bright as in the sun.

### P2848 Vulkan: fine detail on Half-Life maps
- Maps with detail textures show them, and in the Christmas mode Half-Life maps get their snow on the ground.

### P2847 Vulkan: players' shadows on Half-Life maps
- Players cast sun shadows there now. The simple round shadow under players works too.

### P2846 Vulkan: sun shadows through portals and in water
- With live shadows on, what you see through a portal or in a reflection has them as well.

### P2845 Vulkan: props stand in the shade
- With live shadows on, crates, trees and other props are darkened by the shadows that fall on them.

### P2844 Vulkan: the same fog on everything
- On foggy maps players, weapons, snow and smoke are fogged like the walls behind them, also at the edges of the screen.

### P2842 Vulkan: zone lines as thick as on OpenGL
- Zone outlines and other lines follow the line width settings.

### P2841 A Vulkan error no longer closes the game
- When the graphics driver fails, the game starts its renderer again and you keep your place. If it keeps failing, it goes on in OpenGL.

### P2840 Vulkan: video recording
- Recording a run to video works on Vulkan, also at a size other than your window's.

### P2839 Vulkan: wide projections with water in view
- The panoramic and fisheye views no longer crash when water, glass or a portal is in sight.

### P2838 Vulkan: guns in the right hand
- Guns and knives are in the hand you chose.

### P2831 Lobbies answer faster
- The game servers now only look at what changed on the map since their last reply. On big Trick Surf maps with several players they need about half the time for it, so they stay smooth with more of you on.

### P2821 OpenGL: new effects no longer freeze the game
- The loading screen now also prepares what players, bodies and movable props need. On a first visit to bhop_canals the game could stop for up to 93 ms in the middle of a run; it no longer does.
- Anything still met for the first time in play is prepared beside the game: you see a simpler version for a moment. gl_late_programs 0 turns that off.

### P2820 See your robot's legs when you look down
- Look down in first person and you see your own legs stand, walk, crouch, jump and ride ramps. They were promised before but stayed hidden with the normal camera setting. cl_legs 0 hides them.

### P2819 Scenery hidden behind walls is no longer drawn where the map says so
- Some maps mark walls that hide what is behind them, as in CS:S. The game now uses those marks. It helps most on surf_and_subscribe: its heaviest spots go from about 300 to between 430 and 1150 frames per second, on the PC we test on.

### P2818 Less work for a body you cannot see
- In first person your own body is no longer fully animated every frame. cl_body_rate sets how often it is; 0 is every frame, as before.

### P2817 Fewer small stutters in rooms full of props
- The light on props is worked out while the map loads, not in the frame you first see them.

### P2816 Vulkan: fewer small stutters when a view gets busy
- The memory a busy view needs is set aside while the map loads.

### P2815 Vulkan: new effects no longer freeze the game
- An effect or model seen for the first time is now prepared beside the game and appears a moment later. Until now the game could stop for up to 30 ms, on bhop_goldsrc2 on every first run.

## 0.2.14 2026-12-27

### P2814 Walk through bodies, headcrabs and mattresses
- On bhop_canals and ahop_outlands the bodies, headcrabs and mattresses lying around no longer block you, just like in CS:S.

### P2813 Vulkan: fewer short freezes on a first visit
- Your trail, fire and smoke over water, and some kinds of water, are now prepared while the map loads. Until now they could cost a short freeze the first time you saw them.

### P2812 No more hitch at the first glowing light
- On maps like surf_starlight the first lamp or sun glow in view could hold up the game for up to 14 ms, just as you set off. That work is now done while the map loads.

### P2811 A smoother start of a run
- Leaving the start zone writes the last seconds before it into your recording, all in one frame. That writing is several times faster now, for you and for everyone on the same server.

### P2808 No more ghosts at the spawn in tournaments
- Knocked-out players who are watching, waiting or practising are no longer seen on the map. Only those who still play the round have a body, and a competitor who watches another has none until they are back.

### P2807 Knocked out of a tournament, you blow up
- When a round's result is in, everyone it knocks out blows up where they stand, one after another, for all to see and hear. You see your own flight from outside, then you watch the others.

### P2806 The killcam shows the kill through the killer's eyes
- At the end of a round of Battle Surf or Bomb Surf the small camera starts 1.5 seconds before the last knockout, in first person, with the killer's bat in view. A second after it, it circles the body.
- If the last knockout was yours, you see it through the eyes of the player you hit, and then from outside as they fly.

### P2805 Trick triggers after changing video settings
- They turned solid pink or black until the next map. Fixed.

### P2804 Cameras on the triggers you need to hit
- Hold Tab on Trick Surf: cameras beside the board show the next triggers of your trick, each turning slowly around its ramp. Right click and use the wheel to look along the whole route.

### P2803 Ground turn speed
- Settings, General, "Ground turn speed": +left and +right can turn at another speed while you stand on the ground, for a prestrafe. In the air they keep your Turn speed. At 0 nothing changes.

### P2802 Reset puts you back where you left the start
- On Trick Surf, R now puts you where you were just before you left the start, facing the same way. No more walk across a huge start zone. A spot you save with !startpos still comes first.

### P2801 A new trick menu
- The Trick Surf menu (B) is much larger and is one smooth list of every trick. Click a tier to jump to it, or just start typing to search names and authors.
- Click the star on a trick to keep it as a favourite.

### P2800 Trick Surf triggers show through walls
- Every trigger you still have to hit now shows through walls for the whole trick, the next one brightest, with its distance. Change it with the Triggers button in the trick menu.

### P2799 A plain 3, 2, 1
- The countdown and GO! no longer have rings round them, in tournaments, Battle Surf and Bomb Surf.

### P2798 No more freeze when you are blown up
- The first knockout of a map stopped the game for up to 0.9 seconds with Vulkan and 0.05 with OpenGL. That work is now done as the map starts, which takes up to 1.6 seconds longer the first time you play a map with Vulkan.

### P2797 Trails and glows for everyone in Battle Surf and Bomb Surf
- Every player has a glow and a trail, all equally long and bright. In a free for all it is your own player colour, in Red v Blue your side's. cl_battle_glow 0 turns it off.
- A whack or a blast far away is a deep thump you can hear anywhere on the map. cl_battle_farhits 0 to 1 sets how loud.

### P2796 Free for all in Battle Surf and Bomb Surf, by vote
- Type !ffa or !tdm, or use the button on the scoreboard, to vote for free for all or Red v Blue. It has its own scoreboard and top bar, and the last one standing wins the round.

### P2795 Smaller texts, clearer top bar in Battle Surf and Bomb Surf
- No more words in the middle of the screen about who serves, who blew up or whose bomb it was.
- The top bar shows it on the pictures instead: who holds or serves the bomb and how long is left, who hit it last and who it is after.

### P2794 The bat hits what you hit
- A swing connects sooner and hits anyone in front of you and in reach, wherever you look and however fast you move. It counts what you saw on your screen, also at 300 ping, and you hear the crack at once.
- The hitboxes shown with hud_hitboxes follow you as you surf.
- The same swing for the bomb, with a little more reach.

### P2793 Easier pickups, and no more dizziness from a fall in Battle Surf
- Baseballs and sticks are picked up from a much larger area, so you can take them while you hop past. Baseballs glow on the ground.
- The stick of a knocked-out player can be picked up again, and their body no longer keeps a second one.
- A hard landing no longer makes you dizzy. Dizzy from a ball, the bat stays in your hands.
- A ball you toss up is easier to hit: you have a third more time.

### P2791 You cannot outrun the bomb for ever
- The bomb gains speed for as long as it is in the air. The next hit starts from its normal speed again.
- Its trail is no longer drawn in front of it.

### P2790 A new map in Battle Surf and Bomb Surf
- surf_courtyard joins the two greatriver maps in Battle Surf and Bomb Surf, an hour each. Type !nominate courtyard to ask for it.

### P2787 Quicker first join after a server update
- After an update of the servers your game fetches their new files before you can play. They now come packed, about a fifth of the size. At 100 ms ping that join takes 6 seconds instead of 17.

### P2786 Joining is faster with a high ping
- Joining a server and changing maps waits for far fewer replies from you. At 100 ms ping that is about 2.5 seconds less on the maps with the most content, and over half a second less on small ones.

### P2785 Fewer hitches on full servers
- Several times a minute the server paused for up to 22 ms on the biggest trick maps to tidy its memory. That now takes 5 to 8 ms, and about 2 ms on a map like surf_kitsune.

### P2784 Opening the map list no longer stops the server
- The first !maps on each map held the whole server up for almost a tenth of a second. Now it is about a hundredth.

### P2782 The game no longer freezes after many maps
- With the Vulkan renderer the game stood still for good while loading a map, once you had played enough maps without a restart: 19 in our test. Fixed.

### P2780 Servers no longer stop after many map changes
- A server that was never empty stopped after about 40 map changes and threw everybody out. It now runs on.

### P2779 Room for 32 players in every server
- Every server turned the ninth player away as full. There is room for 32 now.
- Servers check start, end and stage zones only when one is close to you, so they have more time for everybody.

### P2778 Servers change maps two to four times as fast
- Changing to surf_kitsune took a server 0.6 seconds and now takes 0.15. A large map like bhop_canals went from 5.6 seconds to 1.6.

### P2775 Smooth play on full servers
- A server does up to half the work it did for each player. With 31 of them on a big trick map it answers you in about 11 ms; before it needed most of a second.
- Short freezes for everybody on a busy server, up to 90 ms every few seconds, are down to 5 to 15 ms.

### P2769 A little faster on every map
- The game for Windows and Linux is now built for speed instead of size: about 3 to 4% less time for each frame.

### P2768 Vulkan: maps with many objects run faster
- Each object on screen takes less work, and lights no longer prepare it a second time. bhop_naissancee_act1ab gains the most, about a sixth.

### P2767 Vulkan: surf_undergrowth about a tenth faster
- Glowing and unlit surfaces sent far more to the graphics card than they needed, every frame.

### P2766 Ice and glass props: surf_trick_xmasjungle a third faster in Vulkan
- Each icicle used to copy the whole screen to show what is behind it, 32 times a frame. Now each one only copies the small part that changed.
- surf_trick_xmasjungle, one of the slowest maps, and surf_boreas gain the most: up to a third in Vulkan and more than a fifth in OpenGL. They look the same.

### P2763 bhop_naissancee_act1a runs up to several times faster on OpenGL
- Objects there added up over a hundred small lights that never reach them. Now each one only looks at the lights near it.

### P2762 Vulkan: bhop_naissancee maps run about three times faster
- The hundreds of small lamps on these maps are now drawn together instead of one by one. Some lamps Vulkan used to leave out are back, so the maps look as they do on OpenGL.

### P2761 bhop_canals: walk through the body near the start
- The body near the start of bhop_canals no longer blocks you, just like in CS:S. Pushing against it also no longer costs fps.

### P2760 First visits to a map without freezes
- On maps with many paint colours or reflections the game froze while you were already playing, up to a second on surf_starlight. Now that is done before you start: the worst pause there is 10 ms.
- First visits also load faster: on the test PC surf_olivia and bhop_uncanny take 6 to 7 seconds less in OpenGL. In Vulkan the first minute on a new map is smoother.
- Your graphics driver prepares these effects once more after this update.

### P2759 Higher fps near electric arcs and smoke
- Maps with electric arcs or smoke volumes run up to about 20% faster, for example bhop_anomalous.

### P2756 No more hitch soon after a large map starts
- Some large maps, such as bhop_sqee, paused the game for up to 20 ms in the first seconds. That is now about 4 ms.

### P2754 Less stutter in the heaviest wall spot
- Pressing against the body near the start of bhop_canals still made frames of 15 to 19 ms. Now the worst is about 9 ms. Movement is exactly the same.

### P2753 Long replays open without freezing the game
- Opening a replay froze the game for 0.3 seconds, and for 1 to 3 seconds with a long run. Now it opens in small steps while the game keeps running, and shows how far it is.

### P2752 Memory no longer grows with every map
- Each map you visited left up to 31 MB behind until you closed the game. After an evening of maps that was gigabytes. Now it is given back.

### P2751 Save and load keys always work after you load a long run
- After loading a run of a few minutes your next saves and loads could be ignored for about 10 seconds, and for up to a minute after a 24 minute run. In a local game that no longer happens.

### P2749 Long runs load and save without a freeze
- Loading a 24 minute run froze the game for about 0.7 seconds; now it is about 0.2. Going back to a save within the run took half a second and is now instant.

### P2748 Shorter pauses when you save, load or open settings
- Saving, loading, stepping through saves and opening settings each paused the game for 5 to 6 ms; now 2 to 3. Deleting a save went from 12 to 2 ms.
- No more slow first look at the scoreboard and other pages on the first start of a new install.

### P2747 No more stutter when you push against a wall
- Jumping or pushing into some walls and props dropped the game to 15 to 25 fps for a moment. In such a spot at the start of bhop_canals it now runs at about 300 fps instead of 60.
- Movement is exactly the same: 38 recorded runs replay to the same result.

### P2746 No more freeze when you enter a map online
- The ramp wear of a map was downloaded again on every visit and froze the game for up to 70 ms, or 150 ms on your first visit. It is now fetched once and loaded bit by bit.

### P2745 Smoother first seconds on a map
- The longest pause in the first seconds went from 35 to 7 ms on bhop_canals and from 50 to 3 ms on surf_monolith.

### P2742 Maps load in about 40% less time
- On the test PC surf_affliction went from 9 to 5.5 seconds, bhop_canals from 10 to about 6 and surf_prosurf from 5.8 to 3.3.
- A very large map can use up to 600 MB more memory while it loads, less on a PC with little memory.

### P2738 Higher fps on many maps
- Maps with many triggers, moving parts or effects run 10 to 28% faster: surf_tensor2, surf_demise, surf_despair, surf_monolith. In OpenGL all four maps measured gained 10 to 26%.
- In a full lobby on surf_prosurf the game runs about 40% faster.

### P2736 Lighter lobby servers
- With nine players on surf_prosurf the server uses 13 to 22% less processor time.

### P2727 Smaller save files
- Saves made during a run take about a quarter of the space. An older version of the game can load such a save, but without the run's line and replay camera from before it.
- Your old saves stay as they are. To shrink them too, type saves_compact in the console and play on; it says when it is done.

### P2726 Graphics presets: Low, Medium, High
- Settings, Graphics has a Preset row: one press sets shadows, anti-aliasing, reflections, prop distance, bloom, water and glass. On bhop_canals Medium gives about 65% more fps than High at 1080p, and twice as much at 4K.
- High is what you have now if you never changed a setting. Anti-aliasing stays as it is while DLSS or FSR 3 or 4 is on.
- New installs on a PC without a graphics card start on Medium, or on Low if there is no graphics chip at all. Your own settings are not changed.

### P2725 A bit more fps when little happens
- The player list, unlock cards, hands and trails do less work in frames where nothing changes: about 9% more fps standing on bhop_canals.

### P2724 Far more fps while moving on maps full of props
- On bhop_canals fps used to halve as soon as you held a movement key. It went from 308 to 532 there; other maps with many props gain too.

### P2723 No crash when you restart video during a map change
- vid_restart, or changing a video setting, while the next map was loading could crash or freeze the game.

### P2718 Maps load faster, and no freeze after they appear
- Loading uses more of your processor's cores. surf_nyx went from 7.2 to 2.5 seconds, surf_starlight from 17.2 to 9.3, bhop_canals from 14.2 to 8.4, surf_kitsune2 from 5.0 to 3.7.
- The game no longer freezes for up to two seconds just after a map appears.

### P2717 Ramp wear: more fps, and no more marks hanging in the sky
- Marks on ramps you can't see from where you are no longer show up in the sky.
- Ramp wear costs almost nothing now. On surf_nyx it could take half of your fps: 310 became 840 in one spot.

### P2716 Trick Surf: ground strafe to 405, booster pads that boost
- Trick Surf maps now have trick.surf's acceleration, 10 on the ground and 1000 in the air. A ground strafe tops out at 405 instead of 290.
- You have to turn faster for it: about 294 degrees a second. If you turn with a key, set cl_yawspeed to 294.
- Wedge pads boost again: run up one and off it without jumping and you keep your speed and fly up. They used to take up to half of it.
- Pulling back in the air now stops you at once, at any speed. Other surf maps are unchanged.

## 0.2.13 2026-12-25

### P2715 Left and right on a stick brake you far less in the air
- A left or right push that dips a little hardly slows you down in the air any more: a pull back on the left stick now counts for a quarter there. Pulling straight back still brakes.
- Settings, Controller, Back in the air sets how much: 100% is how it was, at 0% the stick never brakes in the air. On the ground, on ladders, in water and in noclip it always works fully, and so does a back key or button.

### P2714 More boosts without the tug at high ping
- Boosts that only work once, or only after another trigger, are now predicted: surf_ace, surf_parc_colore, surf_starlight, surf_treespam and surf_weirdcore no longer pull you back when you enter one.
- Jump pads and boosts that need another trigger first now launch you at once, not a ping later: bhop_uncanny, surf_2525, surf_monolith_css, surf_papertown, surf_sandtrap2, surf_tendies and surf_vitamin_e.
- bhop_sqee: the launch pads start the moment you land. At high ping you used to stand still first and then jerk upwards.
- TAS: stepping back past a trigger no longer lets its delayed boost lock or unlock arrive afterwards.

### P2713 Binding a Steam Deck or a controller
- Settings, Controller and Settings, Key bindings now both take keys and controller buttons. Steam's layout decides which of the two a button sends, and the wrong page used to refuse it.
- Settings, Controller has a Last press line: it shows what your controller sends, a controller button or a keyboard key.
- Linux: Steam's Exit game keeps your binds and settings. It used to stop the game before they were saved. A bind made in Settings is now saved at once.
- Linux: WOS-Launcher starts the game without a terminal too. It used to quit without a word when updates had never been turned on or off.
- Vulkan on a Steam Deck and other AMD or Intel Linux machines could draw in 16-bit colour. It is 24-bit now.

## 0.2.12 2026-12-25

### P2712 The Scout's scope slows your mouse
- Your mouse turns slower through the Scout's scope, as in Counter-Strike: just under half speed at the first zoom and a sixth at the second. Before, zooming in only changed the picture.
- Settings, General, Scope sensitivity (zoom_sensitivity_ratio) makes it faster or slower. 1 is Counter-Strike's own setting. 2.25 turns as fast as before at the first zoom.

### P2711 A clearer DLSS page in the launcher
- The game updates your launcher to version 0.1.12 by itself.
- WOS-Launcher, Play screen, D: the page now only downloads NVIDIA DLSS, says what it is, and tells you where to turn it on in the game. The Quality, DLAA and OpenGL choices are gone, as the game's settings do all of that.

### P2710 NVIDIA DLSS uses your Render scale
- Settings, Graphics: NVIDIA DLSS is now just Off or On. Render scale sets the resolution it works from. 0.67x was Quality, 0.5x was Performance, and 1x only smooths edges (DLAA). Your old choice is moved over once.
- DLSS no longer waits for you to turn Anti-aliasing off. It does its own, and yours is back when DLSS is off or on OpenGL.
- Changing Render scale at 1x or below no longer freezes the game while every material reloads.

### P2709 No hands in the scope
- Your hands no longer show through the Scout's scope.

### P2708 Fewer false prediction reports
- Battle Surf, Bomb Surf and Trick Surf no longer ask you to send a prediction report when the game itself moved you.

### P2707 Boost pads at high ping
- Some boost pads only work for players who came through a certain part of the map. They no longer pull you back at high ping. surf_tendies and surf_trick_xmasjungle_b16_v4 had this.

## 0.2.11 2026-12-25

### P2705 A ball that shows where you are going
- Settings, General, Player model has a third choice: Ball. Every player you see is a light blue ball with a red arrow pointing the way they are moving, also in replays. Only you see it.
- In first person the same arrow sits at the bottom of the view. cl_ball_arrow 0 hides it there. Battle Surf and Bomb Surf keep the normal bodies.
- Replays: replay camera first, third or free in the console switches the camera, so you can bind it to a key.

### P2704 Portal gun crosshair
- The portal gun's crosshair shows from the first time you take the gun out. It used to be red and blue blocks on OpenGL and missing on Vulkan.
- Without Portal installed, the portal gun uses your normal crosshair.

### P2703 One-click install for FSR 4
- Radeon, Windows, Vulkan: Settings, Graphics has Get FSR 4. Install downloads AMD's two files (36 MB) from AMD's GitHub, checks them and puts them in place. Turn on then picks FSR 4, sets Anti-aliasing to Off and restarts video.

### P2702 Workshop skins on Vulkan
- Knife, glove and gun skins from the workshop now show on Vulkan. Knives such as the Huntsman were plain black.
- Bare arms under fingerless gloves draw properly on Vulkan too.

### P2701 Ramp wear and portals no longer flicker
- Ramp wear no longer flickers or loses whole patches as you look around, on OpenGL and Vulkan. It was worst far from the middle of a big map.
- Portal gun portals no longer flicker into the wall or ramp they are on. Vulkan had it worst.

### P2700 LateWarp's Presenter on Vulkan
- Linux with Wayland: Settings, Graphics, LateWarp has the Presenter on Vulkan too. It shows new pictures between frames, turned to your mouse and moved along with you, for when your FPS is below your monitor's refresh rate.
- It costs some frame rate when the graphics card is already full. NVIDIA Reflex is off while it runs. Overscan and Depth grid are for OpenGL only.
- Vulkan: switching VSync or NVIDIA Reflex no longer freezes the game for about a second.

### P2699 Bomb Surf: blown up means out
- When the bomb blows you up you are out until the next round starts. The game no longer tells you to press a key to get up, and no key, restart or load brings the view back early.
- You keep looking at your own body, and can turn the camera, when there is nobody left to watch. That is also so when you play alone.
- The bat no longer hangs in the air, or in your hands, while you are out.
- If Vulkan can't start on your PC and the game falls back to OpenGL, Bomb Surf no longer turns the screen black.

### P2698 Rocket launchers: hands, animation, size and sharp pixels
- Third person: the robot now holds all the launchers by their two handles. TF2's two rest on the right shoulder, Quake's is held like a rifle.
- The Quake remaster's launcher now kicks back when you fire it in first person.
- TF2's launchers and rocket are smooth again, instead of having the square pixels of the Quake ones.
- The explosions of the Quake and Quake remaster launchers now have sharp pixels, like their launchers.
- The Original is about a third smaller on the screen.

### P2697 AMD FSR 3.1 and FSR 4 on Vulkan
- Settings, Graphics, Upscaler has FSR 3.1 on Vulkan, for NVIDIA, AMD and Intel cards. It builds each picture from several frames, so a lower Render scale keeps more detail than with FSR 1. Set Anti-aliasing to Off to use it.
- At Render scale 1x FSR 3.1 is an anti-aliasing mode. Choose it for the picture, not for speed: it asks more of the graphics card than FSR 1 and usually lowers the frame rate a little. FSR 1 stays the default.
- Radeon cards on Windows also get FSR 4, AMD's machine learning version, with two extra files from AMD (P2703 installs them). Experimental.
- OpenGL: the main menu's Graphics page has ray tracing and the other OpenGL options again. In 0.2.10 it took OpenGL for Vulkan, though the panel in a map was right.

### P2696 Late look on Vulkan reads your mouse later
- With LateWarp on, Vulkan now waits until your frame is drawn and only then reads the mouse, so turning lags less. It shows most when the graphics card is busy and you use an FPS cap.

### P2695 Steam Deck: Desktop Mode controls and keyboard
- Started from Steam in Desktop Mode, the sticks, D-pad and buttons are now separate controls. Steam used to send its desktop keys instead, with the left stick and the D-pad both as arrow keys.
- In Desktop Mode, Steam's keyboard no longer opens behind the game: while you type or bind a key the game leaves full screen, then goes back.
- Started without Steam, Settings, Controller tells you to hold the Deck's Menu button, which switches the controls from keys to a controller.

## 0.2.10 2026-12-24

### P2693 NVIDIA Smooth Motion on Linux
- Settings, Graphics has Smooth Motion: on an RTX 40 or newer with Vulkan, the driver shows a generated frame between every two real ones. Off by default, as it adds a little input lag. Windows has the same switch in the NVIDIA app.
- Linux, RTX 50: the DLSS setup guide has one command that sets up the Windows game under Proton for DLSS 5 Neural Rendering. Experimental.

### P2692 Controller rumble
- Controllers rumble on ramps, stronger the faster you go, and buzz lightly when you turn too sharply in an air strafe.
- Settings, Controller, Rumble sets the strength or turns it off. It works with the surf sounds muted too.

### P2691 Controllers in every window
- With a controller, the right stick moves a pointer in the windows a map opens, such as the HUD editor, results and replays. A clicks, X right-clicks and B closes.
- Spectating works from a controller: the triggers switch player, Y changes the camera and B goes back.
- Spectating with a mouse: Mouse 1 and Mouse 2 switch player again. With the default binds they did nothing.

### P2690 SteamOS Game Mode
- Pressing a text field in Game Mode opens Steam's keyboard, and leaving the field closes it.
- Exclusive full screen with no size set fills the screen. In Game Mode it used to drop to 320x200.

### P2689 Controller settings
- Settings has a Controller page: turn and look speed, invert, stick curve, dead zones and every button. Labels follow your controller: Xbox, PlayStation or Nintendo.
- Controllers have buttons from the start: A or RT jumps, B or LT ducks, X resets the stage, Y restarts, LB opens the stage wheel, RB rewinds, the D-pad saves and loads. Buttons you had already bound stay.
- The menus work from a controller. LB and RB change the settings section, X clears a button and B goes back.
- With a bat, stick or ball in hand, RT and LT act as the two mouse buttons.

### P2688 Controllers on Linux and the Steam Deck
- Linux reads game controllers: Xbox, PlayStation, Nintendo and the Steam Deck's own controls and back buttons. Plug one in at any time.

### P2687 Steam Deck: on-screen keyboard, touch and offline play
- Linux: tapping a text field opens the on-screen keyboard of KDE, the desktop SteamOS uses, and what you type arrives.
- Linux: the menus work with a touchscreen. During a run, touches do nothing.
- Linux: on-screen keyboards that bring their own layout type the right letters. The first one used to act as Escape.
- Playing offline no longer asks for a name. Lobbies still do.
- Settings says when your graphics card or its driver cannot do Vulkan ray tracing. AMD and Intel cards that have it can use it too, not only NVIDIA.

### P2686 New launcher for everyone

- The game now updates your launcher to version 0.1.11. It lets you pick the install folder, shows your version and the latest one, and no longer gives up on slow connections with "Update service unavailable".
- Press D on the launcher's Play screen to set up NVIDIA DLSS on an RTX card. This is not tested on Windows yet; Play without DLSS puts OpenGL back.
- On Linux the launcher no longer crashes when its terminal fills up while the game runs.
- If the new launcher does not work for you, the download page still has the old one.

## 0.2.9 2026-12-24

### P2684 Bomb rumble back

- Bomb Surf explosions have their long rumble again, and a super hit its whoosh. New installs of 0.2.8 were missing that sound; updated games kept it.

### P2667 Trick Surf, rocket launchers, Bomb Surf and the player chart

- Trick Surf starts at 0. The first ramp or booster is 1. Brushing the matching ramp top or spine, or touching the same ramp again in under half a second, no longer ends a run unless the route explicitly rules it out.
- Try cl_rocket_style 3 for The Original, the centred launcher from your Team Fortress 2 install. Launchers use the same bob as other weapons. The robot holds and fires one instead of cheering, with no extra pistol shot.
- Quake rocket particles are round, smoke draws back to front and model skins default to point sampling. Equipping the round dunce cap no longer shrinks your preview.
- Bomb Surf lines the timing bar up with the incoming bomb and waits for a confirmed hit before it plays the crack. The knockout camera follows the ragdoll around obstacles. Switching renderers refreshes the glow effects.
- The homepage shows a live player count and a 24-hour chart. It counts linked players in the main menu and lobbies once each, plus guests in updated lobbies.

### P2665 Battle and Bomb Surf: third-person poses and solo knockouts

- The ball hand drops when you crouch. On steep surf ramps the player reaches out and plants a boot instead of standing upright.
- Looking through the spawn window, the other team's bats now sit behind the glass with their owners.
- Alone in Bomb Surf, you see yourself get blown up even with wall crashes off. The camera gives you control back on respawn.
- The hitboxes command still draws the shapes, without the text across the screen.

## 0.2.8 2026-12-24

### P2682 Dust after switching to OpenGL

- Switching from Vulkan to OpenGL during a game no longer turns a map's fine dust into big glowing green dots.

### P2681 Smoother first visits in Vulkan

- Vulkan prepares fading props in fog before you reach them, so the first run on a new map should not stop for a moment to build them.

### P2680 Even Christmas snow

- The snow keeps the same fine grain from your feet to the far wall. There is no soft band in the middle any more.

### P2679 The same Christmas snow on every map

- Falling snow is now always generated around you, with no separate files for a few maps. It still stops at roofs, and Snow everywhere still lets it fall indoors.
- Snowmen, trees and gifts still appear at start and stage zones. The extra hand-placed ones on surf_christmas, surf_frost and surf_bluewinter are gone, and so are the old light mist and winter weather options, which were off by default.
- New installs are smaller, without the old winter models and sounds.

### P2678 Finer Christmas snow

- Snow underfoot has finer grains and little ridges, including the deep snow you can leave tracks in. The detail fades more gradually as you look across the floor in OpenGL and Vulkan.

### P2677 Cleaner game folders

- New installs group voice icons with the other icons and omit two helper configs. You can still select the mounted Quake avatar in Settings and play KSF replays. Your own configs are untouched.
- New ramp wear downloads no longer keep a second copy of the ramp geometry. Smaller images keep the same detail.

### P2676 Crouched surf lines and replay downloads

- Steering into a ramp while crouched no longer pushes you as far up the face. Air steering now follows Momentum more closely when you press or release crouch and near the top of a flight.
- Update before joining a server with the new movement. You can still watch old runs, but exact saves need the movement version they were made on. Your save files are kept.
- Board and TAS downloads are viewing copies. You can still watch the line and see steering directions, but not how far someone pushed an analog stick.

### P2675 Switch between OpenGL and Vulkan

- Pick OpenGL or Vulkan in Settings > Graphics or hud_gfx > Performance. Click Restart video next to it to apply the change. The label shows which renderer is running.
- The download page now links to optional NVIDIA DLSS and DLAA setup for Windows and Linux.

### P2674 Hardware ray tracing on Vulkan
- On supported GPUs, open Settings > Graphics > Ray tracing to try One bounce or Two bounces. Reflective surfaces and water can now show parts of the map outside your view.
- Rays trace the static map, not players or moving objects. The setting starts off each session.

### P2672 Compare DLSS Neural Rendering

- Assign Compare DLSS NR (hold) in Key bindings. Hold it to see the picture without Neural Rendering and release to switch back. Upscaling stays the same. The Windows setup helper checks downloads and builds the companion.

### P2671 DLSS 5 Neural Rendering: keep bright highlights

- Neural Rendering now accounts for camera jitter and preserves highlights for bloom. Changing upscaling quality at the same screen size keeps it running. Rebuild the companion for NR. Older companions still work for SR.

### P2670 Get DLSS files from Graphics

- Settings > Graphics links to the setup guide and NVIDIA downloads. Confirm the size before opening a download in your browser. The game does not install anything for you.

### P2669 Fewer hitches on dense maps

- Maps full of lights and props now light those props while loading, not the first time you see them. On bhop_canals the worst hitches are about a third shorter in OpenGL and Vulkan. Loading takes about 0.1 seconds longer there.
- Animated models cost less CPU time. Nothing looks different.

### P2668 Optional DLSS 5 Neural Rendering on Vulkan

- Try Subtle, Medium or Full in Settings > Graphics. It starts off and works independently of upscaling. Experimental: needs compatible Windows RTX hardware, the updated companion, your own NVIDIA runtime and Anti-aliasing Off.
- DLSS and Reflex are green, AMD FSR is red. Both DLSS settings show whether the effect is ready, active or missing something.

### P2664 Ray tracing follows the material in OpenGL
- A traced reflection replaces the baked one instead of sitting on top. Matte walls and ramps no longer turn into mirrors.
- Water-heavy views can run faster at the same settings. For more speed, choose Fast. It keeps full-resolution reflections and refraction but skips contact shadows and lamp highlights.
- Water traces what you see in it and through it. If a ray misses, the usual water effect fills the gap. Rays see the fixed map, not players or moving props.
- On OpenGL 4.3 or newer, try r_raytrace_temporal 1 to reuse recent rays on steady surfaces. Try 2 for more reuse, or 0 for full quality (the default). Fast turns and changes in the water need more fresh rays.

### P2398 Quitting no longer crashes on Linux; admins review runs in game

- Fixed a crash that could happen just as the game closed, most often on Linux.
- Admins: a Review tab lists the runs waiting for review, opens each one on its map at the moment to look at, and sends Approve or Reject after a confirm. It needs a game review token from the website.

## 0.2.7 2026-12-23

### P2663 Security update

- The game now checks everything a server, a map or another player sends it much more strictly. Several ways a harmful server could have crashed your game, changed your settings or run commands in it are closed. Please update.
- Quake II and Quake III servers are off unless you turn them on: type cl_q2q3_enable 1 in the console.
- A link in the console only types a command for you when the game itself made that link. Links from servers and other players no longer do.
- Servers can only send you game files such as maps, models, sounds and textures, and only you can switch graphics presets or change private settings.
- Our lobbies cope better with broken or oversized messages, so one bad connection no longer slows down or stops a lobby for everyone.
- A server can no longer start a map on your own PC, delete your saved games or run the game's debugging tools.
- Fixed two cases where the game could stop responding for good while it waited for files to load.
- Linux: a folder with * or ? in its name no longer stops the game from starting, and saved games can't have those characters in their names.

## 0.2.6 2026-12-23

### P2662 Bomb Surf: look at the bomb to hit it

- A swing only connects if you are facing the bomb when you click, anywhere in the half circle it comes from. Swinging while looking away used to work.
- It goes by where the bomb was on your own screen, at any ping. The hitbox display says "behind you at the click" when that was the reason.

### P2661 Better third-person swings, and sticks you can always pick up

- Looking up or down, the bat, stick and lance now swing round a full tilted circle in third person. Before, they only waved about in a small cone. What they hit follows the new swing.
- The batting stance holds the bat a little lower. Resting on the shoulder with a ball in the other hand, the bat no longer cuts through the chest or head, however you lean.
- Clicking again during a swing no longer plays the next swing's sound twice or cuts it short in third person.
- Picking up a baseball: your hand dips and scoops it up from below. A ball you throw up glows only once it is hit, or has dropped too low to hit.
- The light on the sticks around the map shines up from the floor. A stick dropped over a pit goes back to where its holder last stood, so someone else can take it.

### P2660 Bomb Surf: the timing gets tighter with every hit

- Every hit since the serve shortens the time in which a swing counts. At first it is about half a second, down to a tenth of a second from the tenth hit on. A fireball halves whatever is left.
- The pale stretch on the incoming bar shows when to click. The bar now fills by time left instead of distance.
- Swings are judged by where the bomb was on your screen when you clicked, so 350 ping with jitter gets the same timing as 20 ping.
- The bomb no longer shakes back and forth on a jittery connection, and one coming at you while you move is drawn where it will hit you.
- The warm-up, "out until next round" and spectating lines in the middle of the screen are gone, in Battle Surf too.

### P2659 New bat, stick and ball animations, and one swing per press

- In first person the bat, stick and lance swing right across the screen, lower and in line with their hitboxes. Weapons sway further on a quick flick, spring back faster and no longer shake above 3000 speed.
- Throwing up a ball follows through, then your hand reaches down for the next one. The ball sits on your hand, and held higher it moves as you walk. A bat held in one hand rests on the shoulder.
- One swing for each press. Holding attack used to swing again and again, sometimes with a second sound or a swing that started over.
- The bat, stick and lance knock over loose props, like the turtle on surf_greatriver_xdre4m, in Battle Surf, Bomb Surf and local games. They are back for the next round.
- Baseballs glow only once they are thrown up or hit.
- The hitbox display draws the whole swing with no gaps. The two jail doors on xdre4m are gone, as on xtreme_v4.
- Settings > Controls is gone: everything on it is in General.

### P2658 OpenGL's full water reflections show the sky again

- With Water set to Full reflect on OpenGL, the sea could reflect black and lose the coast, depending on where you stood. It now matches Vulkan.

### P2657 LateWarp works on Vulkan

- Settings > Graphics > LateWarp now has its Late look mode on Vulkan too: the finished picture is turned to your newest mouse movement just before it is shown.
- The Presenter mode still needs OpenGL; on Vulkan it acts as Late look.

### P2656 Less input lag on Vulkan, and NVIDIA Reflex

- With no FPS cap, Vulkan no longer lets finished frames pile up behind the graphics card. In a test limited by the card, a mouse movement reached the screen 1 to 3 ms sooner at the same FPS.
- New: NVIDIA Reflex on Vulkan (Settings > Graphics > LateWarp), off by default, for NVIDIA cards. In our test it was about as quick as the new limit, so try both.

### P2655 DLSS on Vulkan, if you bring your own files

- A tech demo for NVIDIA RTX cards on Vulkan: DLSS and DLAA, in Settings > Graphics > Performance. The game doesn't include NVIDIA's files; you put your own in a folder named dlss beside the game.
- It helps only when the graphics card is what limits your FPS. In a light view on an RTX 2080 SUPER it lowered the FPS.
- It needs anti-aliasing (MSAA) off. If it can't run, the console says why.

### P2654 Much better screen-space water

- Settings > Graphics > Water > Screen-space now reflects the sky, cliffs and shoreline nearly like Full reflect. It used to turn most open water flat and dark.
- It can only reflect what is on your screen; anything else fades to the map's own sky colours.
- In our test view Full reflect was still a little faster, so try both.

### P2653 Battle Surf and Bomb Surf run much faster with a full lobby

- With 24 players the game draws a frame in about half the time it did. Every baseball held, thrown or hit was rebuilt from scratch each frame; they now use the same model as the ones lying on the ground, with proper stitching.
- Bomb Surf no longer hitches about once a second while the bomb is glowing (seen on NVIDIA cards in OpenGL), and skips the glow while the bomb is off your screen.
- The glow round the bomb's wings now flaps with them.

### P2652 The robot's own hands hold your bat and ball

- In first person your bat, stick and ball are held by the robot's own chunky arms and hands, in your body's colours and paint. In Battle Surf and Bomb Surf they wear your side's colours.
- With the weapon on the left, the ball is now in your right hand.

### P2651 Battle Surf and Bomb Surf: a second map, votes and !maps

- surf_greatriver_xdre4m joins surf_greatriver_xtreme_v4 in Battle Surf and Bomb Surf. Each plays for an hour, then the lobby changes over.
- !rtv, !nominate, !nextmap and !timeleft work there like in the other lobbies, and the vote three minutes before the end can add another hour.
- On xdre4m, F, swings and baseballs press the jail switches, and its grenade switches drop baseballs in Battle Surf.
- !maps in these lobbies lists only the maps that play the mode.

### P2650 Ray tracing works in lobbies

- Settings > Graphics > Ray tracing now works in every lobby and in replays you watch from one. It used to do nothing there and didn't say so.
- It still needs OpenGL and is very heavy: made for recording, not for playing. It starts Off each time you start the game.

### P2649 Battle Surf and Bomb Surf: a redder Red team

- The Red team is now a bright reddish orange instead of plain orange: its players, name, scores and chat lines.

### P2648 Fewer Vulkan hitches during surf runs

- Vulkan prepares more effects during loading instead of stopping to build them on your first pass. This covers sun glows in water, fire and smoke, animated signs, wireframe surfaces and player models near the finish.

### P2647 Spray cans and Beta House are earned by finishing a chapter

- A chapter's spray can, and Beta House in Story chapter 8, now comes from a medal on every level of that chapter; bronze is enough. It used to come as soon as the chapter opened.
- What you already have stays yours. The stick and the bat still come with your first Story medal.
- The Story page shows how many of a chapter's levels you have a medal on, next to its reward.

### P2646 Battle Surf and Bomb Surf: Red and Blue again

- The two teams are called Red and Blue everywhere again.

### P2645 Smoother skin changes for CS:GO knives and gloves

- Changing a CS:GO knife or glove finish, switching back to one you used before, or taking the knife out again no longer stalls for a moment; the game remembers which finish textures it already found.

### P2644 Rocket launcher: the Team Fortress 2 look

- cl_rocket_style 2 draws the rocket launcher with Team Fortress 2's launcher, rocket, sounds, smoke trail and explosions, from your own Steam Team Fortress 2. Without it you see Quake's.
- It only changes the look: rockets still fly, push and rocket jump the Quake way.

### P2643 Less work at tight turns with large props

- The client no longer copies an entire model for each small piece of its collision mesh. This helps both renderers on maps like bhop_canals. Vulkan also prepares fogged decals before you reach them, even if you skip ahead in a replay.

### P2642 Missing floors on Christmas Jungle and other maps

- Some flat ground, like the snowy floors on surf_trick_xmasjungle_b16_v4, was never drawn and you could see the sky through it. It shows now. At least 12 other maps had pieces like this, surf_presmon_fix and surf_antagonist2 the most.

### P2641 Rocket launcher as a gift

- The rocket launcher is an inventory item admins can give from the admin panel. Once you have it, pick it in Inventory or type rocket in a lobby.

### P2640 Battle Surf and Bomb Surf follow-ups

- Dizzy on the floor, other players now really hold the bat across their lap. Before, it floated upright over their head.
- Look down and swing to bat a ragdoll lying on the floor.
- Bomb Surf: a click up to a tenth of a second after the bomb reaches you still counts, a little longer when you fly into it fast.
- Oil and blood no longer hang in the air on windows with only sky behind them.

### P2639 Guns and the knife fire on the click, smoother weapon animations

- Your USP, Glock (burst too), Scout and knife now shoot, slash, recoil, flash and sound the moment you click, not a round trip later. A shot the server refuses (say, right after you turn on noclip) is taken back. cl_predict_fire 0 turns it off.
- Weapon animations run on your own frame clock, so they no longer stutter when packets arrive unevenly, and a model's moves fade into each other the way they do in CS:S and CS:GO instead of snapping.
- Idle animations no longer stop for a frame each time round (the CS:S Glock's did a tenth of the time).
- CS:GO knives now play their own draw and inspect sounds; the game never found them before. Weapon sound lists are read once per map instead of on every weapon switch.

### P2638 Change the map from chat

- Type !maps, !map, .map, /map or just map for a list of maps on the left. Press 1-7 to pick, 8 and 9 for more, 0 to close. On your own the map changes in 3 seconds. With others there, everyone gets a 15 second vote.
- It starts with maps of the kind you are on. Try maps surf, maps bhop, maps trick, maps t3, maps all or part of a name, like maps kitsune. A full name, like map surf_kitsune, picks it straight away.

### P2637 Smoother first trip through bhop_canals

- Vulkan now prepares fading and scrolling textures, glows and lines in water views before you reach them. OpenGL also prepares a prop shader used near the finish.

### P2636 Santa hat without the flickering line

- The Santa hat is rebuilt so no line flickers along its top or where the red meets the white brim, also when it fades close to the camera. Same hat, a slightly rounder top.

### P2635 Quake's rocket launcher

- New: Quake's rocket launcher, drawn from your own Steam Quake: the real model, firing sound, rocket, trail, explosion sprite, particles and lights. Type rocket to hold it once you have it.
- cl_rocket_style 1 shows the Quake remaster's models, sounds and square particles instead (when the remaster is installed). It only changes the look; every style plays the same.
- Rocket jump and blast other players, Quake's way. A blast never moves anyone in a timed run that counts, including you. Outside a run or in a practice run it does, and a run started off a blast is a practice run.

### P2634 White snow in the sun on surf_colin_blaster_69000 and bhop_canals

- Christmas snow in bright sunlight on maps like surf_colin_blaster_69000 and bhop_canals is white again instead of pink or orange. Snow in shade keeps its blue, and other maps look the same.

### P2633 Sharper Christmas snow

- The snow on the ground in Christmas mode is four times sharper up close: the same drifts and grain, with fine detail inside them instead of a soft blur. Deep snow at the starts now has the same detail, and on Vulkan it no longer shows faint stripes.

### P2632 Battle Surf and Bomb Surf: spectating, colours, bomb bounces and hands

- Watching someone in first person, you now see and hear their dizzy spin and birds. Blown up alone in Bomb Surf, you watch your own ragdoll instead of staying in first person.
- The sides now wear brighter colours, two on each body, and bodies are lit brighter so they are easier to see.
- Players no longer sink into grates such as the floor in surf_greatriver_xtreme_v4's start.
- The bomb bounces off walls. Flying at the bomb fast and hitting it just as it reaches you now counts more often, and your screen no longer plays a hit sound for a hit the server will not take.
- In first person you see your gloves on the bat and holding the ball. Other players hold the bat in one hand and a ball in the other, and you can see the ball tossed up from the hand.

### P2631 Trick Surf: watch anyone's run, a smoother ghost, a steadier panel

- Hold Tab, right click for the mouse and click a run in the top three or in Recent finishes to watch it in the demo player. The rows in Records work the same way.
- The ghost and replays follow the run at every tick instead of 25 times a second, on a smooth curve. The body stands, jumps and lands when the runner did. Runs recorded before this update keep their old detail.
- The start zone no longer flickers against the floor it lies on.
- Messages under the trick panel wrap instead of being cut off, and the panel no longer jumps or flashes when you press R.
- Trick tiers have their colours in the trick browser, the Tab overview and the panel, and the browser uses the same few text colours on every row.

### P2630 Smaller, faster map pictures

- The map browser's pictures are one set now, stored the way graphics cards keep textures. The game download is about 40 MB smaller and the pictures use about 21 MB of graphics memory instead of about 250 MB.
- They no longer need decoding, so the Maps screen has every picture ready almost as soon as the menu opens.

### P2629 Story chapter 1 shows its real reward

- Story's first chapter showed the red spray can, which everyone already has. It now shows the wooden stick and baseball bat it actually gives with your first medal. The other chapters' spray cans were already right.

### P2628 Profiles show main and bonus times first

- A player's profile now lists only main and bonus completions by default. Flip the switch above the list to With stages to see every stage time too; your choice is remembered.

### P2627 A warning when your weapon or player model is missing

- Taking out a knife or gun whose game isn't installed or loaded now shows a red line at the top left for a few seconds, naming the game it needs. Choosing the Quake body without Quake on Steam says so too.
- Hold TAB for the full list as before. hud_assets 0 turns both off.

### P2626 Battle Surf and Bomb Surf HUD

- Knockouts are listed in the top left, a size smaller, Counter-Strike style: who, the weapon (bat, stick, lance, bomb or a fall), a star if they were dizzy and a flame for a fire ball or fire bomb.
- The final knockout camera lost its title bar and caption for a bigger picture. Its line in the knockout list lights up instead.
- Battle Surf and Bomb Surf have their own HUD: only the map info, chat and crosshair at first. Anything you turn on there stays on there, and your normal surf HUD comes back when you leave.
- Bomb Surf: the incoming bomb shows as two bars closing in from the sides with its distance underneath, instead of text. The arrow to the bomb sits closer to the crosshair and grows as it nears. The screen edges fade red instead of a hard red line.
- The picture over other players' heads sits a little higher and goes away while they are a ragdoll.

### P2625 Move the F3 report window

- Drag the F3 report window by its title bar to see the game behind it. It opens where you left it; type report resetpos in the console to centre it again.

### P2624 Bigger baseballs and bigger hits

- Baseballs are a fifth bigger again, with a soft white glow. A ball also knocks a player it passes a little further away, so they are easier to see and to hit people with.
- A ball's trail starts at lower speed, is brighter and stretches further behind it.
- Bat hits on players, balls hitting players and fire balls ring out with a big reverb tail. Until your game updates, you hear the old hit with a short echo.

### P2623 The map list stays where you scrolled

- When a map finishes downloading, or the map catalogue refreshes in the background, the map list keeps its scroll position instead of jumping back to the top.

### P2622 Swing your bat during a run

- You can swing the bat, stick and lance after your run starts. A swing never moves you, so your time still counts.
- Players in a timed run that counts still can't be hit, segmented runs included. Players in a practice run, such as one started out of noclip, can be hit like everyone else.

### P2621 Bat swings in Battle Surf and Bomb Surf

- The bat now swings through the middle of the screen and meets what your crosshair is on, instead of passing low under it. The bat is a little thicker, so hits are easier to land.
- A swing that touches a wall still hits a button or breakable right beside it. Each thing the bat meets in one swing is hit once.
- Hitboxes show the whole area a swing covers, with the bat's thickness, instead of separate lines.
- Your bat knocks ragdolls lying on the floor, and so do other players' swings that you see.
- Dizzy on the floor, you hold the bat across your lap.
- In Bomb Surf, the bar after a miss really holds your bat: you can't swing until it runs out.

### P2620 Chat commands without the !

- Type a command on its own without !, / or . in front: r, m, s 2, b 4 or b4, rtv, nominate, spec, resume and the rest. Only a whole line that is exactly a command counts, so ordinary chat like "r u ok" is still said.
- Type bat, stick or lance in chat to equip that item, and gun to open the weapon workshop.

### P2619 Battle Surf and Bomb Surf fixes

- On surf_greatriver_xtreme_v4 in Battle Surf and Bomb Surf, the second jail cell's door is gone too, so both cells are always open.
- Your bat no longer swings by itself when you respawn or when the spectator camera moves to another player. A button you were already holding has to be let go first. Knives and guns stay idle on a camera change instead of being drawn again.
- When everyone leaves a Battle Surf or Bomb Surf lobby, the score goes back to 0 - 0 and the map reloads fresh. An empty lobby also reloads every 2 hours.
- Ragdolls and their marks are cleared at the start of every round.
- Blood, oil and scorch marks no longer appear on the sky.

### P2618 Trick Surf: real zone shapes, 100 tick, start spots and a Tab overview

- Trick zones follow each trigger's real shape, ramps and beams included, instead of a big box. On the start, the rest of the route shows through walls and pulses in order, with step numbers.
- Trick Surf maps run at 100 tick, like the trick.surf servers.
- Type !startpos on a trick's start, or make a save there, and Retry puts you back on that spot. A save-lock load or teleport before you leave the start restarts the attempt instead of failing it.
- Hold Tab for a Trick Surf overview: everyone's current trick, your progress per tier, the lobby's fastest times and steps for your trick, and recent finishes.
- Trick Surf messages appear under the trick panel instead of in chat. The stage wheel key (B) opens the trick list, which gains a Random button. Chat commands still work.
- Records and progress are shared by every lobby running the map. The trick names on the map cards use the menu's own font size.

## 0.2.5 2026-12-22

### P2617 Map list refreshes wait for the menu

- A new map list could briefly freeze the game during a run. The browser now waits until you open the menu or disconnect to refresh its catalogues. It keeps your selected map if it's still listed.

### P2616 Trick Surf uses the demo player controls

- Drag the timeline or change speed while watching a trick. Click the camera button to switch views. Jump pauses or resumes, and starts the run again from the final frame.
- The route HUD highlights your next target, shows progress through the gates and separates your personal best from the fastest line. The records panel fits the number of finishers.

### P2615 Faster demo playback controls

- Press Space, Jump or Enter to pause and resume a run. The button on the left now switches between First person, Third person and Freecam without moving the playhead. Hold right click to look around.
- The player spends less time drawing the timeline and route markers, especially on long runs.

### P2614 Smoother save-lock switching and rewind saves

- Step through nearby saves without waiting for a reply at each one. After loading a save, rewind and press S to keep a point on the trail.
- If the server no longer has that part of the run, the HUD labels it as untimed practice. Points the server still has can keep their time.

### P2613 Faster map joins

- OpenGL prepares several shaders at once on supported drivers. This helps most on the first visit to a map or after a driver update.
- Maps with lots of objects take less time to join on both OpenGL and Vulkan. The game asks for the next batch of map data sooner, without changing how often it sends movement during play.

### P2612 Follow the fastest Trick Surf run

- The first recorded finish replaces the dotted guide with the actual path through the trick. Beat the time to put your line on display for everyone practising it in that lobby.
- Open !tricks to race a ghost or watch the fastest run or your personal best. Press C to switch cameras, Space to pause, Left or Right to seek and Esc to return.
- Use !ttop for lobby records by fastest time, highest exit speed or most finishes. Warm-up recordings are separate from catalogue progress.

### P2611 Vulkan frame waits on NVIDIA Wayland

- With VSync off, Vulkan no longer rebuilds its display buffers just because a frame is still being drawn when it checks for the next one.

### P2610 Smoother first look at glowing surfaces

- Vulkan prepares more glowing surfaces during map loading. This avoids a pause near the start of Centipedes.

### P2609 See where to go in Trick Surf

- Aim for the gently pulsing gold box. It flashes green when you hit it. Blue previews the following step. Walls hide the translucent boxes and the dotted line, which shows the order rather than a path you have to follow.
- Turn towards the arrow if the target goes off screen. In !tricks, click Route guide for just the boxes or to hide the guide.

### P2608 Follow a recorded run

- Play six seconds of Proto's surf_utopia run on the Anti-Cheat page. Drag along the height graph to see the same moment on the route from above.

### P2607 Ray tracing and LateWarp in Settings

- In Settings > Graphics, choose Ray tracing for this session. On adds reflections. Extra adds bounced light and haze for recording. Both need OpenGL and work only on local maps and replays.
- Pick LateWarp right below it: Off, 1 (Late look) or 2 (Presenter). Mode 2 uses Late look outside Wayland. A recorded run keeps the mode it started with.

### P2605 Faster lighting for moving models

- On maps with many lights, the game checks the wall most likely to block a light first. This reduces pauses when many models come into view together.

### P2604 Greatriver baseball dispenser

- In Battle Surf, press or hit the grenade switch in jail to drop a baseball. Pick it up below the switch. Once the button resets you can use it again.

### P2603 Bounced light and volumetric haze in replay videos

- With r_raytrace 2 on a local OpenGL map or replay, try r_raytrace_gi 1.35 for light bouncing off nearby surfaces and r_raytrace_volume 0.75 for light scattered through the air. Set either to 0 to turn it off. Both start off.
- r_raytrace_samples sets the quality from 4 to 32. Try 16 for a recording. These effects are expensive. Set r_raytrace_strength 0 to keep just the new lighting, or r_raytrace 0 to switch off the movie pass.

### P2602 Less work lighting stationary models

- On maps like Canals, the game can reuse model lighting at the same spot instead of checking the same lights again.

### P2601 Less work drawing ropes

- On maps like Canals, the game skips distant cables sooner and builds each visible span in one go, keeping the same curves and detail.

### P2600 Trick Surf routes and personal bests

- In Trick Surf, type !tricks to browse Christmas Jungle, Appreciation or Compact on the current map. Search with !tricks fish or filter by tier, unfinished routes and favourites.
- Select a trick to go to its start. Follow the marker and step counter, use !route for the sequence and !r to retry. Your times, speeds and finishes are practice records, not race times.

### P2599 Greatriver buttons in Battle and Bomb Surf

- Press switches with F or a swing, or hit them with a baseball in Battle Surf. The jail doors still need their switches. The bridge still needs the buttons in order, and you can run the sequence again after it resets.

### P2598 Faster model lighting on maps with many lights

- On maps like Undergrowth, lighting a group of models takes less work when walls block many lights at once.

### P2597 Simpler Settings

- Settings opens on a new General page with what most players change: mouse sensitivity, turn speeds, volume, surf sounds, FPS limit, VSync, shader warm-up, Christmas, the in-game sky, player model, body limit and crashes.
- Settings now has six sections. The Christmas, Menu scene, Performance, In-game sky and Ragdoll pages are gone. Your saved choices on them are kept.
- Audio has one Surf sounds slider for the ramp slide, air rush and strafe wind. 100% is the usual mix.
- Christmas is one choice: Off, On, or On with deep snow patches at the starts (from the next map load).
- Graphics lists the settings that change frame rate and picture quality most. More settings shows the rest. LateWarp, prop lighting and a few map options are in the in-game graphics panel (X).

### P2596 Smaller stage wheel

- The stage and bonus wheel is 13% smaller so you can see more of the map. Picking a start takes the same mouse movement as before.

### P2595 More natural lighting in ray-traced replays

- OpenGL movie reflections now follow surface detail, light direction and fog. Nearby lamps can catch a ramp, while stone keeps its texture. Short rays add contact shadows where surfaces meet.
- Try r_raytrace 2 with r_raytrace_strength 0.42. Add r_raytrace_grade 0.8 for a richer movie look, or keep it at 0 for the map's colours. These settings are for local maps and replay footage, not live servers.

### P2594 Less work outside Battle Surf

- The game no longer checks every player for Battle Surf's dizzy sound each frame when the mode is off and no sounds are finishing.

### P2593 Greatriver's jail door in Battle and Bomb Surf

- On surf_greatriver_xtreme_v4 in Battle Surf and Bomb Surf, the door of the first jail cell is gone, so that cell is always open. Normal surf on the map is unchanged.

### P2592 Trick Surf practice

- Choose Trick Surf under Maps for Christmas Jungle, Appreciation and Compact. Follow the next objective in chat instead of racing to the finish. Practice does not award leaderboard times.
- Type !trick to start, !r to retry or !trick off to free surf. On Christmas Jungle, !fish starts a longer 19-step route. Use !tricks for the controls.

### P2591 Steadier weapons with temporal anti-aliasing on Vulkan

- When you turn, temporal anti-aliasing now keeps your hands and weapon with the camera instead of dragging their previous image across the screen with the scenery.

### P2590 Less work checking the edges of the view

- On Source maps, the game skips over groups of visibility checks that larger sections of the map have already passed.

### P2589 Ray-traced reflections for replay videos

- On an OpenGL local map or replay, try r_raytrace 1 for polished ramps and floors or 2 for a second bounce. Reflections include static scenery behind the camera. This is expensive, off by default and disabled on remote servers.
- Adjust r_raytrace_strength from 0 to 1. Above 0.8 even the walls turn into mirrors. Use r_raytrace 0 to switch it off.

### P2588 Stage and bonus wheel

- Hold B, point at a stage or bonus and release to go there. Main starts the whole map. Scroll for more choices, or return to the centre to cancel.
- Change the key under Menus in Key configuration. If you play with saved binds, look for Stage wheel (hold).

### P2587 Layered glass on Vulkan

- Overlapping glass and ice models now draw from back to front. Markings on top of the glass stay clear instead of being tinted by the surface underneath.

### P2586 Faster geometry preparation on Vulkan

- On terrain-heavy maps, Vulkan can now prepare groups of triangle indices together instead of processing them one at a time.

### P2584 Less CPU work on maps with water and 3D skies

- The game now reuses visibility checks when switching between the main view, sky and water. This improves frame rates on maps such as surf_undergrowth.

### P2583 Mist and overlapping glass on Vulkan

- The mist at the foot of the waterfalls on surf_fairy is visible again. Overlapping glass panes now show the same layers as OpenGL instead of cutting each other off.

### P2580 Smoother first sight of grass on Vulkan

- On maps such as surf_happyhands, Vulkan now prepares grass while the map loads instead of pausing when it first comes into view.

### P2579 Fewer hitches around moving models

- On maps such as surf_centipedes, lighting a crowd of moving models takes less work. Both Vulkan and OpenGL now skip lighting checks when a solid wall is in the way.

### P2578 Smoother portal approaches on Vulkan

- Approaching a linked portal on maps such as bhop_canals is less likely to cause a hitch. Vulkan skips scenery you can't see through the doorway without lowering the portal's resolution.

### P2576 Smoother dust and snow effects on Vulkan

- Vulkan prepares more dust, snowfall and reflection effects during loading. This reduces first-run stutters on maps such as surf_happyhands and surf_whiteout.

### P2575 Speed blur on Vulkan

- Turn on Speed blur in Graphics to streak nearby walls and ramps as you pick up speed. Turning in place leaves the view sharp. It's still off by default.

### P2574 Smoother first visits on Vulkan

- Vulkan prepares more scrolling effects and foliage shadows before you reach them, including on bhop_canals.

### P2573 Fewer first-run hitches on Vulkan

- Vulkan now prepares animated waterfalls and fire effects while loading, reducing stutters when they first come into view on maps such as surf_fairy and surf_pantheon.

### P2572 Two-sided effects on Vulkan

- Effects marked to show from both sides no longer disappear when you look at them from behind.

### P2571 Faster reflective water on Vulkan

- On maps such as surf_greatriver_xtreme_v4, Vulkan now reuses recent water reflections and refractions when the view permits, instead of rendering both again every frame. The reflection resolution stays the same.

### P2570 First shots on Vulkan

- Vulkan now prepares the muzzle flash and hit effects while the map loads, instead of stopping to compile them when you fire.

### P2568 Tree shadows on Vulkan

- Tree shadows now fall across the green slime on bhop_canals instead of stopping at its edge. Other opaque brush surfaces can receive the same shadows.

### P2567 Weapons and knife inspects

- The game loads the sounds and effects for knife hits and gunshots before you need them.
- Knives with alternate inspect animations now play them at the odds in the model. Spectators see the same choice.

### P2566 Less work drawing maps with lots of lights

- On maps like surf_fairy, the game skips repeated checks for lights and sprites it already knows are out of sight.

### P2565 Battle Surf and Bomb Surf replays

- The final replay follows the hit through the launch and fall instead of skipping straight to where the body is now.
- The replay title fits the window and stays readable over the round result.

### P2564 Fewer first-run hitches on Vulkan

- Vulkan prepares more effects as the map loads, so passing a linked portal or seeing distant walls and foliage fade into view is less likely to interrupt your run.

## 0.2.4 2026-12-21

### P2563 Hit baseballs back, and off the ground
- A bat, stick or lance swung at a baseball thrown at you hits it back along your aim. Each hit back in a rally sends the ball 20% faster than it came and sets it on fire.
- A baseball lying on the ground can be hit too: swing low at it to chip it up and away.
- Your hit shows on your screen at once. The server judges it where you saw the ball, and holds a ball that reaches you for your swing for up to your ping.

### P2562 Jail buttons in Battle Surf
- On Battle Surf and Bomb Surf maps, Share (F) presses a button set inside a prop, such as the jail buttons in surf_greatriver_xtreme_v4's vents, and a bat swing presses a button that reacts to damage.

### P2561 Forward stays held when you jump in Battle Surf
- The pre-strafe assist no longer lets go of your forward key when you jump on Battle Surf and Bomb Surf maps.

### P2560 Security monitors
- Security monitors on Source maps, such as the one on surf_greatriver_xtreme_v4, show their camera's view as in Counter-Strike: Source. The setting vbsp_monitors 0 turns them off.

### P2559 Deadly map hazards in Battle Surf
- On Battle Surf and Bomb Surf maps, a map's deadly hurt area (100 damage or more) knocks you out where it would kill you in Counter-Strike: Source, such as surf_greatriver_xtreme_v4's AFK pit.

## 0.2.3 2026-12-21

### P2557 Packed materials on Fruits and Vegetables
- Textures with accented letters in their names load from the map again. The missing materials report also names the file a broken material depends on when that file is missing.

### P2556 Repeated prediction reports
- After one prediction report, the next one on the same map could get stuck on your machine. It now goes through the same checks and upload as the first.

### P2555 Vulkan startup fallback
- If Vulkan loses the game window while starting up, the game can try another video mode or renderer instead of closing.

### P2554 Player shadows on bright maps
- On maps with a bright sun and no shadow setting of their own, such as surf_greatriver_xtreme_v4, shadows came out white, so players cast none. They now use Counter-Strike: Source's grey there.

### P2553 Your own impact sounds play at once
- Your own bat hitting a wall, and your own hit baseball bouncing, now sound when you see it rather than a round trip later.

### P2552 Doors open in Battle Surf and Bomb Surf
- Map doors that never moved now open, wait and close on Battle Surf and Bomb Surf maps, from their buttons, pads or a touch. A player in the way sends them back. surf_greatriver_xtreme_v4's top doors open from their pad.

### P2551 Battle Surf with many players
- With many players on a side the top bar's faces shrink to fit; past that the standing players come first and a "+N" box counts the rest.
- The server spends less time on pickups and players each frame.

### P2550 Impact sounds for bats, sticks and baseballs
- A bat, stick or lance swung into a wall, and a baseball bouncing off one, now make that surface's Counter-Strike: Source impact sound with its chips, as a bullet does. They leave no bullet hole.

### P2549 Bats, sticks and baseballs break breakables
- A swing breaks breakable glass and other breakables: a bat does 50, a stick 75, a lance 150, once a swing however many parts of it touch. A hit baseball does 25. In Battle Surf and Bomb Surf broken pieces come back each round.

### P2548 F presses buttons in Battle Surf
- In Battle Surf and Bomb Surf the share key (F) is +use instead: it presses the map's buttons.

### P2547 No jumping while dizzy
- A dizzy player can no longer jump out of a slide: the server puts a jump back on the floor, so a modified game gains nothing either.

### P2546 Hard landings can't be dodged
- A hard landing is now checked on every move, not once a server frame, and holding jump through it so you hop straight back up still makes you dizzy.

### P2545 Whacks judged by your own timing
- Whether you hit your own toss is now judged by the time between your two clicks as your game sent them. Late or bunched-up packets no longer turn a whack you saw land into a miss.

### P2544 Baseballs hit where you saw the player
- A baseball you whack now hits a player where your screen showed them as it got there, as bat swings already did. At high ping you no longer have to lead a moving player by your ping.

### P2539 Getting hit feels right at high ping
- A baseball that hits you in the air now knocks you on as ordinary movement your game predicts. At 200 ms ping your view jumped back about 150 units and stuttered; now it moves a little. Others see your flight instead of a body hanging in the air.
- Dizziness, its shake and its birds start as soon as the hit reaches you, the shake eases in, and you can't steer or swing while dizzy. In third person your own body sits dizzy too.

### P2538 A stick to pick up in Battle Surf
- Where greatriver's AWPs were, a stick now floats and turns under a spotlight. It reaches further than the bat and takes the place of your bat and your balls: they drop around you when you take it.
- You can't pick up balls while you hold the stick. A knockout drops it where you fell, for anyone to take, and every stick is back in its place each round.

### P2537 Baseballs to pick up in Battle Surf
- Every weapon greatriver had is now a baseball lying where it was, back each round. Walk over one to pick it up, up to 3; you start a round with 2.
- Your balls show in the bottom left. A pickup shows and sounds at once, even at high ping, and a ball lying on the ground costs almost nothing to draw.

### P2536 Players knocked through the air slide when they land
- In Battle Surf a player a baseball knocks through the air now slides on when they land, like after a hard landing, then sits dizzy where they stop. A player hit while standing still sits where they were hit.

### P2535 Hard landings slide
- In Battle Surf a hard landing no longer stops you dead: you slide on with your speed and the floor's normal friction, then sit dizzy where you stop. You cannot steer or jump while you slide.

### P2534 Landing in water never makes you dizzy
- In Battle Surf a hard landing in water, however shallow, no longer makes you dizzy, as water takes the fall in Counter-Strike: Source.

### P2533 Dizzy birds tweet
- The birds circling a dizzy Battle Surf player now tweet for the 3 seconds, heard from their head, and stop if the dizzy ends early.

### P2530 The bomb glows through walls
- Bomb Surf's bomb now has a glow round its shape in the colour of the side it hunts, seen through walls like the Ice aura, instead of the ring. hud_bomb_aura 0 brings the ring back.

### P2529 Team colours in Battle Surf
- In Battle Surf and Bomb Surf every player model now wears its side's red or blue, whatever colours its owner picked.

### P2528 Battle Surf and Bomb Surf play on greatriver
- The Battle Surf and Bomb Surf lobbies now play surf_greatriver_xtreme_v4 only.

### P2527 Baseballs stop on grates
- A baseball no longer falls through grates, such as the one at greatriver's spawn.

### P2526 No floating body for Battle Surf spectators
- In Battle Surf a spectator or a knocked-out player no longer shows a body. In third person you could see yourself floating where you were held.
- hitboxes now shows your own boxes in third person.

### P2525 Hard landings make you dizzy
- In Battle Surf a landing that would kill you in Counter-Strike: Source from full health (about 1000 u/s, a drop of roughly 625 units) leaves you dizzy where you land. battle_falldizzy sets the speed; 0 turns it off.

### P2524 A bigger, brighter baseball with a trail
- Baseballs are a fifth bigger and almost fullbright, and a fast one leaves a faint short trail.

### P2523 Battle Surf board and HUD touch-ups
- The TAB board's text now draws at the font's own sizes (some of it looked stretched), with bigger names and title, and a BALL column: the players your baseballs made dizzy.
- The warm-up label sits in the middle of its box, the team picker is compact, and the control hints in the middle of the screen are gone.

### P2505 Battle Surf's river map runs fast with water on
- surf_greatriver_xtreme_v4's water reflected and refracted the whole scene separately for every water surface in view, up to 88 times a frame: 14 to 62 fps on a fast PC. It now shares one capture as other maps' water does: about 500 to 830 fps.
- Maps whose water is made of brush entities no longer draw that water when none of it is on screen. The slower frames were also what made clicks and mouse moves feel late there.

### P2514 The final knockout camera replays the second before it
- At the end of a round the final knockout camera first replays the last second before the knockout, framed side on to the hitter and the player they hit, then shows the knocked-out player as before.
- The camera moves smoothly: it draws up to 60 times a second instead of 30, eases between the replay and the live view, and no longer jumps when a wall comes between it and the player.

### P2513 Missed tosses land where you can pick them up, and two balls a round
- A baseball toss you do not hit now drops where it meets the floor and lands there. Before, it fell on through the floor and was lost under the map. On your screen it drops at once, without a jump.
- Each player now starts a Battle Surf round with two baseballs.

### P2512 Bat and ball hits fit the robot
- Bat and baseball hits now test body parts sized to the drawn robot (its shoulders and arms stuck out of them) and a detection box a little larger than the movement box.
- A dizzy player sitting on the floor is hit where they sit, not where they stood. hitboxes shows the same shapes.

### P2511 A baseball knocks you on, not back
- A baseball that hits you on the ground now drops you where you stand. One that hits you in the air keeps your flight and knocks you on along the ball's path. Before, it hopped you about 30 units back.
- Knocked on in the air, you get your movement back after a moment but stay dizzy, with no swings or tosses, until it wears off, and sit down if you land while dizzy.

### P2510 The final knockout camera shows the bats
- The final knockout camera now draws the bats players hold, their hats and the dizzy birds.
- MSAA does not reach that small camera, so it now draws it at twice the size and shrinks it for smooth edges (hud_battle_inset_aa 1 turns that off).

### P2509 No wall crashes in Battle Surf
- Battle Surf and Bomb Surf no longer throw you into a ragdoll when you hit a wall. Bat knockouts and the bomb blast still do.

### P2508 A Counter-Strike style Battle Surf board
- The TAB board is now compact and sized to your screen (at 1080p it filled it): red on top, blue below, one line a player with their picture, and the round score between the two sides.
- Knocked-out players are darkened with a skull over their picture, on the board and in the bar at the top, which now shows every player's picture beside their side's wins.

### P2507 Hats and baseballs look right
- The Dunce cap is solid again. It was drawn see-through, so it looked inside out and covered a bat held in front of it.
- The Santa hat now tilts with your head when you look up or down. It used to tip the other way.
- A new baseball: solid, lit, with its red seam running all the way round. cl_baseball_style 1 swaps it for a flat cartoon ball drawn like the bat.

### P2506 No save menu in Battle Surf
- In Battle Surf and Bomb Surf the saved-positions menu no longer opens and the save keys do nothing: no darkened screen, no messages and no mouse lag.

### P2504 Bomb hits and whacks follow the swing you see
- Your shown Bomb Surf hit and baseball whack now come from the same swing your bat draws on the click, so a hit is never shown for a swing the server will not make (just after switching weapons, for example).
- In Battle Surf a right-click swing with no ball up now also shows the moment you click.
- cl_predict_swing 0 now also waits for the server before showing your bomb hits and whacks.
- When the server turns down a swing (the bat is taken back), its shown hit or whack goes with it at once instead of flying on for a moment.
- A bomb you have just hit is no longer shown hit a second time by the same swing when it passes close to you.

### P2515 Switching between Vulkan and OpenGL works again
- Switching renderers (vid_renderer and vid_restart) no longer corrupts memory. That corruption crashed the game soon after, in the graphics driver or on the next map.
- After a switch, ragdoll cogs, wires and boards, ramp wear, knife skins, portal rings, map effects (fire, smoke, dust, rain) and player trails come back instead of going missing or showing as pink and black squares.

### P2516 Screenshots on Vulkan no longer freeze the game
- Taking a screenshot on Vulkan froze the game for good. Now it saves the frame you see and writes the file in the background, so it no longer causes a hitch either.

### P2517 The knife is off unless you turn it on
- You no longer take out the knife on every map you join. Turn on "Every map" beside Knife in the weapon workshop to get it back on every map; equipping it yourself works as before.

### P2518 A held load keeps the view still
- While you hold a load key (or the resume count-in runs), the turn keys and r_latewarp no longer move the frozen view.

### P2519 Steadier crash camera
- The ragdoll camera no longer gets stuck in walls or flickers between two shots when the body lands against one. It pulls in close, eases back out and turns toward open space.

### P2520 Turn keys follow host_timescale
- In slow practice the turn keys (+left, +right, look up and down) slow down with host_timescale: at 0.5 they turn half as fast. The mouse is unchanged.

### P2521 No more stretched shapes between objects
- Fixed a drawing bug that could stretch a shape across the screen between two objects, such as the bat in your hand and one on the ground after a crash.

### P2522 The Ice aura covers what you hold and wear
- The Ice aura now also glows around the knife, gun, portal gun, bat, stick or lance in your hand and around crowns, dunce caps and Santa hats.

### P2531 More detailed Christmas snow
- The snow on the ground in Christmas mode now has drifts, ripples and grain up close instead of a flat white wash. Far away it looks as before.

### P2532 Your body reaches for the ramp with a bat in hand
- With a bat, stick or lance in hand (Battle Surf), your body now plants its free hand on the ramp you ride in a fraction of a second, as it does with empty hands. Before, it often took longer than the ride.

### P2540 Bat hits follow the body you see
- Bats, sticks, lances and baseballs now hit players as they are drawn: the glove on the ramp and the lean while surfing, the arms out in the air, the hands on the bat in a swing. The old hitbox stood upright and missed the arms.
- The hitboxes view (hitboxes in the console) draws the new shapes.

### P2541 Smoother with many players
- Other players who are off screen, far away or out of sight are animated less often, which saves frame time on busy servers. Close players still animate every frame. Setting: cl_ragdoll_lod (0 turns it off).

## 0.2.2 2026-12-20

### P2502 Faster sun shadows on Vulkan
- On Vulkan, sun shadows now reuse the map's own shadows from earlier frames instead of drawing them again every frame, as OpenGL does: about 5% less time per frame on bhop_canals, with the same picture.

### P2496 Shadows from things behind you on Vulkan
- On Vulkan, solid props behind you or out of sight (rocks, driftwood, railings) now throw their sun shadows into view, as they do on OpenGL.

### P2503 Fewer first-visit hitches on Vulkan
- Vulkan now prepares the sun shadows of see-through props (leaves, grates) while the map loads, so they no longer cause a short hitch the first time you see them.

### P2498 Baseballs at any ping: your toss and whack show the moment you click
- Your baseball toss now starts the moment you right click, and a well-timed whack flies off the moment the bat meets it, instead of a round trip later. Hitting the timing by eye now works at any ping.
- A whacked ball no longer hits players through walls, and fast surfers can no longer slip through it between two frames.
- Flying balls use a third of the network they did, and a ball can only be picked up where you can reach it.

### P2497 Bomb Surf at any ping: your hit shows at once and counts where you saw it
- When your bat meets the bomb, the crack and the bomb flying off happen at once on your screen, then the server's flight takes over smoothly. Before, you waited a round trip and watched the bomb sit on you first.
- The server now judges your swing against where you saw the bomb, for pings up to about 600 ms (it stopped at 200 ms). In tests at 400 ms a perfectly timed return now always counts, where it used to fail most of the time.
- A bomb that reaches you waits your ping before it goes off, so a swing you made in time still saves you. Serves get the same allowance when your countdown runs out.
- A short bar under the crosshair shows the second after a missed swing during which another swing will not count.

### P2500 Your swing starts the moment you click
- The bat, stick and lance swing on your screen, with their whoosh, the instant you click instead of a round trip later, so on a high ping the bat no longer answers late.
- If the server turns a swing down, your screen takes it back. cl_predict_swing 0 waits for the server as before.

### P2501 Bat hits land where you saw them
- A bat, stick or lance swing now hits players where your screen showed them, not where the server has them a ping later, for pings up to a second.
- Tested at 0 to 500 ping against a player crossing in front of you at 800 units a second: before, every such swing missed; now nearly all hit.
- Surfing fast no longer cancels your swing, the head is hit where the helmet is drawn, and a crouching player's bat is drawn in their hands, not 12 units low.

### P2494 Super hits: your team can whack its own bomb once a turn and set it on fire
- In Bomb Surf the team that sent the bomb can now hit it too, once per flight: a super hit that sets it on fire and sends it off 50% faster.
- When the other team hits it back, the fire goes out and the bomb goes back to its normal speed, speeding up by the usual amount from there.
- The team it is coming for sees FIRE BOMB INCOMING; the player who made the super hit sees SUPER HIT!

### P2495 Hitboxes: see what the bat and the bomb hit
- Type hitboxes in the console (or set hud_hitboxes 1) to draw every player's box and the body parts a bat swing is tested against, on any map.
- Each bat swing shows where the server swept the bat, with a red mark where it hit. Baseball and bomb sizes show too.
- In Bomb Surf it also shows the box the bomb catches a player in and how far your swing reaches, and says why your last swing at the bomb hit or missed.

### P2493 Bomb Surf: the bomb goes where you hit it
- The bomb flies off the way you hit it. If someone on the other team is in that direction, it follows them; if no one is, it keeps going that way for about a second (until it touches a wall) before it hunts the nearest player.
- It turns in smooth curves, sharper only as it closes in or to get round a wall, and your screen draws it along its curve between updates, so its flight looks smooth.
- Swinging on the move no longer knocks it sideways: your speed adds power, but it still goes where you aimed.

### P2492 The stick cracks like a firecracker
- A stick hit is now a sharp, bright firecracker crack with a quick echo instead of a wooden knock. The lance keeps the deep wooden knock.

### P2491 Float colour on Vulkan when you ask for it
- `r_hdr_framebuffer` now works on Vulkan: turn it on and the picture is drawn in high-precision colour, so very bright light can build up before it is brought back into range.

### P2490 Screen-space water on Vulkan
- Screen-space water now works on Vulkan as it does on OpenGL: deep water darkens with depth, and the shore and things around it reflect in the surface, without drawing the scene a second time.
- Vulkan's graphics menu now offers it too. It costs less than the full water, and on Vulkan it runs faster than OpenGL's own screen-space water.

### P2489 The Ice aura glows on Vulkan with anti-aliasing on
- With anti-aliasing (MSAA) on, Vulkan now draws the Ice aura as a soft glow around the wearer, as OpenGL does, instead of the shell copies.

### P2487 Smoother Vulkan around players and moving props
- Vulkan now animates player models, ragdolls, doors and other moving props on the graphics card, as OpenGL does, instead of on the CPU. Busy scenes run smoother, most of all with lots of players around.
- How they look does not change. `vk_gpu_skinning 0` switches back to the old way.

### P2488 A crack for the bat, a whack for the stick
- Bat, stick and lance hits each sound different now: the bat cracks with a metal ting, the stick cracks like wood, and the lance gives a deeper knock. Swings sound a little different for each too.
- The farther out along it you connect, the louder and brighter the hit, so a tip hit (the one that sends them flying) sounds best.

### P2486 Bomb Surf: a homing bomb with wings, a hot potato for bats
- New game mode, Bomb Surf: Battle Surf's teams, rounds and board, played with one winged bomb instead of bat knockouts.
- The bomb hunts the nearest player on the other team, steering round walls, and explodes on whoever it reaches: they crash like a normal crash and are out for the round.
- Swing your bat at it as it reaches you to send it back at the other team. Every hit makes it faster, and its beeps and flashes get quicker with it.
- One player starts each round holding it with 3 seconds to swing. Miss and it explodes on them, then goes to a player on the other team, who gets 3 seconds of their own.
- When the bomb gets someone, whoever hit it last serves the next one. Rounds go on until one team is left, and the team that lost the last round serves first.
- An arrow at the screen's edge points to the bomb, the edges flash red when it is coming for you, and TAB shows the Bomb Surf board.

### P2485 Bat, stick and lance: three separate gifts
- The baseball bat, the wooden stick and the jousting lance are now three items in your inventory, each with its own picture and unlock card. An admin can give or take back each one on its own.
- A Story medal still brings both the stick and the bat, and if you already have the stick you keep the bat. The lance is a gift: click it in your inventory or type lance to draw it.

### P2484 Boosters on KSF's maps push as hard as on KSF
- Booster pads on CS:S maps that were never ported to Momentum (about 260 with boosters, like surf_prosurf_css and KSF's own maps) now push 0.75 percent harder, as on KSF: surf_prosurf_css bonus 4 gives 2015, not 2000.
- On maps ported from CS:S every booster now pushes as on KSF, not only the ones Momentum's tools changed. Maps made for Momentum, like bhop_ceaseless, are unchanged.
- A run you paused on a map whose boosters changed cannot be continued after this update: it is dropped when you come back, as after a speed cap change.

### P2483 Progress lists put the maps you have started first
- In Stats > Progress and the Maps table, a filter such as Stages left now lists first the maps you have already done some of that kind on, the most complete first, then the rest.

### P2482 No instant finish on staged maps whose end sits by the start
- On a staged map a full run now has to reach at least stage 2 before the end counts, so maps like surf_summer, whose end zone is right beside the start, can no longer be finished in a fraction of a second.

### P2481 Crashes at your feet, on corners and under beams
- The crash ragdoll and WASTED / YOU DIED now count a hard hit wherever it lands on you: a ledge at your feet, a beam at head height, the corner of a pillar or a wall end. Before, only a wall straight ahead at chest height counted.
- Landings, walking up stairs, boarding and changing ramps, teleports and light wall scrapes still never crash. Other players' crashes (with Quake models on) use the same test.

### P2479 Smoother first visits on Vulkan
- The first time you play a map on Vulkan, effects the loading screen did not get ready in time no longer freeze the game for a split second: they finish preparing in the background while you play.
- Signs, waterfalls, faded walls, light glows, window skies and the sky itself on maps like surf_tendies, surf_hallow and bhop_canals are now prepared while the map loads.
- With map fog turned off, a map that starts foggy prepares its effects for the clear view you actually see.

### P2478 Boosters on maps ported from CS:S push as hard as on KSF
- The surf_prosurf bonus 4 booster now launches you at the same speed as on KSF: 2015 on top of your speed instead of 2000, measured against the KSF record replays.
- Booster pads like it on other maps ported from CS:S (about 330 maps) also push 0.75 percent harder now, as they do on CS:S servers. Push volumes and maps made for Momentum are unchanged.

### P2477 Tournament: knockout spectate, connecting seats, Ready glow, champion view
- Knocked out of a tournament, you now watch a competitor with the full spectate: smooth, with first person, third person and free camera (SPACE), and the mouse buttons to switch player.
- ESC or !play lets a knocked-out player practise the map as a ghost; !watch goes back to spectating.
- Players still connecting show as connecting on their own seat, instead of an extra spectating row with their name twice.
- Accept seat and Ready glow with a light running round the button while they are waiting for you.
- When a tournament has its champion, the camera circles them in third person until you press SPACE to change the view, and their picture is cut to its frame.

### P2480 Tournament draft timer waits out a service hiccup
- If the tournament service stops answering during the map draft, the pick and ban timer now waits for it instead of running out and choosing a map for the player on turn.

### P2476 Smooth replays of slowed runs
- Replays and videos of runs played with host_timescale below 1 no longer stutter: the rider moves at an even speed instead of lurching every few frames.

### P2475 Leave TAS by loading a save made outside it
- After tas off, loading a save you made outside TAS and slow practice takes you out of TAS straight away; you no longer have to go back to the start zone. Use !r for a timed attempt.
- A load never turns TAS controls or slow motion off by itself, so practising from saves at a slower speed works as before.

### P2474 Surf sounds in replays and videos
- Replays, and videos recorded from them, now play the ramp slide, strafe wind and high-speed air sounds of the run you are watching, also when the video hides the HUD.

### P2473 Select and copy text in the menu chats
- The main menu chat and the tournament room chat work like the in-game chat: drag across lines to highlight text, double click a word, triple click a whole message, and Shift+click to stretch a selection.
- Right-click, Ctrl+C or Ctrl+Insert copies the highlighted text, one line per message with the names, and Copied shows in the corner.
- The tournament room chat scrolls back through the whole room with the mouse wheel or Page Up and Page Down, and a drag past the top or bottom of either chat scrolls it.
- Long words and links in the main menu chat wrap instead of being cut off at the edge, and letters typed while the pointer is over the messages are no longer lost.

### P2472 Ice aura follows the robot
- The Ice aura no longer shows a second, smaller robot that ignores the wearer's pose.
- Where the glow cannot be drawn (Vulkan with anti-aliasing on), the aura's blue shell now hugs the wearer through every move, swing and crash, instead of a white copy.

### P2471 First-person stick in front of everything
- The bat, long stick and lance you hold in first person are no longer drawn behind see-through map parts, sprites, glows and zone boxes. Like a gun, the stick now always shows in front of the world.

### P2470 Sun shadows follow the map's own sun and reach further
- On maps with a baked sun and no shadow settings of their own, such as surf_colin_blaster_69000, sun shadows now fall where the map's sun throws them. Lit walls lose the stray shadow strip along the floor at their foot.
- On those maps sun shadows reach about four times further, so they no longer fade in a short way ahead of you while you surf.

### P2469 Chat commands with a dot, and console commands from chat
- Chat commands also work starting with a dot: .ready works like !ready and /ready, .r like !r, and so on.
- !startpos (or !startmark, !setstart) sets your start mark from chat, and !drop drops your weapon. Both work from a key bound to say too.
- In the chat box, ! (or / or .) followed by one of your console commands or settings runs it, for example !sensitivity 2 or !kill. The lobby's own chat commands still go to the lobby, and words that are not commands are said as normal.

### P2468 All GoldSrc maps in GoldSrc 250fps and CS 1.6, and every Momentum Ahop map
- GoldSrc 250fps and Counter-Strike 1.6 now start on a new All mode: every GoldSrc map (Half-Life, AG and CS 1.6) is listed beside the Source ones, your own imported GoldSrc maps included.
- GoldSrc maps are filed by name as well as by kind: surf and slide maps under Surf, hop and bunny maps under Bhop, kz, climb and kreedz maps under Climb/KZ. A map can be under more than one.
- In those two gamemodes, a GoldSrc map that no lobby can host now starts a local game instead of doing nothing. It uses your sv_goldsrcprofile movement: 250fps unless you set it to cs16 in the console.
- Ahop lists every map Momentum shows in its Ahop Ranked, Unranked and Beta tabs that runs here: 98 maps instead of 4, all playable on the Ahop lobbies. This part is live already.
- The GoldSrc lobbies now host all 1,308 GoldSrc maps, not only the 291 that need no Half-Life or CS 1.6 files. Also live already.
### P2467 Battle Surf: red against blue with bats and baseballs
- New game mode, Battle Surf: pick Red or Blue, everyone carries a bat, and the two teams start on opposite sides of the map.
- Each round starts with 3 seconds frozen at your spawn, then 5 minutes to surf and swing. One bat hit knocks a player out with a ragdoll; the last team standing wins, or the team with more players left when time runs out.
- Knocked out, you watch the player who hit you from behind, the camera slowly circling. Move the mouse to look, Mouse1 and Mouse2 pick another player, and Space changes the camera mode, which stops the circling.
- Baseballs: right click tosses one up from your other hand, and a left click timed as it drops whacks it forward. A player it hits is dizzy for 3 seconds, sat cross-legged with spinning eyes and birds round their head, and cannot move or swing.
- Everyone starts a round with one baseball and more lie around the map; a whacked ball also presses any button it hits.
- TAB shows the battle board: both teams side by side with knockouts, deaths and ping, the round time, rounds left and the map's time. Knocked-out players are darkened; right click for the mouse, then click a player to watch them, or Mute.
- The winner of each round is announced, then the round's final knockout plays in a small camera. Join a side with !red, !blue, !auto or !spectate, or with the team menu (!team, keys 1 to 4).
- The map vote and its hour work as on every lobby; a Battle Surf lobby runs all the time, and surf_greatriver_xtreme_v4 plays Battle Surf on any lobby that goes to it.

## 0.2.1 2026-12-19

### P2466 Portal gun sharing and smoother portals
- Sharing portals works with either portal gun, before you have placed any portals, and with a player who holds a portal gun too: on updated servers they keep their own portals as well.
- A portal share now lasts through deaths, respawns and loading saves, and a new share replaces an old one instead of being refused. An offer nobody answered can be sent again after 15 seconds.
- Portals shot low on a wall now line up with the floor, so walking through no longer drops you a step halfway, and walking back no longer throws you out of the portal.
- Another player's portal gun no longer shows a second, lagging copy beside them.
- The seam across a body stepping through a gun portal is closed.

### P2462 Teleport gates in step with the lobby
- Teleport gates that switch on while you stand in them, as on surf_lodypreview, surf_prime_time_r3vamp and surf_industries, no longer send you through a step early and pull you back.
- Movement mismatch reports now count how many were caught, sent and stored, so reports that go missing can be found.

### P2465 Reset graphics to defaults
- The Graphics panel (X in game) and Settings > Graphics have a Reset all button. Click it twice to put every graphics setting back to what a fresh install starts with.
- In the Graphics panel, a dot marks each setting that is off its default, and hovering a setting shows its default. gfx_menu defaults lists the changed ones in the console.

### P2464 Bat in hand
- The bat and long stick rest out over Ragdoll Man's right shoulder instead of poking into his head, and stay clear of it through the whole swing and back.
- A hit kicks harder the farther out along the bat, stick or lance it lands. A tip hit with the long stick or lance sends you much farther than one near the hands.
- Bats, sticks and lances bounce with each step, lag a little behind quick turns and dip when you land, in first and third person.
- When someone holding one crashes or gets hit, it flies out of their hands and tumbles on its own.
- On a ramp, Ragdoll Man braces against it with one hand, keeps the bat in the other and swings one-handed.

### P2463 Your shadow on Vulkan
- On Vulkan, you, other players, ragdolls and moving props such as doors, fences and winches now cast sun shadows on Source maps, as they do on OpenGL.

### P2461 Your faster TAS run takes the TAS board
- If you have a slowed lobby run and an uploaded TAS run on the same course, the TAS leaderboard now shows whichever is faster, as long as its replay plays. Take the upload down and your lobby run comes back.

### P2460 Faster glass and ice on Vulkan
- On Vulkan, glass, ice and waterfalls that bend the view behind them now cost much less to draw. surf_boreas, surf_pantheon and surf_tensor2 run smoother with fewer dips, and look exactly the same.

### P2459 Slowed lobby runs keep their replay
- Runs you finish on a lobby with host_timescale below 1 go on the TAS leaderboard with their replay, so you can click them to watch. Your earlier slowed runs get theirs too.

### P2458 Tree shadows on Vulkan
- On Vulkan, trees, bushes and see-through props now cast sun shadows through their leaves and gaps, including trees just out of view or high above you. bhop_canals now looks much closer to OpenGL.

### P2457 Batter up
- Ragdoll Man now rests the bat and long stick on his right shoulder, like a batter waiting for the pitch, in first and third person.
- The swing is a proper baseball swing: a short coil, the barrel whipping round level through the hit, then a follow-through over the other shoulder. Right click switches shoulders first.
- The bat and long stick are a little shorter. Swings take slightly longer between hits.

### P2456 Smoother first visits on busy maps
- Large solid props now get their collision shapes ready while the map loads instead of the first time you reach them. This removes a hitch of over 30 ms late in the bhop_canals route, in both renderers.

### P2455 Complete movement reports and fewer snap-backs
- Automatic movement mismatch reports now carry your game's full prediction history, so the snap-backs you report can be traced. They still send only with your online consent, and turning reports off cancels one in progress.
- Maps with many filtered teleports, such as surf_lt_unicorn, now predict them on your side instead of leaving every filtered teleport to the server.
- Lobbies resend your own position with every update, so one lost packet right after a reset, save load or teleport can no longer leave you a step behind.
- GoldSrc movement now applies the lobby's speed cap at the start of each move the same way the lobby does, avoiding big corrections at extreme speed.

### P2454 Monolith bonus 4 launch height
- Walking onto the start booster on surf_monolith bonus 4 now sends you about 15 units higher, matching the KSF runs. Horizontal exit speed stays at 1662.

### P2453 Steadier slow practice and lobby replays
- The slow-motion camera follows movement ticks instead of speeding up and slowing down with packet arrivals. Loading a save locks the camera to the saved spot until movement resumes.
- Finished slow runs from recording-enabled lobbies now download to Local under the TAS filter. You can watch them without adding a ranked time or a TAS upload.

### P2452 Smoother jumps and landings
- On detailed maps, crossing onto a new surface could cause a frame hitch when the game chose a footstep sound. The game now checks nearby surfaces and skips that work entirely for snow sounds.

### P2451 Down for the count
- A bat, stick or lance hit now throws sparks where it connects. Nearby players see you tumble, and your crash camera follows you to the ground.
- Move the mouse to look around. Press a key or click to get back up. Another hit can't restart your crash while you're down. Your usual crash camera settings still apply.

### P2450 Enter a Steam code without starting over
- Already have a 12-character code? Press F5 in the Link Steam box or click the code button while waiting for your browser. For a four-digit number, wait for your Steam name and type it there.
- Choosing Steam sign-in after Not now brings the prompt back. You can also reopen it from Player > Link Steam in an official lobby.

### P2449 Put your shoulders into it
- Ragdoll Man now grips the bat and long stick with both hands, winds up over the shoulder and steps into a wider stance. The admin lance has a low, braced grip of its own.

### P2448 Lighter Christmas snow
- Snowy floors, trees and falling flakes stay on for Christmas. Colin Blaster now uses the same effects as other maps, without extra snow caps or forced mist.
- Deep snow and footprints at starts are optional. New profiles start with them off. Turn them on before loading a map; nearby snow builds gradually and can be reused on return.
- Lower flake density now draws fewer triangles. Setting density or opacity to zero skips the Christmas snowfield entirely.

### P2447 Swing for the fences
- Your wooden stick unlock also gives you a baseball bat. Type bat for a short, hard swing or stick for the longer reach. The admin stick is now a shorter jousting lance.
- The swing itself connects. Left and right click send the ragdoll in opposite directions. Nearby players hear the whoosh and a ringing crack on contact. Nobody takes damage or loses speed, and timed runs stay protected.

### P2446 Smoother runs on busy maps
- Vulkan prepares more effects while loading, skips empty scenery batches and draws missing branch shadows on some trees.
- Returning to an area can reuse collision shapes for large props. Falling snow also skips repeat visibility checks without thinning the flakes.

### P2445 A wooden stick for your inventory
- Earn your first Story medal to unlock the wooden stick in lobbies. Previous medals count too. You can also receive it as a gift.
- Type stick to draw it, swing with either mouse button and type drop to put it away. You can still practise with it on a local map without an account.

## 0.2.0 2026-12-18

### P2444 A little sparkle on Home
- Look for fireworks on milestone releases and a light snowfall on Home and the download page from 1 December to 7 January. Turn off Home celebrations in Christmas settings for a quiet menu.

### P2443 Film your run from any angle
- In third person, type freecam to orbit your player with the mouse without turning them. Type it again to go back to the chase camera. Use chase_back to frame a wider shot.

### P2442 Round snowflakes by default
- Falling snow stays round by default. Turn on Snow streaks in Christmas settings if you prefer trails. Vulkan now follows the same streak and recording settings as OpenGL.

### P2441 Replay cameras, turn speeds and sticks
- Watching a replay? Space cycles first person, third person and noclip. Hold right click to look around. Fly with movement keys in noclip, even while paused. Enter plays or pauses.
- The replay bar has separate play, camera and info buttons. Click the speed to reset it to 1x. Long names no longer crowd the controls.
- Bind shows estimated turn speed in degrees per second. Steady means a consistent turn without recorded key data. Mouse movement can affect the estimate.
- Story and Events keep the live player count clear of the tabs.
- Type stick and swing with either mouse button. Hits show a ragdoll to nearby viewers without moving or hurting the player. Timed runs are protected. The host or an authorized admin can use adminstick for twice the reach.

### P2440 Search Settings before joining a map

- Open Settings and press Tab or click the search box. Try `jump`, `shadow`, `xmas` or a console variable name, then change the setting right there. Esc clears the search.
- Key bindings lets you replace a key, add another with +, or right-click to clear one. Adjust turn speed under Controls.
- Graphics and Christmas now have their own sections. Set up effects, snow and decorations before you load a map. Your in-game menus use the same settings.

### P2439 Walking through portals

- Land on the edge of a cube and your robot stays planted instead of falling in place or reaching for the floor below.
- A tight quarter-turn doorway now fits you through as you turn, without a separate sideways shove.
- Watch a player step through a wall portal and see the same moving body on both sides. The chase camera follows through instead of switching to first person at the wall.
- Solid wall portals have a flat floor, ceiling and sides. Walking out into midair no longer starts with a dip onto the curved rim. Use portalgun_floor 0 for the old eject mode.

## 0.1.99 2026-12-17

### P2438 Portal edges and first-person legs

- Walk into a quarter-turn doorway near its edge and the game can move you sideways just enough to fit, provided the way is clear.
- Wall portals from the practice gun now have a ledge and solid sides. Use portalgun_floor 0 to slide out instead, or portalgun_floor 1 to restore the ledge.
- Look down in first person to see your robot's legs walk and crouch. Use cl_legs 0 to hide them.
- Distant rooms and props stay visible through more linked doorways. Your robot is less likely to disappear into a wall when you look back through your portals.

### P2437 Snow streaks and video motion blur

- OpenGL: set r_snow_streaks 0 to keep the falling snow but turn off the trails. Set it to 1 to bring back your usual streak length.
- Record replay as video now has a Snow streaks (GL) option. Auto removes the extra trails when motion blur blends subframes. Off always removes them from recordings. As set uses your normal play setting.

### P2435 Portal doorways, cubes and ceiling lights

- Walking along the edge of a linked doorway no longer puts your shoulder inside the wall. You can also slide off the rim of a wall portal without getting stuck.
- Cubes use the matching paint and glowing rings when both Portal games are mounted. Glass ceiling lights stay in their frames as you turn.
- On maps with linked doorways, use the previous build to load older movement saves. Other maps keep their movement version.

### P2434 Smoother Vulkan runs on snowy maps

- Vulkan reuses upload buffers as you move through snow. This cuts short freezes on maps such as bhop_canals without reducing snow or shadow quality.

### P2433 Story and Events group times

- Fill Bronze with nofail, Silver with Group 6 and Gold with Group 4. Pick other groups or enter custom times before publishing.
- The admin website can edit chapter maps, medal rules and trophy requirements alongside the in-game editor.

### P2431 Stand on sideways doorways

- Walking through a doorway rotated onto its side no longer drops your feet through the bottom edge. If there isn't room to land, you stop on the near side.
- Old movement saves on maps with these sideways doors need the previous version to load. Other maps keep their movement.
- Fixed one more way a cached cube from the previous map could cause a sideways shake.

### P2430 Steadier jumps beside cubes

- Fixed a sideways shake when jumping beside a cube on maps that use both Portal games. You and the server now use the same size cube when both games are mounted.

### P2429 Follow Story and Events on the leaderboard

- Explore chapters, see which medals each map offers and find out how many trophies you need for the next unlock.
- Choose a public player to see finishes and missing medals. The browser remembers your pick while you look at other players.
- On larger screens the catalogue editor keeps controls closer together and shows bigger map thumbnails.

### P2428 A clear view at the threshold

- The room on the other side stays visible as you move right up to the opening, even when looking across it at an angle.

### P2427 See through open doors

- Fixed linked portals that looked empty or black from some parts of the room.

### P2426 See when your game needs an update

- If you're running an older version, Map Info shows your version in red, the newer version beside it and how to update.

### P2425 Cleaner Maps, Story and Event screens

- Removed duplicate titles. Players requests standings on the first visit, and ranking choices wrap before the chat panel.
- Maps filters use underlined text and a consistent label size. Set ui_maps_switches 1 for sliding dots and toggles, or 0 to switch back.
- Library now says All and includes matching GoldSrc maps alongside Momentum and CS:S.

### P2424 Sort your inventory and bank spare gear

- Drag items to arrange two inventory pages. Hold over a page number to switch while dragging. Show the bank underneath to put things away. The game remembers your layout on this computer.
- Click to equip in a lobby. Try the new pyramid cap on page two, or wear the paper party hat with its simpler hand-drawn edge.
- Ice outlines follow angled poses more closely and fade away in the distance.

### P2423 Story and Events catalogue editor

- Editors can jump to a chapter, search maps with thumbnails, fill a reserved slot and review medal changes before publishing.
- Preview trophy requirements and chapter rewards. Unlock changes and bulk medal edits now have separate controls.
- Fixed a crash when a developer opened the Players tab.

### P2422 Restore crash views when leaving third person

- firstperson now returns to Auto and leaves the current crash view without disabling future ones.
- If an older client saved Always first, type firstperson once or choose Auto under Settings > Ragdoll > Crashes > Camera. Choose Always first to keep crash views off.

### P2420 Keep your aim through portals

- Looking up as you cross a portal no longer snaps your view straight down. Small mouse turns near north also keep their direction.

## 0.1.98 2026-12-17

### P2419 Robot weapon handling

- The Scout sits against the shoulder. Portal props rest lower in both hands. Pistols and knives are brighter, with a more relaxed bend at the elbow.
- Right-clicking with the USP now shows the robot fitting or removing the silencer when you have the matching models installed.
- Knife slashes and stabs have different movements. Surface hits leave short cuts instead of robot sparks.

### P2418 Robot arms and two-handed poses

- Robots now raise and lower their whole arm. The pose eases to a stop near the limits without restricting where you can look.
- Portal props sit upright and closer to the chest. The Scout rests on the forward hand.
- The robot and first-person view now use the same mounted CS:S muzzle sprite.

### P2417 Spray cans and the Beta House

- Start with Red. Open Story chapters 2 to 7 for Green, Blue, Cyan, Magenta, Yellow and Black. Chapter 9 adds Rainbow, which changes colour as you spray.
- Earn a medal in Events for Mint. Open Events chapters 2, 3 and 4 for Sky, Lilac and Peach. Previous progress counts.
- Pick a can in Player > Inventory instead of choosing a paint colour or rolling a random one. Your cans never run out. Size, opacity, spray rate and saved layouts still work.
- Story chapter 8 unlocks the original Beta House. Equip it in Inventory and hit a wall with crashes on to bounce in one piece. Unequip it to return to your usual model.

### P2416 Shoulder view and surface effects

- Adjust the live chase camera with chase_back, chase_right, chase_up and chase_down. The camera still stops at walls.
- Robots hold the Scout farther to the right and keep their hands in front of the torso while looking down. Rapid changes of strafe direction now take shorter steps.
- Impacts use the surface you hit, with dust, chips, sparks, cracks and sounds from mounted content. Set cl_weapon_impacts to 0 to turn off new visual effects.

### P2414 Find a time and see who is ahead

- Tabs and filters underline the selected option. Buttons have smaller corners. Sliding switches keep their round tracks.
- Open P > Stats > Progress in a lobby. Check missing stages and bonuses, open a course board and press Esc to return to the same list.
- Search a board, jump to a rank or find your time. Compare gaps to the leader, your best or another runner and see how much faster you need to go to move up.
- On the website, select a player to follow their best across courses. Star players to filter the loaded results. In game, Friends shows mutual friends in the loaded rows.

### P2413 Robot turns and footwork

- Look around and your robot turns its head and shoulders first. Look farther and it shifts its weight, steps around and plants each boot in turn.
- Robots angle their hips into diagonals, open their stance for sidesteps and lean back as they backpedal. The upper body follows your aim.

### P2412 Ghost flight and robot gear

- Ghosts trail their arms and tails as you fly, then settle into a breathing idle.
- Robots carry your equipped weapon. The left glove can still skim a ramp, even with the Scout or a portal gun.
- Watch other players swing, fire and reload, with positional sounds, flashes and impact sparks. Try weapon_reload with a pistol or Scout for a cosmetic reload.

### P2411 Find your next course

- Open Maps > List or the website leaderboard to compare finishers, records and personal bests. Pick a progress strip to open a main, stage or bonus leaderboard.
- Profile > Progress shows your clean World of Surf times. Filter for missing mains, stages or bonuses. One left finds maps you started that need just one more time. Checkpoints are not separate courses.
- Choose Auto, Web or Wide for Maps and profiles. If the wider table needs the space, Friends and chat stay available on Lobbies. Cards and Auto remain the defaults.

### P2410 Robot oil and ramp sparks

- Robot crashes now leave dark oil by default. In Ragdoll > Effects, adjust Oil thickness, turn spills off or bring back the occasional blue and green coolant.
- The ramp hand braces against the slope instead of spinning. Crouching keeps the hand and boot closer to the ramp, and each contact can throw bright sparks.
- Noclip robots keep their tails but stay solid. Only ghost mode uses the ghost fade.

### P2409 Play surf_lodypreview side by side

- Everyone on the same server gets their own lift, puzzle doors, portal flash, boiler and train timing. Restarting no longer changes somebody else's puzzle.
- Spectate a friend to see their puzzle, then return to your own. Private rooms require separate game connections, not split screen.

### P2407 Find a mapper's maps and browse friends and history

- Search Maps by map name or mapper, including co-creators. In Default, search across Surf, Bhop and Climb/KZ or choose one mode. Clear the search to return to your usual mode.
- Pick Staged or Linear under Map type. Any includes maps whose type is unknown.
- Open Friends beside Full stats on the main menu or from your own profile. Names and actions like Join and Message underline when you hover.
- Recent maps and records now use one line per entry. Scroll, filter by Surf or Bhop and click headings to sort the current page. Click a row for its leaderboard. Play and Demo are separate links.

### P2406 Automatic missing texture reports

- The game saves a local report in ftesurf/data/missing when a Source map has missing content. No console command needed. A clean reload clears the old report for that map.

### P2405 Smoother robot steps, ramp sparks and flying ghosts

- Robots keep their feet planted without bouncing on hills. They lean into surf ramps and leave small sparks that pick up with speed. Set Sparks to zero to turn them off.
- Stand still and your robot might glance around, scratch a shoulder or brush off a boot.
- In third person the ghost tail follows the flying camera, not the runner. Noclip robots get a tail too. During a timed run, noclip now sends you into ghost mode instead. Press it again to return. The clock and runner keep going.

### P2404 Moving puzzles on surf_lodypreview

- The starting lift carries you down and back. The portal room now flashes on cue instead of staying washed out.
- Puzzle doors move, train resets follow the trains, and crossing a trip beam resets you instead of everyone in the room.

### P2403 Bloom follows the map

- Bright surfaces now glow more like Counter-Strike: Source. Bloom follows map triggers, fades between strengths and stays off on Source maps without HDR lighting.
- Choose Default, Off, Half or Full under Graphics > Bloom. Your existing bloom setting is kept.

### P2402 Softer reflections on surf_olivia

- Marble ramps on surf_olivia and other maps with the same lighting mismatch now keep a softer sheen instead of looking like mirrors. Other reflections keep their original strength.

### P2401 Clearer zone outlines

- Translucent scenery like the teal sky on surf_1998 no longer washes out zone outlines. Solid walls still hide them unless you turn on zone_xray.

### P2400 Clearer missing texture warnings

- Missing games and textures now fit on one floating line. Type assets report in the console for details about the current map, including which packs loaded and which files were not found.
- Fixed missing materials on surf_olivia, ahop_outlands and surf_vertigo. Sharing a folder name with a game no longer makes the warning suggest you need that game.

### P2399 Robot footing, sinking wrecks and a ghost tail

- Robots plant their boots on sloping ground and pull both heels in for duck jumps. This only changes how they look, not how you move.
- Wrecks show Xs or a broken zig-zag, never blinking eyes. Drop one into water to see it splash and sink slowly.
- Type ghost and look back. Your robot floats with a waving tail instead of legs. Use ghost_alpha to adjust the fade.

## 0.1.97 2026-12-16

### P2397 Recent history reconnects automatically

- If the server isn't ready, Recent records and profile history show when they'll try again. Leave the list open and it will retry on the same page with your filter intact.

### P2396 Sharper Recent records text

- Recent records on the home screen and Recent maps and Records in profiles now draw their text crisply instead of stretched and blocky.

## 0.1.96 2026-12-16

### P2395 Find the map you played last night

- Open a profile's Recent maps for linked lobby play, including unfinished maps. Records lists current World of Surf personal bests newest first, with a world records filter.
- Switch Public lobbies to Recent records. Pick a player for their profile, play a map or watch an available demo.
- Profiles show completion percentages by tier and for Surf, Bhop and All. Maps puts Sort beside Gamemode when there is room.
- Switching leaderboard games clears unsupported modes. CS:S has directions, World of Surf has Segmented and TAS, and Momentum shows normal times.

### P2394 Shadows and bloom on by default in OpenGL

- OpenGL now draws real-time sun and prop shadows and bloom by default, as Vulkan does. Turn shadows off in Graphics > Shadows, or use r_shadows 0 and r_bloom 0.
- If your saved settings had bloom off, it comes back on once. Set r_bloom 0 again to keep it off.

### P2393 Fire, dust and your race ghost in Vulkan

- Vulkan now draws fire flames, smoke, steam, floating dust, falling snow and your race ghost the same way OpenGL does. The Christmas colour grade also works in Vulkan on maps without their own colour grading.

### P2392 No freeze at your first look at water in Vulkan

- Loading in Vulkan now also prepares water reflections and refraction, using up to eight CPU threads, so the game no longer freezes for up to a second when you first see water. vk_source_world_warm_threads sets the thread count.

### P2388 Fewer first-look stutters in Vulkan

- Loading in Vulkan now also prepares foggy areas and sunlit surfaces, so your first look around a map stutters less. A map's first load can take a few seconds longer. Set vk_source_world_warm to 0 to turn this off.

### P2387 Sunlight stays outside in Vulkan

- Vulkan sunlight no longer shines through a wall behind you while its texture is still loading, and animated walls now block the sun.

### P2385 Balance in the air

- Ragdoll Man lifts his knees on takeoff, swings his arms for balance as you strafe and bends into the landing. After a wreck settles, look for a spark or two from the joints and a last flicker in the eyes.

### P2384 Steps and falls

- Ragdoll Man takes longer, wider steps without changing your speed. He plants each foot, swings his arms evenly on diagonals and eases into a crouch. Each hand can brace against a wall on its own. At rest he breathes and blinks.
- Turn on Fail ragdoll to watch the fall and landing when a trigger sends you back to the start. Forced first person still skips the camera switch.

### P2382 Ragdoll Man braces for impact

- Ragdoll Man is now the default on new installs. Each player gets a random chest emblem, round eyes, a real crouch walk and a stride that follows their direction. Look up or down to tilt the head and torso, or walk into a wall to brace against it.
- Crashing robots try to protect themselves and catch ledges or nearby bodies. Hard landings can knock off more parts. Listen for metal impacts and electrical snaps, and look for gears, wires, circuit boards, oil and coolant.
- The crash camera eases out from first person. Other players' live bodies stay hidden for two seconds when they crash. Ragdolls now collide with more solid surfaces, including skybox walls.

## 0.1.95 2026-12-15

### P2381 Choose whether to prepare shaders while loading

- Settings > Performance now shows how long the last shader warm-up took. Leave it on to reduce first-use stutter, or turn it off for shorter loads. The console switch is r_glsl_warm 0. Use 1 to turn it back on.
- The loading screen now tells you when it is preparing shaders or Vulkan pipelines. OpenGL also shows how many shaders it has built and how long it has spent.

### P2380 Softer reflections on Vulkan

- Maps without baked reflections no longer show the full brightness of the sky on shiny surfaces. Try the tiled walls on Fruits.
- On Vulkan, use r_lightmap 1 to check baked lighting or 2 to see individual lightmap squares. Use 0 to return to normal.

### P2379 Electrical arcs on broken limbs

- Brief blue arcs and sparks connect Ragdoll Man to the parts that fly off. Set Limb electricity in Settings > Ragdoll > Effects to change the duration or turn it off.

### P2378 Smoother first runs on Canals

- OpenGL prepares more of the shaders used on Canals before you start. The first load can take several seconds longer, but there are fewer freezes as you reach new rooms.

### P2377 Snow underfoot on Vulkan

- Falling snow now checks for roofs as you move. Flakes glint and streak when you turn or pick up speed.
- In Christmas mode, you can leave tracks in deep snow at supported starts. Toggle Deep snow at starts to compare.

### P2376 Sharper players and closer cogs

- Ragdoll Man and the Quake player keep their pixelated look up close and use anisotropic filtering at an angle. Choose Smooth or Pixel sharp in Settings > Ragdoll > Player, then run vid_reload.
- Cogs and sparks come from the joints that break. The cogs are bigger, move more slowly and settle nearby as they fade.
- Fixed a case where a ragdoll's feet poked through the wall on Kitsune. You still get the forward throw.

### P2375 LateWarp in Graphics

- Open Graphics > LateWarp or type hud_gfx latewarp. Try Late look to update your view just before each frame goes out. Presenter also follows movement between frames on Wayland. OpenGL only. Mode changes during a recorded run apply next run.
- LateWarp no longer limits how far you can turn or move between frames. Try Overscan if the edges stretch on fast turns. You can also adjust Sync wait, the depth grid and how the viewmodel follows your turns.
- Presenter cap can leave 10 or 20 FPS below refresh when Adaptive Sync is detected. At 360 Hz, Hz - 20 targets 340 FPS. Your saved game cap stays unchanged.

### P2374 Ground snow in Vulkan

- Christmas mode now adds snow to eligible floors and terrain on Source maps in Vulkan. Adjust it with r_xmas_floor from 0 to 1. Snow that deforms underfoot still requires OpenGL.

### P2373 Faster water in Vulkan

- Moving past water can now reuse reflections and underwater views instead of redrawing both every frame. Distant water also skips an extra draw when the map no longer needs it.

### P2372 Ragdoll settings and breakaway parts

- Open Settings > Ragdoll or type hud_ragdoll. Pick a player, set up the crash camera and tune effects and physics. The new cl_ragdoll_ names work alongside your old binds.
- Ragdoll Man flashes lightning eyes on small wall hits and X eyes on a wipeout. Cogs and sparks fly out instead of blood. Set how many, how long they fade and how hard a hit knocks parts loose.
- Wall crashes carry some of your incoming speed into the tumble. Turn Forward throw to zero for the old bounce. You can keep Santa hats and crowns on the body or let them fly off.

### P2371 AMD FSR upscaling on Vulkan
- The Upscaler setting (AMD FSR 1) now works on the Vulkan renderer too, the same as on OpenGL.

### P2370 Larger player preview

- The player appears a little larger in Customize so you can see the colours and details more easily.

### P2369 Fewer stutters in winter

- With Christmas effects on, OpenGL now prepares shaders for the winter haze while the map loads. This cuts first-run stutters on maps such as Fairy and Pantheon.

### P2367 Ragdoll Man

- Try Settings > Controls > Player models > Ragdoll Man for wall-crash tumbles without Quake. Pick Breaker, Pulse or Impact paint. Everyone keeps their own Body and Belt colours.
- Already using Quake? If its player can't load, Ragdoll Man steps in. Choose Stock to go back to the original look.

### P2366 Steadier indoor shadows in Vulkan

- Fixed sunlight coming through solid walls as you move or turn in maps such as bhop_canals. Walls outside your view can now block the sun at every shadow distance.

### P2365 AMD FSR upscaling for lower render scales
- Render scale now goes below 1x (0.5x to 0.77x, the FSR presets) for more frames per second. The smaller picture is upscaled with AMD FSR 1, which keeps edges sharp, instead of a blurry stretch.
- New Upscaler setting next to Render scale (Settings > Graphics > Performance): AMD FSR 1 or Bilinear. r_upscale_sharpen sets how much it sharpens (0 to 1).

### P2364 Map route checks now apply to finish zones
- End, stage and checkpoint zones now follow the map's own route checks, as on the original servers. Skipping part of a route, such as flying from ramp 2 straight to the end of a surf_monolith bonus, no longer counts as a finish.
- If you reach an end zone that way, the game tells you it did not count.
- The zone editor now keeps these route checks when it saves a zone file.

### P2363 Fewer first-run freezes in Vulkan

- Vulkan now prepares common Source map materials during loading, so entering a new area is less likely to freeze your run. Maps can take a little longer to load. Set vk_source_world_warm to 0 to turn this off.

### P2362 Less work for lighting and shadows in OpenGL
- OpenGL no longer sends the same lighting and shadow data twice on drivers that accept both names for it. Shadow detail and lighting settings are unchanged.

### P2361 Faster snow updates while moving
- Reduced the work needed to check where snow can fall as you cross the map. The number of flakes and the weather settings are unchanged.

### P2360 Faster light fades
- Maps with lots of glowing lights now spend less CPU time updating their brightness. The lights still fade at the same speed.

### P2359 Faster falling snow in OpenGL
- Reduced the time spent updating falling snow as you move through a map, without reducing the number of flakes.

### P2358 Smoother starts in the snow
- Reduced first-visit stutters as falling snow and snow-covered floors come into view in OpenGL.

### P2357 More detail in frame-time reports
- r_frametime_dump now shows your longest frame and how many frames took more than 8, 16, 33, 50 or 100 milliseconds.

### P2356 Faster OpenGL rendering
- Improved frame rates on maps such as bhop_canals by skipping empty groups of map surfaces, without reducing detail.

### P2355 Views through multiple portals
- Fixed a problem that could leave the wrong map surfaces in a view after looking through several portals.

### P2354 Smoother first visits to Lovetunnel
- Reduced first-visit stutters on surf_lovetunnel in OpenGL by preparing more shaders while the map loads.

### P2353 Reflections on rotated glass
- Fixed a visibility error that could make rotated glass show the wrong part of a map in OpenGL.

### P2352 Smoother tournament text
- Round announcements, countdowns and other centre-screen tournament text have smoother edges, without changing your HUD filtering preference.

### P2351 Steadier hats
- Santa hats and paper crowns follow the animated head more closely when other players move or crouch.

### P2350 Follow a player's time
- Click a profile result to highlight that player's time on the leaderboard. Esc returns to the profile, then to the screen you came from.

### P2349 Two ways to play ahop_coast
- Choose Ahop for accelerated back hopping or Bhop for the regular course. Each has its own times and leaderboard.

### P2348 Change your map vote
- Picked the wrong map? Press 0, then the new number. RTV and end-of-map ballots stay open until the countdown ends. Only your last pick counts.

## 0.1.94 2026-12-14

### P2347 Smoother Vulkan rendering

- Vulkan can draw busy maps faster, especially on dedicated graphics cards. On Linux with NVIDIA and Wayland, the game also spends less time waiting between frames when tearing is enabled.

### P2346 No black screen at the end of a lobby load

- When you join a lobby or it changes maps, the loading screen now stays up while the game prepares the first frame.

### P2345 Zone packs for different timers

- Choose separate Shavit-Surf-Timer and stock bhoptimer downloads. The website explains how each timer handles checkpoints and includes an add-on for maps missing from wrldspawn's zone list.

### P2344 More textures for Momentum maps

- Maps can now find missing materials in Portal 2 updates and DLCs, Momentum custom content, Hammer, and TF2 and CS:S download folders. This also works when the map's list of required games is incomplete.

### P2343 Zone downloads

- Find surf and bhop zones on the website by map, tier or timer. Download a single map or the complete collection. Shavit conversions are marked separately for testing.

### P2341 Textures on new Source maps

- New maps can use textures from installed copies of Team Fortress 2, CS:GO Legacy, Portal and Portal 2 without waiting for a map list update. Materials packed into the map still take priority over those games.

### P2340 Switching input devices

- Windows can pick up a precision touchpad you connect after starting the game. Switching away and back no longer causes the input log to miss a fresh key press.
- On Linux X11, disconnecting a mouse no longer leaves software pointer movement blocked by that mouse.

### P2339 Watch a run while the map loads

- The website can show the 3D level before its textures and props finish loading. Playback and seeking carry over from the route preview.
- Map content lists missing files, which games can help, and what is already connected. Missing textures use World of Surf colours and replacement patterns where available.

### P2338 More reliable lobby replays

- Your replay is ready to download sooner after a long run. Fixed missing copies on long map names and stopped incomplete copies from appearing in your history.

### P2337 No rain during Christmas

- Maps like surf_tensor2 stop raining while Christmas is active, whether you turn it on yourself or let it follow the calendar.

### P2336 Snow tracks in replay videos

- The runner now leaves tracks in deep snow when you watch a replay or record it as a video. Each recording starts with fresh snow.

### P2335 Source ragdolls can bend

- Map ragdolls such as Arlene on bhop_canals can bend at the elbows, knees and other joints instead of falling as one stiff body.

### P2334 Watch someone zone a map

- In a lobby you can see another player's draft box or polygon as they place it, adjust its height or drag it. This works while playing or spectating. The outline is a preview, not a new timer zone.

### P2333 Change course at a start zone

- Going through a map portal into another bonus or the main start now picks that course. You can also stop on the ground in its start. Flying through a bonus on the main route does not cancel your run.

### P2332 Faster Story and Event trophies

- The Home, Story and Event screens show progress as you finish, then confirm it with the board. Stage finishes and challenges that require visiting a spot also refresh the totals.

### P2331 Less pop-in when loading saves

- The server now prepares doors, moving brushes and other entities near your selected save before you load it, even when it is across the map.

### P2330 Recording progress

- Offscreen recording shows video time, replay progress and an estimate of the render time left. For native demos with no known duration, progress is based on the share of the demo file played.
- Fixed playback speed drifting during video export with motion blur, especially towards the end of long runs.

## 0.1.93 2026-12-14

### P2329 See only the lighting

- r_lightmap 1 now works on Source maps: every wall and floor is drawn white under its lightmap. r_lightmap 2 shows the same with each lightmap pixel as a sharp block. It works on the lobbies too.

### P2328 Add friends from a profile

- Viewing another player's profile in the main menu now has an Add friend button. On a lobby the request goes through the lobby; from the main menu it needs the next server update.
- In a lobby the player card's Stats page is now taller, so your runs list is no longer cut off.

### P2327 Tournament polish

- The countdown, GO, round, LAST RUN, champion and other centre cards are drawn smooth, without the shimmer while they grow and shrink. Their smaller lines are smooth too.
- When a tournament has its champion, your camera turns to face the winner and slowly circles them while the card plays. Move the mouse to look around them.
- After the final round the champion is announced a few seconds later, instead of after a 15 second next round wait.
- Knocked out? You still spectate when each round starts, but type !play to practise that round's map as a ghost (nothing counts) and !watch to go back.
- The tournament's own list replaces the player list during a tournament. It is bigger, lists spectators, fades knocked out players and highlights the player you are watching.
- Spectating no longer runs the watched player's clock on your own row.

### P2326 Faster Online Players and Friends

- Online Players is fetched in the background while the menu is open, so the tab opens on a list, and the last list stays up while it refreshes. Friends refresh more steadily.
- Friends who are online, in a lobby or in the main menu, are now at the top of your Friends list.
- Story and event trophies show ... while your progress loads instead of 0, and keep checking for a new medal for about two minutes after you finish.

### P2325 Wireframe colours for sprites, particles, triggers and clips

- r_wireframe now draws sprites, particles, trigger brushes and player clip brushes each in its own colour. r_wireframe_sprites, _particles, _triggers and _clips show one kind on its own, with r_wireframe_colour_* for each.

### P2324 Main menu chat

- The chat box in the main menu takes your typing on the first click.
- In a lobby, the main menu chat now sends your line to everyone like the in-game chat, instead of asking you to use the game's chat.

### P2323 No more doubled chat lines

- A line from a player who then left the lobby no longer comes back a second time with its map tag.

### P2322 Quake crash bodies

- The crash camera now stays on your body until you press a key (hud_crash_hold 0 returns when the crash screen ends).
- When the body limit is reached the oldest body goes, together with its gun, axe and hat. New setting cl_quake_blood_max limits how many blood splats stay.
- Every crash body gets its Santa hat or paper crown, and it stays as long as that body does.
- A body left hanging in the air after a crash and reset now falls, or is removed.
- The axe no longer gets stuck under the arm of a crash body.
- Santa hats and paper crowns sit firmly on Quake heads, and the crown sits on top of the head instead of over the face.

### P2321 Christmas snow settings

- Deep snow now covers the whole of a big start zone.
- New Settings switches: Deep snow at starts, to turn it off, and Snow everywhere, for snowflakes under roofs and indoors too.

### P2320 Calmer reflections on maps without cubemaps

- On maps whose maker never built cubemaps, like surf_fruits, shiny surfaces no longer mirror a bright sky at full strength. hl2_envmap_unbuilt sets how strong they are (1 is as Source draws them).

### P2319 r_latewarp tells you when it applies

- Turning r_latewarp on or off during a timed run now says that it takes effect from your next run, and says so when the renderer is not OpenGL.

### P2318 Steady brightness in recorded videos

- Videos recorded from replays and demos no longer show the automatic brightness swinging much faster than it does in play.

### P2317 Borderless fullscreen stays up when you alt-tab

- Borderless fullscreen (vid_fullscreen 1) no longer minimizes when you alt-tab away on Windows. Only exclusive fullscreen still does.

### P2316 Smooth noclip on the lobbies

- Noclip on the lobbies now eases in and out like in your own games, and the Noclip weight setting works there too. For classic noclip, type cl_noclipsmooth 0 in the console.

### P2315 Lobbies no longer drop your moves after a lag spike

- After a network hiccup the lobby kept less spare time for your moves, so small hitches later could drop a move and snap you back. It now keeps that time in reserve.

## 0.1.92 2026-12-13

### P2305 Soft barriers hold you up

- surf_beyond2's tubes now catch you like in CS:GO: falling slows the deeper you sink, you keep all your sideways speed, and you no longer drop through into a reset. Smooth on a high ping too.

### P2307 See-through surfaces in the right order

- See-through surfaces of different materials now draw back to front, as in Source: surf_antagonist2's fence no longer draws over the sign in front of it.
- surf_kitsune's layered see-through grids no longer flip in the 3D sky or through its doors.

### P2313 Ducking in mid-air no longer skips past thin triggers

- Holding duck while falling could make your game lift you a few units for a moment, so you passed over a thin teleport floor that the server caught, then got snapped there. Your game keeps your duck state right now.

### P2309 Ragdolls in Source maps fall limp

- Ragdolls placed in Source maps (bhop_canals, ahop_outlands...) now flop limp to the ground as they do in Source, then lie still. cl_src_ragdoll 0 keeps them posed.

### P2312 Server hitches no longer swallow your inputs

- When a lobby server hitched for a moment, a few of your moves could be thrown away, so you were pulled back along your line a little. Those moves are kept now. Needs the updated lobby server.

### P2311 Fewer pointless prediction error reports

- Prediction error reports are no longer sent for moves your game never predicts: right after leaving spectate, ghost, a replay, rewind or TAS, after your own game froze for a moment, and at a tournament round's start.

### P2310 Spectating no longer costs your placement

- You can spectate mid-run and your run still counts for races and tournaments. The time you spend spectating stays on the clock, as before.

### P2308 Softer grass and true-to-Source reflections

- Reflections on many Half-Life 2 materials now use the strength Source gives them: walls and floors that showed the sky almost like a mirror (surf_fruits) are back to a faint sheen, with their bump maps.
- Grass and small plants on Source maps have smooth edges with anti-aliasing on, instead of a speckled pattern.
- New setting Grass distance (hud_gfx > Map detail, or hl2_detail_dist): draw grass and small plants up to 4x farther than the map's own distance. Costs frame rate on grassy maps.

### P2306 Sky and reflections on Source maps

- surf_olivia and maps like it: the sky no longer disappears (black or smeared) when you look up from high places, such as olivia's start.
- Reflective floors such as surf_beyond's no longer show pieces of other stages that you cannot see from there.

### P2304 Map fixes: surf_beyond portals, surf_legends fog, graphics menu text

- surf_beyond's teleporter swirls now stand upright facing you, like in Source, instead of lying flat facing the sky. The same fix turns booster and portal effects on a few other maps the way their author set them.
- surf_legends' fog is a solid wall again, as the map intends; it still starts twice as far away as before.
- The graphics menu's Water setting now reads "Budget", sharp and the same size as the other values, instead of a squeezed, blurry "Budget (no captures)" (the drop-down list still gives the full name).

### P2303 Wireframe by part, in colour

- New r_wireframe_brushes, r_wireframe_displacements, r_wireframe_models and r_wireframe_vmodels show the wireframe of just that part: 1 through walls, 2 only where you can see it.
- Each part has its own colour (white brushes, orange displacements, green models, light blue view model), and r_wireframe draws every part in its colour. Change them with r_wireframe_colour_brushes and the like.
- r_wireframe_width sets the line width, and r_wireframe_smooth 1 draws smooth, anti-aliased lines at any width. r_wireframe 2 now really hides lines behind walls.

### P2302 Every setting and command says what it does

- Type a setting or command in the console and a short line underneath now says what it does and what its values mean.
- Hundreds of World of Surf settings and commands that showed nothing, or QC created vars, now have a plain description.
- The engine's own descriptions are rewritten in plain words, without the developer notes and patch numbers.
- Your saved config shows the same line beside each setting.

### P2301 Noclip with weight

- Noclip now has momentum: it takes a moment to get up to speed and glides to a stop.
- New setting cl_noclipsmooth_time (Settings > Controls > Noclip weight): how long noclip takes to speed up and stop, from 50 ms (snappy) to 1500 ms (very floaty).
- Works in local games now and on lobbies once they update. cl_noclipsmooth 0 still gives classic snappy noclip.

### P2300 Restart waits for the lobby when your stage just changed

- On a high ping, restarting right after entering a new stage, or while falling into a teleport only the lobby runs, no longer sends you to the wrong place and snaps you back. The restart waits for the lobby and moves you once.

### P2299 Name-tag routes predicted on every map

- Maps that tag your name as you pass a point (like surf_sofia's checkpoints) are now predicted on your client on every map, so a teleport you are allowed past no longer fires on a high ping and puts you back while the lobby catches up.

### P2298 Tournament fixes: spectating, ready-ups, cards and pictures

- Knocked out of a tournament, spectating now looks like normal first-person spectating: you no longer see the watched player's Quake model around your camera.
- The dark fade behind the race strip at the top of the screen now reaches the top edge.
- When a player readies up, chat says "<name> has readied" and their row in the top-left standings lights up with READY.
- The countdown, GO! and other big tournament text stays smooth as it grows and shrinks instead of turning blocky.
- Picking a map on your turn shows bigger, sharper map pictures, in game and in the menu's draft.
- The champion's Steam picture is shown at full size instead of a stretched small copy.

### P2297 Debug views without cheats

- r_wireframe, r_fullbright, r_showbboxes, r_showhull, r_showbrushes, r_showfields, r_torch and r_ambient work without sv_cheats, so you can use them without your run being voided. Collision, network and input settings stay locked.

### P2296 Online Players and Friends rows

- Online Players shows each player's Steam picture next to their name. Click the name to open their account page, or the map to join their lobby; both underline when you point at them.
- The Friends list uses the same compact rows, with the picture, name and map links.

### P2295 Prediction error reports send themselves

- Prediction error reports now go to the lobby by themselves; there is no F6 to press. A small notice says when one was sent and shows your report points.
- cl_prederr_ask 0 still keeps reports on your PC only.

### P2294 Quake models: items, crashes and ragdolls

- With Quake models on, Quake players wear their ice aura, paper crown or Santa hat, and the Player card shows your Quake soldier in your colours.
- The Player card's body is now anti-aliased when you use MSAA.
- The Quake skin is drawn pixel-sharp, as in Quake. r_quake_nearest 0 smooths it.
- Crashing while crouched now ragdolls too, and the camera cuts to your body.
- A crash knocks your Santa hat or crown off. It now always falls where you can see it, and it stays as long as your body does.
- With Quake models on you now see other players crash into walls and ragdoll, whether or not they have Quake.
- New setting Crash ragdoll (on by default): crashes ragdoll with Quake models on even with the joke screens off, so no WASTED or YOU DIED text.
- Press any key or click to leave the crash camera and get straight back to playing.
- New setting Fail ragdoll: leave your body where a fail teleport took you.
- cl_quake_ragdoll_max sets how many ragdolls stay at once (1 to 16); the oldest go first.
- The first crash on a map no longer stutters: the Quake crash models, sounds and physics load when the map starts.

### P2293 Christmas mode tuning

- Falling snow is lighter: fewer, smaller and fainter flakes, with softer glints.
- On surf_colin_blaster_69000 the snow on other stages no longer shows through the sky, and neither does falling snow from places you cannot see.
- At speed the snow streaks the way it actually moves past you, turning included, and streaks are shorter.
- The deep snow at starts now shows up properly: lit like the floor around it, it meets the snow on the floor, reaches the walls and has a soft ragged edge instead of looking like a sheet of ice.
- Your feet drag trenches through the deep snow, with snow banked up beside them.
- Trees, snowmen and gifts stand a little away from the walls and are only as bright as the snow they stand on.
- Smoother on big maps like surf_tensor2 and surf_utopia: the snow no longer causes hitches as you move.
- Every Christmas setting can be changed and is saved. Type xmas_cvars in the console to list them with what they do.

### P2291 Fewer runs lost to hitches and leftovers

- Fewer runs are lost to things outside your control: a connection hitch as the run starts, or something another player left changed on the map, no longer turns the run into practice.
- If a retry's time away cannot be measured, 60 seconds are added to your time instead of the run becoming practice.
- Players with a different copy of a map can join lobbies again.
- The segmented-run and hopped-start messages now say exactly what happens.

### P2292 Cleaner leaderboards

- Leaderboard rows on the website and in game show just the name and the time, without the tags that used to sit beside some names.

### P2289 Re-plugged mice and keyboards keep working

- Unplugging and re-plugging your mouse or its wireless dongle, flipping a USB KVM switch or a Bluetooth reconnect no longer leaves the mouse dead until you restart the game. It works again straight away.
- A button you were holding when the mouse was unplugged no longer stays stuck down.
- Touchpads work in game by default again.
- Keys and clicks sent by remote play, Steam Input, key remappers and software KVM switches reach the game instead of being dropped.

### P2280 Low frame rates the run checks can read

- The run checks can now read the per-tick input that sends one movement command per tick when your frame rate is under the tick rate.
- Once a lobby turns it on, recorded runs there can be played at frame rates down to 10 fps without being flagged.
- Until then nothing changes: lobbies keep your frame rate at or above the tick rate (66.67 surf, 100 bhop).

## 0.1.91 2026-12-12

### P2290 Frame cap outside runs, and "+jump;" binds

- Your own frame caps work again when the game is in the background or minimized and you are not on a run. While you play, and during your own run, the frame rate still never drops under the tick rate (66.67 surf, 100 bhop).
- A bind like bind space "+jump;" now works exactly like bind space +jump.

### P2288 Save states in the start zone stay clean

- Loading a save you left in a start zone no longer makes the attempt segmented just because it was moving a little. It loads clean unless it carries 290 u/s or more, or was in the air.
- If a load in the start zone does come in segmented, it turns clean by itself once you are on the ground in the zone under 290 u/s. No !r needed. The timer's hint says "stand below 290" when that will work.
- TAS no longer sticks to you until the map changes: type tas off, then press !r or stand on the ground in the start zone, and the next attempt is clean.
- Slow motion, noclip and save loads clear the same way as before: back to normal, then !r or stand in the start zone.

### P2287 Christmas mode

- Christmas mode is on for everyone until 8 January. HUD > Display > Christmas: auto (1 Dec to 8 Jan), on or off. An off saved before this update was the old default and moves to auto once; switch it off again and it stays off.
- Snow falls on every map, only where the sky is open: fine glitter a pixel or two across that twinkles, glints now and then, and streaks past the screen when you go fast. Under a roof it stops at the roof; under glass half of it gets through.
- Every walkable floor is snowy and crunches under your feet, and snow settles on the upward faces of displacements. Surf ramps and walls stay clear. HUD > Display > Snowy floors.
- Christmas trees, snowmen and presents stand at the corners of start and stage zones. Decorations only: no collision and nothing that changes a run.
- Deep snow on start floors: you sink into it and leave footprints, and Quake crash bodies press into it too. It settles back over about half a minute.
- The Santa hat: open the game with a linked account between 1 December and 8 January and it is yours to keep. It now sits on the Quake player's head too, and a wall crash knocks it off for a few seconds.
- New "New item unlocked" screen, in game and in the main menu: Accept it, or Wear it straight away when you are in a lobby. In game it waits until you are not on a timed run.
- Sleigh bells pass overhead now and then, and a distant "ho ho ho" (never during a timed run). HUD > Display > Christmas sounds.
- A slight cold fog on maps without fog of their own, and a snowy colour grade on maps without their own grade.
- Christmas mode no longer brings the storm, lightning or thunder.

### P2286 Fixes from a whole-code check for one QuakeC trap

- Portal gun: your shots' tracer now starts at the gun. It started from the middle of the map.
- Portal gun: the portal exit sound plays every time you go through a portal. Before, it played once at most, and only for the first player slot.
- Quake crash bodies: blood only lands on the wall you hit, and a body in the pile counts as settled once its gun and axe have stopped too, not just the body.
- Menus: toggles light up only while the pointer is over them. Every enabled toggle looked hovered before.
- Online Players shows "Checking who's online..." again when the list stops updating, instead of keeping an old list.
- surf_chaos and surf_deadline: trigger prediction uses the route name only for the ring and key filters, and only on a server that sends it.
- Deleting all your save states stops if your save block changes partway through (a lobby switch), as it was meant to.
- All of these were one QuakeC trap: `x = a && b` stores only `a`. The whole game code was checked; nothing else depends on it.

### P2285 Quake player models are your choice

- New Settings > Controls row: Quake player models, off or on. It does the same as `quake` / `quake off` and needs the Steam copy of Quake.
- On, every player you see is a Quake soldier in their own colours, whether or not they own Quake. Off, everyone is stock. Only your own screen changes.
- Other players' wall crashes now leave Quake ragdolls on your screen even when they don't use Quake themselves, and their shots play on their Quake body. Needs the updated lobby.

### P2284 Full water and glass reflections on by default

- Source water now reflects and refracts by default on OpenGL as well as Vulkan, and glass refracts, as in Half-Life 2. Graphics > Water and Glass still offer the cheaper modes, and a mode you chose yourself stays.

### P2283 Vulkan rain matches OpenGL

- On Vulkan, rain streaks (surf_tensor2's rain and other maps' particle trails and rain) drew as thick, bright bars. They are now as thin and soft as on OpenGL.

### P2282 TAB screen says which Steam content did not load

- Hold TAB: the top left lists in red any Steam game your knife, guns, gloves, Quake body or the map needs that is missing or did not load, and what it was for, e.g. "CS:GO Legacy not found on this PC: knife Karambit (not drawn)".
- Nothing extra shows when everything loaded. `hud_assets 2` also lists what did load (green) and what loads when you first use it (amber); `hud_assets 3` adds the game pack each file came from; `hud_assets 0` turns the note off.
- New console command `assets` prints the whole list with each file and where it loaded from.

### P2281 Ragdoll physics on its own core

- The Quake crash bodies' physics now runs on a separate worker thread while the main thread draws the frame.
- In a test with 16 crashes into one pile, the main thread's physics time fell from 7.9 seconds to 0.13 seconds.
- Its worst second went from 294 ms to 42 ms (a one-time setup when the first body appears), and a busy second from about 220 ms to under 1 ms.
- Bodies are drawn one frame later, and settle and pile up exactly as before. `r_ragdoll_async 0` brings back the old behaviour, and `r_ragdoll_async 2` prints the physics time on each thread once a second.
- Solid pile bodies are never updated again until they are cleared. Drawing a 13-body pile costs about 0.3 ms per frame.

### P2279 Cheaper Quake crash piles

- With pile-up on, a new crash no longer wakes the whole pile. Only the newest four crash bodies can still be knocked around; older ones turn solid once they settle, so new bodies still land on them.
- A crash into a pile of 13 bodies used to cost a fifth of a CPU core for 2-3 seconds; it now costs about what the fifth crash did. `cl_quake_pileup_live` sets how many stay pushable (`16` keeps them all, as before).
- New `r_ragdoll_rate` (default 100): physics steps per second for crash bodies. `50` halves their CPU time and still looks smooth.
- The CPU settings and their measured costs are listed under "CPU cost" in `tools/quake-player.md`.
- They include `physics_box3d_substeps` and `physics_box3d_threads`, which already existed: 4 threads halved the main thread's physics time for a big pile.

### P2278 Late warp keeps your weapon steady; TAA works with late warp

- With r_latewarp on, your weapon no longer jitters or gets thrown around: only the scene is warped to your newest mouse movement, and the weapon and HUD stay where they were drawn.
- With r_latewarp_pos on at surf speed, the weapon used to be torn apart or vanish into a smear; it now stays whole.
- r_taa (temporal anti-aliasing) and speed blur now also work with r_latewarp 1, and when r_latewarp 2 falls back to it (spectating). Before, they silently turned off.
- r_taa also keeps your weapon steadier while moving (it used to treat the weapon as nearby scenery).
- New console command r_taa_stats says whether TAA is running and keeping its history, and why not.

### P2277 Map particle effects as their mappers made them

- Where surf_tensor2's waterfalls hit the water, the foam now lies flat on the water along the whole width of each fall, as on the original map, instead of standing up as one bright ball.
- The spray along the bottom of each fall is thrown up along its whole width instead of from one point.
- The same fixes reach the particle effects of about 80 other maps, among them surf_sofia, surf_despair, surf_ruse, surf_embrace, surf_exonic, surf_lament, surf_christmas2, kz_bhop_benchmark and kz_bhop_yonkoma.
- On those maps, splashes and glows meant to lie flat lie flat, and effects meant to run along a line or fill a strip (waterfall bases, rapids, shooting stars) no longer bunch up at one point.
- Sprays, sparks and embers there move the way the map sets them instead of hanging still.
- kz_persia and surf_fantasy_css show their particle effects (waterfalls, torches, magic) for the first time.

### P2276 Speed blur

- New optional motion blur for the sense of speed: Graphics > Performance > Speed blur (or `r_speedblur 1`).
- Only your own movement blurs, never your turns: nearby ramps and walls streak past while the spot you are heading for, and the distance, stay sharp.
- It starts at 900 u/s and is at full strength from 1600. Turned on, it costs about 0.05 ms a frame at 1080p on an RTX 2080 SUPER (about 1% of the frame rate there), looks the same at any frame rate and adds no delay. Off, it costs nothing.
- Replays, spectating and replay videos blur with the watched player's speed. OpenGL only. Tune it with `r_speedblur_shutter` (strength, default 0.012), `r_speedblur_max` (longest streak) and `r_speedblur_minspeed` / `r_speedblur_fullspeed`.

### P2275 Even input below the tick rate (practice)

- With sv_cheats on, a frame rate under the tick rate (66.67 on surf, 100 on bhop) now gives every physics tick its own input, so turning and strafing at 30-60 fps stay as even as at full frame rate.
- cl_maxfps can then go down to 10. Lobbies keep the frame-rate floor for now.

### P2274 Stereo ramp slide and other surfers' sounds

- The ramp slide now leans toward the side you are touching the ramp on, so a ramp on your left sounds from the left. Settings > Audio > Slide stereo sets how far (35% by default; 0 keeps it centred).
- Other surfers' ramp slides are now on by default (Settings > Audio > Other surfers), a little louder than before and audible from further away.
- Spectating someone in first or third person plays their ramp slide and high-speed wind as if you were riding, and third person makes your own a little louder.
- The surf sounds now load from whichever Source game you have installed: Half-Life 2, Counter-Strike: Source, Garry's Mod, Team Fortress 2, Portal or the Source SDK 2013 bases.

### P2273 Quake crash bodies stay in the pile

- With cl_quake_pileup 1, a crash body now stays in the pile when you reset, load a save, go into ghost or change views during the crash, and when another player crashes again. Bodies stacked on each other no longer disappear after a few seconds.
- The crash body shows its skin from the first frame instead of flashing a solid colour, and a settled pile no longer costs physics time.
- Ghost mode shows the body you left behind as the Quake avatar when it is on.

### P2272 Replay videos can skip failed attempts

- The Record window has a Failed attempts row. Choose Skip and the video leaves out the stage attempts you failed, jumping to just before the attempt that cleared each stage. Keep records the whole run, as before.
- It starts the same as the replay bar's "successful only" switch, and shows how many stages had failed attempts and how long the video will be.

### P2271 Quake avatar skin

- The optional Quake avatar now wears the original Quake skin instead of turning one solid colour. Body recolours only the armour vest and Belt only the waist, keeping their light and dark shades.

### P2270 Online Players shows everyone who is playing

- Online Players now lists every linked player in the main menu, playing or spectating. There is no Share my activity button any more; playing online is enough. Play offline to stay off the list.

## 0.1.90 2026-12-09

### P2269 Vulkan fog, animated materials, and HUD fixes

- Flat Refract materials now follow radial fog where the map uses it. Animated Source model materials wait for their textures and respond to model lighting.
- Vulkan handles changes in multisample anti-aliasing more reliably and keeps HUD clipping when drawing to the same target. Vulkan remains opt-in.

### P2268 Quake avatar height

- The optional Quake avatar now stands closer to Source eye height. Use cl_quake_player_scale to adjust it, or set it to 1 for the original size. Crash ragdolls and dropped weapons match the avatar's size.

### P2267 Tournament lobbies, draft turns, and spectating

- Accepted players stay accepted when the host edits the room. The screen dims around your map choices when it is your turn to ban or pick.
- The gold tournament lobby tile shows the scheduled or current map. The race strip fades downward and leading avatars move slightly lower and in front without growing the strip.
- Tournament players pass through each other without a conflicting collision prediction. The loading screen stays visible while the next map is prepared.
- Eliminated players can practice as ghosts in warmup and watch active competitors in the match. Mouse 1 and Mouse 2 cycle targets, and the current target is highlighted in the top right.

### P2266 Online Players in the main menu

- Open Online Players beside Friends to see linked players who are sharing their activity: in the main menu, playing, or spectating. Public lobby rows show the map and course when available.
- Use Share my activity or Hide my activity to control whether you appear to other linked players. This does not change your Friends list.

### P2265 Crash jokes react to hard wall hits

- Hard wall hits can trigger WASTED, YOU DIED, and the optional Quake ragdoll even if you keep sliding fast along the wall. Ramp boards, fast ramp redirects, and light wall scrapes stay quiet.

### P2264 First- and third-person cameras

- Type `thirdperson` in the console to follow your avatar and `firstperson` to switch back. The chase camera pulls in near walls.
- The optional Quake ragdoll crash camera now works in lobbies with cheats off. `firstperson` turns off the automatic cut; use `cl_surf_camera 0` to restore it.

### P2263 Classic Quake player colours

- The Quake avatar swaps the uniform and belt colour ramps in its original skin using your Body and Belt choices. Each part keeps its light and dark shades; weapons and the rest of the skin are unchanged.
- Nearby Quake avatars and crash ragdolls use their own player's colours.

### P2262 Map names first in public chat

- Public chat in-game and on the title menu now puts the sender's map and course before their name, so you can see where they're playing at a glance.

### P2261 Watch demos without switching to practice

- Watching a demo no longer marks your current run as practice. Your timer still counts the time you spend watching.

### P2260 Responsive ramp and air-strafe audio

- Ramp scrape and air-strafe wind now follow your client's predicted movement, so high ping no longer delays the transition between them. Nearby players' ramp sounds are unchanged.

### P2259 Fix Bad server message disconnects

- Fixed a network message that could disconnect players during ordinary play, including while flying in the zone editor.

## 0.1.89 2026-12-08

### P2258 Publish Ahop maps directly from the game

- Choose Ahop in the map publisher and upload the BSP, optional zones and picture together. The Maps catalog updates automatically; no separate R2 upload is needed.

### P2257 More ways to browse and surf

- Tier, Library, favourites and sorting stay available in every Maps ruleset. Drag **Mode** between Surf, Bhop, Ahop and Climb/KZ.
- Newly published Ahop courses appear under Ahop, even when they do not start with `ahop_`.
- Pick **Surf** under **Counter-Strike 1.6** to play Source surf maps with CS 1.6 movement. Zoned main courses keep a separate online leaderboard; GoldSrc button courses remain untimed.

### P2256 Vulkan shadows for cutout materials
- On supported Source maps, visible cutout surfaces now cast sun shadows in Vulkan. The holes in the material stay open in the shadow, and turning off World shadows still disables these casts.

### P2254 Shadow controls in Graphics
- Open Graphics (X by default) > Lighting to choose Shadows. Renderer default keeps Vulkan beta shadows on eligible maps; Off disables live shadows without changing baked lighting. Blob shadows are OpenGL only.
- Turn off World shadows to stop map geometry casting without turning off supported player and prop shadows. OpenGL also has a Model casters setting, including Players only.
- Switching shadow maps no longer reloads all shaders. Maps with a baked sun page can get sharper shadows without lighting up in a circle around you.

### P2253 Clearer Half-Life 2 movement modes
- The movement picker explains which mode has the forward bunnyhop cap and how Valve's reverse push enables Accelerated Back Hopping (ABH). The modes play exactly as before.

### P2251 Optional Quake avatar and wall crashes
- If you own Quake on Steam, type quake in the console to use its remastered avatar. Type quake off to switch back.
- With joke screens enabled, a hard wall stop cuts to an orbiting ragdoll camera. Glancing ramp hits do not. In updated lobbies, nearby Quake-enabled viewers see the crash without a camera cut.
- Set cl_quake_pileup 1 to keep bodies and blood. Resting bodies can be knocked awake by the next crash. Type quake_clear to clear the pile.

### P2250 High-speed wind
- Open Wind is now a separate cue above 1,500 units/s. It gets a little louder and higher-pitched as you go faster. Use High-speed wind in Settings > Audio to adjust it or turn it off.
- Tunnel and Deep remain as strafe warnings. Ramp slide now defaults to 70% volume and has its own slider.

### P2249 Vulkan beta effects on by default
- Choose Vulkan to see live Source water and refracting glass, including water seen through supported portals, plus bloom and sun shadows on maps that support them.
- Water and Glass have a **Renderer default** option in Graphics. OpenGL defaults and explicitly chosen Water and Glass modes are unchanged.

### P2248 Hear the strafe warning before losing speed
- Strafe wind is easier to hear and can warn before a turn costs speed. Wind onset in Settings > Audio defaults to 35%. Set it to 50% to hear it only once you start losing speed, or lower it for an earlier warning.
- Smooth Concrete is now the default ramp sound. Rough Concrete and Metal are still available.

### P2247 Tune your surf sounds
- Pick different strafe wind and ramp sounds in Settings > Audio. The originals are still available as variant 0.

### P2246 More precise netgraph packet rates
- The In and Out packet rates in net_graph now show one decimal place instead of rounding to whole packets per second.

### P2245 Hear your strafes and ramp rides
- The strafe wind gets louder when your air-strafe input is costing you speed. A separate slide loop plays on ramps, softer below 600 units/s and pitched up slightly as you go faster.
- Settings > Audio has toggles for both sounds and an opt-in for hearing nearby surfers on ramps. The sounds come from your mounted Source games.

### P2244 Vulkan foliage and glass
- With MSAA and alpha-to-coverage on, masked Source grass and other detail props have smoother edges in Vulkan.
- Refractive Source glass now bends the right part of the scene when Vulkan draws a view that covers only part of the screen.

### P2243 Smooth ghost flight
- Ghost flight now eases into starts, stops, turns and speed changes, just like smooth noclip. Your body still moves as before and your mouse look stays immediate. Set ghost_smooth 0 for classic ghost flight.

### P2242 Vulkan fixes for Source maps
- Tensor2's animated energy shield is visible again. Flat water on Canals matches OpenGL more closely, and materials that opt out of fog stay clear.
- Vulkan reuses screen copies across eligible glass panes. In the optional Source prop-shadow mode, low-angle shadows on Coast no longer cut off too soon.

### P2241 Smooth noclip flight
- Noclip now eases into starts, stops and turns by default without making flight sluggish. Set cl_noclipsmooth 0 for classic noclip.
- Sprint and Shift+mouse wheel speed changes ease into their new speed and respond immediately in multiplayer on updated servers.

### P2240 Replay video: 64 subframes and speedometer-only HUD
- Select Custom motion blur to use up to 64 subframes at 30, 60 or 120 FPS with FFmpeg. More subframes take longer to render.
- Select Speedometer only to record just the replay's speed, even if your normal speedometer is disabled. Hidden and Shown are still available.

### P2239 Mirror World works with nonlinear projections
- Mirror World now flips the entire scene in projection modes 1-6 without mismatched edges. These modes also render correctly on Vulkan instead of showing a black scene.

### P2238 FPS cap for LateWarp 2
- On Wayland OpenGL, r_latewarp_cap 340 caps LateWarp 2 at 340 FPS without changing your game FPS cap. Set r_latewarp_vsync 0 before enabling LateWarp 2 to use the cap alone. r_latewarp_cap 0 keeps the old behavior.

### P2237 TAA works with Wayland VSync and LateWarp 2
- Temporal anti-aliasing keeps smoothing edges with VSync on under Wayland in both OpenGL and Vulkan. It also works with r_latewarp 2 in OpenGL.

### P2236 Adaptive Sync in the pipeline HUD
- On Linux Wayland, r_pipelinehud now shows whether FreeSync or Adaptive Sync is active, enabled or disabled when the desktop or driver can confirm it. r_pipelinehud_dump prints the same status. Explicit sync is separate.

### P2234 Smoother desktop with an uncapped frame rate
- With cl_maxfps 0 the game no longer runs many frames ahead of your graphics card: input feels more direct and the rest of your desktop stops lagging, at the same or higher fps. sys_framepacing_uncapped 0 brings the old behaviour back.

## 0.1.87 2026-12-07

### P2233 Safer connections and servers
- Security fixes for how the game reads network messages and keeps connections, the same ones the lobby servers already run. Your own games and local servers get them too.

### P2232 Fewer stutters near props on a map's first visit
- On maps with many props (surf_olivia, surf_affliction) their shaders are now prepared as the map appears, so a first run no longer hitches near them. A first visit can take a moment longer to settle after loading.

### P2231 GoldSrc maps: detail textures
- GoldSrc maps you import yourself now bring their detail textures, the fine surface detail Counter-Strike 1.6 draws (surf_demise_b1). Import the map again (Maps > Library > GoldSrc > Import local maps); r_hldetail 0 turns them off.

### P2230 Better sun shadows with shadow mapping on
- On maps whose lighting supports it (newer Source maps such as surf_colin_blaster_69000) the world now casts sharp sun shadows, and the brighter circle around you is gone.
- A low sun no longer cuts shadows off partway: crates, barrels and players cast their whole shadow (ahop_coast).
- On GoldSrc maps only players cast shadows, as in Counter-Strike 1.6, which removes the heavy stutters there (surf_cyberwave: from around 50 to over 900 fps on our test PC).
- New setting r_shadows_casters: 2 automatic (default), 1 players only, 0 every model.

### P2229 GoldSrc maps: glowing parts of models show properly
- Glowing and see-through parts of GoldSrc models (light strips, beams, glass) now blend in as they do in Counter-Strike 1.6 instead of drawing as solid black or flat shapes. Most visible on surf_demise_b1, surf_cyberwave and the GoldSrc surf_boreas.

### P2228 Joke screens start switched off
- GHEY, WASTED and YOU DIED now stay off unless you turn them on (Settings > Controls > Joke screens, or hud_jokes 1), and never show in bhop mode.

### P2227 Smooth noclip speed changes online
- Changing noclip speed with Shift+mouse wheel in a lobby no longer rubber-bands: each notch takes effect at once, the same moment on your screen and on the server.

### P2226 Speed pads hold you at their speed
- Momentum speed pads now hold their speed for as long as you touch them, as in Momentum: you leave at full speed and cannot jump off early (surf_forgotten bonus 1).

### P2225 Other tracks' start zones leave your run alone
- A bonus start zone on your route no longer cancels your main run (surf_forgotten): while a run is going, other tracks' start zones do nothing.

### P2224 Teleports turn your speed the way Momentum does
- A map teleport that turns you to face a new way now turns your speed with you, as in Momentum (ahop_coast's water resets, surf_beyond2).
- Older Momentum maps whose teleports ask to stop you now stop you (surf_beyond's stages).

### P2223 Footsteps follow your movement online
- In lobbies, footstep, landing and jump sounds now play when you step, land or jump instead of a ping later.

### P2222 Newer Source maps load faster
- Maps that pack their textures with newer compression load a few seconds faster: on our test PC surf_olivia went from 16 to 13.5 seconds, surf_nightingale 2 seconds faster.

### P2220 Fewer stutters the first time you play a map
- The first time you load a map, the game now prepares each surface's shader while loading instead of the moment you first see it, so your first run has far fewer short freezes. Over 20 test maps the freezes in a first run dropped by about two thirds.
- The first load of a new map can take up to 4 seconds longer. Later loads of the same map are as fast as before.

### P2219 Lobby chat and save list tidy-ups
- The save list and the "cannot write" save message name the map instead of your save folder.
- A very long chat line that starts with a command such as !nominate is sent as ordinary chat.

### P2218 No more short freezes with an uncapped frame rate on Linux
- On Linux with no frame cap, maps with HDR lighting no longer freeze for a moment every so often while the screen brightness adjusts.

### P2217 Tournaments: rounds start again, buzzer beaters that matter, a race line
- Tournament rounds no longer end as "no contest" right after the map loads. A game update had changed how maps are checked; tournament maps are re-checked against it.
- A short hiccup on our side or one finish the server could not count no longer ends the whole tournament. The finish is skipped, you are told, and the round carries on.
- Overtime only waits for runs that can still change who goes out. Everyone else watches those runs, and when none can, the round ends at once.
- No more freezing: not in the countdown (move around the start; leave before GO and you are sent back for a false start) and not when something goes wrong mid-round.
- New race line at the top of the screen: every player's picture moves along the map with their time under it, placed by how far through the map they are.
- The round clock above your timer is bigger and flashes red in the last 30 seconds. When the time left drops to how long a full run takes, a LAST RUN notice tells you to start your last attempt.
- Animated countdown, GO, TIME, round results with places and gaps, OUT stamps, and a champion screen with confetti. The standings and the tournament room use the same name plates as the Tab menu.

### P2216 Joke screens: GHEY, WASTED and YOU DIED
- Board the side of a ramp most players skip and the screen says GHEY, a little higher each time you do it in a row. It works on maps with ramp wear, which includes the Story and Event maps.
- Hit a ramp or a wall hard enough to lose a third of your speed and you get a WASTED or YOU DIED screen. Turn either off in the HUD editor's Boarding panel (Wrong side GHEY, Crash screen).

## 0.1.86 2026-12-06

### P2207 Skies no longer disappear after a few map changes
- After several map changes in one session, some maps showed a red checkered sky (OpenGL) or a black sky (Vulkan) instead of their real one. Their skies now load every time.

### P2206 Vulkan with vsync: much less input lag
- With vsync on, Vulkan on Linux (Wayland) showed your input 3 to 4 refreshes late (50-60 ms at 60 Hz). It now waits for the display like OpenGL, so input reaches the screen in about one refresh (15 ms at 60 Hz). Vsync off is unchanged.

### P2204 The frame panel works on Vulkan
- r_pipelinehud 1 now shows the full picture on Vulkan too: your GPU, CPU and GPU time per frame, how long it waits for the display, and the delay from your input to the frame appearing on screen (on Wayland).

### P2203 Vulkan preview: r_taa works on Vulkan
- r_taa 1 (the optional temporal anti-aliasing) now works on Vulkan too, with or without multisampling, and looks the same as on OpenGL.

### P2201 Vulkan preview: NaissanceE lamps as on OpenGL
- On Vulkan, bhop_naissancee_act1ab's lamps now fall off the way they do on OpenGL: bright close to the lamp and fading with distance, instead of a flatter glow.

### P2200 Vulkan preview: sunlit props on bhop_canals
- On Vulkan, bhop_canals' rocks and other baked props now catch the sun as they do on OpenGL instead of looking shaded. With the earlier Vulkan fixes in this update, canals now matches OpenGL across the map.

### P2198 Faster refractive glass on props
- Glass and other props that bend what is behind them now copy only the part of the screen they cover before drawing, instead of the whole screen each time. surf_pantheon runs about 10% faster with the same picture.

### P2197 A panel that shows how frames reach your screen
- r_pipelinehud 1 shows the renderer and GPU, frame pacing, fps with the 1% and 0.1% lows, and how a frame's time splits between CPU, GPU and waiting for the display.
- On Linux Wayland it also says whether your desktop offers explicit sync (without it NVIDIA waits for the GPU every frame) and measures the delay from input to the frame appearing. r_pipelinehud_dump prints it for bug reports.

### P2196 Steadier auto-exposure with bloom on (OpenGL)
- With bloom on, OpenGL's auto-exposure sometimes measured the bloomed picture and briefly dimmed the whole scene, so brightness could flicker between two levels (bhop_eazy's spawn). It now always measures the scene before bloom.

### P2089 q2e/KEX LAN connections are now opt-in
- q2e and KEX LAN connections are off unless you turn on cl_q2e_enable.

## 0.1.85 2026-12-06

### P2195 Automatically use HL2 textures from installed Steam games
- If stock Half-Life 2 or Momentum does not supply the HL2 base pack, the client can use HL2 textures from Portal, CS:S, TF2, or Garry's Mod. To turn it off, enter fs_hl2_fallback 0 and then fs_restart. Models and weapons are unchanged.

### P2194 Honor map-authored checkpoint requirements
- Complete all required checkpoints before advancing or finishing. bhop_anomalous no longer accepts shortcuts, and agtricks uses the same rule for its return to the start. Optional splits stay optional.
- Verified bhop_cooksassistant separately: Wheat unlocks Flour, all four ingredients open the castle route, and its soft barrier slows you down on the way in until the ingredients are ready.

### P2189 NaissanceE: lamps light like Momentum, and a faster shaft
- On OpenGL, bhop_naissancee_act1ab's lamps now fade the way Momentum lights them: bright hot spots right at each lamp that fall off quickly, instead of broad flat patches.
- The deepest shaft runs about 5% faster, and maps with many props spend less time sorting their draws.

### P2192 Pick a lobby gamemode from Maps
- Play GoldSrc 250fps on Bhop and GoldSrc maps, Ahop on Momentum Ahop maps, or Counter-Strike 1.6 on GoldSrc maps with air accelerate 100.
- Zone-timed GoldSrc 250fps and Ahop runs have separate main-track leaderboards. GoldSrc button courses are playable but untimed for now. The next normal rotation returns to Surf/Bhop.

### P2191 Vulkan preview: see-through glass walls as on OpenGL
- On Vulkan, faded glass walls (bhop_eazy's coloured glass) now show the room behind them tinted as on OpenGL, instead of a milky cyan sheet.

### P2180 Vulkan preview: the sun glow on bhop_eazy
- On Vulkan, bhop_eazy's sun glow now shows in the sky as it does on OpenGL.

### P2190 Vulkan preview: exposure on walls near water
- On Vulkan, walls and floors on HDR maps with live water, refracting glass or portals now brighten and darken with auto-exposure as on OpenGL, instead of staying dim (bhop_ancientcanals, surf_tensor2).

### P2188 Player nameplates and click-to-spectate
- Hold Tab and right-click to pin the scoreboard, then click a player on the right to spectate them.
- The lobby HUD and tournament standings use the scoreboard's nameplates, with your own row highlighted. The lobby HUD waits until each player has loaded in.

### P2184 Vulkan preview: NaissanceE lit like OpenGL
- On Vulkan, bhop_naissancee_act1ab now takes its lights the way OpenGL does (floors brighten toward the lights, walls shaded by direction) instead of a flat pink-grey fill, and other maps' realtime lights use OpenGL's lighting basis.

### P2187 Movement sounds are on by default
- Footsteps, landings and water sounds are now enabled when Counter-Strike: Source audio is mounted. This update changes the old saved Off default once; turn Movement sounds off again under Settings > Audio if you prefer silence.

### P2186 Movement sounds in Audio settings
- Turn footsteps, landings and water sounds on or adjust their level under Settings > Audio > Movement sounds. These sounds use your installed Counter-Strike: Source audio and also follow Effects volume.

### P2185 NaissanceE: the new lighting without the frame drop
- The bhop_naissancee_act1ab lighting from P2171 no longer costs frame rate in its deepest shaft, which now runs slightly faster than in 0.1.84. Maps with many props also sort their draws faster.

### P2183 Try temporal anti-aliasing: r_taa
- New optional smoothing for OpenGL: type r_taa 1 in the console. Edges, thin lines and shimmering textures smooth out over a few frames, on top of your multisampling (like NVIDIA's TXAA). It costs a few percent of frame rate.
- It steps back while the view moves fast, so surfing stays sharp. Tuning: r_taa_blend, r_taa_sharpen, r_taa_motion. r_taa 0 turns it off.

### P2177 Leaderboard: unchecked runs stay up, and admins can rank a held-back run
- A run that one of the checks could not fully confirm for a reason outside your control now stays on the ranked board with an "unchecked" tag instead of dropping off every board.
- Admins can now review a run that was kept off the ranked board and move it onto it, marked.

### P2176 Fewer segmented runs held for review
- Segmented runs are no longer held for a manual review by mistake because you had jumped earlier in your session.

### P2181 Vulkan preview: fog like OpenGL
- On Vulkan, distant fog on Source maps now fades in as it does on OpenGL, lighter at mid range, instead of the older, heavier blend.

### P2179 bhop_anomalous: ladders without lag, and its missing pieces back
- On bhop_anomalous the ladders are now known to your game as well as the server, so climbing no longer stutters and snaps back, and at high ping your frame rate no longer drops while you climb.
- The map's decorations and spinning parts that never showed now appear.

### P2174 Vulkan preview: tinted glass on brush objects
- On Vulkan, tinted glass on brush objects (surf_thesteve's red start floor, for one) now covers what it should, as on OpenGL, instead of missing some panes and darkening others.

### P2173 Source maps: fog thickens with distance as in Source
- Fog on Source maps now builds up with distance the way Source draws it, so scenery at middle distance stays clear instead of washing into the fog colour (NaissanceE's red murk is gone).

### P2172 Maps without visibility data draw only what is in front of you
- A few older maps (bhop_anomalous among them) were drawn whole every frame, including everything behind you. They now skip what is off screen, which helps frame rates on slower PCs; nothing looks different.

### P2171 NaissanceE lit as Momentum lights it
- bhop_naissancee_act1ab is lit as in Momentum again: its big lights give floors and walls their direction and highlights instead of a flat pink-grey wash. Its deepest views cost a little more frame time.

### P2169 Vulkan preview: HDR maps and water look like OpenGL
- On Vulkan, maps with HDR lighting are no longer darker than on OpenGL: the camera adjusts its exposure to the scene the same way.
- Under water on Source maps, Vulkan now shows the water's fog and its underwater warp, as OpenGL does, instead of clear water.

### P2168 Newer Strata maps: props lit by the map's lights and sun
- On about 110 newer Strata maps, props are now lit by the map's own lights and sun instead of bounced light alone, as on older Strata maps.

## 0.1.84 2026-12-05

### P2167 NaissanceE: faster still
- On bhop_naissancee_act1ab the remaining lamp light passes now skip props that already lit themselves, so the slowest views run about another 15% faster, with the same look.

### P2161 Vulkan preview: props lit like OpenGL
- On Vulkan, props with baked lighting no longer draw flat and bright; they take the map's light, ambient colour and exposure as on OpenGL.

### P2160 Vulkan preview: realtime lights match OpenGL
- With realtime lighting on, Vulkan now lights and shadows surfaces as OpenGL does, including with anti-aliasing on.

### P2156 Vulkan preview: knife finishes and sun rays
- On Vulkan, knife and weapon finishes now draw and follow their sliders live, and sun rays draw when a map or setting turns them on.

### P2155 Vulkan preview: inventory glow and portal doors
- On Vulkan without anti-aliasing, the inventory and player-editor glow now draws. Linked portal doors render their view the way OpenGL does.

### P2154 Vulkan preview: GoldSrc and Quake maps, skies and wireframe
- On Vulkan, GoldSrc and Quake maps' masked textures, flowing water, sprites, skies and water styles now look as they do on OpenGL, and surf_666's wireframe grid no longer covers the sky in grey.

### P2166 NaissanceE: lamps drawn with the props, much faster
- bhop_naissancee_act1ab's 722 small lamps now light each prop in the same draw instead of one extra draw per lamp, with the same look.
- The slowest view (the long shaft) goes from about 30 to 17 ms a frame, and the start area is about a quarter faster.

### P2165 Higher FPS on busy maps on Linux with NVIDIA
- On Linux with an NVIDIA card, maps that keep the graphics card busy (water, portals, big scenes) now hand it work sooner. Surf_fairy and surf_pantheon run about 4% faster. Lighter maps are unchanged and nothing looks different.
- Set r_gl_midframeflush 7 for the previous behaviour, or 0 to turn it off.

### P2164 Lobby restarts keep your run
- When the lobbies restart for an update, runs in progress are now paused instead of lost. Rejoin and type !resume (or take the offer) to continue.
- A lobby comes back on the map it was on, so your paused run is there when you return.

### P2163 Fog that changes colour with where you look
- Maps whose fog blends between two colours by view direction now do it, as in Source. On bhop_naissancee_act1ab the dark fog turns deep red as you look up.

### P2162 NaissanceE: brighter and about twice as fast
- bhop_naissancee_act1ab's huge fill lights are now baked into the lighting when the map loads instead of drawn every frame. Walls that were black are lit as in Momentum, and the slowest views run about twice as fast.

### P2159 Faster tournament rooms and an on-time round clock
- Room chat, seat accepts, ready, bans and picks show as soon as you click, then settle when the tournament service confirms them. A choice the room refused rolls back and says why.
- Other players' changes reach your room about once a second instead of every few seconds.
- The round countdown, GO and ROUND OVER follow the game server's clock, so a slow connection no longer waits at 0 before GO or sees the round end late. Times, winners and eliminations still come from the server.

### P2158 Tournament warmup, blind draft and rejoin
- Choose a turn-based draft or blind pick/ban. In blind mode everyone has 30 seconds to ban and 30 to pick in private; missing or duplicate picks are filled from unbanned maps.
- Banned cards are dark red and picked cards bright green. The room shows each player's game version and marks a mismatch in red.
- If your connection drops, rejoin the same match from Lobbies and keep your seat and your posted times.
- Each map starts with a practice round, with a guide line when a replay of that exact map is available. The first finish starts a 30-second last chance. Type /ready or /unready to start early.
- The scored round starts with a reset. Buzzer beaters are on in new rooms: keep moving after the cutoff and during results, and watch a player still running if you finish in overtime.
- Tournament time left sits above your run timer and pulses red under 30 seconds. The compact standings have a backdrop, wrap their hints and show the same player colours and faces as Tab.

### P2157 Watch website replays sooner
- The website's 3D replay page loads maps from the map server again, so runs such as those on surf_centipedes play without asking for a folder.
- The route, speed and timeline play while the map downloads. You can pick your World of Surf or Steam folders so missing textures show; nothing is uploaded.

### P2153 GoldSrc maps show their 3D models and ramps
- Imported GoldSrc maps such as Demise and Cyberwave now draw their 3D models, including ramps that were missing. Cyberwave's moving trains run along their paths again.
- Maps with many of these models, such as Cyberwave, render much faster. Source maps are unchanged.

### P2151 Smoother frames next to portal doors
- A portal door now draws only the part of the far side you can see through it. On Canals the frames that show a door take about 15% less time, and those are its slowest frames. Nothing looks different.
- Set r_portal_aperturecull 0 to turn it off.

### P2150 No more falling through scaled floors
- Props that a map stretches or shrinks now block you at the size you see. Before, they collided at their original size.
- On bhop_naissancee_act1ab you could fall straight through floors and walls. bhop_factory, surf_moonkingdom, bhop_pandora and about 45 other maps also had props that were bigger or smaller than they looked.
- Old runs replay exactly as they were recorded. Maps without scaled props are unchanged.
- Saves made before this update on those maps will not load afterwards.

### P2149 Vulkan preview: title-menu visualizer and HUD cache
- On Vulkan, the animated title-menu background, the cached HUD and the line graph's cache now work as they do on OpenGL.

### P2148 Vulkan preview: reflections, normal maps and missing effects
- On Vulkan, map surfaces and props now show their reflections and bumpy lighting, and mirror water, reflective signs, window imposters, the portal gun, weather and winter effects now draw.
- OpenGL remains the default and is unchanged. Vulkan is still a preview and runs slower than OpenGL on most maps.

### P2147 Higher FPS on Linux with NVIDIA
- On Linux with an NVIDIA card, the GPU now starts on each frame while the game is still preparing it, instead of waiting until the end. Canals runs about 15% faster and surf_fairy about 6%, with better 1% lows. Nothing looks different.
- Set r_gl_midframeflush 0 to turn it off. Windows and other drivers are unchanged.

### P2146 Higher FPS on every map
- A rendering shortcut that was turned off in 0.1.76 for drawing walls through walls is fixed and back on. Canals runs about 7% faster with better 1% lows; other maps gain a little.
- Set r_chainlist 0 to turn it off.

### P2145 Correct shadows next to portal doors
- Looking at a portal door, like the ones on Canals, no longer removes the sun's shadows in front of it.

### P2144 Vulkan preview: closer lighting, skies and effects
- On Vulkan, Source maps now look much closer to OpenGL: prop colours, sunlit terrain, sky smoke, fading layers, underwater views, bloom and colour grading.
- OpenGL remains the default and is unchanged. Vulkan is still a preview and runs slower than OpenGL on most maps.

### P2143 Smoother first runs on Tensor2 and Demise
- surf_tensor2 and surf_demise also prepare their shaders on the loading screen now, removing hitches on a first run and as you spawn. Loading time is unchanged.

### P2142 Smoother first runs on Pantheon and Boreas
- surf_pantheon and surf_boreas now prepare their shaders on the loading screen like Canals, so a first run no longer hitches as new surfaces come into view. Loading time is unchanged on Pantheon and about half a second longer on Boreas.

### P2141 Smoother first runs on Canals by default
- Canals now prepares its shaders on the loading screen by default, so a first run, or the first after a game or driver update, no longer stutters. Only that load takes a couple of seconds longer; later visits load as fast as before.
- Set r_mapready_routeprepare 0 to turn it off. OpenGL only.

### P2140 Smooth small camera snaps from swinging doors
- Small sideways corrections from a moving door now ease instead of snapping the camera. Movement and collision are unchanged.

### P2139 Clarify why a finish failed the input check
- The finish message now says an input change was detected without implying the game switched modes or that another program caused it. Ranking rules are unchanged.

### P2138 Fix the checkpoint routes on bhop_cooksassistant and agtricks
- Collect all four ingredients to finish bhop_cooksassistant. The castle's soft barriers slow you down on the way in until your ingredients are ready.
- On agtricks, complete the checkpoints before returning to the start to finish. Jumping straight into the finish no longer counts.

### P2137 Replace broken light sprites with a soft glow
- Missing or unreadable glow textures no longer draw large purple checkerboards on maps like surf_tensor2. The game draws a built-in soft glow instead and still uses the original when it loads.

### P2136 Keep lobbies responsive during bulk save deletion
- Deleting many saves now spreads cleanup across server frames and takes turns with other players' deletions. Large lists take longer to clear, but cause fewer interruptions for everyone surfing.

### P2135 Open the starting doors on ahop_coast
- Both leaves now swing open from either approach, block movement where the actual doors are, and reopen if a player blocks them while closing.

### P2134 Type in chat without opening the console
- The key above Tab now types both forms of the Russian letter yo while chat is focused, in-game and on the main menu. The same key still opens the console when you are not typing in chat.

### P2133 Reopen the floating console after clicking X
- Pressing `~` reopens the console without immediately closing it, even if the pointer is still over the X.

### P2132 Make it clear when F3 sends your report
- Write one report, then send it now or play for 30 seconds to send it automatically with network timing. No second Send needed.
- F3 shows your report number after it goes through. If there is no confirmation, retry without recording again or go back to your draft.

### P2131 Find Steam textures and models across libraries
- An old or incomplete game folder no longer hides a working Steam install in another library. CS:S can stay on a different drive from World of Surf.
- Maps that need CS:GO Legacy can use either the Legacy beta or the separate Legacy app. Modern CS2 alone does not include the Source 1 assets those maps need.

### P2129 Fix pasting into F3 reports
- Pasting into Subject or What happened no longer doubles every character.

### P2128 Keep torches lit when the flame texture fails
- Torches no longer draw black squares when the Source flame texture fails to load. They use the built-in fire effect until the texture is ready.

### P2127 See which games a map needs
- Hover over a game icon on a Maps card to see the full name of the required game.

### P2097 Counter-Strike: Source times on And Subscribe and Vertigo
- The leaderboard now shows Counter-Strike: Source times for surf_and_subscribe and surf_vertigo, including Vertigo's bonuses. They stay separate from World of Surf times and rankings.

### P2095 More Counter-Strike: Source times on the leaderboard
- Counter-Strike: Source times for more maps, starting with Hallow, Insomnia and Nightingale, now appear on the leaderboard and keep updating. They stay separate from World of Surf times and rankings.

### P1903 Developers can try another movement mode on a lobby for one map
- Players with the Developer tag can switch a lobby to an experimental movement mode (Half-Life 2, AG or CS 1.6) from the game mode menu. Everyone gets a 10 second warning first.
- The mode lasts until the map changes, and each map can have one. Runs in these modes are unranked and are not recorded on lobbies.
- Clean full runs in progress are paused and can be resumed in the mode they began in.

## 0.1.83 2026-12-04

### P2126 Load big Source maps faster
- Maps such as Canals and Fairy load several seconds faster without lowering lighting quality or reducing shader preparation.

### P2125 Optional Canals shader warm-up on OpenGL
- For a smoother first run on Canals, enter r_mapready_routeprepare 18 in the console before loading the map. It can spend longer on the loading screen to avoid shader hitches during play.
- The option is off by default and doesn't change rendering quality. If you've already played the map and have a warm shader cache, leave it off.

### P2124 Compare runs from the leaderboard
- Click Compare beside Line to turn on the Comparison HUD against that recording. Pick another row to switch targets, or click the active button again to turn it off. Your Line checkboxes stay as they were.

## 0.1.82 2026-12-04

### P2123 Keep speed through ramp seams
- Fixed a collision bug that could treat the seam between ramps as flat ground or clip your speed against the wrong face. This fixes the three snags on surf_skatelife Bonus 1 without removing real landings or bevels.

### P2122 Fix paint and rampwear on Vulkan
- Paint sprays in circles instead of squares, and rampwear no longer turns ramps blue.
- Vulkan handles heavy streaming allocations without passing failed buffers to the graphics driver.

### P2121 Restore two-way portals on bhop_2006isback
- The portals between stages 2 and 3 and between stages 3 and 4 now show the destination and work in both directions. The client predicts the crossing without waiting for the lobby server.

### P2120 Predict the rings and key on Chaos and Deadline
- Your client now predicts the rings in surf_chaos and the last key in surf_deadline. A valid route no longer briefly looks like a failure teleport while the lobby catches up. Missing a ring or the key still sends you back.

### P2119 Restore the moving obstacles in surf_funhouse_v1
- Funhouse's pendulums, sliding platforms and other moving obstacles move again. The client smooths their movement, and the moving teleports travel with their brushes.

### P2118 Restore missing walls on bhop_anomalous
- Lobby clients can see and predict collision with the map's brush walls again. Rejoin an updated lobby to get the fix; no client download is needed.

### P2117 Open the stage 8 gate on surf_vegetables
- The floor trigger now opens the gate to stage 9. The gate closes again five seconds after it finishes opening.

### P2116 Reframe as the next ramp is painted
- Add paint looks ahead and glides with the brush on connected ramps. After a big gap or around a blocked corner, it cuts to the new ramp as the paint arrives instead of flying through the map.

### P2115 Paint a run from the scoreboard
- Choose Add paint next to Lines on a run with a demo. Your Player HUD paint brush marks the ramps the rider touched, including overhead ramps on a headsurf.
- A HUD-free overview follows the painting from behind the rider's approach. Press Esc to return to play early; the paint stays on the map until you clear it or leave.

### P2114 Keep player updates in busy server snapshots
- QuakeWorld servers leave room for player state before sending optional stats. This prevents near-full snapshots from carrying only the previous player position. No client update is required once a server runs the fix.

### P2113 Portal guns and clearer sharing
- Type `!portalgun` or `!portalgun2` in chat to equip either gun and enter Practice. This works on solo local Source maps and lobbies with portal Practice enabled, without changing cheats or network settings.
- Place both portals, then choose Share > Share portals (Practice). The guest gets an offer card, and both players get feedback when it is answered or ends. If a portal, paint, layout, or save share is blocked, the game tells you why.
- Equipped weapons use mouse 1 and 2 for primary and secondary attack during play. Your saved bindings are unchanged and take over again when you drop or disable the weapon. Set `cl_weapon_mouse 0` to keep using your usual attack binds.

### P2112 Live speed cap and lobby readback
- On GoldSrc and stock HL2 movement, the host can change `sv_maxvelocity` live with `sv_cheats 1`, even on maps without zones. Turning cheats off restores the normal cap.
- The console shows the server's `sv_maxvelocity` when you join. Type `sv_maxvelocity` to check it again at any time.

## 0.1.81 2026-12-03

### P2111 Import local GoldSrc maps on Linux
- Open Maps > Library > GoldSrc and choose Import local maps to scan extracted map folders and ZIP or RAR archives. Imports appear in the finder and work offline.
- Imports leave your originals alone, skip duplicate maps, and stay separate from same-named Source maps. Installed Steam assets load as needed; the finder warns about missing assets.

### P2110 Find and manage Story and Event maps
- Search by map name in either ladder, with chapter order and trophy unlocks unchanged.
- Where enabled, linked Developer accounts can add, unlist or relist maps and edit medal rules and chapter unlocks in-game. The editor shows empty map slots and missing medal rules.
- A Platinum challenge, where configured, is worth four trophies.

### P2109 Vulkan preview: improved water, skies and props
- Vulkan now includes the shaders it needs for these Source maps. Expect closer water, fog, sky, and prop lighting on Tensor2, Demise, Coast, and Canals.
- OpenGL remains the default. Vulkan is still a preview and can run slower, especially in the Demise forest.

### P2108 Report bad ping or stutter from the game
- Press F3 and choose Record + send network check. Keep playing for 30 seconds; the game sends timing and FPS data to the reports inbox without a screenshot. You can discard a recording or retry a failed upload.

### P2107 Zoner badge grants zone publishing
- A linked, unbanned account with the Zoner badge can submit zones from the zone editor. No separate Zone Admin grant is needed.

### P2104 Search the admin Accounts page
- Find players by name, SteamID, badge, item, account status, or note. The page now explains which badges are recognition and which permissions allow publishing.

### P2103 NaissanceE keeps its authored lighting
- NaissanceE loads its realtime lights automatically. OpenGL combines eligible prop lighting passes to reduce draw work without turning off lights or trimming distant props.
- Strata static props can render at their authored scale on each axis. Ranked collision and movement rules are unchanged.

### P2102 Portal guns in lobby Practice
- `portalgun` and `portalgun2` equip a gun in the lobby. They automatically use your Steam install of Portal or Portal 2 if available, or the built-in gun model if not. No cheats or manual mount required.
- Place both portals, then use Share > Portals or `share portals <player slot>` to invite someone. They must accept. The owner and guest enter Practice; other players keep their ranked runs.
- Your own portals stay blue and orange. Other players' pairs use different colours, even when shared with you.

### P2101 Aligned network rates in net_graph
- Both rate rows put In first and Out second, with the columns lined up. Bandwidth is shown only in kB/s.

### P2100 Global chat drops the misleading [menu] label
- Cross-lobby messages no longer show [menu] before the sender's name. The sender's map or course still appears when provided.

## 0.1.80 2026-12-02

### P2096 Smoother fast turns with LateWarp 2
- Wayland OpenGL LateWarp 2 smooths the jump when a fast turn reaches the angle limit. Optional `r_latewarp_overscan` (0-25 percent per edge, off by default) adds scene coverage without changing displayed FOV.

### P2094 Portal Practice and clearer portal apertures
- Fixed distant portal apertures flickering against walls in OpenGL.
- On servers that enable portal Practice, use `portalgun` to equip it. Place both portals, look at a player, and choose Share portals from the Share menu (F by default). Only players who equip a portal gun or accept a share enter Practice.
- The bundled lobby profile now enables portal Practice. Existing hosted lobbies need a separate server update.

### P2091 Replay video hides net_graph and lets you tune motion blur
- HUD Hidden now keeps the network graph out of the video and restores it when recording stops.
- Film blur uses more subframes. Choose Custom to adjust how many subframes are rendered and how long the shutter stays open, without changing the video's frame rate. Motion blur needs FFmpeg.

## 0.1.79 2026-12-02

### P2093 Upload and download speeds in net_graph
- `net_graph 1`, `2`, and `3` now show measured outgoing and incoming traffic in bytes/s and bits/s, alongside the existing packet counts. Server rate limits are unchanged.

### P2092 The bridge train is visible on ahop_coast
- The tanker and freight cars now render on the bridge. Other maps with props that fade by size on screen use the same fix.

### P1954 Less frame time spent on movement prediction at high ping
- The client reuses more prediction work when collision geometry has not changed. This can improve FPS in high-ping lobbies without changing movement rules or reducing network latency.

## 0.1.78 2026-12-01

### P1953 Replays no longer fishtail
- Replays of short runs, such as bonuses and stages, now line the runner's view up with their movement. Before, a runner with a high ping looked like they were fishtailing.
- Newer runs usually match each view to its exact tick. Other runs use a closer match that works on short runs too, so you can just watch them again.
- If a run was restarted or loaded from a save, its replay should no longer show the view from the part that was replaced.
- If you finished a run more than once, views that clearly don't fit the finish you're watching are left out.
- Around teleports, the view and the movement now turn together more closely. Playback skips ahead much less at the start.

### P1948 Your player colours stay yours
- The body colour you pick is always the one you wear, even when another player in the lobby has the same one.
- Your body and belt are separate choices. With a linked account they follow you to other lobbies and installs.
- Auto now gives you the same colour every time, based on your account or install. It changes your body only, not your belt.

### P1947 Grass and other see-through detail sprites keep their softness
- On maps whose grass is meant to be see-through, such as ahop_coast, it no longer gets cut to hard edges or thins out before its real fade distance.

### P1944 Glove, shadow, water, particle and texture fixes
- Skin under fingerless gloves no longer turns black on maps that bring their own arm textures.
- Fixed a fault in blob shadows found from a crash report. Shadows set to 2 still means shadow maps; any other value above 0 sets how dark blob shadows are, up to 1.
- In Source map water, the old Quake whole-view wobble is gone. Maps with their own underwater effect now show it on OpenGL.
- See-through surfaces in thick fog no longer glow brighter than the fog.
- Glowing particles no longer darken what is behind them at the end of their fade.
- Blocky textures stay crisp up close and are smoothed in the distance (OpenGL).

### P1943 HUD editor scrolls instead of shrinking, and a resizable strafe bar
- When the HUD editor is taller than your window, its list now scrolls with the wheel or the scroll bar and the text stays full size and sharp. The title, reset all and done always stay in view.
- The Strafe bar settings have new Width and Height sliders, from 25% to 400% of the normal size. The bar's text keeps its own size.
- With the pointer off the panel, the wheel still does what you bound it to.

### P1930 Clearer view out of Source water
- Looking up out of a pool no longer covers the dry scenery above it in underwater fog (OpenGL).

### P1929 Portal gun for Practice
- In Practice, place two portals and carry your momentum through them. On servers that enable portal guns, other players can see the held gun, shots and portals.
- You can invite another player to use your portals in Practice. Portal-assisted attempts do not count toward the ranked board. Lobby hosts must opt in.

### P1902 Jargon's third-person rider and TAS ghosts
- Overview shows the rider facing their aim at the start of the search, not the next waypoint. Chase follows the rider's current aim, even when they surf sideways.
- Automatic race ghosts stay out of TAS runs. Switching between the search camera and the route editor no longer draws both rider models at once.

## 0.1.77 2026-11-30

### P1942 Smaller updates from the server
- The movement-prediction data the server sends with every update now uses a compact binary form, about half its old size: around 10 bytes less per update, a fifth of a quiet one.
- Older games and servers keep the old form automatically.

### P1941 Steadier lobby traffic and colours with many players
- With more than 12 players, avatars and chat names no longer keep changing colour. Players who share a colour now keep it until one frees up.
- Busy lobbies send player poses spread evenly over the ticks instead of all at once, so updates stay small and smooth. A test lobby of 25 sent about a third less data.

### P1940 More Momentum bhop times and replays on the web leaderboard
- The Momentum importer now finds bhop boards even on maps whose names do not start with bhop_.
- Half-Life 1 physics runs have their own Momentum BHOP-HL1 board on the website, separate from standard bhop. Available replays stay with their original times.

### P1939 Lobbies no longer cut your updates if you never changed rate
- If your game still uses the old default rate of 30000, lobbies now raise it to 200000 while you play there. Your saved settings are not changed, and any other rate you set is kept.
- cmd rate now tells you whether choke came from your rate limit or from packets arriving bunched together. Raising rate only fixes the first one.
- cl_status shows the right packet and byte rates after a stall; it read up to four times too high before.

### P1938 The refresh-rate camera warp now works everywhere, including timed runs
- r_latewarp 2 (and r_latewarp_pos) no longer needs cheats, and both r_latewarp modes now keep working while a run is timed and recorded. Your run records what the game simulated, and notes which warp setting you used.
- The setting in force when a run starts is used for that whole run; a change takes effect at your next run.

### P1937 Experimental: the refresh-rate camera warp follows your movement too
- New console option r_latewarp_pos 1, used with r_latewarp 2: between game frames, the picture now also moves with you, not only turns, so surfing and strafing look smooth at your monitor's refresh rate.
- Edges where near and far objects meet can stretch slightly while you move fast. Off by default; cheats only for now, like r_latewarp 2.

### P1936 Frame rate never drops under the tick rate, even with the window unfocused
- Your frame rate now stays at least at the server tick rate everywhere: 66.67 on surf, 100 on bhop. This also covers the lower limit used while the game window is unfocused (cl_idlefps), which could drop you to 60.
- On a server with sv_cheats 1 you can set lower limits again.

### P1935 More room for full-speed updates in busy lobbies
- The default gameplay rate is now 200,000 bytes per second on the client and server. This gives larger updates room without changing the movement tick rate. Lower custom rates still work.
- net_graph now shows server choke separately from packet loss. If both In and Out are low with no choke, check your client frame rate too.

### P1932 More Source map textures and prop skins load
- Half-Life 2 episode textures now load automatically from Momentum or your Steam install. This fixes the missing tile in surf_rampbug without a manual mount.
- Props that name a texture by its full materials path can now use the copy packed in the map. Three prop skins in surf_hallow are fixed; the warning still reports the remaining missing custom material.

### P1931 Finish messages explain why Steam ranking was unavailable
- The finish banner and results card now distinguish an unrecognized lobby address (which can happen with a proxy or VPN), an unverified Steam link, and an install that is not linked to Steam. Ranking rules are unchanged.

### P1928 Experimental camera warp at your monitor's refresh rate (needs cheats)
- New console option r_latewarp 2 (Linux, Wayland): between game frames, the newest frame is turned to your mouse at your monitor's refresh rate, so turning stays fresh up to 360 Hz even when the game draws fewer frames.
- It only runs where cheats are allowed (a local game, or a server with sv_cheats 1); everywhere else it acts as r_latewarp 1. The HUD and viewmodel stay put. r_latewarp_stats shows presents per second.

## 0.1.76 2026-11-29

### P1926 Missing walls and other stages showing through fixed
- Fixed maps drawing wrongly since 0.1.74: parts of the level you are in could be missing (the start of surf_cement), and walls from other stages showed through (surf_kitsune2). Frame rate at those spots is back too.

### P1925 CS:S content loads automatically when installed
- If Counter-Strike: Source is installed, its content now loads automatically, as in Momentum Mod, even when your game list file does not name it. Maps using CS:S textures and props no longer show them missing.

## 0.1.75 2026-11-29

### P1924 Maps screen Library switch clicks where you click
- The Library switch on the Maps screen (both, momentum, cs:s, goldsrc) now picks the option you click. Before, a click could land one option to the right, which made momentum hard to pick.
- Choosing goldsrc no longer moves the filters around, so you can switch straight back to the other libraries.

### P1921 Ramp marks on by default
- Ramp marks (the cosmetic scratches on ramps) are now on by default. Ramp dirt stays off; both are under Ramp marks and Ramp dirt in the settings.

### P1919 Props lit by each lamp, as in Source
- Barrels, cans and other props without baked lighting are now lit the way Source lights them: each nearby lamp from its own direction, so props get a lit side and a shadowed side instead of looking flat.
- r_srclight 0 brings back the old prop lighting.

## 0.1.74 2026-11-29

### P1920 No false prediction-error report when you resume a run
- Resuming a paused run no longer files and sends a prediction-error report (and earns a report point) for the move back to where you paused.
- The same goes for a save load sent the slow way, Teleport on the scoreboard, zone_goto and stage or bonus warps typed as chat.

### P1918 No sun through walls; the sun stays behind hills
- Sunlight no longer leaks through as a thin bright line where a wall meets the ground or a slope.
- The sun and its glow are hidden by hills, trees and buildings in front of them, instead of shining through their edges.

### P1917 Props catch their lamps' light
- On maps with cascade sun shadows (bhop_canals), props under lamps now light up on the side facing the lamp, with lit lids, edges and rims, instead of looking flat and evenly lit.

### P1916 Lower mouse latency on Linux (Wayland)
- On Linux under Wayland with vsync off, the game now reads your mouse when each frame starts instead of only after the previous frame was shown: turning is about 2 ms more responsive with a frame cap (250 fps).
- The optional late camera warp (r_latewarp) no longer glitches for a frame when the window is resized while it is on.

### P1915 Bloom no longer darkens the picture
- With bloom on, the automatic exposure ignores the bloom glow, so turning bloom on no longer dims the whole scene on Source maps: only bright areas glow and blow out, as in Momentum.

### P1914 Optional late camera warp (off by default)
- New console option r_latewarp 1 (OpenGL): just before each frame is shown, the picture is turned to your newest mouse movement, so turning looks up to a frame fresher. The HUD and viewmodel stay where they are.
- It switches itself off while a run is being timed and recorded, in menus, and wherever the mouse does not turn the view. Off by default; r_latewarp_stats shows what it did.

### P1912 bhop_canals closer to Momentum
- Sunlight no longer leaks through as a bright line where walls meet the ground or ceiling in dark areas.
- Fog now follows the scene's exposure, so distant areas look less washed out and white.
- Bloom (if you turn it on) glows white around the sun instead of yellow.

### P1911 Higher frame rate on every map
- Higher frame rate on every map, with an identical picture: bhop_canals runs about 2-9% faster depending on the spot.
- The renderer no longer walks all of the map's geometry twice per view, re-finds the map areas of entities that have not moved, or looks settings up by name each time the game asks.

### P1910 Sprite culling costs less
- The new sprite culling no longer spends part of its saving re-checking large sprites and light shafts against the map's visibility data.

### P1907 Faster sprite-heavy maps
- Sprites, light glows and light shafts hidden behind the map's walls are no longer drawn or checked against the sky and for glare: bhop_canals runs about 10% faster on the same route, with an identical picture.
- The on-screen mouse trail costs half as much to draw.
- The first bhop_canals run on a fresh install or after a graphics driver update hitches less: more of its shaders are prepared while the map loads.

### P1909 Edit a lobby map without re-uploading it
- Mapper Admins can use F8 to load the current lobby map, change its Momentum and Counter-Strike: Source main and bonus ratings, and pick a screenshot for its thumbnail.
- Publish changes keeps the map file and zones intact. Updated lobbies pick up the ratings without a map restart.

### P1908 Maps filters as switches, centred labels
- The Maps screen's Tier and Sort choices are now segmented switches (like the leaderboard's Online / Local), Library is the leaderboard's WOS / Momentum / CS:S style slider, and Extra's options and ahop / kz-climb are on/off toggles.
- Text in buttons and pills is centred on its letters: all-lowercase labels no longer sit low.
- The main menu's top bar is back to floating titles.

### P1906 Tabs and keycaps in the new style
- The main menu's top bar is now one outlined tab bar, with Quit (and Disconnect, when connected) as buttons at its ends.
- Settings' section list and the Graphics menu's tabs use the same outlined pills, with centred labels.
- Key hints on the leaderboards, the results card, account linking and Settings share one outlined keycap.

### P1905 Smoother bhop_canals
- bhop_canals no longer hitches slightly four times a second: the game stopped looking for ambient soundscapes the map names but never defines.
- Maps with water or linked portals do a little less work every frame.

### P1904 GoldSrc maps in public lobbies
- Start an available GoldSrc map from the online map picker to join a lobby or start it on an empty one. GoldSrc lobby play is untimed for now.

### P1901 Net graph
- New net_graph console command, like Counter-Strike: Source's, drawn at the bottom right with no backdrop. net_graph 1 shows FPS with your 1% and 0.1% lows, then ping, jitter, the server tick, packets out and in a second, and packet loss.
- net_graph 2 adds a dot for every server packet (its ping), scrolling left one step per tick: red bars are lost packets, yellow ones packets the server held back, and orange dots arrived late or bunched.
- net_graph 3 also graphs your slowest frame between packets, so a frame rate stutter and a network spike line up. net_graphpos 2 or 3 moves it to the centre or left; net_graphheight lifts it.

### P1900 One button style
- Buttons, chips and tabs across the menus and the HUD now share one look: toggles, tabs and filters are outlined pills, and actions are one rounded box with go, danger and accent colours.
- Every button label is centred, and main-menu buttons no longer fade into the background.
- The HUD editor, key settings, tournament screens, zone editor, Settings and the Maps screen use the new look; the Graphics menu keeps its own.

### P1899 Smoother save practice
- Loading your save again after falling back into the start no longer freezes the game for a moment while it re-reads the save's files.
- Letting go of a save at speed no longer snaps you back and forward when the lobby answers a moment late.

### P1898 Correct shadows on skyless maps
- Removed the false sunlight shadow in the first room of surf_anubis and other Source maps without sky surfaces. Torch lighting and model shadows still work, and outdoor sun shadows are unchanged.

### P1897 Tournaments and reports on player stats
- Player stats (main menu and the in-game profile) now show tournament wins, tournaments played with your best place, bug reports and prederror reports, each with its own icon.
- A bug report sent with F3 while you are on a lobby now counts on your profile.

### P1896 Main menu leaderboard
- The main menu's leaderboard now looks and works like the in-game one: a solid panel, game tabs, mode chips, podium ranks, an age column, and a picture or initial for every player.
- It lists every stage and bonus of the map again, instead of only Main and a retry button.
- Search for a player or open your own profile from the leaderboard; clicking a row opens that player's stats, and Back returns to the board.
- Buttons and switches on the stats page are easier to see over the menu background.

### P1893 Player name colours
- Names above players now match the base colour of their avatar, even if the cross is a different colour.

### P1879 Clearer leaderboard tags
- Linux runs show a small Linux tag on the website, lobby and main-menu leaderboards: Linux cannot prove key presses and clicks came from a real keyboard and mouse. The run stays ranked.
- When the anti-cheat server turns them on, top runs missing evidence say "no evidence" and, on hover, which piece is missing. Runs from 21-28 Nov whose files a game bug lost say "upload lost" instead: not the player's fault.

### P1874 A restart starts the map fresh for you
- When !r, !m, !s or !b starts a new attempt, or you go back into the start, what the map gave you on the last attempt (a name or class some maps check, one-time triggers you already used) is reset, as if you had just joined.
- Restarting the stage you are on in the middle of a run keeps it, as it keeps the clock.

## 0.1.73 2026-11-28

### P1890 Menu highlights and the sky room sun
- The Movement mode list and the Graphics menu's buttons light up only under the pointer; before, every row and button looked highlighted all the time.
- With the 3D sky room turned off, the sun is no longer hidden by sky room scenery you cannot see.

### P1880 Faster bhop_canals with every effect on
- With every graphics effect on, bhop_canals draws about a fifth more frames a second: sun shadows, the 3D sky room, water reflections and sky sprites now skip work that has not changed since the last frame.

### P1870 Watch uploaded TAS runs
- Uploaded TAS runs on the in-game TAS board can be watched now: click the run, as with any other record.

### P1863 Saving while a load is still opening
- In a recorded run, saving right after a load while the save-lock is still held is now refused with a message (let go and move first).
- Such a save used to break the run's recording when it was loaded later.
- Loading an old save made that way now cancels the run ("the save's recording could not be restored") instead of leaving a recording the anti-cheat check rejects.

### P1862 CS:GO weapon workshop
- The knife, USP, Glock and scout load Counter-Strike: Source's models by themselves when CS:S is installed, without changing your saved game list.
- New Weapon workshop (type weapon_workshop or bind it in Keys) with two screens. Loadout: your knife, hands and sleeves, CS:S or CS:GO for the USP, Glock and scout, and a skin for your gloves and each gun. Clicking a gun equips it.
- Knife finish: real CS:GO finishes for your knife with wear float and pattern seed placed like in CS:GO, plus Custom placement to move, turn, scale and tint the pattern.
- The CS:GO USP-S, Glock-18 and SSG 08 play their CS:GO draw, idle, fire and inspect animations in your hands. The USP-S silencer comes off and goes back on.
- Finishes are lit by the map like the hands, reflect the nearest map cubemap, and use CS:GO's per-weapon scale, scope rules and normal maps. Wear goes from 0 to 1.
- View presets (CS:GO, Classic, Close) and sliders move the CS:GO weapons on screen: viewmodel_offset_x/y/z and r_viewmodel_fov_csgo. Left-handed weapons mirror the same offset.
- New key binds: slot1 (scout), slot2 (pistol, press again to swap USP and Glock), slot3 (knife), inspect and drop, under Game in Keys. Weapon workshop and Patch notes moved to Menus so every row fits.
- Finishes and models are read from your own CS:GO Legacy install. The old Fade, Web and Marble knife looks are replaced by the real finishes; a saved one carries over.
- 13 more CS:GO faction arms under Hands.

### P1861 CS:GO gloves
- Choosing a CS:GO glove or hand style in the knife menu no longer risks crashing the game.

## 0.1.72 2026-11-28

### P1854 Run uploads on Windows
- Large run uploads over HTTPS no longer stall halfway on Windows, and an upload cut off by a dropped connection is retried.

### P1853 Your settings survive a bad download
- A file downloaded from a server can no longer make the game skip your saved settings at the next launch.
- Your own autoexec file now runs at startup, as in other Quake games. Autoexec files downloaded from servers never run.

### P1852 Missing water textures on surf_utopia
- With texture replacement on, the pools draw translucent water instead of a pink-and-black checkerboard when the original water material is missing.

### P1851 Reset after finishing and disconnect from a server
- Reset (!r) returns to the map start after you finish a run. Mid-run resets still return to the current stage.
- Type !disconnect in game chat or click the red Disconnect button to the left of Lobbies. The button is only shown while connected.

### P1850 Tournament buzzer beaters and map picks
- Tournament draft cards give Tier and Stages priority over the name of the player who picked or banned the map.
- Buzzer beaters are on by default. Eligible runs in progress can finish in up to two minutes of overtime. Hosts can change the setting or save their choice as the default; competitors can vote to skip overtime from F6.
- Tournament map pools prefer the Momentum build and its tier. The CS:S build is eligible only if the map does not exist in Momentum. Eligible tournament times still count on the normal leaderboards.

### P1847 Second keyboard turn speed
- Bind +left2 and +right2 to optional turn keys and set cl_yawspeed2 to choose their speed. Existing turn keys stay the same; the two speeds do not stack.

### P1846 Compact tournament standings
- Tournament standings stay on the left and clear of the run timer. The dark background is gone, and long names shorten without pushing times out of view.

### P1845 Player badges and mapper uploads
- Mapper Admins can publish maps with F8. The badge does not give access to the zone editor or admin panel.
- Players who compete in a live round during the tournament beta earn the Tournament Tester badge, even if they do not finish the round.
- Player badges are visible on profiles in the main menu and in game. The account admin page now keeps badges and items in one Manage menu per player.

## 0.1.71 2026-11-26

### P1843 Correct prop shading
- Fixed featureless white patches on some map props while keeping their textures, sunlight, reflections and shadows.

### P1838 Faster lobby map changes
- Large map libraries use a larger filename index, reducing filesystem work during map changes without changing collision or movement.
- Empty ordinary lobbies announce readiness faster. Routine cleanup waits until the map is ready and pauses while a client is joining or playing.
- Joining a requested map no longer waits for an unrelated whole-library timer scan. Reserved and custom lobby policies remain unchanged.

### P1837 Faster leaderboards and zoning
- Leaderboards keep a saved catalogue ready while one background refresh updates it. The map list starts with 100 rows; Show more adds the next 100. Search and sorting still cover every map.
- Player and picture indexes are primed before the new website worker accepts traffic. Searches retain full counts without copying an unbounded result list.
- Run-viewer code downloads only when you open a run. Retry stays on the requested run, even after a failed navigation.
- Zoning fetches lightweight availability and independent history updates, skips unchanged redraws, and keeps last-good status if a live service fails.

### P1832 Map-authored prop lighting references
- Safe static map props can follow their authored lighting reference without moving or drawing twice. Unsupported references and older engines keep normal rendering.

### P1831 Broader zone review proposals
- A retained public map catalogue can select native bhop names without the usual filename prefix. Unlisted source files are excluded and reported by count only.
- An explicit offline mode can propose boxes for concave or unusual native zone rings and pad thin heights, with exact changed bounds and prominent timing-risk reports. Strict conversion remains unchanged.
- Review downloads are not calibrated ranked zones. Unsupported routes stay blocked with original backups; existing upstream zones remain untouched.

### P1830 Less work for distant smoke volumes
- Smoke volumes outside the visible parts of a Source map no longer generate billboards. Staying still also reuses their particle ordering; the smoke grid, lighting, motion and transparency are unchanged.

### P1829 Shavit zone review copies
- Added an offline exporter that keeps the original native zone files and produces missing-map Shavit Surf JSON review candidates, with per-map warnings and no changes to existing upstream files.
- Unsupported shapes and routes are refused rather than silently changed. CS:S timing/restart checks and source-data permissions are required before publishing the results; this is not a ready-to-install bulk zone update.

### P1828 Counter-Strike: Source labels
- Imported boards, profiles, map tiers, replay messages and guide-run prompts now call the game CS:S or Counter-Strike: Source. Map filenames and source attribution are unchanged.

### P1827 Checkpoint runs can be verified
- New supported segmented recordings keep the movement state needed to check checkpoint loads, including held and repeated loads. Old saves still load normally; missing recording evidence is not invented.

### P1825 Reflections on more Source materials
- Materials that set their reflection tint in Source's {r g b} form (surf_thesteve's graffiti ramps and walls, about one map in ten) reflect their cubemap again; before, they had no reflection and their bump detail looked flat.

### P1824 Missing textures get a surface
- Missing Source textures now get broad bricks, concrete, wood, metal, glass, grass, or cracks over their existing fallback colour, making flat ramps and walls easier to read.
- Brush faces use a fixed world-space pattern size rather than stretched texture coordinates. Set hl2_missingpattern 0 before loading the map to bring back plain colours.

### P1823 No far-away ramps in the sky
- Big brush ramps far outside what you can see (surf_thesteve's floating blocks seen through the sky from stage 3) are no longer drawn: an object that large is now checked by the parts of the map it touches, as Source does.

### P1822 !s ends a segmented run
- Typing !s with the stage you are on during a segmented run (one you loaded a save into) now ends that run and starts a fresh attempt at the stage, instead of restarting it on the old run's clock. Clean runs restart the stage as before.

### P1821 Who is on the server, where and how fast
- New HUD panel, Players: everyone on the server in plain text, the stage each is on (stage 3/5, start, finished) and their run clock counting live. It shows when someone else is on; turn it on or off, move it and size it in hud_edit.
- The leaderboard's IN THIS SERVER list and its Players view now show the stage each player is on.
- Stages and run clocks need a server on this update; on an older one the lists show names as before.

### P1814 Glass looks like glass
- Windows and other see-through surfaces on Source maps blend the way Source draws them: a dirty pane over a dark room looks milky and hazy instead of showing the room sharply (bhop_canals barn windows).

### P1813 No sunlight leaking at wall edges
- On Strata maps such as bhop_canals, thin strips of sunlight no longer leak along the foot of walls and the edges of beams in shaded areas (under the overpass, inside the barn).

## 0.1.70 2026-11-24

### P1812 Solid props are solid (mover 17)
- Solid Source props such as bhop_canals' corrugated metal ramp now collide through their real physics shape, so you walk up and over them instead of sinking through or sticking inside. Runs record movement version 17.

## 0.1.69 2026-11-24

### P1820 Map downloads and a tidier website
- Every map on the website leaderboard has Download map and Download zones buttons; files save under the map's own name.
- The Zoning page has a Map button on every map still to zone, and a Zones button on each recently zoned one.
- The TAS uploads page now looks like the rest of the site and has the same menu, including Download and Log in.
- The 3D run viewer page has the site menu too.

### P1811 Brighter, truer reflections
- Cubemap reflections on Source maps follow the exposure and add their light the way Source does: windows and metal reflect more of the sky.

### P1810 Tree and prop detail levels
- Source models with detail levels (bhop_canals' oak trees and many HL2 props) switch to simpler versions at a distance where Source does, which looks the same as Momentum and saves GPU time.

### P1806 TAS uploads on the leaderboard
- Uploaded TAS runs now show on the leaderboard's TAS tab, on the website and in the game, a few minutes after they are published.
- The TAS upload site keeps you signed in with Steam for 30 days, renewed each day you visit. Sign out signs you out on every browser.

## 0.1.68 2026-11-24

### P1805 Props lit by the map's lamps on Strata maps
- On Strata maps (bhop_canals), barrels, cans and crates without baked lighting are lit by nearby lamps again, as in Momentum, instead of drawing black.

### P1804 The sun hides behind hills
- The sun's glow now fades as hills, buildings and the 3D skybox cover it, instead of shining through them.

### P1803 Lit smoke
- Smoke volumes take the light around them: no more glowing smoke in dark corridors.

### P1802 Tree cards cast shadows
- See-through foliage props (bhop_canals' flat tree cards) cast their branch shadows in the sun.

### P1801 Fix: crash changing shadow quality
- Fixed a crash when switching shadows from cascades to blobs on some Source maps.

### P1800 Missing props drawn
- Static props with inverted fade distances (bhop_canals' driftwood logs, rebar, cleats) draw again.

## 0.1.67 2026-11-24

### P1799 Map uploads: zones optional, a Zone editor tab
- Map admins can upload a map without a zone file: the upload window asks "Are you sure? This map doesn't have a zone file." first.
- A map whose zones were already published can be uploaded under its own name; zones sent with the upload replace the server's, which are kept.
- The upload window has a Zone editor tab that opens the picked map in your own game with the zone editor, and the zone editor has a Map upload tab back.

### P1798 TAS uploads from bots built on KSF files
- The TAS upload site takes a run whose file still carries a downloaded KSF or Momentum replay's header, as some TAS bots write it; a copy of someone's real run is still refused.

### P1797 Every TAS run in the Upload tab
- The TAS menu's Upload tab lists all your TAS runs on every map, a page at a time, including older runs and bot runs placed in data/runs.
- An Open folder button opens the folder with your runs (in a game you host).

### P1796 Jump + duck on one key
- New bind +jumpduck: one key jumps and holds duck, for crouch-jumping at a run's start. It counts as one key press. Set it in Key config under Movement (Jump + duck).

### P1785 No colour banding
- The 3D view is drawn in high precision and written to the screen with a fine, still dither, so dark gradients and soft glows no longer band (r_dither 0 turns it off). Blacks stay black.

### P1784 Light shafts and glows follow the exposure
- Light shafts, sprites and particles brighten and dim with the scene's auto-exposure, and the barn shafts on bhop_canals add light the way Source does, so they no longer show as a bright fan indoors.

### P1783 Sunlit props catch the sun properly
- On Strata maps, props without baked lighting take the real sun per pixel and are shaded by the sun shadows: bhop_canals' corrugated ramp shows its ridges like in Momentum.

### P1782 Bump detail on props by default
- Props with bump maps show their surface detail in shade by default (hl2_cubelight 1).

### P1781 Sharp sunlight everywhere on Strata maps
- On maps like bhop_canals the sun is drawn live under the shadow cascades instead of taken from the baked lightmaps: shadows stay sharp all the way, sunlit walls the bake had shaded light up, and bump maps on walls and ground catch the sun.

### P1772 Smoke volumes
- Smoke and haze volumes (func_smokevolume) are drawn the way Source draws them, like the haze over bhop_canals' basin (vbsp_smokevol 0 turns them off).

## 0.1.66 2026-11-24

### P1780 Sunlit props on Strata maps
- Static props on maps like bhop_canals catch the sun on their lit side again (Strata keeps that light apart from the rest of their lighting); shadows still fall across them.

### P1779 Street lamps no longer look painted
- Props no longer pick up a glow texture that belongs to another material with a similar name: bhop_canals' street lamps were white with black stripes.

### P1778 Barn light shafts point the right way
- The barn's light shafts on bhop_canals lean down from the skylights toward the sun patches again, not away from them.

### P1777 Indoor props as dark as in Momentum
- On Strata maps, props without baked lighting are no longer lit a second time by the map's lamps: bhop_canals' barrels, cans and crates drew far brighter than in Momentum.

### P1776 Blood decals no longer light up the floor
- Darkening decals such as blood no longer brighten the surface under them, and decals a map shows only when triggered stay hidden.

### P1775 Dark rooms stay darker
- Auto-exposure no longer opens dark rooms all the way: small skylights and sun patches count as bright, as they do in Momentum.

### P1774 Shadow colour on Strata maps
- Sun shadows on maps like bhop_canals keep the colour of the surface instead of a blue-green tint.

### P1773 Shadows stop fading as you approach
- Prop shadows no longer fade out and snap back as you walk toward them.

## 0.1.65 2026-11-24

### P1771 Glass reflects on Strata maps
- Windows and other reflective surfaces on maps like bhop_canals reflect the sky again: their own reflection images were black placeholders and the real ones are now used.

### P1770 Pale trees are dark again
- Trees, railings and other props whose material turns self-glow off no longer draw a pale, unlit copy over themselves (bhop_canals' oaks and bridge railings).

### P1769 Barn light shafts look right
- Light shafts no longer glow white from far away in fog, and keep their amber colour instead of turning pink.

### P1768 Bushes cast branch shadows
- With shadows on, bushes, fences and other see-through textures cast the shadow of their branches and bars, not a solid square.

### P1767 vbsp_autoexposure switches at once
- Setting vbsp_autoexposure 0 or 1 takes effect immediately instead of on the next map.

### P1766 Shadows stop switching off in front of you
- Shadows no longer disappear at a line ahead of you as you move: the shadow cascades blend into each other, are twice as sharp, and props keep their shadow as they fade out in the distance.

### P1765 Sharp world shadows on Strata maps
- On maps with Strata's sun shadows (bhop_canals) walls, pillars and buildings cast sharp sun shadows like Momentum, shadows reach their full length, and props shadow themselves. r_shadows_worldcast 0 turns the world's part off.

## 0.1.64 2026-11-24

### P1764 Source maps adjust their brightness like Momentum
- On Source maps lit in HDR (bhop_canals and many others) the picture brightens in dark places and darkens toward a bright sky, as Momentum does, within the map's own range. vbsp_autoexposure 0 turns it off.

### P1763 Bumpy props catch the sun
- Props with surface detail are lit by the sun per pixel: bhop_canals' corrugated metal ramp shows its ridges in the sunlight instead of a flat grey sheet.

### P1762 Sharper, longer shadows on Source maps
- With shadows on (r_shadows 2), Source maps use four shadow cascades: shadows near you are sharper and reach as far as the map asks (4000 units on bhop_canals). r_shadows_cascades 1 is the old single shadow map, a little faster.

### P1760 Prop shadows on Strata maps, and faster shadows on Source maps
- With shadows on (r_shadows 2), props cast the sun's shadow on maps with Strata's cascaded sun, as they do in Momentum: on bhop_canals the pipes, planks and blocks shadow the ground.
- On Source maps the shadow system no longer runs a lamp-shadow pass those maps cannot show: with shadows on, bhop_canals runs about twice as fast.

### P1759 Tinted props keep their tint
- A prop the mapper tinted is drawn in that colour: bhop_canals' barn light shafts are dim beams instead of white glare.

### P1758 Smooth HDR skies
- HDR skies (bhop_canals and other maps using Half-Life 2 skies) draw smooth and in their real colours, without the banded, dark green look.

### P1757 Going back to a save stays smooth
- The camera record of a save made on your run stays in memory across loads, so going back to it after trying a later save no longer reads it from disk (48 to 12 ms on a 6-minute run).

### P1756 Less stutter when saving and loading on long runs
- Saving on a long run no longer stalls a frame for the run line: the game writes it in one go, and the copy taken on the press is made the same way (a 6-minute run: a save's worst frame 80 to 18-31 ms).
- Loading a save you made on this run cuts the line back instead of reading it from disk (40-90 to about 12 ms), and the line then redraws a few milliseconds a frame so the frame rate stays even.

### P1755 Delete and goto answer on the press
- Removing a save updates the save panel's count and "run at" the moment you press, instead of a round trip later.
- `sl_goto` to the save you are on, the next, the previous, the first or the last is predicted like those keys, so it lands at once.

### P1754 The timer and the save panel follow your key at once
- Loading or stepping to a save shows that save's time on the timer the moment you press, held while you hold the key, instead of the old time running on for a round trip.
- The save panel's "3 / 7" and "run at" change on the press for saves, loads and steps too.

## 0.1.63 2026-11-23

### P1753 Save keys right after a save are instant
- Pressing previous, first, last or next right after saving no longer teleports you a moment later at ping: the step is predicted like a load, so it lands at once with no correction.

### P1752 Every lobby save keeps your run
- In a lobby, every save now keeps your run time and speed, up to 999 per map, so loading an old save carries on the run. Saving no longer copies your whole run each time, so a save is cheap however long the run is.

### P1747 Record a replay as a video
- Watching a replay, press "record video" on its bar: pick the size, frame rate, supersampling, motion blur and whether the HUD shows, and the game renders the run to an MP4 in your game folder's videos folder.
- Every frame is exact: the game steps one video frame at a time, so the video is smooth however slowly your PC renders it. Water and glass reflections go to full quality for the recording and back after.
- Motion blur is a real camera shutter (several in-between frames averaged) and off by default. Video files need ffmpeg installed (or beside the game); without it you get PNG frames and the sound.

### P1746 Map upload for map admins (F8)
- Map admins can press F8 in the main menu, a game they host or a lobby to upload a new map: pick the .bsp (or drag it onto the game window, or Browse), then a screenshot from that map's own.
- Set the tier, stages and bonuses, attach your zone file, and press Upload; a progress bar shows it going up.
- The map goes live for everyone: lobbies can load it straight away and it shows in every player's map list within a minute, with its picture.

## 0.1.62 2026-11-23

### P1751 Replays from the Local tab no longer wobble
- A replay of your lobby run opened from the Local tab drew your camera a ping early, so at speed the view turned before the body and looked wobbly. It is lined up with the movement again, as online replays already were.

### P1750 Old lobby saves say they are position only
- In a lobby, a save older than your newest 24 timed saves keeps where you were but not your run time or speed. Loading one now says so, instead of quietly dropping the run.

### P1749 No repeated downloads on ahop_coast
- Joining ahop_coast no longer tries to download the same five missing sounds on every connect. They were names from Source's sound scripts, not sound files, and are now skipped like other sound-script names.

### P1748 Solid ground on far-out maps
- On very large maps such as bhop_canals, some sloped walls and banks far from the map's centre let players fall through. They are solid now. Older recordings still replay exactly as they were made.

## 0.1.61 2026-11-23

### P1744 Boosters are your own
- A booster that switches itself off for a moment after use now does so for you alone: another player using it just before you no longer takes your boost away, and two players can launch off the same pad together.
- Speed pads also judge "you just arrived" for each player on their own, so someone standing in a pad no longer stops it boosting you.

### P1743 Start boosters predicted with ping
- Boosters that switch themselves off for a second after you leave them (surf_classics' stage 7 and stage 23 start boosters, and others ported the same way) were left to the server, so with ping the kick came late and the view snapped.
- Your game now predicts them, with the server telling it whether each one is armed.

## 0.1.60 2026-11-22

### P1741 Map pictures edge to edge
- The map list's pictures now run edge to edge down the list, with no gap around them; the rows are a little shorter, so more maps fit on screen.

### P1740 Favourite maps
- A star on each map's picture (and before the name in the compact list) adds it to your favourites; the new favourites chip under Extra lists only them.

### P1739 Game icons in the map list
- Maps that need another game (TF2, CS:GO, Portal 2...) show that game's own icon beside their name, taken from your Steam install; faded when the game is not installed.

### P1738 Story list text
- The tier and map type beside each Story map name are now drawn at a proper font size instead of a slightly blurry one.

### P1737 Report points
- Every prediction error report you send earns a report point (up to 20 a day). The report box shows how many you have and says +1 when one is sent, and reports sent before today count too.

### P1736 Toxic goop no longer flickers black
- On bhop_canals and other Source maps, slime and water that sit as their own object (like the canal goop) no longer flicker black as you move.

### P1742 Ping costs far less frame time
- With ping, the game no longer redoes your recent movement every time the server confirms it: when the server agrees with what your game predicted, it keeps the prediction, as Source does. Movement is the same.
- At 300 ms on the test PC: bhop_canals about 295 to 390 fps.

### P1733 Prediction reuses more of its work online
- With ping, the game stops redoing movement it already worked out just because something far away moved, another player moved, or the server's slightly-behind copy of you moved. Movement is exactly the same.
- Moving at 150 ms on the test PC: bhop_canals about 270 to 315 fps.

### P1731 HL2 water and materials as Source draws them
- Materials keep the settings Source uses on a modern GPU: HL2's canal water (bhop_canals) refracts at its proper strength and reflects players and props, the toxic slime gets its proper textures, and the Combine soldier skins load.

## 0.1.59 2026-11-22

### P1732 Dynamic shadows: faster, and closer to Source
- With dynamic shadows on (r_shadows 2), repeated props are drawn together again (faster), props no longer shade themselves, shadows take the map's own shadow colour, and on maps with baked sun shadows a shadow removes only the sunlight.
- New test setting r_exposure (1 = off) brightens or darkens the world and models like a fixed camera exposure; vbsp_exposure 1 takes it from each map's own exposure settings.

### P1730 A damaged replay file no longer freezes the game
- A replay or camera file with a corrupted turn angle could freeze the game's interface while opening or playing it. It now plays, with the damaged moments using the replay's own angles.

### P1729 Optional distance water
- New console setting hl2_water_lod 1 (with hl2_water 1): water far from you fades to simple water and skips its refraction render, using the distances the map gives. Off by default. Momentum always draws reflecting water in full, so this is an extra.

## 0.1.58 2026-11-22

### P1728 Story shows each map's tier and type
- The Story list shows each map's tier and type (Linear or Staged) beside its name, in fainter text.
- The panel for the selected level adds the mapper, the stage and bonus counts, and the Momentum/KSF tiers. (Akatosh's request.)

### P1727 Your own long replays open again
- Opening your own run from the leaderboard could shut the game's interface down with a "runaway loop" error when the run's camera file was very long (long sessions or high fps). It now opens, and the replay is unchanged. (Akatosh's report.)

### P1726 Windmills turn
- Props a map spins with a motor now turn as in Source: ahop_coast's windmill turns. Their collision is unchanged.

### P1724 Dynamic shadows follow the map
- With dynamic shadows on (r_shadows 2), shadows fall the way the map's shadow settings or its sun point, and props the mapper marked shadowless cast none.
- Switching dynamic shadows on in a running game no longer breaks prop drawing on Source maps.

### P1723 The map's own bloom strength
- With bloom on, a map's own bloom setting now applies (ahop_coast asks for very little).

### P1722 The sun lights movable props
- Movable props and players on Source maps now catch the map's sun where it can reach them, as in Momentum; shaded ones stay shaded.

### P1721 Decals where the map puts them, at their real size
- Signs, graffiti, ivy, stains and trash on Source maps now appear where the mapper put them, at the right size and the right way up.
- ahop_coast shows 45 of its 48 (was 18), bhop_canals 383 of 416 (was 80).

## 0.1.57 2026-11-22

### P1717 Props on Source maps lit as in Momentum
- Movable props (fences, crates, drums, signs and the like) on Source maps were drawn about twice as bright as in Momentum; on ahop_coast the fences glowed white. They now take Source's lighting and sit in the scene like the walls around them.
- Newer Momentum maps (bhop_canals and other Strata-format maps) now light their props from the map's own light instead of a flat grey.
- Player models are unchanged.

### P1720 Prediction stops redoing moves it already worked out
- With ping your game replays your recent movement every frame; it now reuses the moves it already worked out instead of recalculating most of them. Movement is exactly the same.
- Moving at 150 ms on the test PC: ahop_coast about 530 to 660 fps, bhop_canals about 270 to 320 fps.

### P1719 The sky's ocean stops drawing its own reflections
- Water in a map's 3D sky (ahop_coast's ocean) now uses the main view's reflection, as in Source, instead of drawing its own: about 6% more fps on ahop_coast, same picture.

### P1716 TAS uploads go up straight away
- A TAS run you upload appears on the TAS board at once, records included.
- Anything the physics check could not confirm (for example Jargon's save/load retries) is listed on the run's page, and the run is marked "not fully checked".
- A run whose physics looks wrong still waits for review, and runs the check refuses are still refused.

### P1715 Replay paths and run lines draw fast again
- Run lines (a replay's path, board lines, your trail, ghost lines) were being drawn the slow way since 20 Nov; on ahop_coast a replay's path cost about a sixth of the frame rate. They draw at full speed again, in lobbies too.

### P1714 Much higher frame rate in lobbies with ping, and on prop-heavy maps
- With ping your game replays your recent movement every frame, and each replay checked every solid object on the map. It now skips the ones your movement cannot reach.
- Moving at 150 ms ping on the test PC: ahop_coast about 330 to 550 fps, bhop_canals about 175 to 280 fps. Local games gain too. Movement itself is exactly the same.

### P1713 Teleport exits and invisible clip ramps play as in Momentum
- Holding jump as a teleport sets you down now jumps on that first tick at full height, as Momentum does. It used to jump a tick late (ahop_coast's stage teleports and water resets, and any map that drops you just above the floor).
- Invisible clip ramps and other brush props that Momentum collides as physics objects now have Momentum's shape: ahop_coast's long climb lands every hop on time instead of a tick late, and you no longer stand on the cut-down top of some clip wedges.
- Records and replays from older versions still verify with the movement they were set in. Players on older versions mispredict those spots until they update.
- TAS projects saved before this update cannot be reopened exactly: the movement they were made with changed.

### P1712 A new TAS best offers itself for the TAS board
- When a TAS run (Jargon or manual) beats your other saved TAS runs of that course, a box pops up where the F6 report box sits.
- F6 uploads it to the TAS board at once, F7 keeps it on your PC. Press nothing and it uploads itself when its 12-second timer ends.
- The TAS menu's Upload tab chooses what a new best does: Auto-upload (the default), Ask, or Off. The timer only runs while you can see the box.
- Runs the physics check clears appear on the board; a new record or anything it cannot clear waits for review, as before.

### P1711 Jargon starts like its guide run, and you choose what it aims for
- Jargon's start now replays a KSF guide run's prestrafe tick for tick, so it jumps where and as fast as the guide did (surf_sandtrap2 bonus 4 used to jump early and fall short of ramp 1).
- A guide run that starts already moving now gets the same start instead of Jargon's own run-up.
- Jargon's Tuning tab has Aim: speed, balanced or time. Time arrives sooner even a little slower (short courses); speed carries the most speed into every ramp (long courses).

### P1710 Older game versions are marked, not removed
- A run set on a game version too old to check for scripts or controller use stays on the board, with an "unchecked" mark beside the name. Nothing is removed; update the game to drop the mark on your next runs.

## 0.1.56 2026-11-21

### P1709 Hopping up slopes keeps your speed, as in Momentum
- Bhop and surf landings now match Momentum's current version: you land within 2 units of the ground, and landing on an uphill slope or displacement keeps your speed instead of costing it or bouncing you off.
- Jumps take off from the floor itself, as Momentum does now (they started 1.5 units up).
- Ahop maps give Momentum's accelerated-hop boost on every jump, at Half-Life 2's jump height.
- Jargon starts KSF guide runs on the right tick at the guide's speed: surf_sandtrap2 bonus 4 now makes its first jump and finishes.
- TAS projects saved before this update cannot be reopened exactly: the movement they were made with changed.

### P1707 Zones in every local game
- A map you start yourself from the console or a launch option now has the same zones as the lobbies, as the map picker's games already did. bhop_overthinker had none that way.
- A map you first played on a lobby fetches its zones for your own games too. If a game you host started without zones, it restarts once with them.

### P1706 Noclip, rewind, ghost and loads keep up at high ping
- Turning noclip on or off now happens on your screen the moment you press it, at any ping. At 350 ms it used to snap you about 650 units when it came on and 50 units when it went off at 2000 u/s.
- Rewind: resuming lands, counts down and lets go at once on your screen. The jump forward after the countdown at high ping is gone (1200 units at 350 ms with a countdown of 0).
- The rewind checks the spot under the cursor with the server while you browse, so ENTER acts immediately. Pressed too quickly after moving the cursor, it waits for the server as before.
- A plain load bind (sl_load, Momentum's mom_saveloc_current) is now predicted like the hold-to-load key: no frozen moment and jump forward at high ping.
- After a load at high ping your run line no longer loses the first part of the path you rode from the save.
- Ghost now leaves and returns to your body on the key press, not a round trip later.
- In rewind, S saves even when your S key is a strafe key.

### P1705 Lobbies no longer crash at the end of some runs
- Finishing a run on a few long-named maps (surf_the_gloaming and others, mostly segmented runs) crashed the lobby: everyone froze at the end zone and it came back on another map. Fixed on the lobbies on 21 Nov.
- Those runs still count and are recorded. Downloading them again from your run history on those maps follows in a later update.

## 0.1.55 2026-11-21

### P1704 Your run's evidence arrives
- After a lobby run, the game now sends its view recording (where you looked) straight to the anti-cheat server, like the input journal. Through the game connection it was lost for about two runs in three.
- The upload finishes in the background even if you leave the server straight away. Needs the next game update and a server update.

### P1698 The sky is a window, not a cutoff
- On Source maps the sky no longer hides what is behind it at twice its distance (it hid more the closer you flew).
- What you could see behind the sky is drawn, as in Source, and only that: other stages' players, trails, effects, ropes and decals are no longer drawn where you cannot see them.
- ahop_coast's sea no longer has a jagged edge seen from outside the map. Zone outlines show again on a few maps without vis data.

### P1703 The input journal is part of online play
- Playing on the lobbies now always includes your input journal (your raw mouse and keyboard timings during a run), sent privately for anti-cheat review of top runs. It used to be a box you could untick.
- If you already play online, the game shows the updated terms once when it starts. Runs you set before this keep their place without a journal. To keep the journal on your PC, play single player or on your own server.

### P1701 No stutter when you noclip out of the map
- Flying out of the map into the void (and back in) no longer freezes the game for a moment: it was reloading every particle effect's look each time.

### P1700 TAS uploads on the website
- Every World of Surf web page links to TAS uploads, and the TAS upload pages carry the site's menu.
- Finding a TAS board is a map picker: type a map name, pick it, and its page shows the map's picture and its main course and bonuses by name.

### P1694 Controller runs are tagged
- A run that used a controller (a stick that moved you, or a button that did something) now shows the runner's name in light red on the boards, with "Controller" when you hover. Controllers stay allowed.
- Needs the next game update; the Linux game has no controller support, so its runs are never tagged.

### P1696 Upload TAS runs from the game
- The TAS menu has an Upload tab: in a game you host, send one of your finished TAS runs to the TAS board at play.proto.bar/tasup with a click, signed with your linked Steam account. The game says whether it was listed or waits for review.
- Jargon also offers your own finished TAS runs as runs to follow.

## 0.1.54 2026-11-21

### P1695 A sky where a map's own is missing
- A Half-Life map whose sky could not be found now shows Half-Life's desert sky instead of another game's sky (or black), and so does a Half-Life map that names no sky, as in Half-Life itself.
- With neither Half-Life, Momentum nor Half-Life 2 installed, a map whose sky is missing now shows World of Surf's own blue sky instead of black.

### P1693 Jargon finds a run to follow
- Jargon (the TAS menu) opens on the course you are standing in, a bonus or a stage, instead of always Main, and its Course list opens again when no run is loaded.
- With no run to follow, one click downloads the course's fastest leaderboard runs (KSF first) to follow; your own clean recorded runs are listed too.

### P1692 A retry is not a free pause
- Retrying in the middle of a run (the map restarts and your run comes back) now adds the time the restart took to your clock, and the chat says how much. The run stays a normal ranked run.

### P1646 Scripts and waits do not rank
- In ranked runs one key press makes one button press: a press made by a script, an alias, a wait or another program makes the run unranked, and the game says why. Normal keys, wheel and gamepad are fine. Comes with the next update.

### P1691 Discord shows what you are playing
- With Discord running, your Discord profile shows World of Surf with the map you are on, its picture, your stage and your run time. Type cl_discord 0 in the console to hide it.
- Maps the game does not know show as a custom map, and watching someone shows as spectating.

### P1640 Upload your own TAS runs
- TAS runs made with any tool, bot or fork can be uploaded at play.proto.bar/tasup by signing in with a Steam account linked to World of Surf.
- Each upload is checked against the game's movement physics and zones. Runs that check out are listed per course with the file to download; anything the check cannot clear waits for review.

### P1690 Half-Life door boosts in AG mode
- Half-Life maps in the AG modes: doors that hurt or heal now push you the way Half-Life does, so the healers at the start of bkz_goldbhop launch you like on Half-Life servers. CS 1.6 mode keeps them harmless.

### P1675 Starts are timed from the moment you leave
- If your connection or a frame hitch holds back the moment you leave the start (or jump, on bhop) by more than 0.06 seconds, the run is a practice run and the chat says so. Normal play is never affected.

### P1688 Hide the other players
- Type !hide or !show in chat to hide or show the other players (their bodies, names and trails), for you only. Every new map starts with everyone shown again.

### P1687 Half-Life and CS 1.6 mode fixes
- Half-Life maps: your eye height now follows the mode you pick, Half-Life's in the AG modes and the lower Counter-Strike one in CS 1.6 mode, instead of depending on the map.
- CS 1.6 mode no longer autohops: let go of jump between hops, as in Counter-Strike 1.6.
- Noclip in the AG and CS 1.6 modes no longer sinks you into the floor, and flies at full noclip speed (four times run speed, double with the speed key) instead of run speed.

### P1686 Smoother crouching
- Crouching and standing up now lower and raise your view a little every frame at high frame rates, instead of in small steps at the server's tick rate.

### P1685 Click a name in chat to see their profile
- In-game chat: with the chat open, click a player's picture or name to open their profile. Every player's line now starts with their picture (their initial until it loads).
- Main menu chat: each message shows the sender's picture before their name; click either to open their stats.

### P1684 Tournaments first in the lobby list
- Open tournament rooms are listed first on the Lobbies page, in gold. Click one to join it, or to watch once it has started.

### P1683 Smooth in-game sky switch
- Switching Settings > In-game sky between the map's own sky and the visualizer no longer stutters, with or without a map loaded.

### P1682 Desktop audio for the visualizer on Linux
- Linux: the menu visuals and the visualizer sky can listen to your desktop audio (PulseAudio or PipeWire), as on Windows.
- Desktop audio is now the default source, so the visualizer sky reacts to whatever you are playing; the game's own sound stands in when desktop audio is unavailable.

### P1681 Easier Story trophies
- Story mode silver now needs a group 6 time and gold a group 4 time (they were group 4 and group 2). Your existing runs count straight away.

### P1680 Long text stays inside its box
- Typing a long chat message or map search in the main menu scrolls inside the box instead of running past it.

### P1679 Linear maps read Main in Friends
- The friends list shows Main instead of Stage 1 for a friend playing a map with only one stage.

### P1678 Save Lock key numbers centred
- The numbers in the Save Lock menu's key boxes (and the other number menus) sit in the middle of their boxes at larger HUD scales.

### P1677 Map filters no longer jump
- The + ahop and + kz/climb chips keep their place (greyed out under Surf), so switching Surf and Bhop no longer shifts the rest of the filters.

### P1676 Lobby chat box lower
- The main menu's chat box sits at the bottom of its panel; messages such as Chat service unavailable appear just under it.

### P1674 One build per map in tournaments, and tournament standings
- A tournament's map pool and draws now hold one build of each map: the Momentum Mod one when it qualifies, otherwise its CSS, KSF or fix build. No more two copies of the same map in a draft.
- The server now keeps tournament standings: wins, shared wins, tournaments played and a rating (Elo from final places; everyone starts at 1000).

### P1673 Tournament tab: equal cards, player pictures and a leaderboard
- The four how-it-works cards under the room list are the same size.
- Players and spectators in a tournament room show their Steam picture.
- CSS, KSF and fix builds of a map show the Momentum Mod build's picture when they have none of their own.
- A Leaderboard button next to Refresh shows the tournament standings: rating, wins, shared wins and tournaments played, with your own row always visible.

### P1672 Tournament matches: you can see the others, and a proper start lock
- Competitors are visible to each other in a match again; they were invisible after the round's map loaded.
- While you are held (before GO and after a round), holding jump no longer bounces your view: the lock now also stops your own game's prediction.
- The winner's line and the list of who is out no longer overlap, and the banner's phase name no longer runs into the round number.
- The countdown and round announcements sit on a dark plate, and a map's own centre text waits until they are gone.
- No more "vote: vote cancelled" over and over after a tournament, and an idle tournament server rotates its maps again.

### P1670 Download maps while you play
- In a game you started yourself, Download in the map list now starts straight away instead of waiting until you leave. The game keeps running, and changing map does not wait for it.
- Only the map you are playing waits until you leave, and a map cannot be started while its own download is still running.

### P1669 Every Half-Life map can be downloaded
- All 1308 Half-Life (GoldSrc) maps can now be downloaded and played, including 385 that were left out because some of their files could not be found, or because they are not bhop or kz maps.
- A map with missing files shows a red "warning": hover over it to see what is missing (its sky, textures, models or sounds). Missing textures draw dark, and a stand-in sky replaces a missing one.

## 0.1.53 2026-11-21

### P1668 Run graphs on Linux
- Linux: the run graphs now come with the game. The game fetches an updated launcher by itself, and that launcher installs the graph plugin; nothing to download by hand.

## 0.1.52 2026-11-21

### P1667 Linux: the game starts on newer Wayland desktops
- The Linux download no longer closes straight after starting on newer Wayland desktops (recent KDE Plasma, GNOME and wlroots-based ones such as Hyprland, sway or labwc).

### P1666 The launcher keeps itself up to date
- When the game checks for updates it now also replaces an outdated WOS-Launcher with the current one, so you never need to download a new launcher by hand. The old one is kept in .ftesurf-updater/launcher-previous.

## 0.1.51 2026-11-20

### P1665 Counter-Strike eye height on CS 1.6 maps
- Half-Life maps made for Counter-Strike 1.6 (most kz and bhop ones, bkz_goldbhop among them) put your eyes at Counter-Strike's height, not Half-Life's, so ledges look the way the mapper built them. Movement is unchanged.

### P1664 Crouch jumps onto ledges on Half-Life maps
- On a Half-Life map the pre-strafe assist no longer lets go of W when you jump from standing, so a crouch jump onto a ledge with W held works.

### P1657 Bhop and ahop runs start from a run-up
- On bhop and ahop maps a run counts only if it starts from the ground at running speed: stand or run in the start, then jump or walk out.
- Hopping or flying out of the start faster than a run, or jumping while still fast from a landing, makes it a practice run.

### P1652 Slow motion allowance tightened
- A run is unranked when its game clock falls more than 1 second behind real time (was 5). Normal play, lag spikes included, has never come near that on the lobbies.
### P1663 Console suggestions closer to the typing line
- Under the console window, the suggestion list now hangs straight from the window's bottom edge, a little closer to what you type.

### P1662 Breathing room for console suggestions
- The console's suggestion list sits a little below the line you type in, with its text inset from the box edges and lined up with what you typed. con_completion_padding sets the room; 0 is the old list.

### P1660 Half-Life textures without Half-Life
- On a Half-Life map, a texture from a Half-Life or Counter-Strike game you do not have installed is drawn in its own colour instead of the pink and black pattern.

### P1659 Half-Life maps play as Adrenaline Gamer
- Half-Life maps (BSP 30) start in AG 250 movement by themselves, and the next Source map goes back to its own movement. A mode you picked yourself still applies to every map. Tournament servers never switch.
- sv_goldsrcprofile picks the movement for Half-Life maps: ag-100, ag-250 (the default), ag-1000 or cs16. Runs on Half-Life maps are practice runs, kept apart from your normal records.

### P1658 Half-Life maps in the map finder, and a compact list
- Maps has a new Library choice, goldsrc: about 900 Half-Life 1, Adrenaline Gamer and CS 1.6 bhop and kz maps to download and play in a private game. They have no tiers, zones, pictures or leaderboards yet.
- Under goldsrc the Mode buttons are all, bhop, kz and installed. A map shows its download size, and says needs Half-Life or needs Counter-Strike when it uses files from a Valve game Steam does not have installed.
- Maps that cannot be offered yet are listed greyed out at the end with the reason, mostly sky textures nobody has.
- The Momentum and CS:S lists are unchanged and both still means those two. A Half-Life map is its own entry even when a Source map shares its name.
- New Cards / List switch above the map list. List is one line per map with no pictures or record times, and the game remembers the choice.

### P1656 Half-Life map downloads
- A Half-Life map downloads as one small package into its own folder (downloads/goldsrc) and is checked before use; its files are only used while that map is loaded, so Source maps never pick them up.
- Valve's own files come from your Steam copies of Half-Life and Counter-Strike, like every other game.

### P1655 Half-Life map entities
- On Half-Life maps, ladders can be climbed and water, slime and lava swim as in Half-Life.
- Doors, bhop blocks, buttons, moving platforms and breakable walls work: press buttons with +use and shoot the ones that need shooting. Teleports reset your speed; boosters and conveyors push.
- Timers and other logic built into the map run. Source maps are not affected.

### P1653 Faster Story and Event screens
- The Story and Event screens draw about four times faster, and screens that look up maps by name (Story, lobbies, tournaments) no longer search the whole map list each time.

### P1647 Roomier console window
- The console window has room round the text, a thin line above the typing line, a quieter grey title, a small x to close, a slimmer scroll bar and a more solid background.
- con_window_padding, con_window_alpha and con_window_clean set the padding, the background and the new look; 0 for padding and clean brings back the old window.

### P1644 Undo in the console
- The console's typing line has Ctrl+Z to undo and Ctrl+Y (or Ctrl+Shift+Z) to redo, a word at a time.
- The ] in front of the typing line is gone; commands you type show in blue in the console log.

### P1643 Runs start from rest
- A run has to begin from rest in the start zone. Arrive in the air or sliding fast and the HUD says not armed until you stop on the ground or use !r. Normal starts are unchanged.
- After noclip, setpos or a teleport to a player, stand still in the start or use !r before your next run counts.
- A save or start mark made straight after one of those no longer gives a clean restart spot, and a start mark has to be set standing on the ground.

### P1642 A normal text box for the console
- The console's typing line has a blinking | cursor between letters and works like any text box: Shift with the arrows, Home or End selects, Ctrl+A selects the line, and you can click to place the cursor, drag to select or double-click a word.
- Typing or pasting replaces the selection, Ctrl+C and Ctrl+X copy and cut it, and Ctrl+Backspace and Ctrl+Delete delete a word. Home and End move the cursor (Ctrl+Home and Ctrl+End still jump to the top and bottom of the log).
- Selecting text no longer copies it by itself; select, then press Ctrl+C. Ctrl or Alt with a letter no longer types odd symbols.

### P1641 Server values in the console and hud_debug
- On a server, typing a setting like `sv_airaccelerate` in the console shows the value that server is running, and says so when your own copy is different.
- hud_debug shows the server's tick rate, acceleration, air acceleration, friction, stop speed, gravity, max speed, speed cap and mode, updated live when the server changes them.

### P1638 New Settings page
- Settings is now a full page beside Lobbies and Maps, with the friends list and chat on the right: sections for Controls, Audio, Menu scene, Performance, In-game sky and Online & privacy, each setting with a slider or buttons and its current value.
- The old Visuals & display screen is folded in.

### P1637 Ahop in the zone editor
- The zone editor's map properties now offer Ahop beside Surf and Bhop, so an ahop map's zone file can say it plays Momentum's ahop rules. ahop_coast now plays as ahop.

### P1636 Warning for an old Steam library
- If steam_libraries.txt points at a Steam library that is missing (a drive not mounted), or one that supplies a game while Steam's own library has another copy, the console says so and the missing-content warning names it.
- `fs_steamlibs remove <path>` takes the line out.

## 0.1.50 2026-11-20

### P1651 A friendlier Tournament tab
- Leaving a tournament room takes a second click, and the warning says what leaving does.
- If you drop out of a running tournament, a Rejoin button takes you back to its server. Started rooms have a Watch button.
- You can link Steam from the Tournament tab. Errors read in plain words, the rules fit in one line, the room code is in the room header and draft turns show their clock.

### P1650 Fairer tournament rules
- Each round, everyone who doesn't finish, or who ties for the slowest time, is out. If nobody finishes, everyone goes through. The last one standing wins.
- Leaving after the tournament has started counts as dropping out, and leaving before it sends the room back to the lobby. It no longer ends the tournament for everyone.
- Draft turns have a 45-second clock, after which a map is chosen for you. Viewers can join a room to watch at any time.

### P1649 Clearer tournaments in game
- During a tournament a banner shows the round, the map and the clock with the standings underneath, and big messages mark GO, the end of a round and the winner. F6 opens the tournament panel.
- Chat announces each round, every new best time with its place, who is out and who wins.
- If a finish doesn't count (a bonus, a single stage, or a practice or segmented run), you're told why.

### P1648 Tournaments that run themselves
- A round starts by itself once everyone is on the server, and the host can start it early. Someone who doesn't arrive is left out after a grace period instead of everyone waiting.
- Lobby servers restart themselves while empty, before many map changes can make them unstable.

## 0.1.49 2026-11-20

### P1639 Bhop tournaments at 100 tick
- Bhop tournaments play at bhop's normal 100 tick.

### P1635 Tournament rounds start and end cleanly
- In a tournament the F6 panel closes when the countdown starts, and a run still going when the round ends is cancelled rather than posted to the leaderboards.

### P1634 Tournament lobbies
- A Tournament tab in the main menu, shown once tournaments are switched on: join a room before connecting, see every setting the host picks, then ban and pick maps in turn.
- When the host launches, everyone goes to one server together. Rooms have their own chat, and the host can move players between seats and spectators.
- In a tournament game, F6 shows the standings, the round clock and the maps in play order.

### P1633 Taskbar icon on Linux
- On Linux the game window now has the World of Surf icon and name in the taskbar (KDE, GNOME and wlroots desktops); the launcher keeps a menu entry and icons up to date.
- Files a server offers for download, other than maps, now go into the downloads folder instead of the game folder.

### P1632 Emoji in chat
- Chat now accepts emoji and accented letters, typed, pasted or written as shortcodes such as :skull: and :joy:, and draws colour emoji on Linux.

### P1631 All bhop and ahop maps in the finder; ahop rules; speed caps
- Every bhop_ and ahop_ map now shows under Bhop in the map finder (bhop_canals was hidden).
- Maps in Momentum's ahop mode play with its ahop movement (gravity 600, slower walking, 66 tick).
- Maps that raise their speed cap on Momentum or KSF now get it automatically.

### P1630 Displacements collide where you see them
- About a third of terrain displacements had an invisible layer about 4 units in front of the rock. You no longer fall off ahop_coast's ladder or catch on terrain seams. Times on affected maps are not comparable with older builds.

### P1629 Linux crash fix: menu memory
- Fixed a Linux crash after long menu use ("temp-string table full"). Crash messages now show in a dialog on Wayland desktops instead of the window just closing.

### P1628 Smoother crouch in HL1-style modes
- In the AG and CS 1.6 movement modes the view no longer dips a second time when a crouch finishes.

### P1627 Noclip through walls without a stutter
- Flying through a wall with noclip keeps the normal view instead of switching to the whole-map view for a frame, which caused a stutter on every map.
- Out in the void the sky is no longer drawn behind the map.
- Maps that name no sky draw Half-Life 2's day sky when the default sky is not installed, instead of a black sky.

### P1626 No more cliffs floating in the sky
- Large terrain pieces from other parts of a map no longer draw in the sky (ahop_coast and others).

### P1625 Clearer missing-content warning
- When a map's textures or models are missing, the warning lists up to ten of them with the game that ships them, for example "CS:S: models/props/de_tides/truck.mdl". Type hl2_missing in the console for the full list.
- A game whose files are only partly on disk (a half-moved or half-deleted Steam install) is reported at launch, and the game no longer picks a leftover folder over the real install.

### P1624 QuakeC build tools
- Fixed two compiler bugs affecting builtin calls and array checks. This is a source/build-tool repair, not a live-server update.

### P1622 Story targets based on real groups, plus new maps
- Bronze means completing the map. Silver targets G4 and gold targets G2 using a fixed snapshot of real group times; maps without enough time data stay finish-only.
- Added fuchnut, despair, centipedes, shape, remeanian, autumn_fix, ferros and highlands to Story, and autosave/gary_barlow to Events. Nightingale B4/B5 are set up as finish-only Events and become available after their bonus zones are published.

### P1621 Stage results follow Splits
- The stage-complete time and placement now use plain HUD text below Splits, following its position, size and visibility in hud_edit. The Splits settings also control the stage-result display and duration.

### P1620 Map and course in global chat
- New chat lines sent from a game show the sender's map and stage/bonus instead of the lobby number. Previously saved messages keep their original tags.

### P1619 Cleaner leaderboard controls
- Normal is shown when no optional mode is selected. Click a mode to select it, then click it again to return to Normal.
- WOS/Momentum/KSF selection no longer needs a Filter switch, and Fetch no longer shifts the selector. The menu leaderboard matches the in-game column/control layout and starts near your record when available.
- The Download map button's two-line label is centered vertically.

### P1618 Faster map downloads
- Maps now download through Cloudflare's network, cached close to you, instead of straight from our storage in Australia. A map someone near you has already fetched arrives much faster.
- Fixed map downloads sometimes coming from the game server's own slow connection (about 1 MB/s or less) for minutes at a time, which made big maps take five to ten minutes.

### P1616 Your look follows your Steam account
- Your body and belt colours, trail and paint settings are now saved to your linked Steam account by the servers, and come back every time you join, on any PC.
- Your knife choice now really saves to your Steam account too; it was only ever kept on the PC you picked it on.
- The first time you join after this update, the look on that PC becomes your account's look. Change anything and the account keeps the change.

### P1615 Segment count on segmented runs
- Point at a segmented run on the leaderboards (the scoreboard's online tab, the Leaderboards page or the website) to see how many segments it was run in.

### P1614 Send as many prediction error reports as you like
- Prediction error reports (F6 when the box asks) are no longer limited to three per map, or twelve per server. The game still offers at most one a minute.

### P1612 No more pink clip walls over ramps
- Graphics > Tool brushes: Shown now lasts until you restart the game. Players who had left it on saw the invisible clips some maps lay over their ramps (surf_ferros, surf_centipedes) as pink walls.

### P1611 Linux: instant fullscreen switching on Wayland
- On a Wayland desktop, F11 and Alt+Enter now switch between fullscreen and windowed instantly, instead of freezing for a second or more while the game reloaded its graphics.
- Windowed mode opens maximized with the desktop's title bar, as on Windows, instead of as a small 640x480 window, and keeps its title.
- On GNOME, fullscreen menus no longer show the game's own title strip across the top.
- Both fullscreen settings (borderless and exclusive) give the same true fullscreen on Wayland, the fastest mode there; Wayland has no separate exclusive mode.

### P1608 No hitch when the scoreboards save
- The online scoreboards are now saved for offline viewing when you leave a map, instead of a few seconds after they load, which caused a small hitch early in a run and after each finish.

### P1607 Linux: even frame times with a frame cap
- With a frame rate cap (cl_maxfps) the Linux game now spaces frames evenly, as the Windows game does, instead of letting each frame's small changes in work show as jumps in the frame time.

### P1605 Linux: smaller hitches from the game's string cleanup
- On Linux the game's regular clean-up of temporary text now copies only what changed, so those frames cost about 0.2 ms instead of 1 to 2.5 ms. Needs Linux 6.7 or newer; older systems work as before.

### P1603 Linux runs are ranked, marked in sky blue
- Runs set with the Linux game now go on the ranked boards like any other run. The Linux game cannot yet verify mouse input the way the Windows game does, so these runs are marked.
- A marked run shows the runner's name in sky blue on the scoreboard's online boards and on the website board; point at it to read "Linux: Not mouse verified".

### P1602 Linux: native Wayland, sharp on scaled screens
- On a Wayland desktop the Linux game now runs natively instead of through XWayland, so it draws at your screen's full resolution even when the desktop is scaled, and fullscreen uses the real resolution.
- Windowed mode gets the desktop's own title bar, held keys repeat in the console and chat, and copy and paste work with other programs.
- With vsync off the frame rate is no longer capped at the refresh rate, and a hidden window keeps the game running instead of freezing it.

### P1598 Pick your movement mode in game
- In a game you host, the console command hud_gamemode opens a small panel listing the seven movement modes (Default, Half-Life 2 pre and post, AG 100, 250 and 1000, Counter-Strike 1.6). Click one or press its number and the map reloads in that mode.
- Bind it to a key with bind <key> hud_gamemode.
- On a lobby the panel shows the modes but cannot switch them: a lobby keeps its own mode. These modes are unranked for now.

### P1593 World of Surf names, part 1
- The game is getting ready to carry the World of Surf name on disk too: a coming update moves your install to a `worldofsurf` folder and a `WorldofSurf.exe`, keeping all your settings, saves and runs. Servers keep working with either name.
- WOS-Launcher now passes only these start options to the game: `+map <map>`, `+connect <host[:port]>`, `-window`, `-fullscreen`, `-width N`, `-height N`. Set anything else in the game's console or settings.

### P1597 Ranked runs on the lobbies need the current online terms
- The lobbies now ask for the online terms that 0.1.48 shows (the journal also names programs that load into or change the game). If you accepted them in 0.1.48, nothing changes.
- On an older version, or if you chose Stay offline there, ranked uploads and the online features stop until you update and choose Play online.

### P1596 Bhop platforms reset you, HL-mode teleports land on your feet
- On bhop maps the platforms that sank under you in CS:S (doors and buttons over a reset) now send you back to the reset as in Momentum Mod: stay on one for about a fifth of a second, or land on the same one again within a second, and you are reset.
- They still do not move.
- In the Half-Life movement modes (AG 100, 250 and 1000, Counter-Strike 1.6) teleports, !r, stage and bonus moves no longer leave you half in the floor.

### P1595 ahop_coast and 76 more bhop maps are back in Maps
- ahop_coast, the kz, df, deathrun and hl bhop maps and a few others that Momentum lists as bhop were hidden from the Maps list (even if you had them) because their names do not start with bhop_.
- They are listed and playable again, and they count toward profile completion, so completion percentages dip a little.

### P1594 The game records how closely your key presses follow your keyboard
- During a recorded run, the game now notes how long after your keyboard reported each key press and release the game received it, and writes the counts into the run's input record.
- A tool that delays or reshapes key presses inside the game shows up there. Nothing changes on screen.

### P1591 Autohop in every movement mode
- Holding jump now hops again the moment you land in every practice movement mode (Half-Life 2 pre and post, AG 100, 250 and 1000, Counter-Strike 1.6), as it already did in normal surf.
- Counter-Strike 1.6 still lowers each chained hop and caps fast jumps at about 240, as on a CS server with autobunnyhopping on. Half-Life 2 keeps its jump boost on every hop.

### P1590 Groups on the leaderboards, one row of modes, your server beside the board
- Leaderboards now sort times into Groups like Momentum Mod and KSF: a Top 10, then G1 to G6, measured on Momentum's (or KSF's) full board for that course, since ours are still small. A coloured line marks where the group changes.
- Your own group shows as a badge (G1 red down to G6 blue) on Main, each stage and each bonus in the board's course list, in the TAB board and the main menu's leaderboard.
- Segmented, TAS, Normal, Sideways, Half-Sideways and Backwards are one row of modes now: click one and only that board shows, the others dim. Segmented is blue and TAS purple; TAS is no longer a tab.
- Holding TAB also lists everyone in your server to the right of the board, with their main time in their own colour. The board stays in the middle of the screen; long names are shortened to fit beside it.
- A run you pick back up from a save is now called segmented everywhere you see it -- the HUD, chat, the finish banner, and its replay files in your own games (it used to say "shadow").
- On the Stats page a map and its CS:S/KSF copy count as one map, so beating either one counts it as finished.

### P1589 New practice movement: Half-Life 2, AG 1000 and Counter-Strike 1.6
- In your own game, type `sv_movementprofile hl2-pre` or `hl2-post` in the console, then load a map.
- You get Half-Life 2 movement with its jump boost, from before Valve limited it (every forward jump adds speed) or after (forward jumps stop at about 285, but jumping backwards still speeds you up). Shift sprints.
- `sv_movementprofile ag-1000` runs the Adrenaline Gamer movement at 1000 steps a second, beside the existing `ag-100` and `ag-250`.
- `sv_movementprofile cs16` gives Counter-Strike 1.6 movement: knife speed, a hard slowdown when you land, lower chained jumps and the bunnyhop speed cap.
- These are unranked practice modes with their own saves; `sv_movementprofile default` and a new map bring back normal surf movement.

## 0.1.48 2026-11-16

### P1588 Save loads are instant in games you host too
- In a game you start yourself (from the menu or with map in the console), loading a save now puts you there at once, as on the online servers, instead of waiting for your own server and flashing "Loading save".
- "Loading save" now only appears when a load has waited longer than a third of a second.

### P1587 Water and glass are see-through by default
- Water now draws as a see-through sheet and glass as see-through panes by default, instead of a dotted (dithered) pattern; if your settings were still on the old dotted defaults they move over once.
- The dotted, reflecting and refracting options are all still in Graphics.

### P1586 The game checks itself for tampering during runs
- While a run is recorded, the game checks in the background that its own code and the Windows input functions it uses have not been altered, and writes what it finds into the run's input record.
- Nothing changes on screen; it runs alongside the game, and in testing it cost no frame time. Overlays and recording tools may show up in the record; that is expected.

## 0.1.47 2026-11-16

### P1584 Your crosshair is kept between sessions
- A crosshair set in the console (hud_crosshair, its size and alpha) is now saved, and is still there the next time you start the game instead of going back to the default at every launch.

### P1583 Bhop map list can also show ahop and kz/climb maps
- Under Bhop, the Maps picker has two new buttons, + ahop and + kz/climb, that add those maps to the list. Both start off, and the game remembers what you pick.
- Those maps play with the standard movement settings until their own modes arrive.
- Maps whose zones come from the curated or downloaded zone sets now count as zoned in the picker.

### P1582 Save loads are instant: the lead-in run-up is off
- Loading a save now puts you at it at once. The lead-in run-up, which showed the path for a moment and then snapped you to the save as you let go of the key, is off by default and has been switched off once for everyone.
- To bring the run-up back, set cl_sl_leadin 1.

### P1579 Jargon walks into each stage after a teleport that stops you
- After a stage teleport that stops you dead (surf_rookie's), Jargon now walks to the first ramp and jumps once, the way the guide run did, instead of bunny hopping, and it no longer replays the stage before over and over when the next ramp is hard.

### P1575 Less stutter the first time you see water
- The water's reflection and refraction now get their memory while the map loads, instead of in the frame you first see the water: that frame is up to a third shorter.

### P1578 No shader stutter on foggy maps you have not played
- On a map you have not played before, the fogged versions of its shaders now compile while the map loads instead of the first time fog is drawn on them. Loading can take up to a quarter of a second longer the first time.

### P1572 Jargon goes through push triggers; Results and Tuning tabs
- Jargon now understands push triggers and boosters: its predictions carry a line through them exactly as the game does, where every push used to stop it.
- Pushes that switch themselves off once you pass (surf_rookie's) count too; ones that other things switch on and off still stop it. In your own game now; the online servers get it with their next engine update.
- New Results tab in the Jargon panel: each waypoint's tries, time, and why its lines failed (strayed off the path, walls, too slow, slid off, a trigger), with a hint for what to change.
- New Tuning tab: the numbers behind the search (energy floor, time weight, wall and ground costs, look-ahead, search size, and search time a frame) with - and + buttons and a default for each.
- More search time a frame finds lines faster but makes the game stutter while Jargon thinks.

### P1576 Keys and clicks sent by other programs are blocked
- Keys, clicks and wheel turns that did not come from your keyboard or mouse (macro tools, remappers, remote-play apps) are now ignored in game. The console says so the first time it happens.
- If you rely on one of those, set in_keyguard 0 for keys: it works again, and your runs are then not ranked.
- If every key you press is being sent by another program (for example over remote play), the game notices after a few keys and stops blocking for that session.
- Click blocking and touchpad-off now stay as you set them: a map or server can no longer change them.

### P1577 Input recordings list outside add-ons
- An input recording now lists add-on files loaded into the game from outside the game and Windows folders (overlays, recorders and the like). It is a note for reviewers, never a reason to unrank a run.

### P1574 Water no longer stutters the first time you see it
- On a map you have not played before, its water's shaders now compile while the map loads, not in the frame the water first comes into view (a 30-80 ms hitch on maps with water). The first load can take up to a second longer.

### P1573 No injected clicks or touchpads on the ranked board
- Clicks that no mouse sent are now blocked while you play, and touchpads no longer move the view or click in game. Both are set for you once.
- To play on a touchpad anyway, set in_rawinput_touchpad 1: your runs are then not ranked, and the finish line says which setting to change back.

## 0.1.46 2026-11-15

### P1571 Updates keep existing launchers working
- The new map appearance fixes use the existing update path, without requiring players to replace their launcher. Existing player data is left alone.

### P1569 With help runs on the segmented board
- Once the board update is live, a run finished with help goes on the segmented board under the finisher's name with a small "+N" for the other players who ran part of it; hover it to see every runner, in-game and on the website.

### P1568 Large completed-run history
- Completed recordings up to 1 GB can be retrieved into local history beyond the old 8 MB cutoff. Files are fully checked before use, and existing local recordings or partial downloads are preserved.
- Long history listings keep their progress instead of restarting while a recording is being checked.

### P1567 Shared saves carry the run, and finishes from them are With help
- Sharing a save now sends its run too: the other player loads it and carries on the same run from where you saved, timer and recording included (your segment list and run line do not come across yet).
- A run finished from someone else's save is marked With help. Its replay shows the part each other player ran in its own colour with their name under the timeline.
- With help runs are kept on the server but are not on the online boards yet; a stage you run yourself after taking over still counts as yours. A save with no run behind it still arrives as a position, and both players are told why.

### P1566 Graphics menu is a window you can drag
- The graphics menu (X) is a window: drag it by its title, pick a tab (Performance, Water and glass, Reflections, Atmosphere, Map detail, Lighting), and use the arrows beside each setting or click its value for the full list.
- Each setting shows where it sits from fastest to fullest, and hovering one says what it does and the console command for it.
- The number keys no longer change graphics settings while it is open (they do their usual job), and Esc closes it.
- Prop light can be set back to its default, the per-vertex bake, again.

### P1565 Recording report context
- Recording reports retain additional context without changing movement or the results of older recordings.

### P1564 TAS boards and run history
- TAS has its own scoreboard tab and community web category. Assisted times stay separate from ordinary boards, completion counts and points.
- Completed ordinary, segmented and TAS runs are kept in replay history, including slower finishes. The Local tab has filters to find them.
- TAS replays follow the recorded mover angles instead of the live mouse-camera track.

### P1563 Once-per-attempt boosters predicted at high ping
- Boosters that rename you on entry and push you on exit (surf_tendies' start pad) are now predicted, so at high ping the push arrives when you leave the pad instead of snapping you forward a moment later.

### P1562 Map fixes: surf_1day, surf_forbidden_tomb, surf_network2008_final
- surf_1day: stage 6's booster gives about 2100 speed and stage 8's side push is off, as on KSF.
- surf_forbidden_tomb: the jail teleports no longer switch on after 7 minutes or at the finish, so restarts and stages keep working.
- surf_network2008_final: falling back to the start faces the drop instead of the corner. Times set on these three maps before this update were on the old layout.

### P1561 Restarts land on the platform and face the course
- !r no longer drops you to the floor below where a start's spawn sits exactly on its platform (surf_mesa, surf_mesa_revo, ahop_coast and others).
- surf_beyond and surf_beyond2 restarts face along the course.
- A bonus whose end shares the main end's box now finishes (surf_reytx bonus 2 through the hoop).

### P1560 No warning for textures a map never shipped
- Maps that use textures their author never included (about half the library) no longer print a missing-materials warning or show the red banner when they load. Misses something can fix, such as a game that is not installed, still warn as before.

### P1559 Source map visuals
- surf_beyond and surf_beyond2: ramp patterns at their real size, the SH logo no longer vanishes at the screen edge, portal swirls draw instead of a black disc, beyond2's start floor reflects and its ramps are solid under their glow.
- Light leaking through seams on surf_ace and similar maps is closed, and fine grates that faded with distance (surf_null) stay visible.
- Dust motes stay inside their volumes, and surf_legends' fog is thinner and further away.
- Replays, rewinds and save loads lower the camera under a low roof the way live play does.

### P1558 JARGON openings and purple TAS runs
- JARGON aims its opening jump at the first ramp instead of deliberately returning to the start for another hop. Guide-authored bhop openings, such as surf_prosurf bonus 4, keep their hops.
- JARGON and slow-motion assisted attempts show a purple Tool Assisted Speedrun tag and purple completions. Ordinary completions are green and segments are blue; assistance stays unranked.
- Saving or loading a slow-motion attempt keeps its TAS label without turning on JARGON's native controls.

### P1555 Steadier !r just after falling back into the start
- At higher ping, !r pressed just after a teleport back into a start that has your startmark waits for the server instead of guessing, so it no longer snaps you to the wrong spot for a moment.

### P1554 Prediction reports upload in seconds
- A prediction error report (F6) now uploads in a second or two instead of up to a minute at high ping, so changing map straight after sending no longer cuts it off. If the fast route fails it still goes the old way.

### P1550 Crash after story-mode map changes
- Fixed a crash ("BZ_Malloc: Failed on allocation") that could close the game a while after a story-mode map change, most often while a map was downloading.

### P1549 JARGON platform arrivals
- JARGON can aim for a physically checked final-platform area instead of a single endpoint, with conservative fallback when the area is ambiguous.
- After a supported final-platform landing, JARGON keeps it and uses a checked doorway approach instead of retrying the ramp because passive coasting misses the portal.
- JARGON's initial steering trials separate ramp and exit corrections at the existing ride boundary rather than an arbitrary halfway split.

### P1548 Fewer pink and black squares without the games
- A surface whose texture you do not have now draws in that texture's own average colour under the map's lighting, in many more places than before: textures named by a material you do have, props, and map surfaces the map file did not colour.
- Water from a game you do not have draws as a see-through plane in its own fog colour instead of a checkerboard floor.
- Fixed a sky turning pink and black after a map change when the next map's sky is also missing; it now shows the default sky.
- Missing decals, sprites and glows draw nothing instead of squares. hl2_missingtint 0 brings back the checkerboard.

### P1547 Instant load right after a save
- A load pressed straight after saving no longer waits for the save to reach the server: you move the moment you let go, at any ping.
- At higher ping a save is taken exactly where you press it; before, it could land a little further along your path.

### P1546 Run-check maintenance
- Run checks remain accounted for until their background work finishes, keeping maintenance from advancing too early.

### P1545 Zone editor and console tool fixes
- The zone editor and zone_xray show every zone again, including ones behind walls; normal play still hides zones you cannot see.
- ent_cursor: clicking the world picks an entity again, and the mouse wheel away from the panel jumps as normal.
- With the in-world menu panels on, a panel lights up as the camera arrives and powers down on screens without one.

### P1544 Save loads at high ping
- Loading a save no longer freezes you for about a second at higher ping when you reload quickly or right after saving: you move the moment you let go.
- A load pressed right after a save now goes as soon as the server has the save, instead of waiting twice as long.
- A load the game could not draw ahead lets you go when the server answers it, not after a fixed second.

### P1543 Jargon recording continuity
- Jargon restores the ramp-contact recording counter along with a retry, avoiding a duplicate earlier contact when movement resumes.

### P1542 Experimental legacy practice movement
- Custom practice maps can opt into experimental GoldSrc-style 100 or 250 movement profiles; normal Source movement remains the default.
- Fixed a profile-change disconnect when switching practice maps.
- Practice runs and saves stay separate and unranked. Full HL1/AG parity, 1000-rate movement and the requested HL2 variants are not included.

### P1541 Jargon search initialization
- Jargon starts each search with clean fallback steering instead of carrying values from an earlier failed search.
- Rejected trial paths no longer distort its search updates; useful negatively scored trials are still considered.

### P1540 Recording summaries
- Recording summaries keep supported captured-prefix rates even when closing metadata is malformed. Whole-run timing remains unavailable where it cannot be established.

### P1539 Input recording consistency
- Damaged or incomplete input records no longer produce unsupported zero totals or misleading cause notes. Known recording boundaries remain effective even when their timestamps are unusable.

### P1538 Recording consistency
- Supported landing observations now require a usable numeric context. Movement and existing airborne handling are unchanged.

### P1537 Journal closing-field isolation
- One malformed backend counter no longer discards an otherwise present journal closing record, valid clocks or unrelated counters. Unsupported quantities remain unavailable rather than a fabricated zero or missing-end diagnosis.

### P1536 Journal backend counts
- Malformed rejected-input or legacy-click observations can no longer cancel real counts into a reported zero. Unsupported totals and numerical cause notes are withheld without losing independently valid prefix measurements.

### P1529 Recording consistency
- Run recording retains a confirmed movement-condition signal through supported landings. Movement itself is unchanged; unavailable comparisons remain unavailable.

### P1524 Input-model quality
- Unusable input settings no longer produce false angle findings or clean comparisons. Native observation abstains, and analysis keeps unavailable measurements separate from genuine contradictions.

### P1521 Controller input analysis
- Controller turns no longer cause misleading run-analysis errors. Comparisons that lack the required input data are reported as unavailable rather than clean.

## 0.1.45 2026-11-13

### P1535 Journal cap boundaries
- Input records after a journal byte-cap marker are no longer treated as captured observations. Valid prefix measurements and permitted closing tables remain separate from the unsupported tail.

### P1534 Journal timeline consistency
- Journal closing times must cover their recorded prefix. Inconsistent durations or truncation timestamps are unavailable, not measured zero; duplicate or post-close truncation markers no longer pass.

### P1533 Journal closing consistency
- Closing journal counters can no longer under-report hidden events already recorded in a truncated prefix. Invalid or contradictory totals are unavailable rather than a measured zero; valid partial captures remain distinct.

### P1532 Journal loss validation
- Invalid loss declarations are rejected instead of being allowed to cancel reported loss into a measured zero. Unusable loss data is shown as unavailable; independent finite comparisons remain active.

### P1531 Jargon take over, live edits and options
- Jargon can take over from wherever you are: pick "When I press", Arm in any start box, surf, then press Take over now (or bind tas jargon takeover). It picks the stage you are in.
- Waypoint edits work while Jargon runs: a moved point is used at once and a new air point from the next waypoint. Continue keeps your edits, and Redo from a waypoint goes back to it with them.
- The Jargon panel has Options: how hard it tries, how closely it follows the guide, where it boards and finishes, and its behaviour switches. Hover a choice for what it does.
- With the TAS panel open, the console no longer fills with "the optimizer is running" while Jargon runs after a save.

### P1530 Journal consistency
- Journal checks no longer judge later angles against stale settings after a damaged setting-change record. Valid earlier comparisons and restored settings remain checkable.
- Damaged keyboard-observation records are reported as unavailable, not a whole-run measured zero. Independent mouse-count checks remain active.

### P1528 Jargon panel, portals and starts
- Jargon has one panel: pick the course and the guide run from dropdowns, and edit the waypoints in a table (click X, Y or Z, type, Enter). Air points sit in the list, and Undo, Redo and Reset work.
- Choose how Jargon takes over: at your jump, when you leave the start zone, or by itself. Continue resumes a saved run, and Back to playing returns you to normal play.
- While Jargon drives, the keys display shows the keys it presses.
- Jargon now goes through the teleports between stages, so a full run no longer stops at the end of the first stage.
- Jargon's starts take one jump off the platform and line up again when they reach the exit at a bad angle, and it finishes more stages.
- Jargon's lines are drawn smoothly instead of in 4-unit steps.

### P1526 Recording clock validation
- Unusable recording clocks are now reported as evidence-quality problems instead of valid timing. Unproved duration and rate measurements stay unavailable without becoming player accusations.

### P1525 Input setting analysis
- Input analysis no longer mistakes a character-valued setting for unexplained movement. Comparisons with unrecorded numeric meaning stay unavailable, while known settings remain checked.

### P1523 Observation quality
- Unusable recorded view data no longer produces clean comparisons. Analysis now distinguishes records that were read from measurements it could actually check.

### P1522 Input recording validation
- Unusable input samples no longer appear as clean analysis. Incomplete input measurements stay unavailable instead of being reported as healthy zeroes.

### P1520 Lines under the HUD
- Replay paths, trails, board lines and Jargon's route and search lines, with their numbers and names, now draw under the HUD and panels instead of over them.
- Jargon's start fix (still off by default) lines up again only when its heading is off, not when it is merely to the side of the human's line.

### P1519 Jargon stream view
- The Jargon tab opens on a simple view: pick a course and press "Jargon surfs it", or "I start it" to prestrafe and jump yourself while Jargon takes over at your jump.
- Switching course, Stop and Back to playing work at any time; pressing a start while Jargon runs stops it first. Camera: first person, chase (behind you) or overview.
- Lines: keep the route on screen, and turn the search lines and the thinking panel on or off. Hotkeys: tas jargon go, arm, stop, play, course N, cam 0/1/2.
- Starting the next stage right after Jargon finishes one now starts it properly instead of walking out of the box.
- Prediction-error reports stay quiet while TAS or Jargon is in control. Jargon's panel calls its speed-with-height numbers energy.

### P1518 Input device analysis
- Journal analysis keeps controllers, keyboards and pointers separate, avoiding false device conflicts and touchpad-report errors.

### P1517 Less transparent-surface sorting work
- Transparent-surface sorting does less CPU bookkeeping when a face stays on one side, without cutting visual effects.

### P1516 Incomplete input settings
- Journal analysis now reports clipped settings as unavailable instead of guessing a sign or scale. Valid later settings restore comparisons; uncertain data cannot become a journal pass.

### P1515 Input-journal analysis
- Escaped cvar values and literal backslashes no longer cause false angle-identity findings. Damaged changes report a format problem rather than reusing stale settings.

### P1514 Practice-run gravity attribution
- Clear airborne water-jump moves now count proven use of retained gravity toward the existing practice-run policy, without changing movement.

### P1513 Configurable replay-journal upload budgets
- Operators can configure a run-length budget for replay journals; servers without this setting keep their existing upload behavior.

### P1512 Save-load view prediction
- Ordinary save-load view prediction waits for that load's reply instead of ending early on an older acknowledgement.

### P1511 Less work sorting intersecting transparent surfaces
- Transparent-surface ordering stops checking a pair once neither side can be proved, keeping the same drawing order and visual effects.

### P1510 Safer background work during maintenance
- Background replay analysis stays accounted for during service maintenance instead of appearing finished while work is still running.

### P1509 Bounded background replay analysis
- Background replay analysis runs separately with resource limits, allowing normal verification to continue after a timed-out check is stopped. Missing results remain unavailable rather than being treated as clean.

### P1508 Keep queued updates when packets fill
- Servers keep queued stats and entity updates pending when an update packet fills or is discarded, rather than silently losing them.

### P1507 Less sprite work on busy maps
- Sprites and light glows skip unnecessary per-frame checks on maps like surf_fairy, keeping their original appearance and drawing order.

### P1504 Steadier frames on maps with many light glows
- Light glows now stay within their per-frame time budget, so the slowest frames on glow-heavy maps like surf_fairy are a little shorter.

### P1501 No stutter when props first come into view
- On Source maps, props (trees, statues, decorations) now finish loading behind the loading screen, so their shaders are ready before you move: no stutter the first time you see them after an update (surf_fairy, bhop_orgrimmar).

### P1483 Jargon finishes more reliably, and repeats what works
- Jargon aims a course's last stretch at actually entering the end. A line that gets near the end but would fall short is played as close as it gets, and the finish is tried again with a longer search instead of being given up after one go.
- On surf_tensor2 stage 2 it finished in both test runs, once faster than the replay it learned from.
- The same start and settings now search the same way, so a good result can be repeated; pressing Start again after "stuck", or Continue, tries new lines.
- A new Start no longer replaces a saved run that got further.
- New effort options: "Best of 4 lines" in the panel (each ramp's few best boards are tried against the next ramp before one is kept), and `turns` for the console (a waypoint halfway through each big air turn).
- Fixed: a server crash in Jargon's search; Jargon stopping a whole run when "trying harder" after backtracks; route editor points that moved on screen but changed nothing (planned points are no longer draggable).

### P1502 Selected public map imports
- Public map imports can update a selected set while preserving unrelated map entries and earlier map revisions.

### P1499 Cheaper mouse-pad trail
- The mouse-pad display draws its trail with less work and looks exactly the same.

### P1497 Steadier frames on maps with many sprites and light shafts
- The check that hides sprites and light shafts behind the sky re-checks the ones that have not changed less often, so maps full of them spend less time on it (surf_fairy about 0.25 ms less a frame).
- `vbsp_sprite_skyhold 16` checks as often as before.

### P1496 Public bhop library imports
- Map acquisition recognizes Momentum's native HL1-bhop category even when the filename does not begin with bhop_. This does not switch the current movement model.
- New map and screenshot publication excludes private or unqualified testing entries, including retained offline catalogues.

### P1495 Remember the equipped knife
- Your linked knife setup can equip again on a new map after it has loaded. Drop keeps it off until you choose a knife again.
- Late setup/content replies no longer override a newer Drop or weapon choice; a newly mounted missing model can retry loading.

### P1494 Ordered save loads and resets
- A reset during a held saveloc load now stays in command order, preventing an older delayed load from taking over again.
- Clearing that hold also clears its local camera preview; recovery from a lost reset cannot release a newer rewind countdown.

### P1493 Local game version in map info
- The map-info title now shows your local game version beside World of Surf.

### P1492 Bhop map entities
- The two glass doors in bhop_bunnyrace now slide open when triggered and close after their authored wait, instead of only changing an internal state.
- Fixed local bhop platforms such as kz_bhop_avantura retaining an old landing count after jumping onto another block.

### P1490 Steadier frames where see-through surfaces overlap
- Where water, glass and other see-through surfaces overlap in a way no draw order can get exactly right, the game no longer retries the full order check every frame, only every fourth. Frames at surf_fairy's worst spot take about a tenth less time.

### P1489 No freeze right after you spawn on a map
- Light glows, sprites, emitters, decals, overlays and portals now load behind the loading screen instead of in the first frames after you spawn, which could freeze for a moment (about 130 ms on surf_fairy).

### P1488 Steadier frames on maps full of light glows
- Light glows and sky checks spend at most about 1 ms a frame testing what they can see, so maps with hundreds of glows stutter far less (surf_fairy's slowest frames about 45% faster, surf_jumble's 38%).

### P1487 Replay ladder climbs
- Ladder climbs and descents are no longer mistaken for standing still by replay idle skipping.

### P1486 Recording statistics keep their measurement state
- Input-recording identity counters publish without racing the physics worker. Never-measured values stay unknown, and the last recording's measurements remain available after it closes.
- Settings callbacks still run outside the recording update's lock.

### P1485 Threaded recording updates keep their callback order
- Ordinary recording updates no longer overlap the physics producer. Relative mouse updates stay grouped across empty paste polls, while actual key/paste callbacks retain their original position and ownership.
- Already-marked synthetic input does not acquire a lock for every call.

### P1484 Recordings finish without disturbing a newer recording
- A finishing recording keeps its own bytes and result through callbacks, so its cleanup cannot discard a newer recording. Aborted closes release their buffers without publishing an unfinished result.

### P1481 Steadier frames while the game tidies its text memory
- The game's text-memory cleanup no longer pauses a frame for a few milliseconds: it copies only what changed since its last pass, and after a replay loads it cleans up in small steps instead of rare big ones.

### P1480 Safer input-recording replacement
- Starting or clearing an input recording now waits for threaded physics to finish its current write before replacing or freeing the recording.

### P1479 Input recordings finish at buffer boundaries
- Input recordings near a buffer-growth boundary now finish normally instead of being incorrectly marked truncated.

### P1478 Jargon: one click for the map, a bonus or a stage, and Continue
- Jargon's panel now lists the map's courses (Main, each stage, each bonus). Pick one and it offers only runs of that course as guides, from leaderboard, KSF and Momentum replays and your own recordings.
- "Surf <course> from its start" does the rest: the right start box, a walk to where the guide stood and its own prestrafe, every ramp, and the run into the end, then says your time. When it gets stuck it tries harder by itself before giving up.
- A stage can be guided by a full run of the map: Jargon cuts that stage out of it.
- The run saves itself as it goes (a new start never replaces a saved run that got further). "Continue" replays the saved run exactly and carries on from where it stopped, with the effort you pick now.
- Long maps say when a route is longer than Jargon plans at once (64 ramps): surf them stage by stage. Long chains also backtrack more sensibly (sloped roofs count as walls, overshot ramps are boarded further back).

## 0.1.44 2026-11-10

### P1477 Water reflections take turns even when you move fast
- Fast moves and turns no longer make a water surface redraw its reflection and refraction in the same frame, and the reflection rate setting (r_capturerate) now goes down to 10.

### P1475 Water reflections stay put while you move
- Between redraws, a water reflection or refraction is now shifted by how far you have moved, using each pixel's own depth, so it no longer slides off the water's edges at lower capture rates. r_captureparallax 0 turns it off.

### P1474 Smoother frames over water: captures take turns
- Water's reflection and refraction are now redrawn on different frames instead of the same one, so a frame that redraws water carries one extra scene instead of two. r_capturestagger 0 brings back the old behaviour.

### P1472 No frame cap below the server's tick rate
- While playing, a cl_maxfps under the server's tick rate (66.67 on surf, 100 on bhop) is raised to it, so every physics tick gets its own input. Uncapped (0), menus and demos are unchanged.

### P1470 r_projection works again
- r_projection 1-6 (fisheye, panini, panoramic, equirectangular and the rest) draw again with anti-aliasing and render scale on, instead of filling the console with errors at a few frames a second.

### P1465 / P1463 / P1457 See-through surfaces sorted faster
- Maps with many overlapping see-through surfaces (surf_fairy) spend much less time ordering them each frame: sorts that cannot succeed are skipped and off-screen faces are left out. The picture is the same.

### P1464 Join message names the map
- When someone joins a lobby, the others now see "<name> joined <map>" instead of "server: <name> joined".

### P1462 Save-load key lets go when you let go
- Releasing the load key now starts you at once. Before, the lead-in held you frozen until a full second after the press, so a quick tap left you stuck for about half a second.
- The run-up still plays while you keep holding the key; letting go cuts straight to the save.

### P1461 Timer zones built from the map: bonuses, stages and zone lines
- On maps whose timer zones come from the map itself (no zone file yet, many KSF _css builds), bonus starts and ends are now bonus zones, not extra main starts and ends, so a bonus run no longer times as a main run.
- Those maps' stage zones are numbered the way zone files number them, and their zone lines now draw where the zones really are; before, they were drawn far away and hidden.

### P1460 Missing textures saved per map
- When textures on a map do not load, the whole list is saved to data/missing/<map>.txt (the console shows only the first 24), so it can be sent in. The file is removed once the map loads complete.

### P1459 Graphics: Post-process switch
- The Graphics menu has a Post-process row. Off draws the scene as rendered: no bloom, map colour grading, FXAA, custom post shader or underwater warp. Your gamma and brightness still apply.

### P1458 Blinding light glows fixed; Light glows switch
- Light glows a map sets to show only up close no longer fill the screen from across the room (surf_beginner2 stage 7).
- The Graphics menu has a Light glows row, so turning Sprites off no longer leaves the lens-flare glows on.

### P1454 No "Not Responding" while a big map loads
- A map whose first load takes several seconds (surf_quarantine with CS:GO content) no longer turns the window grey with "Not Responding" while it loads.

### P1453 Loading screen: named steps, the map's own models and its picture
- Each step names what is loading: "Mounting CS:GO content" (with the wait on screen), "Loading textures: CS:S, HL2, the map", "Loading models (3): dagger".
- Maps with their own models show one as the spinning wireframe: surf_gigapede's dagger and boid, bhop_ceaseless's butterfly, spider and dragon, Patrick on surf_bikini_bottom, and 10 more maps.
- The wireframes face you side on; Settings has "Loading-screen models: side on / from above".
- The map card shows the map's own screenshot instead of the small browser thumbnail.

### P1452 Keyboard input survives an input restart
- Input restarts protect device resources while they are rebuilt; if Windows refuses to stop raw keyboard input, the game keeps the existing device working.

### P1451 No string-cleanup hitch early in each map
- The memory the game code's string cleanup works in is now set up while the map loads, so the first cleanup of each map, usually during your first run, no longer stutters for it.

### P1449 Jargon: a bot that surfs a map from a leaderboard run
- The TAS menu's Jargon tab: pick one of the leaderboard lines you have on as the guide, and Jargon surfs the map ramp by ramp along it, searching each ramp's board and flight. Manual TAS keeps the old tools.
- The route is drawn in the world: ramps as see-through planes, boarding points as handles. Edit closes the panel to fly around and drag them; Esc brings it back. You can also place air points to steer a flight.
- Effort (Quick, Normal, Thorough) sets how hard each ramp is searched. A ramp that keeps failing sends it back to the one before; when it overshoots a ramp, it comes in wider on the next try.
- Strafing in the air: Tight, or Wider so it does not flip left and right every frame. Where it boards: the guide's spot, or try 5 spots on each ramp and keep the one that carries the most speed to the next ramp.
- Restart from the start zone, go from where you are, or redo from any stretch. Watch the search lines live, from your view or an overview camera that follows the line, with a thinking panel.
- These are local practice tools: they are refused on the lobby servers.

### P1447 Website replays play on Strata maps, and load faster
- The website's 3D replay viewer now draws Strata Source maps (and a dozen other maps that failed): every map in the library loads.
- Maps with lots of curved terrain build up to 5x faster in the viewer (ahop_coast 11 s to 2 s).

### P1446 Smaller stutters every 15-20 seconds, on every map
- The game code's string cleanup used to freeze one or two frames every 15-20 seconds while it copied and freed a large block of memory.
- It now keeps that memory between cleanups: the slowest frame it causes went from 7.5-12 ms to 4.5-6.4 ms on surf_nuclear, and the same applies on every map.
- `r_spikes` (see P1444) now also shows what the slow frames did in prediction and network handling, and `r_spikes 2` names the game-code functions behind a slow frame.

### P1448 Fetch: any leg, any player, from KSF and Momentum
- The leaderboard's Fetch button (was Fetch KSF) now asks both KSF and Momentum Mod for the leg you are on, refreshes it, and works on maps and bonuses with no times here yet.
- It is on the KSF, Momentum and All filters, in game, in the menu's leaderboard and on the website. KSF replays for that leg download first.
- Player profiles have a Fetch button too: it asks KSF and Momentum Mod for all of that player's records, stages and bonuses included.
- Everything fetched arrives in the background over a few minutes; press Fetch again for 100 more times.

### P1443 TAS: a much faster optimizer, and an energy goal
- `tas optimize <ticks> <left|right> ... fast` tries hundreds of turns, boards and flicks in a second and plays only the best -- the old search played every try (about two seconds each).
- `energy` scores speed plus height instead of speed alone, for maps where you need every bit of energy to make the end.

## 0.1.43 2026-11-09

### P1444 Find what makes a frame slow: r_spikes
- `r_spikes 1` (with `r_frametime 1`) keeps the slowest frames since `r_frametime_reset`.
- `r_frametime_dump` now lists what each one spent its time on: game code, draw calls, map visibility, the display, the network, late shader compiles, water and glass views.
- For tracking down the stutters behind the 0.1% lows.

### P1440 Model parts and animations maps switch
- Models with swappable parts now show only the part the map picks, as in Source: bhop_crash_egypt's crates are whole boxes until you break them, then shatter frame by frame. Before, every part drew at once.
- Props that maps animate now play it: bhop_crash_egypt's nitro crates jiggle.

### P1442 More shaders prepared while loading, without "Not Responding"
- A map's load may now spend up to 6 seconds (was 2) preparing shaders, so slower PCs finish preparing them during the load instead of stuttering through the first run.
- The window stays responsive meanwhile: Windows no longer marks it "Not Responding" while shaders are prepared.
- A saved setting still on the old 2 seconds moves to 6 once you have this version; a different value you chose is kept.

### P1441 Fewer stutters the first time you play a map
- The game now prepares the shaders of all 60 tested maps while a map loads, instead of the first time each one is drawn.
- The first run on a map, after a new install or a graphics driver update, stutters far less: surf_tendies went from 64 small freezes (up to 71 ms) to 4, and its slowest frames from 58 to 139 fps.
- The first load of each map can take about a second longer on such a PC; later loads are as before.

### P1432 Sprites and particles maps spawn
- Sprites a map spawns when something happens now appear where it spawns them: bhop_crash_egypt's CHECKPOINT letters at each checkpoint, bhop_exodus's pictures. Before, they never showed.
- The same for particle effects: booster puffs on bhop_lego2, bhop_japan, bhop_nature, bhop_rin, bhop_epiphany2 and bhop_angst, and bhop_crash_egypt's TNT and Nitro explosions.

### P1439 Screen overlays and shooters
- Full-screen overlays maps put up (7 maps: oil splats, drug effects, flashes) now show, and shooters that fling props (8 maps: plushies, debris, shell casings) now fire.

### P1438 Text in the world
- Text that maps place in the world now shows (24 maps): signs, credits, tutorial hints, and counters and countdowns that change as the map runs.

### P1437 More consistent save loads
- Save lead-in no longer snaps to the held view when load updates arrive separately. Rewind loads keep their saved trail and view, even if the selected save changes before the load is displayed.

### P1436 Fish swim
- Fish pools now have fish (28 maps, about 1,300 fish): they school, wander round their pool and dart away when you come close.

### P1435 Explosions
- Explosions a map sets off now happen (47 maps): a fireball with smoke, embers and flying sparks, the explosion sound, and a scorch mark where it went off.

### P1433 Steam, sparks and fires maps switch
- Steam jets are drawn (95 maps), and maps can turn them on and off.
- Fires and sparks a map starts, stops or sets off on an event now do so, including fires that burn out.

### P1431 Lights and sprites maps switch
- Sprites and spotlights a map switches on, off or toggles now do so (about 1,000 on 100+ maps): checkpoint sparkles that appear when you reach them, light shows like surf_orbion's rings of spotlights. Ones that start hidden were never drawn before.

### P1430 Electric arcs
- Tesla coils now spark (point_tesla, on 132 maps): jagged electric arcs out to the nearest walls, fired when the map switches them on or sparks them. Beams set to arc at random draw the same way.

### P1428 Look triggers and map minigames
- Triggers that fire when you look at something for a moment now work (21 maps), including their timeouts.
- Map minigames that read your keys (game_ui, 20 maps: bowling, races) now get your movement and attack keys. They do not freeze you in place yet.
- Breakable walls that a map damages through outputs break when their health runs out, and props that change skin through outputs now change.

### P1425 Things maps spawn on an event now appear when they should
- Entities a map spawns from a template (130 maps: checkpoint teleporters, collectibles, buttons) are no longer there from the start; they appear when the map spawns them, as often as it does.
- bhop_4muddz and similar maps: the teleporter you get at a checkpoint works every time instead of only once.
- Map outputs aimed at names ending in * (any name starting with that) now reach their targets (54 maps).

### P1426 Beams between points
- The laser and electric beams maps run between two points now draw (env_beam: about 1,200 on 90 maps), switched on and off by the map; striking beams flash as they do in Source.

### P1422 Faster maps with lots of glows and sprites
- On maps full of glows and sprites (surf_fairy, surf_jumble...) the check that hides sprites behind the sky now does a fixed amount of work per second, and only for sprites you can see: surf_fairy went from about 225 to about 300 fps.
- At 60 fps or below the check works as before. Glares on very wide screens, or with an unusual FOV mode, no longer freeze at the screen edges.

## 0.1.42 2026-11-08

### P1423 Graphics menu: option numbers, Movers and Mover light
- The Source Renderer menu (gfx_menu) shows where each setting sits, like "Full reflect (6/6)": 1 is the fastest option, the last is the fullest. Water, Glass, Prop distance, Tool brushes and Reflection AA now step in that order.
- New Movers row: Off hides the moving decorations (passing trains, swarms, spinning props you cannot touch) for speed; on surf_centipedes about 2.4 to 2.1 ms a frame. Moving things you can hit always show.
- New Mover light row: how often moving props update their light, 1/s (default), 4/s or every frame. Every frame costs a lot on swarm maps; below once a second saves nothing, so that is the lowest.

### P1418 Crash reports you can send
- If the game ever closes with an error, the next time you join a lobby a box offers to send the error and the last console lines (typed commands and anything naming a password or key are left out). F6 sends it; nothing is sent without that.
- ui_crash_report 0 turns the offer off.

### P1417 A broken game file no longer closes the game
- A map, model or texture file that claims an impossible size (over 2 GB) is now skipped with a console line naming it, instead of closing the game with a "BZ_Malloc: Failed on allocation" error.

### P1416 Map effects that fire on an event
- Particle effects a map plays when something happens now show: booster and teleport bursts, fireworks, badge pops, and glows a button switches on. About 200 of them on 29 maps, fired when the map starts them, as in Source.

### P1413 Steadier frames with an fps cap
- With an fps cap (cl_maxfps / fps_max), each frame now starts just early enough to be ready and is shown exactly on time, instead of starting on time and being shown whenever it finishes.
- At a 100 fps cap, 99% of frames now land within 0.1-0.4 ms of 10 ms (before, 1-3 ms late was common). Input is read about 3-6 ms before the frame shows, far less than the old swap-holding mode (sys_framepacing 4).
- sys_framepacing 1 brings back the old pacing; uncapped, with vsync on, or on D3D/Vulkan nothing changes.
- The frame-time graph (r_frametime) now times frames when they reach the screen.

### P1410 Clicking the game window no longer presses your mouse bind
- When the game is in the background, the click that brings it to the front now does nothing in the game.
- Before, it also pressed whatever Mouse 1 or Mouse 2 is bound to -- with duck on a mouse button, clicking back into the window mid-run ducked you and could wreck the run.

### P1414 Joining a lobby that is changing map works at high ping
- Asking for a map no lobby is running switches a lobby to it and puts you there. With a slow connection (around 400 ms) the game used to give up and say the server never came live, even though the lobby had switched.
- Now it waits for the switch properly, for up to 45 seconds.

### P1412 Smaller client game code
- The game code a lobby sends you is 3 MB smaller (8.0 MB to 4.9 MB), so joining after an update downloads faster. It runs exactly the same.

### P1411 Map particle effects on 118 more maps
- Maps that come with their own particle effects (glows, embers, waterfalls, rising shapes) now draw them on 122 maps instead of 4. Effects that only fire when something happens (a booster, a button, a teleport) are not drawn yet.

### P1409 Faster see-through surfaces with exact sorting
- With r_blendsort 2 (see-through surfaces sorted back to front), maps with many glass or see-through faces no longer recompute every face's centre each frame: surf_bossfight went from about 280 to about 490 fps. The picture is the same.
- r_blendcache 0 brings back the old way.

### P1408 Five crosshairs
- The crosshair setting (HUD editor) cycles five crosshairs and off: a new green plus, a small white dot and a magenta plus join the first two. Each draws at its own size.

### P1405 Teleports that check your name are predicted
- Many maps rename you as you go (each stage, each bhop block) and send you back with teleports that check that name.
- Falling into a stage's reset now takes you straight to the stage start instead of stopping at a hidden room and jumping a moment later. About 22,000 teleports on 577 maps.

### P1403 Prediction reports carry packet timing
- A prediction report now records when each update from the lobby arrived, so the remaining snaps around saves, loads and resets can be traced. Reports are no longer offered for the first moments after a slow map load.

### P1400 Type your own binds; more actions in the key settings
- The Keyboard tab (K) has a "Your own command" box: type any console command, press Enter, then click keys to put it on them. The keys already running it light up.
- Click a key, then Edit to change what it runs (Enter saves, an empty box clears it, Esc cancels) or Clear to unbind it.
- New actions in both tabs: Report, Surf view, Entity view, Entity inspector, Zone editor, Run graph and Race ghost under Tools; Scores, Chat, Console, Main menu, Patch notes, Screenshot and Fullscreen under Game.
- Esc and your last console key can't be cleared or taken from the panel, so you can't lock yourself out; reset keys puts the console back on its usual key.

### P1402 New defaults: flat water, see-through surf_view
- A new install's water is the flat transparent sheet instead of the dithered one: they cost the same, and the flat one is cleaner to look through. Settings you already chose are kept.
- surf_view and ent_view draw see-through planes with outlines by default. If you never changed the old dithered look, it switches once (the console says so); surf_view_style picks another.

### P1398 Moving things are cheaper to light
- Props that move (surf_centipedes' skull swarms in the sky, things riding tracks, other players) look up the map's light about once a second instead of every frame, and fade smoothly to each new value, so the light never steps.
- surf_centipedes' stage starts went from under 200 fps to 460-920 at the default settings. r_modellight_moverate sets how many times a second; 0 is every frame.

### P1397 Noclip no longer files prediction reports
- Turning noclip on or off in a lobby is no longer counted as a prediction error, so it no longer writes or offers a report.

### P1396 Teleports whose names differ in capitals are predicted
- About 1,000 teleports on 123 maps (surf_delight, surf_tycho, surf_prevail, surf_mesa_mine, surf_kitsune and others) spell their destination with different capitals than the destination itself. The server always took them.
- Your game did not predict them, so each one sent you a moment late with a jump. They are predicted now.
- surf_bossfight's intro drop is decided by the server alone and no longer files prediction reports.

### P1394 Teleports that push you are predicted
- Teleports that also give you a push as you enter (surf_perennial's speed loops, 63 teleports on 31 maps) are predicted again instead of being left to the server, which snapped you to the exit a moment late each time.

### P1386 Water walls and slopes share the view's reflection
- With Full reflect water, walls and slopes of water, water seen from underneath, and water on moving parts of a map now use the same reflection and refraction as the main water you can see, as Source does.
- Before, each drew the whole scene again every frame. bhop_ceaseless looking back at the start: 214 to about 450 fps. surf_affliction's lava channel: 8 to about 600. The picture is the same in nearly every view; r_waterwalls 0 brings back the old way.

### P1392 Keyboard view in the key settings
- The key configuration panel (K) has a Keyboard tab: a whole keyboard and mouse showing what every key does. Pick an action from the list, then click keys to put it on them; right-click a key to clear it. Keys bound to the action you picked light up.

### P1391 Report a problem (F3)
- Press F3 to send a report: pick a subject (Poor performance, Bad rendering, Bug, Map or zones, Feature request, Other) or type your own, say what happened, and send.
- A screenshot of the moment you pressed F3 goes with it, plus the map, your position and save, frame rate, settings and game version, so you don't have to type those. Esc closes it and keeps your text for next time.

### P1390 surf_colony's sky
- The headcrab canisters in surf_colony's sky now fly round their routes instead of hanging still.

### P1388 Trains keep the map's speeds
- Trains and other things that run on tracks speed up and slow down where the map says (surf_christmas2's sky, bhop_collective's screens), instead of keeping one speed the whole way.

### P1387 Spinning scenery moved by your game
- Spinning and sliding scenery (windmills, asteroids, fans and what rides on them) is moved by your game from a clock the lobby sends once, instead of the lobby updating it 20 times a second, so it turns smoothly.

### P1385 Map messages in crisp text
- Messages a map puts on screen (like surf_centipedes' "Press E (+use) in any startzone" line) and its hint boxes are drawn at a real font size on whole pixels, so they are sharp instead of resized and blurry.
- surf_centipedes' moving sky costs your game less each frame.

### P1384 Loading a save is the same at any ping
- With a lead-in set, the run-up into your save now starts the moment you press the load key, and a tap lets you go when the lead-in ends.
- Before, both waited for the server to answer, so on a distant lobby the view sat on the save, jumped back up your path and counted down from less than the lead-in.
- A lead-in of 0 now lets you go on the tap itself, at any ping.
- Loading a save with a long recorded path no longer freezes the game: on the longest saves (about 46,000 points) the freeze was a third of a second, now it is a few hundredths. Your run line comes back a moment after the load instead.

### P1383 Noclip speed on the lobbies
- Shift + mouse wheel while noclipping now changes your flying speed on the lobbies too, not only in a private game. It changes only your own speed.

### P1382 Missing textures: what is not found, and a report
- When a map shows missing (pink and black) textures because a game it takes them from was not found on your PC, the message now names that game (for example Counter-Strike Source or Half-Life 2) instead of saying the map is broken.
- If it is installed on another drive, type fs_steamlibs in the console.
- Once a map, the game tells the lobby which textures were missing and which games were not found, so missing content can be fixed without asking you. No file paths are sent; cl_matreport 0 turns it off.

### P1380 Pixel-art map textures
- Pixel-art signs no longer show slivers of their neighbours at the edges, and stay even rather than jagged when seen from further away (surf_centipedes' title).

### P1378 Things that fly along a track now move
- Things a map sends flying along a track, like surf_centipedes' swarms in the 3D sky, now move. Your game moves them itself, so they cost the lobby nothing.

### P1381 Personal bests survive a mode change
- When a map moves between surf and bhop, your local best and your lobby times on it are compared by time, not by tick count, so a slower run no longer counts as a new best (or a faster one as not).
- Zone editor: clicking the mode that is already selected keeps your custom air acceleration, and a tier you did not change is not sent again.

### P1376 New default picture: your screen's size with anti-aliasing
- The game now draws at your screen's own size with 4x anti-aliasing, and water and glass reflections with 2x, instead of drawing at twice the size and shrinking it. Edges stay smooth for far less work on the graphics card.
- If your settings were still on the old default, they move once to the new one (the console says so). If you had already lowered Render scale for a slower PC, nothing changes.
- The graphics menu's Display page has two new rows, Anti-aliasing and Reflection AA, beside Render scale.

### P1373 Light glows after a teleport
- After a fail or a stage teleport, light glows from where you were no longer show through walls for a moment when you turn towards them. Glows you can see from the new place fade back in within a moment.

### P1375 Save-load countdown
- A small centered millisecond countdown shows the remaining save-load lead-in. Waiting for a server answer says Loading save; keeping the load key held says Release to play once ready.
- Save & load in hud_edit has one Lead-in field in milliseconds, rather than two controls for the same setting. Your existing value is kept.

### P1372 Historical warm saves keep recording
- Newly created saves from a live rewind retain the recorder state needed to keep recording after a warm load. Existing incomplete saves and old cold-rewind duration errors are unchanged.

### P1371 Bhop maps start on the jump; the zone editor sets mode and tiers
- Every map named bhop_ plays as a bhop map: 100 tick, air acceleration 1000 and the timer starting on the jump, including the five that Momentum lists under other modes.
- The zone editor's Map properties can set a map's mode for the lobbies (click Surf or Bhop) and its Momentum and KSF tiers. Save settings, Save zones, then Publish saved; lobbies use them from their next map load.
- The HUD and scoreboard show a tier set in the zone editor.

### P1369 Lobbies use the same map list as your game; every bhop map runs 100 tick
- The lobbies now read each map's Momentum mode, tier and stage count from the same list your installed game uses, so a map plays by the same rules online and offline, and lobbies show the tier.
- agtricks, df_cavernish, df_yungstrafe08 and kz_bkz_goldbhop_v2 run bhop rules on the lobbies now (100 tick, air acceleration 1000, timer starts on the jump), as they already did offline.
- bhop_badwater, bhop_canals, bhop_nightmare, bhop_odyssey and bhop_ytt_cruma run 100 tick and air acceleration 1000 offline too.
- ahop_coast's lobby timer now starts on the jump, as it does offline.

### P1367 Your own replays look the right way, goto, ahop_coast
- Watching your own lobby replay no longer shows the view turning before you do. The camera was ahead of your body by your ping (a third of a second for many players); it now lines up.
- Players who leave a lobby no longer stay behind in the player list as "unnamed".
- New goto command: goto (or goto spawn), goto main, goto start, goto s3, goto b1. goto_spawn still works.
- ahop_coast's teleports, water resets and doors work, and the lobbies run it at Momentum's bhop tick rate and air acceleration.
- Name filters now match the way Source does (any case, trailing *), so checkpoint triggers on about 40 maps such as surf_autosave and bhop_kirous behave as their authors made them.

### P1366 Comparison bars and held-save travel
- Compare speed and energy both at the same elapsed time and at the nearest point on the displayed reference. Centered bars keep the numeric differences visible.
- Travel through the saved path into a held save, then return control at the saved point. Missing local paths safely keep the ordinary hold.
- Keep segmented local bests separate from clean personal bests, so a faster segmented result does not disappear behind a clean-run receipt.

### P1365 Fewer first-play shader stutters
- Shaders that Tensor2, Ceaseless, Boreas, Garden, Demise and similar maps need with full water and glass effects are now prepared while the map loads, instead of the first time you see them.

### P1364 Prop lighting prepared before you play
- Static prop lighting is worked out when a map loads, so new props no longer cause a stutter the first time they come into view. On Ceaseless the first run no longer hitches near the 11 second mark.

### P1363 Faster light glow checks
- Light glows and shafts check the sky far faster on maps with many of them: about 25% higher frame rate on Tensor2, with identical results.

### P1362 Tiny ramp surfaces
- Tiny ramp faces no longer invalidate a whole map's downloaded marks.

### P1361 Background diagnostic scheduling
- Background diagnostics avoid starting new source work once their cooperative time budget is reached. Work already in progress still finishes normally.

### P1360 More optional ramp marks
- Expand replay-baked ramp wear and boarding marks across popular maps and the priority bonus list. Each map has one optional atlas; unavailable recordings and unpainted geometry remain explicit gaps.
- Add verified R2 delivery and smaller compressed text downloads with a local-server fallback. Marks remain opt-in and are not added to game packages.

### P1359 Recording diagnostic version numbers
- Recording diagnostics now withhold similarity metrics for unsupported numeral notation in version numbers.

- Reduce first-traversal static-prop lighting stalls without changing the lighting or visibility quality.
### P1357 Lower client collision-query overhead
- Reduce CPU overhead from light-visibility queries, particularly on Tensor2, without changing light visibility, ray budgets or rendering quality.

### P1355 Experimental local section search
- Select earlier inputs and a later observed ramp face to try nine bounded turn/crouch candidates against its arrival region, then preview the complete retained future. Results are best found, not a global fastest route.
- Progress and Cancel stay tied to your own source and search. Keep waits for complete replay; Discard restores the original full line, settings and future without inventing input credit.

- Fix decorative-brush prediction corrections on the NanoPi lobbies.
- Keep board-run labels visible with board paths hidden, and show boarding energy change beneath the main contact label.
- Snap zone-editor geometry to invisible player-clip faces shown by surf_view, and sharpen teleport destination names.
- Improve point-filtered cutout textures at grazing angles without blurring their close-up pixel detail.
### P1351 Bounded map preparation and honest readiness diagnostics
- Loading briefly waits for known pending resources and remembered shader work, with explicit timeout and failure diagnostics instead of an unbounded wait.
- Developer diagnostics identify shader compilation and image work that happens after loading. This is not a promise that every future resource is already resident.

### P1350 Native contact sections for local TAS lines
- Browse observed ramp faces separately from your manual markers, and jump to their input ranges without losing the rest of your line.
- Keep complete observations across safe marker-only edits; changed previews stay separate and Discard restores the original map. This is not yet an automatic next-ramp solver.
- Validate large saved lines without a second full read in the load command; pending observation pages retry automatically and failed sources stay unbound.

### P1349 Reliable developer compiler results
- Compiler output and requested debug-file failures now stop compilation instead of returning success. An unavailable decompiler reports its missing capability safely.

## 0.1.41 2026-11-06

### P1348 Correct overview state on exit
- Leaving map-only noclip keeps normal dynamic lighting intact, including cached and realtime-lighting policies.
- Hidden weapon bursts, recoil and scope feedback are discarded rather than replayed on exit. Viewmodel preferences and watched profiles still update while hidden.
- The overview only accepts already-loaded structural models; unloaded decorative models cannot slip through the brush exception.
- Zone editing still processes clicks and drag releases at the current aim in the void, without drawing editor world overlays.

### P1347 Fetch KSF boards and gentler replay retries
- Added Fetch KSF buttons to the in-game and map leaderboards for the selected course and direction; available replays follow in the background.
- Made KSF replay fetching gentler: missing files no longer stall the whole importer, and temporary replay-server errors use targeted retries while genuine rate limits remain protected.

### P1345 Smoother noclip overview and accurate frame reports
- Outside-map noclip skips decorative props and effects while keeping the map and structural brushes visible. Normal in-map rendering settings are unchanged.
- Fixed a first-exit rendering stall caused by cosmetic prop lighting returning inside reflections. Recursive reflections now keep the selected map-only policy.
- Frame reports retain long stalls and disclose sampling exclusions. Explicit reports calculate exact raw percentiles and tail averages; live estimates are labelled.

### P1343 Relative teleport parity
- Relative teleports stay invisible pass-through triggers when enabled and preload their destination like ordinary teleports. Prediction reports now distinguish server-only relative snaps without hiding same-destination prediction errors.

### P1342 Smoother short save chains and correct release speed
- Two or three rapid save steps in either direction can now be predicted. Fixed releases using a previous save's velocity; unknown destinations are not guessed.

### P1341 No stale boost after velocity-reset teleports
- Fixed predicted push velocity surviving teleports that reset or redirect velocity. Keep-velocity and landmark teleports still preserve their intended speed, and a later push still works.

### P1340 Developer export and dump safety
- Hardened developer export/dump handling and made failed outputs report failure instead of silently succeeding.

### P1339 Downloadable replay-baked ramp atlases
- Request a map's prebaked wear/scratch atlas with rampwear_download, then enable marks or dirt separately. Larger atlases are verified and cached without increasing the engine's remote-picture limit; both effects still default off.
- Expanded replay inputs for Story/Event ramp baking and moved the unchanged snowflake model alongside the Christmas assets.

### P1337 Safer developer-tool commands
- Hardened developer-tool command handling while keeping normal local developer workflows available.

### P1336 Name and navigate TAS sections
- A new Sections tab splits the complete captured local line at your named markers. Select a section's inputs or replay to its start or end without losing the later line.
- Add, rename, move or remove manual boundaries while paused. Marker edits save the full retained run, even from an earlier body; Undo/Redo keeps the original revisions.
- Marker names have their own text field, with safe held-key handoff to gameplay and the existing recipe editor. These are manual sections, not automatic ramp detection or a fastest-route solver.
- Oversized marker edits stop safely with the full saved line intact instead of exhausting the game server. Long lines can still be browsed; synchronous marker saving has a conservative size limit.

### P1335 Optional Christmas effects and closer ramp dirt
- Added a Christmas effects master switch, off by default, in Display Info and as r_christmas. It gates seasonal weather, snow, ambience and decorations while keeping individual effect settings.
- Ramp marks and dirt are now off by default. Enabled dirt sits much closer to ramps, using depth bias instead of a visibly floating layer; lift adjustments apply live.

### P1334 Clearer unavailable replay comparisons
- Replay review now distinguishes an unsupported recording model from malformed input. Both remain unjudged rather than being shown as a measured zero; saved historical results are left unchanged.

### P1333 Optional current-file check in replay review
- Admin replay review can explicitly check current files while keeping saved historical comparison results unchanged. Unavailable checks are reported separately rather than presented as a match.

### P1332 Snow rendering and snappier lightning
- Fixed black snow on Colin by correcting texture and baked-light bindings. The existing shallow snow caps remain cosmetic and do not change terrain collision.
- Lightning strokes and the dark gaps between them are three times quicker, preserving their brightness and the thunder after each burst.

### P1330 Better prediction timing diagnostics
- Command-tagged timing updates take priority over routine stat changes when space is available. Prediction reports now retain the timing seed and movement-step counts used to make the prediction, with clearer handling of incomplete evidence.

### P1329 Bring back the controls used at an earlier TAS tick
- Seeking a local TAS line now restores its saved movement, jump/duck, turning and vertical-look settings instead of showing the latest draft everywhere. Preview, Discard and Undo/Redo keep the right settings with each line.
- A new step keeps the restored requested aim until you deliberately change your local view. Editing raw inputs marks only the changed ticks as having no saved turning preset; older literal recordings stay honest about missing settings.
- Re-authoring the same key presses keeps your new turning settings through previews. No-op edits retain known settings, and quiet refreshes no longer overwrite a queued vertical-look choice.

### P1327 Textured, lit snow and storm previews
- Colin's snow uses the mounted Source snow textures and baked map lighting instead of a fullbright white layer. Exposed caps gain shallow, uneven depth and visible edge rims; collision is unchanged.
- Snow-covered grass uses mounted Counter-Strike: Source snow footsteps, with Momentum's snow steps as a fallback.
- Weather uses the owner's rain/snow loops and thunder, compressed to small mono64kbps Vorbis files. Choose the ambient loop without changing map precipitation.
- Lightning fires randomized multi-flash bursts before the thunder. Added repeat-preview and storm-interval controls, with no dynamic lights or per-frame lightmap updates.

### P1326 More reliable prediction-report input details
- Fixed command timing, buttons and movement inputs being attributed to the wrong command in some prediction-error reports. This improves diagnostics; it does not change movement.

## 0.1.40 2026-11-05

### P1324 Complete winter downloads
- Fresh installs now include the winter/Santa models, weather audio and map-specific media, with the holiday asset license retained.
- Fixed Colin's baked weather header being rejected, restoring its sky, ice and sheltered-audio setup without changing terrain or roof coverage.

### P1323 Named input templates for local TAS
- Save a named selection of captured input, then preview its keys and view angles onto an equal-length selection in another compatible local attempt. Inputs after the selection stay available; Keep, Discard and Undo/Redo retain the original.
- Templates reuse recorded input, not a saved world or a newly optimized route. Supported current-run replay is still required; ramp sections and the next-ramp solver remain in progress.
- Recipe name typing keeps chat shortcuts in the field and releases movement safely on focus changes. A held name key cannot be rebound by a later key-capture panel. Existing or unreadable unfinished templates are preserved rather than overwritten.

### P1321 Fewer false prediction-error alerts after resets
- Reduced false prediction-error popups when several resets are sent in quick succession over a higher-latency connection. Movement and the underlying diagnostic history are unchanged.

### P1320 Keep paused runs safe during ownership checks
- A paused run stays intact while ownership is unavailable or belongs to another game key. Starting or finishing a fresh run now uses the same discard checks as the manual command, without repeating the warning every frame.

### P1319 Snow-facing and ramp-mark corrections
- Colin's snowy grass and exposed snow caps use the intended white-snow material and outward faces instead of cached purple fallback/undersides. Walking on its snowy grass adds quiet crunches without enabling all game sounds.
- Our installed falling snow replaces new map-native snow emissions while active; disabling it restores the map's snow. Rain and other map effects are unchanged.
- Ramp marks sit 2 units above the ridden surface instead of 0.75, retaining the small constant depth bias. Native surfing acceptance is still pending.

### P1318 Smoother first views
- Fixed an unnecessary first-view lightmap rebuild that could hitch when a new area or water reflection first appeared, without reducing lighting quality.

### P1317 Colin Christmas theme
- surf_colin_blaster_69000 has authored snowy grass and exposed snow caps, distributed snowmen/trees/gifts, falling snow, cosmetic ice, storm sky, light mist and winter audio. Collision and liquid damage are unchanged.
- Its automatic theme can be disabled with the Display Info checkbox or r_colin_winter 0; individual snow/weather/prop options remain separate. Other maps keep their existing defaults.

### P1315 Winter rendering corrections
- Christmas props face outwards, and light mist becomes more visible without abruptly disappearing up close. Close fields shrink smoothly to retain their coverage budget.
- Ramp dirt sits slightly above the surface to reduce flicker while riding and at grazing angles.
- Enabled winter weather adds a persistent moving storm sky and reversible cool map lighting, recovers a late map-name update, and offers an immediate lightning check.

### P1314 Preview edits to a captured local TAS line
- Supported local TAS practice can keep the captured input line visible while seeking earlier, preview a change without replacing its original, then Keep or Discard it and Undo or Redo retained edits.
- Timeline keeps the main editing controls together; project, checkpoint, signing and legacy speed-search tools move to a separate Project tab. Ramp sections and the next-ramp-constrained solver are still in progress.

### P1313 Retry keeps momentum and the right start status
- A fresh retry carrying extra ground speed is shown as practice without changing your saved movement. Falls, upward pushes and continuing a running attempt keep their saved status.

### P1311 More map shaders in the loading warm-up
- Three additional shader variants used in Boreas and Demise join the loading-time warm list, without changing image quality or your saved settings.
- This expands first-visit coverage; it does not remove every first-use hitch or make busy map views cost the same to render.

### P1309 Optional winter weather preview
- An opt-in winter preview adds crossfaded outdoor/sheltered wind, delayed thunder and a short sky-only flash with lightning. It stays off pending moving-view checks.
- Frost and Christmas have provisional static liquid frost layers. Contents, collision, movement and lava damage are unchanged; this does not make liquids safe to walk on.
- Sky lightning is previewed on Frost. Christmas's larger sky mesh is held out by the sizing cap; Bluewinter has no eligible world sky/liquid mesh.
- Winter shader variants join the loading-time warm list rather than deliberately waiting for the first mist puff or storm.

### P1308 Independent TAS surf controls
- TAS practice gets a movement-key pad, independent auto strafe, fine turning, held jump/crouch and optional view-only vertical following. Recent warm ticks restore their control settings; the full captured-run editor is still being built.
- TAS turning preserves fractional/negative yaw instead of repeatedly corrupting its cached heading. Ground and crouched-ground guidance use the real mover rules rather than the old air-only preset.

### P1307 Ramp marks across client updates
- Ramp marks keep their intended brightness when client files update at different times; older shader files retain the previous rendering mode.
- Additional existing replays drive provisional ramp-mark bakes for Frost, Simple and Garden. The much larger Christmas overlay stays staged until its moving-view cost is checked.

### P1304 A permanent Christmas Santa hat
- A small red-and-white Santa hat has its own inventory cell and shares the headwear slot with the party crown; your aura stays independent.
- Linked players present on a trusted lobby during the enabled Christmas event earn the hat permanently. It is not auto-equipped, survives event end, and cannot be claimed from a web or menu visit. Event activation is off until its dates are chosen.

### P1301 Smooth view under a sloping roof
- With your head against a sloping roof the lowered view now follows the roof smoothly instead of stepping down in small jumps many times a second, for example flying fast under a descending ceiling.

### P1302 Holiday props and lightweight mist preview
- Snowmen, snowy decorated trees and gifts are available on provisional Christmas, Frost and Bluewinter layouts. Decorations are visual-only and can be disabled in Display Info.
- Optional light mist uses shader-animated wisps with strict size, range, draw and coverage caps. It defaults off until moving-view performance is qualified; enable Light mist in Display Info to preview it.

### P1297 Segmented runs are not completions
- Your profile's maps finished, completion bars and finished counts leave out maps you have only finished as a segmented run. Segmented times still show on the boards and in your maps with a time.

### P1296 Reflections at 60 per second
- Water and glass reflections are redrawn 60 times a second by default instead of 144, so they cost less GPU time. A saved 144 moves to 60 once; r_capturerate sets another rate.

### P1295 Chat commands typed any way
- Warp commands work however they are typed in chat: !b3, !b 3, /b 3, /b3 and !B3 all go to bonus 3, and !s, !m and !r take the same forms. They stay in your lobby's chat instead of the global room.

### P1300 Ramp scuffs, knife sounds and sky recovery
- Ramp wear has a longer adjustable range, stronger scratches and broad distant scuffs instead of losing the fine detail abruptly. Atlas seam bleeding and grazing-angle depth bias are reduced; smooth ride lines gain a subtle optional polish highlight.
- Knife inspect sounds warm after equip instead of first resolving every new sound during the animation. Sound aliases no longer keep paths from a different weapon package.
- A disabled or unsupported visualizer sky releases its stale override when a map loads, allowing maps without an authored sky to use the default sky again.

### P1299 Gravity carry status through supported jump-height offsets
- Carried gravity effects keep their run status through more supported normalized jumps on maps with a takeoff-height offset. Jump height, movement and normal map-authored effects are unchanged.

### P1298 TAS workshop remembers its tab
- Close and reopen the TAS workshop: it returns to Timeline or Shared instead of always switching to Next input. The timeline still refreshes before old rows can be edited.

### P1161 Fresh TAS project loads
- TAS projects can load and replay in a fresh supported session without first building rewind history. Legal-start rewind keeps working from a fresh start.
- Loading a TAS project while noclipping or held now refuses before changing your body or saved timeline. TAS remains assisted practice.

### P1154 TAS frame advance at 100Hz
- TAS pause, frame advance, retained rewind and input replay can use a selected 10ms Source clock as well as the existing 15ms clock. Default movement timing is unchanged.
- Clock changes stop queued TAS work instead of silently reusing it. Reload the map after changing its clock before starting a new timeline. TAS remains assisted practice.

## 0.1.39 2026-11-04

### P1292 No more 20-30 ms hitches from the game's string cleanup
- The game code's temporary-text cleanup could make a frame wait for it to finish (17-30 ms hitches on surf_demise, surf_boreas and surf_monolith); it never waits now, and runs about six times less often. 0.1% low on those maps: 125-189 to 150-258 fps.

### P1289 Replays: energy after scrubbing back and from replay saves
- Scrubbing a replay backwards measures energy from the zone the run had reached by then, not the last one passed, and a hand-set zero stays put.
- A save made while watching a replay keeps that replay's energy zero when you load it, instead of your own.

### P1283 No more lighting dips at light-heavy spots
- Models (your knife and hands, other players, moving props) no longer re-check every map light each frame: they remember which lights they can see and re-check a few each frame, brightest first.
- Walking through bhop_ceaseless's light-dense area: 1% low 137 to about 380 fps, stutters 175 to almost none. surf_voyager's moving asteroids no longer stutter.
- hl2_lt_vcache 0 turns it off.

### P1284 No hitch when a new part of a map comes into view
- Every map used to rebuild its lighting, unchanged, the first time each surface came into view, because the light setting the server sends just after a load looked different from the one the map was built with.
- On big maps that froze a frame as you surfed into a new area (measured on surf_monolith: up to 34 ms in one frame, about 85 ms over a run; the same rebuilds showed on surf_demise and surf_boreas).
- It no longer does, and the lighting looks exactly the same.

### P1282 Fewer shader stutters on a fresh install
- The game now ships a starter list of the shaders 26 maps need (more to come), so their first play on a new install builds those shaders while the map loads rather than mid-run (surf_boreas on a fresh install: 28 mid-run shader builds gone).

### P1286 Snow
- Snow falls on Christmas and winter maps (surf_christmas 1 to 3, surf_frost, surf_bluewinter, surf_iceworld), only where there is sky above you, at almost no cost to frame rate. `r_snow 0` turns it off, `r_snow 2` brings it to every map.

### P1291 Record lines in chat
- When someone sets a personal best or a record, the chat line no longer starts with a "board" title: the green line says it. In the main menu's chat it now shows the player's picture, as the in-game chat does.

### P1290 Landing sounds as in CS:S
- With game sounds on (cl_game_sfx), a hard landing played Counter-Strike's fall-damage grunt, which CS:S only plays when you take fall damage (so never on surf). It now plays the footstep of the surface you land on, at full volume, as CS:S does.

### P1288 Tinted map surfaces as bright as in CS:S
- Map surfaces tinted by their material ($color) were drawn much darker than CS:S draws them: Source applies that tint in linear light. surf_eternity's stair-room walls are now about twice as bright, close to CS:S.

### P1285 Zone lines only where you can see
- Zone outlines now show only while their part of the map is visible from where you are, as in Momentum, so other stages' and bonuses' zones no longer show through the sky. `zone_pvs 0` shows them all again.

### P1280 CS:GO hands no longer cost frame rate
- The knife, CS:GO arms and sleeve each worked out the map's light at your eye every frame; they now share one look-up, refreshed up to 60 times a second (r_viewmodel_lightrate; 0 = every frame). bhop_ceaseless, hands out, moving: 462 to 628 fps.
- The plain-leather gloves (Specialist, Sporty, Slick, Motorcycle and others) no longer draw almost black.
- r_drawviewmodel 0 hides the knife and the hands, as it does any other view model.

### P1279 Replays measure energy from their start zone
- A replay's energy readout is measured from the start zone of the track or stage it plays, instead of from a jump when the replay begins outside that zone. Closing a replay gives you back your own zero.

### P1281 Faster water and glass at high frame rates
- Water and glass reflections are redrawn about 144 times a second instead of every frame (turned with your view in between, and redrawn at once if you move or turn far).
- At 200-300 fps on surf_eternity's glass that is about 40% more frames; at or below 144 fps nothing changes. r_capturerate sets the rate (0: every frame).

### P1275 Smoother map lighting
- Source maps' lighting is filtered bicubically, as Half-Life 2's 20th anniversary update does: smoother light and shadow gradients where a map's lighting is coarse. No measurable cost; r_lightmap_bicubic 0 turns it off (from the next map).

### P1277 Fewer shader stutters
- A surface drawn a new way for the first time (water seen from a new spot, a lit model, fog) needs a shader built for it.
- When your graphics driver had not kept that shader -- after an update, or once its cache fills -- building it froze a frame mid-run for up to a fifth of a second.
- The game now remembers those shaders and builds them while the next map loads, behind the loading screen (surf_boreas with a cold driver cache, as after an update: 11 mid-run stalls gone).
- It learns as you play: a map's first run can still hitch once at a new shader, and every later load covers it. That load takes up to about half a second longer the first time after an update. `r_glsl_warm 0` turns it off.

### P1278 Worn ramps
- On 23 maps, ramps look used: a film of dirt that riders have wiped clean along the lines people surf, and scratches where they land on a ramp, more and longer the steeper the landing (a landing parallel to the ramp leaves none).
- Built from replays of real runs. r_rampwear 0 turns it off.

### P1276 Smoother reflections
- With MSAA on (vid_multisample), water and glass reflections are anti-aliased too, so reflected edges no longer stair-step (surf_eternity's river and glass floors). It costs about 0.05 ms a frame on a fast graphics card;
- r_reflectmultisample 0 turns it off.

### P1274 surf_santorini's windmills
- Windmill sails no longer hang in the sky on their own. They were sent from places where the map hides their tower, and popped in and out as they turned. Now they show where the rest of the windmill does.

### P1273 Gulls that move
- Decorative props that play an idle animation in Source now play it here too: surf_santorini's gulls flap. Only props nothing collides with animate.

### P1272 Smoother spinning scenery
- Rotating and orbiting scenery, like surf_voyager's asteroids, now moves smoothly instead of stepping.

### P1271 No half-drawn stations on surf_voyager
- On maps built without visibility data (68 of them), parts of the map sealed off from where you are no longer show through the sky, cut off and shrinking as you got closer. Source hides them, and now so do we: surf_voyager's far stations among them.

### P1270 No black squares in space
- Glowing orbs drawn with a multiply effect, like surf_voyager's, no longer show as black squares.

### P1269 No seam on blended floors
- Blended displacement floors were drawn a quarter darker than the flat floor beside them, so a sharp seam showed (surf_starvald's crystal floor). Both now take the same light, as in CS:S.

### P1268 Glass and ice layers in order
- On a model with glass or ice, the see-through layers after the glass now draw over it, as in Source (surf_starvald's start platform).

## 0.1.38 2026-11-03

### P1267 No hitch after you spawn
- A map load ends sooner and the half-second hitch a moment after you spawn on a new map is gone: the game no longer re-reads every material in memory twice per load (bikini_bottom after another map: 1.1 s down to 0.04 s).

### P1266 Lighter movement prediction
- The game no longer redoes a collision check it has just made with exactly the same inputs: movement prediction on surf_voyager does about a fifth less work. Movement itself is unchanged, bit for bit.

### P1265 The map on the loading screen
- The loading screen shows the map you are loading at the bottom left: its picture, its name, and its author, tiers and stages as the map list has them.
- The loading screen's text is a little smaller.

### P1264 Bump mapping on map walls and floors
- Walls and floors with a bump map are lit the way Source lights them, so their cracks, grain and relief show (bhop_ceaseless's rock walls, surf_sedona's sand). Some read a little darker or brighter than before. hl2_rnm 0 turns it off.

### P1263 Particle rings on surf_fantasy
- surf_fantasy's laser rings have their swirling glow back, and the map's other particle systems all load (it lists three particle files; only the first was read).

### P1262 Smooth leaves and fences with MSAA
- With vid_multisample on, the cut-out edges of leaves, fences and grates are smoothed too, about as well as render scale 2, at no measurable cost. r_alphacoverage 0 turns it off.

### P1261 Less CPU work on Source maps
- Source maps no longer re-check every prop and terrain patch against what you can see each frame while you stay in the same part of the map: surf_demise spends about a quarter less time on it.

### P1259 The loading screen keeps moving
- Big Source maps no longer freeze the loading screen while they build their collision, materials and sky: on surf_eternity those were stops of 1.4 s, 0.4 s and 0.4 s.
- Starting a map yourself spends less time placing its entities.

### P1258 The loading screen says what it is doing
- Bottom left: the server it is connecting to and for how long, a download's file, percent, speed and size left, and how far the load has got.
- A join that downloads files (a lobby's update, a missing map) keeps the loading screen up instead of showing a black screen.
- The newest step shows how long it has been running, and the whole load's time sits under "Loading".

### P1257 Sharper depth far away
- The camera's near clip is 2 units instead of 1 (gl_mindist; Source's 3D sky uses 2, its main view 7), so surfaces far away fight each other less. Weapons keep 1. `gl_mindist 1` puts it back.

### P1256 Lasers that switch on and off
- Lasers that maps turn on, off or flash now do it: surf_hyper's ramp lights chase, and secret and stage lasers appear when their trigger fires (315 switches on 33 maps).
- `ent_fire <name> <input> [value]` fires a map input as in Source. It needs sv_cheats 1, and after it every run on that map counts as cheated until the map reloads.

### P1254 Energy on maps without a start zone
- With no start zone (or before you stand in one) the energy readout measures from your last jump and says "from jump", instead of "-- no start zone".
- Standing where you spawned or teleported now reads 0 before your first jump; it used to read the few units you dropped on arrival.

### P1260 MSAA works on Source maps
- vid_multisample 4 (or 8) now smooths the edges of the 3D view. Before, it did nothing on Source maps, because the scene is drawn off-screen first.
- Render scale 1 with MSAA 4 smooths edges like render scale 2 for about half the graphics work. Leaves and fences cut out of textures are not smoothed by MSAA.

### P1253 Momentum Beta map leaderboards
- Leaderboards of the Momentum maps still in Beta testing are now collected too, for the Beta maps the server has.
- When Momentum approves a map and clears its testing runs, the old testing times and replays are cleared here too, so the board shows only runs Momentum still lists. Maps whose testing runs Momentum kept keep them here.

### P1252 Laser beams on Source maps
- Laser beams in Source maps are drawn now: surf_fantasy's blue rings, surf_sky_city's flickering lasers and about 2,000 more on 180 maps.
- Lasers that start switched off, move with a part of the map or have no target are not drawn yet. vbsp_lasers 0 hides them.

### P1251 No more black stripes over fake skies
- The black hatching over far-away fake sky windows (surf_fantasy's last stage) is gone.

### P1250 Water windows and coloured brushes on Source maps
- Water and glass surfaces take the map's lighting instead of glowing flat white: surf_bikini_bottom's windows are a thin layer of water again, and water and lava on about 290 maps look as they do in Source.
- Coloured brushes show their colour, and maps that change a brush's colour now do it (surf_orbion's flashing panels).

### P1249 Prop lighting on older Source maps
- Props on 770 Source maps no longer take their light from the wrong place: surf_pantheon's yellow pillars are marble again.

### P1248 No more snags where prop ramps meet
- Ramps built from props no longer catch you where two pieces meet: the end of surf_sedona's ramp 3 and surf_pantheon's ramps ride through.
- The lobbies have it now. Until your game updates you may see a small correction at those spots on a lobby.

### P1247 Steadier KSF replay downloads
- One broken KSF replay file no longer stops that round of downloads, so the backlog keeps moving.
- Replays the converter could not read are fetched again as soon as the converter is updated, instead of waiting a week.

### P1245 Half-rate reflections (optional)
- New setting r_capturehalfrate 1: water and glass reflections are redrawn every second frame and turned with your view in between. surf_eternity's glass about 40% faster, water maps up to 24%.
- Off (0) unless you set it. When you strafe fast, nearby things in a reflection can trail by a frame.

### P1244 A new loading screen
- Loading a map shows what the game is doing, step by step, in white text: the newest step on top, the earlier ones pushed down and fading.
- A spinning white wireframe keeps you company while it loads: the lobby avatar or a surf ramp, seen from above.
- "Loading" in the bottom right corner, with its dots growing and shrinking.
- The screen keeps moving through most of a load instead of freezing between steps.

### P1243 A warning before a lobby restarts
- When a lobby has to restart for an update while people are playing, everyone on it gets a chat message ten seconds before.

### P1242 Faster Source maps with light shafts and sprites
- The check that hides light shafts and sprites behind a skybox now runs only when you have moved, not every frame. surf_eternity's start room: 190 -> 398 fps; surf_garden while running: 271 -> 352 fps. What is hidden is unchanged.

### P1240 KSF replays and boards, faster
- KSF replays now download four times as fast, so the roughly 46,000 still waiting should arrive in about a week instead of a month.
- Every KSF stage, bonus and style board is fetched once before any board is paged deeper, so boards nobody had fetched yet appear within a few days. Maps players are looking at still go first.

### P1238 Fewer snap-backs, better prediction-error reports
- Teleports on maps that put a second teleport at the arrival point (surf_frey_remake and about 40 others) no longer snap you back about 185 units after you arrive.
- Letting go of a save-lock hold no longer leaves you frozen in place for a moment when a network packet is lost (players far from the server saw large snaps).
- Stepping quickly through your saves at high ping no longer predicts the wrong save.
- The prediction error box no longer appears for things that are not errors: joining a map, Go to spawn, resets the game sends without predicting, ghost or spectate, and teleports only the server can run.
- A report you send now carries the lobby's own record of the moments around it, so causes such as lost packets can be told apart from movement bugs.

### P1239 Lighter HUD
- The HUD's own script work is about an eighth lighter: the rounded movement keys are drawn as one piece each (they look exactly the same), and settings the HUD reads every frame are now read ten times a second.
- A HUD or zone setting changed from the console or a bind now shows within a tenth of a second (instantly while the HUD or zone editor is open).

### P1237 Faster skies on Source maps
- The flat sky on Source maps is drawn whole, as Source draws it, instead of being worked out piece by piece every frame: about 8-10% more frames per second where a lot of sky is reflected (surf_eternity's glass), with the same picture.
- New setting `r_skyroom_scale`: 0.5 draws a map's 3D sky at half resolution, which at `r_renderscale 2` is your screen's own resolution. It is off (1) unless you set it.
- surf_demise runs about 16% faster at those settings with a slightly softer sky; maps with a simple sky gain nothing.

### P1236 Kerned, fuller text
- Letters in the menus, the HUD and chat now sit as their font intends: pairs like AV, To, Ty and P. close up (kerning). Number readouts do not move, because neither font kerns digits.
- Text edges are a little fuller, so light text on dark reads crisper. `r_font_kerning 0` and `r_font_gamma 1` (then `vid_reload`) bring back the old look.
- Carets and selections in chat and name fields sit right against the letters, and a map message's typing effect no longer jumps as letters settle.

### P1230 Ice aura glow, party crown
- The Ice aura is now a soft glow around the player instead of stacked shells that looked like panels, and it is cheaper with many wearers. It never shows through walls.
- The party crown is one piece with a printed band and points, so no half of it draws over the other.

### P1235 Source maps: huge models out of sight, the visualizer sky
- Very large models the map hides from where you stand no longer draw through the sky (surf_remeanian's window frames).
- With the visualizer sky on, scrolling and animated textures no longer flicker as you move (surf_dragonfall's lava panels).

### P1233 Faster water on Source maps
- Water with live reflections (hl2_water 2) draws faster with the same picture: about 22-49% more frames per second at your surf_garden and surf_boreas saves.

### P1232 Records from KSF and Momentum
- KSF times and demos are collected again: one bad entry in a player's KSF profile had stopped all KSF collection since 30 October.
- The leaderboards of 349 Momentum maps that had never been fetched are now collected.
- Momentum demos set aside as made on a different version of the map are added once the server holds that version (about 1,400 qualify now).

### P1231 Faster combined leaderboards
- The combined leaderboard opens faster on big maps.

### P1218 Source maps: sky leaks, distance fades and map decals
- Light shafts and sprites behind a skybox wall no longer show through the sky (surf_eternity).
- Panes that fade with distance (surf_sidelines' doorway) fade at the same distance as in CS:S when the game renders above screen resolution.
- Map-painted text and decals sit just off their wall instead of on it, so they can no longer flicker against it.
- Animated screens on models play (surf_eternity's screens behind its glass panels), and models that fade out with distance fade instead of popping (surf_remeanian's end).

### P1217 Mirror floors and water on Source maps
- Mirror surfaces (CS:S reflective glass) now reflect the scene instead of drawing flat white, which fixes surf_eternity's pink rivers and pools.

### P1215 Zone editor shows where reset puts you
- The zone editor draws each start and stage spawn, and the map's own teleport destinations, with their facing.
- A start or stage without a set spawn now resets you onto the map's own teleport destination inside it, facing the way the map does.

### P1229 Faster run submits
- A new time reaches the leaderboard sooner: the server no longer reads every board row before storing a first finish or a new stage time.

### P1228 Your progress loads with the game
- The maps you have finished load when the game starts, so the Maps screen shows Complete! on every one of them as soon as it opens.
- Until they arrive, the Maps filters say "loading your progress...".

### P1227 Load lead-in
- A quick tap of the load key now holds you at the save until the server has placed you there (and at least 100 ms), so the view no longer snaps forward.
- hud_edit has a new Save & load pane to set the lead-in, from none to one second, or typed in milliseconds.

### P1226 Leaderboards refresh themselves
- When anyone on your lobby sets a new time, open leaderboards fetch it again on their own.
- Pressing TAB fetches a board again if it is more than 15 seconds old, and the board says "your run: submitting..." until your own finish is in.

### P1225 Colour and items when you join
- Joining a lobby now loads your items and your colour within about a second, instead of after several.
- The main menu's Stats page asks for your inventory again after you join or leave a server.

### P1224 Text selection
- A selection made by dragging in a text box, such as the map search, stays selected when you let go outside the box.

### P1223 Zone editor teleport
- Double-clicking a zone in the zone editor teleports you to it even before you save. An unsaved zone puts you in its middle, on its floor.

### P1222 Maps without lighting run much faster
- Maps compiled without lighting (surf_leet_xl_beta7z, surf_legends_css, surf_rebel_resistance, surf_ev2 and about 25 more) no longer redraw their lighting every frame: on our test PC surf_leet_xl_beta7z went from about 200 to over 750 fps.

### P1221 Tidier menus and HUD
- Key letters sit centred on their keys in the key hints, the save menu, the Steam link box and the report box.
- The prediction-error report box, the name screen and the keys display use the same rounded style as the rest of the interface.
- Inventory: the hint under the items is larger, and the ON / OWNED tags are clearer.

### P1220 In-game chat
- The chat box no longer puts "to everyone" in front of what you type or shows the Enter/Esc hint. A small tag at its top right says who will get the line.

### P1219 Console crash on a map change
- Fixed a crash when the console was open with a command half typed while the map changed or reloaded.

### P1214 Main menu chat
- Messages in the main menu chat sit close together, each as tall as its text.
- The notes about saving and encryption under the chat are gone.

### P1169 Larger Maps filter text
- Maps: larger, sharper native-pixel filter text, with roomier controls that wrap on smaller windows.

### P1234 Your records when you link Steam
- Signing in with Steam now fetches your KSF and Momentum personal bests, KSF stage and bonus times included, and accounts that play are refreshed regularly, so your records stay up to date.
- Momentum leaderboards nobody is playing are refreshed in rotation, about once a week.
- KSF collection recovers sooner after a timeout, and one failing job no longer holds up the others.

## 0.1.37 2026-11-02

### P1213 Fog on Source maps looks like Source's
- Fog now thickens toward the edges of the screen as it does in CS:S and Momentum, not only straight ahead. On surf_shape the horizon above the dunes is orange haze, as in CS:S, instead of a white band.
- Glowing signs, sky blends, rain and other unlit surfaces fade into the fog like the walls around them, including on maps where they were not fogged at all before.

### P1212 The launcher and game say World of Surf in Windows
- WOS-Launcher.exe and the game now name World of Surf as their publisher and product in Windows (file Properties, SmartScreen, antivirus). They used to name the FTE engine, or nothing.

### P1211 Gravity launchers and delayed speed stops no longer snap
- Maps that change your gravity (bhop_decimus's launch pads and about 200 others) are predicted by your game, so the view no longer jumps when gravity flips or comes back (up to 8 units before). Needs this update's game.
- A map script that stops you a moment after a teleport (surf_oneiric's hub) is predicted too, on every game version.
- The server applies a map's gravity change on your next move, as Momentum does.

### P1210 KSF replays show crouching
- KSF replays now show when the player is crouched, including a crouch the ramp keeps after the key is let go, worked out from how the player moves since KSF does not record it.

### P1209 The launcher is now WOS-Launcher
- The World of Surf launcher is now WOS-Launcher.exe (WOS-Launcher on Linux). Download it again from the site to get it; the launcher you have keeps working.
- The in-game update restart uses WOS-Launcher when it is next to the game, and your old launcher otherwise.

### P1208 The launcher shows your version and the new one
- The launcher says which version you have installed, which version an update brings (for example 0.1.36 -> 0.1.37), and when you are already up to date.

### P1207 No prediction-error box in a game you host
- A game running on your own PC (single player) no longer offers prediction-error reports. Nothing is predicted there, so a teleport or `!r` was being reported as an error.
- When `!r` or another reset cannot be predicted, the report now says why, and it names the game files you were running.

### P1206 Chat: fairer saved history, read on every install
- The saved lobby chat keeps everyone's lines: a few spam accounts can only push out each other's, and a quiet friend's message always shows in your chat.
- A message you have read is read on your account, so a friend's Message count clears on every install, and one you saw in a game counts as read.
- Clicking a name in the menu's lists no longer opens the wrong player when the list updates during the click.

### P1205 Map scripts that set your speed at teleports work
- About 40 maps (surf_centipedes, surf_affliction, surf_skipalot, surf_spaceracer and others) set your speed when a teleport or trigger fires. Those scripts now run, as on Momentum, and your game predicts them, so there is no snap.
- bhop_decimus: its jump triggers that change gravity now work, as on Momentum.

### P1204 surf_sirena's barriers stay open after a save load
- A barrier you opened on surf_sirena stays open when you load a save, rewind or resume from after its trigger. A save from before the trigger still finds it shut.

### P1203 Zone editor: drag corners, edges and faces
- Zone editor: select a zone and press Edit shape, then aim at a corner, edge or face to light it up and hold Mouse1 to drag it. Right-click cancels, Esc returns to the panel.
- Dragged corners snap like placing does: to the grid (the wheel changes it), to the map's corners and edges, and to other zones. Side faces push and pull, top and bottom set the height.

### P1202 3D skies show their moving scenery
- Things placed in a map's 3D sky (props, trains, spinning parts) now show behind the map, as Momentum shows them. surf_shape's sand dunes, surf_centipedes' bird flocks, surf_colony's skyline and surf_destruction's cyclones were missing before.
- Sky props that have an animation now play it: surf_shape's dunes move past.

### P1201 surf_view and ent_view: outlines and see-through planes
- surf_view now outlines every face it shows, so you can tell where one ramp ends and the one behind it starts. ent_view's trigger volumes get the same outlines.
- New setting surf_view_style: 0 dotted (the old look), 1 dotted with outlines (default), 2 see-through planes, 3 see-through planes with outlines. surf_view_fill sets how strong the fill is.

## 0.1.36 2026-11-02

### P1200 Chat is saved, and friends can get your message later
- Main-menu chat and messages to friends are now kept for 30 days, so a friend who was offline sees your message the next time they play.
- You can message a friend who is offline. A friend with new messages shows a count on their Message button and at the top of the chat.

### P1199 Map leaderboards in the menu work like the in-game one
- The map leaderboard opened from the main menu now has All games plus each game, every stage, bonus and bonus stage in a list down the side, and a delta column.
- It loads more times as you scroll; the earlier, top and refresh buttons are gone.

### P1198 Clicking a player opens their Stats page
- Clicking a player's name or picture in the main menu (friends, leaderboards, story ranking, lobby chat) opens the full Stats page for them; Back returns to where you were.
- Friends have a Message button, and the Stats page has an Inventory button that shows a player's items.

### P1197 Zone editor snaps to the map's corners
- Zone editor: Edge snap now snaps to the corners and edges of the map surface under your crosshair, not only to other zones, and it starts switched on.
- A square marks the snapped point, the surface being read is outlined, and the placing hint shows what your next click takes, with its coordinates.

## 0.1.35 2026-11-02

### P1196 No snap when surf_network2008's spawn sends you on
- Teleports that the map switches on and off with timers (surf_network2008's spawn and jail teleports, and others like them) are now predicted, so they no longer snap you back and forth by up to 2000 units.

### P1195 Report a prediction error with one key
- When the game corrects your position by a lot (a "prediction error"), it now keeps a short record of the last few seconds and shows a box on the right. Press F6 to send it to the lobby so we can find the cause.
- Nothing is sent unless you press F6. `cl_prederr_ask 0` keeps the reports on your PC without asking; `cl_prederr_report` sets how big an error has to be (32 units).

### P1193 surf_sirena's barriers open after their trigger
- surf_sirena's invisible barriers now let you through once you have passed the trigger that opens them, as on Momentum, and stay shut for anyone who skipped it.
- An opening lasts for the run that earned it: after a reset, a save load or a resumed run, pass the trigger again.

### P1192 surf_olivia's sky is back over the hub
- On maps with a 3D sky, the whole sky is now drawn behind it, as Momentum does. surf_olivia's start area showed black (with smears) where the sky should be.

### P1191 Missing textures from a game you do not have draw as flat colours
- Walls whose material comes from a game you do not have (surf_utopia without Team Fortress 2) now draw as a flat colour, lit like the rest of the map, as Momentum does, instead of the missing-texture checker.
- A map whose sky comes from a game you do not have now shows the default sky instead of black.

### P1190 Teleports arrive with their ramps already there
- Ramps and props at a teleport's destination, and at your reset point, are now there the moment you arrive instead of appearing a moment later (about one ping online).

### P1189 Newly zoned maps reach the Maps menu within a minute
- When a zoner publishes a map's zones, the Maps menu now shows that map as zoned at its next refresh, within about a minute, instead of up to six minutes later.

### P1188 surf_skyhaven's glass is no longer a missing texture
- surf_skyhaven's glass panes (and rj_tattarrattat's grates) use Momentum's own fallback materials. The game now finds them in your Momentum install instead of drawing the purple checker.

### P1187 One chat for every lobby and the main menu
- With a linked Steam account, what you type in a lobby's chat now reaches every lobby and the main menu chat, tagged with your lobby number. Press TAB (or the team chat key) to talk to this lobby only.
- Lines from other lobbies show their number, like [#4], and lines from the main menu show [menu]. Commands starting with ! stay in your lobby.

### P1186 Enter sends menu chat messages
- In the main menu's chat, Enter (or keypad Enter) now sends your message on the Maps, Story and Stats screens too, not only on the front page.

### P1185 Boosters no longer put your next run in practice
- On maps whose boosters switch themselves off and back on (surf_mesa and many others), riding one, then resetting or loading a save and riding it again, no longer marks the new run as practice.

### P1184 Zone editor: type a zone's exact size
- The zone editor shows the selected zone's size and its six edges (x min/max, y min/max, bottom, top). Click one to type an exact number, or roll the wheel over it to move that edge a grid step.
- `zone_edit face <xmin|xmax|ymin|ymax|bottom|top> <value>` does the same from the console.

### P1183 Two wrong console messages
- Loading a save on a map where you have none says "nothing saved on this map" once instead of twice.
- Shift + mouse wheel noclip speed now works on lobbies; it used to refuse with "first local seat only".

### P1182 The sun hides behind props
- A map's sun glow (env_sun) no longer shines through pillars, statues and other props in front of it (surf_pantheon's columns, for one). Glass still lets it through.

### P1181 Stage resets face the right way
- On maps whose zones were made in the zone editor, !r and !s now face you where the map's own stage teleport faces, instead of wherever the zoner happened to be looking (13 maps, e.g. surf_for_shareholder_value, surf_sirena, surf_midnight).

### P1180 Zone publishing is instant, with a history
- Publish has one button now, and it takes effect at once: the lobbies on that map restart with the new zones straight away (runs in progress there end). A bad zone no longer waits for people to finish.
- The zone editor's new History page lists every published version of the map, who published it and when; click one to load it, then Save and Publish to bring it back.
- The site's Zoning page shows who zoned each map, and a map drops off the list as soon as it is published.

### P1178 Maps list: snug rows, map authors, sharper pictures
- Each map in the Maps list now takes the height of its picture plus a little padding, so more maps fit on screen.
- The map's author is shown after its name in the Maps list, and under the map name in the in-game Map info.
- Map pictures in the list are sharper: they are now stored at the size they are drawn.

### P1177 Your hud_player colours are kept
- The colours, belt, trail and glow you pick in hud_player now stay picked after you restart the game, instead of going back to a random colour.

### P1176 Site: a cleaner front page and a zoning list
- The front page is down to the logo, a rainbow BETA and the downloads; hover BETA for the build details.
- New Zoning page on the site: every KSF map that still needs zones, with its picture, tier, stages, bonuses, plays and mapper. Maps drop off a few minutes after a zoner publishes them.

### P1175 Zone publishing works again
- Zone admins can publish from the zone editor again. Since 1 Nov every upload had answered "Zone uploads unavailable".

## 0.1.34 2026-11-01

### P1174 KSF map pictures and zones
- 17 KSF maps that showed no picture in the map list now have one, among them surf_corrosion, surf_froots2, surf_null and surf_kraken.
- Nine KSF maps can now be timed, with zones from their Momentum versions that start and stop where KSF's timer does: surf_benevolent_refix, surf_beverages_remix, surf_neoteric_retexture, surf_nsz_fix and surf_pyzire_retexture.
- Also surf_devil_css, surf_lore_css and surf_wasteland2_css (restarts fitted to these builds), and surf_fast_css for its main track; its bonuses still need zones.

### P1173 Duck held through a save load
- Holding duck while you load a standing save now crouches you straight away, the same as pressing duck right after the load. Before, you stayed standing until you let go and pressed duck again.

### P1172 Recoverable zone updates
- Zone updates that cannot confirm completion keep their recovery state instead of being reported as safely reverted.

### P1171 Profile playtime and course attempts
- With online play on and Steam linked, official-lobby play records your connected time, map time and main/bonus course starts on your public profile.
- Counters retry without double counting; offline/unlinked play is not uploaded and old unrecorded hours are not invented.

### P1170 Clean lobby disconnects
- Switching or rejoining lobbies and closing the game normally now cleans up the old connection instead of leaving a ghost player until timeout. Weapon Drop still works without disconnecting you.

### P1168 Public inventory and map statistics
- Other players' profile inventories show their owned items, including items they are not wearing. Public inventories are read-only and keep each item's saved colour.
- Profiles show tracked playtime when available. Missing tracking is labelled instead of inventing historical hours.
- The main-menu map leaderboard has main/bonus course buttons, optional map playtime and attempt counts, and clickable player pictures that open a profile.
- Use !time or !time followed by a player name to query tracked total/map hours and main/bonus attempts when the server has that data.
- After Jump to me, scroll upward to fetch earlier ranks instead of getting stuck at the sought page's first row.

### P1164 Paper party crowns
- The party hat is now a cylindrical paper crown with upward-pointing triangular tips instead of a cone. Your existing hat colour and equipped state stay the same, and its inventory icon matches the new shape.

### P1163 Softer ice aura
- The inventory's ice aura now fades outward from your player instead of drawing a hard blue stroke. Equipping the aura and paper hat still works independently.

### P1160 Profile inventory and cosmetics
- Your player profile now has an attached 4x4 inventory. Click an owned item to equip or remove it; selected cosmetics are visible to other players.
- Linked Steam accounts receive a light-blue ice aura and a paper party hat with a persistent, randomly assigned colour.
- Player profiles show colour-coded Tester, Zoner and Developer badges. Badges are cosmetic, not map-editing or administration permissions.
- The Maps menu now uses one Surf/Bhop switch instead of the full gamemode filter strip.

### P1158 Gravity carry status through fatigued jumps
- Carried gravity effects keep their run status through more supported fatigued jumps. Jump height, movement and normal map-authored effects are unchanged.

### P1156 Smoother ducking under roofs in slow practice
- Keep the camera's movement and eye height together while ducking, unducking or clearing a low roof at slow practice speeds. Normal movement and run status are unchanged.

### P1152 Gravity carry status through recovered standing jumps
- Carried gravity effects keep their run status through ordinary standing jumps with fully recovered stamina. Jump height, movement and normal map-authored effects are unchanged.

### P1151 Return from slow practice without reconnecting
- At an eligible start, stand still and restore host_timescale to 1 to arm a fresh clean attempt at the same position. Wait for the server's confirmation before moving.
- If the clean restart cannot be confirmed, normal speed returns but the attempt stays practice. Earlier practice attempts are not turned into ranked runs.

### P1147 Smoother practice speed changes and short resets
- Keep the camera continuous when switching practice speeds or returning to normal speed, and stop blending across short zone resets even when the destination has no angle.
- Movement and the connection's earlier practice status are unchanged.

### P1145 Gravity carry status through normalized crouch jumps
- Carried gravity effects keep their run status through more normalized crouch and duck-transition jumps. Jump height, movement and normal map-authored effects are unchanged.

### P1144 Keep the slow-practice camera fix in newer builds
- Integrate the smoother slow-motion camera with the newer game changes, without changing movement or clearing a connection's earlier practice status.
- Practice classification now covers another supported jump setting; movement is unchanged.
- TAS: Share saved legal-start projects and browse shared revisions and contribution ranges for the current map.
- TAS: Open a shared revision as a new local TAS project without replacing existing projects or recovery files. Shared TAS inputs are never ranked human runs.

### P1141 Gravity carry status through normalized takeoff
- Carried gravity effects keep their run status through more normalized ground jumps. Jump height, movement and normal map-authored effects are unchanged.

### P1139 Gravity carry status through stock takeoff
- Carried gravity effects keep their run status through more ordinary ground jumps. Jump height, movement and normal map-authored effects are unchanged.

### P1138 Smoother slow-practice camera
- Slow-practice camera motion blends completed movement ticks instead of freezing between repeated poses. Normal-speed movement is unchanged.
- host_timescale help now distinguishes restored normal speed from the connection's existing practice status; resetting the attempt does not clear earlier slow-practice use.

### P1136 Airborne gravity carry status with vertical boosts
- Carried gravity effects keep their run status during more airborne vertical boosts. Movement, boost amounts and normal map-authored effects are unchanged.

### P1135 Airborne gravity carry status with horizontal boosts
- Carried gravity effects keep their run status during more airborne horizontal boosts. Movement, boost amounts and normal map-authored effects are unchanged.

### P1134 TAS verification groundwork
- Operator checks can replay legal-start TAS projects in a fresh native server. Ordinary run rankings are unchanged; TAS submission and board integration are still in development.

### P1133 Airborne carry status with jump input
- Run status follows carried gravity effects during more airborne commands. Holding jump in the air no longer suppresses this status; movement and real jumps are unchanged.

## 0.1.33 2026-10-30

### P1131 Earlier airborne gravity carry status
- Run status follows more carried gravity effects during airborne movement. Normal gravity, map-authored behavior and movement are unchanged.

### P1130 Stats and WOS completion
- Full stats refreshes its records when reopened after a home Surf / Bhop / All change. Switches start in the right position and fit narrow home panels.
- Show all stays selected during the same session, but starts off next launch.
- Complete! and completed-first sorting count only your clean main finishes in World of Surf, on that map build. Momentum and KSF times stay visible without marking it complete here.

### P1129 Airborne gravity carry status
- Carried gravity effects keep the right run status when they affect airborne movement. Gravity amounts, retry speed and normal map-authored effects are unchanged.

### P1128 Neutral map speed inputs
- Neutral map speed inputs no longer make a clean run unranked. Real speed effects keep their existing run status and movement.

### P1127 Unchanged map effects keep their status
- Repeated map inputs that leave gravity or a pending boost unchanged no longer make a clean run unranked. Gravity and boost amounts are unchanged.

### P1126 Momentum pad carry status
- Reversal and catapult pads keep the right run status when enabled by an earlier attempt. Their speed, aim and timing are unchanged.

### P1125 Gravity carry status
- Gravity zones keep the right run status through a delayed return to normal gravity. Gravity values and movement are unchanged.

### P1124 Teleport carry status
- Map teleports keep the right run status when enabled by an earlier attempt. Their destinations and movement are unchanged.

### P1123 Speed-pad and conveyor carry
- Speed pads, conveyors and the Monolith booster keep the right run status when an earlier attempt enabled them. Their movement and normal current-run behavior are unchanged.

### P1122 Stats by kind of map
- The stats on the main menu have a Surf / Bhop / All switch; every figure and tier row follows it, and Full stats opens on the same choice.
- On the full stats page the All / Surf / Bhop buttons are one Surf / Bhop / All switch.
- The Unrated row on the main menu counts your finished unrated maps (it showed -- / --).
- The Maps screen's "show all" starts off every time you launch.

### P1121 Speed-effect carry
- Player-origin speed effects carried between attempts keep the right run status. Normal map-authored speeds and movement are unchanged.

### P1120 Boost activation carry
- Using a boost enabled by an earlier attempt marks the new run unranked. Normal map-start and current-run boosts keep their behavior and speed.

### P1118 Reliable save loading
- A refused save load leaves your current position and speed alone. Valid loads still keep their saved speed.

### P1116 Finishing a run no longer stutters
- A lobby's input-journal checks now happen as you play, with sending in the background. Finishing no longer holds up those frames (20 ms and 17 ms measured with a 3 MB journal, more on long runs).
- Connecting to a lobby no longer pauses a frame to prepare its input-journal check.
- The map tables the menu fetches from the Pi at startup load over several frames instead of one (68 ms measured).

### P1110 TAS projects from the start zone
- `tas project save` in a `tas start` session saves a project that begins standing at the start zone, before the timer: everything from the first step is in it.
- `tas project load` of one puts you at that start zone and plays it back exactly, through the timer's start. Saving again after a load, or after more steps, makes the next revision of the same project; a new `tas start` begins a new one.
- Named checkpoints are not available on these projects yet.

### P1114 Map downloads no longer stutter the game
- Downloading a map runs in the background: before, looking up and connecting to the map host could hold up a frame (one measured download held one for 62 ms).

### P1113 KSF maps have their tier on profiles
- Profile tier lists use KSF's tier when Momentum has none, so maps like surf_anubis (tier 8) are listed under their tier instead of Unrated. Completion figures change to match.

### P1112 Stray maps are out of the map list
- 140 maps on no Momentum or KSF list (old beta copies that slipped into the library) no longer show in the map list, lobbies or completion.

### P1111 Maps screen filters
- Clicking "all" again clears every mode, so you can pick one alone.
- With "show all" off, maps without zones or a picture are hidden (a search still finds them).
- The filter group names are easier to read.
- The Library filter goes by catalogue: Momentum shows Momentum Mod's maps and cs:s shows KSF's, whichever folder a file is in.

### P1109 Maps without zones say why
- A map without timer zones now says "no zones", or "no zones: KSF map" for KSF's Counter-Strike: Source maps, whose zones are not public.
- surf_blastpit, surf_shape and surf_simple_v3 have zones and now show it.

### P1108 Profile pictures no longer stutter the game
- Pictures load about twenty times faster and one at a time, so lists full of them no longer hitch.

### P1107 Leaderboards opened at your time scroll up
- A leaderboard opened at one of your times now loads the ranks above it as you scroll up.

### P1106 Stats: map lists, and Surf / Bhop on every figure
- Click "maps" for every map you have a time on, or "maps finished" for the maps you have finished, with a switch to the ones you have not (easiest tier first).
- The All / Surf / Bhop filter now changes times, first places, top tens and maps, and the records list, as the World of Surf switch does.

### P1100 TAS: start from the start zone
- `tas start <zone>` puts you standing at a start or stage zone's own start point (where `!r` puts you) and pauses TAS. `cmd zone_dests` lists the zones and their numbers.
- TAS steps and `tas back` work in the start box, even back across the start, by replaying your inputs from the start point.
- If something in the start box moved since (a door or another player), TAS says DIVERGED and ends the session instead of putting you somewhere new.
- A run you start under TAS no longer gets the random start nudge: TAS lines are planned to the unit. TAS runs still never count on the normal boards.

### P1105 Completed maps stand out
- A map you have finished now fills its whole card with green from the right, with a large Complete! scrolling across it behind the Play button.

### P1104 Stats: every tier, and World of Surf or Everything
- The Stats page shows every tier again (it only drew Tier 1); click one for its maps.
- World of Surf and Everything is now a switch, on the home page and the Stats page, and the times, first places, top tens and maps follow it.
- Click times, first places or top tens on the Stats page for that list of your records.

### P1103 Clearer native run-check explanations
- The native run-check console distinguishes unsupported recordings from incomplete ones. Eligible runs and board decisions are unchanged.

### P1102 Map lists come only from the game's own files
- The map tiers, map list and the list of maps that use other games' content are read only from the game's own folder, never from something a server sent.

### P1101 Online consent stays yours
- A server can no longer change whether you have agreed to play online.

### P1099 New maps between updates
- The map list fetches the latest tiers and the list of maps that use other games' content once a session, so maps added since the last update show their tier and load with their textures.
- A map whose picture is not in this update's thumbnails shows it from the server instead of a blank tile.

### P1098 Map tiers and pictures stay current
- The tiers, thumbnails and extra game content each release ships for its maps are refreshed from Momentum every six hours instead of by hand, so new maps arrive with their tier and picture.

### P1097 TAS: search for the soonest next stage
- Add `time` to `tas optimize` (with or without `board` and `flick`) to search for the turn that reaches the next stage soonest instead of the one with the most exit speed.
- If no try reaches the next stage within the ticks given, the fastest try wins. Checkpoints are not counted.
- The console shows each try's result: the tick it reached the next stage, or that it did not.
- A try that reaches the end zone finishes the run there and ends the search; save a project first if the end is in reach.

### P1096 Prop lighting on maps with out-of-date bakes
- Props whose baked lighting was made for a different model (the map changed after it was lit) now light like unbaked props, as Source does. surf_pantheon's columns are even marble again instead of striped brown, grey and black.

### P1094 Downloading a map during a local game
- Pressing Download while you are playing a map yourself no longer fails: the map downloads as soon as you leave that game, and the row says "after this game".

### P1092 TAS: best boarding angle and launch flick
- `tas optimize <ticks> <left|right> board` also finds the best heading to start the turn from (up to 30 degrees either way), for the angle you board a ramp at.
- `flick [ticks]` adds a faster turn over the last ticks (4 unless you give 1..32), for the launch off the end of a ramp. Use both with `board flick`.
- Each search starts with the plain best turn, so its result is never slower than that; the console says which angle and flick it chose.

### P1090 TAS: sign the inputs you supplied
- Each saved TAS project revision now records which ticks it changed from the revision it came from. A first save covers all of its ticks; a save that changes nothing records none.
- Sign in the TAS panel signs the current revision with your key, saying you supplied those ticks. It signs only on a real click, in a game you host, for a revision you saved; the panel shows the revision, its parent and the ticks first.
- Every revision you save or load is kept under its fingerprint, so a later save never loses an earlier one or its signature.
- Servers you visit can no longer read, list or change your TAS projects.

### P1089 TAS projects get a fingerprint
- Every saved TAS project revision now records a fingerprint of its inputs, and names the revision it came from by that fingerprint. `tas project hash <name>` shows it. This is the groundwork for sharing projects with credit.
- Project files must be exactly as the game wrote them: a hand-edited file is refused, and loading one that was changed after saving warns you.
- A save that could not be read back no longer replaces your last revision.

### P1088 TAS: find the best turn for exit speed
- Best turn left/right in the TAS panel, or `tas optimize <ticks> <left|right>`, tries turn rates from your current view while strafing that way and keeps the one with the most speed at the end.
- TAS plays the winning turn and stays paused there.
- Every try is the real movement on the real map, and the console lists each rate and speed. The search covers one constant turn, not every possible line.

### P1087 TAS: compare against the line you just changed
- When TAS steps back, or the timeline recalculates or undoes, the part of your line it replaced stays on screen as a pink line. A pink ghost runs it on your clock.
- The TAS panel shows how far ahead or behind you are at the same place on that line, and your speed difference there.
- Stepping back in TAS no longer erases your whole trail; it keeps the line up to the tick you went back to.

### P1086 Servers can no longer run commands in your game
- Servers you join can no longer use several old engine paths to run local console commands or change files your game loads at startup.
- Test input, config files, demo names, saved games and a few settings now ignore those server requests. Normal play is unchanged.

### P1085 Bhop blocks time your stay in ticks
- A bhop block now sends you back after a fixed number of ticks on it (7 at 66 tick, 10 at 100 tick) instead of after a tenth of a second of server time, which could vary by a tick with the network.
- Reloading a TAS project on a bhop map now reproduces it exactly. Pausing TAS while standing on a block no longer sends you back on your next step.

### P1084 Stats page in the main menu
- Click Your stats on the Lobbies page to open the same Stats page as the in-game player panel: your figures, tier bars, best runs and player search.
- Stats now show World of Surf by default (the switch was labelled WOS), on the Lobbies page and in the player panel.
- Lobby cards draw their text at the font's own sizes, so the player count is sharp.

### P1083 Ranked runs use the standard move settings
- Move inputs are capped at the standard 450: a raised cl_forwardspeed or cl_sidespeed, or a gamepad stick on top of a held key, no longer goes past it. A run whose moves still exceed it is not ranked, and the finish says why.
- cl_netfps now stays matched to the map's tick for the whole map, not only when it loads.

### P1082 Save TAS projects and reopen them later
- The TAS timeline can save your line as a project and reload it after leaving the map or restarting: it replays every input from a TAS save and says whether it reproduced exactly.
- Name checkpoints, load up to one, fork a project under a new name and compare two projects tick by tick. Local games only for now.
- A TAS run's last stage on the results banner now always reads TAS, never segmented or a clean time.

### P1081 Publish zones from our lobbies, and reload now
- Zone admins can publish their saved zones while on one of our lobbies, not only from a game they host. zone_edit publish opens the same confirmation; a click on its button still sends.
- A new Reload now button warns the players on that map, then reloads its lobbies with the new zones once their runs are verified, usually within 10 minutes. Publish alone still waits until the map is quiet.

### P1080 Sort maps by completion
- The Maps list has a Sort row: tier order, incomplete first or completed first, using your clean main finishes (WOS, Momentum Mod or KSF). Tier order is kept within each group. Without a linked account online it says so and keeps tier order.

### P1079 Keep inherited map effects unranked across run styles
- Inherited effects that make a run unranked now stay practice in segmented and shadow styles too. Normal current-attempt segmented play and map effects keep working.

### P1078 Tiers for newer maps
- surf_midnight and six other maps added since 24 Oct now show their MOM and KSF tiers in game, not just in the map list. Four Momentum maps that left Beta now show their ranked tier instead of a suggestion.

### P1077 Edit retained TAS ticks in a timeline
- The TAS workshop has a tick-table tab: select a retained tick or range, change movement, aim or a held button, then recalculate its suffix. Refresh after completion to inspect the result.
- Undo and redo keep up to eight local input edits at the paused head. New execution or expired exact history can detach revisions; this is not a saved project or a rewind of shared world time.

### P1076 Preserve attempt ownership through recurring timer callbacks
- Recurring timers retain attempt ownership without stopping map effects. Affected clean runs become practice; normal current/world timers and existing segmented/shadow tier rules are unchanged.

### P1075 Complete the server update before finish re-arming
- Finish and reset re-arming now waits for the current server update to complete; normal map effects keep working.

### P1074 Choose upcoming TAS inputs in a workshop
- tas menu opens a next-input window with manual aim, movement, jump/duck/walk and single or multi-tick advance. Auto left/right chooses a fresh observed-air strafe yaw each tick; this is not route search.
- Paused physical mouse look is locked by default. Toggle Mouse free to aim deliberately, then Use view; authored steps and rewind still update the camera. Shared world time keeps running and attempts remain TAS practice.
- Button completion and return effects from an earlier attempt now make the affected attempt practice without interrupting play. Current-attempt and world-origin button effects keep working.
- Receiving a queued effect from an earlier attempt marks the affected attempt as practice without stopping play. Current-attempt and world-origin effects keep working.
- Lobby cards group larger lobby titles, map names and player counts together, with a compact layout for small windows.
- Lobby photos can load at higher resolution as soon as the directory arrives, without waiting for the map catalogue. Offline and unavailable photos keep the local thumbnail fallback.
- Corrupted recording generation or rewind indices now refuse safely rather than rejoining the wrong recording branch. Valid warm rewinds and confirmed cold copies keep working.
- Menus keep their rounded glass in hosted and online games, with a clearer full border and less see-through panels.
- Fixed panel-sized square backdrops and uneven darkening when switching menu tabs over a loaded map.
- Loading a save with malformed recording confirmation now stops safely instead of treating it as an old save. Valid older saves and matching in-memory rewinds keep working.
- TAS replay and tick rewind preserve camera pitch; replay also follows the mover's view through rotated portals.
- TAS refuses unsupported REC14 streamed edits and tick rewind without cancelling or cutting the active recording.
### P1065 Edit TAS tick inputs and recalculate the affected line
- Paused TAS can list captured tick inputs and edit movement, aim, jump, duck or walk for a selected range. Replay recalculates the affected tail and stays paused; unavailable exact history refuses.
- Replays use stored inputs rather than live movement. Play/off cancels safely, shared world time still runs, and the attempt keeps its TAS label. This is a bounded console editor, not a saved-project or timeline GUI.

## 0.1.32 2026-10-27

### P1064 Windows-output visuals work while game audio is muted
- The menu's sound-reactive backdrop can hear desktop playback even when the game is muted in Windows. Your game volume, mute and visualization opt-in stay unchanged.

### P1062 Glass scenes, visible filters and larger map cards
- Menu windows now use tinted glass over the MilkDrop backdrop, with section-specific scenes and crisp text. Milk-off and in-game menus keep their readable fallback.
- Map filters stay visible without a collapse button. Larger cards add a green completion fade and separate your WOS/overall times from WOS/overall world records (main track, clean style); unavailable records stay unknown.
- Map cards request visible records in one small cached batch. Play/Download actions are larger, Quit calls its input guard correctly, and Music is no longer offered in Settings.

### P1061 Rewind TAS one movement tick at a time
- While paused, tas back restores the previous retained movement tick; tas back N goes back N ticks and stays paused. Repeating the same forward input follows the restored movement state.
- The paused TAS rewind cursor now moves in individual ticks, not line samples. Unavailable checkpoints refuse instead of choosing a nearby point; shared world time is not rewound.

### P1060 Lobby history survives downtime
- Lobbies keep their rotation history across long heartbeat gaps; inactive lobbies still disappear from the live list.

### P1059 Shared browser panels and simple navigation
- Friends and lobby chat stay in place while Lobbies, Maps, Story and Event swap the main panel. Switching pages keeps your unsent chat text.
- Navigation returns to bold white text without a backdrop. The compact update note stays at the screen's top-left.
- Maps fills the remaining panel, with large thumbnails and larger native-size names. The old filter, thumbnail-size and Friends switches are removed.
- The Music menu and automatic menu-track playback are removed; Windows-output visualization and its existing local source preference remain.

### P1058 Crisp Home text and a floating header
- Home text uses the font's native baked sizes, with separated stat-card label/value rows.
- The rounded navigation bar floats above the main panels with a clear gap and matching width.
- Development menus keep signed release checks but no longer replace themselves automatically on startup. F2 offers an explicit switch to the published release; release builds retain automatic installation.

### P1057 More room for lobbies and Friends
- Lobbies get most of Home, with substantially larger map thumbnails; stats stay visible in a compact panel below.
- Friends gets more vertical space than chat. Compact chat keeps its message field and status rows separate.

### P1056 Home fits your lobbies and stats
- All lobbies fit in a responsive grid without scrolling. Every tier, summary card and Story/Event progress card stays visible below it.
- The Home layout adapts down to 800x600, with compact lobby cards and tier bars. Version/update information lives in the tab strip instead of overlapping Friends.
- Completion now loads values for every tier; unavailable values stay clearly marked, and an ordinary refresh no longer blanks previously loaded stats.

### P1055 Pause TAS practice and advance one tick at a time
- tas pause freezes your movement; tas step advances one movement tick, or tas step N queues up to 128. tas play resumes your chosen practice speed and tas off returns to normal speed without clearing TAS history.
- Stepping is server-authoritative on the normal Source movement clock. Other players and the shared world keep running; timeline editing, optimization and public TAS boards are still to come.

### P1054 Your home, your records and your completion
- Home puts lobbies above your WOS stats and progress, with friends and public lobby or friend-only chat on the right. Tabs give Maps its own space, alongside Story, Event Mode and Settings.
- Jump to me finds your record in the selected leaderboard without changing its filters. Boards load smaller first pages and keep paging as you scroll.
- Tier completion has WOS and Everything views in-game and on the website. Everything includes Momentum and KSF; both views use the same map totals.

### P1052 Explicit TAS practice sessions
- tas on and tas speed 0.1..1 start assisted practice using the existing slow motion. tas off restores normal speed, not the run's eligibility. TAS saves retain their label; frame advance, editing and public TAS boards are still to come.
- TAS saves stay local for now: sharing and automatic mirroring wait for a format that preserves their history.

## 0.1.31 2026-10-26

### P1051 goto_start goes to the start
- goto_start (M) now takes you to the start of the map, or of the bonus you are on, from anywhere: also after a run was voided or finished, where it often only restarted the stage you were in. Reset (R) still restarts your stage.

### P1050 Fail floors send you back
- On bhop_tealbox, bhop_whitebox, bhop_greenbox, bhop_greybox and bhop_peribox, falling onto a fail floor now sends you back to your last checkpoint instead of leaving you stuck there. Each player's checkpoint is their own on a lobby.

### P1049 Rotated conveyors and see-through pieces match Momentum
- Conveyor belts and walk-through decorations that a mapper turned in the editor now sit and face the way Momentum shows them (deathrun_forest's conveyors, bhop_shust_extension's markers).

### P1048 Rotated wall pieces stay where the mapper put them
- Wall pieces the mapper turned in the editor now sit where Momentum draws them, instead of being drawn and solid somewhere else: bhop_goldsrc2's sparking panel is back on its wall.

### P1047 Much faster maps full of props
- Animated and moveable map props are now drawn by the graphics card and in batches: surf_hourglass's main view went from about 80 to about 400 frames a second here, and other prop-heavy maps gain too.

### P1046 Sparks spark as often as in Momentum
- Sparking map pieces now throw a shower of sparks up to ten times a second, as in Momentum, instead of a few sparks every three seconds.

### P1045 Water and glass with a missing ripple texture stay clear
- Water and glass whose ripple texture is not installed now draw clear instead of smearing the edge of the screen into streaks. surf_hourglass's water also loads its ripples from Team Fortress 2 when you have it installed.

### P1044 Smoke stacks look like Momentum's
- Smoke rising from map smoke stacks now uses each stack's own size, colour, speed and lifetime: bhop_orgrimmar's braziers send up grey smoke columns instead of short white dots.

### P1043 bhop_goldsrc2 crates removed for now
- bhop_goldsrc2's 39 physics crates are removed until physics is supported; without it they hung frozen in mid-air instead of falling and being pushed around.

### P1041 Invisible map props stay invisible
- Props the mapper made invisible or see-through now draw that way, and fade in when the map says so: surf_hourglass's vortex no longer sits on a white square.

### P1040 No prediction warnings from noclip speed changes
- Changing noclip speed with Shift and the mouse wheel while flying no longer prints prediction error lines in the console.

### P1039 Untextured map pieces draw in their colour
- Map pieces with no texture of their own now draw in their flat colour, as in Momentum, instead of a missing-texture checkerboard: surf_bossfight's window frame, lamp and radiator.

### P1038 Grass and other detail sprites
- Maps with grass, flowers and other small detail sprites (bhop_monster_jam, bhop_blacktop, surf_castle and 63 more) now draw them, fading out with distance as in Momentum. hl2_detail 0 turns them off.

### P1037 Maps remember what you did
- Triggers that check what you have done on the map now work as in Momentum: bhop_tealbox no longer holds you on the start pad, and bhop_2shiny2shuckle's stage-2 door stays shut until you have found the flint and iron.

### P1035 Animated signs run at their own speed
- Animated signs and sprites now play at the speed the mapper set, as in Momentum: bhop_goldsrc2's exit signs flicker at 40 frames a second instead of 10. A sprite set to speed 0 holds still.

### P1034 Exit signs, smoke and screens animate
- Sprites made of several frames (exit signs, smoke puffs, sparks, screens) now cycle through them instead of showing only the first frame.

### P1033 Fading map pieces use the mapper's distance
- Map pieces that appear as you get closer (bhop_ceaseless's lattice) now fade in at the distance the mapper set, as in Momentum, instead of all at 2000 units.

### P1030 Glowing signs stay behind walls
- Glowing signs and sprites (bhop_goldsrc2's exit signs) no longer show through the walls in front of them. Light glows and flares still shine through, as in Momentum.

### P1029 Noclip speed on the mouse wheel
- While noclipping, hold Shift and turn the mouse wheel to make noclip faster or slower, in small steps from a quarter of the normal speed to 16 times it.

### P1028 Particle switches work
- bhop_ceaseless's particle switch at the start, and any button or trigger that starts or stops a particle effect, now turns the map's particle effects off and on again. Effects that start switched off wait for their start.

### P1027 Tilted models face the right way
- Models a map tilts forward or back (bhop_ceaseless's hanging spider) now tilt the way they do in Momentum; they were tipped the other way. Only the drawing changed: you collide with them as before.

### P1026 No error for a missing optional sound
- A map sound that is not packed anywhere (bhop_ceaseless's booster sound) no longer prints download errors when you join. Files the game needs still report a failed download.

### P1025 Boost pads match Momentum and stay smooth
- Pads that launch you as you leave or jump off them (bhop_ceaseless) now fire on that tick, as in Momentum, push exactly their set amount and are predicted, so no snap back. A lag spike while standing on one no longer launches you.

### P1023 Smooth reflections on curved walls
- Curved walls built from flat faces (bhop_ceaseless's tunnel) now reflect smoothly, the way the mapper smoothed them, instead of facet by facet.

### P1022 Faster map changes on servers
- Changing maps on a server no longer re-reads every installed game's files twice: bhop_ceaseless to surf_666 took 21 s on the test PC and now takes 11.5 s, about 4.5 s of it the server's own load. scr_loadtimes 5 shows where a load's time goes.

### P1021 Save menu on servers
- On a server, going to the next or previous save right after joining now walks through your saves instead of bouncing between the two either side of the newest one, which both showed the same number.

### P1020 Screen-space water
- New water setting, hl2_water 5: water refracts and reflects from what is already on screen instead of drawing the scene twice more, about halving the frame time near water on bhop_ceaseless. Reflections show only what is on screen.

### P1019 Calmer water from far away
- Source water seen from a distance no longer breaks into speckle and thin horizontal lines; its ripple distortion stays the size it is up close, as in Momentum. hl2_waterrefractfalloff 0 restores the old look.

### P1018 Faster water
- Water in a map's distant 3D sky no longer renders its own reflection and refraction every frame; it uses the ones the main view already made, as in Source. On bhop_ceaseless this cut about a quarter of the frame time where that sky is in view.
- Water reflections and refractions are rendered no larger than 1024 pixels a side, as in Source, which saves time at high render scales (r_watertargetsize).

### P1017 Particles that circle
- Map particles that circle around their emitter now do: bhop_ceaseless's butterflies, the tunnel spiral, the gate lights and the stars all turn as in Momentum.

### P1016 Clearer ent_info
- ent_info no longer calls map particle systems and colour correction "unimplemented": it says the client draws or applies them.

### P1015 No download errors when a map loads
- Loading a Source map no longer tries to download the map itself from a garbled address ("play.proto.bar/play.proto.bar/...") and then report that the server refused it.

### P1014 Window panes fade in
- Fading window panes in Source maps now fade instead of staying solid and vanishing at the last moment, and what is behind them (particles included) shows through while they fade.

### P1013 Source underwater overlays
- Under Source water you now see that water's own underwater overlay, a moving ripple over the whole view. Water that has none in Source shows no warp, as in Momentum, and keeps its underwater fog.

### P1012 Particles: colours, spread and the missing ones
- Map particles change colour over their life as the map's author set them.
- Particles that never appeared on bhop_ceaseless (the start room's floating circles, the butterflies' dots, the tunnel's spiral) are drawn.
- Particles spread over the whole area the map gives them instead of bunching into a square or a column, and the boost strips' particles cover the strips.
- Particles start upright where the map gives them no rotation, so falling drops fall straight instead of at random angles.
- Particle rings the map limits to half a circle are drawn as half rings.
- A particle that starts part-way through its colour change no longer ends past the colour it was fading to.
- surf_boreas' end-room glow is a compact glow again instead of a bright dome.

### P1011 The timer names your style
- The timer says sideways, half-sideways or backwards while you run one of those styles, read from how you face against your travel and which keys you use. Forward says nothing. Runs are not filed by style yet.

### P1010 Main-menu chat in a game
- On a linked lobby, the main menu's public chat shows in your game's chat as [everyone], with records and bests as board lines.
- The team-chat key opens a line to everyone, and TAB in a chat line switches between your lobby and everyone.
- The menu's Lobby chat screen works in a game too (ESC); in a lobby you send from the game's chat.

### P1009 Friends in private games
- In a private game, or a lobby without Friends, the menu's Friends list loads again (ESC, then Play): the game would not vouch for you while you were in any game.
- In a private game the profile's Friends tab points you there.

### P1008 Armed
- The timer says armed when leaving the start box will start a clean run, or not armed and what to do.
- Bunnyhopping in a start box, or noclipping there with cheats then off, re-arms once you stand still on the box's floor below 290 u/s, instead of needing !r.

### P1007 Rewind energy as you saw it
- While rewinding, the energy readout is what your speedometer showed at that moment, not energy from the start of the line ("e line").

### P1006 Rewind the whole run
- On staged maps the rewind reaches back past stage starts to the start of the run; the line still shows only the current stage until you rewind.
- Rewinding more than two minutes back now works, to the nearest second, up to about half an hour back.
- The 3 second countdown after a rewind resume is back if your settings had kept the 0 an update set for a day.

### P1005 Results card leaves F1 alone
- F1 on the results card no longer takes the mouse; there is nothing to click on it.

### P1004 Resume
- While a resumed run counts in, the view is locked: the mouse no longer moves it for a frame before it snaps back.
- F2 no longer answers the resume offer and the card drops its hint; 1, 2 and !resume still work.
- If the leaderboard is still checking your game, the card says it is loading the resume and goes ahead when it can, instead of sending you to chat to retry.
- If the server refuses a resume, the card says why. The countdown no longer says VIEW LOCKED.

### P1003 Authored no-fog materials
- Materials a map marks as no-fog now stay clear on the plain GL rendering path too, including Source wireframe surfaces. An explicit no-fog value of 0 keeps ordinary fog.

### P1002 bhop_ceaseless's speed tunnel, func_lod and particles
- Momentum's AddSpeed, AddHorizontalSpeed and AddVerticalSpeed map inputs work: bhop_ceaseless's speed tunnel under the start pushes you along the way you are moving.
- A trigger whose filter shares its name with a name the map gives players no longer lets everyone through once someone carrying that name touched it first.
- func_lod brushes the map marks not solid are walk-through, as in Momentum, and all func_lod detail fades out at its authored distance.
- bhop_ceaseless's particle effects (boosters, stars, rain, smoke) are drawn.

### P1001 Ramp touchdown numbers from just before the ramp
- The run line's touchdown label on a ramp now shows your speed and energy on the tick before you touched the ramp, not after the ramp's clip took its share.

### P1000 Profiles in private games
- Player profiles now load in a private game: yours from the account this install last linked, and a friend's from the account their game reports, marked as their own claim.

### P999 Smoother launch
- The map list loads about twice as fast when the game starts and when the map catalogue updates: checking maps you do not have no longer searches every folder, and the wrong-build check finishes over the next frames.

### P998 No stutter when a stage completes
- Finishing a stage no longer copies your whole run so far to cut that stage's recording; it is cut from memory. Cleaning up old stage recordings waits a moment, and your client finds the stage in its own recording at once.

### P996 Records and bests in the main menu chat
- The main menu's public chat now shows when someone sets a world record, a personal best or a first finish on the online board, with the time and place.

### P994 No "F1 cursor" on the results card
- The card shown when you finish a map, bonus or stage no longer shows the F1 cursor hint.

### P993 Loading a save in a start zone stays clean
- Loading a save you made standing in a map, bonus or stage start zone no longer marks the run segmented: it arms a clean attempt, as walking in does. A save made while moving still keeps its tag.

### P992 Friends list in a lobby
- The Play screen's Friends list now loads in an online lobby even when the lobby cannot relay it, by asking the Friends service directly.

### P991 Play screen: one Esc, profile times, map links
- In a game, one Esc on the Play screen returns you to the game; on a small window the first Esc still hides the Friends drawer.
- A friend's profile now lists up to 12 times with clear text, where it showed one.
- A friend's map is underlined when you point at it, to show it can be clicked.

### P990 bhop_ceaseless's colours, roof, gates, rain and water
- Cubemaps saved without the old sphere map load: bhop_ceaseless's glowing cracks, gradients, chains, dragon, tree, butterflies and roof crystals have their colour back.
- Unlit signs and labels with a reflection draw it (the start room's text, logos and buttons).
- A model that pokes through a sky brush is no longer cut off by the sky (the faceted roof over the start).
- Props marked never-fade by newer compilers are drawn again (the bridge gates).
- Scrolling rain is small and moving, flowing water animates, the sword floor's ripples move, and the start room's glass floor shimmers gently instead of warping hard.

### P986 New crosshair 3
- Crosshair 3 is now a 42 pixel Counter-Strike: Source style sight, centred on the same pixel as before.

### P997 Reuse the oldest-idle lobby first
- New-map requests now reuse the least-recently-used empty lobby. Simultaneous requests reserve separate vacancies or share the same map without stealing each other's assignment.
- Occupied lobbies are never moved; no server is stopped or player data removed.

### P995 Keep the SDL3 file picker local
- SDL3 file-picker requests now require a trusted local command, matching the DBus picker restriction.

### P989 Clean up failed desktop file-picker requests
- Failed DBus file-picker requests now stop cleanly, validate replies, and release their resources instead of keeping a disconnected request alive.

### P988 Keep the DBus file picker local
- The DBus file picker now accepts only trusted local commands; remote game commands cannot open it.

### P987 Refuse download cache names that do not fit
- Download cache names that are too long are now refused cleanly instead of being used by the package manager.

### P985 Keep retry in place if its saved point cannot be confirmed
- Retry now checks its save point and movement copy before restarting. If either cannot be confirmed, it explains why and keeps the current run in place.

### P984 Momentum zones on more CS:S builds
- 31 CS:S and KSF builds that timed only a main start and end from their own triggers (surf_axiom_css among them) now use the Momentum map's zones, with its stages and bonuses.

### P983 Faster map downloads in the game
- The game reads everything that has arrived each frame instead of one piece, so a map download runs at your connection's speed (about 3x faster at 100 fps).

### P981 Smaller, faster map downloads
- Maps that are not already compressed are now sent gzipped from the map storage (40-60% smaller), and the game unpacks them; this works on every released version.
- Map downloads no longer fall back to the slow 1 MB/s copy on the lobby server when several requests arrive at once.

### P982 r_mirrorworld
- r_mirrorworld 1 mirrors the world left to right and flips mouse, keyboard and gamepad turning and strafing to match, so you play the mirrored map normally. It is the same switch as leftisright.
- Names and markers drawn over the world (ent_view, player names, run lines) now follow the mirrored view.

### P980 Momentum builds for Story and demos
- Story and Event levels always load the level's own (Momentum) build, even where you picked the CS:S build in the map list, so the medal counts.
- A Momentum demo now plays on the CS:S build of its map (the way KSF demos play on Momentum builds), with a note that the geometry may differ.

### P979 bindlist in key order, with a filter
- bindlist lists F2 before F10 (numbers in key names sort as numbers), and bindlist <text> shows only the keys or commands containing that text.

### P978 Reload account settings without overwriting them
- Reload restores your account setup without saving stale local choices over it. New edits made while loading stay local; use Save when you deliberately want to replace the account setup.

### P977 Movement settings under sv_cheats 1 take effect at once
- With sv_cheats 1, sv_accelerate, sv_airaccelerate, sv_friction and sv_stopspeed now change how you move straight away, like sv_gravity always did; before they only applied from the next map.
- sv_cheats 0 lists each movement setting it puts back, with the value it had and the value it returns to.

### P976 KSF tiers for CS:S builds and new KSF maps
- The in-game map info box and scoreboard now show the KSF tier for CS:S builds of Momentum maps, for KSF maps added since the last list, and for Momentum maps KSF rates under another name. Four maps KSF re-tiered show their new tier.

### P975 Friends in a private game
- In a private local game the friends list now loads on the menu Play screen, as it does at the main menu; the in-game Friends tab points you there.

### P974 Stage toast switch and a search you can double-click
- hud_edit: the Splits pane has a Stage toast switch for the pill that shows each stage you finish, top left.
- The map search no longer empties itself on the first click after you play a map: the old search is selected instead, so typing replaces it and a double-click selects it all.

### P973 Resume offers that work
- A paused run the game cannot resume (a practice, stage or bonus run) no longer shows the resume box; chat says it is kept and that !discard drops it.
- When a resume is refused, the reason now shows in chat and the box comes back so you can press 1 again.
- The resume box uses the same left-hand card as the save menu.

### P972 Keep earned re-arming across retry
- Retry preserves a finish or reset's pending re-arm, so coming to rest afterward can clear the old hopped-start tag just as it would without retry. A genuine hopped start still needs its normal reset.

### P971 Keep retry in place when recording preparation fails
- Retry no longer restarts the map if its recording cannot be prepared. If that failure lost the current recording, the attempt is cancelled with an explanation; ordinary retry still works without recording.

### P970 Account-linked workshop and watched-player viewmodels
- Knife workshop settings can sync with your linked Steam account on updated lobbies. Save and Reload controls cover the full cosmetic setup; a late load will not overwrite newer local edits.
- First-person spectating shows the followed player's knife, hands, sleeves, finish, weapon FOV, shooting and inspect animation without replacing your own preferences. A disabled target viewmodel stays hidden.
- Matching updated native client, game code and account service are required. Installed game content is still needed; no game assets or inventory skins are downloaded or bundled.

### P969 Keep in-memory loads when a save copy fails
- Saves check the movement copy on disk and warn if it cannot be confirmed. The current recording remains available for a matching in-memory load instead of being cancelled by that disk failure.

### P968 Check the body before re-arming a hopped start
- Pending finish forgiveness checks carried speed and your current movement cap, and is not granted while frozen or rising. It can still re-arm after the start has settled.

### P967 Match Original and default-T knife textures
- Original and default-T knives now use their own installed Legacy texture instead of a same-named CSS texture. CSS weapons keep their existing materials; an updated native client is required.

### P966 Viewmodel lighting and save-load holds
- Skin and cloth pieces, including FBI Gray sleeves, now respond to local lighting. Neutral Preview glove styling is unchanged.
- Your viewmodel stays visible during save-load holds instead of disappearing until release.

### P965 Restore older saved progress safely
- Older saved states can restore their stage progress without an invalid zone lookup stopping the server. Matching stage-region preferences are preserved.

### P964 Keep stage tracking after retry
- Retrying a saved running attempt now reopens its current stage, including after reconnecting. Loading and retrying retain their existing clean/practice classification.

### P963 Main-menu lobby chat and direct messages
- Open lobby chat beside Play to talk in the shared main-menu room or select a mutual friend for a private conversation. Requires a linked account, online features and matching updated client/service.
- Messages are recent-only and expire after two minutes. Blocks apply, private messages are friend-only, and closing chat clears local drafts and held messages. DMs are not end-to-end encrypted.

### P962 Installed Legacy knife, glove and sleeve workshop
- The knife workshop lists installed Legacy knife shapes, hands/gloves and sleeves/watches, with paged selectors and a draggable shared-theme panel.
- Selecting Legacy content can mount the installed game for this session without changing saved mounts. Missing content keeps your selection; no game assets are downloaded or bundled.
- Legacy viewmodels default to 70-degree FOV without changing world or CSS weapon FOV. Bare arms use matte skin, and template gloves are labelled neutral local previews rather than inventory skins.

### P961 Main-menu Friends presence
- With online features enabled, mutual friends can see that your game is running at the main menu. Joining becomes available after you enter a lobby, not while you are at the menu.
- Healthy unchanged Friends polls keep the displayed presence current; unavailable updates still go stale. Background presence no longer consumes the interactive Friends request budget.

### P958 Saved-run check resilience
- Saved-run checks report damaged numeric data without interrupting checks of other recordings.

### P957 Legacy knife workshop
- Equip mounted CS:GO Legacy Butterfly or M9 knives with butterfly or m9, and play their inspect animation with inspect. Requires installed Legacy content and an updated client; CSS knife remains available with knife_css.
- Type knife_menu for a small local Original/Fade/Web/Marble workshop with pattern seed, scale, rotation, fade amount and wear. These are local cosmetic previews, not Steam inventory or exact CS paint kits.
- If Legacy content is not mounted, selection stays unchanged and the console explains the one-time trusted mount command. No Valve assets are downloaded or bundled.

### P955 Source weapon touch-ups
- Glock single fire no longer kicks the camera; three-round bursts retain their gentle kick.
- Scout secondary attack cycles two zoom levels and back out, with the mounted CSS scope graphic and zoom sound. Firing temporarily unscopes for the bolt, then restores your zoom.
- Saving/loading no longer re-equips your weapon, and noclip keeps it visible. Type drop to put it away.
- Unsilenced guns show a brief mounted CSS muzzle flash at the model's muzzle. Disable it with cl_weapon_muzzleflash 0 if preferred.
- Hard-landings use CSS's damage sounds rather than Half-Life 2's fall-pain sample.

### P954 Practice slow motion
- Type host_timescale 0.5 for half-speed practice, or choose 0.1 through 1. Movement and the timer slow together without changing the physics tick or other players.
- Restoring 1 changes speed, but this connection stays in practice until a new map or reconnect. Slow practice uses server-authoritative movement while active.

- Restore Epiphany's world instead of a black screen, while keeping its intended colour grading.
- Restore Phantasia's glass ramps in both CSS and Momentum versions instead of drawing a missing-texture checkerboard.
- Make `hl2_missing` distinguish unsupported shader classes from missing material files, including later-loaded props.
### P953 Trusted operator file tools
- Local file-output tools now reject untrusted command requests while retaining trusted operator use.

### P949 Boreas mountain
- Boreas no longer has the sky-colored cutout through the foreground mountain near Save 11. The correction is scoped to Boreas; other maps retain their own sky settings.

## 0.1.30 2026-10-23

### P948 Kvas tree crowns
- Kvas no longer cuts off the bonus 4 tree crowns at the sky brush. Per-map render settings now wait for the connected map to be ready, so they work online too; other maps retain the ordinary sky-depth setting.

### P947 Autumnal platform textures
- Autumnal now requests its optional CS:GO Source 1 assets when loading, fixing checkerboard platform tops when that content is installed. No extra game pack is mounted on every startup.

### P946 Glock shot kick
- Glock shots now also give a small, smooth cosmetic view kick, including each bullet of a burst; aim and movement stay unchanged.

### P943 Source weapon controls and varied footsteps
- Hold primary attack for repeated knife slashes; secondary attack stabs. Knife misses whoosh, while harmless player contacts can make an impact sound without damage or pushing.
- The USP starts unsilenced; secondary attack attaches or removes its silencer. Glock secondary switches between single fire and three-round bursts. Scout shots now include the authored bolt sound.
- Equip with `knife`, `usp`, `scout` or `glock`, as well as the existing give commands. USP/Scout shots have smooth, render-only upward camera kick and recovery; aim and movement remain unchanged.
- Footstep samples vary within the material's left/right set, and closely adjacent jump/contact cues merge instead of double-stepping. Default viewmodel FOV is now75; explicit preferences and bindings are preserved.

### P944 Personal Max Fog event
- Playing the Zoomathon Max Fog event now starts a dense personal fog attempt without changing anyone else's view. Type cmd maxfog 0 to restore normal map fog, or cmd maxfog status to inspect the mode.
- Whole-run tracking distinguishes staying in fog from switching it off or enabling it late. Existing gold credit is unchanged while the legacy-credit policy is pending.

### P941 Subtler weapons and authentic floor sounds
- Weapon bob and turning sway are one-fifth as strong by default. Idle animations keep looping, and spawning starts unarmed even if weapon models are enabled; select a weapon when you want one.
- Fix long material names on maps such as Axiom falling back to concrete. When CSS is mounted, its footstep samples take priority over Momentum's versions; quiet walking and crouching stay silent.

### P940 Source-style weapon motion and material footsteps
- Viewmodels rock as you move and gently trail your turns, without moving the camera or aim. The default viewmodel FOV is 70; existing personal FOV choices stay unchanged.
- Footsteps follow mounted material surface properties and left/right sound variants, with safe fallbacks for older maps or missing content. Quiet walking and crouching remain silent.

### P939 Paste without an extra question
- Paste into text fields with Ctrl+V or Shift+Insert without an extra confirmation dialog. As with normal paste, only paste text you intend to share with the connected game's UI.

### P938 Lighter recording checks
- Less repeated work during recording and replay checks; movement and saved-run formats are unchanged.

### P937 Optional movement instrument
- `cl_surf_tone 1` adds a sine tone whose pitch follows your height; `cl_surf_drums 1` adds a kick on A and a snare on D. Both are off by default and typing in chat does not play the drums.
- `cl_surf_audio_volume` controls their shared volume (default 0.15); `motionaudio_info recenter` resets the reference height. Existing movement sounds and music are unchanged.

### P936 Clearer Steam portraits
- Profiles, Friends and boards use 64x64 Steam pictures instead of 32x32, retaining four times as many source pixels. Existing cached pictures and older clients are left intact.
- Browser profile previews can load the picture using the same public profile identity as the website.

### P935 Quieter walking, Source weapon feel and faster saved runs
- Footsteps are silent at 135 u/s or less and while crouched, with speed-scaled volume and reliable hop cues. Foot sounds and weapon models now default off; selecting a supported weapon turns its model on.
- Add mounted weapon draw sounds, better idle/shot presentation, independent viewmodel FOV and natural give aliases. Existing map-target damage gates and no PvP stay unchanged.
- Hands no longer let sprites show through; weapon environment lighting samples your eye position. Large saved recordings load with buffered reads instead of pausing for byte-at-a-time disk reads.

### P934 Bound keys in the console
- Type `bindlist` to print your current bindings in alphabetical order, including modifier overrides and alternate bindmaps. Listing them never changes or executes a bind.

### P933 Friends and textbox selection
- Opening the map browser reveals Friends and asks for fresh presence. Friends use compact two-line cards; offline cards are faded and online map/stage or bonus text is green.
- Click a friend's name for an in-menu public profile preview, or their green location to ask to join their lobby.
- Double-click a textbox to select all its text. Normal clicks, dragging and slow separate clicks still work.

### P932 Watch KSF runs on linked Momentum maps
- KSF demos can play on linked Momentum map versions, including surf_chateau_fix recordings on surf_chateau. Original KSF files and downloaded recordings use the same configured links.
- Pause and seek while watching a linked recording. Changing maps ends playback, and unrelated maps are still refused.
- Linked recordings keep their real source-map name and imported/unverified status. Downloaded recordings can be watched again from cache without another download.

### P931 Bring a knife - or a Glock
- Add mounted CS:S knife, USP, Scout and Glock viewmodels with idle/fire animations and shot sounds. Select with surf_weapon knife, usp, scout or glock; existing save keys stay unchanged.
- Basic attacks use supported map buttons/breakables, retaining the server's shared-damage gates and no PvP. cl_viewweapon hides the model; cl_viewweapon_left swaps hands.

### P930 Updated Story and Events
- Story and Events now follow the updated 100-level lists, including the new maps and bonus challenges. Blank slots keep their level numbers; Momentum builds are used where the roster has one.
- Existing Story medal targets move with their map. New Story maps begin with a bronze finish; later trophy gates retain the existing 65%/70% progression policy.

### P929 Stable lobby names
- Servers are now Open Lobby #1 through Open Lobby #12. Their names no longer promise a map tier or mode that changes when someone chooses a different map.

### P927 Hear your feet and the water
- Add local footsteps, landing impacts, water entry/exit and swimming sounds using your mounted CS:S content. Walking sounds follow body travel, not camera movement; cl_game_sfx controls their volume.

### P926 Rotated teleports turn you at the right place
- Fix rotated map triggers predicting a teleport before the server reaches it, including surf_me save 9. The map's intended view turn now happens with the actual teleport rather than early during the fall.

### P924 Source conveyor belts carry you
- Static conveyor belts now carry you at their authored speed and direction, including parc_colore and classics stage 4. Stepping off keeps the belt momentum.
- Client prediction follows the belt movement instead of repeatedly correcting your position.

### P923 Keep recording attempts separate
- Starting or resuming a recording no longer carries another attempt's bookkeeping into the new recording. Existing recordings keep their original meaning.
- A selected recording that cannot be completed is preserved privately for recovery instead of discarded. This does not create a leaderboard result or change the existing retention period.

### P922 Local filters and a scoreboard that stays open
- Keep the direction and Segmented controls on Local, with a Practice filter. Existing local recordings stay Normal until directional recording is available; filters do not relabel runs.
- Right-click the scoreboard to keep it open after releasing Tab. Another right-click does not dismiss it; Esc closes it, even while searching.
- Story maps with nobody playing no longer show a zero-player label. Positive counts and unavailable-directory status remain distinct.

### P920 A proper paused-run choice
- A paused run now offers a left-side details panel with 1. Yes and 2. No. No means not now: it does not discard the paused run, and F2 still accepts it.
- Your view stays locked during the resume count-in, without banking a hidden look turn before GO.

### P919 Decorative sheets stay walk-through
- Fix a client/server collision mismatch on empty brush volumes, including the illusionary sheet at bhop_goldsrc2 save 2. Decorative illusionaries remain walk-through, without the client trying to stand on them.

### P918 Crisp missing textures
- The missing-texture checker now stays nearest-neighbour crisp without changing filtering on ordinary map textures.

### P917 Steady head clearance
- The ceiling-lowered camera no longer bobs with the mismatch between movement ticks and rendered frames while rising beneath a roof.

### P916 Duck your view under roofs and climb out of water
- Your view lowers when a ceiling would clip through the camera, on the ground or in the air. This does not crouch or shrink your collision box.
- At the water's surface, face a low ledge with room above it for a Source-style upward assist. Jump or swim up to reach the surface; the ledge assist itself needs neither button.

### P915 Disconnected time counts, and clean stages stay watchable
- Resuming a clean whole-main run now counts the entire time disconnected, including overnight, while preserving your physical movement history.
- Every newly completed clean stage attempt is kept under the normal recording limits, even if it is not a PB or you cancel the main run.
- On lobbies, Local can retrieve your newly saved stage recordings once your connection is identified. Choose an attempt to fetch and watch it; this does not award a record.
- Older saves retain their original timing. A slot whose clock cannot be resumed safely is left untouched rather than consumed; removing it remains your choice.

### P914 Your run clock keeps going while you watch
- Spectating another player or watching a recording no longer pauses your own run timer. Your body stays held; the time spent watching is added to the run and current stage without inventing movement.
- Repeated viewing and supported save, rewind and resume paths preserve the accumulated time. Older recordings keep their original timing rather than being reinterpreted.
- Runs containing viewing time are not natively verified yet; ordinary supported runs without it still can be. This patch does not add the time spent disconnected from a server.

### P913 Automatic resume is for clean whole-main runs
- Automatic resume accepts only clean whole-main runs, not practice, segmented, bonus or standalone-stage attempts. Older or ineligible stored slots are left untouched until you explicitly discard them.
- If a stored slot cannot prove that classification, resume will not consume it or move your body. Use !discard to remove it when you choose. Manual saves are unchanged.

### P912 Story tasks update as you finish
- Story and Events now show provisional task progress as soon as you finish, before the upload reply. All locally decidable matches update, not just the medal shown in the toast; confirmation or rejection reconciles the preview with the server.
- First-time players can see a temporary local preview before their profile resolves. It is scoped to their connection and expires if it cannot be confirmed; it never grants an official trophy or record.
- Story's Player/s count uses fresh live map occupancy. Missing or failed data shows unavailable, not a misleading zero. Story still begins loading before you first open it.
- Later Story chapters require progressively more trophies from earlier chapters. Some previously accessible later chapters may lock again until you meet the new requirement; earned progress is not removed.

### P911 Choose your reset point with startmark
- Use startmark or mom_start_mark_set while standing in a run's start box to choose its reset point and view angle. Marks are per player and map; startmark status and startmark clear inspect or remove them.
- Resets and fails use the mark only when returning to that run's first leg. Later legs keep their ordinary reset point, and a blocked mark falls back to the ordinary start.
- Returning to the start after noclip no longer leaves a genuinely fresh stage stuck in practice. Fresh retries keep their attempt/fail counters; this does not clear the enclosing run's practice state or change saved-attempt eligibility.
- Using reset outside the current stage's start now counts another attempt. Resetting inside the box does not inflate the counter, and the count stays updated after you move.
- Clean stage PB recordings survive cancellation of the main run. This is not a new archive of every non-PB stage attempt.

### P910 Open a recording while spectating
- You can open a recorded run while watching another player, then return to your own body and run display. Closing replay quickly no longer lets a delayed spectator update take the view back.
- If you have only just requested spectating and have not entered it yet, wait for entry before opening the recording. A missing recording leaves you spectating.
- This patch does not yet change how viewing time is charged to your run; that timer change is separate work.

### P909 Clearer leaderboard filters
- Loading a map starts the leaderboard on World of Surf records. Choosing a direction no longer switches you to KSF.
- Styles read Normal, Sideways, Half-Sideways and Backwards. Segmented is a separate switch that works with any direction; existing times are not reclassified, and empty categories stay empty.
- The menu board keeps the map name and filter summary readable and wraps its controls in small windows. The manual +100 KSF button is gone; the existing automatic import/download work remains.

### P908 Less of a hitch just after the title screen appears
- Loading the map catalogue no longer checks missing maps twice on current clients. On the test catalogue, the blocking load fell from about 2.07 seconds to 0.85 seconds, with the same maps and download offers. Story and map preloading stay on.

### P907 Choose the patch notes version in F2
- F2's Patch notes page has a version list. Pick a release to read just its changes, starting with your installed version when it is listed. Switching versions does not download the notes again.

## 0.1.29 2026-10-21

### P906 No snap-back on surf_reverie
- On maps whose zone-tool triggers use a Momentum filter this game does not support yet, such as surf_reverie, the game no longer predicts a teleport the server does not make, which pulled you back every frame.

### P905 Story is ready before you open it
- The story ladder and your trophies load while you are on the title screen, so the first STORY click shows them straight away. If the board does not answer, it is asked again after 5 seconds instead of a minute.
- surf_tendies (Tier 1) and surf_affliction (Tier 2) join the story, with placeholder challenges for now.

### P904 The results card in the new look
- The card after a finish now matches the rest of the new interface: rounded panel, the time large with a coloured gain or loss against your PB, and your previous PB under it.
- Local and world placement sit together in one box, and a run without a world rank says why in plain words.
- The splits table shows each split's gain or loss against your PB, and the card is only as tall as its rows and always fits the screen.
- The one-line stage toast (shown when stage banners are off) gets the same look.
- The middle mouse button no longer takes the card's cursor, so it does what it is bound to (paint, with the default binds); F1 still takes it.

### P903 No signed download addresses in the console
- Downloading a map's zones no longer prints the long signed address the download is redirected to.

### P902 A quieter title screen: updates, patch notes and terms move to F2
- The update corner and the patch notes panel are gone from the title screen. F2 holds them instead, one page each: Patch notes, Updates (turn on or off, restart, check again), Input journal and Terms.
- The title screen keeps your version and the latest one in the top right, as text, with a line pointing at F2, and says when an update is ready for a restart.

### P901 Type the ghost's time offset
- The Ghost settings in hud_edit have a new row, Offset in ms: click it, type any offset from -60000 to 60000 ms and press Enter (Esc leaves it as it was). The old quick steps are still there.

### P900 Layered glass draws in the right order
- Windows made of several glass layers, such as bhop_eazy's, no longer break into patches or swap tints when seen at an angle: panes are drawn back to front by which side of each pane you are on.
- Graphics menu: the Glass option "Dithered" now reads "Dithered if textured". Glass without a texture of its own, which is most glass (surf_boreas's ice included), has always drawn as Translucent in that mode.

### P899 The newest save is selected when you load a map
- Loading into a map now selects the last save you made in the save menu, not the first.

### P898 New-install defaults, binds and ALT+ENTER
- A new install starts in borderless fullscreen at 2x render scale, with sensitivity 0.5, fov 95 and no fps counter.
- Console messages no longer stack up over the game (con_notifylines 0). A value you set yourself is now kept between launches.
- The graphics menu has a Render scale setting (1x, 1.5x, 2x): 1x is the first step for a slower graphics card.
- New default binds: q/e and mouse 1/2 turn, mouse 3 paints, t rewinds, p opens the player panel (player_edit). Saved binds are kept.
- ALT+ENTER switches between windowed and borderless fullscreen in the game, the menus and the console, and with ALT still held, ENTER switches back. Your own ALT+ENTER bind wins; in_altenter 0 turns it off.
- Lex's HUD layout is the new default, for new installs and for every HUD setting you never changed; the ones you changed stay yours.
- The keyboard and mouse input displays stay together in the bottom right at every screen size. Dropping the mouse display where it sits beside the keys joins them again.

### P897 Quieter console in your own games
- Debug lines from map triggers, runs, saves and spectating no longer fill the console in your own games, such as surf_boreas's spinning symbols; developer 1 shows them again.

### P893 Zones and triggers checked every tick
- The server checks triggers and zones on every tick, as Source does: sending fewer, longer updates no longer lets you pass through a thin zone or fail plate.

### P892 Triggers from Momentum's zone tool
- 195 triggers that Momentum's zone tool adds to maps now exist on 47 maps: 133 teleports on 30 maps catch falls that went nowhere, and surf_greek's 25 checkpoint no-bhop zones work.
- Zone-tool checkpoint triggers with actions, such as surf_cannonball's, now carry them out (21 on 13 maps).
- Triggers behind a Momentum surface filter this game does not support yet stay off, so surf_reverie does not reset everyone.

### P896 Every KSF recording, three times faster
- KSF recordings now arrive three times faster, including those of older KSF times imported before recordings were linked.
- A broken file on KSF's side no longer holds up everyone else's recordings.

### P895 Refracting waterfalls and glass draw much faster
- Refracting world surfaces, such as surf_pantheon's waterfalls, share one copy of the screen instead of taking one each: at 2x render scale its start went from 124 to about 275 fps.

### P894 Graphics settings switch without a map reload
- Translucent, Overlays and Sprites in the graphics menu now take effect immediately.
- Bump maps, glass, animated textures, dithering, decals, light shafts and model lighting also switch live; the menu still marks the ones not confirmed in testing.

### P890 Map fixes: surf_network2008_final's falls go back to the start
- Maps can carry small fixes the way surf servers patch them. The first sends every fall on surf_network2008_final back to the start, stopped, instead of its round-based jail, and one player can no longer reset everyone else there.

### P886 Ropes draw their own textures
- Ropes and chains with a custom look (string lights, banners, chains, coloured cables) now draw their textures instead of a plain fallback.

### P882 Momentum's no-bhop, key-limit and slide zones
- Zones from Momentum maps that block jumping, crouching, bunny hopping or certain movement keys now work, such as bhop_offstyles' one-key sections and bhop_mom_training_beta.
- A no-bhop zone keeps you on the ground for 0.2 s after each landing.
- Slide zones (bhop_parallel, surf_rogue) make the floor slippery.
- run_momtriggers 0 turns them off with the other Momentum anti-bhop triggers.

### P881 Triggers made of see-through brushes fire
- Teleports and other triggers built from grate or see-through brushes now work: surf_network2008_final's falls no longer leave you standing on the floor under the map.

### P891 KSF stage recordings
- KSF recordings of single stages can be watched from the stage boards, starting with surf_kepler's.
- KSF recordings download again: one broken file on KSF's side had stopped them since 19 October.

### P889 Props from games you do not own collide
- Momentum's stand-in models for TF2, CS:S, CS:GO and Portal 2 load last when the game is not installed, so their props collide as in Momentum.
- surf_nuclear's spawn hub stands on the lobbies again; 16 more maps use these props.

### P888 Prop ramps with collision past their edges
- Large prop ramps no longer grow invisible slopes: 845 prop placements on 72 maps, surf_pantheon's floating ramp among them, collide where they are drawn.

### P887 HDR reflections at the right brightness
- Reflections from HDR cubemaps were drawn several times too dark: surf_demise's first ramp shows its red panels again, and 414 materials on 45 maps brighten.

### P885 Hops after the start zone are yours
- Stand in the start zone, jump out once, and the hops after it count: surf_tendies' booster hop no longer makes the run practice.
- Bunny hopping inside the start zone, or flying through it without stopping, still does.

### P884 Physics boxes that Source leaves passable
- Physics boxes a map marks not solid no longer stop you: 229 on 30 maps, among them surf_lovetunnel's butterfly axles.

### P883 vid_restart and ent_view crashes
- Restarting the renderer in a map (vid_restart, or changing the video mode, fullscreen or window) no longer crashes the game.
- The entity viewer (ent_view) no longer crashes the game after such a restart.

### P876 Patch notes on the site and in the game
- The download page lists what changed in each update down its right-hand side
- The title screen shows what's new when an update is ready, and once after it installs
- Scroll the list with the mouse wheel or drag its bar; Patch notes in the corner opens it again

### P875 Right water textures; animated Momentum textures
- Loose files in a Source game's folder, such as a CS:S mapping pack, no longer override packed game content.
- surf_garden's water now uses the proper HL2 water texture instead of a mapping pack's static one.
- Momentum's own multi-frame textures (VTF 7.6) now load instead of failing, such as animated screens.
- fs_sourceloose 0 restores the old file order.

### P874 Sun glow and ropes
- Maps with an env_sun (247 of them) now draw the sun's glow over the sky, hidden when something blocks it.
- Ropes and cables (181 maps) are drawn as hanging curves between their points; they do not sway or collide.
- Turn either off with Sun or Ropes in the Graphics menu.

### P873 Soundscape triggers
- Maps that switch ambient sound as you walk into an area (trigger_soundscape), or reuse a soundscape elsewhere, now play it there.

### P872 r_frametime shows the last second
- The r_frametime headline is now the last second's fps, matching show_fps; the 30-second average follows it.

### P871 Panel redraw rate
- New Panel redraw setting in hud_edit's Display Info: frame, 240/s, 144/s, 120/s, 60/s or tick.
- The strafe trainer, net, boarding and key hint panels redraw at that rate and are pasted in between.
- With every panel on, this cut the HUD's cost by over a third at 144/s. The default (every frame) is unchanged.
- OpenGL only; other renderers and older game versions draw every frame.

### P870 Map text, hints, fades and shakes
- Map text from game_text, such as stage names and credits, now appears, typed out and faded as in Source.
- Map hints show in a panel, and map screen fades and camera shakes now play.
- Turn them off with Map messages and Map screen effects in hud_edit's Display Info (hud_mapmsg, hud_mapfx).

### P869 Momentum bhop triggers
- Momentum's bhop section triggers now work: onehop, multihop, progress, teleport_progress, reversespeed, userinput and trigger_catapult.
- Landing twice on a onehop, or staying too long on a multihop, sends you back to your last progress point.
- Affects maps such as bhop_mom_training_beta, surf_mom_training, bhop_floodwaters and bhop_lego2.

### P868 Faster water reflections
- Water reflections now show the 2D skybox instead of the 3D sky, and skip entities unless the material asks for them, as in Source.
- On surf_garden this made water views about 15% faster, and more where the 3D sky is above a pond.
- r_waterforcereflectentities 1 puts entities back into every reflection.

### P867 Water that ripples and scrolls
- Animated water such as surf_garden's now ripples and moves instead of standing still, and scrolling water such as surf_boreas's scrolls.
- Water tint, distortion and fog follow Source's water shader more closely.

### P866 Refracting glass and fountains like Source
- With hl2_refract 1, glass warps and tints as in Source: surf_garden's fountain shows the statue through rippling sheets.
- surf_boreas's icicles now look like bright ice with a reflection, not dark see-through panes.
- Refract glass uses its tint, reflection and blur settings, and costs a little less to draw.

### P865 Gravity, team filters, breakables, point teleports
- Gravity volumes (trigger_gravity, on 87 maps) now change your gravity; entering a start zone resets it.
- Team and class filters work, so maps with separate T and CT teleports send you to the right one; point_teleport moves you.
- Breakable walls and glass break when the map says so (not on lobbies, where that would change the map for everyone).
- In your own games, +attack fires a silent shot that presses shootable buttons and breaks breakables.

### P864 No water reflections inside water reflections
- Water seen inside another water's reflection is no longer rendered a second time, as in Source.
- surf_garden's pond stage drew about twice as fast.

### P863 Lighter HUD, same picture
- The HUD does about a third less work each frame, most noticeable with the strafe trainer and every panel on. Nothing on screen changes.

### P862 Smooth stage teleports offline
- In your own games, teleports to the next stage (such as on surf_garden) no longer judder: map triggers are now predicted offline too.
- cl_predict_listen 0 restores the old behaviour.

### P860 Spinning and bobbing decorations
- Decorative spinning and bobbing map pieces now move, like the dagger in surf_gigapede's spawn, and props attached to them follow.
- Only pieces that cannot touch you move, so collision is unchanged. Seen on 282 maps.

### P859 See-through Refract glass
- Refract glass that drew bright white or as an opaque picture is now see-through, with its tint and reflection.
- Fixes surf_spectra's windows, surf_garden's fountain and surf_gigapede's red glass, among hundreds of maps.
- Applies at hl2_refract 0, and at the default 2 for panes with no texture of their own.

### P857 Download page: its own folder
- The launcher installs into the folder it runs from, so the download page now says to give it its own folder (Linux: chmod +x).

### P856 Story challenges, medal toasts, Halloween
- Story levels can now set one-run challenges: no fails, W only, no jumping, sideways or half-sideways, a top speed, a route or a stage time.
- Others ask for the first finish, a rank, or an improvement on your time.
- A toast shows the moment a lobby run earns a medal, and a gold is announced to the lobby.
- Events have dates (opens in, ends in), starting with a Halloween event of 11 maps from 24 Oct to 2 Nov.

### P855 3D viewer: props and HDR maps
- The 3D run viewer now draws props made with Propper, such as surf_null's bhop platforms and arches.
- HDR maps no longer fail to load in Chrome and Edge.

### P854 Story mode
- New STORY menu between PLAY and VISUALS: a ladder of levels where your runs earn bronze, silver or gold.
- Trophies unlock the next chapter; locked levels are greyed out, and Play takes you to the map.
- See other players' ladders in the Players tab; events have a ladder of their own.
- Only World of Surf runs count: Momentum and KSF imports and segmented runs do not.

### P853 Tier completion by Surf or Bhop
- Player profiles on the website and the in-game player card can show tier completion for All, Surf or Bhop maps.
- Opening a tier lists only that kind's maps.

### P852 Launcher-first downloads
- The download page's main buttons are now the launcher; the full package archives are linked below them.
- New downloads no longer include ftesurf.bat or ftesurf_debug.bat; existing installs keep theirs.

### P851 m restarts the run, r resets the stage
- New default keys: m is goto_start (back to the start of the run) and r is reset (back to the start of your stage).
- Restart run, Reset stage and Go to spawn sit together in the key panel; a saved config keeps its own binds.

### P850 Cheaper full water
- With full water (hl2_water 2), water views no longer draw the main view's props as well as their own, or a 3D sky they cannot see.
- In surf_boreas's cave, frame time fell from about 8.9 ms to 4.1 ms.
- r_nestedents 0 and r_skyroomneed 0 restore the old behaviour.

### P848 New reset command; goto_start restarts the run
- New reset command: what goto_start used to do, taking you back to the start of the stage you are on.
- goto_start now takes you to the start of the run when you are past the first stage, cancelling the run.
- The key panel has a Reset stage row, and reset also works while spectating.

### P847 Glows and embers behind glass
- Glow sprites and fire embers behind glass or a grate now draw behind it, not over it, as on surf_dune's braziers.

### P846 Faster, friendlier console
- Typing map names in the console no longer stutters: completion reads a cached map list, about 0.3 ms a key instead of 140.
- Enter on a highlighted cvar types it in so you can give it a value; Tab with nothing highlighted types the first row.
- Clicking a completion row types it, and the console key now closes the console even with text typed.
- The window focus correction message no longer prints on screen.

### P845 goto_spawn goes to the spawn
- goto_spawn now takes you to the map's spawn point, where joining puts you, instead of the start zone. It cancels a running run.

### P844 Glass walls and glowing signs
- Brush entities now use their render mode: bhop_eazy's glass walls are see-through, and additive signs glow without black squares.
- Pieces that Source hides are hidden here too.

### P843 Fire behind glass and grates
- A fire behind glass or a grate now draws behind it instead of in front, as on surf_dune's braziers behind the chains.

### P841 Speed caps from Momentum zone files
- Maps now use the speed cap in their Momentum zone file, such as surf_apollo at 10000 and surf_boreas at 5000 instead of 3500.
- 164 lobby maps change cap; existing times stay on their boards.
- The zone editor saves the speed cap into the zone file, and the publish dialog shows which cap goes with it.
- A Multi-Session saved under a different cap is dropped, saying the speed cap changed.

### P840 Unranked line names the setting; slow-motion runs
- When a lobby run is unranked for its input settings, the line now names the setting, such as "input mode: m_accel is on".
- Runs played in slow motion are now detected and left unranked.

### P839 Faster 3D run viewer
- The 3D run viewer runs about 11-16% faster on prop-heavy maps such as surf_demise.

## 0.1.28 2026-10-19

### P837 Faster HUD run graph
- The HUD run graph's unchanging parts are drawn once and reused, saving about 0.4 ms a frame with eight board lines.

### P831 Much faster prop-heavy maps
- Static props are now sorted and drawn in batches: about 45% more fps at surf_demise's spawn, and 343 to 397 fps on surf_boreas.
- OpenGL only; r_instancing 0 turns it off.

### P825 Watch runs in 3D on the website
- Run pages on the leaderboard have a Watch in 3D link: play a run in your browser in first person, chase, overhead or free camera.
- It shows time, speed and keys, the run line, splits and a speed graph, and races the map's top recorded run.
- Textures come from your own game folder if you pick it; otherwise surfaces are flat colours.

### P823 Simpler first-boot screens; no Updates screen
- The terms and Steam screens now match the other menus, and the separate Updates screen is gone.
- Play online also turns updates on; the title menu corner can turn them off or on again.

### P821 Chat panel with select and copy
- Open chat is now a panel with the chat history: drag to select, double-click a word, and copy with Ctrl+C or right-click.
- The text field has a real cursor and selection, Ctrl word jumps, paste, and Up/Down for your last 20 messages.
- The chat font is one size smaller.

### P820 Hide failed attempts in imported replays
- Momentum and KSF replays now find failed stage attempts, so they can be hidden and skipped.
- One "successful only" chip on the replay bar hides the failed lines and skips those attempts.

### P819 Hour-long lobby maps
- Lobby maps now last an hour, and extend adds an hour.
- The first player into an empty lobby gets a fresh hour on the clock.

### P818 surf_view colours fixed
- surf_view now shows reset and teleport triggers in red, clip brushes in yellow and ramps in blue.
- The yellow wash over whole maps from hidden faces is gone.

### P817 Rewind past a failed attempt stays timed
- On maps that fail you into the start box (surf_dune), saving or resuming on the rewind from before the fail keeps the run timed (segmented).

### P815 Admin zone fixes reach everyone
- Zone changes published by map admins now go out automatically to the lobbies and the website.
- Your game switches to the zones the lobby is timing with, never mid-run.

### P813 Random stops on surf ramps fixed
- Fixed the rare dead stop while surfing, which happened crossing the seam between two curved ramp pieces (seen on surf_colin_blaster_69000).

### P812 Prediction above 4096 u/s
- Speeds over 4096 u/s are now predicted correctly, so fast maps no longer pull you back past that speed.
- The lobbies already have it; your game needs this update.

### P811 Saves shared between lobbies and your game
- Saves made on a lobby and in your own game are now one list: each side copies the other's when you join a lobby map.
- Deleting a save on one side deletes it on the other; your local copy goes to a deleted folder, never removed.
- cl_savesync 0 turns it off.

### P810 Neon fades with distance; more portals
- Neon and other map pieces that Momentum fades by distance from the player now fade here too (surf_tripportals).
- r_portalmaxviews now defaults to 16 (was 2), so more portal doors show what is behind them at once.

### P805 Camera stuck at the wrong height fixed
- Fixed the view staying high above your feet after a long frame over a step down, until you jumped (seen at surf_null's spawn).

### P802 See through portal doors properly
- The server now sends what you can see through a portal door, so surf_tripportals' hub keeps its signs and neon from the start zone.
- Portal doors keep working in noclip and spectate.

### P799 Glows hidden behind ramps; fading windows
- Light glows are now hidden behind props and displacements as in Source, such as surf_jumble's ramps.
- Areaportal windows fade with distance (surf_dragon's black disc is gone), and glows behind glass now show.

### P797 Teleport to a player
- Each player's row on the TAB player list has a Teleport button that puts you just behind them, facing their way.
- Teleporting ends your current run.

### P789 Profile pictures beside names
- Steam pictures now show beside player names in chat, the demo window, the spectator HUD, the Comparison window and completion banners.
- The main menu's friends panel and leaderboard rows show them too.

### P788 Friend adds and the added-you toast
- Adding a friend is now one-way until they add you back; presence and Join work once you are both friends.
- When someone adds you, a toast shows with F2 Add back, and their row sits faded at the bottom of your list.

### P786 Spectate inside a trigger
- You can now go to spectate while standing in a trigger, and your run stays ranked.
- Coming back does not fire the trigger again.
