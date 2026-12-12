// P1302: static CC0 holiday props and bounded GPU mist, on explicit per-map manifests.
// Mist is an impostor, not volumetric simulation. No per-frame particles, traces,
// light queries, readbacks, depth captures or allocations. See tools/winter-assets.md.
#define WI_PROPS 16
#define WI_MIST 16
#define WI_VISIBLE_MIST 4
#define WI_AREA_BUDGET 0.12
entity wi_props[WI_PROPS], wi_mist[WI_MIST];
float wi_nprop, wi_nmist, wi_drawprop, wi_drawmist, wi_area;
string wi_map;
float wi_colin, wi_snowsteps;
entity wi_grass, wi_caps;
.float wi_radius;
// P2293: PVS chunks of the Colin surfaces (tools/winter_chunks.py, gfx/winter/<map>-chunks.txt): group g's chunk c is
// entry g * WI_CHUNKS + c; ftesurf_snowcover_v4.glsl drops a chunk whose texel in ftesurf_winter_vis_<group> is 0.
// The chunk rides in the -lit2 mesh's texcoord u (whole part): the engine passes vertex alpha as 1.
#define WI_CHUNKS 256
float wi_cn[2];                    // chunks per group: 0 caps, 1 grass (0 = no chunk file: the whole mesh, as before)
vector wi_cmin[512], wi_cmax[512];
float wi_cvis[512];
int *wi_vistex;                    // 2 * WI_CHUNKS texels
float wi_cl, wi_ccur, wi_cdirty, wi_ctests;
vector wi_ceye;
entity wi_probe;

// P2287: r_christmas 0 off, 1 on, 2 auto (the default): on from 1 Dec to 8 Jan by the local date.
float xmas_season;
void() Xmas_Date =
{
	local string d;
	local float m, day;
	d = cvar_string("r_christmas_date");    // "MMDD" pretends that date (tests)
	if (strlen(d) != 4) d = strftime(TRUE, "%m%d");
	m = stof(substring(d, 0, 2));
	day = stof(substring(d, 2, 2));
	xmas_season = ((m == 12) || (m == 1 && day <= 8));
};

float() Xmas_On =
{
	local float v;
	v = cvar("r_christmas");
	if (v == 2) return xmas_season;
	return (v != 0);
};

// Later in cl_xmas.qc; called from files compiled before it.
string(vector feet, float step) Xmas_SnowStep;
string(vector feet, float step) Xmas_QuakeStep;
float() Xmas_SnowCover;
float(float slot) Xmas_HatOn;
void(entity e) Xmas_HatQuake;
void(float slot, vector org, vector vel, vector normal) Xmas_HatCrash;
void(entity b) Xmas_BodyCrash;

float() Winter_ThemeActive =
{
	return (Xmas_On() && wi_colin && cvar("r_colin_winter") != 0);
};

// floornz: the ground normal's z under the step. Colin's authored grass keeps its P1317 rule;
// with Christmas on, every walkable floor the snow cover reaches crunches (cl_xmas.qc).
string(string texture, float step, float floornz, vector feet) Winter_Footstep =
{
	local float pick;
	if (!Xmas_On()) return "";
	if (Winter_ThemeActive() && wi_snowsteps > 0 && strstrofs(strtolower(texture), "grass", 0) >= 0)
	{
		if (wi_snowsteps == 6)
		{
			pick = 1 + 2 * floor(random() * 3) + (step & 1);
			return sprintf("player/footsteps/snow%g.wav", pick); // mounted CS:S
		}
		return sprintf("player/footsteps/snow/snow_%02.0f.wav", 1 + floor(random() * 12)); // Momentum fallback
	}
	if (floornz < 0.7 || !Xmas_SnowCover()) return "";
	return Xmas_SnowStep(feet, step);
};

vector() Weather_SnowTint;
.vector wi_source;

string(float kind) Winter_Model =
{
	if (kind == 1) return "models/christmas/snowman.iqm";
	if (kind == 2) return "models/christmas/snowman-hat.iqm";
	if (kind == 3) return "models/christmas/tree-decorated-snow.iqm";
	if (kind == 4) return "models/christmas/tree-snow-a.iqm";
	if (kind == 5) return "models/christmas/present-a-cube.iqm";
	if (kind == 6) return "models/christmas/present-b-rectangle.iqm";
	return "";
};

void() Winter_Init =
{
	registercvar("r_christmas", "2", CVAR_ARCHIVE); // master gate; per-effect settings remain intact
	registercvar("r_christmas_rev", "0", CVAR_ARCHIVE);
	registercvar("r_christmas_date", "");
	// Every archived cvar is saved, default or not (Cvar_WriteVariables), so nearly every config holds the
	// old default "0": move that to auto once. A later explicit 0 sticks.
	if (cvar("r_christmas_rev") < 2287)
	{
		if (!strcmp(cvar_string("r_christmas"), "0")) cvar_set("r_christmas", "2");
		cvar_set("r_christmas_rev", "2287");
	}
	// P2293: 0.1.91 saved its archived snow defaults; move the ones that changed, where still at the old default.
	if (cvar("r_christmas_rev") < 2293)
	{
		if (!strcmp(cvar_string("r_snow_px"), "1.7")) cvar_set("r_snow_px", "1.25");
		if (!strcmp(cvar_string("r_snow_layers"), "2")) cvar_set("r_snow_layers", "1");
		if (!strcmp(cvar_string("r_snow_sparkle"), "1")) cvar_set("r_snow_sparkle", "0.7");
		cvar_set("r_christmas_rev", "2293");
	}
	Xmas_Date();
	registercvar("r_winter_props", "1", CVAR_ARCHIVE);
	registercvar("r_colin_winter", "1", CVAR_ARCHIVE); // authored single-map theme; no global cvar writes
	registercvar("r_mist", "0", CVAR_ARCHIVE); // opt-in until the moving-view budget is qualified
	registercommand("winter_info");
};

void() Winter_Clear =
{
	local float i;
	for (i = 0; i < WI_PROPS; i = i + 1)
	{
		if (wi_props[i])
		if (!strcmp(wi_props[i].classname, "winter_prop")) remove(wi_props[i]);
		wi_props[i] = world;
	}
	for (i = 0; i < WI_MIST; i = i + 1)
	{
		if (wi_mist[i])
		if (!strcmp(wi_mist[i].classname, "winter_mist")) remove(wi_mist[i]);
		wi_mist[i] = world;
	}
	if (wi_grass)
		if (!strcmp(wi_grass.classname, "winter_surface")) remove(wi_grass);
	if (wi_caps)
		if (!strcmp(wi_caps.classname, "winter_surface")) remove(wi_caps);
	wi_grass = wi_caps = world; wi_colin = wi_snowsteps = 0;
	wi_cn[0] = wi_cn[1] = 0; wi_cl = -3; wi_ccur = 0;
	wi_nprop = wi_nmist = wi_drawprop = wi_drawmist = wi_area = 0;
};

float(vector v) Winter_Finite =
{
	return (fabs(v_x) <= 262144 && fabs(v_y) <= 262144 && fabs(v_z) <= 262144);
};

void(float g) Winter_VisUpload =
{
	r_uploadimage(g ? "ftesurf_winter_vis_grass" : "ftesurf_winter_vis_caps", WI_CHUNKS, 1, &wi_vistex[(int)(g * WI_CHUNKS)]);
};

// P2293: gfx/winter/<map>-chunks.txt, before the surfaces load. Any fault leaves both groups whole.
void() Winter_LoadChunks =
{
	local filestream f;
	local string line;
	local float n, g, want, c, i, ok;
	wi_cn[0] = wi_cn[1] = 0;
	if (!Snow_Exists("glsl/ftesurf_snowcover_v4.glsl") || !checkbuiltin(checkpvs) || !checkbuiltin(pvscluster)) return;
	f = fopen(sprintf("gfx/winter/%s-chunks.txt", wi_map), FILE_READ);
	if (f < 0) return;
	line = fgets(f);
	ok = (tokenize(line) == 3 && !strcmp(argv(0), "chunks") && !strcmp(argv(1), "1") && !strcmp(argv(2), wi_map));
	g = -1; want = 0; c = 0;
	for (i = 0; ok && i < 2 * WI_CHUNKS + 8; i = i + 1)
	{
		line = fgets(f);
		if (!line) break;
		n = tokenize(line);
		if (n == 4 && !strcmp(argv(0), "group"))
		{
			if (g >= 0 && c != want) ok = FALSE;
			g = !strcmp(argv(1), "caps") ? 0 : (!strcmp(argv(1), "grass") ? 1 : -1);
			want = stof(argv(3)); c = 0;
			if (g < 0 || !(want >= 1 && want <= WI_CHUNKS)) ok = FALSE;
			else if (strcmp(argv(2), sprintf("models/gibs/winterweather/%s-%s-lit2.iqm", wi_map, argv(1))) || !Snow_Exists(argv(2))) ok = FALSE;
			else wi_cn[g] = want;
		}
		else if (n == 8 && !strcmp(argv(0), "c") && g >= 0 && stof(argv(1)) == c && c < want)
		{
			wi_cmin[g * WI_CHUNKS + c] = [stof(argv(2)), stof(argv(3)), stof(argv(4))];
			wi_cmax[g * WI_CHUNKS + c] = [stof(argv(5)), stof(argv(6)), stof(argv(7))];
			if (!Winter_Finite(wi_cmin[g * WI_CHUNKS + c]) || !Winter_Finite(wi_cmax[g * WI_CHUNKS + c])) ok = FALSE;
			c = c + 1;
		}
		else ok = FALSE;
	}
	if (g >= 0 && c != want) ok = FALSE;
	fclose(f);
	if (!ok) { wi_cn[0] = wi_cn[1] = 0; return; }
	if (!wi_vistex) wi_vistex = memalloc(2 * WI_CHUNKS * 4);
	for (i = 0; i < 2 * WI_CHUNKS; i = i + 1) { wi_vistex[i] = -1i; wi_cvis[i] = 1; }
	// The images before the shaders naming them (cl_snow.qc Snow_Lost).
	Winter_VisUpload(0);
	Winter_VisUpload(1);
};

// P2293: when the eye changes cluster, ask the PVS about every chunk's box, a few a frame; upload when done.
void() Winter_ChunkFrame =
{
	local vector eye, mn, mx;
	local float cl, total, g, c, k, vis;
	if (!wi_cn[0] && !wi_cn[1]) return;
	eye = getproperty(VF_ORIGIN);
	cl = pvscluster(eye);
	if (cl != wi_cl)
	{
		wi_cl = cl; wi_ceye = eye; wi_ccur = 0;
		if (cl < 0)     // no cluster (in the void, an unvised map): everything, as before
		{
			for (k = 0; k < 2 * WI_CHUNKS; k = k + 1) { wi_cvis[k] = 1; wi_vistex[k] = -1i; }
			wi_ccur = 1000000; wi_cdirty = TRUE;
		}
	}
	total = wi_cn[0] + wi_cn[1];
	if (!wi_probe) { wi_probe = spawn(); wi_probe.classname = "winter_probe"; }
	for (wi_ctests = 0; wi_ccur < total && wi_ctests < 48; wi_ctests = wi_ctests + 1)
	{
		g = (wi_ccur >= wi_cn[0]);
		c = g ? wi_ccur - wi_cn[0] : wi_ccur;
		k = g * WI_CHUNKS + c;
		mn = wi_cmin[k]; mx = wi_cmax[k];
		setorigin(wi_probe, (mn + mx) * 0.5);
		setsize(wi_probe, (mn - mx) * 0.5, (mx - mn) * 0.5);
		vis = checkpvs(wi_ceye, wi_probe) ? 1 : 0;
		if (vis != wi_cvis[k]) { wi_cvis[k] = vis; wi_vistex[k] = vis ? -1i : (255i << 24i); wi_cdirty = TRUE; }
		wi_ccur = wi_ccur + 1;
	}
	if (wi_cdirty && wi_ccur >= total)
	{
		wi_cdirty = FALSE;
		if (wi_cn[0]) Winter_VisUpload(0);
		if (wi_cn[1]) Winter_VisUpload(1);
	}
};

entity(string group, string path, float zbase, float zrange) Winter_Surface =
{
	local entity e;
	local string grassflag, definition, albedo, program, vismap;
	local float g;
	if (strcmp(wi_map, "surf_colin_blaster_69000")) return world;
	if (strcmp(group, "grass") && strcmp(group, "caps")) return world;
	if (strcmp(path, sprintf("models/gibs/winterweather/%s-%s-lit.iqm", wi_map, group))) return world;
	if (!(fabs(zbase) <= 262144 && zrange >= 1 && zrange <= 524288)) return world;
	if (!Snow_Exists(path) || !Snow_Exists("glsl/ftesurf_snowcover_v3.glsl")) return world;
	grassflag = !strcmp(group, "grass") ? "#GRASS=1" : "";
	albedo = !strcmp(group, "grass") ? "materials/nature/snowfloor001a.vtf" : "materials/nature/snowfloor003a.vtf";
	// P2293: with chunks, the -lit2 mesh (chunk in its vertex alpha) through v4 and the group's PVS texels.
	g = !strcmp(group, "grass");
	program = "ftesurf_snowcover_v3"; vismap = "";
	if (wi_cn[g])
	{
		path = sprintf("models/gibs/winterweather/%s-%s-lit2.iqm", wi_map, group);
		program = "ftesurf_snowcover_v4";
		vismap = sprintf("map $clamp:$nosrgb:ftesurf_winter_vis_%s\n", group);   // $nearest would make another image
	}
	// clampmap does not advance a program's sampler list; use separate map entries.
	// #usemods enables native colour binding, exactvertex avoids a second relight.
	definition = sprintf("{\ncull none\ndepthpush -2\nsort decal\n{\nprogram %s#usemods#ZBASE=%.3f#ZRANGE=%.3f%s\nrgbgen exactvertex\nalphagen vertex\nmap $clamp:$nosrgb:$nearest:gfx/snowmask/%s.png\nmap %s\n%s}\n}\n", program, zbase, zrange, grassflag, wi_map, albedo, vismap);
	e = spawn(); e.classname = "winter_surface";
	// IQM precache registers its material. Never let its missing-name fallback win
	// the shader cache before the definition: use a distinct runtime name FIRST.
	e.forceshader = shaderforname(strcat(wi_cn[g] ? "ftesurf_colin_snow_v5_" : "ftesurf_colin_snow_v4_", group), definition);
	precache_model(path); setmodel(e, path);
	e.effects = EF_NOSHADOW; e.colormod = '1 1 1'; e.scale = e.alpha = 1; // baked actual map light
	return e;
};

void() Winter_Load =
{
	local filestream f;
	local string line, mname, model, path;
	local float n, kind, radius, i, ok, traces, yaw;
	local vector pos, colour, source;
	local entity e;

	Winter_Clear();
	Xmas_Date();
	mname = serverkey("map");
	if (strcmp(wi_map, "")) strunzone(wi_map);
	wi_map = strzone(mname);
	// Only a basename, not a server-supplied path or a model name from the manifest.
	if (!mname || strlen(mname) > 64) return;
	for (i = 0; i < strlen(mname); i = i + 1)
	{
		n = str2chr(mname, i);
		if (!(n >= 48 && n <= 57) && !(n >= 65 && n <= 90) && !(n >= 97 && n <= 122) && n != 95 && n != 45) return;
	}
	f = fopen(sprintf("gfx/winter/%s.txt", mname), FILE_READ);
	if (f < 0) return;
	line = fgets(f);
	n = tokenize(line);
	ok = FALSE;
	if (n == 3)
	if (!strcmp(argv(0), "winter") && !strcmp(argv(1), "1") && !strcmp(argv(2), mname)) ok = TRUE;
	if (!ok) { fclose(f); return; }
	wi_colin = !strcmp(mname, "surf_colin_blaster_69000");
	// Missing media must not opt older clients into unclipped automatic snow.
	if (wi_colin)
		if (!Snow_Exists(sprintf("gfx/snowmask/%s.png", mname)) || !Snow_Exists(sprintf("gfx/snowmask/%s.txt", mname))) wi_colin = FALSE;
	if (wi_colin)
	{
		for (i = 1; i <= 6; i = i + 1)
		{
			path = sprintf("player/footsteps/snow%g.wav", i);
			if (Snow_Exists(strcat("sound/", path))) wi_snowsteps = wi_snowsteps + 1;
		}
		if (wi_snowsteps == 6)
		{
			for (i = 1; i <= 6; i = i + 1) precache_sound(sprintf("player/footsteps/snow%g.wav", i));
		}
		else
		{
			wi_snowsteps = 0;
			for (i = 1; i <= 12; i = i + 1)
			{
				path = sprintf("player/footsteps/snow/snow_%02.0f.wav", i);
				if (Snow_Exists(strcat("sound/", path))) wi_snowsteps = wi_snowsteps + 1;
			}
			if (wi_snowsteps == 12)
			{
				for (i = 1; i <= 12; i = i + 1) precache_sound(sprintf("player/footsteps/snow/snow_%02.0f.wav", i));
			}
			else wi_snowsteps = 0;
		}
	}
	if (wi_colin) Winter_LoadChunks();
	// Fixed record AND trace caps bound bad local files. Missing assets skip, never error-art.
	traces = 0;
	for (i = 0; i < 128; i = i + 1)
	{
		if (traces >= WI_PROPS + WI_MIST) break;
		line = fgets(f);
		if (!line) break;
		n = tokenize(line);
		if (n < 1) continue;
		if (!strcmp(argv(0), "surface") && n == 5)
		{
			if (!strcmp(argv(1), "grass") && !wi_grass)
				wi_grass = Winter_Surface(argv(1), argv(2), stof(argv(3)), stof(argv(4)));
			if (!strcmp(argv(1), "caps") && !wi_caps)
				wi_caps = Winter_Surface(argv(1), argv(2), stof(argv(3)), stof(argv(4)));
		}
		else if (!strcmp(argv(0), "prop") && n == 7 && wi_nprop < WI_PROPS)
		{
			kind = stof(argv(1));
			model = Winter_Model(kind);
			pos = [stof(argv(2)), stof(argv(3)), stof(argv(4))];
			radius = stof(argv(6));
			yaw = stof(argv(5));
			if (!strcmp(model, "") || !Winter_Finite(pos)) continue;
			if (!(radius >= 0.25 && radius <= 2) || !(yaw >= -360 && yaw <= 360)) continue;
			if (!Snow_Exists(model)) continue;
			// Once at map load. Reject steep surf faces and missing/inside-solid floors.
			traces = traces + 1;
			traceline(pos + '0 0 64', pos - '0 0 320', TRUE, world);
			if (trace_startsolid || trace_fraction == 1 || trace_plane_normal_z < 0.9) continue;
			e = spawn();
			e.classname = "winter_prop";
			e.origin = trace_endpos + '0 0 0.25';
			e.angles = [0, yaw, 0];
			e.scale = radius;
			e.alpha = 1;
			e.colormod = '1 1 1';
			e.effects = EF_NOSHADOW;
			precache_model(model);
			setmodel(e, model);
			wi_props[wi_nprop] = e;
			wi_nprop = wi_nprop + 1;
		}
		else if (!strcmp(argv(0), "mist") && n == 11 && wi_nmist < WI_MIST)
		{
			pos = [stof(argv(1)), stof(argv(2)), stof(argv(3))];
			radius = stof(argv(4));
			colour = [stof(argv(5)), stof(argv(6)), stof(argv(7))];
			source = [stof(argv(8)), stof(argv(9)), stof(argv(10))];
			if (!Winter_Finite(pos) || !Winter_Finite(source) || !Winter_Finite(colour)) continue;
			colour = [bound(0.1, colour_x, 1), bound(0.1, colour_y, 1), bound(0.1, colour_z, 1)];
			if (!(radius >= 24 && radius <= 64)) continue;
			if (!Snow_Exists("models/christmas/mist.iqm")) continue;
			e = spawn();
			e.classname = "winter_mist";
			e.wi_source = source;
			// Once: do not put the wisp's centre through a wall from its authored light.
			traces = traces + 1;
			traceline(source, pos, TRUE, world);
			if (trace_startsolid || trace_fraction < 1) { remove(e); continue; }
			e.origin = pos;
			e.scale = e.wi_radius = radius;
			e.colormod = colour;
			e.alpha = 1;
			e.effects = EF_NOSHADOW;
			precache_model("models/christmas/mist.iqm");
			setmodel(e, "models/christmas/mist.iqm");
			wi_mist[wi_nmist] = e;
			wi_nmist = wi_nmist + 1;
		}
	}
	fclose(f);
	// Load/compile the tiny material at map setup, not on the first mid-run toggle.
	if (wi_nmist > 0) shaderforname("ftesurf_mist");
	print(sprintf("winter: %s, %g props, %g mist fields, %g setup traces (4 visible, area budget 0.12)\n", wi_map, wi_nprop, wi_nmist, traces));
};

// After addentities / final VF_ORIGIN, before renderscene. Native depth testing
// and frustum culling still apply; these conservative CPU caps are additional.
void() Winter_Frame =
{
	local vector eye, d, forward;
	local float i, dist, score, share;
	local entity e;
	if (strcmp(wi_map, serverkey("map"))) Winter_Load();
	wi_drawprop = wi_drawmist = wi_area = 0;
	if (!Xmas_On()) return;
	if (Winter_ThemeActive())
	{
		Winter_ChunkFrame();
		if (wi_grass) { wi_grass.colormod = Weather_SnowTint(); addentity(wi_grass); }
		if (wi_caps) { wi_caps.colormod = Weather_SnowTint(); addentity(wi_caps); }
	}
	if (!wi_nprop && !wi_nmist) return;
	eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	forward = v_forward;
	if (cvar("r_winter_props") > 0 || Winter_ThemeActive())
	for (i = 0; i < wi_nprop; i = i + 1)
	{
		e = wi_props[i];
		d = e.origin - eye;
		if (vlen(d) > 2600 || d * forward < -192) continue;
		addentity(e);
		wi_drawprop = wi_drawprop + 1;
	}
	if (cvar("r_mist") <= 0)
		if (!Winter_ThemeActive()) return;
	for (i = 0; i < wi_nmist; i = i + 1)
	{
		if (wi_drawmist >= WI_VISIBLE_MIST) break;
		e = wi_mist[i];
		d = e.origin - eye;
		dist = vlen(d);
		if (dist > 1100 || d * forward < -e.wi_radius) continue;
		// Allocate a continuous projected-size share instead of dropping an
		// entire field at192/277 units. Each of4 fields retains its own share;
		// approaching one cannot abruptly evict the next light's mist.
		score = 4 * (e.wi_radius / max(32, dist)) * (e.wi_radius / max(32, dist));
		share = min(score, WI_AREA_BUDGET / WI_VISIBLE_MIST);
		e.scale = e.wi_radius * sqrt(share / max(0.000001, score));
		e.alpha = 1;
		wi_area = wi_area + share;
		addentity(e);
		wi_drawmist = wi_drawmist + 1;
	}
};

// P2293, via Snow_Lost/Xmas_Lost on CSQC_RendererRestarted: images and shaders are gone; load the map's set again.
void() Winter_Lost =
{
	if (strcmp(wi_map, "")) strunzone(wi_map);
	wi_map = "";
};

float(string command) Winter_ConsoleCommand =
{
	if (strcmp(argv(0), "winter_info")) return FALSE;   // P2287: the whole line never matched
	print(sprintf("winter: %s loaded props %g mist %g; submitted props %g mist %g area %.4f\n", wi_map, wi_nprop, wi_nmist, wi_drawprop, wi_drawmist, wi_area));
	print(sprintf("winter: Colin theme %g grass %g caps %g mounted snow footsteps %g (6 CSS / 12 Momentum); r_colin_winter 0 disables automatic extras\n", Winter_ThemeActive(), wi_grass != world, wi_caps != world, wi_snowsteps));
	if (wi_cn[0] || wi_cn[1])
	{
		local float k, nv;
		nv = 0;
		for (k = 0; k < 2 * WI_CHUNKS; k = k + 1) if (wi_cvis[k]) nv = nv + 1;
		print(sprintf("winter: PVS chunks caps %g grass %g, %g of them in view (cluster %g)\n", wi_cn[0], wi_cn[1], nv - (2 * WI_CHUNKS - wi_cn[0] - wi_cn[1]), wi_cl));
	}
	return TRUE;
};
