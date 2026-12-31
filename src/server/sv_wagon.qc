/*
Trains: a brush or a model that goes from corner to corner.

wagon_at is the present corner: the one the train is going to, or the one it
stands at. The train's own target is always the name of the corner after that.
Wagon_Leave sets out from the present corner, Wagon_Arrive does what the corner
says when the train gets there. Wagon_Go runs the two in turn for as long as
everything happens in the same moment. For signals there are only three kinds
of train: one that never goes, one that waits for a signal, and one that goes
(on the way, resting at a corner, or with nowhere to go).
*/

// wagon_mode; 0 is a train without a first corner, it never goes
const float wagon_waits = 1;
const float wagon_goes = 2;

.float wagon_mode;
.entity wagon_at;		// the present corner
.string wagon_name;		// its name, still known when the corner is gone
.float wagon_orders;	// goes up each time the train sets out or stops
.float wagon_sending;	// TRUE only while Slab_Go is being called
.float wagon_told;		// on a corner: its message went out and is not repeated

void() Wagon_There;
void() Wagon_Next;

// The first thing of this name that is not gone, world if there is none.
entity(string name) Wagon_Find =
{
	local entity c;

	if (name == "")
		return world;
	c = find(world, targetname, name);
	while (c != world && c.gs_dead)
		c = find(c, targetname, name);
	return c;
};

// The present corner, world if it was taken away in the meantime.
entity(entity t) Wagon_Corner =
{
	if (t.wagon_at.gs_dead)
		return world;
	// the place of a removed thing may be in use by another one
	if (t.wagon_at.targetname != t.wagon_name)
		return world;
	return t.wagon_at;
};

// The origin the train has when it is at corner c.
vector(entity t, entity c) Wagon_Place =
{
	if (t.gs_studio)
		return c.origin;
	return c.origin - (t.mins + t.maxs) * 0.5;
};

// Makes the corner named in target the present one. FALSE if there is none.
float(entity t) Wagon_Aim =
{
	local entity c;

	c = Wagon_Find(t.target);
	if (c == world)
		return FALSE;
	t.wagon_at = c;
	t.wagon_name = t.target;
	t.target = c.target;
	return TRUE;
};

// Calls a function after some seconds on the train's own clock.
void(entity t, float seconds, void() what) Wagon_Later =
{
	t.think = what;
	if (t.gs_studio)
		t.nextthink = time + seconds;
	else
		t.nextthink = t.ltime + seconds;
};

// Stands still from now on and waits for a signal.
void(entity t) Wagon_Stop =
{
	Slab_Halt(t);
	t.wagon_mode = wagon_waits;
	t.wagon_orders = t.wagon_orders + 1;
};

// Sets out for the corner named in target.
// TRUE if the train has arrived there in the same moment.
float(entity t) Wagon_Leave =
{
	local entity c;
	local vector place;
	local float seconds;

	t.wagon_mode = wagon_goes;
	t.wagon_orders = t.wagon_orders + 1;

	// the corner we leave may set a new speed
	c = Wagon_Corner(t);
	if (c != world && c.speed != 0)
		t.speed = c.speed;

	if (!Wagon_Aim(t))
	{
		// nowhere to go: it stays, but still counts as under way
		Slab_Halt(t);
		return FALSE;
	}
	c = t.wagon_at;
	place = Wagon_Place(t, c);

	// this corner is not travelled to
	if (c.spawnflags & 2)
	{
		Slab_Halt(t);
		setorigin(t, place);
		return TRUE;
	}

	// a model with a very short way is put there and arrives a little later
	if (t.gs_studio)
	{
		seconds = 0;
		if (t.speed > 0)
			seconds = vlen(place - t.origin) / t.speed;
		if (seconds < 0.01)
		{
			Slab_Halt(t);
			setorigin(t, place);
			Wagon_Later(t, 0.01, Wagon_There);
			return FALSE;
		}
	}

	// Wagon_There clears the mark if it is called from inside Slab_Go,
	// which means that the train is there already
	t.wagon_sending = TRUE;
	Slab_Go(t, place, t.speed, Wagon_There);
	if (!t.wagon_sending)
		return TRUE;
	t.wagon_sending = FALSE;
	return FALSE;
};

// Does what the present corner says when the train gets there.
// TRUE if the train has to set out again in the same moment.
float(entity t) Wagon_Arrive =
{
	local entity c;
	local float stops, rests, orders;

	stops = t.spawnflags & 1;
	rests = 0;
	c = Wagon_Corner(t);
	if (c != world)
	{
		// read all of it first, the signal may take the corner away
		stops = stops | (c.spawnflags & 1);
		rests = c.wait;
		if (c.message != "" && !c.wagon_told)
		{
			if (c.spawnflags & 4)
				c.wagon_told = TRUE;
			orders = t.wagon_orders;
			Signal_Send(c.message, t, t, GS_TOGGLE, 0);
			if (t.gs_dead)
				return FALSE;
			// the signal came back to this train, and that counts now
			if (t.wagon_orders != orders)
				return FALSE;
		}
	}

	if (stops)
	{
		Wagon_Stop(t);
		return FALSE;
	}
	if (rests == 0)
		return TRUE;
	if (rests > 0)
		Wagon_Later(t, rests, Wagon_Next);
	else
		Slab_Halt(t);	// rests for good
	return FALSE;
};

// Sets out, and goes on for as long as the train arrives in the same moment.
void(entity t) Wagon_Go =
{
	local float jumps;

	jumps = 0;
	while (Wagon_Leave(t))
	{
		if (!Wagon_Arrive(t))
			return;
		jumps = jumps + 1;
		if (jumps >= 64)
		{
			dprint("Train stopped, its corners go in a circle without a wait: ");
			dprint(t.wagon_name);
			dprint("\n");
			// it stays, but still counts as under way
			Slab_Halt(t);
			return;
		}
	}
};

// think: the rest at a corner is over.
void() Wagon_Next =
{
	Wagon_Go(self);
};

// The train has reached the present corner.
void() Wagon_There =
{
	// still inside Slab_Go: only leave word, Wagon_Go does the rest
	if (self.wagon_sending)
	{
		self.wagon_sending = FALSE;
		return;
	}
	if (Wagon_Arrive(self))
		Wagon_Go(self);
};

void() Wagon_Spawn =
{
	if (self.speed == 0)
		self.speed = 100;
	if (self.gs_studio)
		return;
	if (self.spawnflags & 8)
		self.solid = SOLID_NOT;
	else
		self.solid = SOLID_BSP;
	setorigin(self, self.origin);
};

// The map is complete: go to the first corner, without doing what it says.
void(entity t) Wagon_Start =
{
	if (!Wagon_Aim(t))
		return;
	setorigin(t, Wagon_Place(t, t.wagon_at));
	if (t.targetname != "")
	{
		t.wagon_mode = wagon_waits;
		return;
	}
	t.wagon_mode = wagon_goes;
	Wagon_Later(t, 0.1, Wagon_Next);
};

// A signal: a waiting train goes on, any other stops where it is.
void(entity t) Wagon_Use =
{
	if (t.gs_dead)
		return;
	if (t.wagon_mode == wagon_waits)
	{
		// its own switch for stopping holds only until this signal
		t.spawnflags = t.spawnflags - (t.spawnflags & 1);
		Wagon_Go(t);
	}
	else if (t.wagon_mode == wagon_goes)
	{
		// the next signal sends it to the present corner (again)
		t.target = t.wagon_name;
		Wagon_Stop(t);
	}
};
