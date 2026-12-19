// Tournament alpha: server-owned state, atomically published at tourney_end.
#define UIC_TOURNAMENT 65536
#define TOUR_PLAYERS 72
#define TOUR_MAPS 24
// tour_evtkind: which centre card cl_tourfx.qc draws.
#define TEV_ROUND    1
#define TEV_GO       2
#define TEV_TIME     3
#define TEV_RESULTS  4
#define TEV_CHAMP    5
#define TEV_ABORT    6
#define TEV_OVERTIME 7
#define TEV_LASTRUN  8
float(vector scr, string phase, float remaining) TFx_Centre; // cl_tourfx.qc (compiled later)
void(vector scr) TRace_Draw;
float() TRace_RunSeconds;
string(float seconds) Tour_Clock;
float(string who) Tour_PlayerSlot;
float tour_open, tour_stage, tour_revision, tour_stage_revision;
float tour_np, tour_nm, tour_sp, tour_sm, tour_competitors, tour_spectators;
float tour_round, tour_rounds, tour_seconds, tour_remaining, tour_clock_at;
float tour_received, tour_stage_at, tour_create_at, tour_entered, tour_next_action, tour_spec_page, tour_request_at, tour_cards_page;
string tour_id, tour_phase, tour_host, tour_me, tour_turn, tour_kind, tour_map, tour_reserve, tour_note;
string tour_header;
strbuf tour_players, tour_maps, tour_stage_players, tour_stage_maps;
float tour_page[TOUR_MAPS], tour_cell[TOUR_MAPS];
string tour_mapname[TOUR_MAPS], tour_pic[TOUR_MAPS];
float tour_hdcell[TOUR_MAPS];   // P2298: the 160x90 cell of gfx/mapthumbs/hd<N> (mapmeta's 14th/15th fields)
string tour_hdpic[TOUR_MAPS];
var filestream tour_meta = -1;
float tour_meta_rows;
float tour_create_seats, tour_create_seconds, tour_openat;
// P1649: map play order (0 = unscheduled), the leave confirmation, and the centre announcement.
float tour_mapord[TOUR_MAPS];
float tour_leaveat, tour_evtat, tour_evtfor, tour_evtkind;
string tour_evt, tour_evtsub;
float tour_lastrunfor, tour_otfor; // the clock round the last-run and buzzer cards were shown for
vector tour_evtcolour;
// Keys pressed while the panel is open; only their releases are the panel's, so a key
// held when it opened (+forward, +duck) still gets its release (as cl_report.qc's Rp_Took).
#define TOUR_KN 8
float tour_kd[TOUR_KN];
string tour_timeid, tour_timephase;
float tour_timeround, tour_start, tour_deadline, tour_sample, tour_sampleat, tour_countseen, tour_goshown, tour_overshown;
float tour_timehold; // the live deadline may still become buzzer overtime: wait for the server's line

float(string s, float limit) Tour_Token =
{
	local float i, c;
	if (s == "" || strlen(s) > limit) return FALSE;
	for (i = 0; i < strlen(s); i += 1)
	{
		c = str2chr(s, i);
		if (c >= 'a' && c <= 'z') continue;
		if (c >= 'A' && c <= 'Z') continue;
		if (c >= '0' && c <= '9') continue;
		if (c == '_' || c == '-') continue;
		return FALSE;
	}
	return TRUE;
};

string(string encoded, float limit) Tour_Text =
{
	local string s, out;
	local float i, c;
	s = uri_unescape(encoded); out = "";
	for (i = 0; i < min(strlen(s), limit); i += 1)
	{
		c = str2chr(s, i);
		if (c < 32 || c == 127) continue;
		out = strcat(out, chr2str(c));
	}
	if (out == "-") return "";
	return out;
};

float(string s) Tour_MapOK =
{
	local float i, c;
	if (!strlen(s) || strlen(s) > 64) return FALSE;
	for (i = 0; i < strlen(s); i += 1)
	{
		c = str2chr(s, i);
		if (c >= 'a' && c <= 'z') continue;
		if (c >= 'A' && c <= 'Z') continue;
		if (c >= '0' && c <= '9' && i > 0) continue;
		if (i > 0 && (c == '_' || c == '-' || c == '+' || c == '.')) continue;
		return FALSE;
	}
	return TRUE;
};

void() Tour_Close =
{
	local float i;
	for (i = 0; i < TOUR_KN; i += 1) tour_kd[i] = 0;
	tour_open = FALSE;
	UI_CursorRelease(UIC_TOURNAMENT);
	sui_reset_actions();
};

void() Tour_Clear =
{
	local float i;
	// An empty-state poll is not a user close. Keep the configuration panel
	// and its cursor claim open; otherwise an idle server shuts it every2s.
	sui_reset_actions();
	tour_stage = tour_revision = tour_np = tour_nm = tour_entered = 0;
	tour_id = tour_phase = tour_me = tour_note = "";
	tour_timeid = tour_timephase = tour_evt = "";
	tour_timeround = tour_sample = tour_countseen = tour_goshown = tour_overshown = tour_timehold = 0;
	tour_lastrunfor = tour_otfor = -1;
	tour_next_action = tour_request_at = tour_spec_page = tour_cards_page = 0;
	if (tour_meta >= 0) fclose(tour_meta);
	tour_meta = -1;
	for (i = 0; i < TOUR_MAPS; i += 1)
	{
		tour_page[i] = tour_cell[i] = -1;
		tour_pic[i] = tour_mapname[i] = "";
	}
};

void() Tour_Open =
{
	local float i;
	if (UI_CursorHeld() || rec_sb_open)
	{
		print("tournament: close the other window first\n");
		return;
	}
	tour_open = TRUE; tour_openat = cltime;
	for (i = 0; i < TOUR_KN; i += 1) tour_kd[i] = 0;
	sui_reset_actions();
	UI_CursorClaim(UIC_TOURNAMENT);
};

void() Tour_Init =
{
	local float create;
	create = cvar("cl_tourney_create");
	tour_players = buf_create(); tour_maps = buf_create();
	tour_stage_players = buf_create(); tour_stage_maps = buf_create();
	registercvar("cl_tourney_create", "0", 0); // transient menu -> connected CSQC handoff
	registercvar("hud_tourrace", "1", 0);      // the race strip (cl_tourfx.qc)
	registercvar("hud_tourrace_y", "0", 0);    // its drop from the top, a fraction of the screen
	registercvar("hud_tour_champcam", "1", CVAR_ARCHIVE);      // P2327: the champion card's camera about the winner
	registercvar("hud_tour_champcam_spin", "12", CVAR_ARCHIVE); // ... its orbit, degrees a second
	cvar_set("cl_tourney_create", create ? "1" : "0");
	registercommand("tournament");
	registercommand("tourney_begin"); registercommand("tourney_player");
	registercommand("tourney_map"); registercommand("tourney_end");
	registercommand("tourney_clear"); registercommand("tourney_notice");
	registercommand("tourney_open"); registercommand("tourney_clock");
	registercommand("ready"); registercommand("unready");
	tour_create_seats = 2; tour_create_seconds = 300;
	Tour_Clear();
};

void() Tour_Shutdown =
{
	Tour_Clear();
	cvar_set("cl_tourney_create", "0");
};

void(string action) Tour_Ask =
{
	if (action != "resync" && action != "open" && substring(action, 0, 7) != "create ")
	if (tour_id == "" || cltime - tour_received > 20)
	{ tour_note = "This view is out of date. Click Refresh first."; return; }
	if (cltime < tour_next_action) return;
	tour_next_action = cltime + 0.75;
	localcmd(strcat("cmd tour ", action, "\n"));
	tour_request_at = cltime + 8;
	tour_note = "Sent. Waiting for the server...";
};

float() Tour_ServerClock =
{
	// Render `time` is the engine's interpolated map-relative server clock.
	// Keep a relative fallback for protocols without compatible timestamps.
	if (time >= 0 && fabs(time - tour_sample) < 30) return time;
	return tour_sample + max(0, cltime - tour_sampleat);
};
string() Tour_PlayPhase =
{
	local float now;
	if (tour_timeid == "") return tour_phase;
	now = Tour_ServerClock();
	if (tour_timephase == "armed" && now < tour_start) return "countdown";
	if (tour_timephase == "armed" || tour_timephase == "live")
		return (now < tour_deadline || (tour_timephase == "live" && tour_timehold)) ? "live" : "finalizing";
	return tour_timephase;
};
float() Tour_Left =
{
	local float deadline;
	if (tour_timeid != "" && tour_deadline > 0)
	{
		deadline = tour_deadline;
		if (tour_timephase == "armed" && Tour_ServerClock() < tour_start) deadline = tour_start;
		if (tour_timephase == "finalizing") return 0;
		return max(0, deadline - Tour_ServerClock());
	}
	if (tour_timeid != "" && (tour_timeid != tour_id || tour_timephase != tour_phase)) return 0;
	return max(0, tour_remaining - (cltime - tour_clock_at));
};

// P1649: the big centre line for a phase change, read from the staged snapshot before it is swapped
// in (tour_phase is still the old phase). Nothing on the first snapshot of a match: a late joiner
// is not shown a stale GO.
void(strbuf staged) Tour_Event =
{
	local string nphase, outs, wins, name, mname;
	local float i, minplace, place;
	tokenize(tour_header);
	nphase = argv(3);
	if (tour_timeid == argv(1) && (nphase == "countdown" || nphase == "live")) return;
	if (nphase == tour_phase || (strcmp(argv(1), tour_id) && !(tour_id == "" && nphase == "loading"))) return;
	mname = uri_unescape(argv(12)); tour_evtsub = Tour_Text(argv(14), 180);
	tour_evt = sprintf("ROUND %s OF %s", argv(6), argv(7));
	minplace = 999; outs = wins = "";
	for (i = 0; i < tour_sp; i += 1)
	{
		tokenize(bufstr_get(staged, i));
		name = Tour_Text(argv(2), 32); place = stof(argv(8));
		if (argv(3) == "eliminated" && place > 0)
		{
			if (place < minplace) { minplace = place; outs = name; }
			else if (place == minplace) outs = strcat(outs, ", ", name);
		}
		if (argv(3) == "player" && place == 1) wins = strlen(wins) ? strcat(wins, ", ", name) : name;
	}
	tour_evtat = cltime; tour_evtcolour = '0.45 0.85 1'; tour_evtfor = 3; tour_evtkind = TEV_ROUND;
	if (nphase == "loading") { tour_evtsub = (mname != "-") ? mname : ""; tour_evtfor = 3.5; }
	else if (nphase == "live") { tour_evt = "GO!"; tour_evtsub = ""; tour_evtfor = 1.5; tour_evtcolour = '0.45 1 0.55'; tour_evtkind = TEV_GO; }
	else if (nphase == "results")
	{
		// The board (cl_tourfx.qc) reads the snapshot this event comes from once it is swapped in.
		tour_evt = strlen(wins) ? ((strstrofs(wins, ", ", 0) >= 0) ? "SHARED FIRST PLACE" : strcat(wins, " WINS!")) : "ROUND OVER";
		tour_evtsub = strlen(outs) ? strcat("Out: ", outs) : tour_evtsub; tour_evtfor = 8; tour_evtkind = TEV_RESULTS;
		if (strlen(wins)) tour_evtcolour = '1 0.82 0.2';
	}
	else if (nphase == "finished")
	{
		tour_evt = strlen(wins) ? ((strstrofs(wins, ", ", 0) >= 0) ? "SHARED FIRST PLACE" : strcat(wins, " WINS THE TOURNAMENT")) : "TOURNAMENT OVER";
		tour_evtsub = (strstrofs(wins, ", ", 0) >= 0) ? wins : ""; tour_evtfor = 10; tour_evtcolour = '1 0.82 0.2';
		tour_evtkind = strlen(wins) ? TEV_CHAMP : TEV_RESULTS;
	}
	else if (nphase == "aborted" || nphase == "cancelled") { tour_evt = "NO CONTEST"; tour_evtfor = 6; tour_evtcolour = '1 0.4 0.35'; tour_evtkind = TEV_ABORT; }
	else tour_evt = "";
};

float(float argc, string line) Tour_Command =
{
	local string op, tourmap, role;
	local float rev, tmp, i, keepclock;
	local string phase;
	op = argv(0);
	if (op == "ready" || op == "unready")
	{
		if (tour_phase == "loading") Tour_Ask(op);
		return (tour_id != "");
	}
	if (op == "tournament")
	{
		if (argv(1) == "status")
		{
			print(sprintf("tournament: open %g revision %.0f phase %s players %g maps %g staging %g\n", tour_open, tour_revision, tour_phase, tour_np, tour_nm, tour_stage));
			return TRUE;
		}
		if (tour_open) Tour_Close();
		else { Tour_Open(); Tour_Ask("open"); }
		return TRUE;
	}
	if (substring(op, 0, 8) != "tourney_") return FALSE;
	if (op == "tourney_clear") { Tour_Clear(); return TRUE; }
	if (op == "tourney_open") { if (!tour_open) Tour_Open(); return TRUE; }
	if (op == "tourney_notice") { tour_note = Tour_Text(argv(1), 180); tour_request_at = 0; return TRUE; }
	if (op == "tourney_clock")
	{
		if (argc == 4 && stof(argv(1)) == tour_revision && !strcmp(argv(3), tour_phase))
		{ tour_remaining = bound(0, stof(argv(2)), 900); tour_clock_at = tour_received = cltime; }
		if ((argc != 7 && argc != 8) || !Tour_Token(argv(1), 64)) return TRUE;
		tmp = stof(argv(2)); rev = stof(argv(6)); phase = argv(3);
		if (tmp < 0 || tmp > 8 || tmp != floor(tmp) || rev <= 0 || rev > 16777215 || stof(argv(4)) < 0 || stof(argv(5)) < 0) return TRUE;
		if (phase != "lobby" && phase != "draft" && phase != "loading" && phase != "countdown" && phase != "armed" &&
		    phase != "live" && phase != "finalizing" && phase != "results" && phase != "finished" && phase != "cancelled" && phase != "aborted") return TRUE;
		if (tour_timeid == argv(1) && (tmp < tour_timeround || rev < tour_sample)) return TRUE;
		if (tour_timeid != argv(1) || tmp != tour_timeround)
		{
			tour_countseen = tour_goshown = tour_overshown = 0; tour_evt = "";
			tour_lastrunfor = tour_otfor = -1;
		}
		if (!tour_countseen && (phase == "countdown" || phase == "armed"))
		{
			tour_countseen = TRUE;
			if (tour_open) Tour_Close();
		}
		tour_timeid = argv(1); tour_timephase = phase; tour_timeround = tmp;
		tour_start = stof(argv(4)); tour_deadline = stof(argv(5)); tour_sample = rev; tour_sampleat = cltime;
		tour_timehold = (argc == 8 && stof(argv(7)) == 1);
		return TRUE;
	}
	if (op == "tourney_begin")
	{
		tour_stage = FALSE;
		if (argc != 15 || strlen(line) > 1024) return TRUE;
		rev = stof(argv(2));
		if (!Tour_Token(argv(1), 64) || rev < 1 || rev > 16777215 || rev != floor(rev)) return TRUE;
		phase = argv(3);
		if (phase != "lobby" && phase != "draft" && phase != "loading" && phase != "countdown" && phase != "live" && phase != "results" && phase != "finished" && phase != "cancelled" && phase != "aborted") return TRUE;
		if (!strcmp(argv(1), tour_id) && rev < tour_revision) return TRUE;
		tour_header = line; tour_stage_revision = rev;
		tour_sp = tour_sm = tour_competitors = tour_spectators = 0;
		tour_stage = TRUE; tour_stage_at = cltime;
		return TRUE;
	}
	if (op == "tourney_player")
	{
		if (!tour_stage) return TRUE;
		role = argv(3);
		if (argc != 9 || tour_sp >= TOUR_PLAYERS || !Tour_Token(argv(1), 128) || strlen(line) > 768)
		{ tour_stage = FALSE; return TRUE; }
		if (role != "player" && role != "spectator" && role != "eliminated") { tour_stage = FALSE; return TRUE; }
		if (role != "spectator") tour_competitors += 1;
		else tour_spectators += 1;
		if (tour_competitors > 8 || tour_spectators > 64) { tour_stage = FALSE; return TRUE; }
		bufstr_set(tour_stage_players, tour_sp, line); tour_sp += 1;
		return TRUE;
	}
	if (op == "tourney_map")
	{
		if (!tour_stage) return TRUE;
		tourmap = uri_unescape(argv(1));
		if ((argc != 4 && argc != 5) || tour_sm >= TOUR_MAPS || !Tour_MapOK(tourmap) || strlen(line) > 256)
		{ tour_stage = FALSE; return TRUE; }
		bufstr_set(tour_stage_maps, tour_sm, line); tour_sm += 1;
		return TRUE;
	}
	if (op == "tourney_end")
	{
		if (!tour_stage || argc != 2 || stof(argv(1)) != tour_stage_revision) return TRUE;
		Tour_Event(tour_stage_players);
		tokenize(tour_header);
		keepclock = (!strcmp(tour_id, argv(1)) && !strcmp(tour_phase, argv(3)) && tour_round == stof(argv(6)));
		if (strcmp(tour_id, argv(1))) tour_entered = 0;
		// The countdown hands the controls back: an open panel sends empty moves (F6 reopens it).
		if (tour_timeid != argv(1) && tour_open && argv(3) == "countdown" && tour_phase != "countdown") Tour_Close();
		tour_id = argv(1); tour_revision = tour_stage_revision;
		tour_phase = argv(3); tour_host = argv(4); tour_me = argv(5);
		tour_round = stof(argv(6)); tour_rounds = stof(argv(7)); tour_seconds = stof(argv(8));
		if (!keepclock) { tour_remaining = bound(0, stof(argv(9)), 900); tour_clock_at = cltime; }
		tour_turn = argv(10); tour_kind = argv(11); tour_map = argv(12); tour_reserve = argv(13);
		tour_note = Tour_Text(argv(14), 180);
		tmp = tour_players; tour_players = tour_stage_players; tour_stage_players = tmp;
		tmp = tour_maps; tour_maps = tour_stage_maps; tour_stage_maps = tmp;
		tour_np = tour_sp; tour_nm = tour_sm; tour_stage = FALSE; tour_received = cltime; tour_request_at = 0;
		for (i = 0; i < tour_nm; i += 1)
		{
			tour_mapord[i] = (tokenize(bufstr_get(tour_maps, i)) == 5) ? bound(0, stof(argv(4)), TOUR_MAPS) : 0;
			tour_mapname[i] = uri_unescape(argv(1)); tour_pic[i] = tour_hdpic[i] = "";
			tour_page[i] = tour_cell[i] = -1;
		}
		if (tour_meta >= 0) fclose(tour_meta);
		tour_meta = fopen("data/mapmeta.txt", FILE_READ); tour_meta_rows = 0;
		return TRUE;
	}
	return TRUE;
};

// Called outside draw: bounded atlas lookup/precache, never an asset load in a button renderer.
void() Tour_Frame =
{
	local float n, i, page, cell, nf, hdp, hdc;
	local string ln, who;
	if (tour_countseen && !tour_goshown && Tour_PlayPhase() == "live")
	{
		tour_goshown = TRUE;
		if (tour_open) Tour_Close(); // also free input if F6 was reopened during the countdown
		if (Tour_ServerClock() < tour_start + 1.5)
		{
			tour_evt = "GO!"; tour_evtsub = ""; tour_evtat = cltime; tour_evtkind = TEV_GO;
			tour_evtfor = bound(0, tour_start + 1.5 - Tour_ServerClock(), 1.5);
			tour_evtcolour = '0.45 1 0.55';
		}
	}
	if (!tour_overshown && Tour_PlayPhase() == "finalizing")
	{
		tour_overshown = TRUE;
		tour_evt = "TIME!"; tour_evtsub = "Confirming results";
		tour_evtat = cltime; tour_evtfor = 2.2; tour_evtcolour = '1 0.45 0.3'; tour_evtkind = TEV_TIME;
	}
	if (Tour_PlayPhase() == "live" && tour_timeid != "")
	{
		if (serverkey("tournament_overtime") == "1" && tour_otfor != tour_timeround)
		{
			tour_otfor = tour_timeround;
			tour_evt = "BUZZER BEATER"; tour_evtsub = "Runs that can still change the result get to finish";
			tour_evtat = cltime; tour_evtfor = 3; tour_evtcolour = '1 0.78 0.25'; tour_evtkind = TEV_OVERTIME;
		}
		n = TRace_RunSeconds(); i = Tour_Left();
		// Once a round, when the clock reaches the time a full run takes (your best, else the map's best replay).
		if (n > 0 && i > 0 && i <= n && tour_lastrunfor != tour_timeround && serverkey("tournament_overtime") != "1"
		    && Tour_ServerClock() - tour_start > 5)
		{
			tour_lastrunfor = tour_timeround;
			tour_evt = "LAST RUN";
			tour_evtsub = tour_timehold ? sprintf("A full run takes about %s. Start before the clock hits 0:00 and it still counts.", Tour_Clock(n))
				: sprintf("A full run takes about %s. Start now to finish in time.", Tour_Clock(n));
			tour_evtat = cltime; tour_evtfor = 3.5; tour_evtcolour = '1 0.78 0.25'; tour_evtkind = TEV_LASTRUN;
		}
	}
	if (tour_request_at && cltime > tour_request_at)
	{ tour_request_at = 0; tour_note = "The server did not answer. Click Refresh."; }
	if (tour_stage && cltime - tour_stage_at > 15) { tour_stage = FALSE; tour_note = "Could not load the tournament state. Click Refresh."; }
	if (cvar("cl_tourney_create") != 0)
	{
		if (!tour_create_at) tour_create_at = gettime(0) + 30;
		if (cvar("cl_tourney_create_until") > 0) tour_create_at = min(tour_create_at, cvar("cl_tourney_create_until"));
		who = getplayerkeyvalue(player_localnum, "*ahash");
		if (gettime(0) > tour_create_at)
		{
			cvar_set("cl_tourney_create", "0"); tour_create_at = 0;
			tour_note = "Create handoff expired. Link your account, then open Tournament to create.";
			print(strcat("tournament: ", tour_note, "\n"));
		}
		else if (who != "")
		{
			cvar_set("cl_tourney_create", "0"); tour_create_at = 0;
			// Open configuration; don't race social-token issuance with an automatic mutation.
			if (!tour_open) Tour_Open();
			tour_note = "Choose seats and round time, then click Create.";
		}
	}
	if (tour_id != "" && !tour_entered && tour_me != "-" && tour_me != "")
	if (getplayerkeyvalue(player_localnum, "*ahash") != "")
	{
		tour_entered = TRUE;
		localcmd("cmd tour enter\n");
	}
	if (tour_meta < 0) return;
	for (n = 0; n < 64; n += 1)
	{
		ln = fgets(tour_meta); tour_meta_rows += 1;
		if (ln == __NULL__) { fclose(tour_meta); tour_meta = -1; return; }
		if (tour_meta_rows > 12000) { fclose(tour_meta); tour_meta = -1; return; }
		nf = tokenize(ln);
		if (nf < 8) continue;
		if (argv(0) != "meta") continue;
		page = MilkSky_Index(argv(6)); cell = MilkSky_Index(argv(7));
		if (page < 0 || page > 128 || cell < 0 || cell >= 448) continue;
		hdp = hdc = -1;
		if (nf >= 15 && argv(13) != "-" && argv(14) != "-")
		{
			hdp = stof(argv(13)); hdc = stof(argv(14));
			if (hdp < 0 || hdp > 64 || hdp != floor(hdp) || hdc < 0 || hdc >= 252 || hdc != floor(hdc)) hdp = hdc = -1;
		}
		for (i = 0; i < tour_nm; i += 1)
		if (!strcmp(argv(1), tour_mapname[i]))
		{
			tour_page[i] = page; tour_cell[i] = cell;
			tour_pic[i] = precache_pic(strcat("gfx/mapthumbs/atlas", ftos(page)));
			if (hdp >= 0) { tour_hdcell[i] = hdc; tour_hdpic[i] = precache_pic(strcat("gfx/mapthumbs/hd", ftos(hdp))); }
		}
	}
};

float(float key, float down) Tour_Took =
{
	local float i, f;
	f = -1;
	for (i = 0; i < TOUR_KN; i += 1)
	{
		if (key && tour_kd[i] == key) { if (!down) tour_kd[i] = 0; return TRUE; }
		if (!tour_kd[i]) f = i;
	}
	if (down && key && f >= 0) tour_kd[f] = key;
	return FALSE;
};

float(float evtype, float x, float y, float devid) Tour_Input =
{
	if (!tour_open) return FALSE;
	if (evtype == IE_KEYUP)
	{
		sui_input_event(evtype, x, y, devid); // SUI's confirm keys (Enter, pad A) and modifiers
		return Tour_Took(x, FALSE);
	}
	if (evtype == IE_KEYDOWN)
	{
		if (getkeybind(x) == "toggleconsole") { Tour_Close(); return FALSE; }
		// An OS repeat is not a press (cl_chat.qc's chat_rep): a key held into the panel keeps its release.
		if (chat_rep) return TRUE;
		Tour_Took(x, TRUE);
		// Esc, F6 during a match (Tour_Key), or the key bound to `tournament` closes it again.
		if (x == K_ESCAPE || ((getkeybind(x) == "tournament" || (x == K_F6 && (tour_id != "" || serverkey("tournament") != ""))) && cltime - tour_openat > 0.3)) { Tour_Close(); return TRUE; }
		sui_input_event(evtype, x, y, devid);
		return TRUE;
	}
	if (evtype == IE_MOUSEABS || evtype == IE_MOUSEDELTA)
	{
		sui_input_event(evtype, x, y, devid);
		return TRUE;
	}
	return FALSE;
};

// ---------------------------------------------------------------------------
//  F6 panel, in the main-menu lobby's style: native text, panels, seat colours.
// ---------------------------------------------------------------------------
vector(float seat) Tour_SeatColour =
{
	if (seat == 0) return SUI_THEME_ACCENT;
	if (seat == 1) return SUI_THEME_BAD;
	if (seat == 2) return SUI_THEME_GOOD;
	if (seat == 3) return SUI_THEME_WARN;
	if (seat == 4) return SUI_THEME_ACCENT2;
	if (seat == 5) return SUI_THEME_INFO;
	if (seat == 6) return SUI_THEME_FOCUS;
	return SUI_THEME_DIM;
};

// Text fitted into a box (cut at a character boundary), centred on the caps;
// align 0 left, 1 centre, 2 right; face 1 = the display font.
void(vector pos, vector size, string text, float want, vector colour, float align = 0, float face = 0) Tour_Place =
{
	local float previous, legacy, w, lo, hi, mid, x;
	local vector glyph;
	if (text == "" || size_x <= 0) return;
	previous = ui_font_cur;
	Font_Set(face ? ui_font_display : ui_font_ui);
	legacy = drawfont; drawfont = Font_NativeSlot(legacy);
	glyph = sui_native_text_size(want);
	w = stringwidth(text, TRUE, glyph);
	if (w > size_x)
	{
		lo = 0; hi = strlen(text);
		while (lo < hi)
		{
			mid = ceil((lo + hi) / 2);
			if (stringwidth(strcat(substring(text, 0, UI_CharBytes(text, mid)), "..."), TRUE, glyph) <= size_x) lo = mid;
			else hi = mid - 1;
		}
		text = strcat(substring(text, 0, UI_CharBytes(text, lo)), "...");
		w = stringwidth(text, TRUE, glyph);
	}
	drawfont = legacy;
	x = pos_x;
	if (align == 1) x = pos_x + floor((size_x - w) / 2);
	if (align == 2) x = pos_x + size_x - w;
	sui_native_text([x, pos_y + (size_y - glyph_y) / 2 + FONT_CAPDROP * glyph_y], text, want, colour, 1);
	Font_Set(previous);
};

float(vector pos, string text, vector colour, float right = FALSE) Tour_Pill =
{
	local float previous, legacy, w;
	previous = ui_font_cur; Font_Set(ui_font_ui);
	legacy = drawfont; drawfont = Font_NativeSlot(legacy);
	w = ceil(stringwidth(text, TRUE, sui_native_text_size(12))) + 16;
	drawfont = legacy; Font_Set(previous);
	if (right) pos_x -= w;
	sui_style_box(pos, [w, 20], 10, SUI_THEME_PANEL * 0.7 + colour * 0.2, SUI_THEME_PANEL * 0.4 + colour * 0.6, 1);
	Tour_Place(pos, [w, 20], text, 12, colour, 1);
	return w;
};

// style: 0 plain, 1 go, 2 danger. Acting buttons need a fresh snapshot.
float(string id, vector pos, vector size, string label, float style, float enabled) Tour_Btn =
{
	if (id != "tour_close" && id != "tour_refresh" && id != "tour_maps_prev" && id != "tour_maps_next"
		&& id != "tour_create_seats" && id != "tour_create_time" && id != "tour_create" && id != "tour_spec_next")
		enabled = (enabled && tour_id != "" && cltime - tour_received <= 20);
	return UK_ButtonEx(id, pos, size, label, 16, style, enabled, FALSE);    // P1900: the kit's action box
};

// The cached atlas cell, or the map's name as a title card. P2298: the 160x90 HD cell where the install has its page
// (1920x2016, 12 cells of 160x96 a row), not the 128x72 one.
void(vector pos, vector size, float i) Tour_Thumb =
{
	local float cell;
	local vector uv;
	if (i >= 0 && tour_hdpic[i] != "" && drawgetimagesize(tour_hdpic[i]) == '1920 2016 0')
	{
		cell = tour_hdcell[i]; uv = [(cell % 12) * 160 / 1920, floor(cell / 12) * 96 / 2016];
		sui_subpic(pos, size, tour_hdpic[i], uv, [160 / 1920, 90 / 2016], '1 1 1', 1, 0);
	}
	else if (i >= 0 && tour_pic[i] != "" && iscachedpic(tour_pic[i]))
	{
		cell = tour_cell[i]; uv = [(cell % 16) * 128 / 2048, floor(cell / 16) * 72 / 2048];
		sui_subpic(pos, size, tour_pic[i], uv, '0.0625 0.03515625 0', '1 1 1', 1, 0);
	}
	else
	{
		sui_fill(pos, size, '0.05 0.05 0.07', 1, 0);
		if (i >= 0 && size_y >= 36) Tour_Place(pos + '8 0 0', size - '16 0 0', tour_mapname[i], (size_y >= 80) ? 32 : 24, SUI_THEME_EDGE_HI, 1, 1);
	}
	sui_border_box(pos, size, 1, SUI_THEME_EDGE, 1, 0);
};

string(float seconds) Tour_Clock =
{
	local float m, sec;
	seconds = max(0, ceil(seconds)); m = floor(seconds / 60); sec = seconds - m * 60;
	return strcat(ftos(m), (sec < 10) ? ":0" : ":", ftos(sec));
};

// P2298: a competitor's ready flag. Warmup readiness is the player's *tqready (sv Tour_WarmReady); the host-start ready
// check is surfd's, the row's argv(4). Tokenizes nothing, so a caller's row stays read.
float(string who, float surfdready) Tour_IsReady =
{
	local float slot;
	if (serverkey("tournament_warmup") != "1") return surfdready;
	slot = Tour_PlayerSlot(who);
	return (slot >= 0 && !strcmp(getplayerkeyvalue(slot, "*tqready"), "1"));
};

float tour_order[TOUR_PLAYERS], tour_seat[TOUR_PLAYERS], tour_maporder[TOUR_MAPS];
string tour_besttext[TOUR_PLAYERS];

void(vector scr) Tour_Draw =
{
	local vector p, size, at, colour;
	local float i, j, k, y, host, accepted, ready, remaining, risk, worst, dnfs, seconds, can, ties, myplayer, rdy;
	local float n, seat, rh, lw, bh, top, cards, first, cw, chh, x, bw, spec, rows, mine, place, best, bt;
	local string who, name, role, status, line, phase;
	if (!tour_open) return;
	if (UI_CursorHeld() != UIC_TOURNAMENT || rec_sb_open) { Tour_Close(); return; }
	Font_Set(ui_font_ui);
	// The body grows with the roster and the map list, within the screen.
	n = 0;
	for (i = 0; i < tour_np; i += 1) { tokenize(bufstr_get(tour_players, i)); if (argv(3) != "spectator") n += 1; }
	bh = bound(220, 46 + max(n * 58, min(tour_nm, 10) * 50) + 8, 560);
	size = [min(1120, scr_x - 32), min(scr_y - 32, 172 + bh + 74)];
	p = [floor((scr_x - size_x) * 0.5), floor((scr_y - size_y) * 0.5)];
	sui_begin(scr_x, scr_y);
	sui_fill('0 0 0', scr, '0 0 0', 0.35, 0);
	sui_style_panel(p, size, 12, 1);
	Tour_Place(p + '20 10 0', [size_x - 300, 44], (serverkey("tournament_test") == "1") ? "Tournament  (local test)" : "Tournament", 32, SUI_THEME_TEXT, 0, 1);
	if (Tour_Btn("tour_close", p + [size_x - 132, 14], '116 34 0', "Close (Esc)", 0, TRUE)) Tour_Close();
	if (Tour_Btn("tour_refresh", p + [size_x - 244, 14], '104 34 0', "Refresh", 0, TRUE)) Tour_Ask("resync");
	if (size_x < 600 || size_y < 440)
	{
		Tour_Place(p + '20 70 0', [size_x - 40, 22], "The tournament panel needs a window of at least 640 x 480.", 16, SUI_THEME_WARN);
		sui_end(); Font_Reset(); return;
	}
	if (tour_id == "")
	{
		// The old connected create flow; the main menu's Tournaments page is the usual way in.
		Tour_Place(p + '20 70 0', [size_x - 40, 26], "Create a tournament on this server", 20, SUI_THEME_TEXT);
		Tour_Place(p + '20 100 0', [size_x - 40, 20], "Most players start from the main menu's Tournaments page instead.", 12, SUI_THEME_DIM);
		if (Tour_Btn("tour_create_seats", p + '20 132 0', '160 36 0', sprintf("Seats: %g", tour_create_seats), 0, TRUE))
			tour_create_seats = (tour_create_seats >= 8) ? 2 : tour_create_seats + 1;
		if (Tour_Btn("tour_create_time", p + '192 132 0', '170 36 0', sprintf("Round: %s", Tour_Clock(tour_create_seconds)), 0, TRUE))
		{
			if (tour_create_seconds < 300) tour_create_seconds += 60;
			else if (tour_create_seconds == 300) tour_create_seconds = 600;
			else if (tour_create_seconds == 600) tour_create_seconds = 900;
			else tour_create_seconds = 60;
		}
		if (Tour_Btn("tour_create", p + '374 132 0', '150 36 0', "Create", 1, (getplayerkeyvalue(player_localnum, "*ahash") != "" && !tour_request_at)))
			Tour_Ask(sprintf("create %g %g", tour_create_seats, tour_create_seconds));
		if (getplayerkeyvalue(player_localnum, "*ahash") == "")
			Tour_Place(p + '20 182 0', [size_x - 40, 20], "Waiting for a verified linked account before creating.", 12, SUI_THEME_WARN);
		Tour_Place(p + [20, size_y - 40], [size_x - 40, 20], tour_note, 12, SUI_THEME_WARN);
		sui_end(); Font_Reset(); return;
	}

	// --- who stands where: competitors fastest first, DNF next, eliminated by place
	host = (tour_me != "-" && tour_me != "" && !strcmp(tour_me, tour_host));
	accepted = ready = myplayer = 0; dnfs = ties = 0; worst = -1; risk = -1; n = 0; spec = 0; seat = 0;
	for (i = 0; i < tour_np; i += 1)
	{
		tokenize(bufstr_get(tour_players, i));
		if (!strcmp(argv(1), tour_me)) { accepted = stof(argv(5)); ready = stof(argv(4)); myplayer = (argv(3) == "player"); }
		if (argv(3) == "spectator") { spec += 1; continue; }
		tour_seat[i] = seat; seat += 1;
		tour_besttext[i] = "DNF";
		// P1649: the snapshot's tickrate is ticks per second; Time_TickString wants seconds per tick.
		if (stof(argv(6)) > 0 && stof(argv(7)) > 0) tour_besttext[i] = Time_TickString(stof(argv(6)), 1 / stof(argv(7)));
		tour_order[n] = i; n += 1;
		if (argv(3) != "player") continue;
		seconds = stof(argv(6));
		if (seconds <= 0) { dnfs += 1; risk = i; }
		else if (stof(argv(7)) > 0 && !dnfs)
		{
			seconds /= stof(argv(7));
			if (seconds == worst) ties += 1;
			if (seconds > worst) { worst = seconds; risk = i; ties = 0; }
		}
	}
	if (dnfs > 1 || (!dnfs && ties)) risk = -1;
	for (j = 1; j < n; j += 1)
		for (k = j; k > 0; k -= 1)
		{
			// Rank key: playing with a time < playing DNF < eliminated (by place).
			tokenize(bufstr_get(tour_players, tour_order[k]));
			best = (argv(3) == "eliminated") ? 3000000 + stof(argv(8)) : ((stof(argv(6)) > 0 && stof(argv(7)) > 0) ? stof(argv(6)) / stof(argv(7)) : 2000000);
			tokenize(bufstr_get(tour_players, tour_order[k - 1]));
			bt = (argv(3) == "eliminated") ? 3000000 + stof(argv(8)) : ((stof(argv(6)) > 0 && stof(argv(7)) > 0) ? stof(argv(6)) / stof(argv(7)) : 2000000);
			if (best >= bt) break;
			i = tour_order[k]; tour_order[k] = tour_order[k - 1]; tour_order[k - 1] = i;
		}

	// --- hero: phase, round, map, clock
	phase = Tour_PlayPhase();
	remaining = Tour_Left();
	colour = SUI_THEME_DIM; line = strtoupper(phase);
	if (phase == "live")
	{
		colour = SUI_THEME_GOOD; line = "LIVE";
		if (serverkey("tournament_overtime") == "1") { colour = SUI_THEME_WARN; line = "OVERTIME"; }
	}
	if (phase == "countdown") { colour = SUI_THEME_FOCUS; line = "GET READY"; }
	if (phase == "loading") { colour = SUI_THEME_WARN; line = "READY CHECK"; }
	if (phase == "results") { colour = SUI_THEME_INFO; line = "ROUND RESULTS"; }
	if (phase == "finished") { colour = SUI_THEME_ACCENT2; line = "FINISHED"; }
	if (phase == "draft") { colour = SUI_THEME_INFO; line = "MAP DRAFT"; }
	if (phase == "lobby") { colour = SUI_THEME_ACCENT; line = "LOBBY"; }
	at = p + '20 62 0';
	sui_style_box(at, [size_x - 40, 96], 10, SUI_THEME_CHIP, SUI_THEME_EDGE, 1);
	x = 16;
	for (i = 0; i < tour_nm; i += 1)
		if (tour_mapname[i] == tour_map) break;
	if (tour_map != "" && tour_map != "-")
	{
		Tour_Thumb(at + '10 10 0', '135 76 0', (i < tour_nm) ? i : -1);
		x = 160;
	}
	Tour_Pill(at + [x, 14], line, colour);
	Tour_Place(at + [x, 36], [size_x - 40 - x - 220, 36], (tour_map != "" && tour_map != "-") ? tour_map : "No map yet", 32, SUI_THEME_TEXT, 0, 1);
	Tour_Place(at + [x, 70], [size_x - 40 - x - 220, 18], (tour_rounds > 0) ? sprintf("Round %g of %g  |  %s per round", tour_round, tour_rounds, Tour_Clock(tour_seconds)) : sprintf("%s per round", Tour_Clock(tour_seconds)), 12, SUI_THEME_DIM);
	if (phase == "live" || phase == "countdown")
		Tour_Place(at + [size_x - 40 - 216, 8], '200 80 0', Tour_Clock(remaining), 64, (remaining <= 30) ? SUI_THEME_BAD : SUI_THEME_TEXT, 2, 1);
	else if (phase == "loading")
	{
		if (serverkey("tournament_warmup") == "1" && serverkey("tournament_auto") != "0")
			Tour_Place(at + [size_x - 40 - 216, 8], '200 80 0', "Warmup: /ready or /unready", 16, SUI_THEME_DIM, 2);
		else Tour_Place(at + [size_x - 40 - 216, 8], '200 80 0', myplayer ? (ready ? "You are ready" : ((serverkey("tournament_auto") == "0") ? "Click Ready on map" : "Waiting for warmup")) : "Players are loading", 16, SUI_THEME_DIM, 2);
	}
	else if (phase == "finalizing")
		Tour_Place(at + [size_x - 40 - 216, 8], '200 80 0', "Round over. Confirming results", 16, SUI_THEME_DIM, 2);
	else if (phase == "results" || phase == "finished" || phase == "aborted" || phase == "cancelled")
		Tour_Place(at + [size_x - 40 - 216, 8], '200 80 0', sprintf((phase == "results") ? "Next round in %s" : "Back to normal play in %s", Tour_Clock(remaining)), 16, SUI_THEME_DIM, 2);

	// --- body: standings left, maps right
	top = 172; bh = size_y - top - 74; // clamped to the screen above
	lw = floor((size_x - 52) * 0.5);
	at = p + [20, top];
	sui_style_box(at, [lw, bh], 10, SUI_THEME_WELL, SUI_THEME_EDGE, 1);
	Tour_Place(at + '14 8 0', [lw - 28, 26], "standings", 20, SUI_THEME_ACCENT);
	Tour_Place(at + [lw - 200, 8], '186 26 0', spec ? sprintf("%g watching", spec) : "", 12, SUI_THEME_DIM, 2);
	rh = bound(40, floor((bh - 46) / max(1, n)) - 6, 52); y = 42;
	for (j = 0; j < n; j += 1)
	{
		if (y + rh > bh - 4) break;
		i = tour_order[j];
		tokenize(bufstr_get(tour_players, i));
		who = argv(1); name = Tour_Text(argv(2), 48); role = argv(3); mine = !strcmp(who, tour_me);
		place = stof(argv(8));
		// The tab menu's plate (cl_players.qc Players_Plate): the player's own colour on a pill, picture, time right.
		seat = Tour_PlayerSlot(who);
		colour = (seat >= 0) ? Players_RGB(seat) : Tour_SeatColour(tour_seat[i]);
		Players_Plate(at + [10, y], [lw - 20, rh], mine, FALSE);
		Tour_Place(at + [18, y], [28, rh], (role == "eliminated" && place > 0) ? sprintf("#%g", place) : ftos(j + 1), 16, (role == "eliminated") ? SUI_THEME_MUTED : SUI_THEME_DIM, 1);
		_sui_round_draw(at + [48, y + 4], [rh - 8, rh - 8], (rh - 8) * 0.22, colour, (role == "eliminated") ? 0.4 : 1);
		Profile_Face(at + [50, y + 6], rh - 12, who, who != "", name);
		tokenize(bufstr_get(tour_players, i)); // the pills below read this row's fields again
		rdy = Tour_IsReady(who, stof(argv(4)));
		x = 50 + rh - 4;
		Tour_Place(at + [x, y + 3], [lw - x - 190, 22], strcat(name, mine ? " (you)" : ""), 16, (role == "eliminated") ? SUI_THEME_MUTED : colour);
		if (!strcmp(who, tour_host)) x += Tour_Pill(at + [x, y + rh - 23], "HOST", SUI_THEME_ACCENT2) + 6;
		if (role == "player" && place == 1) Tour_Pill(at + [x, y + rh - 23], "WINNER", SUI_THEME_GOOD);
		else if (role == "eliminated") Tour_Pill(at + [x, y + rh - 23], "ELIMINATED", SUI_THEME_MUTED);
		else if (i == risk && phase == "live") Tour_Pill(at + [x, y + rh - 23], "AT RISK", SUI_THEME_BAD);
		else if (phase == "loading" || phase == "lobby") Tour_Pill(at + [x, y + rh - 23], rdy ? "READY" : (phase == "lobby" ? (stof(argv(5)) ? "ACCEPTED" : "SEAT OFFERED") : "NOT READY"), rdy ? SUI_THEME_GOOD : SUI_THEME_MUTED);
		Tour_Place(at + [lw - 170, y], [146, rh], tour_besttext[i], 20, (tour_besttext[i] == "DNF") ? SUI_THEME_MUTED : SUI_THEME_TEXT, 2);
		if (host && phase == "lobby")
		if (Tour_Btn(strcat("tour_seat", ftos(i)), at + [lw - 120, y + floor((rh - 30) / 2)], '96 30 0', "Unseat", 0, TRUE)) Tour_Ask(strcat("seat ", who));
		y += rh + 6;
	}

	at = p + [32 + lw, top]; cw = size_x - 52 - lw;
	can = (phase == "draft" && !strcmp(tour_me, tour_turn) && tour_me != "-" && !tour_request_at &&
	       cltime - tour_received <= 20 && (tour_kind == "ban" || tour_kind == "pick"));
	if (can)
	{
		_action_elements_index = 0;
		sui_fill('0 0 0', scr, '0 0 0', 0.82, 0);
		cw = min(680, size_x - 40);
		at = [floor((scr_x - cw) * 0.5), p_y + 20]; bh = size_y - 40;
	}
	sui_style_box(at, [cw, bh], 10, SUI_THEME_WELL, SUI_THEME_EDGE, 1);
	if (phase == "draft") line = can ? sprintf("your turn: %s a map", tour_kind) : "map draft";
	else line = "maps";
	Tour_Place(at + '14 8 0', [cw - 28, 26], line, 20, can ? SUI_THEME_FOCUS : SUI_THEME_ACCENT);
	// One row per map, in play order: the current map, the picks by round (P1649: the server sends each
	// map's round), the reserve, played ones, the ones nobody picked, and the bans.
	for (i = 0; i < tour_nm; i += 1) tour_maporder[i] = i;
	for (j = 1; j < tour_nm; j += 1)
		for (k = j; k > 0; k -= 1)
		{
			tokenize(bufstr_get(tour_maps, tour_maporder[k])); status = argv(2);
			best = (tour_mapname[tour_maporder[k]] == tour_map) ? 0 : ((status == "picked") ? 1 + tour_mapord[tour_maporder[k]] / 100 : ((status == "reserve") ? 2 : ((status == "played") ? 3 : ((status == "pool") ? 4 : 5))));
			tokenize(bufstr_get(tour_maps, tour_maporder[k - 1])); status = argv(2);
			bt = (tour_mapname[tour_maporder[k - 1]] == tour_map) ? 0 : ((status == "picked") ? 1 + tour_mapord[tour_maporder[k - 1]] / 100 : ((status == "reserve") ? 2 : ((status == "played") ? 3 : ((status == "pool") ? 4 : 5))));
			if (best >= bt) break;
			i = tour_maporder[k]; tour_maporder[k] = tour_maporder[k - 1]; tour_maporder[k - 1] = i;
		}
	chh = can ? 84 : 44;                // P2298: your turn shows each map's picture at about its cell's size
	rows = max(1, floor((bh - 46 - ((tour_nm * (chh + 6) > bh - 46) ? 36 : 0)) / (chh + 6)));
	cards = rows;
	if (tour_cards_page * cards >= tour_nm) tour_cards_page = 0;
	first = tour_cards_page * cards;
	for (k = first; k < min(tour_nm, first + cards); k += 1)
	{
		i = tour_maporder[k];
		tokenize(bufstr_get(tour_maps, i)); status = argv(2);
		y = 42 + (k - first) * (chh + 6);
		line = "NOT PICKED"; colour = SUI_THEME_MUTED;
		if (status == "picked") { line = (tour_mapord[i] > 0) ? sprintf("ROUND %g", tour_mapord[i]) : "UP NEXT"; colour = SUI_THEME_GOOD; }
		if (status == "picked" && tour_mapord[i] == tour_round + 1) line = "UP NEXT";
		if (status == "played") { line = "PLAYED"; colour = SUI_THEME_DIM; }
		if (status == "reserve") { line = "RESERVE"; colour = SUI_THEME_INFO; }
		if (status == "banned") { line = "BANNED"; colour = SUI_THEME_BAD; }
		if (tour_mapname[i] == tour_map) { line = "NOW"; colour = SUI_THEME_ACCENT; }
		if (phase == "draft" && status == "pool") { line = "OPEN"; colour = SUI_THEME_DIM; }
		if (phase == "draft" && status == "picked") line = "PICKED";
		sui_style_box(at + [10, y], [cw - 20, chh], 8, SUI_THEME_CHIP, (line == "NOW") ? SUI_THEME_ACCENT : SUI_THEME_EDGE, (status == "banned") ? 0.55 : 1);
		Tour_Thumb(at + [16, y + 4], [floor((chh - 8) * 16 / 9), chh - 8], i);
		x = 28 + floor((chh - 8) * 16 / 9);
		Tour_Place(at + [x, y], [cw - x - 130, chh], tour_mapname[i], 16, (status == "banned") ? SUI_THEME_MUTED : SUI_THEME_TEXT);
		if (can && status == "pool")
		{
			if (Tour_Btn(strcat("tour_map", ftos(i)), at + [cw - 108, y + floor((chh - 30) / 2)], '88 30 0', tour_kind, (tour_kind == "ban") ? 2 : 1, TRUE))
				Tour_Ask(strcat(tour_kind, " ", tour_mapname[i]));
		}
		else
		{
			Tour_Pill(at + [cw - 20, y + floor((chh - 20) / 2)], line, colour, TRUE);
			if (can) sui_fill(at + [10, y], [cw - 20, chh], '0 0 0', 0.42, 0);
		}
	}
	if (tour_nm > cards)
	{
		if (Tour_Btn("tour_maps_prev", at + [10, bh - 36], '96 28 0', "Previous", 0, tour_cards_page > 0)) tour_cards_page -= 1;
		if (Tour_Btn("tour_maps_next", at + [114, bh - 36], '80 28 0', "Next", 0, (tour_cards_page + 1) * cards < tour_nm)) tour_cards_page += 1;
	}

	if (can) { sui_end(); Font_Reset(); return; }

	// --- actions: leave/cancel left, the phase's own button(s) right
	y = p_y + size_y - 60; bw = 170;
	// P1649: one stray click used to end the match for everyone; leaving takes a second click.
	if (Tour_Btn("tour_leave", [p_x + 20, y], '140 40 0', (cltime < tour_leaveat) ? "Click again" : "Leave event", (cltime < tour_leaveat) ? 2 : 0, tour_id != ""))
	{
		if (cltime < tour_leaveat) { tour_leaveat = 0; Tour_Ask("leave"); }
		else
		{
			tour_leaveat = cltime + 4;
			tour_note = myplayer ? "Leaving drops you out of the tournament. Click again to leave." : "Click again to leave.";
		}
	}
	if (host && (phase == "lobby" || phase == "draft"))
	if (Tour_Btn("tour_cancel", [p_x + 172, y], '120 40 0', "Cancel", 2, TRUE)) Tour_Ask("cancel");
	x = p_x + size_x - 20;
	if (host && phase == "results") { x -= bw; if (Tour_Btn("tour_next", [x, y], [bw, 40], "Next round", 1, TRUE)) Tour_Ask("next"); x -= 10; }
	if (host && phase == "loading" && (serverkey("tournament_warmup") != "1" || serverkey("tournament_auto") == "0")) { x -= bw; if (Tour_Btn("tour_start", [x, y], [bw, 40], "Start round", 1, TRUE)) Tour_Ask("start"); x -= 10; }
	if (myplayer && phase == "loading")
	{
		x -= bw;
		if (serverkey("tournament_warmup") == "1" && serverkey("tournament_auto") != "0")
		{
			ready = (getplayerkeyvalue(player_localnum, "*tqready") == "1");
			if (!ready) UK_CallGlow([x, y], [bw, 40], UK_StyleTint(UK_GO));      // P2477
			if (Tour_Btn("tour_ready", [x, y], [bw, 40], ready ? "Unready" : "Ready", !ready, TRUE))
				Tour_Ask(ready ? "unready" : "ready");
		}
		else
		{
			if (!ready && !strcmp(tour_map, serverkey("map"))) UK_CallGlow([x, y], [bw, 40], UK_StyleTint(UK_GO));
			if (Tour_Btn("tour_ready", [x, y], [bw, 40], ready ? "Ready" : "Ready on map", ready ? 0 : 1, !strcmp(tour_map, serverkey("map"))))
				Tour_Ask("ready");
		}
		x -= 10;
	}
	if (myplayer && phase == "live" && serverkey("tournament_overtime") == "1")
	{
		x -= bw;
		if (Tour_Btn("tour_skip_ot", [x, y], [bw, 40], "Vote skip overtime", 0, TRUE)) Tour_Ask("skipovertime");
		x -= 10;
	}
	if (myplayer && phase == "lobby")
	{
		x -= bw;
		if (!accepted) UK_CallGlow([x, y], [bw, 40], UK_StyleTint(UK_GO));
		if (Tour_Btn("tour_accept", [x, y], [bw, 40], accepted ? "Accepted" : "Accept seat", accepted ? 0 : 1, !accepted)) Tour_Ask("accept");
		x -= 10;
	}
	if (host && phase == "lobby") { x -= bw; if (Tour_Btn("tour_lock", [x, y], [bw, 40], "Lock roster", 1, TRUE)) Tour_Ask("lock"); x -= 10; }
	line = tour_note;
	if (cltime - tour_received > 20) line = "This view is out of date. Click Refresh.";
	if (line == "") line = (serverkey("tournament_test") == "1") ? "Local test: the practice partner does not surf or set times." : "Press F6 to close this panel.";
	Tour_Place([p_x + 304, y], [x - p_x - 316, 40], line, 12, (cltime - tour_received > 20) ? SUI_THEME_WARN : SUI_THEME_DIM);
	sui_end(); Font_Reset();
};

// ---------------------------------------------------------------------------
//  P1649: the match without opening F6 -- a banner, the standings and centre
//  announcements, for competitors, spectators and a host's stream alike.
// ---------------------------------------------------------------------------

// F6 belongs to the tournament while this server has a match: no bind needed (nothing shipped one).
// With no match, F6 keeps its bind; a crash report box on screen (it reads "F6 Send report") keeps its F6.
float(float scanx) Tour_Key =
{
	if (scanx != K_F6 || (tour_id == "" && serverkey("tournament") == "")) return FALSE;
	if (CR_BoxUp()) return FALSE;       // P2295: prederror reports send by themselves
	if (tour_open) Tour_Close();
	else { Tour_Open(); Tour_Ask("open"); }
	return TRUE;
};

// P2327: the roster names a champion (a player at place 1): a final's results lead to the champion, not a next round.
float() Tour_HasChampion =
{
	local float i;
	for (i = 0; i < tour_np; i += 1)
	{
		tokenize(bufstr_get(tour_players, i));
		if (argv(3) == "player" && stof(argv(8)) == 1) return TRUE;
	}
	return FALSE;
};

float tour_hn, tour_hrow[TOUR_PLAYERS];
// Competitors fastest first, then no time yet, then the eliminated by place: tour_hrow[0..tour_hn).
void() Tour_Rank =
{
	local float i, j, k, a, b;
	tour_hn = 0;
	for (i = 0; i < tour_np && tour_hn < TOUR_PLAYERS; i += 1)
	{
		tokenize(bufstr_get(tour_players, i));
		if (argv(3) != "spectator") { tour_hrow[tour_hn] = i; tour_hn += 1; }
	}
	for (j = 1; j < tour_hn; j += 1)
		for (k = j; k > 0; k -= 1)
		{
			tokenize(bufstr_get(tour_players, tour_hrow[k]));
			a = (argv(3) == "eliminated") ? 3000000 + stof(argv(8)) : ((stof(argv(6)) > 0 && stof(argv(7)) > 0) ? stof(argv(6)) / stof(argv(7)) : 2000000);
			tokenize(bufstr_get(tour_players, tour_hrow[k - 1]));
			b = (argv(3) == "eliminated") ? 3000000 + stof(argv(8)) : ((stof(argv(6)) > 0 && stof(argv(7)) > 0) ? stof(argv(6)) / stof(argv(7)) : 2000000);
			if (a >= b) break;
			i = tour_hrow[k]; tour_hrow[k] = tour_hrow[k - 1]; tour_hrow[k - 1] = i;
		}
};

// What this viewer should do or expect next, in one line.
string(float remaining) Tour_NextStep =
{
	local float i, n, rd, mine, myready, myrank, host, myout;
	local string mytime;
	host = (tour_me != "-" && tour_me != "" && !strcmp(tour_me, tour_host));
	n = rd = mine = myready = myrank = myout = 0; mytime = "";
	for (i = 0; i < tour_hn; i += 1)
	{
		tokenize(bufstr_get(tour_players, tour_hrow[i]));
		if (argv(3) == "eliminated" && !strcmp(argv(1), tour_me)) myout = TRUE;     // P2327
		if (argv(3) != "player") continue;
		n += 1;
		if (Tour_IsReady(argv(1), stof(argv(4)))) rd += 1;
		if (!strcmp(argv(1), tour_me))
		{
			mine = TRUE; myready = Tour_IsReady(argv(1), stof(argv(4))); myrank = n;
			if (stof(argv(6)) > 0 && stof(argv(7)) > 0) mytime = Time_TickString(stof(argv(6)), 1 / stof(argv(7)));
		}
	}
	if (Tour_PlayPhase() == "loading")
	{
		if (serverkey("tournament_warmup") == "1" && serverkey("tournament_auto") != "0")
		{
			if (!mine) return "Watching warmup. The scored round starts with a reset.";
			if (getplayerkeyvalue(player_localnum, "*tqready") == "1") return "Ready. Keep practicing, or type /unready.";
			return "Practice the map, or type /ready. Warmup times do not score.";
		}
		if (serverkey("tournament_starts") == "1") return sprintf("Everyone is here: the round starts in %s%s", Tour_Clock(remaining), host ? "  (F6 to start now)" : "");
		if (serverkey("tournament_starts") == "2") return sprintf("Starting without the missing players in %s%s", Tour_Clock(remaining), host ? "  (F6 to start now)" : "");
		if (serverkey("tournament_auto") == "0")
		{
			if (mine && !myready) return "Press F6 and click Ready on map";
			if (host && n && rd == n) return "Everyone is ready: press F6 and click Start round";
			return sprintf("Ready: %g of %g. The host starts the round", rd, n);
		}
		return mine ? "Loading in. Warmup starts after arrival." : "Players are loading in";
	}
	if (Tour_PlayPhase() == "countdown")
	{
		if (remaining <= 0) return "Confirming the round start";
		return mine ? "Get ready: leave the start after GO (earlier is a false start)" : "The round is about to start";
	}
	if (Tour_PlayPhase() == "finalizing") return "Round over. Confirming results";
	// P2327: knocked out, a round can still be practised as a ghost (sv_tournament.qc Tour_GhostOpt).
	if (myout && (Tour_PlayPhase() == "live" || Tour_PlayPhase() == "countdown"))
	{
		if (getplayerkeyvalue(player_localnum, "*spectator") == "1" || getstatf(STAT_FS_SPEC) != 0)     // P2477
			return "You're out: watching. SPACE changes the view, ESC or !play to practise as a ghost";
		return "Practising as a ghost: nothing counts. Type !watch to spectate";
	}
	if (Tour_PlayPhase() == "live")
	{
		if (serverkey("tournament_overtime") == "1") return mine ? "Finish your run or vote to skip (F6)" : "Waiting for runs in progress";
		if (!mine) return "Watching: best times so far below";
		if (mytime != "") return sprintf("Your best: %s (%g of %g). Restart to improve.", mytime, myrank, n);
		return "No time yet: finish a clean run before the clock runs out";
	}
	if (Tour_PlayPhase() == "results")
	{
		if (Tour_HasChampion()) return "We have a champion!";     // P2327: tokenizes; nothing below reads argv
		return sprintf("Round over. Next round in %s", Tour_Clock(remaining));
	}
	if (Tour_PlayPhase() == "finished" || Tour_PlayPhase() == "aborted" || Tour_PlayPhase() == "cancelled")
		return sprintf("%sBack to normal play in %s", (tour_note != "") ? strcat(tour_note, "  ") : "", Tour_Clock(remaining));
	return "Press F6 for the tournament panel";
};

// The centre announcement owns the middle of the screen while it shows: a map's game_text (often its name and
// author at spawn) drew over "ROUND 1" and the countdown (Lex 21 Nov). cl_main skips MapMsg_Draw meanwhile.
float(vector scr) Tour_CentreBusy =
{
	if ((tour_id == "" && tour_timeid == "") || tour_open || rec_sb_open || UI_CursorHeld() || scr_x < 640) return FALSE;
	if (Tour_PlayPhase() == "countdown") return TRUE;
	return (tour_evt != "" && cltime - tour_evtat < tour_evtfor);
};

// Same font and markup as the draw; never split a UTF-8 or markup unit.
string(string text, float width, float px) Tour_HudFit =
{
	local float i, next, n;
	local vector glyph;
	glyph = [px, px];
	if (width <= 0) return "";
	if (stringwidth(text, TRUE, glyph) <= width) return text;
	if (stringwidth("...", TRUE, glyph) > width) return "";
	n = strlen(text);
	for (i = 0; i < n; i = next)
	{
		next = i + Chat_UnitLen(text, i, n);
		if (stringwidth(strcat(substring(text, 0, next), "..."), TRUE, glyph) > width) break;
	}
	return strcat(substring(text, 0, i), "...");
};

float(vector pos, string text, float px, vector colour, float right = FALSE) Tour_HudInk =
{
	local vector glyph;
	glyph = [px, px];
	if (right) pos_x -= stringwidth(text, TRUE, glyph);
	if (text != "")
	{
		// Readable over bright maps without a backdrop across the HUD.
		drawstring(pos + '1 1 0', strdecolorize(text), glyph, '0 0 0', 0.85, 0);
		drawstring(pos, text, glyph, colour, 1, 0);
	}
	return pos_x;
};

// Called by Timer_DrawPanel so the HUD editor and collision bounds measure both clocks.
vector(vector p) Tour_TimerDraw =
{
	local float remaining, px, spx, alpha, k, beat, need, w, h;
	local string label, phase, note;
	local vector colour;
	// The server-timed line (tour_deadline) or the relative fallback clock, as Tour_Left reads them.
	if ((tour_id == "" && tour_timeid == "") || (tour_clock_at <= 0 && !(tour_timeid != "" && tour_deadline > 0))) return '0 0 0';
	phase = Tour_PlayPhase();
	if (phase == "live") label = serverkey("tournament_overtime") == "1" ? "Overtime" : "Time left";
	else if (phase == "loading" && (serverkey("tournament_warmup") == "1" || serverkey("tournament_starts") != ""))
		label = serverkey("tournament_warmup") == "1" ? "Warmup" : "Round starts";
	else if (phase == "countdown") label = "Round starts";
	else if (phase == "finalizing") label = "Round over";
	else if (phase == "results") label = Tour_HasChampion() ? "Champion in" : "Next round";   // P2327
	else if (phase == "finished" || phase == "aborted" || phase == "cancelled") label = "Results";
	else return '0 0 0';
	remaining = Tour_Left();
	if (phase != "finalizing") label = strcat(label, "  ", Tour_Clock(remaining));
	alpha = 1; colour = '0.75 0.89 1'; k = 0;
	if (remaining < 30 && remaining > 0 && (phase == "live" || (phase == "loading" && serverkey("tournament_warmup") == "1")))
	{
		// Red, flashing bright once a second, twice a second under 10.
		beat = remaining * ((remaining < 10) ? 2 : 1);
		k = max(0, (beat - floor(beat)) - 0.5) * 2;
		colour = '1 0.22 0.2' + '0 0.62 0.58' * k;
		alpha = 0.82 + 0.18 * k;
	}
	Font_Set(ui_font_display);
	px = Font_Px(HUD_Size("hud_timer_size", 32 * ui_cv_scale) * 0.55);
	w = stringwidth(label, TRUE, [px, px]); h = ceil(px * 1.24);
	if (k > 0) _sui_round_draw(p - [w * 0.5 + px * 0.35, px * 0.08], [w + px * 0.7, px * 1.16], px * 0.3, '1 0.15 0.1', 0.32 * k);
	HUD_TextC(p, label, px, colour, alpha);
	// The time a full run takes (your best this round, else the map's best replay): from then on, one run is left.
	need = (phase == "live" && serverkey("tournament_overtime") != "1") ? TRace_RunSeconds() : 0;
	note = "";
	if (need > 0 && remaining > 0 && remaining <= need)
		note = tour_timehold ? sprintf("LAST RUN  -  a run takes ~%s, start before 0:00", Tour_Clock(need)) : sprintf("LAST RUN  -  a run takes ~%s", Tour_Clock(need));
	if (note != "")
	{
		Font_Set(ui_font_ui);
		spx = Font_Px(HUD_Size("hud_timer_size", 32 * ui_cv_scale) * 0.24);
		HUD_TextC(p + [0, h], note, spx, '1 0.78 0.25', 0.75 + 0.25 * sin(cltime * 6));
		w = max(w, stringwidth(note, TRUE, [spx, spx]));
		h += ceil(spx * 1.4);
		Font_Set(ui_font_display);
	}
	return [w, h, 0];
};

float(string who) Tour_PlayerSlot =
{
	local float i;
	if (who == "") return -1;
	for (i = 0; i < PL_MAXSLOT; i += 1)
		if (getplayerkeyvalue(i, "*phash") == who || getplayerkeyvalue(i, "*ahash") == who) return i;
	return -1;
};

// P2327: the tournament's list is up (Tour_Hud's own test), so the regular player list stands aside (cl_players.qc).
float() Tour_HudActive =
{
	if ((tour_id == "" && tour_timeid == "") || tour_open || rec_sb_open || UI_CursorHeld()) return FALSE;
	return TRUE;
};

// P2477: a player still connecting has a name before *phash/*ahash (Tour_PlayerSlot) and *fsready; one whose name is a seat
// nobody here fills is that seat's player, shown on it as "connecting" rather than a second row "spectating".
float(float slot, string epoch) Tour_Connecting =
{
	return !Players_Ready(slot, epoch) || getplayerkeyvalue(slot, "*ahash") == "";
};

#define TOUR_HUD_ROWS 12
void(vector scr) Tour_Hud =
{
	local vector p, at, colour, namecolour;
	local float w, h, x, remaining, i, rows, rh, risk, big, n, dnf, lh1, lh2, pad, bigpx, scale, subpx;
	local float j, hintn, titlen, slot, mine, face, rowh, inset, rdy;
	local float watch, nspec, specs[TOUR_PLAYERS], total, k, out, seen[64], watched;
	local float seatslot[TOUR_PLAYERS];
	local string epoch;
	local string line, title, name, tm, hint, who, phase, selflabel, role;
	// Plain draws only: sui_begin empties sui's single hit-test list and sui_end clears the click and typing
	// buffers, so an always-on bracket here broke every menu drawn after it (P1649 review). Hidden while
	// any panel holds the cursor.
	if ((tour_id == "" && tour_timeid == "") || tour_open || rec_sb_open || UI_CursorHeld() || scr_x < 640) return;
	phase = Tour_PlayPhase(); remaining = Tour_Left();
	Tour_Rank();
	colour = '0.7 0.72 0.78'; line = strtoupper(phase);
	if (phase == "live")
	{
		colour = '0.45 1 0.55'; line = "LIVE";
		if (serverkey("tournament_overtime") == "1") { colour = '1 0.82 0.2'; line = "OVERTIME"; }
	}
	if (phase == "countdown") { colour = '0.45 0.85 1'; line = "GET READY"; }
	if (phase == "loading") { colour = '1 0.82 0.2'; line = serverkey("tournament_warmup") == "1" ? "WARMUP" : "LOADING"; }
	if (phase == "finalizing") { colour = '0.45 0.85 1'; line = "ROUND OVER"; }
	if (phase == "results") { colour = '0.45 0.85 1'; line = "RESULTS"; }
	if (phase == "finished") { colour = '1 0.82 0.2'; line = "FINISHED"; }
	if (phase == "aborted" || phase == "cancelled") { colour = '1 0.4 0.35'; line = "NO CONTEST"; }
	title = (tour_rounds > 0) ? sprintf("Round %g of %g", max(1, tour_round), tour_rounds) : "Tournament";
	if (tour_map != "" && tour_map != "-") title = strcat(title, "  |  ", tour_map);
	/*P2327 (Lex, 14 Dec: "make it a bit bigger, it's small"; list all the spectators, the knocked out faded, the one you
	  watch highlighted): text 8.5 (was 6.5) and 11 (was 9) at hud scale 1, up to 360 wide (was 288), 12 rows (was 8);
	  spectators -- the roster's and anyone here it does not name -- follow the competitors.*/
	scale = bound(1, ui_cv_scale, 2); pad = 7;
	p = '16 8 0';
	w = min(360, floor(scr_x / 3) - p_x - pad);
	watch = (getplayerkeyvalue(player_localnum, "*spectator") == "1") ? stof(getplayerkeyvalue(player_localnum, "spectator_target")) - 1 : -1;
	if (getstatf(STAT_FS_SPEC) > 0) watch = getstatf(STAT_FS_SPEC) - 1;     // P2477: the game's spectate (an entnum)
	if (watch == player_localnum || watch < 0 || watch >= 64) watch = -1;
	for (i = 0; i < 64; i += 1) seen[i] = FALSE;
	epoch = serverkey("fs_historyepoch");
	nspec = 0;
	for (i = 0; i < tour_np && nspec < TOUR_PLAYERS; i += 1)
	{
		tokenize(bufstr_get(tour_players, i));
		slot = Tour_PlayerSlot(argv(1));
		if (slot >= 0 && slot < 64) seen[slot] = TRUE;
		if (argv(3) == "spectator") { specs[nspec] = i; nspec += 1; }
	}
	for (k = 0; k < tour_hn; k += 1)        // P2477: then each unfilled seat claims its joining player
	{
		seatslot[k] = -1;
		tokenize(bufstr_get(tour_players, tour_hrow[k]));
		if (Tour_PlayerSlot(argv(1)) >= 0) continue;
		name = strdecolorize(Tour_Text(argv(2), 256));
		for (j = 0; j < 64; j += 1)
			if (!seen[j] && getplayerkeyvalue(j, "name") != "" && Tour_Connecting(j, epoch))
			if (!strcmp(strdecolorize(getplayerkeyvalue(j, "name")), name))
			{
				seatslot[k] = j; seen[j] = TRUE;
				break;
			}
	}
	for (i = 0; i < 64 && nspec < TOUR_PLAYERS; i += 1)
		if (!seen[i] && getplayerkeyvalue(i, "name") != "") { specs[nspec] = -1 - i; nspec += 1; }   // here, not on the roster
	total = tour_hn + nspec;
	Font_Set(ui_font_ui);
	lh2 = Font_Px(8.5 * scale); rh = lh2 + 3;
	Font_Set(ui_font_ui);
	title = Chat_Wrap(title, w, lh2); titlen = chat_wr_n;
	hint = Tour_NextStep(remaining);
	if (watch >= 0) hint = strcat("Watching: ", strdecolorize(getplayerkeyvalue(watch, "name")), ". ", hint);
	hint = Chat_Wrap(hint, w, lh2); hintn = chat_wr_n;
	Font_Set(ui_font_display);
	lh1 = Font_Px(11 * scale);
	rows = min(total, TOUR_HUD_ROWS); face = lh2 + 1;
	rowh = Players_PlateStep(lh2);
	inset = floor((rowh - 3 - face) * 0.5);
	h = lh1 + 2 + pad + (titlen + hintn + (total > rows)) * rh + rows * rowh;
	// A wider run clock (or one moved left) takes priority if the bounds meet.
	if (ui_tm_hudsize_x > 0 && p_x + w + pad > ui_tm_hudpos_x && p_x < ui_tm_hudpos_x + ui_tm_hudsize_x + pad)
	if (p_y + h + pad > ui_tm_hudpos_y)
		p_y = max(p_y, ceil(ui_tm_hudpos_y + ui_tm_hudsize_y + pad));
	// The round clock is drawn in the run timer panel (Tour_TimerDraw).
	sui_roundbox(p - [pad, pad], [w + 2 * pad, h + 2 * pad], 6, SUI_THEME_WELL, 0.86);
	Tour_HudInk(p, Tour_HudFit(line, w, lh1), lh1, colour);

	Font_Set(ui_font_ui);
	at = [p_x, p_y + lh1 + 2];
	for (j = 0; j < titlen; j += 1)
	{
		Tour_HudInk(at, Chat_Row(title, j), lh2, '1 1 1'); at_y += rh;
	}
	for (j = 0; j < hintn; j += 1)
	{
		Tour_HudInk(at, Chat_Row(hint, j), lh2, '0.86 0.88 0.92'); at_y += rh;
	}
	at_y += pad;
	n = dnf = 0; risk = -1;
	for (i = 0; i < tour_hn; i += 1)
	{
		tokenize(bufstr_get(tour_players, tour_hrow[i]));
		if (argv(3) != "player") continue;
		n += 1; risk = i;
		if (!(stof(argv(6)) > 0)) dnf += 1;
	}
	if (n < 2) risk = -1;

	// Reserve each time's width before fitting the name; long names cannot move the time column.
	for (k = 0; k < rows; k += 1)
	{
		out = FALSE; watched = FALSE;
		if (k < tour_hn)
		{
			i = k;
			tokenize(bufstr_get(tour_players, tour_hrow[k]));
			role = argv(3);
			name = UI_NameShow(strdecolorize(Tour_Text(argv(2), 256)), 0);
			tm = (stof(argv(6)) > 0 && stof(argv(7)) > 0) ? Time_TickString(stof(argv(6)), 1 / stof(argv(7))) : "no time";
			colour = '1 1 1';
			if (role == "eliminated") { colour = '0.55 0.57 0.62'; tm = "out"; out = TRUE; }
			else if (phase == "live" && risk >= 0 && (dnf ? !(stof(argv(6)) > 0) : i == risk)) colour = '1 0.45 0.4';
			if (role == "player" && stof(argv(8)) == 1) { colour = '0.45 1 0.55'; tm = "WINNER"; }
			// P2298: a ready competitor's plate lights up before the round (the chat says "<name> has readied").
			rdy = (phase == "loading" && role == "player" && Tour_IsReady(argv(1), stof(argv(4))));
			if (rdy) { colour = '0.45 1 0.55'; tm = "READY"; }
			who = argv(1); slot = Tour_PlayerSlot(who);
			if (slot < 0 && seatslot[k] >= 0)
			{
				slot = seatslot[k];
				if (!rdy && role == "player" && stof(argv(8)) != 1) { colour = '0.6 0.66 0.78'; tm = "connecting"; }
			}
			name = strcat(ftos(i + 1), "  ", name);
		}
		else
		{
			j = specs[k - tour_hn];
			rdy = FALSE; colour = '0.6 0.66 0.78'; tm = "spectating";
			if (j >= 0)
			{
				tokenize(bufstr_get(tour_players, j));
				name = UI_NameShow(strdecolorize(Tour_Text(argv(2), 256)), 0);
				who = argv(1); slot = Tour_PlayerSlot(who);
			}
			else
			{
				slot = -1 - j; who = "";
				name = UI_NameShow(strdecolorize(getplayerkeyvalue(slot, "name")), 0);
				if (!Players_Ready(slot, epoch)) tm = "connecting";      // P2477 (an unlinked guest stays "spectating")
			}
		}
		mine = ((who != "" && !strcmp(who, tour_me)) || (who == "" && slot == player_localnum));   // QC: = binds tighter than ||
		watched = (watch >= 0 && slot == watch);
		namecolour = (slot >= 0) ? Players_RGB(slot) : SUI_THEME_DIM;
		if (out || k >= tour_hn) namecolour = namecolour * 0.45 + '0.3 0.3 0.32';   // faded: knocked out, or watching
		if (watched) { namecolour = SUI_THEME_FOCUS; tm = strcat("> ", tm); }
		Players_Plate(at - [4, 0], [w + 8, rowh - 3], mine, rdy || watched);
		Profile_Face(at + [0, inset], face, who, who != "", name);
		Font_Set(ui_font_ui);
		selflabel = mine ? " (you)" : "";
		x = Tour_HudInk([p_x + w, at_y + inset], tm, lh2, colour, TRUE);
		name = Tour_HudFit(name, x - p_x - pad - face - 4 - stringwidth(selflabel, TRUE, [lh2, lh2]), lh2);
		Tour_HudInk(at + [face + 4, inset], strcat(name, selflabel), lh2, namecolour);
		at_y += rowh;
	}
	if (total > rows)
		Tour_HudInk(at, sprintf("+%g more (F6)", total - rows), lh2, '0.86 0.88 0.92');

	// Centre: the countdown digits, then the phase's announcement, on a plate (map warnings draw here too).
	// Sizes are display-font rungs taken before any switch: the UI font's put "Out: ..." inside the winner line.
	TRace_Draw(scr);
	big = 44 * ui_cv_scale; pad = 10 * ui_cv_scale;
	Font_Set(ui_font_display);
	if (TFx_Centre(scr, phase, remaining)) {}
	else if (phase == "countdown")
	{
		line = (remaining > 0) ? ftos(ceil(remaining)) : "Waiting for start";
		if (remaining <= 0) big *= 0.45;
		bigpx = Font_Px(big * 1.3);
		w = stringwidth(line, TRUE, [bigpx, bigpx]) + 6 * pad;
		drawfill([scr_x * 0.5 - w * 0.5, scr_y * 0.34 - pad], [w, bigpx + 2 * pad], '0.05 0.06 0.09', 0.6, 0);
		HUD_TextC([scr_x * 0.5, scr_y * 0.34, 0], line, big * 1.3, '0.45 0.85 1', 0.95);
	}
	else if (tour_evt != "" && cltime - tour_evtat < tour_evtfor)
	{
		bigpx = Font_Px(big);
		w = stringwidth(tour_evt, TRUE, [bigpx, bigpx]); h = bigpx;
		if (tour_evtsub != "")
		{
			Font_Set(ui_font_ui); subpx = Font_Px(12 * ui_cv_scale);
			w = max(w, stringwidth(tour_evtsub, TRUE, [subpx, subpx])); h = h + pad + subpx;
			Font_Set(ui_font_display);
		}
		w = min(scr_x - 32, w + 4 * pad);
		drawfill([scr_x * 0.5 - w * 0.5, scr_y * 0.34 - pad], [w, h + 2 * pad], '0.05 0.06 0.09', 0.6, 0);
		HUD_TextC([scr_x * 0.5, scr_y * 0.34, 0], tour_evt, big, tour_evtcolour, 0.95);
		if (tour_evtsub != "")
		{
			Font_Set(ui_font_ui);
			HUD_TextC([scr_x * 0.5, scr_y * 0.34 + bigpx + pad, 0], tour_evtsub, 12 * ui_cv_scale, '1 1 1', 0.9);
		}
	}
	Font_Reset();
};
