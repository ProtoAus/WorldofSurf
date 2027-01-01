/*
  cl_breakdown_cam.qc -- the analyser's camera: the chosen part in the map itself.

  Your line and the good runs' lie on the ramp where they touched it (the run paint's
  own contact search), the gap between you and the reference is shaded, and two figures
  ride the part at the pace they had, so the one behind IS behind. As the run paint and
  the TAS overview it looks from behind and above; the angle is searched once a part.
*/
#define BDC_SLOW  0.5           // the figures' pace
#define BDC_HOLD  0.9           // seconds of theirs they wait at the end
#define BDC_LIFT  3             // off the surface
#define BDC_FOV   84

vector *bdc_p;                  // the chosen part's points on the map
vector *bdc_n;                  // ... and the surface there ('0 0 0': air)
float bd_cursor;                // the analyser is open: it has the mouse and the view
float bdc_sec, bdc_seen, bdc_t, bdc_len, bdc_pause, bdc_seek, bdc_cut;
float bdc_off, bdc_el, bdc_yaw, bdc_dist, bdc_turn, bdc_tilt, bdc_zoom, bdc_px, bdc_age;
float bdc_head, bdc_far;
vector bdc_face, bdc_goal, bdc_focus, bdc_eye;
entity bdc_rider[2];
float bdc_spd[2], bdc_fresh;
vector bdc_lab[3];              // on screen: you, the reference, the place to be. z < 0: behind the view
float bdc_on[3];

float() BD_CamOn = { return bd_cursor && bd_on; };

// The ramp a body at p rides: bdc_hit on it, bdc_hitn its slope. The run paint's search, but any
// visible face will do: a ramp can be a brush entity round a clip in the map (surf_medley's first two).
vector bdc_hit, bdc_hitn;
float(vector p, vector hi) BDC_Touch =
{
	local vector n, c;
	tracebox(p + '0 0 1', PM_HULL_MINS, hi, p - '0 0 8', LN_XMOVE, runpaint_probe);
	if (trace_startsolid) tracebox(p + '0 0 4', PM_HULL_MINS, hi, p - '0 0 8', LN_XMOVE, runpaint_probe);      // a hair inside it
	if (trace_startsolid || trace_fraction >= 1) return FALSE;
	n = trace_plane_normal;
	if (n_z < 0.1 || n_z > PM_STANDABLE) return FALSE;
	// The corner of the body that is against it; the middle of the edge where a whole edge is.
	c = trace_endpos + [(n_x > 0.001) ? -16 : ((n_x < -0.001) ? 16 : 0), (n_y > 0.001) ? -16 : ((n_y < -0.001) ? 16 : 0), 0];
	// What you see can stand out from what you ride, or lie behind it.
	traceline(c + n * 30, c - n * 36, MOVE_NOMONSTERS, world);
	bdc_hit = c;
	bdc_hitn = n;
	if (trace_startsolid || trace_fraction >= 1 || n * trace_plane_normal < 0.84) { bdc_hit = c + n * 12; return TRUE; }
	if (cvar("developer") > 1) print(sprintf("analyser: seen %.1f off the ridden face, %s\n", (trace_endpos - c) * n, trace_ent.model));
	bdc_hit = trace_endpos;
	bdc_hitn = trace_plane_normal;
	return TRUE;
};

// Every point on the surface it touched. Between touches the way over is spread out, so no line jumps.
void(float i) BDC_Paint =
{
	local float c, k, j, n, at, src, last, hit, hits;
	local vector p, off, was;
	if (!runpaint_probe)
	{
		runpaint_probe = spawn();
		runpaint_probe.hitcontentsmaski = CONTENTBITS_BOXSOLID;
	}
	bdc_face = '0 0 0';
	for (c = 0; c < bd_runs; c = c + 1)
	{
		n = bd_cnt[c * BD_SECS + i];
		at = c * BD_PTS;
		src = (c * BD_SECS + i) * BD_PTS;
		last = -1;
		hits = 0;
		off = was = '0 0 0';
		for (k = 0; k < n; k = k + 1)
		{
			p = bd_pos[src + k];
			bdc_p[at + k] = p;
			bdc_n[at + k] = '0 0 0';
			hit = (bd_kind[i] == BDK_RAMP || k < 3 || k > n - 4);
			if (hit) hit = BDC_Touch(p, bd_pose[src + k] >= LN_POSE_DUCK ? PM_DUCK_MAXS : PM_HULL_MAXS);
			if (!hit) continue;
			hits = hits + 1;
			bdc_n[at + k] = bdc_hitn;
			off = bdc_hit + bdc_hitn * BDC_LIFT - p;
			if (c == 1) bdc_face = bdc_face + bdc_hitn;
			for (j = last + 1; j < k; j = j + 1)
				bdc_p[at + j] = bdc_p[at + j] + ((last < 0) ? off : was + (off - was) * ((j - last) / (k - last)));
			bdc_p[at + k] = p + off;
			was = off;
			last = k;
		}
		if (last >= 0)
			for (j = last + 1; j < n; j = j + 1) bdc_p[at + j] = bdc_p[at + j] + was;
		if (cvar("developer")) print(sprintf("analyser: part %g run %g touched at %g of %g points\n", i + 1, c, hits, n));
	}
	if (bdc_face != '0 0 0') bdc_face = normalize(bdc_face);
};

// What to look at t seconds in, which way the good run goes there, and from how far.
void(float t) BDC_Look =
{
	local vector a, b, d;
	local float g;
	BD_At(1, bdc_sec, t);
	b = bd_ap;
	a = BD_At(0, bdc_sec, t) ? bd_ap : b;
	g = vlen(b - a);
	// Both, until they part: then you, with the good run still to one side.
	bdc_goal = a + (b - a) * (g > 500 ? 250 / g : 0.5) + '0 0 30' + bdc_face * 30;
	bdc_far = bound(420, 380 + g * 0.9, 1300);
	BD_At(1, bdc_sec, t + 0.35);
	d = bd_ap;
	BD_At(1, bdc_sec, t - 0.35);
	d = d - bd_ap;
	d_z = 0;
	if (vlen(d) > 8) bdc_head = vectoyaw(d);
};

// From behind, above and to one side: the angle with the most room that keeps both figures in sight.
void(float i) BDC_Place =
{
	local float e, o, s, c, t, el, off, score, best, span, f;
	local vector cam;
	best = -999;
	span = (i == bd_end && bd_cnt[i] > 1) ? bd_len[i] : bdc_len;
	for (e = 0; e < 4; e = e + 1)
		for (o = 0; o < 8; o = o + 1)
		{
			el = 16 + e * 18;
			off = o * 45 - 135;
			score = (fabs(off) == 45 ? 0 : (fabs(off) <= 90 ? 0 - 0.5 : 0 - 2)) - ((e == 1) ? 0 : (e == 3 ? 1 : 0.5));
			for (s = 0; s < 5; s = s + 1)
			{
				t = span * (s + 0.5) / 5;
				BDC_Look(t);
				makevectors([el, bdc_head + off, 0]);
				traceline(bdc_goal, bdc_goal - v_forward * bdc_far, MOVE_NOMONSTERS, world);
				f = trace_startsolid ? 0 : trace_fraction;
				score = score + f;
				cam = bdc_goal - v_forward * (bdc_far * f * 0.95);
				// A ramp is read from the side its face looks to.
				score = score - 0.6 * (bdc_face * v_forward);
				for (c = 0; c < 2; c = c + 1)
				{
					if (!BD_At(c, i, t)) continue;
					traceline(cam, bd_ap + '0 0 36' + bdc_face * 8, MOVE_NOMONSTERS, world);
					if (trace_fraction < 1 || trace_startsolid) continue;
					// ... and not at the edge of the screen, or under a panel
					f = normalize(bd_ap + '0 0 36' - cam) * v_forward;
					if (f > 0.87) score = score + (f > 0.94 ? 1 : 0.6);
				}
			}
			if (score > best) { best = score; bdc_off = off; bdc_el = el; }
		}
	if (cvar("developer")) print(sprintf("analyser: part %g from %g, %g up (score %.1f)\n", i + 1, bdc_off, bdc_el, best));
};

void(float i) BDC_Begin =
{
	if (!bdc_p)
	{
		bdc_p = memalloc(sizeof(vector) * BD_RUNS * BD_PTS);
		bdc_n = memalloc(sizeof(vector) * BD_RUNS * BD_PTS);
	}
	if (bdc_seen != bd_rev) bdc_zoom = 1;
	bdc_seen = bd_rev;
	bdc_sec = i;
	bdc_len = bd_len[BD_SECS + i];
	if (bd_cnt[i] > 1) bdc_len = max(bdc_len, bd_len[i]);
	bdc_t = bdc_turn = bdc_tilt = 0;
	bdc_cut = TRUE;
	BDC_Paint(i);
	BD_Gaps(i);
	BDC_Place(i);
};

// In the place of the run paint's camera: after every other, before anything is drawn by the view.
void(float dt) BD_Camera =
{
	local float y, want;
	local vector cam;
	if (!BD_CamOn()) { bdc_seen = -1; return; }
	if (bdc_seen != bd_rev || bdc_sec != bd_sel) BDC_Begin(bd_sel);
	if (bdc_seek >= 0) { bdc_t = bdc_seek * bd_len[BD_SECS + bdc_sec]; bdc_cut = TRUE; }
	else if (!bdc_pause) bdc_t = bdc_t + dt * BDC_SLOW;
	bdc_seek = -1;
	if (bdc_t > bdc_len + BDC_HOLD * BDC_SLOW) { bdc_t = 0; bdc_cut = TRUE; }
	bdc_age = bdc_age + dt;

	BDC_Look(bdc_t);
	if (bdc_cut) { bdc_yaw = bdc_head; bdc_focus = bdc_goal; }
	y = bdc_head - bdc_yaw;
	y = y - 360 * floor((y + 180) / 360);
	bdc_yaw = bdc_yaw + y * min(1, dt * 2.4);
	bdc_focus = bdc_focus + (bdc_goal - bdc_focus) * min(1, dt * 7);
	makevectors([bound(-80, bdc_el + bdc_tilt, 88), bdc_yaw + bdc_off + bdc_turn + 4 * sin(bdc_age * 0.5), 0]);
	want = bdc_far * bdc_zoom;
	tracebox(bdc_focus, '-6 -6 -6', '6 6 6', bdc_focus - v_forward * want, MOVE_NOMONSTERS | 512 /* MOVE_HITPROPS */, world);
	if (!trace_startsolid) want = max(40, want * trace_fraction - 2);
	// In at once, never through a wall; out again slowly.
	if (bdc_cut || want < bdc_dist) bdc_dist = want;
	else bdc_dist = bdc_dist + (want - bdc_dist) * min(1, dt * 3);
	bdc_fresh = bdc_cut;
	bdc_cut = FALSE;
	cam = bdc_focus - v_forward * bdc_dist;
	bdc_eye = cam;
	setproperty(VF_ORIGIN, cam);
	setproperty(VF_ANGLES, [bound(-80, bdc_el + bdc_tilt, 88), bdc_yaw + bdc_off + bdc_turn + 4 * sin(bdc_age * 0.5), 0]);
	setproperty(VF_AFOV, BDC_FOV);
	setproperty(VF_DRAWCROSSHAIR, 0);
};

// Run c's line, px wide on screen: flat on a surface, turned to the view in the air.
void(float c, vector col, float a, float px) BDC_Ribbon =
{
	local float k, n, at;
	local vector p, s, was, ws;
	n = bd_cnt[c * BD_SECS + bdc_sec];
	at = c * BD_PTS;
	was = ws = '0 0 0';
	for (k = 0; k < n; k = k + 1)
	{
		p = bdc_p[at + k];
		s = bdc_p[at + min(k + 1, n - 1)] - bdc_p[at + max(0, k - 1)];
		s = crossproduct(s, (bdc_n[at + k] == '0 0 0') ? bdc_eye - p : bdc_n[at + k]);
		s = normalize(s) * (px * bdc_px * vlen(bdc_eye - p));
		if (k)
		{
			R_PolygonVertex(was - ws, '0 0 0', col, a);
			R_PolygonVertex(was + ws, '0 0 0', col, a);
			R_PolygonVertex(p + s, '0 0 0', col, a);
			R_PolygonVertex(p - s, '0 0 0', col, a);
			R_EndPolygon();
		}
		was = p;
		ws = s;
	}
};

// Where the reference's line is beside your point k.
vector(float k) BDC_Mate =
{
	local float j, n;
	n = bd_cnt[BD_SECS + bdc_sec];
	j = min(n - 2, floor(bd_mate[k]));
	return bdc_p[BD_PTS + j] + (bdc_p[BD_PTS + j + 1] - bdc_p[BD_PTS + j]) * (bd_mate[k] - j);
};

// The gap to the reference. Its colour is how far you are from the nearest good run, green to yellow
// to red; a part that went well is never red, as its box is not.
void(float a) BDC_Shade =
{
	local float k, n, g, l, o, wo;
	local vector p, q, col, wp, wq, wc;
	n = bd_cnt[bdc_sec];
	if (n < 2 || bd_cnt[BD_SECS + bdc_sec] < 2) return;
	wp = wq = wc = '0 0 0';
	wo = 0;
	for (k = 0; k < n; k = k + 1)
	{
		g = bd_gap[k];
		p = bdc_p[k];
		q = BDC_Mate(k);
		l = (bd_state[bdc_sec] == BDS_GOOD) ? 0 : bd_near[k];
		if (l < 48) col = SUI_THEME_GOOD + (SUI_THEME_WARN - SUI_THEME_GOOD) * bound(0, (l - 12) / 36, 1);
		else col = SUI_THEME_WARN + (SUI_THEME_BAD - SUI_THEME_WARN) * min(1, (l - 48) / 48);
		// Far apart the two have nothing to do with each other any more.
		o = a * (0.25 + 0.30 * min(1, g / 64)) * bound(0, (900 - g) / 400, 1);
		if (bd_mate[k] <= 0 || bd_mate[k] >= bd_cnt[BD_SECS + bdc_sec] - 1) o = 0;
		if (k)
		if (o > 0 || wo > 0)
		{
			R_PolygonVertex(wp, '0 0 0', wc, wo);
			R_PolygonVertex(p, '0 0 0', col, o);
			R_PolygonVertex(q, '0 0 0', col, o);
			R_PolygonVertex(wq, '0 0 0', wc, wo);
			R_EndPolygon();
		}
		wp = p; wq = q; wc = col; wo = o;
	}
};

// From your mistake to the place to be: a shaft and a head, turned to the view.
void(vector from, vector to, vector col, float a) BDC_Arrow =
{
	local vector d, s, neck;
	local float l, w;
	d = to - from;
	l = vlen(d);
	if (l < 8) return;
	d = d * (1 / l);
	s = normalize(crossproduct(d, bdc_eye - to));
	w = bdc_px * vlen(bdc_eye - to);
	neck = to - d * min(l * 0.5, 16 * w);
	R_PolygonVertex(from - s * (2 * w), '0 0 0', col, a);
	R_PolygonVertex(from + s * (2 * w), '0 0 0', col, a);
	R_PolygonVertex(neck + s * (2 * w), '0 0 0', col, a);
	R_PolygonVertex(neck - s * (2 * w), '0 0 0', col, a);
	R_EndPolygon();
	R_PolygonVertex(neck - s * (8 * w), '0 0 0', col, a);
	R_PolygonVertex(neck + s * (8 * w), '0 0 0', col, a);
	R_PolygonVertex(to, '0 0 0', col, a);
	R_EndPolygon();
};

void(float n, vector at) BDC_Label =
{
	bdc_lab[n] = project(at);
	bdc_on[n] = TRUE;
};

// The player model in a surfer's pose, as a replay's runner; figures of ribbons where there is none.
void(vector feet, vector ang, float duck, vector col, float opacity) TrCam_Silhouette;
void(float c, vector col) BDC_Rider =
{
	local entity e;
	local vector v, ang;
	if (!BD_At(c, bdc_sec, bdc_t + 0.02)) return;
	v = bd_ap;
	BD_At(c, bdc_sec, bdc_t - 0.02);
	v = (v - bd_ap) * 25;
	BD_At(c, bdc_sec, bdc_t);
	bdc_spd[c] = bd_as;
	ang = [0, bd_ay, 0];
	BDC_Label(c, bd_ap + [0, 0, bd_ad ? 62 : 84]);
	e = bdc_rider[c];
	if (!e) { e = spawn(); bdc_rider[c] = e; }
	if (!qp_mi) { TrCam_Silhouette(QP_Feet(bd_ap, bd_ad), ang, bd_ad, col, 0.9); return; }
	if (!bdc_pause || bdc_fresh || !e.modelindex)
	{
		e.rm_riding = (bd_kind[bdc_sec] == BDK_RAMP);
		e.rm_surfvel = v;
		QP_Pose(e, QP_Feet(bd_ap, bd_ad), ang, FALSE, bd_ad, bdc_fresh, FALSE);
	}
	e.colormod = col;
	addentity(e);
};

// Before renderscene, with the zones' pass: the lines, the shading, the figures.
void() BD_World =
{
	local float c, k;
	local vector ps, from, to;
	bdc_on[0] = bdc_on[1] = bdc_on[2] = FALSE;
	if (!BD_CamOn() || bdc_seen != bd_rev) return;
	ps = getproperty(VF_SCREENPSIZE);
	bdc_px = 2 * tan(BDC_FOV * M_PI / 360) / max(320, ps_x) * max(1, ps_y / 900);     // half the units a pixel covers, at distance 1
	from = to = '0 0 0';
	if (bd_mark >= 0)
	{
		from = bdc_p[bd_mark];
		// bd_aim is where their feet are; on a ramp the line lies beside them.
		to = (bd_kind[bdc_sec] == BDK_RAMP) ? BDC_Mate(bd_mark) : bd_aim;
	}
	// As white and as blue as their lines: the stock body is painted yellow.
	BDC_Rider(0, qp_ragman ? '2 2.5 8' : '1 1 1');
	BDC_Rider(1, qp_ragman ? '0.3 0.75 8' : '0.35 0.7 1.6');
	for (k = 1; k >= 0; k = k - 1)
	{	// faint through what is in front, then what is in plain sight
		// (the trick guide's two materials, cl_trickguide.qc)
		if (k) R_BeginPolygon("ftesurf_trick_xray", DRAWFLAG_TWOSIDED | DRAWFLAG_NODEPTHTEST);
		else R_BeginPolygon("ftesurf_trick_glass", DRAWFLAG_TWOSIDED);
		if (!k) BDC_Shade(1);
		for (c = bd_runs - 1; c > 1; c = c - 1) BDC_Ribbon(c, BD_BLUE, k ? 0.10 : 0.40, 1.5);
		BDC_Ribbon(1, BD_BLUE, k ? 0.25 : 1, 4);
		BDC_Ribbon(0, '1 1 1', k ? 0.25 : 1, 4);
		if (bd_mark >= 0) BDC_Arrow(from, to, SUI_THEME_WARN, k ? 0.5 : 1);
	}
	if (bd_mark >= 0) BDC_Label(2, to);
};
