/*
  cl_mapmenu.qc -- P2638: the map menu !maps opens, in the vote box's place on the left.

  A keycap card like the vote's: 1-7 pick a map, 8 and 9 turn the page (left and right too), 0 or
  Escape closes. The server owns the list (sv_mapmenu.qc) and sends a page at a time. While it is up
  the digits are its own, so it shuts by itself: on a pick, on a vote, and after 20 quiet seconds.
*/
#define MM_ROWS  7
#define MM_QUIET 20

float mm_open, mm_page, mm_pages, mm_count, mm_others, mm_rows, mm_used, mm_wait, mm_nodigit;
string mm_filter, mm_label;
string mm_name[MM_ROWS];
float mm_tier[MM_ROWS], mm_kind[MM_ROWS];

void() MapMenu_Init =
{
	registercommand("map_menu");
	registercommand("wos_maplist");
	registercommand("wos_maprow");
};

void() MapMenu_Close = { mm_open = mm_wait = 0; };

void(float page, string filter) MapMenu_Ask =
{
	mm_used = cltime; mm_wait = cltime + 4;
	localcmd(sprintf("cmd maplist_page %g %s\n", page, filter));
};

string(string old, string value) MapMenu_Keep =
{
	if (strlen(old)) strunzone(old);
	return strzone(value);
};

// The current map's row is shown but not a pick.
float(float i) MapMenu_Here =
{
	return i < mm_rows && !strcasecmp(mm_name[i], serverkey("map"));
};

float(float argc) MapMenu_Command =
{
	local float i, up;
	local string c;

	c = argv(0);
	if (c == "map_menu")
	{
		if (argv(1) == "status")        // for harnesses, one grep-able line each
		{
			print(sprintf("map_menu: open %g page %g/%g count %g others %g label %s filter %s\n", mm_open, mm_page, mm_pages, mm_count, mm_others, mm_label, mm_filter));
			for (i = 0; i < mm_rows; ++i) print(sprintf("map_menu:  %g T%g %s%s\n", i + 1, mm_tier[i], mm_name[i], MapMenu_Here(i) ? " <- here" : ""));
			return TRUE;
		}
		if (argv(1) == "close" || (argc == 1 && mm_open)) { MapMenu_Close(); return TRUE; }
		up = mm_open;
		mm_open = TRUE;
		if (!up) { mm_rows = mm_count = 0; mm_page = mm_pages = 1; mm_nodigit = cltime + 0.3; }
		MapMenu_Ask(1, argv(2));
		return TRUE;
	}
	if (c == "wos_maplist")
	{
		if (argc != 7 || !mm_open) return TRUE;
		mm_page = stof(argv(1)); mm_pages = max(1, stof(argv(2))); mm_count = stof(argv(3)); mm_others = stof(argv(6));
		mm_filter = MapMenu_Keep(mm_filter, argv(4));
		mm_label = MapMenu_Keep(mm_label, strreplace("_", " ", argv(5)));
		mm_rows = mm_wait = 0;
		return TRUE;
	}
	if (c == "wos_maprow")
	{
		i = stof(argv(1));
		if (argc != 5 || !mm_open || i != mm_rows || i >= MM_ROWS) return TRUE;
		mm_tier[i] = stof(argv(2)); mm_kind[i] = stof(argv(3));
		mm_name[i] = MapMenu_Keep(mm_name[i], argv(4));
		mm_rows = i + 1;
		return TRUE;
	}
	return FALSE;
};

void(float d) MapMenu_Page =
{
	if (mm_page + d < 1 || mm_page + d > mm_pages) { mm_used = cltime; return; }
	MapMenu_Ask(mm_page + d, mm_filter);
};

// Key-downs, after Vote_Track; the vote's bits say which held digits are taken (Vote_Key).
float(float scan) MapMenu_Key =
{
	local float s, b, d;

	if (!mm_open) return FALSE;
	if (scan == K_ESCAPE) { MapMenu_Close(); return TRUE; }
	if (scan == K_LEFTARROW || scan == K_RIGHTARROW) { MapMenu_Page(scan == K_LEFTARROW ? -1 : 1); return TRUE; }
	s = Vote_Slot(scan);
	if (s < 0) return FALSE;
	b = bitshift(1, s);
	if (vt_kmine & b) return TRUE;
	if (vt_krep || cltime < mm_nodigit) return FALSE;       // held from before the menu came up: its owner's
	vt_kmine = vt_kmine | b;
	d = s - 10 * floor(s / 10);
	mm_used = cltime;
	if (!d) MapMenu_Close();
	else if (d == 8 || d == 9) MapMenu_Page(d == 8 ? -1 : 1);
	else if (d <= mm_rows) if (!MapMenu_Here(d - 1))
	{
		localcmd(sprintf("cmd map_pick %s\n", mm_name[d - 1]));
		MapMenu_Close();
	}
	return TRUE;
};

void(vector scr) MapMenu_Draw =
{
	local vector p;
	local float sc, w, h, hh, lsz, ssz, y, i, total, tw;
	local string s, foot;

	if (!mm_open) return;
	if ((vt_on && vt_shown) || cltime - mm_used > MM_QUIET || isdemo()) { MapMenu_Close(); return; }

	sc  = ui_cv_scale;
	Font_Set(ui_font_ui);
	lsz = Font_Px(8 * sc);
	ssz = Font_Px(6 * sc);
	h   = 14 * sc;
	hh  = 15 * sc;
	tw  = stringwidth("T10", TRUE, [lsz, lsz]) + 6 * sc;
	w   = 150 * sc;
	for (i = 0; i < mm_rows; ++i)
		w = max(w, stringwidth(mm_name[i], TRUE, [lsz, lsz]) + h + tw + 18 * sc);
	w = min(w, scr_x * 0.42);
	total = 3 * sc + hh + (MM_ROWS + 3) * h + 3 * sc + 3 * sc + ssz * 2 + 6 * sc;   // seven rows always: turning a page keeps it still
	p = [floor(scr_x * cvar("hud_vote_x")), floor(min(scr_y * cvar("hud_vote_y"), scr_y - total - 8 * sc)), 0];
	_sui_round_draw(p, [w, total, 0], 5 * sc, SUI_THEME_PANEL, 0.92);

	y = p_y + 3 * sc;
	HUD_Text([p_x + 6 * sc, y + (hh - 2 * sc - lsz) * 0.5], strcat("Maps: ", strlen(mm_label) ? mm_label : "..."), lsz, SUI_THEME_TEXT, 1);
	HUD_TextR([p_x + w - 6 * sc, y + (hh - 2 * sc - lsz) * 0.5], mm_count ? sprintf("%g / %g", mm_page, mm_pages) : "", lsz, SUI_THEME_MUTED, 1);
	drawfill([p_x + 4 * sc, y + hh - 2 * sc, 0], [w - 8 * sc, 1, 0], SUI_THEME_EDGE_HI, 0.7, 0);
	y += hh;
	if (!mm_rows)
		HUD_Text([p_x + 6 * sc, y + (h - lsz) * 0.5], mm_wait > cltime ? "Loading..." : (mm_count ? "" : "No maps match"), lsz, SUI_THEME_DIM, 1);
	for (i = 0; i < mm_rows; ++i)
	{
		KeyMenu_Row([p_x, y + i * h], w, h, ftos(i + 1), UK_Fit(mm_name[i], w - h - tw - 14 * sc, lsz), MapMenu_Here(i) ? KM_INERT : KM_NORMAL, lsz, sc);
		s = MapMenu_Here(i) ? "here" : (mm_tier[i] ? sprintf("T%g", mm_tier[i]) : "");
		HUD_TextR([p_x + w - 6 * sc, y + i * h + (h - sc - lsz) * 0.5 + lsz * FONT_CAPDROP], s, lsz, (MapMenu_Here(i) || !mm_tier[i]) ? SUI_THEME_MUTED : UK_TierColour(mm_tier[i]), 1);
	}
	y += MM_ROWS * h + 3 * sc;
	KeyMenu_Row([p_x, y], w, h, "8", "Previous", mm_page > 1 ? KM_NORMAL : KM_INERT, lsz, sc);
	KeyMenu_Row([p_x, y + h], w, h, "9", "Next", mm_page < mm_pages ? KM_NORMAL : KM_INERT, lsz, sc);
	KeyMenu_Row([p_x, y + 2 * h], w, h, "0", "Close", KM_NORMAL, lsz, sc);
	y += 3 * h + 3 * sc;
	foot = mm_others ? sprintf("Starts a 15 s vote (%g %s here)", mm_others, mm_others == 1 ? "other" : "others") : "You're alone here: it changes at once";
	HUD_Text([p_x + 6 * sc, y], foot, ssz, SUI_THEME_DIM, 1);
	HUD_Text([p_x + 6 * sc, y + ssz + 2 * sc], "maps bhop, maps t3, maps all, maps <name>", ssz, SUI_THEME_MUTED, 1);
	Font_Reset();
};
