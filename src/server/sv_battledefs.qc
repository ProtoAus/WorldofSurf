// P2467 Battle Surf: the state files before sv_battle.qc read (sv_lobby colours and heartbeat,
// sv_timer's gate, sv_saveloc's spectate targets), and prototypes for sv_player.qc's early callers.
// sv_battle.qc itself is included by sv_player.qc after sv_stick.qc, whose swing it shares.
float btl_on;                   // this map plays Battle Surf (Battle_Latch)
float btl_bomb;                 // P2486: as Bomb Surf (sv_bomb.qc)
float btl_latched;
float btl_state, btl_until, btl_round;
.float btl_team;                // BTL_RED, BTL_BLUE or 0 (not on a side yet)
.float btl_warps;               // P2493: SV_TimerWarped's count (teleports, loads): the bomb lets go of a locked player who warps
.float btl_out;                 // out of this round: held spectating, hidden, not a target
.float btl_hold;                // held by the battle (freeze, dizzy): run_pmhold + MOVETYPE_NONE
.float btl_dizzy;               // dizzy until this time
.float btl_dizzyat;             // P2511: hit at
.float btl_noctl;               // P2535/P2536: dizzy and steered by nothing (held or sliding), published in *bdz
.float btl_tellat;              // the next refusal said (a client can send several a packet)
.float btl_stick;               // P2538: holds the map's stick (in place of the bat and the balls)
.vector btl_stickfoot;          // Lex 23 Dec: where its holder last stood (the spot it was taken from at first)

// P2537/P2538 (Lex): the map's CS:S weapons (sv_entities.qc SV_OnEntityNoSpawnFunction), each a ball to pick up in
// Battle Surf, an AWP's a stick. Kept per map (SV_EntityReset).
#define BTL_SPOTS 256
vector btl_spot[BTL_SPOTS];
float btl_spotstick[BTL_SPOTS];
float btl_nspots;
void() Battle_SpotsReset = { btl_nspots = 0; };
void(vector org, float stick) Battle_SpotAdd =
{
	if (btl_nspots >= BTL_SPOTS) return;
	btl_spot[btl_nspots] = org;
	btl_spotstick[btl_nspots] = stick;
	btl_nspots += 1;
};

// The refusal of a command the mode owns, at most one a second.
void(entity p, string what) Battle_Refuse =
{
	if (time < p.btl_tellat) return;
	p.btl_tellat = time + 1;
	sprint(p, PRINT_HIGH, sprintf("^5battle:^7 %s is off in %s\n", what, btl_bomb ? "Bomb Surf" : "Battle Surf"));
};

float(entity p) Battle_Alive = { return btl_on && p.btl_team && !p.btl_out; };
// The team's body (mark 0) and cross (mark 1), published as the player's lobby colours.
vector(float t, float mark) Battle_RGB =
{
	if (t == BTL_RED) return mark ? '0.42 0.04 0.03' : '0.88 0.14 0.11';
	return mark ? '0.05 0.14 0.48' : '0.16 0.42 0.98';
};

void() Battle_Latch;
float(string m) Battle_MapPlays;
float(string m) Battle_MapKind;    // 0 surf, 1 Battle Surf, 2 Bomb Surf
void(entity p) Battle_Connect;
void(entity p) Battle_Disconnect;
void(entity p) Battle_Spawned;
entity(entity p) Battle_Spot;
float(entity p) Battle_PreThink;
void(entity p) Battle_MaxSpeed;     // P2539
void(entity p) Battle_CommandFrame;     // P2546/P2547
float(entity p, string c, float argc) Battle_Command;
float(entity p, string w, string tail) Battle_Say;
float(entity p, entity v, vector at, vector push, float speed) Battle_StickHit;
float(entity p) Battle_StickFrame;
void(entity p) Battle_Swung;
float(entity p, entity v) Battle_Hittable;
void() Battle_Frame;
// P2486 sv_bomb.qc, included after sv_battle.qc
void() Bomb_Cvars;
void() Bomb_Remove;
void(float lastwinner) Bomb_RoundStart;
void(entity p) Bomb_Swung;
void(entity p) Bomb_Leave;
void() Bomb_Frame;
float(entity p, string a) Bomb_Command;
.float stick_used;           // attack buttons (1, 4) whose press has had its swing or toss, or was held when armed: they swing again once up
.float stick_want, stick_wantat, stick_ntick;     // the press waiting to swing, when it came, the command tick the next may (sv_stick.qc Stick_Press)
.float stick_wtick;          // the press's own command tick
.vector stick_wlook;         // and the look it was made with
void(entity p) Stick_Press;
void() PP_Frame;                 // sv_props.qc
void(entity p, float b) Stick_Spend = { p.stick_used = p.stick_used | b; p.stick_want = 0; };     // Stick_Press drops the bits of buttons that are up
.float bomb_seen, bomb_seenat;    // the moment of the bomb's flight a click was made at, by the clicker's screen (sv_stick.qc CSEv_sview_s)
.float bomb_cool;           // Bomb Surf: a miss's recovery, no swing until then (sv_bomb.qc sets it, sv_stick.qc reads it)
// Lex 23 Dec: a knockout's how, BTL_EV_KO's third byte (cl_battledefs.qc): the weapon, then flags
#define BTL_KO_BAT 1
#define BTL_KO_STICK 2
#define BTL_KO_LANCE 3
#define BTL_KO_BOMB 4
#define BTL_KO_HAZARD 5
#define BTL_KO_DIZZY 8
#define BTL_KO_FIRE 16
float btl_kohow;
.float btl_dzfire;          // this dizzy came from a burning (parried) ball
