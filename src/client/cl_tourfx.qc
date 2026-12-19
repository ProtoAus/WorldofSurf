// Tournament presentation: animated centre cards, the round results board, the champion
// screen, and the race strip (every competitor on one line, placed by progress along the
// map's best replay, the warmup guide's LN_S_TOUR line). Paint only: no sui_begin here,
// so menus drawn after it keep their hit lists (cl_tournament.qc's Tour_Hud note).

#define TFX_CONF 56
float tfx_cx[TFX_CONF], tfx_cy[TFX_CONF], tfx_cvx[TFX_CONF], tfx_cvy[TFX_CONF], tfx_crot[TFX_CONF];
vector tfx_ccol[TFX_CONF];
float tfx_confat, tfx_confstep;

// ---- primitives ----------------------------------------------------------------------

float(float t) TFx_OutCubic = { t = 1 - bound(0, t, 1); return 1 - t * t * t; };
float(float t) TFx_OutBack =
{
	t = bound(0, t, 1) - 1;
	return 1 + 2.70158 * t * t * t + 1.70158 * t * t;
};

void(vector tl, vector tr, vector br, vector bl, vector col, float atl, float atr, float abr, float abl) TFx_Quad =
{
	R_BeginPolygon("", DRAWFLAG_TWOSIDED, TRUE);
	R_PolygonVertex(tl, '0 0 0', col, atl);
	R_PolygonVertex(tr, '0 0 0', col, atr);
	R_PolygonVertex(br, '0 0 0', col, abr);
	R_PolygonVertex(bl, '0 0 0', col, abl);
	R_EndPolygon();
};

// A dark band across the screen that fades out at both ends: the cards' backdrop.
void(float cx, float y, float w, float h, vector col, float a) TFx_Band =
{
	local float e;
	e = min(w * 0.25, h * 3);
	TFx_Quad([cx - w * 0.5, y], [cx - w * 0.5 + e, y], [cx - w * 0.5 + e, y + h], [cx - w * 0.5, y + h], col, 0, a, a, 0);
	TFx_Quad([cx - w * 0.5 + e, y], [cx + w * 0.5 - e, y], [cx + w * 0.5 - e, y + h], [cx - w * 0.5 + e, y + h], col, a, a, a, a);
	TFx_Quad([cx + w * 0.5 - e, y], [cx + w * 0.5, y], [cx + w * 0.5, y + h], [cx + w * 0.5 - e, y + h], col, a, 0, 0, a);
};

// A light streak sliding across a box once every `period` seconds.
void(vector p, vector s, float period, float t, vector col, float a) TFx_Sheen =
{
	local float u, x, k;
	u = t / period; u = u - floor(u);
	k = s_y * 0.8;
	x = p_x - k * 2 + u * (s_x + k * 4);
	if (x + k < p_x || x - k > p_x + s_x) return;
	TFx_Quad([max(p_x, x - k), p_y], [min(p_x + s_x, x + k), p_y], [min(p_x + s_x, x), p_y + s_y], [max(p_x, x - k * 2), p_y + s_y], col, 0, a, 0, a);
};

// A ring of `r` radius and `th` thickness: the countdown ticks and GO's burst.
void(vector c, float r, float th, vector col, float a) TFx_Ring =
{
	local float i, a0, a1;
	if (a <= 0 || r <= 0) return;
	for (i = 0; i < 32; i += 1)
	{
		a0 = i * (M_PI * 2 / 32); a1 = (i + 1) * (M_PI * 2 / 32);
		TFx_Quad(c + [cos(a0), sin(a0)] * r, c + [cos(a1), sin(a1)] * r,
			c + [cos(a1), sin(a1)] * (r + th), c + [cos(a0), sin(a0)] * (r + th), col, a, a, 0, 0);
	}
};

// Rays turning behind the champion.
void(vector c, float r, float spin, vector col, float a) TFx_Rays =
{
	local float i, ang, hw;
	hw = M_PI / 22;
	for (i = 0; i < 14; i += 1)
	{
		ang = spin + i * (M_PI * 2 / 14);
		R_BeginPolygon("", DRAWFLAG_TWOSIDED, TRUE);
		R_PolygonVertex(c, '0 0 0', col, a);
		R_PolygonVertex(c + [cos(ang - hw), sin(ang - hw)] * r, '0 0 0', col, 0);
		R_PolygonVertex(c + [cos(ang + hw), sin(ang + hw)] * r, '0 0 0', col, 0);
		R_EndPolygon();
	}
};

// Match Font_Px's virtual display rungs (plus GO's 1.2 x 80). FTE converts them to
// physical pixels, capped at 128. Keep each in its own slot so a pop never changes bake.
#define TFX_BAKES 7
float tfx_bake[TFX_BAKES];
float tfx_uifont;
var float tfx_fontgen = -1;
float(float i) TFx_BakePx =
{
	if (i < ui_lad_disp_n) return ui_lad[ui_lad_disp_first + i];
	return 96;
};
void() TFx_Fonts =
{
	local float i;
	if (tfx_fontgen == ui_font_gen) return;
	tfx_fontgen = ui_font_gen;
	for (i = 0; i < TFX_BAKES; i = i + 1)
	{
		tfx_bake[i] = loadfont(sprintf("fstour_d%g", TFx_BakePx(i)), Font_Faces(FONT_FACE_DISP),
		                       sprintf("linear=1 %g", TFx_BakePx(i)), -1, 0, 0);
		if (!tfx_bake[i]) tfx_bake[i] = ui_font_display;
	}
	tfx_uifont = loadfont("fstour_ui", Font_Faces(FONT_FACE_UI), strcat("linear=1 ", FONT_UI_SIZES), -1, 0, 0);
	if (!tfx_uifont) tfx_uifont = ui_font_ui;
};
float(float base) TFx_Font =
{
	local float i;
	TFx_Fonts();
	for (i = 0; i < TFX_BAKES - 1; i = i + 1)
		if (TFx_BakePx(i) >= base) return tfx_bake[i];
	return tfx_bake[TFX_BAKES - 1];
};

// Text centred on `c` at any size, not snapped to a font rung (a pop must scale smoothly). `base`: the size the line
// settles at (0 = px), which picks its one bake.
void(vector c, string s, float px, vector rgb, float a, float base = 0) TFx_Text =
{
	local vector g;
	local float d, was;
	if (s == "" || a <= 0 || px < 1) return;
	was = drawfont;
	if (was == ui_font_display) drawfont = TFx_Font((base > 0) ? base : px);
	else if (was == ui_font_ui) { TFx_Fonts(); drawfont = tfx_uifont; }
	g = [px, px];
	drawfill('0 0 0', '1 1 0', '0 0 0', 0.01, 0); // flush any pending polygon batch under the text
	c_x -= stringwidth(s, TRUE, g) * 0.5;
	c_y -= px * 0.5;
	d = max(2, px * 0.06);
	drawstring(c + [d, d], strdecolorize(s), g, '0 0 0', a * 0.65, 0);
	drawstring(c, s, g, rgb, a, 0);
	drawfont = was;
};

// P2298: a face drawn well past the 64 px game copy (the champion's: 184 px at hud_scale 2) loads Steam's full-size
// picture as an image from the board (surfd ?avatar=<mark>&size=full, linked accounts), the game copy until it has.
#define TFX_FULL 4
string tfx_fullwho[TFX_FULL], tfx_fullpic[TFX_FULL];
float tfx_fulln;
// P2477 (Lex: the winner's "avatar cutout doesn't quite work"): a picture cut to the frame's rounded square. A square
// drawpic left its corners outside the frame's arcs (the ring is 3 px, the arc's radius 0.22 px + 3). One convex fan;
// a 2D polygon looks its image up as drawpic does (pr_csqc.c PR_R_PolygonShader -> R_RegisterPic).
void(vector p, float px, string pic, float r, float a) TFx_RoundPic =
{
	local float i, k, ang;
	local vector c, v;
	r = bound(0, r, px * 0.5);
	R_BeginPolygon(pic, DRAWFLAG_TWOSIDED, TRUE);
	for (i = 0; i < 4; i += 1)
	{
		c = p + [(i == 0 || i == 3) ? px - r : r, (i < 2) ? px - r : r];
		for (k = 0; k <= 6; k += 1)
		{
			ang = (i * 90 + k * 15) * (M_PI / 180);
			v = c + [cos(ang), sin(ang)] * r;
			R_PolygonVertex(v, [(v_x - p_x) / px, (v_y - p_y) / px], '1 1 1', a);
		}
	}
	R_EndPolygon();
};

float(vector p, float px, string who, float a) TFx_FullPic =
{
	local float i, c;
	local string base;
	local vector sz;
	if (strlen(who) != FS_WHO_IDLEN || cvar("rec_terms") < FS_TERMS_ONLINE) return FALSE;
	base = cvar_string("lobby_dir");
	if (base == "") return FALSE;
	for (i = 0; i < FS_WHO_IDLEN; i += 1)
	{
		c = str2chr(who, i);
		if (!((c >= 48 && c <= 57) || (c >= 97 && c <= 102))) return FALSE;
	}
	for (i = 0; i < TFX_FULL; i += 1)
		if (tfx_fullwho[i] != "" && !strcmp(tfx_fullwho[i], who)) break;
	if (i == TFX_FULL)
	{
		i = tfx_fulln; tfx_fulln = (tfx_fulln + 1) % TFX_FULL;
		if (tfx_fullwho[i] != "") { strunzone(tfx_fullwho[i]); strunzone(tfx_fullpic[i]); }
		tfx_fullwho[i] = strzone(who);
		tfx_fullpic[i] = strzone(sprintf("%s/api/board?avatar=%s&size=full", base, who));
		precache_pic(tfx_fullpic[i]);
	}
	sz = drawgetimagesize(tfx_fullpic[i]);
	if (sz_x <= 0) return FALSE;
	TFx_RoundPic(p, px, tfx_fullpic[i], px * 0.22, a);
	return TRUE;
};

// A competitor's picture in a coloured frame; `ring` widens it for the viewer. Fades with `a`
// (Profile_Face draws at full alpha): the picture, else the name's first letter on a disc.
void(vector c, float px, string who, string name, vector col, float ring, float a) TFx_Face =
{
	local vector p;
	local string l;
	p = c - [px, px] * 0.5;
	_sui_round_draw(p - [ring, ring], [px, px] + [ring, ring] * 2, px * 0.22 + ring, col, a);
	if (who != "" && px > 80 && TFx_FullPic(p, px, who, a)) return;
	l = (who != "") ? SteamPic_Of(who) : "";
	if (l != "") { TFx_RoundPic(p, px, l, px * 0.22, a); return; }
	_sui_round_draw(p, [px, px], px * 0.22, SUI_THEME_CHIP, a);       // the letter's tile is the frame's shape too
	l = strtoupper(substring(strdecolorize(name), 0, 1));
	if (l == "") l = "?";
	drawstring(p + [(px - stringwidth(l, TRUE, [px * 0.5, px * 0.5])) * 0.5, px * 0.25], l, [px * 0.5, px * 0.5], SUI_THEME_DIM, a, 0);
};

// Players_Plate's pill (cl_players.qc), fading with `a`.
void(vector p, vector size, float mine, float a) TFx_Plate =
{
	local float r;
	r = size_y * 0.5;
	if (mine)
	{
		_sui_round_draw(p, size, r, SUI_THEME_ACCENT, 0.8 * a);
		_sui_round_draw(p + '1 1 0', size - '2 2 0', r - 1, SUI_THEME_SELECTED, a);
	}
	else _sui_round_draw(p, size, r, SUI_THEME_WELL, 0.85 * a);
};

// The cards' centre line: a third of the way down, or below the run timer when it sits in the middle
// (the race strip pushes the timer down; ui_tm_hudpos/size are its box this frame).
float(vector scr, float clear, float base = 0.34) TFx_CardY =
{
	local float y;
	y = scr_y * base;
	if (ui_tm_hudsize_x > 0 && ui_tm_hudpos_x < scr_x * 0.5 + 60 && ui_tm_hudpos_x + ui_tm_hudsize_x > scr_x * 0.5 - 60)
		y = max(y, ui_tm_hudpos_y + ui_tm_hudsize_y + clear);
	return min(y, scr_y * 0.6);
};

// ---- the roster, as the cards read it -------------------------------------------------

float tfx_n;
float tfx_row[8];
float tfx_rate;

// This round's competitors (players, and the eliminated with the lowest place = out this round),
// fastest first, DNF after: tfx_row[0..tfx_n). Returns the out-this-round place (0 = nobody).
float() TFx_Roster =
{
	local float i, j, k, outplace, a, b;
	outplace = 0;
	for (i = 0; i < tour_np; i += 1)
	{
		tokenize(bufstr_get(tour_players, i));
		if (argv(3) == "eliminated" && stof(argv(8)) > 0 && (!outplace || stof(argv(8)) < outplace)) outplace = stof(argv(8));
	}
	tfx_n = 0; tfx_rate = 0;
	for (i = 0; i < tour_np && tfx_n < 8; i += 1)
	{
		tokenize(bufstr_get(tour_players, i));
		if (argv(3) == "player" || (argv(3) == "eliminated" && stof(argv(8)) == outplace && outplace > 0))
		{
			tfx_row[tfx_n] = i; tfx_n += 1;
			if (stof(argv(7)) > 0) tfx_rate = stof(argv(7));
		}
	}
	for (j = 1; j < tfx_n; j += 1)
		for (k = j; k > 0; k -= 1)
		{
			tokenize(bufstr_get(tour_players, tfx_row[k]));
			a = (stof(argv(6)) > 0 && stof(argv(7)) > 0) ? stof(argv(6)) / stof(argv(7)) : 9999999;
			if (argv(3) == "player" && stof(argv(8)) == 1) a = -1;
			tokenize(bufstr_get(tour_players, tfx_row[k - 1]));
			b = (stof(argv(6)) > 0 && stof(argv(7)) > 0) ? stof(argv(6)) / stof(argv(7)) : 9999999;
			if (argv(3) == "player" && stof(argv(8)) == 1) b = -1;
			if (a >= b) break;
			i = tfx_row[k]; tfx_row[k] = tfx_row[k - 1]; tfx_row[k - 1] = i;
		}
	return outplace;
};

vector(string who, float fallback) TFx_Colour =
{
	local float slot;
	slot = Tour_PlayerSlot(who);
	if (slot >= 0) return Players_RGB(slot);
	return Tour_SeatColour(fallback);
};

vector(float place) TFx_Medal =
{
	if (place == 1) return '1 0.8 0.22';
	if (place == 2) return '0.82 0.86 0.92';
	if (place == 3) return '0.86 0.55 0.3';
	return '0.4 0.43 0.5';
};

// ---- the results board ----------------------------------------------------------------

void(vector scr, float t, float a) TFx_Results =
{
	local float i, n, outplace, sc, w, rh, x, y, top, face, lh, slide, row, rt, best, ticks, rate, out, k, stamp, px;
	local string who, name, tm, gap;
	local vector col, p, s, c;
	outplace = TFx_Roster();
	n = tfx_n;
	if (!n) return;
	sc = bound(1, ui_cv_scale, 2);
	w = min(scr_x - 40, 420 * sc);
	TFx_Fonts();
	Font_Set(ui_font_ui); lh = Font_Px(9 * sc);
	rh = Players_PlateStep(lh) + 6 * sc;
	face = rh - 8 * sc;
	x = (scr_x - w) * 0.5;
	top = TFx_CardY(scr, 8 * sc, 0.2);
	// Header: drops in, then a sheen keeps passing over it.
	slide = TFx_OutCubic(t / 0.3);
	TFx_Band(scr_x * 0.5, top - 8 * sc, w + 160 * sc, rh * (n + 1.6) + 16 * sc, '0.03 0.04 0.07', 0.62 * a);
	Font_Set(ui_font_display);
	TFx_Text([scr_x * 0.5, top + rh * 0.5 - (1 - slide) * 30 * sc], (tour_phase == "finished") ? "FINAL STANDINGS" : sprintf("ROUND %g RESULTS", max(1, tour_round)),
		Font_Px(18 * sc), '1 1 1', a * slide);
	TFx_Sheen([x, top], [w, rh], 2.2, t, '1 1 1', 0.18 * a);
	Font_Set(ui_font_ui);
	TFx_Text([scr_x * 0.5, top + rh * 1.15], (tour_map != "" && tour_map != "-") ? tour_map : "", lh, '0.75 0.8 0.88', a * slide);
	y = top + rh * 1.6;
	best = 0;
	for (row = 0; row < n; row += 1)
	{
		tokenize(bufstr_get(tour_players, tfx_row[row]));
		if (!best && stof(argv(6)) > 0 && stof(argv(7)) > 0) best = stof(argv(6)) / stof(argv(7));
	}
	stamp = 0;
	for (row = 0; row < n; row += 1)
	{
		i = tfx_row[row];
		tokenize(bufstr_get(tour_players, i));
		who = argv(1); name = UI_NameShow(strdecolorize(Tour_Text(argv(2), 256)), 0);
		ticks = stof(argv(6)); rate = stof(argv(7));
		out = (argv(3) == "eliminated");
		rt = t - 0.25 - row * 0.09;
		slide = TFx_OutBack(rt / 0.38);
		if (rt <= 0) { y += rh; continue; }
		p = [x + (1 - slide) * (w * 0.6), y];
		s = [w, rh - 4 * sc];
		col = TFx_Colour(who, row);
		TFx_Plate(p, s, !strcmp(who, tour_me), a);
		if (!out && row == 0 && ticks > 0)
		{
			_sui_round_draw(p, s, s_y * 0.5, '1 0.8 0.22', 0.14 * a);
			TFx_Sheen(p, s, 1.8, t + 0.4, '1 0.9 0.5', 0.22 * a);
		}
		// Place badge, picture, name, time, gap.
		c = p + [s_y * 0.5 + 4 * sc, s_y * 0.5];
		_sui_round_draw(c - [s_y, s_y] * 0.36, [s_y, s_y] * 0.72, s_y * 0.36, out ? '0.5 0.18 0.16' : TFx_Medal(row + 1), a);
		Font_Set(ui_font_display);
		TFx_Text(c + [0, 1], ftos(row + 1), Font_Px(s_y * 0.42), out ? '1 0.85 0.85' : '0.08 0.08 0.1', a);
		Font_Set(tfx_uifont);
		TFx_Face(p + [s_y * 1.3 + face * 0.5, s_y * 0.5], face - 4, who, name, col, 1, a);
		px = lh;
		tm = "DNF"; gap = ""; k = 1;
		if (ticks > 0 && rate > 0)
		{
			k = TFx_OutCubic((rt - 0.15) / 0.55);
			tm = Time_TickString(floor(ticks * k), 1 / rate);
			if (best > 0 && row > 0 && ticks / rate > best) gap = sprintf("+%.3f", ticks / rate - best);
		}
		HUD_TextDraw(p + [s_y * 1.3 + face + 8 * sc, (s_y - px) * 0.5], Chat_Fit(name, w * 0.42, px), px, out ? '0.7 0.72 0.76' : col, a);
		if (gap != "") HUD_TextDraw(p + [w - stringwidth(gap, TRUE, [px, px]) - 14 * sc, (s_y - px) * 0.5], gap, px, '0.68 0.7 0.76', a * k);
		HUD_TextDraw(p + [w * 0.62, (s_y - px) * 0.5], tm, px, (ticks > 0) ? '1 1 1' : '0.62 0.64 0.7', a);
		// The OUT stamp slams on after every row is in.
		if (out)
		{
			rt = t - 0.25 - n * 0.09 - 0.45 - stamp * 0.18; stamp += 1;
			if (rt > 0)
			{
				k = TFx_OutCubic(rt / 0.16);
				if (rt < 0.25) _sui_round_draw(p, s, s_y * 0.5, '1 0.25 0.2', (0.45 - rt * 1.8) * a);
				Font_Set(ui_font_display);
				TFx_Text(p + [w * 0.86, s_y * 0.5], "OUT", Font_Px(s_y * 0.62) * (2.2 - 1.2 * k), '1 0.32 0.28', a * k, Font_Px(s_y * 0.62));
				Font_Set(ui_font_ui);
			}
		}
		y += rh;
	}
};

// ---- the champion ---------------------------------------------------------------------

void(vector scr) TFx_ConfettiStart =
{
	local float i;
	tfx_confat = cltime; tfx_confstep = cltime;
	for (i = 0; i < TFX_CONF; i += 1)
	{
		tfx_cx[i] = random() * scr_x; tfx_cy[i] = -random() * scr_y * 0.5;
		tfx_cvx[i] = (random() - 0.5) * 60; tfx_cvy[i] = 60 + random() * 120;
		tfx_crot[i] = random() * M_PI * 2;
		tfx_ccol[i] = '1 0.82 0.22';
	}
};

void(vector scr, float a) TFx_Confetti =
{
	local float i, dt, r, sc;
	local vector c, u, v;
	dt = bound(0, cltime - tfx_confstep, 0.1); tfx_confstep = cltime;
	sc = bound(1, ui_cv_scale, 2);
	for (i = 0; i < TFX_CONF; i += 1)
	{
		tfx_cvy[i] = min(tfx_cvy[i] + 40 * dt, 260);
		tfx_cx[i] += (tfx_cvx[i] + sin(cltime * 2 + i) * 30) * dt * sc;
		tfx_cy[i] += tfx_cvy[i] * dt * sc;
		tfx_crot[i] += dt * (2 + (i & 3));
		if (tfx_cy[i] > scr_y + 10) continue;
		c = [tfx_cx[i], tfx_cy[i]];
		r = 4 * sc;
		u = [cos(tfx_crot[i]), sin(tfx_crot[i])] * r;
		v = [-sin(tfx_crot[i]), cos(tfx_crot[i])] * r * 0.45 * fabs(cos(cltime * 3 + i));
		TFx_Quad(c - u - v, c + u - v, c + u + v, c - u + v, tfx_ccol[i], a, a, a, a);
	}
};

void(vector scr, float t, float a) TFx_Champion =
{
	local float i, n, sc, px, cx, cy, k, w, row, place, face;
	local string who, name;
	local vector col, c;
	local float wins[8];
	sc = bound(1, ui_cv_scale, 2);
	n = 0;
	for (i = 0; i < tour_np && n < 8; i += 1)
	{
		tokenize(bufstr_get(tour_players, i));
		if (argv(3) == "player" && stof(argv(8)) == 1) { wins[n] = i; n += 1; }
	}
	if (tfx_confat < tour_evtat)
	{
		TFx_ConfettiStart(scr);
		// Each winner's colour, and gold.
		for (i = 0; i < TFX_CONF; i += 1)
			if (n && (i % 3))
			{
				tokenize(bufstr_get(tour_players, wins[i % n]));
				tfx_ccol[i] = TFx_Colour(argv(1), i % n);
			}
	}
	px = 92 * sc;
	cx = scr_x * 0.5; cy = max(scr_y * 0.32, TFx_CardY(scr, px * 1.3) - scr_y * 0.02);
	k = TFx_OutBack(t / 0.5);
	TFx_Band(cx, cy - px * 1.25, min(scr_x, 900 * sc), px * 2.9, '0.03 0.03 0.06', 0.55 * a);
	TFx_Rays([cx, cy], px * 2.4 * k, t * 0.35, '1 0.82 0.25', 0.32 * a);
	TFx_Ring([cx, cy], px * (0.6 + t * 0.9), 6 * sc, '1 0.85 0.35', a * max(0, 0.6 - t * 0.4));
	Font_Set(ui_font_display);
	TFx_Text([cx, cy - px * 0.95], (n > 1) ? "CHAMPIONS" : "CHAMPION", Font_Px(30 * sc) * (0.6 + 0.4 * k), '1 0.84 0.3', a * min(1, t * 3), Font_Px(30 * sc));
	w = (n > 1) ? px * 1.25 : 0;
	face = px * (n > 1 ? 0.8 : 1);
	for (row = 0; row < max(1, n); row += 1)
	{
		if (!n) break;
		tokenize(bufstr_get(tour_players, wins[row]));
		who = argv(1); name = UI_NameShow(strdecolorize(Tour_Text(argv(2), 256)), 0);
		col = TFx_Colour(who, row);
		c = [cx + (row - (n - 1) * 0.5) * w, cy];
		Font_Set(TFx_Font(face * 0.5));
		TFx_Face(c, face * k, who, name, col, 3 * sc, a);
		Font_Set(ui_font_display);
		TFx_Text(c + [0, px * 0.72], name, Font_Px(18 * sc), col, a * min(1, max(0, t - 0.3) * 3));
	}
	// The podium's other two steps, small, under the winner.
	Font_Set(ui_font_ui);
	for (place = 2; place <= 3; place += 1)
		for (i = 0; i < tour_np; i += 1)
		{
			tokenize(bufstr_get(tour_players, i));
			if (argv(3) != "eliminated" || stof(argv(8)) != place) continue;
			name = UI_NameShow(strdecolorize(Tour_Text(argv(2), 256)), 0);
			TFx_Text([cx, cy + px * 1.12 + (place - 2) * Font_Px(9 * sc) * 1.5],
				strcat((place == 2) ? "2nd" : "3rd", "  ", name), Font_Px(9 * sc), TFx_Medal(place), a * min(1, max(0, t - 0.8 - place * 0.2) * 3));
			break;
		}
	TFx_Confetti(scr, a);
};

// ---- P2327: the champion camera -------------------------------------------------------
/*Lex, 14 Dec: "make you view the winner almost head on, when you have a winner, and rotate the camera slowly around
  them, like you're watching them in thirdperson. Allow your mouse to adjust the view too." While the champion card
  plays, a viewer's camera swings round to face the winner from the front, orbits them slowly (hud_tour_champcam_spin
  degrees a second) and the mouse turns it about them. A winner watching themselves keeps their own view (their own body
  is not drawn in first person); hud_tour_champcam 0 turns it off. Cosmetic: the view only, never input or movement.*/
float tour_cam_on, tour_cam_yaw, tour_cam_pitch, tour_cam_slot, tour_cam_dist, tour_cam_asked, tour_cam_still;
vector tour_cam_eye, tour_cam_aim;
float() Tour_ChampSlot =
{
	local float i;
	for (i = 0; i < tour_np; i += 1)
	{
		tokenize(bufstr_get(tour_players, i));
		if (argv(3) == "player" && stof(argv(8)) == 1) return Tour_PlayerSlot(argv(1));
	}
	return -1;
};
float() Tour_ChampIsMe =
{
	local float i;
	for (i = 0; i < tour_np; i += 1)
	{
		tokenize(bufstr_get(tour_players, i));
		if (argv(3) == "player" && stof(argv(8)) == 1 && Tour_PlayerSlot(argv(1)) == player_localnum) return TRUE;
	}
	return FALSE;
};
float(float dx, float dy) Tour_ChampMouse =
{
	local float sens;
	if (!tour_cam_on) return FALSE;
	sens = cvar("sensitivity");
	tour_cam_still = TRUE;              // P2477: your mouse stops the orbit's spin
	tour_cam_yaw -= dx * cvar("m_yaw") * sens;
	tour_cam_pitch = bound(-30, tour_cam_pitch + dy * cvar("m_pitch") * sens, 60);
	return TRUE;     // turns the camera, not you
};
void() Tour_ChampCam =
{
	local float slot, dt;
	local entity b;
	local vector aim, eye, ang;
	if (tour_evtkind != TEV_CHAMP || cltime - tour_evtat >= tour_evtfor || cltime < tour_evtat || !cvar("hud_tour_champcam"))
	{
		tour_cam_on = FALSE;
		return;
	}
	slot = Tour_ChampSlot();
	if (slot < 0 || slot == player_localnum) { tour_cam_on = FALSE; return; }
	// P2477 (Lex, 19 Dec: "spectate the winner in third person while rotating the camera. Allow space bar to change
	// modes and disable the spinning"): a viewer with a body watches the winner through the game's spectate, third
	// person (mouse orbits, SPACE first/third/free, ESC leaves). The orbit below is a QW spectator's, and no longer spins.
	if (getplayerkeyvalue(player_localnum, "*spectator") != "1")
	{
		tour_cam_on = FALSE;
		if (tour_cam_asked != tour_evtat)
		{
			tour_cam_asked = tour_evtat;
			// Not a co-champion (they keep their own view) nor anyone mid-run (the request would hold the run).
			if (Tour_ChampIsMe() || Timer_Stat(STAT_FS_TIMERSTATE) == TS_RUNNING) return;
			Spec_SetMode(SPM_THIRD);                // clears spc_spin, so the orbit is set after it
			if (getstatf(STAT_FS_SPEC) != slot + 1) Spec_Request(slot);
			spc_spin = max(0, cvar("hud_tour_champcam_spin"));    // P2467's orbit: SPACE stops it, the mouse still steers
		}
		return;
	}
	b = Body_Find(slot);
	if (!b) { tour_cam_on = FALSE; return; }
	aim = b.pb_rorg + (FS_MovementProfileGoldSrc(serverkey("*movementprofile")) ? '0 0 10' : '0 0 46');
	if (!tour_cam_on || tour_cam_slot != slot)
	{
		tour_cam_on = TRUE;
		tour_cam_slot = slot;
		tour_cam_yaw = b.pb_rang_y + 180 + 20;      // almost head on, a little to one side
		tour_cam_pitch = 12;
		tour_cam_aim = aim;
		tour_cam_dist = 0;
		tour_cam_still = FALSE;
	}
	dt = bound(0, clframetime, 0.1);
	if (!tour_cam_still) tour_cam_yaw += bound(-90, cvar("hud_tour_champcam_spin"), 90) * dt;
	tour_cam_aim += (aim - tour_cam_aim) * (1 - pow(0.0005, dt));     // follows a winner still moving, smoothly
	makevectors([-tour_cam_pitch, tour_cam_yaw, 0]);
	tracebox(tour_cam_aim, '-6 -6 -6', '6 6 6', tour_cam_aim - v_forward * 130, MOVE_NOMONSTERS, world);
	eye = trace_endpos;
	tour_cam_dist = vlen(eye - tour_cam_aim);
	ang = vectoangles(tour_cam_aim - eye);
	ang_x = -ang_x;
	tour_cam_eye = eye;
	if (checkbuiltin(surf_camera_view))     // as the crash camera: the engine's external view (no viewmodel), PVS from here
		if (!surf_camera_view(tour_cam_aim)) { tour_cam_on = FALSE; return; }
	setproperty(VF_ORIGIN, eye);
	setproperty(VF_ANGLES, ang);
	setproperty(VF_DRAWCROSSHAIR, FALSE);
};

// ---- the centre: countdown, then the phase's card -------------------------------------

// Returns TRUE when it drew (the old plate draw is skipped).
float(vector scr, string phase, float remaining) TFx_Centre =
{
	local float t, a, sc, s, u, k, big, shake, n, i, r;
	local vector c, col;
	local string sub, line;
	sc = bound(1, ui_cv_scale, 2);
	Font_Set(ui_font_display);
	c = [scr_x * 0.5, TFx_CardY(scr, Font_Px(56 * sc) * 0.9)];
	if (phase == "countdown" && remaining > 0)
	{
		s = ceil(remaining); u = s - remaining; // seconds into this digit
		col = (s >= 3) ? '1 0.45 0.3' : ((s == 2) ? '1 0.72 0.2' : '1 0.95 0.35');
		k = TFx_OutCubic(u / 0.28);
		Font_Set(ui_font_display);
		big = Font_Px(56 * sc);
		TFx_Ring(c, big * (0.55 + u * 0.9), 5 * sc, col, 0.55 * (1 - u));
		TFx_Text(c, ftos(s), big * (1.7 - 0.7 * k), col, 1 - max(0, u - 0.75) * 2, big);
		return TRUE;
	}
	if (tour_evt == "" || cltime - tour_evtat >= tour_evtfor) return FALSE;
	t = cltime - tour_evtat;
	a = bound(0, (tour_evtfor - t) / 0.35, 1) * min(1, t * 8);
	if (tour_evtkind == TEV_RESULTS) { TFx_Results(scr, t, a); return TRUE; }
	if (tour_evtkind == TEV_CHAMP) { TFx_Champion(scr, t, a); return TRUE; }
	if (tour_evtkind != TEV_GO && tour_evtkind != TEV_TIME && tour_evtkind != TEV_ABORT && tour_evtkind != TEV_ROUND &&
	    tour_evtkind != TEV_OVERTIME && tour_evtkind != TEV_LASTRUN) return FALSE;
	Font_Set(ui_font_display);
	big = Font_Px(44 * sc);
	shake = 0;
	if (tour_evtkind == TEV_TIME || tour_evtkind == TEV_ABORT) shake = max(0, 0.45 - t) * 14 * sc;
	c += [sin(t * 61) * shake, cos(t * 47) * shake];
	sub = tour_evtsub; line = tour_evt; col = tour_evtcolour;
	if (tour_evtkind == TEV_GO)
	{
		k = TFx_OutBack(t / 0.25);
		TFx_Ring(c, big * (0.4 + t * 2.4), 8 * sc, '0.45 1 0.55', a * max(0, 0.8 - t * 0.6));
		TFx_Ring(c, big * (0.2 + t * 1.6), 4 * sc, '1 1 1', a * max(0, 0.5 - t * 0.5));
		TFx_Text(c, line, big * (0.5 + 0.7 * k + t * 0.15), col, a, big * 1.2);
		return TRUE;
	}
	k = (tour_evtkind == TEV_ROUND || tour_evtkind == TEV_OVERTIME || tour_evtkind == TEV_LASTRUN) ? TFx_OutCubic(t / 0.35) : TFx_OutCubic(t / 0.18);
	n = (sub != "") ? 1 : 0;
	TFx_Band(c_x, c_y - big * 0.85, min(scr_x, (tour_evtkind == TEV_ROUND ? 760 : 640) * sc), big * (1.7 + n * 0.75), '0.03 0.04 0.07', 0.6 * a);
	if (tour_evtkind == TEV_ROUND)
	{
		// Slides in from the left with the map's name under it.
		TFx_Text(c - [(1 - k) * scr_x * 0.3, 0], line, big, col, a * k, big);
		TFx_Sheen([c_x - 300 * sc, c_y - big * 0.6], [600 * sc, big * 1.2], 1.6, t, '1 1 1', 0.12 * a);
	}
	else if (tour_evtkind == TEV_OVERTIME || tour_evtkind == TEV_LASTRUN)
	{
		r = 0.5 + 0.5 * sin(t * 9);
		TFx_Text(c, line, big * (0.8 + 0.2 * k), col * (0.8 + 0.2 * r) + '0.2 0.2 0.2' * (1 - r), a, big);
	}
	else TFx_Text(c, line, big * (2.1 - 1.1 * k), col, a * min(1, t * 6 + 0.2), big);
	if (sub != "")
	{
		Font_Set(ui_font_ui);
		i = Font_Px(12 * sc);
		TFx_Text(c + [0, big * 0.85], sub, i, '1 1 1', a * min(1, max(0, t - 0.15) * 4));
	}
	return TRUE;
};

// ---- the race strip -------------------------------------------------------------------

#define TR_MAX 384
vector *trc_p;
float *trc_c;            // arc length at each node; a node after a teleport repeats its predecessor's
float *trc_b;            // 1: no segment from the previous node (a teleport in the replay)
float trc_n, trc_len, trc_srcn, trc_built, trc_dur;
string trc_map;
float trc_prog[PL_MAXSLOT], trc_show[PL_MAXSLOT], trc_seen[PL_MAXSLOT], trc_uid[PL_MAXSLOT];
float trc_frame, trc_gen, trc_runsec, trc_runsecat; // trc_: cl_trail.qc owns tr_frame (QC has no file scope)

// The guide line, decimated to at most TR_MAX nodes with its teleports kept.
float() TRace_Path =
{
	local float s, n, step, i, j, k, brk;
	local vector q;
	s = LN_S_TOUR;
	if (!ln_n || !ln_pos || guide_st != SBL_ON) return FALSE;
	n = ln_n[s];
	if (n < 2) return FALSE;
	if (trc_built && trc_srcn == n && trc_gen == ln_graphgen[s] && !strcmp(trc_map, mapname)) return trc_n >= 2 && trc_len > 64;
	if (!trc_p)
	{
		trc_p = (vector*)memalloc(sizeof(vector) * TR_MAX);
		trc_c = (float*)memalloc(sizeof(float) * TR_MAX);
		trc_b = (float*)memalloc(sizeof(float) * TR_MAX);
	}
	step = max(1, ceil(n / (TR_MAX - 1)));
	trc_n = 0; trc_len = 0; brk = 0;
	for (i = 0; i < n && trc_n < TR_MAX; i += 1)
	{
		if (ln_brk[ln_base[s] + i]) brk = 1;
		if (i % step && i != n - 1) continue;
		q = ln_pos[ln_base[s] + i];
		j = trc_n;
		trc_p[j] = q; trc_b[j] = (j == 0) ? 1 : brk;
		trc_c[j] = (j == 0) ? 0 : trc_c[j - 1] + (brk ? 0 : vlen(q - trc_p[j - 1]));
		trc_n += 1; brk = 0;
	}
	trc_len = (trc_n > 0) ? trc_c[trc_n - 1] : 0;
	trc_dur = (ln_t) ? ln_t[ln_base[s] + n - 1] - ln_t[ln_base[s]] : 0;
	trc_built = TRUE; trc_srcn = n; trc_gen = ln_graphgen[s];
	if (trc_map != "") strunzone(trc_map);
	trc_map = strzone(mapname);
	for (k = 0; k < PL_MAXSLOT; k += 1) trc_prog[k] = trc_show[k] = trc_seen[k] = 0;
	return trc_n >= 2 && trc_len > 64;
};

// Seconds a full run takes: your best this round, else the map's best replay; 0 unknown.
float() TRace_RunSeconds =
{
	local float i;
	if (trc_runsecat == cltime) return trc_runsec;
	trc_runsecat = cltime; trc_runsec = 0;
	for (i = 0; i < tour_np; i += 1)
	{
		tokenize(bufstr_get(tour_players, i));
		if (argv(3) == "player" && !strcmp(argv(1), tour_me) && stof(argv(6)) > 0 && stof(argv(7)) > 0)
		{
			trc_runsec = stof(argv(6)) / stof(argv(7));
			return trc_runsec;
		}
	}
	if (TRace_Path() && trc_dur > 5 && trc_dur < 3600) trc_runsec = trc_dur;
	return trc_runsec;
};

// Fraction of the path at the point nearest `o`, preferring not to run backwards from `last`.
float(vector o, float last) TRace_Project =
{
	local float j, bestd, bestf, d, t, len, f;
	local vector a, b, q;
	bestd = 999999999; bestf = last;
	for (j = 1; j < trc_n; j += 1)
	{
		if (trc_b[j]) continue;
		a = trc_p[j - 1]; b = trc_p[j];
		len = vlen(b - a);
		t = (len > 0.01) ? bound(0, (o - a) * (b - a) / (len * len), 1) : 0;
		q = a + (b - a) * t;
		d = vlen(o - q);
		f = (trc_c[j - 1] + t * len) / trc_len;
		if (f < last - 0.02) d += (last - f) * trc_len * 0.35; // a wrong branch behind costs distance
		if (d < bestd) { bestd = d; bestf = f; }
	}
	return bound(0, bestf, 1);
};

float() TRace_Wanted =
{
	local string phase;
	if ((tour_id == "" && tour_timeid == "") || tour_open || rec_sb_open || UI_CursorHeld() || !cvar("hud_tourrace")) return FALSE;
	phase = Tour_PlayPhase();
	return phase == "live" || phase == "countdown" || phase == "finalizing" ||
		(phase == "loading" && serverkey("tournament_warmup") == "1");
};

void(vector scr) TRace_Draw =
{
	local float i, j, k, n, sc, w, x0, y0, bh, face, slot, f, have, ly, px, place, mine, dt, old, u, h, e, overlap;
	local float slots[8], slotof[8], xs[8];
	local string who, name, tm, phase;
	local entity b;
	local vector col, o;
	if (!TRace_Wanted() || scr_x < 640) return;
	have = TRace_Path();
	phase = Tour_PlayPhase();
	sc = bound(1, ui_cv_scale, 2);
	w = min(scr_x * 0.4, 560 * sc);
	x0 = floor((scr_x - w) * 0.5);
	y0 = floor(10 * sc + cvar("hud_tourrace_y") * scr_y);
	bh = 6 * sc;
	face = 18 * sc;
	Font_Set(ui_font_ui); px = Font_Px(6.5 * sc);
	dt = bound(0, cltime - trc_frame, 0.1); trc_frame = cltime;
	// Who: competitors still in, by their connected slot.
	n = 0;
	for (i = 0; i < tour_np && n < 8; i += 1)
	{
		tokenize(bufstr_get(tour_players, i));
		if (argv(3) != "player") continue;
		slot = Tour_PlayerSlot(argv(1));
		if (slot < 0) continue;
		slots[n] = i; slotof[n] = slot; n += 1;
		u = stof(getplayerkeyvalue(slot, "userid"));
		if (trc_uid[slot] != u) { trc_uid[slot] = u; trc_prog[slot] = trc_show[slot] = trc_seen[slot] = 0; } // a reused slot
		Players_Run(slot);
		f = trc_prog[slot];
		if (pl_rok && (pl_rflags & PLR_HELD)) {} // spectating (overtime): pmove_org is the camera, keep the last place
		else if (pl_rok && pl_rstate == TS_FINISHED && phase != "loading") f = 1;
		else if (pl_rok && (pl_rstate == TS_ARMED || pl_rstate == TS_IDLE) && phase != "loading") f = 0;
		else if (have)
		{
			if (slot == player_localnum) o = pmove_org;
			else
			{
				b = Body_Find(slot);
				o = (b && cltime - b.pb_rxt < 2) ? b.pb_rorg : '0 0 0';
			}
			if (o != '0 0 0' && cltime >= trc_seen[slot]) { f = TRace_Project(o, trc_prog[slot]); trc_seen[slot] = cltime + 0.05; }
		}
		else if (pl_rok && pl_rsegs > 1) f = bound(0, (pl_rseg + 0.5) / pl_rsegs, 1);
		trc_prog[slot] = f;
		trc_show[slot] += (f - trc_show[slot]) * min(1, dt * 10);
		xs[n - 1] = x0 + trc_show[slot] * w;
	}
	if (!n) return;
	// The strip and its timer clearance stay the same height as avatars pass.
	tour_racebot = y0 + bh + face + px + 12 * sc; tour_raceat = cltime;
	tour_racetop = y0 - 6 * sc; tour_racex0 = x0 - 60 * sc; tour_racex1 = x0 + w + 60 * sc;
	h = tour_racebot; e = 54 * sc;
	col = '0.03 0.04 0.07';
	// P2298: the backdrop fades down from the screen's top edge (it began at tour_racetop, 4*sc below it: a gap).
	TFx_Quad([tour_racex0, 0], [tour_racex0 + e, 0], [tour_racex0 + e, h], [tour_racex0, h], col, 0, 0.48, 0, 0);
	TFx_Quad([tour_racex0 + e, 0], [tour_racex1 - e, 0], [tour_racex1 - e, h], [tour_racex0 + e, h], col, 0.48, 0.48, 0, 0);
	TFx_Quad([tour_racex1 - e, 0], [tour_racex1, 0], [tour_racex1, h], [tour_racex1 - e, h], col, 0.48, 0, 0, 0);
	// The track: start post, teleport ticks, the chequered finish.
	_sui_round_draw([x0, y0], [w, bh], bh * 0.5, SUI_THEME_WELL, 0.9);
	if (have)
		for (j = 1; j < trc_n; j += 1)
			if (trc_b[j] && trc_len > 0) drawfill([x0 + trc_c[j] / trc_len * w - 1, y0 - 2 * sc], [2, bh + 4 * sc], '0.6 0.65 0.75', 0.6, 0);
	drawfill([x0 - 2 * sc, y0 - 4 * sc], [3 * sc, bh + 8 * sc], '0.45 1 0.55', 0.9, 0);
	for (j = 0; j < 4; j += 1)
		for (k = 0; k < 2; k += 1)
			drawfill([x0 + w + j * 3 * sc, y0 - 3 * sc + k * (bh + 6 * sc) * 0.5], [3 * sc, (bh + 6 * sc) * 0.5], ((j + k) & 1) ? '1 1 1' : '0.1 0.1 0.12', 0.95, 0);
	if (!have)
	{
		Font_Set(ui_font_ui);
		tm = (phase == "loading") ? "loading replay" : "by stage";
		HUD_TextDraw([x0 - stringwidth(tm, TRUE, [px, px]) - 10 * sc, y0 - px * 0.3], tm, px, '0.7 0.72 0.78', 0.8);
	}
	// Place by progress, ties by roster order (each marker gets its own place), leader drawn last.
	for (k = n - 1; k >= 0; k -= 1)
	{
		i = -1;
		for (j = 0; j < n; j += 1)
		{
			place = 0;
			for (old = 0; old < n; old += 1)
				if (xs[old] > xs[j] || (xs[old] == xs[j] && old < j)) place += 1;
			if (place == k) i = j;
		}
		if (i < 0) continue;
		tokenize(bufstr_get(tour_players, slots[i]));
		who = argv(1); name = UI_NameShow(strdecolorize(Tour_Text(argv(2), 256)), 0);
		slot = slotof[i]; mine = (slot == player_localnum);
		col = Players_RGB(slot);
		overlap = 0;
		for (j = 0; j < n; j += 1)
			if (xs[j] < xs[i] || (xs[j] == xs[i] && j > i))
				overlap = max(overlap, 1 - (xs[i] - xs[j]) / face);
		ly = y0 + bh + 5 * sc + overlap * 5 * sc;
		drawfill([xs[i] - 1, y0 + bh], [2, ly - y0 - bh + 1], col, 0.8, 0);
		TFx_Face([xs[i], ly + face * 0.5], face, who, name, col, mine ? 2.5 * sc : 1.5 * sc, mine ? 1 : 0.92);
		if (getplayerkeyvalue(slot, "*tqbuzz") == "1") TFx_Ring([xs[i], ly + face * 0.5], face * 0.62, 2 * sc, '1 0.82 0.2', 0.5 + 0.4 * sin(cltime * 8));
		Font_Set(ui_font_ui);
		_sui_round_draw([xs[i] - face * 0.5 - 3 * sc, ly - 3 * sc], [px * 1.2, px * 1.2], px * 0.6, TFx_Medal(k + 1), 0.95);
		HUD_TextDraw([xs[i] - face * 0.5 - 3 * sc + px * 0.6 - stringwidth(ftos(k + 1), TRUE, [px, px]) * 0.5, ly - 3 * sc + px * 0.1], ftos(k + 1), px, '0.08 0.08 0.1', 1);
		Players_Run(slot);
		tm = Players_TimeText();
		if (tm == "") tm = "--";
		HUD_TextDraw([xs[i] - stringwidth(tm, TRUE, [px, px]) * 0.5, ly + face + 1], tm, px,
			(pl_rok && pl_rstate == TS_FINISHED) ? '0.45 1 0.55' : (mine ? '1 1 1' : col), 1);
	}
	Font_Reset();
};
