// P2600/P2609: the server owns the route, clock and catalogue. Keep one page and two targets.
#define UIC_TRICKS 262144
#define TRUI_ROWS 6
#define TRUI_READY 1
#define TRUI_RUNNING 2
#define TRUI_FAILED 3
#define TRUI_COMPLETE 4
#define TRG_GOAL '1 0.74 0.12'
#define TRG_LATER '0.26 0.79 1'
#define TRG_HIT '0.22 1 0.47'
float trui_state, trui_done, trui_total, trui_tier, trui_cap, trui_elapsed, trui_epoch, trui_pb;
vector trui_goal, trui_half, trui_preview, trui_previewhalf;
vector trui_hit, trui_hithalf;
float trui_hituntil, trui_route;
float trui_goalmodel, trui_prevmodel, trui_hitmodel;   // P2618: inline model numbers, 0 = box only
float trui_routeid, trui_marked;
#define TRUI_STEPS 64
float trui_rn, trui_rmodel[TRUI_STEPS];               // the picked route's inline models and centres
vector trui_rcentre[TRUI_STEPS];
string trui_note;                                     // P2618: the server's last Trick Surf message
float trui_noteat;
string trui_pend;                                     // P2631: a reset's "back at the start" record, held a moment
float trui_pendat, trui_settling;
float trui_watchid, trui_watchcode, trui_watchuntil;  // a run to play once its trick is picked
void(float code) TrPlay_Record;
string trui_title, trui_target;
float trui_open, trui_page, trui_pages, trui_count, trui_rows, trui_selected, trui_keys;
string trui_query;
float trui_id[TRUI_ROWS], trui_fav[TRUI_ROWS], trui_rowtier[TRUI_ROWS], trui_haspb[TRUI_ROWS];
string trui_name[TRUI_ROWS], trui_detail[TRUI_ROWS], trui_best[TRUI_ROWS], trui_by[TRUI_ROWS];

void() TrickGuide_Register;
void() TrPlay_Reset;
void(float id, float done) TrPlay_Select;
float tl_board;
void() TrickUI_Init =
{
	TrickGuide_Register();
	// CSQC_Parse_StuffCmd would consume unrelated server commands too.
	registercommand("wos_trhud");
	registercommand("wos_trlist");
	registercommand("wos_trrow");
	registercommand("tricks");
	registercommand("wos_traction"); registercommand("wos_trmissing"); registercommand("wos_trnew");
	registercommand("wos_trboard"); registercommand("wos_trrank"); registercommand("wos_trview");
	registercommand("trcam"); registercommand("trpause"); registercommand("trstop");
	registercommand("wos_trnote"); registercommand("wos_trroute"); registercommand("wos_trmark");
	registercommand("wos_trsum"); registercommand("wos_trfeed"); registercommand("wos_trcur");
	registercommand("wos_trtop"); registercommand("wos_trtopn"); registercommand("wos_trstep");
	registercvar("cl_trickguide", "2", CVAR_ARCHIVE);
};

float() TrickUI_Map =
{
	return !strncmp(serverkey("map"), "surf_trick_", 11);
};

float() TrickUI_Live = { return TrickUI_Map() && strlen(serverkey("fs_tricks")); };

// P2618: the first key bound to a command, for hints, or `fallback` when none is.
string(string cmd, string fallback) TrickUI_Key =
{
	local string k;
	local float sp;
	k = findkeysforcommandex(cmd);
	sp = strstrofs(k, " ", 0);
	if (sp > 0) k = substring(k, 0, sp);
	return strlen(k) ? strtoupper(k) : fallback;
};

void() TrickUI_Close =
{
	if (!trui_open) return;
	trui_open = tl_board = FALSE;
	UI_CursorRelease(UIC_TRICKS);
	if (!UI_CursorHeld()) sui_reset_actions();
};

void() TrickUI_Clear =
{
	TrickUI_Close();
	TrPlay_Reset();
	trui_state = trui_keys = trui_hituntil = trui_routeid = trui_marked = trui_noteat = 0;
	trui_goalmodel = trui_prevmodel = trui_hitmodel = trui_rn = 0;
	if (strlen(trui_pend)) strunzone(trui_pend);
	trui_pend = ""; trui_pendat = 0;
	if (strlen(trui_note)) strunzone(trui_note);
	trui_note = "";
};

float() TrickUI_Busy =
{
	return UI_CursorHeld() != (trui_open ? UIC_TRICKS : 0) || chat_typing || sc_held || rec_sb_open;
};

float(float field, float lo, float hi) TrickUI_Uint =
{
	local string s;
	local float i, c, n;
	s = argv(field);
	if (!strlen(s) || strlen(s) > 8) return FALSE;
	for (i = 0; i < strlen(s); ++i)
	{
		c = str2chr(s, i);
		if (c < '0' || c > '9') return FALSE;
	}
	n = stof(s);
	return n >= lo && n <= hi;
};

float(string s, float query) TrickUI_Token =
{
	local float i, c;
	if (!strlen(s) || strlen(s) > (query ? 32 : 96)) return FALSE;
	for (i = 0; i < strlen(s); ++i)
	{
		c = str2chr(s, i);
		if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-') continue;
		if (query) return FALSE;
		if (c >= 'A' && c <= 'Z') continue;
		if (strstrofs("_.+'!#", substring(s, i, 1), 0) < 0) return FALSE;
	}
	return TRUE;
};

float(float field) TrickUI_CapOK =
{
	return VM_NumberToken(argv(field)) && stof(argv(field)) >= -1 && stof(argv(field)) <= 5000;
};

string(float cap) TrickUI_Cap =
{
	return cap >= 0 ? sprintf("Cap %g", cap) : "No cap";
};

string(float ms) TrickUI_Best =
{
	return ms ? strcat("PB ", Time_MsString((int)ms)) : "No PB";
};

void(float argc) TrickUI_HudRecord =
{
	local float i, done, route, state, epoch;
	local string line;
	if (!TrickUI_Uint(7, 0, TRUI_COMPLETE)) return;
	if (!stof(argv(7))) { TrickUI_Clear(); return; }
	if (!TrickUI_Uint(1, 1, 999999) || !TrickUI_Uint(3, 1, 9999) || !TrickUI_Uint(2, 0, stof(argv(3))) ||
	    !TrickUI_Uint(4, 0, 99) || !TrickUI_CapOK(5) || !TrickUI_Uint(6, 0, 16777215) ||
	    !TrickUI_Uint(13, 0, 16777215) || !TrickUI_Token(argv(11), FALSE) || !TrickUI_Token(argv(12), FALSE)) return;
	for (i = 8; i <= 10; ++i)
	{
		if (!VM_NumberToken(argv(i))) return;
		if (fabs(stof(argv(i))) > 131072) return;
	}
	for (i = 14; i < min(argc, 23); ++i)
	{
		if (!VM_NumberToken(argv(i)) || fabs(stof(argv(i))) > 131072) return;
		if ((i < 17 || i > 19) && stof(argv(i)) < 0) return;
	}
	if (argc == 25) if (!TrickUI_Uint(23, 0, 9999) || !TrickUI_Uint(24, 0, 9999)) return;
	done = stof(argv(2)); route = stof(argv(1)); state = stof(argv(7));
	// P2631: a retry lands on the start, so the server's next command says "on start" at once. Drawing
	// the record between them flashed "Start: ..", the start zone and a green hit on every reset.
	if (!trui_settling) if (state == TRUI_READY && !done && route == trui_route && trui_state)
	{
		TrPlay_Select(route, 0);
		PE_ExpectAt(cltime, servercommandframe - 2, "the server placed the player at a trick start");
		if (strlen(trui_pend)) strunzone(trui_pend);
		line = "";
		for (i = 0; i < argc; ++i) line = strcat(line, i ? " " : "", argv(i));
		trui_pend = strzone(line); trui_pendat = cltime + 0.25;
		return;
	}
	trui_pendat = 0;
	epoch = cltime - stof(argv(6)) * 0.001;
	if (state == TRUI_RUNNING)
		if (trui_state != TRUI_RUNNING || route != trui_route || done < trui_done || fabs(epoch - trui_epoch) > 0.25 || epoch < trui_epoch - 0.015)
			trui_epoch = epoch;     // else keep it: arrival jitter at each gate made the clock and ghost hop
	if (!done || done <= trui_done || route != trui_route || !trui_state || state == TRUI_FAILED) trui_hituntil = 0;
	else if (done == trui_done + 1)
	{
		trui_hit = trui_goal; trui_hithalf = trui_half; trui_hitmodel = trui_goalmodel;
		trui_hituntil = cltime + 1.15;
	}
	trui_half = trui_previewhalf = '0 0 0';
	trui_goalmodel = trui_prevmodel = 0;
	if (argc == 25) { trui_goalmodel = stof(argv(23)); trui_prevmodel = stof(argv(24)); }
	if (argc >= 23)
	{
		trui_half = [stof(argv(14)), stof(argv(15)), stof(argv(16))];
		trui_preview = [stof(argv(17)), stof(argv(18)), stof(argv(19))];
		trui_previewhalf = [stof(argv(20)), stof(argv(21)), stof(argv(22))];
	}
	TrPlay_Select(route, done);
	dprint(sprintf("trick hud: route %.0f step %g state %g\n", route, max(0, done - 1), state));
	trui_route = route; trui_done = done; trui_total = stof(argv(3)); trui_tier = stof(argv(4));
	trui_cap = stof(argv(5)); trui_elapsed = stof(argv(6));
	trui_state = state; trui_pb = stof(argv(13));
	trui_goal = [stof(argv(8)), stof(argv(9)), stof(argv(10))];
	if (trui_title != "") strunzone(trui_title);
	if (trui_target != "") strunzone(trui_target);
	trui_title = strzone(strreplace("_", " ", argv(11)));
	trui_target = strzone(strreplace("_", " ", argv(12)));
	// The server chooses the spawn point. Expect its snapshot correction
	// on selection/retry, not on first contact or during the route.
	if (trui_state == TRUI_READY && !trui_done && !trui_settling)
		PE_ExpectAt(cltime, servercommandframe - 2, "the server placed the player at a trick start");
	if (trui_watchid == route)
	{
		trui_watchid = 0;
		if (cltime < trui_watchuntil) TrPlay_Record(trui_watchcode);
	}
};

// Off the start after all (a held load, a blocked spot): show it.
void() TrickUI_Settle =
{
	local float n;
	if (!trui_pendat || cltime < trui_pendat) return;
	n = tokenizebyseparator(trui_pend, " ");
	trui_settling = TRUE;
	TrickUI_HudRecord(n);
	trui_settling = FALSE;
};

#include "cl_trickplay.qc"

void() TrickUI_ListRecord =
{
	if (!TrickUI_Uint(2, 1, 999999) || !TrickUI_Uint(1, 1, stof(argv(2))) ||
	    !TrickUI_Uint(3, 0, 999999) || !TrickUI_Token(argv(4), TRUE) || TrickUI_Busy() || tl_watch || tl_hold) return;
	if (tl_want) TrPlay_Stop();
	trui_page = stof(argv(1)); trui_pages = stof(argv(2)); trui_count = stof(argv(3));
	if (trui_query != "") strunzone(trui_query);
	trui_query = strzone(argv(4));
	trui_rows = trui_selected = 0;
	tl_board = FALSE;
	trui_open = TRUE;
	sui_reset_actions();
	UI_CursorClaim(UIC_TRICKS);
};

string(float total) TrickUI_Steps =
{
	return total == 2 ? "1 step" : sprintf("%g steps", total - 1);
};

void() TrickUI_RowRecord =
{
	local float i;
	local string detail;
	if (!trui_open || trui_rows >= TRUI_ROWS || trui_rows >= trui_count) return;
	if (!TrickUI_Uint(1, 1, 999999) || !TrickUI_Uint(2, 0, 99) || !TrickUI_Uint(3, 1, 9999) ||
	    !TrickUI_CapOK(4) || !TrickUI_Uint(5, 0, 16777215) || !TrickUI_Uint(6, 0, 1) ||
	    !TrickUI_Token(argv(7), FALSE) || !TrickUI_Token(argv(8), FALSE)) return;
	for (i = 0; i < trui_rows; ++i)
		if (trui_id[i] == stof(argv(1))) return;
	trui_id[i] = stof(argv(1)); trui_fav[i] = stof(argv(6));
	if (trui_name[i] != "")
	{
		strunzone(trui_name[i]); strunzone(trui_detail[i]); strunzone(trui_best[i]); strunzone(trui_by[i]);
	}
	detail = sprintf("%s    %s    #%s", TrickUI_Steps(stof(argv(3))), TrickUI_Cap(stof(argv(4))), argv(1));
	trui_rowtier[i] = stof(argv(2)); trui_haspb[i] = stof(argv(5)) > 0;
	trui_by[i] = strzone(strcat("by ", strreplace("_", " ", argv(8))));
	trui_name[i] = strzone(strreplace("_", " ", argv(7)));
	trui_detail[i] = strzone(detail);
	trui_best[i] = strzone(TrickUI_Best(stof(argv(5))));
	++trui_rows;
};

void(float page, string query) TrickUI_Request =
{
	if (page < 1 || page > 999999 || !TrickUI_Token(query, TRUE)) return;
	localcmd(sprintf("cmd trlist %.0f %s\n", page, query));
};

#include "cl_trickboard.qc"

// P2618: a note the HUD shows for a few seconds (the console has the server's own copy).
float(string s) TrickUI_NoteOK =
{
	local float i, c;
	if (!strlen(s) || strlen(s) > 200) return FALSE;
	for (i = 0; i < strlen(s); ++i)
	{
		c = str2chr(s, i);
		if (c < 32 || c > 126) return FALSE;
	}
	return TRUE;
};

void(string text) TrickUI_Note =
{
	if (strlen(trui_note)) strunzone(trui_note);
	trui_note = strzone(text); trui_noteat = cltime;
};

#include "cl_tricktab.qc"

float(string cmd, float argc) TrickUI_Extra =
{
	local float i, ok;
	if (strcmp(cmd, "wos_trnote") && strcmp(cmd, "wos_trroute") && strcmp(cmd, "wos_trmark") && !TrTab_Owns(cmd)) return FALSE;
	if (!TrickUI_Map()) return TRUE;
	if (!strcmp(cmd, "wos_trnote")) { if (argc == 2 && TrickUI_NoteOK(argv(1))) TrickUI_Note(argv(1)); return TRUE; }
	if (!strcmp(cmd, "wos_trmark")) { if (argc == 2 && TrickUI_Uint(1, 0, 1)) trui_marked = stof(argv(1)); return TRUE; }
	if (!strcmp(cmd, "wos_trroute"))
	{
		if (argc != 8 || !TrickUI_Uint(1, 1, 999999) || !TrickUI_Uint(3, 2, TRUI_STEPS) || !TrickUI_Uint(2, 0, stof(argv(3)) - 1) || !TrickUI_Uint(4, 0, 9999)) return TRUE;
		ok = TRUE;
		for (i = 5; i <= 7; ++i) if (!VM_NumberToken(argv(i)) || fabs(stof(argv(i))) > 131072) ok = FALSE;
		if (!ok) return TRUE;
		i = stof(argv(2));
		if (!i) { trui_routeid = stof(argv(1)); trui_rn = 0; }
		if (trui_routeid != stof(argv(1)) || i != trui_rn) return TRUE;
		trui_rmodel[i] = stof(argv(4)); trui_rcentre[i] = [stof(argv(5)), stof(argv(6)), stof(argv(7))];
		trui_rn = i + 1;
		return TRUE;
	}
	TrTab_Command(cmd, argc);
	return TRUE;
};

float(float argc) TrickUI_Command =
{
	local string cmd;
	cmd = argv(0);
	if (!strcmp(cmd, "trcam") || !strcmp(cmd, "trpause") || !strcmp(cmd, "trstop"))
	{
		if (tl_watch)
		{
			if (!strcmp(cmd, "trcam")) TrPlay_Camera();
			else if (!strcmp(cmd, "trpause")) TrPlay_Pause();
			else TrPlay_Stop();
		}
		return TRUE;
	}
	if (TrUI_LineCommand(cmd, argc)) return TRUE;
	if (TrickUI_Extra(cmd, argc)) return TRUE;
	if (strcmp(cmd, "tricks") && strcmp(cmd, "wos_trhud") && strcmp(cmd, "wos_trlist") && strcmp(cmd, "wos_trrow")) return FALSE;
	if (!TrickUI_Map()) return TRUE;
	if (!strcmp(cmd, "tricks"))
	{
		if (tl_watch || tl_hold || tl_want) TrPlay_Stop();
		if (argc == 2) TrickUI_Request(1, strtolower(argv(1)));
		else if (trui_open) TrickUI_Close(); else TrickUI_Request(1, "all");
	}
	else if (!strcmp(cmd, "wos_trhud") && (argc == 14 || argc == 23 || argc == 25)) TrickUI_HudRecord(argc);
	else if (!strcmp(cmd, "wos_trlist") && argc == 5) TrickUI_ListRecord();
	else if (!strcmp(cmd, "wos_trrow") && argc == 9) TrickUI_RowRecord();
	return TRUE;
};

void(float retry) TrickUI_End =
{
	if (!trui_state) return;
	localcmd(retry ? "cmd trretry\n" : "cmd troff\n");
	TrickUI_Close();
};

void(float row, float fav) TrickUI_Pick =
{
	if (row < 0 || row >= trui_rows) return;
	if (fav)
	{
		localcmd(sprintf("cmd trfav %.0f\n", trui_id[row]));
		TrickUI_Request(trui_page, trui_query);
		return;
	}
	localcmd(sprintf("cmd trpick %.0f\n", trui_id[row]));
	TrickUI_Close();
};

void(float delta) TrickUI_Page =
{
	if (tl_board) { if (tl_page + delta <= tl_pages) TrUI_Standings(tl_sort, tl_page + delta); return; }
	if (trui_page + delta >= 1 && trui_page + delta <= trui_pages) TrickUI_Request(trui_page + delta, trui_query);
};

string(float i) TrickUI_Filter =
{
	if (i == 0) return "all";
	if (i == 1) return "mine";
	if (i == 2) return "unbeaten";
	if (i == 3) return "fav";
	return sprintf("t%.0f", i - 3);
};

float() TrickUI_NextFilter =
{
	local float i;
	for (i = 0; i < 13; ++i)
		if (!strcmp(trui_query, TrickUI_Filter(i))) return i == 12 ? 0 : i + 1;
	return 0;
};

float(float key) TrickUI_KeyBit =
{
	if (key >= '1' && key <= '6') return bitshift(1, key - '1');
	if (key == K_ESCAPE) return 64;
	if (key == K_ENTER) return 128;
	if (key == K_TAB) return 256;
	if (key == 'f') return 512;
	if (key == 'r') return 1024;
	if (key == 'o') return 2048;
	if (key == K_LEFTARROW) return 4096;
	if (key == K_RIGHTARROW) return 8192;
	if (key == K_UPARROW) return 16384;
	if (key == K_DOWNARROW) return 32768;
	return 0;
};

float(float ev, float key, float ch, float dev) TrickUI_Input =
{
	local float bit;
	if (!tl_watch && !trui_open && !trui_keys) return FALSE;
	bit = TrickUI_KeyBit(key);
	// Retain paired releases and repeats after a pick closes the browser.
	if (ev == IE_KEYDOWN || ev == IE_KEYUP)
	if (trui_keys & bit)
	{
		if (ev == IE_KEYUP) trui_keys -= bit;
		return TRUE;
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
		if (ev == IE_KEYDOWN) _sui_mouse_move(_cursor_position, FALSE);
		sui_input_event(ev, key, ch, dev);
		return TRUE;
	}
	if (ev != IE_KEYDOWN) return FALSE;
	if (key == K_MOUSE2) { TrickUI_Close(); return TRUE; }
	if (key == K_MWHEELUP || key == K_MWHEELDOWN) { TrickUI_Page(key == K_MWHEELUP ? -1 : 1); return TRUE; }
	if (!bit || chat_rep) return FALSE;
	trui_keys = trui_keys | bit;
	if (key == K_ESCAPE) TrickUI_Close();
	else if (tl_board && key == K_TAB) TrUI_Standings(tl_sort == 2 ? 0 : tl_sort + 1, 1);
	else if (tl_board && key != K_LEFTARROW && key != K_RIGHTARROW) return TRUE;
	else if (key == K_TAB) TrickUI_Request(1, TrickUI_Filter(TrickUI_NextFilter()));
	else if (key == K_LEFTARROW || key == K_RIGHTARROW) TrickUI_Page(key == K_LEFTARROW ? -1 : 1);
	else if (key == K_UPARROW || key == K_DOWNARROW)
		trui_selected = bound(0, trui_selected + (key == K_UPARROW ? -1 : 1), max(0, trui_rows - 1));
	else if (key == 'r' || key == 'o') TrickUI_End(key == 'r');
	else if (key == K_ENTER || key == 'f') TrickUI_Pick(trui_selected, key == 'f');
	else TrickUI_Pick(key - '1', FALSE);
	return TRUE;
};

#include "cl_trickguide.qc"

void(vector scr) TrickUI_Browser =
{
	local vector p, at, size;
	local float u, small, i, next, active, row, fav, page, filter, close, retry, off, guide, random;
	local string id, label;
	if (!trui_open) return;
	if (TrickUI_Busy()) { TrickUI_Close(); return; }
	Font_Set(ui_font_ui);
	u = min(bound(17, 9 * ui_cv_scale, 24), scr_x / 46, scr_y / 37);
	small = Font_Px(max(0.75 * u, 11));     // P2618: UK_Scale's small size, a rung under the names
	size = [44, 35, 0] * u;
	p = (scr - size) * 0.5;
	if (tl_board) { TrUI_Board(scr, p, size, u, small); return; }
	row = filter = -1; fav = page = retry = off = 0;
	sui_begin(scr_x, scr_y);
	sui_style_panel(p, size, 0.75 * u, 0.98);
	UK_Text(p + '1 0.8 0' * u, u * 1.3, "Trick Surf", SUI_THEME_TEXT, 1);
	label = sprintf("%g %s   /   Page %g of %g", trui_count, trui_count == 1 ? "trick" : "tricks", trui_page, trui_pages);
	if (strcmp(trui_query, "all")) label = strcat(trui_query, "   /   ", label);
	UK_TextR(p + '39.7 1.1 0' * u, small, UK_Fit(label, 21.5 * u, small), SUI_THEME_DIM, 1);
	// P2618: chip labels at the snapped size (Gfx_Chip draws its label size as given).
	random = Gfx_Chip("trui_random", p + '9.6 0.55 0' * u, '6.6 2 0' * u, 0.5 * u, "Random", small, FALSE, TRUE);
	close = Gfx_Chip("trui_close", p + '41 0.5 0' * u, '2 2 0' * u, u, "X", Font_Px(u), FALSE, TRUE);
	at = p + '1 3 0' * u;
	UK_SegWell(at, '42 2 0' * u);
	next = TrickUI_NextFilter();
	for (i = 0; i < 5; ++i)
	{
		label = TrickUI_Filter(i);
		active = !strcmp(trui_query, label);
		if (i == 4)
		{
			active = (next > 4 || !strcmp(trui_query, "t9"));
			label = active ? strcat("Tier ", substring(trui_query, 1, -1), " >") : "Tier >";
			if (active) UK_Fill(at + '0.6 0.72 0' * u, '0.5 0.5 0' * u, 0.25 * u, UK_TierColour(stof(substring(trui_query, 1, -1))), 1);
		}
		else if (i == 3) label = "Favourites";
		else if (i == 2) label = "Unbeaten";
		else label = i == 1 ? "Mine" : "All tricks";
		if (UK_Seg(sprintf("trui_filter%g", i), at, '8.4 2 0' * u, label, small, active))
			filter = (i == 4 && active && next > 4) ? next : i;
		at_x += 8.4 * u;
	}
	at = p + '1 5.6 0' * u;
	if (!trui_rows) UK_Text(at + '0.6 1 0' * u, u, trui_count ? "Waiting for tricks..." : "No matches. Try another filter.", SUI_THEME_DIM, 1);
	for (i = 0; i < trui_rows; ++i)
	{
		id = sprintf("trui_pick%.0f", trui_id[i]);
		sui_action_element(at, '36 3.1 0' * u, id, sui_noop);
		sui_roundbox(at, '36 3.1 0' * u, 0.38 * u, sui_is_hovered(id) ? SUI_THEME_HOVER :
		             (i == trui_selected ? SUI_THEME_SELECTED : SUI_THEME_WELL), 1);
		// P2631: one job per colour. Tier its own; name bright; facts dim; key and author muted; your PB sky.
		UK_Text(at + '0.7 1 0' * u, u, ftos(i + 1), SUI_THEME_MUTED, 1);
		UK_Fill(at + '2.2 0.55 0' * u, [max(2, floor(0.16 * u)), 2 * u], 1, UK_TierColour(trui_rowtier[i]), 1);
		UK_Text(at + '2.9 0.4 0' * u, u, UK_Fit(trui_name[i], 24 * u, u), SUI_THEME_TEXT, 1);
		label = sprintf("T%g", trui_rowtier[i]);
		UK_Text(at + '2.9 1.8 0' * u, small, label, UK_TierColour(trui_rowtier[i]), 1);
		UK_Text(at + '4.9 1.8 0' * u, small, trui_detail[i], SUI_THEME_DIM, 1);
		UK_TextR(at + '35.2 1.8 0' * u, small, UK_Fit(trui_by[i], 30 * u - UK_TextW(trui_detail[i], small), small), SUI_THEME_MUTED, 1);
		UK_TextR(at + '35.2 0.45 0' * u, small, trui_best[i], trui_haspb[i] ? SUI_THEME_ACCENT : SUI_THEME_MUTED, 1);
		if (sui_is_clicked(id)) row = i;
		if (Gfx_Chip(sprintf("trui_fav%.0f", trui_id[i]), at + '36.5 0 0' * u, '5.5 3.1 0' * u,
		             0.4 * u, trui_fav[i] ? "Saved" : "+ Fav", small, trui_fav[i], TRUE))
		{
			row = i; fav = TRUE;
		}
		at_y += 3.5 * u;
	}
	at = p + '1 26.9 0' * u;
	if (Gfx_Chip("trui_prev", at, '7 2.2 0' * u, 0.5 * u, "< Prev", small, FALSE, trui_page > 1)) page = -1;
	if (Gfx_Chip("trui_next", at + '7.5 0 0' * u, '7 2.2 0' * u, 0.5 * u, "Next >", small, FALSE, trui_page < trui_pages)) page = 1;
	guide = TrickGuide_Mode();
	label = (guide == 2) ? "Route guide" : (guide ? "Boxes only" : "Guide off");
	if (Gfx_Chip("trui_guide", at + '15 0 0' * u, '8.5 2.2 0' * u, 0.5 * u, label, small, guide, TRUE))
		cvar_set("cl_trickguide", guide == 2 ? "1" : (guide ? "0" : "2"));
	retry = Gfx_Chip("trui_retry", at + '24 0 0' * u, '8.5 2.2 0' * u, 0.5 * u, "Retry (R)", small, FALSE, trui_state);
	off = Gfx_Chip("trui_off", at + '33 0 0' * u, '9 2.2 0' * u, 0.5 * u, "Stop (O)", small, FALSE, trui_state);
	label = sprintf("1-6: pick    Arrows: row / page    F: favourite    Esc: close    %s opens this    !tricks <word> searches", TrickUI_Key("+stagewheel", "B"));
	TrUI_Controls(p + '1 29.9 0' * u, u, small);
	UK_Text(p + '1 33 0' * u, small, UK_Fit(label, 42 * u, small), SUI_THEME_MUTED, 1);
	sui_end();
	Font_Reset();
	if (close) TrickUI_Close();
	else if (random) { localcmd("cmd trrandom\n"); TrickUI_Close(); }
	else if (retry || off) TrickUI_End(retry);
	else if (filter >= 0) TrickUI_Request(1, TrickUI_Filter(filter));
	else if (page) TrickUI_Page(page);
	else if (row >= 0) TrickUI_Pick(row, fav);
};

// Wire counts include the start (step 0); only the contacts after it fill the bar.
void(vector at, float w, float u, vector col) TrickUI_Progress =
{
	local float i, n, gap, size, h, done;
	local vector fill;
	h = max(3, floor(u * 0.23)); gap = max(2, floor(u * 0.18)); n = trui_total - 1;
	if (n < 1) return;
	done = max(0, trui_done - 1);
	if (n > 24)
	{
		UK_Fill(at, [w, h], h * 0.5, SUI_THEME_EDGE_HI, 1);
		if (done) UK_Fill(at, [w * done / n, h], h * 0.5, col, 1);
		return;
	}
	size = (w + gap) / n;
	for (i = 0; i < n; ++i)
	{
		fill = i < done ? TRG_HIT : SUI_THEME_EDGE_HI;
		if (trui_done && i == done) fill = col;
		UK_Fill(at + [i*size, 0], [size - gap, h], h * 0.5, fill, (trui_done && i == done) ? 1 : 0.78);
	}
};

// P2618: the server's last note under the panel, fading after six seconds.
// P2631: wrapped to three lines at word breaks, not cut to one.
string trui_wrap[3];
float(string text, float w, float sz) TrickUI_Wrap =
{
	local float n, i, words, lines;
	local string line, word, test;
	words = tokenizebyseparator(text, " ");
	lines = 0; line = "";
	for (i = 0; i < words && lines < 3; ++i)
	{
		word = argv(i);
		test = strlen(line) ? strcat(line, " ", word) : word;
		if (strlen(line) && UK_TextW(test, sz) > w)
		{
			trui_wrap[lines] = line; ++lines; line = word;
		}
		else line = test;
	}
	if (lines < 3 && strlen(line)) { trui_wrap[lines] = line; ++lines; }
	n = lines;
	if (i < words || UK_TextW(trui_wrap[n - 1], sz) > w) trui_wrap[n - 1] = UK_Fit(strcat(trui_wrap[n - 1], " ..."), w, sz);
	return n;
};

// The largest native size, from `big` down to `small`, that shows all of `s`.
float(string s, float w, float big, float small) TrickUI_FitSize =
{
	local float sz;
	for (sz = Font_Px(big); sz > small; sz = Font_Px(sz - 4))
		if (UK_TextW(s, sz) <= w) return sz;
	return small;
};

void(vector at, float w, float u, float small) TrickUI_NoteStrip =
{
	local float a, h, n, i, lh;
	a = bound(0, 6.5 - (cltime - trui_noteat), 1);
	if (a <= 0 || !strlen(trui_note)) return;
	n = TrickUI_Wrap(trui_note, w - u * 1.2, small);
	lh = floor(small * 1.3);
	h = floor(small * 0.8) * 2 + lh * n;
	sui_style_panel(at, [w, h], u * 0.45, 0.9 * a);
	for (i = 0; i < n; ++i)
		UK_Text([at_x + floor(u * 0.6), at_y + floor(small * 0.8) + lh * i], small, trui_wrap[i], SUI_THEME_TEXT, a);
};

// No trick chosen on a live Trick Surf map: how to start, with the keys as bound.
void(vector scr, float u, float small) TrickUI_Idle =
{
	local vector p;
	local float w, h, x;
	w = 22 * u; h = floor(4.6 * u);
	p = [floor(scr_x - 24.8 * u), floor(scr_y * 0.22), 0];
	sui_style_panel(p, [w + 1.8*u, h], u*0.65, 0.9);
	UK_Text(p + [0.9*u, 0.7*u], u, "Trick Surf", SUI_THEME_TEXT, 1);
	UK_TextR(p + [w + 0.9*u, 0.8*u], small, sprintf("%g tricks", stof(serverkey("fs_tricks"))), SUI_THEME_DIM, 1);
	x = p_x + w + 0.9*u;
	x = UK_Hint(x, p_y + 2.6*u, small, "Tab", "Overview");
	UK_Hint(x, p_y + 2.6*u, small, TrickUI_Key("+stagewheel", "B"), "Choose a trick");
	TrickUI_NoteStrip(p + [0, h + 0.4*u], w + 1.8*u, u, small);
};

void(vector scr) TrickUI_Hud =
{
	local vector p, col, d, ang, at;
	local string label, bearing, info;
	local float u, ms, small, yaw, w, h, active, line, space, x, sz;
	if (trui_open || UI_CursorHeld() || Spec_Active() || rec_wt_on) return;
	Font_Set(ui_font_ui);
	u = Font_Px(min(bound(16, ui_cv_scale * 10, 26), scr_y / 34, scr_x / 53));
	small = Font_Px(u * 0.84);
	if (!trui_state)
	{
		if (TrickUI_Live()) TrickUI_Idle(scr, u, small);
		Font_Reset();
		return;
	}
	active = (trui_state <= TRUI_RUNNING);
	col = active ? TRG_GOAL : (trui_state == TRUI_COMPLETE ? TRG_HIT : SUI_THEME_BAD);
	if (TrickGuide_Mode() && trui_state != TRUI_FAILED) TrickGuide_Draw(scr, u);
	ms = trui_elapsed;
	if (trui_state == TRUI_RUNNING) ms = 1000 * max(0, cltime - trui_epoch);
	line = (tl_line || tl_ghost || tl_loading);    // P2631: reserved, so the panel keeps its height
	w = 22 * u; h = (line ? 9.8 : 7.7) * u;
	p = [floor(scr_x - 24.8 * u), floor(scr_y * 0.22), 0];
	sui_style_panel(p, [w + 1.8*u, h], u*0.65, 0.94);
	at = p + '0.9 0.7 0' * u;
	Font_Set(ui_font_mono);
	info = Time_MsString((int)ms);
	space = UK_TextW(info, 1.12*u);
	UK_TextR(at + [w, 0], 1.12*u, info, SUI_THEME_TEXT, 1);
	Font_Set(ui_font_ui);
	x = 0;
	if (trui_tier)
	{
		label = sprintf("T%g", trui_tier);
		UK_Text(at + [0, 0.08*u], u, label, UK_TierColour(trui_tier), 1);
		x = UK_TextW(label, u) + 0.6*u;
	}
	sz = TrickUI_FitSize(trui_title, w - space - 0.6*u - x, u, small);
	UK_Text(at + [x, 0.08*u + floor((u - sz) * 0.5)], sz, UK_Fit(trui_title, w - space - 0.6*u - x, sz), SUI_THEME_TEXT, 1);
	TrickUI_Progress(at + [0, 1.65*u], w, u, col);
	at_y += 2.38*u;
	label = trui_state == TRUI_COMPLETE ? "Complete" : "Attempt failed";
	if (active) label = sprintf("%s %g: %s", trui_done ? "Next" : "Start", trui_done, trui_target);
	info = sprintf("%g / %g", max(0, trui_done - 1), trui_total - 1);
	space = UK_TextW(info, u);
	sz = TrickUI_FitSize(label, w - space - 0.6*u, 1.13*u, small);
	UK_Text(at + [0, floor((Font_Px(1.13*u) - sz) * 0.5)], sz, UK_Fit(label, w - space - 0.6*u, sz), col, 1);
	UK_TextR(at + [w, 0.1*u], u, info, SUI_THEME_TEXT, 1);
	at_y += 1.56*u;
	label = "";
	if (active)
	{
		d = trui_goal - getproperty(VF_ORIGIN);
		ang = getproperty(VF_ANGLES);
		yaw = anglemod(vectoyaw(d) - ang_y + 180) - 180;
		bearing = fabs(yaw) > 145 ? "Behind" : (yaw < -18 ? "Right" : (yaw > 18 ? "Left" : "Ahead"));
		label = sprintf("%s  %.0f u", bearing, vlen(d));
		if (fabs(d_z) >= 2) label = strcat(label, sprintf("     %s %.0f u", d_z > 0 ? "Up" : "Down", fabs(d_z)));
	}
	if (strlen(label)) UK_Text(at, small, label, SUI_THEME_TEXT, 1);
	else
	{	// P2618: the keys as bound, not chat words
		x = UK_Hint(at_x + w, at_y, small, "Tab", "Overview");
		x = UK_Hint(x, at_y, small, TrickUI_Key("+stagewheel", "B"), "Tricks");
		UK_Hint(x, at_y, small, TrickUI_Key("reset", "R"), "Retry");
	}
	at_y += 1.36*u;
	UK_Text(at, small, trui_marked ? strcat(TrickUI_Cap(trui_cap), "    Your start spot") : TrickUI_Cap(trui_cap), SUI_THEME_DIM, 1);
	UK_TextR(at + [w, 0], small, trui_tier ? TrickUI_Best(trui_pb) : "Warm-up", SUI_THEME_DIM, 1);
	if (line)
	{
		UK_Rule(at + [0, 1.35*u], w);
		at_y += 1.87*u;
		info = tl_loading ? "Loading..." : "";
		label = tl_line ? (tl_loading ? "Route guide" : "No recorded line yet") : "Line off";
		if (TrPlay_Has(tl_line))
		{
			label = sprintf("%s   %s", TrPlay_Kind(tl_line), tl_names[tl_line]);
			info = Time_MsString((int)tl_duration[tl_line]);
		}
		if (tl_ghost) info = strcat(info, tl_ghost == TL_WR ? "    #1 ghost" : "    PB ghost");
		space = UK_TextW(info, small);
		UK_Text(at, small, UK_Fit(label, w - space - 0.6*u, small), TrPlay_Has(tl_line) ? TrPlay_Colour(tl_line) : SUI_THEME_DIM, 1);
		UK_TextR(at + [w, 0], small, info, tl_ghost ? TrPlay_Colour(tl_ghost) : SUI_THEME_TEXT, 1);
	}
	TrickUI_NoteStrip(p + [0, h + 0.4*u], w + 1.8*u, u, small);
	Font_Reset();
};
