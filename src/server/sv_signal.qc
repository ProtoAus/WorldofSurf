// Signals: how the things of a map set each other off.
//
// Signal_Send hands a signal to everything with a name, Signal_From sends what
// a thing is meant to send, now or after its delay. On top of that come the
// gates (open when all their inputs are on), the timed lists (names with
// seconds, sent one after the other), the counter, the switch for a global
// state and the thing that sends its signal when the map starts.
//
// A gate keeps its inputs as a chain of small things, one for each input, in
// the order they were found. A list keeps the place in its text where the next
// name begins.

float signal_depth;			// how many Signal_Send are running inside each other

.float signal_how;			// delayed signal: how it was meant

.entity signal_first;		// gate: the first link of its chain of inputs
.entity signal_next;		// link: the next one, world at the end
.entity signal_thing;		// link: the thing that is this input
.float signal_lit;			// link: TRUE while this input is on

.float signal_plays;		// list: TRUE from the start until after the last name
.float signal_copy;			// list: TRUE on a copy that goes away at its end
.float signal_start;		// list: the time it was started
.float signal_at;			// list: where in gs_list the next line begins


// ---- Sending ----

void(string name, entity who, entity by, float how, float value) Signal_Send =
{
	local entity t, following;

	if (name == "")
		return;
	if (signal_depth >= 48)
	{
		dprint("Signal_Send: signals run in a circle, dropped one to ");
		dprint(name);
		dprint("\n");
		return;
	}

	signal_depth = signal_depth + 1;
	t = find(world, targetname, name);
	while (t)
	{
		// fetch the next one first, the signal may take this one away
		following = find(t, targetname, name);
		if (!t.gs_dead)
			GS_Use(t, who, by, how, value);
		t = following;
	}
	signal_depth = signal_depth - 1;
};

// Sends the signal of e without looking at its delay: first the killtarget,
// then the target.
void(entity e, entity who, float how, float value) Signal_Now =
{
	local entity t, following;
	local string kill, goal;

	// e may be among the things that go away, so read its keys before that
	kill = e.gs_killtarget;
	goal = e.target;

	if (vbsp_mapedit_ok)
	{
		if (kill != "")
		{
			t = find(world, targetname, kill);
			while (t)
			{
				following = find(t, targetname, kill);
				if (!t.gs_dead)
					GS_Remove(t);
				t = following;
			}
		}
	}

	Signal_Send(goal, who, e, how, value);
};

// The think of the helper that carries a delayed signal.
void() Signal_Late =
{
	Signal_Now(self, self.gs_act, self.signal_how, 0);
	remove(self);
};

void(entity e, entity who, float how, float value) Signal_From =
{
	local entity h;

	if (e.target == "" && e.gs_killtarget == "")
		return;

	if (e.gs_delay != 0)
	{
		// the helper has all it needs, so e may be gone by then
		h = spawn();
		h.classname = "gs_delay";
		h.target = e.target;
		h.gs_killtarget = e.gs_killtarget;
		h.signal_how = how;
		if (who.classname == "player")
			h.gs_act = who;
		else
			h.gs_act = world;
		h.think = Signal_Late;
		h.nextthink = time + e.gs_delay;
		return;
	}

	Signal_Now(e, who, how, value);
};


// ---- On or off already? ----

float(float how, float on) Signal_Changes =
{
	if (how == GS_ON && on)
		return FALSE;
	if (how == GS_OFF && !on)
		return FALSE;
	return TRUE;
};


// ---- Reading a timed list ----

// Where the line that begins at `at` ends: the place of its newline, or the
// end of the text.
float(string list, float at) Signal_LineEnd =
{
	local float stop;

	stop = strstrofs(list, "\n", at);
	if (stop < 0)
		return strlen(list);
	return stop;
};

float(entity m, string name) Signal_Lists =
{
	local string list;
	local float at, tab;

	list = m.gs_list;
	at = 0;
	while (at < strlen(list))
	{
		tab = strstrofs(list, "\t", at);
		if (substring(list, at, tab - at) == name)
			return TRUE;
		at = Signal_LineEnd(list, at) + 1;
	}
	return FALSE;
};


// ---- Gates ----

void(entity m) Signal_Listen =
{
	local entity e, link, last;
	local float count, is_input;

	m.signal_first = world;
	// without a name nothing can signal it
	if (m.targetname == "")
		return;

	last = world;
	count = 0;
	e = nextent(world);
	while (e)
	{
		is_input = FALSE;
		if (!e.gs_dead)
		{
			if (e.target == m.targetname)
				is_input = TRUE;
			else if (Signal_Lists(e, m.targetname))
				is_input = TRUE;
		}

		if (is_input)
		{
			// The links are met on this walk too, but they have no target
			// and no list, so they never count as inputs.
			link = spawn();
			link.classname = "signal_input";
			link.signal_thing = e;
			link.signal_lit = FALSE;
			link.signal_next = world;
			if (last)
				last.signal_next = link;
			else
				m.signal_first = link;
			last = link;

			count = count + 1;
			if (count >= 32)
				return;
		}
		e = nextent(e);
	}
};

// Is this gate open: all inputs on, and its global state too if it has one.
float(entity m) Signal_GateOpen =
{
	local entity link;

	link = m.signal_first;
	while (link)
	{
		if (!link.signal_lit)
			return FALSE;
		link = link.signal_next;
	}

	if (m.gs_gstate != "")
	{
		if (GS_GlobalGet(m.gs_gstate) != 1)
			return FALSE;
	}
	return TRUE;
};

void(entity m, entity who, entity by) Signal_Input =
{
	local entity link, hit;

	m.gs_act = who;

	// stop at the link of `by`; if there is none, hit ends up as the last one
	hit = world;
	link = m.signal_first;
	while (link)
	{
		hit = link;
		if (link.signal_thing == by)
			break;
		link = link.signal_next;
	}
	if (hit)
		hit.signal_lit = !hit.signal_lit;

	if (!Signal_GateOpen(m))
		return;
	if (m.gs_gstate != "")
		Signal_From(m, world, GS_ON, 0);
	else
		Signal_From(m, world, GS_TOGGLE, 0);
};

float(string name) Signal_Open =
{
	local entity t;

	if (name == "")
		return TRUE;

	// what is gone but not yet cleared away does not count
	t = find(world, targetname, name);
	while (t.gs_dead)
		t = find(t, targetname, name);

	if (!t)
		return TRUE;
	if (t.gs_kind != GS_K_MULTISOURCE)
		return TRUE;
	return Signal_GateOpen(t);
};


// ---- Timed lists ----

// The think of a list that plays: sends every name that is due, then waits for
// the next one or ends.
void() Signal_Look =
{
	local string list, name;
	local float tab, stop, secs;

	if (self.gs_dead)
		return;

	list = self.gs_list;
	while (self.signal_at < strlen(list))
	{
		tab = strstrofs(list, "\t", self.signal_at);
		stop = Signal_LineEnd(list, self.signal_at);
		secs = stof(substring(list, tab + 1, stop - tab - 1));

		// Compare the time gone by, not the moment: rounding decides here
		// about a tick. If it falls short, the moment set is already past
		// and the next look comes in the next tick.
		if (time - self.signal_start < secs)
		{
			self.nextthink = self.signal_start + secs;
			return;
		}

		name = substring(list, self.signal_at, tab - self.signal_at);
		self.signal_at = stop + 1;
		Signal_Send(name, self.gs_act, self, GS_TOGGLE, 0);

		// the signal may have taken this list away
		if (self.gs_dead)
			return;
	}

	if (self.signal_copy)
	{
		remove(self);
		return;
	}
	self.signal_plays = FALSE;
};

void(entity m, entity who) Signal_Play =
{
	local entity p;

	// a copy plays as long as it exists, so this stops copies as well
	if (m.signal_plays)
		return;
	if (m.gs_dead)
		return;

	m.gs_act = who;
	p = m;
	if (m.spawnflags & 1)
	{
		// play on a copy, the list itself stays free for the next start
		p = spawn();
		p.classname = m.classname;
		p.targetname = m.targetname;
		p.gs_kind = m.gs_kind;
		p.gs_list = m.gs_list;
		p.gs_n = m.gs_n;
		p.gs_act = who;
		p.signal_copy = TRUE;
	}

	p.signal_plays = TRUE;
	p.signal_start = time;
	p.signal_at = 0;
	p.think = Signal_Look;
	p.nextthink = time;
};


// ---- Counter, global switch, start of the map ----

void(entity c, entity who, float how, float value) Signal_Count =
{
	if (!Signal_Open(c.gs_master))
		return;

	c.gs_act = who;
	if (how == GS_OFF)
		c.frags = c.frags - 1;
	else if (how == GS_SET)
		c.frags = floor(value);
	else
		c.frags = c.frags + 1;

	if (c.frags != c.health)
		return;

	Signal_From(c, who, GS_TOGGLE, 0);

	// its own signal may have taken it away
	if (c.gs_dead)
		return;
	if (c.spawnflags & 1)
	{
		GS_Remove(c);
		return;
	}
	if (c.spawnflags & 2)
		c.frags = c.gs_init;
};

void(entity g) Signal_Global =
{
	local float old;

	if (g.gs_gstate == "")
		return;

	if (g.gs_tmode == 0 || g.gs_tmode == 1 || g.gs_tmode == 2)
	{
		// these modes are the same numbers as the states they set
		GS_GlobalSet(g.gs_gstate, g.gs_tmode);
		return;
	}

	old = GS_GlobalGet(g.gs_gstate);
	if (old == 0)
		GS_GlobalSet(g.gs_gstate, 1);
	else if (old == 1)
		GS_GlobalSet(g.gs_gstate, 0);
	// dead stays dead
};

void() Signal_Auto =
{
	if (self.gs_dead)
		return;
	if (self.gs_gstate != "")
	{
		if (GS_GlobalGet(self.gs_gstate) != 1)
			return;
	}

	Signal_From(self, self, self.gs_ut, 0);

	// its own signal may have taken it away already
	if (self.gs_dead)
		return;
	if (self.spawnflags & 1)
		remove(self);
};
