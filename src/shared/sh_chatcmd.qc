// FTESurf Patch 1295: a chat warp command as people type it -- "!b3", "/b 3", "/B3" -- read as "!b 3". A leading '/'
// (and since P2469 '.', since P2620 nothing for ChatCmd_Bare's forms) counts as '!'; one of !m !s !b !r glued to its digits is split from them. Anything else comes back as it came, lower
// case. The server parser (sv_player.qc), the client's prediction (cl_warpop.qc) and the global-room check (cl_chat.qc)
// all read it, so a variant warps, is predicted and stays in its lobby exactly as "!b 3" does.
float(string w) ChatCmd_ServerWord;
// P2620: a whole line that is exactly a command form reads as if it had a '!': "r", "b 4", "b4", "rtv", "bat".
// Sentences stay chat: only a digits tail (or the few one-word tails below) qualifies, so "r u ok" is said.
float(string t) ChatCmd_Bare =
{
	local string w, tail;
	local float i, ch, ch0, sp, digits;
	sp = strstrofs(t, " ", 0);
	w = (sp < 0) ? t : substring(t, 0, sp);
	tail = (sp < 0) ? "" : strtrim(substring(t, sp + 1, strlen(t) - sp - 1));
	if (w == "" || strstrofs(tail, " ", 0) >= 0) return FALSE;
	digits = TRUE;
	for (i = 0; i < strlen(tail); i = i + 1)
	{
		ch = str2chr(tail, i);
		if (ch < '0' || ch > '9') digits = FALSE;
	}
	ch = ch0 = str2chr(w, 0);
	if (ch == 'm' || ch == 's' || ch == 'b' || ch == 'r')
	{
		for (i = 1; i < strlen(w); i = i + 1)
		{
			ch = str2chr(w, i);
			if (ch < '0' || ch > '9') break;
		}
		// Only stages and bonuses are numbered: "m8" and "r8" are said, not a warp out of a run.
		if (i == strlen(w)) return (tail == "" && strlen(w) == 1) || ((ch0 == 's' || ch0 == 'b') && digits && (strlen(w) == 1 || tail == ""));
	}
	if (strstrofs(" bat stick lance rocket gun guns ", strcat(" ", w, " "), 0) >= 0) return tail == "";
	if (!ChatCmd_ServerWord(w)) return FALSE;
	if (w == "nominate" || w == "spec") return TRUE;     // not "time": "time flies" is said; "!time name" still looks up
	// P2638: "map" and "maps" open the map menu. "maps lux" searches, "maps are cool" and "map pls" are
	// chat: one word after "maps"; after "map" it must be a filter or look like a map's name.
	if ((w == "maps" || w == "map") && strstrofs(tail, " ", 0) >= 0) return FALSE;
	if (w == "maps") return TRUE;
	if (w == "map")
		return tail == "" || strstrofs(tail, "_", 0) >= 0 || strstrofs(" surf bhop ahop trick tricks all t1 t2 t3 t4 t5 t6 t7 t8 t9 t10 ", strcat(" ", tail, " "), 0) >= 0;
	if (w == "setstart") return tail == "" || tail == "set" || tail == "clear" || tail == "status";
	if (w == "trick" && tail == "off") return TRUE;
	if (w == "tricks" || w == "route") return digits;
	return tail == "";
};

string(string text) ChatCmd_Normalize =
{
	local string t, w;
	local float i, ch, sp;
	t = strtolower(strtrim(text));
	ch = str2chr(t, 0);
	if (ch != '!' && ch != '/' && ch != '.' && ChatCmd_Bare(t))
		t = strcat("!", t);
	if (substring(t, 0, 1) == "/")
		t = strcat("!", substring(t, 1, strlen(t) - 1));
	// P2469: ".ready" too, but only before a letter, so "..." and ".5" stay chat.
	if (substring(t, 0, 1) == ".")
	{
		ch = str2chr(t, 1);
		if (ch >= 'a' && ch <= 'z')
			t = strcat("!", substring(t, 1, strlen(t) - 1));
	}
	sp = strstrofs(t, " ", 0);
	w = (sp < 0) ? t : substring(t, 0, sp);
	if (strlen(w) < 3 || substring(w, 0, 1) != "!")
		return t;
	ch = str2chr(w, 1);
	if (ch != 'm' && ch != 's' && ch != 'b' && ch != 'r')
		return t;
	for (i = 2; i < strlen(w); i = i + 1)
	{
		ch = str2chr(w, i);
		if (ch < '0' || ch > '9')
			return t;
	}
	if (sp < 0)
		return strcat(substring(w, 0, 2), " ", substring(w, 2, strlen(w) - 2));
	return strcat(substring(w, 0, 2), " ", substring(w, 2, strlen(w) - 2), substring(t, sp, strlen(t) - sp));
};

// P2469: the words the lobby's chat parser acts on (sv_player.qc say branch, Vote_Say). The chatbox sends these to the
// lobby even when the client has a console command of the same name ("play", "watch"); any other "!word" naming a
// console command runs in the typer's own console (cl_chat.qc Chat_Console). A new server word that is also a client
// command or cvar must be added here.
float(string w) ChatCmd_ServerWord =
{
	if (w == "" || strstrofs(w, " ", 0) >= 0) return FALSE;
	return strstrofs(" m s b r ready unready play watch spec time hide show resume discard portalgun portalgun2"
	                 " rtv extend nominate map maps timeleft nextmap startpos startmark setstart drop ", strcat(" ", w, " "), 0) >= 0
	       || (strlen(serverkey("fs_tricks")) && strstrofs(" tricks trick trickhelp route fav random fish pb tline tghost twatch ttop ", strcat(" ", w, " "), 0) >= 0)
	       || (strstrofs(" red blue auto team teams spectate ", strcat(" ", w, " "), 0) >= 0 && strlen(serverkey("battle")));     // P2467: Battle_Say's, on a battle map
};
