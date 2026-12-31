// P2282/P2400: one floating row, shared between the map warning and TAB.
// hud_assets: 0 off, 1 missing, 2 also loaded, 3 with sources. `assets` lists
// the full requests. Read the published results, never ask for a mount here.

#define AN_MAX      48
#define AN_OK       0
#define AN_NOGAME   1   // the engine looked but couldn't find the game
#define AN_UNLOADED 2   // not loaded, and no mount says why (Quake and Portal publish no failure)
#define AN_FAILED   3   // a file or rig did not load
#define AN_PENDING  4   // not asked for yet this session: loads when you take it out
#define AN_OFF      5   // other players' choice that your settings hide

#define AN_CSS      "Counter-Strike: Source"
#define AN_CSGO     "CS:GO Legacy"
#define AN_QUAKE    "Quake (remaster)"

string an_what[AN_MAX], an_game[AN_MAX], an_file[AN_MAX], an_note[AN_MAX];
float an_state[AN_MAX], an_n, an_more;
string an_row;
float an_next, an_lvl, an_width, an_size, an_missing;

void() AN_Register =
{
	registercvar("hud_assets", "1", CVAR_ARCHIVE);
	registercommand("assets");
};

// ok is the note shown when it loaded, bad when it did not.
void(string what, string game, string file, float state, string ok, string bad) AN_Add =
{
	if (an_n >= AN_MAX)
		return;
	an_what[an_n] = strzone(what);
	an_game[an_n] = strzone(game);
	an_file[an_n] = strzone(file);
	an_note[an_n] = strzone((state == AN_OK) ? ok : bad);
	an_state[an_n] = state;
	an_n = an_n + 1;
};

void() AN_Clear =
{
	local float i;

	for (i = 0; i < an_n; i = i + 1)
	{
		strunzone(an_what[i]);
		strunzone(an_game[i]);
		strunzone(an_file[i]);
		strunzone(an_note[i]);
	}
	an_n = an_more = 0;
};

// A file that did not open, by its game's session mount cvar: -1 not found, 1 mounted, 0 not asked yet.
float(float mount) AN_Why =
{
	if (mount < 0) return AN_NOGAME;
	if (mount > 0) return AN_FAILED;
	return AN_PENDING;
};

// A Steam folder or "steam:<folder>/<dir>" spec as players know the game (m_main.qc ui_dep_title's names).
string(string spec) AN_Title =
{
	local float p;

	if (!strncmp(spec, "steam:", 6))
		spec = substring(spec, 6, -1);
	if (!strncmp(spec, "goldsrc/", 8))
		return strcat("GoldSrc pack ", substring(spec, 8, -1));
	p = strstrofs(spec, "/");
	if (p > 0)
		spec = substring(spec, 0, p);
	if (!strcmp(spec, "Counter-Strike Source")) return AN_CSS;
	// The same install the knives use (fs_knife_mount): CS2's game/csgo is not searched.
	if (!strcmp(spec, "Counter-Strike Global Offensive") || !strcmp(spec, "csgo legacy")) return AN_CSGO;
	if (!strcmp(spec, "Half-Life 2 Episode One")) return "Half-Life 2: Episode One";
	if (!strcmp(spec, "Half-Life 2 Episode Two")) return "Half-Life 2: Episode Two";
	if (!strcmp(spec, "Half-Life Source")) return "Half-Life: Source";
	if (!strcmp(spec, "Day of Defeat Source")) return "Day of Defeat: Source";
	if (!strcmp(spec, "GarrysMod")) return "Garry's Mod";
	return spec;
};

// whichpack's full name for a file, without a local path that would show in a screenshot.
string(string p) AN_Pack =
{
	local float i, j, k;

	if (!strcmp(p, ""))
		return "an engine alias or unnamed mount";
	p = strreplace("\\", "/", p);
	if (!strcmp(substring(p, 0, 1), "/") || !strcmp(substring(p, 1, 1), ":"))
	{
		i = j = -1;
		for (k = strstrofs(p, "/"); k >= 0; k = strstrofs(p, "/", k + 1))
		{
			i = j;
			j = k;
		}
		p = strcat(".../", substring(p, i + 1, -1));
	}
	if (!strncmp(p, "steam:", 6))
		p = substring(p, 6, -1);
	return p;
};

// CS:S mounts at boot whenever it is installed (fs_cssauto, P1925), so no Scout (CS:S's alone; CS:GO has the
// SSG 08) before any session mount means the game is not here. The models/ftesurf/css/ aliases need that mount.
float() AN_CssWhy =
{
	local float mount;

	mount = cvar("fs_css_weapon_assets");
	if (mount == 0 && cvar_type("fs_cssauto") && cvar("fs_cssauto") && !QP_Exists("models/weapons/v_snip_scout.mdl"))
		return AN_NOGAME;
	return AN_Why(mount);
};

// fs_knife_mount also sets -1 when the mount worked and its paint probe failed (fs.c FS_KnifeMount_f): with
// CS:GO's own ct_arms.mdl visible the install is here, and the file did not load.
float() AN_LegacyWhy =
{
	local float mount;

	mount = cvar("fs_legacy_viewmodels");
	if (mount < 0 && QP_Exists("models/weapons/ct_arms.mdl"))
		return AN_FAILED;
	return AN_Why(mount);
};

// The CS:S gun the game falls back to, by its plain name.
string(float w) AN_CssPlain =
{
	if (w == FS_WEAPON_USP) return "models/weapons/v_pist_usp.mdl";
	if (w == FS_WEAPON_SCOUT) return "models/weapons/v_snip_scout.mdl";
	return "models/weapons/v_pist_glock18.mdl";
};

void(float row, string whose) AN_Knife =
{
	local string model;

	model = KCAT_Get(row, KCAT_MODEL);
	if (!strcmp(model, ""))
		return;
	if (row == 0)
		AN_Add(strcat(whose, "knife (CS:S)"), AN_CSS, model,
		       QP_Exists(model) ? AN_OK : AN_CssWhy(), "", "not drawn");
	else
		AN_Add(strcat(whose, "knife ", KCAT_Get(row, KCAT_NAME)), AN_CSGO, model,
		       QP_Exists(model) ? AN_OK : AN_LegacyWhy(), "", "not drawn");
};

// Arms and sleeve rows are all CS:GO Legacy (cl_knife_catalog_data.qc rows 32+).
void(float row, string kind) AN_Part =
{
	local string model;

	model = KCAT_Get(row, KCAT_MODEL);
	if (!strcmp(model, ""))
		return;
	AN_Add(strcat(kind, KCAT_Get(row, KCAT_NAME)), AN_CSGO, model,
	       QP_Exists(model) ? AN_OK : AN_LegacyWhy(), "", "not drawn");
};

void(float w, string css, string csgo) AN_Gun =
{
	local string model;
	local float mount, st;

	if ((int)cvar("cl_wshop_guns") & (int)w)
	{
		// WP_LegacyGun's rule without its spectating test: this is your own pick.
		model = WP_LegacyModel(w);
		mount = cvar("fs_legacy_viewmodels");
		if ((int)wp_legacy_failed & (int)w)
			st = AN_FAILED;
		else if (mount == 1)
			st = QP_Exists(model) ? AN_OK : AN_FAILED;
		else
			st = AN_LegacyWhy();
		// CS:GO answers the plain Glock name too (WP_Model): CS:S's own Scout says the fallback is CS:S's.
		AN_Add(csgo, AN_CSGO, model, st, "",
		       (QP_Exists(AN_CssPlain(w)) && QP_Exists("models/weapons/v_snip_scout.mdl")) ? "CS:S gun shown" : "not drawn");
		return;
	}
	model = WP_Model(w);
	AN_Add(css, AN_CSS, model, QP_Exists(model) ? AN_OK : AN_CssWhy(), "", "not drawn");
};

// A folder match in assetgames.txt isn't a dependency. Only name games the
// filesystem actually tried. Keep unused texdata out of both HUDs (P233).
void() AN_Map =
{
	local float state, n, i, k, visible;
	local string s, path;

	state = cvar("fs_automount_state");
	if (state >= 1 && state <= 3)
	if (cvar("cl_automount") || !strncmp(serverkey("ip"), "QLoopBack", 9))
	{
		s = cvar_string("fs_automount_spec");
		if (state == 3)
			AN_Add("this map's pack", AN_Title(s), "", AN_NOGAME, "", "");
		else
		{
			n = tokenizebyseparator(s, ", ");
			for (i = 0; i < n; i++)
				AN_Add("this map's pack", AN_Title(argv(i)), "", AN_OK, state == 2 ? "from the asset cache" : "", "");
		}
	}
	// P1625: at most ten drawn materials, "folder hint: path". Don't fall
	// back to hl2_unresolved_first; it can be an unused texdata name.
	visible = cvar("hl2_unresolved_visible");
	s = cvar_string("hl2_unresolved_list");
	n = (visible > 0 && s != "") ? min(visible, tokenizebyseparator(s, ";")) : 0;
	for (i = 0; i < n; i++)
	{
		path = argv(i);
		k = strstrofs(path, ": ");
		if (k >= 0) path = substring(path, k + 2, -1);
		AN_Add("texture", "", path, AN_FAILED, "", "");
	}
	an_more = visible - n;
	s = cvar_string("mod_unresolved");
	if (s != "")
	{
		n = tokenizebyseparator(s, " ");
		for (i = 0; i < n && i < 10; i++)
			AN_Add("model", "", argv(i), AN_FAILED, "", "");
		an_more += n - i;
	}
};

void() AN_Body =
{
	local float n, st;
	local entity b;

	st = AN_OFF;
	if (qp_house)
		AN_Add("your player body (Beta House)", "World of Surf", "models/player.iqm", AN_OK, "equipped", "");
	else if (qp_ragman || cvar("cl_ragdoll_player") != 1)
	{
		st = qp_ragman ? AN_OK : (qp_checked ? AN_FAILED : AN_PENDING);
		AN_Add("your player body (Ragdoll Man)", "World of Surf", QP_RAGMAN, st,
		       qp_checked == 1 ? "Quake unavailable" : "built in", "stock body shown");
	}
	else
	{
		if (qp_mi) st = AN_OK;
		else if (!qp_checked) st = AN_PENDING;
		else if (qp_mount_retry > 0) st = AN_UNLOADED;   // QP_Refresh's quiet recheck: the files are not mounted
		else st = AN_FAILED;                             // mounted, the rig did not load
		AN_Add("your player body (Quake)", AN_QUAKE, "progs/wos_quake/player.md5mesh", st,
		       "", "stock body shown; console: quake on");
	}
	if (qp_mi)
		return;
	// No skeletal rig resolved; the viewer sees stock players.
	n = 0;
	for (b = pb_list; b; b = b.pb_nextbody)
		if (b.pb_lf & PBL_QUAKE)
			n = n + 1;
	if (n < 1)
		return;
	AN_Add((n == 1) ? "1 other player's Quake body" : sprintf("%g other players' Quake bodies", n), AN_QUAKE, "", st, "",
	       (st == AN_OFF) ? "stock body shown; quake on shows them" : "stock body shown");
};

void() AN_Weapons =
{
	local float row, w;
	local string s;

	if (cvar("cl_viewweapon") > 0)      // 0 asks for no weapon model at all (WP_Frame)
	{
		row = KCAT_LocalKnife();
		AN_Knife(row, "");
		AN_Gun(FS_WEAPON_USP, "USP", "USP-S");
		AN_Gun(FS_WEAPON_SCOUT, "Scout", "SSG 08");
		AN_Gun(FS_WEAPON_GLOCK, "Glock-18", "Glock-18 (CS:GO)");
		// Arms and sleeve draw with a CS:GO knife or gun only (WPU_Draw); spectating shows the watched pair.
		if (cvar("cl_knife_arms") && !VM_IsMirroring())
		if (row > 0 || ((int)cvar("cl_wshop_guns") & (int)(FS_WEAPON_USP | FS_WEAPON_SCOUT | FS_WEAPON_GLOCK)))
		{
			AN_Part(KCAT_LocalHands(), "arms ");
			row = KCAT_ActiveLayer();
			if (row >= (float)KCAT_LAYERS)
				AN_Part(row, "");
		}
	}
	// First-person spectating draws the watched player's knife from your mounts (cl_viewmodel.qc).
	if (VM_IsMirroring() && VM_Cvar("cl_viewweapon") > 0)
	{
		row = KCAT_Knife();
		if (row != KCAT_LocalKnife() || cvar("cl_viewweapon") <= 0)
			AN_Knife(row, "watched player's ");
	}
	w = getstatf(STAT_ACTIVEWEAPON);
	if (w == FS_WEAPON_ROCKET && LT_StatsAreMine())
	{
		s = RL_MissingNote();      // P2635: "" when its look is drawn
		AN_Add("rocket launcher", RL_IsTF(cvar("cl_rocket_style")) ? "Team Fortress 2" : ((cvar("cl_rocket_style") == 1) ? AN_QUAKE : "Quake"), "",
		       !strcmp(s, "") ? AN_OK : (RL_Engine() ? AN_NOGAME : AN_FAILED), "", substring(s, 17, -1));
	}
	if (PG_IsWeapon(w) && LT_StatsAreMine())
	{
		s = WP_PortalRoot(w);
		if (strcmp(s, ""))
			AN_Add("portal gun", (w == FS_WEAPON_PORTALGUN2) ? "Portal 2" : "Portal", strcat(s, ".mdl"), AN_OK, "", "");
		else
			AN_Add("portal gun", (w == FS_WEAPON_PORTALGUN2) ? "Portal 2" : "Portal", "",
			       ((int)cvar("fs_portal_mounts") & ((w == FS_WEAPON_PORTALGUN2) ? 2i : 1i)) ? AN_FAILED : AN_UNLOADED,
			       "", "stand-in gun shown");
	}
};

void(float tab) AN_Refresh =
{
	AN_Clear();
	AN_Map();
	if (tab)
	{
		AN_Weapons();
		AN_Body();
	}
};

// Game titles for failed mounts. A file failure is NOT a missing game.
string(float i, float lvl) AN_Label =
{
	local string s;

	s = an_game[i];
	if (an_state[i] == AN_OK && lvl >= 3 && an_file[i] != "")
		return strcat(s, " (", AN_Pack(whichpack(an_file[i], 2)), ")");
	if (an_state[i] == AN_FAILED || s == "")
	{
		s = strreplace("\\", "/", an_file[i]);
		s = substring(s, FS_LastOf(s, 47) + 1, -1);
		if (strlen(s) > 4 && !strcasecmp(substring(s, strlen(s) - 4, 4), ".vmt"))
			s = substring(s, 0, strlen(s) - 4);
		if (s == "") s = an_what[i];
	}
	return s;
};

// Reserve room for the remaining requests before accepting each whole
// item. Shorten only an oversized first name, never wrap over the board.
string(float lvl, float w, float sz) AN_List =
{
	local float i, pass, n;
	local string row, item, trial, tail, hint, seen;
	local vector scale;

	scale = [sz, sz];
	an_missing = an_more;
	for (i = 0; i < an_n; i++)
		if (an_state[i] >= AN_NOGAME && an_state[i] <= AN_FAILED)
			an_missing++;
	if (!an_missing && lvl < 2) return "";
	row = "";
	hint = an_missing ? "  |  console: assets report" : "";
	if (stringwidth(hint, TRUE, scale) > w * 0.4) hint = "";
	for (pass = 0; pass <= (lvl >= 2); pass++)
	{
		seen = "|";
		n = 0;
		for (i = 0; i < an_n; i++)
		{
			if (an_state[i] > AN_FAILED || (an_state[i] == AN_OK) != pass) continue;
			item = strdecolorize(AN_Label(i, lvl));
			item = strreplace("\n", " ", strreplace("\r", " ", item));
			if (an_state[i] != AN_FAILED && strstrofs(seen, strcat("|", item, "|")) >= 0)
			{
				if (!pass) an_missing--;
				continue;
			}
			seen = strcat(seen, item, "|");
			trial = strcat(row, n ? ", " : (pass ? (row != "" ? "  |  Loaded: " : "Loaded: ") : "Missing: "), item);
			tail = (!pass && an_missing > n + 1) ? sprintf(" +%g", an_missing - n - 1) : "";
			if (!pass && stringwidth(strcat(trial, tail, hint), TRUE, scale) > w && stringwidth(strcat(trial, tail), TRUE, scale) <= w)
				hint = "";
			if (stringwidth(strcat(trial, tail, hint), TRUE, scale) > w)
			{
				if (row == "")
					return strcat(UK_Fit(trial, w - stringwidth(strcat(tail, hint), TRUE, scale), sz), tail, hint);
				if (!pass) row = strcat(row, sprintf(" +%g", an_missing - n));
				return strcat(row, hint);
			}
			row = trial;
			n++;
		}
		if (!pass && an_missing > n)
			row = n ? strcat(row, sprintf(" +%g", an_missing - n)) : sprintf("Missing: %g files", an_missing);
	}
	return row != "" ? strcat(row, hint) : "";
};

// lvl 0 is the temporary map-only HUD, 1..3 are TAB. Don't rescan the
// loadout, allocate strings or measure text every rendered frame.
void(vector scr, float lvl, float alpha) AN_DrawRow =
{
	local float w, sz, pad;
	local vector col, pos;

	Font_Set(ui_font_ui);
	sz = Font_Px(lvl ? max(12, sb_szui) : 9 * ui_cv_scale);
	pad = ceil(sz * 0.65);
	w = lvl ? floor(scr_x * 0.32) - pad : scr_x - 4 * pad;
	if (cltime >= an_next || cltime + 1 < an_next || lvl != an_lvl || w != an_width || sz != an_size)
	{
		AN_Refresh(lvl);
		if (an_row) strunzone(an_row);
		an_row = strzone(AN_List(lvl, w, sz));
		an_lvl = lvl;
		an_next = cltime + 1;
		an_width = w;
		an_size = sz;
	}
	if (an_row != "")
	{
		col = an_missing ? '1 0.82 0.55' : '0.63 0.95 0.74';
		pos = [pad, pad];
		if (!lvl) pos = [floor((scr_x - stringwidth(an_row, TRUE, [sz, sz])) * 0.5), floor(scr_y * 0.2)];
		// A glyph shadow for bright skies, no panel or border.
		HUD_Text(pos + '1 1 0', an_row, sz, '0 0 0', alpha * 0.85);
		HUD_Text(pos, an_row, sz, col, alpha);
	}
	Font_Reset();
};

// P2927: Vulkan could not fit the map in the graphics card (engine cvar vk_memory_status). Once a map, 12 s.
string an_mem;
float an_mem_until, an_mem_load;
void(vector scr) AN_MemoryDraw =
{
	local string s;
	local float a, sz;
	local vector pos;

	if (an_mem_load != ui_gfx_loadtime)
	{
		an_mem_load = ui_gfx_loadtime;
		an_mem_until = 0;
		if (an_mem) strunzone(an_mem);
		an_mem = "";
	}
	s = cvar_string("vk_memory_status");
	if (s != "" && s != an_mem)
	{
		if (an_mem) strunzone(an_mem);
		an_mem = strzone(s);
		an_mem_until = cltime + 12;
	}
	if (cltime >= an_mem_until || rec_sb_open || sc_held || !cvar("hud_assets") || Tour_CentreBusy(scr)) return;
	if (an_mem == "slow") s = "Your graphics card's memory is full: this map can run slowly. Lower Anti-aliasing or Render scale in Settings";
	else s = "Your graphics card's memory is full: some textures here are less sharp";
	a = min(1, (an_mem_until - cltime) / 2);
	Font_Set(ui_font_ui);
	sz = Font_Px(max(12, 10 * ui_cv_scale));
	pos = [floor((scr_x - stringwidth(s, TRUE, [sz, sz])) * 0.5), floor(scr_y * 0.2 + sz * 1.6)];
	HUD_Text(pos + '1 1 0', s, sz, '0 0 0', a * 0.85);
	HUD_Text(pos, s, sz, '1 0.82 0.55', a);
	Font_Reset();
};

void(vector scr) Gfx_DrawMissing =
{
	local float age;

	age = cltime - ui_gfx_loadtime;
	if (age >= 20 || !cvar("fs_missingwarn") || rec_sb_open || sc_held || Tour_CentreBusy(scr)) return;
	if (cvar("hl2_unresolved_visible") < 1 && cvar_string("mod_unresolved") == "") return;
	AN_DrawRow(scr, 0, min(1, (20 - age) / 3));
};

// P2627: taking out a knife or gun, or the game picking your body, whose model is missing says so in red, top
// left, for 8 s without TAB. One check per change, repeated while its game's mount is still pending (up to 6 s).
float an_sp_w, an_sp_body, an_sp_at, an_sp_until, an_sp_tries, an_sp_bodynow, an_sp_shownat;
string an_sp_row;

void() AN_SpawnCheck =
{
	local float i, st, first;
	local string s, game;

	AN_Clear();
	if (an_sp_w == FS_WEAPON_KNIFE) AN_Knife(KCAT_LocalKnife(), "");
	if (an_sp_w == FS_WEAPON_USP) AN_Gun(FS_WEAPON_USP, "USP", "USP-S");
	if (an_sp_w == FS_WEAPON_SCOUT) AN_Gun(FS_WEAPON_SCOUT, "Scout", "SSG 08");
	if (an_sp_w == FS_WEAPON_GLOCK) AN_Gun(FS_WEAPON_GLOCK, "Glock-18", "Glock-18 (CS:GO)");
	first = an_n;
	if (an_sp_bodynow) AN_Body();
	s = "";
	if (an_sp_w == FS_WEAPON_ROCKET)
	{
		if (RL_Engine()) if (!cvar("fs_rocket_assets")) if (an_sp_tries < 6) { an_sp_at = cltime + 1; an_sp_tries++; an_next = 0; return; }
		s = RL_MissingNote();
	}
	for (i = 0; i < an_n; i++)
	{
		st = an_state[i];
		if (i >= first && strncmp(an_what[i], "your player body", 16)) continue;     // only your own body
		if (st == AN_PENDING && an_sp_tries < 6) { an_sp_at = cltime + 1; an_sp_tries++; an_next = 0; return; }
		if (st < AN_NOGAME || st > AN_FAILED || s != "") continue;
		game = an_what[i];
		if (!strncmp(game, "your ", 5)) game = substring(game, 5, -1);
		if (st == AN_FAILED) s = sprintf("Your %s did not load (%s)", game, AN_Label(i, 1));
		else s = sprintf("Your %s needs %s, which is %s", game, an_game[i], (st == AN_NOGAME) ? "not installed" : "not loaded");
		game = an_note[i];
		if (strstrofs(game, ";", 0) > 0) game = substring(game, 0, strstrofs(game, ";", 0));
		if (strcmp(game, "") && strcmp(game, "not drawn")) s = strcat(s, ": ", game);
	}
	// Quake chosen and its rig absent: QP_Refresh falls back to Ragdoll Man, which AN_Body lists as loaded.
	if (s == "" && an_sp_bodynow && qp_checked == 1 && qp_ragman && !qp_house)
		s = sprintf("Your Quake player body needs %s from Steam: Ragdoll Man shown", AN_QUAKE);
	an_sp_at = 0;
	an_sp_bodynow = FALSE;
	an_next = 0;                // TAB's list rebuilds from its own refresh
	if (s == "") return;
	if (an_sp_row != "")
	{
		if (!strcmp(an_sp_row, s) && cltime - an_sp_shownat < 60) return;
		strunzone(an_sp_row);
	}
	an_sp_row = strzone(s);
	an_sp_shownat = cltime;
	an_sp_until = cltime + 8;
	print(sprintf("^1%s^7\n", s));
};

void(vector scr) AN_SpawnDraw =
{
	local float w, body, sz, a;
	local vector pos;

	w = 0;
	if (LT_StatsAreMine() && !isdemo() && cvar("cl_viewweapon") > 0) w = getstatf(STAT_ACTIVEWEAPON);
	if (w != FS_WEAPON_KNIFE && w != FS_WEAPON_USP && w != FS_WEAPON_SCOUT && w != FS_WEAPON_GLOCK && w != FS_WEAPON_ROCKET) w = 0;
	if (w != an_sp_w) { an_sp_w = w; an_sp_tries = 0; an_sp_at = w ? cltime + 1.5 : 0; }
	body = cvar("cl_ragdoll_player") * 4 + (qp_checked != 0) * 2 + (qp_house != 0);
	if (body != an_sp_body) { an_sp_body = body; an_sp_bodynow = TRUE; an_sp_tries = 0; an_sp_at = cltime + 1.5; }
	if (an_sp_at && cltime >= an_sp_at) AN_SpawnCheck();
	if (cltime >= an_sp_until || an_sp_row == "" || rec_sb_open || sc_held || !cvar("hud_assets")) return;
	a = min(1, (an_sp_until - cltime) / 1.5);
	Font_Set(ui_font_ui);
	sz = Font_Px(max(12, 11 * ui_cv_scale));
	pos = [ceil(sz * 0.65), ceil(sz * 0.65)];
	HUD_Text(pos + '1 1 0', an_sp_row, sz, '0 0 0', a * 0.85);
	HUD_Text(pos, an_sp_row, sz, '1 0.36 0.3', a);
	Font_Reset();
};

void(vector scr) AN_Draw =
{
	local float lvl;

	if (!rec_sb_open && !sc_held) return;
	lvl = floor(cvar("hud_assets"));
	if (lvl >= 1) AN_DrawRow(scr, lvl, 1);
};

string(float st) AN_Word =
{
	if (st == AN_OK) return "^2loaded^7";
	if (st == AN_NOGAME) return "^1game not found^7";
	if (st == AN_UNLOADED) return "^1not loaded^7";
	if (st == AN_FAILED) return "^1failed^7";
	if (st == AN_PENDING) return "^3not yet^7";
	return "^3hidden^7";
};

// A local, read-only report. No new lobby event, payload or opt-in change.
void() AN_Report =
{
	local float state, n, i;
	local string s, why;

	state = cvar("fs_automount_state");
	why = "not run (disabled or no index)";
	if (state == 0) why = "no indexed dependency";
	if (state == 1) why = "mounted";
	if (state == 2) why = "using cache";
	if (state == 3) why = "pack not found; check fs_steamlibs";
	print(sprintf("Map assets: %s | unresolved materials: %g, flagged for HUD: %g\n", CL_WorldShortName(),
	              cvar("hl2_unresolved"), cvar("hl2_unresolved_visible")));
	print("  Automount: ", why, " ", cvar_string("fs_automount_spec"), "\n");
	s = cvar_string("mod_unresolved");
	if (s != "")
	{
		Gfx_AssetGame("");
		n = tokenizebyseparator(s, " ");
		for (i = 0; i < n; i++)
			print("  Model: ", argv(i), " (folder hint only: ", Gfx_AssetGame(argv(i)), ")\n");
	}
	if (state == 4 && cvar("hl2_unresolved_visible") > 0)
		print("  Check fs_automount and cl_automount, then reload the map.\n");
	if (cvar_string("fs_addons_missing") != "")
		print("  Addons not mounted (not necessarily needed here): ", cvar_string("fs_addons_missing"), "\n");
	if (cvar_string("fs_steamlibs_note") != "") print("  ", cvar_string("fs_steamlibs_note"), "\n");
	localcmd("hl2_missing map\n");
};

float(string cmd) AN_Command =
{
	local float i;
	local string s;

	s = strtrim(cmd);
	if (strcmp(s, "assets") && strncmp(s, "assets ", 7))
		return FALSE;
	if (!strcmp(s, "assets report"))
	{
		AN_Report();
		return TRUE;
	}
	AN_Refresh(TRUE);
	an_next = 0;
	print("Game files and map packs (hud_assets 0-3 sets the TAB list):\n");
	for (i = 0; i < an_n; i++)
	{
		s = sprintf("  %s  %s", AN_Word(an_state[i]), an_what[i]);
		if (an_game[i] != "") s = strcat(s, "  [", an_game[i], "]");
		if (strcmp(an_file[i], ""))
		{
			s = strcat(s, "  ", an_file[i]);
			if (an_state[i] == AN_OK)
				s = strcat(s, "  <- ", AN_Pack(whichpack(an_file[i], 2)));
		}
		if (strcmp(an_note[i], ""))
			s = strcat(s, "  (", an_note[i], ")");
		print(s, "\n");
	}
	if (an_more) print(sprintf("  ...%g more map files\n", an_more));
	if (cvar_string("fs_addons_missing") != "")
		print("  Addons not mounted (not necessarily needed here): ", cvar_string("fs_addons_missing"), "\n");
	if (strcmp(cvar_string("fs_steamlibs_note"), ""))
		print("  ", cvar_string("fs_steamlibs_note"), "\n");
	print("fs_steamlibs: Steam search paths.  assets report: map details.\n");
	return TRUE;
};
