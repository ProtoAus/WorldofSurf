// P2216: Lex's joke ramp feedback, live play only (not replays or spectating).
//  GHEY: a board on the less ridden face of a two-sided ramp. "Ridden" is the ramp-wear
//   atlas (R ride + G scratch, every 2nd texel) summed over each chart's block, per texel;
//   the far face is any steep chart facing away whose sphere touches this one, each lying
//   behind the other's plane (that excludes ramps facing each other across a gap).
//   Wrong side = own density < hud_ghey_ratio of the far side's, and the far side at least
//   JK_MINDENS. Each one in a row is 2 semitones higher (12 at most); any other board on
//   a known face resets the run. Maps without a ramp-wear bake never say it.
//  Crash screen: a hard impact against a wall. A ramp board is not a crash.
#define JK_GHEY_SND   "ftesurf/joke_ghey.wav"
#define JK_WASTED_SND "ftesurf/joke_wasted.wav"
#define JK_DIED_SND   "ftesurf/joke_died.wav"
#define JK_MINDENS    0.02
#define JK_GHEY_T     1.4
#define JK_WASTED_T   3.4
#define JK_DIED_T     4.2

float jk_font, jk_fontgen;
// side scores, one per ramp-wear chart, for the load named by jk_key
string jk_key;
float jk_alloc, jk_reading, jk_done, jk_failed;
float *jk_sum;          // (R + G) / 255 over the chart's sampled texels
float *jk_px;           // sampled texels; 0 = a plain chart (no wear of its own)
int *jk_img;
float jk_w, jk_h, jk_s, jk_y, jk_x0, jk_x1, jk_y1;
// effects
float jk_streak, jk_g_t0, jk_g_n;
float jk_c_t0, jk_c_kind;   // 1 WASTED, 2 YOU DIED
// Keep a short time window, not a fixed number of rendered frames.
#define JK_WALL_WINDOW 0.18
#define JK_RAMP_MIN_NZ 0.10  // Source mover's steepest surfable face
float jk_have, jk_pk, jk_pkt, jk_teleseq, jk_saveseq, jk_rampuntil;
vector jk_pko, jk_pkv;
vector jk_pro, jk_prv;      // the last frame not losing speed fast: the move just before the loss
float jk_lh, jk_lt;
// Losing more than this share of horizontal speed a second is not a steady frame: Source friction is 4/s, a
// 25% loss in one 15 ms tick reads 17/s on interpolated frames (7.5/s even at 30 fps).
#define JK_STEADY_RATE 6

// P2228: off unless asked for (players could not find the switch), and only in surf mode (bhop's walls
// and landings are not crashes).  A new name, because hud_crash 3 / hud_ghey 1 are already saved in configs.
float() Joke_On =
{
	local string mode;
	if (!cvar("hud_jokes")) return FALSE;
	mode = serverkey("gamemode");
	return (mode == "" || mode == "surf");
};

// P2294: cl_ragdoll_crash 1 = with a skeletal avatar, a wall crash ragdolls even with the joke screens off (and with
// no WASTED / YOU DIED unless they are on). Surf maps only, as the jokes.
float() QP_RagdollCrash =
{
	local string mode;
	if (!cvar("cl_ragdoll_crash") || !qp_mi || !cvar("cl_ragdoll_enabled")) return FALSE;
	mode = serverkey("gamemode");
	return (mode == "" || mode == "surf");
};

// The crash overlay's mode (1 WASTED, 2 YOU DIED, 3 either), or 0 when the joke text is off.
float() Joke_CrashText =
{
	local float crash;
	crash = Joke_On() ? floor(cvar("hud_crash")) : 0;
	return (crash >= 1 && crash <= 3) ? crash : 0;
};

float() QP_CrashWanted = { return (Joke_CrashText() || QP_RagdollCrash()); };

void() Joke_Init =
{
	registercvar("hud_jokes", "0", CVAR_ARCHIVE);           // P2228: the master switch
	registercvar("hud_ghey", "1", CVAR_ARCHIVE);
	registercvar("hud_ghey_ratio", "0.35", CVAR_ARCHIVE);
	registercvar("hud_crash", "3", CVAR_ARCHIVE);           // 0 off, 1 WASTED, 2 YOU DIED, 3 either
	registercvar("hud_crash_loss", "0.35", CVAR_ARCHIVE);   // share of entry horizontal speed lost into a wall
	registercvar("hud_crash_speed", "300", CVAR_ARCHIVE);   // u/s going in, at least
	registercvar("hud_joke_volume", "0.8", CVAR_ARCHIVE);
	registercvar("hud_joke_debug", "0", 0);
	registercommand("joke_test");
	precache_sound(JK_GHEY_SND);
	precache_sound(JK_WASTED_SND);
	precache_sound(JK_DIED_SND);
};

void() Joke_ScoreFree =
{
	if (jk_reading) memfree(jk_img);
	if (jk_alloc) { memfree(jk_sum); memfree(jk_px); }
	jk_reading = jk_alloc = jk_done = jk_failed = FALSE;
};

// Reads the atlas once per ramp-wear load, then scores a 16k-texel budget a frame.
void() Joke_ScoreFrame =
{
	local float t, e, budget, x, smin, smax, tmin, tmax, sampled;
	local float t0;
	local int iw, ih, idx, v, row;
	local string key;
	local vector st;

	key = "";
	if (rw_n > 0 && rw_texture != "" && cvar("hud_ghey") && Joke_On()) key = sprintf("%s %s %g", rw_map, rw_texture, rw_n);
	if (strcmp(key, jk_key))
	{
		Joke_ScoreFree();
		if (jk_key != "") strunzone(jk_key);
		jk_key = (key == "") ? "" : strzone(key);
		jk_streak = 0;
		if (key == "") return;
		jk_failed = TRUE;
		if (!checkbuiltin(r_readimage)) return;
		t0 = gettime(1);
		jk_img = r_readimage(rw_texture, iw, ih);
		if (cvar("hud_joke_debug")) print(sprintf("ghey: atlas read in %.0f ms\n", (gettime(1) - t0) * 1000));
		if (iw <= 0i || ih <= 0i) { print("ghey: the ramp-wear atlas could not be read\n"); return; }
		jk_reading = TRUE;
		jk_w = (float)iw; jk_h = (float)ih;
		if (rw_imgw > 0)
		if (jk_w != rw_imgw || jk_h != rw_imgh) { Joke_ScoreFree(); jk_failed = TRUE; return; }
		jk_failed = FALSE;
		jk_sum = memalloc(sizeof(float) * rw_n);
		jk_px = memalloc(sizeof(float) * rw_n);
		jk_alloc = TRUE;
		jk_s = 0; jk_y = -1;
	}
	if (!jk_reading) return;
	budget = 16384;
	while (budget > 0 && jk_s < rw_n)
	{
		if (jk_y < 0)
		{
			smin = tmin = 2; smax = tmax = -1;
			e = (rw_first[jk_s] + rw_cnt[jk_s]) * 3;
			for (t = rw_first[jk_s] * 3; t < e; t = t + 1)
			{
				st = rw_st[t];
				smin = min(smin, st_x); smax = max(smax, st_x);
				tmin = min(tmin, st_y); tmax = max(tmax, st_y);
			}
			jk_x0 = max(0, floor(smin * jk_w)); jk_x1 = min(jk_w, ceil(smax * jk_w));
			jk_y = max(0, floor(tmin * jk_h)); jk_y1 = min(jk_h, ceil(tmax * jk_h));
			jk_sum[jk_s] = jk_px[jk_s] = 0;
			if (jk_x1 - jk_x0 < 2 || jk_y1 - jk_y < 2)
			{
				jk_y = -1; jk_s = jk_s + 1; budget = budget - 8;
				continue;
			}
		}
		row = 0i; sampled = 0;
		for (x = jk_x0; x < jk_x1; x = x + 2)
		{
			idx = (int)(jk_y * jk_w + x);
			v = jk_img[idx];
			row = row + (v & 255i) + ((v >> 8i) & 255i);
			sampled = sampled + 1;
		}
		jk_sum[jk_s] = jk_sum[jk_s] + (float)row / 255;
		jk_px[jk_s] = jk_px[jk_s] + sampled;
		budget = budget - sampled - 4;
		jk_y = jk_y + 2;
		if (jk_y >= jk_y1) { jk_y = -1; jk_s = jk_s + 1; }
	}
	if (jk_s < rw_n) return;
	memfree(jk_img);
	jk_reading = FALSE;
	jk_done = TRUE;
	if (cvar("hud_joke_debug")) print(sprintf("ghey: %s scored, %g ramp faces\n", rw_map, rw_n));
};

vector(vector n) Joke_Up = { return (n_z < 0) ? -n : n; };

vector(vector a, vector b) Joke_Cross =
{
	return [a_y * b_z - a_z * b_y, a_z * b_x - a_x * b_z, a_x * b_y - a_y * b_x];
};

// How far p sits outside edge a->b of a triangle with winding normal tn (<= 0 inside).
float(vector a, vector b, vector p, vector tn) Joke_EdgeOut =
{
	local vector inward;
	inward = Joke_Cross(tn, b - a);
	if (vlen(inward) < 0.001) return 0;
	return 0 - (p - a) * normalize(inward);
};

// The chart whose triangle the hull's support corner p rests on (board plane n), or -1.
float(vector p, vector n) Joke_FindChart =
{
	local float s, t, e, best, bestd, d;
	local vector v0, v1, v2, tn;

	best = -1; bestd = 8;
	for (s = 0; s < rw_n; s = s + 1)
	{
		if (vlen(p - rw_cen[s]) > rw_rad[s] + 48) continue;
		e = rw_first[s] + rw_cnt[s];
		for (t = rw_first[s]; t < e; t = t + 1)
		{
			v0 = rw_pos[t * 3]; v1 = rw_pos[t * 3 + 1]; v2 = rw_pos[t * 3 + 2];
			tn = Joke_Cross(v1 - v0, v2 - v0);
			if (vlen(tn) < 0.001) continue;
			tn = normalize(tn);
			if (fabs(tn * n) < 0.98) continue;
			d = fabs((p - v0) * tn);
			if (d >= bestd) continue;
			// the hull's corner may hang 16 u over an edge (rampwear.py's touched())
			if (Joke_EdgeOut(v0, v1, p, tn) > 16) continue;
			if (Joke_EdgeOut(v1, v2, p, tn) > 16) continue;
			if (Joke_EdgeOut(v2, v0, p, tn) > 16) continue;
			best = s; bestd = d;
		}
	}
	return best;
};

// 1 wrong side, 0 right side or a one-sided ramp, -1 unknown.
float(float a) Joke_Verdict =
{
	local float j, asum, apx, osum, opx, no, da, db;
	local vector na, nb, ha, hb, ca;

	na = Joke_Up(rw_nrm[rw_first[a]]);
	if (na_z <= 0.05 || na_z >= 0.75) return -1;
	ha = normalize([na_x, na_y, 0]);
	ca = rw_cen[a];
	asum = jk_sum[a]; apx = jk_px[a];
	osum = opx = no = 0;
	for (j = 0; j < rw_n; j = j + 1)
	{
		if (j == a) continue;
		if (vlen(rw_cen[j] - ca) > rw_rad[a] + rw_rad[j] + 16) continue;
		nb = Joke_Up(rw_nrm[rw_first[j]]);
		if (fabs(nb * na) > 0.98)
		if (fabs(na * (rw_cen[j] - ca)) < 4)
		{
			asum = asum + jk_sum[j]; apx = apx + jk_px[j];     // the same face, split
			continue;
		}
		if (nb_z <= 0.05 || nb_z >= 0.75) continue;
		hb = normalize([nb_x, nb_y, 0]);
		if (ha * hb > -0.3) continue;
		if (na * (rw_cen[j] - ca) > -4) continue;
		if (nb * (ca - rw_cen[j]) > -4) continue;
		osum = osum + jk_sum[j]; opx = opx + jk_px[j]; no = no + 1;
	}
	da = (apx > 0) ? asum / apx : 0;
	db = (opx > 0) ? osum / opx : 0;
	if (cvar("hud_joke_debug"))
		print(sprintf("ghey: face %g own %.3f far %.3f (%g faces)\n", a, da, db, no));
	if (!no) return 0;
	if (da >= db) return 0;
	if (db >= JK_MINDENS && da < bound(0.05, cvar("hud_ghey_ratio"), 1) * db) return 1;
	return -1;
};

void(string sample, float pitch) Joke_Sound =
{
	local float volume;
	volume = bound(0, cvar("hud_joke_volume"), 1);
	if (volume <= 0) return;
	sound(world, CHAN_AUTO, sample, volume, ATTN_NONE, pitch, SOUNDFLAG_NOSPACIALISE | SOUNDFLAG_NOREVERB);
};

void() Joke_CutCrash =
{
	jk_c_kind = 0;
	jk_have = FALSE;
	jk_rampuntil = 0;
};

void() Joke_Ghey =
{
	jk_streak = min(jk_streak + 1, 12);
	jk_g_t0 = cltime; jk_g_n = jk_streak;
	Joke_Sound(JK_GHEY_SND, 100 * pow(2, (jk_streak - 1) * 2 / 12));
};

float(float kind, float replace) Joke_Crash =
{
	if (!replace && jk_c_kind)
	if (cltime < jk_c_t0 + (jk_c_kind == 2 ? JK_DIED_T : JK_WASTED_T)) return FALSE;
	if (kind == 3) kind = (random() < 0.5) ? 1 : 2;
	jk_c_kind = kind; jk_c_t0 = cltime;
	Joke_Sound(kind == 2 ? JK_DIED_SND : JK_WASTED_SND, 100);
	return TRUE;
};

void() Joke_StickCrash =
{
	local float kind;
	Joke_CutCrash();
	kind = Joke_CrashText();
	if (kind) Joke_Crash(kind, TRUE);
};

// Board_Frame, after Board_Compute for a live graded board.
void(vector org, vector n) Joke_Board =
{
	local float a, verdict, zoff;
	local vector p;

	if (rec_wt_on || board_ov_spec || spc_hud || spc_stat > 0) return;     // your own board only
	if (!Joke_On() || !cvar("hud_ghey") || !jk_done || !rw_alloc) return;
	if (strcmp(sprintf("%s %s %g", rw_map, rw_texture, rw_n), jk_key)) return;   // reloaded since scoring
	n = Joke_Up(normalize(n));
	zoff = FS_MovementProfileGoldSrc(serverkey("*movementprofile")) ? -36 : 0;
	p = org + [fabs(n_x) > 0.001 ? (n_x > 0 ? -16 : 16) : 0, fabs(n_y) > 0.001 ? (n_y > 0 ? -16 : 16) : 0, zoff];
	a = Joke_FindChart(p, n);
	if (a < 0)
	{
		if (cvar("hud_joke_debug")) print("ghey: board on no ramp-wear face\n");
		return;
	}
	verdict = Joke_Verdict(a);
	if (verdict == 1) Joke_Ghey();
	else if (verdict == 0) jk_streak = 0;
};

// The probe hull: the player's (GoldSrc's origin is the hull centre).
float jk_hzoff, jk_hlost, jk_hinto, jk_hup;
vector jk_hmin, jk_hmax, jk_hn, jk_he;
void(float ducked) Joke_Hull =
{
	local float height;
	jk_hzoff = 0;
	if (FS_MovementProfileGoldSrc(serverkey("*movementprofile")))
	{
		jk_hzoff = ducked ? -18 : -36;
		height = -2 * jk_hzoff;
	}
	else
	{
		height = serverkeyfloat(ducked ? "pm_duckheight" : "pm_standheight");
		if (height <= 0) height = ducked ? 45 : 62;
	}
	jk_hmin = [-16, -16, jk_hzoff];
	jk_hmax = [16, 16, jk_hzoff + height];
};

// A hull trace also stops on the vertical bevel of a seam between two ramp brushes, where no wall is. Point
// traces across the hull's leading side (every 8 units feet to head, every 3.9 across, to the probe hull's edge)
// for a real near-vertical face within 6 units, facing as the hit did: a ledge, a corner or an edge meets only
// part of that side (P2265 looked along the centre, 28-49 units up, and missed them).
float(vector end, vector n) Joke_RealFace =
{
	local vector d, side, c, p;
	local float i, j, z;
	d = normalize([n_x, n_y, 0]);
	if (d == '0 0 0') return FALSE;
	side = [-d_y, d_x, 0];
	c = end - d * (jk_hmax_x / max(fabs(d_x), fabs(d_y)));     // where -d leaves the hull's square
	for (i = 0; i < 12; i += 1)
	{
		z = min(jk_hmin_z + 1.5 + 8 * i, jk_hmax_z - 1);
		for (j = -4; j <= 4; j += 1)
		{
			p = c + side * (j * 3.875) + [0, 0, z];
			traceline(p + d * 2, p - d * 6, MOVE_NOMONSTERS, world);
			if (trace_fraction < 1 && !trace_startsolid && trace_plane_normal_z < JK_RAMP_MIN_NZ && trace_plane_normal_z > -0.7)
			if ([trace_plane_normal_x, trace_plane_normal_y, 0] * d >= 0.6)
			{
				jk_hup = z - jk_hmin_z;
				return TRUE;
			}
		}
		if (z >= jk_hmax_z - 1) break;
	}
	return FALSE;
};

// One hull sweep (0.5 in from the hull, so a body touching a face does not start in it); keeps the biggest loss
// into a real face. Floors, ramp faces and ceilings never count.
void(vector start, vector end, vector prev, vector vel) Joke_TryFace =
{
	local float into, lost;
	local vector n, e;
	tracebox(start, jk_hmin + '0.5 0.5 1', jk_hmax - '0.5 0.5 0.5', end, MOVE_NOMONSTERS, world);
	n = trace_plane_normal;
	e = trace_endpos;
	if (trace_fraction >= 1 || trace_startsolid || n_z >= JK_RAMP_MIN_NZ || n_z <= -0.7) return;
	into = -(prev * n);
	lost = into - max(0, -(vel * n));
	if (lost <= jk_hlost) return;
	if (!Joke_RealFace(e, n)) return;      // separate: QC's || runs both sides
	jk_hlost = lost; jk_hinto = into; jk_hn = n; jk_he = e;
};

// P2481: what the move hit, wherever it is on the body (Lex: nothing straight ahead, a ledge at the feet, a
// corner). The straight line from the last frame before the loss, as far as the body got (at most 4 ticks of it)
// plus 4: the move as it would have gone. Then from the body now along the speed it lost: a stop spread over
// interpolated frames ends at the face. Returns the speed lost into that face (0: none); Joke_Hull first.
float(vector pre, vector prev, vector org, vector vel) Joke_HitFace =
{
	local vector dv;
	jk_hlost = 0;
	jk_hn = '0 0 0';
	if (prev != '0 0 0') Joke_TryFace(pre, pre + normalize(prev) * (min(vlen(org - pre), vlen(prev) * 0.06) + 4), prev, vel);
	dv = prev - vel;
	dv_z = 0;
	if (vlen(dv) > 1) Joke_TryFace(org, org + normalize(dv) * 6, prev, vel);
	return jk_hlost;
};

// Compare to the fastest recent frame; interpolation can spread one actual
// wall stop over several render frames.
void(vector org, vector vel, float mtype) Joke_Frame =
{
	local float dt, h1, crash, need, into, lost, seq, entryspeed, exitspeed, candoll, hard, bump;
	local vector dv, normal, center, delta;

	crash = Joke_CrashText();
	if ((!crash && !QP_RagdollCrash()) || mtype != MOVETYPE_WALK || getstatf(STAT_FS_HOLD) || getstatf(STAT_FS_PIN) > 0 || SaveEvent_Pending())
	{
		jk_have = FALSE;
		jk_rampuntil = 0;
		return;
	}
	seq = SaveEvent_Seq();
	h1 = vlen([vel_x, vel_y, 0]);
	dt = cltime - jk_pkt;
	delta = org - jk_pko;
	if (jk_teleseq != tg_teleseq || dt < 0 || (seq != jk_saveseq && FS_SlopOp(SaveEvent_Slop()) == SLOP_LOADED))
	{
		jk_have = FALSE;
		jk_rampuntil = 0;
	}
	if (dt > JK_WALL_WINDOW || vlen(delta) > max(jk_pk, vlen(jk_pkv)) * max(0, dt) + 32)
		jk_have = FALSE;
	jk_saveseq = seq;
	jk_teleseq = tg_teleseq;
	if (pmove_rampcontact ? pmove_rampcontact > 0 : getstatf(STAT_FS_RAMPCONTACT))
		jk_rampuntil = cltime + JK_WALL_WINDOW;
	need = jk_pk * bound(0.05, cvar("hud_crash_loss"), 1);
	dv = jk_pkv - vel;
	hard = (jk_pk >= cvar("hud_crash_speed") && vlen([dv_x, dv_y, 0]) >= max(25, need));
	bump = (qp_ragman && rm_eyes && !qp_doll && jk_pk - h1 >= RM_BUMP && qp_self.rm_zap_until <= cltime);
	if (jk_have && dt > 0 && (hard || bump))
	{
		Joke_Hull(getstatf(STAT_FS_PMFLAGS) & PMF_DUCKED);
		lost = Joke_HitFace(jk_pro, jk_prv, org, vel);
		into = jk_hinto;
		normal = jk_hn;
		center = jk_he + [0, 0, jk_hzoff];
		// Judged from the move that hit, not the peak: friction before it is not the wall's.
		entryspeed = vlen(jk_prv);
		exitspeed = vlen(vel);
		need = vlen([jk_prv_x, jk_prv_y, 0]) * bound(0.05, cvar("hud_crash_loss"), 1);
		if (cvar("hud_joke_debug") >= 2)
			print(sprintf("crash: candidate %.0f -> %.0f u/s, body %v, face %v lost %.0f at %.0f up\n",
			              entryspeed, exitspeed, org, normal, lost, lost > 0 ? jk_hup : 0));
		if (lost > 0)
		{
			// Require real 3D speed loss, not horizontal speed redirected upwards.
			// Do not cap the remaining speed: a hard hit can leave a fast wall slide.
			hard = (hard && lost >= max(85, need) && entryspeed - exitspeed >= max(70, entryspeed * 0.25));
			if (hard || (bump && lost >= RM_BUMP && entryspeed - exitspeed >= RM_BUMP))
			{
				// A nearby wall is ambiguous during a ramp redirect. A fast, steep
				// climb can also outlast the contact bit (e.g. after a ramp launch).
				// Still count a verified wall that kills most of the speed.
				if (exitspeed > entryspeed * 0.5 && (cltime < jk_rampuntil || vel_z > max(400, exitspeed * 0.7)))
				{
					if (cvar("hud_joke_debug") >= 2) print(sprintf("crash: ramp redirect (%.0f -> %.0f u/s, vertical %.0f)\n", entryspeed, exitspeed, vel_z));
					jk_have = FALSE;
				}
				else
				{
					// Keep the peak: the rest of this stop may arrive next frame.
					if (!hard) { RM_Zap(qp_self); return; }
					if (cvar("hud_joke_debug")) print(sprintf("crash: wall took %.0f of %.0f u/s into face (%.0f -> %.0f u/s)\n", lost, into, entryspeed, exitspeed));
					if (!qp_doll && !qp_wallat && !btl_on)    // P2509: Battle/Bomb Surf have no wall crashes
					{
						// P2294: a doll knocks the hats off itself and keeps them with the body (QP_StartDoll)
						candoll = QP_CanStartDoll();
						if (!candoll) Hats_KnockOff(player_localnum, world, '0 0 0', jk_pkv, normal);
						if (crash)
						{
							if (Joke_Crash(crash, candoll))    // impact sound and blood even without a doll
								QP_QueueCrash(center, normal, jk_pkv, lost, jk_c_t0 + (jk_c_kind == 2 ? JK_DIED_T : JK_WASTED_T));
						}
						else if (candoll)
						{   // P2294: the plain ragdoll, no text or sting
							jk_c_kind = 0;
							jk_c_t0 = cltime;
							QP_QueueCrash(center, normal, jk_pkv, lost, cltime + JK_WASTED_T);
						}
					}
					jk_have = FALSE;
				}
			}
		}
	}
	if (!jk_have || cltime <= jk_lt || jk_lh - h1 <= jk_lh * JK_STEADY_RATE * (cltime - jk_lt)) { jk_pro = org; jk_prv = vel; }
	jk_lh = h1;
	jk_lt = cltime;
	if (!jk_have || h1 >= jk_pk)
	{
		jk_have = TRUE; jk_pk = h1; jk_pko = org; jk_pkv = vel; jk_pkt = cltime;
	}
};

// P2294: any key or click (not a repeat, not mouse motion) leaves the crash screen and camera at once, back to
// you; hud_crash_skip 0 keeps them. The first 0.4 s are kept, or a strafe key held into the wall would skip it.
#define JK_SKIP_GRACE 0.4
void(float scanx) Joke_SkipKey =
{
	local float since;
	if (!cvar("hud_crash_skip") && !cvar("hud_crash_hold")) return;   // P2322: a held camera always leaves on a key
	if (QP_Out()) return;       // P2699
	if (qp_doll && qp_camready) since = cltime - qp_dollborn;
	else if (jk_c_kind && cltime - jk_c_t0 < (jk_c_kind == 2 ? JK_DIED_T : JK_WASTED_T)) since = cltime - jk_c_t0;
	else return;
	if (since < JK_SKIP_GRACE) return;
	if (cvar("hud_joke_debug")) print(sprintf("crash: skipped by key %g after %.2fs\n", scanx, since));
	if (qp_doll || qp_wallat) QP_CutCrash();     // the body stays (to the pile when pile-up is on)
	else Joke_CutCrash();
};

void() Joke_FontCheck =
{
	if (jk_fontgen == ui_font_gen) return;
	jk_fontgen = ui_font_gen;
	// The display ladder stops at 80 px; these are drawn up to ~200.
	// Local linear sampler for the giant animated letters, even if the
	// rest of the HUD is intentionally using nearest-neighbour filtering.
	jk_font = loadfont("fsjoke_smooth", Font_Faces(FONT_FACE_DISP), "pixels=1 linear=1 96 160 224", -1, 0, 0);
	if (!jk_font) jk_font = ui_font_display;
};

// P2294: QP_WarmDraw, into its target: the crash words at the font's three sizes, so the first crash makes no glyphs.
void() Joke_Warm =
{
	local float i, sz;
	Joke_FontCheck();
	drawfont = jk_font;
	for (i = 0; i < 3; i += 1)
	{
		sz = (i == 0) ? 96 : ((i == 1) ? 160 : 224);
		drawstring('0 0 0', "WASTED", [sz, sz], '0.86 0.12 0.10', 1, 0);
		drawstring('0 0 0', "YOU DIED", [sz, sz], '0.66 0.08 0.07', 1, 0);
		drawstring('0 0 0', "GHEY x0123456789", [sz, sz], '1 0.28 0.72', 1, 0);
	}
	Font_Reset();
};

// Text centred on c, with a dark outline when ring > 0. Letters spaced by track * size.
void(vector c, string s, float sz, vector rgb, float a, float ring, float track, float flag) Joke_Text =
{
	local float w, i, n, x;
	local vector p, d;
	local string ch;

	n = strlen(s);
	w = stringwidth(s, FALSE, [sz, sz]) + track * sz * (n - 1);
	p = c - [w * 0.5, sz * 0.5, 0];
	for (i = 0; i < 8; i = i + 1)
	{
		if (ring <= 0) break;
		d = [cos(i * 0.785398) * ring, sin(i * 0.785398) * ring, 0];
		if (track == 0) drawstring(p + d, s, [sz, sz], '0 0 0', a * 0.85, 0);
		else
		{
			x = p_x;
			for (n = 0; n < strlen(s); n = n + 1)
			{
				ch = substring(s, n, 1);
				drawstring([x, p_y] + d, ch, [sz, sz], '0 0 0', a * 0.85, 0);
				x = x + stringwidth(ch, FALSE, [sz, sz]) + track * sz;
			}
		}
	}
	if (track == 0) { drawstring(p, s, [sz, sz], rgb, a, flag); return; }
	x = p_x;
	for (n = 0; n < strlen(s); n = n + 1)
	{
		ch = substring(s, n, 1);
		drawstring([x, p_y], ch, [sz, sz], rgb, a, flag);
		x = x + stringwidth(ch, FALSE, [sz, sz]) + track * sz;
	}
};

void(vector scr) Joke_DrawGhey =
{
	local float t, k, u, sz, a, base, pop, shake;
	local vector c;

	t = cltime - jk_g_t0;
	if (!jk_g_n || t < 0 || t > JK_GHEY_T) return;
	base = scr_y * 0.13 * (1 + 0.05 * (jk_g_n - 1));
	a = bound(0, (JK_GHEY_T - t) / 0.35, 1);
	shake = 10 * pow(2.718282, -t / 0.12) * scr_y / 1080;
	c = [scr_x * 0.5 + (random() * 2 - 1) * shake, scr_y * 0.42 + (random() * 2 - 1) * shake, 0];
	if (t < 0.08) drawfill('0 0 0', scr, '1 0.6 0.85', 0.18 * (1 - t / 0.08), 0);
	// the impact rings: copies over it, growing and fading, one every 70 ms
	for (k = 0; k < 3; k = k + 1)
	{
		u = (t - k * 0.07) / 0.55;
		if (u < 0 || u > 1) continue;
		sz = base * (1 + 1.6 * (1 - (1 - u) * (1 - u)));
		Joke_Text(c, "GHEY", sz, '1 0.45 0.8', 0.65 * (1 - u) * a, 0, 0, DRAWFLAG_ADD);
	}
	pop = 1 + 0.55 * pow(2.718282, -t / 0.07);
	Joke_Text(c, "GHEY", base * pop, '1 0.28 0.72', a, max(2, base * 0.035), 0, 0);
	if (jk_g_n >= 2)
		Joke_Text(c + [0, base * 0.72, 0], sprintf("x%g", jk_g_n), base * 0.38, '1 1 1', a, 2, 0, 0);
};

void(vector scr) Joke_DrawCrash =
{
	local float t, a, sz, i, band, y, f, u;
	local vector c;

	t = cltime - jk_c_t0;
	if (!jk_c_kind) return;
	c = scr * 0.5;
	if (qp_camready) c_y = scr_y * 0.23; // keep the body and the floor in view
	if (jk_c_kind == 1)
	{
		if (t < 0 || t > JK_WASTED_T) return;
		a = bound(0, t / 0.45, 1) * bound(0, (JK_WASTED_T - t) / 0.6, 1);
		drawfill('0 0 0', scr, '0.32 0.32 0.32', (qp_camready ? 0.30 : 0.50) * a, 0);
		drawfill('0 0 0', scr, '0 0 0', (qp_camready ? 0.10 : 0.18) * a, 0);
		if (t < 0.45) return;
		sz = scr_y * (qp_camready ? 0.11 : 0.15) * (1 + 0.18 * pow(2.718282, -(t - 0.45) / 0.09));
		Joke_Text(c, "WASTED", sz, '0.86 0.12 0.10', a, max(3, sz * 0.03), 0.04, 0);
		return;
	}
	if (t < 0 || t > JK_DIED_T) return;
	a = bound(0, t / 0.8, 1) * bound(0, (JK_DIED_T - t) / 0.8, 1);
	band = scr_y * (qp_camready ? 0.12 : 0.16);
	drawfill([0, c_y - band * 0.5, 0], [scr_x, band, 0], '0 0 0', 0.8 * a, 0);
	f = band * 0.6 / 32;                  // feathered edges, 32 smoothstep strips a side
	for (i = 0; i < 32; i = i + 1)
	{
		u = 1 - (i + 0.5) / 32;
		y = band * 0.5 + f * i;
		drawfill([0, c_y - y - f, 0], [scr_x, f, 0], '0 0 0', 0.8 * a * u * u * (3 - 2 * u), 0);
		drawfill([0, c_y + y, 0], [scr_x, f, 0], '0 0 0', 0.8 * a * u * u * (3 - 2 * u), 0);
	}
	sz = scr_y * (qp_camready ? 0.09 : 0.11) * (1 + 0.06 * t / JK_DIED_T);
	Joke_Text(c, "YOU DIED", sz, '0.66 0.08 0.07', bound(0, (t - 0.25) / 1.4, 1) * a, 0, 0.12, 0);
};

// cl_main's HUD pass, under the replay chrome.
void(vector scr) Joke_Draw =
{
	local float sz, w;
	local string hint;
	if ((jk_g_n && cltime - jk_g_t0 <= JK_GHEY_T) || (jk_c_kind && cltime - jk_c_t0 <= JK_DIED_T))
	{
		Joke_FontCheck();
		drawfont = jk_font;
		Joke_DrawCrash(scr);
		Joke_DrawGhey(scr);
		Font_Reset();
	}
	if (!qp_camready || !qp_doll.qr_batted || cltime - qp_dollborn < JK_SKIP_GRACE || QP_Out()) return;
	if (!cvar("hud_crash_hold") && !cvar("hud_crash_skip")) return;
	hint = "Press any key to get up";
	Font_Set(ui_font_ui);
	sz = Font_Px(bound(16, scr_y * 0.025, 32));
	w = stringwidth(hint, TRUE, [sz, sz]) + sz * 1.5;
	drawfill([(scr_x - w) * 0.5, scr_y * 0.79 - sz * 0.4], [w, sz * 1.8], '0.03 0.04 0.06', 0.84, 0);
	HUD_TextC([scr_x * 0.5, scr_y * 0.79], hint, sz, '1 0.9 0.66', 1);
	Font_Reset();
};

float(float cmdargc) Joke_Command =
{
	local string what;
	local float k;
	local vector n, c;
	if (strcmp(argv(0), "joke_test")) return FALSE;
	what = argv(1);
	k = stof(argv(2));
	if (!strcmp(what, "face") || !strcmp(what, "goto"))
	{
		if (!jk_done || k < 0 || k >= rw_n || k != floor(k)) { print("ghey: no scored face by that number\n"); return TRUE; }
		n = Joke_Up(rw_nrm[rw_first[k]]);
		c = rw_cen[k];
		if (!strcmp(what, "goto"))      // fall onto it from 120 u up (setpos: practice, keeps nothing)
			localcmd(sprintf("setpos %g %g %g\n", c_x + (n_x > 0 ? 16 : -16), c_y + (n_y > 0 ? 16 : -16), c_z + 120));
		print(sprintf("ghey: face %g sum %.3f px %g centre %v normal %v\n", k, jk_sum[k], jk_px[k], c, n));
		return TRUE;
	}
	if (!strcmp(what, "ghey")) Joke_Ghey();
	else if (!strcmp(what, "wasted")) Joke_Crash(1, !qp_doll && !qp_wallat);
	else if (!strcmp(what, "died")) Joke_Crash(2, !qp_doll && !qp_wallat);
	else if (!strcmp(what, "reset")) jk_streak = 0;
	else if (!strcmp(what, "skip")) Joke_SkipKey(32);    // P2294 tests: as a press of space
	else if (!strcmp(what, "status"))
	{
		print(sprintf("ghey: %s faces %g scored %g done %g failed %g streak %g\n", rw_map, rw_n, jk_s, jk_done, jk_failed, jk_streak));
		print(sprintf("ghey: atlas %s %gx%g\n", rw_texture, jk_w, jk_h));
	}
	else print("joke_test ghey | wasted | died | reset | skip | status | face <n> | goto <n>\n");
	return TRUE;
};
