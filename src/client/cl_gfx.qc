/*
===========================================================================
  cl_gfx.qc -- the Source-renderer settings, as a menu instead of as a list
  of cvars nobody can remember.

  Asked for as "a menu like the save lock menu, but for graphic settings
  off/on for these effects", alongside "I still don't know what 1 and 2 are".
  Those are the same request: the modes are not obscure because they are
  complicated, they are obscure because a number in a console tells you
  nothing about what it does.  Every row here spells its current mode out in
  words, so `hl2_water 1` is "Cheap reflection" rather than 1.

  P1566 made it a mouse panel (Lex, 15 Nov 2026: "a proper click and drag
  menu with clickable options ... previous and next buttons, with readout of
  the option currently selected, maybe tooltips telling you the console
  command"): tabs by subject, < value > per row with the value's list one
  click away, and the console command in each row's tooltip. It was the
  save-lock menu's digit-driven shape (seven pages of six) until then.

  REBUILD/LOAD ROWS ARE MARKED, and that mark is load-bearing. Water's live
  policy rebuilds its shaders on the next frame; other generated-material
  policies need an explicit rebuild, and BSP-time settings need a fresh load.
  Seeing nothing happen is indistinguishable from a broken setting unless
  the menu says so first. Reload map retries, but may reuse cached BSP data.
===========================================================================
*/

float ui_gfx_open;              // the menu is up
float ui_gfx_page;              // P1566: the tab shown, 0-based
float ui_gfx_loadtime;          // cltime when this map's CSQC came up
float ui_gfx_mmrsent;           // P1382: this map's missing-material report went (or was not due)
float gfx_movers_off;           // P1423: vbsp_movers 0, read once a frame (CSQC_UpdateView) by the mover predraws

float(float cap, float value) latewarp_set = #0:latewarp_set; // P2368: mode and cap only
#include "../shared/sh_gfx.qc"

void() Gfx_WaterSupport =
{
	ui_gfx_waterbudget = checkextension("FTE_CSQC_HL2_WATER_BUDGET");
	ui_gfx_waterscreen = checkextension("FTE_CSQC_HL2_WATER_SCREEN");
	if (!ui_gfx_waterscreen)
	if (cvar("hl2_water") == 5)
	{
		// Patch 1020: an archived 5 on an older client or plugin (which clamps it to 4).
		cvar_set("hl2_water", "0");
		localcmd("flushshaders\n");
		print("Water: Screen-space needs an updated OpenGL client/plugin; using Flat sheet and rebuilding shaders.\n");
	}
	if (!ui_gfx_waterbudget)
	if (cvar("hl2_water") == 4)
	{
		// An archived 4 can reach the BSP generator before downloaded CSQC.
		// Old natives lack the live-policy flag: rebuild that cached material.
		cvar_set("hl2_water", "0");
		localcmd("flushshaders\n");
		print("Water: Budget needs an updated OpenGL client/plugin; using Flat sheet and rebuilding shaders.\n");
	}
};

void() Gfx_RegisterCvars =
{
	registercvar("hud_gfx_x", "0.0333", CVAR_ARCHIVE);
	// Patch 637: 0.338, where the owner has it. P1566: the panel's top left; the title bar drags it.
	registercvar("hud_gfx_y", "0.338", CVAR_ARCHIVE);

	// Bindable, so it does not have to live on one key we chose.
	registercommand("gfx_menu");
	registercommand("hud_gfx");

	// See Gfx_DrawMissing.  On by default: the thing it warns about is
	// indistinguishable from a broken engine until you are told otherwise.
	// CVAR_ARCHIVE since build 33 -- turning the banner off and having it come
	// back on the next launch is the same defect the seta note on Gfx_Cycle
	// describes, in miniature.
	registercvar("fs_missingwarn", "1", CVAR_ARCHIVE);
	registercvar("cl_matreport", "1", CVAR_ARCHIVE);    // P1382: 0 = no missing-material reports
	registercvar("vbsp_movers", "1", CVAR_ARCHIVE);     // P1423: 0 = csprogs movers not posed or drawn

	// CSQC_Init runs once per map load, so this is the map's own zero.
	ui_gfx_loadtime = cltime;
	ui_gfx_mmrsent = FALSE;
	Gfx_WaterSupport();
};

/*
  "All of surf_utopia's textures are missing -- I believe the mount isn't
  working correctly."

  It is not.  surf_utopia is a TF2 map: thirteen of its materials live in
  Team Fortress 2's VPKs, which ftesurf/fs_addons.txt deliberately does not
  mount because CS:GO's and TF2's two big archives are 85% of everything the
  engine indexes and cost thirteen seconds of every launch for the benefit of
  two maps out of 1308.  The loader has said so by name since build 11 --
  it names the map, the materials and the one line that fixes it.

  It said so into a map load's several hundred lines of console output, which
  is not a place anyone reads.  The information was complete and the delivery
  was wrong, and the result was a correct symptom paired with the wrong cause.

  So the count comes out onto the screen, over the checkerboard it is
  explaining, for twenty seconds.  Time-limited rather than permanent because
  it is entirely reasonable to play a map you already know is missing textures,
  and a banner you cannot dismiss becomes a banner you stop reading -- which is
  the failure this is fixing, moved somewhere new.
*/
/*
  P1382: once a map, when materials on drawn faces or props did not resolve, tell the lobby what this
  install could not find, so we can see what players are missing without asking them (sv_matreport.qc
  stores it). Names and counts only: the map, the plugin's counts and first name, what fs_automount did,
  the fs_addons.txt games that did not mount (engines from P1382); the lobby adds the engine (*ver). No paths.
  Waits 6 s for the plugin's numbers to settle; never from a local game.
*/
void() Gfx_MissingReport =
{
	local string s;

	if (ui_gfx_mmrsent || cltime - ui_gfx_loadtime < 6)
		return;
	ui_gfx_mmrsent = TRUE;
	if (!cvar("cl_matreport") || cvar("hl2_unresolved_visible") < 1 || !strncmp(serverkey("ip"), "QLoopBack", 9))
		return;
	s = sprintf("missing %g visible %g first %s automount %g spec %s nogame %s",
	            cvar("hl2_unresolved"), cvar("hl2_unresolved_visible"), cvar_string("hl2_unresolved_first"),
	            cvar("fs_automount_state"), cvar_string("fs_automount_spec"),
	            cvar_string("fs_addons_missing"));
	sendevent("mmr", "s", substring(strreplace("\n", " ", s), 0, 900));
};

// FTESurf Patch 1625: the game(s) shipping a models/ or materials/ folder, from scripts/assetgames.txt
// (tools/assetgames.py). Only a hint in `assets report`, not an install requirement.
hashtable gfx_agtab;
float gfx_agloaded;
string(string path) Gfx_AssetGame =
{
	local filestream fh;
	local string l, d, g;
	local float sp, i, j;

	if (!gfx_agloaded)
	{
		gfx_agloaded = TRUE;
		gfx_agtab = hash_createtab(2048, EV_STRING);
		fh = fopen("scripts/assetgames.txt", FILE_READ);
		if (fh >= 0)
		{
			for (l = fgets(fh); l != ""; l = fgets(fh))
			{
				sp = strstrofs(l, " ");
				if (sp > 0 && substring(l, 0, 2) != "//")
					hash_add(gfx_agtab, substring(l, 0, sp), strreplace(",", "/", strtrim(substring(l, sp + 1, -1))), HASH_REPLACE | EV_STRING);
			}
			fclose(fh);
		}
	}
	d = strtolower(strreplace("\\", "/", path));
	while (TRUE)
	{
		j = -1;
		for (i = strstrofs(d, "/"); i >= 0; i = strstrofs(d, "/", i + 1))
			j = i;
		if (j < 0)
			return "?";
		d = substring(d, 0, j);
		if (d == "materials" || d == "models" || d == "materials/models" || d == "materials/maps")
			return "?";	// every game has these (see VBSP_AssetGame)
		g = hash_get(gfx_agtab, d, "", EV_STRING);
		if (g != "")
			return g;
	}
	return "?";
};

float(vector scr) Tour_CentreBusy; // cl_tournament.qc (compiled later)

// P2400: the banner and TAB use the same floating list in cl_assetnote.qc.

float(float row) Gfx_NeedsReload = { return Gfx_DefNeedsReload(Gfx_Def(row)); };

/*
  WHY THIS IS A FUNCTION AND NOT A SIXTH FIELD.

  Three rows in this table can be set, read back correctly, and still do
  nothing, because something ELSE decides whether they are consulted at all.
  That is the same class of confusion `*` exists for -- a setting that appears
  not to work is indistinguishable from a broken one -- so it gets the same
  treatment: say so, on the row, at the moment it is true.

  A field would have to carry the reason AND the condition, and one of the three
  has two different reasons depending on which condition fires.  Worse, the
  condition would then live in code while its text lived in the table, which is
  the "second, independent encoding that can disagree" the header condemns.  So
  both live here, together, where they cannot drift apart.

  Returns "" when the row is live, otherwise the reason it is not.
*/
string(float row) Gfx_Inert =
{
	local string cv;

	cv = Gfx_Cvar(row);

	// set/seta can clear the engine type bit on a real cvar. Its description survives.
	if (row >= 38 && cvar_description(cv) == "")
		return "needs update";
	if (row >= GFX_LW_FIRST && row <= GFX_LW_LAST)
	{
		if (!checkbuiltin(latewarp_target) || (!checkbuiltin(latewarp_option) && (row > 45 || !checkbuiltin(latewarp_set))))
			return "Needs a newer engine";
		if (!Gfx_LateWarpRuns()) return "OpenGL only";
		if (row == 44 && (getstati(STAT_FS_TIMERFLAGS) & TF_RECORDING))
		if (cvar("r_latewarp") != cvar("r_latewarp_runmode")) return "Applies next run";
		if (row == 49 && !cvar("r_latewarp")) return "Enable LateWarp first";
		if (row >= 45 && row <= 48)
		{
			if (cvar("r_latewarp") != 2) return "Presenter only";
			if (row >= 47 && !Milk_Supported()) return "OpenGL only";	// P2700: Vulkan draws no wider view and has no mesh
			if (latewarp_target() < 0) return "Presenter inactive";
			if (row == 45 && cvar("r_latewarp_cap") < 0 && !latewarp_target()) return "No adaptive cap";
			if (row == 46 && latewarp_target() > 0) return "Adaptive pacing";
		}
	}
	// P3038: what the card, driver, system or renderer lacks, in the words Settings uses.
	local string needs;
	needs = Gfx_Needs(row);
	if (needs != "") return needs;
	if (row >= 58 && row <= 60) return Gfx_HDRNote(row);
	if (row == 56 && cvar("vk_scene_10bit")) return Gfx_SceneDepthForced();
	// P2700: the Presenter owns the window's images, and Reflex paces only the frames that do
	if (row == 52 && cvar("r_latewarp") == 2 && Gfx_LateWarpVkPresenter())
	if (checkbuiltin(latewarp_target))
	if (latewarp_target() >= 0)
		return "Off with Presenter";
	if (row == 43 && !Gfx_UpscaleRuns())
		return "needs scale below 1x";
	if (row == 39 || row == 40)
	{
		if (cvar_type("r_shadows_active") ? !cvar("r_shadows_active") :
			(cvar("r_shadows") != 2 && !(cvar("r_shadows") == -1 && cvar("vk_source_effects_active"))))
			return "needs shadow maps";
	}

	/*
	  The dither pair only reaches a material that is BEING dithered, and that
	  is decided by the two rows above them: hl2_water 3 is the dithered water
	  mode, hl2_refract 2 the dithered glass one.  In any other mode
	  VMT_DitherScale is never reached (mat_vmt.c:219, :1461) and both rows are
	  inert whatever they read.
	*/
	if (cv == "hl2_dither_alpha" || cv == "hl2_dither_force")
	{
		if (cvar("hl2_water") != 3 && cvar("hl2_refract") != 2)
			return "needs dithered";

		// And once Dither level is set at all it replaces the per-material
		// alpha outright (mat_vmt.c:196-199), so Dither scale is not consulted.
		// Two rows, one of which silently wins.
		if (cv == "hl2_dither_alpha" && cvar("hl2_dither_force") > 0)
			return "set by Dither level";

		return "";
	}

	// No sky_camera in the entity lump means there is no second scene to draw
	// and the toggle has nothing to toggle.  vbsp_skyroom_have is set during the
	// same walk that reads vbsp_decals (cl_decals.qc:242-249).
	if (cv == "vbsp_skyroom" && !vbsp_skyroom_have)
		return "no sky_camera";

	// Same treatment: only ~201 of the 1337 maps author any fog at all, so on
	// the rest the toggle has nothing to toggle and should say so rather than
	// look broken.  Both counters are set by Fog_LoadFromWorld (cl_fog.qc).
	if (cv == "vbsp_fog" && !vbsp_fog_count && !vbsp_fog_skyhave)
		return "map has no fog";

	// Build 49.  Roughly half the library carries none of the seven classes
	// cl_emit.qc draws, so on those maps this toggle has nothing to toggle.
	// em_any counts what the MAP holds rather than what is emitting, so the row
	// does not grey itself out the moment you switch the feature off.
	if (cv == "vbsp_emit" && !em_any)
		return "map has none";
	if (cv == "vbsp_sun" && !sun_have)
		return "map has no env_sun";
	if (cv == "vbsp_ropes" && !ropes_n)
		return "map has no ropes";
	if (cv == "vbsp_movers")
	if (!find(world, classname, "sp_mover") && !find(world, classname, "trk_train"))
		return "none near you";     // they are sent by PVS: nothing here to pose
	// Engines before P1398 have no such cvar (cvar_description: a seta'd one has none either).
	if (cv == "r_modellight_moverate" && cvar_description(cv) == "")
		return "needs update";
	if (cv == "r_postprocess" && cvar_description(cv) == "")
		return "needs update";
	if (cv == "vbsp_lightglow" && !vbsp_glow_seen)
		return "map has none";

	/*
	  THE TWO COLLISION ROWS ARE NOT THE PLAYER'S TO TURN OFF.  A surf map needs
	  its prop collision to be playable, and a client that disables it predicts a
	  world the server is not running -- so both cvars are CVAR_CHEAT in the plugin
	  now (mod_vbsp.c) and the engine latches them to their defaults, 1 and 1,
	  whenever it is connected without cheats (cvar.c:940).  Collision on, and not
	  switchable from here.

	  The ROWS STAY, at 19 and 20, rather than being deleted: the block above row 27
	  states the rule that these are addressed BY NUMBER -- `gfx_menu cycle N` takes
	  one and ui_gfx_page remembers a position across builds -- so removing two
	  would move every row below them under someone's cursor.  Saying "needs
	  sv_cheats" on the row is also the honest answer, and it is exactly what this
	  function exists for: without it the row would accept a keypress, redraw the
	  value the engine snapped back, and read as broken.

	  `*cheats` is the engine's OWN published signal, the same serverinfo key
	  cl_main.c:3246 reads to set cls.allow_cheats -- not a reimplementation of the
	  rule.  The local sv_cheats is checked too because a listen server allows
	  cheats from its own cvar (and at one slot allows them regardless), so reading
	  only the key would grey the row out for the person hosting.
	*/
	if (cv == "hl2_propcollision" || cv == "hl2_dispcollision")
		if (serverkey("*cheats") != "on")
		if (!cvar("sv_cheats"))
			return "needs sv_cheats";

	return "";
};

float(float row) Gfx_Index =
{
	local float cur;
	cur = cvar(Gfx_Cvar(row));
	return Gfx_Nearest(Gfx_Field(Gfx_Def(row), 2, "|"), cur);
};

// What the current value MEANS.  This is the whole point of the menu: the
// numbers are cheap to set and impossible to remember.
string(float row) Gfx_ValueName =
{
	local float i;
	i = Gfx_Index(row);
	if (i < 0)
		return "";
	if (row == 45 && checkbuiltin(latewarp_target))
	if (latewarp_target() > 0)
		return sprintf("Hz - %g (%g FPS)", -cvar("r_latewarp_cap"), latewarp_target());
	return Gfx_Field(Gfx_Field(Gfx_Def(row), 3, "|"), i, ";");
};

// P1423: "(3/6)" -- the value's place in the row's fastest -> fullest list.
string(float row) Gfx_Position =
{
	local float i;
	i = Gfx_Index(row);
	if (i < 0)
		return "";
	return sprintf("(%g/%g)", i + 1, tokenize(Gfx_Field(Gfx_Def(row), 2, "|")));
};

/*
  How a row's value is set (Gfx_SetIndex below).

  localcmd rather than cvar_set: these are engine and plugin cvars with latch
  and shader-flush flags on them, and the console path is the one those flags
  were written for.  It is also the path the user would have taken by hand, so
  the menu cannot behave differently from the thing it is a front end for.

  BUILD 33: `seta`, NOT a bare set, AND THAT IS THE BIGGEST FIX IN THIS BUILD.

  Nineteen of the twenty-one rows this menu shipped with were thrown away every
  time the game closed.  hl2_propdist is the only cvar in the whole hl2_* family
  registered CVAR_ARCHIVE, and default.cfg seeds just two of the rest -- so
  everything you set here reverted to the plugin's compiled-in default on the
  next launch, silently, with the menu cheerfully redrawing the value you did
  not choose.

  Measured rather than assumed: the saved ftesurf.cfg carries 308 archived cvars
  and exactly two of this menu's, `seta r_reflectcube "1"` and
  `seta hl2_propdist "0"`.

  `seta` forces CVAR_ARCHIVE when the command did not come from gamecode
  (cmd.c:4134), and CSQC's localcmd submits at RESTRICT_INSECURE, below
  RESTRICT_SERVER, so the flag is granted.  cfg_save_auto is already 1, so the
  file is written on quit.  This is the same mechanism build 31 used for the
  hud_edit layout cvars, and it is proven on a PLUGIN cvar specifically -- that
  `seta hl2_propdist` line is what it looks like when it works.

  It stays on the console path, so nothing above changes: latch and
  shader-flush flags are still honoured exactly as they were.
*/
// P3038: the entries this PC cannot have, a bit each (Gfx_Dead). They are grey and nothing here picks them.
float(float row) Gfx_RowDead = { return Gfx_Dead(row, Gfx_Needs(row), Gfx_Index(row)); };

/*
  Set the row's value to entry i of its list. localcmd + seta for the reasons above; Gfx_Field splits
  without tokenize, so a caller's argv survives.
*/
void(float row, float i) Gfx_SetIndex =
{
	local string v;

	v = Gfx_Field(Gfx_Field(Gfx_Def(row), 2, "|"), i, " ");
	if (Gfx_Cvar(row) == "" || v == "")
		return;
	if (row >= 38 && cvar_description(Gfx_Cvar(row)) == "")
		return;
	if (Gfx_IsDead(Gfx_RowDead(row), i))
		return;
	if (row >= GFX_LW_FIRST && row <= GFX_LW_LAST)
	{
		if (checkbuiltin(latewarp_option)) latewarp_option(row - GFX_LW_FIRST, stof(v));
		else if (row <= 45 && checkbuiltin(latewarp_set)) latewarp_set(row == 45, stof(v));
		return;
	}
	Gfx_DLSSPicked(row);
	localcmd(sprintf("seta %s %s\n", Gfx_Cvar(row), v));
};

float(float row) Gfx_Count =
{
	return tokenize(Gfx_Field(Gfx_Def(row), 2, "|"));
};

// `gfx_menu cycle <n>`: the next entry, wrapping (the console's old digit behaviour).
void(float row) Gfx_Cycle =
{
	local float i, n;

	i = Gfx_Index(row);
	n = Gfx_Count(row);
	if (i < 0 || n < 1)
		return;
	i = Gfx_StepLive(Gfx_RowDead(row), i, 1, n, TRUE);
	if (i >= 0) Gfx_SetIndex(row, i);
	else print(sprintf("gfx_menu: %s: %s\n", Gfx_Label(row), Gfx_Needs(row)));
};

float(float tab) Gfx_TabCount =
{
	local float n;
	local string s;

	s = Gfx_TabRows(tab);
	n = 0;
	while (Gfx_Field(s, n, " ") != "")
		n = n + 1;
	return n;
};

// The tooltip: what it does, the console command with its current value, every value, and why it may not show.
string(float row) Gfx_Tip =
{
	local string def, cv, vals, names, v, s, why;
	local float i;

	def = Gfx_Def(row);
	cv = Gfx_Field(def, 0, "|");
	vals = Gfx_Field(def, 2, "|");
	names = Gfx_Field(def, 3, "|");
	s = "";
	i = 0;
	v = Gfx_Field(vals, 0, " ");
	while (v != "")
	{
		s = strcat(s, (i > 0) ? ",  " : "", v, " ", Gfx_Field(names, i, ";"));
		i = i + 1;
		v = Gfx_Field(vals, i, " ");
	}
	s = sprintf("%s\n\nConsole:  %s %s\nValues:  %s", Gfx_Field(def, 5, "|"), cv, cvar_string(cv), s);
	if (row == 53) s = strcat(Gfx_DLSSCompareHint(), ". SR stays unchanged.\n", s);
	if (Gfx_NeedsReload(row))
		s = strcat(s, "\n* Applies after Reload map (a fresh map load if it still does not show).");
	v = Gfx_DefaultName(row);
	if (v != "")
		s = strcat(s, "\nDefault:  ", v);
	why = Gfx_Inert(row);
	v = (Gfx_Needs(row) == "") ? Gfx_OptionNote(row) : Gfx_Needs(row);
	if (v != "")
		s = strcat(s, "\n", v, ". This PC: ", strcat(Gfx_ThisPC(), "."));
	else if (why != "")
		s = strcat(s, "\nNot active here: ", why, ".");
	else
	{
		v = Gfx_DLSSStatus(row);
		if (v != "") s = strcat(v, "\n", s);
	}
	return s;
};

float sc_held;                          // cl_scores.qc's (fteqcc merges a repeated global): Tab is down
float gfx_drag, gfx_mx, gfx_my;         // P1566: the title bar is held; the last absolute mouse position
float gfx_drop;                         // the row whose value list is open, 0 none
float gfx_titleh;
vector gfx_pos, gfx_size, gfx_off, gfx_dpos, gfx_dsize;
float gfx_resetarm;             // P2465: Reset all is armed until this cltime; the next press applies it
float gfx_resetshow, gfx_resetn, gfx_resetr;    // its result line until gfx_resetshow
float gfx_resetdiff, gfx_resetat;               // rows off their default, rechecked every 0.25 s
vector gfx_resetpos;                            // the Reset all chip's centre, for `gfx_menu status` and click arms

// A press (Gfx_Input) or `gfx_menu reset`: LateWarp's builtin acts only there.
void() Gfx_Reset =
{
	gfx_resetarm = 0;
	gfx_resetn = Gfx_ResetAll(TRUE);
	gfx_resetr = gfx_resetreload;
	gfx_resetshow = cltime + 6;
	gfx_resetat = 0;
	print(sprintf("graphics reset: %g setting%s back to default%s\n", gfx_resetn, gfx_resetn == 1 ? "" : "s",
	              gfx_resetr ? sprintf(", %g apply after Reload map", gfx_resetr) : ""));
};

void() Gfx_Close =
{
	ui_gfx_open = FALSE;
	gfx_drag = gfx_drop = 0;
	UI_CursorRelease(UIC_GFX);
	sui_reset_actions();
	sui_tooltip_reset();
};

// Over a replay is allowed: Watch_Draw hides its chrome while another cursor claim is held, so this
// bracket is the frame's last and owns the clicks.
float() Gfx_OthersHeld =
{
	local float held;

	held = UI_CursorHeld();
	if (held & UIC_WATCH) held = held - UIC_WATCH;
	if (held & UIC_GFX) held = held - UIC_GFX;
	return held || rec_sb_open;
};

void() Gfx_Open =
{
	if (Gfx_OthersHeld())
	{
		print("gfx_menu: close the other panel first\n");
		return;
	}
	ui_gfx_open = TRUE;
	gfx_drag = gfx_drop = 0;
	sui_reset_actions();
	UI_CursorClaim(UIC_GFX);
};

// Keep the local hit handling, with the same corner limit as the other actions.
float(string id, vector pos, vector sz, float rad, string label, float tsz, float on, float live) Gfx_Chip =
{
	local float hot, tw;

	rad = min(rad, UK_ControlRadius(sz_y));
	sui_action_element(pos, sz, id, sui_noop);
	hot = (live && sui_is_hovered(id));
	if (hot)
		sui_style_box(pos, sz, rad, on ? SUI_THEME_SELECTED : SUI_THEME_HOVER, SUI_THEME_EDGE_HI, 1);
	else
		sui_roundbox(pos, sz, rad, on ? SUI_THEME_SELECTED : SUI_THEME_CHIP, live ? 1 : 0.5);
	tw = stringwidth(label, TRUE, [tsz, tsz]);
	sui_text([pos_x + (sz_x - tw) * 0.5, pos_y + (sz_y - tsz) * 0.5], [tsz, tsz], label,
	         on ? SUI_THEME_ACCENT : (hot ? SUI_THEME_TEXT : SUI_THEME_DIM), live ? 1 : 0.35, 0);
	return live && sui_is_clicked(id);
};

// P2675: draw here, act on the original press in Gfx_Input (like LateWarp).
void(vector pos, float tsz, float bh, float sc) Gfx_RendererRow =
{
	local float active, pending, pick, live;
	local vector colour;
	local string note;
	active = video_renderer(0);
	pending = video_renderer(-1);
	pick = pending > 0 ? pending : active;
	live = pending >= 0;
	sui_text(pos + [0, (bh - tsz) * 0.5, 0], [tsz, tsz], "Renderer", SUI_THEME_TEXT, 1, 0);
	pos_x += 9 * tsz;
	Gfx_Chip("gfx_renderer_gl", pos, [tsz * 6, bh], tsz * 0.5, "OpenGL", tsz, pick == GFX_GL, live);
	sui_tooltip_for("gfx_renderer_gl", "OpenGL (vid_renderer gl). Restart video to switch.", sc);
	pos_x += 6.25 * tsz;
	Gfx_Chip("gfx_renderer_vk", pos, [tsz * 6, bh], tsz * 0.5, "Vulkan", tsz, pick == GFX_VK, live);
	sui_tooltip_for("gfx_renderer_vk", "Vulkan (vid_renderer vk). Required for DLSS. Restart video to switch.", sc);
	pos_x += 6.75 * tsz;
	Gfx_Chip("gfx_vid_restart", pos, [tsz * 9, bh], tsz * 0.5, "Restart video", tsz, (pending > 0 && pending != active) || Gfx_SmoothPending(), TRUE);
	sui_tooltip_for("gfx_vid_restart", GFX_RESTART_TIP, sc);
	pos_x += 9.5 * tsz;
	colour = SUI_THEME_MUTED;
	if (pending && pending != active) colour = SUI_THEME_FOCUS;
	note = pending < 0 ? "Vulkan forced" : Gfx_RendererHint(active, pending);
	sui_text(pos + [0, bh * 0.5 - tsz * 0.36, 0], [tsz * 0.72, tsz * 0.72], note, colour, 1, 0);
};

void(vector scr) Gfx_Draw =
{
	local float dead, sc, tsz, ttl, hint, pad, rh, bh, bw, tw, lw, vw, n, i, k, row, idx, cnt, maxrows, th, fh, gap, pw;
	local float dropseen, a, fs, legacy, w;
	local vector pos, size, at, x0, vc, dv, glyph;
	local string rows, label, val, why, rid, pid, vid, nid;

	if (!ui_gfx_open)
		return;
	if (Gfx_OthersHeld())
	{
		Gfx_Close();
		return;
	}
	if (sc_held)
		return;                         // the held board's bracket draws later and owns the clicks
	if (ui_gfx_page < 0 || ui_gfx_page >= GFX_TABS)
		ui_gfx_page = 0;

	maxrows = 0;
	for (i = 0; i < GFX_TABS; i = i + 1)
		maxrows = max(maxrows, Gfx_TabCount(i) + (i == 0 && checkbuiltin(video_renderer)));

	Font_Set(ui_font_ui);
	sc = max(0.5, ui_cv_scale);
	while (sc > 0.5 && (Font_Px(8 * sc) * 52 > scr_x - 12 || Font_Px(8 * sc) * (maxrows * 2.3 + 11) > scr_y - 12))
		sc = max(0.5, sc - 0.5);
	tsz = Font_Px(8 * sc); ttl = Font_Px(11 * sc); hint = Font_Px(6.5 * sc);
	pad = tsz;
	rh = ceil(tsz * 2.3);                       // a setting row
	bh = rh - ceil(tsz * 0.5);                  // its buttons
	bw = ceil(bh * 1.25);
	tw = tsz * 10;                              // the tab column
	lw = tsz * 9;                               // a row's label
	vw = tsz * 11;                              // its value
	gap = ceil(tsz * 0.3);
	th = pad * 0.8 + ttl + hint * 1.5 + pad * 0.7;
	fh = pad * 0.6 + rh + hint * 1.6;
	size = [tsz * 52, th + max(maxrows * rh, GFX_TABS * (rh + gap)) + pad + fh, 0];
	gfx_titleh = th - pad * 0.5;

	pos = [cvar("hud_gfx_x") * scr_x, cvar("hud_gfx_y") * scr_y, 0];
	if (gfx_drag)
		pos = [gfx_mx, gfx_my, 0] - gfx_off;
	pos_x = bound(4, pos_x, max(4, scr_x - size_x - 4));
	pos_y = bound(4, pos_y, max(4, scr_y - size_y - 4));
	if (gfx_drag)
	{
		cvar_set("hud_gfx_x", ftos(pos_x / scr_x));
		cvar_set("hud_gfx_y", ftos(pos_y / scr_y));
	}
	gfx_pos = pos; gfx_size = size;

	sui_begin(scr_x, scr_y);
	sui_style_panel(pos, size, ceil(pad * 0.75), 0.97);
	sui_text(pos + [pad, pad * 0.8, 0], [ttl, ttl], "Graphics", SUI_THEME_TEXT, 1, 0);
	sui_text(pos + [pad, pad * 0.8 + ttl + hint * 0.4, 0], [hint, hint],
	         "Source renderer settings.  Hover a setting for what it does and its console command.  Drag here to move.",
	         SUI_THEME_MUTED, 1, 0);
	if (Gfx_Chip("gfx_close", pos + [size_x - pad - bh, pad * 0.7, 0], [bh, bh, 0], bh * 0.5, "X", tsz, FALSE, TRUE))
	{
		Gfx_Close(); sui_end(); Font_Reset(); return;
	}
	sui_tooltip_for("gfx_close", "Close (Esc, or the gfx_menu key again).", sc);
	drawfill(pos + [pad * 0.5, th - pad * 0.4, 0], [size_x - pad, 1, 0], SUI_THEME_EDGE_HI, 0.6, 0);

	// Tabs, down the left.
	at = pos + [pad, th, 0];
	for (i = 0; i < GFX_TABS; i = i + 1)
	{
		// Match the other tabs visually but keep the graphics panel's press timing.
		UK_Seg(sprintf("gfx_tab%g", i), at + [0, i * (rh + gap), 0], [tw, rh, 0], Gfx_TabName(i), tsz, i == ui_gfx_page);
		if (sui_is_clicked(sprintf("gfx_tab%g", i)))
		{
			ui_gfx_page = i;
			gfx_drop = 0;
		}
	}
	drawfill(pos + [pad * 1.5 + tw, th, 0], [1, max(maxrows * rh, GFX_TABS * (rh + gap)), 0], SUI_THEME_EDGE_HI, 0.4, 0);

	// The tab's settings: label, < value >, where the value sits fastest -> fullest, and why it may do nothing.
	x0 = pos + [pad * 2 + tw, th, 0];
	if (ui_gfx_page == 0 && checkbuiltin(video_renderer))
	{
		Gfx_RendererRow(x0 + [0, (rh - bh) * 0.5, 0], tsz, bh, sc);
		x0_y += rh;
	}
	rows = Gfx_TabRows(ui_gfx_page);
	dropseen = FALSE;
	k = 0;
	row = stof(Gfx_Field(rows, 0, " "));
	while (row >= 1)
	{
		at = x0 + [0, k * rh, 0];
		rid = sprintf("gfx_r%g", row);
		pid = sprintf("gfx_p%g", row);
		vid = sprintf("gfx_v%g", row);
		nid = sprintf("gfx_n%g", row);

		sui_action_element(at, [size_x - (at_x - pos_x) - pad, rh, 0], rid, sui_noop);
		if (sui_hover_index(rid) >= 0 || gfx_drop == row)
			sui_roundbox(at + [-gap, 0, 0], [size_x - (at_x - pos_x) - pad + gap * 2, rh, 0], tsz * 0.5, SUI_THEME_WELL, 0.8);
		else if (k & 1)
			sui_roundbox(at + [-gap, 0, 0], [size_x - (at_x - pos_x) - pad + gap * 2, rh, 0], tsz * 0.5, SUI_THEME_WELL, 0.3);

		why = Gfx_Inert(row);
		a = (why != "") ? 0.55 : 1;
		label = Gfx_Label(row);
		sui_text(at + [0, (rh - tsz) * 0.5, 0], [tsz, tsz], label, Gfx_LabelColour(row), a, 0);
		if (Gfx_NeedsReload(row))
			sui_text(at + [stringwidth(label, TRUE, [tsz, tsz]) + tsz * 0.3, (rh - tsz) * 0.5, 0], [tsz, tsz], "*",
			         SUI_THEME_FOCUS, a, 0);
		// P2465: off its default (the tooltip says what that is)
		val = Gfx_DefaultValue(row);
		if (val != "" && stof(cvar_string(Gfx_Cvar(row))) != stof(val))
			sui_roundbox(at + [lw - tsz * 0.9, (rh - tsz * 0.4) * 0.5, 0], [tsz * 0.4, tsz * 0.4, 0], tsz * 0.2, SUI_THEME_ACCENT, a);

		idx = Gfx_Index(row);
		cnt = Gfx_Count(row);
		at_x = at_x + lw;
		at_y = at_y + (rh - bh) * 0.5;
		dead = Gfx_RowDead(row);
		i = (idx > 0) ? Gfx_StepLive(dead, idx, -1, cnt, FALSE) : -1;
		if (Gfx_Chip(pid, at, [bw, bh, 0], bh * 0.5, "<", tsz, FALSE, i >= 0))
			Gfx_SetIndex(row, i);
		dv = at + [bw + gap, 0, 0];
		val = Gfx_ValueName(row);
		// a list with nothing left to pick does not open
		w = (dead == 0) || (Gfx_StepLive(dead, idx, 1, cnt, TRUE) >= 0);
		if (!w && gfx_drop == row) gfx_drop = 0;
		if (Gfx_Chip(vid, dv, [vw, bh, 0], tsz * 0.5, "", tsz, gfx_drop == row, w))
			gfx_drop = (gfx_drop == row) ? 0 : row;
		vc = SUI_THEME_TEXT;
		if (val == "On")  vc = SUI_THEME_GOOD;
		if (val == "Off") vc = SUI_THEME_DIM;
		if (why != "")    vc = SUI_THEME_MUTED;
		// Too wide for the chip ("Budget (no captures)"): drop the bracket (the list and tip keep it), then step down
		// the native pixel ladder; a free scale resamples the glyphs.
		if (stringwidth(val, TRUE, [tsz, tsz]) > vw - hint * 3.2)
		{
			i = strstrofs(val, " (");
			if (i > 0)
				val = substring(val, 0, i);
		}
		if (stringwidth(val, TRUE, [tsz, tsz]) <= vw - hint * 3.2)
			sui_text(dv + [(vw - hint * 1.2 - stringwidth(val, TRUE, [tsz, tsz])) * 0.5, (bh - tsz) * 0.5, 0], [tsz, tsz], val, vc, 1, 0);
		else
		{
			fs = tsz;
			legacy = drawfont; drawfont = Font_NativeSlot(legacy);
			glyph = sui_native_text_size(fs);
			while (fs > 4 && stringwidth(val, TRUE, glyph) > vw - hint * 3.2)
			{
				fs = fs - 1;
				glyph = sui_native_text_size(fs);
			}
			w = stringwidth(val, TRUE, glyph);
			drawfont = legacy;
			sui_native_text(dv + [(vw - hint * 1.2 - w) * 0.5, (bh - glyph_y) * 0.5, 0], val, fs, vc, 1);
		}
		sui_text(dv + [vw - hint * 1.4, (bh - hint) * 0.5, 0], [hint, hint], "v", SUI_THEME_MUTED, 1, 0);
		if (gfx_drop == row)
		{
			dropseen = TRUE;
			gfx_dpos = dv + [-bw - gap, bh + 3, 0];       // the list spans < value >
		}
		i = (idx >= 0) ? Gfx_StepLive(dead, idx, 1, cnt, FALSE) : -1;
		if (Gfx_Chip(nid, dv + [vw + gap, 0, 0], [bw, bh, 0], bh * 0.5, ">", tsz, FALSE, i >= 0))
			Gfx_SetIndex(row, i);

		at_x = dv_x + vw + gap + bw + tsz;
		if (why != "")
			sui_text([at_x, at_y + (bh - hint) * 0.5], [hint, hint], UK_Fit(why, pos_x + size_x - pad - at_x, hint), SUI_THEME_MUTED, 1, 0);
		else if ((val = Gfx_DLSSStatus(row)) != "")
			sui_text([at_x, at_y + (bh - hint) * 0.5], [hint, hint],
			         UK_Fit(row == 53 ? Gfx_NRShown(val) : val, pos_x + size_x - pad - at_x, hint), SUI_THEME_DIM, 1, 0);
		else if (idx >= 0 && row != 38 && row != 40)
		{
			pw = ceil(tsz * 0.6);
			for (i = 0; i < cnt; i = i + 1)
				sui_roundbox([at_x + i * (pw + gap), at_y + (bh - pw) * 0.5], [pw, pw, 0], pw * 0.3,
				             (i <= idx) ? SUI_THEME_ACCENT : SUI_THEME_EDGE_HI, (i == idx) ? 1 : 0.55);
			sui_text([at_x + cnt * (pw + gap) + gap, at_y + (bh - hint) * 0.5], [hint, hint],
			         sprintf("%g/%g", idx + 1, cnt), SUI_THEME_MUTED, 1, 0);
		}

		if (sui_is_hovered(rid) || sui_is_hovered(pid) || sui_is_hovered(vid) || sui_is_hovered(nid))
		{
			val = Gfx_Tip(row);
			sui_tooltip_for(rid, val, sc);
			sui_tooltip_for(pid, val, sc);
			sui_tooltip_for(vid, val, sc);
			sui_tooltip_for(nid, val, sc);
		}
		k = k + 1;
		row = stof(Gfx_Field(rows, k, " "));
	}
	if (!dropseen)
		gfx_drop = 0;
	if (ui_gfx_page == GFX_LW_TAB)
	{
		at = x0 + [0, rh * Gfx_TabCount(GFX_LW_TAB) + pad * 0.5, 0];
		val = "Late look reads the mouse just before each frame goes out.";
		if (cvar("r_latewarp") == 2)
		{
			val = "Presenter needs Linux with Wayland. Elsewhere it is Late look.";
			if (checkbuiltin(latewarp_target))
			if (latewarp_target() >= 0)
			{
				val = "Presenter active: updates the view between rendered frames.";
				if (latewarp_target() > 0) val = sprintf("Adaptive Sync detected: presenter ceiling %g FPS.", latewarp_target());
				else if (cvar("r_latewarp_cap") < 0) val = "No Adaptive Sync rate detected. Automatic cap is inactive.";
			}
		}
		if (!Milk_Supported())
		{
			if (!Gfx_LateWarpRuns()) val = "LateWarp requires OpenGL.";
			else if (cvar("r_latewarp") == 2 && !Gfx_LateWarpVkPresenter()) val = "Presenter needs OpenGL. Vulkan uses Late look.";
		}
		sui_text(at, [hint, hint], val, SUI_THEME_ACCENT, 1, 0);
		if (Milk_Supported())
		sui_text(at + [0, hint * 1.5, 0], [hint, hint], "Try Overscan if the edges stretch during quick turns.", SUI_THEME_MUTED, 1, 0);
		// P2693: Smooth Motion's restart, where the setting is (the renderer row's own button is on another tab).
		if (Gfx_SmoothPending() && checkbuiltin(video_renderer))
		{
			Gfx_Chip("gfx_vid_restart", at + [0, hint * 3.4, 0], [tsz * 9, bh, 0], tsz * 0.5, "Restart video", tsz, TRUE, TRUE);
			sui_tooltip_for("gfx_vid_restart", GFX_RESTART_TIP, sc);
		}
	}

	// Footer: what * means, the cfg_save_auto trap, Reload map and Close.
	at = pos + [pad, size_y - fh, 0];
	drawfill(at + [-pad * 0.5, -pad * 0.4, 0], [size_x - pad, 1, 0], SUI_THEME_EDGE_HI, 0.6, 0);
	if (Gfx_Chip("gfx_retry", at + [size_x - pad * 2 - tsz * 16 - gap, 0, 0], [tsz * 9, rh, 0], rh * 0.5,
	             "Reload map", tsz, FALSE, TRUE))
	{
		Gfx_Close(); sui_end(); Font_Reset();
		localcmd("retry\n");
		return;
	}
	sui_tooltip_for("gfx_retry", "Console:  retry\nReloads the map you are hosting, or reconnects to a server. "
	                "It can reuse cached map data, so a * setting that still does not show needs the map loaded fresh.", sc);
	if (cltime >= gfx_resetat || cltime < gfx_resetat - 1)
	{
		gfx_resetdiff = Gfx_ResetAll(FALSE);
		gfx_resetat = cltime + 0.25;
	}
	if (cltime >= gfx_resetarm || !gfx_resetdiff)
		gfx_resetarm = 0;
	// Applied in Gfx_Input on the press: this only draws it.
	gfx_resetpos = at + [size_x - pad * 2 - tsz * 20.5 - gap * 2, rh * 0.5, 0];
	Gfx_Chip("gfx_reset", at + [size_x - pad * 2 - tsz * 25 - gap * 2, 0, 0], [tsz * 9, rh, 0], rh * 0.5,
	         gfx_resetarm ? "Confirm reset" : "Reset all", tsz, gfx_resetarm != 0, gfx_resetdiff > 0);
	sui_tooltip_for("gfx_reset", gfx_resetdiff ?
		sprintf("Console:  gfx_menu reset\nPuts every setting on every tab back to what a fresh install starts with. "
		        "%g differ now (marked with a dot; gfx_menu defaults lists them). Click twice to confirm.", gfx_resetdiff) :
		"Console:  gfx_menu reset\nEvery setting here is already at its default.", sc);
	if (Gfx_Chip("gfx_done", at + [size_x - pad * 2 - tsz * 7, 0, 0], [tsz * 7, rh, 0], rh * 0.5, "Close", tsz, FALSE, TRUE))
	{
		Gfx_Close(); sui_end(); Font_Reset(); return;
	}
	if (cltime < gfx_resetshow && cltime > gfx_resetshow - 7)
	{
		sui_text(at + [0, (rh - hint) * 0.5 - hint * 0.6, 0], [hint, hint],
		         sprintf("%g setting%s back to default.", gfx_resetn, gfx_resetn == 1 ? "" : "s"), SUI_THEME_GOOD, 1, 0);
		if (gfx_resetr)
			sui_text(at + [0, (rh - hint) * 0.5 + hint * 0.7, 0], [hint, hint],
			         sprintf("%g apply after Reload map.", gfx_resetr), SUI_THEME_FOCUS, 1, 0);
	}
	else
	{
		sui_text(at + [0, (rh - hint) * 0.5 - hint * 0.6, 0], [hint, hint], "*", SUI_THEME_FOCUS, 1, 0);
		sui_text(at + [hint * 0.9, (rh - hint) * 0.5 - hint * 0.6, 0], [hint, hint],
		         "applies after Reload map", SUI_THEME_MUTED, 1, 0);
		if (cvar("cfg_save_auto"))
			sui_text(at + [hint * 0.9, (rh - hint) * 0.5 + hint * 0.7, 0], [hint, hint],
			         "settings save on quit", SUI_THEME_MUTED, 1, 0);
	}
	if (!cvar("cfg_save_auto"))
		sui_text(at + [0, rh + hint * 0.4, 0], [hint, hint],
		         "cfg_save_auto is 0: changes here will not survive a quit (seta cfg_save_auto 1, or cfg_save).",
		         SUI_THEME_BAD, 1, 0);

	// The open value list, last so it owns the hit-tests over the rows it covers.
	if (gfx_drop)
	{
		n = Gfx_Count(gfx_drop);
		idx = Gfx_Index(gfx_drop);
		gfx_dsize = [vw + (bw + gap) * 2, n * (bh + 2) + pad * 0.6, 0];
		gfx_dpos_y = bound(4, gfx_dpos_y, max(4, scr_y - gfx_dsize_y - 4));
		sui_style_panel(gfx_dpos, gfx_dsize, ceil(pad * 0.5), 1);
		rows = Gfx_Def(gfx_drop);
		dead = Gfx_RowDead(gfx_drop);
		for (i = 0; i < n; i = i + 1)
		{
			at = gfx_dpos + [pad * 0.3, pad * 0.3 + i * (bh + 2), 0];
			if (Gfx_Chip(sprintf("gfx_o%g", i), at, [gfx_dsize_x - pad * 0.6, bh, 0], bh * 0.5,
			             Gfx_Field(Gfx_Field(rows, 3, "|"), i, ";"), tsz, i == idx, !Gfx_IsDead(dead, i)))
			{
				Gfx_SetIndex(gfx_drop, i);
				gfx_drop = 0;
				break;
			}
			val = Gfx_Field(Gfx_Field(rows, 2, "|"), i, " ");
			sui_text(at + [gfx_dsize_x - pad * 0.6 - stringwidth(val, TRUE, [hint, hint]) - hint, (bh - hint) * 0.5, 0], [hint, hint],
			         val, SUI_THEME_MUTED, 1, 0);
		}
	}
	sui_end();
	Font_Reset();
};

// Player-only settings must act during the device press (or a local console command), not a later draw.
float(string hit) Gfx_LateWarpPress =
{
	local float row, idx, prev;

	if (gfx_drop >= GFX_LW_FIRST && gfx_drop <= GFX_LW_LAST)
	{
		for (idx = 0; idx < Gfx_Count(gfx_drop); idx = idx + 1)
		if (!strcmp(hit, sprintf("gfx_o%g", idx)))
		{
			Gfx_SetIndex(gfx_drop, idx);
			gfx_drop = 0;
			return TRUE;
		}
	}
	for (row = GFX_LW_FIRST; row <= GFX_LW_LAST; row = row + 1)
	{
		prev = !strcmp(hit, sprintf("gfx_p%g", row));
		if (prev || !strcmp(hit, sprintf("gfx_n%g", row)))
		{
			idx = Gfx_StepLive(Gfx_RowDead(row), Gfx_Index(row), prev ? -1 : 1, Gfx_Count(row), FALSE);
			if (idx >= 0) Gfx_SetIndex(row, idx);
			return TRUE;
		}
	}
	return FALSE;
};

float(float evtype, float scanx, float chary, float devid) Gfx_Input =
{
	if (!ui_gfx_open || sc_held)
		return FALSE;
	if (evtype == IE_KEYDOWN && scanx == K_ESCAPE)
	{
		if (gfx_drop)
			gfx_drop = 0;
		else
			Gfx_Close();
		return TRUE;
	}
	if (evtype == IE_MOUSEABS)
	{
		gfx_mx = scanx; gfx_my = chary;
		sui_input_event(evtype, scanx, chary, devid);
		return TRUE;
	}
	if (scanx == K_MOUSE1)
	{
		if (evtype == IE_KEYUP && gfx_drag)
		{
			gfx_drag = FALSE;
			return TRUE;
		}
		// A press outside the open list closes it and still lands where it was aimed, except on the
		// list's own value box, whose click would open it again.
		if (evtype == IE_KEYDOWN && gfx_drop)
		if (gfx_mx < gfx_dpos_x || gfx_mx >= gfx_dpos_x + gfx_dsize_x || gfx_my < gfx_dpos_y || gfx_my >= gfx_dpos_y + gfx_dsize_y)
		{
			_sui_mouse_move(_cursor_position, FALSE);
			if (_hover_action_count > 0)
			if (_hover_actions[0] == sprintf("gfx_v%g", gfx_drop))
			{
				gfx_drop = 0;
				return TRUE;
			}
			gfx_drop = 0;
		}
		if (evtype == IE_KEYDOWN)
		if (gfx_mx >= gfx_pos_x && gfx_mx < gfx_pos_x + gfx_size_x - gfx_titleh * 1.2)
		if (gfx_my >= gfx_pos_y && gfx_my < gfx_pos_y + gfx_titleh)
		{
			gfx_drag = TRUE;
			gfx_off = [gfx_mx, gfx_my, 0] - gfx_pos;
			return TRUE;
		}
	}
	if (scanx == K_MOUSE1 || scanx == K_MOUSE2)
	{
		if (evtype == IE_KEYDOWN)
		{
			_sui_mouse_move(_cursor_position, FALSE);
			if (scanx == K_MOUSE1 && _hover_action_count > 0)
			{
				if (ui_gfx_page == 0 && checkbuiltin(video_renderer))
				{
					if (_hover_actions[0] == "gfx_renderer_gl") { video_renderer(GFX_GL); return TRUE; }
					if (_hover_actions[0] == "gfx_renderer_vk") { video_renderer(GFX_VK); return TRUE; }
				}
				if (_hover_actions[0] == "gfx_vid_restart") { video_renderer(GFX_RESTART); return TRUE; }
				if (Gfx_LateWarpPress(_hover_actions[0])) return TRUE;
				// P2465: the first press arms Reset all, a second within 3 s applies it.
				if (_hover_actions[0] == "gfx_reset" && gfx_resetdiff)
				{
					if (gfx_resetarm && cltime < gfx_resetarm) Gfx_Reset();
					else gfx_resetarm = cltime + 3;
					return TRUE;
				}
			}
		}
		sui_input_event(evtype, scanx, chary, devid);
		return TRUE;
	}
	// Over the panel the wheel is the panel's: surfers bind it to +jump.
	if (scanx == K_MWHEELUP || scanx == K_MWHEELDOWN)
	if (gfx_mx >= gfx_pos_x && gfx_mx < gfx_pos_x + gfx_size_x && gfx_my >= gfx_pos_y && gfx_my < gfx_pos_y + gfx_size_y)
		return TRUE;
	return FALSE;
};

/*
  THE CONSOLE HANDLE (build 33; P1566 tabs).

      gfx_menu             toggle the panel
      gfx_menu open|close
      hud_gfx latewarp     open the LateWarp tab directly
      gfx_menu page <n>    show tab n (1-based); `tab` is the same
      gfx_menu cycle <n>   step row n to its next value, wrapping
      gfx_menu status [n]  print every row (or row n): value, position, latch mark, why it is inert
      gfx_menu resetpos    put the panel back where it starts
      gfx_menu reset       P2465: every setting back to its default (Reset all, without the confirm)
      gfx_menu defaults    P2465: list the settings that differ from their defaults
      gfx_menu move|press|release|click <x> <y>
                           arms: the pointer at pixel x y through Gfx_Input (three moves first: sui's cursor
                           wakes after ~10 px of motion); prints what is under it
*/
float() Gfx_Console =
{
	local float i, n, t, k, hits, x, y;
	local string inert, a1, a2, a3;

	// Read the arguments before anything below tokenizes (Gfx_Index, Gfx_Count).
	a1 = argv(1);
	a2 = argv(2);
	a3 = argv(3);
	Gfx_WaterSupport();
	if (a1 == "move" || a1 == "press" || a1 == "release" || a1 == "click")
	{
		x = stof(a2);
		y = stof(a3);
		for (i = 3; i >= 0; i = i - 1)
			Gfx_Input(IE_MOUSEABS, x - i * 6, y - i * 4, 0);
		if (a1 == "press" || a1 == "click")
			Gfx_Input(IE_KEYDOWN, K_MOUSE1, 0, 0);
		if (a1 == "release" || a1 == "click")
			Gfx_Input(IE_KEYUP, K_MOUSE1, 0, 0);
		print(sprintf("gfx_menu %s %g %g: ", a1, x, y),
		      sprintf("open %g tab %g drop %g drag %g under %s\n", ui_gfx_open, ui_gfx_page + 1, gfx_drop, gfx_drag,
		              (_hover_action_count > 0) ? _hover_actions[0] : "-"));
		return TRUE;
	}
	if (a1 == "page" || a1 == "tab" || a1 == "latewarp")
	{
		n = (a1 == "latewarp") ? GFX_LW_TAB : stof(a2) - 1;
		if (n < 0 || n >= GFX_TABS)
		{
			print(sprintf("gfx_menu %s: 1..%g\n", a1, GFX_TABS));
			return TRUE;
		}
		ui_gfx_page = n;
		gfx_drop = 0;
		if (!ui_gfx_open)
			Gfx_Open();
		return TRUE;
	}

	if (a1 == "cycle")
	{
		n = stof(a2);
		if (n < 1 || n > GFX_ROWS)
		{
			print(sprintf("gfx_menu cycle: 1..%g\n", GFX_ROWS));
			return TRUE;
		}
		Gfx_Cycle(n);
		// The set is deferred (localcmd): read it back from the far side of the queue (build 32's ghost speed trap).
		localcmd(sprintf("gfx_menu status %g\n", n));
		return TRUE;
	}

	if (a1 == "status")
	{
		if (a2 != "")
		{
			i = stof(a2);
			n = i;
		}
		else
		{
			i = 1;
			n = GFX_ROWS;
			print(sprintf("^5gfx_menu^7  %g settings in %g tabs  (tab %g shown, open %g)  panel %v size %v\n",
			              GFX_ROWS, GFX_TABS, ui_gfx_page + 1, ui_gfx_open, gfx_pos, gfx_size),
			      sprintf("  reset chip at %v, %g off default\n", gfx_resetpos, gfx_resetdiff));
			for (t = 0; t < GFX_TABS; t = t + 1)
				print(sprintf("  tab %g %-16s rows %s\n", t + 1, Gfx_TabName(t), Gfx_TabRows(t)));
			// Every row on exactly one tab (19 and 20 only where cheats are on).
			for (k = 1; k <= GFX_ROWS; k = k + 1)
			{
				hits = 0;
				for (t = 0; t < GFX_TABS; t = t + 1)
					if (strstrofs(strcat(" ", Gfx_TabRows(t), " "), sprintf(" %g ", k), 0) >= 0)
						hits = hits + 1;
				if (hits != 1)
				if (!(hits == 0 && (k == 19 || k == 20) && !Gfx_Cheats()))
					print(sprintf("  ^1row %g is on %g tabs^7\n", k, hits));
			}

			// Build 33: seta only reaches ftesurf.cfg if something writes it; a saved 0 here keeps itself alive.
			if (!cvar("cfg_save_auto"))
				print("  ^1cfg_save_auto is 0^7 -- changes here will NOT survive a quit."
				      "  `seta cfg_save_auto 1` once, or `cfg_save` each time.\n");
		}

		for (; i <= n; i = i + 1)
		{
			inert = Gfx_Inert(i);
			print(sprintf("  %2g %-21s %-14s %-24s %-6s %s%s\n",
			              i, Gfx_Cvar(i), Gfx_Label(i), Gfx_ValueName(i), Gfx_Position(i),
			              Gfx_NeedsReload(i) ? "^3*needs rebuild/map load^7 " : "",
			              (inert != "") ? sprintf("^1inert^7: %s", inert) : ""));
		}
		return TRUE;
	}

	if (a1 == "open")
	{
		if (!ui_gfx_open)
			Gfx_Open();
		return TRUE;
	}
	if (a1 == "close")
	{
		if (ui_gfx_open)
			Gfx_Close();
		return TRUE;
	}
	if (a1 == "reset")
	{
		Gfx_Reset();
		return TRUE;
	}
	if (a1 == "preset")         // P2726
	{
		n = Gfx_PresetFrom(a2);
		if (!n)
		{
			n = Gfx_PresetNow();
			print(sprintf("gfx_menu preset: now %s. Use: gfx_menu preset low|medium|high\n", n ? Gfx_PresetName(n) : "your own mix"));
			return TRUE;
		}
		print(sprintf("graphics: %s, %g settings changed\n", Gfx_PresetName(n), Gfx_Preset(n, TRUE)));
		return TRUE;
	}
	if (a1 == "defaults")
	{
		n = 0;
		for (i = 1; i <= GFX_ROWS; i = i + 1)
		{
			inert = Gfx_DefaultValue(i);
			if (inert == "" || stof(cvar_string(Gfx_Cvar(i))) == stof(inert))
				continue;
			print(sprintf("  %2g %-21s %-14s now %-24s default %s\n", i, Gfx_Cvar(i), Gfx_Label(i), Gfx_ValueName(i), Gfx_DefaultName(i)));
			n = n + 1;
		}
		print(sprintf("gfx_menu defaults: %g setting%s differ%s\n", n, n == 1 ? "" : "s", n == 1 ? "s" : ""));
		return TRUE;
	}
	if (a1 == "resetpos")
	{
		cvar_set("hud_gfx_x", "0.0333");
		cvar_set("hud_gfx_y", "0.338");
		return TRUE;
	}
	if (a1 != "")
	{
		print("gfx_menu [open | close | page|tab <n> | cycle <n> | status [n] | preset <name> | reset | defaults | resetpos | move|press|release|click <x> <y>]\n");
		return TRUE;
	}

	if (ui_gfx_open)
		Gfx_Close();
	else
		Gfx_Open();
	return TRUE;
};
