// One surface: each set of three IQM skins differs only on the visor.
#define RM_ZAP 3
#define RM_OUT 6
#define RM_BUMP 60
.float rm_zap_until;
float rm_eyes;

void(entity e) RM_Zap =
{
	if (!e) return;
	e.rm_zap_until = cltime + 0.42;
	if (cvar("hud_joke_debug")) print("ragdoll: visor short circuit\n");
};

float(float robot, float paint) RM_CrashSkin =
{
	if (robot && rm_eyes) return paint + RM_OUT;
	return paint;
};

// The robot is rigidly weighted: no triangles bridge a joint. Release at most
// two existing parts of the crash skeleton, never the live pose. They still
// sleep, freeze and go away with the scene. No additional physics objects.
.float rm_parts, rm_break_time;
.float rm_arm_root, rm_arm_tip, rm_leg_root, rm_leg_tip;
vector(entity e, float tag) QP_Tag;
void(vector first, vector second, vector normal, float force, float parts) RM_Burst;
void(entity body, vector center, vector normal, float incoming, float force, vector blend) RM_Impact =
{
	local float threshold, left;
	local vector toss, along, first, second;
	// At impact, the first drawn pose includes the short handoff from the live
	// model. Read the actual joint pivots before physics can pull them apart.
	first = second = center;
	threshold = cvar("cl_ragdoll_break");
	if (threshold > 0 && incoming >= threshold)
	{
		makevectors(body.angles);
		left = (normal * v_right >= 0);
		along = normalize(crossproduct(normal, '0 0 1')) * (left ? 1 : -1);
		if (skel_ragupdate(body, left ? "enablejoint elbow_l 0" : "enablejoint elbow_r 0", 0))
		{
			body.rm_arm_root = gettagindex(body, left ? "UpperArm_L" : "UpperArm_R");
			body.rm_arm_tip = gettagindex(body, left ? "LowerArm_L" : "LowerArm_R");
			first = QP_Tag(body, body.rm_arm_tip);
			toss = along * 105 + normal * 60 + '0 0 95';
			skel_ragupdate(body, sprintf("impulsebody %s %g %g %g 9 -4 6", left ? "lforearm" : "rforearm", toss_x, toss_y, toss_z), 0);
			body.rm_parts = 1;
		}
		if (incoming >= 1.5 * threshold)
		if (skel_ragupdate(body, left ? "enablejoint knee_r 0" : "enablejoint knee_l 0", 0))
		{
			body.rm_leg_root = gettagindex(body, left ? "UpperLeg_R" : "UpperLeg_L");
			body.rm_leg_tip = gettagindex(body, left ? "LowerLeg_R" : "LowerLeg_L");
			second = QP_Tag(body, body.rm_leg_tip);
			if (!body.rm_parts) first = second;
			toss = normal * 80 - along * 85 + '0 0 70';
			skel_ragupdate(body, sprintf("impulsebody %s %g %g %g -6 5 4", left ? "rshin" : "lshin", toss_x, toss_y, toss_z), 0);
			body.rm_parts += 1;
		}
	}
	if (body.rm_parts) body.rm_break_time = cltime;
	RM_Burst(first + blend, second + blend, normal, force, body.rm_parts);
};

// P2379: capture the endpoints while each body has the exact origin submitted
// to the renderer. Keep only points, never an edict or a pose across frames.
#define RM_LINKS 4
vector rm_socket[RM_LINKS], rm_tip[RM_LINKS];
float rm_charge[RM_LINKS], rm_links, rm_lit;

void(entity body, float upper, float lower, float span, float charge) RM_Link =
{
	local vector start, end, delta;
	local float d2;
	if (rm_links >= RM_LINKS || upper <= 0 || lower <= 0) return;
	// Once severed, the lower pivot follows the flying part. Reconstruct the
	// empty socket from the upper bone's local -Z and the IQM bind length.
	start = QP_Tag(body, upper);
	start -= v_up * (span * body.scale);
	end = QP_Tag(body, lower);
	delta = end - start;
	d2 = delta * delta;
	if (d2 < 4 || d2 >= 144 * 144) return;
	rm_socket[rm_links] = start;
	rm_tip[rm_links] = end;
	rm_charge[rm_links] = charge * min(1, (144 * 144 - d2) / 8192);
	rm_links += 1;
};

void(entity body) RM_QueueLinks =
{
	local float age, life, charge;
	local vector range;
	if (!body.rm_parts || rm_links >= RM_LINKS) return;
	age = cltime - body.rm_break_time;
	if (age < 0 || age >= 2) return;
	// Do not spend the shared budget or touch any bones on distant peers.
	range = body.origin - getproperty(VF_ORIGIN);
	if (range * range > 896 * 896) return;
	life = min(2, cvar("cl_ragdoll_arcs"));
	if (age >= life) return;
	charge = min(1, (life - age) * 4);
	if (body.rm_arm_tip) RM_Link(body, body.rm_arm_root, body.rm_arm_tip, 11, charge);
	if (body.rm_leg_tip) RM_Link(body, body.rm_leg_root, body.rm_leg_tip, 13.5, charge);
};

// One depth-tested additive batch. The thin core and blue fringe use the
// same edge at each bend. No extra lights, particle systems or scene passes.
void(vector a, vector b, vector half, vector tint, float bright, float tail) RM_Ribbon =
{
	R_BeginPolygon("", DRAWFLAG_ADD | DRAWFLAG_TWOSIDED);
	R_PolygonVertex(a - half, '0 0 0', tint, bright);
	R_PolygonVertex(a + half, '0 0 0', tint, bright);
	R_PolygonVertex(b + half, '0 0 0', tint, tail);
	R_PolygonVertex(b - half, '0 0 0', tint, tail);
	R_EndPolygon();
};

void(vector eye, vector forward) RM_DrawLinks =
{
	local float i, j, tick, phase, glow, amp, sparks;
	local vector start, end, gap, side, a, b, dir;
	tick = floor(cltime * 18);
	sparks = cvar("cl_ragdoll_sparks") > 0;
	for (i = 0; i < rm_links; i += 1)
	{
		start = rm_socket[i];
		end = rm_tip[i];
		a = start - eye;
		if (a * a > 768 * 768 || a * forward <= 5 || (end - eye) * forward <= 5) continue;
		gap = end - start;
		side = crossproduct(gap, a);
		if (side * side < 0.001) continue;
		side = normalize(side);
		phase = tick * 2.37 + i * 4.1;
		glow = rm_charge[i] * (0.86 + 0.14 * sin(phase));
		amp = min(3.6, vlen(gap) * 0.11);
		a = start;
		for (j = 1; j <= 5; j += 1)
		{
			b = end;
			if (j < 5) b = start + gap * (j * 0.2) + side * (amp * sin(phase + j * 2.65));
			RM_Ribbon(a, b, side * 0.82, '0.04 0.39 1', glow * 0.45, glow * 0.45);
			RM_Ribbon(a, b, side * 0.29, '0.7 1 1', glow, glow);
			a = b;
		}
		if (sparks)
		{
			dir = normalize(gap);
			b = side * (5 + 2 * cos(phase));
			RM_Ribbon(start, start + b + dir * 4, dir * 0.38, '0.65 1 1', glow, 0);
			RM_Ribbon(end, end - b - dir * 3, dir * 0.38, '1 0.8 0.34', glow, 0);
		}
		rm_lit += 1;
	}
};

// A fixed ring across the entire view, not a physics entity per piece. Velocities
// are chosen once per burst. Cogs trace the floor once, never per frame.
#define RM_POOL 96
#define RM_GEAR "wos_ragman_cog"
vector rm_pos[RM_POOL], rm_vel[RM_POOL];
float rm_start[RM_POOL], rm_end[RM_POOL], rm_fade[RM_POOL], rm_spin[RM_POOL], rm_stop[RM_POOL];
float rm_next, rm_until, rm_drawn, rm_gear_ready;

void() RM_Clear =
{
	local float i;
	for (i = 0; i < RM_POOL; i += 1) rm_end[i] = 0;
	rm_until = rm_next = rm_drawn = 0;
	rm_links = rm_lit = 0;
};

void() RM_GearMaterial =
{
	if (rm_gear_ready) return;
	rm_gear_ready = shaderforname(RM_GEAR, "{\ncull none\nsort blend\n{\nclampmap models/ragman/cog.png\nrgbgen vertex\nalphagen vertex\nblendfunc blend\n}\n}\n");
};

// Drag caps lateral travel. Estimate the landing height below the arc and
// solve z = vz*t - 64*t*t once, so long fades leave the cog in sight.
float(vector start, vector v) RM_Landing =
{
	local vector p;
	p = start + [v_x, v_y, 0] * 0.55;
	traceline(p, p - '0 0 112', MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction == 1) return 6;
	return (v_z + sqrt(v_z * v_z + 256 * max(0, p_z - trace_endpos_z - 3))) / 128;
};

void(vector first, vector second, vector normal, float force, float parts) RM_Burst =
{
	local float i, k, gears, sparks, fade, a, speed, phase;
	local vector v;
	gears = bound(0, floor(cvar("cl_ragdoll_cogs")), 12);
	sparks = bound(0, floor(cvar("cl_ragdoll_sparks")), 24);
	if (!gears && !sparks) return;
	if (gears) RM_GearMaterial();
	fade = bound(0, cvar("cl_ragdoll_fade"), 5);
	phase = rm_next;
	if (cvar("hud_joke_debug") >= 2)
		print(sprintf("ragdoll: %g breaks, debris origins %v / %v\n", parts, first, parts == 2 ? second : first));
	for (i = 0; i < gears + sparks; i += 1)
	{
		k = rm_next;
		rm_next += 1;
		if (rm_next >= RM_POOL) rm_next = 0;
		// Split each per-crash budget between sockets, even for odd counts.
		rm_pos[k] = first;
		if (parts == 2 && ((i < gears ? i : i - gears) & 1)) rm_pos[k] = second;
		a = i * 2.4 + phase;
		speed = (i < gears ? 28 : 96) * (0.8 + 0.4 * force);
		v = [cos(a), sin(a), 0.35 + 0.55 * fabs(sin(3 * a))] * speed;
		if (i < gears) v_z = 35 + 18 * fabs(cos(2 * a));
		v -= normal * (2 * min(0, v * normal));
		rm_vel[k] = v;
		rm_spin[k] = i < gears ? (i & 1 ? -6 : 7) : 0;
		if (i < gears) rm_stop[k] = RM_Landing(rm_pos[k], v);
		rm_start[k] = cltime;
		rm_fade[k] = fade;
		rm_end[k] = cltime + 0.35 + fade;
		rm_until = max(rm_until, rm_end[k]);
	}
	if (cvar("hud_joke_debug")) print(sprintf("ragdoll: burst %g cogs %g sparks fade %.2f\n", gears, sparks, fade));
};

void() RM_Draw =
{
	local float i, age, opacity, a, phase, gear, t;
	local vector eye, right, up, p, d, r, u, tint, v;
	rm_drawn = rm_lit = 0;
	if (cltime >= rm_until && !rm_links) return;
	eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	if (rm_links) RM_DrawLinks(eye, v_forward);
	if (cltime >= rm_until) return;
	right = v_right;
	up = v_up;
	// Group by material even when several crashes overlap.
	for (gear = 0; gear <= 1; gear += 1)
	for (i = 0; i < RM_POOL; i += 1)
	{
		if (rm_end[i] <= cltime || ((rm_spin[i] != 0) != gear)) continue;
		age = cltime - rm_start[i];
		if (age < 0) continue;
		v = rm_vel[i];
		t = min(age, rm_stop[i]);
		if (gear)
		{
			p = rm_pos[i] + [v_x, v_y, 0] * (t / (1 + t)) + [0, 0, (v_z - 64 * t) * t];
		}
		else p = rm_pos[i] + v * age - '0 0 160' * (age * age);
		d = p - eye;
		if (d * v_forward <= 7 || d * d > 1536 * 1536) continue;
		opacity = rm_fade[i] > 0 ? min(1, (rm_end[i] - cltime) / rm_fade[i]) : 1;
		if (gear)
		{
			phase = rm_spin[i] * t + i;
			r = (right * cos(phase) + up * sin(phase)) * 3.5;
			u = (up * cos(phase) - right * sin(phase)) * 3.5;
			R_BeginPolygon(RM_GEAR, DRAWFLAG_TWOSIDED);
			R_PolygonVertex(p-r+u, '0 0 0', '1 1 1', opacity);
			R_PolygonVertex(p+r+u, '1 0 0', '1 1 1', opacity);
			R_PolygonVertex(p+r-u, '1 1 0', '1 1 1', opacity);
			R_PolygonVertex(p-r-u, '0 1 0', '1 1 1', opacity);
		}
		else
		{
			u = '0 0 320' * age - v;
			r = crossproduct(u, d);
			if (r * r < 0.0001) continue;
			r = normalize(r) * 0.55;
			u = normalize(u) * 10;
			tint = i & 1 ? '0.1 0.9 1' : '1 0.75 0.2';
			a = opacity * opacity;
			R_BeginPolygon("", DRAWFLAG_TWOSIDED);
			R_PolygonVertex(p-r, '0 0 0', '1 1 1', a);
			R_PolygonVertex(p+r, '1 0 0', '1 1 1', a);
			R_PolygonVertex(p+u+r, '1 1 0', tint, 0);
			R_PolygonVertex(p+u-r, '0 1 0', tint, 0);
		}
		R_EndPolygon();
		rm_drawn += 1;
	}
};

// A connected shoulder-to-elbow span is 11 units and hip-to-knee 13.5.
float(entity e, string upper, string lower) RM_Span =
{
	local vector from;
	from = gettaginfo(e, gettagindex(e, upper));
	return vlen(from - gettaginfo(e, gettagindex(e, lower))) * e.scale;
};

void(entity live, entity body) RM_Status =
{
	print(sprintf("ragdoll: live skin %g, crash skin %g, debris drawn %g/%g\n",
	              live ? live.skin : -1, body ? body.skin : -1, rm_drawn, RM_POOL));
	print(sprintf("ragdoll: electrical links drawn %g/%g\n", rm_lit, RM_LINKS));
	if (body && body.rm_parts)
		print(sprintf("ragdoll: detached %g, arm spans %.1f/%.1f, leg spans %.1f/%.1f\n", body.rm_parts,
		              RM_Span(body, "UpperArm_L", "LowerArm_L"), RM_Span(body, "UpperArm_R", "LowerArm_R"),
		              RM_Span(body, "UpperLeg_L", "LowerLeg_L"), RM_Span(body, "UpperLeg_R", "LowerLeg_R")));
};
