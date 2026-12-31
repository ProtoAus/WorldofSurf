// Six small pieces of map logic, each a function or a few:
//   Press_  a button gets an order, is pressed by hand, or is shot
//   Shove_  an area pushes a player, once or for as long as they are inside
//   Relay_  a relay passes an order on, then may be deaf for a while
//   Panel_  the keys of a player who holds a control panel
//   Stare_  an area that waits until a player has looked at a thing long enough
//   Maker_  a thing that makes copies, by itself if the mapper wants it
//   Hop_    how long ago a player first stood on a sinking block
// Announcing something runs whatever is hooked up to it at once, so all that
// has to be settled is settled before the call.

// ---------------------------------------------------------------- buttons

// TRUE while the button is on its way in or out.
float(entity b) Press_Moving =
{
	if (b.vbsp_mv_state == TS_GOING_UP || b.vbsp_mv_state == TS_GOING_DOWN)
		return TRUE;
	return FALSE;
};

// An order from the map. how: 1 press, 2 go in, 3 come out.
void(entity b, entity who, float how) Press_Order =
{
	local float st, goin, goout;

	if (b.vbsp_mv_kind != MVK_BUTTON)
		return;
	if (b.vbsp_mv_locked)
		return;

	st = b.vbsp_mv_state;
	goin = FALSE;
	goout = FALSE;
	if (how == 1)
	{
		if (st == TS_AT_BOTTOM)
			goin = TRUE;
		else if (st == TS_AT_TOP)
			goout = TRUE;
	}
	else if (how == 2)
	{
		if (st == TS_AT_BOTTOM || st == TS_GOING_DOWN)
			goin = TRUE;
	}
	else if (how == 3)
	{
		if (st == TS_AT_TOP || st == TS_GOING_UP)
			goout = TRUE;
	}
	if (!goin && !goout)
		return;

	b.vbsp_mv_act = who;
	if (goin)
		SV_ButtonActivate1(b);
	else
		SV_ButtonReturn1(b);
};

// A player pressed it.
void(entity b, entity who) Press_Hand =
{
	if (Press_Moving(b))
		return;
	if (b.vbsp_mv_locked)
	{
		SV_MoverOnUseLocked(b, who);
		return;
	}

	// noted even if the button then stays where it is
	b.vbsp_mv_act = who;
	if (b.vbsp_mv_state == TS_AT_BOTTOM)
	{
		SV_FireOutput(b, "OnPressed", who);
		SV_ButtonActivate1(b);
	}
	else if (b.spawnflags & 32)
	{
		SV_FireOutput(b, "OnPressed", who);
		SV_ButtonReturn1(b);
	}
};

// It was shot.
void(entity b, entity who) Press_Shot =
{
	local float goout;

	if (!(b.spawnflags & 512) && b.health == 0)
		return;
	if (Press_Moving(b))
		return;

	// where it goes is settled here, before anything is announced
	goout = FALSE;
	if (b.vbsp_mv_state == TS_AT_TOP)
	{
		if (!(b.spawnflags & 32) || b.vbsp_mv_stay)
			return;
		goout = TRUE;
	}

	SV_FireOutput(b, "OnDamaged", who);
	// the announcement may have locked or unlocked it
	if (b.vbsp_mv_locked)
		return;

	b.vbsp_mv_act = who;
	SV_FireOutput(b, "OnPressed", who);
	if (goout)
		SV_ButtonReturn1(b);
	else
		SV_ButtonActivate1(b);
};

// ---------------------------------------------------------------- pushes

// Take the player off the ground and note that a push did it.
void(entity pl) Shove_Lift =
{
	pl.flags = pl.flags - (pl.flags & FL_ONGROUND);
	pl.run_pushlift = TRUE;
};

// The area t pushes the player pl. bp, ba and bb are only passed on.
void(entity t, entity pl, entity bp, int ba, float bb) Shove_Give =
{
	local vector dir, push;
	local float spd;

	makevectors(t.pushdir);
	dir = v_forward;
	spd = SV_Key2(t.speed, t.Speed);
	if (spd == 0)
		spd = 100;
	push = dir * spd;

	if (t.spawnflags & 128)
	{
		// one kick; here the direction decides about lifting, not the push
		if (dir_z > 0)
		{
			if (pl.flags & FL_ONGROUND)
				SV_BankCauseAffect(pl, bp, ba, bb);
			Shove_Lift(pl);
		}

		push = SV_ClampImpulse(push);
		if (push != '0 0 0')
			SV_BankCauseAffect(pl, bp, ba, bb);
		pl.velocity = pl.velocity + push;
		pl.run_pushed = TRUE;
		SV_RecWarp(pl, "push");

		// the area is used up
		t.touch = SUB_Null;
		t.solid = SOLID_NOT;
		return;
	}

	// steady push: add to what another area gave in this same command
	if (pl.run_basevel_armed)
		push = push + pl.run_basevel;
	SV_BankCauseAffect(pl, bp, ba, bb);
	if (push_z > 0 && (pl.flags & FL_ONGROUND))
	{
		Shove_Lift(pl);
		setorigin(pl, pl.origin + '0 0 1');
		SV_RecWarp(pl, "lift");
	}
	pl.run_basevel = push;
	pl.run_basevel_armed = TRUE;
};

// ---------------------------------------------------------------- relay

// The longest delay among the "ontrigger" hook-ups of r, at least 0.
float(entity r) Relay_Slowest =
{
	local entity e;
	local float slow;

	slow = 0;
	e = r.vbsp_io_out;
	while (e != world)
	{
		if (e.vbsp_io_name == "ontrigger" && e.vbsp_io_delay > slow)
			slow = e.vbsp_io_delay;
		e = e.vbsp_io_next;
	}
	return slow;
};

// Pass an order on: announce name with the value val.
void(entity r, entity who, string name, string val) Relay_Pass =
{
	if (SV_Key2(r.StartDisabled, r.startdisabled))
		return;
	if (r.vbsp_relay_wait)
		return;

	// switch off or deafen first: the relay may be hooked up to itself
	if (r.spawnflags & 1)
	{
		SV_IOEnable(r, FALSE);
	}
	else if (!(r.spawnflags & 2))
	{
		r.vbsp_relay_wait = TRUE;
		r.think = SV_RelayRefireThink;
		r.nextthink = time + Relay_Slowest(r) + 0.001;
	}

	vbsp_io_value = val;
	SV_FireOutput(r, name, who);
};

// ---------------------------------------------------------------- control panel

// TRUE if there is no living, connected player any more.
float(entity pl) Panel_Gone =
{
	if (pl == world)
		return TRUE;
	if (wasfreed(pl))
		return TRUE;
	if (pl.classname != "player" || pl.health <= 0)
		return TRUE;
	if (clienttype(pl) == CLIENTTYPE_DISCONNECTED)
		return TRUE;
	return FALSE;
};

// Announce one key if it changed. FALSE if the panel then lost the player.
float(entity p, entity pl, float keys, float was, float key, string down, string up) Panel_Key =
{
	if ((keys & key) == (was & key))
		return TRUE;
	if (keys & key)
		SV_GuiFire(p, down, pl);
	else
		SV_GuiFire(p, up, pl);
	if (p.gui_pl != pl)
		return FALSE;
	return TRUE;
};

// Keep and announce one value if it changed. FALSE if the panel then lost
// the player.
float(entity p, entity pl, .float fld, string name, float val) Panel_Value =
{
	if (p.fld == val)
		return TRUE;
	p.fld = val;
	SV_GuiValue(p, name, val, pl);
	if (p.gui_pl != pl)
		return FALSE;
	return TRUE;
};

// The value of two opposite keys: 1, -1 or 0; the first key wins.
float(float keys, float plus, float minus) Panel_Axis =
{
	if (keys & plus)
		return 1;
	if (keys & minus)
		return -1;
	return 0;
};

// Every frame while a player holds the panel.
void() Panel_Think =
{
	local entity pl;
	local vector dir;
	local float keys, was;

	pl = self.gui_pl;
	if (Panel_Gone(pl))
	{
		SV_GuiOff(self);
		return;
	}

	// let go if they look away from the panel
	if (self.FieldOfView > -1)
	{
		makevectors(pl.v_angle);
		dir = normalize(self.origin - (pl.origin + (pl.mins + pl.maxs) * 0.5));
		if (v_forward * dir < self.FieldOfView)
		{
			SV_GuiOff(self);
			return;
		}
	}

	self.nextthink = time;

	// use or jump, freshly pressed, lets go
	was = self.gui_last;
	if ((self.spawnflags & 128) && pl.button5 && !(was & 64))
	{
		SV_GuiOff(self);
		return;
	}
	if ((self.spawnflags & 256) && pl.button2 && !(was & 128))
	{
		SV_GuiOff(self);
		return;
	}

	// keep the new keys before anything is announced
	keys = SV_GuiKeys(pl);
	if (pl.button5)
		keys = keys + 64;
	if (pl.button2)
		keys = keys + 128;
	self.gui_last = keys;

	// stop as soon as an announcement took the player away
	if (!Panel_Key(self, pl, keys, was, GUI_RIGHT, "PressedMoveRight", "UnpressedMoveRight"))
		return;
	if (!Panel_Key(self, pl, keys, was, GUI_LEFT, "PressedMoveLeft", "UnpressedMoveLeft"))
		return;
	if (!Panel_Key(self, pl, keys, was, GUI_FWD, "PressedForward", "UnpressedForward"))
		return;
	if (!Panel_Key(self, pl, keys, was, GUI_BACK, "PressedBack", "UnpressedBack"))
		return;
	if (!Panel_Key(self, pl, keys, was, GUI_ATTACK, "PressedAttack", "UnpressedAttack"))
		return;
	if (!Panel_Key(self, pl, keys, was, GUI_ATTACK2, "PressedAttack2", "UnpressedAttack2"))
		return;

	if (!Panel_Value(self, pl, gui_x, "XAxis", Panel_Axis(keys, GUI_RIGHT, GUI_LEFT)))
		return;
	if (!Panel_Value(self, pl, gui_y, "YAxis", Panel_Axis(keys, GUI_FWD, GUI_BACK)))
		return;
	if (!Panel_Value(self, pl, gui_a, "AttackAxis", Panel_Axis(keys, GUI_ATTACK, 0)))
		return;
	Panel_Value(self, pl, gui_a2, "Attack2Axis", Panel_Axis(keys, GUI_ATTACK2, 0));
};

// ---------------------------------------------------------------- being looked at

// self is the area, other is in it: once per command and player.
void() Stare_Touch =
{
	local entity pl, thing;
	local vector look, dir;
	local int bit;

	pl = other;
	if (pl.classname != "player" || pl.health <= 0)
		return;
	if (SV_Key2(self.StartDisabled, self.startdisabled))
		return;
	if (!SV_TouchFilter(self, pl))
		return;
	// a bit of 0 is never in there, so it needs no question of its own
	bit = SV_TouchBit(pl);
	if (self.vbsp_once_done & bit)
		return;

	SV_TriggerIOTouch(self, pl);

	// a new visit: nothing looked yet, and a new time limit
	if (time - self.vbsp_look_seen > LOOK_VISIT_GAP)
	{
		self.vbsp_look_tot = -1;
		self.vbsp_look_toutdone = FALSE;
		if (self.Timeout > 0)
			self.vbsp_look_tout = time + self.Timeout;
		else
			self.vbsp_look_tout = 0;
	}
	self.vbsp_look_seen = time;

	// the time of this visit was up before, or is up now
	if (self.vbsp_look_toutdone)
		return;
	if (self.vbsp_look_tout > 0 && time >= self.vbsp_look_tout)
	{
		self.vbsp_look_toutdone = TRUE;
		SV_FireOutput(self, "OnTimeout", pl);
		SV_LookOnce(pl, bit);
		return;
	}

	// find the thing again if it is not known or was removed
	thing = self.vbsp_look_tgt;
	if (thing == world || wasfreed(thing))
	{
		thing = SV_FindByName(self.target, world);
		self.vbsp_look_tgt = thing;
	}
	if (thing == world)
		return;

	if (self.spawnflags & 256)
	{
		look = normalize(pl.velocity);
	}
	else
	{
		makevectors(pl.v_angle);
		look = v_forward;
	}
	dir = normalize(thing.origin - (pl.origin + pl.view_ofs));
	if (look * dir <= self.FieldOfView)
	{
		self.vbsp_look_tot = -1;
		return;
	}

	// the first look counts 0 seconds, later ones the time since the last
	if (self.vbsp_look_tot < 0)
		self.vbsp_look_tot = 0;
	else
		self.vbsp_look_tot = self.vbsp_look_tot + (time - self.vbsp_look_last);
	self.vbsp_look_last = time;

	if (self.vbsp_look_tot >= self.LookTime)
	{
		self.vbsp_look_tot = -1;
		self.vbsp_look_tout = 0;
		SV_FireOutput(self, "OnTrigger", pl);
		SV_LookOnce(pl, bit);
	}
};

// ---------------------------------------------------------------- makers

void() Maker_Think;

// The maker m has just made a set of things.
void(entity m) Maker_Made =
{
	local entity first;

	first = tpl_lastfirst;
	m.tpl_inst = tpl_count;
	m.tpl_cur = first;

	// the first thing is in the way until it moves
	if (first != world && !wasfreed(first))
	{
		m.tpl_blk = first;
		m.tpl_blkorg = first.origin;
		if (m.tpl_vmin == '0 0 0' && m.tpl_vmax == '0 0 0')
		{
			m.tpl_vmin = first.mins;
			m.tpl_vmax = first.maxs;
		}
	}

	SV_FireOutput(m, "OnEntitySpawned", m);

	// after the announcement, so that nothing in it can undo this
	if (m.spawnflags & 1)
	{
		m.think = Maker_Think;
		m.nextthink = time + 0.5;
	}
};

// self wants to make a set by itself.
void() Maker_Think =
{
	// the very first is made without any question, and nextthink is left as it
	// is; the order of the questions for the others counts, and none is asked
	// before the one above it is settled
	if (self.tpl_inst)
	{
		// try again later, whatever comes of it now
		self.nextthink = time + 0.5;

		if (self.spawnflags & 2)
		{
			if (SV_TplLive(self))
				return;
		}
		if (!SV_TplRoom(self))
			return;
		if (!(self.spawnflags & 4))
		{
			if (SV_TplLooked(self.origin))
				return;
		}
	}

	SV_TplMakerSpawn(self, self.origin, self.angles);
};

// ---------------------------------------------------------------- sinking doors

// pl stands on the block b in this command. Gives 0, or the seconds since the
// first touch once the block has had enough of them.
float(entity pl, entity b) Hop_Clock =
{
	local float age;

	if (pl.vbsp_dbhop_last == b)
	{
		// count in ticks if we know how long one is, with a bit against rounding
		if (pl.run_movetickrate)
			age = (pl.run_movetick - pl.vbsp_dbhop_mt0) * pl.run_movetickrate + 0.0001;
		else
			age = time - pl.vbsp_dbhop_t0;

		if (age <= 1.11)
		{
			if (age > 0.22)
				return age;
			return 0;
		}
	}

	// another block, or the clock ran out: start anew
	pl.vbsp_dbhop_last = b;
	pl.vbsp_dbhop_mt0 = pl.run_movetick;
	pl.vbsp_dbhop_t0 = time;
	return 0;
};
