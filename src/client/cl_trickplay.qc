// P2612. One complete WR and one personal recording for the chosen trick.
// A separate receive slot keeps a partial replacement off screen.
#include "cl_trickcamera.qc"
float *tl_data[4];
float tl_count[4], tl_duration[4], tl_dirty[4];
string tl_names[4];
float tl_reccode;               // P2631: which run TL_REC asks for (sh_defs.qc)
float tl_none;                  // the server said this route has no fastest line: don't ask on every retry
void() TrickUI_Settle;
void(string text) TrickUI_Note;
float *tl_in;
float tl_received, tl_length, tl_source, tl_loading, tl_timeout, tl_requestat;
string tl_in_name;
float tl_line, tl_ghost, tl_watch, tl_want, tl_camera, tl_pause, tl_pos, tl_last, tl_ping;
float tl_hold, tl_duck, tl_rate, tl_slider, tl_ground;
vector tl_point, tl_angle;
float tl_sort, tl_page, tl_pages, tl_players, tl_rows;
string tl_rowname[6];
float tl_rank[6], tl_time[6], tl_speed[6], tl_finishes[6], tl_play[6];

// Match both edges of a hold. A delayed release must not cancel a switch
// from watching the leader to watching a personal best, even on the same route.
float tl_serial;
void(float mode) TrPlay_Send =
{
	localcmd(sprintf("cmd trview %g %.0f %.0f\n", mode, tl_serial, trui_route));
};

void() TrPlay_Release =
{
	if (tl_watch)
	{
		Watch_NavClear();
		UI_CursorRelease(UIC_TRICKS);
		if (!UI_CursorHeld()) sui_reset_actions();
	}
	tl_watch = tl_want = tl_hold = tl_pause = 0;
	TrCam_Clear();
};

void() TrPlay_Stop =
{
	if (tl_watch || tl_hold) TrPlay_Send(0);
	TrPlay_Release();
};

void() TrPlay_Reset =
{
	local float i;
	TrPlay_Stop();
	for (i = TL_WR; i <= TL_REC; ++i)
	{
		if (tl_data[i]) memfree(tl_data[i]);
		tl_data[i] = 0; tl_count[i] = tl_dirty[i] = tl_duration[i] = 0;
		if (strlen(tl_names[i])) strunzone(tl_names[i]);
		tl_names[i] = "";
	}
	if (tl_in) memfree(tl_in);
	tl_in = 0;
	if (strlen(tl_in_name)) strunzone(tl_in_name);
	tl_in_name = "";
	tl_received = tl_loading = tl_source = tl_ghost = tl_board = tl_requestat = tl_none = tl_reccode = 0;
	tl_line = TL_WR;
};

float(float kind) TrPlay_Has = { return kind > 0 && tl_count[kind] > 1; };

void(float id, float done) TrPlay_Select =
{
	if (!trui_state || trui_route != id) TrPlay_Reset();
	if (done) return;
	TrPlay_Stop();
	tl_board = tl_received = tl_source = 0;
	if (tl_loading == TL_PB && (tl_line == TL_PB || tl_ghost == TL_PB)) tl_dirty[TL_PB] = TRUE;
	// FTE can parse events before running stufftext from the same packet.
	// Pull only once the route and step count are installed on this client.
	// P2631: a retry keeps a line it has, and an answer of none (wos_trnew marks a new one);
	// refetching on every reset flashed the HUD's line row on and off. The pick stopped any transfer.
	tl_loading = 0;
	if (!TrPlay_Has(TL_WR)) if (!tl_none) tl_dirty[TL_WR] = TRUE;
	tl_requestat = max(tl_requestat, cltime + 0.29);
};

string(float kind) TrPlay_Kind = { return kind == TL_PB ? "PB" : (kind == TL_REC ? "Run" : "Fastest"); };
vector(float kind) TrPlay_Colour = { return kind == TL_PB ? '0.92 0.48 1' : (kind == TL_REC ? '1 0.78 0.42' : '0.13 0.98 0.83'); };

void(float kind) TrPlay_Missing =
{
	if (tl_loading == kind) tl_loading = tl_received = tl_source = 0;
	if (tl_watch == kind) TrPlay_Stop();
	if (tl_data[kind]) memfree(tl_data[kind]);
	if (strlen(tl_names[kind])) strunzone(tl_names[kind]);
	tl_names[kind] = ""; tl_data[kind] = 0;
	tl_count[kind] = tl_duration[kind] = tl_dirty[kind] = 0;
	if (tl_want == kind) tl_want = 0;
	if (tl_ghost == kind) tl_ghost = 0;
	if (tl_line == TL_PB && kind == TL_PB) tl_line = 0;
};

void() TrPlayback_Event =
{
	local float id, kind, total, start, count, i, good, ms, pitch, yaw, flags, step;
	local float *r;
	local vector pos;
	local string name;
	id = readlong(); kind = readbyte(); total = readshort(); start = readshort(); count = readbyte();
	good = (trui_state && id == trui_route && kind >= TL_WR && kind <= TL_REC && total >= 2 && total <= TL_MAX && start >= 1 && count >= 1 && count <= TL_CHUNK && start + count <= total + 1);
	if (start == 1)
	{
		name = readstring();
		if (!TrickUI_Token(name, FALSE) || strlen(name) > 24) good = FALSE;
		if (good)
		{
			if (strlen(tl_in_name)) strunzone(tl_in_name);
			tl_in_name = strzone(name);
			if (!tl_in) tl_in = (float *)memalloc(TL_BYTES);
			tl_received = 0; tl_length = total; tl_source = kind;
		}
	}
	if (!tl_in || tl_source != kind || tl_length != total || tl_received + 1 != start) good = FALSE;
	// Always consume the entire packet even after a switch or a rejected row.
	for (i = 0; i < count; ++i)
	{
		ms = readlong(); pos_x = readfloat(); pos_y = readfloat(); pos_z = readfloat();
		pitch = readshort() / 64; yaw = readshort() / 64; flags = readbyte(); step = readshort();
		if (!good) continue;
		if (!(ms >= 0 && ms <= 16777215 && fabs(pos_x) <= 131072 && fabs(pos_y) <= 131072 && fabs(pos_z) <= 131072 && flags <= 7 && step >= 1 && step <= trui_total)) good = FALSE;
		if (tl_received)
		{
			if (tl_in[(tl_received - 1)*10] >= ms || tl_in[(tl_received - 1)*10 + 7] > step) good = FALSE;
		}
		else if (ms != 0) good = FALSE;
		if (!good) continue;
		r = &tl_in[tl_received * 10];
		r[0] = ms; r[1] = pos_x; r[2] = pos_y; r[3] = pos_z; r[4] = pitch; r[5] = yaw;
		r[6] = flags & 1; r[7] = step; r[8] = flags & 2; r[9] = (flags & 4) != 0;
		++tl_received;
	}
	if (!good) return;
	tl_loading = kind; tl_timeout = cltime + 8;
	if (tl_received != total) return;
	if (tl_in[(total-1)*10+7] != trui_total) { TrPlay_Missing(kind); return; }
	if (tl_data[kind]) memfree(tl_data[kind]);
	if (strlen(tl_names[kind])) strunzone(tl_names[kind]);
	tl_names[kind] = tl_in_name; tl_in_name = "";
	tl_data[kind] = tl_in; tl_in = 0;
	tl_count[kind] = total; tl_duration[kind] = tl_data[kind][(total-1)*10];
	tl_loading = tl_received = tl_source = 0;
	dprint(sprintf("Trick line: %.0f %s %g poses %.0f ms\n", id, TrPlay_Kind(kind), total, tl_duration[kind]));
};

void(float action, float kind) TrPlay_Action =
{
	if (!trui_state) return;
	TrickUI_Close();
	if (action == 1) tl_line = kind;
	else if (action == 2) { tl_ghost = kind; if (!kind) TrCam_Clear(); }
	else
	{
		TrPlay_Stop();
		if (!kind || TrickUI_Busy() || rec_wt_on || rec_gh_on || rw_on || Spec_Active()) return;
		tl_want = kind;
	}
	if (kind && !TrPlay_Has(kind) && tl_loading != kind) tl_dirty[kind] = TRUE;
};

// P2631: play the run a board or feed row names, in the same demo player. Always fetched afresh:
// a rank may name another run by now.
void(float code) TrPlay_Record =
{
	if (!trui_state || code < 1) return;
	TrPlay_Action(3, TL_REC);
	if (tl_want != TL_REC) return;
	tl_reccode = code; tl_dirty[TL_REC] = TRUE;
	TrickUI_Note("Loading that run...");
};

void() TrPlay_Camera =
{
	tl_camera = 3 - tl_camera;
	Watch_NavClear(); TrCam_Clear();
};

void() TrPlay_Pause =
{
	Watch_NavClear();
	if (tl_pause && tl_pos >= tl_duration[tl_watch]) tl_pos = 0;
	tl_pause = !tl_pause;
};

void(float f) TrPlay_Scrub =
{
	Watch_NavClear();
	tl_pos = f * tl_duration[tl_watch];
};

void(float f) TrPlay_Speed =
{
	tl_slider = PlayBar_Snap(f);
	tl_rate = PlayBar_Rate(tl_slider);
};

void(float focus) TrPlay_Frame =
{
	local float i, dt, seek;
	if (!trui_state) return;
	TrickUI_Settle();
	if (tl_want && (trui_open || TrickUI_Busy() || rec_wt_on || rw_on || rec_gh_on || Spec_Active() || intermission)) TrPlay_Stop();
	if (tl_watch || tl_hold)
	{
		// An active replay owns UIC_TRICKS. Chat and other panels suspend
		// its scrub input, not the hold; the original viewer behaves likewise.
		if (rec_wt_on || rw_on || rec_gh_on || Spec_Active() || intermission || (tl_hold && cltime > tl_hold)) { TrPlay_Stop(); return; }
		if (tl_watch)
		{
			if (cltime >= tl_ping) { TrPlay_Send(2); tl_ping = cltime + 3; }
			dt = max(0, cltime - tl_last); tl_last = cltime;
			seek = PlayBar_NavStep(dt, focus);
			if (seek) { tl_pause = TRUE; tl_pos += 1000 * seek; }
			if (!tl_pause) tl_pos += 1000 * dt * tl_rate;
			tl_pos = bound(0, tl_pos, tl_duration[tl_watch]);
			if (tl_pos >= tl_duration[tl_watch]) tl_pause = TRUE;
		}
		return;
	}
	if (tl_loading && cltime > tl_timeout) TrPlay_Missing(tl_loading);
	if (!tl_loading && cltime >= tl_requestat)
	for (i = TL_WR; i <= TL_REC; ++i)
	if (tl_dirty[i])
	{
		tl_dirty[i] = FALSE; tl_loading = i; tl_timeout = cltime + 8;
		tl_requestat = cltime + 0.4;
		localcmd(sprintf("cmd trline %g %.0f %.0f\n", i, trui_route, i == TL_REC ? tl_reccode : (i == TL_WR && !tl_want && !tl_ghost))); return;
	}
	if (tl_want && TrPlay_Has(tl_want) && !tl_dirty[tl_want] && !tl_loading)
	{
		tl_serial = (tl_serial % 999999) + 1;
		tl_hold = cltime + 4; TrPlay_Send(1);
	}
};

void(float id, float serial) TrPlay_Ack =
{
	if (serial != tl_serial || (!tl_hold && !tl_watch)) return;
	if (!id) { TrPlay_Release(); return; }
	if (!tl_hold || id != trui_route || !TrPlay_Has(tl_want) || trui_open || TrickUI_Busy()) { TrPlay_Stop(); return; }
	tl_watch = tl_want; tl_want = tl_hold = tl_pause = tl_pos = 0;
	tl_camera = 1; tl_last = cltime; tl_ping = cltime + 3;
	TrPlay_Speed(0.5); Watch_NavClear();
	UI_CursorClaim(UIC_TRICKS); sui_reset_actions();
	dprint(sprintf("Trick replay: %g / %s / %.0f ms\n", id, TrPlay_Kind(tl_watch), tl_duration[tl_watch]));
};

float(float ev, float key, float ch, float dev) TrPlay_Input =
{
	if (!tl_watch || chat_typing || sc_held || rec_sb_open || UI_CursorHeld() != UIC_TRICKS) return FALSE;
	if (ev == IE_MOUSEABS || ev == IE_MOUSEDELTA || key == K_MOUSE1 || key == K_MOUSE2)
	{
		if (ev == IE_KEYDOWN) _sui_mouse_move(_cursor_position, FALSE);
		sui_input_event(ev, key, ch, dev);
		return TRUE;
	}
	if (ev != IE_KEYDOWN) return FALSE;
	// Watch_Track has already paired the original physical press with its bind.
	if (wt_navix >= 0)
	{
		if (wt_navrepeat) return wt_naveaten;
		wt_navowned[wt_navix] = TRUE;
		if (wt_navdir[wt_navix])
		{
			wt_navactive[wt_navix] = tl_pause = TRUE;
			if (Watch_NavDirection()) tl_pos = bound(0, tl_pos + wt_navdir[wt_navix] * 40, tl_duration[tl_watch]);
			return TRUE;
		}
		TrPlay_Pause(); return TRUE;
	}
	if (key == K_ESCAPE) TrPlay_Stop();
	else if (key == K_SPACE || key == K_ENTER) { if (!chat_rep) TrPlay_Pause(); }
	else if (key == 'c') { if (!chat_rep) TrPlay_Camera(); }
	else if (key == K_LEFTARROW || key == K_RIGHTARROW)
		tl_pos = bound(0, tl_pos + (key == K_LEFTARROW ? -1000 : 1000), tl_duration[tl_watch]);
	else return FALSE;
	return TRUE;
};

// Last pose at or before ms. Cuts hold the preceding pose, never fly across a teleport.
float(float kind, float ms) TrPlay_Index =
{
	local float lo, hi, mid;
	lo = 0; hi = tl_count[kind] - 1;
	while (lo < hi)
	{
		mid = ceil((lo + hi) * 0.5);
		if (tl_data[kind][mid * 10] > ms) hi = mid - 1;
		else lo = mid;
	}
	return lo;
};

// P2631: Catmull-Rom through the neighbouring poses (a cut ends the curve), so a 40 ms recording
// curves instead of kinking at each sample; grounded drives the body's gait.
vector(float *r) TrPlay_At = { return [r[1], r[2], r[3]]; };
void(float kind, float ms) TrPlay_Pose =
{
	local float i, f, f2, f3, last;
	local float *a;
	local float *b;
	local vector p0, p1, p2, p3;
	last = tl_count[kind] - 1;
	i = TrPlay_Index(kind, ms);
	a = &tl_data[kind][i * 10]; b = &tl_data[kind][min(i+1, last) * 10];
	f = 0;
	if (!b[8] && b[0] > a[0]) f = bound(0, (ms - a[0]) / (b[0] - a[0]), 1);
	p1 = TrPlay_At(a); p2 = TrPlay_At(b);
	p0 = p1; p3 = p2;
	if (i > 0 && !a[8]) p0 = TrPlay_At(&tl_data[kind][(i - 1) * 10]);
	if (i + 2 <= last && !tl_data[kind][(i + 2) * 10 + 8]) p3 = TrPlay_At(&tl_data[kind][(i + 2) * 10]);
	f2 = f * f; f3 = f2 * f;
	tl_point = (p1 * 2 + (p2 - p0) * f + (p0 * 2 - p1 * 5 + p2 * 4 - p3) * f2 + (p1 * 3 - p0 - p2 * 3 + p3) * f3) * 0.5;
	tl_angle = [a[4] + (b[4] - a[4]) * f, a[5] + (anglemod(b[5] - a[5] + 180) - 180) * f, 0];
	tl_duck = a[6];
	tl_ground = f < 0.5 ? a[9] : b[9];
};

float() TrPlay_Clock =
{
	if (trui_state == TRUI_RUNNING) return 1000 * max(0, cltime - trui_epoch);   // P2631: the smooth clock
	return 0;
};

void() TrPlay_View =
{
	local float ms;
	if (tl_watch)
	{
		TrPlay_Pose(tl_watch, tl_pos);
		TrCam_View(tl_camera, tl_point, tl_angle, tl_duck);
		PVS_Publish(getproperty(VF_ORIGIN));
		if (tl_camera == 2) TrCam_Body(tl_point, tl_angle, tl_duck, TrPlay_Colour(tl_watch), TRUE, tl_ground);
	}
	else if (TrPlay_Has(tl_ghost) && trui_state <= TRUI_RUNNING && !hud_external_view && !trui_open && !Spec_Active())
	{
		ms = TrPlay_Clock();
		if (ms > tl_duration[tl_ghost] + 1000) return;
		TrPlay_Pose(tl_ghost, ms);
		TrCam_Body(tl_point, tl_angle, tl_duck, TrPlay_Colour(tl_ghost), FALSE, tl_ground);
	}
};

void(vector scr) TrPlay_Hud =
{
	local float action, ms, length, fraction, u, w, step;
	local vector p;
	local string title, clock, label, hint;
	ms = tl_pos; length = tl_duration[tl_watch]; fraction = ms / length;
	step = tl_data[tl_watch][TrPlay_Index(tl_watch, ms)*10 + 7];
	sui_begin(scr_x, scr_y);
	PlayBar_Layout(scr, FALSE);
	title = strcat(tl_names[tl_watch], "   /   ", trui_title);
	clock = strcat(Time_MsString((int)ms), " / ", Time_MsString((int)length));
	action = PlayBar_Header(title, clock, tl_names[tl_watch], "", "", tl_camera == 1 ? "First person" : "Third person", tl_pause);
	PlayBar_Track(fraction);
	PlayBar_Sliders(fraction, TrPlay_Scrub, tl_slider, tl_rate, TrPlay_Speed);
	p = playbar.pos; u = playbar.tiny; w = playbar.w - playbar.pad * 2;
	p_x += playbar.pad; p_y += playbar.h - playbar.pad - u - 2;
	label = sprintf("%s   /   Step %g of %g", TrPlay_Kind(tl_watch), step - 1, trui_total - 1);
	UK_TextR(p + [w, 0], u, label, TrPlay_Colour(tl_watch), 1);
	w -= UK_TextW(label, u) + playbar.pad;
	hint = "Space / Jump: play/pause   Arrows: 1s   Strafe: scrub   Esc: close";
	if (UK_TextW(hint, u) > w) hint = "Space: play/pause   Arrows: 1s   Esc: close";
	if (UK_TextW(hint, u) > w) hint = "Space: play/pause";
	if (UK_TextW(hint, u) <= w) UK_Text(p, u, hint, SUI_THEME_DIM, 1);
	sui_end(); Font_Reset();
	if (action == PLAYBAR_CLOSE) TrPlay_Stop();
	else if (action == PLAYBAR_CAMERA) TrPlay_Camera();
};
