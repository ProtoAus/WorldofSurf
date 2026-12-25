#include "../shared/sh_gfx.qc"

#define MSET_GFX_PRIVATE 4   // CVAR_TYPEFLAG_PRIVATE
#define MSET_GFX_DESC    16  // CVAR_TYPEFLAG_HASDESCRIPTION

// Missing vbsp_* switches belong to CSQC and all default to On. Engine/plugin rows
// must already exist: never create a stand-in for a missing renderer feature.
string(float row, string cv, float flags) MSet_GfxLock =
{
	if (!flags && strncmp(cv, "vbsp_", 5)) return "Unavailable";
	if (flags & MSET_READONLY) return "Locked";
	if (row >= 38 || row == 35 || row == 37)
	if (!(flags & MSET_GFX_DESC)) return "Needs newer engine";
	if (row >= GFX_LW_FIRST && row <= GFX_LW_LAST)
	{
		if (!checkbuiltin(latewarp_option) || !checkbuiltin(latewarp_target)) return "Needs newer engine";
		if (!Gfx_LateWarpRuns()) return "OpenGL only";
	}
	else if (flags & MSET_GFX_PRIVATE) return "Locked";
	if (row >= 51 && row <= 54)
	if (Milk_Supported()) return "Vulkan only";
	if (row == 54)
	{
		cv = Gfx_DLSSStatus(row);
		if (!strncmp(cv, "Needs", 5) || !strncmp(cv, "On by", 5)) return cv;
	}
	if (row == 40 || row == 41 || row == 42)
	if (!Milk_Supported()) return "OpenGL only";
	return "";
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
		if (!Gfx_UpscaleRuns()) return "Needs scale below 1x";
		return Gfx_DLSSStatus(row);
	}
	if (row == 50 && !MSet_RagValue("r_postprocess", 1)) return "Needs Post-process";
	if (row == 51 || row == 53 || row == 54)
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

void() MSet_RayRow =
{
	local float cy, hit, mode;
	cy = MSet_FilterRow("Ray tracing", Milk_Supported() ? "Fast traces reflections and water only" : "Hardware reflections and water",
		"raytracing r_raytrace reflections refraction water lighting gi haze volume fast extra fps performance hardware vulkan rtx bounce");
	if (cy < 0) return;
	if (!MSet_RayAvailable()) { MSet_Info(cy, "", "Needs newer engine", COL_DIM); return; }
	if (!Milk_Supported())
	{
		if (!(cvar_type("r_raytrace_vk") & MSET_READONLY) || cvar("r_raytrace_vk") != 1)
		{
			MSet_Info(cy, "", "Not supported by this GPU or driver", COL_DIM);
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
	local float cy, w, x, pick, compact;
	local string hint, tip;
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
	if (MT_Button("set_dlss_nr", [x, cy], [w, MSET_CH], mset_dlss_armed == 3 ? "Confirm" : "Neural file")) pick = 3;
	sui_tooltip_at([x, cy], [w, MSET_CH], "set_dlss_nr", "For setting it up by hand on Windows: NVIDIA's Neural Rendering archive (351 MiB). Click twice to download it in your browser. The Setup guide says which file to take out of it.", 2);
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

// P2597 (Lex 22 Dec): the rows that move frame rate or image quality most, then the rest behind
// More settings. Gfx_Def row numbers, plus the local movie preset.
#define MSET_GFX_MAIN "31 43 fsr4 32 51 53 files 33 ray 44 52 54 1 2 38 16 8 37 50 41"
#define MSET_GFX_MORE "11 27 29 28 36 15 14 12 13 30 34 35 3 5 6 9 7 10 39 40"

void(float row, string extra) MSet_GfxRow =
{
	local float flags, cy, cur, hit, reload, lw;
	local string def, cv, label, hint, aliases, names, vals, id, lock, why, value;
	if (row == 54 && !Gfx_SmoothHere()) return;
	def = Gfx_Def(row);
	cv = Gfx_Field(def, 0, "|");
	label = Gfx_Field(def, 1, "|");
	lw = (row >= GFX_LW_FIRST && row <= GFX_LW_LAST);
	names = Gfx_Field(def, 3, "|");
	if (row == GFX_LW_FIRST)
	{
		label = "LateWarp";
		names = "Off;1: Late look;2: Presenter";
	}
	else if (lw) label = strcat("LateWarp: ", label);
	hint = Gfx_Field(def, 5, "|");
	flags = cvar_type(cv);
	lock = MSet_GfxLock(row, cv, flags);
	reload = Gfx_DefNeedsReload(def);
	if (reload) hint = strcat("Fresh map load or rebuild. ", hint);
	why = (lock == "") ? MSet_GfxHint(row) : "";
	if (why != "") hint = strcat(why, ". ", hint);
	if (row == 51 || row == 53)
	{
		if (!strcmp(why, "Missing dlss/fte-ngx-sr.dll") || !strcmp(why, "Missing dlss/fte-ngx-sr.so")) why = "Not installed: see Get DLSS files";
		else if (!strcmp(why, "Update fte-ngx-sr.dll for NR")) why = "Update companion: see Setup guide";
		else if (!strcmp(why, "Missing nvngx_dlss.dll")) why = "NVIDIA file missing: see Get DLSS files";
		else if (!strcmp(why, "Missing nvngx_dlssnr.dll")) why = "Missing NR runtime: Get DLSS files";
		else if (!strcmp(why, "Needs Windows Vulkan")) why = "Linux: through Proton, see Setup guide";
		if (row == 53)
		{
			value = Gfx_DLSSCompareHint();
			hint = strcat(value, ". SR stays unchanged.\n", hint);
			if (!strcmp(why, "Ready") || !strcmp(why, "Active")) why = strcat(why, " - ", value);
		}
	}
	aliases = strcat(cv, " ", names, " gfx_menu", extra);
	if (row == 32 || row == 33) aliases = strcat(aliases, " msaa antialiasing aa");
	if (row == GFX_LW_FIRST) aliases = strcat(aliases, " late warp latency input lag");
	if (row == 51 || row == 53) aliases = strcat(aliases, " ", why);
	if (row == 53) aliases = strcat(aliases, " compare dlss nr hold +dlss_compare key bindings");
	if (row == 52) aliases = strcat(aliases, " latency input lag low");
	if (row == 54) aliases = strcat(aliases, " nvidia frame generation framegen frame gen fg interpolation smoother");
	if (row == 31) aliases = strcat(aliases, " resolution supersampling");
	if (row == 1 || row == 2) aliases = strcat(aliases, " refraction reflection");
	if (reload) aliases = strcat(aliases, " reload restart");
	// Keep installation instructions searchable and in the tooltip. The short live status fits the row.
	if (row == GFX_LW_FIRST) why = "Reduces input lag";
	else if (why == "" || (row != 43 && row != 51 && row != 53 && row != 54)) why = hint;
	if (!MSet_Match(label, (row == GFX_LW_FIRST) ? why : hint, aliases)) return;
	cy = MSet_ColouredRow(label, why, Gfx_LabelColour(row));
	if (cy < 0) return;
	id = strcat("set_", cv);
	value = Gfx_DefaultName(row);
	if (value != "") value = strcat("   default ", value);
	sui_tooltip_at([0, mset_y - mset_rh - MSET_GAP], [mset_w, mset_rh], id, strcat(hint, "\n", cv, value), 2);
	if (lock != "")
	{
		MSet_Info(cy, "", lock, COL_DIM);
		return;
	}
	vals = Gfx_Field(def, 2, "|");
	cur = Gfx_Nearest(vals, MSet_RagValue(cv, 1));
	// P2693: the restart it waits for is one press away, on the same row.
	if (row == 54 && Gfx_SmoothPending() && checkbuiltin(video_renderer)) names = strcat(names, ";Restart video");
	hit = MSet_Seg(id, cy, strreplace(";", "|", names), cur);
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

void() MSet_Graphics =
{
	local float i, row, cy, hit;
	local string k;

	Gfx_DLSSMigrate();
	MSet_Renderer();
	MSet_Preset();
	// P2440 added both MENU latewarp_option and real water checks. Earlier
	// MENU engines answer checkextension by name alone, even on Vulkan.
	ui_gfx_waterbudget = ui_gfx_waterscreen = FALSE;
	if (checkbuiltin(latewarp_option))
	{
		ui_gfx_waterbudget = checkextension("FTE_CSQC_HL2_WATER_BUDGET");
		ui_gfx_waterscreen = checkextension("FTE_CSQC_HL2_WATER_SCREEN");
	}
	for (i = 0; ; i = i + 1)
	{
		k = Gfx_Field(MSET_GFX_MAIN, i, " ");
		if (k == "") break;
		if (!strcmp(k, "ray")) MSet_RayRow();
		else if (k == "files") MSet_DLSSFiles();
		else if (k == "fsr4") MSet_FSR4Files();
		else MSet_GfxRow(stof(k), " performance fps");
	}
	if (!mset_searching)
	{
		cy = MSet_Row("More settings", "Map effects, detail and fine-tuning");
		hit = MSet_Seg("set_gfx_more", cy, "Hide|Show", mset_gfxmore);
		if (hit >= 0) mset_gfxmore = hit;
	}
	if (mset_searching || mset_gfxmore)
	for (i = 0; ; i = i + 1)
	{
		row = stof(Gfx_Field(MSET_GFX_MORE, i, " "));
		if (!row) break;
		MSet_GfxRow(row, "");
	}
	MSet_GfxReset();
	k = MSet_Key("gfx_menu");
	MSet_Note(strcat("For advanced LateWarp and prop lighting settings, ",
	          (k != "") ? strcat("press ", k, " in a game.") : "type gfx_menu in a game."), COL_DIM);
};
