/*
  m_textsel.qc -- P2473: select and copy a menu chat's history by the in-game chat's rules (cl_chat.qc
  Chat_Press / Chat_Copy, which keeps its own copy keyed by ring slot). One selection, in TS_MC (m_chat.qc)
  or TS_MT (m_tournament.qc). A panel calls TS_Begin over its history's visible box, TS_Row before each
  row's text (it draws the highlight) and TS_End after its chat field. A selection end is (message, byte
  offset into the message's text as drawn, ^ doubled), so it never splits a ^^ or a UTF-8 sequence.
*/

#define TS_MC       0
#define TS_MT       1
#define TS_PANELS   2
#define TS_ROWS     128         // rows a panel registers a draw
#define TS_RF       8           // per row: message, offset, x, y, height, size x, size y, font
#define TS_MULTI    0.35        // s between the clicks of a double or triple click (CHAT_MULTI)
#define TS_WRAP_MAX 64          // rows a wrapped message keeps; the last holds the rest

var float ts_pn = -1;           // the panel the selection is in, -1 none
float  ts_on;
float  ts_am, ts_ao, ts_bm, ts_bo;      // where the drag began, where it is now
float  ts_m0, ts_o0, ts_m1, ts_o1;      // ...in reading order (TS_SelNorm)
float  ts_held;                 // pn + 1 while a mouse press on that panel's history is held
float  ts_press_n;              // mouse1 presses the menu has had (Menu_InputEvent)
float  ts_pseen[TS_PANELS];     // ...as each panel's TS_End last saw them
float  ts_drag;                 // pn + 1 while that press stretches the selection
float  ts_clk_t, ts_clk_n;
vector ts_clk_p;
float  ts_hm, ts_ho;            // TS_Hit's answer
float  ts_t;                    // the last TS_End, for the edge scroll
string ts_copied;               // the last copy (ui_menu_probe)
var float ts_copied_t = -100;
float  ts_copied_pn;
float  *ts_r;                   // [(pn * TS_ROWS + k) * TS_RF + field], memalloc'd
var float ts_rt = -1;           // strbuf: each registered row's text
float  ts_n[TS_PANELS];
vector ts_b0[TS_PANELS], ts_b1[TS_PANELS];  // the history's box on screen
float  ts_po[TS_WRAP_MAX + 1];  // TS_Parse's answer
float  ts_po_n;

void() TS_Clear = { ts_on = FALSE; ts_drag = 0; };

// The unit after byte i: a doubled caret is one character, as is a UTF-8 sequence.
float(string s, float i) TS_Next =
{
	if (str2chr(s, i) == '^')
	if (str2chr(s, i + 1) == '^')
		return i + 2;
	return UI_Utf8Next(s, i);
};

float(string s, float i) TS_WordStart =
{
	while (i > 0 && str2chr(s, i - 1) != 32)
		i = i - 1;
	return i;
};

float(string s, float i) TS_WordEnd =
{
	local float n;

	n = strlen(s);
	while (i < n && str2chr(s, i) != 32)
		i = i + 1;
	return i;
};

// s's row starts in rows w wide (the first w0), each ending after a space where one fits; a word wider
// than a row is cut between characters. The font must be set. -> "base a+base b+base ...".
string(string s, float base, float w0, float w, vector sz) TS_Wrap =
{
	local float n, a, b, sp, e, f, rows, ww;
	local string out;

	n = strlen(s);
	a = 0;
	ww = w0;
	out = ftos(base);
	for (rows = 1; a < n && rows < TS_WRAP_MAX; rows = rows + 1)
	{
		if (stringwidth(substring(s, a, n - a), TRUE, sz) <= ww)
			break;
		b = -1;
		for (sp = strstrofs(s, " ", a + 1); sp > a; sp = strstrofs(s, " ", sp + 1))
		{
			if (stringwidth(substring(s, a, sp - a), TRUE, sz) > ww)
				break;
			b = sp + 1;
		}
		if (b <= a)
		{
			e = TS_Next(s, a);
			for (f = TS_Next(s, e); e < n; f = TS_Next(s, e))
			{
				if (stringwidth(substring(s, a, f - a), TRUE, sz) > ww)
					break;
				e = f;
			}
			b = e;
		}
		if (b >= n)
			break;
		out = strcat(out, " ", ftos(b + base));
		a = b;
		ww = w;
	}
	return out;
};

// A row as drawn: the space it broke after is not shown (a fit check would cut it with "..").
string(string s) TS_Trim =
{
	local float n;

	n = strlen(s);
	while (n > 0 && str2chr(s, n - 1) == 32)
		n = n - 1;
	return substring(s, 0, n);
};

// The numbers of a TS_Wrap answer (or any "a b c") into ts_po. -> how many. Touches no argv.
float(string s) TS_Parse =
{
	local float a, e, n;

	n = 0;
	a = 0;
	while (a < strlen(s) && n <= TS_WRAP_MAX)
	{
		e = strstrofs(s, " ", a);
		if (e < 0)
			e = strlen(s);
		ts_po[n] = stof(substring(s, a, e - a));
		n = n + 1;
		a = e + 1;
	}
	ts_po_n = n;
	return n;
};

// The two ends in reading order into ts_m0/o0, ts_m1/o1.  -> something is selected.
float() TS_SelNorm =
{
	if (ts_pn < 0 || !ts_on)
		return FALSE;
	if (ts_am < ts_bm || (ts_am == ts_bm && ts_ao <= ts_bo))
	{
		ts_m0 = ts_am; ts_o0 = ts_ao;
		ts_m1 = ts_bm; ts_o1 = ts_bo;
	}
	else
	{
		ts_m0 = ts_bm; ts_o0 = ts_bo;
		ts_m1 = ts_am; ts_o1 = ts_ao;
	}
	return (ts_m0 != ts_m1 || ts_o0 != ts_o1);
};

float(float pn) TS_Owns = { return (ts_pn == pn && TS_SelNorm()); };

// The history's box, `pos`/`size` in the frame's coordinates (the visible part of a scroll view),
// and sui's element over it, under the rows' own elements (the speaker's profile link).
void(float pn, string id, vector pos, vector size) TS_Begin =
{
	if (!ts_r)
		ts_r = memalloc(sizeof(float) * TS_PANELS * TS_ROWS * TS_RF);
	if (ts_rt < 0)
		ts_rt = buf_create();
	ts_n[pn] = 0;
	sui_action_element(pos, size, id, sui_noop, TRUE);
	sui_transform_box(pos, size);
	ts_b0[pn] = pos;
	ts_b1[pn] = pos + size;
};

// The pen x of byte i of row text t, in the row's font.
float(string t, float i, vector sz, float df) TS_PenX =
{
	local float keep, x;

	keep = drawfont;
	drawfont = df;
	x = Font_PenX(t, i, TRUE, sz);
	drawfont = keep;
	return x;
};

// A row about to be drawn: message m's text from byte o is t (as drawn), its text's left edge and its
// highlight band's top at pos (frame coordinates), the band h tall, the text drawn sz in font df.
// Draws the selection behind it; call before the row's text.
void(float pn, float m, float o, string t, vector pos, float h, vector sz, float df) TS_Row =
{
	local float k, i, lo, hi, e, x0, x1;
	local vector p, b0, b1;

	p = pos;
	sui_transform_point(p);
	b0 = ts_b0[pn];
	b1 = ts_b1[pn];
	if (p_y + h <= b0_y || p_y >= b1_y)
		return;                         // outside the box: neither hit nor drawn
	k = ts_n[pn];
	if (ts_r)
	if (k < TS_ROWS)
	{
		i = (pn * TS_ROWS + k) * TS_RF;
		ts_r[i] = m; ts_r[i + 1] = o; ts_r[i + 2] = p_x; ts_r[i + 3] = p_y;
		ts_r[i + 4] = h; ts_r[i + 5] = sz_x; ts_r[i + 6] = sz_y; ts_r[i + 7] = df;
		bufstr_set(ts_rt, pn * TS_ROWS + k, t);
		ts_n[pn] = k + 1;
	}
	if (!TS_Owns(pn))
		return;
	if (m < ts_m0 || m > ts_m1)
		return;
	lo = (m == ts_m0) ? ts_o0 : 0;
	hi = (m == ts_m1) ? ts_o1 : 1000000;
	e = o + strlen(t);
	if (hi <= o || lo >= e)
		return;
	x0 = TS_PenX(t, max(lo, o) - o, sz, df);
	x1 = TS_PenX(t, min(hi, e) - o, sz, df);
	if (x1 > x0)
		sui_fill([pos_x + x0, pos_y], [x1 - x0, h], SUI_THEME_SELECTED, 1, 0);
};

// The byte of row text t nearest pixel px from its start.
float(string t, float px, vector sz, float df) TS_RowHit =
{
	local float i, j, n, w, pw, keep;

	keep = drawfont;
	drawfont = df;
	n = strlen(t);
	i = 0;
	pw = 0;
	while (i < n)
	{
		j = TS_Next(t, i);
		w = Font_PenX(t, j, TRUE, sz);
		if (px < (pw + w) * 0.5)
			break;
		pw = w;
		i = j;
	}
	drawfont = keep;
	return i;
};

// The text under screen point pt into ts_hm / ts_ho, clamped to the box and the rows drawn. -> any are.
float(float pn, vector pt) TS_Hit =
{
	local float n, k, j, i, y;
	local vector b0, b1;
	local string t;

	n = ts_n[pn];
	if (n <= 0 || !ts_r)
		return FALSE;
	b0 = ts_b0[pn];
	b1 = ts_b1[pn];
	y = bound(b0_y, pt_y, b1_y - 0.01);
	k = 0;
	for (j = 1; j < n; j = j + 1)       // the last row whose band starts at or above y
		if (ts_r[(pn * TS_ROWS + j) * TS_RF + 3] <= y)
			k = j;
	i = (pn * TS_ROWS + k) * TS_RF;
	t = bufstr_get(ts_rt, pn * TS_ROWS + k);
	ts_hm = ts_r[i];
	if (y < ts_r[i + 3])
		ts_ho = ts_r[i + 1];
	else if (y >= ts_r[i + 3] + ts_r[i + 4])    // the gap under a row: its end
		ts_ho = ts_r[i + 1] + strlen(t);
	else
		ts_ho = ts_r[i + 1] + TS_RowHit(t, pt_x - ts_r[i + 2], [ts_r[i + 5], ts_r[i + 6]], ts_r[i + 7]);
	return TRUE;
};

// Mouse1 down on the history at pt: a selection from there, a word on a double click, the message on a triple.
void(float pn, vector pt, string(float m) msg) TS_Press =
{
	local string p;

	if (time - ts_clk_t < TS_MULTI && vlen(pt - ts_clk_p) < 6)
		ts_clk_n = ts_clk_n + 1;
	else
		ts_clk_n = 1;
	ts_clk_t = time;
	ts_clk_p = pt;
	ts_drag = 0;
	if (!TS_Hit(pn, pt))
	{
		ts_on = FALSE;
		return;
	}
	if (ts_clk_n == 1)
	{
		if (!(_sui_mods & SUI_MOD_SHIFT) || !TS_Owns(pn))
		{
			ts_am = ts_hm;
			ts_ao = ts_ho;
		}
		ts_drag = pn + 1;
	}
	else
	{
		p = msg(ts_hm);
		ts_am = ts_hm;
		ts_ao = (ts_clk_n == 2) ? TS_WordStart(p, ts_ho) : 0;
		ts_ho = (ts_clk_n == 2) ? TS_WordEnd(p, ts_ho) : strlen(p);
	}
	ts_bm = ts_hm;
	ts_bo = ts_ho;
	ts_pn = pn;
	ts_on = TRUE;
};

// The selected history as text, one line per message, the ^^ undone.
string(string(float m) msg) TS_SelText =
{
	local float m, a, b;
	local string out, p;

	if (!TS_SelNorm())
		return "";
	out = "";
	for (m = ts_m0; m <= ts_m1 && m < ts_m0 + 1000; m = m + 1)
	{
		p = msg(m);
		a = (m == ts_m0) ? bound(0, ts_o0, strlen(p)) : 0;
		b = (m == ts_m1) ? bound(a, ts_o1, strlen(p)) : strlen(p);
		p = substring(p, a, b - a);
		out = (m == ts_m0) ? p : strcat(out, "\n", p);
	}
	return strreplace("^^", "^", out);
};

void(float pn, string s) TS_Clip =
{
	if (s == "" || !checkbuiltin(clipboard_set))
		return;
	clipboard_set(0, s);
	if (ts_copied != "")
		strunzone(ts_copied);
	ts_copied = strzone(s);
	ts_copied_t = time;
	ts_copied_pn = pn;
};

/*
  After the panel's history and its chat field (fid, holding ftext with its caret at fcur) have drawn:
  the mouse on the history (sui's element `id`, over scroll view `sid`), the copy keys, and the "Copied"
  chip. -> pixels to scroll: PgUp/PgDn a `page`, and a drag held past the box's top or bottom.
*/
float(float pn, string id, string sid, string(float m) msg, float page, string fid, string ftext, float fcur) TS_End =
{
	local float held, clicked, fsel, over, scroll, dt, d, c, s, k0, ctrl, a, w, h;
	local vector o, p, b0, b1;

	held = (sui_is_held(id) && _sui_hold_mouse);
	clicked = (sui_is_clicked(id) && _sui_hold_mouse);
	if (held)
	{
		if (ts_held != pn + 1)
		{
			ts_held = pn + 1;
			TS_Press(pn, _cursor_click, msg);
		}
		if (ts_drag == pn + 1)
		if (TS_Hit(pn, _cursor_position))
		{
			ts_bm = ts_hm;
			ts_bo = ts_ho;
		}
	}
	else if (ts_held == pn + 1)
	{
		if (ts_drag == pn + 1)
		if (ts_am == ts_bm && ts_ao == ts_bo)
			ts_on = FALSE;              // a click, not a drag
		ts_held = ts_drag = 0;
	}
	else if (clicked)                   // pressed and let go between two draws
	{
		TS_Press(pn, _cursor_click, msg);
		if (ts_drag == pn + 1)
		if (ts_am == ts_bm && ts_ao == ts_bo)
			ts_on = FALSE;
		ts_drag = 0;
	}
	// A press beside the history lets its selection go, and so does one in the field (Chat_Press). By count:
	// a tap between two draws is never seen held, and one on bare panel hits no element at all.
	if (ts_press_n != ts_pseen[pn])
	{
		ts_pseen[pn] = ts_press_n;
		if (ts_pn == pn)
		if (sui_hold_index(id) < 0 && sui_hold_index(sid) < 0)
		if (sui_release_index(id) < 0 && sui_release_index(sid) < 0)
			ts_on = FALSE;
	}
	fsel = FALSE;
	if (sui_text_has_focus(fid))
	if (_sui_sel_id == fid && _sui_sel_anchor >= 0 && _sui_sel_anchor != fcur)
		fsel = TRUE;
	if (fsel && ts_pn == pn)
		ts_on = FALSE;                  // one selection at a time

	b0 = ts_b0[pn];
	b1 = ts_b1[pn];
	scroll = 0;
	dt = bound(0, time - ts_t, 0.1);
	ts_t = time;
	if (held)
	if (ts_drag == pn + 1)
	{
		d = 0;
		if (_cursor_position_y < b0_y) d = _cursor_position_y - b0_y;
		if (_cursor_position_y > b1_y) d = _cursor_position_y - b1_y;
		scroll = bound(120, fabs(d) * 10, 1500) * dt;
		if (d < 0) scroll = -scroll;
		if (!d) scroll = 0;
	}

	// The keys, read without using them up: the field after or the scroll view before may want them too.
	over = (_cursor_position_x >= b0_x && _cursor_position_x < b1_x
	        && _cursor_position_y >= b0_y && _cursor_position_y < b1_y);
	k0 = _input_index;
	c = s = 0;
	sui_reread_input();
	while (sui_get_input(c, s))
	{
		ctrl = ((_sui_in_mods & SUI_MOD_CTRL) && !(_sui_in_mods & SUI_MOD_ALT));
		a = 0;
		if (s == K_MOUSE2 && (over || sui_text_has_focus(fid)))
			a = 2;                      // as ent_view's mouse2 copies
		if (!(_sui_in_mods & SUI_MOD_ALT))
		if (c == 3 || (c == 0 && ctrl && s == 'c'))
			a = 1;
		if (s == K_INS && ctrl)
			a = 1;
		if (a == 2 && fsel)
			TS_Clip(pn, substring(ftext, min(_sui_sel_anchor, fcur), fabs(_sui_sel_anchor - fcur)));
		else if (a && !fsel && TS_Owns(pn))
			TS_Clip(pn, TS_SelText(msg));   // a field's Ctrl+C is sui's own (sui_handle_text_input)
		if (s == K_PGUP || s == K_PGDN)
		if (over || sui_text_has_focus(fid))
			scroll = scroll + ((s == K_PGUP) ? -page : page);
	}
	_input_index = k0;

	// cl_chat.qc's chip: "Copied", at the box's top right, for 1.5 s.
	if (ts_copied_pn == pn && time - ts_copied_t < 1.5)
	{
		o = '0 0 0';
		sui_transform_point(o);
		a = min(1, (1.5 - (time - ts_copied_t)) / 0.4);
		w = ceil(UK_TextW("Copied", 12) + 14);
		h = 20;
		p = [b1_x - w - 6, b0_y + 4] - o;
		UK_Fill(p, [w, h], UK_ControlRadius(h), SUI_THEME_GOOD_BG, a);
		UK_Label(p, [w, h], "Copied", 12, SUI_THEME_GOOD, a);
	}
	return scroll;
};

void() TS_Probe =
{
	print(sprintf("text_select: panel %g on %g from %g:%g to %g:%g\n", ts_pn, TS_SelNorm(), ts_m0, ts_o0, ts_m1, ts_o1));
	print(sprintf("text_select: rows %g/%g held %g drag %g\n", ts_n[TS_MC], ts_n[TS_MT], ts_held, ts_drag));
	print(sprintf("text_select: copied %.2f s ago %S\n", time - ts_copied_t, ts_copied));
};
