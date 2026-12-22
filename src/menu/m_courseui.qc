// P2411. Shared by the Maps list and the profile's clean WOS progress tab.
// A single hit target per strip keeps even the tallest list within sui's budget.
float cr_x[11], cr_w[11];
float cr_profile_ver, cr_profile_filter;
#define CR_NAME 1
#define CR_TIER 2
#define CR_TYPE 3
#define CR_ZONES 4
#define CR_BONUSES 5
#define CR_FINISHERS 6
#define CR_WR 7
#define CR_PB 8
#define CR_PROGRESS 9

string(float row, float idx) Course_Type =
{
	local string layout;
	layout = Course_Fact(idx, 7);
	if (!strcmp(layout, "linear") || !strcmp(layout, "staged")) return layout;
	return bufstr_get(ms_layout, row);
};
float(float row, float idx) Course_Tier =
{
	local float mt, kt;
	mt = stof(bufstr_get(ms_momtier, row)); kt = stof(bufstr_get(ms_ksftier, row));
	if (ms_tier && (mt == ms_tier || kt == ms_tier)) return ms_tier;
	if (kt && (ms_srcf == SRC_BIT_CSS || !mt)) return kt;
	return mt > 0 ? mt : stof(Course_Fact(idx, 6));
};
float(float row, float idx, float k) Course_Zones =
{
	local string group, tok;
	local vector n;
	if (k == 1 && !strcmp(Course_Type(row, idx), "linear"))
	{
		n_x = stof(Course_Fact(idx, 5));
		return n_x > 0 ? n_x : -1;
	}
	group = Course_Bits(idx, k);
	if (idx >= 0 && strstrofs(group, "?") < 0)
	{
		n = Course_Count(group); return n_x + n_y + n_z;
	}
	tok = LS_Tok(bufstr_get(ms_meta, row), k == 1 ? MT_STAGES : MT_BONUS);
	if (strcmp(tok, "") && strcmp(tok, "-")) return stof(tok);
	return -1;
};

// P2483 (Lex: "sort the maps of interest to the top ... stages left should show the maps you've completed stages on
// first"): under a filter with no column sort, courses of the filtered kind (stages, bonuses; all of them for Main
// missing or One left) you have some done of first, the most complete first, then fewest open; then the rest by name.
string(float idx) Course_Interest =
{
	local vector n, g;
	local float k, frac;
	n = '0 0 0';
	for (k = 0; k < 3; k += 1)
	{
		if (k == 0 && (cr_filter & (CR_STAGE | CR_BONUS))) continue;           // main counts only for the whole-map filters
		if (k == 1 && (cr_filter & CR_BONUS) && !(cr_filter & CR_STAGE)) continue;
		if (k == 2 && (cr_filter & CR_STAGE) && !(cr_filter & CR_BONUS)) continue;
		g = Course_Count(Course_Bits(idx, k));
		if (g_x > 0) n_x += g_x;
		if (g_x >= 0) n_y += g_y;
	}
	if (n_x <= 0) return sprintf("1%06.0f%04.0f", 999999, min(9999, n_y));
	frac = n_x / (n_x + n_y);
	return sprintf("0%06.0f%04.0f", floor((1 - frac) * 999999), min(9999, n_y));
};

// Only explicit column sorts use buf_sort: fixed-width decimal keys sort
// numerically. The name and row id break ties; unknowns stay last both ways.
void() Course_Order =
{
	local float i, row, idx, er, v, absent;
	local string name, prefix, key;
	local strbuf order;
	if (ms_viewcount < 2) return;
	order = buf_create();
	for (i = 0; i < ms_viewcount; i += 1)
	{
		row = stof(bufstr_get(ms_view, i)); er = ui_eff(row); idx = Course_Index(er);
		name = strtolower(bufstr_get(ms_name, row));
		absent = FALSE; v = -1; key = "";
		if (!cr_sort)       // P2483: a filter alone lists the maps you have started first (Course_Interest)
		{
			bufstr_add(order, sprintf("%s %s %08.0f", Course_Interest(idx), name, row), TRUE);
			continue;
		}
		if (cr_sort == CR_NAME) key = name;
		else if (cr_sort == CR_TYPE)
		{
			key = Course_Type(row, idx); absent = !strcmp(key, "");
		}
		else
		{
			if (cr_sort == CR_TIER) v = Course_Tier(row, idx);
			else if (cr_sort == CR_ZONES || cr_sort == CR_BONUSES) v = Course_Zones(row, idx, cr_sort - 3);
			else if (idx >= 0)
			{
				if (cr_sort == CR_PROGRESS) v = stof(Course_Fact(idx, 8));
				else v = stof(Course_Fact(idx, cr_sort - 5));
			}
			absent = (v < 0 || (!v && (cr_sort == CR_WR || cr_sort == CR_PB || cr_sort == CR_TIER)));
			key = sprintf("%010.0f", max(0, v));
		}
		prefix = absent == cr_desc ? "0" : "1";
		bufstr_add(order, sprintf("%s%s %s %08.0f", prefix, key, name, row), TRUE);
	}
	buf_sort(order, 0, cr_sort ? cr_desc : FALSE);
	for (i = 0; i < ms_viewcount; i += 1)
	{
		key = bufstr_get(order, i);
		bufstr_set(ms_view, i, ftos(stof(substring(key, strlen(key) - 8, 8))));
	}
	buf_del(order);
};

void(float inner, float shortpanel) Course_Filters =
{
	local string summary;
	if (inner < 450) { cr_details = TRUE; return; }
	if (UK_Link("cs_morefilters", [16, shortpanel ? 2 : 8], [110, 28], cr_details ? "Fewer filters" : "More filters", UI_MAP_FILTER_FONT, COL_ACCENT))
		cr_details = !cr_details;
	if (cr_details) return;
	summary = "Default";
	if (ms_srcf) summary = strcat(summary, ms_srcf == SRC_BIT_MOM ? " / MOM" : " / CS:S");
	if (ms_favonly) summary = strcat(summary, " / Favourites");
	if (ms_showall) summary = strcat(summary, " / Show all");
	UK_Text([140, shortpanel ? 8 : 14], UI_MAP_FILTER_FONT, UK_Fit(summary, inner - 124, UI_MAP_FILTER_FONT), COL_DIM, 1);
};

string(float k) Course_Column =
{
	if (k == 1) return "Map";
	if (k == 2) return "Tier";
	if (k == 3) return "Type";
	if (k == 4) return "Zones";
	if (k == 5) return "Bonus";
	if (k == 6) return "Finishers";
	if (k == 7) return "WR";
	if (k == 8) return "Your PB";
	return "Progress";
};
string(float bit) Course_FilterLabel =
{
	if (bit == CR_MAIN) return "Main missing";
	if (bit == CR_STAGE) return "Stages left";
	if (bit == CR_BONUS) return "Bonuses left";
	return "One left";
};

float(float width, float y) Course_Header =
{
	local float x, k, w, bit, h, available;
	local string id, title, note;
	local vector col;
	available = width - 14;
	cr_show = (available >= 510 && ui_cs_size_y - y >= 177);
	if (!cr_show)
	{
		if ((cr_filter || cr_sort) && ui_cs_size_y - y >= 112)
		{
			if (UK_Link("cr_clear", [16, y], [210, 24], "Reset progress filters / sort", 14, COL_ACCENT)) cr_filter = cr_sort = cr_desc = 0;
			y += 26;
		}
		return y;
	}
	x = 16;
	if (cr_known || cr_filter)
	{
		for (bit = 1; bit <= 8; bit *= 2)
		{
			id = strcat("cr_left", ftos(bit)); title = Course_FilterLabel(bit);
			w = ui_map_flag_w(title, 24);
			if (x + w > available + 16) { x = 16; y += 28; }
			if (ui_map_flag(id, [x, y], 24, title, cr_filter & bit, TRUE)) cr_filter ^= bit;
			x += w + 6;
		}
		sui_tooltip_for("cr_left8", "Started and missing exactly one clean time. Excludes unknown courses.", 2);
	}
	if (cr_filter || cr_sort)
	{
		if (x + 54 > available + 16) { x = 16; y += 28; }
		if (UK_Link("cr_clear", [x + 4, y], [50, 24], "Reset", UI_MAP_FILTER_FONT, COL_ACCENT)) cr_filter = cr_sort = cr_desc = 0;
		x += 62;
	}
	note = Course_Status();
	if (available + 16 - x >= UK_TextW(note, 14))
		UK_TextR([available + 16, y + 5], 14, note, COL_DIM, 1);
	y += 28;
	cr_w[2] = 59;
	cr_w[3] = available >= 815 ? 62 : 0;
	cr_w[4] = available >= 675 ? 62 : 0;
	cr_w[5] = available >= 725 ? 58 : 0;
	cr_w[6] = available >= 595 ? 76 : 0;
	cr_w[7] = available >= 915 ? 92 : 0;
	cr_w[8] = available >= 630 ? 94 : 0;
	cr_w[9] = available >= 975 ? 166 : 116;
	cr_w[10] = 102;
	cr_w[1] = available - 28;
	for (k = 2; k <= 10; k += 1) cr_w[1] -= cr_w[k];
	x = 28; h = 24;
	sui_fill([16, y], [width, h], SUI_THEME_CHIP, 0.92, 0);
	for (k = 1; k <= 10; k += 1)
	{
		cr_x[k] = x; w = cr_w[k]; x += w;
		if (!w || k == 10) continue;
		id = strcat("cr_sort", ftos(k));
		col = cr_sort == k ? COL_ACCENT : COL_DIM;
		if (UK_Link(id, [17 + cr_x[k], y], [w - 1, h], Course_Column(k), 14, col))
		{
			cr_desc = cr_sort == k ? !cr_desc : (k == CR_FINISHERS);
			cr_sort = k;
		}
		if (cr_sort == k) sui_fill([17 + cr_x[k], y + (cr_desc ? h - 2 : 0)], [w - 8, 2], COL_ACCENT, 1, 0);
		if (k == 2) sui_tooltip_for(id, "Momentum / CS:S. A tier filter matches either source.", 2);
		if (k == 4) sui_tooltip_for(id, "S: separately timed stages. CP: checkpoints on a linear run.", 2);
		if (k == 6) sui_tooltip_for(id, "Distinct players with a clean WOS main time on this build.", 2);
		if (k == 9) sui_tooltip_for(id, "Sort by courses left. Main / stages / round bonuses. Green: time set. Red: open. Grey: unknown.", 2);
	}
	return y + h;
};

void(float idx) Course_Select =
{
	if (idx < 0 || ui_join_busy()) return;
	cr_sheet = TRUE; cr_target = idx; cr_owner = menu_screen; cr_page = 0;
	sui_text_unfocus();
};

vector(string status) Course_Colour =
{
	if (!strcmp(status, "1")) return SUI_THEME_GOOD;
	if (!strcmp(status, "0")) return SUI_THEME_BAD;
	return SUI_THEME_MUTED;
};

// No per-cell action allocations. The whole strip opens a larger numbered
// course picker, including when there are too many courses for one row.
void(string id, vector p, float width, float idx) Course_Strip =
{
	local float i, k, x, w, n;
	local string group, s, status;
	local vector col, count, a, b;
	if (idx < 0) { UK_Text(p + '0 6 0', 14, "-", COL_DIM, 1); return; }
	sui_action_element(p, [width, 26], id, sui_noop);
	if (sui_is_hovered(id)) sui_fill(p, [width - 4, 25], SUI_THEME_HOVER, 0.9, 0);
	a = Course_Count(Course_Bits(idx, 1)); b = Course_Count(Course_Bits(idx, 2));
	count = a + b; n = count_x + count_y + count_z;
	w = bound(7, floor((width - 29) / max(1, n)) - 2, 14);
	x = 2;
	for (k = 0; k < 3; k += 1)
	{
		if (k && n * (w + 2) > width - 29)
		{
			if (count_z) s = "?";
			else s = sprintf("S %g/%g  B %g/%g", a_x, a_x+a_y, b_x, b_x+b_y);
			UK_Text(p + [x, 7], 12, UK_Fit(s, width - x - 3, 12), COL_DIM, 1);
			break;
		}
		group = Course_Bits(idx, k);
		for (i = 0; i < strlen(group); i += 1)
		{
			status = substring(group, i, 1);
			if (!strcmp(status, "-")) continue;
			col = Course_Colour(status);
			sui_roundbox(p + [x, 6], [k ? w : 16, 14], k == 2 ? min(7, w*0.5) : 2, col, !strcmp(status, "1") ? 0.84 : 0.47);
			if (!k || w >= 10)
				UK_TextC(p + [x + (k ? floor(w/2) : 8), 7], 12, !strcmp(status, "1") ? "+" : (!strcmp(status, "0") ? "-" : "?"), !strcmp(status, "1") ? SUI_THEME_WELL : COL_TEXT, 1);
			x += (k ? w : 16) + 2;
		}
		x += 3;
	}
	sui_tooltip_for(id, "View main, stages and bonuses. + time set, - open, ? unknown.", 2);
	if (sui_is_released(id) && sui_is_clicked(id)) Course_Select(idx);
};

string(float idx, float k) Course_Time =
{
	local int ms;
	ms = Mlb_Stoi(Course_Fact(idx, k));
	return ms > 0i ? Time_MsString(ms) : "-";
};

void(vector rp, vector rs, float idx, float real, float er, float hot) Course_Row =
{
	local float key, t, k, n, x, nw, mt, kt;
	local string name, author, label, layout, note, have, detail;
	local vector col;
	key = Course_Index(er);
	name = bufstr_get(ms_name, real); have = bufstr_get(ms_have, er);
	mt = stof(bufstr_get(ms_momtier, real)); kt = stof(bufstr_get(ms_ksftier, real));
	Fav_Button(rp + '5 4 0', 18, strcat("cs_fav", ftos(idx)), name);
	nw = cr_w[1] - 8;
	if (strcmp(bufstr_get(ms_var, real), ""))
	{
		nw -= 96;
		ui_build_switch(rp + [cr_x[2] - 96, 4], real, idx);
	}
	col = hot ? COL_ACCENT : COL_TEXT;
	if (strcmp(bufstr_get(ms_zoned, er), "1")) col = SUI_THEME_BAD;
	UK_Text(rp + [cr_x[1], 5], 16, UK_Fit(name, nw, 16), col, 1);
	if (hot)
	{
		author = bufstr_get(ms_author, er);
		if (!strcmp(author, "")) author = bufstr_get(ms_author, real);
		if (!strcmp(author, "") && key >= 0) author = bufstr_get(cr_authors[cr_live], key);
		note = bufstr_get(ms_name, er);
		if (strcmp(author, "")) note = strcat(note, " by ", author);
		note = strcat(note, " / MOM ", mt ? strcat("T", ftos(mt)) : "-", " / CS:S ", kt ? strcat("T", ftos(kt)) : "-");
		if (strcmp(bufstr_get(ms_zoned, er), "1")) note = strcat(note, " / no zones");
		detail = ui_deps_text(real);
		if (strcmp(detail, "")) note = strcat(note, " / needs ", detail);
		if (!strcmp(bufstr_get(ms_new, real), "1")) note = strcat(note, " / new");
		if (strcmp(have, "1")) note = strcat(note, " / ", ui_dl_size(stof(bufstr_get(ms_dlkb, er))));
		n = ui_map_players(er);
		if (n >= 0) note = strcat(note, sprintf(" / %g playing", n));
		sui_tooltip_for(strcat("cs_row", ftos(idx)), note, 2);
	}
	t = Course_Tier(real, key); layout = Course_Type(real, key);
	for (k = 2; k < 9; k += 1)
	{
		if (!cr_w[k]) continue;
		x = cr_x[k]; col = COL_DIM; label = "-";
		if (k == CR_TIER && t > 0)
		{
			label = strcat("T", ftos(t)); col = UK_TierColour(t);
			if (mt && kt && mt != kt) label = sprintf("T%g/%g", mt, kt);
		}
		if (k == CR_TYPE && strcmp(layout, "")) label = layout;
		if (k == CR_ZONES || k == CR_BONUSES)
		{
			n = Course_Zones(real, key, k - 3);
			if (n >= 0) label = ftos(n);
			if (k == CR_ZONES && n > 0) label = strcat(label, !strcmp(layout, "linear") ? " CP" : " S");
		}
		if (k == CR_FINISHERS && key >= 0) { label = Course_Fact(key, 1); col = COL_TEXT; }
		if (k == CR_WR || k == CR_PB)
		{
			label = Course_Time(key, k - 5);
			if (k == CR_PB && strcmp(label, "-")) col = SUI_THEME_GOOD;
		}
		UK_Text(rp + [x, 6], 14, UK_Fit(label, cr_w[k] - 4, 14), col, 1);
	}
	Course_Strip(strcat("cr_strip", ftos(idx)), rp + [cr_x[9], 0], cr_w[9], key);
	Mrow_Action(rp + [rs_x - 96, 2], idx, real, er, have);
};

string(float k, float i) Course_Label =
{
	if (!k) return "Main";
	return strcat(k == 1 ? "Stage " : "Bonus ", ftos(i + 1));
};

void(vector size) Course_Sheet =
{
	local vector p, sz, col;
	local float k, i, n, start, perpage, y, hit, track, leg, idx, count;
	local string group, status, name, label, note, id, by;
	if (!cr_valid || cr_owner != menu_screen) { Course_Close(); return; }
	idx = cr_target; name = bufstr_get(cr_names[cr_live], idx);
	by = bufstr_get(cr_authors[cr_live], idx);
	count = 1;
	for (k = 1; k <= 2; k += 1)
	{
		group = Course_Bits(idx, k);
		for (i = 0; i < strlen(group); i += 1)
			if (str2chr(group, i) != 45 && str2chr(group, i) != 63) count += 1;
	}
	sz = [min(size_x - 20, 570), min(size_y - 20, 490, 135 + 28 * count)];
	cr_page = min(cr_page, floor((count - 1) / max(1, floor((sz_y - 135) / 28))));
	p = [floor((size_x - sz_x)/2), floor((size_y - sz_y)/2)];
	sui_fill('0 0 0', size, SUI_THEME_WELL, 0.84, 0);
	sui_style_box(p, sz, 10, SUI_THEME_PANEL, SUI_THEME_EDGE, 1);
	sui_push_frame(p, sz);
	UK_Text([16, 12], 20, UK_Fit(name, sz_x - 92, 20), COL_TEXT, 1);
	if (UK_Link("cr_close", [sz_x - 65, 8], [58, 30], "Close", 16, COL_ACCENT)) Course_Close();
	note = "WOS / clean";
	if (strcmp(by, "")) note = strcat(note, " / by ", by);
	UK_Text([16, 39], 14, UK_Fit(note, sz_x - 32, 14), COL_DIM, 1);
	note = sprintf("Main WR %s    PB %s    Finishers %s", Course_Time(idx, 2), Course_Time(idx, 3), Course_Fact(idx, 1));
	if (stof(Course_Fact(idx, 4)) > 0) note = strcat(note, "    Rank #", Course_Fact(idx, 4));
	UK_Text([16, 64], 14, UK_Fit(note, sz_x - 32, 14), COL_TEXT, 1);
	perpage = max(1, floor((sz_y - 135) / 28));
	start = cr_page * perpage; n = hit = track = leg = 0; y = 90;
	for (k = 0; k < 3; k += 1)
	{
		group = Course_Bits(idx, k);
		for (i = 0; i < strlen(group); i += 1)
		{
			status = substring(group, i, 1);
			if (!strcmp(status, "-") || (k && !strcmp(status, "?"))) continue;
			n += 1;
			if (n <= start || n > start + perpage) continue;
			label = Course_Label(k, i);
			id = sprintf("cr_board%g_%g", k, i + 1);
			col = Course_Colour(status);
			sui_fill([12, y], [sz_x - 24, 27], sui_is_hovered(id) ? SUI_THEME_HOVER : SUI_THEME_WELL, 0.86, 0);
			UK_Text([22, y + 6], 16, label, COL_TEXT, 1);
			UK_Text([126, y + 6], 14, !strcmp(status, "1") ? "Time set" : (!strcmp(status, "0") ? "Still open" : "Unknown"), col, 1);
			if (UK_Link(id, [sz_x - 119, y], [100, 27], "Leaderboard", 14, COL_ACCENT))
			{ hit = TRUE; track = k == 2 ? i + 1 : 0; leg = k == 1 ? i + 1 : 0; }
			y += 28;
		}
	}
	if (start >= n) cr_page = 0;
	if (cr_page > 0)
	if (UK_Link("cr_prev", [15, sz_y - 37], [100, 28], "Previous", 14, COL_ACCENT)) cr_page -= 1;
	if (n > start + perpage)
	if (UK_Link("cr_next", [sz_x - 72, sz_y - 37], [60, 28], "Next", 14, COL_ACCENT)) cr_page += 1;
	sui_pop_frame();
	if (hit)
	if (Mlb_Browse(name, "ranked", ftos(track), ftos(leg), "clean", "", "", ""))
	{
		mlb_backprogress = mlb_backstats = cr_owner == SCREEN_STATS;
		Course_Close();
	}
};

// Profile totals cover all clean WOS exact builds in the catalogue; unlike
// the earlier tier chart these are not folded across ports or imported sources.
void(vector p, vector sz, string who) Course_Profile =
{
	local float i, j, mask, w, x, pct, k, done, total, idx, y, tw;
	local vector d, t, lp, col;
	local string label, id, title;
	Course_Want(who);
	if (!cr_known)
	{
		UK_Text(p + '0 16 0', 16, Course_Status(), COL_DIM, 1);
		return;
	}
	d = cr_done[cr_live]; t = cr_total[cr_live];
	w = floor((sz_x - 20) / 3);
	for (i = 0; i < 3; i += 1)
	{
		x = p_x + (w + 10) * i;
		done = i == 0 ? d_x : (i == 1 ? d_y : d_z);
		total = i == 0 ? t_x : (i == 1 ? t_y : t_z);
		col = i == 0 ? SUI_THEME_GOOD : (i == 1 ? COL_ACCENT : SUI_THEME_WARN);
		title = i == 0 ? "Maps" : (i == 1 ? "Stages" : "Bonuses");
		id = strcat("cr_bar", ftos(i)); k = 1 << i;
		sui_action_element([x, p_y], [w, 64], id, sui_noop);
		if (sui_is_hovered(id) || cr_kind == k) sui_roundbox([x, p_y], [w, 64], 4, SUI_THEME_HOVER, 0.72);
		UK_Text([x + 7, p_y + 7], 14, title, COL_TEXT, 1);
		UK_TextR([x + w - 7, p_y + 7], 14, sprintf("%g/%g", done, total), col, 1);
		pct = total ? done / total : 0;
		sui_fill([x + 7, p_y + 28], [w - 14, 5], SUI_THEME_EDGE, 1, 0);
		if (done) sui_fill([x + 7, p_y + 28], [floor((w - 14)*pct), 5], col, 1, 0);
		UK_Text([x + 7, p_y + 41], 14, total ? sprintf("%g%%   %g left", floor(100*pct), total - done) : "Unknown", COL_DIM, 1);
		if (sui_is_released(id) && sui_is_clicked(id)) cr_kind = k;
	}
	p_y += 72; sz_y -= 72;
	k = cr_kind;
	if (cr_kind == CR_BONUS) k = 3;
	if (cr_kind == CR_ONE) k = 4;
	i = UK_Segs("cr_profile", p, 26, "All|Main missing|Stages left|Bonuses left|One left", 5, k, 14, 14);
	if (i == 0) cr_kind = 0;
	if (i > 0) cr_kind = 1 << (i - 1);
	if (cr_profile_ver != cr_version || cr_profile_filter != cr_kind)
	{
		if (cr_profile_ver) buf_del(cr_match);
		cr_match = buf_create(); cr_matches = 0;
		if (cr_profile_filter != cr_kind) cr_scroll = '0 0 0';
		for (i = 0; i < cr_count[cr_live]; i += 1)
		{
			mask = stof(Course_Fact(i, 0));
			if (cr_kind && !(mask & cr_kind)) continue;
			bufstr_add(cr_match, ftos(i), TRUE); cr_matches += 1;
		}
		cr_profile_ver = cr_version; cr_profile_filter = cr_kind;
	}
	if (sz_x > 615) UK_TextR([p_x + sz_x, p_y + 6], 14, sprintf("%s   %g maps", Course_Status(), cr_matches), COL_DIM, 1);
	p_y += 31; sz_y -= 31;
	if (sz_y < 54) return;
	if (!cr_matches) { UK_Text(p + '0 12 0', 14, "No matching courses.", COL_DIM, 1); return; }
	tw = sz_x - 14;
	UK_Text(p + '6 4 0', 14, "Map / exact build", COL_DIM, 1);
	if (tw >= 610) UK_Text(p + [tw - 465, 4], 14, "Finishers", COL_DIM, 1);
	if (tw >= 510) UK_Text(p + [tw - 366, 4], 14, "PB", COL_DIM, 1);
	if (tw >= 510) UK_Text(p + [tw - 266, 4], 14, "Rank", COL_DIM, 1);
	UK_Text(p + [tw - 194, 4], 14, "Main / stages / bonuses", COL_DIM, 1);
	p_y += 24; sz_y -= 24;
	lp = '0 0 0';
	sui_list_view_begin("cr_list", p, sz, [tw, 28], cr_matches, cr_scroll, [0, 10]);
	for (j = sui_list_item(lp); j > -1; j = sui_list_item(lp))
	{
		idx = stof(bufstr_get(cr_match, j)); y = lp_y + 6;
		id = strcat("cr_pick", ftos(j));
		if (j & 1) sui_fill(lp, [tw, 28], SUI_THEME_WELL, 0.64, 0);
		label = bufstr_get(cr_names[cr_live], idx);
		w = tw - 208;
		if (tw >= 510) w = tw - 380;
		if (tw >= 610) w = tw - 480;
		if (UK_Link(id, lp + '6 0 0', [w, 28], label, 16, COL_TEXT)) Course_Select(idx);
		if (tw >= 610) UK_Text([lp_x + tw - 465, y], 14, Course_Fact(idx, 1), COL_DIM, 1);
		if (tw >= 510)
		{
			UK_Text([lp_x + tw - 366, y], 14, Course_Time(idx, 3), COL_TEXT, 1);
			label = Course_Fact(idx, 4);
			UK_Text([lp_x + tw - 266, y], 14, stof(label) ? strcat("#", label) : "-", COL_DIM, 1);
		}
		Course_Strip(strcat("cr_profile_strip", ftos(j)), lp + [tw - 194, 1], 190, idx);
	}
	sui_list_view_end();
};
