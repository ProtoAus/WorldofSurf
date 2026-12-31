// P2414: the course summary and the controls above the menu board.
string(int ms, int target) Mlb_Gap =
{
	if (ms <= 0i || target <= 0i) return "--";
	if (ms == target) return "0.000";
	if (ms > target) return Mlb_Delta(ms - target);
	return strcat("-", substring(Mlb_Delta(target - ms), 1, -1));
};

int() Mlb_Reference =
{
	if (mlb_compare == 2) return mlb_pickms;
	if (mlb_compare == 1) return mlb_pbms;
	return mlb_refms;
};

string() Mlb_To =
{
	if (mlb_compare == 2) return sprintf("To #%g", mlb_pickrank);
	if (mlb_compare == 1) return "To PB";
	return "To #1";
};

void(vector p, float w, string label, string value, vector col) Mlb_Fact =
{
	UK_Text(p, uk_ts, UK_Fit(label, w, uk_ts), SUI_THEME_DIM, 1);
	UK_Text(p + [0, uk_ts + 2], uk_t, UK_Fit(value, w, uk_t), col, 1);
};

void(float y, float w) Mlb_Facts =
{
	local float x, step;
	local string label, value;
	step = floor((w - uk_pad * 2) * 0.25);
	x = uk_pad;
	label = strcmp(mlb_leader, "") ? strcat("#1   ", mlb_leader) : "Leader";
	Mlb_Fact([x, y], step - uk_gap, label, Mlb_MsString(mlb_refms), SUI_THEME_WARN);
	x += step;
	label = mlb_pbrank > 0 ? sprintf("Your PB   #%g", mlb_pbrank) : "Your PB";
	value = Mlb_MsString(mlb_pbms);
	if (!strcmp(mlb_viewer, "")) value = "Guest";
	else if (mlb_summary && mlb_pbms <= 0i) value = "No time";
	Mlb_Fact([x, y], step - uk_gap, label, value, SUI_THEME_GOOD);
	x += step;
	Mlb_Fact([x, y], step - uk_gap, "PB to #1", Mlb_Gap(mlb_pbms, mlb_refms), SUI_THEME_TEXT);
	x += step;
	label = "Next rank";
	value = "--";
	if (mlb_pbrank == 1) value = "Leading";
	if (mlb_pbrank > 1 && mlb_aheadms > 0i && mlb_pbms >= mlb_aheadms)
	{
		label = sprintf("To pass #%g", mlb_pbrank - 1);
		value = strcat("-", substring(Mlb_Delta(mlb_pbms - mlb_aheadms + 1i), 1, -1));
	}
	Mlb_Fact([x, y], step, label, value, SUI_THEME_ACCENT);
};

// Only mutual relationships in this menu's live snapshot. The list never
// goes on the wire. Build the index once per snapshot or change of window.
float *mlb_friendrows;
float mlb_friendn, mlb_friendoff, mlb_friendcount;
vector mlb_fscroll;
void() Mlb_FriendRows =
{
	local hashtable friends;
	local float i, mutual;
	if (!MF_Online() || !MF_Fresh())
	{
		mlb_friendseen = mlb_friendn = 0;
		return;
	}
	if (mlb_friendseen == mf_seen && mlb_friendoff == mlb_offset && mlb_friendcount == mlb_n) return;
	mlb_friendseen = mf_seen; mlb_friendoff = mlb_offset; mlb_friendcount = mlb_n;
	if (!mlb_friendrows) mlb_friendrows = memalloc(sizeof(float) * MLB_MAXROW);
	friends = hash_createtab(256, EV_FLOAT);
	for (i = 0; i < mf_count; i += 1)
		if (tokenize(bufstr_get(mf_rows, i)) >= 6)
		if (stof(argv(1)) == 3 && MF_WhoSafe(argv(0)))
			hash_add(friends, argv(0), 1, HASH_REPLACE | EV_FLOAT);
	mlb_friendn = 0;
	for (i = 0; i < mlb_n; i += 1)
	{
		mutual = hash_get(friends, substring(bufstr_get(mlb_bhand, i), 0, FS_WHO_IDLEN), 0, EV_FLOAT);
		if (mutual)
		{
			mlb_friendrows[mlb_friendn] = i;
			mlb_friendn += 1;
		}
	}
	hash_destroytab(friends);
};

// A filtered list may have no visible rows. Always offer both directions
// explicitly rather than fetching an unbounded sequence of empty windows.
void(float y, float w) Mlb_FriendPages =
{
	local float x, bw;
	local string s;
	bw = uk_ts * 6;
	x = w - uk_pad - bw;
	if (UK_ChipEx("mlb_next", [x, y], [bw, uk_chiph], mlb_mfail ? "Retry" : "Next", uk_ts,
	              FALSE, UK_PLAIN, (mlb_more || mlb_mfail) && !mlb_mreq && !mlb_ureq, -1))
	{
		if (mlb_mfail) Mlb_Retry(); else Mlb_More();
	}
	x -= bw + uk_gap;
	if (UK_ChipEx("mlb_prev", [x, y], [bw, uk_chiph], mlb_ufail ? "Retry" : "Previous", uk_ts,
	              FALSE, UK_PLAIN, mlb_offset && !mlb_ureq && !mlb_mreq, -1))
	{
		mlb_ufail = FALSE;
		Mlb_Earlier();
	}
	s = sprintf("Friends: %g in loaded rows %g-%g", mlb_friendn, mlb_offset + 1, mlb_offset + mlb_n);
	if (!mlb_friendseen) s = "Friends list unavailable. Check Friends in your profile.";
	else if (mlb_mfail || mlb_ufail) s = "Could not load this range. Retry.";
	else if (mlb_mreq || mlb_ureq) s = strcat(s, "   Loading...");
	UK_Text([uk_pad, y + (uk_chiph - uk_ts) * 0.5], uk_ts, UK_Fit(s, x - uk_pad * 2, uk_ts), SUI_THEME_DIM, 1);
};

float(float y, float w) Mlb_Tools =
{
	local float x, gap, bw, fieldw, compact, top, around;
	local string query;
	gap = uk_gap;
	x = uk_pad;
	compact = w < 620;
	// Derive the active view from the actual viewport, not the last button pressed.
	top = -1; around = FALSE;
	if (!mlb_friends && mlb_state == MLBS_OK && mlb_query == "" && mlb_n)
	{
		top = mlb_offset + floor(mlb_scroll_y / MLB_ROW_H);
		around = (mlb_focus >= 0 && mlb_pbrank > 0 && mlb_offset + mlb_focus + 1 == mlb_pbrank
		          && mlb_pbrank > top && mlb_pbrank <= top + 6);
	}
	bw = compact ? 36 : 50;
	if (UK_Seg("mlb_first", [x, y], [bw, uk_ctlh], "Top", uk_ts, !top && !around)) Mlb_Range(0);
	x += bw + gap;
	bw = compact ? 72 : 96;
	if (UK_Seg("mlb_jumpme", [x, y], [bw, uk_ctlh], "Around me", uk_ts, around)) Mlb_JumpToMe();
	x += bw + gap;
	bw = compact ? 56 : 78;
	if (UK_Seg("mlb_friends", [x, y], [bw, uk_ctlh], "Friends", uk_ts, mlb_friends))
	{
		mlb_friends = !mlb_friends;
		mlb_friendseen = 0;
		mlb_fscroll = '0 0 0';
	}
	sui_tooltip_for("mlb_friends", "Show mutual friends in loaded rows only", 2);
	x += bw + gap;
	bw = compact ? 68 : 92;
	fieldw = w - uk_pad - x - bw - 36 - uk_ctlh - gap * 3;
	if (fieldw < 84)
	{
		x = uk_pad;
		y += uk_ctlh + gap;
		fieldw = w - uk_pad - x - bw - 36 - uk_ctlh - gap * 3;
	}
	sui_text_utf8 = TRUE;
	ui_field("mlb_find", [x, y], [fieldw, uk_ctlh], mlb_find, mlb_findcaret, compact ? "Find here" : "Find on this board");
	sui_text_utf8 = FALSE;
	x += fieldw + gap;
	if (UK_Chip("mlb_clear", [x, y], [uk_ctlh, uk_ctlh], "x", uk_ts, FALSE))
	{
		mlb_find = ""; mlb_findcaret = mlb_findat = 0;
	}
	query = strtrim(strdecolorize(substring(mlb_find, 0, UI_CharBytes(mlb_find, 64))));
	if (strcmp(query, mlb_query))
	{
		Mlb_ResetRange();
		strunzone(mlb_query); mlb_query = strzone(query);
		mlb_findat = cltime + 0.35;
		if (!strcmp(query, "")) mlb_findat = cltime;
	}
	if (mlb_findat && cltime >= mlb_findat)
	{
		mlb_findat = 0;
		Mlb_Fetch(FALSE);
	}
	x += uk_ctlh + gap;
	ui_field("mlb_rank", [x, y], [bw, uk_ctlh], mlb_rank, mlb_rankcaret, compact ? "Rank" : "Go to rank");
	x += bw + gap;
	if (UK_Chip("mlb_go", [x, y], [36, uk_ctlh], "Go", uk_ts, FALSE)) Mlb_Go();
	y += uk_ctlh + gap;
	Mlb_Facts(y, w);
	y += uk_ts + uk_t + gap + 2;
	if (mlb_friends && mlb_state == MLBS_OK && mlb_n > 0)
	{
		Mlb_FriendRows();
		Mlb_FriendPages(y, w);
		y += uk_chiph + gap;
	}
	return y;
};
