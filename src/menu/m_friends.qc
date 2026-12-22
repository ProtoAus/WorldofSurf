// Connected: CSQC's completed snapshot. Disconnected: Friends/presence proofs
// to one fixed HTTPS service. No lobby capability, key seed or address in cvars.
#define MF_SITE "https://play.proto.bar"
string(string nonce, string op, string who) friends_sign = #0:friends_sign;
float(string src, string dst) frename = #0:frename;
float mf_linkstate;
void(string who, string name) MC_Select;
float mf_epoch, mf_seen, mf_seenmode, mf_count, mf_mode, mf_rows, mf_boot;
float mf_req, mf_wire, mf_phase, mf_at, mf_next, mf_siglen, mf_sigcrc;
float mf_presence_req, mf_presence_wire, mf_presence_phase, mf_presence_at, mf_presence_next;
string mf_op, mf_target, mf_note, mf_pick;
vector mf_scroll;
float mf_online_tab, mf_online_rows, mf_online_count, mf_online_total;
float mf_online_page, mf_online_want, mf_online_pages;
float mf_online_next, mf_online_seen;
float mf_online_prefetch;
string mf_addnote;         // P2328: the profile page's "Add friend" outcome
float mf_addnoteat;
string mf_addwho;          // ... and who it was for   // P2326: next background Online Players fetch while the menu is up and the tab is not
string mf_scope, mf_online_note;
vector mf_online_scroll;
#define MF_ONLINE_PAGE 48

// Patch 781: the last list, names and relations only (no `who`, no presence),
// shown as "Saved list" until a fresh one replaces it.
#define MF_FILE  "data/friends_menu.txt"
#define MF_TMP   "data/friends_menu.tmp"
#define MF_HEAD  "FTESURF-FRIENDS 1"

float(string s, float n) MF_Hex =
{
	local float i;
	if (strlen(s) != n) return FALSE;
	for (i = 0; i < n; i = i + 1)
		if (strstrofs("0123456789abcdef", substring(s, i, 1), 0) < 0) return FALSE;
	return TRUE;
};
float(string who) MF_WhoSafe = { return MF_Hex(who, FS_WHO_IDLEN); };
float() MF_Count = { return mf_count; };

// clientstate and the list's source together: a local game -> lobby connect keeps
// clientstate 2 but changes who supplies the list (P975 review).
float() MF_Mode = { return clientstate() * 2 + MF_Direct(); };

// Rows held are this mode's and under 16 s old. P731: older is unavailable, not offline.
float() MF_Fresh =
{
	if (mf_seen <= 0 || mf_seenmode != MF_Mode()) return FALSE;
	return (time >= mf_seen && time - mf_seen <= 16);
};

string(float s) MF_Ago =
{
	s = max(0, floor(s));
	if (s < 60) return sprintf("%g s", s);
	if (s < 3600) return sprintf("%g min", floor(s / 60));
	return sprintf("%g h", floor(s / 3600));
};

void(string s) MF_Note =
{
	if (strcmp(mf_note, "")) strunzone(mf_note);
	mf_note = strzone(s);
};

void() MF_PressClear =
{
	// Replacing a snapshot must not retarget an in-progress press.
	if (sui_hold_index("mf_list") >= 0)
	{
		_hold_action_count = _click_action_count = _release_action_count = 0;
		_holding_click = FALSE;
	}
};

void() MF_Cancel =
{
	mf_req = mf_phase = 0;
	if (strcmp(mf_op, "")) strunzone(mf_op);
	if (strcmp(mf_target, "")) strunzone(mf_target);
	mf_op = mf_target = mf_scope = "";
};

void(string why) MF_OnlineNote =
{
	if (strcmp(mf_online_note, "")) strunzone(mf_online_note);
	mf_online_note = strzone(why);
};

void(string who, string note) MF_AddNote =
{
	if (strcmp(mf_addnote, "")) strunzone(mf_addnote);
	if (strcmp(mf_addwho, "")) strunzone(mf_addwho);
	mf_addnote = strzone(note);
	mf_addwho = strzone(who);
	mf_addnoteat = time;
};

// Held rows stay up; the header says why they are not fresh.
void(string why) MF_Fail =
{
	if (!strcmp(mf_op, "add")) MF_AddNote(mf_target, why);     // P2328: said on the profile page too
	if (strcmp(mf_scope, ""))
	{
		MF_Cancel();
		mf_online_next = time + 10;
		MF_OnlineNote(why);     // P2326: the held list stays up under this note (MF_OnlineDraw)
		return;
	}
	MF_Cancel();
	MF_PressClear();
	mf_next = time + 10;
	mf_boot = TRUE;
	MF_Note(why);
};

float() MF_Online = { return (cvar("rec_terms") >= FS_TERMS_ONLINE); };

// The menu asks the Friends service itself: disconnected, or in a game with no
// account service behind it (a private local game, board "local"), where CSQC
// never gets a list to publish. MENU clientstate: 1 disconnected, 2 connected.
// Patch 992: and in an online lobby whose relay has published nothing (-1: not
// Steam-linked there, no proof, master unreachable) for MF_RELAY_WAIT -- a working
// relay publishes in ~5 s, and every map change resets it to -1. The first snapshot
// takes over, except under a direct join in flight, whose answer would be dropped.
// The list op writes no presence (social.py menu_read), so friends still see the lobby.
#define MF_RELAY_WAIT 8
float mf_relaygone;     // when the relay's count was first seen at -1; 0 while it publishes
float() MF_Direct =
{
	local float c;
	c = clientstate();
	if (c == 1) return TRUE;
	if (c != 2) return FALSE;
	if (serverkey("board") == "local") return TRUE;
	if (mf_req)
	if (!strcmp(mf_op, "join"))
	if (mf_mode == clientstate() * 2 + 1)
		return TRUE;
	if (cvar("ui_friends_count") >= 0)
	{
		mf_relaygone = 0;
		return FALSE;
	}
	if (!mf_relaygone || time < mf_relaygone)
		mf_relaygone = time;
	return (time - mf_relaygone > MF_RELAY_WAIT);
};

string() MF_ProbeNote = { return sprintf("req=%g wire=%g note=%S", mf_req, mf_wire, mf_note); };

float() MStats_FriendsUp;
float() MF_Active =
{
	if (!menu_active) return FALSE;
	if ((!ui_sidebar_visible() && !MStats_FriendsUp()) || mf_online_tab) return FALSE;
	if (!MF_Online()) return FALSE;
	return MF_Direct();
};

void(string op, string who, string scope = "") MF_Ask =
{
	// App timeout/cancel does not cancel the engine's HTTP worker. Wait for
	// its callback before replacing it, even across hide/reopen/clicks.
	if (mf_wire) return;
	MF_Cancel();
	mf_op = strzone(op);
	mf_target = strzone(who);
	mf_scope = scope;
	mf_req = Lob_NextReq();
	mf_phase = 1;
	mf_at = time;
	mf_wire = mf_req;
	if (!uri_get(sprintf("%s/api/social/menu/challenge?op=%s&who=%s&scope=%s", MF_SITE, op, who, scope), mf_req))
	{
		mf_wire = 0;
		MF_Fail(!strcmp(scope, "") ? "Friends service unavailable. Your friends are not necessarily offline." : "Online Players is unavailable. Retrying shortly.");
	}
};

// Written only when the names or relations changed; Windows rename cannot replace.
void() MF_Save =
{
	local filestream fh;
	local float i;
	local string text;
	text = "";
	for (i = 0; i < mf_count; i = i + 1)
		if (tokenize(bufstr_get(mf_rows, i)) >= 6)
		if (MF_WhoSafe(argv(0)))
			text = strcat(text, argv(1), " \"", argv(3), "\"\n");
	if (strlen(text) == mf_siglen && crc16(FALSE, text) == mf_sigcrc) return;
	fh = fopen(MF_TMP, FILE_WRITE);
	if (fh < 0) return;
	fputs(fh, strcat(MF_HEAD, "\n"));
	fputs(fh, text);
	fclose(fh);
	fremove(MF_FILE);
	if (frename(MF_TMP, MF_FILE) != 0)
	{
		fremove(MF_TMP);
		return;
	}
	mf_siglen = strlen(text);
	mf_sigcrc = crc16(FALSE, text);
};

void() MF_LoadSaved =
{
	local filestream fh;
	local float n, rel;
	local string ln, text;
	fh = fopen(MF_FILE, FILE_READ);
	if (fh < 0) return;
	if (fgets(fh) != MF_HEAD) { fclose(fh); return; }
	n = 0;
	text = "";
	for (ln = fgets(fh); ln != "" && n < 128; ln = fgets(fh))
	{
		if (tokenize(ln) != 2) continue;
		rel = stof(argv(0));
		if (rel < 1 || rel > 4 || rel != floor(rel) || strlen(argv(1)) > 192) continue;
		// `who` "-": no Join and no presence until a fresh list replaces it.
		bufstr_set(mf_rows, n, sprintf("- %g 0 \"%s\" \"\" \"\"", rel, argv(1)));
		text = strcat(text, ftos(rel), " \"", argv(1), "\"\n");
		n = n + 1;
	}
	fclose(fh);
	if (!n) return;
	mf_count = n;
	mf_siglen = strlen(text);
	mf_sigcrc = crc16(FALSE, text);
};

void() MF_Init =
{
	registercvar("ui_friends_count", "-1", 0);
	registercvar("ui_friends_epoch", "0", 0);
	mf_count = mf_epoch = mf_mode = -1;
	mf_rows = buf_create();
	mf_online_rows = buf_create();
	MF_LoadSaved();
};

/*
  A new list replaces the held one.  The server's presence TTL is 16 s and a
  lobby polls every 5 s, so one late poll reads a friend offline for one
  reply: a row online (flag 1) in the last fresh list is carried online once,
  as flag 2, with its old server and map.
*/
void(float stage, float n) MF_Swap =
{
	local float i, j, sorted, k, pass, on;
	local hashtable was;
	local string who, nm;
	if (mf_seen > 0 && mf_count > 0)
	{
		was = hash_createtab(256, EV_FLOAT);
		for (i = 0; i < mf_count; i = i + 1)
			if (tokenize(bufstr_get(mf_rows, i)) >= 6)
			if (stof(argv(2)) == 1)
				hash_add(was, argv(0), i + 1, HASH_REPLACE | EV_FLOAT);
		for (i = 0; i < n; i = i + 1)
		{
			j = tokenize(bufstr_get(stage, i));
			if (j < 6) continue;
			if (j == 8 && stof(argv(7)) == 1) continue;
			if (stof(argv(1)) != 3 || stof(argv(2)) != 0) continue;
			j = hash_get(was, argv(0), 0, EV_FLOAT);
			if (!j) continue;
			who = argv(0);
			nm = argv(3);
			tokenize(bufstr_get(mf_rows, j - 1));
			bufstr_set(stage, i, sprintf("%s 3 2 \"%s\" \"%s\" \"%s\" \"%s\"", who, nm, argv(4), argv(5), argv(6)));
		}
		hash_destroytab(was);
	}
	// P2326 (Lex, 14 Dec: "make everyone online at the top of the friends list"): friends who are on -- in a lobby
	// (flag 1, or 2 carried) or in the main menu (field 8) -- first, each group in the order it came.
	{
		sorted = buf_create();
		k = 0;
		for (pass = 0; pass < 2; pass = pass + 1)
		for (i = 0; i < n; i = i + 1)
		{
			j = tokenize(bufstr_get(stage, i));
			on = (j >= 6 && stof(argv(1)) == 3 && (stof(argv(2)) >= 1 || (j >= 8 && stof(argv(7)) == 1)));
			if (on == (pass == 0))
			{
				bufstr_set(sorted, k, bufstr_get(stage, i));
				k = k + 1;
			}
		}
		buf_del(stage);
		stage = sorted;
	}
	MF_PressClear();
	buf_del(mf_rows);
	mf_rows = stage;
	mf_count = n;
	mf_seen = time;
	mf_seenmode = MF_Mode();
	MF_Save();
};

// Connected: CSQC publishes a completed snapshot (~5 s); copy it so rows survive a disconnect.
void() MF_TakeCvars =
{
	local float i, n, k, stage, fields;
	local string row;
	n = cvar("ui_friends_count");
	if (n < 0) return;
	mf_linkstate = 1;
	n = min(n, 128);
	stage = buf_create();
	k = 0;
	for (i = 0; i < n; i = i + 1)
	{
		row = cvar_string(strcat("ui_friend_", ftos(i)));
		fields = tokenize(row);
		if (fields != 6 && fields != 7 && fields != 8) continue;
		if (!MF_WhoSafe(argv(0))) continue;
		bufstr_set(stage, k, row);
		k = k + 1;
	}
	MF_Swap(stage, k);
};

// Independent of the visible Friends panel and its list/join request slot.
// P1718: the declared local keeps fteqcc's frame off the tournament's mt_req (tools/qcframes.py).
void() MF_PresencePoll =
{
	local float req;

	if (clientstate() != 1 || !MF_Online())
	{
		mf_presence_req = mf_presence_phase = 0;
		mf_presence_next = time + 10;
		return;
	}
	if (!checkbuiltin(friends_sign)) return;
	if (mf_presence_req)
	{
		if (time < mf_presence_at || time - mf_presence_at > 8)
		{
			mf_presence_req = mf_presence_phase = 0;
			mf_presence_next = time + 30;
		}
		return;
	}
	if (mf_presence_wire || time < mf_presence_next) return;
	req = Lob_NextReq();
	mf_presence_req = req;
	mf_presence_wire = req;
	mf_presence_phase = 1;
	mf_presence_at = time;
	mf_presence_next = time + 10;
	if (!uri_get(strcat(MF_SITE, "/api/social/menu/challenge?op=presence&who=-"), req))
	{
		mf_presence_req = mf_presence_wire = mf_presence_phase = 0;
		mf_presence_next = time + 30;
	}
};

float(float reqid, float code, string body) MF_PresenceReply =
{
	local int root;
	local float phase, i;
	local string nonce, expires, ticket, proof, pub, sig, form;
	if (!mf_presence_wire || reqid != mf_presence_wire) return FALSE;
	mf_presence_wire = 0;
	if (!mf_presence_req || reqid != mf_presence_req) return TRUE;
	phase = mf_presence_phase;
	mf_presence_req = mf_presence_phase = 0;
	mf_presence_next = time + 30;
	if (clientstate() != 1 || !MF_Online() || code || strlen(body) > 4096) return TRUE;
	root = json_parse(body);
	if (!root) return TRUE;
	if (json_get_float(json_find_object_child(root, "ok")) != 1)
	{
		json_free(root);
		return TRUE;
	}
	if (phase == 2)
	{
		mf_presence_next = time + 10;
		Unl_PresenceReply(root);        // P2287: {"granted":[3]} when the backend just gave items
		json_free(root);
		return TRUE;
	}
	nonce = json_get_string(json_find_object_child(root, "nonce"));
	expires = json_get_string(json_find_object_child(root, "expires"));
	ticket = json_get_string(json_find_object_child(root, "ticket"));
	if (!MF_Hex(nonce, 32) || !MF_Hex(ticket, 64) || strlen(expires) != 10)
	{
		json_free(root);
		return TRUE;
	}
	for (i = 0; i < 10; i = i + 1)
		if (strstrofs("0123456789", substring(expires, i, 1), 0) < 0) break;
	if (i != 10) { json_free(root); return TRUE; }
	proof = "";
	if (checkbuiltin(friends_sign)) proof = friends_sign(nonce, "presence", "-");
	if (tokenize(proof) != 2) { json_free(root); return TRUE; }
	pub = argv(0); sig = argv(1);
	if (!MF_Hex(pub, 64) || !MF_Hex(sig, 128)) { json_free(root); return TRUE; }
	form = sprintf("op=presence&who=-&inventory_version=5&gear=1&rl=1&nonce=%s&expires=%s&ticket=%s&pub=%s&sig=%s", nonce, expires, ticket, pub, sig);
	mf_presence_req = Lob_NextReq();
	mf_presence_wire = mf_presence_req;
	mf_presence_phase = 2;
	mf_presence_at = time;
	if (!uri_get(strcat(MF_SITE, "/api/social/menu"), mf_presence_req, "application/x-www-form-urlencoded", form))
		mf_presence_req = mf_presence_wire = mf_presence_phase = 0;
	json_free(root);
	return TRUE;
};

void(float visible) MF_Poll =
{
	local float mode, epoch;
	if (menu_active && MStats_FriendsUp()) visible = TRUE;
	MF_PresencePoll();
	mode = MF_Mode();
	if (mode != mf_mode)
	{
		// Rows stay up across a connect or disconnect; MF_Fresh marks them stale.
		MF_Cancel();
		MF_PressClear();
		mf_epoch = -1;
		mf_next = mf_online_next = mf_online_seen = 0;
		mf_mode = mode;
		MF_Note("");
	}
	if (clientstate() == 2 && !MF_Direct())
	{
		epoch = cvar("ui_friends_epoch");
		if (epoch != mf_epoch)
		{
			mf_epoch = epoch;
			MF_TakeCvars();
		}
	}
	if (!MF_Online() || isdemo())
		mf_online_seen = mf_online_next = 0;
	if (mf_online_tab && visible && MF_Online() && !isdemo())
	{
		if (mf_req && !strcmp(mf_scope, "")) MF_Cancel();
		if (mf_req)
		{
			if (time < mf_at || time - mf_at > 8) MF_Fail("Online Players timed out. Retrying shortly.");
			return;
		}
		if (!mf_wire && checkbuiltin(friends_sign) && !ui_join_busy()
		 && time >= mf_online_next && clientstate() >= 1)
			MF_Ask("list", "-", "online");
		return;
	}
	/*P2326 (Lex, 14 Dec: "online players takes forever to load same with friends list"): the tab asked only once it
	  was open and showed nothing until that answer (two round trips, each one after a frame). While the menu is up the
	  list is fetched in the background every 30 s (its own request budget), so the tab opens on a list; one in flight
	  is waited for here rather than cancelled and asked again.*/
	if (strcmp(mf_scope, ""))
	{
		if (mf_req && (time < mf_at || time - mf_at > 8)) MF_Fail("Online Players timed out. Retrying shortly.");
		if (mf_req) return;
		MF_Cancel();
	}
	if (menu_active && !mf_req && !mf_wire && MF_Online() && !isdemo() && checkbuiltin(friends_sign) && !ui_join_busy()
	 && clientstate() >= 1 && time >= mf_online_prefetch)
	if (!MF_Direct() || time + 1 < mf_next)    // never in the way of a Friends list that is due
	{
		mf_online_prefetch = time + 30;
		MF_Ask("list", "-", "online");
		return;
	}
	if (!MF_Direct() || !MF_Online())
	{
		MF_Cancel();
		return;
	}
	if (!checkbuiltin(friends_sign))
	{
		if (!strcmp(mf_note, ""))
			MF_Note("Update World of Surf to use Friends before joining a map.");
		return;
	}
	// Patch 781 (Lex): one list at launch with the panel hidden; after that a
	// hidden panel finishes nothing, as P741 had it.
	if (!visible)
	if (mf_boot)
	{
		MF_Cancel();
		return;
	}
	if (mf_req)
	{
		if (time < mf_at || time - mf_at > 8)
			MF_Fail("Friends request timed out. This does not mean your friends are offline.");
		return;
	}
	if (mf_wire) return;
	if (time >= mf_next)
	if (!ui_join_busy())
		MF_Ask("list", "-");
};

// Only a fresh backend check can choose a destination. A name prompt resumes
// with a NEW proof, not a retained address or mutable directory row number.
// Each map-browser opening reveals Friends and requests new presence.
void() MF_Open =
{
	// Page changes keep the shared profile/chat selection; refresh presence only.
	mf_next = 0;
	if (MF_Online())
	if (!MF_Direct())
	if (cvar("ui_friends_activity") > 0 && cvar("ui_friends_activity") == cvar("ui_friends_epoch"))
		localcmd("cmd friend refresh -\n");
};

void() MF_ResumeJoin =
{
	if (!MF_Active() || ui_join_busy()) return;
	if (!MF_WhoSafe(mf_pick)) return;
	if (mf_wire)
	{
		MF_Note("Finishing a previous Friends request. Try Join again shortly.");
		return;
	}
	MF_Note("Checking your friend's lobby...");
	MF_Ask("join", mf_pick);
};

void(string who) MF_Join =
{
	if (!MF_Active() || ui_join_busy()) return;
	if (!MF_WhoSafe(who)) return;
	if (strcmp(mf_pick, "")) strunzone(mf_pick);
	mf_pick = strzone(who);
	if (ui_name_gate(3, 0)) return;
	MF_ResumeJoin();
};

float(int root) MF_OnlineTake =
{
	local int arr, row;
	local float i, n, stage, page, pages, total;
	local string name, status, map, activity, who, addr;
	// P2270: no sharing switch; `visible` and `sharing_link` (P2266) are not read.
	// P2296: `who` (picture, account page) and `addr` (a public lobby's join target) are optional: an older
	// service sends neither, and one that fails its check is dropped, not the list.
	arr = json_find_object_child(root, "players");
	if (!arr) return FALSE;
	n = json_get_length(arr);
	page = json_get_float(json_find_object_child(root, "page"));
	pages = json_get_float(json_find_object_child(root, "pages"));
	total = json_get_float(json_find_object_child(root, "total"));
	if (n < 0 || n > MF_ONLINE_PAGE || page < 0 || page >= pages || page != floor(page)
	 || total < 0 || pages != max(1, ceil(total / MF_ONLINE_PAGE))
	 || n != min(MF_ONLINE_PAGE, total - page * MF_ONLINE_PAGE)) return FALSE;
	stage = buf_create();
	for (i = 0; i < n; i = i + 1)
	{
		row = json_get_child_at_index(arr, i);
		name = json_get_string(json_find_object_child(row, "name"));
		status = json_get_string(json_find_object_child(row, "status"));
		map = json_get_string(json_find_object_child(row, "map"));
		activity = json_get_string(json_find_object_child(row, "activity"));
		if (!strcmp(name, "") || (strcmp(status, "Main menu") && strcmp(status, "Playing") && strcmp(status, "Spectating"))) break;
		who = json_get_string(json_find_object_child(row, "who"));
		if (!MF_WhoSafe(who)) who = "";
		addr = json_get_string(json_find_object_child(row, "addr"));
		if (!strcmp(map, "") || strlen(addr) > 64 || !ui_addr_ok(addr) || !ui_host_allowed(addr)) addr = "";
		bufstr_set(stage, i, sprintf("\"%s\" \"%s\" \"%s\" \"%s\" %s \"%s\"", uri_escape(substring(name, 0, 64)),
			uri_escape(status), uri_escape(substring(map, 0, 64)), uri_escape(substring(activity, 0, 24)),
			(who == "") ? "-" : who, uri_escape(addr)));
	}
	if (i != n) { buf_del(stage); return FALSE; }
	buf_del(mf_online_rows);
	mf_online_rows = stage;
	mf_online_count = n;
	mf_online_total = total;
	if (page != mf_online_page) mf_online_scroll = '0 0 0';
	mf_online_want = mf_online_page = page;
	mf_online_pages = pages;
	mf_online_seen = time;
	mf_online_next = time + 10;
	MF_OnlineNote("");
	MF_Cancel();
	return TRUE;
};

float(float reqid, float code, string body) MF_Reply =
{
	local int root, arr, o;
	local float n, i, rel, online, stage;
	local string nonce, expires, ticket, proof, pub, sig, form, who, addr, map, why;
	if (MF_PresenceReply(reqid, code, body)) return TRUE;
	if (!mf_wire || reqid != mf_wire) return FALSE;
	mf_wire = 0;
	if (!mf_req || reqid != mf_req) return TRUE;
	mf_req = 0;
	// A join needs the open panel; a Friends list may land hidden at boot.
	if (strcmp(mf_scope, ""))
	{
		if (!menu_active || !ui_sidebar_visible() || !mf_online_tab || !MF_Online() || isdemo())
		{
			MF_Cancel();
			return TRUE;
		}
	}
	else if (!strcmp(mf_op, "join"))
	{
		if (!MF_Active()) { MF_Cancel(); return TRUE; }
	}
	else if (!MF_Online() || !MF_Direct()) { MF_Cancel(); return TRUE; }
	if (code == 403 && mf_phase == 2 && !strcmp(mf_op, "list"))
	{
		root = json_parse(body);
		if (root)
		{
			why = json_get_string(json_find_object_child(root, "error"));
			if (!strcmp(why, "Link Steam on a lobby once to use Friends here")) mf_linkstate = -1;
			json_free(root);
		}
	}
	if (code || strlen(body) > 131072)
	{
		if (!strcmp(mf_op, "add") && code == 400)     // P2328: a service from before the menu could add friends
			MF_Fail("Adding friends here needs the next server update. Join a lobby and add them there for now.");
		else
		MF_Fail(!strcmp(mf_scope, "") ? "Friends service unavailable. Your friends are not necessarily offline." : "Online Players is unavailable. Retrying shortly.");
		return TRUE;
	}
	root = json_parse(body);
	if (!root) { MF_Fail("Friends sent an invalid reply."); return TRUE; }
	if (json_get_float(json_find_object_child(root, "ok")) != 1)
	{
		why = json_get_string(json_find_object_child(root, "error"));
		if (!strcmp(why, "")) why = "Friends unavailable. Try again shortly.";
		MF_Fail(substring(why, 0, 240));
		json_free(root);
		return TRUE;
	}
	if (mf_phase == 1)
	{
		if (strcmp(mf_scope, "") && strcmp(json_get_string(json_find_object_child(root, "scope")), mf_scope))
		{
			MF_Fail("Online Players is not available on this service yet.");
			json_free(root);
			return TRUE;
		}
		nonce = json_get_string(json_find_object_child(root, "nonce"));
		expires = json_get_string(json_find_object_child(root, "expires"));
		ticket = json_get_string(json_find_object_child(root, "ticket"));
		if (!MF_Hex(nonce, 32) || !MF_Hex(ticket, 64) || strlen(expires) != 10)
		{
			MF_Fail("Friends sent an invalid challenge.");
			json_free(root);
			return TRUE;
		}
		for (i = 0; i < 10; i = i + 1)
			if (strstrofs("0123456789", substring(expires, i, 1), 0) < 0) break;
		if (i != 10) { MF_Fail("Friends sent an invalid challenge."); json_free(root); return TRUE; }
		// The builtin is optional on older engines. No key/nonce ever reaches
		// localcmd, logs, public cvars or a service selected by lobby_dir.
		proof = "";
		if (checkbuiltin(friends_sign)) proof = friends_sign(nonce, mf_op, mf_target);
		if (tokenize(proof) != 2)
		{
			// P1009: the engine signs a join only disconnected or in a private game.
			if (clientstate() == 2 && strcmp(mf_op, "list"))
				MF_Fail("Join from the main menu or a private game; in a lobby, use TAB > Players.");
			else
				MF_Fail("Friends identity unavailable. Update the game or check this install's signing key.");
			json_free(root);
			return TRUE;
		}
		pub = argv(0); sig = argv(1);
		if (!MF_Hex(pub, 64) || !MF_Hex(sig, 128))
		{
			MF_Fail("Friends identity unavailable."); json_free(root); return TRUE;
		}
		form = sprintf("op=%s&who=%s&nonce=%s&expires=%s&ticket=%s&pub=%s&sig=%s", mf_op, mf_target, nonce, expires, ticket, pub, sig);
		if (strcmp(mf_scope, "")) form = strcat(form, sprintf("&scope=%s&page=%g", mf_scope, mf_online_want));
		mf_req = Lob_NextReq();
		mf_phase = 2;
		mf_at = time;
		mf_wire = mf_req;
		if (!uri_get(strcat(MF_SITE, "/api/social/menu"), mf_req, "application/x-www-form-urlencoded", form))
		{
			mf_wire = 0;
			MF_Fail("Friends service unavailable.");
		}
		json_free(root);
		return TRUE;
	}
	if (strcmp(mf_scope, ""))
	{
		if (!MF_OnlineTake(root)) MF_Fail("Online Players sent an invalid list.");
		json_free(root);
		return TRUE;
	}
	if (!strcmp(mf_op, "add"))
	{	// P2328: the profile page's "Add friend" (surfd menu_read op add)
		why = json_get_string(json_find_object_child(root, "note"));
		MF_AddNote(mf_target, strcmp(why, "") ? substring(why, 0, 160) : "Friend request sent.");
		MF_Cancel();
		mf_next = 0;                // the list shows it at once
		json_free(root);
		return TRUE;
	}
	if (!strcmp(mf_op, "join"))
	{
		addr = json_get_string(json_find_object_child(root, "addr"));
		map = json_get_string(json_find_object_child(root, "map"));
		if (!ui_addr_ok(addr) || !ui_host_allowed(addr))
			MF_Fail("Friends refused an untrusted lobby address.");
		else if (ui_join_busy())
			MF_Fail("A map is already being joined.");
		else
		{
			MF_Cancel();
			mf_next = time + 5;
			MF_Note("Joining your friend...");
			ui_eventfog_target("");
			ui_join_cancel();
			if (!ui_prejoin(addr, map))
			{
				localcmd(sprintf("connect %S\n", addr));
				ms_query_stale = TRUE;
				m_close();
			}
		}
		json_free(root);
		return TRUE;
	}
	mf_linkstate = 1;
	arr = json_find_object_child(root, "friends");
	n = json_get_length(arr);
	if (!arr || n < 0 || n > 128)
	{
		MF_Fail("Friends sent an invalid list."); json_free(root); return TRUE;
	}
	stage = buf_create();
	for (i = 0; i < n; i = i + 1)
	{
		o = json_get_child_at_index(arr, i);
		who = json_get_string(json_find_object_child(o, "who"));
		rel = json_get_float(json_find_object_child(o, "relation"));
		if (!MF_WhoSafe(who) || rel < 1 || rel > 4 || rel != floor(rel)) break;
		online = (rel == 3 && json_get_float(json_find_object_child(o, "online")) == 1);
		bufstr_set(stage, i, strcat(sprintf("%s %g %g \"%s\" \"%s\" \"%s\" \"%s\"", who, rel, online,
			uri_escape(substring(json_get_string(json_find_object_child(o, "name")), 0, 64)),
			uri_escape(substring(json_get_string(json_find_object_child(o, "server")), 0, 128)),
			uri_escape(substring(json_get_string(json_find_object_child(o, "map")), 0, 64)),
			uri_escape(substring(json_get_string(json_find_object_child(o, "activity")), 0, 24))),
			" ", ftos(rel == 3 && json_get_float(json_find_object_child(o, "menu_online")) == 1)));
	}
	if (i != n)
	{
		buf_del(stage);
		MF_Fail("Friends sent an invalid list.");
	}
	else
	{
		MF_Swap(stage, n);
		// Home also polls chat; leave room in their shared account budget (20 a minute: P2326 8 s + chat's 8 s
		// is 15, where 5 s + 8 s was 19.5 and any read mark or message drew "try again shortly" and a 10 s wait).
		mf_next = time + 8;
		mf_boot = TRUE;
		MF_Cancel();
		MF_Note("");
	}
	json_free(root);
	return TRUE;
};

// P1679: a lobby says "Stage 1" on a linear course too (surfd takes only Stage/Bonus/Spectating); read it as Main.
string(string map, string activity) MF_Activity =
{
	local float row;
	if (activity != "Stage 1") return activity;
	row = ui_map_index(map);
	if (row >= 0)
	if (tokenize(bufstr_get(ms_meta, row)) > MT_STAGES)
	if (argv(MT_LINEAR) == "1" || (argv(MT_STAGES) != "-" && stof(argv(MT_STAGES)) <= 1))
		return "Main";
	return activity;
};

// P2296: one player row at Online Players' height, for both lists: picture, name (released -> 1, the account
// page) and a status line "pre" + map + "post" whose map is a link when `maplink` (released -> 2, their lobby).
// Name and map underline under the cursor (Patch 991's map link).
#define MF_ROW_H 43
float(string id, vector rp, float w, float room, string who, string name, string pre, string map, string post,
      vector col, float a, float maplink) MF_Row =
{
	local float hit, x, mw, safe, wide, y, namew;
	local string s;
	hit = 0;
	safe = MF_WhoSafe(who);
	wide = w >= 470;
	namew = wide ? floor(room * 0.42) : room;
	if (floor(rp_y / MF_ROW_H) % 2) sui_fill(rp, [w, MF_ROW_H], SUI_THEME_WELL, 0.55, 0);
	if (!safe || !MP_Draw(rp + '6 6 0', 31, who, a))
	{	// no picture (yet): the name's first letter on a chip
		sui_roundbox(rp + '6 6 0', '31 31 0', 7, SUI_THEME_CHIP, a);
		s = strtoupper(substring(strdecolorize(name), 0, 1));
		sui_text(rp + [6 + (31 - stringwidth(s, TRUE, '16 16 0')) * 0.5, 14], '16 16 0', s, COL_DIM, a, 0);
	}
	if (safe)
	{
		sui_action_element(rp + '6 6 0', '31 31 0', strcat(id, "a"), sui_noop);
		if (sui_is_clicked(strcat(id, "a"))) hit = 1;
	}
	if (UK_Link(strcat(id, "n"), rp + [44, wide ? 9 : 1], [namew, wide ? 25 : 21], name,
	            16, COL_TEXT, safe, max(0.7, a))) hit = 1;
	x = wide ? 44 + namew + 14 : 44;
	y = wide ? 15 : 25;
	room -= x - 44;
	s = ui_fit_text(pre, room, '12 12 0');
	UK_Text(rp + [x, y], 12, s, col, a);
	room -= UK_TextW(s, 12);
	x += UK_TextW(s, 12);
	if (strcmp(map, ""))
	{
		mw = min(room, max(32, room - UK_TextW(post, 12)));
		s = UK_Fit(map, mw, 12);
		mw = min(mw, ceil(UK_TextW(s, 12)));
		if (UK_Link(strcat(id, "m"), rp + [x, y - 3], [mw, 18], s, 12, col, maplink, a)) hit = 2;
		x += mw;
		room -= mw;
	}
	if (strcmp(post, "") && room > 16)
		UK_Text(rp + [x, y], 12, UK_Fit(post, room, 12), col, a);
	return hit;
};

// P2296: an Online Players map click -- the lobby the service named (checked by MF_OnlineTake), as a friend's join.
void(string addr, string map) MF_OnlineJoin =
{
	if (ui_join_busy()) { MF_OnlineNote("A map is already being joined."); return; }
	if (clientstate() == 2 && !strcmp(serverkey("ip"), addr)) { m_close(); return; }   // already there
	ui_eventfog_target("");
	ui_join_cancel();
	if (!ui_prejoin(addr, map))
	{
		localcmd(sprintf("connect %S\n", addr));
		ms_query_stale = TRUE;
		m_close();
	}
};

// The sidebar and the profile use the same snapshot, freshness gates and actions.
void(vector pos, vector size, float top) MF_List =
{
	local float i, rel, online, menuonline, at, fresh, alpha, flag, room, bw, hit, joinw;
	local vector rp;
	local string who, nm, map, status, ago, activity, label;
	sui_push_frame(pos, size);
	fresh = MF_Fresh();
	ago = (mf_seen > 0) ? MF_Ago(time - mf_seen) : "";
	if (!MF_Online())
		ui_para([16, top], size_x - 32, SZ_LABEL, 20,
		        "Friends needs online features enabled in Settings / Privacy.", COL_DIM, TRUE);
	else if (mf_linkstate < 0)
		ui_para([16, top], size_x - 32, SZ_LABEL, 20, "Link Steam in a lobby to use Friends and private chat.", COL_DIM, TRUE);
	else if (mf_count < 0)
	{
		status = mf_note;
		if (!strcmp(status, "")) status = mf_req ? "Loading your friends..." : "Friends unavailable. Link Steam on an account-enabled lobby once, then you can see friends here without loading a map. An unavailable list does not mean your friends are offline.";
		ui_para([16, top], size_x - 32, SZ_LABEL, 20, status, COL_DIM, TRUE);
	}
	else if (!mf_count)
		ui_para([16, top], size_x - 32, SZ_LABEL, 20,
		        "No friends yet. Open a player's profile and select Add friend.", COL_DIM, TRUE);
	else
	{
		if (fresh)
			status = strcmp(mf_note, "") ? mf_note : "Private lobby presence";
		else
		{
			status = (mf_seen > 0) ? strcat("Updated ", ago, " ago") : "Saved list";
			if (mf_req)
				status = strcat(status, " -- refreshing");
			else if (strcmp(mf_note, ""))
				status = strcat(status, " -- ", mf_note);
		}
		UK_Text([16, top], 12, UK_Fit(status, size_x - 32, 12), COL_DIM, 1);
		UK_Rule([12, top + 20], size_x - 24);
		sui_list_view_begin("mf_list", [12, top + 24], [size_x - 24, max(1, size_y - top - 36)], [size_x - 38, MF_ROW_H], mf_count, mf_scroll, [0, 5]);
		rp = '0 0 0';
		for (i = sui_list_item(rp); i > -1; i = sui_list_item(rp))
		{
			at = tokenize(bufstr_get(mf_rows, i));
			if (at != 6 && at != 7 && at != 8) continue;
			who = argv(0);
			rel = stof(argv(1));
			flag = stof(argv(2));
			online = (rel == 3 && flag == 1 && fresh);
			menuonline = (rel == 3 && at == 8 && stof(argv(7)) == 1 && fresh);
			nm = uri_unescape(argv(3));
			map = uri_unescape(argv(5));
			activity = at >= 7 ? uri_unescape(argv(6)) : "";
			activity = MF_Activity(map, activity);     // tokenizes: every argv above is read
			alpha = (online || menuonline) ? 1 : 0.45;
			room = size_x - 92;
			// Keep Join on the location in the sidebar; spell it out too in the full list.
			joinw = (size_x >= 508 && online && MF_WhoSafe(who)) ? 48 : 0;
			bw = 0;
			label = "";
			if (rel == 3 && MF_WhoSafe(who))
			{
				label = MC_Unread(who) ? sprintf("Message (%g)", MC_Unread(who)) : "Message";
				if (room - stringwidth(label, TRUE, SZ_LABEL) - 34 < 90)
					label = MC_Unread(who) ? sprintf("%g new", MC_Unread(who)) : "Msg";
				bw = ceil(UK_TextW(label, 12)) + 6;
			}
			else if (rel == 2 && !MF_Direct() && MF_WhoSafe(who)) bw = 64;
			if (bw) room -= bw + joinw + 10;
			status = fresh ? "Offline" : "Checking...";
			if (rel == 1) status = "Added -- waiting for them";
			if (rel == 2) status = "Added you";
			if (rel == 4) status = "Blocked";
			if (menuonline) status = "Main menu";
			if (online)
				hit = MF_Row(strcat("mf_r", who), rp, size_x - 38, room, who, nm, "", map,
				             strcmp(activity, "") ? strcat("  ", activity) : "", SUI_THEME_GOOD, alpha, TRUE);
			else
			{
				if (rel == 3 && flag == 2) status = strcat("Last seen: ", map);
				hit = MF_Row(strcat("mf_r", who), rp, size_x - 38, room, who, nm, status, "", "",
				             menuonline ? SUI_THEME_GOOD : COL_DIM, alpha, FALSE);
			}
			if (hit == 1 && MF_WhoSafe(who)) MStats_Player(who);
			if (joinw)
			if (UK_Link(strcat("mf_join", who), rp + [size_x - 46 - bw - joinw, 8], [joinw - 8, 26], "Join", 12, SUI_THEME_GOOD)) hit = 2;
			// Only the location or explicit Join link can start a join.
			if (hit == 2 && MF_WhoSafe(who))
			if (!ui_join_busy())
			{
				if (!MF_Direct()) localcmd(sprintf("friends_menu_join %s\n", who));
				else MF_Join(who);
			}
			if (rel == 2 && !MF_Direct() && MF_WhoSafe(who))
			if (UK_Link(strcat("mf_add", who), rp + [size_x - 46 - bw, 8], [bw, 26], "Add back", 12, SUI_THEME_GOOD))
				localcmd(sprintf("friends_menu_add %s\n", who));
			if (rel == 3 && MF_WhoSafe(who))
			if (UK_Link(strcat("mf_msg", who), rp + [size_x - 46 - bw, 8], [bw, 26], label, 12,
			            MC_Unread(who) ? SUI_THEME_WARN : COL_TEXT))
				MC_Message(who, nm);
		}
		sui_list_view_end();
	}
	sui_pop_frame();
};

void(vector pos, vector size) MF_Draw =
{
	sui_style_panel(pos, size, 12, 1);
	MF_List(pos, size, 52);
};

void(vector pos, vector size) MF_OnlineDraw =
{
	local float cy, i, fresh, bw, hit;
	local vector rp;
	local string headline, name, status, map, activity, who, addr;
	sui_style_panel(pos, size, 12, 1);
	sui_push_frame(pos, size);
	cy = 52;
	fresh = (mf_online_seen > 0 && time >= mf_online_seen && time - mf_online_seen <= 16);
	// P2326: a list under 2 minutes old stays up while it refreshes (it was hidden at 16 s until the next answer).
	if (!fresh && mf_online_seen > 0 && time >= mf_online_seen && time - mf_online_seen <= 120 && mf_online_count)
	{
		fresh = TRUE;
		if (!strcmp(mf_online_note, "")) MF_OnlineNote("Updating...");
	}
	headline = "";
	if (!MF_Online()) headline = "Enable online features in Settings / Privacy to see Online Players.";
	else if (isdemo()) headline = "Online Players is not available during a demo.";
	else if (!checkbuiltin(friends_sign)) headline = "Update World of Surf to use Online Players.";
	else if (!fresh) headline = strcmp(mf_online_note, "") ? mf_online_note : "Checking who's online...";
	if (strcmp(headline, ""))
		ui_para([16, cy], size_x - 32, '12 12 0', 16, headline, COL_DIM, TRUE);
	else
	{
		headline = mf_online_note;
		if (!strcmp(headline, ""))
			headline = mf_online_count ? sprintf("%g online", mf_online_total) : "Nobody is online right now.";
		bw = mf_online_pages > 1 ? 95 : 16;
		sui_text([16, cy + 6], '12 12 0', ui_fit_text(headline, size_x - 16 - bw, '12 12 0'), COL_DIM, 1, 0);
		if (mf_online_pages > 1)
		{
			if (ui_button("mf_online_prev", [size_x - 88, cy], '32 24 0', "<") && !mf_wire && mf_online_page > 0)
			{
				mf_online_want = mf_online_page - 1;
				mf_online_next = 0;
			}
			if (ui_button("mf_online_next", [size_x - 48, cy], '32 24 0', ">") && !mf_wire && mf_online_page + 1 < mf_online_pages)
			{
				mf_online_want = mf_online_page + 1;
				mf_online_next = 0;
			}
		}
		cy += 28;
		if (mf_online_count && size_y > cy + 12)
		{
			sui_list_view_begin("mf_online_list", [12, cy], [size_x - 24, size_y - cy - 12],
			                    [size_x - 38, MF_ROW_H], mf_online_count, mf_online_scroll, [0, 5]);
			rp = '0 0 0';
			for (i = sui_list_item(rp); i > -1; i = sui_list_item(rp))
			{
				if (tokenize(bufstr_get(mf_online_rows, i)) != 6) continue;
				name = uri_unescape(argv(0)); status = uri_unescape(argv(1));
				map = uri_unescape(argv(2)); activity = uri_unescape(argv(3));
				who = argv(4); addr = uri_unescape(argv(5));
				activity = MF_Activity(map, activity);     // tokenizes: every argv above is read
				if (strcmp(map, "")) status = strcat(status, " -- ");
				if (strcmp(activity, "")) activity = strcat(" / ", activity);
				hit = MF_Row(sprintf("mf_on%g_", i), rp, size_x - 38, size_x - 92, who, name, status, map, activity,
				             SUI_THEME_GOOD, 1, strcmp(addr, "") != 0);
				if (hit == 1 && MF_WhoSafe(who)) MStats_Player(who);
				if (hit == 2 && strcmp(addr, "")) MF_OnlineJoin(addr, map);
			}
			sui_list_view_end();
		}
	}
	sui_pop_frame();
};
