// Surf cues loop mounted WAVs at their authored cue or across the whole file.
#define SFA_WIND_VARIANTS 2
#define SFA_RAMP_VARIANTS 3
#define SFA_AIR_START 1500
#define SFA_AIR_SPAN 2500
#define SFA_VOICES 4
#define SFA_RANGE 900
#define SFA_FLOOR (1 / 255)

// Optional engine export: 1 ramp, -1 off ramp, 0 unavailable (including older clients).
float pmove_rampcontact;
entity sfa_local;
entity sfa_voice[SFA_VOICES];
entity sfa_near[SFA_VOICES];
float sfa_dist[SFA_VOICES];
string sfa_wind_path[SFA_WIND_VARIANTS], sfa_slide_path[SFA_RAMP_VARIANTS], sfa_air_path;
float sfa_wind_trim[SFA_WIND_VARIANTS], sfa_slide_trim[SFA_RAMP_VARIANTS];
float sfa_wind_pick, sfa_slide_pick, sfa_wind_skin, sfa_wind, sfa_rampat, sfa_count, sfa_stress;
float sfa_air_gain, sfa_air_pitch;
.float sfa_skin, sfa_level, sfa_pitch, sfa_speed, sfa_rank;
.entity sfa_owner, sfa_source;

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

float(vector vel) SurfSfx_StrafeLevel =
{
	local vector wish;
	local float speed, wishspeed, maxspeed, aircap, aa, dt, fric, c, cap, push;

	if (!getinputstate(clientcommandframe)) return 0;
	makevectors([0, input_angles_y, 0]);
	wish = v_forward * input_movevalues_x + v_right * input_movevalues_y;
	wishspeed = vlen(wish);
	aa = serverkeyfloat("sv_airaccelerate");
	if (wishspeed <= 0 || aa <= 0) return 0;

	maxspeed = serverkeyfloat("sv_maxspeed");
	if (maxspeed <= 0) maxspeed = PM_RUN_SPEED;
	aircap = serverkeyfloat("pm_maxairspeed");
	if (aircap <= 0) aircap = 30;
	dt = serverkeyfloat("pm_ticrate");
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

void(entity e, float target, float speed, float dt, float spatial) SurfSfx_Slide =
{
	local float gain, pitch, flags, skin;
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
	flags = spatial ? SOUNDFLAG_FORCELOOP : (SOUNDFLAG_FORCELOOP | SOUNDFLAG_NOSPACIALISE);
	// Passing the same sample updates the existing channel in place; offset 0 preserves phase.
	soundupdate(e, CHAN_BODY, sfa_slide_path[skin], gain, spatial, e.sfa_pitch, flags, 0);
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

void(float level, float dt) SurfSfx_Remote =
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
	eye = getproperty(VF_ORIGIN);
	for (b = pb_list; b; b = b.pb_nextbody)
	{
		b.sfa_rank = 0;
		if (!b.pb_slot || b.pb_slot == player_localnum + 1 || !b.pb_n || !b.pb_rcell || b.pb_snap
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
		gain = level * 0.5 * SurfSfx_RampLevel(b.sfa_speed) * bound(0, (SFA_RANGE - sfa_dist[i]) / 150, 1);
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
		SurfSfx_Slide(e, gain, b.sfa_speed, dt, ATTN_NORM);
		if (e.sfa_level) sfa_count += 1;
		else SurfSfx_DropVoice(e);
	}
};

void(float active) SurfSfx_Frame =
{
	local float mix, dt, ground, contact, wantwind, wantslide, wantair, speed;
	local vector vel;

	mix = bound(0, cvar("cl_game_sfx"), 1);
	if (!active || !mix || intermission || serverkeyfloat(SERVERKEY_PAUSESTATE) || rec_wt_on || rw_on)
	{
		SurfSfx_Reset();
		return;
	}
	dt = bound(0, clframetime, 0.08);
	if (dt <= 0) return;
	SurfSfx_Pick();
	SurfSfx_Remote(cvar("sfx_lobby") ? mix * bound(0, cvar("sfx_ramp"), 1) : 0, dt);

	if ((sfa_wind_pick < 0 && sfa_slide_pick < 0 && !sfa_air_path) || rec_gh_on || !LT_StatsAreMine() || getstatf(STAT_FS_SPEC)
	    || getstatf(STAT_FS_HOLD) || getstatf(STAT_FS_MOVETYPE) != MOVETYPE_WALK
	    || (getstatf(STAT_FS_TIMERFLAGS) & TF_FROZEN) || (getstatf(STAT_FS_PMFLAGS) & PMF_LADDER)
	    || GA_Water(pmove_org) >= 2)
	{
		SurfSfx_StopLocal();
		return;
	}
	if (pmove_rampcontact)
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
		if (time - ga_phook < 0.25 && pmove_org != '0 0 0')
		{
			ground = pmove_onground;
			vel = pmove_vel;
		}
	}
	wantwind = wantslide = wantair = sfa_stress = 0;
	contact = (!ground && contact);
	speed = vlen(vel);
	if (sfa_air_path) wantair = mix * bound(0, cvar("sfx_air"), 1) * SurfSfx_AirLevel(speed);
	if (contact)
	{
		sfa_rampat = cltime;
		if (sfa_slide_pick >= 0) wantslide = mix * bound(0, cvar("sfx_ramp"), 1) * SurfSfx_RampLevel(speed);
	}
	// On the ramp the flat-air projection is not the plane grade. Suppress the wind
	// through short contact gaps rather than sounding a false warning while riding.
	if (sfa_wind_pick >= 0 && !ground && !contact && cltime - sfa_rampat > 0.08 && cvar("sfx_strafe") > 0
	    && serverkeyfloat("pm_physicsmode") == 1)
		wantwind = mix * bound(0, cvar("sfx_strafe"), 1) * SurfSfx_StrafeLevel(vel);

	if (!sfa_local && (wantwind >= SFA_FLOOR || wantslide >= SFA_FLOOR || wantair >= SFA_FLOOR)) sfa_local = spawn();
	if (!sfa_local) return;
	SurfSfx_Wind(wantwind, dt);
	SurfSfx_Slide(sfa_local, wantslide, speed, dt, ATTN_NONE);
	SurfSfx_Air(wantair, speed, dt);
};

void() SurfSfx_Info =
{
	local float pitch, slide, airpitch;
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
};
