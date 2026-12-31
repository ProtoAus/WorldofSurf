/*
  m_unlock.qc -- P2287: the "new item unlocked" card in the main menu (sh_unlock.qc draws it).
  Owned items: the signed presence heartbeat's reply `granted` (m_friends.qc MF_PresenceReply; servers before
  P2287 send none) and the player's own profile read (cl_profile.qc, when pf_handle is MH_Me's). The menu has
  no equip path (inventory_equip needs a lobby session), so the card offers Accept only.
*/
float unl_mpv;                  // `ui_unlock_test <id>`: a preview waiting to show
float unl_mready;               // cltime the queue may show
float unl_mkeys;                // Enter/Esc/pad presses taken: their releases must not reach sui (a click elsewhere)

void() Unl_MenuInit =
{
	Unl_SeenInit();
	registercommand("ui_unlock_test");
};

// The ok reply to op=presence. `granted`: item ids this account was just given.
void(int root) Unl_PresenceReply =
{
	local int g;
	local float i, n;
	g = json_find_object_child(root, "granted");
	if (!g)
		return;
	n = json_get_length(g);         // MENU min's varargs do not promote integers
	for (i = 0; i < min(ITEM_LAST, n); i = i + 1)
		if (Unl_Owned(json_get_float(json_get_child_at_index(g, i))))
			unl_mready = max(unl_mready, cltime + 0.5);
};

void() Unl_MenuWatch =
{
	local float id;
	if (pf_state != PFS_OK || !pf_inventory_known || MH_Me() == "" || strcmp(pf_handle, MH_Me()))
		return;
	if (pf_inventory_x) Unl_Owned(1);
	if (pf_inventory_y) Unl_Owned(2);
	if (pf_ownsanta) Unl_Owned(3);
	for (id = CAN_RED; id <= ITEM_LAST; id += 1)
		if (pf_rewards & Unl_Bit(id)) Unl_Owned(id);
};

// Not over a gate, a typed line or another modal; those come first and it waits.
float() Unl_MenuCan =
{
	if (LS_Active() || mgal_on || ms_consent < FS_TERMS_VERSION || MStats_InvOpen() || Mlb_IsOpen())
		return FALSE;
	if (menu_screen == SCREEN_TERMS || menu_screen == SCREEN_STEAM || menu_screen == SCREEN_NAME
	    || menu_screen == SCREEN_JOURNAL || menu_screen == SCREEN_MAPUPLOAD || menu_screen == SCREEN_VIDREC)
		return FALSE;
	return !(sui_text_has_focus("mc_text") || sui_text_has_focus("mt_chat_text"));
};

float(float scanx) Unl_MenuKeyBit =
{
	if (scanx == K_ENTER) return 1;
	if (scanx == K_KP_ENTER) return 2;
	if (scanx == K_ESCAPE) return 4;
	if (scanx == K_GP_A) return 8;
	if (scanx == K_GP_B) return 16;
	return 0;
};

// First in Menu_InputEvent. Keys are the card's while it is up (the console key excepted); the mouse goes on to
// sui, whose hit list holds only the card's buttons (Unl_MenuDraw).
float(float evtype, float scanx) Unl_MenuInput =
{
	local float b;
	if (evtype != IE_KEYDOWN && evtype != IE_KEYUP)
		return FALSE;
	b = Unl_MenuKeyBit(scanx);
	if (b)
	if (unl_mkeys & b)
	{
		if (evtype == IE_KEYUP)
			unl_mkeys = unl_mkeys - b;
		return TRUE;
	}
	if (!unl_cur || scanx == K_MOUSE1 || scanx == K_MOUSE2 || getkeybind(scanx) == "toggleconsole")
		return FALSE;
	if (b && evtype == IE_KEYDOWN)
	{
		unl_mkeys = unl_mkeys | b;
		Unl_Done();                 // Enter accepts; Esc closes, the same answer (it was news)
		unl_mready = cltime + 0.6;
	}
	return TRUE;
};

// Last before sui_menu_nav in m_draw, in the root frame.
void(vector scr) Unl_MenuDraw =
{
	local float got, id;
	Unl_MenuWatch();
	if (!unl_cur)
	{
		if (!Unl_MenuCan())
		{
			unl_mready = max(unl_mready, cltime + 0.5);
			return;
		}
		if (cltime < unl_mready)
			return;
		id = (unl_mpv ? unl_mpv : Unl_Next());
		if (!id)
			return;
		Unl_Show(id, unl_mpv != 0);
		unl_mpv = 0;
		sui_text_unfocus();
	}
	else if (!Unl_MenuCan())
	{
		id = Unl_Yield();
		if (id) unl_mpv = id;
		return;
	}
	if (!Unl_Gather())          // shown in game meanwhile (one cvar)
	{
		sui_set_default_kb_focus("");
		return;
	}
	_action_elements_index = 0;     // the screen under it takes no clicks (MStats_InvDraw's way)
	if (unl_group != "")
		got = Unl_GroupCard(scr, min(16, floor(scr_y / 30)), (pf_inventory_known ? pf_inventory_z : 2), 0, 0,
		                    "Equip them from Inventory in any lobby.");
	else
	got = Unl_Card(scr, min(16, floor(scr_y / 30)), unl_cur, (pf_inventory_known ? pf_inventory_z : 2), FALSE,
	               Unl_Prop(unl_cur) ? "Draw it from Inventory in a lobby." : "Equip it from Inventory in any lobby.", Unl_More());
	if (got)
	{
		Unl_Done();
		unl_mready = cltime + 0.6;
	}
};

// `ui_unlock_test <id>|grant <id>|reset|status` (sh_unlock.qc Unl_TestCommand); `reply {json}` hands the rest of
// the line to Unl_PresenceReply as if the presence heartbeat had answered it.
float(string cmd) Unl_MenuConsole =
{
	local float id, at;
	local int root;
	if (argv(0) != "ui_unlock_test")
		return FALSE;
	if (argv(1) == "reply")
	{
		at = strstrofs(cmd, "{", 0);
		root = 0i;
		if (at >= 0)
			root = json_parse(substring(cmd, at, -1));
		print(sprintf("ui_unlock_test: reply parsed %g\n", (float)(root != 0i)));
		if (root)
		{
			Unl_PresenceReply(root);
			json_free(root);
		}
		print(sprintf("ui_unlock_test: pending \"%s\"\n", unl_pend));
		return TRUE;
	}
	id = Unl_TestCommand("ui_unlock_test");
	if (id)
		unl_mpv = id;
	if (argv(1) == "status" || argv(1) == "")
		print(sprintf("ui_unlock_test: menu %g can %g ready in %.1f\n", menu_active, Unl_MenuCan(),
		              max(0, unl_mready - cltime)));
	return TRUE;
};
