/* P2801: the trick browser. One scrolling list of the whole catalogue in tier order, a search box, buttons
   that jump to a tier. The server answers a search with its size and the count of each tier, so the list
   has its full height at once; rows are asked for as they come into view and kept (sv_trickmenu.qc). */
#define TRB_MAX 8192
#define TRB_WIN 24                  // TR_WINDOW
#define TRB_COLS 8                  // id, tier, steps, cap, best, fav, state
#define TRB_ASKED 1                 // kept from before: drawn, and asked for again
#define TRB_FRESH 2
#define TRB_QMAX 32
float trb_seq, trb_total, trb_filter, trb_got;      // trb_got: the search trb_seq has been answered
float trb_group[11], trb_done[10];                  // first row of each tier, trb_group[10] = trb_total
float *trb_row;
strbuf trb_names, trb_by;
string trb_q, trb_asked;                            // the box, and the search last sent
float trb_caret, trb_focus, trb_typed;              // trb_typed: when the box last changed, 0 = sent
float trb_wait, trb_waitlast, trb_next, trb_retry;  // a window under way, its last row; the next may go at
float trb_y, trb_to, trb_view, trb_rowh, trb_headh; // scroll now and where it is going, in pixels
float trb_sel, trb_key, trb_jump, trb_keep;         // trb_key: the selection was made with the keyboard
float trb_openat, trb_wheelat, trb_wheel, trb_favat;
vector trb_boxp, trb_boxs;                          // the search box, for a press beside it
float trb_took[12];                                 // keys whose press was ours: so are their repeats and release

float(float t) TrList_Count = { return trb_group[t + 1] - trb_group[t]; };

// The number of tier headings above tier t's own.
float(float t) TrList_Heads =
{
	local float i, n;
	n = 0;
	for (i = 1; i < t; ++i) if (TrList_Count(i)) ++n;
	return n;
};

float(float t) TrList_TierY = { return TrList_Heads(t) * trb_headh + trb_group[t] * trb_rowh; };
float() TrList_Height = { return TrList_Heads(10) * trb_headh + trb_total * trb_rowh; };

float(float i) TrList_TierOf =
{
	local float t;
	for (t = 1; t < 9; ++t) if (i < trb_group[t + 1]) return t;
	return 9;
};

float(float i) TrList_RowY = { return TrList_TierY(TrList_TierOf(i)) + trb_headh + (i - trb_group[TrList_TierOf(i)]) * trb_rowh; };

// The tier whose rows are at height y, and the row there.
float(float y) TrList_TierAt =
{
	local float t, best;
	best = 0;
	for (t = 1; t <= 9; ++t)
	{
		if (!TrList_Count(t)) continue;
		if (best) if (TrList_TierY(t) > y) break;
		best = t;
	}
	return best;
};

float(float y) TrList_RowAt =
{
	local float t;
	t = TrList_TierAt(y);
	if (!t) return 0;
	return bound(trb_group[t], trb_group[t] + floor((y - TrList_TierY(t) - trb_headh) / trb_rowh), trb_group[t + 1] - 1);
};

void() TrList_Forget =
{
	local float i;
	trb_total = trb_got = 0;
	for (i = 0; i < 11; ++i) trb_group[i] = 0;
	if (trb_row) memfill8((__variant *)trb_row, 0i, (int)(TRB_MAX * TRB_COLS * 4));
};

// The box as the server takes it: words of a-z and 0-9 joined by single dashes, or "-" for none.
string() TrList_Words =
{
	local string s, out;
	local float i, c, gap;
	s = strtolower(trb_q); out = ""; gap = FALSE;
	for (i = 0; i < strlen(s); ++i)
	{
		c = str2chr(s, i);
		if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9'))
		{
			if (gap) if (strlen(out)) out = strcat(out, "-");
			out = strcat(out, chr2str(c)); gap = FALSE;
		}
		else gap = TRUE;
	}
	return strlen(out) ? out : "-";
};

// Ask for the list. `keep`: the same search again (reopened), so what is held stays up until its answer.
void(float keep) TrList_Ask =
{
	local float i;
	trb_seq = trb_seq ? (trb_seq % 999999) + 1 : 1 + floor(random() * 900000);
	trb_typed = 0; trb_got = FALSE; trb_keep = keep;
	if (trb_asked != "") strunzone(trb_asked);
	trb_asked = strzone(TrList_Words());
	if (keep) for (i = 0; i < trb_total; ++i) if (trb_row[i * TRB_COLS + 6]) trb_row[i * TRB_COLS + 6] = TRB_ASKED;
	localcmd(sprintf("cmd trlist %.0f %.0f %.0f %s\n", trb_seq, keep ? min(TrList_RowAt(trb_to), max(0, trb_total - 1)) : 0, trb_filter, trb_asked));
	trb_wait = TRUE; trb_waitlast = -1; trb_retry = cltime + 0.8; trb_next = cltime + 0.14;
};

void(string text) TrList_SetText =
{
	if (trb_q != "") strunzone(trb_q);
	trb_q = strzone(substring(text, 0, TRB_QMAX));
	trb_caret = strlen(trb_q);
};

void(float f) TrList_Filter =
{
	trb_filter = f; trb_sel = trb_key = trb_jump = 0;
	TrList_Ask(FALSE);
};

void() TrList_Clear =
{
	if (trb_q == "") return;
	TrList_SetText(""); trb_sel = trb_key = 0;
	TrList_Ask(FALSE);
};

// `what`: all, mine, unbeaten, fav, t1 to t9, or words to look for; "" opens it as it was left.
void(string what) TrList_Open =
{
	local float f, was;
	if (!trb_row)
	{
		trb_row = (float *)memalloc(TRB_MAX * TRB_COLS * 4);
		if (!trb_row) return;
		trb_names = buf_create(); trb_by = buf_create();
		TrList_Forget();
	}
	if (tl_watch || tl_hold || TrickUI_Busy()) return;
	if (tl_want) TrPlay_Stop();
	was = trui_open;
	tl_board = FALSE; trui_open = TRUE; trb_focus = FALSE;
	if (!was) { trb_openat = cltime; sui_reset_actions(); }
	UI_CursorClaim(UIC_TRICKS);
	if (what == "") { TrList_Ask(trb_total > 0); return; }
	f = -1; trb_jump = 0;
	if (!strcmp(what, "all")) f = 0;
	else if (!strcmp(what, "mine")) f = 1;
	else if (!strcmp(what, "unbeaten")) f = 2;
	else if (!strcmp(what, "fav")) f = 3;
	else if (strlen(what) == 2 && str2chr(what, 0) == 't' && str2chr(what, 1) >= '1' && str2chr(what, 1) <= '9') { f = 0; trb_jump = str2chr(what, 1) - '0'; }
	TrList_SetText(f < 0 ? strreplace("-", " ", what) : "");
	trb_filter = max(0, f); trb_sel = 0; trb_key = (f < 0);
	TrList_Ask(FALSE);
};

// wos_trlist seq rows, then for each tier how many are listed and how many the player has finished.
void(float argc) TrList_Header =
{
	local float i, n, same, c;
	if (argc != 21 || !trb_row || !TrickUI_Uint(1, trb_seq, trb_seq) || !TrickUI_Uint(2, 0, TRB_MAX)) return;
	n = 0;
	for (i = 1; i <= 9; ++i)
	{
		if (!TrickUI_Uint(1 + i * 2, 0, TRB_MAX) || !TrickUI_Uint(2 + i * 2, 0, TRB_MAX)) return;
		n += stof(argv(1 + i * 2));
	}
	if (n != stof(argv(2))) return;
	same = (trb_keep && n == trb_total);
	for (i = 1; i <= 9; ++i) if (stof(argv(1 + i * 2)) != TrList_Count(i)) same = FALSE;
	if (!same) TrList_Forget();
	trb_total = n; trb_got = TRUE; c = 0;
	for (i = 1; i <= 9; ++i)
	{
		trb_group[i] = c; c += stof(argv(1 + i * 2)); trb_done[i] = stof(argv(2 + i * 2));
	}
	trb_group[10] = c;
	if (!trb_keep) { trb_to = trb_y = 0; trb_sel = 0; }
	if (trb_jump) { trb_to = trb_y = TrList_TierY(trb_jump); trb_jump = 0; }
	if (!n) trb_wait = FALSE;
};

void() TrList_Row =
{
	local float i;
	local float *r;
	if (!trb_row || !trb_got || !TrickUI_Uint(1, trb_seq, trb_seq) || !trb_total) return;
	if (!TrickUI_Uint(2, 0, trb_total - 1) || !TrickUI_Uint(3, 1, 999999) || !TrickUI_Uint(4, 0, 99) || !TrickUI_Uint(5, 1, 9999) ||
	    !TrickUI_CapOK(6) || !TrickUI_Uint(7, 0, 16777215) || !TrickUI_Uint(8, 0, 1) || !TrickUI_Token(argv(9), FALSE) || !TrickUI_Token(argv(10), FALSE)) return;
	i = stof(argv(2)); r = &trb_row[i * TRB_COLS];
	r[0] = stof(argv(3)); r[1] = stof(argv(4)); r[2] = stof(argv(5)); r[3] = stof(argv(6));
	r[4] = stof(argv(7)); r[5] = stof(argv(8)); r[6] = TRB_FRESH;
	bufstr_set(trb_names, i, strreplace("_", " ", argv(9)));
	bufstr_set(trb_by, i, strreplace("_", " ", argv(10)));
	if (i == trb_waitlast || i == trb_total - 1) trb_wait = FALSE;
	else if (trb_waitlast < 0) trb_waitlast = min(trb_total, i + TRB_WIN) - 1;      // the search's own first window
};

// The first row in [a, b] still to be had, or -1.
float(float a, float b) TrList_Missing =
{
	local float i;
	a = max(0, a); b = min(b, trb_total - 1);
	for (i = a; i <= b; ++i) if (trb_row[i * TRB_COLS + 6] != TRB_FRESH) return i;
	return -1;
};

// One window at a time: where the list is going first, then what is passing, then a screen either side.
void() TrList_Fetch =
{
	local float first, a, n;
	if (trb_typed) if (cltime - trb_typed > 0.16) { trb_sel = 0; trb_key = (trb_q != ""); TrList_Ask(FALSE); return; }
	if (trb_wait) { if (cltime < trb_retry) return; trb_wait = FALSE; }
	if (cltime < trb_next) return;
	if (!trb_got) { TrList_Ask(trb_keep); return; }
	if (!trb_total) return;
	n = ceil(trb_view / trb_rowh);
	a = TrList_RowAt(trb_to);
	first = TrList_Missing(a, a + n);
	if (first < 0) first = TrList_Missing(TrList_RowAt(trb_y), TrList_RowAt(trb_y) + n);
	if (first < 0) first = TrList_Missing(a + n, a + n * 2);
	if (first < 0) if (TrList_Missing(a - n, a) >= 0) first = max(0, a - n);
	if (first < 0) return;
	trb_wait = TRUE; trb_waitlast = min(trb_total, first + TRB_WIN) - 1;
	trb_retry = cltime + 0.7; trb_next = cltime + 0.07;
	localcmd(sprintf("cmd trlist %.0f %.0f %.0f %s\n", trb_seq, first, trb_filter, trb_asked));
};

void(float y) TrList_Scroll = { trb_to = bound(0, y, max(0, TrList_Height() - trb_view)); };

// A far jump starts a screen short of it: the flight is as long whichever tier it is to.
void(float y) TrList_Fly =
{
	TrList_Scroll(y);
	if (fabs(trb_to - trb_y) > trb_view * 1.6) trb_y = trb_to + (trb_y < trb_to ? -1.2 : 1.2) * trb_view;
};

void(float i) TrList_Select =
{
	local float y;
	if (!trb_total) return;
	trb_sel = bound(0, i, trb_total - 1); trb_key = TRUE;
	y = TrList_RowY(trb_sel);
	if (y - trb_headh < trb_to) y -= trb_headh;
	else if (y + trb_rowh > trb_to + trb_view) y += trb_rowh - trb_view;
	else return;
	if (fabs(y - trb_y) > trb_view * 1.6) TrList_Fly(y); else TrList_Scroll(y);
};

void(float dir) TrList_NextTier =
{
	local float t;
	t = TrList_TierAt(trb_to);
	if (dir < 0) if (trb_to > TrList_TierY(t) + 1) { TrList_Fly(TrList_TierY(t)); return; }
	for (t += dir; t >= 1 && t <= 9; t += dir)
		if (TrList_Count(t)) { TrList_Fly(TrList_TierY(t)); return; }
};

void(float i) TrList_Pick =
{
	if (i < 0 || i >= trb_total || trb_typed || !trb_got) return;
	if (!trb_row[i * TRB_COLS + 6]) return;
	localcmd(sprintf("cmd trpick %.0f\n", trb_row[i * TRB_COLS]));
	TrickUI_Close();
};

void(float i) TrList_Favourite =
{
	local float *r;
	if (i < 0 || i >= trb_total || cltime < trb_favat) return;
	r = &trb_row[i * TRB_COLS];
	if (!r[6]) return;
	trb_favat = cltime + 0.45;                  // the server's own limit is 0.35
	r[5] = !r[5]; r[6] = TRB_ASKED;             // at once, then as the server has it
	trb_next = max(trb_next, cltime + 0.1);
	localcmd(sprintf("cmd trfav %.0f\n", r[0]));
};

// ---- keys

void(float key) TrList_Took =
{
	local float i;
	for (i = 0; i < 12; ++i) if (trb_took[i] == key) return;
	for (i = 0; i < 12; ++i) if (!trb_took[i]) { trb_took[i] = key; return; }
};

float(float key) TrList_Owns =
{
	local float i;
	if (!key) return FALSE;
	for (i = 0; i < 12; ++i) if (trb_took[i] == key) return TRUE;
	return FALSE;
};

void(float key) TrList_Let =
{
	local float i;
	for (i = 0; i < 12; ++i) if (trb_took[i] == key) trb_took[i] = 0;
};

void() TrList_LetAll =
{
	local float i;
	for (i = 0; i < 12; ++i) trb_took[i] = 0;
};

void(float ev, float key, float ch) TrList_Type =
{
	local string was;
	was = trb_q;
	sui_text_event(ev, key, ch, "trb_box", trb_q, trb_caret);
	if (!strcmp(trb_q, was)) { trb_q = was; return; }
	if (strlen(trb_q) > TRB_QMAX) { trb_q = substring(trb_q, 0, TRB_QMAX); trb_caret = min(trb_caret, TRB_QMAX); }
	trb_q = strzone(trb_q); if (was != "") strunzone(was);
	trb_typed = cltime;
};

float(float c) TrickUI_Paste =
{
	if (!trui_open || tl_board || !trb_focus) return FALSE;
	TrList_Type(IE_KEYDOWN, 0, c);
	return TRUE;
};

// The key that opens this closes it, so it is not the first letter of a search.
float(float key) TrList_IsOpener =
{
	local string b;
	b = getkeybind(key);
	return strstrofs(b, "+stagewheel", 0) >= 0 || !strcmp(b, "tricks");
};

float(float key, float ch) TrList_Key =
{
	local float page, plain;
	page = max(1, floor(trb_view / trb_rowh) - 2);
	plain = (ch > 32 && ch < 127);
	if (key == K_ESCAPE) { if (trb_q != "") TrList_Clear(); else TrickUI_Close(); }
	else if (key == K_ENTER || key == K_KP_ENTER) { if (!chat_rep) if (trb_key) TrList_Pick(trb_sel); }
	else if (key == K_TAB) { if (!chat_rep) TrList_Filter((trb_filter + 1) % 4); }
	else if (key == K_UPARROW || key == K_DOWNARROW)
		TrList_Select(trb_key ? trb_sel + (key == K_UPARROW ? -1 : 1) : TrList_RowAt(trb_to + (trb_to > 0 ? trb_headh : 0)));
	else if (key == K_PGUP || key == K_PGDN) { TrList_Fly(trb_to + (key == K_PGUP ? -page : page) * trb_rowh); trb_key = FALSE; }
	else if (trb_focus)
	{
		if (key == K_HOME || key == K_END || key == K_LEFTARROW || key == K_RIGHTARROW || key == K_BACKSPACE || key == K_DEL ||
		    key == K_LSHIFT || key == K_RSHIFT || key == K_LCTRL || key == K_RCTRL || key == K_INS || ch >= 32) TrList_Type(IE_KEYDOWN, key, ch);
		else return FALSE;
	}
	else if (key == K_HOME || key == K_END) { TrList_Fly(key == K_HOME ? 0 : TrList_Height()); trb_key = FALSE; }
	else if (key == K_LEFTARROW || key == K_RIGHTARROW) TrList_NextTier(key == K_LEFTARROW ? -1 : 1);
	else if (key == K_BACKSPACE && trb_q != "") { trb_focus = TRUE; TrList_Type(IE_KEYDOWN, key, ch); }
	else if (ch == '/') { trb_focus = TRUE; trb_caret = strlen(trb_q); }    // into the box, for a word that starts with the opener
	else if (plain && !TrList_IsOpener(key)) { trb_focus = TRUE; trb_caret = strlen(trb_q); TrList_Type(IE_KEYDOWN, key, ch); }
	else return FALSE;
	return TRUE;
};

float(float key) TrBoard_Key =
{
	if (key == K_ESCAPE) TrickUI_Close();
	else if (key == K_TAB) TrUI_Standings(tl_sort == 2 ? 0 : tl_sort + 1, 1);
	else if (key == K_LEFTARROW || key == K_RIGHTARROW) TrUI_Turn(key == K_LEFTARROW ? -1 : 1);
	else if (key == K_BACKSPACE) TrList_Open("");
	else return FALSE;
	return TRUE;
};

float(float ev, float key, float ch, float dev) TrickUI_Input =
{
	local float mine;
	mine = FALSE;
	if (ev == IE_KEYDOWN || ev == IE_KEYUP)
	{
		mine = TrList_Owns(key);
		if (ev == IE_KEYUP && mine)
		{
			TrList_Let(key);
			if (trui_open) sui_text_event(ev, key, ch, "trb_box", trb_q, trb_caret);    // a modifier let go
			return TRUE;
		}
		// Retain a press's repeats after a pick closes the browser.
		if (ev == IE_KEYDOWN && mine && !trui_open) return TRUE;
	}
	if (tl_watch) return TrPlay_Input(ev, key, ch, dev);
	if (!trui_open || TrickUI_Busy()) return FALSE;
	if (ev == IE_MOUSEABS)
	{
		sui_input_event(ev, key, ch, dev);
		return TRUE;
	}
	if (ev != IE_KEYDOWN && ev != IE_KEYUP) return FALSE;
	if (key == K_MOUSE1)
	{
		if (ev == IE_KEYDOWN)
		{
			_sui_mouse_move(_cursor_position, FALSE);
			if (trb_focus)
			if (_cursor_position_x < trb_boxp_x || _cursor_position_y < trb_boxp_y || _cursor_position_x > trb_boxp_x + trb_boxs_x || _cursor_position_y > trb_boxp_y + trb_boxs_y)
			{
				trb_focus = FALSE; sui_text_unfocus();
			}
		}
		sui_input_event(ev, key, ch, dev);
		return TRUE;
	}
	if (ev != IE_KEYDOWN) return FALSE;
	if (key == K_MOUSE2) { TrickUI_Close(); return TRUE; }
	if (key == K_MWHEELUP || key == K_MWHEELDOWN)
	{
		mine = key == K_MWHEELUP ? -1 : 1;
		if (tl_board) { TrUI_Turn(mine); return TRUE; }
		// A quick spin goes further with each notch.
		trb_wheel = (cltime - trb_wheelat < 0.1) ? min(trb_wheel + 0.3, 4) : 1;
		trb_wheelat = cltime; trb_key = FALSE;
		TrList_Scroll(trb_to + mine * 3 * trb_rowh * trb_wheel);
		return TRUE;
	}
	// A key held since before this opened is still the game's.
	if (chat_rep && !mine) return FALSE;
	if (tl_board) { if (chat_rep) return mine; mine = TrBoard_Key(key); }
	else mine = TrList_Key(key, ch);
	if (mine) TrList_Took(key);
	return mine;
};

// ---- drawing

string(float n) TrList_Thousands =
{
	if (n < 1000) return ftos(n);
	return sprintf("%.0f,%03.0f", floor(n / 1000), n % 1000);
};

// Five points about the middle of a px box.
void(vector at, float px, vector col, float a) TrList_Star =
{
	local float i, t;
	local vector tip, l, r, c;
	c = '0.5 0.53 0';
	for (i = 0; i < 5; ++i)
	{
		t = i * 1.2566371;
		tip = c + [sin(t), -cos(t)] * 0.5;
		l = c + [sin(t - 0.6283185), -cos(t - 0.6283185)] * 0.21;
		r = c + [sin(t + 0.6283185), -cos(t + 0.6283185)] * 0.21;
		UK_Tri(at, px, tip, l, r, col, a);
		UK_Tri(at, px, c, l, r, col, a);
	}
};

// A quiet full-width button with its words on the left and a figure on the right.
float(string id, vector at, vector sz, string label, string figure, float ts, vector mark, float on, float live) TrList_Side =
{
	local float hot, y, x;
	if (live) sui_action_element(at, sz, id, sui_noop);
	hot = (live && sui_is_hovered(id));
	if (on || hot) UK_Fill(at, sz, UK_ControlRadius(sz_y), on ? SUI_THEME_SELECTED : SUI_THEME_HOVER, 1);
	y = at_y + floor((sz_y - Font_Px(ts)) * 0.5);
	x = at_x + floor(ts * 0.8);
	if (mark_x >= 0)
	{
		UK_Fill([x, at_y + floor(sz_y * 0.28)], [max(3, floor(ts * 0.24)), ceil(sz_y * 0.44)], 1, mark, live ? 1 : 0.3);
		x += ts * 0.9;
	}
	UK_Text([x, y], ts, label, on ? SUI_THEME_TEXT : (hot ? SUI_THEME_TEXT : (live ? SUI_THEME_DIM : SUI_THEME_MUTED)), live ? 1 : 0.6);
	if (figure != "") UK_TextR([at_x + sz_x - floor(ts * 0.8), y], ts, figure, on ? SUI_THEME_TEXT : SUI_THEME_MUTED, live ? 1 : 0.6);
	return live && sui_is_released(id);
};

void(float t, float y, float w, float u, float ts, float solid) TrList_Heading =
{
	local float n, ty;
	local string s;
	n = TrList_Count(t);
	if (solid) sui_action_element([0, y], [w, trb_headh], "trb_heading", sui_noop, TRUE);
	UK_Fill([0, y], [w, trb_headh], 0, SUI_THEME_PANEL, 1);
	ty = y + floor((trb_headh - Font_Px(u)) * 0.5);
	UK_Fill([floor(0.5 * u), y + floor(trb_headh * 0.27)], [max(3, floor(0.2 * u)), ceil(trb_headh * 0.46)], 1, UK_TierColour(t), 1);
	s = sprintf("Tier %g", t);
	UK_Text([1.2 * u, ty], u, s, UK_TierColour(t), 1);
	s = strcat(TrList_Thousands(n), n == 1 ? " trick" : " tricks");
	if (!trb_filter && !strcmp(trb_asked, "-")) s = strcat(s, sprintf("    %s finished", TrList_Thousands(trb_done[t])));
	UK_Text([6 * u, y + floor((trb_headh - Font_Px(ts)) * 0.5)], ts, s, SUI_THEME_MUTED, 1);
	UK_Rule([0, y + trb_headh - 1], w);
};

// The list itself, in a clipped frame w wide and trb_view high. -> the row clicked, or -1 less it for its star.
#define TRB_NONE 100000
float(vector at, float w, float u, float ts) TrList_Rows =
{
	local float i, first, last, y, ty, tsy, t, hot, got, off, x, star, next, cur, nw;
	local float *r;
	local string id;
	local vector col;
	got = TRB_NONE;
	sui_push_frame(at, [w, trb_view]);
	sui_clip_to_frame();
	off = rint(trb_y);
	first = TrList_RowAt(trb_y); last = TrList_RowAt(trb_y + trb_view);
	x = w - 3 * u;                      // the figures' right edge; the star after it
	for (i = first; i <= last; ++i)
	{
		y = rint(TrList_RowY(i)) - off;
		if (y > trb_view) break;
		r = &trb_row[i * TRB_COLS];
		ty = y + floor((trb_rowh - Font_Px(u)) * 0.5); tsy = y + floor((trb_rowh - Font_Px(ts)) * 0.5);
		if (!r[6])
		{	// on its way
			hot = 0.35 + 0.2 * sin(cltime * 5 - i * 0.6);
			UK_Fill([1.2 * u, y + trb_rowh * 0.32], [(9 + (i * 7) % 8) * u, trb_rowh * 0.36], 3, SUI_THEME_HOVER, hot);
			UK_Fill([w * 0.55, y + trb_rowh * 0.36], [6 * u, trb_rowh * 0.28], 3, SUI_THEME_HOVER, hot * 0.8);
			continue;
		}
		id = sprintf("trb_row%.0f", i);
		sui_action_element([0, y], [w, trb_rowh], id, sui_noop, TRUE);
		star = sui_is_hovered(strcat(id, "s"));
		hot = (sui_is_hovered(id) || star);
		cur = (trui_state && r[0] == trui_route);
		if (trb_key && i == trb_sel) UK_Box([0, y + 1], [w, trb_rowh - 2], 0.3 * u, SUI_THEME_SELECTED, SUI_THEME_ACCENT, 1);
		else if (hot) UK_Fill([0, y + 1], [w, trb_rowh - 2], 0.3 * u, SUI_THEME_HOVER, 1);
		else if (cur) UK_Fill([0, y + 1], [w, trb_rowh - 2], 0.3 * u, SUI_THEME_SELECTED, 0.7);
		else if (i & 1) UK_Fill([0, y + 1], [w, trb_rowh - 2], 0.3 * u, SUI_THEME_WELL, 0.45);
		UK_Fill([floor(0.5 * u), y + floor(trb_rowh * 0.26)], [max(2, floor(0.14 * u)), ceil(trb_rowh * 0.48)], 1, UK_TierColour(r[1]), hot ? 1 : 0.75);
		nw = w * 0.5 - 1.7 * u;
		if (cur) { UK_TextR([w * 0.5 - 0.6 * u, tsy], ts, "Playing", TRG_GOAL, 1); nw -= UK_TextW("Playing", ts) + 0.6 * u; }
		UK_Text([1.2 * u, ty], u, UK_Fit(bufstr_get(trb_names, i), nw, u), cur ? TRG_GOAL : SUI_THEME_TEXT, 1);
		UK_Text([w * 0.5, tsy], ts, UK_Fit(bufstr_get(trb_by, i), x - 15.4 * u - w * 0.5, ts), SUI_THEME_MUTED, 1);
		UK_TextR([x - 12.2 * u, tsy], ts, ftos(r[2] - 1), SUI_THEME_DIM, 1);
		UK_TextR([x - 7.4 * u, tsy], ts, r[3] >= 0 ? ftos(r[3]) : "none", r[3] >= 0 ? SUI_THEME_DIM : SUI_THEME_MUTED, 1);
		if (r[4]) UK_TextR([x, tsy], ts, Time_MsString((int)r[4]), SUI_THEME_ACCENT, 1);
		else UK_TextR([x, tsy], ts, "-", SUI_THEME_MUTED, 0.7);
		sui_action_element([x + 0.6 * u, y], [2.2 * u, trb_rowh], strcat(id, "s"), sui_noop, TRUE);
		if (r[5]) col = SUI_THEME_WARN; else col = star ? SUI_THEME_TEXT : SUI_THEME_EDGE_HI;
		if (r[5] || hot) TrList_Star([x + 1.7 * u - floor(0.55 * u), y + floor((trb_rowh - 1.1 * u) * 0.5)], 1.1 * u, col, 1);
		if (sui_is_clicked(strcat(id, "s"))) got = -1 - i;
		else if (sui_is_clicked(id)) got = i;
	}
	// Headings over the rows; the one for what is at the top stays there until the next pushes it out.
	cur = TrList_TierAt(trb_y);
	for (t = 9; t > cur; --t)
	{
		if (!TrList_Count(t)) continue;
		y = rint(TrList_TierY(t)) - off;
		if (y < trb_view) TrList_Heading(t, y, w, u, ts, TRUE);
	}
	if (cur)
	{
		next = trb_headh;
		for (t = cur + 1; t <= 9; ++t) if (TrList_Count(t)) { next = rint(TrList_TierY(t)) - off; break; }
		TrList_Heading(cur, min(0, next - trb_headh), w, u, ts, TRUE);
	}
	sui_pop_frame();
	sui_reset_clip();
	return got;
};

// The bar: each tier's share of the list in its colour, and a thumb over it.
void(vector at, float w) TrList_Bar =
{
	local float t, h, all;
	local vector ofs;
	all = TrList_Height();
	if (all <= trb_view) return;
	sui_action_element(at, [w, trb_view], "trb_track", sui_noop, TRUE);
	if (sui_is_clicked("trb_track")) TrList_Fly((_cursor_click_y - at_y) / trb_view * all - trb_view * 0.5);
	for (t = 1; t <= 9; ++t)
	{
		if (!TrList_Count(t)) continue;
		h = (trb_headh + TrList_Count(t) * trb_rowh) / all * trb_view;
		UK_Fill([at_x + floor(w * 0.5) - 1, at_y + TrList_TierY(t) / all * trb_view], [3, max(1, h - 1)], 0, UK_TierColour(t), 0.55);
	}
	ofs = [0, trb_y];
	sui_push_frame(at, [w, trb_view]);
	sui_scrollbar("trb_scroll", [w, trb_view], [w, all], ofs, [0, w]);
	sui_pop_frame();
	if (sui_is_held("trb_scrollvbar")) { TrList_Scroll(ofs_y); trb_y = trb_to; }
};

void(vector p, vector sz, float u) TrList_Box =
{
	local vector tp;
	local float inset;
	inset = ceil(sz_y * 0.4) + floor(1.3 * u);
	sui_text_metrics(inset, [Font_Px(u), Font_Px(u)]);
	if (trb_focus) sui_field_focus("trb_box");
	sui_text_input("trb_box", p, sz, trb_q, trb_caret);
	if (sui_is_held("trb_box") || sui_is_clicked("trb_box")) trb_focus = TRUE;
	trb_boxp = p; trb_boxs = sz;
	UK_Box(p, sz, 0.45 * u, SUI_THEME_WELL, trb_focus ? SUI_THEME_ACCENT : (sui_is_hovered("trb_box") ? SUI_THEME_EDGE_HI : SUI_THEME_EDGE), 1);
	// A lens: a ring and its handle.
	tp = p + [ceil(sz_y * 0.36), floor((sz_y - u) * 0.5)];
	UK_Fill(tp, [0.8 * u, 0.8 * u], 0.4 * u, trb_focus ? SUI_THEME_ACCENT : SUI_THEME_MUTED, 1);
	UK_Fill(tp + [0.14 * u, 0.14 * u], [0.52 * u, 0.52 * u], 0.26 * u, SUI_THEME_WELL, 1);
	drawline(max(2, 0.15 * u), tp + [0.68 * u, 0.68 * u], tp + [0.98 * u, 0.98 * u], trb_focus ? SUI_THEME_ACCENT : SUI_THEME_MUTED, 1, 0);
	u = Font_Px(u);
	tp = p + [inset, floor((sz_y - u) * 0.5)];
	if (trb_focus) sui_text_selection("trb_box", tp, [u, u], trb_q, trb_caret, SUI_THEME_SELECTED, 1);
	if (trb_q == "") sui_text(tp, [u, u], "Search tricks, authors or an id", SUI_THEME_MUTED, 1, 0);
	else sui_text(tp, [u, u], trb_q, SUI_THEME_TEXT, 1, 0);
	if (trb_focus) if (cltime - floor(cltime) < 0.5 || cltime - trb_typed < 0.5)
		sui_fill([tp_x + Font_PenX(trb_q, trb_caret, TRUE, [u, u]), tp_y - 2], [2, u + 4], SUI_THEME_ACCENT, 1, 0);
};

string(float f) TrList_FilterName =
{
	if (f == 1) return "Finished";
	if (f == 2) return "Unbeaten";
	if (f == 3) return "Favourites";
	return "All tricks";
};

void(vector scr) TrickUI_Browser =
{
	local vector p, at, size, sz;
	local float u, ts, i, side, lw, lx, top, foot, ease, act, t, row, guide, n;
	local string s;
	if (!trui_open) return;
	if (TrickUI_Busy()) { TrickUI_Close(); return; }
	Font_Set(ui_font_ui);
	size = [0, floor(scr_y * 0.86), 0];
	size_x = floor(min(scr_x * 0.8, size_y * 1.62));
	u = min(size_y / 45, size_x / 70, 14 * ui_cv_scale);
	ts = Font_Px(max(0.78 * u, 11));
	if (tl_board)
	{
		size = [44, 35, 0] * u;
		TrUI_Board(scr, (scr - size) * 0.5, size, u, ts);
		return;
	}
	trb_rowh = floor(2.05 * u); trb_headh = floor(2.1 * u);
	side = floor(14 * u); top = floor(6.6 * u); foot = floor((trui_state ? 6.8 : 3.8) * u);
	lx = side + floor(1.4 * u); lw = size_x - lx - floor(2.4 * u);
	trb_view = size_y - top - foot;
	// The list may have shrunk, or the window: stay inside it.
	TrList_Scroll(trb_to);
	if (fabs(trb_to - trb_y) < 0.6) trb_y = trb_to;
	else trb_y += (trb_to - trb_y) * (1 - pow(0.000004, bound(0, clframetime, 0.1)));
	TrList_Fetch();

	ease = bound(0, (cltime - trb_openat) / 0.16, 1); ease = 1 - (1 - ease) * (1 - ease);
	p = [floor((scr_x - size_x) * 0.5), floor((scr_y - size_y) * 0.5 + (1 - ease) * 1.4 * u), 0];
	act = 0; row = TRB_NONE;
	sui_begin(scr_x, scr_y);
	sui_fill('0 0 0', [scr_x, scr_y], '0 0 0', 0.36 * ease, 0);
	sui_style_panel(p, size, 0.8 * u, 1);

	// The head: title and size on the left, the search over the list, close.
	UK_Text(p + '1.2 1.15 0' * u, u * 1.5, "Tricks", SUI_THEME_TEXT, 1);
	n = stof(serverkey("fs_tricks"));
	t = 0; for (i = 1; i <= 9; ++i) t += trb_done[i];
	s = strcat(TrList_Thousands(t), " of ", TrList_Thousands(n), " finished");
	UK_Text(p + '1.2 3.15 0' * u, ts, UK_Fit(s, side - u, ts), SUI_THEME_DIM, 1);
	at = p + [lx, floor(1.1 * u)]; sz = [lw - floor(1.6 * u), floor(2.7 * u)];
	TrList_Box(at, sz, u);
	if (trb_q != "")
		if (UK_ButtonEx("trb_clear", at + [sz_x - 5 * u, 0.4 * u], '4.6 1.9 0' * u, "Clear", ts, UK_QUIET, TRUE, FALSE)) act = 1;
	if (Gfx_Chip("trb_close", [p_x + size_x - 3.4 * u, at_y + 0.25 * u], '2.2 2.2 0' * u, 1.1 * u, "X", ts, FALSE, TRUE)) act = 2;

	// Column names, over the figures they name.
	at = p + [lx, top - ts * 1.5];
	s = strcat(TrList_Thousands(trb_total), trb_total == 1 ? " trick" : " tricks");
	if (trb_typed) s = "Searching...";
	else if (!trb_got) if (!trb_total) s = "Loading...";
	UK_Text(at + [1.2 * u, 0], ts, s, SUI_THEME_DIM, 1);
	UK_Text(at + [lw * 0.5, 0], ts, "By", SUI_THEME_MUTED, 1);
	UK_TextR(at + [lw - 15.2 * u, 0], ts, "Steps", SUI_THEME_MUTED, 1);
	UK_TextR(at + [lw - 10.4 * u, 0], ts, "Start cap", SUI_THEME_MUTED, 1);
	UK_TextR(at + [lw - 3 * u, 0], ts, "Your best", SUI_THEME_MUTED, 1);

	// The side: what to list, where to go in it.
	at = p + [floor(0.8 * u), floor(5.1 * u)]; sz = [side - floor(0.4 * u), floor(2.05 * u)];
	for (i = 0; i < 4; ++i)
	{
		if (TrList_Side(sprintf("trb_filter%g", i), at, sz, TrList_FilterName(i), "", ts, '-1 0 0', i == trb_filter, TRUE)) act = 10 + i;
		at_y += sz_y + 2;
	}
	at_y += 0.7 * u;
	UK_Text(at + [ts * 0.8, 0], ts, "Jump to", SUI_THEME_MUTED, 1);
	at_y += ts * 1.7;
	t = trb_total ? TrList_TierAt(trb_to + 1) : 0;
	for (i = 1; i <= 9; ++i)
	{
		if (TrList_Side(sprintf("trb_tier%g", i), at, sz, sprintf("Tier %g", i), TrList_Count(i) ? TrList_Thousands(TrList_Count(i)) : "", ts,
		                UK_TierColour(i), i == t, TrList_Count(i) > 0)) act = 20 + i;
		at_y += sz_y + 2;
	}
	at_y += 0.7 * u;
	if (UK_ButtonEx("trb_random", at, [sz_x, 2.3 * u], "Random trick", ts, UK_ACCENT, n > 0, FALSE)) act = 3;
	at_y += 2.7 * u;
	if (at_y + 2.3 * u < p_y + size_y - foot)
		if (UK_ButtonEx("trb_warm", at, [sz_x, 2.3 * u], "Warm-up", ts, UK_PLAIN, TRUE, FALSE)) act = 4;

	at = p + [lx, top];
	if (trb_total)
	{
		row = TrList_Rows(at, lw, u, ts);
		TrList_Bar(at + [lw + 0.7 * u, 0], floor(0.8 * u));
	}
	else if (trb_got)
	{
		s = trb_filter == 3 ? "No favourites here yet. The star on a row keeps it." : (trb_filter == 1 ? "Nothing finished yet." : "No tricks match.");
		if (!n) s = "This server has no trick list. Warm-up still works.";
		UK_TextC(at + [lw * 0.5, trb_view * 0.4], u, s, SUI_THEME_DIM, 1);
		if (trb_q != "") if (UK_ButtonEx("trb_clear2", at + [lw * 0.5 - 5 * u, trb_view * 0.4 + 2 * u], '10 2.3 0' * u, "Clear search", ts, UK_PLAIN, TRUE, FALSE)) act = 1;
	}

	// The foot: the trick you are on, and what to do with it.
	at = p + [0, size_y - foot];
	UK_Rule(at + [0.8 * u, 0], size_x - 1.6 * u);
	at += [1.2 * u, 0.8 * u];
	guide = TrickGuide_Mode();
	s = guide == 2 ? "Triggers: all" : (guide ? "Triggers: next" : "Triggers: off");
	if (UK_ButtonEx("trb_guide", [p_x + size_x - 11.2 * u, at_y], '10 2.2 0' * u, s, ts, UK_PLAIN, TRUE, guide)) act = 5;
	if (trui_state)
	{
		if (UK_ButtonEx("trb_stop", [p_x + size_x - 17.7 * u, at_y], '6 2.2 0' * u, "Stop", ts, UK_PLAIN, TRUE, FALSE)) act = 6;
		if (UK_ButtonEx("trb_retry", [p_x + size_x - 26.2 * u, at_y], '8 2.2 0' * u, strcat("Retry  ", TrickUI_Key("reset", "")), ts, UK_ACCENT, TRUE, FALSE)) act = 7;
		i = 0;
		if (trui_tier)
		{
			s = sprintf("T%g", trui_tier);
			UK_Text(at + [0, 0.5 * u], u, s, UK_TierColour(trui_tier), 1);
			i = UK_TextW(s, u) + 0.7 * u;
		}
		s = UK_Fit(trui_title, size_x - 38 * u - i, u);
		UK_Text(at + [i, 0.5 * u], u, s, SUI_THEME_TEXT, 1);
		if (trui_tier) UK_Text(at + [i + UK_TextW(s, u) + u, 0.5 * u + floor((Font_Px(u) - ts) * 0.6)], ts, TrickUI_Best(trui_pb), SUI_THEME_DIM, 1);
		at_y += 2.9 * u;
		TrUI_Controls(at, u, ts);
	}
	else UK_Text(at + [0, 0.6 * u], ts, "Click a trick to go to its start.", SUI_THEME_DIM, 1);
	lx = p_x + size_x - 1.2 * u;
	if (!trui_state) lx -= 11 * u;
	at_y += 0.6 * u;
	lx = UK_Hint(lx, at_y, ts, trb_q != "" ? "Esc" : TrickUI_Key("+stagewheel", "Esc"), trb_q != "" ? "Clear" : "Close");
	lx = UK_Hint(lx, at_y, ts, "Tab", "Next filter");
	UK_Hint(lx, at_y, ts, "Type", "Search");
	sui_end();
	Font_Reset();

	if (act == 1) TrList_Clear();
	else if (act == 2) TrickUI_Close();
	else if (act == 3) { localcmd("cmd trrandom\n"); TrickUI_Close(); }
	else if (act == 4) { localcmd("cmd trpick 900001\n"); TrickUI_Close(); }
	else if (act == 5) cvar_set("cl_trickguide", guide == 2 ? "1" : (guide ? "0" : "2"));
	else if (act == 6 || act == 7) TrickUI_End(act == 7);
	else if (act >= 20) { TrList_Fly(TrList_TierY(act - 20)); trb_key = FALSE; }
	else if (act >= 10) TrList_Filter(act - 10);
	else if (row != TRB_NONE) { if (row < 0) TrList_Favourite(-1 - row); else TrList_Pick(row); }
};
