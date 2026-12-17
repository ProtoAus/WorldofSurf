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
	local float excess, scout;
	w = e.rm_held;
	recoil = reload = swing = yaw = cycle = assist = 0;
	skel = e.skeletonindex;
	scout = (w == FS_WEAPON_SCOUT);
	two = (PG_IsWeapon(w) || scout);
	support = '0 0 0';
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
	else
	{
		// Follow the view 1:1 to 48 degrees, then ease to a stop at 58.
		// The eyes, camera and actual shot still get the full view pitch.
		excess = bound(0, fabs(pitch) - 48, 20);
		pitch = bound(-48, pitch, 48) + (pitch < 0 ? -1 : 1) * excess * (1 - excess / 40);
	}
	yaw += 16 * reload;
	makevectors([pitch, yaw, -24 * reload]);
	f = v_forward; u = v_up; side = -v_right;
	centre = (a + b) * 0.5;
	if (w == FS_WEAPON_KNIFE)
		grip = a + (b - a) * 0.15 + f * (12 + 9 * swing) - u * 3;
	else if (two)
	{
		// Measure from the shoulder midpoint so the prop stays close to the
		// bib while the elbows move. The Scout's fore-end begins just past
		// 12 in model space. The palm extends another 2–5 beyond the wrist.
		reach = scout ? 11 : 9;
		grip = centre - side * (scout ? 4 : 2.5);
		grip += f * (reach - 1.5 * recoil - 3 * reload) - u * (2.5 + 2 * reload);
		grip_x = max(grip_x, centre_x + 8);
		if (scout) support = f * (11.5 - 9 * assist) + side - u;
		else support = f * 7 + side * 2.5 - u * 2;
		support -= u * (6 * RM_Pulse(cycle, 0.44));
		// If the lead arm runs out of reach, move both grips together.
		goal = grip + support - b;
		if (goal * goal > 21.8 * 21.8) grip += normalize(goal) * 21.8 - goal;
	}
	else
	{
		// Two 11-unit links nearly straighten as the pistol swings from
		// the animated shoulder. Keep clearance without fixing wrist height.
		grip = a + (b - a) * (0.105 + 0.21 * assist);
		grip += f * (20.5 - 2.5 * recoil - 5 * reload) - u * (2.5 + 2 * reload);
		grip_x = max(grip_x, centre_x + 7.5);
		grip_y = min(grip_y, centre_y - 8 + 3 * assist);
		support = f * (8 - 6 * assist) + side * 4 - u * (1 + 6 * RM_Pulse(cycle, 0.44));
	}
	RM_Limb(skel, rm_arm + 3, qp_chest, 11, grip, [-0.5, -0.7, -1]);
	RM_Rotate(skel, rm_arm + 5, rm_arm + 4, f, u);
	grip = skel_get_boneabs(skel, rm_arm + 5);
	e.rm_grip = grip;
	e.rm_point = [pitch, e.angles_y + yaw, -24 * reload];
	hand = two ? 1 : assist;
	if (!hand) return;
	e.rm_support = TRUE;
	goal = grip + support;
	palm = skel_get_boneabs(skel, rm_arm + 2);
	RM_Limb(skel, rm_arm, qp_chest, 11, palm + (goal - palm) * hand, [-0.45, 0.7, -1]);
	if (two) RM_Rotate(skel, rm_arm + 2, rm_arm + 1, u, -f);
};

void(entity e) RM_ShowProp =
{
	local float w, size, tag;
	local vector savef, saver, saveu, pos, f, l, u, x, y, z, offset, tip;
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
	offset = '-1.5 0 0';
	rm_prop.colormod = '1 1 1';
	if (w == FS_WEAPON_SCOUT) offset = '-0.5 0 0';
	else if (w == FS_WEAPON_KNIFE) { x = l; y = u; z = f; offset = '1 0 5'; }
	else if (PG_IsWeapon(w))
	{
		if (e.rm_propmi == rm_models[RM_BUILTIN]) { x = f; y = l; z = u; offset = '4 0 3'; }
		else
		{
			// The single upper claw is -X in Portal, +Y in Portal 2.
			if (w == FS_WEAPON_PORTALGUN) { x = -u; y = -l; z = -f; offset = '0 -0.5 1.5'; }
			else { x = l; y = u; z = f; offset = '0 0 1'; }
			// Lift just the mounted shells; retain the map's light and shade.
			rm_prop.colormod = '1.9 1.9 1.9';
		}
	}
	setmodelindex(rm_prop, e.rm_propmi);
	rm_prop.alpha = e.alpha;
	rm_prop.renderflags = RF_USEAXIS | (e.renderflags & RF_EXTERNALMODEL);
	setorigin(rm_prop, pos + size * (f * offset_x + l * offset_y + u * offset_z));
	v_forward = x * size; v_right = -y * size; v_up = z * size;
	addentity(rm_prop);
	if (cltime < e.rm_flash && w == e.qp_weapon && cvar("cl_weapon_muzzleflash") > 0)
	{
		// On the three mounted CSS world models muzzle_flash sits directly
		// on this bone. gettaginfo applies origin but not RF_USEAXIS or scale.
		tag = gettagindex(rm_prop, "ValveBiped.flash");
		if (tag > 0)
		{
			tip = gettaginfo(rm_prop, tag) - rm_prop.origin;
			tip = rm_prop.origin + size * (x * tip_x + y * tip_y + z * tip_z);
			WP_DrawFlash(tip, 4 * size, e.rm_flashroll, (e.rm_flash - cltime) / WP_FLASH_TIME, rm_prop.renderflags);
		}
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
	if (!knife && !(w == FS_WEAPON_USP && e.qp_mode) && cvar("cl_weapon_muzzleflash") > 0)
	{
		e.rm_flash = cltime + WP_FLASH_TIME;
		e.rm_flashroll = random() * 360;
	}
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
