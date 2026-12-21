// Included by sv_player. A button starts ONE animation, not a shot down
// the crosshair. StartFrame samples the same moving wrist and shaft as RM_Grip.
.float stick_start, stick_alt, stick_sample, stick_portal, stick_lastportal;
.vector stick_prev, stick_look;
.float stick_warps;                 // P2501: btl_warps at the swing's start (a teleport ends it)
.float stick_vtime;                 // P2501: input_servertime then: the newest snapshot the swinger had (sv_user.c laggedtime)
.float stick_dlag, stick_dcal;      // P2501: its screen's delay behind that snapshot, measured from its reports; the swing measured
.float stick_ltick;                 // P2501: run_movetick at the last sample

float(entity p) Stick_Allowed =
{
	if (btl_on) return p.weapon == (p.btl_stick ? FS_WEAPON_STICK : FS_WEAPON_BAT) && Battle_Alive(p);    // P2467: the mode hands out the bat (P2538: or the stick)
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
			WriteByte(MSG_MULTICAST, (btl_on && p.btl_team && !p.btl_stick) ? FS_WEAPON_BAT : p.weapon);    // a side holds the bat (balls, knockouts) or the stick (P2538)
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

// Broad phase against the movement hull, NOT a hit on its corners.
// The dedicated server has no client IK. Use helmet, chest/hips, both arms
// and both legs sized from the robot rig, turning and ducking with the player.
// P2501: the pose is passed in (a rewound one from Stick_HistAt). The helmet sits on the drawn one
// (Ragdoll Man's 54..68.7 above the soles; it was 5 units low and its top unhittable).
// P2512 (Lex): the parts sized to the drawn robot (its shoulder pads and arms stood outside them), a seated
// set for a dizzy body on the floor, and a detection box past the movement hull. cl_hitbox.qc HB_Player draws
// the same pieces: change both.
float(vector origin, float yaw, vector mins, vector maxs, vector grip, vector dir, float len, float w, float seat) Stick_BodyAt =
{
	local vector delta, extent, mid, side, axis;
	local float h, z, s, hit, i, low;
	extent = (maxs - mins) * 0.5;
	mid = origin + (maxs + mins) * 0.5;
	delta = mid - grip;
	if (delta * delta > (len + 52) * (len + 52)) return STICK_MISS;
	// Segment/box separating axes, expanded past the widest part (the shoulders) and the helmet past the hull top.
	extent += '8 8 10';
	delta -= dir * (len * 0.5);
	if (fabs(delta_x) > extent_x + fabs(dir_x) * len * 0.5 ||
	    fabs(delta_y) > extent_y + fabs(dir_y) * len * 0.5 ||
	    fabs(delta_z) > extent_z + fabs(dir_z) * len * 0.5) return STICK_MISS;
	axis = crossproduct(delta, dir);
	if (fabs(axis_z) > extent_x * fabs(dir_y) + extent_y * fabs(dir_x) ||
	    fabs(axis_x) > extent_y * fabs(dir_z) + extent_z * fabs(dir_y) ||
	    fabs(axis_y) > extent_z * fabs(dir_x) + extent_x * fabs(dir_z)) return STICK_MISS;
	h = maxs_z - mins_z;
	s = min(1.16, h / 62);
	z = origin_z + maxs_z;
	low = origin_z + mins_z;
	makevectors([0, yaw, 0]);
	side = v_right;
	if (seat)
	{	// sat cross-legged (cl_battle.qc Battle_SitBlend): head, trunk, shoulders and arms, knees
		mid_z = low + 44;
		hit = Stick_Capsule(grip, dir, len, mid, 0, 9, w);
		mid_z = low + 10;
		hit = min(hit, Stick_Capsule(grip, dir, len, mid, 22, 10, w));
		for (i = -1; i <= 1; i += 2)
		{
			mid_z = low + 16;
			hit = min(hit, Stick_Capsule(grip, dir, len, mid + side * (13 * i), 16, 5, w));
			mid_z = low + 2;
			hit = min(hit, Stick_Capsule(grip, dir, len, mid + side * (9 * i) + v_forward * 4, 8, 7, w));
		}
		return hit;
	}
	mid_z = z - s;
	hit = Stick_Capsule(grip, dir, len, mid, 0, 7, w);
	mid_z = z - 31 * s;
	hit = min(hit, Stick_Capsule(grip, dir, len, mid, 15 * s, 10, w));
	for (i = -1; i <= 1; i += 2)
	{
		mid_z = z - 33 * s;
		hit = min(hit, Stick_Capsule(grip, dir, len, mid + side * (12.5 * i), 18 * s, 5, w));
		mid_z = low + 4;
		hit = min(hit, Stick_Capsule(grip, dir, len, mid + side * (5 * i), 24 * s, 5, w));
	}
	return hit;
};
// P2512: a dizzy body sits once it is on the floor with time left (cl_battle.qc Battle_SitBlend's want). Held, it
// stops Stick_HistAt's rewinds (stick_holds), so its pose now is the one a swing meets.
float(entity t) Stick_Seated = { return (btl_on && t.btl_dizzy > time + 0.15 && (t.flags & FL_ONGROUND)); };
float(entity target, vector origin, vector grip, vector dir, float len, float w) Stick_Body =
{
	return Stick_BodyAt(origin, target.v_angle_y, target.mins, target.maxs, grip, dir, len, w, Stick_Seated(target));
};

// P2501 lag compensation. Each player's last STICK_HIST movement ticks (the pose stream's clock, sv_pose.qc),
// so a swing tests a target where the swinger's screen drew it: at the tick its client reported (CSEv_sview_s)
// or, without a report in time, Stick_ViewAge + its drawing delay behind. Ticks are stored +1 (0 empty).
#define STICK_HIST 96              // 1.44 s at pm_ticrate 0.015; a rewind past it tests the current pose
#define STICK_REWIND_MAX 1.0        // Source's sv_maxunlag
#define STICK_VIEWS 8             // cl_weapon.qc WP_SwingReport's nearest
float stick_ht[QP_NET_SLOTS * STICK_HIST], stick_hw[QP_NET_SLOTS * STICK_HIST];   // tick + 1; Stick_HistKey
vector stick_ho[QP_NET_SLOTS * STICK_HIST], stick_hb[QP_NET_SLOTS * STICK_HIST];   // origin; [yaw, mins_z, maxs_z]
float stick_vs[QP_NET_SLOTS * STICK_VIEWS], stick_vt[QP_NET_SLOTS * STICK_VIEWS];  // a swinger's report: slot, tick mod 65536
.float stick_vn, stick_vat;         // its length and arrival time
.float stick_rtick, stick_rtime;    // the last tick recorded and when
.float stick_vmax;                  // the newest snapshot the client has acked (a false old ack cannot age its view)
.float stick_holds;                 // packets recorded while held (dizzy, frozen): QC moved it, its ticks stood still
vector stick_rorg;
float stick_ryaw, stick_rlow, stick_rtop, stick_tr;

// Changes at every warp, portal crossing and held packet: a rewind never reaches back past one.
float(entity e) Stick_HistKey = { return e.btl_warps + e.run_portalx + e.stick_holds; };

// SV_PlayerPostThinkBody, once a packet: a packet can carry several ticks, so the ones between are filled in.
void(entity e) Stick_Record =
{
	local float k, b, t, n, w;
	local vector o0;
	b = num_for_edict(e) - 1;
	if (b < 0 || b >= QP_NET_SLOTS || !(e.run_movetick >= 0 && e.run_movetick < 16000000) || e.stick_rtick < 0) return;
	n = e.run_movetick - e.stick_rtick;
	// input_servertime is the last command run's, maybe another client's when every command of this packet was dropped
	if (n) if (clienttype(e) == CLIENTTYPE_REAL) if (input_servertime > e.stick_vmax || e.stick_vmax > time) e.stick_vmax = input_servertime;
	if (e.run_pmhold) e.stick_holds = (e.stick_holds + 1) % 65536;
	b *= STICK_HIST;
	w = Stick_HistKey(e);
	k = b + (e.stick_rtick % STICK_HIST);
	if (n > 1) if (n <= 32) if (stick_ht[k] == e.stick_rtick + 1) if (stick_hw[k] == w)
	{
		o0 = stick_ho[k];
		for (t = 1; t < n; t += 1)
		{
			k = b + ((e.stick_rtick + t) % STICK_HIST);
			stick_ht[k] = e.stick_rtick + t + 1;
			stick_hw[k] = w;
			stick_ho[k] = o0 + (e.origin - o0) * (t / n);
			stick_hb[k] = [e.v_angle_y, e.mins_z, e.maxs_z];
		}
	}
	k = b + (e.run_movetick % STICK_HIST);
	stick_ht[k] = e.run_movetick + 1;
	stick_hw[k] = w;
	stick_ho[k] = e.origin;
	stick_hb[k] = [e.v_angle_y, e.mins_z, e.maxs_z];
	e.stick_rtick = e.run_movetick;
	e.stick_rtime = time;
};

// The pose at a (fractional) tick into stick_r*; FALSE (test the current pose) when it is not recorded, is from
// before a warp, portal crossing or hold (Source stops at a teleport), or the target is held now.
float(entity e, float tick) Stick_HistAt =
{
	local float b, t0, k0, k1, f;
	local vector h0;
	b = num_for_edict(e) - 1;
	if (b < 0 || b >= QP_NET_SLOTS || e.run_pmhold || time - e.stick_rtime > 0.25) return FALSE;
	tick = min(tick, e.run_movetick);
	if (!(tick >= 0 && tick < 16000000)) return FALSE;
	t0 = floor(tick);
	k0 = b * STICK_HIST + (t0 % STICK_HIST);
	if (stick_ht[k0] != t0 + 1) return FALSE;
	if (stick_hw[k0] != Stick_HistKey(e)) return FALSE;
	h0 = stick_hb[k0];
	stick_rorg = stick_ho[k0];
	stick_ryaw = h0_x; stick_rlow = h0_y; stick_rtop = h0_z;
	f = tick - t0;
	k1 = b * STICK_HIST + ((t0 + 1) % STICK_HIST);
	if (f > 0) if (stick_ht[k1] == t0 + 2) if (stick_hw[k1] == stick_hw[k0]) stick_rorg += (stick_ho[k1] - stick_rorg) * f;
	return TRUE;
};

// The client's report, sent with the click that starts the swing (cl_weapon.qc WP_SwingInputFrame):
// "slot tick ..." for the players near the swinger, the tick being the one its screen drew.
void(string s) CSEv_sview_s =
{
	local float n, i, slot, tick, k;
	n = min(STICK_VIEWS, floor(tokenize(s) / 2));
	k = (num_for_edict(self) - 1) * STICK_VIEWS;
	if (k < 0 || k >= QP_NET_SLOTS * STICK_VIEWS) return;
	self.stick_vn = 0;
	for (i = 0; i < n; i += 1)
	{
		slot = stof(argv(i * 2)); tick = stof(argv(i * 2 + 1));
		if (slot < 1 || slot > QP_NET_SLOTS || slot != floor(slot) || !(tick >= 0 && tick < 65536)) continue;
		stick_vs[k + self.stick_vn] = slot;
		stick_vt[k + self.stick_vn] = tick;
		self.stick_vn += 1;
	}
	self.stick_vat = time;
};

// How old, at the swing's start, the newest snapshot on the swinger's screen was; the ping if that is unknown.
// A report puts the screen 0.07-0.22 s behind the snapshot on a 25 fps client (20 Dec arm): Body_Delay
// (0.05-0.065) and the client's frame. Each client's own is learned from its reports; this until then.
#define STICK_DRAWN 0.1
#define STICK_SLACK 0.3            // the most a report may put the screen behind its newest snapshot
float(entity p) Stick_ViewAge =
{
	local float view;
	view = p.stick_start - p.stick_vtime;
	if (p.stick_vtime > 0) if (view >= 0) if (view <= STICK_REWIND_MAX) return view;
	return min(STICK_REWIND_MAX, stof(infokey(p, "ping")) * 0.001);
};

// The target tick the swinger saw at swing age 0; a sample at age t tests base + t / pm_ticrate (stick_tr).
float(entity p, entity e, float age) Stick_ViewBase =
{
	local float k, i, cur, d, off, view, stale;
	cur = e.run_movetick;
	if (clienttype(p) != CLIENTTYPE_REAL) return cur - age / stick_tr;
	view = Stick_ViewAge(p);
	stale = max(0, time - e.stick_rtime);     // cur is as of its last packet: a late or bursty target's ticks lag time
	if (p.stick_vat >= p.stick_start - 0.3) if (p.stick_vat <= p.stick_start + STICK_WINDUP)
	{
		k = (num_for_edict(p) - 1) * STICK_VIEWS;
		for (i = 0; i < p.stick_vn; i += 1)
			if (stick_vs[k + i] == num_for_edict(e))
			{
				d = ((cur - stick_vt[k + i]) % 65536 + 65536) % 65536;
				if (d >= 32768) d -= 65536;     // ahead of the server's tick: a stalled target, extrapolated
				off = d * stick_tr - max(0, age - stale);     // behind the target's tick at the swing's start
				// Not more than STICK_SLACK behind its newest snapshot, or it is not this swing's (queued behind
				// another reliable message, so an earlier swing's; a hostile one): the estimate below. Newer than
				// that snapshot only for a stalled target (its body extrapolated): take it, learn nothing.
				if (off > min(STICK_REWIND_MAX, view + STICK_SLACK)) break;
				if (off < view - 0.04) { if (stale > 0.05) return cur - max(d, 0); break; }
				if (p.stick_dcal != p.stick_start)
				{	// once a swing: for the next one whose report comes late
					if (p.stick_dcal) p.stick_dlag += (bound(0, off - view, STICK_SLACK) - p.stick_dlag) * 0.3;
					else p.stick_dlag = bound(0, off - view, STICK_SLACK);
					p.stick_dcal = p.stick_start;
				}
				return cur - d;
			}
	}
	// No usable report (a client from before P2501, or the report late): the tick it drew, in server time.
	return cur - max(0, age + min(STICK_REWIND_MAX, view + (p.stick_dcal ? p.stick_dlag : STICK_DRAWN)) - stale) / stick_tr;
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
float stick_tbase[QP_NET_SLOTS];    // P2501: Stick_ViewBase, STICK_NOBASE to test the current pose
#define STICK_NOBASE -1000000
float stick_count;
float(entity p, vector chest, float dt) Stick_Nearby =
{
	local float i, travel, dist, interval, base, age;
	local entity e;
	local vector d, motion, at;
	stick_count = travel = 0;
	age = time - p.stick_start;
	// Pad for one torso height and the two bounded per-frame movements.
	dist = Stick_Length(p.weapon) + 64 + 2 * 64;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		e = edict_num(i);
		if (!e.run_inserver || e == p || e.stick_view || time < e.stick_hitnext) continue;
		if (btl_on) { if (!Battle_Hittable(p, e)) continue; }  // P2467: the other side, dizzy ones too
		else if (!Stick_Playing(e)) continue;
		base = Stick_ViewBase(p, e, age);
		at = e.origin;
		if (Stick_HistAt(e, base + age / stick_tr)) at = stick_rorg;
		else base = STICK_NOBASE;
		d = at - chest;
		if (d * d > dist * dist) continue;
		interval = time - e.stick_lasttime;
		motion = e.origin - e.stick_lastpos;
		if (interval <= 0 || interval > 0.15 || motion * motion > 64 * 64 || e.stick_lastportal != e.run_portalx)
			motion = '0 0 0';
		else motion *= min(1, dt / interval);
		travel = max(travel, vlen(motion));
		if (cvar("developer") >= 2) if (p.stick_sample < STICK_WINDUP)
			print(sprintf("stick: %g sees %g %.0f ms back (%s, view %.0f, delay %.0f), %.0f units from where it is now\n", num_for_edict(p), num_for_edict(e),
			      base == STICK_NOBASE ? 0 : (e.run_movetick - base - age / stick_tr) * stick_tr * 1000,
			      base == STICK_NOBASE ? "no history" : ((p.stick_vat >= p.stick_start - 0.3 && p.stick_vat <= p.stick_start + STICK_WINDUP) ? "its screen" : "estimate"),
			      Stick_ViewAge(p) * 1000, (p.stick_dcal ? p.stick_dlag : STICK_DRAWN) * 1000, vlen(at - e.origin)));
		stick_target[stick_count] = e;
		stick_motion[stick_count] = motion;
		stick_tbase[stick_count] = base;
		stick_count += 1;
	}
	return travel;
};

// P2549/P2550 (Lex): a swing's first touch of the world or a breakable, once a swing (not once a sample or a body part):
// a breakable takes the weapon's damage (bat 50, stick 75, lance 150), and the players near hear the surface's CS:S impact
// with its chips (STICK_EV_WALL, cl_weapon.qc Stick_WallEvent). The hands through a wall touch nothing.
.float stick_wtouch;
float(float w) Stick_BreakDamage = { return (w == FS_WEAPON_ADMINSTICK) ? 150 : ((w == FS_WEAPON_BAT) ? 50 : 75); };
void(entity p, vector at, vector n) Stick_WallCue =
{
	local entity to, oldmsg;
	local vector d;
	local float i;
	oldmsg = msg_entity;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		to = edict_num(i);
		if (clienttype(to) != CLIENTTYPE_REAL || to.run_t_state == TS_RUNNING) continue;
		d = to.origin - at;
		if (d * d > 1200 * 1200) continue;
		if (strcmp(infokey(to, "_bat3"), "1")) continue;
		if (to != p) if (!checkpvs(to.origin + to.view_ofs, p)) continue;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, STICK_EV_WALL);
		WriteByte(MSG_MULTICAST, num_for_edict(p));
		WriteByte(MSG_MULTICAST, p.weapon);
		WriteFloat(MSG_MULTICAST, at_x); WriteFloat(MSG_MULTICAST, at_y); WriteFloat(MSG_MULTICAST, at_z);
		WriteByte(MSG_MULTICAST, Stick_NormalZ(n));
		WriteByte(MSG_MULTICAST, Stick_NormalYaw(n));
		msg_entity = to;
		multicast(at, 9); // MULTICAST_ONE_NOSPECS
	}
	msg_entity = oldmsg;
};
void(entity p, vector chest, vector grip, vector dir, float len) Stick_WorldTouch =
{
	local entity t;
	local vector at, n;
	if (p.stick_wtouch == p.stick_start) return;
	if (!Stick_Clear(p, chest, grip)) return;
	tracebox(grip, '-1 -1 -1', '1 1 1', grip + dir * len, MOVE_NOMONSTERS | 512 /* MOVE_HITPROPS */, p);
	if (trace_startsolid || trace_allsolid || trace_fraction >= 1) return;
	p.stick_wtouch = p.stick_start;
	t = trace_ent; at = trace_endpos; n = trace_plane_normal;
	Stick_WallCue(p, at, n);
	if (cvar("developer") >= 2) print(sprintf("stick: %g touched %s %s at %v\n", num_for_edict(p), t.classname, t.model, at));
	if (t) if (t != world) if (t.vbsp_brk == 2) SV_EntityDamage(t, p, Stick_BreakDamage(p.weapon));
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
	Stick_WorldTouch(p, chest, grip, dir, len);     // P2549/P2550
	best = STICK_MISS;
	victim = world;
	for (i = 0; i < stick_count; i += 1)
	{
		target = stick_target[i];
		hit = STICK_MISS;
		if (stick_tbase[i] != STICK_NOBASE) if (Stick_HistAt(target, stick_tbase[i] + age / stick_tr))
			hit = Stick_BodyAt(stick_rorg, stick_ryaw, [target.mins_x, target.mins_y, stick_rlow], [target.maxs_x, target.maxs_y, stick_rtop], grip, dir, len, p.weapon, Stick_Seated(target));
		else stick_tbase[i] = STICK_NOBASE;
		if (stick_tbase[i] == STICK_NOBASE)
		{
			point = target.origin - stick_motion[i] * (1 - f);
			hit = Stick_Body(target, point, grip, dir, len, p.weapon);
		}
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
	stick_tr = bound(0.005, cvar("pm_ticrate"), 0.05);
	chest = Stick_Chest(p);
	look = [Stick_Pitch(p.v_angle_x), p.v_angle_y, 0];
	delta = chest - p.stick_prev;
	turn = look - p.stick_look;
	turn_y -= 360 * floor((turn_y + 180) / 360);
	// P2501: a warp, not speed, ends a swing (64 units a tick cancelled swings from 2133 u/s with a two-tick catch-up)
	if (p.run_portalx != p.stick_portal || age > STICK_SWING || age - p.stick_sample > 0.3 || p.btl_warps != p.stick_warps ||
	    vlen(delta) > 64 + vlen(p.velocity) * max(age - p.stick_sample, (p.run_movetick - p.stick_ltick) * stick_tr) * 2 || fabs(turn_y) > 90)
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
		if (!stick_count) if (p.stick_wtouch != p.stick_start) steps = bound(1, ceil(travel / 12), 16);     // P2549: the world, nobody near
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
	p.stick_ltick = p.run_movetick;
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
	p.stick_warps = p.btl_warps;
	p.stick_vtime = p.stick_vmax;          // Stick_Record ran earlier in this PostThink; input_servertime may be another client's
	p.stick_ltick = p.run_movetick;
	p.stick_portal = p.run_portalx;
	p.stick_sample = 0;
	p.stick_prev = Stick_Chest(p);
	p.stick_look = [Stick_Pitch(p.v_angle_x), p.v_angle_y, 0];
	SV_WeaponEvent(p, p.stick_alt ? FS_WEV_ALT : FS_WEV_FIRE);
	Stick_Cue(p, world, p.stick_prev);
};
