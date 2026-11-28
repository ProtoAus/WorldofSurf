# The UI kit (P1896)

`src/shared/sh_uikit.qc`, compiled into csprogs and menu.dat right after `sh_ui.qc`. One copy of each control
both VMs draw. The look is the in-game leaderboard's (Lex, 29 Nov: it "looks and feels much better" than the
old main-menu board). `cl_scores.qc`, `cl_profile.qc` and `m_board.qc` draw through it.

## Rules

- Colours: `SUI_THEME_*` only (sh_ui.qc). Pill text on a coloured fill is `UK_INK`.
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
| `UK_Chip(id, pos, sz, label, tsz, on)`, `UK_ChipW(label, tsz, pad)` | pill toggle/action |
| `UK_ModeChip(id, pos, sz, label, col, tsz, on)` | a mode lit in its own colour (`FS_ModeColour`) |
| `UK_SegWell(pos, sz)` + `UK_Seg(id, pos, sz, label, tsz, on)` | segmented tabs |
| `UK_Switch` / `UK_Switch3` | 2- and 3-way sliding switches |
| `UK_Button(id, pos, sz, label, tsz, primary)` | boxed button (dialogs) |
| `UK_Hint(xr, y, tsz, key, what)` | keycap hint, right to left |
| `UK_Rank(xr, rowy, d, rowh, cw, tsz, rank, a, plate)`, `UK_RankColour` | rank with podium plates |
| `UK_Tag(xr, yc, tsz, label, col)`, `UK_TagW` | coloured pill (groups) |
| `UK_RowBar`, `UK_Rule`, `UK_Caption` | row highlight, hairline, muted heading |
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

## Still local (move to the kit when next touched)

From the P1896 audit (29 Nov). Same widget, different copies:
- Buttons: `ui_button` (m_main), `MT_Button` (m_tournament), `Tour_Btn` (cl_tournament), `KC_Button`,
  `HE_Chip`, `ZoneEdit_Button`, `ZonePub_Button`, `ui_board_button`, `Mrow_Action`.
- Pills/chips: `ui_chip`, `ui_filter_chip` (radius 8, not a pill), `Gfx_Chip`, `Pl_BlockChip`, `KC_Chip`,
  `KC_KbChip`, `LineGraph_Chip`, `MT_Pill` = `Tour_Pill`.
- Segmented: `KC_Seg`, `MSet_Seg`, `Scores_ViewSwitch`'s and `KC_Header`'s wells.
- Sliders (4 looks): `MSet_Slider`, `KC_Slider`, `WPU_Slider`, `Av_Slider`. Progress bars (5): `MH_Progress`,
  `MUp_Bar`, m_maprows download bar, `ui_status_bar`, `Cmp_Bar`.
- Fields: `ui_field*`, `KC_FieldDraw`, `Rp_FieldBox` (FOCUS peach, not ACCENT), `Chat_DrawField`.
- Key hints/keycaps: `Results_Hint`, `Account_Cap`, `MU_HomeHint`, `MSet_Keycap`, `KC_Cap`, `HUD_Key`.
- Fit helpers: `ui_fit_text`, `MT_Fit`, `KC_Fit`, `Tour_HudFit`, `Chat_Fit` -> `UK_Fit`.
- The HUD box title bar (title, countdown, hairline) is copied 7 times: cl_vote, cl_prederr, cl_crash,
  cl_tasupload, cl_resume, cl_saveloc, cl_share. No shared close (X) button exists.
- `MStats_Badge` = `Inv_Badge`; `Account_Box` re-implements `sui_style_box` without transform or glass.
