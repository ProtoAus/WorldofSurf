// P1638: Settings as a browser page like Lobbies/Maps: a section rail beside one pane of rows.
// It replaces MH_Settings (m_home.qc) and the VISUALS screen (m_milk.qc); every write is
// theirs, unchanged (cvar_set, MM_Seta, localcmd, localcmd_local). SCREEN_VISUALS still
// opens here, on the section mm_vispage names (milk_bootcheck sets both).

// P2597 (Lex 22 Dec): five sections, General first. General repeats the settings most players change;
// Christmas, Menu scene, Performance, In-game sky and Ragdoll are gone (their cvars and the in-game
// panels remain). Lex 23 Dec: Controls too, its rows are on General. Numbers are rail order.
// P3038 (Lex 29 Dec: "getting flooded and confusing"): General and Graphics are split into pages, each setting is in one
// place (the volumes in Audio, FPS limit and VSync in Graphics), and what this PC cannot have is grey, with what it needs.
#define MSET_GENERAL    0
#define MSET_GFX        1
#define MSET_AUDIO      2
#define MSET_KEYS       3
#define MSET_PAD        4       // P2689
#define MSET_ONLINE     5
#define MSET_COUNT      6
#define MSET_READONLY   32      // CVAR_TYPEFLAG_READONLY
#define MSET_CH         32      // control height
#define MSET_GAP        8       // between rows
#define MSET_SENS_LO    0.05    // the slider's log travel, as config_menu's (cl_keycfg.qc)
#define MSET_SENS_HI    10
#define MSET_RAMP_MIX   0.7     // sfx_ramp's default against sfx_air and sfx_strafe (sh_gameaudio.qc)

float mset_ragslide;
float mset_page[MSET_COUNT], mset_pagedraw; // the page each section shows; the one being drawn
float mset_padfocus;            // P2689: put a controller's cursor on the first row of what was just opened
float mset_sec, mset_rows, mset_stacked, mset_contenth, mset_y;
float mset_w, mset_rh, mset_lw, mset_cx, mset_cw, mset_railw, mset_scrolling;
vector mset_scroll, mset_content, mset_panesize, mset_view;

string(float s) MSet_Name =
{
	if (s == MSET_GENERAL) return "General";
	if (s == MSET_KEYS) return "Key bindings";
	if (s == MSET_PAD) return "Controller";
	if (s == MSET_GFX) return "Graphics";
	if (s == MSET_AUDIO) return "Audio";
	return "Online & privacy";
};

string(float s) MSet_Sub =
{
	if (s == MSET_GENERAL) return "Mouse, player, screen";
	if (s == MSET_KEYS) return "Keyboard and mouse";
	if (s == MSET_PAD) return "Sticks and buttons";
	if (s == MSET_GFX) return "Frame rate and quality";
	if (s == MSET_AUDIO) return "Volume and surf sounds";
	return "Terms, updates, journal";
};

string(float s) MSet_Blurb =
{
	if (s == MSET_GENERAL) return "Mouse, turning and your player. Hover a setting for details.";
	if (s == MSET_KEYS) return "Each action has a primary key and two alternates. Changes apply at once.";
	if (s == MSET_PAD) return sprintf("%s on a button changes it, + adds one, %s clears it. %s / %s change section.", Pad_Label("GP_A"), Pad_Label("GP_X"), Pad_Label("GP_LSHOULDER"), Pad_Label("GP_RSHOULDER"));
	if (s == MSET_GFX) return "Hover a setting for details. Grey ones say what they need.";
	if (s == MSET_AUDIO) return "Changes apply at once.";
	return "Lobbies, the board and story need the online terms. F2 opens these pages anywhere.";
};

// `ui_settings <word>`'s names, in section order.
string(float s) MSet_Word =
{
	if (s == MSET_GENERAL) return "general";
	if (s == MSET_KEYS) return "keys";
	if (s == MSET_PAD) return "controller";
	if (s == MSET_GFX) return "graphics";
	if (s == MSET_AUDIO) return "audio";
	return "online";
};

// P3038: a section's pages, "" for a section without. A page's first word opens it: `ui_settings graphics upscaling`.
#define MSET_G_MOUSE    0
#define MSET_G_PLAYER   1
#define MSET_V_DISPLAY  0
#define MSET_V_QUALITY  1
#define MSET_V_UPSCALE  2
#define MSET_V_EFFECTS  3
#define MSET_V_ADVANCED 4
string(float s) MSet_Pages =
{
	if (s == MSET_GENERAL) return "Mouse and turning|Player and screen";
	if (s == MSET_GFX) return "Display|Quality|Upscaling and AI|Effects|Advanced";
	return "";
};
string(string opts, float i) MSet_Opt;
float(float dead, float i) Gfx_IsDead;                                          // sh_gfx.qc, further down
float(float dead, float cur, float dir, float n, float wrap) Gfx_StepLive;
float(float s) MSet_PageCount = { return MSet_Pages(s) == "" ? 1 : tokenizebyseparator(MSet_Pages(s), "|"); };

#include "m_setsearch.qc"

void(float s) MSet_Open =
{
	MSet_Clear();
	mset_sec = bound(0, s, MSET_COUNT - 1);
	menu_screen = SCREEN_SETTINGS;
};

void(float s, float page) MSet_OpenPage =
{
	MSet_Open(s);
	mset_page[mset_sec] = bound(0, page, MSet_PageCount(mset_sec) - 1);
};

// A controller's shoulder buttons: through this section's pages, then the next section.
void(float dir) MSet_Step =
{
	local float s, page;
	s = mset_sec;
	page = mset_page[s] + dir;
	if (page < 0 || page >= MSet_PageCount(s))
	{
		s = (s + MSET_COUNT + dir) % MSET_COUNT;
		page = (dir > 0) ? 0 : MSet_PageCount(s) - 1;
	}
	MSet_OpenPage(s, page);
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
float(string label, string hint, vector colour) MSet_ColouredRow =
{
	local float y, cy, tw;
	if (mset_heading)
	{
		sui_text([4, mset_y + 3], SZ_LABEL, MSet_Pages(mset_group) == "" ? MSet_Name(mset_group) :
			strcat(MSet_Name(mset_group), "  /  ", MSet_Opt(MSet_Pages(mset_group), mset_pagedraw)), COL_ACCENT, 1, 0);
		mset_heading = FALSE;
		mset_y += 28;
	}
	y = mset_y;
	mset_y = y + mset_rh + MSET_GAP;
	mset_rows = mset_rows + 1;
	// Broad queries can match every row. Keep off-screen widgets out of SUI's hit list.
	if (y + mset_rh < mset_scroll_y || y >= mset_scroll_y + mset_view_y) return -1;
	sui_roundbox([0, y], [mset_w, mset_rh], 8, SUI_THEME_WELL, 0.9);
	tw = mset_stacked ? mset_w - 28 : mset_lw - 28;
	sui_text([14, y + 10], SZ_LABEL, ui_fit_text(label, tw, SZ_LABEL), colour, 1, 0);
	sui_text([14, y + 31], '12 12 0', ui_fit_text(hint, tw, '12 12 0'), COL_DIM, 1, 0);
	cy = mset_stacked ? y + 48 : y + floor((mset_rh - MSET_CH) * 0.5);
	return cy;
};

float(string label, string hint) MSet_Row = { return MSet_ColouredRow(label, hint, COL_TEXT); };

// Negative y means no widget: filtered out or outside the scroll window.
float(string label, string hint, string aliases) MSet_FilterRow =
{
	if (!MSet_Match(label, hint, aliases)) return -1;
	return MSet_Row(label, hint);
};

// A wrapped note under the rows.
void(string text, vector colour) MSet_Note =
{
	if (mset_searching) return;
	mset_y = mset_y + ui_para([4, mset_y + 2], mset_w - 8, '12 12 0', 18, text, colour, TRUE) + 10;
};

/*
  The choices as one segmented row (ids id0..idN-1, as MM_ChipRow named them), or a
  [<] choice [>] stepper (id_prev, id_next) where they do not fit. Returns the index
  clicked, the current one included, or -1. P3038: `dead` has a bit for each choice this
  PC cannot have (Gfx_Dead): drawn grey, no click, and the stepper goes past it.
*/
float(string opts, float i) MSet_ChoiceW = { return max(52, ceil(MT_Width(MSet_Opt(opts, i), 16, 0)) + 24); };
float(string opts) MSet_SegW =
{
	local float n, i, total;
	n = tokenizebyseparator(opts, "|");
	total = 4;
	for (i = 0; i < n; i = i + 1)
		total = total + MSet_ChoiceW(opts, i) + 4;
	return (total <= mset_cw) ? total : min(mset_cw, 300);
};

float(string id, float y, string opts, float cur, float dead = 0) MSet_Seg =
{
	local float n, i, x, w, total, hit, prev, next;
	local vector fill, edge, ink;
	local string cid;
	if (y < 0) return -1;
	n = tokenizebyseparator(opts, "|");
	total = -4;
	for (i = 0; i < n; i = i + 1)
		total = total + MSet_ChoiceW(opts, i) + 4;
	hit = -1;
	if (total + 8 <= mset_cw)
	{
		x = mset_cx + 4;
		UK_SegWell([x - 2, y - 2], [total + 4, MSET_CH + 4]);
		for (i = 0; i < n; i = i + 1)
		{
			w = MSet_ChoiceW(opts, i);
			cid = sprintf("%s%g", id, i);
			if (Gfx_IsDead(dead, i))
				UK_ChoiceLook([x - 2, y - 2], [w + 4, MSET_CH + 4], MSet_Opt(opts, i), 16, i == cur, SUI_THEME_MUTED, SUI_THEME_MUTED, 0.6);
			else if (UK_Seg(cid, [x - 2, y - 2], [w + 4, MSET_CH + 4], MSet_Opt(opts, i), 16, i == cur)) hit = i;
			x = x + w + 4;
		}
	}
	else
	{
		w = min(mset_cw, 300);
		prev = Gfx_StepLive(dead, cur, -1, n, TRUE);
		next = Gfx_StepLive(dead, cur, 1, n, TRUE);
		if (MT_Button(strcat(id, "_prev"), [mset_cx, y], [MSET_CH, MSET_CH], "<", 0, prev >= 0)) hit = prev;
		fill = SUI_THEME_SELECTED; edge = SUI_THEME_ACCENT; ink = COL_TEXT;
		if (prev < 0) { fill = SUI_THEME_CHIP; edge = SUI_THEME_EDGE; }
		if (cur >= 0)
		if (Gfx_IsDead(dead, cur)) ink = SUI_THEME_MUTED;
		sui_style_box([mset_cx + MSET_CH + 4, y], [w - 2 * MSET_CH - 8, MSET_CH], 7, fill, edge, 1);
		MT_Place([mset_cx + MSET_CH + 12, y], [w - 2 * MSET_CH - 24, MSET_CH], MSet_Opt(opts, cur), 16, ink, 1);
		if (MT_Button(strcat(id, "_next"), [mset_cx + w - MSET_CH, y], [MSET_CH, MSET_CH], ">", 0, next >= 0)) hit = next;
	}
	if (hit >= 0)
	{
		MM_Sfx("click", 0.4);
		dprint(sprintf("settings: %s -> %g (%s)\n", id, hit, MSet_Opt(opts, hit)));
	}
	return hit;
};

// A line beside the choices, where it fits: what a grey one needs, or when a change shows.
float(string opts, string note) MSet_NoteFits =
{
	return note != "" && MSet_SegW(opts) + 16 + ceil(MT_Width(note, 12, 0)) <= mset_cw;
};
void(float y, string opts, string note, vector colour) MSet_NoteAt =
{
	if (y >= 0) sui_text([mset_cx + MSet_SegW(opts) + 16, y + 10], '12 12 0', note, colour, 1, 0);
};

/*
  [-] track [+] value. The track is sui_slidercontrol (drag, or left/right while
  hovered) writing through `slide` with t in 0..1; returns -1/+1 for the buttons.
*/
float(string id, string downid, string upid, float y, float t, float steps, string value,
      void(float t) slide) MSet_Slider =
{
	local float x, tw, r, kx;
	if (y < 0) return 0;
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
	if (y < 0) return;
	x = mset_cx;
	if (key != "") x = x + MSet_Keycap([x, y], key) + 10;
	MT_Place([x, y], [mset_cx + mset_cw - x, MSET_CH], text, 16, colour);
};

// A status pill after a button, where it fits.
void(float x, float y, string text, vector colour) MSet_PillAt =
{
	if (y >= 0 && x + MT_Width(text, 12, 0) + 16 <= mset_cx + mset_cw)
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

// P2597: one Surf sounds level. 100% is the stock mix (ramp 0.7, air and strafe wind 1); the
// wind's onset, sound choices and stereo keep their own cvars.
float() MSet_SurfSfx =
{
	return bound(0, max(max(cvar("sfx_air"), cvar("sfx_strafe")), cvar("sfx_ramp") / MSET_RAMP_MIX), 1);
};

void(float t) MSet_SurfSfxSlide =
{
	t = bound(0, rint(bound(0, t, 1) * 20) / 20, 1);
	if (fabs(cvar("sfx_air") - t) < 0.001 && fabs(cvar("sfx_strafe") - t) < 0.001)
	if (fabs(cvar("sfx_ramp") - t * MSET_RAMP_MIX) < 0.001)
		return;                             // a held drag lands here every frame
	cvar_set("sfx_ramp", ftos(t * MSET_RAMP_MIX));
	cvar_set("sfx_air", ftos(t));
	cvar_set("sfx_strafe", ftos(t));
	dprint(sprintf("settings: surf sounds -> %s\n", ftos(t)));
};

// ---------------------------------------------------------------- sections --

#include "../shared/sh_xmasmigration.qc"

// Reading an unregistered game cvar creates it empty before the first map.
float(string name, float fallback) MSet_RagValue =
{
	local string migration;
	if (!cvar_type(name)) return fallback;
	migration = Xmas_Migration(name);
	if (migration != "") return stof(migration);
	return cvar(name);
};

void(string name, float value) MSet_RagSet = { MM_Seta(name, sprintf("%g", value)); };

void(string name, string label, string hint, float fallback, string opts) MSet_RagChoice =
{
	local float cy, v, hit;
	cy = MSet_FilterRow(label, hint, strcat(name, " ", opts));
	if (cy < 0) return;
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
	cy = MSet_FilterRow(label, hint, name);
	if (cy < 0) return;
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

// ---------------------------------------------------------------- rows --
// Rows that General shares with another section. In a search each shows once, in its own section.

void() MSet_SensRow =
{
	local float cy, v, r;
	cy = MSet_FilterRow("Mouse sensitivity", "Drag, or step by 0.05", "mouse speed");
	v = cvar("sensitivity");
	r = MSet_Slider("set_sens", "home_sens_down", "home_sens_up", cy, MSet_SensT(v), 0, sprintf("%.2f", v), MSet_SensSlide);
	if (r) MSet_SensSet(v + r * 0.05);
};

// P2803: the same keys while standing, for a prestrafe. 0 is "as in the air"; older engines lack the cvar.
void() MSet_GroundTurnRow =
{
	local float same;
	if (!cvar_type("cl_yawspeed_ground")) return;
	same = (cvar("cl_yawspeed_ground") <= 0);
	MSet_RagSlider("cl_yawspeed_ground", "Ground turn speed", "Left / right on the ground, for prestrafes", '0 1000 5', 0, same ? "Same" : "%g");
};

void() MSet_TurnRows =
{
	MSet_RagSlider("cl_yawspeed", "Turn speed", "Left / right, degrees per second", '0 1000 5', 60, "%g");
	MSet_GroundTurnRow();
	MSet_RagSlider("cl_yawspeed2", "Second turn speed", "Alternate turn keys", '0 1000 5', 60, "%g");
};

void() MSet_VolumeRow =
{
	local float cy, v, r;
	cy = MSet_FilterRow("Volume", "Every game sound", "master sfx effects volume");
	v = cvar("volume");
	r = MSet_Slider("set_vol", "home_vol_down", "home_vol_up", cy, v, 20, sprintf("%g%%", floor(v * 100 + 0.5)), MSet_VolSlide);
	// MH_Settings' steps and bounds.
	if (r < 0) { cvar_set("volume", ftos(max(0, v - 0.05))); dprint("settings: volume down\n"); }
	if (r > 0) { cvar_set("volume", ftos(min(1, v + 0.05))); dprint("settings: volume up\n"); }
};

void() MSet_SurfSfxRow =
{
	local float cy, v, r;
	cy = MSet_FilterRow("Surf sounds", "Ramp slide, air rush and strafe wind", "sfx_ramp sfx_air sfx_strafe wind slide volume");
	v = MSet_SurfSfx();
	r = MSet_Slider("set_surfsfx", "set_surfsfx_down", "set_surfsfx_up", cy, v, 20,
	                v > 0 ? sprintf("%g%%", max(1, floor(v * 100 + 0.5))) : "Off", MSet_SurfSfxSlide);
	if (r) MSet_SurfSfxSlide(v + r * 0.05);
};

float() MSet_XmasSeason = { return Xmas_InSeason(); };

// P2597: r_christmas and r_xmas_snowpatch as one choice. Turning it on in season picks Auto (2), so it
// ends by itself on 9 Jan; out of season On is 1. An existing On or Auto is kept.
void() MSet_XmasRow =
{
	local float cy, mode, on, cur, hit;
	cy = MSet_FilterRow("Christmas", "Snow patches: from the next map",
	                    "r_christmas r_xmas_snowpatch xmas winter holidays snow decorations");
	if (cy < 0) return;
	mode = MSet_RagValue("r_christmas", 2);
	on = (mode == 1 || (mode == 2 && MSet_XmasSeason()));
	cur = 0;
	if (on) cur = (MSet_RagValue("r_xmas_snowpatch", 0) > 0) ? 2 : 1;
	if (cvar_type("r_christmas") & MSET_READONLY)
	{
		MSet_Info(cy, "", strcat(on ? "On" : "Off", " (locked)"), COL_DIM);
		return;
	}
	hit = MSet_Seg("set_xmas", cy, "Off|On|On + snow patches", cur);
	if (hit < 0 || hit == cur) return;
	Xmas_Migrate(MM_Seta);                  // before the write, so an explicit Off sticks
	if (!hit)
	{
		MM_Seta("r_christmas", "0");
		return;
	}
	if (!on) MM_Seta("r_christmas", MSet_XmasSeason() ? "2" : "1");
	MM_Seta("r_xmas_snowpatch", (hit == 2) ? "1" : "0");
};

void() MSet_SkyRow =
{
	local float cy, hit;
	cy = MSet_FilterRow("In-game sky", "The map's own, or a visualizer", "milk_sky r_skybox skybox visualizer");
	hit = MSet_Seg("mv_s", cy, "Map skybox|Visualizer", cvar("milk_sky") ? 1 : 0);
	if (hit >= 0)
	{
		MM_Seta("milk_sky", ftos(hit));
		// r_skybox is not archived: csprogs re-applies milk_sky at every map. P1683: so with no map there is
		// no sky to change (each change re-parsed every shader before the engine's P1683: a menu hitch).
		if (clientstate() == 2)
			localcmd(hit ? "r_skybox milk\n" : "r_skybox \"\"\n");
	}
};

void() MSet_ModelRow =
{
	local float cy, v, hit;
	local string models;
	models = "Quake|Ragdoll Man|Ball";
	cy = MSet_FilterRow("Player model", "Ragdoll Man's looks: Inventory", "cl_ragdoll_player quake ragdoll man avatar ball arrow velocity tutorial");
	v = MSet_RagValue("cl_ragdoll_player", 2);
	if (v != 1 && v != 3) v = 2;
	// Only the engine's local commands may change models and mount Quake files.
	if (!checkbuiltin(localcmd_local) || (cvar_type("cl_ragdoll_player") & MSET_READONLY))
		MSet_Info(cy, "", strcat(MSet_Opt(models, v - 1), " (locked)"), COL_DIM);
	else
	{
		hit = MSet_Seg("set_cl_ragdoll_player", cy, models, v - 1);
		if (hit == 2) localcmd_local("seta cl_ragdoll_player 3\n");
		else if (hit >= 0) localcmd_local(hit ? "ragdoll on\n" : "quake on\n");
	}
};

void() MSet_WarmRow =
{
	local float cy, cur, hit;
	if (!cvar_type("r_glsl_warm")) return;
	cy = MSet_FilterRow("Shader warm-up", "Longer loads, fewer stutters", "r_glsl_warm stutter");
	cur = (fabs(cvar("r_glsl_warm")) >= 1);
	if (!checkbuiltin(localcmd_local) || (cvar_type("r_glsl_warm") & MSET_READONLY))
		MSet_Info(cy, "", cur ? "On (locked)" : "Off (locked)", COL_DIM);
	else
	{
		hit = MSet_Seg("set_warm", cy, "Off|On", cur);
		if (hit >= 0) localcmd_local(hit ? "r_glsl_warm 1\n" : "r_glsl_warm 0\n");
	}
};

// Graphics, Display.
void() MSet_FpsRows =
{
	MSet_RagSlider("cl_maxfps", "FPS limit", "Frame rate cap; 0 for unlimited", '0 1000 1', 1000, "%g");
	if (mset_searching)
		MSet_RagSlider("fps_max_menu", "Menu FPS limit", "In the title menu; 0 is the same as in the game", '0 360 10', 120, "%g");
	MSet_RagChoice("vid_vsync", "VSync", "Vertical sync; restart if needed", 0, "Off|On");
};

#include "m_setgfx.qc"
#include "m_setkeys.qc"
#include "m_setpad.qc"

// ---------------------------------------------------------------- sections --

void() MSet_GeneralMouse =
{
	MSet_SensRow();
	if (strstrofs(cvar_description("zoom_sensitivity_ratio"), "Patch 2712", 0) >= 0)
		MSet_RagSlider("zoom_sensitivity_ratio", "Scope sensitivity", "Scout's scope; 1 is as in CS", '0.1 3 0.05', 1, "%.2f");
	MSet_TurnRows();
};

void() MSet_GeneralPlayer =
{
	local float cy, v, r, hit;
	local string k;
	MSet_ModelRow();
	if (mset_searching || MSet_RagValue("cl_ragdoll_player", 2) == 1)
		MSet_RagChoice("cl_quake_voice", "Quake grunts", "Jump and pain sounds, from your Quake", 1, "Off|On");
	MSet_RagChoice("cl_legs", "First-person legs", "Your legs when you look down", 1, "Off|On");
	if (mset_searching || MSet_RagValue("cl_legs", 1))
		MSet_RagSlider("cl_legs_alpha", "Legs opacity", "Lower is more see-through", '0.05 1 0.05', 0.2, "%.2f");
	MSet_RagChoice("cl_ragdoll_crash", "Crashes", "Tumble when you hit a wall", 1, "Off|On");
	MSet_RagSlider("cl_ragdoll_max", "Body limit", "Fewer crash bodies run faster", '1 16 1', 5, "%g");
	// P2301: only an engine that has the setting (its type flags include 8, an engine cvar)
	if (cvar_type("cl_noclipsmooth_time") & 8)
	{
		cy = MSet_FilterRow("Noclip weight", "How slowly noclip starts and stops", "cl_noclipsmooth_time");
		v = bound(50, cvar("cl_noclipsmooth_time"), 1500);
		r = MSet_Slider("set_ncweight", "set_ncweight_down", "set_ncweight_up", cy, (v - 50) / 1450, 29,
		                sprintf("%g ms", v), MSet_NoclipWeight);
		if (r) MSet_NoclipWeight((v - 50) / 1450 + r / 29);
	}
	cy = MSet_FilterRow("HUD layout", "Move, resize and switch HUD parts", "hud_edit");
	k = MSet_Key("hud_edit");
	MSet_Info(cy, k, (k != "") ? "in a game" : "hud_edit in a game (no key bound)", COL_DIM);
	MSet_SkyRow();
	MSet_XmasRow();
	cy = MSet_FilterRow("Joke screens", "GHEY, WASTED and YOU DIED", "hud_jokes");
	hit = MSet_Seg("set_jokes", cy, "Off|On", MSet_RagValue("hud_jokes", 0) ? 1 : 0);
	if (hit >= 0) MM_Seta("hud_jokes", ftos(hit));
};

void(float page) MSet_General =
{
	if (page == MSET_G_MOUSE) MSet_GeneralMouse();
	else MSet_GeneralPlayer();
};

void() MSet_Audio =
{
	local float cy, v, r, hit;
	MSet_VolumeRow();
	MSet_SurfSfxRow();
	cy = MSet_FilterRow("Movement sounds", "Footsteps, landings and water; also scales surf sounds", "cl_game_sfx volume");
	v = bound(0, cvar("cl_game_sfx"), 1);
	r = MSet_Slider("set_movesfx", "set_movesfx_down", "set_movesfx_up", cy, v, 20,
	                v > 0 ? sprintf("%g%%", max(1, floor(v * 100 + 0.5))) : "Off", MSet_MoveSfxSlide);
	if (r) MSet_MoveSfxSlide(v + r * 0.05);
	cy = MSet_FilterRow("Other surfers", "Hear nearby slides and swings, and who you spectate", "sfx_lobby");
	hit = MSet_Seg("set_lobbysfx", cy, "off|on", cvar("sfx_lobby") != 0);
	if (hit >= 0) MM_Seta("sfx_lobby", ftos(hit));
	cy = MSet_FilterRow("Menu sounds", "Hover ticks, clicks and flights", "milk_sfx");
	hit = MSet_Seg("mv_x", cy, "off|on", cvar("milk_sfx") ? 1 : 0);
	if (hit >= 0) MM_Seta("milk_sfx", ftos(hit));
	cy = MSet_FilterRow("Muffle game in menu", "Low-pass a game behind the menu", "milk_lowpass");
	hit = MSet_Seg("mu_l", cy, "off|on", cvar("milk_lowpass") ? 1 : 0);
	if (hit >= 0) MM_Seta("milk_lowpass", ftos(hit));
	MSet_Note("Movement sounds use Half-Life 2 and Counter-Strike: Source audio from any installed Source game (HL2, CS:S, Garry's Mod, TF2, Portal), scaled by Volume.", COL_DIM);
};

void() MSet_Online =
{
	local float cy, w, online;
	online = (ms_consent >= FS_TERMS_ONLINE);
	cy = MSet_FilterRow("Online play", online ? "Lobbies, boards and story are on" : "Offline only until you accept", "privacy terms");
	w = ceil(MT_Width("Privacy & online terms", 16, 0)) + 32;
	// P1703 review 2: through F2's Terms page (Back returns here), not the bare first-boot screen
	if (cy >= 0)
	if (MT_Button("home_privacy", [mset_cx, cy], [w, MSET_CH], "Privacy & online terms")) { ui_f2_open("terms"); ui_f2_back = SCREEN_SETTINGS; }
	MSet_PillAt(mset_cx + w + 12, cy, online ? "ONLINE" : "OFFLINE", online ? SUI_THEME_GOOD : SUI_THEME_WARN);
	// F2's pages; Back there returns here (ui_f2_back).
	cy = MSet_FilterRow("Patch notes", "What changed in each build", "changelog");
	if (cy >= 0)
	if (MT_Button("set_notes", [mset_cx, cy], [96, MSET_CH], "Open")) { ui_f2_open("notes"); ui_f2_back = SCREEN_SETTINGS; }
	cy = MSet_FilterRow("Updates", "Check for and install a release", "version");
	if (cy >= 0)
	if (MT_Button("set_updates", [mset_cx, cy], [96, MSET_CH], "Open")) { ui_f2_open("updates"); ui_f2_back = SCREEN_SETTINGS; }
	MSet_RagChoice("ui_update_auto", "Install updates by itself", "Restarts at the title screen when one is ready", 1, "Off|On");
	cy = MSet_FilterRow("Input journal", "Uploads for private anti-cheat review", "rec_hid_upload");
	if (cy >= 0)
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
	ih = min(52, floor((size_y - 52) / MSET_COUNT) - 4);
	y = 52;
	for (i = 0; i < MSET_COUNT; i = i + 1)
	{
		id = sprintf("set_sec%g", i);
		sui_action_element([8, y], [size_x - 16, ih], id, sui_noop);
		on = (!mset_searching && mset_sec == i);
		hot = sui_is_hovered(id);
		// The subtitle is part of the target; only the section name is underlined.
		UK_ChoiceLook([24, y + (ih >= 52 ? 4 : 0)], [size_x - 48, ih >= 52 ? 22 : ih],
		              MSet_Name(i), 16, on, COL_ACCENT, hot ? COL_TEXT : (on ? COL_ACCENT : COL_DIM), 1);
		if (ih >= 52)
			UK_Label([24, y + 28], [size_x - 48, 18], MSet_Sub(i), 12, SUI_THEME_MUTED, 1);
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
		if (UK_Seg(sprintf("set_sec%g", i), [x, y], [w, MSET_CH], MSet_Name(i), 16, !mset_searching && mset_sec == i)) MSet_Open(i);
		x = x + w + 6;
	}
	return y + MSET_CH;
};

// The section's pages, wrapping where the pane is narrow. Returns the height used.
float(vector pos, float width) MSet_PageStrip =
{
	local float i, n, x, y, w;
	local string pages;
	pages = MSet_Pages(mset_sec);
	n = MSet_PageCount(mset_sec);
	x = y = 0;
	for (i = 0; i < n; i = i + 1)
	{
		w = ceil(MT_Width(MSet_Opt(pages, i), 16, 0)) + 24;
		if (x > 0 && x + w > width) { x = 0; y = y + MSET_CH + 4; }
		if (UK_Seg(sprintf("set_page%g", i), pos + [x, y], [w, MSET_CH], MSet_Opt(pages, i), 16, i == mset_page[mset_sec]))
		{
			MM_Sfx("click", 0.4);
			MSet_OpenPage(mset_sec, i);
		}
		x = x + w + 4;
	}
	UK_Rule(pos + [0, y + MSET_CH - 1], width);
	return y + MSET_CH;
};

void(vector pos, vector size) MSet_Pane =
{
	local float top, i, n, page, first;
	sui_style_panel(pos, size, 12, 1);
	sui_push_frame(pos, size);
	MSet_Search(size_x);
	top = 76;
	if (!mset_searching && MSet_Pages(mset_sec) != "") top = top + MSet_PageStrip([16, top - 4], size_x - 32) + 6;
	mset_view = [size_x - 32, size_y - top - 12];
	if (!mset_searching && mset_sec == MSET_KEYS)
	{
		mset_contenth = mset_scrolling = mset_stacked = 0;
		MSet_KeyList([16, top], mset_view);
		mset_rows = bl_n;
		sui_pop_frame();
		return;
	}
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
	first = _action_elements_index;
	for (i = 0; i < MSET_COUNT; i = i + 1)
	{
		mset_group = i;
		if (!mset_searching && mset_group != mset_sec) continue;
		n = MSet_PageCount(i);
		for (page = 0; page < n; page = page + 1)
		{
			if (!mset_searching && page != mset_page[i]) continue;
			mset_pagedraw = page;
			mset_heading = mset_searching;
			if (mset_group == MSET_GENERAL) MSet_General(page);
			else if (mset_group == MSET_KEYS) MSet_Keys();
			else if (mset_group == MSET_PAD) MSet_Pad();
			else if (mset_group == MSET_GFX) MSet_Graphics(page);
			else if (mset_group == MSET_AUDIO) MSet_Audio();
			else MSet_Online();
		}
	}
	if (mset_padfocus && first < _action_elements_index)
	{
		deactivate_mouse_cursor();
		_sui_mouse_move(_action_elements[first].pos + _action_elements[first].size * 0.5, FALSE);
		mset_padfocus = FALSE;
	}
	if (mset_searching && !mset_rows)
		sui_text('4 12 0', SZ_LABEL, "No matching settings. Try another word.", COL_DIM, 1, 0);
	mset_contenth = max(0, mset_y - MSET_GAP);
	sui_scroll_view_end();
	sui_pop_frame();
};

void(vector size) MSet_Draw =
{
	local float h;
	if (!mset_open && pad_last) mset_padfocus = TRUE;
	mset_open = TRUE;
	mt_fit_used = 0;                // MT_Place's per-frame cache slots, as MT_Draw resets them
	if (menu_screen == SCREEN_VISUALS)
		mset_sec = MSET_GENERAL;            // P2597: the menu-scene pages it opened are gone
	mset_content = size;
	if (size_x >= 700 && size_y >= 352)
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
	print(sprintf("settings: search terms %g focus %g capture %g\n", mset_searching, sui_text_has_focus("set_search"), mset_key_capture));
	if (bl_open)
		print(sprintf("settings: keys mode %g slot %g/%g first %g of %g tuning %g", bl_mode, bl_row, bl_col, bl_first, bl_n, bl_tuning),
		      sprintf(" look %g %g note [%s] number [%s] slots [%s]\n", bl_val[0], bl_val[1], bl_note, bl_text, cvar_string("cl_keyslots")));
	print(sprintf("settings: page %g of %g, this PC: %s\n", mset_page[mset_sec] + 1, MSet_PageCount(mset_sec), Gfx_ThisPC()));
	if (mset_sec == MSET_GFX) MSet_GfxProbe(mset_page[MSET_GFX]);
	if (mset_sec == MSET_GFX) print(sprintf("settings: shader warm-up flags %g local %g\n", cvar_type("r_glsl_warm"), checkbuiltin(localcmd_local)));
	print(sprintf("settings: screen %g section %g %s content %gx%g rail %g\n", menu_screen, mset_sec,
	              MSet_Word(mset_sec), mset_content_x, mset_content_y, mset_railw));
	print(sprintf("settings: pane %gx%g view %gx%g rows %g height %g\n", mset_panesize_x, mset_panesize_y,
	              mset_view_x, mset_view_y, mset_rows, mset_contenth));
	print(sprintf("settings: scroll %g scrolling %g stacked %g label %g control %g+%g\n", mset_scroll_y,
	              mset_scrolling, mset_stacked, mset_lw, mset_cx, mset_cw));
};

// hud_ragdoll [page]: the ragdoll rows are on General now.
void(string page) MSet_OpenRagdoll = { MSet_OpenPage(MSET_GENERAL, MSET_G_PLAYER); };

// ui_settings [general|graphics|audio|keys|controller|online|probe] [page]; the removed sections' words open where their rows went.
void(string arg, string page) MSet_Command =
{
	local float i, k, n;
	if (arg == "probe") { MSet_Probe(); return; }
	if (menu_screen != SCREEN_SETTINGS) MSet_Open(mset_sec);
	if (!strcmp(arg, "controls")) MSet_OpenPage(MSET_GENERAL, MSET_G_MOUSE);
	if (!strcmp(arg, "speed")) MSet_OpenPage(MSET_GFX, MSET_V_DISPLAY);
	if (!strcmp(arg, "christmas") || !strcmp(arg, "scene") || !strcmp(arg, "sky") || !strcmp(arg, "ragdoll"))
		MSet_OpenPage(MSET_GENERAL, MSET_G_PLAYER);
	for (i = 0; i < MSET_COUNT; i = i + 1)
	{
		if (strcmp(arg, MSet_Word(i))) continue;
		MSet_Open(i);
		if (page == "") continue;
		n = MSet_PageCount(i);
		for (k = 0; k < n; k = k + 1)
			if (!strncmp(strtolower(MSet_Opt(MSet_Pages(i), k)), strtolower(page), strlen(page))) MSet_OpenPage(i, k);
	}
	print(sprintf("ui_settings: open %s, page %g\n", MSet_Word(mset_sec), mset_page[mset_sec] + 1));
};
