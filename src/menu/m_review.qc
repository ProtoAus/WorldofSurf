/*
  P2398: the admin's Review tab. Shown only while the engine holds a game review token (uri_review("") answers 1);
  the token never reaches this VM: uri_review adds it as an Authorization header for play.proto.bar's
  /admin/api/game/ routes (pr_bgcmd.c). The tab lists the queue, downloads one run's review copy to
  data/review/review-<id>.rec, opens its map locally paused at the marker (cl_watch.qc Watch_ReviewPending), and
  sends Approve or Reject with the filing stamp and digest it listed, so a decision cannot land on a run filed again.

  Download and open take a real key or click (ui_synth): a console line or ui_key can be a server's. The decision's
  confirm takes a real mouse click (a server can open the menu while a key is held). Nothing is fetched or opened
  while on a remote server or a demo, and only with the online terms accepted. The copy opened is the one this
  session downloaded and checked against the server's end line (reviewend <id> <sha256>), written out just before
  its map starts: a server's CSQC can write data/review/, so a file there is never trusted. Copies are deleted after
  a decision and at menu start. A test build (fteqcc -DMRV_TEST) lets the console drive every step, rig only.
*/
float(string path, float id, string mimetype, string data) uri_review = #0:uri_review;

#define MRV_MAX     40
#define MRV_S       10          // strings per item in mrv_s: id filed sha map name short why mark source style
#define MRV_ID      0
#define MRV_FILED   1
#define MRV_SHA     2
#define MRV_MAP     3
#define MRV_NAME    4
#define MRV_SHORT   5
#define MRV_WHY     6
#define MRV_MARK    7
#define MRV_SOURCE  8
#define MRV_STYLE   9
#define MRV_LIST_EVERY 60       // s: a shown tab lists again this often
#define MRV_WAIT     30         // s: a list or a decision with no answer by then is given up (the HTTP client has no timeout)
#define MRV_WAIT_GET 240        // s: the same for a download

float mrv_s;                    // strbuf of item strings
float mrv_n, mrv_sel, mrv_top, mrv_more;
float mrv_at[MRV_MAX], mrv_track[MRV_MAX], mrv_leg[MRV_MAX], mrv_ms[MRV_MAX], mrv_done[MRV_MAX];
string mrv_held, mrv_heldkey;                   // this session's checked copy (zoned) and its id/filed/sha
float mrv_armat;                                // keys act from this time: one held as the screen opened does not
float mrv_listreq, mrv_listed_at, mrv_state;    // mrv_state: 0 never listed, 1 listing, 2 listed, 3 failed
// Requests remember their run by id: a list that lands meanwhile reorders the rows.
float mrv_getreq, mrv_getopen;                  // the download in flight; open its map when it lands
float mrv_getat, mrv_decat;                     // when the download and the decision were asked for
float mrv_dropreq;                              // a list in flight when a decision landed: its reply is stale
float mrv_decreq;                               // the decision in flight
float mrv_confirm;                              // 1 approve or 2 reject waiting for a confirm, for run mrv_cfor
string mrv_getid, mrv_getkey, mrv_decid, mrv_cfor;    // mrv_getkey: the run's id/filed/sha when it was asked for
string mrv_status;                              // the one line under the panel
vector mrv_status_col;
string mrv_wrapfor;                             // the why text the wrapped lines below are for, at mrv_wrapw
float mrv_wrapw, mrv_wrapn;
string mrv_wrap[12];

string(float i, float k) MRv_S = { return bufstr_get(mrv_s, i * MRV_S + k); };

float(string h) MRv_Hex =
{
	local float k, c;
	if (strlen(h) != 64) return FALSE;
	for (k = 0; k < 64; k++)
	{
		c = str2chr(h, k);
		if (!((c >= 48 && c <= 57) || (c >= 97 && c <= 102))) return FALSE;
	}
	return TRUE;
};

float(string id) MRv_Find =
{
	local float i;
	for (i = 0; i < mrv_n; i++)
		if (!strcmp(MRv_S(i, MRV_ID), id)) return i;
	return -1;
};

string(string old, string v) MRv_Keep =
{
	if (strcmp(old, "")) strunzone(old);
	return strzone(v);
};

string(float i) MRv_Key = { return strcat(MRv_S(i, MRV_ID), " ", MRv_S(i, MRV_FILED), " ", MRv_S(i, MRV_SHA)); };
float(float i) MRv_Got = { return (i >= 0 && i < mrv_n && strcmp(mrv_held, "") && !strcmp(mrv_heldkey, MRv_Key(i))); };

void() MRv_Drop =
{
	if (strcmp(mrv_heldkey, ""))
		fremove(strcat("data/review/review-", substring(mrv_heldkey, 0, strstrofs(mrv_heldkey, " ")), ".rec"));
	mrv_held = MRv_Keep(mrv_held, "");
	mrv_heldkey = MRv_Keep(mrv_heldkey, "");
};

// Online, on no remote server and no demo: else a review is neither fetched nor opened. -> what is wrong, or "".
string() MRv_Where =
{
	if (cvar("rec_terms") < FS_TERMS_ONLINE) return "accept the online terms first (F2)";
	if (isdemo()) return "stop the demo first: a review opens in a local game";
	if (clientstate() == 2 && !isserver()) return "leave the server first: a review opens in a local game";
	return "";
};

void(string s, vector col) MRv_Say =
{
	if (strcmp(mrv_status, "")) strunzone(mrv_status);
	mrv_status = strzone(s);
	mrv_status_col = col;
	print(strcat("review: ", s, "\n"));
};

// Copies are re-downloadable views of other players' runs: none outlives a session.
void() MRv_ClearCopies =
{
	local searchhandle h;
	local float i, n;
	h = search_begin("data/review/review-*.rec", TRUE, TRUE);
	if (h < 0) return;
	n = search_getsize(h);
	for (i = 0; i < n; i++)
		fremove(search_getfilename(h, i));
	search_end(h);
};

void() MRv_Init =
{
	mrv_s = buf_create();
	MRv_ClearCopies();
};

float() MRv_Have =
{
	local float had;
	if (!checkbuiltin(uri_review)) return FALSE;
	had = mrv_have;
	mrv_have = uri_review("", 0, "", "");
	if (had && !mrv_have) { mrv_n = 0; mrv_confirm = 0; MRv_Drop(); }     // forgotten: nothing of the queue stays
	if (!had && mrv_have) mrv_state = 0;                                    // new: the tab lists on its next frame
	return mrv_have;
};

// The screen just came up: a key already held (Enter while typing, say) is not a press on it.
void() MRv_Arm = { mrv_armat = time + 0.5; };

string(float ms) MRv_Time =
{
	local float m, s;
	if (ms <= 0) return "-";
	m = floor(ms / 60000);
	s = (ms - m * 60000) / 1000;
	return m ? sprintf("%d:%06.3f", m, s) : sprintf("%.3f", s);
};

string(float i) MRv_Track =
{
	local string w;
	w = (mrv_track[i] <= 0) ? "Main" : sprintf("Bonus %d", mrv_track[i]);
	if (mrv_leg[i] > 0) w = sprintf("%s / Stage %d", w, mrv_leg[i]);
	return w;
};

float(string m) MRv_MapOk =
{
	if (!strlen(m) || strlen(m) > 64 || strstrofs(m, "..") >= 0) return FALSE;
	return ui_file_exists(strcat("maps/", m, ".bsp"));
};

void() MRv_List =
{
	if (!MRv_Have() || mrv_listreq) return;
	mrv_listed_at = time;           // a failed start too: the tab's 60 s refresh must not retry it every frame
	if (cvar("rec_terms") < FS_TERMS_ONLINE) { mrv_state = 3; MRv_Say("accept the online terms first (F2)", SUI_THEME_WARN); return; }
	mrv_listreq = Lob_NextReq();
	if (!uri_review("/admin/api/game/queue", mrv_listreq, "", ""))
	{
		mrv_listreq = 0; mrv_state = 3;
		MRv_Say("could not ask the server (ui_review_origin?)", SUI_THEME_BAD);
		return;
	}
	mrv_state = (mrv_state == 2) ? 2 : 1;
};

void() MRv_Open =
{
	if (!MRv_Have()) { print("review: no game review token (Admin > Review on the website, then ui_review_token)\n"); return; }
	if (!menu_active) m_open();
	menu_screen = SCREEN_REVIEW;
	MRv_Arm();
	if (mrv_state != 1) MRv_List();
};

string(float code) MRv_Code =
{
	if (code == 401) return "the server refused the token: make a new one on the website";
	if (code == 409) return "this run was filed again or changed: the list is refreshed";
	if (code == 429) return "too many requests: wait a minute";
	if (code == 404) return "not on the server any more";
	if (code >= 900) return "no answer from the server";
	return sprintf("the server answered %d", code);
};

void(string body) MRv_Parse =
{
	local int root, items, it, node;
	local float i, n, k, keep, oldid;
	local string v;
	oldid = mrv_n ? stof(MRv_S(mrv_sel, MRV_ID)) : -1;
	root = json_parse(body);
	if (!root) { MRv_Say("the queue reply could not be read", SUI_THEME_BAD); mrv_state = 3; return; }
	items = json_find_object_child(root, "items");
	n = items ? min(json_get_length(items), MRV_MAX) : 0;
	buf_del(mrv_s);
	mrv_s = buf_create();
	mrv_n = 0;
	for (i = 0; i < n; i++)
	{
		it = json_get_child_at_index(items, i);
		node = json_find_object_child(it, "id");
		if (!node || json_get_value_type(node) != 1) continue;
		bufstr_set(mrv_s, mrv_n * MRV_S + MRV_ID, Mlb_Itos(json_get_integer(node)));
		bufstr_set(mrv_s, mrv_n * MRV_S + MRV_FILED, Mlb_Itos(json_get_integer(json_find_object_child(it, "filed"))));
		bufstr_set(mrv_s, mrv_n * MRV_S + MRV_SHA, json_get_string(json_find_object_child(it, "sha")));
		bufstr_set(mrv_s, mrv_n * MRV_S + MRV_MAP, json_get_string(json_find_object_child(it, "map")));
		bufstr_set(mrv_s, mrv_n * MRV_S + MRV_NAME, json_get_string(json_find_object_child(it, "name")));
		bufstr_set(mrv_s, mrv_n * MRV_S + MRV_SHORT, json_get_string(json_find_object_child(it, "short")));
		bufstr_set(mrv_s, mrv_n * MRV_S + MRV_WHY, json_get_string(json_find_object_child(it, "why")));
		bufstr_set(mrv_s, mrv_n * MRV_S + MRV_MARK, json_get_string(json_find_object_child(it, "mark")));
		bufstr_set(mrv_s, mrv_n * MRV_S + MRV_SOURCE, json_get_string(json_find_object_child(it, "source")));
		bufstr_set(mrv_s, mrv_n * MRV_S + MRV_STYLE, json_get_string(json_find_object_child(it, "style")));
		node = json_find_object_child(it, "at");
		mrv_at[mrv_n] = (node && json_get_value_type(node) == 1) ? json_get_float(node) : -1;
		mrv_track[mrv_n] = json_get_float(json_find_object_child(it, "track"));
		mrv_leg[mrv_n] = json_get_float(json_find_object_child(it, "leg"));
		mrv_ms[mrv_n] = json_get_float(json_find_object_child(it, "ms"));
		mrv_done[mrv_n] = FALSE;
		// A sha that is not 64 hex characters, or a filing stamp of 0, could not be decided: drop the row.
		v = MRv_S(mrv_n, MRV_SHA);
		keep = (strlen(v) == 64 && stof(MRv_S(mrv_n, MRV_FILED)) > 0 && MRv_Hex(v));
		if (keep) mrv_n++;
	}
	node = json_find_object_child(root, "more");
	mrv_more = (node && json_get_float(node));
	json_free(root);
	mrv_state = 2;
	mrv_sel = 0;
	for (k = 0; k < mrv_n; k++)
		if (stof(MRv_S(k, MRV_ID)) == oldid) mrv_sel = k;
	mrv_top = min(mrv_top, max(0, mrv_n - 1));
	mrv_confirm = 0;                // a list can change what the prompt named
	keep = FALSE;                   // the held copy survives only if its run is listed with the same filing and digest
	for (k = 0; k < mrv_n; k++)
		if (!strcmp(mrv_heldkey, MRv_Key(k))) keep = TRUE;
	if (!keep) MRv_Drop();
	MRv_Say(sprintf("%d to review%s", mrv_n, mrv_more ? " (more on the website)" : ""), SUI_THEME_MUTED);
};

void(float i, float andopen) MRv_Get =
{
	if (mrv_getreq || i < 0 || i >= mrv_n) return;
	if (strcmp(MRv_Where(), "")) { MRv_Say(MRv_Where(), SUI_THEME_WARN); return; }
	mrv_getid = MRv_Keep(mrv_getid, MRv_S(i, MRV_ID));
	mrv_getkey = MRv_Keep(mrv_getkey, MRv_Key(i));
	mrv_getopen = andopen;
	mrv_getreq = Lob_NextReq();
	mrv_getat = time;
	if (!uri_review(sprintf("/admin/api/game/run/%s/rec?filed=%s&sha=%s", MRv_S(i, MRV_ID), MRv_S(i, MRV_FILED),
	                        MRv_S(i, MRV_SHA)), mrv_getreq, "", ""))
	{
		mrv_getreq = 0;
		MRv_Say("the download could not start", SUI_THEME_BAD);
		return;
	}
	MRv_Say(sprintf("downloading #%s...", MRv_S(i, MRV_ID)), SUI_THEME_MUTED);
};

// The copy is the server's review_export: "FTESURF-REC n", "review <id> <kind> <seconds|->", the recording, then
// "reviewend <id> <sha256 of everything before that line>". -> the copy without its end line, or "" if it is not that.
string(float i, string body) MRv_Check =
{
	local float nl, e;
	local string copy;
	nl = strstrofs(body, "\n");
	if (nl < 0 || strstrofs(body, "FTESURF-REC ") != 0) return "";
	if (strstrofs(body, strcat("\nreview ", MRv_S(i, MRV_ID), " ")) != nl) return "";
	e = strstrofs(body, "\nreviewend ");
	if (e < 0) return "";           // cut short
	copy = substring(body, 0, e + 1);
	tokenize(substring(body, e + 1, -1));
	if (strcmp(argv(0), "reviewend") || strcmp(argv(1), MRv_S(i, MRV_ID)) || !MRv_Hex(argv(2))) return "";
	if (strcmp(strtolower(digest_hex("SHA256", copy)), argv(2))) return "";
	return copy;
};

float() MRv_Write =
{
	local filestream fh;
	local string id;
	id = substring(mrv_heldkey, 0, strstrofs(mrv_heldkey, " "));
	fh = fopen(strcat("review/review-", id, ".rec"), FILE_WRITE);
	if (fh < 0) return FALSE;
	fputs(fh, mrv_held);
	fclose(fh);
	return TRUE;
};

void(float i) MRv_Play =
{
	local string m;
	if (!MRv_Got(i)) return;
	if (strcmp(MRv_Where(), "")) { MRv_Say(MRv_Where(), SUI_THEME_WARN); return; }
	m = MRv_S(i, MRV_MAP);
	if (!MRv_MapOk(m) || !ui_mapname_plain(m))
	{
		MRv_Say(sprintf("%s is not installed here: get the map first (exact name)", m), SUI_THEME_WARN);
		return;
	}
	if (ui_dl_holds(m)) { MRv_Say(sprintf("%s is still downloading", m), SUI_THEME_WARN); return; }
	if (!MRv_Write()) { MRv_Say("the review copy could not be written", SUI_THEME_BAD); return; }
	// For cl_watch.qc after the map change, at the player's level: the engine takes these from nobody else.
	localcmd_local(sprintf("set ui_review_id \"%s\"\n", MRv_S(i, MRV_ID)));
	localcmd_local(sprintf("set ui_review_map \"%s\"\n", m));
	localcmd_local(sprintf("set ui_review_start \"%s\"\n", ftos(gettime(0))));
	localcmd_local(sprintf("set ui_review_sha \"%s\"\n", strtolower(digest_hex("SHA256", mrv_held))));     // the local game checks the file it opens
	MRv_Say(sprintf("opening #%s on %s at its marker", MRv_S(i, MRV_ID), m), SUI_THEME_MUTED);
	mrv_opening = TRUE;
	ui_playlocal_now(m);
	mrv_opening = FALSE;
};

void(float i, float act) MRv_Decide =
{
	if (mrv_decreq || i < 0 || i >= mrv_n) return;
	// a server can open this tab and point at Confirm (ui_review, ui_hover): no decision while on one
	if (strcmp(MRv_Where(), "")) { MRv_Say(MRv_Where(), SUI_THEME_WARN); return; }
	mrv_decid = MRv_Keep(mrv_decid, MRv_S(i, MRV_ID));
	mrv_decreq = Lob_NextReq();
	mrv_decat = time;
	if (!uri_review(sprintf("/admin/api/game/run/%s/decide", MRv_S(i, MRV_ID)), mrv_decreq,
	                "application/x-www-form-urlencoded",
	                sprintf("action=%s&filed=%s&sha=%s&note=in%%20game", act == 1 ? "approve" : "reject",
	                        MRv_S(i, MRV_FILED), MRv_S(i, MRV_SHA))))
	{
		mrv_decreq = 0;
		MRv_Say("the decision could not be sent", SUI_THEME_BAD);
		return;
	}
	MRv_Say(sprintf("sending %s for #%s...", act == 1 ? "approve" : "reject", MRv_S(i, MRV_ID)), SUI_THEME_MUTED);
};

// The connection can die without a word: a request that got no answer is given up, and a late reply is ignored.
void() MRv_Expire =
{
	if (mrv_listreq && time - mrv_listed_at > MRV_WAIT)
	{
		mrv_listreq = 0; mrv_state = 3;
		MRv_Say("no answer from the server: refresh to try again", SUI_THEME_BAD);
	}
	if (mrv_getreq && time - mrv_getat > MRV_WAIT_GET)
	{
		mrv_getreq = 0;
		MRv_Say("the download got no answer: try again", SUI_THEME_BAD);
	}
	if (mrv_decreq && time - mrv_decat > MRV_WAIT)
	{
		mrv_decreq = 0;
		if (mrv_listreq) { mrv_dropreq = mrv_listreq; mrv_listreq = 0; }
		MRv_List();
		MRv_Say(sprintf("no answer about #%s: it may be decided or not, check the new list", mrv_decid), SUI_THEME_BAD);
	}
};

// From URI_Get_Callback. TRUE when the id was one of this tab's.
float(float reqid, float code, string body) MRv_Reply =
{
	local float i, ok;
	local int root;
	local string v;
	if (!reqid) return FALSE;
	if (reqid == mrv_dropreq)
	{	// listed before the decision landed: it may still show the decided run
		mrv_dropreq = 0;
		return TRUE;
	}
	if (reqid == mrv_listreq)
	{
		mrv_listreq = 0;
		if (code) { mrv_state = 3; MRv_Say(MRv_Code(code), SUI_THEME_BAD); }
		else MRv_Parse(body);
		return TRUE;
	}
	if (reqid == mrv_getreq)
	{
		mrv_getreq = 0;
		i = MRv_Find(mrv_getid);
		if (code) { MRv_Say(MRv_Code(code), SUI_THEME_BAD); if (code == 409) MRv_List(); return TRUE; }
		if (i < 0 || strcmp(MRv_Key(i), mrv_getkey)) return TRUE;     // re-listed with another filing since the ask
		v = MRv_Check(i, body);
		if (!strcmp(v, "")) { MRv_Say("the review copy arrived incomplete or altered: download it again", SUI_THEME_BAD); return TRUE; }
		MRv_Drop();
		mrv_held = MRv_Keep(mrv_held, v);
		mrv_heldkey = MRv_Keep(mrv_heldkey, mrv_getkey);
		MRv_Say(sprintf("#%s downloaded and checked (%d KB)", MRv_S(i, MRV_ID), ceil(strlen(v) / 1024)), SUI_THEME_GOOD);
		if (mrv_getopen && menu_active && menu_screen == SCREEN_REVIEW) MRv_Play(i);
		return TRUE;
	}
	if (reqid == mrv_decreq)
	{
		mrv_decreq = 0;
		if (code) { MRv_Say(MRv_Code(code), SUI_THEME_BAD); if (code == 409) MRv_List(); return TRUE; }
		// 0 is also what a transport failure reads as: only the server's "ok": true is a decision
		ok = FALSE;
		root = json_parse(body);
		if (root) { ok = (json_get_float(json_find_object_child(root, "ok")) == 1); json_free(root); }
		if (!ok) { MRv_Say("no confirmation from the server: refresh and check before deciding again", SUI_THEME_BAD); MRv_List(); return TRUE; }
		i = MRv_Find(mrv_decid);
		if (i >= 0) mrv_done[i] = TRUE;
		if (!strcmp(substring(mrv_heldkey, 0, strlen(mrv_decid) + 1), strcat(mrv_decid, " "))) MRv_Drop();
		fremove(strcat("data/review/review-", mrv_decid, ".rec"));
		MRv_Say(sprintf("#%s decided: the list is refreshed", mrv_decid), SUI_THEME_GOOD);
		if (mrv_listreq) { mrv_dropreq = mrv_listreq; mrv_listreq = 0; }
		MRv_List();
		return TRUE;
	}
	return FALSE;
};

// A button or key on the selected item: ui_key / ui_click (ui_synth) are console lines, refused like
// MRv_ConsoleAct's. A test build lets them through. (The confirm also needs a mouse click: MRv_Draw, MRv_Input.)
float() MRv_Hand =
{
#ifdef MRV_TEST
	return TRUE;
#else
	if (ui_synth()) { MRv_Say("that takes a real key or click", SUI_THEME_WARN); return FALSE; }
	return TRUE;
#endif
};

void(float what) MRv_Act =       // 1 download, 2 open, 3 approve, 4 reject, 5 confirm, 6 cancel
{
	local float i;
	i = mrv_sel;
	if (what == 6) { if (mrv_confirm) MRv_Say("cancelled", SUI_THEME_MUTED); mrv_confirm = 0; return; }
	if (i < 0 || i >= mrv_n || mrv_done[i] || mrv_getreq || mrv_decreq) return;
	if (!MRv_Hand()) return;
	if (what == 1) MRv_Get(i, FALSE);
	else if (what == 2) { if (MRv_Got(i)) MRv_Play(i); else MRv_Get(i, TRUE); }
	else if (what == 3 || what == 4)
	{
		if (strcmp(MRv_Where(), "")) { MRv_Say(MRv_Where(), SUI_THEME_WARN); return; }
		mrv_confirm = what - 2;
		mrv_cfor = MRv_Keep(mrv_cfor, MRv_S(i, MRV_ID));
		MRv_Say(sprintf("%s #%s on %s? Click Confirm to send, Esc to cancel", what == 3 ? "Approve" : "Reject",
		                MRv_S(i, MRV_ID), MRv_S(i, MRV_MAP)), what == 3 ? SUI_THEME_GOOD : SUI_THEME_BAD);
	}
	else if (what == 5 && mrv_confirm && !strcmp(mrv_cfor, MRv_S(i, MRV_ID)))
	{
		MRv_Decide(i, mrv_confirm);
		mrv_confirm = 0;
	}
};

void(float i) MRv_Select =
{
	if (!mrv_n) return;
	mrv_sel = bound(0, i, mrv_n - 1);
	if (mrv_confirm && strcmp(mrv_cfor, MRv_S(mrv_sel, MRV_ID))) mrv_confirm = 0;
};

void(string text, float w, float tsz) MRv_Wrap =
{
	local float n, k, ww;
	local string line, word;
	if (!strcmp(text, mrv_wrapfor) && w == mrv_wrapw) return;
	if (strcmp(mrv_wrapfor, "")) strunzone(mrv_wrapfor);
	mrv_wrapfor = strzone(text);
	mrv_wrapw = w;
	for (k = 0; k < mrv_wrapn; k++) strunzone(mrv_wrap[k]);
	mrv_wrapn = 0;
	n = tokenizebyseparator(text, " ");
	line = "";
	for (k = 0; k < n && mrv_wrapn < 12; k++)
	{
		word = argv(k);
		ww = UK_TextW(strcat(line, strcmp(line, "") ? " " : "", word), tsz);
		if (ww > w && strcmp(line, ""))
		{
			mrv_wrap[mrv_wrapn] = strzone(line);
			mrv_wrapn++;
			line = word;
		}
		else line = strcat(line, strcmp(line, "") ? " " : "", word);
	}
	if (strcmp(line, "") && mrv_wrapn < 12) { mrv_wrap[mrv_wrapn] = strzone(line); mrv_wrapn++; }
};

void(vector sz) MRv_Draw =
{
	local vector p, lp, dp, bsz;
	local float i, rows, lw, dw, y, k, ok, busy, got, act, rw, lines;
	local string s;

	UK_Scale(16);
	if (!mrv_have)
	{
		UK_Empty([uk_pad, uk_pad], sz_x - uk_pad * 2, uk_t, "No game review token on this computer.",
		         "Make one on the website (Admin > Review > Game review token), then type ui_review_token and paste it.",
		         SUI_THEME_MUTED);
		return;
	}
	MRv_Expire();
	if (!mrv_listreq && !mrv_confirm && (!mrv_state || (mrv_state != 1 && time - mrv_listed_at > MRV_LIST_EVERY)))
		MRv_List();
	act = 0;
	lw = floor(min(sz_x * 0.46, 620));
	dw = sz_x - lw - uk_pad * 3;
	p = [uk_pad, uk_pad];
	sui_style_panel([0, 0], sz, uk_rad, 0.9);
	UK_Text(p, uk_tt, "Review", SUI_THEME_TEXT, 1);
	if (UK_ButtonEx("mrv_refresh", [lw + uk_pad - 110, p_y], [110, uk_chiph + 4], mrv_listreq ? "listing" : "Refresh",
	                uk_ts, UK_PLAIN, !mrv_listreq, FALSE))
		MRv_List();
	y = p_y + uk_tt + uk_pad;
	lp = [uk_pad, y];
	rows = max(1, floor((sz_y - y - uk_pad * 3 - uk_ts) / (uk_rowh * 2)));
	if (mrv_sel < mrv_top) mrv_top = mrv_sel;
	if (mrv_sel >= mrv_top + rows) mrv_top = mrv_sel - rows + 1;
	if (!mrv_n)
		UK_Empty(lp, lw, uk_t, mrv_state == 1 ? "Listing..." : (mrv_state == 3 ? "The queue could not be listed." : "Nothing to review."),
		         mrv_state == 3 ? mrv_status : "", SUI_THEME_MUTED);
	for (k = 0; k < rows && mrv_top + k < mrv_n; k++)
	{
		i = mrv_top + k;
		s = strcat("mrv_row", ftos(i));
		sui_action_element(lp, [lw, uk_rowh * 2 - 2], s, sui_noop);
		if (i == mrv_sel) UK_RowBar(lp, lw, uk_rowh * 2 - 2, uk_rad * 0.5, SUI_THEME_SELECTED, 0.85);
		else if (sui_is_hovered(s)) UK_RowBar(lp, lw, uk_rowh * 2 - 2, uk_rad * 0.5, SUI_THEME_HOVER, 1);
		if (sui_is_released(s)) act = -1 - i;
		s = mrv_at[i] >= 0 ? sprintf("at %.2f s", mrv_at[i]) : "no marker";
		rw = UK_TextW(s, uk_ts);
		UK_TextR(lp + [lw - 8, 4 + uk_t - uk_ts], uk_ts, s, mrv_at[i] >= 0 ? SUI_THEME_WARN : SUI_THEME_DIM, 1);
		UK_Text(lp + [8, 4], uk_t, UK_Fit(sprintf("#%s  %s", MRv_S(i, MRV_ID), MRv_S(i, MRV_MAP)), lw - rw - 28, uk_t),
		        mrv_done[i] ? SUI_THEME_DIM : SUI_THEME_TEXT, 1);
		UK_Text(lp + [8, 6 + uk_t], uk_ts, UK_Fit(sprintf("%s  -  %s", MRv_S(i, MRV_SHORT), MRv_S(i, MRV_NAME)), lw - 16, uk_ts),
		        SUI_THEME_MUTED, 1);
		lp_y += uk_rowh * 2;
	}
	if (mrv_n > rows)
		UK_Text([uk_pad, y + rows * uk_rowh * 2 + 2], uk_ts, sprintf("%d-%d of %d", mrv_top + 1, min(mrv_n, mrv_top + rows), mrv_n),
		        SUI_THEME_DIM, 1);

	// The selected run: the plain reason, the marker, the map, then the actions.
	dp = [lw + uk_pad * 2, y];
	if (mrv_n)
	{
		i = mrv_sel;
		ok = MRv_MapOk(MRv_S(i, MRV_MAP));
		got = MRv_Got(i);
		busy = (mrv_getreq || mrv_decreq);
		UK_Text(dp, uk_t, UK_Fit(sprintf("#%s  %s  %s", MRv_S(i, MRV_ID), MRv_S(i, MRV_MAP), MRv_Track(i)), dw, uk_t), SUI_THEME_TEXT, 1);
		dp_y += uk_t + 6;
		UK_Text(dp, uk_ts, UK_Fit(sprintf("%s  %s  %s   digest %s", MRv_S(i, MRV_NAME), MRv_Time(mrv_ms[i]),
		        MRv_S(i, MRV_STYLE), substring(MRv_S(i, MRV_SHA), 0, 12)), dw, uk_ts), SUI_THEME_MUTED, 1);
		dp_y += uk_ts + uk_pad;
		UK_Text(dp, uk_t, UK_Fit(MRv_S(i, MRV_SHORT), dw, uk_t), SUI_THEME_WARN, 1);
		dp_y += uk_t + 6;
		// The actions keep their place at the bottom; the reason gets the lines left above them.
		lines = floor((sz_y - dp_y - uk_pad * 2 - uk_ts * 3 - uk_ctlh * 3 - uk_gap * 3 - 16) / (uk_ts + 4));
		MRv_Wrap(MRv_S(i, MRV_WHY), dw, uk_ts);
		for (k = 0; k < mrv_wrapn && k < lines; k++)
		{
			UK_Text(dp, uk_ts, (k == lines - 1 && k < mrv_wrapn - 1) ? UK_Fit(strcat(mrv_wrap[k], " ..."), dw, uk_ts) : mrv_wrap[k],
			        SUI_THEME_TEXT, 1);
			dp_y += uk_ts + 4;
		}
		dp_y += uk_pad * 0.5;
		UK_Text(dp, uk_ts, UK_Fit(mrv_at[i] >= 0 ? sprintf("Look at %.3f s: %s", mrv_at[i], MRv_S(i, MRV_MARK))
		        : "No single moment was identified: watch the whole run.", dw, uk_ts), mrv_at[i] >= 0 ? SUI_THEME_WARN : SUI_THEME_DIM, 1);
		dp_y += uk_ts + 6;
		UK_Text(dp, uk_ts, UK_Fit(ok ? "Map installed." : "This map is not installed here (exact name): get it from Maps first.", dw, uk_ts),
		        ok ? SUI_THEME_GOOD : SUI_THEME_BAD, 1);

		// Two by two: getting it in front of you, then the decision; the confirm row under them.
		bsz = [floor((dw - uk_gap) / 2), uk_ctlh];
		dp_y = sz_y - uk_pad * 2 - uk_ts - uk_ctlh * 3 - uk_gap * 2;
		if (UK_ButtonEx("mrv_get", dp, bsz, got ? "Downloaded" : "Download", uk_ts, UK_PLAIN, !busy && !got && !mrv_done[i], got))
			act = 1;
		if (UK_ButtonEx("mrv_open", dp + [bsz_x + uk_gap, 0], bsz, "Open at marker", uk_ts, UK_ACCENT, !busy && ok && !mrv_done[i], FALSE))
			act = 2;
		dp_y += uk_ctlh + uk_gap;
		if (UK_ButtonEx("mrv_ok", dp, bsz, "Approve", uk_ts, UK_GO, !busy && !mrv_done[i], mrv_confirm == 1))
			act = 3;
		if (UK_ButtonEx("mrv_no", dp + [bsz_x + uk_gap, 0], bsz, "Reject", uk_ts, UK_DANGER, !busy && !mrv_done[i], mrv_confirm == 2))
			act = 4;
		dp_y += uk_ctlh + uk_gap;
		if (mrv_confirm && !strcmp(mrv_cfor, MRv_S(i, MRV_ID)))
		{
			// nokb: the confirm takes the mouse, never Enter or the arrow keys' focus
			if (UK_ButtonEx("mrv_yes", dp, bsz, mrv_confirm == 1 ? "Confirm approve" : "Confirm reject",
			                uk_ts, mrv_confirm == 1 ? UK_GO : UK_DANGER, !busy, FALSE, TRUE))
				act = 5;
			if (UK_ButtonEx("mrv_cancel", dp + [bsz_x + uk_gap, 0], bsz, "Cancel", uk_ts, UK_QUIET, TRUE, FALSE))
				act = 6;
		}
	}
	UK_Text([uk_pad, sz_y - uk_pad - uk_ts], uk_ts, UK_Fit(mrv_status, sz_x - uk_pad * 2 - 360, uk_ts), mrv_status_col, 1);
	k = UK_Hint(sz_x - uk_pad, sz_y - uk_pad - uk_ts, uk_ts, "enter", "open");
	k = UK_Hint(k, sz_y - uk_pad - uk_ts, uk_ts, "R", "refresh");
	// After the bracket's controls: an action can rebuild the rows it read.
	if (act < 0) MRv_Select(-1 - act);
	else if (act) MRv_Act(act);
};

float(float evtype, float scanx) MRv_Input =
{
	if (evtype != IE_KEYDOWN || sui_text_input_focused) return FALSE;
	if (time < mrv_armat && scanx != K_ESCAPE) return TRUE;     // a key held as the screen opened
	if (scanx == K_UPARROW) { MRv_Select(mrv_sel - 1); return TRUE; }
	if (scanx == K_DOWNARROW) { MRv_Select(mrv_sel + 1); return TRUE; }
	if (scanx == K_PGUP) { MRv_Select(mrv_sel - 5); return TRUE; }
	if (scanx == K_PGDN) { MRv_Select(mrv_sel + 5); return TRUE; }
	if (scanx == 'r') { MRv_List(); return TRUE; }
	if (scanx == K_ENTER || scanx == K_KP_ENTER) { if (!mrv_confirm) MRv_Act(2); return TRUE; }
	if (scanx == K_ESCAPE && mrv_confirm) { MRv_Act(6); return TRUE; }
	return FALSE;
};

void(float what) MRv_ConsoleAct =
{
#ifdef MRV_TEST
	MRv_Act(what);
#else
	MRv_Say("that takes a real key or click", SUI_THEME_WARN);
#endif
};

// `ui_review` opens the tab. The rest is for the test rig: in a shipping build the console can list and select,
// and every step that downloads, opens or decides answers "that takes a real key or click".
float() MRv_Command =
{
	local string a;
	if (strcmp(argv(0), "ui_review")) return FALSE;
	a = argv(1);
	if (!strcmp(a, "") || !strcmp(a, "open")) MRv_Open();
	else if (!strcmp(a, "status"))
	{
		print(sprintf("review: token %d state %d rows %d selected %d id %s", MRv_Have(), mrv_state, mrv_n, mrv_sel + 1,
		              mrv_n ? MRv_S(mrv_sel, MRV_ID) : "-"));
		print(sprintf(" got %d confirm %d busy %d screen %d\n", MRv_Got(mrv_sel), mrv_confirm,
		              (mrv_listreq || mrv_getreq || mrv_decreq), menu_screen == SCREEN_REVIEW));
	}
	else if (!strcmp(a, "refresh")) MRv_List();
	else if (!strcmp(a, "select")) MRv_Select(stof(argv(2)) - 1);
	else if (!strcmp(a, "download")) MRv_ConsoleAct(1);
	else if (!strcmp(a, "play")) MRv_ConsoleAct(2);
	else if (!strcmp(a, "approve")) MRv_ConsoleAct(3);
	else if (!strcmp(a, "reject")) MRv_ConsoleAct(4);
	else if (!strcmp(a, "confirm")) MRv_ConsoleAct(5);
	else if (!strcmp(a, "cancel")) MRv_Act(6);
	else print("ui_review [open|status|refresh|select <n>|download|play|approve|reject|confirm|cancel]\n");
	return TRUE;
};
