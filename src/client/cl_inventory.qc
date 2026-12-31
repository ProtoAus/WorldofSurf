/* Account inventory and procedural cosmetics. Only the lobby publishes *kit.
   The ice halo is depth-tested per pixel against the scene: no wallhack (P1230, Inv_GlowPass).
   Shaders travel in CSQC; the crown's texture is models/party_crown.png, with polygons without it. */
float inv_ready, inv_revision, inv_roles, inv_own1, inv_own2, inv_own3, inv_colour, inv_eq1, inv_eq2, inv_eq3, inv_wait, inv_proto_sent;
float inv_rewards, inv_can, inv_house, inv_dunce;
entity inv_santa_ent;
float inv_santa_ok;
void() Inv_SantaLoad;
string inv_who;
float inv_shader;     // the shell material; -1 none on this engine and renderer (Inv_ShellShader)

vector(float colour) Inv_Colour = { return sui_inventory_colour(colour); };

void() Inv_Init =
{
	registercommand("inventory");
	registercommand("inventory_clear");
	registercommand("inventory_state");
	registercvar("inv_kittest", "", 0);   // P2294 tests: every player's *kit (e.g. "1 1 5": aura + crown colour 5)
	Inv_SantaLoad();                 // warm the tiny fixed asset, never first-equip disk I/O
};

void() Inv_Clear =
{
	Grid_Reset();
	inv_rewards = inv_can = inv_house = inv_dunce = 0;
	inv_ready = inv_roles = inv_own1 = inv_own2 = inv_own3 = inv_eq1 = inv_eq2 = inv_eq3 = inv_wait = inv_proto_sent = 0;
	if (inv_who != "") strunzone(inv_who);
	inv_who = "";
};

// Non-secret presentation only. Server keys never authorize a grant on backend.
vector(float slot) Inv_Public =
{
	local string packed;
	local vector result;
	packed = getplayerkeyvalue(slot, "*kit");
	if (cvar_string("inv_kittest") != "") packed = cvar_string("inv_kittest");
	result = [stof(Gfx_Field(packed, 0, " ")), stof(Gfx_Field(packed, 1, " ")), stof(Gfx_Field(packed, 2, " "))];
	if (result_x < 0 || result_x > 7 || result_x != floor(result_x)) return '0 0 0';
	if ((result_y != 0 && result_y != 1) || result_z < 0 || result_z > 12 || result_z != floor(result_z)) return '0 0 0';
	// The extra kit field keeps the legacy crown-colour range intact on the wire.
	if (!result_z && (result_x & 1) && !strcmp(Gfx_Field(packed, 7, " "), "1")) result_z = DUNCE_CAP;
	return result;
};

float(float slot) Inv_SantaFlag =
{
	local vector kit;
	local float santa;
	kit = Inv_Public(slot);
	if (!(kit_x & 1)) return 0;
	santa = stof(Gfx_Field((cvar_string("inv_kittest") != "") ? cvar_string("inv_kittest") : getplayerkeyvalue(slot, "*kit"), 3, " "));
	return (santa == 1);
};

float() Inv_Valid =
{
	return inv_ready && inv_who != "" && !strcmp(inv_who, getplayerkeyvalue(player_localnum, "*ahash"));
};

float() Inv_Can =
{
	if (Inv_Valid() && inv_can) return inv_can;
	return CAN_RED;
};

float(float slot) Inv_House =
{
	if (slot == player_localnum) return (Inv_Valid() && inv_house);
	return (stof(Gfx_Field(getplayerkeyvalue(slot, "*kit"), 5, " ")) == 1);
};

float(float count) Inv_ConsoleCommand =
{
	local string command, who;
	local float revision, roles, own1, own2, own3, colour, eq1, eq2, eq3, rewards, can, house, dunce;
	command = argv(0);
	if (!strcmp(command, "inventory_clear")) { Inv_Clear(); return TRUE; }
	if (!strcmp(command, "inventory_state"))
	{
		if (count != 9 && count != 11 && count != 14 && count != 15) return TRUE;
		who = argv(1); revision = stof(argv(2)); roles = stof(argv(3));
		own1 = stof(argv(4)); own2 = stof(argv(5)); colour = stof(argv(6)); eq1 = stof(argv(7)); eq2 = stof(argv(8));
		own3 = eq3 = 0;
		if (count >= 11) { own3 = stof(argv(9)); eq3 = stof(argv(10)); }
		rewards = can = house = dunce = 0;
		if (count >= 14)
		{
			rewards = stof(argv(11)); can = stof(argv(12)); house = stof(argv(13));
			if (rewards < 1 || rewards > (count == 15 ? 262143 : 8191) || rewards != floor(rewards) || !(rewards & 1)) return TRUE;   // bit 17: the rocket (cap 7)
			if (count == 15) dunce = stof(argv(14));
			if (dunce && (dunce != 1 || !(rewards & Unl_Bit(DUNCE_CAP)) || eq2 || eq3)) return TRUE;
			if (!Unl_Can(can) || can != floor(can) || (house != 0 && house != 1)) return TRUE;
			if (!(rewards & Unl_Bit(can)) || (house && !(rewards & Unl_Bit(BETA_HOUSE)))) return TRUE;
		}
		if (strcmp(who, getplayerkeyvalue(player_localnum, "*ahash")) || strlen(who) != 8) return TRUE;
		if (revision < 0 || revision > 16777215 || revision != floor(revision)) return TRUE;
		if (Inv_Valid() && revision < inv_revision) return TRUE;
		if (roles < 1 || roles > 7 || roles != floor(roles)) return TRUE;
		if ((own1 != 0 && own1 != 1) || (own2 != 0 && own2 != 1) || (own3 != 0 && own3 != 1)) return TRUE;
		if ((eq1 != 0 && eq1 != 1) || (eq2 != 0 && eq2 != 1) || (eq3 != 0 && eq3 != 1)) return TRUE;
		if (eq1 > own1 || eq2 > own2 || eq3 > own3 || (eq2 && eq3)) return TRUE;
		if (colour < 0 || colour > 11 || colour != floor(colour)) return TRUE;
		if (inv_who != "") strunzone(inv_who);
		inv_who = strzone(who);
		inv_revision = revision; inv_roles = roles; inv_own1 = own1; inv_own2 = own2; inv_own3 = own3;
		inv_colour = colour; inv_eq1 = eq1; inv_eq2 = eq2; inv_eq3 = eq3; inv_ready = TRUE; inv_wait = 0;
		inv_rewards = rewards; inv_can = can; inv_house = house; inv_dunce = dunce;
		if (!inv_proto_sent)
		{
			inv_proto_sent = TRUE;
			// Existing command, non-equip shape: old servers silently ignore it.
			localcmd("cmd inventory_equip cap 2\ncmd inventory_equip cap 3\ncmd inventory_equip cap 4\ncmd inventory_equip cap 5\ncmd inventory_equip cap 6\ncmd inventory_equip cap 7\n");
		}
		return TRUE;
	}
	if (strcmp(command, "inventory")) return FALSE;
	print(sprintf("Inventory: ready %g revision %.0f owned %g/%g equipped %g/%g hat colour %g\n",
	              Inv_Valid(), inv_revision, inv_own1, inv_own2, inv_eq1, inv_eq2, inv_colour));
	print(sprintf("Inventory: Santa owned %g equipped %g asset %g\n", inv_own3, inv_eq3, inv_santa_ok));
	print(sprintf("Inventory: rewards %g spray %s house %g dunce %g\n", inv_rewards, Unl_ColourName(Inv_Can()), Inv_House(player_localnum), inv_dunce));
	return TRUE;
};

float(float slot, float roles) Inv_PublicBadges =
{
	return sui_badge_mask(roles, stof(Gfx_Field(getplayerkeyvalue(slot, "*kit"), 4, " ")));
};

// The grid and unlock card share the same action. Props never occupy a worn slot.
void(float item, float on) Inv_UseItem =
{
	if (!Inv_Valid()) return;
	if (Unl_Prop(item))
	{
		if (inv_rewards & Unl_Bit(item)) localcmd(strcat(Unl_Command(item), "\n"));
		return;
	}
	if (cltime < inv_wait) return;
	localcmd(sprintf("cmd inventory_equip %g %g %.0f\n", item, on, inv_revision));
	inv_wait = cltime + 1;
};

void(vector p, float width, float height, float ts, float mine, vector kit, vector winter) Inv_Panel =
{
	local float ready, item, known;
	local vector worn;
	local string note;
	ready = (mine && Inv_Valid());
	known = (pf_state == PFS_OK && pf_inventory_known);
	if (mine)
	{
		if (ready)
			Grid_Data([inv_own1, inv_own2, inv_own3], [inv_eq1, inv_eq2, inv_eq3], inv_colour, inv_rewards | 1, Inv_Can(), inv_house, inv_dunce);
		else Grid_Data('0 0 0', '0 0 0', 0, 1, CAN_RED, 0, 0);
		note = ready ? "Click to equip / drag to move" : (getplayerkeyvalue(player_localnum, "*ahash") != "" ? "Waiting for lobby inventory service" : "Link Steam on a lobby to load items");
	}
	else
	{
		worn = [kit_y, kit_z > 0 && kit_z != DUNCE_CAP, winter_y];
		Grid_Data(known ? [pf_inventory_x, pf_inventory_y, winter_x] : worn, worn, known ? pf_inventory_z : kit_z - 1,
		          known ? pf_rewards : 0, pf_can, pf_house, kit_z == DUNCE_CAP);
		note = known ? "Their owned items (read-only)" : "Equipped items only";
	}
	item = Grid_Panel(p, width, height, ts, mine, ready, mine, note);
	if (!ready || !item || (grid_on[item] && Unl_Can(item))) return;
	Inv_UseItem(item, !grid_on[item]);
};

/*
  P1230: the Ice aura is a glow in screen space. P1163's sixteen normal-pushed shells split into floating
  panels along the low-poly body's hard edges and cost sixteen skinned draws a wearer. Now each wearer
  is drawn once into a native-size mask (pixels behind the scene's depth discarded: no wallhack).
  Only the soft light is downsampled and blurred; the cutout stays sharp. Engines without depth
  sampling or 3D render targets keep the shells.
*/
#define INV_GLOWMAX 16
entity inv_glowe[INV_GLOWMAX];
vector inv_glowc[INV_GLOWMAX];      // P2797: and its colour (INV_ICE, or a battle player's)
float inv_glown;            // wearers queued since the last pass
float inv_glowok;           // 1 glow, -1 shells, 0 not asked yet
float inv_glowmat;          // bit 1: the main view's materials exist, bit 2: the preview's
float inv_maskd, inv_mask;  // the mask: tested against the scene's depth, and not (the preview)
float inv_hatok;            // 1 models/party_crown.png loads, -1 it does not, 0 not asked yet
float inv_gen;              // renderer generation: a restart drops targets and materials (Inv_GlowLost)
string inv_glowdest;        // P2294: "" the pass ends on the screen; else the target the view was drawn into (Av_Preview)
// P2522: what a wearer holds or wears joins the mask (Lex, 21 Dec). The pieces are shared entities and polygons
// redrawn per body, so each is copied (with its RF_USEAXIS axes) or its call recorded, and replayed in the pass.
#define INV_PIECES 24
entity inv_piece[INV_PIECES];
vector inv_piecef[INV_PIECES], inv_piecer[INV_PIECES], inv_pieceu[INV_PIECES];
float inv_pieces;
#define INV_POLYS 24
float inv_polyk[INV_POLYS], inv_polyrad[INV_POLYS], inv_polytall[INV_POLYS], inv_polyhat[INV_POLYS];
vector inv_polya[INV_POLYS], inv_polyb[INV_POLYS], inv_polyc[INV_POLYS];
float inv_polys;
float inv_polymask;         // the pass replays them: draw with inv_polyname, record nothing
string inv_polyname;
string wp_stickshader;      // cl_weapon.qc Stick_Band: "" normally, the mask in the pass
void(float w, vector grip, vector dir, float scale, float alpha) Stick_Draw;
void(entity piece) Inv_AuraPiece =
{
	if (!inv_aurarec || inv_polymask || inv_pieces >= INV_PIECES) return;
	if (!inv_piece[inv_pieces]) inv_piece[inv_pieces] = spawn();
	copyentity(piece, inv_piece[inv_pieces]);
	inv_piece[inv_pieces].drawmask = 0;
	// The pass's clearscene drops the external view, so your own pieces would be culled (as qp_selfaura does)
	inv_piece[inv_pieces].renderflags = inv_piece[inv_pieces].renderflags - (inv_piece[inv_pieces].renderflags & RF_EXTERNALMODEL);
	inv_piecef[inv_pieces] = v_forward; inv_piecer[inv_pieces] = v_right; inv_pieceu[inv_pieces] = v_up;
	inv_pieces += 1;
};
// kind 1 a crown or dunce cap (a base, b up, c forward), 2 a stick (a grip, b direction, rad = weapon)
void(float kind, vector a, vector b, vector c, float rad, float tall, float hat) Inv_AuraPoly =
{
	if (!inv_aurarec || inv_polymask || inv_polys >= INV_POLYS) return;
	inv_polyk[inv_polys] = kind; inv_polya[inv_polys] = a; inv_polyb[inv_polys] = b; inv_polyc[inv_polys] = c;
	inv_polyrad[inv_polys] = rad; inv_polytall[inv_polys] = tall; inv_polyhat[inv_polys] = hat;
	inv_polys += 1;
};
const vector INV_ICE = '0.3 0.75 1.0';
#ifndef VF_RT_COVERAGE
#define VF_RT_COVERAGE  226     // engine Patch 871; not in fteqcc's table (cl_hudcache.qc)
#endif

// Named per generation: a name drawn after a restart is a missing file for good (cl_hudcache.qc).
string(string what) Inv_N = { return sprintf("%s_%g", what, inv_gen); };
string(string k, string what) Inv_RT = { return sprintf("inv/%s%s_%g", k, what, inv_gen); };

// CSQC_RendererRestarted (cl_milk.qc).
void() Inv_GlowLost =
{
	inv_gen = inv_gen + 1;
	inv_glowmat = 0;
	inv_hatok = 0;
	inv_glowok = 0;
	inv_shader = 0;
};

// The shell material: Vulkan compiles no inline glslprogram, and without one the pass drew a plain white copy of the body.
float() Inv_ShellShader =
{
	if (inv_shader) return inv_shader;
	if (checkextension("FTESURF_VK_AURASHELL"))     // engine Patch 2472: the code below as ftesurf_aura_shell
		inv_shader = shaderforname(Inv_N("ftesurf/ice_aura"), "{\n cull back\n sort additive\n program ftesurf_aura_shell\n"
			" {\n map $whiteimage\n blendfunc GL_SRC_ALPHA GL_ONE\n }\n}\n");
	else if (checkextension("FTESURF_VK_SNOW2"))    // Vulkan, an engine before it: no shells
		inv_shader = -1;
	else
		inv_shader = shaderforname(Inv_N("ftesurf/ice_aura"), "{\n cull back\n sort additive\n glslprogram\n{\n"
			"!!ver 110\n!!permu FRAMEBLEND\n!!permu SKELETAL\n"
			"#include \"sys/defs.h\"\n"
			"#ifdef VERTEX_SHADER\n#include \"sys/skeletal.h\"\n"
			"void main() {\n vec3 w,n,s,t;\n skeletaltransform_wnst(w,n,s,t);\n"
			" w+=normalize(n)*e_colourident.r;\n"
			" gl_Position=m_modelviewprojection*vec4(w,1.0);\n}\n#endif\n"
			"#ifdef FRAGMENT_SHADER\nvoid main() {\n"
			" gl_FragColor=vec4(0.3,0.75,1.0,e_colourident.a);\n}\n#endif\n"
			"}\n {\n map $whiteimage\n blendfunc GL_SRC_ALPHA GL_ONE\n }\n}\n");
	return inv_shader;
};

// P2472: the shells are the wearer itself, drawn again. A copy took the model and frames but not the skeleton (Ragdoll
// Man's live pose, a crash's ragdoll), the scale or the lower body's frames: a second, unposed robot stood in the first.
void(entity body) Inv_Shells =
{
	local float i, t, u, fade, fs, fl, ef, a;
	local vector cm;
	fade = bound(0, (1152 - vlen(body.origin - getproperty(VF_ORIGIN))) / 704, 1);
	if (!fade || !body.modelindex || Inv_ShellShader() < 0) return;
	fs = body.forceshader; cm = body.colormod; a = body.alpha; fl = body.renderflags; ef = body.effects;
	body.forceshader = inv_shader;
	body.renderflags = fl | RF_NOSHADOW;
	body.effects = ef | EF_NOSHADOW;
	// Integrated shell weights approximate a squared fade, not bright rings.
	// Radius travels in colour.r (model units: divided by the body's scale); the program emits a fixed ice-blue colour.
	for (i = 0; i < 16; i = i + 1)
	{
		t = i / 16;
		u = (i + 1) / 16;
		body.colormod = [u * 8 / (body.scale ? body.scale : 1), 1, 1];
		body.alpha = fade * 0.65 * ((1 - t) * (1 - t) - (1 - u) * (1 - u));
		addentity(body);
	}
	body.forceshader = fs; body.colormod = cm; body.alpha = a; body.renderflags = fl; body.effects = ef;
};

// The mask program; `extra` adds the depth test (the 3D view) or nothing (the preview).
string(string extra) Inv_MaskCode =
{
	return strcat("!!ver 130\n!!permu FRAMEBLEND\n!!permu SKELETAL\n", extra,
		"#include \"sys/defs.h\"\nvarying vec4 cp;\n"
		"#ifdef VERTEX_SHADER\n#include \"sys/skeletal.h\"\n"
		"void main() { gl_Position = skeletaltransform(); cp = gl_Position; }\n#endif\n"
		"#ifdef FRAGMENT_SHADER\nvoid main() {\n"
		"#ifdef DEPTH\n"
		// Distance along the view from each depth: the scene's (rt/$lastgameviewdepth, this frame's
		// main view) against this body's; nearer than the slack below is something in front of it.
		// One texel, unfiltered: screen-space depth is linear across a face, so the body meets its
		// own depth to within half a texel of slope, and nothing blends an occluder's edge. A filtered
		// sample (visual4) and the nearest of five (visual5-7, slack 1.5 x slope) both let edge-on
		// strips of a covered body through.
		// The engine draws the main view into its target the GL way up; CSQC's 3D views into a
		// target (this mask) are drawn flipped so 2D reads them upright: rows mirror (depthdbg2).
		" ivec2 dsz = textureSize(s_depth, 0);\n"
		" vec2 uv = cp.xy / cp.w * 0.5 + 0.5;\n"
		" uv.y = 1.0 - uv.y;\n"
		" float zs = texelFetch(s_depth, clamp(ivec2(uv * vec2(dsz)), ivec2(0), dsz - 1), 0).r;\n"
		" float ds = m_projection[3][2] / (zs * 2.0 - 1.0 + m_projection[2][2]);\n"
		" float df = m_projection[3][2] / (gl_FragCoord.z * 2.0 - 1.0 + m_projection[2][2]);\n"
		// fwidth outside the branch (derivatives in non-uniform flow are undefined); the slack capped
		// so an edge-on face cannot carry a wide one (review 1).
		" float slack = 1.0 + min(0.25 * fwidth(df), 6.0);\n"
		" if (zs < 0.99999 && ds < df - slack) discard;\n"
		// Red is always solid coverage. Only green emits light; fading coverage too would light the body.
		" gl_FragColor = vec4(1.0, 1.0 - smoothstep(448.0, 1152.0, df), 1.0, 1.0);\n"
		"#else\n gl_FragColor = vec4(1.0);\n#endif\n}\n#endif\n");
};

// Per view kind k ("g" the 3D view, "p" the preview): mask -> half -> b1 (horizontal) -> b2 (vertical) -> screen.
void(string k) Inv_GlowMats =
{
	local float bit;
	local string mask;
	bit = (k == "g") ? 1 : ((k == "p") ? 2 : 4);      // P2530: "b", Bomb_GlowPass's (its mask is the undepthed one, as "p")
	// P2294: the card's glow adds light and leaves alpha alone, so in Av_Preview's target the alpha stays the body's
	// coverage (the comp program writes 1, which made its whole box opaque there).
	mask = (k == "p") ? " maskalpha\n" : "";
	if (inv_glowmat & bit) return;
	inv_glowmat = inv_glowmat | bit;
	// Off OpenGL (Vulkan, FTESURF_RENDERTARGETS_3D) inline glslprogram blocks are refused: the engine embeds
	// ftesurf_aura_mask / ftesurf_aura_comp, the same code as the GL text below.
	if (!Milk_Supported())
	{
		if (bit == 1)
			inv_maskd = shaderforname(Inv_N("ftesurf/aura_maskd"),
				"{\n program ftesurf_aura_mask#DEPTH\n {\n map $rt:rt/$lastgameviewdepth\n }\n}\n");
		else
			inv_mask = shaderforname(Inv_N("ftesurf/aura_mask"), "{\n program ftesurf_aura_mask\n {\n map $whiteimage\n }\n}\n");
	}
	else if (bit == 1)
		inv_maskd = shaderforname(Inv_N("ftesurf/aura_maskd"), strcat("{\n glslprogram\n{\n",
			Inv_MaskCode("!!samps depth=0\n#define DEPTH\n"),
			"}\n {\n map $rt:rt/$lastgameviewdepth\n }\n}\n"));
	else
		inv_mask = shaderforname(Inv_N("ftesurf/aura_mask"), strcat("{\n glslprogram\n{\n",
			Inv_MaskCode(""), "}\n {\n map $whiteimage\n }\n}\n"));
	shaderforname(Inv_N("ftesurf/aura_clr"),
		"{\nprogram default2d\n{\nmap $whiteimage\nblendfunc gl_zero gl_zero\nrgbgen vertex\nalphagen vertex\n}\n}\n");
	shaderforname(Inv_N(strcat("ftesurf/aura_down_", k)), sprintf("{\n{\nprogram milk_blur#DOWN\nclampmap $rt:%s\n}\n}\n", Inv_RT(k, "mask")));
	shaderforname(Inv_N(strcat("ftesurf/aura_blurh_", k)), sprintf("{\n{\nprogram milk_blur#H\nclampmap $rt:%s\n}\n}\n", Inv_RT(k, "half")));
	shaderforname(Inv_N(strcat("ftesurf/aura_blurv_", k)), sprintf("{\n{\nprogram milk_blur#V\nclampmap $rt:%s\n}\n}\n", Inv_RT(k, "b1")));
	// A target drawn by a 3D view reads the same way up as one drawn in 2D (GL_Set2D flips 2D into targets).
	if (!Milk_Supported())
		shaderforname(Inv_N(strcat("ftesurf/aura_comp_", k)), strcat("{\n program ftesurf_aura_comp\n",
			sprintf(" {\n map $rt:%s\n blendfunc gl_one gl_one\n%s rgbgen vertex\n alphagen vertex\n }\n {\n map $rt:%s\n }\n}\n",
			        Inv_RT(k, "b2"), mask, Inv_RT(k, "mask"))));
	else
	shaderforname(Inv_N(strcat("ftesurf/aura_comp_", k)), strcat("{\n glslprogram\n{\n"
		"!!ver 110\n!!samps glow=0 mask=1\n#include \"sys/defs.h\"\nvarying vec2 tc;\nvarying vec4 vc;\n"
		"#ifdef VERTEX_SHADER\nvoid main() { tc = v_texcoord; vc = v_colour; gl_Position = ftetransform(); }\n#endif\n"
		"#ifdef FRAGMENT_SHADER\nvoid main() {\n"
		" float g = texture2D(s_glow, tc).g;\n"
		" float m = texture2D(s_mask, tc).r;\n"
		" float a = clamp(g * 2.5, 0.0, 1.0) * (1.0 - m) * vc.a;\n"
		" gl_FragColor = vec4(vc.rgb * a, 1.0);\n}\n#endif\n}\n",
		// A shader-level program takes one texture per pass (one pass with two maps bound only the last).
		sprintf(" {\n map $rt:%s\n blendfunc gl_one gl_one\n%s rgbgen vertex\n alphagen vertex\n }\n {\n map $rt:%s\n }\n}\n",
		        Inv_RT(k, "b2"), mask, Inv_RT(k, "mask"))));
};

// The engine's own r_scenedepth (CVAR_TYPEFLAG_ENGINE, 8), on GL. Only the type is asked: on an engine
// without it, cvar() creates a user cvar of that name, which a plain cvar_type() then reports as present
// (fallback037b: a 0.1.37 client queued glows it could not draw and lost the shells).
float() Inv_GlowCan =
{
	if (!(cvar_type("r_scenedepth") & 8))
		return FALSE;
	if (!(cvar_type("r_scenedepth_drawn") & 8))     // an engine with the first but not the second (review 2)
		return FALSE;
	return (Milk_Supported() || checkextension("FTESURF_RENDERTARGETS_3D"));	// 3D views into targets; Vulkan without MSAA
};

// Just before the main renderscene: this frame's pass needs the scene's depth kept as a texture.
void() Inv_GlowPre =
{
	local float want, i, count, depth;
	local vector eye;
	inv_glowok = Inv_GlowCan() ? 1 : -1;
	if (inv_glowok > 0)
	{
		// Skip depth and blur if every wearer is behind the eye or past the fade.
		// Same axial distance as the shader, with room for the whole pose.
		if (inv_glown)
		{
			eye = getproperty(VF_ORIGIN);
			makevectors(getproperty(VF_ANGLES));
			count = 0;
			for (i = 0; i < inv_glown; i += 1)
			{
				depth = (inv_glowe[i].origin - eye) * v_forward;
				if (depth < -160 || depth > 1152 + 160) continue;
				inv_glowe[count] = inv_glowe[i];
				inv_glowc[count] = inv_glowc[i];
				count += 1;
			}
			inv_glown = count;
		}
		// P2797: in Battle and Bomb Surf the depth stays kept: everyone glows, and the renderer rebuilds its view's buffers
		// each time this changes (P2653: 10-14 ms on NVIDIA), here whenever a player comes or goes
		want = (inv_glown > 0 || (btl_on && btl_glowon));
		// Against the cvar itself, not a copy: CSQC restarts at every map while the cvar lives on,
		// and the console can set it (review 1: left on after a map change, or set off under a pass).
		if (cvar("r_scenedepth") != want)
			cvar_set("r_scenedepth", want ? "1" : "0");
	}
};

/*
  Right after a renderscene that queued wearers, with that view's properties still set: main is the 3D
  view (its depth tests the mask), otherwise the profile preview (no world). Use the actual viewport:
  the pose, crash and tilted Quake model need not fit a standing player's projected bounds. A second clearscene per frame
  also decays fading dynamic lights a second time, as the preview's own clearscene already does.
*/
// P2522: the pieces recorded for this view's wearers, with the mask (Inv_GlowPass, between its clearscene and renderscene).
void(float main, float np, float npl) Inv_GlowPieces =
{
	local float i;
	local vector sf, sr, su;
	sf = v_forward; sr = v_right; su = v_up;
	for (i = 0; i < np; i += 1)
	{
		v_forward = inv_piecef[i]; v_right = inv_piecer[i]; v_up = inv_pieceu[i];	// RF_USEAXIS reads them
		inv_piece[i].forceshader = main ? inv_maskd : inv_mask;
		addentity(inv_piece[i]);
	}
	v_forward = sf; v_right = sr; v_up = su;
	inv_polymask = TRUE;
	inv_polyname = Inv_N(main ? "ftesurf/aura_maskd" : "ftesurf/aura_mask");
	wp_stickshader = inv_polyname;
	for (i = 0; i < npl; i += 1)
	{
		if (inv_polyk[i] == 2) Stick_Draw(inv_polyrad[i], inv_polya[i], inv_polyb[i], 1, 1);
		else Inv_CrownAt(inv_polya[i], inv_polyb[i], inv_polyc[i], inv_polyrad[i], inv_polytall[i], inv_polyhat[i], 1);
	}
	inv_polymask = FALSE;
	wp_stickshader = "";
};

// P2797: battle players' glows. The pass keeps one mask of them all; its light goes on the screen once a player, in their
// colour, over a disc round them that fades out at its rim. Called with the main view's properties set again.
#define INV_RING 14
void(entity b, vector ink, string comp, vector vmin, vector vsz, float ty) Inv_GlowDisc =
{
	local float i, dz, r, a, s;
	local vector c, o, p, p1;
	ink *= 0.34;                    // P2899 (Lex): a slight halo
	o = b.origin + [0, 0, b.skeletonindex ? 6 : 0];
	dz = (o - getproperty(VF_ORIGIN)) * v_forward;
	if (dz < 90)
	{	// round you, or at your face: all of the view
		drawsubpic(vmin, vsz, comp, '0 0 0', '1 1 0', ink, 1, 0);
		return;
	}
	c = project(o);
	r = (52 / dz) * vsz_y * 0.5 / ty + vsz_y * 0.035;       // the body, and the blur's reach
	// the middle at full strength to 0.85 of the way out, nothing at 1.3
	R_BeginPolygon(comp, DRAWFLAG_TWOSIDED, TRUE);
	R_PolygonVertex(c, [(c_x - vmin_x) / vsz_x, (c_y - vmin_y) / vsz_y], ink, 1);
	for (i = 0; i <= INV_RING; i += 1)
	{
		a = i * 6.2831853 / INV_RING;
		p = c + [cos(a), sin(a)] * (r * 0.85);
		R_PolygonVertex(p, [(p_x - vmin_x) / vsz_x, (p_y - vmin_y) / vsz_y], ink, 1);
	}
	R_EndPolygon();
	for (i = 0; i < INV_RING; i += 1)
	{
		a = i * 6.2831853 / INV_RING; s = a + 6.2831853 / INV_RING;
		R_BeginPolygon(comp, DRAWFLAG_TWOSIDED, TRUE);
		p = c + [cos(a), sin(a)] * (r * 0.85); p1 = c + [cos(s), sin(s)] * (r * 0.85);
		R_PolygonVertex(p, [(p_x - vmin_x) / vsz_x, (p_y - vmin_y) / vsz_y], ink, 1);
		R_PolygonVertex(p1, [(p1_x - vmin_x) / vsz_x, (p1_y - vmin_y) / vsz_y], ink, 1);
		p = c + [cos(s), sin(s)] * (r * 1.3); p1 = c + [cos(a), sin(a)] * (r * 1.3);
		R_PolygonVertex(p, [(p_x - vmin_x) / vsz_x, (p_y - vmin_y) / vsz_y], '0 0 0', 0);
		R_PolygonVertex(p1, [(p1_x - vmin_x) / vsz_x, (p1_y - vmin_y) / vsz_y], '0 0 0', 0);
		R_EndPolygon();
	}
};
// And past the pass's reach (it fades out by 1152 units), or where it cannot run: one soft additive disc behind the body,
// hidden by whatever is in front of them.
void(entity body, vector ink) Inv_GlowHalo =
{
	local float d, w, i, a, r;
	local vector o, c, rt, up, sf, sr, su;
	o = getproperty(VF_ORIGIN);
	c = body.origin + [0, 0, body.skeletonindex ? 6 : 0];
	d = vlen(c - o);
	w = (inv_glowok > 0) ? bound(0, (d - 448) / 704, 1) : 1;
	if (w <= 0 || d < 60) return;
	sf = v_forward; sr = v_right; su = v_up;
	makevectors(getproperty(VF_ANGLES));
	rt = v_right; up = v_up;
	if ((c - o) * v_forward > -48)
	{
		r = 38;
		w *= 0.2 * bound(0, (4200 - d) / 2400, 1);     // P2899: was 0.55, wider with distance, and to any: "in the distance they glow like a bulb"
		c += normalize(c - o) * 14;         // behind them, so it lights their edge and not their front
		ink *= w;
		R_BeginPolygon("", DRAWFLAG_TWOSIDED | DRAWFLAG_ADD);
		R_PolygonVertex(c, '0 0 0', ink, 1);
		for (i = 0; i <= 12; i += 1)
		{	// wound to face the eye, once (cl_bomb.qc Bomb_Glow)
			a = i * -0.5235988;
			R_PolygonVertex(c + (rt * cos(a) + up * sin(a) * 1.15) * r, '0 0 0', '0 0 0', 1);
		}
		R_EndPolygon();
	}
	v_forward = sf; v_right = sr; v_up = su;
};

#pragma warning disable F333        // VF_RT_COVERAGE is not in fteqcc's table (cl_hudcache.qc)
void(float main) Inv_GlowPass =
{
	local float n, i, dw, dc, ds, mind, maxd, persp, fs, np, npl;
	local vector vmin, vsz, vs, ps, ms, bs, fov, org, ang;
	local string k;
	local entity b;
	n = inv_glown;
	inv_glown = 0;
	np = inv_pieces; npl = inv_polys;
	inv_pieces = inv_polys = 0;
	if (n <= 0 || inv_glowok <= 0)
		return;
	// Fail closed: only on depth this frame's view wrote (an old frame's could show a wearer the
	// scene now hides: r_projection's cubemap path, a loading world, r_scenedepth just switched on).
	if (main && cvar("r_scenedepth_drawn") != 1)
		return;
	// Not under an engine target (screenshot_mega) or a demo capture: the pass ends on the screen.
	// P2294: Av_Preview's own target is bound on purpose (it checked for an engine target before binding it).
	if ((inv_glowdest == "" && getproperty(VF_RT_COVERAGE) < 0) || (isdemo() && cvar("capturedemowidth") && cvar("capturedemoheight")))
		return;
	vmin = getproperty(VF_MIN);
	vsz = getproperty(VF_SIZE);
	vs = getproperty(VF_SCREENVSIZE);
	ps = getproperty(VF_SCREENPSIZE);
	if (vsz_x < 2 || vsz_y < 2 || vs_x < 1 || vs_y < 1)
		return;
	k = main ? "g" : "p";
	Inv_GlowMats(k);
	ms = [max(2, rint(vsz_x * ps_x / vs_x)), max(2, rint(vsz_y * ps_y / vs_y)), 0];
	if (inv_glowdest != "") ms = vsz;   // already in physical pixels
	bs = [ceil(ms_x * 0.5), ceil(ms_y * 0.5), 0];

	fov = getproperty(VF_FOV);
	org = getproperty(VF_ORIGIN);
	ang = getproperty(VF_ANGLES);
	mind = getproperty(VF_MINDIST);
	maxd = getproperty(VF_MAXDIST);
	persp = getproperty(VF_PERSPECTIVE);
	dw = getproperty(VF_DRAWWORLD);
	dc = getproperty(VF_DRAWCROSSHAIR);
	ds = getproperty(VF_DRAWENGINESBAR);

	setproperty(VF_RT_COVERAGE, 0);     // the screen's queued 2D first
	setproperty(VF_RT_DESTCOLOUR, Inv_RT(k, "mask"), 1, ms);
	drawsubpic('0 0 0', ms, Inv_N("ftesurf/aura_clr"), '0 0 0', '1 1 0', '0 0 0', 0, 0);
	setproperty(VF_RT_COVERAGE, 0);     // the clear before the 3D
	// After the 2D: a target's 2D leaves the scene clock on realtime until clearscene (P1235's
	// measurement), and the mask's poses must use the clock the bodies were drawn with.
	clearscene();
	setproperty(VF_MIN, '0 0 0');
	setproperty(VF_SIZE, ms);
	setproperty(VF_FOV, fov);
	setproperty(VF_ORIGIN, org);
	setproperty(VF_ANGLES, ang);
	setproperty(VF_MINDIST, mind);
	setproperty(VF_MAXDIST, maxd);
	setproperty(VF_PERSPECTIVE, persp);
	setproperty(VF_DRAWWORLD, 0);
	// A depth TEXTURE, like the main view's under r_scenedepth: GLBE_FBO_Update destroys and rebuilds
	// the shared game-view FBO whenever the depth kind changes, which cost 0.66 ms a frame (perf3).
	setproperty(VF_RT_DEPTH, Inv_RT(k, "depth"), 4, ms);
	for (i = 0; i < n; i = i + 1)
	{
		b = inv_glowe[i];
		fs = b.forceshader;
		b.forceshader = main ? inv_maskd : inv_mask;
		addentity(b);
		b.forceshader = fs;
	}
	Inv_GlowPieces(main, np, npl);
	renderscene();
	setproperty(VF_RT_DEPTH, "");

	// Write every sampled texel each frame. A cropped blur can read yesterday's silhouette at its border.
	setproperty(VF_RT_DESTCOLOUR, Inv_RT(k, "half"), 1, bs);
	drawsubpic('0 0 0', bs, Inv_N(strcat("ftesurf/aura_down_", k)), '0 0 0', '1 1 0', '1 1 1', 1, 0);
	setproperty(VF_RT_COVERAGE, 0);
	setproperty(VF_RT_DESTCOLOUR, Inv_RT(k, "b1"), 1, bs);
	drawsubpic('0 0 0', bs, Inv_N(strcat("ftesurf/aura_blurh_", k)), '0 0 0', '1 1 0', '1 1 1', 1, 0);
	setproperty(VF_RT_COVERAGE, 0);
	setproperty(VF_RT_DESTCOLOUR, Inv_RT(k, "b2"), 1, bs);
	drawsubpic('0 0 0', bs, Inv_N(strcat("ftesurf/aura_blurv_", k)), '0 0 0', '1 1 0', '1 1 1', 1, 0);
	setproperty(VF_RT_COVERAGE, 0);

	// Restored while a target is still bound: the engine then leaves the player's stair smoothing.
	setproperty(VF_MIN, vmin);
	setproperty(VF_SIZE, vsz);
	setproperty(VF_FOV, fov);
	setproperty(VF_ORIGIN, org);
	setproperty(VF_ANGLES, ang);
	setproperty(VF_MINDIST, mind);
	setproperty(VF_MAXDIST, maxd);
	setproperty(VF_PERSPECTIVE, persp);
	setproperty(VF_DRAWWORLD, dw);
	setproperty(VF_DRAWCROSSHAIR, dc);
	setproperty(VF_DRAWENGINESBAR, ds);
	if (inv_glowdest != "") setproperty(VF_RT_DESTCOLOUR, inv_glowdest, 1, vsz);    // P2294
	else setproperty(VF_RT_DESTCOLOUR, "");
	if (main) if (btl_on)
	{	// P2797
		makevectors(ang);
		for (i = 0; i < n; i += 1) Inv_GlowDisc(inv_glowe[i], inv_glowc[i], Inv_N("ftesurf/aura_comp_g"), vmin, vsz, max(0.05, tan(fov_y * 0.00872665)));
		return;
	}
	drawsubpic(vmin, vsz, Inv_N(strcat("ftesurf/aura_comp_", k)), '0 0 0', '1 1 0', INV_ICE, 1, 0);
};
#pragma warning enable F333

// Paper cone, sharing the same head frame and crash physics as the crown.
// P2507 (Lex: inside out, and drawn over the bat): the default polygon shader blends and writes no depth, so
// the far faces showed through the near ones and it sorted over solid models; an opaque one, both sides.
float inv_duncesh;
void(vector base, vector up, vector fwd, float rad, float tall, float alpha) Inv_DunceAt =
{
	local float i, t;
	local vector left, edge, a, b, tip, col, ca, cb;
	local string sh;
	if (inv_duncesh != inv_gen + 1)
	{	// made again after a renderer restart (Inv_N)
		inv_duncesh = inv_gen + 1;
		shaderforname(Inv_N("ftesurf/dunce_cap"), "{\n cull disable\n {\n map $whiteimage\n rgbgen vertex\n }\n}\n");
	}
	sh = (alpha < 1) ? "" : Inv_N("ftesurf/dunce_cap");     // fading with its body: the blended one
	Inv_AuraPoly(1, base, up, fwd, rad, tall, DUNCE_CAP);
	left = crossproduct(up, fwd);
	tip = base + up * (tall * 1.95);
	col = Unl_Tint(DUNCE_CAP, 0);
	a = base + fwd * rad;
	ca = col * (0.86 + 0.14 * fwd_x);
	for (i = 1; i <= 32; i += 1)
	{
		t = (i / 32) * 6.2831853;
		edge = fwd * cos(t) + left * sin(t);
		b = base + edge * rad;
		cb = col * (0.86 + 0.14 * edge_x);
		R_BeginPolygon(inv_polymask ? inv_polyname : sh, DRAWFLAG_TWOSIDED);
		R_PolygonVertex(a, '0 0 0', ca, alpha);
		R_PolygonVertex(b, '0 0 0', cb, alpha);
		R_PolygonVertex(tip, '0 0 0', col, alpha);
		R_EndPolygon();
		a = b;
		ca = cb;
	}
};

// P2294: the crown at any base, axis and size (a Quake head, or knocked off on a crash). up is the crown's
// axis, fwd the body's facing across it; rad and tall are the stock 11 and 14 scaled. The shading stays
// world-fixed as before (the side facing +x is lit), so a stock body draws exactly what it did.
void(vector base, vector up, vector fwd, float rad, float tall, float hat, float alpha) Inv_CrownAt =
{
	local vector a, b, tip, colour, sz, left, da, db;
	local float i, t, u, band;
	if (hat == DUNCE_CAP)
	{
		Inv_DunceAt(base, up, fwd, rad, tall, alpha);
		return;
	}
	Inv_AuraPoly(1, base, up, fwd, rad, tall, hat);
	colour = Inv_Colour(hat - 1);
	if (!inv_hatok)
	{
		sz = drawgetimagesize("models/party_crown.png");
		inv_hatok = (sz_x > 0) ? 1 : -1;
		if (inv_hatok > 0)
			shaderforname(Inv_N("ftesurf/party_crown"),
				"{\n cull disable\n {\n map models/party_crown.png\n alphafunc GE128\n rgbgen vertex\n }\n}\n");
	}
	left = crossproduct(up, fwd);
	if (inv_hatok > 0)
	{
		for (i = 0; i < 32; i = i + 1)
		{
			t = (i / 32) * 6.2831853;
			u = ((i + 1) / 32) * 6.2831853;
			da = fwd * cos(t) + left * sin(t);
			db = fwd * cos(u) + left * sin(u);
			a = base + da * rad;
			b = base + db * rad;
			R_BeginPolygon(inv_polymask ? inv_polyname : Inv_N("ftesurf/party_crown"), DRAWFLAG_TWOSIDED);
			R_PolygonVertex(a, [i / 32, 1, 0], colour * (0.8 + 0.2 * da_x), alpha);
			R_PolygonVertex(b, [(i + 1) / 32, 1, 0], colour * (0.8 + 0.2 * db_x), alpha);
			R_PolygonVertex(b + up * tall, [(i + 1) / 32, 0, 0], colour * (0.8 + 0.2 * db_x), alpha);
			R_PolygonVertex(a + up * tall, [i / 32, 0, 0], colour * (0.8 + 0.2 * da_x), alpha);
			R_EndPolygon();
		}
		return;
	}
	band = tall * (6 / 14);
	for (i = 0; i < 16; i = i + 1)
	{
		t = (i / 16) * 6.2831853;
		u = ((i + 1) / 16) * 6.2831853;
		da = fwd * cos(t) + left * sin(t);
		db = fwd * cos(u) + left * sin(u);
		a = base + da * rad;
		b = base + db * rad;
		R_BeginPolygon(inv_polymask ? inv_polyname : "", DRAWFLAG_TWOSIDED);
		R_PolygonVertex(a, '0 0 0', colour * (0.8 + 0.2 * da_x), alpha);
		R_PolygonVertex(b, '0 0 0', colour * (0.8 + 0.2 * db_x), alpha);
		R_PolygonVertex(b + up * band, '0 0 0', colour * (0.8 + 0.2 * db_x), alpha);
		R_PolygonVertex(a + up * band, '0 0 0', colour * (0.8 + 0.2 * da_x), alpha);
		R_EndPolygon();
		if (i % 2) continue;
		// Eight paper points around an open cylindrical band, not one cone tip.
		a = a + up * band;
		db = fwd * cos(t + 0.78539816) + left * sin(t + 0.78539816);
		b = base + db * rad + up * band;
		tip = base + (fwd * cos(u) + left * sin(u)) * rad + up * tall;
		R_BeginPolygon(inv_polymask ? inv_polyname : "", DRAWFLAG_TWOSIDED);
		R_PolygonVertex(a, '0 0 0', colour * (0.8 + 0.2 * da_x), alpha);
		R_PolygonVertex(b, '0 0 0', colour * (0.8 + 0.2 * db_x), alpha);
		R_PolygonVertex(tip, '0 0 0', colour, alpha);
		R_EndPolygon();
	}
};

/*
  The paper crown: one cylinder, 32 sides, 11 around and 14 tall, wearing models/party_crown.png once
  around (512x128, its top row at the top), alpha-tested so it writes depth and sorts against itself.
  The texture is tinted by the chosen colour: paint it white/grey. Without the file, the old polygons.
*/
void(entity body, float hat, float duck) Inv_Hat =
{
	makevectors([0, body.angles_y, 0]);
	Inv_CrownAt(body.origin + [0, 0, duck ? 45 : 62], '0 0 1', v_forward, 11, 14, hat, 1);
};

// P1304: original low-poly Santa, one native mesh pass. All asset I/O and entity
// creation happens at setup; draw reuses the warmed entity for every wearer.
void() Inv_SantaLoad =
{
	inv_santa_ok = -1;
	if (!Snow_Exists("models/christmas/santa.iqm") || !Snow_Exists("models/christmas/santa.png")) return;
	shaderforname("models/christmas/santa", "{\nnopicmip\n{\nmap models/christmas/santa.png\nrgbgen lightingdiffuse\n}\n}\n");
	precache_model("models/christmas/santa.iqm");
	if (inv_santa_ent)
	if (strcmp(inv_santa_ent.classname, "inventory_santa")) inv_santa_ent = world;
	if (!inv_santa_ent) { inv_santa_ent = spawn(); inv_santa_ent.classname = "inventory_santa"; }
	setmodel(inv_santa_ent, "models/christmas/santa.iqm");
	inv_santa_ent.scale = 1;
	inv_santa_ent.colormod = '1 1 1';
	inv_santa_ent.effects = EF_NOSHADOW;
	inv_santa_ok = 1;
};

void(entity body, float duck) Inv_SantaHat =
{
	if (inv_santa_ok != 1 || !inv_santa_ent) return;
	if (strcmp(inv_santa_ent.classname, "inventory_santa")) return;
	inv_santa_ent.origin = body.origin + [0, 0, duck ? 45 : 62];
	inv_santa_ent.angles = [0, body.angles_y + 180, 0];   // P2287: the tip hangs toward the back
	inv_santa_ent.alpha = body.alpha > 0 ? body.alpha : 1;
	inv_santa_ent.renderflags = body.renderflags;
	addentity(inv_santa_ent);
	Inv_AuraPiece(inv_santa_ent);
};

// The preview queues its own wearer; nothing the 3D view left behind belongs in its pass.
void() Inv_GlowReset = { inv_glown = 0; inv_pieces = inv_polys = 0; inv_glowink = '0 0 0'; };

void(entity body, float outline, float hat, float duck, float santa) Inv_Draw =
{
	local float queued;
	queued = FALSE;
	if (!inv_glowok) if (outline || inv_glowink != '0 0 0') inv_glowok = Inv_GlowCan() ? 1 : -1;
	if (inv_glowink != '0 0 0')
	{	// P2797: a battle player's, whatever they wear
		Inv_GlowHalo(body, inv_glowink);
		if (inv_glowok > 0) if (inv_glown < INV_GLOWMAX) if (vlen(body.origin - getproperty(VF_ORIGIN)) < 1312)
		{
			inv_glowe[inv_glown] = body;
			inv_glowc[inv_glown] = inv_glowink;
			inv_glown = inv_glown + 1;
			queued = TRUE;
		}
	}
	else if (outline)
	{
		if (inv_glowok > 0)
		{
			if (inv_glown < INV_GLOWMAX)
			{
				inv_glowe[inv_glown] = body;
				inv_glowc[inv_glown] = INV_ICE;
				inv_glown = inv_glown + 1;
				queued = TRUE;
			}
			else
				Inv_Shells(body);       // past the queue: the old look rather than none
		}
		else
			Inv_Shells(body);
	}
	inv_aurarec = queued;	// P2522: not for a wearer drawn with the shells
	if (santa == 1) Inv_SantaHat(body, duck);
	else if ((hat >= 1 && hat <= 12) || hat == DUNCE_CAP)
		Inv_Hat(body, hat, duck);
	inv_aurarec = FALSE;
};
