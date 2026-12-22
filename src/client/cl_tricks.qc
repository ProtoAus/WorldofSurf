// P2600/P2609: the server owns the route, clock and catalogue. Keep one page and two targets.
#define UIC_TRICKS 262144
#define TRUI_ROWS 6
#define TRUI_READY 1
#define TRUI_RUNNING 2
#define TRUI_FAILED 3
#define TRUI_COMPLETE 4
float trui_state, trui_done, trui_total, trui_tier, trui_cap, trui_elapsed, trui_stamp, trui_pb;
vector trui_goal, trui_half, trui_preview, trui_previewhalf;
vector trui_hit, trui_hithalf;
float trui_hituntil, trui_route;
string trui_title, trui_target;
float trui_open, trui_page, trui_pages, trui_count, trui_rows, trui_selected, trui_keys;
string trui_query;
float trui_id[TRUI_ROWS], trui_fav[TRUI_ROWS];
string trui_name[TRUI_ROWS], trui_detail[TRUI_ROWS], trui_best[TRUI_ROWS];

void() TrickGuide_Register;
void() TrPlay_Reset;
void(float id, float done) TrPlay_Select;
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
	registercvar("cl_trickguide", "2", CVAR_ARCHIVE);
};

float() TrickUI_Map =
{
	return !strncmp(serverkey("map"), "surf_trick_", 11);
};

void() TrickUI_Close =
{
	if (!trui_open) return;
	trui_open = FALSE;
	UI_CursorRelease(UIC_TRICKS);
	if (!UI_CursorHeld()) sui_reset_actions();
};

void() TrickUI_Clear =
{
	TrickUI_Close();
	TrPlay_Reset();
	trui_state = trui_keys = trui_hituntil = 0;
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
	local float i, done, route;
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
	for (i = 14; i < argc; ++i)
	{
		if (!VM_NumberToken(argv(i)) || fabs(stof(argv(i))) > 131072) return;
		if ((i < 17 || i > 19) && stof(argv(i)) < 0) return;
	}
	done = stof(argv(2)); route = stof(argv(1));
	if (!done || route != trui_route || !trui_state || stof(argv(7)) == TRUI_FAILED) trui_hituntil = 0;
	else if (done == trui_done + 1)
	{
		trui_hit = trui_goal; trui_hithalf = trui_half;
		trui_hituntil = cltime + 1.15;
	}
	trui_half = trui_previewhalf = '0 0 0';
	if (argc == 23)
	{
		trui_half = [stof(argv(14)), stof(argv(15)), stof(argv(16))];
		trui_preview = [stof(argv(17)), stof(argv(18)), stof(argv(19))];
		trui_previewhalf = [stof(argv(20)), stof(argv(21)), stof(argv(22))];
	}
	TrPlay_Select(route, done);
	trui_route = route; trui_done = done; trui_total = stof(argv(3)); trui_tier = stof(argv(4));
	trui_cap = stof(argv(5)); trui_elapsed = stof(argv(6)); trui_stamp = time;
	trui_state = stof(argv(7)); trui_pb = stof(argv(13));
	trui_goal = [stof(argv(8)), stof(argv(9)), stof(argv(10))];
	if (trui_title != "") strunzone(trui_title);
	if (trui_target != "") strunzone(trui_target);
	trui_title = strzone(strreplace("_", " ", argv(11)));
	trui_target = strzone(strreplace("_", " ", argv(12)));
	// The server chooses the spawn point. Expect its snapshot correction
	// on selection/retry, not on first contact or during the route.
	if (trui_state == TRUI_READY && !trui_done)
		PE_ExpectAt(cltime, servercommandframe - 2, "the server placed the player at a trick start");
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
		strunzone(trui_name[i]); strunzone(trui_detail[i]); strunzone(trui_best[i]);
	}
	detail = sprintf("#%s    T%.0f    %.0f steps    %s    by %s", argv(1), stof(argv(2)), stof(argv(3)),
	                 TrickUI_Cap(stof(argv(4))), strreplace("_", " ", argv(8)));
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

float(float argc) TrickUI_Command =
{
	local string cmd;
	cmd = argv(0);
	if (!strcmp(cmd, "trcam") || !strcmp(cmd, "trpause") || !strcmp(cmd, "trstop"))
	{
		if (tl_watch)
		{
			if (!strcmp(cmd, "trcam")) { tl_camera = 3 - tl_camera; TrCam_Clear(); }
			else if (!strcmp(cmd, "trpause")) tl_pause = !tl_pause;
			else TrPlay_Stop();
		}
		return TRUE;
	}
	if (TrUI_LineCommand(cmd, argc)) return TRUE;
	if (strcmp(cmd, "tricks") && strcmp(cmd, "wos_trhud") && strcmp(cmd, "wos_trlist") && strcmp(cmd, "wos_trrow")) return FALSE;
	if (!TrickUI_Map()) return TRUE;
	if (!strcmp(cmd, "tricks"))
	{
		if (tl_watch || tl_hold || tl_want) TrPlay_Stop();
		if (argc == 2) TrickUI_Request(1, strtolower(argv(1)));
		else if (trui_open) TrickUI_Close(); else TrickUI_Request(1, "all");
	}
	else if (!strcmp(cmd, "wos_trhud") && (argc == 14 || argc == 23)) TrickUI_HudRecord(argc);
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
	if (TrPlay_Key(ev, key)) return TRUE;
	if (!trui_open && !trui_keys) return FALSE;
	bit = TrickUI_KeyBit(key);
	// Retain paired releases and repeats after a pick closes the browser.
	if (ev == IE_KEYDOWN || ev == IE_KEYUP)
	if (trui_keys & bit)
	{
		if (ev == IE_KEYUP) trui_keys -= bit;
		return TRUE;
	}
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
	local float u, small, i, next, active, row, fav, page, filter, close, retry, off, guide;
	local string id, label;
	if (!trui_open) return;
	if (TrickUI_Busy()) { TrickUI_Close(); return; }
	Font_Set(ui_font_ui);
	u = min(bound(17, 9 * ui_cv_scale, 24), scr_x / 46, scr_y / 37);
	small = Font_Px(0.82 * u);
	size = [44, 35, 0] * u;
	p = (scr - size) * 0.5;
	if (tl_board) { TrUI_Board(scr, p, size, u, small); return; }
	row = filter = -1; fav = page = retry = off = 0;
	sui_begin(scr_x, scr_y);
	sui_style_panel(p, size, 0.75 * u, 0.98);
	UK_Text(p + '1 0.8 0' * u, u * 1.3, "Trick Surf", SUI_THEME_TEXT, 1);
	label = sprintf("%.0f %s   /   %s   /   Page %.0f of %.0f", trui_count, trui_count == 1 ? "trick" : "tricks", trui_query, trui_page, trui_pages);
	UK_TextR(p + '39.7 1.1 0' * u, small, UK_Fit(label, 27 * u, small), SUI_THEME_DIM, 1);
	close = Gfx_Chip("trui_close", p + '41 0.5 0' * u, '2 2 0' * u, u, "X", u, FALSE, TRUE);
	at = p + '1 3 0' * u;
	next = TrickUI_NextFilter();
	for (i = 0; i < 5; ++i)
	{
		label = TrickUI_Filter(i);
		active = !strcmp(trui_query, label);
		if (i == 4)
		{
			active = (next > 4 || !strcmp(trui_query, "t9"));
			label = active ? strcat("Tier ", substring(trui_query, 1, -1), " >") : "Tier >";
		}
		if (i == 3) label = "Favourites";
		if (Gfx_Chip(sprintf("trui_filter%g", i), at, '8 2 0' * u, 0.5 * u, label, small, active, TRUE))
			filter = (i == 4 && active && next > 4) ? next : i;
		at_x += 8.5 * u;
	}
	at = p + '1 5.6 0' * u;
	if (!trui_rows) UK_Text(at + '0.6 1 0' * u, u, trui_count ? "Waiting for tricks..." : "No matches. Try another filter.", SUI_THEME_DIM, 1);
	for (i = 0; i < trui_rows; ++i)
	{
		id = sprintf("trui_pick%.0f", trui_id[i]);
		sui_action_element(at, '36 3.1 0' * u, id, sui_noop);
		sui_roundbox(at, '36 3.1 0' * u, 0.38 * u, sui_is_hovered(id) ? SUI_THEME_HOVER :
		             (i == trui_selected ? SUI_THEME_SELECTED : SUI_THEME_WELL), 1);
		UK_Text(at + '0.7 1 0' * u, u, ftos(i + 1), SUI_THEME_ACCENT, 1);
		UK_Text(at + '2.5 0.4 0' * u, u, UK_Fit(trui_name[i], 22 * u, u), SUI_THEME_TEXT, 1);
		UK_Text(at + '2.5 1.75 0' * u, small, UK_Fit(trui_detail[i], 32.5 * u, small), SUI_THEME_DIM, 1);
		UK_TextR(at + '35.2 0.45 0' * u, small, trui_best[i], SUI_THEME_ACCENT, 1);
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
	label = "1-6: pick    Arrows: row / page    F: favourite    Esc: close    !tricks <search>";
	TrUI_Controls(p, u, small);
	UK_Text(p + '1 33 0' * u, small, UK_Fit(label, 42 * u, small), SUI_THEME_MUTED, 1);
	sui_end();
	Font_Reset();
	if (close) TrickUI_Close();
	else if (retry || off) TrickUI_End(retry);
	else if (filter >= 0) TrickUI_Request(1, TrickUI_Filter(filter));
	else if (page) TrickUI_Page(page);
	else if (row >= 0) TrickUI_Pick(row, fav);
};

void(vector scr) TrickUI_Hud =
{
	local vector p, col, d, ang;
	local string label, bearing;
	local float u, ms, small, yaw;
	if (!trui_state || trui_open || UI_CursorHeld() || Spec_Active() || rec_wt_on) return;
	Font_Set(ui_font_ui);
	u = Font_Px(bound(14, ui_cv_scale * 8, min(22, scr_y / 36)));
	small = Font_Px(0.85 * u);
	p = [scr_x - 24 * u, scr_y * 0.23, 0];
	col = trui_state == TRUI_FAILED ? SUI_THEME_WARN : SUI_THEME_ACCENT;
	if (TrickGuide_Mode() && trui_state != TRUI_FAILED)
	{
		TrickGuide_Draw(scr, u);
		col = (trui_state == TRUI_COMPLETE || trui_hituntil > cltime) ? TRG_HIT : TRG_GOAL;
	}
	ms = trui_elapsed;
	if (trui_state == TRUI_RUNNING) ms += 1000 * max(0, time - trui_stamp);
	drawfill(p, '23 6.65 0' * u, SUI_THEME_WELL, 0.86, 0);
	drawfill(p + '0 6.5 0' * u, [23 * u * trui_done / trui_total, 0.15 * u], col, 1, 0);
	label = trui_tier ? sprintf("T%.0f  %s", trui_tier, trui_title) : trui_title;
	UK_Text(p + '0.6 0.45 0' * u, u, UK_Fit(label, 15 * u, u), SUI_THEME_TEXT, 1);
	UK_TextR(p + '22.4 0.5 0' * u, small, Time_MsString((int)ms), col, 1);
	if (trui_state == TRUI_FAILED) label = "Failed";
	else if (trui_state == TRUI_COMPLETE) label = "Complete";
	else label = strcat(trui_done ? "Next: " : "Start: ", trui_target);
	UK_Text(p + '0.6 2 0' * u, u, UK_Fit(label, 15 * u, u), col, 1);
	UK_TextR(p + '22.4 2 0' * u, u, sprintf("%.0f / %.0f", trui_done, trui_total), SUI_THEME_TEXT, 1);
	UK_Text(p + '0.6 3.55 0' * u, small, TrickUI_Cap(trui_cap), SUI_THEME_DIM, 1);
	UK_TextR(p + '22.4 3.55 0' * u, small, trui_tier ? TrickUI_Best(trui_pb) : "Warm-up", SUI_THEME_DIM, 1);
	label = "!r to retry    /    !tricks to choose";
	if (trui_state <= TRUI_RUNNING)
	{
		d = trui_goal - getproperty(VF_ORIGIN);
		ang = getproperty(VF_ANGLES);
		yaw = anglemod(vectoyaw(d) - ang_y + 180) - 180;
		bearing = fabs(yaw) > 145 ? "Behind" : (yaw < -18 ? "Right" : (yaw > 18 ? "Left" : "Ahead"));
		label = sprintf("%s  %.0f u     %s %.0f u", bearing, vlen(d), d_z > 0 ? "Up" : "Down", fabs(d_z));
	}
	UK_Text(p + '0.6 5 0' * u, small, label, col, 1);
	if (TrPlay_Has(tl_line) || tl_loading || tl_ghost)
	{
		drawfill(p + '0 6.7 0'*u, '23 1.6 0'*u, SUI_THEME_WELL, 0.86, 0);
		label = "Loading recording...";
		if (TrPlay_Has(tl_line)) label = sprintf("%s  %s  %s", TrPlay_Kind(tl_line), tl_names[tl_line], Time_MsString((int)tl_duration[tl_line]));
		else if (!tl_loading) label = "Line off";
		if (tl_ghost) label = strcat(label, tl_ghost == TL_WR ? "  /  #1 ghost" : "  /  PB ghost");
		UK_Text(p + '0.6 7 0'*u, small, UK_Fit(label, 22*u, small), TrPlay_Colour(tl_line), 1);
	}
	Font_Reset();
};
