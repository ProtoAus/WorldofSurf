// Story/Event catalogue editor, drawn in the existing Story pane using SUI.
// An install signs only the exact JSON request; every write is checked by surfd.
// One slot is 3 metadata fields + 4 requirements in the string buffer.
#define STE_STRIDE 7
float ste_L, ste_group, ste_req, ste_phase, ste_sent, ste_kind;
float ste_buf, ste_count, ste_i, ste_off, ste_bulk, ste_confirm;
float ste_dirty, ste_pending_group;  // 1: map draft, 2: group draft
vector ste_scroll;
string ste_rev, ste_payload, ste_hash, ste_notice;
string ste_map, ste_track, ste_rule[4], ste_unlock, ste_batch;
string ste_title, ste_counts, ste_missing, ste_tier, ste_saved_gate;
string ste_mapquery, ste_suggest[3];
float ste_mapscount;
float ste_mapcur, ste_trackcur, ste_rulecur[4], ste_unlockcur, ste_batchcur;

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

void(string note) Ste_Notice =
{
	Sty_Set(note, ste_notice);
};

void(float i) Ste_Select =
{
	local float m;
	ste_i = i;
	Sty_Set(i < ste_count ? bufstr_get(ste_buf, i * STE_STRIDE) : "", ste_map);
	Sty_Set(i < ste_count ? bufstr_get(ste_buf, i * STE_STRIDE + 1) : "0", ste_track);
	ste_off = i < ste_count ? stof(bufstr_get(ste_buf, i * STE_STRIDE + 2)) : 0;
	ste_mapcur = strlen(ste_map);
	ste_trackcur = strlen(ste_track);
	for (m = 0; m < 4; m++)
	{
		Sty_Set(i < ste_count ? bufstr_get(ste_buf, i * STE_STRIDE + 3 + m) : "", ste_rule[m]);
		ste_rulecur[m] = strlen(ste_rule[m]);
	}
	ste_dirty = ste_confirm = FALSE;
};

void(float kind, float chapter) Ste_Send =
{
	local float m;
	local string body, rev;
	if (ste_phase || clientstate() != 1 || !checkbuiltin(friends_sign)) return;
	body = sprintf("{\"action\":\"%s\",\"list\":%s,\"chapter\":%.0f", kind == 0 ? "read" : kind == 1 ? "slot" : "group",
	               Ste_Q(sty_lid[ste_L]), chapter);
	if (kind)
	{
		rev = ste_rev;
		body = strcat(body, ",\"rev\":", Ste_Q(rev));
		if (kind == 1)
		{
			if (ste_map == "" || strlen(ste_map) > 64) { Ste_Notice("Enter an exact map name."); return; }
			m = stof(ste_track);
			if ((ste_track != "" && ste_track != ftos(m)) || m < 0 || m > 63 || floor(m) != m)
			{ Ste_Notice("Bonus must be a whole number from 0 to 63."); return; }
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
			if (strlen(ste_unlock) > 4 || strlen(ste_batch) > 160) { Ste_Notice("Check unlock or requirement length."); return; }
			body = strcat(body, ",\"unlock\":", Ste_Q(ste_unlock), sprintf(",\"medal\":%.0f,\"rule\":", ste_bulk), Ste_Q(ste_batch));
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
	Ste_Notice(kind ? "Publishing..." : "Reading the chapter...");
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
	return sprintf("rules needed: Bronze %g   Silver %g   Gold %g   Platinum %g",
	       json_get_float(json_get_child_at_index(a, 0)), json_get_float(json_get_child_at_index(a, 1)),
	       json_get_float(json_get_child_at_index(a, 2)), json_get_float(json_get_child_at_index(a, 3)));
};

float(float req, float code, string body) Ste_Reply =
{
	local int root, slots, o, rules, tier;
	local float k, m, keep, reserved;
	local string nonce, expires, ticket, proof, pub, sig, error, rev;
	if (!ste_phase || req != ste_req) return FALSE;
	root = json_parse(body);
	if (!root || code || json_get_float(json_find_object_child(root, "ok")) != 1)
	{
		error = root ? json_get_string(json_find_object_child(root, "error")) : "";
		Ste_Notice(error == "" ? sprintf("Editor unavailable (%g). Reload before retrying.", code) : error);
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
	rev = json_get_string(json_find_object_child(root, "rev"));
	if (!MF_Hex(rev, 64)) { json_free(root); Ste_Notice("Invalid catalogue response."); return TRUE; }
	Sty_Set(rev, ste_rev);
	keep = ste_pending_group == ste_group ? ste_i : 0;
	if (ste_pending_group != ste_group) ste_scroll = '0 0 0';
	ste_group = ste_pending_group;
	Sty_Set(json_get_string(json_find_object_child(root, "title")), ste_title);
	o = json_find_object_child(root, "counts");
	reserved = json_get_float(json_find_object_child(o, "reserved"));
	Sty_Set(sprintf("%g map%s to add | %g listed | %g unlisted", reserved, reserved == 1 ? "" : "s",
	                json_get_float(json_find_object_child(o, "listed")), json_get_float(json_find_object_child(o, "hidden"))), ste_counts);
	if (json_get_float(json_find_object_child(root, "tier_chapters")) > 1)
	{
		tier = json_find_object_child(root, "tier");
		Sty_Set(sprintf("%s: %g maps to add across %g chapters", ste_title,
		        json_get_float(json_find_object_child(tier, "reserved")), json_get_float(json_find_object_child(root, "tier_chapters"))), ste_tier);
	}
	else Sty_Set("", ste_tier);
	Sty_Set(Ste_Missing(o), ste_missing);
	Sty_Set(json_get_string(json_find_object_child(root, "unlock")), ste_unlock);
	if (!ste_group) Sty_Set("First chapter is open", ste_saved_gate);
	else if (!strlen(ste_unlock)) Sty_Set("Automatic trophy unlock", ste_saved_gate);
	else Sty_Set(sprintf("Unlock: %s %s", ste_unlock, stof(ste_unlock) == 1 ? "trophy" : "trophies"), ste_saved_gate);
	ste_unlockcur = strlen(ste_unlock);
	Sty_Set("", ste_batch);
	ste_batchcur = 0;
	ste_bulk = -1;
	if (ste_buf) buf_del(ste_buf);
	ste_buf = buf_create();
	slots = json_find_object_child(root, "slots");
	ste_count = min(256, (float)json_get_length(slots));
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
	if (ste_kind)
	{
		Ste_Notice("Published. Player progress and unlocks update when the ladder refreshes.");
		Sty_Refresh();
		Sty_AskList();
	}
	else Ste_Notice("");
	return TRUE;
};

float() Ste_Back =
{
	if (!ste_open) return FALSE;
	if (ste_phase) return TRUE;
	if (ste_dirty) { Ste_Notice("Use Discard & close to discard unpublished changes."); return TRUE; }
	ste_open = FALSE;
	return TRUE;
};

// Track draft edits so chapter/slot switching never silently discards them.
void(string id, vector p, vector sz, __inout string s, __inout float cur, string placeholder) Ste_Field =
{
	local string old;
	old = strcat(s, "");
	ui_field(id, p, sz, s, cur, placeholder);
	if (strcmp(old, s)) { ste_dirty = strstrofs(id, "ste_g_") == 0 ? 2 : 1; ste_confirm = FALSE; }
};

void(vector pos, float width) Ste_MapSuggestions =
{
	local float i, n;
	local string query, name;
	query = strtolower(ste_map);
	if (strlen(query) < 2) return;
	if (query != ste_mapquery || ste_mapscount != ms_count)
	{
		Sty_Set(query, ste_mapquery);
		ste_mapscount = ms_count;
		for (i = 0; i < 3; i++) Sty_Set("", ste_suggest[i]);
		n = 0;
		for (i = 0; i < ms_count && n < 3; i++)
		{
			name = strtolower(bufstr_get(ms_name, i));
			if (name == query) { n = 0; Sty_Set("", ste_suggest[0]); break; }
			if (strstrofs(name, query) >= 0) { Sty_Set(name, ste_suggest[n]); n++; }
		}
	}
	if (ste_suggest[0] == "") return;
	sui_text(pos, SZ_LABEL, "Maps from the game library:", COL_DIM, 1, 0);
	for (i = 0; i < 3 && ste_suggest[i] != ""; i++)
		if (ui_button(sprintf("ste_hint%g", i), [pos_x, pos_y + 18 + i * 22], [width, 21],
		              ui_fit_text(ste_suggest[i], width - 18, SZ_LABEL)))
		{
			Sty_Set(ste_suggest[i], ste_map);
			ste_mapcur = strlen(ste_map);
			ste_confirm = FALSE;
		}
};

float(vector size, float L) Ste_Draw =
{
	local vector pos, rp, rs;
	local float k, m, n, left, y, fy, bv;
	local string id, line, map;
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
		if (sty_nch[L])
		if (ui_button("ste_open", [size_x - 154, 48], [138, 28], "Edit catalogue"))
		{
			ste_open = TRUE;
			ste_L = L; ste_group = ste_i = 0;
			sty_tab = L;
			ste_scroll = '0 0 0';
			ste_dirty = ste_confirm = 0;
			Sty_Set("", ste_rev);
			Ste_Send(0, 0);
		}
		return FALSE;
	}
	L = ste_L;
	if (!ste_phase)
	if (ui_button("ste_close", [size_x - 174, 46], [158, 30], ste_dirty ? "Discard & close" : "Close editor"))
	{
		ste_open = ste_dirty = FALSE;
		return TRUE;
	}
	line = sprintf("%s editor | Chapter %g of %g", sty_ltitle[L], ste_group + 1, sty_nch[L]);
	sui_text([16, 82], SZ_HEAD, ui_fit_text(line, size_x - 32, SZ_HEAD), COL_ACCENT, 1, 0);
	if (!ste_phase && !ste_dirty && ste_group > 0)
		if (ui_button("ste_prev", [16, 112], [78, 28], "Previous")) Ste_Send(0, ste_group - 1);
	if (!ste_phase && !ste_dirty && ste_group + 1 < sty_nch[L])
		if (ui_button("ste_next", [100, 112], [76, 28], "Next")) Ste_Send(0, ste_group + 1);
	if (!ste_phase)
		if (ui_button("ste_reload", [182, 112], [142, 28], ste_dirty ? "Discard & reload" : "Reload chapter")) Ste_Send(0, ste_group);
	line = strlen(ste_title) ? strcat(ste_title, " | ", ste_saved_gate) : ste_saved_gate;
	sui_text([332, 117], SZ_LABEL, ui_fit_text(line, size_x - 348, SZ_LABEL), COL_TEXT, 1, 0);
	sui_text([16, size_y - 30], SZ_LABEL, ui_fit_text(ste_notice, size_x - 32, SZ_LABEL), COL_DIM, 1, 0);
	if (ste_rev == "") return TRUE;
	if (size_x < 560 || size_y < 470)
	{
		sui_text([16, 158], SZ_LABEL, "Use a larger window or reduce UI scale to edit this chapter.", COL_DIM, 1, 0);
		return TRUE;
	}
	left = floor((size_x - 44) * 0.43);
	fy = size_y - 42;
	sui_text([16, 151], SZ_LABEL, ui_fit_text(ste_counts, size_x - 32, SZ_LABEL), COL_TEXT, 1, 0);
	if (ste_tier != "")
	{
		k = stringwidth(ste_counts, TRUE, SZ_LABEL) + 36;
		sui_text([k, 151], SZ_LABEL, ui_fit_text(ste_tier, size_x - k - 16, SZ_LABEL), COL_TEXT, 1, 0);
	}
	sui_text([16, 174], SZ_LABEL, ui_fit_text(ste_missing, size_x - 32, SZ_LABEL), COL_DIM, 1, 0);
	sui_style_box([16, 200], [left, fy - 200], 9, SUI_THEME_WELL, SUI_THEME_EDGE, 1);
	rp = '0 0 0';
	sui_list_view_begin("ste_slots", [17, 201], [left - 2, fy - 202], [left - 16, 28], ste_count + 1, ste_scroll, [0, 10]);
	for (k = sui_list_item(rp); k > -1; k = sui_list_item(rp))
	{
		rs = [left - 16, 28];
		id = sprintf("ste_slot%g", k);
		if (!ste_phase && !ste_dirty) sui_action_element(rp, rs, id, sui_noop);
		if (!ste_phase && !ste_dirty && sui_is_released(id)) Ste_Select(k);
		if (k == ste_i || sui_is_hovered(id)) sui_roundbox(rp, rs, 5, k == ste_i ? COL_ROW_SEL : COL_ROW_HOVER, 1);
		map = k < ste_count ? bufstr_get(ste_buf, k * STE_STRIDE) : "";
		bv = k < ste_count ? stof(bufstr_get(ste_buf, k * STE_STRIDE + 1)) : 0;
		line = k == ste_count ? "+ Append new map" : sprintf("%g. %s%s%s", k + 1,
		        map == "" ? "Reserved slot" : map, bv ? sprintf(" [B%g]", bv) : "",
		        stof(bufstr_get(ste_buf, k * STE_STRIDE + 2)) ? " (unlisted)" : "");
		sui_text(rp + '6 5 0', SZ_LABEL, ui_fit_text(line, rs_x - 12, SZ_LABEL), COL_TEXT, 1, 0);
	}
	sui_list_view_end();
	pos = [left + 28, 200];
	n = size_x - pos_x - 16;
	y = pos_y;
	if (ste_phase) return TRUE;
	if (ste_dirty != 2)
	{
	if (ste_i < ste_count && bufstr_get(ste_buf, ste_i * STE_STRIDE) != "")
	{
		line = ste_track == "0" ? ste_map : sprintf("%s | bonus %s", ste_map, ste_track);
		sui_text([pos_x, y + 5], SZ_LABEL, ui_fit_text(line, n - 106, SZ_LABEL), COL_TEXT, 1, 0);
		if (ui_button("ste_off", [pos_x + n - 101, y], [101, 26], ste_off ? "Relist" : "Unlist"))
		{ ste_off = !ste_off; ste_dirty = 1; ste_confirm = 0; }
	}
	else
	{
		Ste_Field("ste_map", [pos_x, y], [n - 74, 26], ste_map, ste_mapcur, "Type to find a server map");
		Ste_Field("ste_track", [pos_x + n - 68, y], [68, 26], ste_track, ste_trackcur, "Bonus");
	}
	y += 30;
	for (m = 0; m < 4; m++)
	{
		sui_text([pos_x, y + 4], SZ_LABEL, Ste_Medal(m), Sty_MedalCol(m), 1, 0);
		Ste_Field(sprintf("ste_r%g", m), [pos_x + 76, y], [n - 76, 24], ste_rule[m], ste_rulecur[m], "Empty, soon, finish, time 1:00.000...");
		y += 27;
	}
	if (ui_button("ste_save_map", [pos_x, y], [160, 26], ste_confirm == 1 ? "Confirm map change" : "Publish map", TRUE))
	{
		if (ste_confirm == 1) Ste_Send(1, ste_group);
		else { ste_confirm = 1; Ste_Notice("Publishing changes player progress. Click again to confirm."); }
	}
	}
	y = pos_y + 174;
	if (ste_dirty == 1)
	{
		if (ste_i == ste_count || bufstr_get(ste_buf, ste_i * STE_STRIDE) == "")
			Ste_MapSuggestions([pos_x, y], n);
		else sui_text([pos_x, y], SZ_LABEL, "Publish or discard the map draft to edit the chapter.", COL_DIM, 1, 0);
		return TRUE;
	}
	if (ste_group)
		Ste_Field("ste_g_unlock", [pos_x, y], [n, 24], ste_unlock, ste_unlockcur, "Unlock trophies (empty = automatic)");
	else sui_text([pos_x, y + 4], SZ_LABEL, "First chapter is always open", COL_DIM, 1, 0);
	y += 27;
	if (ui_button("ste_bulk", [pos_x, y], [110, 24], ste_bulk < 0 ? "Unlock only" : Ste_Medal(ste_bulk)))
	{ ste_bulk = ste_bulk == 3 ? -1 : ste_bulk + 1; ste_dirty = 2; ste_confirm = 0; }
	if (ste_bulk >= 0)
		Ste_Field("ste_g_batch", [pos_x + 116, y], [n - 116, 24], ste_batch, ste_batchcur, "Rule for all listed maps (empty clears)");
	y += 27;
	if (ui_button("ste_save_group", [pos_x, y], [176, 26], ste_confirm == 2 ? "Confirm chapter change" : "Publish chapter", TRUE))
	{
		if (ste_confirm == 2) Ste_Send(2, ste_group);
		else { ste_confirm = 2; Ste_Notice("This affects the whole chapter. Click again to confirm."); }
	}
	return TRUE;
};
