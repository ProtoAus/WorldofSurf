/*
  cl_explode.qc -- P1435: env_explosion's Explode, on the client only.

  The lump gives each named one (the server keeps only those) its place, light and direction at map load; the
  effect-state wire (class FX_CLS_EXPLODE) fires it: a sound, a scorch mark on the floor it found, and what
  cl_blast.qc draws (Patch 3049).  Spawnflags leave parts out: 4 the fire and its smoke, 256 the smoke, 512 sparks
  and bits, 16 the scorch mark, 64 the sound.  Magnitude only says how far to look for the walls it goes away from.

  Every client gets every explosion, drawn within XP_FAR.  Under water nothing is drawn.  Where the light lookup has
  no answer the smoke is mid-grey.  The CS:S sound plays at one pitch.
*/

#define XP_MAX        256       // named env_explosions a map
#define XP_FAR        8000      // farther than this: heard, not drawn
#define XP_ATTN       0.2222    // SNDLVL_140dB, as Snds_Attn: 20 / (140 - 50)

vector *xp_korg;                // the entity's own origin, what the net matches
float  *xp_tnc;
float  *xp_sf;
vector *xp_org;                 // where it goes off: pulled 24 off the floor below, as InputExplode
vector *xp_dir;                 // which way it goes: away from what is near (Blast_Away)
vector *xp_lt;                  // the world's light there, for the smoke
float  *xp_wet;
vector *xp_hit;                 // the floor the ground trace hit, for the scorch; xp_hn '0 0 0' if none
vector *xp_hn;
float  *xp_scorch;              // the scorch decal's handle once placed
float  xp_total;                    // not xp_n: cl_xmas.qc has that, and the compiler makes one variable of two

float  xp_snd;                  // 1: weapons/explode3-5 (Momentum's BaseExplosionEffect.Sound); 2: CS:S debris1-2
float  xp_sndattn;
float  vbsp_xp_n, vbsp_xp_skip, vbsp_xp_fired;

void() Explode_Alloc =
{
	if (xp_korg)
		return;
	xp_korg = memalloc(sizeof(vector) * XP_MAX);
	xp_tnc = memalloc(sizeof(float) * XP_MAX);
	xp_sf = memalloc(sizeof(float) * XP_MAX);
	xp_org = memalloc(sizeof(vector) * XP_MAX);
	xp_dir = memalloc(sizeof(vector) * XP_MAX);
	xp_lt = memalloc(sizeof(vector) * XP_MAX);
	xp_wet = memalloc(sizeof(float) * XP_MAX);
	xp_hit = memalloc(sizeof(vector) * XP_MAX);
	xp_hn = memalloc(sizeof(vector) * XP_MAX);
	xp_scorch = memalloc(sizeof(float) * XP_MAX);
};

float(float a, float b) Xp_RandI = { a = floor(a); b = floor(b); return min(b, floor(a + random() * (b - a + 1))); };
// One explosion.
void(float i) Explode_Go =
{
	local float sf;
	local vector org, dir, lt, fw, nc, eye;
	local string s;

	sf = xp_sf[i];
	org = xp_org[i];
	dir = xp_dir[i];
	vbsp_xp_fired = vbsp_xp_fired + 1;
	if (cvar("vbsp_fx_debug"))
		print(sprintf("explode: %g at %v dir %v flags %g wet %g\n", i, org, dir, sf, xp_wet[i]));
	if (!(sf & 64) && xp_snd)
	{
		if (xp_snd == 1)
			s = sprintf("weapons/explode%g.wav", Xp_RandI(3, 5));
		else
			s = sprintf("weapons/debris%g.wav", Xp_RandI(1, 2));
		pointsound(org, s, 1, xp_sndattn);
	}
	if (!(sf & 16) && xp_scorch[i] < 0 && xp_hn[i] != '0 0 0')
	{	// decals/scorch1-2, 128 wide; one a spot (they would only stack)
		nc = xp_hn[i];
		fw = (fabs(nc_z) < 0.9) ? normalize(crossproduct(nc, '0 0 1')) : normalize(crossproduct(nc, '1 0 0'));
		xp_scorch[i] = adddecal_static(sprintf("decals/scorch%g", Xp_RandI(1, 2)), xp_hit[i] + nc * 0.5,
		                               nc * (1 / DECAL_DEPTH), fw * (1 / 64), '1 1 1', '1 1 0');
		if (xp_scorch[i] >= 0)
			Decal_Keep(xp_scorch[i]);
		else
			xp_scorch[i] = 0;   // failed: do not try again
	}
	if (xp_wet[i])
		return;
	eye = getproperty(VF_ORIGIN);
	if (vlen(org - eye) > XP_FAR)
		return;
	// The smoke is darker than the place in the dark: its light times its brightness.
	lt = xp_lt[i];
	Blast_Start(org, dir, lt * (lt * '0.3 0.59 0.11'), (!(sf & 4) && !(sf & 256)), !(sf & 4), !(sf & 512));
	xp_live = blast_count;
};

// ENTWIRE_FXSTATE2 class FX_CLS_EXPLODE (Fx_Net forwards it): one explosion per new event.
void(entity e) Explode_FxNet =
{
	local float i, k;
	if (!e.fx_nfire || !cvar("vbsp_explosions"))
		return;
	for (i = 0; i < xp_total; i = i + 1)
	{
		if (xp_tnc[i] != e.fx_ntnc || vlen(xp_korg[i] - e.origin) > 0.1)
			continue;
		for (k = 0; k < min(e.fx_nfire, 3); k = k + 1)
			Explode_Go(i);
	}
};

// A file in any mounted pack (whichpack answers "" for one inside a .vpk; cl_banner.qc does this).
float(string p) Explode_Have =
{
	local float h, n;
	h = search_begin(p, TRUE, TRUE);
	if (h < 0)
		return FALSE;
	n = search_getsize(h);
	search_end(h);
	return n > 0;
};

// The lump: every named env_explosion (the server keeps only those).  Called from Sprite_LoadForMap.
void() Explode_LoadForMap =
{
	local string tok, key, cn, tn, pn;
	local vector org, eo, lt, a, b, m;
	local float sf, mag, i, vc, k;

	Explode_Alloc();
	xp_total = vbsp_xp_n = vbsp_xp_skip = vbsp_xp_fired = 0;
	while (blast_count)
		Blast_DropOldest();     // none from before: the materials may be numbered anew
	xp_live = 0;
	if (!vbsp_xp_seen)
		return;
	xp_mat[XM_SMOKE] = Sprite_Material("particle/particle_noisesphere", 0);
	xp_mat[XM_FIRE] = Sprite_Material("effects/fire_cloud2", 0);
	xp_mat[XM_EMB1] = Sprite_Material("effects/fire_embers1", 0);
	xp_mat[XM_EMB2] = Sprite_Material("effects/fire_embers2", 0);
	xp_mat[XM_FLECK1] = Sprite_Material("effects/fleck_cement1", 0);
	xp_mat[XM_FLECK2] = Sprite_Material("effects/fleck_cement2", 0);
	xp_snd = 0;
	xp_sndattn = XP_ATTN;
	if (Explode_Have("sound/weapons/explode3.wav"))
		xp_snd = 1;
	else if (Explode_Have("sound/weapons/debris1.wav"))
	{
		xp_snd = 2;
		xp_sndattn = 20 / (85 - 50);    // CS:S's BaseExplosionEffect.Sound is SNDLVL_85dB
	}
	if (xp_snd == 1)
	{
		precache_sound("weapons/explode3.wav");
		precache_sound("weapons/explode4.wav");
		precache_sound("weapons/explode5.wav");
	}
	else if (xp_snd == 2)
	{
		precache_sound("weapons/debris1.wav");
		precache_sound("weapons/debris2.wav");
	}
	Lump_Walk("", "env_explosion");
	while ((tok = getentitytoken()) != "")
	{
		if (tok != "{")
			continue;
		cn = tn = pn = "";
		org = '0 0 0';
		sf = mag = 0;
		while ((key = getentitytoken()) != "" && key != "}")
		{
			tok = getentitytoken();
			key = strtolower(key);
			if      (key == "classname")  cn = tok;
			else if (key == "origin")     org = Sprite_ParseVec(tok);
			else if (key == "targetname") tn = tok;
			else if (key == "parentname") pn = tok;
			else if (key == "spawnflags") sf = stof(tok);
			else if (key == "imagnitude") mag = stof(tok);
		}
		if (cn != "env_explosion" || tn == "")
			continue;
		if (pn != "" || xp_total >= XP_MAX)
		{	// a moving parent takes it somewhere the lump does not know
			vbsp_xp_skip = vbsp_xp_skip + 1;
			continue;
		}
		i = xp_total;
		xp_korg[i] = org;
		xp_tnc[i] = crc16(TRUE, tn);
		xp_sf[i] = sf;
		traceline(org + '0 0 8', org + '0 0 -32', MOVE_NOMONSTERS, world);
		eo = org;
		xp_hn[i] = '0 0 0';
		xp_scorch[i] = -1;
		a = org + '0 0 8';
		b = trace_endpos + '0 0 0.5';
		if (pointcontents(a) != CONTENT_WATER && pointcontents(b) == CONTENT_WATER)
		{	// the trace stops at the water's surface: find it
			for (k = 0; k < 10; k = k + 1)
			{
				m = (a + b) * 0.5;
				if (pointcontents(m) == CONTENT_WATER)
					b = m;
				else
					a = m;
			}
			eo = a + '0 0 24';
		}
		else if (trace_fraction < 1)
		{
			eo = trace_endpos + trace_plane_normal * 24;
			if (trace_ent == world && !Decal_TraceSky())
			{
				xp_hit[i] = trace_endpos;
				xp_hn[i] = trace_plane_normal;
			}
		}
		xp_org[i] = eo;
		xp_wet[i] = (pointcontents(eo) == CONTENT_WATER);   // water only, not slime
		xp_dir[i] = Blast_Away(eo, mag);
		vc = cvar("hl2_lt_vcache");     // sampled once, as cl_emit.qc's steam jets
		if (vc)
			cvar_set("hl2_lt_vcache", "0");
		lt = getlight(eo + xp_dir[i] * 32) * (1 / 255);
		if (vc)
			cvar_set("hl2_lt_vcache", ftos(vc));
		if (lt == '0 0 0')
			lt = '0.5 0.5 0.5';     // no answer (cl_ropes.qc does the same)
		xp_lt[i] = lt;
		xp_total = xp_total + 1;
	}
	vbsp_xp_n = xp_total;
	print(sprintf("explosions: %g of %g env_explosion kept for their inputs (%g parented or over the cap), sound %s\n",
	              xp_total, vbsp_xp_seen, vbsp_xp_skip, (xp_snd == 1) ? "explode3-5" : ((xp_snd == 2) ? "debris1-2" : "none")));
};

// Moves and draws what is in the air; returns how much was drawn.  Called from Sprite_Draw.
float(vector eye, vector fwd) Explode_Draw =
{
	local float drawn;

	if (!xp_live)
		return 0;
	drawn = Blast_Draw(eye, fwd);
	xp_live = blast_count;
	return drawn;
};
