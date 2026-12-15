// P2382. Short-lived reactions on passive, client-side robots only. Sample
// world pivots (the draw origin is rebased as the body travels). Never hold
// references to a peer across frames: a pile slot can disappear or be reused.
.float rm_grip_until, rm_grip_arm, rm_release;
.vector rm_grip;

void(entity body) RM_Fault =
{
	local vector joint, out;
	local float upper, arm, left;
	if (!body.rm_sparks_left || cltime < body.rm_spark_at) return;
	body.rm_sparks_left -= 1;
	body.rm_spark_at = cltime + 0.22 + random() * 0.55;
	if (cvar("cl_ragdoll_sparks") <= 0) return;
	arm = random() < 0.5;
	left = random() < 0.5;
	if (arm) upper = gettagindex(body, left ? "UpperArm_L" : "UpperArm_R");
	else upper = gettagindex(body, left ? "UpperLeg_L" : "UpperLeg_R");
	if (!upper) return;
	joint = QP_Tag(body, upper);
	out = -v_up;
	RM_JointSpark(joint + out * ((arm ? 11 : 13.5) * body.scale), out, 0.45);
};

// A nearby floor alone isn't a hit. Require closing speed, an abrupt loss
// of that component, and a real surface in the old direction of travel.
void(entity body, vector pos, vector vel) RM_Contact =
{
	local float speed, force;
	local vector prev, normal, point, dir;
	prev = body.rm_velocity;
	if (cltime < body.rm_next_hit || prev * prev < 90 * 90) return;
	dir = normalize(prev);
	if ((prev - vel) * dir < 38) return;
	traceline(body.rm_prev_hip, pos + dir * (32 * body.scale), MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction >= 1) return;
	normal = trace_plane_normal;
	point = trace_endpos;
	// Passing straight through a traced but non-colliding plane isn't a hit.
	if ((pos - point) * normal < -1) return;
	// Don't spend a second pair of limbs on the initial wall shove. A
	// new plane (e.g. the floor) can still register immediately after it.
	if (normal * body.rm_hit_normal > 0.9 && cltime < body.rm_next_hit + 0.6) return;
	speed = -(prev * normal);
	if (speed < 90 || (vel - prev) * normal < speed * 0.32) return;
	force = bound(0.12, speed / 620, 1);
	RM_Impact(body, pos, normal, speed, force, '0 0 0');
	QP_Blood(point, normal, prev, force);
	QP_ImpactSound(point, force);
	if (cvar("hud_joke_debug") >= 2)
		print(sprintf("ragdoll: follow-up %.1f u/s at %v, detached %g\n", speed, point, body.rm_parts));
};

// A partner's shoulder or chest works as a moving handhold. Reject a
// through-wall reach and freshly retired skeletons. Read, never drive, the
// other body (it might already be asleep or solid).
entity(entity body, vector pos) RM_Neighbour =
{
	local entity peer, nearest;
	local float i, dist, best;
	local vector d;
	nearest = world;
	best = 42 * body.scale;
	for (i = -1; i < QP_REMOTE_MAX + QP_PILE_MAX; i += 1)
	{
		if (i < 0) peer = qp_doll;
		else if (i < QP_REMOTE_MAX) peer = qp_remote[i];
		else peer = qp_pile[i - QP_REMOTE_MAX];
		if (!peer || peer == body || !peer.skeletonindex || peer.modelindex != body.modelindex) continue;
		d = peer.origin - pos;
		if (d * d > 100 * 100) continue;
		dist = vlen(QP_Tag(peer, qp_chest) - pos);
		if (dist < best) { best = dist; nearest = peer; }
	}
	return nearest;
};

// The backend's impulsebody sets velocity, not force. Carry the falling
// body's velocity into a reach. Only a hand close enough to catch can slow
// relative to the world; slip after a short pull or immediately on overload.
void(entity body, float arm, vector vel, vector goal, float catchable, vector carry) RM_Reach =
{
	local float left, distance, held;
	local vector hand, shoulder, d, pull, target;
	if (body.rm_broken & arm) return;
	left = arm == RM_LEFT_ARM;
	shoulder = QP_Tag(body, gettagindex(body, left ? "UpperArm_L" : "UpperArm_R"));
	hand = QP_Tag(body, gettagindex(body, left ? "Hand_L" : "Hand_R"));
	held = (body.rm_grip_arm == arm && cltime < body.rm_grip_until);
	if (held) goal = body.rm_grip;
	d = goal - shoulder;
	distance = vlen(d);
	if (held && distance > 29 * body.scale)
	{
		body.rm_grip_until = 0;
		return;
	}
	if (distance > 21 * body.scale) goal = shoulder + normalize(d) * (21 * body.scale);
	traceline(shoulder, goal, MOVE_NOMONSTERS, world);
	if (trace_startsolid) return;
	if (trace_fraction < 0.98)
	{
		goal = trace_endpos + trace_plane_normal * 3;
		if (held) body.rm_grip_until = 0;
		catchable = held = FALSE;
	}
	if (catchable && !held && cltime >= body.rm_release && distance < 25 * body.scale && vlen(goal - hand) < 10 * body.scale)
	{
		body.rm_grip_arm = arm;
		body.rm_grip = goal;
		body.rm_grip_until = cltime + 0.24;
		body.rm_release = cltime + 0.55;
		held = TRUE;
		if (cvar("hud_joke_debug") >= 2) print("ragdoll: caught a handhold\n");
	}
	pull = (goal - hand) * (held ? 17 : 10);
	if (vlen(pull) > 155) pull = normalize(pull) * 155;
	target = vel + pull;
	if (held)
	{
		if (vlen(vel - carry) > 370 || vlen(goal - hand) > 16 * body.scale)
			body.rm_grip_until = 0;
		else
		{
			target = carry + pull;
			body.rm_grip += carry * 0.05;
		}
	}
	skel_ragupdate(body, sprintf("impulsebody %s %g %g %g", left ? "lforearm" : "rforearm", target_x, target_y, target_z), 0);
};

void(entity body, vector pos, vector vel) RM_Brace =
{
	local entity peer;
	local vector chest, goal, spread, carry, rim, normal;
	local float catchable, imminent;
	if ((body.rm_broken & (RM_LEFT_ARM | RM_RIGHT_ARM)) == (RM_LEFT_ARM | RM_RIGHT_ARM)) return;
	if (vel * vel > 800 * 800) return;
	if (vel * vel < 65 * 65 && cltime >= body.rm_grip_until) return;
	catchable = FALSE;
	carry = '0 0 0';
	chest = QP_Tag(body, qp_chest);
	spread = v_right * (8 * body.scale);
	// Look ahead along the tumble. Brace into a landing; at a vertical
	// face probe down just over its lip for a reachable edge instead.
	traceline(chest, chest + vel * 0.15 + '0 0 -9', MOVE_NOMONSTERS, world);
	imminent = (!trace_startsolid && trace_fraction < 1 && vel * trace_plane_normal < -45);
	if (imminent)
	{
		normal = trace_plane_normal;
		goal = trace_endpos + normal * 4;
		if (fabs(normal_z) < 0.35)
		{
			rim = trace_endpos - normal * 3;
			traceline(rim + '0 0 20', rim, MOVE_NOMONSTERS, world);
			if (!trace_startsolid && trace_fraction < 1 && trace_plane_normal_z > 0.65)
			{
				goal = trace_endpos + normal * 4 + '0 0 3';
				catchable = TRUE;
			}
		}
	}
	else
	{
		peer = RM_Neighbour(body, chest);
		if (peer)
		{
			goal = QP_Tag(peer, qp_chest);
			if (cltime - peer.rm_sample_at < 0.15) carry = peer.rm_velocity;
			catchable = TRUE;
			spread *= 0.5;
		}
		else
		{
			// In free fall tuck the surviving hands around the face.
			if (vel_z > -90 && cltime >= body.rm_grip_until) return;
			goal = QP_Tag(body, gettagindex(body, "Head"));
			goal += v_forward * (8 * body.scale);
		}
	}
	if (cvar("hud_joke_debug") >= 3) print(sprintf("ragdoll: brace %g, reach %g\n", imminent, catchable));
	RM_Reach(body, RM_LEFT_ARM, vel, goal - spread, catchable, carry);
	RM_Reach(body, RM_RIGHT_ARM, vel, goal + spread, catchable, carry);
};

void(entity body) RM_Reflex =
{
	local float dt, rate;
	local vector pos, vel;
	dt = cltime - body.rm_sample_at;
	if (dt < 0.05) return;
	RM_Fault(body);
	vel = '0 0 0';
	pos = QP_Tag(body, qp_hip);
	// Impulses and break thresholds are in simulation units/second. Don't
	// feed slowed render velocities back into the solver or act while paused.
	rate = cvar("r_ragdoll_timescale");
	if (body.rm_sample_at && dt < 0.2 && rate > 0)
	{
		vel = (pos - body.rm_prev_hip) / (dt * rate);
		if (vel * vel < 2000 * 2000)
		{
			RM_Contact(body, pos, vel);
			RM_Brace(body, pos, vel);
		}
		else vel = '0 0 0';
	}
	body.rm_sample_at = cltime;
	body.rm_velocity = vel;
	body.rm_prev_hip = pos;
};
