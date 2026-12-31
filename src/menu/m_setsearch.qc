// A query filters the actual controls, not a separate list of links. Closing it
// returns to the same category.
string mset_query, mset_terms[16];
float mset_cursor, mset_searching, mset_group, mset_heading, mset_open;
void() MSet_KeysCancel;

void() MSet_Blur =
{
	if (sui_text_has_focus("set_search") || !strcmp(sui_field_focused(), "set_search") || sui_is_last_clicked("set_search"))
	{
		if (sui_is_last_clicked("set_search")) sui_reset_actions();
		sui_text_unfocus();
		sui_clear_input();
	}
};

void() MSet_Changed =
{
	MSet_KeysCancel();
	mset_scroll = '0 0 0';
	mset_contenth = 0;
};

void() MSet_Clear =
{
	MSet_Blur();
	mset_query = "";
	mset_cursor = mset_searching = 0;
	MSet_Changed();
};

// The focused field owns text and editing keys. Don't let SUI interpret Enter
// as a click, or give a hovered slider the same arrow that moved the caret.
float(float evtype, float scan, float ch) MSet_SearchKey =
{
	if (evtype == IE_KEYDOWN && scan == K_ESCAPE && (mset_query != "" || sui_text_has_focus("set_search")))
	{
		MSet_Clear();
		return TRUE;
	}
	if (!sui_text_has_focus("set_search") || scan >= K_MOUSE1) return FALSE;
	_sui_mods_track(evtype, scan);
	if (evtype == IE_KEYDOWN)
	{
		if (scan == K_ENTER || scan == K_KP_ENTER || scan == K_TAB) MSet_Blur();
		else _sui_add_input(ch, scan);
	}
	return TRUE;
};

// One word can match the category and another the control or its cvar.
float(string label, string hint, string aliases) MSet_Match =
{
	local string text;
	local float i;
	if (!mset_searching) return TRUE;
	text = strcat(MSet_Name(mset_group), " ", label, " ", aliases, " ", hint);
	if (MSet_Pages(mset_group) != "") text = strcat(text, " ", MSet_Opt(MSet_Pages(mset_group), mset_pagedraw));
	text = strtolower(text);
	if (mset_group == MSET_GFX) text = strcat(text, " gfx video");
	if (mset_group == MSET_GENERAL)
	{
		if (aliases == "mouse speed" || strstrofs(aliases, "yawspeed") >= 0) text = strcat(text, " controls keyboard");
	}
	if (aliases == "cl_maxfps") text = strcat(text, " fps_max performance");
	if (strstrofs(aliases, "vid_vsync") >= 0) text = strcat(text, " performance");
	if (mset_group == MSET_PAD) text = strcat(text, " gamepad joystick pad steam deck binds");
	if (mset_group == MSET_KEYS) text = strcat(text, " binds keybinds keyboard controls");
	if (mset_group == MSET_AUDIO) text = strcat(text, " sound");
	for (i = 0; i < mset_searching; i = i + 1)
		if (strstrofs(text, mset_terms[i]) < 0) return FALSE;
	return TRUE;
};

void(float width) MSet_Search =
{
	local string prev, q;
	local float i, n, x;
	prev = mset_query;
	x = (width < 510) ? 16 : max(192, width - 418);
	ui_field_sel("set_search", [x, 8], [width - x - 56, 30], mset_query, mset_cursor, "Search settings...  (Tab)", "");
	// Scroll views and sliders re-read SUI's buffer after the field. Keep wheels only.
	if (sui_text_has_focus("set_search"))
	{
		n = 0;
		for (i = 0; i < _input_length; i = i + 1)
		if (_input_buffer[i].scan == K_MWHEELUP || _input_buffer[i].scan == K_MWHEELDOWN)
		{
			_input_buffer[n] = _input_buffer[i];
			n = n + 1;
		}
		_input_length = n;
	}
	if (strlen(mset_query) > 96)
	{
		mset_query = substring(mset_query, 0, UI_CharBytes(mset_query, 96));
		mset_cursor = min(mset_cursor, strlen(mset_query));
	}
	if (mset_query != "")
	if (MT_Button("set_clear", [width - 48, 8], [32, 30], "X")) MSet_Clear();
	if (strcmp(prev, mset_query)) MSet_Changed();
	// The segment controls tokenize too, so copy the terms before drawing any rows.
	mset_searching = 0;
	q = strtrim(strtolower(mset_query));
	if (q != "")
	{
		n = tokenizebyseparator(q, " ");
		for (i = 0; i < n && mset_searching < 16; i = i + 1)
		{
			if (argv(i) == "") continue;
			mset_terms[mset_searching] = argv(i);
			mset_searching = mset_searching + 1;
		}
	}
	if (width >= 510)
		sui_text('16 12 0', SZ_HEAD, mset_searching ? "Results" : MSet_Name(mset_sec), COL_ACCENT, 1, 0);
	sui_text('16 46 0', SZ_LABEL, ui_fit_text(mset_searching ? "All settings   /   Esc clears the search" : MSet_Blurb(mset_sec), width - 32, SZ_LABEL), COL_DIM, 1, 0);
};
