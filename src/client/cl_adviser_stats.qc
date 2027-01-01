// Actual turn vs the same model as Line_Grade, in deg/s, using only the
// intervals on which both are known. Side is right-positive; yaw left-positive.
// Row 4 is scratch for the finishes of a range.
float adv_actual[5], adv_ideal[5], adv_sync[5], adv_coverage[5], adv_rough[5];
float adv_duck[2];                 // yours, air and ramp
float adv_flight, adv_arrive[2];   // seconds to the reference's next board, and the height then
float adv_curve[2], adv_along, adv_across, adv_leave, adv_side;

void(float row, float first, float last) Adv_Turn =
{
	local float i, dt, angle, rate, key, aligned, turning, valid, seen, error, oldrate, weight;
	local float pending, travel, ambiguous, absTurn;
	pending = travel = ambiguous = 0;
	aligned = turning = valid = seen = error = weight = oldrate = 0;
	adv_actual[row] = adv_ideal[row] = adv_coverage[row] = 0;
	adv_sync[row] = adv_rough[row] = -1;
	for (i = first + 1; i <= last; i = i + 1)
	{
		dt = ln_t[i] - ln_t[i - 1];
		if (dt < 0 || ln_brk[i] || ln_coach[i] < 0) return;
		angle = Interp_Arc(Adv_Yaw(i - 1), Adv_Yaw(i));
		// The timer can repeat across commands. Carry every yaw step into
		// the next elapsed interval but don't invent a paired side key.
		if (!dt)
		{
			pending += angle;
			travel += fabs(angle);
			ambiguous = TRUE;
			continue;
		}
		absTurn = travel + fabs(angle);
		rate = (angle + pending) / dt;
		pending = travel = 0;
		if (seen > 0)
		{
			error = error + fabs(rate - oldrate) * dt;
			weight = weight + dt;
		}
		oldrate = rate;
		seen = seen + dt;
		key = ambiguous ? 0 : (ln_coach[i] & 3);
		ambiguous = FALSE;
		if (key && fabs(rate) >= TRN_TURNMIN)
		{
			turning = turning + dt;
			if ((key == 1 && angle > 0) || (key == 2 && angle < 0)) aligned = aligned + dt;
		}
		if (ln_coach[i] < 4) continue;
		valid = valid + dt;
		adv_actual[row] = adv_actual[row] + absTurn;
		adv_ideal[row] = adv_ideal[row] + floor(ln_coach[i] / 4) * 0.1 * dt;
	}
	if (turning >= 0.06 && turning >= seen * 0.25) adv_sync[row] = 100 * aligned / turning;
	if (weight >= 0.06) adv_rough[row] = error / weight;
	if (valid >= 0.06 && valid >= seen * 0.5)
	{
		adv_actual[row] = adv_actual[row] / valid;
		adv_ideal[row] = adv_ideal[row] / valid;
		adv_coverage[row] = 100 * valid / seen;
	}
};

// Path bend is not the mouse's turn or a measurement of brush curvature.
// Sample headings on chords about 32 units long rather than noisy short ticks.
float(float first, float last) Adv_Bend =
{
	local float start, i, n, len, heading, lastHeading, turn, distance;
	local vector d;
	start = first;
	n = turn = distance = lastHeading = 0;
	for (i = first + 1; i <= last; i = i + 1)
	{
		d = ln_pos[i] - ln_pos[start];
		d_z = 0;
		len = vlen(d);
		if (len < 32) continue;
		heading = atan2(d_y, d_x) * DEG_PER_RAD;
		if (n) turn = turn + fabs(Interp_Arc(lastHeading, heading));
		lastHeading = heading;
		start = i;
		distance = distance + len;
		n = n + 1;
	}
	if (n < 3) return -1;
	return 100 * turn / distance;
};

void(float row, float s, float p, float a, float out) Adv_Measure =
{
	local float first, last;
	first = LN_B(s) + ln_ei[a];
	last = LN_B(s) + ln_ei[out];
	if (p >= 0) Adv_Turn(row, LN_B(s) + ln_ei[p], first - 1);
	Adv_Turn(2 + row, first, last);
	adv_curve[row] = Adv_Bend(first, last);
};

void(float a, float out, float b, float ref) Adv_Offsets =
{
	local vector axis, cross, d;
	axis = ln_ep[ref] - ln_ep[b];
	axis_z = 0;
	axis = normalize(axis);
	cross = [-axis_y, axis_x, 0];
	d = ln_ep[a] - ln_ep[b];
	adv_along = d * axis;
	adv_across = d * cross;
	d = ln_ep[out] - ln_ep[ref];
	adv_leave = d * axis;
	adv_side = d * cross;
};

void(float index) Adv_PrintTurn =
{
	if (adv_coverage[index])
		print(sprintf("%.1f / %.1f model deg/s (%.0f%% coverage)", adv_actual[index], adv_ideal[index], adv_coverage[index]));
	else print("turn model unavailable");
	if (adv_sync[index] >= 0) print(sprintf("  strafe sync %.0f%%", adv_sync[index]));
	else print("  sync unavailable");
	if (adv_rough[index] >= 0) print(sprintf("  rate change %.1f deg/s", adv_rough[index]));
	print("\n");
};

// The first distinct finishes in Line order, including the pinned reference.
// Never mix named ports, course, source/style/build, physics tick or gravity.
// Bound the number of event scans even on a board with 64 lines enabled.
#define ADV_POOL 8
#define ADV_CHECKS 12
#define ADV_ENTRY 0
#define ADV_BOARD 1
#define ADV_RIDE 2
#define ADV_EXIT 3
#define ADV_ANGLE 4
#define ADV_AIR 5
#define ADV_LIFT 6
#define ADV_RUN 7
#define ADV_TIME 8
#define ADV_BACK 9
#define ADV_ARRIVE 10
#define ADV_ROUGH 11
#define ADV_DUCKAIR 12
#define ADV_DUCKRIDE 13
#define ADV_METRICS 14
float adv_min[ADV_METRICS], adv_max[ADV_METRICS], adv_count[ADV_METRICS], adv_pool[ADV_POOL], adv_size;

void(float metric, float value) Adv_Include =
{
	if (!adv_count[metric] || value < adv_min[metric]) adv_min[metric] = value;
	if (!adv_count[metric] || value > adv_max[metric]) adv_max[metric] = value;
	adv_count[metric] = adv_count[metric] + 1;
};

float(float metric, float fallback) Adv_Low =
{
	if (adv_count[metric] >= 2) return adv_min[metric];
	return fallback;
};

float(float metric, float fallback) Adv_High =
{
	if (adv_count[metric] >= 2) return adv_max[metric];
	return fallback;
};

// How far outside the finishes counts. On a brutal ramp they all do the same
// thing to within a few units, so four or more that agree tighten the fixed
// limit to 1.5 times their own spread, never under what one tick can move.
float(float metric, float fixed, float least) Adv_Limit =
{
	if (adv_count[metric] < 4) return fixed;
	return min(fixed, max(least, (adv_max[metric] - adv_min[metric]) * 1.5));
};

// Ducking is a habit until every finisher agrees on it.
float(float metric, float yours) Adv_Odd =
{
	if (adv_count[metric] < 4) return FALSE;
	return (yours < 0.1 && adv_min[metric] > 0.5) || (yours > 0.5 && adv_max[metric] < 0.1);
};

float(float s, float first, float last) Adv_Duck =
{
	local float i, n;
	if (last < first) return 0;
	n = 0;
	for (i = first; i <= last; i = i + 1)
		if (ln_pose[LN_B(s) + i] >= LN_POSE_DUCK) n = n + 1;
	return n / (last - first + 1);
};

// Height after the reference's flight. Gravity's share is the same for all.
float(float out) Adv_Arrive =
{
	return ln_ep[out] * '0 0 1' + ln_ez[out] * adv_flight;
};

// Air time from a ramp exit to the next ramp, 0 if the line goes elsewhere.
float(float s, float out) Adv_Flight =
{
	local float k;
	for (k = out + 1; k < s * LN_EVCAP + ln_evn[s]; k = k + 1)
		if (ln_ek[k] != LN_E_APEX && ln_ek[k] != LN_E_TROUGH)
			return (ln_ek[k] == LN_E_LAND && ln_es[k] == SEG_AIR * 4 + SEG_RAMP) ? ln_et[k] - ln_et[out] : 0;
	return 0;
};

float(float s, float r, float y) Adv_Candidate =
{
	local float k;
	if (!wt_ad_finish[s] || !Adv_Usable(s) || ln_track[s] != ln_track[r] || ln_leg[s] != ln_leg[r]) return FALSE;
	if (wt_lj_map[s] != wt_lj_map[r] || wt_ad_group[s] != wt_ad_group[r]) return FALSE;
	if (fabs(ln_tick[s] - ln_tick[r]) > 0.00001 || ln_g[s] != ln_g[r] || ln_g_assumed[s] != ln_g_assumed[r]) return FALSE;
	if (!LN_TRAIL(y) && wt_ad_id[s] == wt_ad_id[y]) return FALSE;
	for (k = 0; k < adv_size; k = k + 1)
		if (wt_ad_id[s] == wt_ad_id[adv_pool[k]]) return FALSE;
	return TRUE;
};

float adv_only;                 // judge by the one run r, not by every good run with it
void(float y, float a, float out, float r, float b, float ref, float launch) Adv_Bands =
{
	local float i, s, k, n, p, run, start, scans, along;
	local vector axis;
	axis = ln_ep[ref] - ln_ep[b];
	axis_z = 0;
	along = max(ADV_NEAR, vlen(axis) * 0.5);
	axis = normalize(axis);
	adv_size = scans = 0;
	s = r;
	for (i = 0; i < ADV_METRICS; i = i + 1) adv_count[i] = 0;
	if (adv_only || y == r || !wt_ad_finish[r]) return;
	if (!LN_TRAIL(y) && wt_ad_id[y] == wt_ad_id[r]) return;
	for (i = -1; i < Scores_LineMax() && adv_size < ADV_POOL; i = i + 1)
	{
		if (i >= 0)
		{
			if (sb_ln_st[i] != SBL_ON) continue;
			s = LN_BOARDSLOT(i);
		}
		if (!Adv_Candidate(s, r, y)) continue;
		if (scans >= ADV_CHECKS) break;
		scans = scans + 1;
		start = ln_start[s];
		k = ref;
		if (s != r) k = Adv_Match(s, start, a, out);
		if (k < 0) continue;
		n = Adv_Entry(s, k, start);
		if (n < 0) continue;
		if (!Adv_Near(ln_ep[k] - ln_ep[ref], axis, along) || !Adv_Near(ln_ep[n] - ln_ep[b], axis, along)) continue;
		if (!Adv_Span(s, ln_ei[n] - 1, ln_ei[k])) continue;
		adv_pool[adv_size] = s;
		adv_size = adv_size + 1;
		Adv_Include(ADV_ENTRY, ln_evh[n]);
		Adv_Include(ADV_BOARD, Adv_Board(n, ln_g[s]));
		Adv_Include(ADV_RIDE, Adv_Ride(n, k, ln_g[s]));
		Adv_Include(ADV_EXIT, ln_evh[k]);
		Adv_Include(ADV_ANGLE, Adv_Angle(k));
		Adv_Include(ADV_BACK, Adv_Reverse(s, n, k));
		Adv_Include(ADV_ARRIVE, Adv_Arrive(k));
		Adv_Include(ADV_DUCKRIDE, Adv_Duck(s, ln_ei[n], ln_ei[k]));
		Adv_Turn(4, LN_B(s) + ln_ei[n], LN_B(s) + ln_ei[k]);
		if (adv_rough[4] >= 0) Adv_Include(ADV_ROUGH, adv_rough[4]);
		if (launch < 0) continue;
		p = Adv_Launch(s, n, start);
		if (p < 0) continue;
		if (ln_es[p] != ln_es[launch] || vlen(ln_ep[p] - ln_ep[launch]) > ADV_NEAR) continue;
		Adv_Include(ADV_LIFT, ln_evh[p]);
		Adv_Include(ADV_DUCKAIR, Adv_Duck(s, ln_ei[p], ln_ei[n] - 1));
		Adv_Include(ADV_AIR, ln_evh[n] - ln_evh[p]);
		Adv_Include(ADV_TIME, ln_t[LN_B(s) + ln_ei[n] - 1] - ln_et[p]);
		if (floor(ln_es[p] / 4) != SEG_NONE) continue;
		run = Adv_Ground(s, p, start);
		if (run >= 0) Adv_Include(ADV_RUN, ln_evh[p] - ln_spd[run]);
	}
};

void(float metric, string label) Adv_PrintRange =
{
	if (adv_count[metric] >= 2)
		print(sprintf("  %s %.1f..%.1f (%g)", label, adv_min[metric], adv_max[metric], adv_count[metric]));
};

void() Adv_PrintBands =
{
	if (adv_size < 2) return;
	print(sprintf("  %g distinct finishes, not minimum requirements:\n", adv_size));
	Adv_PrintRange(ADV_ENTRY, "entry u/s");
	Adv_PrintRange(ADV_BOARD, "board e");
	Adv_PrintRange(ADV_RIDE, "ride e");
	print("\n");
	Adv_PrintRange(ADV_EXIT, "exit u/s");
	Adv_PrintRange(ADV_ANGLE, "pitch deg");
	Adv_PrintRange(ADV_AIR, "air gain u/s");
	if (adv_flight >= 0.3 && adv_count[ADV_ARRIVE] >= 2)
		print(sprintf("  next ramp height %+.0f..%+.0fu (%g)", adv_min[ADV_ARRIVE] - adv_arrive[1], adv_max[ADV_ARRIVE] - adv_arrive[1], adv_count[ADV_ARRIVE]));
	print("\n");
};

// Per matched reference ramp, one observation per launch. A held HUD, a
// second read from the console or a new apex mark never votes twice.
#define ADV_HISTORY 20
#define ADV_KEYS 32
#define ADV_GOOD 0
#define ADV_STARTLOSS 1
#define ADV_AIRLOSS 2
#define ADV_BOARDLOSS 3
#define ADV_RIDELOSS 4
#define ADV_EXITLOSS 5
#define ADV_CARRY 6
float adv_problem, adv_key, adv_next;
float adv_histRef[ADV_KEYS], adv_histGen[ADV_KEYS], adv_histMark[ADV_KEYS];
float adv_histN[ADV_KEYS], adv_histPos[ADV_KEYS], adv_histY[ADV_KEYS], adv_histYG[ADV_KEYS], adv_histExit[ADV_KEYS];
float adv_histProblem[ADV_KEYS * ADV_HISTORY], adv_histSpeed[ADV_KEYS * ADV_HISTORY];
float adv_totals[7], adv_common, adv_delta;

string(float problem) Adv_Label =
{
	if (problem == ADV_STARTLOSS) return "run-up";
	if (problem == ADV_AIRLOSS) return "air";
	if (problem == ADV_BOARDLOSS) return "board";
	if (problem == ADV_RIDELOSS) return "ride";
	if (problem == ADV_EXITLOSS) return "exit";
	if (problem == ADV_CARRY) return "already behind";
	return "no clear loss";
};

void(float y, float exitSample, float r, float mark) Adv_Remember =
{
	local float k, i, idx, pos, n, half;
	for (k = 0; k < ADV_KEYS; k = k + 1)
		if (adv_histN[k] && adv_histRef[k] == r && adv_histGen[k] == ln_graphgen[r] && adv_histMark[k] == mark) break;
	if (k == ADV_KEYS)
	{
		k = adv_next;
		adv_next = (adv_next + 1) % ADV_KEYS;
		adv_histRef[k] = r;
		adv_histGen[k] = ln_graphgen[r];
		adv_histMark[k] = mark;
		adv_histN[k] = adv_histPos[k] = 0;
	}
	if (!adv_histN[k] || adv_histY[k] != y || adv_histYG[k] != ln_graphgen[y] || adv_histExit[k] != exitSample)
	{
		adv_histY[k] = y;
		adv_histYG[k] = ln_graphgen[y];
		adv_histExit[k] = exitSample;
		idx = k * ADV_HISTORY + adv_histPos[k];
		adv_histProblem[idx] = adv_problem;
		adv_histSpeed[idx] = adv_speed[0];
		adv_histPos[k] = (adv_histPos[k] + 1) % ADV_HISTORY;
		if (adv_histN[k] < ADV_HISTORY) adv_histN[k] = adv_histN[k] + 1;
	}
	adv_key = k;
	n = adv_histN[k];
	half = floor(n / 2);
	adv_delta = adv_common = 0;
	for (i = 0; i < 7; i = i + 1) adv_totals[i] = 0;
	for (i = 0; i < n; i = i + 1)
	{
		pos = (adv_histPos[k] + ADV_HISTORY - 1 - i) % ADV_HISTORY;
		idx = k * ADV_HISTORY + pos;
		adv_totals[adv_histProblem[idx]] += 1;
		if (i < half) adv_delta += adv_histSpeed[idx];
		if (i >= n - half) adv_delta -= adv_histSpeed[idx];
	}
	if (half) adv_delta = adv_delta / half;
	for (i = 1; i < 7; i = i + 1)
		if (adv_totals[i] >= 3 && (!adv_common || adv_totals[i] > adv_totals[adv_common])) adv_common = i;
};
