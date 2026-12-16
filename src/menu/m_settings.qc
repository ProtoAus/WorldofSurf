// P1638: Settings as a browser page like Lobbies/Maps: a section rail beside one pane of rows.
// It replaces MH_Settings (m_home.qc) and the VISUALS screen (m_milk.qc); every write is
// theirs, unchanged (cvar_set, MM_Seta, localcmd, localcmd_local). SCREEN_VISUALS still
// opens here, on the section mm_vispage names (milk_bootcheck sets both).

#define MSET_CONTROLS   0
#define MSET_AUDIO      1
#define MSET_SCENE      2
#define MSET_SPEED      3
#define MSET_SKY        4
#define MSET_ONLINE     5
#define MSET_RAGDOLL    6
#define MSET_COUNT      7
#define MSET_READONLY   32      // CVAR_TYPEFLAG_READONLY
#define MSET_CH         32      // control height
#define MSET_GAP        8       // between rows
#define MSET_SENS_LO    0.05    // the slider's log travel, as config_menu's (cl_keycfg.qc)
#define MSET_SENS_HI    10

float mset_ragpage, mset_ragslide;
float mset_sec, mset_rows, mset_stacked, mset_contenth, mset_y;
float mset_w, mset_rh, mset_lw, mset_cx, mset_cw, mset_railw, mset_scrolling;
vector mset_scroll, mset_content, mset_panesize, mset_view;

string(float s) MSet_Name =
{
	if (s == MSET_CONTROLS) return "Controls";
	if (s == MSET_AUDIO) return "Audio";
	if (s == MSET_SCENE) return "Menu scene";
	if (s == MSET_SPEED) return "Performance";
	if (s == MSET_SKY) return "In-game sky";
	if (s == MSET_RAGDOLL) return "Ragdoll";
	return "Online & privacy";
};

string(float s) MSet_Sub =
{
	if (s == MSET_CONTROLS) return "Mouse and keys";
	if (s == MSET_AUDIO) return "Volume and menu sound";
	if (s == MSET_SCENE) return "The world behind the menu";
	if (s == MSET_SPEED) return "Map loads and menu 3D";
	if (s == MSET_SKY) return "The visualizer sky";
	if (s == MSET_RAGDOLL) return "Player and crashes";
	return "Terms, updates, journal";
};

string(float s) MSet_Blurb =
{
	if (s == MSET_CONTROLS) return "Sensitivity applies everywhere. Keys and turn speed are set in a game.";
	if (s == MSET_AUDIO) return "Changes apply at once.";
	if (s == MSET_SCENE) return "The sky reacts to your speed, landings and whatever is playing.";
	if (s == MSET_SPEED) return "Shader warm-up affects maps. The other settings only change the menu.";
	if (s == MSET_SKY) return "Spatial depth and map colours apply when the visualizer sky is on.";
	if (s == MSET_RAGDOLL) return "Choose Quake or Ragdoll Man to see ragdolls. Changes apply as you play.";
	return "Lobbies, the board and story need the online terms. F2 opens these pages anywhere.";
};

// `ui_settings <word>`'s names, in section order.
string(float s) MSet_Word =
{
	if (s == MSET_CONTROLS) return "controls";
	if (s == MSET_AUDIO) return "audio";
	if (s == MSET_SCENE) return "scene";
	if (s == MSET_SPEED) return "speed";
	if (s == MSET_SKY) return "sky";
	if (s == MSET_RAGDOLL) return "ragdoll";
	return "online";
};

void(float s) MSet_Open =
{
	mset_sec = bound(0, s, MSET_COUNT - 1);
	mset_ragpage = 0;
	mset_scroll = '0 0 0';
	mset_contenth = 0;
	menu_screen = SCREEN_SETTINGS;
};

// The first key bound to `cmd` (-1 is none; other negatives are real keys), or "".
string(string cmd) MSet_Key =
{
	local float k;
	tokenize(findkeysforcommand(cmd));
	if (argv(0) == "") return "";
	k = stof(argv(0));
	if (k == -1) return "";
	return strtoupper(keynumtostring(k));
};

string(string opts, float i) MSet_Opt =
{
	tokenizebyseparator(opts, "|");
	return argv(i);
};

// One row: its well, label and hint. Returns the y its control is drawn at.
float(string label, string hint) MSet_Row =
{
	local float y, cy, tw;
	y = mset_y;
	sui_roundbox([0, y], [mset_w, mset_rh], 8, SUI_THEME_WELL, 0.9);
	tw = mset_stacked ? mset_w - 28 : mset_lw - 28;
	sui_text([14, y + 10], SZ_LABEL, ui_fit_text(label, tw, SZ_LABEL), COL_TEXT, 1, 0);
	sui_text([14, y + 31], '12 12 0', ui_fit_text(hint, tw, '12 12 0'), COL_DIM, 1, 0);
	cy = mset_stacked ? y + 48 : y + floor((mset_rh - MSET_CH) * 0.5);
	mset_y = y + mset_rh + MSET_GAP;
	mset_rows = mset_rows + 1;
	return cy;
};

// A wrapped note under the rows.
void(string text, vector colour) MSet_Note =
{
	mset_y = mset_y + ui_para([4, mset_y + 2], mset_w - 8, '12 12 0', 18, text, colour, TRUE) + 10;
};

/*
  The choices as one segmented row (ids id0..idN-1, as MM_ChipRow named them), or a
  [<] choice [>] stepper (id_prev, id_next) where they do not fit. Returns the index
  clicked, the current one included, or -1.
*/
float(string id, float y, string opts, float cur) MSet_Seg =
{
	local float n, i, x, w, total, hit;
	local string cid;
	n = tokenizebyseparator(opts, "|");
	total = -4;
	for (i = 0; i < n; i = i + 1)
		total = total + max(52, ceil(MT_Width(MSet_Opt(opts, i), 16, 0)) + 24) + 4;
	hit = -1;
	if (total + 8 <= mset_cw)
	{
		x = mset_cx + 4;
		UK_SegWell([mset_cx, y - 4], [total + 8, MSET_CH + 8]);     // P1900: the kit's outlined segments
		for (i = 0; i < n; i = i + 1)
		{
			w = max(52, ceil(MT_Width(MSet_Opt(opts, i), 16, 0)) + 24);
			cid = sprintf("%s%g", id, i);
			if (UK_Seg(cid, [x - 2, y - 2], [w + 4, MSET_CH + 4], MSet_Opt(opts, i), 16, i == cur)) hit = i;
			x = x + w + 4;
		}
	}
	else
	{
		w = min(mset_cw, 300);
		if (MT_Button(strcat(id, "_prev"), [mset_cx, y], [MSET_CH, MSET_CH], "<")) hit = (cur <= 0) ? n - 1 : cur - 1;
		sui_style_box([mset_cx + MSET_CH + 4, y], [w - 2 * MSET_CH - 8, MSET_CH], 7, SUI_THEME_SELECTED, SUI_THEME_ACCENT, 1);
		MT_Place([mset_cx + MSET_CH + 12, y], [w - 2 * MSET_CH - 24, MSET_CH], MSet_Opt(opts, cur), 16, COL_TEXT, 1);
		if (MT_Button(strcat(id, "_next"), [mset_cx + w - MSET_CH, y], [MSET_CH, MSET_CH], ">")) hit = (cur >= n - 1) ? 0 : cur + 1;
	}
	if (hit >= 0)
	{
		MM_Sfx("click", 0.4);
		dprint(sprintf("settings: %s -> %g (%s)\n", id, hit, MSet_Opt(opts, hit)));
	}
	return hit;
};

/*
  [-] track [+] value. The track is sui_slidercontrol (drag, or left/right while
  hovered) writing through `slide` with t in 0..1; returns -1/+1 for the buttons.
*/
float(string id, string downid, string upid, float y, float t, float steps, string value,
      void(float t) slide) MSet_Slider =
{
	local float x, tw, r, kx;
	r = 0;
	x = mset_cx;
	tw = bound(80, mset_cw - 2 * MSET_CH - 104, 360);
	if (MT_Button(downid, [x, y], [MSET_CH, MSET_CH], "-")) r = -1;
	x = x + MSET_CH + 8;
	t = bound(0, t, 1);
	sui_roundbox([x, y + 13], [tw, 6], 3, SUI_THEME_EDGE_HI, 1);
	sui_roundbox([x, y + 13], [max(6, tw * t), 6], 3, COL_ACCENT, 1);
	kx = x + floor(tw * t) - 8;
	sui_slidercontrol(id, [x, y], [tw, MSET_CH], [0, 1, steps], t, slide);
	sui_roundbox([kx, y + 8], '16 16 0', 8, (sui_is_hovered(id) || sui_is_held(id)) ? COL_ACCENT : COL_TEXT, 1);
	x = x + tw + 8;
	if (MT_Button(upid, [x, y], [MSET_CH, MSET_CH], "+")) r = 1;
	x = x + MSET_CH + 8;
	sui_style_box([x, y], [72, MSET_CH], 7, SUI_THEME_WELL, SUI_THEME_EDGE, 1);
	MT_Place([x, y], [72, MSET_CH], value, 16, COL_TEXT, 1);
	return r;
};

// A key cap; returns its width.
float(vector pos, string key) MSet_Keycap =
{
	local float w;
	w = max(MSET_CH, ceil(MT_Width(key, 16, 0)) + 20);
	UK_KeycapBox(pos, [w, MSET_CH], key, 16, 1);           // P1906: the kit's keycap
	return w;
};

// Read-only text in the control column, after an optional key cap.
void(float y, string key, string text, vector colour) MSet_Info =
{
	local float x;
	x = mset_cx;
	if (key != "") x = x + MSet_Keycap([x, y], key) + 10;
	MT_Place([x, y], [mset_cx + mset_cw - x, MSET_CH], text, 16, colour);
};

// A status pill after a button, where it fits.
void(float x, float y, string text, vector colour) MSet_PillAt =
{
	if (x + MT_Width(text, 12, 0) + 16 <= mset_cx + mset_cw)
		MT_Pill([x, y + 6], text, colour);
};

// ---------------------------------------------------------------- writes --

float(float v) MSet_SensT = { return log(max(v, MSET_SENS_LO) / MSET_SENS_LO) / log(MSET_SENS_HI / MSET_SENS_LO); };

void(float v) MSet_SensSet =
{
	v = bound(0.05, floor(v * 100 + 0.5) / 100, 100);
	if (v == cvar("sensitivity"))
		return;                             // a held drag lands here every frame
	cvar_set("sensitivity", ftos(v));       // as MH_Settings wrote it (engine-archived)
	dprint(sprintf("settings: sensitivity -> %s\n", ftos(v)));
};

void(float t) MSet_SensSlide = { MSet_SensSet(MSET_SENS_LO * pow(MSET_SENS_HI / MSET_SENS_LO, t)); };

// P2301: smooth noclip's weight, cl_noclipsmooth_time in milliseconds (50..1500), in 50 ms steps.
void(float t) MSet_NoclipWeight =
{
	local float v;
	v = 50 + 50 * rint(bound(0, t, 1) * 29);
	if (v != cvar("cl_noclipsmooth_time")) cvar_set("cl_noclipsmooth_time", ftos(v));
};

void(float t) MSet_VolSlide =
{
	t = bound(0, t, 1);
	if (t == cvar("volume"))
		return;
	cvar_set("volume", ftos(t));
	dprint(sprintf("settings: volume -> %s\n", ftos(t)));
};

void(float t) MSet_MoveSfxSlide =
{
	t = bound(0, t, 1);
	if (t == cvar("cl_game_sfx")) return;
	cvar_set("cl_game_sfx", ftos(t));
	dprint(sprintf("settings: movement sounds -> %s\n", ftos(t)));
};

void(float t) MSet_WindOnset =
{
	t = bound(0, t, 1);
	if (t != cvar("sfx_strafe_threshold")) cvar_set("sfx_strafe_threshold", ftos(t));
};

void(float t) MSet_RampVolume =
{
	t = bound(0, t, 1);
	if (t != cvar("sfx_ramp")) cvar_set("sfx_ramp", ftos(t));
};

void(float t) MSet_AirVolume =
{
	t = bound(0, t, 1);
	if (t != cvar("sfx_air")) cvar_set("sfx_air", ftos(t));
};

void(float t) MSet_RampStereo =
{
	t = bound(0, t, 1);
	if (t != cvar("sfx_ramp_stereo")) cvar_set("sfx_ramp_stereo", ftos(t));
};

// ---------------------------------------------------------------- sections --

// Reading an unregistered game cvar creates it empty before the first map.
float(string name, float fallback) MSet_RagValue =
{
	if (!cvar_type(name)) return fallback;
	return cvar(name);
};

void(string name, float value) MSet_RagSet =
{
	// Slow-motion and warm-up overrides are session-only.
	if (name == "r_ragdoll_timescale" || name == "cl_ragdoll_warm") cvar_set(name, sprintf("%g", value));
	else MM_Seta(name, sprintf("%g", value));
};

void(string name, string label, string hint, float fallback, string opts) MSet_RagChoice =
{
	local float cy, v, hit;
	cy = MSet_Row(label, hint);
	v = bound(0, floor(MSet_RagValue(name, fallback)), tokenizebyseparator(opts, "|") - 1);
	if (cvar_type(name) & MSET_READONLY)
	{
		MSet_Info(cy, "", strcat(MSet_Opt(opts, v), " (locked)"), COL_DIM);
		return;
	}
	hit = MSet_Seg(strcat("set_", name), cy, opts, v);
	if (hit >= 0) MSet_RagSet(name, hit);
};

// sui_slidercontrol calls back synchronously, while drawing this row.
void(float t) MSet_RagSlide = { mset_ragslide = t; };

void(string name, string label, string hint, vector range, float fallback, string fmt) MSet_RagSlider =
{
	local float cy, v, steps, t, r, newvalue;
	local string id, value;
	cy = MSet_Row(label, hint);
	v = MSet_RagValue(name, fallback);
	value = sprintf(fmt, v);
	if (cvar_type(name) & MSET_READONLY)
	{
		MSet_Info(cy, "", strcat(value, " (locked)"), COL_DIM);
		return;
	}
	id = strcat("set_", name);
	steps = rint((range_y - range_x) / range_z);
	t = bound(0, (v - range_x) / (range_y - range_x), 1);
	mset_ragslide = t;
	r = MSet_Slider(id, strcat(id, "_down"), strcat(id, "_up"), cy, t, steps, value, MSet_RagSlide);
	if (!r && mset_ragslide == t) return;
	newvalue = range_x + bound(0, rint(mset_ragslide * steps) + r, steps) * range_z;
	if (fabs(newvalue - v) > 0.00001) MSet_RagSet(name, newvalue);
};

void() MSet_RagBasics =
{
	local float cy, v, hit;
	local string models;
	models = "Stock|Quake|Ragdoll Man";
	cy = MSet_Row("Player model", "Ragdoll Man needs no Quake");
	v = bound(0, floor(MSet_RagValue("cl_ragdoll_player", 2)), 2);
	// Only the engine's local commands may change models and mount Quake files.
	if (!checkbuiltin(localcmd_local) || (cvar_type("cl_ragdoll_player") & MSET_READONLY))
		MSet_Info(cy, "", strcat(MSet_Opt(models, v), " (locked)"), COL_DIM);
	else
	{
		hit = MSet_Seg("set_cl_ragdoll_player", cy, models, v);
		if (hit >= 0) localcmd_local(hit == 2 ? "ragdoll on\n" : (hit ? "quake on\n" : "quake off\n"));
	}
	if (v == 2)
		MSet_Info(MSet_Row("Chest paint", "Uses Body and Belt colours"), "", "Random per player", COL_DIM);
	else if (v == 1 && mset_sec == MSET_RAGDOLL)
		MSet_RagSlider("cl_ragdoll_player_scale", "Quake scale", "Player model size", '0.75 1.5 0.01', 1.33, "%.2fx");
	MSet_RagChoice("cl_ragdoll_crash", "Crash ragdoll", "Even with joke screens off", 1, "off|on");
	MSet_RagChoice("cl_ragdoll_fail", "Fail ragdoll", "Watch the fall at the trigger", 0, "Off|Fails|All teleports");
};

void() MSet_Ragdoll =
{
	local float cy;
	if (mset_ragpage == 0)
	{
		MSet_RagBasics();
		MSet_RagChoice("cl_ragdoll_enabled", "Ragdoll physics", "Tumble on impact", 1, "off|on");
		MSet_RagChoice("cl_ragdoll_remote_crashes", "Other players", "Show their crashes", 1, "off|on");
		MSet_RagSlider("cl_ragdoll_throw", "Forward throw", "0 for classic rebound", '0 1 0.05', 0.65, "%.2f");
		MSet_RagChoice("r_ragdoll_nearest", "Player textures", "Apply with vid_reload", 1, "Smooth|Pixel sharp");
		cy = MSet_Row("Clear bodies", "Remove local crash effects");
		if (clientstate() != 2) MSet_Info(cy, "", "Available in game", COL_DIM);
		else if (cvar_type("cl_ragdoll_clear") & MSET_READONLY) MSet_Info(cy, "", "Locked", COL_DIM);
		else if (MT_Button("set_cl_ragdoll_clear", [mset_cx, cy], [128, MSET_CH], "Clear now"))
			cvar_set("cl_ragdoll_clear", "1");
	}
	else if (mset_ragpage == 1)
	{
		MSet_RagChoice("cl_surf_camera", "Camera", "First person skips crash views", 0, "Auto|Third person|First person");
		MSet_RagSlider("hud_crash_speed", "Minimum speed", "Before impact, in units/s", '0 3000 50', 300, "%g");
		MSet_RagSlider("hud_crash_loss", "Speed loss", "Fraction lost on impact", '0.05 1 0.05', 0.35, "%.2f");
		MSet_RagChoice("hud_crash_hold", "Hold camera", "Stay until a key or click", 1, "off|on");
		MSet_RagChoice("hud_crash_skip", "Skip on input", "When Hold camera is off", 1, "off|on");
		MSet_RagChoice("hud_jokes", "Joke screens", "Include crash messages", 0, "off|on");
		MSet_RagChoice("hud_crash", "Crash message", "When joke screens are on", 3, "Off|Wasted|You died|Either");
		MSet_RagSlider("hud_joke_volume", "Joke volume", "Crash and other joke sounds", '0 1 0.05', 0.8, "%.2f");
	}
	else if (mset_ragpage == 2)
	{
		MSet_RagChoice("cl_ragdoll_eyes", "Reactive eyes", "Blink, flash and glitch at rest", 1, "off|on");
		MSet_RagSlider("cl_ragdoll_break", "Breakaway limbs", "Impact speed (u/s), 0 off", '0 3000 50', 50, "%g");
		MSet_RagSlider("cl_ragdoll_cogs", "Loose parts", "Gears, wires and boards", '0 12 1', 4, "%g");
		MSet_RagSlider("cl_ragdoll_sparks", "Sparks", "Impacts and joints. Zero also stops ramp sparks", '0 24 1', 1, "%g");
		MSet_RagSlider("cl_ragdoll_arcs", "Limb electricity", "Arc duration, 0 off", '0 2 0.1', 0.5, "%.1f s");
		MSet_RagSlider("cl_ragdoll_fade", "Fade time", "0 cuts off after 0.35 s", '0 5 0.1', 2, "%.1f s");
		MSet_RagChoice("r_xmas_hatfall", "Hat falls off", "On impact", 1, "off|on");
		MSet_RagChoice("cl_ragdoll_blood", "Robot spills", "Quake blood follows on/off", 1, "Off|Oil|Oil + coolant");
		MSet_RagSlider("cl_ragdoll_oil_thickness", "Oil thickness", "Thin spray to heavy pools", '0 1 0.05', 0.75, "%.2f");
		MSet_RagSlider("cl_ragdoll_blood_max", "Splat limit", "Oldest removed first", '1 192 1', 192, "%g");
		MSet_RagSlider("cl_ragdoll_sfx", "Player sounds", "Footsteps and movement", '0 1 0.05', 1, "%.2f");
		MSet_RagSlider("cl_ragdoll_impact_volume", "Impact volume", "Crash sounds", '0 1 0.05', 0.8, "%.2f");
		MSet_Note("A forearm breaks at the chosen speed, a shin at 1.5 times that speed. Hard landings can knock more parts loose.", COL_DIM);
	}
	else
	{
		MSet_RagChoice("cl_ragdoll_pileup", "Pile-up", "Keep bodies after crashes", 1, "off|on");
		MSet_RagSlider("cl_ragdoll_max", "Body limit", "Oldest removed first", '1 16 1', 5, "%g");
		MSet_RagSlider("cl_ragdoll_pileup_live", "Active piles", "Newest piles can still move", '0 16 1', 16, "%g");
		MSet_RagSlider("r_ragdoll_rate", "Physics rate", "Steps per second", '20 200 5', 20, "%g");
		MSet_RagChoice("r_ragdoll_async", "Physics thread", "Worker draws one frame later", 1, "Main|Worker|Worker + log|Main + log");
		MSet_RagSlider("r_ragdoll_timescale", "Simulation speed", "This session, 0 freezes", '0 1 0.05', 1, "%.2fx");
		MSet_RagChoice("cl_ragdoll_warm", "Preload crashes", "This session, next map", 1, "off|on");
		MSet_Note("For smoother play try fewer active bodies. More steps improve contact at a higher CPU cost. These settings never change how you move.", COL_DIM);
	}
};

void() MSet_Controls =
{
	local float cy, v, r, hit;
	local string k;
	cy = MSet_Row("Mouse sensitivity", "Drag, or step by 0.05");
	v = cvar("sensitivity");
	r = MSet_Slider("set_sens", "home_sens_down", "home_sens_up", cy, MSet_SensT(v), 0, sprintf("%.2f", v), MSet_SensSlide);
	if (r) MSet_SensSet(v + r * 0.05);
	cy = MSet_Row("Keys and turn speed", "Rebind every action, set turn speed");
	k = MSet_Key("config_menu");
	MSet_Info(cy, k, (k != "") ? "in a game" : "config_menu in a game (no key bound)", COL_DIM);
	cy = MSet_Row("HUD layout", "Move, resize and switch HUD parts");
	k = MSet_Key("hud_edit");
	MSet_Info(cy, k, (k != "") ? "in a game" : "hud_edit in a game (no key bound)", COL_DIM);
	// P2228: the joke screens (cl_joke.qc), off by default.
	cy = MSet_Row("Joke screens", "GHEY / WASTED / YOU DIED on surf maps (hud_jokes)");
	hit = MSet_Seg("set_jokes", cy, "off|on", cvar("hud_jokes") ? 1 : 0);
	if (hit >= 0) MM_Seta("hud_jokes", ftos(hit));
	MSet_RagBasics();
	// P2301: only an engine that has the setting (its type flags include 8, an engine cvar)
	if (cvar_type("cl_noclipsmooth_time") & 8)
	{
		cy = MSet_Row("Noclip weight", "How long noclip takes to speed up and stop; higher feels heavier");
		v = bound(50, cvar("cl_noclipsmooth_time"), 1500);
		r = MSet_Slider("set_ncweight", "set_ncweight_down", "set_ncweight_up", cy, (v - 50) / 1450, 29,
		                sprintf("%g ms", v), MSet_NoclipWeight);
		if (r) MSet_NoclipWeight((v - 50) / 1450 + r / 29);
	}
};

void() MSet_Audio =
{
	local float cy, v, r, hit;
	cy = MSet_Row("Effects volume", "Every game sound");
	v = cvar("volume");
	r = MSet_Slider("set_vol", "home_vol_down", "home_vol_up", cy, v, 20, sprintf("%g%%", floor(v * 100 + 0.5)), MSet_VolSlide);
	// MH_Settings' steps and bounds.
	if (r < 0) { cvar_set("volume", ftos(max(0, v - 0.05))); dprint("settings: volume down\n"); }
	if (r > 0) { cvar_set("volume", ftos(min(1, v + 0.05))); dprint("settings: volume up\n"); }
	cy = MSet_Row("Movement sounds", "Footsteps, landings, water and surf");
	v = bound(0, cvar("cl_game_sfx"), 1);
	r = MSet_Slider("set_movesfx", "set_movesfx_down", "set_movesfx_up", cy, v, 20,
	                v > 0 ? sprintf("%g%%", max(1, floor(v * 100 + 0.5))) : "Off", MSet_MoveSfxSlide);
	if (r) MSet_MoveSfxSlide(v + r * 0.05);
	cy = MSet_Row("Strafe wind", "Warns when your air strafe is too sharp");
	hit = MSet_Seg("set_strafesfx", cy, "off|on", cvar("sfx_strafe") > 0);
	if (hit >= 0) MM_Seta("sfx_strafe", ftos(hit));
	cy = MSet_Row("Wind onset", "Lower warns earlier; 50% starts at speed loss");
	v = bound(0, cvar("sfx_strafe_threshold"), 1);
	r = MSet_Slider("set_wind_onset", "set_wind_earlier", "set_wind_later", cy, v, 20,
	                sprintf("%g%%", floor(v * 100 + 0.5)), MSet_WindOnset);
	if (r) MSet_WindOnset(v + r * 0.05);
	cy = MSet_Row("Wind sound", "Choose the wind loop");
	hit = MSet_Seg("set_wind_variant", cy, "Tunnel|Deep", GA_WindVariant());
	if (hit >= 0) MM_Seta("sfx_strafe_variant", ftos(hit));
	cy = MSet_Row("High-speed wind", "Open wind above 1,500 units/s");
	v = bound(0, cvar("sfx_air"), 1);
	r = MSet_Slider("set_airsfx", "set_air_quieter", "set_air_louder", cy, v, 20,
	                v > 0 ? sprintf("%g%%", max(1, floor(v * 100 + 0.5))) : "Off", MSet_AirVolume);
	if (r) MSet_AirVolume(v + r * 0.05);
	cy = MSet_Row("Ramp slide", "Slide volume while riding a ramp");
	v = bound(0, cvar("sfx_ramp"), 1);
	r = MSet_Slider("set_rampsfx", "set_ramp_quieter", "set_ramp_louder", cy, v, 20,
	                v > 0 ? sprintf("%g%%", max(1, floor(v * 100 + 0.5))) : "Off", MSet_RampVolume);
	if (r) MSet_RampVolume(v + r * 0.05);
	cy = MSet_Row("Slide sound", "Also used for other surfers");
	hit = MSet_Seg("set_slide_variant", cy, "Rough|Smooth|Metal", GA_SlideVariant());
	if (hit >= 0) MM_Seta("sfx_ramp_variant", ftos(hit));
	cy = MSet_Row("Slide stereo", "Leans the slide toward the ramp's side");
	v = bound(0, cvar("sfx_ramp_stereo"), 1);
	r = MSet_Slider("set_rampstereo", "set_stereo_less", "set_stereo_more", cy, v, 20,
	                v > 0 ? sprintf("%g%%", max(1, floor(v * 100 + 0.5))) : "Centred", MSet_RampStereo);
	if (r) MSet_RampStereo(v + r * 0.05);
	cy = MSet_Row("Other surfers", "Hear nearby surfers' slides, and who you spectate");
	hit = MSet_Seg("set_lobbysfx", cy, "off|on", cvar("sfx_lobby") != 0);
	if (hit >= 0) MM_Seta("sfx_lobby", ftos(hit));
	cy = MSet_Row("Menu sounds", "Hover ticks, clicks and flights");
	hit = MSet_Seg("mv_x", cy, "off|on", cvar("milk_sfx") ? 1 : 0);
	if (hit >= 0) MM_Seta("milk_sfx", ftos(hit));
	cy = MSet_Row("Muffle game in menu", "Low-pass a game behind the menu");
	hit = MSet_Seg("mu_l", cy, "off|on", cvar("milk_lowpass") ? 1 : 0);
	if (hit >= 0) MM_Seta("milk_lowpass", ftos(hit));
	MSet_Note("Movement sounds use Half-Life 2 and Counter-Strike: Source audio from any installed Source game (HL2, CS:S, Garry's Mod, TF2, Portal), scaled by Effects volume.", COL_DIM);
};

void() MSet_Scene =
{
	local float cy, cur, hit;
	cy = MSet_Row("Menu world", "Changing it dives to the new one");
	hit = MSet_Seg("mv_w", cy, "lattice|monolith|vessel|fractal|shuffle", MM_WorldCur());
	if (hit >= 0)
		MM_Seta("milk_world", (hit == 0) ? "lattice" : ((hit == 1) ? "monolith" : ((hit == 2) ? "vessel" : ((hit == 3) ? "fractal" : "shuffle"))));
	cy = MSet_Row("Light trails", "Feedback trails behind moving light");
	cur = cvar("milk_trails");
	hit = MSet_Seg("mv_t", cy, "off|soft|full", cur <= 0 ? 0 : (cur < 0.9 ? 1 : 2));
	if (hit >= 0) MM_Seta("milk_trails", (hit == 0) ? "0" : ((hit == 1) ? "0.6" : "1"));
	cy = MSet_Row("Colour grade", "The scene's final tint");
	hit = MSet_Seg("mv_g", cy, "natural|cool", cvar("milk_grade") ? 1 : 0);
	if (hit >= 0) MM_Seta("milk_grade", ftos(hit));
	cy = MSet_Row("Kick streaks", "Flashes on the beat");
	hit = MSet_Seg("mv_k", cy, "off|menu|menu + sky", bound(0, cvar("milk_streaks"), 2));
	if (hit >= 0) MM_Seta("milk_streaks", ftos(hit));
	cy = MSet_Row("Audio reactivity", "How hard it follows the sound");
	cur = cvar("milk_react");
	hit = MSet_Seg("mv_r", cy, "off|normal|wild", cur <= 0 ? 0 : (cur < 1.5 ? 1 : 2));
	if (hit >= 0) MM_Seta("milk_react", (hit == 0) ? "0" : ((hit == 1) ? "1" : "2"));
	cy = MSet_Row("Maps and profile width", "Web or Wide gives tables priority over the chat panel");
	hit = MSet_Seg("set_menuwidth", cy, "Auto|Web|Wide", cvar("ui_menu_width"));
	if (hit >= 0) MM_Seta("ui_menu_width", ftos(hit));
	cy = MSet_Row("Menu panels", "Flat, or on a slab in the 3D scene");
	hit = MSet_Seg("mv_p", cy, "flat|in the world", MM_InWorld() ? 1 : 0);
	if (hit >= 0) MM_Seta("milk_panels", ftos(hit));
	cy = MSet_Row("Loading-screen models", "Models drawn while a map loads");
	hit = MSet_Seg("home_lwire", cy, "side on|from above", cvar("ls_wireangle") >= 22.5);
	if (hit >= 0) MM_Seta("ls_wireangle", hit ? "45" : "0");     // P1453
	if (!milk_hasvis)
		MSet_Note("This engine has no audio analysis -- the scene runs without the music.", SUI_THEME_WARN);
};

void() MSet_Speed =
{
	local float cy, cur, hit;
	local string fsr, last;
	if (cvar_type("r_glsl_warm"))
	{
		cy = MSet_Row("Shader warm-up", "For the next map load");
		cur = (fabs(cvar("r_glsl_warm")) >= 1);
		if (!checkbuiltin(localcmd_local) || (cvar_type("r_glsl_warm") & MSET_READONLY))
			MSet_Info(cy, "", cur ? "On (locked)" : "Off (locked)", COL_DIM);
		else
		{
			hit = MSet_Seg("set_warm", cy, "Off|On", cur);
			if (hit >= 0) localcmd_local(hit ? "r_glsl_warm 1\n" : "r_glsl_warm 0\n");
		}
		MSet_Note("On builds shaders while loading to reduce first-use stutter, not raise FPS. Off skips that wait, but a new surface, fog or water can cause a pause in play. Required graphics still load.", COL_DIM);
		MSet_Note("Warm-up can be quick on repeat visits or take seconds after a driver update. One cold OpenGL load of bhop_canals spent 18 s here. Your time will vary.", COL_DIM);
		if (cvar_type("scr_lastshaderprep") & MSET_READONLY)
		{
			last = cvar_string("scr_lastshaderprep");
			if (last != "") MSet_Note(sprintf("Last warm-up on this PC: %.2f s", stof(last)), COL_TEXT);
		}
	}
	cy = MSet_Row("Menu scene", "Off is the menu without its 3D world");
	cur = cvar("milk_menu") ? bound(1, cvar("milk_quality"), 4) : 0;
	hit = MSet_Seg("mv_q", cy, "off|low|medium|high|ultra", cur);
	if (hit == 0)
		MM_Seta("milk_menu", "0");
	else if (hit > 0)
	{
		MM_Seta("milk_menu", "1");
		MM_Seta("milk_quality", ftos(hit));
	}
	cy = MSet_Row("Resolution", "Native renders at the screen's size");
	hit = MSet_Seg("mv_res", cy, "by quality|native", cvar("milk_res") ? 1 : 0);
	if (hit >= 0) MM_Seta("milk_res", ftos(hit));
	cy = MSet_Row("Upscaler", "How a smaller render is stretched");
	hit = MSet_Seg("mv_fsr", cy, "bilinear|FSR 1", cvar("milk_fsr") ? 1 : 0);
	if (hit >= 0) MM_Seta("milk_fsr", ftos(hit));
	cy = MSet_Row("Checkerboard", "Raymarch half the pixels a frame");
	hit = MSet_Seg("mv_cb", cy, "off|on", cvar("milk_checker") ? 1 : 0);
	if (hit >= 0) MM_Seta("milk_checker", ftos(hit));
	cy = MSet_Row("Coarse pass", "A cheap pre-pass before the march");
	hit = MSet_Seg("mv_cp", cy, "off|on", cvar("milk_cone") ? 1 : 0);
	if (hit >= 0) MM_Seta("milk_cone", ftos(hit));
	cy = MSet_Row("Right now", "Live, as the scene draws");
	fsr = "";
	if (milk_cfgup_x > 0) fsr = sprintf(", FSR to %gx%g", milk_cfgup_x, milk_cfgup_y);
	MSet_Info(cy, "", sprintf("renders %gx%g, the 3D %gx%g%s, %g fps", milk_rtsize_x, milk_rtsize_y,
	          milk_scsize_x, milk_scsize_y, fsr, rint(1 / max(mm_ftime, 0.0005))), COL_TEXT);
};

void() MSet_Sky =
{
	local float cy, hit, supported;
	cy = MSet_Row("In-game sky", "A map's own sky, or the visualizer");
	hit = MSet_Seg("mv_s", cy, "map's own|visualizer", cvar("milk_sky") ? 1 : 0);
	if (hit >= 0)
	{
		MM_Seta("milk_sky", ftos(hit));
		// r_skybox is not archived: csprogs re-applies milk_sky at every map. P1683: so with no map there is
		// no sky to change (each change re-parsed every shader before the engine's P1683: a menu hitch).
		if (clientstate() == 2)
			localcmd(hit ? "r_skybox milk\n" : "r_skybox \"\"\n");
	}
	cy = MSet_Row("Sky perspective", "Spatial gives the sky depth");
	hit = MSet_Seg("mv_depth", cy, "fixed|spatial", cvar("milk_sky_parallax") ? 1 : 0);
	if (hit >= 0) MM_Seta("milk_sky_parallax", ftos(hit));
	cy = MSet_Row("Sky colours", "Palette from the map's picture");
	hit = MSet_Seg("mv_pal", cy, "original|map thumbnail", cvar("milk_sky_palette") ? 1 : 0);
	if (hit >= 0) MM_Seta("milk_sky_palette", ftos(hit));
	supported = cvar_type("snd_vis_source");
	if (supported)
		supported = cvar("snd_vis_loopback_supported");
	cy = MSet_Row("Audio source", "What the visualizer listens to");
	if (supported)
	{
		hit = MSet_Seg("mv_source", cy, "game mix|desktop audio", cvar("snd_vis_source") == 1 ? 1 : 0);
		if (hit >= 0)
		if (checkbuiltin(localcmd_local))
		{
			localcmd_local(sprintf("seta snd_vis_source %g\n", hit));
			if (hit == 1)
				MM_Play("");
			else
				mm_autoplayed = FALSE;
		}
		MSet_Note("Desktop audio is what your speakers play: your music and the game. Nothing is recorded or sent.", COL_DIM);
	}
	else
		MSet_Info(cy, "", (cvar_defstring("snd_vis_source") == "1") ? "the game's own sound (desktop audio needs PulseAudio or PipeWire)"
		          : "the game's own sound (update the game for desktop audio)", COL_DIM);
};

void() MSet_Online =
{
	local float cy, w, online;
	online = (ms_consent >= FS_TERMS_ONLINE);
	cy = MSet_Row("Online play", online ? "Lobbies, boards and story are on" : "Offline only until you accept");
	w = ceil(MT_Width("Privacy & online terms", 16, 0)) + 32;
	// P1703 review 2: through F2's Terms page (Back returns here), not the bare first-boot screen
	if (MT_Button("home_privacy", [mset_cx, cy], [w, MSET_CH], "Privacy & online terms")) { ui_f2_open("terms"); ui_f2_back = SCREEN_SETTINGS; }
	MSet_PillAt(mset_cx + w + 12, cy, online ? "ONLINE" : "OFFLINE", online ? SUI_THEME_GOOD : SUI_THEME_WARN);
	// F2's pages; Back there returns here (ui_f2_back).
	cy = MSet_Row("Patch notes", "What changed in each build");
	if (MT_Button("set_notes", [mset_cx, cy], [96, MSET_CH], "Open")) { ui_f2_open("notes"); ui_f2_back = SCREEN_SETTINGS; }
	cy = MSet_Row("Updates", "Check for and install a release");
	if (MT_Button("set_updates", [mset_cx, cy], [96, MSET_CH], "Open")) { ui_f2_open("updates"); ui_f2_back = SCREEN_SETTINGS; }
	cy = MSet_Row("Input journal", "Uploads for private anti-cheat review");
	if (MT_Button("set_journal", [mset_cx, cy], [96, MSET_CH], "Open")) { ui_f2_open("journal"); ui_f2_back = SCREEN_SETTINGS; }
	MSet_PillAt(mset_cx + 108, cy, cvar("rec_hid_upload") ? "UPLOADS ON" : "UPLOADS OFF", cvar("rec_hid_upload") ? SUI_THEME_GOOD : COL_DIM);
};

// ---------------------------------------------------------------- layout --

// The section rail, a panel at pos.
void(vector pos, vector size) MSet_Rail =
{
	local float i, y, ih, on, hot;
	local string id, ver;
	sui_style_panel(pos, size, 12, 1);
	sui_push_frame(pos, size);
	sui_text('16 12 0', SZ_HEAD, "Settings", COL_ACCENT, 1, 0);
	ih = (size_y >= 480) ? 52 : min(36, floor((size_y - 52) / MSET_COUNT) - 4);
	y = 52;
	for (i = 0; i < MSET_COUNT; i = i + 1)
	{
		id = sprintf("set_sec%g", i);
		sui_action_element([8, y], [size_x - 16, ih], id, sui_noop);
		on = (mset_sec == i);
		hot = sui_is_hovered(id);
		// P1906: a tab, so the kit's outlined pill; the name and its line under it centred.
		UK_PillLook([8, y], [size_x - 16, ih], "", 16, on, hot, sui_is_held(id), 1, -1);
		if (ih >= 52)
		{
			UK_Label([24, y + 6], [size_x - 48, 22], MSet_Name(i), 16, on ? COL_ACCENT : COL_TEXT, 1);
			UK_Label([24, y + 27], [size_x - 48, 18], MSet_Sub(i), 12, COL_DIM, 1);
		}
		else
			UK_Label([24, y], [size_x - 48, ih], MSet_Name(i), 16, on ? COL_ACCENT : COL_TEXT, 1);
		if (sui_is_released(id)) MSet_Open(i);
		y = y + ih + 4;
	}
	ver = cvar_string("ui_menu_version");
	if (ver != "")
	if (size_y - 28 > y)
		sui_text([16, size_y - 28], '12 12 0', ui_fit_text(strcat("World of Surf ", ver), size_x - 32, '12 12 0'), SUI_THEME_MUTED, 1, 0);
	sui_pop_frame();
};

// Narrow: the sections as a wrapping row of buttons; returns the height used.
float(float width) MSet_Strip =
{
	local float i, x, y, w;
	x = y = 0;
	for (i = 0; i < MSET_COUNT; i = i + 1)
	{
		w = ceil(MT_Width(MSet_Name(i), 16, 0)) + 28;
		if (x > 0 && x + w > width) { x = 0; y = y + MSET_CH + 6; }
		if (UK_Chip(sprintf("set_sec%g", i), [x, y], [w, MSET_CH], MSet_Name(i), 16, mset_sec == i)) MSet_Open(i);
		x = x + w + 6;
	}
	return y + MSET_CH;
};

void(vector pos, vector size) MSet_Pane =
{
	local float top, page;
	sui_style_panel(pos, size, 12, 1);
	sui_push_frame(pos, size);
	sui_text('16 12 0', SZ_HEAD, MSet_Name(mset_sec), COL_ACCENT, 1, 0);
	sui_text('16 44 0', SZ_LABEL, ui_fit_text(MSet_Blurb(mset_sec), size_x - 32, SZ_LABEL), COL_DIM, 1, 0);
	top = 76;
	if (mset_sec == MSET_RAGDOLL)
	{
		mset_cx = 16;
		mset_cw = size_x - 32;
		page = MSet_Seg("set_ragdoll_page", top, "Player|Crashes|Effects|Physics", mset_ragpage);
		if (page >= 0 && page != mset_ragpage)
		{
			mset_ragpage = page;
			mset_scroll = '0 0 0';
			mset_contenth = 0;
		}
		top += MSET_CH + 12;
	}
	mset_view = [size_x - 32, size_y - top - 12];
	// Last frame's height decides the gutter, so a section change settles in one frame.
	mset_scrolling = (mset_contenth > mset_view_y);
	mset_w = mset_view_x - (mset_scrolling ? 14 : 0);
	mset_stacked = (mset_w < 560);
	mset_rh = mset_stacked ? 90 : 56;
	mset_lw = bound(200, floor(mset_w * 0.34), 300);
	mset_cx = mset_stacked ? 14 : mset_lw;
	mset_cw = mset_w - mset_cx - 12;
	sui_scroll_view_begin("set_rows", [16, top], mset_view, [mset_w, max(1, mset_contenth)], mset_scroll,
	                      [0, mset_scrolling ? 14 : 0], 40);
	mset_y = 0;
	mset_rows = 0;
	if (mset_sec == MSET_CONTROLS) MSet_Controls();
	else if (mset_sec == MSET_AUDIO) MSet_Audio();
	else if (mset_sec == MSET_SCENE) MSet_Scene();
	else if (mset_sec == MSET_SPEED) MSet_Speed();
	else if (mset_sec == MSET_SKY) MSet_Sky();
	else if (mset_sec == MSET_RAGDOLL) MSet_Ragdoll();
	else MSet_Online();
	mset_contenth = mset_y - MSET_GAP;
	sui_scroll_view_end();
	sui_pop_frame();
};

void(vector size) MSet_Draw =
{
	local float h;
	mt_fit_used = 0;                // MT_Place's per-frame cache slots, as MT_Draw resets them
	if (menu_screen == SCREEN_VISUALS)
		mset_sec = (mm_vispage == 1) ? MSET_SPEED : ((mm_vispage == 2) ? MSET_SKY : MSET_SCENE);
	mset_content = size;
	if (size_x >= 700)
	{
		mset_railw = bound(196, floor(size_x * 0.22), 250);
		MSet_Rail('0 0 0', [mset_railw, size_y]);
		mset_panesize = [size_x - mset_railw - 12, size_y];
		MSet_Pane([mset_railw + 12, 0], mset_panesize);
	}
	else
	{
		mset_railw = 0;
		h = MSet_Strip(size_x);
		mset_panesize = [size_x, size_y - h - 12];
		MSet_Pane([0, h + 12], mset_panesize);
	}
};

void() MSet_Probe =
{
	if (mset_sec == MSET_RAGDOLL) print(sprintf("settings: ragdoll page %g\n", mset_ragpage));
	if (mset_sec == MSET_SPEED) print(sprintf("settings: shader warm-up flags %g local %g\n", cvar_type("r_glsl_warm"), checkbuiltin(localcmd_local)));
	print(sprintf("settings: screen %g section %g %s content %gx%g rail %g\n", menu_screen, mset_sec,
	              MSet_Word(mset_sec), mset_content_x, mset_content_y, mset_railw));
	print(sprintf("settings: pane %gx%g view %gx%g rows %g height %g\n", mset_panesize_x, mset_panesize_y,
	              mset_view_x, mset_view_y, mset_rows, mset_contenth));
	print(sprintf("settings: scroll %g scrolling %g stacked %g label %g control %g+%g\n", mset_scroll_y,
	              mset_scrolling, mset_stacked, mset_lw, mset_cx, mset_cw));
};

// ui_settings [controls|audio|scene|speed|sky|online|ragdoll|probe]
void(string page) MSet_OpenRagdoll =
{
	MSet_Open(MSET_RAGDOLL);
	if (page == "crashes") mset_ragpage = 1;
	else if (page == "effects") mset_ragpage = 2;
	else if (page == "physics") mset_ragpage = 3;
};

void(string arg) MSet_Command =
{
	local float i;
	if (arg == "probe") { MSet_Probe(); return; }
	if (menu_screen != SCREEN_SETTINGS) MSet_Open(mset_sec);
	for (i = 0; i < MSET_COUNT; i = i + 1)
		if (!strcmp(arg, MSet_Word(i))) MSet_Open(i);
	print(sprintf("ui_settings: open %s\n", MSet_Word(mset_sec)));
};
