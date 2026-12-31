// Where lightning goes, and which way thrown pieces fly.
//
// Bolt_Strike(i) makes one strike of sparking place i.
// A coil sends a bunch of bolts out. The circle seen from above is cut into
// one slice for each bolt, and every bolt gets a chance direction in its own
// slice, so they go to all sides without looking like an even star.
// A cable makes one bolt between solid things, or none if there is nothing.
//
// Throw_Way(...) gives a chance direction round "ahead" for a thrower. It
// stands at the end and needs nothing from the lightning part.

// A direction of length 1: turn is the angle seen from above, in radians,
// z is the height from -1 (straight down) to 1 (straight up).
vector(float turn, float z) Bolt_Way =
{
	local float flat;

	flat = sqrt(max(0, 1 - z * z));
	return [cos(turn) * flat, sin(turn) * flat, z];
};

// Any direction at all, each one equally likely.
vector() Bolt_AnyWay =
{
	return Bolt_Way(random() * 6.283185, random() * 2 - 1);
};

// A bunch of bolts from the place to all sides.
void(float i) Bolt_Coil =
{
	local float lo, hi, n, k, look, band, good;
	local float reach, wide, last, turn, slice, loose;
	local vector org, way, to;

	org = fx_org[i];
	reach = fx_rad[i];

	// a whole number of bolts, each number equally likely
	lo = rint(min(fx_b0[i], fx_b1[i]));
	hi = rint(max(fx_b0[i], fx_b1[i]));
	n = lo + floor(random() * (hi - lo + 1));
	n = bound(1, min(n, hi), 32);

	// one width and one time for the whole strike
	wide = fx_w0[i] + random() * (fx_w1[i] - fx_w0[i]);
	last = fx_l0[i] + random() * (fx_l1[i] - fx_l0[i]);

	// Every strike is turned differently. A bolt may lie anywhere in the
	// used part of its slice. With few bolts that part is smaller, so that
	// two bolts never go the same way.
	turn = random() * 6.283185;
	slice = 6.283185 / n;
	loose = 1 - 1 / n;

	for (k = 0; k < n; k = k + 1)
	{
		// Up to four looks, each in another one of four height bands from
		// steep down to steep up. That finds a near floor or ceiling fast.
		band = floor(random() * 4);
		good = FALSE;
		to = org;
		for (look = 0; look < 4; look = look + 1)
		{
			if (band > 3)
				band = 0;
			way = Bolt_Way(turn + (k + random() * loose) * slice, (band + random()) * 0.5 - 1);
			traceline(org, org + way * reach, MOVE_NOMONSTERS, world);
			if (trace_fraction >= 1)
			{
				// free air: keep this end in case nothing better comes
				to = trace_endpos;
				good = TRUE;
			}
			else if (trace_fraction > 0.01)
			{
				// it ends on something, no more looks needed
				to = trace_endpos;
				good = TRUE;
				break;
			}
			// else the place touches a wall on this side, look elsewhere
			band = band + 1;
		}

		// not good only if the place is shut in on every side we tried
		if (good)
			Fx_ArcAdd(i, org, to, wide, last, 1);
	}
};

// One bolt that has something solid at its end, or at both ends.
void(float i) Bolt_Cable =
{
	local float look, reach;
	local vector org, way, back, from, to;

	org = fx_org[i];
	reach = fx_rad[i];

	for (look = 0; look < 10; look = look + 1)
	{
		way = Bolt_AnyWay();
		traceline(org, org + way * reach, MOVE_NOMONSTERS, world);
		if (trace_fraction >= 1)
			continue;
		from = org;
		to = trace_endpos;

		if (fx_b0[i] <= 0)
		{
			// The bolt starts at what we just found. From there look past
			// the place, up to 30 degrees off the straight way back. Both
			// ends of this look are within reach of the place, so what it
			// hits is too, and nothing can be in between.
			from = to;
			back = normalize(Bolt_AnyWay() * 0.5 - way);
			// begin a little off the surface, not inside it
			traceline(from - way * 0.25, org + back * reach, MOVE_NOMONSTERS, world);
			if (trace_fraction >= 1)
				continue;
			to = trace_endpos;
			// stopped before it came past the place: not the other side
			if ((to - org) * way >= 0)
				continue;
		}

		// no stubs
		if (vlen(to - from) < reach * 0.1)
			continue;

		Fx_ArcAdd(i, from, to, fx_w0[i], fx_l0[i], 0);
		return;
	}
};

// One strike of place i.
void(float i) Bolt_Strike =
{
	// without any reach there is nowhere to go
	if (fx_rad[i] <= 0)
		return;

	if (fx_cls[i] == FX_CLS_BEAMARC)
		Bolt_Cable(i);
	else
		Bolt_Coil(i);
};

// A chance direction of length 1 for a thrown piece. We take the point one
// step ahead and move it by chance: sideways within a round disc, and forward
// or back by up to the spread. The way to the moved point is the direction.
// Up to a spread of 1 the point never gets behind the thrower.
vector(vector ahead, vector right, vector up, float spread) Throw_Way =
{
	local float turn, off, fore;
	local vector way;

	if (spread <= 0)
		return ahead;

	// the root spreads the points evenly over the disc
	turn = random() * 6.283185;
	off = sqrt(random()) * 1.13 * spread;
	fore = 1 + (1 - 2 * random()) * spread;
	way = ahead * fore + right * (cos(turn) * off) + up * (sin(turn) * off);

	// the point fell right onto the thrower: that has no direction
	if (vlen(way) < 0.001)
		return ahead;
	return normalize(way);
};
