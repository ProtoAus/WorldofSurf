// P1339: per-map replay-baked geometry + content-addressed atlas, on request.
// Same multiply overlay/close lift as P1335; downloading never enables marks/dirt.
// Download caches live in data/gfx/rampwear/, inside the QC write sandbox.
// ASCII transport + existing binary builtins avoids global HTTP-picture limits.
#define RW_BASE "https://play.proto.bar/ftesurf/media/rampwear/"

float() Online_NextReq;
void() RampWear_Load;
void() RampWear_Free;
void() RampWear_Mesh;
void() RampWear_Install;
void() RampWear_Register;
string rw_map, rw_shader, rw_texture;
float rw_modern;
float rw_n, rw_ntri, rw_lift, rw_alloc, rw_imgw, rw_imgh;
vector *rw_cen;
vector *rw_pos;
vector *rw_st;
vector *rw_nrm;
float *rw_rad;
float *rw_first;
float *rw_cnt;
float rw_req, rw_at;
string rw_reqmap, rw_tried;
float rw_getatlas, rw_decoding;
string rw_hash;
int *rw_encoded;
int *rw_decoded;
int rw_encodedlen, rw_decodedlen, rw_offset, rw_bytepos, rw_width, rw_height;
string(string digest, void *data, int length) rw_digest_ptr = #0:digest_ptr;
// P2717: the engine keeps the triangles and draws the ramps each view can see (its PVS, as the world and decals).
float(string shadername, void *verts, int *tris, int surfs) rw_mesh_set = #0:worldmesh_set;
float(float reach) rw_mesh_draw = #0:worldmesh_draw;
vector() rw_mesh_stats = #0:worldmesh_stats;
vector(string picname) rw_size_async = #0:drawgetimagesize_async;    // P2746
float *rw_vert;                 // xyz, st, rgba, three to a triangle: worldmesh_set's and addtrisoup_simple's
int *rw_tris;                   // triangles of each surface
int *rw_index;                  // 0, 1, 2...: only an engine without worldmesh_set reads it
float rw_mesh;                  // 1 the engine has the mesh, 0 this file draws
// P2746: the file being read: checked and kept as it goes, some lines a frame, then handed to the names above.
float rr_on;                    // 0 none, 1 the map's own file, 2 a download, checked only
float rr_fh, rr_ns, rr_nt, rr_s, rr_t, rr_left, rr_lift, rr_net, rr_imgw, rr_imgh;
string rr_map, rr_hash;
vector *rr_cen;
vector *rr_pos;
vector *rr_st;
vector *rr_nrm;
float *rr_rad;
float *rr_first;
float *rr_cnt;
float *rr_vert;
int *rr_index;
float rw_force;                 // rampwear_download was typed: fetch the picture even when it is here

float(string name) RampWear_MapOK =
{
	local float i, ch;
	if (strlen(name) < 1 || strlen(name) > 64) return FALSE;
	for (i = 0; i < strlen(name); i = i + 1)
	{
		ch = str2chr(name, i);
		if (!((ch >= 97 && ch <= 122) || (ch >= 48 && ch <= 57) || ch == 95 || ch == 45))
			return FALSE;
	}
	return TRUE;
};

float(string text) RampWear_HashOK =
{
	local float i, ch;
	if (strlen(text) != 64) return FALSE;
	for (i = 0; i < 64; i = i + 1)
	{
		ch = str2chr(text, i);
		if (!((ch >= 48 && ch <= 57) || (ch >= 97 && ch <= 102))) return FALSE;
	}
	return TRUE;
};

float() RampWear_Allowed; // consent state is declared later, beside cl_online

float(string path) RampWear_Exists =
{
	local float fh;
	fh = fopen(path, FILE_READ);
	if (fh < 0) return FALSE;
	fclose(fh);
	return TRUE;
};

// The atlas file is there down to its last chunk: a write cut short leaves its start. Older engines: it is there.
float(string path) RampWear_Atlas =
{
	local float fh, ok;
	local int n;
	local int tail[3];
	if (!checkbuiltin(fread) || !checkbuiltin(fsize) || !checkbuiltin(fseek)) return RampWear_Exists(path);
	fh = fopen(path, FILE_READ);
	if (fh < 0) return FALSE;
	n = fsize(fh); ok = FALSE;
	if (n >= 57i)
	{
		fseek(fh, n - 12i);
		if (fread(fh, &tail[0], 12i) == 12i)
			ok = (tail[0] == 0i && tail[1] == 0x444e4549i && tail[2] == 0x826042aei);   // IEND, as DecodeFrame reads the head
	}
	fclose(fh);
	return ok;
};

// The file holds exactly this text.
float(string path, string body) RampWear_Same =
{
	local float fh, same;
	local int n;
	local int *text;
	if (!checkbuiltin(fread) || !checkbuiltin(fsize)) return FALSE;
	fh = fopen(path, FILE_READ);
	if (fh < 0) return FALSE;
	n = fsize(fh); same = FALSE;
	if (n > 0i && n == (int)strlen(body))
	{
		text = memalloc(n + 4i);        // cleared, so the text ends
		if (fread(fh, text, n) == n) same = !strcmp((string)text, body);
		memfree(text);
	}
	fclose(fh);
	return same;
};

// The first line, left tokenized. Bounds and counts are checked here, before anything is allocated for them.
float(float fh, string mname) RampWear_Header =
{
	local float k, ns, nt, v, bad;
	k = tokenize(fgets(fh));
	bad = (strcmp(argv(0), "rampwear") || strcmp(argv(2), mname));
	if (!((k == 5 && !strcmp(argv(1), "1")) || (k == 9 && !strcmp(argv(1), "2")))) bad = TRUE;
	if (k == 9)
	{
		if (!RampWear_HashOK(argv(5)) || !RampWear_HashOK(argv(6))) bad = TRUE;
		v = stof(argv(7)); if (!(v >= 1 && v <= 4096 && v == floor(v))) bad = TRUE;
		v = stof(argv(8)); if (!(v >= 1 && v <= 4096 && v == floor(v))) bad = TRUE;
	}
	ns = stof(argv(3)); nt = stof(argv(4));
	if (!(ns >= 1 && ns <= 32768 && ns == floor(ns) && nt >= 1 && nt <= 131072 && nt == floor(nt))) bad = TRUE;
	return !bad;
};

// Forget the file being read.
void() RampWear_ReadStop =
{
	if (!rr_on) return;
	fclose(rr_fh);
	if (rr_on == 1)
	{
		memfree(rr_cen); memfree(rr_rad); memfree(rr_first); memfree(rr_cnt);
		memfree(rr_pos); memfree(rr_st); memfree(rr_nrm);
		memfree(rr_vert); memfree(rr_index);
	}
	rr_on = 0;
};

// kind: rr_on. FALSE: no such file, or its first line is wrong.
float(string path, string mname, float kind) RampWear_ReadStart =
{
	local float fh;
	RampWear_ReadStop();
	fh = fopen(path, FILE_READ);
	if (fh < 0) return FALSE;
	if (!RampWear_Header(fh, mname)) { fclose(fh); return FALSE; }
	rr_fh = fh; rr_on = kind;
	rr_ns = stof(argv(3)); rr_nt = stof(argv(4));
	rr_s = rr_t = rr_left = rr_imgw = rr_imgh = 0;
	if (kind != 1) return TRUE;
	if (rr_map != "") strunzone(rr_map);
	if (rr_hash != "") strunzone(rr_hash);
	rr_map = strzone(mname);
	if (!strcmp(argv(1), "2")) { rr_hash = strzone(argv(5)); rr_imgw = stof(argv(7)); rr_imgh = stof(argv(8)); }
	else rr_hash = strzone("legacy");
	rr_lift = bound(0, cvar("r_rampwear_lift"), 0.125);
	rr_cen = memalloc(sizeof(vector) * rr_ns); rr_rad = memalloc(sizeof(float) * rr_ns);
	rr_first = memalloc(sizeof(float) * rr_ns); rr_cnt = memalloc(sizeof(float) * rr_ns);
	rr_pos = memalloc(sizeof(vector) * rr_nt * 3); rr_st = memalloc(sizeof(vector) * rr_nt * 3);
	rr_nrm = memalloc(sizeof(vector) * rr_nt);
	rr_vert = memalloc(sizeof(float) * 27 * rr_nt); rr_index = memalloc(sizeof(int) * 3 * rr_nt);
	return TRUE;
};

// Up to `lines` more. 0: not at the end yet, 1: whole and right, -1: wrong.
float(float lines) RampWear_Read =
{
	local float k, j, v, w, keep, bad;
	local string line;
	local vector p, st, nrm, up, col;
	keep = (rr_on == 1); bad = FALSE;
	while (lines > 0)
	{
		line = fgets(rr_fh);
		if (!line) return (rr_s == rr_ns && rr_t == rr_nt && rr_left == 0) ? 1 : -1;
		lines = lines - 1;
		k = tokenize(line);
		if (!strcmp(argv(0), "c"))
		{
			if (k != 6 || rr_left != 0 || rr_s >= rr_ns) return -1;
			rr_left = stof(argv(5));
			if (!(rr_left >= 1 && rr_left <= rr_nt && rr_left == floor(rr_left))) return -1;
			p = [stof(argv(1)), stof(argv(2)), stof(argv(3))]; v = stof(argv(4));
			if (!(fabs(p_x) <= 10000000 && fabs(p_y) <= 10000000 && fabs(p_z) <= 10000000 && v > 0 && v <= 10000000)) return -1;
			if (keep) { rr_cen[rr_s] = p; rr_rad[rr_s] = v + rr_lift; rr_first[rr_s] = rr_t; rr_cnt[rr_s] = rr_left; }
			rr_s = rr_s + 1;
		}
		else if (!strcmp(argv(0), "t"))
		{
			if (k != 19 || rr_left <= 0 || rr_t >= rr_nt) return -1;
			nrm = [stof(argv(16)), stof(argv(17)), stof(argv(18))];
			v = vlen(nrm); if (!(v >= 0.9 && v <= 1.1)) return -1;
			up = nrm * (rr_lift / v);
			col = nrm * 0.5 + '0.5 0.5 0.5';        // the normal rides in the colour, as the shader expects
			for (j = 0; j < 3; j = j + 1)
			{
				w = j * 5;
				p = [stof(argv(1 + w)), stof(argv(2 + w)), stof(argv(3 + w))];
				st = [stof(argv(4 + w)), stof(argv(5 + w)), 0];
				if (!(fabs(p_x) <= 10000000 && fabs(p_y) <= 10000000 && fabs(p_z) <= 10000000)) bad = TRUE;
				if (!(st_x >= 0 && st_x <= 1 && st_y >= 0 && st_y <= 1)) bad = TRUE;
				if (keep)
				{
					p = p + up;
					w = rr_t * 3 + j;
					rr_pos[w] = p; rr_st[w] = st; rr_index[w] = w;
					w = w * 9;
					rr_vert[w] = p_x; rr_vert[w + 1] = p_y; rr_vert[w + 2] = p_z;
					rr_vert[w + 3] = st_x; rr_vert[w + 4] = st_y;
					rr_vert[w + 5] = col_x; rr_vert[w + 6] = col_y; rr_vert[w + 7] = col_z; rr_vert[w + 8] = 1;
				}
			}
			if (bad) return -1;
			if (keep) rr_nrm[rr_t] = nrm;
			rr_left = rr_left - 1; rr_t = rr_t + 1;
		}
		else return -1;
	}
	return 0;
};

float(string mname) RampWear_Request =
{
	if (!RampWear_MapOK(mname)) { print("rampwear: invalid map name\n"); return FALSE; }
	if (!RampWear_Allowed()) { print("rampwear: accept the online terms before downloading\n"); return FALSE; }
	if (rw_req || rw_decoding || rr_on == 2) { print("rampwear: another map request is pending\n"); return FALSE; }
	if (!checkbuiltin(rw_digest_ptr)) { print("rampwear: this engine lacks binary asset hashing\n"); return FALSE; }
	if (!checkbuiltin(fwrite)) { print("rampwear: this engine lacks binary asset caching\n"); return FALSE; }
	if (rw_reqmap != "") strunzone(rw_reqmap);
	if (rw_tried != "") strunzone(rw_tried);
	rw_reqmap = strzone(mname); rw_tried = strzone(mname);
	rw_getatlas = rw_force = FALSE;
	rw_req = Online_NextReq(); rw_at = gettime(0);
	if (!uri_get(strcat(RW_BASE, mname, ".txt"), rw_req))
	{
		rw_req = 0; print("rampwear: geometry request could not start\n"); return FALSE;
	}
	print(sprintf("rampwear: requesting %s atlas/geometry (marks stay at your setting)\n", mname));
	return TRUE;
};

void() RampWear_DecodeFree =
{
	if (rw_decoding) { memfree(rw_encoded); memfree(rw_decoded); }
	rw_decoding = FALSE;
};

int rw_b64[256];                // each character's six bits, -1 for one that has no place here
void() RampWear_B64Table =
{
	local int i;
	if (rw_b64[43i]) return;
	for (i = 0i; i < 256i; i = i + 1i) rw_b64[i] = -1i;
	for (i = 0i; i < 26i; i = i + 1i) { rw_b64[65i + i] = i; rw_b64[97i + i] = 26i + i; }
	for (i = 0i; i < 10i; i = i + 1i) rw_b64[48i + i] = 52i + i;
	rw_b64[43i] = 62i; rw_b64[47i] = 63i;
	rw_b64[61i] = 0i;               // the padding; rw_decodedlen leaves its bytes out
};

// Chunked CPU work, not str2chr on a multi-megabyte UTF-8 string per byte.
// memcpy's validated string-temp pointer is supported by the existing VM ABI.
void() RampWear_DecodeFrame =
{
	local int stop, word, value, v1, v2, v3, i, o, bytevalue, fh, w, h;
	local string path, digest;
	if (!rw_decoding) return;
	if (!RampWear_Allowed()) { RampWear_DecodeFree(); return; }
	RampWear_B64Table();
	stop = min(rw_encodedlen, rw_offset + 16384i);
	// P2746: sixteen characters are three whole words. A bad character's -1 leaves its value negative.
	while (rw_offset + 16i <= stop && rw_bytepos + 12i <= rw_decodedlen)
	{
		i = rw_offset >> 2i; o = rw_bytepos >> 2i;
		word = rw_encoded[i];
		value = (rw_b64[word & 255i] << 18i) | (rw_b64[(word >> 8i) & 255i] << 12i) | (rw_b64[(word >> 16i) & 255i] << 6i) | rw_b64[(word >> 24i) & 255i];
		word = rw_encoded[i + 1i];
		v1 = (rw_b64[word & 255i] << 18i) | (rw_b64[(word >> 8i) & 255i] << 12i) | (rw_b64[(word >> 16i) & 255i] << 6i) | rw_b64[(word >> 24i) & 255i];
		word = rw_encoded[i + 2i];
		v2 = (rw_b64[word & 255i] << 18i) | (rw_b64[(word >> 8i) & 255i] << 12i) | (rw_b64[(word >> 16i) & 255i] << 6i) | rw_b64[(word >> 24i) & 255i];
		word = rw_encoded[i + 3i];
		v3 = (rw_b64[word & 255i] << 18i) | (rw_b64[(word >> 8i) & 255i] << 12i) | (rw_b64[(word >> 16i) & 255i] << 6i) | rw_b64[(word >> 24i) & 255i];
		if ((value | v1 | v2 | v3) < 0i) { RampWear_DecodeFree(); print("rampwear: invalid atlas encoding\n"); return; }
		rw_decoded[o] = (value >> 16i) | (value & 65280i) | ((value & 255i) << 16i) | ((v1 >> 16i) << 24i);
		rw_decoded[o + 1i] = ((v1 >> 8i) & 255i) | ((v1 & 255i) << 8i) | (v2 & 16711680i) | ((v2 & 65280i) << 16i);
		rw_decoded[o + 2i] = (v2 & 255i) | ((v3 >> 8i) & 65280i) | ((v3 & 65280i) << 8i) | ((v3 & 255i) << 24i);
		rw_offset = rw_offset + 16i; rw_bytepos = rw_bytepos + 12i;
	}
	while (rw_offset < stop)        // the last few
	{
		word = rw_encoded[rw_offset >> 2i];
		value = (rw_b64[word & 255i] << 18i) | (rw_b64[(word >> 8i) & 255i] << 12i) | (rw_b64[(word >> 16i) & 255i] << 6i) | rw_b64[(word >> 24i) & 255i];
		if (value < 0i) { RampWear_DecodeFree(); print("rampwear: invalid atlas encoding\n"); return; }
		for (i = 0i; i < 3i; i = i + 1i)
		{
			if (rw_bytepos >= rw_decodedlen) break;
			bytevalue = (value >> ((2i - i) * 8i)) & 255i;
			rw_decoded[rw_bytepos >> 2i] |= bytevalue << ((rw_bytepos & 3i) * 8i);
			rw_bytepos = rw_bytepos + 1i;
		}
		rw_offset = rw_offset + 4i;
	}
	if (rw_offset < rw_encodedlen) return;
	if (rw_bytepos != rw_decodedlen) { RampWear_DecodeFree(); print("rampwear: short atlas\n"); return; }
	if (rw_decoding < 2) { rw_decoding = 2; return; }       // the hash in a frame of its own
	digest = rw_digest_ptr("SHA256", rw_decoded, rw_decodedlen);
	if (strcmp(digest, rw_hash)) { RampWear_DecodeFree(); print("rampwear: atlas hash mismatch; cache kept\n"); return; }
	w = rw_decoded[4i]; h = rw_decoded[5i];
	w = ((w & 255i) << 24i) | (((w >> 8i) & 255i) << 16i) | (((w >> 16i) & 255i) << 8i) | ((w >> 24i) & 255i);
	h = ((h & 255i) << 24i) | (((h >> 8i) & 255i) << 16i) | (((h >> 16i) & 255i) << 8i) | ((h >> 24i) & 255i);
	if (rw_decoded[0i] != 0x474e5089i || rw_decoded[1i] != 0x0a1a0a0di || w != rw_width || h != rw_height)
	{
		RampWear_DecodeFree(); print("rampwear: invalid atlas PNG/dimensions\n"); return;
	}
	path = sprintf("data/gfx/rampwear/%s.%s.png", rw_reqmap, rw_hash);
	fh = fopen(path, FILE_WRITE);
	if (fh < 0i) { RampWear_DecodeFree(); print("rampwear: cannot cache atlas\n"); return; }
	value = fwrite(fh, rw_decoded, rw_decodedlen); fclose(fh);
	if (value != rw_decodedlen) { fremove(path); RampWear_DecodeFree(); print("rampwear: short atlas cache write\n"); return; }
	RampWear_DecodeFree();
	print(sprintf("rampwear: %s atlas cached and SHA256 verified\n", rw_reqmap));
	if (!strcmp(serverkey("map"), rw_reqmap)) RampWear_Load();
};

float(float reqid, float responsecode, string body) RampWear_Reply =
{
	local float fh;
	local int n, length;
	local string pending;
	if (!rw_req) return FALSE;
	if (reqid != rw_req) return FALSE;
	rw_req = 0;
	if (!RampWear_Allowed()) return TRUE;
	if (responsecode || strlen(body) < 10 || strlen(body) > 22369624)
	{
		print(sprintf("rampwear: %s not available (HTTP %g); existing data kept\n", rw_reqmap, responsecode));
		return TRUE;
	}
	if (rw_getatlas)
	{
		n = strlen(body);
		if (n & 3i) { print("rampwear: short atlas transport\n"); return TRUE; }
		length = (n / 4i) * 3i;
		if (str2chr(body, n - 1i) == 61) length = length - 1i;
		if (str2chr(body, n - 2i) == 61) length = length - 1i;
		if (length < 24i || length > 16777216i) { print("rampwear: atlas size refused\n"); return TRUE; }
		rw_encoded = memalloc(n + 4i); rw_decoded = memalloc(length + 4i); rw_decoding = TRUE;
		memcpy(rw_encoded, (void *)body, n);
		rw_encodedlen = n; rw_decodedlen = length; rw_offset = rw_bytepos = 0i;
		return TRUE;
	}
	if (!rw_force)
	if (RampWear_Same(sprintf("data/gfx/rampwear/%s.net.txt", rw_reqmap), body))
	{       // P2746: nearly every visit. It fetched the picture again (up to 5 MB), unpacked it over hundreds of frames and read it all in one.
		tokenize(substring(body, 0, 256));
		if (!strcmp(argv(1), "2"))
		if (RampWear_Atlas(sprintf("data/gfx/rampwear/%s.%s.png", rw_reqmap, argv(5))))
		{
			print(sprintf("rampwear: %s is up to date\n", rw_reqmap)); return TRUE;
		}
	}
	pending = sprintf("data/gfx/rampwear/%s.pending.txt", rw_reqmap);
	fh = fopen(pending, FILE_WRITE);
	if (fh < 0) { print("rampwear: cannot write download cache\n"); return TRUE; }
	fputs(fh, body); fclose(fh);
	if (!RampWear_ReadStart(pending, rw_reqmap, 2))
	{
		fremove(pending);
		print("rampwear: invalid/truncated geometry; existing data kept\n");
	}
	return TRUE;    // RampWear_ReadFrame checks the rest, then RampWear_Install
};

// The download is whole and right: it takes the cached file's place, then its atlas is fetched unless that is here.
void() RampWear_Install =
{
	local float fh;
	local string pending, destination, backup;
	pending = sprintf("data/gfx/rampwear/%s.pending.txt", rw_reqmap);
	fh = fopen(pending, FILE_READ);
	if (fh < 0) { print("rampwear: cannot read staged geometry\n"); return; }
	tokenize(fgets(fh)); fclose(fh);
	if (strcmp(argv(1), "2"))
	{
		fremove(pending);
		print("rampwear: download needs a content-addressed v2 atlas\n"); return;
	}
	if (rw_hash != "") strunzone(rw_hash);
	rw_hash = strzone(argv(5));     // the picture's own hash covers its transport too
	rw_width = stof(argv(7)); rw_height = stof(argv(8));
	destination = sprintf("data/gfx/rampwear/%s.net.txt", rw_reqmap);
	// P2677: publish the validated file itself instead of storing a second copy.
	// Windows cannot rename over an existing file; keep the previous cache until
	// the replacement has been validated, then restore it on a failed rename.
	if (frename(pending, destination) != 0)
	{
		backup = strcat(destination, ".prev");
		// QC does not short-circuit. Check for an existing backup before renaming.
		if (!RampWear_Exists(destination) || RampWear_Exists(backup))
		{
			print("rampwear: cannot replace geometry cache; existing data kept\n"); return;
		}
		if (frename(destination, backup) != 0)
		{
			print("rampwear: cannot replace geometry cache; existing data kept\n"); return;
		}
		if (frename(pending, destination) != 0)
		{
			if (frename(backup, destination) != 0) print("rampwear: old geometry kept in .net.txt.prev\n");
			else print("rampwear: cannot install geometry cache; old geometry restored\n");
			return;
		}
		if (fremove(backup) != 0) print("rampwear: could not remove geometry backup\n");
	}
	if (!rw_force)
	if (RampWear_Atlas(sprintf("data/gfx/rampwear/%s.%s.png", rw_reqmap, rw_hash)))
	{
		print(sprintf("rampwear: %s geometry cached; atlas already here\n", rw_reqmap));
		if (!strcmp(serverkey("map"), rw_reqmap)) RampWear_Load();
		return;
	}
	rw_getatlas = TRUE; rw_req = Online_NextReq(); rw_at = gettime(0);
	if (!uri_get(strcat(RW_BASE, rw_reqmap, ".", rw_hash, ".png.b64"), rw_req))
	{
		rw_req = 0; print("rampwear: atlas request could not start\n");
	}
	else print(sprintf("rampwear: %s geometry cached; atlas requested\n", rw_reqmap));
	return;
};

void() RampWear_Init =
{
	registercvar("r_rampwear", "1", 0);	// FTESurf Patch 1921: on by default (Lex, 29 Nov); r_rampwear_dirt stays 0
	registercvar("r_rampwear_dirt", "0", 0);
	registercvar("r_rampwear_scratch", "1.5", 0);
	registercvar("r_rampwear_distance", "12000", CVAR_ARCHIVE);
	registercvar("r_rampwear_shine", "0.15", CVAR_ARCHIVE);
	registercvar("r_rampwear_lift", "0.03125", CVAR_ARCHIVE);
	registercvar("r_rampwear_debug", "0", 0);
	registercommand("rampwear_download");
	registercommand("rampwear_status");
};

float(float cmdargc) RampWear_Command =
{
	local string command, mname;
	local vector size;
	command = argv(0);
	if (!strcmp(command, "rampwear_download"))
	{
		mname = cmdargc > 1 ? argv(1) : serverkey("map");
		if (RampWear_Request(mname)) rw_force = TRUE;
		return TRUE;
	}
	if (!strcmp(command, "rampwear_status"))
	{
		print(sprintf("rampwear: map %s surfaces %g triangles %g pending %g\n", rw_map, rw_n, rw_ntri, rw_req != 0));
		if (rw_mesh)
		{
			size = rw_mesh_stats();
			print(sprintf("rampwear: drawn by the engine, %g of %g ramps in front of you can be seen\n", size_x, size_y));
		}
		else print("rampwear: drawn by the script\n");
		size = '0 0 0';
		if (rw_shader != "") size = drawgetimagesize(rw_shader);
		print(sprintf("rampwear: atlas pixels %g %g texture %s\n", size_x, size_y, rw_texture));
		return TRUE;
	}
	return FALSE;
};

void() RampWear_Free =
{
	if (rw_alloc)
	{
		memfree(rw_cen); memfree(rw_rad); memfree(rw_first); memfree(rw_cnt);
		memfree(rw_pos); memfree(rw_st); memfree(rw_nrm);
		memfree(rw_vert); memfree(rw_tris); memfree(rw_index);
	}
	if (rw_mesh)
	{
		rw_mesh = FALSE;
		rw_mesh_set("", (void *)0i, (int *)0i, 0i);
	}
	if (rw_shader != "") strunzone(rw_shader);
	if (rw_texture != "") strunzone(rw_texture);
	rw_alloc = FALSE; rw_n = rw_ntri = 0;
	rw_shader = rw_texture = "";
};

void() RampWear_Mesh =
{
	local float s;
	rw_tris = memalloc(sizeof(int) * rw_n);
	for (s = 0; s < rw_n; s = s + 1) rw_tris[s] = rw_cnt[s];
	rw_mesh = FALSE;
	if (checkbuiltin(rw_mesh_set))
		rw_mesh = rw_mesh_set(rw_shader, rw_vert, rw_tris, rw_n);
};

// The file is read to its end: it replaces what was drawn.
void() RampWear_Publish =
{
	local string texture;
	local float fh, modern;
	texture = !strcmp(rr_hash, "legacy") ? sprintf("gfx/rampwear/%s.png", rr_map) : sprintf("data/gfx/rampwear/%s.%s.png", rr_map, rr_hash);
	if (strcmp(rr_hash, "legacy"))
	if (!RampWear_Atlas(texture)) texture = sprintf("gfx/rampwear/%s.%s.png", rr_map, rr_hash);   // half a picture would stay registered
	RampWear_Free();
	// (fopen looks in data/ too, so this can be the same half picture)
	if (strcmp(rr_hash, "legacy") ? !RampWear_Atlas(texture) : !RampWear_Exists(texture)) { RampWear_ReadStop(); return; }
	rw_texture = strzone(texture);
	rw_imgw = rr_imgw; rw_imgh = rr_imgh; rw_lift = rr_lift;
	rw_cen = rr_cen; rw_rad = rr_rad; rw_first = rr_first; rw_cnt = rr_cnt;
	rw_pos = rr_pos; rw_st = rr_st; rw_nrm = rr_nrm; rw_vert = rr_vert; rw_index = rr_index;
	rw_n = rr_s; rw_ntri = rr_t; rw_alloc = TRUE;
	fclose(rr_fh); rr_on = 0;       // the memory is in use now: not RampWear_ReadStop
	fh = fopen("glsl/ftesurf_rampwear_v2.glsl", FILE_READ); modern = (fh >= 0); if (modern) fclose(fh);
	rw_shader = strzone(sprintf("ftesurf_rampwear_%s/%s/%s", modern ? "v2_close" : "legacy_close", rr_map, substring(rr_hash, 0, 16)));
	rw_modern = modern;
	RampWear_Register();
	RampWear_Mesh();
	print(sprintf("rampwear: %s, %g surfaces, %g triangles, real lift %.3f units\n", rr_map, rw_n, rw_ntri, rw_lift));
};

void(float lines) RampWear_ReadFrame =
{
	local float r, kind;
	if (!rr_on) return;
	r = RampWear_Read(lines);
	if (!r) return;
	kind = rr_on;
	if (kind == 1)
	{
		if (r > 0) { RampWear_Publish(); return; }
		if (rr_net)             // the downloaded file is no good: the one that came with the game
		{
			rr_net = FALSE;
			if (RampWear_ReadStart(sprintf("gfx/rampwear/%s.txt", rw_map), rw_map, 1)) return;
		}
		RampWear_ReadStop(); RampWear_Free();
		return;
	}
	RampWear_ReadStop();
	if (r > 0) { RampWear_Install(); return; }
	fremove(sprintf("data/gfx/rampwear/%s.pending.txt", rw_reqmap));
	print("rampwear: invalid/truncated geometry; existing data kept\n");
};

// Starts reading the map's file; RampWear_ReadFrame does the rest and what was drawn stays until then.
void() RampWear_Load =
{
	local string mname;
	mname = serverkey("map");
	if (rw_map != "") strunzone(rw_map);
	rw_map = strzone(mname);
	RampWear_ReadStop();
	if (!RampWear_MapOK(rw_map)) { RampWear_Free(); return; }
	rr_net = RampWear_ReadStart(sprintf("data/gfx/rampwear/%s.net.txt", rw_map), rw_map, 1);
	if (rr_net) return;
	if (!RampWear_ReadStart(sprintf("gfx/rampwear/%s.txt", rw_map), rw_map, 1)) RampWear_Free();
};

// CSQC_WorldLoaded, behind the loading card: all of it at once.
void() RampWear_WorldLoaded =
{
	if (!cvar("r_rampwear") && !cvar("hud_ghey")) return;
	RampWear_Load();
	while (rr_on) RampWear_ReadFrame(1000);
};

// Also from CSQC_RendererRestarted: the restart freed the material, and the wear drew as the missing-texture checker.
void() RampWear_Register =
{
	if (rw_shader == "") return;
	shaderforname(rw_shader, sprintf("{\npolygonoffset 1\nnomipmaps\nnopicmip\nsort decal\n{\nprogram %s\nblendfunc %s\nclampmap $nosrgb:%s\nrgbgen exactvertex\nalphagen vertex\n}\n}\n",
	              rw_modern ? "ftesurf_rampwear_v2" : "ftesurf_rampwear",
	              rw_modern ? "gl_dst_color gl_src_color" : "gl_dst_color gl_zero", rw_texture));
};

void(float a, float b) RampWear_Run =
{
	local int at, n;
	at = rw_first[a] * 3;
	n = (rw_first[b - 1] + rw_cnt[b - 1]) * 3; n = n - at;
	addtrisoup_simple(rw_shader, 0i, (struct trisoup_simple_vert_s *)rw_vert, rw_index + at, n);
};

void() RampWear_Frame =
{
	local float i, first, reach;
	local vector eye, fwd, d, image_size;
	if (rw_req)
	if (gettime(0) - rw_at > 30) { rw_req = 0; print("rampwear: request timed out; use rampwear_download to retry\n"); }
	RampWear_DecodeFrame();
	RampWear_ReadFrame(bound(24, clframetime * 24000, 400));
	if (!cvar("r_rampwear") && !cvar("hud_ghey")) return;   // P2216: GHEY reads the same load
	if (!rr_on)
	if (strcmp(serverkey("map"), rw_map) || (rw_alloc && bound(0, cvar("r_rampwear_lift"), 0.125) != rw_lift)) RampWear_Load();
	if (strcmp(rw_tried, rw_map))
	if (!rw_req)
	if (RampWear_Allowed()) RampWear_Request(rw_map);
	if (!rw_n || !cvar("r_rampwear")) return;
	// RESTYPE_TEXTURE queries flags=0 and cannot find this no-sRGB/clamped
	// texture. Query the actual custom material instead; do not deadlock its
	// first draw on an unrelated unflagged texture-cache entry.
	image_size = checkbuiltin(rw_size_async) ? rw_size_async(rw_shader) : drawgetimagesize(rw_shader);   // the second waits for it
	if (!(image_size_x > 0 && image_size_y > 0)) return;
	if (rw_imgw > 0)
	if (image_size_x != rw_imgw || image_size_y != rw_imgh) return;
	reach = bound(1024, cvar("r_rampwear_distance"), 24000);
	if (rw_mesh) { rw_mesh_draw(reach); return; }
	// An engine before Patch 2717: this view's ramps by distance and side, neighbours in one call. No PVS here.
	eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES)); fwd = v_forward;
	first = -1;
	for (i = 0; i < rw_n; i = i + 1)
	{
		d = rw_cen[i] - eye;
		if (vlen(d) - rw_rad[i] > reach || d * fwd < -rw_rad[i])
		{
			if (first >= 0) RampWear_Run(first, i);
			first = -1;
		}
		else if (first < 0) first = i;
	}
	if (first >= 0) RampWear_Run(first, rw_n);
};
