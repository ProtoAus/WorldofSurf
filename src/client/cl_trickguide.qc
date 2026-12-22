// P2609. World pass for geometry, HUD for text and offscreen turns only.
// Boxes describe bounds, not brush collision or a recorded trajectory.
#define TRG_GOAL '1 0.74 0.12'
#define TRG_LATER '0.26 0.79 1'
#define TRG_HIT '0.22 1 0.47'
#define TRG_MATERIAL "ftesurf_trick_glass"
vector trg_eye;

float() TrickGuide_Mode = { return bound(0, floor(cvar("cl_trickguide")), 2); };

void() TrickGuide_Register =
{
	// Like ZONE_OUTLINE this sorts after the sky but still depth-tests. No
	// depth writes, additive pass, or dependency on the editor's zone_xray.
	shaderforname(TRG_MATERIAL,
		"{\nsort nearest\ncull disable\nprogram defaultfill\n"
		"{\nmap $whiteimage\nrgbgen vertex\nalphagen vertex\nblendfunc blend\nmaskalpha\n}\n}\n");
};

// Taper by eye distance. A nearby edge stays thin even when the far end
// of the same edge stretches across the map. The GPU clips the ribbon.
void(vector a, vector b, vector col, float alpha) TrickGuide_Edge =
{
	local vector side, x, y;
	side = crossproduct(b - a, trg_eye - a);
	if (vlen(side) < 0.001) return;
	side = normalize(side);
	x = side * bound(0.06, vlen(a - trg_eye) * 0.00155, 12);
	y = side * bound(0.06, vlen(b - trg_eye) * 0.00155, 12);
	R_BeginPolygon(TRG_MATERIAL, DRAWFLAG_TWOSIDED);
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
		R_BeginPolygon(TRG_MATERIAL, DRAWFLAG_TWOSIDED);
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

float() TrickGuide_Preview =
{
	return TrickGuide_Mode() == 2 && trui_previewhalf != '0 0 0' && trui_preview != trui_goal;
};

// The current leg and its approach, not a chord from the player to a target.
// Keep the mesh budget independent of route length. Don't bridge a teleport.
void() TrPlay_Line =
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
		if (i != start && !r[8]) TrickGuide_Edge(a, b, col, bound(0.16, (end-i+1)*0.065, i <= index ? 0.32 : 0.92));
		a = b;
	}
};

void() TrickGuide_World =
{
	local float fade, pulse, i, n;
	local vector delta, a;
	if (trui_open || UI_CursorHeld() || Spec_Active() || rec_wt_on || trui_state == TRUI_FAILED || !TrickGuide_Mode()) return;
	trg_eye = getproperty(VF_ORIGIN);
	fade = bound(0, (trui_hituntil - cltime) * 1.8, 1);
	if (fade > 0) TrickGuide_Box(trui_hit, trui_hithalf, TRG_HIT, 0.78 * fade, 0.16 * fade);
	if (trui_state == TRUI_COMPLETE) return;
	if (TrickGuide_Mode() == 2 && TrPlay_Has(tl_line)) TrPlay_Line();
	if (TrickGuide_Preview()) TrickGuide_Box(trui_preview, trui_previewhalf, TRG_LATER, 0.48, 0.065);
	if (TrickGuide_Preview() && tl_line && !TrPlay_Has(tl_line))
	{
		delta = trui_preview - trui_goal;
		n = bound(4, ceil(vlen(delta) / 85), 32);
		delta = delta * (1 / n);
		for (i = 0; i < n; ++i)
		{
			a = trui_goal + delta * i;
			TrickGuide_Edge(a, a + delta * 0.48, TRG_LATER, 0.53);
		}
	}
	// A gentle 2.6 second breath on the required step only. Never move its bounds.
	pulse = 0.5 + 0.5 * sin(cltime * 2.41661);
	TrickGuide_Box(trui_goal, trui_half, TRG_GOAL, 0.64 + 0.21 * pulse, 0.11 + 0.09 * pulse);
};

void(vector at, string text, vector col, float u) TrickGuide_Tag =
{
	local vector sz;
	sz = [stringwidth(text, TRUE, [u, u]) + u, u * 1.55, 0];
	at = at - sz * 0.5;
	drawfill(at, sz, '0.018 0.032 0.062', 0.78, 0);
	drawfill(at, [u * 0.19, sz_y], col, 0.95, 0);
	UK_Text(at + [u * 0.55, u * 0.23], u, text, col, 1);
};

// The depth buffer clips the geometry, not HUD text. Don't pin labels on
// top of a wall. The bearing and distance in the side panel remain available.
float(vector point) TrickGuide_Clear =
{
	traceline(trg_eye, point, MOVE_NOMONSTERS, world);
	return !trace_startsolid && trace_fraction >= 1;
};

void(vector scr, float u) TrickGuide_Draw =
{
	local vector a, b, d, perp, middle, edge, tip;
	local float visible, step, margin, thick;
	local string text;
	trg_eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	middle = [scr_x * 0.5, scr_y * 0.5, 0];
	if (cltime < trui_hituntil)
		TrickGuide_Tag(middle - [0, 4.8 * u], sprintf("Cleared %.0f / %.0f", trui_done, trui_total), TRG_HIT, u);
	if (trui_state == TRUI_COMPLETE) return;
	step = trui_done + 1;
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
			if (TrickGuide_Clear(trui_preview)) TrickGuide_Tag(b - [0, 1.5*u], sprintf("Then %.0f", step + 1), TRG_LATER, u * 0.88);
	}
	text = sprintf("%s %.0f", step == trui_total ? "Finish" : (step == 1 ? "Start" : "Next"), step);
	if (visible)
	{
		if (TrickGuide_Clear(trui_goal))
			TrickGuide_Tag([bound(4*u, a_x, scr_x - 4*u), a_y < 4*u ? a_y + 1.6*u : a_y - 1.6*u, 0], text, TRG_GOAL, u);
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
