/*
  Lex 23 Dec ("allow the stick/bat/lance to hit physics props that have physics"). Included by sv_player.qc before
  sv_stick.qc, whose Stick_WorldTouch calls PP_Hit.

  SV_SpawnProp makes every prop a static solid. A swing makes a prop_physics one rigid box of its model's bounds,
  stepped here: gravity, eight corners against the world, bounce and friction, then rest. It is not solid while it
  moves (players' prediction would fight it) and solid again at rest once nobody stands in it.
  Only where the map may change (SV_BreakableBreakThen's rule: a local game, or Battle/Bomb Surf, whose rounds put
  the props back): on a ranked lobby a moved solid would break the physent digest and other players' routes.
*/
#define PP_DT 0.01
#define PP_BOUNCE 0.35
#define PP_GRIP 0.6
#define PP_SPINMAX 11
#define PP_ROUNDS 6
#define PP_STILL 0.4
#define PP_MOVING 1             // pp_state; 0 is as spawned
#define PP_WAITS 2              // at rest, someone in it: not solid yet
#define PP_RESTS 3
.float pp_state, pp_solid0, pp_k2, pp_hitat, pp_quiet, pp_next, pp_debt, pp_cueat;
.vector pp_org0, pp_ang0, pp_c, pp_half;        // as spawned; the box's middle in model space, its half size
.vector pp_x, pp_v, pp_w, pp_f, pp_l, pp_u;     // middle, velocity, spin (world, rad/s), axes
.vector pp_rx, pp_rf, pp_ru;                    // where it was when it last moved to speak of
entity pp_head;                 // the props off their spots, by .pp_chain
.entity pp_chain;
void(entity p, vector at, vector n) Stick_WallCue;

float() PP_On = { return vbsp_mapedit_ok || Battle_BreaksOn(); };
float(entity e) PP_Is =
{
	if (substring(e.classname, 0, 12) != "prop_physics" && e.classname != "simple_physics_prop") return FALSE;
	return !(e.spawnflags & 8) && !e.vbsp_sp_motored && !e.vbsp_sp_kind && (e.solid != SOLID_NOT || e.pp_state);     // 8: motion disabled
};

// Its box now: from its entity until the first hit, then the simulation's own.
void(entity e) PP_Frame3 =
{
	if (e.pp_state) return;
	SV_SpBasis(e.angles);
	e.pp_f = vbsp_sp_bf; e.pp_l = vbsp_sp_bl; e.pp_u = vbsp_sp_bu;
	e.pp_c = (e.mins + e.maxs) * 0.5;
	e.pp_half = (e.maxs - e.mins) * 0.5;
	e.pp_x = e.origin + e.pp_f * e.pp_c_x + e.pp_l * e.pp_c_y + e.pp_u * e.pp_c_z;
};
vector(entity e, vector v) PP_Local = { return [v * e.pp_f, v * e.pp_l, v * e.pp_u]; };

void(entity e) PP_Place =
{
	e.angles = SV_SpAngles(e.pp_f, e.pp_l, e.pp_u);
	setorigin(e, e.pp_x - e.pp_f * e.pp_c_x - e.pp_l * e.pp_c_y - e.pp_u * e.pp_c_z);
};

void(entity e) PP_Home =
{
	if (!e.pp_state) return;
	e.pp_state = 0;
	e.solid = e.pp_solid0;
	e.angles = e.pp_ang0;
	setorigin(e, e.pp_org0);
};
// Battle_BreaksMend's: a new round finds every prop where the map put it.
void() PP_HomeAll =
{
	local entity e;
	for (e = pp_head; e; e = e.pp_chain) if (!wasfreed(e)) PP_Home(e);
	pp_head = world;
};

// Knocked at `at` with `push` (units a second, sv_stick.qc's for a body): a larger box takes less of it.
void(entity e, vector at, vector push) PP_Hit =
{
	local vector spin;
	PP_Frame3(e);
	if (!e.pp_state)
	{
		e.pp_org0 = e.origin; e.pp_ang0 = e.angles; e.pp_solid0 = e.solid;
		e.pp_v = e.pp_w = '0 0 0';
		e.pp_k2 = max(16, (e.pp_half * e.pp_half) * 0.2222);         // a box's mean radius of gyration, squared
		e.hitcontentsmaski = BTL_BALLMASK;
		e.pp_chain = pp_head;
		pp_head = e;
	}
	push *= bound(0.3, pow(60000 / max(1, 8 * e.pp_half_x * e.pp_half_y * e.pp_half_z), 0.3333), 1);
	e.pp_v = e.pp_v * 0.5 + push;
	spin = e.pp_w * 0.5 + crossproduct(at - e.pp_x, push) * (0.6 / e.pp_k2);
	if (vlen(spin) > PP_SPINMAX) spin = normalize(spin) * PP_SPINMAX;
	e.pp_w = spin;
	e.pp_state = PP_MOVING;
	e.pp_hitat = time;
	e.pp_quiet = e.pp_debt = 0;
	e.solid = SOLID_NOT;
	PP_Place(e);
	if (cvar("developer") >= 2) print(sprintf("props: %s %g knocked at %v by %v, box %v\n", e.classname, num_for_edict(e), at, push, e.pp_half * 2));
};

vector(vector a, vector axis, float s, float c) PP_Turn = { return a * c + crossproduct(axis, a) * s + axis * ((axis * a) * (1 - c)); };

// The step's contacts: from the middle, the surface's normal, the bounce it asks for, impulse so far (out, and along it).
vector pp_cr[8], pp_cn[8], pp_cf[8];
float pp_cb[8], pp_cj[8];

// One step. The corners past a surface are its contacts; PP_ROUNDS passes share the impulses out between them (one pass
// left a small prop buzzing on its corners and creeping down slopes). Then the box is moved out.
void(entity e, float dt, float grav) PP_Step =
{
	local float i, k, j, vn, hits, a, it;
	local vector r, n, v, t, out, was, h;
	e.pp_v_z -= grav * dt;
	was = e.pp_x;
	k = min(3, 0.7 * min(e.pp_half_x, min(e.pp_half_y, e.pp_half_z)));       // the middle's own probe, thinner than a plank
	h = [k, k, k];
	tracebox(was, -h, h, was + e.pp_v * dt, MOVE_NOMONSTERS | 512 /* MOVE_HITPROPS */, e);
	if (trace_startsolid) e.pp_x = was + e.pp_v * dt;
	else e.pp_x = trace_endpos;
	a = vlen(e.pp_w);
	if (a > 0.01)
	{
		t = e.pp_w * (1 / a);
		k = sin(a * dt); j = cos(a * dt);
		e.pp_f = normalize(PP_Turn(e.pp_f, t, k, j));
		e.pp_l = PP_Turn(e.pp_l, t, k, j);
		e.pp_l = normalize(e.pp_l - e.pp_f * (e.pp_l * e.pp_f));
		e.pp_u = crossproduct(e.pp_f, e.pp_l);
	}
	hits = 0;
	out = '0 0 0';
	for (i = 0; i < 8; i += 1)
	{
		r = e.pp_f * ((i & 1) ? e.pp_half_x : -e.pp_half_x) + e.pp_l * ((i & 2) ? e.pp_half_y : -e.pp_half_y) + e.pp_u * ((i & 4) ? e.pp_half_z : -e.pp_half_z);
		traceline(e.pp_x, e.pp_x + r, MOVE_NOMONSTERS | 512, e);
		if (trace_startsolid || trace_fraction >= 1) continue;
		n = trace_plane_normal;
		k = (trace_endpos - e.pp_x - r) * n - out * n;          // how far out, less what is done already
		if (k > 0) out += n * k;
		vn = (e.pp_v + crossproduct(e.pp_w, r)) * n;
		pp_cr[hits] = r; pp_cn[hits] = n; pp_cf[hits] = '0 0 0'; pp_cj[hits] = 0;
		pp_cb[hits] = (vn < -60) ? -PP_BOUNCE * vn : 0;
		hits += 1;
		if (vn < -140) if (time >= e.pp_cueat)
		{
			e.pp_cueat = time + 0.12;
			Stick_WallCue(e, trace_endpos, n);
		}
	}
	for (it = 0; it < PP_ROUNDS; it += 1)
		for (i = 0; i < hits; i += 1)
		{
			r = pp_cr[i]; n = pp_cn[i];
			t = crossproduct(r, n);
			vn = (e.pp_v + crossproduct(e.pp_w, r)) * n;
			j = max(0, pp_cj[i] + (pp_cb[i] - vn) / (1 + (t * t) / e.pp_k2)) - pp_cj[i];
			pp_cj[i] += j;
			e.pp_v += n * j;
			e.pp_w += t * (j / e.pp_k2);
			v = e.pp_v + crossproduct(e.pp_w, r);        // friction, up to PP_GRIP of the push out
			v -= n * (v * n);
			k = vlen(v);
			if (k < 0.01) continue;
			t = crossproduct(r, v * (1 / k));
			v = pp_cf[i] - v * (1 / (1 + (t * t) / e.pp_k2));
			k = vlen(v);
			if (k > PP_GRIP * pp_cj[i]) v *= PP_GRIP * pp_cj[i] / k;
			t = v - pp_cf[i];
			pp_cf[i] = v;
			e.pp_v += t;
			e.pp_w += crossproduct(r, t) * (1 / e.pp_k2);
		}
	e.pp_x += out * 0.8;
	e.pp_v *= 1 - 0.1 * dt;
	e.pp_w *= 1 - (hits ? 2.5 : 0.4) * dt;
	if (vlen(e.pp_w) > PP_SPINMAX * 1.4) e.pp_w = normalize(e.pp_w) * (PP_SPINMAX * 1.4);
	// at rest: hardly moved or turned for PP_STILL seconds (nothing in the air stays inside a unit that long)
	if (vlen(e.pp_x - e.pp_rx) > 1 || vlen(e.pp_f - e.pp_rf) > 0.03 || vlen(e.pp_u - e.pp_ru) > 0.03)
	{
		e.pp_rx = e.pp_x; e.pp_rf = e.pp_f; e.pp_ru = e.pp_u;
		e.pp_quiet = 0;
	}
	else e.pp_quiet += dt;
};

// Someone's hull in its box (the world box round it).
float(entity e) PP_Occupied =
{
	local entity p;
	local float i;
	local vector ext, d, h;
	ext = [fabs(e.pp_f_x) * e.pp_half_x + fabs(e.pp_l_x) * e.pp_half_y + fabs(e.pp_u_x) * e.pp_half_z,
	       fabs(e.pp_f_y) * e.pp_half_x + fabs(e.pp_l_y) * e.pp_half_y + fabs(e.pp_u_y) * e.pp_half_z,
	       fabs(e.pp_f_z) * e.pp_half_x + fabs(e.pp_l_z) * e.pp_half_y + fabs(e.pp_u_z) * e.pp_half_z] + '4 4 4';
	for (i = 1; i <= QP_NET_SLOTS; i += 1)
	{
		p = edict_num(i);
		if (!p.run_inserver) continue;
		d = p.origin + (p.mins + p.maxs) * 0.5 - e.pp_x;
		h = (p.maxs - p.mins) * 0.5 + ext;
		if (fabs(d_x) < h_x && fabs(d_y) < h_y && fabs(d_z) < h_z) return TRUE;
	}
	return FALSE;
};

// StartFrame's, after the swings.
void() PP_Frame =
{
	local entity e;
	local float grav;
	if (!pp_head) return;
	grav = cvar("sv_gravity");
	for (e = pp_head; e; e = e.pp_chain)
	{
		if (wasfreed(e)) { pp_head = world; return; }        // killed by the map
		if (e.pp_state == PP_MOVING)
		{
			for (e.pp_debt = min(0.05, e.pp_debt + frametime); e.pp_debt >= PP_DT; e.pp_debt -= PP_DT) PP_Step(e, PP_DT, grav);
			PP_Place(e);
			if (e.pp_x_z < world.mins_z - 512 || vlen(e.pp_x) > 60000)
			{	// out of the map: back where it was, once nobody is there
				e.pp_x += e.pp_org0 - e.origin;
				e.pp_state = PP_WAITS;
				PP_Place(e);
				continue;
			}
			if (e.pp_quiet < PP_STILL && time - e.pp_hitat < 20) continue;
			e.pp_state = PP_WAITS;
			e.pp_next = time;
			if (cvar("developer") >= 2) print(sprintf("props: %g at rest at %v after %.2f s\n", num_for_edict(e), e.origin, time - e.pp_hitat));
		}
		if (e.pp_state == PP_WAITS) if (time >= e.pp_next)
		{
			e.pp_next = time + 0.25;
			if (PP_Occupied(e)) continue;
			e.pp_state = PP_RESTS;
			e.solid = e.pp_solid0;
			setorigin(e, e.origin);
		}
	}
};
