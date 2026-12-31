/*
  P1747: the replay's half of "record this replay as a video". The menu's Record window (menu/m_vidrec.qc) owns the
  capture -- only it may run `capture`, a server's CSQC may not -- and these commands are how it drives the replay:

    vidrec_cs prep <hud>   rewind the open replay to its start, paused, playing at 1x, and say ready (cvar vidrec_ready)
    vidrec_cs go           play it; at its end (and a second held on the last frame) set vidrec_end
    vidrec_cs done         back to normal

  While recording the replay's bar is never drawn. HUD modes: 0 hidden, 1 shown, 2 speedometer only.
  P2272: the menu sets hud_watch_skipfail for the take, so the replay's own fail skip (Watch_Frame) cuts the video.
  The engine steps each frame by the video's frame time (capturefixed), so playback, which advances by clframetime,
  is frame-exact; a menu opened mid-video pauses the replay so the video has no gap.
*/
// vrec_state (cl_keys.qc): 0 idle, 1 rewound and waiting for go, 2 recording, 3 ended
#define VREC_HUD_SHOWN 1
#define VREC_HUD_SPEED 2
float vrec_endat, vrec_menupaused, vrec_rate, vrec_hud;

void() VRec_Init =
{
	registercvar("vidrec_duration", "0");
	cvar_set("vidrec_duration", "0");
	registercvar("vidrec_ready", "0");
	registercvar("vidrec_end", "0");
	registercvar("vidrec_replay", "");
	cvar_set("vidrec_replay", "");      // a VM after a map change has no replay, whatever the last one said
	cvar_set("vidrec_ready", "0");
	registercommand("vidrec_cs");
};
// a map change or a disconnect ends the video: this VM goes and the next starts idle (the menu stops the capture)
void() VRec_Shutdown =
{
	if (vrec_state >= 1) cvar_set("vidrec_end", "1");
	cvar_set("vidrec_duration", "0");
	cvar_set("vidrec_replay", "");
	cvar_set("vidrec_ready", "0");
};

float() VRec_Clean = { return (vrec_state >= 1 && vrec_hud != VREC_HUD_SHOWN); };
float() VRec_SpeedOnly = { return (vrec_state >= 1 && vrec_hud == VREC_HUD_SPEED); };

// P2272: what Watch_Frame's fail skip (Patch 778) leaves out of a playback from rec_wt_vt0 -- seconds, and in
// vrec_fspans the spans it jumps. Its rule: entered at its start (or at vt0), a span lands WT_FAILLEAD before its last
// attempt if that saves more than WT_FAILLEAD; never the stage a window is cut to.
float vrec_fspans;
float() VRec_FailSkip =
{
	local float i, a, s;
	s = vrec_fspans = 0;
	for (i = 0; i < rec_wt_ftn; i = i + 1)
	{
		if (rec_wt_wincut)
		if (rec_wt_ftseg[i] == rec_wt_winseg)
			continue;
		a = max(rec_wt_ft0[i], rec_wt_vt0);
		if (a >= rec_wt_vt1 || a >= rec_wt_ft1[i] - 2 * WT_FAILLEAD)
			continue;
		s = s + min(rec_wt_ft1[i] - WT_FAILLEAD, rec_wt_vt1) - a;
		vrec_fspans = vrec_fspans + 1;
	}
	return s;
};

// what the Record window shows about the replay: "<map> <seconds> <seconds a fail skip leaves out> <spans skipped>",
// "" when none is open (the last two since P2272; a menu before it reads the first two)
string vrec_said;
void() VRec_Publish =
{
	local string s;
	local float fs;
	s = "";
	if (rec_wt_open)
	{
		fs = VRec_FailSkip();
		s = sprintf("%s %g %g %g", rec_wt_map, max(0, rint((rec_wt_vt1 - rec_wt_vt0) * 10) / 10), rint(fs * 10) / 10,
		            vrec_fspans);
	}
	if (s == vrec_said) return;
	if (vrec_said != "") strunzone(vrec_said);
	vrec_said = (s != "") ? strzone(s) : "";
	cvar_set("vidrec_replay", s);
};

void(float notmenu) VRec_Frame =
{
	local float held;
	VRec_Publish();
	if (vrec_state != 2) return;
	if (!rec_wt_open)
	{	// closed under the recording: the video ends here
		vrec_state = 3;
		cvar_set("vidrec_end", "1");
		return;
	}
	// a menu or the console over the video (the engine's capture_held says it pauses): hold the replay, so nothing goes
	// by unrecorded
	held = (!notmenu || cvar("capture_held"));
	if (held && !rec_wt_paused) { rec_wt_paused = TRUE; vrec_menupaused = TRUE; }
	else if (!held && vrec_menupaused) { rec_wt_paused = FALSE; vrec_menupaused = FALSE; }
	if (rec_wt_paused && !vrec_menupaused && rec_wt_time >= rec_wt_vt1)
	{
		if (!vrec_endat) vrec_endat = cltime + 1;
		else if (cltime >= vrec_endat)
		{
			vrec_state = 3;
			cvar_set("vidrec_end", "1");
		}
	}
};

void() Xmas_NewTake;
float() VRec_ConsoleCommand =
{
	local float duration;
	if (argv(0) != "vidrec_cs") return FALSE;
	if (argv(1) == "prep")
	{
		cvar_set("vidrec_end", "0");
		if (!rec_wt_open)
		{
			cvar_set("vidrec_ready", "-1");
			print("vidrec: no replay is open\n");
			return TRUE;
		}
		if (!Watch_MakeNow(sprintf("vidrec_cs prep %s\n", argv(2)))) return TRUE;
		vrec_hud = stof(argv(2));
		Watch_Seek(rec_wt_vt0);
		Xmas_NewTake();
		rec_wt_paused = TRUE;
		vrec_rate = rec_wt_rate;
		rec_wt_rate = 1;
		vrec_state = 1;
		vrec_endat = 0;
		vrec_menupaused = FALSE;
		// P2330: capture samples this once, after the menu applied this take's skip setting.
		// Use the exact playback window, not the rounded times published for the menu.
		duration = rec_wt_vt1 - rec_wt_vt0;
		if (cvar("hud_watch_skipfail")) duration = duration - VRec_FailSkip();
		cvar_set("vidrec_duration", ftos(max(0, duration) + 1)); // includes the final hold
		cvar_set("vidrec_ready", "1");
	}
	else if (argv(1) == "go" && vrec_state == 1)
	{
		vrec_state = 2;
		rec_wt_paused = FALSE;
	}
	else if (argv(1) == "done")
	{
		if (vrec_state && vrec_rate > 0) rec_wt_rate = vrec_rate;
		if (vrec_menupaused) rec_wt_paused = FALSE;     // Stop from the menu: the replay plays on as before
		vrec_menupaused = FALSE;
		vrec_state = 0;
		vrec_hud = 0;
		cvar_set("vidrec_duration", "0");
		cvar_set("vidrec_ready", "0");
		cvar_set("vidrec_end", "0");
	}
	return TRUE;
};
