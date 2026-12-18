// FTESurf P1286: the snow event's falling snow. Fields on the eye draw models/christmas/flakes*.iqm
// (tools/snowflakes.py); glsl/ftesurf_snow.glsl moves every flake, with no per-flake CPU work.
// P2287: r_snow 1 snows on every map while Christmas is on (cl_winter.qc Xmas_On), 0 never.
// A map with a baked sky mask (tools/snowmask.py: gfx/snowmask/<map>.txt + .png, P1293) uses it; any
// other map gets a rolling mask round the eye from upward traces (Snow_MaskFrame), so flakes fall only
// where the sky is open. r_snow_indoor 1 ignores both masks (snow everywhere, e.g. a map with no sky).
// r_snow_debug 1 colours each flake by the mask value it read and hides none.
// With the v2 assets, OpenGL and P2377 Vulkan use the rolling mask on every map (a baked mask is 2D: on
// surf_colin_blaster_69000 it let every stage's snow show through the sky), each cell also holds the sky's height over
// it (no flakes above it) and is closed while the eye's PVS cannot see its column (r_snow_pvs). Glass comes from the
// roof's own surface flags (Source SURF_TRANS), not getsurfacenearpoint, which scans every face in the map.

float() Xmas_On;
void() Xmas_Lost;
// Set by CSQC_RendererRestarted before Snow_Lost. The requested renderer
// can be empty, pending a restart, or different after driver fallback.
float snow_gl, snow_vk2;
#define SNOW_QUARTER "models/christmas/flakes16.iqm"
entity snow_ent, snow_extra[5]; // up to three quarter fields per layer
float snow_tiers, snow_groups, snow_layers;
string snow_model;
float snow_active;
float() Snow_ReplacementActive = { return snow_active; };
string snow_map;
string snow_shader;         // "" while the map has no baked mask
string snow_maskz;          // the baked mask's "z0 zrange 1" for the shader
string snow_maskxyb;        // and its "x0 y0 cell"
float  snow_maskon;         // the mask mode last bound: -1 unknown, 0 none, 1 baked, 2 rolling
float  snow_have;           // 0 unknown, 1 the flake model is installed, -1 not (an older install on a lobby)
float  snow_rolls;          // this install's ftesurf_snow.glsl reads the rolling mask (an older one misreads it)
float  snow_v2;             // and has ftesurf_snow2.glsl (P2293 mask: two texels a cell)

// Rolling mask: SNOW_MN x SNOW_MN cells round the eye, addressed by world cell mod SNOW_MN (the shader
// does the same), so a move re-traces only the cells that came into the window. Heights are 16 bits
// (r high, g low) = z + 32768. P2293 (ftesurf_snow2): two texels a cell, [2i] the height snow stops at
// (0 open to the floor, 65535 never: solid, a roof with no sky over it, or out of the PVS) and b = the
// share of flakes, [2i+1] the height it starts at (the sky; 65535 none). The older program reads one
// texel a cell, the stop height only (SNOW_MW = SNOW_MN then).
#define SNOW_MN 64
#define SNOW_MNI 64i
#define SNOW_RTIMAGE "ftesurf_snowmask_rt"
#define SNOW_RTIMAGE2 "ftesurf_snowmask2_rt"
#define SNOW_CLOSED (255i | (255i << 8i) | (255i << 24i))
int   *snow_mtex;           // RGBA texels, SNOW_MW a row
float *snow_mcx;            // the world cell and eye height each cell was traced for
float *snow_mcy;            // (one pointer a line: fteqcc reads "float *a, *b" as b float**)
float *snow_mz;
float *snow_mbot;           // per cell: the stop and start heights and flake share it was traced to
float *snow_mtop;
float *snow_mden;
float *snow_mvis;           // 1 in the PVS, 0 not, as of epoch snow_mvep
float *snow_mvep;
float *snow_ringx;          // P2361: signed offsets in visit order, nearest first
float *snow_ringy;
float snow_mw;              // texels a mask row: SNOW_MN, or 2 * SNOW_MN for ftesurf_snow2
float snow_mcell, snow_mpx, snow_mpy, snow_mcursor, snow_mdirty, snow_mtraces, snow_mtr;
float snow_pvsep, snow_pvscl, snow_pvscur, snow_pvstests, snow_pvson;
float snow_tracez;          // eye height at the last vertical rescan
float snow_pvspending;      // a change of cluster can leave traced cells in an older epoch
vector snow_pvseye;
entity snow_probe;          // linked over a cell's column for checkpvs
vector snow_lasteye, snow_motion, snow_spin, snow_lf, snow_lr, snow_lu;
float snow_vh;

float(string path) Snow_Exists;
void() Snow_Init =
{
	registercvar("r_snow", "1", CVAR_ARCHIVE);
	registercvar("r_snow_maps", "surf_christmas surf_christmas2 surf_christmas3 surf_frost surf_bluewinter surf_iceworld"); // P1286, unused since P2287
	registercvar("r_snow_indoor", "0", CVAR_ARCHIVE);   // P2321: saved, and a Settings row (Snow everywhere)
	registercvar("r_snow_range", "1024");           // half the box's width; the box is half as tall
	registercvar("r_snow_speed", "70", CVAR_ARCHIVE);
	registercvar("r_snow_size", "3");
	registercvar("r_snow_density", "0.7", CVAR_ARCHIVE);    // the share of the 64000 flakes a layer drawn (P2293: was 1)
	registercvar("r_snow_alpha", "0.6", CVAR_ARCHIVE);      // P2293: was 1
	registercvar("r_snow_sway", "18", CVAR_ARCHIVE);
	registercvar("r_snow_wind", "6 4 0", CVAR_ARCHIVE);
	registercvar("r_snow_colour", "0.95 0.97 1", CVAR_ARCHIVE);
	registercvar("r_snow_maskxy", "0 0 0");         // x0 y0 cell, set here per map, read by the shader
	registercvar("r_snow_maskz", "0 0 0");
	registercvar("r_snow_debug", "0");
	registercvar("r_snow_sparkle", "0.7", CVAR_ARCHIVE); // P2287: twinkle, 0..1 (P2293: was 1)
	registercvar("r_snow_glint", "0.5", CVAR_ARCHIVE);   // P2293: glints, 0..1 (1 = P2287's)
	registercvar("r_snow_streak", "0.03", CVAR_ARCHIVE);  // P2287: seconds of motion a flake smears over
	registercvar("r_snow_streakmax", "48", CVAR_ARCHIVE); // P2293: the longest streak in pixels, 0 no limit
	registercvar("r_snow_spinblur", "0.5", CVAR_ARCHIVE); // P2293: streaks from turning the view, 0..1 (1 = a 1/60 s shutter)
	registercvar("r_snow_motion", "0 0 0");         // P2287: the eye's velocity, set here each frame
	registercvar("r_snow_spin", "0 0 0");           // P2293: the view's turn rate, world rad/s, set here
	registercvar("r_snow_masktraces", "64");        // P2287: rolling-mask traces a frame at most
	registercvar("r_snow_maskfill", "0");
	registercvar("r_snow_pvs", "1", CVAR_ARCHIVE);  // P2293: no snow in columns the eye's PVS cannot see
	registercvar("r_snow_pvstests", "192");         // P2293: PVS tests a frame at most
	registercvar("r_snow_px", "1.25", CVAR_ARCHIVE);   // P2287: flake size in screen pixels; 0 = r_snow_size world units (P2293: was 1.7)
	registercvar("r_snow_vh", "0");                   // the view's height in pixels, set here for the shader
	registercvar("r_snow_layers", "1", CVAR_ARCHIVE); // 1 or 2 copies of the 64000-flake field (P2293: was 2)
	snow_maskon = -1;
	snow_pvscl = -3;
	// The mask layout follows the installed program: a lobby's csprogs can be newer than the install's glsl.
	snow_v2 = Snow_Exists("glsl/ftesurf_snow2.glsl");
};

// list holds word as a whole word
float(string list, string word) Snow_InList =
{
	return strstrofs(strcat(" ", list, " "), strcat(" ", word, " ")) >= 0;
};

float(string path) Snow_Exists =
{
	local float fh;
	fh = fopen(path, FILE_READ);
	if (fh < 0)
		return FALSE;
	fclose(fh);
	return TRUE;
};

// The map's own copy of scripts/snow.shader's block, its mask bound. Again after a renderer restart.
void() Snow_MakeShader =
{
	shaderforname(snow_shader, sprintf("{\nsort additive\ncull disable\nnomipmaps\nnopicmip\n{\nprogram ftesurf_snow\nclampmap $nosrgb:$nearest:gfx/snowmask/%s.png\nblendfunc blend\nrgbgen const 1 1 1\n}\n}\n", snow_map));
};

void() Snow_MakeRollingShader =
{
	// Plain clampmap: any other image flag finds another texture than r_uploadimage's (cl_steampic.qc).
	if (snow_vk2 && snow_v2)
		shaderforname("ftesurf_snow/rollingvk", strcat("{\nsort additive\ncull disable\nnomipmaps\nnopicmip\n{\nprogram ftesurf_snow\nclampmap ", SNOW_RTIMAGE2, "\nblendfunc blend\nrgbgen const 1 1 1\n}\n}\n"));
	else if (snow_v2)
		shaderforname("ftesurf_snow/rolling2", strcat("{\nsort additive\ncull disable\nnomipmaps\nnopicmip\n{\nprogram ftesurf_snow2\nclampmap ", SNOW_RTIMAGE2, "\nblendfunc blend\nrgbgen const 1 1 1\n}\n}\n"));
	else
		shaderforname("ftesurf_snow/rolling", strcat("{\nsort additive\ncull disable\nnomipmaps\nnopicmip\n{\nprogram ftesurf_snow\nclampmap ", SNOW_RTIMAGE, "\nblendfunc blend\nrgbgen const 1 1 1\n}\n}\n"));
};

void() Snow_MaskUpload =
{
	if (snow_v2) r_uploadimage(SNOW_RTIMAGE2, (int)snow_mw, SNOW_MNI, snow_mtex);
	else r_uploadimage(SNOW_RTIMAGE, SNOW_MNI, SNOW_MNI, snow_mtex);
	snow_mdirty = FALSE;
};

void() Snow_MaskReset =
{
	local int n;
	if (!snow_mtex) return;
	// P2361: double the initialized prefix. Both grid and image sizes are
	// powers of two; the two halves never overlap. Untraced cells stay closed.
	snow_mtex[0] = SNOW_CLOSED;
	snow_mcx[0] = 1000000000;
	snow_mvep[0] = -1;
	for (n = 1i; n < SNOW_MNI * SNOW_MNI; n = n * 2i)
	{
		memcpy(&snow_mtex[n], snow_mtex, n * 4i);
		memcpy(&snow_mcx[n], snow_mcx, n * 4i);
		memcpy(&snow_mvep[n], snow_mvep, n * 4i);
	}
	memcpy(snow_mcy, snow_mcx, n * 4i);
	if (snow_v2) memcpy(&snow_mtex[n], snow_mtex, n * 4i);
	snow_pvspending = FALSE;
	snow_mcursor = snow_pvscur = 0;
	snow_mdirty = TRUE;
};

// P2361: same row-major perimeter as scanning each square, without visiting
// its interior. At radius 32 only the top row and left edge are in -32..31.
void() Snow_MaskRings =
{
	local float r, dx, dy, n, stride;
	n = 0;
	for (r = 0; r <= SNOW_MN / 2; r = r + 1)
	for (dy = -r; dy <= min(r, SNOW_MN / 2 - 1); dy = dy + 1)
	{
		stride = (fabs(dy) == r) ? 1 : 2 * r;
		for (dx = -r; dx <= min(r, SNOW_MN / 2 - 1); dx = dx + stride)
		{
			snow_ringx[n] = dx;
			snow_ringy[n] = dy;
			n = n + 1;
		}
	}
};

void() Snow_MaskAlloc =
{
	if (snow_mtex) return;
	snow_mtex = memalloc(SNOW_MN * SNOW_MN * 2 * 4);    // room for either layout
	snow_mcx = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_mcy = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_mz = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_mbot = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_mtop = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_mden = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_mvis = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_mvep = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_ringx = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_ringy = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_mw = snow_v2 ? 2 * SNOW_MN : SNOW_MN;
	Snow_MaskRings();
	Snow_MaskReset();
};

// An upward trace leaves the map or ends on sky. SURF_SKY does not come through a VBSP trace, the
// side's name ("sky/...") does (cl_emit.qc's rain); a Quake/GoldSrc hull trace names no surface and
// runs through the sky volume to the solid shell past it, so the point just short of the hit is
// CONTENTS_SKY (measured on crossfire: -6 below the hit, -2 above).
float(vector p) Snow_UpSky =
{
	traceline(p, p + '0 0 16384', MOVE_NOMONSTERS, world);
	snow_mtr = snow_mtr + 1;
	if (trace_startsolid) return -1;
	if (trace_fraction >= 1) return TRUE;
	if (trace_surfaceflags & 4i) return TRUE;           // Q3 SURF_SKY
	if (!strncasecmp(trace_surfacename, "sky/", 4)) return TRUE;
	return (pointcontents(trace_endpos - '0 0 2') == CONTENT_SKY || pointcontents(trace_endpos + '0 0 2') == CONTENT_SKY);
};

// The height snow stops at over p: -32768 open from the eye up, 32767 closed, else a roof's top with sky
// above it (stepped through up to 64 units of roof). snow_rtop: the sky's height over it (32767 none).
float snow_rdens;           // Snow_Roof's share of flakes for that cell: 1, or 0.5 under glass
float snow_rtop;
float(vector p) Snow_Roof =
{
	local float k, up;
	local vector hit, q;
	snow_rdens = 1;
	snow_rtop = 32767;
	up = Snow_UpSky(p);
	if (up < 0) return 32767;
	if (up)
	{
		if (trace_fraction < 1) snow_rtop = trace_endpos_z;
		return -32768;
	}
	hit = trace_endpos;
	// A see-through roof (Lex: "maybe half snow" under surf_utopia's glass): half the flakes, to the floor.
	// Source SURF_TRANS (0x10) is the material's own translucent flag, carried by the trace.
	if (trace_surfaceflags & 16i)
	{
		snow_rdens = 0.5;
		return -32768;
	}
	for (k = 8; k <= 64; k = k * 2)
	{
		q = hit + [0, 0, k];
		up = Snow_UpSky(q);
		if (up < 0) continue;
		if (!up) return 32767;                      // another roof above that one
		if (trace_fraction < 1) snow_rtop = trace_endpos_z;
		traceline(q, hit, MOVE_NOMONSTERS, world);  // down onto the roof's top face
		snow_mtr = snow_mtr + 1;
		return trace_endpos_z;
	}
	return 32767;
};

// Cell i's texels from what it was traced to and whether the PVS sees it.
void(float i) Snow_MaskTexel =
{
	local float bot;
	local int code, topc;
	bot = snow_mbot[i];
	if (!snow_mvis[i] && cvar("r_snow_pvs")) bot = 32767;
	code = (int)bound(0, rint(bot + 32768), 65535);
	code = (code >> 8i) | ((code & 255i) << 8i) | ((int)rint(snow_mden[i] * 255) << 16i) | (255i << 24i);
	if (!snow_v2)
	{
		if (snow_mtex[i] != code) snow_mdirty = TRUE;
		snow_mtex[i] = code;
		return;
	}
	topc = (int)bound(0, rint(snow_mtop[i] + 32768), 65535);
	topc = (topc >> 8i) | ((topc & 255i) << 8i) | (255i << 24i);
	i = i * 2;
	if (snow_mtex[i] != code || snow_mtex[i + 1] != topc) snow_mdirty = TRUE;
	snow_mtex[i] = code;
	snow_mtex[i + 1] = topc;
};

// Whether the eye's PVS holds cell i's column between its stop and start heights, near the eye's height.
float(float i, vector eye) Snow_CellVisible =
{
	local float lo, hi, cx, cy;
	if (snow_mbot[i] >= 32767) return TRUE;         // closed anyway
	lo = max(snow_mbot[i], eye_z - SNOW_MN * snow_mcell * 0.27);
	hi = min(snow_mtop[i], eye_z + SNOW_MN * snow_mcell * 0.27);
	if (hi <= lo) return TRUE;                       // no snow of its box in it: nothing to hide
	cx = snow_mcx[i]; cy = snow_mcy[i];
	if (!snow_probe) { snow_probe = spawn(); snow_probe.classname = "snow_probe"; }
	setorigin(snow_probe, [(cx + 0.5) * snow_mcell, (cy + 0.5) * snow_mcell, lo]);
	setsize(snow_probe, [-0.5, -0.5, 0] * snow_mcell, [0.5 * snow_mcell, 0.5 * snow_mcell, hi - lo]);
	snow_pvstests = snow_pvstests + 1;
	return checkpvs(eye, snow_probe);
};

// Close the world column (x) or row (y) c of the window.
void(float c, float isx) Snow_MaskCloseLine =
{
	local float t, j, i;
	t = c & (SNOW_MN - 1);
	for (j = 0; j < SNOW_MN; j = j + 1)
	{
		i = isx ? (j * SNOW_MN + t) : (t * SNOW_MN + j);
		snow_mcx[i] = 1000000000;
		snow_mvep[i] = -1;
		snow_mbot[i] = 32767; snow_mtop[i] = 32767; snow_mden[i] = 1; snow_mvis[i] = 1;
		// Snow_MaskTexel for a closed line: full density in the first texel,
		// no density channel in the second. The entire line is dirty anyway.
		if (snow_v2)
		{
			snow_mtex[i * 2] = -1i;
			snow_mtex[i * 2 + 1] = SNOW_CLOSED;
		}
		else snow_mtex[i] = -1i;
	}
	snow_mdirty = TRUE;
};

void(vector eye) Snow_MaskFrame =
{
	local float cell, pcx, pcy, budget, stop, k, cx, cy, i, h, cl, tests, vis, dz;
	cell = max(32, floor(cvar("r_snow_range") * 2 / SNOW_MN));
	if (cell != snow_mcell) { snow_mcell = cell; Snow_MaskReset(); }
	pcx = floor(eye_x / cell);
	pcy = floor(eye_y / cell);
	if (pcx != snow_mpx || pcy != snow_mpy)
	{
		// The rows/columns coming into the window still hold cells 64 away: closed until traced.
		if (fabs(pcx - snow_mpx) > 8 || fabs(pcy - snow_mpy) > 8)
			Snow_MaskReset();
		else
		{
			// The window is [p - 32, p + 31]: stepping k -> k+1 brings in k+32, k -> k-1 brings in k-33.
			for (k = snow_mpx; k != pcx; k = k + ((pcx > snow_mpx) ? 1 : -1))
				Snow_MaskCloseLine(k + ((pcx > snow_mpx) ? SNOW_MN / 2 : -SNOW_MN / 2 - 1), TRUE);
			for (k = snow_mpy; k != pcy; k = k + ((pcy > snow_mpy) ? 1 : -1))
				Snow_MaskCloseLine(k + ((pcy > snow_mpy) ? SNOW_MN / 2 : -SNOW_MN / 2 - 1), FALSE);
		}
		snow_mpx = pcx; snow_mpy = pcy;
		snow_mcursor = snow_pvscur = 0;
		cvar_set("r_snow_maskxy", sprintf("%g %g %g", pcx - SNOW_MN / 2, pcy - SNOW_MN / 2, cell));
	}
	// New columns and the old-epoch walk share a single PVS allowance.
	tests = floor(bound(0, cvar("r_snow_pvstests"), 4096));
	snow_pvstests = 0;
	vis = (cvar("r_snow_pvs") > 0 && tests > 0);
	if (vis != snow_pvson) { snow_pvson = vis; Snow_MaskReset(); }
	// Anchor each new scan to its actual height. Retrace within budget on
	// vertical lifts/teleports, retaining valid columns until replaced.
	if (!snow_mcursor || fabs(eye_z - snow_tracez) > 256)
	{
		snow_tracez = eye_z;
		snow_mcursor = 0;
	}
	cl = checkbuiltin(pvscluster) ? pvscluster(eye) : -2;
	if (cl != snow_pvscl || (cl == -2 && vlen(eye - snow_pvseye) > 96))
	{
		snow_pvscl = cl;
		snow_pvseye = eye;
		snow_pvsep = snow_pvsep + 1;
		snow_pvspending = TRUE;
		snow_pvscur = 0;
	}
	budget = bound(0, cvar("r_snow_masktraces"), 1024);
	snow_mtr = 0;
	stop = min(snow_mcursor + 1024, SNOW_MN * SNOW_MN);
	while (snow_mcursor < stop && snow_mtr < budget && (!snow_pvson || snow_pvstests < tests))
	{
		cx = pcx + snow_ringx[snow_mcursor];
		cy = pcy + snow_ringy[snow_mcursor];
		// Integral world cells: low bits give the positive remainder even below zero.
		i = (cy & (SNOW_MN - 1)) * SNOW_MN + (cx & (SNOW_MN - 1));
		// The 64x64 window maps one-to-one onto the grid. Every incoming
		// line is invalidated before either walk; no other cell can alias it.
		dz = snow_mz[i] - eye_z;
		if (snow_mvep[i] < 0 || dz > 256 || dz < -256)
		{
			snow_rdens = 1; snow_rtop = 32767;
			if (cvar("r_snow_maskfill") == 2) h = ((cx + cy) & 1) ? -32768 : 32767;    // tests: a checkerboard
			else h = Snow_Roof([(cx + 0.5) * cell, (cy + 0.5) * cell, eye_z]);
			snow_mcx[i] = cx; snow_mcy[i] = cy; snow_mz[i] = eye_z;
			snow_mbot[i] = h; snow_mtop[i] = snow_rtop; snow_mden[i] = snow_rdens;
			snow_mvis[i] = snow_pvson ? Snow_CellVisible(i, eye) : TRUE;
			snow_mvep[i] = snow_pvsep;
			Snow_MaskTexel(i);
			snow_mtraces = snow_mtraces + 1;
		}
		snow_mcursor = snow_mcursor + 1;
	}
	// PVS: cells traced in an older epoch are asked again, nearest first.
	stop = min(snow_pvscur + 1024, SNOW_MN * SNOW_MN);
	// Once the previous refresh finished, moving the window only removes
	// cells or traces new ones in this epoch. Charge the same cursor steps
	// without looking them up again. Never skip an interrupted refresh.
	if (!snow_pvson || (!snow_pvspending && tests > 0)) snow_pvscur = stop;
	while (snow_pvscur < stop && snow_pvstests < tests)
	{
		cx = pcx + snow_ringx[snow_pvscur];
		cy = pcy + snow_ringy[snow_pvscur];
		i = (cy & (SNOW_MN - 1)) * SNOW_MN + (cx & (SNOW_MN - 1));
		if (snow_mvep[i] >= 0 && snow_mvep[i] != snow_pvsep)
		{
			vis = Snow_CellVisible(i, eye);
			snow_mvep[i] = snow_pvsep;
			if (vis != snow_mvis[i]) { snow_mvis[i] = vis; Snow_MaskTexel(i); }
		}
		snow_pvscur = snow_pvscur + 1;
	}
	if (snow_pvscur == SNOW_MN * SNOW_MN) snow_pvspending = FALSE;
	if (snow_mdirty)
		Snow_MaskUpload();
};

void() Snow_Load =
{
	local float fh, n;
	local string line;

	if (snow_map != "")
		strunzone(snow_map);
	snow_map = strzone(serverkey("map"));
	if (snow_shader != "")
		strunzone(snow_shader);
	snow_shader = "";
	snow_maskon = -1;
	snow_lasteye = '0 0 0'; snow_motion = snow_spin = '0 0 0';
	snow_rolls = Snow_Exists("glsl/ftesurf_xmasgrade.glsl");   // shipped with the rolling mask (P2287)
	Snow_MaskReset();
	// "snowmask 1 <map> x0 y0 cell width height z0 zrange"; no PNG, no mask (a missing image reads as roofs)
	fh = fopen(sprintf("gfx/snowmask/%s.txt", snow_map), FILE_READ);
	if (fh >= 0)
	{
		line = fgets(fh);
		fclose(fh);
		n = tokenize(line);
		if (n >= 10 && argv(0) == "snowmask" && stof(argv(1)) == 1 && Snow_Exists(sprintf("gfx/snowmask/%s.png", snow_map)))
		{
			if (snow_maskz != "")
				strunzone(snow_maskz);
			if (snow_maskxyb != "")
				strunzone(snow_maskxyb);
			snow_maskz = strzone(sprintf("%s %s 1", argv(8), argv(9)));
			snow_maskxyb = strzone(sprintf("%s %s %s", argv(3), argv(4), argv(5)));
			snow_shader = strzone(sprintf("ftesurf_snow/%s", snow_map));
			Snow_MakeShader();
		}
	}
	print(sprintf("snow: %s, mask %s\n", snow_map, (snow_shader != "") ? "baked" : "rolling"));
};

// CSQC_RendererRestarted: vid_restart frees every shader and image, so the handle in .forceshader names another.
void() Snow_Lost =
{
	snow_tiers = 0;
	if (snow_shader != "")
		Snow_MakeShader();
	// The image before the shader naming it: a shader made first keeps a failed placeholder, and
	// shaderforname returns that cached shader from then on. The startup restart comes before both.
	if ((snow_gl || (snow_vk2 && snow_v2)) && snow_mtex)
	{
		Snow_MaskUpload();
		Snow_MakeRollingShader();
	}
	snow_maskon = -1;
	Xmas_Lost();
};

vector(vector a, vector b) Snow_Cross = { return [a_y * b_z - a_z * b_y, a_z * b_x - a_x * b_z, a_x * b_y - a_y * b_x]; };

// The eye's velocity and turn rate for the shader's streaks, smoothed against frame-time jitter; a jump of more
// than 256 units (or 1 radian) in a frame is a teleport (or a view snap), not motion.
void(vector eye) Snow_Motion =
{
	local vector v, w, f, r, u, ang;
	local float dt;
	dt = frametime;
	if (dt <= 0) return;
	v = (eye - snow_lasteye) / dt;
	if (vlen(eye - snow_lasteye) > 256 || snow_lasteye == '0 0 0') v = '0 0 0';
	snow_lasteye = eye;
	if (vlen(v) > 6000) v = normalize(v) * 6000;
	snow_motion = snow_motion + (v - snow_motion) * min(1, dt * 20);
	cvar_set("r_snow_motion", vtos(snow_motion));
	// For a small turn every axis moves by theta x axis, and the three axes' (old x new) sum to 2 theta.
	ang = getproperty(VF_ANGLES);
	makevectors(ang);
	f = v_forward; r = v_right; u = v_up;
	w = (Snow_Cross(snow_lf, f) + Snow_Cross(snow_lr, r) + Snow_Cross(snow_lu, u)) * 0.5;
	if (snow_lf == '0 0 0' || vlen(w) > 1) w = '0 0 0';
	snow_lf = f; snow_lr = r; snow_lu = u;
	w = w * (bound(0, cvar("r_snow_spinblur"), 1) / dt);
	snow_spin = snow_spin + (w - snow_spin) * min(1, dt * 30);
	cvar_set("r_snow_spin", sprintf("%.4f %.4f %.4f", snow_spin_x, snow_spin_y, snow_spin_z));
};

// Older installs can mix new CSQC with old programs. The GL marker follows the !! header.
float(string path) Snow_TierProgram =
{
	local float fh, i;
	local string line;
	fh = fopen(path, FILE_READ);
	if (fh < 0) return FALSE;
	for (i = 0; i < 32; i = i + 1)
	{
		line = fgets(fh);
		if not (line) break;
		if (strstrofs(line, "// FTESURF_SNOW_TIERS:", 0) == 0)
		{
			fclose(fh);
			return TRUE;
		}
	}
	fclose(fh);
	return FALSE;
};

float() Snow_HasTiers =
{
	if (!checkextension("FTESURF_SNOW_TIERS")) return FALSE;
	if (snow_gl)
	{
		if (!Snow_TierProgram("glsl/ftesurf_snow.glsl")) return FALSE;
		if (!Snow_TierProgram("glsl/ftesurf_snow2.glsl")) return FALSE;
	}
	else if (!snow_vk2) return FALSE;
	return Snow_Exists(SNOW_QUARTER);
};

entity(entity e, string modelname) Snow_Field =
{
	if (!e)
	{
		e = spawn();
		e.classname = "snow";
		e.effects = EF_NOSHADOW;
	}
	if (strcmp(e.model, modelname)) setmodel(e, modelname);
	return e;
};

// Before renderscene, beside RampWear_Frame. Added here, after the move: addentities has already run
// (cl_main.qc), and an entity it drew would carry last frame's eye.
void() Snow_Frame =
{
	local float mode, h, density, fields, i, group;
	local vector eye, psz, vsz, sz, shift;
	local string modelname;
	local entity e;
	snow_active = FALSE;
	if (!Xmas_On() || cvar("r_snow") <= 0) return;
	density = cvar("r_snow_density");
	if (density <= 0 || cvar("r_snow_alpha") <= 0)
	{
		snow_lasteye = snow_lf = snow_motion = snow_spin = '0 0 0';
		return;
	}

	if (strcmp(serverkey("map"), snow_map))
		Snow_Load();
	if (!snow_have)
	{
		snow_model = "models/christmas/flakes.iqm";
		if (!Snow_Exists(snow_model))
			snow_model = "models/snow/flakes.iqm"; // older content / rollback
		snow_have = Snow_Exists(snow_model) ? 1 : -1;
		if (snow_have < 0)
			print("snow: models/christmas/flakes.iqm is not installed; no snow\n");
	}
	if (snow_have < 0)
		return;
	snow_groups = 4;
	if (density <= 0.75)
	{
		if (!snow_tiers) snow_tiers = Snow_HasTiers() ? 1 : -1;
		if (snow_tiers > 0) snow_groups = ceil(density * 4);
	}
	modelname = snow_groups < 4 ? SNOW_QUARTER : snow_model;
	if (!snow_ent || strcmp(snow_ent.model, modelname))
	{
		precache_model(modelname);
		snow_ent = Snow_Field(snow_ent, modelname);
		snow_maskon = -1;
	}
	eye = getproperty(VF_ORIGIN);
	// Before P2377 the Vulkan snow program only understood baked masks (origin in world units).
	// P2293: with ftesurf_snow2 the rolling mask wins over a baked one (PVS, sky height).
	mode = 0;
	if (!cvar("r_snow_indoor"))
	{
		if ((snow_gl || snow_vk2) && snow_v2) mode = 2;
		else mode = (snow_shader != "") ? 1 : ((snow_gl && snow_rolls) ? 2 : 0);
	}
	if (mode == 2)
	{
		// P2358: indoor and baked snow never need the rolling material or its grid.
		if (!snow_mtex)
		{
			Snow_MaskAlloc();
			Snow_MaskUpload();
			Snow_MakeRollingShader();
		}
		Snow_MaskFrame(eye);
	}
	if (mode != snow_maskon)
	{
		snow_maskon = mode;
		if (mode == 1)
		{
			cvar_set("r_snow_maskz", snow_maskz);
			cvar_set("r_snow_maskxy", snow_maskxyb);
			snow_ent.forceshader = shaderforname(snow_shader);
		}
		else if (mode == 2)
		{
			cvar_set("r_snow_maskz", "-32768 65535 2");
			cvar_set("r_snow_maskxy", sprintf("%g %g %g", snow_mpx - SNOW_MN / 2, snow_mpy - SNOW_MN / 2, snow_mcell));
			snow_ent.forceshader = shaderforname(snow_vk2 ? "ftesurf_snow/rollingvk" : (snow_v2 ? "ftesurf_snow/rolling2" : "ftesurf_snow/rolling"));
		}
		else
		{
			cvar_set("r_snow_maskz", "0 0 0");
			snow_ent.forceshader = 0;
		}
	}
	Snow_Motion(eye);
	// Pixels, not the 2D screen's virtual units (VF_SCREENPSIZE scaled by the 3D view's share of the screen).
	psz = getproperty(VF_SCREENPSIZE); vsz = getproperty(VF_SCREENVSIZE); sz = getproperty(VF_SIZE);
	h = psz_y * sz_y / max(1, vsz_y);
	if (h != snow_vh) { snow_vh = h; cvar_set("r_snow_vh", ftos(rint(h))); }
	// Each tier adds a shifted copy of the first mesh. The integer part of glowmod.x
	// selects its interval of the density slider, without touching the saved value.
	snow_layers = cvar("r_snow_layers") >= 2 ? 2 : 1;
	fields = snow_groups < 4 ? snow_groups : 1;
	snow_ent.glowmod = snow_groups < 4 ? '2 0 0' : '0 0 0';
	setorigin(snow_ent, eye);
	addentity(snow_ent);
	for (i = 1; i < fields * snow_layers; i = i + 1)
	{
		group = i >= fields ? i - fields : i;
		shift = snow_ent.glowmod;
		if (group == 1) shift = '3.25 0.73 0.41';
		if (group == 2) shift = '4.5 0.27 0.83';
		if (i >= fields) shift = shift + '0.37 0.61 0.13';
		e = Snow_Field(snow_extra[i - 1], modelname);
		snow_extra[i - 1] = e;
		e.glowmod = shift;
		e.forceshader = snow_ent.forceshader;
		setorigin(e, eye);
		addentity(e);
	}
	snow_active = TRUE; // only a submitted, installed replacement suppresses map snowfall
};

void() Snow_Info =
{
	local float i, open;
	open = 0;
	local float hidden, glass;
	hidden = glass = 0;
	if (snow_mtex)
		for (i = 0; i < SNOW_MN * SNOW_MN; i = i + 1)
		{
			if (snow_mbot[i] < 32767 && snow_mcx[i] < 1000000000)
			{
				if (!snow_mvis[i]) hidden = hidden + 1;
				else if (snow_mbot[i] <= -32768) open = open + 1;
				if (snow_mden[i] < 1) glass = glass + 1;
			}
		}
	print(sprintf("snow: %s on %g, mask mode %g (0 none, 1 baked, 2 rolling) v%g, cell %g, traces %g\n",
	              snow_map, snow_active, snow_maskon, snow_v2 ? 2 : 1, snow_mcell, snow_mtraces));
	if (snow_active) print(sprintf("snow: %g layers, %g triangles per layer, %s\n", snow_layers, snow_groups * 16000, snow_ent.model));
	print(sprintf("snow: open cells %g/%g, PVS-hidden %g, glass %g\n", open, SNOW_MN * SNOW_MN, hidden, glass));
	print(sprintf("snow: motion %v spin %v, PVS epoch %g cluster %g\n", snow_motion, snow_spin, snow_pvsep, snow_pvscl));
	print(sprintf("snow: maskxy %s maskz %s\n", cvar_string("r_snow_maskxy"), cvar_string("r_snow_maskz")));
	local vector e;
	e = getproperty(VF_ORIGIN);
	print(sprintf("snow: over the eye snow stops at %g, starts at %g, share %g, roof flags %g\n", Snow_Roof(e), snow_rtop, snow_rdens, (float)trace_surfaceflags));
};
