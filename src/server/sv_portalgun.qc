.entity pg_wire, pg_blue, pg_orange;
.float pg_primary, pg_secondary, pg_nextshot;
.float pg_serial, pg_shotphase, pg_orangeshot, pg_placed, pg_flight, pg_firetime;
.vector pg_start, pg_aim, pg_endpoint;
.float pg_seenx;                // run_portalx when PG_Crossed last looked
.float pg_moveevents, pg_seenevent;
.float pg_crossserial, pg_crosstime, pg_crossslot;
float(entity gate, entity player) portalgate = #0:portalgate;
float(entity player) portalpractice = #0:portalpractice;
float(entity gate, entity player) portalowned = #0:portalowned;
float(entity owner, entity guest, float on) portalshare = #0:portalshare;
entity(entity guest) portalshareowner = #0:portalshareowner;
float pg_nextsweep;
.entity pg_want;                 // P2910: whose pair this player shares, whether the engine grants it just now or not
.float pg_wantback;              // ...as the return of an offer of their own: ends when their own gun is put away

entity(entity guest) PG_SharedFrom =
{
	if (cvar("sv_portalgun_lobbies") == 1 && checkbuiltin(portalshareowner)) return portalshareowner(guest);
	return world;
};

float(entity pl) PG_Live =
{
	// A held gun with no portals placed and an admitted guest are both in Practice.
	return (pl.pg_wire && PG_IsWeapon(pl.weapon)) || PG_SharedFrom(pl);
};

float(entity pl) PG_Allowed;
void(entity pl) PG_CancelShares;

// The share card's row 4: does either of the two walk through the other's portals?
void(entity a, entity b) PG_ShareState =
{
	local float on;
	on = (PG_SharedFrom(a) == b || PG_SharedFrom(b) == a);
	stuffcmd(a, sprintf("share_pg %g %g\n", num_for_edict(b) - 1, on));
	stuffcmd(b, sprintf("share_pg %g %g\n", num_for_edict(a) - 1, on));
};

float(entity owner, entity guest) PG_Unshare =
{
	if (!owner || !guest || !checkbuiltin(portalshare) || !portalshare(owner, guest, 0)) return FALSE;
	if (owner.pg_wire) owner.pg_wire.SendFlags = 1;
	PG_ShareState(owner, guest);
	sprint(owner, PRINT_HIGH, sprintf("^7share: %s no longer uses your portals\n", guest.netname));
	sprint(guest, PRINT_HIGH, sprintf("^7share: you no longer use %s's portals\n", owner.netname));
	return TRUE;
};

// Ends the pair for good, both ways (P2910).
float(entity pl, entity peer) PG_StopShare =
{
	local float stopped;
	stopped = PG_Unshare(pl, peer);
	if (PG_Unshare(peer, pl)) stopped = TRUE;
	if (pl.pg_want == peer) { pl.pg_want = world; stopped = TRUE; }
	if (peer.pg_want == pl) { peer.pg_want = world; stopped = TRUE; }
	return stopped;
};

float(entity pl) PG_Equipped = { return (pl.pg_wire && PG_IsWeapon(pl.weapon)); };

// P2466: a server engine that keeps a guest's own gun gates working beside the
// shared pair. Older ones admit one owner's gates, so a guest's gun is put away.
float() PG_ShareKeepsGun =
{
	return checkextension("FTESURF_PORTAL_SHARE_OWN");
};

// Only lasting reasons. A death, hold or another movement mode just pauses
// traversal (the engine checks SV_ContactPortalsAllowed every move).
string(entity pl, float self_) PG_ShareIneligible =
{
	if (strcmp(pl.classname, "player") || !pl.run_inserver)
		return self_ ? "join the game first" : "they are not playing right now";
	if (pl.run_tas_used)
		return self_ ? "portals are not available in a TAS session" : "they are in a TAS session";
	if (!checkbuiltin(portalpractice) || !portalpractice(pl))
		return self_ ? "portal Practice is not available for you here" : "portal Practice is not available for them right now";
	return "";
};

string(entity owner, entity guest) PG_ShareBlock =
{
	local string why;
	if (cvar("sv_portalgun_lobbies") != 1 || !checkbuiltin(portalshare) || !checkbuiltin(portalshareowner))
		return "portal sharing is available only in a lobby with portal Practice enabled";
	if (!owner.pg_wire || !PG_IsWeapon(owner.weapon)) return "equip a portal gun first (!portalgun or !portalgun2)";
	why = PG_ShareIneligible(owner, TRUE);
	if (why != "") return why;
	// Older engines refuse an owner who is someone's guest (one owner per mover).
	if (!PG_ShareKeepsGun() && PG_SharedFrom(owner)) return "stop using the other player's portals first (share stop)";
	why = PG_ShareIneligible(guest, FALSE);
	if (why != "") return why;
	if (PG_SharedFrom(guest) == owner) return "they can already use your portals";
	return "";
};

// What setpos marks, and the gun's own mark.
void(entity pl) PG_Mark =
{
	pl.run_t_pgused = TRUE;
	SV_TimerCheat(pl);
	pl.run_t_handcarry = pl.run_t_handcarry | TF_CHEAT;
	pl.run_t_placed = TRUE;
};

// The distance from the player to the nearer gate of a pair.
float(entity wire, entity pl) PG_WireNear =
{
	local float d;
	d = 9999999;
	if (wire.pg_blue) d = vlen(wire.pg_blue.origin - pl.origin);
	if (wire.pg_orange) d = min(d, vlen(wire.pg_orange.origin - pl.origin));
	return d;
};

// Before each command, maintain the practice mark while equipped or shared.
// In PostThink, forward only committed native gun crossings for the sound.
void(entity pl) PG_Crossed =
{
	local float crossed;
	local entity wire, owner;
	crossed = (pl.run_portalx != pl.pg_seenx);
	pl.pg_seenx = pl.run_portalx;
	if (pl.pg_moveevents != pl.pg_seenevent)
	{
		owner = PG_SharedFrom(pl);
		wire = pl.pg_wire;
		// P2466: a guest may hold both pairs. The one just used has a gate at hand.
		if (owner && owner.pg_wire && (!wire || PG_WireNear(owner.pg_wire, pl) < PG_WireNear(wire, pl)))
			wire = owner.pg_wire;
		if (pl.pg_moveevents > pl.pg_seenevent && wire)
		{
			wire.pg_crossslot = num_for_edict(pl);
			wire.pg_crossserial = (wire.pg_crossserial % 255) + 1;
			wire.pg_crosstime = time;
			wire.SendFlags = 1;
		}
		pl.pg_seenevent = pl.pg_moveevents;
	}
	if (!PG_Live(pl)) return;
	if (crossed || !pl.run_t_pgused || !pl.run_t_placed || !(pl.run_t_handcarry & TF_CHEAT) || !(pl.run_t_flags & TF_CHEAT))
		PG_Mark(pl);
};

// One direction: `guest` may use `owner`'s pair from here.
float(entity owner, entity guest) PG_Grant =
{
	local entity prev;
	// First mark the attempt; only then publish collision access to native PMove.
	PG_Mark(guest);
	// A newer offer replaces an older one: one inbound share per player.
	prev = PG_SharedFrom(guest);
	if (prev == owner) return TRUE;
	if (prev) PG_Unshare(prev, guest);
	if (!portalshare(owner, guest, 1)) return FALSE;
	if (owner.pg_wire) owner.pg_wire.SendFlags = 1;
	if (guest.pg_wire) guest.pg_wire.SendFlags = 1;
	PG_ShareState(owner, guest);
	return TRUE;
};

void(entity pl) PG_Drop;
float(entity owner, entity guest) PG_AdmitShare =
{
	if (PG_ShareBlock(owner, guest) != "") return FALSE;
	if (guest.pg_wire && !PG_ShareKeepsGun())
	{
		PG_Mark(guest);
		sprint(guest, PRINT_HIGH, "^7share: this server runs one portal pair per player, so your own portal gun was put away\n");
		PG_Drop(guest);
	}
	if (!PG_Grant(owner, guest)) return FALSE;
	guest.pg_want = owner;
	guest.pg_wantback = FALSE;
	// P2910: both ways. An engine with one pair per player cannot: the owner's own pair is that pair.
	if (PG_ShareKeepsGun())
	{
		owner.pg_want = guest;
		owner.pg_wantback = TRUE;
		if (PG_Equipped(guest)) PG_Grant(guest, owner);
	}
	return TRUE;
};

/*
  P2910: once a frame. A pair of players shares both ways, but a direction can only be up while its owner has the gun
  out, and the return of an own offer only while the player's own gun is out too: put it away and you are out of
  Practice, as before. A direction that ended so, or never began because the other had no gun yet, starts when BOTH have
  their guns out. Never otherwise: it marks the run as Practice, and someone surfing without a gun is not asked again.
*/
void(entity guest) PG_ShareSync =
{
	local entity host, cur;
	host = guest.pg_want;
	if (!host) return;
	cur = PG_SharedFrom(guest);
	if (cur && cur != host) return;
	if (cur == host)
	{
		if (!PG_Equipped(host) || (guest.pg_wantback && !PG_Equipped(guest))) PG_Unshare(host, guest);
		return;
	}
	if (!PG_Equipped(host) || !PG_Equipped(guest) || !PG_ShareKeepsGun()) return;
	if (PG_ShareIneligible(host, TRUE) != "" || PG_ShareIneligible(guest, TRUE) != "") return;
	if (!PG_Grant(host, guest)) { guest.pg_want = world; return; }
	sprint(host, PRINT_HIGH, sprintf("^7share: %s can use your portals too\n", guest.netname));
	sprint(guest, PRINT_HIGH, sprintf("^7share: you can use %s's portals too\n", host.netname));
};

float(entity pl) PG_Allowed =
{
	if (cvar("sv_portalgun_lobbies") == 1 && (!cvar("lobby_enable") || !cvar("lobby_nocollide"))) return FALSE;
	return !pl.run_tas_used && checkextension("FTESURF_PORTAL_PRACTICE2") && checkbuiltin(portalgate) &&
	       checkbuiltin(portalowned) && checkbuiltin(portalpractice) && portalpractice(pl) && run_t_cheatwatch && cvar("run_cheatwatch") &&
	       cvar("pm_physicsmode") == 1 && cvar("pm_sourceversion") >= 6 &&
	       pl.run_inserver &&
	       pl.classname == "player" && !pl.deadflag && pl.health > 0;
};

void(entity pl) PG_Clear =
{
	local entity wire;
	wire = pl.pg_wire;
	if (!wire) return;
	if (wire.pg_blue) remove(wire.pg_blue);
	if (wire.pg_orange) remove(wire.pg_orange);
	wire.pg_blue = wire.pg_orange = world;
	wire.think = __NULL__;
	wire.nextthink = 0;
	wire.pg_shotphase = 0;
	wire.SendFlags = 1;
};

// P2466: drops this player's OWN gun and pair (and so its outbound shares).
// Access to someone else's shared pair survives a respawn or a save load;
// PG_Leave ends it as well.
void(entity pl) PG_Drop =
{
	local entity peer;
	if (!pl.pg_wire && !PG_IsWeapon(pl.weapon)) return;
	PG_CancelShares(pl);
	if (cvar("sv_portalgun_lobbies") == 1)
		for (peer = SV_PlNext(world); peer; peer = SV_PlNext(peer))
			PG_Unshare(pl, peer);
	// P2910: at once, not at PG_ShareSync's next frame: a restart drops the gun and the new attempt must begin clean.
	if (pl.pg_want && pl.pg_wantback) PG_Unshare(pl.pg_want, pl);
	if (cvar("developer")) dprint(sprintf("portalgun: dropped, %g gates were up\n",
		(pl.pg_wire.pg_blue != world) + (pl.pg_wire.pg_orange != world)));
	if (PG_IsWeapon(pl.weapon)) pl.weapon = pl.weaponframe = 0;
	PG_Clear(pl);
	if (pl.pg_wire) remove(pl.pg_wire);
	pl.pg_wire = world;
};

// Leaving the server: the own pair and every share either way.
void(entity pl) PG_Leave =
{
	local entity peer;
	if (cvar("sv_portalgun_lobbies") == 1)
		for (peer = SV_PlNext(world); peer; peer = SV_PlNext(peer))
			if (peer != pl) PG_StopShare(peer, pl);
	pl.pg_want = world;
	PG_Drop(pl);
};

void() PG_Guard =
{
	local entity g, next, pl, wire, host;
	for (pl = SV_PlNext(world); pl; pl = SV_PlNext(pl))
	{
		host = PG_SharedFrom(pl);
		// Only lasting reasons end a guest's access; a death or hold only pauses it.
		if (host && PG_ShareIneligible(pl, FALSE) != "") PG_StopShare(host, pl);
		if (pl.pg_want) PG_ShareSync(pl);
		wire = pl.pg_wire;
		if (!wire) continue;
		if (!PG_IsWeapon(pl.weapon) || !PG_Allowed(pl) || pl.run_pmhold || pl.movetype != MOVETYPE_WALK) PG_Drop(pl);
		else if ((wire.pg_blue && !portalowned(wire.pg_blue, pl)) || (wire.pg_orange && !portalowned(wire.pg_orange, pl)))
			PG_Clear(pl);
		else if ((cvar("sv_portalgun_stage") == 1 || cvar("sv_portalgun_lobbies") == 1) && time >= wire.ltime)
		{
			wire.ltime = time + 0.067;
			wire.SendFlags = 1;
		}
	}
	// Restored gates are not in the engine registry. Sweep orphan records.
	if (time < pg_nextsweep && pg_nextsweep - time <= 1) return;
	pg_nextsweep = time + 1;
	for (g = find(world, classname, "portalgun_gate"); g; g = next)
	{
		next = find(g, classname, "portalgun_gate");
		wire = g.owner.pg_wire;
		if (!wire || (g != wire.pg_blue && g != wire.pg_orange)) remove(g);
	}
};

void(entity p) PG_Write =
{
	WriteByte(MSG_ENTITY, p != world);
	if (!p) return;
	WriteFloat(MSG_ENTITY, p.origin_x);
	WriteFloat(MSG_ENTITY, p.origin_y);
	WriteFloat(MSG_ENTITY, p.origin_z);
	WriteFloat(MSG_ENTITY, p.angles_x);
	WriteFloat(MSG_ENTITY, p.angles_y);
	WriteFloat(MSG_ENTITY, p.angles_z);
};

float(entity to, float flags) PG_Send =
{
	local float cancross, pose, fx, linked;
	local entity blue, orange;
	if (!PG_Allowed(self.owner)) return FALSE;
	cancross = (to == self.owner || PG_SharedFrom(to) == self.owner);
	if (!cancross && cvar("sv_portalgun_stage") != 1 && cvar("sv_portalgun_lobbies") != 1) return FALSE;
	pose = (to == self.owner || checkpvs(to.origin + to.view_ofs, self.owner));
	blue = self.pg_blue;
	orange = self.pg_orange;
	linked = (blue && orange && blue.camera_transform && orange.camera_transform);
	// Spectators get cosmetic portals in their PVS, never remote collision.
	if (!cancross && cvar("sv_portalgun_lobbies") == 1)
	{
		if (blue && !checkpvs(to.origin + to.view_ofs, blue)) blue = world;
		if (orange && !checkpvs(to.origin + to.view_ofs, orange)) orange = world;
	}
	if (!cancross && !pose && !blue && !orange && cvar("sv_portalgun_lobbies") == 1) return FALSE;
	fx = (cancross || pose || (self.pg_orangeshot ? orange : blue));
	WriteByte(MSG_ENTITY, ENTWIRE_TYPED);
	WriteByte(MSG_ENTITY, ENTWIRE_PORTALGUN);
	WriteShort(MSG_ENTITY, num_for_edict(self.owner));
	WriteByte(MSG_ENTITY, self.owner.weapon);
	WriteByte(MSG_ENTITY, cancross);
	// The shelf bit is meaningful only on an admitted, linked pair.
	WriteByte(MSG_ENTITY, (linked && cancross && self.pg_shelf) ? 3 : linked);
	// Do not publish a remote live pose outside its world visibility set.
	if (pose)
	{
		WriteByte(MSG_ENTITY, 1);
		WriteFloat(MSG_ENTITY, self.owner.origin_x);
		WriteFloat(MSG_ENTITY, self.owner.origin_y);
		WriteFloat(MSG_ENTITY, self.owner.origin_z);
		WriteFloat(MSG_ENTITY, self.owner.v_angle_y);
	}
	else WriteByte(MSG_ENTITY, 0);
	PG_Write(blue);
	PG_Write(orange);
	WriteByte(MSG_ENTITY, (cancross || pose) ? self.pg_crossserial : 0);
	WriteShort(MSG_ENTITY, (cancross || pose) ? self.pg_crossslot : 0);
	// PlayerPostThink can run at a command-local time slightly ahead of SendEntity.
	WriteFloat(MSG_ENTITY, max(0, time - self.pg_crosstime));
	WriteByte(MSG_ENTITY, self.pg_serial);
	WriteByte(MSG_ENTITY, fx ? self.pg_shotphase : 0);
	WriteByte(MSG_ENTITY, self.pg_orangeshot);
	WriteByte(MSG_ENTITY, self.pg_placed);
	WriteFloat(MSG_ENTITY, self.pg_flight);
	WriteFloat(MSG_ENTITY, time - self.pg_firetime);
	WriteFloat(MSG_ENTITY, !fx ? 0 : ((pose || cancross) ? self.pg_start_x : self.pg_endpoint_x));
	WriteFloat(MSG_ENTITY, !fx ? 0 : ((pose || cancross) ? self.pg_start_y : self.pg_endpoint_y));
	WriteFloat(MSG_ENTITY, !fx ? 0 : ((pose || cancross) ? self.pg_start_z : self.pg_endpoint_z));
	WriteFloat(MSG_ENTITY, fx ? self.pg_endpoint_x : 0);
	WriteFloat(MSG_ENTITY, fx ? self.pg_endpoint_y : 0);
	WriteFloat(MSG_ENTITY, fx ? self.pg_endpoint_z : 0);
	return TRUE;
};

void(entity p, entity partner) PG_Link =
{
	p.lpd_ok = FALSE;
	// The server world never gets a SOLID_PORTAL from the gun. Only its
	// in-memory registry can admit this aperture to the practice mover.
	p.camera_transform = __NULL__;
	if (FS_PortalSetup(p, partner)) p.camera_transform = PG_MoveTransform;
	setorigin(p, p.origin);
};

// Source SURF_SKY2D | SURF_SKY | SURF_WARP | SURF_TRANS | SURF_TRIGGER | SURF_NODRAW.
#define PG_BAD_SURFACE 0xdei
#define PG_RANGE 32768
#define PG_SHOT_SPEED 36000
#define PG_FLIGHT_MIN 0.022
#define PG_FLIGHT_MAX 0.105

float() PG_WallHit =
{
	return trace_fraction < 1 && !trace_startsolid && !trace_allsolid &&
	       trace_ent == world && !(trace_surfaceflags & PG_BAD_SURFACE) &&
	       !(trace_endcontents & (CONTENTBIT_WATER | CONTENTBIT_SLIME | CONTENTBIT_LAVA | CONTENTBIT_PLAYERCLIP));
};

float(vector p, vector ex, entity door) PG_TooClose =
{
	local vector lo, hi;
	lo = door.absmin - ex;
	hi = door.absmax + ex;
	return p_x >= lo_x && p_x <= hi_x && p_y >= lo_y && p_y <= hi_y && p_z >= lo_z && p_z <= hi_z;
};

float(string why) PG_Reject =
{
	if (cvar("developer"))
		dprint(sprintf("portalgun reject %s: hit %v normal %v ent %s fraction %g solid %g/%g\n",
			why, trace_endpos, trace_plane_normal, trace_ent.classname,
			trace_fraction, trace_startsolid, trace_allsolid));
	return FALSE;
};

#define PG_SHIFT 72             // how far a shot near an edge may move its portal
#define PG_SHIFTSTEP 8

float pg_quiet;                 // the search for a spot tries many

float(string why) PG_Unfit = { return pg_quiet ? FALSE : PG_Reject(why); };

// Whether a portal centred here fits.  A shot, a shifted shot and the shot's landing all ask this.
float(vector center, vector normal, vector right, vector up, float plane, entity pl, entity partner) PG_Fits =
{
	local vector at, ex, clearance, hull;
	local float x, y, support, halfheight;
	local entity d;

	// P2911: never over another portal: the map's, your other one, or anyone else's. First, as it costs no trace.
	// Check overlap on the supporting surface, not the hull-contact plane.
	ex = FS_PortalExtent(normal, right, up, PG_HW, PG_HH) + '1 1 1';
	if (partner)
	if (PG_TooClose(center, ex, partner)) return PG_Unfit("pair overlap");
	for (d = SV_PlNext(world); d; d = SV_PlNext(d))
		if (d != pl)
		if (d.pg_wire)
		{
			if (d.pg_wire.pg_blue) if (PG_TooClose(center, ex, d.pg_wire.pg_blue)) return PG_Unfit("player portal overlap");
			if (d.pg_wire.pg_orange) if (PG_TooClose(center, ex, d.pg_wire.pg_orange)) return PG_Unfit("player portal overlap");
		}
	for (d = find(world, classname, "linked_portal_door"); d; d = find(d, classname, "linked_portal_door"))
		if (d.lpd_ok)
		if (PG_TooClose(center, ex, d)) return PG_Unfit("map portal overlap");

	for (y = -2; y <= 2; ++y)
	for (x = -2; x <= 2; ++x)
	{
		at = center + right * (x * PG_HW * 0.5) + up * (y * PG_HH * 0.5);
		traceline(at + normal * 4, at - normal * 4, MOVE_NORMAL, pl);
		if (!PG_WallHit() || trace_plane_normal * normal < 0.9999 || fabs(trace_plane_dist - plane) > 0.0625)
			return PG_Unfit("aperture");
	}
	// Check that an upright Source hull has room just outside the wall.
	halfheight = cvar("pm_standheight") * 0.5;
	if (halfheight <= 0) halfheight = 31;
	hull = [16, 16, halfheight];
	support = PG_HullSupport(normal);
	for (y = -1; y <= 1; ++y)
	for (x = -1; x <= 1; ++x)
	{
		clearance = center + right * (x * PG_HW * 0.45) + up * (y * PG_HH * 0.45) + normal * (support + PG_EXIT_MARGIN);
		tracebox(clearance, -hull, hull, clearance + normal * 8, MOVE_NORMAL, pl);
		if (trace_startsolid || trace_allsolid || trace_fraction < 1) return PG_Unfit("exit clearance");
	}
	return TRUE;
};

// A walk-height wall shot should line up with the floor, rather than
// baking a few units of aiming error into a different-height landing.
// Keep deliberate high shots, non-flat floors and other surfaces as aimed.
// P2466: the native throat's floor is PG_HH + 8 below the centre (pmovetst.c
// PM_ContactBoxHeight). A shot aimed lower than walk height used to be pushed
// up only until it fitted (PG_Shift), leaving that floor up to 8 units under
// the room's: a step down halfway through, and a reverse crossing that landed
// in the floor and was ejected 18 units. Any lower shot now rises to the floor.
#define PG_WALK_SNAP 9
vector(vector center, vector normal, vector right, vector up, float plane, entity pl, entity partner) PG_WalkAlign =
{
	local vector at, aligned;
	local float fits;
	if (max(fabs(normal_x), fabs(normal_y)) <= 0.99999) return center;
	at = center + normal * (PG_HullSupport(normal) + PG_EXIT_MARGIN);
	traceline(at, at - '0 0 1' * (PG_HH + 8 + PG_WALK_SNAP), MOVE_NORMAL, pl);
	if (!PG_WallHit() || trace_plane_normal_z < 0.9999) return center;
	aligned = center;
	aligned_z = trace_endpos_z + PG_HH + 8;
	// The trace bounds a lowering to PG_WALK_SNAP; a raise has no aiming limit.
	if (center_z - aligned_z > PG_WALK_SNAP) return center;
	pg_quiet = TRUE;
	fits = PG_Fits(aligned, normal, right, up, plane, pl, partner);
	pg_quiet = FALSE;
	return fits ? aligned : center;
};

// The nearest spot on the same surface that fits, or '0 0 0' (pg_shifted FALSE): rings outward, then back toward the aim.
float pg_shifted;
vector(vector center, vector normal, vector right, vector up, float plane, entity pl, entity partner) PG_Shift =
{
	local float d, a, lo, hi, mid;
	local vector dir, best;

	pg_shifted = FALSE;
	best = '0 0 0';
	pg_quiet = TRUE;
	for (d = PG_SHIFTSTEP; d <= PG_SHIFT && !pg_shifted; d = d + PG_SHIFTSTEP)
	for (a = 0; a < 16 && !pg_shifted; ++a)
	{
		dir = right * cos(a * 0.3926991) + up * sin(a * 0.3926991);
		if (PG_Fits(center + dir * d, normal, right, up, plane, pl, partner))
		{
			lo = d - PG_SHIFTSTEP;
			hi = d;
			while (hi - lo > 0.25)
			{
				mid = (lo + hi) * 0.5;
				if (PG_Fits(center + dir * mid, normal, right, up, plane, pl, partner))
					hi = mid;
				else
					lo = mid;
			}
			best = center + dir * hi;
			pg_shifted = TRUE;
		}
	}
	pg_quiet = FALSE;
	return best;
};

float(entity wire, float commit) PG_PlaceTry =
{
	local vector aim, normal, center, up, ang, right, at, ex;
	local float plane;
	local entity p, partner, pl;

	pl = wire.owner;
	aim = wire.pg_aim;
	at = wire.pg_start;
	traceline(at, at + aim * PG_RANGE, MOVE_NORMAL, pl);
	if (!commit) wire.pg_endpoint = trace_endpos;
	if (!PG_WallHit()) return PG_Reject("aim");
	normal = trace_plane_normal;
	if (normal * aim > -0.01) return FALSE;
	plane = trace_plane_dist;
	center = trace_endpos + normal * (plane - trace_endpos * normal);
	up = '0 0 1' - normal * normal_z;
	if (vlen(up) < 0.01)
		up = aim - normal * (aim * normal);
	if (vlen(up) < 0.01)
	{
		makevectors([0, wire.angles_y, 0]);
		up = v_forward;
	}
	ang = vectoangles(normal, normalize(up));
	ang_x = -ang_x; // vectoangles returns model pitch; makevectors expects view pitch
	makevectors(ang);
	right = v_right;
	up = v_up;
	if (v_forward * normal < 0.9999) return PG_Reject("basis");
	ex = FS_PortalExtent(normal, right, up, PG_HW, PG_HH) + '1 1 1';
	partner = wire.pg_orangeshot ? wire.pg_blue : wire.pg_orange;
	if (commit)
	{	// where the shot was launched at, never a new search
		at = wire.pg_endpoint - center;
		if (fabs(at * normal) > 0.125 || vlen(at) > PG_SHIFT + PG_HH + 8.5) return PG_Reject("surface moved");
		center = wire.pg_endpoint;
		if (!PG_Fits(center, normal, right, up, plane, pl, partner)) return FALSE;
	}
	else
	{
		center = PG_WalkAlign(center, normal, right, up, plane, pl, partner);
		if (!PG_Fits(center, normal, right, up, plane, pl, partner))
		{
			at = PG_Shift(center, normal, right, up, plane, pl, partner);
			if (!pg_shifted) return FALSE;
			// The nearest fit can stop just above the floor: walk height again.
			center = PG_WalkAlign(at, normal, right, up, plane, pl, partner);
		}
		wire.pg_endpoint = center;
		return TRUE;
	}
	p = wire.pg_orangeshot ? wire.pg_orange : wire.pg_blue;
	if (!p)
	{
		p = spawn();
		if (!portalgate(p, pl))
		{	// the engine's answer is the one that counts; never leave a portal up that it will not use
			remove(p);
			sprint(pl, PRINT_HIGH, "Portal gun: the engine refused the gate or the staging gate limit was reached.\n");
			return PG_Reject("engine refused");
		}
		p.owner = pl;
		p.classname = "portalgun_gate";
		if (wire.pg_orangeshot) wire.pg_orange = p;
		else wire.pg_blue = p;
	}
	p.angles = ang;
	p.lpd_fa = normal;
	p.pg_shelf = wire.pg_shelf;
	p.lpd_hw = PG_HW;
	p.lpd_hh = PG_HH;
	setsize(p, -ex, ex);
	p.origin = center;
	PG_Mark(pl);
	PG_Link(p, partner);
	if (partner) PG_Link(partner, p);
	wire.SendFlags = 1;
	return TRUE;
};

void() PG_Impact =
{
	if (self.owner.pg_wire != self || !PG_Allowed(self.owner)) return;
	if (self.pg_placed) self.pg_placed = PG_PlaceTry(self, TRUE);
	self.pg_shotphase = 2;
	self.SendFlags = 1;
	if (cvar("developer")) dprint(sprintf("portalgun impact: serial %g orange %g placed %g elapsed %.3f\n",
		self.pg_serial, self.pg_orangeshot, self.pg_placed, time - self.pg_firetime));
};

void(entity pl) PG_Input =
{
	local float primary, secondary, placed;
	local entity wire;
	if (!PG_Allowed(pl)) { PG_Drop(pl); return; }
	primary = (pl.button0 && !pl.pg_primary);       // = binds tighter than &&
	secondary = (pl.button3 && !pl.pg_secondary);
	pl.pg_primary = pl.button0;
	pl.pg_secondary = pl.button3;
	if ((!primary && !secondary) || time < pl.pg_nextshot || pl.run_pmhold || pl.movetype != MOVETYPE_WALK)
		return;
	wire = pl.pg_wire;
	if (!wire) return;
	makevectors(pl.v_angle);
	wire.angles = pl.v_angle;
	wire.pg_aim = v_forward;
	wire.pg_start = pl.origin + pl.view_ofs;
	wire.pg_orangeshot = secondary;
	wire.pg_serial = 1 + (wire.pg_serial % 255);
	placed = wire.pg_placed = PG_PlaceTry(wire, FALSE);
	wire.pg_firetime = time;
	wire.pg_flight = bound(PG_FLIGHT_MIN, vlen(wire.pg_endpoint - wire.pg_start) / PG_SHOT_SPEED, PG_FLIGHT_MAX);
	wire.pg_shotphase = 1;
	wire.SendFlags = 1;
	wire.think = PG_Impact;
	wire.nextthink = time + wire.pg_flight;
	if (cvar("developer")) dprint(sprintf("portalgun launch: serial %g orange %g flight %.3f distance %.1f\n",
		wire.pg_serial, secondary, wire.pg_flight, vlen(wire.pg_endpoint - wire.pg_start)));
	pl.vbsp_weaponmode = secondary;
	SV_WeaponEvent(pl, placed ? FS_WEV_FIRE : FS_WEV_ALT);
	pl.pg_nextshot = time + 0.35;
	if (!placed) sprint(pl, PRINT_HIGH, "Portal gun: the aperture does not fit here.\n");
};

void(entity pl) PG_Info =
{
	local entity wire, p;
	wire = pl.pg_wire;
	if (wire)
	{
		p = wire.pg_blue;
		if (p) sprint(pl, PRINT_HIGH, sprintf("portalgun blue: %v normal %v linked %g\n", p.origin, p.lpd_fa, p.lpd_ok));
		p = wire.pg_orange;
		if (p) sprint(pl, PRINT_HIGH, sprintf("portalgun orange: %v normal %v linked %g\n", p.origin, p.lpd_fa, p.lpd_ok));
	}
	sprint(pl, PRINT_HIGH, sprintf("portalgun player: %v velocity %v crossings %g last-exit-velocity %v\n", pl.origin, pl.velocity, pl.run_portalx, pl.run_portalvel));
	if (cvar("developer"))
	{
		sprint(pl, PRINT_HIGH, sprintf("portalgun events: native %g seen %g serial %g\n", pl.pg_moveevents, pl.pg_seenevent, wire.pg_crossserial));
		sprint(pl, PRINT_HIGH, sprintf("portalgun session: equipped %g from %g\n", wire != world, num_for_edict(PG_SharedFrom(pl))));
	}
	sprint(pl, PRINT_HIGH, sprintf("portalgun attempt: marked %g run-practice %g stage-practice %g\n",
		pl.run_t_pgused != 0, pl.run_t_dirty != 0, pl.run_st_dirty != 0));
};

void(entity pl, string mode) PG_Floor =
{
	local entity wire;
	wire = pl.pg_wire;
	if (!wire || !PG_IsWeapon(pl.weapon) || !PG_Allowed(pl)) return;
	if (!strcmp(mode, "0") || !strcmp(mode, "1"))
	{
		wire.pg_shelf = stof(mode);
		if (wire.pg_blue) wire.pg_blue.pg_shelf = wire.pg_shelf;
		if (wire.pg_orange) wire.pg_orange.pg_shelf = wire.pg_shelf;
		wire.SendFlags = 1;
	}
	sprint(pl, PRINT_HIGH, wire.pg_shelf ? "Portal rim: solid floor and sides.\n" : "Portal rim: eject.\n");
};

void(entity pl, float kind) PG_Equip =
{
	if (!checkextension("FTESURF_PORTAL_PRACTICE2"))
	{
		sprint(pl, PRINT_HIGH, "Portal gun requires a server engine with portal Practice support.\n");
		return;
	}
	if (!PG_Allowed(pl))
	{
		sprint(pl, PRINT_HIGH, "Portal gun: join an active Source run locally or in a lobby with portal Practice enabled.\n");
		return;
	}
	if (pl.run_pmhold || pl.movetype != MOVETYPE_WALK)
	{
		sprint(pl, PRINT_HIGH, "Portal gun: return to normal movement to equip it.\n");
		return;
	}
	if (pl.weapon == kind)
	{
		sprint(pl, PRINT_HIGH, "Portal gun is already equipped (Practice).\n");
		return;
	}
	// P2466: newer engines keep shared portals working beside your own pair;
	// older ones admit one pair per player, so equipping leaves the share.
	if (PG_SharedFrom(pl) && !PG_ShareKeepsGun())
		PG_Unshare(PG_SharedFrom(pl), pl);
	PG_Mark(pl);
	if (!pl.pg_wire)
	{
		pl.pg_wire = spawn();
		pl.pg_wire.owner = pl;
		pl.pg_wire.pg_shelf = TRUE;
		pl.pg_wire.SendEntity = PG_Send;
		pl.pg_wire.pvsflags = PVSF_IGNOREPVS;
	}
	pl.pg_wire.SendFlags = 1;
	pl.weapon = kind;
	pl.weaponframe = pl.vbsp_weaponmode = pl.vbsp_burstleft = pl.vbsp_burstat = 0;
	pl.pg_primary = pl.button0;
	pl.pg_secondary = pl.button3;
	pl.pg_nextshot = time + 0.75;
	sprint(pl, PRINT_HIGH, "Portal gun (Practice): attack = blue, attack2 = orange, portalgun_clear = clear. portalgun_floor 1 = solid rim, 0 = eject.\n");
	if (cvar("sv_portalgun_lobbies") == 1)
		sprint(pl, PRINT_HIGH, "Look at a player and use Share (F by default): you then use each other's portals.\n");
};
