// Buttons: a brush that is pressed in, sends its signal and comes out again.
// gs_state says where the button is: 0 at rest, 1 going in, 2 in, 3 going back.
// Slab_Go does the moving and calls Knob_In or Knob_Rest on arrival. A button
// that does not move has the same place for both ends, so it arrives at once and
// goes through the same steps. At the end: the lamp that can be shot.

.vector knob_home;	// place (or angles, if it turns) at rest
.vector knob_deep;	// place (or angles) when it is pressed in
.float knob_stuck;	// the gate was shut when it got in: stays there for good

// Back at rest.
void() Knob_Rest =
{
	local entity t, follow;

	self.gs_state = 0;
	if (self.spawnflags & 32)
		Signal_From(self, self.gs_act, GS_TOGGLE, 0);

	// gates hear the button coming out as well, directly and without delay
	if (self.target == "")
		return;
	t = find(world, targetname, self.target);
	while (t)
	{
		follow = find(t, targetname, self.target);
		if (t.gs_kind == GS_K_MULTISOURCE && !t.gs_dead)
			GS_Use(t, self.gs_act, self, GS_TOGGLE, 0);
		t = follow;
	}
};

// Sets out for the way back, the light goes out.
void(entity b) Knob_GoBack =
{
	// its own signal may have removed it just now
	if (b.gs_dead)
		return;
	b.gs_state = 3;
	b.frame = 0;
	Slab_Go(b, b.knob_home, b.speed, Knob_Rest);
};

// The think of a button that has been in long enough.
void() Knob_Timeout =
{
	Knob_GoBack(self);
};

// Arrived inside.
void() Knob_In =
{
	self.gs_state = 2;

	// the gate may have shut on the way
	if (!Signal_Open(self.gs_master))
	{
		self.knob_stuck = TRUE;
		return;
	}

	self.frame = 1;

	// The clock is set before the signal goes out: the signal may remove this
	// button, and then its think must be left alone. A wait below 0 never ends.
	if (!(self.spawnflags & 32))
	{
		if (self.wait > 0)
		{
			self.think = Knob_Timeout;
			self.nextthink = self.ltime + self.wait;
		}
	}
	Signal_From(self, self.gs_act, GS_TOGGLE, 0);
};

// Pressed at rest: goes in if the gate is open.
void(entity b, entity who) Knob_GoIn =
{
	if (!Signal_Open(b.gs_master))
		return;
	b.gs_act = who;
	b.gs_state = 1;
	Slab_Go(b, b.knob_deep, b.speed, Knob_In);
};

// Is it in, and can it be pressed out again?
float(entity b) Knob_CanGoBack =
{
	if (b.gs_state != 2 || b.knob_stuck)
		return FALSE;
	if (!(b.spawnflags & 32))
		return FALSE;
	// only exactly -1 means for good here
	if (b.wait == -1)
		return FALSE;
	return TRUE;
};

// Touched, comes every tick as long as it goes on. Only set with flag 256.
void() Knob_Touch =
{
	if (other.classname != "player")
		return;
	if (self.gs_dead)
		return;

	if (self.gs_state == 0)
	{
		Knob_GoIn(self, other);
		return;
	}

	if (!Knob_CanGoBack(self))
		return;
	if (!Signal_Open(self.gs_master))
		return;
	// pressed out by a touch: one signal now, then the way back
	self.gs_act = other;
	Signal_From(self, self.gs_act, GS_TOGGLE, 0);
	Knob_GoBack(self);
};

// Shot: works with every button, touch buttons too.
void(entity b, entity who) Knob_Shot =
{
	if (b.gs_dead)
		return;

	if (b.gs_state == 0)
	{
		Knob_GoIn(b, who);
		return;
	}

	// pressed out: no signal now, and the gate is not asked
	if (!Knob_CanGoBack(b))
		return;
	b.gs_act = who;
	Knob_GoBack(b);
};

// Used by a player or by a signal. Touch buttons (flag 256) do not listen.
void(entity b, entity who) Knob_Use =
{
	if (b.gs_dead)
		return;
	if (b.spawnflags & 256)
		return;

	// whoever uses a button that is in counts, even if it stays in
	if (b.gs_state == 2)
		b.gs_act = who;

	// from here on a use does the same as a shot
	Knob_Shot(b, who);
};

// Sets up the button self; turning is TRUE if it turns instead of sliding.
void(float turning) Knob_Spawn =
{
	local vector way;
	local float less;

	if (!self.speed)
		self.speed = 40;
	if (!self.wait)
		self.wait = 1;

	self.solid = SOLID_BSP;
	if (turning)
	{
		if (self.spawnflags & 1)
			self.solid = SOLID_NOT;
		self.knob_home = self.angles;
		self.knob_deep = self.angles + Slab_Axis() * self.distance;
	}
	else
	{
		// the angles only say where it slides, the brush itself is not turned
		way = GS_MoveDir(self.angles);
		self.angles = '0 0 0';

		less = SV_Key2(self.lip, self.Lip);
		if (!less)
			less = 4;

		self.knob_home = self.origin;
		self.knob_deep = Slab_Far(way, less);
		if ((self.spawnflags & 1) || vlen(self.knob_deep - self.knob_home) < 1)
			self.knob_deep = self.knob_home;
	}

	if (self.spawnflags & 256)
		self.touch = Knob_Touch;
	else
		self.touch = SUB_Null;

	// tell the engine about the new solid and angles
	setorigin(self, self.origin);
};

// A lamp gets a signal, a shot or the use key: if that changes it, it says so.
void(entity b, entity who, float how) Knob_Lamp =
{
	if (b.gs_dead)
		return;
	if (!Signal_Changes(how, b.frame))
		return;

	b.gs_act = who;
	// change first, then send: the signal may come back to this lamp
	if (b.frame)
	{
		b.frame = 0;
		Signal_From(b, who, GS_OFF, 0);
	}
	else
	{
		b.frame = 1;
		Signal_From(b, who, GS_ON, 0);
	}
};
