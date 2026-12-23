// The server owns the catalogue. Sign one revision-checked edit at a time.
#define STE_STRIDE 7  // map, track, unlisted, four rules
#define STE_MAP 0
#define STE_GATE 1
#define STE_BULK 2
#define STE_PRESET 3  // Signed read only. The reply changes the local draft, never the catalogue.
float ste_row, ste_wide;
float ste_L, ste_group, ste_req, ste_phase, ste_sent, ste_kind, ste_pending_group;
float ste_buf, ste_count, ste_listed, ste_i, ste_off, ste_bulk, ste_confirm;
float ste_page, ste_dirty, ste_chapters, ste_picker, ste_reveal, ste_compact;
vector ste_scroll, ste_chscroll, ste_results, ste_form;
string ste_id, ste_rev, ste_payload, ste_hash, ste_notice;
string ste_map, ste_track, ste_rule[4], ste_unlock, ste_batch;
string ste_title, ste_counts, ste_missing, ste_tier, ste_saved_gate;
string ste_query, ste_filter;
float ste_silver, ste_gold, ste_filled, ste_choice;
string ste_prior[3], ste_applied[3];
float ste_matches, ste_found, ste_generation;
float ste_querycur, ste_trackcur, ste_rulecur[4], ste_unlockcur, ste_batchcur;

string(float m) Ste_Medal =
{
	return m == 0 ? "Bronze" : m == 1 ? "Silver" : m == 2 ? "Gold" : "Platinum";
};

string(string s) Ste_Q =
{
	s = strreplace("\\", "\\\\", s);
	s = strreplace("\"", "\\\"", s);
	return strcat("\"", s, "\"");
};

void(string note) Ste_Notice = { Sty_Set(note, ste_notice); };

float(float i) Ste_Empty =
{
	if (i >= ste_count) return TRUE;
	return !strlen(bufstr_get(ste_buf, i * STE_STRIDE));
};

void() Ste_Search =
{
	Sty_Set("", ste_query);
	ste_querycur = 0;
	ste_generation = -1;
	ste_picker = TRUE;
	ste_results = '0 0 0';
};

// Restore every draft field together. A bulk edit must preserve the saved gate,
// and a gate edit must never send a previously selected medal.
void(float i) Ste_Select =
{
	local float m;
	ste_i = i;
	ste_silver = 6; ste_gold = 4;
	ste_filled = ste_choice = FALSE;
	Sty_Set(i < ste_count ? bufstr_get(ste_buf, i * STE_STRIDE) : "", ste_map);
	Sty_Set(i < ste_count ? bufstr_get(ste_buf, i * STE_STRIDE + 1) : "0", ste_track);
	ste_off = i < ste_count ? stof(bufstr_get(ste_buf, i * STE_STRIDE + 2)) : 0;
	ste_trackcur = strlen(ste_track);
	for (m = 0; m < 4; m++)
	{
		Sty_Set(i < ste_count ? bufstr_get(ste_buf, i * STE_STRIDE + 3 + m) : "", ste_rule[m]);
		ste_rulecur[m] = strlen(ste_rule[m]);
	}
	Sty_Set(ste_saved_gate, ste_unlock);
	ste_unlockcur = strlen(ste_unlock);
	Sty_Set("", ste_batch);
	ste_batchcur = ste_bulk = 0;
	ste_form = '0 0 0';
	ste_page = STE_MAP;
	ste_chapters = ste_picker = ste_dirty = ste_confirm = FALSE;
	if (Ste_Empty(i)) Ste_Search();
	Ste_Notice("");
};

void(float kind, float chapter) Ste_Send =
{
	local float m;
	local string body, gate;
	if (ste_phase || clientstate() != 1 || !checkbuiltin(friends_sign)) return;
	if (kind == 1 || kind == STE_PRESET)
	{
		if (!strlen(ste_map) || strlen(ste_map) > 64) { Ste_Notice("Choose a map from the library."); return; }
		m = stof(ste_track);
		if (strcmp(ste_track, ftos(m)) || m < 0 || m > 63 || floor(m) != m)
		{ Ste_Notice("Bonus must be a whole number from 0 to 63."); return; }
	}
	body = sprintf("{\"action\":\"%s\",\"list\":%s,\"chapter\":%.0f", kind == 0 ? "read" : kind == 1 ? "slot" : "group",
	               Ste_Q(ste_id), chapter);
	if (kind == STE_PRESET)
	{
		if (ste_gold >= ste_silver) { Ste_Notice("Gold must use a faster group than Silver."); return; }
		body = sprintf("{\"action\":\"preset\",\"map\":%s,\"track\":%.0f", Ste_Q(strtolower(ste_map)), stof(ste_track));
	}
	else if (kind)
	{
		body = strcat(body, ",\"rev\":", Ste_Q(ste_rev));
		if (kind == 1)
		{
			m = stof(ste_track);
			body = strcat(body, sprintf(",\"slot\":%.0f,\"track\":%.0f,\"off\":%.0f,\"map\":", ste_i, m, ste_off),
			              Ste_Q(strtolower(ste_map)), ",\"rules\":[");
			for (m = 0; m < 4; m++)
			{
				if (strlen(ste_rule[m]) > 160) { Ste_Notice("Requirements are limited to 160 bytes each."); return; }
				body = strcat(body, m ? "," : "", Ste_Q(ste_rule[m]));
			}
			body = strcat(body, "]");
		}
		else
		{
			gate = ste_page == STE_GATE ? ste_unlock : ste_saved_gate;
			if (strlen(gate) > 4 || strlen(ste_batch) > 160) { Ste_Notice("Check unlock or requirement length."); return; }
			body = strcat(body, ",\"unlock\":", Ste_Q(gate), sprintf(",\"medal\":%.0f,\"rule\":", ste_page == STE_BULK ? ste_bulk : -1),
			              Ste_Q(ste_page == STE_BULK ? ste_batch : ""));
		}
	}
	body = strcat(body, "}");
	Sty_Set(body, ste_payload);
	Sty_Set(strtolower(digest_hex("SHA256", body)), ste_hash);
	if (!MF_Hex(ste_hash, 64)) { Ste_Notice("This engine cannot sign catalogue changes."); return; }
	ste_pending_group = chapter;
	ste_kind = kind;
	ste_phase = 1;
	ste_req = Lob_NextReq();
	ste_sent = time;
	Ste_Notice(kind == STE_PRESET ? "Reading Clean group times..." : kind ? "Publishing..." : "Reading the chapter...");
	if (!uri_get(strcat(MF_SITE, "/api/social/menu/challenge?op=storyedit&who=", ste_hash), ste_req))
	{
		ste_phase = 0;
		Ste_Notice("Could not request an editor challenge.");
	}
};

string(int node) Ste_Missing =
{
	local int a;
	a = json_find_object_child(node, "missing");
	return sprintf("Missing rules:  Bronze %g    Silver %g    Gold %g    Platinum %g",
	       json_get_float(json_get_child_at_index(a, 0)), json_get_float(json_get_child_at_index(a, 1)),
	       json_get_float(json_get_child_at_index(a, 2)), json_get_float(json_get_child_at_index(a, 3)));
};

// Generated times belong only to the course that supplied them. Changing
// maps or bonuses restores previous values, except fields edited by hand.
void() Ste_UndoPreset =
{
	local float m;
	if (!ste_filled) return;
	for (m = 0; m < 3; m++)
	if (!strcmp(ste_rule[m], ste_applied[m]))
	{
		Sty_Set(ste_prior[m], ste_rule[m]);
		ste_rulecur[m] = strlen(ste_rule[m]);
	}
	ste_filled = FALSE;
};

void(int root) Ste_ApplyPreset =
{
	local int times;
	local float m, count;
	local string silver, gold, source;
	times = json_find_object_child(root, "times");
	count = json_get_float(json_find_object_child(root, "count"));
	source = json_get_string(json_find_object_child(root, "source"));
	Ste_Notice("No Clean groups for this track. Draft unchanged.");
	if (!times || json_get_length(times) != 6 || count <= 10 || !strlen(source)) return;
	if (strcmp(json_get_string(json_find_object_child(root, "map")), strtolower(ste_map))) return;
	if (!json_find_object_child(root, "track") || json_get_float(json_find_object_child(root, "track")) != stof(ste_track)) return;
	silver = json_get_string(json_get_child_at_index(times, ste_silver - 1));
	gold = json_get_string(json_get_child_at_index(times, ste_gold - 1));
	if (strlen(silver) < 8 || strlen(silver) > 10 || strlen(gold) < 8 || strlen(gold) > 10) return;
	Ste_UndoPreset();
	for (m = 0; m < 3; m++)
	{
		Sty_Set(ste_rule[m], ste_prior[m]);
		Sty_Set(m == 0 ? "nofail" : strcat("time ", m == 1 ? silver : gold), ste_rule[m]);
		Sty_Set(ste_rule[m], ste_applied[m]);
		ste_rulecur[m] = strlen(ste_rule[m]);
	}
	ste_filled = ste_dirty = TRUE;
	Ste_Notice(sprintf("Clean %s / %g runs / G%g + G%g. Includes ties (+1 ms).%s", source, count,
	            ste_silver, ste_gold, !strcmp(silver, gold) ? " Same cutoff." : ""));
};

float(float req, float code, string body) Ste_Reply =
{
	local int root, slots, o, rules, tier;
	local float k, m, keep, reserved, page;
	local string nonce, expires, ticket, proof, pub, sig, error, rev;
	if (!ste_phase || req != ste_req) return FALSE;
	root = json_parse(body);
	if (!root || code || json_get_float(json_find_object_child(root, "ok")) != 1)
	{
		error = root ? json_get_string(json_find_object_child(root, "error")) : "";
		Ste_Notice(!strlen(error) ? sprintf("Editor unavailable (%g). Reload before retrying.", code) : error);
		if (root) json_free(root);
		ste_phase = ste_confirm = 0;
		return TRUE;
	}
	if (ste_phase == 1)
	{
		nonce = json_get_string(json_find_object_child(root, "nonce"));
		expires = json_get_string(json_find_object_child(root, "expires"));
		ticket = json_get_string(json_find_object_child(root, "ticket"));
		json_free(root);
		proof = "";
		if (ste_open && clientstate() == 1 && MF_Hex(nonce, 32) && MF_Hex(ticket, 64) && strlen(expires) == 10)
			proof = friends_sign(nonce, "storyedit", ste_hash);
		if (tokenize(proof) == 2)
		{
			pub = argv(0); sig = argv(1);
			if (MF_Hex(pub, 64) && MF_Hex(sig, 128))
			{
				ste_phase = 2;
				ste_req = Lob_NextReq();
				ste_sent = time;
				if (uri_get(strcat(MF_SITE, "/api/social/menu"), ste_req, "application/x-www-form-urlencoded",
				            sprintf("op=storyedit&who=%s&nonce=%s&expires=%s&ticket=%s&pub=%s&sig=%s&payload=%s",
				                    ste_hash, nonce, expires, ticket, pub, sig, uri_escape(ste_payload)))) return TRUE;
			}
		}
		ste_phase = ste_confirm = 0;
		Ste_Notice("Could not sign the edit. Use an updated client while disconnected.");
		return TRUE;
	}
	ste_phase = 0;
	if (ste_kind == STE_PRESET)
	{
		Ste_ApplyPreset(root);
		json_free(root);
		return TRUE;
	}
	rev = json_get_string(json_find_object_child(root, "rev"));
	slots = json_find_object_child(root, "slots");
	if (!MF_Hex(rev, 64) || !slots || json_get_length(slots) > 256)
	{ json_free(root); Ste_Notice("Invalid catalogue response. Reload this chapter."); return TRUE; }
	Sty_Set(rev, ste_rev);
	keep = ste_pending_group == ste_group ? ste_i : 0;
	page = ste_kind ? ste_page : STE_MAP;
	ste_group = ste_pending_group;
	Sty_Set(json_get_string(json_find_object_child(root, "title")), ste_title);
	o = json_find_object_child(root, "counts");
	reserved = json_get_float(json_find_object_child(o, "reserved"));
	ste_listed = json_get_float(json_find_object_child(o, "listed"));
	Sty_Set(sprintf("%g listed  /  %g free  /  %g hidden", ste_listed, reserved,
	                json_get_float(json_find_object_child(o, "hidden"))), ste_counts);
	if (json_get_float(json_find_object_child(root, "tier_chapters")) > 1)
	{
		tier = json_find_object_child(root, "tier");
		Sty_Set(sprintf("%s: %g free slots across %g chapters", ste_title,
		        json_get_float(json_find_object_child(tier, "reserved")), json_get_float(json_find_object_child(root, "tier_chapters"))), ste_tier);
	}
	else Sty_Set("", ste_tier);
	Sty_Set(Ste_Missing(o), ste_missing);
	Sty_Set(json_get_string(json_find_object_child(root, "unlock")), ste_saved_gate);
	if (ste_buf) buf_del(ste_buf);
	ste_buf = buf_create();
	ste_count = json_get_length(slots);
	for (k = 0; k < ste_count; k++)
	{
		o = json_get_child_at_index(slots, k);
		bufstr_set(ste_buf, k * STE_STRIDE, json_get_string(json_find_object_child(o, "map")));
		bufstr_set(ste_buf, k * STE_STRIDE + 1, ftos(json_get_float(json_find_object_child(o, "track"))));
		bufstr_set(ste_buf, k * STE_STRIDE + 2, ftos(json_get_float(json_find_object_child(o, "off"))));
		rules = json_find_object_child(o, "rules");
		for (m = 0; m < 4; m++)
			bufstr_set(ste_buf, k * STE_STRIDE + 3 + m, json_get_string(json_get_child_at_index(rules, m)));
	}
	json_free(root);
	Ste_Select(min(keep, ste_count));
	ste_page = page;
	ste_reveal = TRUE;
	if (ste_kind)
	{
		Ste_Notice("Published. Refreshing player progress and unlocks.");
		Sty_Refresh();
		Sty_AskList();
	}
	return TRUE;
};

float() Ste_Back =
{
	if (!ste_open) return FALSE;
	if (ste_phase) return TRUE;
	if (ste_confirm) { ste_confirm = FALSE; return TRUE; }
	if (ste_choice) { ste_choice = 0; return TRUE; }
	if (ste_chapters) { ste_chapters = FALSE; return TRUE; }
	if (ste_page == STE_MAP && ste_picker && strlen(ste_map)) { ste_picker = FALSE; return TRUE; }
	if (ste_dirty) { Ste_Notice("Discard or publish your draft before closing."); return TRUE; }
	ste_open = FALSE;
	return TRUE;
};

void(string id, vector p, vector sz, __inout string s, __inout float cur, string placeholder) Ste_Field =
{
	local string old;
	old = strcat(s, "");
	ui_field(id, p, sz, s, cur, placeholder);
	if (strcmp(old, s)) { ste_dirty = TRUE; Ste_Notice(""); }
};

// Global ladder indices include hidden and reserved slots. Editor requests
// instead address a slot within a chapter, not a filtered row number.
void(float L) Ste_Open =
{
	local float i;
	ste_open = TRUE;
	ste_L = L;
	Sty_Set(sty_lid[L], ste_id);
	ste_group = ste_i = 0;
	if (sty_sel[L] < sty_nlv[L])
	if (tokenize(bufstr_get(sty_lvinfo[L], sty_sel[L])) >= 2)
	{
		ste_group = stof(argv(1));
		for (i = 0; i < sty_sel[L]; i++)
			if (tokenize(bufstr_get(sty_lvinfo[L], i)) >= 2)
			if (stof(argv(1)) == ste_group) ste_i++;
	}
	ste_dirty = ste_chapters = ste_confirm = 0;
	Sty_Set("", ste_rev);
	Ste_Send(0, ste_group);
};

void(vector p, float w, string text, vector colour) Ste_Line =
{
	sui_text(p, SZ_LABEL, ui_fit_text(text, w, SZ_LABEL), colour, 1, 0);
};

float() Ste_Current =
{
	return strlen(sty_revision) == 12 && !strcmp(sty_revision, substring(ste_rev, 0, 12));
};

string(float j) Ste_Bar =
{
	local float n;
	if (!j) return "Always open";
	if (!Ste_Current()) return "Refresh ladder for threshold";
	n = stof(bufstr_get(sty_chbar[ste_L], j));
	return sprintf("%g %s", n, n == 1 ? "trophy" : "trophies");
};

void(vector p, vector size) Ste_List =
{
	local float k, i, row, track, hidden, total, active, dy, x, draft;
	local vector rp, rs, scroll, thumb;
	local string id, map, sub;
	active = (!ste_dirty && !ste_confirm);
	total = ste_chapters ? sty_nch[ste_L] : ste_count + 1;
	scroll = ste_chapters ? ste_chscroll : ste_scroll;
	if (ste_reveal) scroll_y = max(0, (ste_chapters ? ste_group : ste_i) - floor(size_y / ste_row / 2)) * ste_row;
	ste_reveal = FALSE;
	rp = '0 0 0';
	rs = [size_x - 12, ste_row - 2];
	dy = (ste_row - 54) / 2;
	thumb = ste_wide ? '104 58 0' : '72 40 0';
	x = thumb_x + 16;
	sui_style_box(p, size, 8, SUI_THEME_WELL, SUI_THEME_EDGE, 1);
	sui_list_view_begin(ste_chapters ? "ste_groups" : "ste_slots", p + '1 1 0', size - '2 2 0', [rs_x, ste_row], total, scroll, [0, 10]);
	for (k = sui_list_item(rp); k >= 0; k = sui_list_item(rp))
	{
		id = sprintf(ste_chapters ? "ste_ch%g" : "ste_slot%g", k);
		if (active) sui_action_element(rp, rs, id, sui_noop);
		if (active && sui_is_released(id))
		{
			if (ste_chapters) Ste_Send(0, k);
			else Ste_Select(k);
		}
		if (k == (ste_chapters ? ste_group : ste_i)) sui_roundbox(rp, rs, 6, COL_ROW_SEL, 1);
		else if (active && sui_is_hovered(id)) sui_roundbox(rp, rs, 6, COL_ROW_HOVER, 1);
		if (ste_chapters)
		{
			sub = bufstr_get(sty_chtitle[ste_L], k);
			if (strcmp(sub, sprintf("Chapter %g", k + 1))) sub = sprintf("Ch. %g   %s", k + 1, sub);
			Ste_Line(rp + [10, dy + 6], rs_x - 20, sub, COL_TEXT);
			Ste_Line(rp + [10, dy + 28], rs_x - 20, Ste_Bar(k), COL_DIM);
			continue;
		}
		draft = (k == ste_i && ste_page == STE_MAP && ste_dirty && strlen(ste_map));
		if (!draft && Ste_Empty(k))
		{
			Ste_Line(rp + [10, dy + 17], rs_x - 20, k == ste_count ? "+ Append new slot" : sprintf("%g.  Reserved slot", k + 1), COL_ACCENT);
			continue;
		}
		i = k * STE_STRIDE;
		map = draft ? ste_map : bufstr_get(ste_buf, i);
		row = ui_map_index(map);
		Sty_Thumb(rp + [6, (rs_y - thumb_y) / 2], thumb, row);
		Ste_Line(rp + [x, dy + 6], rs_x - x - 6, sprintf("%g. %s", k + 1, map), COL_TEXT);
		hidden = draft;
		sub = "Draft";
		if (!draft)
		{
			track = stof(bufstr_get(ste_buf, i + 1));
			hidden = stof(bufstr_get(ste_buf, i + 2));
			sub = track ? sprintf("Bonus %g", track) : "Main";
			if (hidden) sub = strcat("Hidden / ", sub);
			else if (row >= 0) sub = strcat(sub, " / ", Sty_Tier(row));
		}
		Ste_Line(rp + [x, dy + 28], rs_x - x - 6, sub, hidden ? SUI_THEME_WARN : COL_DIM);
	}
	sui_list_view_end();
	if (ste_chapters) ste_chscroll = scroll;
	else ste_scroll = scroll;
};

// Cache only row numbers, invalidating even on a same-size library reload.
void(vector p, vector size) Ste_Picker =
{
	local float i, row, w, x, dy;
	local vector rp, rs;
	local string name, id, query;
	w = size_x;
	Ste_Line(p, w, sprintf("Choose a map for slot %g", ste_i + 1), COL_ACCENT);
	sui_reread_input();
	ui_field("ste_map", p + '0 24 0', [w - 78, 30], ste_query, ste_querycur, "Search the map library...");
	if (ui_button("ste_clear", p + [w - 72, 24], [72, 30], "Clear")) Ste_Search();
	query = strtolower(ste_query);
	if (ste_generation != ms_generation || strcmp(query, ste_filter))
	{
		if (!ste_matches) ste_matches = buf_create();
		Sty_Set(query, ste_filter);
		ste_generation = ms_generation;
		ste_results = '0 0 0';
		ste_found = 0;
		for (i = 0; i < ms_count; i++)
		{
			name = strtolower(bufstr_get(ms_name, i));
			if (strlen(query) && strstrofs(name, query) < 0) continue;
			bufstr_set(ste_matches, ste_found, ftos(i));
			ste_found++;
		}
	}
	Ste_Line(p + '0 64 0', w, ste_found ? sprintf("%g %s  /  Select a map to set medals", ste_found, ste_found == 1 ? "result" : "results") : "No matches. Check the name or refresh Maps.", COL_DIM);
	rp = '0 0 0';
	rs = [w - 12, ste_row - 2];
	dy = (ste_row - 54) / 2;
	x = ste_wide ? 126 : 94;
	sui_list_view_begin("ste_library", p + '0 88 0', [w, size_y - 88], [rs_x, ste_row], ste_found, ste_results, [0, 10]);
	for (i = sui_list_item(rp); i >= 0; i = sui_list_item(rp))
	{
		row = stof(bufstr_get(ste_matches, i));
		name = bufstr_get(ms_name, row);
		id = strcat("ste_pick_", name);
		sui_action_element(rp, rs, id, sui_noop);
		if (sui_is_hovered(id)) sui_roundbox(rp, rs, 6, COL_ROW_HOVER, 1);
		Sty_Thumb(rp + '4 4 0', ste_wide ? '112 63 0' : '80 45 0', row);
		Ste_Line(rp + [x, dy + 6], rs_x - x - 6, name, COL_TEXT);
		Ste_Line(rp + [x, dy + 28], rs_x - x - 6, Sty_Facts(row, TRUE), COL_DIM);
		if (sui_is_released(id))
		{
			if (!strlen(ste_map))
			{
				Sty_Set("finish", ste_rule[0]);
				ste_rulecur[0] = 6;
			}
			if (strcmp(name, ste_map)) Ste_UndoPreset();
			Sty_Set(name, ste_map);
			ste_picker = FALSE;
			ste_dirty = ste_reveal = TRUE;
			ste_form = '0 0 0';
			Ste_Notice("");
		}
	}
	sui_list_view_end();
};

// An inline chooser instead of a popup outside the scroll viewport. The
// default pair needs one click, and selecting alternatives never publishes.
void(float w, float y) Ste_PresetControls =
{
	local float i, bw, old;
	if (!ste_choice)
	{
		if (ui_button("ste_preset", [0, y], [w - 194, 30], w < 370 ? "Fill groups" : "Fill nofail + groups")) Ste_Send(STE_PRESET, ste_group);
		if (ui_button("ste_silver", [w - 188, y], '92 30 0', sprintf("Silver G%g", ste_silver))) ste_choice = 1;
		if (ui_button("ste_gold", [w - 90, y], '90 30 0', sprintf("Gold G%g", ste_gold))) ste_choice = 2;
		return;
	}
	old = ste_choice == 1 ? ste_silver : ste_gold;
	Ste_Line([0, y + 6], 66, Ste_Medal(ste_choice), Sty_MedalCol(ste_choice));
	bw = floor((w - 70) / 6);
	for (i = 1; i <= 6; i++)
	if (ui_button(sprintf("ste_g%g", i), [70 + (i - 1) * bw, y], [bw - 4, 30], sprintf("G%g", i), i == old))
	{
		if (ste_choice == 1) ste_silver = i;
		else ste_gold = i;
		ste_choice = 0;
		Ste_Notice("Press Fill to update the draft with these groups.");
		return;
	}
};

void(float w) Ste_MapForm =
{
	local float row, m, y, empty, tw, start, quick;
	local string detail, oldtrack;
	empty = Ste_Empty(ste_i);
	oldtrack = strcat(ste_track, "");
	row = ui_map_index(ste_map);
	tw = ste_wide ? 256 : (w >= 500 && !ste_compact) ? 160 : 112;
	Sty_Thumb('0 0 0', [tw, tw * 9 / 16], row);
	if (ste_wide) sui_text([tw + 16, 4], SZ_HEAD, ui_fit_text(ste_map, w - tw - 16, SZ_HEAD), COL_ACCENT, 1, 0);
	else Ste_Line([tw + 12, 2], w - tw - 12, sprintf("%g. %s", ste_i + 1, ste_map), COL_ACCENT);
	detail = row < 0 ? "Not in local map library" : Sty_Facts(row, TRUE);
	if (ste_wide) Ste_Line([tw + 16, 38], w - tw - 16, detail, COL_DIM);
	else Ste_Line([tw + 12, 25], w - tw - 12, detail, COL_DIM);
	if (empty)
	{
		if (ui_button("ste_change", ste_wide ? '272 112 0' : [tw + 12, 48], [ste_compact ? 80 : 116, ste_wide ? 32 : 26], ste_compact ? "Change" : "Change map")) Ste_Search();
		if (ste_wide)
		{
			Ste_Line('272 75 0', 165, "Track (0 for main)", COL_TEXT);
			Ste_Field("ste_track", '430 68 0', '64 30 0', ste_track, ste_trackcur, "0");
		}
		else if (ste_compact && w >= 390)
		{
			Ste_Line([w - 174, 52], 118, "0 main / bonus", COL_DIM);
			Ste_Field("ste_track", [w - 52, 48], [52, 26], ste_track, ste_trackcur, "0");
		}
		else
		{
			Ste_Line('0 102 0', w - 76, "Track: 0 = main, 1-63 = bonus", COL_TEXT);
			Ste_Field("ste_track", [w - 68, 96], [68, 28], ste_track, ste_trackcur, "0");
		}
	}
	else
	{
		if (ui_button("ste_off", ste_wide ? '272 112 0' : [tw + 12, 48], ste_wide ? '116 32 0' : '80 26 0', ste_off ? "Relist" : "Unlist"))
		{ ste_off = !ste_off; ste_dirty = TRUE; Ste_Notice(""); }
		detail = stof(ste_track) ? strcat("Bonus ", ste_track) : "Main track";
		if (ste_wide) Ste_Line('272 75 0', w - 272, strcat(detail, ste_off ? " / Hidden" : " / Listed"), ste_off ? SUI_THEME_WARN : COL_TEXT);
		else if (ste_compact) Ste_Line('214 52 0', w - 214, ste_off ? "Hidden" : detail, ste_off ? SUI_THEME_WARN : COL_DIM);
		else Ste_Line('0 102 0', w, strcat(detail, ste_off ? "  /  Hidden - rules retained" : "  /  Listed"), ste_off ? SUI_THEME_WARN : COL_TEXT);
	}
	if (strcmp(oldtrack, ste_track)) Ste_UndoPreset();
	start = ste_wide ? 204 : (ste_compact && (!empty || w >= 390)) ? 80 : 138;
	Ste_PresetControls(w, ste_wide ? 160 : start + (ste_compact ? 122 : 150));
	y = start;
	for (m = 0; m < 4; m++)
	{
		y = start + m * (ste_wide ? 40 : ste_compact ? 29 : 36);
		Sty_Pip([0, y + 6], m, strlen(ste_rule[m]) ? 1 : -1, 1);
		Ste_Line([22, y + 5], 72, Ste_Medal(m), Sty_MedalCol(m));
		Ste_Field(sprintf("ste_r%g", m), [96, y], [w - 172, ste_compact ? 25 : 30], ste_rule[m], ste_rulecur[m], "No medal");
		quick = strlen(ste_rule[m]);
		if (ui_button(sprintf("ste_quick%g", m), [w - 70, y], [70, ste_compact ? 25 : 30], quick ? "Clear" : "Finish"))
		{
			Sty_Set(quick ? "" : "finish", ste_rule[m]);
			ste_rulecur[m] = strlen(ste_rule[m]);
			ste_dirty = TRUE;
			Ste_Notice("");
		}
	}
	if (!ste_wide) y += 40;
	Ste_Line([0, y + (ste_wide ? 48 : 36)], w, "Examples: finish, time 1:20, nofail, rank 10", COL_DIM);
	Ste_Line([0, y + (ste_wide ? 72 : 60)], w, "Blank clears a medal. Use soon to reserve it.", COL_DIM);
};

// Match surfd's percentage base: best live medal on each timed course
// in earlier chapters, excluding events outside their window.
float() Ste_Available =
{
	local float i, m, points, elapsed;
	elapsed = time - sty_lrecv;
	points = 0;
	for (i = 0; i < sty_nlv[ste_L]; i++)
	{
		if (tokenize(bufstr_get(sty_lvinfo[ste_L], i)) < 15) continue;
		if (stof(argv(1)) >= ste_group) break;
		if (!stof(argv(2))) continue;
		if (stof(argv(9)) && (elapsed < stof(argv(10)) || elapsed >= stof(argv(11)))) continue;
		for (m = 3; m >= 0; m--)
			if (!stof(argv(m == 3 ? 13 : 6 + m))) { points += m + 1; break; }
	}
	return points;
};

void(float w) Ste_GateForm =
{
	local float available, pct, reward, target;
	local string line;
	Ste_Line('0 0 0', w, strcat("Current gate: ", Ste_Bar(ste_group)), COL_ACCENT);
	if (ste_group)
	{
		Ste_Line('0 32 0', w, "Trophies needed to open this chapter", COL_TEXT);
		Ste_Field("ste_g_unlock", '0 58 0', [min(180, w - 128), 32], ste_unlock, ste_unlockcur, "Automatic");
		if (ui_button("ste_auto", [min(188, w - 120), 58], [120, 32], "Automatic", !strlen(ste_unlock)))
		{ Sty_Set("", ste_unlock); ste_unlockcur = 0; ste_dirty = TRUE; Ste_Notice(""); }
		ste_dirty = (strcmp(ste_unlock, ste_saved_gate) != 0);
		if (Ste_Current())
		{
			available = Ste_Available();
			pct = sty_pct[ste_L];
			target = ceil(available * pct / 100);
			Ste_Line('0 105 0', w, sprintf("Auto: %g%% of %g earlier trophies = %g", pct, available, target), COL_DIM);
			if (strlen(ste_unlock)) target = stof(ste_unlock);
			if (target > available) Ste_Line('0 130 0', w, "Above all currently offered earlier trophies.", SUI_THEME_WARN);
			else if (!target && Sty_Reward(ste_L, ste_group) == BETA_HOUSE) Ste_Line('0 130 0', w, "A zero gate does not grant Beta House.", SUI_THEME_WARN);
			else Ste_Line('0 130 0', w, sprintf("Proposed gate: %g trophies", target), COL_PLAY);
		}
		else Ste_Line('0 105 0', w, "Ladder changed. Refresh for an estimate.", SUI_THEME_WARN);
	}
	else Ste_Line('0 34 0', w, "The first chapter has no trophy requirement.", COL_DIM);
	reward = Sty_Reward(ste_L, ste_group);
	if (reward)
	{
		Unl_Icon(reward, '0 166 0', 44, Unl_Tint(reward, 0));
		line = reward == BASEBALL_BAT ? "First Story medal, with the wooden stick" : reward == BETA_HOUSE ? "When this chapter opens" : "A medal on every level here";
		Ste_Line('56 166 0', w - 56, line, COL_DIM);
		Ste_Line('56 189 0', w - 56, Unl_Name(reward), COL_TEXT);
	}
	else Ste_Line('0 166 0', w, "No item assigned to this chapter.", COL_DIM);
	Ste_Line('0 222 0', w, "Earlier chapters must also be open.", COL_DIM);
};

void(float w) Ste_BulkForm =
{
	local float m, bw;
	Ste_Line('0 0 0', w, sprintf("Edit one medal on all %g listed maps", ste_listed), COL_ACCENT);
	Ste_Line('0 24 0', w, ste_missing, COL_DIM);
	bw = floor((w - 6) / 2);
	for (m = 0; m < 4; m++)
		if (ui_button(sprintf("ste_bulk%g", m), [(m % 2) * (bw + 6), 50 + floor(m / 2) * 36], [bw, 30], Ste_Medal(m), ste_bulk == m))
		{ ste_bulk = m; ste_dirty = TRUE; Ste_Notice(""); }
	Ste_Field("ste_g_batch", '0 124 0', [w, 32], ste_batch, ste_batchcur, "Example: time 1:30 or finish");
	Ste_Line('0 164 0', w, strlen(ste_batch) ? "Replaces this rule on every listed map." : "Blank clears this medal on every listed map.", SUI_THEME_WARN);
	Ste_Line('0 192 0', w, "Hidden maps and trophy gates stay unchanged.", COL_DIM);
};

void(float w) Ste_Review =
{
	local float m;
	local string line;
	Ste_Line('0 0 0', w, "Review changes to player progress", SUI_THEME_WARN);
	if (ste_page == STE_MAP)
	{
		line = Ste_Empty(ste_i) ? "Add" : ste_off ? "Save hidden" : "Save listed";
		Ste_Line('0 28 0', w, sprintf("%s: %s", line, ste_map), COL_TEXT);
		Ste_Line('0 52 0', w, sprintf("Slot %g  /  %s", ste_i + 1, stof(ste_track) ? strcat("Bonus ", ste_track) : "Main track"), COL_DIM);
		for (m = 0; m < 4; m++)
			Ste_Line([0, 80 + m * 24], w, strcat(Ste_Medal(m), ":  ", strlen(ste_rule[m]) ? ste_rule[m] : "None"), Sty_MedalCol(m));
	}
	else if (ste_page == STE_GATE)
	{
		Ste_Line('0 36 0', w, strcat("From: ", strlen(ste_saved_gate) ? strcat(ste_saved_gate, " trophies") : "Automatic"), COL_DIM);
		Ste_Line('0 64 0', w, strcat("To: ", strlen(ste_unlock) ? strcat(ste_unlock, " trophies") : "Automatic"), COL_TEXT);
		Ste_Line('0 96 0', w, "No medal rules will be changed.", COL_DIM);
	}
	else
	{
		Ste_Line('0 36 0', w, sprintf("%s %s on %g listed maps", strlen(ste_batch) ? "Replace" : "Clear", Ste_Medal(ste_bulk), ste_listed), SUI_THEME_WARN);
		Ste_Line('0 64 0', w, ste_batch, COL_TEXT);
		Ste_Line('0 96 0', w, "No trophy gate will be changed.", COL_DIM);
	}
};

void(vector p, vector size) Ste_Detail =
{
	local float w, height, m, bw, page, n;
	local vector foot;
	local string label;
	bw = floor((size_x - 12) / 3);
	page = ste_page;
	for (m = 0; m < 3; m++)
	{
		label = m == STE_MAP ? "Map" : m == STE_GATE ? "Unlock" : "Bulk rules";
		if (ui_button(sprintf("ste_page%g", m), p + [m * (bw + 6), 0], [bw, 30], label, ste_page == m))
		{
			if (ste_dirty || ste_confirm) Ste_Notice("Finish or discard the draft before switching tabs.");
			else { page = m; ste_form = '0 0 0'; Ste_Notice(""); }
		}
	}
	ste_page = page;
	if (ste_page != STE_MAP || ste_picker) ste_choice = 0;
	p_y += ste_wide ? 50 : 38;
	size_y -= ste_wide ? 50 : 38;
	if (ste_wide && ste_page != STE_MAP) size_y = min(size_y, 324);
	foot = p + [0, size_y - 32];
	if (ste_dirty) size_y -= ste_wide ? 48 : 38;
	if (ste_confirm)
	{
		if (ste_wide && ste_page == STE_MAP)
		{
			Sty_Thumb(p, '256 144 0', ui_map_index(ste_map));
			p_y += 168;
			size_y -= 168;
		}
		sui_scroll_view_begin("ste_review", p, size, [size_x - 12, 174], ste_form, [0, 10]);
		Ste_Review(size_x - 12);
		sui_scroll_view_end();
		// The second click must move: double-clicking Review is not approval.
		if (ui_button("ste_cancel", foot + [size_x - 104, 0], [104, 32], "Back")) { ste_confirm = FALSE; Ste_Notice(""); }
		if (ui_button("ste_publish", foot, [166, 32], "Publish changes", TRUE))
		{
			ste_confirm = FALSE;
			Ste_Send(ste_page == STE_MAP ? 1 : 2, ste_group);
		}
		return;
	}
	if (ste_page == STE_MAP && ste_picker)
	{
		Ste_Picker(p, size);
		if (strlen(ste_map))
		if (ui_button("ste_keep", foot, [138, 32], "Keep selection")) ste_picker = FALSE;
		return;
	}
	w = size_x - 12;
	height = ste_page == STE_MAP ? 376 : ste_page == STE_GATE ? 288 : 248;
	if (ste_compact && ste_page == STE_MAP && (!Ste_Empty(ste_i) || w >= 390)) height = 288;
	if (ste_wide && ste_page == STE_MAP) height = 418;
	sui_scroll_view_begin("ste_form", p, size, [w, height], ste_form, [0, 10]);
	// Hovered scroll views consume the input queue when checking the wheel.
	sui_reread_input();
	if (ste_page == STE_MAP) Ste_MapForm(w);
	else if (ste_page == STE_GATE) Ste_GateForm(w);
	else Ste_BulkForm(w);
	sui_scroll_view_end();
	if (!ste_dirty) return;
	if (ui_button("ste_discard", foot, [104, 32], "Discard"))
	{
		Ste_Select(ste_i);
		ste_page = page;
		return;
	}
	label = ste_page == STE_MAP ? "Review map" : ste_page == STE_GATE ? "Review gate" : "Review bulk edit";
	if (ui_button("ste_review_edit", foot + [size_x - 166, 0], [166, 32], label, TRUE))
	{
		if (ste_page == STE_MAP && Ste_Empty(ste_i))
		{
			for (n = 0; n < ste_count; n++)
			if (!strcmp(ste_map, bufstr_get(ste_buf, n * STE_STRIDE)))
			if (stof(ste_track) == stof(bufstr_get(ste_buf, n * STE_STRIDE + 1)))
			{
				Ste_Notice(sprintf("This track is already in slot %g. Discard and edit it there.", n + 1));
				return;
			}
		}
		if (ste_page == STE_GATE && strlen(ste_unlock))
		{
			n = stof(ste_unlock);
			if (n < 0 || n > 9999 || floor(n) != n || strcmp(ftos(n), ste_unlock))
			{ Ste_Notice("Enter a whole number from 0 to 9999, or choose Automatic."); return; }
		}
		ste_confirm = TRUE;
		ste_form = '0 0 0';
		Ste_Notice("");
	}
};

float(vector size, float L) Ste_Draw =
{
	local float left, k, h, listheight;
	local string line;
	if (ste_phase && time - ste_sent > STY_WAIT)
	{
		ste_phase = ste_confirm = 0;
		Ste_Notice("Editor timed out. Reload before retrying.");
	}
	if (clientstate() != 1 || !sty_canedit)
	{
		ste_open = FALSE;
		return FALSE;
	}
	if (!ste_open)
	{
		if (L < 0 || L >= sty_n) return FALSE;  // Players is not a ladder.
		if (sty_nch[L])
		if (ui_button("ste_open", [size_x - 154, 10], [138, 28], "Edit catalogue")) Ste_Open(L);
		return FALSE;
	}
	if (L != ste_L)
	{
		if (!ste_phase && !ste_dirty) { ste_open = FALSE; return FALSE; }
		if (ste_dirty) Ste_Notice("Discard or publish your draft before switching ladders.");
		sty_tab = ste_L;
	}
	L = ste_L;
	line = sprintf("%s  /  Chapter %g of %g", sty_ltitle[L], ste_group + 1, sty_nch[L]);
	if (strlen(ste_rev) && strcmp(ste_title, sprintf("Chapter %g", ste_group + 1))) line = strcat(line, "   ", ste_title);
	sui_text([16, 12], SZ_HEAD, ui_fit_text(line, size_x - 294, SZ_HEAD), COL_ACCENT, 1, 0);
	Ste_Line([16, size_y - 30], size_x - 32, strlen(ste_notice) ? ste_notice : ste_dirty ? "Unpublished changes" : ste_tier, ste_dirty ? SUI_THEME_WARN : COL_DIM);
	if (ste_phase) return TRUE;
	if (ui_button("ste_close", [size_x - 136, 10], [120, 30], "Close editor")) { Ste_Back(); return TRUE; }
	if (L >= sty_n || strcmp(ste_id, sty_lid[L])) { ste_open = FALSE; return TRUE; }
	if (!ste_dirty)
	if (ui_button("ste_reload", [size_x - 236, 10], [92, 30], "Reload"))
	{
		Ste_Send(0, ste_group);
		Sty_AskList();
		return TRUE;
	}
	if (!strlen(ste_rev)) return TRUE;
	if (size_x < 600 || size_y < 320)
	{
		Ste_Line('16 88 0', size_x - 32, "Use a larger window or reduce UI scale to edit.", COL_DIM);
		if (ste_dirty)
		if (ui_button("ste_small_discard", '16 124 0', '150 32 0', "Discard draft")) Ste_Select(ste_i);
		return TRUE;
	}
	ste_compact = size_y < 510;
	ste_wide = (size_x >= 940 && size_y >= 612);
	ste_row = ste_wide ? 74 : 54;
	left = min(392, floor((size_x - (ste_wide ? 64 : 48)) * 0.39));
	h = size_y - 36;
	if (!ste_dirty)
	{
		if (ste_group > 0)
		if (ui_button("ste_prev", '16 54 0', '40 30 0', "<")) Ste_Send(0, ste_group - 1);
		if (ui_button("ste_chapters", '62 54 0', [left - 92, 30], ste_chapters ? "Show slots" : "Chapters", ste_chapters))
		{ ste_chapters = !ste_chapters; ste_reveal = TRUE; }
		if (ste_group + 1 < sty_nch[L])
		if (ui_button("ste_next", [left - 24, 54], '40 30 0', ">")) Ste_Send(0, ste_group + 1);
	}
	else Ste_Line('16 60 0', left, sprintf("Chapter %g  /  Draft in progress", ste_group + 1), COL_DIM);
	if (ste_phase) return TRUE;
	Ste_Line('16 98 0', left, ste_chapters ? "Choose a chapter" : ste_counts, COL_TEXT);
	listheight = h - 122;
	if (!ste_chapters && !ste_dirty)
	{
		listheight -= 40;
		if (ui_button("ste_add", [16, h - 32], [left, 32], "+ Add map", TRUE))
		{
			for (k = 0; k < ste_count; k++) if (Ste_Empty(k)) break;
			Ste_Select(k);
			ste_reveal = TRUE;
		}
	}
	if (ste_dirty) ste_chapters = FALSE;
	Ste_List('16 122 0', [left, listheight]);
	if (!ste_phase)
	{
		if (ste_wide) Ste_Detail([left + 48, 54], [size_x - left - 64, h - 54]);
		else Ste_Detail([left + 32, 54], [size_x - left - 48, h - 54]);
	}
	return TRUE;
};
