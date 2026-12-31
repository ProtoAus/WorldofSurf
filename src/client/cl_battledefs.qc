// P2467 Battle Surf, client: the state files before cl_battle.qc read (cl_body, cl_stride,
// cl_spectate, cl_scores, cl_share), and prototypes for their calls into it.
float btl_on, btl_state, btl_round, btl_until, btl_wins1, btl_wins2, btl_winner;
float btl_roundtime, btl_freezetime, btl_endtime;
float btl_bomb;                 // P2486: the map plays Bomb Surf
float btl_reach;                // P2495: the server's bomb_reach (hitboxes)
float btl_bchase, btl_bchasew;  // P2791: its bomb_chase and bomb_chasewait (sh_defs.qc Bomb_AirSpeed)
float btl_ffa;                  // P2796: a free for all: *bteam is BTL_FFA for all who play, btl_winner is a slot + 1
float btl_bgain, btl_bcreep, btl_bturn, btl_bcone, btl_bmax;    // P2497: its bomb_gain creep turn cone maxspeed (the shown hit)
float btl_drift;                // P2893: its battle_drift (0: a server without it)
float() Battle_BallsShown;
float() Battle_FiresShown;      // P2894: of those, fireballs
float() Battle_AltTosses;       // P2504: cl_battle.qc; WP_SwingInputFrame asks it
float btl_predfireat;           // P2563: when this client showed its own parry (the server's BTL_BALL_PARRY is skipped)
float btl_predhitat;            // P2497: when this client showed its own hit before the server said it (cl_weapon.qc skips the echo)
float btl_predkoat, btl_predkov;        // P2794: when your bat hit a player on this screen, and whom (slot + 1)
string btl_key;
.float btl_sit;                 // a body's dizzy seat, 0..1
.float btl_drawn;               // the cltime Body_Predraw last added it (the inset adds only those)

// serverinfo "battle": state round until red-wins blue-wins winner roundtime freezetime endtime kind (sv_battle.qc).
void() Battle_Read =
{
	local string s;
	s = serverkey("battle");
	if (!strcmp(s, btl_key)) return;
	if (btl_key) strunzone(btl_key);
	btl_key = strzone(s);
	btl_on = (tokenize(s) >= 9);
	btl_state = stof(argv(0));
	btl_round = stof(argv(1));
	btl_until = stof(argv(2));
	btl_wins1 = stof(argv(3));
	btl_wins2 = stof(argv(4));
	btl_winner = stof(argv(5));
	btl_roundtime = stof(argv(6));
	btl_freezetime = stof(argv(7));
	btl_endtime = stof(argv(8));
	btl_bomb = (stof(argv(9)) == 2);
	btl_reach = stof(argv(10));
	btl_bgain = stof(argv(11)); btl_bcreep = stof(argv(12)); btl_bturn = stof(argv(13)); btl_bcone = stof(argv(14)); btl_bmax = stof(argv(15));
	btl_bchase = stof(argv(16)); btl_bchasew = stof(argv(17));
	btl_ffa = stof(argv(18));
	btl_drift = stof(argv(19));
};

// The slots' battle keys, read once a frame by Battle_Cache (cl_battle.qc Battle_Frame); 0 off a battle map.
float btl_slon[QP_NET_SLOTS], btl_slteam[QP_NET_SLOTS], btl_slout[QP_NET_SLOTS], btl_sldz[QP_NET_SLOTS], btl_slballs[QP_NET_SLOTS];
float btl_slfires[QP_NET_SLOTS];        // P2894: fireballs of the balls held (*bf)
float btl_dzend[QP_NET_SLOTS];          // P2895: when they were last dizzy
float btl_tossage[QP_NET_SLOTS + 1];     // Lex 23 Dec: seconds since slot+1's toss left the hand (-1 none); cl_battle.qc Battle_Frame
// Lex 23 Dec ("just a up and down"; "he doesn't grab a new one from below"): the ball hand after a toss, both views' one
// clock. A small dip, up with the ball, a moment's follow-through, down to the hip for the next, and up with it. Returns
// 1 at the top of the lift, 0 at rest and -1 at the hip.
#define BTL_HAND_GRAB 0.46              // the new ball is in the hand
#define BTL_HAND_TIME 0.84
#define BTL_HAND_LEAVE 0.17             // a tossed ball is on its own path; before that it is on its way out of the palm
float btl_handat[QP_NET_SLOTS + 1];     // when slot+1's last toss left (time); outlives the toss (a whacked one ends early)
float(float t) Battle_Ease = { t = bound(0, t, 1); return t * t * (3 - 2 * t); };
float(float slot1) Battle_HandAge =
{
	local float age;
	if (cvar("battle_test_hand") > 0) return cvar("battle_test_hand");     // tests: hold the hand at this age
	if (!btl_handat[slot1]) return -1;
	age = time - btl_handat[slot1];
	return (age < 0 || age >= BTL_HAND_TIME) ? -1 : age;
};
float(float t) Battle_HandLift =
{
	if (t < 0 || t >= BTL_HAND_TIME) return 0;
	if (t < 0.035) return -0.1 * Battle_Ease(t / 0.035);
	if (t < 0.13) return -0.1 + 1.1 * Battle_Ease((t - 0.035) / 0.095);
	if (t < 0.18) return 1;
	if (t < 0.4) return 1 - 2 * Battle_Ease((t - 0.18) / 0.22);
	if (t < 0.48) return -1;
	return Battle_Ease((t - 0.48) / (BTL_HAND_TIME - 0.48)) - 1;
};
// Lex 23 Dec ("your hand should go down and up from the bottom ... so it looks like you pick it up"): seconds since
// slot+1 picked a ball up, -1 when done or mid-toss. The hand goes down (off the bat, if it was there) and comes up with it.
#define BTL_PICK_DOWN 0.2
#define BTL_PICK_TIME 0.64
float btl_pickat[QP_NET_SLOTS + 1], btl_pickn[QP_NET_SLOTS + 1], btl_pickhad[QP_NET_SLOTS + 1];     // when; the balls last frame; and before it
float(float slot1) Battle_PickAge =
{
	local float age;
	if (cvar("battle_test_hand") < 0) return 0 - cvar("battle_test_hand");     // tests: hold the hand at this age
	if (!btl_pickat[slot1] || Battle_HandAge(slot1) >= 0) return -1;
	age = cltime - btl_pickat[slot1];
	return (age < 0 || age >= BTL_PICK_TIME) ? -1 : age;
};
// Battle_HandLift with the pickup's dip; bow: how far out of the straight way from the hip the hand swings, 0 to 1.
float btl_handbow;
float(float slot1) Battle_HandWay =
{
	local float t, k;
	btl_handbow = 0;
	t = Battle_PickAge(slot1);
	if (t >= 0)
	{
		if (t < BTL_PICK_DOWN) return 0 - Battle_Ease(t / BTL_PICK_DOWN);
		k = Battle_Ease((t - BTL_PICK_DOWN) / (BTL_PICK_TIME - BTL_PICK_DOWN));
		btl_handbow = sin(3.141593 * k);
		return k - 1;
	}
	t = Battle_HandAge(slot1);
	k = Battle_HandLift(t);
	if (t > 0.48) btl_handbow = sin(-3.141593 * k);
	return k;
};
// Slot+1's hand shows a ball: one to hold, and not between letting go and the hip, nor on its way down to the first.
float(float slot1) Battle_HandHas =
{
	local float age;
	age = Battle_PickAge(slot1);
	if (age >= 0) if (!btl_pickhad[slot1] || cvar("battle_test_hand") < 0) return age >= BTL_PICK_DOWN;
	age = Battle_HandAge(slot1);
	return (age < 0 || age >= BTL_HAND_GRAB);
};
vector btl_handw[QP_NET_SLOTS + 1];     // where slot+1's third-person hand holds one this frame (world), and when it was set
float btl_handwt[QP_NET_SLOTS + 1];
float btl_slnoctl[QP_NET_SLOTS];        // P2535/P2536: dizzy and steered by nothing (held or sliding)
float btl_slstick[QP_NET_SLOTS];        // P2538: the map's stick or lance they hold (*bs, its weapon number), 0 the bat
float btl_usepress;                     // P2548: share's key (F) in Battle/Bomb Surf: +use for a moment (cl_battle.qc Battle_InputFrame)
float btl_pdz[QP_NET_SLOTS];            // P2539: a dizzy's early word (the unreliable ball event), until *bdz says
float btl_glowon;               // P2797: cl_battle_glow, read once a frame
float btl_slwins[QP_NET_SLOTS], btl_slkn[QP_NET_SLOTS];     // P2796: a free for all's rounds won (*bw) and knockouts, kept while one is on
vector btl_slink[QP_NET_SLOTS];         // P2796: the colour they picked, as bright as any other
vector(float slot) Av_WornRGB;
// A picked colour as light: its hue at full strength, and the dark ones (blue, violet) lifted, so all glow alike.
vector(vector c) Battle_Bright =
{
	local float m;
	m = max(c_x, max(c_y, c_z));
	if (m < 0.02) return '0.75 0.75 0.75';
	c *= 1 / m;
	m = c_x * 0.3 + c_y * 0.59 + c_z * 0.11;
	if (m < 0.45) c += ('1 1 1' - c) * ((0.45 - m) / (1 - m));
	return c;
};
void() Battle_Cache =
{
	local float i;
	local string s;
	btl_glowon = (btl_on && cvar("cl_battle_glow") != 0);
	for (i = 0; i < QP_NET_SLOTS; i += 1)
	{
		btl_slon[i] = strlen(getplayerkeyvalue(i, "name")) > 0;
		btl_slteam[i] = btl_slon[i] ? stof(getplayerkeyvalue(i, "*bteam")) : 0;
		btl_slout[i] = btl_slon[i] ? !strcmp(getplayerkeyvalue(i, "*bko"), "1") : 0;
		s = btl_slon[i] ? getplayerkeyvalue(i, "*bdz") : "";
		btl_sldz[i] = stof(s);
		btl_slnoctl[i] = (strstrofs(s, " n") >= 0);
		if (btl_sldz[i] > time) btl_pdz[i] = 0;
		btl_slballs[i] = btl_slon[i] ? stof(getplayerkeyvalue(i, "*bb")) : 0;
		btl_slfires[i] = btl_slon[i] ? stof(getplayerkeyvalue(i, "*bf")) : 0;
		btl_slstick[i] = btl_slon[i] ? stof(getplayerkeyvalue(i, "*bs")) : 0;
		if (btl_slstick[i] == 1) btl_slstick[i] = FS_WEAPON_STICK;      // recordings before P2891
		if (btl_sldz[i] > time) btl_dzend[i] = btl_sldz[i];
		if (!btl_ffa || !btl_slon[i]) continue;
		btl_slwins[i] = stof(getplayerkeyvalue(i, "*bw"));
		btl_slkn[i] = stof(getplayerkeyvalue(i, "*bk"));
		s = getplayerkeyvalue(i, "bottomcolor_rgb");
		btl_slink[i] = Battle_Bright((s != "") ? stov(s) : Av_WornRGB(i));
	}
};
float(float s) Battle_Slot = { return s >= 0 && s < QP_NET_SLOTS; };
float(float s) Battle_TeamOf = { if (!Battle_Slot(s)) return 0; return btl_slteam[s]; };
float(float s) Battle_OutOf = { if (!Battle_Slot(s)) return 0; return btl_slout[s]; };
// Lex 23 Dec: anyone else standing for a knocked-out player to watch (alone, their own crash camera plays instead)
float() Battle_AnyoneToWatch =
{
	local float i;
	if (serverkeyfloat("fs_spec") != 1) return FALSE;     // P2699: no spectating here (a local game with bots)
	for (i = 0; i < QP_NET_SLOTS; i += 1)
		if (i != player_localnum) if (btl_slon[i]) if (btl_slteam[i]) if (!btl_slout[i]) return TRUE;
	return FALSE;
};
float(float s) Battle_BallsOf = { if (!Battle_Slot(s)) return 0; return btl_slballs[s]; };
float(float s) Battle_StickOf = { if (!Battle_Slot(s)) return 0; return btl_slstick[s]; };
// P2539: *bdz is reliable and can come a round trip after the hit; the ball event (sent unreliably, at once) starts a
// dizzy of the default length here for its first second, until *bdz confirms it (Battle_Cache) or it lapses.
float(float s) Battle_DizzyLeft =
{
	if (!Battle_Slot(s)) return 0;
	if (btl_sldz[s] > time) return btl_sldz[s] - time;
	if (btl_pdz[s] > time) if (btl_pdz[s] - time > BTL_DIZZY_GUESS - 1) return btl_pdz[s] - time;
	return 0;
};
float(float s) Battle_NoCtl = { if (!Battle_Slot(s)) return 0; return (btl_slnoctl[s] && btl_sldz[s] > time) || (!(btl_sldz[s] > time) && Battle_DizzyLeft(s) > 0); };
// Lex 23 Dec: bright sides, not Quake's dark red (P2649: Red is a reddish orange, between P2529's red and P2632's orange)
vector(float t) Battle_Ink = { return t == BTL_RED ? '1 0.4 0.2' : (t == BTL_BLUE ? '0.36 0.64 1' : '0.78 0.78 0.78'); };
// P2796: a player's colour: their side's, or in a free for all their own.
vector(float s) Battle_SlotInk =
{
	if (btl_ffa) if (Battle_Slot(s)) if (btl_slteam[s]) return btl_slink[s];
	return Battle_Ink(Battle_TeamOf(s));
};
// P2797 (Lex: "add trails and glows to everyone in both surf modes"): everyone standing has the same trail and glow, in
// their colour; '0 0 0' for anyone else, and off these modes.
// P2899 (Lex: "way too hardcore ... a slight halo ... almost un-noticeable but a bit stronger"): shorter, and the colour
// a third of the way to white.
#define BTL_TRAIL_LIFE 0.6
vector(float s) Battle_GlowInk =
{
	if (!btl_on || !btl_glowon) return '0 0 0';
	if (!Battle_TeamOf(s) || Battle_OutOf(s)) return '0 0 0';
	return Battle_SlotInk(s) * 0.65 + '0.28 0.28 0.28';
};
void(vector at, float kind) Battle_FarHit;       // P2797 cl_battle.qc
float(vector p) Bomb_Veil;      // cl_bomb.qc: how much of a trail's point p to draw, 0 across the front of the bomb
void() Bomb_VeilSet;
// P2529 (Lex): in Battle/Bomb Surf a body wears its side's colours whatever its owner picked: the DP colormap form
// the renderer reads past the player slots (pr_csqc.c: top = c >> 4 & 15, bottom = c & 15; Quake's red row 4,
// blue 13). .btl_cmslot keeps the owner (slot + 1) for what read .colormap as one (the held item, the gait's phase).
.float btl_cmslot;
#define BTL_REDMAP 1110               // 1024 + 5 * 16 + 6
// P2649 (Lex: "slightly redish"): the palette's reds stop at 127 0 0, so the orange rows are warmed by .colormod instead
#define BTL_REDTINT '1.15 0.66 0.7'
float(float slot1) Battle_Colormap =
{
	local float t;
	t = Battle_TeamOf(slot1 - 1);
	if (!btl_on || !t || btl_ffa) return slot1;      // P2796: a free for all: their own colours
	// Lex 23 Dec (too dark; bright blue and orange, two body colours): top and bottom from different rows,
	// R_FetchPlayerColour's picks: orange 5 (175 103 35) with yellow 6 (255 243 27), blue 13 (0 0 255) with 2 (139 139 203)
	return (t == BTL_RED) ? BTL_REDMAP : 1024 + 13 * 16 + 2;
};
// Lex 23 Dec: a light floor for battle bodies (players read too dark): Hexen II's MLS_ADDLIGHT lifts the model's ambient
// and shade by abslight (gl_alias.c); off outside the modes. cl_battle_light 0 turns it off
// (P2899: a third of what cl_battle_bodylight was, by a new name: that one is saved at 40 in everyone's settings).
// P2649: and Red's tint, by the .colormap set just before; taken off again when the entity changes side or leaves the mode.
void(entity e) Battle_BodyLight =
{
	if (e.colormap == BTL_REDMAP) e.colormod = BTL_REDTINT;
	else if (e.colormod == BTL_REDTINT) e.colormod = '0 0 0';
	e.drawflags = e.drawflags - (e.drawflags & 7);
	e.abslight = 0;
	if (!btl_on || cvar("cl_battle_light") <= 0) return;
	e.drawflags = e.drawflags | 6;      // MLS_ADDLIGHT
	e.abslight = bound(0, cvar("cl_battle_light"), 128);
};
float(entity e) Battle_OwnerSlot1 = { return e.btl_cmslot ? e.btl_cmslot : e.colormap; };

float(entity e) Battle_BodyHidden;
void(entity e, float slot0) Battle_BodyFx;
float(entity e, float slot0, float grounded) Battle_SitBlend;
void(entity e, float skel, vector hip) Battle_SitPose;
void(float more) Battle_BallNet;
float(float who, vector eye, vector ang) Battle_DizzyBoom;      // P2902
vector btl_dzcam, btl_dzang;
float btl_dzout;                // that camera is out, this frame: the view is from outside
void() Battle_StickNet;          // P2538
vector(vector org, float duck) Battle_Chest;     // P2553: cl_weapon.qc's predicted wall touch
float(vector grip, vector dir, float len, float back) Battle_PredBatBall;     // P2563: and its ball touch
float() Battle_MeDucked;
entity() Battle_Probe;
void(float steer) Bomb_Net;     // P2486 cl_bomb.qc; steer: 1 ENTWIRE_BOMB2 (P2493), 2 ENTWIRE_BOMB3
void(float t) HB_Event;         // P2495 cl_hitbox.qc
void(float ev) Battle_Event;
void(vector scr) Battle_Board;
float(float evtype, float scanx, float chary, float devid) Battle_BoardInput;
// Lex 23 Dec: a knockout's how, BTL_EV_KO's third byte (sv_battledefs.qc): the weapon, then flags
#define BTL_KO_BAT 1
#define BTL_KO_STICK 2
#define BTL_KO_LANCE 3
#define BTL_KO_BOMB 4
#define BTL_KO_HAZARD 5
#define BTL_KO_DIZZY 8
#define BTL_KO_FIRE 16
