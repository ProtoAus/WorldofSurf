// Rain and snow around the player.
//
// Once a frame Precip_Frame works out how many drops and flakes are due and
// picks a place for each one. How they look, fall and land is done elsewhere.
// Rain: every rain box is cut to a square around the player. The size of the
// piece and the density of the box give drops a second, and all boxes share
// one budget.
// Snow: flakes start around a point ahead of the player, so that a fast
// player flies into the snow and not out of it. Inside a snow box they fill a
// cube around that point, outside of all boxes they fill the boxes near it.
// What is left over of a drop or flake is kept for the next frame, so the
// number a second does not depend on the frame rate.

// Both limits may be set already, then those count.
#ifndef PR_RAIN_BUDGET
#define PR_RAIN_BUDGET 2400
#endif
#ifndef EM_TRAIL_BURST
#define EM_TRAIL_BURST 64
#endif

// Most boxes in a map.
#define PRECIP_BOXES 64
// Longest time counted for one frame, so that a hitch makes no gush.
#define PRECIP_MAX_TIME 0.075
// Most flakes a second, and most tries to place one in a frame.
#define PRECIP_SNOW_RATE 500
#define PRECIP_SNOW_TRIES 64

// The boxes near enough in this frame. Rain fills and uses the list first,
// then snow does the same.
float precip_near[PRECIP_BOXES];
// Only for rain: drops a second, and the piece of the box in the square.
float precip_rate[PRECIP_BOXES];
vector precip_lo[PRECIP_BOXES];
vector precip_hi[PRECIP_BOXES];
// Whose turn it is among the near snow boxes, kept from frame to frame.
float precip_turn;

// A random vector between lo and hi, each part for itself.
vector(vector lo, vector hi) Precip_Random =
{
	local vector d;

	d = hi - lo;
	d_x = d_x * random();
	d_y = d_y * random();
	d_z = d_z * random();
	return lo + d;
};

// The spot between lo and hi that is nearest to p.
vector(vector p, vector lo, vector hi) Precip_Clamp =
{
	p_x = bound(lo_x, p_x, hi_x);
	p_y = bound(lo_y, p_y, hi_y);
	p_z = bound(lo_z, p_z, hi_z);
	return p;
};

// TRUE if p lies in box i.
float(vector p, float i) Precip_InBox =
{
	local vector lo, hi;

	lo = pr_min[i];
	hi = pr_max[i];
	if (p_x < lo_x || p_x > hi_x)
		return FALSE;
	if (p_y < lo_y || p_y > hi_y)
		return FALSE;
	if (p_z < lo_z || p_z > hi_z)
		return FALSE;
	return TRUE;
};

// The first of the near boxes that p lies in, -1 if there is none.
float(vector p, float boxes) Precip_FindBox =
{
	local float i, k;

	for (k = 0; k < boxes; k = k + 1)
	{
		i = precip_near[k];
		if (Precip_InBox(p, i))
			return i;
	}
	return -1;
};

void(vector eye, float dt) Precip_Rain =
{
	local float i, k, n, boxes, persec, total, share, due, sky, middle, start;
	local vector lo, hi, sqlo, sqhi;

	// The square around the player, seen from above.
	sqlo = eye - '750 750 0';
	sqhi = eye + '750 750 0';

	// Find the boxes that reach into it and what they ask for together.
	boxes = 0;
	total = 0;
	for (i = 0; i < pr_n; i = i + 1)
	{
		if (pr_type[i] != 0)
			continue;
		lo = pr_min[i];
		hi = pr_max[i];
		if (lo_x >= sqhi_x || hi_x <= sqlo_x)
			continue;
		if (lo_y >= sqhi_y || hi_y <= sqlo_y)
			continue;

		// Cut to the square; hi_z stays the top of the box.
		lo_x = max(lo_x, sqlo_x);
		lo_y = max(lo_y, sqlo_y);
		hi_x = min(hi_x, sqhi_x);
		hi_y = min(hi_y, sqhi_y);

		// At 255 one drop a second for every 1,000 square units.
		persec = (hi_x - lo_x) * (hi_y - lo_y) / 1000 * pr_amt[i] / 255;
		if (persec <= 0)
			continue;

		precip_near[boxes] = i;
		precip_rate[boxes] = persec;
		precip_lo[boxes] = lo;
		precip_hi[boxes] = hi;
		boxes = boxes + 1;
		total = total + persec;
	}

	// Over the budget all boxes get less, in the same proportion.
	share = 1;
	if (total > PR_RAIN_BUDGET)
		share = PR_RAIN_BUDGET / total;

	// The feet are 64 under the eye: drops start 512 over them, and the
	// middle of the player is 36 over them.
	sky = eye_z - 64 + 512;
	middle = eye_z - 64 + 36;

	for (k = 0; k < boxes; k = k + 1)
	{
		// Only the part of a drop is kept. Whole drops over the limit are
		// lost, or they would all come in the next frames.
		i = precip_near[k];
		due = pr_acc[i] + precip_rate[k] * share * dt;
		n = floor(due);
		pr_acc[i] = due - n;
		if (n < 1)
			continue;
		n = min(n, EM_TRAIL_BURST);

		lo = precip_lo[k];
		hi = precip_hi[k];
		start = min(sky, hi_z);
		while (n > 0)
		{
			Emit_RainDrop(lo, hi, start, middle);
			n = n - 1;
		}
	}
};

void(vector eye, float dt) Precip_Snow =
{
	local float i, n, boxes, inside, pace, reach, percent, room, tries;
	local vector ahead, lo, hi, boxlo, boxhi, spot, drift;

	// Is the player in a snow box? A map without snow is done after this.
	boxes = 0;
	inside = FALSE;
	for (i = 0; i < pr_n; i = i + 1)
	{
		if (pr_type[i] != 3)
			continue;
		boxes = boxes + 1;
		if (Precip_InBox(eye, i))
		{
			inside = TRUE;
			break;
		}
	}
	if (boxes == 0)
		return;

	// The point: where the player will be, and further where they look.
	// The level view direction is made from v_right, which still works when
	// they look straight up or down.
	pace = vlen(pmove_vel);
	makevectors(getproperty(VF_ANGLES));
	ahead = normalize([0 - v_right_y, v_right_x, 0]);
	ahead = eye + pmove_vel * 1.25 + ahead * (64 + pace * 0.4);

	// How far from the point flakes may start, and the cube of that size.
	if (inside)
		reach = 256 + pace * 0.5;
	else
		reach = 1024;
	lo = ahead - '1 1 1' * reach;
	hi = ahead + '1 1 1' * reach;

	// Find the snow boxes that are near enough.
	boxes = 0;
	for (i = 0; i < pr_n; i = i + 1)
	{
		if (pr_type[i] != 3)
			continue;
		boxlo = pr_min[i];
		boxhi = pr_max[i];
		if (boxlo_x > hi_x || boxhi_x < lo_x)
			continue;
		if (boxlo_y > hi_y || boxhi_y < lo_y)
			continue;
		if (boxlo_z > hi_z || boxhi_z < lo_z)
			continue;
		if (!inside)
		{
			// From outside the true distance counts, not the cube.
			spot = Precip_Clamp(ahead, boxlo, boxhi);
			if (vlen(spot - ahead) > reach)
				continue;
		}
		precip_near[boxes] = i;
		boxes = boxes + 1;
	}
	if (boxes == 0)
		return;

	// The first near box sets the density for all; 0 means all of it.
	i = precip_near[0];
	percent = pr_amt[i];
	if (percent <= 0 || percent > 100)
		percent = 100;

	pr_sacc = pr_sacc + PRECIP_SNOW_RATE * percent / 100 * dt;
	n = floor(pr_sacc);
	pr_sacc = pr_sacc - n;
	if (n < 1)
		return;

	room = Precip_FlakeRoom();
	tries = 0;
	while (n > 0 && room > 0 && tries < PRECIP_SNOW_TRIES)
	{
		tries = tries + 1;
		if (inside)
		{
			// A spot in no box is not made up for: less snow at the edge.
			n = n - 1;
			spot = Precip_Random(lo, hi);
			i = Precip_FindBox(spot, boxes);
			if (i < 0)
				continue;
		}
		else
		{
			// The next box in turn, cut to the cube around the point.
			if (precip_turn >= boxes)
				precip_turn = 0;
			i = precip_near[precip_turn];
			precip_turn = precip_turn + 1;
			boxlo = Precip_Clamp(pr_min[i], lo, hi);
			boxhi = Precip_Clamp(pr_max[i], lo, hi);
			spot = Precip_Random(boxlo, boxhi);

			// A corner of the cube is too far away: try again.
			if (vlen(spot - ahead) > reach)
				continue;
			n = n - 1;
		}

		// Slowly down, with a little drift to some side, at most to the
		// bottom of the box.
		drift = Precip_Random('-5 -5 -53', '5 5 -37');
		boxlo = pr_min[i];
		if (Precip_FlakeShow(spot, drift, boxlo_z))
			room = room - 1;
	}
};

void(vector eye, float ft, float norain) Precip_Frame =
{
	local float dt;

	if (pr_n < 1)
		return;

	dt = min(ft, PRECIP_MAX_TIME);
	if (!norain)
		Precip_Rain(eye, dt);
	Precip_Snow(eye, dt);
};
