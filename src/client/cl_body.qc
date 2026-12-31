/*
===========================================================================
  cl_body.qc -- lobby bodies from the pose stream.  Patch 383.

  Each avatar server/sv_pose.qc streams (its header is the wire grammar) is a
  CSQC entity here.  CSQC_Ent_Update pushes every sample into a ring of
  PB_RING cell entities; Body_Frame renders each body at a delayed clock
  between two samples with shared/sh_interp.qc; the predraw places and
  dresses it.

  CLOCK, per body.  o = min over two 0.5 s buckets of (arrival cltime - tick *
  pm_ticrate): the lowest-delay path, following drift.  The render clock R
  chases cltime - o - D, D = max(cl_body_delay, 1.5 * interval + 0.02), at
  +-5%; it jumps when > 0.25 s behind or below the ring's oldest cell, and
  holds when > 0.02 s ahead.  A sample
  > 0.25 s off o, or late by > 2 ticks while R had run past the newest sample
  (the owner's tick stopped), reseeds o and restarts R no earlier than the
  pose last drawn.  Past the newest sample R extrapolates cl_body_extrap s
  (position and angles), never while the sample is held.
===========================================================================
*/

// Wire: see sv_pose.qc.
#define PB_POSE     1
#define PB_LOOK     2
#define PB_SPEC     4
#define PB_RUN      8       // Patch 744: with SPEC, PBR_* and the velocity's fine part
#define PB_STATE    16      // Patch 744: the stage and board state, on change
#define PB_TYPE     128     // reserved: a type byte follows

#define PBR_RAMP    1

#define PBF_DUCKED  1
#define PBF_GROUND  2
#define PBF_NOCLIP  4
#define PBF_SERMASK 56
#define PBF_HELD    64
#define PBF_RESUME  128
#define PC_SPEC     256     // cell flag: this sample carried a SPEC block
#define PC_RAMP     512     // cell flag: movement clipped a ramp on this sample

#define PBL_COLOUR  1
#define PBL_TRAIL   2
#define PBL_MOTES   4       // drawn by nothing since Patch 772
#define PBL_GLOW    8
// PATCH 457: two bits, not one -- the trail length stop 0..3.  The pairing with
// 64 rather than 32 is explained where the message is written (sv_pose.qc).
#define PBL_LEN0    16
#define PBL_LEN1    64
#define PBL_CUSTOM  32
#define PBL_QUAKE   128

// Body_Pose's answer.
#define BP_LIVE     1       // a sample <= 1.0 s old, or held
#define BP_HELD     2
#define BP_VEL      4       // vel is real: this client receives the owner's SPEC
#define BP_DUCKED   8
#define BP_ONGROUND 16
#define BP_SNAP     32      // the drawn teleport serial changed this Body_Frame

// History for R to lag its target by the whole 0.25 s jump threshold plus D at
// 100 Hz (31 x 0.01 s); below the oldest cell Body_Eval jumps instead.
#define PB_RING     32

// body_trace status bits.
#define BT_STARVED  1       // R ran past the newest sample
#define BT_RESEED   2       // a sample since the last frame reseeded the clock
#define BT_SNAP     4
#define BT_UNDER    8       // R fell behind the oldest cell
#define BT_HOLD     16      // R held (ahead of target)
#define BT_JUMP     32      // R jumped (behind target)
#define BT_HELD     64
#define BT_RAW      128     // cl_body_raw: the newest sample, undelayed

// A cell (never drawn).  .origin/.angles/.velocity hold the sample.
.float  pc_t;               // unwrapped tick
.float  pc_eye;
.float  pc_fl;              // PBF_* less RESUME, plus PC_SPEC/PC_RAMP
.float  pc_keys;            // FSI_* mask
.float  pc_kraw;            // the wire keys byte, for body_trace
.float  pc_state, pc_track, pc_flags, pc_ticks;
// Patch 744: RUN and STATE (sv_pose.qc).  STATE carries forward cell to cell while
// samples keep their SPEC; pc_kok says this cell has one.
.float  pc_rf;              // PBR_*, -1 = no RUN
.float  pc_kok;
.vector pc_k0;              // [board count & 255, seg, segs]
.vector pc_k1;              // [cp, fails & 255, close count & 255]
.vector pc_k2;              // [stage word, close word, 0]
.vector pc_kn, pc_kv;       // board normal, board velocity (u/s)
.vector pc_kt;              // [split, delta, cp ticks]
.vector pc_kp;              // [cp delta, pb, 0]
.entity pc_next;            // newer
.entity pc_prev;            // older

// A body.
.entity pb_head;            // newest cell
.entity pb_nextbody;
.float  pb_n;               // valid cells
.float  pb_t0;              // tick of the first cell since the ring (re)started
.float  pb_slot;            // owner slot + 1; 0 until a LOOK
.float  pb_lo;              // last wire tick
.float  pb_tnew;            // newest tick, unwrapped
.float  pb_clk;             // the clock is seeded
.float  pb_o, pb_bmin0, pb_bmin1, pb_bt;
.float  pb_rclk;            // R, seconds of owner tick time
.float  pb_reval;           // the time last drawn
.float  pb_ivl;             // sample interval EWMA, s
.float  pb_starved;
.float  pb_rxt;             // cltime of the last sample
.float  pb_rsflag;
.float  pb_lf, pb_lc, pb_tc;
.vector pb_rgb;             // worn rgb, bytes
.float  pb_tlife;            // the trail's life, s (PTrail_Life)
.vector pb_rorg, pb_rang, pb_rvel;
.vector pb_mvel;                // P2794: pb_rvel, or from its samples where the server sent no velocity (a player is told nobody's)
.float  pb_reye, pb_rfl, pb_rkeys, pb_rkraw, pb_rser, pb_snap, pb_st;
.float  pb_rstate, pb_rtrack, pb_rflags, pb_rticks;
.entity pb_rcell;           // Patch 744: the cell Body_Eval drew from
.float  pb_trailok, pb_duck;
.float  pb_pvst;                // P1698: cltime this body was last in the view's PVS (Scene_InPVS)
.float  pb_rx, pb_rx0t, pb_tks, pb_gapn, pb_reseed, pb_under, pb_frames, pb_latef;

entity pb_list;
float  pb_tick;             // pm_ticrate
float  pb_ftime, pb_fdt;
float  pb_cv_delay, pb_cv_extrap, pb_cv_hermite, pb_cv_raw, pb_cv_fx;
float  pb_cv_fade, pb_cv_fnear, pb_cv_ffar, pb_fadeshader;
float  pb_tr_slot, pb_tr_n, pb_tr_dc;
entity pb_tr_ent;

float() Body_TickRate =
{
	local float t;

	t = serverkeyfloat("pm_ticrate");
	if (t <= 0)
		t = PM_TICK;
	return t;
};

// CSQC_RendererRestarted: the handle names another shader after a restart; Body_ReadCvars makes it again.
void() Body_FadeLost = { pb_fadeshader = 0; };

void() Body_ReadCvars =
{
	pb_cv_delay   = cvar("cl_body_delay");
	pb_cv_extrap  = cvar("cl_body_extrap");
	pb_cv_hermite = cvar("cl_body_hermite");
	pb_cv_raw     = cvar("cl_body_raw");
	pb_cv_fx      = cvar("cl_avfx");
	pb_cv_fade    = cvar("cl_playerfade");
	if (pb_cv_fnear != cvar("cl_playerfade_near") || pb_cv_ffar != cvar("cl_playerfade_far"))
	{       // on Vulkan they are part of the material
		pb_cv_fnear = cvar("cl_playerfade_near");
		pb_cv_ffar = cvar("cl_playerfade_far");
		pb_fadeshader = 0;
	}
	if (pb_cv_fade)
	if (!pb_fadeshader)
		pb_fadeshader = Body_FadeShader();
};

void() Body_RegisterCvars =
{
	registercvar("cl_body_delay",   "0.05");
	registercvar("cl_body_extrap",  "0.03");
	registercvar("cl_body_hermite", "1");
	registercvar("cl_body_raw",     "0");       // debug: newest sample, no interpolation
	/*
	  PATCH 457: OTHER PLAYERS' PARTICLES, YOUR CHOICE.  The server's
	  lobby_av_fxmax cap is gone -- it silently took effects away from
	  whoever joined late to protect a particle budget that was never close
	  -- so the clutter question belongs to the person looking at it rather
	  than to the server.  0 hides every other player's trail.
	  Not the glow: that is one texture fetch on a model already drawn and
	  spawns nothing.  Your OWN trail is cl_trailself, separately.
	*/
	registercvar("cl_avfx",         "1", CVAR_ARCHIVE);
	registercvar("cl_playerfade", "1", CVAR_ARCHIVE);
	registercvar("cl_playerfade_near", "32", CVAR_ARCHIVE);
	registercvar("cl_playerfade_far", "128", CVAR_ARCHIVE);
	registercommand("body_stats");
	registercommand("hideplayers");   // P1688: sv_player.qc stuffs it for !hide / !show
	registercommand("body_trace");
	Body_ReadCvars();
};

float(entity b) Body_Delay =
{
	return max(pb_cv_delay, 1.5 * b.pb_ivl + 0.02);
};

// The engine's colormod/glowmod byte (sv_ents.c:3927), so a streamed body wears
// exactly the tint the entity path gave it.
vector(vector v) Body_Q32 =
{
	return [bound(0, floor(v_x * 32), 255), bound(0, floor(v_y * 32), 255),
	        bound(0, floor(v_z * 32), 255)] * (1 / 32);
};

float(float slot) QP_RemoteHidesBody;
float(entity modelent, entity body, float slot) PG_SplitBody;
void(entity b) QP_BodyWatch;    // cl_quakecrash.qc (P2294)
void(entity b, vector feet, float ducked) Ball_Body;    // cl_ballplayer.qc (P2705)
// P2541: a remote body's pose costs ~30 us of QC a frame (31 bots behind the camera, VK 1080p), seen or not.
// Off-screen bodies pose at 20 Hz, ones under 100 px tall at 60/30/15 Hz by height, unseen (outside the PVS) at 4 Hz;
// at least 30 Hz within 1500 u in a live Battle round; every frame through a scope (WP_ScopeView zooms after the bodies
// are posed). A body that moved 64 u (120 unseen) since its last pose poses now: QP_Pose reseeds its state past 128 u.
float(entity b, vector feet, float reset) Body_PoseDue =
{
	local vector d, fov, size, vo;
	local float z, tx, ty, ivl, px;
	if (reset || !b.qp_dtbase || !cvar("cl_ragdoll_lod") || b.qp_burst > 0) return TRUE;
	if (cltime != b.pb_pvst)
	{
		if (vlen(feet - b.qp_prevorg) > 120) return TRUE;
		ivl = 0.25;
	}
	else
	{
		if (vlen(feet - b.qp_prevorg) > 64 || WP_IsScoped()) return TRUE;
		d = getproperty(VF_ANGLES);    // a vector local first: getproperty is float-typed
		makevectors(d);
		vo = getproperty(VF_ORIGIN);
		d = feet + '0 0 32' - vo;
		z = d * v_forward;
		size = getproperty(VF_SIZE);
		fov = getproperty(VF_FOV);      // 0 until the engine applies VF_AFOV at the render, unless set explicitly
		if (fov_x <= 0 || fov_y <= 0)
		{	// scr_fov_mode 0 on a wide view: the fov is horizontal
			fov_x = getproperty(VF_AFOV);
			if (fov_x <= 0) fov_x = cvar("fov");
			fov_x = bound(10, fov_x, 170) * (0.5 * 3.141593 / 180);
			tx = sin(fov_x) / cos(fov_x);
			ty = tx * size_y / max(1, size_x);
		}
		else
		{
			fov *= 0.5 * 3.141593 / 180;
			tx = sin(fov_x) / max(0.01, cos(fov_x));
			ty = sin(fov_y) / max(0.01, cos(fov_y));
		}
		// 1.34 and 100 u: other fov modes see wider, and a limb or a near shadow reaches past the body's centre
		if (z < -100 || fabs(d * v_right) > z * tx * 1.34 + 100 || fabs(d * v_up) > z * ty * 1.34 + 100) ivl = 0.05;
		else
		{
			px = 72 * size_y / (2 * max(1, z) * ty);    // standing height in pixels
			if (px >= 100) return TRUE;
			ivl = px >= 40 ? 1 / 60 : (px >= 16 ? 1 / 30 : 1 / 15);
		}
	}
	// cl_battle.qc Battle_RecFrame keeps the nearest bodies' bones at 30 Hz for the final-knockout replay
	if (btl_on && qp_ragman && btl_state == BTL_LIVE)
	{
		vo = getproperty(VF_ORIGIN);
		if (vlen(feet - vo) < 1500) ivl = min(ivl, 1 / 30);
	}
	return cltime - b.qp_dtbase >= ivl - 0.002;        // a frame's float jitter must not cost one
};

float() Body_Predraw =
{
	local float duck, quake;
	local vector rgb, org, kit, hd;

	// P2285: every player. The old `quake = qp_mi && (self.pb_lf & PBL_QUAKE)` compiled as
	// `(quake = qp_mi) && ...` (fteqcc binds = tighter than && and ||), so it already ignored PBL_QUAKE.
	if (!self.pb_n || (spc_hideslot && self.pb_slot == spc_hideslot) || pb_hideothers || Spec_NativeEye(self.pb_slot) ||
	    (qp_mi && self.pb_slot == (player_localnum + 1)))
	{
		self.pb_trailok = FALSE;
		return PREDRAW_NEXT;
	}

	org  = self.pb_rorg;
	if (QP_RemoteHidesBody(self.pb_slot) || Battle_BodyHidden(self))     // P2467: out of the round
	{
		self.pb_trailok = FALSE;
		return PREDRAW_NEXT;
	}
	duck = (self.pb_rfl & PBF_DUCKED) ? 1 : 2;
	quake = (qp_mi != 0 && !Inv_House(self.pb_slot - 1));
	if (!quake) org = QP_Feet(org, duck == 1);
	if ((!quake || !qp_ragman) && self.skeletonindex)
	{
		skel_delete(self.skeletonindex);
		self.skeletonindex = 0;
	}
	if (quake)
	{
		self.pb_duck = 0;
		RM_Flight(self, self.pb_rfl & PBF_NOCLIP);
		if (self.modelindex != (self.rm_tail ? rm_tail_mi : qp_mi))
			setmodelindex(self, self.rm_tail ? rm_tail_mi : qp_mi);
	}
	else if (duck != self.pb_duck)
	{
		self.pb_duck = duck;
		self.skin = self.rm_tail = 0;
		self.alpha = 1;
		self.scale = 0;
		self.basebone = self.frame = self.frame2 = self.lerpfrac = 0;
		self.qp_dtbase = self.qp_shotat = self.qp_burst = 0;
		setmodel(self, duck == 1 ? "models/player_duck.iqm" : "models/player.iqm");
	}
	setorigin(self, org);
	self.angles = [0, self.pb_rang_y, 0];
	// P1698: the engine culls a body outside the view's PVS on a Source map. Its trail is fed only while it is in
	// view, so what was drawn fades by age and nothing grows where you cannot see (another stage, behind your sky).
	if (Scene_InPVS(self, FALSE))
		self.pb_pvst = cltime;

	if (self.pb_lf & PBL_CUSTOM)
		rgb = self.pb_rgb * (1 / 255);
	else
		rgb = Av_PaletteRGB(self.pb_lc);
	/*
	  PATCH 457: the body's colour is the shirt/pants OVERLAY, fetched by the
	  renderer from this player's topcolor/bottomcolor userinfo through
	  .colormap (pr_csqc.c:881).  colormod would multiply it -- the shader adds
	  the overlay first and applies colormod after (defaultskin.glsl:317, :398) --
	  so it stays at the identity sentinel, which is '0 0 0' and not black.
	  pb_slot is already the owner's slot + 1, which is exactly what colormap
	  wants; 0 would fall through to TOP_DEFAULT and paint a brown shirt.
	*/
	self.colormod = '0 0 0';
	// Keep alpha/depth opaque; the fragment shader discards by proximity.
	self.forceshader = pb_cv_fade ? pb_fadeshader : 0;
	self.colormap = Battle_Colormap(self.pb_slot);     // P2529: a battle side's colours
	Battle_BodyLight(self);
	self.btl_cmslot = self.pb_slot;
	self.renderflags = (self.renderflags & ~QP_SWAPCOLORS) | (quake ? QP_SWAPCOLORS : 0);
	if (self.pb_lf & PBL_GLOW)
		self.glowmod = Body_Q32(Av_GlowModRGB(rgb));
	else
		self.glowmod = Body_Q32('0.032 0.032 0.032');

	// PATCH 457, A LINE SINCE 769 (cl_ptrail.qc): cl_avfx 0 hides other players'
	// trails for this viewer only.  Fed while hidden, so turning it back on draws
	// no segment across wherever that player went meanwhile.
	inv_glowink = Battle_GlowInk(self.pb_slot - 1);
	if (inv_glowink != '0 0 0')
	{	// P2797: Battle and Bomb Surf: everyone standing trails their colour, all alike
		if (cltime == self.pb_pvst)
			PTrail_Feed(PT_BODY + self.pb_slot - 1, org, (!self.pb_trailok || self.pb_snap), inv_glowink, BTL_TRAIL_LIFE, pb_cv_fx);
		else
			PTrail_Cut(PT_BODY + self.pb_slot - 1);
		self.pb_trailok = TRUE;
	}
	else if (self.pb_lf & PBL_TRAIL)
	{
		if (self.pb_slot >= 1)
		{
			if (cltime == self.pb_pvst)
				PTrail_Feed(PT_BODY + self.pb_slot - 1, org, (!self.pb_trailok || self.pb_snap),
				            Av_PaletteRGB(self.pb_tc), self.pb_tlife, pb_cv_fx);
			else
				PTrail_Cut(PT_BODY + self.pb_slot - 1);
		}
		self.pb_trailok = TRUE;
	}
	else
		self.pb_trailok = FALSE;
	if (ball_on)
	{
		if (cltime == self.pb_pvst) Ball_Body(self, QP_Feet(self.pb_rorg, duck == 1), duck == 1);
		return PREDRAW_NEXT;
	}
	if (quake)
	{
		self.forceshader = 0; // use the model material and the owner's existing colormap
		self.glowmod = '0 0 0';
		org = QP_Feet(org, duck == 1);
		// Use the owner's keys only where the existing stream includes them.
		self.rm_keys_known = self.pb_rfl & PC_SPEC;
		self.rm_side = ((self.pb_rkeys & FSI_RIGHT) != 0) - ((self.pb_rkeys & FSI_LEFT) != 0);
		self.rm_riding = (cltime == self.pb_pvst && (self.pb_rfl & PC_RAMP) && !(self.pb_rfl & (PBF_HELD | PBF_NOCLIP)));
		Battle_SitBlend(self, self.pb_slot - 1, self.pb_rfl & PBF_GROUND);     // P2467: dizzy, seated
		if (Body_PoseDue(self, org, self.pb_snap || (self.pb_rfl & PBF_HELD)))
			QP_Pose(self, org, self.pb_rang, !self.rm_tail && (self.pb_rfl & PBF_GROUND), !self.rm_tail && duck == 1,
			        self.pb_snap || (self.pb_rfl & PBF_HELD), cltime == self.pb_pvst);
		else
		{	// P2541: the last pose, carried along
			setorigin(self, org + [0, 0, 24 * self.scale]);
			self.angles = [0, self.pb_rang_y, 0];
		}
		if (!qp_ragman)     // P2914: not on a ramp, held, flying or just warped
			QP_JumpSeen(self, self.pb_mvel_z, self.pb_rfl & PBF_GROUND,
			            (cltime == self.pb_pvst && !self.rm_riding && !self.pb_snap && !(self.pb_rfl & (PBF_HELD | PBF_NOCLIP))), org);
		if (cltime == self.pb_pvst)
		{
			hd = getproperty(VF_ORIGIN);     // a vector local first: getproperty is float-typed
			hd -= self.origin;
			if (hd_x * hd_x + hd_y * hd_y > 400 || fabs(hd_z) > 60)     // P2914: not what a player you stand inside holds
				RM_ShowProp(self);
			QP_Items(self, self.pb_slot - 1, TRUE);     // P2294: aura, crown or Santa hat (P2287), as on a stock body
			QP_BodyWatch(self);                         // P2294: their wall crashes, seen here
			Battle_BodyFx(self, self.pb_slot - 1);      // P2467: dizzy eyes and birds, the ball in hand
		}
	}
	else if (cltime == self.pb_pvst)    // P1698: no hat, crown or glow for a body the engine culls
	{
		kit = Inv_Public(self.pb_slot - 1);
		if (qp_mi) QP_BodyWatch(self);
		else Xmas_BodyCrash(self);
		Inv_Draw(self, kit_y, Hats_Off(self.pb_slot - 1) ? 0 : kit_z, duck == 1, Xmas_HatOn(self.pb_slot - 1));   // P2287/P2294: off for a while after a crash
	}
	if (PG_SplitBody(self, self, self.pb_slot)) return PREDRAW_NEXT;
	self.btl_drawn = cltime;            // P2467: the round's final-knockout inset adds only bodies drawn this frame
	return PREDRAW_AUTOADD;
};

void(entity b) Body_New =
{
	local entity c, first, prev;
	local float i;

	first = world;
	prev  = world;
	for (i = 0; i < PB_RING; i = i + 1)
	{
		c = spawn();
		c.classname = "bodycell";
		if (first)
		{
			prev.pc_next = c;
			c.pc_prev = prev;
		}
		else
			first = c;
		prev = c;
	}
	prev.pc_next  = first;
	first.pc_prev = prev;

	b.classname = "lobbybody";
	b.pb_head   = prev;         // the first push lands on `first`
	b.pb_n      = 0;
	b.drawmask  = MASK_ENGINE;
	b.predraw   = Body_Predraw;
	b.pb_nextbody = pb_list;
	pb_list = b;
	if (pb_tick <= 0)
		pb_tick = Body_TickRate();
	b.pb_ivl = pb_tick;
};

void(entity b) SurfSfx_BodyGone;

void(entity b) Body_Free =
{
	local entity c, nx, o;
	local float i;

	if (b.skeletonindex) skel_delete(b.skeletonindex);
	c = b.pb_head;
	for (i = 0; i < PB_RING; i = i + 1)
	{
		nx = c.pc_next;
		remove(c);
		c = nx;
	}
	b.pb_head = world;

	if (pb_list == b)
		pb_list = b.pb_nextbody;
	else
		for (o = pb_list; o; o = o.pb_nextbody)
			if (o.pb_nextbody == b)
			{
				o.pb_nextbody = b.pb_nextbody;
				break;
			}
	if (pb_tr_ent == b)
		pb_tr_ent = world;
};

.float pb_trigwire, pb_trigmodel, pb_trigon;
.float pb_portalwire, pb_portalon, pb_portalwidth, pb_portalheight;
.string pb_portalname, pb_portalpartner;
void(entity state) Portal_NetState;

void() Body_TrigSeed =
{
	local entity e;

	for (e = nextent(world); e; e = nextent(e))
		if (e.pb_trigwire)
			Trig_NetState(e.pb_trigmodel, 1, e.pb_trigon);
};

void(entity wire) PG_Remove;
void(entity wire) PG_Net;

void() RL_Net;                          // cl_rocket.qc
void() RL_NetRemove;
void() CSQC_Ent_Remove =
{
	if (self.classname == "rl_net") RL_NetRemove();
	if (self.classname == "portalgun_wire") PG_Remove(self);
	if (self.pb_portalwire)
	{
		self.pb_portalon = FALSE;
		Portal_NetState(self);
	}
	if (self.pb_trigwire)
		Trig_NetState(self.pb_trigmodel, 0, 0);
	if (self.classname == "tplfx_net")
		Sprite_TplGone(self);               // P1432
	if (self.classname == "tplps_net")
		Emit_TplGone(self);
	if (self.em_npeff)
		strunzone(self.em_npeff);           // Patch 1028; the emitters go with the map
	if (self.trkc_tgt)
		strunzone(self.trkc_tgt);           // P1378
	if (self.trkc_nm)
		strunzone(self.trkc_nm);            // P1390
	if (self.pb_head)
	{
		SurfSfx_BodyGone(self);
		Body_Free(self);
	}
	remove(self);
};

entity(entity b, float t) Body_Push =
{
	local entity c;

	c = b.pb_head.pc_next;
	b.pb_head = c;
	if (!b.pb_n)
		b.pb_t0 = t;
	if (b.pb_n < PB_RING)
		b.pb_n = b.pb_n + 1;
	c.pc_t = t;
	return c;
};

// The oldest valid cell's tick.
float(entity b) Body_OldestT =
{
	if (b.pb_n >= PB_RING)
		return b.pb_head.pc_next.pc_t;
	return b.pb_t0;
};

void(entity d, entity s) Body_CopyState =
{
	d.pc_kok = s.pc_kok;
	d.pc_k0  = s.pc_k0;
	d.pc_k1  = s.pc_k1;
	d.pc_k2  = s.pc_k2;
	d.pc_kn  = s.pc_kn;
	d.pc_kv  = s.pc_kv;
	d.pc_kt  = s.pc_kt;
	d.pc_kp  = s.pc_kp;
};

// Everything but the tick.
void(entity d, entity s) Body_Copy =
{
	d.origin   = s.origin;
	d.angles   = s.angles;
	d.velocity = s.velocity;
	d.pc_eye   = s.pc_eye;
	d.pc_fl    = s.pc_fl;
	d.pc_keys  = s.pc_keys;
	d.pc_kraw  = s.pc_kraw;
	d.pc_state = s.pc_state;
	d.pc_track = s.pc_track;
	d.pc_flags = s.pc_flags;
	d.pc_ticks = s.pc_ticks;
	d.pc_rf    = s.pc_rf;
	Body_CopyState(d, s);
};

float() Body_R24 =
{
	local float lo, hi, v;

	lo = readshort();
	hi = readbyte();
	if (lo < 0)
		lo = lo + 65536;
	v = hi * 65536 + lo;
	if (v >= 8388608)
		v = v - 16777216;
	return v;
};

void(entity b) Body_ReadLook =
{
	local float s, lf, lc, tc, r, g, bl, a;
	local entity o;

	s  = readbyte();
	lf = readbyte();
	lc = readbyte();
	tc = readbyte();
	r  = readbyte();
	g  = readbyte();
	bl = readbyte();
	a  = readbyte();

	// A reconnect can briefly leave two bodies claiming one slot: the newest LOOK wins.
	for (o = pb_list; o; o = o.pb_nextbody)
		if (o != b && o.pb_slot == s + 1)
			o.pb_slot = 0;

	b.pb_slot = s + 1;
	b.pb_lf   = lf;
	b.pb_lc   = lc;
	b.pb_tc   = tc;
	b.pb_rgb  = [r, g, bl];
	b.alpha   = a / 255;
	// The length stop 0..3 out of the two-bit field.
	b.pb_tlife = PTrail_Life(((lf & PBL_LEN0) ? 1 : 0) + ((lf & PBL_LEN1) ? 2 : 0));
};

// On a sample that advanced the tick.
void(entity b, float t) Body_Clock =
{
	local float os;

	os = cltime - t * pb_tick;
	if (!b.pb_clk)
	{
		b.pb_clk   = TRUE;
		b.pb_bmin0 = os;
		b.pb_bmin1 = os;
		b.pb_bt    = cltime;
		b.pb_o     = os;
		b.pb_rclk  = t * pb_tick - Body_Delay(b);
		b.pb_reval = b.pb_rclk;
		return;
	}

	if (cltime - b.pb_bt >= 0.5)
	{
		b.pb_bmin1 = b.pb_bmin0;
		b.pb_bmin0 = os;
		b.pb_bt    = cltime;
	}
	else if (os < b.pb_bmin0)
		b.pb_bmin0 = os;

	if (fabs(os - b.pb_o) > 0.25 || (b.pb_starved && os - b.pb_o > 2 * pb_tick + 0.01))
	{
		b.pb_bmin0 = os;
		b.pb_bmin1 = os;
		b.pb_o     = os;
		b.pb_rclk  = max(cltime - os - Body_Delay(b), b.pb_reval);
		b.pb_reseed = b.pb_reseed + 1;
		b.pb_rsflag = TRUE;
		return;
	}
	b.pb_o = min(b.pb_bmin0, b.pb_bmin1);
};

// One read per statement: argument evaluation order is not guaranteed.
void(entity b, float spec, float run, float ramp) Body_ReadPose =
{
	local float lo, ox, oy, oz, pi, ya, ey, pf;
	local float vx, vy, vz, ky, st, tr, fl, tk;
	local float rf, fx, fy, fz;
	local float d, t, first, lag, mv, hold;
	local vector no, na;
	local entity c;

	lo = readshort();
	ox = Body_R24();
	oy = Body_R24();
	oz = Body_R24();
	pi = readshort();
	ya = readshort();
	ey = readbyte();
	pf = readbyte();
	vx = 0;  vy = 0;  vz = 0;  ky = 0;
	st = 0;  tr = 0;  fl = 0;  tk = 0;
	if (spec)
	{
		vx = readshort();
		vy = readshort();
		vz = readshort();
		ky = readbyte();
		st = readbyte();
		tr = readbyte();
		fl = Body_R24();
		tk = Body_R24();
	}
	rf = -1;  fx = 0;  fy = 0;  fz = 0;
	if (run)
	{
		rf = readbyte();
		fx = readchar();
		fy = readchar();
		fz = readchar();
	}

	if (lo < 0)
		lo = lo + 65536;
	if (pb_tick <= 0)
		pb_tick = Body_TickRate();

	d = 0;
	if (b.pb_n)
	{
		d = lo - b.pb_lo;
		d = d - 65536 * floor(d / 65536);
		if (d >= 32768)
		{
			b.pb_n   = 0;           // the owner's tick went backwards: start over
			b.pb_clk = FALSE;
		}
	}
	first = !b.pb_n;
	t = first ? lo : b.pb_tnew + d;
	b.pb_lo = lo;

	no = [ox, oy, oz] * (1 / 64);
	na = [pi * (360 / 65536), ya * (360 / 65536), 0];
	c  = b.pb_head;
	// Whole RHS parenthesised: fteqcc parses `x = a && b` as `(x = a) && b`.
	mv = (!first && (no != c.origin || na != c.angles));
	// Leaving a rest: hold the rest pose until the tick before this one.  A
	// newer sample can supersede the one carrying RESUME, so a move after two
	// equal cells (a rest marker, a keepalive) holds too.
	hold = (!first && d > 1 && ((pf & PBF_RESUME)
	       || (mv && b.pb_n > 1 && c.origin == c.pc_prev.origin && c.angles == c.pc_prev.angles)));
	// P5's control build: hold = FALSE;

	if (!first && d == 0)
		c = b.pb_head;              // same tick: a held keepalive, or a warp with no tick
	else
	{
		if (hold)
		{
			c = Body_Push(b, t - 1);
			Body_Copy(c, c.pc_prev);
		}
		c = Body_Push(b, t);
		if (first || !spec)
			c.pc_kok = FALSE;
		else
			Body_CopyState(c, c.pc_prev);
	}

	c.origin = no;
	c.angles = na;
	c.pc_eye = ey * 0.5;
	c.pc_fl  = pf - (pf & PBF_RESUME);
	if (ramp || (run && (rf & PBR_RAMP)))
		c.pc_fl = c.pc_fl | PC_RAMP;
	if (spec)
	{
		c.pc_fl    = c.pc_fl | PC_SPEC;
		c.velocity = [vx, vy, vz] + [fx, fy, fz] * (1 / 254);
		c.pc_kraw  = ky;
		c.pc_keys  = (ky & 63) | ((ky & 64) ? FSI_ATTACK : 0) | ((ky & 128) ? FSI_WALK : 0);
		c.pc_state = st;
		c.pc_track = tr;
		c.pc_flags = fl;
		c.pc_ticks = tk;
	}
	else
	{
		c.velocity = '0 0 0';
		c.pc_kraw  = 0;
		c.pc_keys  = 0;
		c.pc_state = 0;
		c.pc_track = 0;
		c.pc_flags = 0;
		c.pc_ticks = 0;
		c.pc_kok   = FALSE;
	}
	c.pc_rf = rf;

	lag = cltime - t * pb_tick - b.pb_o;
	if (first || d > 0)
	{
		b.pb_tnew = t;
		Body_Clock(b, t);
		if (!first)
		{
			b.pb_tks  = b.pb_tks + d;
			b.pb_gapn = b.pb_gapn + 1;
			pb_tk_total = pb_tk_total + d;
			if (d <= 8)
				b.pb_ivl = b.pb_ivl + 0.1 * (d * pb_tick - b.pb_ivl);
		}
	}

	b.pb_rxt = cltime;
	if (!b.pb_rx0t)
		b.pb_rx0t = cltime;
	b.pb_rx = b.pb_rx + 1;
	pb_rx_total = pb_rx_total + 1;

	if (pb_tr_n > 0 && b == pb_tr_ent)
		print(strcat(sprintf("bx %.4f %g %g %.4f", cltime, t, d, first ? 0 : lag),
		             sprintf(" %g %g %g %g\n", pf, spec ? 1 : 0, b.pb_rsflag, mv)));
};

// After the POSE it rode in with, so it lands on that sample.
void(entity b) Body_ReadState =
{
	local float bc, sg, ss, cp, fa, er, wd, ew, nx, ny, nz;
	local float vx, vy, vz, sp, de, ct, cd, pb;
	local entity c;

	bc = readbyte();
	sg = readbyte();
	ss = readbyte();
	cp = readbyte();
	fa = readbyte();
	er = readbyte();
	wd = readshort();
	ew = readshort();
	nx = readshort();
	ny = readshort();
	nz = readshort();
	vx = Body_R24();
	vy = Body_R24();
	vz = Body_R24();
	sp = Body_R24();
	de = Body_R24();
	ct = Body_R24();
	cd = Body_R24();
	pb = Body_R24();

	c = b.pb_head;
	if (!c || !b.pb_n || !(c.pc_fl & PC_SPEC))
		return;
	c.pc_kok = TRUE;
	c.pc_k0  = [bc, sg, ss];
	c.pc_k1  = [cp, fa, er];
	c.pc_k2  = [wd, ew, 0];
	c.pc_kn  = [nx, ny, nz] * (1 / 32767);
	c.pc_kv  = [vx, vy, vz] * (1 / 16);
	c.pc_kt  = [sp, de, ct];
	c.pc_kp  = [cd, pb, 0];
};

.float tfx_held, tfx_inst;      // P1432: holds a template copy's sprite entry or emitter range; its instance

// P1432: a template copy's edict now carries another wire (its remove was lost): free what it held, and its
// identity, so a later copy here is a new one.
void(entity e) TplFx_Drop =
{
	if (e.classname == "tplfx_net")
		Sprite_TplGone(e);
	if (e.classname == "tplps_net")
		Emit_TplGone(e);
	e.classname = "";
	e.tfx_held = FALSE;
	e.tfx_cls = e.tfx_inst = 0;
};

void(float isnew) CSQC_Ent_Update =
{
	local float f, st, dd, fr, v2, nid;

	f = readbyte();
	if (self.tfx_held)
	if (!(f & ENTWIRE_TYPED))
		TplFx_Drop(self);
	if (f & ENTWIRE_TYPED)
	{
		f = readbyte();
		if (self.tfx_held)
		if (f != ENTWIRE_TPLFX)
			TplFx_Drop(self);
		if (f == ENTWIRE_TRIGSTATE)
		{
			self.pb_trigwire = 1;
			self.pb_trigmodel = readshort();
			self.pb_trigon = readbyte();
			Trig_NetState(self.pb_trigmodel, 1, self.pb_trigon);
		}
		else if (f == ENTWIRE_PSYSSTATE || f == ENTWIRE_PSYSSTATE2)
		{
			self.classname = "emit_psysnet";
			self.origin_x = readfloat();
			self.origin_y = readfloat();
			self.origin_z = readfloat();
			if (self.em_npeff)
				strunzone(self.em_npeff);
			self.em_npeff = strzone(readstring());
			self.em_npon = readbyte();
			self.em_npfire = 0;
			if (f == ENTWIRE_PSYSSTATE2)
			{	// P1416: a first sight fires only a start the server calls fresh (not one from
				// before this client looked); after that, each new start fires once (at most three).
				st = readbyte();
				dd = readbyte();
				if (isnew)
					self.em_npfire = dd ? 1 : 0;
				else
				{
					dd = st - self.em_npstarts;
					if (dd < 0)
						dd = dd + 256;
					self.em_npfire = min(dd, 3);
				}
				self.em_npstarts = st;
			}
			Emit_PsysNet(self);
			self.em_npfire = 0;     // the map-load walk reapplies the state, never the burst
		}
		else if (f == ENTWIRE_FXSTATE || f == ENTWIRE_FXSTATE2)
		{	// P1430: as ENTWIRE_PSYSSTATE2's events -- on first sight only a fresh one fires
			self.classname = "fx_net";
			dd = TRUE;              // P1431's FXSTATE2: the identity on a first send only (not "||": both sides run)
			if (f == ENTWIRE_FXSTATE2)
				dd = readbyte();
			if (dd)
			{
				self.fx_ncls = readbyte();
				self.origin_x = readfloat();
				self.origin_y = readfloat();
				self.origin_z = readfloat();
				self.fx_ntnc = readfloat();
			}
			self.fx_non = readbyte();
			st = readbyte();
			dd = readbyte();
			if (isnew)
				self.fx_nfire = dd ? 1 : 0;
			else
			{
				dd = st - self.em_npstarts;
				if (dd < 0)
					dd = dd + 256;
				self.fx_nfire = min(dd, 3);
			}
			self.em_npstarts = st;
			if (self.fx_ncls == FX_CLS_SPRITE) self.fx_nscale = st;
			if (self.fx_ncls == FX_CLS_STEAM || self.fx_ncls == FX_CLS_SPARK || self.fx_ncls == FX_CLS_FIRE)
				Emit_FxNet(self);       // P1433: cl_emit.qc's emitters
			else
				Fx_Net(self);
			self.fx_nfire = 0;
		}
		else if (f == ENTWIRE_WTEXT)
		{	// P1438: the identity on a first send only, then shown or not, then SetMessage's text if it has set one
			self.classname = "wtext_net";
			if (readbyte())
			{
				self.origin_x = readfloat();
				self.origin_y = readfloat();
				self.origin_z = readfloat();
				self.fx_ntnc = readfloat();
			}
			self.fx_non = readbyte();
			self.wt_nset = readbyte();
			if (self.wt_nset & WT_SET_MSG)
			{	// freed by the flag: strzone("") compares equal to ""
				if (self.wt_nzoned)
					strunzone(self.wt_nmsg);
				self.wt_nmsg = strzone(readstring());
				self.wt_nzoned = TRUE;
			}
			if (self.wt_nset & WT_SET_COL)
			{
				self.wt_ncol_x = readbyte();
				self.wt_ncol_y = readbyte();
				self.wt_ncol_z = readbyte();
			}
			if (self.wt_nset & WT_SET_SIZE)
				self.wt_nsize = readfloat();
			Wt_Net(self);
		}
		else if (f == ENTWIRE_TPLFX)
		{	// P1432: a template's copy of a lump-drawn effect (cl_sprites.qc Sprite_TplNet, cl_emit.qc Emit_TplNet)
			if (!self.tfx_held)
				self.tfx_gen = self.tps_gen = -1;
			dd = readbyte();
			v2 = dd & TPLFX_V2;
			dd = dd & TPLFX_ID;
			nid = self.tfx_inst;
			st = self.tfx_cls;
			if (dd)
			{
				self.tfx_cls = readbyte();
				self.tfx_morg_x = readfloat();
				self.tfx_morg_y = readfloat();
				self.tfx_morg_z = readfloat();
				self.tfx_mtnc = readfloat();
				if (v2)
					self.tfx_inst = readfloat();
				self.origin_x = readfloat();
				self.origin_y = readfloat();
				self.origin_z = readfloat();
				self.angles_x = readfloat();
				self.angles_y = readfloat();
				self.angles_z = readfloat();
			}
			self.tfx_on = readbyte();
			// A new copy here: a new edict, or another instance's or class's identity on it (the last copy's
			// remove lost). Bracketed: = binds tighter than || here.
			nid = (isnew || (dd && (self.tfx_inst != nid || self.tfx_cls != st)));
			st = fr = 0;
			if (v2)
			{	// three bytes for every class (SV_TplFxSend)
				st = readbyte();
				fr = readbyte();
			}
			if (nid && !isnew)
			{	// the last copy's sprite entry or emitter range (TplFx_Drop would zero the identity just read)
				if (self.classname == "tplfx_net")
					Sprite_TplGone(self);
				if (self.classname == "tplps_net")
					Emit_TplGone(self);
			}
			self.tfx_held = TRUE;
			if (self.tfx_cls == FX_CLS_PSYS)
			{	// ENTWIRE_PSYSSTATE2's start count and fresh flag, read as that branch reads them
				self.classname = "tplps_net";
				if (nid)
					self.tps_fire = fr ? 1 : 0;
				else
				{
					fr = st - self.tps_starts;
					if (fr < 0)
						fr = fr + 256;
					self.tps_fire = min(fr, 3);
				}
				self.tps_starts = st;
				Emit_TplNet(self, dd);
				self.tps_fire = 0;      // a reload places it again, never with the burst
			}
			else
			{
				self.classname = "tplfx_net";
				Sprite_TplNet(self, dd && (nid || !v2));   // not the spawn frame's duplicate identity
			}
		}
		else if (f == ENTWIRE_LASERSTATE)
		{
			self.classname = "laser_net";
			if (readbyte())         // the identity, on a first send only
			{
				self.origin_x = readfloat();
				self.origin_y = readfloat();
				self.origin_z = readfloat();
				self.las_nettnc = crc16(TRUE, readstring());
			}
			self.las_neton = readbyte();
			Laser_Net(self);
		}
		else if (f == ENTWIRE_TRKSTATE)
			Trk_NetTrain(self);
		else if (f == ENTWIRE_TRKPROP)
			Trk_NetProp(self);
		else if (f == ENTWIRE_SPSTATE)
			Sp_NetState(self);
		else if (f == ENTWIRE_PORTALGUN)
		{
			self.classname = "portalgun_wire";
			PG_Net(self);
		}
		else if (f == ENTWIRE_BALL || f == ENTWIRE_BALL2)
			Battle_BallNet(f == ENTWIRE_BALL2);     // P2467, P2894
		else if (f == ENTWIRE_BTLSTICK)
			Battle_StickNet();              // P2538
		else if (f == ENTWIRE_ROCKET)
			RL_Net();
		else if (f == ENTWIRE_BOMB || f == ENTWIRE_BOMB2 || f == ENTWIRE_BOMB3)
			Bomb_Net((f == ENTWIRE_BOMB) ? 0 : ((f == ENTWIRE_BOMB3) ? 2 : 1));   // P2486, P2493
		else if (f == ENTWIRE_PORTALSTATE)
		{
			self.pb_portalwire = TRUE;
			self.pb_portalname = readstring();
			self.pb_portalpartner = readstring();
			self.pb_portalon = readbyte();
			self.pb_portalwidth = readfloat();
			self.pb_portalheight = readfloat();
			Portal_NetState(self);
		}
		return;
	}
	if (isnew || !self.pb_head)
		Body_New(self);
	if (f & PB_LOOK)
		Body_ReadLook(self);
	if (f & PB_POSE)
		Body_ReadPose(self, f & PB_SPEC, f & PB_RUN, f & PB_RAMP);
	if (f & PB_STATE)
		Body_ReadState(self);
	if (f & PB_SHOT)
	{
		local float wire, weapon;
		wire = readbyte();
		weapon = readbyte();
		if (qp_mi) QP_ReadShot(self, wire, weapon);
	}
};

// Past the newest sample by dt: its velocity, else the step from the cell
// before it continued (angles too, or a turning body stalls its yaw on every
// starved frame).  Into pb_xorg / pb_xang.
vector pb_xorg, pb_xang;
void(entity b, entity a, float dt) Body_Extrap =
{
	local entity p;
	local float g;

	pb_xorg = a.origin;
	pb_xang = a.angles;
	if (a.pc_fl & PC_SPEC)
		pb_xorg = a.origin + a.velocity * dt;
	if (b.pb_n < 2)
		return;
	p = a.pc_prev;
	g = a.pc_t - p.pc_t;
	if (g < 1 || g > 4 || (a.pc_fl & PBF_SERMASK) != (p.pc_fl & PBF_SERMASK))
		return;
	g = 1 + dt / (g * pb_tick);
	if (!(a.pc_fl & PC_SPEC))
		pb_xorg = p.origin + (a.origin - p.origin) * g;
	pb_xang = Interp_View(p.angles, a.angles, g);
};

void(entity b) Body_Eval =
{
	local entity a, nb, c;
	local float k, re, rt, nt, ot, ta, tb, f, held, st, ser, moving;
	local vector org;

	c    = b.pb_head;
	nt   = c.pc_t * pb_tick;
	ot   = Body_OldestT(b) * pb_tick;
	held = c.pc_fl & PBF_HELD;
	st   = b.pb_rsflag ? BT_RESEED : 0;
	b.pb_rsflag = FALSE;

	// Jump when far behind, or when R has left the ring and the target has not:
	// clamped to the oldest cell, R would step with every sample until caught up.
	rt = cltime - b.pb_o - Body_Delay(b);
	if (rt - b.pb_rclk > 0.25 || (b.pb_rclk < ot && rt >= ot))
	{
		b.pb_rclk = rt;
		st = st | BT_JUMP;
	}
	else if (b.pb_rclk - rt > 0.02)
		st = st | BT_HOLD;
	else
		b.pb_rclk = b.pb_rclk + pb_fdt * (1 + bound(-0.05, 5 * (rt - b.pb_rclk), 0.05));

	b.pb_starved = (b.pb_rclk > nt);
	if (b.pb_starved)
		st = st | BT_STARVED;
	re = min(b.pb_rclk, nt + (held ? 0 : pb_cv_extrap));
	if (pb_cv_raw)
	{
		re = nt;
		st = st | BT_RAW;
	}

	// a: the newest cell at or before re; nb: the one after it.
	a  = c;
	nb = world;
	k  = 1;
	while (k < b.pb_n && a.pc_t * pb_tick > re)
	{
		nb = a;
		a  = a.pc_prev;
		k  = k + 1;
	}
	if (a.pc_t * pb_tick > re)
	{
		re = a.pc_t * pb_tick;
		b.pb_under = b.pb_under + 1;
		st = st | BT_UNDER;
	}
	b.pb_reval = re;
	ta = a.pc_t * pb_tick;

	b.pb_rvel = (a.pc_fl & PC_SPEC) ? a.velocity : '0 0 0';
	b.pb_mvel = b.pb_rvel;
	if (!nb)
	{
		if (!(a.pc_fl & PC_SPEC)) if (b.pb_n >= 2) if (!held)
		if (a.pc_t > a.pc_prev.pc_t) if ((a.pc_fl & PBF_SERMASK) == (a.pc_prev.pc_fl & PBF_SERMASK))
			b.pb_mvel = (a.origin - a.pc_prev.origin) * (1 / ((a.pc_t - a.pc_prev.pc_t) * pb_tick));
		org = a.origin;
		b.pb_rang = a.angles;
		if (re > ta && !held)
		{
			Body_Extrap(b, a, re - ta);
			org = pb_xorg;
			b.pb_rang = pb_xang;
		}
		b.pb_reye = a.pc_eye;
	}
	else
	{
		tb = nb.pc_t * pb_tick;
		f  = (re - ta) / (tb - ta);
		if ((a.pc_fl & PBF_SERMASK) != (nb.pc_fl & PBF_SERMASK))
		{
			// A teleport between them: stay on a until nb is due, then snap.
			org = a.origin;
			b.pb_rang = a.angles;
			b.pb_reye = a.pc_eye;
		}
		else
		{
			if (pb_cv_hermite && (a.pc_fl & nb.pc_fl & PC_SPEC) && nb.pc_t - a.pc_t <= 4
			    && Interp_Fit(a.origin, a.velocity, nb.origin, nb.velocity, tb - ta) == INTERP_HERMITE)
				org = Interp_Hermite(a.origin, a.velocity, nb.origin, nb.velocity, tb - ta, f);
			else
				org = a.origin + (nb.origin - a.origin) * f;
			b.pb_rang = Interp_View(a.angles, nb.angles, f);
			b.pb_reye = a.pc_eye + (nb.pc_eye - a.pc_eye) * f;
			if (a.pc_fl & nb.pc_fl & PC_SPEC)
				b.pb_mvel = b.pb_rvel = a.velocity + (nb.velocity - a.velocity) * f;
			else b.pb_mvel = (nb.origin - a.origin) * (1 / (tb - ta));
		}
	}
	b.pb_rorg   = org;
	b.pb_rcell  = a;
	b.pb_rfl    = a.pc_fl;
	b.pb_rkeys  = a.pc_keys;
	b.pb_rkraw  = a.pc_kraw;
	b.pb_rstate = a.pc_state;
	b.pb_rtrack = a.pc_track;
	b.pb_rflags = a.pc_flags;
	b.pb_rticks = a.pc_ticks;
	if (a.pc_state == TS_RUNNING && !(a.pc_flags & TF_FROZEN))
	{
		b.pb_rticks = a.pc_ticks + max(0, re / pb_tick - a.pc_t);
		if (nb && (nb.pc_fl & PC_SPEC))
			b.pb_rticks = min(b.pb_rticks, nb.pc_ticks);
	}

	ser = a.pc_fl & PBF_SERMASK;
	b.pb_snap = (b.pb_frames > 0 && ser != b.pb_rser);
	b.pb_rser = ser;
	if (b.pb_snap)
		st = st | BT_SNAP;
	if (held)
		st = st | BT_HELD;
	b.pb_st = st;

	// Late = out of samples while the newest two differ; a rest runs past its
	// keepalives by design.
	moving = FALSE;
	if (b.pb_n > 1)
		moving = (c.origin != c.pc_prev.origin || c.angles != c.pc_prev.angles);
	b.pb_frames = b.pb_frames + 1;
	pb_bf_total = pb_bf_total + 1;
	if (b.pb_starved && moving && !held)
	{
		b.pb_latef = b.pb_latef + 1;
		pb_late_total = pb_late_total + 1;
	}
};

entity(float slot) Body_Find =
{
	local entity b;

	for (b = pb_list; b; b = b.pb_nextbody)
		if (b.pb_n && b.pb_slot == slot + 1)
			return b;
	return world;
};

float(float slot) Body_Has =
{
	return Body_Find(slot) != world;
};

// Seconds since the slot's last sample; -1 without a body.
float(float slot) Body_Age =
{
	local entity b;

	b = Body_Find(slot);
	if (!b)
		return -1;
	return cltime - b.pb_rxt;
};

// FSI_* of the drawn sample; 0 unless this client receives the owner's SPEC.
float(float slot) Body_Keys =
{
	local entity b;

	b = Body_Find(slot);
	if (!b || !(b.pb_rfl & PC_SPEC))
		return 0;
	return b.pb_rkeys;
};

float(float slot, __inout vector org, __inout vector ang, __inout float eye,
      __inout vector vel) Body_Pose =
{
	local entity b;
	local float r;

	b = Body_Find(slot);
	if (!b)
		return 0;
	org = b.pb_rorg;
	ang = b.pb_rang;
	eye = b.pb_reye;
	vel = '0 0 0';
	r = 0;
	if (b.pb_head.pc_fl & PBF_HELD)
		r = r | BP_HELD | BP_LIVE;
	if (cltime - b.pb_rxt <= 1)
		r = r | BP_LIVE;
	if (b.pb_rfl & PC_SPEC)
	{
		r = r | BP_VEL;
		vel = b.pb_rvel;
	}
	if (b.pb_rfl & PBF_DUCKED)
		r = r | BP_DUCKED;
	if (b.pb_rfl & PBF_GROUND)
		r = r | BP_ONGROUND;
	if (b.pb_snap)
		r = r | BP_SNAP;
	return r;
};

// The owner's run clock at the drawn time; 0 unless this client receives SPEC.
float(float slot, __inout float state, __inout float ticks, __inout float track,
      __inout float flags) Body_Run =
{
	local entity b;

	b = Body_Find(slot);
	if (!b || !(b.pb_rfl & PC_SPEC))
		return 0;
	state = b.pb_rstate;
	ticks = b.pb_rticks;
	track = b.pb_rtrack;
	flags = b.pb_rflags;
	return 1;
};

// body_trace with no stream body (lobby_av_stream 0, the control): the engine's
// lerped avatar, and an arrival per engine delta.
void() Body_TraceEngine =
{
	local float i, n, act, mi, dc;
	local vector o, a;

	if (nm_ok)
	{
		dc = getdeltacount(nm_mi_stand) + getdeltacount(nm_mi_duck);
		if (pb_tr_dc && dc > pb_tr_dc)
			print(sprintf("bx %.4f -1 %g 0 0 0 0\n", cltime, dc - pb_tr_dc));
		pb_tr_dc = dc;
	}

	n = getentity(0, GE_MAXENTS);
	for (i = 1; i < n; i = i + 1)
	{
		act = getentity(i, GE_ACTIVE);
		if (!act)
			continue;
		mi = getentity(i, GE_MODELINDEX);
		if ((nm_mi_stand && mi == nm_mi_stand) || (nm_mi_duck && mi == nm_mi_duck))
		{
			o = getentity(i, GE_ORIGIN);
			a = getentity(i, GE_ANGLES);
			print(strcat(sprintf("bt %.4f 0 %.3f %.3f %.3f %.3f %.3f", cltime, o_x, o_y, o_z, a_y, a_x),
			             " 0 0 0 0 -1 0\n"));
			return;
		}
	}
};

void() Body_Trace =
{
	local entity b;

	if (pb_tr_n <= 0)
		return;
	pb_tr_n = pb_tr_n - 1;

	b = pb_tr_ent;
	if (!b)
	{
		if (pb_tr_slot >= 0)
			b = Body_Find(pb_tr_slot);
		else
			for (b = pb_list; b; b = b.pb_nextbody)
				if (b.pb_n)
					break;
		pb_tr_ent = b;
	}
	if (!b)
	{
		Body_TraceEngine();
		return;
	}
	print(strcat(sprintf("bt %.4f %.3f %.3f %.3f %.3f %.3f %.3f", cltime, b.pb_reval / pb_tick,
	                     b.pb_rorg_x, b.pb_rorg_y, b.pb_rorg_z, b.pb_rang_y, b.pb_rang_x),
	             sprintf(" %.2f %g %g %g %g %g\n", b.pb_reye, b.pb_st, b.pb_rkeys, b.pb_rkraw,
	                     b.pb_slot - 1, b.pb_rfl)));
};

// CSQC_UpdateView, after Ghost_Frame and before the spectate camera and addentities.
void() Body_Frame =
{
	local entity b;
	local float n;

	pb_tick = Body_TickRate();
	pb_fdt  = cltime - pb_ftime;
	if (pb_fdt < 0)
		pb_fdt = 0;
	if (pb_fdt > 1)
		pb_fdt = 1;
	pb_ftime = cltime;
	Body_ReadCvars();

	n = 0;
	for (b = pb_list; b; b = b.pb_nextbody)
	{
		if (!b.pb_n)
			continue;
		Body_Eval(b);
		n = n + 1;
	}
	pb_nbodies = n;
	Body_Trace();
};

void() Body_Stats =
{
	local entity b;
	local float span;

	print(sprintf("body: cltime %.3f, %g bodies, tick %g, delay %g extrap %g raw %g\n",
	              cltime, pb_nbodies, pb_tick, pb_cv_delay, pb_cv_extrap, pb_cv_raw));
	for (b = pb_list; b; b = b.pb_nextbody)
	{
		span = cltime - b.pb_rx0t;
		print(sprintf("bs slot %g rx %g rate %.2f gap %.3f ivl %.4f D %.4f\n",
		              b.pb_slot - 1, b.pb_rx, span > 0 ? b.pb_rx / span : 0,
		              b.pb_gapn ? b.pb_tks / b.pb_gapn : 0, b.pb_ivl, Body_Delay(b)));
		print(sprintf("bs slot %g frames %g late %g reseed %g under %g age %.3f\n",
		              b.pb_slot - 1, b.pb_frames, b.pb_latef, b.pb_reseed, b.pb_under,
		              cltime - b.pb_rxt));
	}
};

float(string cmd) Body_ConsoleCommand =
{
	tokenize(cmd);

	if (argv(0) == "body_stats")
	{
		Body_Stats();
		return TRUE;
	}
	if (argv(0) == "body_trace")
	{
		// body_trace <slot|-1 the first body> <frames>
		pb_tr_slot = (argv(1) == "") ? -1 : stof(argv(1));
		pb_tr_n    = (argv(2) == "") ? 600 : stof(argv(2));
		pb_tr_ent  = world;
		pb_tr_dc   = 0;
		print(sprintf("body_trace: slot %g, %g frames\n", pb_tr_slot, pb_tr_n));
		return TRUE;
	}
	return FALSE;
};
