/*
  cl_unlock.qc -- P2287: the "new item unlocked" card in game (sh_unlock.qc draws it).
  Owned items come only from the private inventory the lobby relays (cl_inventory.qc Inv_Valid, inv_own*).
  The card waits while a timed run is on (TS_RUNNING, not spectating) or another panel has the mouse, and steps
  aside, still queued, if either starts while it is up. Item actions match the inventory grid.
*/
#define UIC_UNLOCK 131072       // cl_hud.qc's cursor register: the next free bit after UIC_TOURNAMENT

float unl_open;                 // up, holding the mouse
float unl_ready;                // cltime the queue may show
float unl_pv;                   // `hud_unlock_test <id>`: a preview waiting to show
float unl_keys;                 // Enter/Esc/pad presses taken: their repeats and releases are ours (as GameMode's digits)
float unl_want;                 // P3000: a tile clicked on the group card, waiting for Inv_UseItem's second between equips
float unl_pvwear;               // `hud_unlock_test <id> wear`: the preview shows Wear it (which then sends nothing)

void() Unl_Init =
{
	Unl_SeenInit();
	registercommand("hud_unlock_test");
};

float() Unl_Running =
{
	return (getstatf(STAT_FS_TIMERSTATE) == TS_RUNNING && !Spec_Active());
};

float() Unl_OthersHeld =
{
	local float held;
	held = UI_CursorHeld();
	if (held & UIC_UNLOCK) held = held - UIC_UNLOCK;
	return (held || rec_sb_open || sc_held || ui_he_open || acct_ui);
};

float(float id) Unl_CanWear =
{
	if (!Inv_Valid()) return FALSE;
	if (id == 1) return (inv_own1 && !inv_eq1);
	if (id == 2) return (inv_own2 && !inv_eq2);
	if (id == 3) return (inv_own3 && !inv_eq3);
	if (Unl_Prop(id)) return ((inv_rewards & Unl_Bit(id)) && getstatf(STAT_ACTIVEWEAPON) !=
	                          (id == BASEBALL_BAT ? FS_WEAPON_BAT : (id == JOUSTING_LANCE ? FS_WEAPON_ADMINSTICK :
	                          (id == ROCKET_LAUNCHER ? FS_WEAPON_ROCKET : FS_WEAPON_STICK))));
	if (id == DUNCE_CAP) return ((inv_rewards & Unl_Bit(id)) && !inv_dunce);
	if (id == BETA_HOUSE) return ((inv_rewards & Unl_Bit(id)) && !inv_house);
	if (Unl_Can(id)) return ((inv_rewards & Unl_Bit(id)) && inv_can != id);
	return FALSE;
};

void() Unl_Close =
{
	unl_open = unl_pvwear = FALSE;
	UI_CursorRelease(UIC_UNLOCK);
	sui_reset_actions();
	sui_tooltip_reset();
};

void(float wear) Unl_Answer =
{
	if (wear && !unl_preview)
	if (Unl_CanWear(unl_cur)) Inv_UseItem(unl_cur, TRUE);
	Unl_Done();
	Unl_Close();
	unl_ready = cltime + 0.6;
};

void() Unl_Watch =
{
	local float got, id;
	if (!Inv_Valid())
		return;
	got = Unl_Owned(1);
	got = (Unl_Owned(2) || got);
	if (inv_own3) got = (Unl_Owned(3) || got);
	for (id = CAN_RED; id <= ITEM_LAST; id += 1)
		if (inv_rewards & Unl_Bit(id))
			got = (Unl_Owned(id) || got);
	if (got)
		unl_ready = max(unl_ready, cltime + 2);     // not in the frame the lobby's state lands (a spawn, a join)
};

float(float scanx) Unl_KeyBit =
{
	if (scanx == K_ENTER) return 1;
	if (scanx == K_KP_ENTER) return 2;
	if (scanx == K_ESCAPE) return 4;
	if (scanx == K_GP_A) return 8;
	if (scanx == K_GP_B) return 16;
	return 0;
};

float(float evtype, float scanx, float chary, float devid) Unl_Input =
{
	local float b;
	b = Unl_KeyBit(scanx);
	if (b)
	if (unl_keys & b)
	if (evtype == IE_KEYDOWN || evtype == IE_KEYUP)
	{
		if (evtype == IE_KEYUP)
			unl_keys = unl_keys - b;
		return TRUE;
	}
	if (!unl_open)
		return FALSE;
	if (b && evtype == IE_KEYDOWN)
	{
		unl_keys = unl_keys | b;
		Unl_Answer(FALSE);          // Enter accepts; Esc closes, which is the same answer: it was news
		return TRUE;
	}
	if (evtype == IE_MOUSEABS)
	{
		sui_input_event(evtype, scanx, chary, devid);
		return TRUE;
	}
	if (scanx == K_MOUSE1 || scanx == K_MOUSE2)
	{
		if (evtype == IE_KEYDOWN)
			_sui_mouse_move(_cursor_position, FALSE);
		sui_input_event(evtype, scanx, chary, devid);
		return TRUE;
	}
	return (scanx == K_MWHEELUP || scanx == K_MWHEELDOWN);
};

// Step aside, still queued: the HUD is not drawn this frame (menu, console, clean capture, paint cinematic).
void() Unl_Hide =
{
	local float id;
	if (!unl_open) return;
	id = Unl_Yield();
	if (id) unl_pv = id;
	Unl_Close();
	unl_ready = cltime + 1;
};

// Last in the HUD's draw list: sui gives the frame's last bracket the clicks.
void(vector scr) Unl_Draw =
{
	local float got, id, px, wear, worn;
	local string note;

	Unl_Watch();
	if (unl_want)
	if (Unl_Prop(unl_want) || cltime >= inv_wait)
	{
		if (Unl_CanWear(unl_want)) Inv_UseItem(unl_want, TRUE);
		unl_want = 0;
	}
	if (unl_open && (Unl_OthersHeld() || Unl_Running()))
	{
		print("unlock: waiting (a run or another panel)\n");
		id = Unl_Yield();
		if (id) unl_pv = id;
		Unl_Close();
		unl_ready = cltime + 1;
		return;
	}
	if (!unl_open)
	{
		if (cltime < unl_ready || Unl_OthersHeld() || Unl_Running())
			return;
		id = (unl_pv ? unl_pv : Unl_Next());
		if (!id)
			return;
		Unl_Show(id, unl_pv != 0);
		unl_pv = 0;
		unl_open = TRUE;
		sui_reset_actions();
		UI_CursorClaim(UIC_UNLOCK);
	}
	if (!Unl_Gather())          // shown by the menu meanwhile (one cvar)
	{
		sui_set_default_kb_focus("");
		Unl_Close();
		return;
	}
	px = min(bound(11, floor(8 * max(0.5, ui_cv_scale)), 24), floor(scr_y / 30));
	if (unl_group != "")
	{
		wear = worn = 0;
		for (id = 1; id <= ITEM_LAST; id += 1)
			if (Unl_Has(unl_group, id))
			{
				if (Unl_CanWear(id)) wear += Unl_WearBit(id);
				else if (Inv_Valid()) worn += Unl_WearBit(id);
			}
		sui_begin(scr_x, scr_y);
		got = Unl_GroupCard(scr, px, inv_colour, wear, worn,
		                    Inv_Valid() ? "Click an item to use it now, or find them in Inventory later." : "Equip them from Inventory in a lobby (hud_player).");
		sui_end();
		Font_Reset();
		if (got > 100) { unl_want = got - 100; print(sprintf("unlock: use %g\n", unl_want)); }
		else if (got) Unl_Answer(FALSE);
		return;
	}
	wear = (Unl_CanWear(unl_cur) || (unl_preview && unl_pvwear));
	note = "";
	if (!wear && !Unl_Prop(unl_cur))
		note = (Inv_Valid() ? "Already equipped." : "Equip from Inventory in a lobby (hud_player).");
	sui_begin(scr_x, scr_y);
	got = Unl_Card(scr, px, unl_cur, inv_colour, wear, note, Unl_More());
	sui_end();
	Font_Reset();
	if (got)
		Unl_Answer(got == 2);
};

// `hud_unlock_test <id> [wear]|grant <id>|reset|status` (sh_unlock.qc Unl_TestCommand), and for a harness:
// `mouse <x> <y>|@<id>` parks the pointer on the card, `press` / `release` the left button there, `key <scan>` a press.
float() Unl_Console =
{
	local float id;
	local vector at;
	local int ei, en;
	if (argv(0) != "hud_unlock_test")
		return FALSE;
	if (argv(1) == "mouse")
	{
		en = (int)min(MAX_ACTION_ELEMENTS, _action_elements_index);
		at = [stof(argv(2)), stof(argv(3))];
		for (ei = 0; ei < en; ei++)
		{
			if (!strcmp(_action_elements[ei].id, substring(argv(2), 1, -1)))     // `mouse @unl_accept`: its middle
				at = _action_elements[ei].pos + _action_elements[ei].size * 0.5;
		}
		activate_mouse_cursor();
		_sui_mouse_move(at, TRUE);
		print(sprintf("hud_unlock_test: mouse %g %g\n", at_x, at_y));
		return TRUE;
	}
	if (argv(1) == "press" || argv(1) == "release")
	{
		print(sprintf("hud_unlock_test: %s took %g\n", argv(1),
		              Unl_Input((argv(1) == "press") ? IE_KEYDOWN : IE_KEYUP, K_MOUSE1, 0, 0)));
		return TRUE;
	}
	if (argv(1) == "key")
	{
		id = stof(argv(2));
		print(sprintf("hud_unlock_test: key %g took %g\n", id, Unl_Input(IE_KEYDOWN, id, 0, 0)));
		Unl_Input(IE_KEYUP, id, 0, 0);
		return TRUE;
	}
	id = Unl_TestCommand("hud_unlock_test");
	if (id)
	{
		unl_pv = id;
		unl_pvwear = (argv(2) == "wear");
	}
	if (argv(1) == "status" || argv(1) == "")
		print(sprintf("hud_unlock_test: open %g running %g held %g inventory %g ready in %.1f\n", unl_open,
		              Unl_Running(), Unl_OthersHeld(), Inv_Valid(), max(0, unl_ready - cltime)));
	return TRUE;
};
