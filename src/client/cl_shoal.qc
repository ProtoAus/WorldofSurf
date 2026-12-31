// Shoal: the fish in the ponds of a map. Decoration only, every player has their own.
//
// Ten times a second each fish thinks: is it frightened, does it swim, slow down or
// stand, where are the others, the edge of the pond and the walls. The result is a
// wanted speed and a wanted bend. Every frame speed and bend glide towards these, and
// the fish moves the way its head points, so it looks the same at any frame rate.
// Places are kept relative to the middle of the pond: small numbers stay exact even
// when a frame is only a thousandth of a second long.

// What our code reads: the place and the turn of every fish.
vector *shoal_place;
float *shoal_turn;

// What a fish is doing.
const float shoal_stand = 0;
const float shoal_swim = 1;
const float shoal_slow = 2;

// One entry for each fish.
vector *shoal_spot;		// place, seen from the middle of the pond
float *shoal_head;		// turn without the wagging, degrees
float *shoal_rate;		// how fast it turns now, degrees a second, left is positive
float *shoal_bend;		// how fast it wants to turn
float *shoal_speed;		// units a second
float *shoal_goal;		// the speed it wants
float *shoal_gain;		// how quickly the speed may change, units a second each second
float *shoal_room;		// free water ahead, units
float *shoal_pace;		// its own usual speed
float *shoal_mood;		// stand, swim or slow
float *shoal_left;		// seconds left to stand or to swim
float *shoal_wag;		// seconds since it set off, 5 or more: no wagging
float *shoal_lean;		// the bend it leans to, degrees a second at its usual speed
float *shoal_leantime;	// seconds until it leans to the other side
float *shoal_notice;	// how far ahead it notices a wall
float *shoal_dodge;		// side it turns to because of a wall: 1 left, -1 right, 0 none
float *shoal_push;		// push away from a wall beside it, -1 to 1
float *shoal_scared;	// seconds it still flees
float *shoal_fear;		// 1 while it flees, then slowly down to 0
float *shoal_boost;		// how many times its pace it flees with
float *shoal_jink;		// quick turn while it flees, degrees a second
float *shoal_jinktime;	// seconds until the next quick turn
float *shoal_sees;		// 20 for each fish: does it see that fish of its pond

// One entry for each pond.
vector *shoal_middle;
float *shoal_reach;		// a hair less than the map says, so rounding never leads outside
float *shoal_first;		// number of its first fish
float *shoal_size;		// how many fish
float *shoal_due;		// seconds until its fish think again
float *shoal_beat;		// 0 to 9, whose turn it is to look for the others
float *shoal_side;		// 1 or -1, the side where the fish feel for walls this time

float shoal_ponds;
float shoal_fishes;
float shoal_last;		// the clock at the last frame
float shoal_ready;		// the arrays are there

// Makes the arrays, once.
void() Shoal_Setup =
{
	if (shoal_ready)
		return;
	shoal_ready = 1;

	shoal_place = memalloc(sizeof(vector) * 512);
	shoal_turn = memalloc(sizeof(float) * 512);
	shoal_spot = memalloc(sizeof(vector) * 512);
	shoal_head = memalloc(sizeof(float) * 512);
	shoal_rate = memalloc(sizeof(float) * 512);
	shoal_bend = memalloc(sizeof(float) * 512);
	shoal_speed = memalloc(sizeof(float) * 512);
	shoal_goal = memalloc(sizeof(float) * 512);
	shoal_gain = memalloc(sizeof(float) * 512);
	shoal_room = memalloc(sizeof(float) * 512);
	shoal_pace = memalloc(sizeof(float) * 512);
	shoal_mood = memalloc(sizeof(float) * 512);
	shoal_left = memalloc(sizeof(float) * 512);
	shoal_wag = memalloc(sizeof(float) * 512);
	shoal_lean = memalloc(sizeof(float) * 512);
	shoal_leantime = memalloc(sizeof(float) * 512);
	shoal_notice = memalloc(sizeof(float) * 512);
	shoal_dodge = memalloc(sizeof(float) * 512);
	shoal_push = memalloc(sizeof(float) * 512);
	shoal_scared = memalloc(sizeof(float) * 512);
	shoal_fear = memalloc(sizeof(float) * 512);
	shoal_boost = memalloc(sizeof(float) * 512);
	shoal_jink = memalloc(sizeof(float) * 512);
	shoal_jinktime = memalloc(sizeof(float) * 512);
	shoal_sees = memalloc(sizeof(float) * 10240);

	shoal_middle = memalloc(sizeof(vector) * 64);
	shoal_reach = memalloc(sizeof(float) * 64);
	shoal_first = memalloc(sizeof(float) * 64);
	shoal_size = memalloc(sizeof(float) * 64);
	shoal_due = memalloc(sizeof(float) * 64);
	shoal_beat = memalloc(sizeof(float) * 64);
	shoal_side = memalloc(sizeof(float) * 64);
};

// The direction, one unit long, of a turn in degrees.
vector(float deg) Shoal_Way =
{
	local float r;
	r = deg * 0.01745329;
	return [cos(r), sin(r), 0];
};

// The quickest turn at a speed: 25 degrees a second when standing, 200 at full flight.
float(float fast) Shoal_MostTurn =
{
	return 25 + 1.75 * fast;
};

// How far it is from a spot along f to the edge of the pond.
float(vector spot, vector f, float reach) Shoal_ToEdge =
{
	local float along;
	along = spot * f;
	return sqrt(max(0, along * along + reach * reach - spot * spot)) - along;
};

// How hard to turn to get from looking along f to looking along d:
// 1 is hard left, -1 hard right. pref is the side to take when d is right behind.
float(vector f, vector d, float pref) Shoal_Toward =
{
	local float s;
	s = f_x * d_y - f_y * d_x;
	if (f * d >= 0)
		return s;
	if (fabs(s) < 0.2)
		return pref;
	if (s > 0)
		return 1;
	return -1;
};

// How far fish i could swim in a direction, up to 75 units: walls and edge both count.
float(float i, float p, float deg) Shoal_Open =
{
	local vector f, here;
	f = Shoal_Way(deg);
	here = shoal_place[i];
	traceline(here, here + f * 75, MOVE_NOMONSTERS, world);
	return min(trace_fraction * 75, Shoal_ToEdge(shoal_spot[i], f, shoal_reach[p]));
};

// The side with more free water, or pref if there is no difference.
float(float i, float p, float pref) Shoal_FreeSide =
{
	local float toleft, toright;
	toleft = Shoal_Open(i, p, shoal_head[i] + 60);
	toright = Shoal_Open(i, p, shoal_head[i] - 60);
	if (toleft > toright + 1)
		return 1;
	if (toright > toleft + 1)
		return -1;
	return pref;
};

// A standing fish starts to swim, with a wagging body.
void(float i) Shoal_SetOff =
{
	shoal_mood[i] = shoal_swim;
	shoal_left[i] = 2 + random() * 8;
	shoal_dodge[i] = 0;
	// a wag that still runs goes on, a new one would make the head jump
	if (shoal_wag[i] >= 5)
		shoal_wag[i] = 0;
};

// The player is near: flee. Called again as long as they stay near.
void(float i) Shoal_Scare =
{
	if (shoal_fear[i] <= 0)
	{
		shoal_boost[i] = 4 + random();
		shoal_jinktime[i] = 0;
	}
	if (shoal_mood[i] == shoal_stand)
		Shoal_SetOff(i);
	shoal_mood[i] = shoal_swim;
	shoal_fear[i] = 1;
	shoal_scared[i] = 5 + random() * 10;
};

// A tenth of a second in the life of a fish: fright, resting and swimming, leaning.
void(float i, float p) Shoal_Life =
{
	local float n;

	if (shoal_scared[i] > 0)
		shoal_scared[i] = shoal_scared[i] - 0.1;
	else if (shoal_fear[i] > 0)
		shoal_fear[i] = max(0, shoal_fear[i] - 0.1 / 12);

	if (shoal_fear[i] > 0)
	{
		// fleeing or calming down: fast, with quick turns, and no rest
		shoal_jinktime[i] = shoal_jinktime[i] - 0.1;
		if (shoal_jinktime[i] <= 0)
		{
			shoal_jinktime[i] = 0.3 + random() * 0.9;
			shoal_jink[i] = (random() * 2 - 1) * 120;
		}
		shoal_goal[i] = shoal_pace[i] * (1 + shoal_fear[i] * (shoal_boost[i] - 1));
		shoal_gain[i] = shoal_pace[i] * 4;
	}
	else
	{
		shoal_left[i] = shoal_left[i] - 0.1;
		if (shoal_mood[i] == shoal_slow)
		{
			if (shoal_speed[i] <= 0)
			{
				shoal_mood[i] = shoal_stand;
				shoal_left[i] = 10 + random() * 20;
			}
		}
		else if (shoal_left[i] <= 0)
		{
			if (shoal_mood[i] == shoal_stand)
				Shoal_SetOff(i);
			else
			{
				// from now on slower and slower, for 10 to 20 seconds
				shoal_mood[i] = shoal_slow;
				shoal_goal[i] = 0;
				shoal_gain[i] = max(1, shoal_speed[i]) / (10 + random() * 10);
			}
		}
		if (shoal_mood[i] == shoal_swim)
		{
			shoal_goal[i] = shoal_pace[i];
			shoal_gain[i] = shoal_pace[i] * 0.5;
		}
	}

	// lean to the other side now and then, in a small pond with tighter bends
	shoal_leantime[i] = shoal_leantime[i] - 0.1;
	if (shoal_leantime[i] <= 0)
	{
		shoal_leantime[i] = 10 + random() * 20;
		n = (1 + random() * 4) * bound(1, 150 / shoal_reach[p], 6);
		if (shoal_lean[i] > 0)
			n = 0 - n;
		shoal_lean[i] = n;
	}
};

// Finds out which of the later fish of the pond fish i can see. It holds both ways,
// so every pair is looked at only once.
void(float i, float p) Shoal_Sight =
{
	local float k, first, last, seen;

	first = shoal_first[p];
	last = first + shoal_size[p];
	for (k = i + 1; k < last; k = k + 1)
	{
		seen = 0;
		if (vlen(shoal_spot[k] - shoal_spot[i]) < 100)
		{
			traceline(shoal_place[i], shoal_place[k], MOVE_NOMONSTERS, world);
			if (trace_fraction >= 1)
				seen = 1;
		}
		shoal_sees[i * 20 + k - first] = seen;
		shoal_sees[k * 20 + i - first] = seen;
	}
};

// The bend, in degrees a second, that the other fish cause: a little towards those
// it sees, but away from those that are too close.
float(float i, float p, vector f, float pref) Shoal_Crowd =
{
	local float k, last, row, dist, turning;
	local vector d, group, away;

	group = '0 0 0';
	away = '0 0 0';
	last = shoal_first[p] + shoal_size[p];
	row = i * 20 - shoal_first[p];
	for (k = shoal_first[p]; k < last; k = k + 1)
	{
		// a fish never counts as seen by itself
		if (!shoal_sees[row + k])
			continue;
		d = shoal_spot[k] - shoal_spot[i];
		dist = vlen(d);
		if (dist <= 0 || dist > 100)
			continue;
		d = d * (1 / dist);
		if (dist < 25)
			away = away - d * (1 - dist / 25);
		else
			group = group + d;
	}

	turning = 7 * (shoal_speed[i] / shoal_pace[i]) * Shoal_Toward(f, normalize(group), pref);
	turning = turning + Shoal_MostTurn(shoal_speed[i]) * 0.7 * min(1, 2 * vlen(away))
		* Shoal_Toward(f, normalize(away), pref);
	return turning;
};

// Fish i decides how it wants to go on for the next tenth of a second.
// close: the player is near enough to the pond to frighten somebody.
void(float i, float p, vector player, float close) Shoal_Think =
{
	local vector f, here, spot;
	local float most, want, pref, look, edge, press, ahead, side, hard;

	if (close)
	{
		if (vlen(player - shoal_place[i]) <= 75)
			Shoal_Scare(i);
	}
	Shoal_Life(i, p);
	if (shoal_mood[i] == shoal_stand)
	{
		shoal_bend[i] = 0;
		return;
	}

	spot = shoal_spot[i];
	here = shoal_place[i];
	f = Shoal_Way(shoal_head[i]);
	most = Shoal_MostTurn(shoal_speed[i]);

	// the side to take when both are as good: away from a wall, else where it leans to
	pref = 1;
	if (shoal_push[i] < 0)
		pref = -1;
	else if (shoal_push[i] == 0 && shoal_lean[i] < 0)
		pref = -1;

	// long bends, quick turns in fright, and the others
	want = shoal_lean[i] * (shoal_speed[i] / shoal_pace[i]) + shoal_jink[i] * shoal_fear[i];
	want = want + Shoal_Crowd(i, p, f, pref);

	// how much the edge of the pond matters: 0 far away, 1 close ahead
	look = shoal_notice[i];
	edge = Shoal_ToEdge(spot, f, shoal_reach[p]);
	press = min(look + 0.3 * shoal_speed[i], shoal_reach[p]);
	press = bound(0, 1.5 * (1 - edge / press), 1);

	// a wall ahead: choose a side once and keep to it until the way is free,
	// so in a dead end the fish turns right round
	traceline(here, here + f * look, MOVE_NOMONSTERS, world);
	ahead = trace_fraction;
	if (ahead < 1)
	{
		// 12 units are for the front half of the fish
		shoal_room[i] = min(edge, ahead * look - 12);
		if (!shoal_dodge[i])
			shoal_dodge[i] = Shoal_FreeSide(i, p, pref);
	}
	else
	{
		shoal_room[i] = min(edge, look);
		if (press < 0.5)
			shoal_dodge[i] = 0;
	}

	// turn off before the edge; weak pressure is enough to swim along it
	if (press > 0)
	{
		side = shoal_dodge[i];
		if (!side)
			side = Shoal_Toward(f, normalize(spot * -1), pref);
		want = want * (1 - press) + most * side * press;
	}

	if (ahead < 1)
	{
		// the nearer the wall, the harder the turn; in fright always hard
		hard = max(shoal_fear[i], bound(0.3, 1.3 - ahead, 1));
		want = want * (1 - hard) + most * shoal_dodge[i] * hard;
		shoal_push[i] = 0;
	}
	else if (!shoal_dodge[i])
	{
		// feel for a wall beside the fish, left and right by turns
		side = shoal_side[p];
		traceline(here, here + Shoal_Way(shoal_head[i] + side * 40) * 30, MOVE_NOMONSTERS, world);
		if (trace_fraction < 1)
			shoal_push[i] = (trace_fraction - 1) * side;
		else if (shoal_push[i] * side < 0)
			shoal_push[i] = 0;
		want = want + most * shoal_push[i];
	}

	shoal_bend[i] = bound(0 - most, want, most);
};

// All fish of a pond think. Each time one or two of them also look for the others,
// so everybody has done it once a second.
void(float p, vector player) Shoal_ThinkPond =
{
	local float i, first, last, close;

	first = shoal_first[p];
	last = first + shoal_size[p];
	close = (vlen(player - shoal_middle[p]) <= shoal_reach[p] + 75);

	for (i = first + shoal_beat[p]; i < last; i = i + 10)
		Shoal_Sight(i, p);
	shoal_beat[p] = shoal_beat[p] + 1;
	if (shoal_beat[p] >= 10)
		shoal_beat[p] = 0;

	shoal_side[p] = 0 - shoal_side[p];
	for (i = first; i < last; i = i + 1)
		Shoal_Think(i, p, player, close);
};

// Moves fish i on by a part of a second.
void(float i, float p, float part) Shoal_Move =
{
	local vector spot;
	local float fast, room, most, rate, head, deg, age;

	// speed: glide to the wanted one, but brake where the free water ends
	fast = shoal_speed[i];
	room = shoal_room[i];
	most = max(0, room * 4);
	if (fast > most)
		fast = max(most, fast - 400 * part);
	else
	{
		rate = shoal_gain[i] * part;
		fast = min(most, fast + bound(0 - rate, shoal_goal[i] - fast, rate));
	}
	if (room <= 0)
		fast = 0;

	// turn: glide to the wanted bend, never quicker than this speed allows
	most = Shoal_MostTurn(fast);
	rate = shoal_rate[i];
	rate = rate + bound(-4 * most * part, shoal_bend[i] - rate, 4 * most * part);
	rate = bound(0 - most, rate, most);
	shoal_rate[i] = rate;
	head = shoal_head[i] + rate * part;
	if (head >= 360)
		head = head - 360;
	else if (head < 0)
		head = head + 360;
	shoal_head[i] = head;

	// wagging after setting off: from 3 swings a second and 6 degrees down to nothing
	deg = head;
	age = shoal_wag[i];
	if (age < 5)
	{
		age = age + part;
		shoal_wag[i] = age;
		if (age < 5)
			deg = head + 6 * min(1, age * 4) * (1 - age * 0.2)
				* sin(6.283185 * (3 * age - 0.24 * age * age));
	}
	shoal_turn[i] = deg;

	// swim where the head points; a step that would leave the pond is not made
	spot = shoal_spot[i] + Shoal_Way(deg) * (fast * part);
	if (vlen(spot) > shoal_reach[p])
		fast = 0;
	else
	{
		shoal_spot[i] = spot;
		shoal_place[i] = shoal_middle[p] + spot;
	}
	shoal_speed[i] = fast;
	shoal_room[i] = room - fast * part;
};

// A place to start for fish i: in sight of the middle, and if a few tries
// allow it not too close to the fish that are there already.
vector(float i, float p) Shoal_StartSpot =
{
	local vector f, spot, keep;
	local float tries, k, dist, free, gap, best;

	keep = '0 0 0';
	best = -1;
	for (tries = 0; tries < 8; tries = tries + 1)
	{
		f = Shoal_Way(random() * 360);
		dist = shoal_reach[p] * 0.9 * sqrt(random());
		traceline(shoal_middle[p], shoal_middle[p] + f * (dist + 12), MOVE_NOMONSTERS, world);
		if (trace_fraction < 1)
		{
			// stay in front of the wall, half way to it if it is very near
			free = (dist + 12) * trace_fraction;
			dist = min(dist, max(free - 12, free * 0.5));
		}
		spot = f * dist;

		gap = 1000;
		for (k = shoal_first[p]; k < i; k = k + 1)
			gap = min(gap, vlen(spot - shoal_spot[k]));
		if (gap > best)
		{
			best = gap;
			keep = spot;
		}
		if (best >= 30)
			break;
	}
	return keep;
};

// A new map: no ponds, no fish.
void() Shoal_Clear =
{
	Shoal_Setup();
	shoal_ponds = 0;
	shoal_fishes = 0;
	shoal_last = time;
};

// One more pond with its fish.
void(vector middle, float reach, float count) Shoal_Add =
{
	local float p, i, k, last, chance;

	Shoal_Setup();
	p = shoal_ponds;
	shoal_ponds = p + 1;
	shoal_middle[p] = middle;
	shoal_reach[p] = reach * 0.99;
	shoal_first[p] = shoal_fishes;
	shoal_size[p] = count;
	// every pond thinks at its own moment, so the work is spread over the frames
	shoal_due[p] = random() * 0.1;
	shoal_beat[p] = 0;
	shoal_side[p] = 1;

	last = shoal_fishes + count;
	for (i = shoal_fishes; i < last; i = i + 1)
	{
		shoal_spot[i] = Shoal_StartSpot(i, p);
		shoal_place[i] = middle + shoal_spot[i];
		shoal_head[i] = random() * 360;
		shoal_turn[i] = shoal_head[i];
		shoal_rate[i] = 0;
		shoal_bend[i] = 0;
		shoal_room[i] = 10;		// enough until it thinks for the first time
		shoal_pace[i] = 10 + random() * 10;
		shoal_notice[i] = 40 + random() * 35;
		shoal_wag[i] = 5;
		shoal_dodge[i] = 0;
		shoal_push[i] = 0;
		shoal_scared[i] = 0;
		shoal_fear[i] = 0;
		shoal_boost[i] = 4;
		shoal_jink[i] = 0;
		shoal_jinktime[i] = 0;

		// only the side counts here, the first thought makes a real bend of it
		shoal_lean[i] = 1;
		if (random() < 0.5)
			shoal_lean[i] = -1;
		shoal_leantime[i] = 0;

		// start in the middle of life: about half stand, some swim, the rest slow down
		chance = random();
		if (chance < 0.49)
		{
			shoal_mood[i] = shoal_stand;
			shoal_left[i] = random() * (10 + random() * 20);
			shoal_speed[i] = 0;
			shoal_goal[i] = 0;
			shoal_gain[i] = 0;
		}
		else if (chance < 0.64)
		{
			shoal_mood[i] = shoal_swim;
			shoal_left[i] = random() * (2 + random() * 8);
			shoal_speed[i] = shoal_pace[i];
			shoal_goal[i] = shoal_pace[i];
			shoal_gain[i] = shoal_pace[i] * 0.5;
		}
		else
		{
			shoal_mood[i] = shoal_slow;
			shoal_left[i] = 0;
			shoal_speed[i] = shoal_pace[i] * random();
			shoal_goal[i] = 0;
			shoal_gain[i] = shoal_pace[i] / (10 + random() * 10);
		}

		for (k = 0; k < 20; k = k + 1)
			shoal_sees[i * 20 + k] = 0;
	}
	shoal_fishes = last;
};

// Once a frame: moves all fish that are not too far from the eye.
void(vector eye, vector player) Shoal_Frame =
{
	local float gone, rest, part, p, i, last;

	gone = time - shoal_last;
	shoal_last = time;
	// after a break they simply go on from where they are
	if (gone <= 0 || gone > 0.25)
		return;

	for (p = 0; p < shoal_ponds; p = p + 1)
	{
		// the edge as the map gives it, more than 3000 units away: let them stand
		if (vlen(eye - shoal_middle[p]) > shoal_reach[p] / 0.99 + 3000)
			continue;

		last = shoal_first[p] + shoal_size[p];
		// a long frame is done in short parts, so nobody misses a wall
		rest = gone;
		while (rest > 0)
		{
			part = min(rest, 0.05);
			rest = rest - part;

			shoal_due[p] = shoal_due[p] - part;
			if (shoal_due[p] <= 0)
			{
				shoal_due[p] = shoal_due[p] + 0.1;
				Shoal_ThinkPond(p, player);
			}

			// a fish that stands quite still needs no work
			for (i = shoal_first[p]; i < last; i = i + 1)
			{
				if (shoal_mood[i] != shoal_stand || shoal_rate[i] != 0 || shoal_wag[i] < 5)
					Shoal_Move(i, p, part);
			}
		}
	}
};
