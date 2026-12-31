// P2609. World pass for geometry, HUD for text and offscreen turns only.
// P2618: the brushes' own faces from the BSP (getsurface*), a box only when those are missing.
// P2800: two passes. The first ignores depth, so every step left shows through walls for the whole
// attempt; the second depth-tests, so what is in plain sight is the brighter one.
#define TRG_MATERIAL "ftesurf_trick_glass"
#define TRG_XRAY "ftesurf_trick_xray"
vector trg_eye;
string trg_mat;
float trg_flags, trg_open, trg_through;
var float trg_thick = 1;             // P2804: a small camera picture draws its lines wider

float() TrickGuide_Mode = { return bound(0, floor(cvar("cl_trickguide")), 2); };

void() TrickGuide_Register =
{
	// Like ZONE_OUTLINE this sorts after the sky but still depth-tests. No
	// depth writes, additive pass, or dependency on the editor's zone_xray.
	// P2631: polygonoffset (slope + units) wins over the floor a start brush lies on; it flickered.
	shaderforname(TRG_MATERIAL,
		"{\nsort nearest\ncull disable\npolygonoffset\nprogram defaultfill\n"
		"{\nmap $whiteimage\nrgbgen vertex\nalphagen vertex\nblendfunc blend\nmaskalpha\n}\n}\n");
	// P2618: the view through walls. DRAWFLAG_NODEPTHTEST too: the zone
	// editor found the shader keyword alone did not show through (cl_zoneedit_extra.qc).
	shaderforname(TRG_XRAY,
		"{\nsort nearest\ncull disable\nprogram defaultfill\n"
		"{\nmap $whiteimage\nrgbgen vertex\nalphagen vertex\nblendfunc blend\nmaskalpha\nnodepthtest\n}\n}\n");
};

// One R_BeginPolygon per material run: R_EndPolygon keeps the shader for the next polygon.
void(string mat, float flags) TrickGuide_Use =
{
	if (trg_open && !strcmp(trg_mat, mat) && trg_flags == flags) return;
	R_BeginPolygon(mat, flags);
	trg_mat = mat; trg_flags = flags; trg_open = TRUE;
};

// The pass being drawn: through walls, or depth-tested.
void() TrickGuide_Pass =
{
	if (trg_through) TrickGuide_Use(TRG_XRAY, DRAWFLAG_TWOSIDED | DRAWFLAG_NODEPTHTEST);
	else TrickGuide_Use(TRG_MATERIAL, DRAWFLAG_TWOSIDED);
};

// Taper by eye distance. A nearby edge stays thin even when the far end
// of the same edge stretches across the map. The GPU clips the ribbon.
void(vector a, vector b, vector col, float alpha) TrickGuide_Edge =
{
	local vector side, x, y;
	side = crossproduct(b - a, trg_eye - a);
	if (vlen(side) < 0.001) return;
	side = normalize(side);
	x = side * (trg_thick * bound(0.06, vlen(a - trg_eye) * 0.00155, 12));
	y = side * (trg_thick * bound(0.06, vlen(b - trg_eye) * 0.00155, 12));
	if (!trg_open) TrickGuide_Pass();
	R_PolygonVertex(a - x, '0 0 0', col, alpha);
	R_PolygonVertex(a + x, '0 0 0', col, alpha);
	R_PolygonVertex(b + y, '0 0 0', col, alpha);
	R_PolygonVertex(b - y, '0 0 0', col, alpha);
	R_EndPolygon();
};

// Soft tint, stronger towards the rim. Fade to a clear centre to keep the
// landing surface legible, even when a trigger nearly fills the view.
void(vector a, vector u, vector v, vector col, float alpha) TrickGuide_Face =
{
	local vector centre, b;
	local float i;
	centre = a + (u + v) * 0.5;
	for (i = 0; i < 4; ++i)
	{
		if (i == 0) b = a + u;
		else if (i == 1) b = a + v;
		else if (i == 2) b = a - u;
		else b = a - v;
		R_PolygonVertex(a, '0 0 0', col, alpha);
		R_PolygonVertex(b, '0 0 0', col, alpha);
		R_PolygonVertex(centre, '0 0 0', col, alpha * 0.28);
		R_EndPolygon();
		a = b;
	}
};

void(vector centre, vector size, vector col, float edge, float tint) TrickGuide_Box =
{
	local vector lo, hi, x, y, z, a, b, c, d;
	if (!size || edge <= 0) return;
	lo = centre - size; hi = centre + size;
	x = [size_x * 2, 0, 0]; y = [0, size_y * 2, 0]; z = [0, 0, size_z * 2];
	TrickGuide_Pass();
	// Only tint entry faces: no stacked front/back alpha or full-screen wash inside.
	if (trg_eye_x < lo_x) TrickGuide_Face(lo, y, z, col, tint);
	else if (trg_eye_x > hi_x) TrickGuide_Face(lo + x, y, z, col, tint);
	if (trg_eye_y < lo_y) TrickGuide_Face(lo, x, z, col, tint);
	else if (trg_eye_y > hi_y) TrickGuide_Face(lo + y, x, z, col, tint);
	if (trg_eye_z < lo_z) TrickGuide_Face(lo, x, y, col, tint);
	else if (trg_eye_z > hi_z) TrickGuide_Face(lo + z, x, y, col, tint);
	a = lo; b = lo + x; c = lo + x + y; d = lo + y;
	TrickGuide_Edge(a, b, col, edge); TrickGuide_Edge(b, c, col, edge);
	TrickGuide_Edge(c, d, col, edge); TrickGuide_Edge(d, a, col, edge);
	TrickGuide_Edge(a + z, b + z, col, edge); TrickGuide_Edge(b + z, c + z, col, edge);
	TrickGuide_Edge(c + z, d + z, col, edge); TrickGuide_Edge(d + z, a + z, col, edge);
	TrickGuide_Edge(a, a + z, col, edge); TrickGuide_Edge(b, b + z, col, edge);
	TrickGuide_Edge(c, c + z, col, edge); TrickGuide_Edge(d, d + z, col, edge);
};

// P2618: each inline model's faces read once into a slot. Face: first point, count, normal.
// An edge two faces share within ~20 degrees is a split or a curve's facet seam: not drawn, so a
// curved ramp shows its rims, not every facet.
#define TRG_SLOTS 72
#define TRG_FACES 96
#define TRG_POINTS 512
#define TRG_EDGES 256
#define TRG_POFS (TRG_FACES * 5)
#define TRG_EOFS (TRG_POFS + TRG_POINTS * 3)
#define TRG_FLOATS (TRG_EOFS + TRG_EDGES * 10)
float trg_model[TRG_SLOTS], trg_nf[TRG_SLOTS], trg_ne[TRG_SLOTS], trg_seen[TRG_SLOTS];
vector trg_lo[TRG_SLOTS], trg_hi[TRG_SLOTS];
float *trg_geo[TRG_SLOTS];
entity trg_probe;

vector(float *g, float i) TrickGuide_Point = { return [g[TRG_POFS + i * 3], g[TRG_POFS + i * 3 + 1], g[TRG_POFS + i * 3 + 2]]; };

void(float slot) TrickGuide_Edges =
{
	local float k, j, i, n, ne, found;
	local float *g;
	local float *f;
	local float *e;
	local vector a, b, ea, eb;
	g = trg_geo[slot]; ne = 0;
	for (k = 0; k < trg_nf[slot]; ++k)
	{
		f = &g[k * 5]; n = f[1];
		for (j = 0; j < n; ++j)
		{
			a = TrickGuide_Point(g, f[0] + j); b = TrickGuide_Point(g, f[0] + (j + 1) % n);
			if (vlen(b - a) < 0.5) continue;
			found = -1;
			for (i = 0; i < ne; ++i)
			{
				e = &g[TRG_EOFS + i * 10];
				ea = [e[0], e[1], e[2]]; eb = [e[3], e[4], e[5]];
				if (vlen(ea - b) < 0.25) if (vlen(eb - a) < 0.25) { found = i; break; }
				if (vlen(ea - a) < 0.25) if (vlen(eb - b) < 0.25) { found = i; break; }
			}
			if (found >= 0)
			{
				e = &g[TRG_EOFS + found * 10];
				if (e[6] * f[2] + e[7] * f[3] + e[8] * f[4] > 0.94) e[9] = 0;
				continue;
			}
			if (ne >= TRG_EDGES) continue;
			e = &g[TRG_EOFS + ne * 10];
			e[0] = a_x; e[1] = a_y; e[2] = a_z; e[3] = b_x; e[4] = b_y; e[5] = b_z;
			e[6] = f[2]; e[7] = f[3]; e[8] = f[4]; e[9] = 1;
			++ne;
		}
	}
	trg_ne[slot] = ne;
};

// The slot of inline model `*model`, or -1 to fall back to the server's box.
float(float model) TrickGuide_Geo =
{
	local float i, s, n, j, np, nf, slot, oldest;
	local float *g;
	local float *f;
	local vector a, lo, hi, nrm;
	if (model < 1 || model > 9999 || model != floor(model)) return -1;
	slot = -1; oldest = -1;
	for (i = 0; i < TRG_SLOTS; ++i)
	{
		if (trg_model[i] == model)
		{
			trg_seen[i] = cltime;
			return trg_nf[i] >= 4 ? i : -1;
		}
		if (!trg_model[i]) { if (slot < 0) slot = i; }
		else if (trg_seen[i] < cltime)
		{
			if (oldest < 0) oldest = i;
			else if (trg_seen[i] < trg_seen[oldest]) oldest = i;
		}
	}
	if (slot < 0) slot = oldest;
	if (slot < 0) return -1;            // every slot drawn this frame: the rest wait a frame
	if (!trg_geo[slot]) trg_geo[slot] = (float *)memalloc(TRG_FLOATS * 4);
	g = trg_geo[slot];
	trg_model[slot] = model; trg_seen[slot] = cltime; trg_nf[slot] = trg_ne[slot] = 0;
	if (!g) return -1;
	if (!trg_probe) trg_probe = spawn();
	setmodel(trg_probe, sprintf("*%g", model));
	if (!trg_probe.modelindex) return -1;
	nf = np = 0; lo = '131072 131072 131072'; hi = -lo;
	for (s = 0; s < 4096; ++s)
	{
		if (nf >= TRG_FACES) break;
		n = getsurfacenumpoints(trg_probe, s);
		if (n <= 0) break;
		if (n < 3 || np + n > TRG_POINTS) continue;
		f = &g[nf * 5];
		nrm = getsurfacenormal(trg_probe, s);
		f[0] = np; f[1] = n; f[2] = nrm_x; f[3] = nrm_y; f[4] = nrm_z;
		for (j = 0; j < n; ++j)
		{
			a = getsurfacepoint(trg_probe, s, j);
			g[TRG_POFS + (np + j) * 3] = a_x; g[TRG_POFS + (np + j) * 3 + 1] = a_y; g[TRG_POFS + (np + j) * 3 + 2] = a_z;
			lo_x = min(lo_x, a_x); lo_y = min(lo_y, a_y); lo_z = min(lo_z, a_z);
			hi_x = max(hi_x, a_x); hi_y = max(hi_y, a_y); hi_z = max(hi_z, a_z);
		}
		np += n; ++nf;
	}
	setmodel(trg_probe, "");
	trg_nf[slot] = nf; trg_lo[slot] = lo; trg_hi[slot] = hi;
	if (nf < 4) return -1;
	TrickGuide_Edges(slot);
	return slot;
};

// Entry faces tinted rim to centre, as the box was; the outline is every real corner edge.
void(float slot, vector shift, vector col, float edge, float tint) TrickGuide_Shape =
{
	local float k, j, n;
	local float *g;
	local float *f;
	local vector a, c;
	g = trg_geo[slot];
	if (tint > 0)
	for (k = 0; k < trg_nf[slot]; ++k)
	{
		f = &g[k * 5]; n = f[1];
		a = TrickGuide_Point(g, f[0]) + shift;
		if ([f[2], f[3], f[4]] * (trg_eye - a) <= 0) continue;
		c = '0 0 0';
		for (j = 0; j < n; ++j) c += TrickGuide_Point(g, f[0] + j);
		R_PolygonVertex(c * (1 / n) + shift, '0 0 0', col, tint * 0.28);
		for (j = 0; j <= n; ++j) R_PolygonVertex(TrickGuide_Point(g, f[0] + j % n) + shift, '0 0 0', col, tint);
		R_EndPolygon();
	}
	if (edge <= 0) return;
	f = &g[TRG_EOFS];
	for (k = 0; k < trg_ne[slot]; ++k)
		if (f[k * 10 + 9])
			TrickGuide_Edge([f[k*10], f[k*10+1], f[k*10+2]] + shift, [f[k*10+3], f[k*10+4], f[k*10+5]] + shift, col, edge);
};

// The server's centre places the shape: a trigger with an origin key moves its faces.
void(float model, vector centre, vector size, vector col, float edge, float tint) TrickGuide_Brush =
{
	local float slot;
	local vector shift;
	if (!size || edge <= 0) return;
	TrickGuide_Pass();
	slot = TrickGuide_Geo(model);
	if (slot < 0) { TrickGuide_Box(centre, size, col, edge, tint); return; }
	shift = centre - (trg_lo[slot] + trg_hi[slot]) * 0.5;
	if (vlen(shift) < 1) shift = '0 0 0';
	TrickGuide_Shape(slot, shift, col, edge, tint);
};

// The whole route has arrived and is this one's (wos_trroute).
float() TrickGuide_RouteOK =
{
	return trui_routeid == trui_route && trui_rn == trui_total && trui_rn >= 2 && trui_done < trui_rn;
};

// A brush the route comes back to is drawn once, as the nearer of its steps.
float(float i) TrickGuide_RouteRepeat =
{
	local float j;
	for (j = trui_done; j < i; ++j)
		if (trui_rmodel[j] == trui_rmodel[i]) return TRUE;
	return FALSE;
};

// The world shift of slot's faces for route step i: its centre less the faces' own.
vector(float slot, float i) TrickGuide_RouteShift = { return trui_rcentre[i] - (trg_lo[slot] + trg_hi[slot]) * 0.5; };

// P2800: the steps after this one through walls. On the start they breathe one after another, to read the
// route by; in the attempt they are thin outlines that fade with their place in it, so the target leads.
void(float dim) TrickGuide_Through =
{
	local float i, k, slot, wave, fade;
	if (!TrickGuide_RouteOK()) return;
	for (i = trui_done + 1; i < trui_rn; ++i)
	{
		if (TrickGuide_RouteRepeat(i)) continue;
		slot = TrickGuide_Geo(trui_rmodel[i]);
		if (slot < 0) continue;
		TrickGuide_Pass();
		k = i - trui_done - 1;
		if (trui_done <= 1 && trui_state == TRUI_READY)
		{
			wave = 0.5 + 0.5 * sin(cltime * 2.41661 - k * 0.7);
			fade = bound(0.35, 1 - k * 0.08, 1);
			TrickGuide_Shape(slot, TrickGuide_RouteShift(slot, i), TRG_LATER, (0.22 + 0.4 * wave) * fade, (0.025 + 0.05 * wave) * fade);
		}
		else if (!k) TrickGuide_Shape(slot, TrickGuide_RouteShift(slot, i), TRG_LATER, 0.46 * dim, 0.045 * dim);
		else TrickGuide_Shape(slot, TrickGuide_RouteShift(slot, i), TRG_LATER, bound(0.13, 0.34 - k * 0.05, 1) * dim, 0);
	}
};

// Dashes from one step's centre to the next, where no recorded line shows the way.
void(vector from, vector to, vector col, float alpha) TrickGuide_Dashes =
{
	local vector delta, a;
	local float i, n;
	delta = to - from;
	n = bound(4, ceil(vlen(delta) / 85), 32);
	delta = delta * (1 / n);
	for (i = 0; i < n; ++i)
	{
		a = from + delta * i;
		TrickGuide_Edge(a, a + delta * 0.48, col, alpha);
	}
};

float() TrickGuide_Preview =
{
	return TrickGuide_Mode() == 2 && trui_previewhalf != '0 0 0' && trui_preview != trui_goal;
};

// The current leg and its approach, not a chord from the player to a target.
// Keep the mesh budget independent of route length. Don't bridge a teleport.
void(float dim) TrPlay_Line =
{
	local float i, n, kind, step, best, start, end, index, dist;
	local float *r;
	local vector a, b, col;
	kind = tl_line; n = tl_count[kind]; col = TrPlay_Colour(kind);
	step = max(1, trui_done);
	index = TrPlay_Index(kind, TrPlay_Clock());
	// Constrain the clock estimate to the player's leg, then follow the nearest sampled point.
	while (index > 0 && tl_data[kind][index*10+7] > step) --index;
	while (index < n-1 && tl_data[kind][index*10+7] < step) ++index;
	start = max(0, index - 80); end = min(n - 1, index + 80); best = 999999;
	for (i = start; i <= end; ++i)
	{
		r = &tl_data[kind][i * 10];
		if (r[7] != step) continue;
		dist = vlen([r[1], r[2], r[3]] - trg_eye);
		if (dist < best) { best = dist; index = i; }
	}
	start = max(0, index - 10); end = min(n - 1, index + 160);
	a = '0 0 0';
	for (i = start; i <= end; ++i)
	{
		r = &tl_data[kind][i * 10];
		if (r[7] > step + 1) break;
		b = QP_Feet([r[1], r[2], r[3]], r[6]) + '0 0 5';
		if (i != start && !r[8]) TrickGuide_Edge(a, b, col, bound(0.16, (end-i+1)*0.065, i <= index ? 0.32 : 0.92) * dim);
		a = b;
	}
};

// One pass of the target, the step after it and the way there. `dim` 1 is full strength.
void(float dim, float edge, float tint) TrickGuide_Draws =
{
	local float line;
	trg_open = FALSE;
	line = FALSE;
	if (TrickGuide_Mode() == 2 && trui_state != TRUI_FAILED)
	{
		line = TrPlay_Has(tl_line);
		if (line) TrPlay_Line(trg_through ? 0.4 : 1);
	}
	if (TrickGuide_Preview())
	{
		// The route's own pass draws it through walls; this is for before the route has arrived.
		if (!trg_through || !TrickGuide_RouteOK()) TrickGuide_Brush(trui_prevmodel, trui_preview, trui_previewhalf, TRG_LATER, 0.48 * dim, 0.065 * dim);
		if (tl_line && !line)
		{
			TrickGuide_Dashes(trui_goal, trui_preview, TRG_LATER, trg_through ? 0.3 : 0.53);
			if (TrickGuide_RouteOK()) if (trui_done > 1) TrickGuide_Dashes(trui_rcentre[trui_done - 1], trui_goal, TRG_GOAL, trg_through ? 0.34 : 0.5);
		}
	}
	TrickGuide_Brush(trui_goalmodel, trui_goal, trui_half, TRG_GOAL, edge * dim, tint * dim);
};

void() TrickGuide_World =
{
	local float fade, pulse, dim;
	if (trui_open || UI_CursorHeld() || Spec_Active() || rec_wt_on || !TrickGuide_Mode()) return;
	trg_eye = getproperty(VF_ORIGIN);
	trg_open = trg_through = FALSE;
	fade = bound(0, (trui_hituntil - cltime) * 1.8, 1);
	if (fade > 0) TrickGuide_Brush(trui_hitmodel, trui_hit, trui_hithalf, TRG_HIT, 0.78 * fade, 0.16 * fade);
	if (trui_state == TRUI_COMPLETE) { trg_open = FALSE; return; }
	// A failed attempt keeps the step it missed and the rest in sight, dimmer, until the retry.
	dim = trui_state == TRUI_FAILED ? 0.55 : 1;
	// A gentle 2.6 second breath on the required step only. Never move its bounds.
	pulse = 0.5 + 0.5 * sin(cltime * 2.41661);
	trg_through = TRUE;
	trg_open = FALSE;
	if (TrickGuide_Mode() == 2) TrickGuide_Through(dim);
	TrickGuide_Draws(dim, 0.5 + 0.22 * pulse, 0.06 + 0.06 * pulse);
	trg_through = FALSE;
	TrickGuide_Draws(dim, 0.64 + 0.21 * pulse, 0.11 + 0.09 * pulse);
	trg_open = FALSE;
};

void(vector at, string text, vector col, float u) TrickGuide_Tag =
{
	local vector sz;
	u = Font_Px(u);
	sz = [UK_TextW(text, u) + 1.36*u, u * 1.72, 0];
	at -= sz * 0.5;
	UK_Box(at, sz, 0.48*u, SUI_THEME_WELL, col, 0.94);
	UK_Label(at, sz, text, u, col, 1);
};

// P2800: a label shows through walls as its trigger does; behind one it says how far on it is.
float(vector point) TrickGuide_Clear =
{
	traceline(trg_eye, point, MOVE_NOMONSTERS, world);
	return !trace_startsolid && trace_fraction >= 1;
};

string(string text, vector point) TrickGuide_Label =
{
	if (TrickGuide_Clear(point)) return text;
	return sprintf("%s   %.0f u", text, vlen(point - trg_eye));
};

// P2618: the later steps' numbers, after the two with tags of their own: the whole route on the
// start, the nearest few in the attempt.
void(vector scr, float u) TrickGuide_Numbers =
{
	local float i, most, shown;
	local vector c, a;
	if (!TrickGuide_RouteOK() || !trui_done || TrickGuide_Mode() != 2) return;
	shown = 0; most = (trui_done <= 1 && trui_state == TRUI_READY) ? 8 : 3;
	for (i = trui_done + 2; i < trui_rn && shown < most; ++i)
	{
		if (TrickGuide_RouteRepeat(i)) continue;
		c = trui_rcentre[i];
		if ((c - trg_eye) * v_forward < 8) continue;
		a = project(c); a_z = 0;
		if (a_x < 2*u || a_x > scr_x - 2*u || a_y < 2*u || a_y > scr_y - 2*u) continue;
		TrickGuide_Tag(a, ftos(i), TRG_LATER, u * 0.8);
		++shown;
	}
};

void(vector scr, float u) TrickGuide_Draw =
{
	local vector a, b, d, perp, middle, edge, tip;
	local float visible, step, margin, thick;
	local string text;
	trg_eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	middle = [scr_x * 0.5, scr_y * 0.5, 0];
	TrickGuide_Numbers(scr, u);
	if (cltime < trui_hituntil && trui_done > 1)
		TrickGuide_Tag(middle - [0, 4.8 * u], sprintf("Cleared %.0f / %.0f", trui_done - 1, trui_total - 1), TRG_HIT, u);
	if (trui_state == TRUI_COMPLETE) return;
	step = trui_done;
	a = middle; visible = FALSE;
	d = trui_goal - trg_eye;
	if (d * v_forward >= 8)
	{
		a = project(trui_goal); a_z = 0;
		visible = (a_x > 2*u && a_x < scr_x - 2*u && a_y > 2*u && a_y < scr_y - 2*u);
	}
	if (TrickGuide_Preview() && (trui_preview - trg_eye) * v_forward >= 8)
	{
		b = project(trui_preview); b_z = 0;
		if (b_x > 4*u && b_x < scr_x - 4*u && b_y > 3*u && b_y < scr_y - 2*u && (!visible || vlen(b - a) > 9*u))
			TrickGuide_Tag(b - [0, 1.5*u], TrickGuide_Label(sprintf("Then %.0f", step + 1), trui_preview), TRG_LATER, u * 0.88);
	}
	text = sprintf("%s %.0f", step == trui_total - 1 ? "Finish" : (step == 0 ? "Start" : "Next"), step);
	if (visible)
	{
		text = TrickGuide_Label(text, trui_goal);
		TrickGuide_Tag([bound(6*u, a_x, scr_x - 6*u), a_y < 4*u ? a_y + 1.6*u : a_y - 1.6*u, 0], text, TRG_GOAL, u);
		return;
	}
	if (vlen(d) < 8) return;
	// Never project a point behind the eye. Use a turn cue, including directly behind.
	if (d * v_forward < 8)
	{
		d = [d * v_right, -(d * v_up), 0];
		if (vlen(d) < 1) d = '1 0 0';
	}
	else d = a - middle;
	d = normalize(d); perp = [-d_y, d_x, 0];
	margin = max(fabs(d_x) / max(1, middle_x - 3*u), fabs(d_y) / max(1, middle_y - 3*u));
	if (margin <= 0) return;
	tip = middle + d * (1 / margin); edge = tip - d * u;
	thick = max(2, u * 0.24);
	drawline(thick, tip, edge + perp * (u * 0.66), TRG_GOAL, 0.9, 0);
	drawline(thick, tip, edge - perp * (u * 0.66), TRG_GOAL, 0.9, 0);
	TrickGuide_Tag(tip - d * (u * 4.3), text, TRG_GOAL, u);
};
