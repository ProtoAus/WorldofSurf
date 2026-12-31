// From here to there: what doors, buttons and trains have in common.
// Slab_Go gives a thing the speed that takes it to its goal and sets its think
// to the moment it gets there. Slab_Due then sends a sliding brush on if
// rounding left it short of the goal. Slab_Arrive stops it, puts it exactly at
// the goal and calls the function that was handed over.
// What turns uses .angles and .avelocity, all else .origin and .velocity; the
// other one of the two speeds is never touched.
// Slab_Far and Slab_Axis work out where a door goes and what it turns about.

.vector slab_goal;	// where it is sent: a place, or angles if it turns
.void() slab_there;	// called when it has arrived

// Stops e where it is, no think comes any more.
void(entity e) Slab_Halt =
{
	// what is gone may be waiting to be cleared away, keep its think
	if (e.gs_dead)
		return;

	if (e.gs_rot)
		e.avelocity = '0 0 0';
	else
		e.velocity = '0 0 0';
	e.nextthink = 0;
};

// self has arrived.
void() Slab_Arrive =
{
	Slab_Halt(self);
	if (self.gs_rot)
	{
		self.angles = self.slab_goal;
		setorigin(self, self.origin);
	}
	else
		setorigin(self, self.slab_goal);

	// last, so that a nextthink set in there stays
	self.slab_there();
};

// The think of everything that is under way, its body is below Slab_Go.
void() Slab_Due;

// Sends e to goal with this rate (units or degrees a second), then calls there.
void(entity e, vector goal, float rate, void() there) Slab_Go =
{
	local entity me;
	local vector way;
	local float len, clock, span;

	if (e.gs_dead)
		return;

	e.slab_goal = goal;
	e.slab_there = there;

	if (e.gs_rot)
		way = goal - e.angles;
	else
		way = goal - e.origin;
	len = vlen(way);

	// without a speed most things jump, only a sliding brush still travels
	if (rate <= 0)
	{
		if (e.gs_rot || e.gs_studio || len <= 0.03125)
			len = 0;
		else
			rate = 100;
	}

	if (len > 0)
	{
		// a brush has its own clock, a model goes by time
		if (e.gs_studio)
			clock = time;
		else
			clock = e.ltime;

		// the time first and the speed from it, so that the two fit together
		// and rounding does not add up on a long way
		span = len / rate;
		if (e.gs_rot)
			e.avelocity = way * (1 / span);
		else
			e.velocity = way * (1 / span);
		e.think = Slab_Due;
		e.nextthink = clock + span;

		// a way so short that the clock cannot show it would never end for a
		// brush, so that one counts as arrived below
		if (e.gs_studio || e.nextthink > clock)
			return;
	}

	// nothing left to go: arrive right now
	me = self;
	self = e;
	Slab_Arrive();
	self = me;
};

// The time of self is up. A sliding brush may have fallen short on a long way,
// then it covers the rest with a speed of 100 before it arrives.
void() Slab_Due =
{
	if (!self.gs_rot && !self.gs_studio)
	{
		if (vlen(self.slab_goal - self.origin) > 0.03125)
		{
			Slab_Go(self, self.slab_goal, 100, self.slab_there);
			return;
		}
	}
	Slab_Arrive();
};

// Where self, a sliding door or button at rest, is when it is out.
vector(vector way, float less) Slab_Far =
{
	local vector m;
	local float len;

	// size is one unit too large on every side
	m = self.size - '2 2 2';
	len = fabs(way_x * m_x) + fabs(way_y * m_y) + fabs(way_z * m_z);
	return self.origin + way * (len - less);
};

// What self turns about, as angles.
vector() Slab_Axis =
{
	local vector axis;

	if (self.spawnflags & 64)
		axis = '0 0 1';
	else if (self.spawnflags & 128)
		axis = '1 0 0';
	else
		axis = '0 1 0';

	// the other way round
	if (self.spawnflags & 2)
		axis = '0 0 0' - axis;
	return axis;
};
