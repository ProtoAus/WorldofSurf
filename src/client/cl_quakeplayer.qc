#define QP_MODEL "models/wos_quake/avatar.md5"
#define QP_ANIM "progs/wos_quake/player.md5anim"
#define QP_RAGMAN "models/ragman/ragman.iqm"
#define QP_DOLL (qp_ragman ? "scripts/ragman.doll" : "scripts/wos_quake/player.doll")
#define QP_CRASHMODEL "models/wos_quake/crash.md5"
#define QP_GUNMODEL "models/wos_quake/gun.md5"
#define QP_AXEMODEL "models/wos_quake/axe.md5"
// CSQCRF_SWAPCOLORS: the lobby publishes belt/body as top/bottom, but the
// remaster's indexed MD5 skin uses its top ramp for the body and the lower
// ramp around the waist. Leave unindexed gear and other avatar types alone.
#define QP_SWAPCOLORS 32768
// ragman.py: each gait has six keys. The first nine frames also ship on older clients.
#define QP_RUN (qp_ragman ? 1 : 7)
#define QP_IDLE (qp_ragman ? 0 : 13)
#define RM_CARVE 7
#define RM_CHEER 8
#define RM_CROUCH 9
#define RM_LOW 10
#define RM_WALK 28
#define RM_BRACE 34
#define RM_TAIL_MODEL "models/ragman/ghost.iqm"
float rm_articulated, rm_neck, rm_arm, rm_tail_mi, rm_tail_checked;
entity rm_legs;
float rm_legs_checked;
float rm_legs_warm;		// P2820: poses left to draw them unseen, so their shaders are built at the map's start
#define RM_LEGSWARM 40	// a second's worth: counted, since the time goes by in the first frames after a load
#define RM_LEGS_MODEL "models/ragman/legs.iqm"
#define RM_LEGSBACK (5 + 3 * qp_self.rm_duck)	// how far behind the eye the hips hang
.float rm_legsolid;
.float rm_tail;
.vector rm_flow, rm_lag;
void(entity e, vector travel, float dt) RM_Drift;
.float rm_held, rm_propmi, rm_holdwire, rm_reloadat, rm_support, rm_alt, rm_flash;
#define RM_THREAD_TIME 3.108 // USP mode clips and the server action window
.float rm_flashroll, rm_silenced, rm_threadat;
.vector rm_grip, rm_point;
float(float w) WP_LegacyGun;
void(entity e, float visible) RM_Equip;
void(entity e, float pitch) RM_Grip;
float(float mi) RM_Launcher;      // cl_carry.qc: its handles; returns the chest's turn
float(float slot) QP_RemoteHidesBody;
.float qr_batted; // an authoritative stick launch, not a fail echo or a wall crash
void(entity e) RM_ShowProp;
void(entity modelent, entity body, float slot) PG_AddBody;
float(entity body, vector feet) PG_CarryPose;
void(entity e, vector look, float volume) RM_ShotFX;
void() RM_ClearProps;
#define QP_AXE 120
#define QP_ROCKET 108
#define QP_SHOT 114
#define QP_FIRETIME 0.25
// P2914: the axe's own poses (a run, a stand, four swings of six frames at Quake's ten or so a second)
#define QP_AXERUN 1
#define QP_AXESTAND 18
#define QP_AXETIME 0.5
.float qp_axeswing, qp_rise;
float qp_handbone, qp_gunbone, qp_axebone, qp_gearskel;
float(float w) QP_Melee = { return (w == FS_WEAPON_KNIFE || Stick_IsWeapon(w)); };
float(entity e) QP_Gear;                                        // cl_carry.qc
void(entity e) QP_GunFlash;
void(vector at, float slot) QP_Pain;
void(vector eye, vector look, float reach, float shooter) QP_ShotPain;
#define QP_SCALE_CVAR "cl_ragdoll_player_scale"
#define QP_SCALE_DEFAULT "1.33"

float clframetime; // actual presentation delta; not the stepping network time
float() quake_player_chase = #0:quake_player_chase;
float(optional vector pivot) surf_camera_view = #0:surf_camera_view;
// P2309: request the physics world even for an archived Stock (0) preference.
float(float anyprefs) quake_player_physics = #0:quake_player_physics;
float(entity e, string cmd, float pose) skel_ragupdate_scaled = #0:skel_ragupdate_scaled;
void(float mute) quake_camera_audio = #0:quake_camera_audio;
float(string name) precache_decal = #0:precache_decal;
void(float seat, string key, string value) setlocaluserinfo = #0:setlocaluserinfo;
float qp_mi, qp_spine, qp_hip, qp_chest, qp_checked, qp_advertised, qp_remote_advertised;
float qp_mount_retry, qp_physics_retry;
float qp_ragman, qp_skin;   // resolved rig and paint, not the requested mode in qp_checked
float qp_centered, qp_rmstand, qp_rmduck;
#define QP_CROWN_RAD (qp_ragman ? 7.2 : 4.9)
#define QP_SANTA_SCALE (qp_ragman ? 0.88 : 0.62)
float qp_headpose;
void() QP_RemoteReset;
void() QP_PileReset;
void() QP_PileStatus;
void(float handle) QP_TrackBlood;
float(entity e, entity gun, entity axe, float pose, float peer) QP_KeepAftermath;
float(entity e, float pose, string tag, float extent) QP_RagPlace;
void(entity body, entity live, float w, vector vel, vector normal, float force) RM_LooseThrow; // cl_carry.qc
// P2294: later files
vector(float slot) Inv_Public;
float(float slot) Inv_House;
float qp_house;
.float house_half;
.vector house_centre;
void(entity e, vector feet, vector normal, vector vel, float duck) House_Spawn;
void(entity e) House_Frame;
void(entity body, float outline, float hat, float duck, float santa) Inv_Draw;
void(vector base, vector up, vector fwd, float rad, float tall, float hat, float alpha) Inv_CrownAt;
vector inv_glowink;                 // P2797: the colour the next Inv_Draw's glow has (a battle's player), '0 0 0' the kit's
float inv_aurarec;                  // P2522: cl_inventory.qc records what a queued aura wearer is drawn with
void() Xmas_AuraSelfHat;            // cl_xmas.qc
float(float slot) Hats_Off;
float(float slot) Hats_Worn;
float(float slot) Hats_Kit;
void(float slot, entity scene, vector at, vector vel, vector normal) Hats_KnockOff;
void(entity scene) Hats_SceneGone;
void(float slot) Hats_Back;
void() QP_EnforceLimit;
float() Joke_On;
void() Joke_Warm;
void() Joke_StickCrash;
float() QP_CrashWanted;             // cl_joke.qc: the joke text or the plain ragdoll wants wall crashes
void() QP_WarmFree;
float qp_warmstage, qp_warmdrawn;   // P2294 warm-up (QP_WarmFrame / QP_WarmDraw)
float ball_on;                      // P2705: every player is drawn as the tutorial ball (cl_ballplayer.qc)
void() Ball_Refresh;
vector() Ball_LiveVel;
void(vector feet, float ducked) Ball_Self;
void(vector feet, float ducked, vector vel, float flags, float slot) Ball_Add;
float qf_ok, qf_snapt, qf_failat;   // P2294 fail body (QP_FailTrack)
entity(float slot, vector org, vector normal, vector vel, float yaw, float loss) QP_SceneSpawn;
#ifndef VF_RT_COVERAGE
#define VF_RT_COVERAGE  226     // engine Patch 871; not in fteqcc's table (cl_hudcache.qc)
#endif
entity qp_self, qp_doll, qp_ghost, qp_replay;
float qp_selfstat, qp_dolluntil, qp_wallat, qp_local_shots, qp_remote_shots, qp_splats, qp_dolls;
float qp_lastfire, qp_shotsounds, qp_impacts, qp_wallforce;
float qp_pose, qp_walluntil, qp_dollborn, qp_dollmid, qp_saveseq, qp_dollworst;
float qp_camready, qp_grounded, qp_groundfalls, qp_cracks, qp_drops;
// P2500: the local swing drawn on the click (cl_weapon.qc WP_SwingInputFrame), ahead of the server's echo.
float wp_swingat;               // cltime it started, 0 none (cl_bomb.qc / cl_battle.qc may read it)
float wp_swingalt;              // its direction: the right click
vector wp_swinglook;            // the look it was clicked with (cl_bomb.qc)
float wp_swingseq;              // the server's swing count (VM_Event / 8) when it was drawn
float wp_echo, wp_swingbody, wp_swingsound;     // the server's first-person, body and whoosh echoes still to come
float wp_fpbody, wp_fpbodyat;   // P2639: gun/knife shots your body drew on the click (WP_FireInputFrame), echoes to skip
float() WP_SwingWindow;         // how long an unconfirmed swing waits for its echo
float qp_groundtime, qp_fallspeed;
float qp_bodymi, qp_gunmi, qp_axemi;
entity qp_gun, qp_axe;
vector qp_camaim, qp_cameye, qp_camangles, qp_caminput, qp_groundprev;
vector qp_camstart, qp_camlook, qp_camfollow;
float qp_camenter, qp_camblocked;
float qp_camdist;            // P2519: the spring arm's current length
float qp_camlift;            // P2519: 0..1, how far an airborne boom is raised over a ramp lip
vector qp_campivot;          // P2519: last open point on the way to the body
void(entity body) RM_Reflex;
void(entity body) RM_SleepingFault;
float qp_camreport, qp_camyaw, qp_campitch;
float qp_hitframe, qp_hitframe2, qp_hitfrac, qp_hitbase, qp_hitbase2, qp_hitbasefrac, qp_hitscale, qp_hitducked;
vector qp_hitangles, qp_hitorigin, qp_dollblend;
float() QP_Chase;
float qp_livecamera_dist;
float qp_liveplayer, qp_freecam;
vector qp_freeangles;
vector qp_wallorg, qp_wallnormal, qp_wallvel, qp_wallpoint;
float qp_wallpoint_ok, qp_blood_warmed;
float qp_stick_report; // renew only while we actually have a crash eye
#define QP_BLOOD_CLIP 13 // PDC_SOURCE | PDC_TEXTURE_READY | PDC_NO_LIGHTMAP
float qp_blood_ready[9], qp_blood_count, qp_oil_ready[5];
.float qp_serial, qp_shotat, qp_weapon, qp_mode, qp_burst, qp_shotcount;
.float qp_dtbase, qp_stride, qp_phase, qp_motion, qp_step, qp_ducked;
.vector qp_prevorg, rm_travel, rm_plant_l, rm_plant_r;
.vector rm_drive; // signed ground travel; a reversal passes through zero
.float rm_commit; // stride amplitude, not a movement speed
.float rm_push, rm_duck, rm_step_l, rm_step_r, rm_touch_l, rm_touch_r;
.float rm_feel_l, rm_feel_r;       // P2725: when each hand last felt for a wall
.float rm_heading, rm_turn_from, rm_turn_span, rm_turn_time, rm_bat_stance;
.vector rm_shuffle; // boot yaw spread about the pelvis, left and right lift (0..1)
float rm_local_side, rm_fly_alpha;
.float rm_idle_at, rm_idle_kind, rm_idle_side, rm_idle_t, rm_idle_mix;
.float rm_seat, rm_seated, rm_riding, rm_carve, rm_probe_at, rm_supported;
.vector rm_contact;
.float rm_ride_until, rm_brace, rm_contact_drop;
// P2464 sticks: rm_hold is -1 when only the left glove holds, +1 only the right
// (the other braces on the ramp); rm_bob is the hands' step bounce and
// rm_swing_free (1 at rest) fades it and the barrel lag out of a swing.
.float rm_hold, rm_swing_free;
.vector rm_bob;
.float rm_armswing;     // the free arm's walk swing, against the leg on its side (cl_stride.qc)
.float rm_keys_known, rm_side, rm_air, rm_bank, rm_circle, rm_reverse, rm_rise, rm_land, rm_weight, rm_grounded;
.vector rm_probe_l, rm_probe_r, rm_ground_l, rm_ground_r, rm_normal_l, rm_normal_r;
.float qr_slot;    // P2294: a crash scene's player slot + 1 (declared here: the local doll has one too)
.float qr_haspose; // Forced first person can still leave a body without a camera.
.float qp_failed;  // Local fail view, independent of wall crash and joke toggles.
.float qp_hat;     // fixed at impact: -1 Santa, 1..12 crown, 17 dunce, 0 bare or knocked off

float(string path) QP_Exists =
{
	local filestream f;
	f = fopen(path, FILE_READ);
	if (f < 0) return FALSE;
	fclose(f);
	return TRUE;
};

void() QP_Register =
{
	qp_advertised = qp_remote_advertised = -1;
	// P2372: CL_Init registers the settings and legacy aliases before config load.
	registercommand("ragdoll_status");
	registercommand("ragdoll_clear");
	registercvar("cl_ragdoll_arcs", "0.5", CVAR_ARCHIVE);
	registercvar("cl_ragdoll_lod", "1", CVAR_ARCHIVE);     // P2541
	registercvar("cl_ragdoll_gear", "1", CVAR_ARCHIVE);
	registercvar("cl_ball_arrow", "1", CVAR_ARCHIVE);        // P2705
	registercvar("cl_legs", "1", CVAR_ARCHIVE);
	registercvar("cl_legs_alpha", "0.2", CVAR_ARCHIVE);      // P2915
	registercvar("cl_quake_voice", "1", CVAR_ARCHIVE);       // P2914
	registercvar("cl_body_rate", "40", CVAR_ARCHIVE);
	registercvar("cl_body_shadowrate", "100", CVAR_ARCHIVE);
	registercvar("cl_ragdoll_oil_thickness", "0.75", CVAR_ARCHIVE);
	registercvar("hud_crash_skip", "1", CVAR_ARCHIVE);        // any key or click leaves the crash camera
	// P2322 (Lex, 14 Dec): the crash camera stays on the body until a key; a cap on blood splats.
	registercvar("hud_crash_hold", "1", CVAR_ARCHIVE);        // 1: the crash camera holds on the body until you press a key
	registercommand("freecam");
	registercommand("quake_player_status");
	registercommand("quake_clear");
};

// keep: an ordinary ending (joke over, reset, load, view change) hands a working doll to
// pile-up; failures pass FALSE. Nested ifs: QC's && would still call QP_KeepAftermath.
void(string reason, float keep) QP_FreeDoll =
{
	if (qp_camready && checkbuiltin(quake_camera_audio)) quake_camera_audio(FALSE);
	qp_camready = FALSE;
	if (!qp_doll) return;
	if (qp_stick_report) localcmd("cmd stick_view 0\n");
	qp_stick_report = 0;
	Hats_Back(player_localnum);   // P2294: worn again once the camera is back (the next crash knocks it off again)
	if (qp_dolluntil && cvar("hud_joke_debug"))
		print(sprintf("quake doll: retired (%s) after %.3fs\n", reason, cltime - qp_dollborn));
	if (keep && !qp_doll.house_half)
	if (qp_dolluntil)
	if (QP_KeepAftermath(qp_doll, qp_gun, qp_axe, qp_pose, FALSE))
	{
		if (cvar("hud_joke_debug")) print(sprintf("quake pile: kept local body (%s)\n", reason));
		qp_doll = qp_gun = qp_axe = world;
		qp_pose = qp_dolluntil = 0;
		return;
	}
	if (qp_doll.skeletonindex)
	{
		if (qp_dolluntil) skel_ragupdate(qp_doll, "cleardoll", 0);
		skel_delete(qp_doll.skeletonindex);
	}
	if (qp_gun)
	{
		skel_ragupdate(qp_gun, "cleardoll", 0);
		skel_delete(qp_gun.skeletonindex);
		remove(qp_gun);
		qp_gun = world;
	}
	if (qp_axe)
	{
		skel_ragupdate(qp_axe, "cleardoll", 0);
		skel_delete(qp_axe.skeletonindex);
		remove(qp_axe);
		qp_axe = world;
	}
	if (qp_pose) skel_delete(qp_pose);
	qp_pose = 0;
	Hats_SceneGone(qp_doll);    // P2294: its knocked-off hats go with it
	remove(qp_doll);
	qp_doll = world;
	qp_dolluntil = 0;
};

void() QP_Reset =
{
	RM_Clear();
	RM_ClearProps();
	QP_FreeDoll("reset", FALSE);
	QP_RemoteReset();
	QP_PileReset();
	if (qp_headpose) skel_delete(qp_headpose);
	qp_headpose = 0;
	if (qp_self)
	{
		if (qp_self.skeletonindex) skel_delete(qp_self.skeletonindex);
		remove(qp_self);
	}
	qp_self = world;
	if (qp_ghost)
	{
		if (qp_ghost.skeletonindex) skel_delete(qp_ghost.skeletonindex);
		remove(qp_ghost);
	}
	qp_ghost = world;
	if (qp_replay)
	{
		if (qp_replay.skeletonindex) skel_delete(qp_replay.skeletonindex);
		remove(qp_replay);
		qp_replay = world;
	}
	qp_selfstat = -1;
	qp_wallat = qp_checked = qp_mi = qp_blood_warmed = qp_blood_count = 0;
	rm_tail_mi = rm_tail_checked = rm_fault_art = 0;
	rm_legs = world;
	rm_legs_checked = FALSE;
	qp_ragman = qp_skin = 0;
	qp_mount_retry = qp_physics_retry = 0;
	qp_bodymi = qp_gunmi = qp_axemi = 0;
	if (qp_gearskel) skel_delete(qp_gearskel);
	qp_gearskel = 0;
	QP_WarmFree();                              // P2294
	qp_warmstage = qp_warmdrawn = 0;
	qf_ok = FALSE;
	qf_snapt = qf_failat = 0;
};

string(float index) QP_BloodMaterial =
{
	if (qp_ragman) return sprintf("ftesurf/ragman_oil%g", index);
	return index == 0 ? "ftesurf/quake_blood_splatter" : sprintf("ftesurf/quake_blood%g", index);
};

void() QP_WarmBlood =
{
	local float i;
	local string name, image;
	if (qp_blood_warmed || !cvar("cl_ragdoll_blood") || !checkbuiltin(precache_decal)) return;
	qp_blood_warmed = TRUE;
	qp_blood_count = 0;
	for (i = 0; i <= (qp_ragman ? 4 : 8); i += 1)
	{
		if (qp_ragman)
		{
			qp_oil_ready[i] = FALSE;
			// These are five individual ship entries, not a directory glob.
			// Keep every path visible to the release literal checker.
			if (i == 0) image = "models/ragman/oil0.png";
			else if (i == 1) image = "models/ragman/oil1.png";
			else if (i == 2) image = "models/ragman/oil2.png";
			else if (i == 3) image = "models/ragman/oil3.png";
			else image = "models/ragman/oil4.png";
		}
		else image = i == 0 ? "materials/decals/blood_splatter.vtf" : sprintf("materials/decals/blood%g.vtf", i);
		if (!QP_Exists(image)) continue;
		name = QP_BloodMaterial(i);
		// Oil uses straight alpha; Source blood modulates the already-lit wall.
		if (qp_ragman)
			shaderforname(name, sprintf("{\nsort decal\npolygonoffset 1\n{\nclampmap %s\nblendfunc blend\nrgbgen identity\n}\n}\n", image));
		else
			shaderforname(name, sprintf("{\nsort decal\npolygonoffset 1\n{\nclampmap %s\nblendfunc gl_dst_color gl_src_color\nrgbgen const ( 1 1 1 )\n}\n}\n", image));
		if (precache_decal(name))
		{
			if (qp_ragman) qp_oil_ready[i] = TRUE;
			qp_blood_ready[qp_blood_count] = i;
			qp_blood_count += 1;
		}
	}
	if (cvar("hud_joke_debug") || cvar("developer") >= 2)
		print(sprintf("quake player: preloaded %g %s materials\n", qp_blood_count, qp_ragman ? "oil" : "blood"));
};

void(float ragman) QP_LoadPlayer =
{
	local string model, last;
	model = ragman ? QP_RAGMAN : QP_MODEL;
	qp_self = spawn();
	precache_model(model);
	setmodel(qp_self, model);
	qp_spine = gettagindex(qp_self, "Spine1");
	qp_hip = gettagindex(qp_self, "Hip");
	qp_chest = gettagindex(qp_self, "Spine2");
	last = frametoname(qp_self.modelindex, ragman ? RM_CHEER : 143);
	if (qp_hip <= 0 || qp_chest <= 0 || qp_spine <= 1 || !strlen(last) || (ragman && strcmp(last, "cheer")))
	{
		print(sprintf("Player rig %s did not load (model %g, spine %g, last frame '%s')\n",
		              model, qp_self.modelindex, qp_spine, last));
		remove(qp_self);
		qp_self = world;
		return;
	}
	qp_mi = qp_self.modelindex;
	qp_ragman = ragman;
	if (ragman)
	{
		rm_neck = gettagindex(qp_self, "Neck");
		rm_arm = gettagindex(qp_self, "UpperArm_L");
		rm_blink_art = (QP_Exists("models/ragman/impact_blink.png") && QP_Exists("models/ragman/impact_lid.png"));
		// The new mesh ships with the zig-zag visor. On older installs the
		// zap skin is just two live pupils; use only Xs on those wrecks.
		rm_fault_art = QP_Exists(RM_TAIL_MODEL);
		rm_articulated = (rm_neck > 0 && rm_arm > 0 && checkbuiltin(skel_postmul_bone) && !strcmp(frametoname(qp_mi, RM_BRACE), "brace"));
		return;
	}
	qp_handbone = gettagindex(qp_self, "Hand_R");
	qp_gunbone = gettagindex(qp_self, "Gun");
	qp_axebone = gettagindex(qp_self, "Axe");
	precache_model(QP_CRASHMODEL);
	precache_model(QP_GUNMODEL);
	precache_model(QP_AXEMODEL);
	setmodel(qp_self, QP_CRASHMODEL); qp_bodymi = qp_self.modelindex;
	setmodel(qp_self, QP_GUNMODEL); qp_gunmi = qp_self.modelindex;
	setmodel(qp_self, QP_AXEMODEL); qp_axemi = qp_self.modelindex;
	setmodelindex(qp_self, qp_mi);
};

// GoldSrc sends the centre of a 72/36 unit hull; Source sends feet.
vector(vector pos, float duck) QP_Feet =
{
	if (qp_centered) pos_z -= (duck ? 18 : 36);
	return pos;
};

void() QP_Refresh =
{
	local float want, mounted, h, house;
	// Legacy Stock (0) is no longer a base model. Keep the rig loaded for
	// everyone else when this account wears the inventory-only house.
	want = (cvar("cl_ragdoll_player") == 1) ? 1 : 2;
	qp_centered = FS_MovementProfileGoldSrc(serverkey("*movementprofile"));
	Ball_Refresh();
	house = ball_on ? 0 : Inv_House(player_localnum);
	if (qp_house != house)
	{
		QP_FreeDoll("model change", FALSE);
		qp_wallat = qf_ok = 0;
		qp_house = house;
		if (qp_self) qp_self.qp_dtbase = 0;
	}
	if (want != qp_checked || (qp_mount_retry > 0 && cltime >= qp_mount_retry))
	{
		mounted = FALSE;
		if (want == 1)
		if (QP_Exists("progs/wos_quake/player.md5mesh"))
			mounted = (QP_Exists(QP_ANIM) && QP_Exists("progs/wos_quake/player_00_00.lmp"));
		// A missing late mount or explicitly picking the fallback is not a rig change.
		if (qp_ragman && !mounted)
			qp_checked = want;
		else if (want != qp_checked || mounted)
		{
			if (qp_checked) QP_Reset();
			qp_checked = want;
			if (mounted) QP_LoadPlayer(FALSE);
			if (!qp_mi)
			{
				if (QP_Exists(QP_RAGMAN)) QP_LoadPlayer(TRUE);
				if (!qp_mi) print("Ragdoll Man unavailable; using the stock body.\n");
				else if (want == 1) print("Quake player unavailable; using Ragdoll Man.\n");
			}
		}
		qp_mount_retry = (want == 1 && !mounted) ? cltime + 1 : 0;
	}
	if (qp_ragman)
	{
		// Read the hull once per view, not once per player. Visor centre is 62 above the soles.
		qp_skin = RM_Paint(player_localnum + 1);
		rm_eyes = cvar("cl_ragdoll_eyes");
		rm_fly_alpha = bound(0, cvar("ghost_alpha"), 1);
		h = qp_centered ? 72 : serverkeyfloat("pm_standheight");
		qp_rmstand = (h > 0 ? h : 62) / 62;
		h = qp_centered ? 36 : serverkeyfloat("pm_duckheight");
		qp_rmduck = (h > 0 ? h : 45) / 62;
	}
	if (qp_mi && cltime >= qp_physics_retry && QP_Chase() && cvar("cl_ragdoll_enabled") && !cvar_type("physics_box3d_unitscale"))
	if (checkbuiltin(quake_player_physics))
	{
		qp_physics_retry = cltime + 1;
		quake_player_physics(1);
	}
	want = (qp_mi != 0);
	if (want != qp_advertised)
	{
		qp_advertised = want;
		// Clear the legacy shot opt-in so older servers cannot send the
		// ambiguous bit-32 suffix to a reader that treats it as ramp only.
		// P2285 _qall: receive crashes and shots for every player, including House wearers.
		if (checkbuiltin(setlocaluserinfo))
		{
			setlocaluserinfo(0, "_bat", "1"); // sound reader, independent of visual settings
			setlocaluserinfo(0, "_bat2", "1"); // P2488: STICK_EV_HIT reader
			setlocaluserinfo(0, "_bat3", "1"); // P2550: STICK_EV_WALL reader
			setlocaluserinfo(0, "_qmd5", "0");
			setlocaluserinfo(0, "_qmd5v2", want ? "1" : "0");
			setlocaluserinfo(0, "_qall", want ? "1" : "0");
		}
		else localcmd(want ? "setinfo _bat 1\nsetinfo _bat2 1\nsetinfo _qmd5 0\nsetinfo _qmd5v2 1\nsetinfo _qall 1\n"
		                   : "setinfo _bat 1\nsetinfo _bat2 1\nsetinfo _qmd5 0\nsetinfo _qmd5v2 0\nsetinfo _qall 0\n");
	}
	if (qp_mi) QP_WarmBlood();
	want = (want && !ball_on && cvar("cl_ragdoll_remote_crashes")) ? 1 : 0;
	if (want != qp_remote_advertised)
	{
		qp_remote_advertised = want;
		if (checkbuiltin(setlocaluserinfo)) setlocaluserinfo(0, "_qcrash", want ? "1" : "0");
		else localcmd(want ? "setinfo _qcrash 1\n" : "setinfo _qcrash 0\n");
	}
};

float() QP_StandingScale =
{
	local float s;
	if (qp_ragman) return qp_rmstand;
	// Older engines cannot match a scaled skin to the physics rig.
	if (!checkbuiltin(skel_ragupdate_scaled)) return 1;
	s = cvar(QP_SCALE_CVAR);
	if (!(s > 0)) s = stof(QP_SCALE_DEFAULT);
	return bound(0.75, s, 1.5);
};

float(entity e, string rig, float pose) QP_RagStart =
{
	local string cmd;
	cmd = strcat("doll ", rig, qp_ragman ? " interp water" : " interp");
	if (checkbuiltin(skel_ragupdate_scaled)) return skel_ragupdate_scaled(e, cmd, pose);
	return skel_ragupdate(e, cmd, pose);
};

// gettaginfo applies the entity origin and rotation, but not render scale.
vector(entity e, float tag) QP_Tag =
{
	local vector org;
	org = gettaginfo(e, tag);
	return e.origin + (org - e.origin) * e.scale;
};

void() QP_Status =
{
	local vector eye;
	local float head_z;
	print(sprintf("player model: %s, requested %g, skin %g\n", qp_house ? "Beta House" : (qp_ragman ? "Ragdoll Man" : (qp_mi ? "Quake" : "fallback")), qp_checked, qp_skin));
	if (!qp_house && qp_ragman && qp_self)
	{
		eye = QP_Tag(qp_self, gettagindex(qp_self, "Head")) - qp_self.origin;
		print(sprintf("Ragdoll Man: visor %.2f above feet, scale %.4f, duck %g\n", eye_z + 24 * qp_self.scale, qp_self.scale, qp_self.qp_ducked));
		if (qp_self.skeletonindex)
		{
			head_z = v_forward_z;
			QP_Tag(qp_self, qp_chest);
			print(sprintf("Ragdoll Man: head/torso aim Z %.2f/%.2f, wall reach %.2f\n", head_z, v_forward_z, qp_self.rm_push));
			print(sprintf("Ragdoll Man: air blend %.2f, bank %.2f, rise %.2f\n", qp_self.rm_weight, qp_self.rm_bank, qp_self.rm_rise));
			if (!qp_self.rm_tail) print(sprintf("Ragdoll Man: look %.1f, hips %.1f, turn %.1f, lift L/R %.2f/%.2f\n",
			    qp_self.angles_y, qp_self.rm_heading, qp_self.rm_turn_span, qp_self.rm_shuffle_y, qp_self.rm_shuffle_z));
			print(sprintf("Ragdoll Man: flyer %g, opacity %.2f, ramp grip %.2f, idle %g, seat %.2f\n", qp_self.rm_tail, qp_self.alpha, qp_self.rm_carve, qp_self.rm_idle_kind, qp_self.rm_seat));
			print(sprintf("Ragdoll Man: drift %v, trail %v, held %g, model %g, support %g, reload %g\n", qp_self.rm_flow, qp_self.rm_lag, qp_self.rm_held, qp_self.rm_propmi, qp_self.rm_support, qp_self.rm_reloadat));
		}
	}
	print(sprintf("quake player: ready %g, frames %g/%g, chase %g, Box3D plugin %g, ragdoll %g/%g\n",
	              qp_mi != 0, qp_self ? qp_self.baseframe : 0, qp_self ? qp_self.frame : 0, QP_Chase(),
	              cvar_type("physics_box3d_unitscale") != 0, qp_doll != world, qp_dolls));
	print(sprintf("quake player: shots local/remote %g/%g, last fire frame %g, spatial shots %g, blood %g, impact sounds %g\n",
	              qp_local_shots, qp_remote_shots, qp_lastfire, qp_shotsounds, qp_splats, qp_impacts));
	print(sprintf("quake player: crash camera %g, weapon drops %g, bone cracks %g, ground thuds %g\n",
	              qp_camready, qp_drops, qp_cracks, qp_groundfalls));
	print(sprintf("surf camera: mode %g, external %g, chase offset %.1f\n",
	              cvar("cl_surf_camera"), hud_external_view, qp_livecamera_dist));
	QP_PileStatus();
	RM_Status(qp_self, qp_doll);
	print(sprintf("quake player: standing scale %g, active doll scale %g (scaled physics %g)\n",
	              QP_StandingScale(), qp_doll ? qp_doll.scale : 0, checkbuiltin(skel_ragupdate_scaled)));
	print(sprintf("quake player: remote crashes %g (advertised %g)\n", cvar("cl_ragdoll_remote_crashes"), qp_remote_advertised));
	print(sprintf("quake player: jokes %g, crash mode %g, ragdoll enabled %g, ducked %g\n",
	              cvar("hud_jokes") != 0, cvar("hud_crash"), cvar("cl_ragdoll_enabled") != 0,
	              (getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED) != 0));
};

void(entity e, float wire, float weapon) QP_ReadShot =
{
	local float serial, kind;
	if (cvar("developer") >= 2) print(sprintf("pose shot: read %g type %g time %.3f\n", wire, weapon, cltime));
	serial = floor(wire / 8);
	serial += 1; // 0 means this entity has not seen a shot yet.
	if (e.qp_serial == serial && e.qp_weapon == weapon && cltime - e.qp_shotat < 1) return;
	e.qp_serial = serial;
	kind = (wire & 3);
	if (kind == FS_WEV_MODE) return;
	if (e == qp_self) if (wp_swingbody) if (Stick_IsWeapon(weapon)) if (cltime - wp_swingat < WP_SwingWindow())
	{	// P2500: the echo of the swing drawn on the click keeps its start
		wp_swingbody = FALSE;
		return;
	}
	if (e == qp_self) if (wp_fpbody > 0) if (!Stick_IsWeapon(weapon)) if (!PG_IsWeapon(weapon))
	{	// P2639: so does a gun's or the knife's
		wp_fpbody -= 1;
		return;
	}
	if (e == qp_self) qp_local_shots += 1;
	else qp_remote_shots += 1;
	e.qp_weapon = weapon;
	e.rm_reloadat = 0;
	e.rm_alt = kind == FS_WEV_ALT;
	e.qp_mode = ((wire & 4) != 0);
	// Only the owner can opt into the inverted first-person USP-S mode.
	if (weapon == FS_WEAPON_USP && e == qp_self && WP_LegacyGun(weapon)) e.qp_mode = !e.qp_mode;
	e.qp_shotat = cltime + 0.0001;
	e.qp_shotcount = e.qp_burst = (kind == FS_WEV_BURST ? 3 : 1);
	e.qp_axeswing = floor(random() * 3.999);        // P2914: W_FireAxe picks one of four too
};

// P2914 (Lex: "grunts correctly when hit and jumps"): the Quake player's own voice, from the viewer's mounted PAK. As
// in Quake: one sample for a jump, one of six at random for pain, and half a second before the same player's next.
#define QP_VOICEGAP 0.5
float qp_painat[QP_NET_SLOTS + 1];
float qp_voices;                // developer 2 and quake_player_status count them
float(string sample, float volume, vector at, float own) QP_Voice =
{
	volume *= bound(0, cvar("cl_quake_voice"), 1) * bound(0, cvar("cl_ragdoll_sfx"), 1);
	if (qp_ragman || !qp_mi || volume <= 0) return FALSE;
	if (!QP_Exists(strcat("sound/", sample))) return FALSE;
	if (own) localsound(sample, 0, volume);         // it goes with you, however fast
	else pointsound(at, sample, volume, ATTN_NORM);
	qp_voices += 1;
	if (cvar("developer") >= 2) print(sprintf("quake voice: %s at %v\n", sample, at));
	return TRUE;
};

// slot: whose (0-based), or -1
void(vector at, float slot) QP_Pain =
{
	local float i;
	if (qp_ragman || !qp_mi) return;
	if (slot < 0 || slot >= QP_NET_SLOTS) slot = QP_NET_SLOTS;
	else if (Inv_House(slot)) return;
	i = qp_painat[slot];
	if (cltime >= i && cltime < i + QP_VOICEGAP) return;
	if (QP_Voice(sprintf("wos_quake/pain%g.wav", 1 + floor(random() * 5.999)), 0.9, at, FALSE)) qp_painat[slot] = cltime;
};

// Your own jump: cl_gameaudio.qc's edge, which a landing and jump within one frame can't hide.
void() QP_JumpSelf =
{
	if (qp_ragman || qp_house || ball_on) return;
	QP_Voice("wos_quake/jump.wav", 0.6, pmove_org, TRUE);
};

// Another player's: the stream carries no jump, but a body off the ground that turns to rise at a jump's speed has
// made one. A ramp, a booster, noclip and a warp rise too: those wait until the body comes down again.
void(entity e, float vz, float grounded, float counts, vector at) QP_JumpSeen =
{
	if (!counts || vz > 340) { e.qp_rise = FALSE; return; }
	if (grounded || vz < 60) { e.qp_rise = TRUE; return; }
	if (vz < 200 || !e.qp_rise) return;
	e.qp_rise = FALSE;
	QP_Voice("wos_quake/jump.wav", 0.7, at + '0 0 40', FALSE);
};

string(entity e) QP_ShotSound =
{
	local string sample;
	if (PG_IsWeapon(e.qp_weapon))
		sample = strcat(e.qp_weapon == FS_WEAPON_PORTALGUN2 ? "ftesurf/pg2/" : "weapons/portalgun/",
		                e.qp_mode ? "portalgun_shoot_red1.wav" : "portalgun_shoot_blue1.wav");
	else if (e.qp_weapon == FS_WEAPON_KNIFE) sample = "weapons/knife/knife_slash1.wav";
	else if (e.qp_weapon == FS_WEAPON_USP) sample = e.qp_mode ? "weapons/usp/usp1.wav" : "weapons/usp/usp_unsil-1.wav";
	else if (e.qp_weapon == FS_WEAPON_SCOUT) sample = "weapons/scout/scout_fire-1.wav";
	else sample = "weapons/glock/glock18-1.wav";
	if (!qp_ragman && e.qp_weapon == FS_WEAPON_KNIFE)      // P2914: it is his axe
	if (QP_Exists("sound/wos_quake/axe.wav")) return "wos_quake/axe.wav";
	if (QP_Exists(strcat("sound/", sample))) return sample;
	if (qp_ragman || PG_IsWeapon(e.qp_weapon)) return "";
	sample = e.qp_weapon == FS_WEAPON_KNIFE ? "wos_quake/axe.wav" : "wos_quake/shot.wav";
	return QP_Exists(strcat("sound/", sample)) ? sample : "";
};

float rm_localshot;
void(entity e, vector look) QP_SpatialShot =
{
	local float volume;
	local string sample;
	// RL_FireFX / RL_Net already play the predicted or remote launch.
	if (Stick_IsWeapon(e.qp_weapon) || e.qp_weapon == FS_WEAPON_ROCKET) return;
	volume = bound(0, cvar("cl_ragdoll_sfx"), 1) * bound(0, cvar("cl_weapon_sfx"), 1);
	// Missing cosmetic props mustn't suppress a real contact. Only the
	// muzzle flash needs a matching model (checked by RM_ShowProp).
	if (qp_ragman && !e.rm_tail)
	{
		RM_ShotFX(e, look, volume);
		if (e.qp_weapon == FS_WEAPON_KNIFE) return; // one miss, hit or wall sound
	}
	if (!qp_ragman && !PG_IsWeapon(e.qp_weapon) && e != qp_self)
	{	// P2914. Your own shots: QP_SelfFrame.
		// The knife's mode is the server's word that the swing met a player: Quake's axe has a sound for that.
		if (e.qp_weapon == FS_WEAPON_KNIFE && e.qp_mode) QP_Voice("wos_quake/axhit.wav", volume, e.origin + '0 0 16', FALSE);
		QP_ShotPain(e.origin + '0 0 1' * ((e.qp_ducked ? 47 : 64) - 24 * e.scale), look, e.qp_weapon == FS_WEAPON_KNIFE ? 80 : 8192, Battle_OwnerSlot1(e) - 1);
	}
	if (!volume) return;
	sample = QP_ShotSound(e);
	if (strcmp(sample, ""))
	{
		pointsound(e.origin + '0 0 16', sample, volume * 0.8, ATTN_NORM);
		qp_shotsounds += 1;
	}
};

// Authored fallback for compatibility and ragdoll snapshots.
void(entity e, float first, float phase) RM_Gait =
{
	local float key;
	phase -= 6 * floor(phase / 6);
	key = floor(phase);
	e.frame = e.baseframe = first + key;
	e.frame2 = e.baseframe2 = first + ((key + 1) % 6);
	e.lerpfrac = e.baselerpfrac = phase - key;
};

void(entity e, float pitch, float grounded, float dt, float travel) RM_LivePose;

// Locomotion follows rendered distance, so it
// also works for unwatched pose streams (which don't send the velocity block).
void(entity e, vector feet, vector look, float grounded, float ducked, float reset, float audible) QP_Pose =
{
	local float dt, dist, speed, a, b, frac, shotage, fire, f, n, volume, live, model, run, melee;
	local vector delta;
	local string step, snow;
	model = e.rm_tail ? rm_tail_mi : qp_mi;
	if (e.modelindex != model) setmodelindex(e, model);
	e.skin = qp_ragman ? RM_Paint(Battle_OwnerSlot1(e)) : 0;
	if (qp_ragman && rm_eyes)
	{
		if (!reset && cltime < e.rm_zap_until) e.skin += RM_ZAP;
		else e.skin += RM_Blink(e, cltime);
	}
	e.qp_ducked = ducked != 0;
	live = (qp_ragman && rm_articulated);
	if (live && !e.skeletonindex) e.skeletonindex = skel_create(qp_mi);
	if (!e.skeletonindex) live = FALSE;
	// The bent pose puts the visor at 45 instead of 62. Never resize an
	// articulated player mid-stride; only old model files need that fallback.
	if (qp_ragman) e.scale = (ducked && !live) ? qp_rmduck : qp_rmstand;
	else e.scale = QP_StandingScale() * (ducked ? 0.85 : 1);
	setorigin(e, feet + [0, 0, 24 * e.scale]);
	e.angles = [0, look_y, 0];
	dt = cltime - e.qp_dtbase;
	delta = feet - e.qp_prevorg;
	if (live && !e.rm_riding && e.qp_dtbase && dt > 0 && dt < 0.25 && delta * delta > 64 * 64 && PG_CarryPose(e, feet))
	{
		delta = feet - e.qp_prevorg;
		reset = FALSE;
	}
	dist = vlen([delta_x, delta_y, 0]);
	if (reset || !e.qp_dtbase || dt < 0 || dt > 0.35 || vlen(delta) > (e.rm_riding ? max(128, 3500 * dt) : (e.rm_tail ? max(128, 1600 * dt) : 128)))
	{
		e.qp_motion = e.qp_stride = e.rm_push = 0;
		e.rm_step_l = e.rm_step_r = e.rm_touch_l = e.rm_touch_r = 0;
		e.rm_duck = e.qp_ducked;
		// A slow render frame can trip the motion reset in a stationary
		// glance. Keep just the planted heading/step if the feet didn't
		// move. Cuts, model changes, long absences and warps still reseed.
		if (reset || !e.qp_dtbase || dt <= 0.35 || dt >= 0.75 || !grounded || !e.rm_grounded || vlen(delta) > 0.1)
		{
			e.rm_heading = look_y;
			e.rm_turn_span = e.rm_turn_time = e.rm_bat_stance = 0;
			e.rm_shuffle = '0 0 0';
		}
		// Feet reset on a 350 ms hitch, but a three-second hand action
		// can still finish. Only snap the prop after a real discontinuity.
		if (reset || !e.qp_dtbase || dt < 0 || dt >= RM_THREAD_TIME) e.rm_holdwire = e.rm_threadat = 0;
		e.rm_travel = e.rm_flow = e.rm_lag = e.rm_drive = '0 0 0';
		e.rm_commit = 0;
		e.rm_normal_l = e.rm_normal_r = '0 0 0';
		e.rm_idle_at = e.rm_idle_kind = e.rm_idle_mix = e.rm_seated = 0;
		e.rm_carve = e.rm_probe_at = e.rm_supported = e.rm_ride_until = 0;
		e.rm_plane = '0 0 0';
		e.rm_air = e.rm_weight = !grounded;
		e.rm_circle = e.rm_reverse = e.rm_bank = e.rm_rise = e.rm_land = 0;
		delta = '0 0 0';
		dist = 0;
	}
	// On a straight jump prediction may stop 1-2 units above the start
	// platform with zero velocity but without the grounded bit. Verify
	// walkable support for the pose only, never alter movement or its flags.
	if (live && (e == qp_self || e == qp_ghost) && !e.rm_tail && !e.rm_riding && !grounded && pmove_vel_z == 0 && fabs(delta_z) < 3)
	{
		// At rest trust the server's hull contact: a rotated cube's last
		// supporting corner can be outside the cosmetic collision mesh.
		// During prediction gaps check the footprint, not just its centre.
		if (getstatf(STAT_FS_FLAGS) & FL_ONGROUND) grounded = TRUE;
		else
		{
			tracebox(feet + '0 0 2', PM_HULL_MINS, '16 16 1', feet - '0 0 2.25', MOVE_NOMONSTERS | 512 /* MOVE_HITPROPS */, world);
			if (!trace_startsolid && trace_fraction < 1 && trace_plane_normal_z >= 0.7) grounded = TRUE;
		}
	}
	if (live && dt > 0 && (!grounded || e.rm_air > 0))
	{
		if (e == qp_self) e.rm_side = rm_local_side;
		else if (!e.rm_keys_known)
		{
			makevectors(e.angles);
			e.rm_side = bound(-1, delta * v_right / max(160 * dt, dist), 1);
		}
		if (!grounded)
		{
			// Carry the planted points through lift-off, so the jump starts
			// from this footfall instead of stretching back to the platform.
			e.rm_plant_l += delta;
			e.rm_plant_r += delta;
			e.rm_ground_l += delta;
			e.rm_ground_r += delta;
			e.rm_rise += (bound(-1, delta_z / (dt * 265), 1) - e.rm_rise) * min(1, dt * 14);
		}
	}
	if (dt > 0)
	{
		if (live && e.rm_tail) RM_Drift(e, delta, dt);
		e.qp_dtbase = cltime;
		e.qp_prevorg = feet;
		speed = min(420, dist / dt);
		e.qp_motion += (speed - e.qp_motion) * min(1, dt * 16);
		if (live && e.rm_riding && e != qp_self) e.rm_surfvel = delta / dt;
		if (!grounded) e.qp_stride = 0;
		else if (live)
		{
			// P2416. Separate intent from travel distance. Reversing A/D
			// cancels the last sample instead of restarting a full stride.
			if (dist > 0.001)
				e.rm_drive += ([delta_x, delta_y, 0] / dist - e.rm_drive) * (1 - pow(2.71828183, -16 * dt));
			else if (e.qp_motion < 8) e.rm_drive = '0 0 0';
			e.rm_travel += (e.rm_drive - e.rm_travel) * (1 - pow(2.71828183, -23 * dt));
			e.rm_commit += (min(1, vlen(e.rm_travel) * 1.15) - e.rm_commit) * (1 - pow(2.71828183, -13 * dt));
		}
		else if (e.qp_motion > 15)
			e.qp_phase += min(dist, 420 * dt) / 25;
	}
	e.qp_phase -= 6 * floor(e.qp_phase / 6);
	e.basebone = qp_spine;
	if (live)
	{
		RM_Equip(e, audible || e == qp_self || e == qp_ghost);
		RM_LivePose(e, look_x, grounded, bound(0, dt, 0.12), dist);
	}
	else
	{
		run = QP_RUN; a = QP_IDLE;
		if (!qp_ragman)
		{	// P2914: the axe for a knife or a stick, and what he really holds for the rest (QP_Gear draws it)
			RM_Equip(e, audible || e == qp_self || e == qp_ghost);
			if (QP_Melee(e.rm_held)) { run = QP_AXERUN; a = QP_AXESTAND; }
		}
		b = a; frac = 0;
		if (!grounded) { a = qp_ragman ? RM_CARVE : run + 2; b = a; }
		else if (e.qp_motion > 15)
		{
			f = floor(e.qp_phase);
			a = run + f;
			b = run + ((f + 1) % 6);
			frac = e.qp_phase - f;
		}
		e.baseframe = a; e.baseframe2 = b; e.baselerpfrac = frac;
		e.frame = a; e.frame2 = b; e.lerpfrac = frac;
	}

	volume = bound(0, cvar("cl_ragdoll_sfx"), 1);
	if (audible && volume && grounded && !ducked && e.qp_motion > 70 && dist > 0)
	{
		e.qp_stride += dist;
		if (e.qp_stride >= 75)
		{
			e.qp_stride = 0;
			step = sprintf("player/footsteps/concrete%g.wav", e.qp_step + 1);
			snow = Xmas_QuakeStep(feet, e.qp_step);     // P2287: "" off the snow
			e.qp_step = (e.qp_step + 1) % 4;
			if (strcmp(snow, ""))
				pointsound(feet, snow, volume * 0.3, ATTN_NORM);
			else if (QP_Exists(strcat("sound/", step)))
				pointsound(feet, step, volume * 0.28, ATTN_NORM);
			else if (!qp_ragman)
			if (QP_Exists("sound/wos_quake/step.wav"))
				pointsound(feet, "wos_quake/step.wav", volume * 0.16, ATTN_NORM);
		}
	}

	if (!e.qp_shotat) return;
	shotage = max(0, cltime - e.qp_shotat);
	if (qp_ragman)
	{
		if (!live && shotage < QP_FIRETIME)
		{
			e.frame2 = RM_CHEER;
			e.lerpfrac = sin(shotage * (3.141593 / QP_FIRETIME));
		}
	}
	else if (shotage < (QP_Melee(e.qp_weapon) ? QP_AXETIME : QP_FIRETIME))
	{
		fire = QP_SHOT;
		melee = QP_Melee(e.qp_weapon);
		if (melee) fire = QP_AXE + 6 * e.qp_axeswing;
		if (e.qp_weapon == FS_WEAPON_SCOUT || e.qp_weapon == FS_WEAPON_ROCKET || PG_IsWeapon(e.qp_weapon)) fire = QP_ROCKET;
		f = min(5, shotage * (melee ? 11 : 24));
		e.frame = fire + floor(f);
		e.frame2 = fire + min(5, floor(f) + 1);
		e.lerpfrac = f - floor(f);
		qp_lastfire = e.frame;
	}
	if (e.qp_burst <= 0) return;
	n = e.qp_shotcount - e.qp_burst;
	if (shotage < n * 0.06) return;
	e.qp_burst -= 1;
	if (shotage - n * 0.06 >= 0.2) return;
	if (!qp_ragman && e.rm_held == e.qp_weapon && !QP_Melee(e.rm_held) && !PG_IsWeapon(e.rm_held) && e.rm_held != FS_WEAPON_ROCKET)
	if (!(e.rm_held == FS_WEAPON_USP && e.qp_mode))
		QP_GunFlash(e);
	// Only the final camera knows whether the chase sweep succeeded. Never
	// double the first-person event, even when a wall blocks the chase eye.
	if (e == qp_self && live) rm_localshot = TRUE;
	else if (audible) QP_SpatialShot(e, look);
};

float() QP_Chase =
{
	if (!qp_mi) return FALSE;
	if (checkbuiltin(surf_camera_view)) return surf_camera_view();
	if (!checkbuiltin(quake_player_chase)) return FALSE;
	return quake_player_chase();
};

// A solo Bomb Surf knockout is a launch, not an opt-in wall crash. QP_Chase
// still honours always-first-person, and another standing player gets spectated.
float qp_burstat;                // P2807: you blew up, knocked out of a tournament (cl_bomb.qc Bomb_Burst)
float() QP_LaunchWanted = { return (btl_bomb || QP_CrashWanted() || (qp_burstat && cltime - qp_burstat < 4)); };
.float qp_sawko;

// P2443: the arm rotates around the eye, but frame the torso, not the
// empty space above the head. Use the actual clipped eye in either room.
vector(vector eye, vector cam) QP_FreecamLook =
{
	local vector ang;
	ang = vectoangles(eye - '0 0 18' - cam);
	ang_x = -ang_x;
	if (ang_x < -180) ang_x += 360;
	return ang;
};

float(vector eye, vector dest) PG_ChaseView;
float() QP_ApplyLiveView =
{
	local vector eye, dest;
	local float dist, back, up, right;
	if (cvar("cl_surf_camera") != 1 || !checkbuiltin(surf_camera_view)) return FALSE;
	if (!surf_camera_view())
	{
		qp_freecam = FALSE;
		return FALSE;
	}
	eye = getproperty(VF_ORIGIN);
	// P2416: this separate sweep used to bypass the engine chase cvars.
	// Keep the lift world vertical, even when looking straight down. Sweep
	// the combined offset so a shoulder view can't pass through corners.
	back = bound(0, cvar("chase_back"), 256) * (ball_on ? 1.75 : 1);     // P2705: room for the ball and its arrow
	right = bound(-96, cvar("chase_right"), 96);
	up = bound(-96, cvar("chase_up") - cvar("chase_down"), 96);
	if (qp_freecam)
	{
		// A centred arm can swing all the way around even with a shoulder
		// offset configured. Leave the normal chase settings untouched.
		makevectors(qp_freeangles);
		dest = eye - max(36, back) * v_forward;
	}
	else
	{
		makevectors(getproperty(VF_ANGLES));
		dest = eye - back * v_forward + right * v_right + [0, 0, up];
	}
	if (PG_ChaseView(eye, dest)) return TRUE;
	tracebox(eye, '-8 -8 -8', '8 8 8', dest, MOVE_NOMONSTERS, world);
	dest = trace_endpos;
	dist = vlen(dest - eye);
	// Don't put the camera inside the avatar if there's no room behind it.
	if (trace_startsolid || trace_allsolid || !(dist >= 26)) return FALSE;
	if (!surf_camera_view(eye)) return FALSE;
	qp_livecamera_dist = dist;
	if (qp_freecam) setproperty(VF_ANGLES, QP_FreecamLook(eye, dest));
	setproperty(VF_ORIGIN, dest);
	return TRUE;
};

// Save the last live pose. Only a server stick hit queues a zero normal.
void(vector org, vector normal, vector vel, float lost, float endtime) QP_QueueCrash =
{
	if (!qp_self || !QP_Chase()) return;
	qp_wallorg = org;
	qp_wallnormal = normal;
	qp_wallvel = vel;
	qp_wallforce = bound(0, (lost - 85) / 625, 1);
	qp_walluntil = endtime;
	qp_saveseq = SaveEvent_Seq();
	qp_hitangles = qp_self.angles;
	qp_hitorigin = qp_self.origin;
	qp_hitframe = qp_self.frame;
	qp_hitframe2 = qp_self.frame2;
	qp_hitfrac = qp_self.lerpfrac;
	qp_hitbase = qp_self.baseframe;
	qp_hitbase2 = qp_self.baseframe2;
	qp_hitbasefrac = qp_self.baselerpfrac;
	qp_hitscale = qp_self.scale;
	qp_hitducked = qp_self.qp_ducked;
	qp_wallat = cltime + 0.0001;
};

vector(vector org, vector normal) QP_TraceWallPoint =
{
	local vector ray;
	local float i, z;
	for (i = 0; i < 3; i += 1)
	{
		z = (i == 0 ? 40 : (i == 1 ? 28 : 54));
		ray = org + [0, 0, z] + normal * 2;
		traceline(ray, ray - normal * 44, MOVE_NOMONSTERS, world);
		if (trace_fraction < 1 && !trace_startsolid && trace_plane_normal * normal > 0.8)
			return trace_endpos;
	}
	return org + '0 0 40';
};

void() QP_FindWallPoint =
{
	qp_wallpoint = QP_TraceWallPoint(qp_wallorg, qp_wallnormal);
	qp_wallpoint_ok = (trace_fraction < 1 && !trace_startsolid && trace_plane_normal * qp_wallnormal > 0.8);
	if (qp_wallpoint_ok) qp_wallnormal = trace_plane_normal;
};

void(vector point, vector plane, vector velocity, float force) QP_Blood =
{
	local vector side, tangent, along, pos, normal, decalaxis;
	local float radius, smear, speed, i, count, first, size, roll, handle, lifetime;
	local float mode, thickness, oil, liquid;
	local string tex;
	mode = floor(cvar("cl_ragdoll_blood"));
	if (mode < 1 || !cvar("vbsp_decals") || !qp_blood_count) return;
	traceline(point + plane * 4, point - plane * 8, MOVE_NOMONSTERS, world);
	if (cvar("developer") >= 2) print(sprintf("blood: at %v on '%s' flags %g frac %g ent %g, 32 behind: %g\n", point, trace_surfacename, (float)trace_surfaceflags, trace_fraction, num_for_edict(trace_ent), pointcontents(point - plane * 32)));
	if (Decal_TraceSky() || Decal_TraceSkyGlass(plane)) return;
	tangent = velocity - plane * (velocity * plane);
	speed = vlen(tangent);
	side = normalize(crossproduct(plane, fabs(plane_z) > 0.95 ? '1 0 0' : '0 0 1'));
	if (speed > 80) side = normalize(crossproduct(plane, tangent));
	along = crossproduct(side, plane);
	radius = 16 + force * 31;
	smear = 1 + bound(0, speed / 470, 0.8);
	count = 2 + floor(force * 3.99);
	thickness = oil = 0;
	if (qp_ragman)
	{
		// Only indices 0, 3 and 4 are oil. Missing art must not shift a
		// coolant into the oil slot on an old or incomplete install.
		thickness = bound(0, cvar("cl_ragdoll_oil_thickness"), 1);
		oil = thickness < 0.33 ? 3 : (thickness >= 0.67 ? 4 : 0);
		if (!qp_oil_ready[oil]) oil = 0;
		if (!qp_oil_ready[oil]) return;
		smear = 1 + (smear - 1) * (1 - thickness * 0.85);
		count = max(2, count - floor(thickness * force * 2.5));
	}
	first = qp_ragman ? 0 : floor(random() * qp_blood_count);
	lifetime = cvar("cl_ragdoll_pileup") ? 0 : 12;
	for (i = 0; i < count; i += 1)
	{
		if (qp_ragman)
		{
			liquid = oil;
			if (mode == 2 && i)
			if (random() < 0.2) liquid = random() < 0.5 ? 1 : 2;
			tex = QP_BloodMaterial(qp_oil_ready[liquid] ? liquid : oil);
		}
		else tex = QP_BloodMaterial(qp_blood_ready[(first + i) % qp_blood_count]);
		pos = point;
		normal = plane;
		decalaxis = side;
		size = radius;
		if (i > 0)
		{
			pos += (along * (0.25 + random() * 0.85) + side * (random() - 0.5) * 1.65) * radius * (1 - 0.43 * thickness);
			traceline(pos + normal * 12, pos - normal * 10, MOVE_NOMONSTERS, world);
			if (trace_fraction >= 1 || trace_startsolid || trace_plane_normal * normal < 0.85 || Decal_TraceSky()) continue;
			pos = trace_endpos;
			roll = (random() - 0.5) * 1.6;
			decalaxis = normalize(side * cos(roll) + along * sin(roll));
			size *= qp_ragman ? (0.14 + random() * 0.23 + 0.12 * thickness) : (0.36 + random() * 0.32);
		}
		handle = adddecal_static(tex, pos + normal * 0.5, normal / 6, decalaxis / size,
		                         '1 1 1', [1, smear, lifetime], [0, 1, QP_BLOOD_CLIP], '0 1 0');
		if (handle > 0) { QP_TrackBlood(handle); qp_splats += 1; }
	}
};

void(vector at, float loudness, float crack) QP_BodySound =
{
	local float take, volume;
	local string sample;
	volume = bound(0, cvar("cl_ragdoll_impact_volume"), 1) * loudness;
	if (volume <= 0) return;
	if (qp_ragman)
		sample = sprintf("ragman/impact%g.wav", min(3, 1 + floor(random() * 3)));
	else if (crack)
	{
		sample = "physics/flesh/flesh_bloody_break.wav";
	}
	else
	{
		take = 1 + floor(random() * 6);
		sample = sprintf("physics/body/body_medium_impact_hard%g.wav", take);
	}
	if (!QP_Exists(strcat("sound/", sample))) return;
	pointsound(at, sample, volume, ATTN_NORM);
	if (crack) qp_cracks += 1;
	else qp_groundfalls += 1;
	if (cvar("hud_joke_debug")) print(sprintf("quake impact: %s\n", sample));
};

void(vector point, float force, float house) QP_ImpactSound =
{
	local string sample;
	local float volume, take;
	volume = bound(0, cvar("cl_ragdoll_impact_volume"), 1);
	if (!volume) return;
	take = 1 + floor(random() * 3);
	if (qp_ragman || house)
		sample = sprintf("ragman/impact%g.wav", min(3, take));
	else if (force >= 0.34)
		sample = sprintf("physics/flesh/flesh_impact_hard%g.wav", take);
	else
		sample = sprintf("physics/body/body_medium_impact_soft%g.wav", take);
	if (!QP_Exists(strcat("sound/", sample)))
		sample = sprintf("physics/concrete/concrete_impact_hard%g.wav", take);
	if (!QP_Exists(strcat("sound/", sample))) return;
	pointsound(point, sample, volume * (0.44 + force * 0.52), ATTN_NORM);
	qp_impacts += 1;
	if (cvar("hud_joke_debug")) print(sprintf("quake impact: %s, strength %.2f\n", sample, force));
	if (!house && !qp_ragman && force >= 0.34) QP_BodySound(point, 0.34 + 0.38 * force, TRUE);
};

// Probe the stationary face again at spawn. Bound the contact patch by
// matching traces along the wall instead of blocking a neighbouring lane.
float(vector p, vector normal) QP_SameWall =
{
	traceline(p + normal * 4, p - normal * 4, MOVE_NOMONSTERS, world);
	// Kitsune includes a stationary brush proxy, not just worldspawn.
	return (trace_ent.movetype == MOVETYPE_NONE && trace_ent.velocity == '0 0 0' && !trace_startsolid && trace_fraction < 1 &&
	        trace_plane_normal * normal > 0.995 && fabs((trace_endpos - p) * normal) < 1);
};

vector(entity doll, vector normal, vector hit, float hit_ok, vector blend) QP_ImpactWall =
{
	local float side, width, half, slack, active;
	local vector tangent, mid;
	if (!hit_ok) return blend;
	// Keep the first 100 ms of visual handoff off the wall. A stride reaches
	// past the 16-unit player hull; preserve tangential and vertical motion.
	slack = max(0, (doll.origin - hit) * normal - 24 * doll.scale);
	blend -= normal * min(0, blend * normal + slack);
	if (fabs(normal_z) >= 0.25) return blend;
	if (!QP_SameWall(hit, normal)) return blend;
	tangent = normalize([-normal_y, normal_x, 0]);
	mid = hit;
	half = 0;
	for (side = -1; side <= 1; side += 2)
	{
		for (width = 8; width <= 40; width += 8)
			if (!QP_SameWall(hit + tangent * (width * side), normal)) break;
		width = (width - 8) * 0.5;
		half += width;
		mid += tangent * (width * side);
	}
	if (half < 4) return blend;
	active = skel_ragupdate(doll, sprintf("impactwall %.8g %.8g %.8g %g %g %g %g", mid_x, mid_y, mid_z, normal_x, normal_y, normal_z, half), 0);
	if (cvar("hud_joke_debug") >= 2) print(sprintf("ragdoll: impact wall %g, width %g, blend %v\n", active, half * 2, blend));
	return blend;
};

void(entity doll, vector normal, vector velocity, float force, vector hit, float hit_ok, vector blendoffset) QP_SeedDoll =
{
	local vector carry, recoil, chest, center, lever, swing, slide;
	local float incoming, push, blend;
	// Strip inward speed to bound the sideways slide separately. Feed it back
	// only on traced contacts, never on a fail teleport or an unmatched peer.
	incoming = max(0, -(velocity * normal));
	carry = velocity + normal * incoming;
	slide = [carry_x, carry_y, 0];
	if (vlen(slide) > 260) slide = normalize(slide) * 260;
	carry = slide * 0.72 + [0, 0, bound(-245, carry_z * 0.7, 165)];
	recoil = normal * (30 + 75 * force);
	blend = hit_ok ? bound(0, cvar("cl_ragdoll_throw"), 1) : 0;
	push = min(360, incoming) * blend;
	carry -= normal * push;
	chest = carry + recoil * (1 - blend);
	center = QP_Tag(doll, qp_chest);
	if (!hit_ok) hit = center;
	lever = hit - center;
	lever -= normal * (lever * normal);
	if (vlen(lever) > 15) lever = normalize(lever) * 15;
	swing = crossproduct(lever, recoil) / 210 + crossproduct(carry, normal) / 105;
	if (doll.qr_batted)
	{
		// The server already chose the launch vector. Don't apply wall-slide
		// damping; give the chest a little end-over-end rotation instead.
		// P2464: a lance tip launches at ~850 (sv_stick.qc Stick_Sample).
		carry = velocity;
		if (vlen(carry) > 900) carry = normalize(carry) * 900;
		slide = [carry_x, carry_y, 0];
		chest = carry + slide * 0.28;
		swing = crossproduct('0 0 1', carry) / 72;
	}
	if (vlen(swing) > 6) swing = normalize(swing) * 6;
	skel_ragupdate(doll, sprintf("impulse %g %g %g", carry_x, carry_y, carry_z), 0);
	skel_ragupdate(doll, sprintf("impulsebody chest %g %g %g %g %g %g",
	                              chest_x, chest_y, chest_z, swing_x, swing_y, swing_z), 0);
	if (doll.qr_batted)
	{
		// Lead with the chest, trail the boots. A uniform velocity alone
		// translates the entire figure almost upright until it lands.
		slide = carry - slide * 0.55;
		skel_ragupdate(doll, sprintf("impulsebody %s %g %g %g", qp_ragman ? "lshin" : "leftshin", slide_x, slide_y, slide_z), 0);
		skel_ragupdate(doll, sprintf("impulsebody %s %g %g %g", qp_ragman ? "rshin" : "rightshin", slide_x, slide_y, slide_z), 0);
	}
	// Start one short-circuit budget per wreck, including fail drops.
	if (qp_ragman)
	{
		doll.rm_wrecked = cltime;
		doll.rm_prev_hip = QP_Tag(doll, qp_hip);
		doll.rm_wet = (pointcontents(doll.rm_prev_hip) == CONTENT_WATER);
		if (rm_eyes && rm_fault_art) doll.rm_glitch_until = cltime + 0.28;
	}
	// Crossing a fail volume is not a wall impact. Wait for solid contact.
	if (qp_ragman && normal != '0 0 0') RM_Impact(doll, center, normal, hit_ok ? incoming : 0, force, blendoffset);
	else if (qp_ragman)
	{
		// A thin floor trigger can leave no full step before first contact.
		doll.rm_sample_at = cltime;
		doll.rm_velocity = carry;
	}
	if (cvar("hud_joke_debug") >= 2)
		print(sprintf("ragdoll: entry %.1f, throw %.1f, carry %v, chest spin %v\n", incoming, push, carry, swing));
};

.vector qp_dropseed;
// P2914: which of Quake's own weapons e is drawn with: 1 the gun (also with no body or no model to go by), 2 the axe,
// 0 neither (a mounted gun, a portal gun, a stick).
float(entity e) QP_GearKind =
{
	if (!e || !e.rm_held) return 1;
	if (e.rm_held == FS_WEAPON_KNIFE) return 2;
	return (Stick_IsWeapon(e.rm_held) || e.rm_propmi) ? 0 : 1;
};

entity(entity doll, float pose, float mi, float axe, vector normal, vector velocity, float force) QP_Drop =
{
	local entity e;
	local vector carry, spin, out;
	local string rig, bone;
	rig = axe ? "scripts/wos_quake/axe.doll" : "scripts/wos_quake/gun.doll";
	bone = axe ? "Axe" : "Gun";
	if (!mi || !QP_Exists(rig)) return world;
	e = spawn();
	setmodelindex(e, mi);
	e.scale = doll.scale;
	// P2322 (Lex, 14 Dec: "the axe gets stuck under the arm and follows the ragdoll"): the weapon's box spawned in the
	// hand, inside the doll's arm and chest, and the solver could wedge it there for good. Start it clear: out from the
	// body through the hand, and up a little (the whole weapon pose moves; it is in the air a frame later anyway).
	out = QP_Tag(doll, gettagindex(doll, bone)) - doll.origin;
	out_z = 0;
	out = (vlen(out) > 1) ? normalize(out) : normal;
	out = (out * (axe ? 12 : 8) + '0 0 6') * doll.scale;
	tracebox(doll.origin, '-4 -4 -4', '4 4 4', doll.origin + out, MOVE_NOMONSTERS, world);
	if (trace_startsolid) out = '0 0 0';
	else out = trace_endpos - doll.origin;
	setorigin(e, doll.origin + out);
	e.qp_dropseed = doll.origin + out;   // P2322: where it started (QP_DropTravel, debug)
	e.angles = doll.angles;
	e.skeletonindex = skel_create(mi, 1);
	if (e.skeletonindex)
	if (QP_RagStart(e, rig, pose))
	{
		carry = velocity - normal * min(0, velocity * normal);
		if (vlen(carry) > 225) carry = normalize(carry) * 225;
		carry = carry * 0.68 + normal * (65 + 70 * force);
		carry_z += 50;   // P2322: the axe too (it had 18 and stayed in the arm)
		gettaginfo(e, gettagindex(e, bone));
		// End-over-end about the prop's short axis, with a little roll.
		spin = v_forward * (axe ? -4.6 : 4.6) + v_up * 2 + v_right * 1.2;
		// The weapon entity shares the complete pose as an input, but owns a
		// different physics body and output skeleton from the player.
		skel_ragupdate(e, sprintf("impulsebody weapon %g %g %g %g %g %g",
		                          carry_x, carry_y, carry_z, spin_x, spin_y, spin_z), 0);
		qp_drops += 1;
		return e;
	}
	if (e.skeletonindex) skel_delete(e.skeletonindex);
	remove(e);
	return world;
};

float(entity gear, string bone) QP_DropTravel =
{
	local float tag;
	local vector initial, current;
	if (!gear) return 0;
	tag = gettagindex(gear, bone);
	if (!tag) return 0;
	initial = skel_get_boneabs(qp_pose, tag) * gear.scale;
	makevectors(gear.angles);
	initial = gear.qp_dropseed + v_forward * initial_x - v_right * initial_y + v_up * initial_z;
	current = QP_Tag(gear, tag);
	return vlen(current - initial);
};

float() QP_CanStartDoll =
{
	if (!qp_mi || !QP_Chase() || !cvar("cl_ragdoll_enabled")) return FALSE;
	if (qp_house) return TRUE;
	if (!checkbuiltin(skel_ragupdate)) return FALSE;
	// P2294: ducked too. The scaled doll needs skel_ragupdate_scaled; an older engine's
	// authored shapes are standing size only.
	if ((getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED) && !checkbuiltin(skel_ragupdate_scaled)) return FALSE;
	if (!QP_Exists(QP_DOLL)) return FALSE;
	if (checkbuiltin(quake_player_physics))
	if (!quake_player_physics(1)) return FALSE;
	return cvar_type("physics_box3d_unitscale") != 0;
};

// Snapshot the hat when it stays on, so a pile never changes costume as a
// slot changes hands. Fail teleports have no impact to knock a hat off.
void(entity body, float wall) QP_CrashHat =
{
	local float kind;
	local vector kit;
	if (wall && cvar("r_xmas_hatfall") > 0) return;
	kind = Hats_Kit(body.qr_slot - 1);
	if (kind == 1) body.qp_hat = -1;
	else if (kind == 2)
	{
		kit = Inv_Public(body.qr_slot - 1);
		body.qp_hat = kit_z;
	}
};

void(float failed, float batted) QP_StartDoll =
{
	if ((!qp_house && qp_hitducked && !checkbuiltin(skel_ragupdate_scaled)) || !QP_CanStartDoll()) return;   // Joke_Frame knocked the hats off
	QP_FreeDoll("replaced", TRUE);
	qp_doll = spawn();
	qp_doll.qp_failed = failed;
	qp_doll.qr_batted = batted;
	qp_doll.qr_slot = player_localnum + 1;     // P2294: whose items (QP_ItemsKit)
	if (qp_house)
	{
		qp_doll.angles = [0, qp_hitangles_y, 0];
		House_Spawn(qp_doll, qp_wallorg, qp_wallnormal, qp_wallvel, qp_hitducked);
		qp_dollborn = cltime;
		qp_dolluntil = qp_walluntil;
		qp_camreport = 0;
		qp_dolls += 1;
		return;
	}
	qp_doll.colormap = Battle_Colormap(player_localnum + 1);     // P2529
	Battle_BodyLight(qp_doll);
	qp_doll.btl_cmslot = player_localnum + 1;
	qp_doll.renderflags = QP_SWAPCOLORS;
	setmodelindex(qp_doll, qp_bodymi ? qp_bodymi : qp_mi);
	qp_doll.skin = RM_CrashSkin(qp_ragman, qp_skin);
	qp_doll.scale = qp_hitscale;
	// Clear the wall before the first solve, including limbs ahead of the chest.
	setorigin(qp_doll, qp_wallorg + ('0 0 24' + qp_wallnormal * 16) * qp_doll.scale);
	qp_dollblend = qp_hitorigin - qp_doll.origin;
	if (vlen(qp_dollblend) > 24 * qp_doll.scale) qp_dollblend = normalize(qp_dollblend) * (24 * qp_doll.scale);
	qp_doll.angles = qp_hitangles;
	qp_doll.frame = qp_hitframe;
	qp_doll.frame2 = qp_hitframe2;
	qp_doll.lerpfrac = qp_hitfrac;
	qp_doll.basebone = qp_spine;
	qp_doll.baseframe = qp_hitbase;
	qp_doll.baseframe2 = qp_hitbase2;
	qp_doll.baselerpfrac = qp_hitbasefrac;
	qp_pose = skel_create(qp_doll.modelindex);
	qp_doll.skeletonindex = skel_create(qp_doll.modelindex, 1);
	if (qp_pose && qp_doll.skeletonindex)
	if (skel_build(qp_pose, qp_doll, qp_doll.modelindex, 0, 0, 0))
	if (QP_RagStart(qp_doll, QP_DOLL, qp_pose))
	{
		if (!failed && !batted) qp_dollblend = QP_ImpactWall(qp_doll, qp_wallnormal, qp_wallpoint, qp_wallpoint_ok, qp_dollblend);
		QP_SeedDoll(qp_doll, qp_wallnormal, qp_wallvel, qp_wallforce, qp_wallpoint, qp_wallpoint_ok, qp_dollblend);
		QP_CrashHat(qp_doll, !failed && !batted);
		qp_dollborn = cltime;
		qp_dollworst = 0;
		qp_dolluntil = qp_walluntil;
		qp_dollmid = FALSE;
		qp_camready = FALSE;
		qp_camreport = 0;
		qp_grounded = 0;
		qp_groundprev = '0 0 0';
		qp_groundtime = qp_fallspeed = 0;
		if (qp_bodymi)
		{
			// P2914: only what was in his hands comes loose
			if (QP_GearKind(qp_self) == 1) qp_gun = QP_Drop(qp_doll, qp_pose, qp_gunmi, FALSE, qp_wallnormal, qp_wallvel, qp_wallforce);
			if (QP_GearKind(qp_self) == 2) qp_axe = QP_Drop(qp_doll, qp_pose, qp_axemi, TRUE, qp_wallnormal, qp_wallvel, qp_wallforce);
		}
		if (!qp_self.rm_tail) RM_LooseThrow(qp_doll, qp_self, getstatf(STAT_ACTIVEWEAPON), qp_wallvel, qp_wallnormal, qp_wallforce);
		qp_dolls += 1;
		if (cvar("hud_joke_debug")) print(sprintf("quake doll: spawned (ducked %g, scale %g)\n", qp_hitducked, qp_doll.scale));
		if (!failed && !batted) Hats_KnockOff(player_localnum, qp_doll, '0 0 0', qp_wallvel, qp_wallnormal);
		QP_EnforceLimit();
	}
	if (!qp_dolluntil)
	{
		QP_FreeDoll("initialization failed", FALSE);
		if (!failed && !batted) Hats_KnockOff(player_localnum, world, '0 0 0', qp_wallvel, qp_wallnormal);
	}
};

// P2699 (Lex: "no, you're supposed to be out"): knocked out of Battle or Bomb Surf there is no getting up; the crash
// camera holds until the respawn. The bomb's launch can come before the knockout's *bko.
float() QP_Out =
{
	if (qp_burstat && cltime - qp_burstat < 4) return TRUE;     // P2807: nor out of a tournament
	if (!btl_on) return FALSE;
	if (Battle_OutOf(player_localnum)) return TRUE;
	return (btl_bomb && qp_doll && qp_doll.qr_batted && !qp_doll.qp_sawko);
};

void() Joke_CutCrash;
void() QP_CutCrash =
{
	if (!qp_wallat && !qp_doll) return;
	qp_wallat = 0;
	QP_FreeDoll("camera dismissed", TRUE);
	Joke_CutCrash();
};

// A key's cut (skip, firstperson, restart, a load): not while out.
void() QP_KeyCut = { if (!QP_Out()) QP_CutCrash(); };

float(float a) QP_SignedAngle = { return a - 360 * floor((a + 180) / 360); };

void(float yaw, float pitch) QP_Orbit =
{
	qp_camyaw = QP_SignedAngle(qp_camyaw + yaw);
	qp_campitch = bound(-22, qp_campitch + pitch, 68);
};

float(float dx, float dy) QP_OrbitMouse =
{
	local float sens;
	if (!qp_camready || !qp_doll || cvar("cl_surf_camera") == 2) return FALSE;
	if (cltime >= qp_dolluntil && !cvar("hud_crash_hold") && !QP_Out()) return FALSE;   // P2322: held, the mouse still orbits
	sens = cvar("sensitivity");
	QP_Orbit(-dx * cvar("m_yaw") * sens, dy * cvar("m_pitch") * sens);
	return TRUE; // orbit only; don't turn the live player with this mouse motion
};

vector qp_campvs;

// P2519: free length along dir from pivot, up to want; an 8-unit box, then a 3-unit one hard against a wall.
float(vector pivot, vector dir, float want) QP_CamRoom =
{
	tracebox(pivot, '-8 -8 -8', '8 8 8', pivot + dir * want, MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_allsolid)
		tracebox(pivot, '-3 -3 -3', '3 3 3', pivot + dir * want, MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_allsolid) return 0;
	return max(0, vlen(trace_endpos - pivot) - 2);
};

void(vector hip, vector renderoffset) QP_DollCamera =
{
	local vector torso, aim, axis, cam, desired, edge, delta, pivot, dir, look;
	local float dt, cutting, t, side, airborne, want, room, best, bestyaw, yaw;
	airborne = (qp_doll.qp_failed || qp_doll.qr_batted);
	torso = qp_doll.house_half ? hip : QP_Tag(qp_doll, qp_chest);
	aim = (torso + hip) * 0.5 + '0 0 5' + renderoffset;
	cutting = !qp_camready;
	if (cutting)
	{
		qp_camaim = aim;
		// Neither a fail nor a stick supplies a wall normal. Look down
		// the original approach, not from the new spawn or its reset angles.
		if (airborne)
		{
			makevectors(qp_hitangles);
			qp_wallnormal = -v_forward;
		}
		axis = qp_wallnormal;
		axis_z = 0;
		axis = normalize(axis);
		edge = crossproduct('0 0 1', axis);
		if (qp_wallvel * edge < 0) edge = -edge;
		delta = vectoangles(axis * 0.85 + edge * 0.52);
		qp_camyaw = delta_y;
		qp_campitch = airborne ? 26 : 13.17;
	}
	else
	{
		// Also supports keyboard/controller look and engine modes that bypass
		// CSQC mouse events. The normal consumed mouse path leaves this at zero.
		delta = view_angles - qp_caminput;
		delta_y = QP_SignedAngle(delta_y);
		delta_x = QP_SignedAngle(delta_x);
		if (fabs(delta_y) < 90 && fabs(delta_x) < 90) QP_Orbit(delta_y, delta_x);
	}
	qp_caminput = view_angles;
	dt = bound(0, clframetime, 0.1);
	delta = aim - qp_camaim;
	qp_camaim += delta * (1 - pow(0.0000008, dt));
	if (airborne && !cutting)
	{
		// Follow the fall in the body's frame. Smoothing both eye and aim
		// in map space leaves the target a full camera radius above a fast
		// descent. Smooth the orbit, not the travel, and bound tracking lag.
		if (vlen(aim - qp_camaim) > 7) qp_camaim = aim - normalize(delta) * 7;
		qp_camfollow += qp_camaim - (aim - delta);
	}
	// Keep the follow solver separate from the short first-person handoff.
	// Feeding the blended eye back into the orbit can trap it behind the head.
	makevectors([-qp_campitch, qp_camyaw, 0]);
	desired = qp_camaim + v_forward * 145; // 1.5x the original 94-back, 22-up radius
	if (!cutting) desired = qp_camfollow + (desired - qp_camfollow) * (1 - pow(0.000000015, dt));
	qp_camfollow = desired;	// P2519: the unclipped orbit point; the clipped eye never feeds back

	// P2519: a spring arm, so a body against a wall no longer cuts between the orbit and a wall shot
	// every few frames (the flicker). The pivot is the body when that is open, else the nearest open point
	// on the way to it (never the live eye: a fail doll starts after the respawn); the boom pulls in at
	// once and eases back out over ~0.5 s.
	if (cutting)
	{
		qp_campivot = aim;
		qp_camlift = 0;
		qp_camblocked = 0;
	}
	pivot = aim;
	tracebox(pivot, '-4 -4 -4', '4 4 4', pivot, MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_allsolid)
	{
		pivot = hip + '0 0 8';
		tracebox(pivot, '-4 -4 -4', '4 4 4', pivot, MOVE_NOMONSTERS, world);
	}
	if (trace_startsolid || trace_allsolid)
	{
		tracebox(qp_campivot, '-4 -4 -4', '4 4 4', aim, MOVE_NOMONSTERS, world);
		pivot = (trace_startsolid || trace_allsolid) ? qp_campivot : trace_endpos;
	}
	qp_campivot = pivot;
	dir = desired - pivot;
	want = min(vlen(dir), 145);
	dir = normalize(dir);
	if (airborne)
	{	// A ramp lip can pin the orbit to the back of the helmet: rise above that shoulder, smoothly and kept.
		axis = normalize(dir + '0 0 0.75');
		room = QP_CamRoom(pivot, dir, want);
		t = QP_CamRoom(pivot, axis, want);
		side = ((room < 60 && t > room + 24) || (qp_camlift > 0.5 && t >= room));
		if (cutting) qp_camlift = side;
		else qp_camlift += (side - qp_camlift) * (1 - pow(0.02, dt));
		dir = normalize(dir + '0 0 0.75' * qp_camlift);
	}
	room = QP_CamRoom(pivot, dir, want);
	if (cutting || room < qp_camdist) qp_camdist = room;
	else qp_camdist += (room - qp_camdist) * (1 - pow(0.004, dt));
	if (qp_camdist < 48)
	{	// Squeezed: turn toward the most open side and keep it, instead of cutting to another shot.
		best = room; bestyaw = qp_camyaw;
		for (side = 1; side < 8; side += 1)
		{
			yaw = qp_camyaw + side * 45;
			makevectors([-qp_campitch, yaw, 0]);
			t = QP_CamRoom(pivot, v_forward, 145);
			if (t > best + 16) { best = t; bestyaw = yaw; }
		}
		if (best >= 64) qp_camyaw += QP_SignedAngle(bestyaw - qp_camyaw) * (1 - pow(0.02, dt));
		else if (qp_camdist < 16 && !airborne)
			qp_camblocked = cltime + 0.5;	// boxed in: the wall-side shot below, held so it cannot flicker
	}
	if (cltime < qp_camblocked)
	{	// The old fallback: from just off the wall the body hit, out along its normal and up.
		edge = aim + qp_wallnormal * 8 + '0 0 8';
		traceline(hip, edge, MOVE_NOMONSTERS, world);
		if (!trace_startsolid && trace_fraction == 1)
		{
			axis = aim + qp_wallnormal * 126 + '0 0 37.5' - edge;
			t = QP_CamRoom(edge, normalize(axis), vlen(axis));
			if (t > 16) { pivot = edge; dir = normalize(axis); qp_camdist = t; }
		}
		if (pivot != edge && qp_camdist < 8 && !cutting) return;	// no shot at all: keep the last eye, as before
	}
	cam = pivot + dir * qp_camdist;
	if (cutting && qp_camdist < 10) return;	// no room yet: stay in the live view, as before
	if (cutting)
	{
		qp_camstart = getproperty(VF_ORIGIN);
		qp_camlook = getproperty(VF_ANGLES);
		qp_camenter = cltime;
		if (airborne || cvar("cl_surf_camera") == 1 || vlen(qp_camstart - aim) > 96) qp_camenter -= 1;
		qp_camready = TRUE;
		if (checkbuiltin(quake_camera_audio)) quake_camera_audio(TRUE);
		if (cvar("hud_joke_debug")) print("quake doll: camera entered\n");
	}
	qp_campvs = pivot;
	qp_cameye = cam;
	// Close in, look along the boom: aiming at a point a few units away swung the view with every twitch.
	look = qp_camaim - cam;
	if (vlen(look) < 40) look = look + dir * (vlen(look) - 40);
	qp_camangles = vectoangles(look);
	qp_camangles_x = -qp_camangles_x;
	if (qp_camangles_x < -180) qp_camangles_x += 360;
	t = bound(0, (cltime - qp_camenter) / 0.17, 1);
	if (t < 1)
	{
		t = t * t * (3 - 2 * t);
		desired = qp_camstart + (cam - qp_camstart) * t;
		tracebox(pivot, '-4 -4 -4', '4 4 4', desired, MOVE_NOMONSTERS, world);
		if (!trace_startsolid && !trace_allsolid)
		{
			qp_cameye = trace_endpos;
			delta = qp_camangles - qp_camlook;
			qp_camangles = qp_camlook + [QP_SignedAngle(delta_x), QP_SignedAngle(delta_y), QP_SignedAngle(delta_z)] * t;
		}
	}
};

void() QP_ApplyCrashView =
{
	if (!qp_camready) return;
	if (checkbuiltin(surf_camera_view))
		if (!surf_camera_view(qp_campvs)) return;
	if (qp_doll.qr_batted && cltime >= qp_stick_report)
	{
		localcmd("cmd stick_view 1\n");
		qp_stick_report = cltime + 5;
	}
	setproperty(VF_ORIGIN, qp_cameye);
	setproperty(VF_ANGLES, qp_camangles);
	setproperty(VF_DRAWCROSSHAIR, FALSE);
};

void() QP_ReportCrashView =
{
	local vector eye;
	if (!qp_camready || cvar("hud_joke_debug") < 3 || cltime < qp_camreport) return;
	qp_camreport = cltime + 0.25;
	eye = getproperty(VF_ORIGIN);
	print(sprintf("quake doll: render eye %v, target %v, body gap %.1f, live gap %.1f\n",
	              eye, qp_camaim, vlen(eye - qp_camaim), vlen(eye - pmove_org)));
};

void(vector hip) QP_DollLanding =
{
	local float dt, speed;
	if (qp_grounded || cltime <= qp_groundtime) return;
	if (qp_groundtime > 0)
	{
		dt = cltime - qp_groundtime;
		speed = (qp_groundprev_z - hip_z) / dt;
		qp_fallspeed = max(speed, qp_fallspeed * pow(0.015, dt));
	}
	qp_groundprev = hip;
	qp_groundtime = cltime;
	// A nearby upward-facing plane AND recent downward travel are required.
	// This is a local cue, not another hit against the wall or the live hull.
	if (cltime - qp_dollborn < 0.075 || qp_fallspeed < 35) return;
	traceline(hip, hip - '0 0 22' * qp_doll.scale, MOVE_NOMONSTERS, world);
	if (trace_fraction >= 1 || trace_startsolid || trace_plane_normal_z < 0.52) return;
	qp_grounded = TRUE;
	QP_BodySound(trace_endpos, bound(0.20, qp_fallspeed / 440, 0.65), FALSE);
};

// ---- P2294: the hud_player items on Quake bodies ----

// The head's position, up (neck to head) and the body's facing across it, for whatever Quake model e wears
// (the live avatar or the crash body: the same bones, two model indexes, so two cached lookups).
float qp_hd_mi[2], qp_hd_head[2], qp_hd_neck[2], qp_hd_next;
vector qp_headpos, qp_headup, qp_headfwd;
float(entity e) QP_HeadFrame =
{
	local float i, skeleton;
	local vector h, n, up, fw, nu;
	if (!e || !e.modelindex) return FALSE;
	i = (qp_hd_mi[0] == e.modelindex) ? 0 : ((qp_hd_mi[1] == e.modelindex) ? 1 : -1);
	if (i < 0)
	{
		i = qp_hd_next;
		qp_hd_next = 1 - qp_hd_next;
		qp_hd_mi[i] = e.modelindex;
		qp_hd_head[i] = gettagindex(e, "Head");
		qp_hd_neck[i] = gettagindex(e, "Neck");
	}
	if (qp_hd_head[i] <= 0 || qp_hd_neck[i] <= 0) return FALSE;
	// Unlike raw gettaginfo, skel_build clears the unused base blend slots and
	// applies both sides of the Spine1 split. Borrow its pose only for these tags.
	skeleton = e.skeletonindex;
	if (!skeleton && e.modelindex == qp_mi && e.basebone)
	{
		if (!qp_headpose) qp_headpose = skel_create(qp_mi);
		if (!qp_headpose) return FALSE;
		if (!skel_build(qp_headpose, e, qp_mi, 0, 0, 0)) return FALSE;
		e.skeletonindex = qp_headpose;
	}
	/*P2322 (Lex, 14 Dec: hats and crowns "flicker up and down", the crown "much too low"): the head's own frame. The
	  remaster's Head joint is a y/z swap of the model (its local +y is the skull's up, +z the face), so gettaginfo's
	  -v_right is up and v_up is forward, rigid with the skull. Up was Neck->Head, 2.2 units of bone that the run and jump
	  poses swing about (and 27 degrees off the skull's up at rest), and the crown ring sat 1.2 up at radius 4.4 inside a
	  4.5-wide skull, so it z-fought the head. A rig whose frame disagrees with its neck keeps the old reading.*/
	h = QP_Tag(e, qp_hd_head[i]);
	up = qp_ragman ? v_up : -v_right;
	fw = qp_ragman ? v_forward : v_up;
	n = QP_Tag(e, qp_hd_neck[i]);
	e.skeletonindex = skeleton;
	nu = (vlen(h - n) > 0.5) ? normalize(h - n) : '0 0 1';
	if (vlen(up) > 0.01 && vlen(fw) > 0.01 && normalize(up) * nu > 0.3)
	{
		qp_headup = normalize(up);
		qp_headfwd = fw - qp_headup * (fw * qp_headup);
		qp_headfwd = (vlen(qp_headfwd) > 0.01) ? normalize(qp_headfwd) : normalize(fw);
	}
	else
	{
		qp_headup = nu;
		makevectors([0, e.angles_y, 0]);
		qp_headfwd = v_forward - qp_headup * (v_forward * qp_headup);
		qp_headfwd = (vlen(qp_headfwd) > 0.01) ? normalize(qp_headfwd) : v_forward;
	}
	qp_headpos = h;
	return TRUE;
};

// The paper crown seated round the Quake head (the stock crown is 11 round and 14 tall on a 62-unit body).
void(entity e, float hat) QP_CrownQuake =
{
	if (!QP_HeadFrame(e)) return;
	if (qp_ragman)
	{
		Inv_CrownAt(qp_headpos + qp_headup * (5.6 * e.scale), qp_headup, qp_headfwd, QP_CROWN_RAD * e.scale, 7 * e.scale,
		            hat, (e.alpha > 0) ? e.alpha : 1);
		return;
	}
	// P2322: seated round the top of the skull (its centre is 0.7 ahead of the joint; 4.5 wide there), not inside it.
	Inv_CrownAt(qp_headpos + (qp_headup * 4.5 + qp_headfwd * 0.7) * e.scale, qp_headup, qp_headfwd, QP_CROWN_RAD * e.scale, 5.6 * e.scale,
	            hat, (e.alpha > 0) ? e.alpha : 1);
};

// Inv_Public: y the ice aura, z the crown colour 1-12 or DUNCE_CAP. Santa has its own flag.
void(entity e, vector kit, float santa, float aura, float hats) QP_ItemsKit =
{
	if (aura) if (kit_y || inv_glowink != '0 0 0') Inv_Draw(e, TRUE, 0, FALSE, 0);
	if (!hats) return;
	inv_aurarec = ((aura || e == qp_self) && kit_y);	// P2522: QP_SelfItems runs only in a third-person view
	if (santa == 1) Xmas_HatQuake(e);
	else if ((kit_z >= 1 && kit_z <= 12) || kit_z == DUNCE_CAP) QP_CrownQuake(e, kit_z);
	inv_aurarec = FALSE;
};

void(entity e) QP_DrawCrashHat =
{
	if (e.qp_hat == -1) Xmas_HatQuake(e);
	else if (e.qp_hat > 0) QP_CrownQuake(e, e.qp_hat);
};

// A visible Quake body of player `slot` (0-based) wearing what they have on, minus a hat a crash knocked off.
void(entity e, float slot, float aura) QP_Items =
{
	QP_ItemsKit(e, Inv_Public(slot), Xmas_HatOn(slot), aura, !Hats_Off(slot));
};

// The local avatar in a third-person view (cl_main, once hud_external_view is known). Its Santa hat is drawn
// with the avatar in QP_SelfFrame (RF_EXTERNALMODEL hides both in first person); the crown is polygons,
// which no render flag hides, so it waits for an external view.
// The aura's mask pass draws a copy without RF_EXTERNALMODEL: its own view need not count as external.
entity qp_selfaura;
void() QP_SelfItems =
{
	local vector kit;
	if (qp_house || ball_on) return;
	if (!qp_mi || !qp_self || qp_doll || !hud_external_view || qp_self.rm_tail || rec_gh_on) return;
	if (btl_on && (!Battle_TeamOf(player_localnum) || Battle_OutOf(player_localnum))) return;     // P2699: no body, no items
	kit = Inv_Public(player_localnum);
	inv_glowink = Battle_GlowInk(player_localnum);      // P2797
	if (inv_glowink != '0 0 0') kit_y = TRUE;
	QP_ItemsKit(qp_self, kit, 0, FALSE, !Hats_Off(player_localnum) && !Xmas_HatOn(player_localnum));
	if (!kit_y) return;
	if (Xmas_HatOn(player_localnum)) Xmas_AuraSelfHat();     // P2522: only a third-person view reaches here
	if (!qp_selfaura) qp_selfaura = spawn();
	if (qp_selfaura.modelindex != qp_self.modelindex) setmodelindex(qp_selfaura, qp_self.modelindex);
	setorigin(qp_selfaura, qp_self.origin);
	qp_selfaura.angles = qp_self.angles;
	qp_selfaura.scale = qp_self.scale;
	qp_selfaura.skeletonindex = qp_self.skeletonindex;
	qp_selfaura.skin = qp_self.skin;
	qp_selfaura.colormap = qp_self.colormap;
	qp_selfaura.renderflags = qp_self.renderflags & ~RF_EXTERNALMODEL;
	qp_selfaura.basebone = qp_self.basebone;
	qp_selfaura.frame = qp_self.frame; qp_selfaura.frame2 = qp_self.frame2; qp_selfaura.lerpfrac = qp_self.lerpfrac;
	qp_selfaura.baseframe = qp_self.baseframe; qp_selfaura.baseframe2 = qp_self.baseframe2;
	qp_selfaura.baselerpfrac = qp_self.baselerpfrac;
	Inv_Draw(qp_selfaura, TRUE, 0, FALSE, 0);
	inv_glowink = '0 0 0';
};

// ---- P2383: watch a fail from the pre-teleport side of the map ----
// Each live frame keeps the drawn pose; a jump of more than 160 units in one frame (not a save load) keeps the
// frame before it. Mode 1 spawns that body when the server counts a stage fail within 1.5 s of the jump
// (STAT_FS_STAGEFAILS), mode 2 at every jump. Only the camera and doll
// stay behind; never hold the respawned player, change the timer or rewind.
vector qf_feet, qf_vel, qf_snapfeet, qf_snapvel;
float qf_duck, qf_snapduck, qf_falltime, qf_timer, qf_rearm, qf_tele, qf_tgat;
vector qf_fallfeet, qf_fallvel;
float qf_yaw, qf_f[7], qf_snap[7], qf_snapyaw, qf_fails, qf_saveseq, qf_spawned;
void(vector feet) QP_FailTrack =
{
	local float mode, fails, seq, i, state, rearmed;
	local entity e;
	mode = floor(cvar("cl_ragdoll_fail"));
	state = getstatf(STAT_FS_TIMERSTATE);
	// On the first stage, falling back into the start cancels and re-arms
	// the run instead of incrementing the per-stage failure counter. Pair
	// that server edge with a *map* teleport, never a reset or save load.
	if (tg_teleseq && tg_teleseq != qf_tele) qf_tgat = cltime;
	qf_tele = tg_teleseq;
	if (qf_timer == TS_RUNNING && state == TS_ARMED) qf_rearm = cltime;
	qf_timer = state;
	fails = getstatf(STAT_FS_STAGEFAILS);
	if (fails > qf_fails && qf_ok) qf_failat = cltime;
	qf_fails = fails;
	seq = SaveEvent_Seq();
	if (mode < 1 || !cvar("cl_ragdoll_enabled") || !qf_ok || seq != qf_saveseq || qp_doll || qp_wallat)
	{
		qf_snapt = qf_failat = qf_falltime = qf_tgat = qf_rearm = 0;
		qf_saveseq = seq;
		return;
	}
	// More than this frame's travel could explain (fast and at a low frame rate is not a teleport).
	if (vlen(feet - qf_feet) > max(160, vlen(qf_vel) * clframetime * 2 + 64))
	{
		qf_snapfeet = qf_feet;
		qf_snapvel = qf_vel;
		// A thin trigger might be only a boot above the floor. Start the
		// fall from a recent, real airborne sample if the path is still clear.
		if (qf_falltime && cltime - qf_falltime < 0.20 && qf_fallfeet_z > qf_feet_z + 12)
		{
			traceline(qf_fallfeet + '0 0 24', qf_feet + '0 0 24', MOVE_NOMONSTERS, world);
			if (!trace_startsolid && trace_fraction == 1)
			{
				qf_snapfeet = qf_fallfeet;
				qf_snapvel = qf_fallvel;
			}
		}
		qf_falltime = 0;
		qf_snapduck = qf_duck;
		qf_snapyaw = qf_yaw;
		for (i = 0; i < 7; i += 1) qf_snap[i] = qf_f[i];
		qf_snapt = cltime;
	}
	qf_saveseq = seq;
	if (!qf_snapt) return;
	rearmed = (qf_tgat && qf_rearm && fabs(qf_tgat - qf_snapt) < 0.2 && fabs(qf_rearm - qf_snapt) < 1.5);
	if (mode >= 2 || rearmed || (qf_failat && fabs(qf_failat - qf_snapt) < 1.5))
	{
		qf_snapt = qf_failat = qf_tgat = qf_rearm = 0;
		if (QP_Chase())
		{
			qp_hitducked = qf_snapduck;
			qp_hitscale = qf_snap[6];
			qp_hitangles = [0, qf_snapyaw, 0];
			qp_hitframe = qf_snap[0]; qp_hitframe2 = qf_snap[1]; qp_hitfrac = qf_snap[2];
			qp_hitbase = qf_snap[3]; qp_hitbase2 = qf_snap[4]; qp_hitbasefrac = qf_snap[5];
			qp_wallorg = qf_snapfeet;
			qp_hitorigin = qp_wallorg + '0 0 24' * qp_hitscale;
			qp_wallvel = qf_snapvel;
			qp_wallnormal = qp_wallpoint = '0 0 0';
			qp_wallforce = qp_wallpoint_ok = 0;
			qp_walluntil = cltime + QP_NET_LIFE;
			qp_saveseq = seq;
			QP_StartDoll(TRUE, FALSE);
			if (qp_doll)
			{
				qf_spawned += 1;
				if (cvar("hud_joke_debug")) print(sprintf("quake fail camera: from %v velocity %v, respawn %v, fails %g\n", qf_snapfeet, qf_snapvel, feet, fails));
			}
			return;
		}
		// First person is an explicit opt-out from all camera cuts.
		e = QP_SceneSpawn(player_localnum + 1, qf_snapfeet, '0 0 0', qf_snapvel, qf_snapyaw, 0);
		if (!e) return;
		e.frame = qf_snap[0]; e.frame2 = qf_snap[1]; e.lerpfrac = qf_snap[2];
		e.baseframe = qf_snap[3]; e.baseframe2 = qf_snap[4]; e.baselerpfrac = qf_snap[5];
		e.scale = qf_snap[6];
		e.qp_ducked = qf_snapduck;
		e.qr_haspose = TRUE;
		qf_spawned += 1;
		if (cvar("hud_joke_debug")) print(sprintf("quake fail body: left at %v\n", qf_snapfeet));
	}
	else if (cltime - qf_snapt > 1.5)
		qf_snapt = 0;   // no fail counted: a map teleport, not a fail
};

// After QP_Pose: the pose a later jump would leave behind.
void(vector feet) QP_FailKeep =
{
	qf_ok = TRUE;
	qf_feet = feet;
	qf_vel = pmove_vel;
	qf_duck = qp_self.qp_ducked;
	if (pmove_onground || qf_vel_z >= -50) qf_falltime = 0;
	else if (!qf_falltime || cltime - qf_falltime > 0.15)
	{
		qf_falltime = cltime;
		qf_fallfeet = feet;
		qf_fallvel = qf_vel;
	}
	qf_yaw = qp_self.angles_y;
	qf_f[0] = qp_self.frame; qf_f[1] = qp_self.frame2; qf_f[2] = qp_self.lerpfrac;
	qf_f[3] = qp_self.baseframe; qf_f[4] = qp_self.baseframe2; qf_f[5] = qp_self.baselerpfrac;
	qf_f[6] = qp_self.scale;
};

// ---- P2294: warm everything a first crash would load (Lex: the first crash stuttered) ----
// Sounds are precached; a throwaway doll (body, gun and axe rigs) far below the map makes Box3D build the map's
// collision (P2281 measured ~42 ms, once a map) and reads the .doll files; QP_WarmDraw draws the crash models,
// crown, Santa hat, blood and the joke text once into a small render target, so their skins, programs and
// glyphs are made now rather than at the crash cut.
float qp_warmat, qp_warmpose;
entity qp_warm[3];

void() QP_WarmSounds =
{
	local float i;
	local string snd;
	for (i = 0; i < (qp_ragman ? 9 : 25); i += 1)
	{
		if (qp_ragman)
		{
			if (i < 3) snd = sprintf("ragman/impact%g.wav", i + 1);
			else if (i < 5) snd = sprintf("ragman/spark%g.wav", i - 2);
			else snd = sprintf("player/footsteps/concrete%g.wav", i - 4);
		}
		else if (i < 3) snd = sprintf("physics/flesh/flesh_impact_hard%g.wav", i + 1);
		else if (i < 6) snd = sprintf("physics/body/body_medium_impact_soft%g.wav", i - 2);
		else if (i < 9) snd = sprintf("physics/concrete/concrete_impact_hard%g.wav", i - 5);
		else if (i < 15) snd = sprintf("physics/body/body_medium_impact_hard%g.wav", i - 8);
		else if (i < 19) snd = sprintf("player/footsteps/concrete%g.wav", i - 14);
		else if (i == 19) snd = "physics/flesh/flesh_bloody_break.wav";
		else if (i == 20) snd = "wos_quake/step.wav";
		else if (i == 21) snd = "wos_quake/shot.wav";
		else if (i == 22) snd = "wos_quake/axe.wav";
		else if (i == 23) snd = "weapons/knife/knife_slash1.wav";
		else snd = "weapons/usp/usp1.wav";
		if (QP_Exists(strcat("sound/", snd))) precache_sound(snd);
	}
};

void() QP_WarmFree =
{
	local float i;
	local entity e;
	for (i = 0; i < 3; i += 1)
	{
		e = qp_warm[i];
		if (!e) continue;
		if (e.skeletonindex)
		{
			skel_ragupdate(e, "cleardoll", 0);
			skel_delete(e.skeletonindex);
		}
		remove(e);
		qp_warm[i] = world;
	}
	if (qp_warmpose) skel_delete(qp_warmpose);
	qp_warmpose = 0;
};

// From QP_SelfFrame: once a map, as soon as the physics backend is attached.
void() QP_WarmFrame =
{
	local entity e;
	local float drops;
	if (qp_warmstage >= 2 || !cvar("cl_ragdoll_warm")) return;
	if (qp_warmstage == 1)
	{
		if (cltime < qp_warmat) return;
		QP_WarmFree();
		qp_warmstage = 2;
		if (cvar("hud_joke_debug")) print("quake player: crash assets warmed\n");
		return;
	}
	if (!qp_mi || !cvar("cl_ragdoll_enabled") || !checkbuiltin(skel_ragupdate)) return;
	if (checkbuiltin(quake_player_physics))
	if (!quake_player_physics(1)) return;
	if (!cvar_type("physics_box3d_unitscale")) return;
	QP_WarmSounds();
	if (!QP_Exists(QP_DOLL)) { qp_warmstage = 2; return; }
	e = spawn();
	setmodelindex(e, qp_bodymi ? qp_bodymi : qp_mi);
	e.scale = QP_StandingScale();
	setorigin(e, pmove_org - '0 0 8192');
	e.basebone = qp_spine;
	e.frame = e.frame2 = e.baseframe = e.baseframe2 = QP_RUN;
	qp_warm[0] = e;
	qp_warmpose = skel_create(e.modelindex);
	e.skeletonindex = skel_create(e.modelindex, 1);
	if (qp_warmpose && e.skeletonindex)
	if (skel_build(qp_warmpose, e, e.modelindex, 0, 0, 0))
	if (QP_RagStart(e, QP_DOLL, qp_warmpose))
	if (qp_bodymi)
	{
		drops = qp_drops;
		qp_warm[1] = QP_Drop(e, qp_warmpose, qp_gunmi, FALSE, '0 0 1', '0 0 0', 0);
		qp_warm[2] = QP_Drop(e, qp_warmpose, qp_axemi, TRUE, '0 0 1', '0 0 0', 0);
		qp_drops = drops;   // not a real drop (quake_player_status)
	}
	qp_warmstage = 1;
	qp_warmat = cltime + 0.3;   // a few physics steps, also with r_ragdoll_async's one-frame lag
};

// cl_main, after the main view and the aura pass (Inv_GlowPass's save/restore pattern): once per map.
#pragma warning disable F333        // VF_RT_COVERAGE is not in fteqcc's table (cl_hudcache.qc)
void() QP_WarmDraw =
{
	local vector vmin, vsz, fov, org, ang, stage, fwd;
	local float mind, maxd, persp, dw, dc, ds, i, mi;
	local entity e[4];
	if (qp_warmdrawn || !qp_mi || !qp_self || !cvar("cl_ragdoll_warm")) return;
	qp_warmdrawn = TRUE;
	if (!Milk_Supported() && !checkextension("FTESURF_RENDERTARGETS_3D")) return;
	vmin = getproperty(VF_MIN);
	vsz = getproperty(VF_SIZE);
	fov = getproperty(VF_FOV);
	org = getproperty(VF_ORIGIN);
	ang = getproperty(VF_ANGLES);
	mind = getproperty(VF_MINDIST);
	maxd = getproperty(VF_MAXDIST);
	persp = getproperty(VF_PERSPECTIVE);
	dw = getproperty(VF_DRAWWORLD);
	dc = getproperty(VF_DRAWCROSSHAIR);
	ds = getproperty(VF_DRAWENGINESBAR);
	setproperty(VF_RT_COVERAGE, 0);
	setproperty(VF_RT_DESTCOLOUR, "qp/warm", 1, '64 64 0');
	clearscene();
	stage = '0 0 65536';
	setproperty(VF_MIN, '0 0 0');
	setproperty(VF_SIZE, '64 64 0');
	setproperty(VF_FOV, '90 90 0');
	setproperty(VF_ORIGIN, stage);
	setproperty(VF_ANGLES, '0 0 0');
	setproperty(VF_DRAWWORLD, 0);
	for (i = 0; i < 4; i += 1)
	{
		mi = (i == 0) ? qp_bodymi : ((i == 1) ? qp_gunmi : ((i == 2) ? qp_axemi : qp_mi));
		e[i] = world;
		if (!mi) continue;
		e[i] = spawn();
		setmodelindex(e[i], mi);
		e[i].skin = qp_skin;
		e[i].colormap = player_localnum + 1;
		e[i].renderflags = QP_SWAPCOLORS;
		e[i].basebone = qp_spine;
		e[i].frame = e[i].frame2 = e[i].baseframe = e[i].baseframe2 = QP_IDLE;
		setorigin(e[i], stage + [96, (i - 1.5) * 20, -10]);
		e[i].angles = [0, 180, 0];
		addentity(e[i]);
	}
	if (e[3])
	{
		if (qp_ragman)
		{
			if (cvar("cl_ragdoll_cogs") > 0) RM_GearMaterial();
			if (rm_eyes)
			{
				e[3].skin = qp_skin + RM_ZAP;
				addentity(e[3]);
				e[3].skin = qp_skin + RM_OUT;
				addentity(e[3]);
				if (rm_blink_art)
				{
					e[3].skin = qp_skin + RM_LID;
					addentity(e[3]);
					e[3].skin = qp_skin + RM_BLINK;
					addentity(e[3]);
				}
			}
		}
		Xmas_HatQuake(e[3]);
		makevectors('0 0 0');
		Inv_CrownAt(stage + '96 0 24', '0 0 1', v_forward, 7, 9, 1, 1);
	}
	if (qp_blood_count)
	{
		fwd = stage + '80 0 0';
		R_BeginPolygon(QP_BloodMaterial(qp_blood_ready[0]), 0);
		R_PolygonVertex(fwd + '0 -8 -8', '0 0 0', '1 1 1', 1);
		R_PolygonVertex(fwd + '0 8 -8', '1 0 0', '1 1 1', 1);
		R_PolygonVertex(fwd + '0 8 8', '1 1 0', '1 1 1', 1);
		R_PolygonVertex(fwd + '0 -8 8', '0 1 0', '1 1 1', 1);
		R_EndPolygon();
	}
	renderscene();
	Joke_Warm();    // the WASTED / YOU DIED glyphs, into the same target
	setproperty(VF_RT_COVERAGE, 0);
	setproperty(VF_MIN, vmin);
	setproperty(VF_SIZE, vsz);
	setproperty(VF_FOV, fov);
	setproperty(VF_ORIGIN, org);
	setproperty(VF_ANGLES, ang);
	setproperty(VF_MINDIST, mind);
	setproperty(VF_MAXDIST, maxd);
	setproperty(VF_PERSPECTIVE, persp);
	setproperty(VF_DRAWWORLD, dw);
	setproperty(VF_DRAWCROSSHAIR, dc);
	setproperty(VF_DRAWENGINESBAR, ds);
	setproperty(VF_RT_DESTCOLOUR, "");
	for (i = 0; i < 4; i += 1)
		if (e[i]) remove(e[i]);
	if (cvar("hud_joke_debug")) print("quake player: crash models, hats, blood and joke text drawn once\n");
};
#pragma warning enable F333

// Load on first use, never by changing a submitted runner's model.
float() RM_GhostMesh =
{
	local entity probe;
	if (!rm_tail_checked)
	{
		rm_tail_checked = TRUE;
		if (rm_fault_art)
		{
			precache_model(RM_TAIL_MODEL);
			probe = spawn();
			setmodel(probe, RM_TAIL_MODEL);
			if (gettagindex(probe, "Hip") == qp_hip) rm_tail_mi = probe.modelindex;
			remove(probe);
		}
	}
	return rm_tail_mi != 0;
};

void(entity e, float flying) RM_Flight =
{
	if (flying && qp_ragman && rm_articulated) flying = RM_GhostMesh();
	else flying = FALSE;
	if (e.rm_tail != flying) e.qp_dtbase = 0;
	e.rm_tail = flying;
	e.alpha = 1; // noclip only borrows the tail, never the ghost's opacity
};

// Follow the detached eye, not the runner. Never feed the clipped chase eye
// back into the flight integrator, body or next command.
float() QP_GhostView =
{
	local vector eye, look;
	if (qp_house || ball_on || !qp_ragman || !qp_self || !rm_articulated || !rm_fly_alpha) return FALSE;
	if (!RM_GhostMesh()) return FALSE;
	eye = getproperty(VF_ORIGIN);
	look = getproperty(VF_ANGLES);
	if (!QP_ApplyLiveView()) return FALSE;
	RM_Flight(qp_self, TRUE);
	qp_self.alpha = rm_fly_alpha;
	// Don't superimpose the two meshes while flying through home.
	if (cvar("ghost_body")) qp_self.alpha *= bound(0, (vlen(eye - rec_gh_bodyorg) - 12) / 24, 1);
	// Fade the flyer rather than filling the screen if the chase
	// camera backs into a wall. Its flight path is unchanged.
	qp_self.alpha *= bound(0, (qp_livecamera_dist - 32) / 40, 1);
	if (qp_self.alpha > 0)
	{
		qp_self.colormap = Battle_Colormap(player_localnum + 1);     // P2529
	Battle_BodyLight(qp_self);
		qp_self.btl_cmslot = player_localnum + 1;
		qp_self.renderflags = QP_SWAPCOLORS | RF_EXTERNALMODEL;
		qp_self.rm_riding = FALSE;
		QP_Pose(qp_self, eye - '0 0 54' * qp_rmstand, look, FALSE, FALSE, FALSE, FALSE);
		addentity(qp_self);
	}
	return TRUE;
};

// Ghost_DrawBodyAt: the body you left behind (ghost, spectate, Jargon) as the Quake avatar.
// feet are the stand-in's feet, so GoldSrc needs the same hull-centre fix as QP_SelfFrame.
float(vector feet, float yaw, float ghost) QP_DrawGhost =
{
	local float duck;
	if (ball_on)
	{
		if (!ghost && cvar("ghost_alpha") <= 0) return TRUE;
		duck = getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED;
		Ball_Add(QP_Feet(feet, duck), duck, ghost ? Ball_LiveVel() : '0 0 0', 0, 0);
		return TRUE;
	}
	if (!qp_mi || qp_house) return FALSE;
	if (!qp_ghost) qp_ghost = spawn();
	duck = getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED;
	feet = QP_Feet(feet, duck);
	qp_ghost.colormap = player_localnum + 1;
	qp_ghost.renderflags = QP_SWAPCOLORS;
	qp_ghost.rm_riding = (ghost && getstatf(STAT_FS_RAMPCONTACT));
	QP_Pose(qp_ghost, feet, [0, yaw, 0], pmove_onground, duck, FALSE, FALSE);
	qp_ghost.alpha = ghost ? 1 : bound(0, cvar("ghost_alpha"), 1);
	if (!qp_ghost.alpha) return TRUE; // FTE treats an unset alpha as opaque
	addentity(qp_ghost);
	RM_ShowProp(qp_ghost);
	QP_Items(qp_ghost, player_localnum, TRUE);   // P2294: aura, crown or Santa hat, as the stock stand-in wears them
	return TRUE;
};

// The legs reference the completed local pose just for addentity. They
// never drive a second animation, footsteps, shadow or portal reflection.
// CSQC_RendererRestarted: a .forceshader handle from before the restart names another shader.
// P2915 (Lex: "20% opacity", "It's good but gets in the way"): depth first with no colour, then one blended layer of
// the nearest surface: a thigh over a shin is no darker than either. Last in the frame, so a trail behind them shows.
void() RM_LegsShader =
{
	if (!rm_legs) return;
	rm_legs.rm_legsolid = cvar("cl_legs_alpha") >= 0.5;
	rm_legs.forceshader = shaderforname(rm_legs.rm_legsolid ? "ftesurf_fp_legs_solid" : "ftesurf_fp_legs");
};
void() RM_LegsLost =
{
	RM_LegsShader();
	rm_legs_warm = RM_LEGSWARM;
};

// P2820: with the map's first pose, not at the first look down in the middle of a run.
void() RM_LegsLoad =
{
	if (rm_legs_checked || !qp_ragman || !rm_articulated || !qp_self.skeletonindex || !cvar("cl_legs")) return;
	rm_legs_checked = TRUE;
	if (!QP_Exists(RM_LEGS_MODEL)) return;
	precache_model(RM_LEGS_MODEL);
	rm_legs = spawn();
	setmodel(rm_legs, RM_LEGS_MODEL);
	RM_LegsShader();
	if (!rm_legs.forceshader || gettagindex(rm_legs, "Hip") != qp_hip)
	{
		remove(rm_legs);
		rm_legs = world;
	}
	rm_legs_warm = RM_LEGSWARM;
};

void() RM_Legs =
{
	if (!qp_ragman || !rm_articulated || !qp_self.skeletonindex || !cvar("cl_legs")) return;
	RM_LegsLoad();
	if (!rm_legs) return;
	rm_legs.renderflags = RF_FIRSTPERSON | RF_FPFADE | RF_NOSHADOW | QP_SWAPCOLORS;
	rm_legs.colormap = qp_self.colormap; rm_legs.colormod = qp_self.colormod;     // P2649: Red's tint
	rm_legs.skin = qp_self.skin;
	rm_legs.scale = qp_self.scale;
	rm_legs.alpha = bound(0.05, cvar("cl_legs_alpha"), 1);
	if (rm_legs.rm_legsolid != (cvar("cl_legs_alpha") >= 0.5)) RM_LegsShader();
	rm_legs.angles = qp_self.angles;
	// Put the hips behind the eye. A strictly vertical view should see
	// the boots rather than look down the open ends of both thighs.
	makevectors(qp_self.angles);
	rm_legs.origin = qp_self.origin - v_forward * RM_LEGSBACK;
	rm_legs.skeletonindex = qp_self.skeletonindex;
	addentity(rm_legs);
	rm_legs.skeletonindex = 0;
};

// P2818: in first person nothing of your own body shows but the legs (RM_Legs), and those only when
// you look down far enough. Until then it is posed cl_body_rate times a second instead of every frame (it stays in
// place, for water and doors that show it, and a crash poses it anew). Each pose leaves hips, knees and boots here:
// forward and up from the body's origin, as RM_Legs draws them.
entity pg_wires;		// everyone's portal pairs (cl_portalgun.qc)
#define QP_LEGPOINTS 6
#define QP_LEGMARGIN 14		// a boot or thigh round its joint, and how far a pose this old can be off
float qp_legx[QP_LEGPOINTS], qp_legz[QP_LEGPOINTS];
float qp_legs_known;
float qp_bodyposes, qp_bodykept;	// developer 2 prints them

void() QP_LegsKeep =
{
	local float i, back;
	local vector b;
	qp_legs_known = FALSE;
	if (!qp_self.skeletonindex || !qp_hip) return;
	back = RM_LEGSBACK;
	for (i = 0; i < QP_LEGPOINTS; i += 1)
	{
		b = skel_get_boneabs(qp_self.skeletonindex, qp_hip + 1 + i) * qp_self.scale;
		qp_legx[i] = b_x - back + ((i == 2 || i == 5) ? 8 : 0);	// the toes
		qp_legz[i] = b_z;
	}
	qp_legs_known = TRUE;
};

// Is any of it above the bottom edge of the view?
float(vector org) QP_LegsSeen =
{
	local vector eye, ang, size;
	local float i, a, sn, cs, h, mode;
	ang = getproperty(VF_ANGLES);
	if (!qp_legs_known || fabs(ang_z) > 1 || fabs(QP_SignedAngle(ang_y - qp_self.angles_y)) > 20) return TRUE;
	a = getproperty(VF_FOVY) * 0.5;
	if (a <= 0)
	{	// The engine works it out at the render (V_CalcAFov): from here the fov is the vertical one, h its share.
		a = getproperty(VF_AFOV);
		if (a <= 0) a = cvar("fov");
		a = bound(10, a, 170) * (0.5 * 3.14159265 / 180);
		size = getproperty(VF_SIZE);
		mode = cvar("scr_fov_mode");
		h = 1;
		if (mode == 4) { if (size_x * 3 >= size_y * 4) h = 0.75; }
		else if (mode != 1 && mode != 3 && size_x > size_y) h = size_y / size_x;
		a = atan2(sin(a) * h, cos(a)) * (180 / 3.14159265);
	}
	a = (ang_x + a) * (3.14159265 / 180);
	sn = sin(a);
	cs = cos(a);
	eye = getproperty(VF_ORIGIN);
	h = eye_z - org_z;
	for (i = 0; i < QP_LEGPOINTS; i += 1)
		if (qp_legx[i] * sn + (qp_legz[i] - h) * cs > -QP_LEGMARGIN) return TRUE;
	return FALSE;
};

// Must your own body be posed this frame? Always where something else reads or shows the pose.
// eyes: QP_LegsWanted.
float(float eyes, vector org) QP_PoseDue =
{
	local float rate, age;
	rate = cvar(cvar("r_shadows_active") ? "cl_body_shadowrate" : "cl_body_rate");	// P2937: its shadow shows
	age = cltime - qp_self.qp_dtbase;
	if (rate <= 0 || cvar("cl_surf_camera") == 1 || hud_external_view || btl_on || pg_wires || qp_doll || qp_wallat || !qp_ragman || !rm_articulated ||
	    !qp_self.qp_dtbase || age < 0 || age * rate >= 1 || !qp_self.skeletonindex || qp_self.modelindex != qp_mi) return TRUE;
	// A jump of this size is a teleport or a very fast ride: QP_Pose judges those.
	if (vlen(org - qp_self.origin) > 60) return TRUE;
	return eyes && QP_LegsSeen(org);
};

// P2820: P2438 asked QP_Chase for this, which since P2264 only says that a camera cut is allowed: the legs were drawn
// with cl_surf_camera 2 alone. The engine leaves them out of every outside camera and every reflection (RF_FIRSTPERSON).
float(float chase) QP_LegsWanted =
{
	if (!cvar("cl_legs")) return FALSE;	// nothing to see: cl_body_rate at any pitch
	return !chase || (cvar("cl_surf_camera") != 1 && !qp_camready);
};

// World physics and rendering only: fail/teleport can move the live player
// away without moving the local crash scene or changing any server state.
void(float liveview) QP_SelfFrame =
{
	local float wev, seq, weapon, chase, duck, blend, legs, eyes;
	local vector feet, ang, hip, worldhip, dollorg;
	rm_localshot = FALSE;
	legs = TRUE;
	if (!qp_mi) return;
	QP_WarmFrame();                 // P2294: once a map
	chase = QP_Chase();
	eyes = FALSE;
	if (qp_doll)
	{
		// The launch can precede reliable *bko. Once seen, release even a held
		// camera on respawn, not on the next keypress of the new life.
		if (qp_doll.qr_batted && btl_on && Battle_OutOf(player_localnum)) qp_doll.qp_sawko = TRUE;
		if (!liveview || !chase || !cvar("cl_ragdoll_enabled") || intermission ||
		    (qp_doll.qp_sawko && !Battle_OutOf(player_localnum)) ||
		    (qp_doll.qr_batted && (!cvar("cl_ragdoll_remote_crashes") || getstatf(STAT_FS_TIMERSTATE) == TS_RUNNING)) ||
		    (qp_doll.qp_failed ? cvar("cl_ragdoll_fail") < 1 : (qp_doll.qr_batted ? !QP_LaunchWanted() : !QP_CrashWanted())))
			QP_FreeDoll("view exit", TRUE);
		else if (cltime >= qp_dolluntil && !(qp_doll.qp_sawko && qp_camready) && (!cvar("hud_crash_hold") || (qp_doll.qr_batted && (!qp_camready || (btl_bomb && !qp_doll.qp_sawko)))))
			QP_FreeDoll("joke complete", TRUE);   // Never hold a blocked cut the player cannot dismiss.
	}
	if ((qp_doll || qp_wallat) && qp_saveseq != SaveEvent_Seq())
	{
		qp_saveseq = SaveEvent_Seq();
		if (FS_SlopOp(SaveEvent_Slop()) == SLOP_LOADED) QP_KeyCut();
	}
	wev = getstatf(STAT_QP_SHOT);
	if (!liveview || !qp_self || intermission)
	{
		qp_wallat = 0;
		qp_selfstat = -1;
		if (qp_self)
		{
			qp_self.qp_shotat = qp_self.qp_burst = 0;
			// The detached ghost eye reuses this rig later in the same view.
			// Clearing its clock every frame kills the velocity history. The
			// model transition and the ordinary gap/warp checks still reset it.
			if (!rec_gh_on || !qp_self.rm_tail || intermission) qp_self.qp_dtbase = 0;
		}
		QP_FreeDoll("view exit", TRUE);
		qf_ok = FALSE;              // P2294: no fail body across a view change
		return;
	}
	if (qp_selfstat >= 0)
	if (wev != 0)
	if (wev != qp_selfstat)
	{
		seq = floor(wev / 1024);
		weapon = floor((wev - seq * 1024) / 8);
		QP_ReadShot(qp_self, seq * 8 + (wev & 7), weapon);
		ang = getproperty(VF_CL_VIEWANGLES);        // through a vector local: getproperty is float-typed
		if (!qp_ragman && !Stick_IsWeapon(weapon) && !PG_IsWeapon(weapon) && weapon != FS_WEAPON_ROCKET && (wev & 3) != FS_WEV_MODE)
			QP_ShotPain(pmove_org + [0, 0, getstatf(STAT_VIEWHEIGHT)], ang, weapon == FS_WEAPON_KNIFE ? 80 : 8192, player_localnum);
	}
	qp_selfstat = wev;
	// P2526 (Lex: floating in the air in third person): a Battle/Bomb Surf spectator or knocked-out player is held
	// where their body was (a spawn above the floor, mid-air): they have no body to show
	// Lex 23 Dec: knocked out with nobody to watch (alone in Bomb Surf's warm-up), your own crash ragdoll and its camera
	// still play (they had no spectator camera to take over, so the view stayed first person)
	if (btl_on) if (!Battle_TeamOf(player_localnum) || Battle_OutOf(player_localnum)) if (Spec_Active() || (!qp_wallat && !qp_doll))
	{
		qp_self.rm_held = 0;        // P2699: nor a bat
		return;
	}
	ang = getproperty(VF_CL_VIEWANGLES);
	duck = getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED;
	feet = QP_Feet(pmove_org, duck);
	if (ball_on)
	{
		Ball_Self(feet, duck);
		return;
	}
	qp_self.colormap = Battle_Colormap(player_localnum + 1);     // P2529
	Battle_BodyLight(qp_self);
	qp_self.btl_cmslot = player_localnum + 1;
	qp_self.renderflags = RF_EXTERNALMODEL | QP_SWAPCOLORS;
	RM_Flight(qp_self, !qp_house && getstatf(STAT_FS_MOVETYPE) == MOVETYPE_NOCLIP);
	qp_self.rm_riding = (!qp_self.rm_tail && getstatf(STAT_FS_RAMPCONTACT));
	if (qp_self.rm_riding) qp_self.rm_surfvel = pmove_vel;
	if (qp_self.rm_tail)
	{
		qf_ok = FALSE;
		QP_Pose(qp_self, feet, ang, FALSE, FALSE, FALSE, FALSE);
		addentity(qp_self);
		return;
	}
	QP_FailTrack(feet);             // P2294: before this frame's pose replaces the one a jump leaves behind
	if (qp_house)
	{
		qp_self.angles = [0, ang_y, 0];
		qp_self.qp_ducked = duck;
		qp_self.scale = 1;
	}
	else
	{
		// P2539: your own body sits dizzy too (third person); held (MOVETYPE_NONE) it reads off the ground
		Battle_SitBlend(qp_self, player_localnum, pmove_onground || getstatf(STAT_FS_MOVETYPE) == MOVETYPE_NONE);
		worldhip = feet + [0, 0, 24 * qp_self.scale];
		eyes = QP_LegsWanted(chase);
		if (QP_PoseDue(eyes, worldhip))
		{
			QP_Pose(qp_self, feet, ang, pmove_onground, duck, FALSE, FALSE);
			if (eyes)
			{
				RM_LegsLoad();
				QP_LegsKeep();
				if (rm_legs_warm > 0) rm_legs_warm -= 1;	// the engine draws a skeleton's model wherever it is
				else legs = QP_LegsSeen(qp_self.origin);
			}
			qp_bodyposes += 1;
		}
		else
		{	// P2818
			setorigin(qp_self, worldhip);
			qp_self.angles = [0, ang_y, 0];
			qp_self.qp_ducked = duck != 0;
			legs = FALSE;
			qp_bodykept += 1;
		}
		if (qp_bodyposes + qp_bodykept >= 5000)
		{
			if (cvar("developer") >= 2) print(sprintf("own body: posed in %g of %g frames\n", qp_bodyposes, qp_bodyposes + qp_bodykept));
			qp_bodyposes = qp_bodykept = 0;
		}
		if (hud_external_view) Battle_BodyFx(qp_self, player_localnum);    // its eyes and birds (not round the first-person eye)
	}
	QP_FailKeep(feet);
	if (qp_wallat)
	{
		// No wall trace, blood or second wall sound for a stick. A run
		// can start after packet receipt.
		if (qp_wallnormal == '0 0 0')
		{
			if (chase && cltime < qp_walluntil && getstatf(STAT_FS_TIMERSTATE) != TS_RUNNING &&
			    cvar("cl_ragdoll_remote_crashes") && QP_LaunchWanted())
			{
				qp_wallpoint_ok = FALSE;
				if (!qp_house) QP_Pain(qp_wallorg + '0 0 40', player_localnum);     // P2914
				QP_StartDoll(FALSE, TRUE);
				if (qp_doll && qp_doll.qr_batted)
				{
					Joke_StickCrash();
					if (cvar("developer") >= 2) print(sprintf("stick: launched slot %g with %v (camera)\n", qp_doll.qr_slot, qp_wallvel));
				}
			}
		}
		else if (chase && cltime < qp_walluntil)
		{
			QP_FindWallPoint();
			QP_ImpactSound(qp_wallpoint, qp_wallforce, qp_house);
			if (!qp_house) QP_Pain(qp_wallpoint, player_localnum);
			if (qp_wallpoint_ok && !qp_house) QP_Blood(qp_wallpoint, qp_wallnormal, qp_wallvel, qp_wallforce);
			QP_StartDoll(FALSE, FALSE);
		}
		qp_wallat = 0;
	}
	if (qp_house)
	{
		if (qp_doll)
		{
			House_Frame(qp_doll);
			QP_DollCamera(qp_doll.house_centre, '0 0 0');
			QP_ApplyCrashView();
			addentity(qp_doll);
		}
		return;
	}
	if (qp_doll)
	{
		if (!skel_ragupdate(qp_doll, "", qp_pose)) QP_FreeDoll("physics update failed", FALSE);
		else
		{
			hip = skel_get_boneabs(qp_doll.skeletonindex, qp_hip) * qp_doll.scale;
			// Test a finite pose before using it to position the render entity.
			if (!(hip * hip < 512 * 512)) QP_FreeDoll("invalid pose", FALSE);
			else
			{
				makevectors(qp_doll.angles);
				worldhip = qp_doll.origin + hip_x * v_forward - hip_y * v_right + hip_z * v_up;
				// Bind the render bounds to the moving pelvis, not the impact site.
				// Re-derive the passive pose relative to this origin; Box3D bodies
				// stay in world space and receive no new position or velocity.
				if (hip * hip > 32 * 32)
				{
					setorigin(qp_doll, worldhip);
					if (!skel_ragupdate(qp_doll, "", qp_pose))
					{
						QP_FreeDoll("physics rebase failed", FALSE);
						addentity(qp_self);
						return;
					}
				}
				blend = bound(0, 1 - (cltime - qp_dollborn) / 0.10, 1);
				QP_DollCamera(worldhip, qp_dollblend * (blend * blend));
				QP_ApplyCrashView();
				if (qp_ragman) RM_Reflex(qp_doll);
				else QP_DollLanding(worldhip);
				if (qp_gun)
				if (QP_RagPlace(qp_gun, qp_pose, "Gun", 36)) addentity(qp_gun);
				if (qp_axe)
				if (QP_RagPlace(qp_axe, qp_pose, "Axe", 28)) addentity(qp_axe);
				qp_dollworst = max(qp_dollworst, clframetime);
				if (!qp_dollmid && cltime - qp_dollborn >= 0.5)
				{
					qp_dollmid = TRUE;
					if (cvar("hud_joke_debug")) print(sprintf("quake doll: active at %.3fs (worst frame since the cut %.1f ms, crash %g)\n",
					                                          cltime - qp_dollborn, qp_dollworst * 1000, qp_dolls));
					if (cvar("hud_joke_debug") >= 2)
						print(sprintf("quake doll: drop travel gun %.1f, axe %.1f\n", QP_DropTravel(qp_gun, "Gun"), QP_DropTravel(qp_axe, "Axe")));
				}
				// Ease only the submitted mesh from the last live pose. Collision
				// clearance and the solver keep their original transform.
				dollorg = qp_doll.origin;
				qp_doll.origin = dollorg + qp_dollblend * (blend * blend);
				addentity(qp_doll);
				RM_QueueLinks(qp_doll);
				QP_DrawCrashHat(qp_doll);
				QP_ItemsKit(qp_doll, Inv_Public(player_localnum), 0, TRUE, FALSE);   // P2294: the ice aura on the body
				qp_doll.origin = dollorg;
				return;
			}
		}
	}
	if (QP_RemoteHidesBody(player_localnum + 1)) return;
	if (eyes && !qp_house && legs) RM_Legs();
	if (Xmas_HatOn(player_localnum)) Xmas_HatQuake(qp_self);   // P2287
	PG_AddBody(qp_self, qp_self, player_localnum + 1);
};
