/* P2600: Trick Surf practice. Packs are provisioned by the server operator,
   not fetched from the network in a frame or accepted from the client.
   Each map gets a VM. Strings live in buffers, never in large QC globals.
   See tools/trickpack.py for the import format and the byte-level pins. */
#define TR_CONTACTS 16
#define TR_WINDOW 24         // P2801: rows a browser request is answered with
#define TR_DRILL 900001
#define TR_WAIT 1
#define TR_RUN 2
#define TR_FAIL 3
#define TR_DONE 4
float tr_count, tr_bound, tr_bad, tr_drill;
strbuf tr_label, tr_title, tr_author, tr_search, tr_path, tr_pass;
hashtable tr_models, tr_ids, tr_names;
entity *tr_brush;
float *tr_global;
float *tr_id;
float *tr_tier;
float *tr_cap;
float *tr_hits;
float *tr_previous;
vector tr_from, tr_aim;
// P2618: start spots, TRM_N per player slot: gate, id, origin xyz, pitch, yaw, used.
#define TRM_N 8
#define TRM_STRIDE 8
float *tr_marks;
float *tr_found[FS_MAXPLAYERS + 1];     // P2801: each player's search, route indices in catalogue order
/* P2802: where a retry puts you back: standing on the start about half a second before you last left it.
   TRE_N places are kept while you stand there, TRE_GAP apart: seconds, origin xyz. */
#define TRE_N 4
#define TRE_GAP 0.15
#define TRE_BACK 0.45
float *tr_stood;
float tr_tiers[10];
// The lobby's last TRF_N catalogue finishes for the TAB overview, newest at tr_feednext - 1.
#define TRF_N 8
string tr_feedname[TRF_N], tr_feedowner[TRF_N];     // owner never leaves the server: clients ask by serial
float tr_feedkey[TRF_N], tr_feedserial;
float tr_feedroute[TRF_N], tr_feedms[TRF_N], tr_feedflags[TRF_N], tr_feedat[TRF_N];
entity tr_feedwho[TRF_N];
float tr_feednext, tr_feedcount;

// P2618: the trick HUD shows the note and the console keeps a copy. Nothing goes to chat.
void(entity p, string text) Trick_Tell =
{
	sprint(p, PRINT_HIGH, strcat("Trick Surf: ", text, "\n"));
	stuffcmd(p, sprintf("wos_trnote %S\n", text));
};

void(entity p, string text) Trick_Log =
{
	sprint(p, PRINT_HIGH, strcat("Trick Surf: ", text, "\n"));
};

string() Trick_Digest =
{
	if (!strcmp(mapname, TRICK_JUNGLE)) return "5dea8c80e7fd77a2c7baa4ad2212a8e60c790cea477789c27af2f451a5e85013";
	if (!strcmp(mapname, TRICK_APPRECIATION)) return "6ba94afb606fb9c91525c3af116b2794565710aa3e5706998884696a4b73ba6e";
	if (!strcmp(mapname, TRICK_COMPACT)) return "a04561627bbd0b51012faadbfa83ca368c663d5748a245a1102bf154851831b2";
	return "";
};

float(float r) Trick_Length = { return strlen(bufstr_get(tr_path, r)) / 3; };
float(float r, float step) Trick_Gate = { return stof(substring(bufstr_get(tr_path, r), step * 3, 3)); };
string(float k) Trick_Label = { return strreplace("_", " ", bufstr_get(tr_label, k)); };
string(float r) Trick_Name = { return strreplace("_", " ", bufstr_get(tr_title, r)); };
vector(float k) Trick_Center = { return (tr_brush[k].absmin + tr_brush[k].absmax) * 0.5; };

void(float i, float id, string label, string path) Trick_Drill =
{
	tr_drill = i;
	tr_id[i] = id; tr_tier[i] = 0; tr_cap[i] = -1;
	bufstr_set(tr_title, i, label); bufstr_set(tr_author, i, "World_of_Surf");
	bufstr_set(tr_path, i, path); bufstr_set(tr_pass, i, "-");
	hash_add(tr_ids, ftos(id), i, EV_FLOAT);
};

float(float fh) Trick_Read =
{
	local float i, n, cnt, gates;
	local string line, builtin;
	// Keep P2592 available on listen servers without the operator's pack.
	// This path is only for absence, never for a stale or corrupt file.
	if (fh < 0)
	{
		cnt = 0;
		if (!strcmp(mapname, TRICK_JUNGLE))
		{
			cnt = 1;
			builtin = "311 0 SE_Rooftops 740 0 SE_Rooftops_Booster 382 0 S_Upper_Ground 833 0 SW_Yellow_Ramp_7_Spine "
			          "590 0 SW_Yellow_Ramp_6 225 0 SW_Concrete_Tube_2 213 0 W_Blue_Ramp_4_Spine 333 0 W_Orange_Teleporter "
			          "815 0 NW_Rooftops 494 1 C_Strip_Top_Under_Beam 211 0 C_Strip_Top 402 0 C_Orange_Ramp_2_Spine "
			          "450 0 E_Brown_Ramp_4 763 1 E_Under_High_Platform 214 1 E_Large_Pillar_Gap_South 836 0 SE_Brown_Ramp_2 295 0 SE_Spawn_Brown_Platform";
		}
		else if (!strcmp(mapname, TRICK_APPRECIATION))
			builtin = "396 0 Spawn_Top_Floor 627 0 Spawn_Front_Ramp 619 0 Spawn_Middle_Floor 1 0 Spawn_Bottom_Ramp 516 0 Spawn_Bottom_Floor";
		else builtin = "14 0 Spawn_Platform 217 1 Under_Stage_8_Ramp_1 16 0 Stage_1_Ramp_1 308 1 Between_Spawn_Towers";
		gates = tokenize(builtin) / 3;
	}
	else
	{
		if (tokenize(fgets(fh)) != 5) return FALSE;
		if (strcmp(argv(0), "WOSTRICKS1") || strcmp(argv(1), mapname) || strcmp(argv(2), Trick_Pin(mapname))) return FALSE;
		gates = stof(argv(3)); cnt = stof(argv(4));
		if (gates < 1 || gates > 900 || cnt < 1 || cnt > 8192) return FALSE;
	}
	tr_label = buf_create(); tr_title = buf_create(); tr_author = buf_create();
	tr_search = buf_create(); tr_path = buf_create(); tr_pass = buf_create();
	tr_models = hash_createtab(1024, EV_FLOAT);
	tr_ids = hash_createtab(8192, EV_FLOAT); tr_names = hash_createtab(8192, EV_FLOAT);
	tr_brush = (entity *)memalloc((int)(gates + 1) * sizeof(entity));
	tr_global = (float *)SV_NumAlloc((int)(gates + 1) * sizeof(float));
	tr_hits = (float *)SV_NumAlloc((int)((FS_MAXPLAYERS + 1) * TR_CONTACTS) * sizeof(float));
	tr_previous = (float *)SV_NumAlloc((int)((FS_MAXPLAYERS + 1) * (gates + 1)) * sizeof(float));
	tr_id = (float *)SV_NumAlloc((int)(cnt + 2) * sizeof(float));
	tr_tier = (float *)SV_NumAlloc((int)(cnt + 2) * sizeof(float));
	tr_cap = (float *)SV_NumAlloc((int)(cnt + 2) * sizeof(float));
	tr_marks = (float *)SV_NumAlloc((int)((FS_MAXPLAYERS + 1) * TRM_N * TRM_STRIDE) * sizeof(float));
	tr_stood = (float *)SV_NumAlloc((int)((FS_MAXPLAYERS + 1) * TRE_N * 4) * sizeof(float));
	if (!tr_stood) return FALSE;
	memfill8((__variant *)tr_stood, 0i, (int)((FS_MAXPLAYERS + 1) * TRE_N * 4) * sizeof(float));
	if (!tr_brush || !tr_global || !tr_hits || !tr_id || !tr_tier || !tr_cap || !tr_previous || !tr_marks) return FALSE;
	memfill8((__variant *)tr_marks, 0i, (int)((FS_MAXPLAYERS + 1) * TRM_N * TRM_STRIDE) * sizeof(float));
	for (i = 1; i <= gates; ++i)
	{
		n = 0;
		if (fh < 0) n = (i - 1) * 3;
		else if (tokenize(fgets(fh)) != 3) return FALSE;
		hash_add(tr_models, strcat("*", argv(n)), i, EV_FLOAT);
		tr_brush[i] = world; tr_global[i] = stof(argv(n+1)); bufstr_set(tr_label, i, argv(n+2));
	}
	for (i = 1; i <= cnt; ++i)
	{
		if (fh < 0) line = "16243 7 2 264 fish fish nex 001002003004005006007008009010011012013014015014013016017 -";
		else line = fgets(fh);
		if (tokenize(line) != 9) return FALSE;
		tr_id[i] = stof(argv(0)); tr_tier[i] = stof(argv(1)); tr_cap[i] = stof(argv(3));
		hash_add(tr_ids, argv(0), i, EV_FLOAT); hash_add(tr_names, argv(4), i, EV_FLOAT);
		bufstr_set(tr_search, i, strtolower(strcat(argv(4), " ", argv(6), " ", argv(0))));
		bufstr_set(tr_title, i, argv(5)); bufstr_set(tr_author, i, argv(6));
		bufstr_set(tr_path, i, argv(7)); bufstr_set(tr_pass, i, argv(8));
		n = Trick_Length(i);
		if (n < 2 || n > 64 || n != floor(n)) return FALSE;
		if (tr_tier[i] >= 1 && tr_tier[i] <= 9 && tr_tier[i] == floor(tr_tier[i])) tr_tiers[tr_tier[i]] += 1;
	}
	if (fh >= 0) if (strcmp(strtrim(fgets(fh)), "END")) return FALSE;
	// Training routes stay outside the imported counts, filters and PB files.
	if (!strcmp(mapname, TRICK_JUNGLE))
	{
		tr_from = '3860 -9408 8024'; tr_aim = '0 180 0';
		Trick_Drill(i, TR_DRILL, "Rooftop_Launch", fh < 0 ? "001002" : "452453");
	}
	else if (!strcmp(mapname, TRICK_APPRECIATION))
	{
		tr_from = '-10560 -448 4612'; tr_aim = '0 0 0';
		Trick_Drill(i, TR_DRILL, "Double_Drop", fh < 0 ? "001002003004005" : "402396398394393");
	}
	else
	{
		tr_from = '3328 -1728 5504'; tr_aim = '0 270 0';
		Trick_Drill(i, TR_DRILL, "Thread_the_Towers", fh < 0 ? "001002003004" : "103247105266");
	}
	tr_count = cnt; trick_n = gates;
	return TRUE;
};

void() Trick_Map =
{
	local string path, pin, hash;
	local float fh, size, ok;
	local void *data;
	ok = FALSE; hash = "";
	trick_live = trick_n = tr_bound = tr_bad = tr_count = 0;
	if (strlen(infokey(world, "fs_tricks"))) forceinfokey(world, "fs_tricks", "");
	pin = Trick_Pin(mapname);
	if (!strlen(pin)) return;
	if (strcmp(pin, infokey(world, "*mapcrc")) || strlen(Lobby_Race()) || Battle_MapPlays(mapname)) return;
	path = sprintf("data/tricks/%s.txt", mapname);
	fh = fopen(path, FILE_READ);
	if (fh >= 0)
	{
		size = fsize(fh);
		if (size > 0 && size <= 1048576)
		{
			data = memalloc((int)size);
			if (data)
			{
				if (fread(fh, data, (int)size) == (int)size) hash = strtolower(digest_ptr("SHA256", data, (int)size));
				memfree(data);
			}
			if (!strcmp(hash, Trick_Digest()))
			{
				fseek(fh, 0);
				ok = Trick_Read(fh);
			}
		}
		fclose(fh);
	}
	else ok = Trick_Read(-1);
	if (!ok) print(sprintf("Trick Surf: missing or invalid catalogue %s\n", path));
};

void(entity t) Trick_Bind =
{
	local float k;
	if (strcmp(t.classname, "trigger_multiple")) return;
	k = hash_get(tr_models, t.model, 0, EV_FLOAT);
	if (!k) return;
	if (tr_brush[k]) { tr_bad = TRUE; return; }
	t.trick_gate = k; tr_brush[k] = t; ++tr_bound;
};

void() Trick_Ready =
{
	local float i;
	local entity t;
	if (!trick_n) return;
	for (i = 1; i <= trick_n; ++i)
	{
		t = tr_brush[i];
		if (!t || wasfreed(t) || !t.modelindex || t.solid != SOLID_BSPTRIGGER || t.trick_gate != i)
		{
			if (!tr_bad) print(sprintf("Trick Surf: missing active brush for %s\n", Trick_Label(i)));
			tr_bad = TRUE;
		}
	}
	trick_live = (!tr_bad && !zone_count && tr_bound == trick_n);
	forceinfokey(world, "fs_tricks", trick_live ? ftos(tr_count) : "");
	print(sprintf("Trick Surf: %s on %s (%g routes, %g/%g brushes)\n", trick_live ? "ready" : "refused", mapname, tr_count, tr_bound, trick_n));
};

// P2618: the keys and panels carry this now; the chat words stay as typed shortcuts.
void(entity p) Trick_Help =
{
	if (tr_count > 1) Trick_Log(p, sprintf("%g routes from trick.surf. !tricks [search], !trick <id or slug>, !route, !pb, !fav, !r, !trick off.", tr_count));
	else Trick_Log(p, "Starter set only. Join Trick Surf for the full catalogue. !route, !r, !trick off.");
	Trick_Log(p, "!ttop shows lobby records. !tline, !twatch or !tghost: fastest by default, or add pb / off.");
	Trick_Log(p, "Retry puts you back where you left the start. !startpos there keeps one spot instead; a save does too.");
	Trick_Log(p, sprintf("Unranked practice. !trick for %s%s", Trick_Name(tr_drill), !strcmp(mapname, TRICK_JUNGLE) ? ", !fish for Fish (18 steps)." : "."));
	Trick_Tell(p, "Stage wheel key (B): find a trick.  Reset (R): retry.  Tab: overview.  Chat words are in the console.");
};

float(float k) Trick_Model = { return stof(substring(tr_brush[k].model, 1, -1)); };

// Distinct catalogue routes this owner has finished on this map, and per tier.
float tr_donetier[10];
float(entity p) Trick_Done =
{
	local float s, i, n, r;
	local float *row;
	for (i = 0; i < 10; ++i) tr_donetier[i] = 0;
	s = TrStats_Cache(p);
	if (!s) return 0;
	n = 0;
	for (i = 0; i < trst_n[s]; ++i)
	{
		row = &trst_data[s][i * TRST_STRIDE];
		if (row[3] <= 0 || row[0] == TR_DRILL) continue;
		r = hash_get(tr_ids, sprintf("%.0f", row[0]), 0, EV_FLOAT);
		if (!r) continue;
		++n;
		if (tr_tier[r] >= 1 && tr_tier[r] <= 9) tr_donetier[tr_tier[r]] += 1;
	}
	return n;
};

// Everyone's TAB row: route id, cleared, steps, phase, routes done, title.
void(entity p) Trick_Publish =
{
	local float r;
	local string v;
	r = p.trick_goal;
	p.trick_pubat = time + 2;
	if (r) v = sprintf("%.0f %g %g %g %g %s", tr_id[r], p.trick_next, Trick_Length(r), p.trick_phase, Trick_Done(p), substring(bufstr_get(tr_title, r), 0, 40));
	else v = sprintf("0 0 0 0 %g", Trick_Done(p));
	if (strcmp(infokey(p, "*trk"), v)) forceinfokey(p, "*trk", v);
};

float(entity p) Trick_Ms =
{
	if (!p.trick_exit) return 0;
	return bound(0, rint((SV_ClockSec(p) - p.trick_start) * 1000), 16777215);
};

void(entity p) Trick_Hud =
{
	local float r, n, k, after, model;
	local vector c, halfsize, preview, extent;
	local entity brush;
	r = p.trick_goal;
	Trick_Publish(p);
	if (!r) { stuffcmd(p, "wos_trhud 0 0 0 0 0 0 0 0 0 0 None None 0\n"); return; }
	n = Trick_Length(r);
	k = Trick_Gate(r, min(n - 1, p.trick_next)); c = Trick_Center(k);
	// P2609: one reliable snapshot per transition, no streamed entities or per-frame queries.
	// These are brush bounds for guidance; only actual engine contacts advance a step.
	brush = tr_brush[k]; halfsize = (brush.absmax - brush.absmin) * 0.5;
	preview = extent = '0 0 0'; model = 0;
	if (p.trick_next + 1 < n && p.trick_phase <= TR_RUN)
	{
		after = Trick_Gate(r, p.trick_next + 1);
		brush = tr_brush[after]; preview = Trick_Center(after);
		extent = (brush.absmax - brush.absmin) * 0.5;
		model = Trick_Model(after);
	}
	// P2618: the two inline model numbers let the client draw the brushes' own faces.
	stuffcmd(p, strcat(sprintf("wos_trhud %.0f %g %g %g %g %.0f %g ",
		tr_id[r], p.trick_next, n, tr_tier[r], tr_cap[r], Trick_Ms(p), p.trick_phase),
		sprintf("%.1f %.1f %.1f %s %s %.0f ", c_x, c_y, c_z, bufstr_get(tr_title, r), bufstr_get(tr_label, k), TrStats_Time(p, tr_id[r])),
		sprintf("%.1f %.1f %.1f ", halfsize_x, halfsize_y, halfsize_z),
		sprintf("%.1f %.1f %.1f %.1f %.1f %.1f ", preview_x, preview_y, preview_z, extent_x, extent_y, extent_z),
		sprintf("%.0f %.0f\n", Trick_Model(k), model)));
};

// P2618: every step's inline model and world centre (VBSP gives each trigger an origin, so the
// client's faces are model-local), for the start's see-through view. Once per newly picked route.
void(entity p) Trick_SendRoute =
{
	local float r, i, n, k;
	local vector c;
	r = p.trick_goal;
	if (!r || p.trick_routesent == tr_id[r]) return;
	p.trick_routesent = tr_id[r];
	n = Trick_Length(r);
	for (i = 0; i < n; ++i)
	{
		k = Trick_Gate(r, i); c = Trick_Center(k);
		stuffcmd(p, sprintf("wos_trroute %.0f %g %g %.0f %.1f %.1f %.1f\n", tr_id[r], i, n, Trick_Model(k), c_x, c_y, c_z));
	}
};

// The step names for TAB's route list, once per pick and only when asked.
void(entity p) Trick_SendSteps =
{
	local float r, i, n;
	r = p.trick_goal;
	if (!r || p.trick_stepsfor == tr_id[r]) return;
	p.trick_stepsfor = tr_id[r];
	n = Trick_Length(r);
	for (i = 0; i < n; ++i)
		stuffcmd(p, sprintf("wos_trstep %.0f %g %s\n", tr_id[r], i + 1, bufstr_get(tr_label, Trick_Gate(r, i))));
};

// QC has no short-circuit, so callers keep trace inputs valid. Touching: inside, or within 2 units above.
float(entity p, entity t, vector at) Trick_Touching =
{
	local int mask;
	local entity saved;
	local float ok;
	if (!t) return FALSE;
	mask = p.hitcontentsmaski; saved = other;
	other = t; p.hitcontentsmaski = -1i;
	tracebox(at, p.mins, p.maxs, at - '0 0 2', MOVE_OTHERONLY, p);
	ok = (trace_startsolid || trace_fraction < 1);
	p.hitcontentsmaski = mask; other = saved;
	return ok;
};

float *(entity p, float i) Trick_Mark =
{
	local float slot;
	slot = num_for_edict(p);
	if (!tr_marks || slot < 1 || slot > FS_MAXPLAYERS || i < 0 || i >= TRM_N) return 0;
	return &tr_marks[(slot * TRM_N + i) * TRM_STRIDE];
};

// The mark for this route's start brush; one saved for this very route wins.
float(entity p, float r) Trick_MarkFind =
{
	local float i, k, best;
	local float *m;
	k = Trick_Gate(r, 0); best = -1;
	for (i = 0; i < TRM_N; ++i)
	{
		m = Trick_Mark(p, i);
		if (!m) return -1;
		if (!m[7] || m[0] != k) continue;
		if (m[1] == tr_id[r]) return i;
		if (best < 0) best = i;
	}
	return best;
};

// P2802. Ground only: a start that is a surf ramp keeps its automatic spot.
void(entity p, float now) Trick_Stood =
{
	local float slot, i;
	local float *a;
	local float *b;
	slot = num_for_edict(p);
	if (!(p.flags & FL_ONGROUND) || slot < 1 || slot > FS_MAXPLAYERS) return;
	a = &tr_stood[slot * TRE_N * 4];
	if (a[0] > 0) if (now >= a[0]) if (now - a[0] < TRE_GAP) return;
	for (i = TRE_N - 1; i > 0; --i)
	{
		b = &a[(i - 1) * 4];
		a[i * 4] = b[0]; a[i * 4 + 1] = b[1]; a[i * 4 + 2] = b[2]; a[i * 4 + 3] = b[3];
	}
	a[0] = now; a[1] = p.origin_x; a[2] = p.origin_y; a[3] = p.origin_z;
};

void(entity p) Trick_StoodForget =
{
	local float slot;
	slot = num_for_edict(p);
	if (!tr_stood || slot < 1 || slot > FS_MAXPLAYERS) return;
	memfill8((__variant *)&tr_stood[slot * TRE_N * 4], 0i, (int)(TRE_N * 16));
};

// Leaving the start: the newest place at least TRE_BACK old, or the oldest there is, facing as you left.
void(entity p, float now) Trick_Left =
{
	local float slot, i, at;
	local float *a;
	slot = num_for_edict(p);
	if (slot < 1 || slot > FS_MAXPLAYERS) return;
	a = &tr_stood[slot * TRE_N * 4];
	at = -1;
	for (i = 0; i < TRE_N; ++i)
	{
		if (a[i * 4] <= 0) break;
		at = i;
		if (now - a[i * 4] >= TRE_BACK) break;
	}
	if (at < 0) return;
	p.trick_leftid = tr_id[p.trick_goal];
	p.trick_leftat = [a[at * 4 + 1], a[at * 4 + 2], a[at * 4 + 3]];
	p.trick_leftang = [p.v_angle_x, p.v_angle_y, 0];
};

void(entity p) Trick_MarkForget =
{
	local float i;
	local float *m;
	for (i = 0; i < TRM_N; ++i)
	{
		m = Trick_Mark(p, i);
		if (m) memfill8((__variant *)m, 0i, (int)(TRM_STRIDE * 4));
	}
	p.trick_markring = p.trick_leftid = p.trick_listseq = 0;
	Trick_StoodForget(p);
};

// Only on the selected route's own start brush, standing clear, at normal movement.
float(entity p, float quiet) Trick_MarkSet =
{
	local float r, k, i, at;
	local float *m;
	r = p.trick_goal;
	if (!r)
	{
		if (!quiet) Trick_Tell(p, "Choose a trick first, then stand on its start to save the spot.");
		return FALSE;
	}
	k = Trick_Gate(r, 0);
	if (p.movetype != MOVETYPE_WALK || p.health <= 0 || p.rec_wt_hold || p.rec_gh_on || p.rec_sl_hold || p.run_pmhold)
	{
		if (!quiet) Trick_Tell(p, "Return to normal movement to save a start spot.");
		return FALSE;
	}
	if (!Trick_Touching(p, tr_brush[k], p.origin))
	{
		if (!quiet) Trick_Tell(p, sprintf("Stand on the start (%s) to save the spot.", Trick_Label(k)));
		return FALSE;
	}
	tracebox(p.origin, p.mins, p.maxs, p.origin, MOVE_NOMONSTERS, p);
	if (trace_startsolid || trace_allsolid)
	{
		if (!quiet) Trick_Tell(p, "Need standing room here.");
		return FALSE;
	}
	at = -1;
	for (i = 0; i < TRM_N; ++i)
	{
		m = Trick_Mark(p, i);
		if (!m) return FALSE;
		if (m[7] && m[0] == k) { at = i; break; }
		if (at < 0 && !m[7]) at = i;
	}
	if (at < 0) { at = p.trick_markring; p.trick_markring = (p.trick_markring + 1) % TRM_N; }
	m = Trick_Mark(p, at);
	m[0] = k; m[1] = tr_id[r];
	m[2] = p.origin_x; m[3] = p.origin_y; m[4] = p.origin_z;
	m[5] = p.v_angle_x; m[6] = p.v_angle_y; m[7] = 1;
	Trick_Tell(p, sprintf("Start spot saved on %s. Retry returns here.", Trick_Label(k)));
	stuffcmd(p, "wos_trmark 1\n");
	return TRUE;
};

void(entity p, string action) Trick_MarkCommand =
{
	local float i, n, r;
	local float *m;
	r = p.trick_goal;
	if (!strlen(action) || !strcmp(action, "set")) { Trick_MarkSet(p, FALSE); return; }
	if (!strcmp(action, "clear"))
	{
		i = r ? Trick_MarkFind(p, r) : -1;
		p.trick_leftid = 0;
		if (i >= 0)
		{
			m = Trick_Mark(p, i);
			memfill8((__variant *)m, 0i, (int)(TRM_STRIDE * 4));
			Trick_Tell(p, "Start spot cleared. Retry uses the automatic spot.");
		}
		else Trick_Tell(p, "No saved start spot for this trick.");
		stuffcmd(p, "wos_trmark 0\n");
		return;
	}
	if (!strcmp(action, "status"))
	{
		n = 0;
		for (i = 0; i < TRM_N; ++i)
		{
			m = Trick_Mark(p, i);
			if (!m) break;
			if (!m[7]) continue;
			++n;
			Trick_Log(p, sprintf("start spot on %s at %v", Trick_Label(m[0]), [m[2], m[3], m[4]]));
		}
		Trick_Tell(p, n ? sprintf("%g saved start %s (listed in the console).", n, n == 1 ? "spot" : "spots") : "No saved start spots on this map.");
		return;
	}
	Trick_Tell(p, "!startpos [set|clear|status]");
};

// A save made on the start before leaving it keeps that spot for retries.
void(entity p) Trick_SaveMark =
{
	if (!trick_live || !p.trick_goal || p.trick_exit || p.trick_phase != TR_WAIT || p.rec_sl_hold) return;
	if (Trick_Touching(p, tr_brush[Trick_Gate(p.trick_goal, 0)], p.origin)) Trick_MarkSet(p, TRUE);
};

#include "sv_trickline.qc"

void(entity p) Trick_Reset =
{
	if (p.trl_play && p.rec_wt_hold) SV_WatchRelease(p);
	p.trl_send = p.trl_play = p.trl_n = 0;
	if (p.trick_goal && trick_live)
	{
		p.trick_goal = 0;
		Trick_Hud(p);
	}
	p.trick_goal = p.trick_phase = p.trick_nhit = p.trick_retry = 0;
	p.trick_routesent = 0;          // the client drops its copy with the HUD (TrickUI_Clear)
	Trick_Publish(p);
};

void(entity p, string reason) Trick_Stop =
{
	p.trick_phase = TR_FAIL; p.trick_nhit = 0;
	Trick_Tell(p, reason);
	Trick_Hud(p);
};

// Pack labels: Spawn_Front_Ramp, SW_Yellow_Ramp_6, SW_Yellow_Ramp_7_Spine.
// Match a ramp itself, not its spine or an unrelated gap under it.
float(float k) Trick_IsRamp =
{
	local string label;
	local float at, i, c;
	label = strtolower(bufstr_get(tr_label, k));
	if (strstrofs(label, "under_", 0) == 0) return FALSE;
	at = strstrofs(strcat("_", label), "_ramp", 0);
	if (at < 0) return FALSE;
	i = at + 4;
	if (i == strlen(label)) return TRUE;
	if (str2chr(label, i) != '_' || i + 1 >= strlen(label)) return FALSE;
	for (++i; i < strlen(label); ++i)
	{
		c = str2chr(label, i);
		if (c < '0' || c > '9') return FALSE;
	}
	return TRUE;
};

float(entity p, float r, float step, float k, float stamp) Trick_Permitted =
{
	local string exceptions, key, ramp, label;
	local float at, elapsed;
	if (r == tr_drill) return TRUE;
	exceptions = bufstr_get(tr_pass, r);
	if (strlen(exceptions) > 1)
	{
		key = sprintf("_%02.0f%03.0f", step, k);
		at = strstrofs(exceptions, key, 0);
		if (at >= 0) return str2chr(exceptions, at + 6) == '1';
	}
	if (tr_global[k]) return TRUE;
	// A scoped denial wins. Only the immediately preceding required ramp can forgive a graze.
	if (step <= 1 || !p.trick_ramp) return FALSE;
	if (k == p.trick_ramp)
	{
		elapsed = stamp - p.trick_rampat;
		if (p.run_movetickrate > 0) elapsed *= p.run_movetickrate;
		return elapsed >= 0 && elapsed < 0.5;
	}
	ramp = strtolower(bufstr_get(tr_label, p.trick_ramp));
	label = strtolower(bufstr_get(tr_label, k));
	return !strcmp(label, strcat(ramp, "_spine")) || !strcmp(label, strcat(ramp, "_top"));
};

// Entry dedup is per player and brush, not scoped to one shared trigger wait.
// A command with multiple contacts advances at most one step. A partner
// contact already held from the previous move cannot count as a new entry.
void(entity p, entity t) Trick_Touch =
{
	local float slot, i, k;
	if (!p.trick_goal || p.trick_phase >= TR_FAIL) return;
	slot = num_for_edict(p);
	if (slot < 1 || slot > FS_MAXPLAYERS) return;
	k = t.trick_gate;
	for (i = 0; i < p.trick_nhit; ++i)
		if (tr_hits[slot * TR_CONTACTS + i] == k) return;
	if (p.trick_nhit >= TR_CONTACTS) { Trick_Stop(p, "Too many simultaneous contacts."); return; }
	tr_hits[slot * TR_CONTACTS + p.trick_nhit] = k;
	++p.trick_nhit;
};

// P2618: before the launch a save-lock, noclip, death or teleport only re-arms the start.
// The cleared contact history lets a body already on the start enter it again.
void(entity p) Trick_Rearm =
{
	local float slot;
	slot = num_for_edict(p);
	if (slot < 1 || slot > FS_MAXPLAYERS) return;
	p.trick_warps = p.btl_warps;
	p.trick_nhit = p.trick_launch = 0;
	p.trick_lasttick = -1; p.trick_serial = 1;
	Trick_StoodForget(p);           // a teleport or a load: the places before it are not on this approach
	memfill8((__variant *)&tr_previous[slot * (trick_n + 1)], 0i, (int)(trick_n + 1) * sizeof(float));
	if (p.trick_next) { p.trick_next = 0; Trick_Hud(p); }
};

void(entity p, float r, float ms, float speed, float pb) Trick_Feed =
{
	local float i;
	i = tr_feednext;
	if (strlen(tr_feedname[i])) strunzone(tr_feedname[i]);
	tr_feedname[i] = strzone(TrLine_Name(p));
	if (strlen(tr_feedowner[i])) strunzone(tr_feedowner[i]);
	tr_feedowner[i] = strzone(TrLine_Owner(p));
	tr_feedserial = (tr_feedserial % 800000) + 1; tr_feedkey[i] = tr_feedserial;
	tr_feedroute[i] = r; tr_feedms[i] = ms; tr_feedflags[i] = pb ? 1 : 0; tr_feedat[i] = time; tr_feedwho[i] = p;
	tr_feednext = (i + 1) % TRF_N; tr_feedcount = min(TRF_N, tr_feedcount + 1);
};

void(entity p) Trick_Command =
{
	local float r, i, k, expected, first, active, wrong, entered, n, slot, ms, speed, best, now, stamp;
	local vector v;
	r = p.trick_goal;
	if (time >= p.trick_pubat) Trick_Publish(p);
	if (!r || p.trick_phase >= TR_FAIL || p.trl_play) return;
	if (p.movetype != MOVETYPE_WALK || p.health <= 0 || p.run_pmhold || p.rec_sl_hold || p.rec_wt_hold || p.rec_gh_on || p.btl_warps != p.trick_warps)
	{
		if (!p.trick_exit && p.trick_phase == TR_WAIT) { Trick_Rearm(p); return; }
		Trick_Stop(p, "Attempt interrupted."); return;
	}
	if (p.run_movetickrate && p.trick_lasttick == p.run_movetick) return;
	p.trick_lasttick = p.run_movetick;
	slot = num_for_edict(p);
	if (slot < 1 || slot > FS_MAXPLAYERS) return;
	active = entered = wrong = 0;
	first = Trick_Gate(r, 0); expected = Trick_Gate(r, p.trick_next);
	v = p.velocity; v_z = 0; speed = vlen(v); now = SV_ClockSec(p);
	stamp = p.run_movetickrate > 0 ? p.run_movetick : now;
	++p.trick_serial;
	for (i = 0; i < p.trick_nhit; ++i)
	{
		k = tr_hits[slot * TR_CONTACTS + i];
		if (k == first) active = TRUE;
		if (tr_previous[slot * (trick_n + 1) + k] != p.trick_serial - 1)
		{
			if (k == expected) entered = TRUE;
			else if (p.trick_next && !Trick_Permitted(p, r, p.trick_next, k, stamp)) wrong = k;
		}
		if (k == p.trick_ramp) p.trick_rampat = stamp;
		tr_previous[slot * (trick_n + 1) + k] = p.trick_serial;
	}
	p.trick_nhit = 0;
	if (p.trick_next == 1 && !p.trick_exit)
	{
		if (active && !entered) { p.trick_launch = speed; p.trick_started = now; Trick_Stood(p, now); }
		else
		{
			Trick_Left(p, now);
			if (tr_cap[r] >= 0 && p.trick_launch > tr_cap[r] + 0.01)
			{
				Trick_Stop(p, sprintf("Launch %.1f exceeds %g u/s.", p.trick_launch, tr_cap[r])); return;
			}
			p.trick_start = p.trick_started; p.trick_exit = TRUE; p.trick_phase = TR_RUN;
			TrLine_Sample(p, 0, TRUE);
			if (!entered && !wrong) Trick_Hud(p);
		}
	}
	if (wrong && !entered)
	{
		Trick_Stop(p, sprintf("Touched %s. Expected %s.", Trick_Label(wrong), Trick_Label(expected))); return;
	}
	if (!entered) { if (p.trick_exit) TrLine_Sample(p, Trick_Ms(p), FALSE); return; }
	if (!p.trick_next) { p.trick_started = now; p.trick_launch = speed; }
	p.trick_ramp = 0;
	if (p.trick_next && Trick_IsRamp(expected)) { p.trick_ramp = expected; p.trick_rampat = stamp; }
	++p.trick_next;
	n = Trick_Length(r);
	if (p.trick_next < n)
	{
		if (p.trick_exit) TrLine_Sample(p, Trick_Ms(p), TRUE);
		Trick_Log(p, sprintf("%s %g/%g  Next %g: %s", Trick_Name(r), p.trick_next - 1, n - 1, p.trick_next, Trick_Label(Trick_Gate(r, p.trick_next))));
		Trick_Hud(p); return;
	}
	ms = Trick_Ms(p);
	if (!ms || ms >= 16777215) { Trick_Stop(p, "Invalid duration."); return; }
	p.trick_phase = TR_DONE;
	if (r != tr_drill)
	{
		best = TrStats_Time(p, tr_id[r]);
		TrStats_Finish(p, tr_id[r], ms, speed);
		Trick_Feed(p, r, ms, speed, !best || ms < best);
		Trick_Tell(p, sprintf("%s complete! %.3fs, %.0f u/s.%s", Trick_Name(r), ms * 0.001, speed, (!best || ms < best) ? "  Personal best!" : ""));
	}
	else Trick_Tell(p, sprintf("%s warm-up complete! %g/%g in %.3fs.", Trick_Name(r), n - 1, n - 1, ms * 0.001));
	Trick_Hud(p);
	TrLine_Finish(p, ms, speed);
};
