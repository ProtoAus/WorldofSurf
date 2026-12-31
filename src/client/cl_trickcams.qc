// P2804 (Lex, 27 Dec: cameras on the triggers you need to hit): the TAB overview's pictures of the next steps.
// Each camera faces its trigger's largest face from the side you come from, and swings 30 degrees about it and back.
// A spot is searched once per step, a try or a few a frame: the whole swing must be clear of walls, and the face in
// sight from it. One small picture a frame (120 a second at most) is drawn into its step's own target
// after the main view, as Battle_Inset; the board pastes what the targets hold. hud_trick_cams 0 turns it off.
#define TRC_MAX 6
#define TRC_SWING 15
#define TRC_PERIOD 11
#define TRC_TRIES 30
#define TRC_PLACED 99
#define TRC_FOVX 66
#define TRC_FOVY 40.1
#define TRC_TANX 0.65           // the tangents of the halves
#define TRC_TANY 0.365
float trc_route, trc_try[TRUI_STEPS], trc_score[TRUI_STEPS];
float trc_yaw[TRUI_STEPS], trc_pitch[TRUI_STEPS], trc_dist[TRUI_STEPS];
vector trc_aim[TRUI_STEPS];
float trc_first, trc_n, trc_shown, trc_next, trc_turn, trc_skip;
vector trc_size;
var float trc_gen = -1;
float trc_warm;
var float trc_work = -1;
float trc_has[TRC_MAX], trc_at[TRC_MAX];        // the step a target holds, plus 1, and since when
vector trc_wlo, trc_whi, trc_wfrom, trc_wpt[5];
float trc_wyaw, trc_wflat, trc_wmove, trc_wout;
.entity trc_chain;

float() TrCams_Route = { return trui_state && trui_routeid == trui_route && trui_rn == trui_total && trui_rn >= 2; };

float() TrCams_Can =
{
	if (!cvar("hud_trick_cams")) return FALSE;
	return Milk_Supported() || checkextension("FTESURF_RENDERTARGETS_3D");
};

// The step the first camera shows: the next one, moved by the wheel. A finished trick starts over.
float(float n) TrCams_First =
{
	local float i;
	i = trui_done;
	if (i >= trui_rn) i = 1;
	trc_skip = bound(-i, trc_skip, max(-i, trui_rn - n - i));
	return bound(0, i + trc_skip, max(0, trui_rn - n));
};

// A step's search: its box, the face to look at, a clear point off that face and five points that should be seen.
void(float i) TrCams_Begin =
{
	local float slot, k, j, n, w, best, most;
	local float area[TRG_FACES];
	local float *g;
	local float *f;
	local vector shift, a, c, nrm, from, flat, size;
	trc_work = i; g = trg_geo[0];
	from = trui_rcentre[i ? i - 1 : 1] - trui_rcentre[i];
	from_z = 0;
	from = vlen(from) > 1 ? normalize(from) : '1 0 0';
	slot = TrickGuide_Geo(trui_rmodel[i]);
	nrm = '0 0 1'; best = -1;
	if (slot < 0) { trc_wlo = trui_rcentre[i] - '96 96 64'; trc_whi = trui_rcentre[i] + '96 96 64'; shift = '0 0 0'; }
	else
	{
		g = trg_geo[slot]; shift = TrickGuide_RouteShift(slot, i);
		trc_wlo = trg_lo[slot] + shift; trc_whi = trg_hi[slot] + shift;
		for (k = 0; k < trg_nf[slot]; ++k)
		{
			f = &g[k * 5]; n = f[1]; w = 0;
			a = TrickGuide_Point(g, f[0]);
			for (j = 1; j < n - 1; ++j) w += vlen(crossproduct(TrickGuide_Point(g, f[0] + j) - a, TrickGuide_Point(g, f[0] + j + 1) - a));
			area[k] = w;
		}
		most = 0;
		for (k = 0; k < trg_nf[slot]; ++k)
		{
			f = &g[k * 5]; a = [f[2], f[3], f[4]]; w = 0;
			for (j = 0; j < trg_nf[slot]; ++j) if (a_x * g[j*5+2] + a_y * g[j*5+3] + a_z * g[j*5+4] > 0.9) w += area[j];
			if (a_z < -0.3) w *= 0.05;              // nobody lands on an underside
			w *= 1 + 0.4 * (a * from) + 0.0001 * area[k] / max(1, w);
			if (w > most) { most = w; best = k; nrm = a; }
		}
	}
	size = trc_whi - trc_wlo;
	trc_aim[i] = (trc_wlo + trc_whi) * 0.5;
	c = trc_aim[i];
	flat = [nrm_x, nrm_y, 0];
	trc_wflat = vlen(flat) < 0.35;
	if (trc_wflat)
	{	// A pad is seen as you arrive; a long strip from its side, the nearer to you.
		flat = from;
		if (size_x > size_y * 3) flat = [0, from_y < 0 ? -1 : 1, 0];
		else if (size_y > size_x * 3) flat = [from_x < 0 ? -1 : 1, 0, 0];
	}
	trc_wyaw = vectoyaw(-flat);
	if (best >= 0)
	{
		f = &g[best * 5]; n = f[1]; c = '0 0 0';
		for (j = 0; j < n; ++j) c += TrickGuide_Point(g, f[0] + j);
		c = c * (1 / n) + shift;
		for (j = 0; j < 4; ++j) trc_wpt[j] = c + (TrickGuide_Point(g, f[0] + floor(j * n / 4)) + shift - c) * 0.8 + nrm * 6;
	}
	else for (j = 0; j < 4; ++j) trc_wpt[j] = c + [j & 1 ? 60 : -60, j & 2 ? 60 : -60, 40];
	if (max(size_x, size_y) > 6000)
	{	// A zone the size of the map: the part of it nearest to where you come from.
		a = trui_rcentre[i ? i - 1 : 1]; c = trc_aim[i];
		if (size_x > 6000) { c_x = bound(trc_wlo_x + 1500, a_x, trc_whi_x - 1500); trc_wlo_x = c_x - 1500; trc_whi_x = c_x + 1500; }
		if (size_y > 6000) { c_y = bound(trc_wlo_y + 1500, a_y, trc_whi_y - 1500); trc_wlo_y = c_y - 1500; trc_whi_y = c_y + 1500; }
		trc_aim[i] = c;
		c_z = trc_whi_z;
		nrm = '0 0 1'; trc_wflat = TRUE;
		for (j = 0; j < 4; ++j) trc_wpt[j] = c + [j & 1 ? 600 : -600, j & 2 ? 600 : -600, 6];
	}
	trc_wpt[4] = c + nrm * 6;
	// A free place to search from. A client trace also stops at brushes players pass through (a func_brush that is
	// never solid, a teleporter's screen): where one holds the trigger, the map alone is asked.
	trc_wout = FALSE;
	for (k = 0; k < 8; ++k)
	{
		trc_wmove = k < 4 ? MOVE_NOMONSTERS : MOVE_NOMONSTERS | MOVE_MISSILE;       // both: the world alone
		j = k % 4;
		trc_wfrom = j == 0 ? c + nrm * 24 : (j == 1 ? c + nrm * 60 : (j == 2 ? trc_aim[i] + '0 0 40' : trc_aim[i]));
		tracebox(trc_wfrom, '-10 -10 -10', '10 10 10', trc_wfrom + '0 0 1', trc_wmove, world);
		if (!trace_startsolid) break;
	}
	if (k >= 8) trc_wout = TRUE;            // inside a prop: looked for from outside
	trc_score[i] = -99; trc_try[i] = 0;
};

// How far back the whole box fits, with some of the map round it. v_forward is the view.
float(vector aim) TrCams_Fit =
{
	local float k, d;
	local vector c;
	d = 0;
	for (k = 0; k < 8; ++k)
	{
		c = [(k & 1) ? trc_whi_x : trc_wlo_x, (k & 2) ? trc_whi_y : trc_wlo_y, (k & 4) ? trc_whi_z : trc_wlo_z] - aim;
		d = max(d, fabs(c * v_right) / TRC_TANX - c * v_forward, fabs(c * v_up) / TRC_TANY - c * v_forward);
	}
	return bound(720, d * 1.25, 6000);
};

// From `dist` back, the points of the face the three ends of the swing see, of 15. A search from outside takes a sight
// line that ends within 90 u of its point: what stands there is the prop that holds the trigger.
float(float i, float el, float yw, float dist) TrCams_Seen =
{
	local float s, k, seen, len;
	local vector cam;
	seen = 0;
	for (s = -1; s <= 1; ++s)
	{
		makevectors([el, yw + s * TRC_SWING, 0]);
		cam = trc_aim[i] - v_forward * dist;
		if (cam_x > trc_wlo_x && cam_x < trc_whi_x && cam_y > trc_wlo_y && cam_y < trc_whi_y && cam_z > trc_wlo_z && cam_z < trc_whi_z) return -99;
		for (k = 0; k < 5; ++k)
		{
			traceline(cam, trc_wpt[k], trc_wmove, world);
			if (trace_startsolid) { if (trc_wout) return -99; continue; }
			len = vlen(trc_wpt[k] - cam);
			if ((1 - trace_fraction) * len < (trc_wout ? 90 : 8)) ++seen;
		}
	}
	return seen;
};

// One viewpoint: how much of the swing is free and how much of the face it sees. Room counts as much as the angle: a
// pad in a tube is seen along it, not from a step off its floor.
void(float i) TrCams_Try =
{
	local float t, off, el, yw, want, dist, s, k, score, best;
	t = trc_try[i];
	off = ceil((t % 10) * 0.5) * 30;
	if (off > 90) off = off == 120 ? 135 : 180;
	if (t % 2) off = -off;
	k = floor(t / 10);
	if (trc_wflat) el = k == 0 ? 34 : (k == 1 ? 55 : 18);
	else el = k == 0 ? 17 : (k == 1 ? 36 : 4);
	yw = trc_wyaw + off;
	makevectors([el, yw, 0]);
	want = dist = TrCams_Fit(trc_aim[i]);
	best = -50;
	if (trc_wout)
	{
		for (s = 1; s > 0.3; s -= 0.3)
		{
			score = TrCams_Seen(i, el, yw, want * s) / 7.5 + 2 * min(1, s * 1.15);
			if (score > best) { best = score; dist = want * s; }
		}
	}
	else
	{
		for (s = -1; s <= 1; ++s)
		{
			makevectors([el, yw + s * TRC_SWING, 0]);
			tracebox(trc_wfrom, '-10 -10 -10', '10 10 10', trc_aim[i] - v_forward * want, trc_wmove, world);
			dist = min(dist, trace_startsolid ? 0 : want * trace_fraction - 12);
		}
		if (dist > 60) best = TrCams_Seen(i, el, yw, dist) / 7.5 + 2 * min(1, dist / want * 1.15);
	}
	score = best - fabs(off) / 300 - k * 0.08;
	if (score > trc_score[i])
	{
		trc_score[i] = score; trc_yaw[i] = yw; trc_pitch[i] = el; trc_dist[i] = max(60, dist);
	}
	trc_try[i] = t + 1;
	if (trc_score[i] < 3.85 && t + 1 < TRC_TRIES && (t != 9 || trc_score[i] < 3.4)) return;
	if (trc_score[i] < 2.4) if (!trc_wout)
	{	// nothing good: once more from outside, past what is solid for prediction only
		trc_wout = TRUE; trc_wmove = MOVE_NOMONSTERS | MOVE_MISSILE;
		trc_try[i] = 0; trc_score[i] -= 0.3;
		return;
	}
	trc_try[i] = TRC_PLACED; trc_work = -1;
};

// Every frame a trick is picked: the shown steps' search first, then the rest of the route in its order.
void() TrCams_Plan =
{
	local float i, k, left;
	if (!TrCams_Route()) return;
	if (trc_route != trui_routeid)
	{
		trc_route = trui_routeid; trc_work = -1; trc_skip = 0;
		for (i = 0; i < TRUI_STEPS; ++i) trc_try[i] = 0;
		for (i = 0; i < TRC_MAX; ++i) trc_has[i] = 0;
	}
	left = cltime < trc_shown + 0.2 ? 5 : 1; i = 0;
	while (left > 0)
	{
		if (trc_work < 0)
		{
			for (k = 0; k < trui_rn; ++k)
			{
				i = (min(trui_done, trui_rn - 1) + min(0, trc_skip) + k + trui_rn) % trui_rn;
				if (trc_try[i] != TRC_PLACED) break;
			}
			if (k >= trui_rn) return;
			TrCams_Begin(i);
		}
		TrCams_Try(trc_work);
		--left;
	}
};

#pragma warning disable F333        // VF_RT_COVERAGE is not in fteqcc's table (cl_hudcache.qc)
// One picture into target `rt`: the map, its moving pieces and step i's trigger. i -1: the warm-up's, a box in view.
void(string rt, vector rs, vector fv, vector eye, vector aim, float i) TrCams_Scene =
{
	local vector vmin, vsz, fov, org, ang, col, shift;
	local float mind, maxd, persp, dw, dc, ds, slot, pulse;
	local entity e, held;
	vmin = getproperty(VF_MIN); vsz = getproperty(VF_SIZE); fov = getproperty(VF_FOV);
	org = getproperty(VF_ORIGIN); ang = getproperty(VF_ANGLES);
	mind = getproperty(VF_MINDIST); maxd = getproperty(VF_MAXDIST); persp = getproperty(VF_PERSPECTIVE);
	dw = getproperty(VF_DRAWWORLD); dc = getproperty(VF_DRAWCROSSHAIR); ds = getproperty(VF_DRAWENGINESBAR);
	setproperty(VF_RT_COVERAGE, 0);
	setproperty(VF_RT_DESTCOLOUR, rt, 1, rs);
	clearscene();
	setproperty(VF_MIN, '0 0 0');
	setproperty(VF_SIZE, rs);
	setproperty(VF_FOV, fv);
	setproperty(VF_ORIGIN, eye);
	setproperty(VF_ANGLES, aim);
	setproperty(VF_DRAWWORLD, 1);
	setproperty(VF_DRAWCROSSHAIR, 0);
	setproperty(VF_DRAWENGINESBAR, 0);
	// The map's moving pieces, without the players: a body's predraw is the main view's.
	held = world;
	for (e = world; (e = findfloat(e, drawmask, MASK_ENGINE)); )
		if (e.predraw == Body_Predraw) { e.trc_chain = held; held = e; }
	for (e = held; e; e = e.trc_chain) e.drawmask = 0;
	addentities(MASK_ENGINE);
	for (e = held; e; e = e.trc_chain) e.drawmask = MASK_ENGINE;
	col = i == trui_done ? TRG_GOAL : TRG_LATER;
	pulse = 0.5 + 0.5 * sin(cltime * 2.41661);
	slot = i >= 0 ? TrickGuide_Geo(trui_rmodel[i]) : -1;
	shift = slot >= 0 ? TrickGuide_RouteShift(slot, i) : '0 0 0';
	makevectors(aim);
	trg_eye = eye;
	trg_thick = 2;
	for (trg_through = 1; trg_through >= 0; --trg_through)
	{
		trg_open = FALSE;
		if (slot >= 0)
		{
			TrickGuide_Pass();
			TrickGuide_Shape(slot, shift, col, trg_through ? 0.4 : 0.95, trg_through ? 0.05 : 0.14 + 0.07 * pulse);
		}
		else if (i < 0) TrickGuide_Box(eye + v_forward * 200, '9 9 9', col, 0.5, 0.2);
		else if (i == trui_done) TrickGuide_Box(trui_goal, trui_half, col, trg_through ? 0.4 : 0.95, 0.14);
	}
	trg_open = trg_through = FALSE;
	trg_thick = 1;
	renderscene();
	setproperty(VF_RT_COVERAGE, 0);
	setproperty(VF_MIN, vmin); setproperty(VF_SIZE, vsz); setproperty(VF_FOV, fov);
	setproperty(VF_ORIGIN, org); setproperty(VF_ANGLES, ang);
	setproperty(VF_MINDIST, mind); setproperty(VF_MAXDIST, maxd); setproperty(VF_PERSPECTIVE, persp);
	setproperty(VF_DRAWWORLD, dw); setproperty(VF_DRAWCROSSHAIR, dc); setproperty(VF_DRAWENGINESBAR, ds);
	setproperty(VF_RT_DESTCOLOUR, "");
};

// Once a map and renderer, as it loads: a target's first use of each material took 0.9 s on Vulkan, on the first TAB.
// From above the map, looking down, nothing is hidden (Battle_WarmInset).
void() TrCams_Warm =
{
	local float t;
	if (trc_warm == inv_gen + 1) return;
	trc_warm = inv_gen + 1;
	t = gettime(2);
	TrCams_Scene("trc/warm", '64 64', '90 90', [(world.mins_x + world.maxs_x) * 0.5, (world.mins_y + world.maxs_y) * 0.5,
		world.maxs_z + max(world.maxs_x - world.mins_x, world.maxs_y - world.mins_y) * 0.6], '89 0 0', -1);
	if (cvar("developer")) print(sprintf("trick cameras: warm-up took %.1f ms\n", (gettime(2) - t) * 1000));
};

void() TrCams_Frame =
{
	local vector ps, vs, rs, aim;
	local float i, j;
	if (!TrickUI_Live() || !TrCams_Can()) return;
	// As Battle_Inset: never inside a screenshot's or a demo capture's own target.
	if (getproperty(VF_RT_COVERAGE) < 0) return;
	if (isdemo()) if (cvar("capturedemowidth")) if (cvar("capturedemoheight")) return;
	TrCams_Warm();
	if (!trui_state) return;
	TrCams_Plan();
	if (!trc_n || cltime > trc_shown + 0.2 || !TrCams_Route()) return;
	if (cltime < trc_next && cltime > trc_next - 1) return;
	trc_next = cltime + (frametime > 0.022 ? frametime * 1.5 : 1 / 120) - 0.002;   // under 45 fps every other frame
	i = 0;
	for (j = 0; j < trc_n; ++j)
	{
		trc_turn = (trc_turn + 1) % trc_n;
		i = trc_first + trc_turn;
		if (i < trui_rn) if (trc_try[i] == TRC_PLACED) break;
	}
	if (j >= trc_n) return;
	ps = getproperty(VF_SCREENPSIZE); vs = getproperty(VF_SCREENVSIZE);
	rs = trc_size;
	if (vs_x > 0) if (vs_y > 0) rs = [ceil(rs_x * ps_x / vs_x), ceil(rs_y * ps_y / vs_y)];
	rs = [min(2048, rs_x * 2), min(2048, rs_y * 2)];        // drawn twice as big and shrunk: a target takes no MSAA
	aim = [trc_pitch[i], trc_yaw[i] + TRC_SWING * sin(cltime * 6.28319 / TRC_PERIOD), 0];
	makevectors(aim);
	TrCams_Scene(sprintf("trc/cam%g", i % TRC_MAX), rs, [TRC_FOVX, TRC_FOVY], trc_aim[i] - v_forward * trc_dist[i], aim, i);
	if (trc_has[i % TRC_MAX] != i + 1) { trc_has[i % TRC_MAX] = i + 1; trc_at[i % TRC_MAX] = cltime; }
};
#pragma warning enable F333

// The grid beside a board `bw` wide in `room` x `h`: columns, rows and one picture's size. The largest pictures win.
float trc_cols, trc_rows;
float(float room, float h) TrCams_Grid =
{
	local float c, r, w, best, a, n;
	trc_n = 0;
	if (!TrCams_Route() || !TrCams_Can()) return FALSE;
	best = 0;
	for (c = 1; c <= 2; ++c)
	for (r = 1; r <= 3; ++r)
	{
		if (c * r > min(TRC_MAX, trui_rn)) continue;
		w = floor(min((room - uk_gap * (c - 1)) / c, (h - uk_gap * (r - 1)) / r * 16 / 9));
		if (w < uk_t * 14) continue;
		n = c * r;
		a = w * pow(n, 0.7);            // four pictures before one that fills the room
		if (a > best) { best = a; trc_cols = c; trc_rows = r; trc_size = [w, floor(w * 9 / 16)]; trc_n = n; }
	}
	if (!trc_n) return FALSE;
	trc_first = TrCams_First(trc_n);
	return TRUE;
};

void(vector p) TrCams_Draw =
{
	local float k, i, s, a, bar, x;
	local vector at, col;
	local string mat, nm;
	trc_shown = cltime;
	if (trc_gen != inv_gen)
	{	// a renderer restart took the targets and the materials with it
		trc_gen = inv_gen;
		for (k = 0; k < TRC_MAX; ++k)
		{
			trc_has[k] = 0;
			shaderforname(Inv_N(sprintf("ftesurf/trcam%g", k)), sprintf("{\nprogram default2d\n{\nmap $rt:trc/cam%g\nrgbgen vertex\nalphagen vertex\n}\n}\n", k));
		}
	}
	bar = floor(uk_ts * 1.9);
	for (k = 0; k < trc_n; ++k)
	{
		i = trc_first + k; s = i % TRC_MAX;
		at = p + [(k % trc_cols) * (trc_size_x + uk_gap), floor(k / trc_cols) * (trc_size_y + uk_gap)];
		col = i < trui_done ? TRG_HIT : (i == trui_done ? TRG_GOAL : TRG_LATER);
		UK_Fill(at, trc_size, uk_rad * 0.5, i == trui_done ? col : SUI_THEME_EDGE_HI, 1);
		drawfill(at + '2 2', trc_size - '4 4', SUI_THEME_WELL, 1, 0);
		if (trc_has[s] == i + 1)
		{
			mat = Inv_N(sprintf("ftesurf/trcam%g", s));
			a = bound(0, (cltime - trc_at[s]) * 8, 1);
			drawpic(at + '2 2', mat, trc_size - '4 4', '1 1 1', a, 0);
		}
		drawfill(at + [2, trc_size_y - bar - 2], [trc_size_x - 4, bar], '0 0 0', 0.62, 0);
		x = at_x + uk_ts * 0.8;
		at_y += trc_size_y - bar - 2 + floor((bar - uk_ts) * 0.5);
		nm = i ? (i == trui_rn - 1 ? sprintf("%g  Finish", i) : ftos(i)) : "Start";
		UK_Text([x, at_y], uk_ts, nm, col, 1);
		x += UK_TextW(nm, uk_ts) + uk_ts * 0.8;
		if (trt_stepid == trui_route) if (i < trt_stepn)
			UK_Text([x, at_y], uk_ts, UK_Fit(trt_step[i], at_x + trc_size_x - x - uk_ts * 0.8, uk_ts), SUI_THEME_TEXT, 1);
	}
};
