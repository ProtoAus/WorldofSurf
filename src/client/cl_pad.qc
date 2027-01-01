/*
  cl_pad.qc -- P2691: a controller in the windows a map opens over itself (HUD editor, results, board, replay)
  and in spectate.  Those are made for a mouse, so while one has the cursor (UI_CursorHeld) the right stick
  moves a pointer and the buttons below are the mouse's; everywhere else a button is only its own bind.
  A button nobody wanted as a mouse's still runs its bind, so A off a window jumps.
*/
#define PC_N 10
float  pc_to[PC_N];             // what each button was at its press, so the release is the same key's
vector pc_stick, pc_pos;
float  pc_show, pc_time;           // the pointer is ours to draw; last frame's cltime
float  pc_updown;                  // P2715: the left stick, down is positive

float(float scan) PadCur_Index =
{
	if (scan == K_GP_A) return 0;
	if (scan == K_GP_B) return 1;
	if (scan == K_GP_X) return 2;
	if (scan == K_GP_Y) return 3;
	if (scan == K_GP_LTRIGGER) return 4;
	if (scan == K_GP_RTRIGGER) return 5;
	if (scan == K_GP_DPAD_UP) return 6;
	if (scan == K_GP_DPAD_DOWN) return 7;
	if (scan == K_GP_DPAD_LEFT) return 8;
	if (scan == K_GP_DPAD_RIGHT) return 9;
	return -1;
};

float(float i) PadCur_Means =
{
	local float spec;
	spec = Spec_Active();
	if (bl_mode == BL_CAPTURE || (!spec && !rec_wt_open && !UI_CursorHeld())) return 0;     // a bind wants the button itself
	if (i == 0) return K_MOUSE1;
	if (i == 1) return K_ESCAPE;
	if (i == 2) return K_MOUSE2;
	if (i == 3) return (spec || rec_wt_open) ? K_SPACE : 0;
	if (i == 4) return spec ? K_MOUSE2 : 0;
	if (i == 5) return spec ? K_MOUSE1 : 0;
	if (i == 6) return K_MWHEELUP;
	if (i == 7) return K_MWHEELDOWN;
	return rec_wt_open ? ((i == 8) ? K_LEFTARROW : K_RIGHTARROW) : 0;
};

// The key a controller's button stands for now, or the button itself.
float(float evtype, float scan) PadCur_Key =
{
	local float i, k;
	i = PadCur_Index(scan);
	if (i < 0) return scan;
	if (evtype == IE_KEYDOWN) pc_to[i] = PadCur_Means(i);
	k = pc_to[i];
	if (evtype == IE_KEYUP) pc_to[i] = 0;
	return k ? k : scan;
};

// P2715: in the air a sideways push that dips a little is also a pull back, which turns the wish and brakes. pad_airback
// keeps that share of the back: at 0.25 a 20 degree dip acts as 5, and straight back still brakes as at 1 with surf's
// air acceleration; at 0 it does not brake. The left stick's only: a held +back key stays whole, and so does the stick
// on the ground, on a ladder, swimming and in noclip.
void() Pad_AirBack =
{
	local float k;

	if (input_movevalues_x >= 0 || !pc_updown || Keys_Held(FSK_BACK)) return;
	k = bound(0, cvar("pad_airback"), 1);
	if (k >= 1 || getstatf(STAT_FS_MOVETYPE) != MOVETYPE_WALK) return;
	if (getstatf(STAT_FS_PMFLAGS) & PMF_LADDER) return;
	// The predicted flag, because the stat is a round trip late; but that flag is 0 where a teleport put you, 2 units up,
	// until you move. There the stat is right and you are not rising or falling.
	if (pmove_onground) return;
	if (getstatf(STAT_FS_FLAGS) & FL_ONGROUND)
	if (time - ga_phook > 0.25 || fabs(pmove_vel_z) < 1) return;
	if (GA_Water(pmove_org) >= 2) return;
	input_movevalues_x = input_movevalues_x * k;
};

float() PadCur_Looks = { return Spec_Active() || (rec_wt_open && wt_cam_look); };

float(float axis, float value, float devid) PadCur_Axis =
{
	if (fabs(value) > 0.5)          // P2692: a stick or trigger in use, though a key was the last press
	{
		pr_active = TRUE;
		pad_dev = devid;
	}
	if (axis == PAD_LT_DOWN) pc_updown = value;
	if (axis == PAD_RT_RIGHT) pc_stick_x = value;
	else if (axis == PAD_RT_DOWN) pc_stick_y = value;
	else return FALSE;
	return UI_CursorHeld() || PadCur_Looks();
};

// A mouse that moves takes the pointer back.
void(float x, float y) PadCur_Mouse =
{
	if (pc_show && vlen([x, y] - pc_pos) > 2) pc_show = pad_last = FALSE;
};

// Turn a watched camera by degrees. Its input is a mouse's (Spec_MouseAngles), so undo what that does to counts.
void(float yaw, float pitch) PadCur_Look =
{
	local float mx, my;
	local vector px, vs;

	px = getproperty(VF_SCREENPSIZE);
	vs = getproperty(VF_SCREENVSIZE);
	mx = cvar("sensitivity") * cvar("m_yaw");
	my = cvar("sensitivity") * cvar("m_pitch");
	if (!mx || !my || !px_x || !px_y) return;
	if (cvar("joyadvaxisu_scale") < 0) pitch = -pitch;
	CL_InputEvent(IE_MOUSEDELTA, yaw / mx * vs_x / px_x, pitch / my * vs_y / px_y, 0);
};

void(vector scr) PadCur_Frame =
{
	local float dt, m;
	local vector d;

	dt = bound(0, cltime - pc_time, 0.05);
	pc_time = cltime;
	if (!UI_CursorHeld()) pc_show = FALSE;
	d = '0 0 0';
	m = vlen(pc_stick);
	if (m > 0.24)
	{
		m = min(1, (m - 0.24) / 0.76);
		d = normalize(pc_stick) * m * m * dt;
	}
	if (UI_CursorHeld())
	{
		if (d == '0 0 0' && (pc_show || !pad_last)) return;
		if (!pc_show) pc_pos = cl_ptr_real_ok ? cl_ptr_real : scr * 0.5;
		pc_show = TRUE;
		pc_pos_x = bound(0, pc_pos_x + d_x * scr_y * 1.5, scr_x - 1);
		pc_pos_y = bound(0, pc_pos_y + d_y * scr_y * 1.5, scr_y - 1);
		cl_ptr_real = pc_pos;           // a device's, as a mouse's is
		cl_ptr_real_t = gettime(0);
		cl_ptr_real_ok = cl_input_real = TRUE;
		CL_InputEvent(IE_MOUSEABS, pc_pos_x, pc_pos_y, 0);
		cl_input_real = FALSE;
	}
	else if (d != '0 0 0')
	{
		if (PadCur_Looks()) PadCur_Look(d_x * 360 * cvar("joyyawsensitivity"), d_y * 360 * cvar("joypitchsensitivity"));
	}
};

// P2692: weak spins do not turn a motor, so anything that is there starts at 12%.
float(float feel) PadRumble_Of = { return min(feel * 4, 0.12) + 0.88 * bound(0, feel, 1); };

/*
  P2692: the heavy motor is the slide, by ramp speed; the light one the strafe warning, by its sound's level.
  Each word lasts 0.4 s, so a menu, a map change or a hang cannot leave a motor on. A steady one is said
  again every 0.15 s, a change after 0.03: more often is only work for the pad.
*/
float pr_saidlow, pr_saidhigh, pr_time;
void() PadRumble_Frame =
{
	local float k, dt, wait;

	k = Pad_Rumbles() ? bound(0, cvar("pad_rumble"), 1) : 0;
	dt = bound(0, clframetime, 0.08);
	pr_low = SurfSfx_Fade(pr_low, k * PadRumble_Of(sfa_feel_ramp), dt, 0.12);
	pr_high = SurfSfx_Fade(pr_high, k * PadRumble_Of(sfa_feel_wind), dt, 0.12);
	if (pr_low < 0.02) if (!sfa_feel_ramp || !k) pr_low = 0;
	if (pr_high < 0.02) if (!sfa_feel_wind || !k) pr_high = 0;
	if (!pr_low && !pr_high && !pr_saidlow && !pr_saidhigh) return;
	wait = 0.15;
	if (fabs(pr_low - pr_saidlow) > 0.03 || fabs(pr_high - pr_saidhigh) > 0.03 || (!pr_low && !pr_high)) wait = 0.03;
	if (cltime - pr_time < wait && cltime >= pr_time) return;
	pr_time = cltime;
	pr_saidlow = pr_low;
	pr_saidhigh = pr_high;
	if (checkbuiltin(gp_rumble)) gp_rumble(pad_dev, pr_low * 65535, pr_high * 65535, 400);
};

void() PadCur_Draw =
{
	if (!pc_show) return;
	Battle_Disc2D(pc_pos, 7, '0 0 0', 0.7);
	Battle_Disc2D(pc_pos, 5, '1 1 1', 1);
};
