// Included by sv_player. A button starts ONE animation, not a shot down
// the crosshair. StartFrame samples the same moving wrist and shaft as RM_Grip.
.float stick_start, stick_alt, stick_sample, stick_portal, stick_lastportal;
.vector stick_prev, stick_look;

float(entity p) Stick_Allowed =
{
	if (btl_on) return p.weapon == FS_WEAPON_BAT && Battle_Alive(p);    // P2467: the mode hands out the bat
	return SV_StickOwned(p, p.weapon);
};

float(entity p) Stick_Playing =
{
	return p.run_inserver && !strcmp(p.classname, "player") && p.movetype == MOVETYPE_WALK &&
	       !p.run_pmhold && !p.tq_hold && !p.run_tas_paused && p.run_t_state != TS_RUNNING;
};

// Only a recent server hit can open a camera. If its client disappears
// without dismissing, stop hiding the player. Bots keep the short scene.
// No movement hold: this only controls stick targeting and presentation.
void(entity p, float active) Stick_View =
{
	if (active)
	{
		if (p.stick_view) { p.stick_view = time + 15; return; }
		if (!p.stick_canview || time >= p.stick_hitnext || !Stick_Playing(p)) return;
		p.stick_canview = FALSE;
		p.stick_view = time + 15;
	}
	else
	{
		if (!p.stick_view) return;
		p.stick_view = 0;
	}
	forceinfokey(p, "*batcam", active ? "1" : "");
	if (cvar("developer") >= 2) print(sprintf("stick: camera %g slot %g\n", active, num_for_edict(p)));
};

// One spatial cue per action. No dependency on the observer seeing the hand,
// having a rig, or owning a Source installation. Old clients don't read this.
// P2488: clients with _bat2 get STICK_EV_HIT, which adds the weapon and how far
// out the hit landed (stick_cue_along1 = distance + 1, set by the caller; 0 unknown).
float stick_cue_along1;
void(entity p, entity target, vector pos) Stick_Cue =
{
	local entity to, oldmsg;
	local vector d;
	local float i, rich;
	oldmsg = msg_entity;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		to = edict_num(i);
		if (clienttype(to) != CLIENTTYPE_REAL || to.run_t_state == TS_RUNNING) continue;
		d = to.origin - pos;
		if (d * d > 1200 * 1200) continue;
		rich = !strcmp(infokey(to, "_bat2"), "1");
		if (!rich) if (strcmp(infokey(to, "_bat"), "1")) continue;
		if (to != p && to != target) if (!checkpvs(to.origin + to.view_ofs, target ? target : p)) continue;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, rich ? STICK_EV_HIT : STICK_EV_SOUND);
		WriteByte(MSG_MULTICAST, num_for_edict(p));
		WriteByte(MSG_MULTICAST, num_for_edict(target));
		WriteFloat(MSG_MULTICAST, pos_x); WriteFloat(MSG_MULTICAST, pos_y); WriteFloat(MSG_MULTICAST, pos_z);
		if (rich)
		{
			WriteByte(MSG_MULTICAST, (btl_on && p.btl_team) ? FS_WEAPON_BAT : p.weapon);    // a side holds the bat (balls, knockouts)
			WriteByte(MSG_MULTICAST, stick_cue_along1 > 0 ? bound(0, rint(stick_cue_along1 - 1), 254) : 255);
		}
		msg_entity = to;
		multicast(pos, 9); // MULTICAST_ONE_NOSPECS, as for the crash
	}
	msg_entity = oldmsg;
	stick_cue_along1 = 0;
};

// Closest points between a finite, unit-direction shaft and a vertical
// capsule. Clamp to the axis first, then project back to the shaft segment.
// Return distance along the shaft, or a sentinel beyond even the lance.
#define STICK_MISS 999
float(vector start, vector dir, float len, vector base, float height, float radius, float w) Stick_Capsule =
{
	local float t, reach;
	local vector d;
	d = base - start;
	t = bound(0, (d_x * dir_x + d_y * dir_y) / (1 - dir_z * dir_z), len);
	d_z += bound(0, t * dir_z - d_z, height);
	t = bound(0, d * dir, len);
	d -= dir * t;
	reach = 1.65;
	if (w == FS_WEAPON_BAT) reach += 1.73 * bound(0, (t - 14) / 22, 1);
	else if (w == FS_WEAPON_ADMINSTICK) reach = 3.4 - 1.75 * (t / len);
	if (d * d > (radius + reach) * (radius + reach)) return STICK_MISS;
	return t;
};

// Broad phase against the current movement hull, NOT a hit on its corners.
// The dedicated server has no client IK. Use helmet, chest/hips, both arms
// and both legs sized from the robot rig, turning and ducking with the player.
float(entity target, vector origin, vector grip, vector dir, float len, float w) Stick_Body =
{
	local vector delta, extent, mid, side, axis;
	local float h, z, s, hit, i, low;
	extent = (target.maxs - target.mins) * 0.5;
	mid = origin + (target.maxs + target.mins) * 0.5;
	delta = mid - grip;
	if (delta * delta > (len + 46) * (len + 46)) return STICK_MISS;
	// Segment/box separating axes, expanded by the largest barrel radius.
	extent += '3.5 3.5 3.5';
	delta -= dir * (len * 0.5);
	if (fabs(delta_x) > extent_x + fabs(dir_x) * len * 0.5 ||
	    fabs(delta_y) > extent_y + fabs(dir_y) * len * 0.5 ||
	    fabs(delta_z) > extent_z + fabs(dir_z) * len * 0.5) return STICK_MISS;
	axis = crossproduct(delta, dir);
	if (fabs(axis_z) > extent_x * fabs(dir_y) + extent_y * fabs(dir_x) ||
	    fabs(axis_x) > extent_y * fabs(dir_z) + extent_z * fabs(dir_y) ||
	    fabs(axis_y) > extent_z * fabs(dir_x) + extent_x * fabs(dir_z)) return STICK_MISS;
	h = target.maxs_z - target.mins_z;
	s = min(1.16, h / 62);
	z = origin_z + target.maxs_z;
	low = origin_z + target.mins_z;
	mid_z = z - 6;
	hit = Stick_Capsule(grip, dir, len, mid, 0, 6.5, w);
	mid_z = z - 31 * s;
	hit = min(hit, Stick_Capsule(grip, dir, len, mid, 15 * s, 8.5, w));
	makevectors([0, target.v_angle_y, 0]);
	side = v_right;
	for (i = -1; i <= 1; i += 2)
	{
		mid_z = z - 33 * s;
		hit = min(hit, Stick_Capsule(grip, dir, len, mid + side * (11 * i), 18 * s, 3.5, w));
		mid_z = low + 4;
		hit = min(hit, Stick_Capsule(grip, dir, len, mid + side * (5 * i), 24 * s, 4, w));
	}
	return hit;
};

float(entity p, vector a, vector b) Stick_Clear =
{
	// World, grates and solid props, ignoring the movement hulls tested above.
	tracebox(a, '-1 -1 -1', '1 1 1', b, MOVE_NOMONSTERS | 512 /* MOVE_HITPROPS */, p);
	return !trace_startsolid && !trace_allsolid && trace_fraction == 1;
};

// One short list per step; do not visit the entire lobby at every angle.
// Interpolate the target too, but never invent a path across a warp or respawn.
.vector stick_lastpos;
float stick_active_until;
entity stick_target[QP_NET_SLOTS];
vector stick_motion[QP_NET_SLOTS];
float stick_count;
float(entity p, vector chest, float dt) Stick_Nearby =
{
	local float i, travel, dist, interval;
	local entity e;
	local vector d, motion;
	stick_count = travel = 0;
	// Pad for one torso height and the two bounded per-frame movements.
	dist = Stick_Length(p.weapon) + 64 + 2 * 64;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		e = edict_num(i);
		if (!e.run_inserver || e == p || e.stick_view || time < e.stick_hitnext) continue;
		d = e.origin - chest;
		if (d * d > dist * dist) continue;
		if (btl_on) { if (!Battle_Hittable(p, e)) continue; }  // P2467: the other side, dizzy ones too
		else if (!Stick_Playing(e)) continue;
		interval = time - e.stick_lasttime;
		motion = e.origin - e.stick_lastpos;
		if (interval <= 0 || interval > 0.15 || motion * motion > 64 * 64 || e.stick_lastportal != e.run_portalx)
			motion = '0 0 0';
		else motion *= min(1, dt / interval);
		travel = max(travel, vlen(motion));
		stick_target[stick_count] = e;
		stick_motion[stick_count] = motion;
		stick_count += 1;
	}
	return travel;
};

float() HB_Any;                    // P2495, below
void(entity p, vector grip, vector tip, float hit, vector at) HB_Sweep;
void(entity p, vector chest, vector look, float age, float f) Stick_Sample =
{
	local vector grip, dir, tangent, point, push, angle, body;
	local float len, i, best, hit, speed;
	local entity target, victim;
	angle = Stick_Frame(p.weapon, age, p.stick_alt, look_x, grip, body);
	makevectors([0, look_y, 0]);
	grip = chest + v_forward * grip_x - v_right * grip_y + v_up * grip_z;
	makevectors([angle_x, look_y + angle_y, 0]);
	dir = v_forward;
	tangent = p.stick_alt ? v_right : -v_right;
	len = Stick_Length(p.weapon) - STICK_HAND;
	best = STICK_MISS;
	victim = world;
	for (i = 0; i < stick_count; i += 1)
	{
		target = stick_target[i];
		point = target.origin - stick_motion[i] * (1 - f);
		hit = Stick_Body(target, point, grip, dir, len, p.weapon);
		if (hit >= best) continue;
		if (!Stick_Clear(p, chest, grip)) return;
		if (!Stick_Clear(p, grip, grip + dir * hit)) continue;
		best = hit;
		victim = target;
	}
	if (!victim) return;
	p.stick_drive = 0;
	p.vbsp_weaponmode = TRUE;
	victim.stick_hitnext = time + 2;
	victim.stick_canview = TRUE;
	point = grip + dir * best;
	if (HB_Any()) HB_Sweep(p, grip, grip + dir * len, TRUE, point);     // P2495
	// The tangent, not the attacker-to-target vector, determines the launch.
	// A little follow-through and loft. Only the ragdoll gets this impulse.
	// P2464: the farther out along the shaft, the faster that point moves, so
	// longer sticks kick harder: ~440 at the bat's tip, ~570 at the long
	// stick's, ~730 at the lance's, ~220 at the hands.
	speed = 58 * sqrt(best + STICK_HAND);
	push = normalize(tangent + [dir_x, dir_y, 0] * 0.32) * speed + [0, 0, speed * 0.59];
	stick_cue_along1 = best + 1;     // Battle_StickHit's knockout cue reads it too
	if (Battle_StickHit(p, victim, point, push, speed)) return;    // P2467: a knockout
	Stick_Cue(p, victim, point);
	Pose_SendCrash(victim, victim.origin + [0, 0, victim.mins_z], '0 0 0', push, speed, TRUE);
	if (cvar("developer") >= 2) print(sprintf("stick: hit %g -> %g at %.3f yaw %.1f distance %.1f speed %.0f push %v\n",
		num_for_edict(p), num_for_edict(victim), age, angle_y, best, speed, push));
};

vector(entity p) Stick_Chest = { return p.origin + [0, 0, p.maxs_z - 17]; };

// P2495 hitboxes: the server's own sweep, for players who asked (userinfo _hitboxes 1, cl_hitbox.qc).
float hb_any, hb_anyat;
.float hb_wants;
float() HB_Any =
{
	local float i;
	local entity p;
	if (time < hb_anyat) return hb_any;     // userinfo read once a second
	hb_anyat = time + 1;
	hb_any = FALSE;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (!p) continue;               // past the last entity on a small local game
		p.hb_wants = FALSE;
		if (clienttype(p) == CLIENTTYPE_REAL) p.hb_wants = !strcmp(infokey(p, "_hitboxes"), "1");
		if (p.hb_wants) hb_any = TRUE;
	}
	return hb_any;
};
float(entity to) HB_Wants = { HB_Any(); return to.hb_wants; };

// To the askers within 1500 (and the swinger): the shaft as swept, and a hit's point.
void(entity p, vector grip, vector tip, float hit, vector at) HB_Sweep =
{
	local entity to, oldmsg;
	local float i;
	local vector d;
	oldmsg = msg_entity;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		to = edict_num(i);
		if (!HB_Wants(to)) continue;
		d = to.origin - grip;
		if (to != p) if (d * d > 1500 * 1500) continue;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, HB_EV_SWEEP);
		WriteByte(MSG_MULTICAST, num_for_edict(p));
		WriteByte(MSG_MULTICAST, p.weapon);
		WriteByte(MSG_MULTICAST, hit);
		WriteFloat(MSG_MULTICAST, grip_x); WriteFloat(MSG_MULTICAST, grip_y); WriteFloat(MSG_MULTICAST, grip_z);
		WriteFloat(MSG_MULTICAST, tip_x); WriteFloat(MSG_MULTICAST, tip_y); WriteFloat(MSG_MULTICAST, tip_z);
		WriteFloat(MSG_MULTICAST, at_x); WriteFloat(MSG_MULTICAST, at_y); WriteFloat(MSG_MULTICAST, at_z);
		msg_entity = to;
		multicast(grip, 9);     // MULTICAST_ONE_NOSPECS
	}
	msg_entity = oldmsg;
};

// The shaft at a swing's age, worked out as Stick_Sample does.
void(entity p, vector chest, vector look, float age) HB_SweepAt =
{
	local vector grip, angle, body;
	angle = Stick_Frame(p.weapon, age, p.stick_alt, look_x, grip, body);
	makevectors([0, look_y, 0]);
	grip = chest + v_forward * grip_x - v_right * grip_y + v_up * grip_z;
	makevectors([angle_x, look_y + angle_y, 0]);
	HB_Sweep(p, grip, grip + v_forward * (Stick_Length(p.weapon) - STICK_HAND), FALSE, grip);
};

// Resample the drive in order, even if the server ran several ticks between
// packets. About 3 units per tip step; never sweep across a teleport or hitch.
void(entity p) Stick_Step =
{
	local vector chest, look, delta, turn;
	local float age, end, start, steps, i, t, f, len, travel;
	age = time - p.stick_start;
	if (age <= p.stick_sample) return;
	chest = Stick_Chest(p);
	look = [Stick_Pitch(p.v_angle_x), p.v_angle_y, 0];
	delta = chest - p.stick_prev;
	turn = look - p.stick_look;
	turn_y -= 360 * floor((turn_y + 180) / 360);
	if (p.run_portalx != p.stick_portal || age > STICK_SWING || age - p.stick_sample > 0.15 ||
	    delta * delta > 64 * 64 || fabs(turn_y) > 90)
	{
		p.stick_drive = 0;
		return;
	}
	if (age >= STICK_WINDUP)
	{
		start = max(p.stick_sample, STICK_WINDUP);
		end = min(age, STICK_WINDUP + STICK_DRIVE);
		len = Stick_Length(p.weapon) - STICK_HAND;
		travel = Stick_Nearby(p, chest, age - p.stick_sample);
		// The grip stays within STICK_HAND of its arc centre; STICK_RATE
		// bounds the shaft's turn in the window (tools/stick_curve.py).
		travel += vlen(delta) + (vlen(turn) + (end - start) * STICK_RATE) * 0.017454 * (len + STICK_HAND);
		steps = stick_count ? bound(1, ceil(travel / 3), 128) : -1;
		for (i = (p.stick_sample < STICK_WINDUP ? 0 : 1); i <= steps && p.stick_drive; i += 1)
		{
			t = start + (end - start) * (i / steps);
			f = (t - p.stick_sample) / (age - p.stick_sample);
			Stick_Sample(p, p.stick_prev + delta * f, p.stick_look + turn * f, t, f);
		}
		if (p.stick_drive) if (HB_Any())
		{	// P2495: every frame of the contact phase, targets near or not, where the last sample was (a hit sent its own)
			f = (end - p.stick_sample) / (age - p.stick_sample);
			HB_SweepAt(p, p.stick_prev + delta * f, p.stick_look + turn * f, end);
		}
		if (age >= STICK_WINDUP + STICK_DRIVE) p.stick_drive = 0;
	}
	p.stick_sample = age;
	p.stick_prev = chest;
	p.stick_look = look;
};

void() Stick_Advance =
{
	local entity p;
	local float i;
	local int mask;
	local vector f, r, u;
	if (time > stick_active_until) return;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (!p.stick_drive) continue;
		if (p.stick_view || p.weapon != p.stick_drive || !Stick_Playing(p))
		{
			p.stick_drive = 0;
			continue;
		}
		if (!Stick_Allowed(p))
		{
			p.stick_drive = 0;
			continue;
		}
		f = v_forward; r = v_right; u = v_up;
		mask = p.hitcontentsmaski;
		p.hitcontentsmaski = CONTENTBITS_POINTSOLID | CONTENTBIT_MONSTERCLIP;
		Stick_Step(p);
		p.hitcontentsmaski = mask;
		v_forward = f; v_right = r; v_up = u;
	}
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (!p.run_inserver) continue;
		if (!Stick_Playing(p)) { p.stick_lasttime = 0; continue; }
		p.stick_lastpos = p.origin;
		p.stick_lasttime = time;
		p.stick_lastportal = p.run_portalx;
	}
};

void(entity p) SV_StickFrame =
{
	if (!Stick_Allowed(p))
	{
		p.stick_drive = p.weapon = p.weaponframe = p.vbsp_weaponmode = 0;
		return;
	}
	if (Battle_StickFrame(p)) return;   // P2467: right click tosses a ball
	if (time < p.vbsp_nextshot || (!p.button0 && !p.button3)) return;
	if (p.stick_view || !Stick_Playing(p)) return;
	p.vbsp_nextshot = time + STICK_SWING;
	p.vbsp_weaponmode = FALSE;
	p.vbsp_shots += 1;
	stick_active_until = time + STICK_SWING;
	p.stick_drive = p.weapon;
	p.stick_alt = p.button3;
	if (btl_on) Battle_Swung(p);       // P2467: a swing at a tossed ball
	p.stick_start = time;
	p.stick_portal = p.run_portalx;
	p.stick_sample = 0;
	p.stick_prev = Stick_Chest(p);
	p.stick_look = [Stick_Pitch(p.v_angle_x), p.v_angle_y, 0];
	SV_WeaponEvent(p, p.stick_alt ? FS_WEV_ALT : FS_WEV_FIRE);
	Stick_Cue(p, world, p.stick_prev);
};
