// P2405. Render-only: use the existing slide bit. Never infer a ride just
// from being beside a pointy wall and never change the mover or input.
float(float t) RM_Ease;
void(float skel, float upper, float parent, float span, vector goal, vector pole) RM_Limb;
void(float skel, float bone, float parent, vector fw, vector up) RM_Rotate;
entity() RM_FootProbe;

// Local movement already supplies a normal. Remote pose cells only carry
// the contact bit: look down from the foot of the hull to find the plane.
// Cache between samples, but reject a stale plane as soon as we leave it.
vector(entity e, float dt) RM_Ramp =
{
	local vector feet, n, dir;
	local float riding, gap, extent, changing, hold, sweep;
	riding = FALSE;
	e.rm_brace = e.rm_contact_drop = 0;
	if (e.rm_tail || (!e.rm_riding && !e.rm_carve)) return '0 0 0';
	// The hull can step up half its height change in a duck. A missing
	// slide tick during this transition isn't a jump if the face is still
	// there. Never acquire a new face without a real movement contact.
	changing = (e.qp_ducked != e.rm_duck);
	hold = (changing && e.rm_carve && cltime < e.rm_ride_until);
	if (e.rm_riding || hold)
	{
		feet = e.origin - '0 0 24' * e.scale;
		if (cltime >= e.rm_probe_at)
		{
			e.rm_probe_at = cltime + 0.045;
			dir = '0 0 1';
			if (e == qp_self && e.rm_riding)
				dir = normalize([getstatf(STAT_FS_RAMPNORM), getstatf(STAT_FS_RAMPNORM + 1), getstatf(STAT_FS_RAMPNORM + 2)]);
			else if (e.rm_supported) dir = e.rm_plane;
			// First remote sample: a ray down the centre can miss an 84 degree face by
			// over 200 units. Sweep just inside the hull rim, then use the normal as usual.
			sweep = (dir_z == 1);
			if (sweep)
				tracebox(feet + '0 0 8', '-15 -15 0', '15 15 1', feet - '0 0 76', MOVE_NOMONSTERS | 512, RM_FootProbe());
			else
				traceline(feet + '0 0 3', feet - dir * 76, MOVE_NOMONSTERS | 512 /* MOVE_HITPROPS */, RM_FootProbe());
			n = trace_plane_normal;
			// Match pm_source.c PMSRC_MIN_RAMP_NZ, still requiring a real slide above.
			if (trace_startsolid || trace_fraction == 1 || n_z < 0.1 || n_z > 0.708 || ((e == qp_self || !e.rm_riding) && dir * n < 0.95))
				e.rm_supported = FALSE;
			else
			{
				e.rm_supported = TRUE;
				e.rm_contact = trace_endpos;
				// A box trace ends at its origin, not at the corner touching the plane.
				if (sweep) e.rm_contact -= n * (15 * (fabs(n_x) + fabs(n_y)));
				e.rm_plane = n;
			}
		}
		n = e.rm_plane;
		gap = (feet - e.rm_contact) * n;
		extent = 16 * (fabs(n_x) + fabs(n_y));
		gap -= extent;
		riding = (e.rm_supported && gap >= -6 && gap <= (changing ? 10 : 6));
		if (riding)
		{
			if (e.rm_riding) e.rm_ride_until = cltime + 0.11;
			// Drop toward the new edge only as far as the hull moved.
			e.rm_contact_drop = bound(0, (gap - 1) / n_z, 9) / e.scale;
		}
	}
	else e.rm_probe_at = 0;
	e.rm_carve = bound(0, e.rm_carve + (riding ? 9 : -10) * min(dt, 0.05), 1);
	if (!e.rm_carve) return '0 0 0';
	makevectors(e.angles);
	n = e.rm_plane;
	n = [n * v_forward, -(n * v_right), n_z];
	e.rm_brace = RM_Ease(e.rm_carve) * RM_Ease(fabs(n_y) * 3);
	return n;
};

// Local coordinates. Lay the near sole flush with the ramp, just as the
// ground solver does on a floor. Keep the outside knee loose for balance.
void(entity e, vector n, __inout vector hip, __inout vector ankle, __inout vector up) RM_Edge =
{
	local float gap, weight, side;
	local vector goal;
	// Fade through looking directly up or down the bank, rather than
	// snapping the planted side across the body on a turn.
	weight = e.rm_brace;
	side = n_y < 0 ? 1 : -1;
	gap = (e.origin - e.rm_contact) * e.rm_plane / e.scale;
	goal = [-n_x * 9, side * (10 + 2 * e.rm_duck), -19 - e.rm_contact_drop];
	goal += n * (4 - gap - goal * n);
	ankle += (goal - ankle) * weight;
	up = normalize(up + (n - up) * weight);
	hip += ([-n_x * 7, -n_y * 8, 1 - 10 * e.rm_duck - e.rm_contact_drop] - hip) * weight;
};

// Ride on the flat end of the glove (five model units below the wrist).
// Pin a point relative to the board, not to the orbiting air pose. Project
// the desired reach along the face before compromising palm contact.
void(entity e, vector n) RM_Skim =
{
	local vector shoulder, palm, goal, along, axis, boot, fw, left;
	local float upper, foot, side, gap, depth, weight, reach;
	side = n_y < 0 ? 1 : -1;
	upper = side > 0 ? rm_arm : rm_arm + 3;
	foot = side > 0 ? qp_hip + 3 : qp_hip + 6;
	gap = (e.origin - e.rm_contact) * e.rm_plane / e.scale;
	shoulder = skel_get_boneabs(e.skeletonindex, upper);
	palm = skel_get_boneabs(e.skeletonindex, upper + 2);
	depth = 5 - gap - shoulder * n;
	along = [1, side * 20, 6 - 9 * e.rm_duck - e.rm_contact_drop] - shoulder;
	along -= n * (along * n);
	reach = sqrt(max(0, 21.9 * 21.9 - depth * depth));
	if (along * along > reach * reach) along = normalize(along) * reach;
	goal = shoulder + n * depth + along;
	weight = e.rm_brace * RM_Ease((25 - fabs(depth)) / 3);
	// Other props can release the left glove to brace. P2464: a stick moves
	// to the glove off the ramp (rm_hold), so either side can brace. The
	// boot is independent on both sides.
	// P2532: the swap's progress toward its target (side * rm_brace), so the brace is not counted twice
	if (Stick_IsWeapon(e.rm_held)) weight *= bound(0, side * e.rm_hold / max(e.rm_brace, 0.05), 1);
	else if (e.rm_held && side < 0) weight = 0;
	if (weight > 0)
	{
		RM_Limb(e.skeletonindex, upper, qp_chest, 11, palm + (goal - palm) * weight, [-0.8, side * 0.25, -1]);
		palm = skel_get_boneabs(e.skeletonindex, upper + 2);
		axis = normalize(v_up + (n - v_up) * weight);
		RM_Rotate(e.skeletonindex, upper + 2, upper + 1, '1 0 0', axis);
	}
	if (e.rm_brace < 0.99 || !e.rm_riding || !e.rm_supported || cltime < e.rm_scrape_at) return;
	if (e == qp_self && cvar("cl_surf_camera") != 1) return;
	boot = skel_get_boneabs(e.skeletonindex, foot) - n * 4;
	palm -= n * 5;
	makevectors(e.angles);
	fw = v_forward; left = -v_right;
	RM_Scrape(e, boot, palm, fw, left, fabs(gap + boot * n) < 1, weight > 0.98 && fabs(gap + palm * n) < 1);
};

// No per-frame target searches. Once settled, pick a gesture and a side.
// A step, duck, jump, reach or cheer gives control back to the live pose.
void(entity e, float dt, float quiet) RM_Idle =
{
	local float age;
	if (!quiet)
	{
		e.rm_idle_at = 0;
		e.rm_idle_mix = max(0, e.rm_idle_mix - 8 * dt);
		if (!e.rm_idle_mix) e.rm_idle_kind = 0;
		return;
	}
	if (!e.rm_idle_at)
	{
		e.rm_idle_at = cltime + 3 + random() * 3;
		e.rm_idle_kind = e.rm_idle_mix = 0;
	}
	if (cltime < e.rm_idle_at) return;
	if (!e.rm_idle_kind)
	{
		e.rm_idle_kind = min(3, 1 + floor(random() * 3));
		e.rm_idle_side = random() < 0.5 ? 1 : -1;
	}
	age = cltime - e.rm_idle_at;
	e.rm_idle_t = age;
	e.rm_idle_mix = RM_Ease(age * 2) * RM_Ease((2.1 - age) * 2);
	if (age >= 2.1)
	{
		e.rm_idle_kind = 0;
		e.rm_idle_at = cltime + 4 + random() * 5;
	}
};

void(entity e) RM_Fidget =
{
	local vector goal, palm, shoulder;
	local float skel, arm, side, wave, lean, yaw, blend;
	skel = e.skeletonindex;
	side = e.rm_idle_side;
	blend = e.rm_idle_mix;
	wave = sin(e.rm_idle_t * 13);
	if (e.rm_idle_kind == 1)
	{
		// Look to one side, then a little higher, then back to centre.
		yaw = side * (28 + 10 * sin(e.rm_idle_t * 2.8));
		makevectors([8 * cos(e.rm_idle_t * 2) * blend, yaw * blend, 4 * side * blend]);
		skel_postmul_bone(skel, rm_neck, '0 0 0');
		return;
	}
	lean = e.rm_idle_kind == 3 ? 30 : 5;
	makevectors([lean * blend, -side * 9 * blend, 0]);
	skel_postmul_bone(skel, qp_spine, '0 0 0');
	makevectors([8 * blend, side * 22 * blend, side * 8 * blend]);
	skel_postmul_bone(skel, rm_neck, '0 0 0');
	arm = side > 0 ? rm_arm : rm_arm + 3;
	palm = skel_get_boneabs(skel, arm + 2);
	if (e.rm_idle_kind == 2)
	{
		// Reach across the chest to brush the opposite shoulder plate.
		shoulder = skel_get_boneabs(skel, side > 0 ? rm_arm + 3 : rm_arm);
		goal = shoulder + [6, 3 * side, 1.5 * wave];
	}
	else goal = [15 + 3 * wave, side * 6, 0];
	RM_Limb(skel, arm, qp_chest, 11, palm + (goal - palm) * blend, [1, side * 0.4, -1]);
};
