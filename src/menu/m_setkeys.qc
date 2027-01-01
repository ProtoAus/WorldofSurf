// Included by m_settings.qc after the row and search helpers.
#include "../shared/sh_keycfg.qc"
#include "../shared/sh_bindlist.qc"

float mset_key_refresh, mset_key_arm, mset_key_until;
float mset_key_capture, mset_key_slot, mset_key_eat; // the Controller page's: action index + 1, slot, captured scan
float mset_key_result;
float mset_key_all;             // P2713: that page lists keys too, once one was bound there
float mset_last;                // P2713: the last press in Settings, for the Controller page
float mset_key_page[KC_N];
string mset_key_status;

void(string s) KC_Say =
{
	mset_key_status = KC_Rezone(mset_key_status, s);
	mset_key_until = cltime + KC_STATUS_T;
};

void() KC_Refresh =
{
	local float i, j;
	local string all, keys, k;

	for (i = 0; i < KC_N; i = i + 1)
	{
		all = KC_Find(i);
		if (!strcmp(all, kc_keys[i])) continue;
		// A modifier-only combo isn't a writable slot or a spare console key.
		keys = "";
		kc_cnt[i] = 0;
		for (j = 0; j < 256; j = j + 1)
		{
			k = Gfx_Field(all, j, " ");
			if (k == "") break;
			if (!KC_KeyOk(stringtokeynum(k))) continue;
			keys = (keys == "") ? k : strcat(keys, " ", k);
			kc_cnt[i] = kc_cnt[i] + 1;
		}
		kc_keys[i] = KC_Rezone(kc_keys[i], keys);
		if (mset_key_page[i] > kc_cnt[i]) mset_key_page[i] = 0;
	}
	mset_key_refresh = cltime + 0.5;
};

void() KC_Changed =
{
	KC_Refresh();
	if (cvar("cfg_save_auto")) localcmd("cfg_save\n");     // P2713: now, not at the next map or quit: a killed game lost them
	MM_Sfx("click", 0.4);
};

void() MSet_KeysCancel =
{
	BL_Close();
	mset_key_capture = 0;
	mset_key_arm = 0;
	mset_key_until = 0;
	mset_key_refresh = 0;
};

void() MSet_Leave =
{
	if (!mset_open) return;
	mset_open = FALSE;
	mset_key_eat = 0;
	MSet_Clear();
};

string(float i, float slot) MSet_KeyId = { return sprintf("set_pad_%g_%g", i, slot); };

// The row's page that shows key `scan`.
void(float i, float scan) MSet_KeyShow =
{
	local float s, n;
	local string k;
	n = 0;
	for (s = 0; s < kc_cnt[i]; s = s + 1)
	{
		k = Gfx_Field(kc_keys[i], s, " ");
		if (!mset_key_all && !Pad_Name(k)) continue;
		if (stringtokeynum(k) == scan) mset_key_page[i] = floor(n / 3) * 3;
		n = n + 1;
	}
};

// P2695: with Steam's desktop layout the stick and the D-pad are both the arrow keys.
float(float scan) MSet_KeySteam =
{
	if (!cvar("in_steamdesktop")) return FALSE;
	return (scan == K_UPARROW || scan == K_DOWNARROW || scan == K_LEFTARROW || scan == K_RIGHTARROW);
};

// P3072: the key list's share. What it waits for comes ahead of the search field, the rest after it.
float(float evtype, float scan, float ch) MSet_ListInput =
{
	local float waiting;
	if (!bl_open) return FALSE;
	waiting = (bl_mode == BL_CAPTURE);
	if (!BL_Event(evtype, scan, ch)) return FALSE;
	if (waiting && !bl_mode && MSet_KeySteam(scan)) BL_Note(sprintf("Bound. The stick sends %s too.", KC_KeyLabel(keynumtostring(scan))));
	return TRUE;
};

float(float evtype, float scan, float ch) MSet_Input =
{
	local float i, slot, old, clearing, pad;

	if (evtype != IE_KEYDOWN && evtype != IE_KEYUP) return FALSE;
	if (evtype == IE_KEYDOWN && KC_KeyOk(scan)) mset_last = scan;
	if (mset_key_eat && scan == mset_key_eat)
	{
		if (evtype == IE_KEYUP) mset_key_eat = 0;
		return TRUE;
	}
	if (bl_mode || bl_eat)
	if (MSet_ListInput(evtype, scan, ch)) return TRUE;
	clearing = !mset_key_capture;
	if (clearing)
	if (MSet_SearchKey(evtype, scan, ch)) return TRUE;
	if (!bl_mode)
	if (MSet_ListInput(evtype, scan, ch)) return TRUE;
	if (evtype != IE_KEYDOWN || !KC_KeyOk(scan)) return FALSE;
	pad = Pad_Key(scan);
	if (clearing && !sui_text_focus())
	if (scan == K_GP_LSHOULDER || scan == K_GP_RSHOULDER)
	{
		MSet_Step((scan == K_GP_LSHOULDER) ? -1 : 1);
		mset_padfocus = TRUE;
		return TRUE;
	}
	if (!clearing && pad)
	if (Pad_Stick(keynumtostring(scan))) return TRUE;
	// Scroll can move a different key under a stationary mouse between events.
	if (scan == K_MOUSE1 || scan == K_MOUSE2) _sui_rehover();
	if (!clearing)
	{
		i = mset_key_capture - 1;
		slot = mset_key_slot;
		mset_key_capture = 0;
		mset_key_eat = scan;
		if (scan == K_ESCAPE) return TRUE;
		if (scan == K_MOUSE1 && !sui_is_hovered(MSet_KeyId(i, slot))) return TRUE;
	}
	else
	{
		if ((scan != K_MOUSE2 && scan != K_GP_X) || !_hover_action_count) return FALSE;
		if (strncmp(_hover_actions[0], "set_pad_", 8)) return FALSE;
		i = stof(Gfx_Field(_hover_actions[0], 2, "_"));
		slot = stof(Gfx_Field(_hover_actions[0], 3, "_"));
		if (i < 0 || i >= KC_N) return FALSE;
		if (slot < 0 || slot >= kc_cnt[i]) return FALSE;
		MSet_Blur();
		mset_key_arm = 0;
		mset_key_eat = scan;
	}
	mset_key_result = i;
	// Recheck the last console bind, but never replace a different key than the one drawn.
	old = stringtokeynum(Gfx_Field(kc_keys[i], slot, " "));
	KC_Refresh();
	if (old != stringtokeynum(Gfx_Field(kc_keys[i], slot, " ")))
		KC_Say("Bindings changed. Pick a key again.");
	else if (clearing)
		KC_Clear(i, slot);
	else
	{	// P2713: Steam's layout decides whether a controller sends buttons or keys, so the page takes both.
		// A key is added: the slot's button stays.
		if (!pad)
		{
			mset_key_all = TRUE;
			slot = kc_cnt[i];
		}
		KC_Assign(i, slot, scan);
		MSet_KeyShow(i, scan);
		if (MSet_KeySteam(scan)) KC_Say(sprintf("Bound. The stick sends %s too", KC_KeyLabel(keynumtostring(scan))));
	}
	return TRUE;
};

// Row i's controller buttons, its keys too (mset_key_all), and a + to add one. A slot is the button's place among all
// the action's keys.
void(float i, float y) MSet_KeySlots =
{
	local float s, n, count, first, w, x, waiting, kept, next;
	local string id, k, text;

	count = 0;
	for (s = 0; s < kc_cnt[i]; s = s + 1)
		if (mset_key_all || Pad_Name(Gfx_Field(kc_keys[i], s, " "))) count = count + 1;
	first = (mset_key_page[i] <= count) ? mset_key_page[i] : 0;
	x = mset_cx;
	w = min(130, floor((mset_cw - 12 - ((count >= 3) ? 48 : 0)) / 3));
	n = -1;
	for (s = 0; s <= kc_cnt[i]; s = s + 1)
	{
		k = Gfx_Field(kc_keys[i], s, " ");
		if (k != "" && !mset_key_all && !Pad_Name(k)) continue;
		n = n + 1;
		if (n < first || n >= first + 3) continue;
		id = MSet_KeyId(i, s);
		waiting = (mset_key_capture == i + 1 && mset_key_slot == s);
		kept = FALSE;
		if (k != "") kept = KC_IsKept(stringtokeynum(k));
		text = waiting ? "Press button" : ((k == "") ? "+" : KC_KeyLabel(k));
		if (UK_ButtonEx(id, [x, y], [w, MSET_CH], text, 14, UK_PLAIN, !kept, waiting))
		{
			MSet_Blur();
			mset_key_arm = 0;
			mset_key_until = 0;
			mset_key_capture = i + 1;
			mset_key_slot = s;
		}
		if (!kept && sui_is_hovered(id))
			sui_tooltip_for(id, waiting ? "Esc cancels. Click here again for Mouse 1." : "A to change. X or right-click to clear.", 2);
		x = x + w + 6;
	}
	if (count >= 3)
	{
		next = (first + 3 <= count) ? first + 3 : 0;
		if (MT_Button(sprintf("set_more1_%g", i), [x, y], [42, MSET_CH], next ? ">" : "<"))
			mset_key_page[i] = next;
	}
};

float() MSet_KeysCan = { return (checkbuiltin(findkeysforcommandex) && checkbuiltin(setkeybind)); };

// P3072: the page is the key list. It scrolls by whole lines and has its own sliders, so it is not in MSet_Pane's scroll view.
void(vector pos, vector size) MSet_KeyList =
{
	if (!MSet_KeysCan())
	{
		sui_text(pos + [4, 12], SZ_LABEL, "Key editing needs a newer engine.", COL_DIM, 1, 0);
		return;
	}
	if (!bl_open) BL_Open(TRUE);
	bl_ask = TRUE;
	BL_Draw(pos, size, 2);
	if (mset_padfocus && bl_element >= 0 && bl_element < _action_elements_index)
	{
		deactivate_mouse_cursor();
		_sui_mouse_move(_action_elements[bl_element].pos + _action_elements[bl_element].size * 0.5, FALSE);
		mset_padfocus = FALSE;
	}
};

// The search results' key rows: the list's slots, and a key another action has is taken without asking.
void() MSet_Keys =
{
	local float n, i, c, y, w, armed;
	local string label, hint, aliases;

	if (!MSet_KeysCan()) return;
	if (!bl_open) BL_Open(TRUE);
	bl_ask = FALSE;
	bl_tuning = 0;
	bl_focus = -1;
	BL_Tick();
	label = "Restore default keys";
	hint = "Resets all actions, even hidden ones";
	if (MSet_Match(label, hint, "reset keyboard bindings"))
	{
		armed = (cltime < mset_key_arm);
		if (mset_key_result == -1 && cltime < mset_key_until) hint = mset_key_status;
		y = MSet_Row(label, hint);
		if (y >= 0)
		if (MT_Button("set_keys_reset", [mset_cx, y], [min(190, mset_cw), MSET_CH],
		              armed ? "Confirm reset" : "Restore defaults", armed ? UK_DANGER : UK_PLAIN))
		{
			MSet_Blur();
			if (armed)
			{
				mset_key_arm = 0;
				mset_key_result = -1;
				BL_Defaults();
			}
			else mset_key_arm = cltime + 3;
		}
	}
	for (n = 0; n < bl_n; n = n + 1)
	{
		i = bl_rows[n];
		if (i < 0) continue;
		label = KC_F(i, 1);
		hint = strcat(KC_F(i, 5), "  /  ", KC_F(i, 2));
		aliases = sprintf("keyboard bindings %s %s %s %s %s %s", KC_F(i, 0), KC_F(i, 2), KC_F(i, 3), KC_F(i, 4), KC_F(i, 6), kc_keys[i]);
		if (i == 5 || i == 40) aliases = strcat(aliases, " crouch");
		if (!MSet_Match(label, hint, aliases)) continue;
		if (bl_row == n && bl_mode == BL_CAPTURE && bl_note == "") hint = "Press a key or button. Esc cancels";
		else if (bl_row == n && bl_note != "" && cltime - bl_noteat < KC_STATUS_T) hint = bl_note;
		y = MSet_Row(label, hint);
		if (y < 0) continue;
		w = min(130, floor((mset_cw - 12) / 3));
		sui_action_element([mset_cx, y], [w * 3 + 12, MSET_CH], "bl_list", sui_noop, TRUE);
		for (c = 0; c < 3; c = c + 1)
			BL_Slot(i, c, [mset_cx + c * (w + 6), y], [w, MSET_CH], 1);
	}
};
