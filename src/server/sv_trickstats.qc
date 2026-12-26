// P2600: unranked, map-local practice only. A lobby port owns its own files.
// v1: packed float32 rows (id, ms, horizontal u/s, finishes, favourite),
// followed by 64 ASCII hex digits of SHA256 over the rows. No command tokenizer.
#define TRST_ROWS 8192
#define TRST_STRIDE 5
#define TRST_ROW_BYTES (TRST_STRIDE * 4)
#define TRST_BYTES (TRST_ROWS * TRST_ROW_BYTES)
float *trst_data[FS_MAXPLAYERS + 1];
hashtable trst_index[FS_MAXPLAYERS + 1];
float trst_n[FS_MAXPLAYERS + 1], trst_refs[FS_MAXPLAYERS + 1];
string trst_owner[FS_MAXPLAYERS + 1], trst_path[FS_MAXPLAYERS + 1];
.float trst_cache;

void(entity p) TrStats_Forget =
{
	local float s;
	s = p.trst_cache;
	p.trst_cache = 0;
	if (!s) return;
	trst_refs[s] -= 1;
	if (trst_refs[s]) return;
	hash_destroytab(trst_index[s]);
	memfree(trst_data[s]);
	if (strlen(trst_owner[s])) strunzone(trst_owner[s]);
	if (strlen(trst_path[s])) strunzone(trst_path[s]);
	trst_owner[s] = trst_path[s] = "";
	trst_data[s] = 0;
	trst_n[s] = 0;
};

float(float id) TrStats_Id = { return (id > 0 && id < 999999 && id == floor(id)); };

// P2618: all lobbies on a host share one room, so a map's board and progress don't depend on
// which lobby the directory put it on. A dedicated non-lobby keeps its port's room.
string() Trick_Room =
{
	local float port;
	port = cvar("sv_port");
	if (!(port >= 1 && port <= 65535 && port == floor(port))) return "";
	if (Lobby_Active()) return "lobby";
	return sprintf("p%.0f", port);
};

// A lobby-room path's older per-port copy (this port first, then 27510..27620), read in place.
string(string path) Trick_LegacyPath =
{
	local float i, port;
	local string old;
	if (strstrofs(path, "/lobby/", 0) < 0) return "";
	for (i = -1; i <= 11; ++i)
	{
		port = i < 0 ? cvar("sv_port") : 27510 + 10 * i;
		old = strreplace("/lobby/", sprintf("/p%.0f/", port), path);
		if (FS_WritePathStatus(old) == 1) return old;
	}
	return "";
};

// Also used to read back the staged bytes before touching the previous save.
float(string path, float *rows, int capacity, string expected) TrStats_Read =
{
	local float f, ok;
	local __int64 size;
	local int bytes;
	local void *tail;
	local string hash;
	f = fopen(path, FS_FILE_READSTREAM);
	if (f < 0) return 0;
	size = FS_StreamSize(f);
	if (size <= (__int64)64i || size > (__int64)(capacity + 64i)) { fclose(f); return 0; }
	bytes = (int)size - 64i;
	if (bytes % (int)TRST_ROW_BYTES || fread(f, rows, bytes) != bytes) { fclose(f); return 0; }
	tail = memalloc(68i);
	if (!tail) { fclose(f); return 0; }
	memfill8((__variant *)tail, 0i, 68i);
	ok = (fread(f, tail, 64i) == 64i);
	fclose(f);
	hash = digest_ptr("SHA256", rows, bytes);
	if (strlen(hash) != 64 || strcmp(hash, (string)tail)) ok = FALSE;
	if (strlen(expected) && strcmp(hash, expected)) ok = FALSE;
	memfree(tail);
	return ok ? (float)bytes / TRST_ROW_BYTES : 0;
};

float(float s, string path) TrStats_Load =
{
	local float i, n, status, duplicate;
	local float *r;
	local string key, prev;
	if (!FS_StreamFiles() || !checkbuiltin(digest_ptr)) return FALSE;
	prev = strcat(path, ".prev");
	status = FS_WritePathStatus(path);
	if (!status)
	{
		// Interrupted between the two renames. Never infer absence from fopen.
		status = FS_WritePathStatus(prev);
		if (!status) return TRUE;
		if (status != 1) return FALSE;
		if (frename(prev, path) != 0) return FALSE;
	}
	if (status != 1) return FALSE;
	n = TrStats_Read(path, trst_data[s], TRST_BYTES, "");
	if (!n) return FALSE;
	for (i = 0; i < n; ++i)
	{
		r = &trst_data[s][i * TRST_STRIDE];
		if (!TrStats_Id(r[0]) || !(r[1] >= 0 && r[1] < 1000000000 && r[2] >= 0 && r[2] < 1000000000)) return FALSE;
		if (!(r[3] >= 0 && r[3] <= 16777215 && r[3] == floor(r[3]))) return FALSE;
		if ((r[4] != 0 && r[4] != 1) || (!r[3] && (r[1] || r[2])) || (r[3] && !r[1])) return FALSE;
		key = sprintf("%.0f", r[0]);
		duplicate = hash_get(trst_index[s], key, 0, EV_FLOAT);
		if (duplicate) return FALSE;
		hash_add(trst_index[s], key, i + 1, EV_FLOAT);
	}
	trst_n[s] = n;
	return TRUE;
};

void(entity p, float s) TrStats_Error =
{
	if (strlen(trst_path[s])) strunzone(trst_path[s]);
	trst_path[s] = "";
	sprint(p, PRINT_HIGH, "^3Trick Surf:^7 can't save progress; changes are session only.\n");
};

float(entity p) TrStats_Cache =
{
	local float s, i;
	local string owner, path, room, load;
	s = p.trst_cache;
	// The binding is surfd's verified account/install link generation, not
	// userinfo. A late proof or relink must never import anonymous progress.
	owner = "";
	if (p.acct_state == ACCT_LINKED && strlen(Account_ProvenKey(p)) == 64 && strlen(p.ps_binding) == 32)
	{
		if (s && !strcmp(p.ps_binding, trst_owner[s])) return s;
		if (SV_RecIsHex(p.ps_binding, 32)) owner = p.ps_binding;
	}
	else if (!Lobby_Active())
	{
		if (!strcmp(strtolower(infokey(p, "ip")), "qloopback")) owner = "local";
	}
	if (s)
	{
		if (!strcmp(owner, trst_owner[s])) return s;
		TrStats_Forget(p);
	}
	// Concurrent connections with the same verified owner share one writer.
	s = 0;
	for (i = 1; i <= FS_MAXPLAYERS; ++i)
	{
		if (!trst_refs[i]) { s = i; continue; }
		if (strlen(owner) && !strcmp(owner, trst_owner[i]))
		{
			trst_refs[i] += 1;
			p.trst_cache = i;
			return i;
		}
	}
	if (!s) return 0;
	trst_data[s] = (float *)SV_NumAlloc(TRST_BYTES);
	if (!trst_data[s]) return 0;
	trst_index[s] = hash_createtab(2048, EV_FLOAT);
	trst_refs[s] = 1;
	p.trst_cache = s;
	if (!strlen(owner)) return s;
	trst_owner[s] = strzone(owner);
	if (!PlayStats_MapValid(mapname)) return s;
	room = Trick_Room();
	if (!strcmp(owner, "local")) path = sprintf("data/trickstats-v1/local/%s.bin", mapname);
	else if (strlen(room)) path = sprintf("data/trickstats-v1/%s/%s/%s.bin", room, owner, mapname);
	else return s;
	trst_path[s] = strzone(path);
	load = path;
	if (!FS_WritePathStatus(path)) if (!FS_WritePathStatus(strcat(path, ".prev")))
	{
		load = Trick_LegacyPath(path);
		if (!strlen(load)) load = path;
	}
	if (!TrStats_Load(s, load))
	{
		hash_destroytab(trst_index[s]);
		trst_index[s] = hash_createtab(2048, EV_FLOAT);
		trst_n[s] = 0;
		// Damage in an older port's copy starts the room empty; only the room's own file blocks saving.
		if (!strcmp(load, path)) TrStats_Error(p, s);
	}
	return s;
};

float(float s, string path) TrStats_Save =
{
	local string tmp, prev, hash;
	local float f, ok, status;
	local int bytes;
	local float *check;
	tmp = strcat(path, ".new"); prev = strcat(path, ".prev");
	bytes = (int)(trst_n[s] * TRST_ROW_BYTES);
	hash = digest_ptr("SHA256", trst_data[s], bytes);
	if (strlen(hash) != 64) return FALSE;
	f = fopen(tmp, FS_FILE_WRITESTREAM);
	if (f < 0) return FALSE;
	ok = (fwrite(f, trst_data[s], bytes) == bytes);
	if (ok) fputs(f, hash);
	fclose(f);
	if (!ok) return FALSE;
	check = (float *)memalloc(bytes);
	if (!check) return FALSE;
	ok = (TrStats_Read(tmp, check, bytes, hash) == trst_n[s]);
	memfree(check);
	if (!ok) return FALSE;
	status = FS_WritePathStatus(path);
	if (status == 1)
	{
		fremove(prev);
		if (frename(path, prev) != 0) return FALSE;
	}
	else if (status || FS_WritePathStatus(prev) != 0) return FALSE;
	if (frename(tmp, path) == 0) return TRUE;
	if (status == 1) frename(prev, path);
	return FALSE;
};

float *(entity p, float id, float create) TrStats_Row =
{
	local float s, i;
	local float *r;
	local string key;
	if (!TrStats_Id(id)) return 0;
	s = TrStats_Cache(p);
	if (!s) return 0;
	key = sprintf("%.0f", id);
	i = hash_get(trst_index[s], key, 0, EV_FLOAT);
	if (i) return &trst_data[s][(i - 1) * TRST_STRIDE];
	if (!create || trst_n[s] >= TRST_ROWS) return 0;
	r = &trst_data[s][trst_n[s] * TRST_STRIDE];
	r[0] = id;
	r[1] = r[2] = r[3] = r[4] = 0;
	trst_n[s] += 1;
	hash_add(trst_index[s], key, trst_n[s], EV_FLOAT);
	return r;
};

float(entity p, float id) TrStats_Time = { local float *r; r = TrStats_Row(p, id, FALSE); return r ? r[1] : 0; };
float(entity p, float id) TrStats_Speed = { local float *r; r = TrStats_Row(p, id, FALSE); return r ? r[2] : 0; };
float(entity p, float id) TrStats_Count = { local float *r; r = TrStats_Row(p, id, FALSE); return r ? r[3] : 0; };
float(entity p, float id) TrStats_Fav = { local float *r; r = TrStats_Row(p, id, FALSE); return r ? r[4] : 0; };

void(entity p) TrStats_Store =
{
	local float s;
	s = p.trst_cache;
	if (strlen(trst_path[s]))
	if (!TrStats_Save(s, trst_path[s])) TrStats_Error(p, s);
};

void(entity p, float id) TrStats_Toggle =
{
	local float *r;
	r = TrStats_Row(p, id, TRUE);
	if (!r) return;
	r[4] = !r[4];
	TrStats_Store(p);
};

void(entity p, float id, float ms, float speed) TrStats_Finish =
{
	local float *r;
	if (!(ms > 0 && ms < 1000000000 && speed >= 0 && speed < 1000000000)) return;
	r = TrStats_Row(p, id, TRUE);
	if (!r) return;
	if (!r[1] || ms < r[1]) r[1] = ms;
	r[2] = max(r[2], speed);
	r[3] = min(16777215, r[3] + 1);
	TrStats_Store(p);
};
