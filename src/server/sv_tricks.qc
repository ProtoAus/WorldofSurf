/* P2600: Trick Surf practice. Packs are provisioned by the server operator,
   not fetched from the network in a frame or accepted from the client.
   Each map gets a VM. Strings live in buffers, never in large QC globals.
   See tools/trickpack.py for the import format and the byte-level pins. */
#define TR_CONTACTS 16
#define TR_PAGE 6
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
float *tr_results;
float *tr_previous;
vector tr_from, tr_aim;

void(entity p, string text) Trick_Tell =
{
	sprint(p, PRINT_CHAT, strcat("^5Trick Surf:^7 ", text, "\n"));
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
	tr_global = (float *)memalloc((int)(gates + 1) * sizeof(float));
	tr_hits = (float *)memalloc((int)((FS_MAXPLAYERS + 1) * TR_CONTACTS) * sizeof(float));
	tr_previous = (float *)memalloc((int)((FS_MAXPLAYERS + 1) * (gates + 1)) * sizeof(float));
	tr_id = (float *)memalloc((int)(cnt + 2) * sizeof(float));
	tr_tier = (float *)memalloc((int)(cnt + 2) * sizeof(float));
	tr_cap = (float *)memalloc((int)(cnt + 2) * sizeof(float));
	tr_results = (float *)memalloc((int)(cnt + 1) * sizeof(float));
	if (!tr_brush || !tr_global || !tr_hits || !tr_id || !tr_tier || !tr_cap || !tr_results || !tr_previous) return FALSE;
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

void(entity p) Trick_Help =
{
	if (tr_count > 1) Trick_Tell(p, sprintf("%g routes from trick.surf. !tricks [search], !trick <id or slug>, !route, !pb, !fav, !r, !trick off.", tr_count));
	else Trick_Tell(p, "Starter set only. Join Trick Surf for the full catalogue. !route, !r, !trick off.");
	Trick_Tell(p, "!ttop shows lobby records. !tline, !twatch or !tghost: fastest by default, or add pb / off.");
	Trick_Tell(p, sprintf("Unranked practice. !trick for %s%s", Trick_Name(tr_drill), !strcmp(mapname, TRICK_JUNGLE) ? ", !fish for Fish (19 steps)." : "."));
};

float(entity p) Trick_Ms =
{
	if (!p.trick_exit) return 0;
	return bound(0, rint((SV_ClockSec(p) - p.trick_start) * 1000), 16777215);
};

void(entity p) Trick_Hud =
{
	local float r, n, k, after;
	local vector c, halfsize, preview, extent;
	local entity brush;
	r = p.trick_goal;
	if (!r) { stuffcmd(p, "wos_trhud 0 0 0 0 0 0 0 0 0 0 None None 0\n"); return; }
	n = Trick_Length(r);
	k = Trick_Gate(r, min(n - 1, p.trick_next)); c = Trick_Center(k);
	// P2609: one reliable snapshot per transition, no streamed entities or per-frame queries.
	// These are brush bounds for guidance; only actual engine contacts advance a step.
	brush = tr_brush[k]; halfsize = (brush.absmax - brush.absmin) * 0.5;
	preview = extent = '0 0 0';
	if (p.trick_next + 1 < n && p.trick_phase <= TR_RUN)
	{
		after = Trick_Gate(r, p.trick_next + 1);
		brush = tr_brush[after]; preview = Trick_Center(after);
		extent = (brush.absmax - brush.absmin) * 0.5;
	}
	stuffcmd(p, strcat(sprintf("wos_trhud %.0f %g %g %g %g %.0f %g ",
		tr_id[r], p.trick_next, n, tr_tier[r], tr_cap[r], Trick_Ms(p), p.trick_phase),
		sprintf("%.1f %.1f %.1f %s %s %.0f ", c_x, c_y, c_z, bufstr_get(tr_title, r), bufstr_get(tr_label, k), TrStats_Time(p, tr_id[r])),
		sprintf("%.1f %.1f %.1f ", halfsize_x, halfsize_y, halfsize_z),
		sprintf("%.1f %.1f %.1f %.1f %.1f %.1f\n", preview_x, preview_y, preview_z, extent_x, extent_y, extent_z)));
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
};

void(entity p, string reason) Trick_Stop =
{
	p.trick_phase = TR_FAIL; p.trick_nhit = 0;
	Trick_Tell(p, strcat(reason, "  !r to retry."));
	Trick_Hud(p);
};

float(float r, float step, float k) Trick_Permitted =
{
	local string exceptions, key;
	local float at;
	if (r == tr_drill) return TRUE;
	exceptions = bufstr_get(tr_pass, r);
	if (strlen(exceptions) > 1)
	{
		key = sprintf("_%02.0f%03.0f", step, k);
		at = strstrofs(exceptions, key, 0);
		if (at >= 0) return str2chr(exceptions, at + 6) == '1';
	}
	return tr_global[k];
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

void(entity p) Trick_Command =
{
	local float r, i, k, expected, first, active, wrong, entered, n, slot, ms, speed, best, now;
	local vector v;
	r = p.trick_goal;
	if (!r || p.trick_phase >= TR_FAIL || p.trl_play) return;
	if (p.movetype != MOVETYPE_WALK || p.health <= 0 || p.run_pmhold || p.rec_sl_hold || p.rec_wt_hold || p.rec_gh_on || p.btl_warps != p.trick_warps)
	{
		Trick_Stop(p, "Attempt interrupted."); return;
	}
	if (p.run_movetickrate && p.trick_lasttick == p.run_movetick) return;
	p.trick_lasttick = p.run_movetick;
	slot = num_for_edict(p);
	if (slot < 1 || slot > FS_MAXPLAYERS) return;
	active = entered = wrong = 0;
	first = Trick_Gate(r, 0); expected = Trick_Gate(r, p.trick_next);
	v = p.velocity; v_z = 0; speed = vlen(v); now = SV_ClockSec(p);
	++p.trick_serial;
	for (i = 0; i < p.trick_nhit; ++i)
	{
		k = tr_hits[slot * TR_CONTACTS + i];
		if (k == first) active = TRUE;
		if (tr_previous[slot * (trick_n + 1) + k] != p.trick_serial - 1)
		{
			if (k == expected) entered = TRUE;
			else if (p.trick_next && !Trick_Permitted(r, p.trick_next, k)) wrong = k;
		}
		tr_previous[slot * (trick_n + 1) + k] = p.trick_serial;
	}
	p.trick_nhit = 0;
	if (p.trick_next == 1 && !p.trick_exit)
	{
		if (active && !entered) { p.trick_launch = speed; p.trick_started = now; }
		else
		{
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
	++p.trick_next;
	n = Trick_Length(r);
	if (p.trick_next < n)
	{
		if (p.trick_exit) TrLine_Sample(p, Trick_Ms(p), TRUE);
		Trick_Tell(p, sprintf("%s %g/%g  Next: %s", Trick_Name(r), p.trick_next, n, Trick_Label(Trick_Gate(r, p.trick_next))));
		Trick_Hud(p); return;
	}
	ms = Trick_Ms(p);
	if (!ms || ms >= 16777215) { Trick_Stop(p, "Invalid duration."); return; }
	p.trick_phase = TR_DONE;
	if (r != tr_drill)
	{
		best = TrStats_Time(p, tr_id[r]);
		TrStats_Finish(p, tr_id[r], ms, speed);
		Trick_Tell(p, sprintf("%s complete! %.3fs, %.0f u/s%s.  !r to retry.", Trick_Name(r), ms * 0.001, speed, (!best || ms < best) ? "  Personal best" : ""));
	}
	else Trick_Tell(p, sprintf("%s practice complete! %g/%g in %.3fs.  !r to retry.", Trick_Name(r), n, n, ms * 0.001));
	Trick_Hud(p);
	TrLine_Finish(p, ms, speed);
};
