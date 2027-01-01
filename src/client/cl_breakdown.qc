/*
  cl_breakdown.qc -- the Surf Analyser: the attempt that just ended, section by section.

  Start, air, ramp 1, air, ramp 2 ... as the reference rides them. Each section is
  judged on what happened IN it (cl_adviser.qc's numbers), so one bad ramp does not
  paint everything after it red. Words, not units: a beginner reads one sentence on
  what went wrong and one on what to try. The numbers stay in `compare adviser`.

  Everything shown is copied at the fail: the trail it came from is cleared a second
  into the next run, and the analyser outlives that.
*/
#define BD_RAMPS  6             // ramps shown; a longer route shows those around the fail
#define BD_SECS   15            // start and its jump, air + ramp each, the way to the finish
#define BD_RUNS   6             // you, the reference, up to four more good runs
#define BD_PTS    48            // points kept a section
#define BD_ALL    128           // ramps of a route looked at
#define BD_TRIES  20
#define BD_BLUE   '0.36 0.66 0.96'      // the good runs, everywhere; white is you
#define BD_TOUCH  400           // units from their landing that still is the same ramp

#define BDK_START 0
#define BDK_AIR   1
#define BDK_RAMP  2
#define BDK_END   3

#define BDS_NONE  0             // not reached
#define BDS_GOOD  1
#define BDS_SOME  2
#define BDS_BAD   3
#define BDS_ENDED 4
#define BDS_BLANK 5             // passed, but not comparable
#define BD_HEAVY  30            // units of height lost (or missed by) that count as bad

float bd_on, bd_n, bd_sel, bd_fix, bd_end, bd_runs, bd_done, bd_w0, bd_nw, bd_last, bd_ref, bd_split;
float bd_kind[BD_SECS], bd_ramp[BD_SECS], bd_state[BD_SECS], bd_score[BD_SECS];
float bd_x[BD_SECS], bd_w[BD_SECS];
string bd_word[BD_SECS], bd_what[BD_SECS], bd_try[BD_SECS];
string bd_title, bd_vs, bd_who, bd_note;
float bd_slot[BD_RUNS], bd_from[BD_RUNS], bd_to[BD_RUNS], bd_jump[BD_RUNS];
float bd_eb[BD_RUNS * (BD_RAMPS + 1)], bd_eo[BD_RUNS * (BD_RAMPS + 1)];    // [0] is the ramp before the first shown
float bd_rb[BD_ALL], bd_ro[BD_ALL], bd_yb[BD_ALL], bd_yo[BD_ALL];
float bd_cnt[BD_RUNS * BD_SECS], bd_len[BD_RUNS * BD_SECS];
vector *bd_pos;
float *bd_spd;
float *bd_tm;
float *bd_pose;
float bd_rev;                   // one more with every result
float bd_one;                   // compared with one chosen run, not with all good ones
vector bd_land, bd_pass, bd_dir;    // where they board the ramp you missed, and where you went by it
float bd_passed, bd_up, bd_side;
float bd_hist[BD_TRIES], bd_histn, bd_histgen, bd_histy, bd_histyg;

string(float i) BD_Name =
{
	if (bd_kind[i] == BDK_START) return "Start";
	if (bd_kind[i] == BDK_AIR) return "Air";
	if (bd_kind[i] == BDK_END) return "Finish";
	return sprintf("Ramp %g", bd_ramp[i]);
};

string(float i) BD_LongName =
{
	if (bd_kind[i] == BDK_START) return bd_split ? "The start" : "The start, up to Ramp 1";
	if (bd_kind[i] == BDK_AIR) return sprintf("In the air before Ramp %g", bd_ramp[i]);
	if (bd_kind[i] == BDK_END) return "From the last ramp to the finish";
	return sprintf("Ramp %g", bd_ramp[i]);
};

void() BD_Free =
{
	local float i;
	for (i = 0; i < BD_SECS; i = i + 1)
	{
		if (bd_word[i] != "") strunzone(bd_word[i]);
		if (bd_what[i] != "") strunzone(bd_what[i]);
		if (bd_try[i] != "") strunzone(bd_try[i]);
		bd_word[i] = bd_what[i] = bd_try[i] = "";
		bd_state[i] = BDS_NONE;
		bd_score[i] = 0;
	}
	if (bd_title != "") strunzone(bd_title);
	if (bd_vs != "") strunzone(bd_vs);
	if (bd_who != "") strunzone(bd_who);
	if (bd_note != "") strunzone(bd_note);
	bd_title = bd_vs = bd_who = bd_note = "";
	bd_on = bd_n = 0;
	for (i = 0; i < BD_RUNS * BD_SECS; i = i + 1) bd_cnt[i] = 0;
};

// The run you chose, inside a sentence.
string() BD_Them = { return (bd_who == "Your PB") ? "your PB" : bd_who; };

// A sentence on "the good runs", for the one you chose.
string(string s) BD_Words =
{
	local string them;
	if (!bd_one) return s;
	them = BD_Them();
	s = strreplace("All good runs stand", strcat(bd_who, " stands"), s);
	s = strreplace("All good runs duck", strcat(bd_who, " ducks"), s);
	s = strreplace("Good runs have", strcat(bd_who, " had"), s);
	s = strreplace("Good runs gain", strcat(bd_who, " gained"), s);
	s = strreplace("This good run", bd_who, s);
	s = strreplace("the good runs do", strcat(them, " does"), s);
	s = strreplace("the good runs", them, s);
	return strreplace("the good run", them, s);
};

// The costliest finding of a section is the one it shows.
void(float i, float score, string word, string what, string advice) BD_Tell =
{
	if (score <= bd_score[i] && bd_word[i] != "") return;
	if (bd_word[i] != "") strunzone(bd_word[i]);
	if (bd_what[i] != "") strunzone(bd_what[i]);
	if (bd_try[i] != "") strunzone(bd_try[i]);
	bd_word[i] = strzone(word);
	bd_what[i] = strzone(BD_Words(what));
	bd_try[i] = (advice == "") ? "" : strzone(advice);
	bd_score[i] = score;
	if (score <= 0) bd_state[i] = BDS_GOOD;
	else bd_state[i] = (score >= BD_HEAVY) ? BDS_BAD : BDS_SOME;
};

string(float metric, float one) BD_Want =
{
	local float lo, hi;
	lo = floor(Adv_Low(metric, one) + 0.5);
	hi = floor(Adv_High(metric, one) + 0.5);
	if (hi <= lo) return sprintf("%.0f", lo);
	return sprintf("%.0f to %.0f", lo, hi);
};

void(float run, float sec, float i0, float i1) BD_Take =
{
	local float n, k, i, b, at, s;
	s = bd_slot[run];
	bd_cnt[run * BD_SECS + sec] = 0;
	if (i0 < 0 || i1 >= ln_n[s] || i1 - i0 < 1) return;
	n = min(BD_PTS, i1 - i0 + 1);
	b = LN_B(s);
	at = (run * BD_SECS + sec) * BD_PTS;
	for (k = 0; k < n; k = k + 1)
	{
		i = b + i0 + floor((i1 - i0) * k / (n - 1) + 0.5);
		bd_pos[at + k] = ln_pos[i];
		bd_spd[at + k] = ln_spd[i];
		bd_tm[at + k] = ln_t[i] - ln_t[b + i0];
		bd_pose[at + k] = ln_pose[i];
	}
	bd_cnt[run * BD_SECS + sec] = n;
	bd_len[run * BD_SECS + sec] = ln_t[b + i1] - ln_t[b + i0];
};

// The samples of run c in section sec; your last section runs on to where you failed.
void(float c, float sec) BD_Section =
{
	local float w, b, o, prev, a, z;
	w = c * (BD_RAMPS + 1) + bd_ramp[sec] - bd_w0;      // bd_ramp counts from 1, [w0] is the ramp before
	a = z = -1;
	if (bd_kind[sec] == BDK_END)
	{
		prev = bd_eo[c * (BD_RAMPS + 1) + bd_nw];
		if (prev >= 0) a = ln_ei[prev];
		z = bd_to[c];
	}
	else
	{
		b = bd_eb[w];
		o = bd_eo[w];
		prev = bd_eo[w - 1];
		if (bd_kind[sec] == BDK_RAMP)
		{
			if (b >= 0) { a = ln_ei[b]; z = (o >= 0) ? ln_ei[o] : bd_to[c]; }
		}
		else
		{
			if (bd_kind[sec] == BDK_START) a = bd_from[c];
			else if (bd_split && bd_ramp[sec] == 1) a = (bd_jump[c] >= 0) ? ln_ei[bd_jump[c]] : -1;
			else if (prev >= 0) a = ln_ei[prev];
			if (bd_kind[sec] == BDK_START && bd_split && bd_jump[c] >= 0) z = ln_ei[bd_jump[c]];
			else if (b >= 0) z = ln_ei[b];
			else if (!c && sec == bd_end) z = bd_to[0];
		}
	}
	if (a < 0 || z < 0) { bd_cnt[c * BD_SECS + sec] = 0; return; }
	BD_Take(c, sec, a, z);
};

// On the stretch their ride covers, give or take: the same ramp, boarded elsewhere.
float(float s, float from, float to, vector p) BD_Beside =
{
	local float i, b;
	b = LN_B(s);
	for (i = ln_ei[from]; i <= ln_ei[to]; i = i + 1)
		if (vlen(ln_pos[b + i] - p) < BD_TOUCH) return TRUE;
	return FALSE;
};

// A section before a ramp: the start, or the flight to it.
void(float pre) BD_JudgeAir =
{
	local float d, prev, other, mine, theirs, lim;
	local string want, hint;
	if (bd_kind[pre] == BDK_START)
	{
		d = Adv_Low(ADV_ENTRY, adv_in[1]) - adv_in[0];
		want = BD_Want(ADV_ENTRY, adv_in[1]);
		if (d > Adv_Limit(ADV_ENTRY, 15, 3))
			BD_Tell(pre, d * (adv_in[0] + d * 0.5) / 800, "Slow", sprintf("You reached Ramp 1 at %.0f speed. Good runs have %s.", adv_in[0], want),
			        "Get more speed from the start. Every ramp after it gets easier.");
		else BD_Tell(pre, 0, "Good", sprintf("You reached Ramp 1 at %.0f speed, like the good runs.", adv_in[0]), "");
		return;
	}
	if (bd_split && pre == 1 && !bd_w0)
	{
		if (!adv_hasair) { bd_state[0] = BDS_BLANK; }
		else
		{
			d = Adv_Low(ADV_LIFT, adv_lift[1]) - adv_lift[0];
			if (d > Adv_Limit(ADV_LIFT, 15, 3))
				BD_Tell(0, d * (adv_lift[0] + d * 0.5) / 800, "Slow", sprintf("You jumped off at %.0f speed. Good runs have %s.", adv_lift[0], BD_Want(ADV_LIFT, adv_lift[1])),
				        "Build more speed before you jump.");
			else BD_Tell(0, 0, "Good", sprintf("You jumped off at %.0f speed, like the good runs.", adv_lift[0]), "");
		}
	}
	mine = theirs = 0;
	lim = 10;
	if (adv_hasair)
	{
		mine = adv_air[0];
		theirs = Adv_Low(ADV_AIR, adv_air[1]);
		want = BD_Want(ADV_AIR, adv_air[1]);
		lim = Adv_Limit(ADV_AIR, 10, 3);
	}
	else
	{
		prev = bd_eo[bd_ramp[pre] - bd_w0 - 1];
		other = bd_eo[BD_RAMPS + 1 + bd_ramp[pre] - bd_w0 - 1];
		if (prev < 0 || other < 0) { bd_state[pre] = BDS_BLANK; return; }
		mine = adv_in[0] - ln_evh[prev];
		theirs = adv_in[1] - ln_evh[other];
		want = sprintf("%.0f", theirs);
	}
	d = theirs - mine;
	if (d <= lim)
	{
		BD_Tell(pre, 0, "Good", mine >= 0 ? sprintf("You gained %.0f speed in the air, like the good runs.", mine) : "Your flight was like the good runs.", "");
		return;
	}
	hint = "Keep turning smoothly with A or D until you land.";
	if (adv_hasair)
	{
		if (Adv_Low(ADV_TIME, adv_time[1]) - adv_time[0] > 0.08) hint = "Your flight was shorter than theirs. Look at how you left the ramp before it.";
		else if (adv_sync[0] >= 0 && adv_sync[0] < 80) hint = "Mouse and key must go the same way: turn left with A, right with D.";
		else if (adv_coverage[0] && adv_actual[0] < adv_ideal[0] * 0.8) hint = "Turn your mouse a bit faster while you hold A or D.";
		else if (adv_coverage[0] && adv_actual[0] > adv_ideal[0] * 1.3) hint = "Turn your mouse a bit slower while you hold A or D.";
	}
	BD_Tell(pre, d * adv_in[0] / 800, "Slow", sprintf("You %s %.0f speed in the air. Good runs gain %s.", mine < 0 ? "lost" : "gained", fabs(mine), want), hint);
};

// How far over (or under, negative) every good run you rode this ramp, on average.
float(float sec) BD_RideHeight =
{
	local float k, c, n, lo, hi, z, sum;
	if (bd_cnt[sec] < 6) return 0;
	sum = 0;
	for (k = 2; k <= 8; k = k + 1)
	{
		lo = 999999;
		hi = -999999;
		for (c = 1; c < bd_runs; c = c + 1)
		{
			n = bd_cnt[c * BD_SECS + sec];
			if (n < 6) continue;
			z = bd_pos[(c * BD_SECS + sec) * BD_PTS + floor((n - 1) * k / 10)] * '0 0 1';
			lo = min(lo, z);
			hi = max(hi, z);
		}
		z = bd_pos[sec * BD_PTS + floor((bd_cnt[sec] - 1) * k / 10)] * '0 0 1';
		if (z > hi) sum = sum + z - hi;
		if (z < lo) sum = sum + z - lo;
	}
	return sum / 7;
};

void(float sec, float missed) BD_JudgeRamp =
{
	local float d, ride, miss, byspeed, v, lim;
	local string high, how;
	v = max(200, adv_speed[0]);
	d = Adv_Low(ADV_BOARD, adv_board[1]) - adv_board[0];
	if (d > Adv_Limit(ADV_BOARD, 15, 5))
	{
		if (adv_along > 48)
			BD_Tell(sec, d, "Late", sprintf("You landed %.0f units too far down the ramp.", adv_along), "Land earlier, where the blue dot is.");
		else if (adv_along < -48)
			BD_Tell(sec, d, "Early", sprintf("You landed %.0f units too early on the ramp.", -adv_along), "Land later, where the blue dot is.");
		else
			BD_Tell(sec, d, "Bump", sprintf("You hit the ramp hard and lost about %.0f speed.", d * 800 / max(200, adv_after[0])),
			        "Come in along the ramp, not into it, so you slide on.");
	}
	ride = Adv_Low(ADV_RIDE, adv_ride[1]) - adv_ride[0];
	if (ride <= Adv_Limit(ADV_RIDE, 20, 5)) ride = 0;
	// Strafing can not fix height in the air: the exit decides where you meet the next ramp.
	miss = Adv_Miss();
	lim = Adv_Limit(ADV_ARRIVE, missed ? 24 : 9999, 16);
	if (fabs(miss) <= lim) miss = 0;
	if (miss)
	{
		byspeed = (adv_vz[0] - adv_vz[1]) * adv_flight;
		d = adv_arrive[0] - adv_arrive[1] - byspeed;        // what the exit's own height adds
		high = (miss > 0) ? "high" : "low";
		if (fabs(d) > fabs(byspeed)) how = (miss > 0) ? "Leave the ramp from lower down." : "Stay higher on the ramp before you leave it.";
		else how = (miss > 0) ? "Point less upward as you leave the ramp." : "Point more upward as you leave the ramp.";
		if (ride && miss < 0)
			BD_Tell(sec, ride - miss, "Low", sprintf("You lost about %.0f speed on the ramp and left it too low. You come in %.0f units under the good runs at Ramp %g.", ride * 800 / v, -miss, bd_ramp[sec] + 1), how);
		else
			BD_Tell(sec, fabs(miss), (miss > 0) ? "High" : "Low", sprintf("You left the ramp too %s. You come in %.0f units %s the good runs at Ramp %g.", high, fabs(miss), miss > 0 ? "over" : "under", bd_ramp[sec] + 1), how);
	}
	if (ride)
	{
		how = "Make one smooth turn that lasts the whole ramp.";
		d = BD_RideHeight(sec);
		if (adv_back[0] > Adv_High(ADV_BACK, adv_back[1]) + 5)
			BD_Tell(sec, ride, "Wobbly", sprintf("You turned back and forth and lost about %.0f speed.", ride * 800 / v), "Make one smooth turn along the ramp.");
		else if (adv_rough[3] >= 0 && adv_rough[2] > Adv_High(ADV_ROUGH, adv_rough[3]) + 20 && adv_coverage[2] > 0)
			BD_Tell(sec, ride, "Jerky", sprintf("Your mouse was jerky and you lost about %.0f speed.", ride * 800 / v), "Move the mouse slower and steadier.");
		else if (fabs(d) >= 12)
			BD_Tell(sec, ride, "Slow", sprintf("You lost about %.0f more speed on the ramp than the good runs, and rode it %.0f units %s.", ride * 800 / v, fabs(d), d > 0 ? "higher" : "lower"),
			        d > 0 ? "Let yourself go lower on the ramp." : "Ride higher on the ramp.");
		else BD_Tell(sec, ride, "Slow", sprintf("You lost about %.0f more speed on the ramp than the good runs.", ride * 800 / v), how);
	}
	if (adv_speed[0] < Adv_Low(ADV_EXIT, adv_speed[1]) - Adv_Limit(ADV_EXIT, 15, 3) && fabs(adv_side) > 48)
		BD_Tell(sec, 15, adv_side > 0 ? "Left" : "Right", sprintf("You left the ramp %.0f units further %s than the good runs.", fabs(adv_side), adv_side > 0 ? "left" : "right"),
		        adv_side > 0 ? "Leave it a bit further right." : "Leave it a bit further left.");
	if (Adv_Odd(ADV_DUCKRIDE, adv_duck[1]))
		BD_Tell(sec, 5, adv_duck[1] > 0.5 ? "Stand" : "Duck", adv_duck[1] > 0.5 ? "You were ducked here. All good runs stand." : "You stood here. All good runs duck.",
		        adv_duck[1] > 0.5 ? "Let go of duck on this ramp." : "Hold duck on this ramp.");
	BD_Tell(sec, 0, "Good", "This ramp was like the good runs.", "");
};

// "166 units too high and 101 too far left"; "" when it is close enough.
string(float up, float side) BD_Off =
{
	local string out;
	out = "";
	if (fabs(up) >= 12) out = sprintf("%.0f units too %s", fabs(up), up > 0 ? "high" : "low");
	if (fabs(side) < 24) return out;
	if (out != "") return strcat(out, sprintf(" and %.0f too far %s", fabs(side), side > 0 ? "left" : "right"));
	return sprintf("%.0f units too far %s", fabs(side), side > 0 ? "left" : "right");
};

// The same as something to do: it must make sense without the picture, on the line you surf under.
string(string lead, float up, float side) BD_Aim =
{
	local string out;
	out = "";
	if (fabs(up) >= 12) out = (up > 0) ? "lower" : "higher";
	if (fabs(side) >= 24)
		out = strcat(out, out == "" ? "" : " and ", side > 0 ? "further right" : "further left");
	return strcat(lead, " ", out, ".");
};

// The direction of run s at sample i, flat.
vector(float s, float i) BD_Heading =
{
	local vector d;
	d = ln_pos[LN_B(s) + min(i + 1, ln_n[s] - 1)] - ln_pos[LN_B(s) + max(0, i - 3)];
	d_z = 0;
	return normalize(d);
};

/*
  The flight the try ended in, or the one to the ramp you slipped off (touch: that
  mark, else -1): where you were as you came to the spot the good run lands on.
*/
void(float sec, float touch) BD_JudgeEnd =
{
	local float i, b, first, along, near, k;
	local vector left, d;
	local string name, off, what;
	bd_passed = FALSE;
	bd_up = bd_side = 0;
	if (bd_kind[sec] == BDK_END)
	{
		BD_Tell(sec, 1, "Ended", "You got past every ramp, but not to the finish.", "Keep going to the finish after the last ramp.");
		bd_state[sec] = BDS_ENDED;
		return;
	}
	name = sprintf("Ramp %g", bd_ramp[sec]);
	i = ln_ei[bd_eb[BD_RAMPS + 1 + bd_ramp[sec] - bd_w0]];
	bd_land = ln_pos[LN_B(bd_slot[1]) + i];
	bd_dir = BD_Heading(bd_slot[1], i);
	left = [-bd_dir_y, bd_dir_x, 0];
	b = LN_B(bd_slot[0]);
	if (touch >= 0)
	{
		bd_passed = TRUE;
		bd_pass = ln_pos[b + ln_ei[touch]];
	}
	else
	{
		first = (bd_kind[sec] == BDK_START || (bd_split && bd_ramp[sec] == 1)) ? bd_from[0] : ln_ei[bd_eo[bd_ramp[sec] - bd_w0 - 1]];
		near = -999999;
		for (i = first; i <= bd_to[0] && !bd_passed; i = i + 1)
		{
			d = ln_pos[b + i] - bd_land;
			along = d * bd_dir;
			d_z = 0;
			if (along > near) { near = along; bd_pass = ln_pos[b + i]; }
			// Across the plane, but not on the far side of a turn.
			if (along >= 0)
				if (vlen(d) < 1500) bd_passed = TRUE;
		}
	}
	bd_up = bd_pass_z - bd_land_z;
	bd_side = (bd_pass - bd_land) * left;
	if (touch >= 0)
	{
		off = BD_Off(bd_up, bd_side);
		if (off == "") BD_Tell(sec, 0, "Good", sprintf("You came onto %s where the good runs do.", name), "");
		else if (fabs(bd_up) * 2 >= fabs(bd_side)) BD_Tell(sec, max(fabs(bd_up), fabs(bd_side) * 0.5), bd_up > 0 ? "High" : "Low", sprintf("You came onto %s %s.", name, off), BD_Aim(strcat("Come onto ", name), bd_up, bd_side));
		else BD_Tell(sec, fabs(bd_side) * 0.5, bd_side > 0 ? "Left" : "Right", sprintf("You came onto %s %s.", name, off), BD_Aim(strcat("Come onto ", name), bd_up, bd_side));
		return;
	}
	if (bd_passed)
	{
		off = BD_Off(bd_up, bd_side);
		if (off == "") BD_Tell(sec, 1, "Missed", sprintf("You were right at %s, but did not land on it.", name), "Let yourself drop onto the ramp from the side.");
		else BD_Tell(sec, 1, "Missed", sprintf("You went past %s %s.", name, off), BD_Aim(sprintf("Come to %s", name), bd_up, bd_side));
		bd_state[sec] = BDS_ENDED;
		return;
	}
	// Short of it: how far off their path the try ended.
	first = ln_ei[bd_eb[BD_RAMPS + 1 + bd_ramp[sec] - bd_w0]];
	i = bd_eo[BD_RAMPS + 1 + bd_ramp[sec] - bd_w0 - 1];
	k = (i >= 0 && bd_ramp[sec] > 1) ? ln_ei[i] : bd_from[1];
	d = ln_pos[b + bd_to[0]];
	near = 999999;
	along = k;
	for (i = k; i <= first; i = i + 1)
	{
		left = ln_pos[LN_B(bd_slot[1]) + i] - d;
		left_z = 0;
		if (vlen(left) < near) { near = vlen(left); along = i; }
	}
	left = BD_Heading(bd_slot[1], along);
	left = [-left_y, left_x, 0];
	d = d - ln_pos[LN_B(bd_slot[1]) + along];
	bd_up = bd_side = 0;
	what = "Your try ended before %s.";
	off = BD_Off(d_z < 0 ? d_z : 0, d * left);
	if (off == "") BD_Tell(sec, 1, "Short", sprintf(what, name), "");
	else BD_Tell(sec, 1, "Short", sprintf("Your try ended before %s, %s.", name, off), BD_Aim(sprintf("On the way to %s, stay", name), d_z < 0 ? d_z : 0, d * left));
	bd_state[sec] = BDS_ENDED;
};

// The ramp you came onto and did not ride to where they leave it.
void(float sec, float touch, float out) BD_JudgeSlip =
{
	local float long, r, along, up, side;
	local vector d, left;
	local string off;
	r = bd_eo[BD_RAMPS + 1 + bd_ramp[sec] - bd_w0];
	long = ln_et[r] - ln_et[bd_eb[BD_RAMPS + 1 + bd_ramp[sec] - bd_w0]];
	if (out >= 0)
		if (ln_et[out] - ln_et[touch] < long * 0.5) out = -1;
	if (out >= 0)
	{
		d = BD_Heading(bd_slot[1], ln_ei[r]);
		left = [-d_y, d_x, 0];
		along = (ln_ep[out] - ln_ep[r]) * d;
		up = (ln_ep[out] - ln_ep[r]) * '0 0 1';
		side = (ln_ep[out] - ln_ep[r]) * left;
		if (fabs(along) > max(fabs(up), fabs(side)))
			BD_Tell(sec, 1, along > 0 ? "Late" : "Early", sprintf("You left Ramp %g %.0f units %s than the good runs.", bd_ramp[sec], fabs(along), along > 0 ? "later" : "earlier"), along > 0 ? "Leave the ramp earlier." : "Stay on the ramp longer.");
		else
		{
			off = BD_Off(up, side);
			BD_Tell(sec, 1, fabs(up) >= fabs(side) ? (up > 0 ? "High" : "Low") : (side > 0 ? "Left" : "Right"), sprintf("You left Ramp %g %s.", bd_ramp[sec], off == "" ? "in another place than the good runs" : off), BD_Aim("Leave the ramp", up, side));
		}
	}
	else BD_Tell(sec, 1, "Slipped", sprintf("You touched Ramp %g but did not stay on it.", bd_ramp[sec]), "Hold the key that points into the ramp, let go of W, and come in along the ramp.");
	bd_state[sec] = BDS_ENDED;
};

// Chip and graph widths: part equal, so a short flight can be clicked, part time.
void() BD_Layout =
{
	local float i, sum, x;
	sum = 0;
	for (i = 0; i < bd_n; i = i + 1) sum = sum + bd_len[BD_SECS + i];
	if (sum <= 0) sum = 1;
	x = 0;
	for (i = 0; i < bd_n; i = i + 1)
	{
		bd_x[i] = x;
		bd_w[i] = 0.7 / bd_n + 0.3 * bd_len[BD_SECS + i] / sum;
		x = x + bd_w[i];
	}
};

// The last jump or edge before the trail ends, when its landing was not a ramp we know.
float(float s, float from, float to) BD_LastLaunch =
{
	local float p;
	p = s * LN_EVCAP + ln_evn[s];
	for (p = Adv_Prev(s, p); p >= 0; p = Adv_Prev(s, p))
	{
		if (ln_ei[p] > to) continue;
		if (ln_ei[p] < from) return -1;
		if ((ln_ek[p] == LN_E_LEAVE || ln_ek[p] == LN_E_JUMP) && floor(ln_es[p] / 4) == SEG_NONE) return p;
	}
	return -1;
};

/*
  y and r are line slots, ya and ra their clocks at the start of this leg, rend the
  reference's clock where the leg ends (0: its last point). FALSE when nothing can be told.
*/
float(float y, float r, float ya, float ra, float rend, float done) BD_Build =
{
	local float i, j, k, c, s, nr, a, tl, w, pre, best, v, n, same, touch, out;
	if (!bd_pos)
	{
		bd_pos = memalloc(sizeof(vector) * BD_RUNS * BD_SECS * BD_PTS);
		bd_spd = memalloc(sizeof(float) * BD_RUNS * BD_SECS * BD_PTS);
		bd_tm = memalloc(sizeof(float) * BD_RUNS * BD_SECS * BD_PTS);
		bd_pose = memalloc(sizeof(float) * BD_RUNS * BD_SECS * BD_PTS);
	}
	BD_Free();
	if (!Adv_Usable(y) || !Adv_Usable(r)) return FALSE;

	// The route: the reference's ramps, and your ride of each, in order.
	nr = 0;
	tl = ya;
	bd_last = -1;
	for (i = r * LN_EVCAP; i < r * LN_EVCAP + ln_evn[r] && nr < BD_ALL; i = i + 1)
	{
		if (ln_et[i] < ra || !Adv_Exit(i)) continue;
		if (rend > 0 && ln_et[i] > rend) break;
		a = Adv_Entry(r, i, ra);
		if (a < 0) continue;
		bd_rb[nr] = a;
		bd_ro[nr] = i;
		j = Adv_Match(y, tl, a, i);
		bd_yo[nr] = bd_yb[nr] = -1;
		if (j >= 0)
		{
			bd_yo[nr] = j;
			bd_yb[nr] = Adv_Entry(y, j, tl);
			tl = ln_et[j];
			bd_last = nr;
		}
		nr = nr + 1;
	}
	if (!nr) return FALSE;

	bd_w0 = max(0, min(bd_last + 2, nr - 1) - BD_RAMPS + 1);
	bd_nw = min(BD_RAMPS, nr - bd_w0);
	bd_ref = r;
	bd_done = done;
	bd_one = adv_only;
	bd_who = strzone(RG_SlotName(r));

	// You, the reference, then other finishes of its kind (Adv_Candidate compares with adv_pool).
	bd_slot[0] = y;
	bd_slot[1] = r;
	bd_runs = 2;
	adv_size = 0;
	if (wt_ad_finish[r] && !adv_only)
	{
		adv_pool[0] = r;
		adv_size = 1;
		for (i = 0; i < Scores_LineMax() && bd_runs < BD_RUNS; i = i + 1)
		{
			if (sb_ln_st[i] != SBL_ON) continue;
			s = LN_BOARDSLOT(i);
			if (s == r || s == y || !Adv_Candidate(s, r, y)) continue;
			adv_pool[adv_size] = s;
			adv_size = adv_size + 1;
			bd_slot[bd_runs] = s;
			bd_runs = bd_runs + 1;
		}
	}
	for (c = 0; c < bd_runs; c = c + 1)
	{
		s = bd_slot[c];
		v = (c == 0) ? ya : ((c == 1) ? ra : ln_start[s]);
		bd_from[c] = bound(0, Line_Find(s, v), ln_n[s] - 1);
		bd_to[c] = ln_n[s] - 1;
		for (w = 0; w <= bd_nw; w = w + 1)
		{
			k = bd_w0 + w - 1;
			n = c * (BD_RAMPS + 1) + w;
			bd_eb[n] = bd_eo[n] = -1;
			if (k < 0) continue;
			if (c == 0) { bd_eb[n] = bd_yb[k]; bd_eo[n] = bd_yo[k]; }
			else if (c == 1) { bd_eb[n] = bd_rb[k]; bd_eo[n] = bd_ro[k]; }
			else
			{
				j = Adv_Match(s, v, bd_rb[k], bd_ro[k]);
				if (j < 0) continue;
				bd_eo[n] = j;
				bd_eb[n] = Adv_Entry(s, j, v);
			}
		}
	}
	if (rend > 0) bd_to[1] = bound(0, Line_Find(r, rend), bd_to[1]);
	// Your line stops where the map put you back.
	i = (bd_last >= 0) ? ln_ei[bd_yo[bd_last]] : bd_from[0];
	for (k = i + 1; k <= bd_to[0]; k = k + 1)
		if (ln_brk[LN_B(y) + k]) { bd_to[0] = k - 1; break; }

	// A start with ground under it has a jump of its own.
	bd_split = FALSE;
	if (!bd_w0)
	{
		for (c = 0; c < bd_runs; c = c + 1)
		{
			bd_jump[c] = -1;
			if (bd_eb[c * (BD_RAMPS + 1) + 1] >= 0) bd_jump[c] = Adv_Launch(bd_slot[c], bd_eb[c * (BD_RAMPS + 1) + 1], c ? ln_start[bd_slot[c]] : ya);
			if (bd_jump[c] >= 0)
				if (floor(ln_es[bd_jump[c]] / 4) != SEG_NONE) bd_jump[c] = -1;
		}
		if (bd_jump[1] >= 0)
		{
			bd_split = TRUE;
			if (bd_last < 0) bd_jump[0] = BD_LastLaunch(y, bd_from[0], bd_to[0]);
		}
	}

	// A ramp you came onto without riding it to its end.
	touch = out = -1;
	if (!done && bd_last + 1 < nr)
	{
		k = (bd_last >= 0) ? bd_yo[bd_last] + 1 : y * LN_EVCAP;
		for (; k < y * LN_EVCAP + ln_evn[y]; k = k + 1)
		{
			if (ln_ei[k] < bd_from[0] || ln_ei[k] > bd_to[0]) continue;
			if (touch < 0 && ln_ek[k] == LN_E_LAND && ln_es[k] == SEG_AIR * 4 + SEG_RAMP)
				if (vlen(ln_ep[k] - ln_ep[bd_rb[bd_last + 1]]) < BD_TOUCH || BD_Beside(r, bd_rb[bd_last + 1], bd_ro[bd_last + 1], ln_ep[k])) touch = k;
			if (touch >= 0 && Adv_Exit(k)) out = k;
		}
		if (touch >= 0) bd_eb[bd_last + 2 - bd_w0] = touch;
	}

	bd_n = 0;
	for (w = 0; w < bd_nw; w = w + 1)
	{
		k = bd_w0 + w + 1;
		if (k == 1)
		{
			bd_kind[bd_n] = BDK_START; bd_ramp[bd_n] = 1;
			bd_n = bd_n + 1;
		}
		if (k > 1 || bd_split)
		{
			bd_kind[bd_n] = BDK_AIR; bd_ramp[bd_n] = k;
			bd_n = bd_n + 1;
		}
		bd_kind[bd_n] = BDK_RAMP; bd_ramp[bd_n] = k;
		bd_n = bd_n + 1;
	}
	if (bd_w0 + bd_nw == nr)
	if (bd_to[1] - ln_ei[bd_ro[nr - 1]] > 4)
	{
		bd_kind[bd_n] = BDK_END; bd_ramp[bd_n] = nr + 1;
		bd_n = bd_n + 1;
	}

	bd_end = -1;
	if (!done)
		for (i = 0; i < bd_n; i = i + 1)
		{
			if (bd_kind[i] == BDK_RAMP || bd_ramp[i] != bd_last + 2) continue;
			bd_end = i;
			if (bd_kind[i] == BDK_START && bd_split && (bd_jump[0] >= 0 || touch >= 0)) continue;    // you did jump: the flight after it
			break;
		}
	for (c = 0; c < bd_runs; c = c + 1)
		for (i = 0; i < bd_n; i = i + 1) BD_Section(c, i);
	BD_Layout();

	// Judge what you rode.
	pre = -1;
	for (i = 0; i < bd_n; i = i + 1)
	{
		if (bd_kind[i] != BDK_RAMP) { pre = i; continue; }
		k = bd_ramp[i] - 1;
		if (bd_yo[k] < 0)
		{
			if (k < bd_last) { bd_state[i] = BDS_BLANK; if (pre >= 0) bd_state[pre] = BDS_BLANK; }
			continue;
		}
		if (!Adv_Span(y, ln_ei[bd_yb[k]] - 1, ln_ei[bd_yo[k]]) || !Adv_Span(r, ln_ei[bd_rb[k]] - 1, ln_ei[bd_ro[k]]))
		{
			BD_Tell(i, -1, "?", "The game stuttered here, so this part has a gap and can not be compared.", "");
			if (pre >= 0) BD_Tell(pre, -1, "?", bd_what[i], "");
			continue;
		}
		Adv_Compare(y, bd_yb[k], bd_yo[k], r, bd_rb[k], bd_ro[k], ya, ra);
		if (pre >= 0) BD_JudgeAir(pre);
		BD_JudgeRamp(i, !done && k == bd_last && k + 1 < nr);
	}
	if (bd_split && bd_state[0] == BDS_NONE && bd_end == 1 && bd_jump[0] >= 0)
	{
		v = ln_evh[bd_jump[0]];
		j = ln_evh[bd_jump[1]];
		if (v < j - 15) BD_Tell(0, (j - v) * (j + v) / 1600, "Slow", sprintf("You jumped off at %.0f speed. This good run had %.0f.", v, j), "Build more speed before you jump.");
		else BD_Tell(0, 0, "Good", sprintf("You jumped off at %.0f speed, like the good run.", v), "");
	}
	for (i = 0; i < bd_n; i = i + 1)
		if (bd_state[i] == BDS_BLANK) BD_Tell(i, -1, "?", "You took this part too differently to compare.", "");
	for (i = 0; i < bd_n; i = i + 1)
		if (bd_word[i] == "?") bd_state[i] = BDS_BLANK;

	if (bd_end >= 0) BD_JudgeEnd(bd_end, touch);
	if (done && bd_kind[bd_n - 1] == BDK_END) BD_Tell(bd_n - 1, 0, "Done", "You reached the finish.", "");
	if (touch >= 0)
	{
		bd_end = bd_end + 1;        // the try ended on the ramp, or off it
		BD_JudgeSlip(bd_end, touch, out);
	}

	// What to fix first: what cost the most, and rather the ramp that sent you wide.
	best = 0;
	bd_fix = bd_end;
	for (i = 0; i < bd_n; i = i + 1)
	{
		if (bd_state[i] != BDS_SOME && bd_state[i] != BDS_BAD) continue;
		v = bd_score[i];
		if (!done && (touch >= 0 ? i == bd_end - 1 : (bd_kind[i] == BDK_RAMP && bd_ramp[i] == bd_last + 1))) v = v * 1.5;
		if (v > best) { best = v; bd_fix = i; }
	}
	bd_sel = (bd_fix >= 0) ? bd_fix : 0;

	if (done) bd_title = strzone("You made it!");
	else if (bd_end < 0) bd_title = strzone("Last try");
	else if (bd_kind[bd_end] == BDK_END) bd_title = strzone("You missed the finish");
	else bd_title = strzone(sprintf("You %s Ramp %g", touch < 0 ? (bd_passed ? "missed" : "did not reach") : (bd_word[bd_end] == "Slipped" ? "slipped off" : "went wrong on"), bd_ramp[bd_end]));
	s = bd_runs - 2;
	bd_vs = strzone(s > 0 ? sprintf("against %s and %g more good %s", RG_SlotName(r), s, s == 1 ? "run" : "runs") : sprintf("against %s", RG_SlotName(r)));

	// Where your tries end, against the same reference.
	if (!done && bd_end >= 0 && LN_TRAIL(y))
	{
		// The same try against another run is not one more try.
		if (bd_histn > 0 && bd_histy == y && bd_histyg == ln_graphgen[y]) bd_histn = bd_histn - 1;
		else if (bd_histgen != ln_graphgen[r]) bd_histn = 0;
		bd_histgen = ln_graphgen[r];
		bd_histy = y;
		bd_histyg = ln_graphgen[y];
		bd_hist[bd_histn % BD_TRIES] = bd_ramp[bd_end];
		bd_histn = bd_histn + 1;
		n = min(bd_histn, BD_TRIES);
		same = 0;
		for (i = 0; i < n; i = i + 1)
			if (bd_hist[i] == bd_ramp[bd_end]) same = same + 1;
		if (n > 1) bd_note = strzone(sprintf("%g of your last %g tries ended here", same, n));
	}
	bd_on = TRUE;
	bd_rev = bd_rev + 1;
	return TRUE;
};

// Run c, t seconds into section i: where, how fast, looking where, ducked. After its end it waits there.
vector bd_ap;
float bd_as, bd_ay, bd_ad;
float(float c, float i, float t) BD_At =
{
	local float n, at, k, f, y;
	n = bd_cnt[c * BD_SECS + i];
	if (n < 2) return FALSE;
	at = (c * BD_SECS + i) * BD_PTS;
	k = 1;
	while (k < n - 1 && bd_tm[at + k] < t) k = k + 1;
	at = at + k;
	f = bd_tm[at] - bd_tm[at - 1];
	f = (f > 0) ? bound(0, (t - bd_tm[at - 1]) / f, 1) : 1;
	bd_ap = bd_pos[at - 1] + (bd_pos[at] - bd_pos[at - 1]) * f;
	bd_as = bd_spd[at - 1] + (bd_spd[at] - bd_spd[at - 1]) * f;
	bd_ay = bd_pose[at - 1];
	bd_ad = (bd_ay >= LN_POSE_DUCK);
	if (bd_ad) bd_ay = bd_ay - LN_POSE_DUCK;
	y = bd_pose[at];
	if (y >= LN_POSE_DUCK) y = y - LN_POSE_DUCK;
	y = y - bd_ay;
	y = y - 360 * floor((y + 180) / 360);
	bd_ay = bd_ay + y * f;
	return TRUE;
};

/*
  For each of your points in section i: the nearest place on the reference's path
  (point and fraction), never going back, and how far away it is. bd_mark is the
  point to show as the mistake, bd_aim the place to be instead; -1: none to show.
*/
float bd_mate[BD_PTS], bd_gap[BD_PTS], bd_near[BD_PTS], bd_mark;
vector bd_aim;

// How far p is from run c's path in section i, looking near the fraction f of it.
float(float c, float i, vector p, float f) BD_Apart =
{
	local float n, j, to, at, l, best;
	local vector a, d;
	n = bd_cnt[c * BD_SECS + i];
	if (n < 2) return 999999;
	at = (c * BD_SECS + i) * BD_PTS;
	j = floor(f * (n - 1));
	to = min(n - 2, j + 10);
	best = 999999;
	for (j = max(0, j - 10); j <= to; j = j + 1)
	{
		a = bd_pos[at + j];
		d = bd_pos[at + j + 1] - a;
		l = d * d;
		best = min(best, vlen(a + d * ((l > 0) ? bound(0, ((p - a) * d) / l, 1) : 0) - p));
	}
	return best;
};

void(float i) BD_Gaps =
{
	local float n, m, k, j, f, l, e, best, q, last, mine, theirs, high;
	local vector p, d;
	bd_mark = -1;
	high = 0;
	n = bd_cnt[i];
	m = bd_cnt[BD_SECS + i];
	if (n < 2 || m < 2) return;
	mine = i * BD_PTS;
	theirs = (BD_SECS + i) * BD_PTS;
	last = 0;
	for (k = 0; k < n; k = k + 1)
	{
		p = bd_pos[mine + k];
		best = 999999;
		q = last;
		for (j = floor(last); j < m - 1; j = j + 1)
		{
			d = bd_pos[theirs + j + 1] - bd_pos[theirs + j];
			l = d * d;
			f = (l > 0) ? bound(0, ((p - bd_pos[theirs + j]) * d) / l, 1) : 0;
			e = vlen(bd_pos[theirs + j] + d * f - p);
			if (e < best) { best = e; q = j + f; }
			else if (j > q + m * 0.25) break;       // a turn that comes back past you is another place
		}
		last = max(last, q);
		j = min(m - 2, floor(last));
		bd_mate[k] = last;
		bd_gap[k] = vlen(bd_pos[theirs + j] + (bd_pos[theirs + j + 1] - bd_pos[theirs + j]) * (last - j) - p);
		// Next to any good run is right too: bd_near is what the colour judges by.
		bd_near[k] = bd_gap[k];
		for (j = 2; j < bd_runs; j = j + 1) bd_near[k] = min(bd_near[k], BD_Apart(j, i, p, last / (m - 1)));
	}
	// Only where the finding is a place: "Slow" alone has nowhere to point at.
	if (bd_state[i] != BDS_SOME && bd_state[i] != BDS_BAD && bd_state[i] != BDS_ENDED) return;
	if (bd_word[i] == "Bump" || bd_word[i] == "Wobbly" || bd_word[i] == "Jerky" || bd_word[i] == "Stand" || bd_word[i] == "Duck") return;
	if (bd_word[i] == "Slow")
	{
		if (bd_kind[i] != BDK_RAMP) return;
		high = BD_RideHeight(i);
		if (fabs(high) < 12) return;
	}
	best = high ? 12 : 24;
	for (k = 0; k < n; k = k + 1)
	{
		if (bd_state[i] == BDS_ENDED)
		{
			// A flight: as you came by the ramp. A ramp: where you first were well off their path.
			if (bd_kind[i] != BDK_RAMP && bd_passed)
			{
				if (bd_mark < 0 || vlen(bd_pos[mine + k] - bd_pass) < best) { bd_mark = k; best = vlen(bd_pos[mine + k] - bd_pass); }
				continue;
			}
			if (bd_mark >= 0 && best > 60) break;
		}
		// Before their first point or past their last one there is nothing beside you.
		else if (bd_mate[k] <= 0 || bd_mate[k] >= m - 1) continue;
		e = bd_gap[k];
		if (high)
		{	// "ride higher": where you were the lowest under them, not where you were the furthest off
			j = min(m - 2, floor(bd_mate[k]));
			d = bd_pos[theirs + j] + (bd_pos[theirs + j + 1] - bd_pos[theirs + j]) * (bd_mate[k] - j) - bd_pos[mine + k];
			e = (high < 0) ? d_z : 0 - d_z;
		}
		if (e > best) { best = e; bd_mark = k; }
	}
	if (bd_mark < 0) return;
	j = min(m - 2, floor(bd_mate[bd_mark]));
	bd_aim = bd_pos[theirs + j] + (bd_pos[theirs + j + 1] - bd_pos[theirs + j]) * (bd_mate[bd_mark] - j);
	if (bd_state[i] == BDS_ENDED && bd_kind[i] != BDK_RAMP && bd_passed) bd_aim = bd_land;
	if (vlen(bd_aim - bd_pos[mine + bd_mark]) < (high ? 12 : 24)) bd_mark = -1;
};

void() BD_Print =
{
	local float i;
	if (!bd_on) { print("breakdown: nothing to show yet\n"); return; }
	print("breakdown: ", bd_title, ", ", bd_vs, "\n");
	for (i = 0; i < bd_n; i = i + 1)
		print(sprintf("  %s%-7s %-8s %3.0f  %s %s\n", i == bd_fix ? ">" : " ", BD_Name(i), bd_state[i] ? bd_word[i] : "-", bd_score[i], bd_what[i], bd_try[i]));
	if (bd_note != "") print("  ", bd_note, "\n");
};

#include "cl_breakdown_cam.qc"
#include "cl_breakdown_draw.qc"
#include "cl_breakdown_card.qc"
