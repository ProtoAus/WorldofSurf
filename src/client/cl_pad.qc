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
	if (kc_cap_i >= 0 || (!spec && !rec_wt_open && !UI_CursorHeld())) return 0;     // a bind wants the button itself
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

float() PadCur_Looks = { return Spec_Active() || (rec_wt_open && wt_cam_look); };

float(float axis, float value) PadCur_Axis =
{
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

void() PadCur_Draw =
{
	if (!pc_show) return;
	Battle_Disc2D(pc_pos, 7, '0 0 0', 0.7);
	Battle_Disc2D(pc_pos, 5, '1 1 1', 1);
};
