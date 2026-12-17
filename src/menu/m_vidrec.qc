/*
  P1747: record the open replay as a video. The window picks the size, frame rate, supersampling, motion blur, HUD and
  quality; Record sets the capture cvars (saving what they were), has the replay rewound (CSQC's vidrec_cs, cl_vidrec.qc),
  starts `capture` -- the menu's to run, never a server's -- and stops it when the replay says it has ended, then puts
  every setting back. The engine steps the game by exactly one video frame a frame (capturefixed) and pipes the frames
  to ffmpeg (capturedriver ffmpeg), which scales a supersampled render down and, for motion blur, averages subframes:
  a real shutter over the frame's own time, not the old frame blended into the new one.
*/
#define MVR_NSAVE 30
#define MVR_CUSTOM 3
#define MVR_MAXSUB 64
#define MVR_HUD_SHOWN 1
#define MVR_HUD_SPEED 2
string mvr_names[MVR_NSAVE] = {"capturedriver", "capturecodec", "capturerate", "capturefixed", "capturedemowidth",
	"capturedemoheight", "capture_outwidth", "capture_outheight", "capture_outrate", "capture_blurframes", "capture_codec",
	"capture_crf", "capturesound", "hl2_water", "hl2_refract", "r_capturerate", "r_capturehalfrate", "r_capturestagger",
	"r_watertargetsize", "r_refractreflect_scale", "r_waterforcereflectentities", "hl2_water_lod", "show_fps",
	"hud_watch_skipidle", "hud_watch_skipfail", "cl_idlefps", "vid_conautoscale", "con_notifylines", "net_graph",
	"capture_hidehud"};
string mvr_saved[MVR_NSAVE];
float mvr_inited, mvr_back, mvr_wasopen;
float mvr_res, mvr_fps, mvr_ss, mvr_blur, mvr_hud, mvr_maxq, mvr_codec;
float mvr_samples, mvr_shutter;
float mvr_fails;                    // P2272: 0 keep failed attempts, 1 skip them, -1 as the replay bar's "successful only"
float mvr_rowx;                     // MVR_Row: x past its last chip
float mvr_state, mvr_t0;            // 0 idle, 1 settings applied, 2 rewinding, 3 recording, 4 finishing, 5 done
float mvr_ff;                       // this recording went to ffmpeg (not PNG frames)
float mvr_seenenc;                  // capture_ffmpeg_last has said "encoding <this recording>"
float mvr_takehud;                  // HUD choice for the current take, not the next one
#define MVR_RESTORE "data/vidrec_restore.txt"   // the saved settings while a recording runs: a quit or crash leaves them
vector mvr_screen;                  // the menu's size, which vid_conautoscale 1 makes the window's pixels
string mvr_out, mvr_note;

string(string old, string v) MVR_Keep =
{
	local string c;
	c = strzone(v);
	if (old != "") strunzone(old);
	return c;
};

void() MVR_Init =
{
	if (mvr_inited) return;
	mvr_inited = TRUE;
	mvr_res = 1; mvr_fps = 1; mvr_ss = 1; mvr_hud = 0; mvr_maxq = TRUE;    // 1080p60, 2x supersampled, clean, max water
	mvr_samples = 16; mvr_shutter = 50;
	mvr_fails = -1;
	mvr_out = ""; mvr_note = "";
	registercvar("ui_vidrec_open", "0", 0);
};

float() MVR_Fps = { return (mvr_fps == 0) ? 30 : (mvr_fps == 1) ? 60 : 120; };
// the video's size: the window's own, or a standard 16:9 height
vector() MVR_Out =
{
	local vector v;
	if (mvr_res == 0)
	{
		v = mvr_screen * max(1, cvar("vid_conautoscale"));
		if (v_x < 320) v = '1920 1080 0';
		return [floor(v_x / 2) * 2, floor(v_y / 2) * 2, 0];
	}
	if (mvr_res == 1) return '1920 1080 0';
	if (mvr_res == 2) return '2560 1440 0';
	return '3840 2160 0';
};
float() MVR_SS = { return (mvr_ss == 0) ? 1 : (mvr_ss == 1) ? 2 : 4; };
float(float v) MVR_Whole = { return floor(v + 0.5); };
float() MVR_MaxSub =
{
	local float rate;
	rate = cvar_type("capture_maxrate") ? cvar("capture_maxrate") : 1000;
	return min(MVR_MAXSUB, floor(rate / MVR_Fps()));
};
float(float ff) MVR_Sub =
{
	// PNG fallback has no temporal filter or output-rate conversion.
	if (!ff || !mvr_blur) return 1;
	return min(MVR_MaxSub(), (mvr_blur == MVR_CUSTOM) ? mvr_samples : (mvr_blur == 1) ? 8 : 16);
};
float(float sub) MVR_Blend =
{
	local float shutter;
	if (sub <= 1) return 0;
	shutter = (mvr_blur == MVR_CUSTOM) ? mvr_shutter : (mvr_blur == 1) ? 25 : 50;
	return bound(1, MVR_Whole(sub * shutter / 100), sub);
};
// the replay bar's switch is two cvars (cl_watch.qc's chip); only hud_watch_skipfail skips
float() MVR_SkipFails =
{
	if (mvr_fails >= 0) return mvr_fails;
	return (cvar("hud_watch_skipfail") || !cvar("hud_watch_path_fails"));
};
string(float secs) MVR_Clock = { return sprintf("%g:%s", floor(secs / 60), substring(ftos(100 + floor(secs - floor(secs / 60) * 60)), 1, 2)); };
string() MVR_Codec = { return (mvr_codec == 1) ? "h264_nvenc" : (mvr_codec == 2) ? "hevc" : (mvr_codec == 3) ? "av1" : "h264"; };
float() MVR_Busy = { return mvr_state >= 1 && mvr_state <= 4; };

// The settings a recording changes, kept in memory and in MVR_RESTORE: the engine saves config.cfg on a quit before the
// menu shuts down, so only the next start (MVR_Recover) can put back what a quit or a crash left.
void() MVR_Save =
{
	local float i, fh;
	for (i = 0; i < MVR_NSAVE; i = i + 1)
		mvr_saved[i] = MVR_Keep(mvr_saved[i], cvar_type(mvr_names[i]) ? cvar_string(mvr_names[i]) : "\x01");
	fh = fopen(MVR_RESTORE, FILE_WRITE);
	if (fh < 0) return;
	for (i = 0; i < MVR_NSAVE; i = i + 1)
		if (mvr_saved[i] != "\x01" && strstrofs(mvr_saved[i], "\n") < 0 && strstrofs(mvr_saved[i], "\t") < 0)
			fputs(fh, strcat(mvr_names[i], "\t", mvr_saved[i], "\n"));
	fclose(fh);
};
void() MVR_Forget =
{
	local float fh;
	fh = fopen(MVR_RESTORE, FILE_WRITE);
	if (fh >= 0) fclose(fh);
};
void() MVR_Restore =
{
	local float i;
	for (i = 0; i < MVR_NSAVE; i = i + 1)
		if (mvr_saved[i] != "\x01" && mvr_saved[i] != "")
			cvar_set(mvr_names[i], mvr_saved[i]);
		else if (mvr_saved[i] == "" && cvar_type(mvr_names[i]))
			cvar_set(mvr_names[i], "");
	MVR_Forget();
};
// m_init: a recording that did not finish (a quit, a crash) left its settings in config.cfg; the file has the old ones
void() MVR_Recover =
{
	local float fh, n, i, ok, put;
	local string ln, name;
	fh = fopen(MVR_RESTORE, FILE_READ);
	if (fh < 0) return;
	put = 0;
	while ((ln = fgets(fh)) != "")
	{
		i = strstrofs(ln, "\t");
		if (i <= 0) continue;
		name = substring(ln, 0, i);
		ok = FALSE;
		for (n = 0; n < MVR_NSAVE; n = n + 1)
			if (name == mvr_names[n]) ok = TRUE;     // only the names a recording sets, whatever the file says
		if (ok) { cvar_set(name, substring(ln, i + 1, -1)); put = put + 1; }
	}
	fclose(fh);
	if (put > 0) print(sprintf("vidrec: put back %g settings an unfinished recording had changed\n", put));
	MVR_Forget();
};

void(string s) MVR_Fail =
{
	if (mvr_state >= 1 && mvr_state <= 3)
	{
		if (mvr_state == 3) localcmd_local("capturestop\n");
		localcmd("vidrec_cs done\n");
		MVR_Restore();
	}
	mvr_state = 5;
	mvr_seenenc = FALSE;
	mvr_note = MVR_Keep(mvr_note, s);
	print(sprintf("vidrec: %s\n", s));
};

string(string s) MVR_SafeName =
{
	local float i, c;
	if (strlen(s) < 1 || strlen(s) > 64) return "replay";
	for (i = 0; i < strlen(s); i = i + 1)
	{
		c = str2chr(s, i);
		if (!((c >= 97 && c <= 122) || (c >= 65 && c <= 90) || (c >= 48 && c <= 57) || c == 95 || c == 45 || c == 46))
			return "replay";
	}
	return strtolower(s);
};

void() MVR_Start =
{
	local vector out, rnd;
	local float ss, sub, blend, ff;
	local string map;
	if (clientstate() != 2 || cvar_string("vidrec_replay") == "") { mvr_note = MVR_Keep(mvr_note, "Open a replay first."); return; }
	if (!cvar_type("capturefixed")) { mvr_note = MVR_Keep(mvr_note, "This game is too old to record videos: update it."); return; }
	ff = (cvar_string("capture_ffmpeg") != "");
	mvr_ff = ff;
	mvr_takehud = mvr_hud;
	out = MVR_Out();
	ss = MVR_SS();
	rnd = out * ss;
	if (rnd_x > 8192 || rnd_y > 8192) { ss = 2; rnd = out * 2; }       // a GL framebuffer's practical edge
	sub = MVR_Sub(ff);
	blend = MVR_Blend(sub);
	tokenize(cvar_string("vidrec_replay"));
	// vidrec_replay is another VM's (any server's CSQC can set it): only a plain name goes into the capture
	// command the menu runs at local trust, or a crafted one would add commands after the quotes
	map = MVR_SafeName(argv(0));
	mvr_out = MVR_Keep(mvr_out, sprintf("videos/%s_%s%s", map, strftime(FALSE, "%Y%m%d-%H%M%S"), ff ? ".mp4" : ""));
	MVR_Save();
	cvar_set("capturedriver", ff ? "ffmpeg" : "raw");
	cvar_set("capturecodec", "png");
	cvar_set("capturefixed", "1");
	cvar_set("capturerate", ftos(MVR_Fps() * sub));
	cvar_set("capture_outrate", (sub > 1) ? ftos(MVR_Fps()) : "0");
	cvar_set("capture_blurframes", ftos(blend));
	cvar_set("capturedemowidth", ftos(rnd_x));
	cvar_set("capturedemoheight", ftos(rnd_y));
	cvar_set("capture_outwidth", ftos(out_x));
	cvar_set("capture_outheight", ftos(out_y));
	cvar_set("capture_codec", MVR_Codec());
	cvar_set("capture_crf", (mvr_codec == 1) ? "19" : (mvr_codec == 3) ? "28" : "16");
	cvar_set("capturesound", "1");
	cvar_set("show_fps", "0");
	cvar_set("hud_watch_skipidle", "0");
	cvar_set("hud_watch_skipfail", MVR_SkipFails() ? "1" : "0");
	cvar_set("cl_idlefps", "0");
	// the HUD laid out as it is on this screen: a supersampled (or bigger than the window) render scales 2D up to match
	if (mvr_takehud && mvr_screen_x >= 320)
		cvar_set("vid_conautoscale", ftos(max(1, rint(rnd_x / mvr_screen_x * 4) / 4)));
	if (cvar_type("capture_hidehud"))
		cvar_set("capture_hidehud", mvr_takehud == MVR_HUD_SHOWN ? "0" : "1");
	if (mvr_takehud != MVR_HUD_SHOWN)
	{
		cvar_set("con_notifylines", "0");
		// The engine draws its graph even when CSQC skips the HUD.
		if (cvar_type("net_graph")) cvar_set("net_graph", "0");
	}
	if (mvr_maxq)
	{	// every reflection and refraction at full size, redrawn each frame (their usual rate is 60 a second)
		cvar_set("hl2_water", "2");
		cvar_set("hl2_refract", "1");
		cvar_set("r_capturerate", "0");
		cvar_set("r_capturehalfrate", "0");
		cvar_set("r_capturestagger", "0");
		cvar_set("r_watertargetsize", "0");
		cvar_set("r_refractreflect_scale", "1");
		cvar_set("r_waterforcereflectentities", "1");
		cvar_set("hl2_water_lod", "0");
	}
	mvr_state = 1;
	mvr_t0 = gettime(0);
	mvr_note = MVR_Keep(mvr_note, sprintf("Recording %s ...", mvr_out));
	menu_screen = (mvr_back == SCREEN_VIDREC) ? SCREEN_MAIN : mvr_back;   // ESC later opens the menu, not this
	print(sprintf("vidrec: %s, rendered %gx%g, %g fps%s, %s%s\n", mvr_out, rnd_x, rnd_y, MVR_Fps(),
		(sub > 1) ? sprintf(" (%g subframes, %g blended)", sub, blend) : "", ff ? MVR_Codec() : "PNG frames",
		MVR_SkipFails() ? ", failed attempts skipped" : ""));
	m_close();                      // a menu over the game pauses the capture
};

// Every frame, menu open or not (m_draw's top): the steps of a recording
void() MVR_Frame =
{
	local string last;
	if (!mvr_inited) MVR_Init();
	if (cvar("ui_vidrec_open"))
	{
		cvar_set("ui_vidrec_open", "0");
		if (clientstate() == 2)
		{
			MVR_Open();
			m_open();
		}
	}
	if (!MVR_Busy()) return;
	// the menu opened over a recording (ESC, a disconnect prompt...): its window, with Stop, rather than the main menu
	if (menu_active && clientstate() == 2 && menu_screen == SCREEN_MAIN)
	{
		mvr_back = SCREEN_MAIN;
		mvr_wasopen = FALSE;
		menu_screen = SCREEN_VIDREC;
	}
	if (clientstate() != 2 && mvr_state <= 3) { MVR_Fail("The game left the map; the video stopped."); return; }
	if (mvr_state == 1 && gettime(0) - mvr_t0 > 0.75)
	{	// the settings had their shader reloads; now the replay goes back to its start
		cvar_set("vidrec_ready", "0");
		localcmd(sprintf("vidrec_cs prep %g\n", mvr_takehud));
		mvr_state = 2;
		mvr_t0 = gettime(0);
	}
	else if (mvr_state == 2)
	{
		if (cvar("vidrec_ready") == 1)
		{
			localcmd_local(sprintf("capture \"%s\"\n", mvr_out));
			localcmd("vidrec_cs go\n");
			mvr_state = 3;
			mvr_t0 = gettime(0);
			mvr_seenenc = FALSE;
		}
		else if (cvar("vidrec_ready") < 0 || gettime(0) - mvr_t0 > 5)
			MVR_Fail("No replay is open.");
	}
	else if (mvr_state == 3 && mvr_ff && !mvr_seenenc && cvar_string("capture_ffmpeg_last") == strcat("encoding ", mvr_out))
		mvr_seenenc = TRUE;         // latched: another recording's late "saved" later must not stop this one
	else if (mvr_state == 3 && mvr_ff && cvar_string("capture_ffmpeg_last") == sprintf("failed %s (ffmpeg would not start)", substring(mvr_out, 7, -1)))
		MVR_Fail("ffmpeg would not start (see the console).");
	else if (mvr_state == 3 && mvr_ff && !mvr_seenenc && gettime(0) - mvr_t0 > 3)
		MVR_Fail("The capture did not start (see the console).");
	else if (mvr_state == 3 && (cvar("vidrec_end") == 1 || cvar_string("vidrec_replay") == ""))
	{
		localcmd_local("capturestop\n");
		localcmd("vidrec_cs done\n");
		MVR_Restore();
		mvr_state = 4;
		mvr_t0 = gettime(0);
	}
	else if (mvr_state == 4)
	{
		last = cvar_string("capture_ffmpeg_last");
		if (!mvr_ff)
		{
			mvr_state = 5;
			mvr_note = MVR_Keep(mvr_note, sprintf("Saved PNG frames and the audio in %s/ in your game folder.", mvr_out));
			return;
		}
		if (strstrofs(last, substring(mvr_out, 7, -1)) < 0)     // another recording's word: not this one's yet
			last = "";
		if (substring(last, 0, 6) == "saved " || substring(last, 0, 7) == "failed ")
		{
			mvr_state = 5;
			mvr_note = MVR_Keep(mvr_note, (substring(last, 0, 6) == "saved ")
				? sprintf("Saved %s in your game folder (%s).", mvr_out, substring(last, 6, -1)) : sprintf("The video %s", last));
			print(sprintf("vidrec: %s\n", mvr_note));
		}
		else if (gettime(0) - mvr_t0 > 600)
		{
			mvr_state = 5;
			mvr_note = MVR_Keep(mvr_note, "ffmpeg is still finishing the video; it will be in videos/ when it is done.");
		}
	}
};

void() MVR_Open =
{
	MVR_Init();
	if (menu_screen != SCREEN_VIDREC) { mvr_back = menu_screen; mvr_wasopen = menu_active; }
	menu_screen = SCREEN_VIDREC;
};
void() MVR_Close =
{
	menu_screen = (mvr_back == SCREEN_VIDREC) ? SCREEN_MAIN : mvr_back;
	if (clientstate() == 2 && !mvr_wasopen) m_close();     // opened over the game: back to it
};
// the menu going away (quit, menu_restart) mid-recording: stop and put the settings back, or config.cfg keeps them
void() MVR_Shutdown =
{
	if (mvr_state >= 1 && mvr_state <= 3)
	{
		if (mvr_state == 3) localcmd_local("capturestop\n");
		localcmd("vidrec_cs done\n");
		MVR_Restore();
		mvr_state = 0;
	}
};

// one labelled row of chips; returns the chosen index
float(vector p, string label, string id, string opts, float cur) MVR_Row =
{
	local float n, i, x;
	local string rid;
	sui_text(p, SZ_LABEL, label, COL_DIM, 1, 0);
	n = tokenizebyseparator(opts, ";");
	x = p_x + 150;
	for (i = 0; i < n; i = i + 1)
	{
		rid = strcat(id, ftos(i));
		x = x + ui_chip([x, p_y - 5], rid, argv(i), cur == i) + 6;
		if (sui_is_released(rid)) cur = i;
		n = tokenizebyseparator(opts, ";");     // ui_chip's measuring may tokenize: read the list again
	}
	mvr_rowx = x;
	return cur;
};

float(vector p, float w, string label, string id, vector range, float value) MVR_Slider =
{
	local float x, t;
	sui_text(p, SZ_LABEL, label, COL_DIM, 1, 0);
	x = p_x + 150;
	value = MVR_Whole(sui_slidercontrol(id, [x, p_y - 4], [w, 26], range, value, sui_slider_noop));
	t = (value - range_x) / (range_y - range_x);
	sui_roundbox([x, p_y + 6], [w, 6], 3, SUI_THEME_EDGE_HI, 1);
	sui_roundbox([x + floor(w * t) - 7, p_y + 2], '14 14 0', 7,
		(sui_is_hovered(id) || sui_is_held(id)) ? COL_ACCENT : COL_TEXT, 1);
	sui_text([x + w + 16, p_y], SZ_LABEL, ftos(value), COL_TEXT, 1, 0);
	return value;
};

void(vector screensize) MVR_Draw =
{
	local vector p, out, rnd;
	local float w, h, y, ss, ff, secs, frames, sub, step, cap, chosen, fsecs, fspans, skip, streaks;
	local string rep, line;
	mvr_screen = screensize;
	w = min(760, screensize_x - 24);
	h = min(596, screensize_y - 24);
	p = [floor((screensize_x - w) * 0.5), floor((screensize_y - h) * 0.5)];
	sui_style_panel(p, [w, h], 12, 1);
	Font_Set(ui_font_ui);
	sui_text(p + '18 16 0', SZ_HEAD, "Record replay as video", COL_TEXT, 1, 0);
	rep = cvar_string("vidrec_replay");
	tokenize(rep);
	secs = stof(argv(1));
	fspans = (argv(3) != "") ? stof(argv(3)) : -1;     // -1: a csprogs before P2272 does not say
	fsecs = (fspans > 0) ? min(stof(argv(2)), secs) : 0;
	skip = MVR_SkipFails();
	line = "Open a replay (TAB, then a run), then press record video on its bar.";
	if (rep != "")
		line = (skip && fsecs > 0) ? sprintf("%s, %s long, %s with the failed attempts skipped", argv(0), MVR_Clock(secs),
			MVR_Clock(secs - fsecs)) : sprintf("%s, %s long", argv(0), MVR_Clock(secs));
	sui_text(p + '18 46 0', SZ_LABEL, line, (rep != "") ? COL_ACCENT : COL_DIM, 1, 0);
	if (ui_button("mvr_close", [p_x + w - 16 - 90, p_y + 14], [90, 30], MVR_Busy() ? "Back" : "Close"))
	{
		MVR_Close();
		return;
	}
	ff = (cvar_string("capture_ffmpeg") != "");
	// Leave the summary and Record button room below all nine rows, even
	// with both custom shutter sliders open on a short screen.
	step = bound(25, floor((h - 252) / 9), 34);
	y = p_y + 78;
	mvr_res = MVR_Row([p_x + 18, y], "Size", "mvr_res", "Window;1080p;1440p;4K", mvr_res); y = y + step;
	mvr_fps = MVR_Row([p_x + 18, y], "Frame rate", "mvr_fps", "30;60;120", mvr_fps); y = y + step;
	mvr_ss = MVR_Row([p_x + 18, y], "Supersampling", "mvr_ss", "Off;2x;4x", mvr_ss); y = y + step;
	mvr_blur = MVR_Row([p_x + 18, y], "Motion blur", "mvr_blur", "Off;Light;Film;Custom", mvr_blur); y = y + step;
	if (ff && mvr_blur == MVR_CUSTOM)
	{
		ss = bound(40, w - 230, 220);
		cap = MVR_MaxSub();
		sub = min(cap, mvr_samples);
		chosen = MVR_Slider([p_x + 18, y], ss, "Subframes", "mvr_sub", [2, cap, cap - 2], sub); y = y + 28;
		if (chosen != sub) mvr_samples = chosen;
		mvr_shutter = MVR_Slider([p_x + 18, y], ss, "Shutter (%)", "mvr_shutter", '1 100 99', mvr_shutter); y = y + 28;
	}
	// A saved capture preference, not a temporary override of r_snow_streak.
	if (cvar_type("capture_snow_streaks"))
	{
		streaks = bound(-1, (int)cvar("capture_snow_streaks"), 1) + 1;
		chosen = MVR_Row([p_x + 18, y], "Snow streaks (GL)", "mvr_snow", "Auto;Off;As set", streaks);
		if (chosen != streaks) cvar_set("capture_snow_streaks", ftos(chosen - 1));
		if (w > 670 && chosen == 0)
			sui_text([mvr_rowx + 8, y], SZ_LABEL, "Off when blending subframes", COL_DIM, 1, 0);
		y = y + step;
	}
	mvr_hud = MVR_Row([p_x + 18, y], "HUD", "mvr_hud", "Hidden;Shown;Speedometer only", mvr_hud); y = y + step;
	chosen = MVR_Row([p_x + 18, y], "Failed attempts", "mvr_fail", "Keep;Skip", skip);
	if (chosen != skip) { mvr_fails = chosen; skip = chosen; }
	if (rep != "" && fspans >= 0)
		sui_text([mvr_rowx + 8, y], SZ_LABEL, (fspans > 0) ? sprintf("in %g stage%s, %s of the replay", fspans,
			(fspans == 1) ? "" : "s", MVR_Clock(fsecs)) : "none in this replay", COL_DIM, 1, 0);
	y = y + step;
	mvr_maxq = MVR_Row([p_x + 18, y], "Water & glass", "mvr_q", "As set;Maximum", mvr_maxq); y = y + step;
	mvr_codec = MVR_Row([p_x + 18, y], "Encoder", "mvr_codec", "H.264;NVENC (fast);HEVC;AV1", mvr_codec); y = y + step + 4;
	out = MVR_Out();
	ss = MVR_SS();
	rnd = out * ss;
	if (rnd_x > 8192 || rnd_y > 8192) rnd = out * 2;
	frames = ceil((secs - (skip ? fsecs : 0) + 1) * MVR_Fps());     // and the 1 s held on the last frame
	sub = MVR_Sub(ff);
	line = sprintf("Renders %gx%g, saves %gx%g at %g fps: ~%g frames", rnd_x, rnd_y, out_x, out_y, MVR_Fps(), frames);
	if (sub > 1) line = strcat(line, sprintf(" (uses %g of %g subframes)", MVR_Blend(sub), sub));
	y = y + ui_para([p_x + 18, y], w - 36, SZ_LABEL, 18, line, COL_TEXT, TRUE) + 4;
	if (!cvar_type("capturefixed"))
		line = "This game is too old to record videos: update it.";
	else if (!ff)
		line = "No ffmpeg: saves PNG frames and audio without blur. Install ffmpeg for video and motion blur.";
	else if (mvr_blur == MVR_CUSTOM)
		line = "More subframes smooth the blur but take longer. A longer shutter makes longer trails.";
	else
		line = "Recording can take longer than playback.";
	if (y + ui_para([p_x + 18, y], w - 36, SZ_LABEL, 18, line, COL_DIM, FALSE) <= p_y + h - 54)
		y = y + ui_para([p_x + 18, y], w - 36, SZ_LABEL, 18, line, COL_DIM, TRUE) + 4;
	if (!isserver() && rep != "" && y + 36 <= p_y + h - 54)
		ui_para([p_x + 18, y], w - 36, SZ_LABEL, 18, "Best in a game you host: on a lobby, other players and moving map parts keep the server's clock.", SUI_THEME_WARN, TRUE);
	if (!MVR_Busy())
	{
		if (ui_button("mvr_go", [p_x + w - 18 - 168, p_y + h - 50], [168, 32], "Record", (rep != "" && cvar_type("capturefixed"))))
		if (rep != "")
			MVR_Start();
	}
	else if (mvr_state <= 3)
	if (ui_button("mvr_stop", [p_x + w - 18 - 168, p_y + h - 50], [168, 32], "Stop recording"))
	{
		if (mvr_state == 3) cvar_set("vidrec_end", "1");    // the next frame stops and saves what was recorded
		else MVR_Fail("Stopped.");
	}
	if (mvr_note != "")
		ui_para([p_x + 18, p_y + h - 46], w - 36 - 190, SZ_LABEL, 20, mvr_note, (mvr_state == 5 && substring(mvr_note, 0, 5) == "Saved")
			? SUI_THEME_GOOD : COL_DIM, TRUE);
};

float(float evtype, float scanx) MVR_Input =
{
	if (evtype == IE_KEYDOWN && scanx == K_ESCAPE)
	{
		MVR_Close();
		return TRUE;
	}
	return FALSE;
};

// Chip indices for `set` (HUD 0 hidden, 1 shown, 2 speedometer only); subframes and shutter percent for `blur`.
float() MVR_Command =
{
	MVR_Init();
	if (argv(1) == "set")
	{
		mvr_res = bound(0, stof(argv(2)), 3); mvr_fps = bound(0, stof(argv(3)), 2); mvr_ss = bound(0, stof(argv(4)), 2);
		mvr_blur = bound(0, MVR_Whole(stof(argv(5))), MVR_CUSTOM); mvr_hud = bound(0, MVR_Whole(stof(argv(6))), MVR_HUD_SPEED); mvr_maxq = bound(0, stof(argv(7)), 1);
		mvr_codec = bound(0, stof(argv(8)), 3);
	}
	else if (argv(1) == "blur" && argv(2) != "" && argv(3) != "")
	{
		mvr_samples = bound(2, MVR_Whole(stof(argv(2))), MVR_MAXSUB);
		mvr_shutter = bound(1, MVR_Whole(stof(argv(3))), 100);
		mvr_blur = MVR_CUSTOM;
	}
	else if (argv(1) == "fails" && argv(2) != "")
		mvr_fails = bound(-1, MVR_Whole(stof(argv(2))), 1);
	else if (argv(1) == "start" && !MVR_Busy())
		MVR_Start();
	else if (argv(1) == "status")
		print(sprintf("vidrec: state %g replay \"%s\" out %s note \"%s\" last \"%s\" skipfails %g (%g)\n", mvr_state,
			cvar_string("vidrec_replay"), mvr_out, mvr_note, cvar_string("capture_ffmpeg_last"), MVR_SkipFails(), mvr_fails));
	else
		print("ui_vidrec [set <size> <fps> <ss> <blur> <hud> <water> <encoder>|blur <subframes> <shutter-percent>|fails <0 keep|1 skip|-1 as the replay>|start|status]\n");
	return TRUE;
};
