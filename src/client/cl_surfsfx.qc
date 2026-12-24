// Surf cues loop mounted WAVs at their authored cue or across the whole file.
#define SFA_WIND_VARIANTS 2
#define SFA_RAMP_VARIANTS 3
#define SFA_AIR_START 1500
#define SFA_AIR_SPAN 2500
#define SFA_VOICES 4
#define SFA_RANGE 1200
#define SFA_FLOOR (1 / 255)
#define SFA_WIND_TOP 0.35       // the most SurfSfx_WindLevel and SurfSfx_RampLevel give
#define SFA_RAMP_TOP 0.32
// P2274: a rider heard from outside your own eye (third person, spectating, other surfers) is mixed
// this much over your first-person slide, so it carries.
#define SFA_WATCH 1.35
#define SFA_REMOTE_ATTN 0.75
#define SFA_PAN_DIST 8          // units from the listener: enough to pan, too near to attenuate

entity sfa_local;
entity sfa_voice[SFA_VOICES];
entity sfa_near[SFA_VOICES];
float sfa_dist[SFA_VOICES];
string sfa_wind_path[SFA_WIND_VARIANTS], sfa_slide_path[SFA_RAMP_VARIANTS], sfa_air_path;
float sfa_wind_trim[SFA_WIND_VARIANTS], sfa_slide_trim[SFA_RAMP_VARIANTS];
float sfa_wind_pick, sfa_slide_pick, sfa_wind_skin, sfa_wind, sfa_rampat, sfa_count, sfa_stress;
float sfa_air_gain, sfa_air_pitch;
float sfa_feel_ramp, sfa_feel_wind;     // P2692: your own slide and strafe warning, 0..1, whatever their volumes are
// P2274: the focus rider (you, or who you watch), its ramp plane and the slide's stereo side.
vector sfa_rampn;
float sfa_pan, sfa_boost, sfa_who, sfa_nsrc;
.float sfa_skin, sfa_level, sfa_pitch, sfa_speed, sfa_rank;
.entity sfa_owner, sfa_source;

float pr_low, pr_high, pr_active;       // P2692, cl_pad.qc: the motors now; a controller is what plays

float() Pad_Rumbles =
{
	if (!pr_active || !checkbuiltin(gp_rumble)) return FALSE;
	return cvar("pad_rumble") > 0;
};

float(float c, float push, float cap) SurfSfx_Grade =
{
	if (push <= 0 || cap <= 0) return 0;
	// AirAccelerate changes squared speed by push * (2*c + push).
	// 0.5 is speed-neutral, above is loss. Track the fast side, not bar pixels.
	return bound(0, 0.5 - (c + 0.5 * push) / (2 * cap), 1);
};

float(float grade, float threshold) SurfSfx_WindLevel =
{
	threshold = bound(0, threshold, 1);
	if (grade <= threshold) return 0;
	// Give the start of the fade enough level to hear over the map ambience.
	return 0.05 + 0.30 * sqrt((grade - threshold) / (1 - threshold));
};

// yaw and mv (forward, side) are the command the tick ran; P2474: a replay passes its recorded ones and movevars.
float(vector vel, float yaw, vector mv, float aa, float maxspeed, float aircap, float dt) SurfSfx_StrafeOf =
{
	local vector wish;
	local float speed, wishspeed, fric, c, cap, push;

	makevectors([0, yaw, 0]);
	wish = v_forward * mv_x + v_right * mv_y;
	wishspeed = vlen(wish);
	if (wishspeed <= 0 || aa <= 0) return 0;

	if (maxspeed <= 0) maxspeed = PM_RUN_SPEED;
	if (aircap <= 0) aircap = 30;
	if (dt <= 0) dt = PM_TICK;
	fric = (vel_z > 0 && vel_z <= 140) ? 0.25 : 1;
	wish = wish * (1 / wishspeed);
	wishspeed = min(wishspeed, maxspeed);
	vel_z = 0;
	speed = vlen(vel);
	if (speed <= 100) return 0;
	c = vel * wish;
	cap = min(aircap, wishspeed);
	push = min(aa * wishspeed * dt * fric, cap - c);
	sfa_stress = SurfSfx_Grade(c, push, cap);
	// Taper the early cue on slow hops and very small movement input.
	return SurfSfx_WindLevel(sfa_stress, cvar("sfx_strafe_threshold"))
	       * bound(0, (speed - 100) / 300, 1) * bound(0, push / aircap, 1);
};

float(vector vel) SurfSfx_StrafeLevel =
{
	if (!getinputstate(clientcommandframe)) return 0;
	return SurfSfx_StrafeOf(vel, input_angles_y, input_movevalues, serverkeyfloat("sv_airaccelerate"),
	                        serverkeyfloat("sv_maxspeed"), serverkeyfloat("pm_maxairspeed"), serverkeyfloat("pm_ticrate"));
};

float(float speed) SurfSfx_RampLevel =
{
	return 0.10 * bound(0, speed / 600, 1) + 0.22 * bound(0, (speed - 600) / 3400, 1);
};

float(float speed) SurfSfx_RampPitch =
{
	return 100 + 2 * bound(0, speed / 1000, 1) + 3 * bound(0, (speed - 1000) / 1000, 1);
};

float(float speed) SurfSfx_AirBlend =
{
	return bound(0, (speed - SFA_AIR_START) / SFA_AIR_SPAN, 1);
};

float(float speed) SurfSfx_AirLevel =
{
	if (speed <= SFA_AIR_START) return 0;
	return 0.025 + 0.13 * SurfSfx_AirBlend(speed);
};

float(float old, float target, float dt, float release) SurfSfx_Fade =
{
	return target + (old - target) * pow(0.1, dt / (target > old ? 0.065 : release));
};

// The listener is the rendered camera (r_surf.c defaults it there; nothing calls SetListener).
// A crash cut moves the camera after this frame's audio (QP_ApplyCrashView), so take its eye.
vector() SurfSfx_EarOrigin =
{
	local vector v;
	v = getproperty(VF_ORIGIN);
	if (qp_camready) v = qp_cameye;
	return v;
};
vector() SurfSfx_EarAngles =
{
	local vector v;
	v = getproperty(VF_ANGLES);
	if (qp_camready) v = qp_camangles;
	return v;
};

// P2274: the ramp a contact rests on, from a short hull trace down from the feet (moving down can only
// hit a plane facing up); '0 0 0' when it finds nothing steeper than ground.
vector(vector feet) SurfSfx_TraceRamp =
{
	tracebox(feet + '0 0 2', PM_HULL_MINS, PM_DUCK_MAXS, feet - '0 0 8', MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction >= 1 || trace_plane_normal_z >= PM_STANDABLE) return '0 0 0';
	return trace_plane_normal;
};

// The side of the camera the ramp is on, -1 left .. 1 right, scaled by sfx_ramp_stereo. The normal
// points out of the ramp, so the contact is on its far side. Eased so a turn sweeps rather than clicks.
void(float dt, float fresh) SurfSfx_Pan =
{
	local float want;
	makevectors(SurfSfx_EarAngles());
	want = bound(0, cvar("sfx_ramp_stereo"), 1) * bound(-1, -(sfa_rampn * v_right), 1);
	if (fresh) sfa_pan = want;
	else sfa_pan = want + (sfa_pan - want) * pow(0.1, dt / 0.1);
};

// P2274: the focus slide sits SFA_PAN_DIST from the listener toward sfa_pan, so the mixer pans it
// (snd_dma.c SND_Spatialize: 1 -/+ side per ear). With s_doppler on, the mixer replaces a placed
// channel's rate every frame with 1 + s_doppler * dir.(listener vel + source vel) / 9000, the listener's
// being simvel (= pmove_vel): this velocity cancels it and puts the slide's own pitch back.
void(entity e, float pitch) SurfSfx_Place =
{
	local vector dir;
	local float dop;
	makevectors(SurfSfx_EarAngles());
	dir = v_forward * sqrt(1 - sfa_pan * sfa_pan) + v_right * sfa_pan;
	e.origin = SurfSfx_EarOrigin() + dir * SFA_PAN_DIST;
	dop = cvar("s_doppler");
	e.velocity = '0 0 0';
	if (dop) e.velocity = dir * ((pitch / 100 - 1) * 9000 / dop) - pmove_vel;
};

void(entity e, float target, float speed, float dt, float focus) SurfSfx_Slide =
{
	local float gain, pitch, skin;
	skin = sfa_slide_pick;
	if (e.sfa_level) skin = e.sfa_skin;
	if (skin < 0) return;
	// Fade the old variant before swapping the sample on this channel.
	if (skin != sfa_slide_pick) target = 0;
	else target *= sfa_slide_trim[skin];
	gain = SurfSfx_Fade(e.sfa_level, target, dt, 0.19);
	if (gain < SFA_FLOOR && target < SFA_FLOOR)
	{
		if (e.sfa_level) stopsound(e, CHAN_BODY);
		e.sfa_level = 0;
		return;
	}
	pitch = SurfSfx_RampPitch(speed);
	if (!e.sfa_level) e.sfa_pitch = pitch;
	else if (target > 0) e.sfa_pitch = SurfSfx_Fade(e.sfa_pitch, pitch, dt, 0.14);
	e.sfa_level = gain;
	e.sfa_skin = skin;
	if (focus) SurfSfx_Place(e, e.sfa_pitch);
	// Passing the same sample updates the existing channel in place; offset 0 preserves phase.
	soundupdate(e, CHAN_BODY, sfa_slide_path[skin], gain, focus ? ATTN_NORM : SFA_REMOTE_ATTN, e.sfa_pitch,
	            SOUNDFLAG_FORCELOOP, 0);
};

void(float target, float dt) SurfSfx_Wind =
{
	local float gain, skin;
	skin = sfa_wind_pick;
	if (sfa_wind) skin = sfa_wind_skin;
	if (skin < 0) return;
	if (skin != sfa_wind_pick) target = 0;
	else target *= sfa_wind_trim[skin];
	gain = SurfSfx_Fade(sfa_wind, target, dt, 0.12);
	if (gain < SFA_FLOOR && target < SFA_FLOOR)
	{
		if (sfa_wind) stopsound(sfa_local, CHAN_VOICE);
		sfa_wind = 0;
		return;
	}
	sfa_wind = gain;
	sfa_wind_skin = skin;
	soundupdate(sfa_local, CHAN_VOICE, sfa_wind_path[skin], gain, ATTN_NONE, 100,
	            SOUNDFLAG_FORCELOOP | SOUNDFLAG_NOSPACIALISE, 0);
};

void(float target, float speed, float dt) SurfSfx_Air =
{
	local float gain, pitch;
	gain = SurfSfx_Fade(sfa_air_gain, target, dt, 0.22);
	if (gain < SFA_FLOOR && target < SFA_FLOOR)
	{
		if (sfa_air_gain) stopsound(sfa_local, CHAN_ITEM);
		sfa_air_gain = 0;
		return;
	}
	pitch = 100 + 5 * SurfSfx_AirBlend(speed);
	if (!sfa_air_gain) sfa_air_pitch = pitch;
	else if (target > 0) sfa_air_pitch = SurfSfx_Fade(sfa_air_pitch, pitch, dt, 0.22);
	sfa_air_gain = gain;
	soundupdate(sfa_local, CHAN_ITEM, sfa_air_path, gain, ATTN_NONE, sfa_air_pitch,
	            SOUNDFLAG_FORCELOOP | SOUNDFLAG_NOSPACIALISE, 0);
};

void(entity e) SurfSfx_DropVoice =
{
	if (!e || !e.sfa_owner) return;
	e.sfa_owner.sfa_source = world;
	e.sfa_owner = world;
	stopsound(e, CHAN_BODY);
	e.sfa_level = 0;
};

void(entity b) SurfSfx_BodyGone =
{
	if (b.sfa_source) SurfSfx_DropVoice(b.sfa_source);
};

void() SurfSfx_StopLocal =
{
	if (sfa_wind) stopsound(sfa_local, CHAN_VOICE);
	if (sfa_air_gain) stopsound(sfa_local, CHAN_ITEM);
	if (sfa_local && sfa_local.sfa_level) stopsound(sfa_local, CHAN_BODY);
	sfa_wind = sfa_stress = sfa_air_gain = 0;
	if (sfa_local) sfa_local.sfa_level = 0;
	sfa_rampat = -1;
	sfa_rampn = '0 0 0';
	sfa_pan = sfa_who = sfa_nsrc = 0;
	sfa_boost = 1;
};

void() SurfSfx_StopRemote =
{
	local float i;
	for (i = 0; i < SFA_VOICES; i += 1) SurfSfx_DropVoice(sfa_voice[i]);
	sfa_count = 0;
};

void() SurfSfx_Reset =
{
	SurfSfx_StopLocal();
	SurfSfx_StopRemote();
};

void() SurfSfx_Pick =
{
	local float wind, slide;
	wind = GA_WindVariant();
	slide = GA_SlideVariant();
	if (!sfa_wind_path[wind]) wind = 0;
	if (!sfa_slide_path[slide]) slide = GA_RAMP_DEFAULT;
	if (!sfa_slide_path[slide]) slide = 0;
	sfa_wind_pick = sfa_wind_path[wind] ? wind : -1;
	sfa_slide_pick = sfa_slide_path[slide] ? slide : -1;
};

string(string path) SurfSfx_Mount =
{
	if (!checkbuiltin(soundupdate) || !checkbuiltin(stopsound)) return __NULL__;
	if (!GA_Exists(path)) return __NULL__;
	return path;
};

void() SurfSfx_Assets =
{
	SurfSfx_Reset();
	sfa_wind_path[0] = SurfSfx_Mount("ambient/wind/wind_tunnel1.wav");
	sfa_wind_path[1] = SurfSfx_Mount("ambient/wind/wind_bass.wav");
	sfa_air_path = SurfSfx_Mount("ambient/levels/canals/windmill_wind_loop1.wav");
	sfa_slide_path[0] = SurfSfx_Mount("physics/concrete/concrete_block_scrape_rough_loop1.wav");
	sfa_slide_path[1] = SurfSfx_Mount("physics/concrete/concrete_scrape_smooth_loop1.wav");
	sfa_slide_path[2] = SurfSfx_Mount("physics/metal/metal_box_scrape_rough_loop2.wav");
	// Match typical levels across variants, not their peak volume.
	sfa_wind_trim[0] = 1; sfa_wind_trim[1] = 1.85;
	sfa_slide_trim[0] = 1; sfa_slide_trim[1] = 1.45; sfa_slide_trim[2] = 0.94;
	SurfSfx_Pick();
};

float(entity b) SurfSfx_BodySpeed =
{
	local entity a, p;
	local float t;

	if (b.pb_rfl & PC_SPEC) return vlen(b.pb_rvel);
	// Ordinary lobby poses need no velocity payload. Use the segment ending at the
	// rendered sample, never a render-frame delta (jitter) or a discontinuity (warp).
	a = b.pb_rcell;
	if (a.pc_t <= Body_OldestT(b)) return 0;
	p = a.pc_prev;
	if ((a.pc_fl & PBF_SERMASK) != (p.pc_fl & PBF_SERMASK)) return 0;
	t = (a.pc_t - p.pc_t) * pb_tick;
	if (t <= 0 || t > 0.20) return 0;
	return vlen(a.origin - p.origin) / t;
};

// skip: the watched rider's slot + 1, whose slide is the focus slide instead.
void(float level, float dt, float skip) SurfSfx_Remote =
{
	local entity b, e;
	local vector eye;
	local float i, j, d, gain;

	if (sfa_slide_pick < 0 || level <= 0)
	{
		if (sfa_count) SurfSfx_StopRemote();
		return;
	}
	for (i = 0; i < SFA_VOICES; i += 1)
	{
		sfa_near[i] = world;
		sfa_dist[i] = SFA_RANGE;
	}
	eye = SurfSfx_EarOrigin();
	for (b = pb_list; b; b = b.pb_nextbody)
	{
		b.sfa_rank = 0;
		if (!b.pb_slot || b.pb_slot == player_localnum + 1 || b.pb_slot == skip || !b.pb_n || !b.pb_rcell || b.pb_snap
		    || cltime - b.pb_rxt > 0.22 || (b.pb_head.pc_fl & (PBF_HELD | PBF_NOCLIP | PBF_GROUND))) continue;
		if (!(b.pb_rfl & PC_RAMP) && !b.sfa_source) continue;
		d = vlen(b.pb_rorg - eye);
		if (d >= sfa_dist[SFA_VOICES - 1]) continue;
		b.sfa_speed = (b.pb_rfl & PC_RAMP) ? SurfSfx_BodySpeed(b) : 0;
		if (b.sfa_speed <= 0 && !b.sfa_source) continue;
		for (i = SFA_VOICES - 1; i > 0; i -= 1)
		{
			if (d >= sfa_dist[i - 1]) break;
			sfa_near[i] = sfa_near[i - 1];
			sfa_dist[i] = sfa_dist[i - 1];
		}
		sfa_near[i] = b;
		sfa_dist[i] = d;
	}
	for (i = 0; i < SFA_VOICES; i += 1)
		if (sfa_near[i]) sfa_near[i].sfa_rank = 1;
	for (i = 0; i < SFA_VOICES; i += 1)
	{
		e = sfa_voice[i];
		if (e && e.sfa_owner && !e.sfa_owner.sfa_rank) SurfSfx_DropVoice(e);
	}

	sfa_count = 0;
	for (i = 0; i < SFA_VOICES; i += 1)
	{
		b = sfa_near[i];
		if (!b) break;
		gain = level * SFA_WATCH * SurfSfx_RampLevel(b.sfa_speed) * bound(0, (SFA_RANGE - sfa_dist[i]) / 150, 1);
		e = b.sfa_source;
		if (!e)
		{
			if (gain < SFA_FLOOR) continue;
			for (j = 0; j < SFA_VOICES; j += 1)
			{
				e = sfa_voice[j];
				if (!e) sfa_voice[j] = e = spawn();
				if (!e.sfa_owner) break;
			}
			if (j == SFA_VOICES) continue;
			e.sfa_owner = b;
			b.sfa_source = e;
		}
		e.origin = b.pb_rorg;
		SurfSfx_Slide(e, gain, b.sfa_speed, dt, FALSE);
		if (e.sfa_level) sfa_count += 1;
		else SurfSfx_DropVoice(e);
	}
};

// P2474: the tick from the drawn sample to the next: the velocity it started from (a sample's velocity is after
// its own command, which leaves vel.wish at the air cap) and the next sample's command and yaw, with the file's
// movevars (its pmpin), else this server's. v3 files carry no command.
float() SurfSfx_ReplayStrafe =
{
	local float aa, ms, cap, pm;
	local vector mv;
	if (!rec_wt_v4 || rec_wt_paused) return 0;
	if (!wt_trn_moves) return 0;
	pm = (rec_wt_physmode >= 0) ? rec_wt_physmode : serverkeyfloat("pm_physicsmode");
	if (pm != 1) return 0;
	aa = wt_trn_aa;
	if (aa <= 0) aa = serverkeyfloat("sv_airaccelerate");
	ms = wt_trn_speed;
	if (ms <= 0) ms = serverkeyfloat("sv_maxspeed");
	cap = wt_trn_cap;
	if (cap <= 0) cap = serverkeyfloat("pm_maxairspeed");
	mv = rec_wt_cmvb;
	if (rec_wt_movekeys) mv = mv * 450;     // a pressed key is a full move
	return SurfSfx_StrafeOf(rec_wt_cva, rec_wt_cpb_y, mv, aa, ms, cap, rec_wt_tickrate);
};

// P2274: the focus rider, whose cues play as your own (sfa_who): 1 you, 2 you seen from outside (third
// person, crash camera), 3 the rider spectate shows in first or third person (its free camera hears
// everyone as other riders), 4 the player a native spectator tracks (stats are the target's, Patch 361),
// 5 (P2474) the rider of the open replay, from its sample (cl_watch.qc Watch_Sample); live riders stay quiet.
void(float active) SurfSfx_Frame =
{
	local float mix, dt, ground, contact, wantwind, wantslide, wantair, speed, skip, spec, fresh, rumble, level;
	local vector vel, feet, n;
	local entity b;

	mix = bound(0, cvar("cl_game_sfx"), 1);
	rumble = Pad_Rumbles();
	sfa_feel_ramp = sfa_feel_wind = 0;
	if (!active || (!mix && !rumble) || intermission || serverkeyfloat(SERVERKEY_PAUSESTATE) || rw_on)
	{
		SurfSfx_Reset();
		return;
	}
	dt = bound(0, clframetime, 0.08);
	if (dt <= 0) return;
	SurfSfx_Pick();

	spec = getstatf(STAT_FS_SPEC);
	b = world;
	skip = sfa_who = 0;
	if (rec_wt_on)
		sfa_who = 5;
	else if (spec > 0)
	{
		if (spc_cam)
		if (spc_mode != SPM_FREE)
		{
			skip = spec;
			b = Body_Find(spec - 1);
			sfa_who = 3;
		}
	}
	else if (!spec)
	{
		if (LT_StatsAreMine()) sfa_who = hud_external_view ? 2 : 1;
		else if (getstatf(STAT_FS_STATOWNER) > 0)
		{
			skip = getstatf(STAT_FS_STATOWNER);
			sfa_who = 4;
		}
	}
	SurfSfx_Remote((cvar("sfx_lobby") && sfa_who != 5) ? mix * bound(0, cvar("sfx_ramp"), 1) : 0, dt, skip);

	// The sounds are CS:S's; a player without it can still feel them.
	if ((sfa_wind_pick < 0 && sfa_slide_pick < 0 && !sfa_air_path && !rumble) || (rec_gh_on && sfa_who != 5) || !sfa_who)
	{
		SurfSfx_StopLocal();
		return;
	}
	if (sfa_who == 5)
	{
		if (GA_Water(rec_wt_org) >= 2)
		{
			SurfSfx_StopLocal();
			return;
		}
		feet = rec_wt_org;
		ground = rec_wt_onground;
		contact = rec_wt_rc;
		vel = rec_wt_vel;
		speed = vlen(vel);
		// paused, or held on the last frame: everything fades out
		if (rec_wt_paused)
		{
			contact = speed = 0;
			vel = '0 0 0';
		}
	}
	else if (sfa_who == 3)
	{
		// The drawn pose (cl_body.qc), not your held body's stats.
		if (!b || cltime - b.pb_rxt > 0.22 || b.pb_snap || (b.pb_head.pc_fl & (PBF_HELD | PBF_NOCLIP))
		    || GA_Water(b.pb_rorg) >= 2)
		{
			SurfSfx_StopLocal();
			return;
		}
		feet = b.pb_rorg;
		ground = !!(b.pb_rfl & PBF_GROUND);
		contact = !!(b.pb_rfl & PC_RAMP);
		vel = b.pb_rvel;
		speed = SurfSfx_BodySpeed(b);
	}
	else
	{
		feet = (sfa_who == 4) ? SurfSfx_EarOrigin() - [0, 0, getstatf(STAT_VIEWHEIGHT)] : pmove_org;
		if (getstatf(STAT_FS_HOLD) || getstatf(STAT_FS_MOVETYPE) != MOVETYPE_WALK
		    || (getstatf(STAT_FS_TIMERFLAGS) & TF_FROZEN) || (getstatf(STAT_FS_PMFLAGS) & PMF_LADDER)
		    || GA_Water(feet) >= 2)
		{
			SurfSfx_StopLocal();
			return;
		}
		if (pmove_rampcontact && sfa_who != 4)
		{
			contact = (pmove_rampcontact > 0);
			ground = pmove_onground;
			vel = pmove_vel;
		}
		else
		{
			contact = getstatf(STAT_FS_RAMPCONTACT);
			ground = !!(getstatf(STAT_FS_FLAGS) & FL_ONGROUND);
			vel = [getstatf(STAT_FS_VELOCITY), getstatf(STAT_FS_VELOCITY + 1), getstatf(STAT_FS_VELOCITY + 2)];
			if (sfa_who != 4)
			if (time - ga_phook < 0.25 && pmove_org != '0 0 0')
			{
				ground = pmove_onground;
				vel = pmove_vel;
			}
		}
		speed = vlen(vel);
	}
	sfa_boost = (sfa_who == 1 || (sfa_who == 5 && wt_cam_mode == WT_CAM_EYES)) ? 1 : SFA_WATCH;
	wantwind = wantslide = wantair = sfa_stress = 0;
	contact = (!ground && contact);
	if (sfa_air_path) wantair = sfa_boost * mix * bound(0, cvar("sfx_air"), 1) * SurfSfx_AirLevel(speed);
	if (contact)
	{
		sfa_rampat = cltime;
		if (sfa_who <= 2) sfa_feel_ramp = SurfSfx_RampLevel(speed) / SFA_RAMP_TOP;
		if (sfa_slide_pick >= 0)
		{
			wantslide = sfa_boost * mix * bound(0, cvar("sfx_ramp"), 1) * SurfSfx_RampLevel(speed);
			fresh = !(sfa_local && sfa_local.sfa_level);
			if (fresh) sfa_rampn = '0 0 0';
			// Your own feet are predicted (P2260), so trace there first; the server's plane is a round
			// trip old. A tracked player's stats are all this client has.
			n = '0 0 0';
			sfa_nsrc = 0;
			if (sfa_who != 4) n = SurfSfx_TraceRamp(feet);
			if (n != '0 0 0') sfa_nsrc = 1;
			else if (sfa_who == 5)
			{
				if (rec_wt_gnorm_z < PM_STANDABLE) n = rec_wt_gnorm;    // v4's recorded plane; v3 holds '0 0 1'
				if (n != '0 0 0') sfa_nsrc = 3;
			}
			else if (sfa_who != 3)
			{
				n = [getstatf(STAT_FS_RAMPNORM), getstatf(STAT_FS_RAMPNORM + 1), getstatf(STAT_FS_RAMPNORM + 2)];
				if (n != '0 0 0') sfa_nsrc = 2;
			}
			if (n != '0 0 0') sfa_rampn = n;
			SurfSfx_Pan(dt, fresh);
		}
	}
	// On the ramp the flat-air projection is not the plane grade. Suppress the wind
	// through short contact gaps rather than sounding a false warning while riding.
	// It reads your input (or the replay's recorded command), so it is never another rider's.
	if (sfa_who <= 2 || sfa_who == 5)
	if (!ground && !contact && cltime - sfa_rampat > 0.08 && (cvar("sfx_strafe") > 0 || rumble))
	{
		level = 0;
		if (sfa_who == 5) level = SurfSfx_ReplayStrafe();
		else if (serverkeyfloat("pm_physicsmode") == 1) level = SurfSfx_StrafeLevel(vel);
		if (sfa_wind_pick >= 0) wantwind = mix * bound(0, cvar("sfx_strafe"), 1) * level;
		if (sfa_who <= 2) sfa_feel_wind = level / SFA_WIND_TOP;
	}

	if (!sfa_local && (wantwind >= SFA_FLOOR || wantslide >= SFA_FLOOR || wantair >= SFA_FLOOR)) sfa_local = spawn();
	if (!sfa_local) return;
	SurfSfx_Wind(wantwind, dt);
	SurfSfx_Slide(sfa_local, wantslide, speed, dt, TRUE);
	SurfSfx_Air(wantair, speed, dt);
};

void() SurfSfx_Info =
{
	local float pitch, slide, airpitch;
	local entity b;
	SurfSfx_Pick();
	pitch = 100;
	if (sfa_local && sfa_local.sfa_level)
	{
		pitch = sfa_local.sfa_pitch;
		slide = sfa_local.sfa_level;
	}
	else slide = 0;
	print(sprintf("surfsfx: mounted wind/ramp %g/%g; local gain %.3f/%.3f; ramp pitch %.1f%%; lobby voices %g\n",
	              sfa_wind_pick >= 0, sfa_slide_pick >= 0, sfa_wind, slide, pitch, sfa_count));
	print(sprintf("surfsfx: strafe grade %.3f, threshold %g (loss above 0.5); wind/ramp variants %g/%g (-1 unmounted)\n",
	              sfa_stress, bound(0, cvar("sfx_strafe_threshold"), 1), sfa_wind_pick, sfa_slide_pick));
	print(sprintf("surfsfx: ramp contact predicted %s, server %.0f\n",
	              pmove_rampcontact ? (pmove_rampcontact > 0 ? "ramp" : "off") : "unavailable",
	              getstatf(STAT_FS_RAMPCONTACT)));
	airpitch = 100;
	if (sfa_air_gain) airpitch = sfa_air_pitch;
	print(sprintf("surfsfx: mounted air %g; air gain %.3f; air pitch %.1f%%\n", !!sfa_air_path, sfa_air_gain, airpitch));
	print(sprintf("surfsfx: focus %s x%.2f; ramp plane %v from %s; stereo side %.2f (sfx_ramp_stereo %g); other surfers %s\n",
	              (sfa_who == 1) ? "you" : ((sfa_who == 2) ? "you (outside view)" : ((sfa_who == 3) ? "spectated rider"
	              : ((sfa_who == 4) ? "tracked player" : ((sfa_who == 5) ? "replay rider" : "none")))), sfa_boost, sfa_rampn,
	              (sfa_nsrc == 1) ? "trace" : ((sfa_nsrc == 2) ? "server" : ((sfa_nsrc == 3) ? "replay" : "nothing")), sfa_pan,
	              bound(0, cvar("sfx_ramp_stereo"), 1), cvar("sfx_lobby") ? "on" : "off"));
	if (sfa_local && sfa_local.sfa_level)
	{
		makevectors(SurfSfx_EarAngles());
		print(sprintf("surfsfx: slide emitter %.1fu from the ear, right %.2f, velocity %v\n",
		              vlen(sfa_local.origin - SurfSfx_EarOrigin()),
		              (sfa_local.origin - SurfSfx_EarOrigin()) * v_right / SFA_PAN_DIST, sfa_local.velocity));
	}
	print(sprintf("surfsfx: listener %v (other surfers within %gu)\n", SurfSfx_EarOrigin(), SFA_RANGE));
	print(sprintf("surfsfx: rumble %s; ramp %.2f, strafe %.2f; motors heavy %.2f, light %.2f\n",
	              Pad_Rumbles() ? "on" : "off", sfa_feel_ramp, sfa_feel_wind, pr_low, pr_high));
	for (b = pb_list; b; b = b.pb_nextbody)
		if (b.pb_slot && b.pb_n && b.pb_rcell)
			print(sprintf("surfsfx: rider #%g at %.0fu, ramp %g, speed %.0f, sample age %.2fs, voice %g\n",
			              b.pb_slot - 1, vlen(b.pb_rorg - SurfSfx_EarOrigin()), !!(b.pb_rfl & PC_RAMP),
			              SurfSfx_BodySpeed(b), cltime - b.pb_rxt, b.sfa_source ? b.sfa_source.sfa_level : 0));
};
