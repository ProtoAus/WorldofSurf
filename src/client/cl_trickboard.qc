// P2612: records share the trick browser's cursor claim and key-release handling.
void(float sort, float page) TrUI_Standings =
{
	if (trui_state && page >= 1) localcmd(sprintf("cmd trboard %.0f %.0f\n", sort, page));
};

void(float delta) TrUI_Turn =
{
	if (tl_page + delta >= 1 && tl_page + delta <= tl_pages) TrUI_Standings(tl_sort, tl_page + delta);
};

float(string cmd, float argc) TrUI_LineCommand =
{
	local float i, kind;
	if (strcmp(cmd, "wos_trboard") && strcmp(cmd, "wos_trrank") && strcmp(cmd, "wos_trview") && strcmp(cmd, "wos_traction") && strcmp(cmd, "wos_trmissing") && strcmp(cmd, "wos_trnew")) return FALSE;
	if (!trui_state || !TrickUI_Map()) return TRUE;
	if (!strcmp(cmd, "wos_trview"))
	{
		if (argc == 3 && TrickUI_Uint(1, 0, 999999) && TrickUI_Uint(2, 1, 999999)) TrPlay_Ack(stof(argv(1)), stof(argv(2)));
		return TRUE;
	}
	if (!strcmp(cmd, "wos_traction"))
	{
		if (argc == 3 && TrickUI_Uint(1, 1, 3) && TrickUI_Uint(2, 0, 2)) TrPlay_Action(stof(argv(1)), stof(argv(2)));
		return TRUE;
	}
	if (!TrickUI_Uint(1, trui_route, trui_route)) return TRUE;
	if (!strcmp(cmd, "wos_trmissing") || !strcmp(cmd, "wos_trnew"))
	{
		if (argc != 3 || !TrickUI_Uint(2, 1, TL_REC)) return TRUE;
		kind = stof(argv(2));
		if (kind == TL_WR) tl_none = !strcmp(cmd, "wos_trmissing");
		if (!strcmp(cmd, "wos_trmissing")) TrPlay_Missing(kind);
		else tl_dirty[kind] = TRUE;
		return TRUE;
	}
	if (!strcmp(cmd, "wos_trboard"))
	{
		if (argc != 6 || !TrickUI_Uint(2, 0, 2) || !TrickUI_Uint(3, 1, 43) || !TrickUI_Uint(4, 1, 43) || !TrickUI_Uint(5, 0, 256)) return TRUE;
		if (TrickUI_Busy() || tl_watch || stof(argv(4)) != max(1, ceil(stof(argv(5))/6)) || stof(argv(3)) > stof(argv(4))) return TRUE;
		if (tl_want) TrPlay_Stop();
		tl_sort = stof(argv(2)); tl_page = stof(argv(3)); tl_pages = stof(argv(4)); tl_players = stof(argv(5)); tl_rows = 0;
		tl_board = trui_open = TRUE; UI_CursorClaim(UIC_TRICKS); sui_reset_actions();
		return TRUE;
	}
	if (!tl_board || argc != 8 || tl_rows >= 6 || !TrickUI_Uint(2, 1, tl_players) || !TrickUI_Token(argv(3), FALSE) || !TrickUI_Uint(4, 1, 16777215) || !TrickUI_Uint(5, 0, 999999) || !TrickUI_Uint(6, 1, 16777215) || !TrickUI_Uint(7, 0, 1)) return TRUE;
	if (stof(argv(2)) != (tl_page-1)*6 + tl_rows + 1) return TRUE;
	i = tl_rows; ++tl_rows;
	if (strlen(tl_rowname[i])) strunzone(tl_rowname[i]);
	tl_rowname[i] = strzone(argv(3)); tl_rank[i] = stof(argv(2)); tl_time[i] = stof(argv(4)); tl_speed[i] = stof(argv(5)); tl_finishes[i] = stof(argv(6)); tl_play[i] = stof(argv(7));
	return TRUE;
};

void(vector at, float u, float small) TrUI_Controls =
{
	local float i, action, option;
	local string label;
	action = 0;
	if (!trui_state)
	{
		UK_Text(at + '0 0.55 0' * u, small, "Pick a trick for records, lines, ghosts and replays.", SUI_THEME_DIM, 1);
		return;
	}
	if (Gfx_Chip("tr_records", at, '8 2.2 0' * u, 0.5*u, tl_board ? "< Tricks" : "Records", small, tl_board, TRUE))
	{
		if (tl_board) TrList_Open("");
		else TrUI_Standings(0, 1);
	}
	for (i = 1; i <= 4; ++i)
	{
		option = 0;
		if (i == 1) { option = tl_line; label = strcat("Line: ", option == TL_WR ? "#1" : (option ? "PB" : "off")); }
		else if (i == 2) { option = tl_ghost; label = strcat("Ghost: ", option == TL_WR ? "#1" : (option ? "PB" : "off")); }
		else label = i == 3 ? "Watch #1" : "Watch PB";
		if (UK_ButtonEx(sprintf("tr_control%g", i), at + [8.5*u*i, 0], '8 2.2 0' * u, label, small,
		                i == 3 ? UK_ACCENT : UK_PLAIN, TRUE, option)) action = i;
	}
	if (action == 1) TrPlay_Action(1, tl_line == 2 ? 0 : tl_line + 1);
	if (action == 2) TrPlay_Action(2, tl_ghost == 2 ? 0 : tl_ghost + 1);
	if (action >= 3) TrPlay_Action(3, action - 2);
};

void(vector scr, vector p, vector size, float u, float small) TrUI_Board =
{
	local float i, close, page, rows, footer, watch, hot;
	local vector at;
	local string label;
	// Fit the last page and empty boards to the data, not six blank rows.
	rows = tl_players ? min(6, tl_players - (tl_page-1)*6) : 2;
	footer = 8.9 + 3.13*rows;
	size_y = (footer + (tl_pages > 1 ? 8.1 : 5.1))*u;
	p_y = floor((scr_y - size_y) * 0.5);
	sui_begin(scr_x, scr_y);
	sui_style_panel(p, size, u*0.75, 0.98);
	UK_Text(p + '1 0.8 0'*u, u*1.15, UK_Fit(trui_title, 27*u, u*1.15), SUI_THEME_TEXT, 1);
	UK_Text(p + '1 2.38 0'*u, small, "Trick Surf   /   Lobby records", SUI_THEME_DIM, 1);
	label = sprintf("%g %s", tl_players, tl_players == 1 ? "player" : "players");
	if (tl_pages > 1) label = strcat(label, sprintf("   /   %g of %g", tl_page, tl_pages));
	UK_TextR(p + '40 1 0'*u, small, label, SUI_THEME_DIM, 1);
	close = Gfx_Chip("tr_bclose", p + '41 0.5 0'*u, '2 2 0'*u, u, "X", Font_Px(u), FALSE, TRUE);
	at = p + '1 3.9 0'*u;
	UK_SegWell(at, '42 2.2 0'*u);
	for (i = 0; i < 3; ++i)
	{
		label = i == 0 ? "Fastest time" : (i == 1 ? "Exit speed" : "Most finishes");
		if (UK_Seg(sprintf("tr_sort%g", i), at + [i*14*u, 0], '14 2.2 0'*u, label, small, i == tl_sort)) TrUI_Standings(i, 1);
	}
	at = p + '1 6.92 0'*u;
	UK_Text(at + '0.7 0 0'*u, small, "Rank", SUI_THEME_DIM, 1);
	UK_Text(at + '4 0 0'*u, small, "Player", SUI_THEME_DIM, 1);
	UK_TextR(at + '26 0 0'*u, small, "Best time", SUI_THEME_DIM, 1);
	UK_TextR(at + '34 0 0'*u, small, "Best u/s", SUI_THEME_DIM, 1);
	UK_TextR(at + '41 0 0'*u, small, "Finishes", SUI_THEME_DIM, 1);
	at_y += 1.5*u;
	if (!tl_players)
	{
		UK_TextC(at + '21 1.65 0'*u, u, "No finishes yet", SUI_THEME_TEXT, 1);
		UK_TextC(at + '21 3.3 0'*u, small, "Finish this trick to set the first line.", SUI_THEME_DIM, 1);
	}
	watch = 0;
	for (i = 0; i < tl_rows; ++i)
	{
		// P2631: a row with a recording plays it.
		hot = FALSE;
		if (tl_play[i])
		{
			label = sprintf("tr_row%g", i);
			sui_action_element(at, '42 2.85 0'*u, label, sui_noop);
			hot = sui_is_hovered(label);
			if (sui_is_clicked(label)) watch = tl_sort * 1000 + tl_rank[i];
		}
		sui_roundbox(at, '42 2.85 0'*u, 0.4*u, hot ? SUI_THEME_HOVER : (tl_rank[i] == 1 ? SUI_THEME_SELECTED : SUI_THEME_WELL), 1);
		UK_Text(at + '0.7 0.85 0'*u, u, ftos(tl_rank[i]), UK_RankColour(tl_rank[i]), 1);
		UK_Text(at + '4 0.85 0'*u, u, UK_Fit(tl_rowname[i], (hot ? 10 : 14)*u, u), SUI_THEME_TEXT, 1);
		if (hot) UK_TextR(at + '19 0.95 0'*u, small, "Watch", SUI_THEME_ACCENT, 1);
		UK_TextR(at + '26 0.85 0'*u, u, Time_MsString((int)tl_time[i]), tl_sort == 0 ? SUI_THEME_ACCENT : SUI_THEME_TEXT, 1);
		UK_TextR(at + '34 0.85 0'*u, u, ftos(tl_speed[i]), tl_sort == 1 ? SUI_THEME_ACCENT : SUI_THEME_TEXT, 1);
		UK_TextR(at + '41 0.85 0'*u, u, ftos(tl_finishes[i]), tl_sort == 2 ? SUI_THEME_ACCENT : SUI_THEME_TEXT, 1);
		at_y += 3.13*u;
	}
	page = 0;
	at = p + [1, footer, 0]*u;
	if (tl_pages > 1)
	{
		if (Gfx_Chip("tr_bprev", at, '7 2.2 0'*u, 0.5*u, "< Prev", small, FALSE, tl_page > 1)) page = -1;
		if (Gfx_Chip("tr_bnext", at + '7.5 0 0'*u, '7 2.2 0'*u, 0.5*u, "Next >", small, FALSE, tl_page < tl_pages)) page = 1;
		at_y += 3*u;
	}
	TrUI_Controls(at, u, small);
	UK_Text(at + '0 3.1 0'*u, small, "Click a run to watch it.    #1 is the fastest recording, PB your own best.", SUI_THEME_DIM, 1);
	sui_end(); Font_Reset();
	if (close) TrickUI_Close();
	else if (watch) TrPlay_Record(watch);
	else if (page) TrUI_Turn(page);
};
