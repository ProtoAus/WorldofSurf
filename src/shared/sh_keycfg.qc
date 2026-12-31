// The action list and bind operations shared by Settings and config_menu.
// Each VM supplies its own feedback, refresh and save hooks.
void(string s) KC_Say;
void() KC_Refresh;
void() KC_Changed;

#define KC_N        51

// FTE names it; #630 in the engine table. checkbuiltin-gated in KC_SetBind.
void(float keynum, string bindcmd, optional float bindmap, optional float modifier) setkeybind = #0:setkeybind;
#define KC_STATUS_T 4           // seconds a bind's result stays on the status line

// id|label|command a rebind writes|other bindings that count as this row (;)|default.cfg's keys|group
// |label on a drawn key cap (Patch 1392)
// Patch 851: m goto_start, r reset (default.cfg); goto_spawn has no key.  The binds that
// shipped before, `say !m` and `say !r`, still count as the first two (cl_warpop.qc).
string(float i) KC_Def =
{
	if (i == 0)  return "forward|Forward|+forward||w|Movement|forward";
	if (i == 1)  return "back|Back|+back||s|Movement|back";
	if (i == 2)  return "left|Strafe left|+moveleft||a|Movement|strafe left";
	if (i == 3)  return "right|Strafe right|+moveright||d|Movement|strafe right";
	if (i == 4)  return "jump|Jump|+jump||SPACE MWHEELUP MWHEELDOWN GP_A GP_RTRIGGER|Movement|jump";
	if (i == 5)  return "duck|Duck|+duck||LCTRL GP_B GP_LTRIGGER|Movement|duck";
	if (i == 6)  return "walk|Walk|+speed||LSHIFT|Movement|walk";
	if (i == 7)  return "turnleft|Turn left|+left||q MOUSE1|Movement|turn left";
	if (i == 8)  return "turnright|Turn right|+right||e MOUSE2|Movement|turn right";
	if (i == 9)  return "hud|HUD editor|hud_edit||c|Menus|HUD edit";
	if (i == 10) return "gfx|Graphics|gfx_menu||x|Menus|gfx menu";
	if (i == 11) return "keys|Key config|config_menu||k|Menus|keys menu";
	if (i == 12) return "player|Player|player_edit|hud_player|p|Menus|player";   // Patch 806; 898 player_edit
	if (i == 13) return "entview|Entity view|ent_view|||Tools|ent view";   // Patch 809; P1400 shown among Tools
	if (i == 14) return "savemenu|Save menu|save_menu|saveloc_menu;mom_saveloc_close|z|Saves|save menu";
	if (i == 15) return "save|Save|sl_save|mom_saveloc_create|1 GP_DPAD_UP|Saves|save";
	if (i == 16) return "load|Load (hold)|+sl_hold|sl_load;+mom_saveloc_current;mom_saveloc_current|2 GP_DPAD_DOWN|Saves|load";
	if (i == 17) return "delete|Delete|sl_del|mom_saveloc_remove_current|4|Saves|delete save";
	if (i == 18) return "prev|Previous save|sl_prev|mom_saveloc_nav_prev|GP_DPAD_LEFT|Saves|prev save";
	if (i == 19) return "next|Next save|sl_next|mom_saveloc_nav_next|GP_DPAD_RIGHT|Saves|next save";
	if (i == 20) return "restart|Restart run|goto_start|say !m|m GP_Y|Run|restart";
	if (i == 21) return "reset|Reset stage|reset|say !r|r GP_X|Run|reset";     // Patch 848
	if (i == 22) return "respawn|Go to spawn|goto_spawn|||Run|spawn";     // Patch 845
	if (i == 23) return "rewind|Rewind|rewind||t BACKSPACE GP_RSHOULDER|Run|rewind";
	if (i == 24) return "noclip|Noclip|noclip||v|Run|noclip";
	if (i == 25) return "paint|Paint (hold)|paint|+paint|MOUSE3|Run|paint";     // Patch 772; 898 on MOUSE3
	if (i == 26) return "share|Share (look at a player)|share||f|Run|share";  // Patch 777
	// P1400: tools and game keys. ESCAPE is the engine's own menu key (keys.c): never written.
	if (i == 27) return "report|Report|report||F3|Tools|report";
	if (i == 28) return "surfview|Surf view|surf_view|||Tools|surf view";
	if (i == 29) return "entcursor|Entity inspector|ent_cursor|||Tools|inspect";
	if (i == 30) return "zoneedit|Zone editor|zone_edit|||Tools|zones";
	if (i == 31) return "linegraph|Run graph|linegraph|||Tools|run graph";
	if (i == 32) return "ghost|Race ghost|ghost||g|Tools|ghost";
	if (i == 33) return "scores|Scores (hold)|+showscores||TAB GP_VIEW|Game|scores";
	if (i == 34) return "chat|Chat|messagemode|chat_open||Game|chat";
	if (i == 35) return "console|Console|toggleconsole||`|Game|console";
	if (i == 36) return "menu|Main menu|togglemenu||ESCAPE GP_MENU|Game|menu";
	if (i == 37) return "journal|Patch notes|ui_journal|ui_updates|F2|Menus|notes";   // P1862: listed under Menus
	if (i == 38) return "screenshot|Screenshot|screenshot||F9|Game|screenshot";
	if (i == 39) return "fullscreen|Fullscreen|fullscreen_toggle|vid_toggle|F11|Game|fullscreen";
	if (i == 40) return "jumpduck|Jump + duck|+jumpduck|||Movement|jump+duck";   // P1796: listed after Duck (KC_Order)
	if (i == 41) return "workshop|Weapon workshop|weapon_workshop|knife_menu||Menus|weapon kits";
	if (i == 42) return "slot1|Scout (slot 1)|slot1|||Game|weapon primary";
	if (i == 43) return "slot2|Pistol (slot 2)|slot2|||Game|weapon pistol";
	if (i == 44) return "slot3|Knife (slot 3)|slot3|||Game|weapon knife";
	if (i == 45) return "inspect|Inspect weapon|inspect|||Game|weapon look";
	if (i == 46) return "drop|Drop weapon|drop|||Game|weapon";
	if (i == 47) return "stagewheel|Stage wheel (hold)|+stagewheel||b GP_LSHOULDER|Menus|stage wheel";
	if (i == 49) return "startpos|Set start position|startpos|startmark;mom_start_mark_set;say !startpos;say startpos;say /startpos;say .startpos|n|Run|set start";   // P2908
	if (i == 50) return "slowwalk|Slow walk (ahop)|+walk|||Movement|slow walk";   // P3045: Momentum's walk key; +speed is ahop's sprint
	if (i == 48) return "dlss_compare|Compare DLSS NR (hold)|+dlss_compare|||Game|NR compare";
	return "";
};

// P1400: the order both tabs list the rows in, three columns from KC_COL1 and KC_COL2. Row 13
// keeps its id and index (the hint strip and old binds read them) but is listed with the tools.
// P1796: row 40 (Jump + duck) is listed after Duck. P1862: the workshop (41) and Patch notes (37)
// windows end the Menus column; the weapon rows (42-46) follow Fullscreen. Columns are up to 21 lines.
// P3045: row 50 (Slow walk) is listed after Walk.
#define KC_COL1 18
#define KC_COL2 32
float(float n) KC_Order =
{
	if (n == 8) return 50;                 // P3045: slow walk, after walk
	if (n > 8) n--;
	if (n == 26) return 49;                // P2908: set start position, after Go to spawn
	if (n > 26) n--;
	if (n == 48) return 48;                // P2672: after the weapon rows
	if (n < 6) return n;
	if (n == 6) return 40;
	if (n < 14) return n - 1;              // walk, turning, HUD, graphics, keys, player
	if (n == 14) return 47;                // P2588: stage wheel, after player
	n--;
	if (n == 14) return 41;
	if (n == 15) return 37;
	if (n < 31) return n - 2;              // saves, the run, report, surf view (14-28)
	if (n == 31) return 13;
	if (n < 40) return n - 3;              // entity inspector ... main menu (29-36)
	if (n < 42) return n - 2;              // screenshot, fullscreen (38, 39)
	return n;                              // weapon rows (42-46)
};

string(float i, float f) KC_F = { return Gfx_Field(KC_Def(i), f, "|"); };

float(string id) KC_RowId =
{
	local float i;
	for (i = 0; i < KC_N; i = i + 1)
		if (!strcmp(KC_F(i, 0), id))
			return i;
	return -1;
};

string kc_keys[KC_N];           // each row's keys, space-separated engine names
float  kc_cnt[KC_N];

// The engine's key name as a person would write it on a keycap.
string(string k) KC_KeyLabel =
{
	if (k == "")
		return "";
	if (strlen(k) == 1)
		return strtoupper(k);
	if (Pad_Name(k))
		return Pad_Label(k);
	if (k == "BACKSPACE")  return "Bksp";
	if (k == "SPACE")      return "Space";
	if (k == "LCTRL" || k == "CTRL")   return "Ctrl";
	if (k == "RCTRL")      return "RCtrl";
	if (k == "LSHIFT" || k == "SHIFT") return "Shift";
	if (k == "RSHIFT")     return "RShift";
	if (k == "LALT" || k == "ALT")     return "Alt";
	if (k == "RALT")       return "RAlt";
	if (k == "MWHEELUP")   return "Wheel up";
	if (k == "MWHEELDOWN") return "Wheel dn";
	if (k == "UPARROW")    return "Up";
	if (k == "DOWNARROW")  return "Down";
	if (k == "LEFTARROW")  return "Left";
	if (k == "RIGHTARROW") return "Right";
	if (k == "CAPSLOCK")   return "Caps";
	if (k == "BACKSLASH")  return "\\";
	if (k == "SEMICOLON")  return ";";
	if (k == "ENTER")      return "Enter";
	if (k == "TAB")        return "Tab";
	if (k == "PGUP")       return "PgUp";
	if (k == "PGDN")       return "PgDn";
	if (k == "LWIN")       return "Win";
	if (k == "RWIN")       return "RWin";
	if (k == "APP")        return "Menu";
	if (substring(k, 0, 5) == "MOUSE")
		return strcat("Mouse ", substring(k, 5, -1));
	if (substring(k, 0, 3) == "KP_")
		return strcat("Num ", substring(k, 3, -1));
	return strcat(substring(k, 0, 1), strtolower(substring(k, 1, -1)));
};

// Every key whose bind is the row's command or one of its other spellings.
string(float i) KC_Find =
{
	local float j;
	local string s, alts, a, k;

	s = findkeysforcommandex(KC_F(i, 2));
	alts = KC_F(i, 3);
	for (j = 0; j < 8; j = j + 1)
	{
		a = Gfx_Field(alts, j, ";");
		if (a == "")
			break;
		k = findkeysforcommandex(a);
		if (k != "")
			s = (s == "") ? k : strcat(s, " ", k);
	}
	return s;
};

// stringtokeynum's "no such key" is -1; Right Shift/Ctrl/Alt, Win and Menu are other negatives.
float(float k) KC_KeyOk = { return (k != 0 && k != -1); };

string(string old, string s) KC_Rezone =
{
	if (old != "")
		strunzone(old);
	if (s == "")
		return "";
	return strzone(s);
};

void(float scan, string b) KC_SetBind =
{
	if (checkbuiltin(setkeybind))
		setkeybind(scan, b);
	else
		localcmd(sprintf("bind %s \"%s\"\n", keynumtostring(scan), b));
};

// The row a binding belongs to, the way findkeysforcommandex matches it.
float(string b, string c) KC_Matches =
{
	local float l;
	local string t;
	if (c == "")
		return FALSE;
	l = strlen(c);
	if (strcmp(substring(b, 0, l), c))
		return FALSE;
	t = substring(b, l, 1);
	return (t == "" || t == " " || t == ";");
};

float(string b) KC_RowOf =
{
	local float i, j;
	local string alts, a;

	if (b == "")
		return -1;
	for (i = 0; i < KC_N; i = i + 1)
	{
		if (KC_Matches(b, KC_F(i, 2)))
			return i;
		alts = KC_F(i, 3);
		for (j = 0; j < 8; j = j + 1)
		{
			a = Gfx_Field(alts, j, ";");
			if (a == "")
				break;
			if (KC_Matches(b, a))
				return i;
		}
	}
	return -1;
};

// The open save panel takes these digits first (SaveLoc_Key); its own key is let through.
string(float scan) KC_PanelDigit =
{
	if (scan == '1') return "Create save";
	if (scan == '2') return "Load save";
	if (scan == '3') return "Go to next";
	if (scan == '4') return "Go to previous";
	if (scan == '5') return "Go to first";
	if (scan == '6') return "Go to last";
	if (scan == '7') return "Remove save";
	if (scan == '8') return "Delete all";
	if (scan == '0') return "Close menu";
	return "";
};

// With no bind of its own (none, or ""), a right Shift/Ctrl/Alt/Win runs the left one's
// (keys.c Key_Event's fallback). -> that left key, or 0.
float(float scan) KC_LeftOf =
{
	local string n;
	n = keynumtostring(scan);
	if (n == "RSHIFT") return stringtokeynum("LSHIFT");
	if (n == "RCTRL")  return stringtokeynum("LCTRL");
	if (n == "RALT")   return stringtokeynum("LALT");
	if (n == "RWIN")   return stringtokeynum("LWIN");
	return 0;
};

// Escape (the engine's menu key whatever its bind, keys.c) and the LAST console key stay: a spare
// console or menu key is an ordinary key. Shift+Esc opens the console, but not with con_stayhidden 2.
float(float scan) KC_IsKept =
{
	local float r;
	if (scan == K_ESCAPE)
		return TRUE;
	if (getkeybind(scan) != "toggleconsole")
		return FALSE;
	r = KC_RowId("console");
	return (r < 0 || kc_cnt[r] <= 1);
};

float(float scan) KC_KeyKept =
{
	if (KC_IsKept(scan))
	{
		KC_Say(sprintf("%s stays the %s key", KC_KeyLabel(keynumtostring(scan)),
		               (scan == K_ESCAPE) ? "menu" : "console"));
		return TRUE;
	}
	return FALSE;
};

// Key `scan` now does row i, in place of whatever slot s held.
void(float i, float s, float scan) KC_Assign =
{
	local string old, was, kn;
	local float ok, previous_row;

	if (i < 0 || i >= KC_N || !KC_KeyOk(scan))
		return;
	kn = keynumtostring(scan);
	if (kn == "")
		return;
	if (KC_KeyKept(scan))
		return;
	was = getkeybind(scan);
	if (was == "")
	if (KC_KeyOk(KC_LeftOf(scan)))
		was = getkeybind(KC_LeftOf(scan));     // it followed the left key; it no longer does
	previous_row = KC_RowOf(was);
	old = Gfx_Field(kc_keys[i], s, " ");
	if (old != "")
	{
		ok = stringtokeynum(old);
		if (KC_KeyOk(ok) && ok != scan)
		{
			if (KC_KeyKept(ok))
				return;
			KC_SetBind(ok, "");
		}
	}
	KC_SetBind(scan, KC_F(i, 2));
	if (previous_row >= 0 && previous_row != i)
		kn = sprintf("%s: %s (was %s)", KC_KeyLabel(kn), KC_F(i, 1), KC_F(previous_row, 1));
	else if (was != "" && previous_row != i)
		kn = sprintf("%s: %s (was \"%s\")", KC_KeyLabel(kn), KC_F(i, 1), was);
	else
		kn = sprintf("%s: %s", KC_KeyLabel(kn), KC_F(i, 1));
	was = KC_PanelDigit(scan);
	if (was != "" && strcmp(KC_F(i, 0), "savemenu"))
		kn = strcat(kn, "; with the save menu open it is ", was);
	KC_Say(kn);
	KC_Changed();
};

void(float i, float s) KC_Clear =
{
	local string old;
	local float ok;

	old = Gfx_Field(kc_keys[i], s, " ");
	if (old == "")
		return;
	ok = stringtokeynum(old);
	if (!KC_KeyOk(ok) || KC_KeyKept(ok))
		return;
	KC_SetBind(ok, "");
	KC_Say(sprintf("%s cleared from %s", KC_KeyLabel(old), KC_F(i, 1)));
	KC_Changed();
};

/*
  P2689: the controller's default binds, once per install (ui_padbinds): a config from before them has none.
  One that binds a button already keeps its own, plus what the engine used to do for a button with no bind.
*/
void() KC_PadFirstBinds =
{
	local float i, j, own;
	local string d, k;

	own = FALSE;
	for (i = 0; i < 2; i = i + 1)
	{
		for (j = 0; j < KC_N; j = j + 1)
		{
			d = KC_F(j, 4);
			d = substring(d, strstrofs(strcat(d, " GP_"), "GP_", 0), -1);
			for (k = Gfx_Field(d, 0, " "); k != ""; k = Gfx_Field(d, 0, " "))
			{
				d = substring(d, strlen(k) + 1, -1);
				if (!i && getkeybind(stringtokeynum(k)) != "") own = TRUE;
				if (i && !own) KC_SetBind(stringtokeynum(k), KC_F(j, 2));
			}
		}
	}
	if (!own) return;
	d = "GP_LSHOULDER +jump GP_VIEW +showscores GP_DPAD_UP +forward GP_DPAD_DOWN +back GP_DPAD_LEFT +moveleft GP_DPAD_RIGHT +moveright";
	for (i = 0; i < 12; i = i + 2)
	{
		j = stringtokeynum(Gfx_Field(d, i, " "));
		if (getkeybind(j) == "") KC_SetBind(j, Gfx_Field(d, i + 1, " "));
	}
};

void() KC_Reset =
{
	local float i, j, k;
	local string d;

	KC_Refresh();
	for (i = 0; i < KC_N; i = i + 1)
		for (j = 0; j < kc_cnt[i]; j = j + 1)
		{
			k = stringtokeynum(Gfx_Field(kc_keys[i], j, " "));
			if (KC_KeyOk(k) && k != K_ESCAPE)   // ` is the console row's default, rebound below
				KC_SetBind(k, "");
		}
	for (i = 0; i < KC_N; i = i + 1)
	{
		d = KC_F(i, 4);
		for (j = 0; j < 8; j = j + 1)
		{
			k = stringtokeynum(Gfx_Field(d, j, " "));
			if (!KC_KeyOk(k))
				break;
			if (k != K_ESCAPE)
				KC_SetBind(k, KC_F(i, 2));
		}
	}
	KC_Say("every key back to its default");
	KC_Changed();
};
