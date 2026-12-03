// Scoreboard cinematic. Consume the replay's actual samples, not the smoothed
// run line: its chords can cross a gap, cut a corner, or bridge a teleport.
#define RUNPAINT_STEP 0.010
#define RUNPAINT_LOOK 64
#define RUNPAINT_LEAD 16
#define RUNPAINT_HOLD 3

typedef struct {
	vector hit;
	vector normal;
	vector vel;
	float time;
} RunPaintDot;

RunPaintDot runpaint_q[RUNPAINT_LOOK];
float runpaint_head, runpaint_count, runpaint_row, runpaint_fail, runpaint_eof;
float runpaint_credit, runpaint_age, runpaint_hold, runpaint_placed, runpaint_havecam;
float runpaint_size, runpaint_alpha, runpaint_random, runpaint_start, runpaint_end;
float runpaint_stamp, runpaint_yaw, runpaint_aimyaw, runpaint_eyeok;
vector runpaint_rgb, runpaint_hit, runpaint_normal, runpaint_goal, runpaint_focus, runpaint_eye, runpaint_camnormal;
entity runpaint_probe;

void() RunPaint_Begin =
{
	Paint_Init();
	if (!runpaint_probe)
	{
		runpaint_probe = spawn();
		runpaint_probe.hitcontentsmaski = CONTENTBITS_BOXSOLID;
	}
	runpaint_start = rec_wt_wincut ? rec_wt_wint0 : rec_wt_t0;
	runpaint_end = rec_wt_vt1;
	runpaint_row = Watch_RecLine(runpaint_start);
	runpaint_head = runpaint_count = runpaint_fail = runpaint_eof = FALSE;
	runpaint_age = runpaint_hold = runpaint_placed = runpaint_havecam = 0;
	runpaint_credit = RUNPAINT_STEP;
	runpaint_aimyaw = runpaint_eyeok = 0;
	runpaint_random = !strcmp(cvar_string("paint_color"), "random");
	runpaint_rgb = Paint_RGB();
	runpaint_size = Paint_Size();
	runpaint_alpha = bound(0.05, cvar("paint_alpha"), 1);
	runpaint_on = TRUE;
	print("add paint: painting demo contacts (Esc to exit)\n");
};

// The box support point is at the downhill corner on a ramp and the upper
// corner on an inverted ramp. If a component is zero the whole edge contacts;
// pick its midpoint. Project out from the collision hull and back onto the
// *visible* face, since Source player clip can sit above a displacement.
float(vector o, vector hi, vector n, float slot) RunPaint_Surface =
{
	local vector p, lo;
	lo = PM_HULL_MINS;
	p = o + [(n_x > 0.001) ? lo_x : ((n_x < -0.001) ? hi_x : 0),
	         (n_y > 0.001) ? lo_y : ((n_y < -0.001) ? hi_y : 0),
	         (n_z > 0) ? 0 : hi_z];
	traceline(p + n * 4, p - n * 36, MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction >= 1 || trace_ent != world) return FALSE;
	if (n * trace_plane_normal < 0.84) return FALSE;
	runpaint_q[slot].hit = trace_endpos;
	runpaint_q[slot].normal = trace_plane_normal;
	return TRUE;
};

float(vector org, vector hi, vector n, float slot) RunPaint_Contact =
{
	local vector p, hitn;
	tracebox(org + n * 1, PM_HULL_MINS, hi, org - n * 8, LN_XMOVE, runpaint_probe);
	if (trace_startsolid || trace_fraction >= 1) return FALSE;
	p = trace_endpos;
	hitn = trace_plane_normal;
	if (fabs(hitn_z) < 0.1 || fabs(hitn_z) > PM_STANDABLE) return FALSE;
	// With a recorded plane a neighboring wall/crease isn't the contact.
	if (fabs(n_z) < 0.95 && n * hitn < 0.84) return FALSE;
	return RunPaint_Surface(p, hi, hitn, slot);
};

void() RunPaint_Fill =
{
	local float i, cols, tick, flags, slot, work, moved;
	local vector org, hi, n, vel;
	local string line;

	for (work = 0; work < 256 && runpaint_count < RUNPAINT_LOOK && !runpaint_eof; work = work + 1)
	{
		i = runpaint_row;
		if (i >= rec_wt_recn) { runpaint_eof = TRUE; break; }
		runpaint_row = i + 1;
		line = bufstr_get(rec_wt_rec, i);
		if (!Watch_IsSample(line)) continue;
		cols = tokenize(line);
		if (cols <= WT_C_FLAGS) continue;
		tick = stof(argv(WT_C_T));
		if (tick < runpaint_start) continue;
		if (tick > runpaint_end) { runpaint_eof = TRUE; break; }
		while (runpaint_fail < rec_wt_ftn && tick >= rec_wt_ft1[runpaint_fail])
			runpaint_fail = runpaint_fail + 1;
		if (runpaint_fail < rec_wt_ftn)
		if (tick >= rec_wt_ft0[runpaint_fail]) continue;
		flags = Watch_Flags(i);
		org = [stof(argv(WT_C_ORG)), stof(argv(WT_C_ORG + 1)), stof(argv(WT_C_ORG + 2))];
		hi = (flags & WT_F_DUCKED) ? PM_DUCK_MAXS : PM_HULL_MAXS;
		vel = [stof(argv(WT_C_VEL)), stof(argv(WT_C_VEL + 1)), stof(argv(WT_C_VEL + 2))];
		slot = (runpaint_head + runpaint_count) % RUNPAINT_LOOK;
		if (!rec_wt_foreign && rec_wt_v4 && cols >= WT_C_V4N)
		{
			if (!(flags & WT_F_RAMP)) continue;
			n = [stof(argv(WT_C_NORM)), stof(argv(WT_C_NORM + 1)), stof(argv(WT_C_NORM + 2))];
			if (fabs(n_z) < 0.1 || fabs(n_z) > PM_STANDABLE) continue;
			if (!RunPaint_Contact(org, hi, normalize(n), slot)) continue;
		}
		else
		{
			// Old/imported demos: only paint when the local hull and a rendered
			// slope agree. No attempt to turn this into recorded physics evidence.
			if (flags & WT_F_ONGROUND) continue;
			moved = vlen(vel);
			if (moved < 60) continue;
			if (!RunPaint_Contact(org, hi, '0 0 1', slot))
			if (!RunPaint_Contact(org, hi, '0 0 -1', slot)) continue;
			if (!(flags & WT_F_RAMPI))
			if (fabs(vel * runpaint_q[slot].normal) > max(48, moved * 0.12)) continue;
		}
		runpaint_q[slot].time = tick;
		runpaint_q[slot].vel = vel;
		runpaint_count = runpaint_count + 1;
	}
};

// Decide on the incoming *contact*, not from a position on the line between
// them. A big gap through empty space isn't a camera move worth showing.
string(vector hit, vector normal, float tick, float next) RunPaint_Edit =
{
	local float dist, gap, turn;
	local vector n, a;
	dist = vlen(runpaint_q[next].hit - hit);
	gap = (runpaint_q[next].time - tick) / rec_wt_tickrate;
	n = runpaint_q[next].normal;
	turn = normal * n;
	if (dist > 800 || (dist > 170 && gap > 0.65)) return "gap";
	if (dist > 28 && turn < -0.25) return "opposite face";
	if (dist > 72 && turn < 0.8)
	{
		a = runpaint_q[next].hit + n * 28;
		traceline(hit + normal * 28, a, MOVE_NOMONSTERS, world);
		if (trace_fraction < 1) return "hidden ramp";
	}
	return "";
};

vector(float i) RunPaint_LookAhead =
{
	local vector a, lead;
	local float prev, next, j, count;
	a = runpaint_q[i].hit + runpaint_q[i].normal * 24;
	lead = a;
	prev = i;
	count = min(runpaint_count, RUNPAINT_LEAD + 1);
	for (j = 1; j < count; j = j + 1)
	{
		next = (i + j) % RUNPAINT_LOOK;
		if (strcmp(RunPaint_Edit(runpaint_q[prev].hit, runpaint_q[prev].normal, runpaint_q[prev].time, next), "")) break;
		if (vlen(runpaint_q[next].hit - runpaint_q[i].hit) > 245) break;
		lead = runpaint_q[next].hit + runpaint_q[next].normal * 24;
		prev = next;
	}
	traceline(a, lead, MOVE_NOMONSTERS, world);
	if (trace_startsolid) return a;
	if (trace_fraction < 1) lead = a + (trace_endpos - a) * 0.85;
	return lead;
};

void(float dt) RunPaint_Frame =
{
	local float i, h, n, jump;
	local vector hit, norm, v, a, lead;
	local string cut;

	if (!runpaint_on || dt <= 0) return;
	runpaint_age = runpaint_age + dt;
	if (runpaint_eof && !runpaint_count)
	{
		if (!runpaint_placed || runpaint_hold >= RUNPAINT_HOLD)
		{
			if (!runpaint_placed) print("add paint: no paintable ramp contacts on this map\n");
			else print(sprintf("add paint: placed %g dots\n", runpaint_placed));
			Watch_Stop();
			return;
		}
		runpaint_hold = runpaint_hold + dt;
		return;
	}
	RunPaint_Fill();
	runpaint_credit = min(0.08, runpaint_credit + dt);
	for (n = 0; n < 8 && runpaint_count && runpaint_credit >= RUNPAINT_STEP; n = n + 1)
	{
		i = runpaint_head;
		hit = runpaint_q[i].hit;
		norm = runpaint_q[i].normal;
		v = runpaint_q[i].vel;
		a = hit + norm * 24;
		cut = "opening";
		if (runpaint_havecam) cut = RunPaint_Edit(runpaint_hit, runpaint_normal, runpaint_stamp, i);
		// Don't reveal the next ramp on a frame that still belongs to this shot.
		jump = strcmp(cut, "");
		if (jump && n) break;
		if (jump || vlen(a - runpaint_goal) > 150)
		{
			lead = RunPaint_LookAhead(i);
			runpaint_goal = a + (lead - a) * 0.65;
			if (vlen([v_x, v_y, 0]) >= 40) runpaint_aimyaw = vectoyaw(v);
			if (jump)
			{
				runpaint_focus = runpaint_goal;
				runpaint_camnormal = norm;
				runpaint_yaw = runpaint_aimyaw;
				runpaint_eyeok = FALSE;
				PVS_Forget();
				dprint(sprintf("add paint: shot cut (%s) before dot %g\n", cut, runpaint_placed + 1));
			}
			else dprint(sprintf("add paint: shot move before dot %g\n", runpaint_placed + 1));
		}
		runpaint_havecam = TRUE;
		runpaint_hit = hit;
		runpaint_normal = norm;
		runpaint_stamp = runpaint_q[i].time;
		runpaint_head = (i + 1) % RUNPAINT_LOOK;
		runpaint_count = runpaint_count - 1;
		runpaint_credit = runpaint_credit - RUNPAINT_STEP;

		if (pt_n >= PAINT_CAP) Paint_DropOldest();
		if (!pt_made) Paint_Shader();
		if (runpaint_random) runpaint_rgb = Paint_RGB();
		h = Paint_Place(hit, norm, world, runpaint_rgb, runpaint_size, runpaint_alpha);
		if (h < 0) continue;
		Paint_Push(h, hit, norm, runpaint_rgb, runpaint_size, runpaint_alpha, 0);
		runpaint_placed = runpaint_placed + 1;
	}
};

// Shared with Jargon's TAS Overview: elevated, behind the approach, slowly orbiting.
vector(vector pivot, float yaw, float back, float lift) Overview_ApproachEye =
{
	makevectors([0, yaw, 0]);
	return pivot - v_forward * back + [0, 0, lift];
};

// The TAS Overview's raised, approach-side shot and slow sway, composed around
// the painted face. Pull it inside the room instead of cutting through the
// ramp with a long near plane. For headsurf use the visible underside.
void(float dt) RunPaint_Camera =
{
	local vector anchor, target, cam, best, angles;
	local float i, yaw, d, span, bestspan, side, turn, blocked;

	if (!runpaint_havecam) return;
	yaw = runpaint_aimyaw - runpaint_yaw;
	yaw = yaw - 360 * floor((yaw + 180) / 360);
	runpaint_yaw = runpaint_yaw + yaw * min(1, dt * 2.4);
	runpaint_focus = runpaint_focus + (runpaint_goal - runpaint_focus) * min(1, dt * 6);
	runpaint_camnormal = normalize(runpaint_camnormal + (runpaint_normal - runpaint_camnormal) * min(1, dt * 5));
	anchor = runpaint_hit + runpaint_normal * 24;
	target = runpaint_focus;
	traceline(anchor, target, MOVE_NOMONSTERS, world);
	if (trace_fraction < 1) target = trace_endpos * 0.9 + anchor * 0.1;
	yaw = runpaint_yaw + 12 * sin(runpaint_age * 0.65);
	side = runpaint_normal_z < 0 ? -1 : 1;
	d = bound(385, 325 + vlen(anchor - target) * 0.55, 680);
	bestspan = 0;
	best = anchor;
	for (i = 0; i < 3; i = i + 1)
	{
		turn = (i == 0) ? 0 : ((i == 1) ? 46 : -46);
		cam = Overview_ApproachEye(target + runpaint_camnormal * 150, yaw + turn, d, side * d * 0.72);
		traceline(anchor, cam, MOVE_NOMONSTERS, world);
		span = trace_fraction;
		if (trace_startsolid) span = 0;
		if (span > bestspan + 0.01)
		{
			best = anchor + (cam - anchor) * (span < 1 ? span * 0.92 : 1);
			bestspan = span;
		}
		if (!i && span > 0.63) break; // prefer behind unless it's boxed in
	}
	if (!bestspan) return;
	cam = best;
	if (runpaint_eyeok)
	{
		cam = runpaint_eye + (best - runpaint_eye) * min(1, dt * 7);
		// Check both the dolly's path and the composition. If the corner
		// hides the new paint from our old eye, cut instead of crossing it.
		traceline(runpaint_eye, cam, MOVE_NOMONSTERS, world);
		blocked = (trace_startsolid || trace_fraction < 1);
		if (!blocked)
		{
			traceline(anchor, cam, MOVE_NOMONSTERS, world);
			blocked = (trace_startsolid || trace_fraction < 1 || pointcontents(cam) == CONTENT_SKY);
		}
		if (blocked)
		{
			traceline(anchor, runpaint_eye, MOVE_NOMONSTERS, world);
			if (!trace_startsolid && trace_fraction == 1) cam = runpaint_eye;
			else
			{
				cam = best;
				PVS_Forget();
				dprint(sprintf("add paint: shot cut (occluded view) at dot %g\n", runpaint_placed));
			}
		}
	}
	runpaint_eye = cam;
	runpaint_eyeok = TRUE;
	// Aim primarily at the smoothed center, but keep the brush in frame.
	angles = vectoangles((target * 0.68 + anchor * 0.32) - cam);
	setproperty(VF_ORIGIN, cam);
	setproperty(VF_ANGLES, [-angles_x, angles_y, 0]);
	PVS_Publish(cam);
};
