/*
  P2309: a Source map's prop_ragdoll flops limp to the ground as Source's does, unless it starts asleep (65536) or has
  motion disabled (16384). A client-side doll built from the model's .phy (skel_ragupdate "dollsource",
  FTESURF_SOURCE_RAGDOLL) in the client physics world the Quake ragdolls use; once still it sleeps and turns static,
  so a settled doll costs no physics. The server's rigid copy (sv_entities.qc, non-solid) is hidden by deltalisten
  while its doll stands in. Decorative only: nothing reaches the server, movement or a recording. cl_src_ragdoll 0,
  an older engine, a .phy with no ragdoll, a bodygroup or an unusable scale keep the posed model.
*/
#define SRD_MAX 64
#define SRD_ASLEEP 65536
#define SRD_NOMOTION 16384
float(float anyprefs) quake_player_physics_any = #0:quake_player_physics;

entity srd_list[SRD_MAX];
float srd_n, srd_ready, srd_settling, srd_lastt, srd_maxgap, srd_tries, srd_longn, srd_longt;
// srd_state: 0 waiting for the physics, 1 settling, 2 static, -1 posed (no doll: the server's copy is drawn)
.float srd_mi, srd_pose, srd_state, srd_born, srd_calm, srd_tag, srd_fmin, srd_fmax, srd_frames, srd_quiet;
.vector srd_spawn, srd_calmorg;

void(entity e) SrcDoll_Free =
{
	if (e.skeletonindex)
	{
		skel_ragupdate(e, "cleardoll", 0);
		skel_delete(e.skeletonindex);
		e.skeletonindex = 0;
	}
	if (e.srd_pose)
		skel_delete(e.srd_pose);
	e.srd_pose = 0;
};

void() SrcDoll_Reset =
{
	local float i;
	for (i = 0; i < srd_n; i += 1)
	{
		SrcDoll_Free(srd_list[i]);
		remove(srd_list[i]);
		srd_list[i] = world;
	}
	srd_n = srd_ready = srd_settling = srd_lastt = srd_maxgap = srd_tries = srd_longn = srd_longt = 0;
};

// The server's copy of a doll that stands in: drawn by nobody. Anything else of the model goes on to the lighting
// origin / tint callbacks, which this one replaces for these models (one callback per model).
float(float isnew) SrcDoll_Delta =
{
	local float k;
	local entity e;
	self.drawmask = 0;
	if (cvar("cl_src_ragdoll"))
	for (k = 0; k < srd_n; k += 1)
	{
		e = srd_list[k];
		if (e.srd_state > 0 && e.srd_mi == self.modelindex && vlen(self.origin - e.srd_spawn) < 4)
			return TRUE;
	}
	return LO_Delta(isnew);
};

// From CSQC_WorldLoaded after LO_Load, so this deltalisten is the one that stays.
void() SrcDoll_Load =
{
	local string tok, key, cn, mdl, ang;
	local vector org, rc;
	local float flags, skn, sc, mi, k, seen, fmin, fmax, body;
	local entity e;

	SrcDoll_Reset();
	Lump_Walk("", "prop_ragdoll prop_physics_ragdoll");
	while ((tok = getentitytoken()) != "")
	{
		if (tok != "{")
			continue;
		cn = mdl = ang = "";
		org = '0 0 0';
		rc = '255 255 255';
		flags = skn = body = fmin = fmax = 0;
		sc = 1;
		while ((key = getentitytoken()) != "" && key != "}")
		{
			tok = getentitytoken();
			key = strtolower(key);
			if (key == "classname") cn = tok;
			else if (key == "model") mdl = tok;
			else if (key == "origin") org = stov(tok);
			else if (key == "angles") ang = tok;
			else if (key == "spawnflags") flags = stof(tok);
			else if (key == "skin") skn = stof(tok);
			else if (key == "modelscale") sc = stof(tok);
			else if (key == "rendercolor") rc = stov(tok);
			else if (key == "fademindist") fmin = stof(tok);
			else if (key == "fademaxdist") fmax = stof(tok);
			else if (key == "body" || key == "setbodygroup") body = stof(tok);
		}
		if (cn != "prop_ragdoll" && cn != "prop_physics_ragdoll")
			continue;
		if ((flags & (SRD_ASLEEP | SRD_NOMOTION)) || mdl == "" || body || srd_n >= SRD_MAX)
			continue;
		if (sc <= 0) sc = 1;
		if (sc != 1 && (sc < 0.5 || sc > 2 || !checkbuiltin(skel_ragupdate_scaled)))
			continue;
		mi = getmodelindex(mdl, TRUE);
		if (mi <= 0)
			continue;                   // not precached by the server: not on the wire either
		e = spawn();
		e.srd_mi = mi;
		e.srd_spawn = org;
		e.angles = stov(ang);
		e.skin = skn;
		e.scale = sc;
		if (rc != '255 255 255' && rc != '0 0 0')
			e.colormod = rc * (1 / 255);
		e.srd_fmin = fmin;
		e.srd_fmax = fmax;
		seen = FALSE;
		for (k = 0; k < srd_n; k += 1)
			if (srd_list[k].srd_mi == mi)
				seen = TRUE;
		srd_list[srd_n] = e;
		srd_n += 1;
		if (!seen)
			deltalisten(mdl, SrcDoll_Delta, 0);
	}
	if (srd_n && cvar("developer"))
		print(sprintf("srcdoll: %g prop_ragdoll to simulate\n", srd_n));
};

// Instance one doll at its spawn pose. FALSE leaves it posed for good.
float(entity e) SrcDoll_Start =
{
	local vector a;
	local float ok;
	setmodelindex(e, e.srd_mi);
	a = e.angles;
	// a CSQC entity's mesh pitch/roll are flipped (r_meshpitch/r_meshroll -1); the server's copy of a Source model is not
	e.angles = [a_x * cvar("r_meshpitch"), a_y, a_z * cvar("r_meshroll")];
	setorigin(e, e.srd_spawn);
	e.srd_pose = skel_create(e.modelindex);
	e.skeletonindex = skel_create(e.modelindex, 1);
	if (!e.srd_pose || !e.skeletonindex || !skel_build(e.srd_pose, e, e.modelindex, 0, 0, 0))
		return FALSE;
	if (e.scale != 1) ok = skel_ragupdate_scaled(e, "dollsource interp", e.srd_pose);
	else ok = skel_ragupdate(e, "dollsource interp", e.srd_pose);
	if (!ok)
		return FALSE;
	e.srd_tag = gettagindex(e, "ValveBiped.Bip01_Pelvis");
	if (!e.srd_tag) e.srd_tag = gettagindex(e, "Bip01 Pelvis");
	if (!e.srd_tag) e.srd_tag = 1;
	e.srd_born = cltime;
	e.srd_frames = e.srd_quiet = 0;
	e.srd_calmorg = '0 0 0';
	return TRUE;
};

// Derive the bones from the bodies and keep the link point on the pelvis (rendering culls by it).
float(entity e) SrcDoll_Place =
{
	local vector c;
	if (!skel_ragupdate(e, "", e.srd_pose)) return FALSE;
	c = gettaginfo(e, e.srd_tag);
	if (vlen(c - e.origin) > 4)
	if (vlen(c - e.origin) < 4096)
	{
		setorigin(e, c);
		if (!skel_ragupdate(e, "", e.srd_pose)) return FALSE;
	}
	setsize(e, '-64 -64 -64' * e.scale, '64 64 64' * e.scale);
	return TRUE;
};

void() SrcDoll_Status =
{
	local float i, posed, settling, still;
	local entity e;
	posed = settling = still = 0;
	for (i = 0; i < srd_n; i += 1)
	{
		e = srd_list[i];
		if (e.srd_state < 0) posed += 1;
		else if (e.srd_state == 1) settling += 1;
		else if (e.srd_state == 2) still += 1;
	}
	print(sprintf("srcdoll: %g prop_ragdoll, ready %g, settling %g, static %g, posed %g\n", srd_n, srd_ready, settling, still, posed));
	print(sprintf("srcdoll: longest frame %.0f ms, %g frames over 250 ms (%.0f ms in all)\n", srd_maxgap * 1000, srd_longn, srd_longt * 1000));
	for (i = 0; i < srd_n; i += 1)
	{
		e = srd_list[i];
		print(sprintf("  %g %s state %g at %v (spawn %v)\n", i, modelnameforindex(e.srd_mi), e.srd_state, e.origin, e.srd_spawn));
	}
};

void(float visible) SrcDoll_Frame =
{
	local float i, d, fade;
	local entity e;
	local vector eye, c;

	d = gettime(1);
	if (srd_lastt && d - srd_lastt > srd_maxgap) srd_maxgap = d - srd_lastt;
	if (srd_lastt && d - srd_lastt > 0.25) { srd_longn += 1; srd_longt += d - srd_lastt; }
	srd_lastt = d;
	if (cvar("cl_src_ragdoll_status"))
	{
		cvar_set("cl_src_ragdoll_status", "0");
		SrcDoll_Status();
	}
	if (!srd_n)
		return;
	if (!cvar("cl_src_ragdoll"))
	{
		for (i = 0; i < srd_n; i += 1)
		{
			e = srd_list[i];
			SrcDoll_Free(e);
			if (e.srd_state > 0) e.srd_state = 0;
		}
		srd_ready = 0;
		return;
	}
	if (!srd_ready)
	{
		// Nested: QC's && would call the builtins on an engine without them. The physics call also loads Box3D;
		// it answers 0 until the client is active, so it is asked each frame, 600 times at most.
		srd_ready = -1;
		if (checkextension("FTESURF_SOURCE_RAGDOLL"))
		if (checkbuiltin(skel_ragupdate))
		if (srd_tries < 600)
			srd_ready = 0;
		if (srd_ready == 0)
		{
			srd_tries += 1;
			if (quake_player_physics_any(1))
				srd_ready = 1;
		}
		if (srd_ready < 0)
		{
			for (i = 0; i < srd_n; i += 1)
				srd_list[i].srd_state = -1;
			return;
		}
		if (!srd_ready)
			return;                     // the client world is not up yet: next frame
	}
	srd_settling = 0;
	eye = getproperty(VF_ORIGIN);
	for (i = 0; i < srd_n; i += 1)
	{
		e = srd_list[i];
		if (e.srd_state < 0)
			continue;
		if (!e.srd_state)
		{
			if (!SrcDoll_Start(e))
			{
				SrcDoll_Free(e);
				e.srd_state = -1;
				if (cvar("developer"))
					print(sprintf("srcdoll: %s has no ragdoll; posed\n", modelnameforindex(e.srd_mi)));
				continue;
			}
			e.srd_state = 1;
		}
		if (e.srd_state == 1)
		{
			if (!SrcDoll_Place(e))
			{
				SrcDoll_Free(e);
				e.srd_state = -1;
				continue;
			}
			srd_settling += 1;
			e.srd_frames += 1;
			// Still once the engine's consecutive physics poses are quiet and the pelvis has not moved half a unit
			// for 1 s and 30 frames; counted in frames too because the first step on a big map stalls the main
			// thread for seconds (Box3D building the map's collision) before anything has moved.
			c = gettaginfo(e, e.srd_tag);
			if (vlen(c - e.srd_calmorg) > 0.5 || !skel_ragupdate(e, "still", 0))
			{
				e.srd_calmorg = c;
				e.srd_calm = cltime;
				e.srd_quiet = 0;
			}
			else
				e.srd_quiet += 1;
			if ((e.srd_quiet >= 30 && cltime - e.srd_calm >= 1) || (e.srd_frames >= 2000 && cltime - e.srd_born >= 20))
			{
				skel_ragupdate(e, "sleep", 0);
				skel_ragupdate(e, "freeze", 0);
				e.srd_state = 2;
				if (cvar("developer"))
					print(sprintf("srcdoll: %s settled in %.1f s, %g frames, at %v\n", modelnameforindex(e.srd_mi), cltime - e.srd_born, e.srd_frames, e.origin));
			}
		}
		if (!visible)
			continue;
		e.alpha = 1;
		if (e.srd_fmax > 0)
		{
			d = vlen(e.origin - eye);
			if (d >= e.srd_fmax) continue;
			fade = 1;
			if (e.srd_fmin > 0 && e.srd_fmin < e.srd_fmax && d > e.srd_fmin)
				fade = (e.srd_fmax - d) / (e.srd_fmax - e.srd_fmin);
			e.alpha = bound(0.01, fade, 1);
		}
		if (Scene_InPVS(e, e.srd_state == 2))
			addentity(e);
	}
};
