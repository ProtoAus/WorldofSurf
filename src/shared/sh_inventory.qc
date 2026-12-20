/* Personal placement, never ownership. Both VMs read the same archived layout:
   32 pack cells then 32 reserve cells, '.' empty, A..X permanent catalogue IDs.
   New items fill unused pack cells; changing the layout never sends an equip. */
#define GRID_PAGE 16
#define GRID_SIDE 32
#define GRID_CELLS 64
#define GRID_CODES ".ABCDEFGHIJKLMNOPQRSTUVWX"
float grid_slot[GRID_CELLS], grid_owned[UNL_MAX + 1], grid_on[UNL_MAX + 1];
float grid_page[2], grid_open, grid_colour;
float grid_drag, grid_from, grid_hover, grid_since;

void() Grid_Reset =
{
	grid_open = grid_drag = grid_hover = 0;
	grid_page[0] = grid_page[1] = 0;
};

void(float mine) Grid_Load =
{
	local string layout;
	local float i, item, seen, bit, next;
	layout = mine ? cvar_string("ui_inv_layout") : "";
	seen = next = 0;
	for (i = 0; i < GRID_CELLS; i += 1)
	{
		grid_slot[i] = 0;
		if (i >= strlen(layout)) continue;
		item = str2chr(layout, i) - 64;
		if (item < 1 || item > ITEM_LAST) continue;
		bit = pow(2, item - 1);
		if (seen & bit) continue;
		seen = seen | bit;
		grid_slot[i] = item;
	}
	for (i = 0; i < ITEM_LAST; i += 1)
	{
		item = Unl_GridItem(i);
		if (seen & pow(2, item - 1)) continue;
		while (grid_slot[next]) next += 1;
		grid_slot[next] = item;
	}
};

void(float src, float dst) Grid_Move =
{
	local float i, item, swapitem;
	local string layout;
	item = grid_slot[src];
	swapitem = grid_slot[dst];
	if (!grid_owned[item] || src == dst) return;
	// Returning gear mustn't silently bank a future unlock or its milestone.
	if (src >= GRID_SIDE && dst < GRID_SIDE && swapitem && !grid_owned[swapitem])
	{
		for (i = 0; i < GRID_SIDE; i += 1)
			if (!grid_slot[i]) break;
		if (i == GRID_SIDE) return;
		grid_slot[i] = swapitem;
		swapitem = 0;
	}
	grid_slot[src] = swapitem;
	grid_slot[dst] = item;
	layout = "";
	for (i = 0; i < GRID_CELLS; i += 1)
		layout = strcat(layout, substring(GRID_CODES, grid_slot[i], 1));
	cvar_set("ui_inv_layout", layout);
	localcmd(sprintf("seta ui_inv_layout %s\n", layout));
};

void(vector owned, vector worn, float colour, float rewards, float can, float house, float dunce) Grid_Data =
{
	local float i;
	grid_colour = colour;
	grid_owned[1] = owned_x; grid_owned[2] = owned_y; grid_owned[3] = owned_z;
	grid_on[1] = worn_x; grid_on[2] = worn_y; grid_on[3] = worn_z;
	for (i = CAN_RED; i <= ITEM_LAST; i += 1)
	{
		grid_owned[i] = rewards & Unl_Bit(i);
		grid_on[i] = (i == DUNCE_CAP) ? dunce : ((i == BETA_HOUSE) ? house : (can == i));
	}
};

void(vector at, float cell, float ts, float on) Grid_Badge =
{
	local string s;
	local float bh, width;
	s = on ? "ON" : "OWNED";
	bh = ceil(ts * 1.5);
	width = UK_TextW(s, ts) + ts;
	if (width > cell - 6 || bh > cell * 0.45)
	{
		if (on) sui_roundbox(at + [3, cell - 7], [cell - 6, 4], 2, SUI_THEME_GOOD, 1);
		return;
	}
	at = at + [3, cell - bh - 3];
	sui_roundbox(at, [width, bh], bh * 0.5, on ? SUI_THEME_GOOD_BG : SUI_THEME_CHIP, 0.92);
	UK_Text(at + [ts * 0.5, (bh - ts) * 0.5], ts, s, on ? SUI_THEME_GOOD : SUI_THEME_DIM, 1);
};

// Hover a page number while carrying an item to move it across pages.
void(vector p, float w, float ts, float side) Grid_Header =
{
	local float i, tab, hover;
	local vector at, sz;
	local string id;
	UK_Text(p + [0, ts * 0.45], ts, side ? "BANK" : "INVENTORY", SUI_THEME_TEXT, 1);
	sz = [ts * 2.4, ts * 1.9];
	for (i = 0; i < GRID_SIDE / GRID_PAGE; i += 1)
	{
		tab = 1 + side * (GRID_SIDE / GRID_PAGE) + i;
		at = p + [w - (GRID_SIDE / GRID_PAGE - i) * (sz_x + 3), 0];
		id = sprintf("inv_page%g", tab);
		if (UK_Chip(id, at, sz, ftos(i + 1), ts, grid_page[side] == i)) grid_page[side] = i;
		hover = (grid_drag && is_2dpoint_in_bbox(_cursor_position, at + sui_current_frame_pos(), sz));
		if (hover)
		{
			if (grid_hover != tab) { grid_hover = tab; grid_since = gettime(0); }
			if (gettime(0) - grid_since > 0.35) grid_page[side] = i;
		}
		else if (grid_hover == tab) grid_hover = 0;
	}
};

// Returns the clicked item, never a drag source or destination. A drag can
// start and finish between frames: SUI keeps the original hold ID on release.
float(vector p, float width, float available, float ts, float mine, float ready, float milestones, string note) Grid_Panel =
{
	local float gap, cell, height, rows, side, i, slot, item, owned, on, src, dst, clicked, moving, banked;
	local vector at, mouse, top, square;
	local string id, label;
	Grid_Load(mine);
	if (!mine || !ready) grid_drag = grid_open = grid_hover = 0;
	rows = grid_open ? 2 : 1;
	gap = max(3, floor(ts * 0.35));
	cell = floor(min((width - gap * 5) / 4, (available - ts * (4.8 + rows * 2.3) - gap * (2 + rows * 3)) / (rows * 4)));
	cell = max(8, cell);
	height = rows * (ts * 2.3 + cell * 4 + gap * 3) + ts * 4.8 + 2 * gap;
	p_y = max(4, min(p_y, available + 4 - height));
	sui_style_panel(p, [width, height], ts * 0.75, 0.98);
	top = p + [gap, gap];
	mouse = _cursor_position - sui_current_frame_pos();
	square = [cell, cell];
	clicked = 0;
	src = dst = -1;
	moving = (_sui_hold_mouse && vlen(_cursor_position - _cursor_click) > max(4, cell * 0.09));
	if (grid_drag && (!grid_owned[grid_drag] || grid_slot[grid_from] != grid_drag)) grid_drag = 0;
	for (side = 0; side < rows; side += 1)
	{
		Grid_Header(top, width - gap * 2, ts, side);
		top_y += ts * 2.3;
		for (i = 0; i < GRID_PAGE; i += 1)
		{
			slot = side * GRID_SIDE + grid_page[side] * GRID_PAGE + i;
			item = grid_slot[slot];
			owned = grid_owned[item]; on = grid_on[item];
			at = [p_x + floor((width - 4 * cell - 3 * gap) / 2) + (i % 4) * (cell + gap), top_y + floor(i / 4) * (cell + gap)];
			if (is_2dpoint_in_bbox(mouse, at, square)) dst = slot;
			sui_roundbox(at, square, 4, (grid_drag && dst == slot) ? SUI_THEME_ACCENT : ((owned && on) ? SUI_THEME_SELECTED : SUI_THEME_WELL), 1);
			if (!owned && (side || !milestones || item < CAN_RED || (item > CAN_LAST && item != WOODEN_STICK && item != BASEBALL_BAT))) continue;
			id = sprintf("inv_slot%g", slot);
			sui_action_element(at, square, id, sui_noop);
			Unl_Icon(item, at, cell, Unl_Tint(item, grid_colour));
			if (!owned)
			{
				sui_roundbox(at, square, 4, SUI_THEME_WELL, 0.68);
				if (UK_TextW(Unl_Milestone(item), ts) <= cell - 6)
					UK_Text(at + [3, cell - ts - 3], ts, Unl_Milestone(item), SUI_THEME_DIM, 1);
				if (!grid_drag) sui_tooltip_for(id, strcat(Unl_Name(item), "  /  ", Unl_Source(item)), 2);
				continue;
			}
			Grid_Badge(at, cell, Font_Px(ts * 0.8), on);
			if (mine && ready && !grid_drag && (sui_is_held(id) || sui_is_released(id)))
			{
				if (moving) { grid_drag = item; grid_from = slot; }
				else if (sui_is_released(id) && sui_is_clicked(id)) clicked = item;
			}
			if (grid_drag == item) sui_roundbox(at, square, 4, SUI_THEME_WELL, 0.7);
			if (!grid_drag)
			{
				label = strcat(Unl_Name(item), on ? ": equipped" : ": owned");
				if (Unl_Prop(item) && mine) label = sprintf("%s: type %s in a lobby", Unl_Name(item), Unl_Command(item));
#ifndef MENU
				if (Unl_Prop(item) && mine && ready) label = strcat(Unl_Name(item), ": click to draw");
#endif
				if (mine && ready) label = strcat(label, " / drag to move");
				sui_tooltip_for(id, label, 2);
			}
		}
		top_y += cell * 4 + gap * 3;
		if (!side && mine && ready)
		{
			banked = 0;
			for (i = GRID_SIDE; i < GRID_CELLS; i += 1)
				if (grid_owned[grid_slot[i]]) banked += 1;
			label = sprintf("%s bank (%g)", grid_open ? "Hide" : "Show", banked);
			if (UK_Chip("inv_bank", top + [0, ts * 0.3], [width - 2 * gap, ts * 1.9], label, ts, grid_open)) grid_open = !grid_open;
			top_y += ts * 2.6;
		}
	}
	if (grid_drag)
	{
		src = grid_from;
		id = sprintf("inv_slot%g", src);
		if (sui_is_held(id))
		{
			at = mouse - square * 0.5;
			Unl_Icon(grid_drag, at, cell, Unl_Tint(grid_drag, grid_colour));
			note = "Hover page number to switch";
		}
		else
		{
			if (sui_is_released(id) && dst >= 0) Grid_Move(src, dst);
			grid_drag = grid_hover = 0;
		}
	}
	UK_Text(top + [0, ts * 0.45], ts, UK_Fit(note, width - gap * 2, ts), SUI_THEME_MUTED, 1);
	return clicked;
};
