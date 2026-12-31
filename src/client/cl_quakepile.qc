// Map-local crash aftermath; never spawned or stored by the server.
#define QP_PILE_MAX 16
#define QP_PILE_MOVING_MAX 4
#define QP_DECAL_MAX 192
entity qp_pile[QP_PILE_MAX];
float qp_decals[QP_DECAL_MAX];
float qp_decalnext, qp_pile_mode;
float(float handle) decal_alive = #0:decal_alive;
void(float handle) keepdecal = #0:keepdecal;
.float qpa_pose, qpa_born, qpa_quiet, qpa_sleeping, qpa_peer, qpa_tag, qpa_keepz, qpa_napped, qpa_calm;
.float qpa_kept, qpa_solid, qpa_wakes, qpa_floatchk;
.vector qpa_wakeorg;
.vector qpa_calmorg;
float qp_pile_cansleep; // 1: the engine has skel_ragupdate "sleep"; -1: it does not (asked once)
float qp_pile_cansolid; // -1: the engine has no skel_ragupdate "freeze" (P2279)
.entity qpa_gun, qpa_axe;

// P2322 (Lex, 14 Dec: "an option to limit the amount of blood splats"): cl_ragdoll_blood_max splats at once (the ring's
// first that many slots); a lowered limit removes the splats past it at the next one.
void(float handle) QP_TrackBlood =
{
	local float lim, i;
	if (handle <= 0 || !checkbuiltin(removedecal)) return;
	lim = bound(1, floor(cvar("cl_ragdoll_blood_max")), QP_DECAL_MAX);
	for (i = lim; i < QP_DECAL_MAX; i += 1)
		if (qp_decals[i]) { removedecal(qp_decals[i]); qp_decals[i] = 0; }
	if (qp_decalnext >= lim) qp_decalnext = 0;
	if (qp_decals[qp_decalnext]) removedecal(qp_decals[qp_decalnext]);
	qp_decals[qp_decalnext] = handle;
	qp_decalnext = (qp_decalnext + 1) % lim;
};

void(entity e) QP_RemoveAftermath =
{
	if (!e) return;
	if (e.skeletonindex)
	{
		skel_ragupdate(e, "cleardoll", 0);
		skel_delete(e.skeletonindex);
	}
	remove(e);
};

void(float i) QP_PileFree =
{
	local entity e;
	e = qp_pile[i];
	if (!e) return;
	QP_RemoveAftermath(e.qpa_gun);
	QP_RemoveAftermath(e.qpa_axe);
	if (e.qpa_pose) skel_delete(e.qpa_pose);
	Hats_SceneGone(e);              // P2294: its knocked-off hats go with it
	QP_RemoveAftermath(e);
	qp_pile[i] = world;
};

void() QP_PileReset =
{
	local float i;
	for (i = 0; i < QP_PILE_MAX; i += 1) QP_PileFree(i);
	if (checkbuiltin(removedecal))
	for (i = 0; i < QP_DECAL_MAX; i += 1)
	{
		if (qp_decals[i]) removedecal(qp_decals[i]);
		qp_decals[i] = 0;
	}
	qp_decalnext = 0;
	qp_pile_mode = FALSE;
};

// P2322 (Lex, 14 Dec: "the last one in the queue gets removed with its gun/axe/hat"): a full pile gives up its OLDEST
// body by when it was kept (qpa_kept, set once), with its gun, axe and hats (QP_PileFree). It used to go by qpa_born,
// which a wake on contact resets, and with QP_PILE_MOVING_MAX bodies still moving it replaced the oldest MOVING one --
// so a fresh body could go while older ones stayed. Moving bodies are bounded by QP_PileSolidify and r_ragdoll_async now.
float(entity e, entity gun, entity axe, float pose, float peer) QP_KeepAftermath =
{
	local float i, slot, oldest, kept;
	local entity old;
	if (!e || !pose || !cvar("cl_ragdoll_pileup") || !checkbuiltin(quake_camera_audio)) return FALSE;
	slot = -1;
	oldest = -1;
	kept = cltime + 1;
	for (i = 0; i < QP_PILE_MAX; i += 1)
	{
		old = qp_pile[i];
		if (!old) { if (slot < 0) slot = i; continue; }
		if (old.qpa_kept < kept) { oldest = i; kept = old.qpa_kept; }
	}
	if (slot < 0) slot = oldest;
	QP_PileFree(slot);
	qp_pile[slot] = e;
	e.qpa_gun = gun;
	e.qpa_axe = axe;
	e.qpa_pose = pose;
	e.qpa_peer = peer;
	e.qpa_born = e.qpa_kept = cltime;
	e.qpa_keepz = e.origin_z;
	e.qpa_quiet = e.qpa_calm = 0;
	e.qpa_solid = FALSE;
	e.qpa_calmorg = '0 0 0';
	e.qpa_sleeping = e.qpa_napped = FALSE;
	e.qpa_wakes = 0;
	return TRUE;
};

// Move the link bounds with each mesh, including guns that have slid away
// from the corpse. Derive the local bones again without moving world physics.
float(entity e, float pose, string tag, float extent) QP_RagPlace =
{
	local vector center, halfsize, offset;
	if (!e) return TRUE;
	if (!skel_ragupdate(e, "", pose)) return FALSE;
	if (e.qpa_tag)
	{
		center = QP_Tag(e, e.qpa_tag);
		offset = center - e.origin;
		if (offset * offset < 6 * 6) return TRUE;
		if (!(offset * offset < 4096 * 4096)) return FALSE;
	}
	else
	{
		e.qpa_tag = gettagindex(e, tag);
		if (!e.qpa_tag) return FALSE;
		center = QP_Tag(e, e.qpa_tag);
	}
	setorigin(e, center);
	if (!skel_ragupdate(e, "", pose)) return FALSE;
	halfsize = [extent, extent, extent] * e.scale;
	setsize(e, -halfsize, halfsize);
	return TRUE;
};

float(entity e) QP_PileStill =
{
	if (!e) return TRUE;
	return skel_ragupdate(e, "still", 0);
};

// Box3D sleeps the whole contact island, so wait while a live crash body could be in it.
void(entity e) QP_PileSleep =
{
	local float i;
	local entity part;
	if (e.qpa_napped || qp_pile_cansleep < 0 || qp_doll) return;
	if (QP_RemoteActive()) return; // separate: QC's || would call it for every napped scene
	e.qpa_napped = TRUE;
	for (i = 0; i < 3; i += 1)
	{
		part = (i == 0) ? e : ((i == 1) ? e.qpa_gun : e.qpa_axe);
		if (!part) continue;
		if (skel_ragupdate(part, "sleep", 0)) qp_pile_cansleep = 1;
		else if (qp_pile_cansleep <= 0)
		{
			qp_pile_cansleep = -1; // an older engine: "Unsupported command" once, then never asked
			e.qpa_napped = FALSE;
			return;
		}
	}
};

// The engine's per-step test misses touching ragdolls whose springs keep nudging each
// other; a scene whose hip, gun and axe stay within QP_RagPlace's 6 units for 1.5 s is still.
float(entity e, entity gun, entity axe) QP_PileCalm =
{
	local vector key;
	key = e.origin + (gun ? gun.origin : '0 0 0') * 0.5 + (axe ? axe.origin : '0 0 0') * 0.25;
	if (key != e.qpa_calmorg) { e.qpa_calmorg = key; e.qpa_calm = cltime; return FALSE; }
	return cltime - e.qpa_calm >= 1.5;
};

/*P2322 (Lex, 14 Dec: "if you crash and reset, sometimes the ragdoll will just be frozen in space ... in a standing
  crash pose"): a kept body that reads still, or was put to sleep, with nothing under its hip is not settled: its physics
  stopped (a reset handed it over before its solve moved it), and sleep would keep the statue for good. Push it once
  awake (an impulse wakes every body of the doll); one that still hangs there after a few pushes goes.*/
float(entity e) QP_PileFloating =
{
	local vector hip, r;
	local float s;
	e.qpa_floatchk = cltime + 0.5;
	hip = QP_Tag(e, e.qpa_tag ? e.qpa_tag : gettagindex(e, "Hip"));
	if (e.qpa_wakes && vlen(hip - e.qpa_wakeorg) > 8) e.qpa_wakes = 0;   // the last push moved it: its physics run
	s = max(e.scale, 0.5);
	r = [24, 24, 0] * s;          // a body draped over a ledge has the ledge within reach of its hip
	tracebox(hip, -r, r + '0 0 4', hip - [0, 0, 64 * s], MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction < 1) return FALSE;
	e.qpa_wakeorg = hip;
	return TRUE;
};

void(entity e) QP_PileWake =
{
	local float part;
	local entity p;
	e.qpa_wakes += 1;
	for (part = 0; part < 3; part += 1)
	{
		p = (part == 0) ? e : ((part == 1) ? e.qpa_gun : e.qpa_axe);
		if (p) skel_ragupdate(p, "impulse 0 0 -60", 0);
	}
	e.qpa_sleeping = e.qpa_napped = FALSE;
	e.qpa_quiet = 0;
	e.qpa_calm = cltime;
	e.qpa_born = cltime;
	e.qpa_keepz = e.origin_z;
	if (cvar("hud_joke_debug")) print(sprintf("quake pile: woke a body hanging in the air (%g)\n", e.qpa_wakes));
};

void(entity e, float sleeping) QP_DrawAftermath =
{
	if (!e) return;
	e.alpha = 1;
	if (Scene_InPVS(e, sleeping))
	{
		addentity(e);
		if (e.rm_parts) RM_QueueLinks(e);
		if (e.qp_hat) QP_DrawCrashHat(e);
	}
};

// P2279: a new crash wakes every body it touches, and a pile is one touching heap (16 scenes cost
// ~3 ms per 100 Hz step). Settled scenes older than the newest cl_ragdoll_pileup_live turn static.
void() QP_PileSolidify =
{
	local float i, live, oldest, part;
	local entity e, p;
	if (qp_pile_cansolid < 0) return;
	if (!cvar_type("r_ragdoll_rate")) { qp_pile_cansolid = -1; return; }
	while (TRUE)
	{
		live = 0;
		oldest = -1;
		for (i = 0; i < QP_PILE_MAX; i += 1)
		{
			e = qp_pile[i];
			if (!e || e.qpa_solid) continue;
			live += 1;
			if (!e.qpa_sleeping) continue;
			if (oldest < 0) oldest = i; // separate: QC's || would still read qp_pile[-1]
			else if (e.qpa_kept < qp_pile[oldest].qpa_kept) oldest = i;
		}
		if (oldest < 0 || live <= max(0, cvar("cl_ragdoll_pileup_live"))) return;
		e = qp_pile[oldest];
		e.qpa_solid = TRUE;
		for (part = 0; part < 3; part += 1)
		{
			p = (part == 0) ? e : ((part == 1) ? e.qpa_gun : e.qpa_axe);
			if (p)
			if (!skel_ragupdate(p, "freeze", 0))
			if (part == 0) { e.qpa_solid = FALSE; qp_pile_cansolid = -1; return; } // asked once
		}
		if (cvar("hud_joke_debug")) print("quake pile: older body set solid\n");
	}
};

// P2294 (Lex: "a ragdoll limit, like 5 models"): cl_ragdoll_max crash bodies at once, counting the pile,
// your crash body and other players' moving ones; the oldest kept body goes first, then the oldest moving
// scene (never your own crash body, whose camera is on it).
void() QP_EnforceLimit =
{
	local float lim, i, total, oldest, guard;
	lim = bound(1, floor(cvar("cl_ragdoll_max")), QP_PILE_MAX);
	for (guard = 0; guard < QP_PILE_MAX + QP_REMOTE_MAX; guard += 1)
	{
		total = qp_doll ? 1 : 0;
		for (i = 0; i < QP_PILE_MAX; i += 1)
			if (qp_pile[i]) total += 1;
		for (i = 0; i < QP_REMOTE_MAX; i += 1)
			if (qp_remote[i]) total += 1;
		if (total <= lim) return;
		oldest = -1;
		for (i = 0; i < QP_PILE_MAX; i += 1)
		{
			if (!qp_pile[i]) continue;
			if (oldest < 0) oldest = i; // separate: QC's || would still read qp_pile[-1]
			else if (qp_pile[i].qpa_kept < qp_pile[oldest].qpa_kept) oldest = i;
		}
		if (oldest >= 0)
		{
			QP_PileFree(oldest);
			continue;
		}
		for (i = 0; i < QP_REMOTE_MAX; i += 1)
		{
			if (!qp_remote[i]) continue;
			if (oldest < 0) oldest = i;
			else if (qp_remote[i].qr_born < qp_remote[oldest].qr_born) oldest = i;
		}
		if (oldest < 0) return;
		if (cvar("hud_joke_debug")) print("quake pile: ragdoll limit retired a body\n");
		QP_RemoteFree(oldest);
	}
};

void(float visible) QP_PileFrame =
{
	local float i, still, calm;
	local entity e, gun, axe;
	QP_EnforceLimit();              // P2294: also when the limit is lowered
	if (!cvar("cl_ragdoll_pileup"))
	{
		if (qp_pile_mode) QP_PileReset();
		return;
	}
	// Turning pileup on also keeps any timed splats that haven't expired.
	if (!qp_pile_mode && checkbuiltin(keepdecal))
	for (i = 0; i < QP_DECAL_MAX; i += 1)
	if (qp_decals[i]) keepdecal(qp_decals[i]);
	qp_pile_mode = TRUE;
	QP_PileSolidify();
	for (i = 0; i < QP_PILE_MAX; i += 1)
	{
		e = qp_pile[i];
		if (!e) continue;
		if (!qp_mi || !cvar("cl_ragdoll_enabled") || (e.qpa_peer && !cvar("cl_ragdoll_remote_crashes")))
		{ QP_PileFree(i); continue; }
		gun = e.qpa_gun;
		axe = e.qpa_axe;
		if (e.qpa_solid)
		{
			if (e.rm_wrecked) RM_SleepingFault(e);
			if (visible) { QP_DrawAftermath(e, TRUE); QP_DrawAftermath(gun, TRUE); QP_DrawAftermath(axe, TRUE); }
			continue;
		}
		// Keep the real bodies and joints. Box3D sleeps quiet islands and wakes
		// them on contact. QC skips pose derivation and caches PVS while quiet.
		still = (QP_PileStill(e) && QP_PileStill(gun) && QP_PileStill(axe));
		if (!still)
		{
			e.qpa_quiet = 0;
			if (e.qpa_sleeping)
			{
				e.qpa_sleeping = e.qpa_napped = FALSE;
				e.qpa_born = cltime;
				e.qpa_keepz = e.origin_z;
				if (cvar("hud_joke_debug")) print("quake pile: woke on contact\n");
			}
		}
		if (!e.qpa_sleeping)
		{
			if (!QP_RagPlace(e, e.qpa_pose, "Hip", 52) || !QP_RagPlace(gun, e.qpa_pose, "Gun", 36) ||
			    !QP_RagPlace(axe, e.qpa_pose, "Axe", 28)) { QP_PileFree(i); continue; }
			if (qp_ragman) RM_Reflex(e);
			calm = QP_PileCalm(e, gun, axe);
			if (still)
			{
				if (!e.qpa_quiet) e.qpa_quiet = cltime;
				else if (cltime - e.qpa_quiet >= 0.45)
				{
					e.qpa_sleeping = TRUE;
					if (cvar("hud_joke_debug")) print("quake pile: settled; colliders retained\n");
				}
			}
			else if (calm)
			{
				// Jitter counts as settled only once Box3D sleeps it; else "still" fails next frame.
				QP_PileSleep(e);
				if (e.qpa_napped)
				{
					e.qpa_sleeping = TRUE;
					if (cvar("hud_joke_debug")) print("quake pile: settled in place; physics asleep\n");
				}
			}
			// Retire bodies that never settle, and sooner (about 2 s) one falling into the void.
			if (!e.qpa_sleeping && !calm)
			if (cltime - e.qpa_born >= 5 || e.qpa_keepz - e.origin_z > 1536)
			{
				if (cvar("hud_joke_debug")) print(sprintf("quake pile: retired unsettled body (%.1fs, fell %.0f)\n",
				                                          cltime - e.qpa_born, e.qpa_keepz - e.origin_z));
				QP_PileFree(i);
				continue;
			}
		}
		if (e.qpa_sleeping)
		{
			QP_PileSleep(e);
			if (e.rm_wrecked) RM_SleepingFault(e);
		}
		if (cltime - e.qpa_kept >= 0.3 && cltime >= e.qpa_floatchk && (e.qpa_sleeping || still))
		if (QP_PileFloating(e))
		{
			QP_PileWake(e);
			if (e.qpa_wakes > 3)
			{
				if (cvar("hud_joke_debug")) print("quake pile: removed a body that would not fall\n");
				QP_PileFree(i);
				continue;
			}
		}
		if (visible)
		{
			QP_DrawAftermath(e, e.qpa_sleeping);
			QP_DrawAftermath(gun, e.qpa_sleeping);
			QP_DrawAftermath(axe, e.qpa_sleeping);
		}
	}
};

void() QP_ClearAftermath =
{
	RM_Clear();
	QP_CutCrash();
	QP_RemoteReset();
	QP_PileReset();
};

void() QP_PileStatus =
{
	local float i, frozen, moving, blood, cancheck, solid;
	frozen = moving = blood = solid = 0;
	cancheck = checkbuiltin(decal_alive);
	for (i = 0; i < QP_PILE_MAX; i += 1)
	if (qp_pile[i])
	{
		if (qp_pile[i].qpa_sleeping) frozen += 1;
		else moving += 1;
		if (qp_pile[i].qpa_solid) solid += 1;
	}
	for (i = 0; i < QP_DECAL_MAX; i += 1)
	if (qp_decals[i])
	{
		if (!cancheck) blood += 1;
		else if (decal_alive(qp_decals[i])) blood += 1;
		else qp_decals[i] = 0;
	}
	print(sprintf("quake pile: %g frozen, %g settling, %g live splats (mode %g), %g solid (live %g)\n",
	              frozen, moving, blood, cvar("cl_ragdoll_pileup"), solid, cvar("cl_ragdoll_pileup_live")));
};

// Lex 23 Dec (people bat the ragdolls on the floor): a shaft from grip along dir (len long) meets a crash scene's or a
// kept body's hip, chest or head on this screen: that part takes push, once a swing (id). Returns the point, or '0 0 0'.
// Frozen pile bodies (qpa_solid: static for good, P2279) do not move.
.float qpa_batid;
vector qp_bathit;
float qp_batslack;          // the view sweep's extra radius (QP_BatRagdolls)
float(entity e, string bone, string part, vector grip, vector dir, float len, float r, vector push, float w) QP_BatPart =
{
	local float tag, t;
	local vector at, d;
	tag = gettagindex(e, bone);
	if (!tag) return FALSE;
	at = QP_Tag(e, tag);
	d = at - grip;
	t = bound(0, d * dir, len);
	d -= dir * t;
	if (vlen(d) > r + qp_batslack + Stick_Reach(w, t + STICK_HAND, len + STICK_HAND)) return FALSE;
	if (!skel_ragupdate(e, sprintf("impulsebody %s %g %g %g", part, push_x, push_y, push_z), 0)) return FALSE;
	qp_bathit = grip + dir * t;
	return TRUE;
};
vector(vector grip, vector dir, float len, vector push, float w, float id) QP_BatShaft =
{
	local float i, n, hit;
	local entity e;
	local vector f, r, u;
	if (!cvar("cl_ragdoll_enabled") || !checkbuiltin(skel_ragupdate)) return '0 0 0';
	f = v_forward; r = v_right; u = v_up;
	qp_bathit = '0 0 0';
	for (i = 0; i < QP_REMOTE_MAX + QP_PILE_MAX; i += 1)
	{
		e = (i < QP_REMOTE_MAX) ? qp_remote[i] : qp_pile[i - QP_REMOTE_MAX];
		if (!e || e.qpa_batid == id || e.qpa_solid || !e.skeletonindex) continue;
		if (e.qr_born > id - 0.02) continue;     // the body this swing knocked out: the server's launch moves it
		if (vlen(e.origin - grip) > len + 96) continue;
		n = qp_ragman;
		hit = QP_BatPart(e, "Hip", n ? "seat" : "pelvis", grip, dir, len, 11, push, w);     // no short circuit in QC
		if (!hit) hit = QP_BatPart(e, n ? "Spine1" : "Spine2", "chest", grip, dir, len, 11, push, w);
		if (!hit) hit = QP_BatPart(e, n ? "Neck" : "Head", n ? "helmet" : "head", grip, dir, len, 8, push, w);
		if (hit)
		{
			e.qpa_batid = id;
			e.qpa_sleeping = e.qpa_napped = FALSE;
			e.qpa_quiet = 0;
			e.qpa_calm = cltime;
			if (cvar("developer") >= 2) print(sprintf("stick: batted a ragdoll at %v push %v\n", qp_bathit, push));
			break;
		}
	}
	v_forward = f; v_right = r; v_up = u;
	return qp_bathit;
};

// The shaft itself, or (a standing player's bat ends ~18 units over a body on the floor, however far down they look) what
// the view sweeps: from the eye at the view's pitch, the way the shaft points, as far as the bat and an arm reach.
vector(vector grip, vector dir, float len, vector push, float w, float id, vector eye, float pitch) QP_BatRagdolls =
{
	local vector at, f, r, u, d;
	at = QP_BatShaft(grip, dir, len, push, w, id);
	if (at != '0 0 0' || pitch < 12) return at;
	f = v_forward; r = v_right; u = v_up;
	makevectors([min(pitch, 85), vectoyaw([dir_x, dir_y, 0]), 0]);
	d = v_forward;
	v_forward = f; v_right = r; v_up = u;
	len = Stick_Length(w) + 26;
	traceline(eye, eye + d * len, MOVE_NOMONSTERS, world);
	qp_batslack = 6;
	at = QP_BatShaft(eye, d, len * trace_fraction, push, w, id);
	qp_batslack = 0;
	return at;
};
