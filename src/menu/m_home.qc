// Home and the browsers share one persistent Friends/chat column.
float mh_req, mh_sent, mh_next, mh_state, mh_source, mh_stale;
float mh_source_picked;         // P1084: the player chose a source this session
float mh_times, mh_wr, mh_wrc, mh_maps, mh_native;
float mh_wos_done, mh_all_done, mh_total, mh_tiers_wos, mh_tiers_all, mh_buffers_ready;
// P1122: per kind (0 all, 1 surf, 2 bhop, as cl_profile's pf_cm); the tier tables hold MH_TSLOTS
// slots a kind. mh_mode is the kind on show; mh_modes_has, the reply carried the kinds.
#define MH_TSLOTS 17
float mh_mode, mh_modes_has;
var float mh_mode_slide = 2;         // P1130: All's initial knob position, not Surf's
float mh_kwos[3], mh_kall[3], mh_kof[3], mh_ktimes[3], mh_kwr[3], mh_kwrc[3];
float mh_lcols, mh_lrows, mh_lheight, mh_lshown, mh_tcols, mh_trows, mh_tshown;
float mh_lbottom, mh_tbottom, mh_progress_top;
float mh_thumb_width, mh_thumb_height, mh_friends_height, mh_chat_height;
float mh_spdone, mh_sptotal, mh_spknown, mh_epdone, mh_eptotal, mh_epknown;
vector mh_canvas, mh_lsize, mh_ssize;
vector mh_header_pos, mh_header_size;
vector mh_content_size, mh_sidebar_pos, mh_sidebar_size;
string mh_who;

// Bounded to the visible large cards; dense directories keep atlas thumbnails.
#define MH_SHOT_MAX 16
float mh_shots, mh_shot_keys, mh_shots_ready, mh_roster_rows;
float mh_shot_seen[MH_SHOT_MAX], mh_shot_remotev[MH_SHOT_MAX];
float mh_shot_ready, mh_shot_remote, mh_shot_local, mh_shot_pixels;
float mh_shot_shaderid, mh_shot_decodew, mh_shot_decodeh;
// P1684: open tournament rooms head the lobby grid, at most MH_TOUR_MAX, in the tournament colour.
#define MH_TOUR_MAX 3
#define MH_TOUR_COL '1 0.72 0.3'
float mh_tour_next;

string() MH_Me =
{
	if (MF_Hex(sty_me, 12)) return sty_me;
	return "";
};

void(vector screensize) MC_Draw =
{
	local vector size, pos;
	size = [min(1040, screensize_x - 32), min(680, screensize_y - 32)];
	pos = [floor((screensize_x - size_x) * 0.5), floor((screensize_y - size_y) * 0.5)];
	MC_Panel(pos, size, FALSE);
};

void(int node, float target, float base) MH_ReadTiers =
{
	local int tiers, row;
	local float i, n, tier, slot, rest;
	// Stable slots: tiers1..8, Unrated, then any higher catalogue tiers; `base` is the kind's first.
	bufstr_set(target, base + 8, "");
	tiers = json_find_object_child(node, "tiers");
	// MENU min's tail is varargs: convert the integer JSON length first.
	n = json_get_length(tiers);
	n = min(16, n);
	for (i = 0; i < n; i = i + 1)
	{
		row = json_get_child_at_index(tiers, i);
		tier = json_get_float(json_find_object_child(row, "tier"));
		if (tier < 1 || tier > 16) continue;
		slot = tier <= 8 ? tier - 1 : tier;
		bufstr_set(target, base + slot, sprintf("%g %g %g", tier,
			json_get_float(json_find_object_child(row, "done")), json_get_float(json_find_object_child(row, "of"))));
	}
	// P1122: the service sends `untiered` (a count), not an object: finished = done - the tiers'
	// done, as cl_profile's page reads it. It was "-- / --" here.
	if (json_find_object_child(node, "untiered"))
	{
		rest = json_get_float(json_find_object_child(node, "done"));
		for (i = 0; i < n; i = i + 1)
			rest = rest - json_get_float(json_find_object_child(json_get_child_at_index(tiers, i), "done"));
		bufstr_set(target, base + 8, sprintf("0 %g %g", max(0, rest),
			json_get_float(json_find_object_child(node, "untiered"))));
	}
	row = json_find_object_child(node, "unrated");
	if (row) bufstr_set(target, base + 8, sprintf("0 %g %g", json_get_float(json_find_object_child(row, "done")), json_get_float(json_find_object_child(row, "of"))));
};

// P1122: a completion object's surf and bhop tables into kinds 1 and 2, and every kind's
// done (and, from Everything's, of) figures; kind 0 is the object itself.
void(int c, float target, float isall) MH_ReadKinds =
{
	local int modes, m;
	local float k;
	if (isall) mh_kall[0] = json_get_float(json_find_object_child(c, "done"));
	else mh_kwos[0] = json_get_float(json_find_object_child(c, "done"));
	if (isall) mh_kof[0] = json_get_float(json_find_object_child(c, "of"));
	modes = json_find_object_child(c, "modes");
	if (isall) mh_modes_has = (json_get_length(modes) > 0);
	for (k = 1; k < 3; k = k + 1)
	{
		m = json_find_object_child(modes, (k == 1) ? "surf" : "bhop");
		MH_ReadTiers(m, target, k * MH_TSLOTS);
		if (isall) mh_kall[k] = json_get_float(json_find_object_child(m, "done"));
		else mh_kwos[k] = json_get_float(json_find_object_child(m, "done"));
		if (isall) mh_kof[k] = json_get_float(json_find_object_child(m, "of"));
	}
};

// P1122: figs.wos by kind (any, surf, bhop); without them kind 0 keeps the top-level `wos`.
void(int f) MH_ReadFigs =
{
	local int k;
	local float i;
	mh_ktimes[0] = mh_times; mh_kwr[0] = mh_wr; mh_kwrc[0] = mh_wrc;
	mh_ktimes[1] = mh_ktimes[2] = mh_kwr[1] = mh_kwr[2] = mh_kwrc[1] = mh_kwrc[2] = 0;
	if (!f) return;
	for (i = 0; i < 3; i = i + 1)
	{
		k = json_find_object_child(f, (i == 0) ? "any" : ((i == 1) ? "surf" : "bhop"));
		if (!k) continue;
		mh_ktimes[i] = json_get_float(json_find_object_child(k, "n"));
		mh_kwr[i] = json_get_float(json_find_object_child(k, "wr"));
		mh_kwrc[i] = json_get_float(json_find_object_child(k, "wrc"));
	}
};

// P1122: a kind's tier slots in use (at least the nine fixed ones), from `target`.
float(float target, float k) MH_TierCount =
{
	local float i, n;
	n = 9;
	if (!mh_buffers_ready) return n;
	for (i = 9; i < MH_TSLOTS; i = i + 1)
		if (bufstr_get(target, k * MH_TSLOTS + i) != "")
			n = i + 1;
	return n;
};

void() MH_Failed =
{
	mh_stale = TRUE;
	if (mh_state != 2) mh_state = 3;
};

float(float reqid, float code, string body) MH_Reply =
{
	local int root, c, wos;
	if (!mh_req || reqid != mh_req) return FALSE;
	mh_req = 0;
	mh_next = time + 60;
	if (code || strlen(body) > 131072) { MH_Failed(); return TRUE; }
	root = json_parse(body);
	if (!root) { MH_Failed(); return TRUE; }
	if (strcmp(json_get_string(json_find_object_child(root, "who")), mh_who))
	{
		json_free(root); MH_Failed(); return TRUE;
	}
	if (mh_buffers_ready) { buf_del(mh_tiers_wos); buf_del(mh_tiers_all); }
	mh_tiers_wos = buf_create(); mh_tiers_all = buf_create();
	mh_buffers_ready = TRUE;
	c = json_find_object_child(root, "completion");
	mh_all_done = json_get_float(json_find_object_child(c, "done"));
	mh_total = json_get_float(json_find_object_child(c, "of"));
	MH_ReadTiers(c, mh_tiers_all, 0);
	MH_ReadKinds(c, mh_tiers_all, TRUE);
	c = json_find_object_child(root, "completion_wos");
	mh_native = (json_get_length(c) > 0);
	// P1084: World of Surf unless the player picked Everything; a reply without
	// WOS figures (an older service) can only show Everything.
	if (!mh_native) mh_source = 1;
	else if (!mh_source_picked) mh_source = 0;
	mh_wos_done = json_get_float(json_find_object_child(c, "done"));
	MH_ReadTiers(c, mh_tiers_wos, 0);
	MH_ReadKinds(c, mh_tiers_wos, FALSE);
	wos = json_find_object_child(root, "wos");
	mh_times = json_get_float(json_find_object_child(wos, "n"));
	mh_maps = json_get_float(json_find_object_child(wos, "maps"));
	mh_wr = json_get_float(json_find_object_child(wos, "wr"));
	mh_wrc = json_get_float(json_find_object_child(wos, "wrc"));
	MH_ReadFigs(json_find_object_child(json_find_object_child(root, "figs"), "wos"));
	if (!mh_modes_has) mh_mode = 0;
	mh_state = 2; mh_stale = FALSE;
	json_free(root);
	return TRUE;
};

void() MH_Poll =
{
	local string who;
	// m_draw ticks even during play. Consume successive completions before the
	// next one replaces the mailbox; don't issue HTTP while the menu is closed.
	if (sty_ready && sty_n)
	{
		Sty_Preview();
		Sty_AckProgress();
	}
	if (mh_req)
	if (time - mh_sent > 12) { mh_req = 0; MH_Failed(); mh_next = time + 30; }
	if (!menu_active || menu_screen != SCREEN_MAIN || !MF_Online()) return;
	Lob_Poll();
	Sty_Prefetch();
	MCard_Begin();                  // P1228: the completed maps before the first MAPS click
	MCard_DoneWant();
	who = MH_Me();
	if (who == "") return;
	if (strcmp(who, mh_who))
	{
		strunzone(mh_who); mh_who = strzone(who);
		mh_req = mh_state = mh_next = mh_stale = 0;
	}
	if (strcmp(who, sty_who)) Sty_View(who);
	Sty_Poll();
	if (mh_req || time < mh_next) return;
	mh_req = Sty_Get(sprintf("player=%s&limit=1", who));
	mh_sent = time;
	if (mh_state != 2) mh_state = 1;
	if (!mh_req) { MH_Failed(); mh_next = time + 30; }
};

// Match the website's usable table, not the entire window including the rail.
// Only Maps and profiles may trade the rail for space. Home always has chat.
float() MH_FocusWidth =
{
	local float mode;
	if (menu_screen != SCREEN_CREATE && menu_screen != SCREEN_STATS) return 0;
	mode = cvar("ui_menu_width");
	if (mode == 1) return 1060 + 32;
	if (mode == 2) return 1180 + 32;
	return 0;
};

vector(vector screensize) MH_ShellSize =
{
	local float w, target;
	w = min(1660, screensize_x - 24);
	target = MH_FocusWidth();
	if (target) w = min(w, w < target + 272 ? target : target + 412);
	return [w, min(972, screensize_y - 56)];
};

vector(vector screensize) MH_ShellOrigin =
{
	local vector size;
	size = MH_ShellSize(screensize);
	return [floor((screensize_x - size_x) * 0.5), 44 + floor((screensize_y - 56 - size_y) * 0.5)];
};

// P2444: composite once over the finished Milk image, never into feedback,
// active gameplay, or the hit list. No RNG shared with the music visualiser.
float mh_party_started, mh_party_age, mh_party_last, mh_party_snow, mh_party_check;
string mh_party_title;

string(string v) MH_Milestone =
{
	local float patch;
	if (tokenizebyseparator(v, ".") != 3) return "";
	patch = stof(argv(2));
	if (patch > 0 && patch == 100 * floor(patch / 100)) return "Another 100 updates!";
	if (!patch && (stof(argv(0)) || stof(argv(1)))) return "Major Release!";
	return "";
};

void(vector centre, float age, vector tint) MH_Rocket =
{
	local float i, a, t, reach;
	local vector p;
	if (age < 0 || age >= 1.5) return;
	if (age < 0.55)
	{
		t = 1 - age / 0.55;
		sui_fill(centre + [0, 65*t*t], '2 5 0', tint, 1-t*t, 0);
		return;
	}
	t = (age - 0.55) / 0.95;
	for (i = 0; i < 12; i++)
	{
		a = i * 0.523599;
		reach = ((i & 1) ? 19 : 30) * t * (2 - t);
		p = centre + [cos(a)*reach, sin(a)*reach + 7*t*t];
		sui_fill(p, '2 2 0', (i & 1) ? '1 1 1' : tint, 1-t, 0);
	}
};

void(vector canvas) MH_Celebrate =
{
	local float i, x, y, size, d, age, w, left, mode, snow;
	local vector f;
	if (!cvar("ui_celebrations")) return;
	if (!mh_party_started)
	{
		mh_party_started = TRUE;
		mh_party_last = cltime;
		mh_party_title = MH_Milestone(UI_MENU_VERSION);
	}
	if (cltime >= mh_party_check)
	{
		d = stof(strftime(FALSE, "%m%d")); // UTC, independent of the hat giveaway's grace day
		mh_party_snow = (d >= 1201 || (d >= 101 && d <= 107));
		mh_party_check = cltime + 30;
	}
	// Before the first map ClientQC may not have registered these settings.
	mode = cvar_type("r_christmas") ? cvar("r_christmas") : 2;
	snow = cvar_type("r_snow") ? cvar("r_snow") : 1;
	if ((mode == 1 || (mode == 2 && mh_party_snow)) && cvar("milk_menu") && snow > 0)
	for (i = 0; i < 42; i++)
	{
		x = i * 0.37;
		y = i * 0.618 + cltime / (14 + (i % 11));
		size = 1 + (i % 3);
		sui_fill([(x - floor(x))*canvas_x + 12*sin(y*6.283), (y - floor(y))*canvas_y],
		         [size, size], '0.83 0.93 1', 0.15 * size, 0);
	}
	// A slow first shader compile must not swallow the entire launch.
	if (!strcmp(mh_party_title, "") || mh_party_age >= 6) return;
	mh_party_age += bound(0, cltime - mh_party_last, 0.1);
	mh_party_last = cltime;
	age = mh_party_age;
	// Leave 320 px for the updater and 120 for the FPS counter even on small screens.
	f = '16 16 0';
	w = stringwidth(mh_party_title, TRUE, f);
	left = max(372, floor((canvas_x - w) * 0.5));
	if (left + w + 168 > canvas_x) return;
	sui_text([left, 14], f, mh_party_title, '1 0.86 0.5', min(1, 6-age), 0);
	if (!cvar("milk_menu")) return;
	MH_Rocket([left - 32, 24], age - 0.12, '1 0.81 0.4');
	MH_Rocket([left + w + 32, 24], age - 0.8, '0.56 0.83 1');
};

// A tab's place in the bar -> what it is: 0-3 Lobbies..Event, 4 Settings, 5 Quit, 6 Tournament, 7 Review
// (P2398, only with a game review token), -1 Disconnect. Order: 0-3, [6], [7], 4, 5.
float(float j, float tour, float review) MH_TabAt =
{
	if (j < 4) return j < 0 ? -1 : j;
	j = j - 4;
	if (tour) { if (!j) return 6; j = j - 1; }
	if (review) { if (!j) return 7; j = j - 1; }
	return 4 + j;
};

string(float i) MH_TabLabel =
{
	if (i < 0) return "DISCONNECT";
	if (i == 0) return "LOBBIES";
	if (i == 1) return "MAPS";
	if (i == 2) return "STORY";
	if (i == 3) return "EVENT";
	if (i == 6) return "TOURNAMENT";
	if (i == 7) return "REVIEW";
	return i == 5 ? "QUIT" : "SETTINGS";
};

void(vector screensize) MH_Tabs =
{
	local float x, w, total, i, j, first, n, gap, target, on, tour;
	local string id, label;
	local vector pos, textsize, colour;
	pos = MH_ShellOrigin(screensize);
	screensize = MH_ShellSize(screensize);
	mh_header_pos = pos; mh_header_size = [screensize_x, screensize_x < 900 ? 32 : 40];
	// Keep native display-font sizes even when the extra button needs a smaller row.
	textsize = screensize_x < 900 ? '24 24 0' : '32 32 0';
	Font_Set(ui_font_display);
	// Slot -1 is the connected-only action. Keep existing tab indices and targets.
	first = (!strcmp(serverkey("constate"), "active") && !isdemo()) ? -1 : 0;
	tour = MT_TabVisible();
	n = 6 + tour + mrv_have;
	total = 0;
	for (j = first; j < n; j = j + 1)
		total = total + stringwidth(MH_TabLabel(MH_TabAt(j, tour, mrv_have)), TRUE, textsize);
	if (total + 12 * (n - first - 1) + 8 > screensize_x)
	{
		textsize = '16 16 0';
		Font_Set(ui_font_dispsm);
		total = 0;
		for (j = first; j < n; j = j + 1)
			total = total + stringwidth(MH_TabLabel(MH_TabAt(j, tour, mrv_have)), TRUE, textsize);
	}
	gap = bound(12, floor((screensize_x - total - 8) / (n - first - 1)), 28);
	total = total + gap * (n - first - 1);
	x = max(4, floor((screensize_x - total) * 0.5));
	sui_push_frame(pos, mh_header_size);
	for (j = first; j < n; j = j + 1)
	{
		i = MH_TabAt(j, tour, mrv_have);
		label = MH_TabLabel(i);
		target = (i == 7) ? SCREEN_REVIEW : ((i == 6) ? SCREEN_TOURNAMENT : ((i == 0) ? SCREEN_MAIN : ((i == 1) ? SCREEN_CREATE : ((i <= 3) ? SCREEN_STORY : SCREEN_SETTINGS))));
		on = (menu_screen == target);
		if (i == 4 && menu_screen == SCREEN_VISUALS) on = TRUE;
		if (i == 0 && menu_screen == SCREEN_STATS) on = TRUE;       // P1084: opened from the Lobbies home
		if (i == 2 || i == 3) on = (menu_screen == SCREEN_STORY && sty_tab == i - 2);
		if (i < 0 || i == 5) on = FALSE;
		id = i < 0 ? "home_disconnect" : (i == 5 ? "home_quit" : strcat("home_tab", ftos(i)));
		colour = i < 0 ? '1 0.35 0.35' : '1 1 1';
		w = stringwidth(label, TRUE, textsize);
		sui_action_element([x - 6, 0], [w + 12, mh_header_size_y], id, sui_noop);
		sui_text([x, floor((mh_header_size_y - textsize_y) * 0.5)], textsize, label, colour, 1, 0);
		if (on || sui_is_hovered(id)) sui_fill([x, mh_header_size_y - 2], [w, 2], colour, 1, 0);
		x = x + w + gap;
		if (!sui_is_released(id)) continue;
		sui_text_unfocus();
		if (i < 0) { if (!ui_synth()) localcmd("disconnect\n"); }
		else if (i == 1) { menu_screen = target; ui_create_open(); }
		else if (i == 2 || i == 3) { Sty_Open(); sty_tab = i - 2; }
		else if (i == 5) { if (!ui_synth()) localcmd_local("quit\n"); }
		else if (i == 7) MRv_Open();
		else menu_screen = target;
	}
	Font_Set(ui_font_ui);
	if (floor((screensize_x - total) * 0.5) >= 190)
	if (menu_screen == SCREEN_MAIN || menu_screen == SCREEN_CREATE || menu_screen == SCREEN_STATS)
	{
		i = UK_Segs("home_width", [screensize_x - UK_SegsW("Auto|Web|Wide", 3, 14, 16) - 4,
			floor((mh_header_size_y - 28) * 0.5)], 28, "Auto|Web|Wide", 3, cvar("ui_menu_width"), 14, 16);
		if (i >= 0) localcmd(sprintf("seta ui_menu_width %g\n", i));
		sui_tooltip_for("home_width0", "Maps and profiles: automatic width with the social panel.", 2);
		sui_tooltip_for("home_width1", "Website width (1060). If space is tight, chat stays on Lobbies.", 2);
		sui_tooltip_for("home_width2", "Wider tables (1180). If space is tight, chat stays on Lobbies.", 2);
	}
	sui_pop_frame();
};

// Fit the complete directory, never a virtualized window into it.
vector(float width, float available, float count) MH_LobbyGrid =
{
	local float cols, rows, h, minimum;
	count = max(1, count);
	minimum = count <= 16 ? 54 : 34;
	cols = min(count, max(1, min(3, floor((width - 26) / (width < 720 ? 190 : 230)))));
	rows = ceil(count / cols);
	if (rows * minimum > available - 56)
		cols = min(count, max(cols, ceil(count / max(1, floor((available - 56) / minimum)))));
	rows = ceil(count / cols);
	h = max(18, floor((available - 50) / rows) - 6);
	return [cols, rows, h];
};

void(float slot) MH_ShotRelease =
{
	local float i, shared;
	local string old;
	old = strzone(bufstr_get(mh_shots, slot));
	bufstr_set(mh_shots, slot, "");
	bufstr_set(mh_shot_keys, slot, "");
	mh_shot_remotev[slot] = FALSE;
	shared = FALSE;
	for (i = 0; i < MH_SHOT_MAX; i = i + 1)
		if (!strcmp(bufstr_get(mh_shots, i), old)) shared = TRUE;
	if (strlen(old) && !shared) free_pic(old);
	strunzone(old);
};

// Native async pictures start from the directory's map name, not a later catalogue.
// Never draw an unready URL: drawpic's missing-texture substitution is visible.
float(float slot, string mapname, float row, vector pos, vector size) MH_Shot =
{
	local string uuid, want, key, frozen, texture;
	local vector ready;
	if (slot >= MH_SHOT_MAX || slot < 0) return FALSE;
	if (!checkbuiltin(drawgetimagesize_async)) return FALSE;
	if (!mh_shots_ready)
	{
		mh_shots = buf_create(); mh_shot_keys = buf_create();
		mh_shots_ready = TRUE;
	}
	mh_shot_seen[slot] = time;
	key = sprintf("%s:%g:%g", mapname, row, ms_consent >= FS_TERMS_ONLINE);
	if (strcmp(bufstr_get(mh_shot_keys, slot), key))
	{
		// Filesystem probes belong on a map/consent change, never each frame.
		key = strzone(key); frozen = strzone(mapname);
		MH_ShotRelease(slot);
		bufstr_set(mh_shot_keys, slot, key);
		strunzone(key);
		want = "";
		if (row >= 0)
		if (tokenize(bufstr_get(ms_meta, row)) > MT_UUID)
		{
			uuid = argv(MT_UUID);
			if (ui_bguuid(uuid))
			{
				want = ui_bgprobe(uuid, "small");
				if (!strlen(want)) want = ui_bgpick(uuid, 384);
			}
		}
		if (!strlen(want))
		if (ms_consent >= FS_TERMS_ONLINE)
		if (Mdl_Made(frozen, MDL_NAMECH, 64))
		{
			texture = strcat("https://proto.bar/ftesurf/board/shot/", strtolower(frozen));
			want = strcat("menulobby/", digest_hex("SHA256", texture));
			// HTTP is an image-map ident, not a cachepic/material filename.
			mh_shot_shaderid = shaderforname(want, sprintf("{\naffine\nnomipmaps\ndiffusemap \"%s\"\nprogram default2d\n{\nmap $diffuse\nblendfunc blend\n}\nsort additive\n}\n", texture));
			mh_shot_remotev[slot] = TRUE;
		}
		bufstr_set(mh_shots, slot, want);
		strunzone(frozen);
	}
	want = bufstr_get(mh_shots, slot);
	if (!strlen(want)) return FALSE;
	ready = drawgetimagesize_async(want);
	mh_shot_decodew = ready_x; mh_shot_decodeh = ready_y;
	if (ready_x < max(256, size_x) || ready_y < max(144, size_y)) return FALSE;
	sui_pic(pos, size, want, '1 1 1', 1, 0);
	mh_shot_ready = mh_shot_ready + 1;
	if (mh_shot_remotev[slot]) mh_shot_remote = mh_shot_remote + 1;
	else mh_shot_local = mh_shot_local + 1;
	if (mh_shot_pixels <= 0 || ready_x < mh_shot_pixels) mh_shot_pixels = ready_x;
	return TRUE;
};

void(float slot, string map, float row, vector pos, vector size) MH_LobbyThumb =
{
	local float page, tile;
	if (MH_Shot(slot, map, row, pos, size)) return;
	page = tile = -1;
	if (row >= 0)
	if (tokenize(bufstr_get(ms_meta, row)) > MT_UUID)
	{
		if (argv(MT_PAGE) != "-") page = stof(argv(MT_PAGE));
		if (argv(MT_CELL) != "-") tile = stof(argv(MT_CELL));
	}
	ui_thumb(pos, size, page, tile);
};

// The tournament directory is m_tournament.qc's (MT_Directory, 10 s floor); from Home it is asked every 30 s.
float() MH_TourCount =
{
	if (ms_consent < FS_TERMS_ONLINE) return 0;
	if (time >= mh_tour_next)
	{
		mh_tour_next = time + 30;
		MT_Directory();
	}
	if (!mt_dirloaded || mt_enabled != 1) return 0;
	return min(mt_nd, MH_TOUR_MAX);
};

void(float i, vector lp, vector cell) MH_TourTile =
{
	local string id, phase, label, s, map, badge;
	local float tx, texty;
	local vector pic, picpos, f;
	id = strcat("home_tour", substring(MT_Dir(i, 0), 0, 12));     // the room, not the row: a refresh may reorder
	phase = MT_Dir(i, 4);
	label = "In game";
	if (phase == "lobby") label = "Open";
	if (phase == "draft") label = "Drafting";
	if (phase == "loading") label = "Ready check";
	sui_action_element(lp, cell, id, sui_noop);
	sui_roundbox(lp, cell, 7, sui_is_hovered(id) ? COL_ROW_HOVER : COL_ROW, 0.95);
	sui_tooltip_for(id, (phase == "lobby") ? "Join this tournament room." : "Rejoin or watch this tournament.", 2);
	s = sprintf("%s/%s players", MT_Dir(i, 3), MT_Dir(i, 2));
	tx = 10;
	map = MT_Dir(i, MT_DIR_MAP);
	if (map != "") label = strcat(label, "  |  ", map);
	if (mh_lheight >= 42 && cell_x >= 140)
	{
		pic = '0 0 0';
		pic_y = min(cell_y - 12, floor(min(192, cell_x * 0.46) * 9 / 16));
		pic_x = floor(pic_y * 16 / 9);
		picpos = lp + [6, floor((cell_y - pic_y) * 0.5)];
		if (map != "")
		{
			MH_LobbyThumb(i, map, ui_map_index(map), picpos, pic);
			sui_fill(picpos, pic, '0.27 0.17 0.04', 0.36, 0);
			sui_border_box(picpos, pic, 1, MH_TOUR_COL, 0.9, 0);
		}
		else sui_style_box(picpos, pic, 6, MH_TOUR_COL * 0.22, MH_TOUR_COL, 1);
		Font_Set(ui_font_display);
		f = (pic_x >= 150) ? '24 24 0' : '16 16 0';
		badge = "TOURNAMENT";
		if (stringwidth(badge, TRUE, f) > pic_x - 8) f = '12 12 0';
		if (stringwidth(badge, TRUE, f) > pic_x - 8) badge = "TOURNEY";
		picpos = lp + [6 + floor((pic_x - stringwidth(badge, TRUE, f)) * 0.5), floor((cell_y - f_y) * 0.5)];
		sui_text(picpos + '1 1 0', f, badge, '0 0 0', 0.9, 0);
		sui_text(picpos, f, badge, MH_TOUR_COL, 1, 0);
		Font_Set(ui_font_ui);
		tx = pic_x + 16;
	}
	if (mh_lheight >= 74 && tx > 10)
	{
		texty = max(6, floor((cell_y - 56) * 0.5));
		sui_text(lp + [tx, texty], '16 16 0', ui_fit_text(MT_RoomTitle(MT_Dir(i, 6)), cell_x - tx - 8, '16 16 0'), MH_TOUR_COL, 1, 0);
		sui_text(lp + [tx, texty + 20], '16 16 0', ui_fit_text(label, cell_x - tx - 8, '16 16 0'), (phase == "lobby") ? SUI_THEME_GOOD : COL_TEXT, 1, 0);
		sui_text(lp + [tx, texty + 40], '16 16 0', ui_fit_text(s, cell_x - tx - 8, '16 16 0'), COL_DIM, 1, 0);
	}
	else
	{
		texty = max(3, floor((cell_y - 32) * 0.5));
		sui_text(lp + [tx, texty], '16 16 0', ui_fit_text(MT_RoomTitle(MT_Dir(i, 6)), cell_x - tx - 8, '16 16 0'), MH_TOUR_COL, 1, 0);
		if (cell_y >= 34)
			sui_text(lp + [tx, texty + 20], '12 12 0', ui_fit_text(strcat(label, "  ", s), cell_x - tx - 8, '12 12 0'), (phase == "lobby") ? SUI_THEME_GOOD : COL_DIM, 1, 0);
	}
	if (sui_is_released(id))
	{
		menu_screen = SCREEN_TOURNAMENT;
		if (mt_id != MT_Dir(i, 0) || mt_started) MT_Connect(i);
		else mt_next = 0;
	}
};

float mh_recent;
void() Recent_Clear;
void(vector p, vector sz, float ts, string who, float played, float feed) Recent_Draw;
string(float done, float total) Profile_Completion;
string(float done, float total) Profile_Percent;
void(vector p, vector size) MH_Lobbies =
{
	local vector lp, cell, picture, titlefont, mapfont;
	local float li, cw, row, gr, gc, tx, thumb, countw, texty, grouped, tn, k;
	local string id, s;
	mh_lsize = size; mh_lshown = mh_lbottom = 0;
	tn = MH_TourCount();
	mh_thumb_width = mh_thumb_height = 0;
	mh_shot_ready = mh_shot_remote = mh_shot_local = mh_shot_pixels = 0;
	if (mh_roster_rows != ms_count)
	{
		for (li = 0; li < Lob_Count(); li = li + 1) Lob_SetRow(li, -2);
		mh_roster_rows = ms_count;
	}
	sui_style_panel(p, size, 12, 1);
	sui_push_frame(p, size);
	k = UK_Segs("home_recent", '16 8 0', 28, sprintf("Public lobbies  %g|Recent records", Lob_Count()), 2,
	            mh_recent, size_x < 420 ? 12 : 14, 18);
	if (k >= 0 && mh_recent != k) { mh_recent = k; Recent_Clear(); }
	if (Lob_Blocked())
	{
		if (ui_button("home_terms", '16 48 0', [size_x - 32, 34], "Online is off - click to choose your terms")) menu_screen = SCREEN_TERMS;
	}
	else if (mh_recent)
		Recent_Draw('16 42 0', [size_x - 32, size_y - 52], size_x < 510 ? 11 : 13, "", FALSE, TRUE);
	else if (!Lob_Count() && !tn)
		sui_text('16 54 0', SZ_LABEL, "Waiting for the lobby directory...", COL_DIM, 1, 0);
	else
	{
		cw = floor((size_x - 32 - 6 * (mh_lcols - 1)) / mh_lcols);
		for (k = 0; k < tn; k = k + 1)
		{
			gr = floor(k / mh_lcols); gc = k - gr * mh_lcols;
			lp = [16 + gc * (cw + 6), 44 + gr * (mh_lheight + 6)]; cell = [cw, mh_lheight];
			MH_TourTile(k, lp, cell);
			mh_lbottom = max(mh_lbottom, lp_y + cell_y);
		}
		for (li = 0; li < Lob_Count(); li = li + 1)
		{
			k = li + tn;
			gr = floor(k / mh_lcols); gc = k - gr * mh_lcols;
			lp = [16 + gc * (cw + 6), 44 + gr * (mh_lheight + 6)]; cell = [cw, mh_lheight];
			id = strcat("home_lob", ftos(li));
			sui_action_element(lp, cell, id, sui_noop);
			sui_roundbox(lp, cell, 7, sui_is_hovered(id) ? COL_ROW_HOVER : COL_ROW, 0.95);
			tx = 8;
			thumb = (mh_lheight >= 42 && cw >= 140);
			if (thumb)
			{
				row = Lob_Row(li);
				if (row == -2) { row = ui_map_index(Lob_Map(li)); Lob_SetRow(li, row); }
				picture = '0 0 0';
				picture_y = min(mh_lheight - 12, floor(min(192, cw * 0.46) * 9 / 16));
				picture_x = floor(picture_y * 16 / 9);
				MH_LobbyThumb(k, Lob_Map(li), row, lp + [6, floor((mh_lheight - picture_y) * 0.5)], picture);
				tx = picture_x + 16;
				mh_thumb_width = picture_x; mh_thumb_height = picture_y;
			}
			s = sprintf("%g/%g", Lob_Players(li), Lob_Max(li));
			countw = min(cw - 16, stringwidth(s, TRUE, '12 12 0'));
			if (cw < 90) { s = ""; countw = 0; }
			grouped = (thumb && mh_lheight >= 74);
			if (grouped)
			{
				// P1084: baked UI rungs only (sh_font.qc FONT_UI_SIZES); 14 px was resampled.
				texty = max(6, floor((mh_lheight - 56) * 0.5));
				titlefont = '16 16 0'; mapfont = '16 16 0';
				sui_text(lp + [tx, texty], titlefont, ui_fit_text(Lob_Title(li), cw - tx - 8, titlefont), COL_ACCENT, 1, 0);
				sui_text(lp + [tx, texty + 20], mapfont, ui_fit_text(Lob_MapLabel(li), cw - tx - 8, mapfont), COL_TEXT, 1, 0);
				sui_text(lp + [tx, texty + 40], '16 16 0', ui_fit_text(strcat(s, " players"), cw - tx - 8, '16 16 0'), Lob_Players(li) ? SUI_THEME_GOOD : COL_DIM, 1, 0);
			}
			else if (thumb)
			{
				texty = max(4, floor((mh_lheight - 32) * 0.5));
				sui_text(lp + [tx, texty], '16 16 0', ui_fit_text(Lob_Title(li), cw - tx - countw - 14, '16 16 0'), COL_TEXT, 1, 0);
				sui_text(lp + [cw - countw - 7, texty + 2], '12 12 0', s, Lob_Players(li) ? SUI_THEME_GOOD : COL_DIM, 1, 0);
				sui_text(lp + [tx, texty + 20], '12 12 0', ui_fit_text(Lob_MapLabel(li), cw - tx - 8, '12 12 0'), COL_DIM, 1, 0);
			}
			else
			{
				sui_text(lp + [cw - countw - 7, mh_lheight < 34 ? 2 : 5], '12 12 0', s, Lob_Players(li) ? SUI_THEME_GOOD : COL_DIM, 1, 0);
				s = (cw < 150 || mh_lheight < 28) ? sprintf("#%g", li + 1) : Lob_Title(li);
				sui_text(lp + [tx, mh_lheight < 34 ? 2 : 5], '12 12 0', ui_fit_text(s, cw - tx - countw - 6, '12 12 0'), COL_TEXT, 1, 0);
			}
			if (!thumb && mh_lheight >= 28 && cw >= 90)
				sui_text(lp + [tx, mh_lheight - 14], '12 12 0', ui_fit_text(Lob_MapLabel(li), cw - tx - 8, '12 12 0'), COL_DIM, 1, 0);
			mh_lshown = mh_lshown + 1;
			mh_lbottom = max(mh_lbottom, lp_y + cell_y);
			if (sui_is_released(id)) ui_connect(li);
		}
	}
	if (mh_shots_ready)
	for (li = 0; li < MH_SHOT_MAX; li = li + 1)
		if (time - mh_shot_seen[li] > 3)
		if (strlen(bufstr_get(mh_shots, li))) MH_ShotRelease(li);
	sui_pop_frame();
};

void(vector p, vector size, string label, string value) MH_Figure =
{
	local vector textsize;
	textsize = size_y < 44 ? '16 16 0' : '24 24 0';
	sui_roundbox(p, size, 8, SUI_THEME_WELL, 0.85);
	sui_text(p + '8 3 0', '12 12 0', ui_fit_text(label, size_x - 16, '12 12 0'), COL_DIM, 1, 0);
	sui_text(p + [8, size_y - textsize_y - 3], textsize, ui_fit_text(value, size_x - 16, textsize), COL_TEXT, 1, 0);
};

void(vector p, vector size, float L) MH_Progress =
{
	local float i, count, known, total;
	local string s;
	known = FALSE; count = total = 0;
	if ((sty_haveprogress || sty_previewextra[L] > 0) && !strcmp(sty_who, sty_me) && sty_n > L)
	{
		known = TRUE; total = sty_nlv[L];
		for (i = 0; i < total; i = i + 1)
			if (Sty_Medal(L, i) > 0) count = count + 1;
	}
	if (L == 0) { mh_spdone = count; mh_sptotal = total; mh_spknown = known; }
	else { mh_epdone = count; mh_eptotal = total; mh_epknown = known; }
	sui_roundbox(p, size, 8, SUI_THEME_WELL, 0.85);
	s = known ? sprintf("%g / %g levels", count, total) : "-- / -- levels";
	sui_text(p + '8 5 0', '12 12 0', L ? "Event Mode" : "Story Mode", COL_ACCENT, 1, 0);
	sui_text(p + [8, size_y - 16], '12 12 0', s, COL_TEXT, 1, 0);
	if (size_x > 240)
	{
		sui_roundbox(p + [126, size_y - 17], [size_x - 138, 5], 2, SUI_THEME_PANEL, 1);
		if (known && count > 0)
		if (total > 0) sui_roundbox(p + [126, size_y - 17], [(size_x - 138) * min(1, count / total), 5], 2, SUI_THEME_GOOD, 1);
	}
};

// P1104: client/cl_profile.qc's switch, compiled later.
float(string id, vector pos, vector sz, string left, string right, float onright, float tsz, float *slide) Profile_Switch;
float(string id, vector pos, vector sz, string a, string b, string c, float on, float tsz, float *slide) Profile_Switch3;
float(float kind) Profile_KindPlace;
float(float place) Profile_PlaceKind;
float mh_sw_slide;

void() MStats_OpenFriends;
void(vector p, vector size) MH_Stats =
{
	local float target, i, tier, done, total, known, n, rows, cols, cw, th, gy, compact, fy, fh, cy, ph, gr, gc, countw, barw, x, srcw, kindw;
	local vector rp, ts;
	local string s, label, value, note;
	mh_ssize = size; mh_tshown = mh_tbottom = 0;
	compact = (size_y < 320);
	fy = compact ? 36 : 44; fh = compact ? 36 : 54;
	cy = fy + fh + 8;
	gy = cy + (compact ? 22 : 28) + 8;
	ph = compact ? 36 : 54;
	mh_progress_top = size_y - ph - 10;
	sui_style_panel(p, size, 12, 1);
	sui_push_frame(p, size);
	// P1084: the whole panel opens hud_player's Stats page; the switch drawn later wins its clicks.
	sui_action_element('0 0 0', size, "home_stats_open", sui_noop);
	x = size_x - 16 - ceil(UK_TextW("Full stats", 12));
	UK_Text([x, 14], 12, "Full stats", sui_is_hovered("home_stats_open") ? COL_ACCENT : COL_DIM, 1);
	x -= 22 + ceil(UK_TextW("Friends", 12));
	if (UK_Link("home_friends", [x, 7], [UK_TextW("Friends", 12) + 6, 26], "Friends", 12, COL_TEXT))
		MStats_OpenFriends();
	sui_text('16 10 0', compact ? '20 20 0' : SZ_HEAD, "Your stats", COL_ACCENT, 1, 0);
	note = "";
	if (!MF_Online()) note = "Online stats off";
	else if (mh_stale) note = mh_state == 2 ? "Refresh failed - previous values" : "Stats unavailable";
	else if (mh_state == 1 || mh_req) note = "Updating...";
	else if (MH_Me() == "") note = "Link or finish a WOS run";
	else if (!mh_native) note = "WOS service update pending";
	if (x > 214) UK_Text([180, 14], 12, UK_Fit(note, x - 194, 12), COL_DIM, 1);
	cw = floor((size_x - 32 - 18) / 4);
	for (i = 0; i < 4; i = i + 1)
	{
		label = i == 0 ? "WOS times" : (i == 1 ? "WOS WRs" : (i == 2 ? (mh_source ? "Completed (all)" : "Completed (WOS)") : "Contested WRs"));
		value = "--";
		if (mh_state == 2)
		{
			if (i == 2 && (mh_source || mh_native))
			{
				done = mh_source ? mh_kall[mh_mode] : mh_kwos[mh_mode];
				value = sprintf("%g  %s", done, Profile_Percent(done, mh_kof[mh_mode]));
			}
			else if (mh_native) value = ftos(i == 0 ? mh_ktimes[mh_mode] : (i == 1 ? mh_kwr[mh_mode] : mh_kwrc[mh_mode]));
		}
		MH_Figure([16 + i * (cw + 6), fy], [cw, fh], label, value);
	}
	// P1104: one switch (it was two bracketed buttons). World of Surf needs the native figures,
	// Everything an answer.
	// P1130: keep both switches inside the card even at narrow virtual viewports.
	srcw = mh_modes_has ? min(220, floor((size_x - 40) * 0.56)) : min(220, size_x - 32);
	kindw = min(168, size_x - 40 - srcw);
	x = 16 + srcw;
	if (Profile_Switch("home_stats_src", [16, cy], [srcw, compact ? 22 : 26], "World of Surf", "Everything",
	                   mh_source, 12, &mh_sw_slide))
	{
		if (mh_source && mh_native) { mh_source = 0; mh_source_picked = TRUE; }
		else if (!mh_source && mh_state == 2) { mh_source = 1; mh_source_picked = TRUE; }
	}
	x = x + 8;
	// P1122 (Lex): Surf / Bhop / All, for every figure and tier row below.
	if (mh_modes_has)
	{
		i = Profile_Switch3("home_stats_kind", [x, cy], [kindw, compact ? 22 : 26], "Surf", "Bhop", "All",
		                    Profile_KindPlace(mh_mode), 12, &mh_mode_slide);
		if (i >= 0) mh_mode = Profile_PlaceKind(i);
		x = x + kindw + 12;
	}
	else
		x = x + 4;
	s = mh_state == 2 ? Profile_Completion(mh_source ? mh_kall[mh_mode] : mh_kwos[mh_mode], mh_kof[mh_mode]) : "-- / -- maps";
	if (size_x - x - 16 > 0)
		sui_text([x, cy + 6], '12 12 0', ui_fit_text(s, size_x - x - 16, '12 12 0'), COL_DIM, 1, 0);
	target = mh_source ? mh_tiers_all : mh_tiers_wos;
	n = MH_TierCount(target, mh_mode);
	// P1104: as many columns (up to 4) as it takes for the rows to clear the progress boxes;
	// Tier 9 and 10 were drawn under Story Mode with three.
	cols = 2;
	while (cols < 4 && ceil(n / cols) * 15 > mh_progress_top - gy - 4)
		cols = cols + 1;
	rows = ceil(n / cols);
	cw = floor((size_x - 32 - 8 * (cols - 1)) / cols);
	th = min(72, max(15, floor((mh_progress_top - gy - 4) / rows)));
	mh_tcols = cols; mh_trows = rows;
	for (i = 0; i < n; i = i + 1)
	{
		gr = floor(i / cols); gc = i - gr * cols;
		rp = [16 + gc * (cw + 8), gy + gr * th]; ts = [cw, th - 3];
		tier = i < 8 ? i + 1 : (i == 8 ? 0 : i);
		known = FALSE; done = total = 0;
		if (mh_state == 2 && mh_buffers_ready)
		if (tokenize(bufstr_get(target, mh_mode * MH_TSLOTS + i)) == 3)
		{
			tier = stof(argv(0)); done = stof(argv(1)); total = stof(argv(2)); known = TRUE;
		}
		label = tier ? sprintf("Tier %g", tier) : "Unrated";
		s = known ? Profile_Completion(done, total) : "-- / --";
		if (known && total > 0 && stringwidth(s, TRUE, '12 12 0') > cw - 76)
			s = Profile_Percent(done, total);
		if (th >= 30)
		{
			sui_roundbox(rp, ts, 6, SUI_THEME_WELL, 0.7);
			sui_text(rp + '8 6 0', '12 12 0', label, COL_DIM, 1, 0);
			countw = stringwidth(s, TRUE, '12 12 0');
			sui_text(rp + [cw - countw - 8, 6], '12 12 0', s, COL_TEXT, 1, 0);
			rp = rp + [8, ts_y - 9]; barw = cw - 16;
		}
		else
		{
			sui_text(rp + '0 2 0', '12 12 0', label, COL_DIM, 1, 0);
			countw = stringwidth(s, TRUE, '12 12 0');
			sui_text(rp + [cw - countw, 2], '12 12 0', s, COL_TEXT, 1, 0);
			rp = rp + '54 6 0'; barw = max(8, cw - countw - 64);
		}
		sui_roundbox(rp, [barw, 4], 2, SUI_THEME_PANEL, 1);
		if (known && done > 0)
		if (total > 0) sui_roundbox(rp, [max(2, barw * min(1, done / total)), 4], 2, SUI_THEME_GOOD, 1);
		mh_tshown = mh_tshown + 1;
		mh_tbottom = max(mh_tbottom, gy + gr * th + ts_y);
	}
	cw = floor((size_x - 40) * 0.5);
	MH_Progress([16, mh_progress_top], [cw, ph], 0);
	MH_Progress([24 + cw, mh_progress_top], [cw, ph], 1);
	sui_pop_frame();
	if (sui_is_released("home_stats_open")) MStats_Open();
};

vector(vector size) MH_ContentSize =
{
	local float target;
	target = MH_FocusWidth();
	if (target) return [min(target, size_x), size_y];
	return [size_x - min(400, max(260, floor(size_x * 0.28))) - 12, size_y];
};

float() Profile_BoardNavigate;
void(vector screensize) screen_home =
{
	local vector size, p, grid, content;
	local float left, lh, sh, count;
	size = screensize;
	p = '0 0 0';
	mh_canvas = size;
	content = ui_sidebar_visible() ? MH_ContentSize(size) : size;
	left = content_x;
	count = Lob_Count() + MH_TourCount(); if (count < 1) count = 12;
	sh = min(252, max(210, floor(size_y * 0.27)));
	lh = size_y - sh - 12;
	grid = MH_LobbyGrid(left, lh, count);
	mh_lcols = grid_x; mh_lrows = grid_y; mh_lheight = grid_z;
	MH_Lobbies(p, [left, lh]);
	MH_Stats(p + [0, lh + 12], [left, size_y - lh - 12]);
	if (mh_recent && Profile_BoardNavigate()) Mlb_PollRequest();
};

void(vector size) MH_Sidebar =
{
	local vector p, content;
	local float left, right, fh;
	p = '0 0 0'; content = MH_ContentSize(size);
	left = content_x; right = size_x - left - 12;
	fh = floor((size_y - 12) * 0.58);
	mh_canvas = size; mh_content_size = content;
	mh_sidebar_pos = [left + 12, 0]; mh_sidebar_size = [right, size_y];
	// The profile already owns mf_list. Give its messages the full rail.
	if (MStats_FriendsUp())
	{
		mh_friends_height = 0; mh_chat_height = size_y;
		MC_Panel(mh_sidebar_pos, mh_sidebar_size, TRUE);
		return;
	}
	mh_friends_height = fh; mh_chat_height = size_y - fh - 12;
	if (mf_online_tab) MF_OnlineDraw(p + [left + 12, 0], [right, fh]);
	else if (mf_linkstate < 0)
	{
		sui_style_panel(p + [left + 12, 0], [right, fh], 12, 1);
		if (ui_button("home_linksteam", p + [left + 28, 58], [right - 32, 38], "Click here to link your Steam"))
		{
			ui_steam_t0 = time; menu_screen = SCREEN_STEAM;
		}
		ui_para(p + [left + 28, 112], right - 32, '12 12 0', 18, "Link once on an account-enabled lobby. You can keep playing without linking.", COL_DIM, TRUE);
	}
	else MF_Draw(p + [left + 12, 0], [right, fh]);
	if (UK_Seg("mf_tab_friends", p + [left + 28, 12], '86 28 0', "Friends", SZ_LABEL_H, !mf_online_tab) && mf_online_tab)
	{
		MF_Cancel();
		mf_online_tab = FALSE;
		MF_Open();
	}
	if (UK_Seg("mf_tab_online", p + [left + 122, 12], [right - 126, 28], "Online Players", SZ_LABEL_H, mf_online_tab) && !mf_online_tab)
	{
		MF_Cancel();
		mf_online_seen = mf_online_next = 0;
		mf_online_tab = TRUE;
	}
	MC_Panel(p + [left + 12, fh + 12], [right, size_y - fh - 12], TRUE);
};

void() MH_Probe =
{
	local float i, wos, all;
	wos = all = 0;
	if (mh_buffers_ready)
	for (i = 0; i < 9; i = i + 1)
	{
		if (bufstr_get(mh_tiers_wos, mh_mode * MH_TSLOTS + i) != "") wos = wos + 1;
		if (bufstr_get(mh_tiers_all, mh_mode * MH_TSLOTS + i) != "") all = all + 1;
	}
	print(sprintf("home: tierdata wos %g all %g kind %g kinds %g\n", wos, all, mh_mode, mh_modes_has));
	if (mh_buffers_ready)
	for (i = 0; i < 3; i = i + 1)
	{
		print(sprintf("home: kind %g tier1 wos %s all %s", i,
		              bufstr_get(mh_tiers_wos, i * MH_TSLOTS), bufstr_get(mh_tiers_all, i * MH_TSLOTS)));
		print(sprintf(" maps wos %g all %g of %g times %g wr %g\n", mh_kwos[i], mh_kall[i], mh_kof[i],
		              mh_ktimes[i], mh_kwr[i]));
	}
	print(sprintf("browser: screen %g content %gx%g side %g,%g %gx%g\n", menu_screen, mh_content_size_x, mh_content_size_y, mh_sidebar_pos_x, mh_sidebar_pos_y, mh_sidebar_size_x, mh_sidebar_size_y));
	print(sprintf("home: header %g,%g %gx%g body-top %g\n", mh_header_pos_x, mh_header_pos_y, mh_header_size_x, mh_header_size_y, mh_header_pos_y + mh_header_size_y + 12));
	print(sprintf("home: progress story %g/%g known %g event %g/%g known %g\n", mh_spdone, mh_sptotal, mh_spknown, mh_epdone, mh_eptotal, mh_epknown));
	print(sprintf("home: canvas %gx%g lobby %g/%g cols %g rows %g cell %g\n", mh_canvas_x, mh_canvas_y, mh_lshown, Lob_Count(), mh_lcols, mh_lrows, mh_lheight));
	print(sprintf("home: lobby bottom %g <= %g tiers %g cols %g rows %g bottom %g <= progress %g\n", mh_lbottom, mh_lsize_y, mh_tshown, mh_tcols, mh_trows, mh_tbottom, mh_progress_top));
	print(sprintf("home: stats %gx%g state %g source %g native %g stale %g\n", mh_ssize_x, mh_ssize_y, mh_state, mh_source, mh_native, mh_stale));
	print(sprintf("home: thumb %gx%g friends %g chat %g lobby height %g\n", mh_thumb_width, mh_thumb_height, mh_friends_height, mh_chat_height, mh_lsize_y));
	print(sprintf("home: photos ready %g local %g remote %g min-width %g limit %g\n", mh_shot_ready, mh_shot_local, mh_shot_remote, mh_shot_pixels, MH_SHOT_MAX));
	print(sprintf("home: photo gate %g terms %g builtin %g shader %g decoded %gx%g\n", ms_consent, cvar("rec_terms"), checkbuiltin(drawgetimagesize_async), mh_shot_shaderid, mh_shot_decodew, mh_shot_decodeh));
};
