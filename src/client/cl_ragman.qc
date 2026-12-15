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
.float rm_parts;
void(entity body, vector normal, float incoming) RM_Break =
{
	local float threshold, left;
	local vector toss, along;
	threshold = cvar("cl_ragdoll_break");
	if (threshold <= 0 || incoming < threshold) return;
	makevectors(body.angles);
	left = (normal * v_right >= 0);
	along = normalize(crossproduct(normal, '0 0 1')) * (left ? 1 : -1);
	if (skel_ragupdate(body, left ? "enablejoint elbow_l 0" : "enablejoint elbow_r 0", 0))
	{
		toss = along * 105 + normal * 60 + '0 0 95';
		skel_ragupdate(body, sprintf("impulsebody %s %g %g %g 9 -4 6", left ? "lforearm" : "rforearm", toss_x, toss_y, toss_z), 0);
		body.rm_parts = 1;
	}
	if (incoming >= 1.5 * threshold)
	if (skel_ragupdate(body, left ? "enablejoint knee_r 0" : "enablejoint knee_l 0", 0))
	{
		toss = normal * 80 - along * 85 + '0 0 70';
		skel_ragupdate(body, sprintf("impulsebody %s %g %g %g -6 5 4", left ? "rshin" : "lshin", toss_x, toss_y, toss_z), 0);
		body.rm_parts += 1;
	}
};

// A fixed ring across the entire view, not a physics entity per piece. Velocities
// are chosen once per burst. Cosmetic fragments don't collide or cast shadows.
#define RM_POOL 96
#define RM_GEAR "wos_ragman_cog"
vector rm_pos[RM_POOL], rm_vel[RM_POOL];
float rm_start[RM_POOL], rm_end[RM_POOL], rm_fade[RM_POOL], rm_spin[RM_POOL];
float rm_next, rm_until, rm_drawn, rm_gear_ready;

void() RM_Clear =
{
	local float i;
	for (i = 0; i < RM_POOL; i += 1) rm_end[i] = 0;
	rm_until = rm_next = rm_drawn = 0;
};

void() RM_GearMaterial =
{
	if (rm_gear_ready) return;
	rm_gear_ready = shaderforname(RM_GEAR, "{\ncull none\nsort blend\n{\nclampmap models/ragman/cog.png\nrgbgen vertex\nalphagen vertex\nblendfunc blend\n}\n}\n");
};

void(vector center, vector normal, float force) RM_Burst =
{
	local float i, k, gears, sparks, fade, a, speed;
	local vector v;
	gears = bound(0, floor(cvar("cl_ragdoll_cogs")), 12);
	sparks = bound(0, floor(cvar("cl_ragdoll_sparks")), 24);
	if (!gears && !sparks) return;
	if (gears) RM_GearMaterial();
	fade = bound(0, cvar("cl_ragdoll_fade"), 5);
	for (i = 0; i < gears + sparks; i += 1)
	{
		k = rm_next;
		rm_next += 1;
		if (rm_next >= RM_POOL) rm_next = 0;
		a = i * 2.4 + k;
		speed = (i < gears ? 55 : 145) * (0.8 + 0.4 * force);
		v = [cos(a), sin(a), 0.35 + 0.55 * fabs(sin(3 * a))];
		// Reflect the wall-facing half of the spray back into the room.
		v -= normal * (2 * min(0, v * normal));
		rm_pos[k] = center + normal * 4;
		rm_vel[k] = v * speed;
		rm_spin[k] = i < gears ? (i & 1 ? -9 : 11) : 0;
		rm_start[k] = cltime;
		rm_fade[k] = fade;
		rm_end[k] = cltime + 0.35 + fade;
		rm_until = max(rm_until, rm_end[k]);
	}
	if (cvar("hud_joke_debug")) print(sprintf("ragdoll: burst %g cogs %g sparks fade %.2f\n", gears, sparks, fade));
};

void() RM_Draw =
{
	local float i, age, opacity, a, phase, gear;
	local vector eye, right, up, p, d, r, u, tint;
	rm_drawn = 0;
	if (cltime >= rm_until) return;
	eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	right = v_right;
	up = v_up;
	// Group by material even when several crashes overlap.
	for (gear = 0; gear <= 1; gear += 1)
	for (i = 0; i < RM_POOL; i += 1)
	{
		if (rm_end[i] <= cltime || ((rm_spin[i] != 0) != gear)) continue;
		age = cltime - rm_start[i];
		if (age < 0) continue;
		p = rm_pos[i] + rm_vel[i] * age - '0 0 160' * (age * age);
		d = p - eye;
		if (d * v_forward <= 7 || d * d > 1536 * 1536) continue;
		opacity = rm_fade[i] > 0 ? min(1, (rm_end[i] - cltime) / rm_fade[i]) : 1;
		if (gear)
		{
			phase = rm_spin[i] * age + i;
			r = (right * cos(phase) + up * sin(phase)) * 3;
			u = (up * cos(phase) - right * sin(phase)) * 3;
			R_BeginPolygon(RM_GEAR, DRAWFLAG_TWOSIDED);
			R_PolygonVertex(p-r+u, '0 0 0', '1 1 1', opacity);
			R_PolygonVertex(p+r+u, '1 0 0', '1 1 1', opacity);
			R_PolygonVertex(p+r-u, '1 1 0', '1 1 1', opacity);
			R_PolygonVertex(p-r-u, '0 1 0', '1 1 1', opacity);
		}
		else
		{
			u = '0 0 320' * age - rm_vel[i];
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
	if (body && body.rm_parts)
		print(sprintf("ragdoll: detached %g, arm spans %.1f/%.1f, leg spans %.1f/%.1f\n", body.rm_parts,
		              RM_Span(body, "UpperArm_L", "LowerArm_L"), RM_Span(body, "UpperArm_R", "LowerArm_R"),
		              RM_Span(body, "UpperLeg_L", "LowerLeg_L"), RM_Span(body, "UpperLeg_R", "LowerLeg_R")));
};
