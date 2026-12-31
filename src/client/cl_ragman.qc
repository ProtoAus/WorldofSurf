// Use the server's connection ID and the map as a shared random seed. No
// paint messages, per-viewer override or rerolls on death/colour changes.
float(float slot) RM_Paint =
{
	local float seed;
	if (slot < 1 || slot > QP_NET_SLOTS) return 0;
	seed = crc16(FALSE, strcat(mapname, ":", getplayerkeyvalue(slot - 1, "userid"), ":", ftos(slot)));
	return seed % 3;
};

// One surface: each set of three IQM skins differs only on the visor.
#define RM_ZAP 3
#define RM_OUT 6
#define RM_LID 9
#define RM_BLINK 12
#define RM_BUMP 60
.float rm_zap_until;
float rm_eyes, rm_blink_art, rm_fault_art;
.float rm_nextblink, rm_blink_end;

// 45 ms closing, 65 ms closed, 55 ms opening. Schedule onset to onset
// per live entity. No per-frame random draws, and never animate crash skins.
float(entity e, float now) RM_Blink =
{
	local float left;
	if (!rm_eyes || !rm_blink_art) return 0;
	if (!e.rm_nextblink || e.rm_nextblink > now + 7)
	{
		e.rm_nextblink = now + 5 + 2 * random();
		e.rm_blink_end = 0;
	}
	if (now >= e.rm_nextblink)
	{
		e.rm_blink_end = now + 0.165;
		e.rm_nextblink = now + 5 + 2 * random();
	}
	left = e.rm_blink_end - now;
	if (left <= 0) return 0;
	return (left > 0.12 || left < 0.055) ? RM_LID : RM_BLINK;
};

void(entity e) RM_Zap =
{
	if (!e) return;
	e.rm_zap_until = cltime + 0.42;
	if (cvar("hud_joke_debug")) print("ragdoll: visor short circuit\n");
};

float(float robot, float paint) RM_CrashSkin =
{
	if (robot) return paint + RM_OUT; // disabling effects leaves an inert wreck, not live pupils
	return paint;
};

// Release at most one elbow and one knee per impact. Record the exact
// joints on the body: later contacts must not reseed already loose parts.
#define RM_LEFT_ARM 1
#define RM_RIGHT_ARM 2
#define RM_LEFT_LEG 4
#define RM_RIGHT_LEG 8
.float rm_parts, rm_broken, rm_arm_l, rm_arm_r, rm_leg_l, rm_leg_r;
.float rm_next_hit, rm_still_at, rm_wrecked, rm_fired, rm_fault_at, rm_glitch_until, rm_last_socket;
.vector rm_last_chest;
.float rm_sample_at, rm_wet, rm_splash_at;
.vector rm_prev_hip, rm_velocity, rm_hit_normal;
vector(entity e, float tag) QP_Tag;
void(vector first, vector second, vector normal, float force, float parts) RM_Burst;
void(entity body, vector center, vector normal, float incoming, float force, vector blend) RM_Impact =
{
	local float threshold, left, parts, arm, leg;
	local vector toss, along, first, second;
	// At impact, the first drawn pose includes the short handoff from the live
	// model. Read the actual joint pivots before physics can pull them apart.
	parts = 0;
	first = second = center;
	body.rm_hit_normal = normal;
	body.rm_next_hit = cltime + 0.18;
	threshold = cvar("cl_ragdoll_break");
	if (threshold > 0 && incoming >= threshold)
	{
		makevectors(body.angles);
		left = (normal * v_right >= 0);
		if (body.rm_broken & (left ? RM_LEFT_ARM : RM_RIGHT_ARM)) left = !left;
		arm = left ? RM_LEFT_ARM : RM_RIGHT_ARM;
		along = (fabs(normal_z) > 0.95 ? v_right : normalize(crossproduct(normal, '0 0 1'))) * (left ? 1 : -1);
		if (!(body.rm_broken & arm))
		if (skel_ragupdate(body, left ? "enablejoint elbow_l 0" : "enablejoint elbow_r 0", 0))
		{
			body.rm_broken |= arm;
			if (left) body.rm_arm_l = cltime; else body.rm_arm_r = cltime;
			first = QP_Tag(body, gettagindex(body, left ? "LowerArm_L" : "LowerArm_R"));
			toss = along * 105 + normal * 60 + '0 0 95';
			skel_ragupdate(body, sprintf("impulsebody %s %g %g %g 9 -4 6", left ? "lforearm" : "rforearm", toss_x, toss_y, toss_z), 0);
			parts = 1;
		}
		if (body.rm_broken & (left ? RM_RIGHT_LEG : RM_LEFT_LEG)) left = !left;
		leg = left ? RM_RIGHT_LEG : RM_LEFT_LEG;
		if (incoming >= 1.5 * threshold && !(body.rm_broken & leg))
		if (skel_ragupdate(body, left ? "enablejoint knee_r 0" : "enablejoint knee_l 0", 0))
		{
			body.rm_broken |= leg;
			if (left) body.rm_leg_r = cltime; else body.rm_leg_l = cltime;
			second = QP_Tag(body, gettagindex(body, left ? "LowerLeg_R" : "LowerLeg_L"));
			if (!parts) first = second;
			toss = normal * 80 - along * 85 + '0 0 70';
			skel_ragupdate(body, sprintf("impulsebody %s %g %g %g -6 5 4", left ? "rshin" : "lshin", toss_x, toss_y, toss_z), 0);
			parts += 1;
		}
	}
	body.rm_parts += parts;
	RM_Burst(first + blend, second + blend, normal, force, parts);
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

void(entity body, float when, float life, string upper, string lower, float span) RM_Socket =
{
	local float age;
	age = cltime - when;
	if (age < 0 || age >= life || rm_links >= RM_LINKS) return;
	RM_Link(body, gettagindex(body, upper), gettagindex(body, lower), span, min(1, (life - age) * 4));
};

void(entity body) RM_QueueLinks =
{
	local float life;
	local vector range;
	if (!body.rm_parts || rm_links >= RM_LINKS || cltime > body.rm_next_hit + 2) return;
	// Do not spend the shared budget or touch any bones on distant peers.
	range = body.origin - getproperty(VF_ORIGIN);
	if (range * range > 896 * 896) return;
	life = min(2, cvar("cl_ragdoll_arcs"));
	if (body.rm_broken & RM_LEFT_ARM) RM_Socket(body, body.rm_arm_l, life, "UpperArm_L", "LowerArm_L", 11);
	if (body.rm_broken & RM_RIGHT_ARM) RM_Socket(body, body.rm_arm_r, life, "UpperArm_R", "LowerArm_R", 11);
	if (body.rm_broken & RM_LEFT_LEG) RM_Socket(body, body.rm_leg_l, life, "UpperLeg_L", "LowerLeg_L", 13.5);
	if (body.rm_broken & RM_RIGHT_LEG) RM_Socket(body, body.rm_leg_r, life, "UpperLeg_R", "LowerLeg_R", 13.5);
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

// A saturated edge under the white core stays legible on pale floors,
// where additive-only sparks wash out. Fade to a point at the outer end.
void(vector a, vector b, vector half, float alpha) RM_SparkEdge =
{
	R_BeginPolygon("", DRAWFLAG_TWOSIDED);
	R_PolygonVertex(a - half, '0 0 0', '0.06 0.42 1', alpha);
	R_PolygonVertex(a + half, '0 0 0', '0.06 0.42 1', alpha);
	R_PolygonVertex(b + half * 0.15, '0 0 0', '0.12 0.72 1', alpha * 0.45);
	R_PolygonVertex(b - half * 0.15, '0 0 0', '0.12 0.72 1', alpha * 0.45);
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
#define RM_WIRE "wos_ragman_wire"
#define RM_BOARD "wos_ragman_board"
float(string path) QP_Exists;
float rm_kind[RM_POOL], rm_wire_ready, rm_board_ready;
float rm_socket_flash[RM_POOL], rm_droplet[RM_POOL], rm_hot[RM_POOL];
vector rm_pos[RM_POOL], rm_vel[RM_POOL];
float rm_start[RM_POOL], rm_end[RM_POOL], rm_fade[RM_POOL], rm_spin[RM_POOL], rm_stop[RM_POOL];
float rm_next, rm_until, rm_drawn, rm_gear_ready, rm_scrape_next;
.float rm_scrape_at;
.vector rm_surfvel, rm_plane;

void() RM_Clear =
{
	local float i;
	for (i = 0; i < RM_POOL; i += 1) rm_end[i] = 0;
	rm_until = rm_next = rm_drawn = rm_scrape_next = 0;
	rm_links = rm_lit = 0;
};

void() RM_GearMaterial =
{
	local string shader;
	if (rm_gear_ready) return;
	shader = "{\ncull none\nsort blend\n{\nclampmap %s\nrgbgen vertex\nalphagen vertex\nblendfunc blend\n}\n}\n";
	rm_gear_ready = shaderforname(RM_GEAR, sprintf(shader, "models/ragman/cog.png"));
	if (QP_Exists("models/ragman/wire.png")) rm_wire_ready = shaderforname(RM_WIRE, sprintf(shader, "models/ragman/wire.png"));
	if (QP_Exists("models/ragman/board.png")) rm_board_ready = shaderforname(RM_BOARD, sprintf(shader, "models/ragman/board.png"));
};

// CSQC_RendererRestarted: the restart freed them, and R_BeginPolygon by name then drew the missing-texture checker.
void() RM_Lost =
{
	if (!rm_gear_ready) return;
	rm_gear_ready = rm_wire_ready = rm_board_ready = 0;
	RM_GearMaterial();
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

void(vector first, vector second, vector normal, float force, float parts, float gears, float sparks) RM_Emit =
{
	local float i, k, fade, a, speed, phase, volume;
	local string sample;
	local vector v;
	if (!gears && !sparks) return;
	if (gears) RM_GearMaterial();
	volume = bound(0, cvar("cl_ragdoll_impact_volume"), 1);
	if (sparks && volume)
	{
		sample = random() < 0.5 ? "ragman/spark1.wav" : "ragman/spark2.wav";
		if (QP_Exists(strcat("sound/", sample)))
			pointsound(first, sample, volume * (0.25 + force * 0.35), ATTN_NORM);
	}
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
		rm_kind[k] = rm_socket_flash[k] = rm_droplet[k] = rm_hot[k] = 0;
		if (i < gears)
		{
			rm_kind[k] = 1;
			if (i % 5 == 1 && rm_wire_ready) rm_kind[k] = 2;
			if (i % 5 == 3 && rm_board_ready) rm_kind[k] = 3;
			rm_stop[k] = RM_Landing(rm_pos[k], v);
		}
		rm_start[k] = cltime;
		rm_fade[k] = fade;
		rm_end[k] = cltime + 0.35 + fade;
		rm_until = max(rm_until, rm_end[k]);
	}
	if (cvar("hud_joke_debug")) print(sprintf("ragdoll: burst %g parts %g sparks fade %.2f\n", gears, sparks, fade));
};

void(vector first, vector second, vector normal, float force, float parts) RM_Burst =
{
	RM_Emit(first, second, normal, force, parts, bound(0, floor(cvar("cl_ragdoll_cogs")), 12),
	        bound(0, floor(cvar("cl_ragdoll_sparks")), 24));
};

// A socket pop starts with a brief star at the joint. Launch the streak
// up and out, not along a fallen bone into the floor. Same 96-slot budget.
void(vector point, vector out) RM_JointSpark =
{
	local float count, i, k, a;
	local vector dir;
	count = bound(0, floor(cvar("cl_ragdoll_sparks")), 4);
	if (!count) return;
	k = rm_next;
	RM_Emit(point, point, '0 0 1', 0.85, 0, 0, count);
	for (i = 0; i < count; i += 1)
	{
		a = k * 2.4;
		dir = normalize(out + [cos(a) * 0.5, sin(a) * 0.5, 0.95]);
		rm_vel[k] = dir * 129;
		rm_socket_flash[k] = i ? 1 : 2;
		k = (k + 1) % RM_POOL;
	}
};

// The bat's contact, not a joint break. One bright star and a short fan
// of hot streaks in the same bounded pool. The server cue owns the sound.
void(vector point) RM_StickHit =
{
	local float k, i, a;
	if (cvar("cl_ragdoll_sparks") < 1) return;
	for (i = 0; i < 7; i += 1)
	{
		k = rm_next;
		rm_next = (k + 1) % RM_POOL;
		rm_kind[k] = rm_droplet[k] = 0;
		rm_hot[k] = TRUE;
		rm_socket_flash[k] = i ? 0 : 2;
		rm_pos[k] = point;
		a = i * 2.4;
		rm_vel[k] = [cos(a) * 90, sin(a) * 90, 26 + 88 * cos(a * 3)] * (0.85 + 0.07 * i);
		rm_start[k] = cltime;
		rm_fade[k] = 0.19;
		rm_end[k] = cltime + 0.31;
		rm_until = max(rm_until, rm_end[k]);
	}
	if (cvar("developer") >= 2) print(sprintf("stick: sparks at %v\n", point));
};

// Each actual contact gets its own hot fleck. Never evict lingering crash
// debris or spray. The two contacts share a clock, not ring-index parity.
void(entity e, vector localpoint, vector fw, vector left, vector tangent, float amount) RM_Fleck =
{
	local float k, now;
	local vector normal, point;
	now = cltime;
	if (rm_end[rm_next] > now) return;
	normal = e.rm_plane;
	point = e.origin + e.scale * (fw * localpoint_x + left * localpoint_y + '0 0 1' * localpoint_z);
	// A fast rider can cross the end of the cached face between samples.
	// Confirm the actual spark point, not just the infinite plane.
	traceline(point + normal * 3, point - normal * 3, MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction == 1 || trace_plane_normal * normal < 0.95) return;
	k = rm_next;
	rm_next = (k + 1) % RM_POOL;
	rm_kind[k] = rm_droplet[k] = rm_socket_flash[k] = 0;
	rm_hot[k] = TRUE;
	rm_pos[k] = trace_endpos + normal * 0.8;
	// Keep some slide momentum: at 1,500 u/s a stationary particle
	// would be 75 units behind the glove after just 50 ms.
	rm_vel[k] = normal * (32 + 30 * random()) + tangent * (0.62 + 0.14 * random());
	rm_start[k] = now;
	rm_fade[k] = 0.09;
	rm_end[k] = now + 0.12 + 0.05 * amount;
	rm_until = max(rm_until, rm_end[k]);
};

void(entity e, vector boot, vector palm, vector fw, vector left, float footok, float handok) RM_Scrape =
{
	local vector tangent;
	local float amount;
	if (cltime < rm_scrape_next || (!footok && !handok)) return;
	tangent = e.rm_surfvel - e.rm_plane * (e.rm_plane * e.rm_surfvel);
	amount = bound(0, (vlen(tangent) - 270) / 1500, 1);
	if (!amount) return;
	e.rm_scrape_at = cltime + 1 / (3 + 14 * amount);
	if (cvar("cl_ragdoll_sparks") < 1) return;
	rm_scrape_next = cltime + 0.025;
	if (footok) RM_Fleck(e, boot, fw, left, tangent, amount);
	if (handok) RM_Fleck(e, palm, fw, left, tangent, amount);
};

// A single crown of spray per entry. Share the fixed debris pool and the
// spark batch, not its audio, lighting or user-configured spark lifetime.
void(vector point) RM_Splash =
{
	local float i, k, angle;
	for (i = 0; i < 12; i += 1)
	{
		k = rm_next;
		rm_next = (k + 1) % RM_POOL;
		rm_kind[k] = rm_socket_flash[k] = rm_hot[k] = 0;
		rm_droplet[k] = TRUE;
		angle = i * 0.523599;
		rm_pos[k] = point + [cos(angle), sin(angle), 0] * 5;
		rm_vel[k] = [cos(angle) * 40, sin(angle) * 40, 60 + (i % 3) * 19];
		rm_start[k] = cltime;
		rm_fade[k] = 0.24;
		rm_end[k] = cltime + 0.42;
		rm_until = max(rm_until, rm_end[k]);
	}
	if (cvar("hud_joke_debug") >= 2) print(sprintf("ragdoll: splash at %v\n", point));
};

void() RM_Draw =
{
	local float i, age, opacity, a, phase, gear, t, size;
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
	for (gear = 0; gear <= 3; gear += 1)
	for (i = 0; i < RM_POOL; i += 1)
	{
		if (rm_end[i] <= cltime || rm_kind[i] != gear) continue;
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
			size = 4.5;
			tint = '1 1 1';
			if (gear == 1)
			{
				size = 2.3 + (i % 5) * 0.65;
				if (i % 3 == 1) tint = '1 0.58 0.32';
				if (i % 3 == 2) tint = '0.38 0.84 1';
			}
			r = (right * cos(phase) + up * sin(phase)) * size;
			u = (up * cos(phase) - right * sin(phase)) * size;
			R_BeginPolygon(gear == 1 ? RM_GEAR : (gear == 2 ? RM_WIRE : RM_BOARD), DRAWFLAG_TWOSIDED);
			R_PolygonVertex(p-r+u, '0 0 0', tint, opacity);
			R_PolygonVertex(p+r+u, '1 0 0', tint, opacity);
			R_PolygonVertex(p+r-u, '1 1 0', tint, opacity);
			R_PolygonVertex(p-r-u, '0 1 0', tint, opacity);
		}
		else
		{
			if (rm_socket_flash[i] == 2 && age < 0.24)
			{
				a = 1 - age / 0.24;
				u = up * (5 + a * 7);
				r = right * (4 + a * 5);
				tint = '0.65 0.95 1';
				RM_SparkEdge(rm_pos[i], rm_pos[i] + u, right * 2.2, a);
				RM_SparkEdge(rm_pos[i], rm_pos[i] - u, right * 2.2, a);
				RM_SparkEdge(rm_pos[i], rm_pos[i] + r, up * 1.9, a);
				RM_SparkEdge(rm_pos[i], rm_pos[i] - r, up * 1.9, a);
				RM_Ribbon(rm_pos[i] - r, rm_pos[i] + r, up * 0.62, tint, a, a);
				RM_Ribbon(rm_pos[i] - u, rm_pos[i] + u, right * 0.62, tint, a, a);
			}
			u = '0 0 320' * age - v;
			r = crossproduct(u, d);
			if (r * r < 0.0001) continue;
			r = normalize(r) * (rm_droplet[i] ? 1.4 : (rm_socket_flash[i] ? 1.05 : 0.55));
			u = normalize(u) * (rm_droplet[i] ? 6 : (rm_socket_flash[i] ? 14 : 10));
			tint = rm_droplet[i] ? '0.45 0.82 1' : (i & 1 ? '0.1 0.9 1' : '1 0.75 0.2');
			a = opacity * opacity;
			if (rm_hot[i])
			{
				// Positive inherited velocity; draw the glowing tail behind it.
				u = -u;
				// White-hot centre, taper to amber at the tail. Additive world
				// geometry feeds the map's own exposure and bloom. No lights.
				R_BeginPolygon("", DRAWFLAG_ADD | DRAWFLAG_TWOSIDED);
				R_PolygonVertex(p - r * 3, '0 0 0', '1 0.52 0.10', a * 0.4);
				R_PolygonVertex(p + r * 3, '0 0 0', '1 0.52 0.10', a * 0.4);
				R_PolygonVertex(p + u * 1.6, '0 0 0', '1 0.22 0.02', 0);
				R_EndPolygon();
				RM_Ribbon(p, p + u, r * 1.9, '1 0.55 0.12', a, 0);
				RM_Ribbon(p - u * 0.14, p + u * 0.47, r * 1.55, '1 0.97 0.8', opacity, a);
				// Short cross flash at the point of contact. The streak alone
				// can be hidden behind the boot or viewed nearly end-on.
				if (age < 0.06)
				{
					RM_Ribbon(p - r * 6, p + r * 6, u * 0.065, '1 0.8 0.37', a, a);
					RM_Ribbon(p - u * 0.25, p + u * 0.25, r * 1.3, '1 0.94 0.66', a, a);
				}
				rm_drawn += 1;
				continue;
			}
			if (rm_socket_flash[i]) RM_SparkEdge(p, p + u, r * 1.65, a);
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
