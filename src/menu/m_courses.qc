/* P2411. One public catalogue for Maps and the menu profile. Only publish a
   complete page sequence. Never apply family completion or a different
   player's data to an exact-build, standalone clean course. */
#define CR_PAGE 400
#define CR_MAIN 1
#define CR_STAGE 2
#define CR_BONUS 4
#define CR_ONE 8
float cr_init, cr_req, cr_sent, cr_retry, cr_failed, cr_valid, cr_known, cr_loading;
string cr_who, cr_site;
float cr_live, cr_pending, cr_index[2], cr_count[2], cr_found[2];
strbuf cr_names[2], cr_facts[2], cr_bits[2], cr_authors[2];
vector cr_done[2], cr_total[2];
float cr_target, cr_owner, cr_page, cr_kind, cr_matches;
strbuf cr_match;
vector cr_scroll;

void() Course_Close = { cr_sheet = FALSE; };

void() Course_CancelRow =
{
	local string id;
	if (_hold_action_count) id = _hold_actions[0];
	else if (_click_action_count) id = _click_actions[0];
	else return;
	if (!strcmp(substring(id, 0, 3), "cs_") || !strcmp(substring(id, 0, 8), "cr_strip")
	    || !strcmp(substring(id, 0, 7), "cr_pick") || !strcmp(substring(id, 0, 16), "cr_profile_strip"))
		sui_reset_actions();
};

void(float slot) Course_Free =
{
	if (!cr_index[slot]) return;
	hash_destroytab(cr_index[slot]); cr_index[slot] = 0;
	buf_del(cr_names[slot]); buf_del(cr_facts[slot]);
	buf_del(cr_bits[slot]); buf_del(cr_authors[slot]);
	cr_count[slot] = 0;
	cr_done[slot] = cr_total[slot] = '0 0 0';
};

void() Course_Fail =
{
	cr_req = cr_loading = 0;
	cr_failed = TRUE;
	cr_retry = gettime(0) + 30;
	Course_Free(cr_pending);
};

// Only the foreground surface advances a fetch. Never send a player to a
// default address when this install has no directory or no online consent.
void(string who) Course_Want =
{
	local string site, q;
	local float now;
	site = MF_Online() ? cvar_string("lobby_dir") : "";
	who = strtolower(who);
	if (!Profile_IsWho(who)) who = "";
	now = gettime(0);
	if (!cr_init || strcmp(who, cr_who) || strcmp(site, cr_site))
	{
		if (cr_init)
		{
			Course_Free(0); Course_Free(1);
			strunzone(cr_who); strunzone(cr_site);
			Course_Close();
		}
		cr_init = TRUE;
		cr_site = strzone(site); cr_who = strzone(who);
		cr_req = cr_failed = cr_loading = cr_retry = cr_valid = cr_known = 0;
		cr_kind = cr_filter = 0;
		cr_scroll = '0 0 0';
		cr_version += 1;
	}
	if (!strcmp(site, "") || cr_sheet || now < cr_retry) return;
	if (cr_req)
	{
		if (now - cr_sent > 15) Course_Fail();
		return;
	}
	if (!cr_loading)
	{
		cr_pending = 1 - cr_live;
		cr_index[cr_pending] = hash_createtab(4096, EV_FLOAT);
		cr_names[cr_pending] = buf_create(); cr_facts[cr_pending] = buf_create();
		cr_bits[cr_pending] = buf_create(); cr_authors[cr_pending] = buf_create();
		cr_loading = TRUE; cr_failed = FALSE;
	}
	q = sprintf("%s/api/board?courses=1&offset=%g&limit=%g", site, cr_count[cr_pending], CR_PAGE);
	if (strcmp(cr_who, "")) q = strcat(q, "&player=", cr_who);
	cr_sent = now; cr_req = Lob_NextReq();
	if (!uri_get(q, cr_req)) Course_Fail();
};

// x = completed, y = open, z = unknown. '-' is a hole in course numbering;
// 'u' is a known course with no player (count it only for inventory).
vector(string group) Course_Count =
{
	local float i, c;
	local vector n;
	n = '0 0 0';
	for (i = 0; i < strlen(group); i += 1)
	{
		c = str2chr(group, i);
		if (c == 49) n_x += 1;
		else if (c == 48) n_y += 1;
		else if (c == 63 || c == 117) n_z += 1;
		else if (c != 45) return '-1 0 0';
	}
	return n;
};

// Facts: 0 filter bits, 1 finishers, 2 WR, 3 PB, 4 rank, 5 CPs, 6 tier,
// 7 layout, 8 open count (-1 if unresolved). Store milliseconds as decimals.
float(int row, float slot) Course_Add =
{
	local int mainnode, sn, bn, wr, pb;
	local string name, m, s, b, facts, layout;
	local float idx, mask, left, cp, finishers, rank, tier;
	local vector dm, ds, db, counts;
	name = strtolower(json_get_string(json_find_object_child(row, "map")));
	if (!strlen(name) || strlen(name) > 64 || hash_get(cr_index[slot], name, -1, EV_FLOAT) >= 0) return FALSE;
	mainnode = json_find_object_child(row, "main");
	sn = json_find_object_child(row, "stages"); bn = json_find_object_child(row, "bonuses");
	if (!mainnode || !sn || !bn) return FALSE;
	if (json_get_value_type(mainnode) || json_get_value_type(sn) || json_get_value_type(bn)) return FALSE;
	m = json_get_string(mainnode); s = json_get_string(sn); b = json_get_string(bn);
	if (strlen(m) != 1 || !strcmp(m, "-") || strlen(s) > 257 || strlen(b) > 65) return FALSE;
	dm = Course_Count(m); ds = Course_Count(s); db = Course_Count(b);
	if (dm_x < 0 || ds_x < 0 || db_x < 0) return FALSE;
	counts = dm + ds + db;
	if (!cr_found[slot] && counts_x + counts_y > 0) return FALSE;
	mask = 0;
	if (dm_y) mask |= CR_MAIN;
	if (ds_y) mask |= CR_STAGE;
	if (db_y) mask |= CR_BONUS;
	if (!counts_z && counts_x > 0 && counts_y == 1) mask |= CR_ONE;
	left = counts_z ? -1 : counts_y;
	cr_done[slot] = cr_done[slot] + [dm_x, ds_x, db_x];
	cr_total[slot] = cr_total[slot] + [dm_x + dm_y, ds_x + ds_y, db_x + db_y];
	finishers = json_get_float(json_find_object_child(row, "finishers"));
	wr = json_get_integer(json_find_object_child(row, "wr"));
	pb = json_get_integer(json_find_object_child(row, "pb"));
	rank = json_get_float(json_find_object_child(row, "rank"));
	cp = json_get_float(json_find_object_child(row, "cp"));
	tier = json_get_float(json_find_object_child(row, "tier"));
	layout = json_get_string(json_find_object_child(row, "type"));
	if (strcmp(layout, "linear") && strcmp(layout, "staged")) layout = "-";
	facts = strcat(sprintf("%g %.0f %s %s %.0f", mask, finishers, Mlb_Itos(wr), Mlb_Itos(pb), rank),
	               sprintf(" %g %g %s %g", cp, tier, layout, left));
	idx = cr_count[slot];
	hash_add(cr_index[slot], name, idx, HASH_REPLACE | EV_FLOAT);
	bufstr_set(cr_names[slot], idx, name); bufstr_set(cr_facts[slot], idx, facts);
	bufstr_set(cr_bits[slot], idx, strcat(m, " S", s, " B", b));
	bufstr_set(cr_authors[slot], idx, json_get_string(json_find_object_child(row, "author")));
	cr_count[slot] += 1;
	return TRUE;
};

float(int root) Course_Page =
{
	local int rows, known, more;
	local float i, n, slot;
	slot = cr_pending;
	rows = json_find_object_child(root, "rows"); n = json_get_length(rows);
	known = json_find_object_child(root, "player_known"); more = json_find_object_child(root, "more");
	if (json_get_float(json_find_object_child(root, "v")) != 1 || json_get_value_type(rows) != 3i
	    || strcmp(json_get_string(json_find_object_child(root, "requested_player")), cr_who)
	    || strcmp(json_get_string(json_find_object_child(root, "source")), "wos")
	    || strcmp(json_get_string(json_find_object_child(root, "style")), "clean")
	    || !known || !more || !json_find_object_child(root, "offset")
	    || json_get_float(json_find_object_child(root, "offset")) != cr_count[slot]
	    || n > CR_PAGE || cr_count[slot] + n > 16384 || (!n && json_get_float(more))) return FALSE;
	if (!cr_count[slot]) cr_found[slot] = json_get_float(known);
	if (cr_found[slot] != json_get_float(known)) return FALSE;
	for (i = 0; i < n; i += 1)
		if (!Course_Add(json_get_child_at_index(rows, (int)i), slot)) return FALSE;
	if (json_get_float(more)) return TRUE;
	Course_CancelRow();
	Course_Free(cr_live);
	cr_live = slot; cr_known = cr_found[slot]; cr_valid = TRUE;
	cr_loading = FALSE; cr_retry = gettime(0) + 90;
	cr_version += 1;
	if (!cr_known) cr_filter = 0;
	Course_Close();
	return TRUE;
};

float(float reqid, float code, string body) Course_Reply =
{
	local int root;
	local float ok;
	if (!cr_req || reqid != cr_req) return FALSE;
	cr_req = 0; ok = FALSE;
	if (!code && strlen(body) <= 524288 && MF_Online() && !strcmp(cr_site, cvar_string("lobby_dir")))
	{
		root = json_parse(body);
		if (root) { ok = Course_Page(root); json_free(root); }
	}
	if (!ok) Course_Fail();
	return TRUE;
};

float(float row) Course_Index =
{
	if (!cr_valid || row < 0) return -1;
	return hash_get(cr_index[cr_live], strtolower(bufstr_get(ms_name, row)), -1, EV_FLOAT);
};
float(float row, string query) Course_Search =
{
	local float idx;
	idx = Course_Index(row);
	return idx >= 0 && strstrofs(strtolower(bufstr_get(cr_authors[cr_live], idx)), query) >= 0;
};
string(float idx, float k) Course_Fact =
{
	if (idx < 0) return "";
	return LS_Tok(bufstr_get(cr_facts[cr_live], idx), k);
};
string(float idx, float k) Course_Bits =
{
	if (idx < 0) return "?";
	return substring(LS_Tok(bufstr_get(cr_bits[cr_live], idx), k), k ? 1 : 0, -1);
};
float(float row) Course_Keep =
{
	return (stof(Course_Fact(Course_Index(row), 0)) & cr_filter) == cr_filter;
};
float() Course_Key = { return cr_table ? cr_filter + 16 * cr_sort + 256 * cr_desc + 512 * (ms_type != 0 || strcmp(ms_query, "") != 0) : 0; };

string() Course_Status =
{
	if (!MF_Online() || !strcmp(cvar_string("lobby_dir"), "")) return "Offline";
	if (cr_failed) return cr_valid ? "Cached progress" : "Progress unavailable";
	if (!cr_valid) return "Loading progress...";
	if (!cr_known) return strcmp(cr_who, "") ? "No player progress" : "Link Steam for progress";
	return "WOS / clean";
};

void() Course_Probe =
{
	local vector d, t;
	d = cr_done[cr_live]; t = cr_total[cr_live];
	print(sprintf("courses: width %g table %g rows %g known %g filter %g sort %g desc %g\n",
		cvar("ui_menu_width"), cr_table, cr_count[cr_live], cr_known, cr_filter, cr_sort, cr_desc));
	print(sprintf("courses: main %g/%g stages %g/%g bonuses %g/%g\n", d_x, t_x, d_y, t_y, d_z, t_z));
	print(sprintf("courses: profile %g/%g sheet %g status %s\n", cr_kind, cr_matches, cr_sheet, Course_Status()));
};
