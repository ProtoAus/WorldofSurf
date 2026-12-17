.entity pg_blue, pg_orange, pg_visual;
entity pg_localwire, pg_accesswire, pg_wires;
void(entity wire) PG_ReadCrossSound;
.entity pg_nextwire, pg_handheld;
.float pg_slot, pg_kind, pg_received, pg_yaw, pg_pose, pg_canmove, pg_partial;
.vector pg_holderorg;
.float pg_fx_serial, pg_fx_phase, pg_fx_orange, pg_fx_ok;
.float pg_fx_starttime, pg_fx_endtime, pg_fx_duration;
.vector pg_fx_origin, pg_fx_target;
void(entity wire) PG_ReadShot;
.float pg_open_shader, pg_closed_shader, pg_expand_at, pg_link_shader, pg_linked;

#define PG_DRAW_BIAS 0.0625
#define PG_EXIT_CLIP_BIAS 0.25
#define PG_NEAR_MIN 0.025
vector portal_exitclip_normal;
float portal_exitclip_dist;
float pg_retail_ring, pg_retail_particles, pg_checked_assets, pg_asset_mounts;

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
};
#define PG_EXPAND_TIME 0.16

vector(vector org, vector ang) PG_ViewTransform =
{
	// Keep the eye on the exact portal transform. Clip the far wall in
	// the renderer, not by pushing the preview camera into the exit room.
	portal_exitclip_normal = self.lpd_fb;
	portal_exitclip_dist = self.lpd_ob * self.lpd_fb + PG_EXIT_CLIP_BIAS;
	return FS_PortalTransformView(org, ang) - self.lpd_fb * (LPD_EXITNUDGE + PG_DRAW_BIAS);
};

float() PG_Predraw =
{
	local vector eye;
	local float age, size;
	FS_PortalRegisterCvars();
	if (!cvar("vbsp_portal_render")) return PREDRAW_NEXT;
	eye = getproperty(VF_ORIGIN);
	if ((eye - self.origin) * self.lpd_fa <= 0 || !checkpvs(eye, self)) return PREDRAW_NEXT;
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
	local float orig, n;
	local vector eye, fwd;
	local entity d;
	if ((!pg_accesswire && (lpd_offertime != cltime || !lpd_nearhead)) || !cvar("vbsp_portal_render")) return 0;
	orig = getproperty(VF_MINDIST);
	if (orig <= PG_NEAR_MIN) return 0;
	eye = getproperty(VF_ORIGIN);
	n = orig;
	makevectors(getproperty(VF_ANGLES)); // final view, including visual kick
	fwd = v_forward;
	if (lpd_offertime == cltime && eye == lpd_offereye)
		for (d = lpd_nearhead; d; d = d.lpd_nearnext)
			n = PG_NearGate(d, eye, fwd, n, TRUE);
	if (pg_accesswire)
	{
		n = PG_NearGate(pg_accesswire.pg_blue, eye, fwd, n, FALSE);
		n = PG_NearGate(pg_accesswire.pg_orange, eye, fwd, n, FALSE);
	}
	if (n >= orig) return 0;
	setproperty(VF_MINDIST, n);
	return orig;
};

// The portal clips against the backing wall. Keep the local external
// mesh on the room side of it even when the *eye* is deep in the hole.
// Only the owner-visible pose moves, never the camera or collision.
vector(entity body) PG_BodyLift =
{
	local entity gate;
	local float i, depth, side, height;
	local vector d;
	if (!pg_accesswire || !cvar("vbsp_portal_render")) return '0 0 0';
	for (i = 0; i < 2; ++i)
	{
		gate = i ? pg_accesswire.pg_orange : pg_accesswire.pg_blue;
		if (!gate || !gate.lpd_ok || fabs(gate.lpd_fa_z) > 0.001) continue;
		d = body.origin - gate.origin;
		depth = d * gate.lpd_fa;
		if (depth < 0 || depth >= 13) continue;
		side = d * gate.lpd_ra / PG_HW;
		height = d * gate.lpd_ua / PG_HH;
		if (side*side + height*height < 1) return gate.lpd_fa * (13 - depth);
	}
	return '0 0 0';
};

void() PG_DrawBackOutlines =
{
	local vector eye, fwd;
	if (!pg_accesswire || !cvar("cl_portalgun_outline") || !cvar("vbsp_portal_render")) return;
	eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	fwd = v_forward;
	PG_BackOutline(pg_accesswire.pg_blue, eye, fwd);
	PG_BackOutline(pg_accesswire.pg_orange, eye, fwd);
};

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
	if (!vis.pg_open_shader || vis.pg_kind != retail)
	{
		vis.pg_kind = retail;
		color = orange ? "orange" : "blue";
		vis.pg_open_shader = shaderforname(retail ? strcat("ftesurf_pg_", color, "_open") : "ftesurf_pg_open_default");
		vis.pg_closed_shader = shaderforname(retail ? strcat("ftesurf_pg_", color, "_closed") : "ftesurf_pg_closed_default");
	}
	if (relocated) vis.pg_expand_at = cltime;
	p.angles = vis.angles = ang;
	makevectors(ang);
	normal = vis.lpd_fa = v_forward;
	vis.lpd_ra = v_right;
	vis.lpd_ua = v_up;
	extent = FS_PortalExtent(normal, v_right, v_up, PG_HW, PG_HH) + '1 1 1';
	setsize(vis, -extent, extent);
	setsize(p, -extent, extent);
	setorigin(vis, org + normal * PG_DRAW_BIAS);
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
	if (access) pg_accesswire = wire;
	else if (pg_accesswire == wire) pg_accesswire = world;
	PG_ReadCrossSound(wire);
	PG_ReadShot(wire);
	wire.pg_received = TRUE;
};

void(entity wire) PG_Remove =
{
	local entity e;
	if (pg_localwire == wire) pg_localwire = world;
	if (pg_accesswire == wire) pg_accesswire = world;
	if (pg_wires == wire) pg_wires = wire.pg_nextwire;
	else for (e = pg_wires; e; e = e.pg_nextwire)
		if (e.pg_nextwire == wire) { e.pg_nextwire = wire.pg_nextwire; break; }
	if (wire.pg_handheld) remove(wire.pg_handheld);
	PG_Free(wire.pg_blue);
	PG_Free(wire.pg_orange);
};
