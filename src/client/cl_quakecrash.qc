// Never give a remote scene the camera. Route the local stick victim
// to QP_QueueCrash before creating any spectator copy.
#define QP_REMOTE_MAX 5
entity qp_remote[QP_REMOTE_MAX];
float qp_remote_next;
.float qr_born, qr_loss, qr_pose, qr_user;   // qr_slot: cl_quakeplayer.qc
.vector qr_org, qr_vel, qr_normal, qr_blend;
.entity qr_gun, qr_axe;
.float qr_held;         // saw this victim acknowledge their camera on this hit
.float qr_knocked;      // P2294: this scene knocked its player's hat off (Hats_Back when it retires)

void(entity e) QP_RemoteRemoveProp =
{
	if (!e) return;
	if (e.skeletonindex)
	{
		skel_ragupdate(e, "cleardoll", 0);
		skel_delete(e.skeletonindex);
	}
	remove(e);
};

void(float i) QP_RemoteFree =
{
	local entity e;
	e = qp_remote[i];
	if (!e) return;
	QP_RemoteRemoveProp(e.qr_gun);
	QP_RemoteRemoveProp(e.qr_axe);
	if (e.qr_pose) skel_delete(e.qr_pose);
	if (e.qr_knocked) Hats_Back(e.qr_slot - 1);    // P2294: the live body shows again, hat on
	Hats_SceneGone(e);
	QP_RemoteRemoveProp(e);
	qp_remote[i] = world;
};

// A started scene (qr_pose) goes to pile-up when it is on; otherwise it is freed.
void(float i) QP_RemoteRetire =
{
	local entity e;
	e = qp_remote[i];
	if (e)
	if (!e.house_half && e.qr_pose)
	if (QP_KeepAftermath(e, e.qr_gun, e.qr_axe, e.qr_pose, e.qr_slot != player_localnum + 1))
	{
		if (e.qr_knocked) Hats_Back(e.qr_slot - 1);   // P2294: its hats stay with the kept body
		if (cvar("hud_joke_debug")) print(sprintf("quake pile: kept body for slot %g\n", e.qr_slot));
		qp_remote[i] = world;
		return;
	}
	QP_RemoteFree(i);
};

float() QP_RemoteActive =
{
	local float i;
	for (i = 0; i < QP_REMOTE_MAX; i += 1)
		if (qp_remote[i]) return TRUE;
	return FALSE;
};

void() QP_RemoteReset =
{
	local float i;
	for (i = 0; i < QP_REMOTE_MAX; i += 1) QP_RemoteFree(i);
	qp_remote_next = 0;
};

// P2294: one crash scene for player `slot` (1-based): a lobby crash event, a crash this client saw in another
// player's movement (QP_BodyWatch: the live lobbies send no events), or your own fail body (normal '0 0 0').
// Returns the scene, or world when Quake/ragdolls are off or this player already has one younger than 1.5 s
// (a lobby event and this client's own detection of the same crash).
entity(float slot, vector org, vector normal, vector vel, float yaw, float loss) QP_SceneSpawn =
{
	local float i, idx;
	local entity e;
	if (!qp_mi || slot < 1 || slot > QP_NET_SLOTS) return world;
	idx = -1;
	for (i = 0; i < QP_REMOTE_MAX; i += 1)
	{
		e = qp_remote[i];
		if (e && e.qr_slot == slot)
		{
			// A wall echo must not replace the body the victim is watching.
			if (e.qr_user == stof(getplayerkeyvalue(slot - 1, "userid")))
			if (e.qr_held || (cltime - e.qr_born < 1.5 && cltime >= e.qr_born)) return world;
			idx = i;
			break;
		}
		if (!e && idx < 0) idx = i;
	}
	if (idx < 0) { idx = qp_remote_next; qp_remote_next = (qp_remote_next + 1) % QP_REMOTE_MAX; }
	QP_RemoteRetire(idx);
	e = spawn();
	e.qr_slot = slot;
	e.qr_user = stof(getplayerkeyvalue(slot - 1, "userid"));
	e.qr_org = org;
	e.qr_vel = vel;
	e.qr_normal = normal;
	e.qr_loss = loss;
	e.qr_born = cltime;
	e.angles = [0, yaw, 0];
	qp_remote[idx] = e;
	return e;
};

void() QP_RemoteEvent =
{
	local float slot, yaw, loss, stick;
	local vector org, normal, vel;
	local entity scene;
	// Consume the complete packet even while opting out or changing maps.
	slot = readbyte();
	org_x = readfloat(); org_y = readfloat(); org_z = readfloat();
	normal_x = readfloat(); normal_y = readfloat(); normal_z = readfloat();
	vel_x = readfloat(); vel_y = readfloat(); vel_z = readfloat();
	yaw = readfloat(); loss = readfloat();
	// Only stick hits send a zero normal over the network. The hitter,
	// victim and nearby viewers share this seed. Only the victim can cut.
	stick = (normal == '0 0 0');
	if (!cvar("cl_ragdoll_remote_crashes") || !(loss >= 85)) return;
	if (!stick && slot == player_localnum + 1) return;
	if (!stick && btl_on) return;      // P2509: a wall crash; Battle/Bomb Surf keep only bat and blast launches
	if (stick && getstatf(STAT_FS_TIMERSTATE) == TS_RUNNING) return;
	// P2467: a battle knockout watches the hitter, the doll is a scene; Lex 23 Dec: with nobody to watch, your own crash camera
	if (stick && slot == player_localnum + 1 && (!btl_on || !Battle_AnyoneToWatch()))
	{
		// Keep a held view and its key grace intact. Always-first and
		// crash-camera opt-outs still get the old cosmetic launch.
		if (qp_doll || qp_wallat) return;
		if (qp_self && !qp_self.rm_tail && QP_LaunchWanted() && QP_Chase())
		{
			QP_QueueCrash(org, normal, vel, loss, cltime + QP_NET_LIFE);
			return;
		}
	}
	scene = QP_SceneSpawn(slot, org, normal, vel, yaw, loss);
	if (scene) scene.qr_batted = stick;
};

// Hide a runner for two seconds after a wall, or through their stick
// camera. Never hide a new occupant, a failed spawn or a fail echo.
float(float slot) QP_RemoteHidesBody =
{
	local float i;
	local entity e;
	for (i = 0; i < QP_REMOTE_MAX; i += 1)
	{
		e = qp_remote[i];
		if (e && e.qr_slot == slot && (e.qr_pose || e.house_half) && !e.qr_haspose && cltime >= e.qr_born && (e.qr_held || cltime < e.qr_born + 2))
			return e.qr_user == stof(getplayerkeyvalue(slot - 1, "userid"));
	}
	return FALSE;
};

float(entity e) QP_RemoteStart =
{
	local entity live;
	local float force, hit_ok, splats, impacts, can, house;
	local vector point;
	house = Inv_House(e.qr_slot - 1);
	force = bound(0, (e.qr_loss - 85) / 625, 1);
	hit_ok = FALSE;
	point = e.qr_org + '0 0 40';
	if (e.qr_normal != '0 0 0')     // P2294: a fail body hit no wall: no blood, no impact
	{
		point = QP_TraceWallPoint(e.qr_org, e.qr_normal);
		hit_ok = (trace_fraction < 1 && !trace_startsolid && trace_plane_normal * e.qr_normal > 0.8);
		if (hit_ok) e.qr_normal = trace_plane_normal;
		splats = qp_splats;
		impacts = qp_impacts;
		if (hit_ok && !house) QP_Blood(point, e.qr_normal, e.qr_vel, force);
		QP_ImpactSound(point, force, house);
		QP_Pain(point, e.qr_slot - 1);          // P2914
		if (cvar("hud_joke_debug"))
			print(sprintf("quake crash peer: slot %g, blood %g, sound %g, camera %g\n",
			              e.qr_slot, qp_splats - splats, qp_impacts - impacts, qp_camready));
	}
	else if (e.qr_batted) QP_Pain(point, e.qr_slot - 1);
	if (house && cvar("cl_ragdoll_enabled"))
	{
		live = Body_Find(e.qr_slot - 1);
		if (e.qr_normal != '0 0 0') e.qr_knocked = Hats_Worn(e.qr_slot - 1) != 0;
		House_Spawn(e, e.qr_org, e.qr_normal, e.qr_vel, e.qr_haspose ? e.qp_ducked : ((live && live.pb_duck == 1) ? 1 : 0));
		return TRUE;
	}
	// Nested: QC's || would call quake_player_physics on an engine without it.
	can = (cvar("cl_ragdoll_enabled") && checkbuiltin(skel_ragupdate) && QP_Exists(QP_DOLL));
	if (can)
	if (checkbuiltin(quake_player_physics))
	if (!quake_player_physics(1)) can = FALSE;
	if (can)
	if (!cvar_type("physics_box3d_unitscale")) can = FALSE;
	if (!can)
	{
		if (e.qr_normal != '0 0 0') Hats_KnockOff(e.qr_slot - 1, world, '0 0 0', e.qr_vel, e.qr_normal);
		return FALSE;
	}
	e.colormap = Battle_Colormap(e.qr_slot);     // P2529
	Battle_BodyLight(e);
	e.btl_cmslot = e.qr_slot;
	e.renderflags = QP_SWAPCOLORS;
	setmodelindex(e, qp_bodymi ? qp_bodymi : qp_mi);
	e.skin = qp_ragman ? RM_CrashSkin(TRUE, RM_Paint(e.qr_slot)) : 0;
	e.basebone = qp_spine;
	if (!e.qr_haspose)
	{
		e.scale = QP_StandingScale();
		e.frame = e.frame2 = QP_RUN;
		e.baseframe = e.baseframe2 = QP_RUN;
	}
	live = e.qr_haspose ? world : Body_Find(e.qr_slot - 1);
	// Take the live scale even when ducked; an older engine's doll is standing size only.
	if (live && live.modelindex == qp_mi && (!live.qp_ducked || checkbuiltin(skel_ragupdate_scaled)) && live.scale > 0)
	if (vlen(live.origin - (e.qr_org + ('0 0 24' + e.qr_normal * 16) * live.scale)) < 36 * live.scale)
	{
		e.scale = live.scale;
		e.frame = live.frame; e.frame2 = live.frame2; e.lerpfrac = live.lerpfrac;
		e.baseframe = live.baseframe; e.baseframe2 = live.baseframe2; e.baselerpfrac = live.baselerpfrac;
		e.qr_blend = live.origin - e.qr_org - '0 0 24' * e.scale;
	}
	setorigin(e, e.qr_org + ('0 0 24' + e.qr_normal * 16) * e.scale);
	e.qr_blend -= e.qr_normal * (16 * e.scale);
	e.qr_pose = skel_create(e.modelindex);
	e.skeletonindex = skel_create(e.modelindex, 1);
	if (!e.qr_pose || !e.skeletonindex || !skel_build(e.qr_pose, e, e.modelindex, 0, 0, 0)) return FALSE;
	if (!QP_RagStart(e, QP_DOLL, e.qr_pose)) return FALSE;
	e.qr_blend = QP_ImpactWall(e, e.qr_normal, point, hit_ok, e.qr_blend);
	QP_SeedDoll(e, e.qr_normal, e.qr_vel, force, point, hit_ok, e.qr_blend);
	if (e.qr_batted && cvar("developer") >= 2)
		print(sprintf("stick: launched slot %g with %v\n", e.qr_slot, e.qr_vel));
	QP_CrashHat(e, e.qr_normal != '0 0 0');
	if (qp_bodymi)
	{	// P2914: only what was in his hands comes loose
		if (QP_GearKind(live) == 1) e.qr_gun = QP_Drop(e, e.qr_pose, qp_gunmi, FALSE, e.qr_normal, e.qr_vel, force);
		if (QP_GearKind(live) == 2) e.qr_axe = QP_Drop(e, e.qr_pose, qp_axemi, TRUE, e.qr_normal, e.qr_vel, force);
	}
	if (live) RM_LooseThrow(e, live, live.rm_held, e.qr_vel, e.qr_normal, force);   // P2464
	if (cvar("hud_joke_debug")) print(sprintf("quake crash peer: ragdoll spawned for slot %g\n", e.qr_slot));
	if (e.qr_normal != '0 0 0')
	{
		e.qr_knocked = Hats_Worn(e.qr_slot - 1) != 0;
		Hats_KnockOff(e.qr_slot - 1, e, '0 0 0', e.qr_vel, e.qr_normal);   // P2294: kept with this body
	}
	QP_EnforceLimit();
	return TRUE;
};

void(float visible) QP_RemoteFrame =
{
	local float i, age, fade, blend;
	local vector old;
	local entity e;
	if (!qp_mi) { QP_RemoteReset(); return; }
	for (i = 0; i < QP_REMOTE_MAX; i += 1)
	{
		e = qp_remote[i];
		if (!e) continue;
		// P2294: cl_ragdoll_remote_crashes 0 drops other players' scenes, not your own fail body
		if (e.qr_batted && getstatf(STAT_FS_TIMERSTATE) == TS_RUNNING) { QP_RemoteFree(i); continue; }
		if (!cvar("cl_ragdoll_remote_crashes") && (e.qr_batted || e.qr_slot != player_localnum + 1)) { QP_RemoteFree(i); continue; }
		age = cltime - e.qr_born;
		if (age < 0) { QP_RemoteFree(i); continue; }
		if (e.qr_batted && e.qr_slot != player_localnum + 1)
		{
			if (e.qr_user != stof(getplayerkeyvalue(e.qr_slot - 1, "userid"))) { QP_RemoteFree(i); continue; }
			if (!strcmp(getplayerkeyvalue(e.qr_slot - 1, "*batcam"), "1"))
			{
				if (!e.qr_held && cvar("developer") >= 2) print(sprintf("stick: holding slot %g\n", e.qr_slot));
				e.qr_held = TRUE;
			}
			else if (e.qr_held)
			{
				if (cvar("developer") >= 2) print(sprintf("stick: returned slot %g after %.2fs\n", e.qr_slot, age));
				QP_RemoteRetire(i);
				continue;
			}
		}
		if (!e.qr_held && age >= QP_NET_LIFE) { QP_RemoteRetire(i); continue; }
		if (!e.qr_pose && !e.house_half)
		if (!QP_RemoteStart(e)) { QP_RemoteFree(i); continue; }
		if (!cvar("cl_ragdoll_enabled")) { QP_RemoteFree(i); continue; }
		if (e.house_half)
		{
			House_Frame(e);
			e.alpha = e.qr_held ? 1 : bound(0.01, (QP_NET_LIFE - age) / 0.22, 1);
			if (visible && Scene_InPVS(e, FALSE)) addentity(e);
			continue;
		}
		if (!visible) continue;
		if (!QP_RagPlace(e, e.qr_pose, "Hip", 52)) { QP_RemoteFree(i); continue; }
		if (qp_ragman) RM_Reflex(e);
		old = e.origin;
		blend = bound(0, 1 - age / 0.10, 1);
		fade = (e.qr_held || cvar("cl_ragdoll_pileup")) ? 1 : bound(0.01, (QP_NET_LIFE - age) / 0.22, 1);
		e.alpha = fade;
		e.origin = old + e.qr_blend * (blend * blend);
		if (Scene_InPVS(e, FALSE))
		{
			addentity(e);
			RM_QueueLinks(e);
			QP_DrawCrashHat(e);
			QP_ItemsKit(e, Inv_Public(e.qr_slot - 1), 0, TRUE, FALSE);   // P2294: the ice aura on the body
		}
		e.origin = old;
		if (e.qr_gun)
		if (QP_RagPlace(e.qr_gun, e.qr_pose, "Gun", 36) && Scene_InPVS(e.qr_gun, FALSE)) { e.qr_gun.alpha = fade; addentity(e.qr_gun); }
		if (e.qr_axe)
		if (QP_RagPlace(e.qr_axe, e.qr_pose, "Axe", 28) && Scene_InPVS(e.qr_axe, FALSE)) { e.qr_axe.alpha = fade; addentity(e.qr_axe); }
	}
};

// P2294: other players' wall crashes, seen from their movement. The live lobbies' engine reports no crashes
// (the lobby's QP_EV_CRASH needs the mover's qp_crash_* seed, which their build lacks), so a viewer with Quake
// models on finds them itself: the rendered body's speed (from its drawn path; the pose stream sends velocity
// only to spectators) drops into a near-vertical face it hit -- Joke_Frame's test (P2481 Joke_HitFace) with your
// own hud_crash_speed and hud_crash_loss. A lobby that does send the event and this find the same crash once
// (QP_SceneSpawn's 1.5 s). Called from Body_Predraw for each Quake body in view.
.float qw_pk, qw_pkt, qw_have, qw_prevt;
.vector qw_pkv, qw_prev, qw_pko;
void(entity b) QP_BodyWatch =
{
	local float dt, h1, need, lost, entry, exitspd, hard, bump;
	local vector org, vel, dv, normal, feet;
	local string mode;
	org = b.pb_rorg;
	dt = cltime - b.qw_prevt;
	mode = serverkey("gamemode");
	if (!cvar("cl_ragdoll_remote_crashes") || !cvar("cl_ragdoll_enabled") || !(mode == "" || mode == "surf") ||
	    b.pb_snap || b.pb_starved || (b.pb_st & (BT_JUMP | BT_HOLD | BT_STARVED | BT_UNDER)) ||
	    (b.pb_rfl & (PBF_HELD | PBF_NOCLIP)) || dt <= 0 || dt > 0.1 || vlen(org - b.qw_prev) > 256)
	{
		b.qw_have = FALSE;
		b.qw_prev = org;
		b.qw_prevt = cltime;
		return;
	}
	vel = (org - b.qw_prev) / dt;
	b.qw_prev = org;
	b.qw_prevt = cltime;
	h1 = vlen([vel_x, vel_y, 0]);
	if (cltime - b.qw_pkt > JK_WALL_WINDOW) b.qw_have = FALSE;
	need = b.qw_pk * bound(0.05, cvar("hud_crash_loss"), 1);
	dv = b.qw_pkv - vel;
	hard = (b.qw_pk >= cvar("hud_crash_speed") && vlen([dv_x, dv_y, 0]) >= max(25, need));
	bump = (qp_ragman && rm_eyes && b.qw_pk - h1 >= RM_BUMP && b.rm_zap_until <= cltime && !Inv_House(b.pb_slot - 1));
	if (b.qw_have && (hard || bump))
	{
		Joke_Hull(b.pb_rfl & PBF_DUCKED);
		// From the peak: the drawn path blends pose cells, so a hit inside one cell shows as two steps
		// with a steady-looking stretch between them (Joke_Frame's steady frame would land in the hit).
		lost = Joke_HitFace(b.qw_pko, b.qw_pkv, org, vel);
		normal = jk_hn;
		feet = jk_he + [0, 0, jk_hzoff];
		if (lost > 0)
		{
			entry = vlen(b.qw_pkv);
			exitspd = vlen(vel);
			hard = (hard && lost >= max(85, need) && entry - exitspd >= max(70, entry * 0.25));
			if (hard || (bump && lost >= RM_BUMP && entry - exitspd >= RM_BUMP))
			if (!(exitspd > entry * 0.5 && vel_z > max(400, exitspd * 0.7)))   // a ramp redirect upwards
			{
				if (!hard) { RM_Zap(b); return; }
				if (btl_on) { b.qw_have = FALSE; return; }     // P2509: no wall crashes in Battle/Bomb Surf
				if (cvar("hud_joke_debug")) print(sprintf("quake crash seen: slot %g, %.0f into the wall, %.0f -> %.0f u/s\n",
				                                          b.pb_slot, lost, entry, exitspd));
				QP_SceneSpawn(b.pb_slot, feet, normal, b.qw_pkv, b.pb_rang_y, lost);
				b.qw_have = FALSE;
				return;
			}
		}
	}
	if (!b.qw_have || h1 >= b.qw_pk)
	{
		b.qw_have = TRUE;
		b.qw_pk = h1;
		b.qw_pko = org;
		b.qw_pkv = vel;
		b.qw_pkt = cltime;
	}
};
