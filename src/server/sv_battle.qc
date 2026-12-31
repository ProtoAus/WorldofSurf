/*
  P2467 Battle Surf. Included by sv_player.qc after sv_stick.qc (the swing it shares).

  Red against blue on a surf map. Everyone carries the bat; a round is battle_freezetime
  frozen at the team spawns, then battle_roundtime to surf and swing. A bat hit knocks you out
  (the stick crash ragdoll) and you watch the hitter until the round ends; the last side
  standing, or the side with more standing at the time limit, wins it. Baseballs: right click
  tosses one up, a left click timed to it whacks it; a hit player is dizzy for battle_dizzy
  seconds (sits down, cannot move or swing), and a ball presses the map buttons it hits.

  The map clock and its vote are the lobby's own: a round in progress holds a due change
  (lobby_cyc_runseen), and no new round starts once the change is close. A server with
  sv_battle 1 plays Battle Surf on its lobby_maps; lobby_battle_maps names maps that play it
  anywhere. The directory may still send a battle lobby to another map for a player: that
  map plays as normal surf, and an empty battle lobby goes back to its rotation after
  battle_return seconds.
  P2486: a map in lobby_bomb_maps (or sv_battle 2) plays Bomb Surf on the same rounds (sv_bomb.qc).
*/
.float btl_knocks, btl_deaths, btl_balls, btl_back, btl_vw, btl_specat, btl_lastalt, btl_whackat;
.float btl_bhits;                       // P2523: players your baseballs made dizzy (*bh)
.float btl_airvz, btl_airwarps;         // P2525: the last fall speed in the air, and the warps it was measured over
.float btl_fallt;
.vector btl_fallvel;
.entity btl_toss;               // the player's ball in the air off the hand
// Balls: classname "btl_ball".
.float btl_bstate;              // 1 tossed (in the owner's frame), 2 flying, 3 at rest
.float btl_bt0, btl_hot, btl_bpick, btl_bsendat;
.entity btl_bowner, btl_btn;
.float btl_footat;               // when btl_stickfoot is next looked at
.float btl_sdrop;               // P2538: a stick a knockout dropped (classname "btl_stickp")
.float btl_blag;                // P2544: a whacked ball's thrower's view lag: its targets are tested that far back
.float btl_btick, btl_swtick;   // P2545: the toss's and the swing's run_movetick (the client's command clock)
.float btl_lastjump;            // P2547: the previous command's jump button
.float btl_bbrk, btl_bimpat;    // P2549/P2550: a whacked ball's breakable hit (one a flight); its next impact sound
.float btl_bwhacked;            // P2553: whacked, its thrower hears its bounces from its own drawing (cl_battle.qc)
// P2563 (Battle_BatBalls, below Battle_BallFly)
.vector btl_sego, btl_segv, btl_psego, btl_psegv;     // its flight now and before its last bounce: start, velocity
.float btl_segt, btl_psegt;
.float btl_parry;               // parries this flight run (it burns while > 0)
.float btl_batsw;               // the swing (stick_start) that last hit it
.float btl_kind;                // P2894: 1 a fireball
.entity btl_dtgt;               // P2893: the player it drifts to (Battle_DriftPick), until it bounces
.float btl_ring, btl_ringi, btl_ringat;     // P2893: its recent path (Battle_RingPush): ring + 1, entries, the next one's time
float(entity p, entity b, vector at, vector v) Battle_SwingMeets;
.entity btl_pvic;               // P2563: the body it reached, its hit held for that player's parry (Battle_ParryWait)
.float btl_pdl;                 // until then
.vector btl_pvel;               // its velocity as it reached them
entity btl_lastparry;          // tests: battle volley
.float btl_bnext;               // a resting ball's next pickup test: nobody can reach it sooner (peer ea57b0's profile)
float btl_pktests, btl_pkdists, btl_pkprint;    // developer 2: a second's pickup tests and distance checks
.float btl_lb0, btl_lb3, btl_e0tick, btl_e3tick;   // P2545: the buttons per command, and the tick each last went down
#define BTL_B_TOSS 1
#define BTL_B_FLY 2
#define BTL_B_REST 3
#define BTL_BALLS_CAP 192      // P2537: a ball on each of the map's weapon spots (greatriver: 118)

.float btl_wins, btl_rknocks, btl_modeat;      // P2796: rounds won in a free for all; knockouts this round; Battle_ModeTurn placed them
float btl_cvreg, btl_n1, btl_n2, btl_a1, btl_a2, btl_wins1, btl_wins2, btl_winner, btl_emptyat, btl_returned;
float btl_nballs;
entity btl_pickp[QP_NET_SLOTS];     // who may pick up a ball this frame (Battle_BallsFrame)
entity btl_pl[QP_NET_SLOTS];        // this frame's players (Battle_Count): Battle_Player once a slot a frame (peer ea57b0's profile)
float btl_pln;
float btl_pickn;
float btl_tr;                   // P2544/P2545: pm_ticrate, every frame (sv_stick.qc's stick_tr is set by a swing)
float btl_pickups, btl_pickspots;   // P2537: this warm-up's or round's pickups are out, from this many spots
string btl_pub;

void() Battle_Cvars =
{
	if (btl_cvreg) return;
	btl_cvreg = TRUE;
	registercvar("sv_battle", "0");             // 1: this server's lobby_maps play Battle Surf
	registercvar("lobby_battle_maps", "");      // maps that play Battle Surf on any server
	registercvar("lobby_bomb_maps", "");        // P2486: maps that play Bomb Surf on any server (before the above)
	registercvar("battle_roundtime", "300");
	registercvar("battle_freezetime", "3");
	registercvar("battle_endtime", "8");
	registercvar("battle_balls", "5");          // each player's balls at the round start (P2892: five, two before)
	registercvar("battle_drift", "400");        // P2893: a hit ball's pull towards the player it was hit at, u/s^2 (a fireball's twice that); 0 off
	registercvar("battle_lastword", "1");       // P2890: Battle_LastWord
	registercvar("battle_ballspawns", "6");     // loose balls left around the map each round
	registercvar("battle_dizzy", "3");
	registercvar("battle_knock", "300");        // P2511: a ball's knock on a player in the air (u/s)
	registercvar("battle_falldizzy", "0");      // P2525: landing faster than this (u/s down) dizzies; 0 off (P2793, Lex: too hard)
	registercvar("battle_warmko", "3");         // warm-up (one side empty): back in after this
	registercvar("battle_return", "180");
	registercvar("battle_ffa", "0");            // P2796: 1: this server's battle maps start as a free for all, not Red against Blue
	registercvar("battle_ffa_voted", "");       // the players' vote for it (1) or against (0), until the lobby empties
	Bomb_Cvars();
};

float(string a, string b) Battle_Is = { return !strcmp(a, b); };

// A space-separated list, case ignored. No tokenize: Vote_Label's callers keep their argv.
float(string list, string m) Battle_Listed =
{
	if (!strlen(m)) return FALSE;
	return strstrofs(strcat(" ", strtolower(list), " "), strcat(" ", strtolower(m), " "), 0) >= 0;
};

// sv_battle 1 plays Battle Surf on the server's lobby_maps, 2 Bomb Surf.
float(string m) Battle_MapKind =
{
	Battle_Cvars();
	if (Battle_Listed(cvar_string("lobby_bomb_maps"), m)) return 2;
	if (Battle_Listed(cvar_string("lobby_battle_maps"), m)) return 1;
	if (!cvar("sv_battle")) return 0;
	if (strlen(cvar_string("lobby_maps"))) if (!Battle_Listed(cvar_string("lobby_maps"), m)) return 0;
	return (cvar("sv_battle") == 2) ? 2 : 1;
};

float(string m) Battle_MapPlays = { return Battle_MapKind(m) > 0; };
string() Battle_Mode = { return btl_bomb ? "Bomb Surf" : "Battle Surf"; };
// P2796: the kind of match asked for: a vote's, else the server's own. Battle_ModeFrame takes it up between rounds.
float() Battle_FfaWanted =
{
	if (strlen(cvar_string("battle_ffa_voted"))) return cvar("battle_ffa_voted") != 0;
	return cvar("battle_ffa") != 0;
};
float(float ffa) Battle_ModeAsk =
{
	Battle_Cvars();
	if (Battle_FfaWanted() == ffa) return FALSE;
	cvar_set("battle_ffa_voted", ffa ? "1" : "0");
	return TRUE;
};

void() Battle_Latch =
{
	local float k;
	if (btl_latched) return;
	btl_latched = TRUE;
	k = Battle_MapKind(mapname);
	btl_on = (k > 0);
	btl_bomb = (k == 2);
	btl_ffa = btl_on ? Battle_FfaWanted() : FALSE;
	btl_emptyat = time;
	if (btl_on) print(sprintf("battle: %s plays %s, %s\n", mapname, Battle_Mode(), btl_ffa ? "free for all" : "Red against Blue"));
};

float() Battle_RoundTime = { return bound(30, cvar(btl_bomb ? "bomb_roundtime" : "battle_roundtime"), 1800); };
float() Battle_FreezeTime = { return bound(0, cvar("battle_freezetime"), 15); };
float() Battle_EndTime = { return bound(3, cvar("battle_endtime"), 30); };
// Lex 23 Dec: the BTL_RED side is a reddish orange (cl_battledefs.qc Battle_Ink, P2649) called Red (P2646)
string(float t) Battle_TeamName = { return t == BTL_RED ? "Red" : (t == BTL_BLUE ? "Blue" : (t ? "the free for all" : "Spectators")); };
string(float t) Battle_TeamInk = { return t == BTL_RED ? "^xf63" : (t == BTL_BLUE ? "^4" : "^7"); };

float(entity p) Battle_Player =
{
	local float ct;
	ct = clienttype(p);
	if (ct != CLIENTTYPE_REAL && ct != CLIENTTYPE_BOT) return FALSE;
	return p.run_inserver && !strcmp(p.classname, "player");
};

void(entity p) Battle_Pub =
{
	forceinfokey(p, "*bteam", p.btl_team ? ftos(p.btl_team) : "");
	forceinfokey(p, "*bko", (btl_on && p.btl_out) ? "1" : "");
	forceinfokey(p, "*bk", p.btl_knocks ? ftos(p.btl_knocks) : "");
	forceinfokey(p, "*bd", p.btl_deaths ? ftos(p.btl_deaths) : "");
	forceinfokey(p, "*bdz", p.btl_dizzy > time ? sprintf("%.2f%s", p.btl_dizzy, p.btl_noctl ? " n" : "") : "");     // P2535: " n" no steering
	forceinfokey(p, "*bb", p.btl_balls ? ftos(p.btl_balls) : "");
	forceinfokey(p, "*bh", p.btl_bhits ? ftos(p.btl_bhits) : "");
	forceinfokey(p, "*bf", p.btl_fires ? ftos(p.btl_fires) : "");     // P2894: of *bb, the fireballs
	forceinfokey(p, "*bs", p.btl_stick ? ftos(p.btl_stick) : "");     // P2538: the stick held (P2891: its weapon number)
	forceinfokey(p, "*bw", p.btl_wins ? ftos(p.btl_wins) : "");     // P2796: rounds won in a free for all
};

void(entity p) Battle_Clear =
{
	p.btl_team = p.btl_out = p.btl_hold = p.btl_dizzy = p.btl_knocks = p.btl_deaths = p.btl_balls = p.btl_bhits = 0;
	p.btl_back = p.btl_vw = p.btl_specat = p.btl_lastalt = p.btl_whackat = p.btl_fallt = 0;
	p.btl_fallvel = '0 0 0';
	p.btl_toss = world;
	p.btl_stick = p.btl_fires = p.btl_batimm = p.btl_lw = 0;
	p.btl_wins = p.btl_rknocks = 0;
};
// P2892: the balls a player starts with: none with a lance, or in Bomb Surf.
void(entity p) Battle_StartBalls =
{
	p.btl_fires = 0;
	p.btl_balls = (p.btl_team && !btl_bomb && p.btl_stick != FS_WEAPON_ADMINSTICK) ? bound(0, cvar("battle_balls"), BTL_MAXBALLS) : 0;
};

void() Battle_Count =
{
	local entity p;
	local float i;
	btl_n1 = btl_n2 = btl_a1 = btl_a2 = 0;
	btl_pln = 0;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (!Battle_Player(p)) continue;
		btl_pl[btl_pln] = p;
		btl_pln += 1;
		if (p.btl_team == BTL_FFA) { btl_n1 += 1; if (!p.btl_out) btl_a1 += 1; }      // P2796: all in the first pair
		if (p.btl_team == BTL_RED) { btl_n1 += 1; if (!p.btl_out) btl_a1 += 1; }
		if (p.btl_team == BTL_BLUE) { btl_n2 += 1; if (!p.btl_out) btl_a2 += 1; }
	}
};
// P2796 (after Battle_Count): there are two to play against each other; and too few of them still stand.
float() Battle_Enough = { if (btl_ffa) return btl_n1 > 1; return btl_n1 && btl_n2; };
float() Battle_Decided = { if (btl_ffa) return btl_a1 < 2; return !btl_a1 || !btl_a2; };
// The one left of a free for all, or at the clock's end the standing one with the most knockouts this round; world: a draw.
entity() Battle_FfaBest =
{
	local entity best;
	local float i, k, bk, n;
	best = world;
	bk = -1;
	n = 0;
	for (i = 0; i < btl_pln; i += 1)
	{
		if (btl_pl[i].btl_team != BTL_FFA || btl_pl[i].btl_out) continue;
		k = btl_pl[i].btl_rknocks;
		if (k > bk) { bk = k; best = btl_pl[i]; n = 1; }
		else if (k == bk) n += 1;
	}
	return (n == 1) ? best : world;
};

// Reliable (10, MULTICAST_ONE_R_NOSPECS) for knockouts and rounds; the ball sounds go unreliable.
entity btl_sendskip;            // P2553: a client Battle_Send leaves out (it shows the event itself)
void(float ev, float a, float b, float c, vector at, float reliable) Battle_Send =
{
	local entity to, oldmsg;
	local float i;
	oldmsg = msg_entity;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		to = edict_num(i);
		if (to == btl_sendskip) continue;
		if (clienttype(to) != CLIENTTYPE_REAL || strcmp(infokey(to, "_battle"), "1")) continue;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, ev);
		WriteByte(MSG_MULTICAST, a); WriteByte(MSG_MULTICAST, b); WriteByte(MSG_MULTICAST, c);
		WriteFloat(MSG_MULTICAST, at_x); WriteFloat(MSG_MULTICAST, at_y); WriteFloat(MSG_MULTICAST, at_z);
		msg_entity = to;
		multicast(at, reliable ? 10 : 9);
	}
	msg_entity = oldmsg;
};

void(entity p, string s) Battle_Tell = { sprint(p, PRINT_HIGH, strcat("^5battle:^7 ", s, "\n")); };

// ---- holds -------------------------------------------------------------------------------
// As Tour_Hold: run_pmhold runs no mover tick and MOVETYPE_NONE stops the client predicting one.
void(entity p) Battle_Hold =
{
	if (!p.btl_hold)
	{
		SV_SpecRelease(p, "battle");
		SV_SaveLocCancel(p);
		if (p.run_t_state) SV_TimerVoid(p, "battle");
		p.btl_hold = TRUE;
	}
	p.run_pmhold = TRUE;
	p.movetype = MOVETYPE_NONE;
	p.velocity = '0 0 0';
};

void(entity p) Battle_Unhold =
{
	if (!p.btl_hold) return;
	p.btl_hold = FALSE;
	p.run_pmhold = FALSE;
	if (p.movetype == MOVETYPE_NONE) p.movetype = MOVETYPE_WALK;
};

float(entity p) Battle_PreThink =
{
	if (p.btl_lw) Battle_LastWordCommand(p);
	if (!p.btl_hold) return FALSE;
	p.run_pmhold = TRUE;
	p.movetype = MOVETYPE_NONE;
	p.velocity = '0 0 0';
	return TRUE;
};

// Out of the round: the spectate hold (SV_SpecStart's snapshot, without its run checks) on t,
// else on anyone; with nobody to watch, a battle hold where the body is.
void(entity p, entity t) Battle_Spectate =
{
	if (!t || !SV_SpecTarget(p, t)) t = SV_SpecPick(p, 0);
	if (!t)
	{
		if (!p.run_sp_phase) Battle_Hold(p);
		return;
	}
	if (!p.run_sp_phase)
	{
		Battle_Unhold(p);
		if (p.run_t_state) SV_TimerVoid(p, "battle");
		p.velocity = '0 0 0';
		p.run_sp_org = p.origin;
		p.run_sp_vel = '0 0 0';
		p.run_sp_gnd = p.flags & FL_ONGROUND;
		p.run_sp_gent = p.groundentity;
		p.run_sp_t0 = time;
		p.run_sp_move = MOVETYPE_WALK;
		p.run_sp_eyeat = 0;
		p.run_sp_trig = FALSE;
		p.movetype = MOVETYPE_NONE;
		p.run_pmhold = 1;
		p.run_t_flags = p.run_t_flags | TF_FROZEN;
	}
	if (p.pb_watch != t || p.run_sp_phase != 1) SV_SpecWatch(p, t);
};

// ---- spawns --------------------------------------------------------------------------------
// Red takes the terrorist spawns and blue the counter-terrorist ones. A map without both
// splits all its spawn points between the two that lie farthest apart.
entity btl_cand[64];
float btl_ncand;
float(entity s) Battle_SpotFree =
{
	local entity p;
	local float i;
	local vector d;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (!Battle_Player(p) || p.btl_out) continue;
		d = p.origin - s.origin;
		if (fabs(d_z) < 80 && d_x * d_x + d_y * d_y < 40 * 40) return FALSE;
	}
	return TRUE;
};

void(string cn) Battle_AddClass =
{
	local entity e;
	for (e = find(world, classname, cn); e && btl_ncand < 64; e = find(e, classname, cn))
	{
		btl_cand[btl_ncand] = e;
		btl_ncand += 1;
	}
};

entity(entity p) Battle_Spot =
{
	local entity a, b, e, pick;
	local float i, j, d, best, n, free;
	if (!btl_on || !p.btl_team || p.btl_out) return world;
	btl_ncand = 0;
	if (btl_ffa)
	{	// P2896 (Lex): the map's deathmatch spawns once there are enough for everyone playing, else (P2796) both sides'
		Battle_AddClass("info_player_deathmatch");
		if (btl_ncand < max(4, btl_n1))
		{
			btl_ncand = 0;
			Battle_AddClass("info_player_terrorist");
			Battle_AddClass("info_player_counterterrorist");
		}
	}
	if (btl_ffa && btl_ncand) { }
	else if (find(world, classname, "info_player_terrorist") && find(world, classname, "info_player_counterterrorist"))
		Battle_AddClass(p.btl_team == BTL_RED ? "info_player_terrorist" : "info_player_counterterrorist");
	else
	{
		Battle_AddClass("info_player_start");
		Battle_AddClass("info_player_deathmatch");
		Battle_AddClass("info_player_teamspawn");
		Battle_AddClass("info_player_terrorist");
		Battle_AddClass("info_player_counterterrorist");
		if (btl_ncand >= 2) if (!btl_ffa)
		{
			best = -1;
			a = b = world;
			for (i = 0; i < btl_ncand; i += 1)
			for (j = i + 1; j < btl_ncand; j += 1)
			{
				d = vlen(btl_cand[i].origin - btl_cand[j].origin);
				if (d > best) { best = d; a = btl_cand[i]; b = btl_cand[j]; }
			}
			if (p.btl_team == BTL_BLUE) { e = a; a = b; b = e; }
			n = 0;
			for (i = 0; i < btl_ncand; i += 1)
			{
				e = btl_cand[i];
				if (vlen(e.origin - a.origin) <= vlen(e.origin - b.origin)) { btl_cand[n] = e; n += 1; }
			}
			btl_ncand = n;
		}
	}
	if (!btl_ncand) return world;
	pick = world;
	free = 0;
	for (i = 0; i < btl_ncand; i += 1)
	if (Battle_SpotFree(btl_cand[i]))
	{
		free += 1;
		if (random() * free < 1) pick = btl_cand[i];
	}
	if (!pick) pick = btl_cand[floor(random() * btl_ncand) % btl_ncand];
	if (cvar("developer") >= 2) print(sprintf("battle: %s starts at %s %v, one of %g\n", p.netname, pick.classname, pick.origin, btl_ncand));
	return pick;
};

// The full respawn (every hold, replay and save released); Battle_Spawned arms it.
void(entity p) Battle_Respawn =
{
	local entity o;
	if (!Battle_Player(p)) return;
	Battle_Unhold(p);
	o = self;
	self = p;
	SV_PlayerRespawn();
	self = o;
};

// ---- balls ---------------------------------------------------------------------------------
float(entity to, float flags) Battle_BallSend =
{
	WriteByte(MSG_ENTITY, ENTWIRE_TYPED);
	WriteByte(MSG_ENTITY, ENTWIRE_BALL2);
	WriteByte(MSG_ENTITY, self.btl_bstate);
	WriteByte(MSG_ENTITY, self.btl_bowner ? num_for_edict(self.btl_bowner) : 0);
	WriteFloat(MSG_ENTITY, self.origin_x); WriteFloat(MSG_ENTITY, self.origin_y); WriteFloat(MSG_ENTITY, self.origin_z);
	WriteFloat(MSG_ENTITY, self.velocity_x); WriteFloat(MSG_ENTITY, self.velocity_y); WriteFloat(MSG_ENTITY, self.velocity_z);
	WriteFloat(MSG_ENTITY, time - self.btl_bt0);
	WriteByte(MSG_ENTITY, (self.btl_hot > time) + 2 * min(self.btl_parry, 100));     // P2563: and its parries (it burns)
	WriteByte(MSG_ENTITY, self.btl_kind);
	WriteByte(MSG_ENTITY, (self.btl_dtgt && self.btl_hot > time) ? num_for_edict(self.btl_dtgt) : 0);
	return TRUE;
};

// P2893: a drifting ball's path, for a swing that meets it where the swinger saw it (Battle_BallAt): a curve is no longer
// the two arcs .btl_sego and .btl_psego keep. 24 places 0.05 s apart, past STICK_REWIND_MAX; a ball without one flies straight.
#define BTL_RINGS 32
#define BTL_RINGN 24
vector btl_ringo[BTL_RINGS * BTL_RINGN], btl_ringv[BTL_RINGS * BTL_RINGN];
float btl_ringt[BTL_RINGS * BTL_RINGN];
entity btl_ringof[BTL_RINGS];
float(entity b) Battle_RingTake =
{
	local float i, k;
	local entity e;
	if (b.btl_ring) return TRUE;
	for (i = 0; i < BTL_RINGS; i += 1)
	{
		e = btl_ringof[i];
		if (e) if (!wasfreed(e)) if (e.btl_ring == i + 1) continue;
		btl_ringof[i] = b;
		b.btl_ring = i + 1;
		b.btl_ringi = 0;
		for (k = 0; k < BTL_RINGN; k += 1) btl_ringt[i * BTL_RINGN + k] = 0;
		return TRUE;
	}
	return FALSE;
};
void(entity b, vector o, vector v) Battle_RingPush =
{
	local float k;
	if (!b.btl_ring) return;
	k = (b.btl_ring - 1) * BTL_RINGN + b.btl_ringi % BTL_RINGN;
	btl_ringo[k] = o; btl_ringv[k] = v; btl_ringt[k] = time;
	b.btl_ringi += 1;
	b.btl_ringat = time + 0.05;
};

void(entity b) Battle_BallFree =
{
	if (b.btl_bowner) if (b.btl_bowner.btl_toss == b) b.btl_bowner.btl_toss = world;
	btl_nballs = max(0, btl_nballs - 1);
	remove(b);
};

entity(entity owner, float st, vector org, vector vel) Battle_BallNew =
{
	local entity b, e;
	if (btl_nballs >= BTL_BALLS_CAP)
	{	// the oldest ball at rest goes
		b = world;
		for (e = find(world, classname, "btl_ball"); e; e = find(e, classname, "btl_ball"))
			if (e.btl_bstate == BTL_B_REST) if (!b || e.btl_bt0 < b.btl_bt0) b = e;
		if (!b) return world;
		Battle_BallFree(b);
	}
	b = spawn();
	b.classname = "btl_ball";
	b.solid = SOLID_NOT;
	b.movetype = MOVETYPE_NONE;
	b.hitcontentsmaski = BTL_BALLMASK;      // P2527: grates (CONTENTBIT_MONSTERCLIP) stop it, players' clips do not
	setsize(b, BTL_BALL_MINS, BTL_BALL_MAXS);
	setorigin(b, org);
	b.velocity = vel;
	b.btl_bowner = owner;
	b.btl_bstate = st;
	b.btl_bt0 = time;
	b.btl_bpick = time + 0.5;
	b.SendEntity = Battle_BallSend;
	b.SendFlags = 1;
	btl_nballs += 1;
	return b;
};

// P2604: the grenade's template offset puts a baseball inside the wall.
// Drop it from the chute itself, just like a loose ball, with no attacker.
void(entity maker) Battle_DispenseBall =
{
	local entity b;
	if (!btl_on || btl_bomb || !maker || btl_nballs >= BTL_BALLS_CAP) return;
	if (strncmp(maker.targetname, "deagle", 6) || strncmp(maker.tpl_maker, "temp", 4)) return;    // P2651: xdre4m has six
	b = Battle_BallNew(world, BTL_B_FLY, maker.origin, '0 0 0');
	if (b) b.btl_kind = 1;          // P2894 (Lex): the map's grenades are fireballs
};

vector(entity o, float age) Battle_TossPos =
{
	local vector off;
	off = Battle_Toss(age);
	makevectors([0, o.v_angle_y, 0]);
	return Stick_Chest(o) + v_forward * off_x + v_right * off_y + v_up * off_z;
};

void(entity b, vector vel) Battle_BallLoose =
{
	if (b.btl_bowner) if (b.btl_bowner.btl_toss == b) b.btl_bowner.btl_toss = world;
	b.btl_bstate = BTL_B_FLY;
	b.btl_bt0 = time;
	b.velocity = vel;
	b.btl_hot = 0;
	b.btl_btn = world;
	b.SendFlags = 1;
};

// A player who leaves or changes side no longer throws their balls in the air: no hit, no button.
void(entity p) Battle_Disown =
{
	local entity b;
	for (b = find(world, classname, "btl_ball"); b; b = find(b, classname, "btl_ball"))
		if (b.btl_bowner == p)
		{
			b.btl_bowner = world;
			b.btl_hot = 0;
		}
};

void(entity p) Battle_DropToss =
{
	local entity b;
	b = p.btl_toss;
	p.btl_toss = world;
	p.btl_whackat = 0;
	if (b) Battle_BallLoose(b, p.velocity * 0.5);
};

void(entity p) Battle_TossUp =
{
	local entity b;
	b = Battle_BallNew(p, BTL_B_TOSS, Battle_TossPos(p, 0), '0 0 0');
	if (!b) return;
	p.btl_toss = b;
	b.btl_btick = (p.run_movetick - p.btl_e3tick <= 32) ? p.btl_e3tick : p.run_movetick;     // P2545: its click's command
	p.btl_balls -= 1;
	if (p.btl_fires > 0) { p.btl_fires -= 1; b.btl_kind = 1; }      // P2894: fireballs first
	Battle_Pub(p);
	if (cvar("developer") >= 2) print(sprintf("battle: %s tossed a %s\n", p.netname, b.btl_kind ? "fireball" : "ball"));
};

// A ball presses a Source button it hits, as the thrower's +use would (without the use
// spawnflag the trace demands: a ball is the point). Once per button per flight.
void(entity t, entity b) Battle_BallButton =
{
	local entity by;
	local float greatriver;
	if (GS_Map() || !vbsp_io_on || !b.btl_bowner) return;     // a disowned ball presses nothing
	greatriver = SV_GreatriverBattle();
	if (greatriver) t = SV_ButtonInProp(t, b.origin);
	if (b.btl_btn == t) return;
	b.btl_btn = t;
	// P2599: no success cue for a locked or cooling-down switch.
	if (greatriver && t.vbsp_mv_kind == MVK_BUTTON)
		if (t.vbsp_mv_locked || t.vbsp_mv_state != TS_AT_BOTTOM) return;
	by = b.btl_bowner;
	if (t.vbsp_mv_kind == MVK_BUTTON)
		SV_ButtonUse(t, by);
	else if (t.vbsp_io_out && strstrofs(t.classname, "button", 0) >= 0)
		SV_FireOutput(t, "OnPressed", by);
	else
		return;
	Battle_Send(BTL_EV_BALL, BTL_BALL_BUTTON, by ? num_for_edict(by) : 0, 0, b.origin, FALSE);
	if (cvar("developer") >= 2) print(sprintf("battle: ball pressed %s at %v\n", t.classname, b.origin));
};

float(entity v, entity by, vector dir) Battle_Dizzy;
float btl_hitfrac;
// The nearest standing enemy along a -> e (step seconds), as the bat's body capsules see it; world if none.
// P2498: each body is tested in its own moving frame (the ball's start moved by its motion over the step),
// so a fast surfer cannot pass through between two frames.
// P2544 (latency audit): a whacked ball meets each body where its thrower's screen drew it as the ball got there
// (btl_blag back, Stick_HistAt as a swing's lag compensation): the thrower leads a target as they see it. The ball's
// own path needs no rewind: the thrower's screen draws it a round trip ahead of the server's (cl_battle.qc), which
// puts it at the same point as the bodies it drew. Within STICK_REWIND_MAX, never across a warp or hold.
float btl_hitback;
entity(entity b, vector a, vector e, float step) Battle_BallBody =
{
	local entity t, best, owner;
	local vector dir, org, mv, o0, lo, hi;
	local float len, i, hit, bd, tk, yaw, rew, back;
	local vector ra;
	owner = b.btl_bowner;
	best = world;
	bd = 2;
	yaw = back = 0;
	lo = hi = '0 0 0';
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		t = edict_num(i);
		if (t == owner || !Battle_Player(t) || !Battle_Alive(t) || t.btl_dizzy > time) continue;
		if (owner) if (!Battle_Hittable(owner, t)) continue;
		org = t.origin;
		mv = t.velocity * step;
		rew = FALSE;
		if (b.btl_blag > 0) if (b.btl_hot > time)
		{
			tk = t.run_movetick - max(0, b.btl_blag - max(0, time - t.stick_rtime)) / btl_tr;
			o0 = '0 0 0';
			if (Stick_HistAt(t, tk - step / btl_tr)) o0 = stick_rorg;
			if (Stick_HistAt(t, tk))
			{
				org = stick_rorg; yaw = stick_ryaw;
				lo = [t.mins_x, t.mins_y, stick_rlow]; hi = [t.maxs_x, t.maxs_y, stick_rtop];
				if (o0 != '0 0 0') mv = org - o0;
				rew = TRUE;
			}
		}
		ra = a + mv;     // where the ball started, seen from the body as it is (or was) then
		dir = e - ra;
		len = vlen(dir);
		if (len < 0.01) continue;
		if (rew) hit = Stick_BodyHit(ra, dir * (1 / len), len, 0);       // P2540: stick_r* from Stick_HistAt(t, tk)
		else hit = Stick_Body(t, t.origin, ra, dir * (1 / len), len, 0);
		if (hit < STICK_MISS) if (hit / len < bd) { bd = hit / len; best = t; back = rew ? vlen(t.origin - org) : 0; }
	}
	if (best) { btl_hitfrac = bd; btl_hitback = back; }
	return best;
};

void(entity b, entity hit, vector a, vector v) Battle_BallHitBody =
{
	if (Battle_Dizzy(hit, b.btl_bowner, v))
	{
		hit.btl_dzfire = (b.btl_parry > 0 || b.btl_kind);      // the feed's fire mark if this dizzy ends in a knockout
		if (b.btl_bowner) { b.btl_bowner.btl_bhits += 1; Battle_Pub(b.btl_bowner); }      // P2523: the board's ball knocks
		Battle_Send(BTL_EV_BALL, BTL_BALL_DIZZY, b.btl_bowner ? num_for_edict(b.btl_bowner) : 0, num_for_edict(hit), a, FALSE);
		Stick_Cue(b.btl_bowner ? b.btl_bowner : hit, hit, a);
	}
};
// P2563 (Lex: smooth at ping): a hot ball reaching a player with a bat who faces it waits up to their ping (at most 0.3 s)
// for their swing: their client showed the parry at the swing, and the swing reaches here a one-way trip after the ball
// reached them on their screen. It stays where it met them, unsent (clients draw it on), until a swing meets it where they
// saw it (Battle_BatBalls) or the wait ends and the hit lands as it would have (Battle_BallFly). Bots get no wait.
float(entity p, entity b, vector at, vector v) Battle_ParryWait =
{
	if (clienttype(p) != CLIENTTYPE_REAL || !Stick_IsWeapon(p.weapon) || p.btl_dizzy > time || p.btl_out) return FALSE;
	makevectors([0, p.v_angle_y, 0]);
	if (v_forward * normalize([0 - v_x, 0 - v_y, 0]) < 0.3) return FALSE;
	b.btl_pvic = p;
	b.btl_pdl = time + min(0.3, stof(infokey(p, "ping")) * 0.001 + 0.03);
	b.btl_pvel = v;
	setorigin(b, at);
	b.velocity = '0 0 0';
	if (cvar("developer") >= 2) print(sprintf("battle: ball reached %s, held %.0f ms for a parry\n", p.netname, (b.btl_pdl - time) * 1000));
	return TRUE;
};
// P2893: where player t was on its thrower's screen as ball b is there (as Battle_BallBody tests them), and their motion then.
vector btl_dat, btl_dav;
float(entity b, entity t) Battle_DriftAt =
{
	local float tk;
	local vector o1;
	if (!t || wasfreed(t) || !Battle_Alive(t) || t.btl_dizzy > time) return FALSE;
	btl_dat = t.origin + (t.mins + t.maxs) * 0.5;
	btl_dav = t.velocity;
	if (b.btl_blag <= 0) return TRUE;
	tk = t.run_movetick - max(0, b.btl_blag - max(0, time - t.stick_rtime)) / btl_tr;
	if (!Stick_HistAt(t, tk - 3)) return TRUE;
	o1 = stick_rorg;
	if (!Stick_HistAt(t, tk)) return TRUE;
	btl_dav = (stick_rorg - o1) * (1 / (3 * btl_tr));
	btl_dat = stick_rorg + [0, 0, (stick_rlow + stick_rtop) * 0.5];
	return TRUE;
};
float(entity b) Battle_DriftMost = { return bound(0, cvar("battle_drift"), 4000) * (b.btl_kind ? BTL_FIRE_DRIFT : 1); };
// After a hit set b's flight and .btl_blag: the foe in sight nearest its aim.
void(entity b) Battle_DriftPick =
{
	local entity t;
	local float i, off, best;
	b.btl_dtgt = world;
	if (Battle_DriftMost(b) <= 0 || !b.btl_bowner) return;
	best = BTL_DRIFT_CONE;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		t = edict_num(i);
		if (!Battle_Player(t)) continue;
		if (!Battle_Hittable(b.btl_bowner, t)) continue;
		if (!Battle_DriftAt(b, t)) continue;
		off = Battle_DriftOff(b.origin, b.velocity, btl_dat, btl_dav, cvar("sv_gravity") * 0.8);
		if (off >= best) continue;
		traceline(b.origin, btl_dat, MOVE_NOMONSTERS, b);
		if (trace_fraction < 1) continue;
		best = off;
		b.btl_dtgt = t;
	}
	if (b.btl_dtgt) if (!Battle_RingTake(b)) b.btl_dtgt = world;
	if (cvar("developer") >= 2) print(sprintf("battle: hit at %s, %.1f degrees off\n", b.btl_dtgt ? b.btl_dtgt.netname : "nobody", b.btl_dtgt ? best * 57.3 : 0));
};
void(entity b, float dt) Battle_BallFly =
{
	local vector a, e, v, n, we;
	local float i, vn, rest, left, wf, bounced;
	local entity hit, went;
	if (b.btl_pvic)
	{	// P2563: held for a parry (Battle_ParryWait): their swing's contact phase meets it (as the client shows it), or the hit lands
		if (time < b.btl_pdl) if (!wasfreed(b.btl_pvic)) if (Battle_Alive(b.btl_pvic))
		{
			Battle_SwingMeets(b.btl_pvic, b, b.origin, b.btl_pvel);
			return;
		}
		hit = b.btl_pvic;
		b.btl_pvic = world;
		if (cvar("developer") >= 2) print(sprintf("battle: no parry from %s: the ball hits\n", hit.netname));
		if (!wasfreed(hit)) if (Battle_Alive(hit)) Battle_BallHitBody(b, hit, b.origin, b.btl_pvel);
		b.velocity = b.btl_pvel * -0.18 + '0 0 140';
		b.btl_hot = 0;
		b.btl_psego = b.btl_sego; b.btl_psegv = b.btl_segv; b.btl_psegt = b.btl_segt;
		b.btl_sego = b.origin; b.btl_segv = b.velocity; b.btl_segt = time;
		Battle_RingPush(b, b.origin, b.velocity);
		b.SendFlags = 1;
		return;
	}
	if (b.btl_segt < b.btl_bt0)
	{	// P2563: a new flight (Battle_BallAt)
		b.btl_psegt = 0;
		b.btl_sego = b.origin; b.btl_segv = b.velocity; b.btl_segt = b.btl_bt0;
		Battle_RingPush(b, b.origin, b.velocity);
	}
	v = b.velocity;
	if (b.btl_dtgt) if (b.btl_hot > time)
	{	// P2893: towards the player it was hit at
		if (Battle_DriftAt(b, b.btl_dtgt))
			v += Battle_Drift(b.origin, v, btl_dat, btl_dav, cvar("sv_gravity") * 0.8, Battle_DriftMost(b)) * dt;
		else b.btl_dtgt = world;        // out, or dizzy already
		if (time >= b.btl_ringat) Battle_RingPush(b, b.origin, v);
	}
	v_z -= cvar("sv_gravity") * 0.8 * dt;
	a = b.origin;
	left = dt;
	rest = bounced = FALSE;
	for (i = 0; i < 3 && left > 0; i += 1)
	{
		e = a + v * left;
		// P2498: the world first, then bodies only short of it (no hits through a wall)
		tracebox(a, BTL_BALL_MINS, BTL_BALL_MAXS, e, MOVE_NOMONSTERS, b);
		if (trace_startsolid || trace_allsolid)
		{
			rest = TRUE;
			break;
		}
		we = trace_endpos; wf = trace_fraction; n = trace_plane_normal; went = trace_ent;
		if (b.btl_hot > time)
		{
			hit = Battle_BallBody(b, a, we, left * wf);
			if (hit) if (Battle_SwingMeets(hit, b, a + (we - a) * btl_hitfrac, v)) return;     // P2563: parried at the body
			if (hit) if (Battle_ParryWait(hit, b, a + (we - a) * btl_hitfrac, v)) return;     // P2563: or held for their swing
			if (hit)
			{
				a = a + (we - a) * btl_hitfrac;
				bounced = TRUE;
				if (cvar("developer") >= 2) print(sprintf("battle: ball hit %s, its body %.0f ms back (%.0f units from where it is now)\n", hit.netname, b.btl_blag * 1000, btl_hitback));
				Battle_BallHitBody(b, hit, a, v);
				v = v * -0.18 + '0 0 140';
				b.btl_hot = 0;
				break;
			}
		}
		a = we;
		if (wf == 1) break;
		if (went && went != world) Battle_BallButton(went, b);
		bounced = TRUE;
		vn = v * n;
		if (-vn > 200) if (time >= b.btl_bimpat)
		{	// P2550: the surface's CS:S impact sound, at most every 0.08 s a ball
			b.btl_bimpat = time + 0.08;
			btl_sendskip = b.btl_bwhacked ? b.btl_bowner : world;
			Battle_Send(BTL_EV_BALL, BTL_BALL_IMPACT, Stick_NormalZ(n), Stick_NormalYaw(n), we, FALSE);
			btl_sendskip = world;
		}
		// P2549 (Lex): a hit ball does 25 to a breakable, once a flight
		if (b.btl_hot > time) if (went) if (went != world) if (went.vbsp_brk == 2) if (!b.btl_bbrk)
		{
			b.btl_bbrk = TRUE;
			if (cvar("developer") >= 2) print(sprintf("battle: ball hit %s %s for 25\n", went.classname, went.model));
			SV_EntityDamage(went, b.btl_bowner, 25);
		}
		v = (v - n * (vn * 1.55)) * 0.86;
		left = left * (1 - wf);
		if (n_z > 0.7 && vlen(v) < 70) { rest = TRUE; break; }
	}
	setorigin(b, a);
	b.velocity = rest ? '0 0 0' : v;
	if (vlen(v) < 300) b.btl_hot = 0;
	if (bounced) if (!rest)
	{	// P2563: its flight from here
		b.btl_psego = b.btl_sego; b.btl_psegv = b.btl_segv; b.btl_psegt = b.btl_segt;
		b.btl_sego = a; b.btl_segv = v; b.btl_segt = time;
		b.btl_dtgt = world;         // P2893: its first way only
		Battle_RingPush(b, a, v);
	}
	if (!b.btl_hot) { b.btl_parry = 0; b.btl_dtgt = world; }     // P2563: out, not burning
	if (rest)
	{
		b.btl_bstate = BTL_B_REST;
		b.btl_bwhacked = FALSE;
		b.btl_bnext = 0;
		b.btl_bpick = time + 0.5;
		b.btl_bowner = b.btl_dtgt = world;
		b.btl_ring = 0;
	}
	if (rest || bounced || time >= b.btl_bsendat)
	{	// P2498: 20 a second in the air and at each turn; the client runs it on between
		b.SendFlags = 1;
		b.btl_bsendat = time + 0.05;
	}
};

// The bat met the toss at its contact moment: the hand-to-sweet-spot gap sets the speed.
// P2563 (Lex: hit back the balls thrown at you, and balls on the ground; a parry sets the ball alight and sends it 20%
// faster each time). A swing's shaft samples (Stick_Sample) test every ball near: one in flight where the swinger saw it
// (its flight rewound by their view age, Stick_ViewAge, as P2544 rewinds a ball's targets), one at rest where it lies.
#define BTL_BAT_R 14            // the ball's 3.6, the shaft's ~4.8 and slack
#define BTL_PARRY_GAIN 1.2
#define BTL_BALL_MAXSPEED 6000  // 10 parries from a full whack; its trace steps 90 units a tick there
vector(entity b, float t) Battle_BallAt =
{
	local float g, dt, i, k;
	local vector o, v;
	if (b.btl_bstate != BTL_B_FLY || !b.btl_segt || t >= time) return b.origin;
	g = cvar("sv_gravity") * 0.8;
	if (b.btl_ring)
		for (i = 1; i <= BTL_RINGN && i <= b.btl_ringi; i += 1)
		{	// P2893: the newest place it was at by then
			k = (b.btl_ring - 1) * BTL_RINGN + (b.btl_ringi - i) % BTL_RINGN;
			if (btl_ringt[k] > t) continue;
			dt = t - btl_ringt[k];
			return btl_ringo[k] + btl_ringv[k] * dt - [0, 0, 0.5 * g * dt * dt];
		}
	if (t >= b.btl_segt) { o = b.btl_sego; v = b.btl_segv; dt = t - b.btl_segt; }
	else if (b.btl_psegt) if (t >= b.btl_psegt) { o = b.btl_psego; v = b.btl_psegv; dt = t - b.btl_psegt; }
	else return b.btl_psego;
	else return b.btl_sego;
	return o + v * dt - [0, 0, 0.5 * g * dt * dt];
};
float(entity p, vector chest, float reach) Battle_BallsNear =
{
	local entity b;
	local vector d;
	local float r;
	if (!btl_on || btl_bomb) return FALSE;
	for (b = find(world, classname, "btl_ball"); b; b = find(b, classname, "btl_ball"))
	{
		if (b.btl_bstate != BTL_B_FLY && b.btl_bstate != BTL_B_REST) continue;
		d = b.origin - chest;
		r = reach;
		if (b.btl_bstate == BTL_B_FLY) r += vlen(b.velocity) * min(STICK_REWIND_MAX, Stick_ViewAge(p) + 0.1);
		if (d * d < r * r) return TRUE;
	}
	return FALSE;
};
void(entity p, entity b, vector at, float along) Battle_BatBall =
{
	local vector ang, dir, ch;
	local float speed, parry, low, k;
	parry = (b.btl_bstate == BTL_B_FLY && b.btl_hot > time && b.btl_bowner != p);
	ch = Stick_Chest(p);
	low = (b.btl_bstate == BTL_B_REST || at_z < ch_z - 24);
	ang = p.v_angle;
	ang_x = bound(-45, ang_x, 45);
	makevectors(ang);
	dir = normalize(v_forward + '0 0 0.06');
	if (low) { makevectors([0, p.v_angle_y, 0]); dir = normalize(v_forward + '0 0 0.45'); }     // off the floor: a lofted chip
	k = b.btl_kind ? BTL_FIRE_SPEED : 1;     // P2894
	if (parry) { b.btl_parry += 1; speed = max(1300 * k, vlen(b.btl_pvic ? b.btl_pvel : b.velocity) * BTL_PARRY_GAIN); btl_lastparry = b; }
	else { b.btl_parry = 0; speed = (low ? 1000 : 1300) * k; }
	speed = min(speed, BTL_BALL_MAXSPEED);
	if (b.btl_bstate == BTL_B_REST) at = b.origin + '0 0 2';
	setorigin(b, at);
	b.btl_pvic = world;
	b.btl_bstate = BTL_B_FLY;
	b.btl_bt0 = time;
	b.btl_batsw = p.stick_start;
	b.velocity = p.velocity + dir * speed;
	b.btl_bowner = p;
	b.btl_hot = time + 4;
	b.btl_btn = world;
	b.btl_bbrk = FALSE;
	b.btl_bwhacked = TRUE;
	b.SendFlags = 1;
	b.btl_blag = (clienttype(p) == CLIENTTYPE_REAL) ? min(STICK_REWIND_MAX, Stick_ViewAge(p) + (p.stick_dcal ? p.stick_dlag : STICK_DRAWN)) : 0;     // P2544
	Battle_DriftPick(b);
	Stick_Cue(p, p, at);
	Battle_Send(BTL_EV_BALL, parry ? BTL_BALL_PARRY : BTL_BALL_WHACK, num_for_edict(p), min(b.btl_parry, 255), at, FALSE);
	if (cvar("developer") >= 2) print(sprintf("battle: %s %s a ball %.0f u/s (parry %g, %.0f along, its place %.0f ms back)\n", p.netname, parry ? "parried" : (low ? "chipped" : "hit"), speed, b.btl_parry, along, (b.btl_bstate == BTL_B_FLY && !low) ? Stick_ViewAge(p) * 1000 : 0));
};
void(entity p, vector grip, vector dir, float len, float age) Battle_BatBalls =
{
	local entity b;
	local vector at, c;
	local float k, lag;
	at = '0 0 0';
	lag = (clienttype(p) == CLIENTTYPE_REAL) ? min(STICK_REWIND_MAX, Stick_ViewAge(p)) : 0;
	for (b = find(world, classname, "btl_ball"); b; b = find(b, classname, "btl_ball"))
	{
		if (b.btl_batsw == p.stick_start) continue;     // this swing has hit it
		if (b.btl_bstate == BTL_B_FLY) at = Battle_BallAt(b, p.stick_start + age - lag);
		else if (b.btl_bstate == BTL_B_REST) at = b.origin;
		else continue;
		k = bound(0, (at - grip) * dir, len);
		c = grip + dir * k;
		if (vlen(at - c) > BTL_BAT_R) continue;
		if (!Stick_Clear(p, grip, c)) continue;
		Battle_BatBall(p, b, at, k);
		return;
	}
};
// P2563: a ball that reaches a body whose swing is in its contact phase, facing it, was met by the bat (the server saw
// both in one frame); Battle_BallFly asks before it dizzies.
float(entity p, entity b, vector at, vector v) Battle_SwingMeets =
{
	local float age;
	if (!Stick_IsWeapon(p.weapon) || !p.stick_start) return FALSE;
	age = time - p.stick_start;
	if (age < STICK_WINDUP - 0.05 || age > STICK_WINDUP + STICK_DRIVE + 0.05) return FALSE;
	makevectors([0, p.v_angle_y, 0]);
	if (v_forward * normalize([0 - v_x, 0 - v_y, 0]) < 0.3) return FALSE;
	if (b.btl_batsw == p.stick_start) return FALSE;
	Battle_BatBall(p, b, at, 0);
	return TRUE;
};

void(entity p) Battle_Whack =
{
	local entity b;
	local float age, h, q, speed, sage;
	local vector ang, dir, at, off;
	b = p.btl_toss;
	if (!b || b.btl_bstate != BTL_B_TOSS) return;
	// P2545 (Lex, latency audit): the toss's age at the bat by the client's own command clock (ticks between the toss's
	// and the swing's commands), as its shown whack judged it; the packets' arrival frames put network jitter in it
	age = time - b.btl_bt0;
	sage = age;
	if (b.btl_btick > 0) if (p.btl_swtick >= b.btl_btick) if ((p.btl_swtick - b.btl_btick) * btl_tr < 2)
		age = (p.btl_swtick - b.btl_btick) * btl_tr + BTL_CONTACT;
	off = Battle_Toss(age);
	h = off_z;
	if (age < 0.25 || fabs(h - BTL_SWEET) > BTL_WINDOW)
	{
		if (cvar("developer") >= 2) print(sprintf("battle: %s missed the ball (age %.3f, by arrival %.3f; height %.1f)\n", p.netname, age, sage, h));
		return;
	}
	q = 1 - fabs(h - BTL_SWEET) / BTL_WINDOW;
	speed = (1050 + 650 * q) * (b.btl_kind ? BTL_FIRE_SPEED : 1);
	ang = p.v_angle;
	ang_x = bound(-45, ang_x, 45);
	makevectors(ang);
	dir = normalize(v_forward + '0 0 0.06');
	at = Battle_TossPos(p, age);
	setorigin(b, at);
	p.btl_toss = world;
	b.btl_bstate = BTL_B_FLY;
	b.btl_bt0 = time;
	b.velocity = p.velocity + dir * speed;
	b.btl_hot = time + 4;
	b.btl_btn = world;
	b.btl_bwhacked = TRUE;           // P2553
	b.SendFlags = 1;
	b.btl_blag = (clienttype(p) == CLIENTTYPE_REAL) ? min(STICK_REWIND_MAX, Stick_ViewAge(p) + (p.stick_dcal ? p.stick_dlag : STICK_DRAWN)) : 0;     // P2544
	Battle_DriftPick(b);
	Stick_Cue(p, p, at);
	Battle_Send(BTL_EV_BALL, BTL_BALL_WHACK, num_for_edict(p), 0, at, FALSE);
	if (cvar("developer") >= 2) print(sprintf("battle: %s whacked the ball %.0f u/s (age %.3f, by arrival %.3f; height %.1f; targets %.0f ms back)\n", p.netname, speed, age, sage, h, b.btl_blag * 1000));
};

void(entity b) Battle_BallThink =
{
	local entity o, p;
	local float age, i, near;
	local vector d, np;
	if (b.btl_bstate == BTL_B_TOSS)
	{
		o = b.btl_bowner;
		age = time - b.btl_bt0;
		if (!o || o.btl_toss != b || !Battle_Alive(o) || o.btl_dizzy > time)
		{
			Battle_BallLoose(b, o ? o.velocity * 0.5 : '0 0 0');
			return;
		}
		if (age >= BTL_TOSS_LIFE)
		{	// dropped: it keeps the hand's fall and the owner's motion
			Battle_BallLoose(b, o.velocity + [0, 0, BTL_TOSS_VZ - BTL_TOSS_G * age]);
			return;
		}
		np = Battle_TossPos(o, age);
		// P2513: a missed toss falls past the feet by 0.7 s: it meets the floor (or a wall) there and drops,
		// instead of going on into it and being let go inside or under the map
		if (vlen(np - b.origin) < 256) tracebox(b.origin, BTL_BALL_MINS, BTL_BALL_MAXS, np, MOVE_NOMONSTERS, b);
		else trace_fraction = 1;        // a teleport carried it
		if (!trace_startsolid) if (trace_fraction < 1)
		{
			setorigin(b, trace_endpos);
			Battle_BallLoose(b, o.velocity + [0, 0, BTL_TOSS_VZ - BTL_TOSS_G * age]);
			if (cvar("developer") >= 2) print(sprintf("battle: %s's toss met the world at %.2f s\n", o.netname, age));
			return;
		}
		setorigin(b, np);
		return;
	}
	if (b.btl_bstate == BTL_B_FLY)
	{
		Battle_BallFly(b, frametime);
		if (time - b.btl_bt0 > 12) Battle_BallFree(b);
		return;
	}
	if (time < b.btl_bpick) return;
	if (time < b.btl_bnext) return;
	btl_pkdists += 1;
	near = 999999999;
	for (i = 0; i < btl_pln; i += 1)
	{	// every player, eligible or not (one may become so next frame): Battle_InPick's box is within 165 of the ball
		d = b.origin - (btl_pl[i].origin + '0 0 20');
		near = min(near, d * d);
	}
	near = sqrt(near) - 165;
	if (near > 150) { b.btl_bnext = time + min(0.25, near / 4000); return; }     // 4000 u/s: past sv_maxvelocity
	btl_pktests += 1;
	for (i = 0; i < btl_pickn; i += 1)
	{	// Battle_BallsFrame's list of who may pick up, the box test first (peer ea57b0's profile: balls x slots a frame)
		p = btl_pickp[i];
		if (!Battle_InPick(b.origin, p.origin + [0, 0, p.mins_z], p.maxs_z - p.mins_z)) continue;
		if ((b.btl_kind ? p.btl_fires : p.btl_balls) >= BTL_MAXBALLS) continue;     // filled by another ball this frame, or (P2894) no baseball left to swap
		traceline(b.origin, p.origin + '0 0 20', MOVE_NOMONSTERS, b);
		if (trace_fraction < 1) continue;     // P2498: not through a wall
		p.btl_balls = min(BTL_MAXBALLS, p.btl_balls + 1);     // P2894: a fireball takes a baseball's place in full hands
		if (b.btl_kind) p.btl_fires += 1;
		Battle_Pub(p);
		if (cvar("developer") >= 2) print(sprintf("battle: %s picked up a %s at %v (%g now, %g of them fire)\n", p.netname, b.btl_kind ? "fireball" : "ball", b.origin, p.btl_balls, p.btl_fires));
		Battle_BallFree(b);
		return;
	}
};

void() Battle_BallsClear =
{
	local entity b, nb;
	for (b = find(world, classname, "btl_ball"); b; b = nb)
	{
		nb = find(b, classname, "btl_ball");
		Battle_BallFree(b);
	}
	btl_nballs = 0;
};

entity(vector at, float dropped, float kind) Battle_StickNew;
// P2537: the pass entity of placement traces, with a mask: a world pass traces past grates (player|monster clip),
// which the spawn floor of greatriver partly is.
entity btl_sprobe;
entity(float mask) Battle_SProbe =
{
	if (!btl_sprobe) btl_sprobe = spawn();
	btl_sprobe.hitcontentsmaski = mask;
	return btl_sprobe;
};
// P2537/P2538 (Lex): a ball on the floor under each of the map's weapons, a stick over each scout's, a lance over each AWP's.
float() Battle_SpotsSpawn =
{
	local float i, nb, ns, nf;
	local vector o;
	local entity b;
	nb = ns = nf = 0;
	for (i = 0; i < btl_nspots; i += 1)
	{
		o = btl_spot[i];
		if (btl_spotkind[i] >= BTL_SPOT_STICK)
		{
			Battle_StickNew(o, FALSE, (btl_spotkind[i] == BTL_SPOT_LANCE) ? FS_WEAPON_ADMINSTICK : FS_WEAPON_STICK);
			ns += 1;
			continue;
		}
		tracebox(o + '0 0 8', BTL_BALL_MINS, BTL_BALL_MAXS, o - '0 0 512', MOVE_NOMONSTERS, Battle_SProbe(BTL_BALLMASK));
		if (trace_startsolid) tracebox(o + '0 0 24', BTL_BALL_MINS, BTL_BALL_MAXS, o - '0 0 512', MOVE_NOMONSTERS, Battle_SProbe(BTL_BALLMASK));     // in a rack
		if (trace_startsolid || trace_fraction == 1) continue;
		b = Battle_BallNew(world, BTL_B_REST, trace_endpos, '0 0 0');
		if (!b) continue;
		nb += 1;
		if (btl_spotkind[i] == BTL_SPOT_FIRE) { b.btl_kind = 1; nf += 1; }
	}
	if (cvar("developer") >= 2) print(sprintf("battle: %g balls (%g of them fire) and %g sticks on the map's %g weapon spots\n", nb, nf, ns, btl_nspots));
	return btl_nspots > 0;
};

// Loose balls to find: the map's weapon spots (P2537), else teleport destinations (a surf map's stage starts), else spawns.
void() Battle_BallsSpawn =
{
	local float n, i, k;
	local entity e;
	local vector o;
	if (Battle_SpotsSpawn()) return;
	n = bound(0, cvar("battle_ballspawns"), 24);
	btl_ncand = 0;
	Battle_AddClass("info_teleport_destination");
	if (btl_ncand < n)
	{
		Battle_AddClass("info_player_terrorist");
		Battle_AddClass("info_player_counterterrorist");
		Battle_AddClass("info_player_start");
	}
	for (k = 0; k < n && btl_ncand > 0; k += 1)
	{
		i = floor(random() * btl_ncand) % btl_ncand;
		e = btl_cand[i];
		btl_ncand -= 1;
		btl_cand[i] = btl_cand[btl_ncand];
		o = e.origin + '0 0 8';
		tracebox(o, BTL_BALL_MINS, BTL_BALL_MAXS, o - '0 0 512', MOVE_NOMONSTERS, Battle_SProbe(BTL_BALLMASK));     // P2537: grates too
		if (trace_startsolid || trace_fraction == 1) continue;
		Battle_BallNew(world, BTL_B_REST, trace_endpos, '0 0 0');
	}
};

void() Battle_BallsFrame =
{
	local entity b, nb, p;
	local float i;
	if (btl_nballs <= 0) return;
	btl_pickn = 0;
	for (i = 0; i < btl_pln; i += 1)
	{
		p = btl_pl[i];
		if (!Battle_Alive(p) || p.btl_fires >= BTL_MAXBALLS || p.btl_dizzy > time || p.btl_stick == FS_WEAPON_ADMINSTICK) continue;     // P2891: only the lance takes both hands
		btl_pickp[btl_pickn] = p;
		btl_pickn += 1;
	}
	for (b = find(world, classname, "btl_ball"); b; b = nb)
	{
		nb = find(b, classname, "btl_ball");
		Battle_BallThink(b);
	}
	if (time >= btl_pkprint)
	{
		if (cvar("developer") >= 2) print(sprintf("battle: %g balls; a second's distance checks %g, pickup tests %g\n", btl_nballs, btl_pkdists, btl_pktests));
		btl_pkprint = time + 1;
		btl_pktests = btl_pkdists = 0;
	}
};

// ---- breakables (P2549) -----------------------------------------------------------------------
// Lex: bats, sticks and hit balls break the map's breakables. Here a break hides it (sv_entities.qc
// SV_BreakableBreakThen) and each round mends it, as CS does; OnBreak's outputs stay fired.
float() Battle_BreaksOn = { return btl_on; };
void(entity t) Battle_BreakHide =
{
	t.btl_broke = TRUE;
	t.solid = SOLID_NOT;
	t.modelindex = 0;
	setorigin(t, t.origin);
};
void() Battle_BreaksMend =
{
	local entity e;
	local float n;
	PP_HomeAll();
	n = 0;
	for (e = nextent(world); e; e = nextent(e))
		if (e.btl_broke)
		{
			n += 1;
			e.btl_broke = FALSE;
			e.solid = SOLID_BSP;
			setmodel(e, e.model);
			e.health = e.btl_hp0;
			e.vbsp_brk = e.btl_brk0;
		}
	if (n) if (cvar("developer") >= 2) print(sprintf("battle: %g breakables mended\n", n));
};

// ---- the stick (P2538) -------------------------------------------------------------------------
// Lex: the map's scouts are sticks to pick up, longer than the bat (Stick_Length), and its AWPs lances (P2891), longer still
// but no balls with one (they drop round you as you take it). Yours until a knockout drops it where you fell. Drawn
// floating, bobbing and turning (cl_battle.qc); the ones lying about go at the round's end.
.float btl_skind;               // P2891: its weapon number
.float btl_showat;              // P2897: not seen or taken before this
#define BTL_DROPS 12            // P2897: dropped ones kept (a Bomb Surf warm-up makes one a death)
float(entity to, float flags) Battle_StickSend =
{
	if (self.btl_showat) return FALSE;
	WriteByte(MSG_ENTITY, ENTWIRE_TYPED);
	WriteByte(MSG_ENTITY, ENTWIRE_BTLSTICK);
	WriteFloat(MSG_ENTITY, self.origin_x); WriteFloat(MSG_ENTITY, self.origin_y); WriteFloat(MSG_ENTITY, self.origin_z);
	WriteByte(MSG_ENTITY, (self.btl_sdrop ? 1 : 0) + ((self.btl_skind == FS_WEAPON_ADMINSTICK) ? 2 : 0));
	return TRUE;
};

// 30 units over the floor under at (a dropped one looks further down), else at at.
entity(vector at, float dropped, float kind) Battle_StickNew =
{
	local entity s, old;
	local float n;
	if (dropped)
	{
		n = 0;
		old = world;
		for (s = find(world, classname, "btl_stickp"); s; s = find(s, classname, "btl_stickp"))
			if (s.btl_sdrop) { n += 1; if (!old || s.btl_bt0 < old.btl_bt0) old = s; }
		if (n >= BTL_DROPS) remove(old);
	}
	tracebox(at + '0 0 8', BTL_BALL_MINS, BTL_BALL_MAXS, at - (dropped ? '0 0 2048' : '0 0 512'), MOVE_NOMONSTERS, Battle_SProbe(BTL_BALLMASK | CONTENTBIT_PLAYERCLIP));
	if (!trace_startsolid) if (trace_fraction < 1) at = trace_endpos + '0 0 30';
	s = spawn();
	s.classname = "btl_stickp";
	s.solid = SOLID_NOT;
	s.movetype = MOVETYPE_NONE;
	setorigin(s, at);
	s.btl_sdrop = dropped;
	s.btl_skind = kind;
	s.btl_bt0 = time;
	s.SendEntity = Battle_StickSend;
	s.SendFlags = 1;
	if (cvar("developer") >= 2) print(sprintf("battle: a %s %s at %v\n", (kind == FS_WEAPON_ADMINSTICK) ? "lance" : "stick", dropped ? "dropped" : "placed", at));
	return s;
};

void() Battle_SticksClear =
{
	local entity s, ns;
	for (s = find(world, classname, "btl_stickp"); s; s = ns)
	{
		ns = find(s, classname, "btl_stickp");
		remove(s);
	}
};

void(entity p) Battle_Arm;
// Lex 23 Dec ("ensure ... someone else can actually pick it up"): a stick let go here would come to rest where a player can
// stand to take it: over a floor, and no teleport or lethal hurt between here and there.
float(vector at) Battle_StickLands =
{
	local entity t, was;
	local vector end;
	local float k, hit;
	tracebox(at + '0 0 8', BTL_BALL_MINS, BTL_BALL_MAXS, at - '0 0 2048', MOVE_NOMONSTERS, Battle_SProbe(BTL_BALLMASK | CONTENTBIT_PLAYERCLIP));
	if (trace_startsolid) end = at;
	else if (trace_fraction == 1) return FALSE;
	else end = trace_endpos;
	Battle_SProbe(-1);
	was = other;
	hit = FALSE;
	for (k = 0; k < 2 && !hit; k += 1)
		for (t = find(world, classname, k ? "trigger_hurt" : "trigger_teleport"); t; t = find(t, classname, k ? "trigger_hurt" : "trigger_teleport"))
		{
			if (t.solid == SOLID_NOT || SV_Key2(t.StartDisabled, t.startdisabled)) continue;     // off: both ways a map does it
			if (k) if (t.damage < 100) continue;
			if (t.absmin_x > at_x + 16 || t.absmax_x < at_x - 16 || t.absmin_y > at_y + 16 || t.absmax_y < at_y - 16) continue;
			if (t.absmin_z > at_z + 32 || t.absmax_z < end_z) continue;
			other = t;
			tracebox(at, '-16 -16 0', '16 16 32', [at_x, at_y, min(at_z, end_z + 2)], MOVE_TRIGGERS | MOVE_OTHERONLY, btl_sprobe);
			if (trace_startsolid || trace_allsolid || trace_fraction < 1) { hit = TRUE; break; }
		}
	other = was;
	return !hit;
};

// A holder knocked out, leaving or changing side lets it go where they are; over a pit, where they last stood.
void(entity p) Battle_StickDrop =
{
	local vector at;
	local float kind;
	kind = p.btl_stick;
	if (!kind) return;
	p.btl_stick = 0;
	at = p.origin;
	if (!Battle_StickLands(at))
	{
		if (cvar("developer") >= 2) print(sprintf("battle: a stick let go at %v would be lost, back to %v\n", at, p.btl_stickfoot));
		at = p.btl_stickfoot;
	}
	Battle_StickNew(at, TRUE, kind);
};

// P2897 (Lex: "when someone dies make them drop a stick on their dead body"): Bomb Surf. The body flies off with the blast
// (push: Pose_SendCrash's), so the stick is where that throw comes down, once it has; over a pit, where they last stood.
void(entity v, vector push) Battle_BodyStick =
{
	local vector a, e, vel;
	local float t, down;
	local entity s;
	a = v.origin;
	vel = push;
	down = FALSE;
	for (t = 0; t < 3 && !down; t += 0.05)
	{
		vel_z -= cvar("sv_gravity") * 0.05;
		e = a + vel * 0.05;
		tracebox(a, BTL_BALL_MINS, BTL_BALL_MAXS, e, MOVE_NOMONSTERS, Battle_SProbe(BTL_BALLMASK | CONTENTBIT_PLAYERCLIP));
		if (trace_startsolid) break;
		a = trace_endpos;
		if (trace_fraction >= 1) continue;
		down = (trace_plane_normal_z > 0.7);
		vel = (vel - trace_plane_normal * (vel * trace_plane_normal)) * 0.8;
	}
	if (!Battle_StickLands(a)) { a = v.origin; t = 0; }
	if (!Battle_StickLands(a)) a = v.btl_stickfoot;
	if (a == '0 0 0') return;
	s = Battle_StickNew(a, TRUE, FS_WEAPON_STICK);
	s.btl_showat = time + min(t, 2);
};

void(entity p, entity s) Battle_TakeStick =
{
	local float n, k, lance;
	local entity b;
	lance = (s.btl_skind == FS_WEAPON_ADMINSTICK);
	n = 0;
	if (p.btl_stick) Battle_StickDrop(p);        // P2891: a stick for a lance
	if (lance)
	{
		Battle_DropToss(p);
		n = p.btl_balls;
		for (k = 0; k < n; k += 1)
		{	// the balls you held drop round you, for others
			makevectors([0, p.v_angle_y + 60 + k * 360 / n, 0]);
			b = Battle_BallNew(world, BTL_B_FLY, p.origin + '0 0 8', v_forward * 110 + p.velocity * 0.5 + '0 0 140');
			if (b) b.btl_kind = (k < p.btl_fires);
		}
		p.btl_balls = p.btl_fires = 0;
	}
	p.btl_stick = s.btl_skind;
	p.btl_stickfoot = s.origin;
	Battle_Arm(p);
	Battle_Pub(p);
	if (cvar("developer") >= 2) print(sprintf("battle: %s took the %s at %v, dropped %g balls\n", p.netname, lance ? "lance" : "stick", s.origin, n));
	remove(s);
	Battle_Tell(p, lance ? "the lance: the longest reach, no balls with it; yours until you are knocked out"
	                     : "the stick: longer than the bat; yours until you are knocked out");
};

void() Battle_SticksFrame =
{
	local entity s, ns, p;
	local float i;
	if (btl_state == BTL_FREEZE) return;     // P2793: and after a round, so a drop that ended it can be had
	for (i = 0; i < btl_pln; i += 1)
	{
		p = btl_pl[i];
		if (p.btl_stick || btl_bomb) if (time >= p.btl_footat) if (p.flags & FL_ONGROUND) if (Battle_Alive(p))
		{
			p.btl_footat = time + 0.25;
			if (Battle_StickLands(p.origin)) p.btl_stickfoot = p.origin;
		}
	}
	for (s = find(world, classname, "btl_stickp"); s; s = ns)
	{
		ns = find(s, classname, "btl_stickp");
		if (s.btl_showat)
		{
			if (time < s.btl_showat) continue;
			s.btl_showat = 0;
			s.btl_bt0 = time;
			s.SendFlags = 1;
		}
		if (time < s.btl_bt0 + 0.5) continue;
		for (i = 0; i < btl_pln; i += 1)
		{
			p = btl_pl[i];
			if (!Battle_InPick(s.origin - '0 0 30', p.origin + [0, 0, p.mins_z], p.maxs_z - p.mins_z)) continue;     // it floats 30 up
			if (!Battle_Alive(p) || p.btl_stick == FS_WEAPON_ADMINSTICK || p.btl_stick == s.btl_skind || p.btl_dizzy > time || p.btl_hold) continue;
			traceline(s.origin, p.origin + '0 0 20', MOVE_NOMONSTERS, Battle_SProbe(BTL_BALLMASK));
			if (trace_fraction < 1) continue;     // not through a wall
			Battle_TakeStick(p, s);
			break;
		}
	}
};

// P2537: a warm-up's or round's pickups, fresh: the map's balls and sticks (P2891: held ones stay with their holders).
void() Battle_PickupsReset =
{
	Battle_BallsClear();
	Battle_SticksClear();
	Battle_BreaksMend();             // P2549
	if (!btl_bomb) Battle_BallsSpawn();
	btl_pickups = TRUE;
	btl_pickspots = btl_nspots;
};

// ---- dizzy -----------------------------------------------------------------------------------
// The body falls under QC (the hold runs no mover tick, so no trigger touches it) until a floor,
// slides along anything steeper, and sits there until the time is up.
float(entity v, entity by, vector dir) Battle_Dizzy =
{
	if (!Battle_Alive(v) || v.btl_dizzy > time) return FALSE;
	if (btl_state != BTL_LIVE && btl_state != BTL_WAIT) return FALSE;
	Battle_DropToss(v);
	// P2511 (Lex): standing, they sit where they were hit; in the air they keep their flight and the ball
	// knocks them on along its way (battle_knock u/s, a quarter of it up)
	v.btl_fallvel = '0 0 0';
	v.btl_noctl = TRUE;         // P2536: held, then sliding: the client sends no move from the hit on
	// P2539 (latency audit): in the air the knock goes on the mover, predicted by the victim's client (a held QC flight
	// snapped its view back by its speed x the round trip and hung for others); steered by nothing (Battle_MaxSpeed)
	if (!(v.flags & FL_ONGROUND))
		v.velocity = v.velocity + (normalize([dir_x, dir_y, 0]) + '0 0 0.25') * bound(0, cvar("battle_knock"), 1500);
	else
		Battle_Hold(v);
	v.btl_dizzy = time + bound(0.5, cvar("battle_dizzy"), 10);
	v.btl_dizzyat = time;
	v.btl_dzfire = FALSE;
	v.btl_fallt = 0;
	if (cvar("developer") >= 2) print(sprintf("battle: %s dizzy at %v, %s, moving %v\n", v.netname, v.origin, (v.flags & FL_ONGROUND) ? "standing" : "in the air", v.velocity));
	Battle_Pub(v);
	return TRUE;
};

vector(entity p, float dt) Battle_Fall =
{
	local vector v, a, b, land;
	local float i;
	v = p.btl_fallvel;
	a = p.origin;
	land = '0 0 0';
	if (v == '0 0 0')
	{
		tracebox(a, p.mins, p.maxs, a - '0 0 2', MOVE_NOMONSTERS, p);
		if (trace_fraction < 1 && trace_plane_normal_z > 0.7)
		{	// every frame: the held zero-tick move does not keep it, and the pose stream's ground sits them
			p.flags = p.flags | FL_ONGROUND;
			return land;
		}
	}
	v_z = max(-3500, v_z - cvar("sv_gravity") * dt);
	for (i = 0; i < 3 && dt > 0; i += 1)
	{
		b = a + v * dt;
		tracebox(a, p.mins, p.maxs, b, MOVE_NOMONSTERS, p);
		if (trace_startsolid || trace_allsolid) { v = '0 0 0'; break; }
		a = trace_endpos;
		if (trace_fraction == 1) break;
		dt = dt * (1 - trace_fraction);
		if (trace_plane_normal_z > 0.7) { land = [v_x, v_y, 0]; v = '0 0 0'; break; }     // P2536: the speed it lands with
		v = v - trace_plane_normal * (v * trace_plane_normal);
	}
	if (a != p.origin) setorigin(p, a);
	p.btl_fallvel = v;
	if (v == '0 0 0') p.flags = p.flags | FL_ONGROUND;
	else p.flags = p.flags - (p.flags & FL_ONGROUND);
	return land;
};

// P2535/P2536 (Lex): a dizzy body on a floor with speed slides on the mover (its own friction, steps and triggers),
// steered by nothing (*bdz " n"), and Battle_Frame sits it held once it moves under 5 u/s.
void(entity p, vector vel) Battle_Slide =
{
	Battle_Unhold(p);
	p.velocity = vel;
	p.btl_fallvel = '0 0 0';
	if (!p.btl_noctl) { p.btl_noctl = TRUE; Battle_Pub(p); }
	if (cvar("developer") >= 2) print(sprintf("battle: %s slides on at %.0f u/s from %v at %.2f s in\n", p.netname, vlen(vel), p.origin, time - p.btl_dizzyat));
};

// P2539: SV_PreThinkCommand's, after .maxspeed is set: a dizzy body on the mover (a knock's flight, a slide) gains no
// speed from keys a client still sends (some before it reads *bdz, all from a modified one). 0 reads as the default
// (the movement scales it with the player's top speed). Jumps are not stopped.
void(entity p) Battle_MaxSpeed = { if (btl_on) if (p.btl_noctl) if (p.btl_dizzy > time) if (!p.btl_hold) p.maxspeed = 0.01; };

// SV_PreThinkCommand's, once a command before its move (a held one returns earlier), with the previous command's
// post-move state and .run_wasground its pre-move ground (Patch 414's edge).
void(entity p) Battle_CommandFrame =
{
	local vector fv;
	local float jumped;
	// P2545: a click's own command tick (a packet carries several commands; the toss and the swing run once a packet)
	if (p.button0) if (!p.btl_lb0) p.btl_e0tick = p.run_movetick;
	if (p.button3) if (!p.btl_lb3) p.btl_e3tick = p.run_movetick;
	p.btl_lb0 = p.button0; p.btl_lb3 = p.button3;
	Stick_Press(p);
	if (!btl_on || !Battle_Player(p) || !Battle_Alive(p)) { p.btl_lastjump = p.button2; p.btl_airvz = 0; return; }
	// P2547 (latency audit): a jump while dizzy and unsteered (a slide; the usercmd's jump bit is not QC's to clear) is
	// put back on the floor: the client sends none (Battle_InputFrame), so this is a key sent before it knew, or a
	// modified client. A push that lifts the body (no jump held) is left alone.
	if (p.btl_dizzy > time) if (p.btl_noctl) if (p.btl_lastjump) if (p.run_wasground) if (!(p.flags & FL_ONGROUND)) if (p.velocity_z > 0)
	{
		p.velocity_z = 0;
		tracebox(p.origin, p.mins, p.maxs, p.origin - '0 0 48', MOVE_NOMONSTERS, Battle_SProbe(BTL_BALLMASK | CONTENTBIT_PLAYERCLIP));
		if (!trace_startsolid) if (trace_fraction < 1) { setorigin(p, trace_endpos); p.flags = p.flags | FL_ONGROUND; }
		if (cvar("developer") >= 2) print(sprintf("battle: %s's jump while dizzy undone at %v\n", p.netname, p.origin));
	}
	jumped = p.btl_lastjump;
	p.btl_lastjump = p.button2;
	// P2525 (Lex): a landing that would kill in CS:S from full health (battle_falldizzy u/s down, ~625 units of
	// drop at 800 gravity) leaves you dizzy. Only on a floor (a surf ramp takes the speed), not across a warp.
	// P2534: nor in water, however shallow (CS:S CheckFalling: any water level takes the fall).
	// P2546 (latency audit): per command, not per server frame: a landing and a hop in one frame no longer escape it.
	if (p.btl_airwarps != p.btl_warps) { p.btl_airwarps = p.btl_warps; p.btl_airvz = 0; }
	if (p.waterlevel > 0)
	{
		if (p.btl_airvz < -1) if (cvar("developer") >= 2) print(sprintf("battle: %s into water (level %g%s) at %.0f u/s\n", p.netname, p.waterlevel, (p.flags & FL_ONGROUND) ? ", landed" : "", -p.btl_airvz));
		p.btl_airvz = 0;
	}
	else if (!(p.flags & FL_ONGROUND))
	{
		// P2546: a hop off the floor without touching it (the mover's ground band, jump held: CS's jumpbug) is the
		// landing it skipped: the hop is taken back and the body put on the floor, then dizzy as below
		if (jumped) if (p.velocity_z > 0) if (!btl_bomb) if (cvar("battle_falldizzy") > 0) if (p.btl_airvz < -cvar("battle_falldizzy"))
		{
			tracebox(p.origin, p.mins, p.maxs, p.origin - '0 0 48', MOVE_NOMONSTERS, Battle_SProbe(BTL_BALLMASK | CONTENTBIT_PLAYERCLIP));
			if (!trace_startsolid) if (trace_fraction < 1)
			{
				setorigin(p, trace_endpos);
				p.velocity_z = 0;
				p.flags = p.flags | FL_ONGROUND;
				if (cvar("developer") >= 2) print(sprintf("battle: %s hopped off the floor at %.0f u/s: landed\n", p.netname, -p.btl_airvz));
			}
		}
		if (!(p.flags & FL_ONGROUND)) p.btl_airvz = p.velocity_z;
	}
	if (p.flags & FL_ONGROUND) if (p.waterlevel <= 0)
	{
		if (!btl_bomb) if (cvar("battle_falldizzy") > 0) if (p.btl_airvz < -cvar("battle_falldizzy"))
		{
			if (cvar("developer") >= 2) print(sprintf("battle: %s landed at %.0f u/s\n", p.netname, -p.btl_airvz));
			fv = p.velocity;
			if (Battle_Dizzy(p, world, '0 0 0'))
			{
				Battle_Slide(p, [fv_x, fv_y, 0]);     // P2535
				Battle_Send(BTL_EV_BALL, BTL_BALL_FALL, 0, num_for_edict(p), p.origin, FALSE);     // P2539: the client's early word
			}
		}
		p.btl_airvz = 0;
	}
};

// ---- rounds ------------------------------------------------------------------------------------
void() Battle_PublishState =
{
	local string s;
	// state round until red-wins blue-wins winner roundtime freezetime endtime kind reach gain creep turn cone maxspeed
	// (cl_battledefs.qc Battle_Read; reach P2495 for hitboxes, the rest P2497 for the client's shown hit)
	s = strcat(sprintf("%g %g %.2f %g %g ", btl_state, btl_round, btl_until, btl_wins1, btl_wins2),
	           sprintf("%g %g %g %g %g %g", btl_winner, Battle_RoundTime(), Battle_FreezeTime(), Battle_EndTime(), btl_bomb ? 2 : 1,
	                   bound(40, cvar("bomb_reach"), 200)));
	// P2791: chase and its wait, P2796: free for all (after the bomb's own, zeros in Battle Surf)
	if (btl_bomb)
		s = strcat(s, sprintf(" %g %g %g %g %g", bound(1, cvar("bomb_gain"), 3), max(0, cvar("bomb_creep")), bound(0.5, cvar("bomb_turn"), 20),
		                      bound(5, cvar("bomb_cone"), 60), bound(400, cvar("bomb_maxspeed"), 6000)),
		           sprintf(" %g %g", max(0, cvar("bomb_chase")), max(0, cvar("bomb_chasewait"))));
	else s = strcat(s, " 0 0 0 0 0 0 0");
	s = strcat(s, btl_ffa ? " 1" : " 0", sprintf(" %g", btl_bomb ? 0 : bound(0, cvar("battle_drift"), 4000)));      // P2893
	if (!strcmp(s, btl_pub)) return;
	if (btl_pub) strunzone(btl_pub);
	btl_pub = strzone(s);
	forceinfokey(world, "battle", s);
};

// The lobby's change is near or under way: no new round.
float() Battle_MapDue =
{
	if (Vote_Held() || lobby_cyc_holdend || lobby_vt_force || Vote_Changing()) return TRUE;     // a held change an extend lifted is not due
	return (lobby_cyc_next && lobby_cyc_next - time < 25);
};

void(entity p) Battle_Arm =
{
	p.weapon = Battle_Holds(p);
	p.weaponframe = p.stick_drive = 0;
	p.vbsp_nextshot = max(p.vbsp_nextshot, time + 0.2);
	p.stick_used = 1 | 4;           // Lex 23 Dec (a bat swung at every respawn): a button held from before swings nothing
	p.stick_want = 0;
	if (!p.btl_vw)
	{	// the bat is the mode: show it (the give command's presentation opt-in)
		p.btl_vw = TRUE;
		if (clienttype(p) == CLIENTTYPE_REAL) stuffcmd(p, "cl_viewweapon 1\n");
	}
};

// P2796: a new kind of match, between rounds: the score starts over, and everyone who plays goes on the one side, or back to
// two even ones (by what they won, turn about: 1 2 2 1).
void() Battle_ModeTurn =
{
	local entity p, best;
	local float i, k, n, side, v, bv;
	if (Battle_FfaWanted() == btl_ffa) return;
	btl_ffa = !btl_ffa;
	btl_round = btl_wins1 = btl_wins2 = btl_winner = 0;
	print(sprintf("battle: now %s\n", btl_ffa ? "a free for all" : "Red against Blue"));
	n = 0;
	for (k = 0; k < QP_NET_SLOTS; k += 1)
	{
		best = world;
		bv = -1;
		for (i = 1; i <= QP_NET_SLOTS; i += 1)
		{
			p = edict_num(i);
			if (!Battle_Player(p) || !p.btl_team || p.btl_modeat == time) continue;
			v = p.btl_wins * 100 + p.btl_knocks;
			if (v > bv) { bv = v; best = p; }
		}
		if (!best) break;
		best.btl_modeat = time;
		side = n % 4;
		n += 1;
		best.btl_team = btl_ffa ? BTL_FFA : ((side == 0 || side == 3) ? BTL_RED : BTL_BLUE);
	}
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (!Battle_Player(p)) continue;
		p.btl_wins = p.btl_knocks = p.btl_deaths = p.btl_bhits = p.btl_rknocks = 0;
		Battle_Pub(p);
	}
	bprint(PRINT_HIGH, btl_ffa ? "^5battle:^7 free for all: the last one standing wins\n" : "^5battle:^7 Red against Blue\n");
	Battle_Count();
};

void() Battle_RoundStart =
{
	local entity p;
	local float i, w;
	Battle_ModeTurn();
	btl_round += 1;
	btl_state = BTL_FREEZE;
	btl_until = time + Battle_FreezeTime();
	w = btl_winner;
	btl_winner = 0;
	Battle_BallsClear();
	Battle_SticksClear();
	Battle_BreaksMend();             // P2549
	btl_pickups = TRUE;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (!Battle_Player(p)) continue;
		p.btl_dizzy = p.btl_whackat = p.btl_back = 0;
		p.btl_toss = world;
		if (!p.btl_team) p.btl_stick = 0;       // P2891 (Lex): whoever still has a stick or a lance keeps it
		p.btl_rknocks = 0;
		p.btl_out = !p.btl_team;
		Battle_StartBalls(p);
		if (p.btl_team) Battle_Respawn(p);
		else Battle_Spectate(p, world);
		Battle_Pub(p);
	}
	if (btl_bomb) Bomb_RoundStart(w);
	else Battle_BallsSpawn();
	Battle_Send(BTL_EV_ROUND, BTL_FREEZE, btl_round, 0, '0 0 0', TRUE);
	if (!btl_ffa) bprint(PRINT_HIGH, sprintf("^5battle:^7 round %g -- ^xf63Red %g^7 : ^4%g Blue^7\n", btl_round, btl_wins1, btl_wins2));
};

void() Battle_RoundLive =
{
	local entity p;
	local float i;
	btl_state = BTL_LIVE;
	btl_until = time + Battle_RoundTime();
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (Battle_Player(p) && !p.btl_out && !(p.btl_dizzy > time)) Battle_Unhold(p);
	}
	Battle_Send(BTL_EV_ROUND, BTL_LIVE, btl_round, 0, '0 0 0', TRUE);
};

void(float w) Battle_RoundEnd =
{
	btl_state = BTL_END;
	btl_until = time + Battle_EndTime();
	btl_winner = w;
	Bomb_Remove();
	if (btl_ffa)
	{	// P2796: w is the winner's own number (slot + 1)
		if (w) { edict_num(w).btl_wins += 1; Battle_Pub(edict_num(w)); }
		Battle_Send(BTL_EV_ROUND, BTL_END, btl_round, w, '0 0 0', TRUE);
		if (w) bprint(PRINT_HIGH, sprintf("^5battle:^7 %s^7 wins round %g (%g so far)\n", Lobby_ChatName(edict_num(w)), btl_round, edict_num(w).btl_wins));
		else bprint(PRINT_HIGH, sprintf("^5battle:^7 round %g is a draw\n", btl_round));
		return;
	}
	if (w == BTL_RED) btl_wins1 += 1;
	if (w == BTL_BLUE) btl_wins2 += 1;
	Battle_Send(BTL_EV_ROUND, BTL_END, btl_round, w, '0 0 0', TRUE);
	if (w) bprint(PRINT_HIGH, sprintf("^5battle:^7 %s%s wins round %g^7 -- ^xf63Red %g^7 : ^4%g Blue^7\n",
	                                  Battle_TeamInk(w), Battle_TeamName(w), btl_round, btl_wins1, btl_wins2));
	else bprint(PRINT_HIGH, sprintf("^5battle:^7 round %g is a draw\n", btl_round));
};

// Warm-up: everyone on a side surfs; a knockout is back in after battle_warmko.
void() Battle_ToWait =
{
	local entity p;
	local float i;
	btl_state = BTL_WAIT;
	btl_until = 0;
	btl_winner = 0;
	btl_pickups = FALSE;            // P2537: Battle_Frame puts them out
	Bomb_Remove();
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (!Battle_Player(p) || !p.btl_team) continue;
		if (p.btl_out || p.btl_hold) { p.btl_out = FALSE; p.btl_dizzy = 0; Battle_Respawn(p); }
		Battle_Pub(p);
	}
};

void(entity a, entity v, vector at) Battle_Knock;
vector btl_kopush;              // P2897: Battle_Knock's, the crash's push on the body
// P2559 (Lex): a trigger_hurt of 100+ knocks out as it would kill 100 health in CS:S (Source pulses damage/2 at the
// touch and every 0.5 s: 1000 at once, 100 after half a second in it). Only lethal ones are made touchable (sv_entities.qc).
.float btl_hurtsum, btl_hurtat;
void(entity p, entity t, float dmg) Battle_Hurt =
{
	if (!btl_on || !Battle_Alive(p) || p.btl_out) return;
	if (time - p.btl_hurtat < 0.5) return;
	if (time - p.btl_hurtat > 0.6) p.btl_hurtsum = 0;
	p.btl_hurtat = time;
	p.btl_hurtsum += dmg * 0.5;
	SV_FireOutput(t, "OnHurtPlayer", p);
	if (cvar("developer") >= 2) print(sprintf("battle: %s hurt %g by %s (%g so far)\n", p.netname, dmg * 0.5, t.model, p.btl_hurtsum));
	if (p.btl_hurtsum < 100) return;
	p.btl_hurtsum = 0;
	btl_kohow = BTL_KO_HAZARD;
	Battle_Knock(p, p, p.origin);
};
void(entity a, entity v, vector at) Battle_Knock =
{
	local float dz, p_bombstick;
	p_bombstick = (btl_bomb && !v.btl_stick);
	// Lex 23 Dec: the feed's weapon (btl_kohow, set by the caller) and whether they were dizzy, by a fire ball
	dz = (v.btl_dizzy > time) ? BTL_KO_DIZZY | (v.btl_dzfire ? BTL_KO_FIRE : 0) : 0;
	Battle_DropToss(v);
	if (p_bombstick) Battle_BodyStick(v, btl_kopush);        // P2897
	else Battle_StickDrop(v);      // P2538: where they fell
	v.btl_dizzy = 0;
	Battle_Unhold(v);
	v.btl_out = TRUE;
	v.btl_deaths += 1;
	if (a != v) { a.btl_knocks += 1; a.btl_rknocks += 1; }
	if (btl_state == BTL_WAIT) v.btl_back = time + bound(0, cvar("battle_warmko"), 30);
	Battle_Spectate(v, a);
	forceinfokey(v, "*batcam", "1");    // viewers hold this crash ragdoll until the respawn clears it
	Battle_Pub(a);
	Battle_Pub(v);
	Battle_Send(BTL_EV_KO, num_for_edict(a), num_for_edict(v), btl_kohow | dz, at, TRUE);
	btl_kohow = 0;
	btl_kopush = '0 0 0';
	print(sprintf("battle: %s knocked out %s\n", a.netname, v.netname));
};

// sv_stick.qc's target filter: a standing (or dizzy) player of the other side (P2796: or anyone else in a free for all).
float(entity p, entity v) Battle_Hittable =
{
	if (!Battle_Alive(v) || !Battle_Player(v)) return FALSE;
	if (btl_bomb) if (v.btl_dizzy > time || time < v.btl_batimm || Bomb_On(v)) return FALSE;     // P2895: a bat dizzies here; not twice over, nor whoever has the bomb
	if (p.btl_team) if (!Battle_Foe(p, v)) return FALSE;
	return v.movetype == MOVETYPE_WALK || v.btl_dizzy > time;
};

// `battle flyby` (tests, sv_cheats).
float btl_flyspd, btl_flyoff, btl_flyn, btl_flyhits, btl_flyat;
entity btl_flyp, btl_flyb;
vector btl_flydir;
void() Battle_FlyFrame =
{
	local vector side;
	if (!btl_flyspd) return;
	if (!btl_flyb || !btl_flyp || !Battle_Player(btl_flyb) || !Battle_Player(btl_flyp) || !cvar("sv_cheats")) { btl_flyspd = 0; return; }
	if (time >= btl_flyat)
	{
		btl_flyn -= 1;
		if (btl_flyn < 0) { print(sprintf("flyby: done, %g hits\n", btl_flyhits)); btl_flyspd = 0; return; }
		btl_flyoff = -btl_flyoff;
		side = [btl_flydir_y, -btl_flydir_x, 0];
		setorigin(btl_flyb, btl_flyp.origin + btl_flydir * min(1100, btl_flyspd * 0.8) + side * btl_flyoff + '0 0 4');
		btl_flyb.effects = btl_flyb.effects ^ ZONE_EF_TELEPORT_BIT;
		btl_flyb.stick_hitnext = 0;
		btl_flyat = time + max(1.5, min(2200, btl_flyspd * 1.6) / btl_flyspd);
		print(sprintf("flyby: pass, %g left\n", btl_flyn));
	}
	btl_flyb.velocity = btl_flydir * -btl_flyspd;
	btl_flyb.flags = btl_flyb.flags - (btl_flyb.flags & FL_ONGROUND);
};

// ---- the last word (P2890) -------------------------------------------------------------------
// Lex: "has given low ping players like myself a unfair advantage? Some players have 300ping". In a duel each has the other in
// reach on their own screen at the same moment, but the knockout went to whichever click got here first: the lower ping, by
// half the difference (140 ms at 20 against 300). So one knocked out by a swing keeps the swing they had made: one under way
// here, or a click sent before their screen could show the knockout (input_servertime, the newest snapshot they had). It is
// carried through from where they were, on what their screen drew, and both can go down. A round waits for it to end.
.float btl_lwko, btl_lwstart, btl_lwt, btl_lww, btl_lwair, btl_lwnoalt;
.vector btl_lworg, btl_lwvel, btl_lwlook;
.entity btl_lwby;
float btl_lwopen, btl_lwhits;
void(entity v, entity p) Battle_LastWord =
{
	v.btl_lw = 0;
	if (!cvar("battle_lastword") || !Battle_Alive(p) || !Stick_IsWeapon(v.weapon) || v.btl_dizzy > time) return;
	if (!v.stick_drive) if (clienttype(v) != CLIENTTYPE_REAL) return;
	v.btl_lwby = p;
	v.btl_lwko = time;
	v.btl_lww = v.weapon;
	v.btl_lworg = Stick_Chest(v);
	v.btl_lwvel = v.velocity;
	v.btl_lwair = (!(v.flags & FL_ONGROUND) && !v.run_rampcontact);
	v.btl_lwnoalt = (v.btl_balls > 0);      // their right click is a toss
	v.btl_lwstart = 0;
	v.btl_lw = time + min(0.4, stof(infokey(v, "ping")) * 0.001 + 0.08);
	if (!v.stick_drive) return;
	v.btl_lwstart = v.stick_start;
	v.btl_lwt = v.stick_sample;
	v.btl_lwlook = v.stick_look;
	v.btl_lw = v.stick_start + STICK_HIT1 + 0.1;
};
// Battle_PreThink's, a command at a time: their click, if they could not have known.
void(entity v) Battle_LastWordCommand =
{
	local float held, fresh;
	if (v.btl_lwstart) return;
	held = (v.button0 ? 1 : 0) + ((v.button3 && !v.btl_lwnoalt) ? 4 : 0);
	v.stick_used = v.stick_used & held;
	fresh = held - v.stick_used;
	if (!fresh) return;
	if (input_servertime >= v.btl_lwko) { v.btl_lw = 0; return; }
	if (time < v.stick_start + STICK_SWING - 0.05) return;     // their last swing was still on
	v.stick_used = held;
	v.stick_start = v.btl_lwstart = time;
	v.stick_vtime = input_servertime;
	v.stick_alt = !(fresh & 1);
	v.btl_lwt = 0;
	v.btl_lwlook = [Stick_Pitch(v.v_angle_x), v.v_angle_y, 0];
	v.btl_lw = time + STICK_HIT1 + 0.1;
};
void(entity v) Battle_LastWordStep =
{
	local entity p;
	local float age, t, dt, best, d, len;
	local vector chest, at, dir, side;
	p = v.btl_lwby;
	if (!p || wasfreed(p) || time >= v.btl_lw) { v.btl_lw = 0; return; }
	if (!Battle_Alive(p) || !Battle_Foe(v, p)) { v.btl_lw = 0; return; }
	if (!v.btl_lwstart) return;
	age = time - v.btl_lwstart;
	stick_tr = btl_tr;
	for (t = max(v.btl_lwt, STICK_HIT0); t <= min(age, STICK_HIT1); t += 0.01)
	{
		dt = v.btl_lwstart + t - v.btl_lwko;
		chest = v.btl_lworg + v.btl_lwvel * dt;
		if (v.btl_lwair) chest_z -= 0.5 * cvar("sv_gravity") * dt * dt;
		if (!Stick_HistAt(p, Stick_ViewBase(v, p, age) + t / stick_tr)) Stick_HistNow(p, p.origin);
		best = Stick_InFront(chest, v.btl_lwlook, stick_rorg + stick_rmn, stick_rorg + stick_rmx, Stick_FrontReach(v, v.btl_lww, p.velocity - v.btl_lwvel), at);
		if (best >= STICK_NOFRONT) continue;
		if (!Stick_Clear(v, chest, at)) if (!Stick_Clear(v, chest, stick_rorg + (stick_rmn + stick_rmx) * 0.5)) continue;
		if (cvar("developer") >= 2) print(sprintf("battle: %s's last word: %s too, clicked %.3f s after\n", v.netname, p.netname, v.btl_lwstart - v.btl_lwko));
		v.btl_lw = 0;
		makevectors([0, v.btl_lwlook_y, 0]);
		dir = at - chest;
		if (vlen(dir) < 8) dir = v_forward;
		dir = normalize(dir);
		side = v.stick_alt ? v_right : -v_right;
		len = Stick_Length(v.btl_lww) - STICK_HAND;
		d = v.weapon;
		v.weapon = v.btl_lww;           // whose knockout it was, in the feed and the crack (Stick_Cue's too)
		if (v.btl_lww != FS_WEAPON_BAT) v.btl_stick = v.btl_lww;
		btl_lwhits += 1;
		Stick_Land(v, p, chest, dir, len, bound(12, best - STICK_HAND, len), at, normalize(side + v_forward * 0.8), t);
		v.weapon = d;
		v.btl_stick = 0;
		Battle_Pub(v);
		return;
	}
	v.btl_lwt = max(v.btl_lwt, min(age, STICK_HIT1));
	if (age >= STICK_HIT1) v.btl_lw = 0;
};
// TRUE: one landed this frame (the standing are counted again: a last pair can both be out).
float() Battle_LastWords =
{
	local float i, n;
	btl_lwopen = FALSE;
	n = btl_lwhits;
	for (i = 0; i < btl_pln; i += 1)
	{
		if (!btl_pl[i].btl_lw) continue;
		Battle_LastWordStep(btl_pl[i]);
		if (btl_pl[i].btl_lw) btl_lwopen = TRUE;
	}
	return btl_lwhits != n;
};

// sv_stick.qc's hit: TRUE when the battle owns it (the caller skips its own crash).
#define BTL_BATIMM 1.5          // P2895: seconds back on their feet before a bat can dizzy them again
float(entity p, entity v, vector at, vector push, float speed) Battle_StickHit =
{
	if (!btl_on) return FALSE;
	if (btl_state != BTL_LIVE && btl_state != BTL_WAIT) return FALSE;     // after the round: a cosmetic crash only
	if (btl_flyspd) if (v == btl_flyb) { btl_flyhits += 1; Stick_Cue(p, v, at); print(sprintf("flyby: hit %g swing %g\n", btl_flyhits, floor(p.weaponframe / 8))); return TRUE; }
	Stick_Cue(p, v, at);
	if (btl_bomb)
	{	// P2895 (Lex): in Bomb Surf the bat makes a player dizzy, as a baseball does
		p.bomb_batted = p.bomb_swingat;
		if (!Battle_Dizzy(v, p, push)) return TRUE;
		v.btl_batimm = v.btl_dizzy + BTL_BATIMM;
		Battle_Send(BTL_EV_BALL, BTL_BALL_DIZZY, num_for_edict(p), num_for_edict(v), at, FALSE);
		return TRUE;
	}
	Battle_LastWord(v, p);
	Pose_SendCrash(v, v.origin + [0, 0, v.mins_z], '0 0 0', push, speed, TRUE);
	btl_kohow = (p.weapon == FS_WEAPON_ADMINSTICK) ? BTL_KO_LANCE : ((p.weapon == FS_WEAPON_STICK) ? BTL_KO_STICK : BTL_KO_BAT);
	Battle_Knock(p, v, at);
	return TRUE;
};

// sv_stick.qc's SV_StickFrame, before a swing: right click with a ball tosses it; while one is
// up, right click never swings. TRUE stops the swing this packet.
float(entity p) Battle_StickFrame =
{
	local float edge;
	if (!btl_on) return FALSE;
	edge = (p.button3 && !p.btl_lastalt);
	p.btl_lastalt = p.button3;
	if (p.btl_dizzy > time) return TRUE;     // P2511: dizzy (held or flying on): no swing, no toss
	if (edge && p.btl_balls > 0 && !p.btl_toss && !p.stick_view && Stick_Playing(p) && !p.btl_hold)
	{
		Battle_TossUp(p);
		Stick_Spend(p, 4);
		return TRUE;
	}
	if (p.btl_toss) if (p.stick_want == 4) { Stick_Spend(p, 4); return TRUE; }
	return FALSE;
};

// After SV_StickFrame starts a swing: one with a ball up is a forehand that meets it.
void(entity p) Battle_Swung =
{
	if (btl_bomb) { Bomb_Swung(p); return; }
	if (!btl_on || !p.btl_toss) return;
	p.stick_alt = FALSE;
	p.btl_whackat = time + BTL_CONTACT;
	p.btl_swtick = max(p.btl_e0tick, p.btl_e3tick);     // P2545: its click's command (a held button: this packet's)
	if (p.run_movetick - p.btl_swtick > 32) p.btl_swtick = p.run_movetick;
	if (cvar("developer") >= 2) print(sprintf("battle: %s swings at the toss (age %.3f)\n", p.netname, time - p.btl_toss.btl_bt0));
};

// ---- teams --------------------------------------------------------------------------------------
void(entity p, float t) Battle_SetTeam =
{
	local float mine, other;
	if (btl_ffa) if (t) t = BTL_FFA;     // P2796: there is one side to be on
	if (t < 0)
	{	// auto: the smaller side, then the one losing
		Battle_Count();
		if (p.btl_team == BTL_RED) btl_n1 -= 1;
		if (p.btl_team == BTL_BLUE) btl_n2 -= 1;
		if (btl_n1 != btl_n2) t = btl_n1 < btl_n2 ? BTL_RED : BTL_BLUE;
		else if (btl_wins1 != btl_wins2) t = btl_wins1 < btl_wins2 ? BTL_RED : BTL_BLUE;
		else t = random() < 0.5 ? BTL_RED : BTL_BLUE;
	}
	if (t == p.btl_team)
	{
		Battle_Tell(p, sprintf("you are already %s %s", (btl_ffa && t) ? "in" : "on", Battle_TeamName(t)));
		return;
	}
	if (t && !btl_ffa && clienttype(p) != CLIENTTYPE_BOT)  // test bots go where they are put
	{
		Battle_Count();
		mine = (t == BTL_RED ? btl_n1 : btl_n2);
		other = (t == BTL_RED ? btl_n2 : btl_n1) - (p.btl_team ? 1 : 0);
		if (mine > other)
		{
			Battle_Tell(p, sprintf("%s has more players -- join %s or !auto", Battle_TeamName(t), Battle_TeamName(3 - t)));
			stuffcmd(p, "battle_teams\n");
			return;
		}
	}
	Bomb_Leave(p);                      // P2486: a bomb on them goes off first
	p.btl_team = t;
	p.btl_back = p.btl_lw = 0;
	Battle_DropToss(p);
	Battle_StickDrop(p);
	Battle_Disown(p);
	bprint(PRINT_HIGH, sprintf("^5battle:^7 %s joins %s%s^7\n", Lobby_ChatName(p), Battle_TeamInk(t), Battle_TeamName(t)));
	if (!t)
	{
		p.btl_out = TRUE;
		Battle_Spectate(p, world);
	}
	else if (btl_state == BTL_WAIT || btl_state == BTL_FREEZE)
	{
		p.btl_out = FALSE;
		p.btl_dizzy = 0;
		Battle_StartBalls(p);
		Battle_Respawn(p);
	}
	else
	{
		if (!p.btl_out) { p.btl_out = TRUE; Battle_Spectate(p, world); }
		Battle_Tell(p, "you are in from the next round");
	}
	Battle_Pub(p);
};

void(entity p) Battle_Status =
{
	Battle_Count();
	Battle_Tell(p, sprintf("state %g round %g, %g s left", btl_state, btl_round, max(0, ceil(btl_until - time))));
	if (btl_ffa) Battle_Tell(p, sprintf("free for all: %g playing, %g standing, you have won %g", btl_n1, btl_a1, p.btl_wins));
	else Battle_Tell(p, sprintf("Red %g (%g standing, %g wins), Blue %g (%g standing, %g wins)", btl_n1, btl_a1, btl_wins1, btl_n2, btl_a2, btl_wins2));
	Battle_Tell(p, sprintf("you: team %g out %g knocks %g deaths %g balls %g dizzy %.1f", p.btl_team, p.btl_out,
	            p.btl_knocks, p.btl_deaths, p.btl_balls, max(0, p.btl_dizzy - time)));
};

// Test and offline practice only: a bot on a side that stands where it spawns.
void(entity p, float t) Battle_Bot =
{
	local entity b, o;
	if (Lobby_Active() && !cvar("sv_cheats"))
	{
		Battle_Tell(p, "bots need sv_cheats on a lobby");
		return;
	}
	b = spawnclient();
	if (!b) return;
	forceinfokey(b, "name", sprintf("%s bot %g", Battle_TeamName(t), num_for_edict(b)));
	o = self;
	self = b;
	ClientConnect();
	PutClientInServer();
	self = o;
	Battle_SetTeam(b, t);
};

// sv_cheats only (tests, practice): in front of a player, facing them.
// Tests (sv_cheats): stand dist units out from a brush entity's open side, eye at its centre (+ up), facing it.
void(entity p, string mdl, float dist, float up) Battle_GotoModel =
{
	local entity t;
	local vector c, d, best;
	local float i, far;
	if (!cvar("sv_cheats") || !Battle_Alive(p)) return;
	t = find(world, model, mdl);
	if (!t) { Battle_Tell(p, sprintf("no entity with model %s", mdl)); return; }
	c = (t.absmin + t.absmax) * 0.5;
	far = -1;
	best = '1 0 0';
	for (i = 0; i < 4; i += 1)
	{
		d = (i == 0) ? '1 0 0' : ((i == 1) ? '-1 0 0' : ((i == 2) ? '0 1 0' : '0 -1 0'));
		traceline(c + d * (vlen(t.absmax - t.absmin) * 0.5 + 2), c + d * 200, MOVE_NOMONSTERS, t);
		if (trace_fraction > far) { far = trace_fraction; best = d; }
	}
	setorigin(p, c + best * (vlen([t.absmax_x - t.absmin_x, t.absmax_y - t.absmin_y, 0]) * 0.5 + (dist > 0 ? dist : 40)) - p.view_ofs + [0, 0, up]);
	p.velocity = '0 0 0';
	p.angles = vectoangles(-best);
	p.v_angle = p.angles;
	p.fixangle = TRUE;
	p.effects = p.effects ^ ZONE_EF_TELEPORT_BIT;
	SV_TimerWarped(p);
	Battle_Tell(p, sprintf("at %s %s centre %v from %v", t.classname, mdl, c, best));
};

void(entity p, entity t, float dist) Battle_Goto =
{
	local vector org;
	if (!cvar("sv_cheats")) { Battle_Tell(p, "battle goto needs sv_cheats"); return; }
	if (!Battle_Player(t) || t == p || !Battle_Alive(p)) return;
	makevectors([0, t.v_angle_y + stof(argv(5)), 0]);       // [slot, distance, a test's look down, how far round them]
	org = t.origin + v_forward * (dist > 0 ? dist : 44);
	setorigin(p, org);
	p.velocity = '0 0 0';
	p.angles = vectoangles(t.origin - org);
	p.angles_x = stof(argv(4));
	p.v_angle = p.angles;
	p.fixangle = TRUE;
	p.effects = p.effects ^ ZONE_EF_TELEPORT_BIT;
	SV_TimerWarped(p);
};

// The disabled commands move, hold or re-arm the body; the mode owns all three.
float(string c) Battle_Refused =
{
	if (Battle_Is(c, "noclip") || Battle_Is(c, "setpos") || Battle_Is(c, "respawn") || Battle_Is(c, "restart") || Battle_Is(c, "stuck") || Battle_Is(c, "tp_player")) return TRUE;
	if (Battle_Is(c, "kill") || Battle_Is(c, "rec_spec") || Battle_Is(c, "rec_watchpos")) return TRUE;
	if (Battle_Is(c, "rec_ghost") || Battle_Is(c, "rec_watch") || Battle_Is(c, "rec_savepos") || Battle_Is(c, "rw_arm") || Battle_Is(c, "ms_resume") || Battle_Is(c, "tas")) return TRUE;
	if (Battle_Is(c, "host_timescale") || Battle_Is(c, "portalgun") || Battle_Is(c, "portalgun2") || Battle_Is(c, "weapon_drop") || Battle_Is(c, "give") || Battle_Is(c, "weapon")) return TRUE;
	if (Battle_Is(c, "knife") || Battle_Is(c, "usp") || Battle_Is(c, "scout") || Battle_Is(c, "glock") || Battle_Is(c, "stick") || Battle_Is(c, "longstick") || Battle_Is(c, "adminstick") || Battle_Is(c, "lance")) return TRUE;
	if (Battle_Is(c, "zone_dests") || Battle_Is(c, "zone_cps")) return FALSE;     // lists, nothing moves
	if (Battle_Is(substring(c, 0, 3), "sl_") || Battle_Is(substring(c, 0, 5), "zone_")) return TRUE;
	return FALSE;
};

float(entity p, string c, float argc) Battle_Command =
{
	local string a;
	local entity t, e;
	local float d, bd, lag;
	local vector o, at;
	if (!btl_on) return FALSE;
	a = strtolower(argv(1));
	if (Battle_Is(c, "team") || Battle_Is(c, "jointeam"))
	{
		if (Battle_Is(a, "red") || Battle_Is(a, "orange") || Battle_Is(a, "1") || Battle_Is(a, "t")) Battle_SetTeam(p, BTL_RED);
		else if (Battle_Is(a, "blue") || Battle_Is(a, "2") || Battle_Is(a, "ct")) Battle_SetTeam(p, BTL_BLUE);
		else if (Battle_Is(a, "auto")) Battle_SetTeam(p, -1);
		else if (Battle_Is(a, "spec") || Battle_Is(a, "spectate") || Battle_Is(a, "none")) Battle_SetTeam(p, 0);
		else if (btl_ffa) Battle_Tell(p, "a free for all -- team auto | spec");
		else Battle_Tell(p, sprintf("you are on %s -- team red | blue | auto | spec", Battle_TeamName(p.btl_team)));
		return TRUE;
	}
	if (Battle_Is(c, "rec_watchpos") && p.btl_out) return FALSE;    // a knocked-out free camera's eye
	if (Battle_Is(c, "btspec") || (Battle_Is(c, "rec_spec") && p.btl_out))
	{
		if (!p.btl_out) { Battle_Tell(p, "you can watch once you are out"); return TRUE; }
		t = edict_num(stof(a));
		if (!Battle_Alive(t) || !SV_SpecTarget(p, t))
			t = SV_SpecPick(p, p.pb_watch ? num_for_edict(p.pb_watch) : 0);
		Battle_Spectate(p, t);
		return TRUE;
	}
	if (Battle_Is(c, "battle"))
	{
		if (Battle_Is(a, "bot") && (Battle_Is(argv(2), "red") || Battle_Is(argv(2), "blue")))
		{
			t = world;
			for (argc = bound(1, stof(argv(3)), 8); argc > 0; argc -= 1)
				Battle_Bot(p, Battle_Is(argv(2), "red") ? BTL_RED : BTL_BLUE);
		}
		else if (Battle_Is(a, "whacktest") && cvar("sv_cheats") && Battle_Alive(p) && !p.btl_toss)
		{	// tests: a toss met at the sweet spot (age 0.5786: BTL_SWEET under Battle_Toss), the swing's timing aside
			if (p.btl_balls < 1) p.btl_balls = 1;
			Battle_TossUp(p);
			p.btl_whackat = time + 0.5786;
		}
		else if (Battle_Is(a, "ballat") && cvar("sv_cheats"))
		{	// tests: a hot ball from the eye at the nearest entity of a class whose middle is in clear sight
			o = p.origin + p.view_ofs;
			t = world;
			bd = 999999;
			for (e = find(world, classname, argv(2)); e; e = find(e, classname, argv(2)))
			if (e != p)
			{
				traceline(o, (e.absmin + e.absmax) * 0.5, MOVE_NOMONSTERS, p);
				d = vlen((e.absmin + e.absmax) * 0.5 - o);
				if (trace_ent == e || trace_fraction >= 1) if (d < bd) { bd = d; t = e; }     // a player: the world clear (they are no MOVE_NOMONSTERS hit)
			}
			if (!t) { Battle_Tell(p, "ballat: none in sight"); return TRUE; }
			at = (t.absmin + t.absmax) * 0.5;
			lag = 0;
			if (Battle_Is(argv(3), "lag") || Battle_Is(argv(3), "nolag"))
			{	// P2544 tests: thrown as the thrower's screen drew it (its view lag back, led by the flight), with or without
				// the rewind
				lag = min(STICK_REWIND_MAX, Stick_ViewAge(p) + (p.stick_dcal ? p.stick_dlag : STICK_DRAWN));
				if (Stick_HistAt(t, t.run_movetick - lag / btl_tr)) at = stick_rorg + [0, 0, (stick_rlow + stick_rtop) * 0.5];
				at += t.velocity * (vlen(at - o) / 1400);
				if (Battle_Is(argv(3), "nolag")) lag = 0;
			}
			e = Battle_BallNew(p, BTL_B_FLY, o, normalize(at - o) * 1400);
			if (e) { e.btl_hot = time + 4; e.btl_blag = lag; }
			Battle_Tell(p, sprintf("ballat: %s %g units away, aimed %.0f units off it now", t.classname, bd, vlen(at - (t.absmin + t.absmax) * 0.5)));
		}
		else if (Battle_Is(a, "fallme") && cvar("sv_cheats") && Battle_Alive(p))
		{	// tests (P2525): a fall onto the floor under you at this speed [P2535: forward u/s, P2534: from x y z [yaw]]
			if (argc >= 7) setorigin(p, [stof(argv(4)), stof(argv(5)), stof(argv(6))]);
			else setorigin(p, p.origin + '0 0 24');
			p.flags = p.flags - (p.flags & FL_ONGROUND);
			if (argc >= 8) { p.v_angle = [stof(argv(8)), stof(argv(7)), 0]; p.angles = p.v_angle; p.fixangle = TRUE; }     // P2536: facing it too (ballme) [P2554: pitch]
			makevectors([0, p.v_angle_y, 0]);
			p.velocity = v_forward * stof(argv(3)) - [0, 0, stof(argv(2))];
			p.btl_airvz = p.velocity_z;
		}
		else if (Battle_Is(a, "aimat") && cvar("sv_cheats"))
		{	// tests (P2562): look at a point
			o = vectoangles([stof(argv(2)), stof(argv(3)), stof(argv(4))] - (p.origin + p.view_ofs));
			p.v_angle = [0 - o_x, o_y, 0];
			p.angles = p.v_angle;
			p.fixangle = TRUE;
		}
		else if (Battle_Is(a, "stickhere") && cvar("sv_cheats"))
		{	// tests (P2538): a dropped stick this far in front of you
			makevectors([0, p.v_angle_y, 0]);
			Battle_StickNew(p.origin + v_forward * stof(argv(2)) + '0 0 24', TRUE, Battle_Is(argv(3), "lance") ? FS_WEAPON_ADMINSTICK : FS_WEAPON_STICK);
		}
		else if (Battle_Is(a, "hold") && cvar("sv_cheats") && Battle_Alive(p))
		{	// tests (P2891, P2894): hold stick | lance | bat | fire | balls
			if (Battle_Is(argv(2), "fire")) { p.btl_fires = min(BTL_MAXBALLS, p.btl_fires + 1); p.btl_balls = max(p.btl_balls, p.btl_fires); }
			else if (Battle_Is(argv(2), "balls")) Battle_StartBalls(p);
			else
			{
				p.btl_stick = Battle_Is(argv(2), "lance") ? FS_WEAPON_ADMINSTICK : (Battle_Is(argv(2), "stick") ? FS_WEAPON_STICK : 0);
				if (p.btl_stick == FS_WEAPON_ADMINSTICK) p.btl_balls = p.btl_fires = 0;
				Battle_Arm(p);
			}
			Battle_Pub(p);
		}
		else if (Battle_Is(a, "ballme") && cvar("sv_cheats") && Battle_Alive(p))
		{	// tests (P2511): the first standing enemy's hot ball at you from 120 units in front
			for (t = nextent(world); t; t = nextent(t))
				if (Battle_Player(t)) if (Battle_Alive(t)) if (Battle_Foe(p, t)) break;
			makevectors([0, p.v_angle_y, 0]);
			o = p.origin + v_forward * ((argc >= 3) ? stof(argv(2)) : 120) + '0 0 20';     // P2563: [distance]
			if (t)
			{
				e = Battle_BallNew(t, BTL_B_FLY, o, normalize((p.absmin + p.absmax) * 0.5 + p.velocity * 0.08 - o) * 1400);
				if (e) e.btl_hot = time + 4;
			}
		}
		else if (Battle_Is(a, "volley") && cvar("sv_cheats") && Battle_Alive(p))
		{	// tests (P2563): your hot ball back at you from 120 units in front, as the enemy's parry would send it
			for (t = nextent(world); t; t = nextent(t))
				if (Battle_Player(t)) if (Battle_Alive(t)) if (Battle_Foe(p, t)) break;
			e = btl_lastparry;
			if (t) if (e) if (!wasfreed(e)) if (e.classname == "btl_ball")
			{
				e.btl_bstate = BTL_B_FLY;
				makevectors([0, p.v_angle_y, 0]);
				o = p.origin + v_forward * 120 + '0 0 20';
				setorigin(e, o);
				e.btl_parry = max(e.btl_parry, 1) + 1;
				e.velocity = normalize((p.absmin + p.absmax) * 0.5 - o) * min(BTL_BALL_MAXSPEED, max(1680, vlen(e.velocity)) * BTL_PARRY_GAIN);
				e.btl_bowner = t;
				e.btl_bt0 = time;
				e.btl_hot = time + 4;
				e.SendFlags = 1;
				print(sprintf("battle: volley: %s's ball back at %s, %.0f u/s, parry %g\n", t.netname, p.netname, vlen(e.velocity), e.btl_parry));
			}
		}
		else if (Battle_Is(a, "selfko") && cvar("sv_cheats") && Battle_Alive(p))
		{	// tests: knocked out by the first standing enemy, as their bat would
			for (t = nextent(world); t; t = nextent(t))
				if (Battle_Player(t)) if (Battle_Alive(t)) if (Battle_Foe(p, t)) break;
			if (t) if (Battle_StickHit(t, p, p.origin + '0 0 40', '0 0 300', 300)) Battle_Tell(p, "selfko");
		}
		else if (Battle_Is(a, "botswing") && cvar("sv_cheats"))
		{	// tests (P2806): the first standing foe turns to you and swings
			for (t = nextent(world); t; t = nextent(t))
				if (Battle_Player(t)) if (Battle_Alive(t)) if (Battle_Foe(p, t)) break;
			if (t)
			{
				o = vectoangles(p.origin - t.origin);
				t.v_angle = t.angles = [0, o_y, 0];
				t.stick_wlook = t.v_angle;
				t.stick_want = 1;
				t.stick_wantat = time;
				SV_StickFrame(t);
			}
		}
		else if (Battle_Is(a, "flyby") && cvar("sv_cheats"))
		{	// tests (P2794): the first standing foe flies past you, over and over, level, at this speed, this far to the side (turn
			// about), [passes]; a swing that lands is counted, not a knockout. 0 stops it
			btl_flyspd = stof(argv(2)); btl_flyoff = stof(argv(3)); btl_flyn = (argc >= 5) ? stof(argv(4)) : 20;
			btl_flyp = p; btl_flyb = world; btl_flyhits = 0; btl_flyat = 0;
			for (t = nextent(world); t; t = nextent(t))
				if (Battle_Player(t)) if (Battle_Alive(t)) if (Battle_Foe(p, t)) { btl_flyb = t; break; }
			makevectors([0, p.v_angle_y, 0]);
			btl_flydir = v_forward;
		}
		else if (Battle_Is(a, "goto")) Battle_Goto(p, edict_num(stof(argv(2))), stof(argv(3)));
		else if (Battle_Is(a, "gotomodel")) Battle_GotoModel(p, argv(2), stof(argv(3)), stof(argv(4)));
		else if (Bomb_Command(p, a)) {}
		else Battle_Status(p);
		return TRUE;
	}
	if (Battle_Refused(c))
	{
		if (Battle_Is(c, "rec_spec")) SV_SpecRefuse(p, "you can watch once you are out");     // clears the client's ask
		else if (!Battle_Is(c, "rec_watchpos")) Battle_Refuse(p, c);
		return TRUE;
	}
	return FALSE;
};

float(entity p, string w, string tail) Battle_Say =
{
	if (!btl_on) return FALSE;
	if (Battle_Is(w, "!team") && strlen(tail))
	{	// as `team`: an unknown side is a usage line, never a move to the spectators
		if (Battle_Is(tail, "red") || Battle_Is(tail, "orange") || Battle_Is(tail, "1") || Battle_Is(tail, "t")) w = "!red";
		else if (Battle_Is(tail, "blue") || Battle_Is(tail, "2") || Battle_Is(tail, "ct")) w = "!blue";
		else if (Battle_Is(tail, "auto")) w = "!auto";
		else if (Battle_Is(tail, "spec") || Battle_Is(tail, "spectate") || Battle_Is(tail, "none")) w = "!spectate";
		else
		{
			Battle_Tell(p, "!team red | blue | auto | spectate");
			return TRUE;
		}
	}
	if (Battle_Is(w, "!red") || Battle_Is(w, "!blue") || Battle_Is(w, "!auto") || Battle_Is(w, "!spectate"))
	{
		if (Battle_Is(w, "!red")) Battle_SetTeam(p, BTL_RED);
		else if (Battle_Is(w, "!blue")) Battle_SetTeam(p, BTL_BLUE);
		else if (Battle_Is(w, "!auto")) Battle_SetTeam(p, -1);
		else Battle_SetTeam(p, 0);
		return TRUE;
	}
	if (Battle_Is(w, "!team") || Battle_Is(w, "!teams"))
	{
		stuffcmd(p, "battle_teams\n");
		return TRUE;
	}
	if (Battle_Is(w, "!r") || Battle_Is(w, "!m") || Battle_Is(w, "!s") || Battle_Is(w, "!b") || Battle_Is(w, "!resume") || Battle_Is(w, "!portalgun") || Battle_Is(w, "!portalgun2") ||
	    Battle_Is(w, "!spec") || Battle_Is(w, "!watch") || Battle_Is(w, "!play"))
	{
		Battle_Tell(p, sprintf(btl_ffa ? "%s is off in %s -- !auto !spectate" : "%s is off in %s -- !red !blue !auto !spectate", w, Battle_Mode()));
		return TRUE;
	}
	return FALSE;
};

// ---- connect / spawn ------------------------------------------------------------------------------
void(entity p) Battle_Connect =
{
	local float t;
	Battle_Latch();
	t = stof(infokey(p, "*bteam"));
	Battle_Clear(p);
	if (!btl_on)
	{
		if (strlen(infokey(p, "*bteam")) || strlen(infokey(p, "*bko"))) Battle_Pub(p);
		return;
	}
	// the side stays across battle maps; P2796: from and to a free for all too, as one more on the smaller side
	if (btl_ffa) { if (t) p.btl_team = BTL_FFA; }
	else if (t == BTL_RED || t == BTL_BLUE) p.btl_team = t;
	else if (t == BTL_FFA) { Battle_Count(); p.btl_team = (btl_n1 <= btl_n2) ? BTL_RED : BTL_BLUE; }
	p.btl_out = (!p.btl_team || btl_state == BTL_LIVE || btl_state == BTL_END);
	if (!p.btl_out) Battle_StartBalls(p);
	Battle_Pub(p);
};

void(entity p) Battle_Disconnect =
{
	if (!btl_on) return;
	Battle_DropToss(p);
	Battle_StickDrop(p);
	Battle_Disown(p);
	Bomb_Leave(p);
	Battle_Clear(p);
};

// The end of PutClientInServer: arm a player in the round, hold one in the freeze, watch otherwise.
void(entity p) Battle_Spawned =
{
	if (!btl_on) return;
	p.btl_hold = TRUE;
	Battle_Unhold(p);                   // run_pmhold too: a respawn that skipped Battle_Respawn (kill) left it
	p.btl_dizzy = p.btl_lw = p.btl_batimm = 0;
	p.btl_fallvel = '0 0 0';
	if (!p.btl_team || p.btl_out)
	{
		p.btl_specat = time + 0.5;      // the avatar this spectate needs comes with the first pose
		Battle_Hold(p);
		Battle_Pub(p);
		return;
	}
	Battle_Arm(p);
	if (btl_state == BTL_FREEZE) Battle_Hold(p);
	Battle_Pub(p);
};

// ---- the frame ----------------------------------------------------------------------------------
void() Battle_OffFrame =
{
	local string m;
	if (strlen(btl_pub) || strlen(serverkey("battle")))
	{
		forceinfokey(world, "battle", "");
		if (btl_pub) strunzone(btl_pub);
		btl_pub = "";
	}
	// A battle lobby the directory moved: back to its rotation once nobody has been here a while.
	if (!cvar("sv_battle") || !Lobby_Active() || btl_returned || Tour_Owns() || lobby_map_pending) return;
	if (Lobby_PlayerCount() > 0) { btl_emptyat = time; return; }
	if (time - btl_emptyat < max(60, cvar("battle_return"))) return;
	tokenize(cvar_string("lobby_maps"));
	m = argv(0);
	if (!strlen(m) || !Lobby_MapNameOK(m)) return;
	btl_returned = TRUE;
	print(sprintf("battle: empty for %g s on a normal map -- back to %s\n", cvar("battle_return"), m));
	localcmd(sprintf("changelevel %s\n", m));
};

// Lex 23 Dec: an emptied battle lobby starts over at 0 - 0, and once played (or 2 hours up) reloads its map fresh.
float btl_reloaded;
void() Battle_EmptyFrame =
{
	if (Lobby_PlayerCount() > 0) { btl_emptyat = time; return; }
	if (time - btl_emptyat < 5) return;
	if (strlen(cvar_string("battle_ffa_voted")))
	{	// P2796: the vote leaves with its voters
		cvar_set("battle_ffa_voted", "");
		Battle_ModeTurn();
	}
	if (btl_round || btl_wins1 || btl_wins2)
	{
		print(sprintf("battle: empty -- the score %g : %g after %g rounds starts over\n", btl_wins1, btl_wins2, btl_round));
		btl_round = btl_wins1 = btl_wins2 = 0;
		if (btl_state != BTL_WAIT) Battle_ToWait();
		btl_reloaded = -1;          // played since the load: reload
	}
	if (btl_reloaded > 0 || time - btl_emptyat < 60 || Tour_Owns() || lobby_map_pending || Vote_Changing()) return;
	if (btl_reloaded == 0 && time < 7200) return;
	if (!Lobby_MapNameOK(mapname)) return;
	btl_reloaded = 1;
	print(sprintf("battle: empty %.0f s, map up %.0f s -- reloading %s\n", time - btl_emptyat, time, mapname));
	localcmd(sprintf("changelevel %s\n", mapname));
};

void() Battle_Frame =
{
	local entity p;
	local float i;
	local vector fv;
	Battle_Cvars();
	Battle_Latch();
	btl_tr = bound(0.005, cvar("pm_ticrate"), 0.05);
	if (!btl_on) { Battle_OffFrame(); return; }
	if (Lobby_Active()) Battle_EmptyFrame();
	Battle_Count();
	if (Battle_LastWords()) Battle_Count();
	if (btl_lwopen) if (btl_state == BTL_LIVE) if (time < btl_until) btl_a1 = btl_a2 = 99;       // P2890: decided once they have had it
	if (btl_state == BTL_WAIT)
	{
		if (Battle_FfaWanted() != btl_ffa) Battle_ModeTurn();     // P2796: one alone need not wait for a round
		if (Battle_Enough() && !Battle_MapDue()) Battle_RoundStart();
	}
	else if (btl_state == BTL_FREEZE)
	{
		if (!Battle_Enough()) Battle_ToWait();
		else if (time >= btl_until) Battle_RoundLive();
	}
	else if (btl_state == BTL_LIVE)
	{
		if (btl_ffa) { if (Battle_Decided() || time >= btl_until) { p = Battle_FfaBest(); Battle_RoundEnd(p ? num_for_edict(p) : 0); } }
		else if (!btl_a1 || !btl_a2) Battle_RoundEnd(btl_a1 ? BTL_RED : (btl_a2 ? BTL_BLUE : 0));
		else if (time >= btl_until) Battle_RoundEnd(btl_a1 > btl_a2 ? BTL_RED : (btl_a2 > btl_a1 ? BTL_BLUE : 0));
	}
	else if (btl_state == BTL_END)
	{
		if (time >= btl_until)
		{
			if (Battle_MapDue()) btl_until = time + 1;     // the lobby changes the map from here
			else if (Battle_Enough()) Battle_RoundStart();
			else Battle_ToWait();
		}
	}
	if (btl_state == BTL_FREEZE || btl_state == BTL_LIVE) lobby_cyc_runseen = time;

	for (i = 0; i < btl_pln; i += 1)
	{
		p = btl_pl[i];
		if (!Battle_Player(p)) continue;     // still one (Battle_Count's list is this frame's)
		if (p.movetype == MOVETYPE_NOCLIP)
		{
			p.movetype = p.run_sp_phase ? MOVETYPE_NONE : MOVETYPE_WALK;
			Battle_Tell(p, sprintf("noclip is off in %s", Battle_Mode()));
		}
		if (p.btl_out)
		{
			if (p.btl_back && time >= p.btl_back && p.btl_team) { p.btl_back = 0; p.btl_out = FALSE; Battle_Respawn(p); Battle_Pub(p); }
			else if (time >= p.btl_specat && (!p.run_sp_phase || !Battle_Alive(p.pb_watch)))
			{
				p.btl_specat = time + 1;
				Battle_Spectate(p, world);
			}
			continue;
		}
		if (p.run_sp_phase) SV_SpecRelease(p, "battle");     // standing players do not watch
		if (p.btl_dizzy)
		{
			if (time >= p.btl_dizzy)
			{
				p.btl_dizzy = 0;
				if (cvar("developer") >= 2) print(sprintf("battle: %s back up at %v\n", p.netname, p.origin));
				if (btl_state != BTL_FREEZE) if (p.btl_hold) { Battle_Unhold(p); p.velocity = p.btl_fallvel; }     // P2511: still falling, it goes on
				p.btl_fallvel = '0 0 0';
				Battle_Pub(p);
			}
			else if (p.btl_hold)
			{
				fv = Battle_Fall(p, frametime);
				if (vlen(fv) >= 5) if (btl_state != BTL_FREEZE) Battle_Slide(p, fv);     // P2536: a knock's flight lands and slides
				// P2511: a held body touches no trigger (teleports, kill volumes), so one still flying after 0.6 s goes
				// back to the mover, dizzy (no swings) and steering in the air, and slides where it lands
				if (p.btl_hold) if (p.btl_fallvel != '0 0 0') if (time > p.btl_dizzyat + 0.6) if (btl_state != BTL_FREEZE)
				{
					Battle_Unhold(p);
					p.velocity = p.btl_fallvel;
					p.btl_fallvel = '0 0 0';
					p.btl_noctl = FALSE;
					Battle_Pub(p);
					if (cvar("developer") >= 2) print(sprintf("battle: %s flies on at %v\n", p.netname, p.origin));
				}
			}
			else if (p.flags & FL_ONGROUND)
			{
				if (vlen([p.velocity_x, p.velocity_y, 0]) < 5)
				{
					Battle_Hold(p);
					if (cvar("developer") >= 2) print(sprintf("battle: %s landed dizzy at %v (%.2f s in)\n", p.netname, p.origin, time - p.btl_dizzyat));
				}
				else if (!p.btl_noctl) Battle_Slide(p, [p.velocity_x, p.velocity_y, 0]);     // P2536: a flier lands
			}
		}
		if (p.btl_whackat && time >= p.btl_whackat)
		{
			p.btl_whackat = 0;
			Battle_Whack(p);
		}
		if (p.weapon != Battle_Holds(p) && p.btl_team && !p.btl_hold) Battle_Arm(p);
	}
	// P2537: the warm-up's (a round's are Battle_RoundStart's); again once the map's spots are in (the first frame can come first)
	if (btl_state == BTL_WAIT) if (!btl_pickups || btl_pickspots != btl_nspots) Battle_PickupsReset();
	Battle_FlyFrame();
	Battle_BallsFrame();
	Battle_SticksFrame();
	Bomb_Frame();
	Battle_PublishState();
};
