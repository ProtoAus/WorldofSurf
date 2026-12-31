// The rocket launcher, client half (sv_rocket.qc, sh_rocket.qc). cl_rocket_style picks the look only:
// 0 Quake (id1 PAK0), 1 the Quake remaster (rerelease pak0: md5 models and sounds),
// 2 Team Fortress 2, 3 TF2's The Original. Read from the player's Steam games (engine fs_rocket_mount,
// fs_rocket_tf2_mount, asked for only when TF2's look is chosen). P2923: everyone has the launcher, so without
// Quake it is Half-Life 2's, which ships inside Counter-Strike: Source, Portal, TF2 and Garry's Mod too.
// Your own shots are drawn from your command stream (RL_PreMove) and your own blast's push is predicted
// on the command the server applies it; other players' rockets come from ENTWIRE_ROCKET.
#define RL_RING 1024
#define RL_STYLE_Q1 0
#define RL_STYLE_QR 1
#define RL_STYLE_TF 2
#define RL_STYLE_ORIGINAL 3
#define RL_STYLE_HL2 4                  // only as a stand-in, never a choice
#define RL_STYLE_BARE 5                 // no game at all: the trail, the blast, their light and our own sounds
#define RL_ORIGINAL_ROOT "models/weapons/c_models/c_bet_rocketlauncher/c_bet_rocketlauncher"
float(float st) RL_IsTF = { return st == RL_STYLE_TF || st == RL_STYLE_ORIGINAL; };
// Per command: its sequence, msec, attack, a predicted fire, angles. One declarator a line (float *a, *b is a float**).
float *rl_hseq;
float *rl_hms;
float *rl_hb0;
float *rl_hfire;
vector *rl_hang;
float *rl_hpost;                        // P2920: the command whose move left the body below (RL_PostMove)
float *rl_heye;
vector *rl_hmin;
vector *rl_hmax;
vector rl_bmin, rl_bmax;                // RL_Body: the hull and eye a command starts with
float rl_beye;
float rl_decided;                       // the newest command a fire was decided for
float rl_mountnext, rl_pfx, rl_pfxtf, rl_tfasked, rl_vmseen, rl_drawat;
float rl_fx_trailtf, rl_fx_boomtf, rl_fx_boomtfair;
float rl_fx_trail, rl_fx_boom;
float rl_fireat, rl_unechoed, rl_unechoedat;
string rl_vmodel;
entity rl_vm, rl_mis, rl_spr, rl_tracer;
.float rl_kind;                         // 1 own predicted, 2 the server's, 3 a blast
.float rl_fseq, rl_len, rl_sky, rl_t0, rl_state, rl_slot, rl_conf, rl_cseq, rl_cage, rl_done, rl_bflags;
.float rl_net, rl_netage, rl_netat, rl_bt, rl_style0;
.vector rl_start, rl_dir, rl_last, rl_boom;
.entity rl_mate;                        // an own rocket's server copy

void() RL_Register =
{
	registercvar("cl_rocket_style", "0", CVAR_ARCHIVE);
	registercvar("cl_rocket_predict", "1");
	registercommand("rocket"); registercommand("rl"); registercommand("rl_demo");
	rl_hseq = (float*)memalloc(RL_RING * 4);
	rl_hms = (float*)memalloc(RL_RING * 4);
	rl_hb0 = (float*)memalloc(RL_RING * 4);
	rl_hfire = (float*)memalloc(RL_RING * 4);
	rl_hang = (vector*)memalloc(RL_RING * 12);
	rl_hpost = (float*)memalloc(RL_RING * 4);
	rl_heye = (float*)memalloc(RL_RING * 4);
	rl_hmin = (vector*)memalloc(RL_RING * 12);
	rl_hmax = (vector*)memalloc(RL_RING * 12);
	rl_bmin = '-16 -16 0'; rl_bmax = '16 16 62';
	rl_decided = -1;
};

// Quake's particles as FTE's faithful set spells them (partcfgs/faithful.cfg, Quake's r_part.c ramps):
// the trail is ramp3 rising at 40, the blast 512 of ramp1 that speed up plus 512 of ramp2 that drag.
// Both Quake styles use the engine's round, alpha-masked classicparticle.
void(string n, string tex) RL_PartSet =
{
	localcmd(strcat("r_part ", n, "trail\n{\ntexture ", tex, "\ntcoords 0 0 16 16 32\nrotationstart 45\nstep 3\nscale 4\ndie 1.2\ndiesubrand 0.6\n",
		"rampmode absolute\nrampindexlist 109 107 6 5 4 3\nspawnorg 3\ngravity -40\n}\n"));
	localcmd(strcat("r_part ", n, "boom2\n{\ntexture ", tex, "\ntcoords 0 0 16 16 32\nrotationstart 45\ncount 512\nscale 4\nalphadelta 0\ndie 0.5333\n",
		"diesubrand 0.2667\nrampmode absolute\nrampindexlist 111 110 109 108 107 106 104 102\nrandomvel 256\ngravity 40\nfriction 1\nspawnorg 16\n}\n"));
	localcmd(strcat("r_part ", n, "boom\n{\ntexture ", tex, "\ntcoords 0 0 16 16 32\nrotationstart 45\ncount 512\nscale 4\ndie 0.8\ndiesubrand 0.4\nrandomvel 256\n",
		"rampmode absolute\nrampindexlist 111 109 107 105 103 101 99 97\ngravity 40\nfriction -4\nspawnorg 16\nassoc ", n, "boom2\n}\n"));
};

void() RL_Particles =
{
	if (rl_pfx) return;
	rl_pfx = TRUE;
	// renderer.c puts the disc in the top-left quadrant.
	shaderforname("wosrl_dot", "{\nprogram defaultsprite\nnomipmaps\nsurfaceparm nodlight\n{\nclampmap classicparticle\nrgbgen vertex\nalphagen vertex\nblendfunc blend\n}\n}\n");
	RL_PartSet("wosrl_q1", "wosrl_dot");
	rl_fx_trail = particleeffectnum("wosrl_q1trail");
	rl_fx_boom = particleeffectnum("wosrl_q1boom");
};

// Generated offline from TF2's particles/rockettrail.pcf and explosion.pcf (rockettrail, ExplosionCore_Wall,
// ExplosionCore_MidAir; not tools/pcf.py, which bakes map emitters for cl_emit.qc) and their VMTs and VTF sheets.
// An approximation of Source's operators: each emitter's own material and blend, colour/alpha/radius ramps sampled
// at 16 steps, lifetime, count (capped by max_particles), a trail's emission rate as its step, gravity, drag, spin,
// the first sheet sequence only; scale 4*sqrt(2)*radius (p_script.c draws a diamond of half-diagonal scale/4, so a
// Source square of that radius, upright at 45 degrees). The children's names are per root (dustup_2 is shared).
void() RL_TFDefs =
{
	localcmd("r_part wosrl_tf_rockettrail\n{\ntexture \"materials/effects/smoke/smokelit.vtf\"\nblend blendalpha\ntype normal\nscalefactor 1\ndie 1.2\ndiesubrand 0.4\nstep 6.67\nrampmode lerp\nramp 249 168 58 0.000 14.14\nramp 215 182 148 0.439 18.27\nramp 195 190 202 0.427 22.39\nramp 195 190 202 0.397 26.52\nramp 195 190 202 0.366 30.64\nramp 195 190 202 0.336 34.77\nramp 195 190 202 0.305 38.89\nramp 195 190 202 0.275 43.02\nramp 195 190 202 0.244 47.14\nramp 195 190 202 0.214 51.27\nramp 195 190 202 0.183 55.39\nramp 195 190 202 0.153 59.52\nramp 195 190 202 0.122 63.64\nramp 195 190 202 0.092 67.77\nramp 195 190 202 0.061 71.89\nramp 195 190 202 0.031 76.02\nramp 195 190 202 0.000 80.14\nscale 14.1425\ngravity -6\nspawnorg 1.2\nrandomvel 10\nrotationstart 0 45\ntexframe 1 0.001 0.002 0.249 0.498\ntexframe 1 0.251 0.002 0.499 0.498\ntexframe 1 0.501 0.002 0.749 0.498\ntexframe 1 0.751 0.002 0.999 0.498\ntexframe 1 0.001 0.502 0.249 0.998\ntexanim loop 3\nassoc wosrl_tf_rockettrail_burst\n}\n");
	localcmd("r_part wosrl_tf_rockettrail_burst\n{\ntexture \"materials/effects/brightglow_y.vtf\"\nblend add\ntype texturedspark\nscalefactor 1\ndie 0.2\nstep 7.81\nrampmode lerp\nramp 255 198 0 0.000 1.70\nramp 248 189 0 0.402 3.71\nramp 241 180 0 0.625 5.73\nramp 234 172 0 0.581 7.74\nramp 227 163 0 0.536 9.76\nramp 220 154 0 0.491 11.77\nramp 213 145 0 0.447 13.79\nramp 206 136 0 0.402 15.80\nramp 199 128 0 0.357 17.82\nramp 192 119 0 0.313 19.83\nramp 185 110 0 0.268 21.85\nramp 178 101 0 0.223 23.87\nramp 171 92 0 0.179 25.88\nramp 164 83 0 0.134 27.90\nramp 157 75 0 0.089 29.91\nramp 150 66 0 0.045 31.93\nramp 143 57 0 0.000 33.94\nscale 1.6971\ngravity -6\nspawnorg 0.1\nrandomvel 110\nrotationstart 45\nassoc wosrl_tf_rockettrail_fire\n}\n");
	localcmd("r_part wosrl_tf_rockettrail_fire\n{\ntexture \"materials/effects/brightglow_y.vtf\"\nblend add\ntype normal\nscalefactor 1\ndie 0.2\nstep 7.81\nrampmode lerp\nramp 255 201 0 0.000 84.86\nramp 244 191 0 0.157 64.48\nramp 232 180 0 0.244 55.75\nramp 221 170 0 0.227 49.00\nramp 209 160 0 0.209 43.28\nramp 198 150 0 0.192 38.22\nramp 186 140 0 0.174 33.63\nramp 175 129 0 0.157 29.40\nramp 164 119 0 0.139 25.46\nramp 152 109 0 0.122 21.75\nramp 141 98 0 0.105 18.23\nramp 129 88 0 0.087 14.88\nramp 118 78 0 0.070 11.68\nramp 106 68 0 0.052 8.60\nramp 95 58 0 0.035 5.63\nramp 83 47 0 0.017 2.77\nramp 72 37 0 0.000 0.00\nscale 84.855\ngravity -6\nspawnorg 2\nrandomvel 10\nrotationstart 45 405\n}\n");
	localcmd("r_part wosrl_tf_explosioncore_wall\n{\ncount 0\nassoc wosrl_tf_explosion_debris001\n}\n");
	localcmd("r_part wosrl_tf_explosion_debris001\n{\ntexture \"materials/effects/debris/debris_chunk.vtf\"\nblend blendalpha\ntype normal\nscalefactor 1\ndie 1.4\ndiesubrand 0.7\ncount 45\nrampmode lerp\nramp 255 129 0 1.000 15.56\nramp 213 110 4 1.000 15.56\nramp 171 92 9 1.000 15.56\nramp 129 73 13 1.000 15.56\nramp 87 55 18 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 0.833 15.56\nramp 53 40 21 0.625 15.56\nramp 53 40 21 0.417 15.56\nramp 53 40 21 0.208 15.56\nramp 53 40 21 0.000 15.56\nscale 15.5568\ngravity 900\nspawnorg 0\nrandomvel 920\nrotationstart 45 405\ntcoords 0.001 0.0078 0.124 0.9922 1\nassoc wosrl_tf_explosion_dustup\n}\n");
	localcmd("r_part wosrl_tf_explosion_dustup\n{\ntexture \"materials/effects/softglow_translucent.vtf\"\nblend blendalpha\ntype texturedspark\nscalefactor 1\ndie 0.3\ndiesubrand 0.3\ncount 30\nrampmode lerp\nramp 255 129 0 0.667 25.46\nramp 236 120 2 0.667 70.00\nramp 217 112 3 0.667 74.94\nramp 198 103 5 0.667 78.09\nramp 179 94 7 0.667 80.44\nramp 160 86 8 0.667 82.34\nramp 141 77 10 0.667 83.94\nramp 122 68 12 0.667 85.32\nramp 103 60 14 0.667 86.55\nramp 84 51 15 0.667 87.66\nramp 65 42 17 0.667 88.66\nramp 46 34 19 0.667 89.58\nramp 42 32 19 0.556 90.44\nramp 42 32 19 0.417 91.23\nramp 42 32 19 0.278 91.98\nramp 42 32 19 0.139 92.68\nramp 42 32 19 0.000 93.34\nscale 25.4565\nfriction 3.16\nspawnorg 0\nrandomvel 1220\nrotationstart 45 405\nrotationspeed 212\nassoc wosrl_tf_explosion_dustup_2\n}\n");
	localcmd("r_part wosrl_tf_explosion_dustup_2\n{\ntexture \"materials/effects/softglow_translucent.vtf\"\nblend blendalpha\ntype texturedspark\nscalefactor 1\ndie 0.6\ndiesubrand 0.6\ncount 4\nrampmode lerp\nramp 255 129 0 0.667 67.88\nramp 236 120 2 0.667 186.65\nramp 217 112 3 0.667 199.85\nramp 198 103 5 0.667 208.24\nramp 179 94 7 0.667 214.51\nramp 160 86 8 0.667 219.57\nramp 141 77 10 0.667 223.83\nramp 122 68 12 0.667 227.53\nramp 103 60 14 0.667 230.81\nramp 84 51 15 0.667 233.75\nramp 65 42 17 0.667 236.43\nramp 46 34 19 0.667 238.89\nramp 42 32 19 0.556 241.16\nramp 42 32 19 0.417 243.28\nramp 42 32 19 0.278 245.27\nramp 42 32 19 0.139 247.14\nramp 42 32 19 0.000 248.91\nscale 67.884\ngravity -550\nfriction 10.7\nspawnorg 0\nrandomvel 920\nrotationstart 45 405\nassoc wosrl_tf_explosion_coreflash\n}\n");
	localcmd("r_part wosrl_tf_explosion_coreflash\n{\ntexture \"materials/effects/softglow.vtf\"\nblend add\ntype texturedspark\nscalefactor 1\ndie 0.17\ndiesubrand 0.12\ncount 12\nrampmode lerp\nramp 232 86 0 1.000 110.31\nramp 228 83 1 1.000 303.31\nramp 223 80 2 1.000 324.76\nramp 219 78 4 1.000 338.39\nramp 214 75 5 1.000 348.58\nramp 210 73 6 1.000 356.80\nramp 205 70 8 1.000 363.73\nramp 201 68 9 1.000 369.74\nramp 196 65 10 1.000 375.06\nramp 192 63 11 1.000 379.84\nramp 187 60 12 1.000 384.19\nramp 183 58 14 1.000 388.19\nramp 182 57 14 0.833 391.89\nramp 182 57 14 0.625 395.34\nramp 182 57 14 0.417 398.56\nramp 182 57 14 0.208 401.60\nramp 182 57 14 0.000 404.48\nscale 110.311\nspawnorg 0\nrandomvel 1120\nrotationstart 45 405\nrotationspeed 212\nassoc wosrl_tf_explosion_floatieembers\n}\n");
	localcmd("r_part wosrl_tf_explosion_floatieembers\n{\ntexture \"materials/effects/brightglow_y.vtf\"\nblend add\ntype texturedspark\nscalefactor 1\ndie 2.5\ndiesubrand 1\ncount 24\nrampmode lerp\nramp 244 136 8 0.000 6.79\nramp 244 136 8 0.625 6.36\nramp 244 136 8 1.000 5.94\nramp 244 136 8 1.000 5.52\nramp 244 136 8 0.938 5.09\nramp 244 135 8 0.859 4.67\nramp 246 127 6 0.781 4.24\nramp 248 118 5 0.703 3.82\nramp 250 110 4 0.625 3.39\nramp 251 102 3 0.547 2.97\nramp 253 94 1 0.469 2.55\nramp 255 86 0 0.391 2.12\nramp 255 84 0 0.312 1.70\nramp 255 84 0 0.234 1.27\nramp 255 84 0 0.156 0.85\nramp 255 84 0 0.078 0.42\nramp 255 84 0 0.000 0.00\nscale 6.7884\ngravity -128\nfriction 15.32\nspawnorg 0\nrandomvel 2330\nrotationstart 45 405\nassoc wosrl_tf_explosion_smoke_1\n}\n");
	localcmd("r_part wosrl_tf_explosion_smoke_1\n{\ntexture \"materials/effects/smokelit2/smoke2lit.vtf\"\nblend blendalpha\ntype normal\nscalefactor 1\ndie 2\ndiesubrand 1.4\ncount 8\nrampmode lerp\nramp 104 72 50 0.000 45.26\nramp 99 73 56 0.069 137.94\nramp 95 75 62 0.139 161.11\nramp 90 77 69 0.208 177.27\nramp 86 79 75 0.277 190.08\nramp 82 80 80 0.347 200.86\nramp 82 80 80 0.416 210.27\nramp 82 80 80 0.486 218.66\nramp 82 80 80 0.555 226.28\nramp 82 80 80 0.486 233.28\nramp 82 80 80 0.416 239.76\nramp 82 80 80 0.347 245.82\nramp 82 80 80 0.277 251.52\nramp 82 80 80 0.208 256.90\nramp 82 80 80 0.139 262.01\nramp 82 80 80 0.069 266.88\nramp 82 80 80 0.000 271.54\nscale 45.256\ngravity -550\nfriction 15.32\nspawnorg 0\nrandomvel 2220\nrotationstart 10 80\ntcoords 0.0005 0.0039 0.1245 0.9961 1\nassoc wosrl_tf_explosion_flash_1\n}\n");
	localcmd("r_part wosrl_tf_explosion_flash_1\n{\ntexture \"materials/effects/brightglow_y.vtf\"\nblend add\ntype normal\nscalefactor 1\ndie 0.1\ncount 1\nrampmode lerp\nramp 238 206 161 0.831 39.60\nramp 239 201 151 0.831 428.01\nramp 240 196 141 0.831 557.48\nramp 241 190 131 0.831 652.39\nramp 242 185 121 0.831 730.11\nramp 243 179 111 0.831 797.11\nramp 244 174 101 0.831 856.66\nramp 244 168 91 0.831 910.64\nramp 245 163 80 0.831 960.28\nramp 246 157 70 0.831 1006.40\nramp 247 152 60 0.779 1049.62\nramp 248 146 50 0.650 1090.37\nramp 249 141 40 0.520 1129.01\nramp 249 135 30 0.390 1165.81\nramp 250 130 20 0.260 1200.99\nramp 251 124 10 0.130 1234.72\nramp 252 119 0 0.000 1267.17\nscale 39.599\nspawnorg 1\nrotationstart 45 405\nassoc wosrl_tf_explosion_flyingembers\n}\n");
	localcmd("r_part wosrl_tf_explosion_flyingembers\n{\ntexture \"materials/effects/circle2.vtf\"\nblend add\ntype texturedspark\nscalefactor 1\ndie 0.35\ndiesubrand 0.35\ncount 16\nrampmode lerp\nramp 244 162 8 0.000 12.73\nramp 244 162 8 0.089 11.93\nramp 244 162 8 0.179 11.14\nramp 244 162 8 0.268 10.34\nramp 244 162 8 0.357 9.55\nramp 244 160 8 0.446 8.75\nramp 246 147 6 0.536 7.96\nramp 248 135 5 0.625 7.16\nramp 250 123 4 0.714 6.36\nramp 251 111 3 0.703 5.57\nramp 253 99 1 0.670 4.77\nramp 255 86 0 0.614 3.98\nramp 255 84 0 0.500 3.18\nramp 255 84 0 0.375 2.39\nramp 255 84 0 0.250 1.59\nramp 255 84 0 0.125 0.80\nramp 255 84 0 0.000 0.00\nscale 12.7282\ngravity 500\nfriction 6.69\nspawnorg 0\nrandomvel 2200\nrotationstart 45 405\nassoc wosrl_tf_explosion_flashup\n}\n");
	localcmd("r_part wosrl_tf_explosion_flashup\n{\ntexture \"materials/effects/softglow.vtf\"\nblend add\ntype texturedspark\nscalefactor 1\ndie 0.2\ndiesubrand 0.2\ncount 30\nrampmode lerp\nramp 223 48 0 0.000 50.91\nramp 215 48 0 0.000 139.99\nramp 207 49 0 0.250 149.89\nramp 199 49 0 0.875 156.18\nramp 192 49 0 1.000 160.89\nramp 184 49 0 1.000 164.68\nramp 176 50 0 1.000 167.88\nramp 168 50 0 1.000 170.65\nramp 160 50 0 1.000 173.10\nramp 152 50 0 1.000 175.31\nramp 144 51 0 1.000 177.32\nramp 137 51 0 1.000 179.16\nramp 135 51 0 0.833 180.87\nramp 135 51 0 0.625 182.46\nramp 135 51 0 0.417 183.95\nramp 135 51 0 0.208 185.36\nramp 135 51 0 0.000 186.68\nscale 50.913\nfriction 3.16\nspawnorg 0\nrandomvel 920\nrotationstart 45 405\nrotationspeed 212\n}\n");
	localcmd("r_part wosrl_tf_explosioncore_midair\n{\ncount 0\nassoc wosrl_tf_ma_explosions_ma_coreflash\n}\n");
	localcmd("r_part wosrl_tf_ma_explosions_ma_coreflash\n{\ntexture \"materials/effects/softglow.vtf\"\nblend add\ntype texturedspark\nscalefactor 1\ndie 0.17\ndiesubrand 0.12\ncount 12\nrampmode lerp\nramp 232 86 0 1.000 110.31\nramp 228 83 1 1.000 303.31\nramp 223 80 2 1.000 324.76\nramp 219 78 4 1.000 338.39\nramp 214 75 5 1.000 348.58\nramp 210 73 6 1.000 356.80\nramp 205 70 8 1.000 363.73\nramp 201 68 9 1.000 369.74\nramp 196 65 10 1.000 375.06\nramp 192 63 11 1.000 379.84\nramp 187 60 12 1.000 384.19\nramp 183 58 14 1.000 388.19\nramp 182 57 14 0.833 391.89\nramp 182 57 14 0.625 395.34\nramp 182 57 14 0.417 398.56\nramp 182 57 14 0.208 401.60\nramp 182 57 14 0.000 404.48\nscale 110.311\nspawnorg 0\nrandomvel 1120\nrotationstart 45 405\nrotationspeed 212\nassoc wosrl_tf_ma_explosions_ma_dustup\n}\n");
	localcmd("r_part wosrl_tf_ma_explosions_ma_dustup\n{\ntexture \"materials/effects/softglow_translucent.vtf\"\nblend blendalpha\ntype texturedspark\nscalefactor 1\ndie 0.3\ndiesubrand 0.3\ncount 24\nrampmode lerp\nramp 255 129 0 0.667 25.46\nramp 236 120 2 0.667 70.00\nramp 217 112 3 0.667 74.94\nramp 198 103 5 0.667 78.09\nramp 179 94 7 0.667 80.44\nramp 160 86 8 0.667 82.34\nramp 141 77 10 0.667 83.94\nramp 122 68 12 0.667 85.32\nramp 103 60 14 0.667 86.55\nramp 84 51 15 0.667 87.66\nramp 65 42 17 0.667 88.66\nramp 46 34 19 0.667 89.58\nramp 42 32 19 0.556 90.44\nramp 42 32 19 0.417 91.23\nramp 42 32 19 0.278 91.98\nramp 42 32 19 0.139 92.68\nramp 42 32 19 0.000 93.34\nscale 25.4565\nfriction 3.16\nspawnorg 0\nrandomvel 1220\nrotationstart 45 405\nrotationspeed 212\nassoc wosrl_tf_ma_explosion_dustup_2\n}\n");
	localcmd("r_part wosrl_tf_ma_explosion_dustup_2\n{\ntexture \"materials/effects/softglow_translucent.vtf\"\nblend blendalpha\ntype texturedspark\nscalefactor 1\ndie 0.6\ndiesubrand 0.6\ncount 4\nrampmode lerp\nramp 255 129 0 0.667 67.88\nramp 236 120 2 0.667 186.65\nramp 217 112 3 0.667 199.85\nramp 198 103 5 0.667 208.24\nramp 179 94 7 0.667 214.51\nramp 160 86 8 0.667 219.57\nramp 141 77 10 0.667 223.83\nramp 122 68 12 0.667 227.53\nramp 103 60 14 0.667 230.81\nramp 84 51 15 0.667 233.75\nramp 65 42 17 0.667 236.43\nramp 46 34 19 0.667 238.89\nramp 42 32 19 0.556 241.16\nramp 42 32 19 0.417 243.28\nramp 42 32 19 0.278 245.27\nramp 42 32 19 0.139 247.14\nramp 42 32 19 0.000 248.91\nscale 67.884\ngravity -550\nfriction 10.7\nspawnorg 0\nrandomvel 920\nrotationstart 45 405\nassoc wosrl_tf_ma_explosions_ma_flash_1\n}\n");
	localcmd("r_part wosrl_tf_ma_explosions_ma_flash_1\n{\ntexture \"materials/effects/brightglow_y.vtf\"\nblend add\ntype normal\nscalefactor 1\ndie 0.1\ncount 1\nrampmode lerp\nramp 238 206 161 0.831 39.60\nramp 239 201 151 0.831 428.01\nramp 240 196 141 0.831 557.48\nramp 241 190 131 0.831 652.39\nramp 242 185 121 0.831 730.11\nramp 243 179 111 0.831 797.11\nramp 244 174 101 0.831 856.66\nramp 244 168 91 0.831 910.64\nramp 245 163 80 0.831 960.28\nramp 246 157 70 0.831 1006.40\nramp 247 152 60 0.779 1049.62\nramp 248 146 50 0.650 1090.37\nramp 249 141 40 0.520 1129.01\nramp 249 135 30 0.390 1165.81\nramp 250 130 20 0.260 1200.99\nramp 251 124 10 0.130 1234.72\nramp 252 119 0 0.000 1267.17\nscale 39.599\nspawnorg 1\nrotationstart 45 405\nassoc wosrl_tf_ma_explosions_ma_flashup\n}\n");
	localcmd("r_part wosrl_tf_ma_explosions_ma_flashup\n{\ntexture \"materials/effects/softglow.vtf\"\nblend add\ntype texturedspark\nscalefactor 1\ndie 0.2\ndiesubrand 0.2\ncount 30\nrampmode lerp\nramp 223 48 0 0.000 50.91\nramp 215 48 0 0.000 139.99\nramp 207 49 0 0.250 149.89\nramp 199 49 0 0.875 156.18\nramp 192 49 0 1.000 160.89\nramp 184 49 0 1.000 164.68\nramp 176 50 0 1.000 167.88\nramp 168 50 0 1.000 170.65\nramp 160 50 0 1.000 173.10\nramp 152 50 0 1.000 175.31\nramp 144 51 0 1.000 177.32\nramp 137 51 0 1.000 179.16\nramp 135 51 0 0.833 180.87\nramp 135 51 0 0.625 182.46\nramp 135 51 0 0.417 183.95\nramp 135 51 0 0.208 185.36\nramp 135 51 0 0.000 186.68\nscale 50.913\nfriction 3.16\nspawnorg 0\nrandomvel 920\nrotationstart 45 405\nrotationspeed 212\nassoc wosrl_tf_ma_explosions_ma_floatieembers\n}\n");
	localcmd("r_part wosrl_tf_ma_explosions_ma_floatieembers\n{\ntexture \"materials/effects/brightglow_y.vtf\"\nblend add\ntype texturedspark\nscalefactor 1\ndie 2.5\ndiesubrand 1\ncount 24\nrampmode lerp\nramp 244 136 8 0.000 6.79\nramp 244 136 8 0.625 6.36\nramp 244 136 8 1.000 5.94\nramp 244 136 8 1.000 5.52\nramp 244 136 8 0.938 5.09\nramp 244 135 8 0.859 4.67\nramp 246 127 6 0.781 4.24\nramp 248 118 5 0.703 3.82\nramp 250 110 4 0.625 3.39\nramp 251 102 3 0.547 2.97\nramp 253 94 1 0.469 2.55\nramp 255 86 0 0.391 2.12\nramp 255 84 0 0.312 1.70\nramp 255 84 0 0.234 1.27\nramp 255 84 0 0.156 0.85\nramp 255 84 0 0.078 0.42\nramp 255 84 0 0.000 0.00\nscale 6.7884\ngravity -128\nfriction 15.32\nspawnorg 0\nrandomvel 1330\nrotationstart 45 405\nassoc wosrl_tf_ma_explosions_ma_flyingembers\n}\n");
	localcmd("r_part wosrl_tf_ma_explosions_ma_flyingembers\n{\ntexture \"materials/effects/circle2.vtf\"\nblend add\ntype texturedspark\nscalefactor 1\ndie 0.35\ndiesubrand 0.35\ncount 16\nrampmode lerp\nramp 244 162 8 0.000 12.73\nramp 244 162 8 0.089 11.93\nramp 244 162 8 0.179 11.14\nramp 244 162 8 0.268 10.34\nramp 244 162 8 0.357 9.55\nramp 244 160 8 0.446 8.75\nramp 246 147 6 0.536 7.96\nramp 248 135 5 0.625 7.16\nramp 250 123 4 0.714 6.36\nramp 251 111 3 0.703 5.57\nramp 253 99 1 0.670 4.77\nramp 255 86 0 0.614 3.98\nramp 255 84 0 0.500 3.18\nramp 255 84 0 0.375 2.39\nramp 255 84 0 0.250 1.59\nramp 255 84 0 0.125 0.80\nramp 255 84 0 0.000 0.00\nscale 12.7282\ngravity 500\nfriction 6.69\nspawnorg 0\nrandomvel 1500\nrotationstart 45 405\nassoc wosrl_tf_ma_explosions_ma_smoke_1\n}\n");
	localcmd("r_part wosrl_tf_ma_explosions_ma_smoke_1\n{\ntexture \"materials/effects/smokelit2/smoke2lit.vtf\"\nblend blendalpha\ntype normal\nscalefactor 1\ndie 2\ndiesubrand 1.4\ncount 8\nrampmode lerp\nramp 104 72 50 0.000 45.26\nramp 99 73 56 0.069 137.94\nramp 95 75 62 0.139 161.11\nramp 90 77 69 0.208 177.27\nramp 86 79 75 0.277 190.08\nramp 82 80 80 0.347 200.86\nramp 82 80 80 0.416 210.27\nramp 82 80 80 0.486 218.66\nramp 82 80 80 0.555 226.28\nramp 82 80 80 0.486 233.28\nramp 82 80 80 0.416 239.76\nramp 82 80 80 0.347 245.82\nramp 82 80 80 0.277 251.52\nramp 82 80 80 0.208 256.90\nramp 82 80 80 0.139 262.01\nramp 82 80 80 0.069 266.88\nramp 82 80 80 0.000 271.54\nscale 45.256\ngravity -550\nfriction 15.32\nspawnorg 0\nrandomvel 1220\nrotationstart 10 80\ntcoords 0.0005 0.0039 0.1245 0.9961 1\nassoc wosrl_tf_ma_explosions_ma_debris001\n}\n");
	localcmd("r_part wosrl_tf_ma_explosions_ma_debris001\n{\ntexture \"materials/effects/debris/debris_chunk.vtf\"\nblend blendalpha\ntype normal\nscalefactor 1\ndie 1.3\ndiesubrand 0.6\ncount 45\nrampmode lerp\nramp 255 129 0 1.000 15.56\nramp 213 110 4 1.000 15.56\nramp 171 92 9 1.000 15.56\nramp 129 73 13 1.000 15.56\nramp 87 55 18 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 1.000 15.56\nramp 53 40 21 0.833 15.56\nramp 53 40 21 0.625 15.56\nramp 53 40 21 0.417 15.56\nramp 53 40 21 0.208 15.56\nramp 53 40 21 0.000 15.56\nscale 15.5568\ngravity 900\nfriction 2.34\nspawnorg 0\nrandomvel 920\nrotationstart 45 405\nrotationspeed 50 500\ntcoords 0.001 0.0078 0.124 0.9922 1\nassoc wosrl_tf_ma_airburst_shockwave\n}\n");
	localcmd("r_part wosrl_tf_ma_airburst_shockwave\n{\ncount 0\nassoc wosrl_tf_ma_airburst_shockwave_d\n}\n");
	localcmd("r_part wosrl_tf_ma_airburst_shockwave_d\n{\ncount 0\n}\n");
};

void() RL_ParticlesTF =
{
	if (rl_pfxtf) return;
	rl_pfxtf = TRUE;
	RL_TFDefs();
	rl_fx_trailtf = particleeffectnum("wosrl_tf_rockettrail");
	rl_fx_boomtf = particleeffectnum("wosrl_tf_explosioncore_wall");
	rl_fx_boomtfair = particleeffectnum("wosrl_tf_explosioncore_midair");
};

// A map load's particle reset can drop them (cl_emit.qc's essay): define them again.
float rl_warmed;                        // RL_Warm's look + 1 on this map
float rl_hl2;                           // 0 not looked for on this map, 1 here, -1 not
void() RL_WorldLoaded = { rl_pfx = rl_pfxtf = rl_warmed = rl_hl2 = FALSE; };
float() RL_HL2 =
{
	if (!rl_hl2) rl_hl2 = (WP_PortalAssets("models/weapons/v_rpg") && WP_PortalAssets("models/weapons/w_missile_launch")) ? 1 : -1;
	return (rl_hl2 == 1);
};

// Whether this client's engine has the mounts. The type flag (8, an engine cvar), not a nonzero type: cvar() on an
// engine without it creates the name, and every later test would then ask that engine to mount.
float() RL_Engine = { return ((cvar_type("fs_rocket_assets") & 8) != 0); };

// The look to draw: the asked one when its game is mounted, else any mounted one; -1 until the mount has answered.
float() RL_Style =
{
	local float want, have;
	want = cvar("cl_rocket_style");
	have = RL_Engine() ? cvar("fs_rocket_assets") : -1;
	if (!have) return -1;
	if (have < 0) return RL_HL2() ? RL_STYLE_HL2 : RL_STYLE_BARE;      // (-1 & 4 is 4)
	if (want == RL_STYLE_QR && (have & 2)) return RL_STYLE_QR;
	if (RL_IsTF(want) && (have & 4)) return want;
	if (have & 1) return RL_STYLE_Q1;
	if (have & 2) return RL_STYLE_QR;
	return RL_STYLE_TF;
};

// Ask the engine for the files once a rocket is in play (no-op on an engine without the command).
void() RL_Mount =
{
	if (!RL_Engine()) return;
	if (cvar("fs_rocket_assets") == 0) rl_tfasked = FALSE;     // a searchpath rebuild forgot every session mount
	if (cvar("fs_rocket_assets") == 0 && cltime >= rl_mountnext)
	{
		rl_mountnext = cltime + 5;
		localcmd("fs_rocket_mount\n");
	}
	if (RL_IsTF(cvar("cl_rocket_style")) && !rl_tfasked)
	{	// TF2's packs only for its look (a large pack directory); after the Quake mount in the buffer
		rl_tfasked = TRUE;
		localcmd("fs_rocket_tf2_mount\n");
	}
};

// Third person needs the pickup/world mesh, not the first-person arms. The
// remaster also includes g_rock2.mdl; its gun.md5 is a detached player part.
float() RL_HeldModel =
{
	local float st;
	RL_Mount();
	st = RL_Style();
	if (st < 0 || st == RL_STYLE_BARE) return 0;
	if (st == RL_STYLE_HL2) return RM_WorldModel(RM_ROCKET + st, "models/weapons/w_rocket_launcher", 0, "");
	if (st == RL_STYLE_ORIGINAL) return RM_WorldModel(RM_ROCKET + st, RL_ORIGINAL_ROOT, 0, "");
	if (st == RL_STYLE_TF) return RM_WorldModel(RM_ROCKET + st, "models/weapons/w_models/w_rocketlauncher", 0, "");
	return RM_WorldModel(RM_ROCKET + st, st == RL_STYLE_QR ? "progs/wos_rl/qr/g_rock2" : "progs/wos_rl/q1/g_rock2", 0, "");
};

string(float st) RL_ViewModel =
{
	if (st == RL_STYLE_ORIGINAL) return strcat(RL_ORIGINAL_ROOT, ".mdl");
	if (st == RL_STYLE_TF) return "models/weapons/v_models/v_rocketlauncher_soldier.mdl";
	if (st == RL_STYLE_QR) return "models/wos_quake/rl_v_rock2.md5";
	if (st == RL_STYLE_Q1) return "progs/wos_rl/q1/v_rock2.mdl";
	if (st == RL_STYLE_HL2) return "models/weapons/v_rpg.mdl";
	return "";
};
string(float st) RL_MissileModel =
{
	if (RL_IsTF(st)) return "models/weapons/w_models/w_rocket.mdl";
	if (st == RL_STYLE_QR) return "models/wos_quake/rl_missile.md5";
	if (st == RL_STYLE_Q1) return "progs/wos_rl/q1/missile.mdl";
	if (st == RL_STYLE_HL2) return "models/weapons/w_missile_launch.mdl";
	return "";
};
string(float st) RL_Sprite = { return (st > RL_STYLE_QR) ? "" : (st == RL_STYLE_QR) ? "progs/wos_rl/qr/s_explod.spr" : "progs/wos_rl/q1/s_explod.spr"; };
// TF2: Weapon_RPG.Single and BaseExplosionEffect.Sound's rndwave (game_sounds_weapons.txt).
string(float st) RL_FireSound =
{
	if (st == RL_STYLE_ORIGINAL) return "weapons/quake_rpg_fire_remastered.wav";
	if (st == RL_STYLE_TF) return "weapons/rocket_shoot.wav";
	if (st == RL_STYLE_HL2) return "weapons/rpg/rocketfire1.wav";
	if (st == RL_STYLE_BARE) return "ragman/ball_fire_big.wav";
	return (st == RL_STYLE_QR) ? "wos_rl/qr/sgun1.wav" : "wos_rl/q1/sgun1.wav";
};
string(float st) RL_BoomSound =
{
	if (st == RL_STYLE_ORIGINAL) return "weapons/quake_explosion_remastered.wav";
	if (st == RL_STYLE_TF) return sprintf("weapons/explode%g.wav", 1 + floor(random() * 2.999));
	if (st == RL_STYLE_HL2) return sprintf("weapons/explode%g.wav", 3 + floor(random() * 2.999));
	if (st == RL_STYLE_BARE) return "ragman/impact2_big.wav";
	return (st == RL_STYLE_QR) ? "wos_rl/qr/r_exp3.wav" : "wos_rl/q1/r_exp3.wav";
};

float() RL_TFMap = { return (serverkey(RK_TFKEY) == "1"); };     // P2916: a rocket jump map (sh_rocket.qc RK_KnockTF)

// P2916: with the launcher out from the start there, unless a weapon was picked on this map. Asked for up to five
// times: the first can meet a body that is not in the game yet.
float rl_autoat, rl_autotries;
void() RL_AutoEquip =
{
	if (wp_explicitchoice || rl_autotries >= 5 || time < rl_autoat || !RL_TFMap()) return;
	if (strcmp(serverkey("*vmsetup"), "1") || !LT_StatsAreMine() || getstatf(STAT_HEALTH) <= 0 || Spec_Active()) return;
	wp_restoreknife = FALSE;
	if (getstatf(STAT_ACTIVEWEAPON) == FS_WEAPON_ROCKET) { rl_autotries = 5; RL_Mount(); return; }
	rl_autotries += 1;
	rl_autoat = time + 1;
	localcmd("cmd weapon 7\n");
};

// Whether this client's own blast moves it (sv_rocket.qc SV_RocketMoves, from what the stats carry).
float() RL_SelfMoves =
{
	if (getstatf(STAT_FS_MOVETYPE) != MOVETYPE_WALK || getstatf(STAT_FS_SPEC) || isdemo()) return FALSE;
	if (RL_TFMap()) return TRUE;
	return !FS_RunProtected(getstatf(STAT_FS_TIMERSTATE), getstatf(STAT_FS_TIMERFLAGS));
};

// The msec of the commands from a back to b - 1, or -1 when the ring no longer holds one of them.
float(float a, float b) RL_Span =
{
	local float s, k, h;
	s = 0;
	if (b - a > RL_RING - 64) return -1;
	for (k = a; k < b; k += 1)
	{
		h = k & (RL_RING - 1);
		if (rl_hseq[h] != k) return -1;
		s += rl_hms[h];
	}
	return s;
};

// An own rocket's age at the start of command seq, cached so a replay walks only the commands between.
float(entity r, float seq) RL_Age =
{
	local float d;
	if (seq <= r.rl_fseq) return 0;
	if (r.rl_cseq > seq && r.rl_cseq - seq < 256)
	{	// a replay that starts again behind the cache
		d = RL_Span(seq, r.rl_cseq);
		if (d >= 0) { r.rl_cage -= d; r.rl_cseq = seq; return r.rl_cage; }
	}
	if (r.rl_cseq < r.rl_fseq || r.rl_cseq > seq) { r.rl_cseq = r.rl_fseq; r.rl_cage = 0; }
	d = RL_Span(r.rl_cseq, seq);
	if (d < 0) { r.rl_cseq = r.rl_fseq; r.rl_cage = 0; return -1; }
	r.rl_cage += d;
	r.rl_cseq = seq;
	return r.rl_cage;
};

// ms of commands since the last fire at or before seq - 1 (RK_REFIRE once it is that old).
float(float seq) RL_Since =
{
	local float s, k, h;
	s = 0;
	for (k = seq - 1; k > seq - RL_RING + 64; k -= 1)
	{
		h = k & (RL_RING - 1);
		if (rl_hseq[h] != k) return RK_REFIRE;
		s += rl_hms[h];                 // the fire command's own msec counts (SV_RocketCommand)
		if (rl_hfire[h] || s >= RK_REFIRE) return s;
	}
	return RK_REFIRE;
};

entity(float fseq) RL_Own =
{
	local entity r;
	for (r = find(world, classname, "rl_own"); r; r = find(r, classname, "rl_own"))
		if (r.rl_fseq == fseq) return r;
	return world;
};

void(vector start, vector dir) RL_FireFX;

// P2920: the body each command's move leaves (cl_triggers.qc CSQC_PredictPlayerMove, every replay). The server's
// shot and blast read the hull and eye the command before left (sv_user.c copies both from the mover); the last
// message's eye height and the last replay's hull were a crouch's few commands off.
void(float seq) RL_PostMove =
{
	local float h;
	h = seq & (RL_RING - 1);
	rl_hpost[h] = seq;
	rl_hmin[h] = predmove_mins;
	rl_hmax[h] = predmove_maxs;
	rl_heye[h] = predmove_viewheight;
};
void(float seq) RL_Body =
{
	local float h;
	h = (seq - 1) & (RL_RING - 1);
	rl_beye = 0;
	if (rl_hpost[h] == seq - 1)
	if (rl_hmax[h] != '0 0 0') { rl_bmin = rl_hmin[h]; rl_bmax = rl_hmax[h]; rl_beye = rl_heye[h]; }
	if (rl_beye <= 0) rl_beye = getstatf(STAT_VIEWHEIGHT);
};

// The flight to the world from a body at org and the command's angles (sv_rocket.qc SV_RocketFire).
void(entity r, vector org, vector ang) RL_Aim =
{
	local vector eye;
	eye = org + [0, 0, rl_beye];
	r.rl_start = RK_Start(eye, ang);
	r.rl_dir = v_forward;
	if (!rl_tracer) { rl_tracer = spawn(); rl_tracer.hitcontentsmaski = RK_MASK; }
	other = world;              // the world alone: client-side brush entities can be solid where the server's are not
	traceline(r.rl_start, r.rl_start + r.rl_dir * RK_LIFE, MOVE_OTHERONLY, rl_tracer);
	r.rl_len = trace_fraction * RK_LIFE;
	r.rl_sky = (trace_fraction >= 1) ? -1 : Decal_TraceSky();
	if (cvar("developer") >= 3) print(sprintf("rocket: aim hit %v ent %g (%s) surface '%s' solid %g\n", trace_endpos, num_for_edict(trace_ent), trace_ent.classname, trace_surfacename, trace_ent.solid));
};

// CSQC_PredictPlayerPreMove (cl_warpop.qc), every replay of every unacknowledged command: the fires
// as sv_rocket.qc picks them, and an own blast's push on the command the server gives it.
void(float seq, float seconds, float offset) RL_PreMove =
{
	local float h, fire, age, prev;
	local vector oa, om, kb, feet, boom;
	local float ob, ot, oi;
	local entity r;
	if (offset != 0 || !rl_hseq) return;
	if (seq < rl_decided - 4096) rl_decided = seq - 1;     // a new connection numbers its commands from 0
	h = seq & (RL_RING - 1);
	if (seq < clientcommandframe)
	{	// the command as it was sent, kept until the ring wraps
		oa = input_angles; om = input_movevalues; ob = input_buttons; ot = input_timelength; oi = input_impulse;
		if (getinputstate(seq))
		{
			rl_hseq[h] = seq;
			rl_hms[h] = rint(input_timelength * 1000);
			rl_hb0[h] = input_buttons & 1;
			rl_hang[h] = input_angles;
			if (seq > rl_decided) rl_hfire[h] = 0;
		}
		input_angles = oa; input_movevalues = om; input_buttons = ob; input_timelength = ot; input_impulse = oi;
	}
	if (rl_hseq[h] != seq) return;
	RL_Body(seq);
	if (seq > rl_decided && seq < clientcommandframe)
	{
		rl_decided = seq;
		fire = (getstatf(STAT_ACTIVEWEAPON) == FS_WEAPON_ROCKET && rl_hb0[h] && RL_Since(seq) >= RK_REFIRE && !Spec_Active() &&
		        (getstatf(STAT_FS_MOVETYPE) == MOVETYPE_WALK || getstatf(STAT_FS_MOVETYPE) == MOVETYPE_NOCLIP));
		if (fire) rl_hfire[h] = 1;
		if (fire) if (!RL_Own(seq))      // P2920: a local game's server can answer first (RL_Net adopted it): a second copy pushed twice
		{
			r = spawn();
			r.classname = "rl_own";
			r.rl_kind = 1;
			r.rl_fseq = seq;
			r.rl_t0 = cltime;
			r.rl_state = RK_FLY;
			RL_Aim(r, predinput_origin, rl_hang[h]);
			r.rl_last = r.rl_start;
			r.rl_cseq = seq; r.rl_cage = 0;
			RL_FireFX(r.rl_start, r.rl_dir);
			if (cvar("developer") >= 2) print(sprintf("rocket: predicted fire cmd %g len %.1f from %v eye %g\n", seq, r.rl_len, r.rl_start, rl_beye));
		}
	}
	for (r = find(world, classname, "rl_own"); r; r = find(r, classname, "rl_own"))
	{
		if (r.rl_fseq == seq) { if (!r.rl_conf) RL_Aim(r, predinput_origin, rl_hang[h]); r.rl_cseq = seq; r.rl_cage = 0; continue; }
		if (r.rl_fseq > seq || r.rl_sky || !cvar("cl_rocket_predict")) continue;
		if (r.rl_mate) if (r.rl_mate.rl_state != RK_FLY) if (r.rl_mate.rl_bflags & RK_BOOM_DIRECT) continue;    // it met a body first
		age = RL_Age(r, seq);
		if (age < r.rl_len) continue;
		prev = rl_hms[(seq - 1) & (RL_RING - 1)];
		if (age - prev >= r.rl_len) continue;          // its blast was an earlier command
		if (!RL_SelfMoves()) continue;
		feet = predinput_origin + [0, 0, rl_bmin_z];
		boom = r.rl_start + r.rl_dir * r.rl_len;     // the damage at the touch; only the drawing is 8 back
		other = world;
		if (!RK_Sees(boom, feet, world, MOVE_OTHERONLY)) continue;
		if (RL_TFMap())
		{	// as SV_RocketGround asks
			other = world;
			tracebox(predinput_origin, rl_bmin, rl_bmax, predinput_origin - '0 0 2', MOVE_OTHERONLY, world);
			kb = RK_KnockTF(boom, feet, (rl_bmax_z - rl_bmin_z) < 60,
			                (predinput_onground || (trace_fraction < 1 && trace_plane_normal_z >= PM_STANDABLE)));
		}
		else kb = RK_Knock(boom, feet, TRUE, (rl_bmax_z - rl_bmin_z) < 60);
		if (kb == '0 0 0') continue;
		predinput_apply = predinput_apply | WOP_BODY;
		predinput_velocity = predinput_velocity + kb;
		if (kb_z > 0) { other = world; tracebox(predinput_origin, rl_bmin, rl_bmax, predinput_origin - '0 0 2', MOVE_OTHERONLY, world); }
		if (kb_z > 0 && (predinput_onground || (trace_fraction < 1 && trace_plane_normal_z >= PM_STANDABLE)))
		{	// sv_rocket.qc SV_RocketKick's lift
			predinput_onground = 0;
			predinput_origin = predinput_origin + '0 0 1';
		}
		PE_Note(sprintf("rocket blast on command %g: %v", seq, kb));
		if (cvar("developer") >= 2) print(sprintf("rocket: predicted blast cmd %g push %v\n", seq, kb));
	}
};

// ---- presentation ----------------------------------------------------------------------------------

// EF_MUZZLEFLASH: a light 16 up and 18 forward of a Quake origin (the rocket's start + 10), 200 + rand&31, 0.1 s.
void(vector pos) RL_Flash =
{
	local entity f;
	f = spawn();
	f.classname = "rl_flash";
	f.rl_kind = 4;
	f.rl_boom = pos;
	f.rl_t0 = cltime;
	f.rl_len = 200 + random() * 31;
};

void(vector start, vector dir) RL_FireFX =
{
	local float st;
	st = RL_Style();
	rl_fireat = cltime;
	rl_unechoed += 1;
	rl_unechoedat = cltime;
	RL_Flash(start + dir * 10);
	if (st < 0) return;
	if (cvar("cl_weapon_sfx") > 0) pointsound(start, RL_FireSound(st), bound(0, cvar("cl_weapon_sfx"), 1), ATTN_NORM);
};

// A blast: the particles and sound once, then the sprite and light while it lasts (RL_Draw3D).
void(vector pos, float st, float flags) RL_Boom =
{
	local entity b;
	if (st < 0) return;
	RL_Particles();
	b = spawn();
	b.classname = "rl_boom";
	b.rl_kind = 3;
	b.rl_boom = pos;
	b.rl_t0 = cltime;
	b.rl_style0 = st;
	if (RL_IsTF(st))
	{	// TF2's: ExplosionCore_MidAir on a player or in the air, else _Wall; no sprite, no light
		RL_ParticlesTF();
		pointparticles((flags & RK_BOOM_DIRECT) ? rl_fx_boomtfair : rl_fx_boomtf, pos, '0 0 0', 1);
	}
	else pointparticles(rl_fx_boom, pos, '0 0 0', 1);
	pointsound(pos, RL_BoomSound(st), 1, ATTN_NORM);
};

void(entity r, vector pos, float st) RL_DrawMissile =
{
	local vector mz;
	local float gone;
	if (st < 0) return;
	gone = vlen(pos - r.rl_start);
	if (RL_IsTF(st)) RL_ParticlesTF();
	else RL_Particles();
	if (RL_IsTF(st) && r.rl_kind != 5 && r.rl_len > 0)
	{	// drawn from TF2's muzzle (23.5 forward, 12 right, 3 down of the eye) on a
		// straight line to where the real flight ends, as TF2 aims it; the flight and its push stay Quake's
		vectorvectors(r.rl_dir);
		mz = v_forward * 15.5 + v_right * (st == RL_STYLE_ORIGINAL ? 0 : 12) + '0 0 3';     // RK_Start is already 8 forward and 6 down
		if (r.rl_last == r.rl_start) r.rl_last = r.rl_start + mz;
		pos = pos + mz * (1 - bound(0, gone / r.rl_len, 1));
	}
	if (!rl_mis) rl_mis = spawn();
	rl_mis.modelindex = 0;
	if (st != RL_STYLE_BARE) setmodel(rl_mis, RL_MissileModel(st));
	rl_mis.origin = pos;
	rl_mis.angles = vectoangles(r.rl_dir);
	rl_mis.frame = rl_mis.frame2 = 0;
	rl_mis.lerpfrac = 0;
	rl_mis.frame1time = rl_mis.frame2time = 0;
	rl_mis.renderflags = 0;
	rl_mis.effects = 0;
	rl_mis.alpha = 1;
	rl_mis.scale = 1;
	// TF2 hides the rocket's model for the first 0.2 s (it starts beside the eye)
	if (rl_mis.modelindex) if (!RL_IsTF(st) || r.rl_kind == 5 || gone >= 0.2 * RK_SPEED) addentity(rl_mis);
	if (vlen(pos - r.rl_last) > 0)
		trailparticles(RL_IsTF(st) ? rl_fx_trailtf : rl_fx_trail, r, r.rl_last, pos);
	r.rl_last = pos;
	// EF_ROCKET's light, FTE's r_rocketlight_colour; the remaster's lights cast shadows. TF2's rocket has none.
	if (!RL_IsTF(st))
		dynamiclight_add(pos, 200, '2 1 0.25', 0, "", st == RL_STYLE_QR ? 0 : PFLAGS_NOSHADOW);
};

// Load a look's rocket, blast sprite and sounds when it can first be drawn, not at the first shot: their pictures
// upload on a worker, and the first blast of a map drew the sprite as the missing-texture checker.
void(float st) RL_Warm =
{
	rl_warmed = st + 1;
	if (st != RL_STYLE_BARE) precache_model(RL_MissileModel(st));
	if (strcmp(RL_Sprite(st), "")) precache_model(RL_Sprite(st));
	precache_sound(RL_FireSound(st));
	precache_sound(RL_BoomSound(st));
};

void() RL_WarmNow =                     // P2921: behind the loading screen
{
	local float st;
	st = RL_Style();
	if (st >= 0 && st + 1 != rl_warmed) RL_Warm(st);
};

void() RL_Draw3D =
{
	local entity r, nx;
	local float st, age, t, myslot;
	local vector pos;
	st = RL_Style();
	if (st >= 0 && st + 1 != rl_warmed) RL_Warm(st);
	myslot = player_localnum + 1;
	for (r = findfloat(world, rl_kind, 1); r; r = nx)
	{	// own predicted rockets, on this client's clock from the press
		nx = findfloat(r, rl_kind, 1);
		if (r.rl_done) { if (cltime - r.rl_t0 > 6) remove(r); continue; }
		if (!r.rl_conf && r.rl_fseq <= servercommandframe && cltime - r.rl_t0 > 0.4 + 2 * stof(getplayerkeyvalue(player_localnum, "ping")) / 1000)
		{	// the server fired none on that command: take it back
			rl_hfire[r.rl_fseq & (RL_RING - 1)] = 0;
			r.rl_done = TRUE;
			continue;
		}
		age = (cltime - r.rl_t0) * RK_SPEED;
		if (age >= r.rl_len)
		{
			r.rl_done = TRUE;
			if (!r.rl_sky) if (!(r.rl_mate && r.rl_mate.rl_state == RK_BOOM && (r.rl_mate.rl_bflags & RK_BOOM_DIRECT)))
				// Quake backs the effect and its light up 8 along the flight,
				// not the wall normal. The server sends the same backed-up point.
				RL_Boom(r.rl_start + r.rl_dir * (r.rl_len - 8), st, 0);
			continue;
		}
		if (r.rl_mate) if (r.rl_mate.rl_state == RK_BOOM) if (r.rl_mate.rl_bflags & RK_BOOM_DIRECT)
		{	// it met a body on the server first
			r.rl_done = TRUE;
			RL_Boom(r.rl_mate.rl_boom, st, RK_BOOM_DIRECT);
			continue;
		}
		RL_DrawMissile(r, r.rl_start + r.rl_dir * age, st);
	}
	for (r = findfloat(world, rl_kind, 2); r; r = findfloat(r, rl_kind, 2))
	{	// everyone else's, from the server
		if (r.rl_slot == myslot && r.rl_mate) continue;
		if (r.rl_state != RK_FLY) continue;
		age = (r.rl_netage + (time - r.rl_netat)) * RK_SPEED;
		pos = r.rl_start + r.rl_dir * min(age, r.rl_len);
		if (age < r.rl_len) RL_DrawMissile(r, pos, st);
	}
	for (r = findfloat(world, rl_kind, 3); r; r = nx)
	{	// blasts: BecomeExplosion's s_explod.spr at 10 frames a second, TE_EXPLOSION's light 350 - 300 t for 0.5 s
		nx = findfloat(r, rl_kind, 3);
		t = cltime - r.rl_t0;
		if (r.rl_net) t = r.rl_net;             // RL_Demo's held moment
		if (t > 0.6 || t < 0 || RL_IsTF(r.rl_style0)) { remove(r); continue; }
		if (!rl_spr) rl_spr = spawn();
		rl_spr.modelindex = 0;
		if (strcmp(RL_Sprite(r.rl_style0), "")) setmodel(rl_spr, RL_Sprite(r.rl_style0));
		rl_spr.origin = r.rl_boom;
		rl_spr.angles = '0 0 0';
		rl_spr.frame = floor(t * 10);
		rl_spr.frame2 = rl_spr.frame;
		rl_spr.lerpfrac = 0;
		rl_spr.renderflags = 0;
		rl_spr.alpha = 1;
		rl_spr.scale = 1;
		if (rl_spr.modelindex) addentity(rl_spr);
		if (t < 0.5)
			dynamiclight_add(r.rl_boom, 350 - 300 * t, [max(0, 4 - 0.784 * t), max(0, 2 - 0.92 * t), max(0, 0.5 - 0.48 * t)], 0, "",
			                 r.rl_style0 == RL_STYLE_QR ? 0 : PFLAGS_NOSHADOW);
	}
	for (r = findfloat(world, rl_kind, 5); r; r = findfloat(r, rl_kind, 5))
		RL_DrawMissile(r, r.rl_start, st);
	for (r = findfloat(world, rl_kind, 4); r; r = nx)
	{
		nx = findfloat(r, rl_kind, 4);
		if (cltime - r.rl_t0 > 0.1 || cltime < r.rl_t0 || RL_IsTF(st)) { remove(r); continue; }
		dynamiclight_add(r.rl_boom, r.rl_len, '1 1 1', 0, "", PFLAGS_NOSHADOW);
	}
};

// ENTWIRE_ROCKET (sv_rocket.qc SV_RocketSend), from cl_body.qc's CSQC_Ent_Update.
void() RL_Net =
{
	local float st, was, myslot;
	local entity o;
	was = self.rl_state;
	self.classname = "rl_net";
	self.rl_kind = 2;
	self.rl_state = readbyte();
	self.rl_slot = readbyte();
	self.rl_fseq = readlong();
	self.rl_start_x = readfloat(); self.rl_start_y = readfloat(); self.rl_start_z = readfloat();
	self.rl_dir_x = readfloat(); self.rl_dir_y = readfloat(); self.rl_dir_z = readfloat();
	self.rl_len = readfloat();
	self.rl_netage = readfloat();
	self.rl_netat = time;
	if (self.rl_state == RK_BOOM)
	{
		self.rl_boom_x = readfloat(); self.rl_boom_y = readfloat(); self.rl_boom_z = readfloat();
		self.rl_bflags = readbyte();
		self.rl_bt = readfloat();
	}
	st = RL_Style();
	RL_Mount();
	myslot = player_localnum + 1;
	if (self.rl_slot == myslot && !isdemo())
	{
		o = RL_Own(self.rl_fseq);
		if (!o)
		{	// a fire this client did not predict: adopt it, drawn from where it is now
			rl_hfire[self.rl_fseq & (RL_RING - 1)] = (rl_hseq[self.rl_fseq & (RL_RING - 1)] == self.rl_fseq);
			o = spawn();
			o.classname = "rl_own";
			o.rl_kind = 1;
			o.rl_fseq = self.rl_fseq;
			o.rl_start = self.rl_start; o.rl_dir = self.rl_dir; o.rl_len = self.rl_len;
			o.rl_t0 = cltime - self.rl_netage;
			o.rl_last = o.rl_start + o.rl_dir * min(self.rl_netage * RK_SPEED, o.rl_len);
			o.rl_sky = (self.rl_state == RK_GONE);
			o.rl_cseq = o.rl_fseq;
			if (cltime - rl_unechoedat > 0.5 || rl_unechoed <= 0) RL_FireFX(o.rl_start, o.rl_dir);
		}
		o.rl_conf = TRUE;
		o.rl_start = self.rl_start; o.rl_dir = self.rl_dir; o.rl_len = self.rl_len;    // the server's flight from now on
		o.rl_mate = self;
		self.rl_mate = o;
		if (self.rl_state == RK_GONE) o.rl_sky = TRUE;
		return;
	}
	if (!was)       // the trail starts where it is first seen
		self.rl_last = self.rl_start + self.rl_dir * min(self.rl_netage * RK_SPEED, self.rl_len);
	if (!was && self.rl_state == RK_FLY && self.rl_netage < 0.3)
	{
		RL_Flash(self.rl_start + self.rl_dir * 10);
		if (st >= 0 && cvar("cl_weapon_sfx") > 0) pointsound(self.rl_start, RL_FireSound(st), bound(0, cvar("cl_weapon_sfx"), 1), ATTN_NORM);
	}
	if (was != RK_BOOM && self.rl_state == RK_BOOM && self.rl_bt < 0.3)
		RL_Boom(self.rl_boom, st, self.rl_bflags);
};

void() RL_NetRemove =
{
	if (self.rl_mate) self.rl_mate.rl_mate = world;
	self.rl_mate = world;
	self.rl_kind = 0;
};

// TF2's v_rocketlauncher_soldier sequence: fire for its own length from a shot, draw after taking it
// out, else idle looping (WP_Animate's lookup: the name, then "@name").
void(float t) RL_ViewTF =
{
	local float f, age, dur;
	local string nm, idle;
	nm = idle = !strcmp(rl_vmodel, "models/weapons/v_rpg.mdl") ? "idle1" : "idle";
	age = cltime;
	f = frameforname(rl_vm.modelindex, "fire");
	if (f < 0) f = frameforname(rl_vm.modelindex, "@fire");
	if (t >= 0 && t < frameduration(rl_vm.modelindex, f)) { nm = "fire"; age = t; }
	else if (cltime - rl_drawat < 1.5)
	{
		f = frameforname(rl_vm.modelindex, "draw");
		if (f < 0) f = frameforname(rl_vm.modelindex, "@draw");
		if (cltime - rl_drawat < frameduration(rl_vm.modelindex, f)) { nm = "draw"; age = cltime - rl_drawat; }
	}
	f = frameforname(rl_vm.modelindex, nm);
	if (f < 0) f = frameforname(rl_vm.modelindex, strcat("@", nm));
	if (f < 0) f = 0;
	dur = frameduration(rl_vm.modelindex, f);
	if (nm == idle && dur > 0) age = age - floor(age / dur) * dur;
	rl_vm.frame = rl_vm.frame2 = f;
	rl_vm.lerpfrac = 0;
	rl_vm.frame1time = rl_vm.frame2time = age;
	WP_Motion(rl_vm);
	rl_vm.effects = WP_EF_NOGUNBOB;
	rl_vm.renderflags = RF_VIEWMODEL | RF_DEPTHHACK | RF_NOSHADOW;    // right-handed, as TF2's default
	rl_vm.alpha = 1; rl_vm.scale = WP_PRESCALE;
	rl_vm.colormod = '1 1 1';
	if (vm_capfov) setproperty(VM_FOVPROPERTY, 54);     // TF2's viewmodel_fov
	wp_kick = 0;
	if (cvar("r_drawviewmodel") > 0) addentity(rl_vm);
};

#define RL_ORIGINAL_SIZE 0.62           // Lex 25 Dec: it filled the lower middle of the screen at full size
#define RL_ORIGINAL_AT_x 18
#define RL_ORIGINAL_AT_z -11
// The Original is a single rigid weapon_bone, not a v_model with arms or
// a fire sequence. Centre the +Z barrel and recoil along its own axis.
void(float t) RL_ViewOriginal =
{
	local vector oldf, oldr, oldu, barrel;
	local float kick;
	oldf = v_forward; oldr = v_right; oldu = v_up;
	WP_Motion(rl_vm);
	kick = t >= 0 ? RM_Pulse(t / 0.34, 0.12) : 0;
	rl_vm.frame = rl_vm.frame2 = rl_vm.frame1time = rl_vm.frame2time = rl_vm.lerpfrac = 0;
	rl_vm.origin += [RL_ORIGINAL_AT_x - 3 * kick, 0, RL_ORIGINAL_AT_z + 0.4 * kick];
	makevectors(rl_vm.angles - [3 * kick, 0, 0]);
	barrel = v_forward;
	v_forward = -v_right * RL_ORIGINAL_SIZE; v_right = -v_up * RL_ORIGINAL_SIZE; v_up = barrel * RL_ORIGINAL_SIZE;
	rl_vm.effects = WP_EF_NOGUNBOB;
	rl_vm.renderflags = RF_USEAXIS | RF_VIEWMODEL | RF_DEPTHHACK | RF_NOSHADOW;
	rl_vm.alpha = 1; rl_vm.scale = WP_PRESCALE;
	rl_vm.colormod = '1 1 1';
	if (vm_capfov) setproperty(VM_FOVPROPERTY, 54);
	wp_kick = 0;
	if (cvar("r_drawviewmodel") > 0) addentity(rl_vm);
	v_forward = oldf; v_right = oldr; v_up = oldu;
};

// The first-person launcher (cl_weapon.qc WP_Frame, after its own hide rules). Quake's frames:
// player_rocket1..6 put weaponframe 1..6 on 0.1 s each from the shot, then 0.
void(float seq) RL_ViewFrame =
{
	local float st, t, f, lerp;
	local string mdl;
	st = RL_Style();
	RL_Mount();
	if (seq != rl_lastevent)
	{	// the server's shot: the echo of a predicted one, else one to show now (watching someone, or not predicted)
		rl_lastevent = seq;
		if (rl_unechoed > 0 && cltime - rl_unechoedat < 1.5) rl_unechoed -= 1;
		else { rl_unechoed = 0; rl_fireat = cltime; if (VM_IsMirroring() && st >= 0) pointsound(getproperty(VF_ORIGIN), RL_FireSound(st), bound(0, cvar("cl_weapon_sfx"), 1), ATTN_NORM); }
	}
	if (st < 0) return;
	mdl = RL_ViewModel(st);
	if (mdl == "") return;
	if (!rl_vm) rl_vm = spawn();
	if (strcmp(mdl, rl_vmodel))
	{
		if (strcmp(rl_vmodel, "")) strunzone(rl_vmodel);
		rl_vmodel = strzone(mdl);
		precache_sound(RL_FireSound(st));
		precache_sound(RL_BoomSound(st));
	}
	if (!wp_pre) if (WP_Loading(rl_vmodel)) return;     // P2922
	setmodel(rl_vm, rl_vmodel);
	if (!rl_vm.modelindex) return;
	WP_Used(FS_WEAPON_ROCKET);
	if (cltime - rl_vmseen > 0.25) rl_drawat = cltime;     // taken out (or the view came back to it)
	rl_vmseen = cltime;
	t = cltime - rl_fireat;
	if (st == RL_STYLE_TF || st == RL_STYLE_HL2) { RL_ViewTF(t); return; }
	if (st == RL_STYLE_ORIGINAL) { RL_ViewOriginal(t); return; }
	lerp = (cvar("r_lerpmodels") != 0);
	f = (t >= 0 && t < 0.6) ? 1 + t * 10 : 0;
	// Both have the same 7 poses, a frame each (rl_v_rock2.md5's `frames` splits the md5anim: P2698, was time in frame 0).
	rl_vm.frame = floor(f);
	rl_vm.frame2 = (f >= 2) ? floor(f) - 1 : 0;
	rl_vm.lerpfrac = (lerp && f >= 1) ? 1 - (f - floor(f)) : 0;
	rl_vm.frame1time = rl_vm.frame2time = 0;
	// Share the walking phase, bounded surf speed, mirrored velocity and
	// bob/sway controls with the other weapons. Keep Quake's viewsize lift.
	WP_Motion(rl_vm);
	rl_vm.origin_z += 2;
	rl_vm.effects = WP_EF_NOGUNBOB;
	rl_vm.renderflags = RF_VIEWMODEL | RF_DEPTHHACK | RF_NOSHADOW;
	rl_vm.alpha = 1;
	rl_vm.scale = WP_PRESCALE;
	rl_vm.colormod = '1 1 1';
	if (vm_capfov) setproperty(VM_FOVPROPERTY, cvar("fov"));     // Quake draws its gun at the world's fov
	wp_kick = (t >= 0 && t < 0.2) ? -2 + 10 * t : 0;   // W_FireRocket's punchangle_x -2, back at 10 degrees a second
	if (cvar("r_drawviewmodel") > 0) addentity(rl_vm);
};

// Tests and screenshots (developer 1): `rl_demo missile [P Y]|boom|boomair|clear` holds a rocket (heading P Y) or a
// blast 64-96 units ahead (boomair: a direct hit's, TF2's mid-air explosion); `orbit P Y` turns the third-person camera.
void(string what) RL_Demo =
{
	local entity r, nx;
	local vector eye;
	for (r = findfloat(world, rl_kind, 5); r; r = nx) { nx = findfloat(r, rl_kind, 5); remove(r); }
	for (r = findfloat(world, rl_kind, 3); r; r = findfloat(r, rl_kind, 3)) r.rl_net = 0;
	if (what == "clear") return;
	if (what == "look") { setproperty(VF_CL_VIEWANGLES, [stof(argv(2)), stof(argv(3)), 0]); return; }
	if (what == "orbit") { qp_freecam = TRUE; qp_freeangles = [stof(argv(2)), stof(argv(3)), 0]; return; }     // thirdperson: the body from any side
	eye = getproperty(VF_ORIGIN);
	makevectors(getproperty(VF_ANGLES));
	if (what == "missile")
	{
		r = spawn();
		r.classname = "rl_demo";
		r.rl_kind = 5;
		r.rl_start = r.rl_last = eye + v_forward * 64;
		r.rl_dir = v_forward;
		if (argv(2) != "") { makevectors([stof(argv(2)), stof(argv(3)), 0]); r.rl_dir = v_forward; }    // `missile P Y`: its heading
		return;
	}
	RL_Boom(eye + v_forward * 96, RL_Style(), what == "boomair" ? RK_BOOM_DIRECT : 0);
	r = findfloat(world, rl_kind, 3);
	while (r) { if (r.rl_t0 == cltime) r.rl_net = stof(argv(2)) > 0 ? stof(argv(2)) : 0.12; r = findfloat(r, rl_kind, 3); }
};

float() RL_Command =
{
	local string c;
	c = argv(0);
	if (c == "rl_demo") { if (cvar("developer")) RL_Demo(argv(1)); return TRUE; }
	if (c != "rocket" && c != "rl") return FALSE;
	if (argv(1) != "") return TRUE;
	cvar_set("cl_viewweapon", "1");
	localcmd("cmd weapon 7\n");
	RL_Mount();
	return TRUE;
};

// The TAB asset note's question: which of the looks this client can draw (cl_assetnote.qc).
string() RL_MissingNote =
{
	if (getstatf(STAT_ACTIVEWEAPON) != FS_WEAPON_ROCKET) return "";
	if (!RL_Engine() || cvar("fs_rocket_assets") < 0)
	{
		if (RL_HL2()) return cvar("cl_rocket_style") ? "Rocket launcher: that look's game is not installed; showing Half-Life 2's" : "";
		return "Rocket launcher: install Quake or Counter-Strike: Source on Steam to see it";
	}
	if (cvar("cl_rocket_style") == RL_STYLE_QR && cvar("fs_rocket_assets") > 0 && !((float)((int)cvar("fs_rocket_assets") & 2i)))
		return "Rocket launcher: the Quake remaster is not installed; showing Quake";
	if (RL_IsTF(cvar("cl_rocket_style")) && rl_tfasked && cvar("fs_rocket_assets") > 0 && !((float)((int)cvar("fs_rocket_assets") & 4i)))
		return "Rocket launcher: Team Fortress 2 is not installed; showing Quake";
	return "";
};
