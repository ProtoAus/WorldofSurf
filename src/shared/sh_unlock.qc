/*
  sh_unlock.qc -- P2287: the "new item unlocked" card, one copy for both VMs (menu: m_unlock.qc, game: cl_unlock.qc).

  ui_inv_seen, archived, one cvar for menu.dat and csprogs: the item ids already shown, ascending decimal words
  separated by spaces ("1 2 3"). Empty or unset is a first start: the starters 1 and 2 (everyone owns them) go in
  silently. An OWNED id that is not in it queues the card; Accept, Wear it or Esc adds it. Ids 1..UNL_MAX
  (surfd inventory.CATALOG). Each VM learns ownership its own way and calls Unl_Owned; nothing else queues.
  P3000 (Lex, yeshmlord): two or more at once share one card with one "Accept all" (Unl_GroupCard).
*/
#define UNL_MAX 24
#define UNL_SND "christmas/unlock.ogg"
#define UNL_SND_BACKUP "ftesurf/board_bell.wav"     // ships (release.ps1); played while unlock.ogg is absent

string unl_pend;            // queued ids, ui_inv_seen's grammar
float unl_cur;              // the id on screen; 0 none
string unl_group;           // P3000: every id on the card, unl_cur the lowest; empty when it is alone. Same grammar
float unl_t0;               // gettime(0) when it came up
float unl_preview;          // the test command's look: answering leaves ui_inv_seen alone
float unl_chimed;           // the id the chime last played for: not again when it comes back after stepping aside

#ifdef MENU
void() Unl_MenuInit;        // m_unlock.qc, after cl_profile.qc and m_home.qc, which it reads
void(int root) Unl_PresenceReply;
void(vector scr) Unl_MenuDraw;
float(float evtype, float scanx) Unl_MenuInput;
float(string cmd) Unl_MenuConsole;
#endif

float(string list, float id) Unl_Has =
{
	return (strstrofs(strcat(" ", list, " "), strcat(" ", ftos(id), " "), 0) >= 0);
};

// `list` with `id` in (on) or out, rebuilt ascending; anything that is not an id drops out.
string(string list, float id, float on) Unl_With =
{
	local float i, keep;
	local string s;
	s = "";
	for (i = 1; i <= UNL_MAX; i = i + 1)
	{
		keep = ((i == id) ? on : Unl_Has(list, i));
		if (keep)
			s = (strlen(s) ? strcat(s, " ", ftos(i)) : ftos(i));
	}
	return s;
};

// seta as well: a cvar something read before registering is not archived otherwise (m_main.qc ui_create_open).
void(string s) Unl_SeenSet =
{
	cvar_set("ui_inv_seen", s);
	localcmd(sprintf("seta ui_inv_seen \"%s\"\n", s));
};

void() Unl_SeenInit =
{
	registercvar("ui_inv_layout", "", 32);
	registercvar("ui_inv_seen", "", 32);       // CVAR_ARCHIVE; MENU has no named constant
	if (cvar_string("ui_inv_seen") == "")
		Unl_SeenSet("1 2");
};

float(float id) Unl_Seen = { return Unl_Has(cvar_string("ui_inv_seen"), id); };

void(float id) Unl_MarkSeen =
{
	if (!Unl_Seen(id))
		Unl_SeenSet(Unl_With(cvar_string("ui_inv_seen"), id, TRUE));
};

void(string s) Unl_PendSet =
{
	if (unl_pend != "")
		strunzone(unl_pend);
	unl_pend = "";
	if (strlen(s))
		unl_pend = strzone(s);
};

void(string s) Unl_GroupSet =
{
	if (unl_group != "")
		strunzone(unl_group);
	unl_group = "";
	if (strlen(s))
		unl_group = strzone(s);
};

float(string list) Unl_Count =
{
	local float i, n;
	n = 0;
	for (i = 1; i <= UNL_MAX; i = i + 1)
		if (Unl_Has(list, i))
			n = n + 1;
	return n;
};

// Each frame the card is up: what is queued joins it, what the other VM has shown leaves. -> FALSE when none is left.
float() Unl_Gather =
{
	local float i, n, first;
	local string s;
	if (unl_preview)
		return TRUE;
	s = "";
	n = first = 0;
	for (i = 1; i <= UNL_MAX; i = i + 1)
	{
		if (i != unl_cur)
		if (!Unl_Has(unl_group, i))
		if (!Unl_Has(unl_pend, i))
			continue;
		if (Unl_Seen(i))
			continue;
		if (!n) first = i;
		n = n + 1;
		s = (n > 1 ? strcat(s, " ", ftos(i)) : ftos(i));
	}
	if (unl_pend != "")
		Unl_PendSet("");
	unl_cur = first;
	if (n < 2) s = "";
	if (strcmp(s, unl_group))
	{
		Unl_GroupSet(s);
		if (n > 1) print(sprintf("unlock: together \"%s\"\n", s));
	}
	return n > 0;
};

// An item this player owns, from whatever the VM was told. -> TRUE when that queued it.
float(float id) Unl_Owned =
{
	if (id < 1 || id > UNL_MAX || id != floor(id))
		return FALSE;
	if (id == unl_cur || Unl_Has(unl_pend, id) || Unl_Has(unl_group, id) || Unl_Seen(id))
		return FALSE;
	Unl_PendSet(Unl_With(unl_pend, id, TRUE));
	return TRUE;
};

// The lowest queued id still unseen, or 0. Seen ones drop out: the other VM may have shown them.
float() Unl_Next =
{
	local float i;
	if (unl_pend == "")         // P2725: asked every frame, and almost always so
		return 0;
	for (i = 1; i <= UNL_MAX; i = i + 1)
	{
		if (!Unl_Has(unl_pend, i))
			continue;
		if (!Unl_Seen(i))
			return i;
		Unl_PendSet(Unl_With(unl_pend, i, FALSE));
	}
	return 0;
};

float() Unl_More =
{
	local float i, n;
	n = 0;
	for (i = 1; i <= UNL_MAX; i = i + 1)
		if (Unl_Has(unl_pend, i))
		if (!Unl_Seen(i))
			n = n + 1;
	return n;
};

// ---- the catalogue (surfd inventory.CATALOG; names as the inventory grids say them) ----

#define CAN_RED 4
#define BETA_HOUSE 11
#define CAN_RAINBOW 12
#define CAN_LAST 16
#define DUNCE_CAP 17
#define WOODEN_STICK 18
#define BASEBALL_BAT 19         // P2485: its own gift (the stick brought it before)
#define JOUSTING_LANCE 20       // P2485: the lance as a gift
#define ROCKET_LAUNCHER 21      // everyone has it since P2923 (a gift before); drawn from the player's Steam Quake (cl_rocket.qc)
#define ITEM_LAST ROCKET_LAUNCHER

float(float id) Unl_Can = { return (id >= CAN_RED && id <= CAN_LAST && id != BETA_HOUSE); };
float(float id) Unl_Bit = { return pow(2, id - CAN_RED); };
float(float id) Unl_Prop = { return (id >= WOODEN_STICK && id <= ROCKET_LAUNCHER); };     // drawn, never worn
string(float id) Unl_Command = { return id == BASEBALL_BAT ? "bat" : (id == JOUSTING_LANCE ? "lance" : (id == ROCKET_LAUNCHER ? "rocket" : "stick")); };

string(float id) Unl_Action = { return Unl_Prop(id) ? strcat("Draw ", Unl_Command(id)) : (Unl_Can(id) ? "Equip can" : "Wear it"); };

// Default placement: the original 4x4, then new items in ID order on page two.
float(float i) Unl_GridItem =
{
	if (i == 3) return BETA_HOUSE;
	if (i >= 4 && i <= 10) return i;
	return i + 1;
};

string(float id) Unl_ColourName =
{
	if (id == 5) return "Green";
	if (id == 6) return "Blue";
	if (id == 7) return "Cyan";
	if (id == 8) return "Magenta";
	if (id == 9) return "Yellow";
	if (id == 10) return "Black";
	if (id == CAN_RAINBOW) return "Rainbow";
	if (id == 13) return "Mint";
	if (id == 14) return "Sky";
	if (id == 15) return "Lilac";
	if (id == 16) return "Peach";
	return "Red";
};

// Always show the milestone on an unowned slot, even without a pointer.
string(float id) Unl_Milestone =
{
	if (id == WOODEN_STICK || id == BASEBALL_BAT) return "Story medal";
	if (id == ROCKET_LAUNCHER) return "Everyone";
	if (id == JOUSTING_LANCE) return "Gift";
	if (id >= 13) return sprintf("Event %g", id - 12);
	return sprintf("Story %g", id - CAN_RED + 1);
};

string(float id) Unl_Source =
{
	if (id == WOODEN_STICK || id == BASEBALL_BAT) return "Earn a Story medal or receive a gift";
	if (id == ROCKET_LAUNCHER) return "Everyone has one";
	if (id == JOUSTING_LANCE) return "Received as a gift";
	if (id == CAN_RED) return "Starter can";
	if (id >= 13) return sprintf("Finish Events chapter %g", id - 12);   // P2647: a medal on every level
	return sprintf("Finish Story chapter %g", id - CAN_RED + 1);
};

vector(float hue) Unl_Spectrum =
{
	hue = (hue - floor(hue)) * 6;
	return [bound(0, fabs(hue - 3) - 1, 1), bound(0, 2 - fabs(hue - 2), 1), bound(0, 2 - fabs(hue - 4), 1)];
};

// One palette for the can, the live brush and replay painting.
vector(float id) Unl_Ink =
{
	if (id == 5) return '0 1 0';
	if (id == 6) return '0 0 1';
	if (id == 7) return '0 1 1';
	if (id == 8) return '1 0 1';
	if (id == 9) return '1 1 0';
	if (id == 10) return '0 0 0';
	if (id == CAN_RAINBOW) return Unl_Spectrum(gettime(0) * 0.35);
	if (id == 13) return '0.56 1 0.8';
	if (id == 14) return '0.55 0.84 1';
	if (id == 15) return '0.81 0.7 1';
	if (id == 16) return '1 0.73 0.62';
	return '1 0 0';
};

string(float id) Unl_Name =
{
	if (id == 1) return "Ice aura";
	if (id == 2) return "Paper party crown";
	if (id == 3) return "Santa hat";
	if (id == DUNCE_CAP) return "Dunce cap";
	if (id == WOODEN_STICK) return "Wooden stick";
	if (id == BASEBALL_BAT) return "Baseball bat";
	if (id == JOUSTING_LANCE) return "Jousting lance";
	if (id == ROCKET_LAUNCHER) return "Rocket launcher";
	if (id == BETA_HOUSE) return "Beta House";
	if (Unl_Can(id)) return strcat("Spray Can (", Unl_ColourName(id), ")");
	return "New item";
};

string(float id) Unl_Blurb =
{
	if (id == 1) return "A cold blue glow around your surfer.";
	if (id == 2) return "A paper crown in your own party colour.";
	if (id == 3) return "A Christmas gift. Yours to keep, all year round.";
	if (id == DUNCE_CAP) return "A pointy paper hat. Try not to hit the ceiling.";
	if (id == WOODEN_STICK) return "Type stick. Swing with either button.";
	if (id == BASEBALL_BAT) return "Type bat. A short, hard swing.";
	if (id == JOUSTING_LANCE) return "Type lance. The longest reach there is.";
	if (id == ROCKET_LAUNCHER) return "Type rocket. Fire at your feet and jump.";
	if (id == BETA_HOUSE) return strcat(Unl_Source(id), "  /  Bounces in one piece");
	if (id == CAN_RED) return "Your first can. Hold Paint to spray.";
	if (id == CAN_RAINBOW) return strcat(Unl_Source(id), "  /  Hold Paint to cycle colours");
	if (Unl_Can(id)) return strcat(Unl_Source(id), "  /  Unlimited paint");
	return "It is waiting in your inventory.";
};

vector(float id, float colour) Unl_Tint =
{
	if (id == 1) return '0.4 0.83 1';
	if (id == 2) return sui_inventory_colour(colour);
	if (id == 3) return '1 0.3 0.32';
	if (id == DUNCE_CAP) return '1 0.95 0.79';
	if (id == WOODEN_STICK) return '0.87 0.56 0.25';
	if (id == BASEBALL_BAT) return '0.97 0.71 0.42';       // cl_weapon.qc Stick_Draw's ash
	if (id == JOUSTING_LANCE) return '0.5 0.15 0.09';      // and lacquer
	if (id == ROCKET_LAUNCHER) return '0.55 0.42 0.3';     // v_rock2's brown steel
	if (Unl_Can(id)) return Unl_Ink(id);
	return SUI_THEME_WARN;
};

// ---- show, answer, sound ------------------------------------------------------------

void() Unl_Sound =
{
	local float h, n;
	local string s;
	s = UNL_SND_BACKUP;
	h = search_begin(strcat("sound/", UNL_SND), TRUE, TRUE);    // asked each time: the file may arrive later
	if (h >= 0)
	{
		n = search_getsize(h);
		search_end(h);
		if (n > 0)
			s = UNL_SND;
	}
	precache_sound(s);
	localsound(s);
};

void(float id, float preview) Unl_Show =
{
	unl_cur = id;
	unl_preview = preview;
	unl_t0 = gettime(0);
	Unl_PendSet(Unl_With(unl_pend, id, FALSE));
	if (id != unl_chimed)
		Unl_Sound();
	unl_chimed = id;
	print(sprintf("unlock: showing %g (%s)%s\n", id, Unl_Name(id), preview ? ", preview" : ""));
};

// Answered (Accept, Wear it, Esc): seen for good, unless it was the test command's preview.
void() Unl_Done =
{
	local float i;
	local string s;
	if (unl_cur && !unl_preview)
	{
		s = Unl_With(cvar_string("ui_inv_seen"), unl_cur, TRUE);
		for (i = 1; i <= UNL_MAX; i = i + 1)
			if (Unl_Has(unl_group, i))
				s = Unl_With(s, i, TRUE);
		Unl_SeenSet(s);
	}
	Unl_GroupSet("");
	print(sprintf("unlock: answered %g, ui_inv_seen \"%s\"\n", unl_cur, cvar_string("ui_inv_seen")));
	unl_cur = unl_preview = unl_chimed = 0;
	sui_set_default_kb_focus("");
};

// Off screen unanswered (a run started, another panel came up): back in the queue. -> the preview it was, or 0.
float() Unl_Yield =
{
	local float pv, i;
	pv = 0;
	if (unl_preview)
		pv = unl_cur;
	else if (unl_cur)
	{
		Unl_PendSet(Unl_With(unl_pend, unl_cur, TRUE));
		for (i = 1; i <= UNL_MAX; i = i + 1)
			if (Unl_Has(unl_group, i))
				Unl_PendSet(Unl_With(unl_pend, i, TRUE));
	}
	Unl_GroupSet("");
	unl_cur = unl_preview = 0;
	sui_set_default_kb_focus("");
	return pv;
};

// `<cmd> <id>` previews (ui_inv_seen untouched); `<cmd> grant <id>` queues it as newly owned, so Accept marks it
// seen as a real one does; `<cmd> reset` puts ui_inv_seen back to the starters; `<cmd> status`. -> an id to preview.
float(string cmd) Unl_TestCommand =
{
	local float id;
	if (argv(1) == "reset")
	{
		Unl_PendSet("");
		Unl_SeenSet("1 2");
		print(sprintf("%s: ui_inv_seen \"1 2\"\n", cmd));
		return 0;
	}
	if (argv(1) == "grant")
	{
		print(sprintf("%s: grant %g queued %g\n", cmd, stof(argv(2)), Unl_Owned(stof(argv(2)))));
		return 0;
	}
	id = stof(argv(1));
	if (id >= 1 && id <= UNL_MAX && id == floor(id))
		return id;
	print(sprintf("%s: item %g preview %g together \"%s\" pending \"%s\" ui_inv_seen \"%s\"\n", cmd, unl_cur, unl_preview,
	              unl_group, unl_pend, cvar_string("ui_inv_seen")));
	return 0;
};

// ---- the picture ------------------------------------------------------------------------
// 2D polygons in screen units (the card draws in the root frame). 1025 = DRAWFLAG_ADD | DRAWFLAG_TWOSIDED.

// A disc fading from `a` at its centre to nothing at radius `r`.
void(vector c, float r, vector col, float a) Unl_Glow =
{
	local float i;
	R_BeginPolygon("", 1025, TRUE);
	R_PolygonVertex(c, '0 0 0', col, a);
	for (i = 0; i <= 24; i = i + 1)
		R_PolygonVertex(c + [cos(i * 0.2617994) * r, sin(i * 0.2617994) * r], '0 0 0', col, 0);
	R_EndPolygon();
};

void(vector c, float r, float spin, vector col, float a) Unl_Rays =
{
	local float i, t;
	for (i = 0; i < 10; i = i + 1)
	{
		t = spin + i * 0.6283185;
		R_BeginPolygon("", 1025, TRUE);
		R_PolygonVertex(c, '0 0 0', col, a);
		R_PolygonVertex(c + [cos(t - 0.1) * r, sin(t - 0.1) * r], '0 0 0', col, 0);
		R_PolygonVertex(c + [cos(t + 0.1) * r, sin(t + 0.1) * r], '0 0 0', col, 0);
		R_EndPolygon();
	}
};

// A four-point twinkle.
void(vector c, float r, vector col, float a) Unl_Star =
{
	local float i, k;
	R_BeginPolygon("", 1025, TRUE);
	R_PolygonVertex(c, '0 0 0', col, a);
	for (i = 0; i <= 8; i = i + 1)
	{
		k = ((i & 1) ? r * 0.26 : r);
		R_PolygonVertex(c + [sin(i * 0.7853982) * k, -cos(i * 0.7853982) * k], '0 0 0', col, a * 0.35);
	}
	R_EndPolygon();
};

// One band of a shaft on the icon's diagonal: t along it (0 lower left), w half-widths, in cells.
void(vector at, float cell, float t0, float t1, float w0, float w1, vector c0, vector c1) Unl_Band =
{
	local vector a, b, n;
	a = at + ([0.1, 0.9] + [0.8, -0.8] * t0) * cell;
	b = at + ([0.1, 0.9] + [0.8, -0.8] * t1) * cell;
	n = [0.7071, 0.7071] * cell;
	R_BeginPolygon("", 1024, TRUE);
	sui_inventory_vertex(a - n * w0, c0);
	sui_inventory_vertex(a + n * w0, c0);
	sui_inventory_vertex(b + n * w1, c1);
	sui_inventory_vertex(b - n * w1, c1);
	R_EndPolygon();
};

// The item's inventory-grid icon (cl_inventory.qc Inv_Panel, m_stats.qc) in a `cell` box; a gift box for an id the
// grids do not draw yet.
void(float id, vector at, float cell, vector col) Unl_Icon =
{
	local float j, x;
	if (id == BASEBALL_BAT)
	{
		// Knob, taped handle, red band, flare and barrel, as Stick_Draw's bat.
		Unl_Band(at, cell, 0.04, 0.1, 0.07, 0.07, col * 0.8, col * 0.8);
		Unl_Band(at, cell, 0.1, 0.38, 0.032, 0.032, '0.15 0.1 0.08', '0.25 0.18 0.14');
		Unl_Band(at, cell, 0.38, 0.43, 0.034, 0.036, '0.86 0.09 0.04', '0.86 0.09 0.04');
		Unl_Band(at, cell, 0.43, 0.72, 0.036, 0.085, col * 0.85, col);
		Unl_Band(at, cell, 0.72, 0.97, 0.085, 0.085, col, col);
		Unl_Band(at, cell, 0.97, 1, 0.085, 0.06, col * 0.72, col * 0.72);
		return;
	}
	if (id == JOUSTING_LANCE)
	{
		// Grip, gold guard, lacquered shaft and gold button, as Stick_Draw's lance.
		Unl_Band(at, cell, 0, 0.18, 0.035, 0.035, '0.21 0.1 0.06', '0.3 0.15 0.09');
		Unl_Band(at, cell, 0.18, 0.3, 0.13, 0.04, '1 0.76 0.12', '0.75 0.55 0.1');
		Unl_Band(at, cell, 0.3, 0.92, 0.045, 0.022, col * 1.3, col);
		Unl_Band(at, cell, 0.92, 1, 0.026, 0.012, '1 0.76 0.12', '1 0.76 0.12');
		return;
	}
	if (id == ROCKET_LAUNCHER)
	{
		// Quake's launcher on the diagonal: grip, the tube with a red band, the flared muzzle and a rocket's nose.
		Unl_Band(at, cell, 0.02, 0.2, 0.05, 0.05, '0.18 0.12 0.08', '0.26 0.18 0.12');
		Unl_Band(at, cell, 0.12, 0.84, 0.12, 0.11, col * 0.7, col);
		Unl_Band(at, cell, 0.5, 0.56, 0.115, 0.115, '0.7 0.12 0.06', '0.7 0.12 0.06');
		Unl_Band(at, cell, 0.84, 0.96, 0.11, 0.14, col * 1.15, col * 0.9);
		Unl_Band(at, cell, 0.94, 1, 0.07, 0.02, '1 0.62 0.2', '1 0.85 0.4');
		return;
	}
	if (id == WOODEN_STICK)
	{
		// Tapered shaft, leather grip and two rings, like the carried prop.
		for (j = 0; j < 4; j += 1)
		{
			x = j == 0 ? 0.16 : (j == 1 ? 0.2 : (j == 2 ? 0.31 : 0.68));
			R_BeginPolygon("", 1024, TRUE);
			sui_inventory_vertex(at + [x-0.04, 1-x-0.04] * cell, j == 1 ? col*0.35 : col);
			sui_inventory_vertex(at + [x+0.04, 1-x+0.04] * cell, j == 1 ? col*0.35 : col);
			x += j == 0 ? 0.68 : (j == 1 ? 0.23 : 0.035);
			sui_inventory_vertex(at + [x+0.06, 1-x+0.06] * cell, j == 1 ? col*0.5 : (j ? '1 0.84 0.57' : col));
			sui_inventory_vertex(at + [x-0.06, 1-x-0.06] * cell, j == 1 ? col*0.5 : (j ? '1 0.84 0.57' : col));
			R_EndPolygon();
		}
		return;
	}
	if (Unl_Can(id))
	{
		// Brushed rim and nozzle keep the black can visible on a dark card.
		sui_roundbox(at + [0.42, 0.09] * cell, [0.16, 0.13] * cell, cell * 0.025, '0.85 0.89 0.94', 1);
		sui_roundbox(at + [0.53, 0.12] * cell, [0.06, 0.055] * cell, 0, SUI_THEME_WELL, 1);
		sui_roundbox(at + [0.32, 0.2] * cell, [0.36, 0.2] * cell, cell * 0.09, '0.64 0.7 0.78', 1);
		sui_roundbox(at + [0.28, 0.28] * cell, [0.44, 0.52] * cell, cell * 0.045, '0.91 0.94 1', 1);
		sui_roundbox(at + [0.30, 0.32] * cell, [0.40, 0.44] * cell, cell * 0.02, col, 1);
		if (id == CAN_RAINBOW)
			for (j = 0; j < 6; j += 1)
				sui_fill(at + [0.30, 0.33 + j * 0.07] * cell, [0.40, 0.072] * cell, Unl_Spectrum(j / 6), 1, 0);
		sui_roundbox(at + [0.35, 0.34] * cell, [0.05, 0.39] * cell, cell * 0.02, '1 1 1', 0.48);
		sui_fill(at + [0.61, 0.32] * cell, [0.09, 0.44] * cell, '0 0 0', 0.22, 0);
		return;
	}
	if (id == BETA_HOUSE)
	{
		sui_roundbox(at + [0.25, 0.4] * cell, [0.5, 0.35] * cell, 0, col, 1);
		R_BeginPolygon("", 1024, TRUE);
		sui_inventory_vertex(at + [0.17, 0.42] * cell, col * 0.65);
		sui_inventory_vertex(at + [0.5, 0.12] * cell, col);
		sui_inventory_vertex(at + [0.83, 0.42] * cell, col * 0.65);
		R_EndPolygon();
		sui_fill(at + [0.25, 0.54] * cell, [0.5, 0.07] * cell, SUI_THEME_WELL, 1, 0);
		sui_fill(at + [0.46, 0.42] * cell, [0.08, 0.31] * cell, SUI_THEME_WELL, 1, 0);
		return;
	}
	if (id == 1)
	{
		sui_roundbox(at + [cell * 0.28, cell * 0.18], [cell * 0.44, cell * 0.55], cell * 0.18, col, 0.85);
		sui_roundbox(at + [cell * 0.34, cell * 0.24], [cell * 0.32, cell * 0.43], cell * 0.12, SUI_THEME_WELL, 1);
		return;
	}
	if (id == DUNCE_CAP)
	{
		// A fan along the visible half of the rim, shaded across the paper.
		R_BeginPolygon("", 1024, TRUE);
		sui_inventory_vertex(at + [0.5, 0.07] * cell, col);
		for (j = 0; j <= 12; j += 1)
		{
			x = (j / 12) * 3.14159265;
			sui_inventory_vertex(at + [0.5 - 0.33 * cos(x), 0.69 + 0.1 * sin(x)] * cell, col * (0.86 + 0.14 * cos(x)));
		}
		R_EndPolygon();
		return;
	}
	if (id == 3)
	{
		sui_inventory_santa(at, cell);
		return;
	}
	if (id == 2)
	{
		sui_roundbox(at + [cell * 0.18, cell * 0.46], [cell * 0.64, cell * 0.28], 0, col * 0.85, 1);
		for (j = 0; j < 3; j = j + 1)
		{
			x = 0.28 + j * 0.22;
			R_BeginPolygon("", 1024, TRUE);
			sui_inventory_vertex(at + [cell * (x - 0.1), cell * 0.5], col * 0.85);
			sui_inventory_vertex(at + [cell * x, cell * 0.18], col);
			sui_inventory_vertex(at + [cell * (x + 0.1), cell * 0.5], col * 0.85);
			R_EndPolygon();
		}
		return;
	}
	sui_roundbox(at + [cell * 0.22, cell * 0.38], [cell * 0.56, cell * 0.4], cell * 0.04, col * 0.8, 1);
	sui_roundbox(at + [cell * 0.18, cell * 0.3], [cell * 0.64, cell * 0.12], cell * 0.03, col, 1);
	sui_roundbox(at + [cell * 0.46, cell * 0.3], [cell * 0.08, cell * 0.48], 0, '1 1 1', 0.9);
	R_BeginPolygon("", 1024, TRUE);
	sui_inventory_vertex(at + [cell * 0.5, cell * 0.3], '1 1 1');
	sui_inventory_vertex(at + [cell * 0.36, cell * 0.18], '1 1 1');
	sui_inventory_vertex(at + [cell * 0.38, cell * 0.3], '1 1 1');
	R_EndPolygon();
	R_BeginPolygon("", 1024, TRUE);
	sui_inventory_vertex(at + [cell * 0.5, cell * 0.3], '1 1 1');
	sui_inventory_vertex(at + [cell * 0.62, cell * 0.3], '1 1 1');
	sui_inventory_vertex(at + [cell * 0.64, cell * 0.18], '1 1 1');
	R_EndPolygon();
};

// The stage: glow, slow rays, twinkles, and the icon easing in (overshoot) then bobbing.
void(vector sp, vector ss, float id, vector tint, float t, float a) Unl_Stage =
{
	local float pv, x, e, j, f, tw, k;
	local vector c;
	pv = ss_y;
	c = sp + ss * 0.5;
	sui_roundbox(sp, ss, ceil(uk_rad * 0.75), SUI_THEME_WELL, 1);
	x = min(1, t / 0.55) - 1;
	e = 1 + 2.70158 * x * x * x + 1.70158 * x * x;      // easeOutBack
	Unl_Glow(c, pv * 0.66 * (0.94 + 0.06 * sin(t * 2.1)), tint, 0.4 * a);
	Unl_Rays(c, pv * 0.62, t * 0.3, tint, 0.13 * a);
	Unl_Glow(c, pv * 0.28, '1 1 1', 0.12 * a);
	for (j = 0; j < 12; j = j + 1)
	{
		f = j * 0.618034 - floor(j * 0.618034);
		tw = max(0, sin(t * (1.6 + f * 1.3) + j * 1.7));
		k = pv * (0.26 + 0.22 * f);
		Unl_Star(c + [cos(j * 2.399963) * k * 1.55, sin(j * 2.399963) * k], pv * (0.035 + 0.03 * f) * tw,
		         (j & 1) ? '1 0.88 0.55' : '1 1 1', tw * tw * a);
	}
	k = pv * 0.7 * max(0.01, e);
	Unl_Icon(id, c - [k * 0.5, k * 0.47 - sin(t * 1.7) * pv * 0.015], k, tint);
};

// The card, centred on `scr`, at type size `px`, for item `id` (`colour`: the crown's). `canwear` offers Wear it;
// `note` is a line under the blurb ("" for none); `more` waits behind this one. Draws inside the VM's sui bracket,
// in the root frame. -> 1 Accept, 2 Wear it, 0 neither this frame.
float(vector scr, float px, float id, float colour, float canwear, string note, float more) Unl_Card =
{
	local float t, a, w, h, pv, y, bw, bh, x, got, glass, nsz;
	local vector p, tint;
	local string action;

	t = max(0, gettime(0) - unl_t0);
	a = min(1, t / 0.18);
	UK_Scale(px);
	glass = sui_style_glass;
	sui_style_glass = FALSE;
	tint = Unl_Tint(id, colour);
	Font_Set(ui_font_display);
	nsz = Font_Px(uk_tt * 1.6);
	Font_Set(ui_font_ui);

	w = min(scr_x - 32, ceil(uk_t * 27));
	pv = min(ceil(uk_t * 11), floor(scr_y * 0.34));
	bh = ceil(uk_ctlh * 1.15);
	h = uk_pad * 4 + ceil(uk_pad * 1.4) + uk_ts * 2 + uk_gap * 3 + pv + nsz + uk_t + bh + 2;     // the steps below
	if (note != "")
		h = h + ceil(uk_ts * 1.8);
	p = [floor((scr_x - w) * 0.5), floor((scr_y - h) * 0.5 + (1 - a) * uk_pad)];

	sui_fill('0 0 0', scr, '0 0 0', 0.6 * a, 0);
	sui_style_panel(p, [w, h], uk_rad, a);
	UK_Fill(p + [uk_rad, 0], [w - uk_rad * 2, 2], 1, tint, 0.85 * a);
	y = p_y + uk_pad;
	UK_TextC([p_x + w * 0.5, y], uk_ts, "NEW ITEM UNLOCKED", SUI_THEME_WARN, a);
	if (more > 0)
		UK_TextR([p_x + w - uk_pad, y], uk_ts, sprintf("+%g more", more), SUI_THEME_MUTED, a);
	if (unl_preview)
		UK_Text([p_x + uk_pad, y], uk_ts, "preview", SUI_THEME_MUTED, a);
	y = y + uk_ts + uk_gap * 2;

	Unl_Stage([p_x + uk_pad, y], [w - uk_pad * 2, pv], id, tint, t, a);
	y = y + pv + uk_pad;

	Font_Set(ui_font_display);
	UK_TextC([p_x + w * 0.5, y], nsz, UK_Fit(strtoupper(Unl_Name(id)), w - uk_pad * 2, nsz), SUI_THEME_TEXT, a);
	Font_Set(ui_font_ui);
	y = y + nsz + uk_gap;
	UK_TextC([p_x + w * 0.5, y], uk_t, UK_Fit(Unl_Blurb(id), w - uk_pad * 2, uk_t), SUI_THEME_DIM, a);
	y = y + uk_t;
	if (note != "")
	{
		y = y + ceil(uk_ts * 0.8);
		UK_TextC([p_x + w * 0.5, y], uk_ts, UK_Fit(note, w - uk_pad * 2, uk_ts), SUI_THEME_MUTED, a);
		y = y + uk_ts;
	}
	y = y + ceil(uk_pad * 1.4);

	got = 0;
	action = Unl_Action(id);
	bw = ceil(max(uk_t * 8, UK_TextW(action, uk_t) + uk_t * 2));
	x = p_x + floor((w - bw) * 0.5);
	if (canwear)
	{
		x = p_x + floor(w * 0.5 - bw - uk_gap);
		if (UK_ButtonEx("unl_wear", [x, y], [bw, bh], action, uk_t, UK_PLAIN, TRUE, FALSE))
			got = 2;
		x = p_x + ceil(w * 0.5 + uk_gap);
	}
	if (UK_ButtonEx("unl_accept", [x, y], [bw, bh], "Accept", uk_t, UK_GO, TRUE, FALSE))
		got = 1;
	sui_set_default_kb_focus("unl_accept");     // the keyboard's ring on the button Enter presses, not Wear it
	y = y + bh + uk_pad;
	UK_Hint(UK_Hint(p_x + w - uk_pad, y, uk_ts, "Enter", "accept"), y, uk_ts, "Esc", "close");
	sui_style_glass = glass;
	return got;
};

// ---- P3000: several at once ----------------------------------------------------------------

float(float id) Unl_WearBit = { return pow(2, id - 1); };

// One tile: icon, name, and `state` under it. -> TRUE on a click.
float(float id, vector p, vector ss, vector tint, float t, float a, string state, float can) Unl_Tile =
{
	local float hot, x, e, cell;
	local string sid;
	local vector c;
	sid = sprintf("unl_tile%g", id);
	sui_action_element(p, ss, sid, sui_noop, TRUE);
	hot = sui_is_hovered(sid);
	UK_Box(p, ss, ceil(uk_rad * 0.5), hot ? SUI_THEME_HOVER : SUI_THEME_WELL, hot ? tint * 0.6 + SUI_THEME_EDGE * 0.4 : SUI_THEME_EDGE, a);
	x = bound(0, t / 0.45, 1) - 1;
	e = max(0.01, 1 + 2.70158 * x * x * x + 1.70158 * x * x);      // Unl_Stage's
	cell = min(ss_x - uk_gap * 2, ss_y - ceil(uk_ts * 3.6));
	c = [p_x + ss_x * 0.5, p_y + uk_gap * 0.5 + cell * 0.5];
	Unl_Glow(c, cell * 0.62, tint, (hot ? 0.42 : 0.28) * a);
	Unl_Icon(id, c - [0.44, 0.42] * cell * e, cell * 0.88 * e, tint);
	x = p_x + ss_x * 0.5;
	UK_TextC([x, p_y + ss_y - ceil(uk_ts * 3)], uk_ts, UK_Fit(Unl_Can(id) ? strcat(Unl_ColourName(id), " can") : Unl_Name(id), ss_x - uk_gap, uk_ts), SUI_THEME_TEXT, a);
	UK_TextC([x, p_y + ss_y - ceil(uk_ts * 1.55)], uk_ts, state, (can && hot) ? SUI_THEME_ACCENT : SUI_THEME_MUTED, a);
	if (sui_is_released(sid))
		return can;
	return FALSE;
};

// The card for unl_group. `wear`: Unl_WearBits that a click on the tile can equip now; `worn`: those already on; `note`
// stands under the tiles while none is pointed at. -> 1 Accept all, 100 + id a tile that was clicked, 0 neither.
float(vector scr, float px, float colour, float wear, float worn, string note) Unl_GroupCard =
{
	local float t, a, n, cols, rows, w, h, tw, th, hsz, bw, bh, y, i, k, got, glass, full;
	local vector p;
	local string line, state;

	t = max(0, gettime(0) - unl_t0);
	a = min(1, t / 0.18);
	UK_Scale(px);
	glass = sui_style_glass;
	sui_style_glass = FALSE;
	Font_Set(ui_font_display);
	hsz = Font_Px(uk_tt * 1.5);
	Font_Set(ui_font_ui);

	n = Unl_Count(unl_group);
	cols = n <= 5 ? n : (n <= 8 ? ceil(n / 2) : (n <= 15 ? 5 : 6));
	rows = ceil(n / cols);
	tw = ceil(uk_t * 7);
	w = min(scr_x - 32, max(ceil(uk_t * 27), cols * (tw + uk_gap) - uk_gap + uk_pad * 2));
	tw = min(tw, floor((w - uk_pad * 2 + uk_gap) / cols) - uk_gap);
	bh = ceil(uk_ctlh * 1.15);
	h = uk_pad * 4 + hsz + uk_ts + uk_gap * 2 + uk_t + ceil(uk_pad * 1.2) + bh;     // all but the tiles
	th = min(ceil(uk_t * 7.4), floor((scr_y * 0.92 - h) / rows) - uk_gap);
	h = h + rows * (th + uk_gap) - uk_gap;
	p = [floor((scr_x - w) * 0.5), floor((scr_y - h) * 0.5 + (1 - a) * uk_pad)];

	sui_fill('0 0 0', scr, '0 0 0', 0.6 * a, 0);
	sui_style_panel(p, [w, h], uk_rad, a);
	UK_Fill(p + [uk_rad, 0], [w - uk_rad * 2, 2], 1, SUI_THEME_WARN, 0.85 * a);
	y = p_y + uk_pad;
	Font_Set(ui_font_display);
	UK_TextC([p_x + w * 0.5, y], hsz, sprintf("%g NEW ITEMS UNLOCKED", n), SUI_THEME_WARN, a);
	Font_Set(ui_font_ui);
	y = y + hsz + uk_gap * 2;

	got = k = 0;
	line = note;
	for (i = 1; i <= UNL_MAX; i = i + 1)
	{
		if (!Unl_Has(unl_group, i))
			continue;
		full = min(cols, n - floor(k / cols) * cols);       // a short last row is centred
		state = (worn & Unl_WearBit(i)) ? "Equipped" : ((wear & Unl_WearBit(i)) ? Unl_Action(i) : "");
		if (Unl_Tile(i, [p_x + floor((w - full * (tw + uk_gap) + uk_gap) * 0.5) + (k % cols) * (tw + uk_gap), y + floor(k / cols) * (th + uk_gap)],
		             [tw, th], Unl_Tint(i, colour), t - k * 0.05, a, state, (wear & Unl_WearBit(i)) != 0))
			got = 100 + i;
		if (sui_is_hovered(sprintf("unl_tile%g", i)))
			line = strcat(Unl_Name(i), ": ", Unl_Blurb(i));
		k = k + 1;
	}
	y = y + rows * (th + uk_gap) - uk_gap + uk_pad;
	UK_TextC([p_x + w * 0.5, y], uk_t, UK_Fit(line, w - uk_pad * 2, uk_t), SUI_THEME_DIM, a);
	y = y + uk_t + ceil(uk_pad * 1.2);

	bw = ceil(max(uk_t * 10, UK_TextW("Accept all", uk_t) + uk_t * 2));
	if (UK_ButtonEx("unl_accept", [p_x + floor((w - bw) * 0.5), y], [bw, bh], "Accept all", uk_t, UK_GO, TRUE, FALSE))
		got = 1;
	sui_set_default_kb_focus("unl_accept");
	y = y + bh + uk_pad;
	UK_Hint(UK_Hint(p_x + w - uk_pad, y, uk_ts, "Enter", "accept all"), y, uk_ts, "Esc", "close");
	sui_style_glass = glass;
	return got;
};
