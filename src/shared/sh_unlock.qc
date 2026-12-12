/*
  sh_unlock.qc -- P2287: the "new item unlocked" card, one copy for both VMs (menu: m_unlock.qc, game: cl_unlock.qc).

  ui_inv_seen, archived, one cvar for menu.dat and csprogs: the item ids already shown, ascending decimal words
  separated by spaces ("1 2 3"). Empty or unset is a first start: the starters 1 and 2 (everyone owns them) go in
  silently. An OWNED id that is not in it queues the card; Accept, Wear it or Esc adds it. Ids 1..UNL_MAX
  (surfd inventory.CATALOG). Each VM learns ownership its own way and calls Unl_Owned; nothing else queues.
*/
#define UNL_MAX 24
#define UNL_SND "christmas/unlock.ogg"
#define UNL_SND_BACKUP "ftesurf/board_bell.wav"     // ships (release.ps1); played while unlock.ogg is absent

string unl_pend;            // queued ids, ui_inv_seen's grammar
float unl_cur;              // the id on screen; 0 none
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

// An item this player owns, from whatever the VM was told. -> TRUE when that queued it.
float(float id) Unl_Owned =
{
	if (id < 1 || id > UNL_MAX || id != floor(id))
		return FALSE;
	if (id == unl_cur || Unl_Has(unl_pend, id) || Unl_Seen(id))
		return FALSE;
	Unl_PendSet(Unl_With(unl_pend, id, TRUE));
	return TRUE;
};

// The lowest queued id still unseen, or 0. Seen ones drop out: the other VM may have shown them.
float() Unl_Next =
{
	local float i;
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

string(float id) Unl_Name =
{
	if (id == 1) return "Ice aura";
	if (id == 2) return "Paper party crown";
	if (id == 3) return "Santa hat";
	return "New item";
};

string(float id) Unl_Blurb =
{
	if (id == 1) return "A cold blue glow around your surfer.";
	if (id == 2) return "A paper crown in your own party colour.";
	if (id == 3) return "A Christmas gift. Yours to keep, all year round.";
	return "It is waiting in your inventory.";
};

vector(float id, float colour) Unl_Tint =
{
	if (id == 1) return '0.4 0.83 1';
	if (id == 2) return sui_inventory_colour(colour);
	if (id == 3) return '1 0.3 0.32';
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
	if (unl_cur && !unl_preview)
		Unl_MarkSeen(unl_cur);
	print(sprintf("unlock: answered %g, ui_inv_seen \"%s\"\n", unl_cur, cvar_string("ui_inv_seen")));
	unl_cur = unl_preview = unl_chimed = 0;
	sui_set_default_kb_focus("");
};

// Off screen unanswered (a run started, another panel came up): back in the queue. -> the preview it was, or 0.
float() Unl_Yield =
{
	local float pv;
	pv = 0;
	if (unl_preview)
		pv = unl_cur;
	else if (unl_cur)
		Unl_PendSet(Unl_With(unl_pend, unl_cur, TRUE));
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
	print(sprintf("%s: item %g preview %g pending \"%s\" ui_inv_seen \"%s\"\n", cmd, unl_cur, unl_preview, unl_pend,
	              cvar_string("ui_inv_seen")));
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

// The item's inventory-grid icon (cl_inventory.qc Inv_Panel, m_stats.qc) in a `cell` box; a gift box for an id the
// grids do not draw yet.
void(float id, vector at, float cell, vector col) Unl_Icon =
{
	local float j, x;
	if (id == 1)
	{
		sui_roundbox(at + [cell * 0.28, cell * 0.18], [cell * 0.44, cell * 0.55], cell * 0.18, col, 0.85);
		sui_roundbox(at + [cell * 0.34, cell * 0.24], [cell * 0.32, cell * 0.43], cell * 0.12, SUI_THEME_WELL, 1);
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
	bw = ceil(max(uk_t * 8, UK_TextW("Wear it", uk_t) + uk_t * 2));
	x = p_x + floor((w - bw) * 0.5);
	if (canwear)
	{
		x = p_x + floor(w * 0.5 - bw - uk_gap);
		if (UK_ButtonEx("unl_wear", [x, y], [bw, bh], "Wear it", uk_t, UK_PLAIN, TRUE, FALSE))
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
