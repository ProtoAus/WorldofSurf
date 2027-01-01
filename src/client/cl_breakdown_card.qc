// cl_breakdown_card.qc -- when the analysis is made, the tag after a fail, the screen and its input.

#define UIC_BREAKDOWN 524288
#define BDD_LOOK 1              // the mouse button turns the camera
#define BDD_TIME 2              // ... or moves along the speed picture

float bd_live, bd_gen, bd_fin;
float bd_cleg, bd_cbase, bd_ctrack;     // the run in play: its stage, clock and track (BD_Where)
var float bd_ys = -1;                   // the try that is shown: its slot, ...
float bd_yg, bd_ya, bd_yleg, bd_ytrack, bd_ydone, bd_pbg[2];
float bd_ch[SB_LNMAX + 2], bd_chn;      // the runs it can be compared with
float bd_rtime, bd_nextat;
float bd_cmpx, bd_cmpy, bd_cmpw, bd_cmph;
float bd_tag, bd_still, bd_at, bd_mapgen, bd_hintat, bd_drag;
float bd_hitx[BD_SECS], bd_hitw[BD_SECS], bd_hity, bd_chy, bd_chh, bd_hitn;
vector bd_dragat;

void() BD_Release =
{
	if (!bd_cursor) return;
	bd_cursor = bd_drag = FALSE;
	UI_CursorRelease(UIC_BREAKDOWN);
};

void() BD_RegisterCvars =
{
	registercvar("hud_breakdown",      "1",    CVAR_ARCHIVE);
	registercvar("hud_breakdown_x",    "0.985", CVAR_ARCHIVE);
	registercvar("hud_breakdown_y",    "0.5",  CVAR_ARCHIVE);
	registercvar("hud_breakdown_line", "0",    CVAR_ARCHIVE);
	registercvar("hud_breakdown_run",  "",     CVAR_ARCHIVE);
	registercommand("breakdown");
};

// The try's line stays as long as another comparison may be asked for (Trail_Frame).
float(float s) BD_Holds =
{
	return (bd_ys == s && bd_yg == ln_graphgen[s] && (bd_tag || bd_cursor));
};

// Can slot c be compared with the try: loaded, of this map, and on its stage.
float(float c) BD_Fits =
{
	if (c == bd_ys || !Adv_Usable(c)) return FALSE;
	if (LN_BOARD(c))
	{
		if (!RG_BoardHere(c, serverkey("map"))) return FALSE;
	}
	else
	{
		if (rg_pbst[c == LN_S_GHR] != RGP_ON) return FALSE;
		// A PB loaded after you finished can be that very run.
		if (bd_ydone && ln_graphgen[c] != bd_pbg[c == LN_S_GHR]) return FALSE;
	}
	return (RG_AnchorAt(c, bd_ytrack, bd_yleg) >= 0);
};

// [0] is all good runs together; then the ticked Lines in their order, then your PB.
void() BD_Choices =
{
	local float i, c;
	bd_ch[0] = -1;
	bd_chn = 1;
	for (i = 0; i < SB_LNMAX; i = i + 1)
	{
		if (sb_ln_st[i] != SBL_ON) continue;
		c = LN_BOARDSLOT(i);
		if (!BD_Fits(c)) continue;
		bd_ch[bd_chn] = c;
		bd_chn = bd_chn + 1;
	}
	c = BD_Fits(LN_S_GHOST) ? LN_S_GHOST : LN_S_GHR;
	if (!BD_Fits(c)) return;
	bd_ch[bd_chn] = c;
	bd_chn = bd_chn + 1;
};

string(float c) BD_ChoiceKey =
{
	if (c < 0) return "";
	if (c >= LN_S_GHOST) return "pb";
	return sb_ln_key[LN_BOARDINDEX(c)];
};

// The one you chose, as an index of bd_ch; 0 when it is not here.
float() BD_Chosen =
{
	local float i;
	local string k;
	k = cvar_string("hud_breakdown_run");
	if (k == "") return 0;
	for (i = 1; i < bd_chn; i = i + 1)
		if (!strcmp(BD_ChoiceKey(bd_ch[i]), k)) return i;
	return 0;
};

// only: by this run alone, as chosen; else by every good run of its kind, with this one in the picture.
float(float c, float only) BD_With =
{
	local float a, e, ok;
	a = RG_AnchorAt(c, bd_ytrack, bd_yleg);
	// A whole run judged on one stage of it ends where the next stage starts.
	e = (bd_yleg > 0 && ln_leg[c] <= 0) ? RG_StageAt(c, bd_yleg) : 0;
	if (e <= a) e = 0;
	adv_only = only;
	ok = BD_Build(bd_ys, c, bd_ya, a, e, bd_ydone);
	adv_only = FALSE;
	if (!ok) return FALSE;
	BD_Columns();
	// Cut out of a whole run it has the wait in the next box with it: no time to show.
	bd_rtime = (e > 0) ? 0 : ln_t[LN_B(c) + ln_ib[c]] - a;
	if (cvar("developer")) print(sprintf("analyser: stage %g, %s from %.3f to %.3f\n", bd_yleg, bd_who, a, (e > 0) ? e : a + bd_rtime));
	return TRUE;
};

// With the run you chose, else the first that works: pinned in the leaderboard, ticked, your PB.
float() BD_Compare =
{
	local float i;
	if (bd_ys < 0) return FALSE;
	if (bd_yg != ln_graphgen[bd_ys]) return FALSE;
	BD_Choices();
	i = BD_Chosen();
	if (i)
		if (BD_With(bd_ch[i], TRUE)) return TRUE;
	if (sb_cmp >= 0)
		for (i = 1; i < bd_chn; i = i + 1)
			if (bd_ch[i] == LN_BOARDSLOT(sb_cmp))
				if (BD_With(bd_ch[i], FALSE)) return TRUE;
	for (i = 1; i < bd_chn; i = i + 1)
		if (BD_With(bd_ch[i], FALSE)) return TRUE;
	return FALSE;
};

// The next run to compare with, or the one before; kept for the tries to come.
void(float dir) BD_Switch =
{
	local float i, k, sel;
	if (!bd_on) return;
	BD_Choices();
	if (bd_ys < 0 || bd_yg != ln_graphgen[bd_ys])
	{	// this try's line is gone: for the next one, then
		i = (BD_Chosen() + dir + bd_chn) % bd_chn;
		cvar_set("hud_breakdown_run", BD_ChoiceKey(bd_ch[i]));
		bd_nextat = cltime;
		return;
	}
	i = 0;
	if (bd_one)
		for (k = 1; k < bd_chn; k = k + 1)
			if (bd_ch[k] == bd_ref) i = k;
	sel = bd_sel;
	for (k = 1; k < bd_chn; k = k + 1)
	{
		i = (i + dir + bd_chn) % bd_chn;
		if (!i) break;
		if (!BD_With(bd_ch[i], TRUE)) continue;
		cvar_set("hud_breakdown_run", BD_ChoiceKey(bd_ch[i]));
		bd_sel = min(sel, bd_n - 1);
		return;
	}
	cvar_set("hud_breakdown_run", "");
	if (!BD_Compare()) { BD_Release(); return; }
	bd_sel = min(sel, bd_n - 1);
};

// The try in slot y, on the stage and clock BD_Where kept.
void(float y, float done) BD_Ended =
{
	local float n;
	n = ln_n[y];
	if (n < 8 || bd_cleg < 0) return;
	if (ln_t[LN_B(y) + n - 1] - max(ln_t[LN_B(y)], bd_cbase) < 0.6) return;       // a start you took back
	BD_Release();
	bd_tag = TRUE;
	bd_at = cltime;
	bd_ys = y;
	bd_yg = ln_graphgen[y];
	bd_ya = bd_cbase;
	bd_yleg = bd_cleg;
	bd_ytrack = bd_ctrack;
	bd_ydone = done;
	bd_pbg[0] = ln_graphgen[LN_S_GHOST];
	bd_pbg[1] = ln_graphgen[LN_S_GHR];
	bd_nextat = 0;
	if (BD_Compare()) return;
	BD_Free();
	if (bd_chn > 1) bd_tag = FALSE;     // else the key says what is missing
};

// The stage in play (0: the run as a whole) and its clock there, as RG_Anchor has them.
void() BD_Where =
{
	local float leg, base;
	leg = max(0, rg_runleg);
	base = 0;
	if (cvar("hud_ghost_sync") && rg_legnow > 0)
	{
		if (rg_armed) return;
		leg = rg_legnow;
		base = rg_base;
	}
	bd_cleg = leg;
	bd_cbase = base;
	bd_ctrack = rg_track;
};

// Where the loaded runs pass each stage, one run a frame (RG_StageAt answers only then).
void() BD_Stages =
{
	local float i;
	if ((bd_live ? bd_cleg : (bd_tag ? bd_yleg : 0)) <= 0) return;
	for (i = 0; i < SB_LNMAX; i = i + 1)
		if (sb_ln_st[i] == SBL_ON && ln_leg[LN_BOARDSLOT(i)] <= 0)
			if (!RG_StageDone(LN_BOARDSLOT(i))) { RG_StageScan(LN_BOARDSLOT(i)); return; }
};

// After Trail_Frame, which closes the line, and RG_Frame, which knows the run to compare with.
void() BD_Frame =
{
	local float st, run, v;
	if (bd_mapgen != rg_mapgen)
	{
		bd_mapgen = rg_mapgen;
		BD_Free();
		BD_Release();
		bd_live = bd_tag = bd_histn = bd_hintat = 0;
		bd_ys = -1;
	}
	if (!cvar("hud_breakdown") || Cmp_Off())
	{
		bd_live = bd_tag = FALSE;
		BD_Release();
		return;
	}
	if (rec_sb_open || sc_held || (UI_CursorHeld() & ~UIC_BREAKDOWN)) BD_Release();
	v = vlen([pmove_vel_x, pmove_vel_y, 0]);
	st = getstatf(STAT_FS_TIMERSTATE);
	run = FALSE;
	if (st == TS_RUNNING)
	if (tr_on && !tr_stopped)
	if (!tr_practice)
		run = TRUE;
	if (run)
	{
		if (bd_live && bd_gen != tr_gen)
			if (tr_prevon) BD_Ended(tr_prev, getstatf(STAT_FS_FINREC) != bd_fin);
		if (!bd_live || bd_gen != tr_gen)
		{
			bd_live = TRUE;
			bd_gen = tr_gen;
			bd_cleg = -1;
		}
		bd_fin = getstatf(STAT_FS_FINREC);
		BD_Where();
		// On a stage the clock runs on while you stand there: the tag goes as you surf again.
		if (v > 300 && cltime > bd_at + 2) bd_tag = FALSE;
	}
	else if (bd_live)
	{
		bd_live = FALSE;
		BD_Ended(tr_live, st == TS_FINISHED || getstatf(STAT_FS_FINREC) != bd_fin);
	}
	BD_Stages();
	// Walking off for the next try gives the view back. A slide still going as you
	// opened it does not count: you have to have stood still for a moment first.
	if (!bd_cursor) return;
	if (v > 300 || (bd_still && v > 80)) BD_Release();
	else if (v < 20) bd_still = TRUE;
};

void() BD_Toggle =
{
	if (!cvar("hud_breakdown"))
	{
		print("Turn on Surf Analyser in the HUD editor first.\n");
		return;
	}
	if (bd_cursor) { BD_Release(); return; }
	if (UI_CursorHeld() || rec_sb_open || sc_held || Cmp_Off()) return;
	if (!bd_on && bd_tag) BD_Compare();                         // a Line ticked since
	if (!bd_on)
	{
		bd_hintat = cltime;
		return;
	}
	if (vlen([pmove_vel_x, pmove_vel_y, 0]) > 300) return;      // never the view of somebody surfing
	bd_still = bdc_pause = bd_drag = FALSE;
	bdc_seek = -1;
	bdc_seen = -1;
	bd_sel = (bd_fix >= 0) ? bd_fix : 0;
	bd_cursor = TRUE;
	UI_CursorClaim(UIC_BREAKDOWN);
};

// The key that opens it; H is used as it is where a saved config knows neither.
string() BD_Key =
{
	local string k;
	local float sp;
	k = findkeysforcommandex("breakdown");
	if (k == "") return (getkeybind('h') == "") ? "H" : "";
	sp = strstrofs(k, " ", 0);
	if (sp > 0) k = substring(k, 0, sp);
	return strtoupper(k);
};

// "Surf Analyser  H" at the edge of the screen, from a fail to the next try.
void(vector scr) BD_Tag =
{
	local float u, px, w, h, x, y, a, kw;
	local string k;
	u = ui_cv_scale;
	k = BD_Key();
	a = bound(0, (cltime - bd_at) / 0.2, 1);
	Font_Set(ui_font_ui);
	px = Font_Px(9 * u);
	h = px + 9 * u;
	kw = (k == "") ? 0 : stringwidth(k, TRUE, [Font_Px(8 * u), Font_Px(8 * u)]) + 13 * u;
	w = stringwidth("Surf Analyser", TRUE, [px, px]) + 14 * u + kw;
	x = bound(4, floor(scr_x * cvar("hud_breakdown_x") - w), scr_x - w - 4);
	y = bound(4, floor(scr_y * cvar("hud_breakdown_y") - h * 0.5), scr_y - h - 4);
	_sui_round_draw([x, y, 0], [w, h, 0], 4 * u, SUI_THEME_EDGE_HI, a);
	_sui_round_draw([x + 1, y + 1, 0], [w - 2, h - 2, 0], 4 * u - 1, SUI_THEME_PANEL, 0.92 * a);
	HUD_Text([x + 7 * u, y + 4.5 * u, 0], "Surf Analyser", 9 * u, SUI_THEME_TEXT, a);
	if (k != "") UK_Keycap(x + w - kw, y + 4 * u, k, 8 * u, px + 2 * u, a);
	Font_Reset();
	HUD_Rect("breakdown", [x, y, 0], [w, h, 0], [scr_x * cvar("hud_breakdown_x"), scr_y * cvar("hud_breakdown_y"), 0]);
};

// One line near the top: what the key needs to work, or the reminder while you surf.
void(vector scr) BD_Line =
{
	local float u, sz, w, x, y;
	local string s;
	u = ui_cv_scale;
	s = "";
	if (bd_hintat && cltime < bd_hintat + 12)
		s = bd_tag ? "Surf Analyser needs a good run to compare with: open the leaderboard and tick Line on a few." : "Surf Analyser opens after a try.";
	else if (bd_live && bd_on && cvar("hud_breakdown_line"))
	if (bd_fix >= 0)
	if (bd_try[bd_fix] != "")
		s = sprintf("Work on %s: %s", bd_kind[bd_fix] == BDK_AIR ? sprintf("the air before Ramp %g", bd_ramp[bd_fix]) : (bd_kind[bd_fix] == BDK_RAMP ? BD_Name(bd_fix) : "the start"), bd_try[bd_fix]);
	if (s == "") return;
	Font_Set(ui_font_ui);
	sz = Font_Px(8 * u);
	w = stringwidth(s, TRUE, [sz, sz]) + 12 * u;
	x = floor(scr_x * 0.5 - w * 0.5);
	y = floor(scr_y * 0.13);
	_sui_round_draw([x, y, 0], [w, sz + 7 * u, 0], 4 * u, SUI_THEME_WELL, 0.6);
	HUD_Text([x + 6 * u, y + 3.5 * u, 0], s, 8 * u, SUI_THEME_TEXT, 1);
	Font_Reset();
};

// A section box: its name, and one word on how it went.
void(float i, vector p, vector sz, float u, float hot, float a) BD_Chip =
{
	local vector col;
	local float px, st;
	local string s;
	st = bd_state[i];
	col = BD_Colour(st);
	_sui_round_draw(p, sz, 3 * u, (i == bd_sel) ? SUI_THEME_TEXT : (hot ? SUI_THEME_EDGE_HI : SUI_THEME_EDGE), a);
	_sui_round_draw(p + '1 1 0', sz - '2 2 0', 3 * u - 1, st ? SUI_THEME_CHIP * 0.7 + col * 0.22 : SUI_THEME_WELL, a);
	drawfill([p_x + 2 * u, p_y + sz_y - 3 * u, 0], [sz_x - 4 * u, 2 * u, 0], col, (st ? 1 : 0.35) * a, 0);
	px = Font_Px(7 * u);
	s = BD_Name(i);
	if (stringwidth(s, TRUE, [px, px]) > sz_x - 4) s = (bd_kind[i] == BDK_RAMP) ? sprintf("%g", bd_ramp[i]) : "";
	HUD_TextC([p_x + sz_x * 0.5, p_y + 2.5 * u, 0], s, 7 * u, st ? SUI_THEME_TEXT : SUI_THEME_MUTED, a);
	s = st ? bd_word[i] : "";
	px = Font_Px(6.5 * u);
	if (stringwidth(s, TRUE, [px, px]) > sz_x - 4) s = "";
	HUD_TextC([p_x + sz_x * 0.5, p_y + 11 * u, 0], s, 6.5 * u, col, a);
};

// A name over a figure, or over the place to be. Its box, so the next one can keep clear.
vector(float n, string s, vector col, float u, vector lo, vector hi, vector clear, vector other) BD_Callout =
{
	local float px, w, h, x, y, i;
	local vector q;
	if (!bdc_on[n] || bdc_lab[n] * '0 0 1' <= 0) return clear;
	px = Font_Px(8 * u);
	w = stringwidth(s, TRUE, [px, px]) + 8 * u;
	h = px + 5 * u;
	x = bdc_lab[n] * '1 0 0' - w * 0.5;
	y = bdc_lab[n] * '0 1 0' - h;
	if (x + w < lo_x || x > hi_x || y + h < lo_y || y > hi_y) return clear;
	for (i = 0; i < 3; i = i + 1)
	{	// above the one it would cover, and then clear of the other too
		if (clear != '0 0 0')
			if (fabs(y - clear_y) < h && x < clear_x + clear_z && x + w > clear_x) y = clear_y - h - 2 * u;
		q = clear;
		clear = other;
		other = q;
	}
	_sui_round_draw([x, y, 0], [w, h, 0], 3 * u, SUI_THEME_WELL, 0.85);
	drawfill([x + 3 * u, y + h - 1.5 * u, 0], [w - 6 * u, 1.5 * u, 0], col, 1, 0);
	HUD_Text([x + 4 * u, y + 2 * u, 0], s, 8 * u, SUI_THEME_TEXT, 1);
	return [x, y, w];
};

void(vector p, vector sz, float u) BD_Panel =
{
	_sui_round_draw(p, sz, 5 * u, SUI_THEME_EDGE, 0.9);
	_sui_round_draw(p + '1 1 0', sz - '2 2 0', 5 * u - 1, SUI_THEME_PANEL, 0.86);
};

float(float x, float y, float u, string key, string what) BD_Hint =
{
	local float px;
	px = Font_Px(7 * u);
	x = x + UK_Keycap(x, y, key, 7 * u, px + 3 * u, 1) + 3 * u;
	HUD_Text([x, y, 0], what, 7 * u, SUI_THEME_TEXT, 1);
	return x + stringwidth(what, TRUE, [px, px]) + 11 * u;
};

// "Compare with  < All good runs >" or "< djum  0:52.310 >", right-aligned at x1, and what else is known below it.
void(float x1, float y, float u) BD_Against =
{
	local float h, bw, nw, px, i, hot, can;
	local string s;
	BD_Choices();
	can = (bd_chn > 2);
	h = 12 * u;
	bw = 12 * u;
	nw = 124 * u;
	bd_cmpw = nw + bw * 2;
	bd_cmpx = floor(x1 - bd_cmpw);
	bd_cmpy = y;
	bd_cmph = h;
	hot = can && _cursor_position_y >= y && _cursor_position_y < y + h && _cursor_position_x >= bd_cmpx && _cursor_position_x < x1;
	_sui_round_draw([bd_cmpx, y, 0], [bd_cmpw, h, 0], 3 * u, hot ? SUI_THEME_EDGE_HI : SUI_THEME_EDGE, 1);
	_sui_round_draw([bd_cmpx + 1, y + 1, 0], [bd_cmpw - 2, h - 2, 0], 3 * u - 1, SUI_THEME_WELL, 1);
	for (i = 0; i < 2; i = i + 1)
		HUD_TextC([i ? x1 - bw * 0.5 : bd_cmpx + bw * 0.5, y + 2 * u, 0], i ? ">" : "<", 8 * u, can ? SUI_THEME_TEXT : SUI_THEME_MUTED, 1);
	px = Font_Px(7.5 * u);
	s = (bd_rtime > 0) ? strcat("   ", Time_MsString(bd_rtime * 1000)) : "";
	if (!bd_one && can && bd_runs <= 2) s = strcat(s, "   auto");
	if (!bd_one && bd_runs > 2) s = "All good runs";
	else s = strcat(UK_Fit(bd_who, nw - stringwidth(s, TRUE, [px, px]), 7.5 * u), s);
	HUD_TextC([bd_cmpx + bd_cmpw * 0.5, y + 2.2 * u, 0], s, 7.5 * u, BD_BLUE, 1);
	HUD_TextR([bd_cmpx - 5 * u, y + 2.5 * u, 0], "Compare with", 7 * u, SUI_THEME_DIM, 1);

	s = "";
	if (bd_nextat && cltime < bd_nextat + 6)
	{
		i = BD_Chosen();
		s = sprintf("From your next try on: %s", i ? RG_SlotName(bd_ch[i]) : "all good runs");
	}
	else
	{
		if (!bd_one && bd_runs > 2) s = sprintf("%s and %g more", bd_who, bd_runs - 2);
		else if (!can) s = "Tick Line on more runs to choose between them";
		if (bd_note != "") s = (s == "") ? bd_note : strcat(s, "   |   ", bd_note);
	}
	HUD_TextR([x1, y + h + 1.5 * u, 0], s, 6.5 * u, SUI_THEME_DIM, 1);
};

void(vector scr) BD_Draw =
{
	local float u, w, h, pad, x, y, k, cx, cw, tw, sel, pw, ph, top;
	local vector p, m, c, m2;

	if (!cvar("hud_breakdown")) return;
	if (!BD_CamOn())
	{
		bd_hitn = 0;
		if (rec_sb_open || sc_held || Cmp_Off() || UI_CursorHeld()) return;
		if (bd_tag) BD_Tag(scr);
		BD_Line(scr);
		return;
	}
	u = min(min(ui_cv_scale, scr_y / 330), scr_x / 520);
	pad = 8 * u;
	sui_style_hud(scr);

	// Above: how it ended, the parts in the order you surf them, and your speed under each.
	p = [floor(6 * u), floor(6 * u), 0];
	w = scr_x - p_x * 2;
	h = 89 * u;
	BD_Panel(p, [w, h, 0], u);
	Font_Set(ui_font_display);
	HUD_Text([p_x + pad, p_y + 5 * u, 0], bd_title, 18 * u, bd_done ? SUI_THEME_GOOD : SUI_THEME_TEXT, 1);
	Font_Set(ui_font_ui);
	BD_Against(p_x + w - pad, p_y + 3.5 * u, u);
	cx = p_x + pad;
	cw = w - pad * 2;
	y = p_y + 25 * u;
	m = _cursor_position;
	bd_hitn = bd_n;
	bd_hity = y;
	bd_chy = y + 25 * u;
	bd_chh = 26 * u;
	for (k = 0; k < bd_n; k = k + 1)
	{
		bd_hitx[k] = cx + bd_x[k] * cw;
		bd_hitw[k] = bd_w[k] * cw;
		BD_Chip(k, [floor(bd_hitx[k]), y, 0], [floor(bd_hitw[k] - 2), 23 * u, 0], u,
		        (m_x >= bd_hitx[k] && m_x < bd_hitx[k] + bd_hitw[k] && m_y >= y && m_y < bd_chy), 1);
	}
	BD_Chart([cx, bd_chy, 0], [cw, bd_chh, 0], u, (m_y >= bd_chy && m_y < bd_chy + bd_chh) ? m_x : -1, 1);
	HUD_Text([cx, bd_chy + bd_chh + 2 * u, 0], bd_one ? sprintf("Your speed next to %s. Red: slower. Green: faster.", BD_Them()) : "Your speed next to the good runs. Red: slower than all of them. Green: faster.", 6.5 * u, SUI_THEME_DIM, 1);
	top = p_y + h;

	// Below: what happened in the chosen part and what to try, and its two flat pictures.
	sel = bd_sel;
	pw = 104 * u;
	ph = 78 * u;
	h = ph + pad * 2;
	tw = min(190 * u, scr_x - pw * 2 - 50 * u);
	y = scr_y - h - 20 * u;
	p = [6 * u, y, 0];
	BD_Panel(p, [tw + pad * 2, h, 0], u);
	k = p_y + pad - 1 * u;
	x = p_x + pad;
	if (sel == bd_fix && !bd_done)
	{
		HUD_Text([x, k, 0], "FIX THIS FIRST", 7 * u, SUI_THEME_WARN, 1);
		k = k + 10 * u;
	}
	k = BD_Wrap([x, k, 0], BD_LongName(sel), tw, 10 * u, SUI_THEME_TEXT, 1, TRUE) + 2 * u;
	if (bd_state[sel] == BDS_NONE) BD_Wrap([x, k, 0], sprintf("You did not get this far. Watch how %s does it.", BD_Them()), tw, 8.5 * u, SUI_THEME_DIM, 1, TRUE);
	else
	{
		k = BD_Wrap([x, k, 0], bd_what[sel], tw, 8.5 * u, SUI_THEME_DIM, 1, TRUE) + 3 * u;
		if (bd_try[sel] != "") BD_Wrap([x, k, 0], bd_try[sel], tw, 8.5 * u, SUI_THEME_TEXT, 1, TRUE);
	}
	w = pw * 2 + pad * 2 + 4 * u;
	// clear of the engine's network graph, which is drawn over everything in that corner
	k = y;
	if (cvar("net_graph") && cvar("net_graphpos") == 1) k = y - max(0, 72 - 20 * u) - 4 * u;
	p = [scr_x - w - 6 * u, k, 0];
	BD_Panel(p, [w, h, 0], u);
	BD_Picture(p + [pad, pad, 0], [pw, ph, 0], u, sel, FALSE, 1);
	BD_Picture(p + [pad + pw + 4 * u, pad, 0], [pw, ph, 0], u, sel, TRUE, 1);

	// In the view: who is who, how fast, and where to be.
	m = [0, top + 2 * u, 0];
	c = [scr_x, y - 2 * u, 0];
	p = BD_Callout(0, sprintf("You  %.0f", bdc_spd[0]), SUI_THEME_TEXT, u, m, c, '0 0 0', '0 0 0');
	m2 = BD_Callout(1, sprintf("%s  %.0f", UK_Fit(bd_who, 90 * u, 8 * u), bdc_spd[1]), BD_BLUE, u, m, c, p, '0 0 0');
	BD_Callout(2, "Aim here", SUI_THEME_WARN, u, m, c, p, m2);

	y = scr_y - 14 * u;
	x = BD_Hint(6 * u, y, u, "<", "");
	x = BD_Hint(x - 9 * u, y, u, ">", "part");
	x = BD_Hint(x, y, u, "UP", "");
	x = BD_Hint(x - 9 * u, y, u, "DOWN", "run");
	x = BD_Hint(x, y, u, "DRAG", "look around");
	x = BD_Hint(x, y, u, "WHEEL", "zoom");
	x = BD_Hint(x, y, u, "SPACE", bdc_pause ? "play" : "pause");
	BD_Hint(x, y, u, "ESC", "close");
	Font_Reset();
};

// The part under the mouse, or -1; in the speed picture also the moment in it.
void() BD_PickTime =
{
	local float k;
	for (k = 0; k < bd_hitn; k = k + 1)
		if (_cursor_position_x >= bd_hitx[k] && _cursor_position_x < bd_hitx[k] + bd_hitw[k])
		{
			bd_sel = k;
			bdc_seek = (_cursor_position_x - bd_hitx[k]) / bd_hitw[k];
		}
};

// Only while it is open.
float(float evtype, float scanx, float chary, float devid) BD_InputEvent =
{
	local float k;
	local vector d;
	if (!bd_cursor) return FALSE;
	if (evtype == IE_MOUSEABS)
	{
		sui_input_event(evtype, scanx, chary, devid);
		if (bd_drag == BDD_TIME) BD_PickTime();
		if (bd_drag == BDD_LOOK)
		{
			d = _cursor_position - bd_dragat;
			bd_dragat = _cursor_position;
			bdc_turn = bdc_turn - d_x * 0.3;
			bdc_tilt = bound(-60 - bdc_el, bdc_tilt + d_y * 0.3, 85 - bdc_el);
		}
		return TRUE;
	}
	if (evtype == IE_KEYUP)
	{
		if (scanx == K_MOUSE1) bd_drag = FALSE;
		return (scanx == K_MOUSE1 || scanx == K_MOUSE2);
	}
	if (evtype != IE_KEYDOWN) return FALSE;
	if (scanx == K_ESCAPE) { BD_Release(); return TRUE; }
	if (scanx == K_LEFTARROW) { bd_sel = max(0, bd_sel - 1); return TRUE; }
	if (scanx == K_RIGHTARROW) { bd_sel = min(bd_n - 1, bd_sel + 1); return TRUE; }
	if (scanx == K_UPARROW) { BD_Switch(-1); return TRUE; }
	if (scanx == K_DOWNARROW) { BD_Switch(1); return TRUE; }
	if (scanx == K_MWHEELUP || scanx == K_MWHEELDOWN)
	{
		bdc_zoom = bound(0.4, bdc_zoom * (scanx == K_MWHEELUP ? 0.88 : 1.136), 3);
		return TRUE;
	}
	if (scanx == K_SPACE) { bdc_pause = !bdc_pause; return TRUE; }
	if (scanx == K_MOUSE1)
	{
		if (_cursor_position_y >= bd_cmpy && _cursor_position_y < bd_cmpy + bd_cmph && _cursor_position_x >= bd_cmpx && _cursor_position_x < bd_cmpx + bd_cmpw)
		{
			BD_Switch(_cursor_position_x < bd_cmpx + bd_cmpw * 0.5 ? -1 : 1);
			return TRUE;
		}
		bd_drag = BDD_LOOK;
		bd_dragat = _cursor_position;
		if (_cursor_position_y >= bd_chy && _cursor_position_y < bd_chy + bd_chh) { bd_drag = BDD_TIME; BD_PickTime(); }
		else if (_cursor_position_y >= bd_hity && _cursor_position_y < bd_chy)
		{
			bd_drag = FALSE;
			for (k = 0; k < bd_hitn; k = k + 1)
				if (_cursor_position_x >= bd_hitx[k] && _cursor_position_x < bd_hitx[k] + bd_hitw[k]) bd_sel = k;
		}
		return TRUE;
	}
	return (scanx == K_MOUSE2);
};

// H where a saved config has nothing on it and the command on no key.
float(float scanx) BD_PassiveKey =
{
	if (scanx != 'h' || bd_cursor || !bd_tag) return FALSE;
	if (getkeybind('h') != "" || findkeysforcommandex("breakdown") != "") return FALSE;
	BD_Toggle();
	return TRUE;
};

float(string cmd) BD_ConsoleCommand =
{
	local float y, r;
	if (argv(0) != "breakdown") return FALSE;
	if (argv(1) == "print") { BD_Print(); return TRUE; }
	if (argv(1) == "part")
	{
		if (bd_on) bd_sel = bound(0, stof(argv(2)) - 1, bd_n - 1);
		return TRUE;
	}
	if (argv(1) == "with")
	{
		if (argv(2) == "auto")
		{
			cvar_set("hud_breakdown_run", "");
			if (bd_on) BD_Compare();
		}
		else BD_Switch(argv(2) == "prev" ? -1 : 1);
		if (bd_on) print(sprintf("breakdown: with %s%s, one of %g\n", bd_who, bd_one ? " alone" : (bd_runs > 2 ? sprintf(" and %g more", bd_runs - 2) : " (automatic)"), bd_chn - 1));
		return TRUE;
	}
	if (argv(2) != "")
	{
		// Two ticked Lines: the first judged by the second.
		y = stof(argv(1)) - 1;
		r = stof(argv(2)) - 1;
		if (!(y >= 0 && y < Scores_LineMax() && r >= 0 && r < Scores_LineMax() && y == floor(y) && r == floor(r)) || sb_ln_st[y] != SBL_ON || sb_ln_st[r] != SBL_ON)
		{
			print("breakdown: give the numbers of two loaded Lines (scores lines)\n");
			return TRUE;
		}
		y = LN_BOARDSLOT(y);
		r = LN_BOARDSLOT(r);
		BD_Release();
		bd_ys = y;
		bd_yg = ln_graphgen[y];
		bd_ya = ln_start[y];
		bd_yleg = max(0, ln_leg[y]);
		bd_ytrack = ln_track[y];
		bd_ydone = wt_ad_finish[y];
		bd_nextat = 0;
		if (!BD_With(r, FALSE)) { print("breakdown: these two can not be compared\n"); return TRUE; }
		bd_tag = TRUE;
		bd_at = cltime;
	}
	BD_Toggle();
	return TRUE;
};
