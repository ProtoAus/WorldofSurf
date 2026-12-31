#include "../shared/sh_gfx.qc"

#define MSET_GFX_PRIVATE 4   // CVAR_TYPEFLAG_PRIVATE
#define MSET_GFX_DESC    16  // CVAR_TYPEFLAG_HASDESCRIPTION

// Missing vbsp_* switches belong to CSQC and all default to On. Engine/plugin rows
// must already exist: never create a stand-in for a missing renderer feature.
// P3038: first what the PC lacks (Gfx_Needs), then what the engine or a server's lock does.
string(float row, string cv, float flags) MSet_GfxLock =
{
	if (!flags && strncmp(cv, "vbsp_", 5)) return (row == 54 && Gfx_OnWindows()) ? Gfx_Needs(row) : "Unavailable";
	if (flags & MSET_READONLY) return (row == 61) ? Gfx_Needs(row) : "Locked";
	if (row >= 38 || row == 35 || row == 37)
	if (!(flags & MSET_GFX_DESC)) return "Needs newer engine";
	if (row >= GFX_LW_FIRST && row <= GFX_LW_LAST)
	{
		if (!checkbuiltin(latewarp_option) || !checkbuiltin(latewarp_target)) return "Needs newer engine";
		if (!Gfx_LateWarpRuns()) return "Needs OpenGL";
	}
	else if (flags & MSET_GFX_PRIVATE) return "Locked";
	return Gfx_Needs(row);
};

// Dependencies are hints, not locks: like gfx_menu, let players set up the next map.
string(float row) MSet_GfxHint =
{
	local float mode;
	if (row == 5 || row == 6)
	{
		if (MSet_RagValue("hl2_water", -1) != 3 && MSet_RagValue("hl2_refract", -1) != 2) return "Needs dithered water or glass";
		if (row == 5 && MSet_RagValue("hl2_dither_force", 0) > 0) return "Set by Dither level";
	}
	if (row == 39 || row == 40)
	if (!MSet_RagValue("r_shadows_active", MSet_RagValue("r_shadows", 0) == 2)) return "Needs shadow maps";
	if (row == 32) return Gfx_DLSSStatus(row);
	if (row == 43)
	{
		if (!Gfx_UpscaleRuns()) return "Needs Render scale below 1x";
		return Gfx_DLSSStatus(row);
	}
	if (row == 50 && !MSet_RagValue("r_postprocess", 1)) return "Needs Post-process";
	if (row == 56 && MSet_RagValue("vk_scene_10bit", 1)) return Gfx_SceneDepthForced();
	if (row >= 58 && row <= 60) return Gfx_HDRNote(row);
	if (row == 51 || row == 53 || row == 54 || row == 57)
	{
		return Gfx_DLSSStatus(row);
	}
	if (row > GFX_LW_FIRST && row <= GFX_LW_LAST)
	{
		mode = MSet_RagValue("r_latewarp", 0);
		if (row == 49) return mode ? "" : "Enable LateWarp first";
		if (mode != 2) return "Presenter only";
		if ((row == 47 || row == 48) && !Milk_Supported()) return "OpenGL only";	// P2700
		if (latewarp_target() < 0) return "Presenter inactive";
		if (row == 45 && cvar("r_latewarp_cap") < 0 && !latewarp_target()) return "No adaptive cap";
		if (row == 46 && latewarp_target() > 0) return "Adaptive pacing";
	}
	if (row == 52 && !Milk_Supported() && MSet_RagValue("r_latewarp", 0) == 2 && Gfx_LateWarpVkPresenter())	// P2700
	if (checkbuiltin(latewarp_target))
	if (latewarp_target() >= 0)
		return "Off with Presenter";
	return "";
};

// 'set' marks even an engine cvar user-created. Check its description and protection instead.
float() MSet_RayAvailable =
{
	local float i, flags;
	local string cv;
	if (!checkbuiltin(localcmd_local)) return FALSE;
	for (i = 0; i < 8; i = i + 1)
	{
		cv = Gfx_Field("r_raytrace r_raytrace_strength r_raytrace_grade r_raytrace_gi r_raytrace_volume r_raytrace_samples r_raytrace_contact r_raytrace_lamps", i, " ");
		flags = cvar_type(cv);
		if (!(flags & MSET_GFX_DESC) || !(flags & MSET_GFX_PRIVATE) || (flags & MSET_READONLY)) return FALSE;
	}
	return TRUE;
};

void(float mode) MSet_RaySet =
{
	// These switches reject cvar_set. Use only literal local commands, never a cvar value or bare alias.
	// Fast and On both trace the material at full resolution. Fast omits
	// the separate lighting pass. Restore it on leaving Fast, even for Off.
	if (mode == 1)
		localcmd_local("set r_raytrace_contact 0; set r_raytrace_lamps 0\n");
	else
		localcmd_local("cvarreset r_raytrace_contact; cvarreset r_raytrace_lamps\n");
	if (mode == 3)
		localcmd_local("set r_raytrace 2; cvarreset r_raytrace_strength; set r_raytrace_grade 0.8; ",
		               "set r_raytrace_gi 1.35; set r_raytrace_volume 0.75; set r_raytrace_samples 16\n");
	else if (mode == 1 || mode == 2)
		localcmd_local("set r_raytrace 1; cvarreset r_raytrace_strength; set r_raytrace_grade 0; ",
		               "set r_raytrace_gi 0; set r_raytrace_volume 0; cvarreset r_raytrace_samples\n");
	else
		localcmd_local("set r_raytrace 0; cvarreset r_raytrace_strength; cvarreset r_raytrace_grade; ",
		               "cvarreset r_raytrace_gi; cvarreset r_raytrace_volume; cvarreset r_raytrace_samples\n");
};

#define MSET_RAY_NEEDS "Needs a card with ray tracing"
void() MSet_RayRow =
{
	local float cy, hit, mode;
	cy = MSet_FilterRow("Ray tracing", Milk_Supported() ? "Fast: reflections and water only" : (cvar("r_raytrace_vk") == 1) ? "Traced reflections and water" : MSET_RAY_NEEDS,
		"raytracing r_raytrace reflections refraction water lighting gi haze volume fast extra fps performance hardware vulkan rtx bounce");
	if (cy < 0) return;
	if (!MSet_RayAvailable()) { MSet_Info(cy, "", "Needs newer engine", COL_DIM); return; }
	if (!Milk_Supported())
	{
		if (!(cvar_type("r_raytrace_vk") & MSET_READONLY) || cvar("r_raytrace_vk") != 1)
		{
			MSet_Seg("set_r_raytrace", cy, "Off|One bounce|Two bounces", 0, 7);
			if (MSet_NoteFits("Off|One bounce|Two bounces", MSET_RAY_NEEDS)) MSet_NoteAt(cy, "Off|One bounce|Two bounces", MSET_RAY_NEEDS, COL_DIM);
			return;
		}
		sui_tooltip_at([0, mset_y - mset_rh - MSET_GAP], [mset_w, mset_rh], "set_r_raytrace",
			"Vulkan hardware rays for reflections and water. Two bounces can reflect a second surface.\nStatic map only. This session only.   r_raytrace   default Off", 2);
		mode = bound(0, floor(cvar("r_raytrace")), 2);
		hit = MSet_Seg("set_r_raytrace", cy, "Off|One bounce|Two bounces", mode);
		if (hit == 0) localcmd_local("set r_raytrace 0\n");
		else if (hit == 1) localcmd_local("set r_raytrace 1; cvarreset r_raytrace_strength\n");
		else if (hit == 2) localcmd_local("set r_raytrace 2; cvarreset r_raytrace_strength\n");
		return;
	}
	sui_tooltip_at([0, mset_y - mset_rh - MSET_GAP], [mset_w, mset_rh], "set_r_raytrace",
		"Fast traces reflections and refraction. On adds contact shadows and lamp highlights.\nExtra adds a bounce, indirect light and haze. This session only.   r_raytrace   default Off", 2);
	mode = bound(0, floor(cvar("r_raytrace")), 2);
	if (mode == 2) mode = 3;
	else if (mode == 1 && (cvar("r_raytrace_contact") > 0 || cvar("r_raytrace_lamps") > 0)) mode = 2;
	hit = MSet_Seg("set_r_raytrace", cy, "Off|Fast|On|Extra", mode);
	if (hit >= 0) MSet_RaySet(hit);
};

// P2465: the in-game panel shares Gfx_ResetAll; only Settings owns the movie preset.
float mset_gfxarm, mset_gfxshow, mset_gfxn, mset_gfxr;
void() MSet_GfxReset =
{
	local float cy, n, ray;
	local string hint;
	ray = 0;
	if (MSet_RayAvailable()) ray = (cvar("r_raytrace") != 0);
	n = Gfx_ResetAll(FALSE) + ray;
	hint = n ? sprintf("%g graphics setting%s differ%s from a fresh install", n, n == 1 ? "" : "s", n == 1 ? "s" : "") :
		"Every graphics setting is at its default";
	if (cltime < mset_gfxshow && cltime > mset_gfxshow - 7)
		hint = sprintf("%g put back%s", mset_gfxn, mset_gfxr ? sprintf("; %g apply on a fresh map load", mset_gfxr) : "");
	cy = MSet_FilterRow("Reset graphics", hint, "reset defaults default restore fresh gfx_menu");
	if (cy < 0) return;
	sui_tooltip_at([0, mset_y - mset_rh - MSET_GAP], [mset_w, mset_rh], "set_gfx_reset",
		"Puts every graphics setting back to what a fresh install starts with. Click twice to confirm.\ngfx_menu reset", 2);
	if (cltime >= mset_gfxarm || !n) mset_gfxarm = 0;
	if (MT_Button("set_gfx_reset", [mset_cx, cy], [176, MSET_CH], mset_gfxarm ? "Confirm reset" : "Reset all",
	              mset_gfxarm ? 2 : 0, n > 0))
	{
		if (mset_gfxarm)
		{
			if (ray) MSet_RaySet(0);
			mset_gfxn = Gfx_ResetAll(TRUE) + ray;
			mset_gfxr = gfx_resetreload;
			mset_gfxshow = cltime + 6;
			mset_gfxarm = 0;
			print(sprintf("graphics reset: %g back to default\n", mset_gfxn));
		}
		else mset_gfxarm = cltime + 3;
	}
	if (mset_gfxarm) MSet_PillAt(mset_cx + 188, cy, "CLICK AGAIN", COL_ACCENT);
	else if (n) MSet_PillAt(mset_cx + 188, cy, sprintf("%g CHANGED", n), COL_DIM);
};

// P2670: the engine owns the three destinations. No URL or command comes from a cvar.
float(float which) sys_dlss_link = #0:sys_dlss_link;
float mset_dlss_armed, mset_dlss_until, mset_dlss_error;
void() MSet_DLSSFiles =
{
	local float cy, w, x, pick, compact, nr;
	local string hint, tip;
	// P3038: only while files are what a card that can use them lacks. A search always finds the row on such a card.
	if (Milk_Supported() || !Gfx_CardRTX()) return;
	nr = (Gfx_OnWindows() && Gfx_CardRTX() != 0 && Gfx_Needs(53) != "Needs an RTX 50 card");
	if (!mset_searching && Gfx_Needs(51) != GFX_GETFILES && !(nr && Gfx_Needs(53) == GFX_GETFILES)) return;
	hint = "Close the game, press D in WOS-Launcher";
	if (!MSet_Match("Get DLSS files", hint, "nvidia setup guide download install runtime github windows linux sr nr dll")) return;
	if (cltime >= mset_dlss_until || cltime < mset_dlss_until - 5) mset_dlss_armed = 0;
	if (mset_dlss_armed == 2) hint = "Download DLSS (about 57 MiB)?";
	else if (mset_dlss_armed == 3) hint = "Download Neural Rendering (351 MiB)?";
	else if (cltime < mset_dlss_error && cltime >= mset_dlss_error - 5) hint = "Browser unavailable. See console.";
	cy = MSet_ColouredRow("Get DLSS files", hint, Gfx_LabelColour(51));
	if (cy < 0) return;
	if (!checkbuiltin(sys_dlss_link)) { MSet_Info(cy, "", "Needs newer engine", COL_DIM); return; }
	w = min(144, floor((mset_cw - 12) / 3));
	compact = (w < 112);
	x = mset_cx;
	pick = 0;
	if (MT_Button("set_dlss_guide", [x, cy], [w, MSET_CH], compact ? "Guide" : "Setup guide", 3)) pick = 1;
	tip = "WOS-Launcher does all of this for you: press D on its Play screen. This button opens the guide to doing it by hand, in your browser.";
	sui_tooltip_at([x, cy], [w, MSET_CH], "set_dlss_guide", tip, 2);
	x = x + w + 6;
	if (MT_Button("set_dlss_sr", [x, cy], [w, MSET_CH], mset_dlss_armed == 2 ? "Confirm" : "DLSS file")) pick = 2;
	sui_tooltip_at([x, cy], [w, MSET_CH], "set_dlss_sr", "For setting it up by hand: NVIDIA's own DLSS file (about 57 MiB). Click twice to download it in your browser. The Setup guide says where it goes and what else is needed.", 2);
	x = x + w + 6;
	if (nr)
	{
	if (MT_Button("set_dlss_nr", [x, cy], [w, MSET_CH], mset_dlss_armed == 3 ? "Confirm" : "Neural file")) pick = 3;
	sui_tooltip_at([x, cy], [w, MSET_CH], "set_dlss_nr", "For setting it up by hand on Windows: NVIDIA's Neural Rendering archive (351 MiB). Click twice to download it in your browser. The Setup guide says which file to take out of it.", 2);
	}
	if (!pick) return;
	mset_dlss_error = 0;
	if (pick == 1 || pick == mset_dlss_armed)
	{
		mset_dlss_armed = 0;
		if (!sys_dlss_link(pick)) mset_dlss_error = cltime + 5;
	}
	else
	{
		mset_dlss_armed = pick;
		mset_dlss_until = cltime + 5;
	}
};

// P2703: the engine downloads AMD's two FSR 4 files from AMD's GitHub, checks them and puts them in place.
// Returns 0 = nothing to install (no Radeon, not Windows or Vulkan, or already there), 1 = can, 2 = coming, 3 = restart video.
float(float start) sys_fsr4_install = #0:sys_fsr4_install;
void() MSet_FSR4Files =
{
	local float cy, w, state;
	local string hint;
	if (!checkbuiltin(sys_fsr4_install)) return;
	state = sys_fsr4_install(0);
	if (!state) return;
	hint = cvar_string("vk_fsr4_status");
	if (!MSet_Match("Get FSR 4", hint, "amd radeon fsr download install dll upscaler")) return;
	cy = MSet_ColouredRow("Get FSR 4", hint, Gfx_LabelColour(43));
	if (cy < 0) return;
	w = min(176, mset_cw);
	if (state == 3)
	{
		if (MT_Button("set_fsr4_on", [mset_cx, cy], [w, MSET_CH], "Turn on", 3))
		{
			cvar_set("r_upscale", "4");      // not localcmd: the restart goes in front of queued commands
			cvar_set("vid_multisample", "0");
			video_renderer(GFX_RESTART);
		}
		sui_tooltip_at([mset_cx, cy], [w, MSET_CH], "set_fsr4_on", "Picks FSR 4, sets Anti-aliasing to Off (FSR smooths edges itself) and restarts video. The screen may go black briefly.", 2);
		return;
	}
	if (MT_Button("set_fsr4_get", [mset_cx, cy], [w, MSET_CH], state == 2 ? "Downloading" : "Install (36 MB)", state == 2 ? 0 : 3) && state == 1)
		sys_fsr4_install(1);
	sui_tooltip_at([mset_cx, cy], [w, MSET_CH], "set_fsr4_get", "Downloads AMD's two FSR 4 files from AMD's GitHub into the game's fsr folder and checks them. FSR 4 is for newer Radeon cards; on others AMD's files run FSR 3.1.", 2);
};

// P3038: a row's line under its name, short enough to be read whole; the tooltip has the rest.
string(float row) MSet_GfxShort =
{
	if (row == 1) return "Reflections on water cost the most";
	if (row == 2) return "How clear glass and ice look";
	if (row == 3) return "Windows, grates and railings";
	if (row == 5) return "How see-through they are";
	if (row == 6) return "One level for all of them";
	if (row == 7) return "Reflections built into materials";
	if (row == 8) return "Shiny surfaces mirror the map";
	if (row == 9) return "The map's own baked reflections";
	if (row == 10) return "Fine relief on walls and floors";
	if (row == 11) return "The small scene behind the sky";
	if (row == 12) return "Stains, sprays and signs";
	if (row == 13) return "Signs, trims and ground detail";
	if (row == 14) return "Lamp glows, fires and flat trees";
	if (row == 15) return "Beams of light from spotlights";
	if (row == 16) return "How far away props are drawn";
	if (row == 27) return "The map's own fog";
	if (row == 28) return "Dust, smoke, steam and the like";
	if (row == 29) return "The sun's disc and glow";
	if (row == 30) return "Ropes and cables";
	if (row == 31) return "Under 1x faster, over 1x sharper";
	if (row == 32) return "Smooths jagged edges";
	if (row == 33) return "Smooth edges in water and glass";
	if (row == 34) return "Trains and spinners for show";
	if (row == 35) return "How often movers are lit again";
	if (row == 36) return "Flares around lamps";
	if (row == 37) return "Bloom, colours, underwater warp";
	if (row == 38) return "Shadows of players and props";
	if (row == 39) return "The map casts sun shadows";
	if (row == 40) return "Which models cast shadows";
	if (row == 41) return "Streaks at high speed";
	if (row == 43) return "Stretches a render scale below 1x";
	if (row == GFX_LW_FIRST) return "Less lag: turns the view late";
	if (row == 50) return "Soft glow around bright light";
	if (row == 51) return "NVIDIA's upscaler";
	if (row == 52) return "Less input lag";
	if (row == 53) return "Neural Rendering: AI lighting";
	if (row == 54) return "NVIDIA Smooth Motion";
	if (row == 56) return "10-bit faster, 16-bit glows more";
	if (row == 57) return "Three looks; try them on a map";
	if (row == 58) return "Lights and sun brighter than white";
	if (row == 59) return "Brightness of white, in nits";
	if (row == 60) return "Your monitor's limit, in nits";
	if (row == 61) return "Faster, a little softer";
	return "";
};

// P3038: what is on each page. Gfx_Def row numbers, and words for the rows of their own below.
string(float page) MSet_GfxPage =
{
	if (page == MSET_V_DISPLAY) return "renderer gpu fps light 58 59 60 52 44";
	if (page == MSET_V_QUALITY) return "preset 32 38 1 2 8 33 16 61 ray reset";
	if (page == MSET_V_UPSCALE) return "31 43 fsr4 51 files 54 53 57";
	if (page == MSET_V_EFFECTS) return "50 37 41 11 27 29 28 36 15 14 12 13 30 34";
	return "56 warm 35 3 5 6 9 7 10 39 40 note";
};

// The value shown. A vbsp_* switch does not exist before the first map, and all default to On (Gfx_DefaultValue).
float(string cv, string vals) MSet_GfxCur =
{
	if (!cvar_type(cv) && strncmp(cv, "vbsp_", 5)) return -1;
	return Gfx_Nearest(vals, MSet_RagValue(cv, 1));
};

float(float row, string lock, float cur) MSet_GfxDead =
{
	if (lock != "")         // not the PC's fault (an old engine, a server's lock): not even Off
	if (lock != Gfx_Needs(row)) return 65535;
	return Gfx_Dead(row, lock, cur);
};

void(float row) MSet_GfxRow =
{
	local float flags, cy, cur, hit, reload, lw, dead, beside;
	local string def, cv, label, tip, short, aliases, names, vals, id, lock, why, value, note;
	// The parts of a feature show once it is on: a search finds them before.
	if (row == 57 && !Gfx_NRHere()) return;
	if ((row == 59 || row == 60) && !mset_searching && !cvar("vk_hdr")) return;
	def = Gfx_Def(row);
	cv = Gfx_Field(def, 0, "|");
	label = Gfx_Field(def, 1, "|");
	lw = (row >= GFX_LW_FIRST && row <= GFX_LW_LAST);
	names = Gfx_Field(def, 3, "|");
	if (row == GFX_LW_FIRST) label = "LateWarp";
	else if (lw) label = strcat("LateWarp: ", label);
	tip = Gfx_Field(def, 5, "|");
	short = MSet_GfxShort(row);
	if (short == "") short = tip;
	flags = cvar_type(cv);
	lock = MSet_GfxLock(row, cv, flags);
	reload = Gfx_DefNeedsReload(def);
	why = (lock == "") ? MSet_GfxHint(row) : "";
	if (why == "Ready") why = strcat("Ready. ", short);
	if (why != "") tip = strcat(why, ". ", tip);
	if (row == 53 && lock == "")
	{
		value = Gfx_DLSSCompareHint();
		tip = strcat(value, ". SR stays unchanged.\n", tip);
		why = Gfx_NRShown(why);
		if (!strncmp(why, "Active", 6)) why = strcat(why, " - ", value);
	}
	aliases = strcat(cv, " ", names, " gfx_menu ", tip);
	if (row == 32 || row == 33) aliases = strcat(aliases, " msaa antialiasing aa");
	if (row == GFX_LW_FIRST) aliases = strcat(aliases, " late warp latency input lag");
	if (row == 53) aliases = strcat(aliases, " compare dlss nr hold +dlss_compare key bindings");
	if (row == 52) aliases = strcat(aliases, " latency input lag low nvidia amd radeon antilag anti lag 2");
	if (row == 54) aliases = strcat(aliases, " nvidia dlss frame generation framegen frame gen fg interpolation smoother smooth motion");
	if (row == 31) aliases = strcat(aliases, " resolution supersampling");
	if (row == 56) aliases = strcat(aliases, " color bits hdr precision vulkan");
	if (row == 61) aliases = strcat(aliases, " half rate variable rate vrs quarter performance fps faster vulkan");
	if (row >= 58 && row <= 60) aliases = strcat(aliases, " hdr10 high dynamic range monitor screen nits brightness paper white vulkan");
	if (row == 1 || row == 2) aliases = strcat(aliases, " refraction reflection");
	if (reload) aliases = strcat(aliases, " reload restart");
	if (row == 16 || (row >= 31 && row <= 33) || row == 38 || row == 43 || row == 44 || (row >= 50 && row <= 54)) aliases = strcat(aliases, " performance fps");

	vals = Gfx_Field(def, 2, "|");
	cur = MSet_GfxCur(cv, vals);
	dead = MSet_GfxDead(row, lock, cur);
	names = strreplace(";", "|", names);
	// P2693: the restart it waits for is one press away, on the same row.
	if (row == 54 && lock == "")
	if (Gfx_SmoothPending() && checkbuiltin(video_renderer)) names = strcat(names, "|Restart video");
	note = (lock != "") ? lock : Gfx_OptionNote(row);
	beside = MSet_NoteFits(names, note);
	// No room beside the choices: under the name, unless the row has something of its own to say there.
	if (note != "" && !beside)
	if (why == "" || (row == 43 && !Gfx_UpscaleRuns())) why = note;
	if (why == "") why = short;
	if (!MSet_Match(label, strcat(why, " ", note), aliases)) return;
	cy = MSet_ColouredRow(label, why, (lock != "") ? SUI_THEME_MUTED : Gfx_LabelColour(row));
	if (cy < 0) return;
	if (note == "" && reload)
	{
		note = "Shows on the next map load";
		beside = MSet_NoteFits(names, note);
	}
	if (beside) MSet_NoteAt(cy, names, note, dead ? COL_DIM : SUI_THEME_MUTED);
	id = strcat("set_", cv);
	if (reload) tip = strcat("Needs a fresh map load. ", tip);
	value = Gfx_DefaultName(row);
	if (value != "") value = strcat("   default ", value);
	tip = strcat(tip, "\n", cv, value);
	if (lock != "" || Gfx_OptionNote(row) != "") tip = strcat(tip, "\n", (lock != "") ? lock : Gfx_OptionNote(row), ". This PC: ", Gfx_ThisPC(), ".");
	sui_tooltip_at([0, mset_y - mset_rh - MSET_GAP], [mset_w, mset_rh], id, tip, 2);
	hit = MSet_Seg(id, cy, names, cur, dead);
	if (hit < 0) return;
	if (row == 54 && hit == 2)
	{
		video_renderer(GFX_RESTART);
		return;
	}
	value = Gfx_Field(vals, hit, " ");
	if (value == "") return;
	if (lw) latewarp_option(row - GFX_LW_FIRST, stof(value));
	else
	{
		Gfx_DLSSPicked(row);
		localcmd(sprintf("seta %s %s\n", cv, value));
	}
};

void() MSet_Renderer =
{
	local float cy, w, x, active, pending, pick, restart;
	if (!checkbuiltin(video_renderer)) return;
	active = video_renderer(0);
	pending = video_renderer(-1);
	cy = MSet_FilterRow("Renderer", Gfx_RendererHint(active, pending), "opengl vulkan gl vk video restart vid_renderer vid_restart");
	if (cy < 0) return;
	pick = pending > 0 ? pending : active;
	x = mset_cx;
	restart = min(140, floor(mset_cw * 0.40));
	w = min(106, floor((mset_cw - restart - 12) * 0.5));
	if (pending < 0)
		MSet_Info(cy, "", "Vulkan forced", COL_DIM);
	else
	{
		UK_SegWell([x, cy], [2 * w, MSET_CH]);
		if (UK_Seg("set_renderer_gl", [x, cy], [w, MSET_CH], "OpenGL", 16, pick == GFX_GL)) video_renderer(GFX_GL);
		if (UK_Seg("set_renderer_vk", [x + w, cy], [w, MSET_CH], "Vulkan", 16, pick == GFX_VK)) video_renderer(GFX_VK);
		sui_tooltip_at([x, cy], [2 * w, MSET_CH], "set_renderer", "Pick OpenGL or Vulkan (vid_renderer), then restart video to switch. DLSS requires Vulkan.", 2);
	}
	x += 2 * w + 12;
	if (MT_Button("set_vid_restart", [x, cy], [restart, MSET_CH], restart >= 120 ? "Restart video" : "Restart", (pending > 0 && pending != active) ? 3 : 0))
		video_renderer(GFX_RESTART);
	sui_tooltip_at([x, cy], [restart, MSET_CH], "set_vid_restart", GFX_RESTART_TIP, 2);
};

// P2932: a laptop with two graphics cards: which one Vulkan draws with. Hidden with one card.
void() MSet_GPU =
{
	local string cards, want;
	local float i, n, cur, cy, hit;
	cards = cvar_string("vk_gpu_list");
	n = tokenizebyseparator(cards, "|");
	if (n < 2 || video_renderer(0) != GFX_VK) return;
	want = cvar_string("vk_gpu");
	cur = 0;	// a name that is not there now is Automatic too
	for (i = 0; i < n; i = i + 1)
		if (argv(i) == want) cur = i + 1;
	hit = cur ? strcmp(want, cvar_string("vk_gpu_active")) : 0;
	cy = MSet_FilterRow("Graphics card", hit ? "Restart video (above) to switch to it" : "Which one draws the game",
	                    "gpu graphics card laptop integrated discrete nvidia amd intel vk_gpu");
	if (cy < 0) return;
	sui_tooltip_at([0, mset_y - mset_rh - MSET_GAP], [mset_w, mset_rh], "set_vk_gpu",
		"This PC has more than one graphics card. Automatic takes the fast one. The one built into the processor saves battery. vk_gpu", 2);
	hit = MSet_Seg("set_vk_gpu", cy, strcat("Automatic|", cards), cur);
	if (hit < 0) return;
	tokenizebyseparator(cards, "|");
	MM_Seta("vk_gpu", hit ? argv(hit - 1) : "");
};

/*
  P2726: one press for the settings that move the frame rate. A first launch on graphics built into the processor starts
  on Medium (software rendering on Low): m_main.qc asks here when the terms are first accepted, and only while every
  graphics setting is still at its default. An install that has accepted them before is never touched.
*/
void() MSet_PresetRegister = { registercvar("ui_gfx_picked", "", 32); };	// archived: the preset a first launch picked
void() MSet_PresetFirst =
{
	local string kind;
	local float p;
	if (!(cvar_type("vid_gpu_kind") & MSET_READONLY)) return;
	kind = cvar_string("vid_gpu_kind");
	if (kind == "integrated") p = GFX_PRESET_MEDIUM;
	else if (kind == "software") p = GFX_PRESET_LOW;
	else return;
	if (Gfx_ResetAll(FALSE)) return;
	Gfx_Preset(p, TRUE);
	localcmd(sprintf("seta ui_gfx_picked %g\n", p));
	print(sprintf("graphics: starting on %s, this PC's graphics are %s (Settings, Graphics, Preset)\n", Gfx_PresetName(p),
	              kind == "integrated" ? "built into the processor" : "software only"));
};
void() MSet_Preset =
{
	local float cy, now, hit;
	local string hint;
	now = Gfx_PresetNow();
	if (now && now == cvar("ui_gfx_picked")) hint = "Picked for this PC on first launch";
	else hint = now ? "Sets the costly settings at once" : "Your own mix; a press sets them all";
	cy = MSet_FilterRow("Preset", hint, "preset quality low medium high performance fps weak laptop integrated gfx_menu");
	if (cy < 0) return;
	sui_tooltip_at([0, mset_y - mset_rh - MSET_GAP], [mset_w, mset_rh], "set_gfx_preset",
		"Sets Shadows, Anti-aliasing, Reflection AA, Prop distance, Bloom, Water and Glass. Low is the fastest. High is what a fresh install has.\nThe other settings stay as they are. gfx_menu preset low|medium|high", 2);
	hit = MSet_Seg("set_gfx_preset", cy, "Low|Medium|High", now - 1);
	if (hit >= 0) Gfx_Preset(hit + 1, TRUE);
};

// P2880: gfx_menu has it in steps (row 55).
void() MSet_Brightness =
{
	if (!(cvar_type("r_mapbrightness") & MSET_GFX_DESC)) return;
	MSet_RagSlider("r_mapbrightness", "Brightness", "Lights up dark maps; 1x is normal", '0.5 3 0.05', 1, "%gx");
};

// `ui_settings probe`: what each row of the page says and which of its values are grey (a bit each).
void(float page) MSet_GfxProbe =
{
	local float i, row, flags, cur;
	local string k, cv, lock, vals;
	for (i = 0; ; i = i + 1)
	{
		k = Gfx_Field(MSet_GfxPage(page), i, " ");
		if (k == "") break;
		row = stof(k);
		if (!row) continue;
		cv = Gfx_Field(Gfx_Def(row), 0, "|");
		vals = Gfx_Field(Gfx_Def(row), 2, "|");
		flags = cvar_type(cv);
		lock = MSet_GfxLock(row, cv, flags);
		cur = MSet_GfxCur(cv, vals);
		print(sprintf("settings: row %g %s = %g, grey %g [%s] [%s]\n", row, Gfx_Field(Gfx_Def(row), 1, "|"), cur,
		              MSet_GfxDead(row, lock, cur), lock, (lock == "") ? Gfx_OptionNote(row) : ""));
	}
};

void(float page) MSet_Graphics =
{
	local float i;
	local string k, rows;

	Gfx_DLSSMigrate();
	// P2440 added both MENU latewarp_option and real water checks. Earlier
	// MENU engines answer checkextension by name alone, even on Vulkan.
	ui_gfx_waterbudget = ui_gfx_waterscreen = FALSE;
	if (checkbuiltin(latewarp_option))
	{
		ui_gfx_waterbudget = checkextension("FTE_CSQC_HL2_WATER_BUDGET");
		ui_gfx_waterscreen = checkextension("FTE_CSQC_HL2_WATER_SCREEN");
	}
	rows = MSet_GfxPage(page);
	for (i = 0; ; i = i + 1)
	{
		k = Gfx_Field(rows, i, " ");
		if (k == "") break;
		if (k == "renderer") MSet_Renderer();
		else if (k == "gpu") { if (checkbuiltin(video_renderer)) MSet_GPU(); }
		else if (k == "fps") MSet_FpsRows();
		else if (k == "light") MSet_Brightness();
		else if (k == "preset") MSet_Preset();
		else if (k == "ray") MSet_RayRow();
		else if (k == "reset") MSet_GfxReset();
		else if (k == "files") MSet_DLSSFiles();
		else if (k == "fsr4") MSet_FSR4Files();
		else if (k == "warm") MSet_WarmRow();
		else if (k == "note")
		{
			k = MSet_Key("gfx_menu");
			MSet_Note(strcat("Prop lighting, LateWarp's details and more are in the panel in a game: ",
			          (k != "") ? strcat("press ", k, ".") : "type gfx_menu."), COL_DIM);
		}
		else MSet_GfxRow(stof(k));
	}
};
