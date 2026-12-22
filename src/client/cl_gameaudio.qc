/* Local CSS movement Foley. No movement or recording writes. */
float ga_valid, ga_next, ga_ground, ga_water, ga_stride, ga_stepat, ga_variant;
float ga_steps, ga_lands, ga_splashes, ga_swims, ga_calls, ga_jumps;
float ga_css, ga_fall, ga_jumpseq, ga_volume, ga_speed, ga_walking;
vector ga_pos, ga_vel;
string ga_last;
float ga_footvariant, ga_footat, ga_merged;
int ga_pickhistory;
// P2223: jump and landing edges from the predicted moves (GA_PredMove), so a lobby at 300 ms steps when
// you do.  Each edge counts once per command number: the chain replays every unacked command each frame.
float ga_phook, ga_pjump, ga_pjseq, ga_pland, ga_plseq, ga_plandvz, ga_plastvz, ga_plastseq, ga_plastoff;
float ga_landcnt, ga_predmode;
void() GM_Clear;
void() GM_Info;
void(string texture) GM_Inspect;
string(vector org, float step) GM_Sound;

// P2567: only the small, fixed set of weapon samples we actually precached. A miss still
// probes the live search path so a late mount works; don't cache arbitrary map sounds.
#define GA_WARM_MAX 40      // P2639: + the other gun shots and each weapon's resolved script sounds
string ga_warm[GA_WARM_MAX];
float ga_warmn, ga_warmmount;
void() GA_ForgetWarm =
{
	while (ga_warmn > 0)
	{
		ga_warmn -= 1;
		strunzone(ga_warm[ga_warmn]);
		ga_warm[ga_warmn] = "";
	}
	ga_warmmount = cvar("fs_css_weapon_assets");
};

float(string path) GA_Exists =
{
	local float f, i;
	if (ga_warmn) if (ga_warmmount == cvar("fs_css_weapon_assets"))
		for (i = 0; i < ga_warmn; i += 1) if (!strcmp(ga_warm[i], path)) return TRUE;
	f = fopen(strcat("sound/", path), FILE_READ);
	if (f < 0) return FALSE;
	fclose(f);
	return TRUE;
};

void(string path) GA_Warm =
{
	local float i;
	for (i = 0; i < ga_warmn; i += 1) if (!strcmp(ga_warm[i], path)) return;
	if (ga_warmn >= GA_WARM_MAX || !GA_Exists(path)) return;
	precache_sound(path);
	ga_warm[ga_warmn] = strzone(path);
	ga_warmn += 1;
};

void() GA_Assets =
{
	GA_ForgetWarm();
	GM_Clear();
	ga_footvariant = 0;
	ga_css = GA_Exists("player/footsteps/concrete1.wav");
	// CSS Player.FallDamage (game_sounds.txt), not HL2's pl_fallpain.
	ga_fall = (GA_Exists("player/damage1.wav") && GA_Exists("player/damage2.wav") && GA_Exists("player/damage3.wav"));
};

void() GA_Register =
{
	GA_RegisterLevel();
	registercommand("gameaudio_info");
	registercommand("gameaudio_material");
	GA_Assets();
};

// Shared safe emitter; weapons have their OWN opt-in/volume, not the feet gate.
float(string path, float volume) GA_Emit =
{
	if (volume <= 0) return FALSE;
	if (!GA_Exists(path)) return FALSE;
	localsound(path, 0, bound(0, volume, 1));
	if (strcmp(ga_last, "")) strunzone(ga_last);
	ga_last = strzone(path);
	ga_volume = bound(0, volume, 1);
	ga_calls = ga_calls + 1;
	return TRUE;
};

float(string path, float volume) GA_Play =
{
	if (!ga_css || cvar("cl_game_sfx") <= 0) return FALSE;
	return GA_Emit(path, cvar("cl_game_sfx") * volume);
};

float(float speed) GA_StepVolume =
{
	// Shipped walk cap is 260 * 0.52 = 135.2; allow 0.05 for float noise.
	if (speed <= 135.25) return 0;
	return 0.2 + 0.4 * bound(0, (speed - 135.25) / 114.75, 1);
};

float(vector feet) GA_Water =
{
	local float c, level;

	c = pointcontents(feet + '0 0 2');
	if (c != CONTENT_WATER && c != CONTENT_SLIME && c != CONTENT_LAVA) return 0;
	level = 1;
	if (getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED)
		c = pointcontents(feet + '0 0 22.5');
	else
		c = pointcontents(feet + '0 0 31');
	if (c == CONTENT_WATER || c == CONTENT_SLIME || c == CONTENT_LAVA) level = 2;
	return level;
};

float() GM_IsSnowFootstep;
// Snow steps may play without mounted CS:S: Christmas supplies its own fallback samples.
float() GA_SnowOK = { return (Xmas_On() && Xmas_SnowCover() && cvar("cl_game_sfx") > 0); };

float(vector feet, float water, float volume, float onlysnow) GA_Foot =
{
	local float emitted;
	local int pick;
	local string wave;
	if (volume <= 0) return FALSE;
	if (!GA_SnowOK())
		if (!ga_css || cvar("cl_game_sfx") <= 0) return FALSE;
	// Coalesce a step/landing followed immediately by the jump-contact edge.
	if (time - ga_footat < 0.12) { ga_merged = ga_merged + 1; return FALSE; }
	pick = (int)(ga_footvariant % 2);
	if (random() < 0.5) pick += 2i;
	if (water)
	{
		if (onlysnow) return FALSE;
		emitted = GA_Play(sprintf("player/footsteps/slosh%g.wav", ga_variant), volume);
	}
	else
	{
		wave = GM_Sound(feet, (float)pick);
		if (GM_IsSnowFootstep())
		{
			emitted = GA_Emit(wave, volume * cvar("cl_game_sfx"));
		}
		else
		{
			if (onlysnow) return FALSE;
			emitted = GA_Play(wave, volume);
		}
	}
	if (emitted)
	{
		ga_footvariant = (ga_footvariant + 1) % 2;
		ga_pickhistory = ((ga_pickhistory << 2i) | pick) & 65535i;
		ga_footat = time;
	}
	return emitted;
};

// CSQC_PredictPlayerMove, after the mover (cl_triggers.qc).  A hosted game never calls it
// (pr_csqc.c), so GA_Frame keeps the server's stats there.
void(float seq) GA_PredMove =
{
	ga_phook = time;
	if (predmove_pmtype == TG_PM_OLD_SPECTATOR || predmove_pmtype == TG_PM_SPECTATOR)
	{
		ga_plastseq = -1;
		return;
	}
	if (seq > ga_pjseq && predmove_wasground && !predmove_onground && predmove_vel_z > 100
	    && (predmove_buttons & TG_BUTTON_JUMP))
	{
		ga_pjump = ga_pjump + 1;
		ga_pjseq = seq;
	}
	// The fall going in is the previous call's: the command before, or this command's earlier part when the
	// engine splits it (same seq, a later offset).
	if (seq > ga_plseq && !predmove_wasground && predmove_onground
	    && (ga_plastseq == seq - 1 || (ga_plastseq == seq && predmove_offset > ga_plastoff)))
	{
		ga_pland = ga_pland + 1;
		ga_plandvz = ga_plastvz;        // the fall going in; the landing command's own is clipped to 0
		ga_plseq = seq;
	}
	ga_plastvz = predmove_vel_z;
	ga_plastseq = seq;
	ga_plastoff = predmove_offset;
};

void() GA_InputFrame =
{
	// Read only: walk intent also stays quiet during steering velocity overshoot.
	ga_walking = ((input_buttons & BTN_SPEED) != 0);
};

void() GA_Frame =
{
	local vector feet, vel, vel0, delta;
	local float grounded, water, speed, swimspeed, jumpseq, jumped, volume, ducked, landvol;

	// Keep the live body's footsteps, jump, splash and landing off-camera.
	// Invalidate the sample so we don't replay a pending edge after the cut.
	if (qp_camready || cvar("cl_game_sfx") <= 0 || !LT_StatsAreMine() || rec_gh_on || rec_wt_on ||
	    getstatf(STAT_FS_SPEC) || rw_on || getstatf(STAT_FS_MOVETYPE) != MOVETYPE_WALK)
	{
		ga_valid = FALSE;
		ga_footat = time - 1;
		ga_next = time;
		return;
	}
	if (time < ga_next) return;
	ga_next = time + 0.03;
	feet = pmove_org;
	ducked = ((getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED) != 0);
	// P2223: the predicted body when the prediction hook runs (a lobby); the stats one round trip late
	// otherwise (a hosted game, where they are not late).
	if (time - ga_phook < 0.25)
	{
		vel = pmove_vel;
		grounded = pmove_onground;
		jumpseq = ga_pjump;
	}
	else
	{
		vel = [getstatf(STAT_FS_VELOCITY), getstatf(STAT_FS_VELOCITY + 1), getstatf(STAT_FS_VELOCITY + 2)];
		grounded = ((getstatf(STAT_FS_FLAGS) & FL_ONGROUND) != 0);
		jumpseq = getstatf(STAT_FS_FOLEYJUMP);
	}
	if ((time - ga_phook < 0.25) != ga_predmode)
	{
		ga_predmode = (time - ga_phook < 0.25);
		ga_valid = FALSE;           // the two counters are different series: re-seed
	}
	vel0 = vel;
	water = GA_Water(feet);
	delta = feet - ga_pos;
	if (!ga_valid || vlen(delta) > 256)
	{
		ga_valid = TRUE;
		ga_stride = 0;
		ga_footat = time - 1;
		ga_stepat = time;
		ga_ground = grounded;
		ga_water = water;
		ga_pos = feet;
		ga_vel = vel;
		ga_jumpseq = jumpseq;
		ga_landcnt = ga_pland;
		return;
	}
	ga_variant = (ga_variant % 4) + 1;
	jumped = (jumpseq != ga_jumpseq);
	swimspeed = vlen(vel);
	vel_z = 0;
	speed = vlen(vel);
	ga_speed = speed;
	volume = (ducked || ga_walking) ? 0 : GA_StepVolume(speed);
	if ((water > 0) != (ga_water > 0))
	{
		if (GA_Play(sprintf("player/footsteps/wade%g.wav", ga_variant), 0.65))
			ga_splashes = ga_splashes + 1;
	}
	// Jump contact is not walking: even a standing/crouch jump has a cue.
	// The authoritative edge survives a land+jump between render samples.
	if (jumped && water < 2)
	{
		if (GA_Foot(feet, water, 0.35 + 0.25 * bound(0, speed / 250, 1), FALSE)) ga_jumps = ga_jumps + 1;
		ga_stride = 0;
		ga_stepat = time + 0.18;
	}
	else if ((ga_predmode ? (ga_pland != ga_landcnt && ga_plandvz < -160) : (grounded && !ga_ground && ga_vel_z < -160))
	         && !water)
	{
		if (ga_predmode) ga_vel_z = ga_plandvz;     // P2223: the predicted fall, read by the volume below
		// P1290: CS:S lands with the surface's step at 1.0 past PLAYER_MAX_SAFE_FALL_SPEED (580) and 0.85 past
		// PLAYER_FALL_PUNCH_THRESHOLD (350) (gamemovement.cpp CheckFalling/PlayerRoughLandingEffects).
		// Player.FallDamage sounds only with damage dealt (movehelper_server.cpp), which surf never deals.
		if (ga_vel_z < -580) landvol = 1;
		else if (ga_vel_z < -350) landvol = max(volume, 0.85);
		else landvol = volume;
		if (GA_Foot(feet, water, landvol, FALSE)) ga_lands = ga_lands + 1;
		ga_stepat = time + 0.15;
	}
	delta_z = 0;
	if (water >= 2 && swimspeed > 30 && time >= ga_stepat)
	{
		if (GA_Play(sprintf("player/footsteps/wade%g.wav", ga_variant), 0.55))
			ga_swims = ga_swims + 1;
		ga_stepat = time + 0.65;
	}
	else if (grounded && (volume > 0 || GA_SnowOK()))
	{
		ga_stride = ga_stride + vlen(delta);
		if (ga_stride >= 86 && time >= ga_stepat)
		{
			if (GA_Foot(feet, water, max(volume, 0.18), volume <= 0)) ga_steps = ga_steps + 1;
			ga_stride = 0;
			ga_stepat = time + 0.18;
		}
	}
	else ga_stride = 0;
	ga_ground = grounded;
	ga_water = water;
	ga_pos = feet;
	ga_vel = vel0;
	ga_jumpseq = jumpseq;
	ga_landcnt = ga_pland;
};

float() GA_Command =
{
	if (!strcmp(argv(0), "gameaudio_material"))
	{
		GM_Inspect(argv(1));
		return TRUE;
	}
	if (strcmp(argv(0), "gameaudio_info")) return FALSE;
	if (!strcmp(argv(1), "refresh")) GA_Assets();
	if (!strcmp(argv(1), "fall")) GA_Play(sprintf("player/damage%g.wav", floor(random() * 3) + 1), 0.7);
	print(sprintf("gameaudio: css %g css-fall %g calls %g steps %g land %g water %g swim %g\n",
		ga_css, ga_fall, ga_calls, ga_steps, ga_lands, ga_splashes, ga_swims));
	print(sprintf("gameaudio: last '%s' active %g ground %g depth %g\n", ga_last, ga_valid, ga_ground, ga_water));
	print(sprintf("gameaudio: speed %g volume %g hop-cues %g contact-seq %g\n", ga_speed, ga_volume, ga_jumps, ga_jumpseq));
	print(sprintf("gameaudio: merged %g picks(last8,2bits) %04lx\n", ga_merged, ga_pickhistory));
	GM_Info();
	return TRUE;
};
