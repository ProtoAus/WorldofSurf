// The rocket launcher, client half (sv_rocket.qc, sh_rocket.qc). cl_rocket_style picks the look only:
// 0 Quake (id1 PAK0), 1 the Quake remaster (rerelease pak0: md5 models, its sounds, square particles),
// 2 Team Fortress 2. Everything is read from the player's own Steam games (engine fs_rocket_mount).
// Your own shots are drawn from your command stream (RL_PreMove) and your own blast's push is predicted
// on the command the server applies it; other players' rockets come from ENTWIRE_ROCKET.
#define RL_RING 1024
#define RL_STYLE_Q1 0
#define RL_STYLE_QR 1
#define RL_STYLE_TF 2
// Per command: its sequence, msec, attack, a predicted fire, angles. One declarator a line (float *a, *b is a float**).
float *rl_hseq;
float *rl_hms;
float *rl_hb0;
float *rl_hfire;
vector *rl_hang;
float rl_decided;                       // the newest command a fire was decided for
float rl_mountnext, rl_pfx;
float rl_fx_trail, rl_fx_boom, rl_fx_trailqr, rl_fx_boomqr;
float rl_fireat, rl_unechoed, rl_unechoedat, rl_lastevent;
string rl_vmodel;
entity rl_vm, rl_mis, rl_spr, rl_tracer;
.float rl_kind;                         // 1 own predicted, 2 the server's, 3 a blast
.float rl_fseq, rl_len, rl_sky, rl_t0, rl_state, rl_slot, rl_conf, rl_cseq, rl_cage, rl_done, rl_bflags;
.float rl_net, rl_netage, rl_netat, rl_bt, rl_style0;
.vector rl_start, rl_dir, rl_last, rl_boom;
.entity rl_mate;                        // an own rocket's server copy

void() RL_Register =
{
	registercvar("cl_rocket_style", "0", CVAR_ARCHIVE);     // 0 Quake, 1 Quake remaster, 2 Team Fortress 2
	registercvar("cl_rocket_predict", "1");
	registercommand("rocket"); registercommand("rl"); registercommand("rl_demo");
	rl_hseq = (float*)memalloc(RL_RING * 4);
	rl_hms = (float*)memalloc(RL_RING * 4);
	rl_hb0 = (float*)memalloc(RL_RING * 4);
	rl_hfire = (float*)memalloc(RL_RING * 4);
	rl_hang = (vector*)memalloc(RL_RING * 12);
	rl_decided = -1;
};

// Quake's particles as FTE's faithful set spells them (partcfgs/faithful.cfg, Quake's r_part.c ramps):
// the trail is ramp3 rising at 40, the blast 512 of ramp1 that speed up plus 512 of ramp2 that drag.
// The remaster look draws them as solid squares (its r_squareparticles).
void(string n, string tex) RL_PartSet =
{
	localcmd(strcat("r_part ", n, "trail\n{\ntexture ", tex, "\ntcoords 0 0 16 16 32\nrotationstart 0\nstep 3\nscale 4\ndie 1.2\ndiesubrand 0.6\n",
		"rampmode absolute\nrampindexlist 109 107 6 5 4 3\nspawnorg 3\ngravity -40\n}\n"));
	localcmd(strcat("r_part ", n, "boom2\n{\ntexture ", tex, "\ntcoords 0 0 16 16 32\nrotationstart 0\ncount 512\nscale 4\nalphadelta 0\ndie 0.5333\n",
		"diesubrand 0.2667\nrampmode absolute\nrampindexlist 111 110 109 108 107 106 104 102\nrandomvel 256\ngravity 40\nfriction 1\nspawnorg 16\n}\n"));
	localcmd(strcat("r_part ", n, "boom\n{\ntexture ", tex, "\ntcoords 0 0 16 16 32\nrotationstart 0\ncount 512\nscale 4\ndie 0.8\ndiesubrand 0.4\nrandomvel 256\n",
		"rampmode absolute\nrampindexlist 111 109 107 105 103 101 99 97\ngravity 40\nfriction -4\nspawnorg 16\nassoc ", n, "boom2\n}\n"));
};

void() RL_Particles =
{
	if (rl_pfx) return;
	rl_pfx = TRUE;
	// p_classic.c's own shader on its own generated dots (renderer.c: a circle, or a square, in the top quarter).
	shaderforname("wosrl_dot", "{\nprogram defaultsprite\nnomipmaps\nsurfaceparm nodlight\n{\nclampmap classicparticle\nrgbgen vertex\nalphagen vertex\nblendfunc blend\n}\n}\n");
	shaderforname("wosrl_square", "{\nprogram defaultsprite\nnomipmaps\nsurfaceparm nodlight\n{\nclampmap classicparticle_square\nrgbgen vertex\nalphagen vertex\nblendfunc blend\n}\n}\n");
	RL_PartSet("wosrl_q1", "wosrl_dot");
	RL_PartSet("wosrl_qr", "wosrl_square");
	rl_fx_trail = particleeffectnum("wosrl_q1trail");
	rl_fx_boom = particleeffectnum("wosrl_q1boom");
	rl_fx_trailqr = particleeffectnum("wosrl_qrtrail");
	rl_fx_boomqr = particleeffectnum("wosrl_qrboom");
};

// A map load's particle reset can drop them (cl_emit.qc's essay): define them again.
void() RL_WorldLoaded = { rl_pfx = FALSE; };

// The look to draw: the asked one when its game is mounted, else any mounted one, -1 none.
float() RL_Style =
{
	local float want, have;
	want = cvar("cl_rocket_style");
	have = cvar("fs_rocket_assets");
	if (have <= 0) return -1;
	if (want == RL_STYLE_QR && (have & 2)) return RL_STYLE_QR;
	if (want == RL_STYLE_TF && (have & 4)) return RL_STYLE_TF;
	if (have & 1) return RL_STYLE_Q1;
	if (have & 2) return RL_STYLE_QR;
	return RL_STYLE_TF;
};

// Ask the engine for the files once a rocket is in play (no-op on an engine without the command).
void() RL_Mount =
{
	if (!cvar_type("fs_rocket_assets") || cvar("fs_rocket_assets") != 0 || cltime < rl_mountnext) return;
	rl_mountnext = cltime + 5;
	localcmd("fs_rocket_mount\n");
};

string(float st) RL_ViewModel =
{
	if (st == RL_STYLE_QR) return "models/wos_quake/rl_v_rock2.md5";
	if (st == RL_STYLE_Q1) return "progs/wos_rl/q1/v_rock2.mdl";
	return "";
};
string(float st) RL_MissileModel =
{
	if (st == RL_STYLE_QR) return "models/wos_quake/rl_missile.md5";
	if (st == RL_STYLE_Q1) return "progs/wos_rl/q1/missile.mdl";
	return "";
};
string(float st) RL_Sprite = { return (st == RL_STYLE_QR) ? "progs/wos_rl/qr/s_explod.spr" : "progs/wos_rl/q1/s_explod.spr"; };
string(float st) RL_FireSound = { return (st == RL_STYLE_QR) ? "wos_rl/qr/sgun1.wav" : "wos_rl/q1/sgun1.wav"; };
string(float st) RL_BoomSound = { return (st == RL_STYLE_QR) ? "wos_rl/qr/r_exp3.wav" : "wos_rl/q1/r_exp3.wav"; };

// Whether this client's own blast moves it (sv_rocket.qc SV_RocketMoves, from what the stats carry).
float() RL_SelfMoves =
{
	if (getstatf(STAT_FS_MOVETYPE) != MOVETYPE_WALK || getstatf(STAT_FS_SPEC) || isdemo()) return FALSE;
	return !FS_RunProtected(getstatf(STAT_FS_TIMERSTATE), getstatf(STAT_FS_TIMERFLAGS));
};

// The msec of the commands from a back to b - 1, or -1 when the ring no longer holds one of them.
float(float a, float b) RL_Span =
{
	local float s, k, h;
	s = 0;
	if (b - a > RL_RING - 64) return -1;
	for (k = a; k < b; k += 1)
	{
		h = k & (RL_RING - 1);
		if (rl_hseq[h] != k) return -1;
		s += rl_hms[h];
	}
	return s;
};

// An own rocket's age at the start of command seq, cached so a replay walks only the commands between.
float(entity r, float seq) RL_Age =
{
	local float d;
	if (seq <= r.rl_fseq) return 0;
	if (r.rl_cseq > seq && r.rl_cseq - seq < 256)
	{	// a replay that starts again behind the cache
		d = RL_Span(seq, r.rl_cseq);
		if (d >= 0) { r.rl_cage -= d; r.rl_cseq = seq; return r.rl_cage; }
	}
	if (r.rl_cseq < r.rl_fseq || r.rl_cseq > seq) { r.rl_cseq = r.rl_fseq; r.rl_cage = 0; }
	d = RL_Span(r.rl_cseq, seq);
	if (d < 0) { r.rl_cseq = r.rl_fseq; r.rl_cage = 0; return -1; }
	r.rl_cage += d;
	r.rl_cseq = seq;
	return r.rl_cage;
};

// ms of commands since the last fire at or before seq - 1 (RK_REFIRE once it is that old).
float(float seq) RL_Since =
{
	local float s, k, h;
	s = 0;
	for (k = seq - 1; k > seq - RL_RING + 64; k -= 1)
	{
		h = k & (RL_RING - 1);
		if (rl_hseq[h] != k) return RK_REFIRE;
		s += rl_hms[h];                 // the fire command's own msec counts (SV_RocketCommand)
		if (rl_hfire[h] || s >= RK_REFIRE) return s;
	}
	return RK_REFIRE;
};

entity(float fseq) RL_Own =
{
	local entity r;
	for (r = find(world, classname, "rl_own"); r; r = find(r, classname, "rl_own"))
		if (r.rl_fseq == fseq) return r;
	return world;
};

void(vector start, vector dir) RL_FireFX;

// The flight to the world from a body at org and the command's angles (sv_rocket.qc SV_RocketFire).
void(entity r, vector org, vector ang) RL_Aim =
{
	local vector eye;
	eye = org + [0, 0, getstatf(STAT_VIEWHEIGHT)];
	r.rl_start = RK_Start(eye, ang);
	r.rl_dir = v_forward;
	if (!rl_tracer) { rl_tracer = spawn(); rl_tracer.hitcontentsmaski = RK_MASK; }
	other = world;              // the world alone: client-side brush entities can be solid where the server's are not
	traceline(r.rl_start, r.rl_start + r.rl_dir * RK_LIFE, MOVE_OTHERONLY, rl_tracer);
	r.rl_len = trace_fraction * RK_LIFE;
	r.rl_sky = (trace_fraction >= 1) ? -1 : Decal_TraceSky();
	if (cvar("developer") >= 3) print(sprintf("rocket: aim hit %v ent %g (%s) surface '%s' solid %g\n", trace_endpos, num_for_edict(trace_ent), trace_ent.classname, trace_surfacename, trace_ent.solid));
};

// CSQC_PredictPlayerPreMove (cl_warpop.qc), every replay of every unacknowledged command: the fires
// as sv_rocket.qc picks them, and an own blast's push on the command the server gives it.
void(float seq, float seconds, float offset) RL_PreMove =
{
	local float h, fire, age, prev;
	local vector oa, om, kb, feet, boom;
	local float ob, ot, oi;
	local entity r;
	if (offset != 0 || !rl_hseq) return;
	if (seq < rl_decided - 4096) rl_decided = seq - 1;     // a new connection numbers its commands from 0
	h = seq & (RL_RING - 1);
	if (seq < clientcommandframe)
	{	// the command as it was sent, kept until the ring wraps
		oa = input_angles; om = input_movevalues; ob = input_buttons; ot = input_timelength; oi = input_impulse;
		if (getinputstate(seq))
		{
			rl_hseq[h] = seq;
			rl_hms[h] = rint(input_timelength * 1000);
			rl_hb0[h] = input_buttons & 1;
			rl_hang[h] = input_angles;
			if (seq > rl_decided) rl_hfire[h] = 0;
		}
		input_angles = oa; input_movevalues = om; input_buttons = ob; input_timelength = ot; input_impulse = oi;
	}
	if (rl_hseq[h] != seq) return;
	if (seq > rl_decided && seq < clientcommandframe)
	{
		rl_decided = seq;
		fire = (getstatf(STAT_ACTIVEWEAPON) == FS_WEAPON_ROCKET && rl_hb0[h] && RL_Since(seq) >= RK_REFIRE && !Spec_Active() &&
		        (getstatf(STAT_FS_MOVETYPE) == MOVETYPE_WALK || getstatf(STAT_FS_MOVETYPE) == MOVETYPE_NOCLIP));
		if (fire)
		{
			rl_hfire[h] = 1;
			r = spawn();
			r.classname = "rl_own";
			r.rl_kind = 1;
			r.rl_fseq = seq;
			r.rl_t0 = cltime;
			r.rl_state = RK_FLY;
			RL_Aim(r, predinput_origin, rl_hang[h]);
			r.rl_last = r.rl_start;
			r.rl_cseq = seq; r.rl_cage = 0;
			RL_FireFX(r.rl_start, r.rl_dir);
			if (cvar("developer") >= 2) print(sprintf("rocket: predicted fire cmd %g len %.1f from %v eye %g\n", seq, r.rl_len, r.rl_start, getstatf(STAT_VIEWHEIGHT)));
		}
	}
	for (r = find(world, classname, "rl_own"); r; r = find(r, classname, "rl_own"))
	{
		if (r.rl_fseq == seq) { if (!r.rl_conf) RL_Aim(r, predinput_origin, rl_hang[h]); r.rl_cseq = seq; r.rl_cage = 0; continue; }
		if (r.rl_fseq > seq || r.rl_sky || !cvar("cl_rocket_predict")) continue;
		if (r.rl_mate) if (r.rl_mate.rl_state != RK_FLY) if (r.rl_mate.rl_bflags & RK_BOOM_DIRECT) continue;    // it met a body first
		age = RL_Age(r, seq);
		if (age < r.rl_len) continue;
		prev = rl_hms[(seq - 1) & (RL_RING - 1)];
		if (age - prev >= r.rl_len) continue;          // its blast was an earlier command
		if (!RL_SelfMoves()) continue;
		feet = predinput_origin + [0, 0, tg_pmins_z];
		boom = r.rl_start + r.rl_dir * r.rl_len;     // the damage at the touch; only the drawing is 8 back
		other = world;
		if (!RK_Sees(boom, feet, world, MOVE_OTHERONLY)) continue;
		kb = RK_Knock(boom, feet, TRUE);
		if (kb == '0 0 0') continue;
		predinput_apply = predinput_apply | WOP_BODY;
		predinput_velocity = predinput_velocity + kb;
		if (kb_z > 0) { other = world; tracebox(predinput_origin, tg_pmins, tg_pmaxs, predinput_origin - '0 0 2', MOVE_OTHERONLY, world); }
		if (kb_z > 0 && (predinput_onground || (trace_fraction < 1 && trace_plane_normal_z >= PM_STANDABLE)))
		{	// sv_rocket.qc SV_RocketKick's lift
			predinput_onground = 0;
			predinput_origin = predinput_origin + '0 0 1';
		}
		PE_Note(sprintf("rocket blast on command %g: %v", seq, kb));
		if (cvar("developer") >= 2) print(sprintf("rocket: predicted blast cmd %g push %v\n", seq, kb));
	}
};

// ---- presentation ----------------------------------------------------------------------------------

// EF_MUZZLEFLASH: a light 16 up and 18 forward of a Quake origin (the rocket's start + 10), 200 + rand&31, 0.1 s.
void(vector pos) RL_Flash =
{
	local entity f;
	f = spawn();
	f.classname = "rl_flash";
	f.rl_kind = 4;
	f.rl_boom = pos;
	f.rl_t0 = cltime;
	f.rl_len = 200 + random() * 31;
};

void(vector start, vector dir) RL_FireFX =
{
	local float st;
	st = RL_Style();
	rl_fireat = cltime;
	rl_unechoed += 1;
	rl_unechoedat = cltime;
	RL_Flash(start + dir * 10);
	if (st < 0) return;
	if (cvar("cl_weapon_sfx") > 0) pointsound(start, RL_FireSound(st), bound(0, cvar("cl_weapon_sfx"), 1), ATTN_NORM);
};

// A blast: the particles and sound once, then the sprite and light while it lasts (RL_Draw3D).
void(vector pos, float st, float flags) RL_Boom =
{
	local entity b;
	if (st < 0) return;
	RL_Particles();
	b = spawn();
	b.classname = "rl_boom";
	b.rl_kind = 3;
	b.rl_boom = pos;
	b.rl_t0 = cltime;
	b.rl_style0 = st;
	if (st == RL_STYLE_QR) pointparticles(rl_fx_boomqr, pos, '0 0 0', 1);
	else pointparticles(rl_fx_boom, pos, '0 0 0', 1);
	pointsound(pos, RL_BoomSound(st), 1, ATTN_NORM);
};

void(entity r, vector pos, float st) RL_DrawMissile =
{
	if (st < 0) return;
	RL_Particles();
	if (!rl_mis) rl_mis = spawn();
	setmodel(rl_mis, RL_MissileModel(st));
	rl_mis.origin = pos;
	rl_mis.angles = vectoangles(r.rl_dir);
	rl_mis.frame = rl_mis.frame2 = 0;
	rl_mis.lerpfrac = 0;
	rl_mis.frame1time = rl_mis.frame2time = 0;
	rl_mis.renderflags = 0;
	rl_mis.effects = 0;
	rl_mis.alpha = 1;
	rl_mis.scale = 1;
	if (rl_mis.modelindex) addentity(rl_mis);
	if (vlen(pos - r.rl_last) > 0)
		trailparticles(st == RL_STYLE_QR ? rl_fx_trailqr : rl_fx_trail, r, r.rl_last, pos);
	r.rl_last = pos;
	// EF_ROCKET's light, FTE's r_rocketlight_colour; the remaster's lights cast shadows.
	dynamiclight_add(pos, 200, '2 1 0.25', 0, "", st == RL_STYLE_QR ? 0 : PFLAGS_NOSHADOW);
};

void() RL_Draw3D =
{
	local entity r, nx;
	local float st, age, t, myslot;
	local vector pos;
	st = RL_Style();
	myslot = player_localnum + 1;
	for (r = findfloat(world, rl_kind, 1); r; r = nx)
	{	// own predicted rockets, on this client's clock from the press
		nx = findfloat(r, rl_kind, 1);
		if (r.rl_done) { if (cltime - r.rl_t0 > 6) remove(r); continue; }
		if (!r.rl_conf && r.rl_fseq <= servercommandframe && cltime - r.rl_t0 > 0.4 + 2 * stof(getplayerkeyvalue(player_localnum, "ping")) / 1000)
		{	// the server fired none on that command: take it back
			rl_hfire[r.rl_fseq & (RL_RING - 1)] = 0;
			r.rl_done = TRUE;
			continue;
		}
		age = (cltime - r.rl_t0) * RK_SPEED;
		if (age >= r.rl_len)
		{
			r.rl_done = TRUE;
			if (!r.rl_sky) if (!(r.rl_mate && r.rl_mate.rl_state == RK_BOOM && (r.rl_mate.rl_bflags & RK_BOOM_DIRECT)))
				RL_Boom(r.rl_start + r.rl_dir * (r.rl_len - 8), st, 0);
			continue;
		}
		if (r.rl_mate) if (r.rl_mate.rl_state == RK_BOOM) if (r.rl_mate.rl_bflags & RK_BOOM_DIRECT)
		{	// it met a body on the server first
			r.rl_done = TRUE;
			RL_Boom(r.rl_mate.rl_boom, st, RK_BOOM_DIRECT);
			continue;
		}
		RL_DrawMissile(r, r.rl_start + r.rl_dir * age, st);
	}
	for (r = findfloat(world, rl_kind, 2); r; r = findfloat(r, rl_kind, 2))
	{	// everyone else's, from the server
		if (r.rl_slot == myslot && r.rl_mate) continue;
		if (r.rl_state != RK_FLY) continue;
		age = (r.rl_netage + (time - r.rl_netat)) * RK_SPEED;
		pos = r.rl_start + r.rl_dir * min(age, r.rl_len);
		if (age < r.rl_len) RL_DrawMissile(r, pos, st);
	}
	for (r = findfloat(world, rl_kind, 3); r; r = nx)
	{	// blasts: BecomeExplosion's s_explod.spr at 10 frames a second, TE_EXPLOSION's light 350 - 300 t for 0.5 s
		nx = findfloat(r, rl_kind, 3);
		t = cltime - r.rl_t0;
		if (r.rl_net) t = r.rl_net;             // RL_Demo's held moment
		if (t > 0.6 || t < 0) { remove(r); continue; }
		if (!rl_spr) rl_spr = spawn();
		setmodel(rl_spr, RL_Sprite(r.rl_style0));
		rl_spr.origin = r.rl_boom;
		rl_spr.angles = '0 0 0';
		rl_spr.frame = floor(t * 10);
		rl_spr.frame2 = rl_spr.frame;
		rl_spr.lerpfrac = 0;
		rl_spr.renderflags = 0;
		rl_spr.alpha = 1;
		rl_spr.scale = 1;
		if (rl_spr.modelindex) addentity(rl_spr);
		if (t < 0.5)
			dynamiclight_add(r.rl_boom, 350 - 300 * t, [max(0, 4 - 0.784 * t), max(0, 2 - 0.92 * t), max(0, 0.5 - 0.48 * t)], 0, "",
			                 r.rl_style0 == RL_STYLE_QR ? 0 : PFLAGS_NOSHADOW);
	}
	for (r = findfloat(world, rl_kind, 5); r; r = findfloat(r, rl_kind, 5))
		RL_DrawMissile(r, r.rl_start, st);
	for (r = findfloat(world, rl_kind, 4); r; r = nx)
	{
		nx = findfloat(r, rl_kind, 4);
		if (cltime - r.rl_t0 > 0.1 || cltime < r.rl_t0) { remove(r); continue; }
		dynamiclight_add(r.rl_boom, r.rl_len, '1 1 1', 0, "", PFLAGS_NOSHADOW);
	}
};

// ENTWIRE_ROCKET (sv_rocket.qc SV_RocketSend), from cl_body.qc's CSQC_Ent_Update.
void() RL_Net =
{
	local float st, was, myslot;
	local entity o;
	was = self.rl_state;
	self.classname = "rl_net";
	self.rl_kind = 2;
	self.rl_state = readbyte();
	self.rl_slot = readbyte();
	self.rl_fseq = readlong();
	self.rl_start_x = readfloat(); self.rl_start_y = readfloat(); self.rl_start_z = readfloat();
	self.rl_dir_x = readfloat(); self.rl_dir_y = readfloat(); self.rl_dir_z = readfloat();
	self.rl_len = readfloat();
	self.rl_netage = readfloat();
	self.rl_netat = time;
	if (self.rl_state == RK_BOOM)
	{
		self.rl_boom_x = readfloat(); self.rl_boom_y = readfloat(); self.rl_boom_z = readfloat();
		self.rl_bflags = readbyte();
		self.rl_bt = readfloat();
	}
	st = RL_Style();
	RL_Mount();
	myslot = player_localnum + 1;
	if (self.rl_slot == myslot && !isdemo())
	{
		o = RL_Own(self.rl_fseq);
		if (!o)
		{	// a fire this client did not predict: adopt it, drawn from where it is now
			rl_hfire[self.rl_fseq & (RL_RING - 1)] = (rl_hseq[self.rl_fseq & (RL_RING - 1)] == self.rl_fseq);
			o = spawn();
			o.classname = "rl_own";
			o.rl_kind = 1;
			o.rl_fseq = self.rl_fseq;
			o.rl_start = self.rl_start; o.rl_dir = self.rl_dir; o.rl_len = self.rl_len;
			o.rl_t0 = cltime - self.rl_netage;
			o.rl_last = o.rl_start + o.rl_dir * min(self.rl_netage * RK_SPEED, o.rl_len);
			o.rl_sky = (self.rl_state == RK_GONE);
			o.rl_cseq = o.rl_fseq;
			if (cltime - rl_unechoedat > 0.5 || rl_unechoed <= 0) RL_FireFX(o.rl_start, o.rl_dir);
		}
		o.rl_conf = TRUE;
		o.rl_start = self.rl_start; o.rl_dir = self.rl_dir; o.rl_len = self.rl_len;    // the server's flight from now on
		o.rl_mate = self;
		self.rl_mate = o;
		if (self.rl_state == RK_GONE) o.rl_sky = TRUE;
		return;
	}
	if (!was && self.rl_state == RK_FLY && self.rl_netage < 0.3)
	{
		RL_Flash(self.rl_start + self.rl_dir * 10);
		if (st >= 0 && cvar("cl_weapon_sfx") > 0) pointsound(self.rl_start, RL_FireSound(st), bound(0, cvar("cl_weapon_sfx"), 1), ATTN_NORM);
	}
	if (was != RK_BOOM && self.rl_state == RK_BOOM && self.rl_bt < 0.3)
		RL_Boom(self.rl_boom, st, self.rl_bflags);
};

void() RL_NetRemove =
{
	if (self.rl_mate) self.rl_mate.rl_mate = world;
	self.rl_mate = world;
	self.rl_kind = 0;
};

// The first-person launcher (cl_weapon.qc WP_Frame, after its own hide rules). Quake's frames:
// player_rocket1..6 put weaponframe 1..6 on 0.1 s each from the shot, then 0.
void(float seq) RL_ViewFrame =
{
	local float st, t, f, cyc, bob, sp, lerp;
	local string mdl;
	st = RL_Style();
	RL_Mount();
	if (seq != rl_lastevent)
	{	// the server's shot: the echo of a predicted one, else one to show now (watching someone, or not predicted)
		rl_lastevent = seq;
		if (rl_unechoed > 0 && cltime - rl_unechoedat < 1.5) rl_unechoed -= 1;
		else { rl_unechoed = 0; rl_fireat = cltime; if (VM_IsMirroring() && st >= 0) pointsound(getproperty(VF_ORIGIN), RL_FireSound(st), bound(0, cvar("cl_weapon_sfx"), 1), ATTN_NORM); }
	}
	if (st < 0) return;
	mdl = RL_ViewModel(st);
	if (mdl == "") return;
	if (!rl_vm) rl_vm = spawn();
	if (strcmp(mdl, rl_vmodel))
	{
		if (strcmp(rl_vmodel, "")) strunzone(rl_vmodel);
		rl_vmodel = strzone(mdl);
		precache_sound(RL_FireSound(st));
		precache_sound(RL_BoomSound(st));
	}
	setmodel(rl_vm, rl_vmodel);
	if (!rl_vm.modelindex) return;
	t = cltime - rl_fireat;
	lerp = (cvar("r_lerpmodels") != 0);
	f = (t >= 0 && t < 0.6) ? 1 + t * 10 : 0;
	if (st == RL_STYLE_QR)
	{	// one md5anim of the same 7 poses at its 24 fps
		rl_vm.frame = rl_vm.frame2 = 0;
		rl_vm.lerpfrac = 0;
		rl_vm.frame1time = rl_vm.frame2time = (lerp ? min(f, 6) : floor(f)) / 24;
	}
	else
	{
		rl_vm.frame = floor(f);
		rl_vm.frame2 = (f >= 2) ? floor(f) - 1 : 0;
		rl_vm.lerpfrac = (lerp && f >= 1) ? 1 - (f - floor(f)) : 0;
		if (f < 1) rl_vm.frame2 = 0;
		rl_vm.frame1time = rl_vm.frame2time = 0;
	}
	// V_CalcBob (cl_bob 0.02, cl_bobcycle 0.6, cl_bobup 0.5), scaled by cl_viewweapon_bob (0.2 is Quake's),
	// and V_CalcRefdef's gun: forward bob * 0.4, up bob, and 2 up for viewsize 100.
	cyc = cltime - floor(cltime / 0.6) * 0.6;
	cyc = cyc / 0.6;
	if (cyc < 0.5) cyc = M_PI * cyc / 0.5;
	else cyc = M_PI + M_PI * (cyc - 0.5) / 0.5;
	sp = vlen([pmove_vel_x, pmove_vel_y, 0]);
	bob = sp * 0.02;
	bob = bob * 0.3 + bob * 0.7 * sin(cyc);
	bob = bound(-7, bob, 4) * bound(0, VM_Cvar("cl_viewweapon_bob"), 1) / 0.2;
	rl_vm.origin = [bob * 0.4, 0, bob + 2];
	rl_vm.angles = '0 0 0';
	rl_vm.effects = WP_EF_NOGUNBOB;
	rl_vm.renderflags = RF_VIEWMODEL | RF_DEPTHHACK | RF_NOSHADOW;
	rl_vm.alpha = 1;
	rl_vm.scale = 1;
	rl_vm.colormod = '1 1 1';
	if (vm_capfov) setproperty(VM_FOVPROPERTY, cvar("fov"));     // Quake draws its gun at the world's fov
	wp_kick = (t >= 0 && t < 0.2) ? -2 + 10 * t : 0;   // W_FireRocket's punchangle_x -2, back at 10 degrees a second
	if (cvar("r_drawviewmodel") > 0) addentity(rl_vm);
};

// Tests and screenshots (developer 1): `rl_demo missile|boom|clear` holds a rocket or a blast 64-96 units ahead.
void(string what) RL_Demo =
{
	local entity r, nx;
	local vector eye;
	for (r = findfloat(world, rl_kind, 5); r; r = nx) { nx = findfloat(r, rl_kind, 5); remove(r); }
	for (r = findfloat(world, rl_kind, 3); r; r = findfloat(r, rl_kind, 3)) r.rl_net = 0;
	if (what == "clear") return;
	if (what == "look") { setproperty(VF_CL_VIEWANGLES, [stof(argv(2)), stof(argv(3)), 0]); return; }
	eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	if (what == "missile")
	{
		r = spawn();
		r.classname = "rl_demo";
		r.rl_kind = 5;
		r.rl_dir = v_forward;
		r.rl_start = r.rl_last = eye + v_forward * 64;
		return;
	}
	RL_Boom(eye + v_forward * 96, RL_Style(), 0);
	r = findfloat(world, rl_kind, 3);
	while (r) { if (r.rl_t0 == cltime) r.rl_net = stof(argv(2)) > 0 ? stof(argv(2)) : 0.12; r = findfloat(r, rl_kind, 3); }
};

float() RL_Command =
{
	local string c;
	c = argv(0);
	if (c == "rl_demo") { if (cvar("developer")) RL_Demo(argv(1)); return TRUE; }
	if (c != "rocket" && c != "rl") return FALSE;
	if (argv(1) != "") return TRUE;
	cvar_set("cl_viewweapon", "1");
	localcmd("cmd weapon 7\n");
	RL_Mount();
	return TRUE;
};

// The TAB asset note's question: which of the looks this client can draw (cl_assetnote.qc).
string() RL_MissingNote =
{
	if (getstatf(STAT_ACTIVEWEAPON) != FS_WEAPON_ROCKET) return "";
	if (!cvar_type("fs_rocket_assets")) return "Rocket launcher: this client cannot mount it -- update the game";
	if (cvar("fs_rocket_assets") < 0) return "Rocket launcher: install Quake on Steam (the original or the remaster)";
	if (cvar("cl_rocket_style") == RL_STYLE_QR && cvar("fs_rocket_assets") > 0 && !((float)((int)cvar("fs_rocket_assets") & 2i)))
		return "Rocket launcher: the Quake remaster is not installed; showing Quake";
	return "";
};
