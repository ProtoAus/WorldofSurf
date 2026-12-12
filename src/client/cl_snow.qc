// FTESurf P1286: the snow event's falling snow. One entity on the eye draws models/christmas/flakes.iqm
// (tools/snowflakes.py); glsl/ftesurf_snow.glsl moves every flake, so the CPU cost is this entity.
// P2287: r_snow 1 snows on every map while Christmas is on (cl_winter.qc Xmas_On), 0 never.
// A map with a baked sky mask (tools/snowmask.py: gfx/snowmask/<map>.txt + .png, P1293) uses it; any
// other map gets a rolling mask round the eye from upward traces (Snow_MaskFrame), so flakes fall only
// where the sky is open. r_snow_indoor 1 ignores both masks (snow everywhere, e.g. a map with no sky).
// r_snow_debug 1 colours each flake by the mask value it read and hides none.

float() Winter_ThemeActive; // later winter module: cached, map-specific opt-out
float() Xmas_On;
void() Xmas_Lost;
entity snow_ent, snow_ent2;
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

// Rolling mask: SNOW_MN x SNOW_MN cells round the eye, addressed by world cell mod SNOW_MN (the shader
// does the same), so a move re-traces only the cells that came into the window. Each texel holds the
// height snow stops at, as 16 bits (r high, g low) = z + 32768: 0 open to the floor, 65535 never (a
// roof with no sky above it, or solid), else the top of a roof the sky is open over (utopia's glass).
#define SNOW_MN 64
#define SNOW_MNI 64i
#define SNOW_RTIMAGE "ftesurf_snowmask_rt"
int   *snow_mtex;           // RGBA texels
float *snow_mcx;            // the world cell and eye height each texel was traced for
float *snow_mcy;            // (one pointer a line: fteqcc reads "float *a, *b" as b float**)
float *snow_mz;
int   *snow_ring;           // window offsets nearest first: (dx + 32) * 256 + (dy + 32)
float snow_mcell, snow_mpx, snow_mpy, snow_mcursor, snow_mdirty, snow_mtraces, snow_mtr;
vector snow_lasteye, snow_motion;
float snow_vh;

void() Snow_Init =
{
	registercvar("r_snow", "1", CVAR_ARCHIVE);
	registercvar("r_snow_maps", "surf_christmas surf_christmas2 surf_christmas3 surf_frost surf_bluewinter surf_iceworld"); // P1286, unused since P2287
	registercvar("r_snow_indoor", "0");
	registercvar("r_snow_range", "1024");           // half the box's width; the box is half as tall
	registercvar("r_snow_speed", "70");
	registercvar("r_snow_size", "3");
	registercvar("r_snow_density", "1");            // the share of the 64000 flakes drawn
	registercvar("r_snow_alpha", "1");
	registercvar("r_snow_sway", "18");
	registercvar("r_snow_wind", "6 4 0");
	registercvar("r_snow_colour", "0.95 0.97 1");
	registercvar("r_snow_maskxy", "0 0 0");         // x0 y0 cell, set here per map, read by the shader
	registercvar("r_snow_maskz", "0 0 0");
	registercvar("r_snow_debug", "0");
	registercvar("r_snow_sparkle", "1", CVAR_ARCHIVE); // P2287: twinkle and glints, 0..1
	registercvar("r_snow_streak", "0.035");         // P2287: seconds of motion a flake smears over
	registercvar("r_snow_motion", "0 0 0");         // P2287: the eye's velocity, set here each frame
	registercvar("r_snow_masktraces", "64");        // P2287: rolling-mask traces a frame at most
	registercvar("r_snow_maskfill", "0");
	registercvar("r_snow_px", "1.7", CVAR_ARCHIVE);   // P2287: flake size in screen pixels; 0 = r_snow_size world units
	registercvar("r_snow_vh", "0");                   // the view's height in pixels, set here for the shader
	registercvar("r_snow_layers", "2", CVAR_ARCHIVE); // 1 or 2 copies of the 64000-flake field
	snow_maskon = -1;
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
	shaderforname("ftesurf_snow/rolling", strcat("{\nsort additive\ncull disable\nnomipmaps\nnopicmip\n{\nprogram ftesurf_snow\nclampmap ", SNOW_RTIMAGE, "\nblendfunc blend\nrgbgen const 1 1 1\n}\n}\n"));
};

void() Snow_MaskReset =
{
	local float i;
	if (!snow_mtex) return;
	for (i = 0; i < SNOW_MN * SNOW_MN; i = i + 1)
	{
		snow_mtex[i] = 255i | (255i << 8i) | (255i << 24i);    // closed until traced
		snow_mcx[i] = snow_mcy[i] = 1000000000;
	}
	snow_mcursor = 0;
	snow_mdirty = TRUE;
};

void() Snow_MaskAlloc =
{
	local float r, dx, dy, n;
	if (snow_mtex) return;
	snow_mtex = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_mcx = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_mcy = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_mz = memalloc(SNOW_MN * SNOW_MN * 4);
	snow_ring = memalloc(SNOW_MN * SNOW_MN * 4);
	// Square rings by Chebyshev distance, clipped to the window's -32..31.
	n = 0;
	for (r = 0; r <= SNOW_MN / 2; r = r + 1)
	for (dy = -r; dy <= r; dy = dy + 1)
	for (dx = -r; dx <= r; dx = dx + 1)
	{
		if (fabs(dx) != r && fabs(dy) != r) continue;
		if (dx >= SNOW_MN / 2 || dy >= SNOW_MN / 2) continue;
		snow_ring[n] = (int)((dx + SNOW_MN / 2) * 256 + dy + SNOW_MN / 2);
		n = n + 1;
	}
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
// above it (stepped through up to 64 units of roof).
float snow_rdens;           // Snow_Roof's share of flakes for that cell: 1, or 0.5 under glass
float(vector p) Snow_Roof =
{
	local float k, up, near;
	local vector hit, q;
	snow_rdens = 1;
	up = Snow_UpSky(p);
	if (up < 0) return 32767;
	if (up) return -32768;
	hit = trace_endpos;
	// A see-through roof (Lex: "maybe half snow" under surf_utopia's glass): half the flakes, to the floor. The
	// collision name is cut to 16 bytes (maps/surf_utopi...); the render face's name is whole.
	near = getsurfacenearpoint(world, hit);
	snow_mtr = snow_mtr + 2;
	if (near >= 0)
	if (strstrofs(strtolower(getsurfacetexture(world, near)), "glass", 0) >= 0)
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
		traceline(q, hit, MOVE_NOMONSTERS, world);  // down onto the roof's top face
		snow_mtr = snow_mtr + 1;
		return trace_endpos_z;
	}
	return 32767;
};

// Close the world column (x) or row (y) c of the window.
void(float c, float isx) Snow_MaskCloseLine =
{
	local float t, j;
	t = c - SNOW_MN * floor(c / SNOW_MN);
	for (j = 0; j < SNOW_MN; j = j + 1)
	{
		if (isx) { snow_mtex[j * SNOW_MN + t] = 255i | (255i << 8i) | (255i << 24i); snow_mcx[j * SNOW_MN + t] = 1000000000; }
		else { snow_mtex[t * SNOW_MN + j] = 255i | (255i << 8i) | (255i << 24i); snow_mcx[t * SNOW_MN + j] = 1000000000; }
	}
	snow_mdirty = TRUE;
};

void(vector eye) Snow_MaskFrame =
{
	local float cell, pcx, pcy, budget, checks, k, dx, dy, cx, cy, ti, tj, i, h;
	local int code;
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
		snow_mcursor = 0;
		cvar_set("r_snow_maskxy", sprintf("%g %g %g", pcx - SNOW_MN / 2, pcy - SNOW_MN / 2, cell));
	}
	budget = bound(0, cvar("r_snow_masktraces"), 1024);
	snow_mtr = 0;
	checks = 0;
	while (snow_mcursor < SNOW_MN * SNOW_MN && snow_mtr < budget && checks < 1024)
	{
		k = (float)snow_ring[snow_mcursor];
		dx = floor(k / 256) - SNOW_MN / 2;
		dy = (k - 256 * floor(k / 256)) - SNOW_MN / 2;
		cx = pcx + dx; cy = pcy + dy;
		ti = cx - SNOW_MN * floor(cx / SNOW_MN);
		tj = cy - SNOW_MN * floor(cy / SNOW_MN);
		i = tj * SNOW_MN + ti;
		checks = checks + 1;
		if (snow_mcx[i] != cx || snow_mcy[i] != cy || fabs(snow_mz[i] - eye_z) > 256)
		{
			snow_rdens = 1;
			if (cvar("r_snow_maskfill") == 2) h = ((cx + cy) & 1) ? -32768 : 32767;    // tests: a checkerboard
			else h = Snow_Roof([(cx + 0.5) * cell, (cy + 0.5) * cell, eye_z]);
			code = (int)bound(0, rint(h + 32768), 65535);
			code = (code >> 8i) | ((code & 255i) << 8i) | ((int)rint(snow_rdens * 255) << 16i) | (255i << 24i);
			if (snow_mtex[i] != code) snow_mdirty = TRUE;
			snow_mtex[i] = code;
			snow_mcx[i] = cx; snow_mcy[i] = cy; snow_mz[i] = eye_z;
			snow_mtraces = snow_mtraces + 1;
		}
		snow_mcursor = snow_mcursor + 1;
	}
	if (snow_mdirty)
	{
		r_uploadimage(SNOW_RTIMAGE, SNOW_MNI, SNOW_MNI, snow_mtex);
		snow_mdirty = FALSE;
	}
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
	Snow_MaskReset();
	snow_lasteye = '0 0 0'; snow_motion = '0 0 0';
	snow_rolls = Snow_Exists("glsl/ftesurf_xmasgrade.glsl");   // shipped with the rolling mask (P2287)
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
	if (snow_shader != "")
		Snow_MakeShader();
	// The image before the shader naming it: a shader made first keeps a failed placeholder, and
	// shaderforname returns that cached shader from then on. The startup restart comes before both.
	if (snow_mtex)
	{
		r_uploadimage(SNOW_RTIMAGE, SNOW_MNI, SNOW_MNI, snow_mtex);
		Snow_MakeRollingShader();
	}
	snow_maskon = -1;
	Xmas_Lost();
};

// The eye's velocity for the shader's streaks, smoothed against frame-time jitter; a jump of more than
// 256 units in a frame is a teleport, not motion.
void(vector eye) Snow_Motion =
{
	local vector v;
	local float dt;
	dt = frametime;
	if (dt <= 0) return;
	v = (eye - snow_lasteye) / dt;
	if (vlen(eye - snow_lasteye) > 256 || snow_lasteye == '0 0 0') v = '0 0 0';
	snow_lasteye = eye;
	if (vlen(v) > 6000) v = normalize(v) * 6000;
	snow_motion = snow_motion + (v - snow_motion) * min(1, dt * 20);
	cvar_set("r_snow_motion", vtos(snow_motion));
};

// Before renderscene, beside RampWear_Frame. Added here, after the move: addentities has already run
// (cl_main.qc), and an entity it drew would carry last frame's eye.
void() Snow_Frame =
{
	local float mode, h;
	local vector eye, psz, vsz, sz;
	snow_active = FALSE;
	if (!Xmas_On() || cvar("r_snow") <= 0) return;

	if (serverkey("map") != snow_map)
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
	if (!snow_ent)
	{
		precache_model(snow_model);
		snow_ent = spawn();
		snow_ent.classname = "snow";
		setmodel(snow_ent, snow_model);
		snow_ent.effects = EF_NOSHADOW;
		Snow_MaskAlloc();
		r_uploadimage(SNOW_RTIMAGE, SNOW_MNI, SNOW_MNI, snow_mtex);
		Snow_MakeRollingShader();
	}
	eye = getproperty(VF_ORIGIN);
	// Vulkan's built-in ftesurf_snow predates the rolling mask (it reads r_snow_maskxy as world units).
	mode = 0;
	if (!cvar("r_snow_indoor"))
		mode = (snow_shader != "") ? 1 : ((Milk_Supported() && snow_rolls) ? 2 : 0);
	if (mode == 2)
		Snow_MaskFrame(eye);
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
			snow_ent.forceshader = shaderforname("ftesurf_snow/rolling");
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
	setorigin(snow_ent, eye);
	addentity(snow_ent);
	if (cvar("r_snow_layers") >= 2)
	{
		if (!snow_ent2)
		{
			snow_ent2 = spawn();
			snow_ent2.classname = "snow";
			setmodel(snow_ent2, snow_model);
			snow_ent2.effects = EF_NOSHADOW;
			snow_ent2.glowmod = '0.37 0.61 0.13';
		}
		snow_ent2.forceshader = snow_ent.forceshader;
		setorigin(snow_ent2, eye);
		addentity(snow_ent2);
	}
	snow_active = TRUE; // only a submitted, installed replacement suppresses map snowfall
};

void() Snow_Info =
{
	local float i, open;
	open = 0;
	if (snow_mtex)
		for (i = 0; i < SNOW_MN * SNOW_MN; i = i + 1)
			if (!(snow_mtex[i] & 65535i)) open = open + 1;
	print(sprintf("snow: %s on %g, mask mode %g (0 none, 1 baked, 2 rolling), cell %g, traces %g, open cells %g/%g\n",
	              snow_map, snow_active, snow_maskon, snow_mcell, snow_mtraces, open, SNOW_MN * SNOW_MN));
	print(sprintf("snow: motion %v\n", snow_motion));
	print(sprintf("snow: maskxy %s maskz %s\n", cvar_string("r_snow_maskxy"), cvar_string("r_snow_maskz")));
	local vector e;
	e = getproperty(VF_ORIGIN);
	print(sprintf("snow: over the eye snow stops at %g\n", Snow_Roof(e)));
};
