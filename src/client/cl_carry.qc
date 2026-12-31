// P2412. Only render state. All models come from the viewer's mounts (or
// the original portal stand-in); no server/model string becomes a path.
entity rm_prop;
#define RM_BUILTIN 7
#define RM_USP_CAN 8
#define RM_ROCKET 9          // five slots, indexed by the viewer's resolved style
#define RM_PROPS 14
float() RL_HeldModel;        // cl_rocket.qc, after the other mounted models
float rm_loading;            // P2922: RM_WorldModel's last 0 means "still loading", not "not there"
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
	rm_loading = FALSE;
	if (rm_models[id]) return rm_models[id];
	if (cltime < rm_retry[id]) return 0;
	if (id >= RM_ROCKET)
	{
		// RL_Mount handles its own Steam packs. Quake MDLs have no sidecars.
		if (id < RM_ROCKET + 2 ? !WP_PortalFile(strcat(root, ".mdl")) : !WP_PortalAssets(root))
		{
			rm_retry[id] = cltime + 5;
			return 0;
		}
	}
	else if (id != RM_BUILTIN && !WP_PortalAssets(root))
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
	if (resourcestatus(RESTYPE_MODEL, TRUE, mdl) == RESSTATE_LOADING) { rm_loading = TRUE; return 0; }     // next frame, not a stall now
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
	if (w == FS_WEAPON_ROCKET) return RL_HeldModel();
	if (w == FS_WEAPON_GLOCK) return RM_WorldModel(0, "models/ftesurf/css/w_pist_glock18", 4, "fs_css_weapon_mount\n");
	if (w == FS_WEAPON_USP)
	{
		if (silenced)
		{
			result = RM_WorldModel(RM_USP_CAN, "models/ftesurf/css/w_pist_usp_silencer", 4, "fs_css_weapon_mount\n");
			if (result || rm_loading) return result;
		}
		return RM_WorldModel(1, "models/ftesurf/css/w_pist_usp", 4, "fs_css_weapon_mount\n");
	}
	if (w == FS_WEAPON_SCOUT) return RM_WorldModel(2, "models/ftesurf/css/w_snip_scout", 4, "fs_css_weapon_mount\n");
	if (w == FS_WEAPON_KNIFE)
	{
		if (legacy)
		{
			result = RM_WorldModel(3, "models/ftesurf/legacy/w_knife", 8, "fs_knife_mount\n");
			if (result || rm_loading) return result;
		}
		return RM_WorldModel(4, "models/ftesurf/css/w_knife_t", 4, "fs_css_weapon_mount\n");
	}
	if (w == FS_WEAPON_PORTALGUN) result = RM_WorldModel(5, "models/ftesurf/pg1/w_portalgun", 1, "fs_portal_mount\n");
	else if (w == FS_WEAPON_PORTALGUN2) result = RM_WorldModel(6, "models/ftesurf/pg2/w_portalgun", 2, "fs_portal2_mount\n");
	else return 0;
	if (result || rm_loading) return result;
	return RM_WorldModel(RM_BUILTIN, "", 0, "");
};

// Swap under the palm at the attach/detach sound cue (cycle .333 / .254).
void(entity e, float visible) RM_Equip =
{
	local float w, held, last, localbody, silenced, mode, elapsed, legacy;
	e.rm_support = e.rm_propmi = 0;
	last = e.rm_held;
	e.rm_held = 0;
	if (!visible || e.rm_tail || !Battle_OwnerSlot1(e) || !cvar("cl_ragdoll_gear"))
	{
		e.rm_holdwire = e.rm_reloadat = e.rm_flash = e.rm_threadat = 0;
		return;
	}
	localbody = (e == qp_self || e == qp_ghost);
	held = stof(getplayerkeyvalue(Battle_OwnerSlot1(e) - 1, "*held"));     // P2529: not .colormap (a side's colours in battle)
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
	if (!qp_ragman && w == FS_WEAPON_KNIFE) { e.rm_held = w; return; }      // P2914: his axe
	legacy = (w == FS_WEAPON_KNIFE && (held & 64));
	if (localbody && w == FS_WEAPON_KNIFE) legacy = (KCAT_LocalKnife() != 0);
	e.rm_propmi = RM_PropModel(w, legacy, silenced);
	if (e.rm_propmi || !qp_ragman) e.rm_held = w;                           // no model for it: Quake's gun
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
.float rm_rest, rm_restl;     // how far the bat lies on the right and the left shoulder, one-handed
.float rm_restpitch;          // the look's pitch then
// Lex 23 Dec ("the bat clips into the chest ... when you lean up and down"): that rest is held in the chest's own axes
// (RM_SwingGrip), over the arm's ball and beside the helmet. The hand from the spine's joint (36 up, 45 is a grip key's
// zero); the barrel rolls outward and up as the helmet tips back onto it. Measured on tools/ragman.py's shapes.
#define RM_REST_HAND '9.5 -9.5 13'
vector(float pitch) RM_RestAngles =
{
	local float n;
	n = bound(-85, pitch - 360 * floor((pitch + 180) / 360), 85) * 0.54;       // the neck's share (cl_stride.qc RM_LivePose)
	return [-40 + 0.3 * min(0, n + 20), bound(176, 184 - 0.4 * n, 192), 0];
};
.float rm_ballhold;
void(entity e, float pitch) RM_SwingPose =
{
	local float age, turn, load, m, cross;
	local vector angle, handle, rest;
	age = 0;
	if (e.qp_weapon == e.rm_held && e.qp_shotat) age = cltime - e.qp_shotat;
	m = cvar("cl_stick_testage");
	if (m) { age = fabs(m); e.rm_alt = (m < 0); }     // tests: every body held at this age, a right click's below 0
	angle = Stick_Pose(e.rm_held, age, e.rm_alt, pitch, handle, turn, load);
	e.rm_swing_free = 1;
	if (age > 0 && age < STICK_SWING) e.rm_swing_free = max(RM_Ease(1 - age / 0.025), RM_Ease((age - 0.43) / 0.2));
	// P2464: with the right glove on the ramp, carry it on the left shoulder
	// until the swing leaves and from its follow-through. The contact window
	// keeps the shared pose that the server sweeps.
	// Lex 23 Dec ("rest the bat more on his neck area, with his elbow slightly lower"): with the other hand on a ball or
	// a ramp the shaft lies over the shoulder against the neck, its weight on the body, the elbow down (RM_SwingGrip)
	m = (e.rm_held == FS_WEAPON_ADMINSTICK) ? 0 : max(RM_Ease(e.rm_ballhold), max(0, e.rm_hold));
	if (age > 0 && age < STICK_SWING) m *= max(RM_Ease(1 - age / 0.055), RM_Ease((age - 0.43) / 0.22));
	e.rm_rest = m;
	e.rm_restl = 0;
	e.rm_restpitch = pitch;
	if (m > 0)
	{
		angle_y -= 360 * floor(angle_y / 360);
		angle += (RM_RestAngles(pitch) - angle) * m;
		handle += (RM_REST_HAND - '0 0 9' - handle) * m;
		load *= 1 - m;
	}
	m = max(0, -e.rm_hold);
	if (age > 0 && age < STICK_SWING) m *= max(RM_Ease(1 - age / 0.03), RM_Ease((age - 0.4) / 0.25));
	if (m > 0)
	{
		if (e.rm_held == FS_WEAPON_ADMINSTICK)
		{
			angle_y -= 360 * floor((angle_y + 180) / 360);
			angle_y *= 1 - m;
			handle_y += (4 - handle_y) * m;
			turn += (19 - turn) * m;
		}
		else
		{
			// Across the back only with the stick stood up and the hands out
			// in front of the helmet (the same path as the shoulder switch).
			cross = sin(3.141593 * m) * bound(0, (12 - handle_y) / 24, 1);
			angle_y -= 360 * floor(angle_y / 360);
			e.rm_restl = m;
			e.rm_rest *= 1 - m;
			rest = RM_RestAngles(pitch);
			rest_y = 360 - rest_y;
			angle += (rest - angle) * m;
			angle_x += (-84 - angle_x) * cross;
			rest = RM_REST_HAND - '0 0 9';
			rest_y = 0 - rest_y;
			handle += (rest - handle) * m + [9 * cross, 0, 0];
			turn += (24 - turn) * m;
			load *= 1 - m;
		}
	}
	// Lex 23 Dec: sat dizzy (Battle_SitPose), the bat lies across the lap, hands on it, barrel over the left knee
	m = RM_Ease(e.btl_sit);
	if (m > 0)
	{
		angle_y -= 360 * floor((angle_y + 180) / 360);
		angle += ([10, 62, 0] - angle) * m;
		handle += ([9, -8, -34] - handle) * m;
		turn *= 1 - m;
		load *= 1 - m;
	}
	e.rm_swing_angles = angle;
	e.rm_swing_handle = handle;
	e.rm_swing_turn = turn;
	e.rm_swing_load = load;
};

// P2464: the barrel's weight. A damped spring on a point 30 units up the shaft, kept relative to the body so speed costs
// nothing but a change of speed (a jump, a landing, a stop) swings it, as does turning and the step bounce. Returns the
// shaft in body axes. Lex 23 Dec (it flickered past 3000 units a second): 64 units a frame is a fast body at 50 fps, not a
// teleport; a body's own speed is read, not its drawn steps'; stiffer (4.2 Hz), and eased toward its limit (WP_Soft).
.vector rm_lagtip, rm_lagvel, rm_lagorg, rm_lagbody, rm_lagshown, rm_shaft;
.float rm_lagat;
vector(entity e, vector grip, vector axis) RM_SwingLag =
{
	local float dt, free, step;
	local vector f, l, u, aim, base, tip, vel, dir;
	dt = cltime - e.rm_lagat;
	free = e.rm_swing_free;
	makevectors(e.angles);
	f = v_forward; l = -v_right; u = v_up;
	aim = f * axis_x + l * axis_y + u * axis_z;
	base = (f * grip_x + l * grip_y + u * grip_z) * e.scale;
	tip = base + aim * 30;
	if (e == qp_self) vel = pmove_vel;
	else if (e.pb_rfl & PC_SPEC) vel = e.pb_rvel;
	else vel = (dt > 0.001) ? e.rm_lagbody + ((e.origin - e.rm_lagorg) * (1 / dt) - e.rm_lagbody) * min(1, dt / 0.06) : e.rm_lagbody;
	if (dt <= 0 || dt > 0.1 || vlen(e.origin - e.rm_lagorg) > 64 + vlen(vel) * dt * 2)
	{
		e.rm_lagtip = tip;
		e.rm_lagvel = '0 0 0';
		e.rm_lagbody = vel;
	}
	else
	{
		e.rm_lagvel -= WP_Push(vel, e.rm_lagbody, 0.05) * dt;
		e.rm_lagbody += (vel - e.rm_lagbody) * (1 - pow(2.7182818, -dt / 0.05));
		dir = e.rm_lagtip - tip;
		if (vlen(dir) > 45) e.rm_lagtip = tip + normalize(dir) * 45;
		// Semi-implicit steps short enough to stay stable at 10 fps.
		for (step = ceil(dt / 0.01); step > 0; step -= 1)
		{
			e.rm_lagvel += ((tip - e.rm_lagtip) * 700 - e.rm_lagvel * 21) * (dt / ceil(dt / 0.01));
			e.rm_lagtip += e.rm_lagvel * (dt / ceil(dt / 0.01));
		}
		e.rm_lagtip = tip + (e.rm_lagtip - tip) * free;
		e.rm_lagvel *= free;
	}
	e.rm_lagat = cltime;
	e.rm_lagorg = e.origin;
	// Against the neck it hardly moves: the shoulder carries it
	dir = WP_Soft((e.rm_lagtip - tip) * 0.0333, 0.42);
	e.rm_lagshown = [dir * f, dir * l, dir * u];
	dir = normalize(aim + dir * (1 - 0.9 * (e.rm_rest + e.rm_restl)));
	return [dir * f, dir * l, dir * u];
};

// Both wrists aim at the same rigid handle, not at independent points on
// the chest. Hand geometry extends down its local -Z beyond the wrist.
// Place the centre of each glove on the handle, thumbs along the shaft.
.vector rm_ballpos;
void(entity e) RM_SwingGrip =
{
	local vector a, b, grip, right, left, axis, side, up, ra, la, d, pole, reach, palm, rest, lie;
	local float skel, lance, i, load, hold, s1, want;
	skel = e.skeletonindex;
	lance = (e.rm_held == FS_WEAPON_ADMINSTICK);
	load = e.rm_swing_load;
	hold = e.rm_hold;
	a = skel_get_boneabs(skel, rm_arm + 3);
	b = skel_get_boneabs(skel, rm_arm);
	makevectors(e.rm_swing_angles);
	axis = v_forward; side = -v_right; up = v_up;
	// The robot origin sits 24 scaled units above the feet. Keep the
	// contact corridor in world units at non-default heights as well.
	grip = e.rm_swing_handle;
	grip_z -= 17;
	grip = grip * (1 / e.scale);
	grip_z += (e.qp_ducked ? 62 * qp_rmduck : 62 * qp_rmstand) / e.scale - 24;     // P2500: the duck hull (was 45 * the duck ratio, 12 units low)
	grip += e.rm_bob * (1 - e.rm_rest - e.rm_restl);
	for (i = 1; i >= -1; i -= 2)
	{	// the rest leans, turns and rolls with the chest: from where RM_SwingPose put it in the look's axes to where the
		// spine carries it (i: 1 the right shoulder, -1 the left)
		load = (i > 0) ? e.rm_rest : e.rm_restl;
		if (load <= 0) continue;
		rest = RM_REST_HAND - '0 0 26';
		rest_y *= i;
		rest = rest * (1 / e.scale);
		rest_z += (e.qp_ducked ? 62 * qp_rmduck : 62 * qp_rmstand) / e.scale - 24;
		makevectors(RM_RestAngles(e.rm_restpitch));
		lie = [v_forward_x, v_forward_y * i, v_forward_z];
		d = skel_get_boneabs(skel, qp_spine);
		ra = RM_REST_HAND;
		ra_y *= i;
		grip += (d + v_forward * ra_x - v_right * ra_y + v_up * ra_z - rest) * load;
		axis = normalize(axis + (v_forward * lie_x - v_right * lie_y + v_up * lie_z - lie) * load);
	}
	load = e.rm_swing_load;
	axis = RM_SwingLag(e, grip, axis);
	side = normalize(side - axis * (side * axis));
	up = crossproduct(axis, side);
	e.rm_shaft = axis;
	// Knuckles out. On the lance the rear hand pulls the butt into the
	// pocket while the lead hand cups the shaft just behind the guard.
	ra = normalize(-side - up * (lance ? 0.7 : 0.18));
	la = normalize(side - up * (lance ? 1.3 : 0.55));
	right = ra * 2.4 + axis * (lance ? -5.6 : 2.6);
	left = la * 2.4 + axis * (lance ? 2.3 : -3.9);
	// At steep pitches and while ducking, tuck the pair as one rigid unit
	// rather than stretching a link or letting the outside glove slip. A
	// glove going to the ramp (rm_hold) lets go of the reach gradually.
	reach_x = 21.85 + 40 * max(0, -hold);
	reach_y = 21.85 + 40 * max(max(0, hold), RM_Ease(e.rm_ballhold));     // a glove with a ball is off the bat
	for (i = 0; i < 3; i += 1)
	{
		d = grip + right - a;
		if (d * d > reach_x * reach_x) grip += normalize(d) * reach_x - d;
		d = grip + left - b;
		if (d * d > reach_y * reach_y) grip += normalize(d) * reach_y - d;
		else break;
	}
	pole = [-0.42, -1 + 0.1 * e.rm_rest, (lance ? -1 : -0.65 + 0.75 * load - 0.7 * e.rm_rest)];
	// The glove that keeps the stick goes first; the drawn shaft follows it.
	if (hold < 0)
	{
		RM_Limb(skel, rm_arm, qp_chest, 11, grip + left, [-0.42, 1, (lance ? -1 : -0.6 + 1.1 * hold)]);
		RM_Rotate(skel, rm_arm + 2, rm_arm + 1, axis, la);
		grip = skel_get_boneabs(skel, rm_arm + 2) - left;
		RM_Limb(skel, rm_arm + 3, qp_chest, 11, grip + right, pole);
		RM_Rotate(skel, rm_arm + 5, rm_arm + 4, axis, ra);
	}
	else
	{
		RM_Limb(skel, rm_arm + 3, qp_chest, 11, grip + right, pole);
		RM_Rotate(skel, rm_arm + 5, rm_arm + 4, axis, ra);
		grip = skel_get_boneabs(skel, rm_arm + 5) - right;
		RM_Limb(skel, rm_arm, qp_chest, 11, grip + left, [-0.42, 1, (lance ? -1 : -0.6)]);
		RM_Rotate(skel, rm_arm + 2, rm_arm + 1, axis, la);
	}
	e.rm_grip = grip;
	e.rm_point = e.rm_swing_angles + [0, e.angles_y, 0];
	e.rm_support = TRUE;
	// Lex 23 Dec ("hold the ball and bat, one in each hand ... a little upwards toss"): with a ball, the left hand leaves
	// the bat and holds it out in front of the chest (cl_battle.qc Battle_BodyFx draws it there); Battle_HandLift throws it
	// up and fetches the next from the hip. It swings against the legs and sways with the bat's spring ("very stationary
	// robot like").
	s1 = Battle_OwnerSlot1(e);
	want = 0;
	if (btl_on) if (!lance) if (hold >= 0) if (s1 >= 1 && s1 <= QP_NET_SLOTS) if (Battle_DizzyLeft(s1 - 1) <= 0) if (e.btl_sit < 0.01)
		if (Battle_BallsOf(s1 - 1) >= 1 || (Battle_HandAge(s1) >= 0 && Battle_HandAge(s1) < 0.4)) want = 1;
	e.rm_ballhold = bound(0, e.rm_ballhold + bound(-frametime * 5, want - e.rm_ballhold, frametime * 5), 1);
	if (e.rm_ballhold > 0.01)
	{
		load = Battle_HandWay(s1);
		d = '12 8.5 10.5';
		if (load > 0) d += ('15 5 23' - d) * load;
		else d += ('-1.5 12.5 -9' - d) * -load + '5 3 0' * btl_handbow;
		// These targets are relative to the hull, not the skeleton. Follow the crouch
		// before smoothing the hand, including the wind-up and the reach for a ball.
		d_z -= 9.6 * RM_Ease(e.rm_duck);
		i = 1 - fabs(load);
		d += [3.2 * e.rm_armswing * i, 0, 0] + e.rm_bob * 0.8 + e.rm_lagshown * (9 * i);
		if (e.rm_ballhold < 0.1 || cvar("battle_test_hand")) e.rm_ballpos = d;
		else e.rm_ballpos += (d - e.rm_ballpos) * (1 - pow(2.7182818, -frametime * 26));
		d = e.rm_ballpos * (1 / e.scale);
		palm = skel_get_boneabs(skel, rm_arm + 2);
		d = palm + (d - palm) * RM_Ease(e.rm_ballhold);
		RM_Limb(skel, rm_arm, qp_chest, 11, d, [-0.42, 1, -0.6]);
		RM_Rotate(skel, rm_arm + 2, rm_arm + 1, '0 0 1', normalize('-1 -0.2 0.3'));
	}
};

// P2698: a launcher's two handles, measured on its mesh, in its own forward/left/up: the middle of the rear grip,
// the middle of the front one. seat: the rear one from the aiming shoulder pair's midpoint.
vector rl_rear, rl_fore, rl_seat;
float(float mi) RM_Launcher =
{
	if (mi && mi == rm_models[RM_ROCKET + 2]) { rl_rear = '-2.2 0 -5.6'; rl_fore = '9 0 -4.5'; }         // TF2
	else if (mi && mi == rm_models[RM_ROCKET + 3]) { rl_rear = '-2.2 0 -5'; rl_fore = '9 0 -4'; }        // The Original
	else if (mi && mi == rm_models[RM_ROCKET + 4]) { rl_rear = '-14 0.5 -0.6'; rl_fore = '-3 0.5 1.5'; }   // Half-Life 2's: its hand bone, under the tube
	else { rl_rear = '-10.8 -0.3 28.6'; rl_fore = '9.5 -0.2 28'; rl_seat = '8.3 -5.7 -3'; return 55; }   // g_rock2
	rl_seat = '8.3 -9.6 -2.5';      // the tube on the right shoulder, beside the head
	return 40;
};
// The glove is a 6-unit box: its middle from the wrist, right (fingers down the aim) and left (reaching along it).
#define RM_GLOVE_R '0.7 0 -2'
#define RM_GLOVE_L '2 0 0.7'

void(entity e, float pitch) RM_Grip =
{
	local float w, skel, age, duration, recoil, reload, swing, yaw, two, cycle, assist, hand;
	local vector a, b, grip, goal, f, u, side, palm, support, centre;
	local float excess, scout, thread, turn, roll;
	w = e.rm_held;
	if (Stick_IsWeapon(w)) { RM_SwingGrip(e); return; }
	recoil = reload = swing = yaw = cycle = assist = thread = turn = 0;
	skel = e.skeletonindex;
	scout = (w == FS_WEAPON_SCOUT || w == FS_WEAPON_ROCKET);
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
		if (w == FS_WEAPON_ROCKET)
		{	// each glove round its handle
			RM_Launcher(e.rm_propmi);
			grip = rl_seat - RM_GLOVE_R;
			grip = centre + f * (grip_x - recoil - 2 * reload) + side * grip_y + u * grip_z;
			support = rl_fore - rl_rear + RM_GLOVE_R - RM_GLOVE_L;
			support = f * support_x + side * support_y + u * support_z;
		}
		else if (scout)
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

// P2522: a body whose player wears the aura (their own in a third-person view only, as QP_SelfItems draws it).
float(entity e) Inv_AuraOn =
{
	local vector kit;
	if (btl_glowon) if (e.pb_slot > 0) if (Battle_GlowInk(e.pb_slot - 1) != '0 0 0') return TRUE;     // P2797
	if (e == qp_self) { if (!hud_external_view) return FALSE; if (Battle_GlowInk(player_localnum) != '0 0 0') return TRUE; kit = Inv_Public(player_localnum); }
	else if (e == qp_ghost) kit = Inv_Public(player_localnum);     // QP_DrawGhost gives it your aura
	else if (e.pb_slot > 0) kit = Inv_Public(e.pb_slot - 1);
	else return FALSE;
	return kit_y > 0;
};

float(vector eye, vector dir, float reach, vector mn, vector mx) QP_RayBox =
{
	local float i, a, b, t0, t1, o, d, lo, hi;
	t0 = 0; t1 = reach;
	for (i = 0; i < 3; i += 1)
	{
		o = i == 0 ? eye_x : (i == 1 ? eye_y : eye_z);
		d = i == 0 ? dir_x : (i == 1 ? dir_y : dir_z);
		lo = i == 0 ? mn_x : (i == 1 ? mn_y : mn_z);
		hi = i == 0 ? mx_x : (i == 1 ? mx_y : mx_z);
		if (fabs(d) < 0.00001) { if (o < lo || o > hi) return -1; continue; }
		a = (lo - o) / d; b = (hi - o) / d;
		if (a > b) { o = a; a = b; b = o; }
		t0 = max(t0, a); t1 = min(t1, b);
		if (t0 > t1) return -1;
	}
	return t0;
};

// Guns and the knife hurt nobody here, but a Quake player who is shot says so: the nearest body on the line.
// shooter: 0-based slot.
void(vector eye, vector look, float reach, float shooter) QP_ShotPain =
{
	local entity b;
	local vector dir, feet, f, r, u, at;
	local float d, best, who, high;
	if (qp_ragman || !qp_mi || cvar("cl_quake_voice") <= 0) return;
	f = v_forward; r = v_right; u = v_up;
	makevectors(look);
	dir = v_forward;
	v_forward = f; v_right = r; v_up = u;
	traceline(eye, eye + dir * reach, MOVE_NOMONSTERS, world);
	best = reach * trace_fraction;
	who = -1;
	at = eye;
	for (b = pb_list; b; b = b.pb_nextbody)
	{
		if (!b.pb_n || b.pb_slot == shooter + 1 || b.pb_slot == player_localnum + 1 || b.pb_pvst < cltime - 0.1) continue;
		high = (b.pb_rfl & PBF_DUCKED) ? 54 : 72;
		feet = QP_Feet(b.pb_rorg, high == 54);
		d = QP_RayBox(eye, dir, best, feet - '16 16 0', feet + [16, 16, high]);
		if (d < 0) continue;
		best = d; who = b.pb_slot - 1; at = eye + dir * d;
	}
	if (shooter != player_localnum) if (!Spec_Active())
	{
		high = (getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED) ? 54 : 72;
		feet = QP_Feet(pmove_org, high == 54);
		d = QP_RayBox(eye, dir, best, feet - '16 16 0', feet + [16, 16, high]);
		if (d >= 0) { who = player_localnum; at = eye + dir * d; }
	}
	if (who >= 0) QP_Pain(at, who);
};

// P2914 (Lex: "uses the axe weapon model + animation for the knife, and uses the guns for the guns and portal guns"):
// the remaster's gun and axe are bones of the player's own mesh, each with its triangles; the .md5 lists leave them out
// of the body, so either can be drawn alone, or a mounted gun in its place. TRUE: RM_ShowProp draws a prop or a stick
// at e.rm_grip along qp_gearf/qp_gearu.
// Both bones hang from the model's root, not from the hand: a swing or a shot over the run's legs left them up to 19
// units from the fist. Hold the grip in it.
#define QP_AXEGRIP '-2.4 0.5 0.1'       // the wrist from the bone, in the bone's axes: every authored pose agrees
#define QP_GUNGRIP '-0.2 -3.6 -3.8'
#define QP_GUNTIP '0 20.2 1'
#define QP_PROPSCALE 0.85               // Source's guns, for hands on a body drawn at 1.33
entity qp_gear;
vector qp_gearf, qp_gearu;
float(entity e) QP_Gear =
{
	local float kind, axe, w;
	local vector hand, at, x, y, z, grip, f, r, u;
	if (!qp_mi || e.modelindex != qp_mi || e.skeletonindex || !qp_handbone || !qp_gunbone || !qp_axebone) return FALSE;
	if (!qp_gearskel) qp_gearskel = skel_create(qp_mi);
	if (!qp_gearskel) return FALSE;
	if (!skel_build(qp_gearskel, e, qp_mi, 0, 0, 0)) return FALSE;
	f = v_forward; r = v_right; u = v_up;
	w = e.rm_held;
	kind = QP_GearKind(e);
	axe = QP_Melee(w);
	e.skeletonindex = qp_gearskel;
	hand = QP_Tag(e, qp_handbone);
	at = QP_Tag(e, axe ? qp_axebone : qp_gunbone);
	e.skeletonindex = 0;
	x = normalize(v_forward); y = -normalize(v_right); z = normalize(v_up);
	grip = axe ? QP_AXEGRIP : QP_GUNGRIP;
	hand -= at + (x * grip_x + y * grip_y + z * grip_z) * e.scale;      // the bone's way to the fist
	if (kind)
	{
		if (!qp_gear) qp_gear = spawn();
		setmodelindex(qp_gear, kind == 2 ? qp_axemi : qp_gunmi);
		qp_gear.skin = e.skin; qp_gear.scale = e.scale; qp_gear.angles = e.angles; qp_gear.alpha = e.alpha;
		qp_gear.colormap = e.colormap; qp_gear.colormod = e.colormod; qp_gear.glowmod = e.glowmod;
		qp_gear.renderflags = e.renderflags;
		qp_gear.basebone = e.basebone;
		qp_gear.frame = e.frame; qp_gear.frame2 = e.frame2; qp_gear.lerpfrac = e.lerpfrac;
		qp_gear.baseframe = e.baseframe; qp_gear.baseframe2 = e.baseframe2; qp_gear.baselerpfrac = e.baselerpfrac;
		setorigin(qp_gear, e.origin + hand);
		inv_aurarec = Inv_AuraOn(e);
		Inv_AuraPiece(qp_gear);
		inv_aurarec = FALSE;
		if (Battle_OwnerSlot1(e)) PG_AddBody(qp_gear, e, e == qp_self ? player_localnum + 1 : e.pb_slot);
		else addentity(qp_gear);
		if (kind == 1 && cltime < e.rm_flash && w == e.qp_weapon && cvar("cl_weapon_muzzleflash") > 0)
		{
			grip = QP_GUNTIP;
			WP_DrawFlash(at + hand + (x * grip_x + y * grip_y + z * grip_z) * e.scale, 5 * e.scale, e.rm_flashroll,
			             (e.rm_flash - cltime) / WP_FLASH_TIME, e.renderflags & RF_EXTERNALMODEL);
		}
	}
	else
	{	// where RM_ShowProp looks for it, in the body's axes
		qp_gearf = y; qp_gearu = z;
		at = (at + hand + (x * grip_x + y * grip_y + z * grip_z) * e.scale - e.origin) * (1 / e.scale);
		makevectors(e.angles);
		e.rm_grip = [at * v_forward, -(at * v_right), at * v_up];
		e.rm_shaft = [y * v_forward, -(y * v_right), y * v_up];
	}
	v_forward = f; v_right = r; v_up = u;
	return !kind;
};

// At the muzzle of the gun in his hands (RM_ShotFX is the robot's).
void(entity e) QP_GunFlash =
{
	e.rm_flash = cltime + WP_FLASH_TIME;
	e.rm_flashroll = random() * 360;
};

void(entity e) RM_ShowProp =
{
	local float w, size, tag;
	local vector savef, saver, saveu, pos, f, l, u, x, y, z, offset, tip;
	if (e.rm_tail) return;
	if (qp_ragman) { if (!rm_articulated || !e.rm_held) return; }
	else if (!QP_Gear(e)) return;
	w = e.rm_held;
	if (!Stick_IsWeapon(w) && (!e.rm_propmi || !rm_prop)) return;
	savef = v_forward; saver = v_right; saveu = v_up;
	makevectors(e.angles);
	size = e.scale;
	pos = e.origin + size * (v_forward * e.rm_grip_x - v_right * e.rm_grip_y + v_up * e.rm_grip_z);
	if (Stick_IsWeapon(w))
	{
		// RM_SwingGrip's shaft, barrel lag included, in body axes.
		f = v_forward * e.rm_shaft_x - v_right * e.rm_shaft_y + v_up * e.rm_shaft_z;
		if (e != qp_self) if (e.qp_weapon == w) if (e.qp_shotat)
		if (cltime - e.qp_shotat >= STICK_WINDUP) if (cltime - e.qp_shotat <= STICK_WINDUP + STICK_DRIVE)
		{	// Lex 23 Dec: another player's swing, as you see it, bats your screen's ragdolls (yours: WP_SwingWorldFrame)
			tip = normalize(f);
			x = normalize(crossproduct('0 0 1', tip)) * (e.rm_alt ? -1 : 1);
			x = normalize(x + [tip_x, tip_y, 0] * 0.32) * 440 + '0 0 260';
			y = QP_BatRagdolls(pos, tip, Stick_Length(w) - STICK_HAND, x, w, e.qp_shotat + e.pb_slot * 0.001, e.pb_rorg + [0, 0, e.pb_reye], e.pb_rang_x);
			if (y != '0 0 0') Stick_RagCrack(y, w);
			makevectors(e.angles);
		}
		if (e != qp_self || qp_livecamera_dist)
		{
			Stick_Draw(w, pos, f, 1, e.alpha);
			inv_aurarec = Inv_AuraOn(e);	// P2522
			Inv_AuraPoly(2, pos, f, '0 0 0', w, 0, 0);
			inv_aurarec = FALSE;
		}
		v_forward = savef; v_right = saver; v_up = saveu;
		return;
	}
	if (qp_ragman) { makevectors(e.rm_point); f = v_forward; l = -v_right; u = v_up; }
	else { f = qp_gearf; u = qp_gearu; l = crossproduct(u, f); size *= QP_PROPSCALE; }
	// The CSS guns face -Y; the portal props use opposite Z axes. Never
	// mirror a mesh. RF_USEAXIS takes scale from the three basis vectors.
	x = l; y = -f; z = u;
	offset = '-1.5 0 0';
	rm_prop.colormod = '1 1 1';
	if (w == FS_WEAPON_ROCKET)
	{
		// TF2's weapon_bone carries the tube along +Z, the handle down -Y.
		// Quake's g_rock2 points along +X 32 units above its pickup origin.
		if (e.rm_propmi == rm_models[RM_ROCKET + 4]) { RM_Launcher(e.rm_propmi); x = -f; y = -l; z = u; }     // its muzzle is at -X
		else if (RM_Launcher(e.rm_propmi) == 40) { x = l; y = u; z = f; }
		else { x = f; y = l; z = u; }
		offset = RM_GLOVE_R - rl_rear;
	}
	else if (w == FS_WEAPON_SCOUT) offset = '-0.5 0 0';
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
	inv_aurarec = Inv_AuraOn(e);	// P2522: the knife, gun or portal gun with its axes
	Inv_AuraPiece(rm_prop);
	inv_aurarec = FALSE;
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

// P2464: a held stick leaves the hands in a crash and tumbles as its own
// Box3D capsule: scripts/ragman_<bat|stick|lance>.doll, one body on the robot
// rig's Hand_R with bone X along the shaft from the grip. It lasts as long
// as the body it came from (crash scene, your doll, a pile-up body).
#define RM_LOOSE_MAX 4
entity rm_loose[RM_LOOSE_MAX];
.entity rm_stick;

void(float i) RM_LooseFree =
{
	local entity s;
	s = rm_loose[i];
	rm_loose[i] = world;
	if (!s) return;
	if (s.owner && !wasfreed(s.owner) && s.owner.rm_stick == s) s.owner.rm_stick = world;
	QP_RemoteRemoveProp(s);
};

// body: the new doll or scene; live: the player's drawn body, whose last
// pose (RM_SwingGrip) places the stick, or the resting key if it was not
// drawn lately. Placed relative to the doll, which starts clear of the wall.
void(entity body, entity live, float w, vector vel, vector normal, float force) RM_LooseThrow =
{
	local entity s;
	local float i, slot, bone, turn, load;
	local vector grip, dir, hand, f, r, u, spin, out, savef, saver, saveu;
	local string rig;
	if (!qp_ragman || !qp_mi || !body || !live || body.rm_stick || !Stick_IsWeapon(w) || !cvar("cl_ragdoll_gear")) return;
	rig = w == FS_WEAPON_BAT ? "scripts/ragman_bat.doll" : (w == FS_WEAPON_ADMINSTICK ? "scripts/ragman_lance.doll" : "scripts/ragman_stick.doll");
	if (!QP_Exists(rig)) return;
	// P2793 (Lex: "making it two sticks, both can't be picked up"): in Battle Surf the stick itself drops (sv_battle.qc
	// Battle_StickDrop) and is the only one there; the doll lets go of nothing. P2891: a lance too, and in Bomb Surf.
	if (btl_on) if (w != FS_WEAPON_BAT) return;
	savef = v_forward; saver = v_right; saveu = v_up;
	if (live.rm_held == w && cltime - live.rm_lagat < 0.25)
	{
		grip = live.rm_grip;
		dir = live.rm_shaft;
	}
	else
	{
		makevectors(Stick_Pose(w, 0, 0, 0, hand, turn, load));
		dir = v_forward;
		grip = hand + [0, 0, 62 * qp_rmstand - 41];
	}
	makevectors(live.angles);
	f = v_forward; r = v_right; u = v_up;
	grip = body.origin + (f * grip_x - r * grip_y + u * grip_z) * live.scale;
	dir = normalize(f * dir_x - r * dir_y + u * dir_z);
	// Out of the doll's arm and chest capsules, and never into a wall.
	out = grip - body.origin;
	out_z = 0;
	if (vlen(out) > 1) grip += normalize(out) * 4;
	grip_z += 2;
	tracebox(body.origin, '-2 -2 -2', '2 2 2', grip, MOVE_NOMONSTERS, world);
	grip = trace_endpos;
	traceline(grip, grip + dir * (Stick_Length(w) - STICK_HAND), MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction < 1)
	{
		dir = '0 0 1';
		traceline(grip, grip + dir * (Stick_Length(w) - STICK_HAND), MOVE_NOMONSTERS, world);
	}
	if (trace_startsolid || trace_fraction < 1) { v_forward = savef; v_right = saver; v_up = saveu; return; }
	if (normal == '0 0 0') vel = vel * 0.8 + '0 0 40';
	else
	{
		// As QP_Drop throws the Quake gun off a wall.
		vel -= normal * min(0, vel * normal);
		if (vlen(vel) > 225) vel = normalize(vel) * 225;
		vel = vel * 0.68 + normal * (65 + 70 * force) + '0 0 50';
	}
	// End over end about the axis across the shaft and its travel.
	spin = crossproduct(dir, vel);
	if (vlen(spin) < 1) spin = crossproduct(dir, '0 0 1');
	if (vlen(spin) < 0.01) spin = '1 0 0';
	spin = normalize(spin) * 9 + dir * 2;
	slot = 0;
	for (i = 0; i < RM_LOOSE_MAX; i += 1)
	{
		if (!rm_loose[i]) { slot = i; break; }
		if (rm_loose[i].qr_born < rm_loose[slot].qr_born) slot = i;
	}
	RM_LooseFree(slot);
	s = spawn();
	setmodelindex(s, qp_mi);
	s.scale = 1;
	setorigin(s, grip);
	s.skeletonindex = skel_create(qp_mi, 1);
	bone = gettagindex(s, "Hand_R");
	r = crossproduct(dir, '0 0 1');
	if (vlen(r) < 0.1) r = crossproduct(dir, '1 0 0');
	r = normalize(r);
	u = crossproduct(r, dir);
	if (s.skeletonindex && bone > 0)
	{
		// The whole shaft orientation lives in the bone, not in mesh angles.
		skel_set_bone(s.skeletonindex, bone, '0 0 0', dir, r, u);
		if (QP_RagStart(s, rig, 0))
		{
			skel_ragupdate(s, sprintf("impulsebody stick %g %g %g %g %g %g", vel_x, vel_y, vel_z, spin_x, spin_y, spin_z), 0);
			s.owner = body;
			s.rm_held = w;
			s.qr_born = cltime;
			body.rm_stick = s;
			rm_loose[slot] = s;
			if (cvar("developer") >= 2) print(sprintf("stick: loose %g at %v along %v speed %.0f\n", w, grip, dir, vlen(vel)));
			v_forward = savef; v_right = saver; v_up = saveu;
			return;
		}
	}
	QP_RemoteRemoveProp(s);
	v_forward = savef; v_right = saver; v_up = saveu;
};

// Once per frame with the crash scenes (cl_main.qc), drawn like the held one.
void(float visible) RM_LooseFrame =
{
	local float i, fade;
	local entity s, body;
	local vector grip, dir, savef, saver, saveu;
	for (i = 0; i < RM_LOOSE_MAX; i += 1)
	{
		s = rm_loose[i];
		if (!s) continue;
		body = s.owner;
		if (!body || wasfreed(body) || body.rm_stick != s || !qp_mi || !cvar("cl_ragdoll_enabled")) { RM_LooseFree(i); continue; }
		if (!QP_RagPlace(s, 0, "Hand_R", Stick_Length(s.rm_held))) { RM_LooseFree(i); continue; }
		// A frozen pile body (QP_PileSolidify) takes its settled stick along.
		if (body.qpa_solid && !s.qpa_solid && skel_ragupdate(s, "still", 0)) s.qpa_solid = skel_ragupdate(s, "freeze", 0);
		if (!visible || !Scene_InPVS(s, FALSE)) continue;
		fade = body.alpha ? body.alpha : 1;
		savef = v_forward; saver = v_right; saveu = v_up;
		grip = QP_Tag(s, s.qpa_tag);
		dir = v_forward;
		Stick_Draw(s.rm_held, grip, dir, 1, fade);
		v_forward = savef; v_right = saver; v_up = saveu;
	}
};

// P2510: the same sticks drawn again, nothing else (cl_battle.qc Battle_Inset's own scene, its camera set).
void() RM_LooseDraw =
{
	local float i;
	local entity s, body;
	local vector grip, savef, saver, saveu;
	for (i = 0; i < RM_LOOSE_MAX; i += 1)
	{
		s = rm_loose[i];
		if (!s) continue;
		body = s.owner;
		if (!body || wasfreed(body) || body.rm_stick != s) continue;
		savef = v_forward; saver = v_right; saveu = v_up;
		grip = QP_Tag(s, s.qpa_tag);
		Stick_Draw(s.rm_held, grip, v_forward, 1, body.alpha ? body.alpha : 1);
		v_forward = savef; v_right = saver; v_up = saveu;
	}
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
