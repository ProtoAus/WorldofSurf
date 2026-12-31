// Throwing a player: how fast, and whether at all.
//
// Throw_Velocity works out how long the flight takes. That settles the
// velocity: the way divided by the time, plus half of what gravity takes away
// in that time. The ordinary throw takes as long as a straight line at the
// map's speed. The exact throw starts at just that speed, and has a flat
// (short) and a steep (long) flight to pick from.
// Throw_Allowed tells whether a player comes in at about the right speed and
// heads the right way.
// Both only compute and change nothing.

vector(vector from, vector to, vector moving, float speed, float gravity, float exact, float choice) Throw_Velocity =
{
	local vector way;
	local float dist, sidesq, climb, spare, sum, seconds;

	way = to - from;
	dist = vlen(way);
	if (dist <= 0 || speed <= 0)
		return '0 0 0';

	// the ordinary throw, also used when there is no exact one
	seconds = dist / speed;

	sidesq = way_x * way_x + way_y * way_y;
	if (exact != 0 && sqrt(sidesq) >= 0.001)
	{
		// climb is dist + way_z. For a target below, that would subtract two
		// nearly equal numbers, so use the same value written as a division.
		if (way_z < 0)
			climb = sidesq / (dist - way_z);
		else
			climb = dist + way_z;

		// What is left of the squared speed after reaching the target.
		// Below 0 it is out of reach, but a target at the very limit may
		// land a hair below 0 by rounding, and still counts as reached.
		spare = speed * speed - gravity * climb;
		if (spare + speed * speed * 0.0000005 >= 0)
		{
			// Setting the length of the velocity to speed gives a quadratic
			// equation for the squared time. Its two answers, as times, are
			// 2 * dist / sum (flat) and sum / gravity (steep). No fourth
			// powers are needed this way, and sum is never 0.
			sum = sqrt(max(0, spare)) + sqrt(speed * speed + gravity * (dist - way_z));

			// The steep velocity less the flat one points along
			// "straight up" less "towards the target". So the flat one has
			// less in common with moving when moving goes more up than
			// towards the target. When equal, it is the steep one.
			if (choice == 1 || (choice == 0 && (moving_z * dist) > (moving * way)))
				seconds = 2 * dist / sum;
			else
				seconds = sum / gravity;
		}
	}

	return way * (1 / seconds) + [0, 0, gravity * seconds * 0.5];
};

float(vector moving, vector aim, float speed, float below, float above, float facing) Throw_Allowed =
{
	local float pace, reach, cosine;

	below = bound(0, below, 1);
	above = bound(0, above, 1);
	facing = bound(-1, facing, 1);

	// the limits themselves are not let through
	pace = vlen(moving);
	if (pace <= speed * (1 - below) || pace >= speed * (1 + above))
		return FALSE;

	// without a direction on either side the cosine stays 0
	cosine = 0;
	reach = vlen(aim);
	if (pace > 0 && reach > 0)
		cosine = (moving * aim) / (pace * reach);

	// The tiny allowance is for rounding only: with facing 1, a player who
	// goes exactly the right way must not fail on the last digit.
	if (cosine + 0.0000005 >= facing)
		return TRUE;
	return FALSE;
};
