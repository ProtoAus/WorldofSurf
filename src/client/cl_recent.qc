// P2395. One visible list per VM: a lobby feed or one player's history.
// Keep only the current page. Never substitute the public feed for an unknown player.
#define RECENT_PAGE 12
float recent_req, recent_offset, recent_sent, recent_state, recent_firsts;
float recent_retry_at;
string recent_who, recent_kind, recent_error;
int recent_root;
vector recent_scroll;

void() Recent_Clear =
{
	if (recent_root) json_free(recent_root);
	recent_root = 0i;
	recent_req = recent_state = recent_retry_at = recent_offset = 0;
	recent_error = "";
	recent_scroll = '0 0 0';
};

void(string message, float delay) Recent_Failed =
{
	recent_state = PFS_FAIL;
	recent_error = message;
	recent_retry_at = delay ? cltime + delay : 0;
};

void(float start) Recent_Ask =
{
	local string query;
	Recent_Clear();
	recent_offset = max(0, start);
	recent_state = Profile_Gate();
	if (recent_state) return;
	query = strcat(cvar_string("lobby_dir"), "/api/board?recent=", recent_kind);
	if (recent_who != "") query = strcat(query, "&player=", recent_who);
	if (recent_firsts) query = strcat(query, "&only=wr");
	recent_sent = cltime;
	recent_req = Profile_Get(sprintf("%s&limit=%g&offset=%g", query, RECENT_PAGE, recent_offset));
	if (recent_req) recent_state = PFS_ASK;
	else Recent_Failed("History unavailable.", 30);
};

void(float code, string data) Recent_Reply =
{
	local int root, rows;
	recent_req = 0;
	if (code == 404 && recent_who != "" && !strcmp(recent_kind, "records"))
	{
		recent_state = PFS_OK;
		return;
	}
	// Pre-P2395 servers read the feed as a board without a map (400),
	// and a player's list as an ordinary profile (200, who but no recent).
	if (code == 400 && recent_who == "")
		return Recent_Failed("History not supported yet.", 60);
	if (code == 404 && recent_who != "")
		return Recent_Failed("No linked lobby history for this player.", 0);
	if (code == 429) return Recent_Failed("Too many requests.", 60);
	if (code == 1 || code == 408 || code >= 500 || (!code && data == ""))
		return Recent_Failed("History unavailable.", 30);
	if (code) return Recent_Failed("Couldn't load history.", 0);
	root = json_parse(data);
	if (!root) return Recent_Failed("Invalid history response.", 0);
	rows = json_find_object_child(root, "rows");
	if (recent_who != "" && rows && json_find_object_child(root, "who") && !json_find_object_child(root, "recent"))
	{
		json_free(root);
		return Recent_Failed("History not supported yet.", 60);
	}
	if (!rows || json_get_length(rows) > RECENT_PAGE || json_get_float(json_find_object_child(root, "v")) != 1 ||
	    strcmp(json_get_string(json_find_object_child(root, "recent")), recent_kind) ||
	    strcmp(json_get_string(json_find_object_child(root, "player")), recent_who) ||
	    strcmp(json_get_string(json_find_object_child(root, "only")), recent_firsts ? "wr" : "") ||
	    json_get_float(json_find_object_child(root, "offset")) != recent_offset)
	{
		json_free(root);
		return Recent_Failed("Invalid history response.", 0);
	}
	recent_root = root;
	recent_state = PFS_OK;
};

// Called only while this list is visible. Recheck consent before every retry.
void() Recent_Update =
{
	local float gate = Profile_Gate();
	if (gate)
	{
		if (recent_state != gate) Recent_Clear();
		recent_state = gate;
		return;
	}
	if (!recent_state || recent_state == PFS_NOTERMS || recent_state == PFS_NODIR)
		Recent_Ask(0);
	else if (recent_req && cltime - recent_sent > PF_DEADLINE)
		Recent_Reply(1, "");
	else if (recent_retry_at && cltime >= recent_retry_at)
		Recent_Ask(recent_offset);
};

string() Recent_Error =
{
	if (!recent_retry_at) return recent_error;
	return sprintf("%s Retrying in %gs.", recent_error, ceil(recent_retry_at - cltime));
};

// Don't round a nearly complete category up to 100%.
string(float done, float total) Profile_Percent =
{
	if (total <= 0) return "--";
	if (done > 0 && 100 * done < total) return "<1%";
	return sprintf("%g%%", floor(100 * done / total));
};

string(float done, float total) Profile_Completion =
{
	return sprintf("%g/%g  %s", done, total, Profile_Percent(done, total));
};

#ifdef MENU
void(string map, float rep, float leg) Recent_Launch =
{
	local float row;
	if (ui_join_busy()) { ui_st_result("Finish or cancel the current join first", 0); return; }
	row = ui_map_index(map);
	if (row < 0 || !Mdl_Made(map, MDL_NAMECH, 64))
	{
		ui_st_result("Map not in this library", -1);
		return;
	}
	if (!strcmp(bufstr_get(ms_enabled, row), "0")) { ui_st_result("This map is unavailable", -1); return; }
	if (ui_dl_holds(map)) return;
	if (rep > 0) ui_demo_pick = strzone(sprintf("%s %.0f %.0f", map, rep, leg));
	ms_selected = row;
	ui_plain_only = TRUE;
	ui_launch_mode(FALSE);
	ui_plain_only = FALSE;
};
#endif

// P2396: the face's baked sizes at whole pixels, as UK_Label draws. sui_text at 10, 11 and 13 resampled
// the 12 px atlas (FONT_UI_SIZES): blocky text in the home menu's Recent records.
void(vector pos, float sz, string text, vector col) Recent_Text =
{
	sz = Font_Px(sz);
	sui_text([floor(pos_x + 0.5), floor(pos_y + 0.5)], [sz, sz], text, col, 1, 0);
};

void(int row, float i, vector p, float width, float ts, float feed, float played) Recent_Row =
{
	local string map, id, who, label, course, stat, name, date;
	local float rep, leg, track, seg, wr, sec, h, right, x, w, small;
	local int ms;
	map = json_get_string(json_find_object_child(row, "map"));
	who = json_get_string(json_find_object_child(row, "who"));
	track = json_get_float(json_find_object_child(row, "track"));
	leg = json_get_float(json_find_object_child(row, "leg"));
	rep = json_get_float(json_find_object_child(row, "rep"));
	seg = !strcmp(json_get_string(json_find_object_child(row, "style")), "segmented");
	wr = json_get_float(json_find_object_child(row, "wr"));
	ms = Profile_JsonInteger(json_find_object_child(row, "ms"));
	h = ceil(ts * 1.8);
	small = Font_Px(max(10, ts - 1));
	right = p_x + width;
	id = sprintf("recent_%g", i);
	if (i % 2) sui_fill(p, [width, h * 2], SUI_THEME_WELL, 0.5, 0);
#ifdef MENU
	if (!played)
	{
		right -= ts * 5;
		if (UK_ButtonEx(strcat(id, "demo"), [right, p_y + h * 0.5], [ts * 5, h], "Demo", ts, UK_PLAIN,
		                rep > 0 && rep < 16777216 && floor(rep) == rep, FALSE))
			Recent_Launch(map, rep, json_get_float(json_find_object_child(row, "cut")));
		right -= 5;
	}
	right -= ts * 4;
	if (UK_ButtonEx(strcat(id, "play"), [right, p_y + h * 0.5], [ts * 4, h], "Play", ts, UK_PLAIN, TRUE, FALSE))
		Recent_Launch(map, 0, 0);
	right -= 5;
#endif
	x = p_x + 5;
	w = right - x;
	if (feed)
	{
		name = strdecolorize(substring(json_get_string(json_find_object_child(row, "name")), 0, PF_TEXT));
		if (name == "") name = "Player";
		label = Chat_Fit(name, floor(w * 0.36) - 8, ts);
#ifdef MENU
		if (UK_ButtonEx(strcat(id, "who"), [x, p_y], [floor(w * 0.36), h], label, ts, UK_PLAIN, Profile_IsWho(who), FALSE))
			MStats_Player(who);
#endif
		x += floor(w * 0.36) + 4;
	}
	label = Chat_Fit(strdecolorize(substring(map, 0, PF_TEXT)), right - x - 8, ts);
	if (UK_ButtonEx(strcat(id, "map"), [x, p_y], [right - x, h], label, ts, UK_PLAIN, TRUE, FALSE))
	{
#ifdef MENU
		Recent_Launch(map, 0, 0);
#else
		Profile_BoardPick(map, PFT_OURS, track, leg, seg ? FS_MODE_SEG : 0, 0, who, ms);
#endif
	}
	if (played)
	{
		sec = json_get_float(json_find_object_child(row, "seconds"));
		stat = sprintf("%gh %gm %gs played", floor(sec / 3600), floor(sec / 60) % 60, sec % 60);
	}
	else
	{
		date = substring(json_get_string(json_find_object_child(row, "date")), 0, 16);
		course = (track || leg) ? Profile_Leg(track, leg) : "Main";
		stat = sprintf("%s  %s   %s%s", wr ? "WR" : "PB", Time_MsString(ms), course, seg ? " Seg" : "");
		if (stringwidth(stat, TRUE, [small, small]) + 10 + stringwidth(date, TRUE, [small, small]) > w)
			date = substring(date, 0, 10);
		x = right - stringwidth(date, TRUE, [small, small]);
		Recent_Text([x, p_y + h * 1.5 - small * 0.5], small, date, SUI_THEME_DIM);
		w = x - p_x - 12;
	}
	Recent_Text([p_x + 5, p_y + h * 1.5 - small * 0.5], small, Chat_Fit(stat, w, small), wr ? SUI_THEME_WARN : SUI_THEME_TEXT);
};

void(vector p, vector sz, float ts, string who, float played, float feed) Recent_Draw =
{
	local int rows;
	local float n, i, h, w, more, rowh;
	local string kind, s;
	local vector lp;
	ts = Font_Px(ts);	// every size and width below is measured at the drawn size
	if (!feed && !Profile_IsWho(who))
	{
		Recent_Text(p, ts, "Link Steam to see your lobby history", SUI_THEME_DIM);
		return;
	}
	kind = played ? "played" : "records";
	if (strcmp(kind, recent_kind) || strcmp(who, recent_who))
	{
		Recent_Clear();
		recent_kind = kind; recent_who = who; recent_firsts = FALSE;
	}
	Recent_Update();
	h = ceil(ts * 2);
	w = min(ts * 6, floor(sz_x / 5));
	if (!played)
	{
		i = UK_Segs("recent_scope", p, h, "All PBs|WRs", 2, recent_firsts, ts, 12);
		if (i >= 0 && i != recent_firsts) { recent_firsts = i; Recent_Ask(0); }
	}
	if (UK_ButtonEx("recent_refresh", [p_x + sz_x - w, p_y], [w, h], "Refresh", ts, UK_PLAIN, !recent_req, FALSE))
		Recent_Ask(0);
	s = played ? "Linked lobby play, newest first" : "WOS  /  Newest first  /  UTC";
	i = played ? 0 : UK_SegsW("All PBs|WRs", 2, ts, 12) + 10;
	Recent_Text([p_x + i, p_y + (h - ts) * 0.5], ts, Chat_Fit(s, sz_x - w - i - 4, ts), SUI_THEME_DIM);
	p_y += h + 5;
	rows = json_find_object_child(recent_root, "rows");
	n = json_get_length(rows);
	more = json_get_float(json_find_object_child(recent_root, "more"));
	sz_y -= h + 5;
	if (more || recent_offset)
	{
		sz_y -= h + 4;
		lp = [p_x + sz_x - w * 2 - 5, p_y + sz_y + 4];
		if (UK_ButtonEx("recent_prev", lp, [w, h], "Newer", ts, UK_PLAIN, recent_offset && !recent_req, FALSE))
			{ Recent_Ask(recent_offset - RECENT_PAGE); return; }
		if (UK_ButtonEx("recent_next", lp + [w + 5, 0], [w, h], "Older", ts, UK_PLAIN, more, FALSE))
			{ Recent_Ask(recent_offset + RECENT_PAGE); return; }
	}
	if (!n)
	{
		s = played ? "No tracked lobby play yet" : "No records yet";
		if (recent_state == PFS_ASK) s = "Loading...";
		if (recent_state == PFS_FAIL) s = Recent_Error();
		if (recent_state == PFS_NOTERMS || recent_state == PFS_NODIR) s = "Online stats are off";
		Recent_Text(p + [0, ts], ts, s, SUI_THEME_DIM);
		return;
	}
	rowh = 2 * ceil(ts * 1.8) + 3;
	sui_list_view_begin("recent_list", p, sz, [sz_x - ts, rowh], n, recent_scroll, [0, ceil(ts * 0.6)]);
	lp = '0 0 0';
	for (i = sui_list_item(lp); i > -1; i = sui_list_item(lp))
		Recent_Row(json_get_child_at_index(rows, i), i, lp, sz_x - ts, ts, feed, played);
	sui_list_view_end();
};
