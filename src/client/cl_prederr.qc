/*
  Patch 1195: prederror reports.  The engine's snap-back meter (cl_prederror, Patch 335) bumps
  cl_prederror_count; a line of cl_prederr_report units or more starts a report.  1.5 s later the
  engine dumps its comparison ring (prederr_dump) and this file writes the context beside it, both
  in data/prederr/.  P2295: then they go to the lobby by themselves (was: a box asking for F6), which
  stores them with its own header (sv_prederr.qc); a small notice says so.  The upload rides
  sendevent, one chunk per server ack.
  Capture and transport deadlines use gettime(0); gameplay and notice times use cltime.
*/
#define PE_RING      96
#define PE_EXPECT    16
#define PE_CHUNK     800
#define PE_MAXCHUNKS 400

var float pe_ring = -1;           // strbuf, circular: "time seq what" context lines
float  pe_ring_n;               // lines ever added; slot = n % PE_RING
float  pe_ok;                   // the engine has prederr_dump
float  pe_count;                // last cl_prederror_count seen
float  pe_due;                  // when the pending report is written; 0 = none pending
float  pe_err, pe_errseq;       // worst line of the pending report
float  pe_placed, pe_placed_t, pe_mark_t;   // P2974: STAT_FS_PLACED and when it changed; when the pending report's first line came
float  pe_seqlo, pe_seqhi;      // P2974: every line over the bar since the mark
float  pe_dz, pe_dz_t, pe_dz_seq;   // P2979: this player hit in Battle Surf; when this client learned of it, the command acknowledged then
float  pe_mark, pe_firsterr, pe_seat, pe_share; // latched on the first line, never opt a local window back in
float  pe_cool;                 // no new report before this
// P2311: moves this client never predicted, by when they stop counting: its own frame stall (the lobby's forced moves
// and lost commands follow), the last frame in a mode that predicts nothing (its exit restores the body), and the last
// change of the tournament play phase (Tour_StartReset / a false start's !m move every competitor).
float  pe_lastrt, pe_stall_t, pe_mode_t, pe_hold_t, pe_tour_t;
string pe_tphase;
string() Tour_PlayPhase;            // cl_tournament.qc
string pe_identity;             // exact context binding, zoned for the lifetime of the job
string pe_name;                 // sole upload job, immutable zoned stem; empty if local-only
float  pe_serial, pe_name_seat, pe_ctx_bytes, pe_send_bytes;
float  pe_capture_t, pe_poll_t, pe_polling;
// P2455: the capture is checked and chunked a few lines a frame (PE_PackLines); both transports send those chunks.
var float pe_file = -1;
float  pe_file_native, pe_file_size, pe_file_used, pe_lines, pe_rows, pe_declared, pe_found_peak;
string pe_cur;                  // the chunk being filled, zoned
float  pe_cur_used;             // its bytes
float  pe_ack_stale, pe_coalesced;
float  pe_ring_t;               // when the context was chunked: the ring has 2 s from then
// P2462: this map's report pipeline (the VM restarts per map), written in each context's "counters" line.
float  pe_c_over, pe_c_taken, pe_c_mark, pe_c_dump, pe_c_local, pe_c_valid, pe_c_invalid, pe_c_stored, pe_c_failed;
float  pe_c_cancel, pe_c_session;   // session: random per map, so readers never merge two players on one lobby slot
float  pe_box_end;              // the side box is up until this
float  pe_box_err;
var float pe_send = -1;           // strbuf of chunks being sent; -1 = idle
float  pe_send_i, pe_send_n;    // next chunk, chunk count (chunk 0 is the begin line)
float  pe_send_wait, pe_send_t; // waiting for the ack of chunk pe_send_i - 1, sent at
float  pe_sent_ok;              // 1 stored, -1 failed, 0 neither
var float pe_points = -2;         // P1737: this account's report points (the lobby's prederr_points); -1 no account, -2 not told
float  pe_points_plus;          // ...and the last answer was a stored report's +1
float  pe_points_asked;         // the box asked the lobby once this map (CSEv_pe_pts)
float  pe_up_t0;                // P1552: cltime the upload's begin went
float  pe_http_req, pe_http_t;  // P1554: the client half's HTTP post (its uri id, when it went); 0 = none
void() PE_SendNext;
float  pe_tseq[TG_MAX];         // last seq a mirror trigger fired, for enter-only notes
float  pe_name_err, pe_name_seq; // the active job's peak
float  pe_http_serial;          // not reset with a job or map
float  pe_join_t;               // P1238: cltime of the last map start
float  pe_exp_t[PE_EXPECT], pe_exp_seq[PE_EXPECT];
float  pe_exp_hi[PE_EXPECT];     // P1899: 0, or the last command an exact span covers (from pe_exp_seq)
string pe_exp_reason[PE_EXPECT]; // literal reasons; no zoned strings owned here
float  pe_exp_n, pe_exp_next;    // P1321: bounded history, not just the newest pending reset
string pe_exp_why;              // the reason belonging to the matching request
float  pe_ms_mt;                // P1920: STAT_FS_MOVETYPE last frame

// P1403: one row per acknowledged snapshot, taken where prediction starts from it (the first command
// after the ack, before its move): when, which command it acknowledged, the newest sent, its state.
#define PE_AKS 512
float  pe_ak_rt[PE_AKS], pe_ak_t[PE_AKS], pe_ak_ack[PE_AKS], pe_ak_sent[PE_AKS], pe_ak_gp[PE_AKS];
vector pe_ak_org[PE_AKS], pe_ak_vel[PE_AKS];
float  pe_ak_n;
var float pe_ak_last = -1;
// P1405: the published name (*tn; P2299: STAT_FS_ROUTENAME where fs_routename is "1" or "2") per ack row, as a generation into the last 8 names (0 = never renamed),
// so a replay restores the name in effect where it starts (review 2: the header's is 1.5 s after the error).
float  pe_ak_gen[PE_AKS];
float  pe_nm_gen;
string pe_nm_cur;
string pe_nm_name[8];
float  pe_nm_g[8];

// P1404: a report's commands replayed on a rig (tools/prederr_replay.py writes the file); the lobby
// sets the recorded state before command pe_rp_s (pe_state, sv_cheats only), then each command
// carries its row's angles, moves and buttons.
#define PE_RPMAX 1024
float  pe_rp_n, pe_rp_s, pe_rp_on, pe_rp_auto;
float  pe_rp_btn[PE_RPMAX], pe_rp_imp[PE_RPMAX], pe_rp_ms[PE_RPMAX];
vector pe_rp_ang[PE_RPMAX], pe_rp_mv[PE_RPMAX];

void() PE_RegisterCvars =
{
	registercvar("cl_prederr_report", "32", CVAR_ARCHIVE);   // units; 0 = no reports
	registercvar("cl_prederr_ask", "1", CVAR_ARCHIVE);       // 0 = keep them locally, never send
	registercvar("cl_prederr_http", "1", 0);                 // P1554: 0 = the client half in chunks only
	registercommand("prederr_ack");
	registercommand("prederr_points");  // P1737: "<total> [1]" from the lobby; 1 = this report's point
	registercommand("prederr_send");
	registercommand("pe_replay");       // P1404
	registercvar("pe_replay_auto", "");  // P1404: a file to replay once in the map (tools/prederr_replay.py)
	pe_ok = checkcommand("prederr_dump") == 1;
	pe_count = cvar("cl_prederror_count");
};

// P2455: a context line must fit one upload chunk (PE_LineFits): one line, at most 240 characters
// (3 bytes each in UTF-8). Lobby prints reach PE_Note whole, up to 8 KB.
string(string s, float n) PE_Txt =
{
	return substring(strreplace("\r", " ", strreplace("\n", " | ", s)), 0, n);
};

void(string s) PE_Note =
{
	if (pe_ring < 0)
		pe_ring = buf_create();
	bufstr_set(pe_ring, pe_ring_n - floor(pe_ring_n / PE_RING) * PE_RING,
	           sprintf("%.3f %.0f %s", time, clientcommandframe, PE_Txt(s, 240)));
	pe_ring_n = pe_ring_n + 1;
	if (pe_rp_on)                       // P1404: the replay driver grades the report decision too
		print(sprintf("pe note %.0f: %s\n", clientcommandframe, s));
};

// P1403: CSQC_PredictPlayerPreMove on the chain's first command; predinput_* is the acknowledged state.
void(float ack) PE_AckSnap =
{
	local float k, g;
	local string nm;
	if (ack == pe_ak_last)
		return;
	if (pe_ak_last < 0)
		pe_join_t = cltime;             // the first moments run from the first snapshot (surf_4am: 20 s load)
	pe_ak_last = ack;
	k = pe_ak_n - floor(pe_ak_n / PE_AKS) * PE_AKS;
	pe_ak_rt[k]   = gettime(0);
	pe_ak_t[k]    = time;
	pe_ak_ack[k]  = ack;
	pe_ak_sent[k] = clientcommandframe;
	pe_ak_org[k]  = predinput_origin;
	pe_ak_vel[k]  = predinput_velocity;
	pe_ak_gp[k]   = predinput_onground + 2 * predinput_pmtype;
	if (serverkey("fs_routename") == "1" || serverkey("fs_routename") == "2")
		nm = TG_RouteStatName(getstats(STAT_FS_ROUTENAME));  // P2299: the name the mirror judges on, as of this ack
	else
		nm = getplayerkeyvalue(player_localnum, "*tn");
	if (nm != pe_nm_cur)
	{
		pe_nm_gen = pe_nm_gen + 1;
		g = pe_nm_gen - floor(pe_nm_gen / 8) * 8;
		if (pe_nm_name[g] != "")
			strunzone(pe_nm_name[g]);
		pe_nm_name[g] = strzone(nm);
		pe_nm_g[g] = pe_nm_gen;
		pe_nm_cur = pe_nm_name[g];
	}
	pe_ak_gen[k]  = pe_nm_gen;
	pe_ak_n = pe_ak_n + 1;
};

// Enter-only: a continuous push fires every command, and a replay repeats old seqs.
void(float i, float seq) PE_TrigFired =
{
	if (i < 0 || i >= TG_MAX)
		return;
	if (seq <= pe_tseq[i])
		return;
	if (seq > pe_tseq[i] + 1)
		PE_Note(sprintf("trig #%g %s kind %g fired at seq %.0f", i, tg_ent[i].model, tg_kind[i], seq));
	pe_tseq[i] = seq;
};

// P1321: a second request can precede the first request's delayed correction.
void(float when, float seq, string why) PE_ExpectAt =
{
	pe_exp_t[pe_exp_next] = when;
	pe_exp_seq[pe_exp_next] = seq;
	pe_exp_hi[pe_exp_next] = 0;
	pe_exp_reason[pe_exp_next] = why;
	pe_exp_next = pe_exp_next + 1;
	if (pe_exp_next >= PE_EXPECT)
		pe_exp_next = 0;
	pe_exp_n = min(pe_exp_n + 1, PE_EXPECT);
};

// P1899: an expectation for exactly commands seq..hi (no round-trip slack either side).
void(float when, float seq, float hi, string why) PE_ExpectSpan =
{
	PE_ExpectAt(when, seq, why);
	pe_exp_hi[pe_exp_next ? pe_exp_next - 1 : PE_EXPECT - 1] = hi;
	PE_Note(sprintf("expect commands %g-%g: %s", seq, hi, why));
};

void() PE_ResetExpected =
{
	pe_exp_n = 0;
	pe_exp_next = 0;
};

// P1238: the client asked the server for a move it does not predict (goto_spawn, a reset sent as a
// plain command); the snap that answers it is that move, not a misprediction.
void(string why) PE_Expect =
{
	PE_ExpectAt(cltime, clientcommandframe, why);
	PE_Note(sprintf("expect at cltime %.3f: %s", cltime, why));
};

// P1397: the lobby's own "noclip ON/OFF" (sv_player.qc) comes with the movement mode it just switched,
// which this client learns only from the server; the snap a command either side of it is that switch.
void(string msg) PE_ServerPrint =
{
	if (msg == "noclip ON\n" || msg == "noclip OFF\n")
	if (cltime - wop_ncat > 2 || cltime < wop_ncat)    // P1706: a noclip op's switch was predicted
	{
		PE_ExpectAt(cltime, servercommandframe - 2, "noclip turned on or off");
		PE_Note(sprintf("expect at cltime %.3f: noclip turned on or off", cltime));
	}
	// P2708: the menu's trick select. Its HUD record says so too (TrickUI_HudRecord), after the snap is judged.
	// A player's name is shorter than this, and a rename notice (two names) is ruled out by its own words.
	if (strlen(serverkey("fs_tricks")) && !strncmp(msg, "Trick Surf: ", 12))
	if (strstrofs(msg, " changed their name to ") < 0)
	if (strstrofs(msg, " practice: start 0 on ", 12) > 12)
	{
		PE_ExpectAt(cltime, servercommandframe - 2, "the server placed the player at a trick start");
		PE_Note(sprintf("expect at cltime %.3f: a trick start", cltime));
	}
};

// P1920: the accept parks the body at the pause (SV_MsAccept, MOVETYPE_NONE) when the server decides: seconds
// after the Yes if it waited on the account check (W). The stat rides the snapshot that moves the body;
// *resume is reliable and can trail it, so W counts with the phases after it.
void() PE_ResumeFrame =
{
	local float mt;
	mt = getstatf(STAT_FS_MOVETYPE);
	if (mt == MOVETYPE_NONE && pe_ms_mt != MOVETYPE_NONE)
	{
		if (Timer_ResumeBusy())
		{
			PE_ExpectAt(cltime, servercommandframe - 2, "a Multi-Session resume parked the body at its pause");
			PE_Note(sprintf("expect at cltime %.3f: a Multi-Session resume parked the body", cltime));
		}
	}
	pe_ms_mt = mt;
};

void() PE_Revoke;
void() PE_MapReset =
{
	local float i;
	PE_Revoke();
	pe_due = 0;
	pe_count = cvar("cl_prederror_count");
	pe_ring_n = pe_ak_n = pe_nm_gen = pe_coalesced = 0;
	pe_points_asked = pe_ack_stale = 0;
	pe_nm_cur = "";
	for (i = 0; i < 8; i += 1)
	{
		if (pe_nm_name[i] != "") strunzone(pe_nm_name[i]);
		pe_nm_name[i] = "";
		pe_nm_g[i] = 0;
	}
	pe_join_t = cltime;
	pe_hold_t = pe_placed_t = pe_dz = pe_dz_t = 0;
	pe_rp_on = FALSE;                   // P1404
	pe_ak_last = -1;                    // P1403
	PE_ResetExpected();
	for (i = 0; i < TG_MAX; i = i + 1)
		pe_tseq[i] = 0;
	PE_Note(sprintf("map %s", mapname));
};

// The engine takes [A-Za-z0-9_.-] only; a map name may hold anything else.
string(string s) PE_Safe =
{
	local float i, c;
	local string o;
	o = "";
	for (i = 0; i < strlen(s) && i < 24; i = i + 1)
	{
		c = str2chr(s, i);
		if ((c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95)
			o = strcat(o, chr2str(c));
		else
			o = strcat(o, "_");
	}
	return o;
};

// Patch 1207: CSQC_PredictPlayerPreMove runs on every replayed command.  The engine skipped it while
// this process hosts a server until P1588 (cl_predict_listen and cl_predict_listenops, both default 1).
float() PE_Predicting =
{
	return WarpOp_HookAlive();      // P1238: the gate the ops use
};

// This PC hosts the game: no report is sent to itself.  (P1195 read cvar("sv_running"), which the
// engine does not have: always 0.)
float() PE_Local =
{
	return !strncmp(serverkey("ip"), "QLoopBack", 9);
};

// PE_AckSnap and the mirror history belong to seat zero; never bind them to another seat.
float() PE_Allowed =
{
	local float seat;
	seat = getproperty(VF_ACTIVESEAT);
	return cvar("cl_prederr_report") > 0 && cvar("cl_prederr_ask") > 0 && RampWear_Allowed()
	    && serverkey("ip") != "" && !PE_Local() && numclientseats == 1 && seat == 0;
};

float(string stem, string identity) PE_WriteContext =
{
	local float f, i, i0, k;
	local vector o, v;
	f = fopen(strcat("data/prederr/", stem, "_ctx.txt"), FILE_WRITE);
	if (f < 0)
		return 0;
	fputs(f, "FTESURF-PREDCTX 1\n");
	fputs(f, strcat(identity, "\n"));
	fputs(f, sprintf("reporter P2462 fs_wop \"%s\" expected %g of %g\n", PE_Txt(serverkey("fs_wop"), 16), pe_exp_n, PE_EXPECT));
	fputs(f, sprintf("map %s\nworst %.2f at seq %.0f\n", PE_Txt(serverkey("map"), 64), pe_err, pe_errseq));
	fputs(f, sprintf("filters stored %g excess %g cap %g coalesced %.0f\n", tf_n, tf_over, TF_MAX, pe_coalesced));
	if (!pe_c_session) pe_c_session = 1 + floor(random() * 999999);
	fputs(f, sprintf("counters session %.0f over %.0f skipped %.0f marks %.0f dumps %.0f local %.0f", pe_c_session,
	                 pe_c_over, pe_c_over - pe_c_taken, pe_c_mark, pe_c_dump, pe_c_local));
	fputs(f, sprintf(" valid %.0f invalid %.0f stored %.0f failed %.0f cancelled %.0f\n", pe_c_valid, pe_c_invalid,
	                 pe_c_stored, pe_c_failed, pe_c_cancel));
	fputs(f, sprintf("cvars cl_netfps %s rate %s cl_maxfps %s cl_prederror %s cl_triggers %s cl_warpop %s\n",
	                 cvar_string("cl_netfps"), cvar_string("rate"), cvar_string("cl_maxfps"),
	                 cvar_string("cl_prederror"), cvar_string("cl_triggers"), cvar_string("cl_warpop")));
	fputs(f, sprintf("ping %s pl %s\n", getplayerkeyvalue(player_localnum, "ping"),
	                 getplayerkeyvalue(player_localnum, "pl")));   // P1238: packet loss %
	fputs(f, sprintf("activator name \"%s\" fs_tn \"%s\"\n", PE_Txt(getplayerkeyvalue(player_localnum, "*tn"), 64),
	                 PE_Txt(serverkey("fs_tn"), 8)));   // P1405; fs_tn "" = a lobby that does not publish names
	fputs(f, sprintf("route name \"%s\" fs_routename \"%s\"\n", PE_Txt(getstats(STAT_FS_ROUTENAME), 64),
	                 PE_Txt(serverkey("fs_routename"), 8)));   // P2299: the names column reads this when it is "1" or "2"
	fputs(f, "names 0 \"\"");                // the ack rows' last column: generation -> name
	for (i = 0; i < 8; i = i + 1)
		if (pe_nm_g[i] > 0)
			fputs(f, sprintf(" %g \"%s\"", pe_nm_g[i], PE_Txt(pe_nm_name[i], 48)));
	fputs(f, "\n");
	fputs(f, sprintf("csprogs crc %s size %s local %g qchook %s\n", serverkey("*csprogs"),
	                 serverkey("*csprogssize"), PE_Local(), cvar_string("cl_predict_qchook")));   // P1207
	fputs(f, "# context: time seq what (server prints, mirror triggers, gates, warp ops, prederr lines)\n");
	i0 = max(0, pe_ring_n - PE_RING);
	for (i = i0; i < pe_ring_n; i = i + 1)
		fputs(f, strcat(bufstr_get(pe_ring, i - floor(i / PE_RING) * PE_RING), "\n"));
	// P1403. rt: gettime(0) of the frame that first predicted from it; t: CSQC time then.
	fputs(f, "# acks: rt t ack sent org(3) vel(3) ground+2*pmtype namegen\n");
	i0 = max(0, pe_ak_n - PE_AKS);
	for (i = i0; i < pe_ak_n; i = i + 1)
	{
		k = i - floor(i / PE_AKS) * PE_AKS;
		o = pe_ak_org[k];
		v = pe_ak_vel[k];
		fputs(f, strcat(sprintf("%.4f %.3f %.0f %.0f ", pe_ak_rt[k], pe_ak_t[k], pe_ak_ack[k], pe_ak_sent[k]),
		                sprintf("%.3f %.3f %.3f ", o_x, o_y, o_z),          // a replay's start state
		                sprintf("%.3f %.3f %.3f %g %g\n", v_x, v_y, v_z, pe_ak_gp[k], pe_ak_gen[k])));
	}
	i = (float)fseek(f);
	fclose(f);
	return i;
};

void() PE_SendStop =
{
	if (pe_file >= 0) fclose(pe_file);
	pe_file = -1;
	if (pe_cur != "") strunzone(pe_cur);
	pe_cur = "";
	// The lobby's acks name only the chunk: after a cancel with one outstanding, no new
	// upload until the next map (PE_MapReset), so a late ack cannot drive another report.
	if (pe_send_wait) pe_ack_stale = TRUE;
	if (pe_send >= 0) buf_del(pe_send);
	pe_send = -1;
	pe_http_req = pe_send_wait = pe_polling = 0;
	if (pe_name != "")
		strunzone(pe_name);
	pe_name = "";
	if (pe_identity != "") strunzone(pe_identity);
	pe_identity = "";
	if (pe_sent_ok)
		pe_box_end = min(pe_box_end, cltime + 4);
};

void() PE_Revoke =
{
	if (pe_name != "") pe_c_cancel += 1;   // a capture or upload under way
	pe_share = FALSE;
	pe_box_end = pe_sent_ok = pe_points_plus = 0;
	PE_SendStop();
};

float() PE_JobAllowed =
{
	if (pe_name_seat == 0 && PE_Allowed()) return (pe_name != "");
	PE_Revoke();
	return FALSE;
};

float(string path) PE_Exists =
{
	local float f;
	f = fopen(path, FILE_READ);
	if (f < 0) return FALSE;
	fclose(f);
	return TRUE;
};

void() PE_Write =
{
	local string stem, path, identity;
	local float bytes;
	pe_serial += 1;
	stem = sprintf("%s_%s_%.0f_%.0f", strftime(TRUE, "%Y%m%d_%H%M%S"), PE_Safe(serverkey("map")),
	               pe_serial, floor(random() * 1000000));
	path = strcat("data/prederr/", stem);
	if (strlen(stem) > 56 || PE_Exists(strcat(path, ".txt")) || PE_Exists(strcat(path, "_ctx.txt")))
	{
		print("prederr: cannot reserve a fresh capture name\n");
		return;
	}
	identity = sprintf("capture %s seat %.0f mark %.0f error %.2f peak %.0f error %.2f",
	                   stem, pe_seat, pe_mark, pe_firsterr, pe_errseq, pe_err);
	pe_c_dump += 1;
	bytes = PE_WriteContext(stem, identity);
	localcmd(sprintf("prederr_dump %s.txt %.0f\n", stem, pe_seat));
	print(sprintf("prederr: dump requested in %s.txt (worst %.0f units)\n", path, pe_err));
	if (bytes <= 0 || !pe_share || pe_seat != 0 || !PE_Allowed() || pe_name != "")
	{
		pe_c_local += 1;               // counted from the next context on
		print("prederr: local only (context unavailable, sharing off, unsupported seat or upload busy)\n");
		return;
	}
	pe_name = strzone(stem);
	pe_identity = strzone(identity);
	pe_name_err = pe_box_err = pe_err;
	pe_name_seq = pe_errseq;
	pe_name_seat = pe_seat;
	pe_ctx_bytes = bytes;
	// Start on the context. PE_Poll checks the ring deadline BEFORE it opens
	// a file, so a previous job's ring phase would reject every later job.
	pe_file_native = FALSE;
	pe_polling = TRUE;
	pe_capture_t = pe_poll_t = gettime(0);
	pe_box_end = cltime + 6;
	pe_sent_ok = pe_points_plus = 0;
};

// P1396: the predicted body is at that trigger, as the server's was when it touched (the move's end).
float(vector p, vector b0, vector b1) PE_AtTrigger =
{
	local vector mn, mx;
	mn = tg_pmins;
	mx = tg_pmaxs;
	if (mn == '0 0 0' && mx == '0 0 0')
	{
		mn = '-16 -16 0';
		mx = '16 16 62';
	}
	mn = p + mn - '32 32 32';
	mx = p + mx + '32 32 32';
	return !(mn_x > b1_x || mn_y > b1_y || mn_z > b1_z || mx_x < b0_x || mx_y < b0_y || mx_z < b0_z);
};

// P1238: the server put the body on the destination of a teleport the mirror left to it, and no
// teleport the mirror still predicts lands there (one it missed would land there too). P1396: a
// landmark teleport's landing is measured from the predicted body, which is where the server's was,
// and only at its own trigger: the offset alone matches a predicted teleport fired early (review).
float(vector srv, vector pred) PE_ServerTele =
{
	local float i, j, d, m;
	local vector at, p;
	for (i = 0; i < tg_sod_n; i = i + 1)
	{
		at = tg_sod[i];
		if (tg_sodl[i])
		{
			if (!PE_AtTrigger(pred, tg_sodmin[i], tg_sodmax[i]))
				continue;
			at = at + (pred - tg_sodlm[i]);
		}
		// P1596: a plain teleport lands a GoldSrc body -mins_z above its point; a landmark one keeps its offset.
		if (vlen(srv - (tg_sodl[i] ? '0 0 0' : [0, 0, -tg_pmins_z]) - at) >= 2)
			continue;
		for (j = 0; j < tg_n; j = j + 1)
			if (tg_kind[j] == TG_TELE)
			{
				if (tg_ent[j].tg_fname)
					continue;           // P1405: fires only on the published name; a stale one is the server's
				d = TT_Find(tg_target[j]);
				if (d < 0)
					continue;
				p = tt_org[d];
				m = (tg_landmark[j] != "") ? TT_Find(tg_landmark[j]) : -1;
				if (m >= 0)
					p = p + (pred - tt_org[m]);
				if (vlen(p - at) < 2)
					return FALSE;
			}
			else if (tg_kind[j] == TG_RELTELE)
			{
				if (tg_ent[j].tg_fname)
					continue;
				if (vlen(TG_RelTelePoint(j) - at) < 2)
					return FALSE;
			}
		return TRUE;
	}
	return FALSE;
};

// P1321: keep P1238's bounds for EACH request; a newer request must not overwrite an older one.
float(float seq, float now, float ping, float netfps) PE_ExpectedAt =
{
	local float i, slot;
	for (i = 1; i <= pe_exp_n; i = i + 1)
	{
		slot = pe_exp_next - i;
		if (slot < 0)
			slot = slot + PE_EXPECT;
		if (pe_exp_hi[slot])
		{
			if (now >= pe_exp_t[slot] && now - pe_exp_t[slot] < 1 + 2 * ping
			    && seq >= pe_exp_seq[slot] && seq <= pe_exp_hi[slot])
			{
				pe_exp_why = pe_exp_reason[slot];
				return TRUE;
			}
		}
		else if (now >= pe_exp_t[slot] && now - pe_exp_t[slot] < 1 + 2 * ping
		    && seq >= pe_exp_seq[slot] - 2 && seq <= pe_exp_seq[slot] + ceil(ping * netfps) + 8)
		{
			pe_exp_why = pe_exp_reason[slot];
			return TRUE;
		}
	}
	return FALSE;
};

float(float seq) PE_Expected =
{
	local float ping;
	ping = min(stof(getplayerkeyvalue(player_localnum, "ping")) / 1000, 1);
	return PE_ExpectedAt(seq, cltime, ping, cvar("cl_netfps"));
};

void(string fn) PE_ReplayStart;

// P2974: command seq is the one the server had run when it last put the player somewhere, or one in flight then.
float(float seq, float rtt) PE_PlacedAt =
{
	return pe_placed && seq >= pe_placed - 1 && seq <= pe_placed - 1 + ceil(rtt * cvar("cl_netfps")) + 8;
};

// P2974: the reasons that can come a packet or more after the line they explain, asked again before the report is
// written. A round's start (8 of 32 reports, 25-28 Dec) moved the body before its phase line arrived.
string() PE_LateWhy =
{
	local float rtt;
	rtt = min(stof(getplayerkeyvalue(player_localnum, "ping")) / 1000, 1);
	// every line since the mark must be explained, not only the first and the worst (review)
	if (pe_placed_t >= pe_mark_t - rtt - 0.5 && PE_PlacedAt(pe_seqlo, rtt) && PE_PlacedAt(pe_seqhi, rtt))
		return "the lobby placed the player (a respawn, a round's start, a command this client did not predict)";
	if (pe_dz_t && pe_dz_t >= pe_mark_t && pe_dz_t - pe_mark_t < rtt + 0.5 && pe_seqlo > pe_dz_seq - ceil(rtt * cvar("cl_netfps")) - 8)
	if (pe_seqhi - pe_seqlo <= ceil(rtt * cvar("cl_netfps")) + 8)
		return "another player's hit in Battle Surf";
	if (pe_tour_t && pe_tour_t >= pe_mark_t && pe_tour_t - pe_mark_t < rtt + 1)
	if (pe_seqhi - pe_seqlo <= ceil(rtt * cvar("cl_netfps")) + 8)
		return "a tournament round's start (the lobby resets competitors)";
	return "";
};

// P2311: why the latest line is a move this client never predicted, "" if it is a misprediction. A round trip (plus
// 0.5 s, 1 s for a tournament's phase line, which rides the reliable channel) bounds each.
string(float seq) PE_Unpredicted =
{
	local float rtt;
	rtt = min(stof(getplayerkeyvalue(player_localnum, "ping")) / 1000, 1);
	if (pe_stall_t && cltime - pe_stall_t < rtt + 0.5)
		return "this client stalled (no frames for a while)";
	if (pe_mode_t && cltime - pe_mode_t < rtt + 0.5)
		return "just left ghost, spectating, watching, rewinding or TAS (the lobby restores the body)";
	if (pe_tphase == "countdown" || (pe_tour_t && cltime - pe_tour_t < rtt + 1))
		return "a tournament round's start (the lobby resets competitors)";
	if (pe_placed_t && cltime - pe_placed_t < rtt + 0.5 && PE_PlacedAt(seq, rtt))
		return "the lobby placed the player (a respawn, a round's start, a command this client did not predict)";
	if (pe_hold_t && cltime - pe_hold_t < rtt + 0.5)
		return "Battle or Bomb Surf held or placed the player";
	return "";
};

void() PE_Poll;
void() PE_Frame =
{
	local float c, n, e, s, seat;
	local vector srv, pred;
	local string rp;
	if (pe_ak_last >= 0 && cltime > pe_join_t + 4 && !pe_rp_on)   // past "the first moments" (3 s)
	{
		rp = cvar_string("pe_replay_auto");
		if (rp != "")
		{
			PE_ReplayStart(rp);
			pe_rp_auto = pe_rp_on;
			cvar_set("pe_replay_auto", "");
		}
	}
	if (!pe_ok)
		return;
	if (pe_share || pe_name != "" || pe_box_end > cltime)
	if (!PE_Allowed()) PE_Revoke();
	if (cvar("cl_prederr_report") <= 0) pe_due = 0;
	if (pe_polling) PE_Poll();          // before PE_Write: localcmd has not run on that frame
	PE_ResumeFrame();                   // P1920: before this frame's lines are judged
	// P2311: citypop's 46 s in spectate then the lobby's respawn (19652 u), its tournament reset (24150 u), mesa's and
	// tensor2's 0.9-2.2 s without frames (48-535 u) were reported as mispredictions.
	if (pe_lastrt > 0 && gettime(0) - pe_lastrt > 0.25)
		pe_stall_t = cltime;
	pe_lastrt = gettime(0);
	if (rec_gh_on || Spec_Active() || rec_wt_open || rw_on || taso_state == 1 || getstatf(STAT_FS_TASPAUSE) == 1)
		pe_mode_t = cltime;
	// P2708: a round's spawn, death and freeze are the lobby's (MOVETYPE_NONE there, on the stat with the snapshot
	// that moves the body): 184 of 190 reports from those lobbies were this.
	if (btl_on)
	if (getstatf(STAT_FS_MOVETYPE) == MOVETYPE_NONE)
		pe_hold_t = cltime;
	if ((btl_on && Battle_NoCtl(player_localnum)) != pe_dz)
	{
		pe_dz = !pe_dz;
		if (pe_dz)      // P2979: another player's hit: the knock is news here
		{
			pe_dz_t = pe_hold_t = cltime;
			pe_dz_seq = servercommandframe;
		}
	}
	if (Tour_PlayPhase() != pe_tphase)
	{
		if (pe_tphase != "")
			strunzone(pe_tphase);
		pe_tphase = (Tour_PlayPhase() == "") ? "" : strzone(Tour_PlayPhase());
		pe_tour_t = cltime;
	}
	// P2981: the lobby opens a portal after it ran command N, and N's own result is worked out here once its update is
	// in, the portal included: standing on it, N crosses here and N+1 there. Nothing moves twice: N+1 crosses in both.
	if (pg_gatenew)
	{
		pg_gatenew = FALSE;
		PE_ExpectSpan(cltime, servercommandframe - 1, servercommandframe, "a gun portal opened right after this command");
	}
	if (getstatf(STAT_FS_PLACED) != pe_placed)
	{
		pe_placed = getstatf(STAT_FS_PLACED);
		pe_placed_t = cltime;
	}
	c = cvar("cl_prederror_count");
	if (c != pe_count)
	{
		if (c > pe_count + 1) pe_coalesced += c - pe_count - 1; // only the last line is exposed
		pe_count = c;
		n = tokenize(cvar_string("cl_prederror_last"));
		e = (n >= 9) ? stof(argv(2)) : 0;
		seat = stof(argv(0));
		if (strcmp(argv(0), ftos(seat))) e = 0;
		s = stof(argv(1));             // P1238: kept, the calls below may tokenize
		srv = (n >= 9) ? stov(sprintf("%s %s %s", argv(6), argv(7), argv(8))) : '0 0 0';
		pred = (n >= 9) ? stov(sprintf("%s %s %s", argv(3), argv(4), argv(5))) : '0 0 0';
		PE_Note(strcat("prederr ", cvar_string("cl_prederror_last")));
		if (cvar("cl_prederr_report") > 0 && e >= cvar("cl_prederr_report")) pe_c_over += 1;
		if (cvar("cl_prederr_report") > 0 && e >= cvar("cl_prederr_report") && PE_Local())
			PE_Note("not reported: this PC hosts the game");
		else if (cvar("cl_prederr_report") > 0 && e >= cvar("cl_prederr_report") && cltime - pe_join_t < 3)
			PE_Note("not reported: the first moments on the map");     // P1238: the spawn's first comparison
		else if (cvar("cl_prederr_report") > 0 && e >= cvar("cl_prederr_report") && n >= 9 && PE_Expected(s))
			PE_Note(sprintf("not reported: %s, which is not predicted", pe_exp_why));
		else if (cvar("cl_prederr_report") > 0 && e >= cvar("cl_prederr_report")
		         && (rec_gh_on || Spec_Active() || rec_wt_open || rw_on || taso_state == 1 || getstatf(STAT_FS_TASPAUSE) == 1))
			PE_Note("not reported: ghost, spectating, watching, rewinding, TAS or Jargon (nothing is predicted)");     // P1483: a takeover's pause, on stream
		else if (cvar("cl_prederr_report") > 0 && e >= cvar("cl_prederr_report") && n >= 9
		         && PE_ServerTele(srv, pred))
			PE_Note("not reported: a teleport only the server runs (its trigger is filtered or gated)");
		else if (cvar("cl_prederr_report") > 0 && e >= cvar("cl_prederr_report") && cvar("cl_predict_qchook")
		         && !PE_Predicting())
			PE_Note(sprintf("not reported: no prediction hook for %.1f s", cltime - wop_premove_t));
		else if (cvar("cl_prederr_report") > 0 && e >= cvar("cl_prederr_report") && PE_Unpredicted(s) != "")
			PE_Note(strcat("not reported: ", PE_Unpredicted(s)));     // P2311
		else if (cvar("cl_prederr_report") > 0 && e >= cvar("cl_prederr_report"))
		{
			pe_c_taken += 1;
			if (!pe_due && cltime >= pe_cool)
			{
				pe_c_mark += 1;
				pe_due = cltime + 1.5;     // the commands after it go in the ring too
				pe_err = 0;
				pe_seat = seat;
				pe_mark = pe_seqlo = pe_seqhi = s;
				pe_mark_t = cltime;
				pe_firsterr = e;
				pe_share = (seat == 0 && pe_name == "" && !pe_ack_stale && s >= 0 && s < 16777216 && PE_Allowed());
				if (pe_share)
					sendevent("pe_mk", "f", s);   // P1238: the lobby freezes its rows of it
			}
			if (pe_due && seat == pe_seat)
			{
				pe_seqlo = min(pe_seqlo, s);
				pe_seqhi = max(pe_seqhi, s);
			}
			if (pe_due && seat == pe_seat && e > pe_err)
			{
				pe_err = e;
				pe_errseq = s;
				if (!(s >= 0 && s < 16777216)) pe_share = FALSE; // float32 would alias adjacent commands
			}
		}
	}
	if (pe_due && cltime >= pe_due)
	{
		pe_due = 0;
		rp = PE_LateWhy();
		if (rp != "")
		{
			PE_Note(strcat("not reported after all: ", rp));
			pe_cool = cltime + 10;      // the lobby takes no second mark for 10 s: a report before then would carry this one's rows
		}
		else
		{
			pe_cool = cltime + 60;
			PE_Write();
		}
		pe_share = FALSE;
	}
	if (pe_send >= 0 && pe_http_req && gettime(0) > pe_send_t + 30)
	{
		print("prederr: lobby upload window expired; not sending chunks\n");
		pe_sent_ok = -1;
		pe_c_failed += 1;
		PE_SendStop();
	}
	if (pe_send >= 0 && pe_http_req && gettime(0) > pe_http_t + 15)
	{	// P1554: no reply to the post; the lobby waits 30 s from the begin for chunks
		PE_Note("upload: no http answer in 15 s; sending it in-game");
		pe_http_req = 0;
		PE_SendNext();
	}
	if (pe_send >= 0 && pe_send_wait && gettime(0) > pe_send_t + 10)
	{
		print("prederr: the server stopped answering; report not sent\n");
		PE_Note(sprintf("upload: no answer to chunk %g of %g in 10 s (%.1f s in)", pe_send_i - 1, pe_send_n - 1,
		                cltime - pe_up_t0));
		pe_sent_ok = -1;
		pe_c_failed += 1;
		PE_SendStop();
	}
};

// Native v2 uses decimal integers, fixed decimals, and %g for seedcarry. stof alone
// accepts empty tokens, numeric prefixes, NaN and infinities.
float(string field, float col) PE_Number =
{
	local float i, c, digits, dot, exponent, fixed, n;
	n = strlen(field);
	digits = dot = exponent = 0;
	fixed = (col == 0 || (col >= 2 && col <= 13) || (col >= 17 && col <= 20) || col == 29);
	for (i = 0; i < n; i += 1)
	{
		c = str2chr(field, i);
		if (c >= 48 && c <= 57) digits += 1;
		else if (c == 45 && !i) continue;
		else if (c == 46 && fixed && digits && !dot && !exponent)
		{
			dot = TRUE;
			digits = 0;
		}
		else if (c == 101 && col == 29 && digits && !exponent)
		{
			exponent = TRUE;
			digits = 0;
			c = str2chr(field, i + 1);
			if (c == 43 || c == 45) i += 1;
		}
		else return FALSE;
	}
	return digits > 0 && fabs(stof(field)) < 1000000000000000000000000000000.0;
};

// strlen can count codepoints. Only take the slow path on a byte-count mismatch.
float(string ln, float bytes) PE_LineFits =
{
	local float i, n, c, extra;
	if (bytes < 2 || bytes > PE_CHUNK) return FALSE;
	n = strlen(ln);
	if (bytes == n + 1) return TRUE;
	if (!cvar("utf8_enable")) return FALSE;
	extra = 0;
	for (i = 0; i < n; i += 1)
	{
		c = str2chr(ln, i);
		extra += (c >= 128) + (c >= 2048) + (c >= 65536);
	}
	return bytes == n + extra + 1;
};

// P2455: one capture file at a time, PE_PACK_LINES lines a frame: checking a 512-row ring in one frame is a
// visible hitch. Both files are LF terminated; the counts are the bytes actually consumed.
#define PE_PACK_LINES 48
// 1 opened (or nothing left to open), 0 not written yet, -1 refused.
float() PE_PackOpen =
{
	local float f, size;
	f = fopen(strcat("data/prederr/", pe_name, pe_file_native ? ".txt" : "_ctx.txt"), FILE_READ);
	if (f < 0)
		return 0;
	size = (float)fsize(f);
	if (size <= 0 || size > (PE_MAXCHUNKS - 1) * PE_CHUNK || (!pe_file_native && size != pe_ctx_bytes))
	{
		fclose(f);
		return -1;
	}
	pe_file = f;
	pe_file_size = size;
	pe_file_used = pe_lines = pe_rows = pe_declared = pe_found_peak = 0;
	if (pe_cur != "") strunzone(pe_cur);
	pe_cur = strzone(pe_file_native ? "== ring\n" : "== context\n");
	pe_cur_used = strlen(pe_cur);
	pe_send_bytes += size + pe_cur_used;
	return 1;
};

// 1 this file is chunked, 0 more lines next frame, -1 refused.
float() PE_PackLines =
{
	local float col, seq, bytes, budget, native;
	local vector pred, srv;
	local string ln, cur;
	native = pe_file_native;
	cur = pe_cur;
	for (budget = PE_PACK_LINES; budget > 0 && pe_file_used < pe_file_size; budget -= 1)
	{
		ln = fgets(pe_file);
		bytes = (float)fseek(pe_file) - pe_file_used;
		if (!PE_LineFits(ln, bytes)) return -1;
		pe_file_used += bytes;
		pe_lines += 1;
		if (pe_lines == 1)
		{
			if (strcmp(ln, native ? "FTESURF-PREDRING 2" : "FTESURF-PREDCTX 1")) return -1;
		}
		else if (!native)
		{
			if (pe_lines == 2 && strcmp(ln, pe_identity)) return -1;
		}
		else if (str2chr(ln, 0) == 35)
		{
			if (!strncmp(ln, "# rows ", 7))
			{
				if (pe_declared || tokenizebyseparator(ln, " ") != 7) return -1;
				pe_declared = stof(argv(2));
				if (!(pe_declared >= 1 && pe_declared <= 512) || strcmp(argv(2), ftos(pe_declared))
				    || argv(3) != "seat" || strcmp(argv(4), ftos(pe_name_seat)) || argv(5) != "now"
				    || !PE_Number(argv(6), 0)) return -1;
			}
		}
		else
		{
			pe_rows += 1;
			if (pe_rows > pe_declared || tokenizebyseparator(ln, " ") != 33) return -1;
			for (col = 0; col < 33; col += 1)
				if (!PE_Number(argv(col), col)) return -1;
			seq = stof(argv(1));
			if (seq == pe_name_seq)
			{
				pred = [stof(argv(2)), stof(argv(3)), stof(argv(4))];
				srv = [stof(argv(5)), stof(argv(6)), stof(argv(7))];
				// The two origins and the meter are each printed to hundredths.
				if (pe_found_peak || !(fabs(vlen(pred - srv) - pe_name_err) <= 0.04)) return -1;
				pe_found_peak = TRUE;
			}
		}
		if (pe_cur_used + bytes > PE_CHUNK)
		{
			if (buf_getsize(pe_send) >= PE_MAXCHUNKS) return -1;
			bufstr_add(pe_send, cur, TRUE);
			cur = "";
			pe_cur_used = 0;
		}
		cur = strcat(cur, ln, "\n");
		pe_cur_used += bytes;
	}
	ln = strzone(cur);                  // the next frame continues it; tempstrings do not last
	strunzone(pe_cur);
	pe_cur = ln;
	if (pe_file_used < pe_file_size)
		return 0;
	if (native && (!pe_found_peak || pe_rows != pe_declared)) return -1;
	if (pe_lines < 2 || buf_getsize(pe_send) >= PE_MAXCHUNKS) return -1;
	bufstr_add(pe_send, pe_cur, TRUE);
	fclose(pe_file);
	pe_file = -1;
	return 1;
};

void() PE_SendNext =
{
	if (!PE_JobAllowed()) return;
	sendevent("pe", "fs", pe_send_i, bufstr_get(pe_send, pe_send_i));
	pe_send_i = pe_send_i + 1;
	pe_send_wait = TRUE;
	pe_send_t = gettime(0);
	pe_box_end = max(pe_box_end, cltime + 5);   // up for as long as it sends
};

/*
  P1554: THE CLIENT HALF IN ONE POST. Chunks ride the reliable channel one per round trip (157 took 55 s at
  350 ms, P1552); reportd's /api/report takes the whole half under the key the lobby's ack 0 carried, in about
  a second, and a map change does not stop it (the engine keeps the transfer; only the reply is lost). Plain
  text, not JSON: strreplace stops at 4096 bytes (P1391), so the body cannot be escaped here. Any failure
  falls back to the chunks, which the lobby still waits for (30 s from the begin, sv_prederr.qc).
*/
// The engine joins a strbuf's strings for the body (pr_bgcmd.c PF_uri_get), so no QC concatenation (review:
// a strcat loop over 400 chunks copied ~64 MB).
float(string uril, float id, string postmimetype, string postsep, float postbuf) PE_UriPostBuf = #513;

float(string token) PE_HttpPost =
{
	local string url;
	if (!cvar("cl_prederr_http") || strlen(token) != 32 || cvar_string("cl_report_url") == "")
		return FALSE;
	if (!PE_JobAllowed())
		return FALSE;
	url = strcat(cvar_string("cl_report_url"), "?prederr=", token);
	// Random VM base, distinct IDs even after a timeout or map reset in this VM.
	if (!pe_http_serial) pe_http_serial = 5600000 + floor(random() * 399000);
	pe_http_serial += 1;
	pe_http_req = pe_http_serial;
	bufstr_set(pe_send, 0, "");         // the begin line went already; the chunks resume at 1 if this fails
	if (!PE_UriPostBuf(url, pe_http_req, "text/plain", "", pe_send))
	{
		pe_http_req = 0;
		return FALSE;
	}
	pe_http_t = gettime(0);
	pe_send_wait = FALSE;               // the HTTP timeout is PE_Frame's, not the chunk ack's
	pe_box_end = max(pe_box_end, cltime + 20);
	PE_Note(sprintf("upload: posting %.0f bytes by http", pe_send_bytes));
	return TRUE;
};

// URI_Get_Callback (cl_online.qc). TRUE when the reply is the client half's post.
float(float reqid, float code, string body) PE_HttpReply =
{
	if (!pe_http_req || reqid != pe_http_req)
		return FALSE;
	if (!PE_JobAllowed() || pe_send < 0) return TRUE;
	if (gettime(0) > pe_http_t + 15) return TRUE; // PE_Frame owns timeout fallback
	pe_http_req = 0;
	if ((code == 0 || code == 200) && (strstrofs(body, "\"ok\":true") >= 0 || strstrofs(body, "\"ok\": true") >= 0))
	{
		sendevent("pe", "fs", -1, "");  // the lobby's file ends "== http"
		PE_Note(sprintf("upload: sent by http in %.1f s", cltime - pe_up_t0));
		pe_sent_ok = 1;
		pe_c_stored += 1;
		pe_box_end = cltime + 4;
		print("prederr: report sent, thank you\n");
		PE_SendStop();
		return TRUE;
	}
	PE_Note(sprintf("upload: http answered %g; sending it in-game", code));
	PE_SendNext();
	return TRUE;
};

// Only the frozen automatic job can be sent, including from a stuffed prederr_send. The ring is written by
// the console after the frame that asked (P2455: sending before that is why 74 uploads had no ring).
void() PE_Poll =
{
	local float now, r;
	if (!PE_JobAllowed() || !pe_polling) return;
	now = gettime(0);
	r = 1;
	if (now < pe_capture_t || now > pe_capture_t + 10 || (pe_file < 0 && pe_file_native && now > pe_ring_t + 2))
		r = -1;
	else if (pe_file < 0)
	{
		if (now <= pe_poll_t) return;
		pe_poll_t = now + 0.25;
		if (pe_send < 0)
		{
			pe_send = buf_create();
			if (pe_send >= 0) bufstr_add(pe_send, "begin", TRUE);
			pe_send_bytes = 0;
		}
		r = (pe_send < 0) ? -1 : PE_PackOpen();
	}
	if (r > 0)
		r = PE_PackLines();
	if (r < 0)
	{
		print("prederr: incomplete, mismatched or oversized capture; not sent\n");
		pe_sent_ok = -1;
		pe_c_invalid += 1;
		PE_SendStop();
		return;
	}
	if (!r)
		return;
	if (!pe_file_native)
	{
		pe_file_native = TRUE;          // the ring next frame
		pe_ring_t = now;
		pe_poll_t = 0;
		return;
	}
	pe_polling = FALSE;
	pe_c_valid += 1;
	pe_send_n = buf_getsize(pe_send);
	bufstr_set(pe_send, 0, sprintf("begin %s %.0f %.0f %.0f", pe_name, pe_send_n - 1, pe_name_err, pe_name_seq));
	pe_send_i = 0;
	pe_sent_ok = 0;
	pe_points_plus = FALSE;             // P1737 review 2: this report's +1 is the lobby's to say
	pe_box_end = max(pe_box_end, cltime + 20);
	pe_up_t0 = cltime;
	// P1552: each upload's course goes in the notes, so the NEXT report says how this one went (8 of the
	// 8-10 Nov uploads stopped after the begin and nothing anywhere said why).
	PE_Note(sprintf("upload %s: %g chunks, begin sent", pe_name, pe_send_n - 1));
	PE_SendNext();
};

// P1404: `pe_replay <file in data/prederr/>`. Line 1 "FTESURF-PEREPLAY 1", line 2 "start <report seq>
// <origin> <velocity>" (the server's state before the first row), then one row per command:
// "<report seq> <msec> <pitch> <yaw> <roll> <fwd> <side> <up> <buttons> <impulse>".
void(string fn) PE_ReplayStart =
{
	local float f, lead, n, hasnm;
	local string ln, nm;
	local vector o, v;
	if (serverkey("*cheats") != "ON")
	{
		print("pe_replay: only on a server with sv_cheats 1\n");
		return;
	}
	f = fopen(strcat("data/prederr/", fn), FILE_READ);
	if (f < 0)
	{
		print(sprintf("pe_replay: cannot open data/prederr/%s\n", fn));
		return;
	}
	ln = fgets(f);
	n = tokenize(fgets(f));
	if (ln != "FTESURF-PEREPLAY 1" || n < 8 || argv(0) != "start")
	{
		fclose(f);
		print("pe_replay: not a replay file\n");
		return;
	}
	o = [stof(argv(2)), stof(argv(3)), stof(argv(4))];
	v = [stof(argv(5)), stof(argv(6)), stof(argv(7))];
	nm = strzone((n >= 9) ? argv(8) : "");   // P1405: the activator name, if the report has one
	hasnm = (n >= 9);                         // "" included: a cleared name is restored too
	pe_rp_n = 0;
	for (ln = fgets(f); ln && pe_rp_n < PE_RPMAX; ln = fgets(f))
	{
		if (tokenize(ln) < 10)
			continue;
		pe_rp_ang[pe_rp_n] = [stof(argv(2)), stof(argv(3)), stof(argv(4))];
		pe_rp_mv[pe_rp_n]  = [stof(argv(5)), stof(argv(6)), stof(argv(7))];
		pe_rp_btn[pe_rp_n] = stof(argv(8));
		pe_rp_ms[pe_rp_n]  = stof(argv(1));
		pe_rp_imp[pe_rp_n] = stof(argv(9));
		pe_rp_n = pe_rp_n + 1;
	}
	fclose(f);
	if (!pe_rp_n)
	{
		strunzone(nm);
		print("pe_replay: no rows\n");
		return;
	}
	// the stringcmd reaches the lobby before that command, a reliable already in flight included
	lead = ceil((0.3 + 2 * stof(getplayerkeyvalue(player_localnum, "ping")) / 1000) * cvar("cl_netfps")) + 2;
	pe_rp_s = clientcommandframe + lead;
	pe_rp_on = TRUE;
	localcmd(strcat(sprintf("cmd pe_state %.0f %.3f %.3f %.3f %.3f %.3f %.3f", pe_rp_s, o_x, o_y, o_z, v_x, v_y, v_z),
	                hasnm ? sprintf(" \"%s\"\n", nm) : "\n"));
	print(sprintf("pe_replay: %g rows, state on command %.0f, name \"%s\"\n", pe_rp_n, pe_rp_s, nm));
	strunzone(nm);
};

// CSQC_Input_Frame, first: idle until the state lands, then the rows. Warp ops (201 up) are left out:
// the client predicts them from its own op state, which a raw impulse would not set.
float() PE_ReplayInputFrame =
{
	local float r;
	if (!pe_rp_on)
		return FALSE;
	if (serverkey("*cheats") != "ON")   // turned off mid-replay
	{
		pe_rp_on = FALSE;
		print("pe_replay: stopped, cheats are off\n");
		return FALSE;
	}
	r = clientcommandframe - pe_rp_s;
	input_movevalues = '0 0 0';
	input_buttons = 0;
	if (r >= pe_rp_n)
	{
		pe_rp_on = FALSE;
		print(sprintf("pe_replay: done at command %.0f\n", clientcommandframe));
		if (pe_rp_auto)                 // the driver's run: its ring, then out
			localcmd("waitms 1500\nprederr_dump replay_ring.txt\nwaitms 800\necho PEREPLAY END\nquit\n");
		return TRUE;
	}
	if (r < 0)
		return TRUE;
	input_angles     = pe_rp_ang[r];
	input_movevalues = pe_rp_mv[r];
	input_buttons    = pe_rp_btn[r];
	// the recorded duration: a rig frame hitch made 50 ms commands (cs_get_input_state reads it back once a
	// command; usercmd msec is a float here, a byte on the wire, and 15/1000*1000 comes back as 15.0)
	if (pe_rp_ms[r] > 0)
		input_timelength = pe_rp_ms[r] / 1000;
	if (pe_rp_imp[r] && pe_rp_imp[r] < WOP_SAVE)     // P1547: warp ops (saves included) are not replayed
		input_impulse = pe_rp_imp[r];
	return TRUE;
};

float(string cmd) PE_ConsoleCommand =
{
	tokenize(cmd);
	if (argv(0) == "pe_replay")
	{
		PE_ReplayStart(argv(1));
		return TRUE;
	}
	if (argv(0) == "prederr_send")
	{
		PE_Poll();
		return TRUE;
	}
	if (argv(0) == "prederr_points")
	{
		if (!PE_Allowed() || pe_box_end <= cltime) return TRUE;
		pe_points = stof(argv(1));
		pe_points_plus = (argv(2) == "1");
		if (pe_points_plus)
		{
			pe_box_end = max(pe_box_end, cltime + 4);
			print(sprintf("prederr: +1 report point -- you have %g\n", pe_points));
		}
		return TRUE;
	}
	if (argv(0) != "prederr_ack")
		return FALSE;
	if (!PE_JobAllowed() || pe_send < 0 || !pe_send_wait || pe_http_req || gettime(0) > pe_send_t + 10)
		return TRUE;
	if (argv(1) == "refused")
	{
		pe_send_wait = FALSE;
		print(sprintf("prederr: the lobby did not take the report (%s)\n", argv(2)));
		PE_Note(sprintf("upload: refused after chunk %g of %g", pe_send_i - 1, pe_send_n - 1));
		pe_sent_ok = -1;
		pe_c_failed += 1;
		PE_SendStop();
		return TRUE;
	}
	if (strcmp(argv(1), ftos(pe_send_i - 1))) return TRUE;
	pe_send_wait = FALSE;
	if (pe_send_i == 1)
	{
		PE_Note(sprintf("upload: first answer after %.2f s", cltime - pe_up_t0));
		if (PE_HttpPost(argv(2)))       // P1554: the lobby's key; an older lobby sends none
			return TRUE;
	}
	if (pe_send_i < pe_send_n)
	{
		PE_SendNext();
		return TRUE;
	}
	pe_sent_ok = 1;
	pe_c_stored += 1;
	pe_box_end = cltime + 4;
	print("prederr: report sent, thank you\n");
	PE_Note(sprintf("upload: sent, %g chunks in %.1f s", pe_send_n - 1, cltime - pe_up_t0));
	PE_SendStop();
	return TRUE;
};

float() PE_BoxUp =
{
	return pe_box_end > cltime && !rec_sb_open;
};

// P2295: one line under a header -- sending, sent (+1 point), or not sent. No key: it sends by itself.
void(vector scr) PE_Draw =
{
	local vector p;
	local float sc, w, h, hh, lsz, y;
	local string st;
	if (!PE_BoxUp())
		return;
	sc = ui_cv_scale;
	Font_Set(ui_font_ui);
	lsz = Font_Px(8 * sc);
	h = 14 * sc;
	hh = 15 * sc;                       // P1221: the digit menus' header band and rule (SaveLoc_Draw)
	w = 160 * sc;
	p = [scr_x - w - 8 * sc, scr_y * 0.42, 0];
	_sui_round_draw(p, [w, 3 * sc + hh + h + 3 * sc, 0], 5 * sc, SUI_THEME_PANEL, 0.90);
	y = p_y + 3 * sc;
	HUD_Text([p_x + 6 * sc, y + (hh - 2 * sc - lsz) * 0.5], "Prediction error report", lsz, SUI_THEME_TEXT, 1);
	HUD_TextR([p_x + w - 6 * sc, y + (hh - 2 * sc - lsz) * 0.5], sprintf("%.0fu", pe_box_err), lsz, SUI_THEME_DIM, 1);
	drawfill([p_x + 4 * sc, y + hh - 2 * sc, 0], [w - 8 * sc, 1, 0], SUI_THEME_EDGE_HI, 0.7, 0);
	y = y + hh;
	if (!pe_points_asked && PE_Allowed()) // P1737: the total, asked once a map
	{
		pe_points_asked = TRUE;
		sendevent("pe_pts", "");
	}
	if (pe_sent_ok == 1 && pe_points_plus)
		st = sprintf("Sent, thanks -- ^2+1 point^7 (%g)", pe_points);
	else if (pe_sent_ok == 1)
		st = "Sent, thanks";
	else if (pe_sent_ok == -1)
		st = "Not sent (see console)";
	else
		st = "Sending...";
	HUD_Text([p_x + 6 * sc, y + (h - lsz) * 0.5], st, lsz, (pe_sent_ok == -1) ? SUI_THEME_WARN : SUI_THEME_DIM, 1);
	Font_Reset();
};
