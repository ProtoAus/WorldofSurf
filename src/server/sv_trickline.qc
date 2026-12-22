// P2612. Separate practice files: header (id, count, ms, name[28]) then
// 10-float rows (ms, origin xyz, pitch, yaw, duck, step, cut, reserved).
// Never parse or submit these as race recordings. Only the server writes poses.
float *trl_capture[FS_MAXPLAYERS + 1];
float *trl_out[FS_MAXPLAYERS + 1];
.float trl_n, trl_period, trl_warp, trl_outat, trl_send, trl_kind, trl_ask, trl_boardat;
.float trl_play, trl_deadline;
.string trl_guest, trl_bound;
.float trl_checkat, trl_cursor;
// Anonymous connections cannot get a durable PB back. Keep their 16 most
// recently set lines in memory instead of leaving unreachable files behind.
#define TRL_RECENT 16
float *trl_recent[(FS_MAXPLAYERS + 1) * TRL_RECENT];

void(entity p) TrLine_ForgetGuest =
{
	local float i, base;
	base = num_for_edict(p) * TRL_RECENT;
	for (i = base; i < base + TRL_RECENT; ++i)
	{
		if (trl_recent[i]) memfree(trl_recent[i]);
		trl_recent[i] = 0;
	}
	p.trl_cursor = 0;
};

string(entity p) TrLine_Owner =
{
	local float s;
	local string owner;
	s = TrStats_Cache(p);
	owner = s ? trst_owner[s] : "";
	if (strcmp(owner, p.trl_bound))
	{
		if (strlen(p.trl_bound)) strunzone(p.trl_bound);
		p.trl_bound = strlen(owner) ? strzone(owner) : "";
		if (strlen(p.trl_guest))
		{
			TrLine_ForgetGuest(p);
			strunzone(p.trl_guest); p.trl_guest = "";
		}
		if (p.trl_kind == TL_PB) p.trl_send = 0;
		if (p.trick_goal) stuffcmd(p, sprintf("wos_trmissing %.0f 2\n", tr_id[p.trick_goal]));
	}
	p.trl_checkat = time + 1;
	if (strlen(owner)) return owner;
	if (!strlen(p.trl_guest)) p.trl_guest = strzone(SV_RandHex(16));
	return p.trl_guest;
};

float(entity p, float id, float *data, float write) TrLine_Guest =
{
	local float i, base, slot;
	local float *line;
	local int bytes;
	base = num_for_edict(p) * TRL_RECENT; slot = -1;
	for (i = base; i < base + TRL_RECENT; ++i)
	if (trl_recent[i])
	if (trl_recent[i][0] == id) { slot = i; break; }
	if (!write)
	{
		if (slot < 0) return 0;
		line = trl_recent[slot];
		memcpy(data, line, (int)((line[1] + 1) * 40));
		return line[2];
	}
	if (slot >= 0)
	{
		if (trl_recent[slot][2] <= data[2]) return 0;
	}
	else if (TrStats_Time(p, id) && TrStats_Time(p, id) < data[2]) return 0;
	bytes = (int)((data[1] + 1) * 40);
	line = (float *)memalloc(bytes);
	if (!line) return -1;
	memcpy(line, data, bytes);
	if (slot < 0) { slot = base + p.trl_cursor; p.trl_cursor = (p.trl_cursor + 1) % TRL_RECENT; }
	if (trl_recent[slot]) memfree(trl_recent[slot]);
	trl_recent[slot] = line;
	return data[2];
};

string(entity p) TrLine_Name =
{
	local string raw, clean;
	local float i, c;
	raw = strdecolorize(p.netname); clean = "";
	for (i = 0; i < min(24, strlen(raw)); ++i)
	{
		c = str2chr(raw, i);
		if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-')
			clean = strcat(clean, substring(raw, i, 1));
		else if (strlen(clean)) clean = strcat(clean, "_");
	}
	return strlen(clean) ? clean : "Surfer";
};

string(float id) TrLine_Root =
{
	local string room;
	if (!trick_live || !TrStats_Id(id) || !FS_StreamFiles() || !checkbuiltin(digest_ptr)) return "";
	room = Trick_Room();
	if (!strlen(room))
	{
		if (Lobby_Active()) return "";
		room = "local";
	}
	return sprintf("data/tricklines-v1/%s/%s/%s/%.0f/", room, mapname, substring(Trick_Digest(), 0, 12), id);
};

#include "sv_trickboard.qc"

string(entity p, float id, float kind) TrLine_Path =
{
	local string root, owner;
	root = TrLine_Root(id);
	if (!strlen(root)) return "";
	if (kind == TL_WR) return strcat(root, "best.bin");
	owner = TrLine_Owner(p);
	return TrBoard_OwnerOK(owner) ? strcat(root, owner, ".bin") : "";
};

// A malformed or inaccessible primary must never look like an unclaimed time.
float(string path, float id, float *data) TrLine_Load =
{
	local float n, i, last, step, status, bytes, recover;
	local float *r;
	local string prev;
	if (!strlen(path)) return -1;
	status = FS_WritePathStatus(path); recover = FALSE; prev = "";
	if (!status)
	{
		prev = strcat(path, ".prev"); status = FS_WritePathStatus(prev);
		if (!status)
		{
			// P2618: a port's older copy, read in place; damage there is no reason to refuse the room.
			prev = Trick_LegacyPath(path);
			return strlen(prev) ? max(0, TrLine_Load(prev, id, data)) : 0;
		}
		recover = TRUE;
	}
	if (status != 1) return -1;
	bytes = TrStats_Read(recover ? prev : path, data, TL_BYTES, "") * TRST_ROW_BYTES;
	if (bytes < 120 || data[0] != id || ((int *)data)[9] != 0i) return -1;
	if (!TrBoard_NameOK((string)&data[3])) return -1;
	n = data[1];
	if (!(n >= 2 && n <= TL_MAX && n == floor(n) && bytes == (n + 1) * 40)) return -1;
	last = -1; step = 1;
	for (i = 1; i <= n; ++i)
	{
		r = &data[i * 10];
		if (!(r[0] > last && r[0] == floor(r[0]) && r[0] < 16777215 && fabs(r[1]) <= 131072 && fabs(r[2]) <= 131072 && fabs(r[3]) <= 131072 &&
		      fabs(r[4]) <= 360 && fabs(r[5]) <= 360 && (r[6] == 0 || r[6] == 1) && r[7] >= step && r[7] == floor(r[7]) && r[7] <= 9999 && (r[8] == 0 || r[8] == 1) && r[9] == 0)) return -1;
		last = r[0]; step = r[7];
	}
	if (data[10] != 0 || data[2] != last) return -1;
	if (recover) if (frename(prev, path) != 0) return -1;
	return last;
};

float(string path, float *data, float *verify, float had) TrLine_Save =
{
	local string tmp, prev, hash;
	local int bytes;
	local float f, ok;
	tmp = strcat(path, ".", SV_RandHex(4)); prev = strcat(path, ".prev");
	bytes = (int)((data[1] + 1) * 40);
	hash = digest_ptr("SHA256", data, bytes);
	if (strlen(hash) != 64 || memstrsize(tmp) >= 256 || FS_WritePathStatus(tmp)) return FALSE;
	f = fopen(tmp, FS_FILE_WRITESTREAM);
	if (f < 0) return FALSE;
	ok = (fwrite(f, data, bytes) == bytes);
	if (ok) fputs(f, hash);
	fclose(f);
	if (ok) ok = (TrLine_Load(tmp, data[0], verify) == data[2]);
	if (ok) ok = !strcmp(hash, digest_ptr("SHA256", verify, bytes));
	if (ok && had && FS_WritePathStatus(prev) == 1)
	{
		ok = (TrLine_Load(prev, data[0], verify) > 0);
		if (ok) ok = TrBoard_RemovePrevious(prev);
	}
	if (FS_WritePathStatus(prev) || FS_WritePathStatus(path) != (had ? 1 : 0)) ok = FALSE;
	if (ok && had) ok = (frename(path, prev) == 0);
	if (ok)
	{
		if (!frename(tmp, path)) return TRUE;
		if (had) frename(prev, path);
	}
	fremove(tmp);
	return FALSE;
};

void(entity p) TrLine_Free =
{
	local float s;
	s = num_for_edict(p);
	if (s < 1 || s > FS_MAXPLAYERS) return;
	if (trl_capture[s]) memfree(trl_capture[s]);
	if (trl_out[s]) memfree(trl_out[s]);
	trl_capture[s] = 0; trl_out[s] = 0;
	if (strlen(p.trl_guest)) strunzone(p.trl_guest);
	if (strlen(p.trl_bound)) strunzone(p.trl_bound);
	TrLine_ForgetGuest(p);
	p.trl_bound = p.trl_guest = ""; p.trl_n = p.trl_send = p.trl_play = p.trl_ask = p.trl_boardat = 0;
};

// Sample on the same movement commands as the gate recognizer. Always retain
// transitions and cuts. Thin older samples if a long route fills the buffer.
void(entity p, float ms, float force) TrLine_Sample =
{
	local float s, n, i, j, cut, dist;
	local float *data;
	local float *r;
	local vector d;
	s = num_for_edict(p); n = p.trl_n;
	if (s < 1 || s > FS_MAXPLAYERS || n < 0) return;
	if (!n)
	{
		if (!trl_capture[s]) trl_capture[s] = (float *)memalloc(TL_BYTES);
		if (!trl_capture[s]) { p.trl_n = -1; return; }
		p.trl_period = 40; p.trl_warp = p.trick_warps;
	}
	data = trl_capture[s]; cut = (p.trl_warp != p.trick_warps);
	if (n)
	{
		r = &data[n * 10];
		d = p.origin - [r[1], r[2], r[3]]; dist = vlen(d);
		if (dist > 64 + (ms - r[0]) * 10) cut = TRUE;
		if (!force && !cut && ms - r[0] < p.trl_period) return;
		if (ms <= r[0]) { cut = max(cut, r[8]); --n; }
	}
	if (n >= TL_MAX)
	{
		j = 1;
		for (i = 2; i <= n; ++i)
		{
			r = &data[i * 10];
			if (i < n)
				if (!(i & 1) && !r[8] && !r[18] && r[7] == data[(i-1)*10+7]) continue;
			++j;
			if (j != i) memcpy(&data[j*10], r, 40i);
		}
		if (j == n) { p.trl_n = -1; return; }
		n = j; p.trl_period *= 2;
	}
	p.trl_n = n + 1; p.trl_warp = p.trick_warps;
	r = &data[(n + 1) * 10];
	r[0] = ms; r[1] = p.origin_x; r[2] = p.origin_y; r[3] = p.origin_z;
	r[4] = anglemod(p.v_angle_x + 180) - 180; r[5] = anglemod(p.v_angle_y);
	r[6] = (p.pmove_flags & PMF_DUCKED) != 0; r[7] = p.trick_next; r[8] = cut; r[9] = 0;
};

// One bounded private queue per player. Loading happens on selection or
// replacement, never on every tick; a new choice cancels any unsent suffix.
void(entity p, float kind, float quiet) TrLine_Queue =
{
	local float s, id, ms;
	s = num_for_edict(p);
	if (!p.trick_goal || s < 1 || s > FS_MAXPLAYERS) return;
	p.trl_send = 0; id = tr_id[p.trick_goal];
	if (!trl_out[s]) trl_out[s] = (float *)memalloc(TL_BYTES);
	if (!trl_out[s]) return;
	TrLine_Owner(p);
	if (kind == TL_PB && !strlen(p.trl_bound)) ms = TrLine_Guest(p, id, trl_out[s], FALSE);
	else ms = TrLine_Load(TrLine_Path(p, id, kind), id, trl_out[s]);
	if (ms <= 0)
	{
		if (ms < 0 || !quiet) Trick_Tell(p, ms < 0 ? "Recording unavailable." : "No recording yet. Finish this trick to set a line.");
		stuffcmd(p, sprintf("wos_trmissing %.0f %g\n", id, kind));
		return;
	}
	p.trl_kind = kind; p.trl_send = 1; p.trl_outat = time;
};

void(entity p) TrLine_Release =
{
	if (!p.trl_play) return;
	if (p.rec_wt_hold) SV_WatchRelease(p);
	stuffcmd(p, sprintf("wos_trview 0 %.0f\n", p.trl_play));
	p.trl_play = 0;
};

float(string c, float argc) TrLine_Request =
{
	local float mode, id, serial;
	if (strcmp(c, "trline") && strcmp(c, "trboard") && strcmp(c, "trview")) return FALSE;
	if (!self.run_inserver || !self.trick_goal || strcmp(self.classname, "player") || !trick_live || argc < 2) return TRUE;
	id = tr_id[self.trick_goal];
	mode = stof(argv(1));
	if (!strcmp(c, "trview"))
	{
		if (argc != 4 || stof(argv(3)) != id) return TRUE;
		serial = stof(argv(2));
		if (!(serial >= 1 && serial <= 999999 && serial == floor(serial))) return TRUE;
		if (self.trl_play != serial && self.trl_play) return TRUE;
		if (!mode) { TrLine_Release(self); return TRUE; }
		if (self.trl_play) { self.trl_deadline = time + 10; return TRUE; }
		if (mode != 1) return TRUE; // A late keepalive must not freeze the player again.
		if (self.rec_wt_hold || self.rec_gh_on || self.run_sp_phase || self.rec_sl_hold || self.run_tas_mode || self.health <= 0) return TRUE;
		SV_WatchHold(self, TRUE, FALSE);
		if (!self.rec_wt_hold) return TRUE;
		if (self.trick_phase == TR_RUN)
		{
			self.trick_phase = TR_FAIL; self.trick_nhit = 0;
			Trick_Hud(self);
		}
		self.trl_play = serial; self.trl_deadline = time + 10;
		stuffcmd(self, sprintf("wos_trview %.0f %.0f\n", id, serial));
		return TRUE;
	}
	if (!strcmp(c, "trboard") && argc == 3)
	{
		if (time < self.trl_boardat) return TRUE;
		self.trl_boardat = time + 0.25;
		TrBoard_Show(self, id, mode, stof(argv(2)));
		return TRUE;
	}
	if (strcmp(c, "trline") || argc != 4 || stof(argv(2)) != id) return TRUE;
	if ((mode == TL_WR || mode == TL_PB) && time >= self.trl_ask)
	{
		self.trl_ask = time + 0.25;
		TrLine_Queue(self, mode, stof(argv(3)));
	}
	return TRUE;
};

void(entity p) TrLine_Pump =
{
	local float *data;
	local float *r;
	local float i, n, s;
	local entity old;
	if (p.trick_goal && time >= p.trl_checkat) TrLine_Owner(p);
	if (p.trl_play)
	{
		if (!p.rec_wt_hold || time >= p.trl_deadline) TrLine_Release(p);
	}
	if (!p.trl_send || time < p.trl_outat) return;
	s = num_for_edict(p);
	if (s < 1 || s > FS_MAXPLAYERS) return;
	data = trl_out[s];
	if (!data) { p.trl_send = 0; return; }
	if (!p.trick_goal || tr_id[p.trick_goal] != data[0]) { p.trl_send = 0; return; }
	n = min(TL_CHUNK, data[1] - p.trl_send + 1);
	old = msg_entity; msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET); WriteByte(MSG_MULTICAST, TL_EV_LINE);
	WriteLong(MSG_MULTICAST, data[0]); WriteByte(MSG_MULTICAST, p.trl_kind);
	WriteShort(MSG_MULTICAST, data[1]); WriteShort(MSG_MULTICAST, p.trl_send); WriteByte(MSG_MULTICAST, n);
	if (p.trl_send == 1) WriteString(MSG_MULTICAST, (string)&data[3]);
	for (i = 0; i < n; ++i)
	{
		r = &data[(p.trl_send + i) * 10];
		WriteLong(MSG_MULTICAST, r[0]);
		WriteFloat(MSG_MULTICAST, r[1]); WriteFloat(MSG_MULTICAST, r[2]); WriteFloat(MSG_MULTICAST, r[3]);
		WriteShort(MSG_MULTICAST, rint(r[4] * 64)); WriteShort(MSG_MULTICAST, rint(r[5] * 64));
		WriteByte(MSG_MULTICAST, r[6] + 2 * r[8]); WriteShort(MSG_MULTICAST, r[7]);
	}
	multicast('0 0 0', SH_MC_ONE); msg_entity = old;
	p.trl_send += n; p.trl_outat = time + 0.05;
	if (p.trl_send > data[1]) p.trl_send = 0;
};

void(entity p, float ms, float speed) TrLine_Finish =
{
	local float *data;
	local float *check;
	local float id, kind, old, installed, personal, failed, i;
	local string path, name;
	local entity otherplayer;
	id = tr_id[p.trick_goal];
	TrLine_Sample(p, ms, TRUE);
	TrBoard_Finish(p, id, ms, speed);
	if (p.trl_n < 2) { Trick_Tell(p, "No complete movement recording."); return; }
	data = trl_capture[num_for_edict(p)];
	check = (float *)memalloc(TL_BYTES);
	if (!check) return;
	memfill8(data, 0i, 40i); data[0] = id; data[1] = p.trl_n; data[2] = ms;
	name = TrLine_Name(p); memcpy(&data[3], (void *)name, (int)strlen(name));
	installed = personal = failed = FALSE;
	for (kind = TL_WR; kind <= TL_PB; ++kind)
	{
		if (kind == TL_PB && !strlen(p.trl_bound))
		{
			old = TrLine_Guest(p, id, data, TRUE);
			if (old < 0) failed = TRUE;
			if (old > 0) personal = TRUE;
			continue;
		}
		path = TrLine_Path(p, id, kind); old = TrLine_Load(path, id, check);
		if (old > 0 && ms >= old) continue;
		// QC evaluates both sides of ||. A refused primary must never rotate.
		if (old < 0) { failed = TRUE; continue; }
		// The file itself, not `old`: a recovered or older per-port copy says nothing about this path.
		if (!TrLine_Save(path, data, check, FS_WritePathStatus(path) == 1)) { failed = TRUE; continue; }
		if (kind == TL_WR) installed = TRUE;
		else personal = TRUE;
	}
	memfree(check);
	if (failed) Trick_Tell(p, "Could not save a recording. Previous line preserved.");
	if (installed)
	{
		Trick_Tell(p, "New lobby record! Watch it or race its ghost from the trick browser.");
		i = (tr_feednext - 1 + TRF_N) % TRF_N;
		if (tr_feedwho[i] == p) tr_feedflags[i] = tr_feedflags[i] | 2;
	}
	else if (personal) Trick_Tell(p, "Personal line saved. Watch PB replays it.");
	for (otherplayer = SV_PlNext(world); otherplayer; otherplayer = SV_PlNext(otherplayer))
	if (otherplayer.trick_goal == p.trick_goal && otherplayer.run_inserver)
	{
		if (installed) stuffcmd(otherplayer, sprintf("wos_trnew %.0f 1\n", id));
		if (personal && (otherplayer == p || !strcmp(TrLine_Owner(otherplayer), TrLine_Owner(p))))
			stuffcmd(otherplayer, sprintf("wos_trnew %.0f 2\n", id));
	}
};
