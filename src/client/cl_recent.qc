// P2395. One visible list per VM: a lobby feed or one player's history.
// Keep only the current page. Never substitute the public feed for an unknown player.
#define RECENT_PAGE 32
float recent_req, recent_offset, recent_sent, recent_state, recent_firsts;
float recent_retry_at;
string recent_who, recent_kind, recent_error;
int recent_root;
vector recent_scroll;
float recent_game, recent_sort, recent_reverse, recent_dirty, recent_visible;
float recent_order[RECENT_PAGE];

void() Recent_Clear =
{
	if (recent_root) json_free(recent_root);
	recent_root = 0i;
	recent_req = recent_state = recent_retry_at = recent_offset = 0;
	recent_error = "";
	recent_dirty = 1;
	recent_visible = 0;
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

// P2407. Index only this reply. JSON handles belong to recent_root, not to the
// view. The server owns pagination and WR filtering; local filters and sorts
// must neither change the server offset nor turn a visible index into a launch.
#define REC_DATE 0
#define REC_MAP 1
#define REC_TIME 2
#define REC_PLAYER 3

float(int a, int b, float played) Recent_Compare =
{
	local string key;
	local int x, y;
	if (recent_sort == REC_TIME)
	{
		key = played ? "seconds" : "ms";
		x = Profile_JsonInteger(json_find_object_child(a, key));
		y = Profile_JsonInteger(json_find_object_child(b, key));
		if (x == y) return 0;
		return x < y ? -1 : 1;
	}
	key = recent_sort == REC_MAP ? "map" : "name";
	return strcasecmp(strdecolorize(json_get_string(json_find_object_child(a, key))),
	                  strdecolorize(json_get_string(json_find_object_child(b, key))));
};

void(int rows, float n, float played) Recent_Index =
{
	local float i, j, cmp;
	local int row;
	local string map;
	recent_dirty = FALSE;
	recent_scroll = '0 0 0';
	recent_visible = 0;
	for (i = 0; i < n; i++)
	{
		row = json_get_child_at_index(rows, i);
		map = strtolower(json_get_string(json_find_object_child(row, "map")));
		if (recent_game == 1 && substring(map, 0, 5) != "surf_") continue;
		if (recent_game == 2 && substring(map, 0, 5) != "bhop_" && map != "agtricks") continue;
		// Stable insertion, at most one small page. Original index is newest first,
		// including for played maps where timestamps are deliberately not sent.
		for (j = recent_visible; j > 0; j--)
		{
			cmp = 1;
			if (recent_sort != REC_DATE)
				cmp = Recent_Compare(row, json_get_child_at_index(rows, recent_order[j - 1]), played);
			if (recent_reverse ? cmp <= 0 : cmp >= 0) break;
			recent_order[j] = recent_order[j - 1];
		}
		recent_order[j] = i;
		recent_visible++;
	}
};

void(vector p, float w, float h, float ts, string title, float col) Recent_Header =
{
	local float on = recent_sort == col;
	local float desc = (col == REC_DATE) != recent_reverse;
	local vector arrow;
	if (on && w > ts * 2)
	{
		title = UK_Fit(title, w - ts - 6, ts);
		arrow = p + [ceil(UK_TextW(title, ts)) + 3, floor((h - ts) * 0.5)];
		if (desc) UK_Tri(arrow, ts, '0.2 0.4 0', '0.8 0.4 0', '0.5 0.75 0', SUI_THEME_ACCENT, 1);
		else      UK_Tri(arrow, ts, '0.2 0.7 0', '0.8 0.7 0', '0.5 0.35 0', SUI_THEME_ACCENT, 1);
	}
	if (UK_Link(sprintf("recent_sort%g", col), p, [w - 5, h], title, ts, on ? SUI_THEME_ACCENT : SUI_THEME_DIM))
	{
		recent_reverse = on ? !recent_reverse : FALSE;
		recent_sort = col;
		recent_dirty = TRUE;
	}
};

// Column starts relative to the left edge, computed once for both headings and rows.
float recent_map_x, recent_time_x, recent_course_x, recent_date_x, recent_play_x, recent_demo_x;
void(vector p, float w, float h, float ts, float feed, float played) Recent_Columns =
{
	local float room, narrow, tiny;
	narrow = w < ts * (feed ? 54 : 42);
	tiny = w < ts * (feed ? 40 : 32);
	recent_play_x = recent_demo_x = w;
#ifdef MENU
	if (!played) recent_demo_x -= ceil(UK_TextW("Demo", ts)) + 6;
	recent_play_x = recent_demo_x - ceil(UK_TextW("Play", ts)) - 12;
#endif
	if (played)
	{
		recent_map_x = ceil(ts * 5);
		recent_time_x = floor((recent_play_x - recent_map_x) * 0.62) + recent_map_x;
		Recent_Header(p + '5 0 0', recent_map_x - 5, h, ts, "Order", REC_DATE);
		Recent_Header(p + [recent_time_x, 0], recent_play_x - recent_time_x, h, ts, "Time played", REC_TIME);
	}
	else
	{
		recent_date_x = recent_play_x - ceil(UK_TextW(tiny ? "00-00" : (narrow ? "00-00 00:00" : "0000-00-00 00:00"), ts)) - 12;
		recent_course_x = recent_date_x - ceil(ts * (tiny ? 4.5 : (narrow ? 5.5 : 7)));
		recent_time_x = recent_course_x - ceil(UK_TextW("WR  0:00:00.000", ts)) - 12;
		room = recent_time_x - 5;
		recent_map_x = 5;
		if (feed)
		{
			recent_map_x += floor(room * 0.40);
			Recent_Header(p + '5 0 0', recent_map_x - 5, h, ts, "Player", REC_PLAYER);
		}
		Recent_Header(p + [recent_time_x, 0], recent_course_x - recent_time_x, h, ts, "Time", REC_TIME);
		Recent_Text(p + [recent_course_x, floor((h - ts) * 0.5)], ts, "Course", SUI_THEME_DIM);
		Recent_Header(p + [recent_date_x, 0], recent_play_x - recent_date_x, h, ts, tiny ? "Date" : "Date (UTC)", REC_DATE);
	}
	Recent_Header(p + [recent_map_x, 0], recent_time_x - recent_map_x, h, ts, "Map", REC_MAP);
	UK_Rule(p + [0, h - 1], w);
};

void(int row, float i, vector p, float width, float ts, float feed, float played) Recent_Row =
{
	local string map, id, who, label, course, date;
	local float leg, track, seg, wr, sec, h, ty, w, hot;
	local int ms;
	local vector col;
	map = json_get_string(json_find_object_child(row, "map"));
	who = json_get_string(json_find_object_child(row, "who"));
	track = json_get_float(json_find_object_child(row, "track"));
	leg = json_get_float(json_find_object_child(row, "leg"));
	seg = !strcmp(json_get_string(json_find_object_child(row, "style")), "segmented");
	wr = json_get_float(json_find_object_child(row, "wr"));
	ms = Profile_JsonInteger(json_find_object_child(row, "ms"));
	h = ceil(ts * 2);
	ty = p_y + floor((h - ts) * 0.5);
	id = sprintf("recent_%g", recent_order[i]);
	// Non-overlapping targets. A row opens its board; only Play and Demo launch.
	w = played ? 0 : recent_map_x;
	sui_action_element(p + [w, 0], [recent_play_x - w - 5, h], strcat(id, "map"), sui_noop);
	hot = sui_is_hovered(strcat(id, "map"));
	if (hot || (i % 2))
		sui_fill(p, [width, h], hot ? SUI_THEME_HOVER : SUI_THEME_WELL, hot ? 0.9 : 0.5, 0);
	if (sui_is_clicked(strcat(id, "map")))
		Profile_BoardPick(map, PFT_OURS, track, leg, seg ? FS_MODE_SEG : 0, 0, who, ms);
#ifdef MENU
	if (feed)
	{
		label = strdecolorize(substring(json_get_string(json_find_object_child(row, "name")), 0, PF_TEXT));
		if (label == "") label = "Player";
		if (UK_Link(strcat(id, "who"), p + '5 0 0', [recent_map_x - 12, h], label, ts, SUI_THEME_TEXT, Profile_IsWho(who)))
			MStats_Player(who);
	}
	if (UK_Link(strcat(id, "play"), p + [recent_play_x, 0], [recent_demo_x - recent_play_x - 6, h], "Play", ts, SUI_THEME_ACCENT))
		Recent_Launch(map, 0, 0);
	if (!played)
	{
		local float rep, live;
		rep = json_get_float(json_find_object_child(row, "rep"));
		live = (rep > 0 && rep < 16777216 && floor(rep) == rep);
		if (UK_Link(strcat(id, "demo"), p + [recent_demo_x, 0], [width - recent_demo_x, h], "Demo", ts,
		            live ? SUI_THEME_ACCENT : SUI_THEME_DIM, live, live ? 1 : 0.5))
			Recent_Launch(map, rep, json_get_float(json_find_object_child(row, "cut")));
	}
#endif
	w = recent_time_x - recent_map_x - 8;
	label = UK_Fit(strdecolorize(substring(map, 0, PF_TEXT)), w, ts);
	Recent_Text([p_x + recent_map_x, ty], ts, label, hot ? SUI_THEME_ACCENT : SUI_THEME_TEXT);
	if (played)
	{
		sec = json_get_float(json_find_object_child(row, "seconds"));
		Recent_Text([p_x + 5, ty], ts, sprintf("%g", recent_offset + recent_order[i] + 1), SUI_THEME_MUTED);
		label = sprintf("%gh %gm %gs", floor(sec / 3600), floor(sec / 60) % 60, sec % 60);
		Recent_Text([p_x + recent_time_x, ty], ts, label, SUI_THEME_TEXT);
		return;
	}
	col = wr ? SUI_THEME_WARN : SUI_THEME_TEXT;
	course = (track || leg) ? Profile_Leg(track, leg) : "Main";
	if (seg) course = strcat(course, " Seg");
	w = recent_date_x - recent_course_x - 5;
	if (UK_TextW(course, ts) > w && (track || leg))
	{
		if (track && leg) course = sprintf("B%g S%g", track, leg);
		else course = sprintf("%s%g", track ? "B" : "S", track ? track : leg);
		if (seg) course = strcat(course, " Seg");
	}
	date = substring(json_get_string(json_find_object_child(row, "date")), 0, 16);
	if (UK_TextW(date, ts) > recent_play_x - recent_date_x - 6) date = substring(date, 5, 11);
	if (UK_TextW(date, ts) > recent_play_x - recent_date_x - 6) date = substring(date, 0, 5);
	Recent_Text([p_x + recent_time_x, ty], ts, wr ? "WR" : "PB", wr ? SUI_THEME_WARN : SUI_THEME_DIM);
	UK_TextR([p_x + recent_course_x - 12, ty], ts, Time_MsString(ms), col, 1);
	Recent_Text([p_x + recent_course_x, ty], ts, UK_Fit(course, w, ts), SUI_THEME_DIM);
	Recent_Text([p_x + recent_date_x, ty], ts, date, SUI_THEME_DIM);
};

void(vector p, vector sz, float ts, string who, float played, float feed) Recent_Draw =
{
	local int rows;
	local float n, i, h, w, more, rowh, x, pad;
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
		recent_sort = REC_DATE;
		recent_reverse = recent_game = 0;
	}
	Recent_Update();
	if (sz_x < 620) ts = min(ts, 12);
	h = ceil(ts * 2);
	w = ceil(UK_TextW("Refresh", ts)) + 8;
	pad = sz_x < 430 ? 8 : 14;
	x = 0;
	if (!played)
	{
		i = UK_Segs("recent_scope", p, h, "All PBs|WRs", 2, recent_firsts, ts, pad);
		if (i >= 0 && i != recent_firsts) { recent_firsts = i; Recent_Ask(0); }
		x = UK_SegsW("All PBs|WRs", 2, ts, pad) + 12;
	}
	i = UK_Segs("recent_game", p + [x, 0], h, "All|Surf|Bhop", 3, recent_game, ts, pad);
	if (i >= 0 && i != recent_game) { recent_game = i; recent_dirty = TRUE; }
	x += UK_SegsW("All|Surf|Bhop", 3, ts, pad) + 14;
	if (UK_Link("recent_refresh", [p_x + sz_x - w, p_y], [w, h], "Refresh", ts,
	            recent_req ? SUI_THEME_DIM : SUI_THEME_ACCENT, !recent_req)) Recent_Ask(0);
	s = played ? "Lobby play  /  Click a map for its board" : "WOS  /  Click a record for its board";
	if (UK_TextW(s, ts) <= sz_x - w - x - 4)
		Recent_Text(p + [x, floor((h - ts) * 0.5)], ts, s, SUI_THEME_MUTED);
	p_y += h + 5;
	rows = json_find_object_child(recent_root, "rows");
	n = json_get_length(rows);
	more = json_get_float(json_find_object_child(recent_root, "more"));
	sz_y -= h + 5;
	if (more || recent_offset)
	{
		sz_y -= h + 4;
		lp = [p_x + sz_x - w * 2 - 5, p_y + sz_y + 4];
		if (UK_Link("recent_prev", lp, [w, h], "Newer", ts, recent_offset ? SUI_THEME_ACCENT : SUI_THEME_DIM, recent_offset && !recent_req))
			{ Recent_Ask(recent_offset - RECENT_PAGE); return; }
		if (UK_Link("recent_next", lp + [w + 5, 0], [w, h], "Older", ts, more ? SUI_THEME_ACCENT : SUI_THEME_DIM, more))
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
	rowh = ceil(ts * 2);
	Recent_Columns(p, sz_x - ts, rowh, ts, feed, played);
	p_y += rowh + 2;
	sz_y -= rowh + 2;
	if (recent_dirty) Recent_Index(rows, n, played);
	if (more || recent_offset)
	{
		s = sprintf("Page %g    %g of %g shown    Sort and filter apply to this page", floor(recent_offset / RECENT_PAGE) + 1, recent_visible, n);
		Recent_Text(p + [0, sz_y + floor(ts * 0.5) + 4], ts, UK_Fit(s, sz_x - 2 * w - 12, ts), SUI_THEME_MUTED);
	}
	if (sz_y < 1) return;
	if (!recent_visible)
	{
		Recent_Text(p + [5, ts], ts, "No matching maps on this page.", SUI_THEME_DIM);
		return;
	}
	if (sz_y >= rowh) sz_y = floor(sz_y / rowh) * rowh;
	sui_list_view_begin("recent_list", p, sz, [sz_x - ts, rowh], recent_visible, recent_scroll, [0, ceil(ts * 0.6)]);
	lp = '0 0 0';
	for (i = sui_list_item(lp); i > -1; i = sui_list_item(lp))
		Recent_Row(json_get_child_at_index(rows, recent_order[i]), i, lp, sz_x - ts, ts, feed, played);
	sui_list_view_end();
};
