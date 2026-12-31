// P2618: Trick Surf's TAB overview in place of the race leaderboard (Battle_Board's pattern).
// Players from their *trk keys; your progress, the current route and the lobby's finishes from
// `cmd trtab`, asked every two seconds while the board is up. Text sizes are UK_Scale's ladder.
#define TRT_FEED 8
#define TRT_STEPS 64
float trt_routes, trt_done, trt_favs, trt_feedn, trt_askat, trt_seen;
float trt_tierdone[10], trt_tiertotal[10];
string trt_feedname[TRT_FEED], trt_feedtitle[TRT_FEED];
float trt_feedms[TRT_FEED], trt_feedflags[TRT_FEED], trt_feedage[TRT_FEED], trt_feedat;
float trt_feedid[TRT_FEED], trt_feedkey[TRT_FEED], trt_feedplay[TRT_FEED];
float trt_curid, trt_curpb, trt_curcount, trt_curspeed;
float trt_topid, trt_boardn, trt_mine;
string trt_topname[3];
float trt_topms[3], trt_topcount[3], trt_topplay[3];
float trt_playid, trt_playcode;     // P2631: the run clicked this frame
float trt_stepid, trt_stepn;
string trt_step[TRT_STEPS];

float(string cmd) TrTab_Owns =
{
	return !strcmp(cmd, "wos_trsum") || !strcmp(cmd, "wos_trfeed") || !strcmp(cmd, "wos_trcur")
		|| !strcmp(cmd, "wos_trtop") || !strcmp(cmd, "wos_trtopn") || !strcmp(cmd, "wos_trstep");
};

string(string old, string value) TrTab_Keep =
{
	if (strlen(old)) strunzone(old);
	return strzone(strreplace("_", " ", value));
};

void(string cmd, float argc) TrTab_Command =
{
	local float i;
	if (!strcmp(cmd, "wos_trsum"))
	{
		if (argc != 23 || !TrickUI_Uint(1, 0, 999999) || !TrickUI_Uint(2, 0, 999999) || !TrickUI_Uint(3, 0, 999999) || !TrickUI_Uint(4, 0, TRT_FEED)) return;
		for (i = 5; i < 23; ++i) if (!TrickUI_Uint(i, 0, 999999)) return;
		trt_routes = stof(argv(1)); trt_done = stof(argv(2)); trt_favs = stof(argv(3)); trt_feedn = stof(argv(4));
		for (i = 1; i <= 9; ++i) { trt_tierdone[i] = stof(argv(3 + i * 2)); trt_tiertotal[i] = stof(argv(4 + i * 2)); }
		trt_seen = cltime;
		return;
	}
	if (!strcmp(cmd, "wos_trfeed"))
	{
		if (argc != 10 || !TrickUI_Uint(7, 1, 999999) || !TrickUI_Uint(8, 1, 899999) || !TrickUI_Uint(9, 0, 1) || !TrickUI_Uint(1, 1, TRT_FEED) || !TrickUI_Uint(2, 0, 16777215) || !TrickUI_Uint(3, 0, 3) || !TrickUI_Uint(4, 1, 16777215)
		    || !TrickUI_Token(argv(5), FALSE) || !TrickUI_Token(argv(6), FALSE)) return;
		i = stof(argv(1)) - 1;
		trt_feedname[i] = TrTab_Keep(trt_feedname[i], argv(5)); trt_feedtitle[i] = TrTab_Keep(trt_feedtitle[i], argv(6));
		trt_feedage[i] = stof(argv(2)); trt_feedflags[i] = stof(argv(3)); trt_feedms[i] = stof(argv(4));
		trt_feedid[i] = stof(argv(7)); trt_feedkey[i] = stof(argv(8)); trt_feedplay[i] = stof(argv(9));
		trt_feedat = cltime;
		return;
	}
	if (!strcmp(cmd, "wos_trcur"))
	{
		if (argc != 5 || !TrickUI_Uint(1, 1, 999999) || !TrickUI_Uint(2, 0, 16777215) || !TrickUI_Uint(3, 0, 16777215) || !TrickUI_Uint(4, 0, 999999)) return;
		trt_curid = stof(argv(1)); trt_curpb = stof(argv(2)); trt_curcount = stof(argv(3)); trt_curspeed = stof(argv(4));
		return;
	}
	if (!strcmp(cmd, "wos_trtop"))
	{
		if (argc != 7 || !TrickUI_Uint(6, 0, 1) || !TrickUI_Uint(1, 1, 999999) || !TrickUI_Uint(2, 1, 3) || !TrickUI_Token(argv(3), FALSE) || !TrickUI_Uint(4, 1, 16777215) || !TrickUI_Uint(5, 1, 16777215)) return;
		i = stof(argv(2)) - 1;
		trt_topid = stof(argv(1));
		trt_topname[i] = TrTab_Keep(trt_topname[i], argv(3)); trt_topms[i] = stof(argv(4)); trt_topcount[i] = stof(argv(5)); trt_topplay[i] = stof(argv(6));
		return;
	}
	if (!strcmp(cmd, "wos_trtopn"))
	{
		if (argc != 4 || !TrickUI_Uint(1, 1, 999999) || !TrickUI_Uint(2, 0, 256) || !TrickUI_Uint(3, 0, 256)) return;
		trt_topid = stof(argv(1)); trt_boardn = stof(argv(2)); trt_mine = stof(argv(3));
		return;
	}
	if (!strcmp(cmd, "wos_trstep"))
	{
		if (argc != 4 || !TrickUI_Uint(1, 1, 999999) || !TrickUI_Uint(2, 1, TRT_STEPS) || !TrickUI_Token(argv(3), FALSE)) return;
		i = stof(argv(2)) - 1;
		if (!i || trt_stepid != stof(argv(1))) { trt_stepid = stof(argv(1)); trt_stepn = 0; }
		if (i != trt_stepn) return;
		trt_step[i] = TrTab_Keep(trt_step[i], argv(3));
		trt_stepn = i + 1;
	}
};

float() TrTab_On = { return TrickUI_Live(); };

// "16243 3 19 2 37 Fish": route, cleared, steps, phase, routes finished, title (TrickPublish).
float trt_pid, trt_pnext, trt_ptotal, trt_pphase, trt_pdone;
string trt_ptitle;
float(float slot) TrTab_Player =
{
	local float n;
	n = tokenize(getplayerkeyvalue(slot, "*trk"));
	trt_pid = trt_pnext = trt_ptotal = trt_pphase = trt_pdone = 0; trt_ptitle = "";
	if (n < 5) return FALSE;
	trt_pid = stof(argv(0)); trt_pnext = stof(argv(1)); trt_ptotal = stof(argv(2));
	trt_pphase = stof(argv(3)); trt_pdone = stof(argv(4));
	if (n >= 6) trt_ptitle = strreplace("_", " ", argv(5));
	return TRUE;
};

string(float age) TrTab_Age =
{
	if (age < 60) return "now";
	if (age < 3600) return sprintf("%.0fm", floor(age / 60));
	return sprintf("%.0fh", floor(age / 3600));
};

float trt_righth;   // P2804: how tall the right column came out last frame
float trc_n, trc_cols, trc_skip, trc_first;     // cl_trickcams.qc
vector trc_size;
float(float room, float h) TrCams_Grid;
void(vector p) TrCams_Draw;
float trt_act;      // 1 choose, 2 retry, 3 random, 4 stop, 5 clear start spot (clicked this frame)

void(vector p, float w, float rowh, float rows) TrTab_Players =
{
	local float i, y, me, total, c, ping, nt, more;
	local string nm, s;
	local vector col;
	y = p_y;
	UK_Text([p_x, y], uk_ts, "IN THIS LOBBY", SUI_THEME_MUTED, 1);
	y += floor(uk_ts * 1.7);
	UK_Text([p_x + uk_t * 0.5, y], uk_ts, "Player", SUI_THEME_MUTED, 1);
	UK_Text([p_x + w * 0.36, y], uk_ts, "Trick", SUI_THEME_MUTED, 1);
	UK_TextR([p_x + w - uk_t * 5.8, y], uk_ts, "Step", SUI_THEME_MUTED, 1);
	UK_TextR([p_x + w - uk_t * 3, y], uk_ts, "Done", SUI_THEME_MUTED, 1);
	UK_TextR([p_x + w - uk_t * 0.5, y], uk_ts, "Ping", SUI_THEME_MUTED, 1);
	y += floor(uk_ts * 1.5);
	total = more = 0;
	for (i = 0; i < QP_NET_SLOTS; ++i)
	{
		nm = getplayerkeyvalue(i, "name");
		if (!strlen(nm)) continue;
		if (stof(getplayerkeyvalue(i, "*spectator"))) continue;
		if (total >= rows) { ++more; continue; }
		++total;
		me = (i == player_localnum);
		UK_RowBar([p_x, y], w, rowh, uk_rad * 0.6, me ? SUI_THEME_SELECTED : SUI_THEME_WELL, 0.9);
		c = floor(y + (rowh - uk_t) * 0.5);
		UK_Text([p_x + uk_t * 0.5, c], uk_t, Chat_Fit(nm, w * 0.36 - uk_t, Font_Px(uk_t)), SUI_THEME_TEXT, 1);
		TrTab_Player(i);
		if (trt_pid)
		{
			col = SUI_THEME_TEXT;
			if (trt_pphase == TRUI_RUNNING) col = TRG_GOAL;
			else if (trt_pphase == TRUI_COMPLETE) col = TRG_HIT;
			else if (trt_pphase == TRUI_FAILED) col = SUI_THEME_BAD;
			nt = w * 0.64 - uk_t * 9.4;
			UK_Text([p_x + w * 0.36, c], uk_t, UK_Fit(strlen(trt_ptitle) ? trt_ptitle : sprintf("#%.0f", trt_pid), nt, uk_t), SUI_THEME_TEXT, 1);
			s = sprintf("%g/%g", trt_pnext - 1, trt_ptotal - 1);
			if (trt_pphase == TRUI_READY) s = trt_pnext ? "on start" : "to start";
			if (trt_pphase == TRUI_COMPLETE) s = "done";
			if (trt_pphase == TRUI_FAILED) s = "failed";
			UK_TextR([p_x + w - uk_t * 5.8, c], uk_ts, s, col, 1);
		}
		else UK_Text([p_x + w * 0.36, c], uk_t, "Free surf", SUI_THEME_DIM, 1);
		UK_TextR([p_x + w - uk_t * 3, c], uk_t, ftos(trt_pdone), SUI_THEME_ACCENT, 1);
		ping = stof(getplayerkeyvalue(i, "ping"));
		UK_TextR([p_x + w - uk_t * 0.5, c], uk_ts, ftos(ping), SUI_THEME_DIM, 1);
		y += rowh + 2;
	}
	if (more) UK_Text([p_x + uk_t * 0.5, y + uk_ts * 0.3], uk_ts, sprintf("+%g more", more), SUI_THEME_MUTED, 1);
	if (!total) UK_Text([p_x + uk_t * 0.5, y + uk_t * 0.4], uk_t, "Nobody here yet.", SUI_THEME_DIM, 1);
};

// Your catalogue progress: the whole map, then a bar per tier that has routes.
float(vector p, float w) TrTab_Progress =
{
	local float y, i, col, cols, cw, f, n, bh;
	local vector at;
	y = p_y;
	UK_Text([p_x, y], uk_ts, "YOUR PROGRESS ON THIS MAP", SUI_THEME_MUTED, 1);
	y += floor(uk_ts * 1.7);
	UK_Text([p_x, y], uk_tt, ftos(trt_done), SUI_THEME_TEXT, 1);
	UK_Text([p_x + UK_TextW(ftos(trt_done), uk_tt) + uk_t * 0.4, y + uk_tt - uk_t * 1.15], uk_t,
	        sprintf("of %g tricks%s", trt_routes, trt_favs ? sprintf("    %g favourites", trt_favs) : ""), SUI_THEME_DIM, 1);
	y += floor(uk_tt * 1.4);
	bh = max(3, floor(uk_t * 0.3));
	UK_Fill([p_x, y], [w, bh], bh * 0.5, SUI_THEME_EDGE_HI, 1);
	if (trt_routes && trt_done) UK_Fill([p_x, y], [max(bh, w * trt_done / trt_routes), bh], bh * 0.5, TRG_HIT, 1);
	y += bh + floor(uk_t * 0.9);
	cols = 3; cw = floor((w - uk_t * (cols - 1)) / cols); col = 0;
	for (i = 1; i <= 9; ++i)
	{
		n = trt_tiertotal[i];
		if (!n) continue;
		at = [p_x + col * (cw + uk_t), y];
		UK_Text(at, uk_ts, sprintf("T%g", i), UK_TierColour(i), 1);
		UK_TextR(at + [cw, 0], uk_ts, sprintf("%g / %g", trt_tierdone[i], n), trt_tierdone[i] >= n ? TRG_HIT : SUI_THEME_TEXT, 1);
		f = bound(0, trt_tierdone[i] / n, 1);
		UK_Fill(at + [0, uk_ts * 1.45], [cw, 3], 1.5, SUI_THEME_EDGE_HI, 1);
		if (f > 0) UK_Fill(at + [0, uk_ts * 1.45], [max(3, cw * f), 3], 1.5, UK_TierColour(i), 1);
		if (++col >= cols) { col = 0; y += floor(uk_ts * 2.6); }
	}
	if (col) y += floor(uk_ts * 2.6);
	return y - p_y;
};

// P2631: a run row plays its recording while the board has the mouse. Returns TRUE under the pointer.
float(string id, vector p, float w, float live, float route, float code) TrTab_Run =
{
	local float hot;
	if (!live || !rec_sb_open) return FALSE;
	sui_action_element(p - [uk_ts * 0.4, uk_ts * 0.2, 0], [w + uk_ts * 0.8, floor(uk_ts * 1.45)], id, sui_noop);
	hot = sui_is_hovered(id);
	if (hot) UK_Fill(p - [uk_ts * 0.4, uk_ts * 0.2, 0], [w + uk_ts * 0.8, floor(uk_ts * 1.45)], uk_ts * 0.3, SUI_THEME_HOVER, 1);
	if (sui_is_clicked(id)) { trt_playid = route; trt_playcode = code; }
	return hot;
};

// The selected route: your record, the lobby's three fastest, and the steps around where you are.
float(vector p, float w) TrTab_Current =
{
	local float y, i, first, last, now, x, hot;
	local string s;
	local vector col;
	y = p_y;
	UK_Text([p_x, y], uk_ts, "CURRENT TRICK", SUI_THEME_MUTED, 1);
	y += floor(uk_ts * 1.7);
	if (!trui_state)
	{
		UK_Text([p_x, y], uk_t, "No trick selected.", SUI_THEME_TEXT, 1);
		y += floor(uk_t * 1.5);
		UK_Text([p_x, y], uk_ts, sprintf("Press %s or pick one below to start.", TrickUI_Key("+stagewheel", "B")), SUI_THEME_DIM, 1);
		return y + floor(uk_ts * 2) - p_y;
	}
	UK_Text([p_x, y], uk_t, UK_Fit(trui_title, w, uk_t), SUI_THEME_TEXT, 1);
	y += floor(uk_t * 1.45);
	x = 0;
	if (trui_tier)
	{
		s = sprintf("T%g", trui_tier);
		UK_Text([p_x, y], uk_ts, s, UK_TierColour(trui_tier), 1);
		x = UK_TextW(s, uk_ts) + uk_ts;
	}
	s = trui_tier ? sprintf("%s    %s    #%.0f", TrickUI_Steps(trui_total), TrickUI_Cap(trui_cap), trui_route) : "Warm-up";
	if (trui_marked) s = strcat(s, "    your start spot");
	UK_Text([p_x + x, y], uk_ts, UK_Fit(s, w - x, uk_ts), SUI_THEME_DIM, 1);
	y += floor(uk_ts * 1.9);
	if (trt_curid == trui_route && trt_curcount)
		s = sprintf("Your best %s    %.0f u/s    %g %s", Time_MsString((int)trt_curpb), trt_curspeed, trt_curcount, trt_curcount == 1 ? "finish" : "finishes");
	else s = "No finish of yours yet.";
	UK_Text([p_x, y], uk_ts, UK_Fit(s, w, uk_ts), trt_curcount ? SUI_THEME_ACCENT : SUI_THEME_DIM, 1);
	y += floor(uk_ts * 1.8);
	if (trui_tier)
	{
		if (trt_topid == trui_route && trt_boardn)
		{
			for (i = 0; i < min(3, trt_boardn); ++i)
			{
				hot = TrTab_Run(sprintf("trt_top%g", i), [p_x, y], w, trt_topplay[i], trui_route, i + 1);
				if (hot) UK_TextR([p_x + w - uk_t * 6, y], uk_ts, "Watch", SUI_THEME_ACCENT, 1);
				UK_Text([p_x, y], uk_ts, sprintf("#%g", i + 1), UK_RankColour(i + 1), 1);
				UK_Text([p_x + uk_t * 2.2, y], uk_ts, UK_Fit(trt_topname[i], w * 0.55, uk_ts), SUI_THEME_TEXT, 1);
				UK_TextR([p_x + w, y], uk_ts, Time_MsString((int)trt_topms[i]), SUI_THEME_TEXT, 1);
				y += floor(uk_ts * 1.55);
			}
			s = trt_mine ? sprintf("You are #%g of %g in this lobby.", trt_mine, trt_boardn) : sprintf("%g %s on the lobby board.", trt_boardn, trt_boardn == 1 ? "player" : "players");
			UK_Text([p_x, y], uk_ts, s, SUI_THEME_DIM, 1);
		}
		else UK_Text([p_x, y], uk_ts, "No lobby finishes yet. The first sets the record line.", SUI_THEME_DIM, 1);
		y += floor(uk_ts * 2);
	}
	// The route: up to nine steps, the next one in gold.
	if (trt_stepid == trui_route && trt_stepn)
	{
		now = min(trui_done, trt_stepn - 1);
		first = max(0, min(now - 2, trt_stepn - 9)); last = min(trt_stepn - 1, first + 8);
		for (i = first; i <= last; ++i)
		{
			col = SUI_THEME_DIM;
			if (i < trui_done) col = TRG_HIT;
			if (i == trui_done && trui_state <= TRUI_RUNNING) col = TRG_GOAL;
			UK_TextR([p_x + uk_t * 1.6, y], uk_ts, ftos(i), col, 1);
			UK_Text([p_x + uk_t * 2.2, y], uk_ts, UK_Fit(trt_step[i], w - uk_t * 2.2, uk_ts), i == trui_done ? SUI_THEME_TEXT : SUI_THEME_DIM, 1);
			y += floor(uk_ts * 1.45);
		}
		if (last < trt_stepn - 1) { UK_Text([p_x + uk_t * 2.2, y], uk_ts, sprintf("... %g more", trt_stepn - 1 - last), SUI_THEME_MUTED, 1); y += floor(uk_ts * 1.45); }
	}
	return y - p_y;
};

float(vector p, float w) TrTab_Feed =
{
	local float y, i, age, hot;
	local string s;
	y = p_y;
	UK_Text([p_x, y], uk_ts, "RECENT FINISHES HERE", SUI_THEME_MUTED, 1);
	y += floor(uk_ts * 1.7);
	if (!trt_feedn) UK_Text([p_x, y], uk_ts, "None since the map started.", SUI_THEME_DIM, 1);
	for (i = 0; i < trt_feedn; ++i)
	{
		age = trt_feedage[i] + (cltime - trt_feedat);
		hot = TrTab_Run(sprintf("trt_feed%g", i), [p_x, y], w, trt_feedplay[i], trt_feedid[i], TL_FEED + trt_feedkey[i]);
		s = Time_MsString((int)trt_feedms[i]);
		if (hot) s = strcat("Watch  ", s);
		if (trt_feedflags[i] & 2) s = strcat("#1  ", s);
		else if (trt_feedflags[i] & 1) s = strcat("PB  ", s);
		UK_TextR([p_x + w, y], uk_ts, s, hot ? SUI_THEME_ACCENT : ((trt_feedflags[i] & 2) ? SUI_THEME_WARN : SUI_THEME_TEXT), 1);
		UK_Text([p_x, y], uk_ts, UK_Fit(sprintf("%s  %s  %s", TrTab_Age(age), trt_feedname[i], trt_feedtitle[i]), w - UK_TextW(s, uk_ts) - uk_t, uk_ts), SUI_THEME_DIM, 1);
		y += floor(uk_ts * 1.5);
	}
	return y - p_y;
};

void(vector scr) TrTab_Draw =
{
	local float w, h, x0, y0, pad, rowh, lw, rw, n, i, head, foot, left, right, bw, gap, y, cams;
	local string s;
	local vector at;
	UK_Scale(8 * max(1, cvar("hud_scale")));
	pad = uk_pad; rowh = uk_rowh; gap = uk_gap;
	if (cltime >= trt_askat) { trt_askat = cltime + 2; localcmd("cmd trtab\n"); }
	n = 0;
	for (i = 0; i < QP_NET_SLOTS; ++i) if (strlen(getplayerkeyvalue(i, "name"))) ++n;
	head = floor(uk_tt * 2.2); foot = rec_sb_open ? uk_chiph + pad : floor(uk_ts * 2.4);
	left = floor(uk_ts * 3.2) + max(1, n) * (rowh + 2);
	right = max(floor(uk_t * 30), trt_righth);
	h = head + max(left, right) + foot + pad * 2;
	h = min(h, scr_y - 24);
	// P2804 (Lex): narrower, with the next steps' cameras beside it; down to 46 where a screen is short of room.
	w = min(scr_x - 24, uk_t * 50);
	cams = TrCams_Grid(scr_x - 24 - w - gap * 2, h);
	if (!cams) { w = min(w, uk_t * 46); cams = TrCams_Grid(scr_x - 24 - w - gap * 2, h); }
	if (!cams) w = min(scr_x - 24, uk_t * 66);
	lw = floor((w - pad * 3) * 0.55); rw = w - pad * 3 - lw;
	x0 = floor((scr_x - w - (cams ? gap * 2 + trc_cols * (trc_size_x + gap) - gap : 0)) * 0.5); y0 = floor(max(12, (scr_y - h) * 0.4));
	sui_begin(scr_x, scr_y);
	sui_fill('0 0 0', [scr_x, scr_y], '0 0 0', 0.35, 0);
	sui_style_panel([x0, y0], [w, h], uk_rad, 0.96);
	Font_Set(ui_font_display);
	sui_text([x0 + pad, y0 + pad], [Font_Px(uk_tt), Font_Px(uk_tt)], "TRICK SURF", SUI_THEME_TEXT, 1, 0);
	at_x = x0 + pad + stringwidth("TRICK SURF", TRUE, [Font_Px(uk_tt), Font_Px(uk_tt)]) + uk_t;
	Font_Set(ui_font_ui);
	s = strreplace("_", " ", substring(serverkey("map"), 11, -1));
	UK_Text([at_x, y0 + pad + Font_Px(uk_tt) - uk_t * 1.15], uk_t, sprintf("%s    %g tricks", s, stof(serverkey("fs_tricks"))), SUI_THEME_DIM, 1);
	s = "Unranked practice";
	if (MapClock_Left() >= 0) s = strcat(s, "    map ", Time_Clock(ceil(MapClock_Left())));
	UK_TextR([x0 + w - pad, y0 + pad + Font_Px(uk_tt) - uk_t * 1.15], uk_ts, s, SUI_THEME_MUTED, 1);
	y = y0 + pad + head;
	TrTab_Players([x0 + pad, y], lw, rowh, max(1, floor((h - head - foot - pad * 2 - uk_ts * 4.8) / (rowh + 2))));
	at = [x0 + pad * 2 + lw, y];
	trt_playcode = 0;
	at_y += TrTab_Current(at, rw) + gap * 2;
	at_y += TrTab_Progress(at, rw) + gap;
	at_y += TrTab_Feed(at, rw);
	trt_righth = at_y - y + uk_ts;
	if (cams) TrCams_Draw([x0 + w + gap * 2, y0]);
	trt_act = 0;
	y = y0 + h - pad - (rec_sb_open ? uk_chiph : uk_ts);
	if (rec_sb_open)
	{
		bw = floor((w - pad * 2 - gap * 4) / 5);
		at = [x0 + pad, y];
		if (UK_ButtonEx("trt_choose", at, [bw, uk_chiph], strcat("Choose trick  ", TrickUI_Key("+stagewheel", "")), uk_ts, UK_ACCENT, TRUE, FALSE)) trt_act = 1;
		at_x += bw + gap;
		if (UK_ButtonEx("trt_retry", at, [bw, uk_chiph], strcat("Retry  ", TrickUI_Key("reset", "")), uk_ts, UK_PLAIN, trui_state, FALSE)) trt_act = 2;
		at_x += bw + gap;
		if (UK_ButtonEx("trt_random", at, [bw, uk_chiph], "Random trick", uk_ts, UK_PLAIN, TRUE, FALSE)) trt_act = 3;
		at_x += bw + gap;
		if (UK_ButtonEx("trt_spot", at, [bw, uk_chiph], trui_marked ? "Forget start spot" : "Save start spot", uk_ts, UK_PLAIN, trui_state, trui_marked)) trt_act = 5;
		at_x += bw + gap;
		if (UK_ButtonEx("trt_stop", at, [bw, uk_chiph], "Stop", uk_ts, UK_QUIET, trui_state, FALSE)) trt_act = 4;
	}
	else
	{
		s = (cams && trui_rn > trc_n) ? "Right click for the mouse: click a run to watch it, wheel to look along the route" : "Right click for the mouse, then click a run to watch it";
		UK_TextC([x0 + w * 0.5, y], uk_ts, UK_Fit(s, w - pad * 2, uk_ts), SUI_THEME_MUTED, 0.9);
	}
	sui_end();
	Font_Reset();
	if (trt_act == 1) { Scores_Close(); localcmd("tricks\n"); }
	else if (trt_act == 2) { Scores_Close(); localcmd("cmd trretry\n"); }
	else if (trt_act == 3) { Scores_Close(); localcmd("cmd trrandom\n"); }
	else if (trt_act == 4) localcmd("cmd troff\n");
	else if (trt_act == 5) localcmd(trui_marked ? "cmd trstart clear\n" : "cmd trstart set\n");
	else if (trt_playcode)
	{
		Scores_Close();
		if (trui_state && trt_playid == trui_route) TrPlay_Record(trt_playcode);
		else
		{	// another trick's run: pick that trick, then play it (TrickUI_HudRecord)
			trui_watchid = trt_playid; trui_watchcode = trt_playcode; trui_watchuntil = cltime + 2;
			localcmd(sprintf("cmd trpick %.0f\n", trt_playid));
		}
	}
};

// Scores_InputEvent's branch while this board is up (it took right-click and Esc already).
float trt_down;
float(float evtype, float scanx, float chary, float devid) TrTab_Input =
{
	local float bit;
	if (evtype == IE_MOUSEABS)
	{
		sui_input_event(evtype, scanx, chary, devid);
		return TRUE;
	}
	if (evtype != IE_KEYDOWN && evtype != IE_KEYUP) return FALSE;
	if (scanx == K_MWHEELUP || scanx == K_MWHEELDOWN)
	{	// P2804: the cameras along the route
		if (!rec_sb_open || !trc_n) return FALSE;
		if (evtype == IE_KEYDOWN) trc_skip += scanx == K_MWHEELUP ? -1 : 1;
		return TRUE;
	}
	if (scanx != K_MOUSE1 && scanx != K_MOUSE2) return FALSE;
	bit = (scanx == K_MOUSE1) ? 1 : 2;
	if (evtype == IE_KEYUP)
	{
		if (!(trt_down & bit)) return FALSE;
		trt_down -= bit;
		sui_input_event(evtype, scanx, chary, devid);
		return TRUE;
	}
	if (!rec_sb_open) { trt_down -= trt_down & bit; return FALSE; }
	trt_down = trt_down | bit;
	_sui_mouse_move(_cursor_position, FALSE);
	sui_input_event(evtype, scanx, chary, devid);
	return TRUE;
};
