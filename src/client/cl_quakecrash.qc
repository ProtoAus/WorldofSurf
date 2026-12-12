// Remote crash scenes are cosmetic and never enter the local camera/joke state.
#define QP_REMOTE_MAX 5
entity qp_remote[QP_REMOTE_MAX];
float qp_remote_next;
.float qr_slot, qr_born, qr_loss, qr_pose;
.vector qr_org, qr_vel, qr_normal, qr_blend;
.entity qr_gun, qr_axe;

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
	QP_RemoteRemoveProp(e);
	qp_remote[i] = world;
};

// A started scene (qr_pose) goes to pile-up when it is on; otherwise it is freed.
void(float i) QP_RemoteRetire =
{
	local entity e;
	e = qp_remote[i];
	if (e)
	if (e.qr_pose)
	if (QP_KeepAftermath(e, e.qr_gun, e.qr_axe, e.qr_pose, TRUE))
	{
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

void() QP_RemoteEvent =
{
	local float slot, yaw, loss, i, idx;
	local vector org, normal, vel;
	local entity e;
	// Consume the complete packet even while opting out or changing maps.
	slot = readbyte();
	org_x = readfloat(); org_y = readfloat(); org_z = readfloat();
	normal_x = readfloat(); normal_y = readfloat(); normal_z = readfloat();
	vel_x = readfloat(); vel_y = readfloat(); vel_z = readfloat();
	yaw = readfloat(); loss = readfloat();
	if (!cvar("cl_quake_player") || !cvar("cl_quake_remote_crashes") || !qp_mi ||
	    slot < 1 || slot > QP_NET_SLOTS || slot == player_localnum + 1 || !(loss >= 85)) return;
	idx = -1;
	for (i = 0; i < QP_REMOTE_MAX; i += 1)
	{
		e = qp_remote[i];
		if (e && e.qr_slot == slot) { idx = i; break; }
		if (!e && idx < 0) idx = i;
	}
	if (idx < 0) { idx = qp_remote_next; qp_remote_next = (qp_remote_next + 1) % QP_REMOTE_MAX; }
	QP_RemoteRetire(idx);
	e = spawn();
	e.qr_slot = slot;
	e.qr_org = org;
	e.qr_vel = vel;
	e.qr_normal = normal;
	e.qr_loss = loss;
	e.qr_born = cltime;
	e.angles = [0, yaw, 0];
	qp_remote[idx] = e;
	Xmas_HatCrash(slot - 1, org, vel, normal);   // P2287
};

float(float slot, vector org, vector velocity) QP_RemoteHidesBody =
{
	local float i;
	local entity e;
	if (velocity * velocity > 90 * 90) return FALSE;
	for (i = 0; i < QP_REMOTE_MAX; i += 1)
	{
		e = qp_remote[i];
		if (e && e.qr_slot == slot && e.qr_pose && vlen(org - e.qr_org) < 42 && cltime < e.qr_born + QP_NET_LIFE - 0.22)
			return TRUE;
	}
	return FALSE;
};

float(entity e) QP_RemoteStart =
{
	local entity live;
	local float force, hit_ok, splats, impacts;
	local vector point;
	force = bound(0, (e.qr_loss - 85) / 625, 1);
	point = QP_TraceWallPoint(e.qr_org, e.qr_normal);
	hit_ok = (trace_fraction < 1 && !trace_startsolid && trace_plane_normal * e.qr_normal > 0.8);
	if (hit_ok) e.qr_normal = trace_plane_normal;
	splats = qp_splats;
	impacts = qp_impacts;
	if (hit_ok) QP_Blood(point, e.qr_normal, e.qr_vel, force);
	QP_ImpactSound(point, force);
	if (cvar("hud_joke_debug"))
		print(sprintf("quake crash peer: slot %g, blood %g, sound %g, camera %g\n",
		              e.qr_slot, qp_splats - splats, qp_impacts - impacts, qp_camready));
	if (!cvar("cl_quake_ragdoll") || !checkbuiltin(skel_ragupdate) || !QP_Exists(QP_DOLL)) return FALSE;
	if (checkbuiltin(quake_player_physics))
	if (!quake_player_physics()) return FALSE;
	if (!cvar_type("physics_box3d_unitscale")) return FALSE;
	e.colormap = e.qr_slot;
	e.renderflags = QP_SWAPCOLORS;
	setmodelindex(e, qp_bodymi ? qp_bodymi : qp_mi);
	e.scale = QP_StandingScale();
	e.frame = e.frame2 = QP_RUN;
	e.basebone = qp_spine;
	e.baseframe = e.baseframe2 = QP_RUN;
	live = Body_Find(e.qr_slot - 1);
	if (live && live.modelindex == qp_mi && !live.qp_ducked && live.scale > 0)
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
	QP_SeedDoll(e, e.qr_normal, e.qr_vel, force, point, hit_ok);
	if (qp_bodymi)
	{
		e.qr_gun = QP_Drop(e, e.qr_pose, qp_gunmi, FALSE, e.qr_normal, e.qr_vel, force);
		e.qr_axe = QP_Drop(e, e.qr_pose, qp_axemi, TRUE, e.qr_normal, e.qr_vel, force);
	}
	if (cvar("hud_joke_debug")) print(sprintf("quake crash peer: ragdoll spawned for slot %g\n", e.qr_slot));
	return TRUE;
};

void(float visible) QP_RemoteFrame =
{
	local float i, age, fade, blend;
	local vector old;
	local entity e;
	if (!qp_mi || !cvar("cl_quake_remote_crashes")) { QP_RemoteReset(); return; }
	for (i = 0; i < QP_REMOTE_MAX; i += 1)
	{
		e = qp_remote[i];
		if (!e) continue;
		age = cltime - e.qr_born;
		if (age >= QP_NET_LIFE) { QP_RemoteRetire(i); continue; }
		if (age < 0) { QP_RemoteFree(i); continue; }
		if (!e.qr_pose)
		if (!QP_RemoteStart(e)) { QP_RemoteFree(i); continue; }
		if (!cvar("cl_quake_ragdoll")) { QP_RemoteFree(i); continue; }
		if (!visible) continue;
		if (!QP_RagPlace(e, e.qr_pose, "Hip", 52)) { QP_RemoteFree(i); continue; }
		old = e.origin;
		blend = bound(0, 1 - age / 0.10, 1);
		fade = cvar("cl_quake_pileup") ? 1 : bound(0.01, (QP_NET_LIFE - age) / 0.22, 1);
		e.alpha = fade;
		e.origin = old + e.qr_blend * (blend * blend);
		if (Scene_InPVS(e, FALSE)) addentity(e);
		e.origin = old;
		if (e.qr_gun)
		if (QP_RagPlace(e.qr_gun, e.qr_pose, "Gun", 36) && Scene_InPVS(e.qr_gun, FALSE)) { e.qr_gun.alpha = fade; addentity(e.qr_gun); }
		if (e.qr_axe)
		if (QP_RagPlace(e.qr_axe, e.qr_pose, "Axe", 28) && Scene_InPVS(e.qr_axe, FALSE)) { e.qr_axe.alpha = fade; addentity(e.qr_axe); }
	}
};
