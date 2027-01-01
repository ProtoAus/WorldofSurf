// Surf Adviser. Compare the work done BETWEEN marks, not the speed deficit
// carried into each one. No second contact detector, input grades or file scan.
#define ADV_NEAR 192
#define ADV_RIDES 8
#define ADV_SPAN 512

// Absolute mark indices. Peaks are not boundaries. A stitch or a break is.
float(float s, float e) Adv_Prev =
{
	for (e = e - 1; e >= s * LN_EVCAP; e = e - 1)
		if (ln_ek[e] != LN_E_APEX && ln_ek[e] != LN_E_TROUGH)
			return e;
	return -1;
};

float(float e) Adv_Exit =
{
	return (ln_ek[e] == LN_E_LEAVE && ln_es[e] == SEG_RAMP * 4 + SEG_AIR);
};

float(float s, float out, float anchor) Adv_Entry =
{
	local float a;
	a = Adv_Prev(s, out);
	if (a < 0) return -1;
	if (ln_ek[a] != LN_E_LAND || ln_es[a] != SEG_AIR * 4 + SEG_RAMP || ln_eb2[a] < 0)
		return -1;
	if (ln_et[a] < anchor || ln_et[out] - ln_et[a] < 0.12 || ln_ei[a] < 1)
		return -1;
	return a;
};

// Boarding early or late on the same ramp is the thing to coach, not another
// ramp: allow half the ride's length along it, 1.5 * ADV_NEAR across and in height.
float(vector e, vector axis, float along) Adv_Near =
{
	local float a;
	a = e * axis;
	return (fabs(a) <= along && vlen(e - a * axis) <= ADV_NEAR * 1.5);
};

// Both ends must agree, in the same direction. Do not pick one lap of a
// repeated section by time, or silently line up different ramps by ordinal.
float(float s, float anchor, float a, float out) Adv_Match =
{
	local float i, b, found, along, len;
	local vector d, otherd, axis;
	d = ln_ep[out] - ln_ep[a];
	axis = [d_x, d_y, 0];
	len = vlen(axis);
	axis = normalize(axis);
	found = -1;
	for (i = s * LN_EVCAP + ln_evn[s] - 1; i >= s * LN_EVCAP; i = i - 1)
	{
		if (ln_et[i] < anchor) break;
		if (!Adv_Exit(i)) continue;
		b = Adv_Entry(s, i, anchor);
		if (b < 0) continue;
		otherd = ln_ep[i] - ln_ep[b];
		// The longer ride sets the allowance: boarding late shortens yours.
		along = max(ADV_NEAR, max(len, vlen([otherd_x, otherd_y, 0])) * 0.5);
		if (!Adv_Near(ln_ep[i] - ln_ep[out], axis, along)) continue;
		if (!Adv_Near(ln_ep[b] - ln_ep[a], axis, along)) continue;
		if (d * otherd <= 0.8 * vlen(d) * vlen(otherd)) continue;
		if (found >= 0) return -1;
		found = i;
	}
	return found;
};

// Only full-resolution lines have a point for each mark ordinal. Never bridge
// missing packets with an imagined strafe, or read beyond the published tail.
float(float s, float first, float last) Adv_Span =
{
	local float i, dt;
	if (first < 0 || last >= ln_n[s] || last <= first || last - first > ADV_SPAN) return FALSE;
	for (i = LN_B(s) + first + 1; i <= LN_B(s) + last; i = i + 1)
	{
		dt = ln_t[i] - ln_t[i - 1];
		// Two commands can share the same server tick (Trail_Sample).
		if (ln_brk[i] || !(dt >= 0 && dt <= 0.065)) return FALSE;
		if (!dt && !LN_TRAIL(s)) return FALSE;
	}
	return TRUE;
};

float(float i) Adv_Yaw =
{
	return ln_pose[i] >= LN_POSE_DUCK ? ln_pose[i] - LN_POSE_DUCK : ln_pose[i];
};

// Degrees of view travel back against the net turn. A deliberate correction
// counts too: only suggest investigating it when the ride also lost energy.
float(float s, float a, float out) Adv_Reverse =
{
	local float i, delta, travel, net;
	travel = net = 0;
	for (i = LN_B(s) + ln_ei[a] + 1; i <= LN_B(s) + ln_ei[out]; i = i + 1)
	{
		delta = Interp_Arc(Adv_Yaw(i - 1), Adv_Yaw(i));
		travel = travel + fabs(delta);
		net = net + delta;
	}
	return (travel - fabs(net)) * 0.5;
};

// The touchdown's numbers are the last air sample's; its position and eb2
// are the first ramp sample's. Use each side exactly once (Line_Point).
float(float a, float g) Adv_Board =
{
	return ln_ep[a] * '0 0 1' - ln_eh[a] + (ln_eb2[a] - ln_e2[a]) / (2 * g);
};

float(float a, float out, float g) Adv_Ride =
{
	return (ln_ep[out] - ln_ep[a]) * '0 0 1' + (ln_e2[out] - ln_eb2[a]) / (2 * g);
};

float(float out) Adv_Angle =
{
	return atan2(ln_ez[out], ln_evh[out]) * DEG_PER_RAD;
};

float(float s, float a, float start) Adv_Launch =
{
	local float p, i;
	p = Adv_Prev(s, a);
	if (p < 0) return -1;
	if (ln_ek[p] != LN_E_LEAVE && ln_ek[p] != LN_E_JUMP) return -1;
	if (ln_et[p] < start || (ln_es[p] & 3) != SEG_AIR) return -1;
	if (!Adv_Span(s, ln_ei[p], ln_ei[a] - 1)) return -1;
	if (ln_t[LN_B(s) + ln_ei[a] - 1] - ln_et[p] < 0.10) return -1;
	for (i = LN_B(s) + ln_ei[p]; i <= LN_B(s) + ln_ei[a]; i = i + 1)
		if (ln_coach[i] < 0) return -1;
	return p;
};

// Only count ground from an observed landing or the timed line's beginning.
float(float s, float p, float start) Adv_Ground =
{
	local float i, prev;
	prev = Adv_Prev(s, p);
	i = 0;
	if (prev >= 0)
	{
		if (ln_ek[prev] != LN_E_LAND || (ln_es[prev] & 3) != SEG_NONE) return -1;
		i = ln_ei[prev];
	}
	if (!Adv_Span(s, i, ln_ei[p])) return -1;
	i = LN_B(s) + i;
	if (ln_t[i] < start || ln_et[p] - ln_t[i] < 0.10) return -1;
	return i;
};

// Two rows of scratch values, 0 yours, 1 reference. Energy is height, so
// dropping 100 units on a ramp is not 100 units of strafe gain.
float adv_lift[2], adv_air[2], adv_time[2], adv_in[2], adv_board[2];
float adv_after[2], adv_runup[2], adv_duration[2];
float adv_ride[2], adv_back[2], adv_speed[2], adv_vz[2], adv_angle[2];

void(float row, float s, float p, float a, float out, float runup) Adv_Read =
{
	local float g;
	g = LN_TRAIL(s) ? ln_mv_gravity : ln_g[s];
	adv_in[row] = ln_evh[a];
	adv_after[row] = ln_spd[LN_B(s) + ln_ei[a]];
	adv_runup[row] = adv_duration[row] = 0;
	if (runup >= 0)
	{
		adv_runup[row] = ln_evh[p] - ln_spd[runup];
		adv_duration[row] = ln_et[p] - ln_t[runup];
	}
	if (p >= 0)
	{
		adv_lift[row] = ln_evh[p];
		adv_air[row] = ln_evh[a] - ln_evh[p];
		adv_time[row] = ln_t[LN_B(s) + ln_ei[a] - 1] - ln_et[p];
	}
	adv_board[row] = Adv_Board(a, g);
	adv_ride[row] = Adv_Ride(a, out, g);
	adv_back[row] = Adv_Reverse(s, a, out);
	adv_speed[row] = ln_evh[out];
	adv_vz[row] = ln_ez[out];
	adv_angle[row] = Adv_Angle(out);
};

float(float s) Adv_Usable;
#include "cl_adviser_stats.qc"
#include "cl_adviser_gap.qc"

// Strafing cannot change height: the exit alone decides how high you meet the
// next ramp. 1 degree at 1300 u/s and 1.5 s of air is 57 u; the finishers of a
// brutal gap all arrive within 27 to 70.
float() Adv_Miss =
{
	if (adv_flight < 0.3) return 0;
	return adv_arrive[0] - bound(Adv_Low(ADV_ARRIVE, adv_arrive[1]), adv_arrive[0], Adv_High(ADV_ARRIVE, adv_arrive[1]));
};

string() Adv_ExitTip =
{
	local float d, off, aim;
	aim = bound(Adv_Low(ADV_ANGLE, adv_angle[1]), adv_angle[0], Adv_High(ADV_ANGLE, adv_angle[1]));
	off = fabs(adv_angle[0] - aim);
	d = Adv_Miss();
	if (off <= Adv_Limit(ADV_ANGLE, 2, 1) && fabs(d) <= Adv_Limit(ADV_ARRIVE, 9999, 16)) return "";
	if (fabs(d) < 16) return sprintf("Exit: %+.1f deg. Try %+.1f", adv_angle[0], aim);
	if (off >= 0.3) return sprintf("%.0fu %s next ramp. Exit at %+.1f deg", fabs(d), d > 0 ? "high" : "low", aim);
	return sprintf("%.0fu %s next ramp. Leave %s", fabs(d), d > 0 ? "high" : "low", d > 0 ? "lower" : "higher");
};

string(float air, float ground) Adv_Tip =
{
	local float d, target, behind, slow;
	local string tip;
	behind = Adv_Low(ADV_ENTRY, adv_in[1]) - adv_in[0];
	slow = Adv_Limit(ADV_ENTRY, 15, 3);
	if (air && behind > slow)
	{
		adv_problem = ADV_STARTLOSS;
		target = Adv_Low(ADV_RUN, adv_runup[1]);
		if (ground && adv_lift[0] < Adv_Low(ADV_LIFT, adv_lift[1]) - Adv_Limit(ADV_LIFT, 15, 3))
		if (adv_duration[0] > 0 && adv_duration[1] > 0 && adv_runup[0] < target - Adv_Limit(ADV_RUN, 15, 5))
			return sprintf("Run-up: %+.0f vs %+.0f u/s. Check start", adv_runup[0], target);
		target = Adv_Low(ADV_AIR, adv_air[1]);
		if (adv_air[0] < target - Adv_Limit(ADV_AIR, 10, 3))
		{
			adv_problem = ADV_AIRLOSS;
			d = Adv_Low(ADV_TIME, adv_time[1]) - adv_time[0];
			if (d > 0.08) return sprintf("Air: %.2fs shorter. Check takeoff", d);
			if (adv_air[0] / adv_time[0] < adv_air[1] / adv_time[1])
			{
				if (adv_sync[0] >= 0 && adv_sync[0] < 80)
					return sprintf("Air: %.0f%% sync. Pair key with turn", adv_sync[0]);
				if (adv_coverage[0] && adv_actual[0] < adv_ideal[0] * 0.8)
					return sprintf("Air: %.0f vs %.0f deg/s. Turn faster", adv_actual[0], adv_ideal[0]);
				return sprintf("Air: %+.0f vs %+.0f u/s. Check strafes", adv_air[0], target);
			}
		}
	}
	d = adv_board[0] - Adv_Low(ADV_BOARD, adv_board[1]);
	// No launch to compare, as on a route's first ramp: arriving slow comes before the
	// boarding it spoils, when it cost more (height at 800 gravity).
	if (!air && behind > slow)
	if (behind * (adv_in[0] + behind * 0.5) / 800 > -d)
	{
		adv_problem = ADV_CARRY;
		return sprintf("Already %.0f u/s down before board", behind);
	}
	if (d < -Adv_Limit(ADV_BOARD, 15, 5))
	{
		adv_problem = ADV_BOARDLOSS;
		if (adv_along > 48) return sprintf("Board: %.0fu late. Try earlier", adv_along);
		if (adv_along < -48) return sprintf("Board: %.0fu early. Try later", -adv_along);
		return sprintf("Board: %.0fe down. Match entry angle", -d);
	}
	d = adv_ride[0] - Adv_Low(ADV_RIDE, adv_ride[1]);
	if (d < -Adv_Limit(ADV_RIDE, 20, 5))
	{
		adv_problem = ADV_RIDELOSS;
		if (adv_back[0] > Adv_High(ADV_BACK, adv_back[1]) + 5)
			return sprintf("Ride: %.0f deg more backturn. Smooth it", adv_back[0] - Adv_High(ADV_BACK, adv_back[1]));
		if (adv_rough[3] >= 0 && adv_rough[2] > Adv_High(ADV_ROUGH, adv_rough[3]) + 20 && adv_coverage[2] > 0)
			return "Ride: try a steadier turn rate";
		// Where it leaves you says more than the energy.
		target = Adv_Miss();
		if (target <= -16) return sprintf("Ride: %.0fe down, %.0fu low next ramp", -d, -target);
		return sprintf("Ride: %.0fe down. Check ramp line", -d);
	}
	adv_problem = ADV_EXITLOSS;
	tip = Adv_ExitTip();
	if (tip != "") return tip;
	if (behind > slow)
	{
		adv_problem = ADV_CARRY;
		return sprintf("Already %.0f u/s down before board", behind);
	}
	if (adv_speed[0] < Adv_Low(ADV_EXIT, adv_speed[1]) - Adv_Limit(ADV_EXIT, 15, 3))
	{
		if (fabs(adv_side) > 48) return sprintf("Exit %.0fu %s of line. Shift %s", fabs(adv_side), adv_side > 0 ? "left" : "right", adv_side > 0 ? "right" : "left");
		if (fabs(adv_leave) > 48) return sprintf("Exit %.0fu %s. Try %s", fabs(adv_leave), adv_leave > 0 ? "late" : "early", adv_leave > 0 ? "earlier" : "later");
	}
	adv_problem = ADV_GOOD;
	if (air && Adv_Odd(ADV_DUCKAIR, adv_duck[0]))
		return sprintf("%s in the air: all %g finishers did", adv_duck[0] > 0.5 ? "Stand" : "Duck", adv_count[ADV_DUCKAIR]);
	if (Adv_Odd(ADV_DUCKRIDE, adv_duck[1]))
		return sprintf("%s on this ramp: all %g finishers did", adv_duck[1] > 0.5 ? "Stand" : "Duck", adv_count[ADV_DUCKRIDE]);
	return "No clear loss on this ramp";
};

void(float row, float air, float ground) Adv_Print =
{
	print(row ? "  ref  " : "  you  ");
	if (air)
		print(sprintf("%s %.0f  air %+.0f u/s in %.2fs  ", ground ? "ground exit" : "ramp exit",
		              adv_lift[row], adv_air[row], adv_time[row]));
	else print("approach unavailable  ");
	if (ground && adv_duration[row] > 0)
		print(sprintf("ground %+.0f u/s in %.2fs  ", adv_runup[row], adv_duration[row]));
	print(sprintf("entry %.0f -> %.0f u/s  board %+.0fe  ride %+.0fe (%+.0f u/s)  backturn %.1f deg\n",
	              adv_in[row], adv_after[row], adv_board[row], adv_ride[row], adv_speed[row] - adv_after[row], adv_back[row]));
	print(sprintf("       exit %.0f horizontal, %+.0f vertical u/s, %+.1f deg\n",
	              adv_speed[row], adv_vz[row], adv_angle[row]));
	if (air)
	{
		print(sprintf("       air %+.0f u/s/s  ", adv_air[row] / adv_time[row]));
		Adv_PrintTurn(row);
	}
	print("       ride ");
	Adv_PrintTurn(2 + row);
	if (adv_curve[row] >= 0) print(sprintf("       path bend %.1f deg/100u\n", adv_curve[row]));
};

float(float s) Adv_Usable =
{
	if (ln_step[s] != 1 || ln_evcut[s] || ln_evdrop[s] || ln_n[s] < 2) return FALSE;
	if (LN_TRAIL(s)) return TRUE;
	if (!ln_on[s] || wt_lj_suspect[s] || wt_lj_map[s] == "") return FALSE;
	return ln_inf[s] == INF_MEASURED || ln_inf[s] == INF_INFERRED;
};

// HUD strings have to survive a console review of a different pair.
string adv_detail, adv_gap, adv_trend;
#define ADV_ROWS 8
string adv_table[ADV_ROWS];
float adv_showtable;

void(float row, string label, float yours, float theirs, float metric) Adv_TableRow =
{
	local string target;
	if (adv_count[metric] >= 2)
		target = sprintf("%.0f..%.0f", adv_min[metric], adv_max[metric]);
	else target = sprintf("%.0f", theirs);
	if (metric == ADV_ANGLE)
	{
		if (adv_count[metric] >= 2) target = sprintf("%.1f..%.1f", adv_min[metric], adv_max[metric]);
		else target = sprintf("%.1f", theirs);
		adv_table[row] = strzone(sprintf("%-13s %7.1f %16s", label, yours, target));
	}
	else adv_table[row] = strzone(sprintf("%-13s %7.0f %16s", label, yours, target));
};
float adv_lastout, adv_lastref, adv_lastgap, adv_revision, adv_released;

string() Adv_Trend =
{
	local float n;
	n = adv_histN[adv_key];
	if (n < 4) return sprintf("Ramp visits: %g", n);
	if (adv_common) return sprintf("%s %g/%g | exit trend %+.0f u/s", Adv_Label(adv_common), adv_totals[adv_common], n, adv_delta);
	return sprintf("%g visits | exit trend %+.0f u/s", n, adv_delta);
};

void(float y, float r, float mark, float out, float air) Adv_CacheRide =
{
	local string flight, range;
	Adv_Remember(y, ln_ei[out], r, mark);
	adv_trend = strzone(Adv_Trend());
	flight = air ? sprintf("%+.0f/%+.0f", adv_air[0], adv_air[1]) : "--";
	range = adv_size >= 2 ? sprintf("%.0f..%.0f (%g)", adv_min[ADV_EXIT], adv_max[ADV_EXIT], adv_size) : sprintf("%.0f", adv_speed[1]);
	adv_detail = strzone(sprintf("Air %s | exit %.0f/%s", flight, adv_speed[0], range));
	if (adv_showtable)
	{
		adv_table[0] = strzone("                  YOU       LINE / RANGE");
		if (air)
		{
			Adv_TableRow(1, "Launch u/s", adv_lift[0], adv_lift[1], ADV_LIFT);
			Adv_TableRow(2, "Air gain", adv_air[0], adv_air[1], ADV_AIR);
		}
		Adv_TableRow(3, "Entry u/s", adv_in[0], adv_in[1], ADV_ENTRY);
		Adv_TableRow(4, "Board e", adv_board[0], adv_board[1], ADV_BOARD);
		Adv_TableRow(5, "Ride e", adv_ride[0], adv_ride[1], ADV_RIDE);
		Adv_TableRow(6, "Exit u/s", adv_speed[0], adv_speed[1], ADV_EXIT);
		Adv_TableRow(7, "Exit deg", adv_angle[0], adv_angle[1], ADV_ANGLE);
	}
	if (adv_lastout != ln_ei[out] || adv_lastref != mark || adv_lastgap != cvar("hud_compare_gap"))
	{
		adv_lastgap = cvar("hud_compare_gap");
		adv_lastout = ln_ei[out];
		adv_lastref = mark;
		adv_gap = adv_lastgap ? Adv_Gap(y, out, r, mark) : "";
	}
};

// Fills every adv_* number for one ride of yours (board a, exit i) against the
// reference's (b, j). The tip, and adv_hasair / adv_hasground for what it covers.
float adv_hasair, adv_hasground;
string(float y, float a, float i, float r, float b, float j, float ya, float ra) Adv_Compare =
{
	local float p, q, air, ground, gy, gr;
	p = Adv_Launch(y, a, ya);
	q = Adv_Launch(r, b, ra);
	air = ground = FALSE;
	gy = gr = -1;
	if (p >= 0 && q >= 0)
	if (ln_es[p] == ln_es[q] && vlen(ln_ep[p] - ln_ep[q]) <= ADV_NEAR)
	{
		air = TRUE;
		ground = (floor(ln_es[p] / 4) == SEG_NONE);
	}
	if (ground)
	{
		gy = Adv_Ground(y, p, ya);
		gr = Adv_Ground(r, q, ra);
	}
	Adv_Read(0, y, p, a, i, gy);
	Adv_Read(1, r, q, b, j, gr);
	Adv_Measure(0, y, p, a, i);
	Adv_Measure(1, r, q, b, j);
	Adv_Offsets(a, i, b, j);
	adv_flight = Adv_Flight(r, j);
	adv_arrive[0] = Adv_Arrive(i);
	adv_arrive[1] = Adv_Arrive(j);
	Adv_Bands(y, a, i, r, b, j, air ? p : -1);
	adv_duck[0] = air ? Adv_Duck(y, ln_ei[p], ln_ei[a] - 1) : 0;
	adv_duck[1] = Adv_Duck(y, ln_ei[a], ln_ei[i]);
	adv_hasair = air;
	adv_hasground = ground;
	return Adv_Tip(air, ground);
};

// The HUD takes the latest completed ramp. The console also walks back through
// the chain, newest first. A missed match must not shift the chain by one.
string(float y, float r, float ya, float ra, float dump) Adv_Review =
{
	local float a, b, i, j, air, ground, count, limit;
	local string tip;
	if (!Adv_Usable(y) || !Adv_Usable(r)) return "Need full samples and ramp contacts";
	if (LN_TRAIL(y))
	{
		if (strcmp(wt_lj_map[r], serverkey("map")) || ln_track[r] != rg_track)
			return "Different map or track";
	}
	else if (strcmp(wt_lj_map[y], wt_lj_map[r]) || ln_track[y] != ln_track[r] || ln_leg[y] != ln_leg[r])
		return "Different map, track or leg";
	if (dump)
	{
		if (ln_inf[y] == INF_INFERRED || ln_inf[r] == INF_INFERRED)
			print("adviser: inferred contacts; imported physics or builds may differ. Model uses local settings.\n");
		if (substring(wt_ad_group[r], 0, 4) == "KSF:") print("adviser: KSF map build unknown; samples grouped by port and style\n");
		if ((!LN_TRAIL(y) && ln_g_assumed[y]) || ln_g_assumed[r])
			print("adviser: using g=800 where a recording has no gravity pin\n");
	}
	count = 0;
	limit = (r + 1) * LN_EVCAP;
	for (i = y * LN_EVCAP + ln_evn[y] - 1; i >= y * LN_EVCAP; i = i - 1)
	{
		if (ln_et[i] < ya || ln_ek[i] == LN_E_BREAK || ln_ek[i] == LN_E_STITCH) break;
		if (!Adv_Exit(i)) continue;
		if (count >= ADV_RIDES) break;
		count = count + 1;
		a = Adv_Entry(y, i, ya);
		if (a < 0)
		{
			if (!dump) return "Incomplete ramp contact";
			print(sprintf("adviser: exit %.2fs | short or incomplete contact\n", ln_et[i] - ya));
			continue;
		}
		j = Adv_Match(r, ra, a, i);
		if (j < 0 || j >= limit)
		{
			if (!dump) return "No unique match for this ramp";
			print(sprintf("adviser: board %.2fs | no unique match\n", ln_et[a] - ya));
			continue;
		}
		b = Adv_Entry(r, j, ra);
		if (!Adv_Span(y, ln_ei[a] - 1, ln_ei[i]) || !Adv_Span(r, ln_ei[b] - 1, ln_ei[j]))
		{
			if (!dump) return "Ramp samples incomplete";
			print(sprintf("adviser: board %.2fs | incomplete samples\n", ln_et[a] - ya));
			continue;
		}
		tip = Adv_Compare(y, a, i, r, b, j, ya, ra);
		air = adv_hasair;
		ground = adv_hasground;
		if (!dump)
		{
			Adv_CacheRide(y, r, j, i, air);
			return tip;
		}
		print(sprintf("adviser: board %.2fs vs %.2fs | %s\n", ln_et[a] - ya, ln_et[b] - ra, tip));
		Adv_Print(0, air, ground);
		Adv_Print(1, air, ground);
		print(sprintf("  offset vs selected line (+along/+left/+up): board %+.0f/%+.0f/%+.0fu, exit %+.0f/%+.0f/%+.0fu\n",
		              adv_along, adv_across, ln_ep[a] * '0 0 1' - ln_ep[b] * '0 0 1', adv_leave, adv_side, ln_ep[i] * '0 0 1' - ln_ep[j] * '0 0 1'));
		if (adv_flight >= 0.3)
			print(sprintf("  height at the next ramp after %.2fs: %+.0fu against the selected line\n", adv_flight, adv_arrive[0] - adv_arrive[1]));
		print(sprintf("  ducked: air %.0f%%, ramp %.0f%%\n", adv_duck[0] * 100, adv_duck[1] * 100));
		Adv_PrintBands();
		limit = b;
		i = a;
	}
	return count ? "" : "Waiting for a complete ramp";
};

// The live line survives a failed attempt until the next launch. Reuse only
// its own tip, never a different line that happens to occupy the same slot.
float adv_y, adv_r, adv_yg, adv_rg, adv_ya, adv_ra, adv_n;
string adv_tip;

void() Adv_FreeText =
{
	local float i;
	for (i = 0; i < ADV_ROWS; i = i + 1)
	if (adv_table[i] != "")
	{
		strunzone(adv_table[i]);
		adv_table[i] = "";
	}
	if (adv_tip != "") strunzone(adv_tip);
	if (adv_detail != "") strunzone(adv_detail);
	if (adv_trend != "") strunzone(adv_trend);
	adv_tip = adv_detail = adv_trend = "";
};

void() Adv_Clear =
{
	Adv_FreeText();
	adv_lastout = adv_lastref = -1;
	adv_gap = "";
};

void() Adv_Update =
{
	local float s;
	s = rg_cmpslot;
	if (!tr_on || tr_catching || !cvar("hud_compare_adviser"))
	{
		if (adv_tip != "") Adv_Clear();
		return;
	}
	if (adv_tip != "")
	if (adv_y != tr_live || adv_yg != ln_graphgen[adv_y] || adv_rg != ln_graphgen[adv_r] ||
	    ln_track[adv_r] != rg_track || (s >= 0 && s != adv_r)) Adv_Clear();
	if (getstatf(STAT_FS_TIMERSTATE) != TS_RUNNING) return;
	// A stage reset can leave the run clock running, but RG_Anchor has
	// no match again until launch. Keep this trail's last completed ride.
	if (s < 0 && tr_stopped && rg_armed) return;
	if (s < 0 || s == LN_S_TASREF)
	{
		Adv_Clear();
		return;
	}
	if (adv_tip != "" && adv_n == ln_evn[tr_live] && adv_ya == rg_cmpam && adv_ra == rg_cmpanc &&
	    adv_revision == wt_ad_revision && adv_released == ln_coachrev && adv_lastgap == cvar("hud_compare_gap") &&
	    adv_showtable == cvar("hud_compare_report")) return;
	Adv_FreeText();
	adv_showtable = cvar("hud_compare_report");
	adv_revision = wt_ad_revision;
	adv_released = ln_coachrev;
	if (adv_lastout < 0) adv_lastgap = cvar("hud_compare_gap");
	adv_y = tr_live;
	adv_r = s;
	adv_yg = ln_graphgen[tr_live];
	adv_rg = ln_graphgen[s];
	adv_n = ln_evn[tr_live];
	adv_ya = rg_cmpam;
	adv_ra = rg_cmpanc;
	adv_tip = strzone(Adv_Review(tr_live, s, adv_ya, adv_ra, FALSE));
	if (adv_detail == "")
	{
		adv_lastout = -1;
		adv_lastgap = cvar("hud_compare_gap");
		adv_gap = "";
	}
};

float(vector p, float y, float sz, float lh) Adv_Draw =
{
	local string label;
	local float i;
	if (adv_tip == "") return y;
	label = "SURF ADVISER";
	if (ln_inf[adv_r] == INF_INFERRED) label = strcat(label, " / inferred");
	if (ln_g_assumed[adv_r]) label = strcat(label, " / g~800");
	HUD_Text([p_x, y, 0], label, sz, '0.48 0.90 0.85', 1);
	HUD_Text([p_x, y + lh, 0], adv_tip, sz, '1 1 1', 1);
	y += lh * 2;
	if (adv_detail != "")
	{
		if (adv_showtable)
		{
			for (i = 0; i < ADV_ROWS; i = i + 1)
			if (adv_table[i] != "")
			{
				HUD_Text([p_x, y, 0], adv_table[i], sz, i ? '0.84 0.88 0.96' : '0.48 0.90 0.85', 1);
				y += lh;
			}
		}
		else
		{
			HUD_Text([p_x, y, 0], adv_detail, sz * 0.90, '0.84 0.88 0.96', 1);
			y += lh;
		}
		HUD_Text([p_x, y, 0], adv_trend, sz * 0.90, '0.84 0.88 0.96', 1);
		y += lh;
		if (adv_gap != "")
		{
			HUD_Text([p_x, y, 0], adv_gap, sz, '1 0.84 0.52', 1);
			y += lh;
		}
	}
	return y + lh * 0.3;
};

void() Adv_Console =
{
	local float y, r;
	local string msg;
	if (argv(2) == "history" && argv(3) == "")
	{
		if (!cvar("hud_compare") || !cvar("hud_compare_adviser")) Adv_Clear();
		else Adv_Update();
		if (adv_trend == "") print("adviser: no matched live ride\n");
		else
		{
			print("adviser: ", adv_trend, "\n");
			for (y = 0; y < 7; y = y + 1)
				if (adv_totals[y]) print(sprintf("  %s: %g\n", Adv_Label(y), adv_totals[y]));
		}
		return;
	}
	if (argv(3) != "" && argv(4) == "")
	{
		y = stof(argv(2)) - 1;
		r = stof(argv(3)) - 1;
		if (!(y >= 0 && y < Scores_LineMax() && r >= 0 && r < Scores_LineMax() && y == floor(y) && r == floor(r)))
		{
			print("adviser: expected two Line numbers\n");
			return;
		}
		if (sb_ln_st[y] != SBL_ON || sb_ln_st[r] != SBL_ON)
		{
			print("adviser: load both recordings first (scores lines)\n");
			return;
		}
		y = LN_BOARDSLOT(y);
		r = LN_BOARDSLOT(r);
		msg = Adv_Review(y, r, ln_start[y], ln_start[r], TRUE);
	}
	else if (argv(2) == "" && !rec_wt_on && !ui_rw_on && !Spec_Active() && cvar("hud_compare"))
	{
		Adv_Update();
		if (adv_tip == "") msg = "Enable Surf Adviser and start a run against Compare";
		else
		{
			if (adv_trend != "") print("adviser: ", adv_trend, "\n");
			if (adv_detail != "" && adv_lastgap) print("adviser: ", adv_gap == "" ? "gap model unavailable" : adv_gap, "\n");
			msg = Adv_Review(adv_y, adv_r, adv_ya, adv_ra, TRUE);
		}
	}
	else msg = "compare adviser [your-line reference-line]";
	if (msg != "") print("adviser: ", msg, "\n");
};
