// P1568: opt-in loose-disk I/O. FILE_READ still materializes on its first read.
#define FS_FILE_READSTREAM 10
#define FS_FILE_WRITESTREAM 9
#define FS_ARCHIVE_BYTES 1073741823i // signed byte offsets, finite disk bound
#define FS_ARCHIVE_WORK 65536i
string(float fh, int quota) FS_FileSHA256Step = #0:file_sha256_step;
__int64(float fh) FS_StreamSize = #0:fsize64;
float(string path) FS_WritePathStatus = #0:fwritepathstatus;

// P1617: asked once -- the archive stream calls this every frame and checkextension prints at developer 1
// (pr_cmds.c:7676), 99% of every lobby log. The declared local keeps fteqcc's frame for this function off
// the state global, which a temporaries-only frame covered and the VM reset on return: tools/qcframes.py.
float fs_streamfiles_state;     // 0 not asked yet, 1 yes, -1 no
float() FS_StreamFiles =
{
	local float ok;
	if (!fs_streamfiles_state)
	{
		ok = checkextension("FTESURF_QC_FILESTREAM_HASH");
		if (ok) ok = checkbuiltin(FS_FileSHA256Step);
		if (ok) ok = checkbuiltin(FS_StreamSize);
		if (ok) ok = checkbuiltin(FS_WritePathStatus);
		fs_streamfiles_state = ok ? 1 : -1;
	}
	return fs_streamfiles_state > 0;
};

// A decimal wire/sidecar field, never a float32 byte count.
int(string value) FS_ArchiveSize =
{
	local int n;
	n = stoi(value);
	if (n < 1i || n > FS_ARCHIVE_BYTES) return 0i;
	if (strcmp(value, itos(n))) return 0i;
	return n;
};

/*
  P3045: OLD AND NEW AHOP TIMES IN ONE FOLDER.  The new ahop (FS_MoverAhop) is another movement than the one before it, and
  both leave their recordings in data/runs/<map>/<leg>/.  A recording says which one made it ("pmpin pmsrcver=27"), and
  nothing that picks a best run, counts a rank or prunes by time compares the two.
*/
// The movement number a recording names, 0 when it names none (all of those are old).
float(float fh) FS_RecMoverIn =
{
	local float i, v, p;
	local string l;

	v = 0;
	for (i = 0; i < 64; i = i + 1)
	{
		l = fgets(fh);
		if (!l || !strcmp(l, "begin"))
			break;
		if (strcmp(substring(l, 0, 6), "pmpin "))
			continue;
		p = strstrofs(l, "pmsrcver=", 0);
		if (p >= 0)
			v = stof(substring(l, p + 9, 8));
		break;
	}
	return v;
};

float(string path) FS_RecMover =
{
	local float fh, v;

	fh = fopen(path, FS_StreamFiles() ? FS_FILE_READSTREAM : FILE_READ);
	if (fh < 0)
		return 0;
	v = FS_RecMoverIn(fh);
	fclose(fh);
	return v;
};

// Can this map's folder hold both?  FALSE everywhere else, where no recording is opened to ask.
float(string map) FS_AhopSplit =
{
	if (FS_MoverAhop(stof(serverkey("pm_sourceversion"))) || !strcmp(serverkey("gamemode"), "ahop"))
		return TRUE;
	return !strcmp(substring(map, 0, 5), "ahop_");
};

// Is this movement number of the same kind as the server's?
float(float mover) FS_MoverMine =
{
	return FS_MoverAhop(mover) == FS_MoverAhop(stof(serverkey("pm_sourceversion")));
};

#ifdef CSQC
float fs_recmine_tab;           // path -> movement number + 1: a finish card asks for a whole folder in mid run
#endif
// May this recording be compared with a run made here?
float(string map, string path) FS_RecMine =
{
	local float v;

	if (!FS_AhopSplit(map))
		return TRUE;
#ifdef CSQC
	if (!fs_recmine_tab)
		fs_recmine_tab = hash_createtab(256, EV_FLOAT);
	v = hash_get(fs_recmine_tab, path, 0, EV_FLOAT);
	if (!v)
	{
		v = FS_RecMover(path) + 1;
		hash_add(fs_recmine_tab, path, v, HASH_REPLACE | EV_FLOAT);
	}
	v = v - 1;
#else
	v = FS_RecMover(path);
#endif
	return FS_MoverMine(v);
};
