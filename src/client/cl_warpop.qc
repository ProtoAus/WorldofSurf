/*
  Patch 753: `!r`, `!m`, goto_start and the save-lock load key, predicted
  (goto_spawn was `!m` until Patch 845 made it the map's spawn; goto_start was `!r`
  until Patch 848 gave that to `reset`).

  Each op rides ONE outgoing usercmd's impulse (WOP_*); the server applies it at
  that command (SV_WarpOpCommand) and CSQC_PredictPlayerPreMove below applies the
  same body at the same command on every replay, so the body moves on the press
  and the server's snapshot agrees with it instead of correcting it.  The body
  comes from the server's own answers published beforehand: STAT_FS_WOPR/WOPM
  (P680's read-only reset destination) and the cursor save's STAT_FS_SLORG/SLANG/
  SLVEL.  A refused or stale op is corrected like any misprediction.

  Only when the server publishes `fs_wop` (it has P675's command context) and the
  engine is running the pre-move hook (P672, cl_predict_qchook); otherwise every
  caller sends the old command.  cl_warpop 0 turns it off.
*/
// P672's pre-move globals (engine pr_csqc.c CSQC_PredictPlayerPreMove).
float predinput_apply;
vector predinput_origin;
vector predinput_velocity;
float predinput_onground;
float predinput_pmtype;
float predinput_forceduck;
float predinput_held;           // Patch 754: the engine predicts through PM_NONE (this server's holds)
vector wop_ackorg;              // P1555: predinput_origin on a chain's first command, the acknowledged origin
float predinput_entgravity;     // P1211: preloaded with the server's gravity; WOP_GRAVITY sets this piece's
float predinput_version;        // P1211: 1211+ on an engine that takes WOP_GRAVITY (older ones reject the mask)
float predinput_carry;          // P2973: the unfinished tick this piece starts with, seconds; WOP_CARRY sets it
float predinput_noclipspeed;     // P2241: target speed of this smooth noclip command, 0 leaves it alone
#define WOP_BUTTON_NCSMOOTH 32  // native BUTTON_NOCLIP_SMOOTH (pmove.h)
float(float seq) Noclip_PredTarget;
void(float a) Noclip_AckCheck;          // P3085
float() Timer_ResumeBusy;               // cl_resume.qc
void(float seq, float offset) Battle_PreMove;      // cl_battle.qc
void(float seq) Battle_PostMove;

#define WOP_PM_NORMAL 0
#define WOP_PM_OLDSPEC 1                // P1706: engine PM_OLD_SPECTATOR (a server's noclip for old clients)
#define WOP_PM_SPECTATOR 2              // P1706: PM_SPECTATOR, what the server sends for MOVETYPE_NOCLIP
#define WOP_PM_NONE   5
#define WOP_BODY  1
#define WOP_MODE  2
#define WOP_DUCK  4
#define WOP_HOLD  8
#define WOP_CLEARCARRIER 16
#define WOP_GRAVITY 32                  // P1211: engine PMPI_GRAVITY
#define WOP_CARRY 64                    // P2973: engine PMPI_CARRY, predinput_version 2973+

#define WOP_RING 64                 // a slot is held 64 commands past its answer: room for a held key
float  *wop_seq;                // the command it rode; -1 queued; 0 free
// P2614: both prediction hooks used to scan 64 slots for every piece of
// every unacked command, even between saves. Index only carried commands;
// check the full sequence against the ring (slots can expire or be reused).
#define WOP_LOOKUP 128
float wop_lookup[WOP_LOOKUP], wop_latest;
float(float seq) WarpOp_Lookup =
{
	local float i;
	i = wop_lookup[seq & (WOP_LOOKUP - 1)];
	if (wop_seq[i] == seq) return i;
	// A later command could have overwritten this bucket. Preserve the
	// original search for unusually old replays and out-of-order input.
	if (seq + WOP_LOOKUP <= wop_latest)
		for (i = 0; i < WOP_RING; i = i + 1)
			if (wop_seq[i] == seq) return i;
	return -1;
};
float  *wop_op;
float  *wop_q;                  // queue order while queued
float  *wop_duck;
float  *wop_qt;                 // cltime it was queued, for WarpOp_Frame's expiry
vector *wop_org;
vector *wop_vel;
vector *wop_ang;                // pitch, yaw, 1 = turn the view
float  wop_qn;
float  wop_premove_t;           // cltime the engine last ran the pre-move hook
float  wop_inputt;              // cltime WarpOp_InputFrame last ran (not under cl_threadedphysics)
float  wop_heldmode;            // the mode a predicted load held from; its release returns to it
float  wop_loadseq;             // the last load's command, for the refusal check
float  wop_loadpred, wop_loadsteps; // P1384: it was predicted; a step was still unanswered before it
float  wop_loadackat;
vector wop_loadvel;
float  wop_relseq;              // the release's command (-1 queued) until the server lets go
float  wop_rellast, wop_loadlast;   // P1238: the last release and load commands sent (not cleared on an ack)
// P1238: STAT_FS_WOPCUR parsed (WarpOp_Cur); wop_c_ok 0 on a lobby without it (the separate stats then).
float  wop_c_ok, wop_c_ack, wop_c_idx, wop_c_cnt, wop_c_slack;
vector wop_c_org[5], wop_c_ang[5], wop_c_vel[5];   // cursor, next, prev, first, last
string wop_c_src;
float  wop_k_ok;                // P1754: STAT_FS_WOPCLK, bound to wop_c_src (WarpOp_Clk)
float  wop_k_clk[WOPCLK_ROWS];  // cursor, next, prev, first, last, +2, -2, +3, -3 (the grammar in sh_defs.qc)
string wop_k_src, wop_k_csrc;
float  wop_tgclk;               // P1754: WarpOp_RowAt's row: the running clock a load resumes, -1 none or unknown
float  wop_tgstore;             // ...and the clock it stores (the panel's run-at): 0 none, -1 unknown
float  wop_t_ok, wop_t_car[WOPCLK_ROWS + 1];     // P2973: STAT_FS_WOPCARRY, bound as wop_k_clk; the tenth: the held row
string wop_t_src, wop_t_csrc;
float  wop_tgcar;               // P2973: WarpOp_RowAt's row: the unfinished tick a load puts back, -1 none or unknown
float  wop_loadcar, wop_relcar; // ...the last load's, and WarpOp_RelVel's
float  *wop_car;                // ...and an op's own
float  *wop_clk;                // P1754: a predicted load/step's row clock (WarpOp_TimerPred)
float wop_x_ok, wop_x_held;
vector wop_x_holdvel;             // actual held row, which can differ from a refused load's cursor
string wop_x_src, wop_x_cur;
vector wop_x_org[4], wop_x_ang[4], wop_x_vel[4]; // +2,-2,+3,-3 from the same C snapshot
float  wop_relat;
float  wop_relcar_t;            // P3081: when a command carried it
// A reset cancels local camera ownership, not the obligation to free an old hold.
float  wop_resetq, wop_resetseq, wop_resetat, wop_resetheld;

// Patch 759: STAT_FS_WOPLEGS parsed -- stage N at N - 1, bonus N at WOP_STAGES + N - 1.
#define WOP_LEGS 46
vector *wop_legorg;
vector *wop_legang;             // pitch, yaw, WOPD_* (WOPD_NONE: no answer)
string wop_legsrc;              // the six strings they were parsed from
float  *wop_blind;              // Patch 759: WOPB_* -- sent unpredicted
float  *wop_cap;                // P1547: a WOP_SAVE's row has been taken at its command (WarpOp_Apply)
float  *wop_svhold;             // P3080: a WOP_SAVE pressed under a hold, and the held row's speed
vector *wop_svvel;
float  *wop_clean;              // P3084: a reset that restarts no stage: the lobby clears the map's name and contexts
float  wop_markseq, wop_markclear;      // P3084: the command a start mark was asked for on (0 none), and that it was `clear`
vector wop_markold, wop_markorg;        // the published reset then, and the body
float  *wop_try;                // P3081: how often this op was sent again (WarpOp_Lost)
float  *wop_ok;                 // ...it ran, or is not to be judged
float  *wop_gone;               // ...found lost, to be sent again
float  wop_lostwait;            // ...the cursor is awaited
float  wop_missseq;             // ...an op whose replay the snapshot did not bear out
float  wop_aloneseq;            // ...an op judged not run by the replay that had it
float  *wop_idx;                // ...the save list's cursor after it, -1 unknown
float  wop_tgidx;               // ...WarpOp_Row's
float  wop_lost;                // ...the replay starts from the ops up to its snapshot that are not wop_ok
float  wop_svheld;              // ...of the press WarpOp_SaveReady just passed
float  wop_pmduck;              // P1547: the last predicted move's hull: 1 ducked, 0 standing, -1 neither
float  wop_saveseq, wop_saveat; // P1547: the carried WOP_SAVE's command, and since when it is acked unanswered
float  wop_savelag;             // P1547: the round trip when a command carried it (commands in flight)
float  wop_hst, wop_hs, wop_hd; // P1547: pm_standheight/pm_duckheight, read once a frame
float  wop_slot;                // the slot WarpOp_Queue just filled
vector wop_tgorg, wop_tgang, wop_tgvel;   // WarpOp_Row's answer: origin, pitch/yaw/duck, speed
float  wop_tok, wop_tokt;       // SV_SaveLocRate's bucket, mirrored
string wop_why;                 // Patch 1207: why the last WarpOp_Able/Reset said no (a constant)
float  wop_pmt, wop_pmt_seq, wop_pmt_t; // P1706: the newest replayed command's movetype after its ops
float  wop_ncat;                // P1706: cltime a noclip op was last carried (PE_ServerPrint)
float  wop_ncon_seq;             // P2241: bridge input sampling until the server acks noclip-on
float  wop_holdnc;              // P1706: the mode a noclip op under a hold asked its release for; -1 none
vector wop_predload_org;        // P1706: where that predicted load lands (WarpOp_PredLoad matches its event)
float  wop_predload;            // P1706: the command of the last load-type op carried predicted; -1 blind
float  wop_relpred;             // P1706: ...and of the last release carried predicted; 0 blind
// P1899: this client's own predicted body after each command (the next command's pre-move input, never a
// chain start's), so a still held baseline at a predicted release can start from it instead.
#define WOP_PMR 64
float  wop_pmr_seq[WOP_PMR], wop_pmr_pmt[WOP_PMR], wop_pmr_gnd[WOP_PMR], wop_pmr_car[WOP_PMR];
vector wop_pmr_org[WOP_PMR], wop_pmr_vel[WOP_PMR];
float wop_pmr_base[WOP_PMR];            // P3081
float  wop_pmr_noted;           // the release whose held answer was told to the prederr reporter
float  wop_strload;             // the command the last stringcmd load went out on (WarpOp_StringLoad)
void(float when, float seq, float hi, string why) PE_ExpectSpan;    // cl_prederr.qc
float  wop_rwgo_on;             // P1706: the hold is a WOP_RWGO's (its release speed is wop_rwgo_vel)
vector wop_rwgo_vel;
void(float seq) Rewind_OpGoCarried;     // cl_rewind.qc
void() Rewind_OpGoExpired;

void() WarpOp_RegisterCvars =
{
	wop_holdnc = -1;                // P1706
	registercvar("cl_warpop", "1");
	registercommand("goto_start");
	registercommand("reset");
	registercommand("goto_spawn");
	registercommand("goto");
	registercommand("startmark");
	registercommand("startpos");       // P2908: chat's name for it, so a key can hold it
	registercommand("mom_start_mark_set");
};

// P1238: the prediction hook ran on this map and within the last frame or two (a slow first frame on
// a map is longer than 0.5 s: outra, starvald), and never more than 2 s ago.
float() WarpOp_HookAlive =
{
	return wop_premove_t > 0 && cltime >= wop_premove_t
	       && cltime - wop_premove_t <= min(2, max(0.5, 2.5 * clframetime));
};

// P1706: rwgo TRUE for the rewind's own go: it is sent under rw_on, and the command that carries it is the
// first the countdown lets through (CSQC_Input_Frame sends none while browsing, so wop_inputt is stale).
#define WOPA_RW    1                // the rewind's go, under rw_on
#define WOPA_GHOST 2                // a ghost op, under rec_gh_on
float(float rwgo) WarpOp_AbleEx =
{
	wop_why = "off (cl_warpop 0, or the server has no fs_wop)";
	if (!cvar("cl_warpop") || serverkey("fs_wop") != "1")
		return FALSE;
	// P1238: within a frame or two of the last hook, not 0.5 s of wall time: the first frames on a map
	// can each take longer (outra, starvald: 0.8 and 1.6 s), and the op then went unpredicted.
	wop_why = "no prediction hook in the last frames (prediction is off, or this PC hosts the game with cl_predict_listen or cl_predict_listenops 0)";
	if (!WarpOp_HookAlive())
		return FALSE;
	wop_why = "no input frame to carry it";
	if (!(rwgo & WOPA_RW))
	if (cltime - wop_inputt > 0.25 || cltime < wop_inputt)
		return FALSE;                   // nothing would carry the op to the server
	wop_why = "spectating, watching or rewinding";
	if (!LT_StatsAreMine() || Spec_Active() || rec_wt_on || rec_wt_open)
		return FALSE;
	if (rec_gh_on && !(rwgo & WOPA_GHOST))
		return FALSE;
	if (rw_on && !(rwgo & WOPA_RW))
		return FALSE;
	wop_why = "";
	if (!wop_seq)
	{
		wop_seq  = memalloc(sizeof(float) * WOP_RING);
		wop_op   = memalloc(sizeof(float) * WOP_RING);
		wop_q    = memalloc(sizeof(float) * WOP_RING);
		wop_duck = memalloc(sizeof(float) * WOP_RING);
		wop_qt   = memalloc(sizeof(float) * WOP_RING);
		wop_org  = memalloc(sizeof(vector) * WOP_RING);
		wop_vel  = memalloc(sizeof(vector) * WOP_RING);
		wop_ang  = memalloc(sizeof(vector) * WOP_RING);
		wop_blind = memalloc(sizeof(float) * WOP_RING);
		wop_cap   = memalloc(sizeof(float) * WOP_RING);
		wop_svhold = memalloc(sizeof(float) * WOP_RING);
		wop_svvel  = memalloc(sizeof(vector) * WOP_RING);
		wop_try    = memalloc(sizeof(float) * WOP_RING);
		wop_clean  = memalloc(sizeof(float) * WOP_RING);
		wop_ok     = memalloc(sizeof(float) * WOP_RING);
		wop_gone   = memalloc(sizeof(float) * WOP_RING);
		wop_idx    = memalloc(sizeof(float) * WOP_RING);
		wop_clk   = memalloc(sizeof(float) * WOP_RING);
		wop_car   = memalloc(sizeof(float) * WOP_RING);
	}
	return TRUE;
};

float() WarpOp_Able = { return WarpOp_AbleEx(FALSE); };

#define WOPB_BLIND   1              // wop_blind: sent unpredicted; the server's answer moves it
#define WOPB_REFUSED 2              // ...and SV_SaveLocRate will refuse it: no move at all

// Patch 759: an op the server has not answered -- STAT_FS_WOPACK (which arrives
// with the rows the op moved) has not reached its command, and it was queued
// under a second ago (by then the server dropped it).
float() WarpOp_Ack = { return wop_c_ok ? wop_c_ack : getstatf(STAT_FS_WOPACK); };
float() WarpOp_Idx = { return wop_c_ok ? wop_c_idx : getstatf(STAT_FS_SAVEINDEX); };
float() WarpOp_Cnt = { return wop_c_ok ? wop_c_cnt : getstatf(STAT_FS_SAVECOUNT); };

// CSQC_Input_Frame (it tokenizes): STAT_FS_WOPCUR into the cache when it changes.
// D carries the complete old C snapshot as one quoted token plus four rows.
// Prefer that whole snapshot: independently arriving C must never mix with D.
void() WarpOp_Chain =
{
	local string s;
	local float n, i, b, limit;

	s = getstats(STAT_FS_WOPCHAIN);
	if (!strcmp(s, wop_x_src))
		return;
	if (wop_x_src != "") strunzone(wop_x_src);
	if (wop_x_cur != "") strunzone(wop_x_cur);
	wop_x_src = strzone(s);
	wop_x_cur = "";
	wop_x_ok = FALSE;
	if (strlen(s) > WOPCHAIN_MAX)
		return;
	n = tokenize(s);
	if (n != 42)
		return;
	if (strcmp(argv(0), "D"))
		return;
	limit = stof("3.4028234663852886e38");
	for (i = 2; i < n; i = i + 1)
		if (!Watch_OwnViewNumber(argv(i), limit))
			return;
	wop_x_held = stof(argv(2));
	if (wop_x_held != 0 && wop_x_held != 1)
		return;
	wop_x_holdvel = [stof(argv(3)), stof(argv(4)), stof(argv(5))];
	wop_x_cur = strzone(argv(1));
	for (i = 0; i < 4; i = i + 1)
	{
		b = 6 + i * 9;
		wop_x_org[i] = [stof(argv(b)), stof(argv(b + 1)), stof(argv(b + 2))];
		wop_x_ang[i] = [stof(argv(b + 3)), stof(argv(b + 4)), stof(argv(b + 5))];
		wop_x_vel[i] = [stof(argv(b + 6)), stof(argv(b + 7)), stof(argv(b + 8))];
	}
	if (tokenize(wop_x_cur) != 50)
		return;
	if (strcmp(argv(0), "C"))
		return;
	for (i = 1; i < 50; i = i + 1)
		if (!Watch_OwnViewNumber(argv(i), limit))
			return;
	wop_x_ok = TRUE;
};

void() WarpOp_CurC =
{
	local string s;
	local float r;
	WarpOp_Chain();
	s = wop_x_ok ? wop_x_cur : getstats(STAT_FS_WOPCUR);
	if (!strcmp(s, wop_c_src))
		return;
	if (wop_c_src != "")
		strunzone(wop_c_src);
	wop_c_src = strzone(s);
	wop_c_ok = (tokenize(s) == 50 && argv(0) == "C");
	if (!wop_c_ok)
		return;
	wop_c_ack = stof(argv(1));
	wop_c_idx = stof(argv(2));
	wop_c_cnt = stof(argv(3));
	wop_c_slack = stof(argv(4));
	for (r = 0; r < 5; r = r + 1)
	{
		wop_c_org[r] = [stof(argv(5 + r * 9)), stof(argv(6 + r * 9)), stof(argv(7 + r * 9))];
		wop_c_ang[r] = [stof(argv(8 + r * 9)), stof(argv(9 + r * 9)), stof(argv(10 + r * 9))];
		wop_c_vel[r] = [stof(argv(11 + r * 9)), stof(argv(12 + r * 9)), stof(argv(13 + r * 9))];
	}
};

// P1754: STAT_FS_WOPCLK, only while it names the C snapshot in use (the two stats arrive independently).
void() WarpOp_Clk =
{
	local string k;
	local float i;

	k = getstats(STAT_FS_WOPCLK);
	if (!strcmp(k, wop_k_src) && !strcmp(wop_c_src, wop_k_csrc))
		return;
	if (wop_k_src != "") strunzone(wop_k_src);
	if (wop_k_csrc != "") strunzone(wop_k_csrc);
	wop_k_src = strzone(k);
	wop_k_csrc = strzone(wop_c_src);
	wop_k_ok = FALSE;
	if (!wop_c_ok || tokenize(k) != 3 + WOPCLK_ROWS || argv(0) != "K")
		return;
	if (stof(argv(1)) != crc16(FALSE, wop_c_src) || stof(argv(2)) != strlen(wop_c_src))
		return;
	for (i = 0; i < WOPCLK_ROWS; i = i + 1)
		wop_k_clk[i] = stof(argv(3 + i));
	wop_k_ok = TRUE;
};

// P2973: STAT_FS_WOPCARRY, as WarpOp_Clk.
void() WarpOp_Carry =
{
	local string k;
	local float i;

	k = getstats(STAT_FS_WOPCARRY);
	if (!strcmp(k, wop_t_src) && !strcmp(wop_c_src, wop_t_csrc))
		return;
	if (wop_t_src != "") strunzone(wop_t_src);
	if (wop_t_csrc != "") strunzone(wop_t_csrc);
	wop_t_src = strzone(k);
	wop_t_csrc = strzone(wop_c_src);
	wop_t_ok = FALSE;
	if (!wop_c_ok || tokenize(k) != 4 + WOPCLK_ROWS || strcmp(argv(0), "T"))
		return;
	if (stof(argv(1)) != crc16(FALSE, wop_c_src) || stof(argv(2)) != strlen(wop_c_src))
		return;
	for (i = 0; i <= WOPCLK_ROWS; i = i + 1)
		wop_t_car[i] = stof(argv(3 + i));
	wop_t_ok = TRUE;
};

// P2614: optional outer window. Never combine a new cursor with an older
// answer (or vice versa), even if the list length and cursor agree again.
string wop_range_src, wop_range_cur;
float wop_range_n, wop_range_clk[WOP_RANGE_ROWS];
vector wop_range_org[WOP_RANGE_ROWS], wop_range_ang[WOP_RANGE_ROWS], wop_range_vel[WOP_RANGE_ROWS];
void() WarpOp_Range =
{
	local float n, b, i, limit;
	local string s;
	s = getstats(STAT_FS_WOPRANGE);
	if (!strcmp(s, wop_range_src))
		return;
	if (wop_range_src != "") strunzone(wop_range_src);
	if (wop_range_cur != "") strunzone(wop_range_cur);
	wop_range_src = (s != "") ? strzone(s) : "";
	wop_range_cur = "";
	wop_range_n = 0;
	if (s == "" || strlen(s) > WOPCHAIN_MAX)
		return;
	n = tokenize(s);
	if (n < 12 || n > 2 + 10 * WOP_RANGE_ROWS || (n - 2) % 10 || strcmp(argv(0), "R"))
		return;
	limit = stof("3.4028234663852886e38");
	for (i = 2; i < n; i = i + 1)
		if (!Watch_OwnViewNumber(argv(i), limit))
			return;
	wop_range_cur = strzone(argv(1));
	wop_range_n = (n - 2) / 10;
	for (i = 0; i < wop_range_n; i = i + 1)
	{
		b = 2 + 10 * i;
		wop_range_clk[i] = stof(argv(b));
		wop_range_org[i] = [stof(argv(b+1)), stof(argv(b+2)), stof(argv(b+3))];
		wop_range_ang[i] = [stof(argv(b+4)), stof(argv(b+5)), stof(argv(b+6))];
		wop_range_vel[i] = [stof(argv(b+7)), stof(argv(b+8)), stof(argv(b+9))];
	}
};

void() WarpOp_Cur = { WarpOp_CurC(); WarpOp_Clk(); WarpOp_Carry(); WarpOp_Range(); };
// Row r's resumed clock (-1 none/unknown) and stored clock (0 none, -1 unknown), into wop_tgclk / wop_tgstore.
void(float r) WarpOp_KRow =
{
	local float v;
	wop_tgclk = wop_tgstore = -1;
	wop_tgcar = wop_t_ok ? wop_t_car[r] : -1;
	if (!wop_k_ok)
		return;
	v = wop_k_clk[r];
	wop_tgclk = (v >= 0) ? v : -1;
	wop_tgstore = (v >= 0) ? v : ((v <= -2) ? -2 - v : 0);
};
float(float r) WarpOp_KStore = { WarpOp_KRow(r); return wop_tgstore; };

float(float i) WarpOp_Unanswered =
{
	if (wop_seq[i] == -1)
		return TRUE;
	if (wop_seq[i] <= 0 || wop_seq[i] <= WarpOp_Ack())
		return FALSE;
	return (cltime - wop_qt[i] < 1 && cltime >= wop_qt[i]);
};

// A slot not queued, answered and not still being replayed; -1 when the ring is busy.
float() WarpOp_Slot =
{
	local float i;

	for (i = 0; i < WOP_RING; i = i + 1)
		// Not one the replay can still reach from an older baseline (UPDATE_BACKUP).
		if (wop_seq[i] == 0 || (wop_seq[i] > 0 && wop_seq[i] + 64 <= servercommandframe))
		if (!WarpOp_Unanswered(i))
			return i;
	return -1;
};

float(float op, vector org, vector vel, vector ang, float duck) WarpOp_Queue =
{
	local float i;

	// P2467: the battle owns the body (the server refuses these too): nothing predicted, the stringcmd
	// fallback is refused with its reason. A save goes as the op: the server answers its ticket, then refuses.
	if (btl_on && op != WOP_RELEASE && op != WOP_SAVE)
	{
		wop_why = "it is off in Battle Surf";
		return FALSE;
	}
	i = WarpOp_Slot();
	if (i < 0)
		return FALSE;
	wop_qn = wop_qn + 1;
	wop_seq[i]  = -1;
	wop_q[i]    = wop_qn;
	wop_op[i]   = op;
	wop_org[i]  = org;
	wop_vel[i]  = vel;
	wop_ang[i]  = ang;
	wop_duck[i] = duck;
	wop_qt[i]   = cltime;
	wop_blind[i] = FALSE;
	wop_clk[i]  = -1;
	wop_car[i]  = -1;
	wop_try[i]  = wop_clean[i] = 0;
	wop_ok[i]   = wop_gone[i] = FALSE;
	wop_idx[i]  = -1;
	wop_slot = i;
	if (op == WOP_RESET || op == WOP_SPAWN || op == WOP_LOAD || op == WOP_LOADNOW ||
	    (op >= WOP_NEXT && op <= WOP_TOP))
		QP_KeyCut();
	return TRUE;
};

#define WOPP_LIST      1            // a load or step: the cursor stats are from before it
#define WOPP_MOVE      2            // anything but a release: `!r`'s leg may move under it
#define WOPP_BLINDLOAD 3            // a blind load: its row's speed is not known here
#define WOPP_HOLDROW   4            // a pending load/step not known to be rate-refused
#define WOPP_STEP      5            // P1384: a pending step (a load leaves the cursor where it is)
#define WOPP_RESET     6            // an ordered reset will release the preceding hold
#define WOPP_ANY       7            // P1547: any op (Trail_RequestFrame holds stringcmds behind it)

float(float what) WarpOp_Pending;
float() WarpOp_AnyPending = { return WarpOp_Pending(WOPP_ANY); };

// An unanswered op of the kind asked about.
float(float what) WarpOp_Pending =
{
	local float i, op;

	if (!wop_seq)
		return FALSE;
	for (i = 0; i < WOP_RING; i = i + 1)
	{
		if (!WarpOp_Unanswered(i))
			continue;
		op = wop_op[i];
		// P1547: a save too -- `!r` goes to the newest idle save in the leg's start zone (P415).
		if (what == WOPP_MOVE && op != WOP_RELEASE && op != WOP_NCUP && op != WOP_NCDOWN)
			return TRUE;
		if (what == WOPP_ANY)
			return TRUE;
		if (what == WOPP_RESET && (op == WOP_RESET || op == WOP_SPAWN || op >= WOP_STAGE1))
			return TRUE;
		if (what == WOPP_LIST && (op == WOP_LOAD || op == WOP_LOADNOW || (op >= WOP_NEXT && op <= WOP_LAST)))
			return TRUE;
		if (what == WOPP_BLINDLOAD && op == WOP_LOAD && wop_blind[i] == WOPB_BLIND)
			return TRUE;
		if (what == WOPP_STEP && op >= WOP_NEXT && op <= WOP_LAST)
			return TRUE;
		if (what == WOPP_HOLDROW && wop_blind[i] != WOPB_REFUSED)
			if (op == WOP_LOAD || op == WOP_LOADNOW || (op >= WOP_NEXT && op <= WOP_LAST))
				return TRUE;
	}
	return FALSE;
};

// SV_SaveLocStep/First/Last's cursor arithmetic.
float(float op, float idx, float cnt) WarpOp_StepIdx =
{
	if (op == WOP_NEXT)
		return (idx < cnt) ? idx + 1 : 1;
	if (op == WOP_PREV)
		return (idx > 1) ? idx - 1 : cnt;
	if (op == WOP_FIRST)
		return 1;
	if (op == WOP_LAST)
		return cnt;
	return idx;                         // WOP_LOAD: the cursor row
};

float(float idx, float cnt, float delta) WarpOp_Offset =
{
	local float op;
	op = (delta < 0) ? WOP_PREV : WOP_NEXT;
	if (delta < 0) delta = -delta;
	while (delta > 0)
	{
		idx = WarpOp_StepIdx(op, idx, cnt);
		delta = delta - 1;
	}
	return idx;
};

// P1547: the newest WOP_SAVE the server has not answered, or -1.
float() WarpOp_SaveSlot =
{
	local float i, j;

	j = -1;
	if (!wop_seq)
		return j;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_op[i] == WOP_SAVE && WarpOp_Unanswered(i))
		if (j < 0 || wop_q[i] > wop_q[j])
			j = i;
	return j;
};

// P3080: how many saves the server has not answered; -1: one is past WarpOp_Unanswered's 1 s and still not acked,
// so the list is not known here (P1753 review).
float() WarpOp_SavesOut =
{
	local float i, n;

	n = 0;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_op[i] == WOP_SAVE)
		{
			if (WarpOp_Unanswered(i))
				n = n + 1;
			else if (wop_seq[i] > 0 && wop_seq[i] > WarpOp_Ack())
				return -1;
		}
	return n;
};
// The n-th of them, oldest first (1 up); -1 none.
float(float n) WarpOp_SaveNth =
{
	local float i, j, q;

	j = -1;
	for (q = -1; n > 0; n = n - 1)
	{
		j = -1;
		for (i = 0; i < WOP_RING; i = i + 1)
			if (wop_op[i] == WOP_SAVE && WarpOp_Unanswered(i) && wop_q[i] > q)
			if (j < 0 || wop_q[i] < wop_q[j])
				j = i;
		if (j < 0)
			return -1;
		q = wop_q[j];
	}
	return j;
};

// P3080: a save under a hold is refused while that load is still opening (a live run, P1863), which nothing here
// says. TRUE when op lands the same either way: none is out, or a load right behind it (the held row is that place).
float(float op, float j) WarpOp_SaveSure =
{
	local float i, held;

	held = FALSE;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_op[i] == WOP_SAVE && wop_svhold[i] && WarpOp_Unanswered(i))
			held = TRUE;
	if (!held)
		return TRUE;
	if (op != WOP_LOAD && op != WOP_LOADNOW)
		return FALSE;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_op[i] >= WOP_NEXT && wop_op[i] <= WOP_LAST && WarpOp_Unanswered(i) && wop_q[i] > wop_q[j])
			return FALSE;
	return TRUE;
};

/*
  The row a load or step lands on, after every load and step still unanswered,
  into wop_tgorg/tgang/tgvel (zero when FALSE).  FALSE when it is not one the
  server published for this cursor (the row itself, next, prev, first or last),
  or follows a blind load (whose hold the replay does not have): send it blind.
*/
float(float idx, float i0, float cnt) WarpOp_RowAt;
// P1754: the clock the unanswered save in slot j stores -- SV_TimerTicks at its command, the stat's ticks plus the
// commands between while running; a finished run's ticks; 0 off the clock -- or -1 unknown: an op ahead of it
// (anything but a save or a release) can move the clock first.
float(float j) WarpOp_SaveClk =
{
	local float i, c;

	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_q[i] < wop_q[j] && wop_op[i] != WOP_SAVE && wop_op[i] != WOP_RELEASE && WarpOp_Unanswered(i))
			return -1;
	if (getstatf(STAT_FS_TIMERSTATE) == TS_FINISHED)
		return getstatf(STAT_FS_TIMERTICKS);
	if (getstatf(STAT_FS_TIMERSTATE) != TS_RUNNING)
		return 0;
	if (getstatf(STAT_FS_TIMERFLAGS) & TF_FROZEN)
		return getstatf(STAT_FS_TIMERTICKS);
	c = (wop_seq[j] > 0) ? wop_seq[j] : clientcommandframe;
	return getstatf(STAT_FS_TIMERTICKS) + max(0, c - 1 - servercommandframe);
};
// P1753: the cursor after every load and step queued after ring position bq, from idx in a list of cnt rows.
// -1: one follows a blind load (whose hold the replay does not have).
float(float idx, float cnt, float bq) WarpOp_Walk =
{
	local float i, j;

	while (TRUE)
	{
		j = -1;
		for (i = 0; i < WOP_RING; i = i + 1)
			if (wop_op[i] == WOP_LOAD || wop_op[i] == WOP_LOADNOW || (wop_op[i] >= WOP_NEXT && wop_op[i] <= WOP_LAST))
			if (wop_q[i] > bq && WarpOp_Unanswered(i))
			{
				if (j < 0)
					j = i;
				else if (wop_q[i] < wop_q[j])
					j = i;
			}
		if (j < 0)
			return idx;
		bq = wop_q[j];
		if (wop_blind[j] == WOPB_REFUSED)
			continue;                       // the server keeps its cursor
		if (wop_blind[j] == WOPB_BLIND && wop_op[j] == WOP_LOAD)
			return -1;
		idx = WarpOp_StepIdx(wop_op[j], idx, cnt);
	}
	return idx;
};

float(float op) WarpOp_Row =
{
	local float cnt, i0, idx, j, n;

	wop_tgorg = '0 0 0';
	wop_tgang = '0 0 0';
	wop_tgvel = '0 0 0';
	wop_tgclk = wop_tgstore = wop_tgcar = -1;
	// P2977: the lobby holds the body to resume a session: it refuses a load until that is done.
	if (predmove_pmtype == TG_PM_NONE && !getstatf(STAT_FS_HOLD) && Timer_ResumeBusy())
		return FALSE;
	// P1547: behind a save not yet answered the cursor is that save, its row the one this client took at
	// the save's command. P1753: steps too -- the list as the server will have it is this window's (the
	// save is unanswered by its own ack, so the window predates it) plus that row at the end, cursor on it.
	j = WarpOp_SaveSlot();
	if (j >= 0)
	{
		if (!wop_cap[j])
			return FALSE;
		SaveLoc_Resync();
		if (rec_sl_sent != getstatf(STAT_FS_SLACK))
			return FALSE;
		if (wop_c_ok && wop_c_slack != getstatf(STAT_FS_SLACK))
			return FALSE;
		cnt = WarpOp_Cnt();
		i0 = WarpOp_Idx();
		n = WarpOp_SavesOut();
		if (n < 0 || !WarpOp_SaveSure(op, j))
			return FALSE;
		n = cnt + n;                        // P3080: each of them is a row at the end, the newest the cursor
		if (n > FS_MAXSAVES)
			return FALSE;                   // the save may be refused: the list is full
		if (op != WOP_LOAD && op != WOP_LOADNOW)    // round 2: a load behind the map's first save stays predicted (P1547)
		if (cnt < 1 || sl_delall_show || (sl_delall_at > 0 && cltime - sl_delall_at < 10 && cltime >= sl_delall_at))
			return FALSE;                   // review: saves off (count 0), or a delete-all may still be sweeping
		idx = WarpOp_Walk(n, n, wop_q[j]);
		if (idx < 0)
			return FALSE;
		wop_tgidx = idx = WarpOp_StepIdx(op, idx, n);
		if (idx > cnt)
		{
			j = WarpOp_SaveNth(idx - cnt);
			if (j < 0 || !wop_cap[j])
				return FALSE;
			wop_tgorg = wop_org[j];
			wop_tgang = wop_ang[j];
			wop_tgang_z = wop_duck[j];
			wop_tgvel = wop_vel[j];
			wop_tgcar = wop_car[j];
			wop_tgstore = WarpOp_SaveClk(j);            // P1754
			wop_tgclk = (wop_tgstore >= 0 && getstatf(STAT_FS_TIMERSTATE) == TS_RUNNING) ? wop_tgstore : -1;
			return TRUE;
		}
		if (cnt < 1 || i0 < 1 || i0 > cnt)
			return FALSE;
		return WarpOp_RowAt(idx, i0, cnt);
	}
	if (WarpOp_SavesOut() < 0)
		return FALSE;
	// P1238: string stats follow the numeric ones, so a fresh sl_save's ack (STAT_FS_SLACK) can land a
	// packet before the cursor string that answers it: predict nothing until they agree.
	if (wop_c_ok && wop_c_slack != getstatf(STAT_FS_SLACK))
		return FALSE;
	cnt = WarpOp_Cnt();
	i0 = WarpOp_Idx();
	if (cnt < 1 || i0 < 1 || i0 > cnt)
		return FALSE;
	idx = WarpOp_Walk(i0, cnt, 0);
	if (idx < 0)
		return FALSE;
	wop_tgidx = idx = WarpOp_StepIdx(op, idx, cnt);
	return WarpOp_RowAt(idx, i0, cnt);
};

// The published row at list position idx for the window around cursor i0 (cnt rows) into wop_tg*.
float(float idx, float i0, float cnt) WarpOp_RowAt =
{
	local float b, v;

	wop_tgclk = wop_tgstore = wop_tgcar = -1;
	if (idx == i0 && wop_c_ok)
	{
		wop_tgorg = wop_c_org[0];
		wop_tgang = wop_c_ang[0];
		wop_tgvel = wop_c_vel[0];
		WarpOp_KRow(0);                                 // P1754
		return (wop_tgorg != '0 0 0');
	}
	if (idx == i0)
	{
		wop_tgorg = [getstatf(STAT_FS_SLORG), getstatf(STAT_FS_SLORG + 1), getstatf(STAT_FS_SLORG + 2)];
		wop_tgang = [getstatf(STAT_FS_SLANG), getstatf(STAT_FS_SLANG + 1), getstatf(STAT_FS_SLANG + 2)];
		wop_tgvel = [getstatf(STAT_FS_SLVEL), getstatf(STAT_FS_SLVEL + 1), getstatf(STAT_FS_SLVEL + 2)];
		return (wop_tgorg != '0 0 0');
	}
	if (idx == WarpOp_StepIdx(WOP_NEXT, i0, cnt))
		b = 0;
	else if (idx == WarpOp_StepIdx(WOP_PREV, i0, cnt))
		b = 1;
	else if (idx == 1)
		b = 2;
	else if (idx == cnt)
		b = 3;
	else
	{
		if (!wop_c_ok || !wop_x_ok)
			return FALSE;
		for (b = 0; b < 4; b = b + 1)
			if (idx == WarpOp_Offset(i0, cnt, ((b < 2) ? 2 : 3) * ((b & 1) ? -1 : 1)))
			{
				wop_tgorg = wop_x_org[b];
				wop_tgang = wop_x_ang[b];
				wop_tgvel = wop_x_vel[b];
				WarpOp_KRow(5 + b);                             // the D rows are this C's (WarpOp_Cur)
				return (wop_tgorg != '0 0 0');
			}
		if (wop_range_n && !strcmp(wop_range_cur, wop_c_src))
		for (b = 0; b < wop_range_n; b = b + 1)
			if (idx == WarpOp_Offset(i0, cnt, (4 + floor(b / 2)) * ((b & 1) ? -1 : 1)))
			{
				wop_tgorg = wop_range_org[b];
				wop_tgang = wop_range_ang[b];
				wop_tgvel = wop_range_vel[b];
				v = wop_range_clk[b];
				wop_tgclk = (v >= 0) ? v : -1;
				wop_tgstore = (v >= 0) ? v : ((v <= -2) ? -2 - v : 0);
				return (wop_tgorg != '0 0 0');
			}
		return FALSE;
	}
	if (wop_c_ok)
	{
		wop_tgorg = wop_c_org[b + 1];
		wop_tgang = wop_c_ang[b + 1];
		wop_tgvel = wop_c_vel[b + 1];
		WarpOp_KRow(b + 1);
		return (wop_tgorg != '0 0 0');
	}
	b = STAT_FS_WOPROW + WOPROW_STRIDE * b;
	wop_tgorg = [getstatf(b), getstatf(b + 1), getstatf(b + 2)];
	wop_tgang = [getstatf(b + 3), getstatf(b + 4), getstatf(b + 5)];
	wop_tgvel = [getstatf(b + 6), getstatf(b + 7), getstatf(b + 8)];
	return (wop_tgorg != '0 0 0');
};

/*
  P1754: the timer while a predicted load or step is unanswered (cl_timer.qc Timer_Draw, the panel only): the newest
  one's row clock, frozen while held, else plus the commands the server has run since it or its release -- what
  STAT_FS_TIMERTICKS reads when the answer lands. FALSE (the stats): blind, an unknown clock, or a newer op that
  could move the clock (anything but a save or a release).
*/
float() WarpOp_TimerPred =
{
	local float i, j, start;

	if (!wop_seq)
		return FALSE;
	j = -1;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_op[i] == WOP_LOAD || wop_op[i] == WOP_LOADNOW || (wop_op[i] >= WOP_NEXT && wop_op[i] <= WOP_LAST))
		if (WarpOp_Unanswered(i))
		if (j < 0 || wop_q[i] > wop_q[j])
			j = i;
	if (j < 0 || wop_blind[j] || wop_clk[j] < 0)
		return FALSE;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_q[i] > wop_q[j] && wop_op[i] != WOP_SAVE && wop_op[i] != WOP_RELEASE && WarpOp_Unanswered(i))
			return FALSE;
	wop_tm_ticks = wop_clk[j];
	wop_tm_frozen = (rec_sl_holding || wop_relseq < 0);
	if (wop_tm_frozen)
		return TRUE;
	start = max(wop_seq[j], wop_relseq);
	if (start > 0 && servercommandframe >= start)
		wop_tm_ticks = wop_tm_ticks + servercommandframe - start + 1;  // the mover runs the op's own command too
	return TRUE;
};

/*
  P1754: the list as the server will have it after every unanswered save, load and step, for the panel's "N / M"
  and "run at": wop_pl_idx, wop_pl_cnt and the cursor row's stored clock wop_pl_clk (0 none, -1 unknown). FALSE:
  nothing pending.
  WarpOp_Row's walk; display only.
*/
float() WarpOp_PredList =
{
	local float j, cnt, i0, idx, n, c, s;
	local vector o, a, v;

	wop_pl_clk = -1;
	if (!wop_seq)
		return FALSE;
	o = wop_tgorg; a = wop_tgang; v = wop_tgvel; c = wop_tgclk; s = wop_tgstore;
	cnt = WarpOp_Cnt();
	i0 = WarpOp_Idx();
	j = WarpOp_SaveSlot();
	if (j >= 0)
	{
		n = WarpOp_SavesOut();
		if (n < 0 || !WarpOp_SaveSure(WOP_NEXT, j))     // P3080
			return FALSE;
		n = cnt + n;
		if (n > FS_MAXSAVES)
			return FALSE;
		idx = WarpOp_Walk(n, n, wop_q[j]);
		if (idx < 0)
			return FALSE;
		wop_pl_idx = idx;
		wop_pl_cnt = n;
		if (idx > cnt)
		{
			j = WarpOp_SaveNth(idx - cnt);
			wop_pl_clk = (j < 0) ? -1 : WarpOp_SaveClk(j);
		}
		else if (cnt >= 1 && i0 >= 1 && i0 <= cnt && WarpOp_RowAt(idx, i0, cnt))
			wop_pl_clk = wop_tgstore;
	}
	else
	{
		if (!WarpOp_Pending(WOPP_LIST) || cnt < 1 || i0 < 1 || i0 > cnt)
			return FALSE;
		idx = WarpOp_Walk(i0, cnt, 0);
		if (idx < 0)
			return FALSE;
		wop_pl_idx = idx;
		wop_pl_cnt = cnt;
		if (WarpOp_RowAt(idx, i0, cnt))
			wop_pl_clk = wop_tgstore;
	}
	wop_tgorg = o; wop_tgang = a; wop_tgvel = v; wop_tgclk = c; wop_tgstore = s;
	return TRUE;
};

// P1755: `sl_goto n` as the key that lands on the same row (WOP_LOADNOW/NEXT/PREV/FIRST/LAST), so it is predicted.
// Only with nothing pending: then the cursor is the server's, and the stringcmd a key falls back to lands on n too.
float(float n) WarpOp_GotoOp =
{
	local float cnt, idx;

	if (!WarpOp_Able() || WarpOp_Pending(WOPP_ANY) || Trail_RequestBusy())
		return 0;
	SaveLoc_Resync();
	if (rec_sl_sent != getstatf(STAT_FS_SLACK) || (wop_c_ok && wop_c_slack != getstatf(STAT_FS_SLACK)))
		return 0;                       // round 1: the cursor string can trail the count it answers
	for (cnt = 0; cnt < WOP_RING; cnt = cnt + 1)
		if (wop_seq[cnt] > 0 && wop_seq[cnt] > WarpOp_Ack())
			return 0;                   // carried and unacked past WarpOp_Unanswered's 1 s
	cnt = WarpOp_Cnt();
	idx = WarpOp_Idx();
	if (n != floor(n) || n < 1 || n > cnt || idx < 1 || idx > cnt)
		return 0;
	if (n == idx)
		return WOP_LOADNOW;
	if (n == WarpOp_StepIdx(WOP_NEXT, idx, cnt))
		return WOP_NEXT;
	if (n == WarpOp_StepIdx(WOP_PREV, idx, cnt))
		return WOP_PREV;
	if (n == 1)
		return WOP_FIRST;
	if (n == cnt)
		return WOP_LAST;
	return 0;
};

// SV_SaveLocRate's bucket now: TRUE when it has a charge left.
float() WarpOp_Token =
{
	if (cltime < wop_tokt)
		wop_tokt = cltime;
	wop_tok = min(SL_TOKRATE, wop_tok + (cltime - wop_tokt) * SL_TOKRATE);
	wop_tokt = cltime;
	return (wop_tok >= 1);
};

// One charge of it; FALSE when the server would refuse.
float() WarpOp_Charge =
{
	if (!WarpOp_Token())
		return FALSE;
	wop_tok = wop_tok - 1;
	return TRUE;
};

// CSQC_Input_Frame (it tokenizes): STAT_FS_WOPLEGS into the leg arrays when it changes.
void() WarpOp_Legs =
{
	local float k, i, c, n, slot;
	local string all, w;

	all = "";
	for (k = 0; k < WOPLEG_CHUNKS; k = k + 1)
		all = strcat(all, getstats(STAT_FS_WOPLEGS + k), "|");
	if (!strcmp(all, wop_legsrc))
		return;
	if (wop_legsrc != "")
		strunzone(wop_legsrc);
	wop_legsrc = strzone(all);
	if (!wop_legorg)
	{
		wop_legorg = memalloc(sizeof(vector) * WOP_LEGS);
		wop_legang = memalloc(sizeof(vector) * WOP_LEGS);
	}
	for (i = 0; i < WOP_LEGS; i = i + 1)
		wop_legang[i] = '0 0 0';
	for (k = 0; k < WOPLEG_CHUNKS; k = k + 1)
	{
		c = tokenize(getstats(STAT_FS_WOPLEGS + k));
		for (i = 0; i + 7 < c; i = i + 8)
		{
			w = argv(i);
			n = stof(argv(i + 1));
			slot = -1;
			if (w == "s" && n >= 1 && n <= WOP_STAGES)
				slot = n - 1;
			if (w == "b" && n >= 1 && n <= WOP_BONUSES)
				slot = WOP_STAGES + n - 1;
			if (slot < 0)
				continue;
			wop_legorg[slot] = [stof(argv(i + 2)), stof(argv(i + 3)), stof(argv(i + 4))];
			wop_legang[slot] = [stof(argv(i + 5)), stof(argv(i + 6)), stof(argv(i + 7))];
		}
	}
};

/*
  P1555: `!r`'s published destination (STAT_FS_WOPR) is the startmark only while the run is at its origin
  (sv_timer.qc SV_TimerAtRunOrigin), so a teleport or a start/stage box crossing the server has not answered
  yet can flip it under the press: surf_fiellu's fail teleport back into the start, then `!r` 7 commands later,
  predicted the map start and landed on the startmark (172 units). Then the op goes blind: sent on the command,
  not predicted, the server's answer moves you. Only when the server flags the destination as one that can
  flip (WOPD_FLIP: a startmark or start-zone save, sv_warpop.qc SV_WarpOpResetMayFlip), so a reset without
  either keeps its instant prediction after a teleport.
*/
float() WarpOp_DestMayFlip =
{
	local float z;
	// Review: a changed stat rides one datagram and is resent only after its loss is noticed, so the
	// destination can trail servercommandframe by a round trip: allow one more (the commands in flight).
	if (tg_teleseq + (clientcommandframe - servercommandframe) + 8 > servercommandframe)
		return TRUE;
	// The acknowledged origin, captured on the chain's first command (predinput_origin is each replayed piece's
	// start, so it ends near pmove_org; getentity's is extrapolated).
	for (z = 0; z < zone_count; z = z + 1)
		if (zone_type[z] == ZONE_START || zone_type[z] == ZONE_STAGE)
		if (Zone_PointInside(z, pmove_org) != Zone_PointInside(z, wop_ackorg))
			return TRUE;
	return FALSE;
};

// P3084: a start mark asked for and not yet seen in the published reset: `startpos` and a reset a moment later landed
// on the old mark here and on the new one there (128 u on surf_andromeda, at 270 ms).
void(float clr) WarpOp_MarkSent =
{
	wop_markseq = clientcommandframe;
	wop_markclear = clr;
	wop_markold = [getstatf(STAT_FS_WOPR), getstatf(STAT_FS_WOPR + 1), getstatf(STAT_FS_WOPR + 2)];
	wop_markorg = pmove_org;
};

float(vector org) WarpOp_MarkPending =
{
	if (!wop_markseq)
		return FALSE;
	if (org != wop_markold)
	if (wop_markclear || vlen(org - wop_markorg) < 64)
		wop_markseq = 0;            // the new one is here
	// Refused, or set where the old one was: the stat never changes. A round trip for the answer and one for its loss.
	if (servercommandframe > wop_markseq + (clientcommandframe - servercommandframe) + 8 || clientcommandframe < wop_markseq)
		wop_markseq = 0;
	return (wop_markseq != 0);
};

// P2300: possible `!r` leg at p. A foreign START can now take over after a
// teleport or at rest: defer to the server rather than guess either condition.
float(vector p) WarpOp_ArmZoneAt =
{
	local float z, best, pri, bpri, own, lt;
	own = (getstatf(STAT_FS_TIMERSTATE) == TS_RUNNING);
	lt = getstatf(STAT_FS_TIMERTRACK);  // SV_ZoneOwnArm's run_t_track (a load from another track moves it, not run_leg_*)
	best = -1;
	bpri = 0;
	for (z = 0; z < zone_count; z = z + 1)
	{
		pri = 0;
		if (zone_type[z] == ZONE_START)
			pri = 2;
		else if (zone_type[z] == ZONE_STAGE)
			pri = 1;
		if (own && zone_track[z] != lt)
		{
			if (zone_type[z] != ZONE_START)
				continue;
			pri = 1;
		}
		else if (pri > 0)
			pri = pri + 1;
		if (pri <= bpri)
			continue;
		if (Zone_PointInside(z, p))
		{
			best = z;
			bpri = pri;
		}
	}
	return best;
};

// P2300: would the lobby latch another `!r` leg with the body at `p` than at the ack? zack: WarpOp_ArmZoneAt(ack).
float(vector p, float zack) WarpOp_OtherLegAt =
{
	local float z, seg;
	z = WarpOp_ArmZoneAt(p);
	if (z < 0 || z == zack)
		return FALSE;
	if (zack >= 0)
		return TRUE;                // another box than the acked one: the leg is a zone, not a (track, seg)
	// Nothing latched at the ack: the latch is the published leg's (its zone index is not published).
	seg = (zone_type[z] == ZONE_STAGE) ? zone_seg[z] : 0;
	return (zone_track[z] != getstatf(STAT_FS_LEGTRACK) || seg != getstatf(STAT_FS_LEGSEG));
};

/*
  P2300: `!r` lands on the leg the lobby has at that command, and STAT_FS_WOPR trails it by a round trip. P1555 goes
  blind only for WOPD_FLIP (startmark/start-zone save); the leg itself moves too: surf_ace at 399 ms entered stage 2
  ~23 commands before `!r`, predicted the map start and was put on s2 (3364 u, prederror 2026-12-10 14:14:44); a fall
  into a teleport only the lobby runs moves it before this client sees the fall (BoroBongo, 300 ms). Checks this
  client's own bodies since the ack (P1899's ring): a box the lobby would latch as another leg (start/stage overlaps
  as surf_doodles' rank), the acked box against a published leg that has not caught up, or a server-only mover touched
  whose destination is another leg's box -- or any, with WOPD_FLIP (the arrival can put the run at its origin).
*/
float(float flip) WarpOp_LegMayFlip =
{
	local float k, k0, h, i, zack, zb, seg;
	local vector p, b0, b1;
	p = pmove_org;
	zack = WarpOp_ArmZoneAt(wop_ackorg);
	if (zack >= 0)
	{
		seg = (zone_type[zack] == ZONE_STAGE) ? zone_seg[zack] : 0;
		if (zone_track[zack] != getstatf(STAT_FS_LEGTRACK) || seg != getstatf(STAT_FS_LEGSEG))
			return TRUE;            // latched at the ack, not yet in the stats (a lost packet delays them)
	}
	// A changed stat is resent only once its loss is noticed: bodies a round trip (+8, as WarpOp_DestMayFlip)
	// before the ack still count, against the published leg; after it against the acked box.
	k0 = servercommandframe + 1 - (clientcommandframe - servercommandframe) - 8;
	if (k0 < clientcommandframe - WOP_PMR + 1)
		k0 = clientcommandframe - WOP_PMR + 1;
	for (k = k0; k <= clientcommandframe; k = k + 1)
	{
		if (k == clientcommandframe)
			p = pmove_org;
		else
		{
			h = k & (WOP_PMR - 1);
			if (wop_pmr_seq[h] != k)
				continue;
			p = wop_pmr_org[h];
		}
		zb = (k > servercommandframe) ? zack : -1;
		if (WarpOp_OtherLegAt(p, zb))
			return TRUE;
		if (k <= servercommandframe && !flip)
			continue;               // a leg it moved shows in the acked body (the zack test); WOPD_FLIP's same-leg box does not
		for (i = 0; i < tg_svmv_n; i = i + 1)
		{
			b0 = tg_svmvmin[i] - tg_pmaxs;
			b1 = tg_svmvmax[i] - tg_pmins;
			if (p_x < b0_x || p_y < b0_y || p_z < b0_z || p_x > b1_x || p_y > b1_y || p_z > b1_z)
				continue;
			if (!tg_svmvd[i])
				return TRUE;            // a destination this client cannot know
			if (flip)
			{
				if (WarpOp_ArmZoneAt(tg_svmvdst[i]) >= 0)
					return TRUE;        // an arrival in a box can put the run at its origin (startmark/save)
			}
			else if (WarpOp_OtherLegAt(tg_svmvdst[i], zb))
				return TRUE;
		}
	}
	return FALSE;
};

// P3080: every move still unanswered is a `!r` predicted to org: the leg and its start are where they were at that
// press, so another lands there as well (it was sent blind and put the body back a round trip later).
float(vector org) WarpOp_ResetAgain =
{
	local float i, op;

	for (i = 0; i < WOP_RING; i = i + 1)
	{
		op = wop_op[i];
		if (!WarpOp_Unanswered(i) || op == WOP_RELEASE || op == WOP_NCUP || op == WOP_NCDOWN)
			continue;
		if (op != WOP_RESET || wop_blind[i] || wop_org[i] != org)
			return FALSE;
	}
	return TRUE;
};

// `!r`, `!m`, `!s N`, `!b N` (WOP_RESET, WOP_SPAWN, WOP_STAGE1 + N - 1,
// WOP_BONUS1 + N - 1).  FALSE: send the old command instead.
float(float op) WarpOp_ResetTry =
{
	local vector org, ang;
	local float i, blind, opsave, nodest, flip;

	flip = FALSE;
	if (!WarpOp_Able())
		return FALSE;
	wop_why = "a trail request is busy";
	if (Trail_RequestBusy() && !Trail_RequestOpSave())     // P1547: carried after a save on a command
		return FALSE;
	opsave = (WarpOp_SaveSlot() >= 0);
	SaveLoc_Resync();
	wop_why = "a save command is in flight";
	if (rec_sl_sent != getstatf(STAT_FS_SLACK))
		return FALSE;                   // an sl_ command in flight would land after the op
	if (op == WOP_SPAWN)
	{
		org = [getstatf(STAT_FS_WOPM), getstatf(STAT_FS_WOPM + 1), getstatf(STAT_FS_WOPM + 2)];
		ang = [getstatf(STAT_FS_WOPMANG), getstatf(STAT_FS_WOPMANG + 1), getstatf(STAT_FS_WOPMANG + 2)];
	}
	else if (op == WOP_RESET)
	{
		org = [getstatf(STAT_FS_WOPR), getstatf(STAT_FS_WOPR + 1), getstatf(STAT_FS_WOPR + 2)];
		ang = [getstatf(STAT_FS_WOPRANG), getstatf(STAT_FS_WOPRANG + 1), getstatf(STAT_FS_WOPRANG + 2)];
		flip = (ang_z == WOPD_KEEP + WOPD_FLIP || ang_z == WOPD_ANG + WOPD_FLIP);     // P1555
		if (flip)
			ang_z = ang_z - WOPD_FLIP;
	}
	else
	{
		wop_why = "no stage table yet";
		if (!wop_legang && !opsave)
			return FALSE;
		i = (op >= WOP_BONUS1) ? WOP_STAGES + op - WOP_BONUS1 : op - WOP_STAGE1;
		org = ang = '0 0 0';
		if (wop_legang)
		{
			org = wop_legorg[i];
			ang = wop_legang[i];
		}
	}
	wop_why = "the server published no destination";
	// P1547: behind a save on a command, unpredicted but on the same ordered stream: the stringcmd
	// could be run before the save (one reliable in flight, a lost packet).
	nodest = (ang_z != WOPD_KEEP && ang_z != WOPD_ANG);
	if (nodest && !opsave)
		return FALSE;
	ang_z = (ang_z == WOPD_ANG);
	// Patch 759: any op still unanswered can move the leg or restore the run state
	// `!r`'s published destination was read from: sent in order, unpredicted.
	blind = (rec_sl_holding || nodest);
	if (op == WOP_RESET && !blind)
	if (WarpOp_Pending(WOPP_MOVE))
	if (flip || !WarpOp_ResetAgain(org))
		blind = TRUE;
	if (flip && !blind)
	if (WarpOp_DestMayFlip())
	{
		blind = TRUE;
		PE_Expect("a reset whose destination may flip (an unanswered teleport or start-box crossing)");
	}
	if (op == WOP_RESET && !blind)
	if (SaveLoc_DelPending())
	{	// P2980: the start may be a save the lobby is just deleting (134 u on surf_kitsune, 26 Dec)
		blind = TRUE;
		PE_Expect("a reset while saves are being deleted (one may be the start)");
	}
	if (op == WOP_RESET && !blind)
	if (WarpOp_MarkPending(org))
	{
		blind = TRUE;
		PE_Expect("a reset just after the start mark was changed (its new place is not known yet)");
	}
	if (op == WOP_RESET && !blind)
	if (WarpOp_LegMayFlip(flip))
	{
		blind = TRUE;
		PE_Expect("a reset whose leg may have moved (another leg's box, or a teleport only the lobby runs)");
	}
	if (blind)
		ang_z = 0;
	wop_why = "the op queue is full";
	if (!WarpOp_Queue(op, org, '0 0 0', ang, 0))
		return FALSE;
	if (blind)
		wop_blind[wop_slot] = WOPB_BLIND;
	else if (op == WOP_SPAWN || op == WOP_STAGE1 || op >= WOP_BONUS1 || (op == WOP_RESET && !getstatf(STAT_FS_LEGSEG)))
		wop_clean[wop_slot] = TRUE;     // a track's first segment: SV_TimerWouldRestartSeg is false there
	// Keep an earlier load and this reset on the same ordered usercmd stream.
	// A reliable fallback can run before that load, putting the hold back again.
	if (rec_sl_holding || getstatf(STAT_FS_HOLD) || wop_resetq || wop_relseq)
	{
		wop_resetq = wop_q[wop_slot];
		wop_resetseq = -1;
		wop_resetat = 0;
	}
	SaveLoc_ResetHold();
	wop_relseq = wop_relat = 0; // the reset now owns the old hold's release obligation
	return TRUE;
};

// Patch 1207: a reset sent unpredicted says why in the prederror context.
float(float op) WarpOp_Reset =
{
	if (WarpOp_ResetTry(op))
		return TRUE;
	PE_Note(sprintf("warpop %g not predicted: %s", op, wop_why));
	PE_Expect("a reset sent unpredicted");     // P1238: every caller sends the plain command next
	wop_strat = cltime;
	return FALSE;
};

// The load key's sl_load + sl_hold.  Same gates as SaveLoc_PredictLoad's camera.
// The new owner, not an earlier reset, now decides when its hold is released.
void() WarpOp_HoldAdopt =
{
	wop_resetq = wop_resetseq = wop_resetat = 0;
	if (!rec_sl_holding)
		wop_holdnc = -1;            // P1706: a fresh hold gives back the mode it starts in
};

// P1706: the rewind's go on a command (cl_rewind.qc Rewind_OpGo): the armed body, two of SV_SaveLocRate's
// tokens (the stringcmd's sl_ charge and the go's), FALSE for the stringcmd.
float(vector org, vector vel, vector ang) WarpOp_GoRw =
{
	if (!WarpOp_AbleEx(WOPA_RW))
		return FALSE;
	if (WarpOp_Pending(WOPP_ANY))
	{
		wop_why = "an op is unanswered";
		return FALSE;
	}
	if (!WarpOp_Charge())
		return FALSE;
	if (!WarpOp_Charge())
	{
		wop_tok = wop_tok + 1;
		return FALSE;
	}
	if (!WarpOp_Queue(WOP_RWGO, org, '0 0 0', [ang_x, ang_y, 1], ang_z))
	{
		wop_tok = wop_tok + 2;
		return FALSE;
	}
	WarpOp_HoldAdopt();
	wop_rwgo_on = TRUE;
	wop_rwgo_vel = vel;
	wop_loadpred = FALSE;
	wop_loadseq = wop_loadackat = 0;
	wop_relseq = 0;
	return TRUE;
};

// P1706: a refused or expired op go: its hold never came, and a release queued behind it moves nothing.
void() WarpOp_GoRwDrop =
{
	local float i;
	wop_rwgo_on = FALSE;
	if (!wop_seq)
		return;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_seq[i] == -1 && wop_op[i] == WOP_RELEASE)
			wop_seq[i] = 0;
	wop_relseq = wop_relat = 0;
};

float() WarpOp_Load =
{
	local float relpending, blind, charged;

	// A release still in flight is ordered before this load (both ride commands);
	// otherwise a hold the server still reports is not ours to stack on.
	relpending = (wop_relseq != 0);
	WarpOp_HoldAdopt(); // a newer load owns any subsequent hold
	wop_rwgo_on = FALSE;            // P1706
	wop_relseq = 0;                     // a new hold: the last release's backstop is moot
	wop_loadpred = FALSE;
	if (!WarpOp_Able())
		return FALSE;
	// P1544: SaveLoc_FifoLoad's pair is the queue. P1547: a save on a command is carried before this.
	// P1582: wop_why names each refusal for the prederror report (WarpOp_LoadNote).
	wop_why = "a save is waiting for its answer";
	if (Trail_RequestBusy() && !wop_fifoload && !Trail_RequestOpSave())
		return FALSE;
	// A pending reset also releases the old hold, before this load's command.
	wop_why = "the server still holds a save and no release is in flight";
	if (getstatf(STAT_FS_HOLD) && !relpending && !WarpOp_Pending(WOPP_RESET))
		return FALSE;
	SaveLoc_Resync();
	wop_why = "a save-list command is unanswered";
	if (rec_sl_sent != getstatf(STAT_FS_SLACK))
		return FALSE;                   // a list command is in flight: the row may be stale
	wop_why = "no saves";
	if (WarpOp_SaveSlot() < 0)          // P1547: else that save is the cursor
	if (getstatf(STAT_FS_SAVECOUNT) < 1 || getstatf(STAT_FS_SAVEINDEX) < 1)
		return FALSE;
	wop_why = "";
	// Patch 759: after any load or step still unanswered.  Sent in order either
	// way; unpredicted (blind) when its row is not published or the server's
	// bucket would refuse it, and the server's answer corrects it as before.
	wop_loadsteps = WarpOp_Pending(WOPP_STEP);
	blind = WarpOp_Row(WOP_LOAD) ? 0 : WOPB_BLIND;
	charged = WarpOp_Charge();
	if (!charged)
		blind = WOPB_REFUSED;
	if (!WarpOp_Queue(WOP_LOAD, wop_tgorg, wop_tgvel, [wop_tgang_x, wop_tgang_y, !blind], wop_tgang_z))
	{
		if (charged)
			wop_tok = wop_tok + 1;      // the stringcmd sent instead charges it
		wop_why = "the op ring is full";
		return FALSE;
	}
	wop_blind[wop_slot] = blind;
	wop_clk[wop_slot] = blind ? -1 : wop_tgclk;         // P1754
	wop_idx[wop_slot] = blind ? -1 : wop_tgidx;         // P3081
	wop_car[wop_slot] = blind ? -1 : wop_tgcar;         // P2973
	wop_loadpred = !blind;
	wop_loadvel = wop_tgvel;
	wop_loadcar = wop_tgcar;
	wop_loadseq = -1;
	wop_loadackat = 0;
	if (!blind)
	{
		// The hold's view lock keeps the save's aim from the first frame.
		rec_sl_holdang = [wop_tgang_x, wop_tgang_y, 0];
		rec_sl_holdang_ok = TRUE;
	}
	return TRUE;
};

/*
  P1547: the live save at one command (SV_WarpOpCommand's WOP_SAVE), so a load pressed before its answer
  rides behind it, predicted from the row taken at the save's command (WarpOp_Apply). Only where the
  server's PlayerPreThink row is the one predicted here: nothing blind and no sl_ stringcmd
  unanswered ahead of it (a reliable can run after a later command).
  FALSE: send sl_save. Its ticket is bound when a command carries it (Trail_OpSaveCarried).
*/
float() WarpOp_RelVel;
vector wop_relv;
float() WarpOp_SaveReady =
{
	local float i;

	if (serverkey("fs_wopsave") != "1" || !WarpOp_Able())
		return FALSE;
	// An impulse escapes a TAS pause and stops a tape or plan (sv_tas.h SV_TASPlan): the stringcmd does not.
	if ((getstatf(STAT_FS_TIMERFLAGS) & TF_TAS) || getstatf(STAT_FS_TASPAUSE) || getstatf(STAT_FS_TASPENDING) ||
	    getstatf(STAT_FS_TASPLANMODE) || getstatf(STAT_FS_TASREPLAY) == TAS_TAPE_ACTIVE ||
	    getstatf(STAT_FS_TASREPLAY) == TAS_TAPE_STAGING)
		return FALSE;
	if (wop_pmduck < 0)
		return FALSE;
	// P3080: under the load key's hold the server writes the held row's speed (SV_SaveLocCreate), known here. The
	// stringcmd this was went out behind the unanswered load and ran a round trip later, after the key was let go.
	wop_svheld = rec_sl_holding;
	if (rec_sl_holding)
	{
		if (wop_rwgo_on || WarpOp_RelVel())
			return FALSE;
	}
	else
	// Held on the server: only with this client's release queued or carried and not yet acked (the
	// backstop's case would save the hold's row speed against a replay that has none).
	if (getstatf(STAT_FS_HOLD) && !WarpOp_Pending(WOPP_RESET))  // P3080: or a predicted reset ahead, which lets go
	if (!(wop_relseq < 0 || (wop_relseq > 0 && servercommandframe < wop_relseq)))
		return FALSE;
	if (cltime - wop_strat < 1 && cltime >= wop_strat)
		return FALSE;                   // a reset's stringcmd in flight could run after this command
	SaveLoc_Resync();
	if (rec_sl_sent != getstatf(STAT_FS_SLACK))
		return FALSE;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_blind[i] == WOPB_BLIND && WarpOp_Unanswered(i))
			return FALSE;
	return (WarpOp_Slot() >= 0);
};

float(float charged) WarpOp_Save =
{
	if (!charged || !WarpOp_SaveReady())
		return FALSE;
	if (!WarpOp_Queue(WOP_SAVE, '0 0 0', '0 0 0', '0 0 0', 0))
		return FALSE;
	wop_svvel[wop_slot] = wop_relv;
	wop_svhold[wop_slot] = wop_svheld;
	wop_cap[wop_slot] = FALSE;
	wop_opsave = TRUE;
	tr_saveack = -1;
	if (tr_rep_raw >= 1)
	{
		tr_rep_ack = -1;
		tr_rep_go = FALSE;
	}
	return TRUE;
};

// P1547: a WOP_SAVE no command carried in time (WarpOp_Frame): the stringcmd it stood for, on its own ticket.
void() WarpOp_SaveExpired =
{
	SaveLoc_Resync();
	rec_sl_sent = rec_sl_sent + 1;
	localcmd(strcat("cmd ", Trail_Command("sl_save"), "\n"));
	if (Trail_OpSaveTag(tr_saveack))
		return;                         // P3080: an older one's
	if (tr_req_opsave && tr_req_wait == -1)
	{
		tr_req_wait = tr_saveack;
		tr_req_at = cltime;
	}
	tr_req_opsave = FALSE;
};

// P1547: a carried WOP_SAVE acked but not answered 0.3 s + 3 round trips (the larger of the scoreboard
// ping and the commands in flight at carriage, capped at 1 s) past the ack. Its command may have been
// dropped (3+ lost packets, a shortened command) -- or its answer lost and requeued (sv_ents.c
// SV_RequeueFrame), and lost again. No resend: a timeout cannot tell the two apart, and resending a save
// that ran doubled it at a later spot, moving the cursor there (round 4 arm, 30% loss at 500 ms). Say
// so, and let the queue behind it go on instead of the FIFO's 5 s reset dropping it.
void() WarpOp_SaveFrame =
{
	local float ping;

	if (!tr_req_opsave || tr_req_wait <= 0 || wop_saveseq <= 0)
		return;
	if (servercommandframe < wop_saveseq || getstatf(STAT_FS_SLSAVEACK) == tr_req_wait)
	{
		wop_saveat = 0;
		return;
	}
	if (!wop_saveat || cltime < wop_saveat)
	{
		wop_saveat = cltime;
		tr_req_at = cltime;             // the FIFO's 5 s now counts from the ack, not the press
	}
	ping = bound(0, max(stof(getplayerkeyvalue(player_localnum, "ping")) / 1000, wop_savelag), 1);
	if (cltime - wop_saveat <= 0.3 + 3 * ping)
		return;
	wop_saveseq = wop_saveat = 0;
	PE_Expect("a save on a command was not answered");
	print("^3save: no answer from the server -- if it is not in your list, save again\n");
	tr_req_wait = tr_req_opsave = 0;
	Trail_ReplayClear();
	Trail_OpSaveDrop(tr_op_n);
};

/*
  Patch 759: 3/4/5/6 at one command -- SV_SaveLocStep/First/Last.  Every press is
  sent at once, in order; it is predicted when its row (WarpOp_Row) is published
  and the server's bucket has a charge, else blind.  A key's auto-repeat (rep)
  can walk known rows without paying an RTT per step; never queue a repeat
  behind a blind/refused move, past four outstanding steps, or at an unknown row.
  FALSE: send the stringcmd.
*/
float() WarpOp_RepeatBlocked =
{
	local float i, n, op;
	n = 0;
	for (i = 0; i < WOP_RING; i = i + 1)
	{
		op = wop_op[i];
		if (op != WOP_LOAD && op != WOP_LOADNOW && (op < WOP_NEXT || op > WOP_LAST))
			continue;
		if (!WarpOp_Unanswered(i))
			continue;
		if (wop_blind[i])
			return TRUE;
		if (op >= WOP_NEXT && op <= WOP_LAST)
			n = n + 1;
	}
	return n >= 4;
};

float(float op, float rep) WarpOp_Step =
{
	local float blind, charged;

	if (!WarpOp_Able() || (Trail_RequestBusy() && !Trail_RequestOpSave()))   // P1753: carried after a save, as a load
		return FALSE;
	SaveLoc_Resync();
	if (rec_sl_sent != getstatf(STAT_FS_SLACK))
		return FALSE;
	if (WarpOp_SaveSlot() < 0)          // P1753: else that save is the cursor
	if (getstatf(STAT_FS_SAVECOUNT) < 1 || getstatf(STAT_FS_SAVEINDEX) < 1)
		return FALSE;
	if (rep)
	if (WarpOp_RepeatBlocked())
		return TRUE;
	blind = WarpOp_Row(op) ? 0 : WOPB_BLIND;
	if (rep && blind)
		return TRUE;
	charged = WarpOp_Charge();
	if (!charged)
	{
		if (rep)
			return TRUE;
		blind = WOPB_REFUSED;
	}
	if (!WarpOp_Queue(op, wop_tgorg, wop_tgvel, [wop_tgang_x, wop_tgang_y, !blind], wop_tgang_z))
	{
		if (charged)
			wop_tok = wop_tok + 1;      // the stringcmd sent instead charges it
		return rep;                     // a repeat with the ring full is dropped
	}
	wop_blind[wop_slot] = blind;
	wop_clk[wop_slot] = blind ? -1 : wop_tgclk;         // P1754
	wop_idx[wop_slot] = blind ? -1 : wop_tgidx;         // P3081
	wop_car[wop_slot] = blind ? -1 : wop_tgcar;         // P2973
	if (!blind)
	if (rec_sl_holding)
	{
		// The hold's view lock and its release speed follow the row.
		rec_sl_holdang = [wop_tgang_x, wop_tgang_y, 0];
		rec_sl_holdang_ok = TRUE;
		wop_loadvel = wop_tgvel;
		wop_loadcar = wop_tgcar;
	}
	return TRUE;
};

// P1706: a plain `sl_load` (SaveLoc_Command): WarpOp_Step's gates and walk for the cursor's own row.
// FALSE: the stringcmd and its camera preview, as before.
float() WarpOp_LoadNow =
{
	local float blind, charged;

	wop_why = "the server has no fs_woploadnow";
	if (serverkey("fs_woploadnow") != "1")
		return FALSE;
	if (!WarpOp_Able())
		return FALSE;
	wop_why = "a save is waiting for its answer";
	if (Trail_RequestBusy() && !Trail_RequestOpSave())
		return FALSE;
	SaveLoc_Resync();
	wop_why = "a save-list command is unanswered";
	if (rec_sl_sent != getstatf(STAT_FS_SLACK))
		return FALSE;
	wop_why = "no saves";
	if (WarpOp_SaveSlot() < 0)
	if (getstatf(STAT_FS_SAVECOUNT) < 1 || getstatf(STAT_FS_SAVEINDEX) < 1)
		return FALSE;
	wop_why = "";
	blind = WarpOp_Row(WOP_LOADNOW) ? 0 : WOPB_BLIND;
	charged = WarpOp_Charge();
	if (!charged)
		blind = WOPB_REFUSED;
	if (!WarpOp_Queue(WOP_LOADNOW, wop_tgorg, wop_tgvel, [wop_tgang_x, wop_tgang_y, !blind], wop_tgang_z))
	{
		if (charged)
			wop_tok = wop_tok + 1;
		wop_why = "the op ring is full";
		return FALSE;
	}
	wop_blind[wop_slot] = blind;
	wop_clk[wop_slot] = blind ? -1 : wop_tgclk;         // P1754
	wop_idx[wop_slot] = blind ? -1 : wop_tgidx;         // P3081
	wop_car[wop_slot] = blind ? -1 : wop_tgcar;         // P2973
	wop_rwgo_on = FALSE;
	if (!blind)
	if (rec_sl_holding)
	{
		rec_sl_holdang = [wop_tgang_x, wop_tgang_y, 0];
		rec_sl_holdang_ok = TRUE;
		wop_loadvel = wop_tgvel;
		wop_loadcar = wop_tgcar;
	}
	if (blind == WOPB_BLIND)
		PE_Expect("a plain load sent blind (its row was not published yet)");
	return TRUE;
};

// Letting go of a predicted hold.  The speed is the held row's, once the server
// says which row that is (3-6 can move it while held).  FALSE: send sl_holdoff.
// The release's speed into wop_relv; TRUE when it is not known here and the release would go blind.
float() WarpOp_RelVel =
{
	local vector v;
	local float blind, i;

	v = wop_loadvel;
	blind = FALSE;
	wop_relcar = -1;
	// P1706: the rewind's op go: its armed release speed is the held row's (SV_SaveLocRelease's rec_sl_vel,
	// the same four-decimal row) until another load or step moves the hold.
	if (wop_rwgo_on)
	{
		wop_relv = wop_rwgo_vel;
		return FALSE;
	}
	// A refused load advances the cursor without retargeting the hold. Only
	// pending non-refused loads/steps may predict a new row; otherwise use the
	// actual held speed in the SAME snapshot, never the cursor or stale HOLDVEL.
	// P1384: a predicted load not yet acknowledged is still the hold, past WarpOp_Unanswered's
	// 1 s too: a 1 s lead-in let go at a round trip over 1 s otherwise went blind. Not after any
	// step in this hold, which may have moved it (an aged or refused one included).
	if (wop_loadpred && !rec_sl_heldstep && !WarpOp_LoadAnswered())
	{
		v = wop_loadvel;
		wop_relcar = wop_loadcar;
	}
	else if (WarpOp_Pending(WOPP_HOLDROW))
	{
		i = WarpOp_SaveSlot();
		if (i >= 0 && wop_svhold[i] && !wop_cap[i] && WarpOp_SaveSure(WOP_LOAD, i))
			v = wop_svvel[i];           // P3080: saved in this hold a moment ago, its command not predicted yet
		else
		{
			blind = !WarpOp_Row(WOP_LOAD);
			if (!blind)
			{
				v = wop_tgvel;
				wop_relcar = wop_tgcar;
			}
		}
	}
	else if (wop_c_ok)
	{
		blind = !(wop_x_ok && wop_x_held && wop_c_slack == getstatf(STAT_FS_SLACK));
		if (!blind)
		{
			v = wop_x_holdvel;
			wop_relcar = wop_t_ok ? wop_t_car[WOPCLK_ROWS] : -1;
		}
	}
	else if (getstatf(STAT_FS_HOLD))
		v = [getstatf(STAT_FS_HOLDVEL), getstatf(STAT_FS_HOLDVEL + 1), getstatf(STAT_FS_HOLDVEL + 2)];
	wop_relv = v;
	return (blind || WarpOp_Pending(WOPP_BLINDLOAD));   // Patch 759: that load's speed is not known here
};

float() WarpOp_Release =
{
	local float blind;

	if (!wop_seq)
		return FALSE;
	blind = WarpOp_RelVel();
	if (!WarpOp_Queue(WOP_RELEASE, '0 0 0', wop_relv, '0 0 0', 0))
		return FALSE;
	wop_car[wop_slot] = wop_relcar;
	wop_rwgo_on = FALSE;            // P1706
	wop_holdnc = -1;
	if (blind)
		wop_blind[wop_slot] = WOPB_BLIND;
	wop_relseq = -1;
	wop_relat = 0;
	return TRUE;
};

// P1544: SaveLoc_LeadDone. A release on a command would go blind now (the cursor strings that carry the
// held row trail the numeric answer a packet): the view would stay parked a round trip, then snap.
float() WarpOp_RelBlind =
{
	if (!wop_seq)
		return FALSE;
	return WarpOp_RelVel();
};

// P1544: Watch_OpenIn sent sl_holdoff; a queued release would be carried after the replay, over its pin.
void() WarpOp_DropRelease =
{
	local float i;
	if (!wop_seq)
		return;
	// A load still queued could be carried after the sl_holdoff (the open fails, or closes at once):
	// keep its release behind it (review round 3).
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_seq[i] == -1 && wop_op[i] == WOP_LOAD)
			return;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_seq[i] == -1 && wop_op[i] == WOP_RELEASE)
			wop_seq[i] = 0;
	wop_relseq = wop_relat = 0;
};

// A clean return discards queued actions as well as the accumulated usercmd.
// The existing warp/save client queues are connection-global, so clean return
// currently refuses split-screen rather than cancel another seat's actions.
// No localcmd/release fallback here: the server owns authoritative teardown.
void() WarpOp_PracticeReturnCancel =
{
	local float i;
	if (wop_seq)
		for (i = 0; i < WOP_RING; i = i + 1)
			wop_seq[i] = 0;
	wop_latest = 0;
	wop_qn = wop_loadseq = wop_loadackat = wop_relseq = wop_relat = 0;
	wop_resetq = wop_resetseq = wop_resetat = 0;
	wop_rellast = wop_loadlast = 0;
	wop_heldmode = 0;
	wop_loadvel = '0 0 0';
	wop_loadcar = -1;
	if (rec_sl_holdkey)
	{
		rec_sl_refkey = rec_sl_holdkey; // swallow old hold repeats until key-up
		rec_sl_refseen = cltime;
	}
	rec_sl_holding = rec_sl_holdkey = rec_sl_holdrep = rec_sl_holdseen = 0;
	rec_sl_holdang_ok = rec_sl_wophold = rec_sl_pv_on = rec_sl_upwait = rec_sl_pred = 0;   // P1227 review 1
	rec_sl_leadans = rec_sl_leadhad = 0;    // P1384
	rec_sl_holdack = rec_sl_holdackat = 0;
	Trail_RequestReset();          // do not dispatch an old deferred save/load
};

// WOP ACK means dispatched, not reset success; a lost/nondecoded reset has no ACK.
// Wait past its command and let the coherent hold snapshot and numeric stat settle.
void() WarpOp_ResetReleaseFrame =
{
	local float held;
	if (!wop_resetq || wop_resetseq < 0)
		return;
	// A go may create a newer hold before its split load event arrives. Keep
	// recovery on refusal, but never release while that handoff is unresolved.
	if (Rewind_Waiting())
	{
		wop_resetat = 0;
		return;
	}
	if (servercommandframe <= wop_resetseq)
	{
		wop_resetat = 0;
		return;
	}
	held = getstatf(STAT_FS_HOLD) ? 1 : 0;
	if (wop_x_ok)
	if (held != wop_x_held)
	{
		wop_resetat = 0;
		return;
	}
	if (!wop_resetat || held != wop_resetheld || cltime < wop_resetat)
	{
		wop_resetat = cltime;
		wop_resetheld = held;
		return;
	}
	if (cltime - wop_resetat <= 0.3)
		return;
	// Free stats without this reset's ACK can still precede an older load.
	// A delayed holdoff is safe now; a newer load cancels this obligation.
	if (held || WarpOp_Ack() < wop_resetseq)
		SaveLoc_Cmd("sl_holdoff");
	wop_resetq = wop_resetseq = wop_resetat = 0;
};

/*
  The release's backstop, once its command is acknowledged and the server still
  holds (the command lost to 3+ dropped packets, or trimmed to kind 0).  Not sent
  with the release: a reliable stringcmd runs before its packet's moves, so on a
  fast tap it landed ahead of the load's command and released nothing.
*/
void() WarpOp_Frame =
{
	local float i, j, op;

	if (numclientseats == 1 && LT_StatsAreMine() && getstatf(STAT_FS_TSRETURN) > 0)
	{
		WarpOp_PracticeReturnCancel(); // before the independent stringcmd expiry
		return;
	}

	// An op no command has carried in 0.25 s (CSQC_Input_Frame returning early
	// under a replay, spectate, rewind or ghost): send the old command, or for a
	// release nothing a rewind could be holding by now.  Oldest first.
	if (wop_seq)
		while (TRUE)
		{
			j = -1;
			for (i = 0; i < WOP_RING; i = i + 1)
				if (wop_seq[i] == -1)
				if (cltime - wop_qt[i] > 0.25 || cltime < wop_qt[i])
				{
					if (j < 0)
						j = i;
					else if (wop_q[i] < wop_q[j])
						j = i;
				}
			if (j < 0)
				break;
			{
				op = wop_op[j];
				if (wop_resetq && wop_q[j] == wop_resetq)
				{
					// The reliable expiry fallback may also refuse. Older input must
					// finish before a holdoff can safely follow that fallback.
					wop_resetseq = clientcommandframe;
					wop_resetat = 0;
				}
				wop_seq[j] = 0;
				PE_Expect("a reset sent unpredicted");     // P1238
				if (op != WOP_SAVE && op != WOP_LOAD && op != WOP_RELEASE)
					wop_strat = cltime;
				if (op == WOP_RESET)
					localcmd("cmd zone_reset\n");
				else if (op == WOP_SPAWN)
					localcmd("cmd zone_restart\n");
				else if (op >= WOP_BONUS1)
					localcmd(sprintf("cmd say \"!b %g\"\n", op - WOP_BONUS1 + 1));
				else if (op >= WOP_STAGE1)
					localcmd(sprintf("cmd say \"!s %g\"\n", op - WOP_STAGE1 + 1));
				// A step is dropped: the replay, rewind or spectate that stopped the
				// commands is a state its load would end.
				else if (op == WOP_LOAD && rec_sl_wophold)
				{
					rec_sl_wophold = FALSE;
					SaveLoc_Release();
				}
				else if (op == WOP_RELEASE)
				{
					wop_relseq = 0;
					if (!rw_on)
						SaveLoc_Cmd("sl_holdoff");
				}
				else if (op == WOP_SAVE)
					WarpOp_SaveExpired();
				else if (op == WOP_NOCLIPON || op == WOP_NOCLIPOFF)
				{
					// P1706: the toggle, only when the server's movetype is not already what it asked for.
					// A crossing of the start can also have satisfied ON by
					// detaching. Don't undo it with a late string toggle.
					if (!getstatf(STAT_FS_GHOST) && (op == WOP_NOCLIPON) != (getstatf(STAT_FS_MOVETYPE) == MOVETYPE_NOCLIP))
						localcmd("cmd noclip\n");
				}
				else if (op == WOP_RWGO)
				{
					wop_rwgo_on = FALSE;
					Rewind_OpGoExpired();
				}
				else if (op == WOP_GHOSTON || op == WOP_GHOSTOFF)
					Ghost_OpExpired(op == WOP_GHOSTON);
			}
		}

	WarpOp_ResetReleaseFrame();
	WarpOp_SaveFrame();
	if (wop_relseq <= 0 || servercommandframe < wop_relseq)
		return;
	if (!getstatf(STAT_FS_HOLD))
	{
		// P3081: the hold's own stat can be lost in the same dropout: wait for the release's answer, a second at most.
		if (WarpOp_Ack() >= wop_relseq || cltime - wop_relcar_t > 1 || cltime < wop_relcar_t)
			wop_relseq = 0;
		return;
	}
	if (!wop_relat)
		wop_relat = cltime;
	if (cltime - wop_relat > 0.3)
	{
		wop_relseq = 0;
		SaveLoc_Cmd("sl_holdoff");
	}
};

// P1706: cl_trail.qc's load event -- the command of the predicted load it answers, else 0 (not one, sent
// blind, or not this answer: the newest load op must be acknowledged, and recent).
float() WarpOp_PredLoad =
{
	local float l;
	if (wop_predload <= 0 || servercommandframe < wop_predload || servercommandframe - wop_predload > 120)
		return 0;
	if (vlen(SaveEvent_Origin() - wop_predload_org) > 2)
		return 0;                   // another load's event (a server's, a typed one)
	l = wop_predload;
	wop_predload = -1;              // one event
	return l;
};

// P1706: SaveLoc_Cmd sent a load as a stringcmd: whatever event comes next is not an op's.
// P1920: nor is its snap a misprediction (surf_tensor2's 5768 and 11146 unit reports).
void() WarpOp_StringLoad =
{
	wop_predload = -1;
	wop_strload = clientcommandframe;
	PE_Expect("a load sent as a stringcmd");
};

// P1706: kept frame n follows a predicted release the stats in hand are older than (TF_FROZEN is stale).
float(float n) WarpOp_FrozenStale =
{
	return (wop_relpred > 0 && n > wop_relpred && servercommandframe < wop_relpred);
};

// The load's command has been acknowledged and no hold came: it was refused.
float() WarpOp_LoadRefused =
{
	if (wop_loadseq <= 0 || servercommandframe < wop_loadseq)
		return FALSE;
	if (!wop_loadackat)
		wop_loadackat = cltime;
	// P3081: not while the lost load waits to go again.
	return (!getstatf(STAT_FS_HOLD) && !wop_lost && !wop_lostwait && cltime - wop_loadackat > 0.3);
};

// P1384: SaveLoc_LoadKey, right after WarpOp_Load: TRUE when that load was predicted, whose travel
// then starts now from the row it predicted (wop_tgorg/tgang, still WarpOp_Row's answer).
float() WarpOp_LoadLead =
{
	if (!wop_loadpred)
		return FALSE;
	// P1547: behind a save not yet answered the cursor picture is the previous save's: the plain hold.
	if (!wop_loadsteps)
	if (WarpOp_SaveSlot() < 0)
		SaveLead_Press(wop_tgorg, wop_tgang);
	return TRUE;
};

float() WarpOp_LoadPredicted = { return wop_loadpred; };     // P1544: SaveLoc_FifoLoad

// P1582: an sl_load sent as a stringcmd (SaveLoc_Cmd); wop_why is the last WarpOp_Load refusal.
void() WarpOp_LoadNote = { PE_Note(strcat("load not on a command: ", wop_why)); };

// P1544: SaveLoc_Release of a stringcmd hold the server has answered (SaveLoc_StringHoldDone).
float() WarpOp_ReleaseString =
{
	if (!WarpOp_Able())
		return FALSE;
	wop_heldmode = WOP_PM_NONE;     // its movetype is the server's: walk, as SV_SaveLocRelease defaults
	if (wop_holdnc >= 0)
		wop_heldmode = wop_holdnc;  // P1706: ...unless a noclip op under the hold chose the mode it gives back
	return WarpOp_Release();
};

// P1384: a step not yet answered (SaveLead_Begin starts no travel under it).
float() WarpOp_StepPending = { return WarpOp_Pending(WOPP_STEP); };

// P1227: the load's command has reached the server and been answered (SaveLoc_LeadDone).
float() WarpOp_LoadAnswered =
{
	return (wop_loadseq > 0 && servercommandframe >= wop_loadseq);
};

// CSQC_Input_Frame: the oldest queued op rides this command.
void() WarpOp_InputFrame =
{
	local float i, best, bq, smooth;
	local vector a;

	smooth = FALSE;
	if (predinput_version >= 2241 && cvar("cl_noclipsmooth") != 0 && serverkeyfloat("pm_noclipsmooth") != 0)
		smooth = TRUE;
	if (smooth && wop_ncon_seq > servercommandframe && wop_ncon_seq <= clientcommandframe)
		input_buttons = input_buttons | WOP_BUTTON_NCSMOOTH;

	// Only where PM_NONE is a hold this module can release (sv_nqplayerphysics is not).
	predinput_held = (cvar("cl_warpop") && serverkey("fs_wop") == "1");
	wop_inputt = cltime;
	if (predinput_held)
	{
		WarpOp_Legs();
		WarpOp_Cur();               // P1238
	}
	if (!wop_seq)
		return;
	best = -1;
	bq = 0;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_seq[i] == -1)
		if (best < 0 || wop_q[i] < bq)
		{
			best = i;
			bq = wop_q[i];
		}
	if (best < 0)
		return;
	wop_seq[best] = clientcommandframe;
	wop_lookup[clientcommandframe & (WOP_LOOKUP - 1)] = best;
	wop_latest = max(wop_latest, clientcommandframe);
	if (wop_resetq && wop_q[best] == wop_resetq)
		wop_resetseq = clientcommandframe;
	input_impulse = wop_op[best];
	// Several commands can be sampled before the native mover sees the new mode.
	if (input_impulse == WOP_NOCLIPON)
	{
		wop_ncon_seq = clientcommandframe;
		if (smooth)
			input_buttons = input_buttons | WOP_BUTTON_NCSMOOTH;
	}
	else if (input_impulse == WOP_NOCLIPOFF)
		wop_ncon_seq = 0;
	a = wop_ang[best];
	if (a_z)
	{
		a_z = 0;
		input_angles = a;
		setproperty(VF_CL_VIEWANGLES, a);
	}
	if (wop_op[best] == WOP_LOAD)
		wop_loadseq = wop_loadlast = clientcommandframe;
	if (wop_op[best] == WOP_RELEASE)
	{
		wop_relseq = wop_rellast = clientcommandframe;
		wop_relcar_t = cltime;
	}
	if (wop_op[best] == WOP_NOCLIPON || wop_op[best] == WOP_NOCLIPOFF)
		wop_ncat = cltime;
	if (wop_op[best] == WOP_RWGO)
	{
		wop_loadlast = clientcommandframe;     // P1238's stale-hold guard: this hold's load
		Rewind_OpGoCarried(clientcommandframe);
	}
	// P1706: cl_trail.qc keeps the frames after a predicted load and release (WarpOp_PredLoad/FrozenStale).
	if (wop_op[best] == WOP_LOAD || wop_op[best] == WOP_LOADNOW || wop_op[best] == WOP_RWGO ||
	    (wop_op[best] >= WOP_NEXT && wop_op[best] <= WOP_LAST))
	{
		wop_predload = wop_blind[best] ? -1 : clientcommandframe;
		wop_predload_org = wop_org[best];
	}
	if (wop_op[best] == WOP_RELEASE)
		wop_relpred = wop_blind[best] ? 0 : clientcommandframe;
	if (wop_op[best] == WOP_GHOSTON || wop_op[best] == WOP_GHOSTOFF)
		Ghost_OpCarried(clientcommandframe);
	if (wop_op[best] == WOP_SAVE)
	{
		Trail_OpSaveCarried(clientcommandframe);
		wop_saveseq = clientcommandframe;
		wop_saveat = 0;
		// The commands in flight now, a round trip before any outage could stretch it (the
		// scoreboard ping is only as fresh as its last `pings` request).
		wop_savelag = (clientcommandframe - servercommandframe) / max(cvar("cl_netfps"), 10);
	}
	dprint(sprintf("warpop: %g on command %g%s\n", wop_op[best], clientcommandframe,
	               wop_blind[best] ? " blind" : ""));
	// P1238: blind, and the cursor stats the prediction read (they can arrive in different packets).
	PE_Note(sprintf("warpop %g on command %g%s ack %g save %g of %g", wop_op[best], clientcommandframe,
	                wop_blind[best] ? " blind" : "", WarpOp_Ack(), WarpOp_Idx(), WarpOp_Cnt()));
	if (wop_blind[best])
		PE_Expect("a warp op sent blind (its destination was not published yet)");
};

// The server's body for op `op` (ring slot i), at the first piece of its command.
// P1547: state.txt's %.4f (SV_SaveWriteState). Not exact: the replay starts from the snapshot's 1/8 u/s
// speed, and the server clamps to maxvelocity before PlayerPreThink, so a release can differ by < 1 u/s.
vector(vector v) WarpOp_Round4 = { return stov(sprintf("'%.4f %.4f %.4f'", v_x, v_y, v_z)); };

void(float op, float i) WarpOp_Apply =
{
	if (op == WOP_SAVE)
	{
		// P1547: SV_SaveWriteState's row at this command's PlayerPreThink, from replays of it unacked
		// (an older baseline's replay follows another frame's last move). The first command a replay
		// runs starts from the server's snapshot, whose duck is its flags stat; any later one from the
		// move before it, which must be one of the two hulls.
		if (wop_cap[i] && wop_seq[i] <= servercommandframe)
			return;
		wop_org[i] = WarpOp_Round4(predinput_origin);
		wop_vel[i] = (wop_svhold[i] && predinput_pmtype == WOP_PM_NONE) ? wop_svvel[i] : WarpOp_Round4(predinput_velocity);
		wop_car[i] = (predinput_version >= 2973) ? predinput_carry : -1;
		if (wop_seq[i] == servercommandframe + 1)
			wop_duck[i] = ((getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED) != 0);
		else
			wop_duck[i] = wop_pmduck;
		wop_cap[i] = (wop_duck[i] >= 0);
		return;
	}
	// P2299: every op that moves the body, blind ones too: the lobby's name after it is not known here.
	// A refused one (WOPB_REFUSED: SV_SaveLocRate's empty bucket) moves nothing on the lobby either.
	if ((op >= WOP_RESET && op <= WOP_TOP && op != WOP_RELEASE) || op == WOP_RWGO || op == WOP_LOADNOW)
	if (wop_blind[i] != WOPB_REFUSED)
	{
		tg_route_wseq = wop_seq[i];
		tg_route_wblind = (wop_blind[i] == WOPB_BLIND);
		tg_route_wclean = wop_clean[i];
	}
	if (wop_blind[i])
		return;
	if (op == WOP_NCUP || op == WOP_NCDOWN)
		return;                     // P2227: no body change; Noclip_PredMove rescales the moves after it
	if (op == WOP_NOCLIPON || op == WOP_NOCLIPOFF)
	{
		// P1706: SV_NoclipSet -- the movetype alone; origin, speed, ground and hull carry on. Under a
		// save-lock hold (PM_NONE) the body stays held and the switch is what its release gives back.
		if (predinput_pmtype == WOP_PM_NONE)
		{
			wop_heldmode = wop_holdnc = (op == WOP_NOCLIPON) ? WOP_PM_SPECTATOR : WOP_PM_NORMAL;
			return;
		}
		predinput_apply = predinput_apply | WOP_MODE;
		predinput_pmtype = (op == WOP_NOCLIPON) ? WOP_PM_SPECTATOR : WOP_PM_NORMAL;
		return;
	}
	if (op == WOP_RESET || op == WOP_SPAWN || op >= WOP_STAGE1)
	{
		// SV_ZoneMoveAt: origin, speed zero, carrier cleared, ground and duck kept.
		predinput_apply = WOP_BODY | WOP_CLEARCARRIER;
		predinput_origin = wop_org[i];
		predinput_velocity = '0 0 0';
		if (predinput_pmtype == WOP_PM_NONE)
		{
			predinput_apply = predinput_apply | WOP_MODE;
			predinput_pmtype = WOP_PM_NORMAL;
		}
	}
	else if (op == WOP_RWGO)
	{
		// P1706: SV_SaveLocGo -- the pin lets go, the armed row is loaded and held: its origin and duck,
		// still, off the ground, carrier cleared, MOVETYPE_NONE; the release gives back walking (the pin's
		// mode, which P682's builder requires to be walking).
		predinput_apply = WOP_BODY | WOP_MODE | WOP_DUCK | WOP_CLEARCARRIER;
		predinput_origin = wop_org[i];
		predinput_velocity = '0 0 0';
		predinput_onground = 0;
		wop_heldmode = WOP_PM_NORMAL;
		predinput_pmtype = WOP_PM_NONE;
		predinput_forceduck = wop_duck[i] ? 2 : 1;
	}
	else if (op == WOP_LOAD)
	{
		// SV_SaveLocPlace + SV_SaveLocHold: the save's origin and duck, off the
		// ground, carrier cleared, held still (MOVETYPE_NONE).
		predinput_apply = WOP_BODY | WOP_MODE | WOP_DUCK | WOP_CLEARCARRIER;
		predinput_origin = wop_org[i];
		predinput_velocity = '0 0 0';
		predinput_onground = 0;
		// SV_SaveLocHold's rec_sl_holdmove; P1706: a load under a hold keeps the hold's (an already-held
		// SV_SaveLocHold returns at once), so a noclip asked for under it survives.
		if (predinput_pmtype != WOP_PM_NONE)
			wop_heldmode = predinput_pmtype;
		predinput_pmtype = WOP_PM_NONE;
		predinput_forceduck = wop_duck[i] ? 2 : 1;
	}
	else if ((op >= WOP_NEXT && op <= WOP_LAST) || op == WOP_LOADNOW)
	{
		// SV_SaveLocLoad: the row's origin, speed and duck, off the ground,
		// carrier cleared; a hold stays held at speed zero.  P1706: WOP_LOADNOW, the cursor's row.
		predinput_apply = WOP_BODY | WOP_DUCK | WOP_CLEARCARRIER;
		predinput_origin = wop_org[i];
		predinput_velocity = (predinput_pmtype == WOP_PM_NONE) ? '0 0 0' : wop_vel[i];
		predinput_onground = 0;
		predinput_forceduck = wop_duck[i] ? 2 : 1;
	}
	else if (op == WOP_RELEASE)
	{
		if (predinput_pmtype != WOP_PM_NONE)
			return;                     // nothing held on this replay
		// SV_SaveLocRelease; SV_SaveLocHoldFrame cleared the carrier every packet.
		predinput_apply = WOP_BODY | WOP_MODE | WOP_CLEARCARRIER;
		predinput_velocity = wop_vel[i];
		predinput_pmtype = (wop_heldmode == WOP_PM_NONE) ? WOP_PM_NORMAL : wop_heldmode;
	}
	// P2973: a save's native snapshot puts back its unfinished tick too; without it the first command after a
	// release at low fps ran a tick more or fewer than the server's (3 reports, 40 units on surf_kitsune).
	if (wop_car[i] >= 0 && predinput_version >= 2973)
	if (predinput_apply & WOP_BODY)
	{
		predinput_apply = predinput_apply | WOP_CARRY;
		predinput_carry = wop_car[i];
	}
};

/*
  P3081: an op rides one command, which three packets carry. With all three lost the server runs the command before
  it again in its place, and the load, step, reset or release never happened: the body went back to where the
  server had it, and only the next press helped (a release: sl_holdoff 0.3 s later).

  WarpOp_Lost looks at the start of a replay from the server's snapshot after command a. An op is settled once
  STAT_FS_WOPACK names it, or the body is where the newest op up to a puts it. Else that stat was lost as well and the
  ops ran, some of them or none:
    - the body went on as if none was pressed: none ran. All go again, in order, three commands on (a snapshot can be
      a command or two behind its number, P1899).
    - held with its release run, or not held by its load: that one goes again. Twice does no harm.
    - a newer op ran and the list's cursor is short by a step: that step was lost.
    - else wait for the answer to a command sent from now on: the server sends lost stats again before it. Another
      gap starts the wait again, and a step (twice is a save too far) waits twice, as that answer can be lost or full.
      The stat changing in a snapshot past them is as good: it was written then.
      What is newer than the stat then was lost; what is older is left as it is.
  Until they are carried the replay starts from them, so nothing is drawn where the server still has the body.
  A lost save is not sent again (it would be at another place), nor what was pressed on it. Three times at most.
*/
#define WOP_LOSTWAIT 3
float  wop_again;                       // some sent again may not be on a command yet
float  wop_ackpmt, wop_lostcmd;         // the snapshot's movetype (with wop_ackorg), and the replay's first command
vector wop_ackvel;
float  wop_ba, wop_bpmt;                // the last snapshot with nothing unsettled
float  wop_acknum, wop_ackat;           // STAT_FS_WOPACK, and the snapshot it last changed in
float  wop_fresh, wop_freshn, wop_freshlast, wop_seena; // from which command's answer on the stat is sure
vector wop_borg, wop_bvel;

float(float op) WarpOp_Moves = { return (op == WOP_LOADNOW || (op >= WOP_RESET && op <= WOP_TOP && op != WOP_RELEASE)); };

// The ring op pressed next after q, -1 none.
float(float q) WarpOp_After =
{
	local float i, n, nq;
	n = -1;
	nq = 0;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_seq[i] && wop_q[i] > q)
		if (!nq || wop_q[i] < nq)
		{
			n = i;
			nq = wop_q[i];
		}
	return n;
};

// Op f, pressed after the lost op and not lost: 0 the lost one is no longer wanted, 1 f changes nothing, 2 f moves the
// body and the lost op still counts (sent after f, both end in the same place: n steps and a load in any order).
float(float op, float f) WarpOp_LostAfter =
{
	local float move;
	if (f == WOP_RELEASE)
		return 1;
	move = (f == WOP_LOADNOW || (f >= WOP_NEXT && f <= WOP_LAST));
	if (op == WOP_RELEASE)
		return move ? 2 : (f == WOP_SAVE);      // a load holds again, a reset lets go
	if (op == WOP_LOAD)
		return move ? 2 : 0;
	if (op == WOP_NEXT || op == WOP_PREV)
		return (f == WOP_LOAD || f == WOP_LOADNOW || f == WOP_NEXT || f == WOP_PREV) ? 2 : 0;
	if (op == WOP_FIRST || op == WOP_LAST)
		return (f == WOP_LOAD || f == WOP_LOADNOW) ? 2 : 0;
	return 0;
};

// A command's length, near enough: not a hitch's.
float() WarpOp_CmdTime = { return bound(0.015, frametime, 0.034); };

// How far from op i's place the body can be after command a, had it run.
float(float i, float a) WarpOp_LostReach =
{
	return 16 + max(0, a - wop_seq[i] + 1) * WarpOp_CmdTime() * (vlen(wop_vel[i]) + 400);
};

// The snapshot has the body where op i, the last to move it, would: near its place, or where this client had it after
// the same command (a map teleport right behind the op moved both), in a replay from before the op: a later one began
// where the server had the body without it.
float(float i, float a) WarpOp_LostAt =
{
	local float h;
	h = a & (WOP_PMR - 1);
	if (wop_pmr_seq[h] == a && wop_pmr_base[h] < wop_seq[i])
	{
		if (vlen(wop_ackorg - wop_pmr_org[h]) < 32)
			return TRUE;
		if (a >= wop_seq[i] + WOP_LOSTWAIT)
			wop_missseq = wop_seq[i];
	}
	if (wop_missseq == wop_seq[i])
		return FALSE;                       // passing its place later proves nothing: the stat decides
	// Not further than this after a long gap: the stat decides then.
	return (vlen(wop_ackorg - wop_org[i]) < ((wop_ackpmt == WOP_PM_NONE) ? 8 : min(128, WarpOp_LostReach(i, a))));
};

// Every op up to command a is settled.
void(float a) WarpOp_LostDone =
{
	local float i;
	for (i = 0; i < WOP_RING; i = i + 1)
	{
		if (wop_seq[i] > 0 && wop_seq[i] <= a)
			wop_ok[i] = TRUE;
		wop_gone[i] = FALSE;
	}
	wop_lost = wop_fresh = 0;
};

// The ops marked wop_gone, queued again in order.
void(float a) WarpOp_LostAgain =
{
	local float i, c, m, n, op, q, q0, q1, t, up, duck, clk, car, idx, blind, clean;
	local vector org, vel, ang;

	q = q0 = 0;
	q1 = wop_qn;
	while (TRUE)
	{
		c = WarpOp_After(q);
		if (c < 0)
			break;
		q = wop_q[c];
		if (q > q1)
			break;
		if (!wop_gone[c])
			continue;
		op = wop_op[c];
		if (op == WOP_SAVE)
			break;                      // the rest was pressed on that save
		t = wop_try[c] + 1;
		n = (t <= 3);
		up = FALSE;
		m = c;                          // the last op to move the body: where this one ends up too
		for (i = 0; i < WOP_RING; i = i + 1)
			if (n && wop_seq[i] && !wop_gone[i] && wop_q[i] > q && wop_q[i] <= q1 && wop_blind[i] != WOPB_REFUSED)
			{
				n = WarpOp_LostAfter(op, wop_op[i]);
				if (n == 2 && wop_blind[i])
					n = 0;
				if (wop_op[i] == WOP_RELEASE)
					up = TRUE;
				if (n == 2 && (m == c || wop_q[i] > wop_q[m]))
					m = i;
			}
		wop_gone[c] = FALSE;
		wop_ok[c] = TRUE;
		if (!n)
			continue;
		if (op == WOP_LOAD)
		{
			if (up)
				op = (serverkey("fs_woploadnow") == "1") ? WOP_LOADNOW : 0;     // the key is up: with its speed
			else if (!rec_sl_holding)
			{
				for (i = 0; i < WOP_RING; i = i + 1)
					if (wop_gone[i] && wop_op[i] == WOP_RELEASE && wop_q[i] > q)
						up = TRUE;              // its release goes again behind it
				if (!up)
					op = 0;
			}
			if (!op)
				continue;
		}
		org = wop_org[m];
		vel = wop_vel[m];
		ang = wop_ang[m];
		duck = wop_duck[m];
		clk = wop_clk[m];
		car = wop_car[m];
		idx = wop_idx[m];
		blind = wop_blind[m];
		clean = wop_clean[m];
		wop_seq[c] = 0;
		if (!WarpOp_Queue(op, org, vel, ang, duck))
			continue;
		i = wop_slot;
		wop_clk[i] = clk;
		wop_car[i] = car;
		wop_idx[i] = idx;
		wop_blind[i] = blind;           // its place was not known: the server's answer moves the body
		wop_try[i] = t;
		wop_clean[i] = clean;           // P3084
		wop_again = TRUE;
		if (!q0)
			q0 = q;
		if (op == WOP_LOAD)
		{
			wop_loadseq = -1;
			wop_loadackat = 0;
			wop_relseq = wop_relat = 0;     // as WarpOp_Load: the hold after it is its own
		}
		else if (op == WOP_RELEASE)
		{
			wop_relseq = -1;
			wop_relat = 0;
		}
		else if (wop_resetq && wop_resetq == q)
		{
			wop_resetq = wop_q[i];
			wop_resetseq = -1;
			wop_resetat = 0;
		}
		PE_Expect("a warp op lost with its packets, sent again");
	}
	// The ones still on their way land without these first: not where they were meant to.
	for (i = 0; i < WOP_RING; i = i + 1)
		if (q0 && wop_q[i] > q0 && wop_q[i] <= q1)
			wop_ok[i] = TRUE;
	WarpOp_LostDone(a);
};

// Unsettled steps the server is past: 1 they were lost (marked wop_gone), 0 not or not known, -1 the cursor after op r,
// which ran, is not in yet. The cursor string names the op it follows, and is short by exactly those steps.
float(float r, float a) WarpOp_LostSteps =
{
	local float i, k, d, m, mq, far;

	k = d = far = mq = 0;
	m = -1;
	if (!wop_c_ok)
		return 0;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_seq[i] > 0 && wop_seq[i] <= a && !wop_ok[i] && wop_blind[i] != WOPB_REFUSED)
		if (wop_op[i] >= WOP_NEXT && wop_op[i] <= WOP_LAST)
		{
			k = k + 1;
			if (r >= 0)
			if (wop_q[i] < wop_q[r])
				far = TRUE;
		}
	if (!k)
		return 0;
	if (far)
	if (wop_c_ack < wop_seq[r] || wop_c_ack > a)
		return -1;
	if (wop_c_ack > a)
		return 0;
	k = far = 0;
	for (i = 0; i < WOP_RING; i = i + 1)        // the last op that should have moved the cursor by then
		if (wop_seq[i] > 0 && wop_seq[i] <= wop_c_ack && wop_q[i] > mq && wop_blind[i] != WOPB_REFUSED)
		if (wop_op[i] == WOP_SAVE || WarpOp_Moves(wop_op[i]))
		{
			m = i;
			mq = wop_q[i];
		}
	if (m < 0)
		return 0;
	for (i = 0; i < WOP_RING; i = i + 1)
	{
		if (wop_seq[i] <= 0 || wop_ok[i] || wop_q[i] > mq || wop_blind[i] == WOPB_REFUSED)
			continue;
		if (wop_op[i] < WOP_NEXT || wop_op[i] > WOP_LAST)
			continue;
		k = k + 1;
		if (wop_op[i] == WOP_NEXT)
			d = d + 1;
		else if (wop_op[i] == WOP_PREV)
			d = d - 1;
		else
			far = TRUE;
	}
	// Past the end of the list: a delete came between.
	if (!k || wop_idx[m] < 1 || wop_idx[m] > wop_c_cnt || wop_idx[m] == wop_c_idx)
		return 0;
	d = wop_idx[m] - wop_c_idx - d;
	if (far ? (k > 1) : (d != 0 && fabs(d) != wop_c_cnt))
		return 0;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_seq[i] > 0 && wop_blind[i] != WOPB_REFUSED && !wop_ok[i] && wop_q[i] <= mq)
		if (wop_op[i] >= WOP_NEXT && wop_op[i] <= WOP_LAST)
			wop_gone[i] = TRUE;
	return 1;
};

void(float a) WarpOp_Lost =
{
	local float i, m, h, r, mq, hq, rq, op, ack, any, save, blind, last, fit, n, k, quiet, alone;
	local float dt, off;

	wop_lost = wop_lostwait = FALSE;
	if (!wop_seq || !predinput_held)
		return;
	n = getstatf(STAT_FS_WOPACK);
	if (n != wop_acknum)
	{
		wop_acknum = n;
		// Sent with this snapshot: nothing up to it is missing from it. After a gap it can be any of several read at once.
		wop_ackat = (a > wop_seena + 4) ? max(wop_seena + 1, n) : a;
	}
	n = (a > wop_seena + 4);                // a gap
	wop_seena = a;
	if (n)
		wop_fresh = 0;
	ack = max(getstatf(STAT_FS_WOPACK), WarpOp_Ack());
	m = h = r = -1;                         // the newest op to move the body, to hold it or let it go, and to move it for sure
	mq = hq = rq = any = save = blind = last = k = 0;
	for (i = 0; i < WOP_RING; i = i + 1)
	{
		wop_gone[i] = FALSE;
		if (wop_seq[i] <= 0 || wop_seq[i] > a || wop_blind[i] == WOPB_REFUSED)
			continue;
		op = wop_op[i];
		if (wop_seq[i] == ack || cltime - wop_qt[i] > 1.5 || cltime < wop_qt[i])
			wop_ok[i] = TRUE;
		if (WarpOp_Moves(op))
		if (wop_q[i] > mq)
		{
			m = i;
			mq = wop_q[i];
		}
		if (WarpOp_Moves(op) && wop_ok[i])
		if (wop_q[i] > rq)
		{
			r = i;
			rq = wop_q[i];
		}
		if (op >= WOP_RESET && op <= WOP_TOP && (op < WOP_NEXT || op > WOP_LAST))
		if (wop_q[i] > hq)
		{
			h = i;
			hq = wop_q[i];
		}
		if (wop_ok[i])
			continue;
		if (op == WOP_SAVE)
			save = TRUE;
		else if (op == WOP_RELEASE || WarpOp_Moves(op))
		{
			any = TRUE;
			last = max(last, wop_seq[i]);
			if (wop_blind[i])
				blind = TRUE;
		}
	}
	// A newer one that ran settles the older ones, but for a step: the cursor tells.
	n = 0;
	if (any)
	{
		n = WarpOp_LostSteps(r, a);
		if (n < 0)
		{
			wop_lostwait = TRUE;
			return;
		}
		any = FALSE;
		for (i = 0; i < WOP_RING; i = i + 1)
			if (wop_seq[i] > 0 && wop_seq[i] <= a && !wop_ok[i] && wop_blind[i] != WOPB_REFUSED)
			if (wop_op[i] == WOP_RELEASE || WarpOp_Moves(wop_op[i]))
			{
				if (wop_op[i] != WOP_RELEASE && wop_q[i] < rq && !wop_gone[i])
				{
					wop_ok[i] = TRUE;
					continue;
				}
				any = TRUE;
				if (wop_op[i] != WOP_RELEASE)
					k = k + 1;
				if (wop_op[i] != WOP_RELEASE && !wop_gone[i])
					n = 0;              // another is still open: together, below
			}
	}
	if (n)
	{
		if (h >= 0)
		if (wop_op[h] == WOP_RELEASE && !wop_ok[h] && wop_ackpmt == WOP_PM_NONE)
		{
			if (a < wop_seq[h] + WOP_LOSTWAIT)
				return;
			wop_gone[h] = TRUE;             // and its release
		}
		SaveLoc_Resync();
		if (!WarpOp_Able() || getstatf(STAT_FS_SPEC) || rec_sl_sent != getstatf(STAT_FS_SLACK))
			WarpOp_LostDone(a);
		else
			WarpOp_LostAgain(a);
		return;
	}
	if (!any)
	{
		wop_ba = a;
		wop_borg = wop_ackorg;
		wop_bvel = wop_ackvel;
		wop_bpmt = wop_ackpmt;
		wop_fresh = 0;
		return;
	}
	if (blind || getstatf(STAT_FS_SPEC))
	{
		WarpOp_LostDone(a);                 // where it should be is not known
		return;
	}
	// As if none was pressed: on from the last settled snapshot. One op alone: far nearer to that than to where this
	// client had the body with it.
	dt = (a - wop_ba) * WarpOp_CmdTime();
	off = vlen(wop_ackorg - wop_borg - wop_bvel * dt);
	quiet = (!save && (wop_bpmt == WOP_PM_NONE) == (wop_ackpmt == WOP_PM_NONE) && dt >= 0 && dt < 0.5);
	if (off > ((wop_bpmt == WOP_PM_NONE) ? 1 : 16 + (0.35 * vlen(wop_bvel) + 600 * dt) * dt))
		quiet = FALSE;
	i = a & (WOP_PMR - 1);
	alone = FALSE;
	if (quiet && k == 1 && m >= 0)
	{
		if (wop_pmr_seq[i] == a && wop_pmr_base[i] < wop_seq[m] && vlen(wop_ackorg - wop_pmr_org[i]) >= 32 + 3 * off)
		if (a >= wop_seq[m] + WOP_LOSTWAIT)
			wop_aloneseq = wop_seq[m];  // later snapshots have no replay with it to compare
		alone = (wop_aloneseq == wop_seq[m]);
	}
	fit = TRUE;
	if (m >= 0)
	if (!wop_ok[m])
		fit = (!alone && WarpOp_LostAt(m, a));
	n = FALSE;                              // held against the newest load, release or reset
	if (h >= 0)
	if (!wop_ok[h])
		n = ((wop_op[h] == WOP_LOAD) != (wop_ackpmt == WOP_PM_NONE));
	if (fit && !n)
	{
		WarpOp_LostDone(a);
		return;
	}
	wop_lost = TRUE;
	if (!wop_fresh || last > wop_freshlast)
	{
		wop_fresh = clientcommandframe + 1;
		wop_freshn = FALSE;
		PE_Expect("a warp op's answer lost with its packets");
	}
	wop_freshlast = last;
	if (a < last + WOP_LOSTWAIT)
		return;
	if (!WarpOp_Able())
	{
		WarpOp_LostDone(a);                 // a replay, a rewind: no command would carry it
		return;
	}
	SaveLoc_Resync();
	if (rec_sl_sent != getstatf(STAT_FS_SLACK))
	{
		if (a >= wop_fresh)
			WarpOp_LostDone(a);         // a list command in flight: the cursor may move first
		return;
	}
	if (fit)
	{
		wop_gone[h] = TRUE;
		WarpOp_LostAgain(a);
		return;
	}
	if (!alone)                             // several, or not sure: out of reach of every place they lead to
		for (i = 0; i < WOP_RING; i = i + 1)
			if (wop_seq[i] > 0 && wop_seq[i] <= a && !wop_ok[i] && WarpOp_Moves(wop_op[i]) && wop_blind[i] != WOPB_REFUSED)
			if (vlen(wop_ackorg - wop_org[i]) < 32 + WarpOp_LostReach(i, a))
				quiet = FALSE;
	if (!quiet && ack > a)
		return;                             // a newer op's answer came first: the cursor after it tells (above)
	if (!quiet)
	if (last + WOP_LOSTWAIT > wop_ackat)
	{
		if (a < wop_fresh)
			return;
		if (!wop_freshn)
			for (i = 0; i < WOP_RING; i = i + 1)
				if (wop_seq[i] > ack && wop_seq[i] <= a && !wop_ok[i] && wop_op[i] >= WOP_NEXT && wop_op[i] <= WOP_LAST)
				{
					wop_freshn = TRUE;
					wop_fresh = clientcommandframe + 1;
					return;
				}
	}
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_seq[i] > 0 && wop_seq[i] <= a && !wop_ok[i] && wop_blind[i] != WOPB_REFUSED && (quiet || wop_seq[i] > ack))
		if (wop_op[i] == WOP_SAVE || wop_op[i] == WOP_RELEASE || WarpOp_Moves(wop_op[i]))
			wop_gone[i] = TRUE;
	WarpOp_LostAgain(a);
};

// Before the replay's first command: what the server is without.
void(float a) WarpOp_LostApply =
{
	local float i, f, q;
	if (!wop_lost && !wop_again)
		return;
	wop_again = FALSE;
	q = 0;
	while (TRUE)
	{
		i = WarpOp_After(q);
		if (i < 0)
			return;
		q = wop_q[i];
		if (wop_try[i] && wop_seq[i] == -1)
			wop_again = TRUE;
		if ((wop_try[i] && wop_seq[i] == -1) || (wop_lost && wop_seq[i] > 0 && wop_seq[i] <= a && !wop_ok[i]))
		if (!wop_blind[i])
		if (wop_op[i] == WOP_RELEASE || WarpOp_Moves(wop_op[i]))
		{
			f = predinput_apply;
			WarpOp_Apply(wop_op[i], i);
			predinput_apply = predinput_apply | f;
		}
	}
};

void(float ack) PE_AckSnap;             // P1403, cl_prederr.qc
void(float seq, float seconds, float offset) RL_PreMove;     // cl_rocket.qc
float pe_pm_seq, pe_pm_off;             // P1403: the last replayed command and piece, for the chain start

// Every replay of every unacknowledged command.
void(float seat, float seq, float seconds, float offset) CSQC_PredictPlayerPreMove =
{
	local float i, h, k;

	wop_premove_t = cltime;
	// P1403: a chain starts where the command goes back (TG_ChainStart's test); its base is the snapshot it
	// replays from, so predinput_* is that state (servercommandframe can already name a newer one, review).
	if (!seat)
	{
		if (seq < pe_pm_seq || (seq == pe_pm_seq && offset <= pe_pm_off))
		{
			PE_AckSnap(seq - 1);
			wop_ackorg = predinput_origin;      // P1555: the acknowledged origin (WarpOp_DestMayFlip)
			wop_ackvel = predinput_velocity;
			wop_ackpmt = predinput_pmtype;
			Noclip_AckCheck(seq - 1);           // P3085
			WarpOp_Lost(seq - 1);               // P3081
			wop_lostcmd = seq;
		}
		else if (offset == 0)
		{
			h = (seq - 1) & (WOP_PMR - 1);      // P1899: this client's body after seq - 1
			wop_pmr_seq[h] = seq - 1;
			wop_pmr_org[h] = predinput_origin;
			wop_pmr_base[h] = wop_lostcmd - 1;  // P3081: the snapshot this replay began from
			wop_pmr_vel[h] = predinput_velocity;
			wop_pmr_gnd[h] = predinput_onground;
			wop_pmr_pmt[h] = predinput_pmtype;
			wop_pmr_car[h] = predinput_carry;
		}
		pe_pm_seq = seq;
		pe_pm_off = offset;
	}
	tg_baseseq = seq;                // Patch 1025: cl_triggers.qc's ring check, before any warp
	tg_baseorg = predinput_origin;
	// P1238: the server sends movetype only when it changes (sv_ents.c SVFTE_DeltaCalcBits), so a lost
	// snapshot leaves the release's PM_NONE in the baseline for a round trip.  A save-lock hold is
	// always still (SV_SaveLocHold), so a moving one after this client's release, no load since, is
	// that: read on the chain's first command only (the server's state, not this client's), never
	// under spectate (its hold keeps velocity), and disarmed once a baseline past the release is free.
	if (!seat)
	if (offset == 0)
	if (seq == servercommandframe + 1)
	if (wop_rellast > wop_loadlast && seq > wop_rellast)
	{
		if (predinput_pmtype != WOP_PM_NONE)
			wop_rellast = 0;
		else if (!getstatf(STAT_FS_SPEC) && vlen(predinput_velocity) > 0)
		{
			predinput_apply = predinput_apply | WOP_MODE;
			predinput_pmtype = (wop_heldmode == WOP_PM_NONE) ? WOP_PM_NORMAL : wop_heldmode;
		}
		// P1899: still and held at the release's own command or the next, which this client carried predicted:
		// the lobby answered 62 of 547 releases this way (Lex, 26-29 Nov), then two ticks out a command later --
		// where this client already was. Start from this client's body there, only while the answer is held
		// where this client was held before the release, and no load went as a stringcmd since (its hold is
		// the server's own; review); a held answer past that is the server's (a refused release snaps back one
		// command later than before).
		else if (!getstatf(STAT_FS_SPEC))
		if (wop_relpred == wop_rellast)
		if (wop_strload < wop_rellast)
		if (seq - 1 - wop_rellast <= 1)
		{
			h = (seq - 1) & (WOP_PMR - 1);
			k = (wop_rellast - 1) & (WOP_PMR - 1);
			if (wop_pmr_seq[h] == seq - 1)
			if (wop_pmr_pmt[h] != WOP_PM_NONE)
			if (wop_pmr_seq[k] == wop_rellast - 1)
			if (wop_pmr_pmt[k] == WOP_PM_NONE)
			if (vlen(wop_pmr_org[k] - predinput_origin) < 1)
			{
				predinput_apply = predinput_apply | WOP_BODY | WOP_MODE;
				predinput_origin = wop_pmr_org[h];
				predinput_velocity = wop_pmr_vel[h];
				predinput_onground = wop_pmr_gnd[h];
				predinput_pmtype = wop_pmr_pmt[h];
				if (predinput_version >= 2973)
				{
					predinput_apply = predinput_apply | WOP_CARRY;
					predinput_carry = wop_pmr_car[h];
				}
				if (wop_pmr_noted != wop_rellast)
				{
					wop_pmr_noted = wop_rellast;
					PE_ExpectSpan(cltime, wop_rellast, wop_rellast + 1, "a held answer at a predicted release");
				}
			}
		}
	}
	if (!seat)
	if (offset == 0)
	if (wop_seq)
	{
		if (seq == wop_lostcmd)
			WarpOp_LostApply(seq - 1);          // P3081: before this command's own op
		i = WarpOp_Lookup(seq);
		if (i >= 0)
			WarpOp_Apply(wop_op[i], i);
	}
	// P1706: what WarpOp_Noclip reads to choose on or off: the newest command's movetype after its ops.
	if (!seat)
	if (seq >= wop_pmt_seq || cltime - wop_pmt_t > 0.5 || cltime < wop_pmt_t)
	{
		wop_pmt_seq = seq;
		wop_pmt_t = cltime;
		wop_pmt = predinput_pmtype;
		if (wop_pmt == WOP_PM_NONE)
			wop_pmt = -1 - wop_heldmode;    // held: -1 - the mode its release gives back
	}
	// The spectate hold runs no ticks and touches nothing (run_pmhold, msec 0);
	// a save-lock hold runs PM_NONE ticks and triggers, so it is not held here.
	if (predinput_pmtype == WOP_PM_NONE)
	if (getstatf(STAT_FS_SPEC))
		predinput_apply = predinput_apply | WOP_HOLD;

	// P1211: the trigger mirror's gravity and delayed velocity rows (cl_triggers.qc TG_PreMove).
	if (seat)
		return;
	if (predinput_version >= 2241 && serverkeyfloat("pm_noclipsmooth") &&
	    (predinput_pmtype == WOP_PM_SPECTATOR || predinput_pmtype == WOP_PM_OLDSPEC))
		predinput_noclipspeed = Noclip_PredTarget(seq);
	Battle_PreMove(seq, offset);    // P2979, before the delayed rows, as SV_PreThinkCommand's order
	TG_PreMove(seq, seconds, offset, predinput_apply & WOP_HOLD, predinput_velocity, predinput_entgravity);
	if (tg_pm_velon)
	{
		predinput_apply = predinput_apply | WOP_BODY;   // origin and ground stay as the engine preloaded them
		predinput_velocity = tg_pm_vel;
	}
	RL_PreMove(seq, seconds, offset);   // an own rocket's fire and blast, after the delayed rows as sv_player.qc runs them
	// The client engine must take the flag, and the server's engine apply gravity per command
	// (review: a P1211 csprogs ahead of the lobby engine, or after its rollback).
	if (tg_pm_gravon && predinput_version >= 1211 && tg_grav_srv)
	{
		predinput_apply = predinput_apply | WOP_GRAVITY;
		predinput_entgravity = tg_grav;
	}
};

// cl_triggers.qc's CSQC_PredictPlayerMove: a reset that turns the view registers
// the turn as a predicted snap (Patch 396), so the server's fixangle a round trip
// later is recognized instead of undoing the mouse movement made since.
void(float seat, float seq) WarpOp_PostMove =
{
	local float i, h;
	local vector a;

	if (seat)
		return;
	// P1547: against the hulls the engine builds (pm_standheight/pm_duckheight, cl_main.c; the AG
	// profile publishes its 72/36 there); a hull that is neither predicts no save.
	if (wop_hst != cltime)
	{
		wop_hst = cltime;
		wop_hs = serverkeyfloat("pm_standheight");
		wop_hd = serverkeyfloat("pm_duckheight");
		if (wop_hs <= 0) wop_hs = 62;
		if (wop_hd <= 0) wop_hd = 45;
	}
	h = predmove_maxs_z - predmove_mins_z;
	wop_pmduck = (fabs(h - wop_hd) < 0.5) ? 1 : ((fabs(h - wop_hs) < 0.5) ? 0 : -1);
	if (!wop_seq)
		return;
	i = WarpOp_Lookup(seq);
	if (i < 0) return;
	// P1547: the save's aim is its command's (v_angle at PlayerPreThink), z 0: no turn.
	if (wop_op[i] == WOP_SAVE)
	{
		wop_ang[i] = WarpOp_Round4([predmove_cmdangles_x, predmove_cmdangles_y, 0]);
		return;
	}
	a = wop_ang[i];
	if (a_z)
	if (wop_op[i] != WOP_RELEASE)
	if (checkcommand("predangle_dump") == 1)
	{
		predmove_anglesnap = [a_x, a_y, 0];
		predmove_fixangle = 1;
	}
};

// `say !r` / `!m` / `!s N` / `!b N`, from a bind (CSQC_ChatSay) or the chat box.
float(string text) WarpOp_Chat =
{
	local float sp, n, i, c;
	local string w, tail;

	text = strtrim(text);
	if (substring(text, 0, 1) == "\"" && substring(text, strlen(text) - 1, 1) == "\"")
		text = strtrim(substring(text, 1, strlen(text) - 2));
	text = ChatCmd_Normalize(text);     // FTESurf Patch 1295: "!b3", "/b 3" as the server reads them
	if (text == "!r")
		return WarpOp_Reset(WOP_RESET);
	if (text == "!m")
		return WarpOp_Reset(WOP_SPAWN);
	// Patch 759: split as SV_ParseClientCommand does -- the word, then digits only.
	text = strtolower(text);
	sp = strstrofs(text, " ", 0);
	w = text;
	tail = "";
	if (sp >= 0)
	{
		w = substring(text, 0, sp);
		tail = substring(text, sp + 1, strlen(text) - (sp + 1));
	}
	// P1547: these go to `say`, a stringcmd that moves the body (WarpOp_Save waits it out). P1920: expected.
	if (w == "!r" || w == "!m" || w == "!resume" || w == "!restart")
		WarpOp_StrMove("a chat command that moves the body (!resume, !restart, !r or !m with words)");
	if (w != "!s" && w != "!b")
		return FALSE;
	for (i = 0; i < strlen(tail); i = i + 1)
	{
		c = str2chr(tail, i);
		if (c < '0' || c > '9')
		{
			WarpOp_StrMove("a stage or bonus warp sent as chat");     // P1547: to `say`; P1920
			return FALSE;
		}
	}
	n = max(1, stof(tail));
	if (w == "!s")
	{
		if (n > WOP_STAGES)
		{
			WarpOp_StrMove("a stage or bonus warp sent as chat");     // P1547: to `say`; P1920
			return FALSE;
		}
		return WarpOp_Reset(WOP_STAGE1 + n - 1);
	}
	if (n > WOP_BONUSES)
	{
		WarpOp_StrMove("a stage or bonus warp sent as chat");     // P1547: to `say`; P1920
		return FALSE;
	}
	return WarpOp_Reset(WOP_BONUS1 + n - 1);
};

// `goto [spawn|start|main|sN|bN]` (Lex, 7 Nov): one command for the warps. Stages and
// bonuses go through `!s N` / `!b N`, predicted where those are, else sent as that chat line.
float(string w) WarpOp_Goto =
{
	local float n, i, c;
	local string kind;

	// Patch 845: the map's spawn entity, where joining puts you, not `!m`'s start zone.
	// A respawn, so not predicted.
	if (w == "" || w == "spawn")
	{
		PE_Expect("goto_spawn, a respawn");     // P1238
		wop_strat = cltime;                     // P1547
		localcmd("cmd zone_spawn\n");
		return TRUE;
	}
	if (w == "start")
	{
		localcmd("goto_start\n");
		return TRUE;
	}
	if (w == "main" || w == "m")
	{
		if (!WarpOp_Chat("!m"))
			localcmd("cmd say \"!m\"\n");
		return TRUE;
	}
	kind = "";
	if (substring(w, 0, 5) == "stage" || substring(w, 0, 5) == "bonus")
	{
		kind = substring(w, 0, 1);
		w = substring(w, 5, strlen(w) - 5);
	}
	else if (substring(w, 0, 1) == "s" || substring(w, 0, 1) == "b")
	{
		kind = substring(w, 0, 1);
		w = substring(w, 1, strlen(w) - 1);
	}
	n = 0;
	if (kind != "" && w != "")
	{
		n = stof(w);
		for (i = 0; i < strlen(w); i = i + 1)
		{
			c = str2chr(w, i);
			if (c < '0' || c > '9')
				n = 0;
		}
	}
	if (n < 1)
	{
		print("goto: spawn (or just goto), start, main, s<N> for stage N, b<N> for bonus N -- e.g. goto s3, goto b1\n");
		return TRUE;
	}
	if (!WarpOp_Chat(sprintf("!%s %g", kind, n)))
		localcmd(sprintf("cmd say \"!%s %g\"\n", kind, n));
	return TRUE;
};

// P1706: cl_ghost.qc's Ghost_Request: `ghost` on a command. FALSE: `cmd rec_ghost N` as before. The server
// refuses a ghost under a save-lock hold, a replay, spectate or a resume phase (SV_GhostSet); the first three
// are known here, and a refused one is put right by STAT_FS_GHOST (Ghost_Frame).
float(float on) WarpOp_Ghost =
{
	if (serverkey("fs_wopghost") != "1")
		return FALSE;
	if (!WarpOp_AbleEx(WOPA_GHOST))
		return FALSE;
	if (on && rec_sl_holding)
		return FALSE;
	return WarpOp_Queue(on ? WOP_GHOSTON : WOP_GHOSTOFF, '0 0 0', '0 0 0', '0 0 0', 0);
};

// P1706: the `noclip` bind (`bind v noclip`). The engine's client registers `noclip` with no function,
// so CSQC_ConsoleCommand is offered it before it is forwarded; FALSE sends the old stringcmd.
// On or off is chosen here from what the player sees: the last queued noclip op, else the newest replayed
// command's movetype (wop_pmt; held: the mode the release gives back, as SV_NoclipSet decides under a hold).
float() WarpOp_Noclip =
{
	local float i, j, m, on;

	if (serverkey("fs_wopnoclip") != "1")
	{
		wop_why = "the server has no fs_wopnoclip";
		return FALSE;
	}
	if (!WarpOp_Able())
		return FALSE;
	// An impulse escapes a TAS pause and stops a tape or plan (sv_tas.h SV_TASPlan): the stringcmd does not.
	wop_why = "TAS";
	if ((getstatf(STAT_FS_TIMERFLAGS) & TF_TAS) || getstatf(STAT_FS_TASPAUSE) || getstatf(STAT_FS_TASPENDING) ||
	    getstatf(STAT_FS_TASPLANMODE) || getstatf(STAT_FS_TASREPLAY) == TAS_TAPE_ACTIVE ||
	    getstatf(STAT_FS_TASREPLAY) == TAS_TAPE_STAGING)
		return FALSE;
	wop_why = "no predicted movetype yet";
	if (cltime - wop_pmt_t > 0.5 || cltime < wop_pmt_t)
		return FALSE;
	m = wop_pmt;
	if (m < 0)
		m = -1 - m;
	on = !(m == WOP_PM_SPECTATOR || m == WOP_PM_OLDSPEC);
	j = -1;
	for (i = 0; i < WOP_RING; i = i + 1)
		if (wop_seq[i] == -1)
		if (wop_op[i] == WOP_NOCLIPON || wop_op[i] == WOP_NOCLIPOFF)
		if (j < 0 || wop_q[i] > wop_q[j])
			j = i;
	if (j >= 0)
		on = (wop_op[j] == WOP_NOCLIPOFF);
	if (!WarpOp_Queue(on ? WOP_NOCLIPON : WOP_NOCLIPOFF, '0 0 0', '0 0 0', '0 0 0', 0))
	{
		wop_why = "the op ring is full";
		return FALSE;
	}
	return TRUE;
};

float() WarpOp_Console =
{
	local float n;
	local string action;

	if (!strcmp(argv(0), "startmark") || !strcmp(argv(0), "startpos") || !strcmp(argv(0), "mom_start_mark_set"))
	{
		action = argv(1);
		if (argv_start_index(2) < 0)
		{
			if (argv_start_index(1) < 0 || !strcmp(action, "set"))
			{
				WarpOp_MarkSent(FALSE);
				localcmd("cmd startmark set\n");
				return TRUE;
			}
			if (!strcmp(action, "clear"))
			{
				WarpOp_MarkSent(TRUE);
				localcmd("cmd startmark clear\n");
				return TRUE;
			}
			if (!strcmp(action, "status"))
			{
				localcmd("cmd startmark status\n");
				return TRUE;
			}
		}
		print(strcat(argv(0), " [set|clear|status]\n"));
		return TRUE;
	}

	// Reset is `!r`: the map start after a finish, otherwise the start of the
	// current leg (a stage restart can keep a mid-run clock running).
	// Patch 1051: goto_start is the start of the track `!r`'s latched leg is on: `!r` itself where that
	// leg is the track's first segment (startmark, save in the box, P415), else `!m` or `!b N`.  It read
	// the timer before, whose segment is 0 whenever it is idle, so it "only reset" to the latched stage.
	if (argv(0) == "reset")
	{
		if (!WarpOp_Reset(WOP_RESET))
			localcmd("cmd zone_reset\n");
		return TRUE;
	}
	if (argv(0) == "goto_start")
	{
		if (!WarpOp_Able())
		{
			PE_Expect("goto_start, not predicted here");     // P1238
			wop_strat = cltime;                             // P1547
			localcmd("cmd zone_start\n");        // spectating, replays: the server decides on your own leg
			return TRUE;
		}
		n = getstatf(STAT_FS_LEGTRACK);         // 0 main, N bonus N
		if (getstatf(STAT_FS_LEGSEG) > 0)
		{
			if (n > 0)
			{
				if (n > WOP_BONUSES)
				{
					WarpOp_StrMove("a stage or bonus warp sent as chat");     // P1547, P1920
					localcmd(sprintf("cmd say \"!b %g\"\n", n));
				}
				else if (!WarpOp_Reset(WOP_BONUS1 + n - 1))
					localcmd(sprintf("cmd say \"!b %g\"\n", n));
			}
			else if (!WarpOp_Reset(WOP_SPAWN))
				localcmd("cmd zone_restart\n");
			return TRUE;
		}
		if (!WarpOp_Reset(WOP_RESET))
			localcmd("cmd zone_reset\n");
		return TRUE;
	}
	// P1706: a bare `noclip` rides a usercmd; anything else (or no op) goes to the server as before.
	if (argv(0) == "noclip")
	if (argv_start_index(1) < 0)
	{
		// Take the same command and aim-pin path as a real ghost press.
		// Always let an already noclipping player turn it OFF.
		// P2909: a run that is practice already has nothing to protect: noclip there is noclip (SV_NoclipSet).
		if (rec_gh_on || (FS_RunProtected(getstatf(STAT_FS_TIMERSTATE), getstatf(STAT_FS_TIMERFLAGS))
		    && !(getstatf(STAT_FS_TIMERFLAGS) & TF_STOPPED)
		    && getstatf(STAT_FS_MOVETYPE) != MOVETYPE_NOCLIP && !rec_sl_holding))
		{
			Ghost_Request(!(rec_gh_pred ? rec_gh_predon : rec_gh_on));
			return TRUE;
		}
		if (WarpOp_Noclip())
			return TRUE;
		PE_Expect(strcat("noclip not on a command: ", wop_why));
		return FALSE;
	}
	if (argv(0) == "goto_spawn")
		return WarpOp_Goto("spawn");
	// "s 3" and "s3", "stage 3" and "stage3" read alike.
	if (argv(0) == "goto")
		return WarpOp_Goto(strtolower(strcat(argv(1), argv(2))));
	return FALSE;
};
