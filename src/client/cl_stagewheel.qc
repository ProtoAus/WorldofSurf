// P2588: hold to aim, release to run one ordinary `goto`. No cursor warp or view-angle writes.
#define SW_SLICES 8
#define SW_TAU 6.28318530718
float sw_open, sw_key, sw_count, sw_pages, sw_page, sw_first, sw_size;
int sw_generation;
vector sw_aim, sw_stick;
float sw_leg[ZONE_MAX + 1];             // 0 Main, positive stage, negative bonus

// Match SV_ZoneFindLeg: an end or a checkpoint alone is not a destination. Collapse
// duplicate start regions, keep gaps, and only split off Stage 1 on staged maps.
void() SW_List =
{
	local float z, t, s, staged;
	local float stages[ZONE_MAX], tracks[ZONE_MAXTRACKS];

	sw_count = staged = 0;
	for (s = 0; s < ZONE_MAX; s++) stages[s] = FALSE;
	for (t = 0; t < ZONE_MAXTRACKS; t++) tracks[t] = FALSE;
	for (z = 0; z < zone_count; z++)
	{
		t = zone_track[z];
		s = zone_seg[z];
		if (zone_type[z] != ZONE_START && zone_type[z] != ZONE_STAGE) continue;
		if (s == 0 && t >= 0 && t < ZONE_MAXTRACKS) tracks[t] = TRUE;
		if (t == 0 && s > 0 && s < ZONE_MAX) stages[s] = staged = TRUE;
	}
	if (tracks[0]) sw_leg[sw_count++] = 0;
	stages[0] = tracks[0] && staged;
	for (s = 0; s < ZONE_MAX; s++)
		if (stages[s]) sw_leg[sw_count++] = s + 1;
	for (t = 1; t < ZONE_MAXTRACKS; t++)
		if (tracks[t]) sw_leg[sw_count++] = -t;
};

// Balance pages so the last destination never gets an entire page to itself.
void(float page) SW_Page =
{
	sw_page = (page + sw_pages) % sw_pages;
	sw_first = ceil(sw_page * sw_count / sw_pages);
	sw_size = ceil((sw_page + 1) * sw_count / sw_pages) - sw_first;
	sw_aim = '0 0 0';
};

float() SW_Pick =
{
	local float turns;
	if (vlen(sw_aim) < 24) return -1;
	turns = atan2(sw_aim_x, -sw_aim_y) / SW_TAU;
	return floor((turns + 1) * sw_size + 0.5) % sw_size;
};

float() SW_Allowed =
{
	if (UI_CursorHeld() || chat_typing || sc_held || rec_sb_open || rec_sl_open || rec_sl_holding) return FALSE;
	if (rw_on || rec_wt_open || rec_wt_on || btl_on || Spec_Active() || !LT_StatsAreMine()) return FALSE;
	if (checkbuiltin(getcursormode)) return !getcursormode(TRUE);
	return TRUE;
};

float() SW_Command =
{
	local float pick, leg;
	if (argv(0) != "+stagewheel" && argv(0) != "-stagewheel") return FALSE;
	// Like +sl_hold, pair by the engine's key number. A bind written in Settings
	// is not cmdlevel_local, even when it was the player's own key press.
	// P2618: a Trick Surf map has no stages; its key opens the trick browser instead.
	if (strlen(serverkey("fs_tricks")) && !strncmp(serverkey("map"), "surf_trick_", 11))
	{
		if (argv(0) == "+stagewheel") localcmd("tricks\n");
		return TRUE;
	}
	if (argv(0) == "+stagewheel")
	{
		if (sw_open) return TRUE;
		if (cvar("cl_threadedphysics"))
		{
			print("Stage wheel needs cl_threadedphysics 0 for mouse input.\n");
			return TRUE;
		}
		if (!SW_Allowed()) return TRUE;
		if (Zone_WantsServer())
		{
			print("Stage wheel unavailable until the server's zones load.\n");
			return TRUE;
		}
		SW_List();
		if (!sw_count)
		{
			print("No starts are available on this map.\n");
			return TRUE;
		}
		sw_key = stof(argv(1));
		sw_generation = zone_generation;
		sw_pages = ceil(sw_count / SW_SLICES);
		SW_Page(0);
		sw_stick = '0 0 0';
		sw_open = TRUE;
		return TRUE;
	}
	if (!sw_open || sw_key != stof(argv(1))) return TRUE;
	sw_open = FALSE;
	pick = SW_Pick();
	if (pick < 0 || sw_generation != zone_generation || Zone_WantsServer() || !SW_Allowed()) return TRUE;
	leg = sw_leg[sw_first + pick];
	if (!leg) localcmd("goto main\n");
	else localcmd(sprintf("goto %s%g\n", leg < 0 ? "b" : "s", fabs(leg)));
	return TRUE;
};

float(float ev, float x, float y) SW_Input =
{
	if (ev == IE_MOUSEDELTA)
	{
		sw_aim += [x, y, 0];
		if (vlen(sw_aim) > 96) sw_aim = normalize(sw_aim) * 96;
		return TRUE;
	}
	if (ev == IE_JOYAXIS)
	{	// P2689: the right stick points. Back at rest it leaves the choice, as a mouse does.
		if (x == PAD_RT_RIGHT) sw_stick_x = y;
		else if (x == PAD_RT_DOWN) sw_stick_y = y;
		else return FALSE;
		if (vlen(sw_stick) > 0.6) sw_aim = normalize(sw_stick) * 96;
		return TRUE;
	}
	if (ev != IE_KEYDOWN && ev != IE_KEYUP) return FALSE;
	if ((x == K_ESCAPE || x == K_GP_B) && ev == IE_KEYDOWN)
	{
		sw_open = FALSE;
		return TRUE;
	}
	if (x == K_GP_DPAD_LEFT) x = K_MWHEELUP;
	if (x == K_GP_DPAD_RIGHT) x = K_MWHEELDOWN;
	if (x != K_MWHEELUP && x != K_MWHEELDOWN) return FALSE;
	if (ev == IE_KEYDOWN && sw_pages > 1) SW_Page(sw_page + (x == K_MWHEELDOWN ? 1 : -1));
	return TRUE;
};

vector(float angle) SW_Dir = { return [sin(angle), -cos(angle), 0]; };

// A convex strip per step: a single annular polygon would fill the hole as a fan.
void(vector p, float inner, float outer, float lo, float hi, vector col, float alpha) SW_Arc =
{
	local float i, steps;
	local vector a, b;
	steps = ceil((hi - lo) * (outer < 16 ? 16 : 112) / SW_TAU);
	a = SW_Dir(lo);
	for (i = 1; i <= steps; i++)
	{
		b = SW_Dir(lo + (hi - lo) * i / steps);
		R_BeginPolygon("", DRAWFLAG_TWOSIDED, TRUE);
		R_PolygonVertex(p + a * inner, '0 0 0', col, alpha);
		R_PolygonVertex(p + a * outer, '0 0 0', col, alpha);
		R_PolygonVertex(p + b * outer, '0 0 0', col, alpha);
		if (inner) R_PolygonVertex(p + b * inner, '0 0 0', col, alpha);
		R_EndPolygon();
		a = b;
	}
};

vector(float leg) SW_Color =
{
	if (leg < 0) return SUI_THEME_WARN;
	return leg ? SUI_THEME_ACCENT : SUI_THEME_GOOD;
};

void(vector p, string label, float size, vector col) SW_Text =
{
	local vector sz;
	sz = sui_native_text_size(size);
	sui_native_text(p - [stringwidth(label, TRUE, sz), sz_y, 0] * 0.5, label, size, col, 1);
};

void(vector scr) SW_Draw =
{
	local vector c, p, ink, accent;
	local float r, span, a, i, leg, pick;
	local string title, hint;
	if (!sw_open) return;
	if (sw_generation != zone_generation || Zone_WantsServer() || !SW_Allowed())
	{
		sw_open = FALSE;
		return;
	}
	c = [scr_x, scr_y, 0] * 0.5;
	r = min(scr_x, scr_y) * 0.27;
	pick = SW_Pick();
	span = SW_TAU / sw_size;
	sui_style_hud(scr);
	drawfill('0 0 0', scr, SUI_THEME_WELL, 0.38, 0);
	SW_Arc(c, 0, r * 1.02, 0, SW_TAU, SUI_THEME_WELL, 1);
	for (i = 0; i < sw_size; i++)
	{
		leg = sw_leg[sw_first + i];
		accent = SW_Color(leg);
		a = (i - 0.5) * span;
		SW_Arc(c, r * 0.52, r, a + 0.012, a + span - 0.012, i == pick ? accent : SUI_THEME_CHIP, 1);
		SW_Arc(c, r, r * 1.022, a + 0.012, a + span - 0.012, accent, 1);
	}
	if (pick >= 0)
	{
		leg = sw_leg[sw_first + pick];
		accent = SW_Color(leg);
		p = c + normalize(sw_aim) * (r * 0.45);
		SW_Arc(p, 0, r * 0.027, 0, SW_TAU, accent, 1);
		title = leg ? sprintf("%s %g", leg < 0 ? "Bonus" : "Stage", fabs(leg)) : "Main";
		hint = "Release to go";
	}
	else
	{
		accent = SUI_THEME_TEXT;
		title = "Go to";
		hint = "Move mouse";
	}
	Font_Set(ui_font_ui);
	SW_Text(c - [0, r * 0.058, 0], title, r * 0.126, accent);
	SW_Text(c + [0, r * 0.094, 0], hint, r * 0.074, SUI_THEME_DIM);
	for (i = 0; i < sw_size; i++)
	{
		leg = sw_leg[sw_first + i];
		ink = i == pick ? SUI_THEME_WELL : SW_Color(leg);
		p = c + SW_Dir(i * span) * (r * 0.76);
		if (!leg) SW_Text(p, "MAIN", r * 0.093, ink);
		else
		{
			SW_Text(p - [0, r * 0.088, 0], leg < 0 ? "BONUS" : "STAGE", r * 0.062, ink);
			Font_Set(ui_font_display);
			SW_Text(p + [0, r * 0.05, 0], ftos(fabs(leg)), r * 0.195, i == pick ? ink : SUI_THEME_TEXT);
			Font_Set(ui_font_ui);
		}
	}
	p = c + [0, r * 1.17, 0];
	hint = sw_pages > 1 ? sprintf("Scroll   %g / %g     |     Esc   Cancel", sw_page + 1, sw_pages) : "Centre or Esc to cancel";
	UK_Fill(p - [r * 0.64, r * 0.081, 0], [r * 1.28, r * 0.162, 0], r * 0.081, SUI_THEME_WELL, 0.94);
	SW_Text(p, hint, r * 0.074, SUI_THEME_TEXT);
	Font_Reset();
};
