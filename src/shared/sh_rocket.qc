// The rocket launcher (Lex, 22 Dec 2026): Quake's own numbers, id1 weapons.qc W_FireRocket /
// T_MissileTouch and combat.qc T_RadiusDamage / T_Damage / CanDamage. One ruleset for every look
// (cl_rocket_style): the server's rockets and the client's prediction of its own both read these.
#define FS_WEAPON_ROCKET 7
#define RK_SPEED 1000                   // u/s: one unit a millisecond, so a flight's length in units is its time in ms
#define RK_REFIRE 800                   // ms of the shooter's commands: attack_finished = time + 0.8
#define RK_LIFE 5000                    // ms (and units): nextthink = time + 5, SUB_Remove
#define RK_DAMAGE 120                   // T_RadiusDamage(self, self.owner, 120, other)
#define RK_DIRECT 100                   // + random() * 20 to the body it hits
#define RK_KNOCK 8                      // T_Damage: velocity += dir * damage * 8
#define RK_FEET_ORG 24                  // a Quake player's origin above its feet (mins -24)...
#define RK_FEET_MID 28                  // ...and its box centre, so heights come out as Quake's
#define RK_MAX 6                        // in the air per player (8 would need 0.8 s x 6.4 of flight)
#define RK_MASK (CONTENTBIT_SOLID | 0x00000002i | CONTENTBIT_MONSTERCLIP)     // as a baseball: grates stop it, player clip does not
#define RK_FLY 1
#define RK_BOOM 2
#define RK_GONE 3                       // into the sky: Quake removes it without a blast
#define RK_BOOM_DIRECT 1                // the boom's flag byte: it hit a body

// W_FireRocket: origin + v_forward*8 + '0 0 16', and a Quake eye is origin + 22.
vector(vector eye, vector ang) RK_Start =
{
	makevectors(ang);
	return eye + v_forward * 8 - '0 0 6';
};

// T_RadiusDamage then T_Damage for one body: points = 120 - half the distance to its centre, halved
// for the shooter, and velocity += normalize(origin - blast) * points * 8. P2919 (Lex: "does the ducked give you extra
// distance"): ducked, your own blast pushes 82/55 as hard, TF2's rule for a crouched body; anybody else's stays Quake's.
#define RK_DUCKPUSH (82 / 55)
vector(vector boom, vector feet, float own, float ducked) RK_Knock =
{
	local float pts;
	pts = RK_DAMAGE - 0.5 * vlen(boom - (feet + [0, 0, RK_FEET_MID]));
	if (pts <= 0) return '0 0 0';
	if (own) pts = pts * (ducked ? 0.5 * RK_DUCKPUSH : 0.5);
	return normalize(feet + [0, 0, RK_FEET_ORG] - boom) * pts * RK_KNOCK;
};

// P2916 (Lex: "can't make the first jump which should be easy to clear"): a rocket jump map (jump_*, rj_*) is built for
// TF2's push, two to three times Quake's. There the shooter's own blast is TF2's stock launcher on a soldier
// (numbers from the public source-sdk-2013): 90 damage falling to half at
// 121 units from the body's middle or feet; 0.6 of it but twice the force in the air; TF2's hulls, 82 high, 62
// ducked and counted as 55; no more than 1000. The flight, the refire and everybody else's blast stay as they are.
#define RK_TFKEY "fs_rjmap"             // serverinfo: 1 on such a map
#define RK_TFDAMAGE 90
#define RK_TFRADIUS 121
#define RK_TFCAP 1000
float(string map) RK_TFMapName = { return (!strncasecmp(map, "jump_", 5) || !strncasecmp(map, "rj_", 3)); };
vector(vector boom, vector feet, float ducked, float ground) RK_KnockTF =
{
	local vector mid, n;
	local float d, pts;
	mid = feet + [0, 0, ducked ? 31 : 41];
	n = [bound(feet_x - 24, boom_x, feet_x + 24), bound(feet_y - 24, boom_y, feet_y + 24), bound(feet_z, boom_z, feet_z + (ducked ? 62 : 82))];
	if (vlen(boom - n) > RK_TFRADIUS) return '0 0 0';
	d = min(vlen(boom - mid), vlen(boom - feet));
	pts = RK_TFDAMAGE * (1 - 0.5 * bound(0, d / RK_TFRADIUS, 1));
	pts *= ground ? 5 : 6;                  // x5, or 0.6 x10
	if (ducked) pts *= RK_DUCKPUSH;
	return normalize(mid - boom + '0 0 10') * min(pts, RK_TFCAP);
};

// CanDamage: the blast sees the body's origin, or a point 15 units out on a diagonal. The server
// traces MOVE_NOMONSTERS; the client the world alone (MOVE_OTHERONLY at world), as its own entities
// can be solid where the server's are not.
float(vector boom, vector feet, entity ignore, float mv) RK_Sees =
{
	local vector o;
	o = feet + [0, 0, RK_FEET_ORG];
	traceline(boom, o, mv, ignore); if (trace_fraction == 1) return TRUE;
	traceline(boom, o + '15 15 0', mv, ignore); if (trace_fraction == 1) return TRUE;
	traceline(boom, o + '-15 -15 0', mv, ignore); if (trace_fraction == 1) return TRUE;
	traceline(boom, o + '-15 15 0', mv, ignore); if (trace_fraction == 1) return TRUE;
	traceline(boom, o + '15 -15 0', mv, ignore); if (trace_fraction == 1) return TRUE;
	return FALSE;
};

// Where segment a->b first enters the box, as a fraction of it; 2 when it misses (slab test).
float(vector a, vector b, vector bmin, vector bmax) RK_SegBox =
{
	local float t0, t1, i, s, e, lo, hi, ta, tb, t;
	t0 = 0; t1 = 1;
	for (i = 0; i < 3; i += 1)
	{
		if (i == 0) { s = a_x; e = b_x; lo = bmin_x; hi = bmax_x; }
		else if (i == 1) { s = a_y; e = b_y; lo = bmin_y; hi = bmax_y; }
		else { s = a_z; e = b_z; lo = bmin_z; hi = bmax_z; }
		if (fabs(e - s) < 0.0001)
		{
			if (s < lo || s > hi) return 2;
			continue;
		}
		ta = (lo - s) / (e - s);
		tb = (hi - s) / (e - s);
		if (ta > tb) { t = ta; ta = tb; tb = t; }
		t0 = max(t0, ta);
		t1 = min(t1, tb);
		if (t0 > t1) return 2;
	}
	return t0;
};
