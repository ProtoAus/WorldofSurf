/*
  m_board.qc -- ROADMAP 9: the selected map's leaderboard over the create
  screen, read from the directory's /api/board without connecting anywhere.

  Tabs KSF / Momentum / FTESurf (tiers ksf, momentum, ranked), main track,
  clean runs, MLB_PAGE rows a request and the next page as the list reaches its
  end, up to MLB_MAXROW.  Ids come from Lob_NextReq and replies through
  m_lobby.qc's one URI_Get_Callback (Mlb_Reply); an id abandoned by a tab
  switch, a close or the deadline is dropped and said so.  mlb_map and the four
  strbufs exist only while the panel is open.

  Compiled after m_main.qc; drawn with the UI kit (sh_uikit.qc) as the in-game board (P1896).
  m_main.qc calls in through the Mlb_* prototypes beside its SCREEN_* defines.
  Every request and reply prints a `board:` line; ui_board_test drives it.
*/

#define MLB_PAGE      40     // rows a request asks for; surfd caps at 200
#define MLB_MAXROW    1000    // rows held: a window that drops the far end as it moves (P1107)
#define MLB_AHEAD     10      // ask for the next page this many rows before the end
#define MLB_DEADLINE  10      // s; the engine's HTTP client has no timeout of its own
#define MLB_DROPS     8       // abandoned ids remembered, so a late reply is reported
#define MLB_ROW_H     28      // P1896: UK_Scale(16)'s uk_rowh, the in-game board's row at 1080p
#define MLB_LEG_H     36      // ...and its leg row: max(rowh, t + ts + 8)
// P1896: the in-game board's name colours (cl_scores.qc SBC_LINUX, SBC_PAD) and its row bits here.
#define MLB_LINUX   '0.247 0.757 1'
#define MLB_PADCOL  '1 0.416 0.302'
#define MLB_M_LINUX 1
#define MLB_M_PAD   2
#define MLB_M_EV    4         // P1879: the marks hold 4 x the evidence code, noev 1-4 and noevbug 5-8

#define MLB_T_KSF     0
#define MLB_T_MOM     1
#define MLB_T_OURS    2
#define MLB_T_ALL     3       // P1199: every game merged (tier combined), the in-game default
#define MLB_NTABS     4
#define MLB_LEGS      128     // legs the sidebar lists

#define MLBS_IDLE     0
#define MLBS_FETCH    1       // the first page is out
#define MLBS_OK       2
#define MLBS_FAIL     3       // mlb_code says why (Mlb_Why)
#define MLBS_OFF      4       // the online terms are not accepted: nothing asked
#define MLBS_NODIR    5       // lobby_dir is empty

// Not in sh_json.qc: the menu is its one caller and csprogs is at its global
// limit.  Registered for this VM beside json_parse (pr_menu.c:2561, upstream
// dd03b69609), and the shipped exe carries the name.
int(int node) json_get_integer = #0:json_get_integer;
int(string value) Mlb_Stoi = #0:stoi;
string(int value) Mlb_Itos = #0:itos;

// A typed int: a bare 86400 makes `int / 86400` a float divide (DIV_IF).
const int MLB_DAYSECS = 86400;

float  mlb_open;
float mlb_track, mlb_leg, mlb_browsing;
string mlb_style, mlb_race;
string mlb_map;               // strzoned while open
float  mlb_tab, mlb_lasttab;
float  mlb_state, mlb_code;   // mlb_code: HTTP status, or Mlb_Why's own (<= 0, 900s)
float  mlb_req, mlb_sent;     // the first page in flight; 0 none
float  mlb_mreq, mlb_msent, mlb_mlim;  // a later page in flight, and its limit
// P1107: the page before the rows held (a board opened at a time starts at its rank - 5)
float  mlb_ureq, mlb_usent, mlb_ulim, mlb_ufail;
float  mlb_mfail, mlb_mcode;  // a later page failed: the list's last row says why
float mlb_kreq, mlb_kdead, mlb_kafter;
string mlb_kstate;
float  mlb_n, mlb_more;       // rows held; the last page came back full
float  mlb_known, mlb_cksf, mlb_cmom, mlb_cours;   // `counts`, once a reply gave them
float  mlb_tzoff;             // s east of UTC when the panel opened
vector mlb_scroll;
float  mlb_going, mlb_goto;   // ui_board_test's scroll, held until the rows exist
string mlb_near, mlb_jumpnote;
float mlb_backprogress;
void() MStats_ReturnProgress;
float mlb_backstats, mlb_backgame;  // profile owners covered by the board
float mlb_restoring;                // explicit range: do not auto-centre on the viewer
float mlb_suspended;                // Stats covers this window; keep the exact rows and scroll
string() MH_Me;
// P1896: the player search, from cl_profile.qc (compiled after this file in m_progs.src).
void() Profile_Frame;
void() Profile_Reset;
float(string s) Profile_IsWho;
void(string id, vector p, vector sz, float tsz) Profile_Field;
void(vector p, float w, float tsz, float hint) Profile_Drop;
string() Profile_TakePick;
float mlb_course_failed;      // P1896: the course list's ask failed (a 404 on play.proto.bar)
float mlb_legs_grouped;       // ...so the legs came from the groups answer, without counts
int    mlb_t;                 // the last page's server clock (AGE)
float  mlb_offset;           // first held row's offset, including a profile seek
float mlb_course_req, mlb_time_req, mlb_aux_sent, mlb_course_known;
// P1199: the legs /board/api/map lists for this style, with each game's count (n, nm, nk).
float mlb_lgt[MLB_LEGS], mlb_lgl[MLB_LEGS], mlb_lgr[MLB_LEGS], mlb_lgm[MLB_LEGS], mlb_lgk[MLB_LEGS];
float mlb_lgx[MLB_LEGS];      // P1590: TAS (nt)
float mlb_lgn;
vector mlb_legscroll;
float mlb_play_known, mlb_map_seconds, mlb_map_attempts;
float *mlb_attempts;
string mlb_stats_who;
string mlb_focuswho;
int    mlb_focusms;          // exact milliseconds, never float32 display time
float  mlb_focusrank, mlb_focus; // picked identity/time, never display name
float  mlb_drop[MLB_DROPS];
float  mlb_dropi;
strbuf mlb_brank;
strbuf mlb_bname;
strbuf mlb_btime;
strbuf mlb_bdate;
strbuf mlb_bwho;               // Patch 789: the row's picture mark, "" none
strbuf mlb_bhand;              // P1198: the row's 12-hex handle (surfd's web_handle), "" none
strbuf mlb_bms;                // P1199: the row's exact ms as an int string, for DELTA
strbuf mlb_bsegs;              // P1615: a segmented row's segment count (surfd `segs`), "" unknown
strbuf mlb_bx;                 // P1896: "<when> <MLB_M_* marks>" (AGE; Linux / controller names; P1879 evidence)
int    mlb_refms;              // the #1 row's ms (DELTA's reference)
int mlb_pbms, mlb_aheadms, mlb_pickms;
float mlb_total, mlb_pbrank, mlb_summary, mlb_pickrank, mlb_compare;
string mlb_leader, mlb_viewer;
string mlb_find, mlb_query, mlb_rank;
float mlb_findcaret, mlb_rankcaret, mlb_findat, mlb_friends, mlb_friendseen;
float mlb_community;
float  mlb_anyav;               // some row has one: every name moves over

string(float t) Mlb_Tier =
{
	if (t == MLB_T_ALL) return "combined";
	if (t == MLB_T_KSF) return "ksf";
	if (t == MLB_T_MOM) return "momentum";
	return "ranked";
};

// P1590: TAS is its own tier whatever game tab is lit (surfd keeps it in community).
string() Mlb_ReqTier =
{
	if (!strcmp(mlb_style, "tas")) return "community";
	return Mlb_Tier(mlb_tab);
};

string(float t) Mlb_TabName =
{
	if (t == MLB_T_ALL) return "All games";
	if (t == MLB_T_KSF) return "CS:S";
	if (t == MLB_T_MOM) return "Momentum";
	return "WOS";
};

float(float t) Mlb_TabCount =
{
	if (t == MLB_T_ALL) return mlb_cksf + mlb_cmom + mlb_cours;
	if (t == MLB_T_KSF) return mlb_cksf;
	if (t == MLB_T_MOM) return mlb_cmom;
	return mlb_cours;
};

float() Mlb_BoardCount =
{
	if (!strcmp(mlb_style, "tas")) return mlb_community;
	return Mlb_TabCount(mlb_tab);
};

// "KSF  26", "FTESurf  none", or the bare name until a reply has counted.
string(float t) Mlb_TabLabel =
{
	local float c;

	if (!mlb_known)
		return Mlb_TabName(t);
	c = Mlb_TabCount(t);
	if (c <= 0)
		return strcat(Mlb_TabName(t), "  ", SUI_ESC_MUTED, "none");
	return sprintf("%s  %g", Mlb_TabName(t), c);
};

// -1 when the word names no tab.
float(string s) Mlb_TabOf =
{
	if (s == "all" || s == "combined") return MLB_T_ALL;
	if (s == "ksf")      return MLB_T_KSF;
	if (s == "momentum") return MLB_T_MOM;
	if (s == "ranked" || s == "ftesurf") return MLB_T_OURS;
	return -1;
};

string() Mlb_Source =
{
	if (!strcmp(mlb_style, "tas")) return "TAS: tool-assisted runs, every game; assisted, not verified";
	if (mlb_tab == MLB_T_ALL) return "All games: World of Surf, Momentum Mod, CS:S";
	if (mlb_tab == MLB_T_KSF) return "CS:S (ksf.surf): times and available replays";
	if (mlb_tab == MLB_T_MOM) return "Momentum Mod's own leaderboard, imported";
	return "ranked runs on World of Surf's public lobbies";
};

string(float track, float leg) Mlb_LegName;
string() Mlb_EmptyLine =
{
	if (strcmp(mlb_query, "")) return "No players match on this board. Clear the search to see all times.";
	if (mlb_offset || mlb_focusrank > 0) return "Rank not available. Choose Top to return to the first page.";
	if (mlb_tab == MLB_T_OURS && (mlb_track || mlb_leg) && !strcmp(mlb_style, "clean"))
		return sprintf("No clean WOS times on %s yet", Mlb_LegName(mlb_track, mlb_leg));
	if (!strcmp(mlb_style, "tas")) return sprintf("Nobody has a TAS time on %s yet", mlb_map);
	if (mlb_tab == MLB_T_ALL) return sprintf("Nobody has a time on %s yet", mlb_map);
	if (mlb_tab == MLB_T_KSF) return sprintf("CS:S has no times on %s", mlb_map);
	if (mlb_tab == MLB_T_MOM) return sprintf("Momentum Mod has no times on %s", mlb_map);
	return sprintf("Nobody has set a time on %s on a World of Surf lobby yet", mlb_map);
};

/*
  One sentence per failure.  Beyond HTTP's: 0 is a transfer that ended with no
  status and no body, -1 a body that is not JSON, -2 no answer by
  MLB_DEADLINE, -3 uri_get refused to start, -4 / -5 a next page not asked
  for (terms, lobby_dir); 900-905 are the engine's own (http/iweb.h).
*/
string(float code) Mlb_Why =
{
	if (code == -5) return "lobby_dir is empty";
	if (code == -4) return "online play is off";
	if (code == -3) return "this build refused to send the request";
	if (code == -2) return sprintf("the leaderboard did not answer within %g s", MLB_DEADLINE);
	if (code == -1) return "the leaderboard sent something this build cannot read";
	if (code == 0)  return "could not reach the leaderboard";
	if (code == 503) return "The leaderboard is unavailable. Please retry.";
	if (code == 429) return "the leaderboard is busy (too many requests) -- retry in a minute";
	if (code == 404) return "this leaderboard has no board service (404)";
	if (code == 900) return "could not reach the leaderboard: its name did not resolve";
	if (code == 901 || code == 902) return "could not reach the leaderboard: no connection";
	if (code == 903) return "the leaderboard hung up before answering";
	if (code == 904 || code == 905) return "could not reach the leaderboard: its certificate was refused";
	return sprintf("the leaderboard answered %g", code);
};

/*
  This board's "--" for a row with no time, and sh_time.qc's Time_MsString for
  everything else.  It used to hold its own integer split, written to dodge the
  float32 chain Time_TickString(ms, 0.001) ran; Patch 496 moved that split into
  sh_time.qc, so there is one formatter again and this keeps only the row rule.
*/
// P1199: the tab drawn at position k -- every game first, as the in-game filter.
float(float k) Mlb_TabAt =
{
	if (k == 0) return MLB_T_ALL;
	if (k == 1) return MLB_T_OURS;
	if (k == 2) return MLB_T_MOM;
	return MLB_T_KSF;
};

string(float track, float leg) Mlb_LegName =
{
	if (!track) return leg ? sprintf("Stage %g", leg) : "Main";
	return leg ? sprintf("Bonus %g stage %g", track, leg) : sprintf("Bonus %g", track);
};

float(float i, float t) Mlb_LegCount =
{
	if (!strcmp(mlb_style, "tas")) return mlb_lgx[i];    // P1590: TAS keeps its own count
	if (t == MLB_T_KSF) return mlb_lgk[i];
	if (t == MLB_T_MOM) return mlb_lgm[i];
	if (t == MLB_T_OURS) return mlb_lgr[i];
	return mlb_lgr[i] + mlb_lgm[i] + mlb_lgk[i];
};

string(int ms) Mlb_MsString =
{
	if (ms <= 0)
		return "--";
	return Time_MsString(ms);
};

// cl_scores.qc's Scores_Delta: "+2.070", not "+0:02.070".
string(int d) Mlb_Delta =
{
	local string t;
	t = Time_MsString(d);
	if (substring(t, 0, 2) == "0:")
	{
		t = substring(t, 2, -1);
		if (substring(t, 0, 1) == "0")
		if (substring(t, 1, 1) != ".")
			t = substring(t, 1, -1);
	}
	return strcat("+", t);
};

// Seconds east of UTC now, from the two clocks strftime can read.
float() Mlb_TzOff =
{
	local string l, u;
	local float d, off;

	l = strftime(TRUE, "%Y-%m-%d %H:%M");
	u = strftime(FALSE, "%Y-%m-%d %H:%M");
	off = (stof(substring(l, 11, 2)) - stof(substring(u, 11, 2))) * 3600
	    + (stof(substring(l, 14, 2)) - stof(substring(u, 14, 2))) * 60;
	d = strcmp(substring(l, 0, 10), substring(u, 0, 10));
	if (d > 0)
		off = off + 86400;
	else if (d < 0)
		off = off - 86400;
	return off;
};

/*
  `when` as a local yyyy-mm-dd, at the offset taken on open.  Split into days
  as integers: a float32 unix time sits on a 128 s grid.  Days to a date is
  Hinnant's civil_from_days, exact in float32 for every day to 2106 (modelled
  against Python's calendar: no misses).
*/
string(int w) Mlb_Date =
{
	local int o, d;
	local float z, era, doe, yoe, y, doy, mp, dd, m;

	if (w <= 0)
		return "--";
	o = mlb_tzoff;
	d = (w + o) / MLB_DAYSECS;
	z = d;
	z = z + 719468;
	era = floor(z / 146097);
	doe = z - era * 146097;
	yoe = floor((doe - floor(doe / 1460) + floor(doe / 36524) - floor(doe / 146096)) / 365);
	y = yoe + era * 400;
	doy = doe - (365 * yoe + floor(yoe / 4) - floor(yoe / 100));
	mp = floor((5 * doy + 2) / 153);
	dd = doy - floor((153 * mp + 2) / 5) + 1;
	if (mp < 10)
		m = mp + 3;
	else
		m = mp - 9;
	if (m <= 2)
		y = y + 1;
	return sprintf("%g-%02g-%02g", y, m, dd);
};

// Stop wanting a reply, and remember its id so its arrival is reported.
void(float id) Mlb_Abandon =
{
	if (!id)
		return;
	mlb_drop[mlb_dropi] = id;
	mlb_dropi = mlb_dropi + 1;
	if (mlb_dropi >= MLB_DROPS)
		mlb_dropi = 0;
};

/*
  Patch 781: FIRST PAGES BY QUERY, so a switch back to a tab draws at once, and
  the panel's other tabs asked one at a time once the first page is up.  Only
  the plain first page (no offset, no picked time) is kept; MLB_CFRESH s.
*/
#define MLB_CN      12
#define MLB_CFRESH  60
float  mlb_ckey, mlb_cbody;     // strbufs, by slot
float  mlb_ct[MLB_CN];          // time stored; 0 free
float  mlb_preq, mlb_psent, mlb_pt;
string mlb_pkey;

// Summary belongs to the unfiltered course, not to the visible page or a name match.
void() Mlb_ResetSummary =
{
	mlb_summary = mlb_total = mlb_pbrank = 0;
	mlb_refms = mlb_pbms = mlb_aheadms = 0i;
	strunzone(mlb_leader); mlb_leader = "";
};

void(int root) Mlb_Summary =
{
	local int node;
	node = json_find_object_child(root, "summary");
	if (!node) return;   // legacy: only a real #1 may supply the leader
	Mlb_ResetSummary();
	mlb_summary = TRUE;
	mlb_total = json_get_float(json_find_object_child(node, "total"));
	mlb_refms = json_get_integer(json_find_object_child(node, "leader_ms"));
	mlb_leader = strzone(json_get_string(json_find_object_child(node, "leader_name")));
	if (!strcmp(mlb_viewer, "") || strcmp(mlb_viewer, MH_Me())) return;
	mlb_pbms = json_get_integer(json_find_object_child(node, "pb_ms"));
	mlb_pbrank = json_get_float(json_find_object_child(node, "pb_rank"));
	mlb_aheadms = json_get_integer(json_find_object_child(node, "ahead_ms"));
	if (mlb_compare == 1 && mlb_pbms <= 0i) mlb_compare = 0;
};

string(string url) Mlb_QueryURL =
{
	url = strcat(url, "&summary=1");
	if (strcmp(mlb_viewer, "")) url = strcat(url, "&viewer=", mlb_viewer);
	if (strcmp(mlb_query, "")) url = strcat(url, "&name=", uri_escape(mlb_query));
	return url;
};

string(float t) Mlb_CKey =
{
	return sprintf("%s %g %g %s %s %s", strtolower(mlb_map), mlb_track, mlb_leg, Mlb_Tier(t), mlb_style, mlb_viewer);
};

float(string key) Mlb_CFind =
{
	local float i;

	if (!mlb_ckey)
		return -1;
	for (i = 0; i < MLB_CN; i = i + 1)
		if (mlb_ct[i])
		if (!strcmp(bufstr_get(mlb_ckey, i), key))
			return i;
	return -1;
};

void(string key, string body) Mlb_CPut =
{
	local float i, j;

	if (!mlb_ckey)
	{
		mlb_ckey = buf_create();
		mlb_cbody = buf_create();
	}
	i = Mlb_CFind(key);
	if (i < 0)
	{
		i = 0;
		for (j = 1; j < MLB_CN; j = j + 1)
			if (mlb_ct[i])
			if (!mlb_ct[j] || mlb_ct[j] < mlb_ct[i])
				i = j;
	}
	bufstr_set(mlb_ckey, i, key);
	bufstr_set(mlb_cbody, i, body);
	mlb_ct[i] = time;
};

void(float id, float code, string body, float append) Mlb_Page;

// The panel shows a plain first page: the cache may answer it.
float() Mlb_CPlain =
{
	return (!mlb_offset && !mlb_focusrank && mlb_focuswho == "" && mlb_near == ""
	        && !strcmp(mlb_query, "") && !strcmp(mlb_style, "clean"));
};

// Empty the list.  The strbufs are bounded by mlb_n, not by their size.
void() Mlb_ClearRows =
{
	Mlb_Abandon(mlb_req);
	Mlb_Abandon(mlb_mreq);
	Mlb_Abandon(mlb_kreq);
	Mlb_Abandon(mlb_ureq);
	mlb_req = mlb_mreq = mlb_kreq = mlb_ureq = 0;
	mlb_ufail = 0;
	strunzone(mlb_kstate); mlb_kstate = "";
	strunzone(mlb_near); mlb_near = "";
	strunzone(mlb_jumpnote); mlb_jumpnote = "";
	mlb_n = mlb_more = mlb_friendseen = 0;
	mlb_mfail = mlb_mcode = 0;
	mlb_state = MLBS_IDLE;
	mlb_code = 0;
	mlb_scroll = '0 0 0';
	mlb_focus = -1;
	mlb_going = FALSE;
	mlb_known = mlb_cksf = mlb_cmom = mlb_cours = mlb_community = 0;
};

void() Mlb_NewScope =
{
	Mlb_ClearRows();
	Mlb_ResetSummary();
	mlb_pickms = 0i;
	mlb_pickrank = mlb_compare = mlb_restoring = mlb_friends = 0;
	strunzone(mlb_query); mlb_rank = mlb_find = mlb_query = "";
	mlb_findat = mlb_rankcaret = mlb_findcaret = 0;
	strunzone(mlb_viewer); mlb_viewer = strzone(MH_Me());
};

// The first page (append FALSE) or the one after the rows held.  TRUE if sent.
float(float append) Mlb_Fetch =
{
	local string dir, url, tier;
	local float off, lim, id;

	if (!mlb_open)
		return FALSE;               // no map, and no buffers for a reply

	// Lob_JoinAsk's consent tier: this GET discloses the address as a join does.
	// A next page refused here fails alone; the rows held stay up.
	if (cvar("rec_terms") < FS_TERMS_ONLINE)
	{
		print("^5board:^7 online play is off -- nothing asked\n");
		if (append)
		{
			mlb_mfail = TRUE;
			mlb_mcode = -4;
		}
		else
			mlb_state = MLBS_OFF;
		return FALSE;
	}
	dir = cvar_string("lobby_dir");
	if (dir == "")
	{
		print("^5board:^7 lobby_dir is empty -- nothing asked\n");
		if (append)
		{
			mlb_mfail = TRUE;
			mlb_mcode = -5;
		}
		else
			mlb_state = MLBS_NODIR;
		return FALSE;
	}

	// First opens/filter changes start near the player; profile seeks keep their target.
	if (!append && !mlb_restoring && mlb_n == 0 && mlb_offset == 0 && mlb_near == "")
	{
		if (mlb_focusrank < 0) mlb_near = strzone(mlb_focuswho);   // tier lists have a time but no rank
		else if (mlb_focuswho == "" && MH_Me() != "") mlb_near = strzone(MH_Me());
	}

	if (!append)
	if (Mlb_CPlain() && !mlb_summary)
	{
		id = Mlb_CFind(Mlb_CKey(mlb_tab));
		if (id >= 0)
		if (time - mlb_ct[id] < MLB_CFRESH)
		{
			print(sprintf("^5board:^7 %s from the cache, %g s old\n", Mlb_Tier(mlb_tab), rint(time - mlb_ct[id])));
			Mlb_Page(0, 0, bufstr_get(mlb_cbody, id), FALSE);
			return TRUE;
		}
	}

	off = mlb_offset;
	lim = MLB_PAGE;
	if (append)
	{
		off = mlb_offset + mlb_n;
		lim = MLB_PAGE;
	}
	tier = Mlb_ReqTier();
	url = strcat(sprintf("%s/api/board?map=%s&track=%g&leg=%g&tier=%s&style=%s",
	              dir, uri_escape(mlb_map), mlb_track, mlb_leg, tier, uri_escape(mlb_style)),
	              sprintf("&limit=%g&offset=%g", lim, off));
	url = Mlb_QueryURL(url);
	if (!append)
	if (mlb_near != "") url = strcat(url, "&near=", uri_escape(mlb_near));
	id = Lob_NextReq();
	if (!uri_get(url, id))
	{
		print(sprintf("^5board:^7 uri_get refused id %g (%s offset %g)\n", id, tier, off));
		if (append)
		{
			mlb_mfail = TRUE;
			mlb_mcode = -3;
		}
		else
		{
			mlb_state = MLBS_FAIL;
			mlb_code = -3;
		}
		return FALSE;
	}

	if (append)
	{
		mlb_mreq  = id;
		mlb_msent = time;
		mlb_mlim  = lim;
		mlb_mfail = FALSE;
		mlb_mcode = 0;
	}
	else
	{
		mlb_req   = id;
		mlb_sent  = time;
		mlb_state = MLBS_FETCH;
		mlb_code  = 0;
	}
	print(sprintf("^5board:^7 asked id %g: %s %s offset %g limit %g\n",
	              id, mlb_map, tier, off, lim));
	return TRUE;
};

void() Mlb_ResetRange =
{
	Mlb_ClearRows();
	mlb_offset = mlb_focusrank = mlb_friends = mlb_findat = 0;
	mlb_focusms = 0i;
	strunzone(mlb_focuswho); mlb_focuswho = "";
	mlb_restoring = TRUE;
};

void(float rank) Mlb_Range =
{
	Mlb_ResetRange();
	strunzone(mlb_query); mlb_find = mlb_query = "";
	mlb_findcaret = 0;
	mlb_focusrank = rank;
	mlb_offset = max(0, rank - 6);
	Mlb_Fetch(FALSE);
};

float(string value, int limit) Mlb_FocusNumber;
void() Mlb_Go =
{
	local float rank;
	if (!mlb_open || mlb_race != "" || mlb_suspended) return;
	rank = 0;
	if (Mlb_FocusNumber(mlb_rank, 200000i)) rank = stof(mlb_rank);
	if (!rank || (mlb_summary && rank > mlb_total))
	{
		strunzone(mlb_jumpnote);
		if (mlb_summary && mlb_total == 0) mlb_jumpnote = strzone("This board has no times yet.");
		else mlb_jumpnote = strzone(sprintf("Enter a rank from 1 to %.0f.", mlb_summary ? min(200000, mlb_total) : 200000));
		return;
	}
	sui_text_unfocus();
	Mlb_Range(rank);
};

void() Mlb_JumpToMe =
{
	local string who;
	who = MH_Me();
	if (who == "")
	{
		strunzone(mlb_jumpnote); mlb_jumpnote = strzone("Your player identity is not available yet. Finish a WOS run or link Steam.");
		return;
	}
	// A missing viewer keeps the current (unfiltered) range. Never use a
	// filtered offset or merge outstanding pages into a different window.
	if (strcmp(mlb_query, "") || !mlb_n || mlb_focusrank < 0) Mlb_ResetRange();
	else
	{
		Mlb_Abandon(mlb_req); mlb_req = 0;
		Mlb_Abandon(mlb_mreq); mlb_mreq = 0;
		Mlb_Abandon(mlb_ureq); mlb_ureq = 0;
		mlb_friends = FALSE;
	}
	strunzone(mlb_query); mlb_find = mlb_query = ""; mlb_findcaret = 0;
	strunzone(mlb_near); mlb_near = strzone(who);
	Mlb_Fetch(FALSE);
};

// The next page, once the list nears its end.  TRUE if one went out.
float() Mlb_More =
{
	if (mlb_state != MLBS_OK || !mlb_more)
		return FALSE;
	if (mlb_mreq || mlb_mfail)
		return FALSE;
	return Mlb_Fetch(TRUE);
};

// P1107: the page before the rows held, once the view nears their top.  TRUE if one went out.
// A failure stops it (P1199: the footer's "reload from #1").
float() Mlb_Earlier =
{
	local string dir, url, tier;
	local float lim, id;

	if (mlb_state != MLBS_OK || mlb_offset <= 0 || mlb_ureq || mlb_ufail || mlb_going)
		return FALSE;
	dir = cvar_string("lobby_dir");
	if (cvar("rec_terms") < FS_TERMS_ONLINE || dir == "")
	{
		mlb_ufail = TRUE;
		return FALSE;
	}
	lim = min(MLB_PAGE, mlb_offset);
	tier = Mlb_ReqTier();
	url = strcat(sprintf("%s/api/board?map=%s&track=%g&leg=%g&tier=%s&style=%s",
	              dir, uri_escape(mlb_map), mlb_track, mlb_leg, tier, uri_escape(mlb_style)),
	              sprintf("&limit=%g&offset=%g", lim, mlb_offset - lim));
	url = Mlb_QueryURL(url);
	id = Lob_NextReq();
	if (!uri_get(url, id))
	{
		mlb_ufail = TRUE;
		return FALSE;
	}
	mlb_ureq = id;
	mlb_usent = time;
	mlb_ulim = lim;
	print(sprintf("^5board:^7 asked id %g: %s %s offset %g limit %g (earlier)\n", id, mlb_map, tier, mlb_offset - lim, lim));
	return TRUE;
};

// The retry buttons: a first page that did not land, or the next page.
void() Mlb_Retry =
{
	if (!mlb_open)
		return;
	if (mlb_state != MLBS_OK && mlb_state != MLBS_FETCH)
	{
		Mlb_ClearRows();        // a first page lands only on an empty list
		Mlb_Fetch(FALSE);
	}
	else if (mlb_mfail)
	{
		mlb_mfail = FALSE;
		Mlb_Fetch(TRUE);
	}
};

void() Mlb_AuxAsk =
{
	local string dir, who, url;
	local float i;
	mlb_course_req = mlb_time_req = 0;
	mlb_course_known = mlb_play_known = FALSE;
	mlb_course_failed = mlb_legs_grouped = FALSE;
	mlb_lgn = 0;
	mlb_legscroll = '0 0 0';
	mlb_map_seconds = mlb_map_attempts = 0;
	if (!mlb_attempts)
		mlb_attempts = memalloc(sizeof(float) * 65);
	for (i = 0; i < 65; i = i + 1) mlb_attempts[i] = 0;
	strunzone(mlb_stats_who); mlb_stats_who = "";
	if (!mlb_open || cvar("rec_terms") < FS_TERMS_ONLINE) return;
	dir = cvar_string("lobby_dir");
	if (dir == "") return;
	mlb_aux_sent = time;
	mlb_course_req = Lob_NextReq();
	// Reuse the site's existing bounded course catalogue.
	url = strcat(dir, "/board/api/map?map=", uri_escape(mlb_map), "&track=0&leg=0&tier=ranked&style=", uri_escape(mlb_style));
	if (!uri_get(url, mlb_course_req)) { mlb_course_req = 0; mlb_course_failed = TRUE; }
	who = MH_Me();
	if (!MF_Hex(who, 12) && !MF_Hex(who, 8)) return;
	mlb_stats_who = strzone(who);
	mlb_time_req = Lob_NextReq();
	if (!uri_get(strcat(dir, "/api/board?player=", who, "&on=", uri_escape(mlb_map)), mlb_time_req)) mlb_time_req = 0;
};

// A progress link can point at a course with no times in any game yet.
// Keep that selection visible even when it isn't in the server's list.
void() Mlb_IncludeSelection =
{
	local float i;
	for (i = 0; i < mlb_lgn; i += 1)
		if (mlb_lgt[i] == mlb_track && mlb_lgl[i] == mlb_leg) break;
	if (i == mlb_lgn && i < MLB_LEGS)
	{
		mlb_lgt[i] = mlb_track; mlb_lgl[i] = mlb_leg;
		mlb_lgr[i] = mlb_lgm[i] = mlb_lgk[i] = mlb_lgx[i] = 0;
		mlb_lgn += 1;
	}
	mlb_legscroll_y = max(0, (i - 2) * MLB_LEG_H);
};

float(float id, float code, string body) Mlb_AuxReply =
{
	local int root, rows, row, activity;
	local float i, j, n, track, leg, courses;
	local string who;
	if (id != mlb_course_req && id != mlb_time_req) return FALSE;
	courses = (id == mlb_course_req);
	if (courses) mlb_course_req = 0; else mlb_time_req = 0;
	if (courses)
		mlb_course_failed = TRUE;       // until the list below is in: Mlb_LegsFromGroups takes over
	if (!mlb_open || code || strlen(body) > 262144) return TRUE;
	root = json_parse(body);
	if (!root) return TRUE;
	if (courses)
	{
		if (strcasecmp(json_get_string(json_find_object_child(root, "map")), mlb_map)
		    || strcmp(json_get_string(json_find_object_child(root, "style")), mlb_style))
		{
			json_free(root); return TRUE;
		}
		// P1199: every leg with times in this style, main first (rows come by track, leg).
		mlb_lgn = 1;
		mlb_lgt[0] = mlb_lgl[0] = mlb_lgr[0] = mlb_lgm[0] = mlb_lgk[0] = mlb_lgx[0] = 0;
		rows = json_find_object_child(root, "boards");
		n = json_get_length(rows);
		for (i = 0; i < min(4096, n); i = i + 1)
		{
			row = json_get_child_at_index(rows, i);
			if (strcmp(json_get_string(json_find_object_child(row, "style")), mlb_style)) continue;
			track = json_get_float(json_find_object_child(row, "track"));
			leg = json_get_float(json_find_object_child(row, "leg"));
			if (track < 0 || track > 64 || track != floor(track) || leg < 0 || leg > 256 || leg != floor(leg)) continue;
			j = (track == 0 && leg == 0) ? 0 : mlb_lgn;
			if (j == mlb_lgn)
			{
				if (mlb_lgn >= MLB_LEGS) continue;
				mlb_lgn = mlb_lgn + 1;
			}
			mlb_lgt[j] = track; mlb_lgl[j] = leg;
			mlb_lgr[j] = max(0, json_get_float(json_find_object_child(row, "n")));
			mlb_lgm[j] = max(0, json_get_float(json_find_object_child(row, "nm")));
			mlb_lgk[j] = max(0, json_get_float(json_find_object_child(row, "nk")));
			mlb_lgx[j] = max(0, json_get_float(json_find_object_child(row, "nt")));
		}
		mlb_course_known = TRUE;
		mlb_course_failed = FALSE;
		Mlb_IncludeSelection();
	}
	else
	{
		who = json_get_string(json_find_object_child(root, "who"));
		if (strcmp(MH_Me(), mlb_stats_who)
		    || strcmp(substring(who, 0, strlen(mlb_stats_who)), mlb_stats_who)
		    || strcasecmp(json_get_string(json_find_object_child(root, "on")), mlb_map))
		{
			json_free(root); return TRUE;
		}
		activity = json_find_object_child(root, "playtime");
		mlb_play_known = !strcmp(json_get_string(json_find_object_child(activity, "scope")), "steam_linked_game");
		mlb_map_seconds = max(0, json_get_float(json_find_object_child(activity, "map_seconds")));
		rows = json_find_object_child(activity, "attempts");
		n = json_get_length(rows);
		for (i = 0; i < min(1024, n); i = i + 1)
		{
			row = json_get_child_at_index(rows, i);
			track = json_get_float(json_find_object_child(row, "track"));
			leg = json_get_float(json_find_object_child(row, "leg"));
			if (track < 0 || track > 64 || track != floor(track) || leg != 0) continue;
			mlb_attempts[track] = max(0, json_get_float(json_find_object_child(row, "n")));
			mlb_map_attempts = mlb_map_attempts + mlb_attempts[track];
		}
	}
	json_free(root);
	return TRUE;
};

void(float track, float leg) Mlb_SetLeg =
{
	if (track == mlb_track && leg == mlb_leg) return;
	Mlb_NewScope();
	mlb_track = track; mlb_leg = leg; mlb_offset = mlb_focusrank = 0;
	mlb_focusms = 0i;
	strunzone(mlb_focuswho); mlb_focuswho = "";
	Mlb_Fetch(FALSE);
};

float(float mode) Mlb_ModeAllowed =
{
	return FS_ModeAllowed(mode, mlb_tab == MLB_T_OURS || mlb_tab == MLB_T_ALL,
	                      mlb_tab == MLB_T_KSF || mlb_tab == MLB_T_ALL);
};

float() Mlb_Mode;
void() Mlb_Normalize =
{
	if (Mlb_ModeAllowed(Mlb_Mode())) return;
	strunzone(mlb_style); mlb_style = strzone("clean");
};

void(float t) Mlb_SetTab =
{
	if (!mlb_open) return;
	if (t == mlb_tab) return;
	Mlb_NewScope();
	mlb_offset = mlb_focusrank = 0;
	mlb_focusms = 0i;
	strunzone(mlb_focuswho); mlb_focuswho = "";
	mlb_tab = mlb_lasttab = t;
	Mlb_Normalize();
	print(sprintf("^5board:^7 tab %s\n", Mlb_Tier(t)));
	Mlb_Fetch(FALSE);
	Mlb_AuxAsk();
};

// P1590: the board's mode (FS_MODE_*) from its style; segmented_sw and the like read as Segmented.
float() Mlb_Mode =
{
	if (!strcmp(mlb_style, "tas")) return FS_MODE_TAS;
	if (FS_BoardSegmented(mlb_style)) return FS_MODE_SEG;
	return FS_BoardDirection(mlb_style);
};

void(string style) Mlb_SetStyle =
{
	// P1590: the mode row's styles only; a segmented direction is no longer a board shown.
	if (strcmp(style, "tas") && strcmp(style, "segmented"))
	if (strcmp(style, FS_BoardStyle(FS_BoardDirection(style), FALSE))) return;
	if (!Mlb_ModeAllowed(!strcmp(style, "tas") ? FS_MODE_TAS : (FS_BoardSegmented(style) ? FS_MODE_SEG : FS_BoardDirection(style)))) return;
	if (!strcmp(style, mlb_style)) return;
	Mlb_NewScope();
	mlb_offset = mlb_focusrank = 0;
	mlb_focusms = 0i;
	strunzone(mlb_focuswho); mlb_focuswho = "";
	strunzone(mlb_style); mlb_style = strzone(style);
	Mlb_Fetch(FALSE);
	Mlb_AuxAsk();
};

void() Mlb_KsfMore =
{
	local string url;
	if (!mlb_open || cvar("rec_terms") < FS_TERMS_ONLINE) return;
	if (!strcmp(cvar_string("lobby_dir"), "") || FS_BoardSegmented(mlb_style)) return;
	if (time < mlb_kafter) return;
	if (mlb_kreq && time < mlb_kdead) return;
	mlb_kreq = Lob_NextReq(); mlb_kdead = time + MLB_DEADLINE; mlb_kafter = time + 10;
	url = sprintf("%s/api/board?fetch=1&ksfmore=1&map=%s&track=%g&leg=%g&style=%s",   // see cl_online.qc
	              cvar_string("lobby_dir"), uri_escape(mlb_map), mlb_track, mlb_leg, uri_escape(mlb_style));
	strunzone(mlb_kstate); mlb_kstate = strzone("asking");
	if (uri_get(url, mlb_kreq, "application/json", "{}")) return;
	mlb_kreq = 0;
	strunzone(mlb_kstate); mlb_kstate = strzone("failed");
};

// P1448: one source's queue state from a Fetch reply (cl_online.qc's Online_FetchWord).
string(float root, string src) Mlb_FetchWord =
{
	local float n;
	local string st;
	n = json_find_object_child(root, src);
	if (n <= 0 && src == "ksf") n = root;  // a pre-P1448 server's ksfmore reply is KSF's alone
	st = (n > 0) ? json_get_string(json_find_object_child(n, "state")) : "";
	if (st == "queued" || st == "partial") return "queued";
	if (st == "done" || st == "exhausted") return "up to date";
	if (st == "limited") return "at its limit";
	if (st == "busy") return "busy";
	return "not listed";
};

float mlb_race_req, mlb_race_deadline, mlb_race_n;
strbuf mlb_race_rows;
vector mlb_race_scroll;

float() Mlb_IsOpen = { return mlb_open && !mlb_suspended; };

void(string why) Mlb_Close =
{
	mlb_suspended = mlb_backprogress = mlb_backstats = mlb_backgame = FALSE;
	if (!mlb_open)
		return;
	if (mlb_race != "")
	{
		buf_del(mlb_race_rows);
		strunzone(mlb_map);
		mlb_map = mlb_race = "";
		mlb_race_req = mlb_open = 0;
		return;
	}
	Mlb_ClearRows();
	Mlb_ResetSummary();
	strunzone(mlb_viewer); mlb_viewer = "";
	strunzone(mlb_query); mlb_query = "";
	mlb_course_req = mlb_time_req = 0;
	strunzone(mlb_stats_who); mlb_stats_who = "";
	buf_del(mlb_brank);
	buf_del(mlb_bname);
	buf_del(mlb_btime);
	buf_del(mlb_bdate);
	buf_del(mlb_bwho);
	buf_del(mlb_bhand);
	buf_del(mlb_bms);
	buf_del(mlb_bsegs);
	buf_del(mlb_bx);
	Profile_Reset();                    // the search field and its list are the board's while it is up
	print(sprintf("^5board:^7 closed %s (%s)\n", mlb_map, why));
	strunzone(mlb_style);
	strunzone(mlb_map);
	mlb_map = "";
	strunzone(mlb_focuswho); mlb_focuswho = "";
	mlb_offset = mlb_focusrank = 0;
	mlb_focusms = 0i;
	mlb_open = FALSE;
};

void(string why) Mlb_Back =
{
	local float stats, game, progress;
	stats = mlb_backstats;
	progress = mlb_backprogress;
	game = mlb_backgame;
	Mlb_Close(why);
	if (stats)
	{
		menu_screen = SCREEN_STATS;
		if (progress) MStats_ReturnProgress();
	}
	else if (game && clientstate() == 2) m_close();
};

// Open on `t`, or on the last tab used when t is -1.  Already open on this map:
// just the tab.
void(string mapname, float t) Mlb_Open =
{
	if (mlb_suspended) Mlb_Close("another board");
	if (t < 0 || t >= MLB_NTABS)
		t = mlb_browsing ? mlb_lasttab : MLB_T_OURS;
	if (mlb_open)
	{
		if (mlb_race == "" && !strcmp(mapname, mlb_map) && mlb_track == 0 && mlb_leg == 0 && mlb_style == "clean")
		{
			Mlb_SetTab(t);
			return;
		}
		Mlb_Close("another map");
	}

	if (!mlb_browsing)
	{
		mlb_track = mlb_leg = mlb_offset = mlb_focusrank = 0;
		mlb_focusms = 0i;
		strunzone(mlb_focuswho); mlb_focuswho = "";
		mlb_style = strzone("clean");
	}
	mlb_map   = strzone(mapname);
	mlb_brank = buf_create();
	mlb_bname = buf_create();
	mlb_btime = buf_create();
	mlb_bdate = buf_create();
	mlb_bwho  = buf_create();
	mlb_bhand = buf_create();
	mlb_bms   = buf_create();
	mlb_bsegs = buf_create();
	mlb_bx    = buf_create();
	mlb_anyav = FALSE;
	mlb_open  = TRUE;
	mlb_tab   = mlb_lasttab = t;
	Mlb_Normalize();
	mlb_known = mlb_cksf = mlb_cmom = mlb_cours = 0;
	mlb_tzoff = Mlb_TzOff();
	Mlb_NewScope();
	// The screen's hover and the search box's focus go: keys would type under it.
	sui_reset_actions();
	Profile_Reset();
	print(sprintf("^5board:^7 opened %s on %s; dates are local, %g min from UTC\n",
	              mlb_map, Mlb_Tier(t), mlb_tzoff / 60));
	Mlb_Fetch(FALSE);
	Mlb_AuxAsk();
};

void(string mapname, string race) Mlb_OpenRace =
{
	local string dir;
	Mlb_Close("gamemode board");
	mlb_map = strzone(mapname);
	mlb_race = race;
	mlb_open = TRUE;
	mlb_race_rows = buf_create();
	mlb_race_n = 0;
	mlb_race_scroll = '0 0 0';
	mlb_race_req = 0;
	sui_reset_actions();
	if (substring(mapname, strlen(mapname) - 3, 3) == "_gs")
	{
		mlb_state = MLBS_IDLE;
		return;
	}
	if (cvar("rec_terms") < FS_TERMS_ONLINE)
	{
		mlb_state = MLBS_OFF;
		return;
	}
	dir = cvar_string("lobby_dir");
	if (dir == "")
	{
		mlb_state = MLBS_NODIR;
		return;
	}
	mlb_state = MLBS_FETCH;
	mlb_race_req = Lob_NextReq();
	mlb_race_deadline = time + 12;
	if (!uri_get(sprintf("%s/api/race-board?map=%s&race=%s", dir, uri_escape(mapname), race), mlb_race_req))
	{
		mlb_race_req = 0;
		mlb_state = MLBS_FAIL;
	}
};

void(int rows) Mlb_RaceRows =
{
	local int row;
	local float i, count, ms, place;
	local string nm;
	place = 0;
	count = min(20, json_get_length(rows));
	for (i = 0; i < count; ++i)
	{
		row = json_get_child_at_index(rows, i);
		ms = json_get_float(json_find_object_child(row, "millis"));
		if (ms < 1 || ms > 150000000) continue;
		nm = json_get_string(json_find_object_child(row, "name"));
		place += 1;
		bufstr_set(mlb_race_rows, mlb_race_n, sprintf("%2d   %d:%02d.%03d   %s", place,
		            floor(ms / 60000), floor(ms / 1000) % 60, ms % 1000, nm));
		mlb_race_n += 1;
	}
};

void(string body) Mlb_RaceReply =
{
	local int root, rows;
	root = json_parse(body);
	if (!root) return;
	if (!strcasecmp(json_get_string(json_find_object_child(root, "map")), mlb_map) &&
	    !strcmp(json_get_string(json_find_object_child(root, "race")), mlb_race))
	{
		Mlb_RaceRows(json_find_object_child(root, "rows"));
		// P3045: ahop times from before the new movement, a list of their own with places of their own
		rows = json_find_object_child(root, "old");
		if (json_get_length(rows) > 0)
		{
			if (!mlb_race_n)
			{
				bufstr_set(mlb_race_rows, 0, "No times with the new movement yet");
				mlb_race_n = 1;
			}
			bufstr_set(mlb_race_rows, mlb_race_n, "");
			bufstr_set(mlb_race_rows, mlb_race_n + 1, "Before the new movement");
			mlb_race_n += 2;
			Mlb_RaceRows(rows);
		}
		mlb_state = json_get_float(json_find_object_child(root, "timed")) ? MLBS_OK : MLBS_IDLE;
	}
	json_free(root);
};

void(float i, int row) Mlb_Row =
{
	local string s;
	local int ms;
	local float ev;

	bufstr_set(mlb_brank, i, ftos(json_get_float(json_find_object_child(row, "r"))));
	s = json_get_string(json_find_object_child(row, "name"));
	bufstr_set(mlb_bname, i, (s != "") ? s : "unknown");
	ms = json_get_integer(json_find_object_child(row, "ms"));
	bufstr_set(mlb_btime, i, Mlb_MsString(ms));
	bufstr_set(mlb_bms, i, (ms > 0i) ? Mlb_Itos(ms) : "");
	// A legacy service has no summary. Never substitute the first visible row.
	if (ms > 0i && json_get_float(json_find_object_child(row, "r")) == 1)
	if (mlb_refms == 0i)
	{
		mlb_refms = ms;
		strunzone(mlb_leader); mlb_leader = strzone(s);
	}
	if (mlb_focuswho == "" && mlb_focusrank > 0 && mlb_focusrank == stof(bufstr_get(mlb_brank, i))) mlb_focus = i;
	bufstr_set(mlb_bdate, i, Mlb_Date(json_get_integer(json_find_object_child(row, "when"))));
	// Patch 789: `av` is surfd saying the player has a picture (cl_online.qc's rule).
	s = json_get_string(json_find_object_child(row, "player"));
	if (s != "") s = substring(strtolower(digest_hex("SHA256", s)), 0, 12);
	bufstr_set(mlb_bhand, i, s);
	if (mlb_focuswho != "" && !strcmp(substring(s, 0, strlen(mlb_focuswho)), mlb_focuswho))
	if (mlb_focusms == 0i || ms == mlb_focusms) mlb_focus = i;
	bufstr_set(mlb_bwho, i, json_get_float(json_find_object_child(row, "av")) ? substring(s, 0, 8) : "");
	if (bufstr_get(mlb_bwho, i) != "") mlb_anyav = TRUE;
	ms = json_get_integer(json_find_object_child(row, "segs"));
	bufstr_set(mlb_bsegs, i, (ms > 0i) ? Mlb_Itos(ms) : "");
	ev = FS_NoevCode(json_get_string(json_find_object_child(row, "noev")));
	if (!ev)
	{
		ev = FS_NoevCode(json_get_string(json_find_object_child(row, "noevbug")));
		if (ev) ev = ev + 4;
	}
	bufstr_set(mlb_bx, i, sprintf("%s %g", Mlb_Itos(json_get_integer(json_find_object_child(row, "when"))),
	           (((json_get_float(json_find_object_child(row, "plat")) > PLAT_VERIFIED) ? MLB_M_LINUX : 0)
	            | ((json_get_float(json_find_object_child(row, "pad")) > 0) ? MLB_M_PAD : 0)) + ev * MLB_M_EV));
};

// P1879: the row's tags as the name draws them (`board` status lines).
string(float i, float f) Mlb_X;
float(float i) Mlb_Ev;
string(float i) Mlb_TagWords =
{
	local string t;
	t = (stof(Mlb_X(i, 1)) & MLB_M_LINUX) ? " Linux" : "";
	if (Mlb_Ev(i))
		t = sprintf("%s %s (%s)", t, FS_NoevTag(Mlb_Ev(i)), FS_NoevWord(Mlb_Ev(i)));
	return t;
};

void(string label, float i) Mlb_PrintRow =
{
	print(sprintf("^5board:^7   %s #%s %S %s %s%s\n", label, bufstr_get(mlb_brank, i),
	              bufstr_get(mlb_bname, i), bufstr_get(mlb_btime, i),
	              bufstr_get(mlb_bdate, i), Mlb_TagWords(i)));
};

void(float id, float code, float append) Mlb_Fail =
{
	if (append)
	{
		mlb_mfail = TRUE;
		mlb_mcode = code;
	}
	else
	{
		mlb_state = MLBS_FAIL;
		mlb_code  = code;
	}
	print(sprintf("^5board:^7 failed id %g (%s): code %g -- %s\n", id,
	              append ? "next page" : "first page", code, Mlb_Why(code)));
};

// P1107: the first `d` rows go; the rest move up, and the view and focus with them.
void(float d) Mlb_DropHead =
{
	local float k;
	if (d <= 0)
		return;
	d = min(d, mlb_n);
	for (k = d; k < mlb_n; k = k + 1)
	{
		bufstr_set(mlb_brank, k - d, bufstr_get(mlb_brank, k));
		bufstr_set(mlb_bname, k - d, bufstr_get(mlb_bname, k));
		bufstr_set(mlb_btime, k - d, bufstr_get(mlb_btime, k));
		bufstr_set(mlb_bdate, k - d, bufstr_get(mlb_bdate, k));
		bufstr_set(mlb_bwho, k - d, bufstr_get(mlb_bwho, k));
		bufstr_set(mlb_bhand, k - d, bufstr_get(mlb_bhand, k));
		bufstr_set(mlb_bms, k - d, bufstr_get(mlb_bms, k));
		bufstr_set(mlb_bsegs, k - d, bufstr_get(mlb_bsegs, k));
		bufstr_set(mlb_bx, k - d, bufstr_get(mlb_bx, k));
	}
	mlb_n = mlb_n - d;
	mlb_offset = mlb_offset + d;
	mlb_scroll_y = max(0, mlb_scroll_y - d * MLB_ROW_H);
	mlb_focus = (mlb_focus >= d) ? mlb_focus - d : -1;
	if (mlb_going) mlb_goto = max(0, mlb_goto - d);
	Mlb_Abandon(mlb_ureq);              // an earlier page asked before this is no longer above
	mlb_ureq = 0;
	mlb_ufail = FALSE;
	print(sprintf("^5board:^7 dropped the first %g rows: held %g from #%s\n", d, mlb_n, bufstr_get(mlb_brank, 0)));
};

// One reply to the first page or the next.  Rows land only where they continue
// the list (the reply's own offset); a page that does not is dropped.
void(float id, float code, string body, float append) Mlb_Page =
{
	local int root, rows, cnt;
	local float n, i, off, lim, got, imp, com;
	local string tier;

	if (code)
	{
		Mlb_Fail(id, code, append);
		return;
	}
	// A transfer that failed without a status arrives as 0 with no body.
	if (body == "")
	{
		Mlb_Fail(id, 0, append);
		return;
	}
	root = json_parse(body);
	if (!root)
	{
		Mlb_Fail(id, -1, append);
		return;
	}

	if (!json_find_object_child(root, "rows") ||
	    strcmp(json_get_string(json_find_object_child(root, "name")), mlb_query) ||
	    strcasecmp(json_get_string(json_find_object_child(root, "map")), mlb_map) ||
	    strcmp(json_get_string(json_find_object_child(root, "tier")), Mlb_ReqTier()) ||
	    strcmp(json_get_string(json_find_object_child(root, "style")), mlb_style) ||
	    json_get_float(json_find_object_child(root, "track")) != mlb_track ||
	    json_get_float(json_find_object_child(root, "leg")) != mlb_leg)
	{ json_free(root); Mlb_Fail(id, -1, append); return; }

	if (!append)
	if (mlb_near != "")
	{
		rows = json_find_object_child(root, "near");
		if (strcmp(json_get_string(json_find_object_child(rows, "who")), mlb_near)
		    || !json_get_float(json_find_object_child(rows, "found")))
		{
			strunzone(mlb_jumpnote);
			if (mlb_focusrank < 0) mlb_jumpnote = strzone("Could not locate the selected time.");
			else mlb_jumpnote = strzone(rows ? "No record of yours matches these filters." : "Jump to me is not available on this leaderboard yet.");
			strunzone(mlb_near); mlb_near = "";
			if (mlb_n > 0)
			{
				Mlb_Summary(root);
				mlb_state = MLBS_OK;
				json_free(root);
				return;
			}
			// No own time: still show the first page returned with the near miss.
		}
		else
		{
			// A tier click already names the exact time. A newer PB is not that time.
			if (mlb_focusrank >= 0 || strcmp(mlb_focuswho, mlb_near))
			{
				strunzone(mlb_focuswho); mlb_focuswho = strzone(mlb_near);
				mlb_focusrank = 0;
				mlb_focusms = json_get_integer(json_find_object_child(rows, "ms"));
			}
			Mlb_ClearRows();
			mlb_offset = json_get_float(json_find_object_child(root, "offset"));
		}
	}
	tier = json_get_string(json_find_object_child(root, "tier"));
	off  = json_get_float(json_find_object_child(root, "offset"));
	if (json_get_integer(json_find_object_child(root, "t")) > 0i) mlb_t = json_get_integer(json_find_object_child(root, "t"));
	rows = json_find_object_child(root, "rows");
	got  = json_get_length(rows);
	lim  = append ? mlb_mlim : MLB_PAGE;

	if (off != mlb_offset + mlb_n)
	{
		json_free(root);
		print(sprintf("^5board:^7 reply id %g: %s offset %g, but %g rows are held -- page dropped\n",
		              id, tier, off, mlb_n));
		Mlb_Fail(id, -1, append);
		return;
	}

	if (!append) Mlb_Summary(root);
	cnt = json_find_object_child(root, "counts");
	mlb_cksf  = json_get_float(json_find_object_child(cnt, "ksf"));
	mlb_cmom  = json_get_float(json_find_object_child(cnt, "momentum"));
	mlb_cours = json_get_float(json_find_object_child(cnt, "ranked"));
	imp = json_get_float(json_find_object_child(cnt, "imported"));
	com = mlb_community = json_get_float(json_find_object_child(cnt, "community"));
	mlb_known = TRUE;
	n = got;
	if (n > lim)
		n = lim;
	if (n > MLB_MAXROW)
		n = MLB_MAXROW;
	// P1107: at the cap the head goes, and the view moves up with what is left (Mlb_PageEarlier
	// brings it back).
	if (mlb_n + n > MLB_MAXROW)
		Mlb_DropHead(mlb_n + n - MLB_MAXROW);
	for (i = 0; i < n; i = i + 1)
		Mlb_Row(mlb_n + i, json_get_child_at_index(rows, i));
	json_free(root);

	// A full page: the server may hold more.
	mlb_n = mlb_n + n;
	mlb_more = (n >= lim);
	if (!append)
	{
		mlb_state = MLBS_OK;
		mlb_code  = 0;
		if (mlb_focus >= 0)
		{
			mlb_scroll_y = max(0, mlb_focus - 4) * MLB_ROW_H;
			print(sprintf("^5board:^7 profile time at #%s (%s ms)\n", bufstr_get(mlb_brank, mlb_focus), Mlb_Itos(mlb_focusms)));
		}
		else if (mlb_focuswho != "" || mlb_focusrank > 0)
		{
			strunzone(mlb_jumpnote); mlb_jumpnote = strzone("Selected time or rank not found. Showing nearby ranks.");
			print("^3board:^7 selected time changed or is no longer on this page; showing nearby ranks\n");
		}
	}

	print(sprintf("^5board:^7 reply id %g: %s offset %g rows %g -- held %g, more %g\n",
	              id, tier, off, got, mlb_n, mlb_more));
	print(sprintf("^5board:^7   counts CS:S %g momentum %g ranked %g (imported %g, community %g)\n",
	              mlb_cksf, mlb_cmom, mlb_cours, imp, com));
	if (n > 0)
	{
		Mlb_PrintRow("first", mlb_n - n);
		Mlb_PrintRow("last ", mlb_n - 1);
	}
};

// P1107: the earlier page lands above the rows held; the scroll moves with them, so the view
// stays where it was.  Only a whole page that ends where the held rows begin is taken.
void(float id, float code, string body) Mlb_PageEarlier =
{
	local int root, rows;
	local float n, i, k, off, keep, f;

	root = code ? 0i : json_parse(body);
	if (!root)
	{
		mlb_ufail = TRUE;
		print(sprintf("^5board:^7 earlier page id %g failed: code %g\n", id, code));
		return;
	}
	rows = json_find_object_child(root, "rows");
	off = json_get_float(json_find_object_child(root, "offset"));
	if (json_get_integer(json_find_object_child(root, "t")) > 0i) mlb_t = json_get_integer(json_find_object_child(root, "t"));
	n = json_get_length(rows);
	if (!json_find_object_child(root, "rows") ||
	    strcmp(json_get_string(json_find_object_child(root, "name")), mlb_query) ||
	    strcasecmp(json_get_string(json_find_object_child(root, "map")), mlb_map) ||
	    strcmp(json_get_string(json_find_object_child(root, "tier")), Mlb_ReqTier()) ||
	    strcmp(json_get_string(json_find_object_child(root, "style")), mlb_style) ||
	    json_get_float(json_find_object_child(root, "track")) != mlb_track ||
	    json_get_float(json_find_object_child(root, "leg")) != mlb_leg ||
	    off != mlb_offset - mlb_ulim || n != mlb_ulim)
	{
		json_free(root);
		mlb_ufail = TRUE;               // the board moved under the rows held: "reload from #1"
		print(sprintf("^5board:^7 earlier page id %g: offset %g rows %g, wanted %g rows -- dropped\n",
		              id, off, n, mlb_ulim));
		return;
	}
	// At the cap the tail goes, and Mlb_More asks for it again as the list is scrolled down.
	keep = min(mlb_n, MLB_MAXROW - n);
	if (keep < mlb_n)
	{
		Mlb_Abandon(mlb_mreq);
		mlb_mreq = 0;
		mlb_mfail = FALSE;
		mlb_more = TRUE;
		if (mlb_focus >= keep) mlb_focus = -1;
	}
	for (k = keep - 1; k >= 0; k = k - 1)
	{
		bufstr_set(mlb_brank, k + n, bufstr_get(mlb_brank, k));
		bufstr_set(mlb_bname, k + n, bufstr_get(mlb_bname, k));
		bufstr_set(mlb_btime, k + n, bufstr_get(mlb_btime, k));
		bufstr_set(mlb_bdate, k + n, bufstr_get(mlb_bdate, k));
		bufstr_set(mlb_bwho, k + n, bufstr_get(mlb_bwho, k));
		bufstr_set(mlb_bhand, k + n, bufstr_get(mlb_bhand, k));
		bufstr_set(mlb_bms, k + n, bufstr_get(mlb_bms, k));
		bufstr_set(mlb_bsegs, k + n, bufstr_get(mlb_bsegs, k));
		bufstr_set(mlb_bx, k + n, bufstr_get(mlb_bx, k));
	}
	f = mlb_focus;
	for (i = 0; i < n; i = i + 1)
		Mlb_Row(i, json_get_child_at_index(rows, i));
	json_free(root);
	if (f >= 0) mlb_focus = f + n;     // Mlb_Row may have matched in the new rows; the held one stands
	mlb_n = keep + n;
	mlb_offset = off;
	if (!mlb_suspended) sui_reset_actions();
	mlb_scroll_y = mlb_scroll_y + n * MLB_ROW_H;
	if (mlb_going) mlb_goto = mlb_goto + n;
	print(sprintf("^5board:^7 earlier page id %g: offset %g rows %g -- held %g from #%s\n",
	              id, off, n, mlb_n, bufstr_get(mlb_brank, 0)));
};

/*
  From m_lobby.qc's URI_Get_Callback, after the join's test and before the
  poll's.  TRUE when the id was one of ours, live or abandoned.
*/
// P1590: groups, as cl_groups.qc keeps them for the TAB board: every leg's seven cut
// times for this map and mode, and the player's own group per leg (surfd game_groups).
#define MLB_GMAX 64
float mlb_gt[MLB_GMAX], mlb_gl[MLB_GMAX], mlb_gg[MLB_GMAX], mlb_gx[MLB_GMAX], mlb_gsrc[MLB_GMAX];
float mlb_gms[448];                 // 7 a leg
float mlb_gn, mlb_greq, mlb_gsent, mlb_gat, mlb_gwait;
string mlb_gkey;

void() Mlb_GroupsNeed =
{
	local string key, url;

	key = strcat(strtolower(mlb_map), "|", mlb_style);
	if (mlb_greq && time - mlb_gsent > MLB_DEADLINE) { mlb_greq = 0; mlb_gwait = time + 30; }
	if (strcmp(key, mlb_gkey))
	{
		if (mlb_gkey != "") strunzone(mlb_gkey);
		mlb_gkey = strzone(key);
		mlb_gn = 0;
		mlb_greq = 0;
		mlb_gat = -1000;
		mlb_gwait = 0;
	}
	if (mlb_greq || time < mlb_gwait || time - mlb_gat < 120)
		return;
	if (cvar("rec_terms") < FS_TERMS_ONLINE || cvar_string("lobby_dir") == "")
		return;
	url = sprintf("%s/api/board?groups=%s&style=%s", cvar_string("lobby_dir"), uri_escape(mlb_map), uri_escape(mlb_style));
	if (MH_Me() != "")
		url = strcat(url, "&me=", MH_Me());
	mlb_greq = Lob_NextReq();
	mlb_gsent = time;
	if (!uri_get(url, mlb_greq))
	{
		mlb_greq = 0;
		mlb_gwait = time + 30;
	}
};

float(float reqid, float code, string body) Mlb_GroupsReply =
{
	local int root, legs, leg, ms, g;
	local float i, k, n, len;

	if (!mlb_greq || reqid != mlb_greq)
		return FALSE;
	mlb_greq = 0;
	root = 0;
	if (!code)
		root = json_parse(body);
	if (!root)
	{
		mlb_gwait = time + 30;
		return TRUE;
	}
	if (!strcmp(strcat(strtolower(json_get_string(json_find_object_child(root, "map"))), "|",
	                   json_get_string(json_find_object_child(root, "style"))), mlb_gkey))
	{
		legs = json_find_object_child(root, "legs");
		len = json_get_length(legs);         // a float first: MENU's min reads an int raw
		n = 0;
		for (i = 0; i < min(MLB_GMAX, len); i = i + 1)
		{
			leg = json_get_child_at_index(legs, i);
			ms = json_find_object_child(leg, "ms");
			k = json_get_length(ms);
			if (k != 7)
				continue;
			mlb_gt[n] = json_get_float(json_find_object_child(leg, "track"));
			mlb_gl[n] = json_get_float(json_find_object_child(leg, "leg"));
			mlb_gx[n] = json_get_float(json_find_object_child(leg, "x"));
			mlb_gsrc[n] = !strcmp(json_get_string(json_find_object_child(leg, "src")), "ksf");
			g = json_find_object_child(leg, "g");
			mlb_gg[n] = (g > 0) ? json_get_float(g) : -1;
			for (k = 0; k < 7; k = k + 1)
				mlb_gms[n * 7 + k] = json_get_float(json_get_child_at_index(ms, k));
			n = n + 1;
		}
		mlb_gn = n;
		mlb_gat = time;
		print(sprintf("^5board:^7 groups %s: %g legs\n", mlb_gkey, mlb_gn));
	}
	json_free(root);
	return TRUE;
};

float(float track, float leg) Mlb_GroupsLeg =
{
	local float i;

	for (i = 0; i < mlb_gn; i = i + 1)
		if (mlb_gt[i] == track && mlb_gl[i] == leg)
			return i;
	return -1;
};

float(float li, float ms) Mlb_GroupOf =
{
	local float k;

	if (li < 0 || ms <= 0)
		return -1;
	for (k = 0; k < 7; k = k + 1)
		if (ms <= mlb_gms[li * 7 + k])
			return k;
	return 7;
};

/*
  P1896: play.proto.bar forwards /api/board only (surfd/play.nginx), so the course list's
  /board/api/map is a 404 there and the sidebar held only the open leg and a retry. Once that
  ask has failed and the groups answer for this map and style is in, its legs are the list
  (every leg with a full set of cuts, main first; the open leg is kept). Their counts are
  unknown, so Mlb_DrawLegs leaves the count line off.
*/
void() Mlb_LegsFromGroups =
{
	local float i, j;

	if (mlb_course_known || mlb_course_req || !mlb_course_failed || mlb_greq || mlb_gat < 0)
		return;
	mlb_lgn = 1;
	mlb_lgt[0] = mlb_lgl[0] = mlb_lgr[0] = mlb_lgm[0] = mlb_lgk[0] = mlb_lgx[0] = 0;
	for (i = 0; i < mlb_gn; i = i + 1)
	{
		j = (mlb_gt[i] == 0 && mlb_gl[i] == 0) ? 0 : mlb_lgn;
		if (j == mlb_lgn)
		{
			if (mlb_lgn >= MLB_LEGS) continue;
			mlb_lgn = mlb_lgn + 1;
		}
		mlb_lgt[j] = mlb_gt[i]; mlb_lgl[j] = mlb_gl[i];
		mlb_lgr[j] = mlb_lgm[j] = mlb_lgk[j] = mlb_lgx[j] = 0;
	}
	mlb_course_known = TRUE;
	mlb_legs_grouped = TRUE;
	Mlb_IncludeSelection();
	print(sprintf("^5board:^7 legs from groups: %g\n", mlb_lgn));
};

float(float reqid, float code, string body) Mlb_Reply =
{
	local float k;
	local int root;

	if (!reqid)
		return FALSE;
	if (reqid == mlb_race_req)
	{
		mlb_race_req = 0;
		mlb_state = MLBS_FAIL;
		if (!code) Mlb_RaceReply(body);
		return TRUE;
	}
	if (Mlb_AuxReply(reqid, code, body)) return TRUE;
	if (Mlb_GroupsReply(reqid, code, body)) return TRUE;
	if (mlb_kreq)
	if (reqid == mlb_kreq)
	{
		mlb_kreq = 0;
		strunzone(mlb_kstate); mlb_kstate = strzone("failed");
		if (code == 0 || code == 202)
		{
			root = json_parse(body);
			if (root > 0)   // json_parse answers 0 for bad input
			{
				strunzone(mlb_kstate);
				mlb_kstate = strzone(sprintf("CS:S %s, Momentum %s",
				                             Mlb_FetchWord(root, "ksf"), Mlb_FetchWord(root, "momentum")));
				json_free(root);
			}
		}
		else if (code == 404)
		{
			strunzone(mlb_kstate); mlb_kstate = strzone("neither CS:S nor Momentum lists this leg");
		}
		else if (code == 429)
		{
			strunzone(mlb_kstate); mlb_kstate = strzone("busy, try again in a minute");
		}
		print(sprintf("^5board:^7 fetch %s (code %g); refresh after the background crawl\n", mlb_kstate, code));
		return TRUE;
	}
	if (mlb_req)
	if (reqid == mlb_req)
	{
		mlb_req = 0;
		Mlb_Page(reqid, code, body, FALSE);
		if (!code)
		if (mlb_state == MLBS_OK)
		if (Mlb_CPlain())
			Mlb_CPut(Mlb_CKey(mlb_tab), body);
		return TRUE;
	}
	if (mlb_preq)
	if (reqid == mlb_preq)
	{
		mlb_preq = 0;
		if (!code)
		if (strlen(body) < 1048576)
		{
			root = json_parse(body);
			if (root)
			{
				if (json_find_object_child(root, "rows"))
				if (!strcmp(json_get_string(json_find_object_child(root, "name")), ""))
				if (!strcmp(mlb_pkey, sprintf("%s %g %g %s %s %s", strtolower(json_get_string(json_find_object_child(root, "map"))),
				    json_get_float(json_find_object_child(root, "track")), json_get_float(json_find_object_child(root, "leg")),
				    json_get_string(json_find_object_child(root, "tier")), json_get_string(json_find_object_child(root, "style")), mlb_viewer)))
					Mlb_CPut(mlb_pkey, body);
				json_free(root);
			}
		}
		return TRUE;
	}
	if (mlb_mreq)
	if (reqid == mlb_mreq)
	{
		mlb_mreq = 0;
		Mlb_Page(reqid, code, body, TRUE);
		return TRUE;
	}
	if (mlb_ureq)
	if (reqid == mlb_ureq)
	{
		mlb_ureq = 0;
		Mlb_PageEarlier(reqid, code, body);
		return TRUE;
	}
	for (k = 0; k < MLB_DROPS; k = k + 1)
		if (mlb_drop[k] == reqid)
		{
			mlb_drop[k] = 0;
			print(sprintf("^5board:^7 dropped the reply to id %g (code %g): its tab or panel is gone\n",
			              reqid, code));
			return TRUE;
		}
	return FALSE;
};

// Called even without menu focus: consume browse data and expire pending replies.
// Once the first page is up: one other tab's first page, asked ahead (Mlb_Poll).
void() Mlb_Ahead =
{
	local float t, i;
	local string url, key;

	if (mlb_preq)
	{
		if (time - mlb_psent > MLB_DEADLINE)
		{
			Mlb_Abandon(mlb_preq);
			mlb_preq = 0;
		}
		return;
	}
	if (mlb_state != MLBS_OK || !Mlb_CPlain() || strcmp(mlb_style, "clean"))
		return;
	if (time < mlb_pt || cvar("rec_terms") < FS_TERMS_ONLINE || cvar_string("lobby_dir") == "")
		return;
	for (t = 0; t < MLB_NTABS; t = t + 1)
	{
		if (t == mlb_tab)
			continue;
		key = Mlb_CKey(t);
		i = Mlb_CFind(key);
		if (i >= 0)
		if (time - mlb_ct[i] < MLB_CFRESH)
			continue;
		url = strcat(sprintf("%s/api/board?map=%s&track=%g&leg=%g&tier=%s&style=%s",
		              cvar_string("lobby_dir"), uri_escape(mlb_map), mlb_track, mlb_leg, Mlb_Tier(t), uri_escape(mlb_style)),
		              sprintf("&limit=%g&offset=0", MLB_PAGE));
		url = Mlb_QueryURL(url);
		mlb_preq = Lob_NextReq();
		mlb_psent = time;
		mlb_pt = time + 0.4;
		if (mlb_pkey != "") strunzone(mlb_pkey);
		mlb_pkey = strzone(key);
		if (!uri_get(url, mlb_preq))
		{
			mlb_preq = 0;
			mlb_pt = time + 30;
		}
		return;
	}
};

void() Mlb_PollRequest;
void() Mlb_Poll =
{
	local float id;

	Mlb_PollRequest();
	if (mlb_race != "") return;
	if (mlb_suspended && menu_screen != SCREEN_STATS) Mlb_Close("left profile");
	if (Mlb_IsOpen())
	{
		if (strcmp(mlb_viewer, MH_Me()))
		{
			// The local identity can land after a profile seek. Keep that
			// selection or explicit range; only default opens should re-centre.
			Mlb_ClearRows();
			Mlb_ResetSummary();
			strunzone(mlb_viewer); mlb_viewer = strzone(MH_Me());
			mlb_compare = mlb_findat = 0;
			if (!mlb_focusrank && !mlb_restoring)
			{
				strunzone(mlb_focuswho); mlb_focuswho = "";
				mlb_focusms = 0i; mlb_offset = 0;
			}
			Mlb_Fetch(FALSE);
			Mlb_AuxAsk();
		}
		Mlb_Ahead();
	}

	if (mlb_req)
	if (time - mlb_sent > MLB_DEADLINE)
	{
		id = mlb_req;
		Mlb_Abandon(id);
		mlb_req = 0;
		Mlb_Fail(id, -2, FALSE);
	}
	if (mlb_mreq)
	if (time - mlb_msent > MLB_DEADLINE)
	{
		id = mlb_mreq;
		Mlb_Abandon(id);
		mlb_mreq = 0;
		Mlb_Fail(id, -2, TRUE);
	}
	if (time - mlb_aux_sent > MLB_DEADLINE) mlb_course_req = mlb_time_req = 0;
	if (mlb_ureq)
	if (time - mlb_usent > MLB_DEADLINE)
	{
		Mlb_Abandon(mlb_ureq);
		mlb_ureq = 0;
		mlb_ufail = TRUE;
	}
};

// The podium wears the theme's butter, silver and peach.

// The row's "<when> <marks>" (mlb_bx): field 0 the server's `when`, 1 the MLB_M_* bits.
string(float i, float f) Mlb_X =
{
	local string s;
	local float k;
	s = bufstr_get(mlb_bx, i);
	k = strstrofs(s, " ", 0);
	if (k < 0) return f ? "0" : s;
	return f ? substring(s, k + 1, -1) : substring(s, 0, k);
};

// P1879: the row's evidence as an FS_NoevCode (0 none, below 0 the upload-lost notice).
float(float i) Mlb_Ev =
{
	local float e;
	e = floor(stof(Mlb_X(i, 1)) / MLB_M_EV);
	return (e > 4) ? 4 - e : e;
};

// P1615: "" when the row has no count (not segmented, or no recording on the board).
string(float i) Mlb_SegTip =
{
	local string s;
	s = bufstr_get(mlb_bsegs, i);
	if (!strcmp(s, ""))
		return "";
	return strcmp(s, "1") ? strcat(s, " segments") : "1 segment";
};

// The name's tooltip: segments, then the in-game board's platform words (Scores_OnlineTip).
string(float i) Mlb_NameTip =
{
	local string t;
	local float m;
	t = Mlb_SegTip(i);
	m = stof(Mlb_X(i, 1));
	if (m & MLB_M_LINUX) t = strcat(PLAT_LINUX_TIP, strcmp(t, "") ? "\n" : "", t);   // P1879: the site's words
	if (m & MLB_M_PAD) t = strcat("Controller", strcmp(t, "") ? "\n" : "", t);
	if (Mlb_Ev(i)) t = strcat(t, strcmp(t, "") ? "\n" : "", FS_NoevTip(Mlb_Ev(i)));
	return t;
};

// AGE: both ends the server's (the reply's `t` less the row's `when`), as cl_online.qc's Online_AgeString.
string(float i) Mlb_Age =
{
	local int w;
	local float a;
	w = Mlb_Stoi(Mlb_X(i, 0));
	if (w <= 0i || mlb_t <= 0i || mlb_t < w)
		return "--";
	a = (float)(mlb_t - w);
	if (a < 120) return "now";
	if (a < 3600) return sprintf("%gm", floor(a / 60));
	if (a < 86400) return sprintf("%gh", floor(a / 3600));
	if (a < 86400 * 365) return sprintf("%gd", floor(a / 86400));
	return sprintf("%gy", floor(a / (86400 * 365)));
};

// The row is this menu's own player (MH_Me: a 12-hex handle or an 8-hex mark).
float(float i) Mlb_IsMe =
{
	local string me, h;
	me = MH_Me();
	h = bufstr_get(mlb_bhand, i);
	if (me == "" || h == "")
		return FALSE;
	return !strcmp(substring(h, 0, strlen(me)), me);
};

#include "m_board_tools.qc"

// Column edges for a table `rw` wide, cl_scores.qc Scores_Cols's: rank/time/delta right edges,
// owner and age left edges. The owner takes the slack.
float mlb_c_rank, mlb_c_owner, mlb_c_ownw, mlb_c_time, mlb_c_delta, mlb_c_age, mlb_cw;
void(float rw) Mlb_Cols =
{
	local float g, x;
	g = mlb_cw * (rw < mlb_cw * 49 ? 0.7 : 1.5);
	x = mlb_cw * 0.8;
	mlb_c_rank = x + mlb_cw * 5.5;
	x = mlb_c_rank + mlb_cw;
	mlb_c_owner = x;
	mlb_c_ownw = max(mlb_cw * 7, rw - mlb_cw * (rw < mlb_cw * 49 ? 27 : 38));
	x = x + mlb_c_ownw + g + mlb_cw * 8.5;
	mlb_c_time = x;
	x = x + g + mlb_cw * 9;
	mlb_c_delta = x;
	mlb_c_age = (rw < mlb_cw * 49) ? 0 : x + g * 1.6;
};

// One row, laid out as the in-game online board's (Scores_DrawOnlineRows).  -> the row was clicked.
float(vector lp, float i, float rw) Mlb_DrawRow =
{
	local float d, li, g, gp, m, av, hot, click, tw, has, tip, x, lw, ew;
	local string s, id, et, ref;
	local int ms, target;
	local vector nc;

	d = lp_y + (uk_rowh - uk_tm) * 0.5;
	has = (bufstr_get(mlb_bhand, i) != "");
	// P1206: keyed by player and rank, not row: a page landing mid-click shifts the rows.
	id = strcat("mlb_row", bufstr_get(mlb_bhand, i), "_", bufstr_get(mlb_brank, i));
	// Every hit area first: the name's (its tooltip) and the time's (P1615 segments) sit over the row's.
	sui_action_element(lp, [rw, uk_rowh], id, sui_noop);
	tip = (Mlb_NameTip(i) != "");
	if (tip)
		sui_action_element([lp_x + mlb_c_owner, lp_y], [mlb_c_ownw, uk_rowh], strcat(id, "_n"), sui_noop);
	Font_Set(ui_font_mono);
	s = bufstr_get(mlb_btime, i);
	tw = UK_TextW(s, uk_tm);
	if (strcmp(bufstr_get(mlb_bsegs, i), ""))
		sui_action_element([lp_x + mlb_c_time - tw, lp_y], [tw, uk_rowh], strcat(id, "_t"), sui_noop);
	hot = (sui_is_hovered(id) || sui_is_hovered(strcat(id, "_n")) || sui_is_hovered(strcat(id, "_t")));
	hot = (hot && has);
	click = (sui_is_released(id) || sui_is_released(strcat(id, "_n")) || sui_is_released(strcat(id, "_t")));
	click = (click && has);
	if (tip) sui_tooltip_for(strcat(id, "_n"), Mlb_NameTip(i), 2);
	sui_tooltip_for(strcat(id, "_t"), Mlb_SegTip(i), 2);

	ref = strcat(id, "_ref");
	if (bufstr_get(mlb_bms, i) != "")
	{
		sui_action_element([lp_x + mlb_c_time + mlb_cw * 0.4, lp_y], [mlb_c_delta - mlb_c_time, uk_rowh], ref, sui_noop);
		sui_tooltip_for(ref, "Compare this board to this time", 2);
		if (sui_is_released(ref))
		{
			mlb_pickrank = stof(bufstr_get(mlb_brank, i));
			mlb_pickms = Mlb_Stoi(bufstr_get(mlb_bms, i));
			mlb_compare = 2;
			click = FALSE;
		}
	}
	if (i == mlb_focus)
		UK_RowBar(lp, rw, uk_rowh, ceil(mlb_cw * 0.6), SUI_THEME_SELECTED, 0.85);
	else if (!mlb_focusrank && Mlb_IsMe(i))
		UK_RowBar(lp, rw, uk_rowh, ceil(mlb_cw * 0.6), SUI_THEME_SELECTED, 0.45);
	if (hot)
		UK_RowBar(lp, rw, uk_rowh, ceil(mlb_cw * 0.6), SUI_THEME_HOVER, 1);
	// P1590: the row's group as a strip at its left edge.
	li = Mlb_GroupsLeg(mlb_track, mlb_leg);
	g = Mlb_GroupOf(li, stof(bufstr_get(mlb_bms, i)));
	if (g >= 0)
		sui_fill([lp_x + 2, lp_y + 3], [3, uk_rowh - 6], FS_GroupColour(g), 0.9, 0);

	UK_Rank(lp_x + mlb_c_rank, lp_y, d, uk_rowh, mlb_cw, uk_tm, stof(bufstr_get(mlb_brank, i)), 1, TRUE);
	UK_TextR([lp_x + mlb_c_time, d], uk_tm, s, SUI_THEME_TEXT, 1);
	s = bufstr_get(mlb_bms, i);
	ms = Mlb_Stoi(s);
	target = Mlb_Reference();
	nc = (ms > target) ? SUI_THEME_BAD : SUI_THEME_GOOD;
	if (ms <= 0i || target <= 0i) nc = SUI_THEME_DIM;
	if (sui_is_hovered(ref)) nc = SUI_THEME_ACCENT;
	UK_TextR([lp_x + mlb_c_delta, d], uk_tm, Mlb_Gap(ms, target), nc, 0.9);
	Font_Set(ui_font_ui);

	// The owner: a picture where surfd has one, else the name's letter, so the names stay a column.
	av = uk_rowh - 4;
	s = bufstr_get(mlb_bwho, i);
	m = FALSE;
	if (s != "")
		m = MP_Draw([lp_x + mlb_c_owner, lp_y + 2], av, s, 1);
	UK_Face([lp_x + mlb_c_owner, lp_y + 2], av, m, bufstr_get(mlb_bname, i));
	m = stof(Mlb_X(i, 1));
	nc = SUI_THEME_TEXT;
	if (mlb_focusrank ? (i == mlb_focus) : Mlb_IsMe(i)) nc = SUI_THEME_GOOD;
	if (m & MLB_M_LINUX) nc = MLB_LINUX;        // P1603: over "mine", whose row fill still says so
	if (m & MLB_M_PAD) nc = MLB_PADCOL;         // P1694
	if (hot) nc = SUI_THEME_ACCENT;
	// P1879: "Linux" and the evidence tag after the name, as the in-game board's (Scores_HelpTag); the name gives way.
	lw = (m & MLB_M_LINUX) ? UK_TextW(" Linux", uk_ts) : 0;
	et = FS_NoevTag(Mlb_Ev(i));
	ew = (et != "") ? UK_TextW(strcat(" ", et), uk_ts) : 0;
	if (lw + ew + av + mlb_cw * 5 > mlb_c_ownw) lw = 0;
	if (ew + av + mlb_cw * 5 > mlb_c_ownw) ew = 0;
	x = lp_x + mlb_c_owner + av + ceil(mlb_cw * 0.6);
	s = UK_Fit(bufstr_get(mlb_bname, i), max(mlb_cw * 4, mlb_c_ownw - av - mlb_cw - lw - ew), uk_t);
	UK_Text([x, d], uk_t, s, nc, 0.9);
	x = x + UK_TextW(s, uk_t);
	if (lw > 0)
		UK_Text([x, d + (uk_t - uk_ts) * 0.5], uk_ts, " Linux", MLB_LINUX, 0.9);
	if (ew > 0)
		UK_Text([x + lw, d + (uk_t - uk_ts) * 0.5], uk_ts, strcat(" ", et), SUI_THEME_DIM, (Mlb_Ev(i) < 0) ? 0.6 : 0.9);
	if (mlb_c_age) UK_Text([lp_x + mlb_c_age, d], uk_t, Mlb_Age(i), SUI_THEME_DIM, 0.9);

	// P1590: a line in the new group's colour where the group changes, its pill at the right.
	gp = (i > 0) ? Mlb_GroupOf(li, stof(bufstr_get(mlb_bms, i - 1))) : -1;
	if (g >= 0)
	if (gp >= 0)
	if (gp != g && !mlb_friends && !strcmp(mlb_query, ""))
	{
		sui_fill([lp_x, lp_y - 1], [rw, 2], FS_GroupColour(g), 0.95, 0);
		if (mlb_c_age) UK_Tag(lp_x + rw - mlb_cw, lp_y, uk_ts, FS_GroupName(g), FS_GroupColour(g));
	}
	return click;
};

// The row after the last one held: what comes next, or why nothing does.
void(vector lp, float rw) Mlb_DrawTail =
{
	local vector tp;

	tp = [lp_x + mlb_c_owner, lp_y + (uk_rowh - uk_t) * 0.5];
	if (mlb_mfail)
	{
		UK_Text(tp, uk_t, UK_Fit(strcat("could not load more: ", Mlb_Why(mlb_mcode)), rw - mlb_c_owner - uk_t * 7, uk_t),
		        SUI_THEME_BAD, 1);
		if (UK_Chip("mlb_retry2", [lp_x + rw - uk_t * 5.5, lp_y + (uk_rowh - uk_chiph) * 0.5], [uk_t * 5, uk_chiph],
		            "retry", uk_ts, FALSE))
			Mlb_Retry();
	}
	else if (mlb_mreq || mlb_more)
		UK_Text(tp, uk_t, "loading...", SUI_THEME_DIM, 1);
	else
		UK_Text(tp, uk_t, "end of the list", SUI_THEME_DIM, 1);
};

// Everything but a list: off, unset, failed, asking, or a board with no times.
void(vector p, float w) Mlb_DrawBody =
{
	if (mlb_state == MLBS_OFF)
	{
		UK_Empty(p, w, uk_t, "the online terms have not been accepted",
		         "leaderboards come from a server, which needs the online terms", SUI_THEME_DIM);
		if (UK_Chip("mlb_terms", p + [0, uk_t * 4], [uk_t * 9, uk_chiph], "read the terms", uk_ts, FALSE))
			menu_screen = SCREEN_TERMS;     // m_draw closes the panel off this screen
	}
	else if (mlb_state == MLBS_NODIR)
		UK_Empty(p, w, uk_t, "this install is not pointed at a leaderboard",
		         "lobby_dir is empty -- set it to a directory, e.g. https://play.proto.bar", SUI_THEME_DIM);
	else if (mlb_state == MLBS_FAIL)
	{
		UK_Empty(p, w, uk_t, Mlb_Why(mlb_code), strcat("asked ", cvar_string("lobby_dir")), SUI_THEME_BAD);
		if (UK_Chip("mlb_retry", p + [0, uk_t * 4], [uk_t * 5, uk_chiph], "retry", uk_ts, FALSE))
			Mlb_Retry();
	}
	else if (mlb_state == MLBS_OK)
		UK_Empty(p, w, uk_t, Mlb_EmptyLine(), "", SUI_THEME_DIM);
	else
		UK_Empty(p, w, uk_t, "asking the leaderboard...", "", SUI_THEME_DIM);
};

// The legs, a sidebar (the in-game board's "sb_legs"): name, then this tab's count.
void(vector p, vector ls) Mlb_DrawLegs =
{
	local vector lp, rs;
	local float idx, on, hot, c;
	local string id, s;

	rs = [ls_x - ceil(mlb_cw), max(uk_rowh, ceil(uk_t + uk_ts + 8))];
	if (!mlb_course_known)
	{
		UK_Text(p + [mlb_cw, 4], uk_t, (mlb_course_req || mlb_greq) ? "loading..." : Mlb_LegName(mlb_track, mlb_leg),
		        SUI_THEME_DIM, 1);
		if (!mlb_course_req && !mlb_greq && cvar("rec_terms") >= FS_TERMS_ONLINE && cvar_string("lobby_dir") != "")
		if (UK_Chip("mlb_legs_retry", p + [mlb_cw, uk_t * 2.5], [uk_t * 5, uk_chiph], "retry", uk_ts, FALSE))
			Mlb_AuxAsk();
		return;
	}
	sui_list_view_begin("mlb_legs", p, ls, rs, mlb_lgn, mlb_legscroll, [0, ceil(mlb_cw)]);
	lp = '0 0 0';
	for (idx = sui_list_item(lp); idx > -1; idx = sui_list_item(lp))
	{
		id = sprintf("mlb_leg%g", idx);
		sui_action_element(lp, rs, id, sui_noop);
		on = (mlb_lgt[idx] == mlb_track && mlb_lgl[idx] == mlb_leg);
		hot = sui_is_hovered(id);
		if (on || hot)
			sui_roundbox(lp + '0 1 0', rs - '0 2 0', ceil(mlb_cw * 0.6), on ? SUI_THEME_SELECTED : SUI_THEME_HOVER, 1);
		UK_Text(lp + [mlb_cw, mlb_legs_grouped ? floor((rs_y - uk_t) * 0.5) : 2], uk_t,
		        UK_Fit(Mlb_LegName(mlb_lgt[idx], mlb_lgl[idx]), rs_x - mlb_cw * 5, uk_t),
		        on ? SUI_THEME_ACCENT : (hot ? SUI_THEME_TEXT : SUI_THEME_DIM), 1);
		if (!mlb_legs_grouped)       // a grouped list knows the legs, not this tab's counts
		{
			c = Mlb_LegCount(idx, mlb_tab);
			s = (c > 0) ? sprintf("%g %s", c, (c == 1) ? "time" : "times") : "no times";
			UK_Text(lp + [mlb_cw, uk_t + 4], uk_ts, s, on ? SUI_THEME_TEXT : SUI_THEME_MUTED, 1);
		}
		c = Mlb_GroupsLeg(mlb_lgt[idx], mlb_lgl[idx]);       // P1590: your group here
		if (c >= 0)
		if (mlb_gg[c] >= 0)
		if (mlb_gg[c] <= 6)
			UK_Tag(lp_x + rs_x - mlb_cw * 0.6, lp_y + rs_y * 0.5, uk_ts, FS_GroupName(mlb_gg[c]), FS_GroupColour(mlb_gg[c]));
		if (sui_is_released(id)) Mlb_SetLeg(mlb_lgt[idx], mlb_lgl[idx]);
	}
	sui_list_view_end();
};

/*
  Over the create screen, from m_draw, which has already struck that screen's
  controls from sui's hit list, so the rows, wheel and keys under the panel are
  dead while it is up.
  P1896: the in-game board's panel (cl_scores.qc Scores_Draw), drawn with the kit at its 1080p type:
  title and player search; the game tabs; the mode row; legs beside # / player / time / delta / age;
  a footer of counts and keys. Scrolling is the paging (Mlb_More, Mlb_Earlier).
*/
void(vector screensize) Mlb_DrawRace =
{
	local vector p, sz, lp;
	local float w, h, idx, closeit;
	local string msg, sub;
	UK_Scale(16);
	w = min(720, screensize_x - 48);
	h = min(570, screensize_y - 48);
	sz = [w, h];
	p = (screensize - sz) * 0.5;
	UK_WindowBegin(screensize, p, sz, "", SUI_THEME_TEXT);
	UK_Text([16, 15], uk_tt, Lob_RaceLabel(mlb_race), SUI_THEME_TEXT, 1);
	closeit = UK_Chip("mlb_raceclose", [w - 90, 16], [74, 27], "close", uk_ts, FALSE);
	UK_Text([16, 50], uk_t, UK_Fit(mlb_map, w - 32, uk_t), SUI_THEME_TEXT, 1);
	if (mlb_race_req && time >= mlb_race_deadline)
	{
		mlb_race_req = 0;
		mlb_state = MLBS_FAIL;
	}
	if (mlb_state == MLBS_OK && mlb_race_n)
	{
		UK_Text([16, 78], uk_ts, "Main track | Server-timed personal bests (not replay-verified)", SUI_THEME_DIM, 1);
		sui_list_view_begin("mlb_racelist", [16, 105], [w - 32, h - 120], [w - 32, 26],
		                    mlb_race_n, mlb_race_scroll, [0, 8]);
		lp = '0 0 0';
		for (idx = sui_list_item(lp); idx >= 0; idx = sui_list_item(lp))
			UK_Text(lp, uk_t, UK_Fit(bufstr_get(mlb_race_rows, idx), w - 50, uk_t), SUI_THEME_TEXT, 1);
		sui_list_view_end();
	}
	else
	{
		sub = "";
		if (mlb_state == MLBS_IDLE)
		{
			msg = "This map is untimed in this gamemode";
			sub = substring(mlb_map, strlen(mlb_map) - 3, 3) == "_gs" ?
				"GoldSrc buttons aren't connected to the lobby timer." : "No lobby timing zones are available.";
		}
		else if (mlb_state == MLBS_OK) msg = "No main-track times yet";
		else if (mlb_state == MLBS_FETCH) msg = "Loading leaderboard...";
		else if (mlb_state == MLBS_OFF) msg = "Online consent is needed to read lobby times";
		else if (mlb_state == MLBS_NODIR) msg = "No lobby directory is configured";
		else msg = "Couldn't load leaderboard";
		UK_Empty([16, 93], w - 32, uk_t, msg, sub, SUI_THEME_DIM);
	}
	UK_WindowEnd();
	if (closeit) Mlb_Back("close button");
};

void(vector screensize) Mlb_Draw =
{
	local vector p, sz, rp, rs, lp;
	local float w, h, x, t, k, idx, on, ksffetch, closeit, sidew, segw, chipw, fetchw, pfw, rw, listh, pick;
	local float ytabs, ymode, yhead, ylist, yfoot, yc, cw, rows, actual;
	local string s, who;

	if (!mlb_open)
		return;
	if (mlb_race != "")
	{
		Mlb_DrawRace(screensize);
		return;
	}
	who = "";
	Mlb_Poll();
	Mlb_GroupsNeed();
	Mlb_LegsFromGroups();
	Profile_Frame();                    // the search field's asks (cl_profile.qc)

	UK_Scale((screensize_x < 660 || screensize_y < 510) ? 13 : 16);
	uk_rowh = MLB_ROW_H;                // the list view's and the paging maths' row, whatever a font ladder gives
	Font_Set(ui_font_mono);
	mlb_cw = uk_tm * 0.6;               // cl_scores.qc's SB_EM
	Font_Set(ui_font_ui);
	cw = mlb_cw;
	sidew = UK_TextW("TRACK", uk_ts);
	for (idx = 0; idx < mlb_lgn; idx = idx + 1)
		sidew = max(sidew, UK_TextW(Mlb_LegName(mlb_lgt[idx], mlb_lgl[idx]), uk_t));
	sidew = ceil(max(cw * 15, sidew + cw * 3 + UK_TagW("G7", uk_ts)));
	segw = ceil(cw * 11.5);
	chipw = ceil(cw * 8.5);

	w = min(screensize_x - (screensize_x < 740 ? 8 : 48), 1100);
	h = min(screensize_y - (screensize_y < 560 ? 8 : 48), 780);
	segw = min(segw, floor((w - 2 * uk_pad - chipw - 84) / 3));
	if (w < 600) sidew = min(sidew, 105);
	if (w < 510) uk_gap = 3;
	p = [floor((screensize_x - w) * 0.5), floor((screensize_y - h) * 0.5)];
	sz = [w, h];
	UK_WindowBegin(screensize, p, sz, "", SUI_THEME_TEXT);

	// Closed at the end: the rows below still read the buffers a close frees.
	closeit = FALSE;
	pick = -1;

	// ---- the title, its search and the way out ----------------------------------
	x = w - uk_pad - chipw;
	if (UK_Chip("mlb_close", [x, uk_pad + (uk_ctlh - uk_chiph) * 0.5 - 3], [chipw, uk_chiph], "close", uk_ts, FALSE))
		closeit = TRUE;
	pfw = min(cw * 26, w - uk_pad * 5 - chipw * 2 - min(w * 0.38, UK_TextW(mlb_map, uk_tt)));
	if (pfw < cw * 14) pfw = min(cw * 14, w - uk_pad * 4 - chipw * 2 - 100);
	if (pfw < cw * 10) pfw = 0;
	if (pfw)
	{
		x = x - uk_pad * 0.5 - pfw;
		Profile_Field("pf_qm", [x, uk_pad - 3], [pfw, uk_ctlh], uk_t);
	}
	x = x - uk_pad * 0.5 - chipw;
	if (UK_Chip("mlb_me", [x, uk_pad + (uk_ctlh - uk_chiph) * 0.5 - 3], [chipw, uk_chiph], "my profile", uk_ts, FALSE))
		who = "me";
	UK_Text([uk_pad, uk_pad], uk_tt, UK_Fit(mlb_map, x - uk_pad * 2, uk_tt), SUI_THEME_TEXT, 1);

	// ---- the games, one control; what refreshes them, to its right ------------
	ytabs = UK_WindowTop();
	ksffetch = (mlb_tab != MLB_T_OURS && !FS_BoardSegmented(mlb_style) && strcmp(mlb_style, "tas"));    // P1448
	{
		UK_SegWell([uk_pad, ytabs], [segw * 3, uk_ctlh]);
		for (k = 0; k < 3; k = k + 1)
		{
			t = (k == 0) ? MLB_T_OURS : ((k == 1) ? MLB_T_KSF : MLB_T_MOM);
			s = Mlb_TabLabel(t);
			if (UK_TextW(s, uk_t) > segw - 8 || Mlb_Mode() == FS_MODE_TAS) s = Mlb_TabName(t);
			if (UK_Seg(sprintf("mlb_tab%g", t), [uk_pad + segw * k, ytabs], [segw, uk_ctlh], s, uk_t, t == mlb_tab))
			if (t != mlb_tab)
				Mlb_SetTab(t);
		}
	}
	yc = ytabs + floor((uk_ctlh - uk_chiph) * 0.5);
	x = w - uk_pad - chipw;
	if (UK_Chip("mlb_refresh", [x, yc], [chipw, uk_chiph], "refresh", uk_ts, FALSE))
	{
		Mlb_ClearRows();
		Mlb_ResetSummary();
		mlb_pickms = 0i; mlb_compare = mlb_findat = 0;
		t = Mlb_CFind(Mlb_CKey(mlb_tab));
		if (t >= 0) mlb_ct[t] = 0;
		Mlb_Fetch(FALSE);
	}
	fetchw = ceil(UK_TextW("Fetch", uk_t) + uk_pad * 1.5);
	if (ksffetch)
	if (UK_Chip("mlb_ksmore", [x - fetchw - 6, yc], [fetchw, uk_chiph], "Fetch", uk_ts, mlb_kreq != 0))
		Mlb_KsfMore();

	// Normal stays visible so there is always a selected mode and a direct way back.
	ymode = ytabs + uk_ctlh + uk_pad * 0.5;
	on = Mlb_Mode();
	rw = UK_ChipW("Forward", uk_ts, uk_pad);
	if (UK_Seg("mlb_style0", [uk_pad, ymode], [rw, uk_chiph], mlb_tab == MLB_T_KSF ? "Forward" : "Normal", uk_ts, !on))
	if (on) Mlb_SetStyle(FS_ModeStyle(0));
	x = uk_pad + rw + uk_gap;
	for (k = 0; k < FS_MODES; k = k + 1)
	{
		t = FS_ModeAt(k);
		if (t == 0) continue;
		s = FS_ModeName(t);
		rw = UK_ChipW(s, uk_ts, uk_pad);
		if (x + rw > w - uk_pad && x > uk_pad * 6)
		{
			x = uk_pad + UK_ChipW("Forward", uk_ts, uk_pad) + uk_gap;
			ymode = ymode + uk_chiph + 4;
		}
		if (!Mlb_ModeAllowed(t))
			UK_Seg("", [x, ymode], [rw, uk_chiph], s, uk_ts, FALSE, FALSE);
		else if (UK_ModeChip(sprintf("mlb_style%g", t), [x, ymode], [rw, uk_chiph], s, FS_ModeColour(t), uk_ts, t == on))
			Mlb_SetStyle(FS_ModeStyle(FS_ModeToggle(on, t)));
		x = x + rw + 4;
	}
	if (on == FS_MODE_TAS)
	if (x + uk_pad + UK_TextW("assisted, not verified", uk_ts) < w - uk_pad * 2)
		UK_Text([x + uk_pad * 0.5, ymode + (uk_chiph - uk_ts) * 0.5], uk_ts, "assisted, not verified", SUI_THEME_WARN, 1);
	yhead = Mlb_Tools(ymode + uk_chiph + uk_gap, w);
	x = w - uk_pad;
	if (mlb_compare == 2)
	{
		s = Mlb_To();
		rw = UK_ChipW(s, uk_ts, uk_gap);
		x -= rw;
		UK_Seg("", [x, yhead], [rw, uk_chiph], s, uk_ts, TRUE, FALSE);
		x -= uk_gap;
	}
	x -= 54;
	if (UK_Seg("mlb_cmppb", [x, yhead], [54, uk_chiph], "To PB", uk_ts, mlb_compare == 1, mlb_pbms > 0i))
		mlb_compare = 1;
	x -= 54 + uk_gap;
	if (UK_Seg("mlb_cmp1", [x, yhead], [54, uk_chiph], "To #1", uk_ts, !mlb_compare)) mlb_compare = 0;
	s = (!Mlb_Mode() && mlb_tab == MLB_T_KSF) ? "Forward" : FS_ModeName(Mlb_Mode());
	s = sprintf("%s   /   %s   /   %s", Mlb_LegName(mlb_track, mlb_leg), Mlb_TabName(mlb_tab), s);
	if (mlb_summary) s = strcat(s, sprintf("   /   %g times", mlb_total));
	UK_Text([uk_pad, yhead + (uk_chiph - uk_ts) * 0.5], uk_ts, UK_Fit(s, x - uk_pad * 2, uk_ts), SUI_THEME_ACCENT, 1);
	yhead += uk_chiph + uk_gap;
	UK_Rule([uk_pad, yhead], w - uk_pad * 2);
	yhead += uk_gap;
	ylist = yhead + uk_ts + uk_pad * 0.5;

	// ---- the legs and the runs ----------------------------------------------------
	yfoot = h - uk_pad - uk_ts * 2 - 6;
	listh = max(MLB_ROW_H, yfoot - ceil(uk_pad * 0.75) - ylist);
	UK_Caption([uk_pad + cw, yhead], uk_ts, "TRACK");
	Mlb_DrawLegs([uk_pad, ylist], [sidew, listh]);

	rp = [uk_pad * 2 + sidew, yhead];
	rs = [w - uk_pad * 3 - sidew, listh];
	rw = rs_x - uk_pad * 0.5;
	Mlb_Cols(rw);
	UK_TextR([rp_x + mlb_c_rank, yhead], uk_ts, "#", SUI_THEME_MUTED, 1);
	UK_Caption([rp_x + mlb_c_owner, yhead], uk_ts, "PLAYER");
	UK_TextR([rp_x + mlb_c_time, yhead], uk_ts, "TIME", SUI_THEME_MUTED, 1);
	UK_TextR([rp_x + mlb_c_delta, yhead], uk_ts, Mlb_To(), SUI_THEME_ACCENT, 1);
	if (mlb_c_age) UK_Caption([rp_x + mlb_c_age, yhead], uk_ts, "AGE");
	if (mlb_state == MLBS_OK && mlb_n > 0)
	{
		if (mlb_going)
			mlb_scroll_y = mlb_goto * MLB_ROW_H;
		rows = mlb_friends ? mlb_friendn : mlb_n + 1;
		if (!rows)
			UK_Empty([rp_x, ylist], rw, uk_t, mlb_friendseen ? "No friends in these loaded rows" : "Friends unavailable", "", SUI_THEME_DIM);
		else
		{
			if (mlb_friends)
				sui_list_view_begin("mlb_flist", [rp_x, ylist], rs, [rw, MLB_ROW_H], rows, mlb_fscroll, [0, ceil(cw)]);
			else
				sui_list_view_begin("mlb_list", [rp_x, ylist], rs, [rw, MLB_ROW_H], rows, mlb_scroll, [0, ceil(cw)]);
			lp = '0 0 0';
			for (idx = sui_list_item(lp); idx > -1; idx = sui_list_item(lp))
			{
				actual = mlb_friends ? mlb_friendrows[idx] : idx;
				if (actual >= mlb_n) Mlb_DrawTail(lp, rw);
				else if (Mlb_DrawRow(lp, actual, rw)) pick = actual;
			}
			sui_list_view_end();
		}
		if (!mlb_friends)
		{
			if (floor((mlb_scroll_y + rs_y) / MLB_ROW_H) + MLB_AHEAD >= mlb_n)
				Mlb_More();
			if (floor(mlb_scroll_y / MLB_ROW_H) < MLB_AHEAD)
				Mlb_Earlier();
		}

		// ui_board_test's scroll ends where it was sent, or where the rows run out.
		if (mlb_going)
		if (mlb_scroll_y >= mlb_goto * MLB_ROW_H || mlb_mfail
		    || (!mlb_mreq && !mlb_more))
		{
			mlb_going = FALSE;
			print(sprintf("^5board:^7 scrolled: top row %g of %g held\n",
			              floor(mlb_scroll_y / MLB_ROW_H), mlb_n));
		}
	}
	else
	{
		Mlb_DrawBody([rp_x + cw, ylist + uk_pad * 0.5], rw - cw * 2);
		if (mlb_going)
		if (mlb_state != MLBS_FETCH && mlb_state != MLBS_IDLE)
		{
			mlb_going = FALSE;
			print("^5board:^7 scrolled: no rows to scroll\n");
		}
	}

	// ---- the footer: what is listed, and the keys ----------------------------------
	UK_Rule([uk_pad, ylist + listh + floor(uk_pad * 0.3)], w - uk_pad * 2);
	x = UK_Hint(w - uk_pad, yfoot, uk_ts, "esc", "close");
	x = UK_Hint(x, yfoot, uk_ts, "click", "profile");
	if (w >= 780) x = UK_Hint(x, yfoot, uk_ts, "gap", "compare");
	if (mlb_state == MLBS_OK)
	if (!mlb_friends && mlb_ufail && mlb_offset > 0)        // an earlier page that did not land stops the scroll upward
	{
		if (UK_Chip("mlb_reload", [x - cw * 15, yfoot - 5], [cw * 15, uk_chiph], "reload from #1", uk_ts, FALSE))
		{
			Mlb_Range(0);
		}
		x = x - cw * 15 - uk_pad;
	}
	s = Mlb_Source();
	if (mlb_state == MLBS_OK && mlb_n)
		s = sprintf("%g-%g of %g %s   %s", mlb_offset + 1, mlb_offset + mlb_n, Mlb_BoardCount(),
		            strcmp(mlb_query, "") ? (Mlb_BoardCount() == 1 ? "match" : "matches") : (Mlb_BoardCount() == 1 ? "time" : "times"), s);
	if (mlb_jumpnote != "") s = mlb_jumpnote;
	if (mlb_kstate != "" && time < mlb_kafter + 10)
	{
		if (mlb_kreq && time > mlb_kdead)
			s = "Fetch timed out; try again";
		else
			s = sprintf("Fetch: %s. Up to 100 more times and their replays follow. Reopen in a few minutes.", mlb_kstate);
	}
	UK_Text([uk_pad, yfoot], uk_ts, UK_Fit(s, x - uk_pad * 2, uk_ts), SUI_THEME_DIM, 1);
	s = mlb_play_known ? sprintf("your map time %gh %gm, %g main/bonus attempts", floor(mlb_map_seconds / 3600),
	                             floor(mlb_map_seconds / 60) % 60, mlb_map_attempts)
	                   : (mlb_time_req ? "loading your map time / attempts..." : "map playtime / attempts: not recorded yet");
	if (mlb_play_known && mlb_leg == 0)
		s = strcat(s, sprintf(", this course %g", mlb_attempts[bound(0, mlb_track, 64)]));
	UK_Text([uk_pad, yfoot + uk_ts + 6], uk_ts, UK_Fit(s, w - uk_pad * 2, uk_ts), SUI_THEME_MUTED, 0.9);

	// The search's list LAST: over everything, and the element sui answers for.
	if (pfw)
		Profile_Drop([w - uk_pad - chipw - uk_pad * 0.5 - pfw, uk_pad - 3 + uk_ctlh + 4], pfw, uk_t, uk_ts);
	UK_WindowEnd();

	// Acted on after the bracket, with every buffer still held: P1198's Stats page, Back returns here.
	if (who == "me") { MStats_Player(MH_Me()); return; }
	s = Profile_TakePick();
	if (s != "") { MStats_Player(s); return; }
	if (pick >= 0)
	{
		mlb_focus = pick;
		mlb_focusrank = stof(bufstr_get(mlb_brank, pick));
		mlb_focusms = Mlb_Stoi(bufstr_get(mlb_bms, pick));
		strunzone(mlb_focuswho); mlb_focuswho = strzone(bufstr_get(mlb_bhand, pick));
		MStats_Player(mlb_focuswho);
		return;
	}
	if (closeit)
		Mlb_Back("close button");
};

void() Mlb_Status =
{
	local string st;

	if (!mlb_open)
	{
		print("^5board:^7 closed\n");
		return;
	}
	st = "idle";
	if (mlb_state == MLBS_FETCH)      st = "asking";
	else if (mlb_state == MLBS_OK)    st = "ok";
	else if (mlb_state == MLBS_FAIL)  st = "failed";
	else if (mlb_state == MLBS_OFF)   st = "online play is off";
	else if (mlb_state == MLBS_NODIR) st = "no lobby_dir";
	print(sprintf("^5board:^7 open: %s tab %s style %s, %s (code %g)\n", mlb_map,
	              Mlb_Tier(mlb_tab), mlb_style, st, mlb_code));
	print(sprintf("^5board:^7   offset %g, top #%g, profile requested #%g, selected #%g\n",
	              mlb_offset, mlb_n > 0 ? stof(bufstr_get(mlb_brank, min(mlb_n - 1, floor(mlb_scroll_y / MLB_ROW_H)))) : 0, mlb_focusrank,
	              (mlb_focus >= 0) ? stof(bufstr_get(mlb_brank, mlb_focus)) : 0));
	print(sprintf("^5board:^7   held %g of %g, more %g; out: first id %g, next id %g; next failed %g (code %g)\n",
	              mlb_n, Mlb_BoardCount(), mlb_more, mlb_req, mlb_mreq, mlb_mfail, mlb_mcode));
	print(sprintf("^5board:^7   counts known %g: CS:S %g momentum %g ranked %g; top row %g\n",
	              mlb_known, mlb_cksf, mlb_cmom, mlb_cours, floor(mlb_scroll_y / MLB_ROW_H)));
	print(sprintf("^5board:^7   summary %g total %g leader %s pb %s rank %g ahead %s\n",
	              mlb_summary, mlb_total, Mlb_Itos(mlb_refms), Mlb_Itos(mlb_pbms), mlb_pbrank, Mlb_Itos(mlb_aheadms)));
	print(sprintf("^5board:^7   %s ref %s; search %g friends %g matches %g\n", Mlb_To(), Mlb_Itos(Mlb_Reference()),
	              strlen(mlb_query) > 0, mlb_friends, mlb_friends ? mlb_friendn : mlb_n));
	print(sprintf("^5board:^7   pictures: rows have them %g; slots held %g, asked %g, from disk %g, fetched %g\n",
	              mlb_anyav, MP_Held(), mp_asked, mp_disk, mp_got));
	print(sprintf("^5board:^7   legs known %g count %g; playtime %g seconds %g attempts %g\n",
	              mlb_course_known, mlb_lgn, mlb_play_known, mlb_map_seconds, mlb_map_attempts));
	if (mlb_n > 0)
	{
		Mlb_PrintRow("first", 0);
		Mlb_PrintRow("last ", mlb_n - 1);
	}
};

void(float n) Mlb_Scroll =
{
	if (!mlb_open)
	{
		print("^5board:^7 not open\n");
		return;
	}
	mlb_goto  = max(0, floor(n));
	mlb_going = TRUE;
	print(sprintf("^5board:^7 scrolling to row %g (%g held)\n", mlb_goto, mlb_n));
};

/*
  ui_board_test <map> [ksf|momentum|ranked] [scroll <n>] -- the button's twin:
  the create screen with <map> picked and the panel open on that tab (default
  the last one used), its top row sent to n, loading pages on the way.  On an
  open panel: tab <t>, scroll <n>, retry, esc (the ESC key's step), close.
  Bare: the panel's state.
*/
void() Mlb_TestCommand =
{
	local string a, mapname;
	local float t, sc, k, i;

	a = argv(1);
	if (a == "")
	{
		Mlb_Status();
		return;
	}
	if (a == "close")
	{
		if (!mlb_open)
			print("^5board:^7 not open\n");
		Mlb_Close("ui_board_test");
		return;
	}
	if (a == "esc")
	{
		// The key's step exists only on the create screen (Menu_InputEvent).
		if (menu_screen != SCREEN_CREATE)
		{
			print("^5board:^7 esc: not on the create screen\n");
			return;
		}
		k = ui_create_esc();
		print(sprintf("^5board:^7 esc %s\n", (k == 1) ? "closed the leaderboard" :
		              (k == 2) ? "ended a join" : (k == 4) ? "closed the menu" : (k == 5) ? "hid the Friends drawer" : "left the create screen"));
		return;
	}
	if (a == "ksfmore")
	{
		Mlb_KsfMore();
		return;
	}
	if (a == "style")
	{
		if (mlb_open)
			Mlb_SetStyle(argv(2));
		return;
	}
	if (a == "segmented")
	{
		if (mlb_open)
			Mlb_SetStyle(stof(argv(2)) ? "segmented" : "clean");     // P1590: one mode, no direction
		return;
	}
	if (a == "retry")
	{
		if (!mlb_open)
			print("^5board:^7 not open\n");
		Mlb_Retry();
		return;
	}
	if (a == "tab")
	{
		t = Mlb_TabOf(argv(2));
		if (t < 0 || !mlb_open)
			print("^5board:^7 ui_board_test tab <ksf|momentum|ranked>, on an open panel\n");
		else
			Mlb_SetTab(t);
		return;
	}
	if (a == "scroll")
	{
		Mlb_Scroll(stof(argv(2)));
		return;
	}

	// <map> [tab] [scroll <n>]: every word read before ui_create_open tokenizes.
	t  = -1;
	sc = -1;
	i  = 2;
	if (Mlb_TabOf(argv(i)) >= 0)
	{
		t = Mlb_TabOf(argv(i));
		i = i + 1;
	}
	if (argv(i) == "scroll")
		sc = stof(argv(i + 1));
	mapname = strzone(a);

	if (!menu_active)
		m_open();
	menu_screen = SCREEN_CREATE;
	ui_create_open();
	ui_refilter();
	k = ui_map_index(mapname);
	if (k >= 0)
		ms_selected = k;
	print(sprintf("^5board:^7 ui_board_test %s: %s\n", mapname, (k >= 0)
	              ? "picked in the list" : "not in this install's list (the board does not need it)"));
	Mlb_Open(mapname, t);
	if (sc >= 0)
		Mlb_Scroll(sc);
	strunzone(mapname);
};

// Untrusted browse data never becomes a console command or launch request.
float(string value, float limit) Mlb_ScopeNumber =
{
	local float i, c;
	if (value == "" || strlen(value) > 3) return FALSE;
	for (i = 0; i < strlen(value); i = i + 1)
	{
		c = str2chr(value, i);
		if (c < 48 || c > 57) return FALSE;
	}
	return stof(value) <= limit;
};
// Canonical decimal digits for the lexical bound check before atoi-based stoi.
string(string value) Mlb_Decimal =
{
	while (strlen(value) > 1 && str2chr(value, 0) == 48)
		value = substring(value, 1, -1);
	return value;
};
float(string value, int limit) Mlb_FocusNumber =
{
	local float i, c;
	local string bound;
	if (value == "" || strlen(value) > 10) return FALSE;
	for (i = 0; i < strlen(value); i = i + 1)
	{
		c = str2chr(value, i);
		if (c < 48 || c > 57) return FALSE;
	}
	// Bound the decimal before stoi: overflow must not wrap into a valid int.
	value = Mlb_Decimal(value);
	bound = Mlb_Itos(limit);
	if (strlen(value) > strlen(bound)) return FALSE;
	if (strlen(value) == strlen(bound))
	if (strcmp(value, bound) > 0) return FALSE;
	return Mlb_Stoi(value) > 0i;
};
float(string map, string source, string track, string leg, string style, string rank, string who, string time_ms) Mlb_Browse =
{
	local float i, c, t, tr, lg, off, pickedrank;
	local int pickedms;
	local string savedmap, savedstyle, savedwho;
	if (map == "" || strlen(map) > 64) return FALSE;
	for (i = 0; i < strlen(map); i = i + 1)
	{
		c = str2chr(map, i);
		if (!(c >= 48 && c <= 57) && !(c >= 65 && c <= 90) && !(c >= 97 && c <= 122) && c != 95 && c != 45) return FALSE;
	}
	if (strcmp(source, "ranked") && strcmp(source, "momentum") && strcmp(source, "ksf") && strcmp(source, "all")) return FALSE;
	if (strcmp(style, "clean") && strcmp(style, "segmented") && strcmp(style, "sw")
	    && strcmp(style, "hsw") && strcmp(style, "bw")) return FALSE;
	if (!strcmp(style, "sw") || !strcmp(style, "hsw") || !strcmp(style, "bw"))
	if (strcmp(source, "ksf")) return FALSE;
	if (!Mlb_ScopeNumber(track, 64) || !Mlb_ScopeNumber(leg, 256)) return FALSE;
	t = Mlb_TabOf(source);
	tr = stof(track); lg = stof(leg);
	off = pickedrank = 0;
	pickedms = 0i;
	if (who != "" || rank != "" || time_ms != "")
	{
		if (!Profile_IsWho(who) || !Mlb_FocusNumber(time_ms, 2147483647i)) return FALSE;
		if (strcmp(rank, "near") && !Mlb_FocusNumber(rank, 10000000i)) return FALSE;
		pickedrank = !strcmp(rank, "near") ? -1 : stof(rank);
		pickedms = Mlb_Stoi(Mlb_Decimal(time_ms));
		off = max(0, pickedrank - 6);
	}
	savedmap = strzone(map); savedstyle = strzone(style); savedwho = strzone(who);
	Mlb_Close("browse");
	if (!menu_active) m_open();
	menu_screen = SCREEN_CREATE;
	ui_create_open();
	mlb_track = tr; mlb_leg = lg; mlb_style = strzone(savedstyle);
	mlb_offset = off; mlb_focusrank = pickedrank; mlb_focusms = pickedms;
	mlb_focuswho = strzone(savedwho);
	mlb_browsing = TRUE;
	Mlb_Open(savedmap, t);
	mlb_browsing = FALSE;
	strunzone(savedmap); strunzone(savedstyle); strunzone(savedwho);
	return TRUE;
};

void() Mlb_PollRequest =
{
	local string payload;
	local float i, c, valid, n, stats, game;
	if (cvar_string("ui_board_request") == "") return;
	stats = (menu_active && menu_screen == SCREEN_STATS);
	game = (!menu_active && clientstate() == 2);
	payload = strzone(cvar_string("ui_board_request"));
	cvar_set("ui_board_request", "");
	if (strlen(payload) > 128)
	{
		strunzone(payload);
		print("board: rejected browse request\n");
		return;
	}
	valid = TRUE;
	for (i = 0; i < strlen(payload); i = i + 1)
	{
		c = str2chr(payload, i);
		if (!(c >= 48 && c <= 57) && !(c >= 65 && c <= 90) && !(c >= 97 && c <= 122) && c != 95 && c != 45 && c != 32) valid = FALSE;
	}
	if (valid)
	{
		n = tokenize(payload);
		if (n == 5 || n == 8)
			valid = Mlb_Browse(argv(0), argv(1), argv(2), argv(3), argv(4), argv(5), argv(6), argv(7));
		else valid = FALSE;
	}
	if (!valid) print("board: rejected browse request\n");
	else
	{
		mlb_backstats = stats;
		mlb_backgame = game;
	}
	strunzone(payload);
};

// Trusted manual command shares validation and browse behavior, not token replay.
void() Mlb_Command =
{
	if (argv(6) != "") return;
	Mlb_Browse(argv(1), argv(2), argv(3), argv(4), argv(5) == "" ? "clean" : argv(5), "", "", "");
};
