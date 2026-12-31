/*
  P2486 Bomb Surf. Included by sv_player.qc after sv_battle.qc, whose sides, rounds, board, holds
  and spectating it plays on (btl_bomb: the bat knocks nobody out, there are no baseballs).

  One winged bomb homes on the nearest standing player of the side its last hitter is not on,
  steering round the world, and explodes on whoever it reaches (the crash ragdoll, out for the
  round); its last hitter then serves it again. A server has bomb_serve seconds to swing, else it
  explodes on them and goes to the other side. Each hit is faster, and the client's beeps with it.
  A swing meets it in the bat's contact phase, in front, within bomb_reach of the chest, where it is
  now or where the swinger saw it (their lag, at most BOMB_REWIND); a swing that misses a bomb
  hunting your side costs BOMB_MISS. Only the hunted side can hit it.
*/
#define BOMB_HIST 96            // frames of its path: past BOMB_REWIND at 100 Hz (0.96 s)
#define BOMB_MINS '-7 -7 -7'
#define BOMB_MAXS '7 7 7'
#define BOMB_MISS 1.0           // after a swing that missed a bomb hunting your side, none counts for this long
#define BOMB_REWIND 0.65        // P2497: a 600 ms player's full round trip (Lex: pings to 350 seen, test to 500)
#define BOMB_SELF 1.2           // warm-up: the hitter is a target again after this (alone, it comes back)
#define BOMB_FUSE 45            // a flight this long without a hit explodes on its target

entity bomb_e;
float bomb_st;                  // BOMB_HELD, BOMB_FLY, BOMB_LATCH; 0 with no bomb
entity bomb_who;                // HELD: the server; LATCH: the player it reached
entity bomb_by;                 // the last hitter
entity bomb_tgt;
float bomb_side;                // the side it hunts; 0 in the warm-up (anyone)
float bomb_hside;               // the server's side: who serves if they go
float bomb_until;               // HELD: it explodes on the server; LATCH: it explodes
float bomb_hits, bomb_spd, bomb_hitat, bomb_straight, bomb_pick, bomb_plan, bomb_best, bomb_bestat, bomb_ghost, bomb_waitat;
vector bomb_off, bomb_blast, bomb_mins, bomb_maxs;
float bomb_latchat, bomb_sendat, bomb_seeck, bomb_see;
float bomb_lgrace;              // Bomb_LatchGrace at the latch
float bomb_bhold;               // after a bounce, no homing until this
float bomb_boost;               // P2494: this turn is a super hit (on fire, Bomb_Super)
vector bomb_reachpt;            // P2497: Bomb_Reached's contact point
vector bomb_wp;                 // the way out of a room: a waypoint it can see the target from, if any
float bomb_wpat;                // replan after; 0: none
float bomb_wpsees;              // the last search found a probe end with sight of the target
float bomb_seeat;               // when it last had a clear line to its target
vector bomb_been[8];            // its recent waypoints, not to go back to
entity bomb_lock;               // P2493: the player in the direction it was hit, followed while huntable and not warped
float bomb_lockwarps;           // their btl_warps when locked
float bomb_free;                // P2493: no one there: it flies on as hit until this (or a wall it touches), then hunts the nearest
vector bomb_acc;                // P2493: this frame's steering, units/s^2: the client draws the curve with it
float bomb_aheadat, bomb_aheadf;  // P2493: the wall look-ahead, 20 a second (trace budget, as bomb_see): when, how far (1 clear)
vector bomb_aheadn;
float bomb_beeni;
vector bomb_hp[BOMB_HIST];
float bomb_ht[BOMB_HIST];
vector bomb_cp[BOMB_HIST * QP_NET_SLOTS];      // everyone's chest beside it (Bomb_ChestThen)
float bomb_hi, bomb_cvreg, bomb_dbgat;
.float bomb_servedat, bomb_botnext;      // bomb_swingat, bomb_cool: sv_battledefs.qc
.float bomb_hbwhy, bomb_hbd;     // P2495: a swing's verdict so far (Bomb_HBNote)
.float bomb_tried;               // P2494: this swing got past the rules (side, spent, cooldown, own)
.vector bomb_hbc, bomb_hbw;
vector bomb_thome;                  // bombpitch: where the first one was

void() Bomb_Cvars =
{
	if (bomb_cvreg) return;
	bomb_cvreg = TRUE;
	registercvar("bomb_serve", "3");         // seconds a server has to swing
	registercvar("bomb_speed", "800");       // a serve's speed, units a second
	registercvar("bomb_gain", "1.2");        // each hit after the serve multiplies it
	registercvar("bomb_maxspeed", "3200");
	registercvar("bomb_creep", "35");        // speed it gains a second in the air
	registercvar("bomb_chase", "110");       // P2791: and after bomb_chasewait seconds this much more a second, each second
	registercvar("bomb_chasewait", "1");
	registercvar("bomb_turn", "2.6");        // steering: velocity change a second, in speeds
	registercvar("bomb_reach", "115");       // a swing meets it this far from the chest (P2794: 100)
	registercvar("bomb_roundtime", "600");
	registercvar("bomb_bots", "0");          // sv_cheats: the chance a test bot swings at a bomb in reach
	registercvar("bomb_debug", "0");         // its flight, 5 lines a second
	registercvar("bomb_cone", "30");         // P2493: degrees off the hit direction a player can be and still be followed
	registercvar("bomb_free", "1");          // P2493: seconds it flies on as hit when no one is in that cone
	registercvar("bomb_superhit", "1.5");    // P2494: a super hit's speed for its turn (the side that sent it, once a turn)
};

float() Bomb_Speed0 = { return bound(200, cvar("bomb_speed"), 3000); };
float() Bomb_Max = { return bound(400, cvar("bomb_maxspeed"), 6000); };
float() Bomb_ServeTime = { return bound(1, cvar("bomb_serve"), 15); };
// P2791: its speed now: what the hit gave it, and what the air has added (sh_defs.qc Bomb_AirSpeed; never the next hit's).
float() Bomb_SpeedNow =
{
	local float s;
	s = bomb_spd * (bomb_boost ? bound(1, cvar("bomb_superhit"), 3) : 1);     // P2494: on fire, for this turn
	s += Bomb_AirSpeed(time - bomb_hitat, max(0, cvar("bomb_creep")), max(0, cvar("bomb_chase")), max(0, cvar("bomb_chasewait")));
	return min(Bomb_Max() * BOMB_CHASEMAX, s);
};
float(entity p) Bomb_Lag = { if (clienttype(p) != CLIENTTYPE_REAL) return 0; return bound(0, stof(infokey(p, "ping")) * 0.001, 0.6); };

// Lex 23 Dec ("only works if we actually correctly support people with 350ping with jitter"): how far behind the server a
// swinger's bomb is: from the moment of its flight they clicked at (the click's sview event says it, cl_weapon.qc
// WP_SwingReport) to their swing starting here. Measured a swing at a time, so jitter on the way does not count; the
// mean of theirs, or their ping, until the event is in.
.float bomb_offavg, bomb_ckage;      // bomb_seen, bomb_seenat: sv_battledefs.qc
float bomb_measured;            // Bomb_Off's last answer was the swing's own
#define BOMB_HEAR 0.45          // the event's latest, after its swing began
float(entity p) Bomb_OffEst =
{
	if (clienttype(p) != CLIENTTYPE_REAL) return 0;
	return p.bomb_offavg ? p.bomb_offavg : min(BOMB_REWIND, Bomb_Lag(p) + 0.05);
};
float(entity p) Bomb_Off =
{
	local float o, late;
	bomb_measured = FALSE;
	late = p.bomb_seenat - p.bomb_swingat;
	if (p.bomb_seenat) if (late > -0.25) if (late < BOMB_HEAR)
	{
		o = p.bomb_swingat - p.bomb_seen;
		// theirs to claim, so only near what their connection says
		if (o > -0.05) if (o < BOMB_REWIND) if (fabs(o - Bomb_Lag(p) - 0.05) < 0.25)
		{
			bomb_measured = TRUE;
			return max(0, o);
		}
	}
	return Bomb_OffEst(p);
};

// In front of the chest, short of a wall the server stands against.
vector(entity p) Bomb_Hand =
{
	local vector c;
	c = Stick_Chest(p);
	makevectors([0, p.v_angle_y, 0]);
	tracebox(c, bomb_mins, bomb_maxs, c + v_forward * BOMB_HAND_FWD + v_up * BOMB_HAND_UP, MOVE_NOMONSTERS, p);
	return trace_endpos;
};

// state who by target side(+4 ghost) hits origin velocity steering(/4, P2493) speed left serve (cl_bomb.qc Bomb_Net)
float(entity to, float sf) Bomb_Send =
{
	local vector acc;
	local float k;
	WriteByte(MSG_ENTITY, ENTWIRE_TYPED);
	WriteByte(MSG_ENTITY, ENTWIRE_BOMB3);
	WriteByte(MSG_ENTITY, bomb_st);
	WriteByte(MSG_ENTITY, bomb_who ? num_for_edict(bomb_who) : 0);
	WriteByte(MSG_ENTITY, bomb_by ? num_for_edict(bomb_by) : 0);
	WriteByte(MSG_ENTITY, bomb_tgt ? num_for_edict(bomb_tgt) : 0);
	WriteByte(MSG_ENTITY, bomb_side + ((bomb_ghost >= time) ? 4 : 0) + (bomb_boost ? 8 : 0));    // +8 P2494: on fire
	WriteByte(MSG_ENTITY, min(bomb_hits, 255));
	WriteFloat(MSG_ENTITY, self.origin_x); WriteFloat(MSG_ENTITY, self.origin_y); WriteFloat(MSG_ENTITY, self.origin_z);
	WriteShort(MSG_ENTITY, bound(-32000, self.velocity_x, 32000));
	WriteShort(MSG_ENTITY, bound(-32000, self.velocity_y, 32000));
	WriteShort(MSG_ENTITY, bound(-32000, self.velocity_z, 32000));
	// P2493: steering, units/s^2 / 4, scaled as a whole so a clamp keeps its direction
	acc = (bomb_st == BOMB_FLY) ? bomb_acc * 0.25 : '0 0 0';
	k = max(fabs(acc_x), max(fabs(acc_y), fabs(acc_z)));
	if (k > 32000) acc *= 32000 / k;
	WriteShort(MSG_ENTITY, acc_x);
	WriteShort(MSG_ENTITY, acc_y);
	WriteShort(MSG_ENTITY, acc_z);
	WriteShort(MSG_ENTITY, bomb_spd);
	WriteShort(MSG_ENTITY, (bomb_until > time) ? min(30000, (bomb_until - time) * 1000) : 0);
	WriteByte(MSG_ENTITY, Bomb_ServeTime() * 10);
	WriteFloat(MSG_ENTITY, time);
	WriteFloat(MSG_ENTITY, (bomb_st == BOMB_LATCH) ? bomb_latchat : 0);
	WriteByte(MSG_ENTITY, Bomb_OffEst(to) * 250);
	return TRUE;
};

// One player's BTL_EV_BOMB (Battle_Send's layout), unreliable.
void(entity p, float kind, float b) Bomb_Tell =
{
	local entity o;
	if (clienttype(p) != CLIENTTYPE_REAL || strcmp(infokey(p, "_battle"), "1")) return;
	o = msg_entity;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, BTL_EV_BOMB);
	WriteByte(MSG_MULTICAST, kind); WriteByte(MSG_MULTICAST, num_for_edict(p)); WriteByte(MSG_MULTICAST, bound(0, b, 255));
	WriteFloat(MSG_MULTICAST, p.origin_x); WriteFloat(MSG_MULTICAST, p.origin_y); WriteFloat(MSG_MULTICAST, p.origin_z);
	msg_entity = p;
	multicast(p.origin, 9);
	msg_entity = o;
};

// Its path, for a swing judged where the swinger saw it.
void() Bomb_HistReset =
{
	local float i;
	for (i = 0; i < BOMB_HIST; i += 1) { bomb_hp[i] = bomb_e.origin; bomb_ht[i] = time; }
};

// Where it was at t, between the two frames about it (P2497: the older one alone was up to 48 units off).
vector(float t) Bomb_At =
{
	local float i, k, j;
	for (i = 0; i < BOMB_HIST; i += 1)
	{
		k = (bomb_hi + BOMB_HIST - i) % BOMB_HIST;
		if (bomb_ht[k] <= t)
		{
			if (i == 0) return bomb_hp[k];
			j = (k + 1) % BOMB_HIST;
			if (bomb_ht[j] - bomb_ht[k] < 0.0001) return bomb_hp[k];
			return bomb_hp[k] + (bomb_hp[j] - bomb_hp[k]) * ((t - bomb_ht[k]) / (bomb_ht[j] - bomb_ht[k]));
		}
	}
	return bomb_hp[(bomb_hi + 1) % BOMB_HIST];
};

// Its state goes out on a change and, in the air, 20 times a second; the client runs it on between.
void() Bomb_Dirty = { bomb_e.SendFlags = 1; bomb_sendat = time + 0.05 - frametime * 0.5; };

void() Bomb_Remove =
{
	if (bomb_e) remove(bomb_e);
	bomb_e = world;
	bomb_st = 0;
	bomb_who = bomb_by = bomb_tgt = world;
	bomb_side = bomb_hits = bomb_ghost = bomb_boost = 0;
};

void(vector org) Bomb_Make =
{
	if (!bomb_e)
	{
		bomb_e = spawn();
		bomb_e.classname = "btl_bomb";
		bomb_e.solid = SOLID_NOT;
		bomb_e.movetype = MOVETYPE_NONE;
		bomb_e.SendEntity = Bomb_Send;
		bomb_e.pvsflags = PVSF_IGNOREPVS;      // its marker shows through walls
	}
	setsize(bomb_e, bomb_mins, bomb_maxs);
	setorigin(bomb_e, org);
	bomb_e.velocity = '0 0 0';
	Bomb_Dirty();
};

// The side's standing player who served longest ago (ties at random); any side for t 0.
entity(float t, entity not) Bomb_NextServer =
{
	local entity p, best;
	local float i, n;
	best = world;
	n = 0;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (p == not || !Battle_Player(p) || !Battle_Alive(p)) continue;
		if (t) if (p.btl_team != t) continue;
		if (!best || p.bomb_servedat < best.bomb_servedat) { best = p; n = 1; }
		else if (p.bomb_servedat == best.bomb_servedat)
		{
			n += 1;
			if (random() * n < 1) best = p;
		}
	}
	return best;
};

void(entity p) Bomb_Serve =
{
	if (!p) { Bomb_Remove(); return; }
	if (GS_Map()) { bomb_mins = bomb_maxs = '0 0 0'; }    // a hull BSP traces any box as a player hull: a point
	else { bomb_mins = BOMB_MINS; bomb_maxs = BOMB_MAXS; }
	Bomb_Make(Bomb_Hand(p));
	bomb_st = BOMB_HELD;
	bomb_who = p;
	bomb_hside = p.btl_team;
	bomb_by = bomb_tgt = world;
	bomb_hits = bomb_ghost = bomb_boost = 0;
	bomb_spd = Bomb_Speed0();
	bomb_until = max((btl_state == BTL_FREEZE) ? max(time, btl_until) : time, p.btl_dizzy) + Bomb_ServeTime();     // P2895: from when they can swing
	p.bomb_servedat = time;
	p.bomb_swingat = p.bomb_cool = 0;
	Bomb_HistReset();
	Battle_Send(BTL_EV_BOMB, BOMB_EV_SERVE, num_for_edict(p), 0, bomb_e.origin, TRUE);
	if (cvar("developer") >= 2) print(sprintf("bomb: %s serves\n", p.netname));
};

void(float w) Bomb_RoundStart =
{
	local entity p;
	local float i;
	Bomb_Remove();
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{	// last round's swings are not this round's (nor their verdicts)
		p = edict_num(i);
		if (p) p.bomb_swingat = p.bomb_hbwhy = 0;
	}
	p = world;
	if (!btl_ffa) p = Bomb_NextServer(w ? 3 - w : ((random() < 0.5) ? BTL_RED : BTL_BLUE), world);    // the side that lost serves
	if (!p) p = Bomb_NextServer(0, world);
	Bomb_Serve(p);
};

// A swing sends it the way the hitter looks, at the speed this hit gives it; it homes after BOMB_STRAIGHT.
float(entity p) Bomb_Huntable;
// P2493: the hunted player nearest the line from `o` along `dir`, within bomb_cone and in sight.
entity(vector o, vector dir) Bomb_Aimed =
{
	local entity p, best;
	local float i, c, cmin, d, sc, bs, dbg;
	cmin = cos(bound(5, cvar("bomb_cone"), 60) * (M_PI / 180));
	dbg = (cvar("bomb_debug") >= 3);
	best = world;
	bs = 999999;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (dbg) if (Battle_Player(p)) { traceline(o, Stick_Chest(p), MOVE_NOMONSTERS, bomb_e); print(sprintf("bomb: aim %s huntable %g d %.0f cos %.3f line %.2f\n", p.netname, Bomb_Huntable(p), vlen(Stick_Chest(p) - o), normalize(Stick_Chest(p) - o) * dir, trace_fraction)); }
		if (!Bomb_Huntable(p)) continue;
		d = vlen(Stick_Chest(p) - o);
		if (d < 1 || d > 4000) continue;
		c = normalize(Stick_Chest(p) - o) * dir;
		if (c < cmin) continue;
		traceline(o, Stick_Chest(p), MOVE_NOMONSTERS, bomb_e);
		if (trace_fraction < 1) continue;
		sc = (1 - c) * 4000 + d * 0.25;     // the line first, then the nearer
		if (sc < bs) { bs = sc; best = p; }
	}
	if (best) bomb_lockwarps = best.btl_warps;
	return best;
};

float() Bomb_Super = { return bound(1, cvar("bomb_superhit"), 3); };

void(entity p) Bomb_Hit =
{
	local vector ang, at;
	local float super, age;
	// P2494: the side that sent it, on it in the air: a super hit, on fire at Bomb_Super for this turn only
	super = (bomb_st == BOMB_FLY && bomb_side && p.btl_team != bomb_side);
	if (btl_ffa) super = (bomb_st == BOMB_FLY && p == bomb_by && btl_state == BTL_LIVE);      // P2796: your own again
	if (bomb_st == BOMB_HELD) at = Bomb_Hand(p);
	else if (super)
	{	// no gain: the regular speed carries on under the fire
		at = bomb_e.origin;
		bomb_hits += 1;
	}
	else
	{	// the speed its last hit gave it, times the gain; P2791 (Lex): nothing the air added stays
		at = bomb_e.origin;
		bomb_hits += 1;
		bomb_spd = min(Bomb_Max(), bomb_spd * bound(1, cvar("bomb_gain"), 3));
	}
	bomb_boost = super;
	age = Bomb_Off(p);      // before the swing is spent
	if (bomb_measured) p.bomb_offavg = p.bomb_offavg ? p.bomb_offavg + (age - p.bomb_offavg) * 0.3 : age;
	ang = p.v_angle;
	ang_x = bound(-60, ang_x, 50);
	makevectors(ang);
	setorigin(bomb_e, at);
	bomb_hitat = bomb_seeat = time;         // before Bomb_SpeedNow: a new flight
	// P2493: where it was hit; the hitter's own speed adds power along it, never a sideways push
	bomb_e.velocity = v_forward * (Bomb_SpeedNow() + max(0, p.velocity * v_forward) * 0.3);
	bomb_st = BOMB_FLY;
	bomb_who = world;
	bomb_by = p;
	bomb_side = (btl_state == BTL_WAIT || btl_ffa) ? 0 : 3 - p.btl_team;
	bomb_tgt = world;
	bomb_pick = bomb_plan = bomb_ghost = bomb_wpat = 0;
	for (bomb_beeni = 0; bomb_beeni < 8; bomb_beeni += 1) bomb_been[bomb_beeni] = '0 0 99999';
	bomb_beeni = 0;
	bomb_seeck = 0;
	bomb_straight = time + 0.3;
	bomb_best = 999999;
	bomb_bestat = time;
	bomb_lock = Bomb_Aimed(at, v_forward);
	bomb_free = bomb_lock ? 0 : time + bound(0, cvar("bomb_free"), 5);
	if (!bomb_lock) if (bomb_free > time) bomb_pick = time + 0.15;     // Bomb_Aimed just ran
	bomb_acc = '0 0 0';
	bomb_aheadat = 0;
	bomb_aheadf = 1;
	Bomb_HistReset();
	p.bomb_swingat = p.bomb_cool = 0;
	Bomb_Dirty();
	Stick_Cue(p, p, at);
	Battle_Send(BTL_EV_BOMB, super ? BOMB_EV_SUPER : BOMB_EV_HIT, num_for_edict(p), min(bomb_hits, 255), at, FALSE);
	if (cvar("developer") >= 2) print(sprintf("bomb: %s hit it%s, %g hits, %.0f u/s, pitch %.0f, follows %s\n", p.netname, super ? " (SUPER)" : "", bomb_hits,
	                                          vlen(bomb_e.velocity), ang_x, bomb_lock ? bomb_lock.netname : "(no one in line)"));
	if (cvar("developer") >= 2) print(sprintf("bomb: aim %v vel %v\n", ang, bomb_e.velocity));
};

float(entity p) Bomb_Huntable =
{
	if (!Battle_Player(p) || !Battle_Alive(p)) return FALSE;
	if (bomb_side) return p.btl_team == bomb_side;
	if (btl_ffa) if (btl_state == BTL_LIVE) return p != bomb_by;     // P2796: everyone but who hit it
	return p != bomb_by || time - bomb_hitat > BOMB_SELF;
};

entity() Bomb_Pick =
{
	local entity p, best;
	local float i, d, bd;
	best = world;
	bd = 999999;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (!Bomb_Huntable(p)) continue;
		d = vlen(Stick_Chest(p) - bomb_e.origin);
		if (p == bomb_tgt) d *= 0.8;    // another has to be clearly closer
		if (d < bd) { bd = d; best = p; }
	}
	return best;
};

float(vector a, vector b) Bomb_Open =
{
	tracebox(a, bomb_mins, bomb_maxs, b, MOVE_NOMONSTERS, bomb_e);
	return !trace_startsolid && trace_fraction >= 1;
};

// The way out when walls are between it and the target: 28 probes all round (16 level, 10 tilted,
// up, down; turned at random each time) to their first wall; of the 8 ends that get nearest it, the
// one with the shortest way on to a target it can see wins, else the nearest of them. Ends near its
// recent waypoints count as farther. 36 traces, at most every 0.25 s.
#define BOMB_PROBES 28
#define BOMB_PICKS 8
vector bomb_pe[BOMB_PICKS];
float bomb_ps[BOMB_PICKS];
vector(vector o, vector aim) Bomb_Waypoint =
{
	local float i, k, j, f, sc, yaw, pitch, rot, best;
	local vector e, bestp;
	for (k = 0; k < BOMB_PICKS; k += 1) bomb_ps[k] = 999999;
	rot = random() * 22.5;
	for (i = 0; i < BOMB_PROBES; i += 1)
	{
		if (i < 16) { yaw = i * 22.5; pitch = 0; }
		else if (i < 22) { yaw = (i - 16) * 60; pitch = 35; }
		else if (i < 26) { yaw = (i - 22) * 90 + 45; pitch = -35; }
		else { yaw = 0; pitch = (i == 26) ? 85 : -85; }
		makevectors([-pitch, yaw + rot, 0]);
		tracebox(o, bomb_mins, bomb_maxs, o + v_forward * 1200, MOVE_NOMONSTERS, bomb_e);
		if (trace_startsolid) continue;
		f = trace_fraction * 1200;
		if (f < 48) continue;
		e = o + v_forward * (f - 24);
		sc = vlen(aim - e) - f * 0.3;
		for (k = 0; k < 8; k += 1)
			if (vlen(bomb_been[k] - e) < 160) sc += 1500;
		for (k = 0; k < BOMB_PICKS; k += 1)
			if (sc < bomb_ps[k])
			{	// keep the 8 best, in order
				for (j = BOMB_PICKS - 1; j > k; j -= 1) { bomb_ps[j] = bomb_ps[j - 1]; bomb_pe[j] = bomb_pe[j - 1]; }
				bomb_ps[k] = sc;
				bomb_pe[k] = e;
				break;
			}
	}
	bomb_wpsees = FALSE;
	bestp = o;
	best = 999999;
	for (k = 0; k < BOMB_PICKS; k += 1)
	{
		if (bomb_ps[k] >= 999999) break;
		if (Bomb_Open(bomb_pe[k], aim))
		{
			sc = vlen(bomb_pe[k] - o) + vlen(aim - bomb_pe[k]);
			for (j = 0; j < 8; j += 1)
				if (vlen(bomb_been[j] - bomb_pe[k]) < 160) sc += 1500;
			if (!bomb_wpsees || sc < best) { best = sc; bestp = bomb_pe[k]; }
			bomb_wpsees = TRUE;
		}
	}
	if (!bomb_wpsees && bomb_ps[0] < 999999) bestp = bomb_pe[0];
	return bestp;
};

void(float dt) Bomb_Fly =
{
	local vector o, v, aim, want, steer, n;
	local float s, d, k, i, left, see, k2, ahead;
	local entity e;
	see = d = 0;
	o = bomb_e.origin;
	v = bomb_e.velocity;
	if (time >= bomb_pick || (bomb_free && time >= bomb_free))
	{	// P2493: the player it was hit at; with no one there, whoever comes into its line; after bomb_free, the nearest
		if (bomb_free) if (time >= bomb_free) bomb_free = 0;    // ended: pick now, not at the next tick
		if (bomb_lock) if (!Bomb_Huntable(bomb_lock) || bomb_lock.btl_warps != bomb_lockwarps) bomb_lock = world;
		if (!bomb_lock) if (time < bomb_free) if (vlen(v) > 1)
		{
			bomb_lock = Bomb_Aimed(o, normalize(v));
			if (bomb_lock) if (cvar("developer") >= 2) print(sprintf("bomb: %s came into its line\n", bomb_lock.netname));
		}
		e = bomb_lock;
		if (!e) if (time >= bomb_free) e = Bomb_Pick();
		if (e != bomb_tgt)
		{	// a first target after flying on as hit: the way-round search's clock starts now
			if (!bomb_tgt) bomb_seeat = time;
			bomb_tgt = e; bomb_best = 999999; bomb_bestat = time;
		}
		bomb_pick = time + 0.15;
	}
	s = Bomb_SpeedNow();
	k = bound(0.5, cvar("bomb_turn"), 20);
	want = (vlen(v) > 1) ? normalize(v) : '0 0 1';
	if (time >= bomb_straight)
	{
		if (!bomb_tgt) { if (time >= bomb_free) s *= 0.35; }      // nobody to hunt: it idles (not while it flies on as hit)
		else if (time >= bomb_bhold)        // a bounce's line held a moment (not bomb_straight: it gates own swings too)
		{
			aim = Stick_Chest(bomb_tgt);
			d = vlen(aim - o);
			aim += bomb_tgt.velocity * (min(0.4, d / s) * 0.6);    // a little lead
			want = normalize(aim - o);
			k *= 1 + 2 * bound(0, (320 - d) / 240, 1);    // P2493: easing into the last stretch's harder turn (x3 by 80 units)
			if (time >= bomb_seeck || bomb_ghost >= time)
			{	// 20 a second, and every frame while it tunnels (it stops the moment it can see)
				bomb_see = Bomb_Open(o, aim);
				bomb_seeck = time + 0.05;
			}
			see = bomb_see;
			if (see)
			{
				bomb_seeat = time;
				if (bomb_ghost >= time) { bomb_ghost = 0; bomb_wpat = 0; }     // out in the open with a clear line
			}
			if (bomb_ghost < time)
			{	// no way round (sealed rooms: surf maps join their spawns by teleport): it tunnels through
				if (d < bomb_best - 24) { bomb_best = d; bomb_bestat = time; }
				if (time - bomb_bestat > 2.2 || (time - bomb_seeat > 1.5 && bomb_wpat && !bomb_wpsees))
				{
					bomb_ghost = time + 4;
					bomb_best = d;
					bomb_bestat = time;
					if (cvar("developer") >= 2) print(sprintf("bomb: no way round to %s (%.0f), through the wall\n", bomb_tgt.netname, d));
				}
			}
			if (bomb_ghost < time) if (!see)
			{	// a waypoint it can reach, kept until it gets there, sees the target, or loses sight of it
				k2 = (time >= bomb_plan);
				if (k2) if (bomb_wpat) if (time < bomb_wpat) if (vlen(bomb_wp - o) >= 64) k2 = !Bomb_Open(o, bomb_wp);    // still good: keep it
				if (k2)
				{
					bomb_wp = Bomb_Waypoint(o, aim);
					bomb_wpat = time + 1.5;
					bomb_plan = time + 0.25;
					bomb_been[bomb_beeni] = bomb_wp;
					bomb_beeni = (bomb_beeni + 1) % 8;
					if (cvar("developer") >= 2) print(sprintf("bomb: waypoint %.0f away, %.0f from %s\n", vlen(bomb_wp - o), vlen(aim - bomb_wp), bomb_tgt.netname));
				}
				if (bomb_wpat) want = normalize(bomb_wp - o);
			}
			else bomb_wpat = 0;
		}
	}
	// P2493: a wall ahead within 0.35 s is curved along, harder the nearer, instead of met and slid off.
	// Not past a target it can see (the floor or wall behind them), on a waypoint (the way there is
	// open by construction), or while it tunnels.
	ahead = ((bomb_ghost < time) && !bomb_wpat && (vlen(v) > 1) && bomb_tgt);     // nobody hunted: it meets the wall and bounces
	if (time < bomb_straight) if (bomb_tgt == bomb_lock) if (bomb_lock)
	{	// the straight phase: Bomb_Aimed just found the locked one in line
		d = vlen(Stick_Chest(bomb_lock) - o);
		see = TRUE;
	}
	if (ahead)
	{
		if (time >= bomb_aheadat)
		{
			bomb_aheadat = time + 0.05;
			k2 = vlen(v) * 0.35;
			if (bomb_tgt) if (see) k2 = min(k2, max(0, d - 24));
			bomb_aheadf = 1;
			if (k2 > 8)
			{
				tracebox(o, bomb_mins, bomb_maxs, o + normalize(v) * k2, MOVE_NOMONSTERS, bomb_e);
				if (!trace_startsolid) if (trace_fraction < 1) bomb_aheadf = trace_fraction;
				bomb_aheadn = trace_plane_normal;
			}
		}
		if (bomb_aheadf < 1)
		{
			n = bomb_aheadn;
			if (want * n < 0)
			{	// along the wall: the wanted way's part along it, or the flight's when it was head on
				steer = want - n * (want * n);
				if (vlen(steer) < 0.2) { steer = normalize(v); steer = steer - n * (steer * n); }
				if (vlen(steer) > 0.05) want = normalize(steer);
			}
			k = max(k, bound(0.5, cvar("bomb_turn"), 20) * (1 + 3 * (1 - bomb_aheadf)));
		}
	}
	else bomb_aheadf = 1;
	steer = want * s - v;           // as Reynolds: the change, capped, so a turn past 90 degrees brakes
	k *= s * dt;
	if (vlen(steer) > k) steer = normalize(steer) * k;
	bomb_acc = (dt > 0) ? steer * (1 / dt) : '0 0 0';
	v += steer;
	left = dt;
	if (bomb_ghost >= time) o += v * dt;
	else
	for (i = 0; i < 3 && left > 0; i += 1)
	{
		tracebox(o, bomb_mins, bomb_maxs, o + v * left, MOVE_NOMONSTERS, bomb_e);
		if (trace_startsolid || trace_allsolid)
		{	// inside a mover or a wall: out the far side
			bomb_ghost = time + 0.5;
			o += v * left;
			break;
		}
		o = trace_endpos;
		if (trace_fraction >= 1) break;
		n = trace_plane_normal;
		if (v * n < 0)
		{	// a bounce (cl_bomb.qc Bomb_SimAdvance does the same)
			v = (v - n * (2 * (v * n))) * BOMB_BOUNCE;
			bomb_bhold = time + BOMB_BOUNCEHOLD;
			if (cvar("developer") >= 2) print(sprintf("bomb: bounced off %v at %v, %.0f u/s\n", n, o, vlen(v)));
		}
		left *= 1 - trace_fraction;
		if (time < bomb_free) bomb_free = time;
	}
	setorigin(bomb_e, o);
	bomb_e.velocity = v;
	if (cvar("bomb_debug") >= 2) print(sprintf("bomb: path %.3f %v %v %v\n", time - bomb_hitat, o, v, bomb_acc));    // P2493: every frame
	if (cvar("bomb_debug")) if (time >= bomb_dbgat)
	{
		bomb_dbgat = time + 0.2;
		print(strcat(sprintf("bomb: %.2f at %v speed %.0f/%.0f ", time - bomb_hitat, o, vlen(v), s),
		      sprintf("target %s d %.0f open %g ghost %g wp %g ", bomb_tgt.netname, bomb_tgt ? vlen(Stick_Chest(bomb_tgt) - o) : -1,
		              bomb_tgt ? Bomb_Open(o, Stick_Chest(bomb_tgt)) : -1, bomb_ghost >= time, bomb_wpat > 0),
		      sprintf("lock %g free %g turn %.0f\n", bomb_lock != world, time < bomb_free, vlen(bomb_acc) / max(1, vlen(v)) * (180 / M_PI))));
	}
};

// The first huntable player the step a -> b comes within the bomb's size of.
entity(vector a, vector b) Bomb_Reached =
{
	local entity p, best;
	local float i, t, bt, ab2;
	local vector c, ext, q, ab;
	best = world;
	bt = 2;
	ab = b - a;
	ab2 = ab * ab;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (!Bomb_Huntable(p)) continue;
		c = p.origin + (p.mins + p.maxs) * 0.5;
		ext = (p.maxs - p.mins) * 0.5 + '9 9 9';
		t = (ab2 > 0.001) ? bound(0, ((c - a) * ab) / ab2, 1) : 0;
		q = a + ab * t - c;
		if (fabs(q_x) > ext_x || fabs(q_y) > ext_y || fabs(q_z) > ext_z) continue;
		if (t < bt) { bt = t; best = p; bomb_reachpt = a + ab * t; }
	}
	return best;
};

// It reached v: it holds on for their lag's worth, a last chance for their swing.
// p's chest at a past time (Bomb_At's clock).
vector(entity p, float t) Bomb_ChestThen =
{
	local float i, k, n;
	n = (num_for_edict(p) - 1) * BOMB_HIST;
	for (i = 0; i < BOMB_HIST; i += 1)
	{
		k = (bomb_hi + BOMB_HIST - i) % BOMB_HIST;
		if (bomb_ht[k] <= t) return (i == 0 || bomb_cp[n + k] == '0 0 0') ? Stick_Chest(p) : bomb_cp[n + k];
	}
	return Stick_Chest(p);
};
void(entity v) Bomb_Latch =
{
	local vector tm;
	bomb_st = BOMB_LATCH;
	bomb_who = v;
	bomb_latchat = time;
	bomb_lgrace = Bomb_LatchGrace(vlen(bomb_e.velocity - v.velocity));
	if (cvar("developer") >= 2) print(sprintf("bomb: reached %s at %.3f closing %.0f, %g hits (lag %.3f, behind %.3f, grace %.3f)\n", v.netname, time, vlen(bomb_e.velocity - v.velocity),
	                                          bomb_hits, Bomb_Lag(v), Bomb_OffEst(v), bomb_lgrace));
	tm = Bomb_Timing(bomb_hits, bomb_boost, bomb_lgrace);
	bomb_until = time + Bomb_OffEst(v) + max(0, -tm_y) + 0.12;    // the last click in time is here by then, jitter and all
	bomb_blast = bomb_e.velocity;
	bomb_off = bomb_e.origin - v.origin;
	bomb_e.velocity = '0 0 0';
	Bomb_Dirty();
	Battle_Send(BTL_EV_BOMB, BOMB_EV_LATCH, num_for_edict(v), 0, bomb_e.origin, FALSE);
};

// The crash and the knockout; the last hitter serves next, else (a serve ran out) the other side.
void(entity v, entity by) Bomb_Boom =
{
	local vector at, push, dir;
	local entity nx;
	local float side, orphan;
	at = bomb_e.origin;
	orphan = (!by && bomb_st != BOMB_HELD);    // its hitter left
	dir = (bomb_st == BOMB_LATCH) ? bomb_blast : bomb_e.velocity;
	if (vlen([dir_x, dir_y, 0]) < 1) { makevectors([0, v.v_angle_y, 0]); dir = -v_forward; }
	push = normalize([dir_x, dir_y, 0]) * 280 + '0 0 430';
	side = v.btl_team;
	bomb_st = 0;
	bomb_who = world;
	Pose_SendCrash(v, v.origin + [0, 0, v.mins_z], '0 0 0', push, vlen(push), TRUE);
	Battle_Send(BTL_EV_BOMB, (!by && !orphan) ? BOMB_EV_TIMEOUT : BOMB_EV_BOOM, num_for_edict(v), by ? num_for_edict(by) : 0, at, TRUE);
	btl_kohow = BTL_KO_BOMB | (bomb_boost ? BTL_KO_FIRE : 0);
	btl_kopush = push;
	Battle_Knock(by ? by : v, v, at);
	print(sprintf("bomb: %s blew up (%s)\n", v.netname, by ? by.netname : (orphan ? "its hitter left" : "serve ran out")));
	if (btl_state == BTL_LIVE)
	{	// that was the side's last: Battle_Frame ends the round, nobody serves
		Battle_Count();
		if (Battle_Decided()) { Bomb_Remove(); return; }
	}
	nx = world;
	if (by) if (Battle_Alive(by)) nx = by;
	if (!nx) nx = Bomb_NextServer((btl_state == BTL_WAIT || btl_ffa) ? 0 : 3 - side, v);
	Bomb_Serve(nx);
	if (!by) if (nx) if (v.btl_out) Battle_Spectate(v, nx);    // watch where it went
};

.vector bomb_look;               // Lex 23 Dec: the look the swing was clicked with
void(entity p) Bomb_Swung =
{
	p.bomb_swingat = time;
	p.bomb_hbwhy = p.bomb_tried = p.bomb_ckage = 0;
	p.bomb_look = p.stick_wlook;
};

// A swing in its contact phase meets the bomb in front within reach: where it is, or where the
// swinger saw it. A held bomb: the server's own swing. A swing that ends without meeting a bomb
// that hunts your side costs BOMB_MISS (holding the button down blocks nothing).
// P2495: a swing's verdict on the bomb, for a swinger who asked for hitboxes (cl_hitbox.qc). The
// reason kept is the one at its closest approach; sent when the swing hits or its window closes.
void(entity p, float why, vector c, vector w) Bomb_HBNote =
{
	local float d;
	d = vlen(w - c);
	if (p.bomb_hbwhy) if (d >= p.bomb_hbd) return;
	p.bomb_hbwhy = why; p.bomb_hbd = d; p.bomb_hbc = c; p.bomb_hbw = w;
};
void(entity p) Bomb_HBSend =
{
	local entity o;
	if (p.bomb_hbwhy) if (HB_Wants(p))
	{
		o = msg_entity;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, HB_EV_SWING);
		WriteByte(MSG_MULTICAST, p.bomb_hbwhy);
		WriteShort(MSG_MULTICAST, min(p.bomb_hbd, 32000));
		WriteShort(MSG_MULTICAST, bound(40, cvar("bomb_reach"), 200));
		WriteFloat(MSG_MULTICAST, p.bomb_hbc_x); WriteFloat(MSG_MULTICAST, p.bomb_hbc_y); WriteFloat(MSG_MULTICAST, p.bomb_hbc_z);
		WriteFloat(MSG_MULTICAST, p.bomb_hbw_x); WriteFloat(MSG_MULTICAST, p.bomb_hbw_y); WriteFloat(MSG_MULTICAST, p.bomb_hbw_z);
		msg_entity = p;
		multicast(p.origin, 9);
		msg_entity = o;
	}
	p.bomb_hbwhy = 0;
};

// The bomb from p's chest as their screen drew it at the click; one already near, from further back on its way in.
vector(entity p, float off, float onme) Bomb_FaceWay =
{
	local float s, k;
	local vector d;
	s = max(p.bomb_swingat - off, bomb_hitat);
	d = '0 0 0';
	for (k = 0; k < 25; k += 1)
	{
		d = Bomb_At(min(s, time)) - Bomb_ChestThen(p, onme ? s : p.bomb_swingat);
		if (vlen(d) >= BOMB_FACENEAR || s - 0.01 < bomb_hitat) break;
		s -= 0.01;
	}
	return d;
};
// Does the bat meet it `a` seconds into p's swing, `off` behind the server? As they saw it: the bomb at that moment and, if
// it hunts them, their chest at that moment too (the client draws it closing on them so). TRUE: hit.
float(entity p, float a, float off, vector tm) Bomb_SwingAt =
{
	local float t, r, onme, landed, slack;
	local vector c, w, d;
	t = p.bomb_swingat - off + a;
	landed = (bomb_st == BOMB_LATCH && t >= bomb_latchat);
	onme = (bomb_st == BOMB_LATCH) ? (p == bomb_who) : (p == bomb_tgt);
	w = landed ? bomb_e.origin : Bomb_At(min(t, time));
	c = (onme && !landed) ? Bomb_ChestThen(p, t) : Stick_Chest(p);
	if (p.bomb_swingat < p.bomb_cool) { Bomb_HBNote(p, HB_SW_COOL, c, w); return FALSE; }
	if (bomb_side) if (p.btl_team != bomb_side)
	{	// P2494: the side that sent it may hit it once a turn, in the air in a round: the super hit
		if (bomb_boost) { Bomb_HBNote(p, HB_SW_USED, c, w); return FALSE; }
		// a click from before this flight could be seen (a teammate's return a moment ago) is not one
		if (bomb_st != BOMB_FLY || btl_state != BTL_LIVE || p.bomb_swingat - off <= bomb_hitat) { Bomb_HBNote(p, HB_SW_SIDE, c, w); return FALSE; }
	}
	if (btl_ffa) if (p == bomb_by) if (bomb_st == BOMB_FLY)
	{	// P2796: your own hit again, once a turn: the super hit
		if (bomb_boost) { Bomb_HBNote(p, HB_SW_USED, c, w); return FALSE; }
		if (btl_state == BTL_LIVE) if (p.bomb_swingat - off <= bomb_hitat) { Bomb_HBNote(p, HB_SW_SIDE, c, w); return FALSE; }
	}
	if (p == bomb_by && t < bomb_hitat + 0.3) { Bomb_HBNote(p, HB_SW_OWN, c, w); return FALSE; }      // the swing that sent it
	if (t < bomb_hitat) return FALSE;       // the flight before this one
	r = bound(40, cvar("bomb_reach"), 200);
	// P2794 (Lex: "if you hit it on your screen, I would prefer if you get the hit"): the client shows a hit at bomb_reach and
	// 10 ms short of too late (cl_bomb.qc Bomb_PredOK); its bomb is this one's path run on from the last word, up to a round
	// trip old, so what it shows is taken from further out and a little later here.
	slack = 0;
	if (clienttype(p) == CLIENTTYPE_REAL) { slack = 0.025; r += 20 + min(60, vlen(bomb_e.velocity - p.velocity) * 0.025); }
	p.bomb_tried = TRUE;                // past the rules: a miss from here costs the cooldown
	if (landed) if (p.bomb_swingat - off + tm_y > bomb_latchat + slack) { Bomb_HBNote(p, HB_SW_LATE, c, w); return FALSE; }
	d = w - c;
	if (vlen(d) > r) { Bomb_HBNote(p, HB_SW_FAR, c, w); return FALSE; }
	// Lex 23 Dec ("you can look away and swing"): it was in front of you at the click, whoever it hunts or sits on, as
	// your screen drew it then
	if (cvar("developer") >= 2) if (!Bomb_InFront(Bomb_FaceWay(p, off, onme), p.bomb_look, 0)) print(sprintf("bomb: behind: look %v, it came from %v, at the click %v, now %v, on them %g\n", p.bomb_look, Bomb_FaceWay(p, off, onme), Bomb_At(p.bomb_swingat - off) - Bomb_ChestThen(p, p.bomb_swingat - off), d, onme));
	if (!Bomb_InFront(Bomb_FaceWay(p, off, onme), p.bomb_look, 0)) { Bomb_HBNote(p, HB_SW_BEHIND, c, w); return FALSE; }
	if (bomb_st != BOMB_LATCH || p != bomb_who)
	{
		traceline(c, w, MOVE_NOMONSTERS, p);
		if (trace_fraction < 1) { Bomb_HBNote(p, HB_SW_WALL, c, w); return FALSE; }     // through a wall
	}
	if (cvar("developer") >= 2) print(sprintf("bomb: %s meets it %.3f into the swing, %.0f away, behind %.3f (%s, ping %.3f), window %s\n", p.netname, a, vlen(d), off,
	                                          bomb_measured ? "measured" : "guessed", Bomb_Lag(p), sprintf("%.3f to %.3f", tm_x, tm_y)));
	Bomb_Hit(p);
	p.bomb_hbwhy = 0;
	Bomb_HBNote(p, HB_SW_HIT, c, w);
	Bomb_HBSend(p);
	return TRUE;
};
// The window p's swing has at the bomb now (Bomb_Timing).
vector(entity p) Bomb_TimingFor = { return Bomb_Timing(bomb_hits, bomb_boost, (bomb_st == BOMB_LATCH && p == bomb_who) ? bomb_lgrace : 0); };
void(entity p) Bomb_SwingCheck =
{
	local float age, off, a, stop;
	local vector tm;
	age = time - p.bomb_swingat;
	if (!Battle_Alive(p) || p.btl_hold) { p.bomb_swingat = p.bomb_hbwhy = 0; return; }
	if (bomb_st == BOMB_HELD)
	{	// the server's: the bat comes round to it
		if (age > BOMB_SWING1) { p.bomb_swingat = 0; Bomb_HBSend(p); return; }
		if (p == bomb_who) if (btl_state != BTL_FREEZE) if (age >= BOMB_SWING0) Bomb_Hit(p);
		return;
	}
	tm = Bomb_TimingFor(p);
	off = Bomb_Off(p);
	// every moment since the last frame's; all of them again when the click's own word comes in
	if (p.bomb_seenat == time) p.bomb_ckage = 0;
	stop = min(age, tm_x);
	for (a = max(tm_z, p.bomb_ckage); a < stop; a += 0.01) if (Bomb_SwingAt(p, a, off, tm)) return;
	if (stop >= tm_z) if (Bomb_SwingAt(p, stop, off, tm)) return;
	p.bomb_ckage = stop;
	// the click's own word can be a round trip late (its reliable channel busy): a miss waits for it
	if (age <= max(tm_x, STICK_HIT1)) return;       // P2895: it can still meet a player
	if (!bomb_measured) if (clienttype(p) == CLIENTTYPE_REAL) if (age < BOMB_HEAR) return;
	if (cvar("developer") >= 2) print(sprintf("bomb: %s missed, why %g, clicked %.3f, %s, behind %.3f, it landed %.3f\n", p.netname, p.bomb_hbwhy, p.bomb_swingat - off,
	                                          bomb_measured ? "measured" : "guessed", off, (bomb_st == BOMB_LATCH) ? bomb_latchat : 0));
	// a miss (one clicked inside a cooldown does not renew it)
	if (p.bomb_tried) if (p.bomb_swingat >= p.bomb_cool) if (p.bomb_batted != p.bomb_swingat)      // P2895: it hit a player
	{	// from the click: frame-proof; either side (P2494), a real attempt only; the swinger is told (P2497)
		p.bomb_cool = p.bomb_swingat + BOMB_SWING1 + BOMB_MISS;
		Bomb_Tell(p, BOMB_EV_COOL, rint((p.bomb_cool - time) * 10));
	}
	if (bomb_measured) p.bomb_offavg = p.bomb_offavg ? p.bomb_offavg + (off - p.bomb_offavg) * 0.3 : off;
	p.bomb_swingat = 0;
	Bomb_HBSend(p);
};
// The one it landed on has a swing in the air that can still count.
float(entity p) Bomb_Pending =
{
	local vector tm;
	if (!p.bomb_swingat || p.bomb_swingat < p.bomb_cool) return FALSE;
	tm = Bomb_TimingFor(p);
	return (p.bomb_swingat - Bomb_Off(p) + tm_y <= bomb_latchat + (bomb_measured ? 0.025 : 0.12));
};

// Test and practice bots (sv_cheats): face the other side and swing at a bomb in reach, bomb_bots of the time.
void(entity b) Bomb_Bot =
{
	local entity t, e;
	local float i, d, bd;
	if (!cvar("sv_cheats") || cvar("bomb_bots") <= 0 || !Battle_Alive(b) || time < b.bomb_botnext || b.btl_hold) return;
	if (bomb_st == BOMB_HELD)
	{
		if (bomb_who != b || btl_state == BTL_FREEZE || bomb_until - time > Bomb_ServeTime() - 0.8) return;
	}
	else
	{	// only one hunting its side (or anyone, in the warm-up)
		d = vlen(bomb_e.origin - Stick_Chest(b));
		bd = vlen(bomb_e.velocity - b.velocity);
		if (bomb_st != BOMB_LATCH) if (d - 25 > bd * BTL_CONTACT) return;       // Bomb_Timing's middle
		if (bomb_side) if (b.btl_team != bomb_side) return;
		if (b == bomb_by) if (time < bomb_straight) return;
	}
	b.bomb_botnext = time + 0.8;
	if (random() > cvar("bomb_bots")) return;
	t = world;
	bd = 999999;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		e = edict_num(i);
		if (!Battle_Alive(e) || e == b) continue;
		if (btl_state != BTL_WAIT) if (!Battle_Foe(b, e)) continue;
		d = vlen(e.origin - b.origin);
		if (d < bd) { bd = d; t = e; }
	}
	if (t)
	{
		b.v_angle = vectoangles(Stick_Chest(t) - Stick_Chest(b));
		b.v_angle_x = -b.v_angle_x;
		b.angles_y = b.v_angle_y;
	}
	// a bot faces it too: the target, turned no further than 80 degrees off the bomb
	if (bomb_st != BOMB_HELD)
	{
		d = vectoyaw(bomb_e.origin - Stick_Chest(b));
		bd = b.v_angle_y - d;
		bd -= 360 * floor((bd + 180) / 360);
		b.v_angle_y = b.angles_y = d + bound(-80, bd, 80);
	}
	b.stick_wlook = b.v_angle;
	b.stick_want = 1;
	b.stick_wantat = time;
	SV_StickFrame(b);
};

// A player who leaves or changes side: a bomb on them goes off (the hitter's knockout, the hitter's
// serve); nothing of theirs is credited to whoever takes the slot.
void(entity p) Bomb_Leave =
{
	local entity nx;
	p.bomb_swingat = p.bomb_cool = p.bomb_offavg = p.bomb_seenat = 0;
	if (!btl_bomb || !bomb_e) return;
	if (bomb_st == BOMB_HELD && bomb_who == p)
	{	// in a live round the other side serves, as if it had gone off; before it, their side
		nx = Bomb_NextServer((btl_state == BTL_WAIT || btl_ffa) ? 0 : ((btl_state == BTL_LIVE) ? 3 - bomb_hside : bomb_hside), p);
		if (!nx) nx = Bomb_NextServer(0, p);
		Bomb_Serve(nx);
	}
	if (bomb_st == BOMB_LATCH && bomb_who == p)
	{
		Battle_Send(BTL_EV_BOMB, BOMB_EV_BOOM, num_for_edict(p), bomb_by ? num_for_edict(bomb_by) : 0, bomb_e.origin, TRUE);
		if (bomb_by) if (bomb_by != p)
		{
			bomb_by.btl_knocks += 1;
			Battle_Pub(bomb_by);
			Battle_Send(BTL_EV_KO, num_for_edict(bomb_by), num_for_edict(p), 0, bomb_e.origin, TRUE);
		}
		bomb_st = 0;
		bomb_who = world;
		nx = world;
		if (bomb_by) if (bomb_by != p) if (Battle_Alive(bomb_by)) nx = bomb_by;
		if (!nx) nx = Bomb_NextServer((btl_state == BTL_WAIT || btl_ffa) ? 0 : 3 - p.btl_team, p);
		if (!nx) nx = Bomb_NextServer(0, p);
		Bomb_Serve(nx);
	}
	if (bomb_by == p) bomb_by = world;
	if (bomb_tgt == p) { bomb_tgt = world; bomb_pick = 0; }
	if (bomb_lock == p) bomb_lock = world;
};

// sv_cheats tests: `battle bomb` (state), `battle bombto <ent>` (serve it), `battle bombhit` (as a swing in reach)
float(entity p, string a) Bomb_Command =
{
	local float i, best;
	local vector o, dir;
	if (Battle_Is(a, "bomb"))
	{
		Battle_Tell(p, sprintf("bomb: state %g who %g by %g target %g side %g hits %g", bomb_st, num_for_edict(bomb_who),
		            num_for_edict(bomb_by), num_for_edict(bomb_tgt), bomb_side, bomb_hits));
		Battle_Tell(p, sprintf("bomb: speed %.0f, now %.0f, at %v left %.2f ghost %g", bomb_spd, bomb_e ? vlen(bomb_e.velocity) : 0, bomb_e.origin, bomb_until - time, bomb_ghost >= time));
		return TRUE;
	}
	if (!cvar("sv_cheats")) return FALSE;
	if (Battle_Is(a, "bombto"))
	{
		if (btl_bomb) if (stof(argv(2)) >= 1) if (stof(argv(2)) <= QP_NET_SLOTS) if (Battle_Alive(edict_num(stof(argv(2)))))
			Bomb_Serve(edict_num(stof(argv(2))));
		return TRUE;
	}
	if (Battle_Is(a, "bombpitch"))
	{	// tests: from where this was first used, the clearest way: the bomb at you from argv(2) units at argv(3) u/s, you
		// thrown at it at argv(4); argv(5) labels the line (tools: cl_bomb.qc bomb_test_swing clicks at a set lead)
		if (!btl_bomb || !Battle_Alive(p)) { print("bomb pitch: not now\n"); return TRUE; }
		if (bomb_thome == '0 0 0') bomb_thome = p.origin;
		setorigin(p, bomb_thome);
		o = Stick_Chest(p); best = -1; dir = '1 0 0';
		for (i = 0; i < 360; i += 15)
		{
			makevectors([0, i, 0]);
			tracebox(o, BOMB_MINS, BOMB_MAXS, o + v_forward * 1100, MOVE_NOMONSTERS, p);
			if (trace_fraction > best) { best = trace_fraction; dir = v_forward; }
		}
		i = min(stof(argv(2)), best * 1100 - 24);
		if (!bomb_e) Bomb_Make(o + dir * i);
		setorigin(bomb_e, o + dir * i);
		bomb_e.velocity = dir * -stof(argv(3));
		bomb_st = BOMB_FLY; bomb_who = bomb_by = world; bomb_side = 0;
		bomb_hits = stof(argv(6)); bomb_boost = stof(argv(7));        // the window under test
		bomb_spd = stof(argv(3)); bomb_hitat = time - 2; bomb_straight = bomb_seeat = bomb_bestat = time;
		bomb_tgt = bomb_lock = p; bomb_lockwarps = p.btl_warps; bomb_free = bomb_plan = bomb_ghost = bomb_wpat = bomb_seeck = bomb_aheadat = 0;
		bomb_best = 999999; bomb_pick = time + 0.15; bomb_acc = '0 0 0'; bomb_aheadf = 1;
		Bomb_HistReset();
		p.bomb_swingat = p.bomb_cool = 0; p.vbsp_nextshot = time;
		p.angles = p.v_angle = [0, vectoyaw(dir), 0]; p.fixangle = TRUE;
		p.velocity = dir * stof(argv(4)) + '0 0 90';
		p.flags = p.flags - (p.flags & FL_ONGROUND);
		p.effects = p.effects ^ ZONE_EF_TELEPORT_BIT;
		SV_TimerWarped(p);
		Bomb_Dirty();
		print(sprintf("bomb pitch: label %s from %.0f at %g, thrown at %g\n", argv(5), i, stof(argv(3)), stof(argv(4))));
		return TRUE;
	}
	if (Battle_Is(a, "bombgoto"))
	{	// tests: stand in the flying bomb's way, facing it, argv(2) units ahead (P2494)
		if (btl_bomb) if (bomb_st == BOMB_FLY) if (Battle_Alive(p))
		{
			setorigin(p, bomb_e.origin + ((vlen(bomb_e.velocity) > 1) ? normalize(bomb_e.velocity) : '1 0 0') * ((stof(argv(2)) > 0) ? stof(argv(2)) : 80) - [0, 0, p.maxs_z - 17]);
			p.velocity = '0 0 0';
			p.angles = vectoangles(bomb_e.origin - Stick_Chest(p));
			p.angles_x = 0;
			p.v_angle = p.angles;
			p.fixangle = TRUE;
			p.effects = p.effects ^ ZONE_EF_TELEPORT_BIT;
			SV_TimerWarped(p);
		}
		return TRUE;
	}
	if (Battle_Is(a, "bombhit"))
	{
		if (btl_bomb) if (bomb_st == BOMB_FLY || bomb_st == BOMB_LATCH || (bomb_st == BOMB_HELD && bomb_who == p)) Bomb_Hit(p);
		return TRUE;
	}
	return FALSE;
};

float(entity p) Bomb_On = { return bomb_e && bomb_st != BOMB_FLY && p == bomb_who; };

void() Bomb_Frame =
{
	local entity p;
	local float i;
	local vector a;
	if (!btl_bomb) return;
	Bomb_Cvars();
	if (btl_state == BTL_END) { if (bomb_e) Bomb_Remove(); return; }
	if (btl_state == BTL_WAIT && !bomb_e && time >= bomb_waitat)
	{	// warm-up: someone on a side has one
		bomb_waitat = time + 1;
		p = Bomb_NextServer(0, world);
		if (p) Bomb_Serve(p);
	}
	if (!bomb_e) return;
	for (i = 1; i <= QP_NET_SLOTS && bomb_st; i += 1)
	{
		p = edict_num(i);
		if (!Battle_Player(p)) continue;
		if (clienttype(p) == CLIENTTYPE_BOT) Bomb_Bot(p);
		if (p.bomb_swingat) Bomb_SwingCheck(p);
	}
	if (bomb_st == BOMB_HELD)
	{
		p = bomb_who;
		if (!Battle_Alive(p))
		{	// left or changed side: as Bomb_Leave (the other side in a live round), else anyone
			p = Bomb_NextServer((btl_state == BTL_WAIT || btl_ffa) ? 0 : ((btl_state == BTL_LIVE) ? 3 - bomb_hside : bomb_hside), bomb_who);    // as Bomb_Leave
			if (!p) p = Bomb_NextServer(0, bomb_who);
			Bomb_Serve(p);
			return;
		}
		setorigin(bomb_e, Bomb_Hand(p));
		// a swing clicked in time still meets it once the bat comes round
		// the server's countdown ends their lag before its own clicks could arrive; a swing clicked in time still meets it
		if (btl_state != BTL_FREEZE && time >= bomb_until + Bomb_Lag(p))
			if (!p.bomb_swingat || p.bomb_swingat - Bomb_Lag(p) > bomb_until) Bomb_Boom(p, world);
	}
	else if (bomb_st == BOMB_LATCH)
	{
		p = bomb_who;
		if (!Battle_Alive(p))
		{
			bomb_st = BOMB_FLY;
			bomb_who = world;
			bomb_pick = 0;
			bomb_acc = '0 0 0';     // P2493: not the last approach's steering on a bomb at rest
			bomb_free = 0;          // and it hunts, not flies on
		}
		else
		{
			setorigin(bomb_e, p.origin + bomb_off);
			if (time >= bomb_until) if (!Bomb_Pending(p)) Bomb_Boom(p, bomb_by);
		}
	}
	else if (bomb_st == BOMB_FLY)
	{
		if (time - bomb_hitat > BOMB_FUSE)
		{	// nobody hit it this long: it goes off on whoever it hunts, so running away does not pay
			if (bomb_tgt) if (Bomb_Huntable(bomb_tgt))
			{
				bomb_blast = bomb_e.velocity;
				setorigin(bomb_e, Stick_Chest(bomb_tgt));
				bomb_st = BOMB_LATCH;
				Bomb_Boom(bomb_tgt, bomb_by);
				return;
			}
			Battle_Send(BTL_EV_BOMB, BOMB_EV_FIZZLE, 0, 0, bomb_e.origin, TRUE);
			p = Bomb_NextServer(bomb_side, world);
			if (!p) p = Bomb_NextServer(0, world);
			Bomb_Serve(p);
			return;
		}
		a = bomb_e.origin;
		Bomb_Fly(frametime);
		p = Bomb_Reached(a, bomb_e.origin);
		if (p) { setorigin(bomb_e, bomb_reachpt); Bomb_Latch(p); }     // where it touched, not the step's end (P2497)
	}
	if (!bomb_e) return;
	bomb_hi = (bomb_hi + 1) % BOMB_HIST;
	bomb_hp[bomb_hi] = bomb_e.origin;
	bomb_ht[bomb_hi] = time;
	for (i = 0; i < QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i + 1);
		bomb_cp[i * BOMB_HIST + bomb_hi] = Battle_Player(p) ? Stick_Chest(p) : '0 0 0';
	}
	if (bomb_st != BOMB_HELD) if (time >= bomb_sendat) Bomb_Dirty();
};
