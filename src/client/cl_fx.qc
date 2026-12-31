/*
  cl_fx.qc -- P1430: look-only effects drawn from the entity lump, switched and fired by the server.

  Arcs: point_tesla (a coil: a bunch of arcs to all sides) and env_beam with no LightningEnd (one arc between walls,
  or from its start to a wall).  Where a strike goes is cl_bolts.qc's (Patch 3049).  An arc is FX_SEGS jittered
  segments, one shape for its life, additive, at full brightness to the end; a coil's runs out to one unit.  A
  constant env_beam (life 0) with no end draws nothing.

  State: ENTWIRE_FXSTATE (sv_entities.qc SV_FxSend) carries class, origin, name, on and an event count;
  a tesla sparks once per new event and on its own interval while on.  env_beam arcs ride the laser wire
  (Laser_Net forwards here).
*/

#define FX_MAX        512       // arc sources a map
#define ARC_MAX       384       // live arcs
#define FX_SEGS       10
#define FX_MINI       0.015     // the shortest restrike: one server tick (StrikeTime < 0 makes it 0)
#define FX_FAR        6000      // a source farther than this (past its radius) does not spark
#define FX_CLS_BEAMARC 2        // client-only (sh_defs.qc has the wire's classes)

float  *fx_cls;
vector *fx_org;
float  *fx_rad;
vector *fx_col;
float  *fx_mat;
float  *fx_w0;
float  *fx_w1;
float  *fx_l0;
float  *fx_l1;
float  *fx_i0;
float  *fx_i1;
float  *fx_b0;
float  *fx_b1;
float  *fx_amp;
float  *fx_on;
float  *fx_next;
float  *fx_tnc;
vector *fx_korg;                // the entity's own origin, what the nets match

vector *arc_s;
vector *arc_e;
float  *arc_w;
vector *arc_col;
float  *arc_mat;
float  *arc_t0;
float  *arc_life;
float  *arc_amp;
float  *arc_seed;               // the arc's one jitter shape
float  *arc_taper;              // 1: to one unit at the far end (tesla); 0: constant (env_beam)
float  *arc_src;                // its source
float  arc_n;                   // ring cursor
// Patch 2759: a source outside the view's PVS keeps sparking (its arcs are there when it comes into view) but draws
// none: bhop_anomalous' three sources hold 100 arcs of ten quads, drawn through every wall between.
entity *fx_probe;               // linked over all its arcs can reach, for Scene_InPVS
float  *fx_seenat;              // the cltime fx_seen is of
float  *fx_seen;

void() Fx_Alloc =
{
	if (fx_cls)
		return;
	fx_cls = memalloc(sizeof(float) * FX_MAX);
	fx_org = memalloc(sizeof(vector) * FX_MAX);
	fx_rad = memalloc(sizeof(float) * FX_MAX);
	fx_col = memalloc(sizeof(vector) * FX_MAX);
	fx_mat = memalloc(sizeof(float) * FX_MAX);
	fx_w0 = memalloc(sizeof(float) * FX_MAX);
	fx_w1 = memalloc(sizeof(float) * FX_MAX);
	fx_l0 = memalloc(sizeof(float) * FX_MAX);
	fx_l1 = memalloc(sizeof(float) * FX_MAX);
	fx_i0 = memalloc(sizeof(float) * FX_MAX);
	fx_i1 = memalloc(sizeof(float) * FX_MAX);
	fx_b0 = memalloc(sizeof(float) * FX_MAX);
	fx_b1 = memalloc(sizeof(float) * FX_MAX);
	fx_amp = memalloc(sizeof(float) * FX_MAX);
	fx_on = memalloc(sizeof(float) * FX_MAX);
	fx_next = memalloc(sizeof(float) * FX_MAX);
	fx_tnc = memalloc(sizeof(float) * FX_MAX);
	fx_korg = memalloc(sizeof(vector) * FX_MAX);
	fx_probe = memalloc(sizeof(entity) * FX_MAX);
	fx_seenat = memalloc(sizeof(float) * FX_MAX);
	fx_seen = memalloc(sizeof(float) * FX_MAX);
	arc_s = memalloc(sizeof(vector) * ARC_MAX);
	arc_e = memalloc(sizeof(vector) * ARC_MAX);
	arc_w = memalloc(sizeof(float) * ARC_MAX);
	arc_col = memalloc(sizeof(vector) * ARC_MAX);
	arc_mat = memalloc(sizeof(float) * ARC_MAX);
	arc_t0 = memalloc(sizeof(float) * ARC_MAX);
	arc_life = memalloc(sizeof(float) * ARC_MAX);
	arc_amp = memalloc(sizeof(float) * ARC_MAX);
	arc_seed = memalloc(sizeof(float) * ARC_MAX);
	arc_taper = memalloc(sizeof(float) * ARC_MAX);
	arc_src = memalloc(sizeof(float) * ARC_MAX);
};

// One arc into the ring.
void(float i, vector s, vector e, float w, float life, float taper) Fx_ArcAdd =
{
	local float a;
	a = arc_n;
	arc_n = arc_n + 1;
	if (arc_n >= ARC_MAX)
		arc_n = 0;
	arc_s[a] = s;
	arc_e[a] = e;
	arc_w[a] = w;
	arc_col[a] = fx_col[i];
	arc_mat[a] = fx_mat[i];
	arc_t0[a] = time;
	arc_life[a] = max(0.05, life);
	arc_amp[a] = fx_amp[i];
	arc_seed[a] = random() * 1000;
	arc_taper[a] = taper;
	arc_src[a] = i;
};

void(float i) Bolt_Strike;      // cl_bolts.qc

// One strike of source i.
void(float i) Fx_Spark =
{
	local float n;

	n = arc_n;
	Bolt_Strike(i);
	if (cvar("vbsp_fx_debug"))
	{
		n = arc_n - n;
		if (n < 0)
			n = n + ARC_MAX;
		print(sprintf("fx: strike at %v: %g arcs (radius %g, mat %g)\n", fx_org[i], n, fx_rad[i], fx_mat[i]));
	}
};

void(entity e) Fx_Net;
void(entity e) Fx_LaserNet;

// The lump: point_tesla, and env_beam with no LightningEnd (from its LightningStart, else itself).
void(float want) Fx_LoadForMap =
{
	local string tok, key, cn, tn, pn, tex, scol, ls, le, mon;
	local vector org, col;
	local float sf, ramt, rad, w0, w1, l0, l1, i0, i1, b0, b1, amp, life, strike, bw, i, k;
	local hashtable names;
	local entity net;

	Fx_Alloc();
	fx_n = 0;
	vbsp_fx_tesla = vbsp_fx_arc = vbsp_fx_skip = 0;
	for (k = 0; k < ARC_MAX; k = k + 1)
		arc_life[k] = 0;
	if (!want || !(vbsp_fx_seen + vbsp_ebm_seen))
		return;                 // counted by Sprite_LoadForMap's walk: no lump walk on a map with neither
	names = hash_createtab(64, EV_VECTOR);
	// Pass 1: every named entity's origin (first of each name, as BeamUpdateVars finds it).
	Lump_Walk("", "@named");
	while ((tok = getentitytoken()) != "")
	{
		if (tok != "{")
			continue;
		tn = "";
		org = '0 0 0';
		while ((key = getentitytoken()) != "" && key != "}")
		{
			tok = getentitytoken();
			if (key == "targetname") tn = tok;
			else if (key == "origin") org = Sprite_ParseVec(tok);
		}
		if (tn != "")
		if (hash_get(names, strtolower(tn), '0 0 -99999', EV_VECTOR) == '0 0 -99999')
			hash_add(names, strtolower(tn), org, HASH_REPLACE | EV_VECTOR);
	}
	// Pass 2: the sources.
	Lump_Walk("", "point_tesla env_beam");
	while ((tok = getentitytoken()) != "")
	{
		if (tok != "{")
			continue;
		cn = tn = pn = tex = scol = ls = le = mon = "";
		org = '0 0 0';
		sf = rad = life = strike = bw = amp = 0;
		ramt = 255;
		w0 = w1 = 5;            // CTesla's constructor
		l0 = 0.3;
		l1 = 0.55;
		i0 = i1 = 0.5;
		b0 = b1 = 6;
		while ((key = getentitytoken()) != "" && key != "}")
		{
			tok = getentitytoken();
			key = strtolower(key);
			if      (key == "classname")      cn = tok;
			else if (key == "origin")         org = Sprite_ParseVec(tok);
			else if (key == "targetname")     tn = tok;
			else if (key == "parentname")     pn = tok;
			else if (key == "texture")        tex = tok;
			else if (key == "m_color" || key == "rendercolor") scol = tok;
			else if (key == "renderamt")      ramt = stof(tok);
			else if (key == "spawnflags")     sf = stof(tok);
			else if (key == "m_flradius" || key == "radius") rad = stof(tok);
			else if (key == "thick_min")      w0 = stof(tok);
			else if (key == "thick_max")      w1 = stof(tok);
			else if (key == "lifetime_min")   l0 = stof(tok);
			else if (key == "lifetime_max")   l1 = stof(tok);
			else if (key == "interval_min")   i0 = stof(tok);
			else if (key == "interval_max")   i1 = stof(tok);
			else if (key == "beamcount_min")  b0 = stof(tok);
			else if (key == "beamcount_max")  b1 = stof(tok);
			else if (key == "m_bon")          mon = tok;
			else if (key == "lightningstart") ls = tok;
			else if (key == "lightningend")   le = tok;
			else if (key == "life")           life = stof(tok);
			else if (key == "striketime")     strike = stof(tok);
			else if (key == "boltwidth")      bw = stof(tok);
			else if (key == "noiseamplitude") amp = stof(tok);
		}
		if (cn != "point_tesla")
		if (!(cn == "env_beam" && le == ""))
			continue;
		if (pn != "" || fx_n >= FX_MAX)
		{
			vbsp_fx_skip = vbsp_fx_skip + 1;
			continue;
		}
		i = fx_n;
		fx_korg[i] = org;
		col = '1 1 1';
		if (scol != "")
			col = Sprite_ParseColor(scol);
		if (cn == "point_tesla")
		{
			if (tex == "")
				tex = "sprites/physbeam.vmt";
			fx_cls[i] = FX_CLS_TESLA;
			fx_org[i] = org;
			fx_rad[i] = (rad > 0) ? rad : 200;
			fx_w0[i] = w0 * 2;          // drawn width twice the key, as the lasers'
			fx_w1[i] = w1 * 2;
			fx_l0[i] = l0;
			fx_l1[i] = l1;
			fx_i0[i] = i0;
			fx_i1[i] = i1;
			fx_b0[i] = b0;
			fx_b1[i] = b1;
			fx_amp[i] = 16;             // FX_BuildTesla's amplitude
			fx_col[i] = col * (200 / 255);   // its brightness is always 200
			fx_on[i] = (stof(mon) != 0);
		}
		else
		{	// env_beam without an end, with or without a start: one beam a strike
			if (life <= 0)
			{	// a constant beam draws nothing without its end entity
				vbsp_fx_skip = vbsp_fx_skip + 1;
				continue;
			}
			if (ls != "")
			{
				org = hash_get(names, strtolower(ls), '0 0 -99999', EV_VECTOR);
				if (org == '0 0 -99999')
				{
					vbsp_fx_skip = vbsp_fx_skip + 1;
					continue;
				}
			}
			fx_cls[i] = FX_CLS_BEAMARC;
			fx_org[i] = org;
			fx_rad[i] = (rad > 0) ? rad : 256;
			fx_w0[i] = fx_w1[i] = bound(0.1, bw, 102.3) * 2;
			fx_l0[i] = fx_l1[i] = life;
			fx_i0[i] = life;
			fx_i1[i] = life + strike;
			if (!(sf & 4))
				fx_i0[i] = fx_i1[i];    // without spawnflag 4, random, the restrike is fixed
			fx_b0[i] = (ls != "");      // 1: from the start to anywhere; 0: across the place
			fx_amp[i] = amp;
			fx_col[i] = col * ((ramt & 255) / 255);
			fx_on[i] = !(tn != "" && !(sf & 1));
		}
		fx_mat[i] = Sprite_Material(tex, 0);
		if (fx_mat[i] < 0)
		{
			vbsp_fx_skip = vbsp_fx_skip + 1;
			continue;
		}
		if (fx_cls[i] == FX_CLS_TESLA)
			vbsp_fx_tesla = vbsp_fx_tesla + 1;
		else
			vbsp_fx_arc = vbsp_fx_arc + 1;
		fx_tnc[i] = crc16(TRUE, tn);
		fx_next[i] = time + random() * fx_i1[i];
		fx_n = fx_n + 1;
	}
	hash_destroytab(names);
	for (net = find(world, classname, "fx_net"); net; net = find(net, classname, "fx_net"))
		Fx_Net(net);            // states that arrived before this load (their fire count is spent: 0)
	for (net = find(world, classname, "laser_net"); net; net = find(net, classname, "laser_net"))
		Fx_LaserNet(net);       // env_beam arcs: Laser_LoadForMap's walk ran before this table existed
};

// ENTWIRE_FXSTATE (cl_body.qc): on, and the sparks the new events ask for.

float fx_dbg_t;

void(entity e) Fx_Net =
{
	local float i, k;
	if (cvar("vbsp_fx_debug"))
		print(sprintf("fx: net class %g at %v name %g on %g fire %g (%g sources)\n", e.fx_ncls, e.origin, e.fx_ntnc, e.fx_non, e.fx_nfire, fx_n));
	if (e.fx_ncls == FX_CLS_SPRITE || e.fx_ncls == FX_CLS_SPOT)
	{
		Sprite_FxNet(e);
		return;
	}
	if (e.fx_ncls == FX_CLS_EXPLODE)
	{
		Explode_FxNet(e);
		return;
	}
	if (e.fx_ncls == FX_CLS_OVERLAY)
	{
		Ov_FxNet(e);
		return;
	}
	if (e.fx_ncls == FX_CLS_SHOOTER)
	{
		Sh_FxNet(e);
		return;
	}
	for (i = 0; i < fx_n; i = i + 1)
	{
		if (fx_cls[i] != e.fx_ncls || fx_tnc[i] != e.fx_ntnc || vlen(fx_korg[i] - e.origin) > 0.1)
			continue;
		if (e.fx_non && !fx_on[i])      // just turned on: its own schedule starts now (ShootArcThink)
			fx_next[i] = time + max(FX_MINI, fx_i0[i] + random() * (fx_i1[i] - fx_i0[i]));
		fx_on[i] = e.fx_non;
		for (k = 0; k < e.fx_nfire; k = k + 1)
			Fx_Spark(i);
	}
};

// The laser wire's on/off, for env_beam arcs (Laser_Net forwards it).
void(entity e) Fx_LaserNet =
{
	local float i;
	for (i = 0; i < fx_n; i = i + 1)
		if (fx_cls[i] == FX_CLS_BEAMARC && fx_tnc[i] == e.las_nettnc && vlen(fx_korg[i] - e.origin) < 0.1)
			fx_on[i] = e.las_neton;
};

// Patch 2759: whether any arc of source i could be in view. Its arcs end within the radius; past that go the noise (an arc's
// length is at most two radii: Fx_Draw's amp) and half a width.
float(float i) Fx_InPVS =
{
	local float m;
	local entity e;

	if (fx_seenat[i] == cltime)
		return fx_seen[i];
	fx_seenat[i] = cltime;
	e = fx_probe[i];
	if (!e)
	{
		fx_probe[i] = e = spawn();
		e.classname = "fx_pvs";
		e.solid = SOLID_NOT;
	}
	m = fx_rad[i] + fx_amp[i] * max(0.5, fx_rad[i] * 0.02 * M_PI) / 4 + max(fx_w0[i], fx_w1[i]) + 8;
	if (e.maxs_x != m || e.origin != fx_org[i])
	{
		setsize(e, [-m, -m, -m], [m, m, m]);
		setorigin(e, fx_org[i]);
		e.scene_pvsep = 0;
	}
	fx_seen[i] = Scene_InPVS(e, TRUE);
	return fx_seen[i];
};

// An arc's ten quads in the engine, after R_BeginPolygon; shape is [amp, half, taper]. An older engine lacks it: the
// script's own loop below gives the same corners.
float(vector eye, vector p, vector q, vector shape, vector rgb, float seed) R_ArcSpan = #0:R_ArcSpan;

// Sources spark on their interval; arcs draw.  Called beside Laser_Draw; returns the arcs drawn.
float(vector eye, vector fwd, float maxdist) Fx_Draw =
{
	local float i, k, a, age, fade, drawn, len, half, rad, ha, hb, amp, fast;
	local vector p, q, dir, sp, pa, pb, side, up, col, spa, spb;
	local string mat;

	if (!fx_n)
		return 0;
	for (i = 0; i < fx_n; i = i + 1)
	{
		if (!fx_on[i])
			continue;
		if (time < fx_next[i] && fx_next[i] - time <= max(FX_MINI, fx_i1[i]) + 0.01)
			continue;           // the second test catches time running backwards (a demo seek)
		fx_next[i] = time + max(FX_MINI, fx_i0[i] + random() * (fx_i1[i] - fx_i0[i]));
		if (vlen(fx_org[i] - eye) - fx_rad[i] > ((maxdist > 0) ? maxdist : FX_FAR))
			continue;           // nobody sees it: no traces
		Fx_Spark(i);
	}
	drawn = 0;
	fast = checkbuiltin(R_ArcSpan);
	for (a = 0; a < ARC_MAX; a = a + 1)
	{
		if (arc_life[a] <= 0)
			continue;
		age = time - arc_t0[a];
		if (age >= arc_life[a] || age < 0)
		{
			arc_life[a] = 0;
			continue;
		}
		if (!Fx_InPVS(arc_src[a]))
			continue;
		p = arc_s[a];
		q = arc_e[a];
		dir = q - p;
		len = vlen(dir);
		if (len < 1)
			continue;
		amp = arc_amp[a] * max(0.5, len * 0.01 * M_PI) / 8;    // the longer the arc, the wider it shakes
		rad = len * 0.5 + amp;
		if (fwd * ((p + q) * 0.5 - eye) < -rad)
			continue;
		if (maxdist > 0 && vlen((p + q) * 0.5 - eye) - rad > maxdist)
			continue;
		col = arc_col[a];
		half = arc_w[a] * 0.5;
		mat = sprmat_name[arc_mat[a]];
		if (fast)
		{
			R_BeginPolygon(mat, DRAWFLAG_ADD);
			if (R_ArcSpan(eye, p, q, [amp, half, arc_taper[a]], col, arc_seed[a]))
			{
				drawn = drawn + 1;
				continue;
			}
		}
		dir = dir * (1 / len);
		side = normalize(crossproduct(dir, '0 0 1'));
		if (side * side < 0.5)
			side = '1 0 0';
		up = crossproduct(side, dir);
		pa = p;
		for (k = 1; k <= FX_SEGS; k = k + 1)
		{
			pb = p + dir * (len * k / FX_SEGS);
			if (k < FX_SEGS)
			{	// the arc's own shape, the same every frame: hashed from its seed and the segment
				fade = sin(arc_seed[a] + k * 12.9898) * 43758.5453;
				fade = (fade - floor(fade)) * 2 - 1;
				rad = sin(arc_seed[a] + k * 78.233) * 43758.5453;
				rad = (rad - floor(rad)) * 2 - 1;
				pb = pb + (side * fade + up * rad) * amp;
			}
			sp = crossproduct(pb - pa, pa - eye);
			if (sp * sp > 0.0001)
			{
				sp = normalize(sp);
				ha = hb = half;
				if (arc_taper[a])
				{
					ha = half + (0.5 - half) * (k - 1) / FX_SEGS;
					hb = half + (0.5 - half) * k / FX_SEGS;
				}
				spa = sp * ha;
				spb = sp * hb;
				R_BeginPolygon(mat, DRAWFLAG_ADD);
				R_PolygonVertex(pa - spa, [0, (k - 1) / FX_SEGS, 0], col, 1);
				R_PolygonVertex(pa + spa, [1, (k - 1) / FX_SEGS, 0], col, 1);
				R_PolygonVertex(pb + spb, [1, k / FX_SEGS, 0], col, 1);
				R_PolygonVertex(pb - spb, [0, k / FX_SEGS, 0], col, 1);
				R_EndPolygon();
			}
			pa = pb;
		}
		drawn = drawn + 1;
	}
	if (cvar("vbsp_fx_debug"))
	if (gettime(0) > fx_dbg_t || gettime(0) < fx_dbg_t - 2)
	{
		fx_dbg_t = gettime(0) + 1;
		print(sprintf("fx: %g arcs drawn this frame, %g sources, time %.3f real %.3f\n", drawn, fx_n, time, gettime(0)));
	}
	return drawn;
};
