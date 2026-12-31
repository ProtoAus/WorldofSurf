/*
  sv_mapmenu.qc -- P2638: !maps, the map menu (cl_mapmenu.qc draws it).

  Any installed map, not only the rotation: the directory already sends lobbies to any of them. The
  list is this server's installed maps joined with data/mapmeta.txt's tier and mode, built once a map on
  the first ask, a slice a frame (about 2,400 files and 2,850 rows on the Pi: too much for one frame
  of a live lobby). A pick changes the map at once for a player alone and opens a 15 s vote
  otherwise; both end in Lobby_Cycle's forced change, so interrupted runs park for !resume.
*/
#define MM_PAGE   7
#define MM_SLICE  80              // P2784: was 240; the server answers nobody while a slice runs
#define MM_SURF   1
#define MM_BHOP   2
#define MM_AHOP   3
#define MM_TRICK  4
#define MM_OTHER  5
#define MM_IDLE   0
#define MM_META   1
#define MM_FILES  2
#define MM_READY  3

float mm_state, mm_fh, mm_dir, mm_at, mm_total, mm_count;
hashtable mm_meta;              // name -> tier * 10 + kind
hashtable mm_have;              // installed names: what a pick may name
strbuf mm_list;                 // "TTK name", tier then name; tier 99 unknown
float *mm_hit;
.string mm_ask;                 // a filter waiting for the list, "" none
.float mm_askpage, mm_askat;     // mm_askpage 0: mm_ask is a map to pick, not a filter

void(entity p, string m) Maps_Go;

string(float kind) Maps_KindName =
{
	if (kind == MM_SURF) return "Surf";
	if (kind == MM_BHOP) return "Bhop";
	if (kind == MM_AHOP) return "Ahop";
	if (kind == MM_TRICK) return "Trick_Surf";
	return "Other";
};

float(string m, float mode) Maps_Kind =
{
	if (strlen(Trick_Pin(m))) return MM_TRICK;
	if (!strncmp(m, "bhop_", 5)) return MM_BHOP;     // the engine's own rule (P1371)
	if (mode == 1) return MM_SURF;
	if (mode == 2 || mode == 3) return MM_BHOP;
	if (mode == 9) return MM_AHOP;
	if (!mode) if (!strncmp(m, "surf_", 5)) return MM_SURF;
	return MM_OTHER;
};

// P2651: the Battle Surf and Bomb Surf lobbies keep to their mode: only the maps that play it, there.
float(string m) Maps_Battle = { return !Lobby_Active() || !cvar("sv_battle") || Battle_MapPlays(m); };

void() Maps_Build =
{
	local float i, v;
	local string m;

	if (mm_state == MM_META)
	{
		for (i = 0; i < MM_SLICE; ++i)
		{
			m = "";
			if (mm_fh >= 0) m = fgets(mm_fh);
			if (mm_fh < 0 || !m)
			{
				if (mm_fh >= 0) fclose(mm_fh);
				mm_dir = search_begin("maps/*.bsp", TRUE, TRUE);
				mm_total = mm_dir >= 0 ? search_getsize(mm_dir) : 0;
				mm_at = 0; mm_state = MM_FILES;
				return;
			}
			if (tokenize(m) < 10) continue;
			if (strcmp(argv(0), "meta")) continue;
			hash_add(mm_meta, argv(1), bound(0, stof(argv(2)), 10) * 10 + Maps_Kind(argv(1), stof(argv(9))), EV_FLOAT);
		}
		return;
	}
	if (mm_state != MM_FILES) return;
	for (i = 0; i < MM_SLICE; ++i)
	{
		if (mm_at >= mm_total)
		{
			if (mm_dir >= 0) search_end(mm_dir);
			hash_destroytab(mm_meta);
			buf_sort(mm_list, 0, FALSE);
			mm_hit = (float *)memalloc((int)(mm_count + 1) * sizeof(float));
			mm_state = mm_hit ? MM_READY : MM_IDLE;
			print(sprintf("maps: %g installed maps listed\n", mm_count));
			return;
		}
		m = search_getfilename(mm_dir, mm_at); ++mm_at;
		m = substring(m, 5, strlen(m) - 9);         // maps/ and .bsp
		if (!Lobby_MapNameOK(m)) continue;          // also a map in a subfolder
		if (hash_get(mm_have, m, 0, EV_FLOAT) != 0) continue;
		v = hash_get(mm_meta, m, 0, EV_FLOAT);
		if (!v) v = Maps_Kind(m, 0);
		if (v % 10 == MM_OTHER) if (v < 10) continue;   // no row and no known prefix: a test or game map
		if (!strcmp(substring(m, -3, 3), "_gs")) continue; // GoldSrc builds run in their own lobbies' mode
		if (!Maps_Battle(m)) continue;
		hash_add(mm_have, m, 1, EV_FLOAT);
		bufstr_add(mm_list, sprintf("%02.0f%g %s", v >= 10 ? floor(v / 10) : 99, v % 10, m), TRUE);
		++mm_count;
	}
};

float() Maps_Start =
{
	if (mm_state) return mm_state == MM_READY;
	mm_meta = hash_createtab(4096, EV_FLOAT);
	mm_have = hash_createtab(4096, EV_FLOAT);
	mm_list = buf_create();
	mm_count = 0;
	mm_fh = fopen("data/mapmeta.txt", FILE_READ);
	mm_state = MM_META;
	return FALSE;
};

float(string m) Maps_Have = { local float v; v = hash_get(mm_have, m, 0, EV_FLOAT); return v; };

float(string s) Maps_FilterOK =
{
	local float i, c;
	if (strlen(s) > 32) return FALSE;
	for (i = 0; i < strlen(s); ++i)
	{
		c = str2chr(s, i);
		if ((c < 'a' || c > 'z') && (c < '0' || c > '9') && c != '_' && c != '-') return FALSE;
	}
	return TRUE;
};

// The reply: one header, then up to seven rows. `here` (the default) is this map's own kind.
void(entity p, float page, string filter) Maps_Send =
{
	local float i, n, kind, tier, k, t, pages, word;
	local string row, m, label;

	if (!strlen(filter)) filter = "here";
	kind = tier = word = 0;
	m = infokey(world, "gamemode");
	k = Maps_Kind(mapname, m == "bhop" ? 2 : (m == "ahop" ? 9 : (m == "surf" ? 1 : 0)));
	if (filter == "here") kind = k;
	else if (filter == "surf") kind = MM_SURF;
	else if (filter == "bhop") kind = MM_BHOP;
	else if (filter == "ahop") kind = MM_AHOP;
	else if (filter == "trick" || filter == "tricks" || filter == "tricksurf") kind = MM_TRICK;
	else if (filter == "all") kind = 0;
	else if (str2chr(filter, 0) == 't' && strlen(filter) <= 3 && stof(substring(filter, 1, -1)) >= 1 && stof(substring(filter, 1, -1)) <= 10)
	{
		tier = stof(substring(filter, 1, -1));
		kind = (k == MM_TRICK || k == MM_OTHER) ? MM_SURF : k;
	}
	else word = TRUE;
	n = 0;
	for (i = 0; i < mm_count; ++i)
	{
		row = bufstr_get(mm_list, i);
		if (kind) if (stof(substring(row, 2, 1)) != kind) continue;
		if (tier) if (stof(substring(row, 0, 2)) != tier) continue;
		if (word) if (strstrofs(strtolower(substring(row, 4, -1)), filter, 0) < 0) continue;
		mm_hit[n] = i; ++n;
	}
	pages = max(1, ceil(n / MM_PAGE));
	if (!(page >= 1 && page <= pages && page == floor(page))) page = 1;
	label = word ? "Search" : (kind ? Maps_KindName(kind) : "All");
	stuffcmd(p, sprintf("wos_maplist %g %g %g %s %s %g\n", page, pages, n, filter, label, Vote_LiveBut(p)));
	for (i = (page - 1) * MM_PAGE; i < min(n, page * MM_PAGE); ++i)
	{
		row = bufstr_get(mm_list, mm_hit[i]);
		t = stof(substring(row, 0, 2)); m = substring(row, 4, -1);
		stuffcmd(p, sprintf("wos_maprow %g %g %s %s\n", i - (page - 1) * MM_PAGE, t == 99 ? 0 : t, substring(row, 2, 1), m));
	}
};

void(entity p, float page, string filter) Maps_Ask =
{
	if (Tour_Owns()) { Vote_Tell(p, "maps are the tournament's until it ends"); return; }
	if (time < p.mm_askat) return;
	p.mm_askat = time + 0.12;
	filter = strtolower(filter);
	if (!Maps_FilterOK(filter)) { Vote_Tell(p, "!maps, or !maps with surf, bhop, trick, all, t1-t10 or part of a name"); return; }
	if (Maps_Start()) { Maps_Send(p, page, filter); return; }
	if (strlen(p.mm_ask)) strunzone(p.mm_ask);
	p.mm_ask = strzone(strlen(filter) ? filter : "here"); p.mm_askpage = max(1, page);
};

// A whole name typed: the pick, or the menu searching for it. A battle lobby says why it won't.
void(entity p, string m) Maps_Full =
{
	if (Maps_Have(m) || (!Maps_Battle(m) && Vote_MapFind(m) == "")) Maps_Go(p, m);
	else stuffcmd(p, sprintf("map_menu open %s\n", m));      // the client asks back with a page
};

void() Maps_Frame =
{
	local entity p;
	if (!mm_state || mm_state == MM_READY) return;
	Maps_Build();
	if (mm_state != MM_READY) return;
	for (p = SV_PlNext(world); p; p = SV_PlNext(p))
	if (strlen(p.mm_ask))
	{
		if (p.mm_askpage) Maps_Send(p, p.mm_askpage, p.mm_ask);
		else Maps_Full(p, p.mm_ask);
		strunzone(p.mm_ask); p.mm_ask = "";
	}
};

void(entity p) Maps_Forget =
{
	if (strlen(p.mm_ask)) strunzone(p.mm_ask);
	p.mm_ask = "";
};

// The pick. `m` must be one of the names this server listed.
void(entity p, string m) Maps_Go =
{
	local float others;

	if (time < p.vote_cmdat) return;
	p.vote_cmdat = time + 1;
	if (mm_state != MM_READY || !Lobby_MapNameOK(m)) return;
	if (!Maps_Have(m))
	{
		Vote_Tell(p, Maps_Battle(m) ? "that map is not installed here" : sprintf("%s doesn't play %s -- !maps lists the maps that do", m,
			cvar("sv_battle") == 2 ? "Bomb Surf" : "Battle Surf"));
		return;
	}
	if (!strcasecmp(m, mapname)) { Vote_Tell(p, sprintf("you are on %s already", mapname)); return; }
	if (Tour_Owns()) { Vote_Tell(p, "maps are the tournament's until it ends"); return; }
	Vote_Cvars();
	others = Vote_LiveBut(p);
	if (!Lobby_Active())
	{
		if (others) if (strstrofs(infokey(p, "ip"), "LoopBack", 0) < 0)
		{
			Vote_Tell(p, "only the host changes the map in a local game");
			return;
		}
		bprint(PRINT_CHAT, sprintf("^3map:^7 changing to %s\n", m));
		localcmd(sprintf("changelevel %s\n", m));
		return;
	}
	if (!vote_on) { Vote_Tell(p, "this lobby stays on its own map -- another lobby can change"); return; }
	if (!cvar("lobby_vote")) { Vote_Tell(p, "votes are off here"); return; }
	if (!Vote_IsLive(p)) { Vote_Tell(p, "only players in the game can change the map"); return; }
	if (Vote_Changing()) { Vote_Tell(p, sprintf("%s is already on its way", Lobby_NextMap())); return; }
	if (lobby_vt_kind) { Vote_Tell(p, "a vote is running -- pick with the number keys"); return; }
	if (!others)
	{
		Vote_Decide(m);
		Vote_ForceIn(3);
		return;
	}
	if (time < vote_cool)
	{
		Vote_Tell(p, sprintf("the next map vote can start in %g seconds", ceil(vote_cool - time)));
		return;
	}
	if (strlen(vote_mapwant)) strunzone(vote_mapwant);
	vote_mapwant = strzone(m);
	Vote_Open(VOTE_MAP, p);
};

// !maps or !map, with an optional filter; a full map name goes straight to the pick.
float(entity p, string w, string tail) Maps_Say =
{
	if (w != "!maps") if (w != "!map") return FALSE;
	tail = strtolower(strtrim(tail));
	if (strstrofs(tail, " ", 0) >= 0) return FALSE;        // a sentence
	if (!Maps_FilterOK(tail)) { Maps_Ask(p, 1, "!"); return TRUE; }
	if (strstrofs(tail, "_", 0) >= 0)
	{
		if (!Maps_Start())
		{
			if (strlen(p.mm_ask)) strunzone(p.mm_ask);
			p.mm_ask = strzone(tail); p.mm_askpage = 0;    // Maps_Frame picks it when the list is in
			return TRUE;
		}
		Maps_Full(p, tail);
		return TRUE;
	}
	stuffcmd(p, sprintf("map_menu open %s\n", tail));      // the client asks back with a page
	return TRUE;
};

float(entity p, string c, float argc) Maps_Command =
{
	if (c == "maplist_page") { Maps_Ask(p, stof(argv(1)), argc >= 3 ? argv(2) : ""); return TRUE; }
	if (c == "map_pick") { if (argc == 2) Maps_Go(p, argv(1)); return TRUE; }
	return FALSE;
};
