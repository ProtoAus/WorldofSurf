// P2616. One presentation for replay viewers, no shared timeline or cursor.
// Each viewer owns its clock, seek and speed callbacks, markers and footer.
// Like SUI's hit list, these measurements are valid only in this draw bracket.
#define PLAYBAR_CLOSE 1
#define PLAYBAR_CAMERA 2

typedef struct {
	vector pos;
	float scale, small, tiny, pad, gap, w, h, bh;
	float y, sw, ratew, bw, th, kw;
} playbar_t;
playbar_t playbar;

float(float slider) PlayBar_Snap =
{
	if (slider > 0.47 && slider < 0.53) return 0.5;
	return slider;
};

float(float slider) PlayBar_Rate =
{
	if (slider <= 0.5) return 0.1 + (slider / 0.5) * 0.9;
	return 1 + ((slider - 0.5) / 0.5) * 3;
};

void(vector scr, float names) PlayBar_Layout =
{
	local float wsc, small, tiny, pad, gap, w, h, bh;
	wsc = min(bound(0.5, cvar("hud_watch_scale"), 4), scr_x / max(360, 325 * ui_cv_scale));
	Font_Set(ui_font_ui);
	small = Font_Px(8 * ui_cv_scale * wsc);
	tiny = Font_Px(7 * ui_cv_scale * wsc);
	pad = floor(WT_PAD * wsc);
	gap = floor(WT_GAP * wsc);
	bh = small + gap + 2;
	w = min(scr_x - 24, max(390 * wsc, small * 47));
	h = pad * 2 + bh + gap + (small + 4) + gap + tiny + 4;
	if (names) h += small;
	playbar.scale = wsc; playbar.small = small; playbar.tiny = tiny;
	playbar.pad = pad; playbar.gap = gap; playbar.bh = bh;
	playbar.w = w; playbar.h = h;
	playbar.pos = [floor((scr_x - w) * 0.5), 12];
	playbar.y = 12 + pad + bh + gap;
	// Always keep the speed slider a usable fraction of the actual width.
	playbar.sw = bound(80 * wsc, w * 0.22, 220 * wsc);
	playbar.ratew = UK_TextW("0.00x", tiny) + bh;
	playbar.bw = w - pad * 2 - playbar.sw - playbar.ratew - gap * 3;
	playbar.th = min(small, max(2, floor(6 * wsc)));
	playbar.kw = max(2, floor(4 * wsc));
	sui_style_panel(playbar.pos, [w, h], 8 * wsc, 0.98);
};

// The fixed width buttons and clock never shift to accommodate a long name.
float(string title, string clock, string owner, string mark, string note, string camera, float paused) PlayBar_Header =
{
	local vector p;
	local float x, y, bx, bw, small, tiny, pad, gap, bh, action;
	p = playbar.pos; small = playbar.small; tiny = playbar.tiny;
	pad = playbar.pad; gap = playbar.gap; bh = playbar.bh;
	action = 0; y = p_y + pad; x = p_x + pad;
	bx = p_x + playbar.w - pad - bh;
	if (UK_ButtonEx("wt_x", [bx, y], [bh, bh], "X", tiny, UK_PLAIN, TRUE, FALSE)) return PLAYBAR_CLOSE;
	bw = UK_TextW("Third person", tiny) + bh;
	if (UK_ButtonEx("wt_camera", [x, y], [bw, bh], camera, tiny, UK_ACCENT, TRUE, FALSE)) action = PLAYBAR_CAMERA;
	x += bw + pad;
	if (paused)
	{
		bw = UK_TextW("Paused", tiny);
		bx -= bw + gap;
		UK_Label([bx, y], [bw, bh], "Paused", tiny, SUI_THEME_WARN, 1);
	}
	if (strlen(note))
	{
		bw = UK_TextW(note, tiny);
		if (bx - x > bw + 2 * gap + small * 5)
		{
			bx -= bw + gap;
			UK_Label([bx, y], [bw, bh], note, tiny, SUI_THEME_GOOD, 1);
		}
	}
	Font_Set(ui_font_mono);
	bw = min(bx - x - gap, UK_TextW(clock, small));
	if (bw > small) UK_Label([x, y], [bw, bh], clock, small, SUI_THEME_TEXT, 1);
	Font_Set(ui_font_ui);
	x += bw + pad;
	bw = bx - gap - x - small - 4;
	if (bw > small * 2)
	{
		Profile_Face([x, y + (bh - small) * 0.5], small, mark, strlen(mark) > 0, owner);
		UK_Text([x + small + 4, y + (bh - small) * 0.5], small, UK_Fit(title, bw, small), SUI_THEME_DIM, 1);
	}
	return action;
};

void(float fraction) PlayBar_Track =
{
	local float th;
	local vector at;
	th = playbar.th;
	at = playbar.pos; at_x += playbar.pad; at_y = playbar.y + (playbar.small + 4 - th) * 0.5;
	sui_roundbox(at, [playbar.bw, th], th * 0.5, SUI_THEME_WELL, 1);
	if (fraction > 0) sui_roundbox(at, [playbar.bw * fraction, th], th * 0.5, SUI_THEME_ACCENT, 1);
};

// P2615: both handles share one pixel-sized mask. Only bake the shape.
void(vector pos, vector size, vector col) PlayBar_Knob =
{
	sui_transform_box(pos, size);
	sui_round_fixed(pos, size, size_x * 0.5, col, 1);
};

// Draw the handle over each viewer's own timeline marks, never under them.
void(float fraction, void(float f) seek, float slider, float rate, void(float f) speed) PlayBar_Sliders =
{
	local vector p;
	local float x, y, bw, sw, th, kw, h, xs;
	p = playbar.pos; x = p_x + playbar.pad; y = playbar.y;
	bw = playbar.bw; sw = playbar.sw; th = playbar.th; kw = playbar.kw; h = playbar.small + 4;
	PlayBar_Knob([x + bound(0, bw * fraction, bw) - kw * 0.5, y], [kw, h], SUI_THEME_TEXT);
	sui_slidercontrol("wt_scrub", [x, y], [bw, h], [0, 1, 0], fraction, seek);
	xs = p_x + playbar.w - playbar.pad - sw;
	if (UK_ButtonEx("wt_normal", [xs - playbar.gap - playbar.ratew, y], [playbar.ratew, h], sprintf("%.2fx", rate),
	                playbar.tiny, UK_PLAIN, TRUE, rate != 1))
	{
		slider = 0.5;
		speed(slider);
	}
	sui_roundbox([xs, y + (h - th) * 0.5], [sw, th], th * 0.5, SUI_THEME_WELL, 1);
	sui_fill([xs + sw * 0.5 - kw * 0.25, y + 1], [kw * 0.5, h - 2], SUI_THEME_MUTED, 1, 0);
	PlayBar_Knob([xs + sw * slider - kw * 0.5, y], [kw, h], SUI_THEME_ACCENT2);
	sui_slidercontrol("wt_speed", [xs, y], [sw, h], [0, 1, 0], slider, speed);
};
