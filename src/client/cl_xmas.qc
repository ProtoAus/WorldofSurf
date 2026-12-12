// P2287: Christmas mode on every map while Xmas_On() (cl_winter.qc). Engine floor snow (r_snowcover),
// snow footsteps, props round start/stage zones, deformable snow on start floors, the Santa hat on
// Quake heads and knocked off by crashes, sleigh bells / a distant "ho ho ho", a slight fog where the
// map has none (cl_fog.qc) and a snowy grade where it has no grade (glsl/ftesurf_xmasgrade.glsl).
// Visual and audio only: no collision, nothing the server or a recording sees.

#define XMAS_PROPS 24          // zone props
#define XMAS_PATCHES 6           // snow patches
#define XMAS_PN 64            // patch texels a side = tools/snowpatch.py --grid
#define XMAS_PNI 64i
#define XMAS_CELLS 4096
#define XMAS_PSIZE 768     // a patch's widest side
#define XMAS_HATS 8           // loose hats
#define XMAS_GRADE "ftesurf/xmasgrade"   // scripts/winter.shader

float xmas_on, xmas_coverok, xmas_gradefree, xmas_fogstate;
var float xmas_coverset = -1;   // what r_snowcover was last set to; -1 unknown, so a new VM writes it once
string xmas_map;
float xmas_zonesig, xmas_zonecheck;
float xmas_stepkind;       // 1 mounted CS:S snow1..6, 2 christmas/snowstep1..8, 3 winter/snow1..4, -1 none
float xmas_havehat;

entity xp_ent[XMAS_PROPS];
float xp_n;

entity xs_ent[XMAS_PATCHES];
vector xs_org[XMAS_PATCHES];     // corner x y and base z
vector xs_size[XMAS_PATCHES];    // width, depth, snow thickness: the shader reads it as e_glowmod
float xs_setup[XMAS_PATCHES];    // cells traced; XMAS_CELLS = ready, -1 = dropped
float xs_dirty[XMAS_PATCHES], xs_upat[XMAS_PATCHES];
float xs_n, xs_decaycur, xs_decayat, xs_decayf, xs_passat, xs_stamps;
int *xs_tex;               // XMAS_PATCHES * XMAS_CELLS texels: r press, g/b floor (1/16 unit + 2048), a floor present
float *xs_press;
vector xf_last[64];        // per slot: where the last footprint went
float xf_side[64];

entity xh_wear;            // the worn Quake-head hat, added once per wearer
entity xh_loose[XMAS_HATS];
.vector xh_avel;
.float xh_born, xh_rest;
float xh_back[64];         // per slot: the hat is back on after this cltime
float xh_tagmi, xh_head, xh_neck, xh_falls;

entity xa_sleigh;
vector xa_from, xa_to;
float xa_t0, xa_dur, xa_nextbell, xa_nexthoho, xa_have, xa_bells, xa_hohos;

float() Xmas_Rand2 = { return random() * 2 - 1; };

void() Xmas_Init =
{
	registercvar("r_xmas_floor", "1", CVAR_ARCHIVE);      // engine floor snow strength, 0..1
	registercvar("r_xmas_snowpatch", "1", CVAR_ARCHIVE);  // deep snow on start floors
	registercvar("r_xmas_sounds", "0.6", CVAR_ARCHIVE);   // bells and ho ho ho, 0..1
	registercvar("r_xmas_fog", "1", CVAR_ARCHIVE);        // 0..2, on maps without fog of their own
	registercvar("r_xmas_grade", "1", CVAR_ARCHIVE);      // 0..1, on maps without a grade of their own
	registercvar("r_xmas_hatfall", "1", CVAR_ARCHIVE);    // crashes knock the Santa hat off
	registercvar("r_xmas_hattest", "0");
	registercommand("xmas_info");
	registercommand("xmas_hatdrop");
	// The engine registers r_snowcover when its world shaders can draw it; an older engine cannot. Only the
	// engine's own counts: a cvar_set on one that lacks it creates a QC cvar (pr_autocreatecvars).
	xmas_coverok = ((cvar_type("r_snowcover") & 8) != 0);      // CVAR_TYPEFLAG_ENGINE
};

// OpenGL only: the engine's Vulkan world programs have no snow (ENGINE_PATCHES P2287), so no snow steps there either.
float() Xmas_SnowCover = { return (xmas_on && xmas_coverok && Milk_Supported() && cvar("r_xmas_floor") > 0); };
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

void(vector p, float kind, vector look, float sc) Xmas_PropAdd =
{
	local entity e;
	local string model;
	if (xp_n >= XMAS_PROPS) return;
	model = Winter_Model(kind);
	if (!Snow_Exists(model)) return;
	e = spawn();
	e.classname = "xmas_prop";
	precache_model(model);
	setmodel(e, model);
	setorigin(e, p + '0 0 0.25');
	e.angles = [0, vectoyaw(look - p) + Xmas_Rand2() * 15, 0];
	e.scale = sc;
	e.colormod = '1 1 1';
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
		xs_dirty[i] = FALSE;
	}
	xs_n = 0;
};

void(float i) Xmas_PatchUpload =
{
	r_uploadimage(sprintf("ftesurf_snowpatch_img%g", i), XMAS_PNI, XMAS_PNI, &xs_tex[(int)(i * XMAS_CELLS)]);
	xs_dirty[i] = FALSE;
	xs_upat[i] = cltime;
};

void(vector mn, vector mx, float floorz) Xmas_PatchAdd =
{
	local float i, k, w, d;
	local vector c;
	if (xs_n >= XMAS_PATCHES) return;
	if (!xs_tex)
	{
		xs_tex = memalloc(XMAS_PATCHES * XMAS_CELLS * 4);
		xs_press = memalloc(XMAS_PATCHES * XMAS_CELLS * 4);
	}
	// 8 units inside the zone, so its outline on the floor stays in sight.
	c = (mn + mx) * 0.5;
	w = min(mx_x - mn_x - 16, XMAS_PSIZE);
	d = min(mx_y - mn_y - 16, XMAS_PSIZE);
	if (w < 96 || d < 96) return;
	i = xs_n;
	xs_n = xs_n + 1;
	xs_org[i] = [c_x - w * 0.5, c_y - d * 0.5, floorz];
	xs_size[i] = [w, d, 6];
	xs_setup[i] = 0;
	for (k = 0; k < XMAS_CELLS; k = k + 1)
	{
		xs_tex[(int)(i * XMAS_CELLS + k)] = 0i;
		xs_press[(int)(i * XMAS_CELLS + k)] = 0;
	}
	Xmas_PatchUpload(i);
	shaderforname(sprintf("ftesurf_snowpatch/%g", i), sprintf("{\npolygonoffset\ncull disable\n{\nprogram ftesurf_snowpatch\nclampmap ftesurf_snowpatch_img%g\n}\n}\n", i));
};

void() Xmas_PatchBuild =
{
	local float z, tracks;
	Xmas_PatchClear();
	if (!Snow_Exists("models/gibs/winterweather/snowpatch.iqm") || !Snow_Exists("glsl/ftesurf_snowpatch.glsl")) return;
	if (!Milk_Supported()) return;        // OpenGL only: Vulkan has no ftesurf_snowpatch program
	// Main start first, then the stage starts in order, then bonus starts.
	for (tracks = 0; tracks < 3; tracks = tracks + 1)
	for (z = 0; z < zone_count && xs_n < XMAS_PATCHES; z = z + 1)
	{
		if (tracks == 0 && !(zone_type[z] == ZONE_START && zone_track[z] == 0)) continue;
		if (tracks == 1 && !(zone_type[z] == ZONE_STAGE && zone_track[z] == 0)) continue;
		if (tracks == 2 && !(zone_type[z] == ZONE_START && zone_track[z] > 0)) continue;
		Xmas_PatchAdd(zone_zmins[z], zone_zmaxs[z], zone_bottom[z]);
	}
};

// Floor traces for patches not ready yet, a bounded number a frame.
void() Xmas_PatchSetup =
{
	local float i, k, budget, ci, cj, off, present, n;
	local vector o, sz, p;
	local int enc;
	budget = 192;
	for (i = 0; i < xs_n && budget > 0; i = i + 1)
	{
		if (xs_setup[i] < 0 || xs_setup[i] >= XMAS_CELLS) continue;
		o = xs_org[i]; sz = xs_size[i];
		while (xs_setup[i] < XMAS_CELLS && budget > 0)
		{
			k = xs_setup[i];
			cj = floor(k / XMAS_PN); ci = k - cj * XMAS_PN;
			p = [o_x + ci * sz_x / (XMAS_PN - 1), o_y + cj * sz_y / (XMAS_PN - 1), o_z + 40];
			traceline(p, p - '0 0 96', MOVE_NOMONSTERS, world);
			present = (!trace_startsolid && trace_fraction < 1 && trace_plane_normal_z >= 0.7);
			// A hole sits a little under the floor so its slope into the snow hides in the brush.
			off = present ? (trace_endpos_z - o_z) : -4;
			enc = (int)bound(0, rint((off + 2048) * 16), 65535);
			xs_tex[(int)(i * XMAS_CELLS + k)] = ((enc >> 8i) << 8i) | ((enc & 255i) << 16i) | (present ? (255i << 24i) : 0i);
			xs_setup[i] = k + 1;
			budget = budget - 1;
		}
		if (xs_setup[i] >= XMAS_CELLS)
		{
			n = 0;
			for (k = 0; k < XMAS_CELLS; k = k + 1)
				if (xs_tex[(int)(i * XMAS_CELLS + k)] & (255i << 24i)) n = n + 1;
			if (n < XMAS_CELLS * 0.2) { xs_setup[i] = -1; continue; }
			Xmas_PatchUpload(i);
			xs_ent[i] = spawn();
			xs_ent[i].classname = "xmas_snow";
			precache_model("models/gibs/winterweather/snowpatch.iqm");
			setmodel(xs_ent[i], "models/gibs/winterweather/snowpatch.iqm");
			setorigin(xs_ent[i], xs_org[i]);
			xs_ent[i].glowmod = xs_size[i];
			xs_ent[i].forceshader = shaderforname(sprintf("ftesurf_snowpatch/%g", i));
			xs_ent[i].effects = EF_NOSHADOW;
		}
	}
};

// Press the snow round p (feet or a ragdoll bone) to `depth` (0..1) within rad units, where it touches.
void(vector p, float rad, float depth) Xmas_Stamp =
{
	local float s, i, j, i0, i1, j0, j1, cw, ch, k, d, v, fz;
	local vector o, sz;
	local int t, base;
	for (s = 0; s < xs_n; s = s + 1)
	{
		if (!xs_ent[s]) continue;
		o = xs_org[s]; sz = xs_size[s];
		if (p_x < o_x - rad || p_y < o_y - rad || p_x > o_x + sz_x + rad || p_y > o_y + sz_y + rad) continue;
		if (p_z < o_z - 48 || p_z > o_z + 64) continue;
		cw = sz_x / (XMAS_PN - 1); ch = sz_y / (XMAS_PN - 1);
		i0 = max(0, floor((p_x - rad - o_x) / cw)); i1 = min(XMAS_PN - 1, ceil((p_x + rad - o_x) / cw));
		j0 = max(0, floor((p_y - rad - o_y) / ch)); j1 = min(XMAS_PN - 1, ceil((p_y + rad - o_y) / ch));
		base = (int)(s * XMAS_CELLS);
		for (j = j0; j <= j1; j = j + 1)
		for (i = i0; i <= i1; i = i + 1)
		{
			d = vlen([o_x + i * cw - p_x, o_y + j * ch - p_y, 0]);
			if (d >= rad) continue;
			k = j * XMAS_PN + i;
			t = xs_tex[base + (int)k];
			if (!(t & (255i << 24i))) continue;
			fz = o_z + (float)(((t >> 8i) & 255i) * 256i + ((t >> 16i) & 255i)) / 16 - 2048;
			if (p_z - fz > sz_z + 6) continue;          // above the snow
			v = depth * (1 - (d / rad) * (d / rad));
			if (v <= xs_press[(int)(s * XMAS_CELLS + k)]) continue;
			xs_press[(int)(s * XMAS_CELLS + k)] = v;
			xs_tex[base + (int)k] = (t & ~255i) | (int)rint(v * 255);
			xs_dirty[s] = TRUE;
		}
		xs_stamps = xs_stamps + 1;
	}
};

// Footprints: one every 34 units a body moves on the snow, left and right of its path.
void(float slot, vector feet) Xmas_FootStamp =
{
	local vector d;
	if (slot < 0 || slot >= 64) return;
	d = feet - xf_last[slot];
	d_z = 0;
	if (vlen(d) < 34) return;
	if (vlen(d) > 200) { xf_last[slot] = feet; return; }  // a teleport or the first sample
	d = normalize(d);
	xf_side[slot] = !xf_side[slot];
	Xmas_Stamp(feet + [-d_y, d_x, 0] * (xf_side[slot] ? 5 : -5), 6.5, 0.9);
	xf_last[slot] = feet;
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
			Xmas_Stamp(QP_Tag(e, xd_tags[b]), (b < 2 ? 11 : 7) * max(e.scale, 1), 1);
};

void() Xmas_PatchFrame =
{
	local float i, s, n, f, lift;
	local entity b;
	if (!xs_n || cvar("r_xmas_snowpatch") <= 0) return;
	Xmas_PatchSetup();
	lift = FS_MovementProfileGoldSrc(serverkey("*movementprofile")) ? 36 : 0; // centre-origin hulls
	if (!getstatf(STAT_FS_SPEC))
		Xmas_FootStamp(player_localnum, pmove_org - [0, 0, lift]);
	for (b = pb_list; b; b = b.pb_nextbody)
		if (b.pb_n && b.pb_slot != player_localnum + 1)
			Xmas_FootStamp(b.pb_slot - 1, b.pb_rorg - [0, 0, lift]);
	Xmas_DollStamp(qp_doll);
	for (i = 0; i < QP_REMOTE_MAX; i = i + 1)
		if (qp_remote[i]) Xmas_DollStamp(qp_remote[i]);
	for (i = 0; i < QP_PILE_MAX; i = i + 1)
		if (qp_pile[i]) Xmas_DollStamp(qp_pile[i]);
	// Snow settles back with a 30 s half-life: 512 cells a frame; each pass decays every cell once, by the
	// time the previous pass took (fixed when a pass starts).
	if (cltime >= xs_decayat)
	{
		if (!xs_decaycur)
		{
			xs_decayf = pow(0.5, bound(0, cltime - xs_passat, 10) / 30);
			xs_passat = cltime;
		}
		f = xs_decayf;
		n = 0;
		while (n < 512)
		{
			s = floor(xs_decaycur / XMAS_CELLS);
			if (s >= xs_n) { xs_decaycur = 0; xs_decayat = cltime + 0.25; break; }
			if (xs_ent[s] && xs_press[(int)xs_decaycur] > 0.004)
			{
				xs_press[(int)xs_decaycur] = xs_press[(int)xs_decaycur] * f;
				xs_tex[(int)xs_decaycur] = (xs_tex[(int)xs_decaycur] & ~255i) | (int)rint(xs_press[(int)xs_decaycur] * 255);
				xs_dirty[s] = TRUE;
			}
			xs_decaycur = xs_decaycur + 1;
			n = n + 1;
		}
	}
	for (i = 0; i < xs_n; i = i + 1)
	{
		if (!xs_ent[i]) continue;
		if (xs_dirty[i] && cltime - xs_upat[i] >= 1 / 30) Xmas_PatchUpload(i);
		addentity(xs_ent[i]);
	}
};

// ---- the Santa hat on Quake heads, and knocked off ----

// Head and neck bones give the head's up; the hat's +x (its bent tip) follows the body's facing.
void(entity e) Xmas_HatQuake =
{
	local vector h, n, up, fwd, a;
	if (!xmas_havehat || !e || !e.modelindex) return;
	if (e.modelindex != xh_tagmi)
	{
		xh_tagmi = e.modelindex;
		xh_head = gettagindex(e, "Head");
		xh_neck = gettagindex(e, "Neck");
	}
	if (xh_head <= 0 || xh_neck <= 0) return;
	h = QP_Tag(e, xh_head);
	n = QP_Tag(e, xh_neck);
	up = (vlen(h - n) > 0.5) ? normalize(h - n) : '0 0 1';
	// The bent tip (the model's +x) hangs toward the back of the head, pompom showing behind.
	makevectors([0, e.angles_y, 0]);
	fwd = -normalize(v_forward - up * (v_forward * up));
	xh_wear.origin = h + up * (5 * e.scale) + fwd * (1 * e.scale);
	a = vectoangles(fwd, up);
	xh_wear.angles = [-a_x, a_y, a_z];        // models take pitch negated (r_meshpitch -1)
	xh_wear.scale = 0.62 * e.scale;
	xh_wear.alpha = (e.alpha > 0) ? e.alpha : 1;
	xh_wear.renderflags = e.renderflags & ~QP_SWAPCOLORS;
	addentity(xh_wear);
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

void(float slot, vector org, vector vel, vector normal) Xmas_HatCrash =
{
	local float i, oldest;
	local entity h;
	local vector at, v;
	if (!xmas_havehat || cvar("r_xmas_hatfall") <= 0 || !Xmas_HatOn(slot)) return;
	at = Xmas_HeadPos(slot);
	if (at == '0 0 0') at = org + '0 0 58';
	oldest = 0;
	for (i = 0; i < XMAS_HATS; i = i + 1)
	{
		if (!xh_loose[i]) { oldest = i; break; }
		if (xh_loose[i].xh_born < xh_loose[oldest].xh_born) oldest = i;
	}
	if (xh_loose[oldest]) remove(xh_loose[oldest]);
	h = spawn();
	h.classname = "xmas_hat";
	setmodel(h, "models/christmas/santa.iqm");
	h.origin = at;
	// Off the wall and up: what is left of the speed bounced back, plus a pop.
	v = vel - normal * (vel * normal) * 1.4;
	h.velocity = v * 0.3 + normal * 140 + [Xmas_Rand2() * 60, Xmas_Rand2() * 60, 280];
	h.xh_avel = [Xmas_Rand2() * 540, Xmas_Rand2() * 360, Xmas_Rand2() * 720];
	h.angles = [0, vectoyaw(vel), 0];
	h.xh_born = cltime;
	h.scale = qp_mi ? 0.62 * QP_StandingScale() : 1;      // as it was worn (Xmas_HatQuake)
	h.effects = EF_NOSHADOW;
	h.colormod = '1 1 1';
	xh_loose[oldest] = h;
	xh_back[slot] = cltime + 6;
	xh_falls = xh_falls + 1;
};

// Stock bodies get no crash event (cl_quakecrash.qc is Quake only): a wearer whose speed falls by more
// than 60% inside a frame or two, against a wall it was heading into, loses the hat.
.float xh_spd, xh_spdt;
.vector xh_vel;
void(entity b) Xmas_BodyCrash =
{
	local float s;
	local vector dir, mid;
	if (!Xmas_HatOn(b.pb_slot - 1) || cvar("r_xmas_hatfall") <= 0) { b.xh_spd = 0; return; }
	s = vlen([b.pb_rvel_x, b.pb_rvel_y, 0]);
	if (b.xh_spd > 700 && s < b.xh_spd * 0.4 && cltime - b.xh_spdt < 0.2)
	{
		dir = normalize([b.xh_vel_x, b.xh_vel_y, 0]);
		mid = b.origin + '0 0 18';
		tracebox(mid, '-16 -16 0', '16 16 36', mid + dir * 24, MOVE_NOMONSTERS, world);
		if (trace_fraction < 1 && fabs(trace_plane_normal_z) < 0.7)
			Xmas_HatCrash(b.pb_slot - 1, b.origin, b.xh_vel, trace_plane_normal);
	}
	b.xh_spd = s;
	b.xh_vel = b.pb_rvel;
	b.xh_spdt = cltime;
};

void() Xmas_HatsFrame =
{
	local float i, dt, age, vn;
	local entity h;
	local vector p, v, n;
	dt = bound(0, frametime, 0.05);
	for (i = 0; i < XMAS_HATS; i = i + 1)
	{
		h = xh_loose[i];
		if (!h) continue;
		age = cltime - h.xh_born;
		if (age > 12 || age < 0) { remove(h); xh_loose[i] = world; continue; }
		if (!h.xh_rest)
		{
			h.velocity_z = h.velocity_z - 800 * dt;
			p = h.origin + h.velocity * dt;
			tracebox(h.origin, '-4 -4 0', '4 4 6', p, MOVE_NOMONSTERS, world);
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
					h.angles = [0, h.angles_y, 78];     // on its side
				}
			}
			else if (!trace_startsolid)
				h.origin = p;
			else
				h.xh_rest = TRUE;
			if (!h.xh_rest) h.angles = h.angles + h.xh_avel * dt;
		}
		h.alpha = bound(0.01, (12 - age) / 2, 1);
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

void() Xmas_Load =
{
	local string cur;
	if (strcmp(xmas_map, "")) strunzone(xmas_map);
	xmas_map = strzone(serverkey("map"));
	Xmas_PropsClear();
	Xmas_PatchClear();
	xmas_zonesig = -1;
	xmas_zonecheck = 0;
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
	for (i = 0; i < xs_n; i = i + 1)
	{
		if (xs_setup[i] < 0) continue;
		Xmas_PatchUpload(i);
		shaderforname(sprintf("ftesurf_snowpatch/%g", i), sprintf("{\npolygonoffset\ncull disable\n{\nprogram ftesurf_snowpatch\nclampmap ftesurf_snowpatch_img%g\n}\n}\n", i));
		if (xs_ent[i]) xs_ent[i].forceshader = shaderforname(sprintf("ftesurf_snowpatch/%g", i));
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
	local float want, sig, i;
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
	if (!xmas_on) return;
	// Zones can arrive after the map (downloads, a server table); rebuild when the table changes.
	if (cltime >= xmas_zonecheck)
	{
		xmas_zonecheck = cltime + 1;
		sig = zone_count;
		if (zone_count > 0)
		{
			zmn = zone_zmins[0]; zmx = zone_zmaxs[0];
			sig = sig * 7919 + zmn_x + zmx_y * 3 + zone_bottom[0] * 7;
		}
		if (sig != xmas_zonesig)
		{
			xmas_zonesig = sig;
			Xmas_PropsBuild();
			Xmas_PatchBuild();
		}
	}
	if (cvar("r_winter_props") > 0)
	{
		eye = getproperty(VF_ORIGIN);
		for (i = 0; i < xp_n; i = i + 1)
			if (vlen(xp_ent[i].origin - eye) < 3500) addentity(xp_ent[i]);
	}
	Xmas_PatchFrame();
};

float(string cmd) Xmas_ConsoleCommand =
{
	local vector fwd;
	if (!strcmp(argv(0), "xmas_hatdrop"))
	{	// tests: your own hat as if you had hit a wall in front of you at 900 u/s
		makevectors([0, getproperty(VF_ANGLES_Y), 0]);
		fwd = v_forward;
		Xmas_HatCrash(player_localnum, pmove_org, fwd * 900, -fwd);
		return TRUE;
	}
	if (strcmp(argv(0), "xmas_info")) return FALSE;   // tokenized by CSQC_ConsoleCommand
	print(sprintf("xmas: on %g (r_christmas %s, season %g), floor snow %g (engine %g), steps kind %g\n",
	              xmas_on, cvar_string("r_christmas"), xmas_season, xmas_coverset, xmas_coverok, xmas_stepkind));
	print(sprintf("xmas: props %g, snow patches %g (stamps %g), loose hats %g falls, grade %g (%s), fog %g\n",
	              xp_n, xs_n, xs_stamps, xh_falls, xmas_gradefree, cvar_string("r_colourcorrection"), xmas_fogstate));
	print(sprintf("xmas: sounds %g (bells %g, ho ho ho %g)\n", xa_have, xa_bells, xa_hohos));
	local float i, k, n;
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
