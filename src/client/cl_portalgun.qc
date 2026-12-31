.entity pg_blue, pg_orange, pg_visual;
entity pg_localwire, pg_sharewire;   // own pair; the pair someone shared with you (P2466)
void(entity wire) PG_ReadCrossSound;
.entity pg_nextwire, pg_handheld;
.float pg_slot, pg_kind, pg_received, pg_yaw, pg_pose, pg_canmove, pg_partial;
.vector pg_holderorg;
.float pg_fx_serial, pg_fx_phase, pg_fx_orange, pg_fx_ok;
.float pg_fx_starttime, pg_fx_endtime, pg_fx_duration;
.vector pg_fx_origin, pg_fx_target;
void(entity wire) PG_ReadShot;

// P2466: the pairs that can carry you: 0 your own (when the server says it
// can), 1 the pair someone shared with you. world when there is none.
entity(float which) PG_Access =
{
	if (which) return pg_sharewire;
	if (pg_localwire && pg_localwire.pg_canmove) return pg_localwire;
	return world;
};
.float pg_open_shader, pg_closed_shader, pg_expand_at, pg_link_shader, pg_linked;
.float pg_ringorange;       // P2515: the ring's colour, for PG_Lost

// P2911: how far in front of its wall a portal is drawn: past paint, which lies up to 0.125 off it (cl_paint.qc), and
// never more than half the eye's own distance, so the eye reaches the wall before it could pass the drawn oval.
#define PG_DRAW_LIFT 0.1875
.float pg_lift;
.vector pg_wall;            // the oval's place on the wall itself
#define PG_EXIT_CLIP_BIAS 0.25
#define PG_NEAR_MIN 0.025
/*
  P2466: the seam in a body split by a gun portal. The near half shows only in
  front of the drawn oval (PG_DRAW_LIFT), and the portal view clips everything
  closer than PG_EXIT_CLIP_BIAS to the exit wall, so a band of the body about
  0.3 units deep was never drawn. Lift each half that far off its own wall and
  move the portal camera out by twice that: both cut faces are then drawn, and
  meet again in the image. Near the mouth both blend back to the exact view.
*/
#define PG_SEAM_LIFT (PG_EXIT_CLIP_BIAS + 0.03125)
vector portal_exitclip_normal;
float portal_exitclip_dist;
float pg_retail_ring, pg_retail_particles, pg_retail_reticle, pg_checked_assets, pg_asset_mounts;

// Pair identity follows the owner, not traversal permission. Sharing a pair
// must not recolour it or make it look like it belongs to the guest.
vector(float slot, float orange) PG_Color =
{
	local float palette;
	if (slot == player_localnum + 1) return orange ? '1 0.41 0.065' : '0.12 0.52 1';
	palette = (slot - 1) % 4;
	if (palette == 0) return orange ? '1 0.11 0.21' : '0.66 0.24 1';
	if (palette == 1) return orange ? '1 0.27 0.70' : '0.14 1 0.57';
	if (palette == 2) return orange ? '0.69 1 0.19' : '0.15 0.86 0.93';
	return orange ? '1 0.85 0.16' : '0.69 0.58 1';
};

float(string path) PG_HasAsset =
{
	local float file;
	file = fopen(path, FILE_READ);
	if (file < 0) return FALSE;
	fclose(file);
	return TRUE;
};

void() PG_Assets =
{
	if (pg_checked_assets && pg_asset_mounts == cvar("fs_portal_mounts")) return;
	pg_checked_assets = TRUE;
	pg_asset_mounts = cvar("fs_portal_mounts");
	pg_retail_ring = (PG_HasAsset("materials/models/portals/noise-blur-256x256.vtf") &&
		PG_HasAsset("materials/models/portals/portal-blue-color.vtf") && PG_HasAsset("materials/models/portals/portal-orange-color.vtf"));
	pg_retail_particles = (PG_HasAsset("materials/particle/particle_glow_01.vtf") && PG_HasAsset("materials/sprites/portalgun_effects.vtf"));
	pg_retail_reticle = PG_HasAsset("materials/sprites/hud/portal_crosshairs.vtf");
};
#define PG_EXPAND_TIME 0.16

// PG_SEAM_LIFT, fading to 0 over the last 16 units before the opening.
float(entity gate, vector eye) PG_SeamLift =
{
	return PG_SEAM_LIFT * bound(0, (fabs((eye - gate.origin) * gate.lpd_fa) - 4) / 12, 1);
};

vector(vector org, vector ang) PG_ViewTransform =
{
	// The exact portal transform at the mouth. Clip the far wall in the
	// renderer, not by pushing the preview camera into the exit room;
	// further out, move it by the two seam lifts (P2466).
	portal_exitclip_normal = self.lpd_fb;
	portal_exitclip_dist = self.lpd_ob * self.lpd_fb + PG_EXIT_CLIP_BIAS;
	return FS_PortalTransformView(org, ang) - self.lpd_fb * (LPD_EXITNUDGE + self.pg_lift - 2 * PG_SeamLift(self, org));
};

float() PG_Predraw =
{
	local vector eye;
	local float age, size;
	FS_PortalRegisterCvars();
	if (!cvar("vbsp_portal_render")) return PREDRAW_NEXT;
	eye = getproperty(VF_ORIGIN);
	age = (eye - self.pg_wall) * self.lpd_fa;
	if (age <= 0 || !checkpvs(eye, self)) return PREDRAW_NEXT;
	self.pg_lift = min(PG_DRAW_LIFT, age * 0.5);
	self.origin = self.pg_wall + self.lpd_fa * self.pg_lift;
	self.forceshader = self.lpd_ok ? self.pg_open_shader : (self.pg_linked ? self.pg_link_shader : self.pg_closed_shader);
	// Scale the oval in its own plane, not its camera normal or the movement hull.
	age = bound(0, (cltime - self.pg_expand_at) / PG_EXPAND_TIME, 1);
	size = 1 - 0.80 * (1-age) * (1-age) * (1-age);
	v_forward = self.lpd_fa;
	v_right = -PG_HW * size * self.lpd_ra;
	v_up = PG_HH * size * self.lpd_ua;
	return PREDRAW_AUTOADD;
};

void(entity p) PG_Free =
{
	if (!p) return;
	remove(p.pg_visual);
	remove(p);
};

void(vector a, vector b, vector eye, vector fwd, vector color, float alpha, float width) PG_BackLine =
{
	local float da, db;
	local vector start, finish, side;
	da = (a - eye) * fwd;
	db = (b - eye) * fwd;
	if (da < 12 && db < 12) return;
	if (da < 12) a = a + (b - a) * ((12 - da)/(db - da));
	if (db < 12) b = b + (a - b) * ((12 - db)/(da - db));
	start = project(a);
	finish = project(b);
	start_z = finish_z = 0;
	// FTE's drawline ignores width. Offset one faint and two inner strokes
	// along the screen-space perpendicular for a genuinely wider outline.
	side = normalize([start_y - finish_y, finish_x - start_x, 0]);
	drawline(1, start + side * width * 0.65, finish + side * width * 0.65, color, alpha * 0.33, 0);
	drawline(1, start - side * width * 0.65, finish - side * width * 0.65, color, alpha * 0.33, 0);
	drawline(1, start + side * 0.45, finish + side * 0.45, color, alpha, 0);
	drawline(1, start - side * 0.45, finish - side * 0.45, color, alpha, 0);
};

// A projected reverse-side silhouette. This has no scene camera and cannot
// reveal the contents of the far-side room. Skip segments behind the near plane.
void(entity p, vector eye, vector fwd) PG_BackOutline =
{
	local entity vis;
	local vector a, b, corner, dx, dy;
	local float k, t, sx, sy, alpha;
	if (!p || !p.pg_contact || !p.pg_visual) return;
	vis = p.pg_visual;
	if ((eye - vis.origin) * vis.lpd_fa >= 0 || vlen(eye - vis.origin) > 4096) return;
	alpha = 0.48 * bound(0.0, (4096 - vlen(eye - vis.origin)) / 1024, 1);
	b = vis.origin + PG_HW * vis.lpd_ra;
	for (k = 1; k <= 48; ++k)
	{
		t = k * 0.130899694;
		a = vis.origin + cos(t) * PG_HW * vis.lpd_ra + sin(t) * PG_HH * vis.lpd_ua;
		PG_BackLine(b, a, eye, fwd, vis.colormod, alpha, 2.4);
		b = a;
	}
	for (sx = -1; sx <= 1; sx += 2)
		for (sy = -1; sy <= 1; sy += 2)
		{
			dx = vis.lpd_ra * sx;
			dy = vis.lpd_ua * sy;
			corner = vis.origin + dx * (PG_HW + 7) + dy * (PG_HH + 7);
			PG_BackLine(corner, corner - dx * 15, eye, fwd, vis.colormod, alpha, 2.0);
			PG_BackLine(corner, corner - dy * 15, eye, fwd, vis.colormod, alpha, 2.0);
		}
};

float(entity gate, vector eye, vector fwd, float nearplane, float linked) PG_NearGate =
{
	local vector delta, rect, size, ray;
	local float depth, x, y, z, facing, i;
	if (!gate || !gate.lpd_ok) return nearplane;
	if (linked)
		delta = eye - gate.origin; // Already inside the expanded rectangle in Portal_Offer.
	else
	{
		if (!gate.pg_visual) return nearplane;
		delta = eye - gate.pg_visual.origin;
		x = (delta * gate.lpd_ra) / PG_HW;
		y = (delta * gate.lpd_ua) / PG_HH;
		if (x*x + y*y > 0.64) return nearplane;
	}
	depth = delta * gate.lpd_fa;
	if (depth <= 0 || depth > 24) return nearplane;
	// At a glancing angle the corner rays can hit the portal wall much
	// closer in view-space Z than the centre ray. Keep even those pixels
	// behind the first-person gun's depth band, without disabling the gun's
	// own depth test or affecting scenes away from the opening.
	facing = max(0, -(fwd * gate.lpd_fa));
	rect = getproperty(VF_MIN);
	size = getproperty(VF_SIZE);
	for (i = 0; i < 4; ++i)
	{
		ray = unproject([rect_x + ((i == 1 || i == 3) ? size_x : 0),
			rect_y + (i >= 2 ? size_y : 0), 0.5]) - eye;
		z = ray * fwd;
		if (z > 0.001) facing = max(facing, -(ray * gate.lpd_fa) / z);
	}
	if (facing <= 0.001) return nearplane;
	return min(nearplane, max(PG_NEAR_MIN, depth * 0.35 / facing));
};

// Keep the front quad and first-person weapon visible at the mouth.
// Scope the nearer clip plane to this first-person scene only.
float() PG_BeginNearView =
{
	local float orig, n, i;
	local vector eye, fwd;
	local entity d;
	if ((!PG_Access(0) && !PG_Access(1) && (lpd_offertime != cltime || !lpd_nearhead)) || !cvar("vbsp_portal_render")) return 0;
	orig = getproperty(VF_MINDIST);
	if (orig <= PG_NEAR_MIN) return 0;
	eye = getproperty(VF_ORIGIN);
	n = orig;
	makevectors(getproperty(VF_ANGLES)); // final view, including visual kick
	fwd = v_forward;
	if (lpd_offertime == cltime && eye == lpd_offereye)
		for (d = lpd_nearhead; d; d = d.lpd_nearnext)
			n = PG_NearGate(d, eye, fwd, n, TRUE);
	for (i = 0; i < 2; ++i)
		if (PG_Access(i))
		{
			n = PG_NearGate(PG_Access(i).pg_blue, eye, fwd, n, FALSE);
			n = PG_NearGate(PG_Access(i).pg_orange, eye, fwd, n, FALSE);
		}
	if (n >= orig) return 0;
	setproperty(VF_MINDIST, n);
	return orig;
};

// The ordinary chase box starts inside the backing wall for the last
// eight units. Keep its lateral extent but trim the wall-facing side of
// the sweep at the mouth, just as for the player. Never skip a solid hit.
float(entity gate, vector start, vector end, vector normal, float depth) PG_CameraSweep =
{
	local vector lo, hi;
	lo = '-8 -8 -8'; hi = '8 8 8';
	if (fabs(normal_x) > 0.99999)
	{
		if (normal_x > 0) lo_x = -min(depth, 8); else hi_x = min(depth, 8);
	}
	else if (fabs(normal_y) > 0.99999)
	{
		if (normal_y > 0) lo_y = -min(depth, 8); else hi_y = min(depth, 8);
	}
	else return FALSE;
	// Ignore just this SOLID_PORTAL trigger (it extends 1.25 into the room).
	tracebox(start, lo, hi, end, MOVE_NOMONSTERS, gate);
	return !trace_startsolid && !trace_allsolid;
};

float(entity gate, vector eye, vector dest) PG_ChaseArm =
{
	local vector a, b, edge, start, ang, fwd;
	local float near, far, dist, x, y;
	if (!gate || !gate.lpd_ok || gate.lpd_ua_z < 0.99999 || gate.lpd_ub_z < 0.99999) return FALSE;
	a = eye - gate.origin;
	b = dest - gate.origin;
	near = a * gate.lpd_fa;
	far = b * gate.lpd_fa;
	if (near < 0.03125 || min(near, far) >= 8) return FALSE;
	edge = a;
	if (far < 0) edge += (b - a) * (near / (near - far));
	x = fabs(edge * gate.lpd_ra) + 8;
	y = fabs(edge * gate.lpd_ua) + 8;
	if (x > gate.lpd_hw || y > gate.lpd_hh) return FALSE;
	if (gate.pg_visual && x*x/(PG_HW*PG_HW) + y*y/(PG_HH*PG_HH) > 1) return FALSE;
	ang = getproperty(VF_ANGLES);
	start = eye;
	if (far < 0)
	{
		// After the player crosses, the camera stays in the previous
		// room until the arm itself passes through the doorway.
		if (!PG_CameraSweep(gate, eye, gate.origin + edge + gate.lpd_fa * 0.0625, gate.lpd_fa, 0)) return FALSE;
		if (trace_fraction < 1) return FALSE;
		start = gate.lpd_ob + FS_PortalRotate(gate, edge) + gate.lpd_fb * 0.0625;
		dest = gate.lpd_ob + FS_PortalRotate(gate, b);
		if (!PG_CameraSweep(gate.lpd_dst, start, dest, gate.lpd_fb, 0)) return FALSE;
		eye = gate.lpd_ob + FS_PortalRotate(gate, a);
		dist = vlen(trace_endpos - eye);
		makevectors(ang);
		fwd = FS_PortalRotate(gate, v_forward);
		ang_y = vectoyaw(fwd);
	}
	else
	{
		if (!PG_CameraSweep(gate, eye, dest, gate.lpd_fa, max(0, min(near, far) - 0.0625))) return FALSE;
		dist = vlen(trace_endpos - eye);
	}
	if (dist < 26 || !surf_camera_view(start)) return FALSE;
	qp_livecamera_dist = dist;
	if (qp_freecam) ang = QP_FreecamLook(eye, trace_endpos);
	setproperty(VF_ORIGIN, trace_endpos);
	setproperty(VF_ANGLES, ang);
	return TRUE;
};

float(vector eye, vector dest) PG_ChaseView =
{
	local float i;
	if (!cvar("vbsp_portal_render")) return FALSE;
	for (i = 0; i < 2; ++i)
		if (PG_Access(i))
		{
			if (PG_ChaseArm(PG_Access(i).pg_blue, eye, dest)) return TRUE;
			if (PG_ChaseArm(PG_Access(i).pg_orange, eye, dest)) return TRUE;
		}
	return FALSE;
};

// P2439: keep the real pose, including its held prop. Submit the part
// behind the plane at the partner, in the same basis as the portal eye.
// Do not apply the movement clearance nudge to either half of the skin.
float(entity ent, vector src, vector normal, vector dst, vector x, vector y, vector z) addentity_portal = #0;

float(entity gate, vector centre) PG_InDoor =
{
	local vector d;
	local float depth;
	if (!gate || !gate.lpd_ok) return FALSE;
	d = centre - gate.origin;
	depth = d * gate.lpd_fa;
	return depth >= 0 && depth <= 32 && fabs(d * gate.lpd_ra) <= gate.lpd_hw && fabs(d * gate.lpd_ua) <= gate.lpd_hh;
};

// P2818: how far your own body is at least from the nearest map door, and where that was measured: until you have moved
// that far you are in none, and the walk over all of them can wait. Portal_Refresh and a new map clear it.
entity(float slot, vector centre) PG_BodyGate =
{
	local entity wire, gate;
	local float near;
	if ((!lpd_doors && !pg_wires) || !slot) return world;
	if (slot == player_localnum + 1)
	{
		// Your own pair and a shared one (P2466).
		wire = PG_Access(1);
		if (wire)
		{
			if (PG_InDoor(wire.pg_blue, centre)) return wire.pg_blue;
			if (PG_InDoor(wire.pg_orange, centre)) return wire.pg_orange;
		}
		wire = PG_Access(0);
	}
	else for (wire = pg_wires; wire; wire = wire.pg_nextwire)
		if (wire.pg_slot == slot) break;
	if (wire)
	{
		if (PG_InDoor(wire.pg_blue, centre)) return wire.pg_blue;
		if (PG_InDoor(wire.pg_orange, centre)) return wire.pg_orange;
	}
	if (slot != player_localnum + 1)
	{
		for (gate = lpd_doors; gate; gate = gate.lpd_nextdoor)
			if (PG_InDoor(gate, centre)) return gate;
		return world;
	}
	if (pg_clear > 0)
	if (vlen(centre - pg_clearat) < pg_clear) return world;
	pg_clear = 0;
	near = 1000000;
	for (gate = lpd_doors; gate; gate = gate.lpd_nextdoor)
	{
		if (PG_InDoor(gate, centre)) return gate;
		near = min(near, vlen(centre - gate.origin) - fabs(gate.lpd_hw) - fabs(gate.lpd_hh) - 33);	// open or not
	}
	pg_clearat = centre;
	pg_clear = near;
	return world;
};

// Carry the current step through an upright link. Only bridge two poses
// at its actual mouths and close in portal space. A respawn, unrelated
// teleport or rolled landing still resets the feet as before.
float(entity body, vector feet) PG_CarryPose =
{
	local entity gate;
	local vector prev;
	local float yaw;
	gate = PG_BodyGate(body == qp_self ? player_localnum + 1 : body.pb_slot, body.qp_prevorg + '0 0 24');
	if (!gate || gate.lpd_ua_z < 0.99999 || gate.lpd_ub_z < 0.99999) return FALSE;
	prev = gate.lpd_ob + FS_PortalRotate(gate, body.qp_prevorg - gate.origin);
	if (vlen(feet - prev) > 32 || (feet - gate.lpd_ob) * gate.lpd_fb < 0) return FALSE;
	body.qp_prevorg = prev;
	body.rm_plant_l = gate.lpd_ob + FS_PortalRotate(gate, body.rm_plant_l - gate.origin);
	body.rm_plant_r = gate.lpd_ob + FS_PortalRotate(gate, body.rm_plant_r - gate.origin);
	body.rm_drive = FS_PortalRotate(gate, body.rm_drive);
	body.rm_travel = FS_PortalRotate(gate, body.rm_travel);
	body.rm_flow = FS_PortalRotate(gate, body.rm_flow);
	body.rm_lag = FS_PortalRotate(gate, body.rm_lag);
	yaw = vectoyaw(FS_PortalRotate(gate, '1 0 0'));
	body.rm_heading = QP_SignedAngle(body.rm_heading + yaw);
	body.rm_turn_from = QP_SignedAngle(body.rm_turn_from + yaw);
	// The ground probes belong to the old room.
	body.rm_normal_l = body.rm_normal_r = '0 0 0';
	return TRUE;
};

float(entity modelent, entity body, float slot) PG_SplitBody =
{
	local entity gate;
	local vector org;
	local float lift, ok;
	if (!body || (!pg_wires && !lpd_doors)) return FALSE;
	gate = PG_BodyGate(slot, body.origin);
	if (!gate || !cvar("vbsp_portal_render") || !checkbuiltin(addentity_portal)) return FALSE;
	// P2466: lift both halves off their walls (PG_SEAM_LIFT). The cut stays on
	// the true plane in the body; only where each half is drawn moves.
	lift = 0;
	if (!strcmp(gate.classname, "portalgun_gate")) lift = PG_SeamLift(gate, getproperty(VF_ORIGIN));
	org = modelent.origin;
	modelent.origin = org + gate.lpd_fa * lift;
	ok = addentity_portal(modelent, gate.origin + gate.lpd_fa * lift, gate.lpd_fa, gate.lpd_ob + gate.lpd_fb * lift,
		FS_PortalRotate(gate, '1 0 0'), FS_PortalRotate(gate, '0 1 0'), FS_PortalRotate(gate, '0 0 1'));
	modelent.origin = org;
	return ok;
};

void(entity modelent, entity body, float slot) PG_AddBody =
{
	if (!PG_SplitBody(modelent, body, slot)) addentity(modelent);
};

void() PG_DrawBackOutlines =
{
	local vector eye, fwd;
	local float i;
	if (!cvar("cl_portalgun_outline") || !cvar("vbsp_portal_render")) return;
	eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	fwd = v_forward;
	for (i = 0; i < 2; ++i)
		if (PG_Access(i))
		{
			PG_BackOutline(PG_Access(i).pg_blue, eye, fwd);
			PG_BackOutline(PG_Access(i).pg_orange, eye, fwd);
		}
};

// CSQC_RendererRestarted: handles from before the restart name other shaders; PG_Read looks the rings up again.
void() PG_Lost =
{
	local entity vis;
	local string color;
	for (vis = find(world, classname, "portalgun_view"); vis; vis = find(vis, classname, "portalgun_view"))
	{	// at once: a portal that does not move gets no PG_Read to look them up again
		vis.pg_link_shader = shaderforname("ftesurf_pg_link_default");
		color = vis.pg_ringorange ? "orange" : "blue";
		vis.pg_open_shader = shaderforname(vis.pg_kind ? strcat("ftesurf_pg_", color, "_open") : "ftesurf_pg_open_default");
		vis.pg_closed_shader = shaderforname(vis.pg_kind ? strcat("ftesurf_pg_", color, "_closed") : "ftesurf_pg_closed_default");
	}
};

float pg_gatenew;       // P2981: one of this player's gates came or moved with the last update (cl_prederr.qc)

entity(entity p, float orange, float ownerslot, float mineslot) PG_Read =
{
	local vector org, ang, extent, normal;
	local entity vis;
	local string color;
	local float relocated, retail;
	if (!readbyte())
	{
		PG_Free(p);
		return world;
	}
	org_x = readfloat();
	org_y = readfloat();
	org_z = readfloat();
	ang_x = readfloat();
	ang_y = readfloat();
	ang_z = readfloat();
	relocated = (!p || p.origin != org || p.angles != ang);
	if (!p)
	{
		p = spawn();
		p.classname = "portalgun_gate";
		p.lpd_hw = PG_HW;
		p.lpd_hh = PG_HH;
		vis = p.pg_visual = spawn();
		vis.classname = "portalgun_view";
		precache_model("models/ftesurf_portalgun.obj");
		setmodel(vis, "models/ftesurf_portalgun.obj");
		vis.drawmask = MASK_ENGINE;
		vis.predraw = PG_Predraw;
		vis.renderflags = RF_USEAXIS | RF_NOSHADOW;
		vis.pg_link_shader = shaderforname("ftesurf_pg_link_default");
		if (cvar("developer"))
			print(sprintf("portalgun rim: owner %g endpoint %g tint %v\n", ownerslot, orange, PG_Color(ownerslot, orange)));
	}
	vis = p.pg_visual;
	vis.colormod = PG_Color(ownerslot, orange);
	// Retail gradients have baked blue/orange. Remote pairs need neutral rings.
	PG_Assets();
	retail = (ownerslot == player_localnum + 1 && pg_retail_ring);
	vis.pg_ringorange = orange;
	if (!vis.pg_open_shader || vis.pg_kind != retail)
	{
		vis.pg_kind = retail;
		color = orange ? "orange" : "blue";
		vis.pg_open_shader = shaderforname(retail ? strcat("ftesurf_pg_", color, "_open") : "ftesurf_pg_open_default");
		vis.pg_closed_shader = shaderforname(retail ? strcat("ftesurf_pg_", color, "_closed") : "ftesurf_pg_closed_default");
	}
	if (relocated) vis.pg_expand_at = cltime;
	if (relocated && mineslot) pg_gatenew = TRUE;
	p.angles = vis.angles = ang;
	makevectors(ang);
	normal = vis.lpd_fa = v_forward;
	vis.lpd_ra = v_right;
	vis.lpd_ua = v_up;
	extent = FS_PortalExtent(normal, v_right, v_up, PG_HW, PG_HH) + '1 1 1';
	setsize(vis, -extent, extent);
	setsize(p, -extent, extent);
	vis.pg_wall = org;
	vis.pg_lift = PG_DRAW_LIFT;
	setorigin(vis, org + normal * PG_DRAW_LIFT);
	p.pg_contact = mineslot;
	setorigin(p, org);
	return p;
};

void(entity p, entity partner, float linked) PG_Link =
{
	local entity vis;
	if (!p) return;
	p.lpd_ok = FALSE;
	if (linked) p.lpd_ok = FS_PortalSetup(p, partner);
	p.camera_transform = PG_MoveTransform;
	p.solid = (p.lpd_ok && p.pg_contact) ? SOLID_PORTAL : SOLID_NOT;
	setorigin(p, p.origin);
	vis = p.pg_visual;
	vis.lpd_ok = p.lpd_ok;
	vis.pg_linked = linked;
	vis.camera_transform = __NULL__;
	if (vis.lpd_ok)
	{
		vis.lpd_fb = p.lpd_fb;
		vis.lpd_rb = p.lpd_rb;
		vis.lpd_ub = p.lpd_ub;
		vis.lpd_ob = p.lpd_ob;
		vis.camera_transform = PG_ViewTransform;
	}
};

void(entity wire) PG_Net =
{
	local float slot, access, seat, linked;
	wire.pg_slot = readshort();
	wire.pg_kind = readbyte();
	access = readbyte();
	linked = readbyte();
	wire.pg_shelf = (linked & 2) != 0;
	linked = linked & 1;
	if (access && !checkextension("FTESURF_PORTAL_PRACTICE2")) access = 0;
	wire.pg_pose = readbyte();
	if (wire.pg_pose)
	{
		wire.pg_holderorg_x = readfloat();
		wire.pg_holderorg_y = readfloat();
		wire.pg_holderorg_z = readfloat();
		wire.pg_yaw = readfloat();
	}
	if (!wire.pg_received)
	{
		wire.pg_nextwire = pg_wires;
		pg_wires = wire;
		registercvar("cl_portalgun_outline", "1", CVAR_ARCHIVE);
	}
	slot = wire.pg_slot == player_localnum + 1 ? wire.pg_slot : 0;
	seat = access ? player_localnum + 1 : 0;
	wire.pg_blue = PG_Read(wire.pg_blue, FALSE, wire.pg_slot, seat);
	wire.pg_orange = PG_Read(wire.pg_orange, TRUE, wire.pg_slot, seat);
	if (wire.pg_blue) wire.pg_blue.pg_shelf = wire.pg_shelf;
	if (wire.pg_orange) wire.pg_orange.pg_shelf = wire.pg_shelf;
	PG_Link(wire.pg_blue, wire.pg_orange, linked);
	PG_Link(wire.pg_orange, wire.pg_blue, linked);
	if (linked && !access && (wire.pg_blue || wire.pg_orange) && (!wire.pg_blue || !wire.pg_orange) && !wire.pg_partial && cvar("developer"))
		print(sprintf("portalgun wire: owner %g linked rim only\n", wire.pg_slot));
	wire.pg_partial = (linked && (wire.pg_blue || wire.pg_orange) && (!wire.pg_blue || !wire.pg_orange));
	if ((!wire.pg_received || access != wire.pg_canmove) && cvar("developer"))
		print(sprintf("portalgun wire: owner %g traversal %g pose %g\n", wire.pg_slot, access, wire.pg_pose));
	wire.pg_canmove = access;
	if (slot) pg_localwire = wire;
	else if (access) pg_sharewire = wire;
	else if (pg_sharewire == wire) pg_sharewire = world;
	PG_ReadCrossSound(wire);
	PG_ReadShot(wire);
	wire.pg_received = TRUE;
};

void(entity wire) PG_Remove =
{
	local entity e;
	if (pg_localwire == wire) pg_localwire = world;
	if (pg_sharewire == wire) pg_sharewire = world;
	if (pg_wires == wire) pg_wires = wire.pg_nextwire;
	else for (e = pg_wires; e; e = e.pg_nextwire)
		if (e.pg_nextwire == wire) { e.pg_nextwire = wire.pg_nextwire; break; }
	if (wire.pg_handheld) remove(wire.pg_handheld);
	PG_Free(wire.pg_blue);
	PG_Free(wire.pg_orange);
};
