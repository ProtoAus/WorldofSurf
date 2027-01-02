/*
===========================================================================
  cl_triggers.qc -- client-side prediction of the stateless Source triggers.

  Phase 1 of playing on the client.  trigger_teleport, trigger_push and
  trigger_setspeed (and their trigger_momentum_* aliases) fire INSIDE client
  prediction, through CSQC_PredictPlayerMove (engine Patch 335), instead of
  one round trip later as an origin correction the renderer refuses to lerp.
  The push carrier rides predmove_basevel: the engine keeps it across commands
  as the mirror of the server's held .run_basevel/.run_basevel_armed pair and
  runs Patch 249's SV_BaseVelocityFrame per predicted command -- the cash-out
  into real velocity on the first command nothing re-armed it, the window
  hand-over to pmove.basevelocity, and the Z spend -- so push entry, ride and
  exit all land on the same command on both sides.

  THE SERVER STAYS THE AUTHORITY.  sv_entities.qc still runs its own copy of
  every trigger, still writes the .rec `warp` records and still latches the
  clock; nothing here touches a run's certification.  What changes is only
  WHEN the local player feels the trigger.  A snap-back after a trigger now
  means the two simulations disagreed -- that is a bug and should be
  reported; `cl_trigdebug 1` prints every local fire so a report can carry
  the client's half of the story.

  WHAT IS MIRRORED, AND WHAT DELIBERATELY IS NOT:

    * Static lump keys, with the filter mirror (TF_EvalD) resolving the
      statically-decidable filternames exactly as the server does -- failing
      open on missing and unimplemented filters is Source's own semantics --
      and only triggers whose verdict depends on the player's runtime
      targetname (outputs rename the player; bhop_futile's anti-backtrack is
      all of this) stay server-only.
    * Outputs, phase 2b: the Enable/Disable half of entity IO is mirrored.
      A StartDisabled trigger whose enablers are all mirrorable IS predicted
      and runs gated on replicated state; a trigger any unmirrorable output
      can rewrite (relays, buttons, timers, counters, Toggle, delays,
      finite-event wiring from classes the client does not simulate) stays
      server-only, which is the old behaviour and the safe direction.  See
      THE IO MIRROR below for the exact rule set.
    * trigger_push's SF_PUSH_ONCE fires at most once per sequence (see
      tg_onceseq).  A bossfight-style IO self-Disable IS mirrored now, as a
      !self output through the same ring as every other state event.
    * trigger_setspeed's OnThink/Interval re-application is treated as
      enter-edge; EveryTick and the shipped-FGD dialect (P2226) re-apply per
      command, as on the server.

  Continuous pushes with shared Enable/Disable writers use server gate
  snapshots (Patch 670), including delayed cooldowns and other players' IO.
  Until a snapshot exists they stay server-only. Speed/name rewrites, once
  retirement and movement outputs still require the original proof.
  P1196: a named teleport uses the same snapshot when one of its Enable/Disable
  writers cannot be replayed (surf_network2008's spawn logic_timer).

  THE ENTER-EDGE ACROSS CHAIN RESTARTS was the one genuinely new problem.
  The prediction chain replays every unacked command on every rendered
  frame, so per-command state must be REBUILT per chain, not carried -- but
  "was the player already inside this pad at the acked command" is history
  the chain does not replay.  So at each chain start the setspeed pads are
  seeded with a zero-length probe at predmove_org0, which on the chain's
  first command IS the acked position: inside means the enter edge is
  behind the chain and must not re-fire; outside means a pad touched later
  in this chain is a genuine enter.  The server's own gate is the 0.05 s
  staleness window on its stamp (per player since P1744); this is the same decision made from
  sequence adjacency instead of a clock, because the replay has no clock.

  Overlap is the server's SOLID_BSPTRIGGER test rather than a box test:
  tracebox with MOVE_TRIGGERS|MOVE_OTHERONLY clips the player hull against
  the trigger's actual submodel brushes (startsolid OR fraction < 1), which
  is what keeps an angled surf ramp trigger from firing across its whole
  AABB -- the exact fault the SOLID_BSPTRIGGER essay at the top of
  sv_entities.qc exists for.  The clip is ZERO-LENGTH at the command's end
  position and deliberately not a sweep of the move: that is the server's own
  dispatch shape, and the run that measured a sweep found it inventing a
  trigger the server never touched (see TG_Overlaps).

  NAMING: tg_ / tt_ / Trig_, grepped against the tree before the file
  existed.  QuakeC has no file scope.
===========================================================================
*/

#define TG_TELE     1
#define TG_PUSH     2
#define TG_SPEED    3
#define TG_EVENT    4       // trigger_multiple kept as an IO event source only
#define TG_RELTELE  5       // P1238: trigger_teleport_relative (WorldSpaceCenter + teleportoffset)
#define TG_BARRIER  6       // P2305: trigger_softbarrier (sh_softbarrier.qc), predicted from the server's gate only

#define TG_MAX      1024        // triggers kept per map
#define TG_TT_MAX   2048        // targetname rows (destinations, landmarks)

// trigger_setspeed modes, resolved at load; values are sv_entities.qc's.
#define TG_SSH_SETDIR    0
#define TG_SSH_SETSPEED  1
#define TG_SS_INCREASE   2
#define TG_SS_DECREASE   3
#define TG_SS_IGNORE     4
#define TG_SSV_SET       1

// Source spawnflags, sv_entities.qc's copies.
#define TG_SF_TELE_CLIENTS      1
#define TG_SF_TELE_KEEPANGLES   32
#define TG_SF_TRIGGER_CLIENTS   1
#define TG_SF_TRIGGER_ALL       64
#define TG_SF_PUSH_ONCE         128

// SOLID_BSPTRIGGER (pr_common.h:712) -- not in the shipped defs dump, same
// #define as sv_entities.qc's.  It is WHY the probe is exact: 
// World_ClipMoveToEntity resolves the entity's submodel ONLY for
// SOLID_BSP/BSPTRIGGER/PORTAL (world.c); with any other solid it falls back
// to the bounding box, and the first cut of this file measured precisely that
// failure -- a fall-reset carpet whose bbox spans 3858x3426 units fired from
// everywhere under it while the server, clipping the real brushes, never
// fired at all.  SOLID_BSPTRIGGER on the client edict makes the client's
// tracebox clip the same brushes the server's startsolid test clips, and
// stays invisible to every ordinary trace (World_ClipToLinks skips trigger
// solids unless the type carries MOVE_TRIGGERS).
#define TG_SOLID_BSPTRIGGER 22

// pmove.h pmtype_t; PM_SPECTATOR is what MOVETYPE_NOCLIP becomes.
#define TG_PM_OLD_SPECTATOR 1
#define TG_PM_SPECTATOR 2
#define TG_PM_NONE 5
void(float seq) Battle_PostMove;        // cl_battle.qc
// QW puts +jump on buttons bit 1 (button2 server-side).
#define TG_BUTTON_JUMP  2

// Engine Patch 335's per-command window.  Declared here, not in the
// generated defs: the defs dump predates the patch, and an engine without
// it simply never calls CSQC_PredictPlayerMove and never reads these.
vector predmove_org0;           // origin at the START of the command (ro)
vector predmove_org;            // origin after the mover; rewritten in place (rw)
vector predmove_vel;            // velocity after the mover (rw)
vector predmove_basevel;        // this command's net push write; the engine
                                // holds it as .run_basevel's mirror (w)
float  predmove_bvfired;        // a continuous push fired, even if the net
                                // vector cancelled to zero (w)
vector predmove_bvset;          // Patch 1025: an AddOutput basevelocity write, the engine stores it / (1 + tick/2) (w)
float  predmove_bvsetflag;      // ...nonzero when written (w)
float  predmove_wasground;      // Patch 1025: on the ground as this move began (ro)
vector predmove_mins;           // player hull (ro)
vector predmove_maxs;           // (ro)
float  predmove_viewheight;     // P2920: the eye above the origin this command left, crouching included (ro); 0 on an older engine
vector predmove_anglesnap;      // absolute view angles for the snap (w)
vector predmove_cmdangles;      // the usercmd's own angles (ro)
float  predmove_onground;       // (rw)
float  predmove_pmtype;         // (ro)
float  predmove_buttons;        // (ro)
float  predmove_fixangle;       // set 1 to apply predmove_anglesnap (w)
float  predmove_ticks;          // P2305: mover ticks this piece ran (ro); an engine before it leaves our -1

float  tg_cv_debug;

float  tg_n;
entity tg_ent[TG_MAX];
float  tg_kind[TG_MAX];
float  tg_flags[TG_MAX];
vector tg_bmin[TG_MAX];
vector tg_bmax[TG_MAX];

// teleport
string tg_target[TG_MAX];
string tg_landmark[TG_MAX];
float  tg_uselm[TG_MAX];        // SV_KeyTri: -1 absent, 0/1 written
float  tg_snapv[TG_MAX];        // SV_KeyTri
float  tg_vmode[TG_MAX];
float  tg_tspeed[TG_MAX];

// push
vector tg_pushdir[TG_MAX];
vector tg_reloff[TG_MAX];       // P1238: trigger_teleport_relative's teleportoffset
entity tg_relprobe;             // ...and the hull probe its lift traces with
#define TG_SOD_MAX  64                  // P1396: landmark rows share it now
vector tg_sod[TG_SOD_MAX];      // P1238: destinations of teleports demoted to server-only (prederror rules)
vector tg_sodlm[TG_SOD_MAX];    // P1396: that teleport's landmark, when tg_sodl
vector tg_sodmin[TG_SOD_MAX], tg_sodmax[TG_SOD_MAX];   // P1396: its trigger's box, when tg_sodl
float  tg_sodl[TG_SOD_MAX];
float  tg_sod_n;
// P2300: triggers that move the player on the lobby's word alone (demoted teleports, events writing the
// activator's origin): box and destination (svmvd 0: unknown), for WarpOp_LegMayFlip (cl_warpop.qc).
#define TG_SVMV_MAX 128
vector tg_svmvmin[TG_SVMV_MAX], tg_svmvmax[TG_SVMV_MAX], tg_svmvdst[TG_SVMV_MAX];
float  tg_svmvd[TG_SVMV_MAX];
float  tg_svmv_n;
float  tg_speed[TG_MAX];
float  tg_onceseq[TG_MAX];      // SF_PUSH_ONCE: -1 unarmed, else the sequence it fired on
float  tg_onceoffset[TG_MAX];   // P924: first firing part within that sequence

// setspeed (dialect resolved at load)
float  tg_sshmode[TG_MAX];
float  tg_ssvmode[TG_MAX];
float  tg_sshspeed[TG_MAX];
float  tg_ssvspeed[TG_MAX];
vector tg_ssang[TG_MAX];
float  tg_ssevery[TG_MAX];
float  tg_ssinseq[TG_MAX];      // last command sequence this pad was inside, this chain

// targetname table: destinations and landmarks, in lump order (= edict
// order, so `first match` is the server's find() answer).
float  tt_n;
string tt_name[TG_TT_MAX];
vector tt_org[TG_TT_MAX];
vector tt_ang[TG_TT_MAX];

// chain state
float  tg_lastseq;              // sequence of the last command hooked
float  tg_lastoffset, predmove_offset; // P924: increasing means a split continuation
float  tg_teleseq;              // Patch 611: ...and of the last one a teleport was predicted on (cl_trail.qc)
float  tg_pusharmed;
vector tg_pushvec;
float  tg_carrier_cleared;      // a later push replaces this command's carrier clear
vector tg_pmins, tg_pmaxs;      // last hook's hull, for trig_here

// load census, for trig_dump
float  tg_c_tele, tg_c_push, tg_c_speed, tg_c_filt, tg_c_dis, tg_c_over;
float  tg_c_barrier;            // P2305
float  tg_c_nodest;
float  tg_c_casefix;                    // P1396: targets/landmarks repaired as SV_RepairTargetCase
string tg_map;
float  tg_needload;             // lump was not readable yet; Trig_Frame retries
float  tg_funmove;              // Funhouse moving-hull flag at the last lump load
float  tg_lody;                 // server moves the preview's parented teleports
float  tg_gs;                   // P1655: the map is a GoldSrc BSP (*bspversion 30); Source maps read 0
float  tg_hookseen;             // one-shot "hook alive" print, for tests

// skip ledger: WHY each trigger is server-only, for trig_dump and for the
// phase-2 question of which filters are statically resolvable.
#define TG_SKIP_MAX 64
#define TG_SK_NOBRUSH 1
#define TG_SK_FILT    2
#define TG_SK_DIS     3
#define TG_SK_OVER    4
float  tg_sk_n;
float  tg_sk_why[TG_SKIP_MAX];
string tg_sk_cls[TG_SKIP_MAX];
string tg_sk_name[TG_SKIP_MAX];
#define TG_SK_IO    5
#define TG_SK_MOVING 6

void(float why, string cls, string name) TG_Skip =
{
	if (tg_sk_n >= TG_SKIP_MAX)
		return;
	tg_sk_why[tg_sk_n]  = why;
	tg_sk_cls[tg_sk_n]  = cls;
	tg_sk_name[tg_sk_n] = name;
	tg_sk_n = tg_sk_n + 1;
};

/*
  THE FILTER MIRROR: SV_FilterPassesD (sv_entities.qc:1264) evaluated from
  the lump, three-valued.  The server's only dynamic input is the activator's
  targetname -- outputs rewrite it at runtime and the client cannot see the
  rewrite -- so filter_activator_name evaluates to UNKNOWN and every trigger
  that depends on it stays server-only.  Everything else is lump-static and
  faithful:

    * a filtername that resolves to nothing PASSES, as in Source
      (bhop_futile's six `boosterqwd` triggers);
    * an unimplemented filter class PASSES -- the server's own fail-open
      census (bhop_arcane's sixteen `filter_standing` triggers);
    * filter_multi combines its Filter01..08 subs by filtertype (OR starts
      false, AND starts true), recursion is capped at depth 4, and an empty
      multi passes -- all exactly as SV_FilterPassesD;
    * negated/Negated inverts a definite verdict; UNKNOWN survives it.

  UNKNOWN and FAIL both keep the trigger server-authoritative: the client
  under-predicting costs a round trip, over-predicting fights the snapshot.
  Resolution is one-shot at load, not cached-then-stale: the lump cannot
  change mid-map, and neither can this evaluation.
*/
#define TF_MAX 128
#define TFR_PASS    2
#define TFR_UNKNOWN 1
#define TFR_FAIL    0
float  tf_ctxmode;              // Patch 1037: TF_EvalD as if the server judges contexts (1) or not (0)
float  tf_rtmode;               // P1405: judge filter_activator_name against tf_rtname (the lobby's *tn)
string tf_rtname;
string tg_myname;               // P1405: *tn, read once per predicted command
// P1563: a self-renaming booster's last predicted own rename (TG_IONameEventOK slots): its io row + 1
// (0 none), command, the crc16 of the *tn it met, and the name its entry was judged on (zoned). Only that
// slot's own judging reads it (TG_NameFor); every other name filter keeps the published *tn (P1405).
.float  tg_rnrow, tg_rnseq, tg_rntn, tg_rnchain;
.string tg_rnpre;
float   tg_chain0;              // the first command of the chain being predicted
float   tg_chainid;             // counts chains: a latch no replay of this chain re-fired is stale
float   tg_chainspan, tg_rttcmds;   // commands the last chain replayed: the round trip, in commands
string(float i, float seq) TG_NameFor;
float  tg_tnlive;               // P1405: serverinfo fs_tn is "1", read with it
float  tg_route_live;          // P2299: serverinfo fs_routename "1" or "2" (every map; P2120 had two)
string tg_route_stat;          // P2707: the seat stat as sent (zoned): "<command> <name>" where fs_routename is "2"
string tg_route_old;           // P2707: the seed before the last change (zoned), which commands up to
float  tg_route_at;            // this one were judged on (0: not known)
float  tg_route_pend;          // P2707: this chain started at or before tg_route_at; the seed stands after it
string tg_route_seed;          // P2120: zoned seat stat, freed on seed change or map load
string tg_route_name;          // seed or the latest immediate route rename in this replay
float  tg_route_unk;           // P2299: a warp op since the seed; the lobby's name is not known here
.float tg_rnwarp;              // P2299: the warp op this stay began before (0 none): its END rename is the warp's (wiped)
var float tg_route_wseq = -1;  // P2299: the command a warp op was applied at (cl_warpop.qc WarpOp_Apply)
// P2299: the newest replayed rename, the name before it (zoned) and its command (0 none): held over a seed that
// still shows the old name, as P1563's latch held *tn -- a changed stat is resent only once its loss is noticed.
string tg_rl_name, tg_rl_pre;
float  tg_rl_seq, tg_rl_chain, tg_rl_end;       // P2707: tg_rl_end, given by an exit
float  tg_pcname;              // P2714: serverinfo fs_pcname "1": delayed renames run on the player's command clock
float  tg_route_wblind;        // P2299: the warp op at tg_route_wseq went blind (the body did not move here)
float  tg_route_wclean;        // P3084: it was a reset that restarts no stage: the lobby clears the name and contexts
float  tg_c_fname;              // P1405: triggers kept behind a name filter, judged per touch
float  tg_ctx_live;             // serverinfo fs_contexts is not "0", read each frame
float  tg_grav_srv;             // P1211: serverinfo fs_grav is "1" (the server's engine applies gravity per command)
float  tf_n, tf_over;
// P865: filter_activator_team/class.  The map's team is SV_LateSpawnAll's rule;
// tf_clsdyn says an output renames the player's class, so class filters are UNKNOWN.
string tf_arg[TF_MAX];            // filterclass, or filterteam as text
float  tf_team, tf_clsdyn, tf_ctspawn, tf_tspawn;
string tf_name[TF_MAX];
string tf_class[TF_MAX];
string tf_filt[TF_MAX];           // the filter's OWN filtername (match name)
float  tf_neg[TF_MAX];
float  tf_type[TF_MAX];           // filter_multi's filtertype: 1 = OR
string tf_sub[TF_MAX * 8];
float  tf_subidx[TF_MAX * 8];     // P2462: TF_Find(tf_sub[..]), resolved once per map (TF_Resolve)
string tg_p_subu[8], tg_p_subl[8];  // dual-case parse scratch, per entity
string tg_filt[TG_MAX];           // admitted trigger's filtername, if any
float  tg_filtidx[TG_MAX];        // P2462: TF_Find(tg_filt[..]), resolved once per map (TF_Resolve)
float  tg_c_filtok;               // filtered but statically passing

// SV_FindByName's two passes: exact first, case-insensitive fallback, both in
// lump order (= edict order, so first match is find()'s answer).
// SV_FindFilter also gives "no filter" when a non-filter holds the name first;
// filters only here, so that one case reads the filter (surf_metalpipes, a name
// filter = UNKNOWN, the only library map: BACKLOG).
float(string want) TF_Find =
{
	local float i;
	for (i = 0; i < tf_n; i = i + 1)
		if (!strcmp(tf_name[i], want))
			return i;
	for (i = 0; i < tf_n; i = i + 1)
		if (!strcasecmp(tf_name[i], want))
			return i;
	return -1;
};

// P2462: names and the table are fixed after Trig_LoadForMap's walk, so the lookups are made once there
// instead of two string passes over up to TF_MAX rows per filtered touch per predicted command.
void() TF_Resolve =
{
	local float i;
	for (i = 0; i < TF_MAX * 8; i = i + 1)
		tf_subidx[i] = (i < tf_n * 8 && tf_sub[i] != "") ? TF_Find(tf_sub[i]) : -1;
	for (i = 0; i < tg_n; i = i + 1)
		tg_filtidx[i] = (tg_filt[i] != "") ? TF_Find(tg_filt[i]) : -1;
};

// SV_NamesMatch: case-insensitive, `*` ends a prefix.
float(string q, string n) TF_NamesMatch =
{
	local float p;
	p = strstrofs(q, "*", 0);
	if (p >= 0)
		return !strcasecmp(substring(n, 0, p), substring(q, 0, p));
	return !strcasecmp(q, n);
};

/*
  P3083: the response contexts this mirror follows. Momentum's port of a CS:S bhop block (91 library maps) sends back a
  player named `activator` who does not carry _mom_leftground: the block's trigger_multiple adds that on OnJump and
  OnEndTouch and takes it off on OnLand. A key is followed where every row that writes it is an undelayed !activator one of
  an event slot; any other key is the server's, as all were. Filters that only ask whether a key is there ("key:*").
*/
#define CX_MAX 12
#define CXR_MAX 4096
#define CX_OP_DROP 0
#define CX_OP_ADD 1
#define CX_OP_CLEAR 2
string cx_key[CX_MAX];
float  tf_cxbit[TF_MAX];        // the key a filter_activator_context asks for, as its bit; 0: the server's
float  cx_n, cx_want, cx_bad, cx_lost;          // keys; asked for by a filter; written where this cannot see; all of them
float  cx_has, cx_unk;          // carried after the command being replayed, and not known
float  cx_last;                 // the newest command a row was replayed on: the stat can be older than that
string cx_stat;                 // STAT_FS_CTX as last read (zoned)
float  cx_statbits;
float  *cxr_src;                // the rows
float  *cxr_ev;
float  *cxr_op;
float  *cxr_bit;
float  cxr_n;
float  *cx_ring;                // [seq % TG_RING] = cx_has + 4096 * cx_unk after seq
.float cx_from, cx_to;          // a slot's rows

float(string k) CX_Bit =
{
	local float i, b;
	b = 1;
	for (i = 0; i < cx_n; i = i + 1)
	{
		if (!strcasecmp(cx_key[i], k))
			return b;
		b = b * 2;
	}
	if (cx_n >= CX_MAX)
		return 0;
	cx_key[cx_n] = k;
	cx_n = cx_n + 1;
	return b;
};

float(string cn, string want) CX_Want =
{
	local float c;
	local string k;
	if (cn != "filter_activator_context")
		return 0;
	c = strstrofs(want, ":", 0);
	if (c <= 0)
		return 0;
	if (substring(want, c + 1, -1) != "*")
		return 0;
	k = substring(want, 0, c);
	if (strstrofs(k, "*", 0) >= 0 || strstrofs(k, "?", 0) >= 0 || strstrofs(k, ",", 0) >= 0)
		return 0;
	c = CX_Bit(k);
	cx_want = cx_want | c;
	return c;
};

// The seat's stat, as bits: "key:value\n" entries (sv_entities.qc vbsp_ctx).
float() CX_StatBits =
{
	local string s;
	local float p, c, n, i, b;

	s = getstats(STAT_FS_CTX);
	if (s == cx_stat)
		return cx_statbits;
	if (cx_stat != "")
		strunzone(cx_stat);
	cx_stat = (s == "") ? "" : strzone(s);
	cx_statbits = 0;
	for (p = 0; (n = strstrofs(s, "\n", p)) >= 0; p = n + 1)
	{
		c = strstrofs(s, ":", p);
		b = 1;
		for (i = 0; i < cx_n; i = i + 1)
		{
			if (!strcasecmp(substring(s, p, c - p), cx_key[i]))
				cx_statbits = cx_statbits | b;
			b = b * 2;
		}
	}
	return cx_statbits;
};

float(float r, float depth) TF_EvalD;
float(float r, float depth) TF_EvalD =
{
	local float i, sub, pass, isor, n;

	if (r < 0)
		return TFR_PASS;                // missing filter: Source passes
	if (tf_class[r] == "filter_activator_name")
	{
		if (strcasecmp(tf_filt[r], "!player"))
		{
			if (!tf_rtmode)
				return TFR_UNKNOWN;     // act.targetname is output state
			pass = TF_NamesMatch(tf_filt[r], tf_rtname);   // P1405: SV_FilterPassesD on the published name
			if (tf_neg[r])
				pass = !pass;
			return pass ? TFR_PASS : TFR_FAIL;
		}
		return tf_neg[r] ? TFR_FAIL : TFR_PASS;   // SV_FilterPassesD: any player
	}
	if (tf_class[r] == "filter_velocity")
		return TFR_UNKNOWN;             // the player's speed
	if (tf_class[r] == "filter_activator_team" || tf_class[r] == "filter_activator_class")
	{
		if (tf_class[r] == "filter_activator_team")
			pass = (stof(tf_arg[r]) == tf_team);
		else if (tf_clsdyn)
			return TFR_UNKNOWN;
		else
			pass = TF_NamesMatch(tf_arg[r], "player");
		if (tf_neg[r])
			pass = !pass;
		return pass ? TFR_PASS : TFR_FAIL;
	}
	// Patch 1037: when the server judges filter_activator_context (P1036) it reads contexts written by
	// delayed rows, trigger_userinput, logic chains and save loads, none of which this file sees: the
	// trigger is the server's.  When it does not, it fails open, and so does this.
	if (tf_class[r] == "filter_activator_context")
	{
		if (tf_ctxmode == 2)            // P3083: the keys this mirror follows
		if (tf_cxbit[r])
		if (!((cx_unk | cx_bad) & tf_cxbit[r]))
		{
			pass = ((cx_has & tf_cxbit[r]) != 0);
			if (tf_neg[r])
				pass = !pass;
			return pass ? TFR_PASS : TFR_FAIL;
		}
		return tf_ctxmode ? TFR_UNKNOWN : TFR_PASS;
	}
	if (tf_class[r] == "filter_momentum_collectibles" && tf_name[r] == "stoppers")
		return TFR_UNKNOWN;             // Cook's Assistant's gate reads server-side ingredients.
	if (tf_class[r] == "filter_momentum_progress" && tf_rtmode)
		return TFR_UNKNOWN;             // P1405: the server judges run_prognum; a name AND it stays the server's
	if (tf_class[r] != "filter_multi")
		return TFR_PASS;                // unimplemented class: fail open

	if (depth > 4)
		return TFR_PASS;                // the server's recursion guard
	isor = tf_type[r];
	pass = isor ? TFR_FAIL : TFR_PASS;
	n = 0;
	for (i = 0; i < 8; i = i + 1)
	{
		if (tf_sub[r * 8 + i] == "")
			continue;
		n = n + 1;
		sub = TF_EvalD(tf_subidx[r * 8 + i], depth + 1);
		if (isor)
		{
			if (sub == TFR_PASS)
				pass = TFR_PASS;
			else if (sub == TFR_UNKNOWN && pass == TFR_FAIL)
				pass = TFR_UNKNOWN;
		}
		else
		{
			if (sub == TFR_FAIL)
				pass = TFR_FAIL;
			else if (sub == TFR_UNKNOWN && pass == TFR_PASS)
				pass = TFR_UNKNOWN;
		}
	}
	if (!n)
		return TFR_PASS;                // empty multi: the server passes it
	if (tf_neg[r] && pass != TFR_UNKNOWN)
		pass = (pass == TFR_PASS) ? TFR_FAIL : TFR_PASS;
	return pass;
};

// Patch 906: whether TF_EvalD's verdict on this filter is evaluated rather than failed open.  The
// server leaves a zone-tool box inert behind a filter it cannot evaluate (SV_FilterKnownD) and checks
// filter_momentum_progress itself; a box the client cannot judge is not predicted.
float(float r, float depth) TF_KnownD =
{
	local float i;

	if (r < 0 || depth > 4)
		return FALSE;
	if (tf_class[r] == "filter_multi")
	{
		for (i = 0; i < 8; i = i + 1)
			if (tf_sub[r * 8 + i] != "")
			if (!TF_KnownD(tf_subidx[r * 8 + i], depth + 1))
				return FALSE;
		return TRUE;
	}
	return (tf_class[r] == "filter_activator_team" || tf_class[r] == "filter_activator_class" ||
	        tf_class[r] == "filter_activator_name" || tf_class[r] == "filter_velocity");
};

float(string s) TT_Find =
{
	local float i;
	for (i = 0; i < tt_n; i = i + 1)
		if (!strcmp(tt_name[i], s))
			return i;
	return -1;
};

// P1396: SV_TargetCaseFix's answer. The server rewrites every target and landmark that resolves to
// nothing exactly, once after spawn, to the first name equal to it ignoring case (Patch 191); runtime
// targets stay exact on both sides, so this runs at load, not in TT_Find.
string(string want) TT_CaseFix =
{
	local float r;

	if (want == "" || TT_Find(want) >= 0)
		return want;
	for (r = 0; r < tt_n; r = r + 1)
		if (!strcasecmp(tt_name[r], want))
		{
			tg_c_casefix = tg_c_casefix + 1;
			return tt_name[r];
		}
	return want;
};

/*
===========================================================================
  THE IO MIRROR (phase 2b).  Enable/Disable state, replicated.

  The server's IO (sv_entities.qc) fires an entity's outputs on events; the
  events a client can see for certain are the touch edges of the triggers it
  already mirrors, plus logic_auto's OnMapSpawn, which fires exactly once per
  map on both sides.  This block keeps the state those events write:

    * The lump walk captures every "On*" keyvalue (the server's own capture
      rule: case-sensitive "On" prefix, ED_ParseUnknownEpair) into the io_*
      table, five fields, ESC-or-comma separated, exactly as
      SV_EntityIOBuild parses it.  Cosmetic and unimplemented inputs are
      dropped at parse; stateful ones (Enable/Disable/Toggle/Kill/AddOutput/
      ModifySpeed) are kept even when unmirrorable, because they demote.
    * trigger_multiple joins the slot table as TG_EVENT -- an event source
      with no movement effect -- when and only when it owns outputs.  Its
      touch gates are the server's: health, StartDisabled, filter (static,
      at load), and trigger_once retirement (wait < 0 spends the slot for
      this seat after the first start edge -- pushed through the ring as a
      self-Disable, which is exactly what the server's per-seat
      vbsp_once_done bit looks like from inside one player's session).
      NO noclip and NO spawnflags gate: trigger_multiple_touch checks
      neither, so neither does this.
    * A RESOLUTION fixpoint after the walk decides who is predictable.
      Rule 2: a slot any stateful output it cannot mirror is aimed at stays
      server-only -- that is every wiring from relays, buttons, timers,
      counters, OnTrigger/OnJump/OnLand/OnPressed, the All-variants (their
      firing depends on OTHER players' touches), any delay on a touch
      event, Toggle, Kill, AddOutput-targetname rewrites and ModifySpeed.
      Rule SD: a StartDisabled slot is predicted only if at least one
      mirrorable Enable reaches it (touch edge from a predicted slot, or
      OnMapSpawn), which makes mom_training's TELEPORT_SEND_PLAYER and
      push_prevent_backtrack_t1 predictable and leaves teleport_safeguard
      server-only (its enablers are trigger_userinput keypresses, a class
      the server itself never implemented).
      Rule OWNER: a predicted slot whose own outputs write player movement
      (AddOutput basevelocity/gravity or ModifySpeed at !activator) is
      demoted -- the server's copy would move the player and this mirror
      would not.  AddOutput targetname at !activator is the exception kept:
      the player rename only feeds name filters, which are UNKNOWN and
      server-only already.
      Demotion cascades through the fixpoint: a demoted slot's outputs stop
      being mirrorable and demote what they were aimed at.
    * Runtime state is Patch 337's idiom, because the failure mode it fixed
      is the failure mode any chain-scoped state has here: the chain
      restarts from the ack EVERY rendered frame.  tg_io_on[] is the
      committed state; events a predicted command fires go to the ior_*
      ring keyed by sequence; TG_IOCommit folds every entry the ack has
      passed into tg_io_on at the next chain start and drops the rest --
      speculative events a correction erased this way never become
      persistent, and the ones the server also saw are re-derived by the
      replay.  The bounded residue: an event that fires speculatively, gets
      acked PAST, and commits, while the server's own sub-unit trajectory
      never touched -- the entry-edge transient class wearing an IO hat.  It
      shows up as prederrs on one trigger and is the thing to look for first
      if a map ever mis-gates.
    * OnEndTouch mirrors SV_TriggerEndThink's 0.05 s grace on a chain-local
      clock built from the hook's msec.  The server quantises that window to
      a 0.02-0.03 s think, the client to the command; both are the same
      window, and an end event that lands a command apart re-converges
      because Enable/Disable are idempotent.  Across a chain restart the
      grace history is re-seeded by probe, so an end can double-fire when
      the exit straddles the ack -- idempotent for state, and for finite
      `times` it spends the client's copy early, which is under-prediction.
    * `times` is honoured from io_fired[] (committed) plus this chain's ring
      entries; a fire aimed at several slots pushes one entry per slot and
      so spends one count per slot rather than per delivery -- finite-times
      multi-target outputs exhaust early, again the safe direction.

  THE MAPSPAWN SCHEDULE lives outside the ring on purpose: OnMapSpawn rows
  are unconditional, one-shot and identical on both sides, so Trig_Frame
  writes tg_io_on directly once client `time` passes load+delay.  Until it
  fires the client under-predicts (the old behaviour), and the skew between
  the server's first-frame build and the client's worldload is far smaller
  than the 0.5 s delay the maps actually use.
===========================================================================
*/
#define TIO_MAX     1024        // output rows kept per map
#define IO_RING     256         // pending state events per chain
#define TG_IO_GRACE 0.05        // SV_TriggerEndThink's end-touch window

#define EV_OTHER    -1          // fires somewhere the client cannot see
#define EV_START    1
#define EV_END      2
#define EV_MAPSPAWN 3
#define EV_JUMP     4           // Patch 1025: OnJump, mirrored only for basevelocity rows
#define EV_LAND     5           // P2714: OnLand, mirrored only for renames of the player

#define IN_EN       1
#define IN_DIS      2
#define IN_STATE    3           // toggle/kill: stateful, never mirrored
#define IN_ADDOUT   4           // io_parm says which key
#define IN_MODSPD   5
#define IN_VSVEL    6           // P1205: a VScript velocity write on the activator (sh_vsvel.qc)
#define IOP_PMOVE   1           // gravity/origin/angles: player movement
#define IOP_BVEL    3           // Patch 1025: basevelocity, mirrored when tg_bvel_ok
#define IOP_TNAME   2           // targetname: routing state
#define IOP_GRAV    4           // P1211: gravity at the activator, predicted through TG_PcAdd
#define IOP_TARGET  5           // P2300: an IN_STATE row that rewrites a teleport's target

float  io_n, io_over;
float  io_src[TIO_MAX];         // owner slot; -1 other entity; -3 logic_auto
float  io_ev[TIO_MAX];
float  io_inp[TIO_MAX];
float  io_parm[TIO_MAX];
float  io_delay[TIO_MAX];
float  io_times[TIO_MAX];
float  io_fired[TIO_MAX];       // committed fires; mapspawn rows: 1 = done
string io_tgt[TIO_MAX];
string io_tnv[TIO_MAX];         // P1563: an AddOutput targetname row's new name ("" for classname)
vector *io_bv;                  // Patch 1025: an IOP_BVEL row's vector (memalloc: globals are full)
float  *io_bvcs;                // P2478: ...1 when its owner has `_ported_by_tools`: paid at CS:S's scale
float  *io_gv;                  // P1211: an IOP_GRAV row's value
float  tg_pc_rows;              // P1211: the map has rows TG_PcAdd takes
vector *io_vsop;                // P1205: an IN_VSVEL row's per-axis rule (FS_VsVelParse)
vector *io_vsa;
vector *io_vsb;
float  tg_vs_on;                // P1205: a write fired this command, applied at its end
vector tg_vs_op, tg_vs_a, tg_vs_b;

/*
  Patch 1025: OnEndTouch on the next command (SV_TriggerEndEdge) and AddOutput basevelocity paid
  exactly, both published by the server as fs_endedge 1.  With an engine that takes predmove_bvset,
  a trigger whose only movement writes are delay-0 basevelocity outputs at its activator from
  OnStartTouch/OnEndTouch stays predicted; the write is paid, and the end exact, only while the
  server says fs_endedge (read per frame: the serverinfo is not in yet when the lump is walked).
*/
float  tg_endexact;             // fs_endedge: the server ends touches on the next command
float  tg_bvel_ok;              // this engine mirrors the carrier write

string tg_tname[TG_MAX];
float  tg_sd[TG_MAX];           // the StartDisabled key, as authored
// Patch 892: zone-tool boxes.  Fields, not arrays: the client is at the global limit.
.float  tg_isbox;               // on a slot's entity: no brush, shaped by TG_ShapeBoxes
.entity tgs_next;               // an OnMapSpawn AddOutput mins/maxs row, chained from tgs_head
.string tgs_tgt;
.float  tgs_ismin;
.vector tgs_val;
entity  tgs_head;
float   tg_c_box;
float  tg_io_on[TG_MAX];        // committed enabled state
float  tg_io_gated[TG_MAX];     // state gate applies to this slot
float  tg_io_own[TG_MAX];       // owns mirrored edge outputs
float  tg_io_in[TG_MAX];        // chain: inside, end not yet fired
float  tg_io_seen[TG_MAX];      // chain: sequence of last gated overlap
float  tg_io_stamp[TG_MAX];     // chain clock at last overlap
float  tg_io_endf[TG_MAX];      // chain: end event fired
float  tg_io_once[TG_MAX];      // TG_EVENT with wait < 0
float  tg_io_lastin[TG_MAX];    // PERSISTENT: last seq an edge passed the gate

float  ior_n, ior_lost;
float  ior_slot[IO_RING], ior_val[IO_RING];
float  ior_seq[IO_RING],  ior_out[IO_RING];

float  tg_io_clock;             // chain-local seconds, for the end grace
float  tg_io_tbase;             // PERSISTENT: clock value at the last ack
float  tg_iotime0;              // client time at load, for mapspawn delays
float  tg_c_event, tg_c_iodem, tg_c_sdok, tg_c_ioown, tg_c_iogated, tg_c_fctx;
.float tg_netgate, tg_netready, tg_neton;
// Patch 1195: cl_prederr.qc, later in cl_progs.src (cl_chat and cl_warpop use these too).
void(string s) PE_Note;
void(string msg) PE_ServerPrint;      // P1397, cl_prederr.qc
void(float i, float seq) PE_TrigFired;
void() PE_MapReset;
void(string why) PE_Expect;     // P1238
.float tg_sspartoffset;          // EveryTick's last applied part within tg_ssinseq
.float tg_seenoff;               // Patch 1025: predmove_offset of the last touch (tick parts)
.float tg_fctx;                  // Patch 1037: passes only while the server ignores contexts
.float tg_fname;                 // P1405: its filter turns on the player's name; judged per touch
.float tg_fboost;                // P2714: TG_BoostSource's: judged only by the replayed name (fs_routename)
#define TG_RING     64          // Patch 1025: commands of tg_io_in kept per slot
float  *tg_inring;              // [(seq % TG_RING) * (TG_MAX + 1)] = how many owned slots are in after seq, then those (Patch 2730)
float  *tg_orgring;             // [(seq % TG_RING) * 4] = predicted origin after seq, [+3] = seq (written with tg_inring's row)
float  tg_ringrow;              // the row TG_RingTrusted answered from
/*
  Patch 2730: THE LISTS THE REPLAY WALKS. Every rendered frame replays each unacknowledged command, and each
  command walked all the map's triggers three times (surf_prosurf: 653, eight commands a frame at 100 ms). Kinds,
  boxes and ownership are fixed once Trig_LoadForMap returns, so a command walks
    tg_l[0 ..)            tg_nearn slots whose box meets [tg_nearmn, tg_nearmx], the last sweep's box and a margin;
    tg_l[TG_MAX ..)       tg_ownn owned slots;
    tg_l[2 * TG_MAX ..)   tg_spdn setspeed slots;
    tg_l[3 * TG_MAX ..)   tg_inn owned slots with tg_io_in set,
  each ascending, so everything fires in the order the whole walk had.
*/
float  *tg_l;
float  tg_nearn, tg_ownn, tg_spdn, tg_inn;
vector tg_nearmn, tg_nearmx;
float  tg_rnany;                // a slot has had tg_rnrow (1) or tg_rnwarp (2) set on this map
float  tg_baseseq;              // the pre-move hook's command (cl_warpop.qc) and its origin
vector tg_baseorg;              //   before any warp: the state a chain restarts from
void() Body_TrigSeed;       // cl_body: retain snapshots across mirror reloads
string tg_io_esc;

float(string lk) TG_IOEvOf =
{
	// The All-variants are NOT here: with more than one seat on the server
	// their firing depends on other players' touches, which this mirror
	// cannot see.  They land in EV_OTHER and demote what they are aimed at.
	if (lk == "onstarttouch") return EV_START;
	if (lk == "onendtouch")   return EV_END;
	if (lk == "onmapspawn")   return EV_MAPSPAWN;
	if (lk == "onjump")       return EV_JUMP;
	if (lk == "onland")       return EV_LAND;
	return EV_OTHER;
};

// P3083: one AddContext, RemoveContext or ClearContext row, its parts in argv.
void(string in, float ev, float nt) CX_Row =
{
	local string k;
	local float op, bit, c, ok;

	k = (nt > 2) ? argv(2) : "";
	op = (in == "addcontext") ? CX_OP_ADD : (in == "removecontext") ? CX_OP_DROP : CX_OP_CLEAR;
	ok = (FS_IsActivator(argv(0)) && ev != EV_OTHER && ev != EV_MAPSPAWN);
	if (nt > 3)
	if (stof(argv(3)) != 0)
		ok = FALSE;
	if (nt > 4)
	if (stof(argv(4)) >= 0)
		ok = FALSE;
	bit = 0;
	if (op == CX_OP_ADD)
	{
		if (strstrofs(k, ",", 0) >= 0)
		{
			cx_lost = TRUE;         // several keys in one row: no library map writes one
			return;
		}
		c = strstrofs(k, ":", 0);
		if (c <= 0)
			return;                 // the key "", which no filter here asks for
		k = substring(k, 0, c);
	}
	if (op != CX_OP_CLEAR)
	{
		bit = CX_Bit(k);
		if (!bit)
			return;                 // the table is full: no filter has this key either
	}
	if (!ok)
	{
		if (op == CX_OP_CLEAR)
			cx_lost = TRUE;
		cx_bad = cx_bad | bit;
		return;
	}
	if (!cxr_src)
	{
		cxr_src = memalloc(sizeof(float) * CXR_MAX);
		cxr_ev  = memalloc(sizeof(float) * CXR_MAX);
		cxr_op  = memalloc(sizeof(float) * CXR_MAX);
		cxr_bit = memalloc(sizeof(float) * CXR_MAX);
	}
	if (cxr_n >= CXR_MAX)
	{
		cx_lost = TRUE;
		return;
	}
	cxr_src[cxr_n] = -1;
	cxr_ev[cxr_n]  = ev;
	cxr_op[cxr_n]  = op;
	cxr_bit[cxr_n] = bit;
	cxr_n = cxr_n + 1;
};

// P3083: once the slots are final. A row no event slot replays leaves its key to the server.
void() CX_Resolve =
{
	local float r, s;

	for (r = 0; r < cxr_n; r = r + 1)
	{
		s = cxr_src[r];
		if (s >= 0)
		if (tg_kind[s] == TG_EVENT)
			continue;
		if (cxr_op[r] == CX_OP_CLEAR)
			cx_lost = TRUE;
		cx_bad = cx_bad | cxr_bit[r];
	}
	if (cx_lost || !(cx_want - (cx_want & cx_bad)))
	{
		cx_n = cxr_n = 0;               // nothing here to follow
		cx_bad = 4095;
		return;
	}
	for (r = 0; r < cxr_n; r = r + 1)
	{
		s = cxr_src[r];
		if (s < 0)
			continue;
		if (tg_kind[s] != TG_EVENT)
			continue;
		if (!tg_io_own[s])
		{
			tg_io_own[s] = 1;           // its stays are kept, so that it ends
			tg_c_ioown = tg_c_ioown + 1;
		}
		if (tg_ent[s].cx_to <= r)
		{
			if (!tg_ent[s].cx_to)
				tg_ent[s].cx_from = r;
			tg_ent[s].cx_to = r + 1;
		}
	}
	if (!cx_ring)
		cx_ring = memalloc(sizeof(float) * TG_RING);
	print(sprintf("trig: contexts followed: %g keys, %g rows, %g left to the server\n", cx_n, cxr_n, cx_bad));
};

// P3083: a replay starts. row: the acked command's in the ring, -1 where this replay is not the lobby's history.
// The stat is the newest packet's and is resent once its loss is noticed, so it is asked only when no row ran lately.
void(float seq, float row) CX_Seed =
{
	local float v;
	if (!cx_n)
		return;
	if (seq - 1 > cx_last + tg_rttcmds + 8)
	{
		cx_has = CX_StatBits();
		cx_unk = 0;
		return;
	}
	if (row < 0)
	{
		cx_has = 0;
		cx_unk = 4095;
		return;
	}
	v = cx_ring[row];
	cx_unk = floor(v / 4096);
	cx_has = v - cx_unk * 4096;
};

void(float i, float ev, float seq) CX_Fire =
{
	local float r, b;
	if (!cx_n)
		return;
	for (r = tg_ent[i].cx_from; r < tg_ent[i].cx_to; r = r + 1)
	{
		if (cxr_ev[r] != ev)
			continue;
		if (ev == EV_END && tg_ent[i].tg_rnwarp && tg_route_wclean)
			continue;               // P3084: wiped by the reset (SV_MapStateReset), which also cleared the rest
		b = cxr_bit[r];
		if (cxr_op[r] == CX_OP_CLEAR)
			b = 4095;
		cx_has = cx_has - (cx_has & b);
		if (ev == EV_END && tg_ent[i].tg_rnwarp)
			cx_unk = cx_unk | b;    // a warp's: a reset wipes it after (SV_MapStateReset), a stage restart keeps it
		else
		{
			cx_unk = cx_unk - (cx_unk & b);
			if (cxr_op[r] == CX_OP_ADD)
				cx_has = cx_has | b;
		}
		if (seq > cx_last)
			cx_last = seq;
		if (tg_cv_debug >= 2)
			print(sprintf("trig: seq %g #%g contexts %g (unknown %g)\n", seq, i, cx_has, cx_unk));
	}
};

// One raw "On*" keyvalue, captured where the server's ED_ParseUnknownEpair
// captures it and parsed as SV_EntityIOBuild parses it.
void(string key, string val) TG_IOParse =
{
	local string sep, lk, p0, w, kn;
	local float  ev, nt, sp, inp, parm;

	if (io_n >= TIO_MAX)
	{
		io_over = 1;
		cx_lost = TRUE;
		return;
	}
	lk = strtolower(key);
	kn = lk;
	ev = TG_IOEvOf(lk);

	sep = ",";
	if (strstrofs(val, tg_io_esc, 0) >= 0)
		sep = tg_io_esc;		// ESC wins: a comma is legal inside a param
	nt = tokenizebyseparator(val, sep);
	if (nt < 2)
		return;					// no input name: nothing to fire

	lk = strtolower(argv(1));
	inp = 0;
	parm = 0;
	if      (lk == "enable")      inp = IN_EN;
	else if (lk == "disable")     inp = IN_DIS;
	else if (lk == "toggle")      inp = IN_STATE;
	else if (lk == "kill")        inp = IN_STATE;
	else if (lk == "modifyspeed") inp = IN_MODSPD;
	else if (lk == "runscriptcode")
	{
		// P1205: only the velocity grammar, aimed at the activator; other scripts are inert here
		// as on the server (its census says so).
		// One test at a time: QC's || evaluates every operand, and FS_VsVelParse tokenizes,
		// which replaced this row's argv (target, delay, count) with the Vector's parts.
		if (nt < 3)
			return;
		if (!FS_IsActivator(argv(0)))
			return;
		if (!FS_VsVelParse(argv(2)))
			return;
		nt = tokenizebyseparator(val, sep);
		inp = IN_VSVEL;
		if (!io_vsop)
		{
			io_vsop = memalloc(sizeof(vector) * TIO_MAX);
			io_vsa = memalloc(sizeof(vector) * TIO_MAX);
			io_vsb = memalloc(sizeof(vector) * TIO_MAX);
		}
		io_vsop[io_n] = vsv_op;
		io_vsa[io_n] = vsv_a;
		io_vsb[io_n] = vsv_b;
	}
	else if (lk == "addcontext" || lk == "removecontext" || lk == "clearcontext")
	{
		CX_Row(lk, ev, nt);             // P3083: in a table of its own; no other rule reads one
		return;
	}
	else if (lk == "setremotedestination") { inp = IN_STATE; parm = IOP_TARGET; }	// Patch 1050: rewrites the target, per player
	else if (lk == "addspeed" || lk == "addhorizontalspeed" || lk == "addverticalspeed")
		inp = IN_MODSPD;		// Patch 1002: moves the player, so its trigger stays server-only
	else if (lk == "addoutput")
	{
		// The keys SV_IOAddOutput implements; anything else is a census line
		// and inert, so it is not recorded at all.  P865: origin and angles at
		// a player move it (a named target is inert on the server), classname
		// feeds class filters (UNKNOWN once any output writes it), and a
		// retargeted teleport is a state the mirror cannot follow.
		inp = IN_ADDOUT;
		p0 = (nt > 2) ? strtolower(argv(2)) : "";
		sp = strstrofs(p0, " ", 0);
		w = (sp < 0) ? p0 : substring(p0, 0, sp);
		if (w == "basevelocity")
		{
			parm = IOP_BVEL;
			if (!io_bv)
			{
				io_bv = memalloc(sizeof(vector) * TIO_MAX);
				io_bvcs = memalloc(sizeof(float) * TIO_MAX);
			}
			io_bv[io_n] = (sp < 0) ? '0 0 0' : stov(substring(p0, sp + 1, -1));
			io_bvcs[io_n] = 0;          // Trig_LoadForMap sets it once the entity's keys are read
		}
		else if (w == "gravity")
		{
			parm = IOP_GRAV;            // P1211
			if (!io_gv)
				io_gv = memalloc(sizeof(float) * TIO_MAX);
			io_gv[io_n] = (sp < 0) ? 0 : stof(substring(p0, sp + 1, -1));
		}
		else if (w == "origin" || w == "angles")
			parm = IOP_PMOVE;
		else if (w == "targetname")
		{
			parm = IOP_TNAME;
			io_tnv[io_n] = (sp < 0) ? "" : strtrim(substring(p0, sp + 1, -1));   // SV_IOAddOutput trims
		}
		else if (w == "classname")
		{
			parm = IOP_TNAME;
			io_tnv[io_n] = "";
			tf_clsdyn = 1;
		}
		else if (w == "target")
		{
			inp = IN_STATE;
			parm = IOP_TARGET;          // P2300
		}
		else if ((w == "mins" || w == "maxs") && kn == "onmapspawn")
		{
			// Patch 892: a zone-tool trigger's box, static from map spawn (TG_ShapeBoxes).
			if (sp >= 0)
			{
				local entity row;
				row = spawn();
				row.tgs_tgt = strzone(strtolower(argv(0)));
				row.tgs_ismin = (w == "mins");
				row.tgs_val = stov(substring(p0, sp + 1, -1));
				row.tgs_next = tgs_head;
				tgs_head = row;
			}
			return;
		}
		else
			return;
	}
	else
		return;					// cosmetic or unimplemented: inert on the
								// server (its census says so), and no state

	io_src[io_n]   = -1;		// patched at the end of the entity
	io_ev[io_n]    = ev;
	io_inp[io_n]   = inp;
	io_parm[io_n]  = parm;
	io_delay[io_n] = (nt > 3) ? stof(argv(3)) : 0;
	io_times[io_n] = (nt > 4) ? stof(argv(4)) : -1;
	io_tgt[io_n]   = argv(0);
	if (parm == IOP_GRAV || (parm == IOP_TNAME && io_delay[io_n] > 0))
		tg_pc_rows = 1;
	if (inp == IN_VSVEL)
	if (io_delay[io_n] > 0)
		tg_pc_rows = 1;
	io_n = io_n + 1;
};

// Patch 1037: whether slot s fires rows of its own.
float(float s) TG_IOSource =
{
	local float o;

	for (o = 0; o < io_n; o = o + 1)
		if (io_src[o] == s)
			return TRUE;
	return FALSE;
};

// P2120 (two audited maps), P2299 (every map): a player rename this mirror replays at the command it
// fires, or (P2714) its delay later through TG_PcAdd -- a predicted slot's touch edge or landing, unlimited (a finite
// count is shared with every other player), a real name ("" is also AddOutput classname's row). Others reach the
// client through the seed.
float(float o) TG_RouteNameRow =
{
	local float s;
	s = io_src[o];
	if (s < 0)
		return FALSE;               // nested: [-1] aborts the VM
	if (!tg_kind[s])
		return FALSE;
	if ((io_ev[o] != EV_START && io_ev[o] != EV_END && io_ev[o] != EV_LAND) || io_inp[o] != IN_ADDOUT ||
	    io_parm[o] != IOP_TNAME || io_times[o] >= 0 || !FS_IsActivator(io_tgt[o]) || io_tnv[o] == "")
		return FALSE;
	if (io_ev[o] == EV_LAND && tg_kind[s] != TG_EVENT)
		return FALSE;               // TG_PredictMove fires landings for events alone
	return TRUE;
};

float(float s) TG_RouteNameSource =
{
	local float o;
	if (io_over)
		return FALSE;
	for (o = 0; o < io_n; o = o + 1)
		if (io_src[o] == s)
		if (TG_RouteNameRow(o))         // nested: `&&` would call it for every row of every slot
			return TRUE;
	return FALSE;
};

// P2714: a name-filtered push whose own rows only rename its toucher (surf_ace's boosts take the name that let the
// player in, so they push for one command; surf_weirdcore's refuses whoever has left it). P2975: a teleport too
// (surf_ab's bhop returns rename on their OnEndTouch: every one came a round trip late).
float(float o) TG_IOVsOK;              // below
float(float s) TG_RenamesOnly =
{
	local float o, n;
	if (io_over)
		return FALSE;
	if (tg_kind[s] != TG_TELE && tg_kind[s] != TG_RELTELE && (tg_kind[s] != TG_PUSH || (tg_flags[s] & TG_SF_PUSH_ONCE)))
		return FALSE;
	n = 0;
	for (o = 0; o < io_n; o = o + 1)
	{
		if (io_src[o] != s)
			continue;
		if (io_inp[o] == IN_VSVEL && tg_kind[s] != TG_PUSH)
		{	// surf_papertown: SetAbsVelocity(0) on the way out, as an unfiltered teleport pays it
			if (!TG_IOVsOK(o))
				return FALSE;
		}
		else if (!TG_RouteNameRow(o))
			return FALSE;
		n = n + 1;
	}
	return n;
};

// P1563: a booster whose every own row the mirror pays -- delay-0 unlimited renames of the player and
// basevelocity writes it can set, at least one of each -- and whose filter no OTHER rename on the map can
// turn to a refusal (surf_carbon_css's touching b1 pads rename to each other's refused name; the slot's
// own latch cannot see them) is judged per touch (TG_NameFor; surf_tendies' bhopfilter pad).
float(float s) TG_IONameEventOK =
{
	local float o, bv, rn, r;

	if (io_over)
		return FALSE;               // a truncated row table cannot show every other rename
	bv = rn = 0;
	for (o = 0; o < io_n; o = o + 1)
	{
		if (io_src[o] != s)
			continue;
		if (!FS_IsActivator(io_tgt[o]) || io_delay[o] != 0 || io_times[o] >= 0)
			return FALSE;
		if (io_ev[o] != EV_START && io_ev[o] != EV_END)
			return FALSE;
		if (io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_TNAME && io_tnv[o] != "")
		{
			rn = rn + 1;
			continue;
		}
		if (io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_BVEL && tg_bvel_ok)
		{
			bv = bv + 1;
			continue;
		}
		return FALSE;
	}
	if (rn != 1 || !bv)
		return FALSE;               // one rename: a START and an END latch would judge each other's command
	for (o = 0; o < io_n; o = o + 1)
	{
		if (io_src[o] == s || io_inp[o] != IN_ADDOUT || io_parm[o] != IOP_TNAME)
			continue;
		tf_rtmode = 1;
		tf_ctxmode = 1;
		tf_rtname = io_tnv[o];
		r = TF_EvalD(tg_filtidx[s], 0);
		tf_rtmode = 0;
		tf_ctxmode = 0;
		if (r != TFR_PASS)
			return FALSE;
	}
	return TRUE;
};

// Rule-2 matching: exact OR case-insensitive, deliberately broader than
// SV_FindByName's exact-then-fallback delivery -- MISSING a match here would
// keep a trigger predicted that the server can rewrite, the unsafe side.
float(float o, float s) TG_IOHits =
{
	if (!strcasecmp(io_tgt[o], "!self"))
		return io_src[o] == s;
	if (substring(io_tgt[o], 0, 1) == "!")
		return FALSE;			// !activator and friends are never a slot
	if (tg_tname[s] == "")
		return FALSE;
	return !strcmp(io_tgt[o], tg_tname[s]) ||
	       !strcasecmp(io_tgt[o], tg_tname[s]);
};

float(float o) TG_IOStateful =
{
	if (io_inp[o] == IN_EN || io_inp[o] == IN_DIS || io_inp[o] == IN_STATE)
		return TRUE;
	if (io_inp[o] == IN_MODSPD)
		return TRUE;
	if (io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_TNAME)
		return TRUE;
	return FALSE;
};

float(float o) TG_IOMirrorOK =
{
	if (io_inp[o] != IN_EN && io_inp[o] != IN_DIS)
		return FALSE;
	if (io_ev[o] == EV_MAPSPAWN)
		return io_src[o] == -3;	// only logic_auto fires OnMapSpawn
	if (io_ev[o] != EV_START && io_ev[o] != EV_END)
		return FALSE;
	if (io_delay[o] != 0)
		return FALSE;			// no delayed-output scheduler in prediction
	if (io_src[o] < 0)
		return FALSE;
	return tg_kind[io_src[o]] != 0;	// owner predicted (fixpoint updates this)
};

// P1205: a velocity script row the mirror pays: at the end of the command, or through TG_PcAdd
// when delayed (P1211). No firing count, an owner it predicts.
float(float o) TG_IOVsOK =
{
	if (io_times[o] >= 0 || io_src[o] < 0)
		return FALSE;
	return tg_kind[io_src[o]] != 0;
};

// P1211: a gravity row the mirror pays through TG_PcAdd: an edge it sees on an owner it predicts,
// no firing count. OnJump only where Patch 1025 mirrors it (an event trigger, tg_bvel_ok).
float(float o) TG_IOGravOK =
{
	if (io_times[o] >= 0 || io_src[o] < 0)
		return FALSE;
	if (io_ev[o] == EV_JUMP)
		return (tg_bvel_ok && tg_kind[io_src[o]] == TG_EVENT);
	if (io_ev[o] != EV_START && io_ev[o] != EV_END)
		return FALSE;
	return tg_kind[io_src[o]] != 0;
};

// Patch 1025: a basevelocity row this mirror can pay (TG_IOFireEv) rather than demoting its owner.
float(float o) TG_IOBvelOK =
{
	if (!tg_bvel_ok || io_delay[o] != 0 || io_times[o] >= 0)
		return FALSE;
	if (io_src[o] < 0)
		return FALSE;	// nested: QC's || does not short-circuit, and [-1] aborts the VM
	// A push re-arms over it. A teleport keeps the write unless its VelocityMode 1-3 clears the carrier,
	// which TG_FireTeleport does after the outputs, as the server (P1394: surf_perennial's speedloops,
	// landmark teleports with OnStartTouch basevelocity, were demoted whole: 3840-unit snaps).
	if (tg_kind[io_src[o]] != TG_EVENT && tg_kind[io_src[o]] != TG_TELE)
		return FALSE;
	return io_ev[o] == EV_START || io_ev[o] == EV_END || io_ev[o] == EV_JUMP;
};

// P2714: a name-filtered event that pays its toucher a basevelocity row the mirror sets, renaming or not (bhop_uncanny's
// exit boosts). Its boost came a round trip late, and cl_prederror cannot see it: the server's state brings the carrier.
float(float s) TG_BoostSource =
{
	local float o;
	if (io_over || tg_kind[s] != TG_EVENT)
		return FALSE;
	for (o = 0; o < io_n; o = o + 1)
		if (io_src[o] == s && io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_BVEL)
		if (FS_IsActivator(io_tgt[o]))
		if (TG_IOBvelOK(o))
			return TRUE;
	return FALSE;
};

// P3082: an event that boosts its toucher and switches itself off on an edge the mirror sees, back on later (surf_anubis,
// surf_ab, surf_interference: 193 on 66 maps). Its delayed Enable demoted it, and the boost came a round trip late. From
// its own gate as the lobby sends it (fs_ppmulti). One that switches another entity too stays the lobby's.
float tg_ppm, tg_ppmwant;       // serverinfo fs_ppmulti as this load read it; the map has such an event
float(float s) TG_SelfBoost =
{
	local float o, off;
	if (tg_ent[s].tg_isbox || tg_io_once[s])
		return FALSE;                   // spent for good after one touch: its gate does not say so
	if (!TG_BoostSource(s))
		return FALSE;
	off = FALSE;
	for (o = 0; o < io_n; o = o + 1)
	{
		if (io_src[o] != s)
			continue;
		if (io_inp[o] != IN_EN && io_inp[o] != IN_DIS && io_inp[o] != IN_STATE)
			continue;
		if (strcasecmp(io_tgt[o], "!self") || io_inp[o] == IN_STATE || io_times[o] >= 0)
			return FALSE;
		if (io_ev[o] != EV_START && io_ev[o] != EV_END)
			return FALSE;
		if (io_inp[o] == IN_DIS)
		{
			if (io_delay[o] != 0)
				return FALSE;
			off = TRUE;
		}
	}
	return off;
};

float(float s) TG_IOOwnerBad =
{
	local float o;
	local string t;
	for (o = 0; o < io_n; o = o + 1)
	{
		if (io_src[o] != s)
			continue;
		t = io_tgt[o];
		if (!FS_IsActivator(t))
			continue;
		if (io_inp[o] == IN_MODSPD)
			return TRUE;
		if (io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_PMOVE)
			return TRUE;
		if (io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_BVEL && !TG_IOBvelOK(o))
			return TRUE;
		if (io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_GRAV && !TG_IOGravOK(o))
			return TRUE;            // P1211: a gravity row it cannot pay keeps its owner server-only, as before
	}
	return FALSE;
};

void(float slot, float val, float seq, float o) TG_IOPush =
{
	if (ior_n >= IO_RING)
	{
		if (!ior_lost)
		{
			ior_lost = 1;
			print("^3trig: IO ring full, dropping events -- a trigger may stay mis-gated until the next map\n");
		}
		return;
	}
	ior_slot[ior_n] = slot;
	ior_val[ior_n]  = val;
	ior_seq[ior_n]  = seq;
	ior_out[ior_n]  = o;
	ior_n = ior_n + 1;
};

float(float i, float seq) TG_IOEff =
{
	local float e;
	// Server snapshots own delayed/shared gates. No stream (older server)
	// means no prediction, not a guess that the trigger is enabled.
	if (tg_ent[i].tg_netgate)
	{
		if (!tg_ent[i].tg_netready)
			return 0;
		// P1196 review: a teleport's replayable writers act on commands the snapshot has not
		// seen (the ring is this chain's, from the ack on: TG_IOCommit), so they win over it.
		// P1743: a setspeed's too (its cooldown's zero-delay OnEndTouch Disable). P3082: and a boosting event's.
		if (tg_kind[i] == TG_TELE || tg_kind[i] == TG_SPEED || tg_kind[i] == TG_EVENT)
			for (e = ior_n - 1; e >= 0; e = e - 1)
				if (ior_slot[e] == i && ior_seq[e] <= seq)
					return ior_val[e];
		return tg_ent[i].tg_neton;
	}
	if (!tg_io_gated[i])
		return 1;
	for (e = ior_n - 1; e >= 0; e = e - 1)
		if (ior_slot[e] == i && ior_seq[e] <= seq)
			return ior_val[e];
	return tg_io_on[i];
};

float(float o, float seq) TG_IOApply =
{
	local float s, n, e, anyexact, val, pushed;

	pushed = 0;
	if (io_times[o] >= 0)
	{
		n = io_fired[o];
		for (e = 0; e < ior_n; e = e + 1)
			if (ior_out[e] == o)
				n = n + 1;
		if (n >= io_times[o])
			return 0;			// spent, as SV_FireOutput spends it
	}
	val = (io_inp[o] == IN_EN) ? 1 : 0;
	if (!strcasecmp(io_tgt[o], "!self"))
	{
		s = io_src[o];
		if (s >= 0 && tg_kind[s])
		{
			TG_IOPush(s, val, seq, o);
			pushed = 1;
		}
		return pushed;
	}
	// SV_FindByName: exact matches when any exist, else the case-insensitive
	// fallback; delivered to EVERY matching slot, as Source does.
	anyexact = FALSE;
	for (s = 0; s < tg_n; s = s + 1)
		if (tg_kind[s] && tg_tname[s] != "" &&
		    !strcmp(io_tgt[o], tg_tname[s]))
			anyexact = TRUE;
	for (s = 0; s < tg_n; s = s + 1)
	{
		if (!tg_kind[s] || tg_tname[s] == "")
			continue;
		if (anyexact ? !strcmp(io_tgt[o], tg_tname[s])
		             : !strcasecmp(io_tgt[o], tg_tname[s]))
		{
			TG_IOPush(s, val, seq, o);
			pushed = pushed + 1;
		}
	}
	return pushed;
};

/*
  P1211: the mirror's half of SV_PcTick. A gravity row (any delay), a delayed velocity row or a delayed rename (P2714)
  fired by command S's move lands at the pre-move of the first command K whose start is its
  delay or more after S's end, in summed command msec: delay - (clock(K-1) - clock(S)) <= 0.
  The clock is absolute (tg_pc_clk, per seq), so a 1.7 s row outlives the 64-command ring.
  A replay from the ack M keeps the entries born by M that had not landed by M (the server's
  state has the rest) and lets this chain's own edges re-add the others.
*/
#define TG_PC_MAX 32
#define TG_PC_W   4             // tg_pc rows, in birth order: [k*4] row, [+1] born seq, [+2] clock at birth, [+3] seq it landed at (0 not yet)
float  *tg_pc;
float  tg_pc_n, tg_pc_now;      // entries; the clock at the start of the piece being predicted
float  *tg_pc_clk;              // [(seq % 64) * 2] = clock after seq, [+1] = seq
float  tg_pm_seq, tg_pm_off;    // the last pre-move piece, for the chain test
float  tg_grav, tg_pm_gravon;   // the gravity this chain predicts, once a chain has started
vector tg_pm_vel;               // TG_PreMove's velocity, for cl_warpop.qc's hook
float  tg_pm_velon;
string tg_pm_name;              // P2714: a delayed rename landed before this piece's move (TG_PredictMove gives it)
float  tg_pm_nameon;

void(float o, float seq) TG_PcAdd =
{
	local float k;
	if (!tg_pc)
		tg_pc = memalloc(sizeof(float) * TG_PC_MAX * TG_PC_W);
	for (k = 0; k < tg_pc_n; k = k + 1)
		if (tg_pc[k * TG_PC_W] == o && tg_pc[k * TG_PC_W + 1] == seq)
			return;             // a split piece of the same command
	if (tg_pc_n >= TG_PC_MAX)
		return;
	k = tg_pc_n * TG_PC_W;
	tg_pc[k] = o;
	tg_pc[k + 1] = seq;
	tg_pc[k + 2] = tg_pc_now;   // TG_PreMove has added this piece's msec
	tg_pc[k + 3] = 0;
	tg_pc_n = tg_pc_n + 1;
};

// Keeps birth order: SV_PcTick lands same-command rows oldest first (review 1).
void(float k) TG_PcDrop =
{
	local float j;
	tg_pc_n = tg_pc_n - 1;
	for (j = k * TG_PC_W; j < tg_pc_n * TG_PC_W; j = j + 1)
		tg_pc[j] = tg_pc[j + TG_PC_W];
};

// The clock after seq, or -1 if the ring no longer holds it.
float(float seq) TG_PcClock =
{
	local float k;
	k = (seq - 64 * floor(seq / 64)) * 2;
	return (tg_pc_clk[k + 1] == seq) ? tg_pc_clk[k] : -1;
};

// P2714: a warp drops the player's queued renames (SV_MapStateReset, a load; a stage restart keeps them: the seed's).
// Marked as landed at the warp, so a replay from before it still sees them.
void(float seq) TG_PcDropNames =
{
	local float k, o;
	for (k = 0; k < tg_pc_n; k = k + 1)
	{
		o = tg_pc[k * TG_PC_W];
		if (io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_TNAME)
		if (!tg_pc[k * TG_PC_W + 3])
			tg_pc[k * TG_PC_W + 3] = seq;
	}
};

// P2714: a name cleared at command `at` with no warp op here: an arm in a start zone or a respawn, which drops the
// renames queued by then (SV_MapStateReset).
void(float at, float seq) TG_PcForgetNames =
{
	local float k, o;
	for (k = tg_pc_n - 1; k >= 0; k = k - 1)
	{
		o = tg_pc[k * TG_PC_W];
		if (io_inp[o] != IN_ADDOUT || io_parm[o] != IOP_TNAME || tg_pc[k * TG_PC_W + 1] > at)
			continue;
		if (tg_pc[k * TG_PC_W + 3] == seq)
			tg_pm_nameon = 0;           // TG_PreMove landed it just now
		TG_PcDrop(k);
	}
};

// Every pre-move piece (cl_warpop.qc). held: the spectate hold, which the server does not tick.
void(float seq, float seconds, float offset, float held, vector vel, float grav) TG_PreMove =
{
	local float k, o, m, cm, cm1, left, pass, best, bleft;

	tg_pm_velon = 0;
	tg_pm_nameon = 0;
	tg_pm_vel = vel;
	if (!tg_pc_rows)
		return;                 // nothing on this map to schedule: the engine's gravity stands
	if (!tg_pc_clk)
		tg_pc_clk = memalloc(sizeof(float) * 64 * 2);
	// A replay from the ack: seq - 1 is the last command the server answered. (An ack passing
	// every predicted command is not seen here; servercommandframe is set after the replay.)
	if (seq < tg_pm_seq || (seq == tg_pm_seq && offset <= tg_pm_off) || !tg_pm_gravon)
	{
		tg_grav = grav;         // the server's, sent with that frame (engine P1211)
		tg_pm_gravon = 1;
		m = seq - 1;
		cm = TG_PcClock(m);
		cm1 = TG_PcClock(m - 1);
		tg_pc_now = (cm < 0) ? 0 : cm;
		for (k = tg_pc_n - 1; k >= 0; k = k - 1)
		{
			if (cm < 0 || tg_pc[k * TG_PC_W + 1] > m)
			{
				TG_PcDrop(k);   // this chain re-adds it, or its clock base is gone
				continue;
			}
			if (tg_pc[k * TG_PC_W + 3] && tg_pc[k * TG_PC_W + 3] <= m)
			{
				TG_PcDrop(k);   // landed by m, on any piece: in the server's state already (review 1)
				continue;
			}
			o = tg_pc[k * TG_PC_W];
			if (tg_pc[k * TG_PC_W + 1] < m)
			if (cm1 >= 0)
			if (rint(io_delay[o] * 1000) - (cm1 - tg_pc[k * TG_PC_W + 2]) <= 0)
			{
				TG_PcDrop(k);   // landed by m though no replay saw it land
				continue;
			}
			tg_pc[k * TG_PC_W + 3] = 0;
		}
		if (tg_pc_now > 4194304)
		{
			// Rebase at 2^22 ms (70 min): +15 ms steps round once a float passes 2^24 (review 1).
			for (k = 0; k < tg_pc_n; k = k + 1)
				tg_pc[k * TG_PC_W + 2] = tg_pc[k * TG_PC_W + 2] - tg_pc_now;
			for (k = 0; k < 128; k = k + 2)
				tg_pc_clk[k] = tg_pc_clk[k] - tg_pc_now;
			tg_pc_now = 0;
		}
	}
	tg_pm_seq = seq;
	tg_pm_off = offset;

	// Zero-delay rows first, in birth order: on the server they are written at the edge, before
	// SV_PcTick's delayed landings, which therefore win a same-command tie (review 1). Then the
	// delayed ones as SV_PcTick picks them: earliest due (least left), ties oldest (review 2).
	for (pass = 0; pass < 2; pass = pass + 1)
	while (TRUE)
	{
		best = -1;
		bleft = 0;
		for (k = 0; k < tg_pc_n; k = k + 1)
		{
			if (tg_pc[k * TG_PC_W + 3])
				continue;
			o = tg_pc[k * TG_PC_W];
			if ((io_delay[o] > 0) != pass)
				continue;
			left = rint(io_delay[o] * 1000) - (tg_pc_now - tg_pc[k * TG_PC_W + 2]);
			if (left > 0)
				continue;
			if (best < 0 || (pass && left < bleft))
			{
				best = k;
				bleft = left;
			}
		}
		if (best < 0)
			break;
		k = best;
		o = tg_pc[k * TG_PC_W];
		tg_pc[k * TG_PC_W + 3] = seq;
		if (io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_TNAME)
		{
			tg_pm_name = io_tnv[o];     // the last one landing is the name this command's touches meet
			tg_pm_nameon = 1;
		}
		else if (io_inp[o] == IN_ADDOUT)
			tg_grav = io_gv[o];
		else
		{
			tg_pm_vel = FS_VsVelApply(tg_pm_vel, io_vsop[o], io_vsa[o], io_vsb[o]);
			tg_pm_velon = 1;
		}
		if (tg_cv_debug)
			print(sprintf("^5trig^7: seq %g pc row %g lands: %s\n", seq, o,
			              (io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_TNAME) ? sprintf("name '%s'", io_tnv[o]) :
			              (io_inp[o] == IN_ADDOUT) ? sprintf("gravity %g", io_gv[o])
			                                       : sprintf("velocity %v -> %v", vel, tg_pm_vel)));
	}

	if (!held)
		tg_pc_now = tg_pc_now + rint(seconds * 1000);
	k = (seq - 64 * floor(seq / 64)) * 2;
	tg_pc_clk[k] = tg_pc_now;   // a split command's later pieces overwrite it with more
	tg_pc_clk[k + 1] = seq;
};

// P2299: a replayed rename made on command seq: its touches (isend 0) or, seen from the next one on, its exits or a
// delayed row (isend 1, as SV_NameStatPrev stamps both).
void(string nm, float seq, float isend) TG_RouteRename =
{
	local string pre;
	tg_rl_end = isend;
	if (tg_rl_seq != seq || strcasecmp(tg_rl_name, nm))
	{
		pre = (tg_route_name == "") ? "" : strzone(tg_route_name);     // before: it can be tg_rl_name
		if (tg_rl_pre != "")
			strunzone(tg_rl_pre);
		if (tg_rl_name != "")
			strunzone(tg_rl_name);
		tg_rl_pre = pre;
		tg_rl_name = strzone(nm);
		tg_rl_seq = seq;
	}
	tg_rl_chain = tg_chainid;   // re-fired by this chain's replay
	tg_route_name = nm;
	tg_route_unk = FALSE;
};

void(float i, float ev, float seq) TG_IOFireEv =
{
	local float o, cs;
	local string pre;
	if (tg_ent[i].cx_to)
		CX_Fire(i, ev, seq);            // P3083
	for (o = 0; o < io_n; o = o + 1)
	{
		if (io_src[o] != i || io_ev[o] != ev)
			continue;
		if (ev == EV_JUMP && !(io_inp[o] == IN_ADDOUT && (io_parm[o] == IOP_BVEL || io_parm[o] == IOP_GRAV)))
			continue;		// an OnJump state row demoted what it aims at
		if (ev == EV_LAND && !(io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_TNAME))
			continue;		// P2714: and an OnLand one
		if (io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_GRAV)
		{
			// P1211: lands at the next pre-move (delay 0) or later, as SV_PcTick does
			if (TG_IOGravOK(o) && FS_IsActivator(io_tgt[o]))
				TG_PcAdd(o, seq);
			continue;
		}
		if (io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_BVEL)
		{
			// TG_IOOwnerBad kept this slot only if every such row is TG_IOBvelOK, and its
			// targets are the activator (other targets are no carrier of ours).
			if (tg_endexact && TG_IOBvelOK(o))
			if (FS_IsActivator(io_tgt[o]))
			if (!(ev == EV_END && tg_ent[i].tg_fboost && tg_ent[i].tg_rnwarp))      // P2714: a reset's SV_ClearCarrier wipes it
			{
				// P2478: the engine stores bvset / (1 + tick/2); a ported row's carrier stays whole,
				// as the server's SV_IOAddOutput keeps it, so the cash-out pays CS:S's 2015 for 2000.
				// P2484: so does every row on a map the server says is CS:S's (SV_BvCssMap).
				predmove_bvset = io_bv[o];
				if (io_bvcs[o] || serverkeyfloat("fs_bvcss"))
				{
					cs = serverkeyfloat("pm_ticrate");
					predmove_bvset = predmove_bvset * (1 + ((cs > 0) ? cs : PM_TICK) * 0.5);
				}
				predmove_bvsetflag = 1;
				if (tg_cv_debug)
					print(sprintf("^5trig^7: seq %g IO #%g %s -> basevelocity %v (bvset %v)\n", seq, i,
					              (ev == EV_START) ? "OnStartTouch" : (ev == EV_END) ? "OnEndTouch" : "OnJump",
					              io_bv[o], predmove_bvset));
			}
			continue;
		}
		if (io_inp[o] == IN_VSVEL)
		{
			if (TG_IOVsOK(o) && (ev == EV_START || ev == EV_END) && io_delay[o] > 0)
				TG_PcAdd(o, seq);       // P1211
			else if (TG_IOVsOK(o) && (ev == EV_START || ev == EV_END))
			{
				tg_vs_on = 1;
				tg_vs_op = io_vsop[o];
				tg_vs_a = io_vsa[o];
				tg_vs_b = io_vsb[o];
				if (tg_cv_debug)
					print(sprintf("^5trig^7: seq %g IO #%g %s -> script velocity, op %v\n", seq, i,
					              (ev == EV_START) ? "OnStartTouch" : "OnEndTouch", io_vsop[o]));
			}
			continue;
		}
		if (io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_TNAME)
		{
			if (tg_route_live && TG_RouteNameRow(o))
			{
				// SV_MapStateReset ends the warp's left triggers inline (SV_TouchRelocate), then clears the
				// name: their OnEndTouch rename never stands, whenever this mirror's grace fires it.
				if (ev == EV_END && tg_ent[i].tg_rnwarp)
					continue;
				if (io_delay[o] > 0)
				{
					if (tg_pcname)
						TG_PcAdd(o, seq);   // P2714: a server that runs them on the world's clock: the seed's
					continue;
				}
				TG_RouteRename(io_tnv[o], seq, ev == EV_END);
				if (tg_cv_debug)
					print(sprintf("^5trig^7: seq %g IO #%g sets route name '%s'\n", seq, i, tg_route_name));
				continue;
			}
			if (tg_ent[i].tg_fname && io_tnv[o] != "" && io_delay[o] == 0 && io_times[o] < 0)
			if (FS_IsActivator(io_tgt[o]))
			{
				if (tg_ent[i].tg_rnrow != o + 1 || tg_ent[i].tg_rnseq != seq)
				{	// P1563: a new rename by this slot, not one a replay re-fires
					pre = strzone(TG_NameFor(i, seq));   // the name it is judged on at this command
					if (tg_ent[i].tg_rnpre != "")
						strunzone(tg_ent[i].tg_rnpre);
					tg_ent[i].tg_rnpre = pre;
					tg_ent[i].tg_rnrow = o + 1;
					tg_rnany = tg_rnany | 1;
					tg_ent[i].tg_rnseq = seq;
					tg_ent[i].tg_rntn = crc16(FALSE, tg_myname);
				}
				tg_ent[i].tg_rnchain = tg_chainid;  // re-fired by this chain's replay
				if (tg_cv_debug)
					print(sprintf("^5trig^7: seq %g IO #%g renames the player '%s'\n", seq, i, io_tnv[o]));
			}
			continue;
		}
		if (io_inp[o] != IN_EN && io_inp[o] != IN_DIS)
			continue;
		if (io_delay[o] != 0)
			continue;
		// Printed only when the delivery actually reached a slot: the
		// cosmetic and non-slot rows would otherwise narrate every edge.
		if (TG_IOApply(o, seq) && tg_cv_debug)
			print(sprintf("^5trig^7: seq %g IO #%g %s -> %s '%s'\n", seq, i,
			              (ev == EV_START) ? "OnStartTouch" : "OnEndTouch",
			              (io_inp[o] == IN_EN) ? "Enable" : "Disable",
			              io_tgt[o]));
	}
};

// Patch 2730: slot i, owned and just entered, into the list of those in (ascending).
void(float i) TG_InAdd =
{
	local float j, k;

	for (j = 3 * TG_MAX + tg_inn; j > 3 * TG_MAX; j = j - 1)
	{
		k = tg_l[j - 1];
		if (k < i)
			break;
		tg_l[j] = k;
	}
	tg_l[j] = i;
	tg_inn = tg_inn + 1;
};

// SV_TriggerIOTouch's entry half.  Called where the server calls it: after
// the touch function's own gates, before the movement effect.
float(float i, float seq) TG_IOEdge =
{
	tg_io_seen[i]  = seq;
	tg_ent[i].tg_seenoff = predmove_offset;
	tg_io_stamp[i] = tg_io_tbase + tg_io_clock;
	tg_io_lastin[i] = seq;
	if (tg_io_in[i])
		return FALSE;
	tg_io_in[i]   = 1;
	if (tg_io_own[i])
		TG_InAdd(i);
	tg_io_endf[i] = 0;
	tg_ent[i].tg_rnwarp = FALSE;    // P2299: a stay of its own
	TG_IOFireEv(i, EV_START, seq);
	return TRUE;
};

void(float seq) TG_IOEndSweep =
{
	local float i, j, k, n;

	n = tg_inn;
	tg_inn = 0;
	for (j = 0; j < n; j = j + 1)
	{
		i = tg_l[3 * TG_MAX + j];
		k = 3 * TG_MAX + tg_inn;        // kept, unless it ends below
		tg_l[k] = i;
		tg_inn = tg_inn + 1;
		if (tg_io_seen[i] == seq)
		if (!tg_endexact || tg_ent[i].tg_seenoff == predmove_offset)
			continue;	// Patch 1025: the server reads touches per tick part (P893)
		if (tg_io_once[i] && tg_io_gated[i] && !TG_IOEff(i, seq))
		{
			// A spent once slot ends silently: the server's retired trigger fires no OnEndTouch.
			// A disabled trigger ends here like any other.
			tg_io_endf[i] = 1;
			tg_io_in[i]   = 0;
			tg_inn = tg_inn - 1;
			continue;
		}
		// ABSOLUTE command time, not chain-local: the chain restarts every
		// rendered frame, and a minimized window renders slower than the
		// command rate, so one chain can span MORE than the 0.05 s grace --
		// a chain-local clock fires END mid-chain and START-END oscillates
		// every frame (p338c, measured).  tg_io_tbase + tg_io_clock is the
		// same value for a given command on every replay pass, because the
		// base is the committed clock at the ack and the per-command msecs
		// re-add identically.
		if (!tg_endexact)
		if (tg_io_tbase + tg_io_clock - tg_io_stamp[i] <= TG_IO_GRACE)
			continue;
		tg_io_endf[i] = 1;
		tg_io_in[i]   = 0;
		tg_inn = tg_inn - 1;
		if (tg_cv_debug >= 2)
			print(sprintf("trig: seq %g #%g end edge\n", seq, i));
		TG_IOFireEv(i, EV_END, seq);
	}
};

// Patch 1025: TRUE when the last replay of command s (or the latest recorded command before it,
// within TG_RING - 1) ended at org -- the client's replay is the server's history, so its ring is.
float(float s, vector org) TG_RingTrusted =
{
	local float d, k;
	local vector o;

	for (d = 0; d < TG_RING; d = d + 1)
	{
		k = (s - d - TG_RING * floor((s - d) / TG_RING)) * 4;
		if (tg_orgring[k + 3] == s - d)
		{
			o_x = tg_orgring[k];
			o_y = tg_orgring[k + 1];
			o_z = tg_orgring[k + 2];
			tg_ringrow = k / 4;
			return vlen(o - org) < 1;
		}
	}
	return FALSE;
};

void(float s0) TG_IOCommit =
{
	local float e;
	for (e = 0; e < ior_n; e = e + 1)
		if (ior_seq[e] < s0)
		{
			tg_io_on[ior_slot[e]] = ior_val[e];
			if (ior_out[e] >= 0)
				io_fired[ior_out[e]] = io_fired[ior_out[e]] + 1;
		}
	ior_n = 0;
};

// P1238: a teleport the mirror leaves to the server lands the body on its destination a round trip
// late; keep where, so the prederror rules can tell that snap from a misprediction.
vector(float i) TG_RelTelePoint =
{
	return (tg_ent[i].absmin + tg_ent[i].absmax) * 0.5 + tg_reloff[i];
};

void(float i) TG_NoteServerTele =
{
	local float d, m;
	if (tg_sod_n >= TG_SOD_MAX)
		return;
	tg_sodl[tg_sod_n] = 0;
	if (tg_kind[i] == TG_RELTELE)
	{
		tg_sod[tg_sod_n] = TG_RelTelePoint(i);
		tg_sod_n = tg_sod_n + 1;
		return;
	}
	if (tg_kind[i] != TG_TELE)
		return;
	d = TT_Find(tg_target[i]);
	if (d < 0)
		return;
	// P1396: a landmark lands at destination + (body - landmark), so keep both (surf_bossfight's intro
	// shaft is 14 filtered landmark teleports); an unresolved landmark lands as a plain one, as TG_FireTeleport.
	m = -1;
	if (tg_landmark[i] != "")
		m = TT_Find(tg_landmark[i]);
	if (m >= 0)
	{
		tg_sodl[tg_sod_n]   = 1;
		tg_sodlm[tg_sod_n]  = tt_org[m];
		tg_sodmin[tg_sod_n] = tg_bmin[i];   // before the demotion inverts it
		tg_sodmax[tg_sod_n] = tg_bmax[i];
	}
	tg_sod[tg_sod_n] = tt_org[d];
	tg_sod_n = tg_sod_n + 1;
};

void(float i) TG_NoteServerMover =
{
	local float o, mv, d;
	if (tg_svmv_n >= TG_SVMV_MAX)
		return;
	mv = (tg_kind[i] == TG_TELE || tg_kind[i] == TG_RELTELE);
	if (!mv)
		for (o = 0; o < io_n; o = o + 1)
			if (io_src[o] == i && io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_PMOVE && FS_IsActivator(io_tgt[o]))
				mv = TRUE;
	if (!mv)
		return;
	tg_svmvmin[tg_svmv_n] = tg_bmin[i];         // before the demotion inverts it
	tg_svmvmax[tg_svmv_n] = tg_bmax[i];
	tg_svmvd[tg_svmv_n] = 0;
	if (tg_kind[i] == TG_TELE)
	{
		d = TT_Find(tg_target[i]);
		if (d >= 0)
		{
			tg_svmvdst[tg_svmv_n] = tt_org[d];
			tg_svmvd[tg_svmv_n] = 1;
		}
		for (o = 0; o < io_n; o = o + 1)
			if (io_inp[o] == IN_STATE && io_parm[o] == IOP_TARGET)
			if (TG_IOHits(o, i))
				tg_svmvd[tg_svmv_n] = 0;    // AddOutput target / SetRemoteDestination: not this destination
	}
	tg_svmv_n = tg_svmv_n + 1;
};

void(float i, float why) TG_DemoteIO =
{
	TG_NoteServerTele(i);           // P1238
	TG_NoteServerMover(i);          // P2300
	if (tg_kind[i] == TG_TELE || tg_kind[i] == TG_RELTELE) tg_c_tele = tg_c_tele - 1;
	else if (tg_kind[i] == TG_PUSH)  tg_c_push  = tg_c_push - 1;
	else if (tg_kind[i] == TG_SPEED) tg_c_speed = tg_c_speed - 1;
	else if (tg_kind[i] == TG_BARRIER) tg_c_barrier = tg_c_barrier - 1;
	else                             tg_c_event = tg_c_event - 1;
	if (why == TG_SK_DIS)
		tg_c_dis = tg_c_dis + 1;
	else
		tg_c_iodem = tg_c_iodem + 1;
	TG_Skip(why,
	        (tg_kind[i] == TG_TELE) ? "trigger_teleport" :
	        (tg_kind[i] == TG_RELTELE) ? "trigger_teleport_relative" :
	        (tg_kind[i] == TG_PUSH) ? "trigger_push" :
	        (tg_kind[i] == TG_SPEED) ? "trigger_setspeed" :
	        (tg_kind[i] == TG_BARRIER) ? "trigger_softbarrier" : "trigger_multiple",
	        tg_tname[i]);
	remove(tg_ent[i]);
	tg_ent[i]  = world;
	tg_kind[i] = 0;
	tg_bmin[i] = '1 1 1';
	tg_bmax[i] = '-1 -1 -1';
};

// Patch 892: a box slot takes its logic_auto's OnMapSpawn mins and maxs, as the server's AddOutput
// does a second after spawn; one without both is demoted.
void() TG_ShapeBoxes =
{
	local float i, gotlo, gothi;
	local vector lo, hi;
	local string nm;
	local entity row, nx;

	for (i = 0; i < tg_n; i = i + 1)
	{
		if (!tg_kind[i] || !tg_ent[i].tg_isbox)
			continue;
		nm = strtolower(tg_tname[i]);
		gotlo = gothi = 0;
		lo = hi = '0 0 0';
		for (row = tgs_head; row; row = row.tgs_next)
		{
			if (strcmp(row.tgs_tgt, nm))
				continue;
			if (row.tgs_ismin) { lo = row.tgs_val; gotlo = 1; }
			else               { hi = row.tgs_val; gothi = 1; }
		}
		if (!gotlo || !gothi)
		{
			TG_DemoteIO(i, TG_SK_NOBRUSH);
			continue;
		}
		setsize(tg_ent[i], lo, hi);
		tg_ent[i].solid = SOLID_TRIGGER;
		setorigin(tg_ent[i], tg_ent[i].origin);
		tg_bmin[i] = tg_ent[i].origin + lo;
		tg_bmax[i] = tg_ent[i].origin + hi;
		tg_c_box = tg_c_box + 1;
	}
	for (row = tgs_head; row; row = nx)
	{
		nx = row.tgs_next;
		strunzone(row.tgs_tgt);
		remove(row);
	}
	tgs_head = world;
};

// Brush submodel numbers are shared by the BSP on both sides. State arrives
// on the existing CSQC entity stream, including changes caused by OTHER
// players. The callback's REMOVE revokes readiness as well as enabled state.
void(float modelnum, float ready, float on) Trig_NetState =
{
	local float i;
	local string modelname;

	modelname = sprintf("*%g", modelnum);
	for (i = 0; i < tg_n; i = i + 1)
		if (tg_kind[i] == TG_PUSH || tg_kind[i] == TG_TELE || tg_kind[i] == TG_SPEED || tg_kind[i] == TG_BARRIER || tg_kind[i] == TG_EVENT)
			if (!strcmp(tg_ent[i].model, modelname))
			{
				if (tg_ent[i].tg_netready != ready || tg_ent[i].tg_neton != on)
					PE_Note(sprintf("gate #%g %s ready %g on %g", i, modelname, ready, on));
				tg_ent[i].tg_netready = ready;
				tg_ent[i].tg_neton = on;
				if (cvar("cl_trigdebug"))
					print(sprintf("trig: server gate #%g %s ready %g on %g\n",
					              i, modelname, ready, on));
			}
};

void() TG_IOResolve =
{
	local float s, o, pass, changed, ok, hit;

	if (io_over)
	{
		// The graph did not fit: every NAMED slot could be wired by a row
		// that was dropped, and every SD slot could have lost its enabler.
		// Unnamed slots survive -- outputs reach a slot only by targetname
		// or !self, and !self rows were kept while the table had room.
		for (s = 0; s < tg_n; s = s + 1)
			if (tg_kind[s] && (tg_tname[s] != "" || tg_sd[s]))
				TG_DemoteIO(s, TG_SK_IO);
	}

	for (s = 0; s < tg_n; s = s + 1)
		if (tg_kind[s] && TG_IOOwnerBad(s))
			TG_DemoteIO(s, TG_SK_IO);

	// Zero-delay gates are shared too. A push follows authoritative state,
	// not just this seat's output chain. Never widen a truncated graph.
	if (!io_over)
		for (s = 0; s < tg_n; s = s + 1)
			if (tg_kind[s] == TG_PUSH && !(tg_flags[s] & TG_SF_PUSH_ONCE) && !tg_ent[s].tg_isbox)
				for (o = 0; o < io_n; o = o + 1)
					if (io_inp[o] == IN_EN || io_inp[o] == IN_DIS)
						if (TG_IOHits(o, s))
							tg_ent[s].tg_netgate = 1;
	// P1196: a teleport only when a writer would demote it (its replayable ones still
	// predict through the ring, TG_IOEff). The server sends named brush teleports only,
	// and no zone-tool box (both pre-passes: it has no model to match).
	// P1743: a setspeed the same way (surf_classics' start boosters: OnEndTouch !self,Disable then
	// !self,Enable 1 s later); the server sends every one, named or not.
	if (!io_over)
		for (s = 0; s < tg_n; s = s + 1)
			if (((tg_kind[s] == TG_TELE && tg_tname[s] != "") || tg_kind[s] == TG_SPEED) && !tg_ent[s].tg_isbox)
				for (o = 0; o < io_n; o = o + 1)
					if (io_inp[o] == IN_EN || io_inp[o] == IN_DIS)
						if (!TG_IOMirrorOK(o))
							if (TG_IOHits(o, s))
								tg_ent[s].tg_netgate = 1;
	// P3082: a booster that switches itself, where the lobby sends its gate.
	tg_ppm = (serverkey("fs_ppmulti") == "1");
	tg_ppmwant = FALSE;
	for (s = 0; s < tg_n; s = s + 1)
		if (tg_kind[s] == TG_EVENT)
		if (TG_SelfBoost(s))
		{
			tg_ppmwant = TRUE;
			if (tg_ppm)
				tg_ent[s].tg_netgate = 1;
		}

	pass = 0;
	changed = TRUE;
	while (changed && pass < 16)
	{
		changed = FALSE;
		pass = pass + 1;
		for (s = 0; s < tg_n; s = s + 1)
		{
			if (!tg_kind[s])
				continue;
			hit = FALSE;
			for (o = 0; o < io_n; o = o + 1)
			{
				if (!TG_IOStateful(o) || TG_IOMirrorOK(o))
					continue;
				if (TG_IOHits(o, s))
				{
					// Only enabled state is networked; speed rewrites, names,
					// once retirement and player movement remain unmirrorable.
					if (tg_ent[s].tg_netgate)
						if (io_inp[o] == IN_EN || io_inp[o] == IN_DIS)
							continue;
					hit = TRUE;
					break;
				}
			}
			if (!hit && tg_sd[s] && !tg_ent[s].tg_netgate)
			{
				ok = FALSE;
				for (o = 0; o < io_n; o = o + 1)
					if (io_inp[o] == IN_EN && io_src[o] != s &&
					    TG_IOMirrorOK(o) && TG_IOHits(o, s))
					{
						ok = TRUE;
						break;
					}
				hit = !ok;
			}
			if (hit)
			{
				TG_DemoteIO(s, tg_sd[s] ? TG_SK_DIS : TG_SK_IO);
				changed = TRUE;
			}
		}
	}
	if (changed)
		print("^3trig: IO resolution did not converge in 16 passes\n");

	for (s = 0; s < tg_n; s = s + 1)
	{
		if (!tg_kind[s])
			continue;
		tg_io_on[s] = !tg_sd[s];
		// P1196: the touch pass reads TG_IOEff only on gated slots, so a gate whose
		// every writer is unmirrorable (no SD, no replayable row) has to be one.
		if (tg_ent[s].tg_netgate)
			tg_io_gated[s] = 1;
		if (tg_sd[s])
		{
			tg_c_sdok = tg_c_sdok + 1;
			tg_io_gated[s] = 1;
		}
		if (tg_io_once[s])
			tg_io_gated[s] = 1;	// the retirement rides the same gate
		for (o = 0; o < io_n; o = o + 1)
		{
			if (io_inp[o] != IN_EN && io_inp[o] != IN_DIS)
				continue;
			if (!TG_IOMirrorOK(o))
				continue;
			if (TG_IOHits(o, s))
				tg_io_gated[s] = 1;
			if (io_src[o] == s &&
			    (io_ev[o] == EV_START || io_ev[o] == EV_END))
				tg_io_own[s] = 1;
		}
		for (o = 0; o < io_n; o = o + 1)
			if (io_src[o] == s && io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_BVEL && TG_IOBvelOK(o))
				tg_io_own[s] = 1;   // Patch 1025
		for (o = 0; o < io_n; o = o + 1)
			if (io_src[o] == s && io_inp[o] == IN_VSVEL && TG_IOVsOK(o))
				tg_io_own[s] = 1;   // P1205: owned, so its touch state resets and START fires every entry (review 1)
		for (o = 0; o < io_n; o = o + 1)
			if (io_src[o] == s && io_inp[o] == IN_ADDOUT && io_parm[o] == IOP_GRAV && TG_IOGravOK(o))
				tg_io_own[s] = 1;   // P1211
		if (TG_RouteNameSource(s))
			tg_io_own[s] = 1;
		if (tg_io_own[s])
			tg_c_ioown = tg_c_ioown + 1;
		if (tg_io_gated[s])
			tg_c_iogated = tg_c_iogated + 1;
	}
};

// logic_auto's OnMapSpawn schedule, fired from Trig_Frame.  Unconditional
// and one-shot on both sides, so it writes the committed state directly --
// no ring, no sequences.
void() Trig_IOMapSpawn =
{
	local float o, s, anyexact, val;
	for (o = 0; o < io_n; o = o + 1)
	{
		if (io_ev[o] != EV_MAPSPAWN || io_src[o] != -3 || io_fired[o])
			continue;
		if (io_inp[o] != IN_EN && io_inp[o] != IN_DIS)
			continue;			// stateful others demoted their targets
		if (time < tg_iotime0 + io_delay[o])
			continue;
		io_fired[o] = 1;
		val = (io_inp[o] == IN_EN) ? 1 : 0;
		anyexact = FALSE;
		for (s = 0; s < tg_n; s = s + 1)
			if (tg_kind[s] && tg_tname[s] != "" &&
			    !strcmp(io_tgt[o], tg_tname[s]))
				anyexact = TRUE;
		for (s = 0; s < tg_n; s = s + 1)
		{
			if (!tg_kind[s] || tg_tname[s] == "")
				continue;
			if (anyexact ? !strcmp(io_tgt[o], tg_tname[s])
			             : !strcasecmp(io_tgt[o], tg_tname[s]))
			{
				tg_io_on[s] = val;
				tg_io_gated[s] = 1;
				if (cvar("cl_trigdebug"))
					print(sprintf("^5trig^7: OnMapSpawn +%gs %s '%s' -> #%g\n",
					              io_delay[o], val ? "Enable" : "Disable",
					              io_tgt[o], s));
			}
		}
	}
};

vector(vector a, vector b) TG_VMin =
{
	return [min(a_x, b_x), min(a_y, b_y), min(a_z, b_z)];
};

vector(vector a, vector b) TG_VMax =
{
	return [max(a_x, b_x), max(a_y, b_y), max(a_z, b_z)];
};

// Patch 2730: the slots near this sweep. The margin holds a round trip's travel, so the next commands and frames
// stay inside it; the comparisons are TG_PredictMove's own, against the wider box.
void(vector smin, vector smax) TG_NearBuild =
{
	local float i, m;
	local vector b0, b1;

	m = 512 + vlen(predmove_vel) * 0.25;
	tg_nearmn = smin - [m, m, m];
	tg_nearmx = smax + [m, m, m];
	tg_nearn = 0;
	for (i = 0; i < tg_n; i = i + 1)
	{
		if (!tg_kind[i])
			continue;                       // demoted to server-only at load
		b0 = tg_bmin[i];
		b1 = tg_bmax[i];
		if (tg_nearmn_x > b1_x || tg_nearmn_y > b1_y || tg_nearmn_z > b1_z)
			continue;
		if (tg_nearmx_x < b0_x || tg_nearmx_y < b0_y || tg_nearmx_z < b0_z)
			continue;
		tg_l[tg_nearn] = i;
		tg_nearn = tg_nearn + 1;
	}
};

// Patch 2730: the lists that hold for the map, at the end of its load.
void() TG_Lists =
{
	local float i;

	if (!tg_l)
		tg_l = memalloc(sizeof(float) * TG_MAX * 4);
	tg_ownn = tg_spdn = tg_inn = tg_nearn = 0;
	tg_nearmn = '1 1 1';            // holds no sweep: the first command builds it
	tg_nearmx = '-1 -1 -1';
	for (i = 0; i < tg_n; i = i + 1)
	{
		if (!tg_kind[i])
			continue;
		if (tg_io_own[i])
		{
			tg_l[TG_MAX + tg_ownn] = i;
			tg_ownn = tg_ownn + 1;
		}
		if (tg_kind[i] == TG_SPEED)
		{
			tg_l[2 * TG_MAX + tg_spdn] = i;
			tg_spdn = tg_spdn + 1;
		}
	}
};

/*
  The overlap probe: the player hull at the command's END position against
  ONE trigger's submodel -- a zero-length clip, which is exactly the server's
  test: player touches are dispatched by World_LinkEdict's World_TouchAllLinks
  AFTER the move (sv_user.c:8350), as World_ClipMoveToEntity(..., origin,
  mins, maxs, origin, ...) with every contents bit on a Source map (world.c,
  Patch 881; it was MASK_WORLDSOLID, which missed GRATE-only brushes) -- hence
  TG_Probe as the pass entity, whose hitcontentsmaski the trace takes.  The
  first cut swept [org0..org1] instead and measured the cost: a graze of a
  trigger edge that the server's endpoint test never saw fired the client
  alone, and one 203-unit prederr followed -- the snap-back this patch exists
  to end.  Parity beats completeness: if the server can miss a thin volume at
  speed, the client must miss it identically.
  `other` is the channel MOVE_OTHERONLY reads (csqc_world.g.other is bound to
  the QC global, pr_csqc.c), and the flags reach World_ClipMoveToEntity
  through PF_cs_tracebox's `nomonsters|MOVE_IGNOREHULL` parameter.
*/
// Patch 881: the pass entity for trigger probes; a trace takes its mask (world.c World_Move).
entity tg_probe;
entity() TG_Probe =
{
	if (!tg_probe)
	{
		tg_probe = spawn();
		tg_probe.hitcontentsmaski = -1i;
	}
	return tg_probe;
};

float(entity trig, vector o0, vector o1) TG_Overlaps =
{
	other = trig;
	tracebox(o1, predmove_mins, predmove_maxs, o1,
	         MOVE_TRIGGERS | MOVE_OTHERONLY, TG_Probe());
	return trace_startsolid || trace_allsolid || trace_fraction < 1;
};

/*
  trigger_teleport_touch, minus everything that is IO state or server-only:
  the noclip bypass, the health gate, the spawnflags default-on rule, the
  landmark/angle-snap/VelocityMode decisions and the one-unit destination
  lift, each with sv_entities.qc's own reasoning behind it.  No SV_TimerWarped
  and no SV_RecWarp here on purpose -- the timer and the evidence belong to
  the server's copy, and a client that wrote them would be writing them
  twice.
*/
// Mirror SV_ClearCarrier, including an earlier push in this touch pass.
void() TG_ClearCarrier =
{
	if (!tg_bvel_ok)
		return;
	tg_pusharmed = 0;
	tg_pushvec = '0 0 0';
	predmove_basevel = '0 0 0';
	predmove_bvfired = 0;
	predmove_bvset = '0 0 0';
	predmove_bvsetflag = 1;
	tg_carrier_cleared = 1;
};

float(float i, float seq) TG_FireTeleport =
{
	local float drow, mrow, snapang, hs, vmode;
	local vector newpos, dang;

	// SV_TeleportBypassed: noclip ALONE still teleports; noclip + jump is the
	// "I am flying to look at something" bypass.
	if ((predmove_pmtype == TG_PM_OLD_SPECTATOR ||
	     predmove_pmtype == TG_PM_SPECTATOR) && (predmove_buttons & TG_BUTTON_JUMP))
		return 0;
	if (getstatf(STAT_HEALTH) <= 0)
		return 0;
	// A key of exactly 0 means the map never wrote spawnflags: default ON.
	if (tg_flags[i] && !(tg_flags[i] & TG_SF_TELE_CLIENTS))
		return 0;

	// SV_TriggerIOTouch, where the server puts it: after the gates, before
	// the destination lookup -- "an output that renames the activator must
	// land while the activator is still where the map thinks it is."
	TG_IOEdge(i, seq);

	drow = TT_Find(tg_target[i]);
	if (drow < 0)
	{
		tg_c_nodest = tg_c_nodest + 1;
		return 0;
	}

	mrow = -1;
	if (tg_landmark[i] != "")
		mrow = TT_Find(tg_landmark[i]);

	if (mrow >= 0)
	{
		newpos  = tt_org[drow] + (predmove_org - tt_org[mrow]);
		snapang = (tg_uselm[i] > 0);
	}
	else
	{
		newpos  = tt_org[drow] + [0, 0, 1 - predmove_mins_z];   // P1596: SV_FeetToOrigin
		snapang = !(tg_flags[i] & TG_SF_TELE_KEEPANGLES);   // Patch 398: as sv_entities.qc
	}

	predmove_org = newpos;
	tg_teleseq   = seq;
	// "I did not travel here, I was put here" -- Source clears the ground
	// entity before moving you.
	predmove_onground = 0;

	if (snapang)
	{
		// Destinations are yaw markers; the server zeroes pitch and roll.
		dang = tt_ang[drow];   // through a temporary: `tt_ang[drow]_y` is not
		predmove_anglesnap = [0, dang_y, 0];   // a component expression (fteqcc)
		// Patch 401: predict the view snap only on an engine that reconciles it
		// exactly -- Patch 396 registers the command predangle_dump (1 = an engine
		// command; a cvar's ENGINE flag would not do: any `set` marks it user-made).
		// Older engines double or undo the snap at fps above cl_netfps; unpredicted,
		// the server's delta turns you 1 RTT late.
		if (checkcommand("predangle_dump") == 1)
			predmove_fixangle = 1;

		if (tg_snapv[i] != 0)           // P2224: absent (-1) is Momentum's default, on
		{
			hs = vlen([predmove_vel_x, predmove_vel_y, 0]);
			makevectors(predmove_anglesnap);
			predmove_vel = v_forward * hs + '0 0 1' * predmove_vel_z;
		}
	}

	// Landmark mode carries velocity through untouched; VelocityMode is the
	// non-landmark exit's only.
	if (mrow >= 0)
		return 1;

	vmode = tg_vmode[i];
	if (vmode == 1)
		predmove_vel = '0 0 0';
	else if (vmode == 2)
		predmove_vel = [0, 0, min(predmove_vel_z, 0)];
	else if (vmode == 3)
	{
		hs = tg_tspeed[i];
		if (hs <= 0)
			hs = vlen(predmove_vel);
		makevectors(tt_ang[drow]);
		predmove_vel = v_forward * hs;
	}
	if (vmode == 1 || vmode == 2 || vmode == 3)
		TG_ClearCarrier();
	return 1;
};

// P1238: trigger_teleport_relative_touch (sv_entities.qc): the box's centre plus teleportoffset, lifted 1
// only where that is solid, velocity zeroed, carrier cleared, off the ground, angles kept.  It fires on
// the command after a teleport lands inside it, as the server's touch does (Momentum's surf_frey_remake
// puts one round every destination).
float(float i, float seq) TG_FireRelTele =
{
	local vector p;
	if ((predmove_pmtype == TG_PM_OLD_SPECTATOR ||
	     predmove_pmtype == TG_PM_SPECTATOR) && (predmove_buttons & TG_BUTTON_JUMP))
		return 0;
	if (getstatf(STAT_HEALTH) <= 0)
		return 0;
	if (tg_flags[i] && !(tg_flags[i] & TG_SF_TELE_CLIENTS))
		return 0;
	TG_IOEdge(i, seq);
	p = TG_RelTelePoint(i) + [0, 0, -predmove_mins_z];   // P1596: SV_FeetToOrigin
	// As a hull: player clip too, and not cl_sprites' occluder copies (the server's server-side brush
	// entities have no copy here either).  The cl_lines.qc probe idiom.
	if (!tg_relprobe)
	{
		tg_relprobe = spawn();
		tg_relprobe.hitcontentsmaski = CONTENTBITS_BOXSOLID;
	}
	tracebox(p, predmove_mins, predmove_maxs, p, MOVE_NOMONSTERS | MOVE_MISSILE, tg_relprobe);
	if (trace_startsolid || trace_allsolid)
	{
		tracebox(p + '0 0 1', predmove_mins, predmove_maxs, p + '0 0 1', MOVE_NOMONSTERS | MOVE_MISSILE, tg_relprobe);
		if (!trace_startsolid && !trace_allsolid)
			p = p + '0 0 1';
	}
	predmove_org = p;
	predmove_vel = '0 0 0';
	predmove_onground = 0;
	tg_teleseq = seq;
	TG_ClearCarrier();
	return 1;
};

/*
  trigger_push_touch.  The once arm is an impulse ADD through
  SV_ClampImpulse's clamp; the continuous arm accumulates the carrier across
  overlapping pads within ONE command (server: it is cleared at
  the top of every command) and hands it to the engine, which folds it into
  the next command's pmove.basevelocity.
*/
float(float i, float seq) TG_FirePush =
{
	local vector dir, push;
	local float  spd, l;

	if (predmove_pmtype == TG_PM_OLD_SPECTATOR ||
	    predmove_pmtype == TG_PM_SPECTATOR)
		return 0;
	if (!(tg_flags[i] & (TG_SF_TRIGGER_CLIENTS | TG_SF_TRIGGER_ALL)))
		return 0;
	TG_IOEdge(i, seq);

	makevectors(tg_pushdir[i]);
	dir = v_forward;
	spd = tg_speed[i];
	if (!spd)
		spd = 100;

	if (tg_flags[i] & TG_SF_PUSH_ONCE)
	{
		// Reapply the first firing part on replay, never on a later split part.
		if (tg_onceseq[i] >= 0)
		{
			if (seq > tg_onceseq[i]) return 0;
			if (seq == tg_onceseq[i] && predmove_offset > tg_onceoffset[i]) return 0;
		}
		tg_onceseq[i] = seq;
		tg_onceoffset[i] = predmove_offset;

		if (dir_z > 0)
			predmove_onground = 0;

		push = dir * spd;
		l = vlen(push);
		if (l >= 400000)
			push = '0 0 0';               // Source discards the impulse
		else if (l > 4000)
			push = push * (4000 / l);     // k_flMaxEntitySpeed * 2
		predmove_vel = predmove_vel + push;
		return 1;
	}

	push = dir * spd;
	if (tg_pusharmed)
		push = push + tg_pushvec;

	// Tested AFTER the accumulate, on the net push: clear the ground flag and
	// lift one unit, or the ground check re-grounds the same command.
	if (push_z > 0 && predmove_onground)
	{
		predmove_onground = 0;
		predmove_org = predmove_org + '0 0 1';
	}

	// The native adapter applies bvset after the push queue. Do not let an
	// earlier teleport's clear erase a later push; the server arms it anew.
	if (tg_carrier_cleared)
	{
		predmove_bvsetflag = 0;
		tg_carrier_cleared = 0;
	}
	tg_pushvec   = push;
	tg_pusharmed = 1;
	predmove_basevel = push;
	predmove_bvfired = 1;
	return 1;
};

/*
  trigger_setspeed_touch, both dialects pre-resolved at load.  The enter-edge
  gate is sequence adjacency (see the header); EveryTick re-applies on every
  command like the server's every frame.
*/
float(float i, float seq) TG_FireSpeed =
{
	local vector vel, dir, aang;
	local float  enter, cur, hmode, vmode, hspeed, vspeed;

	if (predmove_pmtype == TG_PM_OLD_SPECTATOR ||
	    predmove_pmtype == TG_PM_SPECTATOR)
		return 0;
	TG_IOEdge(i, seq);

	if (tg_ssinseq[i] == seq)
	{
		if (!tg_ssevery[i]) return 0;         // enter-only, including later parts
		if (predmove_offset <= tg_ent[i].tg_sspartoffset) return 0;
	}
	enter = (tg_ssinseq[i] != seq && tg_ssinseq[i] != seq - 1);
	tg_ssinseq[i] = seq;
	tg_ent[i].tg_sspartoffset = predmove_offset;
	if (!enter && !tg_ssevery[i])
		return 0;

	hmode  = tg_sshmode[i];
	vmode  = tg_ssvmode[i];
	hspeed = tg_sshspeed[i];
	vspeed = tg_ssvspeed[i];

	vel = predmove_vel;
	cur = vlen([vel_x, vel_y, 0]);

	if (hmode != TG_SS_IGNORE)
	{
		if (hmode == TG_SSH_SETDIR)
		{
			aang = tg_ssang[i];
			makevectors([0, aang_y, 0]);   // YAW ONLY, per the FGD
			dir = v_forward;
		}
		else if (cur > 0)
			dir = normalize([vel_x, vel_y, 0]);
		else
		{
			makevectors([0, predmove_cmdangles_y, 0]);
			dir = v_forward;
		}

		if (hmode == TG_SS_INCREASE)       { if (cur < hspeed) cur = hspeed; }
		else if (hmode == TG_SS_DECREASE)  { if (cur > hspeed) cur = hspeed; }
		else                               cur = hspeed;

		vel_x = dir_x * cur;
		vel_y = dir_y * cur;
	}

	// Signed, not magnitude: increase/decrease are max()/min() on vel_z.
	if (vmode == TG_SSV_SET)             vel_z = vspeed;
	else if (vmode == TG_SS_INCREASE)    { if (vel_z < vspeed) vel_z = vspeed; }
	else if (vmode == TG_SS_DECREASE)    { if (vel_z > vspeed) vel_z = vspeed; }

	predmove_vel = vel;
	return 1;
};

// P2305: trigger_softbarrier_touch on each predicted piece that ran a mover tick (SB_Vel in sh_softbarrier.qc).
float(float i, float seq) TG_FireBarrier =
{
	local vector vel;

	if (predmove_pmtype == TG_PM_OLD_SPECTATOR ||
	    predmove_pmtype == TG_PM_SPECTATOR)
		return 0;
	if (!(tg_flags[i] & (TG_SF_TRIGGER_CLIENTS | TG_SF_TRIGGER_ALL)))
		return 0;
	if (getstatf(STAT_HEALTH) <= 0)
		return 0;                       // the server's touch skips the dead
	TG_IOEdge(i, seq);
	if (predmove_ticks == 0)
		return 0;                       // a 0-tick piece, as the server's sb_premt test (-1: an older engine, per command)
	vel = SB_Vel(tg_ent[i], predmove_vel, predmove_org);
	if (vel == predmove_vel)
		return 0;
	if (tg_cv_debug >= 2)
		print(sprintf("trig: seq %g barrier #%g ticks %g t %.4f f %.4f vz %.2f -> %.2f\n", seq, i, predmove_ticks, sb_t, sb_f,
		              predmove_vel_z, vel_z));
	predmove_vel = vel;
	return 1;
};

// P2707: the name in the seat stat.
string(string s) TG_RouteStatName =
{
	local float i;
	if (serverkey("fs_routename") != "2")
		return s;
	i = strstrofs(s, " ", 0);
	if (i < 0)
		return "";
	return substring(s, i + 1, strlen(s) - i - 1);
};

/*
  Chain-start seeding: on the chain's first command predmove_org0 is the
  acked position (after a warp op predicted at that command, its destination:
  Patch 1025's `base`), so a zero-length probe there answers "was the enter
  edge behind the chain" for every setspeed pad.  See the header essay.
*/
void(float row) BH_Seed;                // cl_bhop.qc, P3083
void(float row) BH_Save;
void(float seq, float ticks) BH_Step;
void() BH_Warp;
void() BH_Clear;
void() BH_Resolve;
void(string mdl, vector org, vector ang, string nm, string tgt, float sf, float lim, float land, float snap, float zero) BH_Add;
float bh_n;                             // its blocks

void(float seq) TG_ChainStart =
{
	local float i, j, k, probe, trust, held;
	local vector base;
	local string name;

	tg_route_pend = FALSE;
	if (tg_route_live)
	{
		name = getstats(STAT_FS_ROUTENAME);
		if (name != tg_route_stat)
		{
			if (tg_route_stat != "")
				strunzone(tg_route_stat);
			tg_route_stat = (name == "") ? "" : strzone(name);
			if (tg_route_old != "")
				strunzone(tg_route_old);
			tg_route_old = tg_route_seed;
			name = TG_RouteStatName(tg_route_stat);
			tg_route_seed = (name == "") ? "" : strzone(name);
			tg_route_at = (serverkey("fs_routename") == "2") ? stof(tg_route_stat) : 0;
		}
		// P2707: stats are the newest packet's, the state a chain starts from is often the packet's before it (every
		// frame that read one; always at low ping). Started from the name a pad has yet to give, the pad refuses its
		// own entry and never pays its exit (surf_tendies, 20 u).
		if (tg_route_at >= seq)
		if (tg_route_at < clientcommandframe + 64)      // else another connection's count
			tg_route_pend = TRUE;
		tg_route_name = tg_route_pend ? tg_route_old : tg_route_seed;
		tg_route_unk = FALSE;
		if (!tg_route_pend && tg_route_seed == "")
			TG_PcForgetNames(tg_route_at, seq);
		// The last chain's tg_chain0/tg_chainid/tg_chainspan, as the P1563 loop below. A changed stat is
		// resent once its loss is noticed: a round trip (+8, as WarpOp_DestMayFlip) bounds every hold.
		held = FALSE;
		if (tg_rl_seq)
		{
			if (tg_rl_seq >= tg_chain0 && tg_rl_seq <= tg_chain0 + tg_chainspan && tg_rl_chain != tg_chainid)
				tg_rl_seq = 0;      // that chain replayed its command and did not fire it
			else if (tg_rl_seq < seq)
			{
				if (tg_route_at > tg_rl_seq - !tg_rl_end || !strcasecmp(tg_route_seed, tg_rl_name))
					tg_rl_seq = 0;  // the stat has it (P2707: or was sent past it)
				else if (seq - tg_rl_seq <= tg_chainspan + 8)
				if (!strcasecmp(tg_route_seed, tg_rl_pre))
				{
					tg_route_name = tg_rl_name;
					held = TRUE;
				}
				if (!held)
					tg_rl_seq = 0;  // a third name, or past the window
			}
		}
	}

	// P1563: a rename the server has run (before seq) stands until *tn changes; later ones re-fire.
	if (tg_rnany & 1)
	for (i = 0; i < tg_n; i = i + 1)    // P1563: latches the last chain passed without re-firing
		if (tg_kind[i] && tg_ent[i].tg_rnrow)
		if (tg_ent[i].tg_rnseq >= tg_chain0 && tg_ent[i].tg_rnseq <= tg_chain0 + tg_chainspan)
		if (tg_ent[i].tg_rnchain != tg_chainid)
			tg_ent[i].tg_rnrow = 0;
	tg_chain0 = seq;                // P1563: TG_NameFor
	tg_chainid = tg_chainid + 1;
	tg_rttcmds = tg_chainspan;
	tg_chainspan = 0;

	// Acked IO events fold into the committed state; the speculative rest
	// is dropped and the replay re-derives it.  See THE IO MIRROR.
	TG_IOCommit(seq);
	tg_io_tbase = tg_io_tbase + tg_io_clock;
	tg_io_clock = 0;

	// Patch 1025: the in-state ring is the client's replay of the ack; trust it only where that
	// replay ended where the server's state now starts (an unpredicted reset or teleport did not).
	base = predmove_org0;
	if (tg_baseseq == seq)
		base = tg_baseorg;      // a warp op at seq has moved org0 already
	trust = FALSE;
	if (tg_endexact && tg_inring && tg_orgring)
		trust = TG_RingTrusted(seq - 1, base);

	if (tg_rnany & 2)
	for (j = 0; j < tg_ownn; j = j + 1)
	{
		i = tg_l[TG_MAX + j];
		if (tg_ent[i].tg_rnwarp && tg_ent[i].tg_rnwarp < seq)
		{
			// P2299: the op is acked with the body in it: the lobby's stay there began after the op, its END stands.
			other = tg_ent[i];
			tracebox(base, predmove_mins, predmove_maxs, base, MOVE_TRIGGERS | MOVE_OTHERONLY, TG_Probe());
			if (trace_startsolid || trace_allsolid || trace_fraction < 1)
				tg_ent[i].tg_rnwarp = 0;
		}
	}

	// CONTINUATION, PENDING END, OR FRESH ENTRY -- decided by
	// persistent stamps, because the chain restarts from the ack
	// EVERY rendered frame.  "Seed fresh" re-fires START a hundred
	// times a second; "seed from the probe" alone swallows the
	// START of a warp-in (a teleport chain landing inside an
	// enabler), which the server's empty touch-bits DO fire --
	// both measured by p338c.  tg_io_lastin survives the restart:
	// an overlap at or adjacent to the ack is the same continuous
	// stay, whose START is committed; a gap is a materialisation
	// and the edge is new.  A pending END (out at the ack, grace
	// not yet elapsed -- on localhost the ack lands INSIDE the
	// 0.05 s) survives too: in stays 1 and the persistent absolute
	// stamp lets the sweep finish the grace.  A gated-off slot
	// seeds fresh: the server's bits are empty for it as well, its
	// touch returning at the gate.  Under exact ends a trusted ring says.
	if (trust)
	{
		// Patch 1025: what the last replay of the ack left, as the server's touch bits
		// do; a probe cannot see a teleport's or a warp's exit, nor a Disable since.
		// Patch 2730: only the slots that are in, or were: nothing reads the others' stamps.
		for (j = 0; j < tg_inn; j = j + 1)
			tg_io_in[tg_l[3 * TG_MAX + j]] = 0;
		k = tg_ringrow * (TG_MAX + 1);
		tg_inn = tg_inring[k];
		for (j = 0; j < tg_inn; j = j + 1)
		{
			i = tg_inring[k + 1 + j];
			tg_l[3 * TG_MAX + j] = i;
			tg_io_in[i]    = 1;
			tg_io_endf[i]  = 0;
			tg_io_seen[i]  = seq - 1;
			tg_io_stamp[i] = tg_io_tbase;
		}
		if (tg_cv_debug >= 2)
			print(sprintf("trig: seed seq %g from the ring, %g in\n", seq, tg_inn));
	}
	else
	{
		tg_ringrow = -1;
		tg_inn = 0;
		for (j = 0; j < tg_ownn; j = j + 1)
		{
			i = tg_l[TG_MAX + j];
			tg_io_endf[i] = 0;
			tg_io_seen[i] = seq - 1;
			other = tg_ent[i];
			tracebox(predmove_org0, predmove_mins, predmove_maxs,
			         predmove_org0,
			         MOVE_TRIGGERS | MOVE_OTHERONLY, TG_Probe());
			probe = (trace_startsolid || trace_allsolid || trace_fraction < 1);
			if (tg_cv_debug >= 2)
				print(sprintf("trig: seed #%g seq %g probe %g eff %g lastin %g in %g\n",
				              i, seq, probe, TG_IOEff(i, seq), tg_io_lastin[i],
				              tg_io_in[i]));
			if (tg_io_in[i] && !probe && TG_IOEff(i, seq) && !tg_endexact)
			{
				// pending END: keep in + stamp.  Patch 1025: an exact end at the ack has
				// fired already (its carrier is in the engine's ring for that sequence).
			}
			else if (probe && TG_IOEff(i, seq) &&
			         tg_io_lastin[i] >= seq - 2)
			{
				tg_io_in[i]    = 1;
				tg_io_stamp[i] = tg_io_tbase;
			}
			else
			{
				tg_io_in[i]    = 0;
				tg_io_stamp[i] = 0;
			}
			if (tg_io_in[i])
			{
				k = 3 * TG_MAX + tg_inn;
				tg_l[k] = i;
				tg_inn = tg_inn + 1;
			}
		}
	}
	for (j = 0; j < tg_spdn; j = j + 1)
	{
		i = tg_l[2 * TG_MAX + j];
		other = tg_ent[i];
		tracebox(predmove_org0, predmove_mins, predmove_maxs, predmove_org0,
		         MOVE_TRIGGERS | MOVE_OTHERONLY, TG_Probe());
		if (trace_startsolid || trace_allsolid)
			tg_ssinseq[i] = seq - 1;     // inside at the ack: edge is history
		else
			tg_ssinseq[i] = -99999;
	}
	CX_Seed(seq, tg_ringrow);               // P3083
	BH_Seed(tg_ringrow);
};

void(float seat, float seq) WarpOp_PostMove;   // cl_warpop.qc, Patch 753

// P1563: the name slot i's filter is judged on at command seq. Its own predicted rename (TG_IOFireEv)
// stands from the command after it until *tn shows it acked, a third name while it is unacked, three
// round trips, or a replay that passed it without re-firing it; at or before that command its entry is
// judged on the name it had there (*tn can carry the rename one command before the ack, and a chain
// starting there would refuse its own entry and never pay the exit).
string(float i, float seq) TG_NameFor =
{
	local float r;
	local entity t;

	t = tg_ent[i];
	if (!t.tg_rnrow)
		return tg_myname;
	r = t.tg_rnrow - 1;
	if (crc16(FALSE, tg_myname) != t.tg_rntn)
	if (strcasecmp(tg_myname, io_tnv[r]))
	if (t.tg_rnseq >= tg_chain0)
	{
		t.tg_rnrow = 0;                 // a third name before its command is acked: the lobby's
		return tg_myname;               // (after the ack it can be a late older name: keep the latch)
	}
	if (seq <= t.tg_rnseq)
		return t.tg_rnpre;
	if (t.tg_rnseq >= tg_chain0 && t.tg_rnchain != tg_chainid)
	{
		t.tg_rnrow = 0;                 // this chain's replay passed its command and did not re-fire it
		return tg_myname;
	}
	if (t.tg_rnseq < tg_chain0)
	if (!strcasecmp(tg_myname, io_tnv[r]) || tg_chain0 - t.tg_rnseq > 3 * tg_rttcmds + 20)
	{
		t.tg_rnrow = 0;                 // published and acked, or not published in three round trips
		return tg_myname;
	}
	return io_tnv[r];
};

// A sampled overlap decision, not a server verdict. Track entry/change per
// slot across replays; a crowd of refusals cannot spend the firing budget.
#define TG_TN_FIRED 1
#define TG_TN_CONTEXT 2
#define TG_TN_WARP 3
#define TG_TN_NONAME 4
#define TG_TN_REFUSED 5
#define TG_TN_UNKNOWN 6
#define TG_TN_GATE 7
#define TG_TN_BYPASS 8
#define TG_TN_NODEST 9
.float tg_tnote_seq, tg_tnote_why;
float tg_tnote_fire, tg_tnote_skip;
void(float i, float seq, float why) TG_TeleNote =
{
	local entity e;
	local float changed, bits;
	if (tg_kind[i] != TG_TELE && tg_kind[i] != TG_RELTELE)
		return;
	e = tg_ent[i];
	if (seq < e.tg_tnote_seq)
		return;
	changed = (seq > e.tg_tnote_seq + 1 || why != e.tg_tnote_why);
	e.tg_tnote_seq = seq;
	e.tg_tnote_why = why;
	if (!changed)
		return;
	if (why == TG_TN_FIRED)
	{
		if (cltime < tg_tnote_fire) return;
		tg_tnote_fire = cltime + 0.25;
	}
	else
	{
		if (cltime < tg_tnote_skip) return;
		tg_tnote_skip = cltime + 0.25;
	}
	bits = e.tg_fname + 2 * tg_route_live + 4 * tg_route_unk + 8 * tg_io_gated[i]
	      + 16 * e.tg_netgate + 32 * e.tg_netready + 64 * e.tg_neton;
	PE_Note(sprintf("tele seq %.0f offset %g first %.0f slot %g kind %g why %g flags %g",
	                seq, predmove_offset, tg_chain0, i, tg_kind[i], why, bits));
};

void(float seq) GA_PredMove;           // cl_gameaudio.qc, P2223
void(float seq) Noclip_PredMove;       // cl_main.qc, P2227
void(float seat, float seq, float msec) TG_PredictMove;

void(float seq) RL_PostMove;         // cl_rocket.qc
void(float seat, float seq, float msec) CSQC_PredictPlayerMove =
{
	WarpOp_PostMove(seat, seq);
	if (!seat) Battle_PostMove(seq);    // P2979
	Noclip_PredMove(seq);               // before the triggers: their sweep is this command's path
	TG_PredictMove(seat, seq, msec);
	GA_PredMove(seq);                   // after them: a pad that cancels a jump cancels its cue
	RL_PostMove(seq);                   // the body this command left, for a rocket on the next one
};

void(float seat, float seq, float msec) TG_PredictMove =
{
	local float i, j, n, hit, k, hadroute, nodest, stay, kept, ticks, ctxmode;
	local vector smin, smax, org1, b0, b1;

	if (!cvar("cl_triggers")) return;
	if (!tg_n && !bh_n) return;
	ticks = predmove_ticks;
	ctxmode = (cx_n && tg_endexact && tg_bvel_ok) ? 2 : 1;      // P3083
	tg_cv_debug = cvar("cl_trigdebug");
	if (tg_c_fname)
	{
		tg_myname = getplayerkeyvalue(player_localnum, "*tn");   // P1405
		tg_tnlive = (serverkey("fs_tn") == "1");                 // a lobby without it: the server's, as before
	}

	hadroute = tg_route_live;
	tg_route_live = (!io_over && (serverkey("fs_routename") == "1" || serverkey("fs_routename") == "2"));
	tg_pcname = (serverkey("fs_pcname") == "1");
	if (hadroute != tg_route_live || seq < tg_lastseq || (seq == tg_lastseq && predmove_offset <= tg_lastoffset))
		TG_ChainStart(seq);
	if (tg_route_pend)
	if (seq > tg_route_at)
	{	// P2707: before the warp below, which can be this command's. A name given by an exit on the stat's own command
		// comes a packet later (the lobby runs a command's exits as the next begins): this replay's own stands till then.
		if (!tg_rl_end || tg_rl_seq != tg_route_at || tg_rl_chain != tg_chainid || strcasecmp(tg_route_seed, tg_rl_pre))
			tg_route_name = tg_route_seed;
		tg_route_unk = FALSE;
		tg_route_pend = FALSE;
	}
	if (tg_route_wseq == seq)
	{
		// P2299: SV_MapStateReset clears the name on a warp, a stage restart keeps it and a load restores
		// the save's: unknown until a replayed rename at the destination or a seed past the op.
		tg_route_wseq = -1;
		BH_Warp();
		cx_has = 0;                 // P3083: a reset clears the contexts, a stage restart keeps them, a load brings its own
		cx_unk = tg_route_wclean ? 0 : 4095;
		if (seq > cx_last)
			cx_last = seq;
		tg_rl_seq = 0;              // a rename before the warp says nothing about the name after it
		if (tg_route_wclean && tg_route_live && serverkey("fs_resetname") != "")
			TG_RouteRename(substring(serverkey("fs_resetname"), 1, -1), seq, TRUE);     // P3084: as SV_MapStateReset
		else
		{
			tg_route_name = "";
			tg_route_unk = TRUE;
		}
		TG_PcDropNames(seq);
		tg_pm_nameon = 0;
		// A stay the warp takes the body out of ended at the op on the lobby (SV_TouchRelocate): its END rename
		// is wiped. One the body is in after this command's move (the lobby's first touch there) goes on here,
		// and its later END stands. A blind op has not moved the body here: every stay is the warp's.
		for (j = 0; j < tg_inn; j = j + 1)
		{
				i = tg_l[3 * TG_MAX + j];
				k = TRUE;
				if (!tg_route_wblind)
				{
					other = tg_ent[i];
					tracebox(predmove_org, predmove_mins, predmove_maxs, predmove_org,
					         MOVE_TRIGGERS | MOVE_OTHERONLY, TG_Probe());
					k = !(trace_startsolid || trace_allsolid || trace_fraction < 1);
				}
				if (k)
				{
					tg_ent[i].tg_rnwarp = seq;
					tg_rnany = tg_rnany | 2;
				}
		}
	}
	if (tg_pm_nameon)
	{	// P2714: SV_PcTick, before this command's move; after TG_ChainStart, which seeds the name on a chain's first
		tg_pm_nameon = 0;
		if (tg_route_live)
			TG_RouteRename(tg_pm_name, seq - (predmove_offset <= 0), TRUE);     // a later piece: SV_NameStatPrev stamps seq
	}
	if (seq - tg_chain0 > tg_chainspan)
		tg_chainspan = seq - tg_chain0;     // P1563: the round trip, for TG_NameFor's hold
	tg_lastseq = seq;
	tg_lastoffset = predmove_offset;
	tg_io_clock = tg_io_clock + msec;

	// One-shot proof of life for the headless tests: it appears exactly once
	// against a remote server, and on a listen server unless cl_predict_listen 0
	// gates the hook off there (Patch 862).
	if (!tg_hookseen)
	{
		tg_hookseen = 1;
		print(sprintf("trig: prediction hook alive (seq %g, %g triggers)\n",
		              seq, tg_n));
	}

	tg_pmins = predmove_mins;
	tg_pmaxs = predmove_maxs;

	/*
	  PATCH 410: UNCONDITIONAL, because the server's is (sv_entities.qc's
	  `pl.run_basevel_armed = FALSE`, whose comment ends "Drop it and a push
	  compounds forever").  This mirror dropped it, and it compounded.

	  The accumulator exists to sum OVERLAPPING pads within one command -- it is
	  written and re-read inside the trigger loop below, and nothing outside this
	  function reads it -- so a per-command clear keeps that sum and kills
	  everything else.  Keying it on `seq` instead assumed one hook call per
	  sequence, and the engine makes two kinds of repeat call: CL_PredictUsercmd
	  splits any command over 50 ms and recurses with the SAME sequence, and the
	  pt_extrap=2 branch re-runs the last replayed command verbatim.  Each repeat
	  folded the previous call's push into the new one, so the mirror rode
	  n x 3000 u/s where the server rode 1 x 3000.

	  MEASURED, surf_666 bonus 3 (the player's own prederr log, 15 consecutive
	  acked commands): the error vector divided by one command of the pad's
	  ramp-clipped carrier, (0, 36, 18) u at pm_ticrate 0.015, gives
	  9,7,9,8,8,8,9,0,8,0,8,0,8,0,-1 -- integers on both components to three
	  decimals, and dx exactly 0.0 on all fifteen.  A client simply running
	  ahead in TIME would have shown 2.007 u of x error per command; there is
	  none, so the offset is parallel to the CARRIER, not to the trajectory.
	  That is also what rules out Patch 403's run_startcap, which was blamed for
	  this in commit 341341b: the server was doing 3243 u/s past a cap of 290.

	  P924 supplies a read-only logical-input offset: increasing offsets at the
	  same sequence continue a split, rather than starting another replay. The
	  once arm and IO chain-start test use that distinction above.
	*/
	tg_pusharmed = 0;
	tg_pushvec   = '0 0 0';
	tg_carrier_cleared = 0;

	// The sweep's bounding box, for the cheap reject.  org1 is latched
	// BEFORE any fire: a teleport rewrites predmove_org mid-pass and the
	// remaining probes of this command must still test the path actually
	// travelled, not a line to wherever the first pad put us.
	org1 = predmove_org;
	smin = TG_VMin(predmove_org0, org1) + predmove_mins;
	smax = TG_VMax(predmove_org0, org1) + predmove_maxs;
	if (smin_x < tg_nearmn_x || smin_y < tg_nearmn_y || smin_z < tg_nearmn_z ||
	    smax_x > tg_nearmx_x || smax_y > tg_nearmx_y || smax_z > tg_nearmx_z)
		TG_NearBuild(smin, smax);

	n = tg_nearn;
	for (j = 0; j < n; j = j + 1)
	{
		i = tg_l[j];
		b0 = tg_bmin[i];
		b1 = tg_bmax[i];
		if (smin_x > b1_x || smin_y > b1_y || smin_z > b1_z)
			continue;
		if (smax_x < b0_x || smax_y < b0_y || smax_z < b0_z)
			continue;
		if (!TG_Overlaps(tg_ent[i], predmove_org0, org1))
			continue;
		if (tg_ent[i].tg_fctx && tg_ctx_live)
		{
			tf_ctxmode = ctxmode;
			hit = TF_EvalD(tg_filtidx[i], 0);       // P3083: passes only on contexts this mirror follows
			tf_ctxmode = 0;
			if (hit != TFR_PASS)
			{
				TG_TeleNote(i, seq, hit == TFR_FAIL ? TG_TN_REFUSED : TG_TN_CONTEXT);
				continue;
			}
		}
		kept = FALSE;
		if (tg_ent[i].tg_fname)
		{
			// SV_TouchFilter keeps a refused toucher that is already inside: its OnEndTouch still comes (P1563 events,
			// P2714 a push that renames), and no second OnStartTouch.
			stay = (tg_io_in[i] && (tg_kind[i] == TG_EVENT || tg_io_own[i]));
			// P2299: the seat's stat seeds it at the ack, as the rows ran (*tn rides the reliable channel:
			// surf_sofia's `other_name` reached a 330 ms client 2 s late and fired a teleport the lobby refused).
			if (tg_route_live)
			{
				if (tg_route_unk)
				if (!stay)
				{
					TG_TeleNote(i, seq, TG_TN_WARP);
					if (tg_cv_debug >= 2)
						print(sprintf("trig: seq %g #%g name unknown after a warp\n", seq, i));
					continue;
				}
				tf_rtname = tg_route_name;
			}
			else if (!tg_tnlive || (tg_kind[i] != TG_EVENT && tg_io_own[i]) || tg_ent[i].tg_fboost)     // P2714: these need the stat
			{
				TG_TeleNote(i, seq, TG_TN_NONAME);
				continue;
			}
			else
				tf_rtname = TG_NameFor(i, seq);
			tf_rtmode = 1;
			tf_ctxmode = tg_ctx_live ? ctxmode : 1;
			hit = TF_EvalD(tg_filtidx[i], 0);
			kept = (hit != TFR_PASS || (tg_route_live && tg_route_unk));
			tf_rtmode = 0;
			tf_ctxmode = 0;
			if (kept && !stay)
			{
				TG_TeleNote(i, seq, hit == TFR_UNKNOWN ? TG_TN_UNKNOWN : TG_TN_REFUSED);
				if (tg_cv_debug >= 2)
					print(sprintf("trig: seq %g #%g name '%s' refused\n", seq, i, tf_rtname));
				continue;
			}
		}

		// The server's gate: a disabled trigger_teleport returns at its
		// StartDisabled check before the IO touch, and a disabled push or
		// setspeed is SOLID_NOT and never dispatched at all.  Either way:
		// no effect and no edge state while gated off.
		if (tg_io_gated[i] && !TG_IOEff(i, seq))
		{
			TG_TeleNote(i, seq, TG_TN_GATE);
			continue;
		}

		if (tg_kind[i] == TG_EVENT)
		{
			// trigger_multiple_touch: health gate, IO touch, and the
			// trigger_once retirement.  No noclip gate, no spawnflags gate:
			// the server checks neither on this class.
			if (getstatf(STAT_HEALTH) > 0)
			{
				if (TG_IOEdge(i, seq) && tg_io_once[i])
					TG_IOPush(i, 0, seq, -1);   // spent for this seat
				if (!kept && tg_bvel_ok && tg_endexact)
				if (!predmove_wasground && predmove_onground)
					TG_IOFireEv(i, EV_LAND, seq);   // P2714: SV_TriggerIOTouch
			}
			continue;
		}

		if (kept && (tg_kind[i] == TG_TELE || tg_kind[i] == TG_RELTELE))
		{
			// P2975 review: refused with the player inside (it renamed them on the way in): still inside, no teleport.
			// SV_TeleportBypassed (noclip and jump) comes before its filter, so there the stay ends.
			hit = 0;
			if (!((predmove_pmtype == TG_PM_OLD_SPECTATOR || predmove_pmtype == TG_PM_SPECTATOR) && (predmove_buttons & TG_BUTTON_JUMP)))
				TG_IOEdge(i, seq);
			TG_TeleNote(i, seq, TG_TN_REFUSED);
		}
		else if (tg_kind[i] == TG_TELE || tg_kind[i] == TG_RELTELE)
		{
			nodest = tg_c_nodest;
			if (tg_kind[i] == TG_TELE)
				hit = TG_FireTeleport(i, seq);
			else
				hit = TG_FireRelTele(i, seq);
			TG_TeleNote(i, seq, hit ? TG_TN_FIRED : (tg_c_nodest != nodest ? TG_TN_NODEST : TG_TN_BYPASS));
		}
		else if (tg_kind[i] == TG_SPEED)
			hit = TG_FireSpeed(i, seq);
		else if (tg_kind[i] == TG_BARRIER)
			hit = TG_FireBarrier(i, seq);
		else if (kept)
		{
			hit = 0;
			if (predmove_pmtype != TG_PM_OLD_SPECTATOR && predmove_pmtype != TG_PM_SPECTATOR)
				TG_IOEdge(i, seq);
		}
		else
			hit = TG_FirePush(i, seq);

		if (hit)
			PE_TrigFired(i, seq);
		if (hit && tg_cv_debug)
			print(sprintf("^5trig^7: seq %g trig #%g kind %g fired (org %v vel %v)\n",
			              seq, i, tg_kind[i], predmove_org, predmove_vel));
	}
	predmove_ticks = -1;            // P2305: unwritten by an engine before it

	// Patch 1025: OnJump, as SV_TriggerJumpEdge in the next PreThink: grounded before this move,
	// not after it, rising; before the end sweep, so a trigger the jump just left still counts.
	if (tg_bvel_ok && tg_endexact && predmove_wasground)
	if (!predmove_onground && predmove_vel_z > 0)
		for (j = 0; j < tg_inn; j = j + 1)
		{
			i = tg_l[3 * TG_MAX + j];
			if (TG_IOEff(i, seq))
				TG_IOFireEv(i, EV_JUMP, seq);
		}

	TG_IOEndSweep(seq);
	if (tg_vs_on)                   // P1205: where the server applies it (SV_VsVelPost)
	{
		if (tg_cv_debug)
			print(sprintf("^5trig^7: seq %g script velocity %v -> %v\n", seq, predmove_vel,
			              FS_VsVelApply(predmove_vel, tg_vs_op, tg_vs_a, tg_vs_b)));
		predmove_vel = FS_VsVelApply(predmove_vel, tg_vs_op, tg_vs_a, tg_vs_b);
		tg_vs_on = 0;
	}
	BH_Step(seq, ticks);            // P3083: SV_BhopFrame, in PlayerPostThink
	if (tg_endexact && tg_inring && tg_orgring)
	{
		i = seq - TG_RING * floor(seq / TG_RING);
		BH_Save(i);
		if (cx_n)
			cx_ring[i] = cx_has + 4096 * cx_unk;
		k = i * 4;
		tg_orgring[k]     = predmove_org_x;
		tg_orgring[k + 1] = predmove_org_y;
		tg_orgring[k + 2] = predmove_org_z;
		tg_orgring[k + 3] = seq;
		k = i * (TG_MAX + 1);
		tg_inring[k] = tg_inn;
		for (j = 0; j < tg_inn; j = j + 1)
			tg_inring[k + 1 + j] = tg_l[3 * TG_MAX + j];
	}
};

/*
  THE LOAD.  A sixth independent walk of the entity lump (decals, sprites,
  fog, emitters and soundscapes are the other five), from the same hook and
  for the same reason: CSQC_WorldLoaded is the engine's own "the entity lump
  is now readable" point.  Keys are lowercased once and matched against the
  lowercase spelling, which folds the dual-spelling pairs SV_Key2 exists for
  ("Speed"/"speed", "VelocityMode"/"velocitymode") into one comparison --
  safe because no class in scope writes both spellings of one key with
  different values.

  The tri-state keys (UseLandmarkAngles, snapvelocitytodestangles) are the
  exception that proves the rule: ABSENT and "0" are different decisions
  (SV_KeyTri's whole essay), so they are tracked as seen/unseen rather than
  folded into a zeroed float.
*/
void() Trig_LoadForMap =
{
	local string tok, key, cn, mdl;
	local string target, landmark, filt, tname, uselm_s, snapv_s, farg, tparent, master;
	local vector org, ang, pushdir, ssang, ssdir, cvdir, reloff, gsdir;
	local float  spawnflags, disabled, vmode, lmode, tspeed, speed;
	local float  hmode, hs, hsmode, vsmode, hsp, vsp, ssstrict;
	local float  negu, negl, ftype, fi, r;
	local float  keeph, keepv, hsamount, vsamount, onthink, interval, everytick;
	local float  kind, i, opened, pend0, waitk, box, ported, cpend0, bhlim, bhland, bhzero, bhsnap, bhsol;
	local string rctx;
	local entity e;

	// free the previous map's probe edicts
	for (i = 0; i < tg_n; i = i + 1)
		remove(tg_ent[i]);
	tg_n = 0;
	tg_ownn = tg_spdn = tg_inn = tg_nearn = tg_rnany = 0;
	Conveyor_Clear();
	tt_n = 0;
	tg_lastseq = tg_lastoffset = -1;
	// Entity loading can precede serverinfo. Own the rename rows now; enable
	// the replay only once the server advertises the matching snapshot stat.
	tg_route_live = FALSE;
	if (tg_route_seed != "")
		strunzone(tg_route_seed);
	if (tg_route_old != "")
		strunzone(tg_route_old);
	if (tg_route_stat != "")
		strunzone(tg_route_stat);
	tg_route_seed = tg_route_name = tg_route_old = tg_route_stat = "";
	tg_route_at = 0;
	tg_route_pend = FALSE;
	tg_route_unk = FALSE;
	tg_route_wseq = -1;
	tg_rl_seq = 0;
	if (tg_rl_pre != "")
		strunzone(tg_rl_pre);
	if (tg_rl_name != "")
		strunzone(tg_rl_name);
	tg_rl_pre = tg_rl_name = "";

	tg_teleseq = 0;
	tg_tnote_fire = tg_tnote_skip = 0;
	tg_pusharmed = 0;
	tg_hookseen = 0;
	tg_c_tele = tg_c_push = tg_c_speed = tg_c_barrier = 0;
	predmove_ticks = -1;
	tg_c_filt = tg_c_dis = tg_c_over = tg_c_nodest = 0;
	tg_c_fname = 0;                 // P1405
	tg_c_filtok = 0;
	tg_c_fctx = 0;
	tg_ctx_live = (serverkey("fs_contexts") != "0");    // Patch 1037: the first replay precedes Trig_Frame
	tg_grav_srv = (serverkey("fs_grav") == "1");
	tf_n = 0;
	tf_over = 0;
	tf_clsdyn = tf_ctspawn = tf_tspawn = 0;
	tg_sk_n = 0;
	tg_needload = 0;
	tg_lody = (serverkey("fs_lody") == "1" && serverkey("map") == "surf_lodypreview");
	tg_gs = (serverkey("*bspversion") == "30");
	io_n = 0;
	io_over = 0;
	tg_ppm = tg_ppmwant = FALSE;            // P3082
	BH_Clear();                             // P3083
	cx_n = cxr_n = cx_want = cx_bad = cx_lost = cx_has = cx_unk = cx_statbits = 0;
	cx_last = -99999;
	if (cx_stat != "")
		strunzone(cx_stat);
	cx_stat = "";
	tg_pc_rows = tg_pc_n = tg_pc_now = 0;   // P1211
	tg_pm_gravon = tg_pm_seq = tg_pm_off = 0;
	if (tg_pc_clk)
		for (i = 0; i < 128; i = i + 1)
			tg_pc_clk[i] = -1;
	tgs_head = world;
	tg_c_box = 0;
	ior_n = 0;
	ior_lost = 0;
	tg_io_clock = 0;
	tg_io_tbase = 0;
	tg_iotime0 = time;
	tg_bvel_ok = checkextension("FTESURF_PREDICT_BVSET");
	tg_io_esc = chr2str(27);
	tg_c_event = tg_c_iodem = tg_c_sdok = tg_c_ioown = tg_c_iogated = 0;
	tg_sod_n = 0;                   // P1238
	tg_svmv_n = 0;                  // P2300

	Tpl_ClLoad(TRUE);               // P1425: before this walk (it resets the lump tokens)
	Lump_Walk("", "trigger_* filter_* func_conveyor func_bhop info_player_counterterrorist info_player_terrorist @named @io");
	opened = FALSE;
	while ((tok = getentitytoken()) != "")
	{
		if (tok != "{")
			continue;
		opened = TRUE;

		cn = mdl = "";
		target = landmark = filt = tname = uselm_s = snapv_s = farg = tparent = master = "";
		org = ang = pushdir = ssang = ssdir = cvdir = reloff = '0 0 0';
		spawnflags = disabled = vmode = lmode = tspeed = speed = 0;
		hmode = hs = hsmode = vsmode = hsp = vsp = ssstrict = 0;
		keeph = keepv = hsamount = vsamount = 0;
		onthink = interval = everytick = 0;
		negu = negl = ftype = 0;
		pend0 = io_n;
		cpend0 = cxr_n;
		rctx = "";
		bhlim = bhland = bhzero = bhsol = 0;
		bhsnap = TRUE;
		waitk = ported = 0;
		for (fi = 0; fi < 8; fi = fi + 1)
			tg_p_subu[fi] = tg_p_subl[fi] = "";

		while ((key = getentitytoken()) != "" && key != "}")
		{
			tok = getentitytoken();

			// The server's output capture rule, exactly: ED_ParseUnknownEpair
			// takes keys whose RAW spelling starts with "On" -- case-
			// sensitive, like every other key the engine binds, so a capital
			// "OnThink" is an (inert) output there and never the setspeed
			// dialect key.  Skipping the field matching below for these is
			// the same decision from the other side.
			if (substring(key, 0, 2) == "On")
			{
				TG_IOParse(key, tok);
				continue;
			}

			// The filter keys ED_ParseEdict matches CASE-SENSITIVELY, in both
			// spellings where the server declares both (SV_KeyS2 prefers the
			// capital one; filtertype exists lowercase only).  Captured raw,
			// before the lowercase pass below erases the distinction.
			if (key == "Negated")
				negu = stof(tok);
			else if (key == "negated")
				negl = stof(tok);
			else if (key == "filtertype")
				ftype = stof(tok);
			// P3083: a func_bhop's, spelled as the server binds them
			else if (key == "TimeLimit")
				bhlim = stof(tok);
			else if (key == "LandingLimit")
				bhland = stof(tok);
			else if (key == "ResetVelocityOnTeleport")
				bhzero = stof(tok);
			else if (key == "UseDestinationAngles")
				bhsnap = (tok == "" || stof(tok) != 0);
			else if (key == "Solidity" || key == "solidity")
				bhsol = stof(tok) ? stof(tok) : bhsol;
			else if (strlen(key) == 8 &&
			         (substring(key, 0, 6) == "Filter" ||
			          substring(key, 0, 6) == "filter"))
			{
				fi = stof(substring(key, 6, 2)) - 1;
				if (fi >= 0 && fi < 8)
				{
					if (substring(key, 0, 1) == "F")
						tg_p_subu[fi] = tok;
					else
						tg_p_subl[fi] = tok;
				}
			}

			key = strtolower(key);

			if      (key == "classname")              cn       = tok;
			else if (key == "model")                  mdl      = tok;
			else if (key == "origin")                 org      = stov(tok);
			else if (key == "angles")                 ang      = stov(tok);
			else if (key == "targetname")             tname    = tok;
			else if (key == "parentname")             tparent  = tok;
			else if (key == "target")                 target   = tok;
			else if (key == "landmark")               landmark = tok;
			else if (key == "teleportoffset")         reloff   = stov(tok);   // P1238
			else if (key == "spawnflags")             spawnflags = stof(tok);
			else if (key == "startdisabled")          disabled = stof(tok);
			else if (key == "filtername")             filt     = tok;
			else if (key == "filterclass" || key == "filterteam") farg = tok;
			else if (key == "responsecontext")        rctx     = tok;         // P3083
			else if (key == "uselandmarkangles")      uselm_s  = tok;
			else if (key == "snapvelocitytodestangles") snapv_s = tok;
			else if (key == "velocitymode")           vmode    = stof(tok);
			else if (key == "mode")                   lmode    = stof(tok);   // P2224: Momentum 0.8's
			else if (key == "setspeed")               tspeed   = stof(tok);
			else if (key == "pushdir")                pushdir  = stov(tok);
			else if (!strcmp(key, "movedir"))          cvdir    = stov(tok);
			else if (key == "speed")                  speed    = stof(tok);
			// setspeed, new (shipped-FGD) dialect
			else if (key == "horizontalspeedmode")    hsmode   = stof(tok);
			else if (key == "horizontalspeed")        hsp      = stof(tok);
			else if (key == "horizontalspeedangle")   ssang    = stov(tok);
			else if (key == "verticalspeedmode")      vsmode   = stof(tok);
			else if (key == "verticalspeed")          vsp      = stof(tok);
			else if (key == "strictmode")             ssstrict = stof(tok);
			// setspeed, old (this tree's momentum.fgd) dialect
			else if (key == "keephorizontalspeed")    keeph    = stof(tok);
			else if (key == "keepverticalspeed")      keepv    = stof(tok);
			else if (key == "horizontalspeedamount")  hsamount = stof(tok);
			else if (key == "verticalspeedamount")    vsamount = stof(tok);
			else if (key == "direction")              ssdir    = stov(tok);
			else if (key == "onthink")                onthink  = stof(tok);
			else if (key == "interval")               interval = stof(tok);
			else if (key == "everytick")              everytick = stof(tok);
			else if (key == "wait")                   waitk    = stof(tok);
			else if (key == "master")                 master   = tok;
			else if (key == "_ported_by_tools")       ported   = stof(tok);   // P2478 (server: ED_ParseUnknownEpair)
		}
		if (ported)
			for (r = pend0; r < io_n; r = r + 1)
				if (io_parm[r] == IOP_BVEL)
					io_bvcs[r] = 1;

		// P1655: a GoldSrc map's keys, turned into the ones the mirror reads, as the server's spawns
		// do (sv_goldsrc.qc GS_SpawnTeleport, GS_SpawnPush, func_conveyor).  A brush's "angles" there
		// is a direction and never turns it.
		if (tg_gs)
		{
			gsdir = ang;
			if (ang == '0 -1 0') gsdir = '-90 0 0';         // SetMovedir: up
			else if (ang == '0 -2 0') gsdir = '90 0 0';     // ...and down
			if (cn == "trigger_teleport")
			{
				if (master != "")
					cn = "";                // a multisource gates it: the server's alone
				spawnflags = spawnflags & 2;    // "no clients"
				vmode = 1;                      // Source's teleport zeroes the velocity
				ang = '0 0 0';
			}
			else if (cn == "trigger_push")
			{
				pushdir = gsdir;
				disabled = (spawnflags & 2) ? 1 : 0;
				spawnflags = TG_SF_TRIGGER_CLIENTS | ((spawnflags & 1) ? TG_SF_PUSH_ONCE : 0);
				ang = '0 0 0';
			}
			else if (cn == "func_conveyor")
				cvdir = gsdir;
		}

		if (!strcmp(cn, "func_conveyor"))
			Conveyor_Add(mdl, org, cvdir, speed, spawnflags);
		if (!strcmp(cn, "func_bhop"))           // P3083: solid as func_bhop() decides it (0 follows StartDisabled, 1 never, 2 always)
		if (bhsol != 1 && (bhsol == 2 || !disabled))
		if (tparent == "")
			BH_Add(mdl, org, ang, tname, target, spawnflags, bhlim, bhland, bhsnap, bhzero);

		// The targetname table takes EVERY entity, point or brush: the
		// server's find(world, targetname, ...) does not care what class the
		// destination is, and neither may this.
		if (cn == "info_player_counterterrorist")
			tf_ctspawn = 1;
		else if (cn == "info_player_terrorist")
			tf_tspawn = 1;

		if (tname != "" && tt_n < TG_TT_MAX)
		{
			tt_name[tt_n] = tname;
			tt_org[tt_n]  = org;
			tt_ang[tt_n]  = ang;
			tt_n = tt_n + 1;
		}

		// The filter table, for TF_Find.  First row per name wins, matching
		// find(); a table overflow poisons every filtered verdict to UNKNOWN
		// (tf_over), the safe direction.
		if (tname != "" && substring(cn, 0, 7) == "filter_")
		{
			if (tf_n < TF_MAX)
			{
				tf_name[tf_n]  = tname;
				tf_class[tf_n] = cn;
				tf_filt[tf_n]  = filt;
				tf_neg[tf_n]   = negu ? negu : negl;
				tf_type[tf_n]  = ftype;
				tf_arg[tf_n]   = farg;
				tf_cxbit[tf_n] = CX_Want(cn, rctx);     // P3083
				for (fi = 0; fi < 8; fi = fi + 1)
					tf_sub[tf_n * 8 + fi] =
						(tg_p_subu[fi] != "") ? tg_p_subu[fi] : tg_p_subl[fi];
				tf_n = tf_n + 1;
			}
			else
				tf_over = tf_over + 1;
		}

		kind = 0;
		if (cn == "trigger_teleport" || cn == "trigger_momentum_teleport")
			kind = TG_TELE;
		else if (cn == "trigger_teleport_relative")
			kind = TG_RELTELE;
		else if (cn == "trigger_push")
			kind = TG_PUSH;
		else if (cn == "trigger_setspeed" || cn == "trigger_momentum_setspeed")
			kind = TG_SPEED;
		else if (cn == "trigger_softbarrier")
			kind = TG_BARRIER;
		// A trigger_multiple is an event source and nothing else: it moves
		// nobody, but its touch edges fire the outputs that gate the slots
		// that do.  Slotted only when it owns rows -- there are maps with
		// over a thousand unwired multiples.
		else if (cn == "trigger_multiple" && io_n > pend0)
			kind = TG_EVENT;
		// No static reset at a train's editor pose, nor a shared prediction of
		// the trip beams' player-local 250 ms gate. Keep all destination markers.
		if (tg_lody && cn == "trigger_teleport" && (tparent != "" || mdl == "*111"))
		{
			TG_Skip(TG_SK_MOVING, cn, mdl);
			continue;
		}
		// P1425: a template's member is not in the server's map until a ForceSpawn makes a copy, and a copy
		// is the server's alone: predicting the lump's would snap back every touch, and a member logic_auto
		// fires no OnMapSpawn there (cl_tplskip.qc).
		if (Tpl_ClMember(tname, tparent))
		{
			for (r = pend0; r < io_n; r = r + 1)
				io_src[r] = -1;
			continue;
		}
		if (!kind)
		{
			for (r = pend0; r < io_n; r = r + 1)
				io_src[r] = (!strcmp(cn, "logic_auto")) ? -3 : -1;
			continue;
		}

		// Not a brush, or not predictable from the lump alone -- except a named trigger with no
		// brush, which may be a zone-tool box (Patch 892, TG_ShapeBoxes).
		box = (mdl == "" && tname != "" && kind != TG_RELTELE);   // P1238: the server removes a brushless one
		if (!box && (mdl == "" || substring(mdl, 0, 1) != "*"))
		{
			TG_Skip(TG_SK_NOBRUSH, cn, mdl);
			continue;
		}
		// filt is NOT a skip reason any more: it rides along in tg_filt[] and
		// the resolution pass after the walk decides (filters can follow their
		// triggers in the lump -- futile's do -- the same reason the server
		// resolves on first touch and caches, sv_entities.qc:1353).
		// Neither is `disabled` any more: StartDisabled is IO state, and the
		// IO resolution decides whether this mirror can replicate the state.
		if (tg_n >= TG_MAX)
		{
			tg_c_over = tg_c_over + 1;
			TG_Skip(TG_SK_OVER, cn, tname);
			continue;
		}

		i = tg_n;
		e = spawn();
		if (box)
			e.solid = SOLID_NOT;	// shaped, or demoted, after the walk
		else
		{
			setmodel(e, mdl);
			e.solid = TG_SOLID_BSPTRIGGER;
		}
		// Match the server's rotated brush clip and its linked world bounds.
		e.angles = ang;
		setorigin(e, org);
		e.tg_isbox = box;
		tg_ent[i]   = e;
		tg_kind[i]  = kind;
		tg_flags[i] = spawnflags;
		tg_bmin[i]  = e.absmin;
		tg_bmax[i]  = e.absmax;
		tg_onceseq[i] = tg_onceoffset[i] = -1;
		tg_ssinseq[i] = -99999;
		tg_filt[i] = filt;
		tg_tname[i] = tname;
		tg_sd[i] = disabled;
		tg_io_once[i] = (kind == TG_EVENT && waitk < 0);
		tg_io_on[i] = !disabled;
		tg_io_gated[i] = 0;
		tg_io_own[i] = 0;
		tg_io_in[i] = 0;
		tg_io_seen[i] = -99999;
		tg_io_stamp[i] = 0;
		tg_io_endf[i] = 0;
		tg_io_lastin[i] = -99999;

		if (kind == TG_TELE)
		{
			tg_target[i]   = target;
			tg_landmark[i] = landmark;
			tg_uselm[i]    = (uselm_s != "") ? (stof(uselm_s) != 0) : -1;
			tg_snapv[i]    = (snapv_s != "") ? (stof(snapv_s) != 0) : -1;
			tg_vmode[i]    = vmode;
			if (!vmode && lmode >= 1 && lmode <= 3)
				tg_vmode[i] = lmode;        // P2224: as trigger_teleport_touch
			tg_tspeed[i]   = tspeed;
			tg_c_tele = tg_c_tele + 1;
		}
		else if (kind == TG_RELTELE)
		{
			tg_reloff[i] = reloff;
			tg_c_tele = tg_c_tele + 1;
		}
		else if (kind == TG_PUSH)
		{
			tg_pushdir[i] = pushdir;
			tg_speed[i]   = speed;
			tg_c_push = tg_c_push + 1;
		}
		else if (kind == TG_SPEED)
		{
			// Dialect, decided exactly as the server decides it: the old one
			// always writes interval/amount/keep keys, the new one never does.
			if (interval != 0 || hsamount != 0 || vsamount != 0 ||
			    keeph != 0 || keepv != 0)
			{
				tg_sshspeed[i] = hsamount;
				tg_ssvspeed[i] = vsamount;
				tg_ssang[i]    = ssdir;
				tg_sshmode[i]  = keeph ? TG_SS_IGNORE : TG_SSH_SETDIR;
				tg_ssvmode[i]  = keepv ? TG_SS_IGNORE : TG_SSV_SET;
				tg_ssevery[i]  = everytick;
			}
			else
			{
				tg_sshspeed[i] = hsp;
				tg_ssvspeed[i] = vsp;
				tg_ssang[i]    = ssang;
				tg_sshmode[i]  = hsmode;
				// 0 is not a vertical mode; an absent key is the FGD
				// default, Ignore.
				tg_ssvmode[i]  = vsmode ? vsmode : TG_SS_IGNORE;
				tg_ssevery[i]  = 1;     // P2226: held while touching, as trigger_setspeed_touch
			}
			if (ssstrict)
				print(sprintf("^3trig: setspeed #%g has StrictMode -- the "
				              "server's conditions are not mirrored\n", i));
			tg_c_speed = tg_c_speed + 1;
		}
		else if (kind == TG_BARRIER)
		{
			if (!SB_Planes(e, pushdir))
			{
				// The server removes it (trigger_softbarrier): nothing to predict.
				remove(e);
				tg_ent[i] = world;
				tg_kind[i] = 0;
				for (r = pend0; r < io_n; r = r + 1)
					io_src[r] = -1;
				continue;
			}
			e.tg_netgate = 1;		// an older server sends no gate: then the server's alone
			tg_c_barrier = tg_c_barrier + 1;
		}
		else
			tg_c_event = tg_c_event + 1;
		for (r = pend0; r < io_n; r = r + 1)
			io_src[r] = i;
		for (r = cpend0; r < cxr_n; r = r + 1)
			cxr_src[r] = i;
		tg_n = tg_n + 1;
	}

	if (!opened)
	{
		// Patch 207's ordering wart: the lump can still be a frame behind the
		// hook.  Retry per frame until it opens, like cl_emit's particle cfg.
		tg_needload = 1;
		return;
	}

	tf_team = (tf_ctspawn || !tf_tspawn) ? 3 : 2;

	// P1396: surf_delight's floor teleports say "Start" for "start" (41 there, 1,168 in the library at
	// Patch 191); unrepaired they never resolved here and every one snapped.
	tg_c_casefix = 0;
	for (i = 0; i < tg_n; i = i + 1)
		if (tg_kind[i] == TG_TELE)          // other kinds keep the last map's strings
		{
			tg_target[i]   = TT_CaseFix(tg_target[i]);
			tg_landmark[i] = TT_CaseFix(tg_landmark[i]);
		}

	// The server moves these two brush volumes after each accepted pusher step.
	// A BSP-lump probe would fire at the spawn pose instead. Keep the destinations
	// in the server-teleport list, but do not run those contacts in prediction.
	tg_funmove = (serverkey("fs_funmove") == "1" && serverkey("map") == "surf_funhouse_v1");
	if (tg_funmove)
		for (i = 0; i < tg_n; i++)
			if (tg_kind[i] == TG_TELE && (tg_ent[i].model == "*20" || tg_ent[i].model == "*450"))
				TG_DemoteIO(i, TG_SK_MOVING);

	TG_ShapeBoxes();

	// Filter resolution, after the walk.  A trigger whose verdict is not a
	// static PASS is demoted: edict freed, kind zeroed, box inverted so every
	// consumer -- fire loop and the trig_* commands alike -- skips the slot.
	TF_Resolve();
	for (i = 0; i < tg_n; i = i + 1)
	{
		if (tg_filt[i] == "" || !tg_kind[i])
			continue;                   // no filter, or TG_ShapeBoxes demoted it already
		r = tf_over ? TFR_UNKNOWN : TF_EvalD(tg_filtidx[i], 0);
		if (r == TFR_PASS && tg_ent[i].tg_isbox && !TF_KnownD(tg_filtidx[i], 0))
			r = TFR_UNKNOWN;            // Patch 906: the server's box is inert, or judged there
		if (r == TFR_PASS)
		{
			// Patch 1037: a pass that needs contexts ignored is skipped per frame while the server judges
			// them; a slot whose own rows the mirror replays is demoted instead (skipping would drop them).
			tf_ctxmode = 1;
			if (TF_EvalD(tg_filtidx[i], 0) != TFR_PASS)
			{
				if (tg_kind[i] == TG_EVENT || TG_IOSource(i))
					r = TFR_UNKNOWN;
				else
				{
					tg_ent[i].tg_fctx = TRUE;
					tg_c_fctx = tg_c_fctx + 1;
				}
			}
			tf_ctxmode = 0;
		}
		if (r == TFR_PASS)
		{
			tg_c_filtok = tg_c_filtok + 1;
			continue;
		}
		// P1405: a verdict that turns only on the player's name is judged per touch against the lobby's *tn
		// (contexts judged as the server would, so a context part keeps it the server's). Events, slots whose
		// own rows the mirror replays, zone boxes and lobbies without names stay the server's.
		if (r == TFR_UNKNOWN && !tf_over)   // fs_tn is read per touch: it can arrive after a changelevel's load
		if (!tg_ent[i].tg_isbox)
		if ((tg_kind[i] != TG_EVENT && !TG_IOSource(i)) || TG_RenamesOnly(i) ||
		    (tg_kind[i] == TG_EVENT && (TG_IONameEventOK(i) || TG_RouteNameSource(i) || TG_BoostSource(i))))
		{
			tf_rtmode = 1;
			tf_ctxmode = 1;
			tf_rtname = "";
			r = TF_EvalD(tg_filtidx[i], 0);
			tf_rtmode = 0;
			tf_ctxmode = 0;
			if (r != TFR_UNKNOWN)
			{
				tg_ent[i].tg_fname = TRUE;
				if (TG_BoostSource(i))
				if (!TG_IONameEventOK(i))
				if (!TG_RouteNameSource(i))
					tg_ent[i].tg_fboost = TRUE;
				tg_c_fname = tg_c_fname + 1;
				TG_NoteServerTele(i);   // a snap on a stale name is the server's (PE_ServerTele)
				continue;
			}
		}
		TG_NoteServerTele(i);           // P1238
		TG_NoteServerMover(i);          // P2300
		if (tg_kind[i] == TG_TELE || tg_kind[i] == TG_RELTELE)
			tg_c_tele = tg_c_tele - 1;
		else if (tg_kind[i] == TG_PUSH)
			tg_c_push = tg_c_push - 1;
		else if (tg_kind[i] == TG_SPEED)
			tg_c_speed = tg_c_speed - 1;
		else if (tg_kind[i] == TG_BARRIER)
			tg_c_barrier = tg_c_barrier - 1;
		else
			tg_c_event = tg_c_event - 1;
		tg_c_filt = tg_c_filt + 1;
		TG_Skip(TG_SK_FILT,
		        (tg_kind[i] == TG_TELE) ? "trigger_teleport" :
		        (tg_kind[i] == TG_RELTELE) ? "trigger_teleport_relative" :
		        (tg_kind[i] == TG_PUSH) ? "trigger_push" :
		        (tg_kind[i] == TG_SPEED) ? "trigger_setspeed" :
		        (tg_kind[i] == TG_BARRIER) ? "trigger_softbarrier" :
		                                  "trigger_multiple",
		        tg_filt[i]);
		if (tg_ent[i].tg_isbox)
			tg_c_box = tg_c_box - 1;    // the trig line's boxes are predicted ones
		remove(tg_ent[i]);
		tg_ent[i]  = world;
		tg_kind[i] = 0;
		tg_bmin[i] = '1 1 1';
		tg_bmax[i] = '-1 -1 -1';
	}

	TG_IOResolve();
	CX_Resolve();                   // P3083: before the lists, which hold the owners
	BH_Resolve();
	TG_Lists();                     // kinds, boxes and ownership are final here
	Body_TrigSeed();
	PE_MapReset();
	if (!tg_inring)
	{
		tg_inring  = memalloc(sizeof(float) * (TG_MAX + 1) * TG_RING);
		tg_orgring = memalloc(sizeof(float) * TG_RING * 4);
	}
	if (tg_inring)
	if (tg_orgring)
	{
		// Patch 1025: no command recorded on this map yet (-0.5 matches no sequence)
		for (i = 0; i < TG_RING; i = i + 1)
			tg_orgring[i * 4 + 3] = -0.5;
	}

	tg_map = serverkey("map");
	if (cv_n) print(sprintf("conveyor: %g static ground carriers loaded\n", cv_n));
	print(sprintf("trig: %s -- %g teleports, %g pushes, %g setspeeds, %g soft barriers predicted ",
	              tg_map, tg_c_tele, tg_c_push, tg_c_speed, tg_c_barrier));
	print(sprintf("(%g zone-tool boxes, %g names case-repaired, %g name-filtered)\n", tg_c_box, tg_c_casefix, tg_c_fname));
	print(sprintf("trig: skipped %g filtered, %g startdisabled, %g over cap; "
	              "%g filtered resolved static (%g left to the server while it judges contexts); "
	              "%g targetname rows, %g filters\n",
	              tg_c_filt, tg_c_dis, tg_c_over, tg_c_filtok, tg_c_fctx, tt_n, tf_n));
	print(sprintf("trig: filters %g/%g, %g excess%s\n", tf_n, TF_MAX, tf_over,
	              tf_over ? " -- all filtered triggers left to server" : ""));
	print(sprintf("trig: IO %g rows%s, %g gated (%g startdisabled predicted, "
	              "%g event sources), %g demoted, %g event multiples\n",
	              io_n, io_over ? " (TABLE FULL -- named slots demoted)" : "",
	              tg_c_iogated, tg_c_sdok, tg_c_ioown, tg_c_iodem,
	              tg_c_event));
};

void() Trig_Frame =
{
	tg_endexact = (serverkey("fs_endedge") == "1");     // Patch 1025
	// Patch 1037: per frame, not at load: the key is a fullserverinfo stufftext that can land after the
	// world-load hook (measured on bhop_tealbox; Patch 285 measured the same race for *csprogs).  Not yet
	// received counts as on, the side that predicts less.
	tg_ctx_live = (serverkey("fs_contexts") != "0");
	tg_grav_srv = (serverkey("fs_grav") == "1");
	Trig_IOMapSpawn();
	// P1655: the lump was read before *bspversion arrived (the race Patch 1037 notes above)
	if ((serverkey("*bspversion") == "30") != tg_gs ||
	    (serverkey("fs_lody") == "1" && serverkey("map") == "surf_lodypreview") != tg_lody ||
	    (serverkey("fs_funmove") == "1" && serverkey("map") == "surf_funhouse_v1") != tg_funmove)
		tg_needload = 1;
	if (tg_ppmwant)                                     // P3082: the same race
	if ((serverkey("fs_ppmulti") == "1") != tg_ppm)
		tg_needload = 1;
	if (!tg_needload)
		return;
	Trig_LoadForMap();
};

void() Trig_RegisterCvars =
{
	// Values are read per command inside CSQC_PredictPlayerMove, following
	// Zone_RegisterCvars' pattern: register here, cvar() there.
	registercvar("cl_triggers", "1");
	registercvar("cl_trigdebug", "0");
	registercommand("trig_dump");
	registercommand("noclip_step");     // cl_main.qc, P2227
	registercommand("trig_here");
	registercommand("trig_tp");
	registercommand("trig_probe");
	registercommand("trig_at");
	registercommand("trig_models");
	registercommand("trig_io");
};

float(string cmd) Trig_ConsoleCommand =
{
	local float i, n, hit, want, t, oi;
	local vector o, b0, b1, ctr;

	if (argv(0) == "trig_dump")
	{
		print(sprintf("trig: map %s, cl_triggers %g, cl_trigdebug %g\n",
		              tg_map, cvar("cl_triggers"), cvar("cl_trigdebug")));
		print(sprintf("trig: %g teleports, %g pushes, %g setspeeds, %g soft barriers; ",
		              tg_c_tele, tg_c_push, tg_c_speed, tg_c_barrier));
		print(sprintf("%g skipped filtered, %g startdisabled, %g over cap; %g filtered resolved static\n",
		              tg_c_filt, tg_c_dis, tg_c_over, tg_c_filtok));
		print(sprintf("trig: %g targetname rows, %g unresolved dests\n",
		              tt_n, tg_c_nodest));
		for (i = 0; i < tg_sk_n; i = i + 1)
			print(sprintf("trig: skip %s %s '%s'\n",
			              (tg_sk_why[i] == TG_SK_FILT) ? "filtered" :
			              (tg_sk_why[i] == TG_SK_DIS) ? "startdisabled" :
			              (tg_sk_why[i] == TG_SK_OVER) ? "over cap" :
			              (tg_sk_why[i] == TG_SK_MOVING) ? "moving hull" :
			              (tg_sk_why[i] == TG_SK_IO) ? "io-wired" : "no brush",
			              tg_sk_cls[i], tg_sk_name[i]));
		for (i = 0; i < tg_n; i = i + 1)
			if (tg_ent[i].tg_netgate)
				print(sprintf("trig: server-gated #%g %s ready %g on %g\n",
				              i, tg_ent[i].model, tg_ent[i].tg_netready, tg_ent[i].tg_neton));
		print(sprintf("trig: IO %g rows%s; %g gated, %g predicted-disabled, %g ring entries\n",
		              io_n, io_over ? " (TABLE FULL)" : "", tg_c_iogated,
		              tg_c_sdok, ior_n));
		for (i = 0; i < tg_n; i = i + 1)
			if (tg_io_gated[i])
				print(sprintf("trig: io #%g kind %g '%s' %s%s%s\n", i,
			              tg_kind[i], tg_tname[i],
			              tg_io_on[i] ? "ON" : "off",
			              tg_io_own[i] ? " edge-source" : "",
			              tg_sd[i] ? " startdisabled" : ""));
		return TRUE;
	}

	if (argv(0) == "trig_here")
	{
		// The hull from the last predicted command, at the predicted origin;
		// where the hook never ran (cl_predict_listen 0 offline) there is none,
		// so fall back to the Source player hull.
		o = pmove_org;
		if (tg_pmins == '0 0 0' && tg_pmaxs == '0 0 0')
		{
			tg_pmins = '-16 -16 0';
			tg_pmaxs = '16 16 62';
		}
		n = 0;
		for (i = 0; i < tg_n; i = i + 1)
		{
			b0 = tg_bmin[i];
			b1 = tg_bmax[i];
			if (o_x + tg_pmaxs_x < b0_x || o_x + tg_pmins_x > b1_x)
				continue;
			if (o_y + tg_pmaxs_y < b0_y || o_y + tg_pmins_y > b1_y)
				continue;
			if (o_z + tg_pmaxs_z < b0_z || o_z + tg_pmins_z > b1_z)
				continue;
			other = tg_ent[i];
			tracebox(o, tg_pmins, tg_pmaxs, o, MOVE_TRIGGERS | MOVE_OTHERONLY, TG_Probe());
			hit = (trace_startsolid || trace_allsolid);
			print(sprintf("trig: #%g kind %g %s target '%s' flags %g%s\n",
			              i, tg_kind[i], hit ? "INSIDE" : "box only",
			              tg_kind[i] == TG_TELE ? tg_target[i] : "",
			              tg_flags[i],
			              (tg_flags[i] & TG_SF_PUSH_ONCE) ? " once" : ""));
			n = n + 1;
		}
		if (!n)
			print("trig: nothing near pmove_org\n");
		return TRUE;
	}

	if (argv(0) == "trig_tp")
	{
		// TEST AFFORDANCE: `cmd setpos` (a cheat command, so this is for the
		// headless harness and not for play) into the middle of the Nth
		// teleport volume, so a prediction test does not depend on a map's
		// spawn happening to face a pad.  With the `walk` argument it instead
		// places the player JUST OUTSIDE the box's -x face, yaw 0, so a
		// +forward crosses the boundary under the player's own power -- which
		// is the case where the client's prediction reaches the volume before
		// the server has even received the crossing command.
		want = stof(argv(1));
		t = 0;
		for (i = 0; i < tg_n; i = i + 1)
		{
			if (tg_kind[i] != TG_TELE)
				continue;
			if (t != want)
			{
				t = t + 1;
				continue;
			}
			b0 = tg_bmin[i];
			b1 = tg_bmax[i];
			ctr = (b0 + b1) * 0.5;
			print(sprintf("trig: tp into #%g target '%s' box %v..%v\n",
			              i, tg_target[i], b0, b1));
			if (argv(2) == "walk")
				localcmd(sprintf("cmd setpos %g %g %g 0 0 0\n",
				                  b0_x - 24, ctr_y, ctr_z));
			else
				localcmd(sprintf("cmd setpos %g %g %g\n",
				                  ctr_x, ctr_y, ctr_z));
			return TRUE;
		}
		print(sprintf("trig: no teleport #%g (have %g)\n", want, t));
		return TRUE;
	}

	if (argv(0) == "trig_probe")
	{
		// DIAGNOSTIC: `trig_probe N x y z` -- one trigger's own submodel asked
		// whether it contains a point, with the box it would be culled by and
		// the model it resolves to.  The server's answer to the same question
		// is `cmd ent_info <classname> x y z`.
		i = stof(argv(1));
		o = [stof(argv(2)), stof(argv(3)), stof(argv(4))];
		if (i < 0 || i >= tg_n)
		{
			print(sprintf("trig: probe: no slot %g (have %g)\n", i, tg_n));
			return TRUE;
		}
		if (!tg_kind[i])
		{
			print(sprintf("trig: probe: slot %g is server-only or empty\n", i));
			return TRUE;
		}
		if (tg_pmins == '0 0 0' && tg_pmaxs == '0 0 0')
		{
			tg_pmins = '-16 -16 0';
			tg_pmaxs = '16 16 62';
		}
		b0 = tg_bmin[i];
		b1 = tg_bmax[i];
		print(sprintf("trig: probe #%g kind %g model '%s' target '%s' flags %g\n",
		              i, tg_kind[i], tg_ent[i].model, tg_target[i], tg_flags[i]));
		print(sprintf("trig: probe box %v..%v org %v\n", b0, b1,
		              tg_ent[i].origin));
		other = tg_ent[i];
		tracebox(o, tg_pmins, tg_pmaxs, o, MOVE_TRIGGERS | MOVE_OTHERONLY, TG_Probe());
		print(sprintf("trig: probe at %v -> startsolid %g allsolid %g frac %g endpos %v\n",
		              o, trace_startsolid, trace_allsolid, trace_fraction,
		              trace_endpos));
		return TRUE;
	}

	if (argv(0) == "trig_at")
	{
		// DIAGNOSTIC: `trig_at x y z` -- every predicted trigger whose BOX
		// contains the point, with the submodel clip's answer beside it.  The
		// server's equivalent is `cmd ent_info <class> x y z`.
		o = [stof(argv(1)), stof(argv(2)), stof(argv(3))];
		if (tg_pmins == '0 0 0' && tg_pmaxs == '0 0 0')
		{
			tg_pmins = '-16 -16 0';
			tg_pmaxs = '16 16 62';
		}
		n = 0;
		for (i = 0; i < tg_n; i = i + 1)
		{
			b0 = tg_bmin[i];
			b1 = tg_bmax[i];
			if (o_x < b0_x || o_x > b1_x || o_y < b0_y || o_y > b1_y ||
			    o_z < b0_z || o_z > b1_z)
				continue;
			other = tg_ent[i];
			tracebox(o, tg_pmins, tg_pmaxs, o, MOVE_TRIGGERS | MOVE_OTHERONLY, TG_Probe());
			hit = (trace_startsolid || trace_allsolid);
			print(sprintf("trig: at #%g kind %g model '%s' target '%s' box %v..%v -> %s\n",
			              i, tg_kind[i], tg_ent[i].model,
			              tg_kind[i] == TG_TELE ? tg_target[i] : "",
			              b0, b1, hit ? "INSIDE" : "box only"));
			n = n + 1;
		}
		if (!n)
			print("trig: no predicted trigger box contains that point\n");
		return TRUE;
	}

	if (argv(0) == "trig_models")
	{
		// DIAGNOSTIC: every predicted slot's model, origin and box, one per
		// line, in lump order -- for matching a slot against the server's
		// ent_info answer for the same '*N'.
		for (i = 0; i < tg_n; i = i + 1)
		{
			b0 = tg_bmin[i];
			b1 = tg_bmax[i];
			print(sprintf("trig: #%g kind %g model '%s' org %v box %v..%v target '%s'\n",
			              i, tg_kind[i], tg_ent[i].model, tg_ent[i].origin,
			              b0, b1, tg_kind[i] == TG_TELE ? tg_target[i] : ""));
		}
		return TRUE;
	}

	if (argv(0) == "trig_io")
	{
		// DIAGNOSTIC: the whole captured output graph and the live state of
		// it -- src slot (-3 logic_auto, -1 other entity), event, input,
		// target, delay, times, committed fires; then the pending ring.
		if (tg_route_live)
			print(sprintf("trig: route name snapshot '%s', replay '%s'\n", tg_route_seed, tg_route_name));
		for (oi = 0; oi < io_n; oi = oi + 1)
		{
			print(sprintf("trig: io %g: src %g ev %g inp %g tgt '%s'\n",
			              oi, io_src[oi], io_ev[oi], io_inp[oi],
			              io_tgt[oi]));
			print(sprintf("trig: io %g:     delay %g times %g fired %g\n",
			              oi, io_delay[oi], io_times[oi], io_fired[oi]));
		}
		for (oi = 0; oi < ior_n; oi = oi + 1)
			print(sprintf("trig: ring %g: slot %g val %g seq %g out %g\n",
			              oi, ior_slot[oi], ior_val[oi], ior_seq[oi],
			              ior_out[oi]));		print(sprintf("trig: io %g rows, over %g, clock %g, load time %g\n",
		              io_n, io_over, tg_io_clock, tg_iotime0));
		return TRUE;
	}

	return FALSE;
};
