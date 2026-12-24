/*
  P2467 Battle Surf, client: the round HUD, the battle board (TAB), the team picker, the
  baseballs, dizzy bodies (seated cross-legged, rocking head, spinning eyes, circling birds),
  the knocked-out camera's orbit (cl_spectate.qc) and the round's last knockout in an inset.
  State: serverinfo "battle" and the players' *bteam *bko *bk *bd *bdz *bb keys (sv_battle.qc).
*/
#define BTL_FEED 6
// Every polygon here goes in both windings: Vulkan culls a DRAWFLAG_TWOSIDED one wound away from the
// eye (BACKLOG, P2471/P2472 section).
#ifndef DRAWFLAG_VIEWMODEL
#define DRAWFLAG_VIEWMODEL 0x4000   // P2471: drawn last in the gun's depth range; older engines ignore it
#endif
float btl_feedat[BTL_FEED], btl_feeda[BTL_FEED], btl_feedv[BTL_FEED], btl_feedc[BTL_FEED];
float btl_feednext;
float btl_kov, btl_koa, btl_koat, btl_koyaw;   // the round's last knockout: victim and attacker slot+1, when
vector btl_kopos;
float btl_evstate, btl_evat, btl_evwin;         // the last round event, as it arrived
float btl_mykoat, btl_mykoby, btl_mykohow;      // you were knocked out, by whom (slot+1); P2486: 1 your serve ran out, 2 your own bomb
float btl_pick, btl_pickshut, btl_pickteam, btl_pickdown, btl_capsent, btl_lastdigit, btl_tossup[QP_NET_SLOTS + 1];
float btl_insetnext;
var float btl_insetgen = -1;
vector btl_insetp, btl_insets;                  // where the inset drew this frame; 0 size: none
#define BTL_RF 40                               // P2514: replay frames kept (1.33 s at 30 a second)
#define BTL_RFB 6                               // bodies a frame (yours and the nearest drawn)
#define BTL_RFL 6                               // balls a frame
vector btl_cball[BTL_RFL];                      // the balls this frame drew (Battle_DrawBall), for the replay
float btl_cballn;
vector btl_insetpiv;                            // P2514: the inset camera's eased pivot and distance
float btl_insetdist, btl_insetfor, btl_insetlast, btl_insetrp, btl_insetyaw, btl_insetyaw0, btl_insetfar;

string btl_birdsnd;                             // P2533: Battle_Birds
// P2537/P2538 pickups (Battle_PickFrame)
.float btl_lpick;               // shown picked up by you at
.float btl_bsndt;               // P2553: your whacked ball's drawn age its bounces were heard to
float btl_pwsndt;
.float btl_sdrop;
float btl_pkn;                  // your pickups shown, not yet in your *bb (oldest first)
float btl_pkat[BTL_MAXBALLS];
float btl_lastbb, btl_tossn, btl_tossat, btl_lstickat, btl_hudn, btl_hudpopat;
string btl_catchsnd, btl_grabsnd, btl_ballmdl;
vector btl_eye, btl_eyef, btl_eyer, btl_eyeu;
entity btl_birdent[QP_NET_SLOTS];
float btl_birdend[QP_NET_SLOTS];
float btl_birdlive;             // P2594: a slot still needs follow, cut or expiry after Battle ends

void() Battle_Init =
{
	local float h;
	registercvar("hud_battle_spin", "12", CVAR_ARCHIVE);   // the knocked-out camera's orbit, degrees a second
	registercvar("hud_profile", "surf", CVAR_ARCHIVE);     // Battle_HudProfile
	registercvar("cl_battle_bodylight", "40", CVAR_ARCHIVE);     // Battle_BodyLight
	registercvar("hud_battle_inset", "1", CVAR_ARCHIVE);   // the round's last knockout in a small camera
	registercvar("hud_battle_inset_aa", "2", CVAR_ARCHIVE);    // P2510: its smoothing, drawn 2x and shrunk (1 off)
	registercommand("battle_teams");
	registercommand("battle_ragtest");
	registercommand("battle_skytest");
	registercvar("battle_test_whack", "0");     // P2498 tests: Battle_TestInput
	registercvar("battle_test_hand", "0");      // tests: Battle_HandAge
	registercvar("battle_test_whack_ofs", "0");     // P2545 tests: that many seconds off the sweet spot
	registercvar("cl_baseball_style", "0", CVAR_ARCHIVE);   // P2507: 0 a 3D ball, 1 a flat cartoon one
	precache_sound("ftesurf/board_bell.wav");
	precache_sound("ftesurf/board_bong.wav");
	precache_sound("ftesurf/board_dong.wav");
	precache_sound("ragman/impact2.wav");
	precache_sound("ragman/spark1.wav");
	h = search_begin("sound/ragman/dizzy_birds.wav", TRUE, TRUE);     // P2533
	if (h >= 0) { if (search_getsize(h) > 0) btl_birdsnd = "ragman/dizzy_birds.wav"; search_end(h); }
	if (btl_birdsnd != "") precache_sound(btl_birdsnd);
	h = search_begin("models/ftesurf/baseball.iqm", TRUE, TRUE);     // P2537: balls at rest drawn by the engine (tools/baseball_model.py)
	if (h >= 0) { if (search_getsize(h) > 0) btl_ballmdl = "models/ftesurf/baseball.iqm"; search_end(h); }
	if (btl_ballmdl != "") precache_model(btl_ballmdl);
	h = search_begin("sound/ragman/ball_catch.wav", TRUE, TRUE);     // P2537
	if (h >= 0) { if (search_getsize(h) > 0) btl_catchsnd = "ragman/ball_catch.wav"; search_end(h); }
	if (btl_catchsnd != "") precache_sound(btl_catchsnd);
	h = search_begin("sound/ragman/stick_grab.wav", TRUE, TRUE);     // P2538
	if (h >= 0) { if (search_getsize(h) > 0) btl_grabsnd = "ragman/stick_grab.wav"; search_end(h); }
	if (btl_grabsnd != "") precache_sound(btl_grabsnd);
	Bomb_Init();
};

float(float argc) Battle_ConsoleCommand =
{
	local float i;
	local vector at;
	if (!strcmp(argv(0), "battle_ragtest"))
	{	// tests: stand over the nearest crash ragdoll's hip, looking down at it (the server wants sv_cheats)
		for (i = 0; i < QP_REMOTE_MAX; i += 1)
			if (qp_remote[i]) if (qp_remote[i].skeletonindex)
			{
				at = QP_Tag(qp_remote[i], gettagindex(qp_remote[i], "Hip"));
				print(sprintf("battle: ragdoll of slot %g hip at %v\n", qp_remote[i].qr_slot, at));
				localcmd(sprintf("cmd battle fallme 1 0 %g %g %g 180 %g\n", at_x + 38, at_y, at_z + 30, argc > 1 ? stof(argv(1)) : 58));
				return TRUE;
			}
		print("battle: no ragdoll\n");
		return TRUE;
	}
	if (!strcmp(argv(0), "battle_skytest"))
	{	// tests: would a splat land where you look, and on what
		at = getproperty(VF_ORIGIN);
		makevectors(getproperty(VF_CL_VIEWANGLES));
		traceline(at, at + v_forward * 8192, MOVE_NOMONSTERS, world);
		i = Decal_TraceSky();
		print(sprintf("battle: skytest '%s' at %v sky %g glass %g\n", trace_surfacename, trace_endpos, i, Decal_TraceSkyGlass(trace_plane_normal)));
		return TRUE;
	}
	if (strcmp(argv(0), "battle_teams")) return FALSE;
	btl_pick = btl_on;
	btl_pickshut = FALSE;
	btl_pickteam = Battle_TeamOf(player_localnum);  // open until the side changes, a key or Esc
	return TRUE;
};

string(float slot1) Battle_Name =
{
	if (slot1 < 1) return "";
	return getplayerkeyvalue(slot1 - 1, "name");
};

// ---- events -------------------------------------------------------------------------------------
void() Battle_LocalBallsClear;
void() Battle_RecReset;
void(float ev) Battle_Event =
{
	local float a, b, c, i;
	local vector at, n;
	a = readbyte(); b = readbyte(); c = readbyte();
	at_x = readfloat(); at_y = readfloat(); at_z = readfloat();
	if (ev == BTL_EV_BOMB) { Bomb_Event(a, b, c, at); return; }
	if (ev == BTL_EV_KO)
	{
		i = btl_feednext;
		btl_feednext = (btl_feednext + 1) % BTL_FEED;
		btl_feedat[i] = cltime; btl_feeda[i] = a; btl_feedv[i] = b; btl_feedc[i] = c;
		btl_kov = b; btl_koa = a; btl_koat = cltime; btl_kopos = at;
		btl_koyaw = random() * 360;
		if (b == player_localnum + 1) { btl_mykoat = cltime; btl_mykoby = a; btl_mykohow = (bomb_boomv != b) ? 0 : (bomb_boomheld ? 1 : ((bomb_boomby == b) ? 2 : 0)); }
		return;
	}
	if (ev == BTL_EV_ROUND)
	{
		btl_evstate = a; btl_evat = cltime; btl_evwin = c;
		if (a == BTL_FREEZE)
		{
			btl_kov = 0; btl_lastdigit = 0; btl_mykoat = 0; Battle_LocalBallsClear(); Battle_RecReset();
			QP_ClearAftermath();    // Lex 23 Dec: last round's ragdolls, their decals and your knockout camera go
		}
		if (a == BTL_LIVE) localsound("ftesurf/board_bell.wav");
		if (a == BTL_END) localsound("ftesurf/board_dong.wav");
		return;
	}
	if (ev == BTL_EV_BALL)
	{
		if (a == BTL_BALL_DIZZY || a == BTL_BALL_FALL) if (c > 0 && c <= QP_NET_SLOTS) if (!(btl_sldz[c - 1] > time)) btl_pdz[c - 1] = time + BTL_DIZZY_GUESS;     // P2539
		if (a == BTL_BALL_DIZZY) { Stick_SoundInit(); Stick_HitSound(at, "ragman/impact2.wav", bound(0, cvar("cl_weapon_sfx"), 1), 0.8, 1, 0.56); }
		if (a == BTL_BALL_BUTTON) pointsound(at, "ragman/spark1.wav", bound(0, cvar("cl_weapon_sfx"), 1) * 0.8, 1);
		if (a == BTL_BALL_PARRY) if (b != player_localnum + 1 || time - btl_predfireat > 1.5)     // P2563: yours shown at the swing
			{ Stick_SoundInit(); Stick_HitSound(at, "ragman/ball_fire.wav", bound(0, cvar("cl_weapon_sfx"), 1), 0.7, 1, 0.6); }
		if (a == BTL_BALL_IMPACT)
		{	// P2550 (Lex): the surface's CS:S impact, as a bullet's (cl_contactfx.qc), no hole
			n = Stick_NormalFrom(b, c);
			traceline(at + n * 4, at - n * 8, MOVE_NOMONSTERS, world);
			if (cvar("developer") >= 2) print("battle: a ball's impact from the server\n");
			CF_Contact(bound(0, cvar("cl_weapon_sfx"), 1) * 0.6, FALSE, FALSE, TRUE);
		}
	}
};

// ---- balls ------------------------------------------------------------------------------------------
.float btl_bst, btl_bown, btl_brx, btl_bage, btl_bhot;
.float btl_bfire;                // P2563: its parries this flight (it burns)
.float btl_phide;                // P2563: drawn no more since you hit it, until the server says so
float btl_pwfire;               // P2563: your shown hit's ball burns at this level
.vector btl_bvel;
// P2498: your toss and whack, shown from your clicks. The server judges the whack on the gap between the
// toss's and the swing's packets (sv_battle.qc Battle_Whack), which is your own timing; so your toss is drawn
// from your right click, and a whack in the window flies off at once. The server's ball then takes over
// (a round trip ahead at first, eased); cl_weapon.qc skips the server's echo of the crack (btl_predhitat).
.float btl_blead, btl_berrat;
.vector btl_berr;
float btl_lbtn, btl_ltoss, btl_lswing, btl_lwhackat, btl_pw, btl_pwat, btl_seensw;
float btl_ltossc;          // P2545: your toss by this machine's own clock (cltime), as the server's command ticks count it;
                           // btl_lwhackat is on it too (time, the server's clock here, jumps as snapshots come late)
vector btl_pwfrom, btl_pwvel;
float btl_ld, btl_ldat, btl_ldprevok;    // P2513: your toss let go by your clock, run until the server's own drop
vector btl_ldfrom, btl_ldvel, btl_ldprev;
void() Battle_LocalBallsClear = { btl_ltoss = btl_ld = btl_pw = btl_lwhackat = 0; };    // P2513: a new round's balls

vector(entity b) Battle_BallPos;
vector() Battle_PwPos;
vector() Battle_LdPos;
vector(float age) Battle_LocalToss;
void() Battle_BallNet =
{
	local vector was;
	local float washad, wasst, wasown, me;
	me = player_localnum + 1;
	washad = (self.classname == "btl_ball");
	wasst = self.btl_bst;
	wasown = self.btl_bown;
	was = '0 0 0';
	if (washad) if (wasst == 1 || wasst == 2)
	{	// where it was drawn (yours in the hand: from your clicks)
		was = Battle_BallPos(self);
		if (wasst == 1) if (wasown == me) { if (btl_ld) was = Battle_LdPos(); else if (btl_ltoss) was = Battle_LocalToss(time - btl_ltoss); }
	}
	self.classname = "btl_ball";
	self.btl_bst = readbyte();
	if (!washad || self.btl_bst != 3) self.btl_lpick = 0;     // P2537
	self.btl_bown = readbyte();
	self.origin_x = readfloat(); self.origin_y = readfloat(); self.origin_z = readfloat();
	self.btl_bvel_x = readfloat(); self.btl_bvel_y = readfloat(); self.btl_bvel_z = readfloat();
	self.btl_bage = readfloat();
	self.btl_bhot = readbyte();
	self.btl_bfire = floor(self.btl_bhot / 2);     // P2563
	self.btl_bhot = self.btl_bhot & 1;
	self.drawmask = 0;
	if (self.btl_bown == player_localnum + 1 || time - self.btl_phide > 1.5) self.btl_phide = 0;     // P2563: yours now (or the server never agreed)
	if (btl_pw) if (self.btl_bown == player_localnum + 1) if (self.btl_bst == 2) if (self.btl_bhot) if (!washad || wasst != 2 || wasown != player_localnum + 1)     // P2563: or yours now (a parry)
	{	// (just whacked: not another of yours still in the air)	// P2498: the server's whack: drawn a round trip ahead of its state for the whole flight (where your shown
		// whack put it), the gap eased
		btl_pw = FALSE;
		self.btl_phide = 0;
		self.btl_blead = bound(0, stof(getplayerkeyvalue(player_localnum, "ping")) * 0.001, 0.6);
		self.btl_bsndt = self.btl_blead;     // P2553
		was = Battle_PwPos();
		self.btl_brx = time;
		self.btl_berr = '0 0 0';
		self.btl_berr = was - Battle_BallPos(self);
		self.btl_berrat = time;
		if (vlen(self.btl_berr) > 1200) self.btl_berr = '0 0 0';     // a swoop onto the server's (it may have hit someone meanwhile), not a jump
		if (cvar("developer") >= 2) print(sprintf("battle: shown whack confirmed after %.3f, %.0f off, shown %v from %v, server %v\n", time - btl_pwat, vlen(self.btl_berr), was, btl_pwfrom, self.origin));
		return;
	}
	if (self.btl_bst != 2) self.btl_blead = 0;
	self.btl_brx = time;
	self.btl_bsndt = self.btl_blead;     // P2553: a new state draws on from here
	self.btl_berr = '0 0 0';
	if (!washad) if (self.btl_bst == 2 || self.btl_bst == 3) if (self.btl_bown == me) if (btl_ld || btl_ltoss)
	{	// P2513: the first word of your toss is its drop already (a lost packet, or it met the world at once)
		washad = TRUE; wasst = 1; wasown = me;
		was = btl_ld ? Battle_LdPos() : Battle_LocalToss(time - btl_ltoss);
	}
	if (washad) if (wasst == 1 || wasst == 2) if (self.btl_bst == 2 || self.btl_bst == 3)
	{	// from where it was drawn, not a jump at each update or as it leaves a hand
		if (wasst == 1) if (wasown == me)
		{	// P2513: your toss left your hand on the server, whatever drew it here
			btl_ld = FALSE;
			btl_ltoss = btl_lwhackat = 0;
			if (!self.btl_bhot)
			{	// dropped (a whack shown here did not happen): a round trip ahead, its body is where yours was then
				btl_pw = FALSE;
				if (self.btl_bst == 2) self.btl_blead = bound(0, stof(getplayerkeyvalue(me - 1, "ping")) * 0.001, 0.6);
				if (cvar("developer") >= 2) print(sprintf("battle: your toss's drop confirmed, %.0f off\n", vlen(was - Battle_BallPos(self))));
			}
		}
		self.btl_berr = was - Battle_BallPos(self);
		self.btl_berrat = time;
		if (vlen(self.btl_berr) > 300) self.btl_berr = '0 0 0';
	}
};

// P2527: the pass entity of this file's ball traces, carrying the ball's contents mask (grates stop it).
entity btl_probe;
entity() Battle_Probe = { if (!btl_probe) { btl_probe = spawn(); btl_probe.hitcontentsmaski = BTL_BALLMASK; } return btl_probe; };

// As the server's Battle_TossPos, on this client's view of the owner (yours predicted).
// sv_battle.qc Battle_BallFly's flight, t on: its gravity, its bounces off the world, its rest (not bodies:
// those are the server's to say). Steps of 0.05 s, each its exact arc.
vector(vector o, vector v, float t) Battle_BallRun =
{
	local float h, i, j, vn, left;
	local vector e, n;
	for (i = 0; i < 32 && t > 0.0001; i += 1)
	{
		h = min(0.05, t);
		t -= h;
		e = o + v * h - [0, 0, 320 * h * h];
		v_z -= 640 * h;
		left = 1;
		for (j = 0; j < 3; j += 1)
		{
			tracebox(o, BTL_BALL_MINS, BTL_BALL_MAXS, e, MOVE_NOMONSTERS, Battle_Probe());
			if (trace_startsolid) traceline(o, e, MOVE_NOMONSTERS, Battle_Probe());     // grazing at the start: the point's path
			if (trace_startsolid) { o = e; break; }
			o = trace_endpos;
			if (trace_fraction >= 1) break;
			n = trace_plane_normal;
			vn = v * n;
			v = (v - n * (vn * 1.55)) * 0.86;
			if (n_z > 0.7 && vlen(v) < 70) return o;
			left *= 1 - trace_fraction;
			e = o + v * (h * left);
		}
	}
	return o;
};

// P2563 (Lex: hit back the balls thrown at you, and balls on the ground): your predicted swing's shaft (cl_weapon.qc
// WP_SwingWorldFrame) against the balls as drawn; the crack and flash at once, the server's echo skipped (btl_predhitat).
// The server judges it on the ball where you saw it (sv_battle.qc Battle_BatBalls).
#define BTL_BAT_R_CL 14
float(vector grip, vector dir, float len, float back) Battle_PredBatBall =
{
	local entity b;
	local vector at, c, look, chest, out, d;
	local float k, w, parry, spd;
	local string samp;
	at = '0 0 0';
	chest = Battle_Chest(pmove_org, Battle_MeDucked());
	look = getproperty(VF_CL_VIEWANGLES);
	for (b = find(world, classname, "btl_ball"); b; b = find(b, classname, "btl_ball"))
	{
		if (b.btl_bst == 2) at = Battle_BallPos(b) - b.btl_bvel * back;     // where it was drawn at this sample (a frame's samples)
		else if (b.btl_bst == 3) { if (b.btl_lpick) continue; at = b.origin; }
		else continue;
		k = bound(0, (at - grip) * dir, len);
		c = grip + dir * k;
		if (vlen(at - c) > BTL_BAT_R_CL)
		{	// the server's Battle_ParryWait + Battle_SwingMeets: a hot ball on course for your body, faced, that the server holds
			// for your swing -- from a one-way trip before it reaches you as drawn to a one-way trip after (its hold)
			if (b.btl_bst != 2 || !b.btl_bhot || b.btl_bown == player_localnum + 1) continue;
			spd = vlen(b.btl_bvel);
			if (spd < 1) continue;
			out = b.btl_bvel * (1 / spd);
			d = chest - at;
			k = d * out;                    // how far ahead along its way its nearest pass to you is
			d = d - out * k;
			if (d_x * d_x + d_y * d_y > 30 * 30 || d_z < -20 || d_z > 50) continue;
			w = bound(0, stof(getplayerkeyvalue(player_localnum, "ping")) * 0.001, 0.6) * 0.5;
			if (k / spd > w + 0.05 || k / spd < 0 - w - 0.03) continue;
			makevectors([0, look_y, 0]);
			if (v_forward * normalize([0 - b.btl_bvel_x, 0 - b.btl_bvel_y, 0]) < 0.3) continue;
		}
		w = getstatf(STAT_ACTIVEWEAPON);
		samp = (w == FS_WEAPON_BAT) ? "ragman/crack_bat.wav" : ((w == FS_WEAPON_ADMINSTICK) ? "ragman/crack_wood.wav" : "ragman/crack_stick.wav");
		btl_predhitat = time;
		RM_StickHit(at);
		Stick_SoundInit();
		Stick_HitSound(at, samp, bound(0, cvar("cl_weapon_sfx"), 1), 0.8, 1, 1.05);
		parry = (b.btl_bst == 2 && b.btl_bhot && b.btl_bown != player_localnum + 1);
		if (parry)
		{
			btl_predfireat = time;
			Stick_HitSound(at, "ragman/ball_fire.wav", bound(0, cvar("cl_weapon_sfx"), 1), 0.7, 1, 0.6);
		}
		// its new flight shown now, as your whack's (btl_pw, P2498), by the server's rule (sv_battle.qc Battle_BatBall)
		if (b.btl_bst == 3 || at_z < chest_z - 24) { makevectors([0, look_y, 0]); out = normalize(v_forward + '0 0 0.45'); spd = 1000; }
		else
		{
			look_x = bound(-45, look_x, 45);
			makevectors(look);
			out = normalize(v_forward + '0 0 0.06');
			spd = parry ? max(1300, vlen(b.btl_bvel) * 1.2) : 1300;
		}
		btl_pwfrom = at;
		btl_pwvel = pmove_vel + out * min(spd, 6000);
		btl_pwat = time;
		btl_pwsndt = 0;
		btl_pwfire = parry ? b.btl_bfire + 1 : 0;
		btl_pw = TRUE;
		b.btl_phide = time;
		if (cvar("developer") >= 2) print(sprintf("battle: your swing met a ball at %v (shown, %s)\n", at, (b.btl_bst == 3) ? "on the ground" : (b.btl_bhot ? "parry" : "loose")));
		return TRUE;
	}
	return FALSE;
};

// P2563: a parried ball burns: flames streaming back from it, longer with each parry, and its light.
void(vector o, vector v, float level) Battle_DrawFire =
{
	local vector back, side, c, tail;
	local float i, s, f, k, len, a, spd;
	spd = vlen(v);
	back = (spd > 1) ? v * (-1 / spd) : '0 0 1';
	side = crossproduct(back, o - getproperty(VF_ORIGIN));
	if (vlen(side) < 0.001) return;
	side = normalize(side);
	k = min(level, 6);
	len = 16 + 7 * k + min(spd, 4000) * 0.008;
	for (i = 0; i < 3; i += 1)
	{
		f = cltime * (11 + i * 4) + i * 1.7;
		s = (3.4 + k * 0.45) * (1 - i * 0.2);
		a = 0.6 - i * 0.14;
		c = o + side * sin(f) * 1.2;
		tail = c + back * len * (0.75 + 0.25 * sin(f * 1.3)) * (1 + i * 0.3) + side * sin(f * 0.7) * 3;
		R_BeginPolygon("", DRAWFLAG_ADD | DRAWFLAG_TWOSIDED);
		R_PolygonVertex(c - side * s, '0 0 0', '1 0.62 0.16', a);
		R_PolygonVertex(c + side * s, '0 0 0', '1 0.62 0.16', a);
		R_PolygonVertex(tail, '0 0 0', '1 0.12 0.02', 0);
		R_EndPolygon();
	}
	dynamiclight_add(o, 70 + 20 * k, '1.3 0.55 0.15', 0, "", PFLAGS_NOSHADOW);
};

// P2553 (Lex: the thrower heard their ball's bounces a round trip late): Battle_BallRun's path from o, the surface's
// impact (CF_Contact, as the server's BTL_BALL_IMPACT, which leaves the thrower out) at each bounce it draws in (t0, t1].
void(vector o, vector v, float t0, float t1) Battle_BallBounces =
{
	local float h, i, j, vn, left, t, bt;
	local vector e, n;
	t = 0;
	for (i = 0; i < 32 && t < t1 - 0.0001; i += 1)
	{
		h = min(0.05, t1 - t);
		e = o + v * h - [0, 0, 320 * h * h];
		v_z -= 640 * h;
		left = 1;
		for (j = 0; j < 3; j += 1)
		{
			tracebox(o, BTL_BALL_MINS, BTL_BALL_MAXS, e, MOVE_NOMONSTERS, Battle_Probe());
			if (trace_startsolid) traceline(o, e, MOVE_NOMONSTERS, Battle_Probe());
			if (trace_startsolid) { o = e; break; }
			o = trace_endpos;
			if (trace_fraction >= 1) break;
			n = trace_plane_normal;
			vn = v * n;
			bt = t + h * (1 - left * (1 - trace_fraction));
			if (-vn > 200) if (bt > t0) if (bt <= t1)
			{
				if (cvar("developer") >= 2) print(sprintf("battle: your ball's impact shown at %v\n", o));
				CF_Contact(bound(0, cvar("cl_weapon_sfx"), 1) * 0.6, FALSE, FALSE, TRUE);
			}
			v = (v - n * (vn * 1.55)) * 0.86;
			if (n_z > 0.7 && vlen(v) < 70) return;
			left *= 1 - trace_fraction;
			e = o + v * (h * left);
		}
		t += h;
	}
};

// P2513: the chest a toss is held at, as the server's Stick_Chest (origin + maxs_z - 17) on this lobby's hull,
// standing or ducked (it was 45 over the feet either way: 17 too high ducked); the feet as QP_Feet has them.
vector(vector org, float duck) Battle_Chest =
{
	local float h;
	if (qp_centered) h = duck ? 36 : 72;
	else
	{
		h = serverkeyfloat(duck ? "pm_duckheight" : "pm_standheight");
		if (h <= 0) h = duck ? 45 : 62;
	}
	return QP_Feet(org, duck) + [0, 0, h - 17];
};
float() Battle_MeDucked = { return (getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED) != 0; };

vector(entity b) Battle_BallPos =
{
	local float age, yaw, dt;
	local vector chest, off;
	local entity body;
	if (b.btl_bst == 1)
	{
		age = min(BTL_TOSS_LIFE, b.btl_bage + (time - b.btl_brx));
		if (b.btl_bown == player_localnum + 1)
		{
			chest = Battle_Chest(pmove_org, Battle_MeDucked());
			off = getproperty(VF_CL_VIEWANGLES);
			yaw = off_y;
		}
		else
		{
			body = Body_Find(b.btl_bown - 1);
			if (!body) return b.origin;
			chest = Battle_Chest(body.pb_rorg, (body.pb_rfl & PBF_DUCKED) != 0);
			yaw = body.pb_rang_y;
		}
		off = Battle_Toss(age);
		makevectors([0, yaw, 0]);
		traceline(chest, chest + v_forward * off_x + v_right * off_y + v_up * off_z, MOVE_NOMONSTERS, Battle_Probe());
		return trace_endpos;    // P2513: not into the floor before the server's drop arrives
	}
	if (b.btl_bst == 2)
	{	// 20 Hz (P2498): run on by the server's rules (your own whack's, a round trip further: see Battle_BallNet)
		dt = bound(0, time - b.btl_brx, 0.25) + b.btl_blead;
		return Battle_BallRun(b.origin, b.btl_bvel, dt) + b.btl_berr * pow(0.5, (time - b.btl_berrat) / 0.1);
	}
	return b.origin + b.btl_berr * pow(0.5, (time - b.btl_berrat) / 0.1);
};

// P2498: your toss as drawn from your click (Battle_BallPos's own-toss path), and your shown whack's flight.
vector(float age) Battle_LocalToss =
{
	local vector chest, off, ang;
	chest = Battle_Chest(pmove_org, Battle_MeDucked());
	ang = getproperty(VF_CL_VIEWANGLES);
	off = Battle_Toss(min(BTL_TOSS_LIFE, age));
	makevectors([0, ang_y, 0]);
	return chest + v_forward * off_x + v_right * off_y + v_up * off_z;
};
vector() Battle_PwPos =
{
	return Battle_BallRun(btl_pwfrom, btl_pwvel, time - btl_pwat);
};

// P2513: your toss leaves your hand as the server's does (sv_battle.qc Battle_BallThink): where its drawn path
// meets the world, else at BTL_TOSS_LIFE, with your motion and the hand's fall; drawn on until the server's drop.
void(vector at, float age) Battle_LocalDrop =
{
	btl_ld = TRUE;
	btl_ldfrom = at;
	btl_ldvel = pmove_vel + [0, 0, BTL_TOSS_VZ - BTL_TOSS_G * min(age, BTL_TOSS_LIFE)];
	btl_ldat = time;
	btl_ltoss = btl_lwhackat = btl_ldprevok = 0;
	if (cvar("developer") >= 2) print(sprintf("battle: your toss dropped at %.2f s\n", age));
};
vector() Battle_LdPos = { return Battle_BallRun(btl_ldfrom, btl_ldvel, time - btl_ldat); };
void() Battle_LocalTossStep =
{
	local float age;
	local vector p;
	if (btl_ld) if (time - btl_ldat > 0.5 + bound(0, stof(getplayerkeyvalue(player_localnum, "ping")) * 0.001, 0.6)) btl_ld = FALSE;     // the server's never came
	if (!btl_ltoss) { btl_ldprevok = FALSE; return; }
	age = time - btl_ltoss;
	if (age >= BTL_TOSS_LIFE) { Battle_LocalDrop(Battle_LocalToss(BTL_TOSS_LIFE), BTL_TOSS_LIFE); return; }
	p = Battle_LocalToss(age);
	if (btl_ldprevok) if (vlen(p - btl_ldprev) < 256)
	{
		tracebox(btl_ldprev, BTL_BALL_MINS, BTL_BALL_MAXS, p, MOVE_NOMONSTERS, Battle_Probe());
		if (!trace_startsolid) if (trace_fraction < 1) { Battle_LocalDrop(trace_endpos, age); return; }
	}
	btl_ldprev = p;
	btl_ldprevok = TRUE;
};

// P2504: a right click alone is the toss's while one is up, the one this click starts included (Battle_InputFrame
// runs first); otherwise the server swings on it (sv_battle.qc Battle_StickFrame).
float() Battle_AltTosses = { return (btl_ltoss || btl_tossup[player_localnum + 1]); };

// Tests (sv_cheats only; battle_test_whack 1): toss, then swing so the bat meets it at the sweet spot by this
// client's own clock (BTL_SWEET under Battle_Toss is at 0.5786 s; the swing contacts BTL_CONTACT after its click).
float btl_tnext, btl_tstep;
void() Battle_TestInput =
{
	if (!cvar("battle_test_whack") || !btl_on || btl_bomb || strtolower(serverkey("*cheats")) != "on") return;
	if (Battle_OutOf(player_localnum) || !Battle_TeamOf(player_localnum) || btl_state == BTL_FREEZE) return;
	if (btl_tstep == 1) { if (cltime >= btl_ltossc + 0.5786 - BTL_CONTACT + cvar("battle_test_whack_ofs")) { input_buttons = input_buttons | 1; btl_tstep = 2; btl_tnext = time + 1.6; } return; }
	if (time < btl_tnext || Battle_BallsOf(player_localnum) < 1) return;
	if (btl_lbtn & 4) return;       // its up first, for the edge
	input_buttons = input_buttons | 4;
	btl_tstep = 1;
};

// CSQC_Input_Frame's: your toss (right click's edge with a ball, none up) and swings as Battle_StickFrame and
// SV_StickFrame start them; a swing with your toss up whacks it at BTL_CONTACT, judged here as the server will.
void() Battle_InputFrame =
{
	local float me, swing, age, h, q, spd;
	local vector ang, dir, off;
	me = player_localnum + 1;
	Battle_LocalTossStep();
	if (btl_pw) if (time - btl_pwat > bound(0, stof(getplayerkeyvalue(me - 1, "ping")) * 0.001, 0.6) + 0.4) btl_pw = FALSE;
	if (btl_lwhackat) if (cltime >= btl_lwhackat)
	{
		age = btl_lwhackat - btl_ltossc;     // P2545: as the server's ticks judge it (sv_battle.qc Battle_Whack)
		btl_lwhackat = 0;
		off = Battle_Toss(age);
		h = off_z;
		if (btl_ltoss) if (age >= 0.25) if (fabs(h - BTL_SWEET) <= BTL_WINDOW)
		{	// as Battle_Whack: the speed by the hand-to-sweet-spot gap, the swing's way, a little up
			q = 1 - fabs(h - BTL_SWEET) / BTL_WINDOW;
			spd = 1050 + 650 * q;
			ang = getproperty(VF_CL_VIEWANGLES);
			ang_x = bound(-45, ang_x, 45);
			makevectors(ang);
			dir = normalize(v_forward + '0 0 0.06');
			btl_pwfrom = Battle_LocalToss(age);
			btl_pwvel = pmove_vel + dir * spd;
			btl_pwat = time;
			btl_pwsndt = 0;
			btl_pwfire = 0;
			btl_pw = TRUE;
			btl_ltoss = 0;
			Bomb_PredCrack(btl_pwfrom);     // the bat's crack and flash now (and btl_predhitat: no echo)
		}
	}
	// P2504: the swing is the predicted one (WP_SwingInputFrame, at the end of the last input frame), at its own click
	swing = (wp_swingat && wp_swingat != btl_seensw);
	if (!wp_swingat) if (btl_seensw) { btl_lwhackat = 0; btl_pw = FALSE; }     // taken back (WP_SwingCancel)
	btl_seensw = wp_swingat;
	if (btl_on) if (!btl_bomb) if (Battle_TeamOf(me - 1)) if (!Battle_OutOf(me - 1)) if (btl_state != BTL_FREEZE) if (Battle_DizzyLeft(me - 1) <= 0)
	{
		if (swing)
		{
			btl_lswing = time - (cltime - wp_swingat);
			if (btl_ltoss) btl_lwhackat = wp_swingat + BTL_CONTACT;     // P2545: cltime
		}
		if ((input_buttons & 4) && !(btl_lbtn & 4) && Battle_BallsOf(me - 1) > 0 && !btl_ltoss && !btl_tossup[me])
		{
			btl_ltoss = time;       // the toss (sv_battle.qc Battle_StickFrame: it swallows that click)
			btl_ltossc = cltime;
			btl_tossn = 1;          // P2537: out of the count until your *bb says so
			btl_tossat = time;
		}
	}
	// P2535/P2536: a dizzy body held or sliding (on the mover's own friction, sv_battle.qc) is not yours to steer: no
	// move, no jump. A knock's flight that flies on past 0.6 s steers in the air.
	if (btl_on) if (Battle_NoCtl(me - 1))
	{
		input_movevalues = '0 0 0';
		input_buttons = input_buttons - (input_buttons & 2);
	}
	if (btl_usepress)
	{	// P2548: share's key as a +use press (.button5, input bit 16), long enough for one packet to carry it
		if (btl_on) if (cltime - btl_usepress < 0.1) input_buttons = input_buttons | 16;
		if (!btl_on || cltime - btl_usepress >= 0.1) btl_usepress = 0;
	}
	btl_lbtn = input_buttons;
};

vector(float lat, float lon) Battle_SphereDir =
{
	local float cl;
	cl = cos(lat * 0.0174533);
	return [cl * cos(lon * 0.0174533), cl * sin(lon * 0.0174533), sin(lat * 0.0174533)];
};

// P2507 (Lex: inside out, the seam should go all round, or a sprite like the bat): two looks, cl_baseball_style.
// The default polygon shader blends and writes no depth (the far side showed through), so both draw with an
// opaque two-sided one; a fading ball (a < 1) keeps the blended one.
float btl_ballsh;
string(float a) Battle_BallShader =
{
	if (btl_ballsh != inv_gen + 1)
	{	// made again after a renderer restart (Inv_N)
		btl_ballsh = inv_gen + 1;
		shaderforname(Inv_N("ftesurf/btl_ball"), "{\n cull disable\n {\n map $whiteimage\n rgbgen vertex\n }\n}\n");
	}
	return (a < 1) ? "" : Inv_N("ftesurf/btl_ball");
};

// One quad, both windings (Vulkan culls a two-sided one wound away).
void(string sh, float fl, vector p0, vector p1, vector p2, vector p3, vector col, float a) Battle_Quad2 =
{
	R_BeginPolygon(sh, fl);
	R_PolygonVertex(p0, '0 0 0', col, a); R_PolygonVertex(p1, '0 0 0', col, a);
	R_PolygonVertex(p2, '0 0 0', col, a); R_PolygonVertex(p3, '0 0 0', col, a);
	R_EndPolygon();
	R_BeginPolygon(sh, fl);
	R_PolygonVertex(p3, '0 0 0', col, a); R_PolygonVertex(p2, '0 0 0', col, a);
	R_PolygonVertex(p1, '0 0 0', col, a); R_PolygonVertex(p0, '0 0 0', col, a);
	R_EndPolygon();
};

// A baseball's seam: one closed figure-eight round the whole ball (the tennis-ball curve), t 0..2pi, on the unit sphere.
vector(float t) Battle_SeamDir = { return normalize([0.75 * cos(t) + 0.25 * cos(t * 3), 0.75 * sin(t) - 0.25 * sin(t * 3), 0.866 * sin(t * 2)]); };

// 0: a lit 3D ball, its red seam round all of it; spin turns the seam.
void(vector c, float r, float spin, float a, float fl) Battle_DrawBall3D =
{
	local float i, j, la, lo, sh, k;
	local vector d0, d1, d2, d3, n, col, u, v, w, s0, s1, t0, t1, b0, lt;
	local string m;
	m = Battle_BallShader(a);
	lt = normalize('0.35 0.25 1');
	for (i = 0; i < 6; i += 1)
	for (j = 0; j < 12; j += 1)
	{
		la = -90 + i * 30;
		lo = j * 30;
		d0 = Battle_SphereDir(la, lo);
		d1 = Battle_SphereDir(la, lo + 30);
		d2 = Battle_SphereDir(la + 30, lo + 30);
		d3 = Battle_SphereDir(la + 30, lo);
		n = normalize(d0 + d1 + d2 + d3);
		sh = 0.86 + 0.14 * max(0, n * lt);     // P2524: almost fullbright
		col = '1 0.97 0.9' * sh;
		Battle_Quad2(m, fl, c + d0 * r, c + d1 * r, c + d2 * r, c + d3 * r, col, a);
	}
	makevectors([35, spin, spin * 0.5]);
	u = v_forward; v = v_right; w = v_up;
	for (k = 0; k < 36; k += 1)
	{
		s0 = Battle_SeamDir(k * 0.174533); s1 = Battle_SeamDir((k + 1) * 0.174533);
		s0 = u * s0_x + v * s0_y + w * s0_z;
		s1 = u * s1_x + v * s1_y + w * s1_z;
		b0 = normalize(crossproduct(s1 - s0, s0)) * (r * 0.07);     // the band's width, across the curve on the surface
		t0 = c + s0 * (r * 1.015);
		t1 = c + s1 * (r * 1.015);
		sh = 0.86 + 0.14 * max(0, s0 * lt);
		Battle_Quad2(m, fl, t0 - b0, t0 + b0, t1 + b0, t1 - b0, '0.95 0.12 0.08' * sh, a);
	}
};

// 1: a flat cartoon ball that faces the camera, as the bat is drawn: a dark rim, a lit cream face, two seams
// that turn with spin.
void(vector c, float r, float spin, float a, float fl) Battle_DrawBallFlat =
{
	local float i, t, q, k;
	local vector rt, up, p, p1, ang, col, cr;
	local string m;
	m = Battle_BallShader(a);
	ang = getproperty(VF_ANGLES);
	makevectors(ang);
	rt = v_right; up = v_up;
	c -= v_forward * (r * 0.3);     // its face where the ball's front would be
	for (k = 0; k < 4; k += 1)
	{	// the rim, then the face over it (a hair nearer the eye); each both ways round (Vulkan's culling)
		R_BeginPolygon(m, fl);
		for (i = 0; i < 20; i += 1)
		{
			t = ((k % 2) ? 19 - i : i) * 0.314159;
			p = rt * cos(t) + up * sin(t);
			if (k < 2) { R_PolygonVertex(c + p * (r * 1.14), '0 0 0', '0.12 0.06 0.05', a); continue; }
			col = '1 0.97 0.9' * ((cos(t) * -0.5 + sin(t) * 0.85 > 0.2) ? 1 : 0.92);      // lit from the top left (P2524: barely)
			R_PolygonVertex(c - v_forward * 0.05 + p * r, '0 0 0', col, a);
		}
		R_EndPolygon();
	}
	// two seams, each an arc bowed toward the middle, turned by spin
	cr = '0.86 0.1 0.08';
	for (k = -1; k <= 1; k += 2)
	for (i = 0; i < 8; i += 1)
	{
		t = -1.1 + i * 0.275;
		p = [k * (0.62 - 0.28 * cos(t * 1.3)), sin(t) * 0.78, 0];
		t += 0.275;
		p1 = [k * (0.62 - 0.28 * cos(t * 1.3)), sin(t) * 0.78, 0];
		q = spin * 0.0174533;
		p = [p_x * cos(q) - p_y * sin(q), p_x * sin(q) + p_y * cos(q), 0];
		p1 = [p1_x * cos(q) - p1_y * sin(q), p1_x * sin(q) + p1_y * cos(q), 0];
		p = c - v_forward * 0.1 + (rt * p_x + up * p_y) * r;
		p1 = c - v_forward * 0.1 + (rt * p1_x + up * p1_y) * r;
		col = normalize(crossproduct(p1 - p, v_forward)) * (r * 0.075);
		Battle_Quad2(m, fl, p - col, p + col, p1 + col, p1 - col, cr, a);
	}
};

// P2653: held, thrown and hit balls are the resting ball's model too (one call; the polygon ball rebuilt for 24 held ones
// was 3.7 ms a frame). FALSE without the model or in the cartoon look. fp: in your hand, placed as the arm is (Stick_ViewVec).
entity btl_ballent;
float(vector c, float r, float spin, float fp) Battle_BallModel =
{
	local entity e;
	if (btl_ballmdl == "") return FALSE;
	if (cvar("cl_baseball_style") == 1) return FALSE;
	e = btl_ballent;
	if (!e)
	{
		e = btl_ballent = spawn();
		setmodel(e, btl_ballmdl);
	}
	e.scale = r / 3.12;      // tools/baseball_model.py's 3.12
	e.angles = [35, spin % 360, (spin * 0.5) % 360];
	e.effects = EF_FULLBRIGHT | EF_NOSHADOW;
	e.renderflags = 0;
	if (fp)
	{
		makevectors(getproperty(VF_ANGLES));
		c = Stick_ViewVec(c - getproperty(VF_ORIGIN));
		e.effects |= WP_EF_NOGUNBOB;
		e.renderflags = RF_VIEWMODEL | RF_DEPTHHACK | RF_NOSHADOW;
		if (vm_capfov) setproperty(VM_FOVPROPERTY, cvar("fov"));
	}
	setorigin(e, c);
	addentity(e);
	return TRUE;
};

// glow: a ball in the air (tossed, hit, dropped); one in a hand or at rest has none (Lex 23 Dec)
void(vector c, float r, float spin, float a, float fp, float glow) Battle_DrawBall =
{
	local float fl;
	fl = DRAWFLAG_TWOSIDED | (fp ? DRAWFLAG_VIEWMODEL : 0);
	if (!fp) if (btl_cballn < BTL_RFL) { btl_cball[btl_cballn] = c; btl_cballn += 1; }     // P2514: for the replay
	r *= 1.44;      // P2524 (Lex): a fifth bigger, to be seen; and again 23 Dec (BTL_BALL_DRAW)
	if (glow) Bomb_Glow(c, r * 2.6, '0.2 0.2 0.2');     // Lex 23 Dec: a subtle white glow
	if (a >= 1) if (Battle_BallModel(c, r, spin, fp)) return;
	if (cvar("cl_baseball_style") == 1) Battle_DrawBallFlat(c, r, spin, a, fl);
	else Battle_DrawBall3D(c, r, spin, a, fl);
};

// P2524 (Lex): a streak behind a moving ball, its own width at the ball tapering to nothing; blended (it is see-through),
// camera-facing, both windings. Lex 23 Dec (more visible, longer, sooner): from 200 u/s, 0.6 at 700, 0.09 s of flight.
void(vector c, vector v) Battle_DrawTrail =
{
	local float spd, a, len;
	local vector dir, side, tail, cr;
	spd = vlen(v);
	a = bound(0, (spd - 200) / 500, 1) * 0.6;
	if (a <= 0.01) return;
	dir = v * (1 / spd);
	len = min(spd * 0.09, 160);
	tail = c - dir * len;
	side = crossproduct(dir, c - getproperty(VF_ORIGIN));
	if (vlen(side) < 0.001) return;
	side = normalize(side) * (BTL_BALL_DRAW - 0.4);      // the ball's radius, less the taper's start
	cr = '1 0.97 0.9';
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(c - side, '0 0 0', cr, a); R_PolygonVertex(c + side, '0 0 0', cr, a);
	R_PolygonVertex(tail, '0 0 0', cr, 0);
	R_EndPolygon();
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(tail, '0 0 0', cr, 0); R_PolygonVertex(c + side, '0 0 0', cr, a);
	R_PolygonVertex(c - side, '0 0 0', cr, a);
	R_EndPolygon();
};

// ---- pickups (P2537/P2538) ----------------------------------------------------------------------------
// Lex: balls where the map's weapons were (sv_battle.qc Battle_SpotsSpawn), up to BTL_MAXBALLS, sticks where its AWPs were.
// Your own pickup is shown at once (gone, counted, heard) by the server's rule (Battle_BallThink, Battle_SticksFrame) on
// your predicted origin; your *bb / *bs then take over, and one the server gave someone else comes back after a round trip.

float() Battle_PickWait = { return bound(0, stof(getplayerkeyvalue(player_localnum, "ping")) * 0.001, 0.6) + 0.35; };
float() Battle_StickShown = { return Battle_StickOf(player_localnum) || (btl_lstickat && time - btl_lstickat < Battle_PickWait()); };
float() Battle_BallsShown =
{
	if (Battle_StickShown()) return 0;
	return bound(0, Battle_BallsOf(player_localnum) + btl_pkn - btl_tossn, BTL_MAXBALLS);
};
void() Battle_PickPop =
{
	local float i;
	for (i = 1; i < btl_pkn; i += 1) btl_pkat[i - 1] = btl_pkat[i];
	btl_pkn = max(0, btl_pkn - 1);
};

void() Battle_StickNet =
{
	if (self.classname != "btl_stickp") { self.btl_brx = time; self.btl_lpick = 0; }
	self.classname = "btl_stickp";
	self.origin_x = readfloat(); self.origin_y = readfloat(); self.origin_z = readfloat();
	self.btl_sdrop = readbyte();
	self.drawmask = 0;
};

// After Battle_Cache: the server's word on yours, then any pickup under you now.
void() Battle_PickFrame =
{
	local float me, bb, k, w;
	local entity b;
	local vector d, o;
	me = player_localnum;
	bb = Battle_BallsOf(me);
	w = Battle_PickWait();
	if (bb > btl_lastbb) for (k = bb - btl_lastbb; k > 0 && btl_pkn > 0; k -= 1)
	{
		if (cvar("developer") >= 2) print(sprintf("battle: shown pickup confirmed after %.3f s\n", time - btl_pkat[0]));
		Battle_PickPop();
	}
	if (bb < btl_lastbb) btl_tossn = 0;
	btl_lastbb = bb;
	while (btl_pkn > 0 && time - btl_pkat[0] > w) Battle_PickPop();
	if (btl_tossn) if (time - btl_tossat > w) btl_tossn = 0;
	if (Battle_StickOf(me)) if (btl_lstickat) { if (cvar("developer") >= 2) print(sprintf("battle: shown stick confirmed after %.3f s\n", time - btl_lstickat)); btl_lstickat = 0; }
	if (btl_bomb || !Battle_TeamOf(me) || Battle_OutOf(me) || Battle_DizzyLeft(me) > 0 || Spec_Active()) return;
	if (btl_state != BTL_LIVE && btl_state != BTL_WAIT) return;
	o = pmove_org + '0 0 20';
	if (!Battle_StickShown())
	for (b = find(world, classname, "btl_stickp"); b; b = find(b, classname, "btl_stickp"))
	{
		if (b.btl_lpick && time - b.btl_lpick < w) continue;
		if (time - b.btl_brx < 0.5) continue;
		d = b.origin - o;
		if (fabs(d_z) > 60 || d_x * d_x + d_y * d_y > 40 * 40) continue;
		traceline(b.origin, o, MOVE_NOMONSTERS, Battle_Probe());
		if (trace_fraction < 1) continue;
		b.btl_lpick = btl_lstickat = time;
		btl_pkn = 0;            // the stick takes the balls
		if (btl_grabsnd != "") localsound(btl_grabsnd);
		if (cvar("developer") >= 2) print(sprintf("battle: shown taking the stick at %v\n", b.origin));
		return;
	}
	if (Battle_BallsShown() >= BTL_MAXBALLS || Battle_StickShown()) return;
	for (b = find(world, classname, "btl_ball"); b; b = find(b, classname, "btl_ball"))
	{
		if (b.btl_bst != 3) continue;
		if (b.btl_lpick && time - b.btl_lpick < w) continue;
		if (b.btl_bage + (time - b.btl_brx) < 0.5) continue;
		d = b.origin - o;
		if (fabs(d_z) > 52 || d_x * d_x + d_y * d_y > 30 * 30) continue;
		traceline(b.origin, o, MOVE_NOMONSTERS, Battle_Probe());
		if (trace_fraction < 1) continue;
		b.btl_lpick = time;
		btl_pkat[btl_pkn] = time;
		btl_pkn += 1;
		if (btl_catchsnd != "") localsound(btl_catchsnd);
		if (cvar("developer") >= 2) print(sprintf("battle: shown picking up a ball at %v (%g shown)\n", b.origin, Battle_BallsShown()));
		return;     // one a frame
	}
};

// A ball at rest. The engine draws the model (tools/baseball_model.py) once its landing has eased (one call: the
// polygon ball is ~1100 builtin calls, 95 of them on greatriver took a rig view from 160 to 100 fps). Without the
// model (a lobby's csprogs ahead of the client): the full ball near, a lit disc facing the eye further, nothing
// behind the eye or past 3000 units. Not in the replay's list (resting balls are many).
void(entity b, vector c) Battle_DrawRestBall =
{
	local vector d, p;
	local float dist, r, i, k, t;
	local string m;
	d = c - btl_eye;
	dist = vlen(d);
	if (dist > 3000 || d * btl_eyef < -8) return;
	if (btl_ballmdl != "") if (cvar("cl_baseball_style") != 1) if (time - b.btl_berrat > 0.3)
	{
		if (b.model != btl_ballmdl)
		{
			setmodel(b, btl_ballmdl);
			b.angles = [0, (b.origin_x * 7 + b.origin_y * 13) % 360, 25];     // a seam that differs ball to ball
			b.effects = EF_FULLBRIGHT | EF_NOSHADOW;                            // P2524: near fullbright
			b.scale = BTL_BALL_DRAW / 3.12;                                     // tools/baseball_model.py's 3.12
		}
		addentity(b);
		return;
	}
	r = BTL_BALL_DRAW;
	if (dist < 450)
	{
		if (cvar("cl_baseball_style") == 1) Battle_DrawBallFlat(c, r, 0, 1, DRAWFLAG_TWOSIDED);
		else Battle_DrawBall3D(c, r, 0, 1, DRAWFLAG_TWOSIDED);
		return;
	}
	m = Battle_BallShader(1);
	for (k = 0; k < 2; k += 1)
	{
		R_BeginPolygon(m, DRAWFLAG_TWOSIDED);
		for (i = 0; i < 10; i += 1)
		{
			t = ((k == 1) ? 9 - i : i) * 0.628318;
			p = btl_eyer * cos(t) + btl_eyeu * sin(t);
			R_PolygonVertex(c + p * r, '0 0 0', '1 0.97 0.9' * (0.9 + 0.1 * sin(t)), 1);
		}
		R_EndPolygon();
	}
};

float btl_beamsh;
string() Battle_BeamShader =
{
	if (btl_beamsh != inv_gen + 1)
	{	// made again after a renderer restart (Inv_N)
		btl_beamsh = inv_gen + 1;
		shaderforname(Inv_N("ftesurf/btl_beam"), "{\n cull disable\n {\n map $whiteimage\n blendfunc GL_SRC_ALPHA GL_ONE\n rgbgen vertex\n alphagen vertex\n }\n}\n");
	}
	return Inv_N("ftesurf/btl_beam");
};

// Lex's fake spotlight on a stick, from the floor up (Lex 23 Dec: "shining upwards"): a bright spot on the floor under it, a
// soft additive cone that widens and fades to nothing up to 130 units over it, and a light below it (no shadows). Both windings (Vulkan culls a two-sided polygon wound away).
void(vector c) Battle_Spotlight =
{
	local vector top, base, col, t0, t1, b0, b1;
	local float k, w, a0, a1, fade, wide;
	local string sh;
	traceline(c, c + '0 0 130', MOVE_NOMONSTERS, world);
	top = trace_endpos - '0 0 2';
	k = bound(0, (top_z + 2 - c_z) / 130, 1);
	wide = 26 + 16 * k;             // the cone's width where a ceiling cuts it, and what is left of its light there
	fade = 0.16 * (1 - k);
	traceline(c, c - '0 0 64', MOVE_NOMONSTERS, world);
	base = trace_endpos + '0 0 0.6';
	sh = Battle_BeamShader();
	col = '1 0.92 0.72';
	for (k = 0; k < 12; k += 1)
	{
		a0 = k * 0.523599; a1 = a0 + 0.523599;
		t0 = top + [cos(a0), sin(a0), 0] * wide; t1 = top + [cos(a1), sin(a1), 0] * wide;
		b0 = base + [cos(a0), sin(a0), 0] * 9; b1 = base + [cos(a1), sin(a1), 0] * 9;
		for (w = 0; w < 2; w += 1)
		{
			R_BeginPolygon(sh, DRAWFLAG_TWOSIDED);
			if (w) { R_PolygonVertex(t0, '0 0 0', col, fade); R_PolygonVertex(t1, '0 0 0', col, fade); R_PolygonVertex(b1, '0 0 0', col, 0.17); R_PolygonVertex(b0, '0 0 0', col, 0.17); }
			else { R_PolygonVertex(b0, '0 0 0', col, 0.17); R_PolygonVertex(b1, '0 0 0', col, 0.17); R_PolygonVertex(t1, '0 0 0', col, fade); R_PolygonVertex(t0, '0 0 0', col, fade); }
			R_EndPolygon();
		}
	}
	for (w = 0; w < 2; w += 1)
	{	// the lamp's spot: a fan from its bright middle
		R_BeginPolygon(sh, DRAWFLAG_TWOSIDED);
		R_PolygonVertex(base, '0 0 0', col, 0.6);
		for (k = 0; k <= 16; k += 1)
		{
			a0 = (w ? 16 - k : k) * 0.392699;
			R_PolygonVertex(base + [cos(a0), sin(a0), 0] * 22, '0 0 0', col, 0);
		}
		R_EndPolygon();
	}
	dynamiclight_add(base + '0 0 10', 150, col * 1.2, 0, "", PFLAGS_NOSHADOW);
};

// A stick to pick up: floating, bobbing and turning slowly over its spot (Lex), lying a little tilted.
void(entity s) Battle_DrawStickP =
{
	local float t, yaw, half;
	local vector c, dir;
	t = time - s.btl_brx + s.origin_x * 0.013;
	c = s.origin + [0, 0, 3.5 * sin(t * 2.4)];
	yaw = t * 0.75;
	dir = normalize([cos(yaw), sin(yaw), 0.22]);
	half = (Stick_Length(FS_WEAPON_STICK) - STICK_HAND + 8) * 0.5;
	Stick_Draw(FS_WEAPON_STICK, c - dir * (half - 8), dir, 1, 1);
	Battle_Spotlight(s.origin);
};

// Every ball in the world, and the one in your off hand. Before renderscene: the polygons queue
// into the scene, depth-tested.
// Lex 23 Dec: your left hand holds a ball in first person (a ball shown, or the toss that just left it); else on the bat.
float() Battle_HandBall =
{
	local float n, k;
	n = player_localnum;
	if (!btl_on || Spec_Active() || hud_external_view || !Battle_TeamOf(n) || Battle_OutOf(n) || Battle_DizzyLeft(n) > 0) return FALSE;
	if (!cvar("cl_viewweapon") || !Stick_IsWeapon(getstatf(STAT_ACTIVEWEAPON)) || getstatf(STAT_ACTIVEWEAPON) == FS_WEAPON_ADMINSTICK) return FALSE;
	if (Battle_BallsShown() >= 1) return TRUE;
	k = Battle_HandAge(n + 1);              // the last one's toss: back to the bat from the hip
	return (k >= 0 && k < 0.4);
};

// The first-person ball hand (cl_weapon.qc WP_Stick draws it): btl_hc its middle, btl_hfw along the fingers, btl_hh to the
// wrist. At the lower left, up as a toss leaves it, down off the screen to the hip and back with the next ball. Smoothed
// over a toss that starts before the last one's hand is home.
vector btl_hview;
float btl_hviewat;
void(float left) Battle_HandPose =
{
	local float k, t, dt;
	local vector p, f, r, u;
	k = Battle_HandWay(player_localnum + 1);
	p = '18 -9.5 -10.6';
	if (k > 0) p += ('19.5 -7.5 -4.4' - p) * k;
	else p += ('11 -12 -27' - p) * -k;
	t = Battle_PickAge(player_localnum + 1);
	if (t >= BTL_PICK_DOWN)
	{	// a scoop: from under the middle of the screen out to the left, a little over where it is held, and settled
		t = (t - BTL_PICK_DOWN) / (BTL_PICK_TIME - BTL_PICK_DOWN);
		k = 1 - (1 - t) * (1 - t);
		p = '13 -2 -22' * ((1 - k) * (1 - k)) + '23 -17 -15' * (2 * k * (1 - k)) + '18 -9.5 -10.6' * (k * k)
		    + [0, 0, 3 * sin(3.141593 * bound(0, (t - 0.3) / 0.7, 1))];
	}
	else if (t >= 0) p = '18 -9.5 -10.6' + '-5 7.5 -11.4' * -k;
	dt = cltime - btl_hviewat;
	btl_hviewat = cltime;
	if (dt < 0 || dt > 0.25 || cvar("battle_test_hand")) btl_hview = p;
	else btl_hview += (p - btl_hview) * (1 - pow(2.7182818, -dt * 32));
	p = btl_hview + [wp_hsway_x, wp_hsway_y, -wp_hsway_z];
	makevectors(getproperty(VF_ANGLES));
	f = v_forward; r = left ? -v_right : v_right; u = v_up;     // P2652: the bat is in the left hand
	btl_hc = getproperty(VF_ORIGIN) + f * p_x + r * p_y + u * p_z;
	btl_hfw = normalize(r + f * 0.3);
	btl_hh = normalize(-u - r * 0.25 - f * 0.45);
};
// On the palm, not in it (Lex 23 Dec): a ball's radius and a fist's over the fist's middle.
vector() Battle_PalmBall =
{
	local vector u;
	makevectors(getproperty(VF_ANGLES));
	u = v_up;
	return btl_hc + u * (qp_ragman ? 2.7 : 2.3) + v_forward * 0.5;
};
// A toss: out of the hand that threw it (yours in first person, a body's palm otherwise) onto its path. No glow (Lex
// 23 Dec) until it is hit, let go, or has fallen past the bat.
void(vector at, float slot1, float age) Battle_DrawToss =
{
	local float k, mine;
	local vector from;
	from = at;
	k = Battle_Ease(age / BTL_HAND_LEAVE);
	mine = (slot1 == player_localnum + 1 && !hud_external_view && !Spec_Active());
	if (k < 1)
	{
		if (mine && wp_lhand > 0.5 && btl_hviewat == cltime) from = Battle_PalmBall();
		else if (!mine && btl_handwt[slot1] == cltime) from = btl_handw[slot1];
		else k = 1;
	}
	if (k < 1) at = from + (at - from) * k;
	from = Battle_Toss(age);
	Battle_DrawBall(at, mine ? 1.25 + 1.35 * k : 2.6, age * 900, 1, mine && k < 0.5, from_z < BTL_SWEET - BTL_WINDOW && age > 0.3);
};

void() Battle_Draw3D =
{
	local entity b;
	local vector o;
	local float spin, bsd;
	if (!btl_on) return;
	Bomb_Draw3D();
	btl_eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	btl_eyef = v_forward; btl_eyer = v_right; btl_eyeu = v_up;
	spin = Battle_PickWait();
	for (b = find(world, classname, "btl_stickp"); b; b = find(b, classname, "btl_stickp"))
		if (!b.btl_lpick || time - b.btl_lpick >= spin) Battle_DrawStickP(b);     // P2538
	for (b = find(world, classname, "btl_ball"); b; b = find(b, classname, "btl_ball"))
	{
		if (!b.btl_bst) continue;
		if (b.btl_phide) if (time - b.btl_phide < 1.5) continue;     // P2563: the ball you hit is drawn from your swing (btl_pw)
		if (b.btl_bst == 3)
		{	// P2537: at rest (yours shown picked up: hidden until the server says)
			if (!b.btl_lpick || time - b.btl_lpick >= spin) Battle_DrawRestBall(b, b.origin + b.btl_berr * pow(0.5, (time - b.btl_berrat) / 0.1));
			continue;
		}
		if (b.btl_bown == player_localnum + 1) if (b.btl_bst == 1 || (b.btl_bst == 2 && btl_pw)) if (btl_ltoss || btl_pw || btl_ld) continue;   // P2498: yours is drawn from your clicks
		spin = (b.btl_bst == 3) ? 0 : (time - b.btl_brx + b.btl_bage) * 900;
		o = Battle_BallPos(b);
		if (b.btl_bst == 1) Battle_DrawToss(o, b.btl_bown, time - b.btl_brx + b.btl_bage);
		else Battle_DrawBall(o, 2.6, spin, 1, FALSE, TRUE);
		if (b.btl_bst == 2) Battle_DrawTrail(o, b.btl_bvel - '0 0 640' * (bound(0, time - b.btl_brx, 0.25) + b.btl_blead));   // P2524
		if (b.btl_bst == 2) if (b.btl_bfire > 0) Battle_DrawFire(o, b.btl_bvel - '0 0 640' * (bound(0, time - b.btl_brx, 0.25) + b.btl_blead), b.btl_bfire);     // P2563
		if (b.btl_bst == 2) if (b.btl_blead > 0) if (b.btl_bown == player_localnum + 1)
		{	// P2553: your whacked ball, drawn a round trip ahead: its bounces as drawn
			bsd = bound(0, time - b.btl_brx, 0.25) + b.btl_blead;
			Battle_BallBounces(b.origin, b.btl_bvel, b.btl_bsndt, bsd);
			b.btl_bsndt = bsd;
		}
	}
	Battle_LocalTossStep();
	if (btl_ltoss) Battle_DrawToss(Battle_LocalToss(time - btl_ltoss), player_localnum + 1, time - btl_ltoss);
	if (btl_ld) Battle_DrawBall(Battle_LdPos(), 2.6, (time - btl_ldat) * 900, 1, FALSE, TRUE);
	if (btl_pw) { o = Battle_PwPos(); Battle_DrawBall(o, 2.6, (time - btl_pwat) * 900, 1, FALSE, TRUE); Battle_DrawTrail(o, btl_pwvel - '0 0 640' * (time - btl_pwat)); }
	if (btl_pw) if (btl_pwfire > 0) Battle_DrawFire(Battle_PwPos(), btl_pwvel - '0 0 640' * (time - btl_pwat), btl_pwfire);     // P2563
	if (btl_pw) { Battle_BallBounces(btl_pwfrom, btl_pwvel, btl_pwsndt, time - btl_pwat); btl_pwsndt = time - btl_pwat; }     // P2553: your shown whack's
	if (!Battle_HandBall() || Battle_BallsShown() < 1 || !Battle_HandHas(player_localnum + 1) || wp_lhand < 0.5) return;
	Battle_DrawBall(Battle_PalmBall(), 1.25, 0, 1, TRUE, FALSE);
};

// ---- dizzy bodies -----------------------------------------------------------------------------------
float(entity e) Battle_BodyHidden = { if (!btl_on) return FALSE; return (Battle_OutOf(e.pb_slot - 1) || !Battle_TeamOf(e.pb_slot - 1)); };     // P2526: spectators too

// The seat eases in once a dizzy body is on the floor and out as it stands.
float(entity e, float slot0, float grounded) Battle_SitBlend =
{
	local float want;
	if (!btl_on) return 0;
	want = (grounded && Battle_DizzyLeft(slot0) > 0.15) ? 1 : 0;
	e.btl_sit = bound(0, e.btl_sit + bound(-frametime * 3.3, want - e.btl_sit, frametime * 2.6), 1);
	return e.btl_sit;
};

// RM_LivePose (cl_stride.qc), after the base build: cross-legged on the floor, hands on the knees,
// the head rolling. Model space: +x forward, +y left, the floor at z -24.
void(entity e, float skel, vector hip) Battle_SitPose =
{
	local float s, t, side;
	local vector goal, pole;
	s = RM_Ease(e.btl_sit);
	t = cltime + e.pb_slot * 1.37;
	hip_z -= 25 * s;
	hip_x -= 2 * s;
	skel_set_bone(skel, qp_hip, hip, '1 0 0', '0 -1 0', '0 0 1');
	for (side = 1; side >= -1; side -= 2)
	{
		goal = [0, 5 * side, -20] * (1 - s) + [10 + ((side < 0) ? 2 : 0), -4.5 * side, -22.5] * s;
		pole = normalize([1 - 0.75 * s, side * s, 0.4 * s]);
		RM_Limb(skel, qp_hip + ((side > 0) ? 1 : 4), qp_hip, 13.5, goal, pole);
	}
	makevectors([12 * s, 0, 0]);
	skel_postmul_bone(skel, qp_spine, '0 0 0');
	makevectors([(8 + 7 * sin(t * 1.3)) * s, 12 * sin(t * 0.8) * s, 16 * sin(t * 1.9) * s]);
	skel_postmul_bone(skel, rm_neck, '0 0 0');
	if (s > 0.4)
	for (side = 1; side >= -1; side -= 2)
		RM_Limb(skel, rm_arm + ((side > 0) ? 0 : 3), qp_chest, 11, [7, 11 * side, -12], [-0.4, side * 0.8, -0.5]);
};

// A spiral spun about c in the rt/up plane, on a white disc.
void(vector c, vector fw, vector rt, vector up, float r, float ang) Battle_DrawSwirl =
{
	local float k, a0, a1, r0, r1;
	local vector d0, d1, p0, p1;
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	for (k = 0; k < 10; k += 1)
		R_PolygonVertex(c + (rt * cos(k * 0.6283) + up * sin(k * 0.6283)) * r, '0 0 0', '1 1 1', 1);
	R_EndPolygon();
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	for (k = 9; k >= 0; k -= 1)
		R_PolygonVertex(c + (rt * cos(k * 0.6283) + up * sin(k * 0.6283)) * r, '0 0 0', '1 1 1', 1);
	R_EndPolygon();
	c = c + fw * 0.05;
	for (k = 0; k < 16; k += 1)
	{
		a0 = ang + k * 0.62; a1 = a0 + 0.62;
		r0 = r * 0.9 * k / 16; r1 = r * 0.9 * (k + 1) / 16;
		d0 = rt * cos(a0) + up * sin(a0);
		d1 = rt * cos(a1) + up * sin(a1);
		p0 = c + d0 * r0; p1 = c + d1 * r1;
		R_BeginPolygon("", DRAWFLAG_TWOSIDED);
		R_PolygonVertex(p0 - d0 * (r * 0.09), '0 0 0', '0.3 0.05 0.4', 1);
		R_PolygonVertex(p0 + d0 * (r * 0.09), '0 0 0', '0.3 0.05 0.4', 1);
		R_PolygonVertex(p1 + d1 * (r * 0.09), '0 0 0', '0.3 0.05 0.4', 1);
		R_PolygonVertex(p1 - d1 * (r * 0.09), '0 0 0', '0.3 0.05 0.4', 1);
		R_EndPolygon();
		R_BeginPolygon("", DRAWFLAG_TWOSIDED);
		R_PolygonVertex(p1 - d1 * (r * 0.09), '0 0 0', '0.3 0.05 0.4', 1);
		R_PolygonVertex(p1 + d1 * (r * 0.09), '0 0 0', '0.3 0.05 0.4', 1);
		R_PolygonVertex(p0 + d0 * (r * 0.09), '0 0 0', '0.3 0.05 0.4', 1);
		R_PolygonVertex(p0 - d0 * (r * 0.09), '0 0 0', '0.3 0.05 0.4', 1);
		R_EndPolygon();
	}
};

void(vector p, vector fw, vector up, float flap, vector col) Battle_DrawBird =
{
	local vector rt, wl, wr;
	rt = normalize(crossproduct(fw, up));
	fw *= 1.8; rt *= 1.8; up *= 1.8;            // a sparrow beside a 62-unit robot
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);         // body
	R_PolygonVertex(p + fw * 1.5, '0 0 0', col, 1);
	R_PolygonVertex(p + rt * 0.55 + up * 0.25, '0 0 0', col * 0.85, 1);
	R_PolygonVertex(p - fw * 1.3, '0 0 0', col * 0.7, 1);
	R_PolygonVertex(p - rt * 0.55 + up * 0.25, '0 0 0', col * 0.85, 1);
	R_EndPolygon();
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(p - rt * 0.55 + up * 0.25, '0 0 0', col * 0.85, 1);
	R_PolygonVertex(p - fw * 1.3, '0 0 0', col * 0.7, 1);
	R_PolygonVertex(p + rt * 0.55 + up * 0.25, '0 0 0', col * 0.85, 1);
	R_PolygonVertex(p + fw * 1.5, '0 0 0', col, 1);
	R_EndPolygon();
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);         // beak
	R_PolygonVertex(p + fw * 1.4 + up * 0.15, '0 0 0', '1 0.55 0.1', 1);
	R_PolygonVertex(p + fw * 2.2, '0 0 0', '1 0.55 0.1', 1);
	R_PolygonVertex(p + fw * 1.4 - up * 0.15, '0 0 0', '1 0.55 0.1', 1);
	R_EndPolygon();
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(p + fw * 1.4 - up * 0.15, '0 0 0', '1 0.55 0.1', 1);
	R_PolygonVertex(p + fw * 2.2, '0 0 0', '1 0.55 0.1', 1);
	R_PolygonVertex(p + fw * 1.4 + up * 0.15, '0 0 0', '1 0.55 0.1', 1);
	R_EndPolygon();
	wl = p + rt * 2.3 + up * (flap * 1.7);
	wr = p - rt * 2.3 + up * (flap * 1.7);
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(p + fw * 0.6, '0 0 0', col, 1);
	R_PolygonVertex(wl + fw * 0.2, '0 0 0', col * 1.1, 1);
	R_PolygonVertex(wl - fw * 0.7, '0 0 0', col * 0.9, 1);
	R_PolygonVertex(p - fw * 0.5, '0 0 0', col, 1);
	R_EndPolygon();
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(p - fw * 0.5, '0 0 0', col, 1);
	R_PolygonVertex(wl - fw * 0.7, '0 0 0', col * 0.9, 1);
	R_PolygonVertex(wl + fw * 0.2, '0 0 0', col * 1.1, 1);
	R_PolygonVertex(p + fw * 0.6, '0 0 0', col, 1);
	R_EndPolygon();
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(p + fw * 0.6, '0 0 0', col, 1);
	R_PolygonVertex(wr + fw * 0.2, '0 0 0', col * 1.1, 1);
	R_PolygonVertex(wr - fw * 0.7, '0 0 0', col * 0.9, 1);
	R_PolygonVertex(p - fw * 0.5, '0 0 0', col, 1);
	R_EndPolygon();
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(p - fw * 0.5, '0 0 0', col, 1);
	R_PolygonVertex(wr - fw * 0.7, '0 0 0', col * 0.9, 1);
	R_PolygonVertex(wr + fw * 0.2, '0 0 0', col * 1.1, 1);
	R_PolygonVertex(p + fw * 0.6, '0 0 0', col, 1);
	R_EndPolygon();
};

// Body_Predraw, after the pose: a dizzy body's eyes and birds; the ball in a robot's off hand.
void(entity e, float slot0) Battle_BodyFx =
{
	local float i, th, dz;
	local vector h, fw, up, rt, p, tang, col;
	if (!btl_on) return;
	dz = Battle_DizzyLeft(slot0);
	if (dz > 0 && QP_HeadFrame(e))
	{
		h = qp_headpos; fw = qp_headfwd; up = qp_headup;
		rt = normalize(crossproduct(fw, up));
		if (qp_ragman) p = h + fw * 6.7 + up * 0.4;
		else p = h + fw * 4.2 + up * 1.4;
		Battle_DrawSwirl(p + rt * 2.1, fw, rt, up, 1.45, cltime * 11);
		Battle_DrawSwirl(p - rt * 2.1, fw, rt, up, 1.45, -cltime * 11);
		for (i = 0; i < 3; i += 1)
		{
			th = cltime * 3.6 + i * 2.0944;
			p = h + up * (11 + 1.2 * sin(cltime * 6 + i)) + (rt * cos(th) + fw * sin(th)) * 10;
			tang = normalize(rt * -sin(th) + fw * cos(th));
			col = (i == 0) ? '1 0.86 0.2' : ((i == 1) ? '0.4 0.75 1' : '1 0.55 0.7');
			Battle_DrawBird(p, tang, up, sin(cltime * 22 + i * 1.7), col);
		}
	}
	if (!qp_ragman || !e.skeletonindex || dz > 0) return;
	p = QP_Tag(e, rm_arm + 2) + [0, 0, 5.2 * e.scale];       // on the palm: the fist's half height and the ball's
	btl_handw[slot0 + 1] = p;
	btl_handwt[slot0 + 1] = cltime;
	if (Battle_BallsOf(slot0) >= 1) if (Battle_HandHas(slot0 + 1)) Battle_DrawBall(p, 2.6, 0, 1, FALSE, FALSE);
};

// P2533 (Lex): the circling birds twerp for the dizzy's 3 s (tools/battle_sounds.py), placed on each dizzy body, yours
// unplaced; cut if the dizzy ends early (a knockout, the round). Silent on an install without the wav.
// Lex 23 Dec: a first-person spectator gets the watched player's dizzy camera and birds as their own; -1: none.
float() Battle_Watched = { return (Spec_Active() && spc_mode == SPM_FIRST && spc_stat > 0) ? spc_stat - 1 : -1; };

void() Battle_Birds =
{
	local float s, dz, t, audible, left;
	local entity e, b;
	audible = (btl_on && btl_birdsnd != "");
	if (!audible && !btl_birdlive) return;
	btl_birdlive = FALSE;
	for (s = 0; s < QP_NET_SLOTS; s += 1)
	{
		dz = 0;
		if (audible) if (!Battle_OutOf(s))
		{
			left = Battle_DizzyLeft(s);
			if (left > 0) dz = time + left;
		}
		e = btl_birdent[s];
		if (dz > time && btl_birdend[s] > time && fabs(dz - btl_birdend[s]) < 0.75) btl_birdend[s] = dz;     // P2539: *bdz after the early word
		if (dz > time && dz != btl_birdend[s])
		{
			if (!e) { e = spawn(); btl_birdent[s] = e; }
			btl_birdend[s] = dz;
			t = max(0, BTL_DIZZY_GUESS - (dz - time) - 0.05);       // P2539: started late, ends with it
			if (s == player_localnum || s == Battle_Watched()) sound(e, CHAN_VOICE, btl_birdsnd, 0.55, ATTN_NONE, 100, SOUNDFLAG_NOSPACIALISE, t);
			else
			{
				b = Body_Find(s);
				if (b) setorigin(e, b.origin + '0 0 12');
				sound(e, CHAN_VOICE, btl_birdsnd, 0.85, ATTN_NORM, 100, SOUNDFLAG_FOLLOW, t);
			}
			if (cvar("developer") >= 2) print(sprintf("battle: birds on slot %g for %.1f s at %v\n", s, dz - time, e.origin));
		}
		if (!btl_birdend[s]) continue;
		if (fabs(dz - btl_birdend[s]) > 0.01 && time < btl_birdend[s] - 0.25)
		{
			stopsound(e, CHAN_VOICE);
			btl_birdend[s] = 0;
			if (cvar("developer") >= 2) print(sprintf("battle: birds cut on slot %g\n", s));
			continue;
		}
		if (time > btl_birdend[s] + 0.5) { btl_birdend[s] = 0; continue; }
		btl_birdlive = TRUE;
		if (s != player_localnum) { b = Body_Find(s); if (b) setorigin(e, b.origin + '0 0 12'); }
	}
};

// ---- the frame ----------------------------------------------------------------------------------------
// Lex 23 Dec: Battle/Bomb Surf has its own HUD profile: map info, chat and the crosshair; the run helpers off.
// What you turn on there stays on there (hud_btl_*), and your surf HUD (hud_surf_*) comes back when you leave.
// hud_profile says which set the hud_* toggles hold, so a quit mid-battle restores on the next surf server.
#define BTL_HUDN 19
string(float i) Battle_HudCvar =
{
	if (i < 6) return (i == 0) ? "timer" : (i == 1 ? "splits" : (i == 2 ? "seq" : (i == 3 ? "strafe" : (i == 4 ? "trainer" : "board"))));
	if (i < 12) return (i == 6) ? "boarding" : (i == 7 ? "speed" : (i == 8 ? "banner" : (i == 9 ? "linegraph" : (i == 10 ? "compare" : "mouse"))));
	return (i == 12) ? "players" : (i == 13 ? "keys" : (i == 14 ? "debug" : (i == 15 ? "specby" : (i == 16 ? "keyhint" : (i == 17 ? "net" : "results")))));
};
void() Battle_HudProfile =
{
	local float i;
	local string want, c, keep, put;
	want = btl_on ? "battle" : "surf";
	if (!strcmp(cvar_string("hud_profile"), want)) return;
	for (i = 0; i < BTL_HUDN; i += 1)
	{
		c = strcat("hud_", Battle_HudCvar(i));
		if (!cvar_type(c)) continue;
		keep = strcat(btl_on ? "hud_surf_" : "hud_btl_", Battle_HudCvar(i));     // where the set we leave goes
		put = strcat(btl_on ? "hud_btl_" : "hud_surf_", Battle_HudCvar(i));      // the set we take
		if (!cvar_type(keep)) registercvar(keep, "", CVAR_ARCHIVE);
		if (!cvar_type(put)) registercvar(put, btl_on ? "0" : "", CVAR_ARCHIVE);
		cvar_set(keep, cvar_string(c));
		if (strlen(cvar_string(put))) cvar_set(c, cvar_string(put));
	}
	cvar_set("hud_profile", want);
	if (cvar("developer") >= 2) print(sprintf("battle: HUD profile %s\n", want));
};

void() Battle_Frame =
{
	local entity b;
	local float i, n;
	Battle_Read();
	Battle_HudProfile();
	Battle_Birds();
	if (!btl_capsent)
	{	// the server sends battle events only to a reader that says so
		btl_capsent = TRUE;
		if (checkbuiltin(setlocaluserinfo)) setlocaluserinfo(0, "_battle", "1");
		else localcmd("setinfo _battle 1\n");
	}
	btl_insets = '0 0 0';
	if (!btl_on) { btl_pick = FALSE; return; }
	Battle_Cache();
	Battle_PickFrame();             // P2537
	for (i = 0; i <= QP_NET_SLOTS; i += 1) { btl_tossup[i] = FALSE; btl_tossage[i] = -1; }
	for (b = find(world, classname, "btl_ball"); b; b = find(b, classname, "btl_ball"))
		if (b.btl_bst == 1 && b.btl_bown > 0 && b.btl_bown <= QP_NET_SLOTS) { btl_tossup[b.btl_bown] = TRUE; btl_tossage[b.btl_bown] = time - b.btl_brx + b.btl_bage; }
	if (btl_ltoss) btl_tossage[player_localnum + 1] = time - btl_ltoss;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
		if (btl_tossage[i] >= 0) if (fabs(time - btl_tossage[i] - btl_handat[i]) > 0.25) btl_handat[i] = time - btl_tossage[i];
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		n = (i == player_localnum + 1) ? Battle_BallsShown() : Battle_BallsOf(i - 1);
		if (n > btl_pickn[i]) { btl_pickat[i] = cltime; btl_pickhad[i] = btl_pickn[i]; }
		btl_pickn[i] = n;
	}
	if (btl_ltoss || btl_ld) btl_tossup[player_localnum + 1] = TRUE;     // P2498: yours, from your click (P2513: or let go, the server's not yet)
	i = Battle_TeamOf(player_localnum);
	if (!i && !btl_pick && !btl_pickshut) { btl_pick = TRUE; btl_pickteam = 0; }
	if (btl_pick && i != btl_pickteam) btl_pick = FALSE;       // joined or switched: done
	Bomb_Frame();
	if (btl_state == BTL_FREEZE)
	{	// the countdown's beat, here so a held TAB or a hidden HUD keeps it
		i = min(ceil(btl_until - time), max(1, ceil(btl_freezetime)));
		if (i > 0 && i != btl_lastdigit) { btl_lastdigit = i; localsound("ftesurf/board_bong.wav"); }
	}
};

// The camera shakes and rolls while you are dizzy. After every other camera pass.
float btl_shakeat;
void() Battle_View =
{
	local float k, t, s, i;
	local vector ang;
	if (!btl_on) return;
	t = cltime;
	ang = getproperty(VF_ANGLES);
	s = (btl_bomb && bomb_boomat) ? max(0, 1 - (time - bomb_boomat) / 0.45) * max(0, 1 - vlen(bomb_boompos - getproperty(VF_ORIGIN)) / 900) : 0;
	if (s > 0)
	{	// P2486: a blast nearby shakes the camera
		ang_x += 3 * s * sin(t * 53);
		ang_z += 4 * s * sin(t * 41);
		setproperty(VF_ANGLES, ang);
	}
	i = player_localnum;
	if (Spec_Active()) { i = Battle_Watched(); if (i < 0) { btl_shakeat = 0; return; } }
	k = min(1, Battle_DizzyLeft(i));
	if (k <= 0) { btl_shakeat = 0; return; }
	if (!btl_shakeat) { btl_shakeat = time; if (cvar("developer") >= 2) print(sprintf("battle: dizzy camera for slot %g\n", i)); }
	k *= min(1, (time - btl_shakeat) / 0.25);      // P2539: in over a quarter second, not 10 degrees of roll at once
	ang_x += 4 * k * sin(t * 1.7);
	ang_y += 5 * k * sin(t * 1.1);
	ang_z += 10 * k * sin(t * 2.3);
	setproperty(VF_ANGLES, ang);
};

float(float wantslot1) Battle_KOScene =
{
	local float i;
	local entity e;
	for (i = 0; i < QP_REMOTE_MAX; i += 1)
	{
		e = qp_remote[i];
		if (e) if (e.qr_slot == wantslot1) if (e.qr_pose) return i + 1;
	}
	return 0;
};

// ---- the final replay (P2514, Lex: "a second before" the knockout, a smooth corner camera) -------------
// While a round is live, 30 times a second: the nearest bodies this screen drew (their skeletons copied into
// objects made once and reused), the balls it drew and the bomb. Keep writing through the final launch:
// the inset reads BTL_REPLAY seconds behind, so the camera and body see the same flight from impact.
#define BTL_REPLAY 1.1
float btl_rft[BTL_RF];                  // each frame's cltime (0: none)
float btl_rfi, btl_rfnext, btl_ragtime;
float btl_rbrag[BTL_RF * BTL_RFB];
vector btl_rbhip[BTL_RF * BTL_RFB];
float btl_rbslot[BTL_RF * BTL_RFB];     // slot + 1 (0: none)
float btl_rbskel[BTL_RF * BTL_RFB], btl_rbmi[BTL_RF * BTL_RFB], btl_rbheld[BTL_RF * BTL_RFB];
float btl_rbscale[BTL_RF * BTL_RFB], btl_rbcmap[BTL_RF * BTL_RFB], btl_rbskin[BTL_RF * BTL_RFB];
vector btl_rborg[BTL_RF * BTL_RFB], btl_rbang[BTL_RF * BTL_RFB], btl_rbgrip[BTL_RF * BTL_RFB], btl_rbshaft[BTL_RF * BTL_RFB];
vector btl_rlpos[BTL_RF * BTL_RFL];
float btl_rln[BTL_RF];
vector btl_rbomb[BTL_RF], btl_rbombfw[BTL_RF], btl_rbombink[BTL_RF];
float btl_rbombon[BTL_RF];
entity btl_rpx[BTL_RFB];                // the replay's stand-in bodies

void() Battle_RecReset =
{
	local float i;
	for (i = 0; i < BTL_RF; i += 1) btl_rft[i] = 0;
	btl_rfnext = btl_ragtime = 0;
};

void(float k, float n, entity e, float slot1, float rag) Battle_RecBody =
{
	local float x;
	x = k * BTL_RFB + n;
	// A simulated doll has absolute bones. skel_copybones cannot copy those into a relative pose.
	if (btl_rbskel[x] && (btl_rbmi[x] != e.modelindex || btl_rbrag[x] != rag)) { skel_delete(btl_rbskel[x]); btl_rbskel[x] = 0; }
	if (!btl_rbskel[x]) btl_rbskel[x] = skel_create(e.modelindex, rag);
	if (!btl_rbskel[x]) return;
	skel_copybones(btl_rbskel[x], e.skeletonindex, 0, 0);
	btl_rbslot[x] = slot1;
	btl_rbmi[x] = e.modelindex;
	btl_rbrag[x] = rag;
	if (rag)
	{
		btl_rbhip[x] = QP_Tag(e, qp_hip);
		btl_ragtime = cltime;
	}
	btl_rborg[x] = e.origin; btl_rbang[x] = e.angles; btl_rbscale[x] = e.scale;
	btl_rbcmap[x] = e.colormap; btl_rbskin[x] = e.skin;
	btl_rbheld[x] = e.rm_held; btl_rbgrip[x] = e.rm_grip; btl_rbshaft[x] = e.rm_shaft;
};

// After the main view's renderscene (its bodies posed this frame).
void() Battle_RecFrame =
{
	local float k, n, i, d, bd, best, x, picked;
	local entity e, doll;
	local vector eye;
	if (!btl_on || !qp_ragman || !rm_articulated) return;
	doll = world;
	if (btl_evstate == BTL_END)
	{
		btl_cballn = 0;
		if (!btl_kov || !cvar("hud_battle_inset")) return;
		if (btl_ragtime && cltime < btl_rfnext) return;
		i = Battle_KOScene(btl_kov);
		if (!i) return;     // once the scene retires keep its last pose, not an empty frame
		doll = qp_remote[i - 1];
		if (!doll.qr_batted || doll.modelindex != qp_mi || !doll.skeletonindex) return;
	}
	else if (btl_state != BTL_LIVE) { btl_cballn = 0; return; }
	else if (cltime < btl_rfnext) return;
	btl_rfnext = cltime + 1 / 30 - 0.002;
	k = btl_rfi;
	btl_rfi = (btl_rfi + 1) % BTL_RF;
	btl_rft[k] = cltime;
	for (n = 0; n < BTL_RFB; n += 1) btl_rbslot[k * BTL_RFB + n] = 0;
	n = 0;
	if (doll)
	{
		Battle_RecBody(k, n, doll, btl_kov, TRUE);
		n += 1;
	}
	if (qp_self) if (qp_self.skeletonindex) if (qp_self.modelindex == qp_mi) if (!Battle_OutOf(player_localnum))
	if (!doll || btl_kov != player_localnum + 1)
	{	// yours: posed every frame, drawn or not
		Battle_RecBody(k, n, qp_self, player_localnum + 1, FALSE);
		n += 1;
	}
	eye = getproperty(VF_ORIGIN);
	while (n < BTL_RFB)
	{	// the nearest not yet taken
		best = -1; bd = 999999;
		for (i = 0; i < QP_NET_SLOTS; i += 1)
		{
			if (i == player_localnum) continue;
			e = Body_Find(i);
			if (!e || e.btl_drawn != cltime || !e.skeletonindex || e.modelindex != qp_mi) continue;
			picked = FALSE;
			for (x = 0; x < n; x += 1) if (btl_rbslot[k * BTL_RFB + x] == i + 1) picked = TRUE;
			if (picked) continue;
			d = vlen(e.origin - eye);
			if (d < bd) { bd = d; best = i; }
		}
		if (best < 0) break;
		Battle_RecBody(k, n, Body_Find(best), best + 1, FALSE);
		n += 1;
	}
	btl_rln[k] = btl_cballn;
	for (i = 0; i < btl_cballn; i += 1) btl_rlpos[k * BTL_RFL + i] = btl_cball[i];
	btl_cballn = 0;
	btl_rbombon[k] = FALSE;
	if (!doll && btl_bomb) if (bomb_cur) if (bomb_cur.bomb_st) if (!Bomb_InView(bomb_cur))
	{
		btl_rbombon[k] = TRUE;
		btl_rbomb[k] = bomb_at; btl_rbombfw[k] = (vlen(bomb_fw) > 0.5) ? bomb_fw : '1 0 0';
		btl_rbombink[k] = Battle_Ink(Bomb_Hunts(bomb_cur));
	}
};

// The recorded frames either side of time t (frame indexes, -1 none); btl_rpf the fraction between them.
float btl_rpa, btl_rpb, btl_rpf;
void(float t) Battle_RecAt =
{
	local float i, ta, tb;
	btl_rpa = btl_rpb = -1; ta = -1; tb = 999999;
	for (i = 0; i < BTL_RF; i += 1)
	{
		if (!btl_rft[i]) continue;
		if (btl_rft[i] <= t && btl_rft[i] > ta) { ta = btl_rft[i]; btl_rpa = i; }
		if (btl_rft[i] > t && btl_rft[i] < tb) { tb = btl_rft[i]; btl_rpb = i; }
	}
	if (btl_rpa < 0) { btl_rpa = btl_rpb; btl_rpb = -1; }
	btl_rpf = (btl_rpa >= 0 && btl_rpb >= 0) ? bound(0, (t - ta) / max(0.001, tb - ta), 1) : 0;
};

float(float a, float b, float f) Battle_LerpYaw = { b = a + anglemod(b - a + 180) - 180; return a + (b - a) * f; };

float(float frame, float slot1) Battle_RecSlot =
{
	local float x;
	if (frame >= 0) for (x = frame * BTL_RFB; x < (frame + 1) * BTL_RFB; x += 1)
		if (btl_rbslot[x] == slot1) return x;
	return -1;
};

// Physics periodically rebases the entity origin. Interpolate the hip instead, translating the
// sampled pose by the same amount. Never blend a standing pose into a rebased physics origin.
vector(float x, float y) Battle_RecMove =
{
	local vector d;
	if (y < 0) return '0 0 0';
	if (btl_rbrag[x] != btl_rbrag[y]) return '0 0 0';
	d = btl_rbrag[x] ? btl_rbhip[y] - btl_rbhip[x] : btl_rborg[y] - btl_rborg[x];
	return vlen(d) < 200 ? d * btl_rpf : '0 0 0';
};

float btl_rpdbg;
void(float t) Battle_RecDraw =
{
	local float j, x, y, i, s;
	local vector o, fw, rt, up, a2;
	local entity p;
	for (j = 0; j < BTL_RFB; j += 1)
	{
		x = btl_rpa * BTL_RFB + j;
		s = btl_rbslot[x];
		if (!s || !btl_rbskel[x]) continue;
		y = Battle_RecSlot(btl_rpb, s);
		if (!btl_rpx[j]) btl_rpx[j] = spawn();
		p = btl_rpx[j];
		if (p.modelindex != btl_rbmi[x]) setmodelindex(p, btl_rbmi[x]);
		p.skeletonindex = btl_rbskel[x];
		p.colormap = btl_rbcmap[x]; p.skin = btl_rbskin[x]; p.scale = btl_rbscale[x];
		Battle_BodyLight(p);
		p.rm_held = btl_rbheld[x]; p.rm_tail = 0; p.alpha = 1; p.renderflags = QP_SWAPCOLORS;
		o = btl_rborg[x] + Battle_RecMove(x, y); p.angles = btl_rbang[x];
		if (btl_rbrag[x]) { setorigin(p, o); addentity(p); continue; }
		p.rm_grip = btl_rbgrip[x]; p.rm_shaft = btl_rbshaft[x];
		if (y >= 0) if (!btl_rbrag[y] && vlen(btl_rborg[y] - btl_rborg[x]) < 200)
		{	// between the two frames: the facing and the bat (the limbs keep frame a's pose)
			a2 = btl_rbang[y];
			p.angles_y = Battle_LerpYaw(p.angles_y, a2_y, btl_rpf);
			p.rm_grip += (btl_rbgrip[y] - p.rm_grip) * btl_rpf;
			p.rm_shaft += (btl_rbshaft[y] - p.rm_shaft) * btl_rpf;
		}
		setorigin(p, o);
		addentity(p);
		RM_ShowProp(p);
		QP_Items(p, s - 1, FALSE);
	}
	if (cvar("developer") >= 2) if (btl_insetfor != btl_rpdbg)
	{
		btl_rpdbg = btl_insetfor;
		for (j = 0; j < BTL_RFB; j += 1) if (btl_rbslot[btl_rpa * BTL_RFB + j])
			print(sprintf("battle: replay body slot %g at %v\n", btl_rbslot[btl_rpa * BTL_RFB + j], btl_rborg[btl_rpa * BTL_RFB + j]));
	}
	for (i = 0; i < btl_rln[btl_rpa]; i += 1) Battle_DrawBall(btl_rlpos[btl_rpa * BTL_RFL + i], 2.6, t * 900, 1, FALSE, TRUE);
	if (btl_rbombon[btl_rpa])
	{
		o = btl_rbomb[btl_rpa];
		if (btl_rpb >= 0) if (btl_rbombon[btl_rpb]) if (vlen(btl_rbomb[btl_rpb] - o) < 400) o += (btl_rbomb[btl_rpb] - o) * btl_rpf;
		fw = btl_rbombfw[btl_rpa];
		rt = crossproduct(fw, '0 0 1');
		rt = (vlen(rt) < 0.01) ? '0 1 0' : normalize(rt);
		up = crossproduct(rt, fw);
		Bomb_Model(o, fw, rt, up, 1, btl_rbombink[btl_rpa], 0, sin(t * 30) * 0.75, TRUE);
	}
};

// The round's last knockout: the approach and launch on one clock, then orbit the final pose.
// A render target at up to 60 Hz (as QP_WarmDraw: restored
// while bound, so the main view's eye smoothing stays) of the bodies and dolls this frame posed and drew (no
// predraw runs); Battle_HudBody draws it.
#pragma warning disable F333        // VF_RT_COVERAGE is not in fteqcc's table (cl_hudcache.qc)
void(vector scr) Battle_Inset =
{
	local vector vmin, vsz, fov, org, ang, piv, cam, p, s, aim, rs, ps, vs;
	local float mind, maxd, persp, dw, dc, ds, t, i, k, w, ss, dt, want, rp, yw, play, victim, attacker;
	local vector approach;
	local entity e;
	Battle_RecFrame();
	if (!btl_on || btl_state != BTL_END || !btl_kov || !cvar("hud_battle_inset") || scr_x < 480) return;
	t = cltime - btl_evat;
	if (btl_evstate != BTL_END || t < 0 || t > btl_endtime) return;
	if (!Milk_Supported() && !checkextension("FTESURF_RENDERTARGETS_3D")) return;
	// As Inv_GlowPass: never inside a screenshot's or a demo capture's own target.
	if (getproperty(VF_RT_COVERAGE) < 0) return;
	if (isdemo()) if (cvar("capturedemowidth")) if (cvar("capturedemoheight")) return;
	w = floor(scr_x * 0.27);
	s = [w, floor(w * 0.64)];       // Lex 23 Dec: the caption bar's height (9/16 + ~8%) given to the picture
	p = [scr_x - w - floor(scr_x * 0.025), floor(scr_y * 0.56 + w * 9 / 16 - s_y)];
	btl_insetp = p;
	btl_insets = s;
	if (btl_insetgen == inv_gen && cltime < btl_insetnext && cltime > btl_insetnext - 1) return;   // the target keeps the last frame
	btl_insetnext = cltime + 1 / 60 - 0.002;
	play = btl_koat - BTL_REPLAY + t;
	Battle_RecAt(play);
	rp = (btl_rpa >= 0 && btl_koat > 0 && (t < BTL_REPLAY || btl_ragtime));
	piv = btl_kopos + '0 0 20';
	victim = attacker = -1;
	if (rp)
	{
		victim = Battle_RecSlot(btl_rpa, btl_kov);
		if (victim >= 0)
		{
			if (btl_rbrag[victim]) piv = btl_rbhip[victim] + '0 0 6';
			else
			{
				piv = btl_rborg[victim] + '0 0 30';
				if (btl_koa && btl_koa != btl_kov) attacker = Battle_RecSlot(btl_rpa, btl_koa);
			}
			piv += Battle_RecMove(victim, Battle_RecSlot(btl_rpb, btl_kov));
		}
	}
	else
	{
		k = Battle_KOScene(btl_kov);
		if (k)
		{
			e = qp_remote[k - 1];
			piv = (e.qpa_tag ? QP_Tag(e, e.qpa_tag) : e.origin) + '0 0 6';
		}
	}
	if (btl_insetfor != btl_evat)
	{	// a new round's inset: the camera starts where it is meant to be
		btl_insetfor = btl_evat;
		btl_insetdist = 0;
		btl_insetpiv = piv;
		btl_insetlast = cltime;
		btl_insetyaw = btl_insetyaw0 = btl_koyaw;
		btl_insetfar = 130;
	}
	dt = bound(0, cltime - btl_insetlast, 0.1);
	btl_insetlast = cltime;
	yw = btl_insetyaw0 + (t - BTL_REPLAY) * 24;
	btl_insetfar = 130;
	if (rp && t < BTL_REPLAY)
	{	// Side on to the hitter and the one they hit, back far enough for both.
		yw = btl_koyaw + t * 8;
		if (attacker >= 0)
		{
			approach = piv - (btl_rborg[attacker] + Battle_RecMove(attacker, Battle_RecSlot(btl_rpb, btl_koa)) + '0 0 30');
			if (vlen(approach) < 400)
			{
				piv -= approach * 0.5;
				yw = vectoyaw(approach) + 90 + t * 8;
				btl_insetfar = bound(110, vlen(approach) + 80, 260);
			}
		}
		btl_insetyaw0 = yw + (BTL_REPLAY - t) * 24;
	}
	// Follow from the victim's side of a ramp or wall. The eased pivot can cut straight through a corner.
	cam = btl_insetpiv + (piv - btl_insetpiv) * (1 - pow(0.5, dt / 0.08));
	tracebox(piv, '-3 -3 -3', '3 3 3', cam, MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_allsolid)
		tracebox(piv + '0 0 12', '-3 -3 -3', '3 3 3', cam, MOVE_NOMONSTERS, world);
	if (!trace_startsolid && !trace_allsolid) btl_insetpiv = trace_endpos;
	btl_insetyaw += (anglemod(yw - btl_insetyaw + 180) - 180) * (1 - pow(0.5, dt / 0.1));
	aim = [25, btl_insetyaw, 0];
	makevectors(aim);
	// An easing boom must never leave this frame's swept room, even for one frame of a fast launch.
	want = min(btl_insetfar * 0.92, QP_CamRoom(btl_insetpiv, -v_forward, btl_insetfar));
	if (!btl_insetdist || want < btl_insetdist) btl_insetdist = want;
	else btl_insetdist += (want - btl_insetdist) * (1 - pow(0.5, dt / 0.25));
	cam = btl_insetpiv - v_forward * btl_insetdist;
	vmin = getproperty(VF_MIN); vsz = getproperty(VF_SIZE); fov = getproperty(VF_FOV);
	org = getproperty(VF_ORIGIN); ang = getproperty(VF_ANGLES);
	mind = getproperty(VF_MINDIST); maxd = getproperty(VF_MAXDIST); persp = getproperty(VF_PERSPECTIVE);
	dw = getproperty(VF_DRAWWORLD); dc = getproperty(VF_DRAWCROSSHAIR); ds = getproperty(VF_DRAWENGINESBAR);
	ps = getproperty(VF_SCREENPSIZE);   // the target in screen pixels, not 2D units: sharp under hud scaling
	vs = getproperty(VF_SCREENVSIZE);
	rs = s;
	if (vs_x > 0 && vs_y > 0) rs = [ceil(s_x * ps_x / vs_x), ceil(s_y * ps_y / vs_y)];
	// P2510 (Lex: MSAA there?): a render target takes no MSAA, so it is drawn this many times bigger and shrunk
	ss = bound(1, floor(cvar("hud_battle_inset_aa")), 2);
	rs = [min(2048, rs_x * ss), min(2048, rs_y * ss)];
	setproperty(VF_RT_COVERAGE, 0);
	setproperty(VF_RT_DESTCOLOUR, "btl/inset", 1, rs);
	clearscene();
	setproperty(VF_MIN, '0 0 0');
	setproperty(VF_SIZE, rs);
	setproperty(VF_AFOV, 70);
	setproperty(VF_ORIGIN, cam);
	setproperty(VF_ANGLES, aim);
	setproperty(VF_DRAWWORLD, 1);
	setproperty(VF_DRAWCROSSHAIR, 0);
	setproperty(VF_DRAWENGINESBAR, 0);
	if (rp) Battle_RecDraw(play);
	btl_insetrp = rp;
	if (!rp)
	{
		for (i = 0; i < QP_NET_SLOTS; i += 1)
		{
			e = Body_Find(i);
			if (e) if (e.btl_drawn == cltime)
			{	// P2510 (Lex: no bat): what Body_Predraw draws with a body too -- its bat, hat and dizzy birds (no
				// aura: its mask pass is the main view's)
				addentity(e);
				RM_ShowProp(e);
				QP_Items(e, e.pb_slot - 1, FALSE);
				Battle_BodyFx(e, e.pb_slot - 1);
			}
		}
		for (i = 0; i < QP_REMOTE_MAX; i += 1)
			if (qp_remote[i]) if (qp_remote[i].qr_pose) addentity(qp_remote[i]);
		RM_LooseDraw();
	}
	renderscene();
	setproperty(VF_RT_COVERAGE, 0);
	setproperty(VF_MIN, vmin); setproperty(VF_SIZE, vsz); setproperty(VF_FOV, fov);
	setproperty(VF_ORIGIN, org); setproperty(VF_ANGLES, ang);
	setproperty(VF_MINDIST, mind); setproperty(VF_MAXDIST, maxd); setproperty(VF_PERSPECTIVE, persp);
	setproperty(VF_DRAWWORLD, dw); setproperty(VF_DRAWCROSSHAIR, dc); setproperty(VF_DRAWENGINESBAR, ds);
	setproperty(VF_RT_DESTCOLOUR, "");
};
#pragma warning enable F333

// ---- the HUD --------------------------------------------------------------------------------------------
float(float t) Battle_Count =
{
	local float i, n;
	n = 0;
	for (i = 0; i < QP_NET_SLOTS; i += 1)
		if (strlen(getplayerkeyvalue(i, "name")) && Battle_TeamOf(i) == t) n += 1;
	return n;
};

// Rounds that still start before the map's change, after this one; -1 with no map clock.
float() Battle_RoundsLeft =
{
	local float left, next, cyc;
	left = MapClock_Left();
	if (left < 0) return -1;
	cyc = max(1, btl_freezetime + btl_roundtime + btl_endtime);
	if (btl_state == BTL_LIVE) next = btl_until + btl_endtime;
	else if (btl_state == BTL_FREEZE) next = btl_until + btl_roundtime + btl_endtime;
	else if (btl_state == BTL_END) next = btl_until;
	else return -1;
	left = time + left - 25 - next;
	return (left < 0) ? 0 : floor(left / cyc) + 1;
};

float() Battle_RoundLeft =
{
	if (btl_state == BTL_LIVE) return max(0, btl_until - time);
	if (btl_state == BTL_FREEZE) return btl_roundtime;
	return 0;
};

float(vector scr) Battle_UiScale;
void(vector pos, float px, float slot) Battle_Avatar;
// P2508 (Lex): CS's top bar -- compact, the clock between the sides' wins, and beside them every player's picture
// (out: dark with a skull, dizzy: a yellow ring).
void(vector scr, float sc) Battle_TopBar =
{
	local float px, big, w, h, x0, y, left, i, t, n, gap, x, cnt, room, a, fit, more, pass;
	local string s;
	local vector col;
	sc = Battle_UiScale(scr);
	Font_Set(ui_font_display);      // P2523: sizes taken in the font they are drawn in (Font_Px snaps to its own)
	px = Font_Px(15 * sc);
	big = Font_Px(22 * sc);
	h = ceil(32 * sc); y = ceil(6 * sc); gap = ceil(3 * sc);
	x0 = floor(scr_x * 0.5);
	left = Battle_RoundLeft();
	if (btl_state == BTL_WAIT) s = "-:--";          // Lex 23 Dec: no warm-up words
	else if (btl_state == BTL_END) s = "ROUND OVER";
	else s = Time_Clock(ceil(left));
	w = max(ceil(78 * sc), ceil(stringwidth(s, TRUE, [px, px]) + px * 1.4));     // the words fit their box
	_sui_round_draw([x0 - w * 0.5, y], [w, h], 6 * sc, '0 0 0', 0.6);
	col = (btl_state == BTL_LIVE && left < 30 && floor(cltime * 2) % 2) ? '1 0.35 0.3' : '1 1 1';
	if (btl_state == BTL_LIVE || btl_state == BTL_FREEZE)
		HUD_TextC([x0, y + (h - big) * 0.5], s, big, col, 1);
	else
		HUD_TextC([x0, y + (h - px) * 0.5], s, px, col, 1);
	// the sides' round wins
	_sui_round_draw([x0 - w * 0.5 - gap - h * 1.15, y], [h * 1.15, h], 6 * sc, Battle_Ink(BTL_RED) * 0.55, 0.9);
	_sui_round_draw([x0 + w * 0.5 + gap, y], [h * 1.15, h], 6 * sc, Battle_Ink(BTL_BLUE) * 0.55, 0.9);
	HUD_TextC([x0 - w * 0.5 - gap - h * 0.575, y + (h - big) * 0.5], ftos(btl_wins1), big, '1 1 1', 1);
	HUD_TextC([x0 + w * 0.5 + gap + h * 0.575, y + (h - big) * 0.5], ftos(btl_wins2), big, '1 1 1', 1);
	Font_Set(ui_font_ui);
	px = Font_Px(13 * sc);
	for (t = BTL_RED; t <= BTL_BLUE; t += 1)
	{
		cnt = 0;
		for (i = 0; i < QP_NET_SLOTS; i += 1) if (Battle_TeamOf(i) == t) if (strlen(getplayerkeyvalue(i, "name"))) cnt += 1;
		if (!cnt) continue;
		// P2551 (peer ea57b0: 64-player Battle overflowed the screen at ~31 a side): the faces shrink to fit the side's
		// room, down to 55%; past that the standing ones come first and a "+N" box ends the row
		room = x0 - w * 0.5 - gap - h * 1.15 - gap - 6 * sc;
		a = floor(bound(h * 0.55, room / cnt - gap, h));
		fit = max(1, floor(room / (a + gap)));
		more = (cnt > fit) ? cnt - (fit - 1) : 0;
		n = 0;
		for (pass = 0; pass < (more ? 2 : 1); pass += 1)
		for (i = 0; i < QP_NET_SLOTS; i += 1)
		{
			if (Battle_TeamOf(i) != t || !strlen(getplayerkeyvalue(i, "name"))) continue;
			if (more) if ((pass == 0) == (Battle_OutOf(i) != 0)) continue;     // standing first
			if (more) if (n >= fit - 1) break;
			if (t == BTL_RED) x = x0 - w * 0.5 - gap - h * 1.15 - (n + 1) * (a + gap);
			else x = x0 + w * 0.5 + gap + h * 1.15 + gap + n * (a + gap);
			Battle_Avatar([x, y + (h - a) * 0.5], a, i);
			n += 1;
		}
		if (more)
		{
			if (t == BTL_RED) x = x0 - w * 0.5 - gap - h * 1.15 - (n + 1) * (a + gap);
			else x = x0 + w * 0.5 + gap + h * 1.15 + gap + n * (a + gap);
			_sui_round_draw([x, y + (h - a) * 0.5], [a, a], 4 * sc, '0 0 0', 0.6);
			HUD_TextC([x + a * 0.5, y + (h - px) * 0.5], sprintf("+%g", cnt - n), px, '1 1 1', 1);
		}
	}
	if (btl_round > 0 && btl_state != BTL_WAIT && btl_state != BTL_FREEZE)
		HUD_TextC([x0, y + h + 3 * sc], sprintf("ROUND %g", btl_round), px * 0.85, '0.85 0.85 0.85', 0.9);
};

void(vector scr, float sc) Battle_Centre =
{
	local float t, s, u, k, big, a, cy;
	local string line, sub;
	local vector c, col;
	Font_Set(ui_font_display);
	big = Font_Px(56 * sc);
	cy = scr_y * 0.3;
	c = [scr_x * 0.5, cy];
	if (btl_state == BTL_FREEZE)
	{
		t = btl_until - time;
		if (t > 0)
		{
			s = min(ceil(t), max(1, ceil(btl_freezetime))); u = bound(0, s - t, 1);
			col = (s >= 3) ? '1 0.45 0.3' : ((s == 2) ? '1 0.72 0.2' : '1 0.95 0.35');
			k = TFx_OutCubic(u / 0.28);
			TFx_Ring(c, big * (0.55 + u * 0.9), 5 * sc, col, 0.55 * (1 - u));
			TFx_Text(c, ftos(s), big * (1.7 - 0.7 * k), col, 1 - max(0, u - 0.75) * 2, big);
			TFx_Text(c + [0, big * 1.15], sprintf("ROUND %g", btl_round), big * 0.45, '1 1 1', 0.9, big * 0.45);
		}
	}
	else if (btl_state == BTL_LIVE && btl_evstate == BTL_LIVE && cltime - btl_evat < 1.1)
	{
		t = cltime - btl_evat;
		a = bound(0, (1.1 - t) / 0.35, 1);
		k = TFx_OutBack(t / 0.25);
		TFx_Ring(c, big * (0.4 + t * 2.4), 8 * sc, '0.45 1 0.55', a * max(0, 0.8 - t * 0.6));
		TFx_Text(c, "GO!", big * (0.5 + 0.7 * k + t * 0.15), '0.55 1 0.6', a, big * 1.2);
	}
	else if (btl_state == BTL_END && btl_evstate == BTL_END)
	{	// the winner, then it fades and the last knockout carries on in the inset
		t = cltime - btl_evat;
		a = bound(0, (3.4 - t) / 0.6, 1) * min(1, t * 6);
		if (a > 0)
		{
			if (btl_evwin) { line = sprintf("%s WINS", (btl_evwin == BTL_RED) ? "RED" : "BLUE"); col = Battle_Ink(btl_evwin); }
			else { line = "DRAW"; col = '0.9 0.9 0.9'; }
			k = TFx_OutBack(t / 0.3);
			TFx_Band(c_x, c_y, scr_x, big * 1.5, col * 0.35, a * 0.7);
			TFx_Text(c, line, big * (0.6 + 0.4 * k), col, a, big);
			sub = sprintf("Red %g  :  %g Blue", btl_wins1, btl_wins2);
			TFx_Text(c + [0, big * 0.95], sub, big * 0.38, '1 1 1', a, big * 0.38);
		}
	}
	Font_Set(ui_font_ui);
};

// Lex 23 Dec: the feed in the top left, CS-style: attacker, the weapon's icon, a dizzy and a fire mark, victim; a size
// smaller. The final knockout's line is lit while the killcam inset plays (it replaced the inset's caption).
void(vector a, vector b, vector c, vector d, vector col, float al) Battle_Poly2 =
{
	R_BeginPolygon("", DRAWFLAG_TWOSIDED, TRUE);
	R_PolygonVertex(a, '0 0 0', col, al); R_PolygonVertex(b, '0 0 0', col, al);
	R_PolygonVertex(c, '0 0 0', col, al); R_PolygonVertex(d, '0 0 0', col, al);
	R_EndPolygon();
};
// A shaft from x0 to x1 at height y, tapering from w0 to w1 tall.
void(float x0, float x1, float y, float w0, float w1, vector col, float a) Battle_Bar2 =
{
	Battle_Poly2([x0, y - w0 * 0.5], [x1, y - w1 * 0.5], [x1, y + w1 * 0.5], [x0, y + w0 * 0.5], col, a);
};
void(vector c, float r, float n, float r2, float rot, vector col, float a) Battle_Star2 =
{
	local float i, t0, t1, tm;
	for (i = 0; i < n; i += 1)
	{
		t0 = rot + i * 6.283185 / n; t1 = t0 + 6.283185 / n; tm = (t0 + t1) * 0.5;
		R_BeginPolygon("", DRAWFLAG_TWOSIDED, TRUE);
		R_PolygonVertex(c, '0 0 0', col, a);
		R_PolygonVertex(c + [cos(t0), sin(t0)] * r2, '0 0 0', col, a);
		R_PolygonVertex(c + [cos(tm), sin(tm)] * r, '0 0 0', col, a);
		R_PolygonVertex(c + [cos(t1), sin(t1)] * r2, '0 0 0', col, a);
		R_EndPolygon();
	}
};
void(vector c, float s, float a) Battle_Skull;
void(vector p, vector sz, vector col, float a, float t) Battle_Frame2 =
{
	drawfill(p, [sz_x, t], col, a, 0); drawfill(p + [0, sz_y - t], [sz_x, t], col, a, 0);
	drawfill(p + [0, t], [t, sz_y - t * 2], col, a, 0); drawfill(p + [sz_x - t, t], [t, sz_y - t * 2], col, a, 0);
};
// The weapon's icon centred on c, s high; returns its width.
float(vector c, float s, float how, float a) Battle_FeedIcon =
{
	local float w, x;
	w = (how == BTL_KO_LANCE) ? s * 3 : ((how == BTL_KO_STICK) ? s * 2.6 : ((how == BTL_KO_BAT) ? s * 2.3 : s));
	x = c_x - w * 0.5;
	if (how == BTL_KO_BAT)
	{	// knob, black grip, red tape, ash barrel
		Battle_Bar2(x, x + w * 0.06, c_y, s * 0.3, s * 0.3, '0.97 0.71 0.42', a);
		Battle_Bar2(x + w * 0.06, x + w * 0.36, c_y, s * 0.17, s * 0.19, '0.15 0.1 0.08', a);
		Battle_Bar2(x + w * 0.36, x + w * 0.41, c_y, s * 0.2, s * 0.21, '0.86 0.09 0.04', a);
		Battle_Bar2(x + w * 0.41, x + w * 0.97, c_y, s * 0.21, s * 0.42, '0.97 0.71 0.42', a);
		Battle_Bar2(x + w * 0.97, x + w, c_y, s * 0.42, s * 0.36, '0.7 0.5 0.3', a);
	}
	else if (how == BTL_KO_STICK)
	{
		Battle_Bar2(x, x + w * 0.2, c_y, s * 0.16, s * 0.16, '0.19 0.11 0.07', a);
		Battle_Bar2(x + w * 0.2, x + w, c_y, s * 0.13, s * 0.11, '0.64 0.36 0.15', a);
	}
	else if (how == BTL_KO_LANCE)
	{
		Battle_Bar2(x, x + w * 0.12, c_y, s * 0.18, s * 0.18, '0.21 0.1 0.06', a);
		Battle_Bar2(x + w * 0.12, x + w * 0.16, c_y, s * 0.55, s * 0.55, '1 0.76 0.12', a);
		Battle_Bar2(x + w * 0.16, x + w * 0.93, c_y, s * 0.15, s * 0.1, '0.5 0.15 0.09', a);
		Battle_Bar2(x + w * 0.93, x + w, c_y, s * 0.16, s * 0.12, '1 0.76 0.12', a);
	}
	else if (how == BTL_KO_BOMB)
	{
		Battle_Star2(c + [0, s * 0.08], s * 0.4, 10, s * 0.4, 0, '0.12 0.12 0.14', a);
		Battle_Bar2(c_x + s * 0.15, c_x + s * 0.38, c_y - s * 0.32, s * 0.08, s * 0.08, '0.55 0.45 0.3', a);
		Battle_Star2(c + [s * 0.42, -s * 0.36], s * 0.16, 5, s * 0.06, cltime * 6, '1 0.7 0.2', a);
	}
	else Battle_Skull(c, s * 0.95, a);
	return w;
};
void(vector scr, float sc) Battle_Feed =
{
	local float i, j, px, y, age, a, w, x, s, how, mine, final, wa, wv, wi;
	local string sa, sv;
	local vector col;
	Font_Set(ui_font_ui);
	px = Font_Px(11.5 * sc);
	s = px * 1.05;      // icon height
	y = 10 * sc;
	for (j = 0; j < BTL_FEED; j += 1)
	{
		i = (btl_feednext + BTL_FEED - 1 - j) % BTL_FEED;
		age = cltime - btl_feedat[i];
		final = (btl_insets_x > 0 && btl_feeda[i] == btl_koa && btl_feedv[i] == btl_kov && btl_feedat[i] == btl_koat);
		if (!btl_feedat[i] || (age > 7 && !final)) continue;
		a = final ? 1 : bound(0, (7 - age) / 0.5, 1);
		how = btl_feedc[i] & 7;
		if (!how) how = btl_bomb ? BTL_KO_BOMB : BTL_KO_BAT;      // a server before the weapon byte
		sa = Chat_Fit(Battle_Name(btl_feeda[i]), 150 * sc, px);
		sv = Chat_Fit(Battle_Name(btl_feedv[i]), 150 * sc, px);
		if (btl_feeda[i] == btl_feedv[i]) sa = "";       // their own bomb, a fall, a hazard
		wa = (sa != "") ? stringwidth(sa, TRUE, [px, px]) + px * 0.5 : 0;
		wv = stringwidth(sv, TRUE, [px, px]);
		wi = (how == BTL_KO_LANCE) ? s * 3 : ((how == BTL_KO_STICK) ? s * 2.6 : ((how == BTL_KO_BAT) ? s * 2.3 : s));
		if (btl_feedc[i] & BTL_KO_DIZZY) wi += s * 1.1;
		if (btl_feedc[i] & BTL_KO_FIRE) wi += s * 1.0;
		w = wa + wi + px * 0.5 + wv;
		mine = (btl_feedv[i] == player_localnum + 1 || btl_feeda[i] == player_localnum + 1);
		x = 12 * sc;
		_sui_round_draw([x, y - px * 0.35], [w + px, px * 1.7], px * 0.4, final ? '0.35 0.25 0.05' : '0 0 0', (final ? 0.85 : (mine ? 0.65 : 0.42)) * a);
		if (final) Battle_Frame2([x, y - px * 0.35], [w + px, px * 1.7], '1 0.85 0.4', a * 0.95, max(1, floor(sc * 1.5)));
		else if (mine) Battle_Frame2([x, y - px * 0.35], [w + px, px * 1.7], '0.9 0.9 0.9', a * 0.45, max(1, floor(sc)));
		x += px * 0.5;
		if (sa != "") { HUD_TextDraw([x, y], sa, px, Battle_Ink(Battle_TeamOf(btl_feeda[i] - 1)), a); x += wa; }
		col = [x, y + px * 0.5];
		x += Battle_FeedIcon(col + [((how == BTL_KO_LANCE) ? s * 3 : ((how == BTL_KO_STICK) ? s * 2.6 : ((how == BTL_KO_BAT) ? s * 2.3 : s))) * 0.5, 0], s, how, a);
		if (btl_feedc[i] & BTL_KO_DIZZY)
		{	// dizzy: a spinning yellow star
			x += s * 0.2;
			Battle_Star2([x + s * 0.45, y + px * 0.5], s * 0.45, 5, s * 0.2, cltime * 3, '1 0.88 0.25', a);
			x += s * 0.9;
		}
		if (btl_feedc[i] & BTL_KO_FIRE)
		{	// a fire ball (or a super bomb): a flame
			x += s * 0.1;
			Battle_Poly2([x + s * 0.45, y + px * 0.5 - s * 0.55], [x + s * 0.8, y + px * 0.5 + s * 0.1], [x + s * 0.45, y + px * 0.5 + s * 0.45], [x + s * 0.1, y + px * 0.5 + s * 0.1], '1 0.45 0.08', a);
			Battle_Poly2([x + s * 0.45, y + px * 0.5 - s * 0.15], [x + s * 0.62, y + px * 0.5 + s * 0.15], [x + s * 0.45, y + px * 0.5 + s * 0.38], [x + s * 0.28, y + px * 0.5 + s * 0.15], '1 0.9 0.3', a);
			x += s * 0.9;
		}
		x += px * 0.5;
		HUD_TextDraw([x, y], sv, px, Battle_Ink(Battle_TeamOf(btl_feedv[i] - 1)), a);
		y += px * 2;
	}
};

// P2523 (Lex: excessive): compact, sized from the screen as the board is.
void(vector scr, float sc) Battle_Picker =
{
	local float px, big, w, h, x, y, i, t, cw;
	local string s;
	local vector col;
	sc = Battle_UiScale(scr);
	w = min(scr_x - 40, ceil(430 * sc)); h = ceil(132 * sc);
	x = floor((scr_x - w) * 0.5); y = floor(scr_y * 0.34);
	cw = (w - 24 * sc) / 4;
	_sui_round_draw([x, y], [w, h], 10 * sc, '0.06 0.07 0.09', 0.92);
	Font_Set(ui_font_display);
	big = Font_Px(20 * sc);
	HUD_TextC([scr_x * 0.5, y + 10 * sc], "CHOOSE YOUR TEAM", big, '1 1 1', 1);
	for (i = 0; i < 4; i += 1)
	{
		t = (i == 0) ? BTL_RED : ((i == 1) ? BTL_BLUE : 0);
		col = (i < 2) ? Battle_Ink(t) * 0.6 : '0.25 0.26 0.3';
		_sui_round_draw([x + 12 * sc + i * cw, y + 40 * sc], [cw - 8 * sc, 58 * sc], 7 * sc, col, 0.95);
		Font_Set(ui_font_display);
		big = Font_Px(22 * sc);
		HUD_TextC([x + 12 * sc + (i + 0.5) * cw - 4 * sc, y + 46 * sc], ftos(i + 1), big, '1 1 1', 1);
		Font_Set(ui_font_ui);
		px = Font_Px(13 * sc);
		if (i == 0) s = sprintf("RED (%g)", Battle_Count(BTL_RED));
		else if (i == 1) s = sprintf("BLUE (%g)", Battle_Count(BTL_BLUE));
		else if (i == 2) s = "AUTO";
		else s = "SPECTATE";
		HUD_TextC([x + 12 * sc + (i + 0.5) * cw - 4 * sc, y + 74 * sc], s, px, '1 1 1', 1);
	}
	Font_Set(ui_font_ui);
	px = Font_Px(12 * sc);
	HUD_TextC([scr_x * 0.5, y + h - px * 1.6], pad_last ? "D-pad: left red  ·  right blue  ·  up auto  ·  down spectate" : "Press 1-4  ·  !red !blue !auto in chat  ·  Esc to close", px, '0.75 0.75 0.75', 1);
};

void(vector c, float r, vector col, float a) Battle_Disc2D =
{
	local float i, t;
	R_BeginPolygon("", DRAWFLAG_TWOSIDED, TRUE);
	for (i = 0; i < 18; i += 1)
	{
		t = i * 0.349066;
		R_PolygonVertex(c + [cos(t), sin(t), 0] * r, '0 0 0', col, a);
	}
	R_EndPolygon();
};

// P2537 (Lex): your balls bottom left, BTL_MAXBALLS places (a new one pops), or the stick you hold (P2538).
// From the shown count (Battle_PickFrame), so a pickup or a toss shows at once.
void(vector scr, float sc) Battle_BallsHud =
{
	local float n, i, r, px, x, y, have, pop, k;
	local vector c, s0, s1;
	n = Battle_BallsShown();
	if (n > btl_hudn) btl_hudpopat = cltime;
	btl_hudn = n;
	r = 7 * sc;
	px = Font_Px(12 * sc);
	x = 16 * sc;
	y = scr_y - 26 * sc - (r * 2 + 12 * sc);     // over the key hints' bar
	drawfill([x, y], [r * 2 * BTL_MAXBALLS + 26 * sc + stringwidth("STICK", TRUE, [px, px]), r * 2 + 12 * sc], '0 0 0', 0.45, 0);
	if (Battle_StickShown())
	{	// the stick, slanted, and its name
		s0 = [x + 10 * sc, y + r * 2 + 4 * sc];
		s1 = [x + 10 * sc + r * 5, y + 4 * sc];
		drawline(4 * sc, s0, s1, '0.64 0.36 0.15', 1, 0);
		drawline(4 * sc, s0, s0 + (s1 - s0) * 0.22, '0.19 0.11 0.07', 1, 0);
		HUD_Text([x + 16 * sc + r * 5, y + 6 * sc + r - px * 0.5], "STICK", px, '1 0.92 0.72', 1);
		return;
	}
	for (i = 0; i < BTL_MAXBALLS; i += 1)
	{
		have = (i < n);
		pop = (have && i == n - 1) ? 1 + 0.4 * max(0, 1 - (cltime - btl_hudpopat) / 0.22) : 1;
		c = [x + 8 * sc + r + i * (r * 2 + 4 * sc), y + 6 * sc + r];
		if (!have) { Battle_Disc2D(c, r, '0.55 0.55 0.55', 0.35); continue; }
		Battle_Disc2D(c, r * pop * 1.1, '0.12 0.06 0.05', 0.9);
		Battle_Disc2D(c, r * pop, '1 0.97 0.9', 1);
		for (k = -1; k <= 1; k += 2)
		{	// two seams bowed toward the middle
			s0 = c + [k * 0.62 * r * pop, -0.7 * r * pop, 0];
			s1 = c + [k * 0.34 * r * pop, 0, 0];
			drawline(1.6 * sc, s0, s1, '0.86 0.1 0.08', 1, 0);
			drawline(1.6 * sc, s1, c + [k * 0.62 * r * pop, 0.7 * r * pop, 0], '0.86 0.1 0.08', 1, 0);
		}
	}
	HUD_Text([x + 14 * sc + BTL_MAXBALLS * (r * 2 + 4 * sc), y + 6 * sc + r - px * 0.5], ftos(n), px, '1 1 1', 1);
};

void(vector scr) Battle_HudBody;
void(vector scr) Battle_Hud =
{
	if (!btl_on) return;
	Battle_HudBody(scr);
	Font_Reset();
};

void(vector scr) Battle_HudBody =
{
	local float sc, px, n, t, dz, card;
	if (!btl_on) return;
	sc = bound(1, ui_cv_scale, 2);
	Font_Set(ui_font_ui);
	Battle_TopBar(scr, sc);
	Battle_Feed(scr, sc);           // Lex 23 Dec: also over the killcam, its line lit (the inset's caption is gone)
	// The translucent round banner can cross the caption on short screens. Paint the inset over it.
	if (!rec_sb_open && !sc_held) Battle_Centre(scr, sc);
	Font_Set(ui_font_ui);
	px = Font_Px(15 * sc);
	n = player_localnum;
	if (btl_insets_x > 0)
	{	// the inset (its render target's last frame), frame and caption
		if (btl_insetgen != inv_gen)
		{	// as Av_PrevMats: a 2D material over the target, made again after a renderer restart
			btl_insetgen = inv_gen;
			shaderforname(Inv_N("ftesurf/btlinset"), "{\nprogram default2d\n{\nmap $rt:btl/inset\nrgbgen vertex\nalphagen vertex\n}\n}\n");
		}
		drawpic(btl_insetp, Inv_N("ftesurf/btlinset"), btl_insets, '1 1 1', 1, 0);
		// Lex 23 Dec: no caption bar or words, more picture; the gold frame and a clear strip along the bottom
		Battle_Frame2(btl_insetp - '2 2 0', btl_insets + '4 4 0', '1 0.85 0.4', 0.9, 2);
		drawfill(btl_insetp + [0, btl_insets_y - px * 1.5], [btl_insets_x, px * 1.5], '0 0 0', 0.35, 0);
	}
	card = (!rec_sb_open && !sc_held && !btl_pick) ? Bomb_Hud(scr, sc) : FALSE;
	if (btl_pick && !rec_sb_open && !sc_held)
	{
		Battle_Picker(scr, sc);
		return;
	}
	if (!Battle_TeamOf(n))
		return;
	if (Battle_OutOf(n))
	{
		if (btl_mykoat && cltime - btl_mykoat < 2.5 && btl_state != BTL_END)     // the round's banner says it otherwise
		{
			Font_Set(ui_font_display);
			HUD_TextC([scr_x * 0.5, scr_y * 0.42], btl_bomb ? "BLOWN UP" : "KNOCKED OUT", Font_Px(40 * sc), '1 0.35 0.3', 1 - max(0, cltime - btl_mykoat - 2) * 2);
			Font_Set(ui_font_ui);
			if (btl_bomb && btl_mykoby == player_localnum + 1)
			{	// the bomb's own knockouts: a serve that ran out, your own hit come back, or a hitter who left
				if (btl_mykohow) HUD_TextC([scr_x * 0.5, scr_y * 0.42 + 44 * sc], (btl_mykohow == 1) ? "you held it too long" : "your own bomb came back",
				                           px, '1 1 1', 1);
			}
			else if (btl_mykoby) HUD_TextC([scr_x * 0.5, scr_y * 0.42 + 44 * sc], strcat("by ", Battle_Name(btl_mykoby)), px, '1 1 1', 1);
		}
		return;
	}
	if (!btl_bomb) Battle_BallsHud(scr, sc);     // P2537
	dz = Battle_DizzyLeft(n);
	if (dz > 0)
	{
		Font_Set(ui_font_display);
		t = Font_Px(42 * sc);
		HUD_TextC([scr_x * 0.5 + sin(cltime * 9) * 6 * sc, scr_y * 0.36], "DIZZY!", t, '1 0.9 0.3', 1);
		Font_Reset();
		return;
	}
	if (card) return;
	// P2523 (Lex): no control hints, the controls are plain. 23 Dec: nor any warm-up, out or spectating line
};

float(float evtype, float scanx, float chary, float devid) Battle_InputEvent =
{
	local float bit;
	if (scanx == K_GP_DPAD_LEFT) scanx = 49;        // P2689: a controller's, as the picker says
	else if (scanx == K_GP_DPAD_RIGHT) scanx = 50;
	else if (scanx == K_GP_DPAD_UP) scanx = 51;
	else if (scanx == K_GP_DPAD_DOWN) scanx = 52;
	// The number row, as a CS team menu: '1' is scan 49. An up is ours only if its down was.
	bit = (scanx >= 49 && scanx <= 52) ? pow(2, scanx - 49) : 0;
	if (evtype == IE_KEYUP && bit && (btl_pickdown & bit))
	{
		btl_pickdown -= bit;
		return TRUE;
	}
	if (evtype == IE_KEYDOWN && bit && (btl_pickdown & bit)) btl_pickdown -= bit;  // its up went to the console or menu
	if (!btl_on || !btl_pick || rec_sb_open || sc_held || evtype != IE_KEYDOWN) return FALSE;
	if (scanx == K_ESCAPE) { btl_pick = FALSE; btl_pickshut = TRUE; return TRUE; }
	if (bit) btl_pickdown = btl_pickdown | bit;
	if (scanx == 49) localcmd("cmd team red\n");
	else if (scanx == 50) localcmd("cmd team blue\n");
	else if (scanx == 51) localcmd("cmd team auto\n");
	else if (scanx == 52) localcmd("cmd team spec\n");
	else return FALSE;
	btl_pick = FALSE;
	btl_pickshut = TRUE;
	return TRUE;
};

// ---- the battle board (TAB) ------------------------------------------------------------------------------
// P2508 (Lex): CS's board -- compact, red above blue with the score between, a line a player (picture, name,
// knocks, deaths, ping, mute); an out player's line is dark and their picture carries a skull. Pinned (right
// click), a click on a standing player watches them while you are out.

// Its size from the screen, not hud_scale's 2x: 1 at 1080 lines with the default hud_scale.
float(vector scr) Battle_UiScale = { return bound(0.6, scr_y / 1080, 2) * bound(0.75, ui_cv_scale * 0.5, 1.25); };

// A skull, s across, centred on c (drawn: no font has one for sure).
void(vector c, float s, float a) Battle_Skull =
{
	local vector bone, hole;
	bone = '0.93 0.92 0.88';
	hole = '0.06 0.06 0.07';
	_sui_round_draw(c + [-s * 0.4, -s * 0.46], [s * 0.8, s * 0.62], s * 0.3, bone, a);
	_sui_round_draw(c + [-s * 0.25, s * 0.06], [s * 0.5, s * 0.34], s * 0.08, bone, a);
	_sui_round_draw(c + [-s * 0.29, -s * 0.2], [s * 0.22, s * 0.22], s * 0.11, hole, a);
	_sui_round_draw(c + [s * 0.07, -s * 0.2], [s * 0.22, s * 0.22], s * 0.11, hole, a);
	_sui_round_draw(c + [-s * 0.04, s * 0.05], [s * 0.08, s * 0.1], s * 0.03, hole, a);
	drawfill(c + [-s * 0.09, s * 0.22], [max(1, s * 0.04), s * 0.17], hole, a, 0);
	drawfill(c + [s * 0.05, s * 0.22], [max(1, s * 0.04), s * 0.17], hole, a, 0);
};

// A player's picture (their Steam or board picture, else their initial on their side's colour), px square at
// pos; out: dark with a skull, dizzy: a yellow ring.
void(vector pos, float px, float slot) Battle_Avatar =
{
	local float out, a;
	local string nm;
	local vector ink;
	out = Battle_OutOf(slot);
	ink = Battle_Ink(Battle_TeamOf(slot));
	a = out ? 0.35 : 1;
	_sui_round_draw(pos, [px, px], px * 0.18, ink * 0.45, 0.95);
	if (!SteamPic_Draw(pos, px, SteamPic_SlotMark(slot), a))
	{
		nm = strtoupper(substring(strdecolorize(getplayerkeyvalue(slot, "name")), 0, 1));
		HUD_TextC(pos + [px * 0.5, px * 0.18], nm, Font_Px(px * 0.62), '1 1 1', a);
	}
	if (out)
	{
		_sui_round_draw(pos, [px, px], px * 0.18, '0 0 0', 0.45);
		Battle_Skull(pos + [px * 0.5, px * 0.5], px * 0.72, 0.95);
	}
	else if (Battle_DizzyLeft(slot) > 0)
	{
		drawfill(pos, [px, 2], '1 0.85 0.3', 1, 0);
		drawfill(pos + [0, px - 2], [px, 2], '1 0.85 0.3', 1, 0);
		drawfill(pos, [2, px], '1 0.85 0.3', 1, 0);
		drawfill(pos + [px - 2, 0], [2, px], '1 0.85 0.3', 1, 0);
	}
};

// Lines a side takes (its header and its players, one empty line when there are none).
float(float t) Battle_BoardLines = { return 1 + max(1, Battle_Count(t)); };

// P2523 (Lex: stretched text): every size is taken after the Font_Set it is drawn with -- Font_Px snaps to the
// current font's own sizes, and a size taken under another font is drawn scaled.
float(float font, float want) Battle_Px = { Font_Set(font); return Font_Px(want); };

void(vector p, float w, float t, float sc, float rowh) Battle_BoardTeam =
{
	local float i, y, k, out, me, dz, hot, vmute, blocked, kx, bx, dx, x, px, lab, big, nmpx, mx, bw, n, standing, av, cw;
	local string nm, id, s, fit;
	local vector ink, c;
	ink = Battle_Ink(t);
	av = rowh - 6 * sc;
	n = standing = 0;
	for (i = 0; i < QP_NET_SLOTS; i += 1)
		if (strlen(getplayerkeyvalue(i, "name")) && Battle_TeamOf(i) == t) { n += 1; if (!Battle_OutOf(i)) standing += 1; }
	// the header line: the side, who is standing, the columns (from the right, as CS:S: mute, ping, deaths, ball
	// knocks (Battle Surf), knocks)
	sui_roundbox(p, [w, rowh - 2], 5 * sc, ink * 0.3, 0.95);
	sui_fill(p, [4 * sc, rowh - 2], ink, 1, 0);
	big = Battle_Px(ui_font_display, 20 * sc);
	s = (t == BTL_RED) ? "RED" : "BLUE";
	sui_text(p + [12 * sc, (rowh - 2 - big) * 0.5], [big, big], s, '1 1 1', 1, 0);
	x = p_x + 12 * sc + stringwidth(s, TRUE, [big, big]) + 12 * sc;
	px = Battle_Px(ui_font_ui, 15 * sc);
	sui_text([x, p_y + (rowh - 2 - px) * 0.5], [px, px], sprintf("%g of %g standing", standing, n), '0.88 0.88 0.9', 1, 0);
	lab = Font_Px(13 * sc);
	bw = ceil(stringwidth("Unmute", TRUE, [lab, lab])) + lab * 1.4;
	mx = p_x + w - bw - 6 * sc;
	cw = ceil(stringwidth("BALL", TRUE, [lab, lab])) + px;          // a stats column
	x = mx - cw;                                    // PING
	dx = x - cw;                                    // D
	bx = btl_bomb ? dx : dx - cw;                   // BALL (Battle Surf)
	kx = bx - cw;                                   // K
	k = p_y + (rowh - 2 - lab) * 0.5;
	sui_text([kx, k], [lab, lab], "K", SUI_THEME_MUTED, 1, 0);
	if (!btl_bomb) sui_text([bx, k], [lab, lab], "BALL", SUI_THEME_MUTED, 1, 0);
	sui_text([dx, k], [lab, lab], "D", SUI_THEME_MUTED, 1, 0);
	sui_text([x, k], [lab, lab], "PING", SUI_THEME_MUTED, 1, 0);
	y = p_y + rowh;
	if (!n)
	{
		sui_text([p_x + 12 * sc, y + (rowh - 2 - px) * 0.5], [px, px], "nobody yet", SUI_THEME_MUTED, 1, 0);
		return;
	}
	nmpx = Font_Px(18 * sc);
	for (i = 0; i < QP_NET_SLOTS; i += 1)
	{
		nm = getplayerkeyvalue(i, "name");
		if (!strlen(nm) || Battle_TeamOf(i) != t) continue;
		out = Battle_OutOf(i);
		me = (i == player_localnum);
		dz = Battle_DizzyLeft(i);
		id = sprintf("btl_row%g", i);
		hot = FALSE;
		if (!me)
		{
			sui_action_element([p_x, y], [mx - p_x - 4, rowh - 2], id, sui_noop);
			hot = (sui_hover_index(id) >= 0);
			if (sui_is_released(id))
			if (rec_sb_open && !out && Battle_OutOf(player_localnum))
				localcmd(sprintf("cmd btspec %g\n", i + 1));
		}
		c = out ? '0.04 0.04 0.05' : SUI_THEME_WELL;
		if (hot && !out) c = SUI_THEME_HOVER;
		sui_roundbox([p_x, y], [w, rowh - 2], 4 * sc, c, out ? 0.92 : 0.8);
		if (me) sui_roundbox([p_x, y], [3 * sc, rowh - 2], 1.5, ink, 1);
		if (spc_stat == i + 1) sui_roundbox([p_x + w - 3 * sc, y], [3 * sc, rowh - 2], 1.5, SUI_THEME_ACCENT, 1);
		Battle_Avatar([p_x + 8 * sc, y + (rowh - 2 - av) * 0.5], av, i);
		Font_Set(ui_font_ui);
		c = out ? '0.45 0.45 0.47' : '1 1 1';
		s = "";
		if (out) s = "OUT";
		else if (dz > 0) s = "DIZZY";
		else if (hot && Battle_OutOf(player_localnum)) s = "WATCH";
		x = p_x + 8 * sc + av + 10 * sc;
		fit = Chat_Fit(nm, kx - px - x - (strlen(s) ? stringwidth(s, TRUE, [lab, lab]) + px * 0.6 : 0), nmpx);
		sui_text([x, y + (rowh - 2 - nmpx) * 0.5], [nmpx, nmpx], fit, c, 1, 0);
		if (strlen(s))
			sui_text([x + stringwidth(fit, TRUE, [nmpx, nmpx]) + px * 0.6, y + (rowh - 2 - lab) * 0.5], [lab, lab], s,
			         out ? '0.65 0.32 0.3' : '1 0.85 0.3', 1, 0);
		k = y + (rowh - 2 - px) * 0.5;
		x = mx - cw;
		sui_text([kx, k], [px, px], ftos(stof(getplayerkeyvalue(i, "*bk"))), c, 1, 0);
		if (!btl_bomb) sui_text([bx, k], [px, px], ftos(stof(getplayerkeyvalue(i, "*bh"))), c, 1, 0);
		sui_text([dx, k], [px, px], ftos(stof(getplayerkeyvalue(i, "*bd"))), c, 1, 0);
		sui_text([x, k], [px, px], getplayerkeyvalue(i, "ping"), out ? c : SUI_THEME_DIM, 1, 0);
		if (!me)
		{
			vmute = stof(getplayerkeyvalue(i, "vignored"));
			blocked = Chat_Silenced(nm);
			if (Profile_Chip(sprintf("btl_mute%g", i), [mx, y + (rowh - 2 - lab * 1.8) * 0.5], [bw, lab * 1.8],
			                 (vmute || blocked) ? "Unmute" : "Mute", lab, vmute || blocked))
			if (rec_sb_open)
			{	// voice and chat together
				if (vmute || blocked)
				{
					if (vmute) Pl_VoiceToggle(i, nm);
					if (blocked) Chat_SilenceToggle(nm);
				}
				else
				{
					Pl_VoiceToggle(i, nm);
					Chat_SilenceToggle(nm);
				}
			}
		}
		y += rowh;
	}
};

void(vector scr) Battle_Board =
{
	local float sc, px, w, h, x0, y0, pad, rowh, head, band, foot, i, bw, bx, left, y, big, n, tp, sm;
	local string s, specs, nm;
	sc = Battle_UiScale(scr);
	rowh = ceil(34 * sc);
	head = ceil(46 * sc); band = ceil(62 * sc); foot = ceil(46 * sc); pad = ceil(14 * sc);
	n = Battle_BoardLines(BTL_RED) + Battle_BoardLines(BTL_BLUE);
	h = head + band + foot + n * rowh + pad * 2;
	if (h > scr_y - 24)
	{	// many players on a small screen: all of it smaller, not cut off
		sc *= (scr_y - 24) / h;
		rowh = ceil(34 * sc);
		head = ceil(46 * sc); band = ceil(62 * sc); foot = ceil(46 * sc); pad = ceil(14 * sc);
		h = head + band + foot + n * rowh + pad * 2;
	}
	w = min(scr_x - 24, ceil(780 * sc));
	x0 = floor((scr_x - w) * 0.5);
	y0 = floor(max(12, (scr_y - h) * 0.4));
	sui_begin(scr_x, scr_y);
	sui_fill('0 0 0', [scr_x, scr_y], '0 0 0', 0.35, 0);
	sui_roundbox([x0, y0], [w, h], 10 * sc, '0.07 0.08 0.1', 0.94);
	// the title line: the mode and map, the clocks on the right
	tp = Battle_Px(ui_font_display, 26 * sc);
	s = btl_bomb ? "BOMB SURF" : "BATTLE SURF";
	sui_text([x0 + pad, y0 + pad], [tp, tp], s, '1 1 1', 1, 0);
	bx = x0 + pad + stringwidth(s, TRUE, [tp, tp]) + 12 * sc;
	px = Battle_Px(ui_font_ui, 16 * sc);
	s = mapname;
	if (!strcmp(substring(s, 0, 5), "maps/")) s = substring(s, 5, -1);
	if (!strcmp(substring(s, strlen(s) - 4, 4), ".bsp")) s = substring(s, 0, strlen(s) - 4);
	sui_text([bx, y0 + pad + tp - px - 2 * sc], [px, px], Chat_Fit(s, w * 0.4, px), SUI_THEME_DIM, 1, 0);
	s = "";
	left = Battle_RoundsLeft();
	if (left >= 0) s = sprintf("%g rounds left", left);
	left = MapClock_Left();
	if (left >= 0) s = strcat(s, strlen(s) ? "    map " : "map ", Time_Clock(ceil(left)));
	sui_text([x0 + w - pad - stringwidth(s, TRUE, [px, px]), y0 + pad + tp - px - 2 * sc], [px, px], s, SUI_THEME_DIM, 1, 0);
	// red, then the score between the sides (CS's: the wins, the round and its clock), then blue
	y = y0 + pad + head;
	Battle_BoardTeam([x0 + pad, y], w - pad * 2, BTL_RED, sc, rowh);
	y += Battle_BoardLines(BTL_RED) * rowh;
	sui_fill([x0 + pad, y + band * 0.5 - 1], [w - pad * 2, 2], '1 1 1', 0.08, 0);
	big = Battle_Px(ui_font_display, 34 * sc);
	s = ftos(btl_wins1);
	sui_roundbox([x0 + w * 0.5 - big * 3.6, y + (band - big * 1.3) * 0.5], [big * 1.6, big * 1.3], 6 * sc, Battle_Ink(BTL_RED) * 0.5, 0.95);
	sui_text([x0 + w * 0.5 - big * 2.8 - stringwidth(s, TRUE, [big, big]) * 0.5, y + (band - big) * 0.5], [big, big], s, '1 1 1', 1, 0);
	s = ftos(btl_wins2);
	sui_roundbox([x0 + w * 0.5 + big * 2, y + (band - big * 1.3) * 0.5], [big * 1.6, big * 1.3], 6 * sc, Battle_Ink(BTL_BLUE) * 0.5, 0.95);
	sui_text([x0 + w * 0.5 + big * 2.8 - stringwidth(s, TRUE, [big, big]) * 0.5, y + (band - big) * 0.5], [big, big], s, '1 1 1', 1, 0);
	px = Battle_Px(ui_font_ui, 15 * sc);
	s = (btl_state == BTL_WAIT) ? "WARM-UP" : sprintf("ROUND %g", btl_round);
	sui_text([x0 + w * 0.5 - stringwidth(s, TRUE, [px, px]) * 0.5, y + band * 0.5 - px * 1.15], [px, px], s, '0.92 0.92 0.92', 1, 0);
	s = (btl_state == BTL_WAIT) ? "" : Time_Clock(ceil(Battle_RoundLeft()));     // no clock runs in the warm-up
	sui_text([x0 + w * 0.5 - stringwidth(s, TRUE, [px, px]) * 0.5, y + band * 0.5 + px * 0.15], [px, px], s, SUI_THEME_DIM, 1, 0);
	y += band;
	Battle_BoardTeam([x0 + pad, y], w - pad * 2, BTL_BLUE, sc, rowh);
	// spectators, and the sides to join
	px = Battle_Px(ui_font_ui, 15 * sc);
	y = y0 + h - pad - foot * 0.5;
	specs = "";
	for (i = 0; i < QP_NET_SLOTS; i += 1)
	{
		nm = getplayerkeyvalue(i, "name");
		if (strlen(nm) && !Battle_TeamOf(i)) specs = strcat(specs, strlen(specs) ? ",  " : "", nm);
	}
	bw = ceil(stringwidth("Spectate", TRUE, [px, px])) + px * 1.8;
	bx = x0 + w - pad - bw * 4 - 15 * sc;
	sui_text([x0 + pad, y - px * 0.5], [px, px], Chat_Fit(strcat("Spectators: ", strlen(specs) ? specs : "none"), bx - x0 - pad * 2, px),
	         SUI_THEME_MUTED, 1, 0);
	if (Profile_Chip("btl_jred", [bx, y - px], [bw, px * 2], "Join Red", px, Battle_TeamOf(player_localnum) == BTL_RED))
		if (rec_sb_open) localcmd("cmd team red\n");
	bx += bw + 5 * sc;
	if (Profile_Chip("btl_jblue", [bx, y - px], [bw, px * 2], "Join Blue", px, Battle_TeamOf(player_localnum) == BTL_BLUE))
		if (rec_sb_open) localcmd("cmd team blue\n");
	bx += bw + 5 * sc;
	if (Profile_Chip("btl_jauto", [bx, y - px], [bw, px * 2], "Auto", px, FALSE))
		if (rec_sb_open) localcmd("cmd team auto\n");
	bx += bw + 5 * sc;
	if (Profile_Chip("btl_jspec", [bx, y - px], [bw, px * 2], "Spectate", px, !Battle_TeamOf(player_localnum)))
		if (rec_sb_open) localcmd("cmd team spec\n");
	if (!rec_sb_open)
	{
		sm = Font_Px(13 * sc);
		sui_text([x0 + w * 0.5 - stringwidth("Right click to use the mouse", TRUE, [sm, sm]) * 0.5, y0 + h + 4 * sc],
		         [sm, sm], "Right click to use the mouse", SUI_THEME_MUTED, 0.9, 0);
	}
	sui_end();
	Font_Reset();
};

// Scores_InputEvent's branch while the battle board is up (it took right-click and Esc already).
float btl_boarddown;     // the mouse buttons whose downs the board took
float(float evtype, float scanx, float chary, float devid) Battle_BoardInput =
{
	local float bit;
	if (evtype == IE_MOUSEABS)
	{
		sui_input_event(evtype, scanx, chary, devid);
		return TRUE;
	}
	if (evtype != IE_KEYDOWN && evtype != IE_KEYUP) return FALSE;
	if (scanx != K_MOUSE1 && scanx != K_MOUSE2) return FALSE;
	bit = (scanx == K_MOUSE1) ? 1 : 2;
	if (evtype == IE_KEYUP)
	{	// an up whose down went to the bat (pinned meanwhile) goes back to it
		if (!(btl_boarddown & bit)) return FALSE;
		btl_boarddown -= bit;
		sui_input_event(evtype, scanx, chary, devid);
		return TRUE;
	}
	if (!rec_sb_open)
	{	// only held: the bat keeps its buttons (Scores_InputEvent pinned on Mouse2 already); no stale up is ours
		btl_boarddown -= btl_boarddown & bit;
		return FALSE;
	}
	btl_boarddown = btl_boarddown | bit;
	_sui_mouse_move(_cursor_position, FALSE);
	sui_input_event(evtype, scanx, chary, devid);
	return TRUE;
};
