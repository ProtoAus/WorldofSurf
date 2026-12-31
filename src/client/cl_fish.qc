/*
  cl_fish.qc -- P1436: func_fish_pool's fish (Lex: decorative motion is client-side).

  This file reads the pools from the lump and shows the fish; how they swim is cl_shoal.qc's (Patch 3049).  Each
  client runs its own: they cannot be hurt, and only the local player frightens them.  A pool farther than 3000
  units from the eye rests.
*/

#define FISH_MAX      512       // the library's most is 240 (surf_garden_css)
#define FPOOL_MAX     64        // ...and 56 pools (surf_sh)

entity *fs_e;
vector *fs_link;                // where the entity was last linked
float  fs_n;
float  fish_last, fish_dbgt;
float  vbsp_fish_pools, vbsp_fish_skip;

// Moves the fish and puts their models there.
void() Fish_Frame =
{
	local float p, i, last;
	local vector eye, at;
	local entity f;

	fish_last = time;
	eye = getproperty(VF_ORIGIN);
	Shoal_Frame(eye, pmove_org);
	for (p = 0; p < shoal_ponds; p = p + 1)
	{
		if (vlen(eye - shoal_middle[p]) > 3300)
			continue;       // they rest: nothing to put anywhere (a pool reaches 255 at most)
		last = shoal_first[p] + shoal_size[p];
		for (i = shoal_first[p]; i < last; i = i + 1)
		{
			f = fs_e[i];
			at = shoal_place[i];
			f.origin = at;
			f.angles = [0, shoal_turn[i], 0];
			if (vlen(at - fs_link[i]) > 32)
			{	// relinked only after a real move (cl_trk.qc's Trk_Relink measured what a relink costs)
				setorigin(f, at);
				fs_link[i] = at;
			}
		}
	}
	if (cvar("vbsp_fx_debug"))
	if (time > fish_dbgt || time < fish_dbgt - 3)
	{
		fish_dbgt = time + 2;
		print(sprintf("fish: %g, fish 0 at %v turned %.0f speed %.1f of %.1f\n", fs_n, shoal_place[0], shoal_turn[0], shoal_speed[0], shoal_pace[0]));
	}
};

// The first fish the engine adds each frame runs the frame for all of them.
float() Fish_Predraw =
{
	if (time != fish_last)
		Fish_Frame();
	return PREDRAW_AUTOADD;
};

void() Fish_Clear =
{
	local float i;

	if (!fs_e)
	{
		fs_e = memalloc(sizeof(entity) * FISH_MAX);
		fs_link = memalloc(sizeof(vector) * FISH_MAX);
	}
	for (i = 0; i < fs_n; i = i + 1)
		if (fs_e[i])
			remove(fs_e[i]);
	fs_n = 0;
	Shoal_Clear();
};

// The lump's pools.  Called from Sprite_LoadForMap.
void() Fish_LoadForMap =
{
	local string tok, key, cn, mdl;
	local vector org;
	local float cnt, rng, k;
	local entity f;

	Fish_Clear();
	vbsp_fish_pools = vbsp_fish_skip = 0;
	fish_last = time;
	if (!vbsp_fish_seen || !cvar("vbsp_fish"))
		return;
	Lump_Walk("", "func_fish_pool");
	while ((tok = getentitytoken()) != "")
	{
		if (tok != "{")
			continue;
		cn = mdl = "";
		org = '0 0 0';
		cnt = 0;
		rng = 255;
		while ((key = getentitytoken()) != "" && key != "}")
		{
			tok = getentitytoken();
			key = strtolower(key);
			if      (key == "classname")  cn = tok;
			else if (key == "origin")     org = Sprite_ParseVec(tok);
			else if (key == "model")      mdl = tok;
			else if (key == "fish_count") cnt = floor(stof(tok));
			else if (key == "max_range")  rng = bound(1, stof(tok), 255);
		}
		if (cn != "func_fish_pool" || cnt <= 0)
			continue;
		cnt = min(cnt, 20);
		if (mdl == "" || vbsp_fish_pools >= FPOOL_MAX || fs_n + cnt > FISH_MAX)
		{
			vbsp_fish_skip = vbsp_fish_skip + 1;
			continue;
		}
		precache_model(mdl);
		Shoal_Add(org, rng, cnt);
		for (k = 0; k < cnt; k = k + 1)
		{
			f = spawn();
			f.classname = "fish";
			setmodel(f, mdl);
			f.drawmask = MASK_ENGINE;
			f.predraw = Fish_Predraw;
			setorigin(f, shoal_place[fs_n]);
			fs_e[fs_n] = f;
			fs_link[fs_n] = f.origin;
			fs_n = fs_n + 1;
		}
		vbsp_fish_pools = vbsp_fish_pools + 1;
	}
	print(sprintf("fish: %g in %g of %g func_fish_pool (%g declined: no model, over a cap)\n",
	              fs_n, vbsp_fish_pools, vbsp_fish_seen, vbsp_fish_skip));
};
