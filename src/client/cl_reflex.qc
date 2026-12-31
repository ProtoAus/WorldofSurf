// P2382. Short-lived reactions on passive, client-side robots only. Sample
// world pivots (the draw origin is rebased as the body travels). Never hold
// references to a peer across frames: a pile slot can disappear or be reused.
.float rm_grip_until, rm_grip_arm, rm_release;
.vector rm_grip;

// One final fault per wreck. Wait for BOTH the pelvis and the chest to
// settle over solid ground. A slow apex, a wall hit and a later pile wake
// must not consume or replenish the budget. Keep the last flicker visual
// only: changing the skin cannot wake a sleeping pile.
void(entity body) RM_FaultEyes =
{
	local float left, paint;
	if (!body.rm_glitch_until) return;
	left = body.rm_glitch_until - cltime;
	paint = body.skin % 3;
	body.skin = RM_CrashSkin(TRUE, paint);
	if (!rm_eyes || left <= 0) body.rm_glitch_until = 0;
	else if (left > 0.28) return;
	else if (left > 0.19 || (left < 0.12 && left > 0.055)) body.skin = paint + RM_ZAP;
};

void(entity body, vector pos, vector chest) RM_Pop =
{
	local float i, upper, best, score, previous;
	local vector joint, point, origin, out, dir, view;
	best = -10000;
	previous = body.rm_last_socket;
	origin = (pos + chest) * 0.5;
	point = chest;
	view = getproperty(VF_ORIGIN);
	if (qp_camready) view = qp_cameye;
	view = normalize(view - origin);
	// Prefer an exposed socket, not the tip of a detached forearm. Give
	// the second discharge a different pair of joints where possible.
	for (i = 0; i < 4; i += 1)
	{
		upper = i < 2 ? rm_arm + i * 3 : qp_hip + 1 + (i - 2) * 3;
		joint = QP_Tag(body, upper);
		joint -= v_up * ((i < 2 ? 11 : 13.5) * body.scale);
		dir = joint - origin;
		score = dir_z + dir * view + random() * 3;
		if (i + 1 == previous) continue;
		if (score > best) { best = score; point = joint; body.rm_last_socket = i + 1; }
	}
	out = normalize(point - origin);
	out_z = max(0.2, out_z);
	// Start at the visible edge of the casing instead of inside its mesh.
	RM_JointSpark(point + (view * 3 + out * 2.5 + '0 0 2') * body.scale, out);
};

void(entity body, vector hip, float dt, float still) RM_Fault =
{
	local vector chest, motion;
	local float age;
	age = cltime - body.rm_wrecked;
	if (age > 15 || body.rm_fired >= 2)
	{
		if (!body.rm_glitch_until) body.rm_wrecked = 0;
		return;
	}
	chest = QP_Tag(body, qp_chest);
	motion = chest - body.rm_last_chest;
	body.rm_last_chest = chest;
	if (!still || motion * motion > 32 * 32 * dt * dt)
	{
		body.rm_still_at = 0;
		return;
	}
	if (!body.rm_still_at) body.rm_still_at = cltime;
	if (cltime - body.rm_still_at < 0.22 || age < 0.65 || cltime < body.rm_fault_at) return;
	traceline(hip, hip - '0 0 32' * body.scale, MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction >= 1 || trace_plane_normal_z < 0.35)
	{
		body.rm_fault_at = cltime + 0.2;
		return;
	}
	if (cvar("cl_ragdoll_sparks") > 0) RM_Pop(body, hip, chest);
	if (!body.rm_fired && cvar("cl_ragdoll_sparks") > 0 && random() < 0.65)
	{
		body.rm_fired = 1;
		body.rm_fault_at = cltime + 0.24 + random() * 0.16;
	}
	else
	{
		body.rm_fired = 2;
		if (rm_eyes && rm_fault_art)
		{
			// Even a short drop gets a beat of silence before the last flicker.
			body.rm_glitch_until = max(cltime, body.rm_wrecked + 1.85) + 0.28;
			RM_FaultEyes(body);
		}
	}
	if (cvar("hud_joke_debug") >= 2)
		print(sprintf("ragdoll: settled fault %.2fs, still %.2fs, final %g, skin %g\n", age, cltime - body.rm_still_at, body.rm_fired == 2, body.skin));
};

void(entity body) RM_SleepingFault =
{
	local float dt;
	RM_FaultEyes(body);
	dt = cltime - body.rm_sample_at;
	if (dt < 0.05) return;
	body.rm_sample_at = cltime;
	RM_Fault(body, QP_Tag(body, qp_hip), dt, TRUE);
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
	QP_ImpactSound(point, force, FALSE);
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

// Detect only dry-to-wet crossings at the existing 20 Hz hip sample. Find
// the boundary along the actual path rather than emitting deep under water.
void(entity body, vector pos) RM_Water =
{
	local float i, wet;
	local vector a, b, mid;
	wet = (pointcontents(pos) == CONTENT_WATER);
	if (wet && !body.rm_wet && cltime >= body.rm_splash_at)
	{
		a = body.rm_prev_hip;
		b = pos;
		for (i = 0; i < 6; i += 1)
		{
			mid = (a + b) * 0.5;
			if (pointcontents(mid) == CONTENT_WATER) b = mid;
			else a = mid;
		}
		RM_Splash(a);
		body.rm_splash_at = cltime + 0.5;
	}
	body.rm_wet = wet;
};

void(entity body) RM_Reflex =
{
	local float dt, rate;
	local vector pos, vel;
	RM_FaultEyes(body);
	dt = cltime - body.rm_sample_at;
	if (dt < 0.05) return;
	vel = '0 0 0';
	pos = QP_Tag(body, qp_hip);
	// Impulses and break thresholds are in simulation units/second. Don't
	// feed slowed render velocities back into the solver or act while paused.
	rate = cvar("r_ragdoll_timescale");
	if (rate > 0) RM_Water(body, pos);
	if (!body.rm_wet && body.rm_sample_at && dt < 0.2 && rate > 0)
	{
		vel = (pos - body.rm_prev_hip) / (dt * rate);
		if (vel * vel < 2000 * 2000)
		{
			RM_Contact(body, pos, vel);
			RM_Brace(body, pos, vel);
		}
		else vel = '0 0 0';
	}
	if (body.rm_wrecked && rate > 0)
		RM_Fault(body, pos, dt, dt < 0.2 && vlen(pos - body.rm_prev_hip) < 24 * dt * rate);
	body.rm_sample_at = cltime;
	body.rm_velocity = vel;
	body.rm_prev_hip = pos;
};
