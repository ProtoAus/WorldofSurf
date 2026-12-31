// P2612. Lobby-local practice only. Each 80-byte row is four float32s
// (ms, exit u/s, finishes, trick id), owner[36], name[28], both NUL padded.
// The whole table has the same SHA256 trailer as TrStats_Read.
#define TRB_ROWS 256
#define TRB_WORDS 20
#define TRB_BYTES (TRB_WORDS * 4)
#define TRB_PAGE 6

float(string text) TrBoard_NameOK =
{
	local float i, c, n;
	n = memstrsize(text);
	if (!n || n > 24 || n != strlen(text)) return FALSE;
	for (i = 0; i < n; ++i)
	{
		c = str2chr(text, i);
		if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) continue;
		if ((c < '0' || c > '9') && c != '_' && c != '-') return FALSE;
	}
	return TRUE;
};

float(string owner) TrBoard_OwnerOK =
{
	return !strcmp(owner, "local") || (memstrsize(owner) == 32 && SV_RecIsHex(owner, 32));
};

float(float ms, float speed, float count) TrBoard_Valid =
{
	return ms >= 1 && ms < 16777215 && ms == floor(ms) && speed >= 0 && speed < 1000000000
		&& count >= 1 && count <= 16777215 && count == floor(count);
};

float(string path, float id, float *rows) TrBoard_Read =
{
	local float n, i, duplicate;
	local float *r;
	local int *words;
	local string owner;
	local hashtable seen;
	n = TrStats_Read(path, rows, TRB_ROWS * TRB_BYTES, "") * TRST_ROW_BYTES / TRB_BYTES;
	if (!n || n != floor(n)) return -1;
	seen = hash_createtab(TRB_ROWS, EV_FLOAT);
	for (i = 0; i < n; ++i)
	{
		r = &rows[i * TRB_WORDS]; words = (int *)r;
		// Prove both terminators before treating disk bytes as strings.
		if (words[12] != 0i || words[19] != 0i || r[3] != id || !TrBoard_Valid(r[0], r[1], r[2])) break;
		owner = (string)&r[4];
		if (!TrBoard_OwnerOK(owner) || !TrBoard_NameOK((string)&r[13])) break;
		duplicate = hash_get(seen, owner, 0, EV_FLOAT);
		if (duplicate) break;
		hash_add(seen, owner, 1, EV_FLOAT);
	}
	hash_destroytab(seen);
	return i == n ? n : -1;
};

// Only confirmed absence is empty. A read-only request can use a verified
// predecessor in the rename gap without moving anything on disk.
float(string path, float id, float *rows, float recover) TrBoard_Load =
{
	local float status, n;
	local string prev;
	status = FS_WritePathStatus(path);
	if (status == 1) return TrBoard_Read(path, id, rows);
	if (status) return -1;
	prev = strcat(path, ".prev");
	status = FS_WritePathStatus(prev);
	if (!status)
	{
		prev = Trick_LegacyPath(path);  // P2618, as TrLine_Load
		return strlen(prev) ? max(0, TrBoard_Read(prev, id, rows)) : 0;
	}
	if (status != 1) return -1;
	n = TrBoard_Read(prev, id, rows);
	if (n > 0 && recover)
	if (frename(prev, path) != 0) return -1;
	return n;
};

// Unix dedicated Sys_remove returns unlink's raw int, unlike the client.
// Check the actual write namespace after removing a validated predecessor.
float(string path) TrBoard_RemovePrevious =
{
	fremove(path);
	return FS_WritePathStatus(path) == 0;
};

float(string path, float *rows, float n, float existing) TrBoard_Save =
{
	local string tmp, prev, hash;
	local int bytes;
	local float f, ok, backup;
	local float *check;
	prev = strcat(path, ".prev");
	tmp = strcat(path, ".", SV_RandHex(4));
	// WRITESTREAM uses a 256-byte filename buffer; the status probe does not.
	if (memstrsize(tmp) >= 256 || FS_WritePathStatus(tmp) != 0 || FS_WritePathStatus(path) != existing) return FALSE;
	backup = FS_WritePathStatus(prev);
	if (backup != 0 && (backup != 1 || !existing)) return FALSE;
	bytes = (int)(n * TRB_BYTES);
	hash = digest_ptr("SHA256", rows, bytes);
	if (strlen(hash) != 64) return FALSE;
	f = fopen(tmp, FS_FILE_WRITESTREAM);
	if (f < 0) return FALSE;
	ok = (fwrite(f, rows, bytes) == bytes);
	if (ok) fputs(f, hash);
	fclose(f);
	check = (float *)memalloc(TRB_ROWS * TRB_BYTES);
	if (!check) ok = FALSE;
	if (ok) ok = (TrStats_Read(tmp, check, bytes, hash) * TRST_ROW_BYTES == (float)bytes);
	if (ok && backup) ok = (TrBoard_Read(prev, rows[3], check) > 0);
	if (check) memfree(check);
	if (ok && backup) ok = TrBoard_RemovePrevious(prev);
	if (ok && existing) ok = (frename(path, prev) == 0);
	if (ok)
	{
		if (frename(tmp, path) == 0) return TRUE;
		if (existing) frename(prev, path);
	}
	fremove(tmp);
	return FALSE;
};

// Native fixed-width sort; ties retain file order in either direction.
strbuf(float *rows, float n, float sort) TrBoard_Order =
{
	local strbuf order;
	local float i, value;
	order = buf_create();
	for (i = 0; i < n; ++i)
	{
		value = rows[i * TRB_WORDS + sort];
		bufstr_add(order, sprintf("%020.9f%03.0f", value, sort ? TRB_ROWS - i : i), TRUE);
	}
	buf_sort(order, 0, sort != 0);
	return order;
};

float(strbuf order, float rank, float sort) TrBoard_Index =
{
	local float index;
	local string key;
	key = bufstr_get(order, rank);
	index = stof(substring(key, strlen(key) - 3, 3));
	return sort ? TRB_ROWS - index : index;
};

// Physical order breaks ties: a runner who reaches the same time later
// must not move ahead of the incumbent. Don't swap a trimmed row with last.
void(float *rows, float at, float n) TrBoard_Drop =
{
	for (; at + 1 < n; ++at)
		memcpy(&rows[at * TRB_WORDS], &rows[(at + 1) * TRB_WORDS], TRB_BYTES);
};

// Admit the challenger only if its best placing beats another row's best
// placing. This protects the leaders of all three boards, not just time.
float(float *rows) TrBoard_Trim =
{
	local float sort, i, j, worst;
	local float *best;
	local strbuf order;
	best = (float *)memalloc((TRB_ROWS + 1) * 4);
	if (!best) return FALSE;
	for (sort = 0; sort < 3; ++sort)
	{
		order = TrBoard_Order(rows, TRB_ROWS + 1, sort);
		for (i = 0; i <= TRB_ROWS; ++i)
		{
			j = TrBoard_Index(order, i, sort);
			if (!sort) best[j] = i;
			else best[j] = min(best[j], i);
		}
		buf_del(order);
	}
	worst = TRB_ROWS;
	for (i = 0; i < TRB_ROWS; ++i)
		if (best[i] > best[worst]) worst = i;
	memfree(best);
	if (worst == TRB_ROWS) return FALSE;
	TrBoard_Drop(rows, worst, TRB_ROWS + 1);
	return TRUE;
};

void(entity p, float id, float ms, float speed) TrBoard_Finish =
{
	local string root, owner, name, path;
	local float *rows;
	local float *r;
	local float i, n, existing, ok;
	if (!TrStats_Id(id) || !TrBoard_Valid(ms, speed, 1)) return;
	if (!FS_StreamFiles() || !checkbuiltin(digest_ptr)) return;
	root = TrLine_Root(id);
	if (!strlen(root)) return;
	path = strcat(root, "board.bin");
	owner = TrLine_Owner(p); name = substring(TrLine_Name(p), 0, 24);
	if (!TrBoard_OwnerOK(owner) || !TrBoard_NameOK(name)) return;
	rows = (float *)memalloc((TRB_ROWS + 1) * TRB_BYTES);
	if (!rows) return;
	n = TrBoard_Load(path, id, rows, TRUE);
	ok = (n >= 0);
	if (ok)
	{
		existing = (FS_WritePathStatus(path) == 1);
		for (i = 0; i < n; ++i)
			if (!strcmp((string)&rows[i * TRB_WORDS + 4], owner)) break;
		r = &rows[i * TRB_WORDS];
		if (i == n)
		{
			memfill8(r, 0i, TRB_BYTES);
			memcpy(&r[4], (void *)owner, (int)strlen(owner));
			r[0] = ms; r[3] = id;
			++n;
		}
		else if (ms < r[0] && i + 1 < n)
		{
			// An improved PB is newest at its new time. Use the spare row.
			memcpy(&rows[n * TRB_WORDS], r, TRB_BYTES);
			TrBoard_Drop(rows, i, n + 1);
			r = &rows[(n - 1) * TRB_WORDS];
		}
		if (!r[2] || ms < r[0])
		{
			memfill8(&r[13], 0i, 28i);
			memcpy(&r[13], (void *)name, (int)strlen(name));
		}
		r[0] = min(r[0], ms);
		r[1] = max(r[1], speed);
		r[2] = min(r[2] + 1, 16777215);
		if (n > TRB_ROWS)
		{
			if (!TrBoard_Trim(rows)) { memfree(rows); return; }
			n = TRB_ROWS;
		}
		ok = TrBoard_Save(path, rows, n, existing);
	}
	memfree(rows);
	if (!ok) dprint("Trick Surf: practice board not saved.\n");
};

float(float *rows, float n) TrBoard_Lead =
{
	local float i, ms;
	ms = rows[0];
	for (i = 1; i < n; ++i) ms = min(ms, rows[i * TRB_WORDS]);
	return ms;
};

void(entity p, float id, float sort, float page) TrBoard_Show =
{
	local string root;
	local float i, n, pages;
	local float *rows;
	local float *r;
	local strbuf order;
	if (!TrStats_Id(id)) return;
	if (sort != 1 && sort != 2) sort = 0;
	root = TrLine_Root(id);
	rows = (float *)memalloc(TRB_ROWS * TRB_BYTES);
	n = 0;
	if (rows && strlen(root) && FS_StreamFiles() && checkbuiltin(digest_ptr))
		n = max(0, TrBoard_Load(strcat(root, "board.bin"), id, rows, FALSE));
	pages = max(1, ceil(n / TRB_PAGE));
	if (!(page >= 1 && page <= pages && page == floor(page))) page = 1;
	stuffcmd(p, sprintf("wos_trboard %.0f %g %g %g %g\n", id, sort, page, pages, n));
	if (n)
	{
		order = TrBoard_Order(rows, n, sort);
		for (i = (page - 1) * TRB_PAGE; i < min(n, page * TRB_PAGE); ++i)
		{
			r = &rows[TrBoard_Index(order, i, sort) * TRB_WORDS];
			stuffcmd(p, sprintf("wos_trrank %.0f %g %s %.0f %.0f %.0f %g\n", id, i + 1, (string)&r[13], r[0], r[1], r[2],
				TrLine_HasRecord((string)&r[4], id, r[0] == TrBoard_Lead(rows, n))));
		}
		buf_del(order);
	}
	if (rows) memfree(rows);
};

// P2618: TAB's three fastest and this player's own place, from the same verified table.
void(entity p, float id, float count) TrBoard_Top =
{
	local string root, owner;
	local float i, n, mine;
	local float *rows;
	local float *r;
	local strbuf order;
	if (!TrStats_Id(id)) return;
	root = TrLine_Root(id);
	rows = (float *)memalloc(TRB_ROWS * TRB_BYTES);
	n = mine = 0;
	if (rows && strlen(root) && FS_StreamFiles() && checkbuiltin(digest_ptr))
		n = max(0, TrBoard_Load(strcat(root, "board.bin"), id, rows, FALSE));
	if (n)
	{
		owner = TrLine_Owner(p);
		order = TrBoard_Order(rows, n, 0);
		for (i = 0; i < n; ++i)
		{
			r = &rows[TrBoard_Index(order, i, 0) * TRB_WORDS];
			if (!mine && !strcmp((string)&r[4], owner)) mine = i + 1;
			if (i < count) stuffcmd(p, sprintf("wos_trtop %.0f %g %s %.0f %.0f %g\n", id, i + 1, (string)&r[13], r[0], r[2], TrLine_HasRecord((string)&r[4], id, !i)));
		}
		buf_del(order);
	}
	stuffcmd(p, sprintf("wos_trtopn %.0f %g %g\n", id, n, mine));
	if (rows) memfree(rows);
};
