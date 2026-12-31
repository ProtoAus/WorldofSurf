/*
  sh_uikit.qc -- P1896: the UI kit. One copy of each control both VMs draw (after sh_ui.qc in
  cl_progs.src and m_progs.src). The controls are the in-game leaderboard's (cl_scores.qc), which
  Lex picked as the look (29 Nov); cl_scores.qc, cl_profile.qc and m_board.qc draw through them.

  Rules every control keeps:
  - Immediate mode inside a sui_begin bracket; a clickable one returns TRUE on its release frame.
  - Colours are SUI_THEME_* only. Sizes come from one type size: UK_Scale(px) sets the uk_* metrics
    (the in-game board's ladder), or pass a label size `tsz` explicitly.
  - Controls, including buttons and switch tracks, ignore menu glass (sui_style_glass): only panels go
    see-through, so a chip over Milk reads as clearly as one over the HUD.
  Recipes and the list of local widgets still to move here: tools/uikit.md.
*/

#define UK_INK      '0.08 0.08 0.1'     // dark text on a coloured pill
#define UK_SILVER   '0.78 0.80 0.88'    // the #2 plate, between WARN and FOCUS

// The metrics UK_Scale sets: one panel's type size and everything spaced from it.
float uk_t;         // UI-face body and control text
float uk_tm;        // mono-face row text (times, ranks)
float uk_ts;        // small labels: column heads, captions, chip text (never under 11)
float uk_tt;        // panel title
float uk_pad;       // panel padding
float uk_gap;       // between controls on a strip
float uk_rowh;      // a list row
float uk_ctlh;      // a tab strip, a text field
float uk_chiph;     // a chip
float uk_rad;       // a panel's corner

// Leaves the UI face set. At px 16 (1080p, hud_scale 2): t 16, ts 12, tt 24, rowh 28, ctlh 31, chiph 24.
void(float px) UK_Scale =
{
	Font_Set(ui_font_mono);
	uk_tm = Font_Px(px);
	Font_Set(ui_font_ui);
	uk_t  = Font_Px(px);
	uk_ts = Font_Px(max(px * 0.75, 11));
	uk_tt = Font_Px(px * 1.5);
	uk_pad = uk_tm;
	uk_gap = max(4, ceil(uk_t * 0.375));
	uk_rowh = ceil(uk_tm * 1.75);
	uk_ctlh = ceil(uk_tm * 1.9);
	uk_chiph = ceil(uk_ts * 2);
	uk_rad = ceil(uk_pad * 0.75);
};

// ---- primitives --------------------------------------------------------------

// A control's fill: rounded, at full strength under menu glass (sui_roundbox halves theme surfaces there).
void(vector pos, vector size, float radius, vector col, float a) UK_Fill =
{
	sui_transform_box(pos, size);
	_sui_round_draw(pos, size, radius, col, a);
};

// A control's fill with a one-pixel rim (the switches' outline).
void(vector pos, vector size, float radius, vector fill, vector rim, float a) UK_Box =
{
	sui_transform_box(pos, size);
	_sui_round_draw(pos, size, radius, rim, a);
	_sui_round_draw(pos + '1 1 0', size - '2 2 0', max(0, radius - 1), fill, a);
};

// Text at the current face's nearest baked size (Font_Px).
void(vector pos, float sz, string text, vector col, float a) UK_Text =
{
	sz = Font_Px(sz);
	sui_text(pos, [sz, sz], text, col, a, 0);
};

// ...its right edge at pos_x (measured: kerned strings are not a character count).
void(vector pos, float sz, string text, vector col, float a) UK_TextR =
{
	sz = Font_Px(sz);
	pos_x = pos_x - stringwidth(text, TRUE, [sz, sz]);
	sui_text(pos, [sz, sz], text, col, a, 0);
};

// ...centred on pos_x.
void(vector pos, float sz, string text, vector col, float a) UK_TextC =
{
	sz = Font_Px(sz);
	pos_x = pos_x - stringwidth(text, TRUE, [sz, sz]) * 0.5;
	sui_text(pos, [sz, sz], text, col, a, 0);
};

float(string text, float sz) UK_TextW =
{
	sz = Font_Px(sz);
	return stringwidth(text, TRUE, [sz, sz]);
};

// `s` cut to `w` with "..", by binary search (m_main.qc ui_fit_text's).
string(string s, float w, float sz) UK_Fit =
{
	local float lo, hi, mid;
	local vector v;

	sz = Font_Px(sz);
	v = [sz, sz];
	if (stringwidth(s, TRUE, v) <= w)
		return s;
	lo = 0;
	hi = strlen(s);
	while (lo < hi)         // characters, not bytes: a cut never splits a UTF-8 sequence (MT_Fit's rule)
	{
		mid = floor((lo + hi + 1) * 0.5);
		if (stringwidth(strcat(substring(s, 0, UI_CharBytes(s, mid)), ".."), TRUE, v) <= w)
			lo = mid;
		else
			hi = mid - 1;
	}
	return strcat(substring(s, 0, UI_CharBytes(s, lo)), "..");
};

// Inline table actions: the cell is the hit target, only the ink gets an underline.
// A drag off the link must not fire it (especially Remove and Join), or the row under it.
float(string id, vector p, vector sz, string text, float ts, vector col, float live = TRUE, float a = 1) UK_Link =
{
	local float hot, w;
	if (sz_x < 8 || sz_y < 1) return FALSE;
	ts = Font_Px(ts);
	text = UK_Fit(text, sz_x, ts);
	if (live) sui_action_element(p, sz, id, sui_noop);
	hot = (live && sui_is_hovered(id));
	p = [floor(p_x + 0.5), floor(p_y + (sz_y - ts) * 0.5 + 0.5)];
	if (hot)
	{
		col = SUI_THEME_ACCENT;
		w = min(sz_x, ceil(UK_TextW(text, ts)));
		sui_fill(p + [0, ts + 1], [w, 1], col, 1, 0);
	}
	UK_Text(p, ts, text, col, hot ? 1 : a);
	return live && sui_is_released(id) && sui_is_clicked(id);
};

// A hairline across `w`.
void(vector pos, float w) UK_Rule =
{
	sui_fill(pos, [w, 1], SUI_THEME_EDGE, 1, 0);
};

// A column head or section caption: small, muted.
void(vector pos, float tsz, string text) UK_Caption =
{
	UK_Text(pos, tsz, text, SUI_THEME_MUTED, 1);
};

// ---- controls ----------------------------------------------------------------
// Tabs use a text underline. Buttons and fields have small corners; only switches
// and sliders use the full half-height radius.
float(float h) UK_ControlRadius = { return bound(2, floor(h * 0.16 + 0.5), 5); };

#define UK_PLAIN   0
#define UK_GO      1                    // mint: the step forward (start, create, ready)
#define UK_DANGER  2                    // rose: leave, delete, forfeit
#define UK_ACCENT  3                    // sky: an emphasised action
#define UK_QUIET   4                    // a well: an action that is there but not wanted now
#define UK_WARN    5                    // butter: an action with a cost (discard a local file)

vector(float style) UK_StyleTint =
{
	if (style == UK_DANGER) return SUI_THEME_BAD;
	if (style == UK_ACCENT) return SUI_THEME_ACCENT;
	if (style == UK_WARN) return SUI_THEME_WARN;
	return SUI_THEME_GOOD;
};

// A control's label, centred: across, and down by the capitals (FONT_CAPDROP), on whole pixels; cut to fit.
// P1908: a label centres the ink it has. Capitals or figures centre the capitals; an all-lowercase label
// ("pick a map") its x-height, which, centred by capitals, sat 2.5 px low on the Maps pills (measured at
// 1080p: caps +1.0, x-height +2.5 on 32 px pills in the menu's 16 px face; the HUD's caps sat on centre).
#ifdef MENU
#define UK_CAPDROP (FONT_CAPDROP - 0.06)
#else
#define UK_CAPDROP FONT_CAPDROP
#endif
#define UK_XRAISE 0.09

float(string s) UK_HasCaps =
{
	local float i, n, c;
	n = strlen(s);
	for (i = 0; i < n; i = i + 1)
	{
		c = str2chr(s, i);
		if ((c >= 65 && c <= 90) || (c >= 48 && c <= 57))
			return TRUE;
	}
	return FALSE;
};

void(vector pos, vector sz, string label, float tsz, vector col, float a) UK_Label =
{
	local vector v;
	local float drop;
	tsz = Font_Px(tsz);
	v = [tsz, tsz];
	if (stringwidth(label, TRUE, v) > sz_x)
	if (strlen(label) > 2)                  // a "+" or "X" is drawn whole, not cut to ".."
		label = UK_Fit(label, sz_x, tsz);
	drop = UK_HasCaps(label) ? UK_CAPDROP : UK_CAPDROP - UK_XRAISE;
	sui_text([floor(pos_x + (sz_x - stringwidth(label, TRUE, v)) * 0.5 + 0.5),
	          floor(pos_y + (sz_y - tsz) * 0.5 + tsz * drop + 0.5)], v, label, col, a, 0);
};

// Standalone action, also used by controls that own their hit handling.
void(vector pos, vector sz, string label, float tsz, float on, float hot, float held, float a, float rad) UK_ChipLook =
{
	local vector fill;
	if (rad < 0) rad = UK_ControlRadius(sz_y);
	fill = on ? SUI_THEME_SELECTED : (hot ? SUI_THEME_HOVER : SUI_THEME_CHIP);
	if (held) fill = SUI_THEME_PRESSED;
	UK_Box(pos, sz, rad, fill, on ? SUI_THEME_ACCENT : (hot ? SUI_THEME_EDGE_HI : SUI_THEME_EDGE), a);
	UK_Label(pos, sz, label, tsz, on ? SUI_THEME_ACCENT : (hot ? SUI_THEME_TEXT : SUI_THEME_DIM), (a < 1) ? 0.35 : 1);
};

// Compact action with optional tint. Negative radius uses the shared control corners.
// Disabled actions draw but take no click. -> released over it.
float(string id, vector pos, vector sz, string label, float tsz, float on, float style, float live, float rad) UK_ChipEx =
{
	local float hot, held, a;
	local vector fill, rim, tc, tint;

	if (live) sui_action_element(pos, sz, id, sui_noop);
	hot = (live && sui_is_hovered(id));
	held = (live && sui_is_held(id));
	a = live ? 1 : 0.5;
	if (style)
	{
		tint = UK_StyleTint(style);
		fill = hot ? tint : (SUI_THEME_CHIP * 0.72 + tint * 0.24);
		if (held) fill = tint * 0.8;
		rim = tint;
		tc = hot ? SUI_THEME_WELL : tint;
	}
	else
	{
		UK_ChipLook(pos, sz, label, tsz, on, hot, held, a, rad);
		return live && sui_is_released(id);
	}
	if (rad < 0) rad = UK_ControlRadius(sz_y);
	UK_Box(pos, sz, rad, fill, rim, a);
	UK_Label(pos, sz, label, tsz, tc, live ? 1 : 0.35);
	return live && sui_is_released(id);
};

// A compact toggle or action (UK_ChipEx plain, live).
float(string id, vector pos, vector sz, string label, float tsz, float on) UK_Chip =
{
	return UK_ChipEx(id, pos, sz, label, tsz, on, UK_PLAIN, TRUE, -1);
};

// A chip's width for its label: the in-game board pads by 1.4 of its row type.
float(string label, float tsz, float pad) UK_ChipW =
{
	return ceil(UK_TextW(label, tsz) + pad * 1.4);
};

// Underline only the fitted label. A custom hit area may include a subtitle too.
void(vector pos, vector sz, string label, float tsz, float on, vector accent, vector ink, float a) UK_ChoiceLook =
{
	local float w, line;
	if (on)
	{
		label = UK_Fit(label, sz_x, tsz);
		w = min(sz_x, ceil(UK_TextW(label, tsz)));
		line = (sz_y >= 18) ? 2 : 1;
		sui_fill([floor(pos_x + (sz_x - w) * 0.5 + 0.5), pos_y + sz_y - line], [w, line], accent, 1, 0);
	}
	UK_Label(pos, sz, label, tsz, ink, a);
};

// Hover brightens the text without moving the underline. A read-only selection
// (such as the comparison target) still marks the current view.
float(string id, vector pos, vector sz, string label, float tsz, float on, float live, vector accent) UK_Choice =
{
	local vector ink;
	ink = on ? accent : (live ? SUI_THEME_DIM : SUI_THEME_MUTED);
	if (live)
	{
		sui_action_element(pos, sz, id, sui_noop);
		if (sui_is_hovered(id)) ink = SUI_THEME_TEXT;
		if (sui_is_held(id)) ink = accent;
	}
	UK_ChoiceLook(pos, sz, label, tsz, on, accent, ink, (on || live) ? 1 : 0.8);
	return live && sui_is_released(id);
};

float(string id, vector pos, vector sz, string label, vector col, float tsz, float on) UK_ModeChip =
{
	return UK_Choice(id, pos, sz, label, tsz, on, TRUE, col_x < 0 ? SUI_THEME_ACCENT : col);
};

// Optional shared baseline for a group of choices.
void(vector pos, vector sz) UK_SegWell =
{
	UK_Rule([pos_x, pos_y + sz_y - 1], sz_x);
};

float(string id, vector pos, vector sz, string label, float tsz, float on, float live = TRUE) UK_Seg =
{
	return UK_Choice(id, pos, sz, label, tsz, on, live, SUI_THEME_ACCENT);
};

// A two-way switch: the knob eases under the chosen side; a click anywhere flips it.
float(string id, vector pos, vector sz, string left, string right, float onright, float tsz, float *slide) UK_Switch =
{
	local float hot, half;

	sui_action_element(pos, sz, id, sui_noop);
	hot = sui_is_hovered(id);
	*slide = *slide + (onright - *slide) * 0.25;     // per frame: the menu VM has no frametime
	UK_Box(pos, sz, sz_y * 0.5, SUI_THEME_WELL, hot ? SUI_THEME_EDGE_HI : SUI_THEME_EDGE, 1);
	half = floor(sz_x * 0.5);
	UK_Fill(pos + [2 + *slide * (sz_x - half), 2], [half - 4, sz_y - 4], (sz_y - 4) * 0.5, SUI_THEME_SELECTED, 1);
	UK_Label(pos, [half, sz_y], left, tsz, onright ? (hot ? SUI_THEME_TEXT : SUI_THEME_DIM) : SUI_THEME_ACCENT, 1);
	UK_Label(pos + [half, 0], [sz_x - half, sz_y], right, tsz,
	         onright ? SUI_THEME_ACCENT : (hot ? SUI_THEME_TEXT : SUI_THEME_DIM), 1);
	return sui_is_released(id);
};

// Three places; a click picks its third. -> the third clicked, or -1.
float(string id, vector pos, vector sz, string a, string b, string c, float on, float tsz, float *slide) UK_Switch3 =
{
	local float i, third, hot, got, w;
	local string s, sid;

	third = floor(sz_x / 3);
	hot = FALSE;
	for (i = 0; i < 3; i = i + 1)
	{
		sid = sprintf("%s%g", id, i);
		sui_action_element(pos + [i * third, 0], [(i == 2) ? sz_x - third * 2 : third, sz_y], sid, sui_noop);
		if (sui_is_hovered(sid))
			hot = TRUE;
	}
	*slide = *slide + (on - *slide) * 0.25;
	UK_Box(pos, sz, sz_y * 0.5, SUI_THEME_WELL, hot ? SUI_THEME_EDGE_HI : SUI_THEME_EDGE, 1);
	UK_Fill(pos + [2 + *slide * third, 2], [third - 4, sz_y - 4], (sz_y - 4) * 0.5, SUI_THEME_SELECTED, 1);
	got = -1;
	for (i = 0; i < 3; i = i + 1)
	{
		s = (i == 0) ? a : ((i == 1) ? b : c);
		sid = sprintf("%s%g", id, i);
		w = (i == 2) ? sz_x - third * 2 : third;
		UK_Label(pos + [i * third, 0], [w, sz_y], s, tsz,
		         (i == on) ? SUI_THEME_ACCENT : (sui_is_hovered(sid) ? SUI_THEME_TEXT : SUI_THEME_DIM), 1);
		if (sui_is_released(sid))
			got = i;
	}
	return got;
};

// The i-th of "a|b|c".
string(string s, float i) UK_Part =
{
	local float at;
	for (; i > 0; i = i - 1)
	{
		at = strstrofs(s, "|", 0);
		if (at < 0) return "";
		s = substring(s, at + 1, -1);
	}
	at = strstrofs(s, "|", 0);
	return (at < 0) ? s : substring(s, 0, at);
};

// P1908 (Lex likes the board's WOS / Momentum / CS:S): `n` stops of "a|b|c" on a thin track, each label under
// its dot, the knob on `on` (-1: none). A press or a drag picks; the stops' ids are id0, id1, ...
// -> the stop picked when it is not `on`, or -1.
float(string id, vector pos, vector sz, string labels, float n, float on, float tsz) UK_Stops =
{
	local float i, sp, r, yt, kx, got, hot, lh;
	local string sid;
	local vector fp;

	sp = sz_x / n;
	r = max(3, floor(sz_y * 0.16));
	yt = pos_y + r + 2;
	lh = sz_y - (r * 2 + 2);
	got = -1;
	for (i = 0; i < n; i = i + 1)
	{
		sid = sprintf("%s%g", id, i);
		sui_action_element([pos_x + sp * i, pos_y], [sp, sz_y], sid, sui_noop);
		if (sui_is_clicked(sid) || sui_is_held(sid))
		{
			fp = sui_current_frame_pos();	//P1924: pos is in the frame, the cursor on the screen (the Maps
			kx = bound(0, floor((_cursor_position_x - fp_x - pos_x) / sp), n - 1);	//screen's frame put every press 1.3 stops right)
			if (kx != on) got = kx;
		}
	}
	if (got >= 0) on = got;
	UK_Fill([pos_x + sp * 0.5, yt - 2], [sp * (n - 1), 4], 2, SUI_THEME_WELL, 1);
	for (i = 0; i < n; i = i + 1)
	{
		sid = sprintf("%s%g", id, i);
		hot = sui_is_hovered(sid);
		kx = floor(pos_x + sp * (i + 0.5));
		UK_Fill([kx - 2, yt - 2], '4 4 0', 2, SUI_THEME_EDGE_HI, 1);
		if (i == on) UK_Fill([kx - r, yt - r], [r * 2, r * 2], r, SUI_THEME_ACCENT, 1);
		UK_Label([pos_x + sp * i, pos_y + sz_y - lh], [sp, lh], UK_Part(labels, i), tsz,
		         (i == on) ? SUI_THEME_ACCENT : (hot ? SUI_THEME_TEXT : SUI_THEME_DIM), 1);
	}
	return got;
};

// An on/off switch: `label`, then an outlined track whose knob sits right, lit, when on.
float(float h) UK_ToggleTrackW = { return floor(h * 1.375); };
float(string label, float tsz, float h) UK_ToggleW =
{
	tsz = Font_Px(tsz);
	return ceil(stringwidth(label, TRUE, [tsz, tsz])) + 8 + UK_ToggleTrackW(h);
};

// The track alone, `on` 0..1 for the knob's place (a sliding knob passes a fraction).
void(vector pos, float h, float on, float hot, float lit, float a) UK_ToggleTrack =
{
	local float tw, th, k;
	tw = UK_ToggleTrackW(h);
	th = floor(h * 0.6875);
	k = th - 6;
	pos_y = pos_y + floor((h - th) * 0.5);
	UK_Box(pos, [tw, th], th * 0.5, SUI_THEME_WELL, lit ? SUI_THEME_ACCENT : (hot ? SUI_THEME_EDGE_HI : SUI_THEME_EDGE), a);
	UK_Fill(pos + [3 + on * (tw - k - 6), 3], [k, k], k * 0.5, lit ? SUI_THEME_ACCENT : SUI_THEME_DIM, a);
};

// `live` FALSE draws it dim and takes no click. -> released over it.
float(string id, vector pos, float h, string label, float tsz, float on, float live) UK_Toggle =
{
	local float w, lw, hot, a;
	w = UK_ToggleW(label, tsz, h);
	lw = w - UK_ToggleTrackW(h);
	if (live) sui_action_element(pos, [w, h], id, sui_noop);
	hot = (live && sui_is_hovered(id));
	a = live ? 1 : 0.45;
	UK_Label(pos, [lw - 8, h], label, tsz, on ? SUI_THEME_ACCENT : (hot ? SUI_THEME_TEXT : SUI_THEME_DIM), a);
	UK_ToggleTrack(pos + [lw, 0], h, on ? 1 : 0, hot, on, a);
	return live && sui_is_released(id);
};

// A drag bar, `frac` of it filled; a press or drag anywhere on it picks. -> the fraction picked while held, or -1.
float(string id, vector pos, vector sz, float frac) UK_Slider =
{
	local float r, th, kw, kx, hot, got, y;
	local vector fp;

	sui_action_element(pos, sz, id, sui_noop);
	hot = (sui_is_hovered(id) || sui_is_held(id));
	kw = max(6, floor(sz_y * 0.4));
	got = -1;
	if (sui_is_held(id))
	{
		fp = sui_current_frame_pos();   // the cursor is on the screen, pos in the frame (P1924)
		got = bound(0, (_cursor_position_x - fp_x - pos_x - kw * 0.5) / max(1, sz_x - kw), 1);
		frac = got;
	}
	frac = bound(0, frac, 1);
	th = max(4, floor(sz_y * 0.28));
	r = th * 0.5;
	y = pos_y + floor((sz_y - th) * 0.5);
	kx = floor(frac * (sz_x - kw) + 0.5);
	UK_Box([pos_x, y], [sz_x, th], r, SUI_THEME_WELL, hot ? SUI_THEME_EDGE_HI : SUI_THEME_EDGE, 1);
	if (kx > 0)
		UK_Fill([pos_x, y], [kx + kw * 0.5, th], r, SUI_THEME_ACCENT, hot ? 1 : 0.75);
	th = floor(sz_y * 0.75);
	UK_Fill([pos_x + kx, pos_y + floor((sz_y - th) * 0.5)], [kw, th], kw * 0.5,
	        hot ? SUI_THEME_TEXT : SUI_THEME_DIM, 1);
	return got;
};

// A tab row: `n` of "a|b|c" on one baseline, each its label's width + `pad` (UK_SegsW: the whole width);
// the segments' ids are id0, id1, ... -> the segment released, or -1.
float(string labels, float n, float tsz, float pad) UK_SegsW =
{
	local float i, w;
	tsz = Font_Px(tsz);
	w = 0;
	for (i = 0; i < n; i = i + 1)
		w = w + ceil(stringwidth(UK_Part(labels, i), TRUE, [tsz, tsz])) + pad;
	return w;
};

float(string id, vector pos, float h, string labels, float n, float on, float tsz, float pad) UK_Segs =
{
	local float i, x, w, got;
	local string s;
	UK_SegWell(pos, [UK_SegsW(labels, n, tsz, pad), h]);
	x = 0;
	got = -1;
	for (i = 0; i < n; i = i + 1)
	{
		s = UK_Part(labels, i);
		w = ceil(stringwidth(s, TRUE, [Font_Px(tsz), Font_Px(tsz)])) + pad;
		if (UK_Seg(sprintf("%s%g", id, i), pos + [x, 0], [w, h], s, tsz, i == on)) got = i;
		x = x + w;
	}
	return got;
};

// The one action box: the tournament menu's rounded box (MT_Button) in every state. `style` UK_PLAIN, UK_GO,
// UK_DANGER, UK_ACCENT or UK_QUIET; `selected` a lit toggle on a plain box; disabled takes no click.
float(string id, vector pos, vector sz, string label, float tsz, float style, float enabled, float selected,
      float nokb = FALSE) UK_ButtonEx =
{
	local float hot, held;
	local vector fill, edge, colour, tint;

	if (enabled) sui_action_element(pos, sz, id, sui_noop, nokb);       // nokb: arrow keys skip it
	hot = (enabled && sui_is_hovered(id));
	held = (enabled && sui_is_held(id));
	if (style == UK_QUIET)
	{
		fill = held ? SUI_THEME_PRESSED : (hot ? SUI_THEME_HOVER : SUI_THEME_WELL);
		edge = hot ? SUI_THEME_EDGE_HI : SUI_THEME_EDGE;
		colour = hot ? SUI_THEME_TEXT : SUI_THEME_MUTED;
	}
	else if (style)
	{
		tint = UK_StyleTint(style);
		fill = hot ? tint : (SUI_THEME_CHIP * 0.72 + tint * 0.24);
		if (held) fill = tint * 0.8;
		edge = tint;
		colour = hot ? SUI_THEME_WELL : tint;
	}
	else
	{
		// A selected toggle is a stronger sky fill with white text, so it never reads as the hover.
		fill = held ? SUI_THEME_PRESSED : (hot ? SUI_THEME_HOVER : SUI_THEME_CHIP);
		if (selected) fill = SUI_THEME_CHIP * (hot ? 0.5 : 0.62) + SUI_THEME_ACCENT * (hot ? 0.48 : 0.38);
		edge = (hot || selected) ? SUI_THEME_ACCENT : SUI_THEME_EDGE;
		colour = selected ? SUI_THEME_TEXT : (hot ? SUI_THEME_ACCENT : SUI_THEME_TEXT);
	}
	if (!enabled)
	{
		fill = SUI_THEME_CHIP; edge = SUI_THEME_EDGE; colour = SUI_THEME_MUTED;
		if (selected) { fill = SUI_THEME_CHIP * 0.7 + SUI_THEME_ACCENT * 0.22; colour = SUI_THEME_DIM; }
	}
	UK_Box(pos, sz, UK_ControlRadius(sz_y), fill, edge, enabled ? 1 : 0.7);
	UK_Label(pos + [min(8, sz_y * 0.25), 0], sz - [min(16, sz_y * 0.5), 0], label, tsz, colour, 1);
	return enabled && sui_is_released(id);
};

// P2477 (Lex): the button a player has to press (Accept seat, Ready) wears a pulsing halo and a light running round its
// edge, about 1.4 s a lap. Draw it just before the button.
void(vector pos, vector sz, vector col) UK_CallGlow =
{
	local float t, k, i, g, per, s, d, w, h, r;
	local vector at;
	t = gettime();
	k = 0.5 + 0.5 * sin(t * 4);
	r = UK_ControlRadius(sz_y);
	for (i = 1; i <= 3; i = i + 1)
	{
		g = i * (2 + 2 * k);
		UK_Fill(pos - [g, g], sz + [2 * g, 2 * g], r + g, col, (0.16 - i * 0.04) * (0.55 + 0.45 * k));
	}
	w = sz_x + 4; h = sz_y + 4; per = 2 * (w + h);
	s = (t * 0.7 - floor(t * 0.7)) * per;
	for (i = 0; i < 28; i = i + 1)        // overlapping 5 px dots read as one streak
	{
		d = s - i * 3;
		if (d < 0) d = d + per;
		if (d < w) at = [d, 0];
		else if (d < w + h) at = [w, d - w];
		else if (d < 2 * w + h) at = [w - (d - w - h), h];
		else at = [0, h - (d - 2 * w - h)];
		UK_Fill(pos - '4.5 4.5 0' + at, '5 5 0', 2.5, col, 0.95 * (1 - i / 28));
	}
};

// A boxed button, measured: `sz_x` is a floor. `primary` is the one that moves you forward (UK_GO).
float(string id, vector pos, vector sz, string label, float tsz, float primary) UK_Button =
{
	sz_x = max(sz_x, UK_TextW(label, tsz) + tsz);
	return UK_ButtonEx(id, pos, sz, label, tsz, primary ? UK_GO : UK_PLAIN, TRUE, FALSE);
};

// A key hint ending at `xr`: a keycap, then what it does. -> where the next one to its left ends.
// P1906: the one keycap, outlined as every control is: a box holding `key` centred.
void(vector pos, vector sz, string key, float tsz, float a) UK_KeycapBox =
{
	UK_Box(pos, sz, ceil(sz_y * 0.25), SUI_THEME_CHIP, SUI_THEME_EDGE_HI, a);
	UK_Label(pos, sz, key, tsz, SUI_THEME_TEXT, a);
};

// A keycap at x whose key sits on the line of words drawn at `ty` (their top), `h` tall. -> its width.
float(float x, float ty, string key, float tsz, float h, float a) UK_Keycap =
{
	local float w, px;
	px = Font_Px(tsz);
	w = max(h, ceil(stringwidth(key, TRUE, [px, px]) + px));
	UK_KeycapBox([x, ty - (h - px) * 0.5 - px * FONT_CAPDROP], [w, h], key, px, a);
	return w;
};

// A key hint ending at `xr`: a keycap, then what it does. -> where the next one to its left ends.
float(float xr, float y, float tsz, string key, string what) UK_Hint =
{
	local float kw, ww, px;

	px = Font_Px(tsz);
	ww = stringwidth(what, TRUE, [px, px]);
	sui_text([xr - ww, y], [px, px], what, SUI_THEME_DIM, 1, 0);
	kw = max(px + 6, ceil(stringwidth(key, TRUE, [px, px]) + px));
	UK_Keycap(xr - ww - px * 0.5 - kw, y, key, px, px + 6, 1);
	return xr - ww - px * 0.5 - kw - px * 1.4;
};

// ---- rows ----------------------------------------------------------------------

// A row's highlight: a rounded bar the row's height less a pixel each side.
void(vector lp, float w, float h, float radius, vector col, float a) UK_RowBar =
{
	sui_roundbox(lp + '0 1 0', [w, h - 2], radius, col, a);
};

// P2631: a map's or a trick's tier, mint at the easy end through to rose (was the menu's own ui_tier_col).
vector(float t) UK_TierColour =
{
	if (t <= 2) return SUI_THEME_GOOD;
	if (t <= 4) return SUI_THEME_INFO;
	if (t <= 6) return SUI_THEME_ACCENT;
	if (t <= 8) return SUI_THEME_FOCUS;
	return SUI_THEME_BAD;
};

vector(float rank) UK_RankColour =
{
	if (rank == 1) return SUI_THEME_WARN;
	if (rank == 2) return UK_SILVER;
	if (rank == 3) return SUI_THEME_FOCUS;
	return SUI_THEME_MUTED;
};

// A rank, right-aligned at xr; the podium wears a plate where `plate` says it earned one.
// `cw` is the row face's character width; `d` the row text's y. Mono face set by the caller.
void(float xr, float rowy, float d, float rowh, float cw, float tsz, float rank, float a, float plate) UK_Rank =
{
	local float w, x;
	local string t;

	t = sprintf("%g", rank);
	if (plate)
	if (rank >= 1)
	if (rank <= 3)
	{
		w = ceil(cw * 2.2);
		x = xr - cw * 0.5 - w * 0.5;
		UK_Fill([x, rowy + 3], [w, rowh - 6], ceil(cw * 0.45), UK_RankColour(rank), a);
		UK_TextC([x + w * 0.5, d], tsz, t, SUI_THEME_WELL, a);
		return;
	}
	UK_TextR([xr, d], tsz, t, SUI_THEME_MUTED, a);
};

// A coloured tag pill ("G1", a badge) with dark text, its right edge at xr, centred on yc.
float(string label, float tsz) UK_TagW =
{
	return ceil(UK_TextW(label, tsz) + tsz);
};
void(float xr, float yc, float tsz, string label, vector col) UK_Tag =
{
	local float w, h;

	w = UK_TagW(label, tsz);
	h = ceil(tsz * 1.4);
	UK_Fill([xr - w, yc - h * 0.5], [w, h], h * 0.5, col, 0.95);
	UK_Text([xr - w + tsz * 0.5, yc - Font_Px(tsz) * 0.5], tsz, label, UK_INK, 1);
};

// A player's picture, or their name's first letter on a disc (cl_profile.qc Profile_Face's look).
// `drawn` is the VM's picture call's result (SteamPic_Draw / MP_Draw): FALSE draws the disc.
void(vector pos, float px, float drawn, string name) UK_Face =
{
	local string s;

	if (drawn)
		return;
	UK_Fill(pos, [px, px], px * 0.5, SUI_THEME_CHIP, 1);
	s = strtoupper(substring(strdecolorize(name), 0, 1));
	if (s == "")
		s = "?";
	sui_text([pos_x + (px - stringwidth(s, TRUE, [px * 0.5, px * 0.5])) * 0.5, pos_y + px * 0.25],
	         [px * 0.5, px * 0.5], s, SUI_THEME_DIM, 1, 0);
};

// ---- icons -------------------------------------------------------------------
// Flat vector icons in a px box, drawn from fills and one polygon (no art files).
#define UK_ICON_TROPHY  1
#define UK_ICON_FLAG    2
#define UK_ICON_BUG     3
#define UK_ICON_SIGNAL  4

void(vector at, float px, vector a, vector b, vector c, vector col, float alpha) UK_Tri =
{
	a = at + a * px; b = at + b * px; c = at + c * px;
	sui_transform_point(a); sui_transform_point(b); sui_transform_point(c);
	R_BeginPolygon("", 1024, TRUE);         // DRAWFLAG_TWOSIDED; MENU has no named constant
	R_PolygonVertex(a, '0 0 0', col, alpha);
	R_PolygonVertex(b, '0 0 0', col, alpha);
	R_PolygonVertex(c, '0 0 0', col, alpha);
	R_EndPolygon();
};

// A box in icon units (0..1 of px), rounded by `r` units.
void(vector at, float px, vector p0, vector p1, float r, vector col, float alpha) UK_IconBox =
{
	UK_Fill(at + p0 * px, (p1 - p0) * px, r * px, col, alpha);
};

void(float kind, vector at, float px, vector col, float alpha) UK_Icon =
{
	local float i;
	if (kind == UK_ICON_TROPHY)
	{
		UK_IconBox(at, px, '0.22 0.08 0', '0.78 0.42 0', 0.16, col, alpha);       // the cup
		UK_Tri(at, px, '0.22 0.38 0', '0.78 0.38 0', '0.5 0.6 0', col, alpha);
		UK_IconBox(at, px, '0.06 0.12 0', '0.24 0.18 0', 0.03, col, alpha);       // handles
		UK_IconBox(at, px, '0.06 0.12 0', '0.12 0.34 0', 0.03, col, alpha);
		UK_IconBox(at, px, '0.76 0.12 0', '0.94 0.18 0', 0.03, col, alpha);
		UK_IconBox(at, px, '0.88 0.12 0', '0.94 0.34 0', 0.03, col, alpha);
		UK_IconBox(at, px, '0.44 0.56 0', '0.56 0.76 0', 0, col, alpha);          // stem
		UK_IconBox(at, px, '0.28 0.76 0', '0.72 0.9 0', 0.04, col, alpha);        // base
	}
	else if (kind == UK_ICON_FLAG)
	{
		UK_IconBox(at, px, '0.18 0.06 0', '0.27 0.94 0', 0.04, col, alpha);       // the pole
		UK_Tri(at, px, '0.27 0.08 0', '0.86 0.28 0', '0.27 0.5 0', col, alpha);
	}
	else if (kind == UK_ICON_BUG)
	{
		for (i = 0; i < 3; i = i + 1)                                             // legs
		{
			UK_IconBox(at, px, [0.12, 0.42 + i * 0.16], [0.88, 0.48 + i * 0.16], 0.03, col, alpha * 0.85);
		}
		UK_IconBox(at, px, '0.28 0.3 0', '0.72 0.92 0', 0.22, col, alpha);        // body
		UK_IconBox(at, px, '0.36 0.08 0', '0.64 0.34 0', 0.14, col, alpha);       // head
		UK_IconBox(at, px, '0.485 0.36 0', '0.515 0.9 0', 0, SUI_THEME_WELL, alpha * 0.8);
	}
	else if (kind == UK_ICON_SIGNAL)
	{
		for (i = 0; i < 4; i = i + 1)                                             // rising bars
			UK_IconBox(at, px, [0.08 + i * 0.23, 0.9 - (0.25 + i * 0.21)], [0.25 + i * 0.23, 0.9], 0.04, col,
			           alpha * (0.55 + i * 0.15));
	}
};

// ---- blocks ------------------------------------------------------------------

// A figure: a big number, a note beside it, a small label under it.
void(vector p, vector sz, string big, string note, string small, float tsz, float hint, vector col) UK_Tile =
{
	local float bw;

	sui_roundbox(p, sz, ceil(hint * 0.6), SUI_THEME_WELL, 1);
	Font_Set(ui_font_mono);
	sui_text([p_x + hint, p_y + ceil(hint * 0.7)], [tsz, tsz], big, col, 1, 0);
	bw = stringwidth(big, TRUE, [tsz, tsz]);
	Font_Set(ui_font_ui);
	if (note != "")
		sui_text([p_x + hint * 1.6 + bw, p_y + ceil(hint * 0.7) + tsz - hint - 1], [hint, hint],
		         UK_Fit(note, sz_x - hint * 2.6 - bw, hint), SUI_THEME_MUTED, 1, 0);
	sui_text([p_x + hint, p_y + sz_y - hint - ceil(hint * 0.6)], [hint, hint], small, SUI_THEME_MUTED, 1, 0);
};

// What a list says instead of rows: a line, and a dimmer one under it.
void(vector p, float w, float tsz, string line, string sub, vector col) UK_Empty =
{
	sui_text(p, [tsz, tsz], UK_Fit(line, w, tsz), col, 1, 0);
	if (sub != "")
		sui_text(p + [0, ceil(tsz * 1.6)], [tsz, tsz], UK_Fit(sub, w, tsz), SUI_THEME_DIM, 0.7, 0);
};

// ---- the window template -------------------------------------------------------
// A modal panel: the screen dimmed, an opaque panel (glass off while it draws), a title and an
// optional subtitle; its frame stays pushed until UK_WindowEnd. Content starts at [uk_pad, UK_WindowTop()].
float uk_win_glass;
vector uk_win_sz;

void(vector scr, vector p, vector sz, string title, vector tcol) UK_WindowBegin =
{
	uk_win_glass = sui_style_glass;
	sui_style_glass = FALSE;
	uk_win_sz = sz;
	sui_fill('0 0 0', scr, '0 0 0', 0.55, 0);
	sui_style_panel(p, sz, uk_rad, 0.98);
	sui_push_frame(p, sz);
	if (title != "")
		UK_Text([uk_pad, uk_pad], uk_tt, title, tcol, 1);
};

float() UK_WindowTop = { return uk_pad + uk_tt + ceil(uk_pad * 0.75); };

void() UK_WindowEnd =
{
	sui_pop_frame();
	sui_style_glass = uk_win_glass;
};
