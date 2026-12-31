// Source graphics options shared by the on-map panel and main-menu Settings.
float ui_gfx_waterbudget;       // LOCAL native renderer + loaded plugin capability
float ui_gfx_waterscreen;       // Patch 1020: hl2_water 5 (screen-space) on this native renderer + plugin

float(float option, float value) latewarp_option = #0:latewarp_option; // P2375: all six local settings
float() latewarp_target = #0:latewarp_target; // -1: no presenter, 0: no adaptive cap
// video_renderer, GFX_GL and GFX_VK: milk_sys.qc.
#define GFX_RESTART 3
#define GFX_RESTART_TIP "Restart video now (vid_restart). Applies the renderer and other pending video settings. The screen may go black briefly."

string(float active, float pending) Gfx_RendererHint =
{
	local string name;
	if (pending < 0) return "WOS_VULKAN=1 forces Vulkan";
	name = active == GFX_GL ? "OpenGL" : (active == GFX_VK ? "Vulkan" : "Other");
	if (pending && pending != active) return strcat(name, " until restart");
	return strcat(name, " active");
};

#define GFX_LW_TAB   6
#define GFX_LW_FIRST 44
#define GFX_LW_LAST  49
#define GFX_ROWS     61         // highest row index; append to keep `gfx_menu cycle N` stable

/*
  ONE LINE PER SETTING.

  This was four parallel if-chains -- cvar, label, values, value-names -- and at
  ten rows that was merely repetitive.  At twenty-three it stops being
  checkable: the
  failure mode is a row whose names have drifted out of step with its values, and
  nothing about four chains in four functions makes that visible.  Here a row is
  one line and the drift is a mismatched count you can see.

  Fields, separated by `|`:

      0  cvar
      1  label
      2  the values it cycles through, space-separated
      3  what each value MEANS, `;`-separated, in the same order as field 2
      4  "*" when a rebuild/map load is needed (retry may reuse cached data)
      5  P1566: what it does, for the row's tooltip (one or two sentences)

  Field 3 is the whole reason the menu exists.  It is positional against field 2
  rather than threshold-tested against the cvar, which is what the old
  Gfx_ValueName did: a threshold chain is a second, independent encoding of the
  same list, and the two can disagree.

  P1566: the panel shows rows by Gfx_TabRows, so the page notes below are only history.

  ORDER IS BY WHAT YOU ARE LOOKING AT, not by which file owns the cvar: page 1
  is the surfaces you can see change while you watch, page 2 is reflections and
  detail, page 3 is what the map LOAD builds, page 4 is how props and models are
  lit.  The `*` rows cluster towards the back because that ordering happens to be
  the same as instant-to-latched.

  Build 20 inserted Reflections at the head of page 2 and pushed the rest down
  one, which moved Lightmap onto the lighting page and Areaportals onto the last
  one -- both of which read better where they now are.

  BUILD 33 AUDITED THE WHOLE TABLE AGAINST THE PLUGIN, twice: once by reading
  VBSP_Init (mod_vbsp.c:6064-6346, where every hl2_* cvar in existence is
  registered, in that one function), and once by pulling the cvar name strings
  straight out of the shipped fteplug_hl2_x64.dll, so the list could not be a
  source-tree fiction.  Three results, and the first is the surprising one:

    1. NOTHING HERE IS A NO-OP.  Every row's cvar has a live read; none is
       behind an #if 0, none is D3D-only.  The brief was "remove the ones that
       don't work" and the honest answer is that there were none to remove.

    2. Two real settings were MISSING -- hl2_animated (row 4) and hl2_propdist
       (row 13).  Both shipped, both measured (Patch 195 and Patch 193), and
       neither reachable without typing the cvar.  hl2_animated defaults to 0,
       so the feature was off AND unreachable.

    3. One row LIED about when it applies: Decals was unmarked, and is read
       during the map-load entity walk.  See row 12.

  Excluded on purpose, so "all of them" has a boundary that can be defended:
  hl2_lt_face (its description and its group are both the string "TEST", and it
  has no up-front registration at all, so it does not exist until a Source map
  has loaded), hl2_displacement_scale (CVAR_CHEAT), hl2_contents_remap (a
  bit-name table, not a cyclable value), hl2_unresolved/_first (status OUTPUTS
  the plugin writes -- Gfx_DrawMissing already consumes them), and
  r_novis/r_texdiag (engine diagnostics the plugin borrows rather than owns:
  the plugin's `hl2_novis` C variable registers the console name `r_novis`, so
  there is no hl2_ cvar there to expose).
*/
vector(float row) Gfx_LabelColour =
{
	if ((row >= 51 && row <= 54) || row == 57) return '0.55 0.91 0.31'; // NVIDIA
	if (row == 43) return '1 0.42 0.42'; // AMD
	return SUI_THEME_TEXT;
};

// What the engine says about this PC: read-only cvars (32: CVAR_TYPEFLAG_READONLY), so nobody can have saved one.
float(string cv) Gfx_Said = { return cvar_type(cv) & 32; };
string(string cv) Gfx_Says = { return cvar_string(cv); };

// P2693: NVIDIA Smooth Motion. Only a Linux engine has it (Windows: the NVIDIA app), and a change waits for a video restart.
float() Gfx_SmoothHere = { return Gfx_Said("vk_smooth_motion_status"); };
// P3038: that cvar tells the two systems apart, on an engine new enough to have the other one.
float() Gfx_OnWindows = { return !Gfx_SmoothHere() && Gfx_Said("vk_dlss_nr_models"); };
// P3005: Neural Rendering is on and its library runs, so its model can be chosen.
float() Gfx_NRHere = { return cvar("vk_dlss_nr") && Gfx_Says("vk_dlss_nr_models") != ""; };
float() Gfx_SmoothPending =
{
	return Gfx_SmoothHere() && !strncmp(Gfx_Says("vk_smooth_motion_status"), "Restart", 7);
};

// FSR 1 and bilinear only stretch a smaller scene; FSR 3.1 and 4 (P2697, Vulkan) also smooth edges at full size.
float() Gfx_UpscaleRuns =
{
	local float scale;
	scale = cvar("r_renderscale");
	if (scale > 0 && scale < 1) return TRUE;
	return scale == 1 && cvar("r_upscale") >= 3 && !Milk_Supported() && Gfx_Said("vk_fsr_status");
};

// P2710: this engine's DLSS draws the scene at r_renderscale, so it is off or on. Before it, vk_dlss picked one of
// NVIDIA's own scales (Quality and so on).
float() Gfx_DLSSScaled = { return strstrofs(cvar_description("vk_dlss"), "r_renderscale") >= 0; };

// The old modes as a scale, once, when DLSS can run: vk_dlss 2 to 5 by themselves, 1 (Quality) by vk_dlss_rev.
void() Gfx_DLSSMigrate =
{
	local float v;
	local string s;
	if (Milk_Supported() || !Gfx_DLSSScaled()) return;
	v = floor(cvar("vk_dlss"));
	registercvar("vk_dlss_rev", "0", 32);       // archived
	if (v < 2 && cvar("vk_dlss_rev") >= 2710) return;
	if (v >= 1)
	{
		s = Gfx_Says("vk_dlss_status");
		if (s != "Ready" && s != "Active") return;      // its files are away: asked again then
		cvar_set("vk_dlss", "1");
		if (cvar("vid_multisample") <= 1)       // else anti-aliasing had stopped it, and the scale was the player's
		{
			s = (v == 1) ? "0.67" : (v == 2) ? "1" : (v == 3) ? "0.59" : (v == 4) ? "0.5" : "0.33";
			cvar_set("r_renderscale", s);
			print(sprintf("DLSS: render scale sets its resolution now, yours is %sx (r_renderscale)\n", s));
		}
	}
	cvar_set("vk_dlss_rev", "2710");
};

// A choice made on the menu's row is no old mode.
void(float row) Gfx_DLSSPicked =
{
	if (row != 51) return;
	if (!Gfx_DLSSScaled()) return;
	registercvar("vk_dlss_rev", "0", 32);
	cvar_set("vk_dlss_rev", "2710");
};

// P2959: these keep earlier frames, so the engine draws them in 16-bit whatever row 56 says (VK_SceneTenBit).
string() Gfx_SceneDepthForced =
{
	if (cvar("vk_dlss") || cvar("vk_dlss_nr")) return "16-bit while DLSS is on";
	if (cvar("r_upscale") >= 3) return "16-bit while FSR 3 or 4 is on";
	return cvar("r_taa") ? "16-bit while r_taa is on" : "";
};

// P3012: why the window is not in HDR although row 58 asks for it, or "" when it is; rows 59 and 60 need it on.
string(float row) Gfx_HDRNote =
{
	local string s;
	s = Gfx_Says("vk_hdr_status");
	if (s == "On") return "";
	if (row == 58) return (cvar("vk_hdr") && s != "Off") ? s : "";
	return "Needs HDR on";
};

// P3025: engines before it also made the menus, the HUD and the finished picture coarse. 32: CVAR_TYPEFLAG_READONLY.
string() Gfx_HalfRateLock =
{
	if (Milk_Supported()) return "Needs Vulkan";
	if (strstrofs(cvar_description("r_halfrate"), "Source maps") < 0) return "Needs newer engine";
	if (cvar_type("r_halfrate") & 32) return "This card or driver can't do it";
	return "";
};

// Only the renderer knows whether the requested mode actually started.
string(float row) Gfx_DLSSStatus =
{
	local string cv;
	if (row == 54) return Gfx_SmoothHere() ? Gfx_Says("vk_smooth_motion_status") : "";
	if (row == 57) return Gfx_Says("vk_dlss_nr_models") == "1" ? "Run the DLSS setup again" : "";
	if (row == 43)
	{
		if (!Milk_Supported() && cvar("vk_dlss") && Gfx_Says("vk_dlss_status") == "Active") return "DLSS is on";
		if (Milk_Supported() || cvar("r_upscale") < 3 || !Gfx_Said("vk_fsr_status")) return "";
		// Its files first, then what runs.
		cv = Gfx_Says("vk_fsr4_status");
#ifdef CSQC
		if (cv == "Not installed") cv = "Install: main menu, Settings";
#endif
		if (cvar("r_upscale") >= 4 && cv != "" && cv != "Ready") return cv;
		cv = "vk_fsr_status";
	}
	else if (row == 32)
	{
		if (Milk_Supported() || !Gfx_DLSSScaled()) return "";
		if ((cvar("vk_dlss") && Gfx_Says("vk_dlss_status") == "Active") ||
			(cvar("vk_dlss_nr") && Gfx_Says("vk_dlss_nr_status") == "Active")) return "Not used while DLSS is on";
		return "";
	}
	else if (row == 51) cv = "vk_dlss_status";
	else if (row == 53) cv = "vk_dlss_nr_status";
	else return "";
	// Show a missing file or unsupported platform before asking anyone to change their AA.
	if (Gfx_Said(cv))
	{
		cv = Gfx_Says(cv);
		if (cv != "" && cv != "Ready" && cv != "Active" && cv != "Turn off MSAA") return cv;
	}
	else cv = "";
	// P2710: DLSS leaves anti-aliasing unused by itself; FSR 3.1 does not.
	if (cv != "Active")
	if (row == 43 || !Gfx_DLSSScaled())
	if (cvar("vid_multisample") > 1) return "Set Anti-aliasing to Off";
	return cv;
};

// P3004: Active only says NVIDIA's library took the frame. How much of it shows is measured by the engine.
string(string s) Gfx_NRShown =
{
	if (s != "Active" || cvar_string("vk_dlss_nr_change") == "") return s;
	return strcat("Active: changes the picture ", cvar_string("vk_dlss_nr_change"), "%");
};

// P2284: since that engine OpenGL defaults to full water and glass too (r_source_fullfx_active); before it, Vulkan only.
string() Gfx_WaterNote =
{
	if (cvar_type("r_source_fullfx_active"))
		return "Renderer default uses full reflection and refraction (flat water on Vulkan with vk_source_effects 0).";
	return "Renderer default uses full reflection and refraction on Vulkan, or flat water elsewhere.";
};
string() Gfx_GlassNote =
{
	if (cvar_type("r_source_fullfx_active"))
		return "Renderer default uses live refraction (translucent glass on Vulkan with vk_source_effects 0).";
	return "Renderer default uses live refraction on Vulkan, or translucent glass elsewhere.";
};

// P2657: r_latewarp also runs on Vulkan, on engines whose own description of it says so.
float() Gfx_LateWarpRuns =
{
	return Milk_Supported() || strstrofs(cvar_description("r_latewarp"), "Vulkan") >= 0;
};
// P2700: this engine's Presenter runs on Vulkan as well (r_latewarp.c keeps these words for us)
float() Gfx_LateWarpVkPresenter =
{
	return strstrofs(cvar_description("r_latewarp"), "OpenGL or Vulkan") >= 0;
};

/*
  P3038: WHAT THIS PC LACKS. One place for both menus: Gfx_Needs is about a whole row, Gfx_OptionNeeds about one of its
  values, and "" means it can be had. Whatever these name is drawn grey and takes no click. They speak only about the
  card, the driver, the system, the renderer and missing files; a setting that waits for another setting is a hint, not a
  lock. The engine's own words decide where it has any: a card's name is only used before NVIDIA's files are there to ask.
*/
string() Gfx_Card = { return Gfx_Said("vk_gpu_active") ? Gfx_Says("vk_gpu_active") : ""; };
float() Gfx_CardNvidia =
{
	local string s;
	s = Gfx_Card();
	return strstrofs(s, "NVIDIA") >= 0 || strstrofs(s, "GeForce") >= 0 || strstrofs(s, "Quadro") >= 0 || strstrofs(s, "Tesla") >= 0;
};
// A GeForce RTX's number (2080), 0 for a card without RTX, -1 when the name does not say (none yet, or a workstation card).
float() Gfx_CardRTX =
{
	local string s;
	local float i;
	s = Gfx_Card();
	if (s == "") return -1;
	i = strstrofs(s, "GeForce RTX ");
	if (i >= 0) return stof(substring(s, i + 12, 4));
	if (strstrofs(s, "GeForce") >= 0) return 0;
	return Gfx_CardNvidia() ? -1 : 0;
};
string() Gfx_ThisPC =
{
	local string s;
	s = Gfx_Card();
	if (s == "") s = "graphics card not known on OpenGL";
	return strcat(s, Gfx_OnWindows() ? ", Windows, " : (Gfx_SmoothHere() ? ", Linux, " : ", "), Milk_Supported() ? "OpenGL" : "Vulkan");
};

// Every other word means that DLSS or NR cannot run before the next video restart (engine vk_dlss.inc VK_DLSS_Failed).
float(string s) Gfx_DLSSRuns =
{
	return s == "" || s == "Ready" || s == "Active" || s == "Turn off MSAA" || s == "Turn off motion preview" ||
		s == "Unsupported view or size" || s == "Needs a render scale of 1 or less" || s == "Comparing: NR off";
};
float(string s) Gfx_DLSSFiles =
{
	if (!strncmp(s, "Missing Vulkan", 14)) return FALSE;
	return !strncmp(s, "Missing ", 8) || !strncmp(s, "Update fte-ngx", 14);
};
#ifdef CSQC
#define GFX_GETFILES "Needs files: main menu, Settings"
#else
#define GFX_GETFILES "Needs files: see Get DLSS files"
#endif

string(float row) Gfx_Needs =
{
	local float gl, rtx;
	local string s;

	gl = Milk_Supported();
	if (row == 51)
	{
		if (gl) return "Needs Vulkan and an RTX card";
		if (!Gfx_CardRTX()) return "Needs an NVIDIA RTX card";
		if (!Gfx_Said("vk_dlss_status")) return "";
		s = Gfx_Says("vk_dlss_status");
		if (Gfx_DLSSFiles(s)) return GFX_GETFILES;
		return Gfx_DLSSRuns(s) ? "" : s;
	}
	if (row == 53)
	{
		s = Gfx_Said("vk_dlss_nr_status") ? Gfx_Says("vk_dlss_nr_status") : "";
		if (Gfx_SmoothHere())
		if (gl || s == "Needs Windows Vulkan") return "Needs Windows and an RTX 50";
		if (gl) return "Needs Vulkan and an RTX 50 card";
		rtx = Gfx_CardRTX();
		if (rtx >= 0 && rtx < 5000) return "Needs an RTX 50 card";
		if (Gfx_DLSSFiles(s)) return GFX_GETFILES;
		return Gfx_DLSSRuns(s) ? "" : s;
	}
	if (row == 54)
	{
		if (gl) return "Needs Vulkan and RTX 40 or newer";
		rtx = Gfx_CardRTX();
		if (rtx >= 0 && rtx < 4000) return "Needs an RTX 40 card or newer";
		if (Gfx_OnWindows()) return "Turn it on in the NVIDIA app";
		s = Gfx_SmoothHere() ? Gfx_Says("vk_smooth_motion_status") : "";
		if (!strncmp(s, "Needs an RTX 40", 15)) return "Needs an RTX 40 card or newer";
		return (!strncmp(s, "Needs", 5) || !strncmp(s, "On by", 5)) ? s : "";
	}
	if (row == 52)
	{
		if (gl) return "Needs Vulkan";
		if (strstrofs(Gfx_Card(), "Intel") >= 0 || strstrofs(Gfx_Card(), "llvmpipe") >= 0) return "Needs an NVIDIA or AMD card";
		return "";
	}
	if (row == 58)
	{
		if (gl) return "Needs Vulkan and an HDR monitor";
		// The engine looks when it makes the window, whether HDR is asked for or not.
		if (Gfx_Said("vk_hdr_status"))
		if (Gfx_Says("vk_hdr_status") == "Your desktop offers no HDR") return "Needs an HDR monitor with HDR on";
		return "";
	}
	if (row == 61) return Gfx_HalfRateLock();
	if (row == 56 || row == 57 || row == 59 || row == 60) return gl ? "Needs Vulkan" : "";
	return "";
};

// One value of a row that otherwise works. The first word names it, so the line can stand beside the row.
string(float row, float value) Gfx_OptionNeeds =
{
	local string s;
	if (row == 43 && value >= 3)
	if (Gfx_Said("vk_fsr_status"))
	{
		if (Milk_Supported()) return value >= 4 ? "FSR 3.1 and 4 need Vulkan" : "FSR 3.1 needs Vulkan";
		s = Gfx_Says("vk_fsr_status");
		if (!strncmp(s, "Needs a Vulkan", 14)) return "FSR 3.1+ needs a Vulkan 1.2 driver";
		if (!strncmp(s, "This graphics card", 18)) return "This card can't run FSR 3.1 or 4";
		if (value < 4) return "";
		s = Gfx_Said("vk_fsr4_status") ? Gfx_Says("vk_fsr4_status") : "";
		if (s == "Ready") return "";
		if (s == "") return Gfx_OnWindows() ? "FSR 4 needs a Radeon RX 6000+" : "FSR 4 needs Windows, RX 6000+";
		if (s == "Installed") return "Restart video to use FSR 4";
#ifdef CSQC
		if (s == "Not installed") return "FSR 4: install it in the main menu, Settings";
#else
		if (s == "Not installed") return "FSR 4: see Get FSR 4 below";
#endif
		return strcat("FSR 4: ", s);
	}
	if (row == 52 && value == 2)
	if (Gfx_Card() != "" && !Gfx_CardNvidia()) return "Boost is for NVIDIA cards";
	if (row == GFX_LW_FIRST && value == 2)
	if (Gfx_OnWindows()) return "Presenter needs Linux with Wayland";
	return "";
};

string(string s, float n, string sep) Gfx_Field;
string(float row) Gfx_Def;
// The row's values that cannot be picked, a bit each (1, 2, 4...). `lock`: Gfx_Needs' answer. Off can always be picked
// while something else is saved: a leftover `vk_dlss_nr 3` costs frame rate even where NR cannot run (P2959).
float(float row, string lock, float cur) Gfx_Dead =
{
	local float i, bit, dead;
	local string vals, v;
	if (lock == "" && row != 43 && row != 52 && row != GFX_LW_FIRST) return 0;
	vals = Gfx_Field(Gfx_Def(row), 2, "|");
	dead = 0;
	bit = 1;
	for (i = 0; ; i = i + 1)
	{
		v = Gfx_Field(vals, i, " ");
		if (v == "") break;
		if (lock != "" || Gfx_OptionNeeds(row, stof(v)) != "") dead = dead | bit;
		bit = bit * 2;
	}
	if (lock != "" && cur > 0)
	if (Gfx_Field(Gfx_Field(Gfx_Def(row), 3, "|"), 0, ";") == "Off") dead = dead - 1;
	return dead;
};
float(float dead, float i) Gfx_IsDead = { return floor(dead / pow(2, i)) & 1; };
// The next value from cur that can be picked, or -1. n values; dir -1 or 1; wrap goes round the ends.
float(float dead, float cur, float dir, float n, float wrap) Gfx_StepLive =
{
	local float i, k;
	i = cur;
	for (k = 1; k < n; k = k + 1)
	{
		i = i + dir;
		if (i < 0 || i >= n)
		{
			if (!wrap) return -1;
			i = (i < 0) ? n - 1 : 0;
		}
		if (!Gfx_IsDead(dead, i)) return i;
	}
	return -1;
};
// What to write beside a row that works but has a value this PC cannot have.
string(float row) Gfx_OptionNote =
{
	if (row == 43) return Gfx_OptionNeeds(row, 4);
	if (row == 52 || row == GFX_LW_FIRST) return Gfx_OptionNeeds(row, 2);
	return "";
};

string(float row) Gfx_Def =
{
	// -- page 1: surface policy ---------------------------------------------
	// P1423: field 2 runs fastest -> fullest (the menu shows the position, "3/6"); costs from the
	// plugin's own descriptions (mod_vbsp.c hl2_water / hl2_refract). Rows without a cost keep their order.
	// Plugin_GetCvar drops CVAR_SHADERSYSTEM; the renderer re-registers the material rows
	// with it (Water, dither; Patch 894 the rest). `e` marks a row live only on such an engine.
	if (row == 1)
	{
		if (cvar_type("vk_source_effects_active"))
		{
			if (ui_gfx_waterscreen && ui_gfx_waterbudget)
				return strcat("hl2_water|Water|-1 3 0 4 5 1 2|Renderer default;Dithered;Flat sheet;Budget (no captures);Screen-space;Cheap reflect;Full reflect||", Gfx_WaterNote());
			if (ui_gfx_waterbudget)
				return strcat("hl2_water|Water|-1 3 0 4 1 2|Renderer default;Dithered;Flat sheet;Budget (no captures);Cheap reflect;Full reflect||", Gfx_WaterNote());
			return strcat("hl2_water|Water|-1 3 0 1 2|Renderer default;Dithered;Flat sheet;Cheap reflect;Full reflect|*|", Gfx_WaterNote());
		}
		if (ui_gfx_waterscreen && ui_gfx_waterbudget)
			return "hl2_water|Water|3 0 4 5 1 2|Dithered;Flat sheet;Budget (no captures);Screen-space;Cheap reflect;Full reflect||How water surfaces draw, cheapest first. The reflection modes cost the most.";
		if (ui_gfx_waterbudget)
			return "hl2_water|Water|3 0 4 1 2|Dithered;Flat sheet;Budget (no captures);Cheap reflect;Full reflect||How water surfaces draw, cheapest first. The reflection modes cost the most.";
		return "hl2_water|Water|3 0 1 2|Dithered;Flat sheet;Cheap reflect;Full reflect|*|How water surfaces draw, cheapest first. The reflection modes cost the most.";
	}
	// Patch 900: 2 dithers only a pane with its own texture (P859); 879 of the 1,047 pak Refract
	// VMTs in the 1,926-map library have none -- surf_boreas's ice among them -- and draw as 0.
	if (row == 2)
	{
		if (cvar_type("vk_source_effects_active"))
			return strcat("hl2_refract|Glass|-1 2 0 1|Renderer default;Dithered if textured;Translucent;Refracting|*|", Gfx_GlassNote());
		return "hl2_refract|Glass|2 0 1|Dithered if textured;Translucent;Refracting|*|How refracting glass and ice draw. Dithered applies to panes with their own texture; the rest draw translucent.";
	}
	if (row == 3)  return "hl2_translucent|Translucent|0 1|Opaque;As authored|e|See-through world materials: windows, grates, railings. Opaque stops sorting them, which is what they cost on maps with a lot of glass.";
	/*
	  BUILD 33, and it belongs on this page because it is the same kind of thing
	  as the three above it: one read at material generation (mat_vmt.c:1114).
	  Its requested CVAR_SHADERSYSTEM flag is masked by Plugin_GetCvar; Patch 894
	  gives it a renderer-owned one, but no flipbook was in its arm, so the `*` stays.

	  Patch 195 is what made it work -- img_vtf.c had `frames = 1;//vtf->numframes;`,
	  so a 331-frame flipbook like surf_demise's smoke could not cycle no matter
	  what the material asked for.  It defaults to 0, which means that until this
	  row existed the feature was both off and unreachable.
	*/
	if (row == 4)  return "hl2_animated|Animated|0 1|Off;On|*|Lets flipbook textures (smoke, screens, flowing sheets) play their frames.";
	if (row == 5)  return "hl2_dither_alpha|Dither scale|0.15 0.30 0.55 0.80 1|15%;30%;55%;80%;100%|*|How see-through dithered water and glass are, as a share of each material's own amount.";
	if (row == 6)  return "hl2_dither_force|Dither level|0 0.15 0.25 0.40 0.55 0.70 0.85 1|Per material;15%;25%;40%;55%;70%;85%;100%|*|One see-through level for every dithered material, replacing their own amounts.";
	/*
	  BUILD 20: marked map-latched, which it should always have been.

	  It clears $envmap while a material is GENERATED, so it takes effect only on
	  materials generated after the change -- and a shader that already loaded a
	  reflectcube keeps it across a regenerate, because Shader_Reset preserves
	  defaulttextures.  So "off" on an already-loaded map is partial at best, and
	  a row that claims to be instant when it is not is the exact failure this
	  whole `*` convention exists to prevent.  Reflections (row 8) is the one to
	  reach for if you want it off NOW.
	  Patch 894: with the renderer's flag a live 0 and 1 each matched a `retry` at surf_demise
	  save 3, but a retry keeps the BSP, and whether a batch keeps its cubemap is decided at
	  map load (Mod_Batches_Build) -- so a map loaded with it off still needs one.
	*/
	if (row == 7)  return "hl2_envmap|Env maps|0 1|Off;On|*|Materials' own reflections, decided when a material is built. Reflections switches them off at once.";

	// -- page 2: reflections and surface detail -------------------------------
	/*
	  The master of the two rows below it, and it sits above them for that reason.

	  Env maps and Cubemaps both act while the map or the material is being
	  BUILT, so neither can reach a material that is already built -- which is
	  what "both off and one map still reflects" turned out to be.  This one is
	  in the renderer, at the point of use, so it applies to the next frame and
	  cannot be outrun by a cached BSP or a stale shader.  Not latched, and the
	  missing `*` is the honest claim rather than an omission.
	*/
	if (row == 8)  return "r_reflectcube|Reflections|0 1|Off;On||Cubemap reflections on every surface, switched where they are drawn: applies on the next frame.";
	if (row == 9)  return "hl2_cubemaps|Cubemaps|0 1|Off;On|*|The map's baked env_cubemap reflections. Off leaves reflective surfaces flat, which is cheaper.";
	/*
	  Works, and stays ungreyed -- but it does NOT reach Water or Refract
	  surfaces: mat_vmt.c:984 excludes those two material types by name, so
	  glass and water keep their normal maps whatever this row says.  Noted
	  here and in default.cfg rather than dimmed. It controls ordinary materials
	  when they are generated; the masked shader-system flag means cached ones
	  need a rebuild, hence the *.
	*/
	if (row == 10) return "hl2_bumpmap|Bump maps|0 1|Off;On|*|Normal maps on ordinary materials. Water and glass keep theirs.";
	if (row == 11) return "vbsp_skyroom|3D skybox|0 1|Off;On||The map's 3D skybox: the miniature scene drawn behind the sky.";
	/*
	  BUILD 33: GAINED ITS `*`, which it should have had from the start.

	  Read once, at cl_decals.qc:195, during the entity-lump walk -- so at map
	  load.  The comment there says so outright ("vbsp_decals 0 no longer skips
	  the walk, it only skips the PLACING"), and this table went on claiming the
	  row was instant.  That is exactly the failure the `*` convention exists to
	  prevent, committed by the convention's own table.
	*/
	if (row == 12) return "vbsp_decals|Decals|0 1|Off;On|*|The map's decal entities: stains, sprays, signs.";

	// -- page 3: what the map LOAD builds -------------------------------------
	/*
	  OVERLAYS is the map's OTHER kind of decal -- the ones VBSP bakes into
	  lump 45 as oriented quads instead of writing as entities.  230 of the 1310
	  shipped maps carry them and none of them drew until Patch 246.

	  THE ROW IS ON vbsp_overlays, AND THAT IS DELIBERATE.  There are two switches
	  and only one of them can work from this menu:

	    vbsp_overlays   read by the CSQC entity walk, once per map load.  Reload map
	                  restarts the map, which re-initialises CSQC, so the walk
	                  runs again and the row applies.  Hence the `*`.
	    hl2_overlays  read inside the BSP loader, which Reload map does NOT re-run:
	                  `retry` is `map_restart`, and Mod_ForName hands back the
	                  CACHED world model unless the .bsp's mtime moved.  So no
	                  amount of pressing 7 can change it, and it is console-only
	                  for the same reason hl2_displacement_scale is.

	  Measured, not reasoned: with developer 1 the loader prints "VBSP: <map>:
	  N of N baked overlays synthesised", and that line appears exactly once --
	  on the first load -- however many times you press 7.  Which also means
	  every `*` row below that is read at BSP-load time has the same problem;
	  that is a separate defect and is not fixed here.
	  Patch 894: a toggle now re-runs Decal_LoadForMap on the same map (handles kept and
	  removed), measured live == a retry on surf_rise (103 of its 105 overlays placed).
	*/
	if (row == 13) return "vbsp_overlays|Overlays|0 1|Off;On||Decals baked into the map file (info_overlay): signs, trims, ground detail.";

	/*
	  SPRITES and SPOTLIGHTS, Patch 248.  Source's sprite entities, which were
	  point entities and so were being dropped whole -- 34909 of them across 551
	  maps, none of which had ever drawn.

	  Both are read by the CSQC entity walk, exactly like Overlays above, so key
	  7 genuinely applies them and the `*` is honest on both rows.

	  TWO ROWS AND NOT ONE, because they are different purchases.  Sprites are
	  11232 small quads -- the lamp glows, the fires, the flat billboard trees --
	  and mostly cost fill.  Spotlights are 23677 LARGE additive light shafts,
	  the single biggest class in the family, on 413 maps; they are much more
	  likely to be the thing somebody wants gone, and folding them into one
	  switch would have meant losing every glow to turn off the shafts.
	*/
	if (row == 14) return "vbsp_sprites|Sprites|0 1|Off;On||Lamp glows, fires and flat billboard sprites.";    // Patch 894: re-run live
	if (row == 15) return "vbsp_spotlights|Light shafts|0 1|Off;On|*|The large additive beams of the map's spotlights.";

	/*
	  BUILD 33, and the one row on this page that is NOT map-latched: read per
	  prop per frame in VBSP_PrepareFrame (mod_vbsp.c:4790), so it bites at once.

	  It is also the largest framerate dial in the family, which is why it was
	  worth finding.  Patch 193 measured surf_demise's start: 2350 static props,
	  every one declaring FadeMaxDist 0, median distance 24,185 units -- 4.11M of
	  the frame's 5.2M draw indices, 25.6ms of its 26.9ms.  Opaque batches across
	  this row's own value list, from the same viewpoint:

	      Unlimited  27163      12k  15618      4k  5923
	          20k    20227       8k  11590

	  CVAR_ARCHIVE in the plugin, and the ONLY member of the family that is --
	  see the seta note on Gfx_Cycle for what build 33 did about the other 22.
	*/
	if (row == 16) return "hl2_propdist|Prop distance|4000 8000 12000 20000 0|4k;8k;12k;20k;Unlimited||How far away static props still draw. The biggest frame-rate setting on prop-heavy maps.";
	if (row == 17) return "hl2_hidetools|Tool brushes|1 0|Hidden;Shown|*|Clip, nodraw, skip and hint brushes, hidden as in Source. Shown helps work out why a route is blocked, until the game restarts.";
	if (row == 18) return "hl2_areaportals|Areaportals|0 1|Closed;Open|*|How the map's areaportals start. Open is what Source does; Closed can seal whole areas off.";
	if (row == 19) return "hl2_propcollision|Prop collide|0 1 2 3|None;VPhysics;Bbox;Mesh|*|How props collide. The server decides this: it changes only with sv_cheats.";
	if (row == 20) return "hl2_dispcollision|Disp collide|0 1|None;Normal|*|Collision on displacement terrain. The server decides this: it changes only with sv_cheats.";
	// Which of a map's two lighting lumps the BSP parse READS, so it belongs
	// with the load rather than with the prop lighting on the next page.
	if (row == 21) return "hl2_favour_ldr|Lightmap|0 1|HDR;LDR|*|Which of the map's two lightmaps to load. LDR can look less washed out on brightly lit maps.";

	// -- page 4: prop and model lighting --------------------------------------
	/*
	  All five are marked `*` and all five deserve it -- but only one for the
	  reason you would guess.  hl2_lt_baked_scale is read at BSP load.  The other
	  four are read PER MODEL PER FRAME (VBSP_LightPointValues), so on the
	  plugin's own account they ought to apply instantly, and its registration
	  comment at mod_vbsp.c:6283 still says they do.

	  They do not, and the reason is on this side of the fence: r_modellight_cache
	  (default 1, renderer.c:187) reuses a prop's light sample until the prop
	  moves or r_modellight_seq bumps, and NOTHING bumps that when an hl2_lt_*
	  cvar changes.  So on a map with no animated lightstyles they sit visibly
	  still until a reload.  The `*` is right; the plugin's comment is what is
	  wrong.  Recorded because a future reader will otherwise "correct" the mark
	  and make the menu lie again.
	*/
	if (row == 22) return "hl2_lt_baked|Prop light|0 1 2|Ambient cube;Bake, one colour;Bake per vertex|*|How static props are lit: the area's ambient light, one colour from the map's bake, or the bake per vertex as Source draws it.";   // P1566: 2 (default) was unreachable
	if (row == 23) return "hl2_lt_baked_scale|Prop bright|1 2 3|Raw;x2;x3|*|Brightness of the baked prop lighting. x2 matches the world's lightmaps.";
	if (row == 24) return "hl2_lt_min|Prop ambient|0 8 16 32 64|Off;8;16;32;64|*|A floor under model lighting, so props in dark corners stay visible.";
	if (row == 25) return "hl2_lt_scale|Model light|160 200 255 320|160;200;255;320|*|Overall model brightness. 255 maps a fully lit model to white.";
	if (row == 26) return "hl2_lt_srgb_mag|Model gamma|0 1|Linear;sRGB|*|Whether model lighting gets the sRGB encode Source's lighting expects.";
	/*
	  The map's own fog.  Appended rather than slotted in next to `3D skybox`
	  where it belongs by subject, because these rows are addressed BY NUMBER --
	  `gfx_menu cycle N` takes one, and ui_gfx_page remembers a position across
	  builds -- so inserting in the middle silently moves every row below it
	  under someone's cursor.  Grouping is not worth that.
	*/
	if (row == 27) return "vbsp_fog|Map fog|0 1|Off;On||The map's own fog.";
	/*
	  Build 49.  Appended for the reason the block above gives, not slotted in
	  beside `Map fog` where it belongs by subject -- these rows are addressed
	  BY NUMBER and ui_gfx_page remembers a position across builds.
	*/
	if (row == 28) return "vbsp_emit|Map particles|0 1|Off;On||The map's dust motes, smoke stacks, steam and particle systems.";
	if (row == 29) return "vbsp_sun|Sun|0 1|Off;On||The map's sun disc and glow.";       // Patch 874, cl_sun.qc
	if (row == 30) return "vbsp_ropes|Ropes|0 1|Off;On||The map's ropes and cables.";   // cl_ropes.qc
	// Patch 898's 2x was the default until Patch 1376 made it 1x with MSAA.  Live, the next frame.
	// P2365: below 1x are FSR 1's presets (Performance 0.5, Balanced 0.59, Quality 0.67, Ultra Quality 0.77); r_upscale (row 43).
	// P2710: 0.33 is the smallest DLSS takes.
	if (row == 31 && Gfx_DLSSScaled())
		return "r_renderscale|Render scale|0.33 0.5 0.59 0.67 0.77 1 1.5 2|0.33x;0.5x;0.59x;0.67x;0.77x;1x;1.5x;2x||The scene's resolution against the screen's. Below 1x draws fewer pixels and upscales them (see Upscaler and NVIDIA DLSS): faster, softer. Above 1x draws more and scales them down: sharper, much slower.";
	if (row == 31) return "r_renderscale|Render scale|0.5 0.59 0.67 0.77 1 1.5 2|0.5x;0.59x;0.67x;0.77x;1x;1.5x;2x||The scene's resolution against the screen's. Below 1x draws fewer pixels and upscales them (see Upscaler): faster, softer. Above 1x draws more and scales them down: sharper, much slower.";
	// Patch 1376: P1260's scene target and P1276's capture target read these every frame.
	if (row == 32) return "vid_multisample|Anti-aliasing|0 2 4 8|Off;2x;4x;8x||Multisample anti-aliasing on the scene's edges.";
	if (row == 33) return "r_reflectmultisample|Reflection AA|0 2 4 -1|Off;2x;4x;As screen||Anti-aliasing on water and glass reflections.";
	// P1423: the movers csprogs poses every frame -- passable func_tracktrains and their riders (cl_trk.qc),
	// non-solid func_rotating / func_movelinear chains (cl_spin.qc). Off skips their posing and drawing;
	// solid movers are the server's and always draw (you can hit them). Live, the next frame.
	if (row == 34) return "vbsp_movers|Movers|0 1|Off;On||Decorative movers your game animates (passable trains, spinners). Solid movers are the server's and always draw.";
	// P1398's rate: how often a MOVING model re-samples the world's light (0 = every frame it moves). surf_centipedes
	// skull swarm (tools/p1423-gfxmenu.md): 0.25/s 2.40 ms, 1/s 2.38, 4/s 2.50, every frame 5.5 -- nothing below 1/s.
	if (row == 35) return "r_modellight_moverate|Mover light|1 4 0|1/s;4/s;Every frame||How often a moving model re-reads the world's light. Every frame costs the most.";
	// P1458: env_lightglow flares have their own switch (cl_main.qc), so Sprites off left them on and a
	// reload faded them back in. surf_fairy (460 glows): off 273/140/122 fps against 230/93/74 (P1456 notes).
	if (row == 36) return "vbsp_lightglow|Light glows|0 1|Off;On||Glow flares around lamps (env_lightglow).";
	// P1459: engine master switch; Off drops bloom, the map's colour grade, FXAA, r_postprocshader and
	// the underwater warp. Gamma is not a post effect here and stays. Live, the next frame.
	if (row == 37) return "r_postprocess|Post-process|0 1|Off;On||Bloom, the map's colour grade, FXAA and the underwater warp. Gamma stays.";
	if (row == 50) return "r_bloom|Bloom|-1 0 0.5 1|Default;Off;Half;Full||Soft glow around bright surfaces. Default follows the renderer and map. On Source maps with HDR lighting, Half and Full scale the map's glow. Requires Post-process.";
	// P2880: the engine's scale on lightmaps and model light. Settings has the same as a slider.
	if (row == 55) return "r_mapbrightness|Brightness|0.5 0.75 1 1.25 1.5 2 2.5 3|0.5x;0.75x;1x;1.25x;1.5x;2x;2.5x;3x||Scales the map's own light. 1x is how the map was made; 1.5x or 2x lights up a dark one. Black stays black. light_here in the console says how much light a spot has.";
	// P2959: engine vk_scene_10bit. Live; the engine builds its Vulkan pipelines again, a hitch.
	if (row == 56) return "vk_scene_10bit|Colour depth|0 1|16-bit;10-bit||10-bit is faster, 16-bit glows a little more. You see it at the edges of very bright light on maps with HDR light, and some of those maps are a little brighter in 10-bit. The game stutters for a moment when you switch. Vulkan only.";
	// P3012: engine vk_hdr, _white and _peak. The first makes the window again, the others are live.
	if (row == 58) return "vk_hdr|HDR monitor|0 1|Off;On||Shows lights, sun and glow brighter than white on an HDR monitor. The rest of the picture stays as it was. Turn HDR on in your desktop's display settings first. On Linux it needs Wayland. Screenshots stay normal pictures. Vulkan only.";
	if (row == 59) return "vk_hdr_white|HDR white level|100 150 203 250 300 400|100;150;203;250;300;400||How bright white is, in nits: the menus and the normal part of the picture. Higher is brighter, but leaves less room above it for lights.";
	if (row == 60) return "vk_hdr_peak|HDR peak|400 600 800 1000 1500 2000|400;600;800;1000;1500;2000||The brightest your monitor can show, in nits. Its box or a review says it: HDR400 is 400, HDR600 is 600. Too high and the brightest lights lose their detail.";
	// P3025: engine r_halfrate, Vulkan. Live, but the engine builds its shaders again.
	if (row == 61) return "r_halfrate|Half-rate shading|0 1|Off;On||Faster on a weaker card, textures a little softer. Walls, props and water are shaded once for every four pixels; edges, fences, text and menus stay sharp. The game stutters for a moment when you switch. Source maps on Vulkan only.";
	if (row == 38)
	{
		local string shadowdefault;
		shadowdefault = "";
		if (cvar_type("r_shadows")) shadowdefault = cvar_defstring("r_shadows");
		// P2394: an engine with r_shadows_active defaults OpenGL to shadow maps too.
		if (!strcmp(shadowdefault, "-1") && cvar_type("r_shadows_active"))
			return "r_shadows|Shadows|-1 0 1 2|Renderer default;Off;Blobs;Shadow maps||Real-time shadows, not the map's baked lighting. Renderer default: shadow maps. Blobs: a dark spot under players and models.";
		if (!strcmp(shadowdefault, "-1"))
			return "r_shadows|Shadows|-1 0 1 2|Renderer default;Off;Blobs;Shadow maps||Real-time shadows, not the map's baked lighting. Renderer default: off on OpenGL, shadow maps on Vulkan.";
		return "r_shadows|Shadows|0 1 2|Off;Blobs;Shadow maps||Real-time shadows, not the map's baked lighting. Older Vulkan clients may still draw their default Source shadows at Off.";
	}
	if (row == 39) return "r_shadows_worldcast|World shadows|0 1|Off;On||Let eligible Source map geometry (the BSP) cast into the sun shadow maps. Off keeps baked shadows and does not turn off supported player or prop casters.";
	if (row == 40) return "r_shadows_casters|Model casters|1 2 0|Players only;Automatic;All models||Shadow maps: Automatic is players only on GoldSrc and all eligible models elsewhere. World geometry and moving brush entities have separate rules.";
	// P2276: engine speed blur (OpenGL). Live, the next frame; no pass below r_speedblur_minspeed.
	if (row == 41) return "r_speedblur|Speed blur|0 1|Off;On||Motion blur from your own speed, for the sense of it: near walls and ramps streak, never your turns, and where you are heading stays sharp. Starts at r_speedblur_minspeed (900 u/s); r_speedblur_shutter sets the strength.";
	// P2308: the hl2 plugin's detail-prop distance (live; vmt/detail and the cell cull read it).
	if (row == 44) return "r_latewarp|Mode|0 1 2|Off;Late look;Presenter||Late look reads the mouse just before each swap. Presenter also shows new pictures between frames, turned to your mouse and moved along: for when your FPS is below your monitor. It needs Linux with Wayland. Elsewhere it is Late look. A recorded run keeps its starting mode.";
	if (row == 51 && Gfx_DLSSScaled())
		return "vk_dlss|NVIDIA DLSS|0 1|Off;On||NVIDIA's upscaler. Render scale sets the resolution it starts from: lower is faster. At 1x it only smooths edges. It replaces Upscaler and Anti-aliasing. Needs an RTX card, Vulkan and NVIDIA's files, which WOS-Launcher downloads (press D on its Play screen).";
	if (row == 51) return "vk_dlss|DLSS SR|0 2 1 3 4 5|Off;DLAA;Quality;Balanced;Performance;Ultra||NVIDIA Super Resolution upscales. DLAA smooths edges at full size. Needs RTX, Vulkan and MSAA off. Put the companion and SR runtime in dlss next to the game executable. Restart the game.";
	if (row == 53) return "vk_dlss_nr|DLSS 5 NR|0 1 2 3|Off;Subtle;Medium;Full||NVIDIA Neural Rendering: AI lighting, with or without SR. Full is the whole effect; Subtle is a third of it and hard to see. Needs the Windows game (Proton works), Vulkan and an RTX 50 card, and three files in the dlss folder: see Setup guide.";
	// P3005: a style NVIDIA's file takes with every frame; RTX Remix has the same three. Row only while NR runs.
	if (row == 57) return "vk_dlss_nr_model|DLSS 5 NR model|0 1 2|A;B;C||Three looks from NVIDIA for Neural Rendering. Which one suits depends on the map, so try them there. DLSS 5 NR shows how much the chosen one changes the picture.";
	if (row == 52) return "vk_reflex|Reflex / Anti-Lag|0 1 2|Off;On;On + Boost||Holds each frame back until the graphics card is ready for it, so your mouse is read later. Vulkan only: NVIDIA Reflex, or AMD Anti-Lag 2 on Radeon cards whose driver has it. Boost also keeps an NVIDIA card's clock up.";
	if (row == 54) return "vk_smooth_motion|Frame generation|0 1|Off;On||NVIDIA Smooth Motion: your card shows a generated frame between every two real ones, so motion looks smoother. It adds a little input lag, and the fps counter still shows the real frames. Vulkan with an RTX 40 series card or newer.";
	if (row == 45)
	{
		local float cap;
		local string values, names;

		cap = -20;
		if (cvar_type("r_latewarp_cap")) cap = cvar("r_latewarp_cap");
		values = "0 -10 -20 150 240 300 340 600";
		names = "Off;Hz - 10;Hz - 20;150 FPS;240 FPS;300 FPS;340 FPS;600 FPS";
		// A saved custom rate is not Off. Include it until a preset replaces it.
		if (strstrofs(strcat(" ", values, " "), sprintf(" %g ", cap)) < 0)
		{
			values = sprintf("%s %g", values, cap);
			names = strcat(names, ";", (cap > 0) ? sprintf("%g FPS", cap) : sprintf("Hz - %g", -cap));
		}
		return strcat("r_latewarp_cap|Presenter cap|", values, "|", names,
			"||Hz offsets need Adaptive Sync. At 360 Hz, Hz - 20 means 340 FPS. A lower game cap stays in effect. Fixed FPS limits just the presenter. Turn off Sync wait to pace by that cap alone.");
	}
	if (row == 46) return "r_latewarp_vsync|Sync wait|0 1|Off;On||Wait for a compositor callback between presentations. Automatic pacing skips the wait when an adaptive cap is active. This does not change the game's VSync setting.";
	if (row == 47) return "r_latewarp_overscan|Overscan|0 5 10 15 20 25|Off;5%;10%;15%;20%;25%||Draw extra scenery at each edge to reduce stretching on fast turns. More costs GPU time. The visible field of view and HUD size stay the same. OpenGL only.";
	if (row == 48) return "r_latewarp_posgrid|Depth grid|32 16 8 4 2|32 px;16 px;8 px;4 px;2 px||Spacing of depth samples used to move the view. Smaller cells give finer detail but take more GPU time. Start with 8 px. OpenGL only: Vulkan follows every pixel.";
	if (row == 49) return "r_latewarp_viewmodel|Viewmodel|0 1|Turn with scene;Hold steady||Hold the first-person model in place while the world moves. Applies to both Late look and Presenter.";
	if (row == 42) return "hl2_detail_dist|Grass distance|1 1.5 2 3 4|1x;1.5x;2x;3x;4x||How far the grass and small plants some maps scatter on the ground still draw, as a multiple of the map's own distance. Farther costs frame rate on grassy maps.";
	// P2365: engine r_upscale (OpenGL; Vulkan since P2371); r_upscale_sharpen sets RCAS's strength. Live, the next frame.
	// P2697: FSR 3.1 and 4 on a Vulkan engine that has them; 4 only where vk_fsr4_status says the PC could run it.
	// P3038: always all four, so a player can see what there is; Gfx_OptionNeeds greys what this PC cannot run.
	if (row == 43 && Gfx_Said("vk_fsr_status"))
		return strcat("r_upscale|Upscaler (FSR)|0 1 3 4|Bilinear;FSR 1;FSR 3.1;FSR 4||",
			"How a render scale below 1x is stretched to your screen. Bilinear is plain and blurry, FSR 1 sharpens. FSR 3.1 rebuilds detail from earlier frames and smooths edges, also at 1x; it needs Anti-aliasing Off and costs more frame rate. ",
			"FSR 4 is AMD's machine learning version: Windows, a Radeon RX 6000 or newer and AMD's files, which Get FSR 4 in Settings installs. r_upscale_sharpen (0 to 1) sets the sharpening.");
	if (row == 43) return "r_upscale|Upscaler (FSR)|0 1|Bilinear;AMD FSR 1||How a render scale below 1x is stretched to your screen. FSR 1 keeps edges sharp and sharpens the result (r_upscale_sharpen, 0 to 1); bilinear is plain and blurrier. FSR 3.1 needs Vulkan.";

	return "";
};

/*
  The nth `sep`-separated field of s.

  Hand-rolled rather than tokenize()d because tokenize splits on whitespace and
  two of the five fields contain spaces on purpose.  A dozen lines buys the
  one-line row definitions above, which is a trade worth making once.

  strstrofs rather than a substring(s,i,1) scan: this runs six times a frame
  while the menu is up, and a per-character scan would mint ninety temporary
  strings per field where one builtin call per separator does.  The end of the
  string terminates the last field, so a definition needs no trailing separator
  and row 20 reads the same as row 1.
*/
string(string s, float n, string sep) Gfx_Field =
{
	local float start, e;

	start = 0;
	while (n > 0)
	{
		e = strstrofs(s, sep, start);
		if (e < 0)
			return "";          // fewer fields than asked for
		start = e + 1;
		n = n - 1;
	}

	e = strstrofs(s, sep, start);
	if (e < 0)
		return substring(s, start, -1);
	return substring(s, start, e - start);
};

#ifdef MENU
string(string command, optional float bindmap) findkeysforcommandex = #0:findkeysforcommandex;
#endif

string() Gfx_DLSSCompareHint =
{
	local string k;
	k = "";
	if (checkbuiltin(findkeysforcommandex))
		k = Gfx_Field(findkeysforcommandex("+dlss_compare"), 0, " ");
	if (k == "") return "Set Compare DLSS NR in Key bindings";
	return strcat("Hold ", strtoupper(k), " to compare without NR");
};

#ifdef CSQC
string(float row) Gfx_Cvar  = { return Gfx_Field(Gfx_Def(row), 0, "|"); };
string(float row) Gfx_Label = { return Gfx_Field(Gfx_Def(row), 1, "|"); };
#endif

// Rows needing a material rebuild or fresh map/client load. Readback alone
// does not prove the cached appearance changed; retry may reuse BSP data.
#define GFX_TYPEFLAG_ENGINE 8	// CVAR_TYPEFLAG_ENGINE (pr_common.h): not user/plugin-created

float(string def) Gfx_DefNeedsReload =
{
	local string m;

	m = Gfx_Field(def, 4, "|");
	if (m == "e")
		return !(cvar_type(Gfx_Field(def, 0, "|")) & GFX_TYPEFLAG_ENGINE);
	return m == "*";
};

/*
  Which entry of the row's value list the cvar is currently sitting on.

  NEAREST, not equal, because the cvar can hold anything -- someone may have
  typed hl2_dither_alpha 0.42 -- and an exact match would then never be found,
  so the row would read as its first entry and cycle from there forever.
*/
float(string vals, float cur) Gfx_Nearest =
{
	local float n, i, best, bestd, d;

	n = tokenize(vals);
	if (n < 1)
		return -1;

	best  = 0;
	bestd = 1000000000;
	for (i = 0; i < n; i = i + 1)
	{
		d = stof(argv(i)) - cur;
		if (d < 0) d = 0 - d;
		if (d < bestd) { bestd = d; best = i; }
	}
	return best;
};

/*
  P1566: the panel's tabs, by subject. Rows keep their numbers (`gfx_menu cycle N`); a tab is a list of
  them. The two collision rows show only where cheats are on: anywhere else they are latched and inert.
*/
#define GFX_TABS 7

string(float tab) Gfx_TabName =
{
	if (tab == 0) return "Performance";
	if (tab == 1) return "Water and glass";
	if (tab == 2) return "Reflections";
	if (tab == 3) return "Atmosphere";
	if (tab == 4) return "Map detail";
	if (tab == GFX_LW_TAB) return "LateWarp";
	return "Lighting";
};

#ifdef CSQC
float() Gfx_Cheats =
{
	return serverkey("*cheats") == "on" || cvar("sv_cheats");
};
#endif

string(float tab) Gfx_TabRows =
{
	if (tab == 0) return Gfx_NRHere() ? "31 43 51 53 57 32 33 61 56 58 59 60 16 37 50 41 34 35" : "31 43 51 53 32 33 61 56 58 59 60 16 37 50 41 34 35";
	if (tab == GFX_LW_TAB) return Gfx_SmoothHere() ? "44 49 45 46 47 48 52 54" : "44 49 45 46 47 48 52";
	if (tab == 1) return "1 2 3 5 6";
	if (tab == 2) return "8 9 7 10";
	if (tab == 3) return "11 27 29 28 36 15";
	if (tab == 4)
	{
#ifdef CSQC
		if (Gfx_Cheats())
			return "14 12 13 30 42 4 17 18 19 20";
#endif
		return "14 12 13 30 42 4 17 18";
	}
	if (cvar_type("r_mapbrightness") & 16) return "55 38 39 40 21 22 23 24 25 26";      // HASDESCRIPTION: this engine has it
	return "38 39 40 21 22 23 24 25 26";
};

/*
  P2465: Reset all (the panel's footer, Settings > Graphics): each row back to what a fresh install
  starts with. That is cvar_defstring: cvar_lockdefaults makes default.cfg's `set` the default, and an
  engine or plugin registration keeps its own default under an earlier saved value (cvar.c Cvar_Register).
  The vbsp_* switches are CSQC's registercvar("1"), which leaves a cvar a saved `seta` already made alone,
  default included, so they use their registered 1. "" = leave the row: the server's collision rows, a
  cvar this engine lacks (or a CSQC switch not registered yet, which will start On), read-only, or
  LateWarp without its builtin.
*/
float gfx_resetreload;          // after Gfx_ResetAll: how many changed rows need a reload (*)

string(float row) Gfx_DefaultValue =
{
	local string cv;
	local float flags;

	cv = Gfx_Field(Gfx_Def(row), 0, "|");
	flags = cvar_type(cv);
	if (cv == "" || row == 19 || row == 20 || !flags || (flags & 32))   // 32: CVAR_TYPEFLAG_READONLY
		return "";
	if (!strncmp(cv, "vbsp_", 5))
		return "1";
	if ((row >= 38 || row == 35 || row == 37) && !(flags & 16))         // 16: HASDESCRIPTION; a seta'd stand-in
		return "";
	if (row >= GFX_LW_FIRST && row <= GFX_LW_LAST && !checkbuiltin(latewarp_option))
		return "";
	return cvar_defstring(cv);
};

// How many rows differ from their default; apply 1 also sets them (LateWarp only from a press or a
// console command, as Gfx_SetIndex) and prints each change.
float(float apply) Gfx_ResetAll =
{
	local float row, n;
	local string cv, def;

	n = 0;
	gfx_resetreload = 0;
	for (row = 1; row <= GFX_ROWS; row = row + 1)
	{
		def = Gfx_DefaultValue(row);
		if (def == "")
			continue;
		cv = Gfx_Field(Gfx_Def(row), 0, "|");
		if (stof(cvar_string(cv)) == stof(def))
			continue;
		n = n + 1;
		if (Gfx_DefNeedsReload(Gfx_Def(row)))
			gfx_resetreload = gfx_resetreload + 1;
		if (!apply)
			continue;
		print(sprintf("graphics reset: %s %s -> %s\n", cv, cvar_string(cv), def));
		if (row >= GFX_LW_FIRST && row <= GFX_LW_LAST)
			latewarp_option(row - GFX_LW_FIRST, stof(def));
		else
			localcmd(sprintf("seta %s \"%s\"\n", cv, def));
	}
	return n;
};

/*
  P2726: Low, Medium and High: the rows that move the frame rate most, set at once. High is what a fresh install has.
  Measured on an RTX 2080 SUPER at 3840x2160's pixels, bhop_canals: shadows take 1.4 of 3.2 ms, bloom 0.2, anti-aliasing
  at 4x rather than 2x 0.2; prop distance 0.4 of 2.2 on surf_demise. Render scale, the upscalers, LateWarp and the map's own effects
  are the player's and stay as they are.
*/
#define GFX_PRESET_LOW    1
#define GFX_PRESET_MEDIUM 2
#define GFX_PRESET_HIGH   3
#define GFX_PRESET_ROWS   "38 32 33 16 50 1 2"

string(float preset) Gfx_PresetName =
{
	if (preset == GFX_PRESET_LOW) return "Low";
	if (preset == GFX_PRESET_MEDIUM) return "Medium";
	return "High";
};

// What a row is at a preset; "" leaves it alone.
string(float preset, float row) Gfx_PresetValue =
{
	local string def;
	def = Gfx_DefaultValue(row);
	if (def == "") return "";
	// DLSS and FSR 3 or 4 smooth edges themselves and want anti-aliasing off.
	if (row == 32)
	if (!Milk_Supported())
	{
		if (cvar("vk_dlss")) if (Gfx_Says("vk_dlss_status") == "Active") return "";
		if (cvar("r_upscale") >= 3) return "";
	}
	if (preset == GFX_PRESET_HIGH) return def;
	if (row == 38 || row == 33) return "0";                         // shadows, reflection AA
	if (preset == GFX_PRESET_MEDIUM)
	{
		if (row == 32) return "2";
		if (row == 16) return "20000";
		return def;
	}
	if (row == 32) return "0";
	if (row == 16) return "12000";
	if (row == 50) return "0";                                      // bloom
	if (row == 1) return "3";                                       // water, dithered
	return "2";                                                     // glass, dithered
};

// Rows that differ from a preset; apply sets them.
float(float preset, float apply) Gfx_Preset =
{
	local float i, n, row;
	local string cv, want;
	n = 0;
	for (i = 0; ; i = i + 1)
	{
		row = stof(Gfx_Field(GFX_PRESET_ROWS, i, " "));
		if (!row) break;
		want = Gfx_PresetValue(preset, row);
		if (want == "") continue;
		cv = Gfx_Field(Gfx_Def(row), 0, "|");
		if (stof(cvar_string(cv)) == stof(want)) continue;
		n = n + 1;
		if (apply) localcmd(sprintf("seta %s \"%s\"\n", cv, want));
	}
	return n;
};

// The preset the rows are at now, 0 when none.
float() Gfx_PresetNow =
{
	local float p;
	for (p = GFX_PRESET_HIGH; p >= GFX_PRESET_LOW; p = p - 1)
		if (!Gfx_Preset(p, FALSE)) return p;
	return 0;
};

float(string s) Gfx_PresetFrom =
{
	s = strtolower(s);
	if (s == "low" || s == "1") return GFX_PRESET_LOW;
	if (s == "medium" || s == "2") return GFX_PRESET_MEDIUM;
	if (s == "high" || s == "3") return GFX_PRESET_HIGH;
	return 0;
};

// The tooltip line: what the default reads as on this row, or "" when the row has none.
string(float row) Gfx_DefaultName =
{
	local string def, vals;
	local float i;

	def = Gfx_DefaultValue(row);
	if (def == "")
		return "";
	vals = Gfx_Field(Gfx_Def(row), 2, "|");
	i = Gfx_Nearest(vals, stof(def));
	if (i >= 0 && stof(Gfx_Field(vals, i, " ")) == stof(def))
		return sprintf("%s (%s)", Gfx_Field(Gfx_Field(Gfx_Def(row), 3, "|"), i, ";"), def);
	return def;
};
