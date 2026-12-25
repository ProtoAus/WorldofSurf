// P2383: all targets are cosmetic. The world foot locks and hand probes
// belong to one render entity; they never move the player or the server hull.
.vector rm_palm_l, rm_palm_r;

float(float t) RM_Ease =
{
	t = bound(0, t, 1);
	return t * t * (3 - 2 * t);
};

// Express a desired model-space orientation in the parent's axes. Keep the
// authored joint offsets (both links point down local -Z). No bone scaling.
vector(vector d) RM_ToJoint =
{
	return [d * v_forward, -(d * v_right), d * v_up];
};

void(float skel, float bone, float parent, vector fw, vector up) RM_Rotate =
{
	local vector offset, rt;
	offset = skel_get_bonerel(skel, bone);
	skel_get_boneabs(skel, parent);
	rt = normalize(crossproduct(fw, up));
	fw = crossproduct(up, rt);
	skel_set_bone(skel, bone, offset, RM_ToJoint(fw), RM_ToJoint(rt), RM_ToJoint(up));
};

// Equal-length two-link IK. The pole points to the outside of the bend:
// knees forward, elbows down and out. A slight bend at full reach avoids
// flipping the knee when the target is just beyond the leg's length.
void(float skel, float upper, float parent, float span, vector goal, vector pole) RM_Limb =
{
	local vector d, axis, bend, upperup, lowerup, fw;
	local float half, height;
	d = goal - skel_get_boneabs(skel, upper);
	if (d * d < 0.01) return;
	axis = normalize(d);
	half = min(span - 0.002, vlen(d) * 0.5);
	height = sqrt(max(0, span * span - half * half));
	bend = pole - axis * (axis * pole);
	if (bend * bend < 0.001) bend = crossproduct(axis, '0 1 0');
	bend = normalize(bend);
	upperup = -(axis * half + bend * height) / span;
	lowerup = (bend * height - axis * half) / span;
	// Keep the hinges parallel through the bend. Arm poles point backwards.
	fw = crossproduct(bend, axis);
	if (parent == qp_chest) fw = -fw;
	RM_Rotate(skel, upper, parent, crossproduct(fw, upperup), upperup);
	RM_Rotate(skel, upper + 1, upper, crossproduct(fw, lowerup), lowerup);
};

// Lex 23 Dec (greatriver's start grate: the body stepped down into it): the soles find what the player stands on,
// the movement mask's player clips (a Source grate is PLAYERCLIP|MONSTERCLIP), not the plain world trace's floor below.
entity rm_footprobe;
entity() RM_FootProbe =
{
	if (!rm_footprobe) { rm_footprobe = spawn(); rm_footprobe.hitcontentsmaski = CONTENTBITS_POINTSOLID | CONTENTBIT_PLAYERCLIP; }
	return rm_footprobe;
};

// The hull rides the uphill corner of a ramp, not the floor under each
// boot. Cache a short patch of plane per sole; a plant costs one trace,
// and a swinging boot renews it as it travels. Don't hunt for a floor in air.
float(entity e, float side, vector sole, float renew, __inout vector normal) RM_Floor =
{
	local vector probe, point, d;
	if (side > 0) { probe = e.rm_probe_l; point = e.rm_ground_l; normal = e.rm_normal_l; }
	else { probe = e.rm_probe_r; point = e.rm_ground_r; normal = e.rm_normal_r; }
	d = sole - probe;
	if (e.rm_grounded && (renew || d * d > 6 * 6))
	{
		// Include a diagonal hull's downhill edge, but not the next storey.
		traceline(sole + '0 0 16' * e.scale, sole - '0 0 42' * e.scale, MOVE_NOMONSTERS, RM_FootProbe());
		normal = '0 0 0';
		point = sole;
		if (!trace_startsolid && trace_fraction < 1 && trace_plane_normal_z >= 0.65)
		{
			// A boot over a ledge may see the floor below the supporting
			// hull. Compare the plane at the uphill hull corner, not the
			// hit height: even a steep continuous ramp can reach the hull.
			d = trace_endpos - (e.origin - '0 0 24' * e.scale);
			if (d * trace_plane_normal + 16 * (fabs(trace_plane_normal_x) + fabs(trace_plane_normal_y)) >= -PM_STEP_HEIGHT * trace_plane_normal_z)
			{
				normal = trace_plane_normal;
				point = trace_endpos;
			}
		}
		if (side > 0) { e.rm_probe_l = sole; e.rm_ground_l = point; e.rm_normal_l = normal; }
		else { e.rm_probe_r = sole; e.rm_ground_r = point; e.rm_normal_r = normal; }
	}
	if (!normal_z) { normal = '0 0 1'; return 0; }
	// Ankle is four units from the sole along the *normal*, not world Z.
	return bound(-42, (point - sole) * normal / (normal_z * e.scale) + 4 / normal_z - 4, 16);
};

// P2413: look is always the entity's yaw. Only the pelvis gets its own world
// heading. In particular don't rotate the prop, wall probes or crash pose.
float(entity e, float grounded, float dt, float low) RM_Heading =
{
	local float yaw, gap, forward, left, goal, speed, lead, follow, lift, t, duration;
	yaw = e.angles_y;
	gap = QP_SignedAngle(yaw - e.rm_heading);
	if (!grounded || e.rm_carve || e.rm_riding || e.rm_tail)
	{
		e.rm_turn_span = 0;
		e.rm_shuffle = '0 0 0';
		// Leave the last stance through the existing jump blend. For surf
		// the edge and glove solve in the same frame as the contact plane.
		if (e.rm_carve || e.rm_riding || e.rm_tail) gap = 0;
		else gap *= max(0, 1 - 14 * dt);
		e.rm_heading = QP_SignedAngle(yaw - gap);
		return gap;
	}
	if (e.qp_motion > 8)
	{
		// Fold the back half into a backpedal. The product changes sign
		// continuously at a sidestep, unlike flipping a travel angle by 180.
		makevectors(e.angles);
		forward = e.rm_travel * v_forward;
		left = -(e.rm_travel * v_right);
		// Both diagonals lead by ~35 degrees. Near pure lateral travel,
		// open toward the leading side instead of marching straight ahead.
		goal = 70 * left * forward + 17 * left * RM_Ease((fabs(left) - 0.72) / 0.28);
		speed = RM_Ease((e.qp_motion - 8) / 36);
		t = 1 - pow(2.71828183, -14 * dt * speed);
		e.rm_heading = QP_SignedAngle(e.rm_heading + QP_SignedAngle(gap + goal) * t);
		e.rm_turn_span = 0;
		e.rm_shuffle *= max(0, 1 - 12 * dt);
		return QP_SignedAngle(yaw - e.rm_heading);
	}
	// Hold both soles through a glance. Once committed, land one boot
	// before lifting the other. A moving mouse can't drag the support foot.
	if (!e.rm_turn_span && fabs(gap) > 52)
	{
		e.rm_turn_from = e.rm_heading;
		e.rm_turn_span = bound(-84, gap, 84);
		e.rm_turn_time = 0;
	}
	if (!e.rm_turn_span)
	{
		e.rm_shuffle = '0 0 0';
		return gap;
	}
	if (e.rm_turn_time < 0.5)
	{
		// Let the leading foot open further while it is still off the floor.
		goal = QP_SignedAngle(yaw - e.rm_turn_from);
		if (e.rm_turn_span > 0) e.rm_turn_span = max(e.rm_turn_span, min(84, goal));
		else e.rm_turn_span = min(e.rm_turn_span, max(-84, goal));
	}
	duration = (0.36 + 0.07 * low) / (1 + RM_Ease((fabs(gap) - 70) / 65));
	t = min(1, e.rm_turn_time + dt / duration);
	e.rm_turn_time = t;
	lead = RM_Ease(2 * t);
	follow = RM_Ease(2 * t - 1);
	e.rm_heading = QP_SignedAngle(e.rm_turn_from + 0.5 * e.rm_turn_span * (lead + follow));
	e.rm_shuffle_x = 0.5 * fabs(e.rm_turn_span) * (lead - follow);
	// Each lift has zero velocity at contact. The inside leg opens first.
	lift = 4 * (lead * (1 - lead) + follow * (1 - follow));
	if ((t < 0.5) == (e.rm_turn_span > 0)) e.rm_shuffle_y = lift;
	else e.rm_shuffle_y = 0;
	e.rm_shuffle_z = lift - e.rm_shuffle_y;
	if (t >= 1) e.rm_turn_span = 0;
	return QP_SignedAngle(yaw - e.rm_heading);
};

// One stance then one swing, half a cycle apart. During stance the sole
// stays fixed in world space. During swing it passes under the hips on a
// lifted arc, with a toe push-off and a heel-first landing. At running speed
// shorten the contact window rather than stretching a planted leg.
vector(entity e, float side, __inout vector up, float phase, float walk, float low, float cycle, float duty) RM_Foot =
{
	local vector fw, left, rest, plant, goal, d, ankle, direction, tuck, normal, sole;
	local float old, swing, lift, roll, sizefactor, t, width, lateral, touchdown, raise;
	sizefactor = e.scale;
	makevectors([0, e.rm_heading, 0]);
	fw = v_forward; left = -v_right;
	// Do not normalize a nearly cancelled reversal back to unit length.
	// Continuous reach keeps the airborne boot on its current arc.
	direction = e.rm_travel;
	// Open the stance on the approach to the plate. Both boots stay on
	// their own floor probes while the belt rotates through the drive.
	lateral = fabs(direction * left);
	width = 5 + low + 3.3 * e.rm_bat_stance + walk * (1.25 + min(3, max(0, lateral * duty * cycle * 0.5 - 2)));
	duty = min(duty, min(width - 3.4, 19 - width) * 2 / max(1, lateral * cycle));
	rest = e.origin + left * (side * width * sizefactor);
	phase -= floor(phase);
	if (side > 0) { old = e.rm_step_l; plant = e.rm_plant_l; }
	else { old = e.rm_step_r; plant = e.rm_plant_r; }
	// At touchdown compensate for a frame that straddled the contact.
	touchdown = (!old || phase + 1.001 < old);
	if (touchdown || walk <= 0)
		plant = rest + direction * ((duty * 0.5 - min(duty, phase)) * cycle * sizefactor);
	if (side > 0) { e.rm_step_l = 1 + phase; e.rm_plant_l = plant; }
	else { e.rm_step_r = 1 + phase; e.rm_plant_r = plant; }
	goal = plant;
	lift = roll = 0;
	if (phase > duty)
	{
		swing = (phase - duty) / (1 - duty);
		t = RM_Ease(swing);
		// Bring the passing foot through sooner on a long stride, keeping
		// zero world velocity at both ends of the swing.
		t += 3 * swing * (1 - swing) * (swing - t);
		// Blend toward the next touchdown, not toward a point that moves
		// backwards with the support foot. Bend the passing knee out slightly.
		goal += (rest + direction * (cycle * sizefactor * (duty * 0.5 + 1 - phase)) - goal) * t;
		lift = sin(swing * 3.141593);
		goal += left * (side * 1.4 * lift * sizefactor);
		roll = (18 - 31 * swing) * lift * walk * (direction * fw);
		lift *= (5.4 - 2.5 * low) * (1.18 - 0.36 * swing);
	}
	// Don't let an old anchor cross the other boot on a turn or a strafe.
	d = (goal - rest) * (walk / sizefactor);
	ankle = [d * fw, side * max(3.4, width + side * (d * left)), -20 + lift * walk];
	ankle_x = bound(-17, ankle_x + 3.6 * side * e.rm_bat_stance, 17);
	ankle_y = bound(-19, ankle_y, 19);
	if (e.rm_shuffle_x)
	{
		// At rest both boots orbit the same centre. Equal and opposite
		// offsets cancel the pelvis turn exactly for the supporting sole.
		raise = side > 0 ? e.rm_shuffle_y : e.rm_shuffle_z;
		makevectors([0, side * e.rm_shuffle_x, 0]);
		ankle = v_forward * ankle_x - v_right * (ankle_y + side * raise * 1.4) + [0, 0, ankle_z + raise * (3.8 - 1.6 * low)];
	}
	up = '0 0 1';
	if (e.rm_weight < 1)
	{
		normal = up;
		sole = e.origin + (fw * ankle_x + left * ankle_y - '0 0 24') * sizefactor;
		ankle_z += RM_Floor(e, side, sole, touchdown, normal);
		up = normalize([normal * fw, normal * left, normal_z] * (1 - e.rm_weight) + '0 0 1' * e.rm_weight);
	}
	if (e.rm_weight > 0)
	{
		// In a duck the seat has already dropped 15.6 units. Fold BOTH
		// knees forward and keep the heels under it, not up beside the belt.
		tuck = [side * (6 + 2 * e.rm_rise), side * 8, -14 + 3.5 * e.rm_rise + side * 1.6];
		tuck += ([-1 + side * 1.5, side * 6.5, -16 + 1.5 * e.rm_rise + side * 0.5] - tuck) * low;
		ankle += (tuck - ankle) * e.rm_weight;
		roll += (13 - 5 * side * (1 - low) + 7 * e.rm_rise - roll) * e.rm_weight;
	}
	// Layer toe-off over the floor's tangent, retaining cross-slope bank.
	if (roll)
	{
		makevectors([roll, 0, 0]);
		up = up * v_up_z + normalize([up_z, 0, -up_x]) * v_up_x;
	}
	return ankle;
};

// Solve the pelvis first. The lower foot needs enough leg left after its
// horizontal reach. A near-straight knee is preferable to scaling the links.
float(vector hip, vector ankle, float side) RM_SeatLimit =
{
	local float x, y;
	x = ankle_x - hip_x;
	y = ankle_y - hip_y - side * 5;
	return ankle_z + 1 + sqrt(max(0, 26.99 * 26.99 - x * x - y * y));
};

// Follow the plane under the hull, NOT the higher ankle. The latter
// tracked all the lift of the passing boot as well as the slope itself.
float(entity e, vector point, vector n) RM_Centre =
{
	if (!n_z) return 0;
	return bound(-28, 24 + (point - e.origin) * n / (n_z * e.scale), 10);
};

float(entity e, vector hip, vector l, vector r, float low, float walk, float run, float air, float dt) RM_Seat =
{
	local float target, reach, slope;
	if (air >= 1) { e.rm_seated = FALSE; return hip_z; }
	target = 0.5 * (RM_Centre(e, e.rm_ground_l, e.rm_normal_l) + RM_Centre(e, e.rm_ground_r, e.rm_normal_r));
	slope = max(fabs(e.rm_travel * e.rm_normal_l), fabs(e.rm_travel * e.rm_normal_r));
	// Reserve room for the trailing leg before it extends. Yield to a
	// planted boot immediately but recover gradually, not once per step.
	target -= (1 - low) * walk * (1.65 + run * 0.65 + slope * 10);
	reach = min(RM_SeatLimit(hip, l, 1), RM_SeatLimit(hip, r, -1)) - hip_z;
	if (!e.rm_seated) e.rm_seat = target;
	e.rm_seated = TRUE;
	e.rm_seat += (target - e.rm_seat) * min(1, dt * (target < e.rm_seat ? 15 : 5));
	e.rm_seat = min(e.rm_seat, reach);
	return hip_z + e.rm_seat * (1 - air);
};

void(float skel, float upper, float side, vector ankle, vector up, float low, float open) RM_Leg =
{
	local vector knee, toe;
	makevectors([0, side * open, 0]);
	toe = v_forward;
	knee = toe - v_right * (side * (0.12 + 0.34 * low));
	RM_Limb(skel, upper, qp_hip, 13.5, ankle, knee);
	RM_Rotate(skel, upper + 2, upper + 1, toe, up);
};

// Probe from each shoulder individually. A second, oblique probe lets the
// near hand find a wall alongside a runner while the far hand keeps swinging.
// A planted palm can trail a few units along the wall before sliding after it.
float(entity e, float side, float upper, float grounded, float dt, float swing) RM_Hand =
{
	local vector shoulder, palm, start, finish, target, normal, fw, left, d, goal, rest;
	local float touch, weight, dist, probe, sizefactor;
	sizefactor = e.scale;
	if (side > 0) { weight = e.rm_touch_l; palm = e.rm_palm_l; }
	else { weight = e.rm_touch_r; palm = e.rm_palm_r; }
	if (weight <= 0)
	{	// P2725: a hand on nothing feels for a wall twenty times a second, and not at all in the air
		probe = (side > 0) ? e.rm_feel_l : e.rm_feel_r;
		if (!grounded || (cltime >= probe && cltime < probe + 0.05))
		{
			if (side > 0) e.rm_touch_l = 0;
			else e.rm_touch_r = 0;
			return 0;
		}
		if (side > 0) e.rm_feel_l = cltime;
		else e.rm_feel_r = cltime;
	}
	makevectors(e.angles);
	fw = v_forward; left = -v_right;
	shoulder = skel_get_boneabs(e.skeletonindex, upper);
	start = e.origin + (fw * shoulder_x + left * shoulder_y + '0 0 1' * shoulder_z) * sizefactor;
	touch = 0;
	if (grounded)
	for (probe = 0; probe < 2; probe += 1)
	{
		d = probe ? normalize(fw * 0.5 + left * side) : fw;
		finish = start + d * (25 * sizefactor);
		finish_z += (side * 2.2 + 1.4 * swing - 1) * sizefactor;
		traceline(start, finish, MOVE_NOMONSTERS, world);
		if (trace_startsolid || trace_fraction >= 1 || fabs(trace_plane_normal_z) > 0.42) continue;
		normal = trace_plane_normal;
		if (normal * d > -0.36) continue;
		target = trace_endpos + normal * (3.2 * sizefactor);
		dist = vlen(target - start) / sizefactor;
		touch = RM_Ease((22 - dist) / 5);
		if (!touch) continue;
		if (weight <= 0.01 || vlen(palm - target) > 22 * sizefactor) palm = target;
		else
		{
			// Snap to the contact plane, not through it. Tangential slip is soft.
			palm += normal * ((target - palm) * normal);
			palm += (target - palm) * (1 - pow(0.0001, dt));
		}
		break;
	}
	weight += (touch - weight) * (1 - pow(0.0000001, dt));
	if (weight < 0.005) weight = 0;
	if (side > 0) { e.rm_touch_l = weight; e.rm_palm_l = palm; }
	else { e.rm_touch_r = weight; e.rm_palm_r = palm; }
	if (!weight) return 0;
	d = (palm - e.origin) / sizefactor;
	goal = [d * fw, d * left, d_z];
	rest = skel_get_boneabs(e.skeletonindex, upper + 2);
	goal = rest + (goal - rest) * weight;
	RM_Limb(e.skeletonindex, upper, qp_chest, 11, goal, [-0.55, side * 0.85, -1]);
	return weight;
};

// A little chest expansion and a slower lateral drift at rest. The neck
// counter-rotates so the eyes stay level. Never bob the feet or camera.
void(entity e, float strength) RM_Breathe =
{
	local float rise, sway, phase, skel;
	if (strength <= 0) return;
	skel = e.skeletonindex;
	phase = cltime * 1.54 + Battle_OwnerSlot1(e) * 2.4;
	rise = sin(phase) * strength;
	sway = sin(phase * 0.53) * strength;
	makevectors([-0.68 * rise, 0, 0.55 * sway]);
	skel_postmul_bone(skel, qp_spine, [0, 0, 0.27 * rise]);
	makevectors([0.42 * rise, 0, -0.4 * sway]);
	skel_postmul_bone(skel, rm_neck, '0 0 0');
};

// P2385: give each shoulder a small orbit, with a trailing elbow. Change
// angular speed, never phase, on a strafe reversal. Stick pressure controls
// the radius and bank. No input still gives a gentle balancing motion.
void(entity e, float upper, float side) RM_BalanceArm =
{
	local float phase, radius, bank, blend;
	bank = e.rm_bank;
	blend = e.rm_weight;
	if (e.rm_carve)
	{
		// Don't rotate the forearm underneath an already planted palm.
		makevectors(e.angles);
		if (side * (e.rm_plane * v_right) > 0) blend *= 1 - e.rm_brace;
		if (blend <= 0) return;
	}
	phase = e.rm_circle + (side < 0 ? 2.45 : 0);
	radius = 6 + 8 * fabs(bank);
	makevectors([(8 + radius * sin(phase)) * blend,
	             (side * 10 + radius * cos(phase)) * blend,
	             (side * (52 - 6 * e.rm_rise + radius * 0.72 * cos(phase)) - bank * 11) * blend]);
	skel_postmul_bone(e.skeletonindex, upper, '0 0 0');
	makevectors([(-23 + radius * 0.65 * sin(phase - 0.65)) * blend, 0, side * 7 * blend]);
	skel_postmul_bone(e.skeletonindex, upper + 1, '0 0 0');
};

// Trail actual motion, including vertical flight. Filter in world space so
// mouse turns don't drag the tail around with the camera. No physics input.
void(entity e, vector travel, float dt) RM_Drift =
{
	local vector goal;
	local float a;
	if (dt <= 0) { e.rm_flow = e.rm_lag = '0 0 0'; return; }
	goal = travel / max(vlen(travel), dt * 510);
	a = 1 - pow(2.71828183, -dt * 9);
	e.rm_flow += (goal - e.rm_flow) * a;
	e.rm_lag += (e.rm_flow - e.rm_lag) * a;
};

// The ghost mesh uses the two leg chains as six successive rings. Translate
// from their bind centres, restarting at the hip for the second chain.
void(entity e, float low) RM_GhostTail =
{
	local float skel, i, phase, u, rest, breath, side, t;
	local vector delta, prev, bind, f, l, drag, early, late;
	skel = e.skeletonindex;
	makevectors(e.angles);
	f = v_forward; l = -v_right;
	early = [e.rm_flow*f, e.rm_flow*l, e.rm_flow_z];
	late = [e.rm_lag*f, e.rm_lag*l, e.rm_lag_z];
	rest = 1 - bound(0, vlen(early) * 2, 1);
	breath = sin(2.1 * cltime + Battle_OwnerSlot1(e));
	prev = '0 0 0';
	for (i = 1; i <= 6; i += 1)
	{
		u = i / 6;
		phase = 4.5 * cltime - 5.4 * u;
		drag = early + (late - early) * u;
		delta = [-6 * u + 2 * cos(phase), (3 + 2 * rest) * sin(phase),
		         13 * low + 1.4 * sin(phase) + 7 * (drag_x*drag_x + drag_y*drag_y)] * u;
		delta -= [15 * drag_x, 15 * drag_y, 8 * drag_z] * (u*u);
		if (i == 4) prev = '0 0 0';
		if (i == 1 || i == 4) bind = [0, i == 1 ? 5 : -5, -1];
		else bind = '0 0 -13.5';
		skel_set_bone(skel, qp_hip + i, bind + delta - prev, '1 0 0', '0 -1 0', '0 0 1');
		prev = delta;
	}
	makevectors([10 * early_x + 2 * breath, 0, -9 * early_y]);
	skel_postmul_bone(skel, qp_spine, '0 0 0');
	t = cltime + Battle_OwnerSlot1(e) * 1.7;
	makevectors([-5 * early_x - 10 * early_z + 3 * breath, rest * 18 * sin(t * 0.82), 4 * rest * sin(t)]);
	skel_postmul_bone(skel, rm_neck, '0 0 0');
	for (i = 0; i < 2; i += 1)
	{
		side = i ? -1 : 1;
		makevectors([26 * early_x + 4 * sin(t * 1.8 + side), 0,
		             side * (10 + 3 * breath - 18 * early_z) - 19 * early_y]);
		skel_postmul_bone(skel, rm_arm + 3 * i, '0 0 0');
		makevectors([-12 - 5 * sin(t * 2.1 + side), 0, 0]);
		skel_postmul_bone(skel, rm_arm + 3 * i + 1, '0 0 0');
	}
};

// Turn the belt first, keep the visor on target and let the barrel finish
// after the shoulders. No new pose clock: local and remote use QP_ReadShot.
void(entity e, float pitch) RM_SwingPose;
.vector rm_swing_angles, rm_swing_handle;
.float rm_swing_turn, rm_swing_load;

void(entity e, float pitch, float grounded, float dt, float travel) RM_LivePose =
{
	local vector fw, rt, up, hip, foot_l, foot_r, up_l, up_r, plane, brush;
	local float low, walk, cycle, phase, duty, swing, shift, run, lean, skel, cheer, push, key;
	local float air, rate, land, slope, twist, chest, forward, side, open, sway, reach;
	local float melee, belt, plant, hold;
	fw = v_forward; rt = v_right; up = v_up;
	skel = e.skeletonindex;
	if (cvar("cl_stick_testpitch")) pitch = cvar("cl_stick_testpitch");     // tests, with cl_stick_testage
	plane = RM_Ramp(e, dt);
	if (e.rm_carve) grounded = FALSE;
	// Time-based reversible transition, independent of step phase and FPS.
	e.rm_duck += bound(-dt * 5.5, e.qp_ducked - e.rm_duck, dt * 5.5);
	if (grounded && !e.rm_grounded)
	{
		e.rm_step_l = e.rm_step_r = 0;
		e.rm_land = bound(0, -e.rm_rise, 1);
	}
	e.rm_grounded = grounded;
	e.rm_air = bound(0, e.rm_air + (grounded ? -6.5 : 5.5) * dt, 1);
	air = e.rm_weight = RM_Ease(e.rm_air);
	land = grounded ? e.rm_land * sin(e.rm_air * 3.141593) : 0;
	if (air > 0)
	{
		e.rm_bank += (e.rm_side - e.rm_bank) * (1 - pow(0.000004, dt));
		// Hysteresis at centre lets even a light left strafe reverse the
		// orbit without wobbling on noisy stick input or stopping at rest.
		if (fabs(e.rm_bank) > 0.07) e.rm_reverse = e.rm_bank < 0;
		rate = 3.4 + 7.5 * fabs(e.rm_bank);
		e.rm_circle += dt * (e.rm_reverse ? -rate : rate);
		e.rm_circle -= 6.283185 * floor(e.rm_circle / 6.283185);
	}
	else e.rm_bank = e.rm_land = e.rm_rise = 0;
	low = RM_Ease(e.rm_duck);
	walk = RM_Ease((e.qp_motion - 2) / (86 - 42 * low)) * (0.35 + 0.65 * e.rm_commit);
	run = RM_Ease((e.qp_motion - 85) / 160);
	twist = RM_Heading(e, grounded, dt, low);
	makevectors([0, e.rm_heading, 0]);
	forward = e.rm_travel * v_forward;
	side = -(e.rm_travel * v_right);
	open = e.rm_shuffle_x + 11 * fabs(side) * walk * (1 - air);
	// One clock for both legs. Limit travel during stance rather than
	// requiring a squat at the end of every long running step.
	cycle = 56 + 48 * run;
	duty = (19 + 2 * run) / cycle;
	cycle *= (1 - low * 0.39) * (1 - 0.17 * fabs(side));
	// Shorter uphill steps leave room for the passing knee without
	// pulling the trailing boot off the ground. Keep level strides intact.
	if (grounded && walk && !e.rm_tail)
	{
		slope = max(fabs(e.rm_travel * e.rm_normal_l), fabs(e.rm_travel * e.rm_normal_r));
		cycle *= 1 - 0.18 * RM_Ease(slope / 0.65);
	}
	if (grounded) e.qp_phase += min(travel / (cycle * e.scale), 3.3 * dt) * (3 + 3 * e.rm_commit);
	e.qp_phase -= 6 * floor(e.qp_phase / 6);
	phase = e.qp_phase / 6;
	swing = cos((phase - duty * 0.5 + 0.25) * 6.283185) * walk;
	// Keep an authored frame pair for crash snapshots, but drive live limbs
	// from a single clock. Opposite signs on two travel axes cannot cancel.
	key = low > 0.5 ? RM_LOW : RM_WALK;
	RM_Gait(e, QP_IDLE, 0);
	skel_build(skel, e, qp_mi, 0, 0, 0);
	if (low > 0)
	{
		RM_Gait(e, RM_CROUCH, 0);
		skel_build(skel, e, qp_mi, 1 - low, 0, 0);
	}
	if (air > 0.5) RM_Gait(e, RM_CARVE, 0);
	else if (walk > 0.5) RM_Gait(e, key, e.qp_phase + 3 * duty + 1.5);
	else RM_Gait(e, low > 0.5 ? RM_CROUCH : QP_IDLE, 0);
	shift = cos((phase - duty * 0.5) * 6.283185) * walk;
	hip = skel_get_bonerel(skel, qp_hip);
	sway = e.rm_shuffle_z - e.rm_shuffle_y;
	hip_y += (0.9 * shift + 1.35 * sway) * (1 - air);
	hip_z -= 0.55 * swing * swing * (1 - air);
	hip_z -= 3.5 * land * (1 - low);
	if (e.rm_tail)
	{
		hip_z += 2 + 1.4 * sin(cltime * 3);
		skel_set_bone(skel, qp_hip, hip, '1 0 0', '0 -1 0', '0 0 1');
		RM_GhostTail(e, low);
		v_forward = fw; v_right = rt; v_up = up;
		return;
	}
	if (e.btl_sit > 0.001)          // P2467: dizzy on the floor (cl_battle.qc)
	{
		Battle_SitPose(e, skel, hip);
		if (Stick_IsWeapon(e.rm_held)) { e.rm_hold = 0; e.rm_bob = '0 0 0'; RM_SwingPose(e, pitch); RM_Grip(e, pitch); }     // the bat to the lap, hands on it (cl_carry.qc)
		v_forward = fw; v_right = rt; v_up = up;
		return;
	}
	hip_z += 6 * low * air;
	melee = Stick_IsWeapon(e.rm_held);
	plant = (1 - air) * (1 - walk) * (1 - low);
	e.rm_bat_stance += bound(-dt * 8, (melee ? plant : 0) - e.rm_bat_stance, dt * 8);
	belt = 0;
	if (melee)
	{
		// The glove on the ramp side braces (RM_Skim); the other one holds.
		hold = e.rm_carve ? (plane_y < 0 ? 1 : -1) * e.rm_brace : 0;
		// P2532: 12/s, was 5/s: Battle Surf's short rides swapped sides before the glove got there (Lex, greatriver)
		e.rm_hold += bound(-dt * 12, hold - e.rm_hold, dt * 12);
		RM_SwingPose(e, pitch);
		// Lower the seat as the weight transfers. The leg solver below
		// still owns both soles, including on slopes and during a turn.
		belt = e.rm_swing_turn * (0.19 + 0.23 * plant);
		hip_y += belt * 0.115 * plant;
		hip_z -= 2.6 * e.rm_swing_load * plant;
		// The hands ride the step: down at each footfall (twice the hip's
		// dip), across with the hips and into a landing.
		e.rm_bob = [0, 0.9 * shift * (1 - air), -(1.2 + 1.3 * run) * swing * swing * (1 - air) - 3.5 * land * (1 - low)] * e.rm_swing_free;
		e.rm_armswing = -swing * (1 - air) * (0.75 + 0.65 * run);
	}
	else e.rm_hold = 0;
	hip_z -= 1.4 * e.rm_bat_stance;
	open += 9 * e.rm_bat_stance;
	up_l = up_r = '0 0 1';
	foot_l = RM_Foot(e, 1, up_l, phase, walk, low, cycle, duty);
	foot_r = RM_Foot(e, -1, up_r, phase + 0.5, walk, low, cycle, duty);
	hip_z = RM_Seat(e, hip, foot_l, foot_r, low, walk, run, air, dt);
	if (e.rm_carve)
	{
		if (plane_y < 0) RM_Edge(e, plane, hip, foot_l, up_l);
		else RM_Edge(e, plane, hip, foot_r, up_r);
	}
	RM_Idle(e, dt, !e.rm_held && grounded && !air && !low && !walk && !e.rm_push && !e.rm_turn_span && fabs(twist) < 15 && cltime > e.qp_shotat + QP_FIRETIME);
	if (e.rm_idle_kind == 3)
	{
		brush = [12, 6 * e.rm_idle_side, -3];
		hip_y -= 4 * e.rm_idle_side * e.rm_idle_mix;
		hip_z -= 3 * e.rm_idle_mix;
		if (e.rm_idle_side > 0) foot_l += (brush - foot_l) * e.rm_idle_mix;
		else foot_r += (brush - foot_r) * e.rm_idle_mix;
	}
	if (belt)
	{
		makevectors([0, belt, 0]);
		skel_set_bone(skel, qp_hip, hip);
	}
	else skel_set_bone(skel, qp_hip, hip, '1 0 0', '0 -1 0', '0 0 1');
	RM_Leg(skel, qp_hip + 1, 1, foot_l, up_l, low, open);
	RM_Leg(skel, qp_hip + 4, -1, foot_r, up_r, low, open);
	// Both IK chains are now relative to the pelvis. Carry them back
	// into the look frame as a unit, including the crouched seat offset.
	chest = bound(-62, twist * (e.rm_held ? 0.68 : 0.42), 62);
	// Bring the support shoulder forward instead of reaching across a
	// square chest. The neck below counter-turns; feet keep their heading.
	if (e.rm_held == FS_WEAPON_SCOUT) chest = 0.9 * twist - 35;
	else if (e.rm_held == FS_WEAPON_ROCKET) chest = 0.9 * twist - RM_Launcher(e.rm_propmi);
	else if (PG_IsWeapon(e.rm_held)) chest = 0.8 * twist - 23;
	if (melee) chest = twist + e.rm_swing_turn;
	if (twist || chest || belt)
	{
		makevectors([0, -twist, 0]);
		hip = v_forward * hip_x - v_right * hip_y + v_up * hip_z;
		if (belt) makevectors([0, belt - twist, 0]);
		skel_set_bone(skel, qp_hip, hip);
		makevectors([0, chest - belt, 0]);
		skel_premul_bone(skel, qp_spine, '0 0 0');
	}
	RM_Breathe(e, (1 - walk) * (1 - air));
	walk *= 1 - air;
	// Project the same pendulum onto the two axes rather than fading the
	// free arms to a standstill on strafes. Grip/brace IK gets final say.
	reach = 4 * walk + (4.5 * fabs(side) * walk - 6 * swing * side * (1 - air)) * (1 - 0.55 * low);
	swing *= (1 - air) * forward;
	shift = (shift + sway) * (1 - air) + 4 * air * e.rm_bank * (1 - e.rm_brace);
	shift += 2.5 * side * walk + 0.026 * chest;
	lean = walk * forward * (7 - 4 * low) + air * (6 - 5 * e.rm_rise) + 6 * land;
	if (melee) lean += (2 + 9 * e.rm_swing_load) * (1 - low) * (1 - air);
	// The spine's local roll brings the near shoulder within reach
	// of the bank before the wrist is solved.
	shift -= plane_y * (14 + 2 * low) * e.rm_brace;
	makevectors([lean, -7 * swing, -2 * shift]);
	skel_postmul_bone(skel, qp_spine, '0 0 0');
	makevectors([-lean, 7 * swing, 2 * shift]);
	skel_postmul_bone(skel, rm_neck, '0 0 0');
	makevectors([(32 - 13 * low) * swing, 0, reach]);
	skel_postmul_bone(skel, rm_arm, '0 0 0');
	makevectors([-(32 - 13 * low) * swing, 0, -reach]);
	skel_postmul_bone(skel, rm_arm + 3, '0 0 0');
	makevectors([(-24 * walk + 9 * swing) * (1 - low), 0, 0]);
	skel_postmul_bone(skel, rm_arm + 1, '0 0 0');
	makevectors([(-24 * walk - 9 * swing) * (1 - low), 0, 0]);
	skel_postmul_bone(skel, rm_arm + 4, '0 0 0');
	if (air > 0)
	{
		RM_BalanceArm(e, rm_arm, 1);
		RM_BalanceArm(e, rm_arm + 3, -1);
	}
	if (!e.rm_held && e.qp_weapon != FS_WEAPON_ROCKET && e.qp_shotat && cltime < e.qp_shotat + QP_FIRETIME)
	{
		cheer = sin(max(0, cltime - e.qp_shotat) * (3.141593 / QP_FIRETIME));
		e.frame = e.frame2 = RM_CHEER;
		skel_build(skel, e, qp_mi, 1 - cheer, rm_arm, 0);
		e.frame = e.baseframe; e.frame2 = e.baseframe2;
	}
	pitch = bound(-85, pitch - 360 * floor((pitch + 180) / 360), 85);
	makevectors([pitch * 0.18, 0, 0]);
	skel_postmul_bone(skel, qp_spine, '0 0 0');
	makevectors([pitch * 0.54, bound(-58, twist - chest, 58), 0]);
	skel_postmul_bone(skel, rm_neck, '0 0 0');
	if (e.rm_idle_mix > 0) RM_Fidget(e);
	if (e.rm_held) RM_Grip(e, pitch);
	if (e.rm_carve)
	{
		e.rm_touch_l = e.rm_touch_r = e.rm_push = 0;
		RM_Skim(e, plane);
	}
	else
	{
		push = 0;
		if (!e.rm_support) push = RM_Hand(e, 1, rm_arm, grounded, dt, swing);
		else e.rm_touch_l = 0;
		if (!e.rm_held) push = max(push, RM_Hand(e, -1, rm_arm + 3, grounded, dt, -swing));
		else e.rm_touch_r = 0;
		e.rm_push = push;
	}
	v_forward = fw; v_right = rt; v_up = up;
};
