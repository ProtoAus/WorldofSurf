// A few possible lines, NOT a feasibility proof. Read-only static world hull
// sweeps. No runstandardplayerphysics, touch callbacks or change to input_*.
#define ADV_GAP_TICKS 144
#define ADV_RADIUS 96
vector adv_face, adv_target, adv_box;
float adv_dt, adv_steps;

// Source air acceleration, with the wish direction perpendicular to current
// velocity on a full strafe. This samples three controls, not every key path.
vector(vector v, float side, float dt) Adv_AirStep =
{
	local float rate;
	if (!side) return v;
	rate = ln_mv_airaccel * ln_mv_maxspeed * dt;
	if (v_z > 0 && v_z <= PM_NONJUMP_VEL) rate = rate * 0.25;
	return v + normalize([-v_y, v_x, 0]) * (side * min(rate, ln_mv_aircap));
};

// -1 means not enough clearance to model this launch, 0 missed, 1 reached.
float(vector o, vector v, float side) Adv_Trial =
{
	local vector dest;
	local float i, half;
	half = ln_mv_gravity * adv_dt * 0.5;
	for (i = 0; i < adv_steps; i = i + 1)
	{
		v_z = v_z - half;
		v = Adv_AirStep(v, side, adv_dt);
		dest = o + v * adv_dt;
		tracebox(o, PM_HULL_MINS, adv_box, dest, LN_XMOVE, ln_probe);
		if (trace_startsolid || trace_allsolid) return -1;
		if (trace_fraction < 1)
		{
			if (!i) return -1;
			if (trace_plane_normal * adv_face < 0.97) return 0;
			return vlen(trace_endpos - adv_target) <= ADV_RADIUS;
		}
		o = dest;
		v_z = v_z - half;
	}
	return 0;
};

string(float y, float out, float r, float ref) Adv_Gap =
{
	local float k, j, i, dt, result, misses;
	local vector p, d, o, v;
	if (ln_lastleave[y] != ln_ei[out] || ln_mv_airaccel <= 0 || ln_mv_gravity < 1) return "";
	adv_dt = ln_tick[y];
	if (!(adv_dt >= 0.005 && adv_dt <= 0.03)) return "";
	if (fabs(adv_dt - ln_tick[r]) > 0.0001 || fabs(ln_mv_gravity - ln_g[r]) > 1) return "";
	for (k = ref + 1; k < r * LN_EVCAP + ln_evn[r]; k = k + 1)
		if (ln_ek[k] != LN_E_APEX && ln_ek[k] != LN_E_TROUGH) break;
	if (k >= r * LN_EVCAP + ln_evn[r]) return "";
	if (ln_ek[k] != LN_E_LAND || ln_es[k] != SEG_AIR * 4 + SEG_RAMP || ln_eb2[k] < 0) return "";
	if (!Adv_Span(r, ln_ei[ref], ln_ei[k])) return "";
	dt = ln_et[k] - ln_et[ref];
	adv_steps = ceil((dt + 0.18) / adv_dt);
	if (dt < 0.12 || adv_steps > ADV_GAP_TICKS || ln_ei[k] - ln_ei[ref] < 3) return "";
	// Scope: standing flights only. A boost, teleporter or stance change on
	// the reference is not reproducible with a free-air trace.
	if (ln_pose[LN_B(y) + ln_ei[out]] >= LN_POSE_DUCK) return "";
	j = LN_B(r) + ln_ei[k];
	for (i = LN_B(r) + ln_ei[ref]; i <= j; i = i + 1)
	{
		if (ln_pose[i] >= LN_POSE_DUCK || ln_coach[i] < 0) return "";
		if (i > LN_B(r) + ln_ei[ref] + 1 && i < j)
		if (fabs(ln_vz[i] - ln_vz[i - 1] + ln_mv_gravity * (ln_t[i] - ln_t[i - 1])) > 4) return "";
	}
	// Find the actual target face in the currently mounted world. Never use
	// the last trace from another HUD element, or a thin ray through clip.
	adv_box = PM_HULL_MAXS;
	if (!ln_probe)
	{
		ln_probe = spawn();
		ln_probe.hitcontentsmaski = CONTENTBITS_BOXSOLID;
	}
	p = ln_pos[j - 1];
	d = p - ln_pos[j - 2];
	if (vlen(d) < 1 || vlen(d) > 160) return "";
	tracebox(p, PM_HULL_MINS, adv_box, p + 2 * d, LN_XMOVE, ln_probe);
	if (trace_startsolid || trace_allsolid || trace_fraction >= 1) return "";
	if (trace_plane_normal_z < 0.1 || trace_plane_normal_z >= PM_STANDABLE) return "";
	adv_face = trace_plane_normal;
	adv_target = ln_ep[k];
	if (vlen(trace_endpos - adv_target) > 64) return "";
	o = ln_ep[out];
	v = ln_lastvel[y];
	misses = 0;
	for (i = 0; i < 3; i = i + 1)
	{
		result = Adv_Trial(o, v, (i == 2) ? -1 : i);
		if (result > 0)
		{
			if (i == 0) return "Gap model: coast reaches board";
			if (i == 1) return "Gap model: left arc reaches board";
			return "Gap model: right arc reaches board";
		}
		if (result == 0) misses = misses + 1;
	}
	if (misses == 3) return "Gap model: 3 paths miss this board";
	return "";
};
