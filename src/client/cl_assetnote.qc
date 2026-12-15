// P2282 (Lex): top left of the TAB board, the Steam games and files your loadout and this map asked for
// that did not load. hud_assets: 0 off, 1 what did not load (default), 2 also what loaded, 3 also the mount
// each file came from. `assets` prints all of it to the console. Reads only what the engine and the weapon,
// player and map code already publish; it never asks for a mount (a CS:GO mount can stall for seconds).

#define AN_MAX      28
#define AN_LINES    44
#define AN_OK       0
#define AN_NOGAME   1   // the engine looked and the game is not on this PC
#define AN_UNLOADED 2   // not loaded, and no mount says why (Quake and Portal publish no failure)
#define AN_FAILED   3   // its game is mounted; the file or rig did not load
#define AN_PENDING  4   // not asked for yet this session: loads when you take it out
#define AN_OFF      5   // other players' choice that your settings hide
#define AN_SPARE    6   // a game not on this PC that nothing here missed (fs_addons_missing on a whole map)

#define AN_CSS      "Counter-Strike: Source"
#define AN_CSGO     "CS:GO Legacy"
#define AN_QUAKE    "Quake (remaster)"
#define AN_RED      '1.00 0.45 0.35'    // cl_gfx.qc's missing-content banner
#define AN_GREEN    '0.45 0.90 0.50'
#define AN_AMBER    '1.00 0.80 0.45'
#define AN_MUTED    '0.72 0.76 0.84'

string an_what[AN_MAX], an_game[AN_MAX], an_file[AN_MAX], an_note[AN_MAX];
float an_state[AN_MAX], an_used[AN_MAX];
float an_n;
string an_line[AN_LINES];
vector an_lcol[AN_LINES];
float an_lsub[AN_LINES];        // a file under the mount line before it (level 3)
float an_nl, an_red, an_next, an_lvl, an_ver;
#define AN_ROWS     128
string an_row[AN_ROWS];         // the panel's wrapped rows (AN_Layout), drawn every frame
vector an_rowpos[AN_ROWS], an_rowcol[AN_ROWS];
float an_rowsz[AN_ROWS];
float an_nrow, an_lay_h, an_lay_ver, an_lay_w, an_lay_sz, an_lay_y;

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

void(string s, vector col, float sub) AN_Line =
{
	if (an_nl >= AN_LINES)
		return;
	an_line[an_nl] = strzone(s);
	an_lcol[an_nl] = col;
	an_lsub[an_nl] = sub;
	an_nl = an_nl + 1;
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
	an_n = 0;
	for (i = 0; i < an_nl; i = i + 1)
		strunzone(an_line[i]);
	an_nl = 0;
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

// Adds a game label to a "|a|b|" set; "?" (no known game) stays out.
string(string set, string label) AN_Label1 =
{
	if (!strcmp(label, "") || !strcmp(label, "?"))
		return set;
	if (strstrofs(set, strcat("|", label, "|")) >= 0)
		return set;
	return strcat(set, label, "|");
};

// A file in several games is labelled "CS:S/CS:GO" (assetgames.txt): each game once.
string(string set, string label) AN_Label =
{
	local float k;

	for (k = strstrofs(label, "/"); k >= 0; k = strstrofs(label, "/"))
	{
		set = AN_Label1(set, substring(label, 0, k));
		label = substring(label, k + 1, -1);
	}
	return AN_Label1(set, label);
};

void() AN_Map =
{
	local float state, n, i, k, nmat, nmod;
	local string s, l, labels, miss;

	// What did not load on this map first: Gfx_DrawMissing's counts (materials on drawn faces, then models).
	nmat = cvar("hl2_unresolved");
	if (cvar("hl2_unresolved_visible") < 1)
		nmat = 0;
	labels = "|";
	if (nmat >= 1)
	{
		n = tokenizebyseparator(cvar_string("hl2_unresolved_list"), ";");    // "<game>: <name>" (P1625)
		for (i = 0; i < n; i = i + 1)
		{
			l = argv(i);
			k = strstrofs(l, ": ");
			if (k > 0)
				labels = AN_Label(labels, substring(l, 0, k));
		}
	}
	nmod = 0;
	s = cvar_string("mod_unresolved");
	if (strcmp(s, ""))
	{
		Gfx_AssetGame("");          // loads its table before argv holds the names
		nmod = tokenizebyseparator(s, " ");
		for (i = 0; i < nmod; i = i + 1)
			labels = AN_Label(labels, Gfx_AssetGame(argv(i)));
	}
	miss = "";
	if (nmat >= 1)
		miss = sprintf("%g material%s", nmat, (nmat == 1) ? "" : "s");
	if (nmod >= 1)
		miss = strcat(miss, strcmp(miss, "") ? " and " : "", sprintf("%g model%s", nmod, (nmod == 1) ? "" : "s"));

	// This map's packs (P231's fs_automount); a remote map is automounted only with cl_automount 1.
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
			for (i = 0; i < n; i = i + 1)
				AN_Add("this map's pack", AN_Title(argv(i)), "", AN_OK, (state == 2) ? "from the asset cache" : "", "");
		}
	}
	// fs_addons.txt games the last filesystem build could not mount (P1382). The same on every map, so red
	// only when this map is missing something.
	s = cvar_string("fs_addons_missing");
	if (strcmp(s, ""))
	{
		l = "";
		n = tokenizebyseparator(s, ", ");
		for (i = 0; i < n; i = i + 1)
			l = strcat(l, (i > 0) ? ", " : "", AN_Title(argv(i)));
		if (strcmp(miss, ""))
			AN_Add("maps' textures and props", l, "", AN_NOGAME, "", "another drive? console: fs_steamlibs");
		else
			AN_Add("maps' textures and props", l, "", AN_SPARE, "", "not found on this PC; nothing on this map missed it");
	}
	if (!strcmp(miss, ""))
		return;
	l = "";
	if (strlen(labels) > 1)
		l = strreplace("|", ", ", substring(labels, 1, strlen(labels) - 2));
	AN_Add(strcat(miss, " on this map"), l, "", AN_FAILED, "", "console: hl2_missing");
};

void() AN_Body =
{
	local float n, st;
	local entity b;

	st = AN_OFF;
	if (qp_ragman || cvar("cl_ragdoll_player") == 2)
	{
		st = qp_ragman ? AN_OK : (qp_checked ? AN_FAILED : AN_PENDING);
		AN_Add("your player body (Ragdoll Man)", "World of Surf", QP_RAGMAN, st,
		       qp_checked == 1 ? "Quake unavailable" : "built in", "stock body shown");
	}
	else if (cvar("cl_ragdoll_player"))
	{
		if (qp_mi) st = AN_OK;
		else if (!qp_checked) st = AN_PENDING;
		else if (qp_mount_retry > 0) st = AN_UNLOADED;   // QP_Refresh's quiet recheck: the files are not mounted
		else st = AN_FAILED;                             // mounted, the rig did not load
		AN_Add("your player body (Quake)", AN_QUAKE, "progs/wos_quake/player.md5mesh", st,
		       "", "stock body shown; console: quake on");
	}
	else
		AN_Add("your player body", "World of Surf", "models/player.iqm", AN_OK, "built in", "");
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

// Red first (not found, not loaded, failed), then amber (not yet, hidden), then green (loaded).
float(float st) AN_Pass =
{
	if (st == AN_OK) return 2;
	if (st == AN_PENDING || st == AN_OFF || st == AN_SPARE) return 1;
	return 0;
};

// A state in one word; codes adds the console's colour.
string(float st, float codes) AN_Word =
{
	local string w;

	w = "hidden";
	if (st == AN_OK) w = "loaded";
	if (st == AN_NOGAME) w = "game not found";
	if (st == AN_UNLOADED) w = "not loaded";
	if (st == AN_FAILED) w = "failed";
	if (st == AN_PENDING) w = "not yet";
	if (st == AN_SPARE) w = "game not found, unused here";
	if (!codes)
		return w;
	if (st == AN_OK) return strcat("^2", w, "^7");
	return strcat((AN_Pass(st) == 0) ? "^1" : "^3", w, "^7");
};

string(float st, string game, string items) AN_Text =
{
	if (st == AN_NOGAME) return sprintf("%s not found on this PC: %s", game, items);
	if (st == AN_UNLOADED) return sprintf("%s not loaded: %s", game, items);
	if (st == AN_FAILED)
		return strcmp(game, "") ? sprintf("Did not load from %s: %s", game, items) : strcat("Did not load: ", items);
	if (st == AN_PENDING) return sprintf("%s not loaded yet (loads when used): %s", game, items);
	return sprintf("%s: %s", game, items);
};

// Level 3: each loaded file under the mount that served it, then the files that did not load.
void() AN_Mounts =
{
	local float i, j, any;
	local string pk;

	any = 0;
	for (i = 0; i < an_n; i = i + 1)
	{
		an_used[i] = FALSE;
		if (an_state[i] == AN_OK && strcmp(an_file[i], ""))
			any = 1;
	}
	if (any)
		AN_Line("Where each file came from:", AN_MUTED, 0);
	for (i = 0; i < an_n; i = i + 1)
	{
		if (an_used[i] || an_state[i] != AN_OK || !strcmp(an_file[i], ""))
			continue;
		pk = AN_Pack(whichpack(an_file[i], 2));
		AN_Line(pk, AN_GREEN, 0);
		for (j = i; j < an_n; j = j + 1)
			if (!an_used[j] && an_state[j] == AN_OK && strcmp(an_file[j], ""))
			if (!strcmp(AN_Pack(whichpack(an_file[j], 2)), pk))
			{
				an_used[j] = TRUE;
				AN_Line(strcat(an_what[j], ": ", an_file[j]), AN_MUTED, 1);
			}
	}
	any = 0;            // 1 only not yet / hidden, 2 something failed
	for (i = 0; i < an_n; i = i + 1)
		if (an_state[i] != AN_OK && strcmp(an_file[i], ""))
			any = max(any, AN_Pass(an_state[i]) ? 1 : 2);
	if (any)
		AN_Line("Not loaded:", (any == 2) ? AN_RED : AN_AMBER, 0);
	for (i = 0; i < an_n; i = i + 1)
		if (an_state[i] != AN_OK && strcmp(an_file[i], ""))
			AN_Line(sprintf("%s: %s (%s)", an_what[i], an_file[i], AN_Word(an_state[i], FALSE)), AN_MUTED, 1);
};

// One line per game and state, every request it covers listed after it.
void(float lvl) AN_Lines =
{
	local float i, j, st, pass;
	local string items, s;
	local vector col;

	for (i = 0; i < an_n; i = i + 1)
		an_used[i] = FALSE;
	an_red = FALSE;
	for (pass = 0; pass < 3; pass = pass + 1)
	{
		if (pass > 0 && lvl < 2)
			break;
		col = AN_RED;
		if (pass == 1) col = AN_AMBER;
		if (pass == 2) col = AN_GREEN;
		for (i = 0; i < an_n; i = i + 1)
		{
			st = an_state[i];
			if (an_used[i] || AN_Pass(st) != pass)
				continue;
			items = "";
			for (j = i; j < an_n; j = j + 1)
				if (!an_used[j] && an_state[j] == st && !strcmp(an_game[j], an_game[i]))
				{
					an_used[j] = TRUE;
					s = an_what[j];
					if (strcmp(an_note[j], ""))
						s = strcat(s, " (", an_note[j], ")");
					items = strcat(items, strcmp(items, "") ? ", " : "", s);
				}
			AN_Line(AN_Text(st, an_game[i], items), col, 0);
			if (pass == 0)
				an_red = TRUE;
		}
		// P1636: a steam_libraries.txt root that is gone or beats Steam's own copy explains the red above.
		if (pass == 0 && an_red && strcmp(cvar_string("fs_steamlibs_note"), ""))
			AN_Line(cvar_string("fs_steamlibs_note"), AN_AMBER, 0);
	}
	if (lvl >= 3)
		AN_Mounts();
};

void(float lvl) AN_Refresh =
{
	AN_Clear();
	AN_Weapons();
	AN_Body();
	AN_Map();
	AN_Lines(lvl);
	an_lvl = lvl;
	an_next = cltime + 1;
	an_ver = an_ver + 1;
};

void(vector pos, string s, float sz, vector col) AN_Row =
{
	if (an_nrow >= AN_ROWS)
		return;
	an_row[an_nrow] = strzone(s);
	an_rowpos[an_nrow] = pos;
	an_rowsz[an_nrow] = sz;
	an_rowcol[an_nrow] = col;
	an_nrow = an_nrow + 1;
};

// Word-wraps s into w from pos (kept as rows when emit is set); returns the height used.
float(vector pos, float w, float sz, string s, vector col, float emit) AN_Wrap =
{
	local float i, j, n, y, lh;
	local string row, word, cand;
	local vector v;

	v = [sz, sz];
	lh = ceil(sz * 1.3);
	y = 0;
	row = "";
	n = strlen(s);
	for (i = 0; i < n; i = j + 1)
	{
		j = strstrofs(s, " ", i);
		if (j < 0)
			j = n;
		word = substring(s, i, j - i);
		if (stringwidth(word, TRUE, v) > w)
			word = UK_Fit(word, w, sz);
		cand = strcmp(row, "") ? strcat(row, " ", word) : word;
		if (strcmp(row, "") && stringwidth(cand, TRUE, v) > w)
		{
			if (emit)
				AN_Row(pos + [0, y], row, sz, col);
			y = y + lh;
			row = word;
		}
		else
			row = cand;
	}
	if (strcmp(row, ""))
	{
		if (emit)
			AN_Row(pos + [0, y], row, sz, col);
		y = y + lh;
	}
	return y;
};

string(float lvl) AN_Footer =
{
	if (lvl < 2) return "hud_assets 2: also what loaded; 0: off. Console: assets";
	if (lvl < 3) return "hud_assets 3: each file's pack; 0: off. Console: assets";
	return "hud_assets 0: off. Console: assets lists it all.";
};

// The panel's rows, rebuilt after a refresh or a size change, not every frame.
void(float lvl, float sz, float fsz, float tw, float lim) AN_Layout =
{
	local float i, y, hl, gap, ind, nfit, footh, moreh, lsz;

	for (i = 0; i < an_nrow; i = i + 1)
		strunzone(an_row[i]);
	an_nrow = 0;
	gap = ceil(sz * 0.3);
	ind = ceil(sz * 1.2);
	moreh = ceil(fsz * 1.3);
	footh = AN_Wrap('0 0 0', tw, fsz, AN_Footer(lvl), AN_MUTED, FALSE);
	y = AN_Wrap('0 0 0', tw, sz, an_red ? "MISSING STEAM CONTENT" : "STEAM CONTENT", an_red ? AN_RED : AN_MUTED, TRUE) + gap;
	lim = lim - footh - gap - moreh;
	for (nfit = 0; nfit < an_nl; nfit = nfit + 1)
	{
		lsz = an_lsub[nfit] ? fsz : sz;
		hl = AN_Wrap('0 0 0', tw - an_lsub[nfit] * ind, lsz, an_line[nfit], an_lcol[nfit], FALSE);
		// The height, and the row cache (the more-line and footer keep 8 rows).
		if (y + hl > lim || an_nrow + hl / ceil(lsz * 1.3) > AN_ROWS - 8)
			break;
		y = y + AN_Wrap([an_lsub[nfit] * ind, y], tw - an_lsub[nfit] * ind, lsz, an_line[nfit], an_lcol[nfit], TRUE);
	}
	if (nfit < an_nl)
		y = y + AN_Wrap([0, y], tw, fsz, sprintf("...%g more lines: console: assets", an_nl - nfit), AN_MUTED, TRUE);
	y = y + gap;
	an_lay_h = y + AN_Wrap([0, y], tw, fsz, AN_Footer(lvl), '0.60 0.64 0.70', TRUE);
};

// After Scores_Draw, top left: in the board's margin when it fits.
void(vector scr) AN_Draw =
{
	local float lvl, sz, fsz, pad, ip, w, i;
	local vector o;

	if (!rec_sb_open && !sc_held)
		return;
	lvl = floor(cvar("hud_assets"));
	if (lvl < 1)
		return;
	if (cltime >= an_next || lvl != an_lvl)
		AN_Refresh(lvl);
	if (an_nl < 1)
		return;

	Font_Set(ui_font_ui);
	pad = ceil(max(sb_szui, 10) * 0.6);
	w = sb_edgex - pad * 2;
	// In the board's left margin, the type shrunk to 12 px if that fits; else a narrow column over its left edge.
	sz = Font_Px(max(12, min(max(sb_szui, 10), floor(w / 16))));
	if (w < sz * 15)
		w = sz * 22;
	w = min(min(w, sz * 36), scr_x - pad * 2);
	fsz = Font_Px(max(10, sz * 0.82));
	ip = ceil(sz * 0.7);
	if (an_lay_ver != an_ver || an_lay_w != w || an_lay_sz != sz || an_lay_y != scr_y)
	{
		AN_Layout(lvl, sz, fsz, w - ip * 2, scr_y - pad * 2 - ip * 2);
		an_lay_ver = an_ver;
		an_lay_w = w;
		an_lay_sz = sz;
		an_lay_y = scr_y;
	}
	drawfill([pad, pad], [w, an_lay_h + ip * 2], '0.05 0.03 0.03', 0.86, 0);
	if (an_red)
		drawfill([pad, pad], [2, an_lay_h + ip * 2], AN_RED, 0.95, 0);
	o = [pad + ip, pad + ip];
	for (i = 0; i < an_nrow; i = i + 1)
		drawstring(o + an_rowpos[i], an_row[i], [an_rowsz[i], an_rowsz[i]], an_rowcol[i], 1, 0);
	Font_Reset();
};

float(string cmd) AN_Command =
{
	local float i;
	local string s;

	s = strtrim(cmd);
	if (strcmp(s, "assets") && strncmp(s, "assets ", 7))
		return FALSE;
	AN_Refresh(3);
	an_next = 0;                    // the TAB note rebuilds at its own level
	print("Steam content your loadout and this map asked for (hud_assets 0-3 sets the TAB note):\n");
	for (i = 0; i < an_n; i = i + 1)
	{
		s = sprintf("  %s  %s  [%s]", AN_Word(an_state[i], TRUE), an_what[i], strcmp(an_game[i], "") ? an_game[i] : "game unknown");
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
	if (strcmp(cvar_string("fs_steamlibs_note"), ""))
		print("  ", cvar_string("fs_steamlibs_note"), "\n");
	print("fs_steamlibs: where your Steam games were looked for.  hl2_missing: this map's missing materials.\n");
	return TRUE;
};
