// Explosion on a map: fire, embers, smoke, sparks and bits, only to look at.
// Every piece lives in one slot of the arrays below. The slots of one kind
// form a chain from the oldest to the newest, so the kinds can be drawn one
// after the other without sorting, and the oldest piece is quickly found when
// there is no room left. Free slots form a chain too.
// All but the bits have a fixed path: the place follows from the age alone, so
// the frame rate does not matter. Bits fall and bounce, one trace a frame.
// The age is taken from our own clock, which goes on 0.1 s a frame at most.

#define BLAST_MAX 1024

// The kinds, in the order in which they are drawn.
#define BLAST_SMOKE 0
#define BLAST_FIRE 1
#define BLAST_SPARK 2
#define BLAST_EMBER 3
#define BLAST_BIT 4
#define BLAST_KINDS 5

// The longest step in seconds that one frame may count.
#define BLAST_STEP 0.1
// The air stops a thrown piece within this time, then it creeps at this speed.
#define BLAST_STOP 0.15
#define BLAST_CREEP 32
// Falling: units a second, faster each second.
#define BLAST_FALL 800
// A bit slower than this after a bounce stays on the floor.
#define BLAST_SLOW 60
// A bit leaves a surface at least this fast, so that even the longest step
// does not bring it back to the same surface at once.
#define BLAST_HOP 40

float blast_ready;		// the arrays are there
float blast_count;		// pieces alive
float blast_clock;		// our own clock
float blast_seen;		// value of time when our clock was last moved on
float blast_free;		// first free slot, -1 for none

float *blast_first;		// for each kind: oldest slot, -1 for none
float *blast_tail;		// for each kind: newest slot, -1 for none

float *blast_next;		// next slot in the chain, -1 at the end
float *blast_pic;		// number of the picture
float *blast_born;		// our clock at the start
float *blast_life;		// seconds to live
vector *blast_place;	// where it started, for bits where it is now
vector *blast_way;		// direction of flight, for bits the speed
float *blast_burst;		// how far it is thrown
float *blast_long;		// sparks: length at the start
vector *blast_colour;
float *blast_size;		// half the width at the start
float *blast_grow;		// growth over the whole life, 1 doubles the size
float *blast_roll;		// angle of the picture at the start, radians
float *blast_turn;		// radians a second
float *blast_moved;		// bits: our clock up to which it has been moved
float *blast_still;		// bits: lies on the floor

// A random number between low and high.
float(float low, float high) Blast_Range =
{
	return low + random() * (high - low);
};

// A random point in a ball of radius 1.
vector() Blast_Ball =
{
	local vector p;

	do
	{
		p = [random() * 2 - 1, random() * 2 - 1, random() * 2 - 1];
	} while (p * p > 1);
	return p;
};

// A random direction at a right angle to away.
vector(vector away) Blast_Side =
{
	return normalize(crossproduct(away, Blast_Ball()));
};

// How near something is on the way from place to place + look:
// 1 when it touches, 0 when it is out of reach.
float(vector place, vector look) Blast_Near =
{
	traceline(place, place + look, MOVE_NOMONSTERS, world);
	if (trace_allsolid)
		return 1;
	// The place is in something, and this is the way out of it.
	if (trace_startsolid)
		return 0;
	return 1 - trace_fraction;
};

vector(vector place, float reach) Blast_Away =
{
	local vector away;

	if (reach <= 0)
		return '0 0 1';

	away_x = Blast_Near(place, '-1 0 0' * reach) - Blast_Near(place, '1 0 0' * reach);
	away_y = Blast_Near(place, '0 -1 0' * reach) - Blast_Near(place, '0 1 0' * reach);
	away_z = Blast_Near(place, '0 0 -1' * reach) - Blast_Near(place, '0 0 1' * reach);

	// Nothing near, or all of it cancels out but for a tiny rest.
	if (vlen(away) < 0.01)
		return '0 0 1';
	return normalize(away);
};

// What our clock shows in this frame, moved on already or not.
float() Blast_Now =
{
	return blast_clock + bound(0, time - blast_seen, BLAST_STEP);
};

// Makes the arrays, once, and puts all slots into the free chain.
void() Blast_Setup =
{
	local float i;

	blast_first = memalloc(sizeof(float) * BLAST_KINDS);
	blast_tail = memalloc(sizeof(float) * BLAST_KINDS);
	blast_next = memalloc(sizeof(float) * BLAST_MAX);
	blast_pic = memalloc(sizeof(float) * BLAST_MAX);
	blast_born = memalloc(sizeof(float) * BLAST_MAX);
	blast_life = memalloc(sizeof(float) * BLAST_MAX);
	blast_place = memalloc(sizeof(vector) * BLAST_MAX);
	blast_way = memalloc(sizeof(vector) * BLAST_MAX);
	blast_burst = memalloc(sizeof(float) * BLAST_MAX);
	blast_long = memalloc(sizeof(float) * BLAST_MAX);
	blast_colour = memalloc(sizeof(vector) * BLAST_MAX);
	blast_size = memalloc(sizeof(float) * BLAST_MAX);
	blast_grow = memalloc(sizeof(float) * BLAST_MAX);
	blast_roll = memalloc(sizeof(float) * BLAST_MAX);
	blast_turn = memalloc(sizeof(float) * BLAST_MAX);
	blast_moved = memalloc(sizeof(float) * BLAST_MAX);
	blast_still = memalloc(sizeof(float) * BLAST_MAX);

	for (i = 0; i < BLAST_KINDS; i = i + 1)
	{
		blast_first[i] = -1;
		blast_tail[i] = -1;
	}
	for (i = 0; i < BLAST_MAX; i = i + 1)
		blast_next[i] = i + 1;
	blast_next[BLAST_MAX - 1] = -1;
	blast_free = 0;
	blast_ready = TRUE;
};

// Frees the slot that follows "before" in the chain of a kind,
// or the first one when before is -1.
void(float kind, float before) Blast_Remove =
{
	local float i, after;

	if (before < 0)
		i = blast_first[kind];
	else
		i = blast_next[before];
	after = blast_next[i];

	if (before < 0)
		blast_first[kind] = after;
	else
		blast_next[before] = after;
	if (after < 0)
		blast_tail[kind] = before;

	blast_next[i] = blast_free;
	blast_free = i;
	blast_count = blast_count - 1;
};

// Frees the oldest piece of all. Each chain begins with its oldest one,
// so only the first of each kind has to be compared.
void() Blast_DropOldest =
{
	local float k, i, kind, born;

	kind = -1;
	born = 0;
	for (k = 0; k < BLAST_KINDS; k = k + 1)
	{
		i = blast_first[k];
		if (i < 0)
			continue;
		if (kind < 0 || blast_born[i] < born)
		{
			kind = k;
			born = blast_born[i];
		}
	}
	if (kind >= 0)
		Blast_Remove(kind, -1);
};

// Takes a slot for a new piece and fills in what all kinds share.
// Returns the slot; the caller sets the rest.
float(float kind, float pic, vector place, vector way, float life) Blast_New =
{
	local float i, newest;

	if (blast_free < 0)
		Blast_DropOldest();

	i = blast_free;
	blast_free = blast_next[i];
	blast_next[i] = -1;

	newest = blast_tail[kind];
	if (newest < 0)
		blast_first[kind] = i;
	else
		blast_next[newest] = i;
	blast_tail[kind] = i;
	blast_count = blast_count + 1;

	blast_pic[i] = pic;
	blast_place[i] = place;
	blast_way[i] = way;
	blast_life[i] = life;
	blast_born[i] = Blast_Now();
	blast_moved[i] = blast_born[i];
	blast_still[i] = FALSE;
	blast_burst[i] = 0;
	blast_long[i] = 0;
	blast_grow[i] = 0;
	blast_turn[i] = 0;
	blast_roll[i] = random() * 6.2832;
	return i;
};

// One of two pictures by chance, below 0 when it is missing.
float(float one, float two) Blast_Either =
{
	if (random() < 0.5)
		return xp_mat[one];
	return xp_mat[two];
};

void(vector place, vector away, vector light) Blast_Smoke =
{
	local float i, k, pic, top;
	local vector tint, way;

	pic = xp_mat[XM_SMOKE];
	if (pic < 0)
		return;

	// Brighter than full: scale down, so that the colour stays the same.
	tint = light;
	top = max(light_x, max(light_y, light_z));
	if (top > 1)
		tint = light * (1 / top);

	for (k = 0; k < 44; k = k + 1)
	{
		if (k < 4)
		{
			// Large clouds, straight over the place.
			i = Blast_New(BLAST_SMOKE, pic, place, away, Blast_Range(2, 3));
			blast_burst[i] = 19;
			blast_size[i] = 72;
			blast_grow[i] = 1;
		}
		else if (k < 12)
		{
			// Smaller ones, thrown up higher.
			way = normalize(away + Blast_Side(away) * (random() * 0.1));
			i = Blast_New(BLAST_SMOKE, pic, place, way, Blast_Range(0.5, 1));
			blast_burst[i] = Blast_Range(7, 100);
			blast_size[i] = Blast_Range(32, 64);
			blast_grow[i] = 1;
		}
		else
		{
			// The level ring: 32 pictures, a full turn is 6.2832.
			way = [cos(k * 6.2832 / 32), sin(k * 6.2832 / 32), 0];
			i = Blast_New(BLAST_SMOKE, pic, place, way, Blast_Range(0.5, 1.5));
			blast_burst[i] = Blast_Range(49, 122);
			blast_size[i] = Blast_Range(16, 32);
			blast_grow[i] = 3;
		}
		blast_colour[i] = tint * Blast_Range(0.5, 1);
		blast_turn[i] = Blast_Range(-0.3, 0.3);
	}
};

void(vector place, vector away) Blast_Fire =
{
	local float i, k, pic, high, goal;
	local vector off, go;

	pic = xp_mat[XM_FIRE];
	if (pic < 0)
		return;

	for (k = 0; k < 32; k = k + 1)
	{
		// From a ball of 50 units: half as far again to the side,
		// and up to a height of its own, never downwards.
		off = Blast_Ball() * 50;
		high = off * away;
		goal = max(Blast_Range(30, 125), high + 10);
		go = (off - away * high) * 0.5 + away * (goal - high);

		i = Blast_New(BLAST_FIRE, pic, place + off, normalize(go), Blast_Range(0.2, 0.4));
		blast_burst[i] = vlen(go);
		blast_size[i] = Blast_Range(32, 60);
		blast_grow[i] = 0.5;
		blast_colour[i] = '1 1 1' * Blast_Range(0.5, 1);
		blast_turn[i] = Blast_Range(1.5, 3);
		if (random() < 0.5)
			blast_turn[i] = 0 - blast_turn[i];
	}
};

void(vector place, vector away) Blast_Embers =
{
	local float i, k, pic, high, go, part;
	local vector off, side, way;

	for (k = 0; k < 16; k = k + 1)
	{
		pic = Blast_Either(XM_EMB1, XM_EMB2);
		if (pic < 0)
			continue;

		off = Blast_Ball() * 32;
		high = off * away;
		side = off - away * high;

		// "go" is the whole way in 2 s: 64 units of creeping and a short throw.
		// As much of it goes to the side as is needed to end up 30 to 80
		// units out, the rest goes up.
		go = Blast_Range(66, 76);
		part = bound(0, (Blast_Range(30, 80) - vlen(side)) / go, 1);
		way = normalize(side) * part + away * sqrt(1 - part * part);

		i = Blast_New(BLAST_EMBER, pic, place + off, way, Blast_Range(2, 3));
		blast_burst[i] = go - 64;
		blast_size[i] = Blast_Range(4, 11);
		blast_colour[i] = '1 1 1' * Blast_Range(0.75, 1);
		blast_turn[i] = Blast_Range(-0.6, 0.6);
	}
};

void(vector place, vector away) Blast_Sparks =
{
	local float i, k, pic, last;
	local vector way;

	pic = xp_mat[XM_FIRE];
	if (pic < 0)
		return;

	// k starts at 0 and may reach last: 8 to 16 rounds.
	last = Blast_Range(7, 16);
	for (k = 0; k <= last; k = k + 1)
	{
		// A quarter flies level, the others within 40 degrees of away.
		way = Blast_Side(away);
		if (random() < 0.75)
			way = normalize(away + way * (random() * 0.84));

		i = Blast_New(BLAST_SPARK, pic, place, way, Blast_Range(0.1, 0.15));
		blast_burst[i] = Blast_Range(120, 190);
		// Never longer than the way, so that the tip does not move back.
		blast_long[i] = blast_burst[i] * Blast_Range(0.85, 1);
		blast_size[i] = Blast_Range(1, 8);
		blast_colour[i] = '1 1 1';
	}
};

void(vector place, vector away) Blast_Bits =
{
	local float i, k, pic, last, luck, rare, speed;
	local vector way;

	// k starts at 0 and may reach last: 16 to 32 rounds.
	last = Blast_Range(15, 32);
	for (k = 0; k <= last; k = k + 1)
	{
		pic = Blast_Either(XM_FLECK1, XM_FLECK2);
		if (pic < 0)
			continue;

		// Much luck makes a bit small and fast. The eighth power is close to 0
		// for most, so only a few get the speed that takes them 2,000 up.
		luck = random();
		rare = luck * luck;
		rare = rare * rare;
		rare = rare * rare;
		speed = 50 + 700 * luck + 1040 * rare;
		way = away + Blast_Side(away) * (random() * 0.35);

		// Start a little off the surface the blast sits on.
		i = Blast_New(BLAST_BIT, pic, place + away * 2, way * speed, 3);
		blast_size[i] = 3 - 2 * luck;
		blast_colour[i] = '1 1 1' * Blast_Range(0.2, 0.333);
		blast_turn[i] = Blast_Range(-1, 1);
	}
};

void(vector place, vector away, vector light, float smoke, float fire, float bits) Blast_Start =
{
	if (!blast_ready)
		Blast_Setup();

	// The clock stood still while nothing was alive: begin anew.
	if (!blast_count)
	{
		blast_clock = 0;
		blast_seen = time;
	}

	if (smoke)
		Blast_Smoke(place, away, light);
	// Embers belong to the fire, sparks to the bits.
	if (fire)
	{
		Blast_Fire(place, away);
		Blast_Embers(place, away);
	}
	if (bits)
	{
		Blast_Sparks(place, away);
		Blast_Bits(place, away);
	}
};

// Draws one picture; right and up reach from its middle to its edges.
void(float pic, float how, vector mid, vector right, vector up, vector colour, float strength) Blast_Quad =
{
	R_BeginPolygon(sprmat_name[pic], how);
	R_PolygonVertex(mid - right + up, '0 0 0', colour, strength);
	R_PolygonVertex(mid + right + up, '1 0 0', colour, strength);
	R_PolygonVertex(mid + right - up, '1 1 0', colour, strength);
	R_PolygonVertex(mid - right - up, '0 1 0', colour, strength);
	R_EndPolygon();
};

// Where a piece of fire, ember or smoke is at this age: thrown out,
// stopped by the air, and creeping on all the time.
vector(float i, float age) Blast_Thrown =
{
	local float rest;

	rest = max(0, 1 - age / BLAST_STOP);
	rest = rest * rest * rest;
	return blast_place[i] + blast_way[i] * (blast_burst[i] * (1 - rest) + BLAST_CREEP * age);
};

// Moves one bit up to our clock. Returns FALSE when it is stuck in a wall.
float(float i) Blast_MoveBit =
{
	local vector from, to, fly, face;
	local float step, speed;

	if (blast_still[i])
		return TRUE;
	step = min(blast_clock - blast_moved[i], BLAST_STEP);
	if (step <= 0)
		return TRUE;

	from = blast_place[i];
	fly = blast_way[i];
	to = from + fly * step;
	to_z = to_z - 0.5 * BLAST_FALL * step * step;
	traceline(from, to, MOVE_NOMONSTERS, world);
	if (trace_allsolid)
		return FALSE;

	// Free flight, or on its way out of something it began in.
	if (trace_fraction == 1 || trace_startsolid)
	{
		fly_z = fly_z - BLAST_FALL * step;
		blast_place[i] = to;
		blast_way[i] = fly;
		blast_moved[i] = blast_clock;
		return TRUE;
	}

	// A hit. The time left after it is made up for in the next frame.
	face = trace_plane_normal;
	blast_place[i] = trace_endpos;
	blast_moved[i] = blast_clock - step * (1 - trace_fraction);
	blast_roll[i] = random() * 6.2832;
	blast_turn[i] = Blast_Range(-1, 1);

	// Mirror the speed at the moment of the hit and keep about half of it.
	fly_z = fly_z - BLAST_FALL * step * trace_fraction;
	speed = fly * face;
	if (speed < 0)
		fly = (fly - face * (2 * speed)) * Blast_Range(0.4, 0.6);

	// Slow on a floor: stay there.
	if (face_z > 0.7 && vlen(fly) < BLAST_SLOW)
	{
		blast_still[i] = TRUE;
		blast_turn[i] = 0;
		return TRUE;
	}

	speed = fly * face;
	if (speed < BLAST_HOP)
		fly = fly + face * (BLAST_HOP - speed);
	blast_way[i] = fly;
	return TRUE;
};

// Draws one piece. Returns 1 when it was drawn, 0 when it cannot be seen.
float(float kind, float i, float age, vector eye, vector ahead) Blast_Show =
{
	local vector mid, right, up, colour;
	local float part, rest, half, depth, strength, how, roll;

	part = age / blast_life[i];
	rest = 1 - part;
	colour = blast_colour[i];

	if (kind == BLAST_SPARK)
	{
		// The tail flies from the middle to the end of the way,
		// while the streak before it gets shorter.
		half = blast_long[i] * rest * 0.5;
		mid = blast_place[i] + blast_way[i] * (blast_burst[i] * part + half);
		if ((mid - eye) * ahead < 0 - half)
			return 0;
		up = blast_way[i] * half;
		right = normalize(crossproduct(mid - eye, blast_way[i])) * blast_size[i];
		Blast_Quad(blast_pic[i], DRAWFLAG_ADD, mid, right, up, colour, 1);
		return 1;
	}

	half = blast_size[i] * (1 + blast_grow[i] * part);
	how = DRAWFLAG_NORMAL;
	if (kind == BLAST_BIT)
	{
		mid = blast_place[i];
		if ((mid - eye) * ahead < 0 - half)
			return 0;
		strength = rest;
	}
	else
	{
		mid = Blast_Thrown(i, age);
		if (kind != BLAST_SMOKE)
			how = DRAWFLAG_ADD;
		// Colour and strength: a quarter is left after half the time.
		strength = rest * rest;
		colour = colour * strength;
		// Gone from 64 units before the eye on, and so behind it too.
		depth = (mid - eye) * ahead;
		strength = strength * bound(0, (depth - 64) / 64, 1);
	}
	if (strength <= 0)
		return 0;

	roll = blast_roll[i] + blast_turn[i] * age;
	right = (v_right * cos(roll) + v_up * sin(roll)) * half;
	up = (v_up * cos(roll) - v_right * sin(roll)) * half;
	Blast_Quad(blast_pic[i], how, mid, right, up, colour, strength);
	return 1;
};

float(vector eye, vector ahead) Blast_Draw =
{
	local float kind, i, before, after, age, alive, drawn;

	if (!blast_count)
		return 0;

	blast_clock = Blast_Now();
	blast_seen = time;
	makevectors(getproperty(VF_ANGLES));

	drawn = 0;
	for (kind = 0; kind < BLAST_KINDS; kind = kind + 1)
	{
		before = -1;
		i = blast_first[kind];
		while (i >= 0)
		{
			// Read this first: removing a piece changes its chain.
			after = blast_next[i];
			age = max(0, blast_clock - blast_born[i]);

			alive = TRUE;
			if (age >= blast_life[i])
				alive = FALSE;
			else if (kind == BLAST_BIT)
				alive = Blast_MoveBit(i);

			if (alive)
			{
				drawn = drawn + Blast_Show(kind, i, age, eye, ahead);
				before = i;
			}
			else
				Blast_Remove(kind, before);
			i = after;
		}
	}
	return drawn;
};
