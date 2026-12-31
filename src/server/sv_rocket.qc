// The rocket launcher (sh_rocket.qc's numbers); before sv_player.qc, which calls it from PreThink and the weapon command.
// A rocket flies on its shooter's command clock (SV_RocketCommand, PlayerPreThink): it fires on the
// first command with attack down RK_REFIRE ms of commands after the last, and a world blast lands on
// the first command whose summed msec reaches the flight's length -- the same commands the client's
// prediction of its own blast picks (cl_rocket.qc RL_PreMove). A body in its path ends it early.
.entity rk_owner;
.vector rk_start, rk_dir, rk_hit, rk_boom;
.float rk_len, rk_age, rk_state, rk_fseq, rk_t0, rk_last, rk_sky, rk_bflags, rk_bt;
.float rk_since;                        // the player's ms of commands since the last fire (RK_REFIRE)
.float rk_n;                            // their rockets in the air
.vector rk_kick;                        // blast pushes waiting for the body's next command (SV_RocketKick)
.int rk_skip;                           // the slots whose bodies held its start: bodies overlap here, not in Quake
string trace_surfacename;               // filled by the engine once declared (pr_cmds.c PF_traceline)
float rk_live;
float rk_tfmap;                         // P2916: a rocket jump map (sh_rocket.qc RK_KnockTF); SV_RocketMap
.float rk_told;
void(entity t, entity att, float dmg) SV_EntityDamage;
float(entity p) SV_AdminStickAllowed;    // sv_player.qc, which follows
entity rk_tracer;                       // the passedict that carries RK_MASK into a traceline

// A blast moves no body in a timed run that counts (FS_RunProtected, the bat's rule, P2622), the shooter
// included, and none held, noclipping or in a TAS session. Lex: practice mode's rules, not in an actual run.
float(entity p) SV_RocketMoves =
{
	if (strcmp(p.classname, "player") || !p.run_inserver || p.movetype != MOVETYPE_WALK) return FALSE;
	if (p.run_pmhold || p.tq_hold || p.btl_hold || p.run_tas_paused || p.run_tas_used) return FALSE;
	if (rk_tfmap) return TRUE;          // only their own blast gets here (SV_RocketBoom); a run it helps is practice
	return !FS_RunProtected(p.run_t_state, p.run_t_flags);
};

// P2923 (Lex: "give every player the rocket item"): everybody has it, linked or not, on a lobby or a local game.
// sv_rocket_open 0 is the operator's way back to the gift: on a lobby the account's item 21 (sv_inventory.qc's
// lease) or sv_adminstick_account's key, elsewhere the host. Never in Battle/Bomb Surf.
float() SV_RocketOpen =
{
	registercvar("sv_rocket_open", "1");        // at the read, as sv_main.qc's
	return cvar("sv_rocket_open") != 0;
};
float(entity p) SV_RocketOwned =
{
	if (btl_on) return FALSE;
	if (SV_RocketOpen()) return TRUE;
	if (rk_tfmap) return TRUE;          // P2916: the map can't be played without one
	if (SV_AdminStickAllowed(p)) return TRUE;
	if (!Lobby_Active()) return FALSE;
	return (p.acct_state == ACCT_LINKED && p.social_here && p.inv_rocket_until > time);
};

float(entity to, float flags) SV_RocketSend =
{
	WriteByte(MSG_ENTITY, ENTWIRE_TYPED);
	WriteByte(MSG_ENTITY, ENTWIRE_ROCKET);
	WriteByte(MSG_ENTITY, self.rk_state);
	WriteByte(MSG_ENTITY, self.rk_owner ? num_for_edict(self.rk_owner) : 0);
	WriteLong(MSG_ENTITY, self.rk_fseq);
	WriteFloat(MSG_ENTITY, self.rk_start_x); WriteFloat(MSG_ENTITY, self.rk_start_y); WriteFloat(MSG_ENTITY, self.rk_start_z);
	WriteFloat(MSG_ENTITY, self.rk_dir_x); WriteFloat(MSG_ENTITY, self.rk_dir_y); WriteFloat(MSG_ENTITY, self.rk_dir_z);
	WriteFloat(MSG_ENTITY, self.rk_len);
	WriteFloat(MSG_ENTITY, time - self.rk_t0);       // its age as this frame sends it
	if (self.rk_state == RK_BOOM)
	{
		WriteFloat(MSG_ENTITY, self.rk_boom_x); WriteFloat(MSG_ENTITY, self.rk_boom_y); WriteFloat(MSG_ENTITY, self.rk_boom_z);
		WriteByte(MSG_ENTITY, self.rk_bflags);
		WriteFloat(MSG_ENTITY, time - self.rk_bt);
	}
	return TRUE;
};

float() SV_RocketSky =
{
	if (trace_fraction >= 1) return FALSE;
	if (trace_surfaceflags & 4i) return TRUE;
	if (!strncasecmp(trace_surfacename, "sky", 3) || strstrofs(strtolower(trace_surfacename), "toolsskybox", 0) >= 0) return TRUE;
	return (pointcontents(trace_endpos + trace_plane_normal * -2) == CONTENT_SKY);
};

void(entity r) SV_RocketFree =
{
	if (r.rk_state == RK_FLY && r.rk_owner) r.rk_owner.rk_n = max(0, r.rk_owner.rk_n - 1);
	r.rk_state = 0;
	remove(r);
};

// A blast's push lands at the start of the body's next command (SV_RocketKick): the shooter's own on the
// command of the blast, where the client predicts it (cl_rocket.qc RL_PreMove), and never inside a move.
void(entity p, vector v) SV_RocketMove =
{
	if (v == '0 0 0') return;
	p.rk_kick = p.rk_kick + v;
	if (cvar("developer") >= 2) print(sprintf("rocket: %s pushed %v (%.1f u/s)\n", p.netname, v, vlen(v)));
};

// PlayerPreThink's first piece: the pushes waiting for this body, if it may still be moved.
void(entity p) SV_RocketKick =
{
	local vector v;
	v = p.rk_kick;
	p.rk_kick = '0 0 0';
	if (v == '0 0 0') return;
	if (cvar("developer") >= 2) print(sprintf("rocket: %s kick %v on cmd %g at %v vel %v\n", p.netname, v, input_cmd_sequence_hi * 65536 + input_cmd_sequence_lo, p.origin, p.velocity));
	if (!SV_RocketMoves(p)) return;
	p.velocity = p.velocity + v;
	// As trigger_push_touch: an upward push off the ground leaves it, a unit up, or the mover re-grounds it
	// on the same command and Source movement drops the vertical speed (cl_rocket.qc RL_PreMove mirrors it).
	// Ground by a 2-unit probe too: FL_ONGROUND read 0 here on a standing body (seen on a dedicated
	// server, where a command's first piece is a sub-tick remainder).
	if (v_z > 0) tracebox(p.origin, p.mins, p.maxs, p.origin - '0 0 2', MOVE_NOMONSTERS, p);
	if (v_z > 0 && ((p.flags & FL_ONGROUND) || (trace_fraction < 1 && trace_plane_normal_z >= PM_STANDABLE)))
	{
		p.flags = p.flags - (p.flags & FL_ONGROUND);
		p.run_pushlift = TRUE;
		setorigin(p, p.origin + '0 0 1');
		SV_RecWarp(p, "lift");
	}
	// A position the body did not earn under its own power, as setpos: a start taken off it is practice
	// until a rest or `!r` (P1643), and a practice run says so.
	SV_TimerPractice(p);
	p.run_t_placed = TRUE;
};

// P2916: worldspawn. The client reads the same key (cl_rocket.qc RL_TFMap).
void() SV_RocketMap =
{
	rk_tfmap = (RK_TFMapName(mapname) && !cvar("halflifebsp"));
	forceinfokey(world, RK_TFKEY, rk_tfmap ? "1" : "");
};

// Once a visit, as they first stand on the map.
void(entity p) SV_RocketTell =
{
	if (!rk_tfmap || p.rk_told || btl_on) return;
	p.rk_told = TRUE;
	sprint(p, PRINT_HIGH, "^3Rocket jump map:^7 say ^5/rocket^7 to take out the launcher. Jump, duck and fire at your feet.\n");
};

float(entity p) SV_RocketGround =
{	// SV_RocketKick's test
	if (p.flags & FL_ONGROUND) return TRUE;
	tracebox(p.origin, p.mins, p.maxs, p.origin - '0 0 2', MOVE_NOMONSTERS, p);
	return (trace_fraction < 1 && trace_plane_normal_z >= PM_STANDABLE);
};

// TF2's blast reaches everything that takes damage near it, so its maps have doors that open when a button is shot.
void(vector pos, entity o) SV_RocketButtons =
{
	local entity b, nx;
	local vector n;
	for (b = nextent(world); b; b = nx)
	{
		nx = nextent(b);
		if (b.vbsp_mv_kind != MVK_BUTTON) continue;
		if (!(b.spawnflags & SF_BUTTON_DAMAGE) && !b.health) continue;
		n = [bound(b.absmin_x, pos_x, b.absmax_x), bound(b.absmin_y, pos_y, b.absmax_y), bound(b.absmin_z, pos_z, b.absmax_z)];
		if (vlen(pos - n) > RK_TFRADIUS) continue;
		traceline(pos, n, MOVE_NOMONSTERS, world);
		if (trace_fraction < 1) if (trace_ent != b) if (vlen(trace_endpos - n) > 2) continue;
		if (cvar("developer") >= 2) print(sprintf("rocket: blast at %v presses button %s\n", pos, b.targetname));
		SV_EntityDamage(b, o, RK_TFDAMAGE);
	}
};

void(entity r, vector pos, entity direct) SV_RocketBoom =
{
	local entity p, o;
	local float i, d;
	local vector feet, v;

	o = r.rk_owner;
	if (r.rk_state == RK_FLY && o) o.rk_n = max(0, o.rk_n - 1);
	// T_MissileTouch's T_RadiusDamage(self, self.owner, 120, other): the body it hit is left out.
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (p == direct || !SV_RocketMoves(p)) continue;
		if (rk_tfmap && p != o) continue;
		feet = p.origin + [0, 0, p.mins_z];
		d = vlen(pos - (feet + [0, 0, RK_FEET_MID]));
		if (d >= RK_DAMAGE * 2) continue;
		if (!RK_Sees(pos, feet, world, MOVE_NOMONSTERS)) continue;
		if (rk_tfmap) v = RK_KnockTF(pos, feet, (p.maxs_z - p.mins_z) < 60, SV_RocketGround(p));
		else v = RK_Knock(pos, feet, p == o, (p.maxs_z - p.mins_z) < 60);
		SV_RocketMove(p, v);
	}
	if (rk_tfmap && o) SV_RocketButtons(pos, o);
	if (direct && !rk_tfmap)
	if (SV_RocketMoves(direct))
	{	// T_Damage(other, self, self.owner, 100 + random()*20): dir from the rocket to the body's origin
		feet = direct.origin + [0, 0, direct.mins_z];
		v = normalize(feet + [0, 0, RK_FEET_ORG] - pos) * (RK_DIRECT + random() * 20) * RK_KNOCK;
		SV_RocketMove(direct, v);
	}
	r.rk_state = RK_BOOM;
	r.rk_boom = pos - r.rk_dir * 8;     // T_MissileTouch draws it 8 back along the flight, after the damage
	r.rk_bt = time;
	r.rk_bflags = direct ? RK_BOOM_DIRECT : 0;
	r.rk_last = time;
	r.SendFlags = 1;
	if (cvar("developer") >= 2) print(sprintf("rocket: boom at %v cmd %g age %g%s\n", pos, r.rk_fseq, r.rk_age, direct ? " direct" : ""));
};

entity(entity p, float seq) SV_RocketFire =
{
	local entity r, e;
	local vector eye;
	r = spawn();
	r.classname = "wos_rocket";
	r.rk_owner = p;
	r.rk_fseq = seq;
	eye = p.origin + p.view_ofs;
	r.rk_start = RK_Start(eye, p.v_angle);
	r.rk_dir = v_forward;
	// The flight to the world, once: the rocket flies straight at RK_SPEED (MOVETYPE_FLYMISSILE, size 0).
	if (!rk_tracer) { rk_tracer = spawn(); rk_tracer.classname = "wos_rktracer"; rk_tracer.hitcontentsmaski = RK_MASK; }
	traceline(r.rk_start, r.rk_start + r.rk_dir * RK_LIFE, MOVE_NOMONSTERS, rk_tracer);
	r.rk_len = trace_fraction * RK_LIFE;
	r.rk_hit = trace_endpos;
	r.rk_sky = (trace_fraction >= 1) ? -1 : SV_RocketSky();   // -1: nothing in reach, it times out
	r.rk_age = 0;
	r.rk_skip = 0i;
	for (e = nextent(world); e; e = nextent(e))
	{
		if (num_for_edict(e) > QP_NET_SLOTS) break;
		if (e != p) if (e.classname == "player") if (RK_SegBox(r.rk_start, r.rk_start, e.origin + e.mins, e.origin + e.maxs) == 0)
			r.rk_skip = r.rk_skip | (1i << (int)(num_for_edict(e) - 1));
	}
	r.rk_t0 = r.rk_last = time;
	r.rk_state = RK_FLY;
	r.solid = SOLID_NOT;
	r.movetype = MOVETYPE_NONE;
	setorigin(r, r.rk_start);
	r.SendEntity = SV_RocketSend;
	r.SendFlags = 1;
	p.rk_n += 1;
	rk_live = TRUE;
	SV_WeaponEvent(p, FS_WEV_FIRE);
	if (cvar("developer") >= 2) print(sprintf("rocket: %s fired cmd %g len %.1f sky %g from %v\n", p.netname, seq, r.rk_len, r.rk_sky, r.rk_start));
	return r;
};

// Fly r by ms: a body inside this stretch of its path takes it first (a direct hit), else the
// world blast waits for the command that reaches rk_len (SV_RocketCommand). Player boxes as
// Quake's missile clip saw them: the bare hull (MOVE_MISSILE widens monsters only).
void(entity r, float ms) SV_RocketAdvance =
{
	local entity p, best;
	local float i, a0, a1, bd, f;
	local vector s0, s1;
	if (r.rk_state != RK_FLY) return;
	a0 = r.rk_age;
	a1 = min(a0 + ms, r.rk_len);
	r.rk_age = a0 + ms;
	r.rk_last = time;
	if (a1 <= a0) return;
	s0 = r.rk_start + r.rk_dir * a0;
	s1 = r.rk_start + r.rk_dir * a1;
	best = world;
	bd = 2;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (p == r.rk_owner || strcmp(p.classname, "player") || !p.run_inserver) continue;
		if (p.movetype != MOVETYPE_WALK || p.health <= 0) continue;
		if (r.rk_skip & (1i << (int)(i - 1))) continue;
		f = RK_SegBox(s0, s1, p.origin + p.mins, p.origin + p.maxs);
		if (f < bd) { bd = f; best = p; }
	}
	if (best)
	{
		r.rk_age = a0 + (a1 - a0) * bd;
		SV_RocketBoom(r, s0 + (s1 - s0) * bd, best);
	}
};

// PlayerPreThink, every piece of every command (sv_player.qc SV_PreThinkCommand); acts on a command's first.
void(entity p) SV_RocketCommand =
{
	local entity r;
	local float ms, first, seq;
	if (input_cmd_kind != 1 && input_cmd_kind != 2) return;
	first = (input_cmd_offset_msec == 0);
	if (!first) return;
	ms = input_cmd_msec;
	seq = input_cmd_sequence_hi * 65536 + input_cmd_sequence_lo;
	if (p.rk_n)
	for (r = find(world, classname, "wos_rocket"); r; r = find(r, classname, "wos_rocket"))
	{
		if (r.rk_owner != p || r.rk_state != RK_FLY) continue;
		if (r.rk_age < r.rk_len) continue;
		if (r.rk_sky) { r.rk_state = RK_GONE; r.rk_last = time; r.rk_bt = time; r.SendFlags = 1; p.rk_n = max(0, p.rk_n - 1); }
		else SV_RocketBoom(r, r.rk_hit, world);
	}
	SV_RocketKick(p);
	if (p.weapon == FS_WEAPON_ROCKET)
	{
		if (!SV_RocketOwned(p)) p.weapon = p.weaponframe = 0;
		else if (p.button0 && p.rk_since >= RK_REFIRE && p.rk_n < RK_MAX && !p.run_tas_used &&
		         (p.movetype == MOVETYPE_WALK || p.movetype == MOVETYPE_NOCLIP) && !strcmp(p.classname, "player"))
		{
			SV_RocketFire(p, seq);
			p.rk_since = 0;
		}
	}
	p.rk_since = min(p.rk_since + ms, 60000);
	if (p.rk_n)
	for (r = find(world, classname, "wos_rocket"); r; r = find(r, classname, "wos_rocket"))
		if (r.rk_owner == p) SV_RocketAdvance(r, ms);
};

// A shooter whose commands stop for half a second still sees its rockets land, on the server's clock.
void() SV_RocketFrame =
{
	local entity r, nx;
	local float n;
	if (!rk_live) return;
	n = 0;
	for (r = find(world, classname, "wos_rocket"); r; r = nx)
	{
		nx = find(r, classname, "wos_rocket");
		n += 1;
		if (r.rk_state != RK_FLY)
		{
			if (time - r.rk_bt > 1) SV_RocketFree(r);
			continue;
		}
		if (r.rk_age >= RK_LIFE) { SV_RocketFree(r); continue; }
		if (time - r.rk_last > 0.5)
		{
			if (r.rk_age >= r.rk_len)
			{
				if (r.rk_sky) { r.rk_state = RK_GONE; r.rk_bt = time; r.SendFlags = 1; if (r.rk_owner) r.rk_owner.rk_n = max(0, r.rk_owner.rk_n - 1); }
				else SV_RocketBoom(r, r.rk_hit, world);
			}
			else SV_RocketAdvance(r, rint(frametime * 1000));
		}
	}
	rk_live = (n > 0);
};

void(entity p) SV_RocketDisconnect =
{
	local entity r, nx;
	for (r = find(world, classname, "wos_rocket"); r; r = nx)
	{
		nx = find(r, classname, "wos_rocket");
		if (r.rk_owner == p) SV_RocketFree(r);
	}
	p.rk_n = 0;
	p.rk_since = RK_REFIRE;
	p.rk_kick = '0 0 0';
};
