/*
  FTESurf P3083 -- func_bhop, predicted.

  A bhop block sends whoever stands on it past its time limit, or lands on it too often, back to its
  destination. The lobby judges that once per command, after the move and its touches (SV_BhopFrame in
  sv_entities.qc): here the same rules run at the same point of a replayed command (TG_PredictMove).
  Only with serverinfo fs_bhop, which carries the lobby's sv_bhop_time_limit and says that it counts
  landings per player; without it the send-back stays the lobby's and comes a round trip late.

  What the rules remember (the block stood on, its ticks, the last block and its landings) is kept per
  command, as cl_triggers.qc keeps the triggers a command was in: a replay starts from the acked command's
  row where that replay ended where the lobby's state does (TG_RingTrusted), and from "not known" elsewhere.
*/
#define BH_MAX 2048             // bhop_arcane has 1123
#define BH_WORLDONLY 3          // MOVE_WORLDONLY: no brush entity
#define BH_UNK_ON 1             // which block, and for how long: until the feet are off every block
#define BH_UNK_CNT 2            // how often in a row: until a landing on another block
#define BH_RESET_ON_FIRE 1      // SF_BHOP_*, sv_entities.qc
#define BH_RESET_ON_OTHER 6     // ...RESET_ON_OTHER | RESET_ON_ANY

entity bh_ent[BH_MAX];
float  bh_near[BH_MAX];
float  bh_nearn;
vector bh_nearmn, bh_nearmx;
.string bh_target, bh_name;
.float bh_limit, bh_land, bh_sf, bh_snap, bh_zero;
.vector bh_min, bh_max;
float  bh_lim;                  // serverinfo fs_bhop: seconds for a block without its own limit; 0: the lobby's alone
float  bh_on, bh_t, bh_last, bh_cnt, bh_unk;    // block + 1 (0 none), ticks on it, block last landed on + 1, landings in a row
float  *bh_ring;                // [(seq % TG_RING) * 5]: those five after seq
float  bh_noted;

void() BH_Clear =
{
	local float i;
	for (i = 0; i < bh_n; i = i + 1)
		remove(bh_ent[i]);
	bh_n = bh_nearn = 0;
	bh_nearmn = '1 1 1';
	bh_nearmx = '-1 -1 -1';
	bh_on = bh_t = bh_last = bh_cnt = 0;
	bh_unk = BH_UNK_ON | BH_UNK_CNT;
	bh_noted = 0;
};

void(string mdl, vector org, vector ang, string nm, string tgt, float sf, float lim, float land, float snap, float zero) BH_Add =
{
	local entity e;
	if (bh_n >= BH_MAX || substring(mdl, 0, 1) != "*")
		return;
	e = spawn();
	setmodel(e, mdl);
	e.solid = TG_SOLID_BSPTRIGGER;          // hit by this file's own probes only; the drawn block is what stops the feet
	e.angles = ang;
	setorigin(e, org);
	e.bh_min = e.absmin;
	e.bh_max = e.absmax;
	e.bh_name = nm;
	e.bh_target = tgt;
	e.bh_sf = sf;
	e.bh_limit = lim;
	e.bh_land = land;
	e.bh_snap = snap;
	e.bh_zero = zero;
	bh_ent[bh_n] = e;
	bh_n = bh_n + 1;
};

// After the lump walk. A block the map switches, moves or removes is the lobby's (no library map does it).
void() BH_Resolve =
{
	local float i, o;
	if (!bh_n)
		return;
	if (io_over)
	{
		BH_Clear();
		return;
	}
	for (i = 0; i < bh_n; i = i + 1)
	{
		if (bh_ent[i].bh_name == "")
			continue;
		for (o = 0; o < io_n; o = o + 1)
			if (io_inp[o] == IN_EN || io_inp[o] == IN_DIS || io_inp[o] == IN_STATE)
			if (TF_NamesMatch(io_tgt[o], bh_ent[i].bh_name))
				bh_ent[i].bh_target = "";       // stood on and counted as ever, never sent from here
	}
	if (!bh_ring)
		bh_ring = memalloc(sizeof(float) * TG_RING * 5);
	print(sprintf("trig: %g func_bhop blocks\n", bh_n));
};

// The block under the feet, as the move's own ground check finds it: + 1, 0 for none. The world is asked first there.
float() BH_Ground =
{
	local float j, n, d, f, best, bf, m;
	local vector lo, hi, end;
	local entity e;

	d = serverkeyfloat("pm_groundtracedist");
	if (d <= 0)
		d = 2;
	end = predmove_org - [0, 0, d];
	lo = end + predmove_mins - '1 1 1';
	hi = predmove_org + predmove_maxs + '1 1 1';
	if (lo_x < bh_nearmn_x || lo_y < bh_nearmn_y || lo_z < bh_nearmn_z ||
	    hi_x > bh_nearmx_x || hi_y > bh_nearmx_y || hi_z > bh_nearmx_z)
	{
		m = 512 + vlen(predmove_vel) * 0.25;
		bh_nearmn = lo - [m, m, m];
		bh_nearmx = hi + [m, m, m];
		bh_nearn = 0;
		for (j = 0; j < bh_n; j = j + 1)
		{
			e = bh_ent[j];
			if (bh_nearmn_x > e.bh_max_x || bh_nearmn_y > e.bh_max_y || bh_nearmn_z > e.bh_max_z)
				continue;
			if (bh_nearmx_x < e.bh_min_x || bh_nearmx_y < e.bh_min_y || bh_nearmx_z < e.bh_min_z)
				continue;
			bh_near[bh_nearn] = j;
			bh_nearn = bh_nearn + 1;
		}
	}
	best = 0;
	bf = 1;
	n = bh_nearn;
	for (j = 0; j < n; j = j + 1)
	{
		e = bh_ent[bh_near[j]];
		if (lo_x > e.bh_max_x || lo_y > e.bh_max_y || lo_z > e.bh_max_z)
			continue;
		if (hi_x < e.bh_min_x || hi_y < e.bh_min_y || hi_z < e.bh_min_z)
			continue;
		other = e;
		tracebox(predmove_org, predmove_mins, predmove_maxs, end, MOVE_TRIGGERS | MOVE_OTHERONLY, TG_Probe());
		if (trace_startsolid || trace_allsolid || trace_fraction >= 1)
			continue;
		if (trace_plane_normal_z < 0.7)
			continue;
		f = trace_fraction;
		if (best)
		if (f >= bf)
			continue;
		best = bh_near[j] + 1;
		bf = f;
	}
	if (!best)
		return 0;
	tracebox(predmove_org, predmove_mins, predmove_maxs, end, BH_WORLDONLY, world);
	if (trace_fraction <= bf)
	if (trace_plane_normal_z >= 0.7)
		return 0;
	return best;
};

// SV_BhopTeleport.
void(entity e, float seq) BH_Send =
{
	local float drow, hs;
	local vector dang;

	if (e.bh_target == "")
		return;
	drow = TT_Find(e.bh_target);
	if (drow < 0)
		return;                         // nor there
	if (seq > bh_noted)
	{
		bh_noted = seq;
		PE_Note(sprintf("bhop %s sent back at seq %.0f: ticks %g landings %g", e.model, seq, bh_t, bh_cnt));
		if (tg_cv_debug)
			print(sprintf("^5trig^7: seq %g bhop %s sends back (ticks %g landings %g)\n", seq, e.model, bh_t, bh_cnt));
	}
	predmove_org = tt_org[drow] + [0, 0, 1 - predmove_mins_z];
	predmove_onground = 0;
	tg_teleseq = seq;
	if (e.bh_snap)
	{
		dang = tt_ang[drow];
		predmove_anglesnap = [0, dang_y, 0];
		if (checkcommand("predangle_dump") == 1)        // Patch 401, as TG_FireTeleport
			predmove_fixangle = 1;
		if (!e.bh_zero)
		{
			hs = vlen([predmove_vel_x, predmove_vel_y, 0]);
			makevectors(predmove_anglesnap);
			predmove_vel = v_forward * hs + '0 0 1' * predmove_vel_z;
		}
	}
	if (e.bh_zero)
		predmove_vel = '0 0 0';
	if (e.bh_sf & BH_RESET_ON_FIRE)
	if (bh_last && bh_ent[bh_last - 1] == e)
	{
		bh_cnt = 0;
		bh_unk = bh_unk - (bh_unk & BH_UNK_CNT);
	}
	bh_on = bh_t = 0;
};

// SV_BhopFrame, after this command's move and touches. ticks: what the mover ran in it, -1 from an engine that does not say.
void(float seq, float ticks) BH_Step =
{
	local float g, lim, tick;
	local entity e;

	if (!bh_n || !bh_lim)
		return;
	if (predmove_pmtype != 0)
	{	// held or parked: SV_BhopFrame is not reached. Noclip has no ground: it ends the stay there.
		if (predmove_pmtype == TG_PM_OLD_SPECTATOR || predmove_pmtype == TG_PM_SPECTATOR)
		{
			bh_on = bh_t = 0;
			bh_unk = bh_unk - (bh_unk & BH_UNK_ON);
		}
		return;
	}
	if (ticks < 0)
	{
		bh_unk = BH_UNK_ON | BH_UNK_CNT;
		return;
	}
	g = 0;
	if (predmove_onground)
		g = BH_Ground();
	if (!g)
	{
		if (predmove_onground && bh_on)
		if (bh_ent[bh_on - 1].bh_sf & BH_RESET_ON_OTHER)
			bh_cnt = bh_last = 0;
		bh_on = bh_t = 0;
		bh_unk = bh_unk - (bh_unk & BH_UNK_ON);
		return;
	}
	if (bh_unk & BH_UNK_ON)
	{	// the lobby has this block for its last landing, and since when or how often is not known here
		bh_last = g;
		bh_cnt = 1;
		bh_unk = bh_unk | BH_UNK_CNT;
		return;
	}
	if (bh_on != g)
	{
		bh_on = g;
		bh_t = 0;
		if (bh_last == g)
			bh_cnt = bh_cnt + 1;
		else
		{
			if (bh_last)
				bh_unk = bh_unk - (bh_unk & BH_UNK_CNT);
			bh_last = g;
			bh_cnt = 1;
		}
		if (tg_cv_debug >= 2)
			print(sprintf("trig: seq %g lands on %s, landing %g%s\n", seq, bh_ent[g - 1].model, bh_cnt,
			              (bh_unk & BH_UNK_CNT) ? " at least" : ""));
	}
	else
		bh_t = bh_t + ticks;
	e = bh_ent[g - 1];
	lim = (e.bh_limit > 0) ? e.bh_limit : bh_lim;
	tick = serverkeyfloat("pm_ticrate");
	if (tick <= 0)
		tick = PM_TICK;
	if (bh_t * tick + 0.0001 >= lim)
		BH_Send(e, seq);
	else if (e.bh_land > 0)
	{
		if (!(bh_unk & BH_UNK_CNT))
		if (bh_cnt > e.bh_land)
			BH_Send(e, seq);
	}
};

// A replay starts: row is the acked command's, -1 where this replay is not the lobby's history.
void(float row) BH_Seed =
{
	if (!bh_n)
		return;
	bh_lim = serverkeyfloat("fs_bhop");
	if (row < 0 || !bh_ring)
	{
		bh_on = bh_t = bh_last = bh_cnt = 0;
		bh_unk = BH_UNK_ON | BH_UNK_CNT;
		return;
	}
	row = row * 5;
	bh_on   = bh_ring[row];
	bh_t    = bh_ring[row + 1];
	bh_last = bh_ring[row + 2];
	bh_cnt  = bh_ring[row + 3];
	bh_unk  = bh_ring[row + 4];
};

void(float row) BH_Save =
{
	if (!bh_n || !bh_ring)
		return;
	row = row * 5;
	bh_ring[row]     = bh_on;
	bh_ring[row + 1] = bh_t;
	bh_ring[row + 2] = bh_last;
	bh_ring[row + 3] = bh_cnt;
	bh_ring[row + 4] = bh_unk;
};

// A warp op moved the body at this command.
void() BH_Warp =
{
	bh_unk = bh_unk | BH_UNK_ON;
};
