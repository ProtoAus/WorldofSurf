// Included by m_settings.qc after the row and search helpers.
#include "../shared/sh_keycfg.qc"

float mset_key_refresh, mset_key_arm, mset_key_until;
float mset_key_capture, mset_key_slot, mset_key_eat; // action index + 1, slot, captured scan
float mset_key_result;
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
	MM_Sfx("click", 0.4);
};

void() MSet_KeysCancel =
{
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

string(float i, float slot) MSet_KeyId = { return sprintf("set_key_%g_%g", i, slot); };

float(float evtype, float scan, float ch) MSet_Input =
{
	local float i, slot, old, clearing;

	if (evtype != IE_KEYDOWN && evtype != IE_KEYUP) return FALSE;
	if (mset_key_eat && scan == mset_key_eat)
	{
		if (evtype == IE_KEYUP) mset_key_eat = 0;
		return TRUE;
	}
	clearing = !mset_key_capture;
	if (clearing)
	if (MSet_SearchKey(evtype, scan, ch)) return TRUE;
	if (evtype != IE_KEYDOWN || !KC_KeyOk(scan)) return FALSE;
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
		if (scan != K_MOUSE2 || !_hover_action_count) return FALSE;
		if (strncmp(_hover_actions[0], "set_key_", 8)) return FALSE;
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
		KC_Assign(i, slot, scan);
	return TRUE;
};

void(float i, float y) MSet_KeySlots =
{
	local float s, first, w, x, waiting, kept, next;
	local string id, k, text;

	first = mset_key_page[i];
	x = mset_cx;
	w = min(130, floor((mset_cw - 12 - ((kc_cnt[i] >= 3) ? 48 : 0)) / 3));
	for (s = first; s < first + 3 && s <= kc_cnt[i]; s = s + 1)
	{
		id = MSet_KeyId(i, s);
		k = Gfx_Field(kc_keys[i], s, " ");
		waiting = (mset_key_capture == i + 1 && mset_key_slot == s);
		kept = FALSE;
		if (k != "") kept = KC_IsKept(stringtokeynum(k));
		text = waiting ? "Press key" : ((k == "") ? "+" : KC_KeyLabel(k));
		if (UK_ButtonEx(id, [x, y], [w, MSET_CH], text, 14, UK_PLAIN, !kept, waiting))
		{
			MSet_Blur();
			mset_key_arm = 0;
			mset_key_until = 0;
			mset_key_capture = i + 1;
			mset_key_slot = s;
		}
		if (!kept && sui_is_hovered(id))
		{
			sui_tooltip_for(id, waiting ? "Esc cancels. Click here again for Mouse 1." : "Click to bind. Right-click to clear.", 2);
		}
		x = x + w + 6;
	}
	if (kc_cnt[i] >= 3)
	{
		next = (first + 3 <= kc_cnt[i]) ? first + 3 : 0;
		if (MT_Button(sprintf("set_more_%g", i), [x, y], [42, MSET_CH], next ? ">" : "<"))
			mset_key_page[i] = next;
	}
};

void() MSet_Keys =
{
	local float n, i, y, armed;
	local string label, hint, aliases;

	if (!checkbuiltin(findkeysforcommandex) || !checkbuiltin(setkeybind))
	{
		MSet_Note("Key editing needs a newer engine.", COL_DIM);
		return;
	}
	if (!mset_key_capture && cltime >= mset_key_refresh) KC_Refresh();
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
				KC_Reset();
			}
			else mset_key_arm = cltime + 3;
		}
	}
	for (n = 0; n < KC_N; n = n + 1)
	{
		i = KC_Order(n);
		label = KC_F(i, 1);
		hint = strcat(KC_F(i, 5), "  /  ", KC_F(i, 2));
		aliases = sprintf("keyboard bindings %s %s %s %s %s %s", KC_F(i, 0), KC_F(i, 2), KC_F(i, 3), KC_F(i, 4), KC_F(i, 6), kc_keys[i]);
		if (i == 5 || i == 40) aliases = strcat(aliases, " crouch");
		if (!MSet_Match(label, hint, aliases)) continue;
		if (mset_key_capture == i + 1) hint = "Press a key or Esc to cancel";
		else if (mset_key_result == i && cltime < mset_key_until) hint = mset_key_status;
		y = MSet_Row(label, hint);
		if (y >= 0) MSet_KeySlots(i, y);
	}
};
