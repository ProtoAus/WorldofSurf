// P2416. One cosmetic surface response for the two view paths. Reuse the
// footstep material cache and the renderer's Source-sized VMT projection.
// Nothing here sends or decides a hit. Local material families select
// fixed effect paths, never an arbitrary string from a trace.
#define CF_STONE 0
#define CF_METAL 1
#define CF_WOOD 2
#define CF_GLASS 3
#define CF_DIRT 4
#define CF_DUST 5
#define CF_MAX 64
#define CF_MARKS 32
float cf_mark[CF_MARKS], cf_cursor, cf_next, cf_until;
float cf_birth[CF_MAX], cf_span[CF_MAX], cf_type[CF_MAX], cf_seed[CF_MAX];
vector cf_org[CF_MAX], cf_vel[CF_MAX], cf_tint[CF_MAX];
#define CF_CUT 8 // after two shot variants per hard surface
#define CF_VARIANTS 9
float cf_shader[6], cf_markok[CF_VARIANTS], cf_mount;

void() CF_Lost =
{
	local float i;
	for (i = 0; i < 6; i += 1) cf_shader[i] = 0;
};

void() CF_Forget =
{
	local float i;
	// The engine already released the previous world's decal handles.
	for (i = 0; i < CF_MARKS; i += 1) cf_mark[i] = 0;
	for (i = 0; i < CF_MAX; i += 1) cf_span[i] = 0;
	for (i = 0; i < 6; i += 1) cf_shader[i] = 0;
	for (i = 0; i < CF_VARIANTS; i += 1) cf_markok[i] = 0;
	cf_cursor = cf_next = cf_until = 0;
	cf_mount = cvar("fs_css_weapon_assets");
};

float(string prop) CF_Family =
{
	if (strstrofs(prop, "metal", 0) >= 0 || !strcmp(prop, "chainlink") || !strcmp(prop, "grate")) return CF_METAL;
	if (strstrofs(prop, "wood", 0) >= 0) return CF_WOOD;
	if (strstrofs(prop, "glass", 0) >= 0) return CF_GLASS;
	if (!strcmp(prop, "dirt") || !strcmp(prop, "sand") || !strcmp(prop, "grass") || !strcmp(prop, "gravel") || !strcmp(prop, "mud") || !strcmp(prop, "snow")) return CF_DIRT;
	return CF_STONE;
};

string(float kind) CF_Surface =
{
	if (kind == CF_METAL) return "metal";
	if (kind == CF_WOOD) return "wood";
	if (kind == CF_GLASS) return "glass";
	if (kind == CF_DIRT) return "dirt";
	return "concrete";
};

string(float i) CF_MarkName =
{
	local string stem;
	// The short mounted cut. The other two ManhackCut variants are four times as wide.
	if (i == CF_CUT) stem = "decals/manhackcut";
	else stem = sprintf("decals/%s/shot%g", CF_Surface(floor(i / 2)), 1 + i % 2);
	if (!cf_markok[i])
	{
		cf_markok[i] = -1;
		if (QP_Exists(strcat("materials/", stem, ".vmt")) && QP_Exists(strcat("materials/", stem, ".vtf"))) cf_markok[i] = 1;
	}
	return cf_markok[i] > 0 ? stem : "";
};

float(vector p, vector n, float kind, float knife) CF_Mark =
{
	local float handle;
	local vector tangent;
	local string stem;
	if (kind == CF_DIRT || !cvar("vbsp_decals") || !checkbuiltin(adddecal_static) || !checkbuiltin(Decal_RemoveStatic)) return 0;
	stem = CF_MarkName(knife ? CF_CUT : kind * 2 + (random() < 0.5));
	if (!strcmp(stem, "")) return 0;
	tangent = normalize(crossproduct(n, fabs(n_z) > 0.8 ? '0 1 0' : '0 0 1'));
	if (knife) tangent = normalize(tangent + crossproduct(n, tangent) * (random() - 0.5));
	// PDC_SOURCE | PDC_SOURCESIZE: honour each material's own dimensions
	// and $decalscale, including the larger fractured glass treatment.
	handle = adddecal_static(stem, p + n * 0.35, n / 3, tangent / 4, '1 1 1', '1 1 18', '0 1 3', '0 1 0');
	if (handle <= 0) return 0;
	if (cf_mark[cf_cursor]) Decal_RemoveStatic(cf_mark[cf_cursor]);
	cf_mark[cf_cursor] = handle;
	cf_cursor = (cf_cursor + 1) % CF_MARKS;
	return handle;
};

string(float kind) CF_Material =
{
	local string path, name, blend;
	name = sprintf("wos_contact_%g", kind);
	if (!cf_shader[kind])
	{
		path = "materials/effects/fleck_cement1.vtf";
		if (kind == CF_METAL) path = "materials/effects/spark.vtf";
		if (kind == CF_WOOD) path = "materials/effects/fleck_wood1.vtf";
		if (kind == CF_GLASS) path = "materials/effects/fleck_glass1.vtf";
		if (kind == CF_DUST) path = "materials/particle/particle_smokegrenade.vtf";
		blend = kind == CF_METAL ? "add" : "blend";
		cf_shader[kind] = -1;
		if (QP_Exists(path))
		if (shaderforname(name, sprintf("{\ncull none\nsort blend\n{\nclampmap %s\nrgbgen vertex\nalphagen vertex\nblendfunc %s\n}\n}\n", path, blend))) cf_shader[kind] = 1;
	}
	return cf_shader[kind] > 0 ? name : "";
};

string(float kind) CF_ImpactSound =
{
	local string surface;
	surface = CF_Surface(kind);
	return sprintf("physics/%s/%s_impact_bullet1.wav", surface, kind == CF_WOOD ? "wood_solid" : surface);
};

void() CF_WarmSounds =
{
	local float i;
	GA_ForgetWarm();
	if (cvar("cl_weapon_sfx") > 0)
	{
		GA_Warm("weapons/usp/usp1.wav");
		GA_Warm("weapons/usp/usp_unsil-1.wav");
		GA_Warm("weapons/knife/knife_hitwall1.wav");
		GA_Warm("weapons/knife/knife_stab.wav");
		for (i = 1; i <= 2; i += 1) GA_Warm(sprintf("weapons/knife/knife_slash%g.wav", i));
		for (i = 1; i <= 4; i += 1) GA_Warm(sprintf("weapons/knife/knife_hit%g.wav", i));
		for (i = CF_STONE; i <= CF_DIRT; i += 1) GA_Warm(CF_ImpactSound(i));
	}
};

// P2567: load the surface/sound manifests and optional effect art at map load, not on strike.
void() CF_Warm =
{
	local float i;
	local string stem;
	CF_WarmSounds();
	if (!cvar("cl_weapon_impacts") && cvar("cl_weapon_sfx") <= 0) return;
	GM_Load();
	if (!cvar("cl_weapon_impacts")) return;
	for (i = CF_STONE; i <= CF_DUST; i += 1) CF_Material(i);
	if (!cvar("vbsp_decals") || !checkbuiltin(adddecal_static) || !checkbuiltin(Decal_RemoveStatic)) return;
	for (i = 0; i < CF_VARIANTS; i += 1)
	{
		stem = CF_MarkName(i);
		if (strcmp(stem, "")) shaderforname(stem);
	}
};

void(float type, vector p, vector velocity, float span, vector tint) CF_Piece =
{
	local float k;
	k = cf_next;
	cf_next = (cf_next + 1) % CF_MAX;
	cf_org[k] = p;
	cf_vel[k] = velocity;
	cf_tint[k] = tint;
	cf_type[k] = type;
	cf_seed[k] = random();
	cf_birth[k] = cltime;
	cf_span[k] = span;
	cf_until = max(cf_until, cltime + span);
};

// A confirmed player contact, a local surface trace and a miss are
// mutually exclusive. Never layer the air slash over a stab or wall hit.
string(float playerhit, float alternate) CF_KnifeSound =
{
	if (!playerhit) return random() < 0.5 ? "weapons/knife/knife_slash1.wav" : "weapons/knife/knife_slash2.wav";
	if (alternate) return "weapons/knife/knife_stab.wav";
	return sprintf("weapons/knife/knife_hit%g.wav", 1 + min(3, floor(random() * 4)));
};

// Consume the existing cosmetic trace immediately. Capture its face before
// any material lookup; details that lack a face name use the generic family.
void(float volume, float localview, float knife, float nomark = FALSE) CF_Contact =
{
	local vector p, n, tangent, bitangent, v, colour;
	local float i, a, kind, worldface, mark, count, mount;
	local string texture, prop, surface, sample;
	local int index;
	if (trace_fraction >= 1 || trace_startsolid || trace_plane_normal == '0 0 0' || (trace_surfaceflags & 4i)) return;
	if (!volume && !cvar("cl_weapon_impacts")) return;
	p = trace_endpos; n = trace_plane_normal;
	worldface = trace_ent == world;
	texture = GM_TraceTexture();
	if (!strncasecmp(texture, "sky/", 4) || !strncasecmp(texture, "tools/", 6)) return;
	mount = cvar("fs_css_weapon_assets");
	if (mount != cf_mount)
	{
		cf_mount = mount;
		for (i = 0; i < 6; i += 1) if (cf_shader[i] < 0) cf_shader[i] = 0;
		for (i = 0; i < CF_VARIANTS; i += 1) if (cf_markok[i] < 0) cf_markok[i] = 0;
	}
	prop = "concrete";
	if (strcmp(texture, ""))
	{
		index = GM_Material(texture);
		prop = gm_mats[index * GM_FIELDS + 1i];
	}
	kind = CF_Family(prop);
	surface = CF_Surface(kind);
	if (knife && volume > 0)
	{
		sample = "weapons/knife/knife_hitwall1.wav";
		if (localview) GA_Emit(sample, volume * 0.6);
		else if (GA_Exists(sample))
		{
			pointsound(p, sample, volume * 0.45, ATTN_NORM);
			qp_shotsounds += 1;
		}
	}
	else if (volume > 0)
	{
		sample = CF_ImpactSound(kind);
		if (localview)
		{
			if (!GA_Emit(sample, volume * 0.4) && kind != CF_STONE)
				GA_Emit("physics/concrete/concrete_impact_bullet1.wav", volume * 0.4);
		}
		else
		{
			if (!GA_Exists(sample)) sample = "physics/concrete/concrete_impact_bullet1.wav";
			if (GA_Exists(sample)) pointsound(p, sample, volume * 0.45, ATTN_NORM);
		}
	}
	if (!cvar("cl_weapon_impacts") || vlen(p - getproperty(VF_ORIGIN)) > 4096) return;
	mark = 0;
	if (worldface) if (!nomark) mark = CF_Mark(p, n, kind, knife);     // P2550: a bat or a ball leaves no hole
	p += n * 0.8;
	tangent = normalize(crossproduct(n, fabs(n_z) > 0.8 ? '0 1 0' : '0 0 1'));
	bitangent = crossproduct(n, tangent);
	colour = '0.66 0.63 0.58';
	if (kind == CF_WOOD || kind == CF_DIRT) colour = '0.64 0.46 0.29';
	if (kind == CF_GLASS) colour = '0.8 0.94 1';
	if (kind != CF_GLASS && (!knife || kind == CF_DIRT))
		CF_Piece(CF_DUST, p, 16 * n + '0 0 10', kind == CF_METAL ? 0.19 : 0.44, colour);
	count = kind == CF_DIRT ? 0 : 5;
	if (knife && kind != CF_DIRT) count = kind == CF_METAL ? 4 : 2;
	for (i = 0; i < count; i += 1)
	{
		a = (i + random()) * (6.283185 / count);
		v = n * (25 + 35 * random()) + (tangent * cos(a) + bitangent * sin(a)) * (18 + 54 * random());
		if (kind == CF_METAL) CF_Piece(kind, p, v * 2.1, 0.09 + 0.09 * random(), '1 0.76 0.38');
		else CF_Piece(kind, p, v, 0.15 + 0.13 * random(), colour);
	}
	if (cvar("developer")) print(sprintf("%s contact: %s / %s -> %s, mark %g, pieces %g, local %g\n", knife ? "knife" : "world", texture, prop, surface, mark, count, localview));
};

// Fixed ring shared by all visible players. Evaluate by age, not render
// count: extra views don't move debris or replay a contact. No physics.
void() CF_Draw =
{
	local float i, age, t, k, alpha, size, angle, seed;
	local vector p, v, r, u, eye, f, right, up, tint;
	local string mat;
	if (cltime >= cf_until || !cvar("cl_weapon_impacts")) return;
	f = v_forward; right = v_right; up = v_up;
	eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	for (i = 0; i < CF_MAX; i += 1)
	{
		age = cltime - cf_birth[i];
		if (age < 0 || age >= cf_span[i]) continue;
		t = age / cf_span[i];
		k = cf_type[i]; seed = cf_seed[i];
		v = cf_vel[i]; tint = cf_tint[i];
		p = cf_org[i] + v * (age * (1 - 0.34 * t));
		if (k != CF_DUST) p_z -= 230 * age * age;
		if ((p - eye) * v_forward < 8) continue;
		alpha = 1 - t;
		mat = CF_Material(k);
		if (k == CF_METAL)
		{
			u = v * (0.029 * alpha);
			r = normalize(crossproduct(v, p - eye)) * 0.68;
		}
		else
		{
			size = 0.45 + seed * 0.85;
			angle = 6.283185 * seed + 8 * age;
			if (k == CF_DUST)
			{
				if (!strcmp(mat, "")) continue;
				size = 3.5 + 11 * t; alpha *= alpha * 0.65;
				angle = 6.283185 * seed + age;
			}
			r = (v_right * cos(angle) + v_up * sin(angle)) * size;
			u = (v_up * cos(angle) - v_right * sin(angle)) * size;
		}
		R_BeginPolygon(mat, DRAWFLAG_TWOSIDED | (k == CF_METAL ? DRAWFLAG_ADD : DRAWFLAG_NORMAL));
		R_PolygonVertex(p - r - u, '0 0 0', tint, alpha);
		R_PolygonVertex(p + r - u, '1 0 0', tint, alpha);
		R_PolygonVertex(p + r + u, '1 1 0', tint, alpha);
		R_PolygonVertex(p - r + u, '0 1 0', tint, alpha);
		R_EndPolygon();
	}
	v_forward = f; v_right = right; v_up = up;
};
