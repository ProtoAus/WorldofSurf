/*
===========================================================================
  cl_watch.qc -- reading a recording back.  Build 24.

  cl_replay.qc has said "PLAYBACK IS NOT HERE YET" since build 9.  This is it.

  WHAT IS BEING READ, AND WHY IT TAKES TWO FILES.

  The .rec is one sample per physics tick: position, velocity, the usercmd and
  four state bits, at 66.67 Hz, which is the rate the physics actually ran at
  and is provably enough for position -- the engine's own prediction renders an
  intermediate frame as a pure LERP of the two bracketing ticks, so a finer
  position sample would carry no information.

  The .view is one line per RENDERED frame: the view angles and the keyboard.
  Those are the two things the tick rate genuinely loses.  Between two ticks the
  camera really did sweep through angles no tick holds, and +left / +right have
  no usercmd bit at any sample rate -- they feed CL_AdjustAngles directly -- so
  no server-side recording could ever have got them back.  They are on disk only
  because the client wrote them down.

  So: POSITION comes from the .rec, ANGLES AND KEYS come from the .view, and the
  two are joined by the run clock, which is the only clock both files share.

  THE PLAYBACK CLOCK IS THE .rec's `t` COLUMN, IN SECONDS, AND IT MAY BE
  NEGATIVE.

  That choice is worth stating because the obvious alternative is wrong in a way
  that only shows up on some files.  The .view carries cltime, which is REAL
  time, and driving playback from it would be exact -- until a run that was
  paused on a save-lock hold, where cltime keeps advancing and the run clock does
  not.  A ten-second park would play as ten seconds of nothing.

  `t` has no such hole.  The recorder freezes with the clock (build 18: "rec
  lines held at 679 across the hold"), so a hold costs the file no samples at all
  and the run clock is continuous across it by construction.  reccheck.py has
  refused a non-monotone run clock since build 18, which makes that an invariant
  a reader may rely on rather than a hope.

  Negative t is the PADDING -- the 256-sample ring of approach the server keeps
  before the clock starts.  Your surf_aesthetic run opens at t = -3.8397.  The
  .view has no coverage there at all (the sidecar opens on the TF_RECORDING edge,
  and the pre-start ring is server-side only), so the approach is played with the
  first recorded angle held.  It is the run walking up to the start box, and it
  is worth seeing.

  THE THREE PANELS BUILD 23 REFUSED TO DRAW, AND WHAT CHANGED.

  The strafe bar, the board panel and the segment column are decided by
  STAT_FS_RAMPCONTACT and the PRE-CLIP STAT_FS_BOARDVEL, and .rec v3 carried
  neither -- its flags column had onground, ducked, jump and attack and that was
  all.  Build 23 drew none of the three and said so on screen, because deriving a
  ramp contact from the ground flag would have produced a bar indistinguishable
  from a measured one.

  The fix was not to derive them.  .rec v4 RECORDS them: one flags bit for the
  ramp contact, one plane per sample, and a `board` record carrying the latched
  arrival plane and the pre-clip velocity on the tick the engine's counter moved.
  All three panels now replay from measurement.

  A v3 file still refuses, and still says so.  Every recording on disk before
  this build is v3, including the surf_aesthetic run that proved the reader, so
  this is not a hypothetical branch -- it is the one you will see first.

  THE SEGMENT COLUMN IS BUILT ONCE, AT LOAD, AND NOT PER FRAME.  Board_Frame is
  an accumulator and a scrub runs the clock backwards; re-running it from t0 on
  every frame of a drag would be six thousand iterations per frame.  Watch_BuildSeq
  runs the REAL Board_Frame -- not a second copy of it, which is the thing that
  rots -- over the sample stream once, captures every row it pushes with the tick
  it was pushed at, and restores the live list afterwards.  A seek then becomes
  what Watch_Splits already is: a count into a table.
===========================================================================
*/

/*
  Declared here rather than in the cl_keys.qc override block because nothing
  before this file needs them -- only cl_main.qc does, and it compiles after.
  The block in cl_keys.qc holds exactly the ones the HUD and the timer read,
  and keeping it to those is what makes it obvious what a replay overrides.
*/
void() Spec_HandOver;           // cl_spectate.qc: return your telemetry before replay borrows it
float  rec_wt_open;              // a recording is loaded (drawing or paused)
float  rec_wt_slseq;             // a raw cmd sl_load also replaces the viewer
float  rec_wt_tag;               // RT_*, from the filename
float  rec_wt_pitch;

float wt_cam_look, wt_cam_dist, wt_cam_buttons, wt_cam_seek, wt_cam_dt;
vector wt_cam_org, wt_cam_ang, wt_cam_move;
vector(vector ang, float dx, float dy, float lim) Spec_MouseAngles;
vector(vector piv, vector cang, float dt, __inout float dist, __out float allow) Spec_Chase;
float  rec_wt_evfin;             // the finish row is in the split list

/*
  The two buffers.  0 is the no-buffer sentinel, not -1: buf_create returns
  i + BUFSTRBASE with BUFSTRBASE == 1, so no real handle is ever 0 -- and a CSQC
  global after a map change is 0.  Same argument as rec_rp_view.
*/
float  rec_wt_rec;
float  rec_wt_view;
float  rec_wt_vown;             // the view came from Watch_OnlineOwnView
float  rec_wt_recn;              // lines in the .rec buffer
float  rec_wt_viewn;
float  rec_wt_rec0;              // first line after `begin`
float  rec_wt_view0;             // ditto, and always FS_VIEWHEAD

string rec_wt_path;              // the .rec we are playing
float rec_wt_graphgravity;
string rec_wt_owner;             // its `owner` header key
// P1567: `takeover <ticks> <name>` -- the run passed to <name> there (a save another player sent).
// Runner of [0, hot[0]) is the owner, of [hot[k-1], hot[k]) takeover k-1's name; the last runs to the end.
#define WT_HOMAX 8
float  rec_wt_hon;
float  rec_wt_hot[WT_HOMAX];     // run clock, seconds
string rec_wt_honame[WT_HOMAX];  // zoned
string rec_wt_mark;              // Patch 789: the owner's picture mark, "" none
string wt_nextmark;              // Patch 789: the board row's mark, set just before Watch_Open
string(float slot) SteamPic_SlotMark;
void(vector pos, float px, string mark, float has, string name) Profile_Face;
string rec_wt_map;               // its `map` header key
string rec_wt_playmap;           // P925: loaded-map lifetime, not a rewritten header
float  rec_wt_endticks;          // the `end` record's tick count
float  rec_wt_nsamp;             // samples in the file
float  rec_wt_recflags;          // the `flags` header key, -1 when absent
float  rec_wt_startseg;          // the SEGMENT the recording began at
// BUILD 57: and the LEG it belongs to -- 0 the full run, k stage k.  The two are
// no longer one number: a stage-1 run and a full run both begin at segment 0.
// From the `leg` header key, or derived from startseg for a file older than it.
float  rec_wt_leg;

/*
  BUILD 26: two more header facts, for hud_watch_info's file rows.

  `runid` is the .rec's only record of WHEN, and it needs no format change to be
  one: SV_RecOpen writes strftime("%Y%m%d-%H%M%S") plus the slot, so the first
  fifteen characters are a local wall clock to the second.  Kept as the raw
  string and formatted at the point of use -- a partial parse into three floats
  would be three ways to be wrong about a field whose only job is to be read.

  `pad` is the trailer's own count of pre-start samples (`end <ticks> <samples>
  <pad> <cps>`).  Nothing read it before, and it is the number that says how much
  of the span before t=0 is real approach rather than a reader's arithmetic --
  which is exactly the disagreement build 25's stage-slice bug turned out to be.
*/
string rec_wt_runid;
// The `foreign` header key: this recording came from another game, so the
// line is tinted and nothing here pretends it was timed by this server.
float  rec_wt_foreign;
string rec_wt_source;           // foreign source, retained for playback provenance
string rec_wt_ksfstyle;
float  rec_wt_ksfver;
// `momdemo` / `demodata`: per-tick velocity and recorded ground capability, not
// a native evidence or certification claim. The old Momentum key still works.
// `momdemo`: an import written from its own demo -- per-tick velocity and real
// ground flags, which is what inferring its ramp contact needs (cl_infer.qc).
float  rec_wt_momdemo;
float  rec_wt_gndi;             // Patch 750: ground read from vz (Infer_Ground), KSF v2
// Patch 712: bounded trainer walk, independent of the render/interpolation cursors.
#define WT_TRN_BUDGET 512
// CSQC is at its global limit; keep this cursor/state in allocated storage.
typedef struct {
	float at, last, have, moves, split;
	float aa, speed, cap;
	float broke;
} wt_trn_t;
wt_trn_t *wt_trn;
#define wt_trn_at wt_trn->at
#define wt_trn_last wt_trn->last
#define wt_trn_have wt_trn->have
#define wt_trn_moves wt_trn->moves
#define wt_trn_split wt_trn->split
#define wt_trn_aa wt_trn->aa
#define wt_trn_speed wt_trn->speed
#define wt_trn_cap wt_trn->cap
#define wt_trn_broke wt_trn->broke
float  rec_wt_physmode;         // P2474: pmpin's physmode, -1 none (cl_surfsfx.qc's replay wind)
float  rec_wt_movekeys;         // P2474: an import's move columns are key presses, +-1 (`moves keys|buttons`)
float  rec_wt_retimed;          // P2476: samples Watch_TickAlign moved to their tick
float  *rec_wt_inf;             // per buffer line: contact inferred at that sample
float  wn_i;                    // P2753: Watch_InferLines' next line, -1 not to be walked
float *wn_side;                 // and what its walk keeps for the bits
float  wv_step;                 // P2753: Watch_ViewPlace's part, 0 not begun
float *wt_lags;                 // Watch_LagFind's .rec samples: t, pitch, yaw, and (P2753) the turn to the next one
float  wl_step, wl_j, wl_ret;   // Watch_LagFind's part, its next probe or shift, and its answer
/*
  `momquality <ratio> <ceiling> <lowconf>` on an imported run: how far its
  velocity exceeds the speed the DEMO ITSELF says the player reached.

  Above 1.0 the file disagrees with its own source, because the extractor
  differences positions across gaps in a stream that is not dense -- so the
  POSITIONS are sound and the speed at those points is not.  The run is
  imported untouched by instruction; this is the flag that makes "untouched
  and flagged" differ from "untouched".
*/
float  rec_wt_momq;             // ratio, 0 = not stated
float  rec_wt_momceil;          // the demo's own max horizontal speed
float  rec_wt_pad;

// rec_wt_time is declared in the cl_keys.qc override block with rec_wt_rate: it is
// the HUD's frame clock while a replay is up, and cl_hud.qc compiles first.
float  rec_wt_t0;                // first sample's t (negative with padding)
float  rec_wt_t1;                // last sample's t
// rec_wt_rate is declared in the cl_keys.qc override block: HUD_UpdateTurn needs
// it, to measure a turn per RUN second rather than per wall second at 4x speed.
float  rec_wt_slider;            // the speed slider's own 0..1 position
float  rec_wt_paused;
float  rec_wt_lastreal;          // cltime at the previous frame
float  rec_wt_clkerr;            // Patch 379: cltime advance not yet taken (Watch_Frame)
float  rec_wt_subframe;          // P2330: rounding left after adding a video subframe to the replay timestamp

/*
  The cursors.  Both are monotone in the common case -- playback only ever runs
  forward -- so an ordinary frame costs one or two tokenize calls.  A scrub is
  what makes them jump, and that is what the coarse index below is for.
*/
float  rec_wt_rcur;              // .rec line: the sample with the largest t <= now
float  rec_wt_rnext;             // the sample line after it

/*
  THE COARSE INDEX, and it is what stops a scrub being a 25,000-line walk.

  Every Nth sample's line number and time, with N chosen at load so the table
  always fits whatever the file's length turns out to be.  A seek finds the
  entry with the largest t <= target -- a linear scan of at most WT_IDX floats --
  and then walks forward at most N samples.  Bounded either way, and no
  allocation.
*/
#define WT_IDX 512
float  rec_wt_ixline[WT_IDX];
float  rec_wt_ixt[WT_IDX];
float  rec_wt_ixn;
float  rec_wt_ixstep;

float  rec_wt_vxline[WT_IDX];
float  rec_wt_vxc[WT_IDX];       // Patch 379: the line's cltime (was its tick)
float  rec_wt_vxn;
float  rec_wt_vxstep;

/*
  PATCH 378: the load-time tables Watch_Sample interpolates with (sh_interp.qc).
  tools/watchtrace.py --model re-derives every counter here; keep the two in step.
*/
// Sample pairs a straight blend must not cross: keyed by the interval's ta.
#define WT_SNAPMAX 256
float  rec_wt_snt[WT_SNAPMAX];
float  rec_wt_snk[WT_SNAPMAX];   // 1 a record forced it, 2 Interp_Fit did
float  rec_wt_snn;
float  rec_wt_snover;
float  rec_wt_snrec;             // snaps by source, overflow included
float  rec_wt_snkin;
float  rec_wt_nfit0;             // Interp_Fit's verdicts over every pair
float  rec_wt_nfit1;
float  rec_wt_nfit2;
float  rec_wt_nveto;             // kinematic snaps a ride or speed/push/lift warp vetoed

// Eye slides: the crouch at sample resolution.  f = Interp_Smooth(u0 + (t-ts)*rate).
#define WT_DKMAX    256
#define WT_DUCK_T   0.4         // the time to go down
#define WT_UNDUCK_T 0.2         // the time to get up
float  rec_wt_dks[WT_DKMAX];
float  rec_wt_dke[WT_DKMAX];
float  rec_wt_dku[WT_DKMAX];
float  rec_wt_dkr[WT_DKMAX];
float  rec_wt_dkn;
float  rec_wt_dkover;
float  rec_wt_dkfix;             // hull rose on the ground with no press seen
float  rec_wt_vh;                // eye heights: pmpin 2, serverinfo 1, 64/47 0
float  rec_wt_dvh;
float  rec_wt_vhsrc;

// Watch_Scan's carry between samples (the previous one, and what records said).
float  rec_wt_spt;
vector rec_wt_spo;
vector rec_wt_spv;
float  rec_wt_spfl;
float  rec_wt_spkey;
float  rec_wt_sfrc;
float  rec_wt_sveto;
float  rec_wt_sride;             // a non-zero `ride arm` is open
float  rec_wt_sdkrst;
float  rec_wt_sstitch;           // a save state came back in this interval
float  rec_wt_sphase;            // 1 = a ground duck is sliding down
float  rec_wt_spress;

/*
  The .view time map.  A line's run time is tau = cltime - off, off being the
  lower envelope of cltime - ticks*tickrate over a knot (the tick stat only
  lags), lerped toward the next knot of the same span.  A span breaks at any
  record, a WT_VGAP of cltime, cltime or ticks going backwards, or a tick stat
  stalled WT_VGAP (those lines are dropped); `ghost` windows belong to none.

  P1953: that is the fallback.  The tick stat arrives a round trip late, so a
  recording that numbers its usercmds (`cmdseq 1`) places each frame by its own
  command number instead (Watch_CmdScan, Watch_CmdTime): off is then the mean of
  cltime - run time plus half a tick, as a command spans a tick of frames and its
  angle is the last of them.  A frame whose command is not in the .rec is not this
  run's (an attempt a restart or a load replaced) and is left out.
*/
#define WT_VKMAX  256
#define WT_VKSPAN 192           // knots per run length; the rest absorb span starts
#define WT_VGAP   0.1
#define WT_VSHORT 0.3           // s: a knot this short may borrow the one before (Watch_ViewShort)
#define WT_VDIP   0.008         // s: one knot this far under both beside it is a burst of ticks, not the ping
float  rec_wt_vkline[WT_VKMAX];  // first and last line
float  rec_wt_vkend[WT_VKMAX];
float  rec_wt_vkc0[WT_VKMAX];    // their cltimes
float  rec_wt_vkc1[WT_VKMAX];
float  rec_wt_vkoff[WT_VKMAX];
float  rec_wt_vkbrk[WT_VKMAX];   // 1 = starts a span
float  rec_wt_vkshort[WT_VKMAX]; // P1953: under WT_VSHORT long and not a span's first
float  rec_wt_vksl[WT_VKMAX];    // and its offset's slope toward the next of its span
float  rec_wt_vkn;
float  rec_wt_vkover;
float  rec_wt_vspans;
float  rec_wt_vshort;            // spans under 3 ticks, discarded
float  rec_wt_vstall;
float  rec_wt_vkstep;            // largest offset step between same-span knots, s
float  rec_wt_vcline;            // the knot being built
float  rec_wt_vcend;
float  rec_wt_vcc0;
float  rec_wt_vcc1;
float  rec_wt_vcoff;
float  rec_wt_vcbrk;
float  rec_wt_vco0;              // P1953: for the mean, the first offset, the sum of
                                 // the rest's differences, the count
float  rec_wt_vcsum;
float  rec_wt_vccnt;
float  rec_wt_vguard;            // frames Watch_ViewFar gave to the .rec
float  rec_wt_vk0;               // ...its span's first knot, and first cltime
float  rec_wt_vsc0;
float  rec_wt_vin;

// Patch 379: Watch_Parse's per-interval cache, and the cursors Watch_Seek resets.
float  rec_wt_ccur;              // the rcur / rnext it holds; -1 none
float  rec_wt_cnext;
float  rec_wt_cta;
float  rec_wt_ctb;
vector rec_wt_ca;
vector rec_wt_cb;
vector rec_wt_cva;
vector rec_wt_cvb;
vector rec_wt_cpa;               // [pitch, yaw, 0]
vector rec_wt_cpb;
float  rec_wt_cfla;
float  rec_wt_cflb;
float  rec_wt_ckeys;
vector rec_wt_cnorm;
vector rec_wt_cmv;
vector rec_wt_cmvb;              // P2474: rnext's move, the command of the tick from ta to tb
float  rec_wt_cfit;              // INTERP_*: what this interval is drawn with
float  rec_wt_cfa;               // the duck fraction at ta
float  rec_wt_snc;
float  rec_wt_dkc;
float  rec_wt_vkc;
float  rec_wt_vj;                // .view bracket: line vj (tau vjt) to vnl (vnt)
float  rec_wt_vjk;               // ...and their knots
float  rec_wt_vjt;
float  rec_wt_vjl;               // the line vja / vjkeys were read from
vector rec_wt_vja;
float  rec_wt_vjkeys;
float  rec_wt_vnl;               // -1: vj ends its span
float  rec_wt_vnk;
float  rec_wt_vnt;
float  rec_wt_vnal;
vector rec_wt_vna;
float  rec_wt_vnkeys;
float  rec_wt_eyeh;              // eye above the feet
float  rec_wt_asrc;              // 1: this frame's angles came from the .view
float  rec_wt_fit;
#define WT_ASNAP 45             // degrees: a bigger step between two samples is held

float  rec_wt_noview;            // `replay <path> noview`: open without the sidecar
float  rec_wt_loadms;
float  rec_wt_vmapms;
float  rec_wt_vlate;             // P1953: the view is loaded and not placed yet (Watch_ViewLate)
float  rec_wt_vhitch;            // frames left that do not advance the clock
float  rec_wt_trfn;              // `replay trace frames`: real frames left to print
// The engine's host_frametime, bound by name (pr_csqc.c:9079).
float  clframetime;

/*
  The stage and checkpoint records, lifted out of the sample stream at load.

  Collected up front rather than noticed as the clock passes them, because a
  scrub backwards has to rebuild the split list from scratch and re-walking the
  file for it would make a drag cost a full pass per frame.  FS_MAXSPLITS and
  FS_MAXCPS are both 24, so 64 cannot overflow on a legal file; the guard is
  there for an illegal one.
*/
#define WT_EVMAX 64
float  rec_wt_evkind[WT_EVMAX];  // SPK_STAGE or SPK_CP
float  rec_wt_evseg[WT_EVMAX];   // segment, or checkpoint ordinal
float  rec_wt_evtick[WT_EVMAX];
float  rec_wt_evn;
float  rec_wt_evshown;           // how many are in the split list right now

// Patch 750: an import has no `stage` or `cp` records.  Its crossings of this map's
// zones, by the server's rule (Watch_ZoneEvents), as it opens,
// appended to the table above in time order.
#define WT_ZONEMS   3           // P2753: ms of a frame Watch_ZoneEvents may take once the replay plays (it was 1024 lines)
float  rec_wt_zon;              // 1 reading, 2 done, 0 the file has its own
float  rec_wt_zat;              // the job's line
float  rec_wt_zseg, rec_wt_zcp; // the stage reached and the furthest checkpoint
float  rec_wt_zcz;              // the checkpoint region touched last tick (run_t_cpzone)
vector rec_wt_zpo;              // the sample before
float  rec_wt_zhave, rec_wt_zn;
float *rec_wt_zl;               // every END, STAGE and CHECKPOINT region, table order
float *rec_wt_zb;                       // P2753: each of those regions' bounds, 6 a region (Watch_ZoneEvents)

// Patch 395: the stage windows (Watch_StageWindow).
#define WT_STGMAX 24                  // sv_timer.qc FS_MAXSPLITS (server-only define)
float  rec_wt_pw0[WT_STGMAX];         // a seg's `stagepost` window, ticks; -1 none
float  rec_wt_pw1[WT_STGMAX];
float  rec_wt_abandon;                // an `abandon` record: no finish row

/*
  Patch 778: THE FAILED ATTEMPTS, "show only successful stages ... like the remove
  stills".  An attempt starts at `stagestart <seg>` (leaving the box) and fails at
  `restart <seg>` (back in it, or `!r`).  A segment that restarted is unsuccessful
  from its `stage` entry to its last attempt's start; an abandoned run's last one to
  the end.  One span a segment, run seconds, in order (Watch_Scan pass one).
*/
#define WT_FAILMAX 24
#define WT_FAILLEAD 0.5               // a skip lands this far ahead of the attempt
float  rec_wt_ft0[WT_FAILMAX];
float  rec_wt_ft1[WT_FAILMAX];
float  rec_wt_ftseg[WT_FAILMAX];
float  rec_wt_ftn;
float  rec_wt_ftover;                 // spans past WT_FAILMAX, reported by `replay status`
float  rec_wt_ftline;                 // hud_watch_path_fails the line was built with
float  rec_wt_la[WT_STGMAX];          // a seg's last attempt: `stagestart` or `restart` tick
float  wt_fseg, wt_fent, wt_frest, wt_fss;  // pass one's segment, entry, restart, start
float  wt_zsz, wt_zarm, wt_zhold;     // Patch 820: the zone pass's stage box and its state
float  rec_wt_winseg;                 // the window's seg, -1 none
float  rec_wt_wint0, rec_wt_wint1;    // its start and stop, run seconds
// Patch 431: what the bar, seeks and playback cover -- the file, or the window
// from 1 s before its start (rec_wt_wincut).
float  rec_wt_vt0, rec_wt_vt1;
float  rec_wt_wincut;
float  rec_wt_wantleg;                // the stage (leg) to cut to as the file opens, 0 none
float  rec_wt_bt0, rec_wt_bt1;        // what Watch_ScanRange last built
float  rec_wt_bline;                  // ...and the line it started on
float  rec_wt_wina, rec_wt_winb;      // the window in ticks, and how it was found
string rec_wt_winhow;

// Patch 432: the path is slot 0 of the run lines (cl_lines.qc), every sample of
// the built range.  It replaced 1024 control points and a 2048-point spline, which
// on a long run chose a control every 34 samples (~0.5 s) and drew a vague line.
float  rec_wt_snlast;            // Watch_ScanPair's last verdict: 1 record, 2 kinematic
float  rec_wt_cnt;               // samples the last Watch_ScanRange walked
float  rec_wt_bench;             // `replay bench <n>`: the next draw runs n times
float  rec_wt_p2pts;             // points the last Watch_Path2D projected

/*
  What the screen-space drawer did on the last rendered frame, for `replay
  status`.  Declared up here with the path tables rather than beside the drawer,
  because Watch_Path -- which runs BEFORE renderscene and takes half of the
  probe -- compiles first, and a QC global has to exist before the function that
  reads it.  Same ordering constraint as the two blocks at the top of cl_keys.qc.

  When the line drew nothing at all there was no way to tell "never called" from
  "clipped everything" from "drawn off-screen" from "projected against the wrong
  camera", and those want four different fixes.  Guessing between them cost two
  builds; these five numbers cost none.
*/
float  rec_wt_p2n;               // quads emitted
float  rec_wt_p2clip;            // segments dropped by the near-plane clip
vector rec_wt_p2first;           // where the first quad landed, in screen pixels
vector rec_wt_p2pre;             // a fixed probe projected BEFORE renderscene
vector rec_wt_p2post;            // ...and the same probe projected after it
vector rec_wt_p2axr;             // 64 units RIGHT of the probe, projected
vector rec_wt_p2axu;             // ...and 64 units UP
vector rec_wt_p2min;             // screen bbox of every quad actually emitted
vector rec_wt_p2max;
float  rec_wt_p2wild;            // segments dropped for absurd screen coordinates

/*
===========================================================================
  THE DEAD AIR.  Build 43.

  "the UI of the demo playback should mark parts where the player doesn't move
   as red, and have a selectable option that simply skips those parts during
   playback."

  Found the way everything else that classifies a stretch of this file is found:
  ONE EXTRA TEST INSIDE THE PASS THAT ALREADY WALKS EVERY SAMPLE.  Watch_Scan
  tokenizes all four thousand lines to choose control points, so the velocity is
  already in argv() and this costs a compare.  Per-frame detection was never on
  the table -- the file header's own argument applies unchanged: a scrub runs the
  clock backwards, and re-deriving spans from t0 on every frame of a drag would
  be six thousand iterations per frame.

  WHAT COUNTS AS STILL.  Full recorded speed, including vertical travel: a
  ladder climb or fall must not become dead air just because its sideways
  speed is zero.  hud_watch_idle_speed defaults to 20 u/s; the duration gate
  below keeps a brief slow jump apex from becoming a stationary stretch.

  FOR HOW LONG.  hud_watch_idle_time, 0.5 s.  SEG_MINTIME (0.10) is this
  codebase's existing answer to "too short to be a thing", and this wants to be
  looser than that: half a second of standing still is deliberate, while a tenth
  is a landing, a crouch or a bad tick.

  A SAVE-LOCK HOLD WILL NEVER APPEAR HERE, AND THAT IS CORRECT.  The recorder
  freezes with the clock (see the file header: "rec lines held at 679 across the
  hold"), so a hold costs the file no samples at all and leaves no gap in `t` to
  find.  Only standing still WHILE THE CLOCK RUNS is marked -- which is the only
  kind that costs you a time.  Worth saying because the opposite is the obvious
  guess, and someone will otherwise go looking for the bug that is not there.

  THE PRE-START PAD IS EXCLUDED BY DEFAULT (hud_watch_idle_pad 0).  The approach
  is MEANT to be slow -- it is you walking up to the start box -- and marking two
  seconds of it red at the left end of the bar would say something false about
  the run.  The bar already marks t=0 with its own amber gradation, so the two
  halves are distinguishable without this.

  OVERFLOW IS REPORTED, not silent.  Same trade as the board cap (:1274) and the
  opposite of the segment column's (:1095): a run with more than WT_IDLEMAX
  parked stretches is doing something strange, and a bar that quietly stops
  marking them looks exactly like a run that stopped idling.
===========================================================================
*/
#define WT_IDLEMAX 64

float rec_wt_idt0[WT_IDLEMAX];   // run clock, seconds, where the stretch begins
float rec_wt_idt1[WT_IDLEMAX];   // ...and where it ends
float rec_wt_idn;
float rec_wt_idover;             // stretches the file had that would not fit

/*
  THE BOARD EVENTS, lifted out of the sample stream at load exactly as the stage
  and checkpoint records are, and for the same reason: the build pass walks the
  file forwards once and needs the board that belongs to the sample it is on.

  512 is generous rather than tight.  A surf run boards on every ramp entry --
  tens to a couple of hundred on a long map -- and a run that overflows this is
  one bouncing off a lip at 66 Hz, where the extra entries are the artifact
  SEG_MINTIME exists to absorb.  The overflow is REPORTED rather than silent; a
  segment column missing its last boards is a column that quietly lies.
*/
#define WT_BDMAX 512
float  rec_wt_bdt[WT_BDMAX];     // the run clock, seconds, at the board
float  rec_wt_bdc[WT_BDMAX];     // the engine's counter after it
vector rec_wt_bdn[WT_BDMAX];     // the latched arrival plane
vector rec_wt_bdv[WT_BDMAX];     // the PRE-clip velocity
float  rec_wt_bdn_n;
float  rec_wt_bdover;            // events the file had that would not fit
// Patch 631: the raw energy each board arrived with (board_ein's value), taken
// by the build pass on the sample after its record; WT_NOLEVEL where the pass
// did not walk it.  memalloc'd: csprogs is at fteqcc's global limit.
#define WT_NOLEVEL -1000000000
float *rec_wt_bde;
// Patch 750: an import has no `board` records: the build pass infers its boards where
// ramp contact begins after more than RAMP_GAP off a ramp, the plane from the map
// (Watch_BoardPlane), the pre-clip velocity from the sample before.  And every file's
// leaves (contact's falling edges), which no record carries.  memalloc'd.
float  rec_wt_bdinfer;          // inferring: the file has none of its own
float  rec_wt_bdnoplane;        // contact edges the map showed no ramp face at (skipped)
float *rec_wt_lvt;              // the clock at each leave
float *rec_wt_lvs;              // its horizontal speed
float *rec_wt_lve;              // its level, or WT_NOLEVEL
float  rec_wt_lvn, rec_wt_lvshown, rec_wt_lvover;
float  rec_wt_gndn;             // samples the build pass saw on the ground (`replay boards`)

/*
  THE SEGMENT COLUMN, built once and then only counted into.

  One entry per row Seq_Push produced, in order, with the run tick it was pushed
  at.  A merge rewrites the last entry in place, exactly as it rewrites the last
  row of the live ring -- Watch_SeqRow is called from inside Seq_Push and is told
  which of the two happened, because from outside a merge and a scroll look the
  same (seq_n does not move for either).

  256 rows is about eight times what SEQ_MAX shows, which is what makes scrubbing
  backwards work: the column has to be able to show the twenty-four rows that
  were on screen at any point in the run, not just the last twenty-four.
  2048 since the Momentum imports carry ground contact: every hop is a row, and
  a 499 s bhop_benchpressed run needs ~615.  On the heap (Watch_BuildSeq): ten
  global arrays of 2048 put csprogs past fteqcc's 131072 globals.  Rows past
  the cap are counted (rec_wt_sqover) and said once, as the board cap's are.
*/
#define WT_SQMAX 2048
float *rec_wt_sqkind;
float *rec_wt_sqgain;
float *rec_wt_sqde;
float *rec_wt_sqemax;
float *rec_wt_sqdur;
float *rec_wt_sqpct;
float *rec_wt_sqlau;
float *rec_wt_sqtick;
/*
  BUILD 86 / PATCH 343 -- THE TWO COLUMNS THE CAPTURE NEVER HAD.

  seq_eend arrived in build 65 and seq_sub in build 66, and neither was added
  here, so a replay's column drew them from whatever the BUILD PASS left in the
  live ring -- which is the run's last row, repeated down every line. Every row
  showed the same absolute and the same Jump/Bhop word, and because the numbers
  were plausible nobody read them as missing.

  Both come free: Watch_BuildSeq runs the real segment machine over the file, so
  Seq_Push has already computed them from the .rec's own org/vel and ground
  phases by the time Watch_SeqRow is called. They only had to be kept.

  512 floats. The eight columns beside them are 2048 already, and the budget
  note in AGENTS.md is about the 4096-row tables that forced a 32-bit target.
*/
float *rec_wt_sqeend;
float *rec_wt_sqsub;
float  rec_wt_sqn;
float  rec_wt_sqover;            // rows the cap dropped this build
float  rec_wt_sqshown;           // rows applied to the live ring right now
float  rec_wt_sqbuildtick;       // the tick the build pass is currently on
float  rec_wt_bdshown;           // the board event Board_Compute last ran on
float  rec_wt_bridged;           // build 25: ramp-contact gaps the hold bridged
// The file lines the scan broke the run line on, in order, for Watch_BuildSeq.
#define WT_BKLMAX 4096
float *rec_wt_bkl;
float  rec_wt_bkln;
float  rec_wt_bklover;           // breaks the cap dropped this scan

/*
  The live column, put back where the replay found it.

  ITS OWN ARRAYS AND NOT seq_mk_*, deliberately.  That snapshot belongs to the
  save-lock slots and is keyed by id; borrowing it would mean opening a replay
  silently discarded the snapshot a save had taken, and the save's load would
  then fall through to the file without anything saying why.  Entangling two hold
  state machines is the build 11 dead-load-key bug, and this build already
  refused to do it once for the position freeze (rec_wt_hold vs rec_sl_hold).
  170 floats is a cheap price for not doing it again.
*/
float  rec_wt_svn;
float  rec_wt_svhaslaunch;
float  rec_wt_svkind[SEQ_MAX];
float  rec_wt_svgain[SEQ_MAX];
float  rec_wt_svde  [SEQ_MAX];
float  rec_wt_svemax[SEQ_MAX];
float  rec_wt_svdur [SEQ_MAX];
float  rec_wt_svpct [SEQ_MAX];
float  rec_wt_svlau [SEQ_MAX];
/*
  BUILD 86 -- THE THREE COLUMNS THIS PARK HAD BEEN DROPPING.

  seq_eend (build 65), seq_sub (build 66) and seq_eref (build 86) were never added
  here, and the park is one of the "places that move together" the essays beside
  those arrays warn about -- cl_board.qc's list simply never named this file.  The
  cost was real and silent: Watch_BuildSeq runs the segment machine over the FILE,
  so it overwrites all three, and Watch_SeqApply refills only the seven that are
  parked.  Stopping a replay therefore handed the player's own column back with
  every row's absolute (and every air row's Jump/Bhop/Air word) belonging to the
  demo they had just watched.

  All three, not just the new one: an absolute and the reference it is measured
  against are one value in two halves, and restoring either without the other
  would pair a row's energy with a zero from a different run.
*/
float  rec_wt_sveend[SEQ_MAX];
float  rec_wt_svsub [SEQ_MAX];
float  rec_wt_sveref[SEQ_MAX];
float  rec_wt_svheld;            // a snapshot is out; Watch_Stop must restore it

// The .rec sample columns, named so the tokenize calls below read as English.
#define WT_C_T      0
#define WT_C_ORG    1           // +2, +3
#define WT_C_VEL    4           // +5, +6
#define WT_C_PITCH  7
#define WT_C_YAW    8
#define WT_C_FLAGS  9
#define WT_C_KEYS  10
#define WT_C_MOVE  11           // +12, +13 -- fwd, side, up
#define WT_C_NORM  14           // +15, +16 -- v4, the plane under you
#define WT_C_V4N   17           // a v4 sample has at least this many columns

// SV_RecFlags' bits (WT_F_ONGROUND/DUCKED/JUMP/ATTACK/RAMP) moved to
// shared/sh_defs.qc in Patch 449: cl_lines.qc classifies contact from them and
// compiles before this file.

// The .view sample columns.
#define WT_V_CLTIME 0
#define WT_V_CMD    1           // clientcommandframe
#define WT_V_TICKS  2
#define WT_V_PITCH  3
#define WT_V_YAW    4
#define WT_V_KEYS   5

/*
  Is this line a sample or a record?

  A sample begins with its timestamp, so with a digit or a minus; every record
  begins with its keyword.  Testing the first character rather than tokenizing
  matters: the load scan looks at every line in the file and tokenizing all six
  thousand of them to find the dozen that are records would be most of the load
  time for none of the information.
*/
// BUILD 24: the body moved to FS_IsSample in shared/sh_defs.qc, beside the tag
// and path spellers, because the SERVER needs the same test now -- its stage
// slicer has to know which lines carry a `t` it must rebase.  Kept as a name
// because this file calls it in four places.
float(string s) Watch_IsSample = { return FS_IsSample(s); };

/*
  How many segments the replayed track has, straight out of the zone tables --
  which this VM already parsed for the map it is standing on.  The .rec header
  does not carry it, and the live STAT_FS_TIMERSEGS describes whichever leg the
  PLAYER is armed on, which is not necessarily the one being watched.

  Zone_TrackSegs and NOT `max(zone_seg) + 1`, which is what this function said
  when it was first written and which is wrong by one: the END zone's own index
  IS the count, so counting it as a segment made the replay's panel read "stage
  1/6" on surf_aesthetic beside a live panel reading "stage 1/5".  One speller,
  in shared/sh_zones.qc, and the server calls the same one.
*/
float(float track) Watch_TrackSegs = { return Zone_TrackSegs(track); };

// Display only: retain the imported source token in the recording and parser.
string() Watch_SourceName =
{
	if (!strcmp(rec_wt_source, "ksf")) return "CS:S";
	return rec_wt_source;
};

// Replay chrome owns three zoned strings, not frame-temp pointers. Header
// data is immutable between Watch_Free and the next accepted Watch_Scan.
string wt_chrome_title, wt_chrome_duration, wt_chrome_paused;
// P2398: set only for a review copy (Watch_ReviewPending); a board replay never has them.
float wt_review, wt_review_mark, wt_review_at;
string wt_review_label;
float wt_chrome_cut, wt_chrome_seg, wt_chrome_start, wt_chrome_end;
float wt_chrome_ticks;
float wt_turn_line, wt_turn_key, wt_turn_rate, wt_turn_view;

void() Watch_ChromeTextClear =
{
	if (wt_chrome_title != "") strunzone(wt_chrome_title);
	if (wt_chrome_duration != "") strunzone(wt_chrome_duration);
	if (wt_chrome_paused != "") strunzone(wt_chrome_paused);
	wt_chrome_title = wt_chrome_duration = wt_chrome_paused = "";
};

float runpaint_on;
void() RunPaint_Begin;

void() Watch_Free =
{
	wt_review = wt_review_mark = wt_review_at = 0;
	wt_review_label = "";
	runpaint_on = FALSE;
	wt_cam_mode = wt_cam_look = wt_cam_buttons = wt_cam_dt = 0;
	wt_cam_move = '0 0 0';
	wt_turn_line = -1;
	Watch_ChromeTextClear();
	if (rec_wt_rec >= 1)
		buf_del(rec_wt_rec);
	if (rec_wt_view >= 1)
		buf_del(rec_wt_view);
	rec_wt_making = 0;              // P2753
	if (wm_after)
		strunzone(wm_after);
	wm_after = __NULL__;
	if (wn_side)
		memfree(wn_side);
	wn_side = __NULL__;
	wn_i = -1;
	if (wt_lags)
		memfree(wt_lags);
	wt_lags = __NULL__;
	wv_step = wl_step = 0;
	rec_wt_rec  = 0;
	rec_wt_view = 0;
	rec_wt_vown = FALSE;
	rec_wt_vlate = FALSE;
	rec_wt_recn = rec_wt_viewn = 0;
	if (rec_wt_inf)
		memfree(rec_wt_inf);
	rec_wt_inf = __NULL__;
	Line_Clear(0);
	rec_wt_evn  = 0;
	rec_wt_ftn  = 0;                // Patch 778
	if (rec_wt_playmap != "") strunzone(rec_wt_playmap);
	rec_wt_playmap = "";
	rec_wt_on   = FALSE;
	rec_wt_wincut = FALSE;          // Patch 395: no window survives the file
	rec_wt_winseg = -1;
	// a `replay trace frames` still counting would print into the next file
	if (rec_wt_trfn > 0)
		print("wtfe\n");
	rec_wt_trfn = 0;
};

/*
  Patch 431: a file into a line buffer.  buf_loadfile splits with VFS_GETS, one
  VFS_READ per byte, and Windows maps only files up to 5 MB (fs_win32.c:480): a
  bigger one is a ReadFile per byte, 12.9 s for surf_rookie's 6.7 MB .rec.
  FILE_READ reads the file whole on the first fgets and splits it in memory
  (34 ms there).  An empty line is a blank line until the offset reaches the end.
*/
// P1727: max > 0 stops after that many lines (an own view past Rec_ViewPut's cap is refused anyway).
// P2749: the loop below in one call, on an engine that has it.
float(float fh, float buf, float max, optional float limit) buf_readlines = #0:buf_readlines;
float(string path, float buf, float max) Watch_BufLoadMax =
{
	local float fh, n, lines;
	local string l;

	fh = fopen(path, FILE_READ);
	if (fh < 0)
		return FALSE;
	if (checkbuiltin(buf_readlines))
	{
		buf_readlines(fh, buf, max);
		fclose(fh);
		return TRUE;
	}
	n = fsize(fh);
	lines = 0;
	while (1)
	{
		l = fgets(fh);
		if (l == "")
		if (fseek(fh) >= n)
			break;
		bufstr_add(buf, l, TRUE);
		lines++;
		if (max > 0 && lines >= max)
			break;
	}
	fclose(fh);
	return TRUE;
};

float(string path, float buf) Watch_BufLoad = { return Watch_BufLoadMax(path, buf, 0); };

// P814: online names carry a database ID, while a player's private staged
// view is keyed by the recording nonce. Never borrow it by name or duration.
string(float buf, string key) Watch_BufValue =
{
	local float i, n;
	local string s, prefix;

	prefix = strcat(key, " ");
	n = strlen(prefix);
	for (i = 0; i < buf_getsize(buf); i++)
	{
		s = bufstr_get(buf, i);
		if (!strcmp(s, "begin"))
			break;
		if (!strcmp(substring(s, 0, n), prefix))
			return substring(s, n, strlen(s) - n);
	}
	return "";
};

// Decimal grammar plus float32 finiteness; stof alone also accepts junk as zero.
float(string s, float limit) Watch_OwnViewNumber =
{
	local float i, c, len, digits, expstart, value;

	len = strlen(s);
	i = digits = 0;
	c = str2chr(s, i);
	if (c == 43 || c == 45)
		i++;
	for (; i < len; i++)
	{
		c = str2chr(s, i);
		if (c < 48 || c > 57)
			break;
		digits++;
	}
	if (str2chr(s, i) == 46)
	{
		i++;
		for (; i < len; i++)
		{
			c = str2chr(s, i);
			if (c < 48 || c > 57)
				break;
			digits++;
		}
	}
	if (digits == 0)
		return FALSE;
	c = str2chr(s, i);
	if (c == 69 || c == 101)
	{
		i++;
		c = str2chr(s, i);
		if (c == 43 || c == 45)
			i++;
		expstart = i;
		for (; i < len; i++)
		{
			c = str2chr(s, i);
			if (c < 48 || c > 57)
				break;
		}
		if (i == expstart)
			return FALSE;
	}
	if (i != len)
		return FALSE;
	value = stof(s);
	return (value >= -limit && value <= limit);
};

// P1727: an own view's numbers by their first and last characters plus float32 finiteness. Watch_OwnViewNumber's
// grammar walks every character, ~300 runaway steps a row, and a long own view (400 k rows) ran its open past
// QC's 100 M limit (Akatosh, 22 Nov). Words, nan/inf and a cut-off exponent still fail; a damaged middle
// character ("1x2") passes as the number before it.
float(string s, float limit) Watch_ViewNumber =
{
	local float c, value;

	c = str2chr(s, 0);
	if (!((c >= 48 && c <= 57) || c == 43 || c == 45 || c == 46))
		return FALSE;
	c = str2chr(s, strlen(s) - 1);
	if (c < 48 || c > 57)
		return FALSE;
	value = stof(s);
	return (value >= -limit && value <= limit);
};

float wt_ownrows;	// P1727: rows the last Watch_OwnViewValid's row loop reached (its runaway cost)
float(float buf, string map, string nonce, float cached) Watch_OwnViewValid =
{
	local float i, j, n, rows, first, frames, column, limit, lw;
	local string s;

	rows = buf_getsize(buf);
	// Patch 1938: a run's file may declare its r_latewarp between `hid` and `begin` (`latewarp <mode> <max>`, then
	// optionally `positional 1`; cl_replay.qc Rec_ViewWriteDeclared): up to two lines more than FS_VIEWHEAD.
	lw = 0;
	if (substring(bufstr_get(buf, 3 + cached), 0, 9) == "latewarp ")
	{
		lw = 1;
		if (bufstr_get(buf, 4 + cached) == "positional 1")
			lw = 2;
	}
	first = FS_VIEWHEAD + cached + lw;
	if (rows <= first + cached)
		return FALSE;
	// P1727: no longer than Rec_ViewPut writes (its line cap counts the header), so the open stays bounded.
	if (rows > FS_VIEWMAX + cached * 2 + lw)
		return FALSE;
	// Recover only the currently emitted native schema, not unknown versions.
	if (strcmp(bufstr_get(buf, 0), "FTESURF-VIEW 2"))
		return FALSE;
	if (strcmp(bufstr_get(buf, 1 + cached), strcat("map ", map)))
		return FALSE;
	s = bufstr_get(buf, 2 + cached);
	if (strcmp(s, "hid 0"))
	if (strcmp(s, "hid 1"))
		return FALSE;
	if (strcmp(bufstr_get(buf, first - 1), "begin"))
		return FALSE;
	if (cached)
	{
		if (strcmp(bufstr_get(buf, 1), sprintf("owncache %s %d", nonce, rows - 2)))
			return FALSE;
		if (strcmp(bufstr_get(buf, rows - 1), sprintf("owncache-end %s %d", nonce, rows - 2)))
			return FALSE;
	}
	// Full float32 range, without a near-limit numeric compiler literal.
	limit = stof("3.4028234663852886e38");
	frames = 0;
	for (i = first; i < rows - cached; i++)
	{
		wt_ownrows = i;
		n = tokenize(bufstr_get(buf, i));
		column = 0;
		if (!strcmp(argv(0), "ghost"))
		{
			if (n != 4)
				return FALSE;
			if (strcmp(argv(1), "0"))
			if (strcmp(argv(1), "1"))
				return FALSE;
			column = 1;
		}
		else
		{
			if (n != 6)
				return FALSE;
			frames++;
		}
		for (j = column; j < n; j++)
			if (!Watch_ViewNumber(argv(j), limit))
				return FALSE;
	}
	return (frames > 0);
};

float(string path, float buf) Watch_OwnViewLoad =
{
	local float fh, bytes;

	fh = fopen(path, FILE_READ);
	if (fh < 0)
		return FALSE;
	bytes = fsize(fh);
	fclose(fh);
	if (bytes <= 0 || bytes >= 67108864)
		return FALSE;
	return Watch_BufLoadMax(path, buf, FS_VIEWMAX + 3);
};

// A viewing copy carries a one-way association only. Never splice the public
// value into a path. The candidate must be a local staged or cached basename,
// and still pass the nonce syntax, map, schema and completion checks below.
string(string key, string prefix, string suffix) Watch_OwnViewMatch =
{
	local float h, i, n;
	local string name, id;
	if (strlen(key) != 64) return "";
	h = search_begin(strcat(prefix, "*", suffix), FS_NAMESORT, TRUE);
	if (h < 0) return "";
	n = min(search_getsize(h), 4096);
	for (i = 0; i < n; i++)
	{
		name = search_getfilename(h, i);
		if (strlen(name) != strlen(prefix) + 32 + strlen(suffix)) continue;
		id = substring(name, strlen(prefix), 32);
		if (strcmp(strtolower(digest_hex("SHA256", strcat("WOS-view-v1:", id))), key)) continue;
		search_end(h);
		return id;
	}
	search_end(h);
	return "";
};

float(string path, float recbuf) Watch_OnlineOwnView =
{
	local float i, c, buf, trimmed, fh, search, exists, good;
	local string nonce, map, source, cache;

	if (strcmp(substring(path, 0, 12), "data/online/"))
		return 0;
	// A full-run staged view must not be mistaken for a rebased stage slice.
	if (strcmp(Watch_BufValue(recbuf, "leg"), "0"))
		return 0;
	nonce = Watch_BufValue(recbuf, "nonce");
	if (!strlen(nonce))
	{
		cache = strzone(Watch_BufValue(recbuf, "viewkey"));
		nonce = Watch_OwnViewMatch(cache, "data/staged/", ".view");
		if (!strlen(nonce)) nonce = Watch_OwnViewMatch(cache, "data/online/own_", ".ownview");
		strunzone(cache);
	}
	nonce = strzone(nonce);
	good = (strlen(nonce) == 32);
	for (i = 0; i < strlen(nonce); i++)
	{
		c = str2chr(nonce, i);
		if (!((c >= 48 && c <= 57) || (c >= 97 && c <= 102)))
			good = FALSE;
	}
	if (!good)
	{
		strunzone(nonce);
		return 0;
	}
	map = strzone(Watch_BufValue(recbuf, "map"));
	if (strlen(map) == 0)
	{
		strunzone(nonce);
		strunzone(map);
		return 0;
	}
	source = strzone(sprintf("data/staged/%s.view", nonce));
	// Bounded independently of the online map/player/database-ID filename.
	cache = strzone(sprintf("data/online/own_%s.ownview", nonce));
	exists = FALSE;
	search = search_begin(cache, TRUE, TRUE);
	if (search >= 0)
	{
		exists = (search_getsize(search) > 0);
		search_end(search);
	}
	buf = buf_create_ex("string", 0);
	good = FALSE;
	wt_ownrows = 0;
	if (buf >= 1)
	if (Watch_OwnViewLoad(cache, buf))
		good = Watch_OwnViewValid(buf, map, nonce, TRUE);
	if (good)
	{
		// The completion record must never enter frame/index interpolation.
		trimmed = buf_create_ex("string", 0);
		if (trimmed >= 1)
		{
			for (i = 0; i < buf_getsize(buf) - 1; i++)
				bufstr_add(trimmed, bufstr_get(buf, i), TRUE);
			buf_del(buf);
			buf = trimmed;
		}
		else
			good = FALSE;
	}
	if (good)
		print("replay: using your cached per-frame view\n");
	else if (wt_ownrows > FS_VIEWMAX / 4)
	{
		// P1727: checking most of a long damaged cache and then the staged view could pass the runaway limit in one call
		print("^3replay: your cached per-frame view is damaged -- not used\n");
		if (buf >= 1)
			buf_del(buf);
		buf = 0;
	}
	else
	{
		if (buf >= 1)
			buf_del(buf);
		buf = buf_create_ex("string", 0);
		if (buf >= 1)
		if (Watch_OwnViewLoad(source, buf))
			good = Watch_OwnViewValid(buf, map, nonce, FALSE);
		if (good)
		{
			print("replay: recovered your staged per-frame view\n");
			// Renderer-only cache, never submitted/graded evidence. Nonce-keyed
			// names prevent borrowing frames after an equal-time row changes run.
			// Count and terminal record detect short copies; existing targets stay.
			if (!exists)
			{
				fh = fopen(cache, FILE_WRITE);
				if (fh >= 0)
				{
					fputs(fh, strcat(bufstr_get(buf, 0), "\n"));
					fputs(fh, sprintf("owncache %s %d\n", nonce, buf_getsize(buf)));
					for (i = 1; i < buf_getsize(buf); i++)
						fputs(fh, strcat(bufstr_get(buf, i), "\n"));
					fputs(fh, sprintf("owncache-end %s %d\n", nonce, buf_getsize(buf)));
					fclose(fh);
				}
			}
		}
	}
	strunzone(nonce);
	strunzone(map);
	strunzone(source);
	strunzone(cache);
	if (!good)
	{
		if (buf >= 1)
			buf_del(buf);
		return 0;
	}
	return buf;
};

// ---- Patch 378: the interpolation tables, built inside Watch_Scan's pass two ----

void() Watch_TablesReset =
{
	rec_wt_snn = rec_wt_snover = rec_wt_snrec = rec_wt_snkin = 0;
	rec_wt_nfit0 = rec_wt_nfit1 = rec_wt_nfit2 = rec_wt_nveto = 0;
	rec_wt_dkn = rec_wt_dkover = rec_wt_dkfix = 0;
	rec_wt_sfrc = rec_wt_sveto = rec_wt_sride = rec_wt_sdkrst = FALSE;
	rec_wt_sstitch = FALSE;
	rec_wt_sphase = 0;
	rec_wt_spress = 0;
};

/*
  A record between two samples, for the interval they bound.  Only w/p/r lines
  are tokenized, so an `in` row costs one str2chr.  warp kinds per the grammar
  block (sv_timer.qc): tele/telerel/bhop/zone move the body, speed/push/lift only
  its velocity, and an unknown kind is left to Interp_Fit.  `ride` vetoes the
  kinematic test while its carrier moves the body (surf_trance's boosters).
*/
// Patch 433: what a record says about the sample pair it sits in, as bits, so the
// scan and a board line's build (Watch_LineJobStep) classify alike.
#define WTR_FORCE   1           // the body moved: a snap
#define WTR_VETO    2           // only its velocity: no kinematic snap
#define WTR_REWIND  4           // a restart: no duck slide spans it
#define WTR_RIDE    8           // a `ride`: RIDEON says whether its carrier is armed
#define WTR_RIDEON 16
#define WTR_STITCH 32           // Patch 449: a save state was loaded here

/*
  THE WISHDIR, THE WAY AirMove BUILDS IT: the usercmd's forward and side
  against the .rec's yaw (the angle the server simulated the tick with, not the
  finer .view one), flattened BEFORE normalising.  input_movevalues is zeroed
  while a replay is up, so it is rebuilt from the file.

  Patch 453 pulled it out of Watch_Sample: the run line now needs the same
  vector for every sample of the file, not just the one under the playhead, and
  a second copy of this would be a second answer to "which way were they
  pushing" -- which is half of what the air-control grade is measured against.
*/
vector(float yaw, float fwdmove, float sidemove) Watch_WishOf =
{
	local vector fwd, rgt, w;

	if (fwdmove == 0 && sidemove == 0)
		return '0 0 0';
	makevectors([0, yaw, 0]);
	fwd = v_forward;  fwd_z = 0;
	rgt = v_right;    rgt_z = 0;
	if (vlen(fwd) > 0.001) fwd = normalize(fwd);
	if (vlen(rgt) > 0.001) rgt = normalize(rgt);
	w = fwd * fwdmove + rgt * sidemove;
	w_z = 0;
	if (vlen(w) < 0.001)
		return '0 0 0';
	return normalize(w);
};

float(string s) Watch_RecordBits =
{
	local float c, n;
	local string k, kind;

	c = str2chr(s, 0);
	if (c != 119 && c != 112 && c != 114)       // 'w' 'p' 'r'
		return 0;
	n = tokenize(s);
	k = argv(0);
	if (k == "warp")
	{
		if (n < 4)
			return 0;
		kind = argv(3);
		if (FS_IsSample(kind))                  // v9: argv(3) is the <row>
		if (n >= 5)
			kind = argv(4);
		if (kind == "tele" || kind == "telerel" || kind == "bhop" || kind == "zone")
			return WTR_FORCE;
		if (kind == "speed" || kind == "push" || kind == "lift")
			return WTR_VETO;
		return 0;
	}
	if (k == "portal")
		return WTR_FORCE;
	// `restart` is a STAGE restart and is not a stitch: what makes a run
	// segmented is a save state coming back, which is resume/retry (Patch 449).
	if (k == "restart")
		return WTR_FORCE | WTR_REWIND;
	if (k == "resume" || k == "retry")
		return WTR_FORCE | WTR_REWIND | WTR_STITCH;
	if (k == "ride")
	if (n >= 7)
	{
		if (argv(3) == "arm")
		if (stof(argv(4)) != 0 || stof(argv(5)) != 0 || stof(argv(6)) != 0)
			return WTR_VETO | WTR_RIDE | WTR_RIDEON;
		return WTR_VETO | WTR_RIDE;
	}
	return 0;
};

void(string s) Watch_ScanRecord =
{
	local float k;

	k = Watch_RecordBits(s);
	if (k & WTR_FORCE)
		rec_wt_sfrc = TRUE;
	if (k & WTR_VETO)
		rec_wt_sveto = TRUE;
	if (k & WTR_REWIND)
		rec_wt_sdkrst = TRUE;
	if (k & WTR_RIDE)
		rec_wt_sride = (k & WTR_RIDEON) ? TRUE : FALSE;
	if (k & WTR_STITCH)
		rec_wt_sstitch = TRUE;
};

void(float ts, float te, float u0, float rate) Watch_DuckSeg =
{
	if (rec_wt_dkn >= WT_DKMAX)
	{
		rec_wt_dkover = rec_wt_dkover + 1;
		return;
	}
	rec_wt_dks[rec_wt_dkn] = ts;
	rec_wt_dke[rec_wt_dkn] = te;
	rec_wt_dku[rec_wt_dkn] = u0;
	rec_wt_dkr[rec_wt_dkn] = rate;
	rec_wt_dkn = rec_wt_dkn + 1;
};

/*
  The pair (previous sample, this one): its Interp_Fit verdict and snap, and the
  duck machine.  The DUCKED bit is pmove.ducked, which flips at the END of a
  ground slide (sv_user.c:8412), so slides are anchored on the flip: a duck
  runs [press, flip], an unduck [flip - WT_UNDUCK_T, flip] -- exact even when a
  ceiling held the player down.  In the air both are instant.
*/
void(float t, vector o, vector v, float fl, float key) Watch_ScanPair =
{
	local float dt, fit, snap, g, h, k, pg, ph, pk, u0;

	if (rec_wt_sride)
		rec_wt_sveto = TRUE;
	rec_wt_snlast = 0;
	dt = t - rec_wt_spt;
	if (dt > 0)
	{
		fit = Interp_Fit(rec_wt_spo, rec_wt_spv, o, v, dt);
		if (fit == INTERP_SNAP)        rec_wt_nfit0 = rec_wt_nfit0 + 1;
		else if (fit == INTERP_LINEAR) rec_wt_nfit1 = rec_wt_nfit1 + 1;
		else                           rec_wt_nfit2 = rec_wt_nfit2 + 1;

		snap = 0;
		if (rec_wt_sfrc)
			snap = 1;
		else if (fit == INTERP_SNAP)
		{
			if (rec_wt_sveto)
				rec_wt_nveto = rec_wt_nveto + 1;
			else
				snap = 2;
		}
		rec_wt_snlast = snap;
		if (snap)
		{
			if (snap == 1) rec_wt_snrec = rec_wt_snrec + 1;
			else           rec_wt_snkin = rec_wt_snkin + 1;
			if (rec_wt_snn < WT_SNAPMAX)
			{
				rec_wt_snt[rec_wt_snn] = rec_wt_spt;
				rec_wt_snk[rec_wt_snn] = snap;
				rec_wt_snn = rec_wt_snn + 1;
			}
			else
				rec_wt_snover = rec_wt_snover + 1;
		}
	}

	g  = fl & WT_F_ONGROUND;
	h  = (fl & WT_F_DUCKED) ? 1 : 0;
	k  = (key & FSI_DUCK) ? 1 : 0;
	pg = rec_wt_spfl & WT_F_ONGROUND;
	ph = (rec_wt_spfl & WT_F_DUCKED) ? 1 : 0;
	pk = (rec_wt_spkey & FSI_DUCK) ? 1 : 0;
	// A save-state rewind: no slide spans it, and a release slide still running
	// (the only kind that ends past its sample) stops at the last sample before.
	if (rec_wt_sdkrst)
	{
		rec_wt_sphase = 0;
		if (rec_wt_dkn > 0)
		if (rec_wt_dke[rec_wt_dkn - 1] > rec_wt_spt)
			rec_wt_dke[rec_wt_dkn - 1] = rec_wt_spt;
		return;
	}

	if (h && !ph)
	{
		if (rec_wt_sphase == 1)
		{
			// in the air the rest of the slide is instant: Watch_Sample lerps it
			Watch_DuckSeg(rec_wt_spress, pg ? t : rec_wt_spt, 0, 1 / WT_DUCK_T);
			rec_wt_sphase = 0;
		}
		else if (pg)
			rec_wt_dkfix = rec_wt_dkfix + 1;
	}
	else if (ph && !h)
	{
		if (pg)
			Watch_DuckSeg(t - WT_UNDUCK_T, t, 1, -1 / WT_UNDUCK_T);
		rec_wt_sphase = 0;
	}
	else if (!h)
	{
		if (rec_wt_sphase == 1 && pk && !k)
		{
			// released part way down: Duck() inverts the elapsed time
			u0 = (t - rec_wt_spress) / WT_DUCK_T;
			if (u0 > 1)
				u0 = 1;
			Watch_DuckSeg(rec_wt_spress, t, 0, 1 / WT_DUCK_T);
			Watch_DuckSeg(t, t + u0 * WT_UNDUCK_T, u0, -1 / WT_UNDUCK_T);
			rec_wt_sphase = 0;
		}
		else if (rec_wt_sphase == 0 && k && !pk && g)
		{
			rec_wt_sphase = 1;
			rec_wt_spress = t;
		}
	}
};

/*
  P1953: which run time the server ran each numbered usercmd at, from the .rec.

  `cseq n` numbers the next `in`/`fzin` row and each later row counts on by one; a
  later part of a split command (fl 8, the last column, on either) repeats its
  command's, and one straight after a `cseq n` has that n, so n + 1 is next.  The
  sample after a packet's rows is its last row's time, one tick a row.  Kept as
  ranges that count a command a tick; a change of either starts another.  More than
  WT_CNMAX ranges, or WT_CBMAX reconnects (the count starts again), is left to the
  fallback.
*/
#define WT_CNMAX 2048
#define WT_CNP   64             // rows kept for one sample
#define WT_CBMAX 16
float(float c, float j) Watch_ViewTau;
float  rec_wt_cmdseq;           // the header's `cmdseq`
float  rec_wt_cn0[WT_CNMAX];    // first and last number
float  rec_wt_cn1[WT_CNMAX];
float  rec_wt_cnrt[WT_CNMAX];    // the first one's run time
float  rec_wt_cnn;              // ranges; 0 = frames are placed by the tick stat
float  rec_wt_cnc;              // the range the last lookup found
float  rec_wt_cb0[WT_CBMAX];    // where the count started again
float  rec_wt_cbn;
float  rec_wt_vcin;             // view frames placed by number, and not in the .rec
float  rec_wt_vcout;
float  wt_cnp[WT_CNP];
#define WT_CNWORK 2000000       // steps of block searches, about 6 VM steps each: a file made to miss is refused
float  wt_cnwork;
#define WM_CHECK 16             // P2753: lines between a slice's looks at the clock
float  wl_best, wl_bs, wl_zero;
float  wk_a, wk_out, wk_want;   // Watch_ViewCheck's next knot (-1 not begun)
float  wv_i, wv_n, wv_np, wv_fresh;                             // and what one of its walks carries over a slice
float  wv_pend, wv_ghost, wv_prevc, wv_prevk, wv_kc, wv_prevo, wv_stride;
float  wt_walk;                 // .rec lines one lookup reads past its index line
#define WT_WALKALL 1500000      // and all of them together, about 6 steps a line
float  wt_walked;

// Number N ran at T.  FALSE: there is no room for another range.
float(float N, float T) Watch_CmdAdd =
{
	local float m;

	m = rec_wt_cnn - 1;
	if (m >= 0)
	if (N == rec_wt_cn1[m] + 1)
	if (fabs(T - rec_wt_cnrt[m] - (N - rec_wt_cn0[m]) * rec_wt_tickrate) < rec_wt_tickrate * 0.25)
	{
		rec_wt_cn1[m] = N;
		return TRUE;
	}
	if (rec_wt_cnn >= WT_CNMAX)
		return FALSE;
	if (m < 0 || N <= rec_wt_cn1[max(m, 0)])
	{
		if (rec_wt_cbn >= WT_CBMAX)
			return FALSE;
		rec_wt_cb0[rec_wt_cbn] = rec_wt_cnn;
		rec_wt_cbn = rec_wt_cbn + 1;
	}
	rec_wt_cn0[rec_wt_cnn] = rec_wt_cn1[rec_wt_cnn] = N;
	rec_wt_cnrt[rec_wt_cnn] = T;
	rec_wt_cnn = rec_wt_cnn + 1;
	return TRUE;
};

void() Watch_CmdBegin =
{
	rec_wt_cnn = rec_wt_cnc = rec_wt_cbn = wt_cnwork = 0;
	wv_n  = -1;
	wv_np = 0;
	wv_fresh = FALSE;
	wv_i = rec_wt_rec0;
	if (rec_wt_view < 1 || !rec_wt_cmdseq || rec_wt_tickrate <= 0)
		wv_i = rec_wt_recn;
};

// P2753: a slice of `ms` (0: all of it); TRUE once the .rec is walked.
float(float ms) Watch_CmdScan =
{
	local float i, c, n, np, q, l, t, fz, fresh, at;
	local string s;

	n  = wv_n;                  // the next row's number, -1 none
	np = wv_np;
	fresh = wv_fresh;           // a cseq since the last row
	at = gettime(2);
	for (i = wv_i; i < rec_wt_recn; i = i + 1)
	{
		if (ms)
		if (!(i & (WM_CHECK - 1)))
		if (gettime(2) - at > ms * 0.001)
		{
			wv_i  = i;
			wv_n  = n;
			wv_np = np;
			wv_fresh = fresh;
			return FALSE;
		}
		s = bufstr_get(rec_wt_rec, i);
		c = str2chr(s, 0);
		if (c == 45 || (c >= 48 && c <= 57))
		{
			if (np < 1)
				continue;
			t = stof(s);
			if (np <= WT_CNP && fabs(t) < 16777216)
			{
				for (q = 0; q < np; q = q + 1)
					if (wt_cnp[q] >= 0)
					if (!Watch_CmdAdd(wt_cnp[q], t - (np - 1 - q) * rec_wt_tickrate))
					{
						rec_wt_cnn = 0;
						return TRUE;
					}
			}
			np = 0;
			continue;
		}
		if (c == 105 || c == 102)       // `in ` and `fzin `, not `inend`
		{
			fz = (c == 102);
			if (fz)
			{
				if (substring(s, 0, 5) != "fzin ")
					continue;
			}
			else if (str2chr(s, 2) != 32)
				continue;
			l = strlen(s);
			c = -1;
			if (str2chr(s, l - 2) == 32 && str2chr(s, l - 1) < 56)  // fl under 8
			{
				c = n;
				if (n >= 0)
					n = n + 1;
			}
			else if (fresh && n >= 0)
				n = n + 1;          // that cseq was this later part's command
			fresh = FALSE;
			if (fz)
				continue;
			if (np < WT_CNP)
				wt_cnp[np] = c;
			np = np + 1;
			continue;
		}
		if (c == 99)
		{
			if (substring(s, 0, 5) == "cseq ")
			{
				fresh = TRUE;
				n = stof(substring(s, 5, 16));
				if (!(n >= 0 && n < 16777216))      // past 2^24 a float cannot count on
					n = -1;
			}
			continue;
		}
		if (c == 112)
		{
			if (substring(s, 0, 6) == "pause ")
				np = 0;
			continue;
		}
		if (c == 114 || c == 115)
			if (substring(s, 0, 7) == "resume " || substring(s, 0, 8) == "session " || substring(s, 0, 6) == "retry ")
				np = 0;
	}
	return TRUE;
};

/*
  The run time of usercmd N, -1 when the .rec does not have it.  The tick stat k on
  the same line is a round trip behind it, which tells a number one connection used
  from the same number on the next.  -2: too much searching (WT_CNWORK).
*/
float(float N, float k) Watch_CmdTime =
{
	local float b, lo, hi, m, T;

	for (b = -1; b < rec_wt_cbn; b = b + 1)
	{
		if (b < 0)
			lo = rec_wt_cnc;
		else
		{
			wt_cnwork = wt_cnwork + 1;
			if (wt_cnwork > WT_CNWORK)
				return -2;
			lo = rec_wt_cb0[b];
			hi = rec_wt_cnn - 1;
			if (b + 1 < rec_wt_cbn)
				hi = rec_wt_cb0[b + 1] - 1;
			while (lo < hi)
			{
				wt_cnwork = wt_cnwork + 1;
				m = ceil((lo + hi) / 2);
				if (rec_wt_cn0[m] <= N)
					lo = m;
				else
					hi = m - 1;
			}
		}
		if (!(N >= rec_wt_cn0[lo] && N <= rec_wt_cn1[lo]))      // a nan is not in it
			continue;
		T = rec_wt_cnrt[lo] + (N - rec_wt_cn0[lo]) * rec_wt_tickrate;
		if (!(T >= 0 && T - k * rec_wt_tickrate >= -0.5 && T - k * rec_wt_tickrate <= 3))
			continue;
		rec_wt_cnc = lo;
		return T;
	}
	return -1;
};

void(float ln, float c, float o, float brk) Watch_VKnotOpen =
{
	rec_wt_vcline = ln;
	rec_wt_vcend  = ln;
	rec_wt_vcc0   = c;
	rec_wt_vcc1   = c;
	rec_wt_vcoff  = o;
	rec_wt_vcbrk  = brk;
	rec_wt_vco0   = o;
	rec_wt_vcsum  = 0;
	rec_wt_vccnt  = 1;
};

void() Watch_VKnotClose =
{
	if (rec_wt_vkn >= WT_VKMAX)
	{
		rec_wt_vkover = rec_wt_vkover + 1;
		return;
	}
	rec_wt_vkline[rec_wt_vkn] = rec_wt_vcline;
	rec_wt_vkend[rec_wt_vkn]  = rec_wt_vcend;
	rec_wt_vkc0[rec_wt_vkn]   = rec_wt_vcc0;
	rec_wt_vkc1[rec_wt_vkn]   = rec_wt_vcc1;
	rec_wt_vkoff[rec_wt_vkn]  = rec_wt_vcoff;
	if (rec_wt_cnn)
		rec_wt_vkoff[rec_wt_vkn] = rec_wt_vco0 + rec_wt_vcsum / rec_wt_vccnt + rec_wt_tickrate * 0.5;
	rec_wt_vksl[rec_wt_vkn]   = 0;
	rec_wt_vkshort[rec_wt_vkn] = (!rec_wt_cnn && !rec_wt_vcbrk && rec_wt_vcc1 - rec_wt_vcc0 < WT_VSHORT);
	rec_wt_vkbrk[rec_wt_vkn]  = rec_wt_vcbrk;
	rec_wt_vkn = rec_wt_vkn + 1;
};

void() Watch_VSpanEnd =
{
	Watch_VKnotClose();
	rec_wt_vin = FALSE;
	if (rec_wt_vcc1 - rec_wt_vsc0 < 3 * rec_wt_tickrate)
	{
		rec_wt_vkn    = rec_wt_vk0;
		rec_wt_vshort = rec_wt_vshort + 1;
	}
	else
		rec_wt_vspans = rec_wt_vspans + 1;
};

/*
  P1953: a knot more than WT_VDIP under both beside it takes their average (a burst of
  ticks reads early).  Every comparison is with what the knots READ, so one repair
  never feeds the next.  A short knot on the right may read late itself: then the
  lower of the two.  Beside a gap the knot across it counts only where the two agree
  to WT_VDIP, which a load's or a restart's never do.
*/
void() Watch_ViewDips =
{
	local float i, a, b, o;

	a = rec_wt_vkoff[0];
	for (i = 1; i < rec_wt_vkn - 1; i = i + 1)
	{
		o = rec_wt_vkoff[i];
		b = rec_wt_vkoff[i + 1];
		if (o < min(a, b) - WT_VDIP)
		if ((!rec_wt_vkbrk[i] && !rec_wt_vkbrk[i + 1]) || fabs(a - b) < WT_VDIP)
		{
			if (rec_wt_vkshort[i + 1])
				rec_wt_vkoff[i] = min(a, b);
			else
				rec_wt_vkoff[i] = (a + b) * 0.5;
		}
		a = o;
	}
};

// Kept with the knot: a clip that takes the next one away must not move this one's frames.
void() Watch_ViewSlopes =
{
	local float i;

	for (i = 0; i < rec_wt_vkn - 1; i = i + 1)
		if (!rec_wt_vkbrk[i + 1])
		if (rec_wt_vkc0[i + 1] > rec_wt_vkc0[i])
			rec_wt_vksl[i] = (rec_wt_vkoff[i + 1] - rec_wt_vkoff[i]) / (rec_wt_vkc0[i + 1] - rec_wt_vkc0[i]);
};

// Every .view line tokenized once; after pass two, which supplies t0 and t1.
void() Watch_MapBegin =
{
	local float t0;

	rec_wt_vcin = rec_wt_vcout = 0;
	rec_wt_vkn = rec_wt_vkover = rec_wt_vspans = rec_wt_vshort = rec_wt_vstall = 0;
	rec_wt_vkstep = 0;
	rec_wt_vin = FALSE;

	t0 = rec_wt_t0;
	if (t0 < 0)
		t0 = 0;
	wv_stride = (rec_wt_t1 - t0) / WT_VKSPAN;
	if (wv_stride < 1)
		wv_stride = 1;

	wv_pend  = TRUE;
	wv_ghost = FALSE;
	wv_prevc = 0;
	wv_prevk = -1;
	wv_kc    = 0;
	wv_prevo = 0;
	wv_i = rec_wt_view0;
};

// P2753: a slice of `ms` (0: all of it); TRUE once the view is walked and its knots stand.
float(float ms) Watch_ViewMap =
{
	local float i, n, c, k, o, stride, pend, ghost, prevc, prevk, kc, prevo, pit, yaw, at;
	local string s;

	if (rec_wt_view < 1)
		return TRUE;
	stride = wv_stride;
	pend  = wv_pend;
	ghost = wv_ghost;
	prevc = wv_prevc;
	prevk = wv_prevk;
	kc    = wv_kc;
	prevo = wv_prevo;
	o = 0;
	at = gettime(2);
	for (i = wv_i; i < rec_wt_viewn; i = i + 1)
	{
		if (ms)
		if (!(i & (WM_CHECK - 1)))
		if (gettime(2) - at > ms * 0.001)
		{
			wv_i = i;
			wv_pend  = pend;
			wv_ghost = ghost;
			wv_prevc = prevc;
			wv_prevk = prevk;
			wv_kc    = kc;
			wv_prevo = prevo;
			return FALSE;
		}
		s = bufstr_get(rec_wt_view, i);
		c = str2chr(s, 0);
		if (c != 45 && (c < 48 || c > 57))          // FS_IsSample, inline
		{
			tokenize(s);
			if (argv(0) == "ghost")
				ghost = (stof(argv(1)) != 0);
			if (rec_wt_vin)
				Watch_VSpanEnd();
			pend = TRUE;
			continue;
		}
		if (ghost)
			continue;
		n = tokenize(s);
		c = stof(argv(WT_V_CLTIME));
		k = stof(argv(WT_V_TICKS));
		pit = stof(argv(WT_V_PITCH));
		yaw = stof(argv(WT_V_YAW));
		if (n < 6 || !(fabs(c) < 16777216 && fabs(k) < 16777216 && fabs(pit) < 16777216 && fabs(yaw) < 16777216))
		{
			// A damaged line (short, nan, inf, an angle Interp_Wrap reads as 0) ends the span: the lookup walks every line between a
			// knot's first and last, and would stop at it.
			if (rec_wt_vin)
				Watch_VSpanEnd();
			pend = TRUE;
			continue;
		}
		if (rec_wt_cnn)
		{
			k = Watch_CmdTime(stof(argv(WT_V_CMD)), k);
			if (k < -1)
			{
				rec_wt_vkn = 0;
				rec_wt_vin = FALSE;
				return TRUE;
			}
			if (k < 0)
			{
				// Left out, but the lookup walks it: a time out of order ends the span.
				rec_wt_vcout = rec_wt_vcout + 1;
				if (rec_wt_vin)
				if (c < prevc || c - prevc > WT_VGAP)
				{
					Watch_VSpanEnd();
					pend = TRUE;
				}
				continue;
			}
			rec_wt_vcin = rec_wt_vcin + 1;
			o = c - k;
			k = k / rec_wt_tickrate;
		}
		else
			o = c - k * rec_wt_tickrate;
		if (k != prevk)
			kc = c;
		else if (c - kc > WT_VGAP)
		{
			if (rec_wt_vin)
				Watch_VSpanEnd();
			pend  = TRUE;
			prevc = c;
			rec_wt_vstall = rec_wt_vstall + 1;
			continue;
		}
		if (rec_wt_vin)
		if (c - prevc > WT_VGAP || c < prevc || k < prevk || (rec_wt_cnn && fabs(o - prevo) > WT_VGAP))
		{
			Watch_VSpanEnd();
			pend = TRUE;
		}
		if (pend)
		{
			rec_wt_vk0  = rec_wt_vkn;
			rec_wt_vsc0 = c;
			Watch_VKnotOpen(i, c, o, 1);
			rec_wt_vin  = TRUE;
			pend = FALSE;
		}
		else if (c - rec_wt_vcc0 >= stride)
		{
			Watch_VKnotClose();
			Watch_VKnotOpen(i, c, o, 0);
		}
		else
		{
			rec_wt_vcend = i;
			rec_wt_vcc1  = c;
			if (o < rec_wt_vcoff)
				rec_wt_vcoff = o;
			rec_wt_vcsum = rec_wt_vcsum + (o - rec_wt_vco0);
			rec_wt_vccnt = rec_wt_vccnt + 1;
		}
		prevc = c;
		prevk = k;
		prevo = o;
	}
	if (rec_wt_vin)
		Watch_VSpanEnd();

	if (!rec_wt_cnn)
		Watch_ViewDips();
	Watch_ViewSlopes();

	for (i = 1; i < rec_wt_vkn; i = i + 1)
		if (!rec_wt_vkbrk[i])
		{
			o = fabs(rec_wt_vkoff[i] - rec_wt_vkoff[i - 1]);
			if (o > rec_wt_vkstep)
				rec_wt_vkstep = o;
		}
	return TRUE;
};

// P1953: the last indexed .rec line at or before time t.
float(float t) Watch_RecLine =
{
	local float lo, hi, m;

	lo = 0;
	hi = rec_wt_ixn - 1;
	while (lo < hi)
	{
		m = ceil((lo + hi) / 2);
		if (rec_wt_ixt[m] <= t)
			lo = m;
		else
			hi = m - 1;
	}
	return rec_wt_ixline[lo];
};

float  wt_prt;                  // the view line Watch_ViewProbe picked: its run time
float  wt_prp;                  // and angles
float  wt_pry;

// P1953: the view line a fraction f (0..1) of the way through the time knots a..b-1 cover.
float(float a, float b, float f) Watch_ViewProbe =
{
	local float j, t, d, ln;
	local string s;

	t = 0;
	for (j = a; j < b; j = j + 1)
		t = t + rec_wt_vkc1[j] - rec_wt_vkc0[j];
	if (t <= 0)
		return FALSE;
	t = t * f;
	for (j = a; j < b - 1; j = j + 1)
	{
		d = rec_wt_vkc1[j] - rec_wt_vkc0[j];
		if (t < d)
			break;
		t = t - d;
	}
	d  = rec_wt_vkc1[j] - rec_wt_vkc0[j];
	ln = rec_wt_vkline[j];
	if (d > 0)
		ln = ln + floor((rec_wt_vkend[j] - ln) * min(t / d, 1));
	s = bufstr_get(rec_wt_view, ln);
	if (!Watch_IsSample(s))
		return FALSE;
	tokenize(s);
	wt_prp = stof(argv(WT_V_PITCH));
	wt_pry = stof(argv(WT_V_YAW));
	wt_prt = Watch_ViewTau(stof(argv(WT_V_CLTIME)), j);
	return (fabs(wt_prt) < 16777216 && fabs(wt_prp) < 16777216 && fabs(wt_pry) < 16777216);
};

/*
  A view placed by the tick stat leads the .rec by the runner's ping: that stat is as
  it ARRIVED, a round trip late, so the camera turns before the body does, from t = 0
  on.  Measured on the lobby's uploaded views: 0 ms on the LAN, 225-435 ms for remote
  players.  Found by matching the view's angles to the .rec's over -2 ticks ..
  WT_LAGMAX, then finer than a tick, and taken out of every knot.  Run on every view
  (P1751), as the Local tab's copies have it too.

  P1953: it also sets the last part of a tick where numbers chose the frames
  (Watch_ViewPlace).  The probes are spread over the view's TIME.  They were one a knot, and a knot is a second or more, so a run
  under about 17 s never had the 16 it needed and kept the whole ping (a 14.4 s bonus:
  13 probes, 23 degrees of error while turning).
*/
#define WT_LAGP    64           // probes
#define WT_LAGMIN  8            // fewer are not judged
#define WT_LAGN    192          // whole-tick shifts tried (a damaged header's tick is as small as it likes)
#define WT_LAGMAX  1.2          // s of lead searched, and at most 0.4 of the run
#define WT_LAGR    192          // .rec samples kept per probe (1.23 s at 100/s, with room)
#define WT_LAGGAIN 0.1          // degrees the best shift must beat no shift by
#define WT_LAGCAP  10           // degrees one probe can count
#define WT_LAGSNAP 20           // degrees between two samples: a teleport, not a flick's tick
float  wt_lagt[WT_LAGP], wt_lagp[WT_LAGP], wt_lagy[WT_LAGP];    // each probe: run time, angles
float  wt_lagn[WT_LAGP], wt_lagk[WT_LAGP];                      // its .rec samples, and a cursor
float  wt_lagc;                 // probes
float  rec_wt_vlag;             // s taken out of the knots (0: none)
float  rec_wt_vlagp;            // probes it was judged on

// Mean yaw + pitch (each probe at most WT_LAGCAP) from the .rec with the view moved sh later.
//
// The view turns up to a tick to either side of a teleport's tick, so beside one (a step
// of WT_LAGSNAP in the samples from one before to two after) the nearer end of those
// also counts.  Without that a few probes on teleports moved well placed frames: the cap
// alone left 5.6 ms with 8 of 64.
//
// P2753: a search is about 130 calls of 64 probes.  Interp_Arc is written out here, and the
// turn between two samples is taken once (Watch_LagFind); the numbers are the same.
float(float sh) Watch_LagErr =
{
	local float i, b, k, n, t, f, e, a, q, q0, q1, w;

	e = 0;
	for (i = 0; i < wt_lagc; i = i + 1)
	{
		t = wt_lagt[i] + sh;
		b = i * WT_LAGR * 4;
		n = wt_lagn[i];
		k = wt_lagk[i];
		while (k > 0)
		{
			if (wt_lags[b + k * 4] <= t)
				break;
			k = k - 1;
		}
		while (k + 2 < n)
		{
			if (wt_lags[b + (k + 1) * 4] > t)
				break;
			k = k + 1;
		}
		wt_lagk[i] = k;
		q0 = b + max(k - 1, 0) * 4;
		q1 = b + min(k + 2, n - 1) * 4;
		k = b + k * 4;
		f = 0;
		if (wt_lags[k + 4] > wt_lags[k])
			f = (t - wt_lags[k]) / (wt_lags[k + 4] - wt_lags[k]);
		a = wt_lagy[i] - (wt_lags[k + 2] + wt_lags[k + 3] * f);
		if (!(fabs(a) < 16777216))
			a = 0;
		else
			a = a - floor((a + 180) / 360) * 360;
		w = fabs(a) + fabs(wt_lags[k + 1] + (wt_lags[k + 5] - wt_lags[k + 1]) * f - wt_lagp[i]);
		for (q = q0; q < q1; q = q + 4)
			if (fabs(wt_lags[q + 3]) > WT_LAGSNAP)
			{
				w = min(w, fabs(Interp_Arc(wt_lags[q0 + 2], wt_lagy[i])) + fabs(wt_lags[q0 + 1] - wt_lagp[i]));
				w = min(w, fabs(Interp_Arc(wt_lags[q1 + 2], wt_lagy[i])) + fabs(wt_lags[q1 + 1] - wt_lagp[i]));
				break;
			}
		e = e + min(WT_LAGCAP, w);
	}
	return e / wt_lagc;
};

float  wt_lagzero;              // Watch_LagFind: the error with no shift, and with the one found
float  wt_lagbest;

void() Watch_LagFree =
{
	if (wt_lags)
		memfree(wt_lags);
	wt_lags = __NULL__;
	wl_step = 0;
};

// The shift that fits best, in wl_ret; 0 when nothing beats no shift by WT_LAGGAIN, or too few probes.
// P2753: a slice of `ms` (0: all of it); TRUE once it is found.
float(float ms) Watch_LagFind =
{
	local float i, j, n, c, t, lo, hi, win, d, h, h2, e, best, bs, zero, b, at;
	local string s;

	at = gettime(2);
	win = min(WT_LAGMAX, rec_wt_t1 * 0.4);
	if (!wl_step)
	{
		wl_ret = 0;
		rec_wt_vlagp = wt_lagc = 0;
		if (rec_wt_vkn < 1 || rec_wt_tickrate <= 0)
			return TRUE;
		if (!wt_lags)
			wt_lags = memalloc(sizeof(float) * WT_LAGP * WT_LAGR * 4);
		wl_step = 1;
		wl_j = 0;
	}
	for (j = wl_j; wl_step == 1 && j < WT_LAGP; j = j + 1)
	{
		if (ms)
		if (gettime(2) - at > ms * 0.001)
		{
			wl_j = j;
			return FALSE;
		}
		if (!Watch_ViewProbe(0, rec_wt_vkn, (j + 0.5) / WT_LAGP))
			continue;
		lo = wt_prt - 2 * rec_wt_tickrate;
		hi = wt_prt + win + 2 * rec_wt_tickrate;
		if (lo < 0 || hi > rec_wt_t1)
			continue;
		wt_lagt[wt_lagc] = wt_prt;
		wt_lagp[wt_lagc] = wt_prp;
		wt_lagy[wt_lagc] = wt_pry;
		b = wt_lagc * WT_LAGR * 4;
		n = 0;
		if (wt_walked > WT_WALKALL)
			break;
		i = Watch_RecLine(lo);
		d = i;
		for (h = i + wt_walk; i < rec_wt_recn && i < h; i = i + 1)
		{
			s = bufstr_get(rec_wt_rec, i);
			c = str2chr(s, 0);
			if (c != 45 && (c < 48 || c > 57))
				continue;
			t = stof(s);
			if (t < lo)
				continue;
			if (n >= WT_LAGR)
				break;
			tokenize(s);
			h2 = b + n * 4;
			wt_lags[h2]     = t;
			wt_lags[h2 + 1] = stof(argv(WT_C_PITCH));
			wt_lags[h2 + 2] = stof(argv(WT_C_YAW));
			if (n)
				wt_lags[h2 - 1] = Interp_Arc(wt_lags[h2 - 2], wt_lags[h2 + 2]);
			n = n + 1;
			if (t > hi)
				break;
		}
		wt_walked = wt_walked + i - d;
		if (n < 2)
			continue;
		wt_lagn[wt_lagc] = n;
		wt_lagk[wt_lagc] = 0;
		wt_lagc = wt_lagc + 1;
	}
	if (wl_step == 1)
	{
		if (wt_lagc < WT_LAGMIN)
		{
			Watch_LagFree();
			return TRUE;
		}
		wl_zero = wl_best = Watch_LagErr(0);
		wl_bs = 0;
		wl_j = -2;
		wl_step = 2;
	}

	zero = wl_zero;
	best = wl_best;
	bs = wl_bs;
	for (d = wl_j; d < WT_LAGN && d * rec_wt_tickrate <= win; d = d + 1)
	{
		if (ms)
		if (gettime(2) - at > ms * 0.001)
		{
			wl_j = d;
			wl_best = best;
			wl_bs = bs;
			return FALSE;
		}
		e = Watch_LagErr(d * rec_wt_tickrate);
		if (e < best)
		{
			best = e;
			bs = d * rec_wt_tickrate;
		}
	}
	for (h = rec_wt_tickrate * 0.5; h > rec_wt_tickrate / 16; h = h * 0.5)
	{
		d = bs;
		e = Watch_LagErr(d - h);
		if (e < best)
		{
			best = e;
			bs = d - h;
		}
		e = Watch_LagErr(d + h);
		if (e < best)
		{
			best = e;
			bs = d + h;
		}
	}
	Watch_LagFree();
	rec_wt_vlagp = wt_lagc;
	wt_lagzero = zero;
	wt_lagbest = best;
	if (zero - best >= WT_LAGGAIN)
		wl_ret = bs;
	return TRUE;
};

void(float sh) Watch_ViewShift;

// Watch_LagFind's answer for a view placed by the ticks.
void() Watch_ViewLag =
{
	rec_wt_vlag = wl_ret;
	if (!rec_wt_vlag)
		return;
	Watch_ViewShift(rec_wt_vlag);
	if (fabs(rec_wt_vlag) >= rec_wt_tickrate)
		print(sprintf("replay: the per-frame view was %.0f ms %s the recording (the runner's ping); "
		              "aligned (%.1f to %.1f degrees over %g probes)\n",
		              fabs(rec_wt_vlag) * 1000, (rec_wt_vlag < 0) ? "behind" : "ahead of",
		              wt_lagzero, wt_lagbest, rec_wt_vlagp));
};

void(float a, float b) Watch_VKnotCopy =
{
	rec_wt_vkline[b] = rec_wt_vkline[a];
	rec_wt_vkend[b]  = rec_wt_vkend[a];
	rec_wt_vkc0[b]   = rec_wt_vkc0[a];
	rec_wt_vkc1[b]   = rec_wt_vkc1[a];
	rec_wt_vkoff[b]  = rec_wt_vkoff[a];
	rec_wt_vkbrk[b]  = rec_wt_vkbrk[a];
	rec_wt_vkshort[b] = rec_wt_vkshort[a];
	rec_wt_vksl[b]   = rec_wt_vksl[a];
};

/*
  P1953: a later span replaces what an earlier one says from its own first tick on.
  A restart or a load leaves the replaced attempt's frames in the file, and the
  lookup takes the first knot that fits (one recording: its first 19 s from the
  attempt before it, 48 degrees out).  Before the lag, and again after it: the stat
  is a ping behind, so the last ping of frames before a load was played after the
  save it went back to.  Then only where the run's clock stopped or went back (the
  offset grew), or cltime went back (a save from an earlier map session); before a
  plain gap they are the run's.
*/
void() Watch_ViewClip =
{
	local float a, b, j, n, i, cut, lost;
	local string s;

	for (b = 1; b < rec_wt_vkn; b = b + 1)
	{
		if (!rec_wt_vkbrk[b])
			continue;
		if (rec_wt_vlag)
		if (rec_wt_vkoff[b] - rec_wt_vkoff[b - 1] <= WT_VGAP)
		if (rec_wt_vkc0[b] >= rec_wt_vkc1[b - 1])
			continue;
		cut = rec_wt_vkc0[b] - rec_wt_vkoff[b] - rec_wt_vlag;
		n = 0;
		lost = FALSE;
		for (j = 0; j < b; j = j + 1)
		{
			if (rec_wt_vkc0[j] - rec_wt_vkoff[j] >= cut)
			{
				lost = TRUE;
				continue;
			}
			if (Watch_ViewTau(rec_wt_vkc1[j], j) > cut)
			{
				for (i = rec_wt_vkend[j]; i > rec_wt_vkline[j]; i = i - 1)
				{
					s = bufstr_get(rec_wt_view, i);
					if (Watch_IsSample(s))
					if (Watch_ViewTau(stof(s), j) <= cut)
						break;
				}
				rec_wt_vkend[j] = i;
				rec_wt_vkc1[j]  = stof(bufstr_get(rec_wt_view, i));
			}
			if (n != j)
				Watch_VKnotCopy(j, n);
			if (lost)
				rec_wt_vkbrk[n] = 1;        // not the span before it
			lost = FALSE;
			n = n + 1;
		}
		if (n == b)
			continue;
		for (a = b; a < rec_wt_vkn; a = a + 1)
			Watch_VKnotCopy(a, n + a - b);
		rec_wt_vkn = rec_wt_vkn - (b - n);
		b = n;
	}
};

// P1953: the .rec's angles at time t, in wt_prp and wt_pry.
float(float t) Watch_RecAng =
{
	local float i, a, u, at, f, c;
	local string s;

	a = -1;
	u = at = 0;
	if (wt_walked > WT_WALKALL)
		return FALSE;
	i = Watch_RecLine(t);
	wt_walked = wt_walked - i;
	for (f = i + wt_walk; i < rec_wt_recn && i < f; i = i + 1)
	{
		s = bufstr_get(rec_wt_rec, i);
		c = str2chr(s, 0);
		if (c != 45 && (c < 48 || c > 57))
			continue;
		u = stof(s);
		if (u > t)
			break;
		a  = i;
		at = u;
	}
	wt_walked = wt_walked + i;
	if (a < 0 || !(u > t) || i >= rec_wt_recn)
		return FALSE;
	f = (t - at) / (u - at);
	tokenize(bufstr_get(rec_wt_rec, a));
	wt_prp = stof(argv(WT_C_PITCH));
	wt_pry = stof(argv(WT_C_YAW));
	tokenize(bufstr_get(rec_wt_rec, i));
	wt_prp = wt_prp + (stof(argv(WT_C_PITCH)) - wt_prp) * f;
	wt_pry = wt_pry + Interp_Arc(wt_pry, stof(argv(WT_C_YAW))) * f;
	return TRUE;
};

// The shift the angles ask for, taken out of every knot.
void(float sh) Watch_ViewShift =
{
	local float j;

	rec_wt_vlag = sh;
	for (j = 0; j < rec_wt_vkn; j = j + 1)
		rec_wt_vkoff[j] = rec_wt_vkoff[j] - sh;
};

/*
  P1953: every span is held against the .rec's angles and one that does not match is
  left out, so its time shows the .rec's own.  A load can leave an attempt the run
  did not keep, and no shift makes those frames right.
*/
#define WT_VCHK    24           // probes a span, fewer when there are many spans: each one walks
#define WT_VCHKALL 1536         // up to 1/512 of the .rec
#define WT_VCHKMIN 4            // fewer are not judged
#define WT_VCHKBAD 3            // degrees (yaw + pitch, the median)
float  rec_wt_vdrop;            // spans left out
float  wt_vchk[WT_VCHK];

// P2753: a slice of `ms` (0: all of it); TRUE once every span is judged.
float(float ms) Watch_ViewCheck =
{
	local float a, b, j, n, k, e, out, p, y, want, at;

	at = gettime(2);
	if (wk_a < 0)
	{
		rec_wt_vdrop = 0;
		n = 0;
		if (rec_wt_vkn > 0)
			rec_wt_vkbrk[0] = 1;
		for (a = 0; a < rec_wt_vkn; a = a + 1)
			if (rec_wt_vkbrk[a])
				n = n + 1;
		wk_want = bound(WT_VCHKMIN, floor(WT_VCHKALL / max(n, 1)), WT_VCHK);
		wk_a = wk_out = 0;
	}
	want = wk_want;
	out = wk_out;
	for (a = wk_a; a < rec_wt_vkn; a = b)
	{
		if (ms)
		if (gettime(2) - at > ms * 0.001)
		{
			wk_a = a;
			wk_out = out;
			return FALSE;
		}
		for (b = a + 1; b < rec_wt_vkn; b = b + 1)
			if (rec_wt_vkbrk[b])
				break;
		n = 0;
		for (j = 0; j < want; j = j + 1)
		{
			if (!Watch_ViewProbe(a, b, (j + 0.5) / want))
				continue;
			p = wt_prp;
			y = wt_pry;
			if (wt_prt < 0)
				continue;
			if (!Watch_RecAng(wt_prt))
				continue;
			e = fabs(Interp_Arc(wt_pry, y)) + fabs(wt_prp - p);
			if (!(e < 360))         // a damaged .rec angle matches nothing
				e = 360;
			for (k = n; k > 0; k = k - 1)
			{
				if (wt_vchk[k - 1] <= e)
					break;
				wt_vchk[k] = wt_vchk[k - 1];
			}
			wt_vchk[k] = e;
			n = n + 1;
		}
		if (n >= WT_VCHKMIN)
		if (wt_vchk[floor(n / 2)] > WT_VCHKBAD)
		{
			rec_wt_vdrop = rec_wt_vdrop + 1;
			continue;
		}
		for (j = a; j < b; j = j + 1)
		{
			if (out != j)
				Watch_VKnotCopy(j, out);
			out = out + 1;
		}
	}
	rec_wt_vkn = out;
	wk_a = -1;
	return TRUE;
};

// Mean yaw + pitch (each probe at most WT_LAGCAP) from the .rec over knots j-1 and j.
float(float j) Watch_PairErr =
{
	local float i, n, e, p, y;

	n = e = 0;
	for (i = 0; i < 12; i = i + 1)
	{
		if (!Watch_ViewProbe(j - 1, j + 1, (i + 0.5) / 12))
			continue;
		p = wt_prp;
		y = wt_pry;
		if (wt_prt < 0)
			continue;
		if (!Watch_RecAng(wt_prt))
			continue;
		e = e + min(WT_LAGCAP, fabs(Interp_Arc(wt_pry, y)) + fabs(wt_prp - p));
		n = n + 1;
	}
	if (n < 1)
		return -1;              // nothing to judge by
	return e / n;
};

/*
  A short knot takes the offset before it only where the angles fit that better (a 0.05 s
  one read 52 ms late: the stat only lags).  After the dips, or it copies one, and
  before the second clip: lowered, it can start after the next span does, and a clip
  that took it away first hid a dip and left a second 8 degrees out.
*/
void() Watch_ViewShort =
{
	local float j, e0, e1, o, sl;

	for (j = 1; j < rec_wt_vkn; j = j + 1)
	{
		if (rec_wt_vkbrk[j] || !rec_wt_vkshort[j] || rec_wt_vkoff[j] <= rec_wt_vkoff[max(j - 1, 0)] + 0.002)
			continue;
		e0 = Watch_PairErr(j);
		o  = rec_wt_vkoff[j];
		sl = rec_wt_vksl[j - 1];
		rec_wt_vkoff[j]    = rec_wt_vkoff[j - 1];
		rec_wt_vksl[j - 1] = 0;
		e1 = Watch_PairErr(j);
		if (e0 < 0 || e1 < 0 || !(e1 < e0 - 0.05))
		{
			rec_wt_vkoff[j]    = o;
			rec_wt_vksl[j - 1] = sl;
		}
	}
};

/*
  P1953: the view's knots, placed, cleaned and checked.

  The numbers say which frames are the run's and which command each was.  Where in
  its tick a command's angle was taken depends on the frame rate (the half tick is
  right only well above the tick rate) and the mover's carry, so the angles set the
  last part.  Further out than WT_CNOUT ticks, the numbers are wrong.
*/
#define WT_CNOUT 2.5
// P2753: a slice of `ms` (0: all of it); TRUE once the view stands.
float(float ms) Watch_ViewPlace =
{
	local float j, t, at, left;

	at = gettime(2);
	left = ms;
	if (!wv_step)
	{
		rec_wt_vlag = rec_wt_vlagp = rec_wt_vdrop = rec_wt_vguard = 0;
		wt_walked = 0;
		wt_walk = 1024 + 4 * ceil((rec_wt_recn - rec_wt_rec0) / WT_IDX);
		wl_step = 0;
		wk_a = -1;
		Watch_CmdBegin();
		wv_step = 1;
	}
	while (1)
	{
		if (ms)
		{
			left = ms - (gettime(2) - at) * 1000;
			if (left <= 0)
				return FALSE;
		}
		if (wv_step == 1)
		{
			if (!Watch_CmdScan(left))
				return FALSE;
			wv_step = rec_wt_cnn ? 2 : 5;
			Watch_MapBegin();
		}
		else if (wv_step == 2)
		{
			if (!Watch_ViewMap(left))
				return FALSE;
			wv_step = 3;
		}
		else if (wv_step == 3)
		{
			if (!Watch_LagFind(left))
				return FALSE;
			t = 0;
			for (j = 0; j < rec_wt_vkn; j = j + 1)
				t = t + rec_wt_vkc1[j] - rec_wt_vkc0[j];
			wv_step = 0;
			// Where the angles could judge, they do, however few frames match (another finish of
			// the run shares only its start).  Elsewhere a fifth of the frames, or half the run.
			if (rec_wt_vkn > 0)
			if (fabs(wl_ret) < rec_wt_tickrate * WT_CNOUT)
			if (rec_wt_vlagp > 0 || rec_wt_vcin * 4 >= rec_wt_vcout || t >= rec_wt_t1 * 0.5)
			{
				Watch_ViewShift(wl_ret);
				wv_step = 4;
			}
		}
		else if (wv_step == 4)
		{
			if (!Watch_ViewCheck(left))
				return FALSE;
			if (rec_wt_vkn > 0)
				break;
			wv_step = 0;
		}
		else if (wv_step == 5)
		{
			if (!Watch_ViewMap(left))
				return FALSE;
			Watch_ViewClip();
			wv_step = 6;
		}
		else if (wv_step == 6)
		{
			if (!Watch_LagFind(left))
				return FALSE;
			Watch_ViewLag();
			Watch_ViewShort();
			Watch_ViewClip();
			wv_step = 7;
		}
		else
		{
			if (!Watch_ViewCheck(left))
				return FALSE;
			break;
		}
		if (!wv_step)
		{
			rec_wt_cnn  = 0;        // not numbers this .rec can place them by
			rec_wt_vlag = 0;
			wv_step = 5;
			Watch_MapBegin();
		}
	}
	wv_step = 0;
	rec_wt_vkc = 0;
	rec_wt_vj  = -1;
	return TRUE;
};

/*
  The open's view is placed here, in a call of its own (the first frame, or the
  first command): a long file's open is already near QC's 100 M step limit (P1727)
  and this walks the .rec once more and the view up to twice.  The time it takes is
  not played.  P2753: an open's slices place it (Watch_MakeStep), 0.06 to 0.3 s for own
  runs; this is for an open that built nothing (Paint).
*/
void() Watch_ViewLate =
{
	if (!rec_wt_vlate)
		return;
	rec_wt_vlate  = FALSE;
	rec_wt_vhitch = 2;
	rec_wt_vmapms = gettime(1);
	Watch_ViewPlace(0);
	rec_wt_vmapms = (gettime(1) - rec_wt_vmapms) * 1000;
};

/*
  Pass one counts the samples and collects the records; a second walk builds the
  seek index (every ixstep-th sample, one stof each) and reads t0, t1 and the
  sample width.  Patch 431: the per-sample tables moved to Watch_ScanRange, which
  a stage opened from the board runs over its window only.
*/
/*
  The open replay's ramp contact when its file has none (cl_infer.qc): one bit a
  buffer line, read through Watch_Flags by every pass that reads the flags
  column, so the line, the segment column and the playhead cannot disagree.
*/
void() Watch_InferBegin =
{
	local float why;

	wn_i = -1;
	why = INF_MEASURED;
	if (rec_wt_foreign)
		why = (rec_wt_momdemo || rec_wt_gndi) ? INF_INFERRED : INF_NOVEL;
	else if (!rec_wt_v4)
		why = INF_NOBIT;
	if (why == INF_INFERRED && rec_wt_nsamp > INF_SCANMAX)
		why = INF_LONG;                 // before the walk: its cost is the reason
	Infer_Open(0, why);
	if (rec_wt_inf)
		memfree(rec_wt_inf);
	rec_wt_inf = __NULL__;
	if (why == INF_INFERRED)
		wn_i = 0;
};

// P2753: a slice of `ms` (0: all of it); TRUE once every sample has its bit.  0.09 s for a 3-minute import.
float(float ms) Watch_InferLines =
{
	local float i, c, at;
	local string s;

	if (wn_i < 0)
		return TRUE;

	// One walk for the falls, keeping each judgeable pair's two numbers; then,
	// with the step known, the bits from those.  Tokenizing every line twice
	// was 82 of the open's 397 budget events a sample; this is 48.
	if (!wn_i)
	{
		if (wn_side)
			memfree(wn_side);
		rec_wt_inf = memalloc(sizeof(float) * rec_wt_recn);
		wn_side = memalloc(sizeof(float) * rec_wt_recn);
	}
	at = gettime(2);
	for (i = wn_i; i < rec_wt_recn; i = i + 1)
	{
		if (ms)
		if (!(i & (WM_CHECK - 1)))
		if (i)
		if (gettime(2) - at > ms * 0.001)
		{
			wn_i = i;
			return FALSE;
		}
		rec_wt_inf[i] = FALSE;
		wn_side[i] = -1;                   // no pair ends here: a length is never negative
		if (i < rec_wt_rec0)
			continue;
		s = bufstr_get(rec_wt_rec, i);
		c = str2chr(s, 0);
		if (c != 45 && (c < 48 || c > 57))
			continue;
		tokenize(s);
		if (!Infer_Step(0, [stof(argv(WT_C_ORG)), stof(argv(WT_C_ORG + 1)),
		                    stof(argv(WT_C_ORG + 2))],
		                [stof(argv(WT_C_VEL)), stof(argv(WT_C_VEL + 1)),
		                 stof(argv(WT_C_VEL + 2))],
		                Infer_Ground(stof(argv(WT_C_FLAGS)), stof(argv(WT_C_VEL + 2)), rec_wt_gndi),
		                stof(argv(WT_C_T)), rec_wt_tickrate))
			continue;
		Infer_Count(0);
		rec_wt_inf[i] = inf_dvz;
		wn_side[i] = inf_dvh;
	}
	Infer_Close(0);
	for (i = 0; i < rec_wt_recn; i = i + 1)
	{
		if (wn_side[i] < 0)
			continue;
		inf_dvz = rec_wt_inf[i];
		inf_dvh = wn_side[i];
		rec_wt_inf[i] = Infer_Bit(0);
	}
	memfree(wn_side);
	wn_side = __NULL__;
	wn_i = -1;
	return TRUE;
};

// The flags column of buffer line i, already tokenized, with the inferred bit.
// Bit 32 is a reader's own: a file that carries it does not get to set it.
float(float i) Watch_Flags =
{
	local float fl;

	fl = stof(argv(WT_C_FLAGS));
	fl = fl - (fl & WT_F_RAMPI);
	fl = Infer_Ground(fl, stof(argv(WT_C_VEL + 2)), rec_wt_gndi);
	if (rec_wt_inf)
	if (rec_wt_inf[i])
		fl = fl | WT_F_RAMPI;
	return fl;
};

// Patch 778: pass one's segment as a failed span, if it restarted (or the run was
// abandoned in it); endb is the trailer's tick for that last case.
void(float endb, float aband) Watch_FailClose =
{
	local float a, b;

	a = b = -1;
	if (aband && wt_fent >= 0)
	{
		a = wt_fent;
		b = endb;
	}
	else if (wt_frest >= 0)
	{
		a = max(wt_fent, 0);
		b = (wt_fss >= 0) ? wt_fss : wt_frest;     // no `stagestart` at run_stagearm 0
	}
	if (b > a)
	{
		if (rec_wt_ftn < WT_FAILMAX)
		{
			rec_wt_ft0[rec_wt_ftn]   = a * rec_wt_tickrate;
			rec_wt_ft1[rec_wt_ftn]   = b * rec_wt_tickrate;
			rec_wt_ftseg[rec_wt_ftn] = wt_fseg;
			rec_wt_ftn = rec_wt_ftn + 1;
		}
		else
			rec_wt_ftover = rec_wt_ftover + 1;
	}
	wt_frest = wt_fss = -1;
};

#define WT_TA_TOL 0.05          // P2476: of a tick; t is written %.4f, 0.0067 of a 15 ms tick

// P2476: the carry the next `in` row starts with, i.e. the command time the moves before sample line i left
// unsimulated; -1 when another sample or a record that restores the mover (a load, a restart, the end) comes first.
float(float i) Watch_TickCarry =
{
	local float j, c;
	local string s, k;
	for (j = i + 1; j < rec_wt_recn; j = j + 1)
	{
		s = bufstr_get(rec_wt_rec, j);
		c = str2chr(s, 0);
		if (c == 45 || (c >= 48 && c <= 57))
			return -1;
		tokenize(s);
		k = argv(0);
		if (!strcmp(k, "in") || !strcmp(k, "fzin"))
			return stof(argv(3));
		if (!strcmp(k, "seed") || !strcmp(k, "session") || !strcmp(k, "savejoin") || !strcmp(k, "pause")
		    || !strcmp(k, "resume") || !strcmp(k, "restart") || !strcmp(k, "retry") || !strcmp(k, "end"))
			return -1;
	}
	return -1;
};

/*
  P2476: put each sample at its pose. t counts the command time the mover consumed (the grammar over SV_RecOpen,
  v5), so it includes the carry no tick has simulated yet. Slow practice runs several commands a tick and the carry
  a packet leaves alternates: a tick's pose sat 1.47 or 1.53 ticks after the last and the replay ran 0.68x and
  1.31x in turn. The pose is at t - carry; measured from a stretch's commonest carry, so a steady run keeps its
  times. A stretch ends where that step is not whole ticks. Run once, on the freshly loaded buffer.
  Only TAS-class files (every slowed run is one; their camera is the .rec's, P1559): an ordinary run's carry moves
  only at a hitch, where re-timing would shift the rest of the run by a few ms against its .view and smooth nothing.
*/
#define WT_TA_NV 8
float wt_ta_cv[WT_TA_NV], wt_ta_cn[WT_TA_NV];
float wt_ta_nv;

// a stretch's carries: count c (-1 none); WT_TA_NV distinct values are plenty, a slowed run has two or three
void(float c) Watch_TickCount =
{
	local float i;
	if (c < 0)
		return;
	for (i = 0; i < wt_ta_nv; i = i + 1)
		if (fabs(c - wt_ta_cv[i]) < 0.000001)
		{
			wt_ta_cn[i] = wt_ta_cn[i] + 1;
			return;
		}
	if (wt_ta_nv >= WT_TA_NV)
		return;
	wt_ta_cv[wt_ta_nv] = c;
	wt_ta_cn[wt_ta_nv] = 1;
	wt_ta_nv = wt_ta_nv + 1;
};

// the next sample's t as written, or a large number at the end
float(float i) Watch_TickNext =
{
	local float j, c;
	local string s;
	for (j = i + 1; j < rec_wt_recn; j = j + 1)
	{
		s = bufstr_get(rec_wt_rec, j);
		c = str2chr(s, 0);
		if (c == 45 || (c >= 48 && c <= 57))
			return stof(s);
	}
	return 1000000000;
};

// the stretch from line seg as "<line> <commonest carry>"; -1 when it had none
void(float sb, float seg) Watch_TickClose =
{
	local float i, best, ref;
	ref = -1;
	if (wt_ta_nv > 0)
	{
		best = 0;           // not `best < 0 || cn[best]`: no short circuit, and cn[-1] fails the bound check
		for (i = 1; i < wt_ta_nv; i = i + 1)
			if (wt_ta_cn[i] > wt_ta_cn[best])
				best = i;
		ref = wt_ta_cv[best];
	}
	bufstr_add(sb, sprintf("%d %.9g", seg, ref), TRUE);
	wt_ta_nv = 0;
};

void() Watch_TickAlign =
{
	local float i, j, c, t, pt, pc, k, need, sb, mix, seg, n, ref, e, nt, last, b;
	local string s, ts, bl;

	rec_wt_retimed = 0;
	if (rec_wt_recflags < 0)
		return;
	if (!(rec_wt_recflags & TF_TAS))
		return;
	need = FALSE;
	pt = -1;
	for (i = rec_wt_rec0; i < rec_wt_recn; i = i + 1)
	{
		s = bufstr_get(rec_wt_rec, i);
		c = str2chr(s, 0);
		if (c != 45 && (c < 48 || c > 57))
			continue;
		t = stof(s);
		if (t < 0)
		{
			pt = -1;
			continue;
		}
		if (pt >= 0)
		{
			k = (t - pt) / rec_wt_tickrate;
			if (k > 0 && k < 16)
			if (fabs(k - rint(k)) > WT_TA_TOL)
			{
				need = TRUE;
				break;
			}
		}
		pt = t;
	}
	if (!need)
		return;

	// Pass 1: the stretches and their commonest carry.
	sb = buf_create_ex("string", 0);
	if (sb < 1)
		return;
	seg = pt = pc = -1;
	wt_ta_nv = 0;
	mix = FALSE;
	for (i = rec_wt_rec0; i < rec_wt_recn; i = i + 1)
	{
		s = bufstr_get(rec_wt_rec, i);
		c = str2chr(s, 0);
		if (c != 45 && (c < 48 || c > 57))
			continue;
		t = stof(s);
		if (t < 0)
		{
			pt = pc = -1;
			continue;
		}
		c = Watch_TickCarry(i);
		k = -1;
		if (c >= 0 && pc >= 0)
			k = ((t - c) - (pt - pc)) / rec_wt_tickrate;
		if (k < 1 - WT_TA_TOL || fabs(k - rint(k)) > WT_TA_TOL)
		{
			if (seg >= 0)
				Watch_TickClose(sb, seg);
			seg = i;
		}
		else if (fabs(c - pc) >= 0.000001)
			mix = TRUE;
		Watch_TickCount(c);
		pt = t;
		pc = c;
	}
	if (seg >= 0)
		Watch_TickClose(sb, seg);

	// Pass 2: move each sample whose carry is not its stretch's, with the `board` its packet wrote just before it
	// at the same t (SV_TimerRecFrame); only to between the sample before (as moved) and the one after (as
	// written), so the order holds, and never from the run below 0.
	n = mix ? buf_getsize(sb) : 0;
	j = 0;
	seg = ref = -1;
	last = -1;
	if (n > 0)
		seg = stof(bufstr_get(sb, 0));
	for (i = rec_wt_rec0; i < rec_wt_recn && n > 0; i = i + 1)
	{
		s = bufstr_get(rec_wt_rec, i);
		c = str2chr(s, 0);
		if (c != 45 && (c < 48 || c > 57))
			continue;
		while (seg >= 0 && i >= seg)
		{
			tokenize(bufstr_get(sb, j));
			ref = stof(argv(1));
			j = j + 1;
			seg = -1;
			if (j < n)
				seg = stof(bufstr_get(sb, j));
		}
		t = stof(s);
		if (t < 0)
			continue;
		nt = t;
		c = Watch_TickCarry(i);
		e = c - ref;
		if (c >= 0 && ref >= 0)
		if (fabs(e) >= 0.00005)
		{
			e = stof(sprintf("%.4f", t - e));       // compared as it will be written
			if ((e > last) && (e >= 0) && (e < Watch_TickNext(i)))
				nt = e;
		}
		if (nt != t)
		{
			ts = substring(s, 0, strstrofs(s, " "));
			bufstr_set(rec_wt_rec, i, strcat(sprintf("%.4f", nt), substring(s, strstrofs(s, " "), -1)));
			rec_wt_retimed = rec_wt_retimed + 1;
			for (b = i - 1; b >= rec_wt_rec0; b = b - 1)
			{
				bl = bufstr_get(rec_wt_rec, b);
				c = str2chr(bl, 0);
				if (c == 45 || (c >= 48 && c <= 57))
					break;
				if (!strcmp(substring(bl, 0, 6), "board "))
				{
					tokenize(bl);
					if (!strcmp(argv(1), ts))
						bufstr_set(rec_wt_rec, b, strcat("board ", sprintf("%.4f", nt),
						                                 substring(bl, argv_end_index(1), -1)));
					break;
				}
			}
		}
		last = nt;
	}
	buf_del(sb);
	if (rec_wt_retimed)
		print(sprintf("replay: %g samples re-timed to their ticks (slow practice)\n", rec_wt_retimed));
};

void() Watch_Scan =
{
	local float i, n, c, ver;
	local float *at;
	local string s;
	local float vp, vq;
	local float wpseg, wpdur, wpend;
	local float mrate, k;

	rec_wt_rec0     = 0;
	rec_wt_nsamp    = 0;
	rec_wt_evn      = 0;
	rec_wt_endticks = 0;
	rec_wt_recflags = -1;
	rec_wt_tickrate = 0;
	rec_wt_cmdseq   = 0;
	if (!wt_trn) wt_trn = memalloc(sizeof(wt_trn_t));
	wt_trn_moves = wt_trn_aa = wt_trn_speed = wt_trn_cap = 0;
	rec_wt_physmode = -1;
	rec_wt_srcver = 0;
	rec_wt_movekeys = FALSE;
	mrate           = 0;
	ver            = 0;
	rec_wt_track    = 0;
	rec_wt_startseg = 0;
	rec_wt_leg      = -1;           // build 57: -1 = no `leg` key seen yet
	rec_wt_owner    = "";
	rec_wt_graphgravity = 0;
	rec_wt_map      = "";
	rec_wt_runid    = "";
	rec_wt_foreign  = FALSE;
	rec_wt_source   = "";
	rec_wt_ksfstyle = "?";
	rec_wt_ksfver   = 0;
	rec_wt_momdemo  = FALSE;
	rec_wt_gndi     = FALSE;
	rec_wt_momq     = 0;
	rec_wt_momceil  = 0;
	rec_wt_pad      = 0;
	rec_wt_vhsrc    = 0;

	// ---- the header, up to and including `begin` -------------------------
	for (i = 0; i < rec_wt_recn; i = i + 1)
	{
		s = bufstr_get(rec_wt_rec, i);
		n = tokenize(s);
		if (n < 1)
			continue;

		if (argv(0) == "begin")
		{
			rec_wt_rec0 = i + 1;
			break;
		}
		if (n < 2)
			continue;

		// Unknown keys are SKIPPED, never rejected -- the rule the .rec header
		// has followed since v2 and the whole reason v3 could add four columns.
		if (argv(0) == "FTESURF-REC") ver            = stof(argv(1));
		if (argv(0) == "map")         rec_wt_map      = argv(1);
		if (argv(0) == "track")       rec_wt_track    = stof(argv(1));
		if (argv(0) == "startseg")    rec_wt_startseg = stof(argv(1));
		if (argv(0) == "leg")         rec_wt_leg      = stof(argv(1));
		if (argv(0) == "tickrate")    rec_wt_tickrate = stof(argv(1));
		if (argv(0) == "cmdseq")      rec_wt_cmdseq   = stof(argv(1));    // P1953
		if (argv(0) == "movetickrate") mrate           = stof(argv(1));
		if (argv(0) == "owner")       rec_wt_owner    = UI_OwnerLine(s);
		if (argv(0) == "flags")       rec_wt_recflags = stof(argv(1));
		if (argv(0) == "runid")       rec_wt_runid    = argv(1);
		if (argv(0) == "foreign")
		{
			rec_wt_foreign = TRUE;
			rec_wt_source = argv(1);
		}
		if (argv(0) == "moves")
		{
			wt_trn_moves = (argv(1) == "wishvel" || argv(1) == "keys" || argv(1) == "recorded" || argv(1) == "buttons");
			rec_wt_movekeys = ((argv(1) == "keys") || (argv(1) == "buttons"));
		}
		if (argv(0) == "momdemo")     rec_wt_momdemo  = TRUE;
		if (argv(0) == "demodata")    rec_wt_momdemo  = stof(argv(1)) > 0;
		if (argv(0) == "ksfground")   rec_wt_gndi     = (stof(argv(1)) == 0);
		if (argv(0) == "ksfdemo" && n >= 5)
		{
			rec_wt_ksfver = stof(argv(1));
			rec_wt_ksfstyle = argv(4);
		}
		if (argv(0) == "momquality" && n >= 3)
		{
			rec_wt_momq    = stof(argv(1));
			rec_wt_momceil = stof(argv(2));
		}
		if (argv(0) == "pmpin")
		{
			rec_wt_graphgravity = Line_HeaderGravity(s);
			vp = strstrofs(s, " airaccelerate=");
			if (vp >= 0) wt_trn_aa = stof(substring(s, vp + 15, 24));
			vp = strstrofs(s, " maxspeed=");
			if (vp >= 0) wt_trn_speed = stof(substring(s, vp + 10, 24));
			vp = strstrofs(s, " maxairspeed=");
			if (vp >= 0) wt_trn_cap = stof(substring(s, vp + 13, 24));
			vp = strstrofs(s, " physmode=");
			if (vp >= 0) rec_wt_physmode = stof(substring(s, vp + 10, 8));
			vp = strstrofs(s, " pmsrcver=");
			if (vp >= 0) rec_wt_srcver = stof(substring(s, vp + 10, 8));
			// The file's own eye heights (sv_user.c:111 pins both by name).
			vp = strstrofs(s, " viewheight=");
			vq = strstrofs(s, " duckviewheight=");
			if (vp >= 0)
			if (vq >= 0)
			{
				rec_wt_vh    = stof(substring(s, vp + 12, 16));
				rec_wt_dvh   = stof(substring(s, vq + 16, 16));
				rec_wt_vhsrc = 2;
			}
		}
	}

	if (!rec_wt_foreign)
		wt_trn_moves = (ver >= 3);

	/*
	  `movetickrate` WINS, by the grammar block over SV_RecOpen: "A reader that
	  turns ticks into seconds must prefer this one when it is present", 0 meaning
	  the engine stated no value.  cl_online.qc's header scan already did and this
	  one did not, so the replay and the board line could read a file's clock at a
	  different rate from the row beside it.  Every file in data/ writes the two
	  equal (measured over 6056: 5569 equal, 487 with no movetickrate, 0 differ),
	  so this is the rule being kept rather than a visible defect being fixed.
	*/
	if (mrate > 0)
		rec_wt_tickrate = mrate;

	if (!(rec_wt_tickrate > 0))         // P1953: or a nan, which hung the first seek
		rec_wt_tickrate = PM_TICK;
	Watch_TickAlign();                  // P2476: before anything reads a sample's t

	if (!rec_wt_vhsrc)
	{
		rec_wt_vh  = serverkeyfloat("pm_viewheight");
		rec_wt_dvh = serverkeyfloat("pm_duckviewheight");
		rec_wt_vhsrc = 1;
		if (rec_wt_vh <= 0 || rec_wt_dvh <= 0)
		{
			rec_wt_vh    = 64;
			rec_wt_dvh   = 47;          // the engine's and default.cfg:346's, not 46
			rec_wt_vhsrc = 0;
		}
	}

	/*
	  BUILD 57: A FILE WITH NO `leg` KEY IS OLDER THAN STAGE 1 BEING A LEG, and it
	  says exactly one thing: every stage run before build 57 began past segment 0
	  and every run that began AT segment 0 was the full track.  So its leg is
	  derived from the segment by the same helper the writer uses, with stagerun
	  standing in as `startseg > 0` -- which is not a guess about those files but
	  the only thing they could have meant.  After the loop, not inside it, because
	  the header's own rule is that its keys are order-free.
	*/
	if (rec_wt_leg < 0)
		rec_wt_leg = FS_LegOf(rec_wt_startseg, rec_wt_startseg > 0);

	// ---- pass one: count samples, collect records ------------------------
	for (i = 0; i < WT_STGMAX; i = i + 1)
	{
		rec_wt_pw0[i] = -1;
		rec_wt_pw1[i] = -1;
		rec_wt_la[i]  = -1;
	}
	rec_wt_abandon = FALSE;
	rec_wt_ftn = rec_wt_ftover = 0;
	for (i = 0; i < rec_wt_hon; i = i + 1)
		strunzone(rec_wt_honame[i]);
	rec_wt_hon = 0;
	wt_fseg = wt_fent = wt_frest = wt_fss = -1;
	wpseg = -1;
	wpdur = 0;
	rec_wt_bdn_n  = 0;
	rec_wt_bdover = 0;
	at = memalloc(sizeof(float) * max(1, rec_wt_recn));     // P2753: each sample's line, for the index below
	for (i = rec_wt_rec0; i < rec_wt_recn; i = i + 1)
	{
		s = bufstr_get(rec_wt_rec, i);
		c = str2chr(s, 0);
		if (c == 45 || (c >= 48 && c <= 57))        // FS_IsSample, inline
		{
			at[rec_wt_nsamp] = i;
			rec_wt_nsamp = rec_wt_nsamp + 1;
			continue;
		}
		// Patch 431: `in`, `inend` and `mc` are two thirds of a v9 file; nothing
		// here reads them.
		if (c == 105 || c == 109)
			continue;

		n = tokenize(s);
		if (n < 2)
			continue;

		/*
		  The boards share this walk but not WT_EVMAX: they are bounded only by
		  the map's ramps, and a shared cap would let a board-heavy run push the
		  stages out of the split list.  Overflow is reported (Watch_BuildSeq).
		*/
		if (argv(0) == "board")
		{
			if (n < 9)
				continue;
			if (rec_wt_bdn_n >= WT_BDMAX)
			{
				rec_wt_bdover = rec_wt_bdover + 1;
				continue;
			}
			rec_wt_bdt[rec_wt_bdn_n] = stof(argv(1));
			rec_wt_bdc[rec_wt_bdn_n] = stof(argv(2));
			rec_wt_bdn[rec_wt_bdn_n] = [stof(argv(3)), stof(argv(4)), stof(argv(5))];
			rec_wt_bdv[rec_wt_bdn_n] = [stof(argv(6)), stof(argv(7)), stof(argv(8))];
			rec_wt_bdn_n = rec_wt_bdn_n + 1;
			continue;
		}

		/*
		  Patch 395: `stagepost <seg> <dur>` is written just before the `stage`
		  (or `end`) that closes seg, so its window is [T - dur, T] at that tick
		  -- the stage's own start, past any `!r` restarts inside it.
		*/
		if (argv(0) == "stagepost")
		{
			wpseg = -1;
			if (n >= 3)
			{
				wpseg = stof(argv(1));
				wpdur = stof(argv(2));
			}
			continue;
		}
		if (argv(0) == "abandon")
		{
			rec_wt_abandon = TRUE;
			continue;
		}
		if (argv(0) == "takeover")
		{
			if (n >= 3 && rec_wt_hon < WT_HOMAX)
			{
				rec_wt_hot[rec_wt_hon] = stof(argv(1)) * rec_wt_tickrate;
				rec_wt_honame[rec_wt_hon] = strzone(substring(s, argv_start_index(2), -1));
				rec_wt_hon = rec_wt_hon + 1;
			}
			continue;
		}
		// Patch 778: the attempts (see rec_wt_ft0).
		if (argv(0) == "stagestart")
		{
			if (n >= 3)
			{
				k = stof(argv(1));
				if (k == wt_fseg)
				if (wt_frest >= 0)
					wt_fss = stof(argv(2));
				if (k >= 0 && k < WT_STGMAX)
					rec_wt_la[k] = stof(argv(2));
			}
			continue;
		}
		if (argv(0) == "restart")
		{
			if (n >= 3)
			{
				if (stof(argv(1)) != wt_fseg)
				{
					Watch_FailClose(-1, FALSE);
					wt_fseg = stof(argv(1));
					wt_fent = -1;       // no `stage` record for it: from the run's start
				}
				wt_frest = stof(argv(2));
				wt_fss = -1;
				k = stof(argv(1));
				if (k >= 0 && k < WT_STGMAX)
					rec_wt_la[k] = wt_frest;    // the stage's clock re-opens here
			}
			continue;
		}
		if (wpseg >= 0)
		{
			wpend = -1;
			if (argv(0) == "end")
				wpend = stof(argv(1));
			else if (argv(0) == "stage")
			if (n >= 3)
				wpend = stof(argv(2));
			if (wpend >= 0)
			{
				if (wpseg < WT_STGMAX)
				{
					rec_wt_pw0[wpseg] = wpend - wpdur;
					rec_wt_pw1[wpseg] = wpend;
				}
				wpseg = -1;
			}
		}

		if (argv(0) == "end")
		{
			rec_wt_endticks = stof(argv(1));
			Watch_FailClose(rec_wt_endticks, rec_wt_abandon);     // Patch 778
			// end <ticks> <samples> <pad> <cps>.  Guarded on the width rather
			// than assumed: a REC 2 trailer is two fields and argv(3) of it is
			// "", which stofs to a confident zero.
			if (n >= 4)
				rec_wt_pad = stof(argv(3));
			continue;
		}

		if (argv(0) == "stage")         // Patch 778: a new segment's entry
		if (n >= 3)
		{
			Watch_FailClose(-1, FALSE);
			wt_fseg = stof(argv(1));
			wt_fent = stof(argv(2));
		}

		if (rec_wt_evn >= WT_EVMAX)
			continue;

		if (argv(0) == "stage")
		{
			if (n >= 3)
			{
				rec_wt_evkind[rec_wt_evn] = SPK_STAGE;
				rec_wt_evseg[rec_wt_evn]  = stof(argv(1));
				rec_wt_evtick[rec_wt_evn] = stof(argv(2));
				rec_wt_evn = rec_wt_evn + 1;
			}
			continue;
		}
		if (argv(0) == "cp")
		{
			if (n >= 3)
			{
				rec_wt_evkind[rec_wt_evn] = SPK_CP;
				rec_wt_evseg[rec_wt_evn]  = stof(argv(1));
				rec_wt_evtick[rec_wt_evn] = stof(argv(2));
				rec_wt_evn = rec_wt_evn + 1;
			}
			continue;
		}
	}

	Watch_FailClose(-1, FALSE);     // Patch 778: a file with no trailer

	// ---- the seek index, t0 and t1 -----------------------------------------
	rec_wt_ixstep = ceil(rec_wt_nsamp / (WT_IDX - 1));
	if (rec_wt_ixstep < 1)
		rec_wt_ixstep = 1;
	rec_wt_ixn = 0;
	rec_wt_t0  = 0;
	rec_wt_t1  = 0;
	rec_wt_v4  = FALSE;
	if (rec_wt_nsamp > 0)
	{
		s = bufstr_get(rec_wt_rec, at[0]);
		rec_wt_t0 = stof(s);        // atof stops at the space: the `t` column

		/*
		  v4 is decided by the SAMPLE and not by the header key alone.  A v3
		  prefix resumed under a v4 build writes a v4 header over thirteen-
		  column samples, and argv(14) of those is "" -- a zero normal the
		  strafe bar would draw as confidently as a measured one.
		*/
		rec_wt_v4 = (ver >= 4 && tokenize(s) >= WT_C_V4N);
		rec_wt_t1 = stof(bufstr_get(rec_wt_rec, at[rec_wt_nsamp - 1]));
	}
	for (n = 0; n < rec_wt_nsamp && rec_wt_ixn < WT_IDX; n = n + rec_wt_ixstep)
	{
		rec_wt_ixline[rec_wt_ixn] = at[n];
		rec_wt_ixt[rec_wt_ixn]    = stof(bufstr_get(rec_wt_rec, at[n]));
		rec_wt_ixn = rec_wt_ixn + 1;
	}
	memfree(at);
	rec_wt_bt0 = 0;
	rec_wt_bt1 = -1;                // nothing built yet: Watch_ScanRange

	// Patch 750.
	rec_wt_bdinfer = (rec_wt_foreign && rec_wt_bdn_n == 0);
	board_inferred = rec_wt_bdinfer;
	rec_wt_zon   = (rec_wt_foreign && rec_wt_evn == 0);
	rec_wt_zat   = rec_wt_rec0;
	rec_wt_zn    = -1;              // the regions are listed on the job's first frame
	rec_wt_zhave = FALSE;
	rec_wt_zseg  = rec_wt_startseg;
	rec_wt_zcp   = 0;
	rec_wt_lvn   = 0;

	Watch_InferBegin();             // after rec_wt_v4 and the tick rate are known

	// P1559: assisted runs use the mover's actual aim. A rendered human VIEW
	// can follow a different direction while native TAS supplies the commands.
	// This is a TAS camera policy, not a claim that every TAS used native aim.
	if (rec_wt_recflags >= 0)
	if (rec_wt_recflags & TF_TAS)
	if (rec_wt_view >= 1)
	{
		buf_del(rec_wt_view);
		rec_wt_view = rec_wt_viewn = 0;
		rec_wt_vown = FALSE;
		print("replay: TAS camera uses recorded mover angles, not the client sidecar\n");
	}
	// ---- the .view's index -----------------------------------------------
	rec_wt_view0  = 0;
	rec_wt_vxn    = 0;
	if (rec_wt_view >= 1)
	{
		for (i = 0; i < rec_wt_viewn; i = i + 1)
		{
			s = bufstr_get(rec_wt_view, i);
			if (Watch_IsSample(s))
				break;
		}
		rec_wt_view0 = i;

		n = rec_wt_viewn - rec_wt_view0;
		rec_wt_vxstep = ceil(n / (WT_IDX - 1));
		if (rec_wt_vxstep < 1)
			rec_wt_vxstep = 1;

		/*
		  BUILD 43 -- RECORDS ARE STEPPED OVER HERE, THE WAY THE .rec'S SCAN
		  ALREADY STEPS OVER ITS OWN.

		  The .view is not all samples.  Rec_ViewFrame interleaves a FOUR-token
		  `ghost <0|1> <cltime> <ticks>` line (cl_replay.qc:1050-1056), and this
		  loop used to take whatever line the stride landed on and read argv(2)
		  as a run tick -- which on a ghost line is a CLTIME, a number in the
		  hundreds where a tick is in the thousands but on a different scale
		  entirely.  One poisoned entry sent Watch_ViewBlock's seek to the wrong
		  starting line, and the same unfiltered read in Watch_ViewBlock itself
		  could hand the camera a tick count as its pitch.  (Patch 379 replaced
		  Watch_ViewBlock with Watch_ViewStart, and the index holds cltime.)

		  Latent rather than observed: no .rec or .view on disk carries a ghost
		  record, because no ghosted run has ever been recorded.  It is fixed
		  here because build 43 is editing the reader either way, and because the
		  .rec side has had FS_IsSample guarding all four of its scans since
		  build 24 -- the .view simply never got the same treatment.

		  P2753: it looks only at the lines it lands on, and walks on from one
		  that is a record to the next sample.  The same entries as the walk
		  over every line it was (20 ms for 150,000).
		*/
		i = rec_wt_view0;
		while (i < rec_wt_viewn && rec_wt_vxn < WT_IDX)
		{
			s = bufstr_get(rec_wt_view, i);
			if (!Watch_IsSample(s))
			{
				i = i + 1;
				continue;
			}
			tokenize(s);
			rec_wt_vxline[rec_wt_vxn] = i;
			rec_wt_vxc[rec_wt_vxn]    = stof(argv(WT_V_CLTIME));
			rec_wt_vxn = rec_wt_vxn + 1;
			i = i + rec_wt_vxstep;
		}
	}

	rec_wt_vkn    = rec_wt_cnn = 0;
	rec_wt_vmapms = 0;
	rec_wt_vlag   = rec_wt_vlagp = rec_wt_vdrop = rec_wt_vguard = 0;
	rec_wt_vlate  = (rec_wt_view >= 1);     // Watch_ViewLate
	wv_step       = 0;

	/*
	  BUILD 76: THE CEILING IS 5, AND WITHOUT THIS LINE THE NOTE WOULD HAVE FIRED
	  ON EVERY RECORDING THIS GAME MAKES FROM NOW ON.

	  Version 5 has exactly version 4's seventeen columns and version 4's header
	  keys plus one, because the bump is about what the NUMBERS MEAN -- counted
	  off the mover's tick counter rather than sampled off sv.time -- and not
	  about the grammar.  So this reader needed no new parse at all.  What it
	  needed was to stop calling a current file unknown: a yellow "this build
	  knows 4" in front of an ordinary replay is the shape of message a player
	  reports as a bug, and it would teach them to skip the next one, which might
	  matter.

	  STILL ONE-SIDED, deliberately.  A file NEWER than this build is worth a word
	  because the columns really could move next time; an older one is handled by
	  rec_wt_v4 and its own line.  And still a literal rather than a constant: the
	  literal is the thing that must be edited when the format moves, and a
	  constant three files away is how that gets missed.
	*/
	/*
	  BUILD 82: 5 -> 6, AND FOR THE THIRD TIME THIS READER NEEDED NO NEW PARSE.

	  Version 6 adds the INPUT TRACE: one `in` record per simulated move, plus an
	  `instart` header key and a fifth field on `end`.  Every one of those is
	  additive by this format's own rule -- the sample stream still has seventeen
	  columns, the trailer's first four fields are unmoved (the width guard on
	  `end` above already reads `n >= 4` rather than assuming), and an unknown
	  record falls out of both sweeps below without being counted as anything.

	  So the only thing that had to change is this literal, and it had to change
	  for the reason the paragraph above gives: a yellow "this build knows 5" in
	  front of every ordinary replay is the shape of message a player reports as
	  a bug, and it would teach them to skip the next one, which might matter.

	  WHAT v6 DOES COST THIS READER, said plainly because nothing else will say
	  it: the file is about 1.8x the LINES, and this replay loads all of them into
	  rec_wt_rec and sweeps them three times.  Nothing here is quadratic and the
	  sample-indexed tables are sized off rec_wt_nsamp rather than off the line
	  count, so the cost is linear and bounded -- but a long run's replay now
	  holds roughly twice the strings it used to, and that is the first place a
	  memory ceiling will show up.
	*/
	/*
	  BUILD 83: 6 -> 7, AND FOR THE FOURTH TIME THIS READER NEEDED NO NEW PARSE.

	  Version 7 adds `startjit` (a header key, and header keys have been order-free
	  since v3) and `warp` (a record, which falls out of all three sweeps below
	  exactly as `in` does -- Watch_IsSample tests the first character, and `w` is
	  not a digit), plus a sixth field on `end`, which the width guard above reads
	  as `n >= 4` rather than assuming.

	  WHAT THE WATCHER DELIBERATELY DOES NOT DO WITH EITHER, because it is worth
	  saying once rather than being rediscovered as a missing feature.  A `warp` is
	  a discontinuity the camera ALREADY follows correctly: the sample stream
	  carries the post-teleport position, the curve is fitted through the samples,
	  and build 23's control-point logic has handled stage teleports since long
	  before anything recorded them.  The record exists for re-simulation, which
	  happens somewhere else entirely.  Drawing a marker at one would be a feature
	  request, not a format obligation.

	  Same for `startjit`: two units at the run's first frame is below the sample
	  stream's own %.2f-to-the-eye visibility, and the camera has no opinion about
	  where a run was supposed to start.

	  PATCH 379: superseded for `warp` -- a blend across a teleport smeared the
	  camera over the jump, so its kind now feeds the snap table
	  (Watch_ScanRecord), and `ride` vetoes it.
	*/
	/*
	  BUILD 85: 7 -> 8, AND FOR THE FIFTH TIME THIS READER NEEDED NO NEW PARSE.
	  `ride` and `inend` fall out of all three sweeps like `warp` and `in` do
	  (Watch_IsSample tests the first character), and the seventh `end` field is
	  covered by the `n >= 4` width guard above.

	  The camera has even less to do with this one: a ride produces NO position
	  discontinuity at all, so there is nothing to show that the motion does not
	  already show.  The record is for re-simulation, elsewhere.
	*/
	// BUILD 87: 8 -> 9.  `seed`, `pm`, `pe` and `portal` are records this reader
	// skips like `in`; the in row's new column and the trailer's are unread here.
	// Patch 364: 10.  `pause`/`session` are skipped too; `t` runs on across them.
	// P842: 11. fzin/clockend are metadata here; sample/camera grammar is unchanged.
	// Viewing/park clocks and native suffixes are metadata, never a camera seed or verdict.
	if (ver > FS_REC_NATIVE_VERSION)
		print(sprintf("^3replay: %s is FTESURF-REC %g and this build knows %g; "
		              "reading it anyway\n", rec_wt_path, ver, FS_REC_NATIVE_VERSION));
};

/*
  Patch 431: the per-sample tables over [ra, rb] -- the path's control points, the
  dead air, and the snap and duck tables Watch_Sample interpolates with (the
  former pass two of Watch_Scan).  Watch_Open runs it over the whole file, or over
  a stage's cut when the board asked for one (rec_wt_wantseg); Watch_SetCut
  rebuilds for the whole file when the cut is lifted.  The walk starts at the last
  sample at or before ra and ends on the first past rb, which closes the last
  interval.

  P2753: this pass and Watch_BuildSeq's cost about 14 us a sample, 0.5 s for an 8-minute
  run and 1.1 s for an 18-minute import, all in the frame that opened the replay.  Each is
  now a begin, lines until `ms` of the frame are spent (0: all of them) and an end.
  Watch_ScanRange and Watch_BuildSeq do the three in one go; an open takes slices
  (Watch_MakeStep).  What a slice leaves for the next is in wm_*.
*/
float  wm_i;                    // the next line
float  wm_c;                    // samples so far
float  wm_idlim, wm_idmin, wm_idpad, wm_idfrom, wm_idon;
float  wm_fon, wm_fi, wm_fgap, wm_fany;
float  wm_steps;                // slices an open has taken

void(float ra, float rb) Watch_ScanBegin =
{
	local float i, k;
	local string s;

	rec_wt_bt0 = ra;
	rec_wt_bt1 = rb;

	// The index entry at or before ra, then its last sample at or before ra.
	k = 0;
	for (i = 0; i < rec_wt_ixn; i = i + 1)
		if (rec_wt_ixt[i] <= ra)
			k = i;
	rec_wt_bline = (rec_wt_ixn > 0) ? rec_wt_ixline[k] : rec_wt_rec0;
	for (i = rec_wt_bline + 1; i < rec_wt_recn; i = i + 1)
	{
		s = bufstr_get(rec_wt_rec, i);
		if (!Watch_IsSample(s))
			continue;
		if (stof(s) > ra)
			break;
		rec_wt_bline = i;
	}
	// The whole file starts where it always did, so a `ride` ahead of the first
	// sample still opens.  A cut misses one armed before its start: the carrier
	// then vetoes nothing until its next record (only the kinematic snap test).
	if (ra <= rec_wt_t0)
		rec_wt_bline = rec_wt_rec0;

	rec_wt_cnt = 0;
	wm_c = 0;                       // sample ordinal, from the range's first
	if (!rec_wt_bkl)
		rec_wt_bkl = memalloc(sizeof(float) * WT_BKLMAX);
	rec_wt_bkln = rec_wt_bklover = 0;
	Line_Begin(0);
	Line_Foreign(0, rec_wt_foreign);
	Line_Inferred(0, inf_why[0]);
	if (rec_wt_foreign || !rec_wt_v4)
		Line_EdgeOff(0);                // no plane in the file: nothing to place with
	Line_Tick(0, rec_wt_tickrate);
	Line_GraphGravity(0, rec_wt_graphgravity);
	Line_Owner(0, rec_wt_owner);
	// Patch 778: hud_watch_path_fails 0 leaves the failed attempts off the line.
	rec_wt_ftline = (cvar("hud_watch_path_fails") != 0);
	wm_fon = !rec_wt_ftline;
	wm_fi = 0;
	wm_fgap = wm_fany = FALSE;

	/*
	  The dead-air thresholds, read ONCE.  Registered by Watch_Init with these
	  same defaults; the fallbacks are here because a cvar read before its
	  registercvar returns "" and a zero speed threshold would mark nothing while
	  looking like it was working.
	*/
	rec_wt_idn    = 0;
	rec_wt_idover = 0;
	wm_idon      = FALSE;
	wm_idfrom    = 0;
	wm_idlim     = cvar("hud_watch_idle_speed");
	if (wm_idlim <= 0) wm_idlim = 20;
	wm_idmin     = cvar("hud_watch_idle_time");
	if (wm_idmin <= 0) wm_idmin = 0.5;
	wm_idpad     = cvar("hud_watch_idle_pad");

	Watch_TablesReset();
	wm_i = rec_wt_bline;
};

// TRUE when the range is walked; FALSE when `ms` ran out first.
float(float ms) Watch_ScanLines =
{
	local float i, c, t, spd, idnow, fl, key, fbrk, fhide, at;
	local string s;
	local vector o, v, nrm, wsh;

	at = gettime(2);
	for (i = wm_i; i < rec_wt_recn; i = i + 1)
	{
		if (ms)
		if (!(i & (WM_CHECK - 1)))
		if (gettime(2) - at > ms * 0.001)
		{
			wm_i = i;
			return FALSE;
		}
		s = bufstr_get(rec_wt_rec, i);
		c = str2chr(s, 0);
		if (c != 45 && (c < 48 || c > 57))          // FS_IsSample, inline
		{
			if (c == 119 || c == 112 || c == 114)   // what Watch_RecordBits reads: two lines in three are `in` and `mc`
				Watch_ScanRecord(s);
			continue;
		}

		tokenize(s);
		v   = [stof(argv(WT_C_VEL + 0)), stof(argv(WT_C_VEL + 1)),
		       stof(argv(WT_C_VEL + 2))];
		fl  = Watch_Flags(i);
		key = stof(argv(WT_C_KEYS));

		o_x = stof(argv(WT_C_ORG + 0));
		o_y = stof(argv(WT_C_ORG + 1));
		o_z = stof(argv(WT_C_ORG + 2));

		/*
		  ---- DEAD AIR, and it is a state machine of one bit ----------------

		  A stretch OPENS on the first slow sample and CLOSES on the first fast
		  one, and is only kept if it lasted.  Closing on the fast sample rather
		  than on the last slow one is deliberate: the run resumed somewhere
		  between those two ticks, and a mark that stops at the last slow sample
		  leaves a tick-wide gap of unmarked standing still at the end of every
		  stretch.  Half a tick long, and wrong in the direction that under-
		  reports, which is the one worth avoiding.

		  The `t >= 0` half is nested rather than &&'d out of habit rather than
		  necessity -- there is no array index here -- but the file's rule is
		  worth keeping uniform, and the two conditions read as the two separate
		  questions they are.
		*/
		t   = stof(argv(WT_C_T));
		spd = vlen(v);

		idnow = FALSE;
		if (spd < wm_idlim)
		if (wm_idpad || t >= 0)
			idnow = TRUE;

		if (idnow)
		{
			if (!wm_idon)
			{
				wm_idon   = TRUE;
				wm_idfrom = t;
			}
		}
		else if (wm_idon)
		{
			wm_idon = FALSE;
			if (t - wm_idfrom >= wm_idmin)
			{
				if (rec_wt_idn < WT_IDLEMAX)
				{
					rec_wt_idt0[rec_wt_idn] = wm_idfrom;
					rec_wt_idt1[rec_wt_idn] = t;
					rec_wt_idn = rec_wt_idn + 1;
				}
				else
					rec_wt_idover = rec_wt_idover + 1;
			}
		}

		if (wm_c > 0)
		{
			Watch_ScanPair(t, o, v, fl, key);
			if (rec_wt_snlast)
			{
				if (rec_wt_bkln < WT_BKLMAX)
				{
					rec_wt_bkl[rec_wt_bkln] = i;
					rec_wt_bkln = rec_wt_bkln + 1;
				}
				else
					rec_wt_bklover = rec_wt_bklover + 1;
			}
		}
		// Patch 432: the run line, broken where the pair snapped (a teleport).
		// Patch 449: and classified -- contact, hops, peaks, save-state stitches.
		nrm = rec_wt_v4 ? [stof(argv(WT_C_NORM)), stof(argv(WT_C_NORM + 1)),
		                   stof(argv(WT_C_NORM + 2))] : '0 0 0';
		wsh = Watch_WishOf(stof(argv(WT_C_YAW)), stof(argv(WT_C_MOVE)),
		                   stof(argv(WT_C_MOVE + 1)));
		// Patch 778: a failed attempt's samples are left out, and the line breaks
		// where it resumes (a teleport's join, inside the stage's box).
		fhide = FALSE;
		if (wm_fon)
		{
			while (wm_fi < rec_wt_ftn)
			{
				if (t < rec_wt_ft1[wm_fi])
					break;
				wm_fi = wm_fi + 1;
			}
			if (wm_fi < rec_wt_ftn)
			if (t >= rec_wt_ft0[wm_fi])
				fhide = TRUE;
		}
		if (fhide)
			wm_fgap = TRUE;
		else
		{
			fbrk = (wm_c > 0) ? rec_wt_snlast : 0;
			if (wm_fgap)
			if (wm_fany)
				fbrk = TRUE;
			if (ln_xon[0])
				Line_Plane(0, nrm, fl & WT_F_DUCKED);   // Patch 628: for the ramp's edge
			Line_Point(0, o, v, fl, t, fbrk, rec_wt_sstitch,
			           [stof(argv(WT_C_YAW)), nrm_z, wsh * nrm]);
			wm_fgap = FALSE;
			wm_fany = TRUE;
		}
		rec_wt_spt    = t;
		rec_wt_spo    = o;
		rec_wt_spv    = v;
		rec_wt_spfl   = fl;
		rec_wt_spkey  = key;
		rec_wt_sfrc   = FALSE;
		rec_wt_sveto  = FALSE;
		rec_wt_sdkrst = FALSE;
		if (!fhide)
			rec_wt_sstitch = FALSE;   // Patch 778: a hidden sample hands its stitch on

		wm_c = wm_c + 1;
		if (t > rec_wt_bt1)
			break;                  // the sample that closes the last interval
	}
	rec_wt_cnt = wm_c;
	return TRUE;
};

void() Watch_ScanEnd =
{

	/*
	  A run that ENDS parked still ends parked, and the file's last sample is
	  where it ends.  Without this a player who crossed the line and stood there
	  -- or a `last.rec` from an attempt that was simply abandoned -- would have
	  its final stretch dropped, which is the one stretch most likely to be long.
	*/
	if (wm_idon)
	if (rec_wt_spt - wm_idfrom >= wm_idmin)
	{
		if (rec_wt_idn < WT_IDLEMAX)
		{
			rec_wt_idt0[rec_wt_idn] = wm_idfrom;
			rec_wt_idt1[rec_wt_idn] = rec_wt_spt;
			rec_wt_idn = rec_wt_idn + 1;
		}
		else
			rec_wt_idover = rec_wt_idover + 1;
	}

	if (rec_wt_idover > 0)
		print(sprintf("^3replay: %g still stretch(es) past the %g cap were dropped; "
		              "the bar stops marking them\n", rec_wt_idover, WT_IDLEMAX));
};

void(float ra, float rb) Watch_ScanRange =
{
	Watch_ScanBegin(ra, rb);
	Watch_ScanLines(0);
	Line_End(0);
	Watch_ScanEnd();
};

/*
  Patch 433: a board line, a run line built from a file over frames (the board's
  `line` column; cl_scores.qc).  Pass one reads the header and, when a stage row
  asked for its stage out of the run's file (leg > 0 and the file is not that
  leg's), finds the stage's window as Watch_WindowFind does; pass two adds every
  sample in the window, broken where Watch_ScanPair would snap.  Another file's
  handle, not rec_wt_rec: a replay open meanwhile is untouched.
*/
#define WT_LJ_PASS1 6000        // lines a frame: pass one only looks at a line's first byte
#define WT_LJ_PASS2 2500        // pass two tokenizes the window's samples

float  wt_lj_fh;                // the file, open while wt_lj_phase is not 0
float  wt_lj_slot, wt_lj_leg, wt_lj_phase;    // phase 1 records, 2 samples, 0 idle
float  wt_lj_hdr;               // still in the header
float wt_lj_graphgravity;
float  wt_lj_tick, wt_lj_mtick, wt_lj_fleg, wt_lj_seg;
float  wt_lj_track;             // Patch 622: the file's `track`, for Line_Leg
// A viewable line need not be a usable coaching reference. Keep the file's
// identity, not the map that happened to be open when its download finished.
string wt_lj_map[LN_SLOTS];
float wt_lj_suspect[LN_SLOTS];
// Statistics require a completed, identifiable file. These gates never change
// whether one can watch, draw or race a recording. No player identity needed.
string wt_ad_id[LN_SLOTS], wt_ad_group[LN_SLOTS];
float wt_ad_finish[LN_SLOTS], wt_ad_revision;
float wt_ad_source, wt_ad_started, wt_ad_rows, wt_ad_ended, wt_ad_bad, wt_ad_moves, wt_ad_fields, wt_ad_scanned;

void(float s) Watch_AdviserOpen =
{
	if (wt_ad_id[s] != "") strunzone(wt_ad_id[s]);
	if (wt_ad_group[s] != "") strunzone(wt_ad_group[s]);
	wt_ad_id[s] = wt_ad_group[s] = "";
	wt_ad_finish[s] = wt_ad_source = wt_ad_started = wt_ad_rows = wt_ad_ended = 0;
	wt_ad_bad = wt_ad_moves = wt_ad_fields = wt_ad_scanned = 0;
};

void(float s, string line) Watch_AdviserHeader =
{
	local string id, group, key;
	key = argv(0);
	id = group = "";
	if (key == "leg" && argv(1) != "") wt_ad_fields |= 1;
	if (key == "track" && argv(1) != "") wt_ad_fields |= 2;
	if (key == "startseg" && argv(1) != "") wt_ad_fields |= 4;
	// A lobby run whose client answered (TF_NONCE) is the best evidence there is;
	// neither bit says that a run was helped, cut or continued from a save.
	if (key == "flags" && argv(1) != "")
	if (!(stof(argv(1)) - (stof(argv(1)) & (TF_NONCE | TF_MULTISESSION)))) wt_ad_fields |= 8;
	if (key == "runid" && strlen(argv(1)) >= 8) id = argv(1);
	if (key == "mapcrc" && argv(1) != "") group = strcat("WOS:", argv(1));
	if (key == "pmpin" && wt_ad_group[s] != "") group = strcat(wt_ad_group[s], ":", line);
	if (key == "foreign")
	{
		wt_ad_source = (argv(1) == "momentum") ? 1 : (argv(1) == "ksf" ? 2 : -1);
		if (wt_ad_source == 2 && strlen(argv(2)) == 64)
		{
			id = strtolower(argv(2));
			wt_ad_fields |= 16;
		}
	}
	if (key == "moves" && (argv(1) == "wishvel" || argv(1) == "buttons" || argv(1) == "keys" || argv(1) == "recorded"))
		wt_ad_moves = TRUE;
	if (wt_ad_source == 1)
	{
		// Older importers kept a 39-character build tag. Match that tag
		// verbatim, never infer a missing digit or pool with a full digest.
		if (key == "mapbuild" && argv(2) == "ok" && (strlen(argv(1)) == 39 || strlen(argv(1)) == 40))
			group = strcat("MOM:", strtolower(argv(1)));
		if (key == "momdemo" && strlen(argv(1)) == 40)
		{
			id = strtolower(argv(1));
			wt_ad_fields |= 16;
		}
	}
	if (wt_ad_source == 2 && key == "ksfdemo" && argv(4) != "")
		group = strcat("KSF:", argv(4)); // style known, BSP build unknown
	if (id != "")
	{
		if (wt_ad_id[s] != "") strunzone(wt_ad_id[s]);
		wt_ad_id[s] = strzone(id);
	}
	if (group != "")
	{
		if (wt_ad_group[s] != "") strunzone(wt_ad_group[s]);
		wt_ad_group[s] = strzone(group);
	}
};

void(string line) Watch_AdviserTrailer =
{
	local float n;
	n = tokenize(line);
	if (argv(0) == "abandon" || argv(0) == "restart" || argv(0) == "resume") wt_ad_bad = TRUE;
	if (argv(0) != "end") return;
	if (wt_ad_ended || n < 5 || stof(argv(1)) <= 0 || stof(argv(2)) != wt_ad_rows) wt_ad_bad = TRUE;
	wt_ad_ended = TRUE;
};

// Count exactly one complete file pass. A stage cut from its parent run can
// stop point construction long before the trailer read in the window scan.
void(string line, float c) Watch_AdviserRecord =
{
	if (wt_ad_scanned) return;
	if (c == 45 || (c >= 48 && c <= 57))
	{
		wt_ad_rows = wt_ad_rows + 1;
		if (wt_ad_ended) wt_ad_bad = TRUE;
	}
	else if (c == 101 || c == 97 || c == 114) Watch_AdviserTrailer(line);
};

void(float s) Watch_AdviserClose =
{
	if (wt_ad_source < 0 || wt_ad_bad || !wt_ad_started || !wt_ad_ended || wt_ad_rows < 2) return;
	if (wt_ad_fields != (wt_ad_source ? 31 : 15)) return;
	if (wt_ad_id[s] == "" || wt_ad_group[s] == "" || wt_lj_suspect[s]) return;
	wt_ad_finish[s] = TRUE;
	wt_ad_revision = wt_ad_revision + 1;
};
float  wt_lj_wseg, wt_lj_wdur, wt_lj_pa, wt_lj_pb, wt_lj_sa, wt_lj_sb, wt_lj_end;
float  wt_lj_ss;                // Patch 778: the leg's last `stagestart`/`restart` tick, -1 none
float  wt_lj_ta, wt_lj_tb;      // the window, run seconds
float  wt_lj_c, wt_lj_pt, wt_lj_frc, wt_lj_veto, wt_lj_ride;
float  wt_lj_stitch;             // a save state came back in this interval
float  wt_lj_fgn, wt_lj_momdemo; // the header's `foreign` and `momdemo` (cl_infer.qc)
float  wt_lj_gndi;              // Patch 750: and `ksfground 0` (Infer_Ground)
vector wt_lj_qv, wt_lj_qo;       // the sample before the window: Line_Seed's
float  wt_lj_qfl, wt_lj_qt, wt_lj_qhave, wt_lj_qyaw;
vector wt_lj_po, wt_lj_pv;

// Patch 441: THE JOB'S OWN `stage` table and finish tick.  Patch 437 filled the
// REPLAY's (rec_wt_ev*, rec_wt_endticks) instead and cleared it at every job
// start, so opening a board line while watching a replay wiped that replay's
// splits and its finish -- the duration in the title, the playhead clamp
// (:2865) and the FINISH row (:2191) all read those two.  Stage events only: the
// fallback below looks at nothing else.
float  wt_lj_evseg[WT_EVMAX];
float  wt_lj_evtick[WT_EVMAX];
float  wt_lj_evn;
float  wt_lj_endt;              // the job file's `end` ticks

/*
  Patch 441: the `stage` records fallback, over the table the CALLER names -- src
  0 the open replay's, 1 the line job's.  One spelling, which is what Patch 437
  wanted, without the two sharing scratch: it called Watch_WindowFind, and that
  function's job is to SET the replay's cut (rec_wt_wincut/vt0/vt1), so asking it
  about another file retargeted the replay the board row was standing in for.
  Answers in wt_ws_a/wt_ws_b -- the zs_* idiom, so the question writes nothing.
  a is -1 when seg's own record is missing (seg 0 starts at 0); b falls back to
  the file's finish.
*/
float  wt_ws_a, wt_ws_b;

void(float seg, float src) Watch_StageSpan =
{
	local float i, n, sg, tk;

	sg = tk = 0;                    // fteqcc cannot see that the branch below always assigns
	wt_ws_a = (seg > 0) ? -1 : 0;
	wt_ws_b = src ? wt_lj_endt : rec_wt_endticks;
	n       = src ? wt_lj_evn  : rec_wt_evn;
	for (i = 0; i < n; i = i + 1)
	{
		if (src)
		{
			sg = wt_lj_evseg[i];
			tk = wt_lj_evtick[i];
		}
		else
		{
			if (rec_wt_evkind[i] != SPK_STAGE)
				continue;
			sg = rec_wt_evseg[i];
			tk = rec_wt_evtick[i];
		}
		if (sg == seg)
			wt_ws_a = tk;
		if (sg == seg + 1)
		{
			wt_ws_b = tk;
			break;
		}
	}

	// Patch 778: and from its last attempt, where the stage's own clock starts
	// (SV_StageStart, or SV_StageOpen at a fail), as a `stagepost` window does.
	// Only inside a window found: a missing `stage` record still finds none.
	tk = -1;
	if (src)
		tk = wt_lj_ss;
	else if (seg >= 0)
	if (seg < WT_STGMAX)
		tk = rec_wt_la[seg];
	if (wt_ws_a >= 0)
	if (tk > wt_ws_a)
	if (tk < wt_ws_b)
		wt_ws_a = tk;
};

void() Watch_LineJobStop =
{
	if (wt_lj_phase)
	{
		fclose(wt_lj_fh);
		Line_PoolShrink(wt_lj_slot);    // Patch 760: a job that stops early gives back its room
	}
	wt_lj_phase = 0;
};

// The window pass two keeps, and on into pass two.  FALSE: no window for the stage.
//
// Patch 437: and the FALLBACK IS THE SAME SPELLING THE REPLAY USES, which it was
// not.  This one took the LAST `stage seg` record where Watch_WindowFind takes the
// one BEFORE the first `stage seg+1`.  The two agree whenever the file carries a
// `stagepost` for the stage, and a board row's run always does -- so the difference
// was reachable only through an old file opened another way, where the board drew
// a line to the run's last stage record and the replay drew one to the next
// boundary.  Watch_WindowFind is the authority: it is the one the bar, the seeks
// and playback are cut to, so a board line that disagrees with the replay it is
// standing in for is the wrong one of the two.
float() Watch_LineJobWindow =
{
	local float a, b;

	wt_lj_ta = 0;                   // a whole file from its clock's start: no pad
	wt_lj_tb = 99999999;
	// The grammar's rule for turning ticks into seconds: prefer `movetickrate`,
	// the rate the mover divided by, when the file states one.  See Watch_Scan.
	if (wt_lj_mtick > 0)
		wt_lj_tick = wt_lj_mtick;
	if (wt_lj_tick <= 0)
		wt_lj_tick = PM_TICK;
	// Patch 470: here, with the header read and before pass two feeds a point.
	// At the job's start it handed the slot a tick of 0, i.e. the default.
	Line_Tick(wt_lj_slot, wt_lj_tick);
	Line_GraphGravity(wt_lj_slot, wt_lj_graphgravity);
	// Pass one counted the falls of a file whose contact is inferred; pass two
	// starts with no sample before it.
	Infer_Close(1);
	Line_Inferred(wt_lj_slot, inf_why[1]);
	if (wt_lj_fgn)
		Line_EdgeOff(wt_lj_slot);       // as the replay's scan: no plane in the file
	if (wt_lj_fleg < 0)
		wt_lj_fleg = FS_LegOf(wt_lj_seg, wt_lj_seg > 0);
	if (wt_lj_leg > 0)
	if (wt_lj_leg != wt_lj_fleg)
	{
		if (wt_lj_pa < 0)
		{
			/*
			  Pass one read the `stagepost` pair into pa/pb.  Without it, the
			  `stage` records -- through the same Watch_StageSpan the replay's
			  finder uses, over THIS file's table (Patch 441; Patch 437 borrowed
			  the replay's own and its window state with it).  Ticks in both
			  spellings.
			*/
			Watch_StageSpan(wt_lj_leg - 1, 1);
			a = wt_ws_a;
			b = wt_ws_b;
			if (a >= 0 && b > a)
			{
				wt_lj_pa = a;
				wt_lj_pb = b;
			}
			else
			{
				wt_lj_pa = (wt_lj_leg > 1) ? wt_lj_sa : 0;
				wt_lj_pb = (wt_lj_sb >= 0) ? wt_lj_sb : wt_lj_end;
			}
		}
		if (wt_lj_pa < 0 || wt_lj_pb <= wt_lj_pa)
		{
			print(sprintf("scores: no window for stage %g in that run\n", wt_lj_leg));
			return FALSE;
		}
		wt_lj_ta = wt_lj_pa * wt_lj_tick;
		wt_lj_tb = wt_lj_pb * wt_lj_tick;
	}
	wt_lj_phase = 2;
	wt_lj_c = 0;
	wt_lj_frc = wt_lj_veto = wt_lj_ride = wt_lj_stitch = FALSE;
	wt_lj_qhave = FALSE;
	return TRUE;
};

float(float slot, string path, float leg) Watch_LineJobStart =
{
	Watch_LineJobStop();
	wt_lj_fh = fopen(path, FILE_READ);
	if (wt_lj_fh < 0)
		return FALSE;
	wt_lj_slot  = slot;
	Watch_AdviserOpen(slot);
	if (wt_lj_map[slot] != "") strunzone(wt_lj_map[slot]);
	wt_lj_map[slot] = "";
	wt_lj_suspect[slot] = FALSE;
	wt_lj_leg   = leg;
	wt_lj_phase = 1;
	wt_lj_hdr   = TRUE;
	wt_lj_tick  = 0;
	wt_lj_mtick = 0;
	wt_lj_graphgravity = 0;
	wt_lj_fleg  = -1;
	wt_lj_seg   = 0;
	wt_lj_track = 0;
	wt_lj_wseg  = -1;
	wt_lj_pa = wt_lj_pb = wt_lj_sa = wt_lj_sb = wt_lj_end = -1;
	wt_lj_ss = -1;
	// Patch 441: the JOB's table, cleared for this file.  Patch 437 cleared the
	// replay's here instead, which is why a board line stole the splits and the
	// finish of a replay that was already open.
	wt_lj_evn  = 0;
	wt_lj_endt = 0;
	wt_lj_stitch = FALSE;
	wt_lj_qhave  = FALSE;
	wt_lj_fgn = wt_lj_momdemo = wt_lj_gndi = FALSE;
	Infer_Open(1, INF_MEASURED);
	// Patch 760: room for the run in the line pool, never less than it holds: a
	// sample line is over 40 bytes.  Line_End gives back what it did not use.  (Leaves
	// are no guide: online ones lead with "02m30.125s".)
	ln_want = fsize(wt_lj_fh) / 40;
	Line_Begin(slot);
	return TRUE;
};

// One frame of the job: 0 working, 1 built, -1 failed (nothing to draw).
float() Watch_LineJobStep =
{
	local float i, n, c, k, t, dt, brk, seg, fl;
	local string s;
	local vector o, v, nrm, wsh;

	if (wt_lj_phase == 0)
		return -1;
	// A pass one that tokenizes (an inferred file's falls) takes pass two's budget.
	for (i = 0; i < ((wt_lj_phase == 1 && inf_why[1] != INF_INFERRED) ? WT_LJ_PASS1
	                                                                 : WT_LJ_PASS2); i = i + 1)
	{
		s = fgets(wt_lj_fh);
		if (s == "")
		if (fseek(wt_lj_fh) >= fsize(wt_lj_fh))
		{
			if (wt_lj_phase == 1)
			{
				// The window: the stage's own record pair, else the `stage` records.
				if (!Watch_LineJobWindow())
				{
					Watch_LineJobStop();
					return -1;
				}
				wt_ad_scanned = TRUE;
				fseek(wt_lj_fh, 0);
				wt_lj_hdr = TRUE;
				return 0;
			}
			Line_End(wt_lj_slot);
			Line_Range(wt_lj_slot, wt_lj_ta, wt_lj_tb, wt_lj_ta);
			Line_Leg(wt_lj_slot, wt_lj_track, (wt_lj_leg > 0) ? wt_lj_leg : wt_lj_fleg);
			if (ln_on[wt_lj_slot]) Watch_AdviserClose(wt_lj_slot);
			Watch_LineJobStop();
			return ln_on[wt_lj_slot] ? 1 : -1;
		}

		c = str2chr(s, 0);
		if (wt_lj_hdr)
		{
			if (substring(s, 0, 5) == "begin")
			{
				wt_lj_hdr = FALSE;
				wt_ad_started = TRUE;
				// No stage asked for, or the file is that stage's own: no pass one
				// -- unless its contact is to be inferred, which wants every fall
				// in the file first (the replay's Watch_InferLines reads them all).
				if (wt_lj_phase == 1)
				{
					if (wt_lj_fgn)
						Infer_Open(1, (wt_lj_momdemo || wt_lj_gndi) ? INF_INFERRED : INF_NOVEL);
					if (wt_lj_mtick > 0)
						wt_lj_tick = wt_lj_mtick;
					if (wt_lj_tick <= 0)
						wt_lj_tick = PM_TICK;
					if (inf_why[1] != INF_INFERRED)
					if (wt_lj_leg <= 0 || wt_lj_leg == ((wt_lj_fleg >= 0) ? wt_lj_fleg
					                                    : FS_LegOf(wt_lj_seg, wt_lj_seg > 0)))
						Watch_LineJobWindow();
				}
			}
			else if (wt_lj_phase == 1)
			{
				n = tokenize(s);
				Watch_AdviserHeader(wt_lj_slot, s);
				if (argv(0) == "tickrate")  wt_lj_tick = stof(argv(1));
				if (argv(0) == "movetickrate") wt_lj_mtick = stof(argv(1));
				if (argv(0) == "leg")       wt_lj_fleg = stof(argv(1));
				if (argv(0) == "track")     wt_lj_track = stof(argv(1));
				if (argv(0) == "map" && n >= 2)
				{
					if (wt_lj_map[wt_lj_slot] != "") strunzone(wt_lj_map[wt_lj_slot]);
					wt_lj_map[wt_lj_slot] = strzone(argv(1));
				}
				if (argv(0) == "mapbuild" && argv(2) == "other") wt_lj_suspect[wt_lj_slot] = TRUE;
				if (argv(0) == "momquality" && (stof(argv(1)) > 1.05 || stof(argv(3)) > 0))
					wt_lj_suspect[wt_lj_slot] = TRUE;
				if (argv(0) == "startseg")  wt_lj_seg  = stof(argv(1));
				if (argv(0) == "pmpin") wt_lj_graphgravity = Line_HeaderGravity(s);
				if (argv(0) == "owner") Line_Owner(wt_lj_slot, UI_OwnerLine(s));
				// Line_Begin(slot) already cleared this at open, above.
				if (argv(0) == "foreign")
				{
					Line_Foreign(wt_lj_slot, TRUE);
					wt_lj_fgn = TRUE;
				}
				if (argv(0) == "momdemo")   wt_lj_momdemo = TRUE;
				if (argv(0) == "demodata")  wt_lj_momdemo = stof(argv(1)) > 0;
				if (argv(0) == "ksfground") wt_lj_gndi = (stof(argv(1)) == 0);
			}
			continue;
		}

		Watch_AdviserRecord(s, c);
		if (wt_lj_phase == 1)
		{
			if (c == 45 || (c >= 48 && c <= 57))
			{
				if (inf_why[1] != INF_INFERRED)
					continue;
				tokenize(s);
				if (Infer_Step(1, [stof(argv(WT_C_ORG)), stof(argv(WT_C_ORG + 1)),
				                   stof(argv(WT_C_ORG + 2))],
				               [stof(argv(WT_C_VEL)), stof(argv(WT_C_VEL + 1)),
				                stof(argv(WT_C_VEL + 2))],
				               Infer_Ground(stof(argv(WT_C_FLAGS)), stof(argv(WT_C_VEL + 2)), wt_lj_gndi),
				               stof(argv(WT_C_T)), wt_lj_tick))
					Infer_Count(1);
				continue;
			}
			// Watch_Scan's pass one for one stage: `stagepost` then the closing
			// `stage`/`end`, and the `stage` records around it for an old file.
			if (c != 115 && c != 101 && c != 114)   // 's' 'e' 'r'
				continue;
			n = tokenize(s);
			seg = wt_lj_leg - 1;
			if (argv(0) == "stagepost")
			{
				wt_lj_wseg = (n >= 3) ? stof(argv(1)) : -1;
				wt_lj_wdur = stof(argv(2));
				continue;
			}
			if (argv(0) == "stagestart" || argv(0) == "restart")
			{
				if (n >= 3)
				if (stof(argv(1)) == seg)
					wt_lj_ss = stof(argv(2));
				continue;
			}
			if (c == 114)
				continue;
			k = -1;
			if (argv(0) == "end")
			{
				k = stof(argv(1));
				wt_lj_end = k;
				// `end <ticks> <samples> <pad> <cps>` is the trailer, and a seg-0
				// window ends at it (Watch_StageSpan).  Patch 441: into the job's
				// own, not the open replay's finish tick.
				wt_lj_endt = k;
			}
			else if (argv(0) == "stage")
			if (n >= 3)
			{
				k = stof(argv(2));
				if (stof(argv(1)) == seg)
					wt_lj_sa = k;
				if (stof(argv(1)) == seg + 1)
				if (wt_lj_sb < 0)
					wt_lj_sb = k;
				/*
				  AND THE EVENT TABLE Watch_StageSpan reads, filled here because
				  pass one is the only place this job sees the `stage` records.
				  Every stage event, not just the asked-for pair: the finder walks
				  seg and seg+1 itself, and a table holding only this leg's two
				  would answer "no window" for any other.
				  Patch 441: the job's table (src 1), not the replay's.
				*/
				if (wt_lj_evn < WT_EVMAX)
				{
					wt_lj_evseg [wt_lj_evn] = stof(argv(1));
					wt_lj_evtick[wt_lj_evn] = k;
					wt_lj_evn = wt_lj_evn + 1;
				}
			}
			if (k >= 0)
			if (wt_lj_wseg >= 0)
			{
				if (wt_lj_wseg == seg)
				{
					wt_lj_pa = k - wt_lj_wdur;
					wt_lj_pb = k;
				}
				wt_lj_wseg = -1;
			}
			continue;
		}

		// Pass two.  A record marks the pair it sits in (Watch_RecordBits).
		if (c != 45 && (c < 48 || c > 57))
		{
			k = Watch_RecordBits(s);
			if (k & WTR_STITCH) wt_ad_bad = TRUE;
			if (k & WTR_FORCE) wt_lj_frc  = TRUE;
			if (k & WTR_VETO)  wt_lj_veto = TRUE;
			if (k & WTR_RIDE)  wt_lj_ride = (k & WTR_RIDEON) ? TRUE : FALSE;
			if (k & WTR_STITCH) wt_lj_stitch = TRUE;
			continue;
		}
		t = stof(s);
		if (t < wt_lj_ta)
		{
			wt_lj_frc = wt_lj_veto = wt_lj_stitch = FALSE;
			// Patch 449: the last sample before the window is kept to seed the
			// contact state with (Line_Seed).  Only the last half second is
			// tokenized for it -- it is a few dozen lines, against every sample
			// of the run before the stage asked for.
			if (t >= wt_lj_ta - 0.5)
			{
				tokenize(s);
				wt_lj_qv = [stof(argv(WT_C_VEL)), stof(argv(WT_C_VEL + 1)),
				            stof(argv(WT_C_VEL + 2))];
				wt_lj_qo = [stof(argv(WT_C_ORG)), stof(argv(WT_C_ORG + 1)),
				            stof(argv(WT_C_ORG + 2))];
				wt_lj_qfl = Infer_Ground(stof(argv(WT_C_FLAGS)), stof(argv(WT_C_VEL + 2)), wt_lj_gndi);
				wt_lj_qfl = wt_lj_qfl - (wt_lj_qfl & WT_F_RAMPI);   // see Watch_Flags
				if (inf_why[1] == INF_INFERRED)
				if (Infer_Step(1, wt_lj_qo, wt_lj_qv, wt_lj_qfl, t, wt_lj_tick))
				if (Infer_Bit(1))
					wt_lj_qfl = wt_lj_qfl | WT_F_RAMPI;
				wt_lj_qyaw = stof(argv(WT_C_YAW));
				wt_lj_qt  = t;
				wt_lj_qhave = TRUE;
			}
			continue;
		}
		n = tokenize(s);
		o = [stof(argv(WT_C_ORG)), stof(argv(WT_C_ORG + 1)), stof(argv(WT_C_ORG + 2))];
		v = [stof(argv(WT_C_VEL)), stof(argv(WT_C_VEL + 1)), stof(argv(WT_C_VEL + 2))];
		fl = stof(argv(WT_C_FLAGS));
		fl = fl - (fl & WT_F_RAMPI);
		fl = Infer_Ground(fl, v_z, wt_lj_gndi);
		if (inf_why[1] == INF_INFERRED)
		{
			if (Infer_Step(1, o, v, fl, t, wt_lj_tick))
			if (Infer_Bit(1))
				fl = fl | WT_F_RAMPI;
		}
		else if (n < WT_C_V4N)
		if (inf_why[1] == INF_MEASURED)
		{
			inf_why[1] = INF_NOBIT;         // a native file older than the bit
			Line_Inferred(wt_lj_slot, INF_NOBIT);
		}
		brk = FALSE;
		if (wt_lj_c > 0)
		{
			dt = t - wt_lj_pt;
			if (wt_lj_frc)
				brk = TRUE;
			else if (dt > 0)
			if (!wt_lj_veto && !wt_lj_ride)
			if (Interp_Fit(wt_lj_po, wt_lj_pv, o, v, dt) == INTERP_SNAP)
				brk = TRUE;
		}
		if (wt_lj_c == 0)
		if (wt_lj_qhave)
			Line_Seed(wt_lj_slot, wt_lj_qo, wt_lj_qv, wt_lj_qfl, wt_lj_qt, wt_lj_qyaw);
		// Patch 469: >=, as the replay's scan spells it.  A v4+ sample has exactly
		// WT_C_V4N columns, so `>` zeroed the plane on every board line.
		nrm = (n >= WT_C_V4N) ? [stof(argv(WT_C_NORM)), stof(argv(WT_C_NORM + 1)),
		                         stof(argv(WT_C_NORM + 2))] : '0 0 0';
		wsh = Watch_WishOf(stof(argv(WT_C_YAW)), stof(argv(WT_C_MOVE)),
		                   stof(argv(WT_C_MOVE + 1)));
		if (ln_xon[wt_lj_slot])
			Line_Plane(wt_lj_slot, nrm, fl & WT_F_DUCKED);
		if (n > WT_C_MOVE + 1 && (!wt_lj_fgn || wt_ad_moves)) ln_side = stof(argv(WT_C_MOVE + 1));
		Line_Point(wt_lj_slot, o, v, fl, t, brk, wt_lj_stitch,
		           [stof(argv(WT_C_YAW)), nrm_z, wsh * nrm]);
		// push, speed warp or active moving carrier. A valid replay path,
		// but neither a free-air strafe nor a static-world gap prediction.
		if (wt_lj_veto || wt_lj_ride)
		if (ln_step[wt_lj_slot] == 1 && ln_n[wt_lj_slot] > 0)
			ln_coach[LN_B(wt_lj_slot) + ln_n[wt_lj_slot] - 1] = -1;
		wt_lj_c  = wt_lj_c + 1;
		wt_lj_pt = t;
		wt_lj_po = o;
		wt_lj_pv = v;
		wt_lj_frc = wt_lj_veto = wt_lj_stitch = FALSE;
		if (t > wt_lj_tb)
		{
			fseek(wt_lj_fh, fsize(wt_lj_fh));   // the window is closed: finish
			continue;
		}
	}
	return 0;
};

// Patch 432: the run line shows the cut; its colours span the stage itself (the
// lead-in and the pre-start pad left out).
void() Watch_LineRange =
{
	Line_Range(0, rec_wt_vt0, rec_wt_vt1, rec_wt_wincut ? rec_wt_wint0 : 0);
	Line_Leg(0, rec_wt_track, rec_wt_wincut ? rec_wt_winseg + 1 : rec_wt_leg);
};

/*
  Put the .rec cursor on the sample with the largest t <= want.

  Forward from where it is when that is forward, which is every ordinary frame;
  otherwise back to the nearest index entry and forward from there.  Records in
  the stream are stepped over rather than counted.
*/
void(float want) Watch_RecSeek =
{
	local float i, j, t;
	local string s;

	if (rec_wt_rec < 1)
		return;

	/*
	  The nearest index entry at or before the target, and it is consulted on
	  EVERY seek rather than only on a backwards one.

	  A forward drag of the scrub bar is the case that makes that necessary: the
	  cursor is valid and behind the target, so a "walk forward from where we
	  are" would be right but would step through every sample in between -- five
	  thousand of them for a drag to the end, per frame, while the mouse is down.
	  Starting from the index bounds every seek in either direction to one stride,
	  which is twelve samples on a run this length.
	*/
	j = rec_wt_rec0;
	for (i = 0; i < rec_wt_ixn; i = i + 1)
		if (rec_wt_ixt[i] <= want)
			j = rec_wt_ixline[i];

	if (rec_wt_rcur < rec_wt_rec0)
		rec_wt_rcur = j;
	else
	{
		tokenize(bufstr_get(rec_wt_rec, rec_wt_rcur));
		if (stof(argv(WT_C_T)) > want)
			rec_wt_rcur = j;             // the cursor is ahead: restart
		else if (j > rec_wt_rcur)
			rec_wt_rcur = j;             // the index is further along: skip to it
	}

	// Walk forward while the NEXT sample is still at or before `want`.
	while (1)
	{
		j = -1;
		for (i = rec_wt_rcur + 1; i < rec_wt_recn; i = i + 1)
		{
			s = bufstr_get(rec_wt_rec, i);
			if (Watch_IsSample(s))
			{
				j = i;
				break;
			}
		}
		if (j < 0)
			break;

		tokenize(bufstr_get(rec_wt_rec, j));
		t = stof(argv(WT_C_T));
		if (t > want)
			break;
		rec_wt_rcur = j;
	}

	// And find the one after it, which is the far end of the interpolation.
	rec_wt_rnext = -1;
	for (i = rec_wt_rcur + 1; i < rec_wt_recn; i = i + 1)
		if (Watch_IsSample(bufstr_get(rec_wt_rec, i)))
		{
			rec_wt_rnext = i;
			break;
		}
};

/*
  PATCH 379: .view angles on the knot map (the block over rec_wt_vkline).
  tau = cltime - off is formed per line, never T + off: both sit near the map's
  uptime, so the subtraction is exact, where T + off would round to float32's
  step there (0.24 ms after an hour).
*/
float(float c, float j) Watch_ViewTau =
{
	return c - (rec_wt_vkoff[j] + rec_wt_vksl[j] * (c - rec_wt_vkc0[j]));
};

// The line after vj in its span, if any.  Its tau is stof of the line (cltime
// leads it); the angles are read once the bracket settles.
void() Watch_ViewNext =
{
	local float nl, nk;

	nl = rec_wt_vj + 1;
	nk = rec_wt_vjk;
	if (nl > rec_wt_vkend[nk])
	{
		rec_wt_vnl = -1;
		if (nk + 1 >= rec_wt_vkn)
			return;
		if (rec_wt_vkbrk[nk + 1])
			return;
		nk = nk + 1;
		nl = rec_wt_vkline[nk];
	}
	rec_wt_vnl = nl;
	rec_wt_vnk = nk;
	rec_wt_vnt = Watch_ViewTau(stof(bufstr_get(rec_wt_view, nl)), nk);
};

// Put vj on knot j's last indexed line at or before T, else its first line.
void(float j, float T) Watch_ViewStart =
{
	local float i, ln;

	ln = rec_wt_vkline[j];
	for (i = 0; i < rec_wt_vxn; i = i + 1)
	{
		if (rec_wt_vxline[i] > rec_wt_vkend[j])
			break;
		if (rec_wt_vxline[i] > ln)
		if (Watch_ViewTau(rec_wt_vxc[i], j) <= T)
			ln = rec_wt_vxline[i];
	}
	rec_wt_vj   = ln;
	rec_wt_vjk  = j;
	rec_wt_vjt  = Watch_ViewTau(stof(bufstr_get(rec_wt_view, ln)), j);
	rec_wt_vjl  = -1;
	rec_wt_vnal = -1;
	Watch_ViewNext();
};

/*
  Pitch, yaw and keys for rec_wt_time from the .view; FALSE where no knot covers
  it (the approach, a ghost window, a gap), and the caller uses the .rec.  A knot
  is held 2 ticks past its edges.  Keys come from line vj.
*/
float() Watch_ViewAngles =
{
	local float T, j, f;
	local vector ang;

	T = rec_wt_time;
	if (rec_wt_view < 1 || rec_wt_vkn < 1 || T < 0)
		return FALSE;

	j = rec_wt_vkc;
	if (j >= rec_wt_vkn)
		j = 0;
	while (j + 1 < rec_wt_vkn)
	{
		if (rec_wt_vkc0[j + 1] - rec_wt_vkoff[j + 1] > T)
			break;
		j = j + 1;
	}
	while (j > 0)
	{
		if (rec_wt_vkc0[j] - rec_wt_vkoff[j] <= T)
			break;
		j = j - 1;
	}
	rec_wt_vkc = j;

	if (T < rec_wt_vkc0[j] - rec_wt_vkoff[j] - 2 * rec_wt_tickrate)
		return FALSE;
	if (T > rec_wt_vkc1[j] - rec_wt_vkoff[j] + 2 * rec_wt_tickrate)
	{
		if (j + 1 >= rec_wt_vkn)
			return FALSE;
		if (rec_wt_vkbrk[j + 1])
			return FALSE;
	}

	// Walk on from the cursor when it is in knot j, or in the same span's j-1
	// and not past T; otherwise start over inside knot j.
	if (rec_wt_vj < 0)
		Watch_ViewStart(j, T);
	else if (rec_wt_vjk != j && (rec_wt_vjk != j - 1 || rec_wt_vkbrk[j]))
		Watch_ViewStart(j, T);
	else if (rec_wt_vjt > T && rec_wt_vj != rec_wt_vkline[rec_wt_vjk])
		Watch_ViewStart(j, T);

	while (rec_wt_vnl >= 0)
	{
		if (rec_wt_vnt > T)
			break;
		rec_wt_vj  = rec_wt_vnl;
		rec_wt_vjk = rec_wt_vnk;
		rec_wt_vjt = rec_wt_vnt;
		if (rec_wt_vnal == rec_wt_vnl)
		{
			rec_wt_vja    = rec_wt_vna;
			rec_wt_vjkeys = rec_wt_vnkeys;
			rec_wt_vjl    = rec_wt_vj;
		}
		Watch_ViewNext();
	}

	if (rec_wt_vjl != rec_wt_vj)
	{
		tokenize(bufstr_get(rec_wt_view, rec_wt_vj));
		rec_wt_vja    = [stof(argv(WT_V_PITCH)), stof(argv(WT_V_YAW)), 0];
		rec_wt_vjkeys = stof(argv(WT_V_KEYS));
		rec_wt_vjl    = rec_wt_vj;
	}
	if (rec_wt_vnl >= 0)
	if (rec_wt_vnal != rec_wt_vnl)
	{
		tokenize(bufstr_get(rec_wt_view, rec_wt_vnl));
		rec_wt_vna    = [stof(argv(WT_V_PITCH)), stof(argv(WT_V_YAW)), 0];
		rec_wt_vnkeys = stof(argv(WT_V_KEYS));
		rec_wt_vnal   = rec_wt_vnl;
	}

	ang = rec_wt_vja;
	if (rec_wt_vnl >= 0)
	if (fabs(Interp_Arc(rec_wt_vja_x, rec_wt_vna_x)) <= WT_ASNAP)
	if (fabs(Interp_Arc(rec_wt_vja_y, rec_wt_vna_y)) <= WT_ASNAP)
	{
		f = 0;
		if (rec_wt_vnt > rec_wt_vjt)
			f = (T - rec_wt_vjt) / (rec_wt_vnt - rec_wt_vjt);
		if (f < 0) f = 0;
		if (f > 1) f = 1;
		ang = Interp_View(rec_wt_vja, rec_wt_vna, f);
	}
	// P1730: a damaged sidecar angle (a local .view is not validated) leaves this frame to the .rec's angles
	if (!(fabs(ang_x) < 16777216 && fabs(ang_y) < 16777216))
		return FALSE;
	rec_wt_pitch = ang_x;
	rec_wt_yaw   = Interp_Wrap(ang_y);
	rec_wt_keys  = rec_wt_vjkeys;
	rec_wt_psrel = (rec_wt_vjkeys & FSI_PSREL) ? TRUE : FALSE;
	return TRUE;
};

// v is off the way from a to b by more than WT_VFAR each side.  A well placed flick's angles lie on the way.
#define WT_VFAR 20
float(float a, float b, float v) Watch_OffWay =
{
	return fabs(Interp_Arc(a, v)) + fabs(Interp_Arc(v, b)) - fabs(Interp_Arc(a, b)) > 2 * WT_VFAR;
};

/*
  P1953: the view disagrees with both ends of the .rec's interval, beside a teleport.
  That turns the body at a tick and the player's view up to a tick to either side of
  it (later, unpredicted), which drew one place with the other's view.  Nowhere else:
  a ping that moves mid-run would make the camera jump between the two.
*/
float() Watch_ViewFar =
{
	local float k, d;

	if (rec_wt_ctb - rec_wt_cta > 3 * rec_wt_tickrate)
		return FALSE;
	for (k = max(rec_wt_snc - 1, 0); k < rec_wt_snn && k <= rec_wt_snc; k = k + 1)
	{
		d = rec_wt_time - rec_wt_snt[k];        // the sample before it
		if (d > -2 * rec_wt_tickrate && d < 5 * rec_wt_tickrate)    // it lands up to 3 ticks after that
			break;
	}
	if (k >= rec_wt_snn || k > rec_wt_snc)
		return FALSE;
	if (!Watch_OffWay(rec_wt_cpa_x, rec_wt_cpb_x, rec_wt_pitch))
	if (!Watch_OffWay(rec_wt_cpa_y, rec_wt_cpb_y, rec_wt_yaw))
		return FALSE;
	rec_wt_vguard = rec_wt_vguard + 1;
	return TRUE;
};

// The recording's frame rate at the cursor, for `run fps now`.
float() Watch_ViewHz =
{
	if (!rec_wt_asrc || rec_wt_vnl < 0)
		return 0;
	if (rec_wt_vnt <= rec_wt_vjt)
		return 0;
	return 1 / (rec_wt_vnt - rec_wt_vjt);
};

/*
  Rebuild the split list for a playback position.

  Wholesale rather than incrementally, because a scrub can move the clock in
  either direction by any amount and an edge detector run backwards would push a
  row for every stage the run had not reached yet.  Each row's speed and energy
  come from the .rec at THAT ROW'S OWN tick, which is why Timer_SplitsPushAt
  exists -- sampling them here would stamp twelve rows with the speed at the
  seek target.
*/
void(float ntick) Watch_Splits =
{
	local float i, save_r, save_n, sp, en, gravity, fin;
	local vector o, v;

	// Nothing to do on the common case: playing forward with no new event.
	// The finish row is tracked separately because it is not one of them -- the
	// clock passing the end changes nothing about the event count, so testing
	// that alone would mean the finish row could never appear.
	i = 0;
	for (; i < rec_wt_evn; i = i + 1)
		if (rec_wt_evtick[i] > ntick)
			break;

	fin = FALSE;
	if (rec_wt_endticks > 0)
	if (!rec_wt_abandon)                // Patch 395: an abandoned run never finished
	if (ntick >= rec_wt_endticks)
		fin = TRUE;

	if (i == rec_wt_evshown)
	if (fin == rec_wt_evfin)
		return;

	save_r = rec_wt_rcur;
	save_n = rec_wt_rnext;

	gravity = serverkeyfloat("sv_gravity");
	if (gravity < 1) gravity = 800;

	Timer_SplitsClear();
	rec_wt_evshown = i;
	rec_wt_evfin   = fin;

	for (i = 0; i < rec_wt_evshown; i = i + 1)
	{
		Watch_RecSeek(rec_wt_evtick[i] * rec_wt_tickrate);
		if (rec_wt_rcur < rec_wt_rec0)
			continue;

		tokenize(bufstr_get(rec_wt_rec, rec_wt_rcur));
		o_x = stof(argv(WT_C_ORG + 0));
		o_y = stof(argv(WT_C_ORG + 1));
		o_z = stof(argv(WT_C_ORG + 2));
		v_x = stof(argv(WT_C_VEL + 0));
		v_y = stof(argv(WT_C_VEL + 1));
		v_z = stof(argv(WT_C_VEL + 2));

		sp = vlen([v_x, v_y, 0]);

		/*
		  BUILD 39: RELATIVE, like the live path, because it is the same column.

		  HUD_SplitSample pushes Strafe_Energy(...) - HUD_EnergyRef() and this
		  pushed the raw absolute, into rows Timer_SplitsPushAt shares between
		  them.  Same list, same label, two different quantities -- a replay's
		  split energies were larger than the live ones by the whole height of
		  the anchor, which on a descending map is most of the map.

		  WHAT THIS APPROXIMATES, said out loud.  Watch_Splits rebuilds the whole
		  list at the CURRENT playback position, so every row gets the reference
		  in force now rather than the one in force at its own tick.  At
		  hud_energy_ref 0 the anchor is the leg's start zone and that is exact
		  for a whole leg.  At 1 it is the last jump and it is not, and the
		  honest reading of the column becomes "energy above the reference you
		  are looking at".  Replaying the anchor machine forward to each row's
		  tick means a second driver for HUD_UpdateJumpRef, which is more
		  machinery than this bug is worth.
		*/
		en = Strafe_Energy(o, v, gravity) - HUD_EnergyRef();

		// Zero delta: the archive holds one PB per leg and no per-split table,
		// so there is nothing on disk to compare a replayed split against.  A
		// row with no delta draws its own time, which is the honest answer.
		Timer_SplitsPushAt(rec_wt_evkind[i], rec_wt_evseg[i],
		                   rec_wt_evtick[i], 0, sp, en);
	}

	// The finish row, once the clock is past the end.
	if (fin)
	{
		Watch_RecSeek(rec_wt_t1);
		if (rec_wt_rcur >= rec_wt_rec0)
		{
			tokenize(bufstr_get(rec_wt_rec, rec_wt_rcur));
			o_x = stof(argv(WT_C_ORG + 0));
			o_y = stof(argv(WT_C_ORG + 1));
			o_z = stof(argv(WT_C_ORG + 2));
			v_x = stof(argv(WT_C_VEL + 0));
			v_y = stof(argv(WT_C_VEL + 1));
			v_z = stof(argv(WT_C_VEL + 2));
			Timer_SplitsPushAt(SPK_FINISH, -1, rec_wt_endticks, 0,
			                   vlen([v_x, v_y, 0]),
			                   // Build 39: relative, like every other row -- see above.
			                   Strafe_Energy(o, v, gravity) - HUD_EnergyRef());
		}
	}

	rec_wt_rcur  = save_r;
	rec_wt_rnext = save_n;
};

/*
===========================================================================
  The segment column and the board readout

  Everything here is a TABLE LOOKUP at draw time.  The work happened once, in
  Watch_BuildSeq, for the reason the file header gives: the machine that produces
  these rows is an accumulator and a scrub runs its clock backwards.
===========================================================================
*/

/*
  Called from inside Seq_Push during the build pass -- see the hook there.

  `merged` means Seq_Push rewrote the last row rather than appending one, which
  from outside is indistinguishable from a scroll (seq_n moves for neither).  The
  history mirrors that by stepping back one and rewriting, so a merged ramp is
  one entry here exactly as it is one row there.
*/
void(float merged) Watch_SeqRow =
{
	local float p;

	if (seq_n < 1)
		return;
	p = seq_n - 1;

	if (merged)
	if (rec_wt_sqn > 0)
		rec_wt_sqn = rec_wt_sqn - 1;

	if (rec_wt_sqn >= WT_SQMAX)
	{
		rec_wt_sqover = rec_wt_sqover + 1;
		return;
	}

	rec_wt_sqkind[rec_wt_sqn] = seq_kind[p];
	rec_wt_sqgain[rec_wt_sqn] = seq_gain[p];
	rec_wt_sqde  [rec_wt_sqn] = seq_de[p];
	rec_wt_sqemax[rec_wt_sqn] = seq_emax[p];
	rec_wt_sqdur [rec_wt_sqn] = seq_dur[p];
	rec_wt_sqpct [rec_wt_sqn] = seq_pct[p];
	rec_wt_sqlau [rec_wt_sqn] = seq_launch[p];
	rec_wt_sqtick[rec_wt_sqn] = rec_wt_sqbuildtick;
	// Patch 343.  Read from row p like every column above, which is what makes a
	// MERGE right for free: the decrement above points rec_wt_sqn back at the row
	// being rewritten, and Seq_Push has already put the later half's answer in
	// seq_eend[p] / seq_sub[p] (both are plain assignments there, not sums).
	rec_wt_sqeend[rec_wt_sqn] = seq_eend[p];
	rec_wt_sqsub [rec_wt_sqn] = seq_sub[p];
	rec_wt_sqn = rec_wt_sqn + 1;
};

// Put the player's own column somewhere safe, and give it back.  Its own arrays
// rather than seq_mk_*; see the declaration for why that is not tidiness.
void() Watch_SeqSave =
{
	local float i;

	if (rec_wt_svheld)
		return;                     // already out; a second replay must not eat it

	rec_wt_svn         = seq_n;
	rec_wt_svhaslaunch = seq_haslaunch;
	for (i = 0; i < seq_n; i = i + 1)
	{
		rec_wt_svkind[i] = seq_kind[i];
		rec_wt_svgain[i] = seq_gain[i];
		rec_wt_svde  [i] = seq_de[i];
		rec_wt_svemax[i] = seq_emax[i];
		rec_wt_svdur [i] = seq_dur[i];
		rec_wt_svpct [i] = seq_pct[i];
		rec_wt_svlau [i] = seq_launch[i];
		rec_wt_sveend[i] = seq_eend[i];         // build 86, and see the decls
		rec_wt_svsub [i] = seq_sub[i];
		rec_wt_sveref[i] = seq_eref[i];
	}
	rec_wt_svheld = TRUE;
};

void() Watch_SeqRestore =
{
	local float i;

	if (!rec_wt_svheld)
		return;
	rec_wt_svheld = FALSE;

	seq_n         = rec_wt_svn;
	seq_haslaunch = rec_wt_svhaslaunch;
	seq_fadeat    = 0;
	for (i = 0; i < rec_wt_svn; i = i + 1)
	{
		seq_kind[i]   = rec_wt_svkind[i];
		seq_gain[i]   = rec_wt_svgain[i];
		seq_de[i]     = rec_wt_svde[i];
		seq_emax[i]   = rec_wt_svemax[i];
		seq_dur[i]    = rec_wt_svdur[i];
		seq_pct[i]    = rec_wt_svpct[i];
		seq_launch[i] = rec_wt_svlau[i];
		seq_eend[i]   = rec_wt_sveend[i];       // build 86, and see the decls
		seq_sub[i]    = rec_wt_svsub[i];
		seq_eref[i]   = rec_wt_sveref[i];
	}

	/*
	  Consumed, exactly as Seq_Unmark consumes it and for the same reason: the
	  player's timer has been running the whole time the replay was up, so the
	  next Seq_Frame would see a state change it never saw the start of and read
	  it as a new run -- taking the list we just restored straight back off.
	*/
	seq_laststate = getstatf(STAT_FS_TIMERSTATE);

	// The open segment belongs to a machine that has not run for however long the
	// replay was up, and its e0 was measured before it.  Same call a save-load
	// makes, for the same reason.
	Board_Warped();
	// Patch 631: and the build pass left ITS board counter and ride flag behind,
	// so the first live frame read the difference as a board and a leave: the
	// Board panel showed the player's last board again, on whatever map.
	Board_ResetContact();
};

/*
  Run the REAL segment machine over the file, once.

  Not a second copy of Board_Frame -- that is the thing that rots, and this
  project has said so about the HUD twice already.  The overrides in cl_board.qc
  exist so that one implementation can be fed from two places.

  WALKED LINEARLY rather than through the coarse index, because a `board` record
  is written immediately BEFORE the sample of the tick it happened on and the
  machine needs them in that order.  The file is already in memory; this is one
  tokenize per line and about six thousand of them on an eighty-second run.

  Only for v4.  A v3 file has no ramp contact to feed it, and running the machine
  on `riding = 0` would produce a column of pure air rows -- confidently wrong,
  which is worse than the empty column build 23 shipped.
*/
/*
  Patch 750: an import's stage and checkpoint crossings, by SV_ZoneScan's and the
  timer's rule.  Each move is swept with its hull against every region in table order
  (run_zone_hull 1, run_zone_swept 1; across a teleport only where it landed).  The
  first END touched (P1561: this track's covered END first), else the first STAGE, is the tick's event: a split only when it
  is this track's next stage of a whole run, and an END of the track ends the job.
  The first CHECKPOINT touched counts on a change of region when it is this track's
  and further on.  The tick is the sample's.  Waits for the zone table.

  P2753: a slice of `ms` (0: all of it).  An open runs it first (Watch_MakeStep), so the
  line and the column are built once, with the failed attempts known; it used to follow
  playback, and the frame that ended it built both again (0.3 s more for an 8-minute run).
  rec_wt_zb: each region's bounds widened by the hull and a unit; a move with both ends
  past one side of them cannot touch it, and that settles nearly every one without a call.
*/
void(float ms) Watch_ZoneEvents =
{
	local float i, k, n, z, c, t, fl, far, ty, ez, cp, hit, tk, at;
	local vector o, v, mx, hn, hx;
	local string s;

	if (rec_wt_zon != 1 || zone_count <= 0)
		return;
	if (rec_wt_zn < 0)
	{
		if (!rec_wt_zl)
			rec_wt_zl = memalloc(sizeof(float) * ZONE_MAX);
		rec_wt_zn = 0;
		for (z = 0; z < zone_count; z = z + 1)
			if (zone_type[z] == ZONE_END || zone_type[z] == ZONE_STAGE
			    || zone_type[z] == ZONE_CHECKPOINT)
			{
				rec_wt_zl[rec_wt_zn] = z;
				rec_wt_zn = rec_wt_zn + 1;
			}
		rec_wt_zcz = -1;
		wt_fseg = rec_wt_zseg;      // Patch 820: pass one's span state, which it left closed
		wt_fent = wt_frest = wt_fss = -1;
		wt_zsz = -1;
		wt_zarm = wt_zhold = FALSE;
	}
	if (!rec_wt_zb)
		rec_wt_zb = memalloc(sizeof(float) * ZONE_MAX * 6);
	hn = PM_HULL_MINS;
	hx = PM_HULL_MAXS;
	for (n = 0; n < rec_wt_zn; n = n + 1)      // each call: the table can be edited under a replay
	{
		z = rec_wt_zl[n];
		k = n * 6;
		v = zone_zmins[z];
		rec_wt_zb[k]     = v_x - hx_x - 1;
		rec_wt_zb[k + 1] = v_y - hx_y - 1;
		rec_wt_zb[k + 2] = zone_bottom[z] - hx_z - 1;
		v = zone_zmaxs[z];
		rec_wt_zb[k + 3] = v_x - hn_x + 1;
		rec_wt_zb[k + 4] = v_y - hn_y + 1;
		rec_wt_zb[k + 5] = zone_top[z] - hn_z + 1;
	}
	at = gettime(2);
	while (rec_wt_zat < rec_wt_recn && rec_wt_zon == 1)
	{
		i = rec_wt_zat;
		if (ms)
		if (!(i & (WM_CHECK - 1)))
		if (gettime(2) - at > ms * 0.001)
			break;
		rec_wt_zat = i + 1;
		s = bufstr_get(rec_wt_rec, i);
		c = str2chr(s, 0);
		if (c != 45 && (c < 48 || c > 57))
			continue;
		tokenize(s);
		t  = stof(argv(WT_C_T));
		o  = [stof(argv(WT_C_ORG)), stof(argv(WT_C_ORG + 1)), stof(argv(WT_C_ORG + 2))];
		v  = [stof(argv(WT_C_VEL)), stof(argv(WT_C_VEL + 1)), stof(argv(WT_C_VEL + 2))];
		fl = stof(argv(WT_C_FLAGS));
		mx = (fl & WT_F_DUCKED) ? PM_DUCK_MAXS : PM_HULL_MAXS;
		far = (vlen(o - rec_wt_zpo) > vlen(v) * rec_wt_tickrate * 2 + 64);
		if (rec_wt_zhave)
		if (t >= 0)                 // the pad before the start is not the run
		{
			ez = cp = -1;
			for (n = 0; n < rec_wt_zn; n = n + 1)
			{
				k = n * 6;
				if (o_x < rec_wt_zb[k])     if (rec_wt_zpo_x < rec_wt_zb[k])     continue;
				if (o_x > rec_wt_zb[k + 3]) if (rec_wt_zpo_x > rec_wt_zb[k + 3]) continue;
				if (o_y < rec_wt_zb[k + 1]) if (rec_wt_zpo_y < rec_wt_zb[k + 1]) continue;
				if (o_y > rec_wt_zb[k + 4]) if (rec_wt_zpo_y > rec_wt_zb[k + 4]) continue;
				if (o_z < rec_wt_zb[k + 2]) if (rec_wt_zpo_z < rec_wt_zb[k + 2]) continue;
				if (o_z > rec_wt_zb[k + 5]) if (rec_wt_zpo_z > rec_wt_zb[k + 5]) continue;
				z = rec_wt_zl[n];
				ty = zone_type[z];
				if (ty == ZONE_CHECKPOINT)
				{
					if (cp >= 0)
						continue;
				}
				else if (ty == ZONE_END)
				{
					// P1561: as SV_ZoneScan, the replay's own track's covered END outranks another's
					if (ez >= 0)
					if (zone_type[ez] == ZONE_END)
					if (zone_track[z] != rec_wt_track || !zone_ecov[z] || (zone_track[ez] == rec_wt_track && zone_ecov[ez]))
						continue;
				}
				else if (ez >= 0)
					continue;
				if (far)
					hit = Zone_BoxInside(z, o, PM_HULL_MINS, mx);
				else
					hit = Zone_BoxSwept(z, rec_wt_zpo, o, PM_HULL_MINS, mx);
				if (!hit)
					continue;
				if (ty == ZONE_CHECKPOINT)
					cp = z;
				else
					ez = z;
			}
			// Nested: QC's && reads both sides, and zone_track[-1] is a VM error.
			tk = rint(t / rec_wt_tickrate);
			if (ez >= 0)
			if (zone_track[ez] == rec_wt_track)
			{
				if (zone_type[ez] == ZONE_END)
					rec_wt_zon = 2;     // finished: nothing after the end is timed
				else if (rec_wt_leg <= 0)       // a stage run's next box is its finish
				if (zone_seg[ez] == rec_wt_zseg + 1)
				if (rec_wt_evn < WT_EVMAX)
				{
					rec_wt_evkind[rec_wt_evn] = SPK_STAGE;
					rec_wt_evseg[rec_wt_evn]  = zone_seg[ez];
					rec_wt_evtick[rec_wt_evn] = tk;
					rec_wt_evn = rec_wt_evn + 1;
					rec_wt_zseg = zone_seg[ez];
					Watch_FailClose(-1, FALSE);     // Patch 820: as pass one's `stage`
					wt_fseg = rec_wt_zseg;
					wt_fent = tk;
					wt_zarm = TRUE;                 // SV_StageOpen
					wt_zhold = FALSE;
					wt_zsz = -1;                    // SV_StageZone: by identity, first in the table
					for (z = 0; z < zone_count; z = z + 1)
						if (zone_type[z] == ZONE_STAGE)
						if (zone_track[z] == rec_wt_track)
						if (zone_seg[z] == rec_wt_zseg)
						if (wt_zsz < 0)
							wt_zsz = z;
				}
			}
			/*
			  Patch 820: an import's attempts, which it has no records of, by
			  SV_TimerFrame's stage machine (whole runs, past stage 1): armed, in the
			  box (a point test) holds; leaving after a hold is a `stagestart`; not
			  even touching it disarms; back in it disarmed is a `restart`, which
			  re-arms.  Spans as pass one's (rec_wt_ft0), and rec_wt_la for windows.
			*/
			if (wt_zsz >= 0)
			if (rec_wt_zon == 1)
			{
				if (wt_zarm)
				{
					if (Zone_PointInside(wt_zsz, o))
						wt_zhold = TRUE;
					else if (wt_zhold)
					{
						if (wt_frest >= 0)
							wt_fss = tk;
						if (wt_fseg < WT_STGMAX)
							rec_wt_la[wt_fseg] = tk;
						wt_zarm = wt_zhold = FALSE;
					}
					else
					{
						if (far)
							hit = Zone_BoxInside(wt_zsz, o, PM_HULL_MINS, mx);
						else
							hit = Zone_BoxSwept(wt_zsz, rec_wt_zpo, o, PM_HULL_MINS, mx);
						if (!hit)
							wt_zarm = FALSE;    // flown through
					}
				}
				else if (Zone_PointInside(wt_zsz, o))
				{
					wt_frest = tk;
					wt_fss = -1;
					if (wt_fseg < WT_STGMAX)
						rec_wt_la[wt_fseg] = tk;
					wt_zarm = TRUE;
					wt_zhold = FALSE;
				}
			}
			if (rec_wt_zon == 1)
			if (cp != rec_wt_zcz)
			{
				if (cp >= 0)
				if (zone_track[cp] == rec_wt_track)
				if (zone_cp[cp] > rec_wt_zcp)
				if (rec_wt_evn < WT_EVMAX)
				{
					rec_wt_evkind[rec_wt_evn] = SPK_CP;
					rec_wt_evseg[rec_wt_evn]  = zone_cp[cp];
					rec_wt_evtick[rec_wt_evn] = rint(t / rec_wt_tickrate);
					rec_wt_evn = rec_wt_evn + 1;
					rec_wt_zcp = zone_cp[cp];
				}
				rec_wt_zcz = cp;
			}
		}
		rec_wt_zpo = o;
		rec_wt_zhave = TRUE;
	}
	if (rec_wt_zat >= rec_wt_recn)
		rec_wt_zon = 2;
	if (rec_wt_zon == 2)            // Patch 820: the pass's last call
	{
		Watch_FailClose(-1, FALSE);
		if (rec_wt_ftn > 0)
		if (rec_wt_ftline == 0)
			rec_wt_ftline = -1;     // built before the spans were known: the frame rebuilds it
	}
};

string(vector v) Watch_V5 = { return sprintf("%.5f %.5f %.5f", v_x, v_y, v_z); };

// Patch 750: the face an inferred board met: traced along the clip the velocity shows
// (this sample's against the last one's plus a tick of gravity); '0 0 0' where the map
// has no ramp face there.
vector(vector o, vector v, vector pv, float dt, float gravity, float ducked) Watch_BoardPlane =
{
	local vector n;

	n = v - pv + [0, 0, gravity * dt];
	if (vlen(n) < 1)
		return '0 0 0';
	n = normalize(n);
	if (Line_OnRamp(o, n, ducked) <= 0)
		return '0 0 0';
	if (ln_hitn * n < 0.5)
		return '0 0 0';
	return ln_hitn;
};

// P2753: in the three parts Watch_ScanRange has.  Not begun (no v4 file): nothing to do.
float  wm_seq;
float  wm_bk, wm_bi, wm_pendb, wm_gravity;
float  wm_lastc, wm_pt, wm_havep, wm_wantb;
vector wm_pvel;

void() Watch_SeqBegin =
{
	local float i, t;

	wm_seq = FALSE;

	rec_wt_sqn      = 0;
	rec_wt_sqover   = 0;
	rec_wt_sqshown  = -1;
	rec_wt_bdshown  = -2;            // -1 is "before the first board", a real state

	board_time = leave_time = 0;    // Patch 750: none of the last file's, v3 or not
	if (!rec_wt_v4 || rec_wt_rec < 1)
		return;

	if (!rec_wt_sqkind)
	{
		rec_wt_sqkind = memalloc(sizeof(float) * WT_SQMAX);
		rec_wt_sqgain = memalloc(sizeof(float) * WT_SQMAX);
		rec_wt_sqde = memalloc(sizeof(float) * WT_SQMAX);
		rec_wt_sqemax = memalloc(sizeof(float) * WT_SQMAX);
		rec_wt_sqdur = memalloc(sizeof(float) * WT_SQMAX);
		rec_wt_sqpct = memalloc(sizeof(float) * WT_SQMAX);
		rec_wt_sqlau = memalloc(sizeof(float) * WT_SQMAX);
		rec_wt_sqtick = memalloc(sizeof(float) * WT_SQMAX);
		rec_wt_sqeend = memalloc(sizeof(float) * WT_SQMAX);
		rec_wt_sqsub = memalloc(sizeof(float) * WT_SQMAX);
	}

	Watch_SeqSave();

	wm_seq         = TRUE;
	rec_wt_build   = TRUE;
	board_ov_tick = rec_wt_tickrate;    // Patch 473
	board_ov_seq  = 0;
	board_ov_bnorm = board_ov_bvel = '0 0 0';
	board_ov_now  = rec_wt_bt0;
	board_now     = rec_wt_bt0;

	// Patch 431: over Watch_ScanRange's range.  A cut takes the board in force at
	// its first sample from the table (its record may be lines before).
	if (rec_wt_bt0 > rec_wt_t0)
	{
		t = stof(bufstr_get(rec_wt_rec, rec_wt_bline));
		for (i = 0; i < rec_wt_bdn_n; i = i + 1)
		{
			if (rec_wt_bdt[i] >= t)
				break;
			board_ov_seq   = rec_wt_bdc[i];
			board_ov_bnorm = rec_wt_bdn[i];
			board_ov_bvel  = rec_wt_bdv[i];
		}
	}

	// Board_ResetRun and NOT Board_Clear: the latter also invalidates the
	// save-lock snapshot, which belongs to the player's own save and has nothing
	// to do with the file being read.  See the split in cl_board.qc.
	Board_ResetRun();

	if (!rec_wt_bde)
		rec_wt_bde = memalloc(sizeof(float) * WT_BDMAX);
	for (i = 0; i < WT_BDMAX; i = i + 1)
		rec_wt_bde[i] = WT_NOLEVEL;
	wm_bi = 0;
	wm_pendb = -1;
	wm_gravity = serverkeyfloat("sv_gravity");
	if (wm_gravity < 1) wm_gravity = 800;

	// Patch 750: the leaves, and an import's boards (rec_wt_bdinfer), are made here.
	if (!rec_wt_lvt)
	{
		rec_wt_lvt = memalloc(sizeof(float) * WT_BDMAX);
		rec_wt_lvs = memalloc(sizeof(float) * WT_BDMAX);
		rec_wt_lve = memalloc(sizeof(float) * WT_BDMAX);
	}
	rec_wt_lvn = 0;
	rec_wt_lvover = 0;
	rec_wt_gndn = 0;
	rec_wt_lvshown = -2;
	if (rec_wt_bdinfer)
	{
		rec_wt_bdn_n = 0;
		rec_wt_bdover = 0;
		rec_wt_bdnoplane = 0;
	}
	wm_lastc = -999;
	wm_wantb = 0;
	wm_havep = FALSE;
	wm_pt = 0;
	wm_pvel = '0 0 0';

	wm_bk = 0;
	wm_i = rec_wt_bline;
	rec_wt_build = FALSE;
};

// TRUE when the range is walked; FALSE when `ms` ran out first.
float(float ms) Watch_SeqLines =
{
	local float i, fl, n, t, c, at;
	local float lvwas, sk, sv, broke;    // Patch 750
	local vector org, vel, bn, bv;
	local string s;

	if (!wm_seq)
		return TRUE;
	at = gettime(2);
	rec_wt_build = TRUE;                // for this call only: the live frame between two must not see it
	board_now = board_ov_now;           // which that frame set to its own clock
	for (i = wm_i; i < rec_wt_recn; i = i + 1)
	{
		if (ms)
		if (!(i & (WM_CHECK - 1)))
		if (gettime(2) - at > ms * 0.001)
		{
			wm_i = i;
			rec_wt_build = FALSE;
			return FALSE;
		}
		s = bufstr_get(rec_wt_rec, i);

		c = str2chr(s, 0);
		if (c != 45 && (c < 48 || c > 57))          // FS_IsSample, inline
		{
			if (c == 98)                            // 'b'
			if (substring(s, 0, 6) == "board ")
			{
				n = tokenize(s);
				if (n >= 9)
				{
					board_ov_seq   = stof(argv(2));
					board_ov_bnorm = [stof(argv(3)), stof(argv(4)), stof(argv(5))];
					board_ov_bvel  = [stof(argv(6)), stof(argv(7)), stof(argv(8))];

					// Its row of the table: the same two strings, so equal floats.
					t = stof(argv(1));
					wm_pendb = -1;
					while (wm_bi < rec_wt_bdn_n)
					{
						if (rec_wt_bdt[wm_bi] == t)
						if (rec_wt_bdc[wm_bi] == board_ov_seq)
						{
							wm_pendb = wm_bi;
							break;
						}
						wm_bi = wm_bi + 1;
					}
				}
			}
			continue;
		}

		tokenize(s);
		board_ov_now    = stof(argv(WT_C_T));
		fl              = Watch_Flags(i);
		board_ov_riding = (fl & (WT_F_RAMP | WT_F_RAMPI)) ? TRUE : FALSE;

		org = [stof(argv(WT_C_ORG + 0)), stof(argv(WT_C_ORG + 1)),
		       stof(argv(WT_C_ORG + 2))];
		vel = [stof(argv(WT_C_VEL + 0)), stof(argv(WT_C_VEL + 1)),
		       stof(argv(WT_C_VEL + 2))];

		// The tick a row pushed on this sample belongs to.  Below zero it is
		// padding, which the clock has not started for; clamped so the whole
		// approach reads as tick 0 rather than as negative ticks the split list
		// and the scrub bar would have to special-case.
		rec_wt_sqbuildtick = floor(board_ov_now / rec_wt_tickrate);
		if (rec_wt_sqbuildtick < 0)
			rec_wt_sqbuildtick = 0;

		// Where the scan broke the line, the segment machine is told (see
		// Board_LineBroke).  bhop_monster_jam: a 154 u teleport 0.06 s after a
		// ramp's last contact left a row starting 0.02 s past it, at no mark.
		while (wm_bk < rec_wt_bkln)
		{
			if (rec_wt_bkl[wm_bk] >= i)
				break;
			wm_bk = wm_bk + 1;
		}
		broke = FALSE;
		if (wm_bk < rec_wt_bkln)
		if (rec_wt_bkl[wm_bk] == i)
		{
			Board_LineBroke();
			broke = TRUE;
		}
		if (fl & WT_F_ONGROUND)
			rec_wt_gndn = rec_wt_gndn + 1;

		if (rec_wt_bdinfer)
		{
			// A ride's board is looked for on its first three samples (a crease or a
			// face the trace misses on the first); never across a teleport.
			if (board_ov_riding)
			{
				if (board_ov_now - wm_lastc > RAMP_GAP)
					wm_wantb = 3;
				wm_lastc = board_ov_now;
			}
			if (wm_wantb > 0)
			if (board_ov_riding)
			if (wm_havep)
			if (!broke)
			{
				bn = Watch_BoardPlane(org, vel, wm_pvel, board_ov_now - wm_pt, wm_gravity, fl & WT_F_DUCKED);
				wm_wantb = wm_wantb - 1;
				if (bn == '0 0 0')
				{
					if (!wm_wantb)
						rec_wt_bdnoplane = rec_wt_bdnoplane + 1;
				}
				else if (rec_wt_bdn_n >= WT_BDMAX)
				{
					rec_wt_bdover = rec_wt_bdover + 1;
					wm_wantb = 0;
				}
				else
				{
					wm_wantb = 0;
					// In the plane as sampled; into it as the last sample, a tick on.
					bv = vel - bn * (vel * bn)
					   + bn * min(0, (wm_pvel - [0, 0, wm_gravity * (board_ov_now - wm_pt)]) * bn);
					board_ov_seq   = board_ov_seq + 1;
					board_ov_bnorm = bn;
					board_ov_bvel  = bv;
					rec_wt_bdt[rec_wt_bdn_n] = board_ov_now;
					rec_wt_bdc[rec_wt_bdn_n] = board_ov_seq;
					rec_wt_bdn[rec_wt_bdn_n] = bn;
					rec_wt_bdv[rec_wt_bdn_n] = bv;
					wm_pendb = rec_wt_bdn_n;
					rec_wt_bdn_n = rec_wt_bdn_n + 1;
				}
			}
		}

		// The sample of the tick the board happened on: what Board_Frame stamps
		// live (board_ein), here for every board whether or not it is graded.
		if (wm_pendb >= 0)
		{
			rec_wt_bde[wm_pendb] = Strafe_Energy(org, vel, wm_gravity)
			                  + Board_StepE(board_ov_bvel, board_ov_bnorm);
			wm_pendb = -1;
		}

		lvwas = leave_time;
		sk = seg_kind;
		sv = seg_valid;
		Board_Frame(org, vel, (fl & WT_F_ONGROUND) ? TRUE : FALSE);
		// Patch 750: a leave edge, kept with the level Board_Frame's leave reads.
		if (leave_time != lvwas)
		if (rec_wt_lvn >= WT_BDMAX)
			rec_wt_lvover = rec_wt_lvover + 1;
		else
		{
			rec_wt_lvt[rec_wt_lvn] = leave_time;
			rec_wt_lvs[rec_wt_lvn] = leave_speed;
			rec_wt_lve[rec_wt_lvn] = (sk == SEG_RAMP && sv) ? Strafe_Energy(org, vel, wm_gravity)
			                                                  : WT_NOLEVEL;
			rec_wt_lvn = rec_wt_lvn + 1;
		}
		wm_pvel = vel;
		wm_pt = board_ov_now;
		wm_havep = TRUE;
		if (board_ov_now > rec_wt_bt1)
			break;                  // Patch 431: the sample that closes the range
	}
	rec_wt_build = FALSE;
	return TRUE;
};

void() Watch_SeqEnd =
{
	if (!wm_seq)
		return;

	/*
	  BUILD 25: how many ramp-contact gaps the hold bridged over this whole file.

	  Captured HERE rather than read live, because ramp_bridged goes on being
	  written by the player's own frames the moment the pass ends.  This is the
	  file's number and it has to stay the file's number.

	  It is also the only headless evidence that Board_RampHold does anything at
	  all: two files that differ only in whether the ramp bit drops out produce
	  the SAME column either way -- with the hold because the ride is never split,
	  without it because every fragment falls under SEG_MINTIME and the carry and
	  the merge reassemble it.  Same rows, opposite reasons.  This number is what
	  separates them.
	*/
	rec_wt_bridged = ramp_bridged;

	// The build left the ring holding the END of the run.  The draw path fills it
	// from the history for whatever tick the clock is on, so leave it empty
	// rather than showing the finish before the replay has started.
	Seq_Clear();

	if (rec_wt_bdover > 0)
		print(sprintf("^3replay: %g board record(s) past the %g cap were dropped; "
		              "the segment column ends early\n", rec_wt_bdover, WT_BDMAX));
	if (rec_wt_lvover > 0)
		print(sprintf("^3replay: %g leave(s) past the %g cap were not kept; "
		              "the Boarding window's leave row ends early\n", rec_wt_lvover, WT_BDMAX));
	if (rec_wt_sqover > 0)
		print(sprintf("^3replay: %g segment row(s) past the %g cap were dropped; "
		              "the segment column stops there\n", rec_wt_sqover, WT_SQMAX));
	if (rec_wt_bklover > 0)
		print(sprintf("^3replay: %g teleport(s) past the %g cap were not told to the "
		              "segment column\n", rec_wt_bklover, WT_BKLMAX));
};

void() Watch_BuildSeq =
{
	Watch_SeqBegin();
	Watch_SeqLines(0);
	Watch_SeqEnd();
};

/*
  The column, as of `ticks`.  A rebuild rather than a nudge, which is what makes
  a backwards scrub free -- and the same shape Watch_Splits already has.

  rec_wt_sqshown is the guard: at 300 fps the tick changes every fifth frame, and
  refilling seven arrays on the other four would be work for no change.
*/
void(float ticks) Watch_SeqApply =
{
	local float i, n, first, p;

	if (!rec_wt_v4)
		return;

	n = 0;
	for (i = 0; i < rec_wt_sqn; i = i + 1)
	{
		if (rec_wt_sqtick[i] > ticks)
			break;
		n = i + 1;
	}

	if (n == rec_wt_sqshown)
		return;
	rec_wt_sqshown = n;

	// The ring shows the last SEQ_MAX, which is what it would have been showing
	// at this point in the run.
	first = n - SEQ_MAX;
	if (first < 0)
		first = 0;

	seq_n         = n - first;
	seq_haslaunch = FALSE;
	seq_fadeat    = 0;

	for (i = 0; i < seq_n; i = i + 1)
	{
		p = first + i;
		seq_kind[i]   = rec_wt_sqkind[p];
		seq_gain[i]   = rec_wt_sqgain[p];
		seq_de[i]     = rec_wt_sqde[p];
		seq_emax[i]   = rec_wt_sqemax[p];
		seq_dur[i]    = rec_wt_sqdur[p];
		seq_pct[i]    = rec_wt_sqpct[p];
		seq_launch[i] = rec_wt_sqlau[p];
		if (seq_launch[i])
			seq_haslaunch = TRUE;
		// Patch 343: the row's own absolute and its Jump/Bhop word, from the file
		// rather than from whatever the build pass left in the live ring.
		seq_eend[i]   = rec_wt_sqeend[p];
		seq_sub[i]    = rec_wt_sqsub[p];
		/*
		  BUILD 86: a replay's rows are stamped with the LIVE reference, which is
		  the same approximation -- and the same reasoning -- Watch_Splits already
		  applies to the split column's energies a few hundred lines up: replaying
		  the anchor machine forward to each row's tick means a second driver for
		  HUD_UpdateJumpRef, which is more machinery than this is worth.

		  So the ABSOLUTE is the file's and the ZERO is the viewer's. That pairing
		  is exact at hud_energy_ref 0, where the anchor is the leg's start zone
		  and does not move; at 1 it is the last jump and the column reads "energy
		  above the reference you are looking at", which is the same honest
		  approximation the split list has made since build 39.
		*/
		seq_eref[i]   = HUD_EnergyRef();
	}

	/*
	  The one-line gain readout under the strafe bar is the newest row, and it is
	  set here rather than replayed from Board_SegmentEnd for the same reason the
	  column is: it is the last thing that FINISHED, and after a backwards scrub
	  that is a different row.  gain_time is in the .rec's own clock, which is
	  what Board_Alpha now fades against.
	*/
	if (n > 0)
	{
		p = n - 1;
		gain_kind  = rec_wt_sqkind[p];
		gain_speed = rec_wt_sqgain[p];
		gain_de    = rec_wt_sqde[p];
		gain_dur   = rec_wt_sqdur[p];
		gain_time  = rec_wt_sqtick[p] * rec_wt_tickrate;
	}
	else
	{
		gain_kind = SEG_NONE;
		gain_time = 0;
	}

	/*
	  BUILD 34: no live row in a replay.

	  Board_Frame does not run during playback -- HUD_Draw gates it on !rec_wt_on --
	  so seg_live_* would otherwise still hold whatever segment the player happened
	  to be riding when they opened the replay, and the column would draw a
	  provisional pair under a run that is not theirs and is not moving.

	  The scrubbed column is the ring and only the ring, which is also what makes
	  it match the column that was watched live: every row in it is a row that
	  Board_SegmentEnd committed.
	*/
	seg_live_kind = 0;
	seg_live_de   = 0;
	seg_live_dur  = 0;
};

/*
  The board readout, as of the playback clock.

  Board_Compute is a pure function of the plane and the pre-clip velocity -- it
  writes the board_* globals and reads nothing else -- so running it on the newest
  event at or before the clock reproduces the panel exactly, including on a
  backwards scrub, which simply lands on an earlier event.
*/
// Patch 750: the newest leave at or before the clock, from the build pass's table
// (`leaving` has no record: it is contact's falling edge, which the samples carry).
void() Watch_LeaveApply =
{
	local float i, k;

	k = -1;
	for (i = 0; i < rec_wt_lvn; i = i + 1)
	{
		if (rec_wt_lvt[i] > rec_wt_time)
			break;
		k = i;
	}
	if (k == rec_wt_lvshown)
		return;
	rec_wt_lvshown = k;
	leave_time = 0;
	leave_eok  = FALSE;
	if (k < 0)
		return;
	leave_time  = rec_wt_lvt[k];
	leave_speed = rec_wt_lvs[k];
	if (rec_wt_lve[k] != WT_NOLEVEL)
	{
		leave_e    = rec_wt_lve[k];
		leave_eref = HUD_EnergyRef();
		leave_eok  = TRUE;
	}
};

void() Watch_BoardApply =
{
	local float i, k;

	if (!rec_wt_v4)
		return;

	k = -1;
	for (i = 0; i < rec_wt_bdn_n; i = i + 1)
	{
		if (rec_wt_bdt[i] > rec_wt_time)
			break;
		k = i;
	}
	Watch_LeaveApply();

	if (k == rec_wt_bdshown)
		return;
	rec_wt_bdshown = k;

	if (k < 0)
	{
		board_time = 0;             // nothing has been boarded yet; the row is blank
		return;
	}

	// board_now is the stamp Board_Compute takes board_time from, and the draw
	// path has already set it to the playback clock.  Set explicitly here so the
	// board is stamped with the moment it HAPPENED rather than with now.
	board_now = rec_wt_bdt[k];
	Board_Compute(rec_wt_bdv[k], rec_wt_bdn[k]);
	board_now = rec_wt_time;

	// Patch 631: the level it arrived with, from the build pass.  Its zero is read
	// when it is drawn (BD_Zero): a stamp taken here depends on the seek.
	board_eok = FALSE;
	if (rec_wt_bde)
	if (rec_wt_bde[k] != WT_NOLEVEL)
	{
		board_ein  = rec_wt_bde[k];
		board_eref = HUD_EnergyRef();
		board_eok  = TRUE;
	}
};

// P1289: the zero the replayed leg starts from (a stage window: its segment's), the floor of the latch stack.
float() Watch_AnchorBase =
{
	local float ok;
	ok = HUD_AnchorSeg(rec_wt_track, (rec_wt_winseg >= 0) ? rec_wt_winseg : rec_wt_startseg);
	if (!ok)
		HUD_AnchorFresh();          // not your zone or your last jump: the body's own, once it jumps
	ui_anch_replay = TRUE;
	ui_anch_n = 0;
	ui_anch_stamp = rec_wt_vt0;
	HUD_AnchorPush(ui_anchor_zone);
	return ok;
};

float rec_wt_seekid;            // continuous effects must break even on a short scrub or fail skip
void(float t) Watch_Seek =
{
	rec_wt_seekid = rec_wt_seekid + 1;
	if (t < rec_wt_vt0) t = rec_wt_vt0;
	if (t > rec_wt_vt1) t = rec_wt_vt1;
	// P1289: back in time, the zero the body had latched by then (HUD_AnchorPush); playing on latches again.
	if (t < rec_wt_time && ui_anch_replay)
		HUD_AnchorBack(t);
	ui_anch_stamp = t;
	rec_wt_time = t;
	rec_wt_subframe = 0;

	// A seek can go either way, so every cursor is invalidated rather than
	// nudged.  Watch_RecSeek notices it is ahead of the target and restarts from
	// the index; the rest restart from zero or from their own index.
	rec_wt_ccur    = -1;             // Patch 379: the parse cache and its cursors
	rec_wt_snc     = 0;
	rec_wt_dkc     = 0;
	rec_wt_vkc     = 0;
	rec_wt_vj      = -1;
	rec_wt_evshown = -1;             // force Watch_Splits to rebuild
	rec_wt_evfin   = -1;
	rec_wt_sqshown = -1;             // and the segment column with it
	rec_wt_bdshown = -2;
};

// Bare strafe and jump binds, retained by physical press rather than re-read at up.
// Direction zero is a playback toggle, never a held scrub.
// Pre-open/earlier-panel presses never become scrubs on an OS repeat. Taken
// presses keep their repeats/up after close, without starting movement.
#define WT_NAVN 16
#define WT_NAVRATE0 0.45
#define WT_NAVRATEMAX 9
#define WT_NAVACCEL 2
float wt_navscan[WT_NAVN], wt_navdown[WT_NAVN], wt_navowned[WT_NAVN];
float wt_navactive[WT_NAVN], wt_navdir[WT_NAVN];
float wt_navix, wt_navrepeat, wt_naveaten, wt_navmove, wt_navat;

void() Watch_NavClear =
{
	local float i;
	for (i = 0; i < WT_NAVN; i = i + 1)
		wt_navactive[i] = FALSE;
	wt_navmove = 0;
};

void() Watch_EndLook =
{
	if (!wt_cam_look) return;
	wt_cam_look = FALSE;
	UI_CursorClaim(UIC_WATCH);
};

void(float evtype, float scanx, float chary) Watch_Track =
{
	local float i, dir;
	local string bind;

	wt_navix = -1;
	wt_navrepeat = wt_naveaten = FALSE;
	// Observe release even when a front panel now owns the event.
	if ((evtype == IE_KEYUP && scanx == K_MOUSE2) || (evtype == IE_FOCUS && chary == 0))
		Watch_EndLook();
	if (evtype == IE_FOCUS)
	{
		if (chary == 0) Watch_NavClear();
		return;
	}
	if (evtype != IE_KEYDOWN && evtype != IE_KEYUP) return;
	if (!scanx) return;
	for (i = 0; i < WT_NAVN; i = i + 1)
		if (wt_navscan[i] == scanx && wt_navdown[i])
		{
			wt_navix = i;
			wt_naveaten = wt_navowned[i];
			if (evtype == IE_KEYDOWN) wt_navrepeat = TRUE;
			else
			{
				wt_navdown[i] = wt_navowned[i] = wt_navactive[i] = FALSE;
			}
			return;
		}
	if (evtype == IE_KEYUP) return;
	bind = Keys_BindNow(scanx);
	if (!strcmp(bind, "toggleconsole") || !strcmp(bind, "togglemenu"))
		Watch_NavClear();
	if (scanx == K_SPACE || scanx == K_ENTER || scanx == K_ESCAPE ||
	    scanx == K_MOUSE1 || scanx == K_MOUSE2) return;
	if (!strcmp(bind, "+moveleft")) dir = -1;
	else if (!strcmp(bind, "+moveright")) dir = 1;
	else if (!strcmp(bind, "+jump")) dir = 0;
	else return;
	for (i = 0; i < WT_NAVN; i = i + 1)
		if (!wt_navdown[i])
		{
			wt_navix = i;
			wt_navscan[i] = scanx;
			wt_navdir[i] = dir;
			wt_navdown[i] = TRUE;
			wt_navowned[i] = wt_navactive[i] = FALSE;
			return;
		}
};

float() Watch_NavDirection =
{
	local float i, left, right;
	left = right = FALSE;
	for (i = 0; i < WT_NAVN; i = i + 1)
		if (wt_navdown[i] && wt_navactive[i])
		{
			if (wt_navdir[i] < 0) left = TRUE;
			else right = TRUE;
		}
	if (left == right) return 0;
	return right ? 1 : -1;
};

float(float dt, float focus) PlayBar_NavStep =
{
	local float dir, rate;
	if (!focus) Watch_NavClear();
	dir = Watch_NavDirection();
	if (dir != wt_navmove) wt_navat = cltime;
	wt_navmove = dir;
	if (!dir) return 0;
	rate = WT_NAVRATE0 + (WT_NAVRATEMAX - WT_NAVRATE0)
	       * min(1, (cltime - wt_navat) / WT_NAVACCEL);
	return dir * rate * dt;
};

void(float dt, float focus) Watch_NavFrame =
{
	local float step;
	step = PlayBar_NavStep(dt, focus);
	if (!wt_navmove) return;
	rec_wt_paused = TRUE;
	Watch_Seek(rec_wt_time + step);
};

float(float evtype) Watch_AfterTook =
{
	if (evtype == IE_KEYDOWN || evtype == IE_KEYUP) return wt_naveaten;
	return FALSE;
};

/*
  PATCH 379: tokenize rcur and rnext once per interval, and decide there what
  the interval is drawn with: SNAP from the load table, else Interp_Fit, with
  a vetoed snap and a hull change (the 8.5 u air shift) drawn LINEAR.
*/
void() Watch_Parse =
{
	local float snap;

	rec_wt_ccur  = rec_wt_rcur;
	rec_wt_cnext = rec_wt_rnext;

	tokenize(bufstr_get(rec_wt_rec, rec_wt_rcur));
	rec_wt_cta   = stof(argv(WT_C_T));
	rec_wt_ca    = [stof(argv(WT_C_ORG)), stof(argv(WT_C_ORG + 1)),
	                stof(argv(WT_C_ORG + 2))];
	rec_wt_cva   = [stof(argv(WT_C_VEL)), stof(argv(WT_C_VEL + 1)),
	                stof(argv(WT_C_VEL + 2))];
	rec_wt_cpa   = [stof(argv(WT_C_PITCH)), stof(argv(WT_C_YAW)), 0];
	rec_wt_cfla  = Watch_Flags(rec_wt_rcur);
	rec_wt_ckeys = stof(argv(WT_C_KEYS));
	rec_wt_cnorm = '0 0 1';
	rec_wt_cmv   = '0 0 0';
	if (rec_wt_v4)
	{
		rec_wt_cnorm = [stof(argv(WT_C_NORM)), stof(argv(WT_C_NORM + 1)),
		                stof(argv(WT_C_NORM + 2))];
		rec_wt_cmv   = [stof(argv(WT_C_MOVE)), stof(argv(WT_C_MOVE + 1)), 0];
	}

	rec_wt_ctb  = rec_wt_cta;
	rec_wt_cb   = rec_wt_ca;
	rec_wt_cvb  = rec_wt_cva;
	rec_wt_cpb  = rec_wt_cpa;
	rec_wt_cflb = rec_wt_cfla;
	rec_wt_cmvb = rec_wt_cmv;
	if (rec_wt_rnext >= rec_wt_rec0)
	{
		tokenize(bufstr_get(rec_wt_rec, rec_wt_rnext));
		rec_wt_ctb  = stof(argv(WT_C_T));
		rec_wt_cb   = [stof(argv(WT_C_ORG)), stof(argv(WT_C_ORG + 1)),
		               stof(argv(WT_C_ORG + 2))];
		rec_wt_cvb  = [stof(argv(WT_C_VEL)), stof(argv(WT_C_VEL + 1)),
		               stof(argv(WT_C_VEL + 2))];
		rec_wt_cpb  = [stof(argv(WT_C_PITCH)), stof(argv(WT_C_YAW)), 0];
		if (rec_wt_v4)
			rec_wt_cmvb = [stof(argv(WT_C_MOVE)), stof(argv(WT_C_MOVE + 1)), 0];
		rec_wt_cflb = Watch_Flags(rec_wt_rnext);
	}

	rec_wt_cfit = INTERP_LINEAR;
	if (rec_wt_ctb > rec_wt_cta)
	{
		if (rec_wt_snc > 0)
		if (rec_wt_snt[rec_wt_snc - 1] >= rec_wt_cta)
			rec_wt_snc = 0;
		while (rec_wt_snc < rec_wt_snn)
		{
			if (rec_wt_snt[rec_wt_snc] >= rec_wt_cta)
				break;
			rec_wt_snc = rec_wt_snc + 1;
		}
		snap = FALSE;
		if (rec_wt_snc < rec_wt_snn)
		if (rec_wt_snt[rec_wt_snc] == rec_wt_cta)
			snap = TRUE;
		if (snap)
			rec_wt_cfit = INTERP_SNAP;
		else
		{
			rec_wt_cfit = Interp_Fit(rec_wt_ca, rec_wt_cva, rec_wt_cb, rec_wt_cvb,
			                         rec_wt_ctb - rec_wt_cta);
			if (rec_wt_cfit == INTERP_SNAP)
				rec_wt_cfit = INTERP_LINEAR;
			if ((rec_wt_cfla & WT_F_DUCKED) != (rec_wt_cflb & WT_F_DUCKED))
				rec_wt_cfit = INTERP_LINEAR;
		}
	}

	// The duck fraction at ta: a slide covering ta (ending exactly on it counts),
	// else the hull bit.
	if (rec_wt_dkc > 0)
	if (rec_wt_dke[rec_wt_dkc - 1] >= rec_wt_cta)
		rec_wt_dkc = 0;
	while (rec_wt_dkc < rec_wt_dkn)
	{
		if (rec_wt_dke[rec_wt_dkc] >= rec_wt_cta)
			break;
		rec_wt_dkc = rec_wt_dkc + 1;
	}
	rec_wt_cfa = (rec_wt_cfla & WT_F_DUCKED) ? 1 : 0;
	if (rec_wt_dkc < rec_wt_dkn)
	if (rec_wt_dks[rec_wt_dkc] <= rec_wt_cta)
		rec_wt_cfa = Interp_Smooth(rec_wt_dku[rec_wt_dkc]
		                           + (rec_wt_cta - rec_wt_dks[rec_wt_dkc])
		                             * rec_wt_dkr[rec_wt_dkc]);
};

// Presentation only: sampled ticks still drive splits/events and terminal state.
float() Watch_ClockTicks =
{
	local float ticks;
	ticks = max(0, rec_wt_time / rec_wt_tickrate);
	if (rec_wt_endticks > 0)
		ticks = min(ticks, rec_wt_endticks);
	return ticks;
};

/*
  Fill the override block for this frame.

  Interpolated BY TIMESTAMP rather than by index -- a sample is written per
  received packet, and measured rates are 65, 64.6 and 43.5/s against a nominal
  66.67.  PATCH 379: the feet follow the interval's verdict (Watch_Parse): a
  Hermite through both samples' recorded velocities, a lerp, or on a snap a jump
  at the midpoint with each half moving at its own sample's velocity.  The eye
  follows the duck-slide table.  Angles come from the .view on the knot map
  where a knot covers T (Watch_ViewAngles), else from the .rec pair on the
  shortest arc, holding either side of a snap or a step over WT_ASNAP.
*/
void() Watch_Sample =
{
	local float t, tick, i, s, dt, f, db, reseek;
	local vector ang;

	// Inside the interval already parsed: no seek and no tokenize.
	reseek = TRUE;
	if (rec_wt_ccur >= rec_wt_rec0)
	if (rec_wt_ccur == rec_wt_rcur)
	if (rec_wt_time >= rec_wt_cta)
	if (rec_wt_time < rec_wt_ctb || rec_wt_cnext < rec_wt_rec0)
		reseek = FALSE;
	if (reseek)
	{
		Watch_RecSeek(rec_wt_time);
		if (rec_wt_rcur < rec_wt_rec0)
			return;
		if (rec_wt_rcur != rec_wt_ccur || rec_wt_rnext != rec_wt_cnext)
			Watch_Parse();
	}

	s  = 0;
	dt = rec_wt_ctb - rec_wt_cta;
	if (dt > 0)
	{
		s = (rec_wt_time - rec_wt_cta) / dt;
		if (s < 0) s = 0;
		if (s > 1) s = 1;
	}

	if (dt <= 0)
		rec_wt_org = rec_wt_ca;
	else if (rec_wt_cfit == INTERP_SNAP)
	{
		if (s < 0.5)
			rec_wt_org = rec_wt_ca + rec_wt_cva * (rec_wt_time - rec_wt_cta);
		else
			rec_wt_org = rec_wt_cb - rec_wt_cvb * (rec_wt_ctb - rec_wt_time);
	}
	else if (rec_wt_cfit == INTERP_HERMITE)
		rec_wt_org = Interp_Hermite(rec_wt_ca, rec_wt_cva, rec_wt_cb, rec_wt_cvb, dt, s);
	else
		rec_wt_org = rec_wt_ca + (rec_wt_cb - rec_wt_ca) * s;
	rec_wt_vel      = rec_wt_cva + (rec_wt_cvb - rec_wt_cva) * s;
	rec_wt_onground = (rec_wt_cfla & WT_F_ONGROUND) ? TRUE : FALSE;
	rec_wt_ducked   = (rec_wt_cfla & WT_F_DUCKED)   ? TRUE : FALSE;
	rec_wt_fit      = rec_wt_cfit;

	// The eye: a slide covering T, else from ta's fraction to rnext's hull bit
	// across the interval (an air duck: the head drops 8.5 u, as it did).
	db = (rec_wt_cflb & WT_F_DUCKED) ? 1 : 0;
	f  = -1;
	for (i = rec_wt_dkc; i < rec_wt_dkn; i = i + 1)
	{
		if (rec_wt_dks[i] > rec_wt_time)
			break;
		if (rec_wt_dke[i] >= rec_wt_time)
		{
			f = Interp_Smooth(rec_wt_dku[i] + (rec_wt_time - rec_wt_dks[i]) * rec_wt_dkr[i]);
			break;
		}
	}
	if (f < 0)
		f = rec_wt_cfa + (db - rec_wt_cfa) * s;
	rec_wt_eyeh = rec_wt_vh + (rec_wt_dvh - rec_wt_vh) * f;
	rec_wt_eyeh = Line_ClipEye(rec_wt_org, rec_wt_eyeh, rec_wt_ducked);   // P1559

	/*
	  v4: the plane, the ramp contact and the wishdir, all from rcur and not
	  interpolated: the plane is a direction (a lerp of two normals is neither
	  unit nor on the short arc) and changes discontinuously at a ramp edge.
	*/
	rec_wt_gnorm = rec_wt_cnorm;
	rec_wt_rc    = FALSE;
	if (rec_wt_v4)
		rec_wt_rc = (rec_wt_cfla & (WT_F_RAMP | WT_F_RAMPI)) ? TRUE : FALSE;

	/*
	  ---- the angles and the keys ------------------------------------------

	  Before t = 0 the sidecar has no lines (it opens on the TF_RECORDING edge),
	  but the .rec's pad has carried real per-tick angles since build 18
	  (SV_RecPad), so the approach and a file with no .view use the .rec's
	  columns: tick-rate, 0.1 degree, no +left/+right and no FSI_PSREL.  Their
	  yaw may be written 270 against -89.5 (the first pad sample after a spawn);
	  Interp_View takes the shortest arc and wraps, so HUD_UpdateTurn never sees
	  a 359.5-degree turn.
	*/
	tick = rec_wt_time / rec_wt_tickrate;
	if (tick < 0)
		tick = 0;

	rec_wt_keys  = 0;
	rec_wt_psrel = FALSE;
	rec_wt_asrc  = Watch_ViewAngles();
	if (rec_wt_asrc)
	if (Watch_ViewFar())
	{
		rec_wt_asrc  = FALSE;
		rec_wt_psrel = FALSE;
	}
	if (!rec_wt_asrc)
	{
		if (rec_wt_cfit == INTERP_SNAP
		 || fabs(Interp_Arc(rec_wt_cpa_x, rec_wt_cpb_x)) > WT_ASNAP
		 || fabs(Interp_Arc(rec_wt_cpa_y, rec_wt_cpb_y)) > WT_ASNAP)
		{
			if (s < 0.5)
				ang = rec_wt_cpa;
			else
				ang = rec_wt_cpb;
		}
		else
			ang = Interp_View(rec_wt_cpa, rec_wt_cpb, s);
		rec_wt_pitch = Interp_Wrap(ang_x);
		rec_wt_yaw   = Interp_Wrap(ang_y);
		rec_wt_keys  = rec_wt_ckeys;
	}

	/*
	  The wishdir, the way AirMove builds it: the usercmd's forward and side
	  against the .rec's yaw (the angle the server simulated the tick with, not
	  the finer .view one), flattened BEFORE normalising.  input_movevalues is
	  zeroed while a replay is up, so it is rebuilt here.
	*/
	rec_wt_wish = '0 0 0';
	if (rec_wt_v4)
		rec_wt_wish = Watch_WishOf(rec_wt_cpa_y, rec_wt_cmv_x, rec_wt_cmv_y);

	// ---- the clock -------------------------------------------------------
	t = floor(tick);
	if (t < 0) t = 0;
	if (rec_wt_endticks > 0)
	if (t > rec_wt_endticks)
		t = rec_wt_endticks;
	rec_wt_ticks = t;

	if (rec_wt_time < 0)
		rec_wt_state = TS_ARMED;
	else if (rec_wt_endticks > 0 && t >= rec_wt_endticks && !rec_wt_abandon)
		rec_wt_state = TS_FINISHED;
	else
		rec_wt_state = TS_RUNNING;

	/*
	  The flags the panel may draw.

	  TF_RECORDING and TF_FROZEN are masked out because neither is a fact about
	  the run -- one says a buffer was open and the other says a save-lock was
	  being held at that instant, and both would put a word on the panel that is
	  about the recording rather than about what is on screen.

	  A file with no `flags` key is a pre-build-24 recording, and rather than
	  invent an answer the tag is used: a personal best cannot be a practice run,
	  and a shadow run is one by definition.  Anything else reads clean-unknown.
	*/
	// BUILD 44: the two class bits join the mask.  They are facts about the run
	// exactly as TF_PRACTICE is -- the panel's `format` row and the timer's
	// sub-label both read this word through FS_RunClass, and a bit masked out
	// here would silently demote a cheated replay to `stitched`.
	if (rec_wt_recflags >= 0)
		rec_wt_flags = rec_wt_recflags &
		              (TF_PRACTICE | TF_SHADOW | TF_SEGMENT | TF_CHEAT | TF_TAS | TF_BANKTAINT);
	else if (rec_wt_tag == RT_SHADOW)
		rec_wt_flags = TF_PRACTICE | TF_SHADOW;
	else if (rec_wt_tag == RT_CHEAT)
		// Unreachable today -- nothing writes this name without also writing a
		// v4 header -- and kept in step with cl_scores.qc's identical fallback
		// so the panel and the board cannot disagree about one file.
		rec_wt_flags = TF_PRACTICE | TF_CHEAT;
	else
		rec_wt_flags = 0;

	rec_wt_pb   = 0;
	rec_wt_seg  = rec_wt_startseg;
	for (i = 0; i < rec_wt_evn; i = i + 1)
		if (rec_wt_evkind[i] == SPK_STAGE)
		if (rec_wt_evtick[i] <= rec_wt_ticks)
			rec_wt_seg = rec_wt_evseg[i];

	Watch_Splits(rec_wt_ticks);
	Watch_SeqApply(rec_wt_ticks);
	Watch_BoardApply();
};

/*
===========================================================================
  The path.  Patch 432: slot 0 of the run lines (cl_lines.qc), every sample of
  the built range, broken at teleports.

    hud_watch_path_mode 2   screen space, after renderscene (the default): a
                            1 px anti-aliased strip that shows through walls.
    hud_watch_path_mode 1   build 26's world ribbon, queued before renderscene
                            and depth-tested; mitred, its width a fixed angle
                            (hud_watch_path_width at 512 u, _scale 0 for world).

  An untextured 2D polygon's shader has no `cull` line and so culls one winding
  (r_2d.c, gl_shader.c); every 2D polygon here is TWOSIDED, and
  hud_watch_path_probe 1-5 draws the five primitives that diagnosed it (4, the
  old winding without the flag, must not draw).  `replay status` prints what
  the last frame drew.
===========================================================================
*/

// The side offset at one vertex: half the width, perpendicular to both the
// averaged direction and the line of sight.
vector(vector prev, vector p, vector next, vector eye, float wid) Watch_Side =
{
	local vector din, dout, dir, look;

	din  = p - prev;
	dout = next - p;

	if (din  != '0 0 0') din  = normalize(din);
	if (dout != '0 0 0') dout = normalize(dout);

	dir = din + dout;
	if (dir == '0 0 0')
		dir = (dout != '0 0 0') ? dout : din;
	if (dir == '0 0 0')
		return '0 0 0';
	dir = normalize(dir);

	look = p - eye;
	if (look == '0 0 0')
		return '0 0 0';

	return normalize(crossproduct(dir, normalize(look))) * (wid * 0.5);
};

// The ribbon's width at one vertex (a fixed angle, clamped near and far).
float(vector p, vector eye, float base, float scaled) Watch_Wid =
{
	local float w;

	if (!scaled)
		return base;

	w = base * (vlen(p - eye) / 512);
	if (w < base * 0.35) w = base * 0.35;
	if (w > base * 6)    w = base * 6;
	return w;
};

float() Watch_PathMode =
{
	local float m;

	// Registered with a default of 2, but a cvar read before its registercvar
	// returns "" -- and "" is 0, which is "off", which would look exactly like
	// the feature having been removed.
	m = cvar("hud_watch_path_mode");
	if (m <= 0)
	if (cvar_string("hud_watch_path_mode") == "")
		m = 2;

	return m;
};

void() Watch_Path =
{
	local float i, j, k, ib, st, wid, ahead, scaled, a0, a1, brk;
	local vector eye, c0, c1, s0, s1, p0, p1, pin;

	if (!cvar("hud_watch_path"))
		return;
	if (!ln_on[0])
		return;

	if (Watch_PathMode() != 1)
	{
		/*
		  Mode 2 draws after renderscene, but its projection is pinned here:
		  cs_buildmatricies is lazy and renderscene rewrites r_refdef.vrect (render
		  scale, portals), so the first project() of the frame must come before it.
		  The probe 256 u ahead lands mid-screen if the matrix is the scene's;
		  Watch_Path2D takes it again after, and `replay status` prints both.
		*/
		if (Watch_PathMode() == 2)
		{
			makevectors(getproperty(VF_ANGLES));
			pin = getproperty(VF_ORIGIN) + v_forward * 256;
			rec_wt_p2pre = project(pin);
		}
		return;
	}

	// Mode 1: every st-th point (about 2000 drawn), a ring per quad (a fan), each
	// vertex computed once and shared by the two quads beside it.
	eye    = getproperty(VF_ORIGIN);
	wid    = cvar("hud_watch_path_width");
	ahead  = cvar("hud_watch_path_ahead");
	scaled = cvar("hud_watch_path_scale");
	Line_ViewFrame();
	i  = ln_ia[0];
	ib = ln_ib[0];
	if (ib <= i)
		return;
	st = max(1, ceil((ib - i) / 2000));
	p0 = ln_pos[i];
	c0 = ln_col[i];
	a0 = (ln_t[i] <= rec_wt_time) ? 1 : 0.5;
	s0 = Watch_Side(p0, p0, ln_pos[min(i + st, ib)], eye, Watch_Wid(p0, eye, wid, scaled));
	while (i < ib)
	{
		j = min(i + st, ib);
		brk = FALSE;
		for (k = i + 1; k <= j; k = k + 1)
			if (ln_brk[k])
				brk = TRUE;
		p1 = ln_pos[j];
		s1 = Watch_Side(p0, p1, ln_pos[min(j + st, ib)], eye, Watch_Wid(p1, eye, wid, scaled));
		c1 = ln_col[j];
		a1 = (ln_t[j] <= rec_wt_time) ? 1 : 0.5;
		// A teleport, the part ahead when it is off, a degenerate side, or the eye
		// inside 48 u (a quad with no facing plane smears across the screen).
		if (!brk)
		if (ahead || a0 >= 1 || a1 >= 1)
		if (s0 != '0 0 0' && s1 != '0 0 0')
		if (vlen(p0 - eye) >= 48 && vlen(p1 - eye) >= 48)
		{
			R_BeginPolygon("");
			R_PolygonVertex(p0 - s0, '0 0 0', c0, a0);
			R_PolygonVertex(p0 + s0, '0 0 0', c0, a0);
			R_PolygonVertex(p1 + s1, '0 0 0', c1, a1);
			R_PolygonVertex(p1 - s1, '0 0 0', c1, a1);
			R_EndPolygon();
		}
		p0 = p1;  s0 = s1;  c0 = c1;  a0 = a1;
		i = j;
	}
};

// Patch 745: the distance the demo's line was drawn to this frame, for its name
// (LineGraph_WorldLabels runs after the board lines have put ln_far back); -1 none.
float wt_demofar;

void() Watch_Path2D =
{
	local float t, wb, wf, far;
	local vector eye, fwd, q0;

	wt_demofar    = -1;
	rec_wt_p2n    = 0;
	rec_wt_p2clip = 0;
	rec_wt_p2wild = 0;

	if (!cvar("hud_watch_path"))
		return;
	if (Watch_PathMode() != 2)
		return;
	if (!ln_on[0])
		return;

	// The other half of the probe (see Watch_Path), and two off-axis points: a
	// centre probe cannot fail, 64 u right and up must land right and above it.
	eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	fwd = v_forward;
	rec_wt_p2post = project(eye + fwd * 256);
	rec_wt_p2axr = project(eye + fwd * 256 + v_right * 64);
	rec_wt_p2axu = project(eye + fwd * 256 + v_up * 64);

	// hud_watch_path_probe: 1 a quad through the path's calls, 2 drawline, 3 drawfill
	// (the control), 4 the quad wound backwards (must NOT draw), 5 that with TWOSIDED.
	// A literal centre: a getproperty() scaled implicitly casts and lands at 0,0.
	t = cvar("hud_watch_path_probe");
	if (t == 1)
	{
		// A literal, not a derived centre: getproperty returns __variant and
		// scaling it implicitly casts to float, which put the square at 0,0 and
		// made a working probe look like a broken one.
		q0 = '400 300 0';
		R_BeginPolygon("", 0, TRUE);
		R_PolygonVertex(q0 + '-100 -100 0', '0 0 0', '1 0 1', 1);
		R_PolygonVertex(q0 + '100 -100 0',  '0 0 0', '1 0 1', 1);
		R_PolygonVertex(q0 + '100 100 0',   '0 0 0', '1 0 1', 1);
		R_PolygonVertex(q0 + '-100 100 0',  '0 0 0', '1 0 1', 1);
		R_EndPolygon();
	}
	else if (t == 2)
		drawline(4, '400 300 0', '900 700 0', '1 0 1', 1, 0);
	else if (t == 3)
		drawfill('400 300 0', '200 200 0', '1 0 1', 1, 0);
	else if (t == 4)
	{
		q0 = '400 300 0';
		R_BeginPolygon("", 0, TRUE);
		R_PolygonVertex(q0 + '-100 100 0',  '0 0 0', '1 0 1', 1);
		R_PolygonVertex(q0 + '100 100 0',   '0 0 0', '1 0 1', 1);
		R_PolygonVertex(q0 + '100 -100 0',  '0 0 0', '1 0 1', 1);
		R_PolygonVertex(q0 + '-100 -100 0', '0 0 0', '1 0 1', 1);
		R_EndPolygon();
	}
	else if (t == 5)
	{
		q0 = '400 300 0';
		R_BeginPolygon("", DRAWFLAG_TWOSIDED, TRUE);
		R_PolygonVertex(q0 + '-100 100 0',  '0 0 0', '1 0 1', 1);
		R_PolygonVertex(q0 + '100 100 0',   '0 0 0', '1 0 1', 1);
		R_PolygonVertex(q0 + '100 -100 0',  '0 0 0', '1 0 1', 1);
		R_PolygonVertex(q0 + '-100 -100 0', '0 0 0', '1 0 1', 1);
		R_EndPolygon();
	}

	ln_frames = ln_frames + 1;
	Line_ViewFrame();
	Line_StatsReset();
	far = cvar("hud_lines_demo_far");          // Patch 745: a replay's own distance
	if (far >= 0)
		Line_FarSet(far);
	// Patch 449: the window, around where you are WATCHING.  Set here and not
	// inside Line_Draw, which cannot tell a playhead from a board line's
	// "no playhead" sentinel.
	wb = cvar("hud_lines_win");
	wf = cvar("hud_lines_winf");
	if (wb > 0 || wf > 0)
		Line_Window(rec_wt_time - wb, rec_wt_time + wf);
	else
	{
		// Patch 745: else hud_edit's, shaped as a board line's (Line_FollowWindow).
		wf = cvar("hud_lines_demo");
		if (wf < 0)
			wf = cvar("hud_lines_order");
		if (wf <= 0)
			Line_WindowOff();
		else if (cvar("hud_watch_path_ahead"))
			Line_Window(rec_wt_time - max(1, wf * 0.25), rec_wt_time + wf);
		else
			// Nothing past the playhead is drawn: that span behind it, whole at the playhead.
			Line_Window(rec_wt_time - wf, rec_wt_time + wf * 0.2);
	}
	// Where the line's name may sit: the window, as Line_FollowWindow records a board line's.
	wt_demofar = ln_far;
	if (ln_winon)
	{
		ln_fo_ta[0] = ln_wina;
		ln_fo_tb[0] = ln_winb;
		ln_fo_wt[0] = cltime;
	}
	Line_Draw(0, rec_wt_time, rec_wt_org, cvar("hud_watch_path_ahead") ? 0.5 : 0, 1);

	// `replay bench <n>`: the draw n more times in this frame, unprofiled (gettime(1)
	// counts whole ms, so n draws make the resolution 1/n ms).
	rec_wt_p2pts = ln_npt;
	if (rec_wt_bench > 0)
	{
		rec_wt_bench = min(rec_wt_bench, floor(1000000 / max(1, ln_npt)));
		q0_x = gettime(1);
		for (t = 0; t < rec_wt_bench; t = t + 1)
			Line_Draw(0, rec_wt_time, rec_wt_org, cvar("hud_watch_path_ahead") ? 0.5 : 0, 1);
		q0_y = (gettime(1) - q0_x) * 1000;
		print(sprintf("replay: bench %g draws %.0f ms = %.3f ms each (%g pts, %g segs)\n",
		              rec_wt_bench, q0_y, q0_y / rec_wt_bench, ln_npt / (rec_wt_bench + 1),
		              ln_nseg / (rec_wt_bench + 1)));
		rec_wt_bench = 0;
	}
	rec_wt_p2n     = ln_nseg;
	rec_wt_p2clip  = ln_nclip;
	rec_wt_p2wild  = ln_nwild;
	rec_wt_p2first = ln_first;
	rec_wt_p2min   = ln_bbmin;
	rec_wt_p2max   = ln_bbmax;
};

// Recorded eye, also used by `replay trace` independently of spectator mode.
// Patch 379: rec_wt_eyeh slides with the duck (Watch_Sample).
vector() Watch_Eye =
{
	return rec_wt_org + [0, 0, rec_wt_eyeh];
};

string() Watch_CameraName =
{
	if (wt_cam_mode == WT_CAM_FREE) return "Freecam";
	if (wt_cam_mode == WT_CAM_ORBIT) return "Third person";
	return "First person";
};

void() Watch_CycleCamera =
{
	Watch_EndLook();
	Watch_NavClear();
	if (wt_cam_mode == WT_CAM_EYES)
	{
		wt_cam_ang = [bound(8, rec_wt_pitch, 55), rec_wt_yaw, 0];
		wt_cam_org = Watch_Eye();
		wt_cam_dist = max(0, cvar("spec_dist"));
		wt_cam_seek = -1;
		wt_cam_mode = WT_CAM_ORBIT;
	}
	else if (wt_cam_mode == WT_CAM_ORBIT)
		wt_cam_mode = WT_CAM_FREE;    // detach exactly where the orbit left us
	else
		wt_cam_mode = WT_CAM_EYES;
};

void() Watch_Camera =
{
	local vector eye;
	local float allow;

	eye = Watch_Eye();
	if (wt_cam_mode == WT_CAM_EYES)
		wt_cam_ang = [rec_wt_pitch, rec_wt_yaw, 0];
	else if (wt_cam_mode == WT_CAM_ORBIT)
		eye = Spec_Chase(eye, wt_cam_ang, clframetime, wt_cam_dist, allow);
	else
		eye = Ghost_Fly(wt_cam_org, wt_cam_ang, wt_cam_move, wt_cam_buttons, wt_cam_dt);
	wt_cam_org = eye;
	setproperty(VF_ORIGIN, eye);
	setproperty(VF_ANGLES, wt_cam_ang);

	/*
	  BUILD 43: and TELL THE SERVER, which is the one thing this function used to
	  do that nothing else could and did not do.  Not so the server can move
	  anything -- it still knows nothing about the recording -- but so the
	  entities it decides to send are the ones in front of the camera rather than
	  the ones in front of a body standing where you pressed the key.  Throttled
	  in PVS_Publish; see the essay there and the measurement in sv_saveloc.qc.

	  Here, at the single site the camera origin exists, rather than in
	  Watch_Frame: a seek, a scrub and an ordinary frame all arrive through this
	  function, so there is no path that moves the camera without publishing it.
	*/
	PVS_Publish(eye);
};

// The runner is not the live body or a lobby slot. Drive a separate silent
// pose from the recording; don't dress it with the viewer's current gear.
void() Watch_DrawRunner =
{
	local vector feet;
	if (vlen(wt_cam_org - Watch_Eye()) < 24)
	{
		wt_cam_seek = -1;
		return;
	}
	feet = QP_Feet(rec_wt_org, rec_wt_ducked);
	if (ball_on)
	{
		Ball_Add(feet, rec_wt_ducked, rec_wt_vel, 0, 0);
		return;
	}
	if (!qp_replay) qp_replay = spawn();
	if (qp_mi)
	{
		if (wt_cam_seek != rec_wt_seekid || !rec_wt_paused || !qp_replay.modelindex)
		{
			qp_replay.rm_riding = rec_wt_rc;
			qp_replay.rm_surfvel = rec_wt_vel;
			QP_Pose(qp_replay, feet, [rec_wt_pitch, rec_wt_yaw, 0], rec_wt_onground,
			        rec_wt_ducked, wt_cam_seek != rec_wt_seekid, FALSE);
			wt_cam_seek = rec_wt_seekid;
		}
	}
	else
	{
		setmodel(qp_replay, rec_wt_ducked ? "models/player_duck.iqm" : "models/player.iqm");
		setorigin(qp_replay, feet);
		qp_replay.angles = [0, rec_wt_yaw, 0];
	}
	addentity(qp_replay);
	if (qp_mi) if (!qp_ragman) RM_ShowProp(qp_replay);     // P2914
};

void() Watch_Stop =
{
	if (!rec_wt_open)
		return;

	Watch_NavClear();
	rec_wt_open = FALSE;
	rec_wt_on   = FALSE;
	if (trn_demo) Trn_Clear();
	trn_demo = trn_demo_ready = trn_demo_missing = trn_demo_restart = FALSE;
	Watch_Free();
	Timer_SplitsClear();

	// The player's own segment column, back where it was.  Before the print, so
	// that a restore that faults says so with the stop line still to come.
	Watch_SeqRestore();
	ui_anch_replay = FALSE;         // P1289
	HUD_AnchorHold(FALSE);          // P1279: and your energy zero (dropped if the map changed)

	/*
	  BUILD 47: ONLY IF NOTHING ELSE STILL WANTS THE CURSOR.

	  This was an unconditional release and it was not carelessness -- it was
	  unwritable.  rec_sb_open lived in cl_scores.qc, which compiles AFTER this
	  file, so the test could not be spelled here at all.  Build 47 moved that
	  declaration up to cl_hud.qc, beside ui_he_open, which is the same thing
	  done for the same reason; see the block there.

	  The sequence it cost is the one Scores_Close calls ordinary: open the
	  board, click a row to watch it, stop the replay -- and the cursor went back
	  to the game underneath a board that was still drawn, with nothing able to
	  press anything on it.  The only way out was to guess that ESC still worked.

	  All three panels now ask the same question at the one place each lets go.

	  BUILD 55: there were FOUR by then, and this site could not test the
	  fourth either.  ui_rs_cursor (the results card) is declared at
	  cl_results.qc:58, which also compiles after this file -- so the same
	  constraint that made rec_sb_open unwritable in build 47 was still hiding
	  the card.  Moving one more declaration up would have worked once more and
	  then broken again on the fifth owner, so the question itself moved
	  instead: see the cursor claim register in cl_hud.qc.
	*/
	UI_CursorRelease(UIC_WATCH);
	localcmd("cmd rec_watch 0\n");
	print("replay: stopped\n");
};

/*
  Open a recording.

  The .view is found by replacing the extension, which is the whole of the
  relationship between the two files -- they are joined by nothing but their
  names, which is exactly why build 23 moved the naming to one function in
  shared/sh_defs.qc.  A missing sidecar is not fatal: the .rec's own angle
  columns are a coarser camera and a partial replay beats a refused one.
*/
float(float seg) Watch_WindowFind;     // Patch 431, below
void(float ms) Watch_MakeStep;         // P2753, below
#define WT_MAKEFIRST  12        // ms of the frame that opens one: up to about 900 samples at once
#define WT_MAKEMS     8         // and of each frame after it
#define WT_MAKEHURRY  250       // and while a command waits for a long one: Watch_MakeNow
#define WT_MAKEONCE   60000     // samples that one call of the script can surely take
#define WT_MAKEPOINTS 2048      // of the line's tables between looks at the clock

float() Rewind_Busy;                // cl_rewind.qc compiles after this file
void() Rewind_HandOver;
void() Rewind_Abandon;
void() WarpOp_DropRelease;      // cl_warpop.qc, P1544

float(string path, string ksfmap, float ksfbonus, string ksfstyle, float paint) Watch_OpenMode =
{
	local float buf, leg;
	local string vp, mark;

	leg = rec_wt_wantleg;           // Patch 431: taken whatever happens below
	rec_wt_wantleg = 0;
	mark = wt_nextmark;             // Patch 789: likewise
	wt_nextmark = "";

	// A pre-entry zero stat is not a replay handover's release acknowledgment.
	// Wait until the requested spectator entry has actually arrived.
	if (spc_want)
	if (getstatf(STAT_FS_SPEC) <= 0)
	{
		print("replay: wait for spectate entry, then open the recording again\n");
		return FALSE;
	}

	// Patch 784: before anything is let go, so a wrong pick keeps the open replay.
	if (strstrofs(path, ".rec") < 0)
	{
		print(sprintf("replay: %s is not a .rec\n", path));
		return FALSE;
	}

	// Patch 477 review round 10: nor under a save-lock hold, which the server's
	// pin refuses -- the replay would run over a body nobody holds once the hold
	// lets go.  The rewind hands its pin over only while browsing.
	if (Rewind_Busy())
		Rewind_Abandon();
	if (rec_sl_holding)
	{
		SaveLoc_Release();
		// P1544 review: a release on a command is never carried once rec_wt_open stops the input
		// frames, and `rec_watch 1` would reach the pin first; the stringcmd runs ahead of it.
		SaveLoc_Cmd("sl_holdoff");
		WarpOp_DropRelease();
	}

	rec_wt_loadms = gettime(1);
	Watch_NavClear();
	Watch_Free();

	buf = buf_create_ex("string", 0);
	if (buf < 1)
	{
		print("replay: buf_create failed\n");
		return FALSE;
	}
	if (ksfmap != "")
	{
		if (!KSF_BufLoad(path, buf, ksfmap, ksfbonus, ksfstyle))
		{
			buf_del(buf);
			Watch_Stop();
			return FALSE;
		}
	}
	else if (!Watch_BufLoad(path, buf))
	{
		buf_del(buf);
		print(sprintf("replay: cannot read %s\n", path));
		Watch_Stop();               // Patch 784: the replay it replaced is gone too
		return FALSE;
	}
	rec_wt_rec  = buf;
	rec_wt_recn = buf_getsize(buf);
	rec_wt_path = strzone(path);

	vp = strzone(strcat(substring(path, 0, strlen(path) - 4), ".view"));
	buf = 0;
	if (paint)
		buf = 0;                  // the cinematic never reads the rider's view angles
	else if (rec_wt_noview || ksfmap != "")
		print("replay: noview -- the sidecar is not loaded\n");
	else
		buf = buf_create_ex("string", 0);
	if (buf >= 1)
	{
		rec_wt_vown = FALSE;
		if (!Watch_BufLoad(vp, buf))
		{
			buf_del(buf);
			buf = Watch_OnlineOwnView(rec_wt_path, rec_wt_rec);
			rec_wt_vown = (buf >= 1);
		}
		if (buf >= 1)
		{
			rec_wt_view  = buf;
			rec_wt_viewn = buf_getsize(buf);
		}
		else
			print(sprintf("replay: no sidecar at %s -- "
			              "angles will be tick-rate and the turn keys are lost\n", vp));
	}
	strunzone(vp);

	// The tag, from the name.  Only used as the fallback for a file with no
	// `flags` header key; see Watch_Sample.
	//
	// The archived two match on `_<tag>.rec` because a stamp always precedes
	// them.  `cheat` is unstamped, so its whole basename is the tag and the '/'
	// is what an underscore is for the others -- matching on "cheat.rec" alone
	// would also fire on a leg folder somebody named `cheat`.
	rec_wt_tag = RT_LAST;
	if (strstrofs(path, "_pb.rec") >= 0)     rec_wt_tag = RT_PB;
	if (strstrofs(path, "_shadow.rec") >= 0) rec_wt_tag = RT_SHADOW;
	if (strstrofs(path, "_segmented.rec") >= 0) rec_wt_tag = RT_SHADOW;   // P1592
	if (strstrofs(path, "/cheat.rec") >= 0)  rec_wt_tag = RT_CHEAT;

	Watch_Scan();

	if (rec_wt_nsamp < 2)
	{
		print(sprintf("replay: %s holds %g samples -- nothing to play\n",
		              path, rec_wt_nsamp));
		Watch_Stop();               // Patch 784: release the replaced one's pin/cursor
		Watch_Free();
		return FALSE;
	}

	// KSF is observational: a configured port family permits the camera path,
	// not a claim that the BSP/physics match. Preserve the actual header map.
	if (strcmp(rec_wt_source, "ksf") == 0)
	{
		if (rec_wt_map == "")
		{
			print("^3replay: CS:S import has no map binding -- refused\n");
			Watch_Stop();          // release a previous replay's pin/cursor too
			Watch_Free();
			return FALSE;
		}
		if (!MapPort_Match(rec_wt_map, serverkey("map")))
		{
			print(sprintf("^3replay: this run is on %s and you are on %s -- "
			              "no configured CS:S port link, playback refused\n", rec_wt_map, serverkey("map")));
			Watch_Stop();
			Watch_Free();
			return FALSE;
		}
		rec_wt_playmap = strzone(serverkey("map"));
		if (strcmp(rec_wt_map, serverkey("map")))
			print(sprintf("^3replay: CS:S build %s on linked port %s -- geometry may differ\n",
			              rec_wt_map, serverkey("map")));
	}
	else if (rec_wt_map != "")
	{
		// P980: the same observational rule the other way -- a Momentum (or
		// native) run plays on a linked build of its map, e.g. its _css port.
		if (strcmp(rec_wt_map, serverkey("map")) && MapPort_Match(rec_wt_map, serverkey("map")))
		{
			rec_wt_playmap = strzone(serverkey("map"));
			print(sprintf("^3replay: %s on linked build %s -- geometry may differ\n",
			              rec_wt_map, serverkey("map")));
		}
		else
		{
			rec_wt_playmap = strzone(rec_wt_map);
			if (strcmp(rec_wt_map, serverkey("map")))
				print(sprintf("^3replay: this run is on %s and you are on %s -- "
				              "the camera will fly through nothing\n",
				              rec_wt_map, serverkey("map")));
		}
	}

	/*
	  Said at the open rather than left in the header, because a number
	  nothing reads is not a flag.  1.05 and not 1.0: the extractor fitted
	  this chain to that same ceiling, so the two agree to a rounding error
	  by construction and a tighter bound would report arithmetic.
	*/
	if (strcmp(rec_wt_source, "ksf") == 0)
		print("^3replay: CS:S import -- map build and ducked body state unknown; "
		      "bookmark clock, not a native verified run. Missing ground/moves are not invented.\n");
	if (rec_wt_momq > 1.05)
		print(sprintf("^3replay: this import peaks %.1fx over the %0.0f u/s the "
		              "demo itself reports -- its PATH is sound and its speed "
		              "at the gaps is not\n", rec_wt_momq, rec_wt_momceil));

	rec_wt_segs   = Watch_TrackSegs(rec_wt_track);
	rec_wt_vt0    = rec_wt_t0;
	rec_wt_vt1    = rec_wt_t1;
	rec_wt_winseg = -1;
	if (leg > 0)
		Watch_WindowFind(leg - 1);
	rec_wt_rate   = 1;
	rec_wt_slider = 0.5;
	rec_wt_paused = FALSE;
	rec_wt_rcur   = -1;
	rec_wt_lastreal = cltime;
	rec_wt_clkerr   = 0;
	if (paint)
	{
		if (rec_wt_playmap == "" || strcmp(rec_wt_playmap, serverkey("map")))
		{
			print("add paint: load the demo's map (or a linked port) first\n");
			Watch_Stop();
			Watch_Free();
			return FALSE;
		}
		if (leg > 0 && rec_wt_winseg < 0)
		{
			print("add paint: no samples for this stage\n");
			Watch_Stop();
			Watch_Free();
			return FALSE;
		}
		Spec_HandOver();
		rec_wt_open = TRUE;
		rec_wt_slseq = SaveEvent_Seq();
		Rewind_HandOver();
		localcmd("cmd rec_watch 1\n");
		PVS_Forget();
		UI_CursorRelease(UIC_WATCH);
		Watch_InferLines(0);            // P2753: RunPaint_Read asks for WT_F_RAMPI
		RunPaint_Begin();
		return TRUE;
	}
	// A validated recording takes over. Return your column before the build
	// pass borrows its save slot; rec_watch below transfers the server pin.
	Spec_HandOver();
	rec_wt_open   = TRUE;
	rec_wt_slseq  = SaveEvent_Seq();

	// Patch 789: the board row's picture ("-": an online row without one); a local
	// file under your name, yours.
	if (mark == "" && rec_wt_owner != "" && rec_wt_owner == getplayerkeyvalue(player_localnum, "name"))
		mark = getplayerkeyvalue(player_localnum, "*ahash");
	rec_wt_mark = (mark != "" && mark != "-") ? strzone(mark) : "";

	// Pin the player.  MOVETYPE_NONE maps to PM_NONE, which is what stops the
	// CLIENT predicting as well as the server moving -- build 11's finding.  The
	// input gate in CSQC_Input_Frame covers the round trip until this lands.
	// Patch 477: a browsing rewind hands its pin over first, in this frame.
	Rewind_HandOver();
	localcmd("cmd rec_watch 1\n");

	// The passes that cost anything at load, and between them the reason both a
	// scrub and a frame are cheap: the drawn curve and the segment column are
	// tables by the time anything asks for them.  Patch 431: over the cut only.
	// P2753: what this frame has time for; a longer file is finished over the next ones.
	rec_wt_making = 1;
	wm_steps = 0;
	rec_wt_loadms = (gettime(1) - rec_wt_loadms) * 1000;
	Watch_MakeStep(WT_MAKEFIRST);
	return TRUE;
};

/*
  P2753: the rest of an open, once its tables are whole.  The time in the message is the
  work, not the frames between.
*/
void() Watch_OpenDone =
{
	rec_wt_lastreal = cltime;
	print(sprintf("replay: opened in %.0f ms", rec_wt_loadms), (wm_steps > 1) ? sprintf(" over %g frames\n", wm_steps) : "\n");

	if (!rec_wt_v4 && strstrofs(rec_wt_path, "data/review/review-") != 0)    // a review copy is reduced on purpose
		print("^3replay: this recording is FTESURF-REC 3 -- no ramp contact and no "
		      "pre-clip velocity, so the strafe bar, the board panel and the "
		      "segment column stay off.  Runs recorded from build 24 carry them.\n");

	HUD_AnchorHold(TRUE);           // P1279: your zero waits here; Watch_Stop puts it back
	Watch_Seek(rec_wt_vt0);
	// P1279: the energy zero is the replayed leg's start zone from the first frame (a stage window:
	// its segment's), not whatever box the body is or is not seen standing in.
	if (!Watch_AnchorBase())
		print(sprintf("replay: no start zone for track %g segment %g -- energy reads from its jumps\n",
		              rec_wt_track, (rec_wt_winseg >= 0) ? rec_wt_winseg : rec_wt_startseg));
	Trn_Clear();
	trn_demo = trn_demo_restart = TRUE;
	trn_demo_ready = FALSE;
	if (rec_wt_winseg >= 0)
		print(sprintf("replay: stage %g window %.4f..%.4f s from %.4f (ticks %g..%g, %s)\n",
		              rec_wt_winseg + 1, rec_wt_wint0, rec_wt_wint1, rec_wt_time,
		              rec_wt_wina, rec_wt_winb, rec_wt_winhow));

	// Build 43: so the first Watch_Camera publishes immediately rather than
	// waiting out a throttle window seeded by the last replay this session.
	PVS_Forget();
	UI_CursorClaim(UIC_WATCH);

	print(sprintf("replay: %s  %s  %s  %g samples%s\n",
	              rec_wt_path, rec_wt_owner,
	              Time_TickString(rec_wt_endticks, rec_wt_tickrate), rec_wt_nsamp,
	              rec_wt_abandon ? " (abandoned)" : ""));
	if (rec_wt_hon > 0)                 // P1567
		print(sprintf("replay: with help -- passed on %g time%s, last to %s at %s\n", rec_wt_hon,
		              (rec_wt_hon == 1) ? "" : "s", rec_wt_honame[rec_wt_hon - 1],
		              Time_TickString(rec_wt_hot[rec_wt_hon - 1] / rec_wt_tickrate, rec_wt_tickrate)));

	// Said once per replay rather than once per session, and only when it is
	// off: the panel is the answer to "what am I actually watching" and there
	// is no other route to knowing it exists.  See the chrome's hint line.
	if (!cvar("hud_watch_info"))
		print("        ^5hud_watch_info 1^7 for the run's frame rate, tick rate, "
		      "sample rate and file details\n");
	if (wm_after)                   // P2753: Watch_MakeNow
	{
		localcmd(wm_after);
		strunzone(wm_after);
		wm_after = __NULL__;
	}
};

// A slice of the opening replay's tables, `ms` of it (0: all that is left), and the open's end once they are whole.
void(float ms) Watch_MakeStep =
{
	local float at, left, was;

	at = gettime(2);
	left = ms;
	wm_steps = wm_steps + 1;
	while (rec_wt_making)
	{
		if (ms)
		{
			left = ms - (gettime(2) - at) * 1000;
			if (left <= 0)
				break;
		}
		was = rec_wt_making;
		if (was == 1)
		{
			if (Watch_InferLines(left))
				rec_wt_making = 2;
		}
		else if (was == 2)
		{
			Watch_ZoneEvents(left);
			if (rec_wt_zon != 1 || zone_count <= 0)        // no import, through it, or no zones yet
			{
				Watch_ScanBegin(rec_wt_vt0, rec_wt_vt1);
				rec_wt_making = 3;
			}
		}
		else if (was == 3)
		{
			if (Watch_ScanLines(left))
				rec_wt_making = 4;
		}
		else if (was == 4)
		{
			if (Line_EndStep(0, ms ? WT_MAKEPOINTS : 0))
			{
				Watch_ScanEnd();
				Watch_LineRange();
				Watch_SeqBegin();
				rec_wt_making = 5;
			}
		}
		else if (was == 5)
		{
			if (Watch_SeqLines(left))
			{
				Watch_SeqEnd();
				rec_wt_making = rec_wt_vlate ? 6 : 0;
			}
		}
		else if (Watch_ViewPlace(left))
		{
			rec_wt_vlate  = FALSE;
			rec_wt_making = 0;
		}
		if (was == 6)
			rec_wt_vmapms = rec_wt_vmapms + (gettime(2) - at) * 1000 - (ms ? ms - left : 0);
	}
	rec_wt_loadms = rec_wt_loadms + (gettime(2) - at) * 1000;
	if (!rec_wt_making)
		Watch_OpenDone();
};

// For what cannot wait: a command that reads the replay, a save of its pose, a video of it, a review's mark. FALSE: too
// long a run for one call (the engine ends a script at 100 million steps, and with it the client's; an import of 44 minutes
// takes 71): it is finished in a few big slices, and then the command `after` is run.
float(string after) Watch_MakeNow =
{
	local string s;

	if (!rec_wt_making)
		return TRUE;
	if (rec_wt_nsamp <= WT_MAKEONCE)
	{
		Watch_MakeStep(0);
		return TRUE;
	}
	s = wm_after;
	wm_after = strzone(strcat(s, after));
	if (s)
		strunzone(s);
	return FALSE;
};

float(string path, string ksfmap, float ksfbonus, string ksfstyle) Watch_OpenIn =
{
	return Watch_OpenMode(path, ksfmap, ksfbonus, ksfstyle, FALSE);
};

void(string path, float paint) Watch_OpenBoard =
{
	Watch_OpenMode(path, "", 0, "", paint);
};

// Keep the established one-argument call contract (including compiler lowering).
float(string path) Watch_Open =
{
	return Watch_OpenIn(path, "", 0, "");
};

/*
  Patch 395: stage `seg` (0-based) of the open file.  The window is the
  `stagepost` table from Watch_Scan, else the `stage` records around seg.
  Patch 431: found here and cut to (Watch_SetCut); Watch_Open calls it before
  anything per-sample is built, so a board row builds only its stage.
*/
float(float seg) Watch_WindowFind =
{
	local float a, b;

	rec_wt_winseg = -1;
	rec_wt_wincut = FALSE;
	a = b = -1;
	rec_wt_winhow = "stagepost";
	if (seg >= 0 && seg < WT_STGMAX)
	{
		a = rec_wt_pw0[seg];
		b = rec_wt_pw1[seg];
		if (a < 0)
		{
			rec_wt_winhow = "stage records";
			// Patch 441: the one spelling, shared with the board's line job.
			Watch_StageSpan(seg, 0);
			a = wt_ws_a;
			b = wt_ws_b;
		}
	}
	if (a < 0 || b <= a)
	{
		print(sprintf("replay: no window for stage %g in this file\n", seg + 1));
		return FALSE;
	}
	rec_wt_winseg = seg;
	rec_wt_wina   = a;
	rec_wt_winb   = b;
	rec_wt_wint0  = a * rec_wt_tickrate;
	rec_wt_wint1  = min(b * rec_wt_tickrate, rec_wt_t1);
	rec_wt_wincut = TRUE;
	rec_wt_vt0    = max(rec_wt_t0, rec_wt_wint0 - 1);
	rec_wt_vt1    = rec_wt_wint1;
	return TRUE;
};

/*
  Patch 431: the bar, seeks and playback cut to the window (from 1 s before its
  start), or the whole file back -- rebuilding the per-sample tables when what
  was built does not cover it.  Playback pauses at the cut's end.
*/
void(float on) Watch_SetCut =
{
	local float ms;

	rec_wt_wincut = (on && rec_wt_winseg >= 0);
	rec_wt_vt0 = rec_wt_t0;
	rec_wt_vt1 = rec_wt_t1;
	if (rec_wt_wincut)
	{
		rec_wt_vt0 = max(rec_wt_t0, rec_wt_wint0 - 1);
		rec_wt_vt1 = rec_wt_wint1;
	}
	if (rec_wt_vt0 < rec_wt_bt0 || rec_wt_vt1 > rec_wt_bt1)
	{
		ms = gettime(1);
		Watch_ScanRange(rec_wt_vt0, rec_wt_vt1);
		Watch_BuildSeq();
		print(sprintf("replay: built %.4f..%.4f in %.0f ms\n", rec_wt_vt0, rec_wt_vt1,
		              (gettime(1) - ms) * 1000));
	}
	Watch_LineRange();
	Watch_Seek(rec_wt_time);
};

// Patch 395: play stage `seg` from its start less 1 s, pausing at its end.
float(float seg) Watch_StageWindow =
{
	if (!rec_wt_open)
		return FALSE;
	if (!Watch_WindowFind(seg))
	{
		Watch_SetCut(FALSE);            // the body stays where it is, and so does its zero
		return FALSE;
	}
	Watch_SetCut(TRUE);
	Watch_Seek(rec_wt_vt0);
	Watch_AnchorBase();                 // P1289: the window's stage, not the leg the replay opened on
	rec_wt_paused = FALSE;
	print(sprintf("replay: stage %g window %.4f..%.4f s from %.4f (ticks %g..%g, %s)\n",
	              seg + 1, rec_wt_wint0, rec_wt_wint1, rec_wt_time, rec_wt_wina,
	              rec_wt_winb, rec_wt_winhow));
	return TRUE;
};

/*
===========================================================================
  The chrome
===========================================================================
*/
#define WT_PAD   10                 // panel edge to content, both axes
#define WT_GAP    6                 // between the three rows
#include "cl_playbar.qc"

void(float v) Watch_ScrubTo =
{
	Watch_Seek(rec_wt_vt0 + v * (rec_wt_vt1 - rec_wt_vt0));
};

/*
  The speed slider is 0..1 and 1x is the MIDDLE, which is what was asked for and
  is not what a linear 0.1..4 gives -- that would put 1x at 0.23.  So the two
  halves are separate ranges, 0.1..1 below the centre and 1..4 above it, with a
  dead zone either side of 0.5 so the natural place to let go is exactly 1x.
*/
void(float v) Watch_SetSpeed =
{
	rec_wt_slider = PlayBar_Snap(v);
	rec_wt_rate = PlayBar_Rate(rec_wt_slider);
};

// The same setting from the other end: a console `replay speed 2` means two
// times, not slider position 2.  Inverting the two halves keeps the knob and
// the command describing one value rather than two that drift.
void(float r) Watch_SetRate =
{
	if (r < 0.1) r = 0.1;
	if (r > 4)   r = 4;

	rec_wt_rate = r;
	if (r <= 1)
		rec_wt_slider = ((r - 0.1) / 0.9) * 0.5;
	else
		rec_wt_slider = 0.5 + ((r - 1) / 3) * 0.5;
};

/*
  The chrome, and every number in it is DERIVED.

  Build 24's first cut hardcoded a 46-pixel panel and drew the hint line at
  `small - 1`, and both were wrong for the same underlying reason: the text
  scales with hud_scale and the box did not.  At hud_scale 2 the hint ran out
  through the bottom border, and `small - 1` was a size one pixel off whichever
  rung Font_Px had just snapped to -- which is not a smaller font, it is the same
  font resampled by 0.94, sitting next to crisp text that makes it obvious.  That
  is the exact defect build 21 found in HUD_DrawSeq and wrote a ladder essay
  about; it went straight back in here because these constants were typed rather
  than measured.

  So: two font sizes, both snapped, and every vertical is a sum of those two plus
  named padding.  The panel's height is what its contents came to.

  Reserve fixed transport controls first. Only the name may shrink; a long
  name, a pause or a turn estimate must never move the timeline or buttons.
*/
void() Watch_TogglePause =
{
	Watch_NavClear();
	if (rec_wt_paused && rec_wt_time >= rec_wt_vt1) Watch_Seek(rec_wt_vt0);
	rec_wt_paused = !rec_wt_paused;
};

// The recording has yaw, not cl_yawspeed. Use a short symmetric tick window
// so scrubbing, 4x and a paused frame give the same result. KSF carries turn
// buttons in the .rec; native files may have them only in the .view.
#define WT_TURN_MASK (FSI_TLEFT | FSI_TRIGHT)
#define WT_TURN_SIDE 8
float wt_turn_steps[WT_TURN_SIDE * 2];
float(float key) Watch_TurnEstimate =
{
	local float step, i, j, n, count, time0, t, yaw, a, d, mid, sum, good, nearest, mark, lo, hi;
	local string line;

	if (key == WT_TURN_MASK || !(rec_wt_tickrate > 0)) return 0;
	if (!key && (rec_wt_asrc || !strcmp(rec_wt_source, "ksf"))) return 0;
	mark = rec_wt_ckeys & WT_TURN_MASK;
	lo = rec_wt_t0 - 1;
	hi = rec_wt_t1 + 1;
	if (rec_wt_snc > 0) lo = rec_wt_snt[rec_wt_snc - 1];
	if (rec_wt_snc < rec_wt_snn) hi = rec_wt_snt[rec_wt_snc];
	n = nearest = 0;
	for (step = -1; step <= 1; step += 2)
	{
		time0 = rec_wt_cta;
		yaw = rec_wt_cpa_y;
		count = 0;
		// Bound metadata too: imports interleave ksfbuttons and samples.
		for (i = rec_wt_ccur + step; fabs(i - rec_wt_ccur) <= 3 * WT_TURN_SIDE; i += step)
		{
			if (i < rec_wt_rec0 || i >= rec_wt_recn || count == WT_TURN_SIDE) break;
			line = bufstr_get(rec_wt_rec, i);
			if (!Watch_IsSample(line)) continue;
			if (tokenize(line) <= WT_C_KEYS) break;
			t = stof(argv(WT_C_T));
			a = stof(argv(WT_C_YAW));
			if (!(t > lo && t <= hi && fabs(a) < 16777216 && fabs(yaw) < 16777216)) break;
			if (fabs((t - time0) * step - rec_wt_tickrate) > rec_wt_tickrate * 0.1) break;
			if ((stof(argv(WT_C_KEYS)) & WT_TURN_MASK) != mark) break;
			d = Interp_Arc(yaw, a) * step;
			if (fabs(d) > WT_ASNAP) break;
			if (!count && fabs(d) > 0.1) nearest = TRUE;
			for (j = n; j > 0; j -= 1)
			{
				if (wt_turn_steps[j - 1] <= d) break;
				wt_turn_steps[j] = wt_turn_steps[j - 1];
			}
			wt_turn_steps[j] = d;
			n += 1;
			count += 1;
			time0 = t;
			yaw = a;
		}
	}
	if (!nearest || n < (key ? 5 : 12)) return 0;
	mid = wt_turn_steps[floor(n * 0.5)];
	if (fabs(mid) <= 0.1 || (key == FSI_TLEFT && mid < 0) || (key == FSI_TRIGHT && mid > 0)) return 0;
	// Average only the cluster around the median. Native .rec rounds yaw to
	// tenths; alternating adjacent steps are often one constant turn.
	sum = good = 0;
	for (i = 0; i < n; i += 1)
	if (fabs(wt_turn_steps[i] - mid) <= 0.105)
	{
		sum += wt_turn_steps[i];
		good += 1;
	}
	// Without a button marker require four in five steps to agree (up to
	// three isolated corrections in the full sixteen-step window).
	if (good < 5 || good < n * (key ? 0.6 : 0.8)) return 0;
	return rint(sum / (good * rec_wt_tickrate));
};

string() Watch_TurnLabel =
{
	local float key;
	key = rec_wt_keys & WT_TURN_MASK;
	if (wt_turn_line != rec_wt_ccur || wt_turn_key != key || wt_turn_view != rec_wt_asrc)
	{
		wt_turn_line = rec_wt_ccur;
		wt_turn_key = key;
		wt_turn_view = rec_wt_asrc;
		wt_turn_rate = Watch_TurnEstimate(key);
	}
	if (!wt_turn_rate) return "";
	return sprintf("%s %s ~%g deg/s", key ? "Bind" : "Steady", wt_turn_rate > 0 ? "L" : "R", fabs(wt_turn_rate));
};

void() Watch_ChromeText =
{
	local string name, title, duration;

	if (wt_chrome_title != "" && wt_chrome_cut == rec_wt_wincut &&
	    (!rec_wt_wincut || (wt_chrome_seg == rec_wt_winseg &&
	     wt_chrome_start == rec_wt_wint0 && wt_chrome_end == rec_wt_wint1)))
		return;
	Watch_ChromeTextClear();
	wt_chrome_cut = rec_wt_wincut;
	wt_chrome_seg = rec_wt_winseg;
	wt_chrome_start = rec_wt_wint0;
	wt_chrome_end = rec_wt_wint1;

	name = (rec_wt_owner != "") ? UI_NameShow(rec_wt_owner, 0) : "unknown";
	if (rec_wt_hon > 0)
		name = strcat(UI_NameShow(rec_wt_honame[rec_wt_hon - 1], 0), " (with help)");
	if (rec_wt_wincut)
	{
		duration = Time_TickString((rec_wt_wint1 - rec_wt_wint0) / rec_wt_tickrate, rec_wt_tickrate);
		title = sprintf("Stage %g   %s", rec_wt_winseg + 1, name);
	}
	else
	{
		duration = Time_TickString(rec_wt_endticks > 0 ? rec_wt_endticks : rec_wt_t1 / rec_wt_tickrate, rec_wt_tickrate);
		title = rec_wt_abandon ? strcat("Abandoned  ", name) : name;
	}
	if (strcmp(rec_wt_source, "ksf") == 0)
		title = strcat(sprintf("CS:S %s   ", rec_wt_ksfstyle), title);
	if (wt_review)
		title = wt_review_mark ? sprintf("Review  %s  %.3f s", wt_review_label, wt_review_at) : "Review  /  no marker";
	wt_chrome_title = strzone(title);
	wt_chrome_duration = strzone(duration);
};

string() Watch_ChromeClock =
{
	local float ticks;
	local string clock;

	// Keep the old full-run and stage clock rules, including negative lead-in.
	// Cache an unchanged paused clock, never throttle play/scrub or zone a
	// different playing timestamp every frame. The cut invalidates the duration.
	ticks = rec_wt_wincut ? (rec_wt_time - rec_wt_wint0) / rec_wt_tickrate : Watch_ClockTicks();
	if (rec_wt_paused && wt_chrome_paused != "" && wt_chrome_ticks == ticks)
		return wt_chrome_paused;
	clock = sprintf("%s / %s", Time_TickString(ticks, rec_wt_tickrate), wt_chrome_duration);
	if (!rec_wt_paused)
		return clock;
	if (wt_chrome_paused != "") strunzone(wt_chrome_paused);
	wt_chrome_ticks = ticks;
	wt_chrome_paused = strzone(clock);
	return wt_chrome_paused;
};

void(vector scr) Watch_Chrome =
{
	local vector p;
	local float w, h, y, sp, small, tiny, bw, action;
	local float wsc, pad, gap, th, kw, x;
	local string s;
	local float i, xa, xb, skw, skx, skon, ha;
	local string hs;

	PlayBar_Layout(scr, rec_wt_hon);
	wsc = playbar.scale; small = playbar.small; tiny = playbar.tiny;
	p = playbar.pos; w = playbar.w; h = playbar.h;
	pad = playbar.pad; gap = playbar.gap; y = playbar.y;
	bw = playbar.bw; th = playbar.th; kw = playbar.kw;
	Watch_ChromeText();

	// Published for Timer_DrawPanel, which is drawn EARLIER in the frame -- so
	// this is last frame's value and the timer settles one frame after a
	// hud_scale change.  Publishing it from here rather than recomputing the
	// layout twice is the same trade ui_strafe_bottom makes, and one frame of
	// a panel being 8 px out on a cvar change is not worth a second layout pass.
	rec_wt_chromebot = p_y + h;
	rec_wt_chromeright = p_x + w;

	action = PlayBar_Header(wt_chrome_title, Watch_ChromeClock(), rec_wt_owner, rec_wt_mark,
	                        Watch_TurnLabel(), Watch_CameraName(), rec_wt_paused);
	if (action == PLAYBAR_CLOSE)
	{
		Font_Reset();
		Watch_Stop();
		return;
	}
	if (action == PLAYBAR_CAMERA) Watch_CycleCamera();

	sp = (rec_wt_vt1 > rec_wt_vt0)
	   ? (rec_wt_time - rec_wt_vt0) / (rec_wt_vt1 - rec_wt_vt0) : 0;

	PlayBar_Track(sp);

	/*
	  The t = 0 mark: everything left of it is the approach the padding ring
	  kept, which is time the clock had not started for.

	  BUILD 26 -- IT IS DRAWN UNDER THE TRACK NOW, AND THIS WAS THE REPORT.

	  It used to be a two-pixel FULL-HEIGHT bar in bright amber, cutting through
	  the track at a FIXED position -- and it was the only thing on this bar
	  shaped like a handle, because the scrub bar had no playhead at all (see
	  below).  So the one control-looking object on the control never moved, and
	  it sits near the left end: on an 86s run with the usual 256-sample ring the
	  padding is 3.84s, i.e. 4.5% along, which reads as zero.  "The playback head
	  is stuck at 0" is exactly right about what it looks like and exactly wrong
	  about what it is.

	  So it becomes a gradation on the ruler rather than a control: three pixels
	  tall, hanging below the track, in the amber the timer already uses for a
	  clock that has not started.  It is still a fact worth marking -- it is
	  where the run's own clock begins -- and it is no longer competing with the
	  thing you grab.
	*/
	// Patch 431: in a cut the mark is the stage's start.
	xa = rec_wt_wincut ? rec_wt_wint0 : 0;
	if (rec_wt_vt0 < xa)
	if (rec_wt_vt1 > xa)
		sui_fill([p_x + pad + bw * ((xa - rec_wt_vt0) / (rec_wt_vt1 - rec_wt_vt0)) - kw * 0.5,
		          y + (small + 4) * 0.5 + th * 0.5 + 1],
		         [kw * 0.5, floor(3 * wsc)], SUI_THEME_WARN, 0.9, 0);

	/*
	  THE DEAD AIR, IN RED.  Build 43.

	  ON the track and not below it, unlike the t=0 gradation above -- that one is
	  a single instant and wants to be a tick mark on a ruler, while these are
	  EXTENTS and want to read as parts of the run.  Drawn AFTER the progress fill
	  so a stretch is visible whether it has been played or not: the blue fill
	  would otherwise swallow every mark behind the playhead, which is exactly the
	  half you look at after a run to see where the time went.

	  0.9 rather than 1 so the blue still shows through faintly and the mark reads
	  as part of the bar rather than as a hole in it.

	  A run can legitimately have none of these, and most do; the loop then costs
	  one compare.  Clamped to the track at both ends because a stretch that runs
	  to the last sample would otherwise put half a pixel past the right edge.
	*/
	if (rec_wt_vt1 > rec_wt_vt0)
	for (i = 0; i < rec_wt_idn; i = i + 1)
	{
		if (rec_wt_idt1[i] < rec_wt_vt0 || rec_wt_idt0[i] > rec_wt_vt1)
			continue;                   // Patch 431: outside the cut
		xa = bw * (rec_wt_idt0[i] - rec_wt_vt0) / (rec_wt_vt1 - rec_wt_vt0);
		xb = bw * (rec_wt_idt1[i] - rec_wt_vt0) / (rec_wt_vt1 - rec_wt_vt0);
		xa = bound(0, xa, bw);
		xb = bound(0, xb, bw);
		// Never thinner than a pixel: a two-tick park is a real fact about the
		// run and a zero-width fill is not a mark.
		if (xb - xa < 1)
			xb = xa + 1;
		sui_fill([p_x + pad + xa, y + (small + 4) * 0.5 - th * 0.5],
		         [xb - xa, th], SUI_THEME_BAD, 0.9, 0);
	}
	// Patch 778: the failed attempts, butter, the same way.
	if (rec_wt_vt1 > rec_wt_vt0)
	for (i = 0; i < rec_wt_ftn; i = i + 1)
	{
		if (rec_wt_ft1[i] < rec_wt_vt0 || rec_wt_ft0[i] > rec_wt_vt1)
			continue;
		xa = bound(0, bw * (rec_wt_ft0[i] - rec_wt_vt0) / (rec_wt_vt1 - rec_wt_vt0), bw);
		xb = bound(0, bw * (rec_wt_ft1[i] - rec_wt_vt0) / (rec_wt_vt1 - rec_wt_vt0), bw);
		if (xb - xa < 1)
			xb = xa + 1;
		sui_fill([p_x + pad + xa, y + (small + 4) * 0.5 - th * 0.5],
		         [xb - xa, th], SUI_THEME_WARN, 0.75, 0);
	}
	// P1567: the parts other players ran, with whose they were under the track (the last runner's is the run's).
	if (rec_wt_vt1 > rec_wt_vt0)
	for (i = 0; i < rec_wt_hon; i = i + 1)
	{
		ha = (i > 0) ? rec_wt_hot[i - 1] : min(0, rec_wt_vt0);
		if (rec_wt_hot[i] < rec_wt_vt0 || ha > rec_wt_vt1)
			continue;
		xa = bound(0, bw * (ha - rec_wt_vt0) / (rec_wt_vt1 - rec_wt_vt0), bw);
		xb = bound(0, bw * (rec_wt_hot[i] - rec_wt_vt0) / (rec_wt_vt1 - rec_wt_vt0), bw);
		if (xb - xa < 1)
			xb = xa + 1;
		sui_fill([p_x + pad + xa, y + (small + 4) * 0.5 - th * 0.5],
		         [xb - xa, th], SUI_THEME_INFO, 0.85, 0);
		hs = (i > 0) ? rec_wt_honame[i - 1] : rec_wt_owner;
		if (stringwidth(hs, TRUE, [small * 0.8, small * 0.8]) < xb - xa)
			sui_text([p_x + pad + xa + 2, y + (small + 4) * 0.5 + th * 0.5 + 1], [small * 0.8, small * 0.8],
			         hs, SUI_THEME_INFO, 1, 0);
	}

	/*
	  THE PLAYHEAD, and there was not one.

	  sui_slidercontrol draws NOTHING -- it is sui_action_element plus the drag
	  and keyboard handling, and every caller draws its own track and its own
	  knob (sui_sys.qc:1140).  The speed slider beside this one does exactly that
	  four lines down; this one drew a track and a progress fill and stopped, so
	  the leading edge of the fill was the only indication of where you were and
	  there was nothing to aim a mouse at.

	  Drawn like the speed slider's knob, deliberately: same width, same full row
	  height, same near-white, so the two controls on this row look like the same
	  kind of object.  Clamped a knob's width inside either end so it is still
	  wholly on the bar at t0 and t1 rather than half outside the panel.
	*/
	if (wt_review_mark && rec_wt_vt1 > rec_wt_vt0 && wt_review_at >= rec_wt_vt0 && wt_review_at <= rec_wt_vt1)
	{
		xa = bw * (wt_review_at - rec_wt_vt0) / (rec_wt_vt1 - rec_wt_vt0);
		sui_fill([p_x + pad + xa - 1, y - 2], [3, small + 8], SUI_THEME_WARN, 1, 0);
	}
	PlayBar_Sliders(sp, Watch_ScrubTo, rec_wt_slider, rec_wt_rate, Watch_SetSpeed);

	// --- the hint ---------------------------------------------------------
	//
	// Drawn at a SNAPPED size, and shortened when the window cannot hold the long
	// form.  A string that runs out of the box is worse than a shorter one.
	y = p_y + h - pad - tiny - 2;

	/*
	  THE SKIP TOGGLE, and why it is a visible control rather than only a cvar.

	  Build 25 shipped hud_watch_info defaulting to 0 with nothing anywhere
	  naming it; build 26 got the same feature reported as missing, and the note
	  that came out of it was "A feature nobody can find has not shipped."  A
	  switch that changes what playback DOES is a worse thing to hide than a
	  panel, so it gets a label you can click.

	  ON THE HINT ROW rather than the control row, which costs no layout change
	  at all: the row already exists, `h` is unchanged, and the hint beside it
	  simply measures itself against what is left.  Putting it on the scrub row
	  would have meant re-deriving bw and the two sliders around it.

	  It carries the COUNT because that is the fact the toggle is about -- "skip
	  still (3)" says both that the switch exists and that this particular run
	  has three stretches worth skipping, which the red on the bar above says in
	  the other direction.
	*/
	skon = cvar("hud_watch_skipidle");
	if (rec_wt_idn > 0)
		s = sprintf("skip still (%g)", rec_wt_idn);
	else
		s = "skip still";

	skw = stringwidth(s, TRUE, [tiny, tiny]) + pad;
	skx = p_x + w - pad - skw;

	sui_action_element([skx, y - 2], [skw, tiny + 4], "wt_skip", sui_noop);
	sui_roundbox([skx, y - 2], [skw, tiny + 4], (tiny + 4) * 0.5,
	             sui_is_hovered("wt_skip") ? SUI_THEME_HOVER : SUI_THEME_CHIP, 1);

	// Green only when it is both on AND has something to do.  On with nothing to
	// skip is a true statement about the switch and a misleading one about the
	// run, so it reads as dim -- the same distinction the KIND column makes
	// between "clean" and "--".
	sui_text([skx + pad * 0.5, y], [tiny, tiny], s,
	         (skon && rec_wt_idn > 0) ? SUI_THEME_GOOD : SUI_THEME_DIM, 1, 0);

	if (sui_is_released("wt_skip"))
		localcmd(skon ? "hud_watch_skipidle 0\n" : "hud_watch_skipidle 1\n");

	// Patch 778: and the failed attempts, its twin, left of it.  Patch 820: one switch
	// for both halves of "successful stages only", the skip and the line: lit when either
	// is on (hud_edit sets the line alone), a click clears both or sets both.
	skon = (cvar("hud_watch_skipfail") || !cvar("hud_watch_path_fails"));
	s = (rec_wt_ftn > 0) ? sprintf("successful only (%g failed)", rec_wt_ftn) : "successful only";
	xb = stringwidth(s, TRUE, [tiny, tiny]) + pad;
	if (skx - gap - xb >= p_x + pad)        // a very large hud_watch_scale: left out
	{
	skx = skx - gap - xb;
	sui_action_element([skx, y - 2], [xb, tiny + 4], "wt_skipfail", sui_noop);
	sui_roundbox([skx, y - 2], [xb, tiny + 4], (tiny + 4) * 0.5,
	             sui_is_hovered("wt_skipfail") ? SUI_THEME_HOVER : SUI_THEME_CHIP, 1);
	sui_text([skx + pad * 0.5, y], [tiny, tiny], s,
	         (skon && rec_wt_ftn > 0) ? SUI_THEME_WARN : SUI_THEME_DIM, 1, 0);
	if (sui_is_released("wt_skipfail"))
		localcmd(skon ? "hud_watch_skipfail 0; hud_watch_path_fails 1\n"
		              : "hud_watch_skipfail 1; hud_watch_path_fails 0\n");
	}

	// P1747: the Record window (menu/m_vidrec.qc), which renders this replay to a video file
	s = "record video";
	xb = stringwidth(s, TRUE, [tiny, tiny]) + pad;
	if (skx - gap - xb >= p_x + pad)
	{
		skx = skx - gap - xb;
		sui_action_element([skx, y - 2], [xb, tiny + 4], "wt_vidrec", sui_noop);
		sui_roundbox([skx, y - 2], [xb, tiny + 4], (tiny + 4) * 0.5,
		             sui_is_hovered("wt_vidrec") ? SUI_THEME_HOVER : SUI_THEME_CHIP, 1);
		sui_text([skx + pad * 0.5, y], [tiny, tiny], s, SUI_THEME_BAD, 1, 0);
		if (sui_is_released("wt_vidrec"))
			cvar_set("ui_vidrec_open", "1");    // the menu polls it (a menu command is not CSQC's to run)
	}

	// Patch 431: a stage window's cut, and the way back to the whole run.
	if (rec_wt_winseg >= 0 && skx - gap - p_x - pad >= 4 * tiny)
	{
		s = rec_wt_wincut ? "whole run" : sprintf("stage %g only", rec_wt_winseg + 1);
		xb = stringwidth(s, TRUE, [tiny, tiny]) + pad;
		xb = min(xb, skx - gap - p_x - pad);
		s = UK_Fit(s, xb - pad, tiny);
		skx = skx - gap - xb;
		sui_action_element([skx, y - 2], [xb, tiny + 4], "wt_cut", sui_noop);
		sui_roundbox([skx, y - 2], [xb, tiny + 4], (tiny + 4) * 0.5,
		             sui_is_hovered("wt_cut") ? SUI_THEME_HOVER : SUI_THEME_CHIP, 1);
		sui_text([skx + pad * 0.5, y], [tiny, tiny], s, SUI_THEME_ACCENT, 1, 0);
		if (sui_is_released("wt_cut"))
			Watch_SetCut(!rec_wt_wincut);
	}

	x = p_x + pad;
	bw = skx - gap - x;
	if (bw > tiny * 5)
	{
		xb = UK_TextW("Info", tiny) + pad;
		if (UK_Chip("wt_info", [x, y - 2], [xb, tiny + 4], "Info", tiny, cvar("hud_watch_info")))
			cvar_set("hud_watch_info", cvar("hud_watch_info") ? "0" : "1");
		x += xb + gap;
		bw -= xb + gap;
	}
	if (wt_review_mark && rec_wt_winseg < 0)
	{
		xb = UK_TextW("Jump to marker", tiny) + pad;
		if (xb < bw)
		{
			if (UK_Chip("wt_review", [x, y - 2], [xb, tiny + 4], "Jump to marker", tiny, FALSE))
			{
				Watch_NavClear();
				rec_wt_paused = TRUE;
				Watch_Seek(wt_review_at);
			}
			x += xb + gap;
			bw -= xb + gap;
		}
	}
	if (!strcmp(rec_wt_source, "ksf"))
	{
		s = "Map build unknown";
		xb = UK_TextW(s, tiny) + pad;
		if (xb < bw)
		{
			UK_Text([x, y], tiny, s, SUI_THEME_WARN, 1);
			x += xb;
			bw -= xb;
		}
	}
	s = "Space / Jump: play/pause   Arrows: 5s   Strafe: scrub   Esc: close";
	if (wt_cam_mode == WT_CAM_ORBIT) s = "Space / Jump: play/pause   Hold RMB: orbit   Arrows: 5s";
	if (wt_cam_mode == WT_CAM_FREE) s = "Space / Jump: play/pause   Hold RMB: look   WASD: fly";
	if (UK_TextW(s, tiny) > bw)
		s = wt_cam_mode ? "Space: play/pause   RMB: look" : "Space / Jump: play/pause";
	if (UK_TextW(s, tiny) > bw) s = "Space: play/pause";
	if (UK_TextW(s, tiny) <= bw) UK_Text([x, y], tiny, s, SUI_THEME_DIM, 1);

	Font_Reset();
};

/*
===========================================================================
  hud_watch_info -- WHAT THIS RECORDING ACTUALLY IS.  Build 25.

  Most of it is header keys and cursor state that `replay status` has printed
  since build 24, and repeating them on screen is worth doing only because of
  the three that are NOT in there and cannot usefully be:

  THE RUN'S OWN FRAME RATE, LIVE.  The .view sidecar is one line per RENDERED
  frame and the reader already brackets the two lines it is drawing between
  (Watch_ViewHz, Patch 379: one over their spacing on the knot map).  So that is
  the frame rate the run was actually being played at AT THIS MOMENT -- not an
  average over the file, which is a different and much less interesting number.
  Watch it against the scrub and you can see where the recording's own machine
  struggled.

  THE .rec's MEASURED SAMPLE RATE.  The nominal rate is 66.67, and the recorder's
  own comment measures 65, 64.6 and 43.5 on real files, because a sample is
  written per received PACKET and a packet can carry several usercmds.  Which of
  those you are watching decides how much of the smoothness is interpolation.

  AND THE VIEWER'S OWN FRAME RATE, so the two are distinguishable.  Without it,
  "the run was at 300" and "you are at 300" look like the same statement.

  DRAWN LEFT, UNDER THE CHROME.  rec_wt_chromebot is published by Watch_Chrome
  for exactly this kind of thing (Timer_DrawPanel already reads it), so the panel
  cannot land on top of the scrub bar at any hud_scale.
===========================================================================
*/
float rec_wt_fps;                // the VIEWER's frame rate, smoothed

/*
  HOW TALL THE PANEL IS, counted where the rows are rather than once at the top.

  Build 25 wrote `rows = 14` a hundred lines above the fourteen rows, and build
  26 adds five -- which is exactly the shape of the constant that goes stale.
  Four small numbers, each sitting immediately above the block it counts, is not
  self-deriving but it is countable on one screen, which the single 19 was not.
  Add a row, bump the number three lines above it.
*/
#define WT_INFO_FILE   7        // path, owner, format, map, tag, recorded, size
#define WT_INFO_RUN    5        // leg, time, tick, at, playback
#define WT_INFO_RATE   4        // run fps, your fps, rec rate, samples
#define WT_INFO_STATE  3        // ramp, rows, path

// One row: label left, value right-aligned inside the panel's width.
void(vector p, float w, float sz, float cw, string k, string v) Watch_InfoRow =
{
	sui_text([p_x, p_y], [sz, sz], k, SUI_THEME_DIM, 1, 0);
	sui_text([p_x + w - stringwidth(v, TRUE, [sz, sz]), p_y], [sz, sz], v, SUI_THEME_TEXT, 1, 0);
};

/*
  WHEN THIS RUN WAS RECORDED, out of the header key that already carries it.

  The .rec has no `created` key and does not need one: `runid` is
  strftime("%Y%m%d-%H%M%S") plus the slot (sv_timer.qc:1045), so the answer has
  been in every file since v3.  Sliced rather than parsed into numbers -- three
  stofs would be three ways to be wrong about a field whose only job is to be
  read by a person -- and refused outright below fifteen characters, because a
  runid from some other writer is not a date and must not be printed as one.
*/
string(string id) Watch_RunDate =
{
	if (strlen(id) < 15)
		return "--";
	return sprintf("%s-%s-%s %s:%s",
	               substring(id, 0, 4), substring(id, 4, 2), substring(id, 6, 2),
	               substring(id, 9, 2), substring(id, 11, 2));
};

void(vector scr) Watch_Info =
{
	local vector p;
	local float w, h, sz, cw, lh, y, rows;
	local float span, rechz, viewhz, livehz, tick;
	local string s;

	Font_Set(ui_font_mono);
	sz = Font_Px(7 * ui_cv_scale);
	cw = sz * 0.6;                  // GoogleMed advances 0.6em for every glyph
	lh = sz + 3 * ui_cv_scale;

	rows = WT_INFO_FILE + WT_INFO_RUN + WT_INFO_RATE + WT_INFO_STATE;
	w    = 34 * cw;                 // the widest row, in characters
	h    = WT_PAD * 2 + rows * lh;

	p = [12, rec_wt_chromebot + 10, 0];
	if (p_y + h > scr_y - 12)
		p_y = scr_y - 12 - h;       // a short window pushes it up rather than off

	sui_style_panel(p, [w + WT_PAD * 2, h], 8 * ui_cv_scale, 0.98);

	p_x = p_x + WT_PAD;
	y   = p_y + WT_PAD;

	/*
	  The three rates.

	  span is the .rec's own, padding included, so rechz is measured over exactly
	  the samples the file holds rather than over the run clock -- a file with 256
	  samples of pre-start ring has a real 3.8s of them and they are real samples.

	  The .view's average is taken over the same span deliberately, even though
	  the sidecar has no coverage over the negative padding: the two numbers are
	  then in the same denominator and the ratio between them is the frames per
	  tick, which is the thing worth reading off two adjacent rows.  The live one
	  below is exact and is what to trust for a moment.
	*/
	span   = rec_wt_t1 - rec_wt_t0;
	rechz  = (span > 0.001) ? (rec_wt_nsamp / span) : 0;
	viewhz = (span > 0.001) ? ((rec_wt_viewn - rec_wt_view0) / span) : 0;

	tick   = rec_wt_tickrate;
	if (tick <= 0) tick = PM_TICK;
	livehz = Watch_ViewHz();

	s = rec_wt_path;
	if (strlen(s) > 34)
		s = substring(s, strlen(s) - 34, 34);
	Watch_InfoRow([p_x, y], w, sz, cw, "", s);                              y = y + lh;

	Watch_InfoRow([p_x, y], w, sz, cw, "owner",
	              (rec_wt_owner != "") ? rec_wt_owner : "unknown");           y = y + lh;

	/*
	  What kind of run this is -- the same states the leaderboard shows, from the
	  same source.  A REC 3 file cannot answer (its header has no `flags` key),
	  and saying so is the point: the alternative is asserting one of the others,
	  which would be a guess about somebody's run.

	  BUILD 44: FOUR WORDS, FROM FS_RunClass.  This was a truth test on the whole
	  masked word, which was correct while the mask admitted only TF_PRACTICE and
	  TF_SHADOW and stops being correct the moment it admits anything else -- and
	  the mask two thousand lines up now admits two more bits.  A test that is
	  right because of what a distant line masks out is the shape of bug this
	  build is fixing one level up.  This is the second of the three readers the
	  shared classifier exists to keep in step; the third is cl_timer.qc's
	  sub-label, which this same panel draws through Timer_DrawPanel.
	*/
	if (rec_wt_foreign)         s = strcat(Watch_SourceName(), " import (not verified)");
	else if (!rec_wt_v4)        s = "rec3  unknown";
	else                       s = strcat("rec4  ",
	                                      FS_RunKindName(rec_wt_flags));
	Watch_InfoRow([p_x, y], w, sz, cw, "format", s);                        y = y + lh;

	/*
	  WHICH MAP, and whether it is the one under you.

	  Watch_Open already prints this as a console warning when they differ, and a
	  warning that scrolled past ten replays ago is not an answer to "why is the
	  camera flying through nothing".  Same comparison, on screen, permanently.

	  No colour code in it, deliberately: Watch_InfoRow right-aligns on
	  strlen(v) and a ^1 is two characters that occupy no width, so a coloured
	  value would sit four characters off the edge every other row.
	*/
	s = (rec_wt_map != "") ? rec_wt_map : "unknown";
	if (rec_wt_map != "")
	if (strcmp(rec_wt_map, serverkey("map")))
		s = strcat(s, !strcmp(rec_wt_playmap, serverkey("map")) ? " (linked build)" : " (elsewhere)");
	Watch_InfoRow([p_x, y], w, sz, cw, "map", s);                           y = y + lh;

	// _shadow.rec files are resumed segmented runs; the file word stays for every reader.
	Watch_InfoRow([p_x, y], w, sz, cw, "tag", (rec_wt_tag == RT_SHADOW) ? "segmented" : FS_TagName(rec_wt_tag));       y = y + lh;

	Watch_InfoRow([p_x, y], w, sz, cw, "recorded",
	              rec_wt_foreign ? "unknown (import)" : Watch_RunDate(rec_wt_runid));                              y = y + lh;

	/*
	  How big the two files are, in LINES rather than bytes: buf_getsize is free
	  and a byte count would be a guess at the average line length of a format
	  whose lines vary by a factor of three.

	  These are whole-file counts and the `samples` row below is the payload, so
	  the difference between them is the header plus every split, checkpoint and
	  board record -- which is the one thing neither number says on its own.
	*/
	Watch_InfoRow([p_x, y], w, sz, cw, "file",
	              sprintf("%g rec  %g view lines",
	                      rec_wt_recn, rec_wt_viewn));                        y = y + lh;

	// Build 57: the LEG and the segment it began at, which stopped being one
	// number when stage 1 became a leg -- a stage-1 run and a full run both read
	// `seg 0`, and only `leg` tells them apart.
	Watch_InfoRow([p_x, y], w, sz, cw, "leg",
	              sprintf("track %g  leg %g  seg %g",
	                      rec_wt_track, rec_wt_leg, rec_wt_startseg));        y = y + lh;

	Watch_InfoRow([p_x, y], w, sz, cw, "time",
	              sprintf("%s  %g ticks",
	                      Time_TickString(rec_wt_endticks, tick),
	                      rec_wt_endticks));                                 y = y + lh;

	/*
	  The tick the run was SIMULATED at, and the padding ring in front of it.

	  Both matter for the same reason and neither was on screen: a 100Hz bhop
	  recording and a 66.7Hz surf one are different files that look identical
	  here, and the span before t=0 is approach rather than run -- the trailer
	  counts it, so this prints the trailer's own number rather than deriving one
	  from t0, which is the disagreement build 25's stage slices turned out to be.

	  The Hz deliberately stays on the `rec rate` row below and is not repeated
	  here: that row already frames it as measured-against-nominal, and two rows
	  of one number is the thing this panel exists to avoid.
	*/
	Watch_InfoRow([p_x, y], w, sz, cw, "tick",
	              sprintf("%.4f s   pad %g samples", tick, rec_wt_pad));     y = y + lh;

	Watch_InfoRow([p_x, y], w, sz, cw, "at",
	              sprintf("%.3f  of %.3f..%.3f",
	                      rec_wt_time, rec_wt_t0, rec_wt_t1));                 y = y + lh;

	Watch_InfoRow([p_x, y], w, sz, cw, "playback",
	              sprintf("%.2fx%s", rec_wt_rate,
	                      rec_wt_paused ? "  paused" : ""));                 y = y + lh;

	// --- the three rates, together, because they are only useful compared ---
	/*
	  "no sidecar" rather than two zeros, and this is not cosmetic.

	  The run's frame rate is a property of the .view, and a .rec with no .view
	  beside it has no answer -- a recording made before build 17, or a fixture,
	  or a run whose sidecar was lost.  Printing 0 there says "that machine
	  rendered no frames", which is a claim about somebody's run rather than an
	  admission that the file cannot say.  The leaderboard's clean/stitched column
	  makes the same distinction for the same reason.
	*/
	Watch_InfoRow([p_x, y], w, sz, cw, "run fps",
	              (rec_wt_view >= 1)
	                ? sprintf("%.0f now  %.0f avg", livehz, viewhz)
	                : "no sidecar");                                        y = y + lh;

	Watch_InfoRow([p_x, y], w, sz, cw, "your fps",
	              sprintf("%.0f", rec_wt_fps));                              y = y + lh;

	Watch_InfoRow([p_x, y], w, sz, cw, "rec rate",
	              sprintf("%.1f Hz of %.1f", rechz,
	                      (tick > 0) ? (1 / tick) : 0));                    y = y + lh;

	Watch_InfoRow([p_x, y], w, sz, cw, "samples",
	              sprintf("%g rec  %g view", rec_wt_nsamp,
	                      rec_wt_viewn - rec_wt_view0));                      y = y + lh;

	Watch_InfoRow([p_x, y], w, sz, cw, "ramp",
	              (inf_why[0] == INF_INFERRED)
	                ? sprintf("%g  inferred, no plane", rec_wt_rc ? 1 : 0)
	              : (inf_why[0] != INF_MEASURED)
	                ? Infer_Name(inf_why[0])
	                : sprintf("%g  %.2f %.2f %.2f", rec_wt_rc ? 1 : 0,
	                          rec_wt_gnorm_x, rec_wt_gnorm_y, rec_wt_gnorm_z));  y = y + lh;

	Watch_InfoRow([p_x, y], w, sz, cw, "rows",
	              sprintf("%g seq (%g)  %g board", rec_wt_sqn,
	                      rec_wt_sqshown, rec_wt_bdn_n));                     y = y + lh;

	Watch_InfoRow([p_x, y], w, sz, cw, "path",
	              sprintf("%g pts  %g tele  %g ev",
	                      ln_n[0], ln_bkn[0], rec_wt_evn));

	Font_Reset();
};

/*
  sui_begin / sui_end bracket every frame that draws with sui, and they are here
  rather than in cl_main.qc so that the one caller cannot forget: sui_end is what
  clears the click-once actions, and without it sui_is_released would latch true
  forever and the close button would fire on every subsequent frame.
*/
// P2753: how far an opening replay is.  Not for one that is done in a blink.
void(vector scr) Watch_MakeDraw =
{
	local float f, px;
	local string s;

	if (wm_steps < 12)
		return;
	// contact 10%, zones 15%, samples to 50%, the line's tables, the column to 85%, the view to 100%
	if (rec_wt_making == 1)
		f = max(0, wn_i) / max(1, rec_wt_recn) * 0.1;
	else if (rec_wt_making == 2)
		f = 0.1 + rec_wt_zat / max(1, rec_wt_recn) * 0.05;
	else if (rec_wt_making == 4)
		f = 0.5;
	else if (rec_wt_making == 6)
	{
		f = 0.85;
		if (wv_step == 2 || wv_step == 5)
			f = 0.87 + 0.1 * bound(0, wv_i / max(1, rec_wt_viewn), 1);
		else if (wv_step != 1)
			f = 0.97;
	}
	else
	{
		f = bound(0, (wm_i - rec_wt_bline) / max(1, rec_wt_recn - rec_wt_bline), 1) * 0.35;
		f = f + ((rec_wt_making == 5) ? 0.5 : 0.15);
	}
	s = sprintf("Opening the replay  %d%%", floor(f * 100));
	Font_Set(ui_font_ui);
	px = Font_Px(max(12, 11 * ui_cv_scale));
	HUD_TextC([scr_x * 0.5, scr_y * 0.42], s, px, '1 1 1', 0.9);
	Font_Reset();
};

void(vector scr) Watch_Draw =
{
	if (!rec_wt_open)
	{
		rec_wt_chromebot = rec_wt_chromeright = 0;
		return;
	}

	// SUI has one click queue/hit list. A front modal must consume it, not
	// the playback chrome behind it. The camera, HUD and clock keep running.
	if (ui_cursor_claims & ~UIC_WATCH)
		return;
	if (vrec_state)                 // P1747: never in a video
		return;
	if (rec_wt_making)
	{
		Watch_MakeDraw(scr);
		return;
	}

	sui_begin(scr_x, scr_y);
	Watch_Chrome(scr);

	// AFTER the chrome, which is what publishes rec_wt_chromebot -- this panel
	// hangs off it, so drawing first would lay it out against last frame's.
	if (rec_wt_open && cvar("hud_watch_info"))
		Watch_Info(scr);

	sui_end();
};

/*
===========================================================================
  Per frame
===========================================================================
*/
// No extra whole-file pass in Watch_Open: large demos already approach its QC budget.
void() Watch_Trainer =
{
	local float i, n, t, dt, fl, st, yaw, side, sp, rateok;
	local vector vel;
	local string s;

	ui_trn_on = cvar("hud_trainer");
	if (!ui_trn_on)
	{
		if (trn_haveyaw || trh_n) Trn_Clear();
		trn_demo_restart = TRUE;
		trn_demo_ready = FALSE;
		return;
	}
	ui_trn_split = cvar("hud_trainer_split");
	if (trn_demo_restart || wt_trn_split != ui_trn_split || rec_wt_time < wt_trn_last)
	{
		Trn_Clear();
		trn_clock = 1;              // avoid the sampler's zero-time flick sentinel in the pad
		wt_trn_at = rec_wt_rec0;
		wt_trn_have = FALSE;
		wt_trn_broke = 0;
		wt_trn_split = ui_trn_split;
		trn_demo_restart = FALSE;
	}
	trn_demo_missing = !wt_trn_moves;
	trn_demo_ready = FALSE;
	trn_demo_contact = (rec_wt_v4 && (!rec_wt_foreign || rec_wt_inf));
	trn_tick = rec_wt_tickrate;
	trn_cap = wt_trn_cap;
	trn_haveaa = (wt_trn_aa > 0 && wt_trn_speed > 0 && wt_trn_cap > 0);
	trn_gain = Strafe_AirGain(wt_trn_aa, wt_trn_speed, trn_tick, 1, trn_cap);
	trn_binds = Strafe_CapBinds(wt_trn_aa, wt_trn_speed, trn_tick, 1, trn_cap);
	rateok = (trn_demo_contact && trn_haveaa);
	if (trn_demo_missing)
		return;

	for (i = 0; i < WT_TRN_BUDGET; i = i + 1)
	{
		if (wt_trn_at >= rec_wt_recn) break;
		s = bufstr_get(rec_wt_rec, wt_trn_at);
		n = tokenize(s);
		if (!Watch_IsSample(s))
		{
			if (argv(0) == "warp" || argv(0) == "resume" || argv(0) == "retry")
			{
				Trn_Break();
				wt_trn_have = FALSE;
			}
			wt_trn_at = wt_trn_at + 1;
			continue;
		}
		t = stof(argv(WT_C_T));
		if (t > rec_wt_time) break;
		if (n < 14)
		{
			trn_demo_missing = TRUE;
			Trn_Break();
			return;
		}
		yaw = stof(argv(WT_C_YAW));
		side = stof(argv(WT_C_MOVE + 1));
		vel = [stof(argv(WT_C_VEL)), stof(argv(WT_C_VEL + 1)), stof(argv(WT_C_VEL + 2))];
		fl = Watch_Flags(wt_trn_at);
		st = TRS_AIR;
		if (fl & (WT_F_RAMP | WT_F_RAMPI)) st = TRS_RIDE;
		if (fl & WT_F_ONGROUND) st = TRS_GROUND;
		sp = vlen([vel_x, vel_y, 0]);
		dt = trn_tick;
		if (wt_trn_have) dt = t - wt_trn_last;
		// Repeated clocks contain no elapsed motion. Gaps cannot pair unrelated gestures.
		if (dt < 0 || dt > 0.25)
		{
			Trn_Break();
			dt = trn_tick;
		}
		while (wt_trn_broke < rec_wt_bkln)
		{
			if (rec_wt_bkl[wt_trn_broke] > wt_trn_at) break;
			if (rec_wt_bkl[wt_trn_broke] == wt_trn_at) Trn_Break();
			wt_trn_broke = wt_trn_broke + 1;
		}
		if (dt > 0) Trn_Sample(dt, yaw, side, sp, st, rateok);
		wt_trn_last = t;
		wt_trn_have = TRUE;
		wt_trn_at = wt_trn_at + 1;
	}
	// A budget cut exposes no stale grades; the next frame resumes this same cursor.
	trn_demo_ready = (i < WT_TRN_BUDGET);
};

// At 49 minutes the float clock advances in 1/4096 s increments. Adding
// 1/3840 s afresh every frame loses 6.25% of the playback rate. Carry only
// that rounding remainder, independently of the frame pacer's rec_wt_clkerr.
void(float step) Watch_VideoStep =
{
	local float before, delta;
	before = rec_wt_time;
	delta = step + rec_wt_subframe;
	rec_wt_time = before + delta;
	rec_wt_subframe = delta - (rec_wt_time - before);
};

// P2398: the menu's Review tab (m_review.qc) names one downloaded review copy, its map and its sha256, then starts that
// map locally; this opens the copy once the world is up and pauses at its marker. Only in a local game, only
// data/review/review-<digits>.rec with that digest, and only within 120 s of the request.
float wt_review_checked;
string(float fh, int quota) Watch_HashStep = #0:file_sha256_step;

// The file's sha256 (lowercase hex), "!" when it cannot be read. FILE_READSTREAM is 10 (sh_streamfile.qc's name).
string(string path) Watch_FileSha =
{
	local filestream fh;
	local float k;
	local string h;
	fh = fopen(path, 10);
	if (fh < 0) return "!";
	h = "";
	for (k = 0; k < 4096 && !strcmp(h, ""); k++)       // 256 MB at 64 KB a step
		h = Watch_HashStep(fh, 65536i);
	fclose(fh);
	return strcmp(h, "") ? h : "!";
};

void() Watch_ReviewPending =
{
	local string id, level, path, want;
	local float i, c, age, ok;
	id = cvar_string("ui_review_id");
	// Only an engine that takes these from the player's own menu alone (P2398); the menu empties the id at its next start.
	if (!strcmp(id, "") || !(cvar_type("ui_review_id") & CVAR_TYPEFLAG_PRIVATE)) { wt_review_checked = TRUE; return; }
	level = cvar_string("ui_review_map");
	want = cvar_string("ui_review_sha");
	age = gettime(0) - cvar("ui_review_start");
	if (age >= 0 && age < 120 && isserver() && !isdemo())
	if (!strcmp(serverkey("map"), "") || cl_worldloading || cltime < 0.25)
		return;                     // still loading: ask again next frame
	wt_review_checked = TRUE;
	if (!isserver() || isdemo() || age < 0 || age >= 120 || strcmp(serverkey("map"), level) || strlen(id) > 18) return;
	for (i = 0; i < strlen(id); i++)
	{
		c = str2chr(id, i);
		if (c < 48 || c > 57) return;
	}
	// data/ itself, never a package's review/ (QC_FixFileName's fallback), and only the bytes the menu checked
	path = strcat("data/review/review-", id, ".rec");
	if (strlen(want) != 64 || strcmp(Watch_FileSha(path), want))
	{ print("review: the copy on disk is not the one the Review tab downloaded: not opened\n"); return; }
	rec_wt_noview = TRUE;
	ok = Watch_Open(path);
	rec_wt_noview = FALSE;
	if (!ok) return;
	if (strcmp(rec_wt_map, level) || tokenize(bufstr_get(rec_wt_rec, 1)) != 4 || strcmp(argv(0), "review") || strcmp(argv(1), id))
	{ print("review: wrong recording or map\n"); Watch_Stop(); return; }
	wt_review = TRUE;
	wt_review_label = "";
	if (!strcmp(argv(2), "state")) wt_review_label = "Position / speed";
	if (!strcmp(argv(2), "snapshot")) wt_review_label = "Resume";
	if (!strcmp(argv(2), "physents")) wt_review_label = "Collision objects";
	if (!strcmp(argv(2), "finish")) wt_review_label = "Finish";
	wt_review_at = stof(argv(3));
	wt_review_mark = (strcmp(wt_review_label, "") && strcmp(argv(3), "-") && wt_review_at >= rec_wt_t0 && wt_review_at <= rec_wt_t1);
	Watch_ChromeTextClear();
	rec_wt_paused = TRUE;
	if (wt_review_mark)
	if (Watch_MakeNow(sprintf("replay seek %.4f\n", wt_review_at)))
		Watch_Seek(wt_review_at);
	print(sprintf("review: recorded route only; paused at %.4f s (%s)\n", rec_wt_time, wt_review_mark ? wt_review_label : "no marker"));
};

void(float navfocus) Watch_Frame =
{
	local float dt, i, dtcl, was;
	local vector e;
	local string s;

	rec_wt_on = FALSE;
	if (!wt_review_checked) Watch_ReviewPending();
	if (!rec_wt_open)
		return;
	if (SaveEvent_Seq() != rec_wt_slseq)
	{
		rec_wt_slseq = SaveEvent_Seq();
		if (FS_SlopOp(SaveEvent_Slop()) == SLOP_LOADED)
		{
			Watch_Stop();
			return;
		}
	}

	// The map changed under us.  The camera would be flying through another
	// map's geometry, and the frozen player is a different edict now.
	if (rec_wt_playmap != "")
	if (strcmp(rec_wt_playmap, serverkey("map")))
	{
		Watch_Stop();
		return;
	}

	if (runpaint_on)
		return;                    // the cinematic has its own contact clock, not a scrubber

	if (rec_wt_making)              // P2753: your own view stays up until the replay can be shown
	{
		Watch_MakeStep(wm_after ? WT_MAKEHURRY : WT_MAKEMS);
		if (rec_wt_making)
			return;
	}

	// Patch 778: the line filter's switch rebuilds what was built, as a cut does.
	if (rec_wt_ftn > 0)
	if (rec_wt_ftline != (cvar("hud_watch_path_fails") != 0))
	{
		Watch_ScanRange(rec_wt_bt0, rec_wt_bt1);
		Watch_BuildSeq();
		Watch_LineRange();
		Watch_Seek(rec_wt_time);
		print(sprintf("replay: line rebuilt, failed attempts %s\n",
		              rec_wt_ftline ? "shown" : "left out"));
	}

	Watch_ViewLate();

	dt = cltime - rec_wt_lastreal;
	rec_wt_lastreal = cltime;
	dtcl = dt;
	// Patch 379: cltime is a float32 of map uptime (0.24 ms steps after an hour,
	// 2 ms after 4.5); clframetime is exact but the frame pacer moves it off the
	// cltime delta by up to half a frame (cl_main.c:7572).  The difference is
	// banked and paid once past half a frame (missed time, an unrendered
	// stretch), so the clock cannot drift from cltime.  A per-frame choice
	// between the two drifts whenever it is not the same choice every frame.
	if (clframetime > 0)
	{
		rec_wt_clkerr = rec_wt_clkerr + dt - clframetime;
		dt = clframetime;
		if (fabs(rec_wt_clkerr) > clframetime * 0.5 + cltime * 0.00000024)
		{
			dt = dt + rec_wt_clkerr;
			rec_wt_clkerr = 0;
		}
	}
	if (dt < 0 || dt > 0.5)             // a hitch, a load, or the first frame
		dt = 0;
	if (rec_wt_vhitch)                  // P1953: or the view's placing
	{
		rec_wt_vhitch = rec_wt_vhitch - 1;
		rec_wt_clkerr = 0;
		dt = 0;
	}

	/*
	  BUILD 25: the VIEWER's frame rate, for the info panel.

	  Exponentially smoothed at about a fifth of a second, which is the same time
	  constant the strafe bar's turn window uses and for the same reason: 1/dt on
	  a single frame is a number that swings by a third at 300 fps and reads as
	  noise rather than as a rate.  Taken here because this is where the replay
	  already measures real elapsed time, before the playback rate scales it --
	  rec_wt_time's clock is the recording's and this one has to be yours.
	*/
	if (dt > 0)
		rec_wt_fps = rec_wt_fps + ((1 / dt) - rec_wt_fps) * (dt / 0.2 > 1 ? 1 : dt / 0.2);

	if (!navfocus) Watch_EndLook();
	wt_cam_dt = (navfocus && !vrec_state) ? dt : 0;
	Watch_NavFrame(dt, navfocus);
	if (!rec_wt_paused)
	{
		was = rec_wt_time;
		if (vrec_state == 2)
			Watch_VideoStep(dt * rec_wt_rate);
		else
			rec_wt_time = rec_wt_time + dt * rec_wt_rate;
		if (rec_wt_time >= rec_wt_vt1)
		{
			rec_wt_time   = rec_wt_vt1;
			rec_wt_paused = TRUE;        // hold on the last frame rather than
		}                               // snapping back to your own body
		ui_anch_stamp = rec_wt_time;    // P1289: playing on is not a seek; a latch is stamped with this

		/*
		  ---- AND SKIP THE DEAD AIR.  Build 43. ------------------------------

		  Only while PLAYING, and that is the whole of the gating this needs.  A
		  pause is someone looking at a still frame -- including, deliberately,
		  a still frame inside a parked stretch, which is exactly where you would
		  pause to see what the player was doing -- and yanking the clock out
		  from under that would make the pause useless.  A drag is a pause too:
		  sui_slidercontrol calls Watch_ScrubTo, which sets rec_wt_time directly
		  and does not come through here, so a scrub INTO a stretch stays where
		  it was put and only starts skipping when you press play again.  That
		  falls out of the structure rather than needing a test, and it is the
		  behaviour you want: the marks are on the bar to be scrubbed to.

		  THROUGH Watch_Seek AND NOT BY WRITING rec_wt_time.  Watch_Seek is the
		  one entry point that invalidates all four cursor caches -- the view
		  block, the split list, the segment column and the board -- and a jump
		  of thirty seconds that skipped them would leave the panels describing
		  where the clock used to be.  That is the same reason Watch_ScrubTo goes
		  through it.

		  Landed just PAST the end of the stretch rather than exactly on it, by
		  one tick.  Exactly on it re-enters the same span on the next frame if
		  the sample at that boundary is still under the threshold, which it is
		  by construction -- the span closes on the first FAST sample, so its end
		  time is a tick after the last slow one.  Half a tick of margin costs
		  nothing and removes a loop that would otherwise be possible.
		*/
		if (rec_wt_idn > 0)
		if (!wt_review && cvar("hud_watch_skipidle"))
		for (i = 0; i < rec_wt_idn; i = i + 1)
		{
			if (rec_wt_time < rec_wt_idt0[i])
				break;                  // the spans are in order; the rest are ahead
			if (rec_wt_time < rec_wt_idt1[i])
			{
				Watch_Seek(rec_wt_idt1[i] + rec_wt_tickrate);
				break;
			}
		}

		// Patch 778: and the failed attempts, landing WT_FAILLEAD before the one that
		// succeeded, so you see it leave the box.  Only a jump that saves more than
		// WT_FAILLEAD is taken: a stage window's 1 s lead-in starts inside the span.
		// Not the stage a window is cut to (an abandoned one's span is all of it), and
		// not at the cut's end, which the window-end check below owns.
		if (rec_wt_ftn > 0)
		if (rec_wt_time < rec_wt_vt1)
		if (!wt_review && cvar("hud_watch_skipfail"))
		for (i = 0; i < rec_wt_ftn; i = i + 1)
		{
			if (rec_wt_time < rec_wt_ft0[i])
				break;
			if (rec_wt_wincut)
			if (rec_wt_ftseg[i] == rec_wt_winseg)
				continue;
			if (rec_wt_time < rec_wt_ft1[i] - 2 * WT_FAILLEAD)
			{
				// P2272: a video's skips (cl_vidrec.qc VRec_FailSkip counts them) stay out of its corner
				s = sprintf("replay: skipped failed stage %g attempts %.3f..%.3f\n",
				            rec_wt_ftseg[i] + 1, rec_wt_time, rec_wt_ft1[i] - WT_FAILLEAD);
				if (vrec_state)
					dprint(s);
				else
					print(s);
				Watch_Seek(rec_wt_ft1[i] - WT_FAILLEAD);
				break;
			}
		}

		// Patch 395: a stage window's end, on a playback crossing (after the idle
		// skip, so a skip over it counts; a seek or scrub does not).  Patch 431:
		// the cut ends there, so the pause above has already happened.
		if (rec_wt_wincut)
		if (was < rec_wt_vt1)
		if (rec_wt_time >= rec_wt_vt1)
		{
			Watch_Seek(rec_wt_vt1);
			rec_wt_paused = TRUE;
			print(sprintf("replay: stage %g window end %.4f -- paused\n",
			              rec_wt_winseg + 1, rec_wt_time));
		}
	}

	Watch_ZoneEvents(WT_ZONEMS);    // Patch 750: before the sample's splits read the table
	Watch_Sample();
	Watch_Trainer();
	rec_wt_on = TRUE;

	// `replay trace frames`: turnrate is ui_turnrate, i.e. the previous frame's.
	if (rec_wt_trfn > 0)
	{
		e = Watch_Eye();
		print(sprintf("wtf %.6f %.6f %.5f %.3f ", dtcl, clframetime, rec_wt_time, e_z),
		      sprintf("%.3f %.1f %.3f %g\n", rec_wt_yaw, ui_turnrate, rec_wt_rate,
		              rec_wt_paused));
		rec_wt_trfn = rec_wt_trfn - 1;
		if (rec_wt_trfn <= 0)
			print("wtfe\n");
	}
};

float(float evtype, float scanx, float chary, float devid, float repeated) Watch_InputEvent =
{
	if (!rec_wt_open)
		return FALSE;
	if (rec_wt_making)              // P2753: nothing to seek or click yet, but Escape gives up
	{
		if (evtype != IE_KEYDOWN || scanx != K_ESCAPE)
			return FALSE;
		Watch_Stop();
		return TRUE;
	}

	if (evtype == IE_MOUSEDELTA && wt_cam_look)
	{
		wt_cam_ang = Spec_MouseAngles(wt_cam_ang, scanx, chary, wt_cam_mode == WT_CAM_ORBIT ? 80 : 89);
		return TRUE;
	}

	// The cursor.  sui wants absolute positions and gets them because
	// setcursormode(TRUE) put kdm_game into key_dest_absolutemouse, which is
	// what makes the engine call CSQC_MousePosition instead of CSQC_MouseMove.
	// Returning TRUE is not optional: the deltas are zeroed only on a true
	// return, so forgetting it leaves the view turning under the cursor.
	if (evtype == IE_MOUSEABS)
	{
		sui_input_event(evtype, scanx, chary, devid);
		return TRUE;
	}

	if (evtype == IE_KEYDOWN || evtype == IE_KEYUP)
	{
		// Click and look take priority over gameplay binds on MOUSE1 and MOUSE2.
		if (wt_cam_mode && scanx == K_MOUSE2)
		{
			if (evtype == IE_KEYDOWN && !repeated && !vrec_state && UI_CursorHeld() == UIC_WATCH)
			{
				wt_cam_look = TRUE;
				UI_CursorRelease(UIC_WATCH);
			}
			return TRUE;
		}
		// The primary mouse buttons remain the chrome's, even if rebound.
		if (scanx == K_MOUSE1 || scanx == K_MOUSE2)
		{
			// Opening a viewer can leave SUI's mouse asleep, or a reflow can
			// move the controls under a resting pointer. Test the hit now.
			if (evtype == IE_KEYDOWN)
				_sui_mouse_move(_cursor_position, FALSE);
			sui_input_event(evtype, scanx, chary, devid);
			return TRUE;
		}
		if (wt_navix >= 0)
		{
			if (evtype == IE_KEYUP || wt_navrepeat) return wt_naveaten;
			if (wt_navdir[wt_navix])
			{
				if (wt_cam_mode == WT_CAM_FREE) return FALSE;  // strafe, don't seek
				wt_navowned[wt_navix] = wt_navactive[wt_navix] = TRUE;
				rec_wt_paused = TRUE;
				if (Watch_NavDirection())
					Watch_Seek(rec_wt_time + wt_navdir[wt_navix] * rec_wt_tickrate);
				return TRUE;
			}
			wt_navowned[wt_navix] = TRUE;  // jump: take its repeats/up even after a rebind
		}
		if (evtype == IE_KEYUP) return FALSE;
		if (scanx == K_SPACE || scanx == K_ENTER || wt_navix >= 0)
		{
			if (!repeated && !vrec_state && !(UI_CursorHeld() & ~UIC_WATCH)) Watch_TogglePause();
			return TRUE;
		}
		// Escape closes.  keys.c:3205 says csqc may steal it, and the board is
		// open with key_dest still kdm_game, so the test there passes and the
		// menu does not open behind us.
		if (scanx == K_ESCAPE)
		{
			Watch_Stop();
			return TRUE;
		}
		if (scanx == K_LEFTARROW)
		{
			Watch_Seek(rec_wt_time - 5);
			return TRUE;
		}
		if (scanx == K_RIGHTARROW)
		{
			Watch_Seek(rec_wt_time + 5);
			return TRUE;
		}
	}

	return FALSE;
};

/*
  `replay` -- the command.

  The name is free: nothing in the engine registers it.  That had to be checked
  rather than assumed, because PF_cs_registercommand is `if (!Cmd_Exists(...))`
  and therefore SILENTLY does nothing when the name is taken -- the command would
  simply never arrive and nothing would say why.
*/
// BUILD 57: `leg` is the LEG -- 0 the full run, k stage k -- as FS_RunPath takes it.
string(float track, float leg, string tag) Watch_LegPath =
{
	return FS_RunPath(serverkey("map"), track, leg, -1, tag, "rec");
};

/*
  The best archived run on a leg: the archive is sorted by name and the names are
  zero-padded tick counts, so the first match IS the fastest.  That property is
  the whole reason build 23 padded them, and it is what lets a leaderboard exist
  with no index file.

  BUILD 57: keyed on the LEG.  It took the 0-based starting segment and handed it
  to FS_RunDir as though it were one, which is why `replay stage 2` opened stage
  3's folder and `replay stage 1` opened stage 2's.
*/
string(float track, float leg, string tag) Watch_BestOnLeg =
{
	local float h, i;
	local string fn;

	h = search_begin(sprintf("%s*_%s.rec", FS_RunDir(serverkey("map"),
	                                                 track, leg), tag),
	                 FS_NAMESORT, TRUE);
	if (h < 0)
		return "";
	fn = "";
	for (i = 0; i < search_getsize(h); i = i + 1)
	{
		fn = search_getfilename(h, i);
		if (FS_RecMine(serverkey("map"), fn))   // P3045: the best of this ahop movement, not of the other
			break;
		fn = "";
	}
	search_end(h);
	return fn;
};

/*
  `replay status` -- the reader, said out loud.

  This engine has no viewpos and no way to ask what the camera is doing, so
  without a line like this the entire playback path would be verifiable only by
  looking at it, which is exactly the class of thing that ships subtly wrong.
  It is the same instrument as the server timer's "would write" line: every
  number on it is the one the frame actually used, not a recomputation.

  Three prints because fteqcc caps varargs at eight and SILENTLY drops the rest,
  which would fill the tail of the line with zeroes rather than fail to compile.
*/
void() Watch_Status =
{
	local vector sv;
	local float i;
	if (!rec_wt_open)
	{
		print("replay: nothing loaded\n");
		print(sprintf("  watch state open %g on %g cursor %g\n",
		              rec_wt_open, rec_wt_on, UI_CursorHeld()));
		return;
	}

	Watch_ViewLate();

	print(sprintf("replay: %s\n", rec_wt_path));
	print(sprintf("  owner %s  map %s  track %d seg %d  end %d  samples %d\n",
	              (rec_wt_owner != "") ? rec_wt_owner : "-",
	              (rec_wt_map != "") ? rec_wt_map : "-",
	              rec_wt_track, rec_wt_startseg, rec_wt_endticks, rec_wt_nsamp));
	print(sprintf("  t %.4f  span %.4f..%.4f  tick %g  rate %.2f  paused %g\n",
	              rec_wt_time, rec_wt_t0, rec_wt_t1, rec_wt_ticks,
	              rec_wt_rate, rec_wt_paused));
	// Patch 395.  Stage 0 = no window; finrow = the finish row is in the list.
	print(sprintf("  window stage %g  %.4f..%.4f  cut %g  abandoned %g  state %g  finrow %g\n",
	              rec_wt_winseg + 1, rec_wt_wint0, rec_wt_wint1, rec_wt_wincut,
	              rec_wt_abandon, rec_wt_state, rec_wt_evfin));
	print(sprintf("  view %.4f..%.4f  retimed %g\n", rec_wt_vt0, rec_wt_vt1, rec_wt_retimed));   // Patch 431, P2476
	print(sprintf("  org %.2f %.2f %.2f  vel %.2f %.2f %.2f\n",
	              rec_wt_org_x, rec_wt_org_y, rec_wt_org_z,
	              rec_wt_vel_x, rec_wt_vel_y, rec_wt_vel_z));
	print(sprintf("  ang %.2f %.2f  keys %g  ground %g  duck %g  flags %g\n",
	              rec_wt_pitch, rec_wt_yaw, rec_wt_keys,
	              rec_wt_onground, rec_wt_ducked, rec_wt_flags));
	print(sprintf("  camera %s  eye %v  aim %v  look %g  turn estimate: %s\n", Watch_CameraName(),
	              wt_cam_org, wt_cam_ang, wt_cam_look, Watch_TurnLabel()));
	print(sprintf("  view %g lines (%g index)  path %g of %g samples, %g shown, %g tele  events %g\n",
	              rec_wt_viewn, rec_wt_vxn, ln_n[0], rec_wt_cnt,
	              ln_ib[0] - ln_ia[0] + 1, ln_bkn[0], rec_wt_evn));
	// Build 43.  A SECOND print rather than six more fields on the one above --
	// fteqcc caps varargs at 8 including the format and drops the ninth silently.
	// `curve` reaching exactly WT_PATHMAX is the build-42 truncation bug; `still`
	// is what the red on the bar is drawn from and what skip would jump.
	// Patch 449.  `cut` means the peaks were dropped as a class to make room and
	// `dropped` that marks were lost past the cap even so -- both are the line
	// saying what it cannot show, which no count of what it drew would.
	print(sprintf("  marks %g%s%s  (cap %g)\n", ln_evn[0],
	              ln_evcut[0] ? ", peaks cut" : "",
	              (ln_evdrop[0] > 0) ? sprintf(", %g dropped", ln_evdrop[0]) : "",
	              LN_EVCAP));
	print(sprintf("  still %g stretch(es)%s  skip %g\n",
	              rec_wt_idn,
	              (rec_wt_idover > 0) ? sprintf(" (+%g dropped)", rec_wt_idover) : "",
	              cvar("hud_watch_skipidle")));
	print(sprintf("  fails %g span(s)%s  skip %g  line %s\n", rec_wt_ftn,
	              (rec_wt_ftover > 0) ? sprintf(" (+%g dropped)", rec_wt_ftover) : "",
	              cvar("hud_watch_skipfail"), rec_wt_ftline ? "all" : "successful only"));
	for (i = 0; i < rec_wt_ftn; i = i + 1)
		print(sprintf("    stage %g failed %.3f..%.3f\n", rec_wt_ftseg[i] + 1,
		              rec_wt_ft0[i], rec_wt_ft1[i]));
	/*
	  The screen-space drawer's last frame.  Three numbers because "the line is
	  not there" has three different causes and they need telling apart: mode/0
	  quads means it never ran, quads 0 with clip high means the near-plane clip
	  ate everything, and quads high with `first` outside the screen means it
	  drew somewhere you cannot see.  Guessing between those cost a build.
	*/
	print(sprintf("  path mode %g  2d %g seg(s)  clipped %g  wild %g  first %.0f,%.0f\n",
	              Watch_PathMode(), rec_wt_p2n, rec_wt_p2clip, rec_wt_p2wild,
	              rec_wt_p2first_x, rec_wt_p2first_y));
	print(sprintf("  path %g pts projected  %g draws  speed %.0f..%.0f  colour %g"
	              "  foreign %g tint %.2f\n",
	              rec_wt_p2pts, ln_frames, ln_slo, ln_shi, Line_Mode(0),
	              // The line's OWN state and the blend it last drew with, not a
	              // re-read of the cvar: an arm that graded the cvar would pass
	              // against a build where the tint never reached the emitter.
	              // Patch 632: slot 0's own (ln_dtint is whichever slot drew last).
	              Line_IsForeign(0), ln_tintd[0]));  // Patch 432; foreign: momentum import
	if (rec_wt_foreign)
	{
		print(sprintf("  import %s  per-tick ground/velocity %g%s  not native verified\n",
		              Watch_SourceName(), rec_wt_momdemo,
		              rec_wt_gndi ? "  ground from vz (Patch 750)" : ""));
		if (strcmp(rec_wt_source, "ksf") == 0)
			print(sprintf("  CS:S v%g %s  map build unknown  duck state unknown  bookmark clock\n",
			              rec_wt_ksfver, rec_wt_ksfstyle));
		if (rec_wt_momceil > 0)
			print(sprintf("  import    momquality %.4f of %.0f u/s%s\n",
			              rec_wt_momq, rec_wt_momceil,
			              rec_wt_momq > 1.05 ? "  ^3OVER ITS OWN CEILING^7" : ""));
	}
	// The line's own latched state beside the scan's numbers (tools/rampinfer.py
	// prints the same four for the file).
	print(sprintf("  ramp contact %s (line %g)  step %.2f  share %.3f of %g airborne pairs  ticks %g\n",
	              Infer_Name(inf_why[0]), ln_inf[0], inf_step[0], inf_share[0],
	              inf_air[0], inf_n[0]));
	// The probe: 256 units dead ahead, projected either side of renderscene.
	// Both should read the centre of the screen and they should agree.
	sv = getproperty(VF_SCREENVSIZE);
	print(sprintf("  probe pre %.0f,%.0f  post %.0f,%.0f  screen %g x %g\n",
	              rec_wt_p2pre_x, rec_wt_p2pre_y,
	              rec_wt_p2post_x, rec_wt_p2post_y, sv_x, sv_y));
	print(sprintf("  2d bbox %.0f,%.0f .. %.0f,%.0f\n",
	              rec_wt_p2min_x, rec_wt_p2min_y,
	              rec_wt_p2max_x, rec_wt_p2max_y));

	/*
	  THE v4 HALF, and it is the whole of what stage 1b added.

	  Six lines was the varargs cap on ONE sprintf, not on the function, so these
	  are two more prints rather than a squeeze.  They are here for the same
	  reason the rest of this exists: no config can look at the strafe bar, and
	  without these the ramp contact, the plane, the board table and the segment
	  build would be verifiable only by watching the screen.

	  `seq` reading `0 rows` on a v4 file is the failure that matters -- it means
	  the build pass ran and Board_Frame produced nothing, which is either a
	  missing ramp bit or a plane the engine never wrote.
	*/
	print(sprintf("  v4 %g  rc %g  plane %.3f %.3f %.3f  wish %.2f %.2f\n",
	              rec_wt_v4, rec_wt_rc,
	              rec_wt_gnorm_x, rec_wt_gnorm_y, rec_wt_gnorm_z,
	              rec_wt_wish_x, rec_wt_wish_y));
	print(sprintf("  seq %g rows (%g shown)  boards %g (at %g)  turn %.0f/s\n",
	              rec_wt_sqn, rec_wt_sqshown, rec_wt_bdn_n, rec_wt_bdshown,
	              ui_turnrate));
	// Patch 750.
	print(sprintf("  boards %s (%g contact edges with no ramp face)  leaves %g (at %g)\n",
	              rec_wt_bdinfer ? "inferred" : "recorded", rec_wt_bdnoplane, rec_wt_lvn,
	              rec_wt_lvshown),
	      sprintf("  splits %s  events %g  zones %g  line %g of %g\n",
	              (rec_wt_zon == 0) ? "recorded" : ((rec_wt_zon == 1) ? "from the zones, reading"
	                                                                   : "from the zones"),
	              rec_wt_evn, rec_wt_zn, rec_wt_zat, rec_wt_recn));
	// Patch 470: what the strafe bar last graded with.  Its tick is the file's.
	print(sprintf("  bar tick %.5f  ideal %.3f  speed %.3f  regime %g\n",
	              ui_strafe_tick, ui_strafe_ideal, ui_strafe_speed, ui_strafe_regime));
	// Build 25.  See Watch_BuildSeq: this is the only headless evidence that the
	// ramp hold does anything, because the column looks the same either way.
	print(sprintf("  ramp gaps bridged %g  (hold %.2fs, the engine's own board gate)\n",
	              rec_wt_bridged, RAMP_GAP));

	// Patch 378: the interpolation tables.  tools/watchtrace.py --model prints
	// these three lines from the file; a difference is SUSPECT.
	print(sprintf("  fit %d hermite  %d linear  %d snap   snaps %d rec  %d kin  "
	              "(%d vetoed, +%d over)\n", rec_wt_nfit2, rec_wt_nfit1, rec_wt_nfit0,
	              rec_wt_snrec, rec_wt_snkin, rec_wt_nveto, rec_wt_snover));
	print(sprintf("  duck %d slide(s)  %d fix  (+%d over)  eye %g / %g  src %d\n",
	              rec_wt_dkn, rec_wt_dkfix, rec_wt_dkover, rec_wt_vh, rec_wt_dvh,
	              rec_wt_vhsrc));
	if (rec_wt_view >= 1)
		print(sprintf("  view %d span(s)  %d knot(s)  (+%d over)  %d short  "
		              "%d stalled  step %.1f ms\n", rec_wt_vspans, rec_wt_vkn,
		              rec_wt_vkover, rec_wt_vshort, rec_wt_vstall, rec_wt_vkstep * 1000));
	else
		print("  view none\n");
	if (rec_wt_cnn)
		print(sprintf("  view placed by command number: %g frames in %g range(s), %g not this run's, %.1f ms by angle\n",
		              rec_wt_vcin, rec_wt_cnn, rec_wt_vcout, rec_wt_vlag * 1000));
	else if (rec_wt_vlagp > 0)
		print(sprintf("  view lead %.1f ms taken out (%g probes)\n",
		              rec_wt_vlag * 1000, rec_wt_vlagp));
	if (rec_wt_view >= 1)
		print(sprintf("  view check: %g span(s) left out, %g frame(s) used the .rec\n",
		              rec_wt_vdrop, rec_wt_vguard));
	print(sprintf("  load %.0f ms  view map %.0f ms\n", rec_wt_loadms, rec_wt_vmapms));
	print(sprintf("  now angles %s  fit %g  eye %.2f  view line %g (knot %g)\n",
	              rec_wt_asrc ? "view" : "rec", rec_wt_fit, rec_wt_eyeh, rec_wt_vj,
	              rec_wt_vkc));

	/*
	  BUILD 25: the same three rates the info panel draws, so the console and the
	  screen cannot say different things.  See Watch_Info for what each is and why
	  the live one is worth more than the average.
	*/
	{
		local float span, tick;
		span = rec_wt_t1 - rec_wt_t0;
		tick = rec_wt_tickrate;
		if (tick <= 0) tick = PM_TICK;

		// See Watch_Info: with no sidecar the run's own frame rate has no answer,
		// and two zeros would read as one.
		if (rec_wt_view >= 1)
			print(sprintf("  run fps %.0f now / %.0f avg   yours %.0f   rec %.1f Hz of %.1f\n",
			              Watch_ViewHz(),
			              (span > 0.001) ? ((rec_wt_viewn - rec_wt_view0) / span) : 0,
			              rec_wt_fps,
			              (span > 0.001) ? (rec_wt_nsamp / span) : 0,
			              1 / tick));
		else
			print(sprintf("  run fps no sidecar   yours %.0f   rec %.1f Hz of %.1f\n",
			              rec_wt_fps,
			              (span > 0.001) ? (rec_wt_nsamp / span) : 0,
			              1 / tick));
	}
};

/*
  `replay trace <n> <dt>`: n synthetic frames dt run-seconds apart from the
  current position, one `wtr T ex ey ez pitch yaw src fit eyeh` line each, then
  back to where it started.  Frame-rate independent, so a headless harness can
  measure smoothness (tools/watchtrace.py --analyse).
*/
void(float n, float dt) Watch_Trace =
{
	local float i, t0;
	local vector e;

	if (!rec_wt_open)
	{
		print("replay: nothing loaded\n");
		return;
	}
	t0 = rec_wt_time;
	print(sprintf("wtrb %g %g %.5f %g %s\n", n, dt, t0,
	              (rec_wt_view >= 1) ? 1 : 0, rec_wt_path));
	for (i = 0; i < n; i = i + 1)
	{
		rec_wt_time = t0 + i * dt;
		if (rec_wt_time > rec_wt_vt1)
			break;
		Watch_Sample();
		e = Watch_Eye();
		print(sprintf("wtr %.6f %.3f %.3f %.3f ", rec_wt_time, e_x, e_y, e_z),
		      sprintf("%.3f %.3f %g %g %.3f\n", rec_wt_pitch, rec_wt_yaw,
		              rec_wt_asrc, rec_wt_fit, e_z - rec_wt_org_z));
	}
	print("wtre\n");
	Watch_Seek(t0);
	Watch_Sample();
};

string(float rep, string dir) Online_ReplayFind;     // cl_online.qc, compiled after

float(string cmd) Watch_ConsoleCommand =
{
	local string a, p, p2;
	local float track, leg, nv, count;
	local float i, b, sl;   // the marks and seq dumps (Patch 449)
	local vector ep;        // an array element is not swizzleable

	count = tokenize(cmd);
	if (argv(0) != "replay")
		return FALSE;

	a = argv(1);
	// P2753: a command finds the replay whole, as it always did.  Not to stop it or to open another.
	if (rec_wt_making)
	if (a != "stop" && a != "off" && a != "" && a != "ksf" && a != "online" && a != "stage" && a != "bonus")
	if (FS_TagFromName(a) == RT_NONE && strstrofs(a, "/") < 0)
	{
		if (!Watch_MakeNow(strcat(cmd, "\n")))
			return TRUE;
		count = tokenize(cmd);
		a = argv(1);
	}
	nv = (argv(2) == "noview" || argv(3) == "noview" || argv(4) == "noview");

	if (a == "ksf")
	{
		// Explicit metadata; never infer course, style or map from the filename.
		if (count != 6 || argv(3) == "" || strcmp(sprintf("%g", stof(argv(4))), argv(4)))
		{
			print("replay: ksf <binary.rec> <map> <bonus: 0=main> <FW|SW|HSW|BW>\n");
			return TRUE;
		}
		Watch_OpenIn(argv(2), argv(3), stof(argv(4)), argv(5));
		return TRUE;
	}

	if (a == "stop" || a == "off")
	{
		Watch_Stop();
		return TRUE;
	}

	if (a == "duckcount")
	{
		// P1210: samples and DUCKED samples in the open replay (an arm's read-back).
		track = leg = 0;
		for (i = rec_wt_rec0; rec_wt_rec && i < rec_wt_recn; i = i + 1)
		{
			p = bufstr_get(rec_wt_rec, i);
			if (str2chr(p, 0) != 45 && (str2chr(p, 0) < 48 || str2chr(p, 0) > 57)) continue;
			track = track + 1;
			if (tokenize(p) > 9 && (stof(argv(9)) & WT_F_DUCKED)) leg = leg + 1;
		}
		print(sprintf("replay: duckcount samples %g ducked %g source %s\n", track, leg, Watch_SourceName()));
		return TRUE;
	}

	/*
	  The scripted controls.  They exist so a config can drive the reader to an
	  exact position and read it back -- playback otherwise advances with the
	  wall clock, and at the 4 fps a headless run manages, "wait 40 frames" is
	  ten seconds of a run rather than a fixed place in it.
	*/
	if (a == "status")
	{
		Watch_Status();
		return TRUE;
	}
	/*
	  Patch 449: the marks, as the draw pass reads them.

	  Ten values a row, so two sprintfs -- fteqcc caps a varargs call at eight
	  and drops the rest silently.  `lnk` is the break list beside them because
	  a stitch sits on a break and tools/p449mark.py consumes the break set
	  rather than re-deriving Interp_Fit's verdicts (see its header).
	*/
	if (a == "marks")
	{
		sl = stof(argv(2));                  // slot, default 0 (the replay)
		b = sl * LN_EVCAP;
		print(sprintf("lnmb %g %g %g %g %.4f %.4f %s\n", sl, ln_evn[sl], ln_evcut[sl],
		              ln_evdrop[sl], ln_n[sl] ? ln_t[LN_B(sl)] : 0,
		              ln_n[sl] ? ln_t[LN_B(sl) + ln_n[sl] - 1] : 0, rec_wt_path));
		for (i = 0; i < ln_bkn[sl]; i = i + 1)
			print(sprintf("lnk %g %.4f\n", ln_bk[sl * LN_BKCAP + i],
			              ln_t[LN_B(sl) + ln_bk[sl * LN_BKCAP + i]]));
		for (i = 0; i < ln_evn[sl]; i = i + 1)
		{
			ep = ln_ep[b + i];
			// The edge's own clock goes LAST: older readers index the columns.  Patch
			// 1001's energy height after it (a ramp touchdown's is the sample before's).
			print(sprintf("lnm %g %g %g %.4f %s %.4f %.2f\n", i, ln_ek[b + i], ln_es[b + i],
			              ln_et[b + i],
			              sprintf("%g %.2f %.2f %.2f %.4f %.4f %.4f", ln_ei[b + i],
			                      ep_x, ep_y, ep_z,
			                      ln_evh[b + i], ln_e2[b + i], ln_ez[b + i]),
			              ln_ec[b + i], ln_eh[b + i]));
			if (ln_eb2[b + i] >= 0)
				print(sprintf("lnb %g %.4f %s\n", i, ln_eb2[b + i], Line_BoardLabel(sl, i)));
			// Its numbers as the draw pass would write them (the last frame's
			// switches): a camera shows a few marks, this is every one.
			print(sprintf("lnml %g \"%s\"\n", i, Line_Label(sl, i)));
			// Patch 632, on lines of their own (older readers index lnm's columns):
			// whether the draw pass would give this mark its numbers at the last
			// frame's hud_lines_nums, and a contact mark that is also a top or bottom.
			print(sprintf("lng %g %g %g\n", i, ln_ek[b + i], Line_LabelOn(sl, i)));
			if (ln_efd[b + i])
				print(sprintf("lnf %g %g %.4f\n", i, ln_ek[b + i], ln_et[b + i]));
		}
		// The energy zero this slot's labels are measured from, said out loud:
		// a grader that took it from the same place the code did could not
		// catch the code taking it from the wrong sample.
		print(sprintf("lnmz %g %.4f %.4f\n", sl, ln_z0[sl], ln_v20[sl]));
		// Where the slot's ramp contact came from; for a board line, what its job
		// (the last one to finish) read: the step and the contact ticks it fed.
		print(sprintf("lnmi %g %g %.2f %g\n", sl, ln_inf[sl], inf_step[sl ? 1 : 0],
		              inf_n[sl ? 1 : 0]));
		// Patch 628: its ramp leaves by how the mark was placed -- on the last
		// contact sample; at the edge in the tick after it; in the last contact
		// tick itself; after a sample the bit missed.
		print(sprintf("lnmx %g %g %g %g %g %g\n", sl, ln_xon[sl], ln_xhow[sl * 4],
		              ln_xhow[sl * 4 + 1], ln_xhow[sl * 4 + 2], ln_xhow[sl * 4 + 3]));
		print(sprintf("lnme %g\n", ln_evn[sl]));
		return TRUE;
	}
	/*
	  Patch 449: what the marks actually DREW, for the next n frames.

	  The counters and the coordinates come from inside the glyph emitter, not
	  from a second walk of the table: an arm that re-derived them would grade
	  its own arithmetic rather than the pass, and would still print a green
	  line if the pass drew nothing.
	*/
	if (a == "marktrace")
	{
		ln_trmk = stof(argv(2));
		print(sprintf("lndb %g %s\n", ln_trmk, rec_wt_path));
		return TRUE;
	}
	/*
	  Patch 452: the colour every nth point came out, as the strip reads it.

	  Sampled rather than dumped whole -- 5321 points is a log nobody reads --
	  and taken from ln_col itself, which is what the emitter hands to
	  R_PolygonVertex, so a mode that computed the right number and stored it
	  in the wrong place still fails.
	*/
	if (a == "colours")
	{
		sl = stof(argv(2));
		track = stof(argv(3));
		if (track < 1)
			track = 64;
		// Patch 453: the settings the grade was measured against.  The .rec does
		// not carry them (a v9 `pmpin` block would), so the grader cannot derive
		// them -- it is handed them, and what it grades is the arithmetic and the
		// regime choice, which is where the risk is.
		print(sprintf("lnmv %.5f %g %g %g %g %g\n", ln_tick[sl], ln_mv_airaccel,
		              ln_mv_accel, ln_mv_maxspeed, ln_mv_aircap, ln_mv_gravity));
		print(sprintf("lnmv2 %g %g %g %g\n", ln_mv_gfric, ln_mv_stopspeed,
		              ln_mv_duck, ln_mv_ghold));
		print(sprintf("lncb %g %g %g %g\n", sl, Line_Mode(sl), ln_n[sl], track));
		// Patch 632: the speed ramp's range as last drawn, the slot's own, and whether
		// the slot is on (a live trail is drawn before its first Line_End, and is not).
		print(sprintf("lncr %.1f %.1f %.1f %.1f %g\n", ln_slo, ln_shi, ln_lo[sl], ln_hi[sl], ln_on[sl]));
		for (i = 0; i < ln_n[sl]; i = i + track)
		{
			ep = ln_col[LN_B(sl) + i];
			print(sprintf("lnc %g %.4f %.3f %.3f %.3f %.4f\n", i,
			              ln_t[LN_B(sl) + i], ep_x, ep_y, ep_z,
			              ln_q[LN_B(sl) + i]));
		}
		// Patch 632: and, for a line coloured by time, its place among those shown;
		// the blend toward blue the slot was drawn with (ln_col is before it); how
		// many lines of its leg it is ranked among; and how long ago a drawer last
		// drew it, -1 never (a hidden slot is ranked by nobody and tinted by nothing).
		print(sprintf("lnce %g %g %g %g %g %.3f\n", Line_Mode(sl), ln_rkin[sl], ln_rkpos[sl],
		              ln_tintd[sl], ln_rkof[sl], ln_drawf[sl] ? cltime - ln_drawf[sl] : -1));
		return TRUE;
	}
	// Patch 449: the Segments column's own rows, for the containment check --
	// every row boundary must be a mark.  The reverse does not hold: a contact
	// under SEG_MINTIME is a mark with no row, which is the point.
	// Patch 750: the board and leave tables and the split events, recorded or inferred.
	if (a == "boards")
	{
		print(sprintf("wtbd %g %g %g %g\n", rec_wt_bdn_n, rec_wt_bdinfer, rec_wt_bdnoplane, rec_wt_gndn));
		for (i = 0; i < rec_wt_bdn_n; i = i + 1)
			print(sprintf("wtb %g %.4f %g ", i, rec_wt_bdt[i], rec_wt_bdc[i]),
			      Watch_V5(rec_wt_bdn[i]), " ", Watch_V5(rec_wt_bdv[i]),
			      sprintf(" %.1f\n", rec_wt_bde ? rec_wt_bde[i] : WT_NOLEVEL));
		for (i = 0; i < rec_wt_lvn; i = i + 1)
			print(sprintf("wtl %g %.4f %.1f %.1f\n", i, rec_wt_lvt[i], rec_wt_lvs[i], rec_wt_lve[i]));
		for (i = 0; i < rec_wt_evn; i = i + 1)
			print(sprintf("wte %g %g %g %g\n", i, rec_wt_evkind[i], rec_wt_evseg[i], rec_wt_evtick[i]));
		print(sprintf("wtbe %g %g %g\n", rec_wt_lvn, rec_wt_evn, rec_wt_zon));
		return TRUE;
	}
	if (a == "seq")
	{
		// Patch 616: `replay seq live` is the player's own column, and how many
		// teleports it was told of (predicted, kinematic).
		if (argv(2) == "live")
		{
			print(sprintf("lvsb %g %g %g\n", seq_n, seg_lv_np, seg_lv_nk));
			for (i = 0; i < seq_n; i = i + 1)
				print(sprintf("lvs %g %g %g %.4f %.2f %.3f %.4f\n", i, seq_kind[i],
				              seq_sub[i], seq_dur[i], seq_de[i], seq_emax[i], seq_pct[i]));
			print(sprintf("lvse %g\n", seq_n));
			return TRUE;
		}
		print(sprintf("lnsb %g %g\n", rec_wt_sqn, rec_wt_tickrate));
		for (i = 0; i < rec_wt_sqn; i = i + 1)
			// Patch 473: + the row's ceiling and percentage, nested (varargs cap 8).
			print(sprintf("lns %g %g %g %g %.4f %.2f %s\n", i, rec_wt_sqkind[i],
			              rec_wt_sqsub[i], rec_wt_sqtick[i], rec_wt_sqdur[i],
			              rec_wt_sqde[i], sprintf("%.3f %.4f", rec_wt_sqemax[i],
			                                      rec_wt_sqpct[i])));
		print(sprintf("lnse %g\n", rec_wt_sqn));
		return TRUE;
	}
	if (a == "pause")  { rec_wt_paused = TRUE;  return TRUE; }
	if (a == "play")   { rec_wt_paused = FALSE; return TRUE; }
	if (a == "camera")
	{	// P2705: first, third or free; with no name the next one, as the bar's button
		p = argv(2);
		if (!rec_wt_open || (p != "" && p != "first" && p != "third" && p != "free"))
		{
			print("replay: camera [first|third|free], while a replay is open\n");
			return TRUE;
		}
		b = (p == "first") ? WT_CAM_EYES : ((p == "third") ? WT_CAM_ORBIT : WT_CAM_FREE);
		if (p == "") Watch_CycleCamera();
		else while (wt_cam_mode != b) Watch_CycleCamera();
		return TRUE;
	}
	if (a == "seek")
	{
		if (!rec_wt_open)
		{
			print("replay: nothing loaded\n");
			return TRUE;
		}
		// `end` rather than a number, because the last sample's t is in the file
		// and a config cannot know it -- and the end is the position the whole
		// reader is most worth checking at.
		Watch_Seek((argv(2) == "end") ? rec_wt_vt1 : stof(argv(2)));
		Watch_Sample();
		return TRUE;
	}
	if (a == "speed")
	{
		Watch_SetRate(stof(argv(2)));
		print(sprintf("replay: %.2fx\n", rec_wt_rate));
		return TRUE;
	}
	// Patch 378: see Watch_Trace; `frames` prints the next n real frames instead.
	if (a == "trace")
	{
		Watch_ViewLate();               // not for `stop` or another open
		tokenize(cmd);                  // it tokenizes too
		if (argv(2) == "frames")
		{
			rec_wt_trfn = stof(argv(3));
			print(sprintf("wtfb %g %g %s\n", rec_wt_trfn, (rec_wt_view >= 1) ? 1 : 0,
			              rec_wt_path));
		}
		else
			Watch_Trace(stof(argv(2)), stof(argv(3)));
		return TRUE;
	}

	// Patch 395: `window <leg>` plays that stage of the open file (Watch_StageWindow).
	if (a == "window")
	{
		if (!rec_wt_open)
			print("replay: nothing loaded\n");
		else
			Watch_StageWindow(stof(argv(2)) - 1);
		return TRUE;
	}
	/*
	  Patch 628: `rampprobe`.  Does Line_OnRamp -- the hull against a ramp face of
	  the LOADED MAP -- agree with this recording's own ramp bit?  Every sample in
	  the air: one with the bit, asked with the plane the file wrote; one without,
	  up to half a second after a ride, asked with that ride's last plane.  It is
	  how an arm, or a person, learns whether the map in memory is the one the run
	  was made on and whether its ramps are faces this client can trace.
	*/
	if (a == "rampprobe")
	{
		local float pi, pc, pfl, pt, plast, cn, ch, gn, gh, an, ah, pr, pq;
		local vector po, pn, pln;
		local string ps;

		if (!rec_wt_open || !rec_wt_v4)
		{
			print("rprb CANNOT MEASURE: no replay open, or its file has no plane column\n");
			return TRUE;
		}
		pln = '0 0 0';
		plast = -999;
		cn = ch = gn = gh = an = ah = pq = 0;
		for (pi = rec_wt_rec0; pi < rec_wt_recn; pi = pi + 1)
		{
			ps = bufstr_get(rec_wt_rec, pi);
			pc = str2chr(ps, 0);
			if (pc != 45 && (pc < 48 || pc > 57))
				continue;
			tokenize(ps);
			pfl = stof(argv(WT_C_FLAGS));
			if (pfl & WT_F_ONGROUND)
				continue;
			pt = stof(argv(WT_C_T));
			po = [stof(argv(WT_C_ORG)), stof(argv(WT_C_ORG + 1)), stof(argv(WT_C_ORG + 2))];
			pn = [stof(argv(WT_C_NORM)), stof(argv(WT_C_NORM + 1)), stof(argv(WT_C_NORM + 2))];
			if (pfl & WT_F_RAMP)
			{
				if (pn == '0 0 0')
					continue;
				pln = pn;
				plast = pt;
				cn = cn + 1;
				pr = Line_OnRamp(po, pn, pfl & WT_F_DUCKED);
				if (pr > 0)
					ch = ch + 1;
				else if (pr < 0)
					pq = pq + 1;
			}
			else if (pt - plast <= 0.5)
			{
				if (pt - plast <= 0.08)
				{
					gn = gn + 1;
					if (Line_OnRamp(po, pln, pfl & WT_F_DUCKED) > 0)
						gh = gh + 1;
				}
				else
				{
					an = an + 1;
					if (Line_OnRamp(po, pln, pfl & WT_F_DUCKED) > 0)
						ah = ah + 1;
				}
			}
		}
		// `cannot tell`: contact ticks whose hull starts inside something.
		print(sprintf("rprb contact %g against a ramp %g | in the 0.08 s after a ride %g against %g | 0.08 to 0.5 s after %g against %g | cannot tell %g\n",
		              cn, ch, gn, gh, an, ah, pq));
		return TRUE;
	}
	// Patch 432: `bench <n>`, the path's draw timed (Watch_Path2D).
	if (a == "bench")
	{
		rec_wt_bench = max(1, stof(argv(2)));
		return TRUE;
	}
	// Patch 431: `cut 0|1`, the chrome's "whole run" / "stage N only".
	if (a == "cut")
	{
		if (!rec_wt_open)
			print("replay: nothing loaded\n");
		else
			Watch_SetCut(stof(argv(2)));
		return TRUE;
	}

	track = 0;
	leg   = 0;
	p     = "";

	if (a == "")
		p = Watch_BestOnLeg(0, 0, "pb");
	// Patch 395: `online <id>`, a downloaded run by its ledger id (data/online/).
	else if (a == "online")
	{
		p = Online_ReplayFind(stof(argv(2)), "");
		if (p == "")
		{
			print(sprintf("replay: r%s is not cached -- board_replay %s\n",
			              argv(2), argv(2)));
			return TRUE;
		}
		// Patch 431: `online <id> <leg>` opens cut to that stage, as a board row does.
		rec_wt_wantleg = stof(argv(3));
	}
	/*
	  The word IS the tag, so there is no list here to keep in step -- build 45
	  asks FS_TagFromName whether the argument names one, and a fifth tag needs
	  no edit in this file at all.  `stage`, `bonus` and a bare path fall past it
	  because none of them is a tag word.

	  The branch inside is archived-or-not rather than a second list of names: an
	  archived tag has many files on the leg and wants the fastest, an unstamped
	  one has exactly one and its path is already known.  Same reason SV_RecClose
	  stopped spelling that test out in the same build.
	*/
	/*
	  BUILD 57: A LOBBY TIME HAS NO REPLAY, and saying so is the whole fix.  Its
	  .rec is a header with `samples 0`: the server measured the run and kept
	  nothing, and this client wrote down only what the stats told it.  Left to
	  fall through, Watch_Open reports "holds 0 samples -- nothing to play", which
	  reads as a truncated or corrupt recording rather than as the shape every
	  lobby row has.  The leaderboard already refuses the same click in the same
	  words; this is the console door to it.
	*/
	else if (FS_TagFromName(a) == RT_LOBBY)
	{
		print("^3replay:^7 that time was set on a lobby -- no replay was recorded\n");
		return TRUE;
	}
	else if (FS_TagFromName(a) != RT_NONE)
	{
		p = FS_TagArchived(FS_TagFromName(a)) ? Watch_BestOnLeg(0, 0, a)
		                                      : Watch_LegPath(0, 0, a);
		if (FS_TagFromName(a) == RT_SHADOW)     // P1592: the fastest resumed run under either word
		{
			p2 = Watch_BestOnLeg(0, 0, (a == "shadow") ? FS_SEGWORD : "shadow");
			if (p == "")
				p = p2;
			else if (p2 != "")
			if (stof(substring(p2, strlen(FS_RunDir(serverkey("map"), 0, 0)), 7)) <
			    stof(substring(p, strlen(FS_RunDir(serverkey("map"), 0, 0)), 7)))
				p = p2;
		}
	}
	/*
	  BUILD 57: `replay stage N` IS LEG N -- stage N as the HUD, `!s N` and the
	  scoreboard all count it.  The number used to reach FS_RunDir as a 0-based
	  segment, so `replay stage 2` opened stage 3's folder and stage 1 could not
	  be asked for at all.  `bonus T N` takes the same leg for the bonus's stage N.
	*/
	else if (a == "stage")
	{
		leg = stof(argv(2));
		p   = Watch_BestOnLeg(0, leg, "pb");
	}
	else if (a == "bonus")
	{
		track = stof(argv(2));
		leg   = stof(argv(3));
		p     = Watch_BestOnLeg(track, leg, "pb");
	}
	else
		p = a;

	if (p == "")
	{
		print(sprintf("replay: no recording for %s\n",
		              FS_RunDir(serverkey("map"), track, leg)));
		return TRUE;
	}

	rec_wt_noview = nv;
	Watch_Open(p);
	rec_wt_noview = FALSE;
	return TRUE;
};

void() Watch_RegisterCvars =
{
	registercommand("replay");

	// The path.  Drawn behind walls correctly because Zone_Line queues into the
	// scene before renderscene; see Watch_Path.
	registercvar("hud_watch_path", "1", CVAR_ARCHIVE);

	// The part of the run you have not reached yet.  On by default because a
	// line that stops at the camera is much harder to read as a route.
	registercvar("hud_watch_path_ahead", "1");

	/*
	  The ribbon's width, in world units at 512 units of range.  6 is about a
	  finger's width at arm's length on a 1080p window.
	*/
	registercvar("hud_watch_path_width", "6");

	/*
	  Whether that width follows the distance to the camera.

	  1 (default) makes it a fixed ANGULAR size, so the line reads the same
	  thickness the whole way down the map; 0 makes it a fixed WORLD size, which
	  is honest geometry and vanishes into a hairline at range.  Both are
	  computed per VERTEX rather than per segment either way -- that is the thing
	  that stopped it looking like a row of slugs, and it is not optional.
	*/
	registercvar("hud_watch_path_scale", "1");

	/*
	  BUILD 25 -- the tech panel.

	  `replay status` has printed most of this to the console since build 24, and
	  a console line is the wrong instrument for three of the numbers below: they
	  change every frame, and reading them means watching them move against the
	  scrub rather than sampling one.  Off by default because it covers a third of
	  the left of the screen and the ride is what a replay is for.
	*/
	registercvar("hud_watch_info", "0");

	/*
	  BUILD 34 -- how big the playback panel is, on top of hud_scale.

	  hud_scale sizes the whole HUD together, and the demo player is a control
	  rather than a readout: it wants to be reachable with a mouse without
	  dragging every other panel up with it.  Multiplies the two font sizes, the
	  padding, the row gaps, the track and the slider knobs, so the panel keeps
	  its proportions rather than growing a fat border around 1x text.

	  Clamped 0.5..4 in Watch_Chrome: below that the hint row is unreadable and
	  above it the panel is wider than any window it would sit in.

	  CVAR_ARCHIVE like the rest of the hud_watch_* family.  Note the caveat the
	  cl_hud.qc essay makes about that flag on an install with a cfg/default.cfg:
	  the flag is inert there and default.cfg's value is what you get.
	*/
	registercvar("hud_watch_scale", "1", CVAR_ARCHIVE);

	/*
	  BUILD 43 -- the dead air, and skipping it.

	  hud_watch_idle_speed is the full speed under which the run counts as
	  parked, and hud_watch_idle_time is how long it has to stay under it before
	  the bar says so.  Both are read ONCE, in Watch_Scan, because the spans are
	  built at load -- so changing either takes effect on the NEXT `replay`, not
	  on the one already open.  That is the same contract Watch_BuildSeq's
	  thresholds have and it is worth knowing before someone tunes one live and
	  concludes it does nothing.

	  hud_watch_idle_pad brings the pre-start approach into scope.  Off, because
	  the approach is meant to be slow and marking it red says something false
	  about the run; on, if what you want to see is the whole file rather than
	  the timed part of it.

	  hud_watch_skipidle is ON by default and this is a deliberate choice about
	  which way round the surprise should go.  Someone who opens a replay to
	  study a line does not want to sit through forty seconds of a parked player,
	  and the marks on the bar make it obvious what was skipped and that a switch
	  exists -- the chrome carries a clickable toggle beside the speed slider for
	  the same reason.  hud_watch_info shipped defaulting to 0 in build 25, was
	  reported missing in build 26, and the note that came out of it was "A
	  feature nobody can find has not shipped."
	*/
	/*
	  BUILD 43 -- which path drawer, and how wide the screen-space one is.

	  DEFAULT 2 FROM BUILD 45.  It shipped at 1 for two builds because mode 2
	  computed correct geometry and did not reach the screen, and a default that
	  draws nothing is worse than the ribbon it replaced.  The cause was the
	  winding, the fix is one sign, and the essay at Watch_PathMode says why the
	  three builds of measurement either side of it all read correct.

	  Mode 1 is not deprecated and is not going away.  It is the depth-tested
	  one: a path behind a wall is hidden by the wall in mode 1 and drawn over it
	  in mode 2, and that is a real preference and not a defect in either.

	  hud_watch_path_px is a SEPARATE cvar from hud_watch_path_width rather than
	  a reinterpretation of it, because the two are not the same quantity: the
	  ribbon's 6 is world units at a 512-unit reference distance, and this one is
	  pixels.  Sharing the name would have silently made every existing config a
	  six-pixel line.  Patch 432: 1, anti-aliased (cl_lines.qc).
	*/
	registercvar("hud_watch_path_mode", "2", CVAR_ARCHIVE);
	registercvar("hud_watch_path_px", "1", CVAR_ARCHIVE);
	// The board's ticked lines and your own run's; -1 follows hud_watch_path_px.
	registercvar("hud_watch_path_px_board", "-1", CVAR_ARCHIVE);
	registercvar("hud_watch_path_px_trail", "-1", CVAR_ARCHIVE);
	// hud_watch_path_color went with Patch 632: hud_lines_color_own / _others
	// (Line_RegisterCvars) are read instead, and why not under the old name.
	// How far an imported run's line is pulled toward blue: 0 off, 1 all blue.
	// A blend, so it composes with the five readings rather than replacing them.
	registercvar("hud_watch_path_foreign", "0.55", CVAR_ARCHIVE);
	registercvar("hud_watch_path_far", "3000", CVAR_ARCHIVE);  // fade out by here, 0 never
	registercvar("hud_watch_path_probe", "0");

	registercvar("hud_watch_idle_speed", "20", CVAR_ARCHIVE);
	registercvar("hud_watch_idle_time", "0.5", CVAR_ARCHIVE);
	registercvar("hud_watch_idle_pad", "0", CVAR_ARCHIVE);
	registercvar("hud_watch_skipidle", "1", CVAR_ARCHIVE);
	registercvar("hud_watch_skipfail", "1", CVAR_ARCHIVE);     // Patch 778
	registercvar("hud_watch_path_fails", "0", CVAR_ARCHIVE);   // 0: successful attempts only
};
