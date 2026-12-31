// The rest of the old map things: walls that come and go, brushes that break,
// areas that send a signal, and the use key.
// A wall flips between solid and gone. A breakable sends its signal and is
// removed. An area sends its signal when a player is in it and is then deaf
// for a while, or goes away. The use key picks the usable thing nearest to the
// middle of the view and signals it.

// areas: the moment (on time) from which a touch counts again
.float thing_next;

void() Thing_BreakTouch;

// ---- walls ----

void(entity w, float how) Thing_Wall =
{
	local float there;

	if (w.gs_dead)
		return;

	there = FALSE;
	if (w.solid != SOLID_NOT)
		there = TRUE;
	if (!Signal_Changes(how, there))
		return;

	if (there)
	{
		w.solid = SOLID_NOT;
		w.effects = w.effects | EF_NODRAW;
	}
	else
	{
		w.solid = SOLID_BSP;
		w.effects = w.effects - (w.effects & EF_NODRAW);
		// may hide it again if the mapper made it invisible
		SV_BrushRenderState(w);
	}
	// tell the engine that solid has changed
	setorigin(w, w.origin);
};

// ---- what breaks ----

void(entity b) Thing_Break =
{
	if (b.gs_dead)
		return;
	if (!b.vbsp_brk)
		return;
	if (b.gs_mat == 7)
		return;
	if (!vbsp_mapedit_ok)
		return;

	// cleared first, so that its own signal cannot break it again
	b.vbsp_brk = 0;
	b.gs_kind = 0;
	Signal_From(b, world, GS_TOGGLE, 0);

	// its own signal may have taken it away already
	if (!b.gs_dead)
		GS_Remove(b);
};

// think of a breakable a player has stood on
void() Thing_BreakLater =
{
	if (self.gs_dead)
		return;
	// if it may not break now, it listens again
	self.touch = Thing_BreakTouch;
	Thing_Break(self);
};

void() Thing_BreakTouch =
{
	local float secs;

	if (self.gs_dead)
		return;
	if (other.classname != "player")
		return;

	// run into
	if (self.spawnflags & 2)
	{
		if (vlen(other.velocity) / 100 >= self.health)
		{
			Thing_Break(self);
			// 0 now if it did break
			if (!self.vbsp_brk)
				return;
		}
	}

	// stood on
	if (self.spawnflags & 4)
	{
		if (other.absmin_z >= self.absmax_z - 3)
		{
			secs = self.gs_delay;
			// a think that is not later than the clock would never come
			if (secs <= 0)
				secs = 0.1;
			self.touch = SUB_Null;
			self.think = Thing_BreakLater;
			self.nextthink = self.ltime + secs;
		}
	}
};

// ---- areas ----

void() Thing_AreaTouch =
{
	local entity who;

	if (self.gs_dead)
		return;
	if (other.classname != "player")
		return;
	// still deaf; exactly at the end it hears again
	if (time < self.thing_next)
		return;
	if (!Signal_Open(self.gs_master))
		return;

	who = other;
	self.gs_act = who;
	Signal_From(self, who, GS_TOGGLE, 0);
	if (self.message != "")
		SV_MapTextTo(self, who);

	// its own signal may have taken it away already
	if (self.gs_dead)
		return;

	if (self.wait < 0)
		GS_Remove(self);
	else
		self.thing_next = time + self.wait;
};

void(float once) Thing_Area =
{
	// a wait below 0 means: goes away after the first time
	if (once)
		self.wait = -1;
	else if (!self.wait)
		self.wait = 0.2;

	self.thing_next = 0;
	self.touch = Thing_AreaTouch;
	if (self.spawnflags & 2)
	{
		// not for players: the engine never calls touch then
		self.solid = SOLID_NOT;
	}
	else
	{
		self.solid = SOLID_BSPTRIGGER;
	}
	setorigin(self, self.origin);
};

// ---- the use key ----

// One axis of the way from the eye to a thing: "gap" leads to its middle,
// "reach" is half its size. Gives the way to the near side, 0 if within.
float(float gap, float reach) Thing_Short =
{
	if (gap > reach)
		return gap - reach;
	if (gap < 0 - reach)
		return gap + reach;
	return 0;
};

void(entity pl) Thing_UseKey =
{
	local entity e, found;
	local vector eye, look, toward;
	local float cosine, best;

	makevectors(pl.v_angle);
	look = v_forward;
	eye = pl.origin + pl.view_ofs;
	found = world;
	// has to be more than this; later only a greater one replaces the first
	best = 0.7;

	for (e = nextent(world); e != world; e = nextent(e))
	{
		if (e.gs_dead)
			continue;
		if (!GS_Usable(e))
			continue;

		// from the player's origin to the nearest point of the box,
		// compared squared: 64 * 64
		toward_x = bound(e.absmin_x, pl.origin_x, e.absmax_x);
		toward_y = bound(e.absmin_y, pl.origin_y, e.absmax_y);
		toward_z = bound(e.absmin_z, pl.origin_z, e.absmax_z);
		toward = toward - pl.origin;
		if (toward * toward > 4096)
			continue;

		// from the eye towards the middle, up to the near side
		toward = (e.absmin + e.absmax) * 0.5 - eye;
		toward_x = Thing_Short(toward_x, e.size_x * 0.5);
		toward_y = Thing_Short(toward_y, e.size_y * 0.5);
		toward_z = Thing_Short(toward_z, e.size_z * 0.5);

		// an eye inside the box gives '0 0 0' and so a cosine of 0
		cosine = look * normalize(toward);
		if (cosine > best)
		{
			best = cosine;
			found = e;
		}
	}

	if (found != world)
		GS_Use(found, pl, pl, GS_SET, 1);
};
