// P2405. Render-only: use the existing slide bit. Never infer a ride just
// from being beside a pointy wall and never change the mover or input.
float(float t) RM_Ease;
void(float skel, float upper, float parent, float span, vector goal, vector pole) RM_Limb;

// Local movement already supplies a normal. Remote pose cells only carry
// the contact bit: look down from the foot of the hull to find the plane.
// Cache between samples, but reject a stale plane as soon as we leave it.
vector(entity e, float dt) RM_Ramp =
{
	local vector feet, n, dir;
	local float riding, gap, extent;
	riding = FALSE;
	if (e.rm_tail || (!e.rm_riding && !e.rm_carve)) return '0 0 0';
	if (e.rm_riding)
	{
		feet = e.origin - '0 0 24' * e.scale;
		if (cltime >= e.rm_probe_at)
		{
			e.rm_probe_at = cltime + 0.045;
			dir = '0 0 1';
			if (e == qp_self)
				dir = normalize([getstatf(STAT_FS_RAMPNORM), getstatf(STAT_FS_RAMPNORM + 1), getstatf(STAT_FS_RAMPNORM + 2)]);
			traceline(feet + '0 0 3', feet - dir * 76, MOVE_NOMONSTERS, world);
			n = trace_plane_normal;
			if (trace_startsolid || trace_fraction == 1 || n_z < 0.12 || n_z > 0.708 || (e == qp_self && dir * n < 0.95))
				e.rm_supported = FALSE;
			else
			{
				e.rm_supported = TRUE;
				e.rm_contact = trace_endpos;
				e.rm_plane = n;
			}
		}
		n = e.rm_plane;
		gap = (feet - e.rm_contact) * n;
		extent = 16 * (fabs(n_x) + fabs(n_y));
		riding = (e.rm_supported && fabs(gap - extent) <= 6);
	}
	else e.rm_probe_at = 0;
	e.rm_carve = bound(0, e.rm_carve + (riding ? 9 : -10) * min(dt, 0.05), 1);
	if (!e.rm_carve) return '0 0 0';
	makevectors(e.angles);
	n = e.rm_plane;
	return [n * v_forward, -(n * v_right), n_z];
};

// Local coordinates. Lay the near sole flush with the ramp, just as the
// ground solver does on a floor. Keep the outside knee loose for balance.
void(entity e, vector n, __inout vector hip, __inout vector ankle, __inout vector up) RM_Edge =
{
	local float gap, weight, side;
	local vector goal;
	// Fade through looking directly up or down the bank, rather than
	// snapping the planted side across the body on a turn.
	weight = RM_Ease(e.rm_carve) * RM_Ease(fabs(n_y) * 3);
	side = n_y < 0 ? 1 : -1;
	gap = (e.origin - e.rm_contact) * e.rm_plane / e.scale;
	goal = [-n_x * 9, side * 10, -19];
	goal += n * bound(-14, 4 - gap - goal * n, 14);
	ankle += (goal - ankle) * weight;
	up = normalize(up + (n - up) * weight);
	hip += ([-n_x * 6, -n_y * 7, 2 - 8 * e.rm_duck] - hip) * weight;
};

// Reach after spine/shoulder rotation. Don't stretch to hit a point beyond
// the wrist. Emit at an actual solved contact only (one of palm or boot).
void(entity e, vector n) RM_Skim =
{
	local vector shoulder, palm, goal, p, hit;
	local float upper, foot, side, gap, depth, weight;
	side = n_y < 0 ? 1 : -1;
	upper = side > 0 ? rm_arm : rm_arm + 3;
	foot = side > 0 ? qp_hip + 3 : qp_hip + 6;
	gap = (e.origin - e.rm_contact) * e.rm_plane / e.scale;
	shoulder = skel_get_boneabs(e.skeletonindex, upper);
	palm = skel_get_boneabs(e.skeletonindex, upper + 2);
	goal = shoulder - '0 0 7';
	goal += n * (3 - gap - goal * n);
	weight = RM_Ease(e.rm_carve) * RM_Ease(fabs(n_y) * 3) * RM_Ease((26 - vlen(goal - shoulder)) / 5);
	if (weight > 0)
		RM_Limb(e.skeletonindex, upper, qp_chest, 11, palm + (goal - palm) * weight, [-0.8, side * 0.25, -1]);
	if (e.rm_carve < 1 || fabs(n_y) < 0.33 || !e.rm_riding || !e.rm_supported || cltime < e.rm_scrape_at) return;
	if (e == qp_self && cvar("cl_surf_camera") != 1) return;
	p = skel_get_boneabs(e.skeletonindex, foot);
	depth = gap + p * n;
	if (fabs(depth - 4) > 1 || (weight > 0.9 && (rm_next & 1)))
	{
		p = skel_get_boneabs(e.skeletonindex, upper + 2);
		depth = gap + p * n;
		if (fabs(depth - 3) > 1) return;
	}
	p -= n * depth;
	makevectors(e.angles);
	hit = e.origin + (v_forward * p_x - v_right * p_y + '0 0 1' * p_z) * e.scale;
	RM_Scrape(e, hit, e.rm_plane);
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
