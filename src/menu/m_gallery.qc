/*
  m_gallery.qc -- P1900: `ui_gallery [open|close]`, every main-menu button, chip, tab and switch drawn by its own
  code on the menu's glass page, one row each, in its idle / lit / special / disabled states. Look-only
  record of the controls moved onto the kit (sh_uikit.qc; tools/uikit.md). The HUD's half: cl_gallery.qc.
*/
float mgal_y, mgal_x;
float mgal_slide;

void(string name, string where) MGal_Row =
{
	mgal_y = mgal_y + 50;
	UK_Text([16, mgal_y + 2], 16, name, SUI_THEME_TEXT, 1);
	UK_Text([16, mgal_y + 20], 12, where, SUI_THEME_MUTED, 1);
	mgal_x = 300;
};

vector(float w, string state) MGal_At =
{
	local vector p;
	p = [mgal_x, mgal_y];
	UK_Text([mgal_x, mgal_y + 33], 11, state, SUI_THEME_MUTED, 0.8);
	mgal_x = mgal_x + w + 18;
	return p;
};

void(vector screensize) MGal_Draw =
{
	local vector p, sz;
	local float w;

	sz = [min(screensize_x - 32, 1400), min(screensize_y - 32, 1000)];
	p = [floor((screensize_x - sz_x) * 0.5), floor((screensize_y - sz_y) * 0.5)];
	_action_elements_index = 0;             // the screen under it takes no clicks
	sui_fill('0 0 0', screensize, '0.03 0.03 0.05', 0.92, 0);   // legible; the page itself stays menu glass
	sui_style_panel(p, sz, 12, 1);
	sui_push_frame(p, sz);
	UK_Scale(16);
	UK_Text('16 12 0', 24, "Main-menu buttons, chips and tabs, as each one's own code draws them", SUI_THEME_TEXT, 1);
	UK_Text('16 40 0', 12, "On the menu's glass page, as every menu screen draws. The first two rows are the kit "
	        "(sh_uikit.qc); hover states are not shown.  ui_gallery close", SUI_THEME_MUTED, 1);
	mgal_y = 14;

	MGal_Row("Kit: choices", "actions, tabs, filters (sh_uikit.qc)");
	UK_Chip("mg_k1", MGal_At(96, "chip"), [96, 30], "Surf", 16, FALSE);
	UK_Chip("mg_k2", MGal_At(96, "chip on"), [96, 30], "Surf", 16, TRUE);
	UK_ChipEx("mg_k3", MGal_At(96, "disabled"), [96, 30], "Bhop", 16, FALSE, UK_PLAIN, FALSE, -1);
	p = MGal_At(192, "segments");
	UK_SegWell(p, [192, 30]);
	UK_Seg("mg_k5", p, [96, 30], "WOS", 16, TRUE);
	UK_Seg("mg_k6", p + '96 0 0', [96, 30], "Momentum", 16, FALSE);
	mgal_slide = 0;
	UK_Switch("mg_k7", MGal_At(200, "switch"), [200, 30], "World of Surf", "Everything", FALSE, 12, &mgal_slide);

	MGal_Row("Kit: switches", "UK_Segs, UK_Stops, UK_Toggle (P1908)");
	UK_Segs("mg_w1", MGal_At(UK_SegsW("any|1|2|3", 4, 16, 22), "segments"), 30, "any|1|2|3", 4, 0, 16, 22);
	UK_Stops("mg_w2", MGal_At(300, "stops"), [300, 32], "All|Momentum|CS:S", 3, 0, 16);
	UK_Toggle("mg_w3", MGal_At(UK_ToggleW("show all", 16, 30), "toggle"), 30, "show all", 16, FALSE, TRUE);
	UK_Toggle("mg_w4", MGal_At(UK_ToggleW("show all", 16, 30), "toggle on"), 30, "show all", 16, TRUE, TRUE);
	UK_Toggle("mg_w5", MGal_At(UK_ToggleW("ahop", 16, 30), "disabled"), 30, "ahop", 16, FALSE, FALSE);

	MGal_Row("Kit: action box", "UK_ButtonEx, every style");
	UK_ButtonEx("mg_x1", MGal_At(96, "plain"), [96, 30], "Close", 16, UK_PLAIN, TRUE, FALSE);
	UK_ButtonEx("mg_x2", MGal_At(96, "go"), [96, 30], "Create", 16, UK_GO, TRUE, FALSE);
	UK_ButtonEx("mg_x3", MGal_At(96, "danger"), [96, 30], "Leave", 16, UK_DANGER, TRUE, FALSE);
	UK_ButtonEx("mg_x4", MGal_At(96, "accent"), [96, 30], "Invite", 16, UK_ACCENT, TRUE, FALSE);
	UK_ButtonEx("mg_x5", MGal_At(96, "quiet"), [96, 30], "Clear", 16, UK_QUIET, TRUE, FALSE);
	UK_ButtonEx("mg_x6", MGal_At(96, "selected"), [96, 30], "Surf", 16, UK_PLAIN, TRUE, TRUE);
	UK_ButtonEx("mg_x7", MGal_At(96, "disabled"), [96, 30], "Start", 16, UK_PLAIN, FALSE, FALSE);

	MGal_Row("ui_button", "m_main.qc  63 uses, 11 files");
	ui_button("mg_b1", MGal_At(110, "button"), [110, 30], "refresh");
	ui_button("mg_b2", MGal_At(110, "primary"), [110, 30], "start", TRUE);

	MGal_Row("ui_chip, ui_map_flag", "m_main.qc  Maps screen filters");
	w = ui_chip(MGal_At(ui_chip_w("Surf"), "chip"), "mg_c1", "Surf", FALSE);
	w = ui_chip(MGal_At(ui_chip_w("Surf"), "chip on"), "mg_c2", "Surf", TRUE);
	ui_map_flag("mg_c3", MGal_At(140, "filter"), UI_MAP_FILTER_H, "Show all", FALSE, TRUE);
	ui_map_flag("mg_c4", MGal_At(140, "filter on"), UI_MAP_FILTER_H, "Show all", TRUE, TRUE);

	MGal_Row("MT_Button", "m_tournament.qc  51 uses (+ Settings)");
	MT_Button("mg_t1", MGal_At(100, "plain"), [100, 30], "Lobbies", 0, TRUE, FALSE);
	MT_Button("mg_t2", MGal_At(100, "go"), [100, 30], "Create", 1, TRUE, FALSE);
	MT_Button("mg_t3", MGal_At(100, "danger"), [100, 30], "Leave", 2, TRUE, FALSE);
	MT_Button("mg_t4", MGal_At(100, "accent"), [100, 30], "Invite", 3, TRUE, FALSE);
	MT_Button("mg_t5", MGal_At(100, "selected"), [100, 30], "Surf", 0, TRUE, TRUE);
	MT_Button("mg_t6", MGal_At(100, "disabled"), [100, 30], "Start", 0, FALSE, FALSE);
	w = MT_Pill(MGal_At(60, "pill"), "LIVE", SUI_THEME_GOOD);

	MGal_Row("MSet_Seg, MSet_Keycap", "m_settings.qc  Settings");
	p = MGal_At(260, "segments");
	mset_cx = p_x; mset_cw = 400;
	MSet_Seg("mg_s1", p_y + 4, "Low|Medium|High", 1);
	MSet_Keycap(MGal_At(40, "keycap"), "F2");

	MGal_Row("Maps-screen controls", "ui_board_button, Mrow_Switch, ui_selector");
	ui_board_button(MGal_At(120, "leaderboard"), [120, 30], "surf_mesa");
	ui_board_button(MGal_At(120, "no map"), [120, 30], "");
	p = MGal_At(110, "cards/list");
	Mrow_Switch(p + '110 0 0', 90);
	w = ui_selector_w(ui_filter_labels(1, FS_NMODES), FS_NMODES, 16);
	ui_selector("mg_mode", MGal_At(w, "mode"), [w, UI_MAP_FILTER_H], ui_filter_labels(1, FS_NMODES), FS_NMODES, 0, 16);

	MGal_Row("ui_option", "m_main.qc  main menu entries");
	ui_option("mg_o1", MGal_At(160, "entry"), 160, 34, "Play", COL_TEXT);

	MGal_Row("Profile_Chip, Profile_Switch3", "cl_profile.qc in the menu (kit)");
	Profile_Chip("mg_p1", MGal_At(96, "chip"), [96, 24], "Inventory", 12, FALSE);
	Profile_Chip("mg_p2", MGal_At(96, "chip on"), [96, 24], "Inventory", 12, TRUE);
	mgal_slide = 2;
	Profile_Switch3("mg_p3", MGal_At(180, "3-way"), [180, 26], "Surf", "Bhop", "All", 2, 12, &mgal_slide);

	sui_pop_frame();
	_action_elements_index = 0;             // look-only: the real helpers drawn here (cs_board, cs_view*, the mode switch) take nothing
};
