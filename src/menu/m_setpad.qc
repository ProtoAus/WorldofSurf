// P2689: Settings > Controller: the sticks, then every action's buttons. Included by m_settings.qc after m_setkeys.qc.
// The stick settings are the engine's (in_generic.c); seta keeps them.

// Both of a stick's axes have a dead zone of their own, and the engine joins them: v each is v * sqrt(2) of the travel.
#define MSET_DEAD 1.41421356

void(string cv, string cv2, string label, string hint) MSet_PadDead =
{
	local float cy, v, r;
	cy = MSet_FilterRow(label, hint, strcat("deadzone ", cv));
	if (cy < 0) return;
	v = bound(0, rint(cvar(cv) * MSET_DEAD * 100), 50);
	mset_ragslide = v / 50;
	r = MSet_Slider(strcat("set_", cv), strcat("set_", cv, "_down"), strcat("set_", cv, "_up"), cy, v / 50, 50, sprintf("%g%%", v), MSet_RagSlide);
	r = bound(0, rint(mset_ragslide * 50) + r, 50);
	if (r == v) return;
	MSet_RagSet(cv, r / 100 / MSET_DEAD);
	MSet_RagSet(cv2, r / 100 / MSET_DEAD);
};

// A sensitivity of 1 turns 360 degrees a second at the edge.
void(string cv, string label, string hint, float top) MSet_PadSpeed =
{
	local float cy, v, r, steps;
	cy = MSet_FilterRow(label, hint, strcat("sensitivity look ", cv));
	if (cy < 0) return;
	steps = top / 10;
	v = bound(1, rint(cvar(cv) * 36), steps);
	mset_ragslide = (v - 1) / (steps - 1);
	r = MSet_Slider(strcat("set_", cv), strcat("set_", cv, "_down"), strcat("set_", cv, "_up"), cy, (v - 1) / (steps - 1), steps - 1, sprintf("%g", v * 10), MSet_RagSlide);
	r = bound(1, rint(mset_ragslide * (steps - 1)) + 1 + r, steps);
	if (r != v) MSet_RagSet(cv, r / 36);
};

// P2692: a new strength is felt at once, on both motors
void() MSet_PadRumble =
{
	local float cy, v, r;
	cy = MSet_FilterRow("Rumble", "Ramp speed and sharp strafes", "pad_rumble vibration haptics");
	if (cy < 0) return;
	v = bound(0, rint(cvar("pad_rumble") * 10), 10);
	mset_ragslide = v / 10;
	r = MSet_Slider("set_padrumble", "set_padrumble_down", "set_padrumble_up", cy, v / 10, 10, v ? sprintf("%g%%", v * 10) : "Off", MSet_RagSlide);
	r = bound(0, rint(mset_ragslide * 10) + r, 10);
	if (r == v) return;
	MSet_RagSet("pad_rumble", r / 10);
	if (pad_layout && checkbuiltin(gp_rumble)) gp_rumble(pad_dev, r * 6553, r * 6553, 250);
};

// P2715: at 0 a stick cannot brake in the air at all, so it ships whole
void() MSet_PadAirBack =
{
	local float cy, v, r;
	cy = MSet_FilterRow("Back in the air", "Left stick. Low: no stray braking", "pad_airback brake strafe surf stick down");
	if (cy < 0) return;
	v = bound(0, rint(cvar("pad_airback") * 20), 20);
	mset_ragslide = v / 20;
	r = MSet_Slider("set_padairback", "set_padairback_down", "set_padairback_up", cy, v / 20, 20, sprintf("%g%%", v * 5), MSet_RagSlide);
	r = bound(0, rint(mset_ragslide * 20) + r, 20);
	if (r != v) MSet_RagSet("pad_airback", r / 20);
};

// P2713: whether the last press came as a button or as a key: a controller's layout in Steam decides that.
void() MSet_PadLast =
{
	local float cy;
	local string k, t;
	cy = MSet_FilterRow("Last press", "What your controller sends", "test button input steam deck layout");
	if (cy < 0) return;
	if (!mset_last)
	{
		sui_text([mset_cx, cy + 8], SZ_LABEL, "Press something", COL_DIM, 1, 0);
		return;
	}
	k = keynumtostring(mset_last);
	t = KC_KeyLabel(k);
	if (Pad_Stick(k)) t = strcat((substring(k, 3, 1) == "L") ? "L stick " : "R stick ", strtolower(substring(k, 10, -1)));
	else if (Pad_Name(k)) t = strcat(t, ", a controller button");
	else if (!strncmp(k, "MOUSE", 5) || !strncmp(k, "MWHEEL", 6)) t = strcat(t, ", from a mouse");
	else t = strcat(t, ", a keyboard key");
	sui_text([mset_cx, cy + 8], SZ_LABEL, ui_fit_text(t, mset_cw, SZ_LABEL), Pad_Name(k) ? SUI_THEME_GOOD : COL_TEXT, 1, 0);
};

void() MSet_Pad =
{
	local float cy, hit, n, i, y;
	local string cv, label, hint;

	cv = (cvar_type("in_gamepad") & 8) ? "in_gamepad" : "in_xinput";        // Linux's, else Windows's
	cy = MSet_FilterRow("Controller", "Plug one in at any time", strcat("gamepad joystick ", cv));
	if (cy >= 0)
	{
		hit = MSet_Seg("set_pad", cy, "Off|On", cvar(cv) ? 1 : 0);
		if (hit >= 0)
		{
			MSet_RagSet(cv, hit);
			if (cv == "in_xinput") localcmd("in_restart\n");
		}
		label = pad_layout ? strcat(MSet_Opt("|Controller|Xbox|PlayStation|Nintendo|Controller", pad_layout), " buttons") : cvar("in_steamdesktop") ? "Hold the Deck's Menu button" : "Press a button on it";
		if (mset_cw >= 330) sui_text([mset_cx + 150, cy + 8], SZ_LABEL, ui_fit_text(label, mset_cw - 160, SZ_LABEL), pad_layout ? SUI_THEME_GOOD : COL_DIM, 1, 0);
	}
	MSet_PadLast();
	MSet_PadSpeed("joyyawsensitivity", "Turn speed", "Right stick, degrees a second", 1080);
	MSet_PadSpeed("joypitchsensitivity", "Look up / down speed", "Right stick, degrees a second", 720);
	cy = MSet_FilterRow("Invert up / down", "Stick up looks down", "joyadvaxisu_scale invert");
	hit = MSet_Seg("set_padinvert", cy, "Off|On", cvar("joyadvaxisu_scale") < 0);
	if (hit >= 0) MSet_RagSet("joyadvaxisu_scale", hit ? -1 : 1);
	MSet_RagSlider("joyexponent", "Stick curve", "Above 1, small pushes are finer", '1 3 0.1', 1, "%.1f");
	MSet_PadRumble();
	MSet_PadDead("joyyawthreshold", "joypitchthreshold", "Right stick dead zone", "Raise it if the view drifts");
	MSet_PadAirBack();
	MSet_PadDead("joysidethreshold", "joyforwardthreshold", "Left stick dead zone", "Raise it if you drift on foot");
	if (!checkbuiltin(findkeysforcommandex) || !checkbuiltin(setkeybind)) return;
	if (!mset_key_capture && cltime >= mset_key_refresh) KC_Refresh();
	for (n = 0; n < KC_N; n = n + 1)
	{
		i = KC_Order(n);
		if (i < 4) continue;            // the left stick's
		label = KC_F(i, 1);
		hint = strcat(KC_F(i, 5), "  /  ", KC_F(i, 2));
		if (!MSet_Match(label, hint, strcat("controller buttons ", KC_F(i, 0), " ", KC_F(i, 3)))) continue;
		if (mset_key_capture == i + 1 && mset_key_pad) hint = "Press a button or key. Esc cancels";
		else if (mset_key_result == i && cltime < mset_key_until) hint = mset_key_status;
		y = MSet_Row(label, hint);
		if (y >= 0) MSet_KeySlots(i, y, TRUE);
	}
};
