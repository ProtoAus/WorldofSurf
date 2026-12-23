// Only ASCII pack tokens or bounded, validated query tokens enter stuffcmd.
float(string text) Trick_QueryOK =
{
	local float i, c;
	if (!strlen(text) || strlen(text) > 32) return FALSE;
	for (i = 0; i < strlen(text); ++i)
	{
		c = str2chr(text, i);
		if ((c < 'a' || c > 'z') && (c < '0' || c > '9') && c != '-') return FALSE;
	}
	return TRUE;
};

float(string alias) Trick_Find =
{
	local float r;
	r = hash_get(tr_ids, alias, 0, EV_FLOAT);
	if (!r) r = hash_get(tr_names, alias, 0, EV_FLOAT);
	return r;
};

// One scratch result list (not retained across requests). Iterate statistics
// through the current owner's cache, not a filesystem lookup for every row.
void(float page, string query) Trick_List =
{
	local float i, j, r, id, n, pages, tier, mine, missing, fav, all, s, idx, best, saved;
	local float *row;
	local string q;
	if (!tr_count) { Trick_Help(self); return; }
	if (time < self.trick_pageat) return;
	self.trick_pageat = time + 0.18;
	if (!strlen(query)) query = "all";
	if (!Trick_QueryOK(query)) { Trick_Tell(self, "Search for a word, id, author or tier, e.g. !tricks t3"); return; }
	n = tier = 0;
	q = strzone(query);
	all = !strcmp(q, "all"); mine = !strcmp(q, "mine"); missing = !strcmp(q, "unbeaten"); fav = !strcmp(q, "fav");
	if (strlen(q) == 2 && str2chr(q, 0) == 't' && str2chr(q, 1) >= '1' && str2chr(q, 1) <= '9') tier = str2chr(q, 1) - '0';
	s = TrStats_Cache(self);
	if (all) n = tr_count;
	else for (i = 1; i <= tr_count; ++i)
	{
		if (mine || missing || fav)
		{
			idx = 0;
			if (s) idx = hash_get(trst_index[s], ftos(tr_id[i]), 0, EV_FLOAT);
			if (!idx && !missing) continue;
			if (idx)
			{
				row = &trst_data[s][(idx - 1) * TRST_STRIDE];
				if ((mine && !row[1]) || (missing && row[1]) || (fav && !row[4])) continue;
			}
		}
		else if (tier) { if (tier != tr_tier[i]) continue; }
		else if (strstrofs(bufstr_get(tr_search, i), q, 0) < 0) continue;
		tr_results[n] = i; ++n;
	}
	pages = max(1, ceil(n / TR_PAGE));
	if (!(page >= 1 && page <= pages && page == floor(page))) page = 1;
	stuffcmd(self, sprintf("wos_trlist %g %g %g %s\n", page, pages, n, q));
	sprint(self, PRINT_HIGH, sprintf("Trick Surf | %g %s  |  %g/%g  |  !trick <id>   !tricks <search>   !route\n", n, q, page, pages));
	for (j = 0; j < TR_PAGE; ++j)
	{
		i = (page - 1) * TR_PAGE + j;
		if (i >= n) break;
		r = all ? i + 1 : tr_results[i]; id = tr_id[r];
		best = TrStats_Time(self, id); saved = TrStats_Fav(self, id);
		stuffcmd(self, strcat(sprintf("wos_trrow %.0f %g %g %g %.0f %g ", id, tr_tier[r], Trick_Length(r), tr_cap[r], best, saved),
			bufstr_get(tr_title, r), " ", bufstr_get(tr_author, r), "\n"));
	}
	strunzone(q);
};

// A start is a real brush, not a trusted point from a remote server. Probe
// inside its footprint; if no clear approach is found leave the player in
// place with a marker, never manufacture a contact or embed a player.
float(entity p, entity t, vector at) Trick_CheckStart =
{
	local int mask;
	local entity saved;
	local float ok;
	tracebox(at, p.mins, p.maxs, at, MOVE_NOMONSTERS, p);
	if (trace_startsolid || trace_allsolid) return FALSE;
	mask = p.hitcontentsmaski; saved = other;
	other = t; p.hitcontentsmaski = -1i;
	tracebox(at, p.mins, p.maxs, at - '0 0 24', MOVE_OTHERONLY, p);
	ok = (trace_startsolid || trace_fraction < 1);
	p.hitcontentsmaski = mask; other = saved;
	return ok;
};

float(entity p, float r) Trick_Place =
{
	local float k, next, i, j, found, mi, own, marked;
	local vector center, size, dest, ang, off, delta;
	local entity t;
	local float *m;
	k = Trick_Gate(r, 0); t = tr_brush[k];
	next = k; found = own = marked = FALSE; dest = ang = '0 0 0';
	// P2618: a spot saved on this start (!startpos, or a save made there) beats the automatic one.
	mi = Trick_MarkFind(p, r);
	if (mi >= 0)
	{
		m = Trick_Mark(p, mi);
		dest = [m[2], m[3], m[4]];
		tracebox(dest, p.mins, p.maxs, dest, MOVE_NOMONSTERS, p);
		if (!trace_startsolid && !trace_allsolid && Trick_Touching(p, t, dest))
		{
			found = marked = TRUE;
			if (m[1] == tr_id[r]) { own = TRUE; ang = [m[5], m[6], 0]; }
		}
	}
	if (marked) {}
	else if (r == tr_drill || tr_id[r] == 16243)
	{
		dest = tr_from; ang = tr_aim;
		tracebox(dest, p.mins, p.maxs, dest, MOVE_NOMONSTERS, p);
		if (trace_startsolid || trace_allsolid) return FALSE;
	}
	else
	{
		center = Trick_Center(k); size = (t.absmax - t.absmin) * 0.33;
		for (j = 0; j < 9 && !found; ++j)
		{
			off = '0 0 0';
			if (j) { off_x = cos((j - 1) * 0.7853982) * size_x; off_y = sin((j - 1) * 0.7853982) * size_y; }
			for (i = 0; i < 4; ++i)
			{
				dest = center + off;
				if (i == 0) dest_z = center_z - p.mins_z + 4;
				if (i == 1) dest_z = t.absmin_z - p.mins_z + 4;
				if (i == 2) dest_z = t.absmax_z - p.mins_z + 3;
				if (i == 3) dest_z = center_z - (p.mins_z + p.maxs_z) * 0.5;
				if (Trick_CheckStart(p, t, dest)) { found = TRUE; break; }
			}
		}
		if (!found) return FALSE;
	}
	if (!own && (marked || (r != tr_drill && tr_id[r] != 16243)))
	{
		for (i = 1; i < Trick_Length(r); ++i)
		{
			next = Trick_Gate(r, i);
			if (next != k) break;
		}
		delta = Trick_Center(next) - dest; delta_z = 0;
		ang = '0 0 0'; ang_y = vectoyaw(delta);
		// Compact's booster is off centre. Aim down its clear left lane, not at the flooded ramp.
		if (tr_id[r] == 14039) ang_y = 133;
	}
	SV_MapStateReset(self, TRUE, "a trick restart");
	SV_SetPosSelf(dest, TRUE, ang);
	return TRUE;
};

void(float r) Trick_Pick =
{
	local float found, slot, start, cap;
	local string note;
	if (time < self.trick_retry || SV_MsBusy(self)) return;
	if (self.trl_play) TrLine_Release(self);
	if (!r) { Trick_Tell(self, "No matching trick. Try !tricks <search>."); return; }
	slot = num_for_edict(self);
	if (slot < 1 || slot > FS_MAXPLAYERS || !self.run_inserver || self.movetype != MOVETYPE_WALK || self.health <= 0 || self.run_pmhold || self.rec_wt_hold || self.rec_gh_on)
	{
		Trick_Tell(self, "Return to normal movement first."); return;
	}
	self.trick_retry = time + 0.45;
	self.trick_goal = 0;
	found = Trick_Place(self, r);
	self.trick_goal = r;
	self.trl_n = self.trl_send = 0;
	self.trick_next = self.trick_exit = self.trick_nhit = self.trick_launch = 0;
	self.trick_phase = TR_WAIT;
	self.trick_lasttick = -1; self.trick_warps = self.btl_warps;
	self.trick_serial = 1; self.trick_stepsfor = 0;
	memfill8((__variant *)&tr_previous[slot * (trick_n + 1)], 0i, (int)(trick_n + 1) * sizeof(float));
	start = Trick_Gate(r, 0); cap = tr_cap[r];
	note = cap >= 0 ? sprintf("  |  cap %g u/s", cap) : "";
	Trick_Log(self, sprintf("%s practice: start 0 on %s", Trick_Name(r), Trick_Label(start)));
	if (r != tr_drill) Trick_Log(self, sprintf("#%.0f  T%g by %s  |  %g step%s%s", tr_id[r], tr_tier[r], bufstr_get(tr_author, r),
		Trick_Length(r) - 1, Trick_Length(r) == 2 ? "" : "s", note));
	if (!found) Trick_Tell(self, "No clear start found. Approach the marked surface to begin.");
	Trick_SendRoute(self);
	stuffcmd(self, sprintf("wos_trmark %g\n", Trick_MarkFind(self, r) >= 0));
	Trick_Hud(self); // The client requests the line once it has applied this HUD.
};

void() Trick_Off =
{
	Trick_Reset(self); Trick_Tell(self, "Free surf. Stage wheel key (B) or !tricks to choose again.");
};

void(float r) Trick_Favourite =
{
	if (!r || r == tr_drill || time < self.trick_favat) return;
	self.trick_favat = time + 0.35;
	TrStats_Toggle(self, tr_id[r]);
	Trick_Tell(self, strcat(TrStats_Fav(self, tr_id[r]) ? "Saved: " : "Removed: ", Trick_Name(r)));
	self.trick_pageat = 0;
};

void(float first) Trick_Route =
{
	local float r, n, i;
	r = self.trick_goal;
	if (!r) { Trick_Help(self); return; }
	n = Trick_Length(r);
	if (!(first >= 0 && first < n)) first = min(self.trick_next, n - 1);
	first = floor(first);
	for (i = first; i < min(n, first + 6); ++i)
		Trick_Log(self, sprintf("%s%g/%g  %s", i == self.trick_next ? "> " : "", i, n - 1, Trick_Label(Trick_Gate(r, i))));
	if (i < n) Trick_Log(self, sprintf("!route %g for more", i));
	Trick_Tell(self, sprintf("Steps %g-%g are in the console. Hold Tab for the whole route.", first, i - 1));
};

// P2618: TAB's overview. Progress per tier, the current route's standing, the lobby's last finishes.
void(entity p) Trick_Tab =
{
	local float done, i, j, at, r, favs, s;
	local string tiers;
	local float *row;
	if (time < p.trick_tabat) return;
	p.trick_tabat = time + 0.9;
	done = Trick_Done(p);
	favs = 0; s = TrStats_Cache(p);
	if (s)
	for (i = 0; i < trst_n[s]; ++i)
	{
		row = &trst_data[s][i * TRST_STRIDE];
		if (row[4]) ++favs;
	}
	tiers = "";
	for (i = 1; i <= 9; ++i) tiers = strcat(tiers, sprintf(" %g %g", tr_donetier[i], tr_tiers[i]));
	stuffcmd(p, sprintf("wos_trsum %g %g %g %g%s\n", tr_count, done, favs, tr_feedcount, tiers));
	for (j = 0; j < tr_feedcount; ++j)
	{
		at = (tr_feednext - 1 - j + TRF_N) % TRF_N;
		r = tr_feedroute[at];
		stuffcmd(p, strcat(sprintf("wos_trfeed %g %.0f %g %.0f %s %s", j + 1, time - tr_feedat[at], tr_feedflags[at], tr_feedms[at],
			tr_feedname[at], substring(bufstr_get(tr_title, r), 0, 40)), sprintf(" %.0f %.0f %g\n", tr_id[r], tr_feedkey[at],
			TrLine_HasRecord(tr_feedowner[at], tr_id[r], tr_feedflags[at] & 2))));
	}
	r = p.trick_goal;
	if (!r) return;
	stuffcmd(p, sprintf("wos_trcur %.0f %.0f %g %.0f\n", tr_id[r], TrStats_Time(p, tr_id[r]), TrStats_Count(p, tr_id[r]), TrStats_Speed(p, tr_id[r])));
	if (r != tr_drill) TrBoard_Top(p, tr_id[r], 3);
	Trick_SendSteps(p);
};

float(string c, float argc) Trick_Request =
{
	if (TrLine_Request(c, argc)) return TRUE;
	if (!strcmp(c, "trlist") && argc == 3) { Trick_List(stof(argv(1)), argv(2)); return TRUE; }
	if (!strcmp(c, "trpick") && argc == 2) { Trick_Pick(Trick_Find(argv(1))); return TRUE; }
	if (!strcmp(c, "trfav") && argc == 2) { Trick_Favourite(Trick_Find(argv(1))); return TRUE; }
	if (!strcmp(c, "trretry") && argc == 1) { Trick_Pick(self.trick_goal); return TRUE; }
	if (!strcmp(c, "troff") && argc == 1) { Trick_Off(); return TRUE; }
	if (!strcmp(c, "trtab") && argc == 1) { Trick_Tab(self); return TRUE; }
	if (!strcmp(c, "trrandom") && argc == 1) { Trick_Pick(tr_count ? min(tr_count, 1 + floor(random() * tr_count)) : tr_drill); return TRUE; }
	if (!strcmp(c, "trstart") && argc == 2) { Trick_MarkCommand(self, strcmp(argv(1), "clear") ? "set" : "clear"); return TRUE; }
	// P2618: the race commands' names on a trick map act on this route's start brush.
	if (!strcmp(c, "startmark") || !strcmp(c, "mom_start_mark_set")) { Trick_MarkCommand(self, argv(1)); return TRUE; }
	return FALSE;
};

float(string w, string tail) Trick_Chat =
{
	local float r, page, best, count;
	local string q;
	if (!trick_live) return FALSE;
	r = self.trick_goal;
	if (!strcmp(w, "!ttop") || !strcmp(w, "!twatch") || !strcmp(w, "!tghost") || !strcmp(w, "!tline"))
	{
		if (!r) { Trick_Tell(self, "Choose a trick first with !tricks."); return TRUE; }
		if (time < self.trick_queryat) return TRUE;
		self.trick_queryat = time + 0.25;
		if (!strcmp(w, "!ttop")) TrBoard_Show(self, tr_id[r], !strcmp(tail, "speed") ? 1 : (!strcmp(tail, "count") ? 2 : 0), 1);
		else stuffcmd(self, sprintf("wos_traction %g %g\n", !strcmp(w, "!tline") ? 1 : (!strcmp(w, "!tghost") ? 2 : 3), !strcmp(tail, "off") ? 0 : (!strcmp(tail, "pb") ? 2 : 1)));
		return TRUE;
	}
	if (!strcmp(w, "!r") && r && !strlen(tail)) { Trick_Pick(r); return TRUE; }
	if (!strcmp(w, "!startpos") || !strcmp(w, "!startmark") || !strcmp(w, "!setstart"))
	{
		if (time < self.trick_queryat) return TRUE;
		self.trick_queryat = time + 0.25;
		Trick_MarkCommand(self, strtrim(tail));
		return TRUE;
	}
	if (!strcmp(w, "!tricks"))
	{
		q = strreplace(" ", "-", strtrim(tail));
		page = stof(q);
		if (page > 0 && !strcmp(ftos(page), q)) Trick_List(page, "all");
		else Trick_List(1, q);
		return TRUE;
	}
	if (!strcmp(w, "!trick"))
	{
		if (!strcmp(tail, "off")) Trick_Off();
		else if (!strlen(tail)) Trick_Pick(tr_drill);
		else Trick_Pick(Trick_Find(strreplace(" ", "-", strtrim(tail))));
		return TRUE;
	}
	if (!strcmp(w, "!route") || !strcmp(w, "!pb") || !strcmp(w, "!fav") || !strcmp(w, "!random") || !strcmp(w, "!trickhelp"))
	{
		if (time < self.trick_queryat) return TRUE;
		self.trick_queryat = time + 0.35;
		if (!strcmp(w, "!route")) Trick_Route(strlen(tail) ? stof(tail) : -1);
		else if (!strcmp(w, "!fav")) Trick_Favourite(strlen(tail) ? Trick_Find(tail) : r);
		else if (!strcmp(w, "!random")) Trick_Pick(tr_count ? min(tr_count, 1 + floor(random() * tr_count)) : tr_drill);
		else if (!strcmp(w, "!trickhelp") || !r || r == tr_drill) Trick_Help(self);
		else
		{
			best = TrStats_Time(self, tr_id[r]);
			count = TrStats_Count(self, tr_id[r]);
			if (!count) Trick_Tell(self, strcat(Trick_Name(r), ": no finishes yet."));
			else Trick_Tell(self, sprintf("%s: %g %s  |  PB %.3fs  |  best speed %.0f u/s", Trick_Name(r), count, count == 1 ? "finish" : "finishes", best * 0.001, TrStats_Speed(self, tr_id[r])));
		}
		return TRUE;
	}
	if (!strcmp(w, "!fish") && !strlen(tail)) { Trick_Pick(Trick_Find("fish")); return TRUE; }
	return FALSE;
};
