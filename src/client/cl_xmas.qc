// P2287: Christmas mode on every map while Xmas_On() (cl_winter.qc). Engine floor snow (r_snowcover),
// snow footsteps, props round start/stage zones, deformable snow on start floors, the Santa hat on
// Quake heads and knocked off by crashes, sleigh bells / a distant "ho ho ho", a slight fog where the
// map has none (cl_fog.qc) and a snowy grade where it has no grade (glsl/ftesurf_xmasgrade.glsl).
// Visual and audio only: no collision, nothing the server or a .rec needs to store.

#define XMAS_PROPS 24          // zone props
#define XMAS_PATCHES 12          // snow patches (P2321: 6 -> 12, a big start zone takes several)
#define XMAS_PTILES 3            // P2321: a zone is covered by at most this many patches a side
#define XMAS_PN 128           // patch texels a side = tools/snowpatch.py --grid (snowpatch2.iqm)
#define XMAS_PNI 128i
#define XMAS_CELLS 16384
#define XMAS_PSIZE 1024    // a patch's widest side (the mesh's bounds)
#define XMAS_PMARGIN 40    // P2293: a patch runs this far past its zone, so it meets the walls round a start
#define XMAS_PATCHMODEL "models/gibs/winterweather/snowpatch2.iqm"
#define XMAS_FARMODEL "models/gibs/winterweather/snowpatch2_far.iqm"
#define XMAS_DRAW_RANGE 4000
#define XMAS_PVSBOX 65536   // CSQCRF_PVSBOX on FTESURF_SNOW_TILES engines
#define XMAS_LUM '0.299 0.587 0.114'
.float xp_shade;               // P2293: a zone prop's brightness for its floor (Xmas_PropAdd)
#define XMAS_PROPK 1.3         // P2293: a white prop as bright as the floor snow under it, surf_tensor2 screenshots (r_xmas_proplight scales it)
#define XMAS_PATCHK 2.4        // P2293: a lightmap read to the world shader's light (its overbright), surf_tensor2 screenshots
#define XMAS_HATS 24          // loose hats (P2294: a hat per kept crash body, 16 + 5 + 1 + spare)
#define XMAS_GRADE "ftesurf/xmasgrade"   // scripts/winter.shader

float xmas_on, xmas_coverok, xmas_gradefree, xmas_fogstate;
float xmas_lm;             // P2293: the engine reads the floor's lightmap (FTESURF_GETLIGHT_LIGHTMAP)
float xmas_scaled;          // FTESURF_SNOW_LIGHTMAP: only scale actual lightmap hits
vector(vector org, float flags, float hit_scale) Xmas_ScaledLight = #92;
float xmas_lmmap;          // ... and does on this map (a Source map; elsewhere getlight already reads it the old way)
var float xmas_coverset = -1;   // what r_snowcover was last set to; -1 unknown, so a new VM writes it once
string xmas_map;
float xmas_zonesig, xmas_zonecheck, xmas_props, xmas_deep, xmas_probed, xmas_deep_loaded;
int xmas_zonegen;
float xmas_stepkind;       // 1 mounted CS:S snow1..6, 2 christmas/snowstep1..8, 3 winter/snow1..4, -1 none
float xmas_havehat;

entity xp_ent[XMAS_PROPS];
float xp_n;

entity xs_ent[XMAS_PATCHES];
vector xs_org[XMAS_PATCHES];     // corner x y and base z
vector xs_size[XMAS_PATCHES];    // width, depth, snow thickness: the shader reads it as e_glowmod
float xs_edges[XMAS_PATCHES];    // P2321: sides shared with the next patch of the same zone (1 -x, 2 +x, 4 -y, 8 +y): no thin edge there
float xs_setup[XMAS_PATCHES];    // cells traced; then wall passes, ready when xs_ent is set, -1 = dropped
float xs_dirty[XMAS_PATCHES], xs_upat[XMAS_PATCHES], xs_marked[XMAS_PATCHES];
float xs_n, xs_stamps, xs_pending, xs_far, xs_cache, xs_hits, xs_built, xs_uploads, xs_traced;
float xs_walls[XMAS_PATCHES], xs_floors[XMAS_PATCHES], xs_dynamic[XMAS_PATCHES];
float xs_active[XMAS_PATCHES], xs_cursor[XMAS_PATCHES], xs_decayat[XMAS_PATCHES], xs_next;
int *xs_cells;             // active pressure indices per tile, no untouched-floor scans
string xs_key;
float(float store, vector corner, vector size, string key, int *heights, int *lights) snowtilecache = #0;
int *xs_tex;               // XMAS_PATCHES * XMAS_CELLS texels: r press, g/b floor (1/16 unit + 2048), a floor present
int *xs_light;             // and the map's light over each cell (rgb / 2)
float *xs_press;           // pressure at the last update, 0 if not in xs_cells
float *xs_kind;            // setup: 1 floor, 2 wall, 0 nothing. After bind: pressure timestamp.
#define XF_REPLAY 64       // the replay runner is not a network player
vector xf_lastl[65];       // per slot: where each foot's drag got to
vector xf_lastr[65];
float xf_seekid, xf_snap;

entity xh_wear;            // the worn Quake-head hat, added once per wearer
entity xh_loose[XMAS_HATS];
.vector xh_avel;
.float xh_born, xh_rest;
.float xh_kind;            // P2294: 0 the Santa hat (a model), 1 the paper crown (polygons, xh_crown its colour 1-12)
.float xh_crown, xh_rad;
.entity xh_scene;          // P2294: the crash body it came off; it stays as long as that body (Hats_SceneGone)
float xh_back[64];         // per slot: the worn hat (Santa or crown) is back on after this cltime
float xh_tagmi, xh_head, xh_falls;

entity xa_sleigh;
vector xa_from, xa_to;
float xa_t0, xa_dur, xa_nextbell, xa_nexthoho, xa_have, xa_bells, xa_hohos;

float() Xmas_Rand2 = { return random() * 2 - 1; };

void() Xmas_Init =
{
	registercvar("r_xmas_floor", "1", CVAR_ARCHIVE);      // engine floor snow strength, 0..1
	registercvar("r_xmas_snowpatch", "0", CVAR_ARCHIVE);  // opt in to deep snow on start floors
	registercvar("r_xmas_patchbudget", "0.2");            // milliseconds per rendered frame
	registercvar("r_xmas_patchdepth", "6", CVAR_ARCHIVE); // P2293: its depth in units
	registercvar("r_xmas_patchlight", "1", CVAR_ARCHIVE); // P2293: its brightness against the map's light
	registercvar("r_xmas_drag", "1", CVAR_ARCHIVE);       // P2293: feet drag trenches through it, 0 off
	registercvar("r_xmas_proplight", "1", CVAR_ARCHIVE);  // P2293: decorations' brightness against the floor's
	registercvar("r_xmas_sounds", "0.6", CVAR_ARCHIVE);   // bells and ho ho ho, 0..1
	registercvar("r_xmas_fog", "1", CVAR_ARCHIVE);        // 0..2, on maps without fog of their own
	registercvar("r_xmas_grade", "1", CVAR_ARCHIVE);      // 0..1, on maps without a grade of their own
	registercvar("r_xmas_hatfall", "1", CVAR_ARCHIVE);    // crashes knock the Santa hat off
	registercvar("r_xmas_hattest", "0");
	registercommand("xmas_info");
	registercommand("xmas_cvars");          // P2293: every Christmas setting, its value and what it does
	registercommand("xmas_bench");
	registercommand("xmas_hatdrop");
	// Reject QC-created lookalikes (pr_autocreatecvars). Xmas_SnowCover also
	// checks whether the current renderer and world can use the engine cvar.
	xmas_coverok = ((cvar_type("r_snowcover") & 8) != 0);      // CVAR_TYPEFLAG_ENGINE
	xmas_lm = checkextension("FTESURF_GETLIGHT_LIGHTMAP");
};

// P2293: the light the floor under p is drawn with -- its lightmap where the engine can read one (a Source map; a
// Quake-format map's getlight already reads the lightmap below), else getlight's leaf cube and lights.
vector(vector p) Xmas_FloorLight =
{
	if (xmas_lmmap) return getlight(p + '0 0 4', 1);
	return getlight(p + '0 0 4');
};

// Once a map: does getlight's lightmap flag answer differently from its usual answer on a zone's floor?
void() Xmas_LightProbe =
{
	local float z;
	local vector c;
	xmas_lmmap = xmas_scaled = 0;
	if (!xmas_lm) return;
	// One zone centre can land over a prop or between lightmapped faces.
	// Use the installed hook, not a changing sample, as the cache identity.
	if (checkextension("FTESURF_SNOW_LIGHTMAP")) { xmas_lmmap = xmas_scaled = TRUE; return; }
	for (z = 0; z < zone_count; z = z + 1)
	{
		c = (zone_zmins[z] + zone_zmaxs[z]) * 0.5;
		traceline([c_x, c_y, zone_bottom[z] + 40], [c_x, c_y, zone_bottom[z] - 56], MOVE_NOMONSTERS, world);
		if (trace_startsolid || trace_fraction >= 1) continue;
		xmas_lmmap = (getlight(trace_endpos + '0 0 4', 1) != getlight(trace_endpos + '0 0 4'));
		return;
	}
};

// Older Vulkan clients also register r_snowcover. Require the renderer and
// current map to support it before enabling snow or its matching footsteps.
float() Xmas_SnowCover =
{
	if (!xmas_on || !xmas_coverok || cvar("r_xmas_floor") <= 0) return FALSE;
	if (snow_gl) return TRUE;
	return checkextension("FTESURF_SOURCE_FLOOR_SNOW");
};
// P2294: a crash knocked this player's hat (Santa or crown) off and it is not back on yet.
float(float slot) Hats_Off =
{
	if (slot < 0 || slot >= 64) return FALSE;
	return (cltime < xh_back[slot]);
};

// The crash is over (the local camera returned, a remote body retired): the hat is worn again.
void(float slot) Hats_Back =
{
	if (slot >= 0 && slot < 64) xh_back[slot] = 0;
};

float(float slot) Xmas_HatOn =
{
	if (slot < 0 || slot >= 64) return FALSE;
	if (cltime < xh_back[slot]) return FALSE;
	if (cvar("r_xmas_hattest")) return TRUE;        // tests: everyone wears one, no inventory needed
	return (Inv_SantaFlag(slot) == 1);
};

void() Xmas_StepsLoad =
{
	local float i, n;
	xmas_stepkind = -1;
	n = 0;
	for (i = 1; i <= 6; i = i + 1)
		if (Snow_Exists(sprintf("sound/player/footsteps/snow%g.wav", i))) n = n + 1;
	if (n == 6)
	{
		xmas_stepkind = 1;
		for (i = 1; i <= 6; i = i + 1) precache_sound(sprintf("player/footsteps/snow%g.wav", i));
		return;
	}
	n = 0;
	for (i = 1; i <= 8; i = i + 1)
		if (Snow_Exists(sprintf("sound/christmas/snowstep%g.wav", i))) n = n + 1;
	if (n == 8)
	{
		xmas_stepkind = 2;
		for (i = 1; i <= 8; i = i + 1) precache_sound(sprintf("christmas/snowstep%g.wav", i));
		return;
	}
	n = 0;
	for (i = 1; i <= 4; i = i + 1)
		if (Snow_Exists(sprintf("sound/winter/snow%g.wav", i))) n = n + 1;
	if (n == 4)
	{
		xmas_stepkind = 3;
		for (i = 1; i <= 4; i = i + 1) precache_sound(sprintf("winter/snow%g.wav", i));
	}
};

string(vector feet, float step) Xmas_SnowStep =
{
	if (xmas_stepkind == 1) return sprintf("player/footsteps/snow%g.wav", 1 + 2 * floor(random() * 3) + (step & 1));
	if (xmas_stepkind == 2) return sprintf("christmas/snowstep%g.wav", 1 + floor(random() * 8));
	if (xmas_stepkind == 3) return sprintf("winter/snow%g.wav", 1 + floor(random() * 4));
	return "";
};

// The Quake avatar's own step (cl_quakeplayer.qc QP_Pose): snow on a walkable floor, else "".
string(vector feet, float step) Xmas_QuakeStep =
{
	if (!Xmas_SnowCover()) return "";
	traceline(feet + '0 0 4', feet - '0 0 24', MOVE_NOMONSTERS, world);
	if (trace_fraction >= 1 || trace_plane_normal_z < 0.7) return "";
	return Xmas_SnowStep(feet, step);
};

// ---- props round the start and stage zones ----

void() Xmas_PropsClear =
{
	local float i;
	for (i = 0; i < XMAS_PROPS; i = i + 1)
	{
		if (xp_ent[i])
		if (!strcmp(xp_ent[i].classname, "xmas_prop")) remove(xp_ent[i]);
		xp_ent[i] = world;
	}
	xp_n = 0;
};

// The floor a prop stands on next to zone z, tried outside the corner, at it and just inside; '0 0 0' if none.
// It must stand on flat ground, fit, and be in sight of the zone's middle (not through a wall).
vector(float z, vector corner, vector out, vector mid) Xmas_PropSpot =
{
	local float k, d, i;
	local vector p;
	for (k = 0; k < 3; k = k + 1)
	{
		d = (k == 0) ? 28 : ((k == 1) ? 6 : -22);
		p = corner + out * d;
		p_z = zone_bottom[z] + 40;
		traceline(p, p - '0 0 160', MOVE_NOMONSTERS, world);
		if (trace_startsolid || trace_fraction >= 1 || trace_plane_normal_z < 0.9) continue;
		p = trace_endpos;
		tracebox(p + '0 0 2', '-14 -14 0', '14 14 56', p + '0 0 2', MOVE_NOMONSTERS, world);
		if (trace_startsolid) continue;
		traceline(mid, p + '0 0 24', MOVE_NOMONSTERS, world);
		if (trace_fraction < 0.98) continue;
		for (i = 0; i < xp_n; i = i + 1)
			if (vlen(xp_ent[i].origin - p) < 44) break;
		if (i < xp_n) continue;
		return p;
	}
	return '0 0 0';
};

// P2293 (Lex: props stood hard against the walls): move p until nothing solid is within `need` units round it at
// body height, then put it back on a flat floor near where it was. '0 0 0' if it cannot stand anywhere there.
vector(vector p, float need) Xmas_PropRoom =
{
	local float it, a, z0;
	local vector push, dir, c;
	z0 = p_z;
	for (it = 0; it < 6; it = it + 1)
	{
		push = '0 0 0';
		c = p + '0 0 24';
		for (a = 0; a < 360; a = a + 45)
		{
			dir = [cos(a * M_PI / 180), sin(a * M_PI / 180), 0];
			traceline(c, c + dir * need, MOVE_NOMONSTERS, world);
			if (trace_startsolid) return '0 0 0';
			if (trace_fraction < 1) push = push - dir * (need * (1 - trace_fraction));
		}
		if (vlen(push) < 1) break;
		p = p + push * 0.5;
	}
	traceline(p + '0 0 40', p - '0 0 80', MOVE_NOMONSTERS, world);
	if (trace_startsolid || trace_fraction >= 1 || trace_plane_normal_z < 0.9 || fabs(trace_endpos_z - z0) > 24) return '0 0 0';
	return trace_endpos;
};

void(vector p, float kind, vector look, float sc) Xmas_PropAdd =
{
	local entity e;
	local string model;
	local float r, g, m;
	if (xp_n >= XMAS_PROPS) return;
	model = Winter_Model(kind);
	if (!Snow_Exists(model)) return;
	e = spawn();
	e.classname = "xmas_prop";
	precache_model(model);
	setmodel(e, model);
	// The model's own footprint, scaled, plus a gap from any wall.
	r = max(max(fabs(e.mins_x), fabs(e.maxs_x)), max(fabs(e.mins_y), fabs(e.maxs_y))) * sc;
	p = Xmas_PropRoom(p, bound(10, r, 48) + 20);
	if (p == '0 0 0') { remove(e); return; }
	setorigin(e, p + '0 0 0.25');
	e.angles = [0, vectoyaw(look - p) + Xmas_Rand2() * 15, 0];
	e.scale = sc;
	e.colormod = '1 1 1';
	// P2293: as bright as the snow it stands on. The engine lights it from the leaf's cube at origin + 24
	// (gl_alias.c R_SampleModelLightEx); scale that to the floor's lightmap. The same answer twice = no lightmap read.
	g = Xmas_FloorLight(p) * XMAS_LUM;
	m = getlight(p + '0 0 24.25') * XMAS_LUM;
	e.xp_shade = (xmas_lmmap && m > 4) ? bound(0.15, XMAS_PROPK * g / m, 1) : 1;
	e.alpha = 1;
	e.effects = EF_NOSHADOW;
	xp_ent[xp_n] = e;
	xp_n = xp_n + 1;
};

void() Xmas_PropsBuild =
{
	local float z, k, starts, kind, stage;
	local vector mn, mx, mid, corner, out, p, side;
	Xmas_PropsClear();
	starts = 0;
	for (z = 0; z < zone_count && xp_n < XMAS_PROPS; z = z + 1)
	{
		stage = (zone_type[z] == ZONE_STAGE);
		if (zone_type[z] != ZONE_START && !stage) continue;
		mn = zone_zmins[z]; mx = zone_zmaxs[z];
		mid = [(mn_x + mx_x) * 0.5, (mn_y + mx_y) * 0.5, zone_bottom[z] + 32];
		for (k = 0; k < 4; k = k + 1)
		{
			// A stage start gets two diagonal corners, a start all four.
			if (stage && (k == 1 || k == 2)) continue;
			corner = [(k & 1) ? mx_x : mn_x, (k & 2) ? mx_y : mn_y, 0];
			out = normalize([(k & 1) ? 1 : -1, (k & 2) ? 1 : -1, 0]);
			p = Xmas_PropSpot(z, corner, out, mid);
			if (p == '0 0 0') continue;
			kind = (k == 0 || k == 3) ? 3 : 2;          // decorated tree, snowman with hat
			if (stage) kind = (k == 0) ? 4 : 1;         // plain snowy tree, snowman
			Xmas_PropAdd(p, kind, mid, stage ? 0.75 : 0.9);
			// Gifts under a start's tree.
			if (!stage && kind == 3)
			{
				side = normalize([mid_x - p_x, mid_y - p_y, 0]);
				Xmas_PropAdd(p + side * 34 + [side_y, -side_x, 0] * 14, 5, mid, 0.8);
				Xmas_PropAdd(p + side * 30 - [side_y, -side_x, 0] * 20, 6, mid, 0.7);
			}
		}
		if (!stage) starts = starts + 1;
	}
	if (xp_n) print(sprintf("xmas: %g decorations round %g start zones\n", xp_n, starts));
};

// ---- deep snow on the start floors ----

void() Xmas_PatchClear =
{
	local float i;
	for (i = 0; i < XMAS_PATCHES; i = i + 1)
	{
		if (xs_ent[i])
		if (!strcmp(xs_ent[i].classname, "xmas_snow")) remove(xs_ent[i]);
		xs_ent[i] = world;
		xs_setup[i] = -1;
		xs_dirty[i] = xs_marked[i] = FALSE;
		xs_active[i] = xs_cursor[i] = xs_decayat[i] = 0;
	}
	if (xs_key != "") strunzone(xs_key);
	xs_key = "";
	xs_pending = xs_n = xs_next = xs_hits = xs_built = xs_uploads = xs_traced = xs_cache = 0;
	xf_lastl[XF_REPLAY] = '0 0 0';
};

// P2336: a preview or an earlier take must not have already walked the course in frame one.
// Clear only the pressure channel on touched patches; keep the floor traces and lighting.
void() Xmas_NewTake =
{
	local float i;
	local int k, base, j;
	if (!xs_n) return;
	for (i = 0; i < xs_n; i = i + 1)
	{
		if (!xs_marked[i]) continue;
		base = (int)(i * XMAS_CELLS);
		for (j = 0i; j < (int)xs_active[i]; j = j + 1i)
		{
			k = xs_cells[base + j];
			xs_press[k] = 0;
			xs_tex[k] = xs_tex[k] & ~255i;
		}
		xs_active[i] = xs_cursor[i] = 0;
		xs_marked[i] = FALSE;
		xs_dirty[i] = TRUE;
		xs_upat[i] = -1;
	}
};

// Two map entries: clampmap does not advance a program's sampler list (cl_winter.qc), so a second clampmap replaced the
// first and the heights read the light.
string(float i) Xmas_PatchShader =
{
	return sprintf("{\npolygonoffset\ncull disable\nnomipmaps\n{\nprogram ftesurf_snowpatch2\nmap $clamp:$nosrgb:ftesurf_snowpatch2_img%g\nmap $clamp:$nosrgb:ftesurf_snowlight_img%g\n}\n}\n", i, i);
};

void(float i) Xmas_PatchUpload =
{
	r_uploadimage(sprintf("ftesurf_snowpatch2_img%g", i), XMAS_PNI, XMAS_PNI, &xs_tex[(int)(i * XMAS_CELLS)]);
	xs_dirty[i] = FALSE;
	xs_uploads = xs_uploads + 1;
	xs_upat[i] = cltime;
};

void(float i) Xmas_PatchUploadLight =
{
	r_uploadimage(sprintf("ftesurf_snowlight_img%g", i), XMAS_PNI, XMAS_PNI, &xs_light[(int)(i * XMAS_CELLS)]);
};

// P2358: only completed patches need a material. Bind after both images exist,
// including when restoring the renderer (cl_snow.qc Snow_Lost).
void(float i) Xmas_PatchBind =
{
	Xmas_PatchUpload(i);
	Xmas_PatchUploadLight(i);
	xs_ent[i].forceshader = shaderforname(sprintf("ftesurf_snowpatch2/%g", i), Xmas_PatchShader(i));
};

// One patch: corner x0 y0, w x d whole units, `edges` its sides shared with a neighbour (xs_edges).
void(float x0, float y0, float w, float d, float floorz, float edges) Xmas_PatchTile =
{
	local float i;
	if (xs_n >= XMAS_PATCHES) return;
	if (!xs_tex)
	{
		xs_tex = memalloc(XMAS_PATCHES * XMAS_CELLS * 4);
		xs_light = memalloc(XMAS_PATCHES * XMAS_CELLS * 4);
		xs_press = memalloc(XMAS_PATCHES * XMAS_CELLS * 4);
		xs_kind = memalloc(XMAS_PATCHES * XMAS_CELLS * 4);
		xs_cells = memalloc(XMAS_PATCHES * XMAS_CELLS * 4);
	}
	i = xs_n;
	xs_n = xs_n + 1;
	xs_org[i] = [x0, y0, floorz];
	xs_size[i] = [w, d, bound(1, cvar("r_xmas_patchdepth"), 16)];
	xs_edges[i] = edges;
	xs_setup[i] = xs_walls[i] = xs_floors[i] = xs_dynamic[i] = 0;
	// Leave the buffers untouched until this tile is actually nearby.
	xs_pending = xs_pending + 1;
};

/*P2321 (Lex, 14 Dec: "some start zones are so big it doesn't seem to cover it all"): one patch is a 128-cell grid at
  most XMAS_PSIZE wide, so a zone wider than that (plus its margins) was covered only in the middle. A big zone now
  gets a grid of patches, up to XMAS_PTILES a side, each at most XMAS_PSIZE so the cells stay as fine; neighbours meet
  on a shared row of floor traces and keep their full depth there (xs_edges). Zones still get priority in
  Xmas_PatchBuild's order; one that no longer fits whole takes the old single centred patch if a slot is left.*/
void(vector mn, vector mx, float floorz) Xmas_PatchAdd =
{
	local float W, D, nx, ny, tw, td, ix, iy, x0, y0, e;
	if (xs_n >= XMAS_PATCHES) return;
	W = mx_x - mn_x + 2 * XMAS_PMARGIN;
	D = mx_y - mn_y + 2 * XMAS_PMARGIN;
	if (W < 96 || D < 96) return;
	nx = min(ceil(W / XMAS_PSIZE), XMAS_PTILES);
	ny = min(ceil(D / XMAS_PSIZE), XMAS_PTILES);
	if (xs_n + nx * ny > XMAS_PATCHES) { nx = 1; ny = 1; }
	tw = floor(min(W / nx, XMAS_PSIZE));
	td = floor(min(D / ny, XMAS_PSIZE));
	x0 = (mn_x + mx_x) * 0.5 - tw * nx * 0.5;
	y0 = (mn_y + mx_y) * 0.5 - td * ny * 0.5;
	for (iy = 0; iy < ny; iy = iy + 1)
	for (ix = 0; ix < nx; ix = ix + 1)
	{
		e = 0;
		if (ix > 0) e = e | 1;
		if (ix < nx - 1) e = e | 2;
		if (iy > 0) e = e | 4;
		if (iy < ny - 1) e = e | 8;
		Xmas_PatchTile(x0 + ix * tw, y0 + iy * td, tw, td, floorz, e);
	}
};

void() Xmas_PatchBuild =
{
	local float z, tracks;
	Xmas_PatchClear();
	if (!snow_gl && !snow_vk2) return;
	if (!Snow_Exists(XMAS_PATCHMODEL)) return;
	if (snow_gl)
		if (!Snow_Exists("glsl/ftesurf_snowpatch2.glsl")) return;
	// Main start first, then the stage starts in order, then bonus starts.
	for (tracks = 0; tracks < 3; tracks = tracks + 1)
	for (z = 0; z < zone_count && xs_n < XMAS_PATCHES; z = z + 1)
	{
		if (tracks == 0 && !(zone_type[z] == ZONE_START && zone_track[z] == 0)) continue;
		if (tracks == 1 && !(zone_type[z] == ZONE_STAGE && zone_track[z] == 0)) continue;
		if (tracks == 2 && !(zone_type[z] == ZONE_START && zone_track[z] > 0)) continue;
		Xmas_PatchAdd(zone_zmins[z], zone_zmaxs[z], zone_bottom[z]);
	}
	if (!xs_n) return;
	// Queue I/O now, outside finalisation. Never wait for an IQM in setmodel.
	precache_model(XMAS_PATCHMODEL);
	xs_far = Snow_Exists(XMAS_FARMODEL);
	if (xs_far) precache_model(XMAS_FARMODEL);
	xs_cache = checkextension("FTESURF_SNOW_TILES");
	if (xs_cache)
		xs_key = strzone(digest_hex("SHA256", xmas_map, ":ldr=", cvar_string("hl2_favour_ldr"),
			sprintf(":tiles1:%g:%s:%s:%s:%s:%s:%s", xmas_lmmap,
			cvar_string("hl2_lt_scale"), cvar_string("hl2_lt_srgb_mag"), cvar_string("hl2_lt_face"),
			cvar_string("hl2_lt_baked_scale"), cvar_string("hl2_lt_worldlight"), cvar_string("hl2_lt_min"))));
};

int(float off, float present) Xmas_PatchTexel =
{
	local int enc;
	enc = (int)bound(0, rint((off + 2048) * 16), 65535);
	return ((enc >> 8i) << 8i) | ((enc & 255i) << 16i) | (present ? (255i << 24i) : 0i);
};

int(vector l) Xmas_LightTexel =
{
	l = l * (127.5 / 255);       // getlight's 0..255 light as rgb / 2, so up to twice full stays in range
	return (int)bound(0, rint(l_x), 255) | ((int)bound(0, rint(l_y), 255) << 8i) | ((int)bound(0, rint(l_z), 255) << 16i) | (255i << 24i);
};

// Wall cells take the floor of a floor neighbour, two cells deep, so the sheet runs on into the brush and meets the
// wall's face wherever it is between grid points. Nothing else does: a ledge still ends the snow.
// 3 is a first-pass fill. Only the second pass may read it. No promotion scan.
void(float i, int base) Xmas_PatchWalls =
{
	local float pass, k, ci, cj, nk, dir, end;
	local int cell, near;
	pass = floor(xs_walls[i] / XMAS_CELLS);
	k = xs_walls[i] - pass * XMAS_CELLS;
	end = k + 32; // exact divisor of XMAS_CELLS
	xs_walls[i] = xs_walls[i] + 32;
	for (; k < end; k = k + 1)
	{
		cell = base + (int)k;
		if (xs_kind[cell] != 2) continue;
		cj = floor(k / XMAS_PN); ci = k - cj * XMAS_PN;
		for (dir = 0; dir < 4; dir = dir + 1)
		{
			nk = -1;
			if (dir == 0 && ci > 0) nk = k - 1;
			if (dir == 1 && ci < XMAS_PN - 1) nk = k + 1;
			if (dir == 2 && cj > 0) nk = k - XMAS_PN;
			if (dir == 3 && cj < XMAS_PN - 1) nk = k + XMAS_PN;
			if (nk < 0) continue;
			near = base + (int)nk;
			if (xs_kind[near] != 1 && !(pass && xs_kind[near] == 3)) continue;
			xs_tex[cell] = xs_tex[near];
			xs_light[cell] = xs_light[near];
			xs_kind[cell] = 3 + pass;
			break;
		}
	}
};

// Distance to the rectangle, not its southwest corner. A split start can have
// several tiles at the same distance. Keep their ordering stable across frames.
float(float i, vector eye) Xmas_PatchDistance =
{
	local vector d, sz;
	d = eye - xs_org[i]; sz = xs_size[i];
	d_x = d_x - bound(0, d_x, sz_x);
	d_y = d_y - bound(0, d_y, sz_y);
	return vlen(d);
};

// A cold tile advances through trace, two wall passes and bind. A cache hit
// skips the first three. The ordinary floor stays visible until it's complete.
void(vector eye) Xmas_PatchSetup =
{
	local float i, k, nearest, distance, ci, cj, kind, off, step, deadline, status;
	local int base, cell, reuse;
	local vector o, sz, p;
	local entity e;
	nearest = XMAS_DRAW_RANGE;
	i = -1;
	for (k = 0; k < xs_n; k = k + 1)
	{
		if (xs_ent[k] || xs_setup[k] < 0) continue;
		distance = Xmas_PatchDistance(k, eye);
		if (distance < nearest) { nearest = distance; i = k; }
	}
	if (i < 0) return;
	deadline = gettime(2) + bound(0.1, cvar("r_xmas_patchbudget"), 1) * 0.001;
	base = (int)(i * XMAS_CELLS);
	o = xs_org[i]; sz = xs_size[i];
	if (!xs_setup[i])
	{
		memfill8((__variant *)&xs_press[base], 0i, (int)(XMAS_CELLS * 4));
		if (xs_cache)
		if (snowtilecache(0, o, sz, xs_key, &xs_tex[base], &xs_light[base]))
		{
			xs_hits = xs_hits + 1;
			xs_setup[i] = XMAS_CELLS;
			xs_walls[i] = XMAS_CELLS * 2;
		}
	}
	// gettime(2) has 0.1 ms resolution. Also cap counts for older clocks.
	if (xs_setup[i] < XMAS_CELLS)
	{
		for (step = 0; step < 128 && xs_setup[i] < XMAS_CELLS; step = step + 1)
		{
			k = xs_setup[i]; cell = base + (int)k;
			cj = floor(k / XMAS_PN); ci = k - cj * XMAS_PN;
			p = [o_x + ci * sz_x / (XMAS_PN - 1), o_y + cj * sz_y / (XMAS_PN - 1), o_z + 40];
			traceline(p, p - '0 0 96', MOVE_NOMONSTERS, world);
			if (trace_ent != world) xs_dynamic[i] = TRUE;
			kind = trace_startsolid ? 2 : ((trace_fraction < 1 && trace_plane_normal_z >= 0.7) ? 1 : 0);
			off = kind == 1 ? trace_endpos_z - o_z : -4;
			xs_tex[cell] = Xmas_PatchTexel(off, kind == 1);
			xs_kind[cell] = kind;
			xs_light[cell] = 0i;
			if (kind == 1)
			{
				xs_floors[i] = xs_floors[i] + 1;
				// Light is smoother than pressure. Share it over small flat
				// blocks only, not over a step, missing floor or tile boundary.
				reuse = cell;
				if (cell & 3i) reuse = cell - 1i;
				else if (cell & (3i * XMAS_PNI)) reuse = cell - XMAS_PNI;
				if (reuse != cell && xs_tex[reuse] == xs_tex[cell]) xs_light[cell] = xs_light[reuse];
				else if (xmas_scaled) xs_light[cell] = Xmas_LightTexel(Xmas_ScaledLight(trace_endpos + '0 0 4', 3, XMAS_PATCHK));
				else xs_light[cell] = Xmas_LightTexel(Xmas_FloorLight(trace_endpos) * (xmas_lmmap ? XMAS_PATCHK : 1));
			}
			xs_setup[i] = k + 1;
			xs_traced = xs_traced + 1;
			if (gettime(2) >= deadline) break;
		}
		if (xs_setup[i] >= XMAS_CELLS && xs_floors[i] < XMAS_CELLS * 0.2)
		{
			xs_setup[i] = -1;
			xs_pending = xs_pending - 1;
		}
		return;
	}
	if (xs_walls[i] < XMAS_CELLS * 2)
	{
		for (step = 0; step < 64 && xs_walls[i] < XMAS_CELLS * 2; step = step + 1)
		{
			Xmas_PatchWalls(i, base);
			if (gettime(2) >= deadline) break;
		}
		if (xs_walls[i] == XMAS_CELLS * 2 && xs_cache && !xs_dynamic[i])
			snowtilecache(1, o, sz, xs_key, &xs_tex[base], &xs_light[base]);
		return;
	}
	status = resourcestatus(RESTYPE_MODEL, 1, XMAS_PATCHMODEL);
	if (status == RESSTATE_LOADING || status == RESSTATE_NOTLOADED) return;
	xs_pending = xs_pending - 1;
	if (status != RESSTATE_LOADED) { xs_setup[i] = -1; return; }
	e = spawn(); xs_ent[i] = e;
	e.classname = "xmas_snow";
	setmodel(e, XMAS_PATCHMODEL);
	setorigin(e, o);
	// Two fractional bits identify shared sides. Sizes remain whole units.
	e.glowmod = sz + [((xs_edges[i] & 1) ? 0.25 : 0) + ((xs_edges[i] & 2) ? 0.5 : 0),
	                  ((xs_edges[i] & 4) ? 0.25 : 0) + ((xs_edges[i] & 8) ? 0.5 : 0), 0];
	e.effects = EF_NOSHADOW;
	if (xs_cache) e.renderflags = XMAS_PVSBOX;
	setsize(e, '-1 -1 -64', [sz_x + 1, sz_y + 1, 80]);
	Xmas_PatchBind(i);
	xs_built = xs_built + 1;
};

// Press the snow within rad units of the segment a..b (a foot's drag; a = b for a ragdoll bone) to `depth` (0..1),
// where it touches: a point more than the snow's depth above the floor is in the air.
void(vector a, vector b, float rad, float depth) Xmas_StampLine =
{
	local float s, i, j, i0, i1, j0, j1, cw, ch, k, d, v, fz, t, ll;
	local vector o, sz, ab, q, at;
	local int tx, base, cell, enc;
	ab = b - a; ab_z = 0;
	ll = ab * ab;
	for (s = 0; s < xs_n; s = s + 1)
	{
		if (!xs_ent[s]) continue;
		o = xs_org[s]; sz = xs_size[s];
		if (max(a_x, b_x) < o_x - rad || max(a_y, b_y) < o_y - rad || min(a_x, b_x) > o_x + sz_x + rad || min(a_y, b_y) > o_y + sz_y + rad) continue;
		if (min(a_z, b_z) < o_z - 48 || max(a_z, b_z) > o_z + 64) continue;
		cw = sz_x / (XMAS_PN - 1); ch = sz_y / (XMAS_PN - 1);
		i0 = max(0, floor((min(a_x, b_x) - rad - o_x) / cw)); i1 = min(XMAS_PN - 1, ceil((max(a_x, b_x) + rad - o_x) / cw));
		j0 = max(0, floor((min(a_y, b_y) - rad - o_y) / ch)); j1 = min(XMAS_PN - 1, ceil((max(a_y, b_y) + rad - o_y) / ch));
		base = (int)(s * XMAS_CELLS);
		for (j = j0; j <= j1; j = j + 1)
		for (i = i0; i <= i1; i = i + 1)
		{
			q = [o_x + i * cw, o_y + j * ch, 0];
			t = (ll > 0.01) ? bound(0, ((q - a) * ab) / ll, 1) : 0;
			at = a + (b - a) * t;
			d = vlen([q_x - at_x, q_y - at_y, 0]);
			if (d >= rad) continue;
			k = j * XMAS_PN + i;
			tx = xs_tex[base + (int)k];
			if (!(tx & (255i << 24i))) continue;
			fz = o_z + (float)(((tx >> 8i) & 255i) * 256i + ((tx >> 16i) & 255i)) / 16 - 2048;
			if (at_z - fz > sz_z + 6) continue;         // above the snow
			v = depth * (1 - (d / rad) * (d / rad));
			cell = base + (int)k;
			enc = (int)rint(v * 255);
			if (!enc) continue;
			if (!xs_press[cell])
			{
				xs_cells[base + (int)xs_active[s]] = cell;
				xs_active[s] = xs_active[s] + 1;
			}
			else if (v <= xs_press[cell] * pow(0.5, max(0, cltime - xs_kind[cell]) / 30)) continue;
			xs_press[cell] = v;
			xs_kind[cell] = cltime;
			xs_marked[s] = TRUE;
			if (enc == (tx & 255i)) continue;
			xs_tex[cell] = (tx & ~255i) | enc;
			xs_dirty[s] = TRUE;
		}
		xs_stamps = xs_stamps + 1;
	}
};

// Feet drag two trenches through the snow, a little either side of the body's path (Lex: "a foot drag").
void(float slot, vector feet) Xmas_FootStamp =
{
	local vector d, side, l, r;
	if (slot < 0 || slot > XF_REPLAY || cvar("r_xmas_drag") <= 0) return;
	d = feet - (xf_lastl[slot] + xf_lastr[slot]) * 0.5;
	d_z = 0;
	if (vlen(d) > 160 || xf_lastl[slot] == '0 0 0')
	{	// a teleport or the first sample
		xf_lastl[slot] = xf_lastr[slot] = feet;
		return;
	}
	if (vlen(d) < 1) return;
	d = normalize(d);
	side = [-d_y, d_x, 0] * 4.5;
	l = feet + side; r = feet - side;
	Xmas_StampLine(xf_lastl[slot], l, 3.6, 0.85);
	Xmas_StampLine(xf_lastr[slot], r, 3.6, 0.85);
	xf_lastl[slot] = l; xf_lastr[slot] = r;
};

float xd_tagmi, xd_tags[7];
void(entity e) Xmas_DollStamp =
{
	local float b, s, near;
	local vector o, sz;
	if (!e || !e.skeletonindex) return;
	// Only a body over (or within 160 units of) a patch.
	near = FALSE;
	for (s = 0; s < xs_n; s = s + 1)
	{
		if (!xs_ent[s]) continue;
		o = xs_org[s]; sz = xs_size[s];
		if (e.origin_x > o_x - 160 && e.origin_y > o_y - 160 && e.origin_x < o_x + sz_x + 160 && e.origin_y < o_y + sz_y + 160)
		if (fabs(e.origin_z - o_z) < 160) near = TRUE;
	}
	if (!near) return;
	if (e.modelindex != xd_tagmi)
	{
		xd_tagmi = e.modelindex;
		xd_tags[0] = gettagindex(e, "Hip"); xd_tags[1] = gettagindex(e, "Spine2"); xd_tags[2] = gettagindex(e, "Head");
		xd_tags[3] = gettagindex(e, "Hand_L"); xd_tags[4] = gettagindex(e, "Hand_R");
		xd_tags[5] = gettagindex(e, "Foot_L"); xd_tags[6] = gettagindex(e, "Foot_R");
	}
	for (b = 0; b < 7; b = b + 1)
		if (xd_tags[b] > 0)
		{
			o = QP_Tag(e, xd_tags[b]);
			Xmas_StampLine(o, o, (b < 2 ? 11 : 7) * max(e.scale, 1), 1);
		}
};

// P2336: use Watch_Sample's feet even in a clean video or when the viewer is a spectator.
// Don't join the two sides of a seek, a skipped attempt or a teleport with a line.
void(float lift) Xmas_ReplayStamp =
{
	if (xf_seekid != rec_wt_seekid || xf_snap != rec_wt_snc || rec_wt_fit == INTERP_SNAP || cvar("r_xmas_drag") <= 0)
		xf_lastl[XF_REPLAY] = '0 0 0';
	xf_seekid = rec_wt_seekid;
	xf_snap = rec_wt_snc;
	if (rec_wt_ducked) lift = lift * 0.5;
	Xmas_FootStamp(XF_REPLAY, rec_wt_org - [0, 0, lift]);
};

// Maintain the old 30 s half-life even after a long absence. Visit active
// cells only, retiring a finished one by swapping the tail into its place.
void(float s) Xmas_Settle =
{
	local float left, n, v;
	local int base, k, enc;
	if (!xs_active[s] || cltime < xs_decayat[s]) return;
	base = (int)(s * XMAS_CELLS);
	n = xs_cursor[s];
	for (left = 128; left > 0 && n < xs_active[s]; left = left - 1)
	{
		k = xs_cells[base + (int)n];
		v = xs_press[k] * pow(0.5, max(0, cltime - xs_kind[k]) / 30);
		enc = (int)rint(v * 255);
		if (enc) n = n + 1;
		else
		{
			xs_press[k] = 0;
			xs_active[s] = xs_active[s] - 1;
			xs_cells[base + (int)n] = xs_cells[base + (int)xs_active[s]];
		}
		if ((xs_tex[k] & 255i) == enc) continue;
		xs_tex[k] = (xs_tex[k] & ~255i) | enc;
		xs_dirty[s] = TRUE;
	}
	if (n >= xs_active[s]) { n = 0; xs_decayat[s] = cltime + 0.25; }
	xs_cursor[s] = n;
	xs_marked[s] = (xs_active[s] > 0);
};

void() Xmas_PatchFrame =
{
	local float i, s, distance, lift;
	local vector sz;
	local string modelname;
	local entity b;
	local vector eye;
	if ((!snow_gl && !snow_vk2) || !xs_n || cvar("r_xmas_snowpatch") <= 0 || !Xmas_SnowCover())
	{
		xf_lastl[XF_REPLAY] = '0 0 0';
		return;
	}
	eye = getproperty(VF_ORIGIN);
	if (xs_pending) Xmas_PatchSetup(eye);
	if (!xs_built) return;
	lift = FS_MovementProfileGoldSrc(serverkey("*movementprofile")) ? 36 : 0; // centre-origin hulls
	if (rec_wt_on)
		Xmas_ReplayStamp(lift);
	else if (!getstatf(STAT_FS_SPEC))
		Xmas_FootStamp(player_localnum, pmove_org - [0, 0, lift]);
	for (b = pb_list; b; b = b.pb_nextbody)
		if (b.pb_n && b.pb_slot != player_localnum + 1)
			Xmas_FootStamp(b.pb_slot - 1, b.pb_rorg - [0, 0, lift]);
	Xmas_DollStamp(qp_doll);
	for (i = 0; i < QP_REMOTE_MAX; i = i + 1)
		if (qp_remote[i]) Xmas_DollStamp(qp_remote[i]);
	for (i = 0; i < QP_PILE_MAX; i = i + 1)
		if (qp_pile[i]) Xmas_DollStamp(qp_pile[i]);
	// One recovery slice per frame globally, round-robin between touched tiles.
	for (i = 0; i < xs_n; i = i + 1)
	{
		s = xs_next; xs_next = xs_next + 1;
		if (xs_next >= xs_n) xs_next = 0;
		if (!xs_active[s] || cltime < xs_decayat[s]) continue;
		Xmas_Settle(s);
		break;
	}
	for (i = 0; i < xs_n; i = i + 1)
	{
		if (!xs_ent[i]) continue;
		distance = Xmas_PatchDistance(i, eye);
		if (distance >= XMAS_DRAW_RANGE) continue;
		if (xs_dirty[i] && cltime - xs_upat[i] >= 1 / 30) Xmas_PatchUpload(i);
		// Hysteresis avoids switching back and forth near the LOD boundary.
		if (xs_far && (distance < 1400 || distance > 1600))
		{
			modelname = distance > 1600 ? XMAS_FARMODEL : XMAS_PATCHMODEL;
			if (strcmp(modelname, xs_ent[i].model))
			if (resourcestatus(RESTYPE_MODEL, 1, modelname) == RESSTATE_LOADED)
			{
				setmodel(xs_ent[i], modelname);
				sz = xs_size[i];
				setsize(xs_ent[i], '-1 -1 -64', [sz_x + 1, sz_y + 1, 80]);
			}
		}
		addentity(xs_ent[i]);
	}
};

// ---- the Santa hat on Quake heads, and knocked off ----

// Head and neck bones give the head's up; the hat's +x (its bent tip) follows the body's facing.
void(entity e) Xmas_HatQuake =
{
	local vector fwd;
	if (!xmas_havehat || !e || !e.modelindex) return;
	if (e.modelindex != xh_tagmi)
	{
		xh_tagmi = e.modelindex;
		xh_head = gettagindex(e, "Head");     // Xmas_HeadPos reads it
	}
	// P2322: the skull's own frame (QP_HeadFrame), so the brim no longer swings through the face as the neck bends.
	if (!QP_HeadFrame(e)) return;
	// The bent tip (the model's +x) hangs toward the back of the head, pompom showing behind.
	fwd = -qp_headfwd;
	if (qp_ragman) xh_wear.origin = qp_headpos + qp_headup * (5.6 * e.scale);
	else xh_wear.origin = qp_headpos + (qp_headup * 5 + qp_headfwd * 1.2) * e.scale;
	// P2507: vectoangles is already an entity's (r_meshpitch -1 applied, +pitch up); negating it tipped the hat
	// the wrong way as the head looked up or down (level, the pitch is 0 and it looked right)
	xh_wear.angles = vectoangles(fwd, qp_headup);
	xh_wear.scale = QP_SANTA_SCALE * e.scale;
	xh_wear.alpha = (e.alpha > 0) ? e.alpha : 1;
	xh_wear.renderflags = e.renderflags & ~QP_SWAPCOLORS;
	addentity(xh_wear);
	Inv_AuraPiece(xh_wear);	// P2522
};

// P2522: QP_SelfItems, in a third-person view: your own hat as QP_SelfFrame left it in xh_wear.
void() Xmas_AuraSelfHat =
{
	if (!xh_wear) return;
	inv_aurarec = TRUE;
	Inv_AuraPiece(xh_wear);
	inv_aurarec = FALSE;
};

vector(float slot) Xmas_HeadPos =
{
	local entity b;
	if (slot == player_localnum && qp_self && qp_mi)
		if (qp_self.modelindex == qp_mi && xh_head > 0)
			return QP_Tag(qp_self, xh_head) + '0 0 6';
	b = Body_Find(slot);
	if (b && b.modelindex == qp_mi && qp_mi && xh_head > 0)
		return QP_Tag(b, xh_head) + '0 0 6';
	if (b) return b.origin + '0 0 62';
	return '0 0 0';
};

// The worn hat this slot would lose: 1 the Santa hat, 2 the crown, 0 none (or already off).
float(float slot) Hats_Worn =
{
	local vector kit;
	if (Hats_Off(slot)) return 0;
	if (xmas_havehat && Xmas_HatOn(slot)) return 1;
	kit = Inv_Public(slot);
	return ((kit_z >= 1 && kit_z <= 12) || kit_z == DUNCE_CAP) ? 2 : 0;
};

// P2322: the hat this slot owns, worn or not (Hats_Worn without the off-window after a crash).
float(float slot) Hats_Kit =
{
	local vector kit;
	if (slot < 0 || slot >= 64) return 0;
	if (xmas_havehat && (cvar("r_xmas_hattest") || Inv_SantaFlag(slot) == 1)) return 1;
	kit = Inv_Public(slot);
	return ((kit_z >= 1 && kit_z <= 12) || kit_z == DUNCE_CAP) ? 2 : 0;
};

// The loose hats that came off `scene` go with it (QP_FreeDoll, QP_RemoteFree, QP_PileFree).
void(entity scene) Hats_SceneGone =
{
	local float i;
	if (!scene) return;
	for (i = 0; i < XMAS_HATS; i = i + 1)
		if (xh_loose[i])
		if (xh_loose[i].xh_scene == scene)
		{
			remove(xh_loose[i]);
			xh_loose[i] = world;
		}
};

// P2294 (was Xmas_HatCrash): a crash knocks the worn hat off -- the Santa hat or the paper crown. With a crash
// body (`scene`) it leaves from that body's head and lasts as long as the body; without one it leaves from the
// live head (or `at`) and fades after 12 s as before. Started clear of the wall it hit: from the body's centre
// out to the head, stopping short of solid (a head pressed into the wall started inside it and never showed).
void(float slot, entity scene, vector at, vector vel, vector normal) Hats_KnockOff =
{
	local float i, oldest, kind, sc;
	local entity h;
	local vector v, from, kit, box;
	if (cvar("r_xmas_hatfall") <= 0) return;
	kind = Hats_Worn(slot);
	if (!kind && scene) kind = Hats_Kit(slot);   // P2322: every crash body gets its hat, even inside the last one's off-window
	if (!kind) return;
	sc = qp_mi ? QP_StandingScale() : 1;
	if (scene && QP_HeadFrame(scene))
	{
		sc = scene.scale;
		at = qp_headpos + qp_headup * ((qp_ragman ? 5.6 : 4) * sc);
		from = scene.origin;
	}
	else
	{
		if (at == '0 0 0') at = Xmas_HeadPos(slot);
		if (at == '0 0 0') return;
		from = at - '0 0 24';
	}
	from = from + normal * 10;
	box = '4 4 4';
	tracebox(from, -box, box, at + normal * 4, MOVE_NOMONSTERS, world);
	if (!trace_startsolid) at = trace_endpos;
	oldest = -1;
	for (i = 0; i < XMAS_HATS; i = i + 1)
	{
		if (!xh_loose[i]) { oldest = i; break; }
		// a hat with no body goes before one that belongs to a kept body
		if (oldest < 0) oldest = i;
		else if ((xh_loose[i].xh_scene != world) < (xh_loose[oldest].xh_scene != world)) oldest = i;
		else if ((xh_loose[i].xh_scene != world) == (xh_loose[oldest].xh_scene != world))
		if (xh_loose[i].xh_born < xh_loose[oldest].xh_born) oldest = i;
	}
	if (xh_loose[oldest]) remove(xh_loose[oldest]);
	h = spawn();
	h.classname = "xmas_hat";
	h.xh_kind = (kind == 2) ? 1 : 0;
	if (kind == 2)
	{
		kit = Inv_Public(slot);
		h.xh_crown = kit_z;
		h.xh_rad = qp_mi ? QP_CROWN_RAD * sc : 11;     // as worn (QP_CrownQuake, P2322)
	}
	else
	{
		setmodel(h, "models/christmas/santa.iqm");
		h.scale = qp_mi ? QP_SANTA_SCALE * sc : 1;      // as it was worn (Xmas_HatQuake)
	}
	h.origin = at;
	// P2294: a pop up and a little off the wall, sliding along it as the body does (QP_SeedDoll: 72% of at most
	// 260 u/s). P2287 bounced what was left of the speed back off the wall, which threw the hat about 150 units
	// out, past the crash camera, so it often seemed not to fall at all.
	v = vel - normal * (vel * normal);
	v_z = 0;
	if (vlen(v) > 260) v = normalize(v) * 260;
	h.velocity = v * 0.72 + normal * (35 + random() * 30) + [Xmas_Rand2() * 25, Xmas_Rand2() * 25, 190 + random() * 50];
	h.xh_avel = [Xmas_Rand2() * 540, Xmas_Rand2() * 360, Xmas_Rand2() * 720];
	h.angles = [0, vectoyaw(vel), 0];
	h.xh_born = cltime;
	h.xh_scene = scene;
	h.effects = EF_NOSHADOW;
	h.colormod = '1 1 1';
	xh_loose[oldest] = h;
	// Off until the crash is over (Hats_Back), or 6 s for a crash with no body (a stock body's, or no ragdoll).
	if (slot >= 0 && slot < 64) xh_back[slot] = cltime + (scene ? 30 : 6);
	xh_falls = xh_falls + 1;
	if (cvar("hud_joke_debug"))
		print(sprintf("hat: %s off slot %g at %v (body %g)\n", (kind == 2) ? "crown" : "Santa hat", slot, at, scene != world));
};

// Stock bodies get no crash event (cl_quakecrash.qc is Quake only): a wearer whose speed falls by more
// than 60% inside a frame or two, against a wall it was heading into, loses the hat.
.float xh_spd, xh_spdt;
.vector xh_vel;
void(entity b) Xmas_BodyCrash =
{
	local float s;
	local vector dir, mid;
	if (!Hats_Worn(b.pb_slot - 1) || cvar("r_xmas_hatfall") <= 0) { b.xh_spd = 0; return; }
	s = vlen([b.pb_rvel_x, b.pb_rvel_y, 0]);
	if (b.xh_spd > 700 && s < b.xh_spd * 0.4 && cltime - b.xh_spdt < 0.2)
	{
		dir = normalize([b.xh_vel_x, b.xh_vel_y, 0]);
		mid = b.origin + '0 0 18';
		tracebox(mid, '-16 -16 0', '16 16 36', mid + dir * 24, MOVE_NOMONSTERS, world);
		if (trace_fraction < 1 && fabs(trace_plane_normal_z) < 0.7)
			Hats_KnockOff(b.pb_slot - 1, world, '0 0 0', b.xh_vel, trace_plane_normal);
	}
	b.xh_spd = s;
	b.xh_vel = b.pb_rvel;
	b.xh_spdt = cltime;
};

void() Xmas_HatsFrame =
{
	local float i, dt, age, vn, tall, hasfreed;
	local entity h;
	local vector p, v, n, box, lo;
	dt = bound(0, frametime, 0.05);
	hasfreed = checkbuiltin(wasfreed);
	for (i = 0; i < XMAS_HATS; i = i + 1)
	{
		h = xh_loose[i];
		if (!h) continue;
		age = cltime - h.xh_born;
		// P2294: a hat that came off a crash body stays while the body does (its frees remove it too)
		if (h.xh_scene)
		{
			if (hasfreed)
			if (wasfreed(h.xh_scene)) { remove(h); xh_loose[i] = world; continue; }
			if (age < 0) { remove(h); xh_loose[i] = world; continue; }
		}
		else if (age > 12 || age < 0) { remove(h); xh_loose[i] = world; continue; }
		box = h.xh_kind ? [h.xh_rad, h.xh_rad, h.xh_rad] : '4 4 0';
		lo = h.xh_kind ? -box : '-4 -4 0';
		if (!h.xh_kind) box = '4 4 6';
		if (!h.xh_rest)
		{
			h.velocity_z = h.velocity_z - 800 * dt;
			p = h.origin + h.velocity * dt;
			tracebox(h.origin, lo, box, p, MOVE_NOMONSTERS, world);
			if (trace_fraction < 1 && !trace_startsolid)
			{
				h.origin = trace_endpos;
				n = trace_plane_normal;
				v = h.velocity;
				vn = v * n;
				h.velocity = (v - n * vn * 1.45) * 0.6;
				h.xh_avel = h.xh_avel * 0.5;
				if (n_z > 0.7 && vlen(h.velocity) < 70)
				{
					h.xh_rest = TRUE;
					h.angles = [0, h.angles_y, h.xh_kind ? 90 : 78];     // on its side
				}
			}
			else if (!trace_startsolid)
				h.origin = p;
			else
				h.xh_rest = TRUE;
			if (!h.xh_rest) h.angles = h.angles + h.xh_avel * dt;
		}
		// P2322: the else belonged to the debug line, so a crash body's hat faded out at 12 s while its body stayed.
		if (h.xh_scene) h.alpha = (h.xh_scene.alpha > 0) ? h.xh_scene.alpha : 1;   // fades with its body
		else h.alpha = bound(0.01, (12 - age) / 2, 1);
		if (cvar("hud_joke_debug") >= 3) print(sprintf("hat %g: %v rest %g alpha %g\n", i, h.origin, h.xh_rest, h.alpha));
		if (h.xh_kind)
		{
			tall = h.xh_rad * (14 / 11);
			makevectors(h.angles);
			Inv_CrownAt(h.origin - v_up * (tall * 0.5), v_up, v_forward, h.xh_rad, tall, h.xh_crown, h.alpha);
		}
		else
			addentity(h);
	}
};

// ---- bells and a distant ho ho ho ----

void() Xmas_AmbienceLoad =
{
	local float i;
	xa_have = 0;
	for (i = 1; i <= 3; i = i + 1)
	{
		if (Snow_Exists(sprintf("sound/christmas/sleigh%g.ogg", i))) { precache_sound(sprintf("christmas/sleigh%g.ogg", i)); xa_have = xa_have | 1; }
		if (Snow_Exists(sprintf("sound/christmas/hohoho%g.ogg", i))) { precache_sound(sprintf("christmas/hohoho%g.ogg", i)); xa_have = xa_have | 2; }
	}
};

string(string kind) Xmas_PickSound =
{
	local float i, tries;
	for (tries = 0; tries < 6; tries = tries + 1)
	{
		i = 1 + floor(random() * 3);
		if (Snow_Exists(sprintf("sound/christmas/%s%g.ogg", kind, i))) return sprintf("christmas/%s%g.ogg", kind, i);
	}
	return "";
};

void() Xmas_Ambience =
{
	local float vol, f, yaw;
	local vector eye, d;
	local string snd;
	vol = bound(0, cvar("r_xmas_sounds"), 1);
	if (!xmas_on || vol <= 0 || !xa_have)
	{
		if (xa_sleigh) { stopsound(xa_sleigh, CHAN_BODY); remove(xa_sleigh); xa_sleigh = world; }
		return;
	}
	eye = getproperty(VF_ORIGIN);
	if (!xa_nextbell) { xa_nextbell = cltime + 25 + random() * 35; xa_nexthoho = cltime + 70 + random() * 90; }
	if (xa_sleigh)
	{
		f = (cltime - xa_t0) / xa_dur;
		if (f >= 1) { remove(xa_sleigh); xa_sleigh = world; }
		else setorigin(xa_sleigh, eye + xa_from + (xa_to - xa_from) * f);   // passes over wherever you are
	}
	else if (cltime >= xa_nextbell && (xa_have & 1))
	{
		snd = Xmas_PickSound("sleigh");
		yaw = random() * 360;
		makevectors([0, yaw, 0]);
		xa_from = v_forward * 1500 + v_right * 900 + '0 0 700';
		xa_to = v_forward * 500 - v_right * 1500 + '0 0 600';
		xa_t0 = cltime;
		xa_dur = 10;
		xa_sleigh = spawn();
		xa_sleigh.classname = "xmas_sleigh";
		setorigin(xa_sleigh, eye + xa_from);
		if (strcmp(snd, "")) sound(xa_sleigh, CHAN_BODY, snd, vol * 0.7, 0.3);
		xa_bells = xa_bells + 1;
		xa_nextbell = cltime + 55 + random() * 65;
	}
	if (cltime >= xa_nexthoho && (xa_have & 2))
	{
		// Not over a timed run: a voice out of nowhere mid-stage is a distraction, not a joke.
		if (getstatf(STAT_FS_TIMERSTATE) == TS_RUNNING)
			xa_nexthoho = cltime + 15;
		else
		{
			snd = Xmas_PickSound("hohoho");
			makevectors([0, random() * 360, 0]);
			d = v_forward * 1400 + '0 0 450';
			if (strcmp(snd, "")) pointsound(eye + d, snd, vol * 0.8, 0.35);
			xa_hohos = xa_hohos + 1;
			xa_nexthoho = cltime + 150 + random() * 150;
		}
	}
};

// ---- fog and grade where the map has none ----

// cl_fog.qc folds this into its change test and calls Xmas_FogEmit where a map would emit "fog 0".
float() Xmas_FogState = { return xmas_on ? bound(0, cvar("r_xmas_fog"), 2) : 0; };
float() Xmas_FogEmit =
{
	local float a;
	a = Xmas_FogState();
	if (a <= 0) return FALSE;
	// Linear fog (r_fog_linear 1): end, colour, alpha, start -- at most a quarter by 6000 units.
	localcmd(sprintf("fog %g %g %g %g %g %g\n", 6000, 0.78, 0.84, 0.92, 0.25 * a, 300));
	return TRUE;
};

void() Xmas_GradeFrame =
{
	local float want;
	local string cur;
	cur = cvar_string("r_colourcorrection");
	want = (xmas_on && xmas_gradefree && cvar("r_xmas_grade") > 0 && cvar("r_postprocess") != 0);
	if (want)
	{
		if (!strcmp(cur, "")) cvar_set("r_colourcorrection", XMAS_GRADE);
	}
	else if (!strcmp(cur, XMAS_GRADE))
		cvar_set("r_colourcorrection", "");
};

// ---- lifecycle ----

// P2358: make the GL programs visible to mapready's fog pass. The real materials
// must wait for their mask and light images; never register those names early.
void() Xmas_WarmSnow =
{
	if (!Xmas_On() || !snow_gl) return;
	if (cvar("r_glsl_warm") <= 0 || cvar("r_mapready_budget") <= 0) return;

	if (cvar("r_snow") > 0 && cvar("r_snow_density") > 0 && cvar("r_snow_alpha") > 0)
	if (Snow_Exists("models/christmas/flakes.iqm") || Snow_Exists("models/snow/flakes.iqm"))
	{
		shaderforname("ftesurf_snow");      // the model's own material, even with a rolling mask
		if (snow_v2 && !cvar("r_snow_indoor"))
			shaderforname("ftesurf/warm_flakes", "{\n{\nprogram ftesurf_snow2\nmap $blackimage\n}\n}\n");
	}
	// Start zones can arrive after the world. Don't read the previous map's table here.
	if (xmas_coverok && cvar("r_xmas_floor") > 0 && cvar("r_xmas_snowpatch") > 0)
	if (Snow_Exists(XMAS_PATCHMODEL) && Snow_Exists("glsl/ftesurf_snowpatch2.glsl"))
		shaderforname("ftesurf/warm_patch", "{\n{\nprogram ftesurf_snowpatch2\nmap $blackimage\nmap $whiteimage\n}\n}\n");
};

void() Xmas_Load =
{
	local string cur;
	if (strcmp(xmas_map, "")) strunzone(xmas_map);
	xmas_map = strzone(serverkey("map"));
	Xmas_PropsClear();
	Xmas_PatchClear();
	xmas_zonesig = -1;
	xmas_zonecheck = 0;
	// A cold displacement program can block the first draw for hundreds of
	// milliseconds. Admit it at map load only, while shader warm-up can run.
	xmas_deep_loaded = (Xmas_On() && cvar("r_xmas_snowpatch") > 0 && cvar("r_xmas_floor") > 0);
	xmas_probed = FALSE;
	Xmas_StepsLoad();
	Xmas_AmbienceLoad();
	xmas_havehat = (Snow_Exists("models/christmas/santa.iqm") && Snow_Exists("models/christmas/santa.png"));
	if (xmas_havehat)
	{
		precache_model("models/christmas/santa.iqm");
		if (!xh_wear) xh_wear = spawn();
		xh_wear.classname = "xmas_hatworn";
		setmodel(xh_wear, "models/christmas/santa.iqm");
		xh_wear.effects = EF_NOSHADOW;
		xh_wear.colormod = '1 1 1';
	}
	// The hl2 plugin names the map's own grade at model load, before CSQC_WorldLoaded.
	cur = cvar_string("r_colourcorrection");
	xmas_gradefree = (!strcmp(cur, "") || !strcmp(cur, XMAS_GRADE));
	if (!Snow_Exists("glsl/ftesurf_xmasgrade.glsl")) xmas_gradefree = FALSE;   // an older install (lobby code)
	if (!strcmp(cur, XMAS_GRADE)) cvar_set("r_colourcorrection", "");
	xmas_fogstate = -1;
	xa_nextbell = xa_nexthoho = 0;
	if (xa_sleigh) { stopsound(xa_sleigh, CHAN_BODY); remove(xa_sleigh); xa_sleigh = world; }
};

// CSQC_RendererRestarted (via Snow_Lost): images are gone; the patch shaders are made again.
void() Xmas_Lost =
{
	local float i;
	// The dynamic patch program is independent of static floor coverage.
	// Refresh bindings in either renderer, never keep a stale image handle.
	if (!snow_gl && !snow_vk2)
	{
		Xmas_PatchClear();
		return;
	}
	if (!xs_n)
	{
		xmas_zonesig = -1;
		xmas_zonecheck = 0;
	}
	for (i = 0; i < xs_n; i = i + 1)
	{
		if (xs_ent[i]) Xmas_PatchBind(i);
	}
};

void() Xmas_Shutdown =
{
	if (xmas_coverok)
	if (xmas_coverset != 0) cvar_set("r_snowcover", "0");
	xmas_coverset = -1;
	if (!strcmp(cvar_string("r_colourcorrection"), XMAS_GRADE)) cvar_set("r_colourcorrection", "");
};

// After Winter_Frame: the final camera, before renderscene.
void() Xmas_Frame =
{
	local float want, sig, i, pl, props, deep;
	local vector eye, zmn, zmx;
	if (strcmp(serverkey("map"), xmas_map)) Xmas_Load();
	xmas_on = Xmas_On();
	want = Xmas_SnowCover() ? bound(0, cvar("r_xmas_floor"), 1) : 0;
	if (xmas_coverok)
	if (want != xmas_coverset)
	{
		xmas_coverset = want;
		cvar_set("r_snowcover", ftos(want));
	}
	Xmas_GradeFrame();
	if (xmas_fogstate != Xmas_FogState())
	{
		xmas_fogstate = Xmas_FogState();
		vbsp_fog_lastonoff = -1;                  // cl_fog.qc emits again on its next frame
	}
	Xmas_HatsFrame();
	Xmas_Ambience();                          // also stops a passing sleigh when Christmas goes off
	if (!rec_wt_on || !xmas_on) xf_lastl[XF_REPLAY] = '0 0 0';
	if (!xmas_on)
	{
		if (xmas_deep) { Xmas_PatchClear(); xmas_deep = FALSE; }
		if (xmas_props) { Xmas_PropsClear(); xmas_props = FALSE; }
		return;
	}
	// Zones can arrive after the map (downloads, a server table); rebuild when the table changes.
	props = (cvar("r_winter_props") > 0);
	deep = (xmas_deep_loaded && want > 0 && cvar("r_xmas_snowpatch") > 0);
	if (cltime >= xmas_zonecheck || zone_generation != xmas_zonegen || props != xmas_props || deep != xmas_deep)
	{
		xmas_zonecheck = cltime + 1;
		sig = zone_count;
		if (zone_count > 0)
		{
			zmn = zone_zmins[0]; zmx = zone_zmaxs[0];
			sig = sig * 7919 + zmn_x + zmx_y * 3 + zone_bottom[0] * 7;
		}
		if (sig != xmas_zonesig || zone_generation != xmas_zonegen)
		{
			xmas_zonesig = sig;
			xmas_zonegen = zone_generation;
			xmas_props = xmas_deep = xmas_probed = FALSE;
			Xmas_PropsClear();
			Xmas_PatchClear();
		}
		if ((props || deep) && !xmas_probed && zone_count)
		{
			Xmas_LightProbe();
			xmas_probed = TRUE;
		}
		if (props && !xmas_props) Xmas_PropsBuild();
		if (deep && !xmas_deep) Xmas_PatchBuild();
		if (!deep && xmas_deep) Xmas_PatchClear();
		if (!props && xmas_props) Xmas_PropsClear();
		xmas_props = props; xmas_deep = deep;
	}
	if (props)
	{
		eye = getproperty(VF_ORIGIN);
		pl = bound(0, cvar("r_xmas_proplight"), 4);
		for (i = 0; i < xp_n; i = i + 1)
			if (vlen(xp_ent[i].origin - eye) < 3500)
			{
				xp_ent[i].colormod = '1 1 1' * (xp_ent[i].xp_shade * pl);
				addentity(xp_ent[i]);
			}
	}
	Xmas_PatchFrame();
};

void(string name, string what) Xmas_CvarLine =
{
	print(sprintf("  %-18s %-14s %s\n", name, strcat("\"", cvar_string(name), "\""), what));
};

void() Xmas_Cvars =
{
	print("Christmas mode settings (saved; type a name and a value to change one):\n");
	Xmas_CvarLine("r_christmas", "2 auto (1 Dec - 8 Jan), 1 always, 0 never");
	Xmas_CvarLine("r_snow", "falling snow 1 on, 0 off");
	Xmas_CvarLine("r_snow_density", "share of flakes drawn, 0..1");
	Xmas_CvarLine("r_snow_layers", "1 or 2 flake fields (2 = twice as many)");
	Xmas_CvarLine("r_snow_px", "flake size in pixels (0 = world-sized flakes)");
	Xmas_CvarLine("r_snow_alpha", "flake opacity, 0..1");
	Xmas_CvarLine("r_snow_colour", "flake colour, r g b");
	Xmas_CvarLine("r_snow_sparkle", "twinkle, 0..1");
	Xmas_CvarLine("r_snow_glint", "bright glints, 0..1");
	Xmas_CvarLine("r_snow_speed", "fall speed, units/s");
	Xmas_CvarLine("r_snow_sway", "side-to-side drift, units");
	Xmas_CvarLine("r_snow_wind", "wind, x y z units/s");
	Xmas_CvarLine("r_snow_streak", "seconds of motion a flake streaks over at speed (0 none)");
	Xmas_CvarLine("r_snow_streakmax", "longest streak in pixels (0 no limit)");
	Xmas_CvarLine("r_snow_spinblur", "streaks from turning the view, 0..1");
	Xmas_CvarLine("r_snow_pvs", "1: no snow where you cannot see (other stages)");
	Xmas_CvarLine("r_snow_indoor", "1: snow falls everywhere, under roofs too; 0 only under open sky");
	Xmas_CvarLine("r_xmas_floor", "snow on floors, 0..1 (OpenGL or supported Vulkan Source maps)");
	Xmas_CvarLine("r_xmas_snowpatch", "deep snow on start floors, 1 enable on map load, 0 off");
	Xmas_CvarLine("r_xmas_patchbudget", "nearby snow setup target in ms per frame, 0.1..1");
	Xmas_CvarLine("r_xmas_patchdepth", "deep snow depth in units (next map)");
	Xmas_CvarLine("r_xmas_patchlight", "deep snow brightness against the map's light");
	Xmas_CvarLine("r_xmas_drag", "feet drag trenches through deep snow, 1 on, 0 off");
	Xmas_CvarLine("r_xmas_proplight", "trees and snowmen brightness against the floor under them");
	Xmas_CvarLine("r_winter_props", "trees, snowmen and gifts round starts, 1 on, 0 off");
	Xmas_CvarLine("r_xmas_fog", "fog on maps without their own, 0..2");
	Xmas_CvarLine("r_xmas_grade", "snowy colour grade on maps without their own, 0..1");
	Xmas_CvarLine("r_xmas_sounds", "sleigh bells and ho ho ho volume, 0..1");
	Xmas_CvarLine("r_xmas_hatfall", "crashes knock the Santa hat off, 1 on, 0 off");
};

float(string cmd) Xmas_ConsoleCommand =
{
	local vector fwd;
	if (!strcmp(argv(0), "xmas_cvars")) { Xmas_Cvars(); return TRUE; }
	if (!strcmp(argv(0), "xmas_bench"))
	{	// tests: what the deep snow's setup pays a cell (a floor trace, a light sample) and the sky mask a column
		local float t0, t1, t2, t3, t4, b, hits;
		local vector e, q;
		e = getproperty(VF_ORIGIN);
		t0 = gettime(1);
		for (b = 0; b < 2000; b = b + 1) { q = e + [(b & 31) * 8, floor(b / 32) * 8, 0]; traceline(q, q - '0 0 96', MOVE_NOMONSTERS, world); }
		t1 = gettime(1);
		for (b = 0; b < 2000; b = b + 1) { q = e + [(b & 31) * 8, floor(b / 32) * 8, 0]; getlight(q); }
		t2 = gettime(1);
		for (b = 0; b < 500; b = b + 1) { q = e + [(b & 15) * 32, floor(b / 16) * 32, 0]; Snow_Roof(q); }
		t3 = gettime(1);
		for (b = 0; b < 2000; b = b + 1) { q = e + [(b & 31) * 8, floor(b / 32) * 8, 0]; getlight(q, 1); }
		t4 = gettime(1);
		hits = 0;
		for (b = 0; b < 2000; b = b + 8) { q = e + [(b & 31) * 8, floor(b / 32) * 8, 0]; if (getlight(q, 1) != getlight(q)) hits = hits + 1; }
		print(sprintf("xmas_bench: floor trace %.2f us, getlight %.2f us, sky column %.2f us, lightmap %.2f us (%g of 250 read it)\n",
		              (t1 - t0) * 500, (t2 - t1) * 500, (t3 - t2) * 2000, (t4 - t3) * 500, hits));
		return TRUE;
	}
	if (!strcmp(argv(0), "xmas_hatdrop"))
	{	// tests: your own hat as if you had hit a wall in front of you at 900 u/s
		makevectors([0, getproperty(VF_ANGLES_Y), 0]);
		fwd = v_forward;
		Hats_KnockOff(player_localnum, world, '0 0 0', fwd * 900, -fwd);
		return TRUE;
	}
	if (strcmp(argv(0), "xmas_info")) return FALSE;   // tokenized by CSQC_ConsoleCommand
	local float i, k, n;
	print(sprintf("xmas: floor light from the lightmap: engine %g, this map %g\n", xmas_lm, xmas_lmmap));
	print(sprintf("xmas: on %g (r_christmas %s, season %g), floor snow %g (engine %g), steps kind %g\n",
	              xmas_on, cvar_string("r_christmas"), xmas_season, xmas_coverset, xmas_coverok, xmas_stepkind));
	print(sprintf("xmas: props %g, snow patches %g (stamps %g), loose hats %g falls, grade %g (%s), fog %g\n",
	              xp_n, xs_n, xs_stamps, xh_falls, xmas_gradefree, cvar_string("r_colourcorrection"), xmas_fogstate));
	if (!xmas_deep_loaded && cvar("r_xmas_snowpatch") > 0) print("xmas: enable Christmas floor snow and reload the map to add deep snow\n");
	print(sprintf("xmas: deep ready %g pending %g traces %g cache %g hits %g uploads %g\n", xs_built, xs_pending, xs_traced, xs_cache, xs_hits, xs_uploads));
	print(sprintf("xmas: sounds %g (bells %g, ho ho ho %g)\n", xa_have, xa_bells, xa_hohos));
	for (i = 0; i < xp_n; i = i + 1)
		print(sprintf("xmas: prop %g %s at %v lightmap %v cube %v shade %.2f\n", i, xp_ent[i].model, xp_ent[i].origin,
			getlight(xp_ent[i].origin + '0 0 4', 1), getlight(xp_ent[i].origin + '0 0 24'), xp_ent[i].xp_shade));
	for (i = 0; i < xs_n; i = i + 1)
	{
		n = 0;
		if (xs_setup[i] >= XMAS_CELLS)
			for (k = 0; k < XMAS_CELLS; k = k + 1)
				if (xs_tex[(int)(i * XMAS_CELLS + k)] & (255i << 24i)) n = n + 1;
		print(sprintf("xmas: patch %g setup %g floor cells %g at %v size %v\n", i, xs_setup[i], n, xs_org[i], xs_size[i]));
		if (xs_ent[i]) print(sprintf("xmas: patch %g entity glowmod %v model %s\n", i, xs_ent[i].glowmod, xs_ent[i].model));
	}
	Snow_Info();
	return TRUE;
};
