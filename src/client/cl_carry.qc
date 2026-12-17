// P2412. Only render state. All models come from the viewer's mounts (or
// the original portal stand-in); no server/model string becomes a path.
entity rm_prop;
float rm_models[8], rm_retry[8], rm_mountasked, rm_mountstate;
#define RM_BUILTIN 7
void() RM_ClearProps =
{
	local float i;
	if (rm_prop) remove(rm_prop);
	rm_prop = world;
	rm_mountasked = rm_mountstate = 0;
	for (i = 0; i < 8; i += 1) rm_models[i] = rm_retry[i] = 0;
};

float(float id, string root, float pack, string request) RM_WorldModel =
{
	local string mdl;
	if (rm_models[id]) return rm_models[id];
	if (cltime < rm_retry[id]) return 0;
	if (id != RM_BUILTIN)
	if (!WP_PortalAssets(root))
	{
		// A missing model index is sticky. Probe the complete mesh first,
		// and share a single mount request per installed game, not per body.
		rm_retry[id] = cltime + 5;
		if (!(rm_mountasked & pack) && !(rm_mountstate & pack))
		{
			rm_mountasked |= pack;
			localcmd(request);
		}
		return 0;
	}
	if (!rm_prop) rm_prop = spawn();
	mdl = id == RM_BUILTIN ? "models/ftesurf_portalgun_held.obj" : strcat(root, ".mdl");
	precache_model(mdl);
	setmodel(rm_prop, mdl);
	rm_models[id] = rm_prop.modelindex;
	rm_retry[id] = cltime + 5;
	if (cvar("developer")) print(sprintf("robot prop: %s index %g\n", mdl, rm_models[id]));
	return rm_models[id];
};

float(float w, float legacy) RM_PropModel =
{
	local float state, i, result;
	state = cvar("fs_portal_mounts");
	if (cvar("fs_css_weapon_assets")) state |= 4;
	if (cvar("fs_legacy_viewmodels")) state |= 8;
	if (rm_mountstate != state)
	{
		rm_mountstate = state;
		for (i = 0; i < 7; i += 1) rm_retry[i] = 0;
	}
	if (w == FS_WEAPON_GLOCK) return RM_WorldModel(0, "models/ftesurf/css/w_pist_glock18", 4, "fs_css_weapon_mount\n");
	if (w == FS_WEAPON_USP) return RM_WorldModel(1, "models/ftesurf/css/w_pist_usp", 4, "fs_css_weapon_mount\n");
	if (w == FS_WEAPON_SCOUT) return RM_WorldModel(2, "models/ftesurf/css/w_snip_scout", 4, "fs_css_weapon_mount\n");
	if (w == FS_WEAPON_KNIFE)
	{
		if (legacy)
		{
			result = RM_WorldModel(3, "models/ftesurf/legacy/w_knife", 8, "fs_knife_mount\n");
			if (result) return result;
		}
		return RM_WorldModel(4, "models/ftesurf/css/w_knife_t", 4, "fs_css_weapon_mount\n");
	}
	if (w == FS_WEAPON_PORTALGUN) result = RM_WorldModel(5, "models/ftesurf/pg1/w_portalgun", 1, "fs_portal_mount\n");
	else if (w == FS_WEAPON_PORTALGUN2) result = RM_WorldModel(6, "models/ftesurf/pg2/w_portalgun", 2, "fs_portal2_mount\n");
	else return 0;
	if (result) return result;
	return RM_WorldModel(RM_BUILTIN, "", 0, "");
};

void(entity e, float visible) RM_Equip =
{
	local float w, held, last, localbody;
	e.rm_support = e.rm_propmi = 0;
	last = e.rm_held;
	e.rm_held = 0;
	if (!visible || e.rm_tail || !e.colormap || !cvar("cl_ragdoll_gear"))
	{
		e.rm_holdwire = e.rm_reloadat = e.rm_flash = 0;
		return;
	}
	localbody = (e == qp_self || e == qp_ghost);
	held = stof(getplayerkeyvalue(e.colormap - 1, "*held"));
	w = held & 63;
	if (localbody) w = getstatf(STAT_ACTIVEWEAPON);
	if (last != w) e.rm_reloadat = e.rm_flash = 0;
	else if ((held & 63) == w && (e.rm_holdwire & 63) == w && floor(held / 128) != floor(e.rm_holdwire / 128))
	{
		// An initial snapshot (including re-entry to the PVS) is not a gesture.
		if (VM_ReloadTime(w) && cltime > e.qp_shotat + 0.1)
		{
			e.rm_reloadat = cltime;
			if (cvar("developer")) print(sprintf("robot reload: slot %g type %g duration %.3f\n", e.colormap, w, VM_ReloadTime(w)));
		}
	}
	e.rm_holdwire = held;
	if (!w) return;
	e.rm_legacy = (w == FS_WEAPON_KNIFE && (held & 64));
	if (localbody && w == FS_WEAPON_KNIFE) e.rm_legacy = KCAT_LocalKnife() != 0;
	e.rm_propmi = RM_PropModel(w, e.rm_legacy);
	if (e.rm_propmi) e.rm_held = w;
	if (w == FS_WEAPON_KNIFE && e.rm_propmi != rm_models[3]) e.rm_legacy = FALSE;
};

// Short anticipation and impulse followed by the long authored recovery.
float(float t, float peak) RM_Pulse =
{
	if (t <= 0 || t >= 1) return 0;
	if (t < peak) return RM_Ease(t / peak);
	return 1 - RM_Ease((t - peak) / (1 - peak));
};

void(entity e, float pitch) RM_Grip =
{
	local float w, skel, age, duration, recoil, reload, reach, swing, yaw, two, cycle, assist, hand;
	local vector a, b, grip, goal, f, u, side, palm, support, centre;
	local float steep, lower, reachlimit;
	w = e.rm_held;
	recoil = reload = swing = yaw = cycle = assist = 0;
	skel = e.skeletonindex;
	two = (PG_IsWeapon(w) || w == FS_WEAPON_SCOUT);
	a = skel_get_boneabs(skel, rm_arm + 3);
	b = skel_get_boneabs(skel, rm_arm);
	if (e.rm_reloadat)
	{
		duration = VM_ReloadTime(w);
		if (!duration || cltime >= e.rm_reloadat + duration) e.rm_reloadat = 0;
		else
		{
			cycle = (cltime - e.rm_reloadat) / duration;
			reload = RM_Pulse(cycle, 0.4);
			assist = RM_Ease(cycle * 6) * RM_Ease((1 - cycle) * 6);
		}
	}
	if (e.qp_weapon == w && e.qp_shotat && !e.rm_reloadat)
	{
		age = max(0, cltime - e.qp_shotat);
		if (w == FS_WEAPON_KNIFE)
		{
			duration = e.rm_legacy ? 1.167 : (e.rm_alt ? 1.5 : 1.182);
			swing = RM_Pulse(age / duration, e.rm_alt ? 0.22 : 0.17);
			if (!e.rm_alt) yaw = (e.qp_serial & 1 ? 1 : -1) * (58 * swing - 27 * RM_Pulse(age / duration, 0.045));
		}
		else
		{
			duration = 0.5;
			if (w == FS_WEAPON_SCOUT) duration = 1.286;
			else if (w == FS_WEAPON_USP) duration = 1;
			else if (e.qp_shotcount == 3)
			{
				age -= min(2, floor(age / 0.06)) * 0.06;
				duration = 0.63;
			}
			recoil = RM_Pulse(age / duration, 0.035 / duration);
			recoil *= recoil * recoil;
		}
	}
	// Solve in body space. Carry the prop from the achieved palm (not the
	// requested target); the left hand can release it on a left-side bank.
	pitch += 25 * reload - 6 * recoil;
	if (w == FS_WEAPON_KNIFE) pitch += 24 - 31 * swing;
	yaw += 16 * reload;
	makevectors([pitch, yaw, -24 * reload]);
	f = v_forward; u = v_up; side = -v_right;
	reach = two ? 8 : 16;
	if (w == FS_WEAPON_KNIFE) reach = 12 + 9 * swing;
	// Rotate the prop about the wrist, not the wrist about the shoulder.
	// At full pitch the old -up term pushed the grip *behind* the chest.
	// Keep a shelf in front of the rib cage, even when the spine twists.
	centre = (a + b) * 0.5;
	steep = f_z * f_z;
	lower = max(0, -f_z);
	grip = a + (b - a) * (two ? 0.17 : (w == FS_WEAPON_KNIFE ? 0.15 : 0.105 + 0.21 * assist));
	grip += f * (reach - 2.5 * recoil - 5 * reload) - u * (3 + 2 * reload);
	if (w != FS_WEAPON_KNIFE)
	{
		grip_x = max(grip_x, centre_x + 8.5 + 3.5 * steep);
		grip_y = min(grip_y, centre_y - (two ? 7.5 : 8) + 3 * assist);
		grip_z += steep * (centre_z - 2 - 2 * lower - grip_z);
		if (w == FS_WEAPON_SCOUT) grip += [2.5 * lower, -1.25 * lower, -2 * lower];
	}
	RM_Limb(skel, rm_arm + 3, qp_chest, 11, grip, [-0.5, -0.7, -1]);
	RM_Rotate(skel, rm_arm + 5, rm_arm + 4, f, u);
	grip = skel_get_boneabs(skel, rm_arm + 5);
	e.rm_grip = grip;
	e.rm_point = [pitch, e.angles_y + yaw, -24 * reload];
	hand = two ? 1 : assist;
	if (!hand) return;
	e.rm_support = TRUE;
	// Keep the support contact reachable instead of stretching the left
	// elbow into a straight line when aiming down. Slide along the foregrip.
	support = side * 4 - u * (1 + 6 * RM_Pulse(cycle, 0.44));
	goal = grip + support - b;
	reachlimit = sqrt(max(0, 21.8 * 21.8 - goal * goal + (goal * f) * (goal * f))) - goal * f;
	goal = grip + support + f * min(8 - 6 * assist, max(3, reachlimit));
	palm = skel_get_boneabs(skel, rm_arm + 2);
	RM_Limb(skel, rm_arm, qp_chest, 11, palm + (goal - palm) * hand, [-0.45, 0.7, -1]);
};

void(entity e) RM_ShowProp =
{
	local float w, size, len;
	local vector savef, saver, saveu, pos, f, l, u, x, y, z, offset;
	if (!qp_ragman || !rm_articulated || !e.rm_held || !e.rm_propmi || !rm_prop || e.rm_tail) return;
	w = e.rm_held;
	savef = v_forward; saver = v_right; saveu = v_up;
	makevectors(e.angles);
	size = e.scale;
	pos = e.origin + size * (v_forward * e.rm_grip_x - v_right * e.rm_grip_y + v_up * e.rm_grip_z);
	makevectors(e.rm_point);
	f = v_forward; l = -v_right; u = v_up;
	// The CSS guns face -Y; the portal props use opposite Z axes. Never
	// mirror a mesh. RF_USEAXIS takes scale from the three basis vectors.
	x = l; y = -f; z = u;
	offset = '-1.5 0 0'; len = 9;
	if (w == FS_WEAPON_SCOUT) { offset = '1 0 0'; len = 33; }
	else if (w == FS_WEAPON_KNIFE) { x = l; y = u; z = f; offset = '1 0 5'; }
	else if (PG_IsWeapon(w))
	{
		len = 23;
		if (e.rm_propmi == rm_models[RM_BUILTIN]) { x = f; y = l; z = u; offset = '4 0 3'; len = 18; }
		else if (w == FS_WEAPON_PORTALGUN) { x = l; y = -u; z = -f; offset = '0 1 3'; }
		else { x = l; y = u; z = f; offset = '0 0 1'; }
	}
	e.rm_proptip = pos + (f * len + u * 4) * size;
	setmodelindex(rm_prop, e.rm_propmi);
	rm_prop.alpha = e.alpha;
	rm_prop.renderflags = RF_USEAXIS | (e.renderflags & RF_EXTERNALMODEL);
	setorigin(rm_prop, pos + size * (f * offset_x + l * offset_y + u * offset_z));
	v_forward = x * size; v_right = -y * size; v_up = z * size;
	addentity(rm_prop);
	if (cltime < e.rm_flash && w == e.qp_weapon)
	{
		makevectors(getproperty(VF_ANGLES));
		RM_SparkEdge(e.rm_proptip, e.rm_proptip + f * 6, v_right * 2, 1);
		RM_SparkEdge(e.rm_proptip, e.rm_proptip + f * 6, v_up * 2, 1);
	}
	v_forward = savef; v_right = saver; v_up = saveu;
};

// Approximate visual wall feedback on a confirmed event only. No gameplay
// trace results or hit claims travel back to the server. Portal has its own FX.
void(entity e, vector look, float volume) RM_ShotFX =
{
	local float knife, reach, w;
	local vector eye, savef, saver, saveu;
	local string sample;
	w = e.qp_weapon;
	if (PG_IsWeapon(w)) return;
	knife = w == FS_WEAPON_KNIFE;
	if (knife && e.qp_mode)
	{
		sample = e.rm_alt ? "weapons/knife/knife_stab.wav" : "weapons/knife/knife_hit1.wav";
		if (volume) if (QP_Exists(strcat("sound/", sample))) pointsound(e.origin, sample, volume * 0.6, ATTN_NORM);
		return;
	}
	if (!knife && !(w == FS_WEAPON_USP && e.qp_mode) && cvar("cl_weapon_muzzleflash")) e.rm_flash = cltime + 0.055;
	reach = knife ? (e.rm_alt ? 64 : 80) : 8192;
	if (e == qp_self) eye = pmove_org + [0, 0, getstatf(STAT_VIEWHEIGHT)];
	else eye = e.origin + '0 0 1' * ((e.qp_ducked ? 47 : 64) - 24 * e.scale);
	savef = v_forward; saver = v_right; saveu = v_up;
	makevectors(look);
	traceline(eye, eye + v_forward * reach, MOVE_NOMONSTERS, world);
	v_forward = savef; v_right = saver; v_up = saveu;
	if (trace_startsolid || trace_fraction >= 1 || trace_plane_normal == '0 0 0') return;
	if (!knife) { CF_Contact(volume, FALSE); return; }
	sample = "weapons/knife/knife_hitwall1.wav";
	if (volume) if (QP_Exists(strcat("sound/", sample))) pointsound(trace_endpos, sample, volume * 0.45, ATTN_NORM);
	if (rm_end[rm_next] <= cltime) RM_JointSpark(trace_endpos + trace_plane_normal, trace_plane_normal);
};
