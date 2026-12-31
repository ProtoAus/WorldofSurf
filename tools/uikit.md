# The UI kit (P1896)

`src/shared/sh_uikit.qc`, compiled into csprogs and menu.dat right after `sh_ui.qc`. One copy of each control
both VMs draw. The look is the in-game leaderboard's (Lex, 29 Nov: it "looks and feels much better" than the
old main-menu board). `cl_scores.qc`, `cl_profile.qc` and `m_board.qc` draw through it.

## Rules

P2414 playtest, superseding P1900's pills: **tabs and choices are text; underline the selected label**.
Keep the full hit area. Hover brightens text without moving the underline. Actions and fields use small
corners (`UK_ControlRadius`, 2–5 units), not half-circles. `UK_Label` still centres by ink (P1908).
Keep the animated knobs and round tracks on real switches (`UK_Switch`, `UK_Switch3`, `UK_Toggle`) and
the draggable WOS / Momentum / CS:S stops (`UK_Stops`). Main menu titles still use `MH_Tabs`.
`ui_gallery` (menu) and `hud_gallery` (in a map) draw every control by its own code, side by side.

- Colours: `SUI_THEME_*` only (sh_ui.qc). Button text on a coloured fill is `UK_INK`.
- One type size drives a panel: `UK_Scale(px)` sets the metrics below. The in-game board uses its
  hud_scale ladder (`Scores_Type`), the menu board `UK_Scale(16)`. Controls also take an explicit `tsz`.
- A control's own fill ignores menu glass (`UK_Fill`/`UK_Box`); panels and wells stay see-through. A modal
  (`UK_WindowBegin`) turns glass off while it draws, so a list over another list reads.
- Immediate mode inside `sui_begin`/`sui_end`; a clickable control returns TRUE on its release frame.
  Act on a click after the bracket when the action frees what the rows read (m_board.qc Mlb_Draw).

| metric | at px 16 (1080p) | from |
|---|---|---|
| `uk_t` / `uk_tm` | 16 / 16 | UI / mono face, `Font_Px(px)` |
| `uk_ts` | 12 | `Font_Px(max(px*0.75, 11))`: captions, column heads, chip text |
| `uk_tt` | 24 | title |
| `uk_pad` | 16 | panel padding |
| `uk_gap` | 6 | between strip controls |
| `uk_rowh` | 28 | list row |
| `uk_ctlh` | 31 | tabs, text field |
| `uk_chiph` | 24 | chip |
| `uk_rad` | 12 | panel corner |

## Controls

| call | what |
|---|---|
| `UK_Text/TextR/TextC(pos, sz, text, col, a)`, `UK_TextW`, `UK_Fit(s, w, sz)` | snapped text, right/centre aligned, width, cut with ".." |
| `UK_Label(pos, sz, label, tsz, col, a)` | a control's label, centred both ways, cut to fit |
| `UK_ChipEx(id, pos, sz, label, tsz, on, style, live, rad)`, `UK_Chip(...)`, `UK_ChipW` | compact boxed action or toggle; negative radius uses the shared corner limit |
| `UK_ChipLook(pos, sz, label, tsz, on, hot, held, a, rad)` | action styling for a control with its own hit handling |
| `UK_ButtonEx(id, pos, sz, label, tsz, style, enabled, selected)`, `UK_Button(...)` | the action box (MT_Button's): UK_PLAIN, UK_GO, UK_DANGER, UK_ACCENT, UK_QUIET |
| `UK_ChoiceLook(pos, sz, label, tsz, on, accent, ink, a)` | text and selection underline for custom targets such as the Settings rail |
| `UK_ModeChip(id, pos, sz, label, col, tsz, on)` | text with a mode-coloured underline (`FS_ModeColour`) |
| `UK_SegWell(pos, sz)` + `UK_Seg(id, pos, sz, label, tsz, on, live=TRUE)` | optional baseline and a text tab; `live=FALSE` disables interaction |
| `UK_Segs(id, pos, h, "a\|b\|c", n, on, tsz, pad)` + `UK_SegsW` | a whole segmented control; ids id0, id1, ... |
| `UK_Stops(id, pos, sz, "a\|b\|c", n, on, tsz)` | the board's dot stops (press or drag); -> the stop picked or -1 |
| `UK_Toggle(id, pos, h, label, tsz, on, live)` + `UK_ToggleW`, `UK_ToggleTrack` | on/off switch, label then track |
| `UK_Switch` / `UK_Switch3` | 2- and 3-way sliding switches |
| `UK_Slider(id, pos, sz, frac)` | a drag bar; -> the fraction picked while held, or -1 |
| `UK_Hint(xr, y, tsz, key, what)` | keycap hint, right to left |
| `UK_Keycap(x, ty, key, tsz, h, a)`, `UK_KeycapBox(pos, sz, key, tsz, a)` | the one outlined keycap; `UK_Keycap` puts the key on the line of words at `ty` |
| `UK_Rank(xr, rowy, d, rowh, cw, tsz, rank, a, plate)`, `UK_RankColour` | rank with podium plates |
| `UK_Tag(xr, yc, tsz, label, col)`, `UK_TagW` | coloured pill (groups) |
| `UK_RowBar`, `UK_Rule`, `UK_Caption` | row highlight, hairline, muted heading |
| `UK_Link(id, pos, sz, label, tsz, col, live, a)` | Friends and history table cells (P2407): left-aligned text, highlight and underline on hover, activate on click within the same cell. Inactive labels are not hit targets. |
| `UK_Face(pos, px, drawn, name)` | picture fallback: the name's letter on a disc |
| `UK_Tile(p, sz, big, note, small, tsz, hint, col)` | a figure tile |
| `UK_Icon(kind, at, px, col, a)` | vector icons: `UK_ICON_TROPHY`, `_FLAG`, `_BUG`, `_SIGNAL` |
| `UK_Empty(p, w, tsz, line, sub, col)` | what a list says instead of rows |
| `UK_WindowBegin(scr, p, sz, title, col)` / `UK_WindowTop()` / `UK_WindowEnd()` | modal panel template |

## A new panel, start to finish

```
void(vector scr) MyPanel_Draw =
{
	local vector p, sz;
	UK_Scale(16);
	sz = [min(scr_x - 48, 900), min(scr_y - 48, 600)];
	p = [floor((scr_x - sz_x) * 0.5), floor((scr_y - sz_y) * 0.5)];
	UK_WindowBegin(scr, p, sz, "My panel", SUI_THEME_TEXT);
	if (UK_Chip("my_close", [sz_x - uk_pad - 82, uk_pad], [82, uk_chiph], "close", uk_ts, FALSE)) my_open = FALSE;
	UK_SegWell([uk_pad, UK_WindowTop()], [330, uk_ctlh]);
	if (UK_Seg("my_t0", [uk_pad, UK_WindowTop()], [110, uk_ctlh], "One", uk_t, my_tab == 0)) my_tab = 0;
	...
	UK_Hint(sz_x - uk_pad, sz_y - uk_pad - uk_ts, uk_ts, "esc", "close");
	UK_WindowEnd();
};
```

## Pre-baking: what exists, and what fits a UI panel

- Rounded corners are baked once per radius (`_sui_rnd_make`); `sui_round_fixed` bakes a whole fixed box (one
  quad). The kit uses the per-radius path, so chips of any width cost 7 quads and no new textures.
- `cl_hudcache.qc` (hud_fps) bakes the HUD's pure panels into render targets and pastes them. It switches itself
  off while a cursor or menu is up, because hover and clicks change the pixels every frame: an interactive panel
  would re-bake every frame and gain nothing. Don't route kit panels through it.
- What the kit pre-bakes instead is the design: tokens set once a frame (`UK_Scale`), ready controls and the
  window template, so a new panel is assembly rather than another copy of a chip.

## On the kit since P1900

Action boxes: `ui_button`, `ui_board_button`, `MT_Button`, `Tour_Btn`, `KC_Button`, `ZoneEdit_Button`, `ZonePub_Button`.
Text choices: `ui_chip`, `ui_map_flag`. Actions: `HE_Chip` (its show/hide box stays a checkbox), `Pl_BlockChip` (danger).
Segments: `KC_Seg`, `MSet_Seg`, `Mrow_Switch`, and the wells of `Scores_ViewSwitch`, the board's Online/Local,
`KC_Header` and hud_player's pages. `KC_KbChip`'s key name is centred.

## On the kit since P1906

Keycaps: `UK_Hint` (both leaderboards' footers), `Results_Hint`, `Account_Cap`, `MSet_Keycap`.
Tabs: Settings' side rail (`MSet_Rail`: name and subtitle centred) and its narrow strip
(`MSet_Strip`: text tabs), and hud_gfx's tab column (still picked on the press).

## On the kit since P1908

Maps (P2425): `ui_maps_switches 0` (default) uses underlined `UK_Segs` and independent `UK_Seg` filters.
`ui_maps_switches 1` uses draggable `UK_Stops` and `UK_Toggle`. Measure with `ui_selector_w` / `ui_map_flag_w`
and draw with `ui_selector` / `ui_map_flag`; both use `UI_MAP_FILTER_FONT`. Filter IDs are the same in both
styles; the layout switch uses `cs_viewcards` / `cs_viewlist` for text and `cs_view0` / `cs_view1` for dots.

## Still local (move to the kit when next touched)

Kept apart on purpose: `KeyMenu_Row` (the save-lock and 7 other key menus: a row with a numbered keycap, not a
button), `KC_KbChip` (a key on the keyboard map), `TASOptUI_Cell` (a table cell), `ui_option` (main-menu
navigation), `LineGraph_Chip` (a toggle with a series dot), `ui_mode_switch` (Surf/Bhop knob switch),
`MT_Pill` = `Tour_Pill` (status tags), `Gfx_Chip` (hud_gfx, above).
Still to unify:
- `MSet_Seg`'s narrow stepper fallback (its value box), hud_gfx's other controls (steppers, value, close, footer: Lex's
  favourite, left un-outlined; offer before changing).
- Sliders (4 looks, to `UK_Slider`, P1943): `MSet_Slider`, `KC_Slider`, `WPU_Slider`, `Av_Slider`. Progress bars (5): `MH_Progress`,
  `MUp_Bar`, m_maprows download bar, `ui_status_bar`, `Cmp_Bar`.
- Fields: `ui_field*`, `KC_FieldDraw`, `Rp_FieldBox` (FOCUS peach, not ACCENT), `Chat_DrawField`.
- Keycaps still their own: `KC_Cap` (the keyboard map), `HUD_Key` (the input display), `KeyMenu_Row`'s state caps.
- Fit helpers: `ui_fit_text`, `MT_Fit`, `KC_Fit`, `Tour_HudFit`, `Chat_Fit` -> `UK_Fit`.
- The HUD box title bar (title, countdown, hairline) is copied 7 times: cl_vote, cl_prederr, cl_crash,
  cl_tasupload, cl_resume, cl_saveloc, cl_share. No shared close (X) button exists.
- `MStats_Badge` = `Inv_Badge`; `Account_Box` re-implements `sui_style_box` without transform or glass.
