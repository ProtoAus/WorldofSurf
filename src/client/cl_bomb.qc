/*
  P2486 Bomb Surf, client: the winged bomb (it beeps faster the faster it goes, a flash each beep),
  its trail, the blast, the marker that finds it and the HUD's serve countdown, who has it and the
  incoming warning. State: the bomb entity (sv_bomb.qc Bomb_Send) and BTL_EV_BOMB events.
  The beep and the blast are pitched copies of shipped sounds: new sound files need a release.
*/
#define BOMB_TRAIL 48
#define BOMB_TRAILLIFE 0.5
#define BOMB_SPARKS 12
#define BOMB_BARTIME 1.1
.float bomb_st, bomb_who, bomb_by, bomb_tgt, bomb_side, bomb_ghost, bomb_hits, bomb_spd, bomb_left, bomb_serve, bomb_rx, bomb_errat, bomb_errhl;
.vector bomb_vel, bomb_err, bomb_loff;   // bomb_loff: a latched bomb's place on its victim's chest
.vector bomb_acc;                       // P2493: its steering at the last state, units/s^2
.float bomb_lok;                         // bomb_loff taken (it needs the victim's body)
entity bomb_cur;                // this frame's bomb, world with none (Bomb_Frame)
vector bomb_at, bomb_fw;        // where and which way it is drawn
float bomb_beepat, bomb_flash, bomb_wasst, bomb_washits;
entity bomb_snd;
vector bomb_tp[BOMB_TRAIL];
float bomb_tt[BOMB_TRAIL], bomb_tb[BOMB_TRAIL];
float bomb_ti, bomb_tnext;
float bomb_boomat, bomb_boomsz;
vector bomb_boompos;
vector bomb_spark[BOMB_SPARKS];
float bomb_coolat, bomb_cooluntil;  // P2497: your miss's recovery (BOMB_EV_COOL)
float bomb_latchrx, bomb_lgrace;    // it landed on you (as this client saw), and Bomb_LatchGrace then
float bomb_pbhold;                  // the shown flight's bounce hold (sv_bomb.qc bomb_bhold)
.float bomb_boost;                  // P2494: on fire this turn
// P2497: your own hit, shown the moment the bat meets it (Bomb_PredFrame), the server's path then taken over
float bomb_lswing, bomb_lclick, bomb_lseen;
vector bomb_ldir, bomb_fardir;  // Lex 23 Dec: the bomb from your chest at the click, and when it was last BOMB_FACENEAR away (Bomb_InFront)
float bomb_seensw;              // the swing last looked at (its cltime)
float bomb_pred, bomb_predat, bomb_predhits, bomb_predserve;
float bomb_led, bomb_ledhits, bomb_ledat, bomb_ledlead;    // after the server's own: its flight run on ahead by your round trip (Bomb_SimReseed)
float bomb_psimt, bomb_perrat;
vector bomb_perr;
vector bomb_predfrom, bomb_predvel;
float bomb_pspd, bomb_pstraight, bomb_ptgt, bomb_pstep;     // the shown flight, run as sv_bomb.qc Bomb_Fly does its first part
vector bomb_ppos;
float bomb_hitrx;               // when this client saw the bomb last hit or served (its air time, for the shown hit's speed)
float bomb_dfl;                 // DRAWFLAG_VIEWMODEL while the held bomb is drawn in first person
string bomb_polysh;             // P2530: the shader Bomb_Quad/Bomb_Wing draw with ("", or Bomb_GlowPass's mask)
float bomb_page, bomb_hitst;    // P2791: how long the shown flight has flown (Bomb_AirSpeed), and the server's time of your hit
vector bomb_veye, bomb_vdir;    // P2792: this frame's eye and the way to the bomb from it (Bomb_Veil)
float bomb_vlen;
#ifndef DRAWFLAG_VIEWMODEL
#define DRAWFLAG_VIEWMODEL 0x4000   // P2471: drawn last in the gun's depth range; older engines ignore it
#endif

void() Bomb_Init =
{
	registercvar("bomb_test_swing", "0");      // P2497 tests: see Bomb_TestInput
	registercvar("bomb_test_turn", "0");       // tests: that player clicks looking this many degrees off the bomb
	registercvar("hud_bomb_aura", "1", CVAR_ARCHIVE);     // P2530: the glow round the bomb, seen through walls
	precache_sound("ftesurf/board_bell.wav");
	precache_sound("ragman/impact1.wav");
	precache_sound("ragman/impact2.wav");
	precache_sound("ragman/spark1.wav");
	precache_sound("winter/thunder-out.wav");
};

string(float slot1) Bomb_Name = { return (slot1 < 1) ? "" : getplayerkeyvalue(slot1 - 1, "name"); };

// A player's chest where the server's Stick_Chest (origin + maxs_z - 17) puts it, on this lobby's
// hull (as QP_Refresh reads it); yours predicted. bomb_okorg FALSE with no body to read.
// Lex 23 Dec: the bomb's clock. Each state says when the server sent it; the bomb is drawn at one smoothed delay behind
// those, not from when a packet happened to land (jitter shook it back and forth). Bomb_Seen: the moment drawn now.
float bomb_arrival;             // this frame's time to contact, shared by the bar and local prediction
float bomb_touchat;             // the drawn bomb first met your hull (Bomb_Seen's clock), 0 not yet
float bomb_clk, bomb_clkat, bomb_off;           // server time - cltime; its last sample; the server's word on your swings' delay
.float bomb_stamp, bomb_dmin, bomb_landed;      // sent at (0: an old recording's), how far back it may be drawn, when it landed
void(float stamp) Bomb_Clock =
{
	local float o;
	o = stamp - cltime;
	if (!bomb_clkat || cltime - bomb_clkat > 2 || cltime < bomb_clkat || fabs(o - bomb_clk) > 0.4) bomb_clk = o;
	else bomb_clk += (o - bomb_clk) * 0.1;
	bomb_clkat = cltime;
};
float(entity b) Bomb_Ahead =
{
	if (!b.bomb_stamp) return bound(0, time - b.bomb_rx, 0.2);
	return bound(b.bomb_dmin, cltime + bomb_clk - b.bomb_stamp, 0.3);
};
float() Bomb_Seen =
{
	if (bomb_cur) if (bomb_cur.bomb_st == BOMB_FLY) return bomb_cur.bomb_stamp + Bomb_Ahead(bomb_cur);
	return cltime + bomb_clk;
};
float bomb_okorg;
vector(vector org, float duck) Bomb_ChestAt =
{
	local float h;
	h = qp_centered ? (duck ? 36 : 72) : serverkeyfloat(duck ? "pm_duckheight" : "pm_standheight");
	if (h <= 0) h = duck ? 45 : 62;
	return QP_Feet(org, duck) + [0, 0, h - 17];
};
vector(float slot1) Bomb_Chest =
{
	local entity body;
	bomb_okorg = TRUE;
	if (slot1 == player_localnum + 1) return Bomb_ChestAt(pmove_org, (getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED) != 0);
	body = Body_Find(slot1 - 1);
	if (body) return Bomb_ChestAt(body.pb_rorg, (body.pb_rfl & PBF_DUCKED) != 0);
	bomb_okorg = FALSE;
	return '0 0 0';
};

// Your chest where the server had it at the moment the bomb is drawn at. You are ahead of the bomb by your whole round trip,
// so a bomb closing on a moving player was drawn that far off them until it had landed.
#define BOMB_ME 112
vector bomb_mep[BOMB_ME], bomb_mev[BOMB_ME];
float bomb_met[BOMB_ME], bomb_mei;
void() Bomb_MeRecord =
{
	if (cltime - bomb_met[bomb_mei] < 0.008 && cltime >= bomb_met[bomb_mei]) return;
	bomb_mei = (bomb_mei + 1) % BOMB_ME;
	bomb_mep[bomb_mei] = Bomb_Chest(player_localnum + 1);
	bomb_mev[bomb_mei] = pmove_vel;
	bomb_met[bomb_mei] = cltime;
};
vector(__out vector vel) Bomb_MeThen =
{
	local float i, k, j, t, f;
	vel = pmove_vel;
	t = cltime - (bomb_off ? bomb_off : bound(0, stof(getplayerkeyvalue(player_localnum, "ping")) * 0.001, 0.6) + 0.05);
	for (i = 0; i < BOMB_ME; i += 1)
	{
		k = (bomb_mei + BOMB_ME - i) % BOMB_ME;
		if (bomb_met[k] > t || !bomb_met[k]) continue;
		if (!i) { vel = bomb_mev[k]; return bomb_mep[k]; }
		j = (k + 1) % BOMB_ME;
		f = bound(0, (t - bomb_met[k]) / max(0.001, bomb_met[j] - bomb_met[k]), 1);
		vel = bomb_mev[k] + (bomb_mev[j] - bomb_mev[k]) * f;
		return bomb_mep[k] + (bomb_mep[j] - bomb_mep[k]) * f;
	}
	return Bomb_Chest(player_localnum + 1);
};
// So one that hunts you is drawn beside you as it was beside you then, eased in as it closes.
vector(entity b, vector at) Bomb_ToMe =
{
	local vector then, d, vel;
	if (!b.bomb_stamp || b.bomb_tgt != player_localnum + 1 || Spec_Active()) return at;
	then = Bomb_MeThen(vel);
	d = Bomb_Chest(player_localnum + 1) - then;
	if (vlen(d) > 2500) return at;
	return at + d * RM_Ease((1900 - vlen(at - then)) / 1300);
};
// On the click clock, before visual correction or the easing towards the predicted player.
vector(entity b, float dt) Bomb_Flight =
{
	local vector c;
	c = b.origin + b.bomb_vel * dt + b.bomb_acc * (0.5 * dt * dt);
	if (dt > 0.02) if (!b.bomb_ghost) { traceline(b.origin, c, MOVE_NOMONSTERS, world); c = trace_endpos; }
	return c;
};

// Seconds until it lands on you (sv_bomb.qc Bomb_Reached: your hull and 9 round it), on the same clock, below 0 once it
// is inside; 99 if it is not coming.
float(entity b, vector at) Bomb_Arrives =
{
	local vector d, n, c, then, vel, rel;
	local float v, h, e, dt;
	c = Bomb_Chest(player_localnum + 1);
	h = (c - QP_Feet(pmove_org, (getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED) != 0)) * '0 0 1' + 17;
	rel = b.bomb_vel - pmove_vel;
	if (b.bomb_stamp && b.bomb_tgt == player_localnum + 1)
	{	// At 3200 u/s a cosmetic 160-unit correction costs the whole late-combo super window.
		// Compare the flight and our motion at the same instant, not today's velocity a round trip later.
		then = Bomb_MeThen(vel);
		if (vlen(c - then) <= 2500)
		{
			dt = Bomb_Ahead(b);
			at = Bomb_Flight(b, dt);
			c = then;
			rel = b.bomb_vel + b.bomb_acc * dt - vel;
		}
	}
	d = c + [0, 0, 17 - h * 0.5] - at;
	n = normalize(d);
	v = rel * n;
	if (v < 50) return 99;
	e = min(25 / max(0.01, fabs(n_x)), 25 / max(0.01, fabs(n_y)), (h * 0.5 + 9) / max(0.01, fabs(n_z)));
	return (vlen(d) - e) / v;
};

// As the server's Bomb_Hand for a held bomb; a flying one runs on from its last state.
vector(entity b) Bomb_Pos =
{
	local float dt;
	local vector c, ang;
	local entity body;
	if (b.bomb_st == BOMB_HELD)
	{
		c = Bomb_Chest(b.bomb_who);
		if (!bomb_okorg) return b.origin;
		if (b.bomb_who == player_localnum + 1) ang = getproperty(VF_CL_VIEWANGLES);
		else { body = Body_Find(b.bomb_who - 1); ang = body.pb_rang; }
		makevectors([0, ang_y, 0]);
		tracebox(c, '-7 -7 -7', '7 7 7', c + v_forward * BOMB_HAND_FWD + v_up * BOMB_HAND_UP, MOVE_NOMONSTERS, world);   // short of a wall, as the server
		return trace_endpos;
	}
	if (b.bomb_st == BOMB_LATCH)
	{	// on the victim as they move, between the 20 Hz updates: its place on them, taken once there is a body
		c = Bomb_Chest(b.bomb_who);
		if (!bomb_okorg) return b.origin;
		if (!b.bomb_lok)
		{
			b.bomb_loff = b.origin - c;
			b.bomb_loff = [bound(-30, b.bomb_loff_x, 30), bound(-30, b.bomb_loff_y, 30), bound(-60, b.bomb_loff_z, 30)];    // Bomb_Reached's box about the chest
			b.bomb_lok = TRUE;
		}
		return c + b.bomb_loff;
	}
	if (bomb_pred || bomb_led) return bomb_ppos + bomb_perr * pow(0.5, (time - bomb_perrat) / 0.08);    // P2497: your hit's flight (Bomb_SimAdvance)
	if (b.bomb_st == BOMB_FLY)
	{	// run on from the last state (20 Hz) along its curve (P2493), not through a wall
		dt = Bomb_Ahead(b);
		c = Bomb_Flight(b, dt);
		return Bomb_ToMe(b, c + b.bomb_err * pow(0.5, (time - b.bomb_errat) / max(0.03, b.bomb_errhl)));
	}
	return b.origin;
};

// ---- P2497: your hit, shown when the bat meets it ---------------------------------------------------------
// The server judges a swing where its swinger saw the bomb (Bomb_SwingCheck: their round trip back), so this
// client can call its own first, by the same rules: a click (Bomb_InputFrame), then in the contact phase the
// bomb as drawn in reach, in front, in sight -> a flight off the bat now. The server's hit takes
// over (Bomb_PredNet, a round trip ahead at first, eased); if it never comes, the drawn bomb goes back.
float(float slot1) Bomb_Ping = { return bound(0, stof(getplayerkeyvalue(slot1 - 1, "ping")) * 0.001, 0.6); };

// CSQC_Input_Frame's: your swings as the server starts them (button0 or button3, one a STICK_SWING).
void() Bomb_InputFrame =
{
	local float me;
	if (wp_swingat == bomb_seensw) return;
	bomb_seensw = wp_swingat;
	if (!wp_swingat)
	{	// taken back (WP_SwingCancel): the server never swung, so its hit is not coming either
		bomb_lclick = 0;
		if (bomb_pred) { bomb_pred = FALSE; if (cvar("developer") >= 2) print("bomb: shown hit taken back with its swing\n"); }
		return;
	}
	me = player_localnum + 1;
	if (!btl_bomb || Battle_OutOf(me - 1) || !Battle_TeamOf(me - 1) || btl_state == BTL_FREEZE) return;
	bomb_lswing = bomb_lclick = time - (cltime - wp_swingat);   // P2504: the predicted swing's own click (WP_SwingInputFrame)
	bomb_lseen = Bomb_Seen() - (cltime - wp_swingat);           // as the click's sview event said it
	bomb_ldir = bomb_at - Bomb_Chest(me);
	if (vlen(bomb_ldir) < BOMB_FACENEAR) bomb_ldir = bomb_fardir;
};

// What the server will count, as far as this client can see it (super hits are left to the server).
float(entity b) Bomb_PredOK =
{
	local float me, age, r;
	local vector c, d, tm;
	me = player_localnum + 1;
	age = cltime - bomb_seensw;     // not `time`: that shakes with the packets
	if (age < BOMB_SWING0 || bomb_lclick < bomb_cooluntil) return FALSE;
	if (b.bomb_st == BOMB_HELD) return b.bomb_who == me;
	tm = Bomb_Timing(b.bomb_hits, b.bomb_boost, (b.bomb_st == BOMB_LATCH) ? bomb_lgrace : 0);
	if (age < tm_z || age > tm_x) return FALSE;
	if (b.bomb_st == BOMB_LATCH)
	{	// shown only if the server will take it (it heard the hit and then the blast): clicked before this much after the landing
		if (b.bomb_who != me) return FALSE;
		if (b.bomb_stamp) { if (bomb_lseen + tm_y + 0.01 > b.bomb_landed) return FALSE; }
		else if (bomb_lclick > bomb_latchrx - tm_y) return FALSE;
	}
	else if (b.bomb_st != BOMB_FLY) return FALSE;
	// it touched you first: too late, as the server will say (10 ms spare: a hit shown and then refused is the worse one)
	if (bomb_touchat) if (bomb_lseen + tm_y + 0.01 > bomb_touchat) return FALSE;
	if (b.bomb_side) if (Battle_TeamOf(me - 1) != b.bomb_side) return FALSE;
	if (btl_ffa) if (b.bomb_by == me) if (b.bomb_st == BOMB_FLY) return FALSE;      // P2796: your own again, a super hit: the server's
	if (b.bomb_by == me) if (b.bomb_st == BOMB_FLY) if (b.bomb_vel * (Bomb_Chest(me) - bomb_at) < 0) return FALSE;   // yours, going away
	if (b.bomb_by == me) if (b.bomb_st == BOMB_FLY) if (time < bomb_hitrx + 0.3) return FALSE;   // the swing that sent it (HB_SW_OWN); the eased path can sit inside reach
	c = Bomb_Chest(me);
	r = btl_reach ? btl_reach : 100;
	d = bomb_at - c;
	if (vlen(d) > r) return FALSE;
	if (!Bomb_InFront(bomb_ldir, wp_swinglook, 4 + 0.04 * vlen(bomb_ldir))) return FALSE;     // a little inside the server's half circle
	if (b.bomb_st == BOMB_LATCH) return TRUE;
	traceline(c, bomb_at, MOVE_NOMONSTERS, world);
	return trace_fraction >= 1;
};

// Battle_InputFrame only: a predicted baseball whack (Stick_SoundEvent skips its echo).
void(vector pos) Bomb_PredCrack =
{
	local float vol;
	RM_StickHit(pos);
	btl_predhitat = time;
	vol = bound(0, cvar("cl_weapon_sfx"), 1);
	if (!vol) return;
	if (!stick_sndready)
	{
		stick_sndready = TRUE;
		stick_crack_bat = Stick_SoundFile("ragman/crack_bat.wav");
		stick_crack_wood = Stick_SoundFile("ragman/crack_wood.wav");
		stick_crack_stick = Stick_SoundFile("ragman/crack_stick.wav");
		precache_sound("ragman/swing.wav");
	}
	Stick_Play(pos, stick_crack_bat, vol, 0.8, 1.02, 1.08);
};

// The player Bomb_Aimed would follow: of the hunted, the nearest the line in bomb_cone, in sight (slot+1).
float(vector o, vector dir, float side, float me) Bomb_PredAimed =
{
	local float i, c, d, sc, bs, best, cmin;
	local vector p;
	cmin = cos((btl_bcone ? btl_bcone : 30) * 0.0174533);
	best = 0; bs = 999999;
	for (i = 0; i < QP_NET_SLOTS; i += 1)
	{
		if (!strlen(getplayerkeyvalue(i, "name")) || Battle_OutOf(i) || !Battle_TeamOf(i) || i + 1 == me) continue;
		if (side) if (Battle_TeamOf(i) != side) continue;
		p = Bomb_Chest(i + 1);
		if (!bomb_okorg) continue;
		d = vlen(p - o);
		if (d < 1 || d > 4000) continue;
		c = normalize(p - o) * dir;
		if (c < cmin) continue;
		traceline(o, p, MOVE_NOMONSTERS, world);
		if (trace_fraction < 1) continue;
		sc = (1 - c) * 4000 + d * 0.25;
		if (sc < bs) { bs = sc; best = i + 1; }
	}
	return best;
};

void(entity b) Bomb_PredHit =
{
	local vector ang;
	local float me, mx;
	me = player_localnum + 1;
	ang = getproperty(VF_CL_VIEWANGLES);
	ang_x = bound(-60, ang_x, 50);
	makevectors(ang);
	bomb_predserve = (b.bomb_st == BOMB_HELD);
	// the server's speed: a serve's own; a return's, times the gain (P2791: nothing of what the air added)
	mx = btl_bmax ? btl_bmax : 3200;
	bomb_pspd = bomb_predserve ? b.bomb_spd : min(mx, b.bomb_spd * (btl_bgain ? btl_bgain : 1.2));
	bomb_page = 0;
	bomb_pred = TRUE;
	bomb_predat = time;
	bomb_predhits = b.bomb_hits;
	bomb_predfrom = bomb_ppos = bomb_at;
	bomb_predvel = v_forward * (bomb_pspd + max(0, pmove_vel * v_forward) * 0.3);
	bomb_psimt = 0;
	bomb_pstraight = 0.3;           // sim time
	bomb_perr = '0 0 0';
	bomb_pstep = time;
	bomb_ptgt = Bomb_PredAimed(bomb_at, v_forward, (btl_state == BTL_WAIT || btl_ffa) ? 0 : 3 - Battle_TeamOf(me - 1), me);
	bomb_lclick = 0;
	bomb_beepat = 0;
	Bomb_PredCrack(bomb_at);    // P2794 (Lex: "snappy"): now, not a round trip later; Stick_SoundEvent skips its echo
	if (cvar("developer") >= 2) print(sprintf("bomb: shown hit at %.0f, speed %.0f, %.3f after the click, follows %g, aim %v\n", vlen(bomb_at - Bomb_Chest(me)), bomb_pspd, time - bomb_lswing, bomb_ptgt, ang));
};

// Your hit's flight, dt on, by the server's rules (sv_bomb.qc Bomb_Fly): straight for bomb_pstraight of sim time,
// then its steering at the followed player (the lead, the harder last stretch, Reynolds capped at bomb_turn speeds
// a second), a wall ahead curved along, sliding on a touch. No waypoints or tunnels.
void(float dt) Bomb_SimAdvance =
{
	local float s, k, d, i, left;
	local vector v, want, aim, steer, o, n;
	local entity e;
	if (dt <= 0) return;
	bomb_psimt += dt;
	o = bomb_ppos;
	v = bomb_predvel;
	if (vlen(v) < 1) return;        // stopped head on at a wall: the server says where from here
	bomb_page += dt;
	s = min((btl_bmax ? btl_bmax : 3200) * BOMB_CHASEMAX, bomb_pspd + Bomb_AirSpeed(bomb_page, btl_bcreep, btl_bchase, btl_bchasew));
	k = btl_bturn ? btl_bturn : 2.6;
	want = (vlen(v) > 1) ? normalize(v) : '0 0 1';
	if (bomb_psimt >= bomb_pstraight) if (bomb_ptgt) if (time >= bomb_pbhold)
	{
		aim = Bomb_Chest(bomb_ptgt);
		if (bomb_okorg)
		{
			d = vlen(aim - o);
			e = Body_Find(bomb_ptgt - 1);
			if (e) aim += e.pb_mvel * (min(0.4, d / max(1, s)) * 0.6);
			want = normalize(aim - o);
			k *= 1 + 2 * bound(0, (320 - d) / 240, 1);
		}
	}
	if (vlen(v) > 1) if (bomb_ptgt)
	{	// as Bomb_Fly: a wall ahead within 0.35 s is curved along, harder the nearer (short of a followed player); hunting nobody it bounces
		d = vlen(v) * 0.35;
		if (bomb_ptgt) { aim = Bomb_Chest(bomb_ptgt); if (bomb_okorg) d = min(d, max(0, vlen(aim - o) - 24)); }
		if (d > 8)
		{
			tracebox(o, '-7 -7 -7', '7 7 7', o + normalize(v) * d, MOVE_NOMONSTERS, world);
			if (!trace_startsolid) if (trace_fraction < 1)
			{
				n = trace_plane_normal;
				if (want * n < 0)
				{
					steer = want - n * (want * n);
					if (vlen(steer) < 0.2) { steer = normalize(v); steer = steer - n * (steer * n); }
					if (vlen(steer) > 0.05) want = normalize(steer);
				}
				k = max(k, (btl_bturn ? btl_bturn : 2.6) * (1 + 3 * (1 - trace_fraction)));
			}
		}
	}
	steer = want * s - v;
	k *= s * dt;
	if (vlen(steer) > k) steer = normalize(steer) * k;
	v += steer;
	left = dt;
	for (i = 0; i < 3 && left > 0; i += 1)
	{
		tracebox(o, '-7 -7 -7', '7 7 7', o + v * left, MOVE_NOMONSTERS, world);
		if (trace_startsolid || trace_allsolid) { o += v * left; break; }
		o = trace_endpos;
		if (trace_fraction >= 1) break;
		n = trace_plane_normal;
		if (v * n < 0)
		{	// a bounce, as Bomb_Fly
			v = (v - n * (2 * (v * n))) * BOMB_BOUNCE;
			bomb_pbhold = time + BOMB_BOUNCEHOLD;      // wall time: Bomb_SimReseed restarts the sim clock
		}
		left *= 1 - trace_fraction;
	}
	bomb_ppos = o;
	bomb_predvel = v;
};

// The server's state of your hit, run on by your round trip (where it is by now, as your shown hit put it): the
// drawn flight eases onto it. On the server's own hit and each update after it, until someone else hits it.
void(entity b) Bomb_SimReseed =
{
	local vector before;
	local float left, st;
	before = bomb_ppos + bomb_perr * pow(0.5, (time - bomb_perrat) / 0.08);
	bomb_ppos = b.origin;
	bomb_predvel = b.bomb_vel;
	bomb_pspd = b.bomb_spd * (b.bomb_boost ? 1.5 : 1);
	bomb_page = b.bomb_stamp ? max(0, b.bomb_stamp - bomb_hitst) : max(0, time - bomb_ledat);     // P2791: how long the server has flown it
	bomb_psimt = 0;
	bomb_pstraight = max(0, 0.3 - (time - bomb_ledat));
	bomb_ptgt = b.bomb_tgt;         // the server's word on who it hunts (none: it flies on as hit)
	for (left = bomb_ledlead; left > 0.0001; left -= st)
	{
		st = min(0.05, left);
		Bomb_SimAdvance(st);
	}
	bomb_psimt = 0;
	bomb_pstraight = max(0, 0.3 - (time - bomb_ledat) - bomb_ledlead);
	bomb_perr = before - bomb_ppos;
	bomb_perrat = time;
	if (vlen(bomb_perr) > 1200) bomb_perr = '0 0 0';
};

// Each frame: start one, or give one up the server never confirmed.
void(entity b) Bomb_PredFrame =
{
	if (bomb_pred || bomb_led)
	{
		Bomb_SimAdvance(min(0.1, time - bomb_pstep));
		bomb_pstep = time;
		if (bomb_led) return;          // until someone else's hit, a latch or a blast (Bomb_PredNet, Bomb_Event)
		if (time - bomb_predat > Bomb_Ping(player_localnum + 1) + 0.35)
		{	// the server did not count it: back to where it really is
			bomb_pred = FALSE;
			btl_predhitat = 0;
			if (cvar("developer") >= 2) print("bomb: shown hit not confirmed\n");
		}
		return;
	}
	if (!bomb_lclick) return;
	if (time - bomb_lclick > BOMB_SWING1) { bomb_lclick = 0; return; }
	if (Bomb_PredOK(b)) Bomb_PredHit(b);
};

// Bomb_Net's, while one is shown: the server's own hit takes over -- its state run on ahead by your round trip
// (Bomb_SimReseed), every update, until someone else hits it, latches or it goes off.
float(entity b) Bomb_InView;
void(entity b, vector was, float washits) Bomb_PredNet =
{
	local float me, back;
	me = player_localnum + 1;
	if (bomb_pred)
	{
		if (b.bomb_st == BOMB_FLY && b.bomb_by == me && (b.bomb_hits != bomb_predhits || bomb_predserve))
		{
			bomb_pred = FALSE;
			bomb_led = TRUE;
			bomb_ledhits = b.bomb_hits;
			bomb_ledat = time;
			bomb_hitst = b.bomb_stamp;      // sent the frame it was hit
			bomb_ledlead = Bomb_Ping(me);
			Bomb_SimReseed(b);
			if (cvar("developer") >= 2) print(sprintf("bomb: shown hit confirmed after %.3f, %.0f off, lead %.3f\n", time - bomb_predat, vlen(bomb_perr), bomb_ledlead));
			return;
		}
		if (b.bomb_hits != bomb_predhits) if (b.bomb_by != me) bomb_pred = FALSE;    // someone else got there first
		return;
	}
	// P2794: it comes back at you (alone in the warm-up, off a wall): drawn a round trip ahead it had flown through you while the
	// server, which judges your next swing where the click clock has it, still had it in front. The lead runs out on its way.
	back = FALSE;
	if (b.bomb_st == BOMB_FLY && b.bomb_tgt == me)
	{
		bomb_ledlead -= min(0.1, time - bomb_perrat) * 0.6;
		if (bomb_ledlead <= 0.01 || Bomb_Arrives(b, b.origin) < 0.25) back = TRUE;
	}
	if (b.bomb_st == BOMB_FLY && b.bomb_by == me && b.bomb_hits == bomb_ledhits && !back)
	{
		Bomb_SimReseed(b);
		if (cvar("developer") >= 3) print(sprintf("bomb: run on, %.0f off\n", vlen(bomb_perr)));
		return;
	}
	// someone else's hit, a latch, a blast: the plain drawn path again, eased from where yours was
	bomb_led = FALSE;
	b.bomb_err = '0 0 0';
	if (b.bomb_st == BOMB_FLY)
	{
		b.bomb_err = was - Bomb_Pos(b);
		b.bomb_errat = time;
		b.bomb_errhl = 0.08;
		if (vlen(b.bomb_err) > 1200) b.bomb_err = '0 0 0';
	}
};

void(float steer) Bomb_Net =
{
	local vector was, was_vel;
	local float st, fly, was_who, was_hits;
	fly = (self.bomb_st == BOMB_FLY);
	was_vel = self.bomb_vel;
	was = (fly || bomb_pred) ? Bomb_Pos(self) : self.origin;
	self.classname = "btl_bomb";
	was_who = self.bomb_who;
	st = readbyte();
	self.bomb_who = readbyte();
	self.bomb_by = readbyte();
	self.bomb_tgt = readbyte();
	self.bomb_side = readbyte();
	self.bomb_ghost = (self.bomb_side & 4) != 0;
	self.bomb_boost = (self.bomb_side & 8) != 0;
	self.bomb_side = self.bomb_side & 3;
	was_hits = self.bomb_hits;
	self.bomb_hits = readbyte();
	if (self.bomb_hits != was_hits || (st == BOMB_FLY && self.bomb_st == BOMB_HELD)) bomb_hitrx = time;   // P2497
	self.origin_x = readfloat(); self.origin_y = readfloat(); self.origin_z = readfloat();
	self.bomb_vel_x = readshort(); self.bomb_vel_y = readshort(); self.bomb_vel_z = readshort();
	self.bomb_acc = '0 0 0';
	if (steer) { self.bomb_acc_x = readshort() * 4; self.bomb_acc_y = readshort() * 4; self.bomb_acc_z = readshort() * 4; }
	self.bomb_spd = readshort();
	self.bomb_left = readshort() * 0.001;
	self.bomb_serve = readbyte() * 0.1;
	self.bomb_rx = time;
	self.bomb_stamp = self.bomb_landed = 0;
	if (steer == 2)
	{
		self.bomb_stamp = readfloat();
		self.bomb_landed = readfloat();
		bomb_off = readbyte() * 0.004;
		Bomb_Clock(self.bomb_stamp);
		// drawn back before its state only along the same flight
		self.bomb_dmin = (fly && st == BOMB_FLY && self.bomb_hits == was_hits) ? -0.12 : 0;
	}
	if (st != BOMB_LATCH || self.bomb_st != BOMB_LATCH || self.bomb_who != was_who) self.bomb_lok = FALSE;     // Bomb_Pos takes its place on the victim
	if (st == BOMB_LATCH) if (self.bomb_st != BOMB_LATCH || self.bomb_who != was_who) if (self.bomb_who == player_localnum + 1)
	{	// sv_bomb.qc Bomb_Latch: a click counts up to its round trip + grace after it landed, i.e. this long after seeing it
		bomb_latchrx = time;
		bomb_lgrace = Bomb_LatchGrace(vlen(was_vel - pmove_vel));
		if (cvar("developer") >= 2) print(sprintf("bomb: it reached you closing %.0f, a click shows up to %.3f from here\n", vlen(was_vel - pmove_vel), 0.05 + bomb_lgrace));
	}
	self.bomb_st = st;
	self.drawmask = 0;
	self.bomb_err = '0 0 0';
	if (fly && st == BOMB_FLY)
	{	// the drawn path eases onto the new state instead of jumping, unless it bounced
		self.bomb_err = '0 0 0';
		if (!bomb_pred) self.bomb_err = was - Bomb_Pos(self);      // the new state as it is drawn now (a lead included)
		self.bomb_errat = time;
		if (cvar("bomb_debug")) print(sprintf("bomb: drawn %.1f off at the update\n", vlen(self.bomb_err)));
		if (vlen(self.bomb_err) > max(160, vlen(self.bomb_vel) * 0.12)) self.bomb_err = '0 0 0';
	}
	self.bomb_errhl = 0.03;
	if (bomb_pred || bomb_led) Bomb_PredNet(self, was, was_hits);
};

// The side it hunts: a held bomb, the server's other side.
float(entity b) Bomb_Hunts =
{
	if (b.bomb_st == BOMB_HELD) return (btl_state == BTL_WAIT || btl_ffa) ? 0 : 3 - Battle_TeamOf(b.bomb_who - 1);
	return b.bomb_side;
};
// Its colour: the hunted side's; P2796: in a free for all that of whoever it is after, or gold.
vector(entity b) Bomb_Ink =
{
	local float w;
	if (!b) return Battle_Ink(0);
	if (!btl_ffa) return Battle_Ink(Bomb_Hunts(b));
	w = (b.bomb_st == BOMB_FLY) ? (bomb_pred ? bomb_ptgt : b.bomb_tgt) : ((b.bomb_st == BOMB_LATCH) ? b.bomb_who : 0);
	return w ? Battle_SlotInk(w - 1) : '1 0.78 0.3';
};

// P2792 (Lex: "the bomb/player trail always rendered in front of the bomb"): trails are drawn after every solid thing, so
// those running from you to the bomb lay over it. Bomb_VeilSet once a frame; Bomb_Veil: 0 for a point that would cover the
// bomb (nearer than it, on its outline as seen), 1 for any other. Points behind it are hidden by its own depth.
void() Bomb_VeilSet =
{
	bomb_vlen = 0;
	if (!bomb_cur || Bomb_InView(bomb_cur)) return;
	bomb_veye = getproperty(VF_ORIGIN);
	bomb_vdir = bomb_at - bomb_veye;
	bomb_vlen = vlen(bomb_vdir);
	bomb_vdir = normalize(bomb_vdir);
};
float(vector p) Bomb_Veil =
{
	local float k, side;
	if (!bomb_vlen) return 1;
	p -= bomb_veye;
	k = p * bomb_vdir;
	if (k >= bomb_vlen - 6 || k <= 1) return 1;
	side = vlen(p - bomb_vdir * k) * bomb_vlen / k;     // how far off its middle, at its distance
	if (side > 42) return 1;
	return max(bound(0, (side - 22) / 20, 1), 1 - bound(0, (bomb_vlen - 6 - k) / 20, 1));
};

float(entity b) Bomb_Gap =
{
	local float k, d;
	local vector c;
	if (b.bomb_st == BOMB_LATCH) return 0.06;
	if (b.bomb_st == BOMB_HELD)
	{
		if (btl_state == BTL_FREEZE) return 0.9;
		k = bound(0, (b.bomb_left - (time - b.bomb_rx)) / max(1, b.bomb_serve), 1);
		return 0.09 + 0.55 * k;
	}
	k = 0.75 * pow(800 / max(300, (b.bomb_st == BOMB_FLY) ? vlen(b.bomb_vel) : b.bomb_spd), 1.7);
	if (b.bomb_tgt)
	{	// closing in: quicker still
		c = Bomb_Chest(b.bomb_tgt);
		d = vlen(c - bomb_at);
		if (bomb_okorg) if (d < 500) k *= 0.4 + 0.6 * d / 500;
	}
	return bound(0.06, k, 0.8);
};

// P2903 (Lex: "a basic doppler effect for the bomb ... subtle, you can hear it"): its beeps rise as it nears your ear and
// fall as it leaves, by the speed the gap closes at: 1.14 at 2000 u/s towards you, 0.89 away (sound at 16000 u/s: the real
// 13500 was a little much), never past 1.22 or 0.84. The emitter flies with it, so the beep comes from where it is; with
// s_doppler on the mixer sets the rate itself, and Stick_Doppler has it set ours.
entity bomb_beeper;
float bomb_dopd, bomb_dopv, bomb_dopat, bomb_beepbase;
float() Bomb_Doppler = { return bound(0.84, 1 / (1 - bound(-8000, bomb_dopv, 8000) / 16000), 1.22); };
// Once the view is final.
void() Bomb_DopplerFrame =
{
	local float d, dt, v;
	d = vlen(bomb_at - SurfSfx_EarOrigin());
	dt = cltime - bomb_dopat;
	if (dt > 0)
	{
		v = (bomb_dopd - d) / dt;
		if (dt > 0.25 || bomb_cur.bomb_st != BOMB_FLY) bomb_dopv = 0;
		else if (fabs(v) < 8000) bomb_dopv += (v - bomb_dopv) * (1 - pow(0.5, dt / 0.06));     // else a cut or a new camera
	}
	bomb_dopd = d;
	bomb_dopat = cltime;
	if (!bomb_beeper) return;
	setorigin(bomb_beeper, bomb_at);
	bomb_beeper.stick_pitch = bomb_beepbase * Bomb_Doppler();
	Stick_Doppler(bomb_beeper);
};
void(entity b) Bomb_Beep =
{
	bomb_flash = time;
	if (!bomb_beeper) bomb_beeper = spawn();
	setorigin(bomb_beeper, bomb_at);
	bomb_beepbase = ((b.bomb_st == BOMB_FLY) ? 190 + 9 * min(b.bomb_hits, 10) + (b.bomb_boost ? 45 : 0) : 235) * 0.01;
	bomb_beeper.stick_pitch = bomb_beepbase * Bomb_Doppler();
	Stick_Doppler(bomb_beeper);
	sound(bomb_beeper, CHAN_AUTO, "ftesurf/board_bell.wav", 0.8, 0.5, rint(bomb_beeper.stick_pitch * 100), SOUNDFLAG_FOLLOW);
	if (cvar("bomb_debug")) print(sprintf("bomb: beep at %.0f away, nearing at %.0f, pitch %.2f of %.2f\n", bomb_dopd, bomb_dopv, bomb_beeper.stick_pitch, bomb_beepbase));
};

void(entity snd, vector at, float sz) Bomb_BlastSound =
{
	local float i;
	setorigin(snd, at);
	i = sz * bound(0, cvar("cl_weapon_sfx"), 1);      // as Battle Surf's ball sounds
	sound(snd, CHAN_AUTO, "ragman/impact2.wav", i, 0.3, 52, 0);
	sound(snd, CHAN_AUTO, "ragman/impact1.wav", 0.8 * i, 0.4, 68, 0);
	sound(snd, CHAN_AUTO, "ragman/spark1.wav", 0.7 * i, 0.5, 60, 0);
	sound(snd, CHAN_AUTO, "winter/thunder-out.wav", 0.55 * i, 0.35, 190, 0);
};
void() Bomb_NewSparks =
{
	local float i;
	for (i = 0; i < BOMB_SPARKS; i += 1)
		bomb_spark[i] = normalize([random() * 2 - 1, random() * 2 - 1, random() * 1.4 - 0.45]) * (0.6 + random() * 0.4);
};

// P2807 (Lex: "when player get knocked out they need blow up"): the knocked out of a tournament's round, several at once.
#define BOMB_BURSTS 8
float burst_at[BOMB_BURSTS];
vector burst_pos[BOMB_BURSTS];
entity burst_snd[BOMB_BURSTS];
float burst_i;
void(float slot1, vector at) Bomb_Burst =
{
	burst_i = (burst_i + 1) % BOMB_BURSTS;
	burst_at[burst_i] = time;
	burst_pos[burst_i] = at;
	if (!burst_snd[burst_i]) burst_snd[burst_i] = spawn();
	Bomb_NewSparks();
	Bomb_BlastSound(burst_snd[burst_i], at, 1);
	Battle_FarHit(at, 2);
	if (slot1 == player_localnum + 1) qp_burstat = cltime;       // your own launch, from outside
	if (cvar("developer") >= 2) print(sprintf("tournament: slot %g blew up at %v\n", slot1, at));
};

void(float kind, float a, float b, vector at) Bomb_Event =
{
	local float i;
	if (kind == BOMB_EV_BURST) { Bomb_Burst(a, at); return; }
	if (kind == BOMB_EV_BOOM || kind == BOMB_EV_TIMEOUT) bomb_pred = bomb_led = FALSE;
	if (kind == BOMB_EV_FIZZLE) bomb_pred = bomb_led = FALSE;
	if (kind == BOMB_EV_COOL)
	{
		// sent with b tenths left; a swing pressed from (that - your ping) reaches the server as it ends (cl_weapon.qc)
		bomb_coolat = time; bomb_cooluntil = time + max(0.05, b * 0.1 - Bomb_Ping(player_localnum + 1));
		if (cvar("developer") >= 2) print(sprintf("bomb: your swing missed, none counts for %.1f s\n", b * 0.1));
		return;
	}
	if (kind == BOMB_EV_SERVE || kind == BOMB_EV_HIT || kind == BOMB_EV_SUPER) bomb_beepat = 0;
	if (kind == BOMB_EV_HIT || kind == BOMB_EV_SUPER) Battle_FarHit(at, 1);     // P2797
	if (kind == BOMB_EV_BOOM || kind == BOMB_EV_TIMEOUT) Battle_FarHit(at, 2);
	if (kind == BOMB_EV_SUPER)
	{	// P2494: a crack and a whoosh where it was hit
		if (!bomb_snd) bomb_snd = spawn();
		setorigin(bomb_snd, at);
		i = bound(0, cvar("cl_weapon_sfx"), 1);
		sound(bomb_snd, CHAN_AUTO, "ragman/spark1.wav", i, 0.4, 70, 0);
		sound(bomb_snd, CHAN_AUTO, "winter/thunder-out.wav", 0.45 * i, 0.5, 260, 0);
		return;
	}
	if (kind == BOMB_EV_SERVE && a == player_localnum + 1) localsound("ftesurf/board_dong.wav");
	if (kind != BOMB_EV_BOOM && kind != BOMB_EV_TIMEOUT && kind != BOMB_EV_FIZZLE) return;
	bomb_boomat = time;
	bomb_boompos = at;
	bomb_boomsz = (kind == BOMB_EV_FIZZLE) ? 0.55 : 1;
	Bomb_NewSparks();
	if (!bomb_snd) bomb_snd = spawn();
	Bomb_BlastSound(bomb_snd, at, bomb_boomsz);
};

// Battle_Frame's: this frame's bomb, its beeps and its trail.
void() Bomb_Frame =
{
	local entity b;
	local float gap, k;
	local vector from;
	bomb_cur = world;
	if (!btl_on || !btl_bomb) return;
	Bomb_MeRecord();
	b = find(world, classname, "btl_bomb");
	if (!b) return;
	if (!b.bomb_st) return;
	bomb_cur = b;
	bomb_at = Bomb_Pos(b);
	if (b.bomb_st == BOMB_FLY && b.bomb_tgt == player_localnum + 1) bomb_arrival = Bomb_Arrives(b, bomb_at);
	if (b.bomb_st != BOMB_FLY || b.bomb_tgt != player_localnum + 1 || b.bomb_hits != bomb_washits || bomb_pred || bomb_led) bomb_touchat = 0;
	else if (!bomb_touchat && bomb_arrival <= 0) bomb_touchat = Bomb_Seen() + bomb_arrival;
	from = bomb_at - Bomb_Chest(player_localnum + 1);
	if (b.bomb_hits != bomb_washits || vlen(from) >= BOMB_FACENEAR) bomb_fardir = from;
	if (b.bomb_hits != bomb_washits) bomb_ldir = from;      // a swing clicked before this flight faces its start (sv_bomb.qc Bomb_FaceWay)
	Bomb_PredFrame(b);                  // P2497: your hit, shown now
	bomb_at = Bomb_Pos(b);
	if (b.bomb_st != bomb_wasst || b.bomb_hits != bomb_washits)
	{
		bomb_beepat = 0;
		bomb_wasst = b.bomb_st;
		bomb_washits = b.bomb_hits;
	}
	gap = Bomb_Gap(b);
	if (time >= bomb_beepat) { Bomb_Beep(b); bomb_beepat = time + gap; }
	else bomb_beepat = min(bomb_beepat, time + gap);
	if (b.bomb_st == BOMB_FLY && time >= bomb_tnext)
	{
		k = (bomb_ti + BOMB_TRAIL - 1) % BOMB_TRAIL;
		bomb_ti = (bomb_ti + 1) % BOMB_TRAIL;
		bomb_tp[bomb_ti] = bomb_at;
		bomb_tb[bomb_ti] = (time - bomb_tt[k] > 0.08);    // a new flight: not joined to the last
		bomb_tt[bomb_ti] = time;
		bomb_tnext = time + 1 / 60;
	}
};

// ---- drawing ------------------------------------------------------------------------------------
// Solid: both windings (Vulkan culls a TWOSIDED polygon wound away from the eye). Additive: one,
// wound towards the eye: GL honours TWOSIDED and would add both, twice Vulkan's brightness.
// (Vulkan keeps a polygon whose a b c turn clockwise as seen from the eye: measured, rig b7/b7v.)
float(vector a, vector b, vector c) Bomb_Facing = { return crossproduct(b - a, c - a) * (getproperty(VF_ORIGIN) - a) <= 0; };
// P2792: a solid part's shader: the default polygon one blends and writes no depth, so anything drawn later lay over it.
string() Bomb_Solid = { return (bomb_polysh == "" && !bomb_dfl) ? "fill_opaque" : bomb_polysh; };
void(vector a, vector b, vector c, vector d, vector col, float add) Bomb_Quad =
{
	local float fl, fwd;
	local string sh;
	sh = add ? bomb_polysh : Bomb_Solid();
	fl = DRAWFLAG_TWOSIDED | (add ? DRAWFLAG_ADD : 0) | bomb_dfl;
	fwd = add ? Bomb_Facing(a, b, c) : TRUE;
	if (fwd)
	{
		R_BeginPolygon(sh, fl);
		R_PolygonVertex(a, '0 0 0', col, 1); R_PolygonVertex(b, '0 0 0', col, 1);
		R_PolygonVertex(c, '0 0 0', col, 1); R_PolygonVertex(d, '0 0 0', col, 1);
		R_EndPolygon();
	}
	if (add && fwd) return;
	R_BeginPolygon(sh, fl);
	R_PolygonVertex(d, '0 0 0', col, 1); R_PolygonVertex(c, '0 0 0', col, 1);
	R_PolygonVertex(b, '0 0 0', col, 1); R_PolygonVertex(a, '0 0 0', col, 1);
	R_EndPolygon();
};

vector(float lat, float lon) Bomb_Dir =
{
	local float cl;
	cl = cos(lat * 0.0174533);
	return [cl * cos(lon * 0.0174533), cl * sin(lon * 0.0174533), sin(lat * 0.0174533)];
};

// A sphere lit from above-front; add: an additive glow of `col` instead.
void(vector c, float r, vector col, float add) Bomb_Sphere =
{
	local float i, j, la, lo, sh;
	local vector d0, d1, d2, d3, lit;
	lit = normalize('0.35 0.25 1');
	for (i = 0; i < 4; i += 1)
	for (j = 0; j < 8; j += 1)
	{
		la = -90 + i * 45; lo = j * 45;
		d0 = Bomb_Dir(la, lo); d1 = Bomb_Dir(la, lo + 45); d2 = Bomb_Dir(la + 45, lo + 45); d3 = Bomb_Dir(la + 45, lo);
		sh = add ? 1 : 0.4 + 0.75 * max(0, normalize(d0 + d2) * lit);
		Bomb_Quad(c + d0 * r, c + d1 * r, c + d2 * r, c + d3 * r, col * sh, add);
	}
};

// A camera-facing additive disc, `col` at the middle fading to nothing at r: glows and flashes.
void(vector c, float r, vector col) Bomb_Glow =
{
	if (bomb_polysh != "") return;    // P2530: no light in the aura's silhouette
	local vector rt, up;
	local float i, w;
	makevectors(getproperty(VF_ANGLES));
	if ((c - getproperty(VF_ORIGIN)) * v_forward < -r) return;
	rt = v_right * r; up = v_up * r;
	// P2653: one fan (it was 12 polygons), in the winding that faces the eye (Bomb_Quad)
	w = Bomb_Facing(c, c + rt, c + rt * 0.866 + up * 0.5) ? 0.5236 : -0.5236;
	R_BeginPolygon("", DRAWFLAG_TWOSIDED | DRAWFLAG_ADD | bomb_dfl);
	R_PolygonVertex(c, '0 0 0', col, 1);
	for (i = 0; i <= 12; i += 1) R_PolygonVertex(c + rt * cos(i * w) + up * sin(i * w), '0 0 0', '0 0 0', 1);
	R_EndPolygon();
};

void(vector a, vector b, float w, vector col) Bomb_Streak =
{
	local vector h;
	h = crossproduct(b - a, getproperty(VF_ORIGIN) - a);
	if (vlen(h) < 0.001) return;
	h = normalize(h) * w;
	Bomb_Quad(a - h, a + h, b + h, b - h, col, TRUE);
};

// A wing on side s (+1 left): a feathered fan from the root, flapping about fw.
void(vector c, vector fw, vector rt, vector up, float s, float flap) Bomb_Wing =
{
	local vector root, span, t0, t1, m, f;
	local float i;
	root = c + rt * (5.6 * s) + up * 1.6;       // fw rt up carry the drawing's scale
	span = rt * (s * cos(flap)) + up * sin(flap);
	t0 = root + span * 13 + fw * 1.5;
	t1 = root + span * 15.5 - fw * 3;
	m = root + span * 8 - fw * 6.5;
	R_BeginPolygon(Bomb_Solid(), DRAWFLAG_TWOSIDED | bomb_dfl);
	R_PolygonVertex(root + fw * 2.8, '0 0 0', '0.97 0.97 0.94', 1);
	R_PolygonVertex(t0, '0 0 0', '1 1 1', 1);
	R_PolygonVertex(t1, '0 0 0', '0.9 0.9 0.9', 1);
	R_PolygonVertex(m, '0 0 0', '0.82 0.82 0.85', 1);
	R_PolygonVertex(root - fw * 3, '0 0 0', '0.85 0.85 0.88', 1);
	R_EndPolygon();
	R_BeginPolygon(Bomb_Solid(), DRAWFLAG_TWOSIDED | bomb_dfl);
	R_PolygonVertex(root - fw * 3, '0 0 0', '0.7 0.7 0.74', 1);
	R_PolygonVertex(m, '0 0 0', '0.68 0.68 0.72', 1);
	R_PolygonVertex(t1, '0 0 0', '0.75 0.75 0.78', 1);
	R_PolygonVertex(t0, '0 0 0', '0.8 0.8 0.82', 1);
	R_PolygonVertex(root + fw * 2.8, '0 0 0', '0.78 0.78 0.8', 1);
	R_EndPolygon();
	for (i = 0; i < 3; i += 1)
	{	// the flight feathers off the trailing edge
		f = m + (t1 - m) * (i / 2.5);
		Bomb_Quad(f, f + span * 1.6, f + span * 1.2 - fw * 4.5, f - fw * 4, '0.88 0.88 0.9', FALSE);
	}
};

// Soft layers, no solid shape: a white-hot core, the fireball, a shock ring and sparks, lit.
void(float t, vector c, float sz) Bomb_DrawBlast =
{
	local float k, r, i, a, a0, a1, th;
	local vector rt, up, p0, p1;
	if (t < 0 || t > 0.75) return;
	k = 1 - t / 0.75;
	r = sz * (20 + 130 * (1 - pow(1 - min(1, t / 0.3), 3)));
	Bomb_Glow(c, r * 1.7, '1 0.5 0.12' * (k * k));
	Bomb_Glow(c, r, '1 0.75 0.35' * (k * k * k));
	Bomb_Glow(c, r * 0.5, '1 0.95 0.85' * max(0, 1 - t / 0.18));
	makevectors(getproperty(VF_ANGLES));
	rt = v_right; up = v_up;
	a = sz * (30 + 420 * t);       // the shock ring
	th = 7 * sz;
	for (i = 0; i < 24; i += 1)
	{
		a0 = i * 0.2618; a1 = a0 + 0.2618;
		p0 = rt * cos(a0) + up * sin(a0);
		p1 = rt * cos(a1) + up * sin(a1);
		Bomb_Quad(c + p0 * a, c + p1 * a, c + p1 * (a + th), c + p0 * (a + th), '0.9 0.7 0.45' * max(0, 1 - t / 0.4) * 0.6, TRUE);
	}
	for (i = 0; i < BOMB_SPARKS; i += 1)
	{
		a = r * 1.5;
		Bomb_Streak(c + bomb_spark[i] * (a * 0.55), c + bomb_spark[i] * (a * 1.2), 1.4, '1 0.8 0.35' * k);
	}
	dynamiclight_add(c, sz * 520 * k, '2.2 1.3 0.5' * k, 0, "", PFLAGS_NOSHADOW);
};
void() Bomb_DrawBoom = { if (bomb_boomat) Bomb_DrawBlast(time - bomb_boomat, bomb_boompos, bomb_boomsz); };
void() Bomb_DrawBursts =
{
	local float i;
	for (i = 0; i < BOMB_BURSTS; i += 1) if (burst_at[i]) Bomb_DrawBlast(time - burst_at[i], burst_pos[i], 1);
};

void() Bomb_DrawTrail =
{
	local float i, j, k, na, nb, age, w, fire;
	local vector ink, a, b, cam;
	ink = Bomb_Ink(bomb_cur);
	fire = 1;
	if (bomb_cur) if (bomb_cur.bomb_boost) { ink = '1 0.45 0.08'; fire = 2; }     // P2494: a fire trail
	cam = getproperty(VF_ORIGIN);
	for (i = 0; i < BOMB_TRAIL - 1; i += 1)
	{
		j = (bomb_ti + BOMB_TRAIL - i) % BOMB_TRAIL;
		k = (j + BOMB_TRAIL - 1) % BOMB_TRAIL;
		age = time - bomb_tt[j];
		if (!bomb_tt[j] || age > BOMB_TRAILLIFE) return;
		if (bomb_tb[j]) continue;
		a = bomb_tp[j]; b = bomb_tp[k];
		if (i == 0) if (bomb_cur) if (bomb_cur.bomb_st == BOMB_FLY) a = bomb_at;     // to the bomb itself
		na = 1 - age / BOMB_TRAILLIFE;
		nb = 1 - (time - bomb_tt[k]) / BOMB_TRAILLIFE;
		if (nb <= 0) return;
		if (vlen(a - cam) < 48 || vlen(b - cam) < 48) continue;     // off your own bat: not across your eyes
		w = (0.6 + 3.6 * na) * fire;
		w *= Bomb_Veil((a + b) * 0.5);      // P2792
		if (w < 0.05) continue;
		Bomb_Streak(a, b, w, ink * (0.25 + 0.6 * na) + '0.25 0.2 0.1' * nb);
	}
};

// A held bomb seen from its holder's eyes: yours, or theirs while you watch them in first person.
float(entity b) Bomb_InView =
{
	if (b.bomb_st != BOMB_HELD || hud_external_view) return FALSE;
	if (b.bomb_who == player_localnum + 1 && !Spec_Active()) return TRUE;
	return Spec_Active() && spc_stat == b.bomb_who && spc_mode == SPM_FIRST;
};

// The bomb at c, its axes scaled by sc: dark sphere, the hunted side's band, fuse, flapping wings, the
// blinking light; k: this beep's flash (1 fading to 0).
void(vector c, vector fw, vector rt, vector up, float sc, vector ink, float k, float flap, float body) Bomb_Model =
{
	local float i;
	local vector d0, d1;
	fw *= sc; rt *= sc; up *= sc;
	if (body)
	{
		Bomb_Sphere(c, 6.5 * sc, '0.17 0.17 0.2', FALSE);
		for (i = 0; i < 12; i += 1)
		{	// the hunted side's band round its middle
			d0 = (fw * cos(i * 0.5236) + rt * sin(i * 0.5236)) * 6.75;
			d1 = (fw * cos((i + 1) * 0.5236) + rt * sin((i + 1) * 0.5236)) * 6.75;
			Bomb_Quad(c + d0 + up * 1.4, c + d0 - up * 1.4, c + d1 - up * 1.4, c + d1 + up * 1.4, ink * (0.45 + 0.55 * k), FALSE);
		}
		Bomb_Quad(c + up * 6 - rt, c + up * 6 + rt, c + up * 9.5 + rt + fw, c + up * 9.5 - rt + fw, '0.35 0.3 0.25', FALSE);  // the fuse
		Bomb_Glow(c + up * 10 + fw, (2.5 + random() * 1.5) * sc, '1 0.75 0.3');
		Bomb_Wing(c, fw, rt, up, 1, flap);
		Bomb_Wing(c, fw, rt, up, -1, flap);
	}
	Bomb_Glow(c + fw * 6.9 + up * 2.2, (2 + 3 * k) * sc, ink * (0.5 + 1.2 * k) + '0.35 0.35 0.35' * k);    // the light that blinks
	if (k > 0) Bomb_Glow(c, (12 + 26 * k) * sc, ink * (0.5 * k));
};

// P2494: flames off the back of a bomb on fire: flickering tongues, white-yellow at the root to red, one
// winding to the eye (Bomb_Facing), and an orange glow.
void(vector c, vector fw, vector up, float sc) Bomb_Fire =
{
	local float i, l, a, fl;
	local vector rt, root, tip, side, w;
	rt = normalize(crossproduct(fw, up));
	fl = DRAWFLAG_TWOSIDED | DRAWFLAG_ADD | bomb_dfl;
	for (i = 0; i < 11; i += 1)
	{
		a = i * 0.5712 + cltime * 3;
		side = rt * cos(a) + up * sin(a);
		root = c + side * (5.5 * sc) - fw * (2 * sc);
		l = (18 + 9 * sin(cltime * 31 + i * 2.1) + 5 * sin(cltime * 17 + i)) * sc;
		tip = root - fw * l + up * (l * 0.35) + side * (l * 0.25);
		w = normalize(crossproduct(tip - root, getproperty(VF_ORIGIN) - root)) * (3.6 * sc);
		R_BeginPolygon("", fl);
		if (Bomb_Facing(root - w, root + w, tip))
		{
			R_PolygonVertex(root - w, '0 0 0', '1 0.7 0.28', 1); R_PolygonVertex(root + w, '0 0 0', '1 0.7 0.28', 1);
			R_PolygonVertex(tip, '0 0 0', '0.5 0.06 0', 1);
		}
		else
		{
			R_PolygonVertex(tip, '0 0 0', '0.5 0.06 0', 1);
			R_PolygonVertex(root + w, '0 0 0', '1 0.7 0.28', 1); R_PolygonVertex(root - w, '0 0 0', '1 0.7 0.28', 1);
		}
		R_EndPolygon();
	}
	Bomb_Glow(c - fw * (4 * sc), (24 + 4 * sin(cltime * 23)) * sc, '0.8 0.35 0.05');
};

float bomb_flap;      // P2653: this frame's wing beat, for the glow's wings
// Battle_Draw3D's, before renderscene. A bomb in your hands is drawn small in the view, as the bat is.
void() Bomb_Draw3D =
{
	local entity b, e;
	local vector c, fw, rt, up, ink, v;
	local float k, flap;
	if (!btl_bomb) return;
	Bomb_DrawBoom();
	b = bomb_cur;
	if (b) { bomb_at = Bomb_Pos(b); Bomb_DopplerFrame(); }
	Bomb_VeilSet();
	Bomb_DrawTrail();
	if (!b) return;
	c = bomb_at;
	if (b.bomb_st == BOMB_FLY)
	{
		v = b.bomb_vel + b.bomb_acc * bound(0, time - b.bomb_rx, 0.2);
		if (vlen(v) > 20) bomb_fw = normalize(v);
	}
	else if (b.bomb_st == BOMB_HELD)
	{
		if (b.bomb_who == player_localnum + 1) v = getproperty(VF_CL_VIEWANGLES);
		else { e = Body_Find(b.bomb_who - 1); v = e.pb_rang; }
		makevectors([0, v_y, 0]);
		bomb_fw = v_forward;
	}
	fw = (vlen(bomb_fw) > 0.5) ? bomb_fw : '1 0 0';
	rt = crossproduct(fw, '0 0 1');
	rt = (vlen(rt) < 0.01) ? '0 1 0' : normalize(rt);
	up = crossproduct(rt, fw);
	ink = Bomb_Ink(b);
	k = max(0, 1 - (time - bomb_flash) / 0.15);
	flap = sin(cltime * (14 + min(b.bomb_spd, 3000) / 110)) * 0.75;
	if (b.bomb_st == BOMB_LATCH) flap = sin(cltime * 40) * 0.9;
	bomb_flap = flap;
	if (k > 0) dynamiclight_add(c, 110 + 230 * k, ink * (0.4 + 1.4 * k), 0, "", PFLAGS_NOSHADOW);
	if (b.bomb_boost) dynamiclight_add(c, 190 + 30 * sin(cltime * 29), '1.6 0.7 0.15', 0, "", PFLAGS_NOSHADOW);     // P2494
	if (Bomb_InView(b))
	{	// in your hands, or the hands you watch from: small in the view, on the side away from the bat
		if (!cvar("cl_viewweapon") || cvar("r_drawviewmodel") <= 0) return;
		makevectors(getproperty(VF_ANGLES));
		bomb_dfl = DRAWFLAG_VIEWMODEL;
		Bomb_Model(getproperty(VF_ORIGIN) + v_forward * 17 - v_right * (cvar("cl_viewweapon_left") ? -7 : 7) - v_up * 7,
		           v_forward, v_right, v_up, 0.32, ink, k, flap, TRUE);
		bomb_dfl = 0;
		return;
	}
	Bomb_Model(c, fw, rt, up, 1, ink, k, flap, !b.bomb_ghost || (floor(cltime * 16) % 2));    // through a wall: it flickers
	if (b.bomb_boost) Bomb_Fire(c, fw, up, 1);
};

// P2653: as the main view (gl_rmain.c's fbdepth). GL rebuilds the framebuffer both views share whenever the depth kind changes:
// twice a frame here, and NVIDIA's driver stalled 10-14 ms once a second over it. Vulkan keeps the texture it was checked with.
float() Bomb_GlowDepthTex =
{
	if (Emit_RunningVk()) return TRUE;
	if (cvar("r_scenedepth")) return TRUE;
	if (cvar("r_latewarp")) return TRUE;
	if (cvar("r_taa")) return TRUE;
	if (cvar("r_speedblur")) return TRUE;
	return cvar("r_raytrace");
};

// P2530 (Lex: like the Ice aura, round the model, seen through walls): Inv_GlowPass's pass with its own targets ("b"),
// the mask NOT depth-tested against the scene (so walls do not hide it; the Ice aura's main one is, P1230), the hunted
// side's colour. After the main view's renderscene and Inv_GlowPass (cl_main.qc). The ring it replaces stays for a
// renderer without 3D targets.
float bomb_auraon;
#pragma warning disable F333        // VF_RT_COVERAGE is not in fteqcc's table (cl_hudcache.qc)
void() Bomb_GlowPass =
{
	local float dw, dc, ds, mind, maxd, persp;
	local vector vmin, vsz, vs, ps, ms, bs, fov, org, ang, fw, rt, up;
	local entity b;
	bomb_auraon = FALSE;
	b = bomb_cur;
	if (!btl_bomb || !b || !cvar("hud_bomb_aura") || inv_glowok <= 0) return;
	if (b.bomb_st != BOMB_FLY && b.bomb_st != BOMB_LATCH && b.bomb_st != BOMB_HELD) return;
	if (Bomb_InView(b)) return;     // in the hands you see from
	if (Emit_RunningVk()) if (!checkextension("FTESURF_RENDERTARGETS_3D")) return;   // never render the white mask onto the screen
	if (getproperty(VF_RT_COVERAGE) < 0 || (isdemo() && cvar("capturedemowidth") && cvar("capturedemoheight"))) return;
	vmin = getproperty(VF_MIN);
	vsz = getproperty(VF_SIZE);
	vs = getproperty(VF_SCREENVSIZE);
	ps = getproperty(VF_SCREENPSIZE);
	if (vsz_x < 2 || vsz_y < 2 || vs_x < 1 || vs_y < 1) return;
	Inv_GlowMats("b");
	ms = [max(2, rint(vsz_x * ps_x / vs_x)), max(2, rint(vsz_y * ps_y / vs_y)), 0];
	bs = [ceil(ms_x * 0.5), ceil(ms_y * 0.5), 0];
	fov = getproperty(VF_FOV);
	org = getproperty(VF_ORIGIN);
	ang = getproperty(VF_ANGLES);
	// P2653: off the screen (its wings, the blur's reach and a little over allowed for): no pass
	makevectors(ang);
	ds = (bomb_at - org) * v_forward;
	if (ds < -24) return;
	ds = max(ds, 0) * 1.1;
	if (fabs((bomb_at - org) * v_right) > ds * tan(fov_x * 0.00872665) + 40 || fabs((bomb_at - org) * v_up) > ds * tan(fov_y * 0.00872665) + 40) return;
	mind = getproperty(VF_MINDIST);
	maxd = getproperty(VF_MAXDIST);
	persp = getproperty(VF_PERSPECTIVE);
	dw = getproperty(VF_DRAWWORLD);
	dc = getproperty(VF_DRAWCROSSHAIR);
	ds = getproperty(VF_DRAWENGINESBAR);
	setproperty(VF_RT_COVERAGE, 0);
	setproperty(VF_RT_DESTCOLOUR, Inv_RT("b", "mask"), 1, ms);
	drawsubpic('0 0 0', ms, Inv_N("ftesurf/aura_clr"), '0 0 0', '1 1 0', '0 0 0', 0, 0);
	setproperty(VF_RT_COVERAGE, 0);
	clearscene();
	setproperty(VF_MIN, '0 0 0');
	setproperty(VF_SIZE, ms);
	setproperty(VF_FOV, fov);
	setproperty(VF_ORIGIN, org);
	setproperty(VF_ANGLES, ang);
	setproperty(VF_MINDIST, mind);
	setproperty(VF_MAXDIST, maxd);
	setproperty(VF_PERSPECTIVE, persp);
	setproperty(VF_DRAWWORLD, 0);
	if (Bomb_GlowDepthTex()) setproperty(VF_RT_DEPTH, Inv_RT("b", "depth"), 4, ms);
	fw = (vlen(bomb_fw) > 0.5) ? bomb_fw : '1 0 0';
	rt = crossproduct(fw, '0 0 1');
	rt = (vlen(rt) < 0.01) ? '0 1 0' : normalize(rt);
	up = crossproduct(rt, fw);
	bomb_polysh = Inv_N("ftesurf/aura_mask");
	Bomb_Model(bomb_at, fw, rt, up, 1, '1 1 1', 0, bomb_flap, TRUE);
	bomb_polysh = "";
	renderscene();
	setproperty(VF_RT_DEPTH, "");
	setproperty(VF_RT_DESTCOLOUR, Inv_RT("b", "half"), 1, bs);
	drawsubpic('0 0 0', bs, Inv_N("ftesurf/aura_down_b"), '0 0 0', '1 1 0', '1 1 1', 1, 0);
	setproperty(VF_RT_COVERAGE, 0);
	setproperty(VF_RT_DESTCOLOUR, Inv_RT("b", "b1"), 1, bs);
	drawsubpic('0 0 0', bs, Inv_N("ftesurf/aura_blurh_b"), '0 0 0', '1 1 0', '1 1 1', 1, 0);
	setproperty(VF_RT_COVERAGE, 0);
	setproperty(VF_RT_DESTCOLOUR, Inv_RT("b", "b2"), 1, bs);
	drawsubpic('0 0 0', bs, Inv_N("ftesurf/aura_blurv_b"), '0 0 0', '1 1 0', '1 1 1', 1, 0);
	setproperty(VF_RT_COVERAGE, 0);
	setproperty(VF_MIN, vmin);
	setproperty(VF_SIZE, vsz);
	setproperty(VF_FOV, fov);
	setproperty(VF_ORIGIN, org);
	setproperty(VF_ANGLES, ang);
	setproperty(VF_MINDIST, mind);
	setproperty(VF_MAXDIST, maxd);
	setproperty(VF_PERSPECTIVE, persp);
	setproperty(VF_DRAWWORLD, dw);
	setproperty(VF_DRAWCROSSHAIR, dc);
	setproperty(VF_DRAWENGINESBAR, ds);
	setproperty(VF_RT_DESTCOLOUR, "");
	drawsubpic(vmin, vsz, Inv_N("ftesurf/aura_comp_b"), '0 0 0', '1 1 0', Bomb_Ink(b) * 1.3, 1, 0);
	bomb_auraon = TRUE;
};
#pragma warning enable F333

// ---- the HUD ------------------------------------------------------------------------------------------
// On screen: a ring round it (P2530: or the aura); off screen or behind: an arrow at the edge, pointing to it.
void(vector scr, float sc) Bomb_Marker =
{
	local vector org, d, p, dir, ink, c, a1, a2, a3;
	local float dist, mine, sz, rx, ry, s;
	local entity b;
	b = bomb_cur;
	if (Bomb_InView(b)) return;     // in the hands you see from
	org = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	d = bomb_at - org;
	dist = vlen(d);
	mine = (b.bomb_tgt == player_localnum + 1 || (b.bomb_st == BOMB_LATCH && b.bomb_who == player_localnum + 1));
	ink = Bomb_Ink(b);
	if (d * v_forward > 8)
	{
		p = project(bomb_at);
		if (p_x > 0 && p_y > 0 && p_x < scr_x && p_y < scr_y)
		{
			if (dist < 90) return;
			sz = bound(8, 1400 / max(dist, 1), 22) * sc;
			if (!bomb_auraon) TFx_Ring([p_x, p_y], sz, 2 * sc, ink, mine ? 0.95 : 0.6);     // P2530: the aura instead, when it drew
			if (b.bomb_hits > 0) HUD_TextC([p_x, p_y + sz + 3 * sc], sprintf("x%g", b.bomb_hits + 1), Font_Px(11 * sc), ink, 0.85);
			return;
		}
	}
	dir = [d * v_right, -(d * v_up)];
	if (vlen(dir) < 0.001) dir = '0 1 0';
	dir = normalize(dir);
	// Lex 23 Dec (Redotix99): nearer the crosshair, and bigger the closer it is
	rx = scr_y * 0.2; ry = scr_y * 0.17;
	s = 1 / sqrt((dir_x * dir_x) / (rx * rx) + (dir_y * dir_y) / (ry * ry));      // on the ellipse
	c = [scr_x * 0.5, scr_y * 0.5] + dir * s;
	sz = (mine ? 17 + 4 * sin(cltime * 14) : 12) * sc * (0.8 + 1.2 * (1 - bound(0, dist / 2000, 1)));
	a1 = c + dir * sz;
	a2 = c - dir * sz * 0.6 + [-dir_y, dir_x] * sz * 0.75;
	a3 = c - dir * sz * 0.6 - [-dir_y, dir_x] * sz * 0.75;
	R_BeginPolygon("", DRAWFLAG_TWOSIDED, TRUE);
	R_PolygonVertex(a1, '0 0 0', ink, mine ? 1 : 0.7);
	R_PolygonVertex(a2, '0 0 0', ink, mine ? 1 : 0.7);
	R_PolygonVertex(a3, '0 0 0', ink, mine ? 1 : 0.7);
	R_EndPolygon();
};

// TRUE when it drew a card in the middle (Battle_HudBody drops its hint line under it).
// Lex 23 Dec: the screen's edges fading in from red, not a hard line (8 gradient quads, nothing per pixel)
void(vector scr, vector col, float a) Bomb_EdgeFade =
{
	local float d, i;
	local vector p0, p1, p2, p3;
	d = scr_y * 0.14;
	for (i = 0; i < 4; i += 1)
	{
		if (i == 0) { p0 = '0 0 0'; p1 = [scr_x, 0]; p2 = [scr_x - d, d]; p3 = [d, d]; }
		else if (i == 1) { p0 = [0, scr_y]; p1 = [scr_x, scr_y]; p2 = [scr_x - d, scr_y - d]; p3 = [d, scr_y - d]; }
		else if (i == 2) { p0 = '0 0 0'; p1 = [0, scr_y]; p2 = [d, scr_y - d]; p3 = [d, d]; }
		else { p0 = [scr_x, 0]; p1 = [scr_x, scr_y]; p2 = [scr_x - d, scr_y - d]; p3 = [scr_x - d, d]; }
		R_BeginPolygon("", DRAWFLAG_TWOSIDED, TRUE);
		R_PolygonVertex(p0, '0 0 0', col, a); R_PolygonVertex(p1, '0 0 0', col, a);
		R_PolygonVertex(p2, '0 0 0', col, 0); R_PolygonVertex(p3, '0 0 0', col, 0);
		R_EndPolygon();
	}
};

float(vector scr, float sc) Bomb_Hud =
{
	local entity b;
	local float left, me, a, t, w, k, y, x0, x1;
	local vector c, ink, tm;
	b = bomb_cur;
	if (cvar("bomb_test_incoming") > 0)
	{	// tests: the incoming bar and edge fade as drawn for a bomb this far away
		t = cvar("bomb_test_incoming"); k = 1 - bound(0, t / 1500, 1);
		Bomb_EdgeFade(scr, '1 0.28 0.2', 0.25 + 0.35 * k);
		w = floor(min(scr_x * 0.36, 520 * sc) * 0.5); y = scr_y * 0.4;
		drawfill([scr_x * 0.5 - w, y], [w * 2, 4 * sc], '0 0 0', 0.45, 0);
		drawfill([scr_x * 0.5 - w, y], [w * k, 4 * sc], '1 0.28 0.2', 0.95, 0);
		drawfill([scr_x * 0.5 + w - w * k, y], [w * k, 4 * sc], '1 0.28 0.2', 0.95, 0);
		drawfill([scr_x * 0.5 - sc, y - 3 * sc], [2 * sc, 10 * sc], '1 1 1', 0.8, 0);
		Font_Set(ui_font_mono);
		HUD_TextC([scr_x * 0.5, y + 8 * sc], sprintf("%.0f", t), Font_Px(11 * sc), '1 1 1', 0.9);
		Font_Set(ui_font_ui);
		return TRUE;
	}
	if (!btl_bomb || !b) return FALSE;
	me = player_localnum + 1;
	c = [scr_x * 0.5, scr_y * 0.4];     // between the round's cards (GO! at 0.3) and the crosshair; the speedometer is at 0.63
	Bomb_Marker(scr, sc);
	if (b.bomb_st == BOMB_HELD)
	{
		left = max(0, b.bomb_left - (time - b.bomb_rx));
		if (btl_state == BTL_FREEZE) left = b.bomb_serve;
		if (b.bomb_who == me && !Spec_Active() && !Battle_OutOf(me - 1))
		{
			// P2795 (Lex: "I don't want text on the screen if I can help it"): no words: the bomb is in your hand, the top
			// bar marks its holder, and this runs out as the serve does
			if (btl_state == BTL_FREEZE) return FALSE;
			t = bound(0, left / max(1, b.bomb_serve), 1);
			a = 0.7 + 0.3 * sin(cltime * (10 + 22 * (1 - t)));
			w = 180 * sc;
			drawfill(c + [-w * 0.5, 0], [w, 4 * sc], '0 0 0', 0.5, 0);
			drawfill(c + [-w * 0.5, 0], [w * t, 4 * sc], '1 0.45 0.3', a, 0);
			return TRUE;
		}
		return FALSE;       // who has it, and who serves: Battle_TopBar's marks
	}
	if (Spec_Active() || Battle_OutOf(me - 1) || bomb_pred) return FALSE;     // P2497: not while your hit is shown
	if (time < bomb_cooluntil)
	{	// P2497: a miss -- the next swing counts from here
		w = 70 * sc;
		t = (bomb_cooluntil - time) / max(0.1, bomb_cooluntil - bomb_coolat);
		drawfill([scr_x * 0.5 - w * 0.5, scr_y * 0.5 + 18 * sc], [w, 3 * sc], '0 0 0', 0.5, 0);
		drawfill([scr_x * 0.5 - w * 0.5, scr_y * 0.5 + 18 * sc], [w * t, 3 * sc], '1 0.6 0.3', 0.9, 0);
	}
	if (b.bomb_st == BOMB_FLY && b.bomb_tgt == me)
	{	// Lex 23 Dec: a bar closing in from both sides as it comes (they meet when it reaches you), its distance in
		// small Google Sans Code under it, and a soft red fade round the screen's edges instead of a hard line. It runs on
		// time now, the last 1.1 s; the pale stretch is when a click counts (Bomb_Timing), narrower with every hit
		t = vlen(bomb_at - Bomb_Chest(me));
		left = max(0, bomb_arrival);
		k = 1 - bound(0, left / BOMB_BARTIME, 1);
		tm = Bomb_Timing(b.bomb_hits, b.bomb_boost, 0);
		a = 0.55 + 0.45 * sin(cltime * (8 + 30 * k));
		ink = b.bomb_boost ? '1 0.55 0.1' : '1 0.28 0.2';
		Bomb_EdgeFade(scr, ink, (0.25 + 0.35 * k) * a);
		w = floor(min(scr_x * 0.36, 520 * sc) * 0.5);
		y = c_y;
		x0 = w * (1 - tm_x / BOMB_BARTIME);
		x1 = w * (1 - max(0, tm_y) / BOMB_BARTIME);
		if (left <= tm_x) if (left >= tm_y) ink = '0.45 1 0.5';
		drawfill([scr_x * 0.5 - w, y], [w * 2, 4 * sc], '0 0 0', 0.45, 0);
		drawfill([scr_x * 0.5 - w + x0, y - 2 * sc], [x1 - x0, 8 * sc], '1 1 1', 0.35, 0);
		drawfill([scr_x * 0.5 + w - x1, y - 2 * sc], [x1 - x0, 8 * sc], '1 1 1', 0.35, 0);
		drawfill([scr_x * 0.5 - w, y], [w * k, 4 * sc], ink, 0.95, 0);
		drawfill([scr_x * 0.5 + w - w * k, y], [w * k, 4 * sc], ink, 0.95, 0);
		drawfill([scr_x * 0.5 - sc, y - 3 * sc], [2 * sc, 10 * sc], '1 1 1', 0.8, 0);     // where they meet
		Font_Set(ui_font_mono);
		HUD_TextC([scr_x * 0.5, y + 8 * sc], sprintf("%.0f", t), Font_Px(11 * sc), '1 1 1', 0.9);
		Font_Set(ui_font_ui);
		return TRUE;
	}
	return FALSE;
};

// Tests (sv_cheats only; bomb_test_swing = the click's lead in seconds): an ideal player who clicks when the bomb
// as drawn here will reach its chest in that long, facing it, and serves at once -- hit rates by ping (rig p*.cfg).
float bomb_tclick, bomb_tlatch;
float bomb_ttrack;
void() Bomb_TestInput =
{
	local float lead, me;
	local vector c, a, ang;
	local entity b;
	lead = cvar("bomb_test_swing");
	if (!lead || !btl_bomb || strtolower(serverkey("*cheats")) != "on") return;     // the server says "ON"
	b = find(world, classname, "btl_bomb");
	if (!b) return;
	me = player_localnum + 1;
	if (Battle_OutOf(me - 1) || !Battle_TeamOf(me - 1) || time - bomb_tclick < 0.75) return;
	c = Bomb_Chest(me);
	a = Bomb_Pos(b);
	if (b.bomb_st == BOMB_HELD)
	{
		if (cvar("bomb_test_noserve") || b.bomb_who != me || btl_state == BTL_FREEZE || b.bomb_left - (time - b.bomb_rx) > b.bomb_serve - 0.3) return;
	}
	else if (b.bomb_st == BOMB_LATCH && lead < 0)
	{	// a click this long after this client saw it reach you
		if (b.bomb_who != me) return;
		if (!bomb_tlatch) bomb_tlatch = time;
		if (time - bomb_tlatch < 0 - lead) return;
	}
	else if (b.bomb_st == BOMB_FLY)
	{
		bomb_tlatch = 0;
		if (lead < 0) return;
		if (b.bomb_side) if (Battle_TeamOf(me - 1) != b.bomb_side) return;
		if (btl_ffa) if (b.bomb_by == me) return;
		if (Bomb_Arrives(b, a) > lead + 0.4) return;
		ang = vectoangles(a - c);       // it turns to face the bomb and keeps on it, as a player would, some time before the click
		ang_x = -ang_x;
		ang_y += cvar("bomb_test_turn");
		if (Bomb_Arrives(b, a) > lead || bomb_ttrack != b.bomb_by) { setproperty(VF_CL_VIEWANGLES, ang); input_angles = ang; bomb_ttrack = b.bomb_by; }
		if (Bomb_Arrives(b, a) > lead) return;
	}
	else return;
	bomb_tclick = time;
	input_buttons = input_buttons | 1;
	print(sprintf("bomb test: click at %.0f (state %g)\n", vlen(a - c), b.bomb_st));
};
