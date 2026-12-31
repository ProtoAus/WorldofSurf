// Doors: brushes that slide, or turn about their origin, between two ends.
// leaf_rest is the end where the door is at rest, leaf_out the open one: places
// for a sliding door, angles for a turning one. gs_state says where it is
// (0 at rest, 1 opening, 2 open, 3 closing). A touch or a use goes through
// Leaf_Start, which asks the gate. Leaf_Open and Leaf_Close set the door going,
// Leaf_Opened and Leaf_Shut are called when it has arrived and send its signals.

.vector leaf_rest;
.vector leaf_out;
.float leaf_deaf;	// TRUE: hears no touch until it is at rest again

// The door has arrived at rest
void() Leaf_Shut =
{
	self.gs_state = 0;
	self.leaf_deaf = FALSE;

	Signal_From(self, self.gs_act, GS_TOGGLE, 0);
	// a door that begins open is not shut here, but at its other end
	if (!(self.spawnflags & 1))
		Signal_Send(self.netname, self.gs_act, self, GS_TOGGLE, 0);
};

// Sets out to the place at rest
void() Leaf_Close =
{
	self.gs_state = 3;
	Slab_Go(self, self.leaf_rest, self.speed, Leaf_Shut);
};

// The door has arrived at its open end
void() Leaf_Opened =
{
	self.gs_state = 2;

	// The way back is set before the signals go out, because a signal may
	// move or remove this door. Without a wait it stays open for good.
	if (!(self.spawnflags & 32))
	{
		if (self.wait > 0)
		{
			self.think = Leaf_Close;
			self.nextthink = self.ltime + self.wait;
		}
	}

	// a door that begins open is shut at this end
	if (self.spawnflags & 1)
		Signal_Send(self.netname, self.gs_act, self, GS_TOGGLE, 0);
	Signal_From(self, self.gs_act, GS_TOGGLE, 0);
};

// Where the door goes to open. One that turns about the upright axis
// opens away from who set it off.
vector() Leaf_Side =
{
	local entity who;
	local vector axis, arm;

	if (!self.gs_rot)
		return self.leaf_out;
	if (self.spawnflags & 16)
		return self.leaf_out;
	who = self.gs_act;
	if (who == world)
		return self.leaf_out;
	axis = Slab_Axis();
	if (axis_y == 0)
		return self.leaf_out;

	// Seen from above: from the hinge to them, and the way they face.
	// Below 0 means that walking on takes them round the hinge clockwise.
	arm = who.origin - self.origin;
	makevectors([0, who.angles_y, 0]);
	if (arm_x * v_forward_y - arm_y * v_forward_x < 0)
		return self.leaf_out * -1;
	return self.leaf_out;
};

// Sets out to the open end
void() Leaf_Open =
{
	local vector goal;

	goal = Leaf_Side();
	self.gs_state = 1;
	Slab_Go(self, goal, self.speed, Leaf_Opened);
};

// A touch or a use wants to set the door going. That works at rest, with
// flag 32 also when open, and only if the gate is open.
void(entity who) Leaf_Start =
{
	if (self.gs_dead)
		return;
	if (self.gs_state == 1 || self.gs_state == 3)
		return;
	if (self.gs_state == 2)
	{
		if (!(self.spawnflags & 32))
			return;
	}
	if (!Signal_Open(self.gs_master))
		return;

	self.gs_act = who;
	GS_DoorCause();
	if (self.gs_state == 2)
		Leaf_Close();
	else
		Leaf_Open();
};

// Only set on doors that listen to a touch, see Leaf_Spawn
void() Leaf_Touch =
{
	local float opens;

	if (other.classname != "player")
		return;
	if (self.leaf_deaf)
		return;

	opens = (self.gs_state == 0);
	Leaf_Start(other);

	// Opened by this touch and there in the same moment: the door had no way
	// to go. Such a door hears no further touch while it is open.
	if (opens)
	{
		if (self.gs_state == 2)
			self.leaf_deaf = TRUE;
	}
};

void(entity d, entity who) Leaf_Use =
{
	local entity keep;

	keep = self;
	self = d;
	Leaf_Start(who);
	self = keep;
};

// Someone is in the way: turn round, or keep pushing with a wait below 0
void() Leaf_Blocked =
{
	GS_DamageKnock(other);

	if (self.gs_dead)
		return;
	if (self.wait < 0)
		return;
	if (self.gs_state == 1)
		Leaf_Close();
	else if (self.gs_state == 3)
		Leaf_Open();
};

void(float turning) Leaf_Spawn =
{
	local vector way, swap;

	if (self.speed == 0)
		self.speed = 100;

	if (self.spawnflags & 8)
		self.solid = SOLID_NOT;
	else
		self.solid = SOLID_BSP;

	// the two ends
	if (turning)
	{
		self.leaf_rest = self.angles;
		self.leaf_out = self.angles + Slab_Axis() * self.distance;
	}
	else
	{
		way = GS_MoveDir(self.angles);
		self.angles = '0 0 0';
		self.leaf_rest = self.origin;
		self.leaf_out = Slab_Far(way, SV_Key2(self.lip, self.Lip));
	}

	// begins open: where the map has it is the open end
	if (self.spawnflags & 1)
	{
		swap = self.leaf_rest;
		self.leaf_rest = self.leaf_out;
		self.leaf_out = swap;
	}

	self.gs_state = 0;
	self.gs_act = world;
	self.leaf_deaf = FALSE;

	// a door with a name, or for use only, does not listen to a touch
	self.touch = Leaf_Touch;
	if (self.targetname != "")
		self.touch = SUB_Null;
	if (self.spawnflags & 256)
		self.touch = SUB_Null;
	self.blocked = Leaf_Blocked;

	// Put it at rest. The setorigin also tells the engine about the new
	// solid and angles.
	if (turning)
	{
		self.angles = self.leaf_rest;
		setorigin(self, self.origin);
	}
	else
		setorigin(self, self.leaf_rest);
};
