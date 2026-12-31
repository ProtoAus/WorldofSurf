// P2414: lobby Stats, exact-build WOS Clean courses. A reply can arrive
// during a run; only the visible tab parses a page or asks for the next one.
#define PG_PAGE 400
float pfpg_index, pfpg_state, pfpg_req, pfpg_sent, pfpg_count, pfpg_current, pfpg_selected, pfpg_filter, pfpg_matches;
string pfpg_site, pfpg_who, pfpg_body;
strbuf pfpg_names, pfpg_main, pfpg_bonus, pfpg_summary, pfpg_masks, pfpg_match;
vector pfpg_done, pfpg_total, pfpg_scroll, pfpg_grid;

void() Progress_Clear =
{
	if (!pfpg_state) return;
	hash_destroytab(pfpg_index);
	buf_del(pfpg_names); buf_del(pfpg_main); buf_del(pfpg_bonus);
	buf_del(pfpg_summary); buf_del(pfpg_masks); buf_del(pfpg_match);
	strunzone(pfpg_who); strunzone(pfpg_site); strunzone(pfpg_body);
	pfpg_who = pfpg_site = pfpg_body = "";
	pfpg_state = pfpg_req = pfpg_count = pfpg_matches = pfpg_filter = 0;
	pfpg_selected = pfpg_current = -1;
	pfpg_done = pfpg_total = pfpg_scroll = pfpg_grid = '0 0 0';
};

float(float reqid, float code, string body) Progress_Reply =
{
	if (!pfpg_req || reqid != pfpg_req) return FALSE;
	pfpg_req = 0;
	if (code || !strlen(body) || strlen(body) > 524288 || Profile_Gate()
	    || strcmp(pfpg_site, cvar_string("lobby_dir")) || strcmp(pfpg_who, pf_who))
		pfpg_state = PFS_FAIL;
	else pfpg_body = strzone(body);
	return TRUE;
};

// x done, y open, z unresolved. A dash preserves numbering but is not a course.
vector(string bits) Progress_Count =
{
	local float i, c;
	local vector count;
	count = '0 0 0';
	for (i = 0; i < strlen(bits); i += 1)
	{
		c = str2chr(bits, i);
		if (c == '1') count_x += 1;
		else if (c == '0') count_y += 1;
		else if (c == '?') count_z += 1;
		else if (c != '-') return '-1 0 0';
	}
	return count;
};

float(int row) Progress_Add =
{
	local int mn, sn, bn;
	local string name, main, stages, bonuses, summary;
	local vector m, s, b, all;
	local float mask;
	name = json_get_string(json_find_object_child(row, "map"));
	if (!strlen(name) || strlen(name) > 64) return FALSE;
	if (hash_get(pfpg_index, name, -1, EV_FLOAT) >= 0) return FALSE;
	mn = json_find_object_child(row, "main");
	sn = json_find_object_child(row, "stages");
	bn = json_find_object_child(row, "bonuses");
	if (!mn || !sn || !bn || json_get_value_type(mn) || json_get_value_type(sn) || json_get_value_type(bn)) return FALSE;
	main = json_get_string(mn); stages = json_get_string(sn); bonuses = json_get_string(bn);
	if (strlen(main) != 1 || !strcmp(main, "-") || strlen(stages) > 257 || strlen(bonuses) > 65) return FALSE;
	m = Progress_Count(main); s = Progress_Count(stages); b = Progress_Count(bonuses);
	if (m_x < 0 || s_x < 0 || b_x < 0) return FALSE;
	all = m + s + b;
	pfpg_done += [m_x, s_x, b_x];
	pfpg_total += [m_x + m_y, s_x + s_y, b_x + b_y];
	mask = 0;
	if (m_y) mask |= 1;
	if (s_y) mask |= 2;
	if (b_y) mask |= 4;
	if (!all_z && all_x && all_y == 1) mask |= 8;
	summary = sprintf("%g / %g", all_x, all_x + all_y);
	if (all_z) summary = all_x + all_y ? strcat(summary, "  + ?") : "Unknown";
	bufstr_set(pfpg_names, pfpg_count, name);
	bufstr_set(pfpg_main, pfpg_count, strcat(main, stages));
	bufstr_set(pfpg_bonus, pfpg_count, bonuses);
	bufstr_set(pfpg_summary, pfpg_count, summary);
	bufstr_set(pfpg_masks, pfpg_count, ftos(mask));
	hash_add(pfpg_index, name, pfpg_count, HASH_REPLACE | EV_FLOAT);
	pfpg_count += 1;
	return TRUE;
};

// P2483 (Lex: "sort the maps of interest to the top ... stages left should show the maps you've completed stages on
// first"): a filter lists first the maps you have some of its kind done on (stages, bonuses; all courses for Main
// missing and One left), the most complete first, then fewest open; the rest keep the board's order. As the menu's
// Course_Interest (m_courseui.qc).
string(float i, float choice) Progress_Interest =
{
	local string bits;
	local vector n;
	local float frac;
	bits = bufstr_get(pfpg_main, i);                    // main's one character, then the stages
	if (choice == 2) bits = substring(bits, 1, -1);
	else if (choice == 3) bits = bufstr_get(pfpg_bonus, i);
	else bits = strcat(bits, bufstr_get(pfpg_bonus, i));
	n = Progress_Count(bits);
	if (n_x <= 0) return sprintf("1%06.0f%04.0f%06.0f", 999999, 0, i);
	frac = n_x / (n_x + n_y);
	return sprintf("0%06.0f%04.0f%06.0f", floor((1 - frac) * 999999), min(9999, n_y), i);
};

void(float choice) Progress_Filter =
{
	local float i;
	local strbuf order;
	local string key;
	pfpg_filter = choice;
	pfpg_scroll = '0 0 0';
	pfpg_matches = 0;
	order = choice ? buf_create() : -1;
	for (i = 0; i < pfpg_count; i += 1)
	{
		if (choice)
		if (!(stof(bufstr_get(pfpg_masks, i)) & (1 << (choice - 1)))) continue;
		if (choice) bufstr_add(order, Progress_Interest(i, choice), TRUE);
		else bufstr_set(pfpg_match, pfpg_matches, ftos(i));
		pfpg_matches += 1;
	}
	if (!choice) return;
	buf_sort(order, 0, FALSE);
	for (i = 0; i < pfpg_matches; i += 1)
	{
		key = bufstr_get(order, i);
		bufstr_set(pfpg_match, i, ftos(stof(substring(key, strlen(key) - 6, 6))));
	}
	buf_del(order);
};

#define PG_UNKNOWN 6
float(int root) Progress_Page =
{
	local int rows, known, more;
	local float n, i;
	rows = json_find_object_child(root, "rows");
	known = json_find_object_child(root, "player_known");
	more = json_find_object_child(root, "more");
	n = json_get_length(rows);
	if (json_get_float(json_find_object_child(root, "v")) != 1 || json_get_value_type(rows) != 3i
	    || strcmp(json_get_string(json_find_object_child(root, "requested_player")), pfpg_who)
	    || strcmp(json_get_string(json_find_object_child(root, "source")), "wos")
	    || strcmp(json_get_string(json_find_object_child(root, "style")), "clean")
	    || (json_get_value_type(known) != 4i && json_get_value_type(known) != 5i)
	    || (json_get_value_type(more) != 4i && json_get_value_type(more) != 5i)
	    || json_get_value_type(json_find_object_child(root, "offset")) != 1i
	    || json_get_float(json_find_object_child(root, "offset")) != pfpg_count
	    || n > PG_PAGE || pfpg_count + n > 16384 || (!n && json_get_float(more))) return FALSE;
	if (!json_get_float(known))
	{
		pfpg_state = PG_UNKNOWN;
		return TRUE;
	}
	for (i = 0; i < n; i += 1)
		if (!Progress_Add(json_get_child_at_index(rows, (int)i))) return FALSE;
	if (!json_get_float(more))
	{
		pfpg_state = PFS_OK;
		pfpg_current = hash_get(pfpg_index, strtolower(serverkey("map")), -1, EV_FLOAT);
		pfpg_selected = pfpg_current;
		Progress_Filter(0);
	}
	return TRUE;
};

string() Progress_Want =
{
	local int root;
	local float ok, gate;
	local string site;
	gate = Profile_Gate();
	site = cvar_string("lobby_dir");
	if (gate || strcmp(pfpg_site, site) || strcmp(pfpg_who, pf_who)) Progress_Clear();
	if (gate == PFS_NOTERMS) return "Accept the online terms to see progress.";
	if (gate) return "No leaderboard service configured.";
	if (!Profile_IsWho(pf_who)) return "Select a player to see progress.";
	if (pfpg_state == PFS_OK) return "";
	if ((!pfpg_state || pfpg_state == PFS_ASK) && Board_TimerState() == TS_RUNNING) return "Progress will load after this run.";
	if (!pfpg_state)
	{
		pfpg_site = strzone(site); pfpg_who = strzone(pf_who);
		pfpg_index = hash_createtab(4096, EV_FLOAT);
		pfpg_names = buf_create(); pfpg_main = buf_create(); pfpg_bonus = buf_create();
		pfpg_summary = buf_create(); pfpg_masks = buf_create(); pfpg_match = buf_create();
		pfpg_selected = pfpg_current = -1;
		pfpg_state = PFS_ASK;
	}
	if (strlen(pfpg_body))
	{
		root = json_parse(pfpg_body);
		ok = FALSE;
		if (root) { ok = Progress_Page(root); json_free(root); }
		strunzone(pfpg_body); pfpg_body = "";
		if (!ok) pfpg_state = PFS_FAIL;
	}
	if (pfpg_state == PFS_ASK)
	{
		if (!pfpg_req)
		{
			pfpg_sent = cltime;
			pfpg_req = Profile_Get(sprintf("%s/api/board?courses=1&player=%s&offset=%g&limit=%g", site, pfpg_who, pfpg_count, PG_PAGE));
		}
		if (!pfpg_req || cltime - pfpg_sent > PF_DEADLINE) { pfpg_req = 0; pfpg_state = PFS_FAIL; }
	}
	if (pfpg_state == PFS_OK) return "";
	if (pfpg_state == PG_UNKNOWN) return "Player not found. Progress is unknown.";
	if (pfpg_state == PFS_FAIL) return "Progress unavailable. Reopen the card to retry.";
	return sprintf("Loading progress... %g maps", pfpg_count);
};

void(vector p, float w, float fs, string title, float done, float total, vector tint) Progress_Bar =
{
	local string label;
	label = total ? sprintf("%g / %g", done, total) : "Unknown";
	UK_Text(p, fs, title, SUI_THEME_TEXT, 1);
	UK_TextR(p + [w, 0], fs, label, tint, 1);
	sui_fill(p + [0, fs + 3], [w, 3], SUI_THEME_EDGE, 1, 0);
	if (done) sui_fill(p + [0, fs + 3], [ceil(w * done / total), 3], tint, 1, 0);
	if (total) UK_Text(p + [0, fs + 9], fs, sprintf("%g left", total - done), SUI_THEME_MUTED, 1);
};

// Course slots are not contiguous: keep original stage and bonus numbers.
float(vector p, vector sz, float fs, float h) Progress_Grid =
{
	local string name, main, bonus, bits, label, id;
	local float i, c, cells, cols, w, rows, height, line, j, track, leg, done, first;
	local vector lp;
	if (pfpg_selected < 0) return 0;
	name = bufstr_get(pfpg_names, pfpg_selected);
	main = bufstr_get(pfpg_main, pfpg_selected);
	bonus = bufstr_get(pfpg_bonus, pfpg_selected);
	bits = strcat(main, bonus);
	cells = 0;
	for (i = 0; i < strlen(bits); i += 1)
	{
		c = str2chr(bits, i);
		if (c == '0' || c == '1') cells += 1;
	}
	if (!cells || strstrofs(name, ".") >= 0 || strstrofs(name, "+") >= 0)
	{
		UK_Text(p, fs, cells ? "No board link for this map name." : "No confirmed courses.", SUI_THEME_DIM, 1);
		return h;
	}
	first = strstrofs(bits, "0");
	if (first >= 0)
	{
		track = max(0, first - strlen(main) + 1);
		leg = track ? 0 : first;
		label = strcat("Missing: ", Profile_Leg(track, leg), "   >");
		if (UK_Link(strcat("pg_missing_", name), p + [sz_x - fs * 12, 0], [fs * 12, h], label, fs, SUI_THEME_WARN))
			Profile_BoardPick(name, PFT_OURS, track, leg, 0, 0, "", 0i);
	}
	UK_Text(p + [0, floor(fs * 0.5)], fs, UK_Fit("Select a course to open its board", sz_x - fs * 13, fs), SUI_THEME_DIM, 1);
	p_y += h;
	cols = max(1, floor((sz_x - fs) / (fs * 5)));
	w = floor((sz_x - fs) / cols);
	rows = ceil(cells / cols);
	height = min(rows * h, max(h, floor(sz_y / h) * h - h));
	lp = '0 0 0';
	i = j = 0;
	sui_list_view_begin("pg_grid", p, [sz_x, height], [sz_x - fs, h], rows, pfpg_grid, [0, fs]);
	for (line = sui_list_item(lp); line >= 0; line = sui_list_item(lp))
	{
		for (; i < strlen(bits) && j < (line + 1) * cols; i += 1)
		{
			c = str2chr(bits, i);
			if (c != '0' && c != '1') continue;
			j += 1;
			if (j <= line * cols) continue;
			track = max(0, i - strlen(main) + 1);
			leg = track ? 0 : i;
			done = (c == '1');
			label = track ? sprintf("B%g", track) : (leg ? sprintf("S%g", leg) : "Main");
			id = sprintf("pg_%s_%s", name, label);
			if (UK_ChipEx(id, lp + [(j - 1 - line * cols) * w, 0], [w - 3, h - 3],
			              strcat(label, done ? " +" : " -"), fs, FALSE, done ? UK_GO : UK_PLAIN, TRUE, 4))
				Profile_BoardPick(name, PFT_OURS, track, leg, 0, 0, "", 0i);
		}
	}
	sui_list_view_end();
	return height + h;
};

void(vector p, vector sz, float fs) Progress_Draw =
{
	local float h, w, bottom, i, row, at, pad;
	local vector lp;
	local string label, filters, name, summary;
	label = Progress_Want();
	if (strlen(label))
	{
		UK_Text(p + [0, fs], fs, UK_Fit(label, sz_x, fs), SUI_THEME_DIM, 1);
		return;
	}
	h = ceil(fs * 2) + 2;
	bottom = p_y + sz_y;
	w = floor((sz_x + fs) / 3);
	Progress_Bar(p, w - fs, fs, "Maps", pfpg_done_x, pfpg_total_x, SUI_THEME_GOOD);
	Progress_Bar(p + [w, 0], w - fs, fs, "Stages", pfpg_done_y, pfpg_total_y, SUI_THEME_ACCENT);
	Progress_Bar(p + [w * 2, 0], w - fs, fs, "Bonuses", pfpg_done_z, pfpg_total_z, SUI_THEME_WARN);
	p_y += fs * 2 + 14;
	label = "WOS / Clean    + Time set    - Open    ? Unknown (not counted)";
	UK_Text(p, fs, UK_Fit(label, sz_x, fs), SUI_THEME_DIM, 1);
	p_y += fs + 6;
	if (pfpg_selected != pfpg_current)
	if (UK_Chip("pg_current", [p_x + sz_x - fs * 8, p_y], [fs * 8, h - 3], "Current map", fs, FALSE))
	{
		pfpg_selected = pfpg_current;
		pfpg_grid = '0 0 0';
	}
	if (pfpg_selected >= 0)
	{
		name = bufstr_get(pfpg_names, pfpg_selected);
		summary = bufstr_get(pfpg_summary, pfpg_selected);
	}
	else { name = serverkey("map"); summary = "Not listed"; }
	if (pfpg_selected == pfpg_current) name = strcat("Current map:  ", name);
	w = sz_x - (pfpg_selected == pfpg_current ? 0 : fs * 9);
	UK_Text(p + [0, floor(fs * 0.5)], fs, UK_Fit(name, w - fs * 8, fs), SUI_THEME_TEXT, 1);
	UK_TextR(p + [w, floor(fs * 0.5)], fs, summary, SUI_THEME_ACCENT, 1);
	p_y += h;
	if (bottom - p_y < h * 2) return;
	p_y += Progress_Grid(p, [sz_x, (bottom - p_y) * 0.5], fs, h) + 4;
	if (bottom - p_y < h * 2) return;
	filters = "All|Main missing|Stages left|Bonuses left|One left";
	pad = min(14, max(2, floor((sz_x - UK_SegsW(filters, 5, fs, 0)) / 5)));
	if (UK_SegsW(filters, 5, fs, pad) > sz_x) filters = "All|Main|Stages|Bonuses|One left";
	i = UK_Segs("pg_filter", p, h - 3, filters, 5, pfpg_filter, fs, pad);
	if (i >= 0 && i != pfpg_filter) Progress_Filter(i);
	p_y += h + 2;
	if (!pfpg_matches)
	{
		UK_Text(p, fs, "No matching maps.", SUI_THEME_DIM, 1);
		return;
	}
	lp = '0 0 0';
	w = sz_x - fs;
	sui_list_view_begin("pg_maps", p, [sz_x, bottom - p_y], [w, h], pfpg_matches, pfpg_scroll, [0, fs]);
	for (row = sui_list_item(lp); row >= 0; row = sui_list_item(lp))
	{
		at = stof(bufstr_get(pfpg_match, row));
		name = bufstr_get(pfpg_names, at);
		if (at == pfpg_selected || (row & 1)) sui_fill(lp, [w, h], at == pfpg_selected ? SUI_THEME_SELECTED : SUI_THEME_WELL, 0.6, 0);
		if (UK_Link(strcat("pg_map_", name), lp + [4, 0], [w - fs * 8, h], name, fs, SUI_THEME_TEXT))
		{
			pfpg_selected = at;
			pfpg_grid = '0 0 0';
		}
		UK_TextR(lp + [w - 4, floor((h - fs) * 0.5)], fs, bufstr_get(pfpg_summary, at), SUI_THEME_MUTED, 1);
	}
	sui_list_view_end();
};

void() Progress_Probe =
{
	local string selected;
	selected = "-";
	if (pfpg_state == PFS_OK && pfpg_selected >= 0) selected = bufstr_get(pfpg_names, pfpg_selected);
	print(sprintf("progress: tab %g state %g rows %g filter %g matches %g map %s\n",
	              pf_recent_tab, pfpg_state, pfpg_count, pfpg_filter, pfpg_matches, selected));
	print(sprintf("progress: scroll %g grid %g\n", pfpg_scroll_y, pfpg_grid_y));
	if (pfpg_state == PFS_OK)
		print(sprintf("progress: maps %g/%g stages %g/%g bonuses %g/%g\n", pfpg_done_x, pfpg_total_x, pfpg_done_y, pfpg_total_y, pfpg_done_z, pfpg_total_z));
};
