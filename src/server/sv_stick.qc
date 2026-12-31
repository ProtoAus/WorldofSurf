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
	if (btl_on) return p.weapon == Battle_Holds(p) && Battle_Alive(p);    // P2467: the mode hands out the bat (P2538: or a stick)
	return SV_StickOwned(p, p.weapon);
};

// P2622: may swing, also in a run (a swing never moves its swinger).
float(entity p) Stick_Ready =
{
	return p.run_inserver && !strcmp(p.classname, "player") && p.movetype == MOVETYPE_WALK &&
	       !p.run_pmhold && !p.tq_hold && !p.run_tas_paused;
};
// May be hit (targets, the hit camera): ready and not in a run that counts (sh_defs.qc FS_RunProtected).
float(entity p) Stick_Playing =
{
	return Stick_Ready(p) && !FS_RunProtected(p.run_t_state, p.run_t_flags);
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
		if (clienttype(to) != CLIENTTYPE_REAL || (to != p && FS_RunProtected(to.run_t_state, to.run_t_flags))) continue;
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
	reach = Stick_Reach(w, t, len);
	if (d * d > (radius + reach) * (radius + reach)) return STICK_MISS;
	return t;
};

// P2540: closest approach of the shaft to one piece of the body (a capsule from a to b, a sphere when they meet);
// the distance along the shaft, or STICK_MISS. Stick_Capsule's bat and lance thickness.
float(vector start, vector dir, float len, vector a, vector b, float radius, float w) Stick_Segment =
{
	local vector e, r, d;
	local float ee, f, c, bb, t, u, reach, den;
	e = b - a;
	r = start - a;
	ee = e * e; f = e * r; c = dir * r; bb = dir * e;
	if (ee < 0.0001) { u = 0; t = bound(0, -c, len); }
	else
	{
		den = ee - bb * bb;
		t = den > 0.0001 ? bound(0, (bb * f - c * ee) / den, len) : 0;
		u = bound(0, (bb * t + f) / ee, 1);
		t = bound(0, bb * u - c, len);
	}
	d = start + dir * t - a - e * u;
	reach = Stick_Reach(w, t, len);
	if (d * d > (radius + reach) * (radius + reach)) return STICK_MISS;
	return t;
};

// The target's pose for Stick_BodyHit: Stick_HistAt's rewound one, or Stick_HistNow's.
vector stick_rorg, stick_rmn, stick_rmx, stick_rpose, stick_rn, stick_rswing;
float stick_ryaw, stick_rlow, stick_rtop, stick_rseat, stick_tr;

// Broad phase against the movement hull, NOT a hit on its corners.
// P2501: the pose is a rewound one (Stick_HistAt) or the current one (Stick_HistNow), in stick_r*.
// P2512 (Lex): a seated set for a dizzy body on the floor, and a detection box past the movement hull.
// P2540: the rest is the drawn pose (sh_hitpose.qc), not the upright robot P2512 sized: the gloves on the ramp,
// the lean, the tuck, the arms out in the air and on the stick in a swing. cl_hitbox.qc HB_Player draws the same.
float(vector grip, vector dir, float len, float w) Stick_BodyHit =
{
	local vector delta, extent, mid, side, axis, origin, mins, maxs;
	local float hit, i, low;
	origin = stick_rorg; mins = stick_rmn; maxs = stick_rmx;
	extent = (maxs - mins) * 0.5;
	mid = origin + (maxs + mins) * 0.5;
	delta = mid - grip;
	if (delta * delta > (len + 64) * (len + 64)) return STICK_MISS;
	// Segment/box separating axes, expanded past the pieces: a braced stick glove mid-swing reaches 41.4 u from the
	// hull's axis with its radius (all reachable inputs, review of P2540) and the stick 3.4 more; the helmet 76.4 up.
	extent += '30 30 16';
	delta -= dir * (len * 0.5);
	if (fabs(delta_x) > extent_x + fabs(dir_x) * len * 0.5 ||
	    fabs(delta_y) > extent_y + fabs(dir_y) * len * 0.5 ||
	    fabs(delta_z) > extent_z + fabs(dir_z) * len * 0.5) return STICK_MISS;
	axis = crossproduct(delta, dir);
	if (fabs(axis_z) > extent_x * fabs(dir_y) + extent_y * fabs(dir_x) ||
	    fabs(axis_x) > extent_y * fabs(dir_z) + extent_z * fabs(dir_y) ||
	    fabs(axis_y) > extent_z * fabs(dir_x) + extent_x * fabs(dir_z)) return STICK_MISS;
	low = origin_z + mins_z;
	if (stick_rseat)
	{	// sat cross-legged (cl_battle.qc Battle_SitBlend): head, trunk, shoulders and arms, knees
		makevectors([0, stick_ryaw, 0]);
		side = v_right;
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
	HP_Joints(stick_rpose, stick_rn, stick_ryaw, stick_rswing, maxs_z - mins_z);
	HP_Place([origin_x, origin_y, low], stick_ryaw, stick_rpose_x);
	hit = STICK_MISS;
	for (i = 0; i < HP_PIECES; i += 1)
	{
		HP_Piece(i);
		hit = min(hit, Stick_Segment(grip, dir, len, hp_a, hp_b, hp_r, w));
	}
	return hit;
};
// P2512: a dizzy body sits once it is on the floor with time left (cl_battle.qc Battle_SitBlend's want). Held, it
// stops Stick_HistAt's rewinds (stick_holds), so its pose now is the one a swing meets.
float(entity t) Stick_Seated = { return (btl_on && t.btl_dizzy > time + 0.15 && (t.flags & FL_ONGROUND)); };
// P2540: the hit pose's inputs. cl_stride.qc's air and cl_ride.qc's carve, stepped here once a packet.
.float hp_air, hp_ride, hp_at, hp_warps, hp_gap;
.vector hp_n;                       // the last ramp's normal, kept while the ride fades as rm_plane is
void(entity e) Stick_PoseStep =
{
	local float dt, ride;
	dt = bound(0, time - e.hp_at, 0.5);
	e.hp_at = time;
	if (e.hp_warps != e.btl_warps || e.run_pmhold)
	{	// QP_Pose's reset at a placement or a hold: air from the floor, no ride
		e.hp_warps = e.btl_warps;
		e.hp_air = !(e.flags & FL_ONGROUND);
		e.hp_ride = 0;
		return;
	}
	e.hp_air = bound(0, e.hp_air + (((e.flags & FL_ONGROUND) && !e.hp_ride) ? -HP_AIR_DOWN : HP_AIR_UP) * dt, 1);
	ride = (e.run_rampcontact && e.run_rampnormal_z >= 0.12 && e.run_rampnormal_z <= 0.708);     // cl_ride.qc RM_Ramp's faces
	e.hp_ride = bound(0, e.hp_ride + (ride ? HP_RIDE_UP : -HP_RIDE_DOWN) * dt, 1);
	if (ride) e.hp_n = e.run_rampnormal;
};
vector(entity e) Stick_PoseNow = { return [e.hp_air, e.hp_ride, e.v_angle_x]; };
vector(entity e) Stick_SwingNow =
{
	local float age;
	age = time - e.stick_start;
	if (!Stick_IsWeapon(e.weapon) || !e.stick_start || age < 0 || age >= STICK_SWING) return [Stick_IsWeapon(e.weapon) ? e.weapon : 0, 0, 0];
	return [e.weapon, age, e.stick_alt];
};
float() Stick_Tick = { return stick_tr ? stick_tr : bound(0.005, cvar("pm_ticrate"), 0.05); };
// cl_body.qc Body_Delay, the drawing delay a viewer draws a remote swing ahead of its body by: cl_body_delay, or 1.5
// gaps between its samples + 20 ms. A body publishes at most once a packet (sv_pose.qc), at least pb_capticks apart.
float(entity e) Stick_SwingLead = { return max(HP_SWING_LEAD, 1.5 * max(e.hp_gap, pb_capticks, 1) * Stick_Tick() + 0.02); };
// The target as it is now, for Stick_BodyHit.
void(entity e, vector origin) Stick_HistNow =
{
	stick_rorg = origin; stick_ryaw = e.v_angle_y;
	stick_rmn = e.mins; stick_rmx = e.maxs; stick_rlow = e.mins_z; stick_rtop = e.maxs_z;
	stick_rpose = Stick_PoseNow(e); stick_rn = e.hp_n; stick_rswing = Stick_SwingNow(e);
	if (stick_rswing_y > 0) stick_rswing_y += Stick_SwingLead(e);
	stick_rseat = Stick_Seated(e);
};
float(entity target, vector origin, vector grip, vector dir, float len, float w) Stick_Body =
{
	Stick_HistNow(target, origin);
	return Stick_BodyHit(grip, dir, len, w);
};

// P2501 lag compensation. Each player's last STICK_HIST movement ticks (the pose stream's clock, sv_pose.qc),
// so a swing tests a target where the swinger's screen drew it: at the tick its client reported (CSEv_sview_s)
// or, without a report in time, Stick_ViewAge + its drawing delay behind. Ticks are stored +1 (0 empty).
#define STICK_HIST 96              // 1.44 s at pm_ticrate 0.015; a rewind past it tests the current pose
#define STICK_REWIND_MAX 1.0        // Source's sv_maxunlag
#define STICK_VIEWS 8             // cl_weapon.qc WP_SwingReport's nearest
float stick_ht[QP_NET_SLOTS * STICK_HIST], stick_hw[QP_NET_SLOTS * STICK_HIST];   // tick + 1; Stick_HistKey
vector stick_ho[QP_NET_SLOTS * STICK_HIST], stick_hb[QP_NET_SLOTS * STICK_HIST];   // origin; [yaw, mins_z, maxs_z]
vector stick_hp[QP_NET_SLOTS * STICK_HIST], stick_hn[QP_NET_SLOTS * STICK_HIST];   // P2540: Stick_PoseNow, hp_n
vector stick_hs[QP_NET_SLOTS * STICK_HIST];                                         // P2540: Stick_SwingNow
float stick_vs[QP_NET_SLOTS * STICK_VIEWS], stick_vt[QP_NET_SLOTS * STICK_VIEWS];  // a swinger's report: slot, tick mod 65536
.float stick_vn, stick_vat;         // its length and arrival time
.float stick_rtick, stick_rtime;    // the last tick recorded and when
.float stick_vmax;                  // the newest snapshot the client has acked (a false old ack cannot age its view)
.float stick_holds;                 // packets recorded while held (dizzy, frozen): QC moved it, its ticks stood still
// Changes at every warp, portal crossing and held packet: a rewind never reaches back past one.
float(entity e) Stick_HistKey = { return e.btl_warps + e.run_portalx + e.stick_holds; };

// SV_PlayerPostThinkBody, once a packet: a packet can carry several ticks, so the ones between are filled in.
void(entity e) Stick_Record =
{
	local float k, b, t, n, w;
	local vector o0, p0, p1;
	b = num_for_edict(e) - 1;
	if (b < 0 || b >= QP_NET_SLOTS || !(e.run_movetick >= 0 && e.run_movetick < 16000000) || e.stick_rtick < 0) return;
	n = e.run_movetick - e.stick_rtick;
	// input_servertime is the last command run's, maybe another client's when every command of this packet was dropped
	if (n) if (clienttype(e) == CLIENTTYPE_REAL) if (input_servertime > e.stick_vmax || e.stick_vmax > time) e.stick_vmax = input_servertime;
	if (e.run_pmhold) e.stick_holds = (e.stick_holds + 1) % 65536;
	Stick_PoseStep(e);
	if (n > 0) if (n <= 8) e.hp_gap += (n - e.hp_gap) * 0.1;        // ticks a packet: Stick_SwingLead
	b *= STICK_HIST;
	w = Stick_HistKey(e);
	k = b + (e.stick_rtick % STICK_HIST);
	if (n > 1) if (n <= 32) if (stick_ht[k] == e.stick_rtick + 1) if (stick_hw[k] == w)
	{
		o0 = stick_ho[k];
		p0 = stick_hp[k];
		p1 = Stick_PoseNow(e);
		for (t = 1; t < n; t += 1)
		{
			k = b + ((e.stick_rtick + t) % STICK_HIST);
			stick_ht[k] = e.stick_rtick + t + 1;
			stick_hw[k] = w;
			stick_ho[k] = o0 + (e.origin - o0) * (t / n);
			stick_hb[k] = [e.v_angle_y, e.mins_z, e.maxs_z];
			stick_hp[k] = p0 + (p1 - p0) * (t / n); stick_hn[k] = e.hp_n; stick_hs[k] = Stick_SwingNow(e);
		}
	}
	k = b + (e.run_movetick % STICK_HIST);
	stick_ht[k] = e.run_movetick + 1;
	stick_hw[k] = w;
	stick_ho[k] = e.origin;
	stick_hb[k] = [e.v_angle_y, e.mins_z, e.maxs_z];
	stick_hp[k] = Stick_PoseNow(e); stick_hn[k] = e.hp_n; stick_hs[k] = Stick_SwingNow(e);
	e.stick_rtick = e.run_movetick;
	e.stick_rtime = time;
};

// The pose at a (fractional) tick into stick_r* (P2540: with its hit pose); FALSE (test the current pose) when it is not recorded, is from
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
	stick_rmn = [e.mins_x, e.mins_y, h0_y]; stick_rmx = [e.maxs_x, e.maxs_y, h0_z];
	stick_rpose = stick_hp[k0]; stick_rn = stick_hn[k0]; stick_rswing = stick_hs[k0];
	if (stick_rswing_y > 0) stick_rswing_y += Stick_SwingLead(e);
	else if (stick_rswing_x) if (e.stick_start)
	{	// a tick recorded at rest just before its swing: the viewer already draws the swing that far
		f = e.stick_rtime - (e.stick_rtick - t0) * Stick_Tick() + Stick_SwingLead(e) - e.stick_start;
		if (f > 0) if (f < STICK_SWING) stick_rswing = [stick_rswing_x, f, e.stick_alt];
	}
	stick_rseat = Stick_Seated(e);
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
	n = min(STICK_VIEWS + 1, floor(tokenize(s) / 2));
	k = (num_for_edict(self) - 1) * STICK_VIEWS;
	if (k < 0 || k >= QP_NET_SLOTS * STICK_VIEWS) return;
	self.stick_vn = 0;
	for (i = 0; i < n; i += 1)
	{
		slot = stof(argv(i * 2)); tick = stof(argv(i * 2 + 1));
		if (!i && !slot) { self.bomb_seen = tick; self.bomb_seenat = time; if (cvar("developer") >= 2) print(sprintf("bomb: %s clicked at %.3f of it, heard %.3f\n", self.netname, tick, time)); continue; }      // Bomb Surf (sv_bomb.qc Bomb_Off)
		if (slot < 1 || slot > QP_NET_SLOTS || slot != floor(slot) || !(tick >= 0 && tick < 65536) || self.stick_vn >= STICK_VIEWS) continue;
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
	if (p.stick_vat >= p.stick_start - 0.3) if (p.stick_vat <= p.stick_start + STICK_HIT1)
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
			      base == STICK_NOBASE ? "no history" : ((p.stick_vat >= p.stick_start - 0.3 && p.stick_vat <= p.stick_start + STICK_HIT1) ? "its screen" : "estimate"),
			      Stick_ViewAge(p) * 1000, (p.stick_dcal ? p.stick_dlag : STICK_DRAWN) * 1000, vlen(at - e.origin)));
		stick_target[stick_count] = e;
		stick_motion[stick_count] = motion;
		stick_tbase[stick_count] = base;
		stick_count += 1;
	}
	return travel;
};

// P2549/P2550 (Lex): a swing's touch of the world or a breakable: a breakable takes the weapon's damage (bat 50, stick 75,
// lance 150), and the players near hear the surface's CS:S impact with its chips (STICK_EV_WALL, cl_weapon.qc
// Stick_WallEvent). The hands through a wall touch nothing. Lex 23 Dec (a button beside the wall: the BSP "eats" the
// swing): the world once a swing, then every button and breakable the shaft (with its reach) meets, each once.
.float stick_wtouch;                // the swing (stick_start) that touched the world
.float stick_tswing;                // the swing stick_t1..4 belong to
.entity stick_t1, stick_t2, stick_t3, stick_t4;
float(entity p, entity t) Stick_Touched =
{
	if (p.stick_tswing != p.stick_start) { p.stick_tswing = p.stick_start; p.stick_t1 = p.stick_t2 = p.stick_t3 = p.stick_t4 = world; }
	if (t == p.stick_t1 || t == p.stick_t2 || t == p.stick_t3 || t == p.stick_t4) return TRUE;
	if (!p.stick_t1) p.stick_t1 = t;
	else if (!p.stick_t2) p.stick_t2 = t;
	else if (!p.stick_t3) p.stick_t3 = t;
	else p.stick_t4 = t;
	return FALSE;
};
// The map's buttons and breakables, listed once; Stick_Step keeps those near the swinger for its samples.
#define STICK_THINGS 256
entity stick_thing[STICK_THINGS];
float stick_nthings, stick_thingsat;
#define STICK_NEAR 16
entity stick_near[STICK_NEAR];
float stick_nnear;
void(entity p, vector chest, float reach) Stick_NearThings =
{
	local entity e;
	local float i;
	local vector c, d;
	if (!stick_thingsat || time < stick_thingsat)       // or another map's
	{
		stick_thingsat = time;
		stick_nthings = 0;
		for (e = nextent(world); e && stick_nthings < STICK_THINGS; e = nextent(e))
			if (e.vbsp_mv_kind == MVK_BUTTON || e.vbsp_brk) { stick_thing[stick_nthings] = e; stick_nthings += 1; }
		if (PP_On())        // the props after, so many of them never crowd out a button
			for (e = nextent(world); e && stick_nthings < STICK_THINGS; e = nextent(e))
				if (e.vbsp_mv_kind != MVK_BUTTON && !e.vbsp_brk) if (PP_Is(e)) { stick_thing[stick_nthings] = e; stick_nthings += 1; }
		if (cvar("developer") >= 2) print(sprintf("stick: %g buttons, breakables and props\n", stick_nthings));
	}
	stick_nnear = 0;
	for (i = 0; i < stick_nthings && stick_nnear < STICK_NEAR; i += 1)
	{
		e = stick_thing[i];
		if (wasfreed(e) || !e.modelindex) continue;
		c = e.pp_state ? e.pp_x : (e.absmin + e.absmax) * 0.5;
		d = c - chest;
		if (vlen(d) > reach + vlen(e.absmax - e.absmin) * 0.5) continue;
		stick_near[stick_nnear] = e; stick_nnear += 1;
	}
};
// The fraction along a to b where it enters the box, or -1.
float(vector a, vector b, vector mn, vector mx) Stick_SegBox =
{
	local float t0, t1, i, o, d, lo, hi, u, w;
	t0 = 0; t1 = 1;
	for (i = 0; i < 3; i += 1)
	{
		if (i == 0) { o = a_x; d = b_x - a_x; lo = mn_x; hi = mx_x; }
		else if (i == 1) { o = a_y; d = b_y - a_y; lo = mn_y; hi = mx_y; }
		else { o = a_z; d = b_z - a_z; lo = mn_z; hi = mx_z; }
		if (fabs(d) < 0.0001) { if (o < lo || o > hi) return -1; continue; }
		u = (lo - o) / d; w = (hi - o) / d;
		if (u > w) { o = u; u = w; w = o; }
		t0 = max(t0, u); t1 = min(t1, w);
		if (t0 > t1) return -1;
	}
	return t0;
};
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
		if (clienttype(to) != CLIENTTYPE_REAL || (to != p && FS_RunProtected(to.run_t_state, to.run_t_flags))) continue;
		d = to.origin - at;
		if (d * d > 1200 * 1200) continue;
		if (strcmp(infokey(to, "_bat3"), "1")) continue;
		if (to != p) if (!checkpvs(to.origin + to.view_ofs, p)) continue;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, STICK_EV_WALL);
		WriteByte(MSG_MULTICAST, (p.classname == "player") ? num_for_edict(p) : 0);     // 0: a knocked prop's landing (sv_props.qc)
		WriteByte(MSG_MULTICAST, p.weapon);
		WriteFloat(MSG_MULTICAST, at_x); WriteFloat(MSG_MULTICAST, at_y); WriteFloat(MSG_MULTICAST, at_z);
		WriteByte(MSG_MULTICAST, Stick_NormalZ(n));
		WriteByte(MSG_MULTICAST, Stick_NormalYaw(n));
		msg_entity = to;
		multicast(at, 9); // MULTICAST_ONE_NOSPECS
	}
	msg_entity = oldmsg;
};
void(entity p, entity t, vector at) Stick_TouchThing;
void(entity p, vector chest, vector grip, vector dir, float len) Stick_WorldTouch =
{
	local entity t, e;
	local vector at, n, mn, mx, r, a;
	local float i, f, u, reach, props;
	if (!Stick_Clear(p, chest, grip)) return;
	tracebox(grip, '-1 -1 -1', '1 1 1', grip + dir * len, MOVE_NOMONSTERS | 512 /* MOVE_HITPROPS */, p);
	if (trace_startsolid || trace_allsolid) return;
	f = trace_fraction;
	t = trace_ent; at = trace_endpos; n = trace_plane_normal;
	if (f < 1)
	{
		if (!t || t == world)
		{
			if (p.stick_wtouch != p.stick_start)
			{
				p.stick_wtouch = p.stick_start;
				Stick_WallCue(p, at, n);
				if (cvar("developer") >= 2) print(sprintf("stick: %g touched the world at %v\n", num_for_edict(p), at));
			}
		}
		else if (!PP_On() || !PP_Is(t)) if (!Stick_Touched(p, t))      // a prop: with the listed things below
		{
			Stick_WallCue(p, at, n);
			Stick_TouchThing(p, t, at);
		}
	}
	// the listed things the shaft's reach meets up to where it stopped (a button set in the wall beside it)
	reach = Stick_Reach(p.weapon, len, len + STICK_HAND) + 2;
	r = [reach, reach, reach];
	len *= max(f, 0.05);
	props = (PP_On() && !FS_RunProtected(p.run_t_state, p.run_t_flags));
	for (i = 0; i < stick_nnear; i += 1)
	{
		e = stick_near[i];
		if (props) if (PP_Is(e))
		{	// Lex 23 Dec: knocked the way the shaft moves, as a body is (Stick_Sample), harder the farther out
			PP_Frame3(e);
			a = PP_Local(e, grip - e.pp_x);
			u = Stick_SegBox(a, a + PP_Local(e, dir * len), -e.pp_half - r, e.pp_half + r);
			if (u < 0) continue;
			if (Stick_Touched(p, e)) continue;
			at = grip + dir * (len * u);
			n = normalize(crossproduct(dir, '0 0 1')) * (p.stick_alt ? 1 : -1);        // the shaft's way (right on a right click)
			Stick_WallCue(p, at, -n);
			u = 58 * sqrt(len * u + STICK_HAND);
			PP_Hit(e, at, normalize(n + [dir_x, dir_y, 0] * 0.32) * u + [0, 0, u * 0.59]);
			continue;
		}
		if (e.vbsp_mv_kind != MVK_BUTTON && e.vbsp_brk != 2) continue;
		mn = e.absmin - r; mx = e.absmax + r;
		u = Stick_SegBox(grip, grip + dir * len, mn, mx);
		if (u < 0) continue;
		if (Stick_Touched(p, e)) continue;
		Stick_WallCue(p, grip + dir * (len * u), n);
		Stick_TouchThing(p, e, grip + dir * (len * u));
	}
};
void(entity p, entity t, vector at) Stick_TouchThing =
{
	if (FS_RunProtected(p.run_t_state, p.run_t_flags)) return;     // P2622: a run that counts presses and breaks nothing by swinging
	if (cvar("developer") >= 2) print(sprintf("stick: %g touched %s %s at %v\n", num_for_edict(p), t.classname, t.model, at));
	if (SV_GreatriverBattle())
	{
		t = SV_ButtonInProp(t, at);
		if (t.vbsp_mv_kind == MVK_BUTTON)
		{
			// P2599: same press as F or a baseball. The damage path fires
			// OnDamaged before checking the lock and skips use-only buttons.
			if (vbsp_io_on && t.vbsp_io_out) SV_ButtonUse(t, p);
			return;
		}
	}
	if (t.vbsp_brk == 2 || (btl_on && t.vbsp_mv_kind == MVK_BUTTON)) SV_EntityDamage(t, p, Stick_BreakDamage(p.weapon));
};

float() HB_Any;                    // P2495, below
float btl_batnear;                 // P2563: this swing's samples test baseballs (Battle_BallsNear)
float(entity p, vector chest, float reach) Battle_BallsNear;
void(entity p, vector grip, vector dir, float len, float age) Battle_BatBalls;
void(entity p, vector grip, vector tip, float hit, vector at) HB_Sweep;
void(entity p, entity victim, vector grip, vector dir, float len, float best, vector point, vector tangent, float age) Stick_Land;
void(entity p, vector chest, vector look, float age, float f) Stick_Sample =
{
	local vector grip, dir, tangent, point, angle, body;
	local float len, i, best, hit;
	local entity target, victim;
	angle = Stick_Frame(p.weapon, age, p.stick_alt, look_x, grip, body);
	makevectors([0, look_y, 0]);
	grip = chest + v_forward * grip_x - v_right * grip_y + v_up * grip_z;
	makevectors([angle_x, look_y + angle_y, 0]);
	dir = v_forward;
	tangent = p.stick_alt ? v_right : -v_right;
	len = Stick_Length(p.weapon) - STICK_HAND;
	Stick_WorldTouch(p, chest, grip, dir, len);     // P2549/P2550
	if (btl_batnear) if (Stick_Clear(p, chest, grip)) Battle_BatBalls(p, grip, dir, len, age);     // P2563
	best = STICK_MISS;
	victim = world;
	for (i = 0; i < stick_count; i += 1)
	{
		target = stick_target[i];
		hit = STICK_MISS;
		if (stick_tbase[i] != STICK_NOBASE) if (Stick_HistAt(target, stick_tbase[i] + age / stick_tr))
			hit = Stick_BodyHit(grip, dir, len, p.weapon);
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
	Stick_Land(p, victim, grip, dir, len, best, grip + dir * best, tangent, age);
};
// The swing lands on victim at point, `best` along its shaft: it ends here, and they are launched.
void(entity p, entity victim, vector grip, vector dir, float len, float best, vector point, vector tangent, float age) Stick_Land =
{
	local vector push;
	local float speed;
	p.stick_drive = 0;
	p.vbsp_weaponmode = TRUE;
	victim.stick_hitnext = time + 2;
	victim.stick_canview = TRUE;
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
	if (cvar("developer") >= 2) print(sprintf("stick: hit %g -> %g at %.3f distance %.1f speed %.0f push %v\n",
		num_for_edict(p), num_for_edict(victim), age, best, speed, push));
};

// P2794: Battle Surf's hit (sh_defs.qc Stick_InFront): whoever is in front of the swinger and in reach at age t of the
// swing, the nearest first, each where the swinger's screen drew them then. A real client's screen and this differ by
// their connection's jitter, so the server's reach is longer than the one the client shows a hit at.
#define STICK_FRONTSLACK 10     // P2889: was 18, and 0.01 of the speed, at most 24
float(entity p, float w, vector rel) Stick_FrontReach =
{
	local float r;
	r = Stick_Front(w) + Stick_FrontFast(rel);
	if (clienttype(p) == CLIENTTYPE_REAL) r += STICK_FRONTSLACK + min(16, vlen(rel) * 0.008);
	return r;
};
void(entity p, vector chest, vector look, float t, float f) Stick_FrontSample =
{
	local entity target, victim;
	local vector at, point, dir, side, rel;
	local float i, d, best, reach, len;
	best = STICK_NOFRONT;
	victim = world;
	point = '0 0 0';
	for (i = 0; i < stick_count; i += 1)
	{
		target = stick_target[i];
		d = FALSE;
		if (stick_tbase[i] != STICK_NOBASE) d = Stick_HistAt(target, stick_tbase[i] + t / stick_tr);
		if (!d) Stick_HistNow(target, target.origin - stick_motion[i] * (1 - f));
		rel = target.velocity - p.velocity;
		reach = Stick_FrontReach(p, p.weapon, rel);
		d = Stick_InFront(chest, look, stick_rorg + stick_rmn, stick_rorg + stick_rmx, reach, at);
		if (d >= best) continue;
		// not through a wall: to the nearest of them, else to their middle
		if (!Stick_Clear(p, chest, at)) if (!Stick_Clear(p, chest, stick_rorg + (stick_rmn + stick_rmx) * 0.5)) continue;
		best = d;
		victim = target;
		point = at;
	}
	if (!victim) return;
	makevectors([0, look_y, 0]);
	dir = point - chest;
	if (vlen(dir) < 8) dir = v_forward;
	dir = normalize(dir);
	side = p.stick_alt ? v_right : -v_right;
	len = Stick_Length(p.weapon) - STICK_HAND;
	Stick_Land(p, victim, chest, dir, len, bound(12, best - STICK_HAND, len), point, normalize(side + v_forward * 0.8), t);
};

// Battle_CommandFrame's, per command: a new press asks for a swing, now or when its cooldown (on the command clock) ends.
void(entity p) Stick_Press =
{
	local float held, fresh;
	held = (p.button0 ? 1 : 0) + (p.button3 ? 4 : 0);
	p.stick_used = p.stick_used & held;
	if (!Stick_IsWeapon(p.weapon) || (btl_on && p.btl_dizzy > time)) { p.stick_used = held; p.stick_want = 0; return; }
	fresh = held - p.stick_used;
	if (!fresh || p.stick_want) return;
	if (p.run_movetick < p.stick_ntick) if (p.stick_ntick - p.run_movetick < 200) return;     // farther: a load moved the clock
	p.stick_want = (fresh & 1) ? 1 : 4;
	p.stick_wantat = time;
	p.stick_wtick = p.run_movetick;
	p.stick_wlook = p.v_angle;
};

vector(entity p) Stick_Chest = { return p.origin + [0, 0, p.maxs_z - 17]; };

// P2495 hitboxes: the server's own sweep, for players who asked (userinfo _hitboxes, cl_hitbox.qc).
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
		if (clienttype(p) == CLIENTTYPE_REAL) p.hb_wants = stof(infokey(p, "_hitboxes"));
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

// Lex 23 Dec ("the hitboxes display shows massive gaps"): the frame's inputs, not one line of it. The client works
// Stick_Sample's own shafts out of them, from t0 to t1 (steps of them), so its drawing is the volume tested.
void(entity p, vector chest, vector delta, vector look, vector turn, vector span, float steps) HB_Step =
{
	local entity to, oldmsg;
	local float i;
	local vector d;
	oldmsg = msg_entity;
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		to = edict_num(i);
		if (!HB_Wants(to)) continue;
		if (to.hb_wants < 2) continue;
		d = to.origin - chest;
		if (to != p) if (d * d > 1500 * 1500) continue;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, HB_EV_STEP);
		WriteByte(MSG_MULTICAST, num_for_edict(p));
		WriteByte(MSG_MULTICAST, p.weapon + (p.stick_alt ? 128 : 0));
		WriteByte(MSG_MULTICAST, p.vbsp_shots % 256);
		WriteByte(MSG_MULTICAST, steps);
		WriteFloat(MSG_MULTICAST, chest_x); WriteFloat(MSG_MULTICAST, chest_y); WriteFloat(MSG_MULTICAST, chest_z);
		WriteFloat(MSG_MULTICAST, delta_x); WriteFloat(MSG_MULTICAST, delta_y); WriteFloat(MSG_MULTICAST, delta_z);
		WriteFloat(MSG_MULTICAST, look_x); WriteFloat(MSG_MULTICAST, look_y);
		WriteFloat(MSG_MULTICAST, turn_x); WriteFloat(MSG_MULTICAST, turn_y);
		WriteFloat(MSG_MULTICAST, span_x); WriteFloat(MSG_MULTICAST, span_y);
		msg_entity = to;
		multicast(chest, 9);     // MULTICAST_ONE_NOSPECS
	}
	msg_entity = oldmsg;
};

// Resample the drive in order, even if the server ran several ticks between
// packets. About 3 units per tip step; never sweep across a teleport or hitch.
void(entity p) Stick_Step =
{
	local vector chest, look, delta, turn;
	local float age, end, start, steps, i, t, f, len, travel, front, last;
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
	front = btl_on;                 // P2895: in Bomb Surf too
	last = max(front ? STICK_HIT1 : 0, STICK_WINDUP + STICK_DRIVE);
	travel = 0;
	if (front) if (age >= STICK_HIT0)
	{	// P2794: the zone in front of them, every 10 units either of them moves
		travel = Stick_Nearby(p, chest, age - p.stick_sample);
		start = max(p.stick_sample, STICK_HIT0);
		end = min(age, STICK_HIT1);
		steps = bound(1, ceil((travel + vlen(delta)) / 10), 48);
		if (stick_count) if (end >= start)
		for (i = (p.stick_sample < STICK_HIT0 ? 0 : 1); i <= steps && p.stick_drive; i += 1)
		{
			t = start + (end - start) * (i / steps);
			f = (t - p.stick_sample) / (age - p.stick_sample);
			Stick_FrontSample(p, p.stick_prev + delta * f, p.stick_look + turn * f, t, f);
		}
		stick_count = 0;        // the shaft below then only meets the world, the balls and the map's things
	}
	if (p.stick_drive) if (age >= STICK_WINDUP) if (p.stick_sample < STICK_WINDUP + STICK_DRIVE)
	{
		start = max(p.stick_sample, STICK_WINDUP);
		end = min(age, STICK_WINDUP + STICK_DRIVE);
		len = Stick_Length(p.weapon) - STICK_HAND;
		if (!front) travel = Stick_Nearby(p, chest, age - p.stick_sample);
		// The grip stays within STICK_HAND of its arc centre; STICK_RATE
		// bounds the shaft's turn in the window (tools/stick_curve.py).
		travel += vlen(delta) + (vlen(turn) + (end - start) * STICK_RATE) * 0.017454 * (len + STICK_HAND);
		Stick_NearThings(p, chest, len + STICK_HAND + 48);
		// P2549: the world and the map's things with nobody near, every 4 units of the tip (Lex 23 Dec: 12 units, and
		// none after a world touch, left gaps a button could sit in)
		steps = stick_count ? bound(1, ceil(travel / 3), 128) : bound(1, ceil(travel / 4), 48);
		btl_batnear = Battle_BallsNear(p, chest, len + STICK_HAND + 40);     // P2563: a ball near, sampled every 4 units
		if (btl_batnear) steps = max(steps, bound(1, ceil(travel / 4), 64));
		for (i = (p.stick_sample < STICK_WINDUP ? 0 : 1); i <= steps && p.stick_drive; i += 1)
		{
			t = start + (end - start) * (i / steps);
			f = (t - p.stick_sample) / (age - p.stick_sample);
			Stick_Sample(p, p.stick_prev + delta * f, p.stick_look + turn * f, t, f);
			end = p.stick_drive ? end : t;       // a hit ends it here (HB_Step)
		}
		if (HB_Any())
		{	// P2495: every frame of the contact phase, targets near or not: the body and look at its first and last sample
			f = (start - p.stick_sample) / (age - p.stick_sample);
			t = (end - start) / (age - p.stick_sample);
			HB_Step(p, p.stick_prev + delta * f, delta * t, p.stick_look + turn * f, turn * t, [start, end, 0], min(i - 1, steps));
		}
	}
	if (age >= last) p.stick_drive = 0;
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
		if (p.stick_view || p.weapon != p.stick_drive || !Stick_Ready(p))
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

// Lex 23 Dec: one swing a press (held, the client's repeats and the server's drifted apart: a second whoosh, a swing
// restarted early). cl_weapon.qc WP_SwingInputFrame keeps the same latch: a press counts until its button comes up.
void(entity p) SV_StickFrame =
{
	if (!Stick_Allowed(p))
	{
		p.stick_drive = p.weapon = p.weaponframe = p.vbsp_weaponmode = 0;
		return;
	}
	if (Battle_StickFrame(p)) return;   // P2467: right click tosses a ball
	if (!p.stick_want) return;
	if (p.stick_view || !Stick_Ready(p)) { if (!p.button0 && !p.button3) p.stick_want = 0; return; }
	if (time - p.stick_wantat > 0.25) if (!p.button0 && !p.button3) { p.stick_want = 0; return; }
	if (time < p.vbsp_nextshot) return;
	if (btl_bomb) if (time < p.bomb_cool) return;     // Lex 23 Dec: a miss's recovery bar holds the bat (cl_weapon.qc)
	// The next press may swing STICK_SWING of the player's own commands on from this one's, less two frames' slack
	// (Stick_Press; the client keeps a queued press back until its swing is drawn, WP_SwingInputFrame). By arrival only
	// the contact phase must be over: jitter bunches packets, and time refused clicks the client had drawn.
	p.vbsp_nextshot = time + STICK_WINDUP + STICK_DRIVE + 0.04;
	p.stick_ntick = ((p.run_movetick >= p.stick_wtick && p.run_movetick - p.stick_wtick < 32) ? p.stick_wtick : p.run_movetick)
	                + (STICK_SWING - 0.03) / bound(0.005, cvar("pm_ticrate"), 0.05);
	p.vbsp_weaponmode = FALSE;
	p.vbsp_shots += 1;
	stick_active_until = time + STICK_SWING;
	p.stick_drive = p.weapon;
	p.stick_alt = (p.stick_want == 4);
	Stick_Spend(p, 1 | 4);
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
