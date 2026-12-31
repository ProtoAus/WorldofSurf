// Cosmetic transit and impact. The server publishes the ray endpoint and
// result; nothing here predicts a solid portal or plays an effect twice.
.float pg_audiocross;
void(entity wire) PG_ReadCrossSound =
{
	local float serial, actor, age, alt, vol, play;
	local string sample;
	serial = readbyte();
	actor = readshort();
	age = readfloat();
	if (!serial || serial == wire.pg_audiocross) return;
	wire.pg_audiocross = serial;
	if (age < 0 || age > 0.28)
	{
		if (actor == player_localnum + 1 && cvar("developer"))
			print(sprintf("portalgun traversal sound: ignored stale event %g (age %g)\n", serial, age));
		return;
	}
	alt = (serial % 2) == 0;
	vol = VM_Cvar("cl_weapon_sfx");
	if (vol <= 0) return;
	sample = wire.pg_kind == FS_WEAPON_PORTALGUN2 ?
		(alt ? "ftesurf/pg2/portal_exit_02.wav" : "ftesurf/pg2/portal_exit_01.wav") :
		(alt ? "player/portal_exit2.wav" : "player/portal_exit1.wav");
	if (actor == player_localnum + 1)
	{
		if (qp_camready) return;
		play = GA_Emit(sample, vol * 0.76);
		// Older Portal 2 addons did not include traversal assets.
		if (!play && wire.pg_kind == FS_WEAPON_PORTALGUN2)
			play = GA_Emit(alt ? "player/portal_exit2.wav" : "player/portal_exit1.wav", vol * 0.76);
		if (cvar("developer")) print(sprintf("portalgun traversal sound: %g played %g\n", serial, play));
	}
	else if (wire.pg_pose && actor == wire.pg_slot && GA_Exists(sample))
		pointsound(wire.pg_holderorg + '0 0 24', sample, vol * 0.70, ATTN_NORM);
};

void(entity wire) PG_ReadShot =
{
	local float seq, phase, orange, placed, duration, elapsed;
	local string sample;
	local vector origin, target, a, f, r, u;
	seq = readbyte(); phase = readbyte(); orange = readbyte(); placed = readbyte();
	duration = readfloat(); elapsed = readfloat();
	origin_x = readfloat(); origin_y = readfloat(); origin_z = readfloat();
	target_x = readfloat(); target_y = readfloat(); target_z = readfloat();
	if (!seq || !phase || elapsed > 0.49) { wire.pg_fx_phase = 0; return; }
	if (wire.pg_fx_serial != seq)
	{
		wire.pg_fx_serial = seq;
		wire.pg_fx_starttime = cltime;
		wire.pg_fx_endtime = 0;
		wire.pg_fx_orange = orange;
		wire.pg_fx_duration = bound(0.015, duration, 0.12);
		wire.pg_fx_target = target;
		// Muzzle in world-space, slightly down/right of the eye so the
		// tracer converges on the crosshair rather than starting in it.
		a = vectoangles(normalize(target - origin));
		a_x = -a_x;
		makevectors(a);
		f = v_forward; r = v_right; u = v_up;
		wire.pg_fx_origin = origin + f * 12 + r * (cvar("cl_viewweapon_left") ? -7 : 7) - u * 7;
		if (wire != pg_localwire) wire.pg_fx_origin = origin + f * 24 + r * 11 - u * 30;
		else if (wp_ready && PG_IsWeapon(wp_weapon) && wp_muzzletag > 0)
		{
			// Render-view-relative model, including its authored muzzle bone.
			a = WP_MuzzlePoint();
			if (vlen(a) < 55 && (target - origin) * f > a_x + 8)
				wire.pg_fx_origin = origin + f * a_x - r * a_y + u * a_z;
		}
		if (phase == 1 && cvar("developer")) print(sprintf("portalgun FX: travel serial %g orange %g\n", seq, orange));
	}
	if (phase == 2 && !wire.pg_fx_endtime)
	{
		wire.pg_fx_endtime = cltime;
		wire.pg_fx_ok = placed;
		wire.pg_fx_target = target;
		if (placed && elapsed < 0.25)
		{
			sample = wire.pg_kind == FS_WEAPON_PORTALGUN2 ? "ftesurf/pg2/portal_open1.wav" : "weapons/portalgun/portal_open1.wav";
			if (wire == pg_localwire) GA_Emit(sample, VM_Cvar("cl_weapon_sfx") * 0.65);
			else pointsound(target, sample, VM_Cvar("cl_weapon_sfx") * 0.6, ATTN_NORM);
		}
		if (cvar("developer")) print(sprintf("portalgun FX: burst serial %g orange %g placed %g\n", seq, orange, placed));
	}
	wire.pg_fx_phase = phase;
};

void(string tex, vector org, vector r, vector u, vector rgb, float alpha) PG_Sprite =
{
	PG_Assets();
	R_BeginPolygon(pg_retail_particles ? tex : "ftesurf_pg_sprite_default", DRAWFLAG_ADD | DRAWFLAG_TWOSIDED);
	R_PolygonVertex(org - r - u, '0 1 0', rgb, alpha);
	R_PolygonVertex(org + r - u, '1 1 0', rgb, alpha);
	R_PolygonVertex(org + r + u, '1 0 0', rgb, alpha);
	R_PolygonVertex(org - r + u, '0 0 0', rgb, alpha);
	R_EndPolygon();
};

// Camera-facing textured strand. Stretch the original rope detail along each
// segment; retain the round sprite for the glow at its head.
void(string tex, vector a, vector b, vector eye, float width, vector rgb, float alpha) PG_Strand =
{
	local vector side;
	side = normalize(crossproduct(b - a, eye - (a + b) * 0.5)) * width;
	if (side == '0 0 0') return;
	PG_Assets();
	R_BeginPolygon(pg_retail_particles ? tex : "ftesurf_pg_strand_default", DRAWFLAG_ADD | DRAWFLAG_TWOSIDED);
	R_PolygonVertex(a - side, '0 0 0', rgb, alpha * 0.4);
	R_PolygonVertex(a + side, '1 0 0', rgb, alpha * 0.4);
	R_PolygonVertex(b + side, '1 1 0', rgb, alpha);
	R_PolygonVertex(b - side, '0 1 0', rgb, alpha);
	R_EndPolygon();
};

void(entity e) PG_DrawShot =
{
	local vector rgb, r, u, aim, point, org, goal, tangent, binormal, spark, eye, prev, lift;
	local float i, j, age, pct, angle, n, life, alpha, spread, tailstep;
	local entity gate;
	local string tex;
	if (!e.pg_fx_phase) return;
	age = cltime - e.pg_fx_starttime;
	if (age < 0 || age > 1.0) return;
	makevectors(getproperty(VF_ANGLES));
	r = v_right; u = v_up;
	eye = getproperty(VF_ORIGIN);
	rgb = PG_Color(e.pg_slot, e.pg_fx_orange);
	org = e.pg_fx_origin; goal = e.pg_fx_target;
	aim = normalize(goal - org);
	tex = "ftesurf_pg_core";
	if (e == pg_localwire) tex = e.pg_fx_orange ? "ftesurf_pg_orange_sprite" : "ftesurf_pg_blue_sprite";
	if (age < 0.105)
	{
		alpha = (1 - age / 0.105) * 0.82;
		PG_Sprite("ftesurf_pg_charge", org, r * (4 + age * 26), u * (4 + age * 26), rgb, alpha);
		PG_Sprite("ftesurf_pg_muzzle", org, r * 2.6, u * 2.6, '1 1 1', alpha);
	}
	if (e.pg_fx_phase == 1)
	{
		pct = bound(0, age / e.pg_fx_duration, 0.99);
		point = org + (goal - org) * pct;
		PG_Sprite("ftesurf_pg_core", point, r * 5.5, u * 5.5, rgb, 0.94);
		PG_Sprite("ftesurf_pg_core", point, r * 2.2, u * 2.2, '1 1 1', 0.9);
		tangent = normalize(crossproduct(aim, u));
		if (tangent == '0 0 0') tangent = r;
		binormal = crossproduct(aim, tangent);
		tailstep = min(0.041, 68 / max(1, vlen(goal - org)));
		for (j = 0; j < 3; ++j)
		{
			prev = point;
			for (i = 1; i <= 10; ++i)
			{
				n = pct - i * tailstep;
				if (n < 0) break;
				angle = j * 2.0944 + age * 21 - i * 0.62;
				spread = sin(i * 0.22) * (2.3 + 0.42 * i);
				spark = org + (goal - org) * n + (tangent * cos(angle) + binormal * sin(angle)) * spread;
				PG_Strand("ftesurf_pg_fiber", spark, prev, eye, 0.6 + (10-i)*0.09, rgb, (11-i)*0.075);
				if (j == 0 && i % 3 == 1)
					PG_Sprite(tex, spark, r * 3.6, u * 3.6, e == pg_localwire ? '1 1 1' : rgb, (11-i)*0.042);
				prev = spark;
			}
		}
		return;
	}
	life = e.pg_fx_ok ? 0.47 : 0.2;
	pct = (cltime - e.pg_fx_endtime) / life;
	if (pct < 0 || pct >= 1) return;
	point = goal - aim * 4;
	PG_Sprite("ftesurf_pg_charge", point, r * (8 + 26 * pct), u * (8 + 26 * pct), rgb, (1 - pct) * (1 - pct));
	gate = e.pg_fx_orange ? e.pg_orange : e.pg_blue;
	if (e.pg_fx_ok && gate)
	{
		// Source's success effect is a ring of short streaks in the plane
		// of the new portal, not a camera-facing spray of round dots.
		for (i = 0; i < 24; ++i)
		{
			angle = i * 2.39996;
			lift = gate.pg_visual.lpd_ra * (PG_HW * cos(angle)) + gate.pg_visual.lpd_ua * (PG_HH * sin(angle));
			n = min(0.99, 0.46 + pct * 0.57 + (i % 4) * 0.023);
			spark = goal + lift * n + gate.pg_visual.lpd_fa * (3 + 8 * pct);
			PG_Strand("ftesurf_pg_spark", spark - normalize(lift) * 7, spark, eye, 1.3, rgb, (1-pct) * 0.82);
		}
	}
};

void(entity e) PG_DrawHeld =
{
	local entity body, gun;
	local vector org, ang, eye;
	local float active;
	if (!PG_IsWeapon(e.pg_kind) || !e.pg_slot || e == pg_localwire || pb_hideothers || e.pg_slot == spc_hideslot)
		return;
	// P2466: Body_Find takes the 0-based slot; pg_slot is the edict number.
	// With slot + 1 this found no body (or the next player's), so a second,
	// built-in gun floated at the 15 Hz pose beside the robot's own prop.
	body = Body_Find(e.pg_slot - 1);
	// The articulated body submits its own prop, including the built-in
	// fallback. Don't float another one next to a hidden or crashed robot.
	if (body && body.pb_n && qp_ragman && rm_articulated && cvar("cl_ragdoll_gear")) return;
	if (body && body.pb_n)
	{
		org = body.pb_rorg;
		ang = [0, body.pb_rang_y, 0];
	}
	else
	{
		// No streamed body: the engine's own interpolated player, not the pose.
		active = getentity(e.pg_slot, GE_ACTIVE);
		if (!active) return;
		org = getentity(e.pg_slot, GE_ORIGIN);
		ang = [0, e.pg_yaw, 0];
	}
	eye = getproperty(VF_ORIGIN);
	if (vlen(eye - org) < 20 || vlen(eye - org) > 4096) return;
	gun = e.pg_handheld;
	if (!gun)
	{
		gun = e.pg_handheld = spawn();
		precache_model("models/ftesurf_portalgun_held.obj");
		setmodel(gun, "models/ftesurf_portalgun_held.obj");
		gun.solid = SOLID_NOT;
		gun.renderflags = RF_NOSHADOW;
		gun.effects = EF_FULLBRIGHT;
		if (cvar("developer")) print(sprintf("portalgun held: slot %g kind %g\n", e.pg_slot, e.pg_kind));
	}
	gun.angles = ang;
	makevectors(ang);
	setorigin(gun, org + v_forward * 13 + v_right * 11 + '0 0 18');
	if (checkpvs(eye, gun)) PG_AddBody(gun, body, e.pg_slot);
};

void() PG_FXFrame =
{
	local entity e;
	for (e = pg_wires; e; e = e.pg_nextwire)
	{
		PG_DrawShot(e);
		PG_DrawHeld(e);
	}
};

// Your own body in portals, mirrors and the Surf chase camera. Display only.
entity pg_self;
void(float chase) PG_SelfFrame =
{
	local string mdl;
	local vector feet;
	if (!chase)
	{
		// A linked pair that can carry you, your own or a shared one (P2466).
		if (!(PG_Access(0).pg_blue.lpd_ok || PG_Access(1).pg_blue.lpd_ok)) return;
	}
	if (pmove_org == '0 0 0' || rec_gh_on || rec_wt_on || rw_on) return;
	if (Spec_Active() || !LT_StatsAreMine()) return;
	if (!pg_self)
	{
		pg_self = spawn();
		pg_self.solid = SOLID_NOT;
	}
	mdl = Ghost_Model();
	if (strcmp(pg_self.model, mdl)) setmodel(pg_self, mdl);
	feet = QP_Feet(pmove_org, getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED);
	setorigin(pg_self, feet);
	pg_self.angles = getproperty(VF_CL_VIEWANGLES);
	pg_self.angles_x = pg_self.angles_z = 0;
	pg_self.alpha = 1;
	Av_GhostDress(pg_self);
	pg_self.renderflags = RF_EXTERNALMODEL;
	PG_AddBody(pg_self, pg_self, player_localnum + 1);
};

void(vector scr, float cell, vector tint, float alpha) PG_ReticleCell =
{
	local float px, x, y, w, h, dx, dy;
	px = bound(19, scr_y * 0.044, 50) * bound(0.5, cvar("cl_portalgun_reticle_scale"), 2.0) / 64;
	dx = dy = 0;
	if (cell == 4)
	{
		// Tight, symmetric crop around the atlas's hollow centre mark.
		x = 202; y = 23; w = 13; h = 18;
	}
	else
	{
		// Keep the crescent's native aspect ratio and skip the cell dividers.
		x = cell * 48 + 2; y = 0; w = 44; h = 64;
		// Nest the arcs into one upright oval, blue high and orange low.
		dx = (cell % 2 ? 1 : -1) * 3 * px;
		dy = (cell % 2 ? 1 : -1) * 9 * px;
	}
	drawsubpic([rint((scr_x - w*px) * 0.5 + dx), rint((scr_y - h*px) * 0.5 + dy), 0], [w*px, h*px, 0],
	           "ftesurf_pg_reticle", [x / 256, y / 64, 0], [w / 256, h / 64, 0], tint, alpha, 0);
};

float(vector scr) PG_Reticle =
{
	local float blue, orange;
	if (!PG_IsWeapon(VM_Weapon())) return FALSE;
	// A material drawn before Portal is mounted keeps the missing texture. Until then, or without Portal: the usual crosshair.
	PG_Assets();
	if (!pg_retail_reticle) return FALSE;
	blue = orange = FALSE;
	if (pg_localwire)
	{
		blue = pg_localwire.pg_blue != world;
		orange = pg_localwire.pg_orange != world;
	}
	PG_ReticleCell(scr, blue ? 2 : 0, PG_Color(player_localnum + 1, FALSE), blue ? 1 : 0.75);
	PG_ReticleCell(scr, orange ? 3 : 1, PG_Color(player_localnum + 1, TRUE), orange ? 1 : 0.75);
	PG_ReticleCell(scr, 4, '1 1 1', 0.9);
	return TRUE;
};
