/*
  cl_gallery.qc -- P1900: `hud_gallery [open|close]`, every in-game button, chip, tab and keycap drawn by its own
  code, one row each, in its idle / lit / special / disabled states. A look-only debug panel (it takes no
  cursor): the before/after record of the controls moved onto the kit (sh_uikit.qc; tools/uikit.md).
  The menu's half is m_gallery.qc (`ui_gallery`).
*/
float gal_open;
float gal_y, gal_x, gal_sc, gal_t, gal_ts;
float gal_s_slide, gal_s_slide3;

void() Gal_Register =
{
	registercommand("hud_gallery");
	registercvar("_gallery_num", "3", 0);
};

float() Gal_Console =
{
	if (argv(0) != "hud_gallery")
		return FALSE;
	gal_open = (argv(1) == "open") ? TRUE : ((argv(1) == "close") ? FALSE : !gal_open);
	print(sprintf("hud_gallery: %s\n", gal_open ? "open" : "closed"));
	return TRUE;
};

// A row: the helper's name and where it lives, then its instances left to right.
void(string name, string where) Gal_Row =
{
	gal_y = gal_y + ceil(gal_t * 2.9);
	UK_Text([gal_t, gal_y + 2], gal_t, name, SUI_THEME_TEXT, 1);
	UK_Text([gal_t, gal_y + gal_t + 4], gal_ts, where, SUI_THEME_MUTED, 1);
	gal_x = gal_t * 17;
};

// The next instance's place, `w` wide, with its state captioned under it.
vector(float w, string state) Gal_At =
{
	local vector p;
	p = [gal_x, gal_y];
	UK_Text([gal_x, gal_y + ceil(gal_t * 2) + 1], gal_ts * 0.85, state, SUI_THEME_MUTED, 0.8);
	gal_x = gal_x + w + gal_t * 1.2;
	return p;
};

void(vector scr) Gal_Draw =
{
	local float sc, t, h, w, x;
	local vector p;

	if (!gal_open)
		return;
	if (UI_CursorHeld() || rec_sb_open)
		return;                         // look-only: never over a panel that owns the cursor or the clicks
	sui_begin(scr_x, scr_y);
	sc = max(1, ui_cv_scale);
	gal_sc = sc;
	UK_Scale(8 * sc);
	t = uk_t;
	gal_t = t;
	gal_ts = uk_ts;
	h = ceil(t * 1.9);
	sui_fill('0 0 0', scr, '0 0 0', 0.75, 0);
	sui_style_panel([4, 4], scr - '8 8 0', uk_rad, 1);
	UK_Text([t, t * 0.7], uk_tt, "In-game buttons, chips and tabs, as each one's own code draws them", SUI_THEME_TEXT, 1);
	UK_Text([t, t * 0.7 + uk_tt + 2], gal_ts, sprintf("hud_scale %g. The first two rows are the kit (sh_uikit.qc); "
	        "hover states are not shown.", sc), SUI_THEME_MUTED, 1);
	gal_y = t * 0.7 + uk_tt;

	Gal_Row("Kit: choices", "actions, tabs, filters (sh_uikit.qc)");
	UK_Chip("gal_k1", Gal_At(t * 6, "chip"), [t * 6, h], "Surf", t, FALSE);
	UK_Chip("gal_k2", Gal_At(t * 6, "chip on"), [t * 6, h], "Surf", t, TRUE);
	UK_ChipEx("gal_k3", Gal_At(t * 6, "disabled"), [t * 6, h], "Bhop", t, FALSE, UK_PLAIN, FALSE, -1);
	UK_ChipEx("gal_k4", Gal_At(t * 6, "danger"), [t * 6, h], "Blocked", t, FALSE, UK_DANGER, TRUE, -1);
	p = Gal_At(t * 12, "segments");
	UK_SegWell(p, [t * 12, h]);
	UK_Seg("gal_k5", p, [t * 6, h], "Online", t, TRUE);
	UK_Seg("gal_k6", p + [t * 6, 0], [t * 6, h], "Local", t, FALSE);
	gal_s_slide = 0;
	UK_Switch("gal_k7", Gal_At(t * 14, "switch"), [t * 14, h], "World of Surf", "Everything", FALSE, uk_ts, &gal_s_slide);
	UK_Tag(gal_x + UK_TagW("G1", uk_ts), gal_y + h * 0.5, uk_ts, "G1", FS_GroupColour(0));
	Gal_At(UK_TagW("G1", uk_ts), "tag");

	Gal_Row("Kit: action box", "UK_ButtonEx, every style");
	UK_ButtonEx("gal_x1", Gal_At(t * 6, "plain"), [t * 6, h], "Close", t, UK_PLAIN, TRUE, FALSE);
	UK_ButtonEx("gal_x2", Gal_At(t * 6, "go"), [t * 6, h], "Ready", t, UK_GO, TRUE, FALSE);
	UK_ButtonEx("gal_x3", Gal_At(t * 6, "danger"), [t * 6, h], "Forfeit", t, UK_DANGER, TRUE, FALSE);
	UK_ButtonEx("gal_x4", Gal_At(t * 6, "accent"), [t * 6, h], "Publish", t, UK_ACCENT, TRUE, FALSE);
	UK_ButtonEx("gal_x5", Gal_At(t * 6, "quiet"), [t * 6, h], "Clear", t, UK_QUIET, TRUE, FALSE);
	UK_ButtonEx("gal_x6", Gal_At(t * 6, "selected"), [t * 6, h], "Bug", t, UK_PLAIN, TRUE, TRUE);
	UK_ButtonEx("gal_x7", Gal_At(t * 6, "disabled"), [t * 6, h], "Start", t, UK_PLAIN, FALSE, FALSE);
	UK_Hint(gal_x + t * 7, gal_y + 4, uk_ts, "esc", "close");
	Gal_At(t * 7, "keycap hint");

	Gal_Row("Gfx_Chip", "cl_gfx.qc  hud_gfx (gfx_menu)");
	Gfx_Chip("gal_g1", Gal_At(t * 7, "tab"), [t * 7, h], t * 0.6, "Lighting", t, FALSE, TRUE);
	Gfx_Chip("gal_g2", Gal_At(t * 7, "tab on"), [t * 7, h], t * 0.6, "Lighting", t, TRUE, TRUE);
	Gfx_Chip("gal_g3", Gal_At(h * 1.25, "step"), [h * 1.25, h], h * 0.5, "<", t, FALSE, TRUE);
	Gfx_Chip("gal_g4", Gal_At(h * 1.25, "disabled"), [h * 1.25, h], h * 0.5, ">", t, FALSE, FALSE);
	Gfx_Chip("gal_g5", Gal_At(h, "close"), [h, h], h * 0.5, "X", t, FALSE, TRUE);
	Gfx_Chip("gal_g6", Gal_At(t * 7, "action"), [t * 7, h], h * 0.5, "Close", t, FALSE, TRUE);

	Gal_Row("Profile_Chip, Scores_Chip", "cl_profile.qc, cl_scores.qc (kit)");
	Profile_Chip("gal_p1", Gal_At(t * 6, "chip"), [t * 6, uk_chiph], "Fetch", uk_ts, FALSE);
	Profile_Chip("gal_p2", Gal_At(t * 6, "chip on"), [t * 6, uk_chiph], "Fetch", uk_ts, TRUE);
	Scores_Type(8 * sc);
	Scores_Chip("gal_p3", Gal_At(t * 6, "board chip"), [t * 6, uk_chiph], "refresh", FALSE);
	Scores_ModeChip("gal_p4", Gal_At(t * 7, "mode"), [t * 7, uk_chiph], "Sideways", FS_ModeColour(1), FALSE);
	Scores_ModeChip("gal_p5", Gal_At(t * 7, "mode on"), [t * 7, uk_chiph], "Sideways", FS_ModeColour(1), TRUE);
	Pl_BlockChip("gal_p6", Gal_At(t * 6, "block"), [t * 6, uk_chiph], "Block", uk_ts, FALSE);
	Pl_BlockChip("gal_p7", Gal_At(t * 6, "blocked"), [t * 6, uk_chiph], "Blocked", uk_ts, TRUE);

	Gal_Row("Profile_Seg, _Switch, _Switch3", "cl_profile.qc (kit)");
	p = Gal_At(t * 12, "segments");
	UK_SegWell(p, [t * 12, h]);
	Profile_Seg("gal_s1", p, [t * 6, h], "Stats", t, TRUE);
	Profile_Seg("gal_s2", p + [t * 6, 0], [t * 6, h], "Friends", t, FALSE);
	gal_s_slide = 0;
	Profile_Switch("gal_s3", Gal_At(t * 14, "switch"), [t * 14, h], "World of Surf", "Everything", FALSE, uk_ts, &gal_s_slide);
	gal_s_slide3 = 2;
	Profile_Switch3("gal_s4", Gal_At(t * 12, "3-way"), [t * 12, h], "Surf", "Bhop", "All", 2, uk_ts, &gal_s_slide3);

	Gal_Row("HE_Chip, HE_NumRow, UK_Slider", "cl_hudedit.qc (kit)  hud_edit");
	HE_Chip("gal_h1", Gal_At(t * 6, "chip"), [t * 6, h], "Timer", FALSE, sc, "");
	HE_Chip("gal_h2", Gal_At(t * 6, "chip on"), [t * 6, h], "Timer", TRUE, sc, "");
	HE_Chip("gal_h3", Gal_At(h, "box"), [h, h], "", FALSE, sc, "");
	HE_Chip("gal_h4", Gal_At(h, "box on"), [h, h], "", TRUE, sc, "");
	HE_NumRow("_gallery_num", "0 1 2 3 4 5", "px", "", Gal_At(t * 6, "number"), [t * 6, h], sc);
	UK_Slider("gal_h5", Gal_At(t * 8, "slider"), [t * 8, h], 0.4);

	Gal_Row("KeyMenu_Row", "cl_saveloc.qc  save-lock menu");
	KeyMenu_Row(Gal_At(t * 10, "normal"), t * 10, h, "1", "Save here", KM_NORMAL, t, sc);
	KeyMenu_Row(Gal_At(t * 10, "hot"), t * 10, h, "2", "Load", KM_HOT, t, sc);
	KeyMenu_Row(Gal_At(t * 10, "danger"), t * 10, h, "3", "Delete all", KM_DANGER, t, sc);
	KeyMenu_Row(Gal_At(t * 10, "inert"), t * 10, h, "4", "Next", KM_INERT, t, sc);

	Gal_Row("KC_Button, KC_Seg, KC_KbChip", "cl_keycfg.qc  config_menu (+ cl_report)");
	KC_Button("gal_c1", Gal_At(t * 6, "button"), [t * 6, h], "Reset", SUI_THEME_CHIP, SUI_THEME_TEXT, sc);
	KC_Button("gal_c2", Gal_At(t * 6, "accent"), [t * 6, h], "Bind", SUI_THEME_SELECTED, SUI_THEME_ACCENT, sc);
	p = Gal_At(t * 12, "tabs");
	UK_SegWell(p, [t * 12, h]);
	KC_Seg("gal_c3", p, [t * 6, h], "Game", TRUE, sc);
	KC_Seg("gal_c4", p + [t * 6, 0], [t * 6, h], "Menus", FALSE, sc);
	KC_KbChip("gal_c5", Gal_At(t * 5, "key"), [t * 5, h], "Mouse4", 0, FALSE, sc);
	KC_KbChip("gal_c6", Gal_At(t * 5, "key on"), [t * 5, h], "Mouse4", 0, TRUE, sc);

	Gal_Row("Tour_Btn, Tour_Pill", "cl_tournament.qc  tournament HUD");
	Tour_Btn("tour_close", Gal_At(t * 6, "plain"), [t * 6, h], "Close", 0, TRUE);
	Tour_Btn("tour_create", Gal_At(t * 6, "go"), [t * 6, h], "Ready", 1, TRUE);
	Tour_Btn("tour_refresh", Gal_At(t * 6, "danger"), [t * 6, h], "Forfeit", 2, TRUE);
	Tour_Btn("gal_t4", Gal_At(t * 6, "disabled"), [t * 6, h], "Start", 0, FALSE);
	x = gal_x;
	w = Tour_Pill([x, gal_y + (h - 20) * 0.5], "LIVE", SUI_THEME_GOOD);
	Gal_At(w, "pill");

	Gal_Row("ZoneEdit_Button, ZonePub_Button", "cl_zoneedit.qc, cl_zonepublish.qc  zone_edit");
	ZoneEdit_Button(Gal_At(t * 6, "button"), [t * 6, h], "gal_z1", "Start", t, ZEC_TEXT);
	ZoneEdit_Button(Gal_At(t * 6, "selected"), [t * 6, h], "gal_z2", "Start", t, ZEC_SEL);
	ZonePub_Button(Gal_At(t * 6, "button"), [t * 6, h], "gal_z3", "Cancel", t, FALSE, TRUE);
	ZonePub_Button(Gal_At(t * 6, "primary"), [t * 6, h], "gal_z4", "Publish", t, TRUE, TRUE);
	ZonePub_Button(Gal_At(t * 6, "disabled"), [t * 6, h], "gal_z5", "Publish", t, TRUE, FALSE);

	Gal_Row("TASOptUI_Cell, LineGraph_Chip", "cl_tasoptui.qc, cl_linegraph.qc");
	TASOptUI_Cell("gal_o1", Gal_At(t * 6, "cell"), [t * 6, h], "Solve", t, FALSE, FALSE);
	TASOptUI_Cell("gal_o2", Gal_At(t * 6, "cell on"), [t * 6, h], "Solve", t, TRUE, FALSE);
	LineGraph_Chip(0, Gal_At(LineGraph_ChipW(0, uk_chiph), "series"), uk_chiph);

	Gal_Row("Scores_Hint, Results_Hint, Account_Cap", "cl_scores.qc, cl_results.qc, cl_account.qc");
	x = gal_x;
	Scores_Hint(x + t * 7, gal_y + 4, "esc", "close");
	Gal_At(t * 7, "board");
	Results_Hint(gal_x, gal_y + 4, "F6", "results", uk_ts, 1);
	Gal_At(t * 7, "results");
	Account_Cap(gal_x, gal_y + 4 + uk_ts * 0.3, uk_ts, "F5", "link");
	Gal_At(t * 7, "account");

	UK_Text([t, scr_y - t * 1.6], gal_ts, "hud_gallery close", SUI_THEME_MUTED, 1);
	_action_elements_index = 0;         // the real ids drawn here (tour_*, lg_slot0) take nothing
	sui_end();
	Font_Reset();
};
