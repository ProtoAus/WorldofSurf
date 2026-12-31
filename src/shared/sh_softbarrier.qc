// sh_softbarrier.qc: soft barriers, volumes that slow a player who moves in against their push direction.
// Written from a measured description (clean room, 29 Dec 2026).
//
// SB_Planes finds the face players come in through and the face opposite to it, once per barrier.
// SB_Vel takes away part of the speed against the first face, more the deeper the player is.

// traceline flag: test only the entity in "other"
#define SB_ONLY_OTHER 256
// test lines per row and per column on each side of the bounding box
#define SB_FACE_GRID 5
// log2(5): a fifth of the speed is lost at half depth, all of it at full depth
#define SB_LOSS_POW 2.321928

// for debug output: depth share and kept share of the last SB_Vel call
float sb_t;
float sb_f;
// set by SB_Planes: the push direction is more than about a degree off the near face's normal
float sb_skew;

// kept for SB_Vel: near face (outward normal, distance along it) and depth to the far face
.vector sb_near_n;
.float sb_near_d;
.float sb_deep;

// best face of the running search: normal, a point on it, distance, how well it fits
.vector sb_face_n;
.vector sb_face_p;
.float sb_face_d;
.float sb_face_s;

// Shoots one line at e ("other" must be e) and keeps the face it hits if that one points
// more along "along" than the best so far. TRUE if a face was hit.
float(entity e, vector p1, vector p2, vector along) SB_FaceTest =
{
	local vector n;
	local float fit, dist, alt, seen, take;

	traceline(p1, p2, SB_ONLY_OTHER, world);
	if (trace_startsolid || trace_allsolid || (trace_fraction >= 1))
		return FALSE;
	n = trace_plane_normal;
	if (vlen(n) < 0.5)
		return FALSE;

	// The line stops 0 to 1/32 before the face, so this is right to 1/64.
	seen = (n * trace_endpos) - 0.015625;

	// The plane distance is exact, but may be counted from the entity's origin.
	// Take the reading that agrees with the end of the line.
	dist = trace_plane_dist;
	alt = dist + (n * e.origin);
	if (fabs(seen - alt) < fabs(seen - dist))
		dist = alt;
	if (fabs(seen - dist) > 0.1)
		dist = seen;

	// On a tie the face found first stays, so rounding cannot make server and client differ.
	// Of several faces with the same normal the outermost one counts.
	fit = n * along;
	take = FALSE;
	if (fit > e.sb_face_s + 0.00001)
		take = TRUE;
	else if (vlen(n - e.sb_face_n) < 0.0001)
	{
		if (dist > e.sb_face_d)
			take = TRUE;
	}

	if (take)
	{
		e.sb_face_n = n;
		e.sb_face_p = trace_endpos;
		e.sb_face_d = dist;
		e.sb_face_s = fit;
	}
	return TRUE;
};

// Finds the face of e whose outward normal points most along "along". FALSE if there is none.
// First a grid of lines from all six sides of the bounding box. Then the same again, with
// one more line per hit: against "along", ending just inside the surface that was hit.
// Those extra lines find the top of a ring even when its middle is empty.
float(entity e, vector along) SB_FaceSearch =
{
	local vector lo, hi, span, a, u, w, base, p1, p2, tmp;
	local float stage, low, k, i, j, reach;

	e.sb_face_n = '0 0 0';
	e.sb_face_p = '0 0 0';
	e.sb_face_d = 0;
	e.sb_face_s = 0;

	lo = e.origin + e.mins;
	hi = e.origin + e.maxs;
	if (vlen(e.angles) > 0)
	{
		// turned: only the outer bounds still enclose it
		lo = e.absmin;
		hi = e.absmax;
	}
	span = hi - lo;
	reach = vlen(span) + 16;

	// a is the axis the lines run along, u and w span the grid
	a = '1 0 0';
	u = '0 1 0';
	w = '0 0 1';

	for (stage = 0; stage < 2; stage = stage + 1)
	{
		for (low = 0; low < 2; low = low + 1)
		{
			for (k = 0; k < 3; k = k + 1)
			{
				for (i = 0; i < SB_FACE_GRID; i = i + 1)
				{
					for (j = 0; j < SB_FACE_GRID; j = j + 1)
					{
						// 0.41 and not 0.5: keeps lines off the middle, where blocks often meet
						base = lo + u * ((span * u) * ((i + 0.41) / SB_FACE_GRID));
						base = base + w * ((span * w) * ((j + 0.41) / SB_FACE_GRID));
						p1 = base + a * ((span * a) + 8);
						p2 = base - a * 8;
						if (low)
						{
							tmp = p1;
							p1 = p2;
							p2 = tmp;
						}
						if (SB_FaceTest(e, p1, p2, along))
						{
							if (stage)
							{
								tmp = trace_endpos - trace_plane_normal;
								SB_FaceTest(e, tmp + along * reach, tmp, along);
							}
						}
					}
				}

				// next axis; after three turns they are back in place
				tmp = a;
				a = u;
				u = w;
				w = tmp;
			}
		}
	}
	return (e.sb_face_s > 0);
};

// Prepares barrier e for SB_Vel. pushang: push direction as angles in degrees.
// FALSE if it has no usable pair of faces.
float(entity e, vector pushang) SB_Planes =
{
	local entity oldother;
	local vector oldf, oldr, oldu, push, gap;
	local float ok;

	sb_skew = FALSE;
	e.sb_near_n = '0 0 0';
	e.sb_near_d = 0;
	e.sb_deep = 0;

	oldf = v_forward;
	oldr = v_right;
	oldu = v_up;
	// pitch -90 has to mean straight up; turn the sign if the engine sees it the other way
	makevectors('-90 0 0');
	if (v_forward_z < 0)
		pushang_x = 0 - pushang_x;
	makevectors(pushang);
	push = v_forward;
	v_forward = oldf;
	v_right = oldr;
	v_up = oldu;

	oldother = other;
	other = e;

	ok = SB_FaceSearch(e, push);
	if (ok)
	{
		e.sb_near_n = e.sb_face_n;
		e.sb_near_d = e.sb_face_d;
		if (e.sb_face_s < 0.99985)
			sb_skew = TRUE;

		ok = SB_FaceSearch(e, '0 0 0' - e.sb_near_n);
		if (ok)
		{
			// zero when the two faces are exactly parallel
			gap = e.sb_near_n + e.sb_face_n;
			if (vlen(gap) > 0.05)
				ok = FALSE;
			else
			{
				// The far distance is counted the other way round, so the sum is the depth.
				// The last part corrects for faces that are a hair off parallel.
				e.sb_deep = e.sb_near_d + e.sb_face_d - (gap * e.sb_face_p);
				if (e.sb_deep < 0.1)
					ok = FALSE;
			}
		}
	}

	other = oldother;
	return ok;
};

// The velocity of a player at org with velocity vel after one physics step in barrier e.
vector(entity e, vector vel, vector org) SB_Vel =
{
	local float into, lost;

	sb_f = 1;
	sb_t = (e.sb_near_d - (org * e.sb_near_n)) / e.sb_deep;

	// origin not inside yet
	if (sb_t <= 0)
		return vel;

	// moving out, or along the face
	into = vel * e.sb_near_n;
	if (into >= 0)
		return vel;

	// behind the far face counts as full depth
	lost = 1;
	if (sb_t < 1)
		lost = pow(sb_t, SB_LOSS_POW);
	sb_f = 1 - lost;

	// only the part against the face shrinks, the rest stays
	return vel - e.sb_near_n * (into * lost);
};
