/*
===========================================================================
  Patch 1655: GoldSrc (BSP v30) map entities -- ladders, liquids, doors,
  buttons, trains and the target/targetname chain.

  Reached only through the GS_Map() hooks in sv_entities.qc, so a Source map
  runs none of it.  Sounds, damage and monsters are not modelled.

  This file reads the map's entities, sorts them and passes signals on.  What
  they do is in sv_signal.qc (names, gates, timed lists), sv_slab.qc (moving a
  brush), sv_leaf.qc (doors), sv_knob.qc (buttons), sv_wagon.qc (trains) and
  sv_thing.qc (walls, breakables, areas, the use key).
===========================================================================
*/

#define GS_K_LADDER         1
#define GS_K_LIQUID         2
#define GS_K_WALLTOGGLE     3
#define GS_K_DOOR           4
#define GS_K_ROTDOOR        5
#define GS_K_BUTTON         6
#define GS_K_BTARGET        7
#define GS_K_TRAIN          8
#define GS_K_BREAKABLE      9
#define GS_K_MULTIPLE       10
#define GS_K_PUSH           11
#define GS_K_TELEPORT       12
#define GS_K_MANAGER        13
#define GS_K_RELAY          14
#define GS_K_AUTO           15
#define GS_K_MULTISOURCE    16
#define GS_K_CHANGETARGET   17
#define GS_K_ENVGLOBAL      18
#define GS_K_COUNTER        19
#define GS_K_COUNTERSET     20
#define GS_K_STUDIOSPRITE   21

// How something is used
#define GS_OFF      0
#define GS_ON       1
#define GS_SET      2
#define GS_TOGGLE   3

// spawnflags
#define GS_SF_NOTINDM           2048    // the engine frees these in multiplayer
#define GS_SF_DOOR_USEONLY      256
#define GS_SF_BUTTON_TOUCH      256
#define GS_SF_TRAIN_PASSABLE    8
#define GS_SF_SPRITE_STARTON    1
#define GS_SF_BREAK_TRIGGERONLY 1
#define GS_SF_BREAK_TOUCH       2
#define GS_SF_BREAK_PRESSURE    4
#define GS_MAT_UNBREAKABLE      7       // glass that never breaks

// gs_state of a door or a button
#define GS_REST         0
#define GS_GOING_OUT    1
#define GS_OUT          2       // a door open, a button in
#define GS_COMING_BACK  3

.float  gs_dead;            // removed: freed next frame, passed over by signals until then
.float  gs_state;           // GS_REST and so on; a studio sprite's on or off; a global's value
.float  gs_rot;             // the brush turns instead of sliding
.entity gs_act;             // who set it off
.string gs_list;            // multi_manager: "name\tseconds\n", soonest first
.float  gs_n;               // entries in gs_list
.float  gs_init;            // game_counter: the count it resets to
.float  gs_studio;          // func_train with a Studio point-model, not an inline brush

float gs_n_ladder, gs_n_liquid, gs_n_door, gs_n_button, gs_n_train, gs_n_trig, gs_n_logic;
float gs_n_studiosprite, gs_n_studiohidden, gs_n_studiotrain;
// P1690 (GS_DamageKnock): a rotating door's queued knock on a player; a door's (and that copy's) activator bank context
.vector gs_knock;
.float gs_knockon;
.int gs_knockattempt, gs_kba;
.entity gs_kbp;
.float gs_kbb;
float gs_mm_delay[16];
float gs_mm_used[16];
string gs_mm_name[16];

// sv_signal.qc
void(string name, entity who, entity by, float how, float value) Signal_Send;
void(entity e, entity who, float how, float value) Signal_From;
float(float how, float on) Signal_Changes;
float(string name) Signal_Open;
void(entity m) Signal_Listen;
void(entity m, entity who, entity by) Signal_Input;
void(entity m, entity who) Signal_Play;
void(entity c, entity who, float how, float value) Signal_Count;
void(entity g) Signal_Global;
void() Signal_Auto;
// sv_leaf.qc
void(float turning) Leaf_Spawn;
void(entity d, entity who) Leaf_Use;
// sv_knob.qc
void(float turning) Knob_Spawn;
void(entity b, entity who) Knob_Use;
void(entity b, entity who) Knob_Shot;
void(entity b, entity who, float how) Knob_Lamp;
// sv_wagon.qc
void() Wagon_Spawn;
void(entity t) Wagon_Start;
void(entity t) Wagon_Use;
// sv_thing.qc
void(entity w, float how) Thing_Wall;
void(entity b) Thing_Break;
void() Thing_BreakTouch;
void(float once) Thing_Area;
void(entity pl) Thing_UseKey;

void(entity t, entity act, entity caller, float ut, float val) GS_Use;

/*
  ---------------------------------------------------------------------------
  Removing entities, the global state table.
  ---------------------------------------------------------------------------
*/

void(entity e) GS_Remove =
{
	if (e.gs_dead)
		return;
	e.gs_dead = TRUE;
	e.targetname = "";
	e.solid = SOLID_NOT;
	e.touch = SUB_Null;
	e.velocity = e.avelocity = '0 0 0';
	if (e.modelindex)
		e.effects = e.effects | EF_NODRAW;
	setorigin(e, e.origin);
	e.think = SUB_Remove;
	e.nextthink = ((e.movetype == MOVETYPE_PUSH) ? e.ltime : time) + 0.01;
};

// Global states: one "gs_global" edict a name, gone with the map.
entity(string n) GS_GlobalFind =
{
	local entity g;

	for (g = find(world, classname, "gs_global"); g; g = find(g, classname, "gs_global"))
		if (!strcmp(g.netname, n))
			return g;
	return world;
};

float(string n) GS_GlobalGet =
{
	local entity g;

	g = GS_GlobalFind(n);
	return g ? g.gs_state : 0;      // off when nobody has set it
};

void(string n, float v) GS_GlobalSet =
{
	local entity g;

	g = GS_GlobalFind(n);
	if (!g)
	{
		g = spawn();
		g.classname = "gs_global";
		g.netname = n;
	}
	g.gs_state = v;
};

// The two special directions, as angles makevectors reads: "0 -1 0" is up, "0 -2 0" down.
vector(vector a) GS_DirAngles =
{
	if (a == '0 -1 0') return '-90 0 0';
	if (a == '0 -2 0') return '90 0 0';
	return a;
};

// Where a mover goes: the unit direction, without the cosine dust of a right angle (a door
// facing "90 0 0" would otherwise drift a few millionths sideways).
vector(vector a) GS_MoveDir =
{
	local vector d;

	makevectors(GS_DirAngles(a));
	d = v_forward;
	if (fabs(d_x) < 0.0001) d_x = 0;
	if (fabs(d_y) < 0.0001) d_y = 0;
	if (fabs(d_z) < 0.0001) d_z = 0;
	return normalize(d);
};

// A message with no titles.txt entry draws with the HUD's built-in parameters.
void(entity t) GS_MessageInit =
{
	if (t.message == "")
		return;
	t.channel = 4;
	t.vbsp_gt_x = -1;
	t.vbsp_gt_y = 0.7;
	t.vbsp_gt_fx = 2;
	t.color = '100 100 100';
	t.color2 = '240 110 0';
	t.fadein = 0.01;
	t.fadeout = 1.5;
	t.holdtime = 5;
	t.fxtime = 0.25;
};

/*
  ---------------------------------------------------------------------------
  Contents volumes.  A GoldSrc brush entity that is not solid takes its
  contents from "skin" (the engine's SV_LinkContents; a ladder is -16).  Here
  that is SOLID_BSP with the skin kept: sv_user.c AddEntityToPmove and
  cl_ents.c CL_SetSolidEntities both turn it into a non-blocking physent with
  that contents mask, so the server's mover and the client's prediction agree.
  ---------------------------------------------------------------------------
*/
void(float s) GS_SpawnContents =
{
	setmodel(self, self.model);
	self.angles = '0 0 0';
	self.movetype = MOVETYPE_NONE;
	self.solid = SOLID_BSP;
	self.skin = s;
	if (s == CONTENT_LADDER)
	{
		self.effects = self.effects | EF_NODRAW;    // a ladder is not drawn
		self.gs_kind = GS_K_LADDER;
		gs_n_ladder = gs_n_ladder + 1;
	}
	else
	{
		self.gs_kind = GS_K_LIQUID;
		gs_n_liquid = gs_n_liquid + 1;
		vbsp_water_n = vbsp_water_n + 1;
	}
};

// 0 when the skin is not a contents this game predicts.  The six currents (-9..-14) are water:
// the client's physent switch has no case for them and would predict a wall.
float(float s) GS_ContentsSkin =
{
	if (s == CONTENT_WATER || s == -4 || s == -5 || s == CONTENT_LADDER)
		return s;
	if (s <= -9 && s >= -14)
		return CONTENT_WATER;
	return 0;
};

/*
  ---------------------------------------------------------------------------
  A door in a player's way.
  ---------------------------------------------------------------------------
*/
// P1690: who moved this door, for GS_DamageKnock's bank cause
void() GS_DoorCause =
{
	self.gs_kbp = self.gs_act;
	self.gs_kba = (self.gs_act.classname == "player") ? self.gs_act.bank_attempt : 0i;
	self.gs_kbb = (self.gs_act.classname == "player") ? SV_BankSourceTaint(self.gs_act) : 0;
};

// Doors, buttons and trains alike: the brush as a mover, before its own file does the rest.
void(float kind, float turning) GS_SpawnMover =
{
	setmodel(self, self.model);
	self.skin = 0;
	self.movetype = MOVETYPE_PUSH;
	self.gs_kind = kind;
	self.gs_rot = turning;
};

// P1690: a blocked door's damage knocks the player back, AG modes only (Lex);
// CS 1.6 and Source modes push nothing. Only a positive force is capped, so a "healer" (dmg -10000) throws the
// player toward the door at sv_maxvelocity -- the Half-Life ports' booster. A sliding door is moved back and the player
// restored before .blocked (WPhys_Push), so it applies at once, as HL does; a rotating door calls .blocked before either
// (WPhys_PushAngles), so its knock waits for the next PlayerPreThink (GS_KnockPost, like SV_VsVelPost). Recorded like
// trigger_setspeed; the activator's bank context taints like an output's.
void(entity e, vector add, entity bp, int ba, float bb) GS_KnockApply =
{
	local vector v;

	if (SV_MapMoveHeld(e))
		return;
	v = e.velocity + add;
	if (cvar("developer"))
		dprint(sprintf("goldsrc: knock %s %v -> %v\n", e.netname, e.velocity, v));
	SV_BankCauseAffect(e, bp, ba, bb);
	if (v_z > PM_NONJUMP_VEL && v_z > e.velocity_z)
		e.run_pushed = TRUE;
	e.velocity = v;
	SV_RecWarp(e, "speed");
};

void(entity pl) GS_DamageKnock =
{
	local float dmg, vol;
	local vector c, add;

	if (!self.gs_dmg || pl.classname != "player" || pl.movetype != MOVETYPE_WALK)
		return;
	if (substring(serverkey("*movementprofile"), 0, 3) != "ag-")
		return;
	dmg = (self.gs_dmg < 0) ? ceil(self.gs_dmg) : floor(self.gs_dmg);    // a player's damage is a whole number
	vol = pl.size_x * pl.size_y * pl.size_z;
	dmg = dmg * 5 * ((vol > 0) ? (32 * 32 * 72) / vol : 1);
	if (dmg > 1000)
		dmg = 1000;
	c = (self.gs_kind == GS_K_ROTDOOR) ? self.origin : (self.absmin + self.absmax) * 0.5;  // HL Center(): the hinge
	add = normalize(c - '0 0 10' - (pl.absmin + pl.absmax) * 0.5) * -dmg;
	if (self.gs_kind != GS_K_ROTDOOR)
	{
		GS_KnockApply(pl, add, self.gs_kbp, self.gs_kba, self.gs_kbb);
		return;
	}
	if (!pl.gs_knockon || pl.gs_knockattempt != pl.bank_attempt)
		pl.gs_knock = '0 0 0';
	else if (pl.gs_kbp != self.gs_kbp || pl.gs_kba != self.gs_kba || pl.gs_kbb != self.gs_kbb)
		SV_BankCauseAffect(pl, pl.gs_kbp, pl.gs_kba, pl.gs_kbb);  // review 2: the queued share's own cause
	pl.gs_knock = pl.gs_knock + add;
	pl.gs_knockon = TRUE;
	pl.gs_knockattempt = pl.bank_attempt;
	pl.gs_kbp = self.gs_kbp;
	pl.gs_kba = self.gs_kba;
	pl.gs_kbb = self.gs_kbb;
};

void(entity e) GS_KnockPost =
{
	if (!e.gs_knockon)
		return;
	e.gs_knockon = FALSE;
	if (e.gs_knockattempt == e.bank_attempt)    // not queued before !r into the new attempt
		GS_KnockApply(e, e.gs_knock, e.gs_kbp, e.gs_kba, e.gs_kbb);
	e.gs_knock = '0 0 0';
};

/*
  ---------------------------------------------------------------------------
  Studio models: sprites and trains that are models.
  ---------------------------------------------------------------------------
*/
float(string mdl) GS_StudioModel =
{
	return (strlen(mdl) > 4 && strtolower(substring(mdl, -4, 4)) == ".mdl");
};

void(entity e) GS_StudioVisibility =
{
	if ((e.gs_kind == GS_K_STUDIOSPRITE && !e.gs_state) || (e.rendermode && e.renderamt <= 0))
		e.effects = e.effects | EF_NODRAW;
	else
		e.effects = e.effects - (e.effects & EF_NODRAW);
};

void(entity e) GS_SetStudioModel =
{
	precache_model(e.model);
	setmodel(e, e.model);
	if (e.rendermode)
	{
		e.alpha = bound(0, e.renderamt, 255) / 255;
		if (e.rendermode == 5)
			e.effects = e.effects | EF_ADDITIVE;
		if (e.rendercolor != "")
			SV_BrushColour(e, e.rendercolor);
	}
	GS_StudioVisibility(e);
};

void() GS_SpawnStudioSprite =
{
	// A Studio model on an env_sprite is a point prop, not a billboard.
	// Leave the invisible BSP collision, if present, entirely to the map.
	self.movetype = MOVETYPE_NONE;
	self.solid = SOLID_NOT;
	self.gs_kind = GS_K_STUDIOSPRITE;
	self.gs_state = (self.targetname == "" || (self.spawnflags & GS_SF_SPRITE_STARTON));
	GS_SetStudioModel(self);
	gs_n_studiosprite = gs_n_studiosprite + 1;
	if (self.effects & EF_NODRAW)
		gs_n_studiohidden = gs_n_studiohidden + 1;
};

void() GS_SpawnTrain =
{
	if (self.gs_studio)
	{
		// Passable point trains need no pusher sweep. Noclip integrates
		// authored avelocity even when the train isn't following a route.
		self.solid = SOLID_NOT;
		self.movetype = MOVETYPE_NOCLIP;
		self.gs_kind = GS_K_TRAIN;
		GS_SetStudioModel(self);
		gs_n_studiotrain = gs_n_studiotrain + 1;
	}
	else
		GS_SpawnMover(GS_K_TRAIN, FALSE);
	Wagon_Spawn();
	gs_n_train = gs_n_train + 1;
};

/*
  ---------------------------------------------------------------------------
  Triggers: trigger_multiple / trigger_once, and the keys of the two
  triggers whose touch is the shared one (teleport, push).
  ---------------------------------------------------------------------------
*/
void(float once) GS_SpawnArea =
{
	self.angles = '0 0 0';
	SV_BindInvisibleBrush();
	self.movetype = MOVETYPE_NONE;
	GS_MessageInit(self);
	Thing_Area(once);
	self.gs_kind = GS_K_MULTIPLE;
	gs_n_trig = gs_n_trig + 1;
};

void() GS_TeleTouch =
{
	if (!Signal_Open(self.gs_master))
		return;
	trigger_teleport_touch();
};

// The teleport: the destination's angles, and no velocity (the shared touch's VelocityMode 1).
// Of its spawnflags only 2, "no clients", concerns a player.
void() GS_SpawnTeleport =
{
	self.spawnflags = self.spawnflags & 2;
	self.VelocityMode = 1;
	self.velocitymode = 0;
	self.angles = '0 0 0';
	trigger_teleport();
	if (wasfreed(self))
		return;
	if (self.gs_master != "")
		self.touch = GS_TeleTouch;
	self.gs_kind = GS_K_TELEPORT;
	gs_n_trig = gs_n_trig + 1;
};

// The push: direction from "angles", 1 is once-only, 2 starts off, and a use toggles it.
void() GS_SpawnPush =
{
	local float sf;

	sf = self.spawnflags;
	self.spawnflags = SF_TRIGGER_ALLOW_CLIENTS | ((sf & 1) ? SF_PUSH_ONCE : 0);
	self.StartDisabled = (sf & 2) ? 1 : 0;
	self.startdisabled = 0;
	self.pushdir = GS_DirAngles(self.angles);
	self.angles = '0 0 0';
	trigger_push();
	if (wasfreed(self))
		return;
	self.gs_kind = GS_K_PUSH;
	gs_n_trig = gs_n_trig + 1;
};

/*
  ---------------------------------------------------------------------------
  The point entities of the chain.
  ---------------------------------------------------------------------------
*/
// Its targets are every key the game has no member for: here, the ones no QC field took (gs_raw).
void() GS_SpawnManager =
{
	local string raw, k, out;
	local float p, pt, pn, n, i, j, best;

	raw = self.gs_raw;
	n = p = 0;
	while (n < 16)
	{
		pn = strstrofs(raw, "\n", p);
		if (pn < 0)
			break;
		pt = strstrofs(raw, "\t", p);
		k = substring(raw, p, pt - p);
		i = strstrofs(k, "#");          // Hammer's "name#2" for a second fire of one target
		if (i >= 0)
			k = substring(k, 0, i);
		gs_mm_name[n] = k;
		gs_mm_delay[n] = stof(substring(raw, pt + 1, pn - pt - 1));
		gs_mm_used[n] = FALSE;
		n = n + 1;
		p = pn + 1;
	}
	out = "";
	for (i = 0; i < n; i = i + 1)
	{
		best = -1;
		for (j = 0; j < n; j = j + 1)
		{
			if (gs_mm_used[j])
				continue;
			if (best < 0)
				best = j;
			else if (gs_mm_delay[j] < gs_mm_delay[best])
				best = j;
		}
		gs_mm_used[best] = TRUE;
		out = strcat(out, gs_mm_name[best], "\t", sprintf("%.9g", gs_mm_delay[best]), "\n");
	}
	self.gs_list = out;
	self.gs_n = n;
	self.gs_kind = GS_K_MANAGER;
};

/*
  ---------------------------------------------------------------------------
  Use: one entity receiving one fire.
  ---------------------------------------------------------------------------
*/
void(entity t, entity act, entity caller, float ut, float val) GS_Use =
{
	local float k;
	local entity e;

	k = t.gs_kind;
	if (!k)
	{
		// re-created after the lump by the shared code, so they carry no kind
		if (t.classname == "game_text")
			SV_MapText(t, act);
		else if (t.classname == "env_fade")
			SV_MapFade(t, act, FALSE);
		else if (t.classname == "env_shake")
			SV_MapShake(t, t.amplitude);
		return;
	}
	if (k == GS_K_RELAY)
	{
		Signal_From(t, t, t.gs_ut, 0);
		if (t.spawnflags & 1)
			GS_Remove(t);
	}
	else if (k == GS_K_MANAGER)
		Signal_Play(t, act);
	else if (k == GS_K_CHANGETARGET)
	{
		e = find(world, targetname, t.target);
		if (e)
		if (vbsp_mapedit_ok)	// P1655 review: held on a lobby, as Source's retarget is
			e.target = t.gs_newtarget;
	}
	else if (k == GS_K_COUNTER)
		Signal_Count(t, act, ut, val);
	else if (k == GS_K_COUNTERSET)
	{
		if (!Signal_Open(t.gs_master))
			return;
		Signal_From(t, act, GS_SET, t.frags);
		if (t.spawnflags & 1)
			GS_Remove(t);
	}
	else if (k == GS_K_ENVGLOBAL)
		Signal_Global(t);
	else if (k == GS_K_MULTISOURCE)
		Signal_Input(t, act, caller);
	else if (k == GS_K_WALLTOGGLE)
		Thing_Wall(t, ut);
	else if (k == GS_K_DOOR || k == GS_K_ROTDOOR)
		Leaf_Use(t, act);
	else if (k == GS_K_BUTTON)
		Knob_Use(t, act);
	else if (k == GS_K_BTARGET)
		Knob_Lamp(t, act, ut);
	else if (k == GS_K_TRAIN)
		Wagon_Use(t);
	else if (k == GS_K_STUDIOSPRITE)
	{
		if (Signal_Changes(ut, t.gs_state))
		{
			t.gs_state = !t.gs_state;
			GS_StudioVisibility(t);
		}
	}
	else if (k == GS_K_BREAKABLE)
		Thing_Break(t);
	else if (k == GS_K_PUSH)
		SV_IOEnable(t, SV_Key2(t.StartDisabled, t.startdisabled));     // a use toggles a trigger
};

// The game's shot (SV_ShootFrame) as damage to a func_button, button_target or func_breakable.
void(entity t, entity att, float dmg) GS_Damage =
{
	if (t.gs_dead)
		return;
	if (t.gs_kind == GS_K_BTARGET)
	{
		Knob_Lamp(t, att, GS_TOGGLE);
		return;
	}
	if (t.gs_kind == GS_K_BREAKABLE)
	{
		if (t.spawnflags & GS_SF_BREAK_TRIGGERONLY)
			return;
		t.health = t.health - dmg;
		if (t.health <= 0)
			Thing_Break(t);
		return;
	}
	// a button with health is shot, not used; it answers as a touch button would
	if (t.gs_kind != GS_K_BUTTON || t.health <= 0)
		return;
	Knob_Shot(t, att);
};

/*
  What the use key reaches: the usable entity within 64 units that sits deepest in the view cone
  (dot over 0.7 against the nearest point of its box).  No line of sight is asked for.
  A later patch that times runs off the community KZ buttons hooks here: `best` is a func_button
  whose .target is "counter_start" or "counter_off" and pl is the player.
*/
float(entity e) GS_Usable =
{
	if (e.gs_dead)
		return FALSE;
	if (e.gs_kind == GS_K_BUTTON)
		return !(e.spawnflags & GS_SF_BUTTON_TOUCH) && e.health <= 0;
	if (e.gs_kind == GS_K_BTARGET)
		return (e.spawnflags & 1);
	if (e.gs_kind == GS_K_DOOR || e.gs_kind == GS_K_ROTDOOR)
		return (e.spawnflags & GS_SF_DOOR_USEONLY);
	return FALSE;
};

/*
  ---------------------------------------------------------------------------
  The hooks.
  ---------------------------------------------------------------------------
*/
float(string key, string value) GS_UnknownKey =
{
	local float v;

	if (value == "")
		return TRUE;
	if (key == "x" || key == "y" || key == "effect")
		return FALSE;               // game_text's, which the shared hook keeps
	if (key == "master")        { self.gs_master = strcat(value); return TRUE; }
	if (key == "killtarget")    { self.gs_killtarget = strcat(value); return TRUE; }
	if (key == "globalstate")   { self.gs_gstate = strcat(value); return TRUE; }
	if (key == "m_iszNewTarget"){ self.gs_newtarget = strcat(value); return TRUE; }
	if (key == "delay")         { self.gs_delay = stof(value); return TRUE; }
	if (key == "dmg")           { self.gs_dmg = stof(value); return TRUE; }
	if (key == "triggermode")   { self.gs_tmode = stof(value); return TRUE; }
	if (key == "initialstate")  { self.gs_istate = stof(value); return TRUE; }
	if (key == "material")      { self.gs_mat = stof(value); return TRUE; }
	if (key == "triggerstate")
	{
		v = stof(value);
		self.gs_ut = (v == 0) ? GS_OFF : ((v == 2) ? GS_TOGGLE : GS_ON);
		return TRUE;
	}
	self.gs_raw = strcat(self.gs_raw, key, "\t", value, "\n");
	return TRUE;
};

float() GS_Spawn =
{
	local string cn;
	local float brush, s;

	cn = self.classname;
	if (cn == "worldspawn")
	{
		gs_n_ladder = gs_n_liquid = gs_n_door = gs_n_button = gs_n_train = gs_n_trig = gs_n_logic = 0;
		gs_n_studiosprite = gs_n_studiohidden = gs_n_studiotrain = 0;
		self.gs_raw = "";
		return FALSE;
	}
	if (self.spawnflags & GS_SF_NOTINDM)
	{
		remove(self);
		return TRUE;
	}
	brush = (substring(self.model, 0, 1) == "*");

	if (!brush)
	{
		if (cn == "env_sprite" || (cn == "func_train" && (self.spawnflags & GS_SF_TRAIN_PASSABLE)))
		if (GS_StudioModel(self.model))
		{
			self.gs_raw = "";
			if (cn == "env_sprite")
				GS_SpawnStudioSprite();
			else
			{
				self.gs_studio = TRUE;
				GS_SpawnTrain();
			}
			return TRUE;
		}
		if (cn == "multi_manager")              GS_SpawnManager();
		else if (cn == "trigger_relay")         self.gs_kind = GS_K_RELAY;
		else if (cn == "trigger_auto")          self.gs_kind = GS_K_AUTO;
		else if (cn == "multisource")           self.gs_kind = GS_K_MULTISOURCE;
		else if (cn == "trigger_changetarget")  self.gs_kind = GS_K_CHANGETARGET;
		else if (cn == "game_counter_set")      self.gs_kind = GS_K_COUNTERSET;
		else if (cn == "game_counter")
		{
			self.gs_init = self.frags;
			self.gs_kind = GS_K_COUNTER;
		}
		else if (cn == "env_global")
		{
			if (self.gs_gstate == "")
			{
				remove(self);
				return TRUE;
			}
			if (self.spawnflags & 1)
			if (!GS_GlobalFind(self.gs_gstate))
				GS_GlobalSet(self.gs_gstate, self.gs_istate);
			self.gs_kind = GS_K_ENVGLOBAL;
		}
		else if (cn == "path_corner")
		{
			// kept for func_train's find(); it does nothing by itself
			self.solid = SOLID_NOT;
			self.gs_raw = "";
			return TRUE;
		}
		else
		{
			self.gs_raw = "";
			return FALSE;
		}
		self.solid = SOLID_NOT;
		self.movetype = MOVETYPE_NONE;
		self.gs_raw = "";
		gs_n_logic = gs_n_logic + 1;
		return TRUE;
	}

	self.gs_raw = "";
	s = GS_ContentsSkin(self.skin);
	if (cn == "func_ladder")
		GS_SpawnContents(CONTENT_LADDER);
	else if (cn == "func_water" || cn == "func_illusionary" ||
	         ((cn == "func_door" || cn == "func_door_rotating") && self.skin != 0))
	{
		// A door with a skin is "special contents", never solid
		if (s)
			GS_SpawnContents(s);
		else if (cn == "func_illusionary")
		{
			if (self.skin != -1)
				self.skin = 0;      // a skin the client has no case for would predict solid
			return FALSE;           // the shared non-solid list
		}
		else
		{
			setmodel(self, self.model);
			self.skin = 0;
			self.angles = '0 0 0';
			self.movetype = MOVETYPE_NONE;
			self.solid = SOLID_NOT;
		}
	}
	else if (cn == "func_door" || cn == "func_door_rotating")
	{
		GS_SpawnMover((cn == "func_door") ? GS_K_DOOR : GS_K_ROTDOOR, cn != "func_door");
		Leaf_Spawn(self.gs_rot);
		gs_n_door = gs_n_door + 1;
	}
	else if (cn == "func_button" || cn == "func_rot_button")
	{
		GS_SpawnMover(GS_K_BUTTON, cn != "func_button");
		Knob_Spawn(self.gs_rot);
		gs_n_button = gs_n_button + 1;
	}
	else if (cn == "func_train")            GS_SpawnTrain();
	else if (cn == "trigger_multiple")      GS_SpawnArea(FALSE);
	else if (cn == "trigger_once")          GS_SpawnArea(TRUE);
	else if (cn == "trigger_teleport")      GS_SpawnTeleport();
	else if (cn == "trigger_push")          GS_SpawnPush();
	else if (cn == "button_target")
	{
		self.skin = 0;
		func_wall();
		self.frame = (self.spawnflags & 2) ? 1 : 0;
		self.gs_kind = GS_K_BTARGET;
	}
	else if (cn == "func_wall_toggle")
	{
		self.skin = 0;
		func_wall_toggle();
		self.gs_kind = GS_K_WALLTOGGLE;
	}
	else if (cn == "func_breakable")
	{
		self.skin = 0;
		SV_SpawnBreakable();
		self.gs_kind = GS_K_BREAKABLE;
		if (!(self.spawnflags & GS_SF_BREAK_TRIGGERONLY))
		if (self.spawnflags & (GS_SF_BREAK_TOUCH | GS_SF_BREAK_PRESSURE))
			self.touch = Thing_BreakTouch;
	}
	else if (cn == "func_conveyor")
	{
		// The conveyor: direction from "angles"; the shared spawn reads Source's movedir
		self.skin = 0;
		self.movedir = GS_DirAngles(self.angles);
		func_conveyor();
	}
	else if (cn == "func_friction" || cn == "func_monsterclip")
		remove(self);               // a friction trigger and a monsters-only clip: nothing a player meets
	else
	{
		// the shared spawn or catch-all; a solid brush's skin is not contents in this game
		self.skin = 0;
		return FALSE;
	}
	return TRUE;
};

/*
  ---------------------------------------------------------------------------
  The test driver, in check builds only (fteqcc -DGS_TEST; the shipped progs
  have none of it).  `+set gs_test <file>` names a script in the gamedir (data/
  first): one command a line, run from the first frame of a GoldSrc map.  It
  moves a bot client through the server's own command path (SV_RunCmd) or the
  mover alone (`phys`), so an arm needs no game client.  Prints "GSTEST ...".
  ---------------------------------------------------------------------------
*/
#ifdef GS_TEST
void() ClientConnect;
void() PutClientInServer;
__uint(vector pos, optional float worldonly) pointcontentsmask = #0;

entity gs_bot;
filestream gs_tf;
float gs_tsleep, gs_tblank;

void(entity e) GS_TestEnt =
{
	print(sprintf("GSTEST ent #%g %s '%s' %s org %v ang %v", num_for_edict(e), e.classname, e.targetname,
	              e.model, e.origin, e.angles));
	print(sprintf(" vel %v avel %v absmin %v absmax %v\n", e.velocity, e.avelocity, e.absmin, e.absmax));
	print(sprintf("GSTEST     solid %g mt %g fx %g skin %g alpha %g frame %g flags %g\n", e.solid, e.movetype,
	              e.effects, e.skin, e.alpha, e.frame, e.spawnflags));
	print(sprintf("GSTEST     kind %g state %g wait %g frags %g health %g target '%s' think-in %g\n",
	              e.gs_kind, e.gs_state, e.wait, e.frags, e.health, e.target,
	              e.nextthink - ((e.movetype == MOVETYPE_PUSH) ? e.ltime : time)));
};

void(float n, float ms) GS_TestPhys =
{
	local float i;
	local entity o;

	o = self;
	self = gs_bot;
	for (i = 0; i < n; i = i + 1)
	{
		input_timelength = ms * 0.001;
		input_angles = gs_bot.v_angle;
		input_movevalues = gs_bot.movement;
		input_buttons = gs_bot.button2 ? 2 : 0;
		input_impulse = 0;
		runstandardplayerphysics(gs_bot);
	}
	self = o;
};

void(vector p, float pitch, float yaw) GS_TestPlace =
{
	setorigin(gs_bot, p);
	gs_bot.velocity = '0 0 0';
	gs_bot.v_angle = [pitch, yaw, 0];
	gs_bot.angles = [0, yaw, 0];
	gs_bot.flags = gs_bot.flags - (gs_bot.flags & FL_ONGROUND);
};

// Every func_ladder: stand where the hull meets the brush and nothing else (a grid of spots on its
// four sides), press forward against it and report the best rise.  "touch" counts those spots.
void(float pitch) GS_TestLadders =
{
	local entity l;
	local vector p, c, h;
	local float d, yaw, dz, best, touch, n, ok, ntouch, i, k, lat, dist, wasskin;

	n = ok = ntouch = 0;
	for (l = find(world, classname, "func_ladder"); l; l = find(l, classname, "func_ladder"))
	{
		n = n + 1;
		best = -9999;
		touch = 0;
		c = (l.absmin + l.absmax) * 0.5;
		h = (l.absmax - l.absmin) * 0.5;
		for (k = 0; k < 216 && best < 24; k = k + 1)
		{
			d = k & 3;
			i = floor(k / 4) % 6;                           // the hull 0.25 to 7 units into the brush (absmax is a unit out)
			dist = (i == 0) ? 14.75 : ((i == 1) ? 14.5 : ((i == 2) ? 14 : ((i == 3) ? 13 : ((i == 4) ? 11 : 8))));
			lat = (floor(k / 24) % 3) * 0.6 - 0.6;          // along the face: -0.6, 0, 0.6 of the half width
			p = c;
			p_z = c_z + ((floor(k / 72) % 3) * 0.5 - 0.5) * max(0, h_z - 40);
			if (d == 0)      { p_x = l.absmax_x + dist; p_y = c_y + lat * h_y; yaw = 180; }
			else if (d == 1) { p_x = l.absmin_x - dist; p_y = c_y + lat * h_y; yaw = 0; }
			else if (d == 2) { p_y = l.absmax_y + dist; p_x = c_x + lat * h_x; yaw = 270; }
			else             { p_y = l.absmin_y - dist; p_x = c_x + lat * h_x; yaw = 90; }
			tracebox(p, gs_bot.mins, gs_bot.maxs, p, MOVE_NOMONSTERS, gs_bot);
			if (trace_startsolid)
				continue;
			wasskin = l.skin;
			l.skin = 0;                                 // solid: does the hull meet this brush?
			tracebox(p, gs_bot.mins, gs_bot.maxs, p, MOVE_NOMONSTERS, gs_bot);
			l.skin = wasskin;
			if (!trace_startsolid)
				continue;
			touch = touch + 1;
			GS_TestPlace(p, pitch, yaw);
			gs_bot.movement = '400 0 0';
			gs_bot.button2 = 0;
			// the best rise within 0.32 s: past the top the body walks off, into whatever is there
			for (i = 0; i < 20; i = i + 1)
			{
				GS_TestPhys(1, 16);
				dz = gs_bot.origin_z - p_z;
				if (dz > best)
					best = dz;
				if (dz >= 24 || vlen(gs_bot.origin - p) > 200)
					break;
			}
		}
		if (touch) ntouch = ntouch + 1;
		if (best >= 24) ok = ok + 1;
		print(sprintf("GSTEST ladder %s skin %g size %v touch %g rise %.1f\n", l.model, l.skin, l.size, touch, best));
	}
	gs_bot.movement = '0 0 0';
	print(sprintf("GSTEST ladders pitch %g: %g of %g climbed (%g could be touched)\n", pitch, ok, n, ntouch));
};

// Every liquid brush: a spot inside it where the hull fits, the water level the mover reads there,
// and the upward speed holding jump gives (water 100, slime 80, lava 50).
void() GS_TestWaters =
{
	local entity w;
	local vector p, lo, hi;
	local float k, n, ok, lvl, vz, spots;

	n = ok = 0;
	for (w = nextent(world); w; w = nextent(w))
	{
		if (w.gs_kind != GS_K_LIQUID)
			continue;
		n = n + 1;
		lvl = spots = 0;
		vz = -9999;
		lo = w.absmin + '2 2 2';
		hi = w.absmax - '2 2 2';
		for (k = 0; k < 75 && lvl < 2; k = k + 1)
		{
			p_x = lo_x + (hi_x - lo_x) * ((k % 5) + 0.5) * 0.2;
			p_y = lo_y + (hi_y - lo_y) * ((floor(k / 5) % 5) + 0.5) * 0.2;
			p_z = lo_z + (hi_z - lo_z) * (floor(k / 25) + 0.5) / 3;
			tracebox(p, gs_bot.mins, gs_bot.maxs, p, MOVE_NOMONSTERS, gs_bot);
			if (trace_startsolid)
				continue;
			spots = spots + 1;
			GS_TestPlace(p, 0, 0);
			gs_bot.movement = '0 0 0';
			gs_bot.button2 = 1;
			GS_TestPhys(5, 16);
			if (gs_bot.waterlevel > lvl)
			{
				lvl = gs_bot.waterlevel;
				vz = gs_bot.velocity_z;
			}
		}
		if (lvl >= 2) ok = ok + 1;
		print(sprintf("GSTEST water %s %s skin %g size %v spots %g level %g jump-vz %.1f\n", w.classname, w.model,
		              w.skin, w.size, spots, lvl, vz));
	}
	gs_bot.button2 = 0;
	print(sprintf("GSTEST waters: %g of %g swim (level 2 or 3 reached)\n", ok, n));
};

// Every unnamed solid func_door: stand on it (where the hull fits) and see that the touch starts it.
void() GS_TestDoors =
{
	local entity d;
	local vector p;
	local float n, stood, went, i;

	n = stood = went = 0;
	for (d = find(world, classname, "func_door"); d; d = find(d, classname, "func_door"))
	{
		if (d.gs_kind != GS_K_DOOR || d.targetname != "" || d.solid != SOLID_BSP)
			continue;
		if (d.spawnflags & GS_SF_DOOR_USEONLY)
			continue;
		n = n + 1;
		if (d.gs_state != GS_REST)
			continue;
		p = (d.absmin + d.absmax) * 0.5;
		p_z = d.absmax_z - 1 + 36.5;
		tracebox(p, gs_bot.mins, gs_bot.maxs, p, MOVE_NORMAL, gs_bot);
		if (trace_startsolid)
			continue;
		GS_TestPlace(p, 0, 0);
		gs_bot.movement = '0 0 0';
		for (i = 0; i < 30 && d.gs_state == GS_REST; i = i + 1)
		{
			GS_TestPhys(1, 16);
			if (gs_bot.flags & FL_ONGROUND)
				break;
		}
		// a shaped door's box centre can be air: only a body that came to rest on this door counts
		if (d.gs_state == GS_REST)
		if (!(gs_bot.flags & FL_ONGROUND) || gs_bot.groundentity != d)
			continue;
		stood = stood + 1;
		if (d.gs_state == GS_GOING_OUT || d.gs_state == GS_OUT)
			went = went + 1;
		else if (stood - went <= 5)
			print(sprintf("GSTEST door-nostart %s size %v body %v on %s %s (ground %g)\n", d.model, d.size,
			              gs_bot.origin - p, gs_bot.groundentity.classname, gs_bot.groundentity.model,
			              (gs_bot.flags & FL_ONGROUND) != 0));
	}
	print(sprintf("GSTEST doors: %g touch doors, stood on %g, %g started\n", n, stood, went));
};

// Every func_breakable that breaks when run into (spawnflag 2): drop the body onto it from 100 units up,
// which lands at about 400 u/s -- 4 as damage -- so the ones with health over 4 must survive.
void() GS_TestBreaks =
{
	local entity b, nx;
	local vector p;
	local float n, hit, broke, held, i, hp;

	n = hit = broke = held = 0;
	b = find(world, classname, "func_breakable");
	while (b)
	{
		nx = find(b, classname, "func_breakable");
		if (b.gs_kind == GS_K_BREAKABLE && !b.gs_dead)
		if ((b.spawnflags & GS_SF_BREAK_TOUCH) && !(b.spawnflags & GS_SF_BREAK_TRIGGERONLY))
		{
			n = n + 1;
			hp = b.health;
			p = (b.absmin + b.absmax) * 0.5;
			p_z = b.absmax_z - 1 + 36 + 100;
			tracebox(p, gs_bot.mins, gs_bot.maxs, p - '0 0 99', MOVE_NORMAL, gs_bot);
			if (!trace_startsolid && trace_fraction == 1)
			{
				GS_TestPlace(p, 0, 0);
				gs_bot.movement = '0 0 0';
				for (i = 0; i < 40 && !b.gs_dead; i = i + 1)
				{
					GS_TestPhys(1, 16);
					if (gs_bot.flags & FL_ONGROUND)
						break;
				}
				if (b.gs_dead || gs_bot.groundentity == b)
				{
					hit = hit + 1;
					if (b.gs_dead) broke = broke + 1;
					else if (hp > 4 || b.gs_mat == GS_MAT_UNBREAKABLE || !vbsp_mapedit_ok) held = held + 1;
					else print(sprintf("GSTEST break-miss %s health %g mat %g\n", b.model, hp, b.gs_mat));
				}
			}
		}
		b = nx;
	}
	print(sprintf("GSTEST breaks: %g touch breakables, landed on %g, %g broke, %g rightly held\n", n, hit, broke, held));
};

// Fire every targetname once: no gameplay meaning, it runs each entity's use path for the error log.
.float gs_tfired;
void() GS_TestFireAll =
{
	local entity e;
	local float n;
	local string nm;

	n = 0;
	for (e = nextent(world); e; e = nextent(e))
	{
		if (e.targetname == "" || e.gs_dead || e.gs_tfired || e == gs_bot)
			continue;
		if (find(world, targetname, e.targetname) != e)
			continue;
		e.gs_tfired = TRUE;
		nm = e.targetname;
		Signal_Send(nm, gs_bot, world, GS_TOGGLE, 0);
		n = n + 1;
	}
	print(sprintf("GSTEST fireall: %g names fired\n", n));
};

void(string c, string a1, string a2, string a3, string a4, string a5) GS_TestCmd =
{
	local entity e, o;
	local vector p;
	local float n;
	local string ln;

	if (c == "bot")
	{
		if (!gs_bot)
		{
			gs_bot = spawnclient();
			if (gs_bot)
			{
				forceinfokey(gs_bot, "name", "gsbot");
				o = self; self = gs_bot; ClientConnect(); PutClientInServer(); self = o;
			}
		}
		print(sprintf("GSTEST bot #%g org %v mins %v maxs %v mt %g\n", num_for_edict(gs_bot), gs_bot.origin,
		              gs_bot.mins, gs_bot.maxs, gs_bot.movetype));
		return;
	}
	if (c == "ent" || c == "entc" || c == "entm")
	{
		n = stof(a2) ? stof(a2) : 8;
		for (e = nextent(world); e && n > 0; e = nextent(e))
		{
			if (c == "ent") { if (strcmp(e.targetname, a1)) continue; }
			else if (c == "entc") { if (strcmp(e.classname, a1)) continue; }
			else if (strcmp(e.model, a1)) continue;
			GS_TestEnt(e);
			n = n - 1;
		}
		return;
	}
	if (c == "fire")
	{
		Signal_Send(a1, gs_bot, world, (a2 != "") ? stof(a2) : GS_TOGGLE, 0);
		print(sprintf("GSTEST fire '%s' t %.3f\n", a1, time));
		return;
	}
	if (c == "pc")
	{
		p = [stof(a1), stof(a2), stof(a3)];
		n = -1;
		if (checkbuiltin(pointcontentsmask))
			n = (float)pointcontentsmask(p, FALSE);
		print(sprintf("GSTEST pc %v world %g mask %g\n", p, pointcontents(p), n));
		return;
	}
	if (c == "globals")
	{
		for (e = find(world, classname, "gs_global"); e; e = find(e, classname, "gs_global"))
			print(sprintf("GSTEST global '%s' %g\n", e.netname, e.gs_state));
		return;
	}
	if (c == "states")              // one line: which entities of a class are solid, and their mover state
	{
		ln = "";
		for (e = find(world, classname, a1); e; e = find(e, classname, a1))
		{
			ln = strcat(ln, " ", (e.targetname != "") ? e.targetname : e.model, "=", ftos(e.solid != SOLID_NOT),
			            "/", ftos(e.gs_state));
			if (a2 != "")
				ln = strcat(ln, "@", sprintf("%v", e.origin));
		}
		print(sprintf("GSTEST states %s t %.3f:%s\n", a1, time, ln));
		return;
	}
	if (c == "setskin")
	{
		for (e = find(world, classname, a1); e; e = find(e, classname, a1))
			e.skin = stof(a2);
		return;
	}
	if (c == "velmode")             // control: 0 is what the shared teleport did with these maps before
	{
		for (e = find(world, classname, "trigger_teleport"); e; e = find(e, classname, "trigger_teleport"))
			e.VelocityMode = stof(a1);
		return;
	}
	if (c == "census") { SV_CensusPrint(); return; }
	if (c == "time") { print(sprintf("GSTEST time %.3f %s\n", time, a1)); return; }
	if (!gs_bot)
	{
		print(sprintf("GSTEST %s: no bot\n", c));
		return;
	}
	if (c == "at")          GS_TestPlace([stof(a1), stof(a2), stof(a3)], stof(a4), stof(a5));
	else if (c == "shoot")                          // the shot's damage at every entity of a targetname or model
	{
		for (e = nextent(world); e; e = nextent(e))
			if (!strcmp(e.targetname, a1) || !strcmp(e.model, a1))
				SV_EntityDamage(e, gs_bot, stof(a2));
	}
	else if (c == "move")   { gs_bot.movement = [stof(a1), stof(a2), stof(a3)]; gs_bot.button2 = stof(a4); }
	else if (c == "phys")   GS_TestPhys(stof(a1), stof(a2));
	else if (c == "use")    Thing_UseKey(gs_bot);
	else if (c == "ladders") GS_TestLadders(stof(a1));
	else if (c == "waters") GS_TestWaters();
	else if (c == "doors")  GS_TestDoors();
	else if (c == "breaks") GS_TestBreaks();
	else if (c == "fireall") GS_TestFireAll();
	else if (c == "pos")
		print(sprintf("GSTEST pos %s t %.3f org %v vel %v ground %g water %g/%g\n", a1, time, gs_bot.origin,
		              gs_bot.velocity, (gs_bot.flags & FL_ONGROUND) != 0, gs_bot.waterlevel, gs_bot.watertype));
	else
		print(sprintf("GSTEST unknown command '%s'\n", c));
};

void() GS_TestThink =
{
	local string ln, c;
	local float n;

	self.nextthink = time + 0.001;
	if (time < gs_tsleep)
		return;
	while (gs_tblank < 64)
	{
		ln = fgets(gs_tf);
		n = tokenize(ln);
		if (!n)
		{
			gs_tblank = gs_tblank + 1;      // a run of blank reads is the end of the file
			continue;
		}
		gs_tblank = 0;
		c = argv(0);
		if (substring(c, 0, 1) == "#")
			continue;
		if (c == "sleep")
		{
			gs_tsleep = time + stof(argv(1));
			return;
		}
		if (c == "quit")
		{
			localcmd("quit\n");
			break;
		}
		GS_TestCmd(c, argv(1), argv(2), argv(3), argv(4), argv(5));
	}
	fclose(gs_tf);
	print("GSTEST end\n");
	remove(self);
};

void() GS_TestStart =
{
	local entity e;

	gs_bot = world;
	gs_tsleep = gs_tblank = 0;
	if (cvar_string("gs_test") == "")
		return;
	gs_tf = fopen(cvar_string("gs_test"), FILE_READ);
	if (gs_tf < 0)
	{
		print(sprintf("GSTEST cannot open '%s'\n", cvar_string("gs_test")));
		return;
	}
	print(sprintf("GSTEST begin %s on %s\n", cvar_string("gs_test"), mapname));
	e = spawn();
	e.classname = "gs_test";
	e.think = GS_TestThink;
	e.nextthink = time + 0.1;
};
#endif

void(entity pl) GS_PlayerUse = { Thing_UseKey(pl); };

void() GS_MapStart =
{
	local entity e;

	for (e = nextent(world); e; e = nextent(e))
	{
		if (e.gs_kind == GS_K_MULTISOURCE)
			Signal_Listen(e);
		else if (e.gs_kind == GS_K_TRAIN)
			Wagon_Start(e);
		else if (e.gs_kind == GS_K_AUTO)
		{
			e.think = Signal_Auto;
			e.nextthink = time + 0.1;
		}
	}
	print(sprintf("goldsrc: %g ladders, %g liquid volumes, %g doors, %g buttons, %g trains, %g triggers, %g logic entities\n",
	              gs_n_ladder, gs_n_liquid, gs_n_door, gs_n_button, gs_n_train, gs_n_trig, gs_n_logic));
	if (gs_n_studiosprite || gs_n_studiotrain)
		dprint(sprintf("goldsrc: Studio models: %g sprites (%g initially hidden), %g trains\n",
		               gs_n_studiosprite, gs_n_studiohidden, gs_n_studiotrain));
#ifdef GS_TEST
	GS_TestStart();
#endif
};
