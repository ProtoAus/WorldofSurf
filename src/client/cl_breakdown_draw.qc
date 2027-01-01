// cl_breakdown_draw.qc -- the two pictures: speed along the sections, and the path of one section.
// Blue is the good runs, white is you, in every picture; green, yellow and red only judge.

#define BD_COLS  150

// A chart column: the good runs' slowest, fastest and middle speed, and yours. -1: no run there.
float bd_lo[BD_COLS], bd_hi[BD_COLS], bd_me[BD_COLS];
float bd_span;                  // the chart reaches this much faster and slower
string bd_tip;

vector(float st) BD_Colour =
{
	if (st == BDS_GOOD) return SUI_THEME_GOOD;
	if (st == BDS_SOME) return SUI_THEME_WARN;
	if (st == BDS_BAD || st == BDS_ENDED) return SUI_THEME_BAD;
	return SUI_THEME_MUTED;
};

// Run c's speed a fraction f along section i; your last section stops where you did.
float(float c, float i, float f) BD_SpeedAt =
{
	local float n, at, k, lim;
	n = bd_cnt[c * BD_SECS + i];
	if (n < 2) return -1;
	if (!c && i == bd_end && bd_len[BD_SECS + i] > 0)
	{
		lim = min(1, bd_len[i] / bd_len[BD_SECS + i]);
		if (f > lim) return -1;
		f = f / max(0.01, lim);
	}
	f = bound(0, f, 1) * (n - 1);
	k = min(n - 2, floor(f));
	at = (c * BD_SECS + i) * BD_PTS + k;
	return bd_spd[at] + (bd_spd[at + 1] - bd_spd[at]) * (f - k);
};

// The chart's columns, once a fail.
void() BD_Columns =
{
	local float k, i, c, f, v;
	bd_span = 60;
	i = 0;
	for (k = 0; k < BD_COLS; k = k + 1)
	{
		bd_lo[k] = bd_hi[k] = -1;
		f = (k + 0.5) / BD_COLS;
		while (i < bd_n - 1 && f >= bd_x[i] + bd_w[i]) i = i + 1;
		f = (f - bd_x[i]) / bd_w[i];
		for (c = 1; c < bd_runs; c = c + 1)
		{
			v = BD_SpeedAt(c, i, f);
			if (v < 0) continue;
			if (bd_lo[k] < 0 || v < bd_lo[k]) bd_lo[k] = v;
			if (v > bd_hi[k]) bd_hi[k] = v;
		}
		bd_me[k] = BD_SpeedAt(0, i, f);
		if (bd_lo[k] < 0) bd_me[k] = -1;
		if (bd_me[k] >= 0) bd_span = max(bd_span, fabs(bd_me[k] - (bd_lo[k] + bd_hi[k]) * 0.5) * 1.15);
	}
	bd_span = min(bd_span, 400);
};

// As many lines as it takes. -> the y under them. draw FALSE only measures.
float(vector at, string s, float w, float sz, vector col, float a, float draw) BD_Wrap =
{
	local float st, sp, best, px, len;
	px = Font_Px(sz);
	len = strlen(s);
	st = 0;
	while (st < len)
	{
		best = len;
		if (stringwidth(substring(s, st, len - st), TRUE, [px, px]) > w)
		{
			best = -1;
			for (sp = strstrofs(s, " ", st); sp >= 0; sp = strstrofs(s, " ", sp + 1))
			{
				if (stringwidth(substring(s, st, sp - st), TRUE, [px, px]) > w) break;
				best = sp;
			}
			if (best < 0) best = (sp >= 0) ? sp : len;
		}
		if (draw) HUD_Text(at, substring(s, st, best - st), sz, col, a);
		at_y = at_y + px * 1.25;
		st = best + 1;
	}
	return at_y;
};

void(vector p, float r, vector col, float a) BD_Dot =
{
	_sui_round_draw(p - [r + 1, r + 1, 0], [r * 2 + 2, r * 2 + 2, 0], r + 1, SUI_THEME_WELL, a);
	_sui_round_draw(p - [r, r, 0], [r * 2, r * 2, 0], r, col, a);
};

/*
  Your speed against the good runs', lined up under the section boxes: their middle is
  the line across, how far they differ the blue around it, and red is where you are
  slower than all of them. hover: the mouse's x, or -1.
*/
void(vector p, vector sz, float u, float hover, float a) BD_Chart =
{
	local float k, x, cw, y0, y1, y2, t, v, mid;
	_sui_round_draw(p, sz, 3 * u, SUI_THEME_WELL, a);
	cw = sz_x / BD_COLS;
	mid = p_y + sz_y * 0.5;
	t = (sz_y * 0.5 - 2 * u) / bd_span;
	drawfill([p_x + bd_x[bd_sel] * sz_x, p_y, 0], [bd_w[bd_sel] * sz_x, sz_y, 0], SUI_THEME_TEXT, 0.07 * a, 0);
	for (k = 1; k < bd_n; k = k + 1)
		drawfill([floor(p_x + bd_x[k] * sz_x), p_y, 0], [1, sz_y, 0], SUI_THEME_EDGE, 0.8 * a, 0);
	for (k = 0; k < BD_COLS; k = k + 1)
	{
		if (bd_lo[k] < 0) continue;
		x = p_x + k * cw;
		y0 = min((bd_hi[k] - bd_lo[k]) * 0.5, bd_span) * t;
		drawfill([x, mid - y0 - 1, 0], [cw, y0 * 2 + 2, 0], BD_BLUE, 0.40 * a, 0);
		if (bd_me[k] < 0) continue;
		v = bound(0 - bd_span, bd_me[k] - (bd_hi[k] + bd_lo[k]) * 0.5, bd_span);
		if (0 - v * t > y0 + 1) drawfill([x, mid + y0 + 1, 0], [cw, 0 - v * t - y0 - 1, 0], SUI_THEME_BAD, 0.45 * a, 0);
		if (v * t > y0 + 1) drawfill([x, mid - v * t, 0], [cw, v * t - y0 - 1, 0], SUI_THEME_GOOD, 0.30 * a, 0);
	}
	drawfill([p_x, mid - 1, 0], [sz_x, 2, 0], BD_BLUE, a, 0);
	Plot_Strip(2.5, SUI_THEME_TEXT, a);
	y1 = y2 = -1;
	for (k = 0; k < BD_COLS; k = k + 1)
	{
		if (bd_me[k] < 0) { Plot_StripEnd(); continue; }
		y1 = p_x + (k + 0.5) * cw;
		y2 = mid - bound(0 - bd_span, bd_me[k] - (bd_hi[k] + bd_lo[k]) * 0.5, bd_span) * t;
		Plot_Q([y1, y2, 0]);
	}
	Plot_StripEnd();
	if (!bd_done && y1 >= 0) BD_Dot([y1, y2, 0], 2.5 * u, SUI_THEME_BAD, a);
	// The moment the camera shows.
	v = bdc_t / max(0.01, bd_len[BD_SECS + bd_sel]);
	if (bdc_sec == bd_sel && v <= 1) drawfill([floor(p_x + (bd_x[bd_sel] + bd_w[bd_sel] * v) * sz_x) - 1, p_y, 0], [3, sz_y, 0], SUI_THEME_WARN, a, 0);
	if (hover < p_x || hover >= p_x + sz_x) return;
	k = bound(0, floor((hover - p_x) / cw), BD_COLS - 1);
	if (bd_lo[k] < 0) return;
	v = floor(hover);
	drawfill([v, p_y, 0], [1, sz_y, 0], SUI_THEME_TEXT, 0.6 * a, 0);
	bd_tip = (floor(bd_hi[k]) > floor(bd_lo[k])) ? sprintf("good runs %.0f to %.0f", bd_lo[k], bd_hi[k]) : sprintf("%s %.0f", bd_one ? BD_Them() : "good run", bd_lo[k]);
	if (bd_me[k] >= 0) bd_tip = strcat(sprintf("you %.0f, ", bd_me[k]), bd_tip);
	x = Font_Px(7 * u);
	y0 = stringwidth(bd_tip, TRUE, [x, x]) + 8 * u;
	y1 = bound(p_x, v - y0 * 0.5, p_x + sz_x - y0);
	_sui_round_draw([y1, p_y + 2 * u, 0], [y0, x + 5 * u, 0], 3 * u, SUI_THEME_CHIP, a);
	HUD_Text([y1 + 4 * u, p_y + 4.5 * u, 0], bd_tip, 7 * u, SUI_THEME_TEXT, a);
};

/*
  One section as a picture, travel to the right. above FALSE: height over the distance
  flown, so a turn does not fold the line over itself. above TRUE: from above, your left
  up. The good runs fill the frame; your line may leave it by a part before it is cut.
*/
vector bd_axis, bd_left, bd_org;
float bd_x0, bd_x1, bd_y0, bd_y1, bd_arc;
vector bd_pp, bd_ps, bd_uv;

// Point k of run c in section i as (right, up, 0). Call with k rising from 0: it adds up the distance.
void(float c, float i, float k, float above) BD_UV =
{
	local vector q, d;
	q = bd_pos[(c * BD_SECS + i) * BD_PTS + k];
	if (above)
	{
		bd_uv = [(q - bd_org) * bd_axis, (q - bd_org) * bd_left, 0];
		return;
	}
	if (!k) bd_arc = 0;
	else
	{
		d = q - bd_pos[(c * BD_SECS + i) * BD_PTS + k - 1];
		d_z = 0;
		bd_arc = bd_arc + vlen(d);
	}
	bd_uv = [bd_arc, q_z - bd_org_z, 0];
};

vector(vector uv) BD_Map =
{
	return [bd_pp_x + (uv_x - bd_x0) / (bd_x1 - bd_x0) * bd_ps_x, bd_pp_y + (bd_y1 - uv_y) / (bd_y1 - bd_y0) * bd_ps_y, 0];
};

void(vector p, vector sz, float u, float i, float above, float a) BD_Picture =
{
	local float c, k, n, v, h, pad, tx, last, best;
	local vector q, e0, e1, mine, theirs;
	local string s;

	_sui_round_draw(p, sz, 3 * u, SUI_THEME_WELL, a);
	HUD_Text([p_x + 4 * u, p_y + 3 * u, 0], above ? "From above" : "From the side", 6.5 * u, SUI_THEME_DIM, a);
	n = bd_cnt[BD_SECS + i];
	if (n < 2) return;
	k = (BD_SECS + i) * BD_PTS;
	bd_org = bd_pos[k + n - 1];
	bd_axis = bd_org - bd_pos[k];
	bd_axis_z = 0;
	if (vlen(bd_axis) < 32) bd_axis = '1 0 0';
	bd_axis = normalize(bd_axis);
	bd_left = [-bd_axis_y, bd_axis_x, 0];
	mine = theirs = '0 0 0';
	bd_x0 = bd_y0 = 999999;
	bd_x1 = bd_y1 = -999999;
	for (c = 1; c < bd_runs; c = c + 1)
		for (k = 0; k < bd_cnt[c * BD_SECS + i]; k = k + 1)
		{
			BD_UV(c, i, k, above);
			if (c == 1) theirs = bd_uv;
			bd_x0 = min(bd_x0, bd_uv_x); bd_x1 = max(bd_x1, bd_uv_x);
			bd_y0 = min(bd_y0, bd_uv_y); bd_y1 = max(bd_y1, bd_uv_y);
		}
	// Small differences stay small: the frame is never under 120 units tall.
	v = (bd_y0 + bd_y1) * 0.5;
	h = max(60, (bd_y1 - bd_y0) * 0.5);
	if (above) h = max(h, (bd_x1 - bd_x0) * 0.12);
	bd_y0 = v - h;
	bd_y1 = v + h;
	tx = (bd_x1 - bd_x0) * 0.3;
	e0 = [bd_x0 - tx, v - h * 1.9, 0];
	e1 = [bd_x1 + tx, v + h * 1.9, 0];
	// Your marker: the section's end, or where you came to the spot they land on.
	last = (i == bd_end);
	best = 999999;
	for (k = 0; k < bd_cnt[i]; k = k + 1)
	{
		BD_UV(0, i, k, above);
		h = bound(e0_x, bd_uv_x, e1_x);
		v = bound(e0_y, bd_uv_y, e1_y);
		bd_x0 = min(bd_x0, h); bd_x1 = max(bd_x1, h);
		bd_y0 = min(bd_y0, v); bd_y1 = max(bd_y1, v);
		q = bd_pos[i * BD_PTS + k] - bd_pass;
		if (!last || bd_kind[i] == BDK_RAMP || !bd_passed) mine = bd_uv;
		else if (vlen(q) < best) { best = vlen(q); mine = bd_uv; }
	}
	if (bd_x1 - bd_x0 < 32) bd_x1 = bd_x0 + 32;
	pad = 7 * u;
	bd_pp = p + [pad, pad + 8 * u, 0];
	bd_ps = sz - [pad * 2, pad * 2 + 8 * u, 0];

	for (c = bd_runs - 1; c >= 0; c = c - 1)
	{
		n = bd_cnt[c * BD_SECS + i];
		if (n < 2) continue;
		Plot_Strip(c ? 2 : 3, c ? BD_BLUE : SUI_THEME_TEXT, (c > 1 ? 0.55 : 1) * a);
		for (k = 0; k < n; k = k + 1)
		{
			BD_UV(c, i, k, above);
			q = BD_Map(bd_uv);
			if (!c)
				if (q_x < p_x || q_x > p_x + sz_x || q_y < p_y + 10 * u || q_y > p_y + sz_y) { Plot_StripEnd(); continue; }
			Plot_Q(q);
		}
		Plot_StripEnd();
	}
	BD_Dot(BD_Map(theirs), 3 * u, BD_BLUE, a);
	if (bd_cnt[i] < 2) return;
	q = BD_Map(mine);
	if (q_x < p_x || q_x > p_x + sz_x || q_y < p_y || q_y > p_y + sz_y) return;
	BD_Dot(q, 3 * u, last ? SUI_THEME_BAD : SUI_THEME_TEXT, a);
	// The picture and the sentence beside it give one number.
	if (last && !bd_passed) return;
	if (last && bd_kind[i] == BDK_RAMP) return;
	v = mine_y - theirs_y;
	if (last || i == bd_end - 1)
	if (bd_passed)
		v = above ? bd_side : bd_up;
	if (fabs(v) < (above ? 24 : 12)) return;
	// "Too" is a verdict: only where the section was given one for it.
	if (above) s = sprintf("%.0f too far %s", fabs(v), v > 0 ? "left" : "right");
	else s = sprintf("%.0f too %s", fabs(v), v > 0 ? "high" : "low");
	h = last;
	if (bd_word[i] == "Left" || bd_word[i] == "Right") h = above;
	if (bd_word[i] == "High" || bd_word[i] == "Low") h = TRUE;
	if (!h) s = sprintf("%.0f %s", fabs(v), above ? (v > 0 ? "further left" : "further right") : (v > 0 ? "higher" : "lower"));
	h = Font_Px(7 * u);
	tx = stringwidth(s, TRUE, [h, h]);
	// Beside the dot on the side with more room, off the line.
	e0_x = (q_x - p_x > sz_x * 0.5) ? q_x - tx - 9 * u : q_x + 7 * u;
	e0_x = bound(p_x + 3 * u, e0_x, p_x + sz_x - tx - 5 * u);
	e0_y = bound(p_y + 11 * u, q_y - h * 0.5 - 1.5 * u, p_y + sz_y - h - 5 * u);
	_sui_round_draw([e0_x - 2 * u, e0_y, 0], [tx + 4 * u, h + 3 * u, 0], 2 * u, SUI_THEME_CHIP, 0.92 * a);
	HUD_Text([e0_x, e0_y + 1.5 * u, 0], s, 7 * u, SUI_THEME_TEXT, a);
};
