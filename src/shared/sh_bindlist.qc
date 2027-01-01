/*
  sh_bindlist.qc -- P3072: the key binds as one list, as WOS-Next's Key bindings window has it. An action a line with
  a primary key and two alternates, headings between the groups, and above the first line, one scroll up, sliders for
  sensitivity and turn speed whose numbers can be typed. Both VMs include it after sh_keycfg.qc:
  config_menu (cl_keycfg.qc) shows it as a window, Settings > Key bindings (m_setkeys.qc) as a page.

  The list is a draft of key numbers, written to the binds by BL_Apply. The window applies it on Apply, so Cancel and
  Esc leave the binds alone; Settings (bl_live) applies each change at once, like its other pages.

  A bind has no column of its own. Keys fill a line in default.cfg's order, then the engine's; cl_keyslots holds
  "KEY column ..." for the lines where the player has them another way. Controller buttons are left to
  Settings > Controller: one pressed here is added there.
*/

#define BL_TUNE     4           // the two sliders are this many lines high, and scroll in and out as one
#define BL_MAX      72
#define BL_BROWSE   0
#define BL_NUMBER   1           // a slider's number is being typed
#define BL_CAPTURE  2           // the picked slot waits for a key
#define BL_MOVE     3           // asked: take bl_pend from its other action
#define BL_RESET    4           // asked: every key back to its default

float  bl_open, bl_live, bl_mode;
float  bl_tuning, bl_first;     // the sliders are in view; the first line shown
float  bl_row, bl_col;          // the picked slot: line and column
float  bl_focus;                // the slider the keyboard is on, or -1
float  bl_vis;                  // lines that fit, sliders included
float  bl_changed, bl_keys, bl_wipe, bl_look;   // the draft differs: at all, a key, all of them, a slider (bit each)
float  bl_ask;                  // a key of another action is asked about, not just taken
float  bl_done;                 // 1 Apply, -1 Cancel or the X: for the window, after its bracket
float  bl_pend, bl_eat;         // the key asked about; the key whose repeats and release are ours
float  bl_readat, bl_noteat;
float  bl_element;              // the first slot drawn, for a controller's cursor
float  bl_padrow;               // the line that cursor goes to once it is drawn: 0 none, -1 the turn speed slider
string bl_note;
string bl_text;                 // the number being typed, and its caret: -1 is all of it selected
float  bl_cur;
float  bl_val[2];
float  bl_n;
float  *bl_rows;                // each line's action, or -1 - group for a heading
float  *bl_at;                  // each action's line
float  *bl_key;                 // three keys an action: the draft,
float  *bl_was;                 // the binds as read,
float  *bl_tmp;                 // and scratch
float  *bl_more;                // keys past the third

string(float g) BL_Group =
{
	if (g == 0) return "MOVEMENT|0 1 2 3 4 5 40 6 50";
	if (g == 1) return "TURNING|7 8";
	if (g == 2) return "RUN|20 21 22 49 23 24 25 26 32";
	if (g == 3) return "SAVES|15 16 19 18 17 14";
	if (g == 4) return "MENUS|11 10 9 12 47 41 37 36";
	if (g == 5) return "GAME|33 34 35 38 39 48";
	if (g == 6) return "WEAPONS|42 43 44 45 46";
	if (g == 7) return "TOOLS|27 28 29 13 30 31";
	return "";
};

string(float i) BL_Var = { return i ? "cl_yawspeed" : "sensitivity"; };
float(float i) BL_Low = { return i ? 0 : 0.01; };
float(float i) BL_Top = { return i ? 1000 : 100; };        // typed; the sliders have their own ends (P3077)
float(float i) BL_From = { return i ? 20 : 0; };
float(float i) BL_To = { return i ? 420 : 1; };
float(float i) BL_One = { return i ? 1 : 0.01; };

void() BL_Register =
{
	registercvar("cl_keyslots", "", 32);            // archive
	bl_focus = -1;
};

void() BL_Build =
{
	local float g, i, k;
	local string s, t;

	if (bl_rows) return;
	bl_rows = memalloc(sizeof(float) * BL_MAX);
	bl_at   = memalloc(sizeof(float) * KC_N);
	bl_more = memalloc(sizeof(float) * KC_N);
	bl_key  = memalloc(sizeof(float) * KC_N * 3);
	bl_was  = memalloc(sizeof(float) * KC_N * 3);
	bl_tmp  = memalloc(sizeof(float) * KC_N * 3);
	bl_n = 0;
	for (g = 0; BL_Group(g) != ""; g = g + 1)
	{
		bl_rows[bl_n] = -1 - g;
		bl_n = bl_n + 1;
		s = Gfx_Field(BL_Group(g), 1, "|");
		for (i = 0; i < KC_N; i = i + 1)
		{
			t = Gfx_Field(s, i, " ");
			if (t == "") break;
			k = stof(t);
			bl_rows[bl_n] = k;
			bl_at[k] = bl_n;
			bl_n = bl_n + 1;
		}
	}
	for (i = 0; i < KC_N; i = i + 1)                // an action no group names is listed all the same
		if (!bl_at[i])
		{
			bl_rows[bl_n] = i;
			bl_at[i] = bl_n;
			bl_n = bl_n + 1;
		}
};

void(string s) BL_Note =
{
	bl_note = KC_Rezone(bl_note, s);
	bl_noteat = cltime;
};

float() BL_Over = { return sui_hover_index("bl_list") >= 0; };  // the pointer is on the list, whatever lies on top

// ---- the draft ---------------------------------------------------------------

// A key event's number as the key's name gives it back: the right-hand modifiers have two.
float(float scan) BL_Code =
{
	local float k;
	k = stringtokeynum(keynumtostring(scan));
	return KC_KeyOk(k) ? k : scan;
};

float(string keys, float code) BL_Listed =
{
	local float n;
	local string k;
	for (n = 0; n < 64; n = n + 1)
	{
		k = Gfx_Field(keys, n, " ");
		if (k == "") return FALSE;
		if (stringtokeynum(k) == code) return TRUE;
	}
	return FALSE;
};

// The column cl_keyslots keeps key `code` in, or -1.
float(string slots, float code) BL_KeptCol =
{
	local float n;
	local string k;
	for (n = 0; n < 256; n = n + 2)
	{
		k = Gfx_Field(slots, n, " ");
		if (k == "") return -1;
		if (stringtokeynum(k) == code) return bound(0, stof(Gfx_Field(slots, n + 1, " ")), 2);
	}
	return -1;
};

// Action i's three keys by its binds (kc_keys) into `to`: kept columns, then default.cfg's order, then the rest.
void(float i, string slots, float *to) BL_Read =
{
	local float pass, n, c, code, at, more;
	local string list, k;

	at = i * 3;
	for (c = 0; c < 3; c = c + 1) to[at + c] = 0;
	more = 0;
	for (pass = 0; pass < 3; pass = pass + 1)
	{
		list = (pass == 1) ? KC_F(i, 4) : kc_keys[i];
		for (n = 0; n < 32; n = n + 1)
		{
			k = Gfx_Field(list, n, " ");
			if (k == "") break;
			code = stringtokeynum(k);
			if (!KC_KeyOk(code) || Pad_Name(k)) continue;
			if (to[at] == code || to[at + 1] == code || to[at + 2] == code) continue;
			if (pass == 1)
			if (!BL_Listed(kc_keys[i], code)) continue;
			if (!pass)
			{
				c = BL_KeptCol(slots, code);
				if (c < 0) continue;
				if (to[at + c]) continue;
			}
			else
			{
				for (c = 0; c < 3; c = c + 1)
					if (!to[at + c]) break;
				if (c == 3)
				{
					more = more + (pass == 2);
					continue;
				}
			}
			to[at + c] = code;
		}
	}
	bl_more[i] = more;
};

// The binds and both settings as they are now; the draft's changes go.
void() BL_Load =
{
	local float i, c;
	local string slots;

	KC_Refresh();
	slots = cvar_string("cl_keyslots");
	for (i = 0; i < KC_N; i = i + 1)
	{
		BL_Read(i, slots, bl_key);
		for (c = i * 3; c < i * 3 + 3; c = c + 1) bl_was[c] = bl_key[c];
	}
	for (i = 0; i < 2; i = i + 1) bl_val[i] = cvar(BL_Var(i));
	bl_changed = bl_keys = bl_wipe = bl_look = 0;
	bl_readat = cltime + 0.5;
};

// The action whose line has key `code` in the draft, or -1.
float(float code) BL_RowWith =
{
	local float i;
	for (i = 0; i < KC_N * 3; i = i + 1)
		if (bl_key[i] == code) return floor(i / 3);
	return -1;
};

// What key `code` does: an action, -2 for a command of the player's own, -1 for nothing.
float(float code) BL_Owner =
{
	local float r, c;
	local string b;

	r = BL_RowWith(code);
	if (r >= 0) return r;
	b = getkeybind(code);
	if (b == "") return -1;
	r = KC_RowOf(b);
	if (r < 0) return -2;
	if (bl_wipe) return -1;
	for (c = 0; c < 3; c = c + 1)
		if (bl_was[r * 3 + c] == code) return -1;       // given up in this draft
	return r;                                               // one of its keys past the third
};

// Escape (the engine's menu key) and the last console key stay where they are.
float(float code) BL_Kept =
{
	local float r, c, n;
	if (code == K_ESCAPE) return TRUE;
	r = KC_RowId("console");
	if (r < 0) return FALSE;
	if (BL_RowWith(code) != r) return FALSE;
	n = bl_more[r];
	for (c = 0; c < 3; c = c + 1)
		if (bl_key[r * 3 + c]) n = n + 1;
	return n <= 1;
};

void(float code) BL_KeptNote =
{
	BL_Note(sprintf("%s stays the %s key.", KC_KeyLabel(keynumtostring(code)), (code == K_ESCAPE) ? "menu" : "console"));
};

void(float i) BL_LookSet =
{
	local string v;
	v = sprintf("%g", bl_val[i]);
	cvar_set(BL_Var(i), v);                                 // now: the slider reads it back
	localcmd(sprintf("seta %s %s\n", BL_Var(i), v));        // and in the saved settings
};

// Lines that do not read back in the player's columns by themselves go in cl_keyslots.
void() BL_SaveSlots =
{
	local float i, c, at;
	local string s;

	s = "";
	for (i = 0; i < KC_N; i = i + 1)
	{
		BL_Read(i, "", bl_tmp);
		at = i * 3;
		if (bl_tmp[at] == bl_key[at] && bl_tmp[at + 1] == bl_key[at + 1] && bl_tmp[at + 2] == bl_key[at + 2]) continue;
		for (c = 0; c < 3; c = c + 1)
			if (bl_key[at + c])
				s = strcat(s, (s == "") ? "" : " ", keynumtostring(bl_key[at + c]), " ", ftos(c));
	}
	if (strcmp(s, cvar_string("cl_keyslots"))) cvar_set("cl_keyslots", s);
};

// Once a frame: the binds again, where the draft has nothing of its own.
void() BL_Tick =
{
	if (bl_mode == BL_BROWSE && !bl_changed && cltime >= bl_readat && !sui_click_held()) BL_Load();
};

void() BL_Apply =
{
	local float i, k;

	for (i = 0; i < 2; i = i + 1)
		if (bl_look & (1 + i)) BL_LookSet(i);
	if (bl_keys)
	{
		if (bl_wipe)
		{
			KC_Reset();
			for (i = 0; i < KC_N; i = i + 1) BL_Read(i, "", bl_was);
		}
		// A key given up is bound to "", not unbound: default.cfg would bring it back (cl_keycfg.qc).
		for (i = 0; i < KC_N * 3; i = i + 1)
		{
			k = bl_was[i];
			if (!k || k == K_ESCAPE) continue;
			if (BL_RowWith(k) < 0) KC_SetBind(k, "");
		}
		for (i = 0; i < KC_N * 3; i = i + 1)
		{
			k = bl_key[i];
			if (!k || k == K_ESCAPE) continue;
			if (KC_RowOf(getkeybind(k)) != floor(i / 3)) KC_SetBind(k, KC_F(floor(i / 3), 2));
		}
		KC_Refresh();
		BL_SaveSlots();
		KC_Changed();
	}
	BL_Load();
};

void() BL_Browse =
{
	bl_mode = BL_BROWSE;
	BL_Note("");
};

// Slot c of action i gets key `code`, 0 for none. Within a line the two slots change places.
void(float i, float c, float code) BL_Set =
{
	local float old, n, r;

	old = bl_key[i * 3 + c];
	BL_Browse();
	if (old == code) return;
	if (code)
	{
		r = BL_Owner(code);
		for (n = 0; n < KC_N * 3; n = n + 1)
			if (bl_key[n] == code) break;
		if (n < KC_N * 3) bl_key[n] = (floor(n / 3) == i) ? old : 0;
		else if (r >= 0) bl_more[r] = bl_more[r] - 1;
	}
	bl_key[i * 3 + c] = code;
	bl_changed = bl_keys = TRUE;
	if (bl_live) BL_Apply();
};

void(float i, float c) BL_Clear =
{
	local float code;
	code = bl_key[i * 3 + c];
	if (!code) return;
	if (BL_Kept(code)) { BL_KeptNote(code); return; }
	BL_Set(i, c, 0);
	BL_Note(sprintf("%s cleared from %s", KC_KeyLabel(keynumtostring(code)), KC_F(i, 1)));
};

void() BL_Defaults =
{
	local float i, n, c, code;
	local string d, k;

	for (i = 0; i < KC_N; i = i + 1)
	{
		d = KC_F(i, 4);
		c = i * 3;
		bl_key[c] = bl_key[c + 1] = bl_key[c + 2] = 0;
		bl_more[i] = 0;
		for (n = 0; n < 8; n = n + 1)
		{
			k = Gfx_Field(d, n, " ");
			if (k == "" || c == i * 3 + 3) break;
			code = stringtokeynum(k);
			if (!KC_KeyOk(code) || Pad_Name(k)) continue;
			if (code == K_ESCAPE)                   // KC_Reset leaves its bind alone
			if (KC_RowOf(getkeybind(code)) != i) continue;
			bl_key[c] = code;
			c = c + 1;
		}
	}
	BL_Browse();
	bl_changed = bl_keys = bl_wipe = TRUE;
	if (bl_live)
	{
		BL_Apply();
		BL_Note("Every key is back to its default.");
	}
};

// The picked slot's key has come.
void(float code) BL_Capture =
{
	local float i, owner;
	local string cmd, k, name;

	i = bl_rows[bl_row];
	cmd = KC_F(i, 2);
	code = BL_Code(code);
	k = keynumtostring(code);
	name = KC_KeyLabel(k);
	owner = BL_Owner(code);
	if (owner != i)
	if (BL_Kept(code)) { BL_KeptNote(code); return; }
	// A wheel step is a press and a release at once: enough for a jump, not for a key that is held.
	if (k == "MWHEELUP" || k == "MWHEELDOWN")
	if (substring(cmd, 0, 1) == "+" && strcmp(cmd, "+jump") && strcmp(cmd, "+jumpduck"))
	{
		BL_Note("This action needs a key or button that can be held.");
		return;
	}
	if (bl_key[i * 3 + bl_col] == K_ESCAPE) { BL_KeptNote(K_ESCAPE); return; }
	if (owner != -1 && owner != i && bl_ask)
	{
		bl_pend = code;
		bl_mode = BL_MOVE;
		k = (owner >= 0) ? KC_F(owner, 1) : strcat("\"", substring(getkeybind(code), 0, 28), "\"");
		BL_Note(sprintf("%s is bound to %s. Move it?", name, k));
		return;
	}
	BL_Set(i, bl_col, code);
	cmd = sprintf("%s: %s", name, KC_F(i, 1));
	if (owner >= 0 && owner != i) cmd = strcat(cmd, " (was ", KC_F(owner, 1), ")");
	k = KC_PanelDigit(code);
	if (k != "" && strcmp(KC_F(i, 0), "savemenu")) cmd = strcat(cmd, ". In the save menu it is ", k);
	BL_Note(cmd);
};

void() BL_Confirm =
{
	if (bl_mode == BL_MOVE) BL_Set(bl_rows[bl_row], bl_col, bl_pend);
	else if (bl_mode == BL_RESET) BL_Defaults();
};

// ---- the two settings --------------------------------------------------------

void(float i, float v) BL_Value =
{
	v = bound(BL_Low(i), v, BL_Top(i));
	if (v == bl_val[i]) return;
	bl_val[i] = v;
	if (bl_live)
	{
		BL_LookSet(i);
		bl_readat = cltime + 0.5;
		return;
	}
	bl_look = bl_look | (1 + i);
	bl_changed = TRUE;
};

void(float i, float dir) BL_Nudge =
{
	local float v;
	v = (rint(bl_val[i] / BL_One(i)) + dir) * BL_One(i);
	// A step stops at the slider's end; a typed value beyond it stays until a step leads back.
	if (dir < 0) v = max(v, min(bl_val[i], BL_From(i)));
	else v = min(v, max(bl_val[i], BL_To(i)));
	BL_Value(i, v);
};

void(float i) BL_Edit =
{
	sui_text_unfocus();
	bl_focus = i;
	bl_mode = BL_NUMBER;
	bl_text = KC_Rezone(bl_text, sprintf("%g", bl_val[i]));
	bl_cur = -1;
	BL_Note("");
};

// Takes the typed number. FALSE: it is none, and the box stays open.
float() BL_Finish =
{
	local float v;
	if (bl_mode != BL_NUMBER) return TRUE;
	if (strcmp(bl_text, sprintf("%g", bl_val[bl_focus])))
	{
		v = stof(bl_text);
		if (bl_text == "" || bl_text == "." || v < BL_Low(bl_focus) || v > BL_Top(bl_focus))
		{
			BL_Note(sprintf("Enter a number from %g to %g.", BL_Low(bl_focus), BL_Top(bl_focus)));
			return FALSE;
		}
		BL_Value(bl_focus, v);
	}
	BL_Browse();
	return TRUE;
};

void(float scan, float ch) BL_Type =
{
	local float n, all;
	local string s;

	n = strlen(bl_text);
	all = (bl_cur < 0);
	if (scan == K_HOME) { bl_cur = 0; return; }
	if (scan == K_END) { bl_cur = n; return; }
	if (scan == K_LEFTARROW) { bl_cur = max(0, bl_cur - 1); return; }
	if (scan == K_RIGHTARROW) { bl_cur = all ? n : min(n, bl_cur + 1); return; }
	if (scan == 'a')
	if (_sui_mods & SUI_MOD_CTRL) { bl_cur = -1; return; }
	s = bl_text;
	if (scan == K_BACKSPACE || scan == K_DEL)
	{
		if (all) { s = ""; bl_cur = 0; }
		else if (scan == K_DEL) s = strcat(substring(s, 0, bl_cur), substring(s, bl_cur + 1, -1));
		else if (bl_cur > 0)
		{
			s = strcat(substring(s, 0, bl_cur - 1), substring(s, bl_cur, -1));
			bl_cur = bl_cur - 1;
		}
	}
	else
	{
		if (ch == ',') ch = '.';
		if (ch != '.' && (ch < '0' || ch > '9')) return;
		if (all) { s = ""; bl_cur = 0; }
		if (ch == '.' && strstrofs(s, ".", 0) >= 0) return;
		if (strlen(s) >= 8) return;
		s = strcat(substring(s, 0, bl_cur), chr2str(ch), substring(s, bl_cur, -1));
		bl_cur = bl_cur + 1;
	}
	bl_text = KC_Rezone(bl_text, s);
	BL_Note("");
};

// ---- moving through it -------------------------------------------------------

// Scroll steps: 0 is the sliders, BL_TUNE the first line at the top.
float() BL_Offset = { return bl_tuning ? 0 : BL_TUNE + bl_first; };
float() BL_Last = { return BL_TUNE + max(0, bl_n - bl_vis); };
float() BL_Lines = { return bl_vis - (bl_tuning ? BL_TUNE : 0); };

void(float offset) BL_Scroll =
{
	local float last;
	offset = bound(0, offset, BL_Last());
	bl_tuning = (offset < BL_TUNE * 0.5);
	if (!bl_tuning) bl_focus = -1;
	bl_first = max(0, offset - BL_TUNE);
	last = min(bl_first + max(2, BL_Lines()), bl_n) - 1;
	bl_row = bound(bl_first, bl_row, last);
	if (bl_rows[bl_row] < 0) bl_row = bl_row + ((bl_row == last) ? -1 : 1);
};

void(float steps) BL_Step =
{
	if (steps < 0 && !bl_first) BL_Scroll(0);
	else if (bl_tuning) BL_Scroll(BL_TUNE);
	else BL_Scroll(BL_Offset() + steps);
};

void(float n) BL_Pick =
{
	bl_focus = -1;
	bl_row = bound(1, n, bl_n - 1);
	if (bl_row >= BL_Lines()) bl_tuning = FALSE;
	bl_first = bound(max(0, bl_row + 1 - bl_vis), bl_first, min(bl_row, BL_Last() - BL_TUNE));
	if (bl_row == 1) bl_first = 0;
};

// The window's keys. TRUE: taken.
float(float scan) BL_Nav =
{
	local float n, dir;

	if (scan == K_HOME || (scan == K_PGUP && !bl_first) || (scan == K_UPARROW && (bl_focus >= 0 || bl_row == 1)))
	{
		n = (scan == K_UPARROW) ? ((bl_focus < 0) ? 1 : 0) : 0;
		BL_Scroll(0);
		bl_focus = n;
		return TRUE;
	}
	if (bl_focus >= 0)
	{
		if (scan == K_DOWNARROW || scan == K_TAB)
		{
			if (bl_focus) BL_Pick(1);
			else bl_focus = 1;
			return TRUE;
		}
		if (scan == K_LEFTARROW || scan == K_RIGHTARROW)
		{
			BL_Nudge(bl_focus, (scan == K_LEFTARROW) ? -1 : 1);
			return TRUE;
		}
	}
	if (scan == K_UPARROW || scan == K_DOWNARROW || scan == K_PGUP || scan == K_PGDN)
	{
		dir = (scan == K_UPARROW || scan == K_PGUP) ? -1 : 1;
		n = bound(1, bl_row + dir * ((scan == K_PGUP || scan == K_PGDN) ? bl_vis : 1), bl_n - 1);
		if (bl_rows[n] < 0) n = n + dir;
		BL_Pick(n);
		return TRUE;
	}
	if (scan == K_END) { BL_Pick(bl_n - 1); return TRUE; }
	if (scan == K_LEFTARROW) { bl_col = (bl_col + 2) % 3; return TRUE; }
	if (scan == K_RIGHTARROW || scan == K_TAB) { bl_col = (bl_col + 1) % 3; return TRUE; }
	if (scan == K_DEL || scan == K_BACKSPACE)
	{
		if (bl_focus < 0) BL_Clear(bl_rows[bl_row], bl_col);
		return TRUE;
	}
	if (scan == K_ENTER || scan == K_KP_ENTER)
	{
		bl_eat = scan;                          // held, it must not be the key captured
		if (_sui_mods & SUI_MOD_CTRL) bl_done = 1;
		else if (bl_focus >= 0) BL_Edit(bl_focus);
		else { BL_Browse(); bl_mode = BL_CAPTURE; }
		return TRUE;
	}
	return FALSE;
};

// ---- input -------------------------------------------------------------------

void(float live) BL_Open =
{
	BL_Build();
	bl_open = TRUE;
	bl_live = live;
	bl_ask = TRUE;
	bl_row = 1;
	bl_first = bl_col = bl_tuning = bl_done = bl_eat = 0;
	bl_focus = -1;
	BL_Browse();
	BL_Load();
};

void() BL_Close =
{
	bl_open = FALSE;
	bl_changed = bl_eat = 0;
	BL_Browse();
};

// Wait for action i's key in slot c.
void(float i, float c) BL_Wait =
{
	sui_text_unfocus();
	bl_row = bl_at[i];
	bl_col = c;
	bl_focus = -1;
	BL_Browse();
	bl_mode = BL_CAPTURE;
};

/*
  A key event, ahead of every other handler while bl_mode or bl_eat is set, else where the host's own keys go.
  TRUE: taken. Mouse 1 is left to SUI (the drawing acts on it) except as the key a slot waits for.
*/
float(float evtype, float scan, float ch) BL_Event =
{
	local float cancel, i, c;

	if (!bl_open) return FALSE;
	if (evtype != IE_KEYDOWN && evtype != IE_KEYUP) return FALSE;
	_sui_mods_track(evtype, scan);
	if (bl_eat)
	if (scan == bl_eat)
	{
		if (evtype == IE_KEYUP) bl_eat = 0;
		return TRUE;
	}
	if (evtype == IE_KEYUP) return FALSE;
	if (scan == K_MOUSE1 || scan == K_MOUSE2) _sui_rehover();       // the list may have moved under a still mouse
	cancel = (sui_is_hovered("bl_cancel") || sui_is_hovered("bl_close"));

	if (bl_mode == BL_NUMBER)
	{
		if (scan == K_MOUSE1)
		{
			if (!cancel)
			if (!BL_Finish()) { bl_eat = scan; return TRUE; }
			return FALSE;
		}
		if (scan == K_ESCAPE || scan == K_GP_B) { bl_eat = scan; BL_Browse(); return TRUE; }
		if (scan == K_ENTER || scan == K_KP_ENTER || scan == K_TAB)
		{
			bl_eat = scan;
			if (!BL_Finish()) return TRUE;
			if (scan != K_TAB && !bl_live && (_sui_mods & SUI_MOD_CTRL)) bl_done = 1;
			return TRUE;
		}
		if (scan != K_MWHEELUP && scan != K_MWHEELDOWN) { BL_Type(scan, ch); return TRUE; }
		if (!BL_Finish()) return TRUE;
	}
	else if (bl_mode == BL_CAPTURE)
	{
		if (Pad_Stick(keynumtostring(scan))) return TRUE;
		if (scan == K_MOUSE1 && cancel) return FALSE;   // the button's own click
		bl_eat = scan;
		if (scan == K_ESCAPE || (scan == K_MOUSE1 && !BL_Over())) { BL_Browse(); return TRUE; }
		if (!KC_KeyOk(scan)) return TRUE;
		if (!Pad_Key(scan)) { BL_Capture(scan); return TRUE; }
		i = bl_rows[bl_row];
		c = KC_RowOf(getkeybind(scan));
		BL_Browse();
		KC_Assign(i, 64, scan);                 // past any slot: added, no key replaced
		BL_Note(sprintf("%s: %s%s. Buttons are listed under Settings, Controller.", KC_KeyLabel(keynumtostring(scan)), KC_F(i, 1),
		        (c >= 0 && c != i) ? sprintf(" (was %s)", KC_F(c, 1)) : ""));
		return TRUE;
	}
	else if (bl_mode)
	{
		if (scan == K_MOUSE1) return FALSE;
		bl_eat = scan;
		if (scan == K_ENTER || scan == K_KP_ENTER || scan == K_GP_A) BL_Confirm();
		else if (scan == K_ESCAPE || scan == K_GP_B) BL_Browse();
		return TRUE;
	}

	if (scan == K_MWHEELUP || scan == K_MWHEELDOWN)
	{
		if (!BL_Over()) return !bl_live;
		if (!sui_click_held()) BL_Step((scan == K_MWHEELUP) ? -3 : 3);
		return TRUE;
	}
	if (scan == K_MOUSE2 || scan == K_GP_X)
	{
		if (!_hover_action_count) return !bl_live;
		if (strncmp(_hover_actions[0], "bl_k", 4)) return !bl_live;
		i = stof(substring(Gfx_Field(_hover_actions[0], 1, "_"), 1, -1));
		c = stof(Gfx_Field(_hover_actions[0], 2, "_"));
		bl_eat = scan;
		bl_row = bl_at[i];
		bl_col = c;
		BL_Clear(i, c);
		return TRUE;
	}
	if (bl_live || scan == K_MOUSE1) return FALSE;
	if (scan == K_ESCAPE) { bl_eat = scan; bl_done = -1; return TRUE; }
	return BL_Nav(scan);
};

// ---- drawing -----------------------------------------------------------------
// WOS-Next's measures, in its pixels: `u` is one of them, half a panel unit.

// Text from pos_x, down the middle of its box by its capitals, as UK_Label centres it.
void(vector pos, vector sz, string s, float tsz, vector col, float a) BL_Left =
{
	tsz = Font_Px(tsz);
	UK_Text([pos_x, floor(pos_y + (sz_y - tsz) * 0.5 + tsz * UK_CAPDROP + 0.5)], tsz, UK_Fit(s, sz_x, tsz), col, a);
};

// UK_Label, and dark text on a light fill without the shadow other text has.
void(vector pos, vector sz, string s, float tsz, vector col) BL_Label =
{
	if (col != SUI_THEME_WELL) { UK_Label(pos, sz, s, tsz, col, 1); return; }
	tsz = Font_Px(tsz);
	s = UK_Fit(s, sz_x, tsz);
	pos = [floor(pos_x + (sz_x - UK_TextW(s, tsz)) * 0.5 + 0.5),
	       floor(pos_y + (sz_y - tsz) * 0.5 + tsz * (UK_HasCaps(s) ? UK_CAPDROP : UK_CAPDROP - UK_XRAISE) + 0.5)];
	sui_transform_box(pos, sz);
	drawstring(pos, s, [tsz, tsz], col, 1, 0);
};

// `strong` is the one action the footer is for.
float(string id, vector pos, vector sz, string label, float strong, float u) BL_Button =
{
	local float hot;
	local vector fill;
	sui_action_element(pos, sz, id, sui_noop);
	hot = (sui_is_hovered(id) || sui_is_held(id));
	if (strong) fill = hot ? SUI_THEME_TEXT : SUI_THEME_ACCENT;
	else fill = hot ? SUI_THEME_HOVER : SUI_THEME_WELL;
	UK_Fill(pos, sz, 6 * u, fill, 1);
	BL_Label(pos, sz, label, 15 * u, strong ? SUI_THEME_WELL : SUI_THEME_TEXT);
	return sui_is_released(id);
};

// Slot c of action i. A click waits for its key.
void(float i, float c, vector pos, vector sz, float u) BL_Slot =
{
	local float code, waiting, picked, a;
	local string id, s;
	local vector fill, ink;

	id = sprintf("bl_k%g_%g", i, c);
	sui_action_element(pos, sz, id, sui_noop);
	code = bl_key[i * 3 + c];
	picked = (bl_row == bl_at[i] && bl_col == c && bl_focus < 0);
	waiting = (picked && bl_mode == BL_CAPTURE);
	if (bl_live && !waiting) picked = (picked && bl_mode == BL_MOVE);
	s = code ? KC_KeyLabel(keynumtostring(code)) : "-";
	fill = SUI_THEME_WELL;
	ink = code ? SUI_THEME_TEXT : SUI_THEME_MUTED;
	a = code ? 1 : 0.46;
	if (waiting) { fill = SUI_THEME_WARN; ink = SUI_THEME_WELL; s = "Press key"; a = 1; }
	else if (picked) { fill = SUI_THEME_ACCENT; ink = SUI_THEME_WELL; a = 1; }
	else if (sui_is_hovered(id)) { fill = SUI_THEME_SELECTED; ink = SUI_THEME_ACCENT; a = 1; }
	UK_Fill(pos, sz, 6 * u, fill, a);
	BL_Label(pos + [5 * u, 0], sz - [10 * u, 0], s, 15 * u, ink);
#ifdef MENU
	// P2695: an on-screen keyboard needs room to give us the key
	if (waiting && checkbuiltin(textfield_active)) textfield_active('0 0 0', '0 0 0');
#endif
	if (sui_is_released(id) && bl_mode == BL_BROWSE) BL_Wait(i, c);
};

void(float i, vector pos, vector sz, float u) BL_Slider =
{
	local float mid, x, w, t, hot, on, tsz, at, nw, tx;
	local string id, nid, s;
	local vector np, ns, tint, fp;

	id = i ? "bl_t1" : "bl_t0";
	nid = i ? "bl_n1" : "bl_n0";
	mid = floor(pos_y + sz_y * 0.5 + 0.5);
	ns = [126 * u, 38 * u];
	np = [pos_x + sz_x - 11 * u - ns_x, mid - 19 * u];
	x = pos_x + 162 * u;
	w = np_x - 16 * u - x;
	sui_action_element([x, pos_y + 4 * u], [w, sz_y - 8 * u], id, sui_noop);
	sui_action_element(np, ns, nid, sui_noop);
	x = x + 11 * u;
	w = max(1, w - 22 * u);
	if (sui_is_held(id) && bl_mode == BL_BROWSE)
	{
		bl_focus = i;
		fp = sui_current_frame_pos();                   // the cursor is on the screen, pos in the frame (P1924)
		t = bound(0, (_cursor_position_x - fp_x - x) / w, 1);
		BL_Value(i, rint((BL_From(i) + t * (BL_To(i) - BL_From(i))) / BL_One(i)) * BL_One(i));
	}
	else if (bl_live && sui_is_hovered(id))
	{	// a controller's left and right, as on the other pages' sliders
		sui_hijack_kb_nav(KB_DIR_LEFT);
		sui_hijack_kb_nav(KB_DIR_RIGHT);
		if (sui_listen_left()) BL_Nudge(i, -1);
		if (sui_listen_right()) BL_Nudge(i, 1);
	}
	on = (bl_focus == i && !bl_live);
	hot = (sui_is_hovered(id) || sui_is_held(id) || sui_is_hovered(nid));
	tint = (hot || bl_focus == i) ? SUI_THEME_GOOD : SUI_THEME_ACCENT;
	if (on || hot)
		UK_Fill(pos + [0, 2 * u], sz - [0, 4 * u], 6 * u, on ? SUI_THEME_SELECTED : SUI_THEME_CHIP, 1);
	BL_Left([pos_x + 11 * u, mid - 21 * u], [148 * u, 22 * u], i ? "Turn speed" : "Sensitivity", 18 * u, SUI_THEME_TEXT, 1);
	BL_Left([pos_x + 11 * u, mid + 1 * u], [148 * u, 20 * u], i ? "Degrees / second" : "Mouse multiplier", 14 * u, SUI_THEME_DIM, 1);
	t = bound(0, (bl_val[i] - BL_From(i)) / (BL_To(i) - BL_From(i)), 1) * w;
	UK_Fill([x, mid - 5 * u], [w, 10 * u], 5 * u, SUI_THEME_WELL, 1);
	if (t > 0) UK_Fill([x, mid - 5 * u], [max(10 * u, t), 10 * u], 5 * u, tint, 1);
	UK_Fill([x + t - 11 * u, mid - 11 * u], [22 * u, 22 * u], 11 * u, tint, 1);
	UK_Fill([x + t - 4 * u, mid - 4 * u], [8 * u, 8 * u], 4 * u, SUI_THEME_WELL, 1);

	if (bl_mode == BL_NUMBER && bl_focus == i)
	{
		UK_Fill(np, ns, 6 * u, SUI_THEME_WARN, 1);
		tsz = Font_Px(18 * u);
		nw = UK_TextW(bl_text, tsz);
		tx = np_x + (ns_x - nw) * 0.5;
		if (bl_cur >= 0)
		{
			UK_Fill(np + [2 * u, 2 * u], ns - [4 * u, 4 * u], 5 * u, SUI_THEME_WELL, 1);
			at = UK_TextW(substring(bl_text, 0, bl_cur), tsz);
			sui_fill([floor(tx + at), mid - 11 * u], [max(1, 2 * u), 22 * u], SUI_THEME_WARN, 1, 0);
		}
		BL_Label(np, ns, bl_text, 18 * u, (bl_cur < 0) ? SUI_THEME_WELL : SUI_THEME_TEXT);
		if (checkbuiltin(textfield_active))             // P2687: an on-screen keyboard opens for it
		{
			sui_transform_box(np, ns);
			textfield_active(np, ns);
		}
		return;
	}
	s = sprintf("%g", bl_val[i]);
	hot = sui_is_hovered(nid);
	UK_Fill(np, ns, 6 * u, hot ? tint : SUI_THEME_WELL, 1);
	BL_Label(np, ns, s, 18 * u, hot ? SUI_THEME_WELL : tint);
	if (sui_is_released(nid) && bl_mode == BL_BROWSE) BL_Edit(i);
};

string() BL_Tip =
{
	if (bl_mode == BL_CAPTURE) return "Press a key, mouse button or wheel. Esc cancels.";
	if (bl_mode == BL_NUMBER) return "Enter confirms the number   Esc cancels";
	if (bl_tuning) return "Drag a slider, or click its number to type a value.";
	if (bl_live) return "Click a key to change it   Right-click clears it";
	return "Click a key to change it   Right-click clears it   Ctrl+Enter applies";
};

void(vector p, vector sz, float u) BL_Footer =
{
	local float right, asked, y;
	local string label;

	asked = (bl_mode == BL_MOVE || bl_mode == BL_RESET);
	right = p_x + sz_x;
	y = p_y + sz_y - 39 * u;
	if (!bl_live || asked)
	{
		if (bl_mode != BL_CAPTURE)
		{
			label = (bl_mode == BL_MOVE) ? "Move key" : ((bl_mode == BL_RESET) ? "Restore" : "Apply");
			if (BL_Button("bl_apply", [right - 104 * u, y], [104 * u, 30 * u], label, TRUE, u))
			{
				if (asked) BL_Confirm();
				else bl_done = 1;
			}
		}
		if (BL_Button("bl_cancel", [right - 198 * u, y], [88 * u, 30 * u], "Cancel", FALSE, u))
		{
			if (bl_mode) BL_Browse();
			else bl_done = -1;
		}
		right = right - 198 * u;
	}
	else if (bl_mode == BL_BROWSE)
	{
		if (BL_Button("bl_defaults", [right - 140 * u, y], [140 * u, 30 * u], "Restore defaults", FALSE, u))
		{
			bl_mode = BL_RESET;
			BL_Note("Put every key and controller button back to its default?");
		}
		right = right - 140 * u;
	}
	if (bl_live && bl_mode == BL_BROWSE && cltime - bl_noteat > 6 && bl_note != "") BL_Note("");
	BL_Left([p_x + 11 * u, y], [right - p_x - 27 * u, 30 * u], (bl_note != "") ? bl_note : BL_Tip(), 15 * u,
	        (bl_note != "" || bl_mode) ? SUI_THEME_WARN : SUI_THEME_DIM, 1);
};

// A controller's cursor at the first or last line in view takes the list with it. `y`: how far below the first line.
void(float y, float rh) BL_Edge =
{
	local float n, t, dir;

	n = bl_first + floor(y / rh);
	if (y < 0 || n >= bl_first + BL_Lines() || n >= bl_n) return;
	for (dir = -1; dir < 2; dir = dir + 2)
	{
		t = n + dir;
		if (t >= 0 && t < bl_n)
		if (bl_rows[t] < 0) t = t + dir;
		if (t >= bl_n) continue;
		if (t < 0 && bl_tuning) continue;
		if (t >= bl_first && t < bl_first + BL_Lines()) continue;
		sui_hijack_kb_nav((dir < 0) ? KB_DIR_UP : KB_DIR_DOWN);
		if (!((dir < 0) ? sui_listen_up() : sui_listen_down())) continue;
		if (t < 0) { BL_Scroll(0); bl_padrow = -1; return; }
		BL_Scroll(BL_TUNE + max(0, (dir < 0) ? t : t + 1 - bl_vis));
		bl_padrow = t;
		return;
	}
};

// The list, its column heads and its footer in the box p, sz. The caller has set the UI face.
void(vector p, vector sz, float sc) BL_Draw =
{
	local float u, top, h, lw, cw, rh, x0, n, c, y, y2, i, th, ty, last, w;
	local string id, s;
	local vector fp;

	u = sc * 0.5;
	BL_Tick();
	top = p_y + 28 * u;
	h = max(1, sz_y - 76 * u);
	n = max(BL_TUNE + 2, floor(h / (30 * u)));
	if (n != bl_vis)
	{
		bl_vis = n;
		bl_first = min(bl_first, BL_Last() - BL_TUNE);
	}
	rh = h / bl_vis;
	lw = sz_x - 14 * u;
	cw = bound(70 * u, floor((lw - 210 * u) / 3 - 6 * u), (bl_live ? 170 : 126) * u);
	x0 = p_x + lw - 5 * u - 3 * (cw + 6 * u);
	sui_action_element(p, [sz_x, top + h - p_y], "bl_list", sui_noop, TRUE);
	if (bl_live && BL_Over() && bl_mode == BL_BROWSE)
	{
		fp = sui_current_frame_pos();
		BL_Edge(_cursor_position_y - fp_y - top - (bl_tuning ? BL_TUNE * rh : 0), rh);
	}

	if (bl_tuning)
	{
		for (i = 0; i < 2; i = i + 1)
			BL_Slider(i, [p_x, top - 24 * u + rh * 2 * i], [lw, rh * 2], u);
		top = top + rh * BL_TUNE;
	}
	if (!bl_tuning && !bl_first)
	{
		w = x0 - p_x - 8 * u;
		sui_action_element([p_x, top - 28 * u], [w, 28 * u], "bl_hint", sui_noop);
		s = "^^  Scroll up for sensitivity and turn speed";
		if (UK_TextW(s, 14 * u) > w - 11 * u) s = "^^  Sensitivity and turn speed";
		BL_Left([p_x + 11 * u, top - 28 * u], [w - 11 * u, 28 * u], s, 14 * u,
		        sui_is_hovered("bl_hint") ? SUI_THEME_TEXT : SUI_THEME_ACCENT, 1);
		if (sui_is_released("bl_hint") && bl_mode == BL_BROWSE) BL_Scroll(0);
	}
	else BL_Left([p_x + 11 * u, top - 28 * u], [180 * u, 28 * u], "Action", 15 * u, SUI_THEME_DIM, 1);
	for (c = 0; c < 3; c = c + 1)
		UK_Label([x0 + c * (cw + 6 * u), top - 28 * u], [cw, 28 * u], c ? sprintf("Alternate %g", c) : "Primary", 15 * u, SUI_THEME_DIM, 1);

	bl_element = -1;
	for (n = 0; n < BL_Lines() && bl_first + n < bl_n; n = n + 1)
	{
		y = floor(top + n * rh + 0.5);
		y2 = floor(top + (n + 1) * rh + 0.5);
		i = bl_rows[bl_first + n];
		if (i < 0)
		{
			s = Gfx_Field(BL_Group(-1 - i), 0, "|");
			BL_Left([p_x + 11 * u, y], [200 * u, y2 - y], s, 15 * u, SUI_THEME_GOOD, 1);
			w = UK_TextW(s, 15 * u) + 22 * u;
			sui_fill([p_x + w, floor((y + y2) * 0.5)], [lw - w - 11 * u, 1], SUI_THEME_GOOD, 0.19, 0);
			continue;
		}
		id = sprintf("bl_r%g", i);
		sui_action_element([p_x, y + 1], [lw, y2 - y - 2], id, sui_noop, TRUE);
		c = (bl_row == bl_first + n && bl_focus < 0);
		if (bl_live) c = (c && bl_mode >= BL_CAPTURE && bl_mode != BL_RESET);
		if (c || sui_hover_index(id) >= 0)
			UK_Fill([p_x, y + 1], [lw, y2 - y - 2], 6 * u, c ? SUI_THEME_SELECTED : SUI_THEME_CHIP, 1);
		if (c) UK_Fill([p_x, y + 5 * u], [3 * u, y2 - y - 10 * u], 1.5 * u, SUI_THEME_ACCENT, 1);
		s = KC_F(i, 1);
		if (bl_more[i] > 0) s = sprintf("%s  +%g", s, bl_more[i]);      // keys past the third
		BL_Left([p_x + 11 * u, y], [x0 - p_x - 19 * u, y2 - y], s, 16 * u, SUI_THEME_TEXT, 1);
		if (bl_element < 0) bl_element = _action_elements_index;
		for (c = 0; c < 3; c = c + 1)
			BL_Slot(i, c, [x0 + c * (cw + 6 * u), y + 3 * u], [cw, y2 - y - 6 * u], u);
		if (!bl_live && bl_mode == BL_BROWSE)
		if (sui_is_released(id)) BL_Pick(bl_first + n);
	}

	if (bl_padrow)
	{
		fp = sui_current_frame_pos();
		y = (bl_padrow < 0) ? p_y + 4 * u + rh * 3 : top + (bl_padrow - bl_first + 0.5) * rh;
		_sui_mouse_move([(bl_padrow < 0) ? fp_x + p_x + lw * 0.5 : _cursor_position_x, fp_y + y], FALSE);
		bl_padrow = 0;
	}

	// The thumb: a drag moves it, a press beside it a page.
	top = p_y + 28 * u;
	last = BL_Last();
	th = bound(30 * u, h * bl_vis / (last + bl_vis), h);
	ty = top + (h - th) * BL_Offset() / last;
	x0 = p_x + sz_x - 11 * u;
	sui_action_element([x0, top], [16 * u, h], "bl_track", sui_noop, TRUE);
	sui_action_element([x0, ty], [16 * u, th], "bl_thumb", sui_noop, TRUE);
	n = (sui_is_hovered("bl_thumb") || sui_is_held("bl_thumb"));
	UK_Fill([x0 + 6 * u, ty], [4 * u, th], 2 * u, SUI_THEME_ACCENT, n ? 1 : 0.52);
	if (bl_mode == BL_BROWSE)
	{
		if (sui_is_held("bl_thumb"))
		{
			fp = sui_current_frame_pos();
			BL_Scroll(rint((_cursor_position_y - fp_y - _cursor_relative_click_y - top) / max(1, h - th) * last));
		}
		else if (sui_is_clicked("bl_track"))
		{
			fp = sui_current_frame_pos();
			BL_Scroll(BL_Offset() + ((_cursor_position_y - fp_y < ty) ? -bl_vis : bl_vis));
		}
	}
	BL_Footer(p, sz, u);
};
