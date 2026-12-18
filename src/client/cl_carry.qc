// P2412. Only render state. All models come from the viewer's mounts (or
// the original portal stand-in); no server/model string becomes a path.
entity rm_prop;
#define RM_BUILTIN 7
#define RM_USP_CAN 8
#define RM_PROPS 9
float rm_models[RM_PROPS], rm_retry[RM_PROPS], rm_mountasked, rm_mountstate;
void() RM_ClearProps =
{
	local float i;
	if (rm_prop) remove(rm_prop);
	rm_prop = world;
	rm_mountasked = rm_mountstate = 0;
	for (i = 0; i < RM_PROPS; i += 1) rm_models[i] = rm_retry[i] = 0;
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

float(float w, float legacy, float silenced) RM_PropModel =
{
	local float state, i, result;
	state = cvar("fs_portal_mounts");
	if (cvar("fs_css_weapon_assets")) state |= 4;
	if (cvar("fs_legacy_viewmodels")) state |= 8;
	if (rm_mountstate != state)
	{
		rm_mountstate = state;
		for (i = 0; i < RM_PROPS; i += 1) rm_retry[i] = 0;
	}
	if (w == FS_WEAPON_GLOCK) return RM_WorldModel(0, "models/ftesurf/css/w_pist_glock18", 4, "fs_css_weapon_mount\n");
	if (w == FS_WEAPON_USP)
	{
		if (silenced)
		{
			result = RM_WorldModel(RM_USP_CAN, "models/ftesurf/css/w_pist_usp_silencer", 4, "fs_css_weapon_mount\n");
			if (result) return result;
		}
		return RM_WorldModel(1, "models/ftesurf/css/w_pist_usp", 4, "fs_css_weapon_mount\n");
	}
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

// Swap under the palm at the attach/detach sound cue (cycle .333 / .254).
void(entity e, float visible) RM_Equip =
{
	local float w, held, last, localbody, silenced, mode, elapsed, legacy;
	e.rm_support = e.rm_propmi = 0;
	last = e.rm_held;
	e.rm_held = 0;
	if (!visible || e.rm_tail || !e.colormap || !cvar("cl_ragdoll_gear"))
	{
		e.rm_holdwire = e.rm_reloadat = e.rm_flash = e.rm_threadat = 0;
		return;
	}
	localbody = (e == qp_self || e == qp_ghost);
	held = stof(getplayerkeyvalue(e.colormap - 1, "*held"));
	w = held & 63;
	if (localbody) w = getstatf(STAT_ACTIVEWEAPON);
	if (last != w) e.rm_reloadat = e.rm_flash = e.rm_threadat = 0;
	else if ((held & 63) == w && (e.rm_holdwire & 63) == w && floor(held / 128) != floor(e.rm_holdwire / 128))
	{
		// An initial snapshot (including re-entry to the PVS) is not a gesture.
		if (VM_ReloadTime(w) && cltime > e.qp_shotat + 0.1)
		{
			e.rm_reloadat = cltime;
			if (cvar("developer")) print(sprintf("robot reload: slot %g type %g duration %.3f\n", e.colormap, w, VM_ReloadTime(w)));
		}
	}
	silenced = FALSE;
	if (w == FS_WEAPON_USP)
	{
		mode = ((held & 64) != 0);
		if (localbody)
		{
			mode = ((getstatf(STAT_WEAPONFRAME) & 4) != 0);
			if (WP_LegacyGun(w)) mode = !mode;
		}
		if (mode != e.rm_silenced && last == w && (e.rm_holdwire & 63) == w)
		{
			e.rm_threadat = cltime;
			e.rm_reloadat = e.rm_flash = 0;
			if (cvar("developer")) print(sprintf("robot USP: slot %g attach %g\n", e.colormap, mode));
		}
		e.rm_silenced = silenced = mode;
		if (e.rm_threadat)
		{
			elapsed = cltime - e.rm_threadat;
			if (elapsed >= RM_THREAD_TIME || elapsed < 0 || e.qp_shotat >= e.rm_threadat || e.rm_reloadat) e.rm_threadat = 0;
			else if (elapsed < RM_THREAD_TIME * (mode ? 0.333 : 0.254)) silenced = !mode;
		}
	}
	e.rm_holdwire = held;
	if (!w) return;
	if (Stick_IsWeapon(w))
	{
		// A nearby player's long staff must never cover a runner's view.
		if (localbody || getstatf(STAT_FS_TIMERSTATE) != TS_RUNNING) e.rm_held = w;
		return;
	}
	legacy = (w == FS_WEAPON_KNIFE && (held & 64));
	if (localbody && w == FS_WEAPON_KNIFE) legacy = (KCAT_LocalKnife() != 0);
	e.rm_propmi = RM_PropModel(w, legacy, silenced);
	if (e.rm_propmi) e.rm_held = w;
};

// Short anticipation and impulse followed by the long authored recovery.
float(float t, float peak) RM_Pulse =
{
	if (t <= 0 || t >= 1) return 0;
	if (t < peak) return RM_Ease(t / peak);
	return 1 - RM_Ease((t - peak) / (1 - peak));
};

// Called before the seat and spine solve; both arms use that same sample
// after the shoulders have moved. No carry-over from another held prop.
void(entity e, float pitch) RM_SwingPose =
{
	local float age, turn, load;
	local vector angle, handle;
	age = 0;
	if (e.qp_weapon == e.rm_held && e.qp_shotat) age = cltime - e.qp_shotat;
	angle = Stick_Pose(e.rm_held, age, e.rm_alt, handle, turn, load);
	angle_x = max(-76, angle_x + Stick_Pitch(pitch));
	e.rm_swing_angles = angle;
	e.rm_swing_handle = handle;
	e.rm_swing_turn = turn;
	e.rm_swing_load = load;
};

// Both wrists aim at the same rigid handle, not at independent points on
// the chest. Hand geometry extends down its local -Z beyond the wrist.
// Place the centre of each glove on the handle, thumbs along the shaft.
void(entity e) RM_SwingGrip =
{
	local vector a, b, grip, right, left, axis, side, up, ra, la, goal, d, pole;
	local float skel, lance, i, load;
	skel = e.skeletonindex;
	lance = (e.rm_held == FS_WEAPON_ADMINSTICK);
	load = e.rm_swing_load;
	a = skel_get_boneabs(skel, rm_arm + 3);
	b = skel_get_boneabs(skel, rm_arm);
	makevectors(e.rm_swing_angles);
	axis = v_forward; side = -v_right; up = v_up;
	// The robot origin sits 24 scaled units above the feet. Keep the
	// contact corridor in world units at non-default heights as well.
	grip = e.rm_swing_handle;
	grip_z -= 17;
	grip = grip * (1 / e.scale);
	grip_z += (e.qp_ducked ? 45 * qp_rmduck : 62 * qp_rmstand) / e.scale - 24;
	// Knuckles out. On the lance the rear hand pulls the butt into the
	// pocket while the lead hand cups the shaft just behind the guard.
	ra = normalize(-side - up * (lance ? 0.7 : 0.18));
	la = normalize(side - up * (lance ? 1.3 : 0.55));
	right = ra * 2.4 + axis * (lance ? -5.6 : 2.6);
	left = la * 2.4 + axis * (lance ? 2.3 : -3.9);
	// At steep pitches and while ducking, tuck the pair as one rigid unit
	// rather than stretching a link or letting the outside glove slip.
	for (i = 0; i < 3; i += 1)
	{
		d = grip + right - a;
		if (d * d > 21.85 * 21.85) grip += normalize(d) * 21.85 - d;
		d = grip + left - b;
		if (d * d > 21.85 * 21.85) grip += normalize(d) * 21.85 - d;
		else break;
	}
	goal = grip + right;
	pole = [-0.42, -1, (lance ? -1 : -0.65 + 0.75 * load)];
	RM_Limb(skel, rm_arm + 3, qp_chest, 11, goal, pole);
	RM_Rotate(skel, rm_arm + 5, rm_arm + 4, axis, ra);
	grip = skel_get_boneabs(skel, rm_arm + 5) - right;
	e.rm_grip = grip;
	e.rm_point = e.rm_swing_angles + [0, e.angles_y, 0];
	e.rm_support = TRUE;
	RM_Limb(skel, rm_arm, qp_chest, 11, grip + left, [-0.42, 1, (lance ? -1 : -0.6)]);
	RM_Rotate(skel, rm_arm + 2, rm_arm + 1, axis, la);
};

void(entity e, float pitch) RM_Grip =
{
	local float w, skel, age, duration, recoil, reload, swing, yaw, two, cycle, assist, hand;
	local vector a, b, grip, goal, f, u, side, palm, support, centre;
	local float excess, scout, thread, turn, roll;
	w = e.rm_held;
	if (Stick_IsWeapon(w)) { RM_SwingGrip(e); return; }
	recoil = reload = swing = yaw = cycle = assist = thread = turn = 0;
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
	if (e.rm_threadat)
	{
		cycle = (cltime - e.rm_threadat) / RM_THREAD_TIME;
		thread = RM_Ease(cycle * 5) * RM_Ease((1 - cycle) * 4);
		turn = (e.rm_silenced ? 1 : -1) * thread * sin(6 * 3.141593 * cycle);
	}
	if (e.qp_weapon == w && e.qp_shotat && !e.rm_reloadat && !e.rm_threadat)
	{
		age = max(0, cltime - e.qp_shotat);
		if (w == FS_WEAPON_KNIFE)
		{
			// Fast contact, then settle before the next primary can start.
			cycle = age / (e.rm_alt ? 0.72 : 0.4);
			swing = RM_Pulse(cycle, e.rm_alt ? 0.28 : 0.37);
			if (!e.rm_alt) yaw = (e.qp_serial & 1 ? 1 : -1) * (36 * RM_Pulse(cycle, 0.54) - 34 * RM_Pulse(cycle * 2.5, 0.31));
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
	if (w == FS_WEAPON_KNIFE) pitch = bound(-39, pitch * 0.62 + 6 - 9 * swing, 41);
	else
	{
		// Follow the view 1:1 to 48 degrees, then ease to a stop at 58.
		// The eyes, camera and actual shot still get the full view pitch.
		excess = bound(0, fabs(pitch) - 48, 20);
		pitch = bound(-48, pitch, 48) + (pitch < 0 ? -1 : 1) * excess * (1 - excess / 40);
	}
	// Bring the USP across the chest so the free hand can meet the barrel.
	pitch += (-9 - pitch) * thread;
	yaw += 16 * reload + 20 * thread;
	roll = -24 * reload - 21 * thread;
	makevectors([pitch, yaw, roll]);
	f = v_forward; u = v_up; side = -v_right;
	centre = (a + b) * 0.5;
	if (w == FS_WEAPON_KNIFE)
	{
		grip = a + (b - a) * 0.12 + f * (13 + (e.rm_alt ? 8 : 5) * swing) - u * 3;
		grip_x = max(grip_x, centre_x + 8);
		grip_y = min(grip_y, centre_y - 3);
	}
	else if (two)
	{
		// Measure from the shoulder midpoint so the prop stays close to the
		// bib while the elbows move. The Scout's fore-end begins just past
		// 12 in model space. The palm extends another 2–5 beyond the wrist.
		if (scout)
		{
			// Butt is 10.5 behind the wrist. Seat it in the pocket just
			// inside the right shoulder, clear of the visor at steep pitch.
			grip = centre - side * 6.5 + f * (8.3 - recoil - 2 * reload) - u * (1.7 + 2 * reload);
			grip_x = max(grip_x, centre_x + 7);
			support = f * (11.5 - 9 * assist) + side - u;
		}
		else
		{
			// Low cradle: bury the wrist in the rear shell, with the
			// supporting palm facing up under the front of the housing.
			grip = centre - side * 5.75 + f * (8 - recoil) - '0 0 8';
			grip_x = max(grip_x, centre_x + 7.5);
			support = f * 7 + side * 2.5 - u * 4;
		}
		support -= u * (6 * RM_Pulse(cycle, 0.44));
		// If the lead arm runs out of reach, move both grips together.
		goal = grip + support - b;
		if (goal * goal > 21.8 * 21.8) grip += normalize(goal) * 21.8 - goal;
	}
	else
	{
		// Retain an elbow bend in the pistol stance, even at full lift.
		grip = a + (b - a) * (0.105 + 0.21 * assist);
		grip += f * (18 - 2.5 * recoil - 5 * reload) - u * (2.5 + 2 * reload);
		grip_x = max(grip_x, centre_x + 7.5);
		grip_y = min(grip_y, centre_y - 8 + 3 * assist);
		if (e.rm_threadat)
		{
			grip += (centre + '8 -5 -5' - grip) * thread;
			support = f * (11 + turn) + side * (2.5 + turn) + u * 2.4;
		}
		else support = f * (8 - 6 * assist) + side * 4 - u * (1 + 6 * RM_Pulse(cycle, 0.44));
	}
	RM_Limb(skel, rm_arm + 3, qp_chest, 11, grip, [-0.5, -0.7, -1]);
	RM_Rotate(skel, rm_arm + 5, rm_arm + 4, f, u);
	grip = skel_get_boneabs(skel, rm_arm + 5);
	e.rm_grip = grip;
	e.rm_point = [pitch, e.angles_y + yaw, roll];
	hand = two ? 1 : max(assist, thread);
	if (!hand) return;
	e.rm_support = TRUE;
	goal = grip + support;
	palm = skel_get_boneabs(skel, rm_arm + 2);
	RM_Limb(skel, rm_arm, qp_chest, 11, palm + (goal - palm) * hand, [-0.45, 0.7, -1]);
	if (two) RM_Rotate(skel, rm_arm + 2, rm_arm + 1, u, -f);
	else if (thread) RM_Rotate(skel, rm_arm + 2, rm_arm + 1, side - u * (0.6 * turn), -f);
};

void(entity e) RM_ShowProp =
{
	local float w, size, tag;
	local vector savef, saver, saveu, pos, f, l, u, x, y, z, offset, tip;
	if (!qp_ragman || !rm_articulated || !e.rm_held || e.rm_tail) return;
	w = e.rm_held;
	if (!Stick_IsWeapon(w) && (!e.rm_propmi || !rm_prop)) return;
	savef = v_forward; saver = v_right; saveu = v_up;
	makevectors(e.angles);
	size = e.scale;
	pos = e.origin + size * (v_forward * e.rm_grip_x - v_right * e.rm_grip_y + v_up * e.rm_grip_z);
	makevectors(e.rm_point);
	f = v_forward; l = -v_right; u = v_up;
	if (Stick_IsWeapon(w))
	{
		if (e != qp_self || qp_livecamera_dist) Stick_Draw(w, pos, f, 1, e.alpha);
		v_forward = savef; v_right = saver; v_up = saveu;
		return;
	}
	// The CSS guns face -Y; the portal props use opposite Z axes. Never
	// mirror a mesh. RF_USEAXIS takes scale from the three basis vectors.
	x = l; y = -f; z = u;
	offset = '-1.5 0 0';
	rm_prop.colormod = '1 1 1';
	if (w == FS_WEAPON_SCOUT) offset = '-0.5 0 0';
	else if (w == FS_WEAPON_KNIFE)
	{
		// The blade runs diagonally across the bind pose, not along Z.
		// Centre the handle in the fist and lift the tip slightly.
		x = l; y = u * 0.8 - f * 0.6; z = f * 0.8 + u * 0.6;
		offset = '1 0 3.5';
		rm_prop.colormod = '2 2 2';
	}
	else if (WP_IsPistol(w)) rm_prop.colormod = '1.9 1.9 1.9';
	else if (PG_IsWeapon(w))
	{
		if (e.rm_propmi == rm_models[RM_BUILTIN]) { x = f; y = l; z = u; offset = '4 0 3'; }
		else
		{
			// The single upper claw is -X in Portal, +Y in Portal 2.
			if (w == FS_WEAPON_PORTALGUN) { x = -u; y = -l; z = -f; offset = '-2 -0.5 0.5'; }
			else { x = l; y = u; z = f; offset = '-2 0 0'; }
			// Lift just the mounted shells; retain the map's light and shade.
			rm_prop.colormod = '1.9 1.9 1.9';
		}
	}
	setmodelindex(rm_prop, e.rm_propmi);
	rm_prop.alpha = e.alpha;
	rm_prop.renderflags = RF_USEAXIS | (e.renderflags & RF_EXTERNALMODEL);
	setorigin(rm_prop, pos + size * (f * offset_x + l * offset_y + u * offset_z));
	v_forward = x * size; v_right = -y * size; v_up = z * size;
	PG_AddBody(rm_prop, e, e == qp_self ? player_localnum + 1 : e.pb_slot);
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
	if (!knife && !(w == FS_WEAPON_USP && e.qp_mode) && cvar("cl_weapon_muzzleflash") > 0)
	{
		e.rm_flash = cltime + WP_FLASH_TIME;
		e.rm_flashroll = random() * 360;
	}
	if (!(knife && e.qp_mode))
	{
		reach = knife ? (e.rm_alt ? 64 : 80) : 8192;
		if (e == qp_self) eye = pmove_org + [0, 0, getstatf(STAT_VIEWHEIGHT)];
		else eye = e.origin + '0 0 1' * ((e.qp_ducked ? 47 : 64) - 24 * e.scale);
		savef = v_forward; saver = v_right; saveu = v_up;
		makevectors(look);
		traceline(eye, eye + v_forward * reach, MOVE_NOMONSTERS, world);
		v_forward = savef; v_right = saver; v_up = saveu;
		if (trace_fraction < 1) { CF_Contact(volume, FALSE, knife); return; }
	}
	if (!knife || !volume) return;
	sample = CF_KnifeSound(e.qp_mode, e.rm_alt);
	if (!GA_Exists(sample)) return;
	pointsound(e.origin, sample, volume * 0.6, ATTN_NORM);
	qp_shotsounds += 1;
};
