/* Opt-in mounted CSS presentation; server owns selection and map-target shots. */
entity wp_ent;
void() WPU_Apply; // cl_weaponui.qc, before the model is submitted
float(string path) WP_PortalFile;
void(float seq) RL_ViewFrame;   // cl_rocket.qc
float wp_portalhands;
float wp_weapon, wp_sequence, wp_until, wp_animat, wp_ready, wp_shots, wp_duration;
float wp_eventat, wp_drawing, wp_events, wp_callbacks;
float wp_scriptbytes, wp_scriptalias, wp_scripthits;
string wp_model, wp_frame, wp_soundlast;
float wp_motionvalid, wp_motiontime, wp_mountnext;
float wp_css_mountnext, wp_wantlegacy, wp_legacy_next, wp_legacy_failed, wp_legacy_seen, wp_hidesilencer, wp_lastpistol;
float wp_mode, wp_burstleft, wp_burstat, wp_kick, wp_kickvel, wp_kickdt;
float wp_zoom, wp_scopepending, wp_rezoomat, wp_drawstarts;
entity wp_flashent;
#define WP_FLASH_TIME 0.04
float wp_flashuntil, wp_flashroll, wp_flashes, wp_muzzletag, wp_flashshot, wp_flashretry;
vector wp_muzzleorg;
vector wp_motionbody, wp_motionorg, wp_motionang;
// Existing DPEF_NOGUNBOB: replace Quake weapon-matrix bob for this entity only.
#define WP_EF_NOGUNBOB 256i
float wp_warmclip, wp_warmevent, wp_warmdone, wp_warmed;
// P2639: every clip runs on cltime (CSQC's time is the packet-paced server clock), and a clip that is
// not a shot fades in from the pose on screen, as Source's sequence fades (CS:S/CS:GO fadein 0.2-0.3 s;
// their shots and draws are STUDIO_SNAP).
float wp_blendfrom, wp_blendpose, wp_blendat, wp_blendlen, wp_blendloop, wp_blenddur, wp_blendmodel;
float wp_loop;
void(float w, float seq, float legacy) WP_FireFrame;
void() WP_FireClear;
// P2639's shots drawn on the click (WP_FireInputFrame, at the end of this file)
#define WP_FQ 8
float wp_fqn, wp_fqkind[WP_FQ];                                     // decided, not drawn yet
float wp_fpn, wp_fpat[WP_FQ], wp_fpkind[WP_FQ], wp_fpaux[WP_FQ];    // drawn, not echoed yet
float wp_fpvm, wp_fplive, wp_fpanimat, wp_fpframew;     // wp_fplive: clientcommandframe when WP_FireFrame last ran
float wp_fpw, wp_fplastshot, wp_fplastalt, wp_fpnext, wp_fpmode;
float wp_fpshots, wp_fpechoes, wp_fptaken, wp_fpserver;             // weapon_info, test arms
void() WP_SoundIndexStep;

void(float kind) WP_MountKnifeContent;

float wp_vmserial, wp_wasmirror, wp_ownzoom, wp_restorezoom;
void() WP_Inspect;
float() WP_LocalZoom = { return wp_zoom; };

// Local equip intent is separate from cloud cosmetics and draw visibility.
// -1 migrates only a saved, enabled account setup; 0 is an explicit Drop.
float wp_restoreat, wp_explicitchoice, wp_modelmissing, wp_quietat;
float() Bomb_Seen;               // cl_bomb.qc: the server time the bomb is drawn at
float() Battle_HandBall;         // cl_battle.qc: the left hand holds a ball (or tosses it)
void(float left) Battle_HandPose;
vector btl_hc, btl_hfw, btl_hh;     // its hand: middle, along the fingers, to the wrist
float wp_lhand;                 // how far the left hand is off the bat and with the ball, 0 to 1
int wp_choiceepoch;
// P2921: what you carry is loaded behind the loading screen (WP_Preload), then drawn once too small to see.
float wp_pre;                   // the weapon WP_Frame is getting ready, 0 in play
float wp_prestate;              // this map: 0 nothing, 1 loaded, 2 drawn
float wp_waitat;                // P2922: since when WP_Wait has held a model back
string wp_waitfor;
#define WP_PRESCALE (wp_pre ? 0.0001 : 1)
#define WP_USED_ROCKET 16       // cl_weapon_used: FS_WEAPON_KNIFE|USP|SCOUT|GLOCK and this
void(float w) WP_Used =
{
	local int bit;
	if (w == FS_WEAPON_ROCKET) bit = (int)WP_USED_ROCKET;
	else if (w == FS_WEAPON_KNIFE || w == FS_WEAPON_USP || w == FS_WEAPON_SCOUT || w == FS_WEAPON_GLOCK) bit = (int)w;
	else return;
	if (wp_pre || VM_IsMirroring() || ((int)cvar("cl_weapon_used") & bit)) return;
	cvar_set("cl_weapon_used", ftos((float)((int)cvar("cl_weapon_used") | bit)));
};
void() WP_CancelKnifeChoice =
{
	wp_choiceepoch += 1i;
	wp_explicitchoice = TRUE;
	wp_restoreknife = FALSE;
};

void() WP_EquipKnife =
{
	WP_CancelKnifeChoice();
	cvar_set("cl_knife_equipped", "1");
	wp_restoreknife = TRUE;
};

void(float saved_enabled) WP_AccountKnifeReady =
{
	// A late profile reply cannot supersede this map's explicit weapon choice.
	if (wp_explicitchoice) return;
	if (cvar("cl_knife_equipped") < 0 && saved_enabled)
		cvar_set("cl_knife_equipped", "1");
	// P2517: only with "Every map" on; an explicit equip (WP_EquipKnife) still holds for its map.
	wp_restoreknife = (cvar("cl_knife_equipped") == 1 && cvar("cl_knife_auto") > 0);
};

void() WP_Drop =
{
	WP_CancelKnifeChoice();
	cvar_set("cl_knife_equipped", "0");
	wp_restoreknife = FALSE;
	localcmd("cmd weapon_drop\n");
};

void() WP_RestoreKnife =
{
	if (!wp_restoreknife || cvar("cl_knife_equipped") != 1) return;
	if (strcmp(serverkey("*vmsetup"), "1")) return;
	if (!LT_StatsAreMine() || getstatf(STAT_HEALTH) <= 0) return;
	// A server-selected weapon proves the request acted. Do not replace a gun.
	if (getstatf(STAT_VM_WEAPON)) { wp_restoreknife = FALSE; return; }
	if (time < wp_restoreat) return;
	localcmd("cmd weapon knife\n");
	wp_restoreat = time + 1;
};

void() WP_Register =
{
	KCAT_Register();
	registercvar("cl_viewweapon", "0", CVAR_ARCHIVE);
	registercvar("cl_weapon_mouse", "1", CVAR_ARCHIVE);
	registercvar("cl_viewweapon_left", "0", CVAR_ARCHIVE);
	registercvar("cl_viewweapon_bob", "0.2", CVAR_ARCHIVE);
	registercvar("cl_viewweapon_sway", "0.2", CVAR_ARCHIVE);
	registercvar("cl_weapon_sfx", "1", CVAR_ARCHIVE);
	registercvar("cl_predict_swing", "1");      // P2500
	registercvar("cl_predict_fire", "1");       // P2639: guns and the knife
	registercvar("cl_weapon_muzzleflash", "1", CVAR_ARCHIVE);
	registercvar("cl_weapon_impacts", "1", CVAR_ARCHIVE);
	registercvar("cl_knife_model", "0", CVAR_ARCHIVE);
	registercvar("cl_knife_equipped", "-1", CVAR_ARCHIVE);
	registercvar("cl_knife_auto", "0", CVAR_ARCHIVE);	// P2517: Lex, 21 Dec: no knife by default
	registercvar("cl_weapon_preload", "1", CVAR_ARCHIVE);
	registercvar("cl_weapon_used", "0", CVAR_ARCHIVE);
	registercommand("wp_preload");
	registercvar("cl_wshop_guns", "0", CVAR_ARCHIVE);   // CS:GO model per gun: FS_WEAPON_USP|SCOUT|GLOCK bits
	// viewmodel_offset_*: CS:GO's own names and desktop defaults (right, forward, up); CS:GO models only.
	registercvar("viewmodel_offset_x", "1", CVAR_ARCHIVE);
	registercvar("viewmodel_offset_y", "1", CVAR_ARCHIVE);
	registercvar("viewmodel_offset_z", "-1", CVAR_ARCHIVE);
	registercommand("slot1"); registercommand("slot2"); registercommand("slot3");
	registercommand("butterfly"); registercommand("m9"); registercommand("knife_css"); registercommand("inspect");
	registercommand("knife_mount_done"); registercommand("css_weapon_mount_done");
	// Existing independent projection, not a scale hack or a change to world FOV.
	if (!strcmp(cvar_string("r_viewmodel_fov"), "")) cvar_set("r_viewmodel_fov", "75");
	registercommand("surf_weapon");
	registercommand("give"); // Native give may forward instead; SSQC handles the same aliases.
	registercommand("weapon_info");
	registercommand("weapon_reload");
	registercommand("drop");
	registercommand("knife"); registercommand("usp");
	registercommand("scout"); registercommand("glock");
	registercommand("stick"); registercommand("adminstick");
	registercommand("bat"); registercommand("longstick"); registercommand("lance");
	registercommand("portalgun"); registercommand("portalgun2"); registercommand("portalgun_clear");
	registercommand("portalgun_floor");
	registercvar("cl_portalgun_offset_z", "-2", CVAR_ARCHIVE);
	registercvar("cl_portalgun_offset_forward", "0", CVAR_ARCHIVE);
	registercvar("cl_portalgun_pitch", "0", CVAR_ARCHIVE);
	registercvar("cl_portalgun_fov", "68", CVAR_ARCHIVE);
	registercvar("cl_portalgun_reticle_scale", "1", CVAR_ARCHIVE);
	registercvar("cl_portalgun_experimental_hands", "0", CVAR_ARCHIVE);
	registercvar("cl_portalgun_grip_version", "0", CVAR_ARCHIVE);
	if (cvar("cl_portalgun_grip_version") < 2)
	{
		// Reset only either of the previous shipped experimental presets.
		if ((cvar("cl_portalgun_offset_z") == -1 && cvar("cl_portalgun_offset_forward") == 5 &&
		     cvar("cl_portalgun_pitch") == -4 && cvar("cl_portalgun_fov") == 90) ||
		    (cvar("cl_portalgun_offset_z") == 5 && cvar("cl_portalgun_offset_forward") == 3 &&
		     cvar("cl_portalgun_pitch") == -6 && cvar("cl_portalgun_fov") == 92))
		{
			cvar_set("cl_portalgun_offset_z", "-2");
			cvar_set("cl_portalgun_offset_forward", "0");
			cvar_set("cl_portalgun_pitch", "0");
			cvar_set("cl_portalgun_fov", "68");
		}
		cvar_set("cl_portalgun_grip_version", "2");
	}
};

float(float w) WP_IsPistol = { return w == FS_WEAPON_USP || w == FS_WEAPON_GLOCK; };
// CS:S's USP starts unsilenced (server mode 0); CS:GO's USP-S starts silenced, so its mode reads inverted.
float() WP_Silenced = { return WP_LegacyGun(FS_WEAPON_USP) ? !wp_mode : wp_mode; };
float(float w) WP_LegacyCapable = { return w == FS_WEAPON_USP || w == FS_WEAPON_GLOCK || w == FS_WEAPON_SCOUT; };
// The CS:GO USP-S, Glock or SSG 08 (scout) replaces CS:S for this gun.
float(float w) WP_LegacyGun =
{
	return WP_LegacyCapable(w) && !VM_IsMirroring() && ((int)cvar("cl_wshop_guns") & (int)w) &&
		cvar("fs_legacy_viewmodels") == 1 && !((int)wp_legacy_failed & (int)w);
};

#define PG_FALLBACK_MODEL "models/ftesurf_portalgun_held.obj"
string(float kind) WP_PortalRoot;
void(float kind) WP_MountPortal;

float() CSQC_WeaponMouse =
{
	local float w, mt;

	if (!cvar("cl_weapon_mouse") || !LT_StatsAreMine() || getstatf(STAT_FS_SPEC) ||
	    getstatf(STAT_HEALTH) <= 0 || rec_gh_on || rec_wt_on || rw_on || VM_IsMirroring()) return FALSE;
	w = getstatf(STAT_ACTIVEWEAPON);
	mt = getstatf(STAT_FS_MOVETYPE);
	if (PG_IsWeapon(w)) return mt == MOVETYPE_WALK;
	if (mt != MOVETYPE_WALK && mt != MOVETYPE_NOCLIP) return FALSE;
	return cvar("cl_viewweapon") > 0 &&
	       (w == FS_WEAPON_KNIFE || w == FS_WEAPON_USP || w == FS_WEAPON_SCOUT || w == FS_WEAPON_GLOCK || Stick_IsWeapon(w) || w == FS_WEAPON_ROCKET);
};

// The CS:GO USP-S, SSG 08 or Glock-18 (P2282's TAB note checks it too).
string(float w) WP_LegacyModel =
{
	return w == FS_WEAPON_USP ? "models/ftesurf/legacy/v_pist_223.mdl" :
		w == FS_WEAPON_SCOUT ? "models/ftesurf/legacy/v_snip_ssg08.mdl" : "models/ftesurf/legacy/v_pist_glock18.mdl";
};

string(float w) WP_Model =
{
	local string root;
	if (PG_IsWeapon(w))
	{
		root = WP_PortalRoot(w);
		return root == "" ? PG_FALLBACK_MODEL : strcat(root, ".mdl");
	}
	if (w == FS_WEAPON_KNIFE)
	{
		return KCAT_Get(KCAT_Knife(), KCAT_MODEL);
	}
	if (WP_LegacyGun(w))
		return WP_LegacyModel(w);
	if (w == FS_WEAPON_ROCKET) return "rocket";    // drawn by RL_ViewFrame, never loaded here
	if (w == FS_WEAPON_USP) return "models/weapons/v_pist_usp.mdl";
	if (w == FS_WEAPON_SCOUT) return "models/weapons/v_snip_scout.mdl";
	if (w == FS_WEAPON_GLOCK)
	{
		// -1 (no Steam CS:S): a CS:S mounted another way still has the global name, unless
		// Legacy is mounted too and its v49 Glock could answer it.
		if (cvar_type("fs_css_weapon_assets") && (cvar("fs_css_weapon_assets") >= 0 || cvar("fs_legacy_viewmodels") == 1))
			return "models/ftesurf/css/v_pist_glock18.mdl";
		return "models/weapons/v_pist_glock18.mdl";
	}
	return "";
};

string(float w) WP_Idle =
{
	if (w == FS_WEAPON_SCOUT) return "idle1";
	if (w == FS_WEAPON_KNIFE && KCAT_Knife() > 0) return KCAT_Get(KCAT_Knife(), KCAT_IDLE);
	if (w == FS_WEAPON_GLOCK) return "glock_idle";
	if (w == FS_WEAPON_USP && !wp_mode && !WP_LegacyGun(w)) return "idle_unsil";
	return "idle";
};

// P2639: per clip of the model on screen, Source's sequence fade-in (0 for a STUDIO_SNAP one) and the seconds a
// looping clip takes to come round: (frames - 1) / fps, where FTE's frameduration counts frames / fps and held
// the last pose a frame (CS:S's Glock idle, 10 frames at 30, sat still a tenth of the time). From the MDL's own
// sequence and anim tables, matched by anim name (a v49 knife's sit in its include model); -1 = not named.
#define WP_CLIPS 64
float wp_clipmodel, wp_clipfade[WP_CLIPS], wp_clipperiod[WP_CLIPS];
string(filestream f, float at) WP_MdlName =
{
	local int *b;
	local int c;
	local float i;
	local string name;
	name = "";
	b = (int*)memalloc(64i);
	memfill8((void*)b, 0i, 64i);
	fseek(f, (int)at);
	fread(f, (void*)b, 64i);
	for (i = 0; i < 63; i += 1)
	{
		c = (b[(int)floor(i / 4)] >> (((int)i & 3i) * 8i)) & 255i;
		if (!c) break;
		name = strcat(name, chr2str((float)c));
	}
	memfree((void*)b);
	return name;
};
filestream(string path, __out int *b) WP_MdlOpen =
{
	local filestream f;
	local int length;
	b = (int*)0;
	f = fopen(path, FILE_READ);
	if (f < 0) return f;
	length = fsize(f);
	b = (int*)memalloc(344i);
	if (length < 344i || length > 67108864i || fread(f, (void*)b, 344i) != 344i || b[0i] != 0x54534449i || b[1i] < 44i || b[1i] > 49i)
	{
		fclose(f);
		memfree((void*)b);
		b = (int*)0;
		return -1;
	}
	return f;
};
void() WP_ClipTable =
{
	local filestream f;
	local int *b;
	local float i, k, seqs, seqat, anims, animat, flags, fade, ai, fps, frames, got;
	local string name;
	local hashtable byname;
	if (wp_clipmodel == wp_ent.modelindex) return;
	wp_clipmodel = wp_ent.modelindex;
	for (i = 0; i < WP_CLIPS; i += 1) { wp_clipfade[i] = -1; wp_clipperiod[i] = 0; }
	f = WP_MdlOpen(wp_model, b);
	if (f < 0) return;
	if (b[47i] <= 0i && b[84i] > 0i)
	{	// numlocalseq 0, numincludemodels: the clips are the first include's
		i = (float)b[85i];
		fseek(f, (int)i + 4i);
		fread(f, (void*)b, 4i);
		name = strreplace("\\", "/", WP_MdlName(f, i + (float)b[0i]));
		fclose(f);
		memfree((void*)b);
		f = WP_MdlOpen(name, b);
		if (f < 0) return;
	}
	seqs = min((float)b[47i], 256); seqat = (float)b[48i];
	anims = (float)b[45i]; animat = (float)b[46i];
	byname = hash_createtab(64, EV_FLOAT);
	for (k = 0; k < WP_CLIPS; k += 1)
	{
		name = frametoname(wp_ent.modelindex, k);
		if (!strcmp(name, "")) break;
		got = hash_get(byname, name, 0);
		if (!got) hash_add(byname, name, k + 1, EV_FLOAT);
	}
	for (i = 0; i < seqs; i += 1)
	{
		fseek(f, (int)(seqat + i * 212));
		if (fread(f, (void*)b, 112i) != 112i) break;
		flags = (float)b[3i];
		fade = ((float*)b)[26i];
		fseek(f, (int)(seqat + i * 212 + (float)b[15i]));
		fread(f, (void*)b, 4i);
		ai = (float)(b[0i] & 0xffffi);
		if (ai >= anims) continue;
		fseek(f, (int)(animat + ai * 100));
		if (fread(f, (void*)b, 20i) != 20i) continue;
		fps = ((float*)b)[2i];
		frames = (float)b[4i];
		got = hash_get(byname, WP_MdlName(f, animat + ai * 100 + (float)b[1i]), 0);
		k = got - 1;
		if (k < 0 || wp_clipfade[k] >= 0) continue;
		wp_clipfade[k] = (flags & 2) ? 0 : bound(0, fade, 1);
		if (frames > 1 && fps > 0)
		if (fabs(frames / fps - frameduration(wp_ent.modelindex, k)) < 0.002) wp_clipperiod[k] = (frames - 1) / fps;
	}
	hash_destroytab(byname);
	fclose(f);
	memfree((void*)b);
};

// Pose time `age` seconds into a clip; a looping one comes round every `period`.
float(float age, float looping, float period) WP_ClipTime =
{
	age = max(0, age);
	if (looping && period > 0) age -= floor(age / period) * period;
	return age;
};

float(string name, float oneshot, optional float fade) WP_Animate =
{
	local float f, duration;
	local string candidate;

	if (!strcmp(wp_model, PG_FALLBACK_MODEL)) return wp_ent.modelindex != 0;
	f = frameforname(wp_ent.modelindex, name);
	if (f < 0) f = frameforname(wp_ent.modelindex, strcat("@", name));
	if (f < 0 && WP_LegacyGun(wp_weapon) && wp_weapon == FS_WEAPON_USP)
		f = frameforname(wp_ent.modelindex, strcat(name, "_masked_flash"));
	if (f < 0 && wp_weapon == FS_WEAPON_KNIFE && KCAT_Knife() > 0)
	{
		candidate = "";
		if (!strcmp(name, "draw")) candidate = KCAT_Get(KCAT_Knife(), KCAT_DRAW);
		if (strstrofs(name, "light_miss", 0) == 0) candidate = KCAT_Get(KCAT_Knife(), KCAT_LIGHT);
		if (strstrofs(name, "heavy_miss", 0) == 0) candidate = KCAT_Get(KCAT_Knife(), KCAT_HEAVY);
		if (strstrofs(name, "light_hit", 0) == 0) candidate = KCAT_Get(KCAT_Knife(), KCAT_LIGHTHIT);
		if (strstrofs(name, "heavy_hit", 0) == 0) candidate = KCAT_Get(KCAT_Knife(), KCAT_HEAVYHIT);
		if (strcmp(candidate, ""))
		{
			name = candidate;
			f = frameforname(wp_ent.modelindex, name);
			if (f < 0) f = frameforname(wp_ent.modelindex, strcat("@", name));
		}
	}
	if (f < 0)
	{
		wp_ready = FALSE;
		print(sprintf("weapon: unavailable animation '%s' in '%s'\n", name, wp_model));
		return FALSE;
	}
	// Fade from the clip on screen, never from another model's (a draw follows a setmodel). The model's own
	// sequence fade wins over the caller's default; a negative fade is forced (a take-back).
	WP_ClipTable();
	if (fade < 0) fade = -fade;
	else if (f < WP_CLIPS && wp_clipfade[f] >= 0) fade = wp_clipfade[f];
	wp_blendlen = 0;
	if (fade > 0 && wp_ready && wp_blendmodel == wp_ent.modelindex)
	{
		wp_blendfrom = wp_ent.frame;
		wp_blendloop = (wp_until <= 0);
		wp_blenddur = wp_blendloop ? wp_loop : wp_duration;
		wp_blendpose = WP_ClipTime(cltime - wp_animat, wp_blendloop, wp_blenddur);
		wp_blendat = cltime;
		wp_blendlen = fade;
	}
	wp_blendmodel = wp_ent.modelindex;
	wp_ent.frame = f;
	wp_ent.frame2 = f;
	wp_ent.lerpfrac = 0;
	wp_animat = cltime;
	wp_eventat = -0.001;
	wp_drawing = FALSE;
	duration = frameduration(wp_ent.modelindex, f);
	wp_duration = duration;
	wp_loop = duration;
	if (!oneshot && f < WP_CLIPS && wp_clipperiod[f] > 0) wp_loop = wp_clipperiod[f];
	wp_until = oneshot ? cltime + bound(0.08, duration, 8) : 0;      // CS:GO's USP-S attach is 4.83 s
	if (strcmp(wp_frame, "")) strunzone(wp_frame);
	wp_frame = strzone(frametoname(wp_ent.modelindex, f));
	return TRUE;
};

// Knife aliases come from the active CS:GO package (source 1), never by raising its VFS
// priority above CSS's shared models/materials. Caller closes the returned stream.
float() WP_ScriptSource = { return (wp_weapon == FS_WEAPON_KNIFE && KCAT_Knife() > 0); };
filestream(float source) WP_WeaponScript =
{
	local float f, h, i, n;
	local string package;
	f = -1;
	if (source)
	if (checkbuiltin(GM_SearchPackage))
	if (checkbuiltin(GM_SearchOpen))
	{
		h = search_begin("scripts/game_sounds_weapons.txt", 6, TRUE);
		if (h >= 0)
		{
			n = bound(0, search_getsize(h), 64);
			for (i = 0; i < n; i = i + 1)
			{
				package = strtolower(GM_SearchPackage(h, i));
				if (strstrofs(package, "csgo", 0) < 0) continue;
				f = GM_SearchOpen(h, i);
				if (f >= 0) break;
			}
			search_end(h);
		}
	}
	if (f < 0) f = fopen("scripts/game_sounds_weapons.txt", FILE_READ);
	if (f >= 0)
	if (fsize(f) > 2097152i)
	{
		fclose(f);
		return -1;
	}
	return f;
};

// P2639: each source's script is read ONCE a map into alias -> first wave (lowercase keys; the first
// definition wins, as the old per-alias scan's). That scan ran per uncached alias and again after every
// weapon or model switch, and like it the reader stops only at the end of the file: `!line` is also
// true for a blank line (OP_NOT_S), which ended the old scan at CS:GO's first blank line, so no CS:GO
// knife script sound was ever found. The index fills at map load, else WP_SI_STEP lines a frame from a
// mount or the equip; a lookup before then reads on until its alias is in.
#define WP_SI_STEP 400
hashtable wp_sitab[2];
float wp_sistate[2];                // 0 unread, 1 reading, 2 read
float wp_sidepth[2], wp_siwave[2], wp_sifound[2], wp_silines[2];
filestream wp_sifile[2];
string wp_sialias[2];
string wp_simounts;

void() WP_SoundIndexReset =
{
	local float i;
	for (i = 0; i < 2; i += 1)
	{
		if (wp_sistate[i] == 1) fclose(wp_sifile[i]);
		if (wp_sistate[i]) hash_destroytab(wp_sitab[i]);
		wp_sistate[i] = 0;
		if (strcmp(wp_sialias[i], "")) strunzone(wp_sialias[i]);
		wp_sialias[i] = "";
	}
	wp_scriptalias = wp_scripthits = 0;
};

// A searchpath rebuild (mounts) can change either file.
void() WP_SoundIndexMounts =
{
	local string m;
	m = sprintf("%g %g %g", cvar("fs_css_weapon_assets"), cvar("fs_legacy_viewmodels"), cvar("fs_knife_texture"));
	if (!strcmp(m, wp_simounts)) return;
	WP_SoundIndexReset();
	if (strcmp(wp_simounts, "")) strunzone(wp_simounts);
	wp_simounts = strzone(m);
};

string(string token) WP_SoundWave =
{
	while (!strcmp(substring(token, 0, 1), "*") || !strcmp(substring(token, 0, 1), "#") || !strcmp(substring(token, 0, 1), "^") || !strcmp(substring(token, 0, 1), "~") || !strcmp(substring(token, 0, 1), ")"))
		token = substring(token, 1, -1);
	return strreplace("\\", "/", token);
};

// One brace-only line's depth change (no "wave", not at depth 0: no token of it can matter).
float(string line) WP_SoundBraces =
{
	local float at, d;
	d = 0;
	for (at = strstrofs(line, "{", 0); at >= 0; at = strstrofs(line, "{", at + 1)) d += 1;
	for (at = strstrofs(line, "}", 0); at >= 0; at = strstrofs(line, "}", at + 1)) d -= 1;
	return d;
};

// Read up to `lines` more lines of `source`, or until `want` (lowercase, "" none) is in its table. The
// tokens mean what they did to the old scan: an alias at depth 0, its block's first "wave" value with
// Source's leading sound characters stripped.
void(float source, float lines, string want) WP_SoundIndexRead =
{
	local float i, count, k, comment;
	local filestream f;
	local string line, token, got;
	if (wp_sistate[source] == 2) return;
	if (!wp_sistate[source])
	{
		wp_sitab[source] = hash_createtab(1024, EV_STRING);
		wp_sistate[source] = 2;
		wp_sifile[source] = WP_WeaponScript(source);
		if (wp_sifile[source] < 0) return;
		wp_scriptbytes = fsize(wp_sifile[source]);
		wp_sistate[source] = 1;
		wp_sidepth[source] = wp_siwave[source] = wp_sifound[source] = wp_silines[source] = 0;
	}
	f = wp_sifile[source];
	for (i = 0; i < lines; i = i + 1)
	{
		line = fgets(f);
		if ((!line && fseek(f) >= fsize(f)) || wp_silines[source] >= 40000)
		{
			fclose(f);
			wp_sistate[source] = 2;
			wp_scripthits = wp_silines[source];
			return;
		}
		wp_silines[source] += 1;
		comment = strstrofs(line, "//", 0);
		if (comment >= 0) line = substring(line, 0, comment);
		if (wp_sidepth[source] > 0 && !wp_siwave[source] && strstrofs(line, "wave", 0) < 0)
		{
			wp_sidepth[source] = max(0, wp_sidepth[source] + WP_SoundBraces(line));
			if (!wp_sidepth[source]) wp_sifound[source] = 0;
			continue;
		}
		count = tokenize(line);
		for (k = 0; k < count; k = k + 1)
		{
			token = argv(k);
			if (strlen(token) > 255) continue; // bounded names/paths, including on older clients
			if (!strcmp(token, "{")) wp_sidepth[source] += 1;
			else if (!strcmp(token, "}"))
			{
				wp_sidepth[source] = max(0, wp_sidepth[source] - 1);
				if (!wp_sidepth[source]) wp_siwave[source] = wp_sifound[source] = 0;
			}
			else if (!wp_sidepth[source])
			{
				if (strcmp(wp_sialias[source], "")) strunzone(wp_sialias[source]);
				wp_sialias[source] = strzone(strtolower(token));
				wp_siwave[source] = 0;
				got = hash_get(wp_sitab[source], wp_sialias[source], "");
				wp_sifound[source] = (strcmp(got, "") != 0);
			}
			else if (!wp_sifound[source])
			{
				if (wp_siwave[source])
				{
					if (strcmp(wp_sialias[source], ""))
					{
						hash_add(wp_sitab[source], wp_sialias[source], WP_SoundWave(token), EV_STRING);
						wp_scriptalias += 1;
						if (!strcmp(wp_sialias[source], want)) lines = 0;      // after this line
					}
					wp_sifound[source] = TRUE;
				}
				wp_siwave[source] = !strcmp(token, "wave");
			}
		}
	}
};

// WP_Frame, once a frame with a weapon up: keep filling this weapon's source, else a chosen CS:GO knife's.
void() WP_SoundIndexStep =
{
	local float source;
	if (VM_Cvar("cl_weapon_sfx") <= 0) return;
	WP_SoundIndexMounts();
	source = WP_ScriptSource();
	if (wp_sistate[source] == 2)
	{
		if (source || KCAT_Knife() <= 0 || cvar("fs_legacy_viewmodels") != 1) return;
		source = 1;
	}
	WP_SoundIndexRead(source, WP_SI_STEP, "");
};

// CSQC_WorldLoaded: read the scripts during the map load, so a draw reads none.
void() WP_SoundIndexWarm =
{
	if (cvar("cl_weapon_sfx") <= 0) return;
	WP_SoundIndexMounts();
	WP_SoundIndexRead(0, 100000, "");
	if (KCAT_LocalKnife() > 0) WP_SoundIndexRead(1, 100000, "");
};

// Resolve a mounted Source sound-script name; "" when the scripts have none.
string(string name) WP_SoundPath =
{
	local float source;
	local string path, low;
	source = WP_ScriptSource();
	WP_SoundIndexMounts();
	low = strtolower(name);
	path = "";
	if (wp_sistate[source] != 2)
	{
		if (wp_sistate[source]) path = hash_get(wp_sitab[source], low, "");
		if (!strcmp(path, "")) WP_SoundIndexRead(source, 100000, low);
	}
	if (wp_sistate[source]) path = hash_get(wp_sitab[source], low, "");
	// Content-only CSS packs can have the WAV/model but no legacy sound script
	// (or a higher-priority game's script). Timing still comes from the MODEL.
	if (!strcmp(path, ""))
	{
		if (!strcmp(low, "weapon_usp.slideback")) path = "weapons/usp/usp_slideback.wav";
		if (!strcmp(low, "weapon_glock.sliderelease")) path = "weapons/glock/glock_sliderelease.wav";
		if (!strcmp(low, "weapon_scout.bolt")) path = "weapons/scout/scout_bolt.wav";
		if (!strcmp(low, "weapon_usp.attachsilencer")) path = "weapons/usp/usp_silencer_on.wav";
		if (!strcmp(low, "weapon_usp.detachsilencer")) path = "weapons/usp/usp_silencer_off.wav";
	}
	return path;
};

// The installed model may differ from the catalog build. Never hand WP_Animate a missing
// alternate (it disables the viewmodel). Keep the 1..3 clip numbers on the spectator wire.
vector wp_inspectweights;
void() WP_InspectSetup =
{
	local float row;
	wp_inspectweights = '0 0 0';
	if (wp_weapon != FS_WEAPON_KNIFE) return;
	row = KCAT_Knife();
	if (row <= 0 || row >= kcat_knives) return;
	wp_inspectweights = kcat_inspect[row];
	if (wp_inspectweights == '0 0 0') return;
	if (frameforname(wp_ent.modelindex, "@lookat01") < 0) wp_inspectweights_x = 0;
	if (frameforname(wp_ent.modelindex, "@lookat02") < 0) wp_inspectweights_y = 0;
	if (frameforname(wp_ent.modelindex, "@lookat03") < 0) wp_inspectweights_z = 0;
};

float(float roll) WP_InspectChoice =
{
	local vector w;
	w = wp_inspectweights;
	roll *= w_x + w_y + w_z;
	if (roll < w_x) return 1;
	if (roll < w_x + w_y) return 2;
	if (w_z) return 3;
	return w_y ? 2 : (w_x ? 1 : 0);
};

// P2639: the shots CF_WarmSounds leaves out; a first Glock or Scout shot loaded its WAV mid-game.
void() WP_WarmSounds =
{
	if (cvar("cl_weapon_sfx") <= 0) return;
	GA_Warm("weapons/glock/glock18-1.wav");
	GA_Warm("weapons/scout/scout_fire-1.wav");
	GA_Warm("weapons/zoom.wav");
};

// One inspect event per frame after equip, never play it. Resolve before the animation needs it.
void() WP_WarmInspect =
{
	local string clip, data, path;
	local float f, timestamp, valid;
	local int code;
	if (wp_warmdone || !wp_ready || VM_Cvar("cl_weapon_sfx") <= 0) return;
	if (wp_weapon != FS_WEAPON_KNIFE || KCAT_Knife() <= 0) { wp_warmdone = TRUE; return; }
	if (!checkbuiltin(getmodeleventidx)) { wp_warmdone = TRUE; return; }
	clip = KCAT_Get(KCAT_Knife(), KCAT_INSPECT);
	if (wp_inspectweights != '0 0 0') clip = sprintf("@lookat0%g", wp_warmclip + 1);
	if (!strcmp(clip, "")) { wp_warmdone = TRUE; return; }
	f = frameforname(wp_ent.modelindex, clip);
	if (f < 0) f = frameforname(wp_ent.modelindex, strcat("@", clip));
	valid = FALSE;
	data = "";
	code = 0i;
	timestamp = 0;
	if (f >= 0)
	if (wp_warmevent < 128)
		valid = getmodeleventidx(wp_ent.modelindex, f, (int)wp_warmevent, timestamp, code, data);
	if (!valid)
	{
		wp_warmevent = 0;
		wp_warmclip = wp_warmclip + 1;
		if (wp_warmclip >= (wp_inspectweights_z ? 3 : (wp_inspectweights_y ? 2 : 1))) wp_warmdone = TRUE;
		return;
	}
	wp_warmevent = wp_warmevent + 1;
	if (code != 5004i || !strcmp(data, "")) return;
	path = WP_SoundPath(data);
	if (strcmp(path, ""))
	if (GA_Exists(path))
	{
		precache_sound(path);
		wp_warmed = wp_warmed + 1;
	}
};

// Attachment #1 is CSS's authored muzzle. Read its bone + local position;
// adding a fake bone would change the mesh's pose stride. Never mutate the rig.
void() WP_LoadMuzzle =
{
	local filestream f;
	local int *header;
	local int length, bones, offset;
	local vector pos;
	wp_muzzletag = 0; wp_muzzleorg = '0 0 0';
	if (wp_weapon == FS_WEAPON_KNIFE) return;
	f = fopen(wp_model, FILE_READ);
	if (f < 0) return;
	length = fsize(f);
	header = (int*)memalloc(248i);
	if (length >= 248i && length <= 16777216i)
	if (fread(f, header, 248i) == 248i)
	{
		bones = header[39i]; offset = header[61i];
		if (header[0i] == 0x54534449i && header[1i] >= 44i && header[1i] <= 49i && bones > 0i && bones <= 256i &&
			header[60i] > 0i && header[60i] <= 64i && offset >= 248i && offset <= length - 92i)
		{
			fseek(f, offset);
			if (fread(f, header, 92i) == 92i)
			{
				pos = [((float*)header)[6i], ((float*)header)[10i], ((float*)header)[14i]];
				if (header[2i] >= 0i && header[2i] < bones && fabs(pos_x) <= 4096 && fabs(pos_y) <= 4096 && fabs(pos_z) <= 4096)
				{
					wp_muzzletag = (float)(header[2i] + 1i);
					wp_muzzleorg = pos;
				}
			}
		}
	}
	fclose(f);
	memfree((void*)header);
};

void() WP_Muzzle =
{
	if (wp_muzzletag <= 0 || VM_Cvar("cl_weapon_muzzleflash") <= 0) return;
	if (wp_weapon == FS_WEAPON_USP && WP_Silenced()) return;
	if (wp_flashshot == wp_shots) return;
	wp_flashshot = wp_shots;
	wp_flashuntil = cltime + WP_FLASH_TIME;
	wp_flashroll = random() * 360;
	wp_flashes = wp_flashes + 1;
};

vector() WP_MuzzlePoint =
{
	local vector right, forward, up, org;
	forward = v_forward; right = v_right; up = v_up;
	org = gettaginfo(wp_ent, wp_muzzletag);
	org += v_forward * wp_muzzleorg_x - v_right * wp_muzzleorg_y + v_up * wp_muzzleorg_z;
	if ((int)wp_ent.renderflags & RF_XFLIP) org_y = -org_y;
	v_forward = forward; v_right = right; v_up = up;
	return org;
};

// CS:S sprites/muzzleflash4 points at effects/muzzleflash4. Share the
// mounted artwork, not the viewmodel transform or its depth override.
float() WP_FlashShader =
{
	return shaderforname("ftesurf/muzzleflash", "{\nprogram default2d\nsort additive\ncull none\n{ map materials/effects/muzzleflash4.vtf\nblendfunc add\nrgbgen entity\nalphagen entity\n}\n}\n");
};

// CSQC_RendererRestarted: a .forceshader handle from before the restart names another shader.
void() WP_Lost =
{
	if (wp_flashent) wp_flashent.forceshader = WP_FlashShader();
};

void() WP_PrepareFlash =
{
	if (!wp_flashent)
	{
		if (cltime < wp_flashretry) return;
		if (!QP_Exists("materials/effects/muzzleflash4.vtf"))
		{
			wp_flashretry = cltime + 2;
			return;
		}
		wp_flashent = spawn();
		precache_model("models/ftesurf/muzzle.md3");
		setmodel(wp_flashent, "models/ftesurf/muzzle.md3");
		wp_flashent.forceshader = WP_FlashShader();
	}
};

void(vector org, float size, float roll, float fade, float flags) WP_DrawFlash =
{
	WP_PrepareFlash();
	if (!wp_flashent) return;
	wp_flashent.origin = org;
	wp_flashent.angles = [0, 0, roll];
	wp_flashent.renderflags = flags | RF_NOSHADOW;
	wp_flashent.effects = (flags & RF_VIEWMODEL) ? WP_EF_NOGUNBOB : 0i;
	wp_flashent.scale = size;
	wp_flashent.alpha = bound(0, fade, 1);
	wp_flashent.colormod = '1 1 1';
	if (flags & RF_USEAXIS) makevectors(getproperty(VF_ANGLES) + [0, 0, roll]);
	addentity(wp_flashent);
};

void() WP_FlashFrame =
{
	if (cltime >= wp_flashuntil || wp_muzzletag <= 0) return;
	WP_DrawFlash(WP_MuzzlePoint(), 1.75, wp_flashroll, (wp_flashuntil - cltime) / WP_FLASH_TIME, RF_VIEWMODEL | RF_DEPTHHACK);
};

void(float timestamp, int code, string data) WP_Event =
{
	local string path;

	wp_callbacks = wp_callbacks + 1;
	if (code == 5001i) { WP_Muzzle(); return; }
	if (code != 5004i || !strcmp(data, "") || VM_Cvar("cl_weapon_sfx") <= 0) return;
	path = WP_SoundPath(data);
	if (!strcmp(path, "")) return;
	GA_Warm(path);      // P2639: its next play skips GA_Exists's fopen
	if (GA_Emit(path, VM_Cvar("cl_weapon_sfx") * 0.8))
	{
		wp_events = wp_events + 1;
		if (strcmp(wp_soundlast, "")) strunzone(wp_soundlast);
		wp_soundlast = strzone(data);
	}
};

// Exact critically damped update: a render-rate-independent, visual-only pulse.
void() WP_KickFrame =
{
	local float dt, decay, v;
	dt = max(0, frametime); wp_kickdt = dt;
	decay = pow(2.71828182846, -20 * dt);
	v = wp_kickvel + 20 * wp_kick;
	wp_kick = (wp_kick + v * dt) * decay;
	wp_kickvel = (wp_kickvel - 20 * v * dt) * decay;
};

void(float w, float alternate) WP_Bullet =
{
	local string snd;
	local vector src, fwd, right, up;
	local float reach;
	wp_shots = wp_shots + 1;
	WP_Muzzle(); // CSS game code flashes on a confirmed bullet, not a clip event.
	if (w != FS_WEAPON_KNIFE)
	{
		if (w == FS_WEAPON_USP) snd = WP_Silenced() ? "weapons/usp/usp1.wav" : "weapons/usp/usp_unsil-1.wav";
		else if (w == FS_WEAPON_SCOUT) snd = "weapons/scout/scout_fire-1.wav";
		else snd = "weapons/glock/glock18-1.wav";
		if (w == FS_WEAPON_USP || w == FS_WEAPON_SCOUT) wp_kickvel = wp_kickvel - 108.73127; // two-degree peak
		else if (w == FS_WEAPON_GLOCK && wp_mode) wp_kickvel = wp_kickvel - 54.365635; // burst only
		GA_Emit(snd, VM_Cvar("cl_weapon_sfx") * 0.8);
	}
	else if (wp_mode)
	{
		// Server confirmed a PLAYER contact, not permission to harm them.
		GA_Emit(CF_KnifeSound(TRUE, alternate), VM_Cvar("cl_weapon_sfx") * 0.7);
		return;
	}
	// Unpunched aim is read only; this is cosmetic wall feedback, not authority.
	reach = (w == FS_WEAPON_KNIFE) ? (alternate ? 64 : 80) : 8192;
	src = pmove_org + [0, 0, getstatf(STAT_VIEWHEIGHT)];
	if (VM_IsMirroring()) src = getproperty(VF_ORIGIN);
	fwd = v_forward; right = v_right; up = v_up;
	makevectors(getproperty(VF_ANGLES));
	traceline(src, src + v_forward * reach, TRUE, world);
	v_forward = fwd; v_right = right; v_up = up;
	if (trace_fraction < 1) CF_Contact(VM_Cvar("cl_weapon_sfx"), TRUE, w == FS_WEAPON_KNIFE);
	else if (w == FS_WEAPON_KNIFE) GA_Emit(CF_KnifeSound(FALSE, alternate), VM_Cvar("cl_weapon_sfx") * 0.8);
};

void(float w, float kind) WP_Shot =
{
	if (w == FS_WEAPON_KNIFE)
	{
		if (KCAT_Knife() > 0)
		{
			if (kind == FS_WEV_ALT) WP_Animate(wp_mode ? "heavy_hit1" : "heavy_miss1", TRUE);
			else WP_Animate(strcat(wp_mode ? "light_hit" : "light_miss", (wp_shots % 2) ? "2" : "1"), TRUE);
		}
		else WP_Animate((kind == FS_WEV_ALT) ? (wp_mode ? "stab" : "stab_miss") : ((wp_shots % 2) ? "midslash2" : "midslash1"), TRUE);
	}
	else if (w == FS_WEAPON_USP) WP_Animate((wp_mode || WP_LegacyGun(w)) ? "shoot1" : "shoot1_unsil", TRUE);
	else if (w == FS_WEAPON_SCOUT)
	{
		WP_Animate("shoot", TRUE);
		wp_scopepending = wp_zoom;
		wp_zoom = 0;
		wp_rezoomat = cltime + 1.25;
	}
	else WP_Animate((kind == FS_WEV_BURST && !WP_LegacyGun(w)) ? "glock_fireburst1" : "glock_firesingle", TRUE);
	WP_Bullet(w, kind == FS_WEV_ALT);
	if (kind == FS_WEV_BURST)
	{
		wp_burstleft = 2;
		wp_burstat = cltime + 0.06;
	}
};

// Lex 23 Dec ("raise the cap ... more spring resistance"; "keep hitting a visual cap"): what a lag shows. It eases toward
// top and never stops against it.
vector(vector v, float top) WP_Soft =
{
	local float l, k;
	l = vlen(v) / top;
	if (l < 0.001) return v;
	k = pow(2.7182818, -2 * l);
	return v * ((1 - k) / (1 + k) / l);
};
// The push of a change of speed (v against its smoothed copy, tau seconds behind), units/s2. Soft-limited as a rate, so
// it is the same at any fps and a 3000 u/s ramp turn or a snapshot's jitter cannot throw the barrel about.
vector(vector v, vector smooth, float tau) WP_Push =
{
	local vector a;
	a = (v - smooth) * (1 / tau);
	return a * (2500 / (2500 + vlen(a)));
};
// A held item's lag behind the view in view axes (forward, right, up), radians: a spring k with damping c on where it
// points in the world. turn: this frame's view turn, push: a speed change's (WP_Push, view axes).
vector wp_lag, wp_lagvel;
void(float dt, vector turn, vector push, float k, float c) WP_Spring =
{
	local float n, i, h;
	n = max(1, ceil(dt / 0.006));
	h = dt / n;
	for (i = 0; i < n; i += 1)
	{
		wp_lag += turn * (1 / n);
		wp_lagvel -= (wp_lag * k + wp_lagvel * c + push * 0.0333) * h;
		wp_lag += wp_lagvel * h;
	}
	if (vlen(wp_lag) > 1.5) wp_lag = normalize(wp_lag) * 1.5;
};
// This frame's view turn as WP_Spring takes it; a snap past 100 degrees (a teleport) is none.
vector wp_turnang;
vector() WP_Turn =
{
	local vector now, d;
	now = getproperty(VF_ANGLES);
	d = now - wp_turnang;
	wp_turnang = now;
	d_x -= 360 * floor((d_x + 180) / 360);
	d_y -= 360 * floor((d_y + 180) / 360);
	if (fabs(d_x) > 100 || fabs(d_y) > 100) return '0 0 0';
	return [0, d_y * cos(now_x * 0.0174533), d_x] * 0.0174533;
};

// The weapon's place in the hands, only to look at: the walk (cl_weaponwalk.qc), and a lag behind the view when it turns.
void(entity modelent) WP_Motion =
{
	local float dt, sway;
	local vector lag, body, vel, turn;
	body = pmove_org; vel = pmove_vel;
	if (VM_IsMirroring())
	{
		body = getproperty(VF_ORIGIN);
		vel = [getstatf(STAT_FS_VELOCITY), getstatf(STAT_FS_VELOCITY + 1), getstatf(STAT_FS_VELOCITY + 2)];
		if (spc_hkok) vel = spc_hvel;
	}
	dt = cltime - wp_motiontime;
	if (!wp_motionvalid || dt < 0 || dt > 0.1 || vlen(body - wp_motionbody) > 128 + vlen(vel) * dt * 2)
	{
		wp_motionvalid = TRUE;
		WP_Turn();
		wp_lag = wp_lagvel = '0 0 0';
		Walk_Reset();
		wp_motionorg = '0 0 0'; wp_motionang = '0 0 0';
	}
	else if (dt > 0)
	{
		Walk_Step(dt, vlen([vel_x, vel_y, 0]), bound(0, VM_Cvar("cl_viewweapon_bob"), 1));
		// Lex 23 Dec: a spring; the follow before it had a stop at 3 units, and any turn past 170 degrees a second stood on it
		turn = WP_Turn();
		WP_Spring(dt, turn, '0 0 0', 190, 17);
		sway = bound(0, VM_Cvar("cl_viewweapon_sway"), 1);
		lag = WP_Soft(wp_lag, 0.95) * sway;
		// The model's y and yaw run to the left. Its pitch is inverted by the engine's r_meshpitch: up is positive.
		wp_motionorg = [walk_move_x, -walk_move_y - lag_y * 8, walk_move_z + lag_z * 8];
		wp_motionang = [walk_turn_x + lag_z * 16, -walk_turn_y - lag_y * 16, walk_turn_z + lag_y * 22];
	}
	wp_motiontime = cltime;
	wp_motionbody = body;
	modelent.origin = wp_motionorg;
	modelent.angles = wp_motionang;
};

float() WP_IsScoped =
{
	local float eligible;
	eligible = (VM_IsMirroring() || (LT_StatsAreMine() && !getstatf(STAT_FS_SPEC) && getstatf(STAT_FS_MOVETYPE) == MOVETYPE_WALK));
	return (wp_zoom > 0 && wp_ready && wp_weapon == FS_WEAPON_SCOUT &&
		VM_Weapon() == FS_WEAPON_SCOUT && VM_Cvar("cl_viewweapon") > 0 &&
		eligible && !rec_gh_on && !rec_wt_on && !rw_on);
};

// P2712: the mouse slows through your own scope as in CS:S. Only on an engine whose zoom_sensitivity_ratio says so: an
// older one does not write the change to the mouse journal, and the run's check would call the turns wrong.
float wp_sensscale;
void(float shown) WP_ScopeSens =
{
	local float s;
	s = 1;
	if (shown && !VM_IsMirroring()) if (WP_IsScoped()) if (strstrofs(cvar_description("zoom_sensitivity_ratio"), "Patch 2712", 0) >= 0)
		s = ((wp_zoom == 1) ? 40 : 15) / 90 * bound(0.05, cvar("zoom_sensitivity_ratio"), 5);
	if (s == wp_sensscale || (s == 1 && !wp_sensscale)) return;
	wp_sensscale = s;
	setsensitivityscaler(s);
};

void() WP_ScopeView =
{
	WP_ScopeSens(TRUE);
	if (!WP_IsScoped()) return;
	setproperty(VF_AFOV, (wp_zoom == 1) ? 40 : 15);
	setproperty(VF_DRAWCROSSHAIR, FALSE);
};

void(vector scr) WP_ScopeDraw =
{
	local float radius, left, top, cx, cy;
	if (!WP_IsScoped()) return;
	radius = min(scr_x, scr_y) * 0.5;
	cx = scr_x * 0.5; cy = scr_y * 0.5;
	left = cx - radius; top = cy - radius;
	if (left > 0)
	{
		drawfill('0 0 0', [left, scr_y, 0], '0 0 0', 1);
		drawfill([cx + radius, 0, 0], [left, scr_y, 0], '0 0 0', 1);
	}
	if (top > 0)
	{
		drawfill('0 0 0', [scr_x, top, 0], '0 0 0', 1);
		drawfill([0, cy + radius, 0], [scr_x, top, 0], '0 0 0', 1);
	}
	// CSS supplies one quadrant; mirrored UVs form its circular mask.
	drawsubpic([left, top, 0], [radius, radius, 0], "sprites/scope_arc", '1 1 0', '-1 -1 0', '1 1 1', 1);
	drawsubpic([cx, top, 0], [radius, radius, 0], "sprites/scope_arc", '0 1 0', '1 -1 0', '1 1 1', 1);
	drawsubpic([left, cy, 0], [radius, radius, 0], "sprites/scope_arc", '1 0 0', '-1 1 0', '1 1 1', 1);
	drawsubpic([cx, cy, 0], [radius, radius, 0], "sprites/scope_arc", '0 0 0', '1 1 0', '1 1 1', 1);
	drawfill([cx, top, 0], [1, radius * 2, 0], '0 0 0', 1);
	drawfill([left, cy, 0], [radius * 2, 1, 0], '0 0 0', 1);
};

float wp_texturewarned;
float() WP_KnifeTexturePending =
{
	local float kind;
	kind = KCAT_Knife();
	if (kind <= 0) return FALSE;
	if (strcmp(KCAT_Get(kind, KCAT_BASE), "materials/models/weapons/v_models/knife_t/knife_t.vtf")) return FALSE;
	if (!cvar_type("fs_knife_texture"))
	{
		if (!wp_texturewarned) print("Original/default T textures need the updated native client.\n");
		wp_texturewarned = TRUE;
		return FALSE;
	}
	if (cvar("fs_knife_texture") > 0) return FALSE;
	if (cvar_type("fs_legacy_viewmodels") && cvar("fs_legacy_viewmodels") < 0) return FALSE;	// no Legacy install
	WP_MountKnifeContent(-1);
	return TRUE;
};

// P1348: discard hidden presentation events, not VM preference/profile synchronization.
// All non-Legacy weapons currently use the installed CS:S pack. Probe the
// model before setmodel: a failed engine model slot is not hot-reloadable.
void() WP_RequestCSSContent =
{
	if (time < wp_css_mountnext) return;
	if (cvar_type("fs_css_weapon_assets") && cvar("fs_css_weapon_assets") < 0) return;	// failed this session; fs_css_weapon_mount retries by hand
	wp_css_mountnext = time + 5;
	if (cvar_type("fs_css_weapon_assets"))
		localcmd("fs_css_weapon_mount\ncss_weapon_mount_done\n");
	else
		print("Weapon content unavailable. Install Counter-Strike: Source and mount it with fs_load, or update the client for automatic mounting.\n");
};

float wp_portalholster, wp_holdwire;

// *held is a state, not a queued command: only animate an edge on the same
// visible weapon. A shot or switch always wins. Don't poison wp_ready on a
// Legacy pack that lacks its own reload clip.
void(float w, float seq) WP_ReloadGesture =
{
	local float held, last;
	local string clip;
	last = wp_holdwire;
	wp_holdwire = 0;
	if (!VM_ReloadTime(w)) return;
	held = stof(getplayerkeyvalue(vm_active ? vm_target : player_localnum, "*held"));
	wp_holdwire = held;
	if (floor(held / 128) == floor(last / 128) || (held & 63) != w || (last & 63) != w || seq != wp_sequence ||
	    wp_weapon != w || wp_drawing || !wp_ready) return;
	clip = "reload";
	if (!WP_LegacyGun(w))
	{
		if (w == FS_WEAPON_GLOCK) clip = "glock_reload";
		else if (w == FS_WEAPON_USP && !wp_mode) clip = "reload_unsil";
	}
	if (frameforname(wp_ent.modelindex, clip) < 0)
	if (frameforname(wp_ent.modelindex, strcat("@", clip)) < 0) return;
	WP_Animate(clip, TRUE, 0.2);
};

void() WP_OverviewFrame =
{
	wp_weapon = wp_portalholster = wp_holdwire = 0;
	wp_ready = wp_drawing = wp_motionvalid = FALSE;
	wp_until = wp_flashuntil = wp_burstleft = wp_burstat = 0;
	wp_kick = wp_kickvel = wp_zoom = wp_scopepending = wp_ownzoom = wp_rezoomat = 0;
	wp_restorezoom = FALSE;
	wp_sequence = VM_Event();
	vm_pendinginspect = FALSE;
	WP_FireClear();
};

// Draw the same tapered, banded staff in the hand and in first person. The
// three facets face the viewer so even a nearly end-on shaft stays readable.
#define DRAWFLAG_VIEWMODEL 0x4000       // engine Patch 2471: drawn last, as the held models are; an older engine ignores it
float wp_stickflags;                    // DRAWFLAG_VIEWMODEL while WP_Stick draws the first-person staff
void(vector a, vector b, vector edge, float radius, vector tint, float alpha) Stick_Band =
{
	local float i, x, y;
	local vector colour;
	local string shader;
	// The empty polygon shader is fill_trans, even at full alpha. Give a solid world bat
	// depth like its owner before the window blends. Leave the aura mask, fades and FP alone.
	shader = wp_stickshader;
	if (!strlen(shader) && !wp_stickflags && alpha >= 1) shader = "fill_opaque";
	for (i = 0; i < 3; i += 1)
	{
		x = i == 0 ? -1 : (i == 1 ? -0.55 : 0.45);
		y = i == 0 ? -0.55 : (i == 1 ? 0.45 : 1);
		colour = tint * (i == 0 ? 0.48 : (i == 1 ? 1 : 0.72));
		R_BeginPolygon(shader, DRAWFLAG_TWOSIDED | wp_stickflags);
		R_PolygonVertex(a + edge * x, '0 0 0', colour, alpha);
		R_PolygonVertex(a + edge * y, '0 0 0', colour, alpha);
		R_PolygonVertex(b + edge * (radius * y), '0 0 0', colour, alpha);
		R_PolygonVertex(b + edge * (radius * x), '0 0 0', colour, alpha);
		R_EndPolygon();
	}
};

// Lex 23 Dec ("hand viewmodels ... hold the ball and bat"): a glove in first person: a fist (s across) round `along` at c,
// its cuff and sleeve running out along `arm` toward the screen's edge, in the side's colour.
void(vector c, vector along, vector arm, float s, vector sleeve) Stick_Glove =
{
	local vector eye, edge;
	eye = getproperty(VF_ORIGIN);
	edge = normalize(crossproduct(along, c - eye)) * s;
	Stick_Band(c - along * (s * 0.85), c + along * (s * 0.85), edge * 1.2, 1, '0.16 0.15 0.15', 1);
	Stick_Band(c - along * (s * 0.35) + arm * (s * 0.4), c + along * (s * 0.55) + arm * (s * 0.4), edge * 0.7, 1, '0.27 0.25 0.24', 1);   // knuckles
	edge = normalize(crossproduct(arm, c - eye)) * s;
	Stick_Band(c + arm * (s * 0.7), c + arm * (s * 1.9), edge * 0.95, 1.05, '0.85 0.85 0.85', 1);     // cuff
	Stick_Band(c + arm * (s * 1.9), c + arm * (s * 10), edge, 1.35, sleeve, 1);
};
// The sleeves' colour: the side of the player whose view this is.
float fp_replay;         // P2806: the round replay's view: whose hands (slot + 1), 0 this view's own
vector() Stick_Sleeve =
{
	local float s;
	s = (Spec_Active() && spc_stat > 0) ? spc_stat - 1 : player_localnum;
	if (fp_replay) s = fp_replay - 1;
	return (btl_on && Battle_TeamOf(s)) ? Battle_SlotInk(s) * 0.8 : '0.42 0.44 0.48';
};

// P2652 (Lex: "not as chunky as the robots arms and hands"; "follow the colour of your body?"): the robot's own arm holds
// the bat or the ball in first person: its model with every other bone at zero size (each vertex hangs on one bone, no
// triangle joins two), in the viewed player's colours and paint. World vectors, under the view's
// makevectors. c: the fist's middle; fw: along what it grips; h: from the fist to the wrist; root: where the shoulder would be.
#define FPARM_SCALE 0.72      // the bat is drawn at 0.6
entity fp_arm[8];             // P2806: the second four are the round replay's
vector(vector d) Stick_ViewVec = { return [d * v_forward, -(d * v_right), d * v_up]; };
void(entity e, float bone, vector org, vector fw, vector up) Stick_ArmBone =
{
	local vector rt;
	rt = normalize(crossproduct(fw, up));
	fw = crossproduct(up, rt);
	skel_set_bone(e.skeletonindex, bone, Stick_ViewVec(org - getproperty(VF_ORIGIN)) * (1 / FPARM_SCALE), Stick_ViewVec(fw), Stick_ViewVec(rt), Stick_ViewVec(up));
};
// Part k (0 the arm, 1 the hand: its white glove takes no side's tint) of the right (0) or left (1) arm.
entity(float k, float left, float slot) Stick_ArmPart =
{
	local entity e;
	local float i, n;
	k = k * 2 + left + (fp_replay ? 4 : 0);
	e = fp_arm[k];
	if (e) if (e.modelindex != qp_mi)
	{
		if (e.skeletonindex) skel_delete(e.skeletonindex);
		remove(e);
		e = fp_arm[k] = world;
	}
	if (!e)
	{
		e = fp_arm[k] = spawn();
		setmodelindex(e, qp_mi);
		e.skeletonindex = skel_create(qp_mi, 1);
		n = skel_get_numbones(e.skeletonindex);
		for (i = 1; i <= n; i += 1) skel_set_bone(e.skeletonindex, i, '0 0 0', '0 0 0', '0 0 0', '0 0 0');
		e.scale = FPARM_SCALE;
		e.origin = e.angles = '0 0 0';
		e.effects = WP_EF_NOGUNBOB;
		e.renderflags = RF_VIEWMODEL | RF_DEPTHHACK | RF_NOSHADOW | QP_SWAPCOLORS;
		if (fp_replay) e.renderflags = RF_USEAXIS | RF_NOSHADOW | QP_SWAPCOLORS;      // in the world: the main view may be an outside one, without view models
	}
	e.colormap = Battle_Colormap(slot);
	Battle_BodyLight(e);
	if (k % 4 >= 2) e.colormod = '0 0 0';
	e.skin = RM_Paint(slot);
	return e;
};
float(float left, vector c, vector fw, vector h, vector root) Stick_RobotArm =
{
	local entity arm, hand;
	local float i, slot;
	local vector wrist, elbow, d, u;
	if (!qp_ragman || !rm_articulated || !qp_mi) return FALSE;
	left = left ? 1 : 0;
	slot = (Spec_Active() && spc_stat > 0) ? spc_stat : player_localnum + 1;
	if (fp_replay) slot = fp_replay;
	arm = Stick_ArmPart(0, left, slot);
	hand = Stick_ArmPart(1, left, slot);
	if (!arm.skeletonindex || !hand.skeletonindex) return FALSE;
	fw = normalize(fw);
	h = normalize(h - fw * (fw * h));
	wrist = c + h * (2.4 * FPARM_SCALE);
	d = normalize(root - v_up * 5 - wrist);
	elbow = wrist + d * (11 * FPARM_SCALE);
	u = normalize(root - elbow);
	i = rm_arm + (left ? 0 : 3);
	Stick_ArmBone(arm, i, elbow + u * (11 * FPARM_SCALE), fw, u);
	Stick_ArmBone(arm, i + 1, elbow, fw, d);
	Stick_ArmBone(hand, i + 2, wrist, fw, h);
	if (fp_replay)
	{	// the axes carry the size (cl_ballplayer.qc)
		u = getproperty(VF_ORIGIN);
		setorigin(arm, u); setorigin(hand, u);
		v_forward *= FPARM_SCALE; v_right *= FPARM_SCALE; v_up *= FPARM_SCALE;
		addentity(arm);
		addentity(hand);
		return TRUE;
	}
	if (vm_capfov) setproperty(VM_FOVPROPERTY, cvar("fov"));     // at the world's field of view, as the bat's polygons are
	addentity(arm);
	addentity(hand);
	return TRUE;
};
// A hand: the robot's arm, or the drawn glove for another player model.
void(float left, vector c, vector fw, vector h) Stick_Hand =
{
	local vector root;
	makevectors(getproperty(VF_ANGLES));     // a drawn ball leaves its spin's axes in v_forward
	root = getproperty(VF_ORIGIN) + v_right * (left ? -10 : 10) - v_up * 17 - v_forward * 3;
	if (!Stick_RobotArm(left, c, fw, h, root)) Stick_Glove(c, fw, h, 1.55, Stick_Sleeve());
};

void(float w, vector grip, vector dir, float scale, float alpha) Stick_Draw =
{
	local vector edge, trim, wood, tip;
	edge = normalize(crossproduct(dir, grip - getproperty(VF_ORIGIN))) * (1.65 * scale);
	trim = w == FS_WEAPON_ADMINSTICK ? '1 0.76 0.12' : '0.95 0.72 0.44';
	wood = w == FS_WEAPON_ADMINSTICK ? '0.5 0.15 0.09' : '0.64 0.36 0.15';
	dir *= scale;
	tip = grip + dir * (Stick_Length(w) - STICK_HAND);
	if (w == FS_WEAPON_BAT)
	{
		// Turned ash: knob, wrapped handle, red tape, flare, striped barrel and end grain.
		wood = '0.97 0.71 0.42'; trim = '0.86 0.09 0.04';
		Stick_Band(grip - dir * 7, grip - dir * 5, edge * 1.45, 1, wood, alpha);
		Stick_Band(grip - dir * 5, grip + dir * 12, edge, 1, '0.15 0.10 0.08', alpha);
		Stick_Band(grip + dir * 12, grip + dir * 14, edge, 1, trim, alpha);
		Stick_Band(grip + dir * 14, tip - dir * 22, edge, 2.05, wood, alpha);
		Stick_Band(tip - dir * 22, tip - dir * 7, edge * 2.05, 1, wood, alpha);
		Stick_Band(tip - dir * 7, tip - dir * 5, edge * 2.05, 1, trim, alpha);
		Stick_Band(tip - dir * 5, tip - dir * 1.5, edge * 2.05, 1, wood, alpha);
		Stick_Band(tip - dir * 1.5, tip, edge * 2.05, 0.72, wood * 0.72, alpha);
		return;
	}
	if (w == FS_WEAPON_ADMINSTICK)
	{
		// Flared guard, lacquered shaft and a blunt gold button.
		Stick_Band(grip - dir * 9, grip + dir * 6, edge, 1, '0.21 0.10 0.06', alpha);
		Stick_Band(grip + dir * 6, grip + dir * 12, edge * 4.5, 0.46, trim, alpha);
		Stick_Band(grip + dir * 12, tip - dir * 10, edge * 2.07, 0.48, wood, alpha);
		Stick_Band(tip - dir * 10, tip - dir * 3, edge, 1.48, trim, alpha);
		Stick_Band(tip - dir * 3, tip, edge * 1.48, 0.55, trim, alpha);
		return;
	}
	Stick_Band(grip - dir * 8, grip + dir * 6, edge, 1, '0.19 0.11 0.07', alpha);
	Stick_Band(grip + dir * 6, grip + dir * 8, edge, 1, trim, alpha);
	Stick_Band(grip + dir * 8, tip - dir * 6, edge, 0.76, wood, alpha);
	Stick_Band(tip - dir * 6, tip, edge * 0.76, 1, trim, alpha);
};

// P2488: each weapon's crack (tools/stick_sounds.py); a client whose release lacks
// the file (lobby csprogs ahead of it) falls back to homerun.wav.
#define STICK_EMITTERS 8
entity stick_emit[STICK_EMITTERS];
float stick_sndready;
string stick_crack_bat, stick_crack_wood, stick_crack_stick;
.float stick_until, stick_pitch;    // cltime the emitter's sound ends; its pitch

string(string want) Stick_SoundFile =
{
	local float h, n;
	n = 0;
	h = search_begin(strcat("sound/", want), TRUE, TRUE);
	if (h >= 0) { n = search_getsize(h); search_end(h); }
	if (n <= 0) want = "ragman/homerun.wav";
	precache_sound(want);
	return strzone(want);
};

// With s_doppler the mixer replaces a placed sound's rate every frame with
// 1 + s_doppler * dir.(listener vel + source vel) / 9000 (snd_dma.c SND_Spatialize).
// As SurfSfx_Place does, the followed emitter's velocity cancels the listener's and
// carries the pitch along the current ear-to-contact direction (Stick_SoundFrame).
void(entity e) Stick_Doppler =
{
	local float dop;
	dop = cvar("s_doppler");
	e.velocity = '0 0 0';
	if (dop) e.velocity = normalize(e.origin - SurfSfx_EarOrigin()) * ((e.stick_pitch - 1) * 9000 / dop) - pmove_vel;
};

// pointsound has no pitch: sound() from an emitter placed at the contact, held
// (stick_until) while its sound plays, since a followed sound moves with it. One
// fixed channel each: when all are busy, the reused one cuts its old sound off.
void(vector pos, string samp, float vol, float atten, float pitch, float length) Stick_Play =
{
	local entity e;
	local float i;
	e = world;
	for (i = 0; i < STICK_EMITTERS; i += 1)
	{
		if (!stick_emit[i]) stick_emit[i] = spawn();
		if (!e || stick_emit[i].stick_until < e.stick_until) e = stick_emit[i];
	}
	setorigin(e, pos);
	e.stick_pitch = pitch;
	e.stick_until = cltime + length / pitch;
	Stick_Doppler(e);
	sound(e, CHAN_ITEM, samp, vol, atten, rint(pitch * 100), SOUNDFLAG_FOLLOW);
};

// Each frame, once the main view's camera is final (cl_main.qc, before renderscene).
// Lex 23 Dec ("reverb on the hit ... make it sound bigger"): the hits with a stadium tail, <name>_big.wav from
// tools/battle_reverb.py. A release without them (lobby csprogs ahead of it): the dry hit and three fading echoes.
#define STICK_TAPS 9
vector stick_tappos[STICK_TAPS];
float stick_tapat[STICK_TAPS], stick_tapvol[STICK_TAPS], stick_tapn;
string stick_tapsnd[STICK_TAPS];
string stick_bigs;      // the _big files this install has, space separated (Stick_SoundInit)
string(string dry) Stick_Big =
{
	local string big;
	big = strcat(substring(dry, 0, strlen(dry) - 4), "_big.wav");
	return (strstrofs(stick_bigs, strcat(" ", big, " ")) >= 0) ? big : "";
};
void(vector pos, string dry, float vol, float atten, float pitch, float length) Stick_HitSound =
{
	local string big;
	local float i, k;
	big = Stick_Big(dry);
	if (big != "") { Stick_Play(pos, big, vol, atten, pitch, length + 1.6); return; }
	Stick_Play(pos, dry, vol, atten, pitch, length);
	for (i = 0; i < 3; i += 1)
	{
		k = stick_tapn; stick_tapn = (stick_tapn + 1) % STICK_TAPS;
		if (stick_tapsnd[k] != "") strunzone(stick_tapsnd[k]);
		stick_tapsnd[k] = strzone(dry);
		stick_tappos[k] = pos;
		stick_tapat[k] = cltime + (i == 0 ? 0.075 : (i == 1 ? 0.16 : 0.27));
		stick_tapvol[k] = vol * (i == 0 ? 0.32 : (i == 1 ? 0.2 : 0.11));
	}
};
void() Stick_SoundFrame =
{
	local float i;
	for (i = 0; i < STICK_EMITTERS; i += 1)
		if (stick_emit[i]) if (stick_emit[i].stick_until > cltime) Stick_Doppler(stick_emit[i]);
	for (i = 0; i < STICK_TAPS; i += 1)
		if (stick_tapat[i]) if (cltime >= stick_tapat[i])
		{
			if (cltime - stick_tapat[i] < 0.5) pointsound(stick_tappos[i], stick_tapsnd[i], stick_tapvol[i], 0.5);
			stick_tapat[i] = 0;
		}
};

// _bat2 is session userinfo an older csprogs never clears; it must not outlive this
// one, or a later server whose csprogs predates STICK_EV_HIT would get it (fatal there).
void() Stick_Shutdown =
{
	if (checkbuiltin(setlocaluserinfo)) setlocaluserinfo(0, "_bat2", "");
	else localcmd("setinfo _bat2 \"\"\n");
};

void() Stick_SoundInit =
{
	local float h, n;
	local string s;
	if (stick_sndready) return;
	stick_sndready = TRUE;
	stick_crack_bat = Stick_SoundFile("ragman/crack_bat.wav");
	stick_crack_wood = Stick_SoundFile("ragman/crack_wood.wav");
	stick_crack_stick = Stick_SoundFile("ragman/crack_stick.wav");     // P2492
	precache_sound("ragman/swing.wav");
	stick_bigs = " ";
	for (h = 0; h < 6; h += 1)
	{
		s = (h == 0) ? "crack_bat" : (h == 1 ? "crack_wood" : (h == 2 ? "crack_stick" : (h == 3 ? "homerun" : (h == 4 ? "impact2" : "ball_fire"))));
		s = strcat("ragman/", s, "_big.wav");
		n = search_begin(strcat("sound/", s), TRUE, TRUE);
		if (n < 0) continue;
		if (search_getsize(n) > 0) { precache_sound(s); stick_bigs = strcat(stick_bigs, s, " "); }
		search_end(n);
	}
	stick_bigs = strzone(stick_bigs);
};

// Both sounds are server events, not viewmodel effects. A hidden gun, freecam
// or an opted-out ragdoll must not silence (or double up) a nearby hit.
// rich (STICK_EV_HIT): the weapon picks the crack, and a hit farther out along
// the shaft (the harder launch) is louder and brighter.
// P2553 (Lex: the swinger heard it a round trip late): your predicted swing's touch of the world, by the server's own
// samples (sv_stick.qc Stick_Sample/Stick_WorldTouch: the shaft at each age, once a swing) on your predicted body.
// Lex 23 Dec: a batted ragdoll cracks and flashes as a body hit does (Stick_SoundEvent), on this screen only.
void(vector at, float w) Stick_RagCrack =
{
	local float vol;
	RM_StickHit(at);
	vol = bound(0, cvar("cl_weapon_sfx"), 1) * 0.8;
	if (!vol) return;
	Stick_SoundInit();
	Stick_HitSound(at, w == FS_WEAPON_BAT ? stick_crack_bat : (w == FS_WEAPON_ADMINSTICK ? stick_crack_wood : stick_crack_stick), vol, 0.8, 0.95, 1.08);
};

.float bomb_st, bomb_who;        // cl_bomb.qc
entity bomb_cur;
float wp_wtouchat, wp_wsample, wp_wswing, wp_btouchat;
// P2794 (Lex: "it feels 'snappy' and if you hit it on your screen, I would prefer if you get the hit"): Battle Surf's hit
// zone (sh_defs.qc Stick_InFront) against the bodies as drawn, every frame of your swing: the crack and flash at once,
// the server's echo skipped (Stick_SoundEvent). The server tests what this screen drew, further out (sv_stick.qc).
float wp_fswing;
float wp_fage;                  // the age it was last asked at, for the way since then
void(float w, float age) WP_SwingFront =
{
	local float i, d, best, h, who, k, n, back, gap;
	local entity e;
	local vector chest, look, feet, at, point, mn, rel, off;
	gap = (age > wp_fage && age - wp_fage < 0.25) ? age - wp_fage : 0;
	wp_fage = age;
	if (wp_fswing == wp_swingat || age < STICK_HIT0 || age > STICK_HIT1) return;
	if (!Battle_TeamOf(player_localnum) || Battle_OutOf(player_localnum) || Spec_Active()) return;
	if (btl_state == BTL_FREEZE || Battle_DizzyLeft(player_localnum) > 0) return;
	chest = Battle_Chest(pmove_org, Battle_MeDucked());
	look = getproperty(VF_CL_VIEWANGLES);
	best = STICK_NOFRONT;
	who = 0;
	point = '0 0 0';
	for (i = 0; i < QP_NET_SLOTS; i += 1)
	{
		if (i == player_localnum || !btl_slon[i] || !btl_slteam[i] || btl_slout[i]) continue;
		if (!btl_ffa) if (btl_slteam[i] == btl_slteam[player_localnum]) continue;
		if (btl_bomb)
		{	// P2895: as the server's Battle_Hittable: not twice over (BTL_BATIMM after it), nor whoever has the bomb
			if (Battle_DizzyLeft(i) > 0 || time < btl_dzend[i] + 1.5) continue;
			if (bomb_cur) if (bomb_cur.bomb_st != BOMB_FLY) if (bomb_cur.bomb_who == i + 1) continue;
		}
		e = Body_Find(i);
		if (!e) continue;
		d = (e.pb_rfl & PBF_DUCKED) != 0;
		feet = QP_Feet(e.pb_rorg, d);
		at = Battle_Chest(e.pb_rorg, d);
		h = at_z + 17 - feet_z;
		mn = feet - '16 16 0';
		rel = e.pb_mvel - pmove_vel;
		// this frame, and every 24 units they came nearer since the last one (3000 u/s at 60 fps is 50 a frame)
		n = bound(1, ceil(vlen(rel) * min(gap, age - STICK_HIT0) / 24), 12);
		d = STICK_NOFRONT;
		off = '0 0 0';
		for (k = 0; k < n && d == STICK_NOFRONT; k += 1)
		{
			back = min(gap, age - STICK_HIT0) * (k / n);
			off = rel * -back;
			d = Stick_InFront(chest, look, mn + off, mn + off + [32, 32, h], Stick_Front(w) + Stick_FrontFast(rel), at);
		}
		if (d >= best) continue;
		mn += off;
		traceline(chest, at, MOVE_NOMONSTERS, Battle_Probe());
		if (trace_fraction < 1)
		{
			traceline(chest, mn + [16, 16, h * 0.5], MOVE_NOMONSTERS, Battle_Probe());
			if (trace_fraction < 1) continue;
		}
		best = d; who = i + 1; point = at;
	}
	if (!who) return;
	wp_fswing = wp_swingat;
	wp_wsample = STICK_SWING;       // it ends this swing: no wall after it
	btl_predkoat = time;
	btl_predkov = who;
	RM_StickHit(point);
	Stick_SoundInit();
	Stick_HitSound(point, w == FS_WEAPON_BAT ? stick_crack_bat : (w == FS_WEAPON_ADMINSTICK ? stick_crack_wood : stick_crack_stick),
	               bound(0, cvar("cl_weapon_sfx"), 1), 0.8, 1, 1.08);
	if (cvar("developer") >= 2) print(sprintf("stick: shown hit on %g at %.3f, %.0f away, closing %.0f\n", who, age, best, vlen(Body_Find(who - 1).pb_mvel - pmove_vel)));
};
void() WP_SwingWorldFrame =
{
	local float w, age, i, t, len, a0, sp, pit;
	local vector chest, look, grip, dir, angle, hand, body, push, at;
	if (!wp_swingat) return;
	if (wp_wswing != wp_swingat) { wp_wswing = wp_swingat; wp_wsample = STICK_WINDUP; }
	w = getstatf(STAT_ACTIVEWEAPON);
	if (!Stick_IsWeapon(w)) return;
	if (btl_on) WP_SwingFront(w, cltime - wp_swingat);
	age = min(cltime - wp_swingat, STICK_WINDUP + STICK_DRIVE);
	if (age <= wp_wsample) return;
	chest = Battle_Chest(pmove_org, Battle_MeDucked());
	look = getproperty(VF_CL_VIEWANGLES);
	pit = look_x - 360 * floor((look_x + 180) / 360);
	look_x = Stick_Pitch(look_x);
	len = Stick_Length(w) - STICK_HAND;
	a0 = wp_wsample;
	wp_wsample = age;
	for (i = 1; i <= 8; i += 1)
	{
		t = a0 + (age - a0) * (i / 8);
		angle = Stick_Frame(w, t, wp_swingalt, look_x, hand, body);
		makevectors([0, look_y, 0]);
		grip = chest + v_forward * hand_x - v_right * hand_y + v_up * hand_z;
		makevectors([angle_x, look_y + angle_y, 0]);
		dir = v_forward;
		push = wp_swingalt ? v_right : -v_right;
		traceline(chest, grip, MOVE_NOMONSTERS, Battle_Probe());
		if (trace_fraction < 1) return;      // the hands through a wall touch nothing (Stick_Clear)
		// Lex 23 Dec: your swing bats the ragdolls on your screen (as sv_stick.qc Stick_Sample launches a body)
		sp = 58 * sqrt(len + STICK_HAND);
		push = normalize(push + [dir_x, dir_y, 0] * 0.32) * sp + [0, 0, sp * 0.59];
		at = QP_BatRagdolls(grip, dir, len, push, w, wp_swingat, chest + [0, 0, 9], pit);
		if (at != '0 0 0') Stick_RagCrack(at, w);
		if (btl_on) if (wp_btouchat != wp_swingat) if (Battle_PredBatBall(grip, dir, len, age - t)) wp_btouchat = wp_swingat;     // P2563
		if (wp_wtouchat == wp_swingat) continue;
		tracebox(grip, '-1 -1 -1', '1 1 1', grip + dir * len, MOVE_NOMONSTERS | 512, Battle_Probe());
		if (trace_startsolid || trace_allsolid || trace_fraction >= 1) continue;
		wp_wtouchat = wp_swingat;
		CF_Contact(VM_Cvar("cl_weapon_sfx"), TRUE, FALSE, TRUE);
		if (cvar("developer") >= 2) print(sprintf("stick: your swing touched the world at %v (shown)\n", trace_endpos));
	}
};

// P2550 (Lex): a swing's touch of the world (sv_stick.qc Stick_WorldTouch): the surface's CS:S impact, as a bullet's,
// with its chips and no hole; yours unplaced, and shown already when your swing was (P2553).
void() Stick_WallEvent =
{
	local float who, w, bz, byaw;
	local vector at, n;
	who = readbyte(); w = readbyte();
	at_x = readfloat(); at_y = readfloat(); at_z = readfloat();
	bz = readbyte(); byaw = readbyte();
	if (who == player_localnum + 1) if (cltime - wp_wtouchat < 1) return;
	n = Stick_NormalFrom(bz, byaw);
	traceline(at + n * 4, at - n * 8, MOVE_NOMONSTERS, world);
	CF_Contact(VM_Cvar("cl_weapon_sfx"), who == player_localnum + 1, FALSE, TRUE);
	if (cvar("developer") >= 2) print(sprintf("stick: %g's weapon %g touched the world at %v\n", who, w, at));
};

void(float rich) Stick_SoundEvent =
{
	local float owner, victim, volume, w, along, s, pitch;
	local vector pos;
	local string samp;
	owner = readbyte(); victim = readbyte();
	pos_x = readfloat(); pos_y = readfloat(); pos_z = readfloat();
	w = along = 0;
	if (rich) { w = readbyte(); along = readbyte(); }
	if (owner < 1 || owner > QP_NET_SLOTS || victim > QP_NET_SLOTS) return;
	if (getstatf(STAT_FS_TIMERSTATE) == TS_RUNNING) if (owner != player_localnum + 1) if (victim != player_localnum + 1) return;     // P2622: the server sends a runner its own
	// The crack this client played when its own bat met the ball, the bomb or (P2794) a player: not again. Each is
	// forgotten here, or when the server did not count it, so no confirmed hit after it goes silent.
	if (btl_predkoat) if (owner == player_localnum + 1) if (victim == btl_predkov)
		if (time >= btl_predkoat) if (time - btl_predkoat < 1.5) { btl_predkoat = 0; return; }
	if (btl_predhitat && owner == player_localnum + 1 && victim == owner)
	if (time >= btl_predhitat && time - btl_predhitat < 1.5) { btl_predhitat = 0; return; }
	// Only a confirmed contact produces a flash, even with sounds muted.
	if (victim) RM_StickHit(pos);
	if (owner != player_localnum + 1 && !cvar("sfx_lobby")) return;
	volume = bound(0, cvar("cl_weapon_sfx"), 1);
	if (!volume) return;
	if (!victim) if (owner == player_localnum + 1) if (wp_swingsound) if (cltime - wp_swingat < WP_SwingWindow())
	{	// P2500: this swing's whoosh played on the click
		wp_swingsound = FALSE;
		return;
	}
	if (!rich)
	{
		if (victim) pointsound(pos, "ragman/homerun.wav", volume, 0.8);
		else pointsound(pos, "ragman/swing.wav", volume * 0.62, 1);
		if (cvar("developer") >= 2) print(sprintf("stick: sound %g -> %g at %v\n", owner, victim, pos));
		return;
	}
	Stick_SoundInit();
	s = 1;
	if (along < 255 && Stick_IsWeapon(w)) s = bound(0, along / (Stick_Length(w) - STICK_HAND), 1);
	if (victim)
	{
		samp = w == FS_WEAPON_BAT ? stick_crack_bat : (w == FS_WEAPON_ADMINSTICK ? stick_crack_wood : stick_crack_stick);
		pitch = (0.9 + 0.12 * s) * (w == FS_WEAPON_ADMINSTICK ? 0.8 : 1);
		volume = volume * (0.62 + 0.38 * s);
		Stick_HitSound(pos, samp, volume, 0.8, pitch, !strcmp(samp, "ragman/crack_wood.wav") ? 0.46 : (!strcmp(samp, "ragman/crack_stick.wav") ? 0.42 : 1.08));    // bat 1.05 s, homerun.wav 1.08
	}
	else
	{
		samp = "ragman/swing.wav";
		pitch = w == FS_WEAPON_BAT ? 1.08 : (w == FS_WEAPON_ADMINSTICK ? 0.86 : 1);
		volume = volume * 0.62;
		Stick_Play(pos, samp, volume, 1, pitch, 0.38);
	}
	if (cvar("developer") >= 2)
		print(sprintf("stick: sound %g -> %g weapon %g along %g sample %s volume %.2f pitch %.2f\n", owner, victim, w, along, samp, volume, pitch));
};

// The admin lance stays low and drives forward from a tucked grip; it meets
// the server path (Stick_Yaw/Stick_Handle) inside the contact window.
vector(float age, float alt, __out vector handle, __out float turn, __out float load) Stick_LancePose =
{
	local vector cock, angle, draw;
	local float hand, edge, finish, yaw, t, mix;
	hand = alt ? -1 : 1;
	finish = STICK_WINDUP + STICK_DRIVE;
	draw = '10 -4 -5';
	if (age <= 0 || age >= STICK_SWING)
	{
		handle = draw;
		turn = -19;
		load = 0;
		return '-5 0 0';
	}
	if (age >= STICK_WINDUP && age <= finish)
	{
		yaw = Stick_Yaw(age, alt);
		handle = Stick_Handle(FS_WEAPON_ADMINSTICK, yaw);
		t = (age - STICK_WINDUP) / STICK_DRIVE;
		mix = RM_Ease(t + 0.36 * t * (1 - t));
		turn = -19 + hand * 30 * (2 * mix - 1);
		load = 0.55 + 0.45 * sin(3.141593 * t);
		return [0, yaw, 0];
	}
	edge = age < STICK_WINDUP ? -hand : hand;
	t = age < STICK_WINDUP ? age / STICK_WINDUP : (STICK_SWING - age) / (STICK_SWING - finish);
	mix = RM_Ease(t / 0.66);
	t = max(0, (t - 0.66) / 0.34);
	yaw = edge * STICK_ANGLE;
	cock = [2, yaw, 0];
	angle = '-5 0 0' + (cock - '-5 0 0') * mix;
	handle = draw + ([7, 7 * edge - 3, -5] - draw) * mix;
	handle += (Stick_Handle(FS_WEAPON_ADMINSTICK, yaw) - handle) * t;
	turn = -19 + edge * (31 * mix - t);
	load = 0.33 * mix + 0.22 * t;
	return angle + ([0, yaw, 0] - angle) * t;
};

// [pitch, yaw] of the shaft relative to the look, with the view pitch
// applied; the bat and long stick follow the shared Stick_Frame keys.
vector(float w, float age, float alt, float pitch, __out vector handle, __out float turn, __out float load) Stick_Pose =
{
	local vector angle, body;
	local float m;
	if (w == FS_WEAPON_ADMINSTICK)
	{	// the hands tip with the swing, not at rest
		angle = Stick_LancePose(age, alt, handle, turn, load);
		m = min(RM_Ease(age / STICK_WINDUP), RM_Ease((STICK_SWING - age) / (STICK_SWING - STICK_WINDUP - STICK_DRIVE)));
		return Stick_Tip(angle, Stick_Pitch(pitch), m, handle);
	}
	angle = Stick_Frame(w, age, alt, pitch, handle, body);
	turn = body_x;
	load = body_y;
	return angle;
};

// Lex 23 Dec ("across the screen ... a big wide swing"; "a weird wrist movement"): the first-person swing has its own keys,
// in view axes. [yaw right of the view (unwrapped), pitch up, time] of the shaft and grip = forward, right, up of the eye.
// The barrel loads off the right edge, crosses the whole view, leaves past the left edge, and comes back round below it to
// the shoulder. A right click goes under to the left first and swings back across. Keys 4-6 are the server's contact
// window, where Stick_ViewPose aims the shaft itself. set: 0 bat and long stick, 1 lance.
#define SV_KEYS 11
#define SV_KEY(y, p, t, f, r, u) { a = [y, p, t]; grip = [f, r, u]; }
vector(float set, float alt, float k, __out vector grip) Stick_ViewKey =
{
	local vector a;
	k = bound(0, k, SV_KEYS);
	if (set)
	{
		if (k == 0) SV_KEY(4, 12, 0, 11.2, 6.7, -8.4)
		else if (k == 11) SV_KEY(4, 12, STICK_SWING, 11.2, 6.7, -8.4)
		else if (alt)
		{
			if (k == 1) SV_KEY(-4, 13, 0.031, 11, 3, -9)
			else if (k == 2) SV_KEY(-30, 11, 0.061, 11, -5, -9)
			else if (k == 3) SV_KEY(-57, 9, 0.089, 11, -7, -8.6)
			else if (k == 4) SV_KEY(-61, 8, 0.11, 11.5, -4, -8.2)
			else if (k == 5) SV_KEY(0, 10, 0.18, 12.5, 6, -8.4)
			else if (k == 6) SV_KEY(61, 8, 0.25, 10.5, 13, -8.6)
			else if (k == 7) SV_KEY(88, 9, 0.315, 10.5, 15, -9)
			else if (k == 8) SV_KEY(86, 13, 0.39, 11, 14.5, -9.5)
			else if (k == 9) SV_KEY(56, 15, 0.48, 11.4, 11.5, -9.2)
			else SV_KEY(22, 13, 0.57, 11.3, 8, -8.6)
		}
		else if (k == 1) SV_KEY(12, 14, 0.031, 11, 8.5, -8.6)
		else if (k == 2) SV_KEY(38, 12, 0.061, 11, 10.5, -8.8)
		else if (k == 3) SV_KEY(58, 9, 0.089, 11.3, 8, -8.6)
		else if (k == 4) SV_KEY(61, 8, 0.11, 11.5, 4, -8.2)
		else if (k == 5) SV_KEY(0, 10, 0.18, 12.5, -6, -8.4)
		else if (k == 6) SV_KEY(-61, 8, 0.25, 10.5, -13, -8.6)
		else if (k == 7) SV_KEY(-88, 9, 0.315, 10.5, -14.5, -9)
		else if (k == 8) SV_KEY(-82, 12, 0.39, 11, -11, -10)
		else if (k == 9) SV_KEY(-48, 14, 0.48, 11.4, -3, -9.6)
		else SV_KEY(-14, 13, 0.57, 11.3, 4, -8.8)
		return a;
	}
	if (k == 0) SV_KEY(102, 50, 0, 18.5, 17, -10.4)
	else if (k == 11) SV_KEY(alt ? 462 : -258, 50, STICK_SWING, 18.5, 17, -10.4)
	else if (alt)
	{
		if (k == 1) SV_KEY(140, 46, 0.031, 16.5, 12, -13.5)
		else if (k == 2) SV_KEY(205, 26, 0.058, 13, 0, -17)
		else if (k == 3) SV_KEY(256, 24, 0.089, 15, -11, -9)
		else if (k == 4) SV_KEY(288, 15, 0.11, 15, -4, -7.8)
		else if (k == 5) SV_KEY(360, 20, 0.18, 15, 8.5, -8)
		else if (k == 6) SV_KEY(432, 15, 0.25, 14, 15, -8.3)
		else if (k == 7) SV_KEY(474, 34, 0.31, 16.5, 16, -8.8)
		else if (k == 8) SV_KEY(482, 45, 0.38, 18, 17.5, -9.8)
		else if (k == 9) SV_KEY(474, 50, 0.47, 18.6, 17.6, -10.3)
		else SV_KEY(465, 51, 0.56, 18.6, 17.2, -10.5)
	}
	else if (k == 1) SV_KEY(110, 57, 0.034, 17.5, 17.5, -9)
	else if (k == 2) SV_KEY(121, 46, 0.067, 16, 15.5, -8)
	else if (k == 3) SV_KEY(104, 25, 0.092, 15.3, 10, -7.8)
	else if (k == 4) SV_KEY(72, 15, 0.11, 15, 4, -7.8)
	else if (k == 5) SV_KEY(0, 20, 0.18, 15, -8.5, -8)
	else if (k == 6) SV_KEY(-72, 15, 0.25, 14, -15, -8.3)
	else if (k == 7) SV_KEY(-114, 35, 0.31, 16.5, -14.5, -8.6)
	else if (k == 8) SV_KEY(-122, 44, 0.38, 17.5, -13.5, -10)
	else if (k == 9) SV_KEY(-186, 26, 0.47, 13.5, 1, -17)
	else SV_KEY(-240, 43, 0.555, 17, 14, -12.5)
	return a;
};
float(float w) Stick_ViewScale = { return w == FS_WEAPON_ADMINSTICK ? 0.68 : 0.6; };

// Where the server's shaft ends (Stick_Sample's chest, 19 under the eye), in view axes: forward, right, up of the eye.
vector(float w, float age, float alt, float pitch) Stick_ViewTip =
{
	local vector angle, hand, body, tip;
	angle = Stick_Frame(w, age, alt, pitch, hand, body);
	makevectors([angle_x, angle_y, 0]);
	tip = hand + v_forward * (Stick_Length(w) - STICK_HAND) - [0, 0, qp_centered ? 9 : 19];
	makevectors([pitch, 0, 0]);
	return [tip * v_forward, tip * v_right, tip * v_up];
};

// The drawn shaft in view axes, grip out. In the contact window its end lies on the eye's line to the server's end of the
// shaft, so what the barrel crosses on the screen is what it hits. left: held in the left hand (mirrored, the swing not).
vector(float w, float age, float alt, float left, float pitch, __out vector grip) Stick_ViewPose =
{
	local float k, s, m, set, side, l;
	local vector a0, a1, a2, a3, g0, g1, g2, g3, a, ray, d;
	set = (w == FS_WEAPON_ADMINSTICK);
	side = left ? !alt : alt;
	age = (age >= STICK_SWING) ? 0 : max(0, age);
	for (k = 0; k < SV_KEYS - 1; k += 1)
	{
		a2 = Stick_ViewKey(set, side, k + 1, g2);
		if (age <= a2_z) break;
	}
	a1 = Stick_ViewKey(set, side, k, g1);
	a2 = Stick_ViewKey(set, side, k + 1, g2);
	if (k > 0) a0 = Stick_ViewKey(set, side, k - 1, g0);
	else { a0 = a2; g0 = g2; a0_z = 2 * a1_z - a2_z; }
	if (k < SV_KEYS - 1) a3 = Stick_ViewKey(set, side, k + 2, g3);
	else { a3 = a1; g3 = g1; a3_z = 2 * a2_z - a1_z; }
	s = (age - a1_z) / (a2_z - a1_z);
	grip = Stick_Spline(g0, g1, g2, g3, [a0_z, a1_z, a2_z], a3_z, s);
	a = Stick_Spline(a0, a1, a2, a3, [a0_z, a1_z, a2_z], a3_z, s);
	m = min(RM_Ease((age - 0.08) / (STICK_WINDUP - 0.08)), RM_Ease((0.315 - age) / (0.315 - STICK_WINDUP - STICK_DRIVE)));
	if (m > 0)
	{
		ray = Stick_ViewTip(w, age, alt, pitch);
		if (left) ray_y = -ray_y;
		ray = normalize(ray);
		l = (Stick_Length(w) - STICK_HAND) * Stick_ViewScale(w);
		s = ray * grip;
		d = normalize(ray * (s + sqrt(max(0, s * s - grip * grip + l * l))) - grip);
		s = atan2(d_y, d_x) * 57.29578 - a_x;
		s -= 360 * floor((s + 180) / 360);
		a_x += s * m;
		a_y += (atan2(d_z, sqrt(d_x * d_x + d_y * d_y)) * 57.29578 - a_y) * m;
	}
	a_x *= 0.0174533;
	a_y *= 0.0174533;
	d = [cos(a_y) * cos(a_x), cos(a_y) * sin(a_x), sin(a_y)];
	if (left) { d_y = -d_y; grip_y = -grip_y; }
	return d;
};

// P2464: weight in the hands, as RM_SwingLag gives the third-person stick: a step bounce on the grip and a barrel that lags
// the view and any change of speed (a jump, a landing, a stop). Scaled by cl_viewweapon_bob and _sway, 1x at their 0.2
// default; the bounce eases out of the swing itself. Lex 23 Dec (it hit its stop on a flick and flickered past 3000 u/s):
// the lag is WP_Spring's; it was a point in the world that snapped back at 24 units, or 64 travelled in a frame.
vector wp_stickvel, wp_stickeye, wp_hsway;       // wp_hsway: this frame's bounce and lag for the ball's hand, view axes
float wp_stickat, wp_stickphase, wp_stickground;
void(float age, __inout vector grip, __inout vector dir) WP_StickMotion =
{
	local float dt, speed, bob, sway, free, step, lift;
	local vector vel, eye, push, turn, shown;
	eye = getproperty(VF_ORIGIN);
	vel = pmove_vel;
	step = pmove_onground;
	if (VM_IsMirroring())
	{
		vel = [getstatf(STAT_FS_VELOCITY), getstatf(STAT_FS_VELOCITY + 1), getstatf(STAT_FS_VELOCITY + 2)];
		if (spc_hkok) vel = spc_hvel;
		step = fabs(vel_z) < 1;
	}
	dt = cltime - wp_stickat;
	wp_stickat = cltime;
	free = 1;
	if (age > 0 && age < STICK_SWING) free = max(RM_Ease(1 - age / 0.025), RM_Ease((age - 0.43) / 0.2));
	bob = bound(0, VM_Cvar("cl_viewweapon_bob") / 0.2, 2) * free;
	sway = bound(0, VM_Cvar("cl_viewweapon_sway") / 0.2, 2);
	turn = WP_Turn();
	makevectors(getproperty(VF_ANGLES));
	wp_hsway = '0 0 0';
	if (dt <= 0 || dt > 0.1 || vlen(eye - wp_stickeye) > 64 + vlen(vel) * dt * 2)
	{
		if (dt)
		{
			wp_lag = wp_lagvel = '0 0 0';
			wp_stickvel = vel;
			wp_stickground = step;
		}
	}
	else
	{
		// Two steps per 0.9 s at 320, about the pace of cl_weaponwalk.qc.
		speed = bound(0, vlen([vel_x, vel_y, 0]), 320);
		wp_stickphase += dt * speed / 320;
		wp_stickphase -= floor(wp_stickphase / 0.9) * 0.9;
		wp_stickground += bound(-dt * 8, step - wp_stickground, dt * 8);
		lift = 1.3 * speed / 320 * wp_stickground * bob;
		wp_hsway = [0, lift * 0.5 * sin(wp_stickphase * 6.2831853 / 0.9), lift * 0.5 * (cos(wp_stickphase * 6.2831853 / 0.45) - 1)];
		grip += v_up * wp_hsway_z + v_right * wp_hsway_y;
		push = WP_Push(vel, wp_stickvel, 0.04);
		wp_stickvel += (vel - wp_stickvel) * (1 - pow(2.7182818, -dt / 0.04));
		WP_Spring(dt, turn, [push * v_forward, push * v_right, push * v_up], 1000, 24);
	}
	wp_stickeye = eye;
	// A swing owns the barrel (its contact window is the hitbox's): the lag sits the drive out and is back for the recovery
	shown = WP_Soft(wp_lag, 0.5) * (sway * free);
	wp_hsway += shown * 7;
	grip += v_forward * (shown_x * 4) + v_right * (shown_y * 7) + v_up * (shown_z * 7);
	dir = normalize(normalize(dir) + v_forward * shown_x + v_right * shown_y + v_up * shown_z) * vlen(dir);
};

// The barrel's path over the last few hundredths of a contact phase, thin and fading: at 60 fps the crossing is eight frames.
void(float w, float age, float alt, float left, float pitch) Stick_ViewTrail =
{
	local float i, t, l, alpha;
	local vector eye, f, r, u, g, d, a0, a1, b0, b1;
	if (age < STICK_WINDUP || age > 0.33) return;
	eye = getproperty(VF_ORIGIN);
	f = v_forward; r = v_right; u = v_up;
	l = (Stick_Length(w) - STICK_HAND) * Stick_ViewScale(w);
	a0 = b0 = '0 0 0';
	for (i = 0; i <= 7; i += 1)
	{
		t = age - i * 0.008;
		if (t < STICK_WINDUP - 0.02) break;
		d = Stick_ViewPose(w, t, alt, left, pitch, g);
		a1 = eye + f * (g_x + d_x * l * 0.45) + r * (g_y + d_y * l * 0.45) + u * (g_z + d_z * l * 0.45);
		b1 = eye + f * (g_x + d_x * l) + r * (g_y + d_y * l) + u * (g_z + d_z * l);
		if (i)
		{
			alpha = 0.2 * (1 - i / 8) * RM_Ease((0.4 - age) / 0.08);
			R_BeginPolygon("", DRAWFLAG_TWOSIDED | wp_stickflags);
			R_PolygonVertex(a0, '0 0 0', '1 0.96 0.88', 0); R_PolygonVertex(b0, '0 0 0', '1 0.96 0.88', alpha);
			R_PolygonVertex(b1, '0 0 0', '1 0.96 0.88', alpha * 0.85); R_PolygonVertex(a1, '0 0 0', '1 0.96 0.88', 0);
			R_EndPolygon();
			R_BeginPolygon("", DRAWFLAG_TWOSIDED | wp_stickflags);
			R_PolygonVertex(a1, '0 0 0', '1 0.96 0.88', 0); R_PolygonVertex(b1, '0 0 0', '1 0.96 0.88', alpha * 0.85);
			R_PolygonVertex(b0, '0 0 0', '1 0.96 0.88', alpha); R_PolygonVertex(a0, '0 0 0', '1 0.96 0.88', 0);
			R_EndPolygon();
		}
		a0 = a1; b0 = b1;
	}
};

float wp_armat;                 // P2900: when the bat last came into view, or the camera moved to another player's
float wp_pnext, wp_pweapon, wp_used;     // wp_used: sv_battledefs.qc stick_used
float wp_held, wp_heldat;       // the attack buttons down, and since when
float wp_inseq;                 // the server's swing count the last command saw (WP_SwingInputFrame)
void(float w, float seq) WP_Stick =
{
	local float lift, load, age, alt, left, pitch, quiet;
	local vector eye, grip, dir, savef, saver, saveu, ang, shaft, g, c, fw, h;
	if (w != wp_weapon)
	{	// Lex 23 Dec: a respawn or a new camera (the serial another body's) is not a swing
		WP_OverviewFrame();
		wp_weapon = w;
		wp_animat = cltime - STICK_SWING;
		wp_sequence = seq;
		wp_armat = cltime;
	}
	if (seq != wp_sequence)
	{
		// P2900 (Lex: "every time the view switches to a new player the bat swings. Or when I spawn"): the watched player's
		// count comes some frames after the camera, and a spawn sets it to 0; neither is a swing
		quiet = (cltime - wp_armat < 0.35 || (seq < 8 && floor(wp_sequence / 8) != 31));
		if (quiet) { }
		else if (!(wp_echo && cltime - wp_swingat < WP_SwingWindow())) wp_animat = cltime;     // P2500: else the echo of the swing drawn on the click
		wp_sequence = seq;
		if (cvar("developer") >= 2) print(sprintf("stick: view swing seq %g echo %g%s\n", seq, wp_echo, quiet ? " not drawn: arriving" : ""));
		wp_echo = 0;
		wp_shots += 1;
	}
	if (cvar("r_drawviewmodel") <= 0) return;
	age = cltime - wp_animat;
	if (cvar("cl_stick_testage") > 0) age = cvar("cl_stick_testage");     // tests: hold the pose at this age
	alt = wp_echo ? wp_swingalt : (seq & 1);
	left = VM_Cvar("cl_viewweapon_left") ? 1 : 0;
	savef = v_forward; saver = v_right; saveu = v_up;
	eye = getproperty(VF_ORIGIN);
	ang = getproperty(VF_ANGLES);
	pitch = ang_x - 360 * floor((ang_x + 180) / 360);
	shaft = Stick_ViewPose(w, age, alt, left, pitch, g);
	makevectors(ang);
	grip = eye + v_forward * g_x + v_right * g_y + v_up * g_z;
	dir = v_forward * shaft_x + v_right * shaft_y + v_up * shaft_z;
	WP_StickMotion(age, grip, dir);
	wp_stickflags = DRAWFLAG_VIEWMODEL;     // P2471: blended surfaces, sprites and zones drew over it
	makevectors(ang);
	Stick_Draw(w, grip, dir, Stick_ViewScale(w), 1);
	makevectors(ang);
	Stick_ViewTrail(w, age, alt, left, pitch);      // after it: the trail writes depth and hid half the barrel
	// Lex 23 Dec: the hands. The right on the grip; the left below it, or with a ball (cl_battle.qc Battle_HandPose),
	// and its way from one to the other
	makevectors(ang);
	shaft = normalize(dir);
	load = (w == FS_WEAPON_ADMINSTICK);
	Stick_Hand(left, grip + shaft * (load ? 1.6 : 2.4), shaft, normalize(v_right * (left ? -0.45 : 0.45) - v_up - v_forward * 0.35 - shaft * 0.3));
	makevectors(ang);
	c = grip - shaft * (load ? 3.6 : 2.4);
	fw = shaft;
	h = normalize(v_right * (left ? 0.3 : -0.3) - v_up - v_forward * 0.4 - shaft * 0.2);
	wp_lhand = bound(0, wp_lhand + bound(-frametime * 5, (Battle_HandBall() ? 1 : 0) - wp_lhand, frametime * 5), 1);
	if (wp_lhand > 0)
	{
		Battle_HandPose(left);
		lift = RM_Ease(wp_lhand);
		c += (btl_hc - c) * lift;
		fw = normalize(fw + (btl_hfw - fw) * lift);
		h = normalize(h + (btl_hh - h) * lift);
	}
	Stick_Hand(!left, c, fw, h);
	wp_stickflags = 0;
	v_forward = savef; v_right = saver; v_up = saveu;
};

// P2806: the bat in slot1's hands in the round replay (cl_battle.qc Battle_Inset), its view set: held, or this far into a
// swing. As WP_Stick draws it, without the bounce and the lag.
void(float slot1, float w, float age, float alt) WP_ReplayHands =
{
	local vector ang, g, shaft, grip, dir;
	local float pitch, lance;
	fp_replay = slot1;
	if (age < 0 || age >= STICK_SWING) age = 0;
	ang = getproperty(VF_ANGLES);
	pitch = ang_x - 360 * floor((ang_x + 180) / 360);
	lance = (w == FS_WEAPON_ADMINSTICK);
	shaft = Stick_ViewPose(w, age, alt, 0, pitch, g);
	makevectors(ang);
	grip = getproperty(VF_ORIGIN) + v_forward * g_x + v_right * g_y + v_up * g_z;
	dir = v_forward * shaft_x + v_right * shaft_y + v_up * shaft_z;
	Stick_Draw(w, grip, dir, Stick_ViewScale(w), 1);
	makevectors(ang);
	if (age > 0) Stick_ViewTrail(w, age, alt, 0, pitch);
	makevectors(ang);
	shaft = normalize(dir);
	Stick_Hand(0, grip + shaft * (lance ? 1.6 : 2.4), shaft, normalize(v_right * 0.45 - v_up - v_forward * 0.35 - shaft * 0.3));
	makevectors(ang);
	Stick_Hand(1, grip - shaft * (lance ? 3.6 : 2.4), shaft, normalize(v_right * -0.3 - v_up - v_forward * 0.4 - shaft * 0.2));
	fp_replay = 0;
};

// P2922: a model that is still on its way from the disk, on the loader's threads. setmodel would stop the game for it.
float(string m) WP_Loading =
{
	if (m == "") return FALSE;
	if (!getmodelindex(m, TRUE))
	{
		if (!WP_PortalFile(m)) return FALSE;
		precache_model(m);
	}
	return (resourcestatus(RESTYPE_MODEL, TRUE, m) == RESSTATE_LOADING);
};

// Every model this weapon is drawn with, asked for together. -> how many are not here yet.
float(float w, string mdl) WP_LoadParts =
{
	local float n, hands;
	n = WP_Loading(mdl);
	if (w == FS_WEAPON_KNIFE ? KCAT_Knife() > 0 : WP_LegacyGun(w))
	if (VM_Cvar("cl_knife_arms"))
	{
		hands = KCAT_Hands();
		n += WP_Loading(KCAT_Get(hands, KCAT_MODEL));
		hands = KCAT_ActiveLayerFor(hands);
		if (hands >= (float)KCAT_LAYERS) n += WP_Loading(KCAT_Get(hands, KCAT_MODEL));
	}
	return n;
};

// Hold a cold weapon back until its models are here: it comes out a moment later, and the game runs on.
float(float w, string mdl) WP_Wait =
{
	if (wp_pre || !WP_LoadParts(w, mdl)) { wp_waitat = 0; return FALSE; }
	if (!wp_waitat || strcmp(wp_waitfor, mdl))
	{
		wp_waitat = cltime;
		if (strcmp(wp_waitfor, "")) strunzone(wp_waitfor);
		wp_waitfor = strzone(mdl);
	}
	return (cltime - wp_waitat < 3);
};

void() WP_Frame;
void(float seq) RL_ViewFrame;
float rl_lastevent;
void() RL_Mount;
void() RL_WarmNow;
float() RL_TFMap;
float(float w, float legacy, float silenced) RM_PropModel;

// The weapons to get ready: every kind taken out on this PC before, the saved knife, the launcher on a rocket jump map.
int() WP_PreloadList =
{
	local int l;
	if (cvar("cl_weapon_preload") <= 0 || cvar("cl_viewweapon") <= 0 || cvar("r_drawviewmodel") <= 0) return 0i;
	l = (int)cvar("cl_weapon_used") & 31i;
	if (cvar("cl_knife_equipped") == 1) l |= (int)FS_WEAPON_KNIFE;
	if (RL_TFMap()) l |= (int)WP_USED_ROCKET;
	return l;
};

void() WP_PreloadPass =
{
	local int l, bit;
	l = WP_PreloadList();
	for (bit = 1i; bit <= 8i; bit = bit * 2i)
	{
		if (!(l & bit)) continue;
		wp_pre = (float)bit;
		wp_weapon = 0;
		wp_quietat = cltime;        // idle, no draw sound
		WP_Frame();
	}
	if (l & (int)WP_USED_ROCKET) { wp_pre = FS_WEAPON_ROCKET; RL_ViewFrame(rl_lastevent); }
	wp_pre = 0;
	// as nothing held (WP_Frame): the real draw starts clean
	wp_weapon = wp_portalholster = 0;
	wp_ready = wp_drawing = wp_motionvalid = FALSE;
	wp_until = wp_flashuntil = wp_kick = wp_kickvel = wp_burstleft = 0;
	wp_zoom = wp_scopepending = 0;
	wp_quietat = 0;
	WP_FireClear();
};

// CSQC_WorldLoaded: mount what the weapons need, then load them, both before the first frame (the command buffer
// runs once more before the map is shown).
void() WP_Preload =
{
	wp_pre = wp_prestate = wp_waitat = 0;
	if (cvar("cl_weapon_preload") <= 0) return;
	// The packs for everyone, once a session: opening one took 0.1 s of play at the first knife or gun, yours or not.
	if (cvar_type("fs_legacy_viewmodels") && !cvar("fs_legacy_viewmodels")) localcmd("fs_knife_mount\n");
	if (cvar_type("fs_css_weapon_assets") && !cvar("fs_css_weapon_assets")) localcmd("fs_css_weapon_mount\n");
	RL_Mount();
	localcmd("wp_preload\n");
};

void() WP_PreloadNow =
{
	local int l, bit;
	local float others;
	if (wp_prestate) return;
	l = WP_PreloadList();
	others = (!isserver() && cvar("cl_weapon_preload") > 0);
	if (!l && !others) return;
	wp_prestate = 1;
	wp_wantlegacy = cvar("cl_wshop_guns");
	if (ga_warmmount != cvar("fs_css_weapon_assets")) { CF_WarmSounds(); WP_WarmSounds(); }
	WP_SoundIndexWarm();
	// the ones in a body's hand
	if (others || (l & (int)FS_WEAPON_KNIFE)) { RM_PropModel(FS_WEAPON_KNIFE, TRUE, 0); RM_PropModel(FS_WEAPON_KNIFE, FALSE, 0); }
	if (others || (l & (int)FS_WEAPON_USP)) { RM_PropModel(FS_WEAPON_USP, FALSE, TRUE); RM_PropModel(FS_WEAPON_USP, FALSE, FALSE); }
	if (others || (l & (int)FS_WEAPON_SCOUT)) RM_PropModel(FS_WEAPON_SCOUT, FALSE, FALSE);
	if (others || (l & (int)FS_WEAPON_GLOCK)) RM_PropModel(FS_WEAPON_GLOCK, FALSE, FALSE);
	if (others || (l & (int)WP_USED_ROCKET)) { RL_WarmNow(); RM_PropModel(FS_WEAPON_ROCKET, FALSE, FALSE); }
	for (bit = 1i; bit <= 8i; bit = bit * 2i)
		if (l & bit) WP_LoadParts((float)bit, WP_Model((float)bit));     // all at once, on the loader's threads
	WP_PreloadPass();               // then their skins, which name the pictures and shaders the loading screen waits for
	if (cvar("developer")) print(sprintf("weapon: preloaded %i, others' %g\n", l, others));
};

void() WP_Frame =
{
	local float w, seq, kind, file, legacy;
	local string mdl;
	local int i;

	if (wp_vmserial != vm_serial)
	{
		if (VM_IsMirroring() && !wp_wasmirror) wp_ownzoom = wp_zoom;
		if (!VM_IsMirroring() && wp_wasmirror) wp_restorezoom = TRUE;
		wp_wasmirror = VM_IsMirroring();
		wp_vmserial = vm_serial;
		wp_quietat = cltime;        // Lex 23 Dec: a camera change shows the held item idle, not drawn again
		wp_holdwire = 0;
		wp_weapon = wp_portalholster = 0;
		wp_ready = wp_motionvalid = FALSE;
		wp_until = wp_flashuntil = wp_kick = wp_kickvel = wp_burstleft = 0;
		wp_zoom = wp_scopepending = 0;
	}
	if (wp_prestate == 1) { wp_prestate = 2; WP_PreloadPass(); }
	w = wp_pre ? wp_pre : VM_Weapon();
	seq = wp_pre ? wp_sequence : VM_Event();
	if (!wp_pre) WP_ReloadGesture(w, seq);
	if (PG_IsWeapon(w)) WP_MountPortal(w);
	else WP_MountPortal(0);
	if (!w && PG_IsWeapon(wp_weapon) && wp_ready && isserver())
	{
		if (!wp_portalholster) wp_portalholster = WP_Animate("holster", TRUE, 0.2);
		if (wp_portalholster && cltime < wp_until)
		{
			w = wp_weapon;
			seq = wp_sequence;
		}
	}
	else if (wp_portalholster)
	{
		// A re-equip during the old clip starts a fresh draw.
		wp_weapon = wp_portalholster = 0;
	}
	if (cvar("cl_wshop_guns") != wp_wantlegacy)
	{
		wp_wantlegacy = cvar("cl_wshop_guns");
		wp_legacy_failed = 0;
		wp_legacy_next = 0;
	}
	mdl = WP_Model(w);
	legacy = WP_LegacyGun(w);
	if (w == FS_WEAPON_USP || w == FS_WEAPON_GLOCK) wp_lastpistol = w;
	if ((!Stick_IsWeapon(w) && !strcmp(mdl, "")) || (!PG_IsWeapon(w) && VM_Cvar("cl_viewweapon") <= 0) ||
	    (!wp_pre && !VM_IsMirroring() && (!LT_StatsAreMine() || getstatf(STAT_FS_SPEC) || (btl_on && Battle_OutOf(player_localnum)))) ||     // P2699: out, no bat
	    rec_gh_on || rec_wt_on || rw_on)
	{
		wp_weapon = wp_portalholster = 0;
		wp_ready = FALSE;
		wp_drawing = FALSE;
		wp_motionvalid = FALSE;
		wp_kick = wp_kickvel = wp_burstleft = 0;
		wp_zoom = wp_scopepending = 0;
		if (seq != wp_sequence) wp_echo = 0;     // P2500: an echo while the view weapon is hidden
		wp_sequence = seq;
		WP_FireClear();
		return;
	}
	if (Stick_IsWeapon(w)) { WP_Stick(w, seq); return; }
	if (w == FS_WEAPON_ROCKET) { RL_ViewFrame(seq); return; }
	if (cvar("fs_legacy_viewmodels") != wp_legacy_seen)
	{
		if (wp_legacy_seen == 1) wp_legacy_next = 0;	// a searchpath rebuild closed the pack: ask again now
		wp_legacy_seen = cvar("fs_legacy_viewmodels");
	}
	if (!VM_IsMirroring() && cvar_type("fs_legacy_viewmodels") && !cvar("fs_legacy_viewmodels") && time >= wp_legacy_next &&
	    ((WP_LegacyCapable(w) && ((int)wp_wantlegacy & (int)w)) || (w == FS_WEAPON_KNIFE && KCAT_Knife() > 0 &&
	     (cvar("cl_wshop_mode") > 0 || cvar("cl_wshop_sporty") > 0))))
	{
		wp_legacy_next = time + 60;
		WP_MountKnifeContent(-1);
	}
	if (w == FS_WEAPON_KNIFE)
		if (WP_KnifeTexturePending()) return;
	if (!VM_IsMirroring() && getstatf(STAT_FS_MOVETYPE) != MOVETYPE_WALK && getstatf(STAT_FS_MOVETYPE) != MOVETYPE_NOCLIP)
	{
		// Hold is temporary: suppress queued motion/fire, but still submit its retained model.
		wp_motionvalid = FALSE;
		wp_kick = wp_kickvel = wp_burstleft = 0;
		wp_sequence = seq;
		WP_FireClear();
		if (getstatf(STAT_FS_MOVETYPE) != MOVETYPE_NONE) return;
	}
	if (!wp_ent) wp_ent = spawn();
	if (w != wp_weapon || strcmp(mdl, wp_model))
	{
		if (WP_Wait(w, mdl))
		{
			wp_weapon = 0;
			wp_ready = wp_drawing = FALSE;
			wp_sequence = seq;
			WP_FireClear();
			return;
		}
		// Each package's aliases stay in their own table (WP_SoundIndexRead), across switches.
		wp_warmclip = wp_warmevent = wp_warmdone = wp_warmed = 0;
		wp_weapon = w;
		wp_motionvalid = FALSE;
		wp_mode = floor(seq / 4) % 2;
		wp_kick = wp_kickvel = wp_burstleft = 0;
		wp_sequence = seq;
		wp_ready = FALSE;
		wp_modelmissing = FALSE;
		if (strcmp(wp_model, "")) strunzone(wp_model);
		wp_model = strzone(mdl);
		file = fopen(wp_model, FILE_READ);
		if (file < 0)
		{
			// Content readiness is not a new explicit cosmetic/equip choice.
			wp_modelmissing = TRUE;
			if (legacy) wp_legacy_failed = (float)((int)wp_legacy_failed | (int)w);
			else if (w == FS_WEAPON_KNIFE && KCAT_Knife() > 0) WP_MountKnifeContent(-1);
			else if (!PG_IsWeapon(w)) WP_RequestCSSContent();
			return;
		}
		fclose(file);
		if (legacy)
		{
			for (i = 0i; i < 3i; i += 1i)
			{
				file = fopen(strcat(substring(mdl, 0, strlen(mdl) - 4),
					i == 0i ? ".dx90.vtx" : i == 1i ? ".vvd" : ".ani"), FILE_READ);
				if (file < 0)
				{
					wp_legacy_failed = (float)((int)wp_legacy_failed | (int)w);
					print("Workshop: missing Legacy pistol data; showing CS:S instead.\n");
					return;
				}
				fclose(file);
			}
		}
		setmodel(wp_ent, wp_model);
		wp_portalhands = (w == FS_WEAPON_PORTALGUN && cvar("cl_portalgun_experimental_hands") &&
		                 WP_PortalFile("materials/models/weapons/v_hands.vtf"));   // = binds tighter than &&
		wp_ent.skeletonindex = 0;
		wp_flashuntil = 0;
		if (wp_ent.modelindex != 0)
		{
			wp_muzzletag = 0;
			WP_LoadMuzzle(); // CSQC's private model slots are NEGATIVE.
			WP_InspectSetup();
			if (cltime - wp_quietat < 1) wp_ready = WP_Animate(WP_Idle(w), FALSE);
			else wp_ready = WP_Animate((w == FS_WEAPON_GLOCK) ? "glock_draw" :
				(w == FS_WEAPON_USP && legacy && WP_Silenced()) ? "draw_silenced" :
				(w == FS_WEAPON_USP && !legacy && !wp_mode) ? "draw_unsil" : "draw", TRUE);
		}
		if (legacy && !wp_ready)
		{
			wp_legacy_failed = (float)((int)wp_legacy_failed | (int)w);
			print("Workshop: unsupported Legacy pistol animation/model; showing CS:S instead.\n");
		}
		wp_drawing = (wp_ready && cltime - wp_quietat >= 1);
		if (wp_ready) WP_Used(w);
		if (wp_drawing) wp_drawstarts = wp_drawstarts + 1;
		wp_zoom = wp_scopepending = 0;
	}
	if (!wp_ready)
	{
		if (wp_modelmissing && !legacy && !PG_IsWeapon(w) && !(w == FS_WEAPON_KNIFE && KCAT_Knife() > 0) &&
		    cvar_type("fs_css_weapon_assets") && cvar("fs_css_weapon_assets") >= 0)
			WP_RequestCSSContent();
		return;
	}
	// The CS:S mount can finish after the first draw has already started.
	if (wp_drawing) if (ga_warmmount != cvar("fs_css_weapon_assets")) { CF_WarmSounds(); WP_WarmSounds(); }
	WP_KickFrame();
	WP_SoundIndexStep();
	if (PG_IsWeapon(w))
	{
		if (seq != wp_sequence)
		{
			wp_sequence = seq;
			wp_mode = floor(seq / 4) % 2;
			wp_shots += 1;
			WP_Animate((seq % 4) == FS_WEV_ALT ? "fizzle" : "fire1", TRUE);
			GA_Emit(strcat(w == FS_WEAPON_PORTALGUN2 ? "ftesurf/pg2/" : "weapons/portalgun/",
				wp_mode ? "portalgun_shoot_red1.wav" : "portalgun_shoot_blue1.wav"), VM_Cvar("cl_weapon_sfx"));
		}
	}
	else WP_FireFrame(w, seq, legacy);   // the server's events and the ones drawn on the click
	if (VM_IsMirroring()) wp_zoom = VM_Mode();
	else if (wp_restorezoom)
	{
		if (w == FS_WEAPON_SCOUT) wp_zoom = wp_ownzoom;
		wp_restorezoom = FALSE;
	}
	if (VM_IsMirroring() && vm_pendinginspect)
	{
		vm_pendinginspect = FALSE;
		vm_replaying = TRUE;
		WP_Inspect();
		vm_replaying = FALSE;
	}
	for (i = 0i; i < 2i && wp_burstleft > 0; i += 1i)
	{
		if (cltime < wp_burstat) break;
		WP_Bullet(w, FALSE);
		wp_burstleft = wp_burstleft - 1;
		wp_burstat = wp_burstat + 0.06;
	}
	if (wp_until > 0)
	if (checkbuiltin(processmodelevents))
		processmodelevents(wp_ent.modelindex, wp_ent.frame, wp_eventat, cltime - wp_animat, WP_Event);
	if (wp_until > 0 && cltime >= wp_until)
	{
		wp_ready = WP_Animate(WP_Idle(w), FALSE, 0.2);
		wp_drawing = FALSE;
	}
	if (wp_scopepending > 0 && cltime >= wp_rezoomat)
	{
		wp_zoom = wp_scopepending;
		wp_scopepending = 0;
	}
	wp_ent.origin = '0 0 0';
	wp_ent.angles = '0 0 0';
	wp_ent.effects = WP_EF_NOGUNBOB;
	if (PG_IsWeapon(w)) wp_ent.effects |= EF_FULLBRIGHT;
	WP_Motion(wp_ent);
	if (PG_IsWeapon(w))
	{
		if (!strcmp(wp_model, PG_FALLBACK_MODEL)) wp_ent.origin += '16 -6 -8';
		wp_ent.origin_x += bound(0, cvar("cl_portalgun_offset_forward"), 12);
		wp_ent.origin_z += bound(-10, cvar("cl_portalgun_offset_z"), 5);
		wp_ent.angles_x += bound(-10, cvar("cl_portalgun_pitch"), 10);
		if (vm_capfov && cvar("cl_portalgun_fov") > 0)
			setproperty(VM_FOVPROPERTY, bound(55, cvar("cl_portalgun_fov"), 108));
	}
	if (legacy || (w == FS_WEAPON_KNIFE && KCAT_Knife() > 0))
		wp_ent.origin += [cvar("viewmodel_offset_y"), -cvar("viewmodel_offset_x"), cvar("viewmodel_offset_z")];   // RF_XFLIP mirrors it for the left hand
	// USP-S silencer: hidden by a skin rule (WPU_Apply; CSQC ents carry no .body) once unsilenced,
	// but kept while the detach clip unscrews it.
	wp_hidesilencer = FALSE;
	if (legacy && w == FS_WEAPON_USP)
		if (!WP_Silenced() && !(cltime < wp_until && strstrofs(wp_frame, "detach", 0) >= 0))
			wp_hidesilencer = TRUE;
	wp_ent.colormod = '1 1 1';
	wp_ent.alpha = 1;
	wp_ent.scale = WP_PRESCALE;
	wp_ent.renderflags = RF_VIEWMODEL | RF_DEPTHHACK | RF_NOSHADOW;
	// CS:S guns are left-authored. Legacy viewmodels, like the knife, are right-authored.
	if (w == FS_WEAPON_KNIFE || PG_IsWeapon(w) || legacy)
	{
		if (VM_Cvar("cl_viewweapon_left")) wp_ent.renderflags |= RF_XFLIP;
	}
	else if (!VM_Cvar("cl_viewweapon_left")) wp_ent.renderflags |= RF_XFLIP;
	// Raw MDL animation flags do not carry the sequence's idle-loop flag.
	wp_ent.frame1time = WP_ClipTime(cltime - wp_animat, wp_until <= 0, wp_loop);
	wp_ent.frame2 = wp_ent.frame;
	wp_ent.frame2time = wp_ent.frame1time;
	wp_ent.lerpfrac = 0;
	if (wp_blendlen > 0)
	{	// frame2 = the clip faded from, lerpfrac its weight (smoothstep, Source's SimpleSpline)
		kind = (cltime - wp_blendat) / wp_blendlen;
		if (kind >= 0 && kind < 1)
		{
			wp_ent.frame2 = wp_blendfrom;
			wp_ent.frame2time = WP_ClipTime(wp_blendpose + cltime - wp_blendat, wp_blendloop, wp_blenddur);
			wp_ent.lerpfrac = 1 - kind * kind * (3 - 2 * kind);
		}
		else wp_blendlen = 0;
	}
	WP_WarmInspect();
	WPU_Apply();
	if (!WP_IsScoped() && cvar("r_drawviewmodel") > 0)     // P1280: as the engine's own viewmodel (cl_ents.c)
	{
		addentity(wp_ent);
		WP_FlashFrame();
	}
};

void() WP_Inspect =
{
	local string clip;
	local float inspectkind;
	if (VM_IsMirroring() && !vm_replaying) return;
	if (wp_ready && WP_LegacyGun(wp_weapon))
	{
		if (WP_Animate("lookat01", TRUE, 0.3)) wp_until = cltime + bound(0.08, wp_duration, 20);
		return;
	}
	if (wp_weapon != FS_WEAPON_KNIFE || !wp_ready || KCAT_Knife() <= 0)
	{
		if (!vm_replaying) print("inspect: select an installed Legacy knife first\n");
		return;
	}
	clip = KCAT_Get(KCAT_Knife(), KCAT_INSPECT);
	if (!strcmp(clip, ""))
	{
		if (!vm_replaying) print("inspect: this model has no inspect animation\n");
		return;
	}
	inspectkind = 0;
	if (wp_inspectweights != '0 0 0')
	{
		if (vm_replaying) inspectkind = vm_inspect % 4;
		else inspectkind = WP_InspectChoice(random());
		if (inspectkind) clip = sprintf("@lookat0%g", inspectkind);
		if (frameforname(wp_ent.modelindex, clip) < 0)
		{
			inspectkind = WP_InspectChoice(0);
			clip = sprintf("@lookat0%g", inspectkind);
		}
	}
	if (frameforname(wp_ent.modelindex, clip) < 0) return;
	if (WP_Animate(clip, TRUE, 0.3))
	{
		wp_until = cltime + bound(0.08, wp_duration, 20);
		if (!VM_IsMirroring())
			if (!strcmp(serverkey("*vmsetup"), "1"))
				localcmd(sprintf("cmd vm_inspect %g\n", inspectkind));
	}
};

void() WP_RetryMountedKnife =
{
	local float file;
	if (!wp_modelmissing || wp_ready || wp_weapon != FS_WEAPON_KNIFE) return;
	if (VM_Weapon() != FS_WEAPON_KNIFE) return;
	if (!VM_IsMirroring())
		if (cvar("cl_knife_equipped") == 0) return;
	if (!strcmp(wp_model, "") || strcmp(wp_model, WP_Model(FS_WEAPON_KNIFE))) return;
	// Only the current missing file becoming available may reopen the load cache.
	file = fopen(wp_model, FILE_READ);
	if (file < 0) return;
	fclose(file);
	strunzone(wp_model);
	wp_model = "";
	wp_modelmissing = FALSE;
};

void(float kind) WP_MountKnifeContent =
{
	// The native action accepts no path and never changes saved mounts.
	if (time < wp_mountnext)
	{
		// The first synchronous native mount is already ahead in this queue.
		// Preserve later choices/order instead of silently swallowing a click.
		localcmd(sprintf("knife_mount_done %g %i\n", kind, wp_choiceepoch));
		return;
	}
	wp_mountnext = time + 5;
	if (!cvar_type("r_viewmodel_fov_csgo"))
	{
		print("Knife workshop: update the client for automatic mounting. Manual console: fs_load \"steam:Counter-Strike Global Offensive/csgo\"\n");
		return;
	}
	print("Knife workshop: requesting installed Legacy assets...\n");
	localcmd(sprintf("fs_knife_mount\nknife_mount_done %g %i\n", kind, wp_choiceepoch));
};

void(float kind) WP_ChooseKnifeReady =
{
	local entity probe;
	local float frame, skeleton;
	local string model;
	if (!KCAT_Valid(kind)) { print("Knife workshop: invalid catalog choice\n"); return; }
	if (kind != 0 && !KCAT_Available(kind))
	{
		print("Knife content unavailable. Install CS:GO Legacy and use the updated client; selection unchanged.\n");
		return;
	}
	model = KCAT_Get(kind, KCAT_MODEL);
	if (kind > 0 && strcmp(model, ""))
	{
		probe = spawn();
		precache_model(model); setmodel(probe, model);
		frame = -1;
		if (probe.modelindex)
		{
			if (kind < kcat_knives)
			{
				frame = frameforname(probe.modelindex, KCAT_Get(kind, KCAT_DRAW));
				if (frame < 0) frame = frameforname(probe.modelindex, strcat("@", KCAT_Get(kind, KCAT_DRAW)));
			}
			else
			{
				skeleton = skel_create(probe.modelindex, TRUE);
				if (skeleton) { frame = skel_get_numbones(skeleton); skel_delete(skeleton); }
				if (frame <= 0) frame = -1;
			}
		}
		remove(probe);
		if (frame < 0) { print("Knife workshop: model is unsupported by this client; selection unchanged\n"); return; }
	}
	KCAT_ApplyChoice(kind);
	WP_EquipKnife();
	if (kind >= (float)KCAT_ARMS) return;
	// Retry a previously missing model after an explicit operator mount.
	if (strcmp(wp_model, "")) strunzone(wp_model);
	wp_model = "";
	wp_ready = FALSE;
	cvar_set("cl_viewweapon", "1");
	localcmd("cmd weapon knife\n");
};

void(float kind, int epoch) WP_CompleteKnifeChoice =
{
	if (epoch != wp_choiceepoch) return;
	WP_ChooseKnifeReady(kind);
};

void(float kind) WP_ChooseKnife =
{
	if (!KCAT_Valid(kind)) { print("Knife workshop: invalid catalog choice\n"); return; }
	// Use the same command queue for warm and cold choices. A later CSS/hand
	// choice must not be overwritten by an earlier queued mount completion.
	WP_CancelKnifeChoice();
	if (kind == 0 || KCAT_Available(kind)) localcmd(sprintf("knife_mount_done %g %i\n", kind, wp_choiceepoch));
	else WP_MountKnifeContent(kind);
};

float(string path) WP_PortalFile =
{
	local float fd;
	fd = fopen(path, FILE_READ);
	if (fd < 0) return FALSE;
	fclose(fd);
	return TRUE;
};

float(string root) WP_PortalAssets =
{
	return WP_PortalFile(strcat(root, ".mdl")) && WP_PortalFile(strcat(root, ".vvd")) &&
	       WP_PortalFile(strcat(root, ".dx90.vtx"));
};

#define PG1_SCOPED_ROOT "models/ftesurf/pg1/v_portalgun"
float wp_pg1inst, wp_pg2inst, wp_pg_mounts, wp_pg_requested;
void(float kind) WP_MountPortal =
{
	if (wp_pg_requested == kind) return;
	wp_pg_requested = kind;
	if (!PG_IsWeapon(kind) || !cvar_type("fs_portal_mounts")) return;
	wp_pg1inst = wp_pg2inst = 0;
	localcmd(kind == FS_WEAPON_PORTALGUN2 ? "fs_portal2_mount\n" : "fs_portal_mount\n");
};
string(float kind) WP_PortalRoot =
{
	local float mounts;
	mounts = cvar("fs_portal_mounts");
	if (mounts != wp_pg_mounts)
	{
		wp_pg_mounts = mounts;
		wp_pg1inst = wp_pg2inst = 0;
	}
	if (kind == FS_WEAPON_PORTALGUN2)
	{
		if (!wp_pg2inst) wp_pg2inst = WP_PortalAssets(PG2_MODEL_ROOT) ? 1 : -1;
		return wp_pg2inst == 1 ? PG2_MODEL_ROOT : "";
	}
	if (!wp_pg1inst)
	{
		if (WP_PortalAssets(PG1_SCOPED_ROOT)) wp_pg1inst = 2;
		// Keep older manual mounts working, unless the unscoped name could be Portal 2.
		else if (!(mounts & 2) && WP_PortalAssets(PG_MODEL_ROOT)) wp_pg1inst = 1;
		else wp_pg1inst = -1;
	}
	if (wp_pg1inst == 2) return PG1_SCOPED_ROOT;
	return wp_pg1inst == 1 ? PG_MODEL_ROOT : "";
};

float() WP_Command =
{
	local string cmd, arg, eventname, resolved;
	local float w, giving, f, eventframe, timestamp;
	local int code, i;
	local int *header;

	cmd = argv(0);
	if (cmd == "wp_preload") { WP_PreloadNow(); return TRUE; }
	if (cmd == "portalgun_floor")
	{
		if (argv(1) == "1") localcmd("cmd portalgun_floor 1\n");
		else if (argv(1) == "0") localcmd("cmd portalgun_floor 0\n");
		else localcmd("cmd portalgun_floor\n");
		return TRUE;
	}
	if (cmd == "portalgun_clear")
	{
		if (argv(1) == "") localcmd("cmd portalgun_clear\n");
		return TRUE;
	}
	if (cmd == "portalgun" || cmd == "portalgun2")
	{
		if (argv(1) != "") return TRUE;
		// The server applies the same Practice policy as the chat aliases.
		localcmd(cmd == "portalgun2" ? "cmd portalgun2\n" : "cmd portalgun\n");
		return TRUE;
	}
	if (!strcmp(cmd, "css_weapon_mount_done"))
	{
		// Completion cannot equip anything, or retry a different selection.
		if (strcmp(argv(1), "") || !wp_modelmissing || VM_Weapon() != wp_weapon ||
		    strcmp(wp_model, WP_Model(wp_weapon))) return TRUE;
		if (PG_IsWeapon(wp_weapon) || (wp_weapon == FS_WEAPON_KNIFE && KCAT_Knife() > 0) || WP_LegacyGun(wp_weapon)) return TRUE;
		f = fopen(wp_model, FILE_READ);
		if (f < 0) return TRUE;
		fclose(f);
		wp_weapon = 0; // re-enter the normal model load/draw on the next frame
		return TRUE;
	}
	if (!strcmp(cmd, "knife_mount_done"))
	{
		if (stof(argv(1)) >= 0)
		{
			if (!strcmp(argv(2), "") || strcmp(argv(3), "")) return TRUE;
			WP_CompleteKnifeChoice(stof(argv(1)), stoi(argv(2)));
		}
		else
		{
			WP_RetryMountedKnife();
			f = fopen("models/weapons/v_knife_butterfly.mdl", FILE_READ);
			if (f >= 0) { fclose(f); print("Knife workshop: installed Legacy assets ready for this session.\n"); }
			else print("Knife workshop: Legacy content unavailable; install it and use the updated client.\n");
		}
		return TRUE;
	}
	if (!strcmp(cmd, "weapon_reload"))
	{
		if (!strcmp(argv(1), "") && !VM_IsMirroring()) localcmd("cmd weapon_reload\n");
		return TRUE;
	}
	if (!strcmp(cmd, "inspect")) { WP_Inspect(); return TRUE; }
	if (!strcmp(cmd, "butterfly")) { WP_ChooseKnife(1); return TRUE; }
	if (!strcmp(cmd, "m9")) { WP_ChooseKnife(2); return TRUE; }
	if (!strcmp(cmd, "knife_css")) { WP_ChooseKnife(0); return TRUE; }
	if (!strcmp(cmd, "drop")) { WP_Drop(); return TRUE; }
	if (!strcmp(cmd, "weapon_info"))
	{
		if (!strcmp(argv(1), "refresh")) wp_weapon = 0;
		if (!strcmp(argv(1), "events") && wp_ready)
		{
			f = fopen(wp_model, FILE_READ);
			if (f >= 0)
			{
				header = (int*)memalloc(196i);
				if (fread(f, header, 196) == 196)
					print(sprintf("weapon: MDL version %g sequences %g offset %g bytes %g\n", (float)header[1i], (float)header[47i], (float)header[48i], (float)header[19i]));
				memfree((void*)header);
				fclose(f);
			}
			print(sprintf("weapon: event API %g indexed API %g\n", checkbuiltin(processmodelevents), checkbuiltin(getmodeleventidx)));
			eventframe = frameforname(wp_ent.modelindex, (wp_weapon == FS_WEAPON_GLOCK) ? "@glock_draw" : "@draw");
			if (checkbuiltin(getmodeleventidx))
			for (i = 0i; i < 16i; i += 1i)
			{
				if (!getmodeleventidx(wp_ent.modelindex, eventframe, i, timestamp, code, eventname)) break;
				print(sprintf("weapon: event %g time %g code %g '%s'\n", (float)i, timestamp, (float)code, eventname));
				resolved = WP_SoundPath(eventname);
				print(sprintf("weapon: resolved '%s' present %g\n", resolved, GA_Exists(resolved)));
			}
			print(sprintf("weapon: sound-script bytes %g aliases %g lines %g state %g/%g\n", wp_scriptbytes, wp_scriptalias, wp_scripthits, wp_sistate[0], wp_sistate[1]));
		}
		print(sprintf("weapon: type %g sequence %g ready %g shots %g model '%s'\n", wp_weapon, wp_sequence, wp_ready, wp_shots, wp_ready ? wp_model : ""));
		if (wp_ready)
		{
			print(sprintf("weapon: frame '%s' duration %g time %g\n", wp_frame, frameduration(wp_ent.modelindex, wp_ent.frame), wp_ent.frame1time));
			print(sprintf("weapon: pose-time %g age %g loop %g blend %g bob %g sway %g\n", wp_ent.frame1time, cltime - wp_animat, wp_loop, wp_ent.lerpfrac, VM_Cvar("cl_viewweapon_bob"), VM_Cvar("cl_viewweapon_sway")));
			if (wp_ent.frame < WP_CLIPS) print(sprintf("weapon: clip %g sequence fade %g period %g\n", wp_ent.frame, wp_clipfade[wp_ent.frame], wp_clipperiod[wp_ent.frame]));
		}
		print(sprintf("weapon: enabled %g sfx %g fov %g event-sounds %g callbacks %g last '%s'\n", VM_Cvar("cl_viewweapon"), VM_Cvar("cl_weapon_sfx"), VM_Cvar("r_viewmodel_fov"), wp_events, wp_callbacks, wp_soundlast));
		print(sprintf("weapon: motion valid %g offset %v angles %v\n", wp_motionvalid, wp_motionorg, wp_motionang));
		print(sprintf("weapon: mode %g burst-pending %g kick %g velocity %g render-dt %g\n", wp_mode, wp_burstleft, wp_kick, wp_kickvel, wp_kickdt));
		print(sprintf("weapon: predicted %g echoed %g taken back %g server-only %g pending %g\n", wp_fpshots, wp_fpechoes, wp_fptaken, wp_fpserver, wp_fpn));
		print(sprintf("weapon: muzzle attachment %g flashes %g\n", wp_muzzletag, wp_flashes));
		print(sprintf("weapon: inspect-warm events %g done %g\n", wp_warmed, wp_warmdone));
		print(sprintf("weapon: draw-starts %g zoom %g scoped %g rezoom %g movetype %g\n", wp_drawstarts, wp_zoom, WP_IsScoped(), wp_scopepending, getstatf(STAT_FS_MOVETYPE)));
		print(sprintf("weapon: view %v render-angles %v input-angles %v\n", getproperty(VF_ORIGIN), getproperty(VF_ANGLES), getproperty(VF_CL_VIEWANGLES)));
		return TRUE;
	}
	// CS weapon slots: 1 the scout, 2 a pistol (again: the other one), 3 the knife.
	if (!strcmp(cmd, "slot1")) { localcmd("scout\n"); return TRUE; }
	if (!strcmp(cmd, "slot2"))
	{
		if (wp_weapon == FS_WEAPON_USP) localcmd("glock\n");
		else if (wp_weapon == FS_WEAPON_GLOCK || wp_lastpistol != FS_WEAPON_GLOCK) localcmd("usp\n");
		else localcmd("glock\n");
		return TRUE;
	}
	if (!strcmp(cmd, "slot3")) { localcmd("knife\n"); return TRUE; }
	giving = !strcmp(cmd, "give");
	if (!strcmp(cmd, "knife") || !strcmp(cmd, "usp") || !strcmp(cmd, "scout") || !strcmp(cmd, "glock") ||
	    !strcmp(cmd, "stick") || !strcmp(cmd, "adminstick") || !strcmp(cmd, "bat") || !strcmp(cmd, "longstick") || !strcmp(cmd, "lance"))
	{
		if (strcmp(argv(1), "")) return TRUE;
		arg = cmd;
	}
	else
	{
		if (strcmp(cmd, "surf_weapon") && !giving) return FALSE;
		arg = strtolower(argv(1));
	}
	if (!strcmp(substring(arg, 0, 7), "weapon_")) arg = substring(arg, 7, -1);
	w = 0;
	if (!strcmp(arg, "knife")) w = FS_WEAPON_KNIFE;
	if (!strcmp(arg, "usp")) w = FS_WEAPON_USP;
	if (!strcmp(arg, "scout")) w = FS_WEAPON_SCOUT;
	if (!strcmp(arg, "glock")) w = FS_WEAPON_GLOCK;
	if (!strcmp(arg, "stick") || !strcmp(arg, "longstick")) w = FS_WEAPON_STICK;
	if (!strcmp(arg, "bat")) w = FS_WEAPON_BAT;
	if (!strcmp(arg, "adminstick") || !strcmp(arg, "lance")) w = FS_WEAPON_ADMINSTICK;
	if (!giving)
	{
		if (!strcmp(arg, "1")) w = FS_WEAPON_KNIFE;
		if (!strcmp(arg, "2")) w = FS_WEAPON_USP;
		if (!strcmp(arg, "4")) w = FS_WEAPON_SCOUT;
		if (!strcmp(arg, "8")) w = FS_WEAPON_GLOCK;
	}
	if (!w || strcmp(argv(2), ""))
	{
		if (giving) return FALSE;
		print("surf_weapon knife|usp|scout|glock|bat|stick|lance (or give weapon_glock / give scout)\n");
		return TRUE;
	}
	WP_CancelKnifeChoice();
	if (w == FS_WEAPON_KNIFE) WP_EquipKnife();
	wp_restoreknife = FALSE;
	if (wp_modelmissing && wp_weapon == w) wp_weapon = 0;
	cvar_set("cl_viewweapon", "1");
	localcmd(sprintf("cmd weapon %g\n", w));
	return TRUE;
};

// P2500: the swing drawn on the click. The server swings at the command with the button when its own
// cooldown allows (sv_stick.qc SV_StickFrame), so the same rules here start the first-person bat, the
// body and the whoosh at once; the server's echo arrives a round trip later and is taken as this swing.
// No echo within WP_SwingWindow: refused (a lease, a hold), and the swing is taken back.
float bomb_cooluntil;            // cl_bomb.qc
float() WP_SwingWindow = { return bound(0.15, stof(getplayerkeyvalue(player_localnum, "ping")) * 0.001 + 0.4, 1.3); };     // Lex 23 Dec: +0.25 took back swings a jittery line echoed late, and the echo swung again

// Which tick of the nearest players this screen draws (sv_stick.qc CSEv_sview_s tests the swing there;
// one left out gets the server's estimate, 43 ms off at 300 ms). Reach: the bat's, and the ground covered in the
// swing by you or (P2889) by whoever flies at you: only yours was counted, so a fast one at a standing swinger was left out.
.float wp_reported;
void(vector org) WP_SwingReport =
{
	local entity b, best;
	local float n, d, bd, own;
	local string s;
	if (pb_tick <= 0 && !btl_bomb) return;
	own = vlen(pmove_vel);
	s = "";
	if (btl_bomb) s = sprintf(" 0 %.3f", Bomb_Seen());      // first: the bomb's moment on this screen (sv_bomb.qc Bomb_Off)
	for (n = 0; n < 8 && pb_tick > 0; n += 1)
	{
		best = world;
		bd = 99999;
		for (b = pb_list; b; b = b.pb_nextbody)
		{
			if (!b.pb_n || b.pb_slot == player_localnum + 1 || b.wp_reported == cltime) continue;
			d = vlen(b.origin - org);
			if (d < bd) if (d < 300 + max(own, vlen(b.pb_mvel - pmove_vel)) * 0.7) { bd = d; best = b; }
		}
		if (!best) break;
		best.wp_reported = cltime;
		s = strcat(s, sprintf(" %g %.2f", best.pb_slot, (best.pb_reval / pb_tick) % 65536));
	}
	if (s != "") sendevent("sview", "s", s);
};

void() WP_SwingCancel =
{
	if (cvar("developer") >= 2) print(sprintf("stick: predicted swing at %.3f not confirmed, taken back\n", wp_swingat));
	wp_animat = cltime - STICK_SWING;
	if (qp_self) qp_self.qp_shotat = 0;
	wp_swingat = wp_echo = wp_swingbody = wp_swingsound = 0;
};

// CSQC_Input_Frame, once per outgoing command with its final buttons.
void() WP_SwingInputFrame =
{
	local float w, held, fresh, alt, vol, seq, ping;
	w = getstatf(STAT_ACTIVEWEAPON);
	held = input_buttons & (1 | 4);
	if (held != wp_held) { wp_held = held; wp_heldat = cltime; }
	wp_used = wp_used & held;
	seq = floor(VM_Event() / 8);
	if (seq != wp_inseq) if (w == wp_pweapon) if (!Spec_Active()) if (cvar("cl_predict_swing"))
	if (!(wp_swingat && (seq == (wp_swingseq % 31) + 1 || seq == (wp_swingseq + 1) % 32) && cltime - wp_swingat < WP_SwingWindow()))
	{	// a server swing this side did not draw took the press: spent, not a second swing. Here for every view: in third
		// person nothing did it, and the swing and its whoosh played twice (Lex 23 Dec)
		ping = stof(getplayerkeyvalue(player_localnum, "ping")) * 0.001;
		if (wp_heldat <= cltime - ping) wp_used = wp_used | held;
		wp_pnext = max(wp_pnext, cltime - ping + STICK_SWING - 0.03);
		if (cvar("developer") >= 2) print(sprintf("stick: swing %g was not drawn here\n", seq));
	}
	wp_inseq = seq;
	if (w != wp_pweapon) { wp_pweapon = w; wp_pnext = max(wp_pnext, cltime + 0.2); }    // sv_player.qc's draw delay
	// Lex 23 Dec: one swing a press (sv_stick.qc Stick_Press keeps the same latch). A button down with no bat up, or
	// while the server swings none (a respawn's arming, the freeze, dizzy), is spent: it swings once pressed again.
	// Out, the stats can be the watched player's (their bat), so take out and watching as unarmed.
	if (!Stick_IsWeapon(w) || Spec_Active()) wp_used = held;
	if (btl_on) if (Battle_OutOf(player_localnum) || btl_state == BTL_FREEZE || Battle_DizzyLeft(player_localnum) > 0) wp_used = held;     // P2539
	if (wp_echo) if (floor(VM_Event() / 8) == wp_swingseq) if (cltime - wp_swingat > WP_SwingWindow()) WP_SwingCancel();
	fresh = held - wp_used;
	if (!Stick_IsWeapon(w) || isdemo() || Spec_Active() || !fresh) return;
	if (btl_on) if (!btl_bomb) if (fresh == 4) if (Battle_AltTosses()) { wp_used = held; return; }    // Battle Surf: a right click tosses (P2504)
	if (cltime < wp_pnext || (btl_bomb && time < bomb_cooluntil))     // a miss's recovery bar holds the bat too (sv_stick.qc)
	{	// Lex 23 Dec: a press queued behind a swing leaves with the command its own is drawn on. Sent at once, the server
		// swung ~30 ms before this side did. A right click that is a toss is not held back.
		if (btl_on) if (!btl_bomb) if (Battle_BallsShown() > 0) fresh = fresh & 1;
		input_buttons = input_buttons - (input_buttons & fresh);
		return;
	}
	if (qp_camready) return;     // P2622: a run swings too (sv_stick.qc Stick_Ready)
	wp_used = held;
	alt = !(fresh & 1);
	wp_pnext = cltime + STICK_SWING;
	WP_SwingReport(pmove_org);    // lag compensation, also with cl_predict_swing 0
	if (!cvar("cl_predict_swing")) return;
	wp_swingat = cltime;
	wp_swingalt = alt;
	wp_swinglook = input_angles;
	wp_swingseq = seq;
	wp_echo = wp_swingbody = wp_swingsound = 1;
	wp_animat = cltime;
	if (qp_self)
	{
		qp_self.qp_weapon = w;
		qp_self.rm_alt = alt;
		qp_self.qp_mode = qp_self.rm_reloadat = 0;
		qp_self.qp_shotat = cltime + 0.0001;
		qp_self.qp_shotcount = qp_self.qp_burst = 1;
	}
	vol = bound(0, cvar("cl_weapon_sfx"), 1);
	if (vol)
	{
		Stick_SoundInit();
		Stick_Play(pmove_org + '0 0 40', "ragman/swing.wav", vol * 0.62, 1,
		           w == FS_WEAPON_BAT ? 1.08 : (w == FS_WEAPON_ADMINSTICK ? 0.86 : 1), 0.38);
	}
	else wp_swingsound = 0;
	if (cvar("developer") >= 2) print(sprintf("stick: predicted swing %g alt %g at %.3f\n", w, alt, cltime));
};

// P2639: guns and the knife fire on the click, as P2500 swings. WP_FireInputFrame runs sv_entities.qc
// SV_ShootFrame's rules on each outgoing command (one shot a press, the Glock's burst and the knife while
// held, the cooldowns, mode toggles, sv_player.qc's 1.05 s draw); WP_FireFrame draws the shot, its sound,
// recoil and flash at once and matches the server's events (the 5-bit count in STAT_WEAPONFRAME) to it,
// oldest first. One not echoed within WP_SwingWindow was refused (a hold) and is taken back.

void() WP_FireClear = { wp_fqn = wp_fpn = 0; };
float() WP_FireRTT = { return bound(0, stof(getplayerkeyvalue(player_localnum, "ping")) * 0.001, 1); };

float(float w, float kind) WP_FireDelay =
{
	if (kind == FS_WEV_MODE) return w == FS_WEAPON_USP ? 3.108 : 0.3;
	if (w == FS_WEAPON_KNIFE) return kind == FS_WEV_ALT ? 1.1 : 0.4;
	if (w == FS_WEAPON_SCOUT) return 1.25;
	return kind == FS_WEV_BURST ? 0.5 : 0.15;
};

// The knife's server trace (SV_WeaponRay: eye along the view, 80 reach, the stab 64, players solid)
// against the bodies as this screen draws them. The echo's hit bit has the last word (WP_FireFrame).
float(float alternate) WP_KnifeHits =
{
	local vector src, dir, lo, hi, f, r, u;
	local float t0, t1, ta, tb, reach;
	local entity b;
	reach = alternate ? 64 : 80;
	src = pmove_org + [0, 0, getstatf(STAT_VIEWHEIGHT)];
	f = v_forward; r = v_right; u = v_up;
	makevectors(getproperty(VF_ANGLES));
	dir = v_forward;
	v_forward = f; v_right = r; v_up = u;
	traceline(src, src + dir * reach, TRUE, world);
	reach *= trace_fraction;
	for (b = pb_list; b; b = b.pb_nextbody)
	{
		if (!b.pb_n || b.pb_slot == player_localnum + 1) continue;
		lo = b.origin + PM_HULL_MINS - src;
		hi = b.origin + PM_HULL_MAXS - src;
		t0 = 0; t1 = reach;
		if (fabs(dir_x) < 0.0001) { if (lo_x > 0 || hi_x < 0) continue; }
		else { ta = lo_x / dir_x; tb = hi_x / dir_x; t0 = max(t0, min(ta, tb)); t1 = min(t1, max(ta, tb)); }
		if (fabs(dir_y) < 0.0001) { if (lo_y > 0 || hi_y < 0) continue; }
		else { ta = lo_y / dir_y; tb = hi_y / dir_y; t0 = max(t0, min(ta, tb)); t1 = min(t1, max(ta, tb)); }
		if (fabs(dir_z) < 0.0001) { if (lo_z > 0 || hi_z < 0) continue; }
		else { ta = lo_z / dir_z; tb = hi_z / dir_z; t0 = max(t0, min(ta, tb)); t1 = min(t1, max(ta, tb)); }
		if (t0 <= t1) return TRUE;
	}
	return FALSE;
};

// What a server event shows (WP_Frame's block before P2639), predicted or not.
void(float w, float kind, float legacy) WP_PlayEvent =
{
	if (kind == FS_WEV_MODE)
	{
		if (w == FS_WEAPON_USP) WP_Animate(legacy ? (WP_Silenced() ? "attach" : "detach") : (wp_mode ? "add_silencer" : "detach_silencer"), TRUE, 0.2);
		else if (w == FS_WEAPON_SCOUT)
		{
			wp_zoom = (wp_zoom + 1) % 3;
			wp_scopepending = 0;
			GA_Emit("weapons/zoom.wav", VM_Cvar("cl_weapon_sfx") * 0.8);
		}
		else print(wp_mode ? "Glock: burst fire\n" : "Glock: single fire\n");
	}
	else WP_Shot(w, kind);
};

// A server event nobody drew on the click (prediction off, or the rules disagreed): its cooldown from
// the press it answers, a round trip back, so the next press is not drawn early.
void(float w, float kind) WP_FireSync =
{
	if (kind != FS_WEV_MODE) wp_fplastshot = TRUE;
	wp_fpnext = max(wp_fpnext, cltime - WP_FireRTT() + WP_FireDelay(w, kind));
};

void(float w) WP_FireCancel =
{
	local float i, mode;
	if (cvar("developer") >= 2) print(sprintf("weapon: predicted %g event(s) from %.3f not confirmed, taken back\n", wp_fpn, wp_fpat[0]));
	wp_fptaken += wp_fpn;
	mode = floor(wp_sequence / 4) % 2;
	if (w == FS_WEAPON_SCOUT)
		for (i = wp_fpn - 1; i >= 0; i -= 1) { wp_zoom = wp_fpaux[i]; wp_scopepending = 0; }    // to the oldest's zoom
	wp_mode = mode;
	if (w != FS_WEAPON_KNIFE) wp_fpmode = mode;
	wp_kick = wp_kickvel = wp_burstleft = wp_flashuntil = 0;
	if (wp_animat == wp_fpanimat && wp_until > 0) wp_ready = WP_Animate(WP_Idle(w), FALSE, -0.15);
	wp_fpn = 0;
	wp_fpnext = cltime;
	if (wp_fpbody) { if (qp_self) qp_self.qp_shotat = qp_self.qp_burst = 0; wp_fpbody = 0; }
};

void(float w, float seq, float legacy) WP_FireFrame =
{
	local float d, n, i, kind, mode, aux, last;
	if (wp_fpvm != vm_serial || VM_IsMirroring() || w != wp_fpw || w != wp_fpframew)
	{
		WP_FireClear();
		wp_fpvm = vm_serial;
		wp_fpframew = w;
	}
	wp_fplive = clientcommandframe;
	if (seq != wp_sequence)
	{
		d = floor(seq / 8) - floor(wp_sequence / 8);
		if (d < 0) d += (seq >= 8) ? 31 : 32;       // P2900: counts 1..31 (0 only on spawning; recordings from before it: 0..31)
		if (!d) d = 1;
		wp_sequence = seq;
		kind = seq % 4;
		mode = floor(seq / 4) % 2;
		n = min(d, wp_fpn);
		if (n > 0)
		{
			aux = wp_fpaux[n - 1];
			last = wp_fpkind[n - 1];
			for (i = n; i < wp_fpn; i += 1)
			{
				wp_fpat[i - n] = wp_fpat[i]; wp_fpkind[i - n] = wp_fpkind[i]; wp_fpaux[i - n] = wp_fpaux[i];
			}
			wp_fpn -= n;
			wp_fpechoes += n;
			if (cvar("developer") >= 2) print(sprintf("weapon: echo of %g predicted event(s) at %.3f, %g left\n", n, cltime, wp_fpn));
			// The server's trace met a player this screen's missed: WP_Bullet's hit sound, now.
			if (w == FS_WEAPON_KNIFE) if (n == d) if (mode) if (!aux) if (last != FS_WEV_MODE)
				GA_Emit(CF_KnifeSound(TRUE, kind == FS_WEV_ALT), VM_Cvar("cl_weapon_sfx") * 0.7);
		}
		if (n < d)
		{
			wp_fpserver += 1;
			if (cvar("developer") >= 2) print(sprintf("weapon: server event %g kind %g at %.3f\n", floor(seq / 8), kind, cltime));
			if (!wp_fpn) wp_mode = mode;
			WP_PlayEvent(w, kind, legacy);
			WP_FireSync(w, kind);
		}
		if (!wp_fpn && !wp_fqn)
		{
			wp_mode = mode;
			if (w != FS_WEAPON_KNIFE) wp_fpmode = mode;
		}
	}
	for (i = 0; i < wp_fqn && wp_ready; i += 1)
	{
		kind = wp_fqkind[i];
		if (kind == FS_WEV_MODE) { aux = wp_zoom; wp_mode = !wp_mode; }
		else if (w == FS_WEAPON_KNIFE) { wp_mode = WP_KnifeHits(kind == FS_WEV_ALT); aux = wp_mode; }
		else aux = wp_zoom;
		last = wp_animat;
		WP_PlayEvent(w, kind, legacy);
		if (wp_animat != last) wp_fpanimat = wp_animat;
		wp_fpat[wp_fpn] = cltime; wp_fpkind[wp_fpn] = kind; wp_fpaux[wp_fpn] = aux;
		wp_fpn += 1;
		wp_fpshots += 1;
		if (cvar("developer") >= 2) print(sprintf("weapon: predicted %g kind %g mode %g at %.3f\n", w, kind, wp_mode, cltime));
	}
	wp_fqn = 0;
	if (wp_fpn) if (cltime - wp_fpat[0] > WP_SwingWindow()) WP_FireCancel(w);
};

// CSQC_Input_Frame, once per outgoing command with its final buttons (after WP_SwingInputFrame).
void() WP_FireInputFrame =
{
	local float w, b0, b3, gun, kind, alternate;
	w = getstatf(STAT_ACTIVEWEAPON);
	b0 = input_buttons & 1;
	b3 = (input_buttons & 4) != 0;
	if (w != wp_fpw)
	{	// sv_player.qc's switch: buttons held then fire nothing, mode 0, no shot for 1.05 s from the
		// server's switch, which this stat shows a round trip after the command that asked for it
		wp_fpw = w;
		wp_fplastshot = b0; wp_fplastalt = b3;
		wp_fpmode = 0;
		wp_fpnext = cltime + 1.05 - WP_FireRTT();
		WP_FireClear();     // the server restarts the serial: nothing of the last weapon's will echo
	}
	if (wp_fpbody) if (cltime - wp_fpbodyat > WP_SwingWindow()) wp_fpbody = 0;
	if (w != FS_WEAPON_KNIFE && w != FS_WEAPON_USP && w != FS_WEAPON_SCOUT && w != FS_WEAPON_GLOCK) return;
	if (getstatf(STAT_FS_MOVETYPE) != MOVETYPE_WALK) return;
	gun = (w != FS_WEAPON_KNIFE);
	alternate = (b3 && !wp_fplastalt);
	wp_fplastalt = b3;
	if (!b0) wp_fplastshot = FALSE;
	if (cltime < wp_fpnext) return;
	kind = -1;
	if (alternate && gun)
	{
		wp_fpmode = !wp_fpmode;
		kind = FS_WEV_MODE;
	}
	else if (b0 || (b3 && !gun))
	{
		if (!gun || (w == FS_WEAPON_GLOCK && wp_fpmode) || !wp_fplastshot)
		{
			wp_fplastshot = TRUE;
			kind = FS_WEV_FIRE;
			if (!gun && b3) kind = FS_WEV_ALT;
			if (w == FS_WEAPON_GLOCK && wp_fpmode) kind = FS_WEV_BURST;
		}
	}
	if (kind < 0) return;
	wp_fpnext = cltime + WP_FireDelay(w, kind);
	if (!cvar("cl_predict_fire") || isdemo() || Spec_Active() || VM_IsMirroring()) return;
	// WP_FireFrame ran for the last command or two, whatever the frame rate (a 0.25 s cltime test lost a 10 fps
	// client's shots whenever one of its frames ran long)
	if (clientcommandframe - wp_fplive <= 2 && wp_ready && wp_weapon == w && wp_fpn + wp_fqn < WP_FQ)
	{
		wp_fqkind[wp_fqn] = kind;
		wp_fqn += 1;
	}
	// Your body's shot (third person, shadows), as QP_ReadShot reads the server's; its echo skips.
	// The server sends that echo (STAT_QP_SHOT) only to a client advertising the Quake body.
	if (kind != FS_WEV_MODE) if (qp_self) if (qp_advertised) if (LT_StatsAreMine()) if (!getstatf(STAT_FS_SPEC))
	{
		qp_self.qp_weapon = w;
		qp_self.rm_reloadat = 0;
		qp_self.rm_alt = (kind == FS_WEV_ALT);
		qp_self.qp_mode = gun ? wp_fpmode : 0;
		if (w == FS_WEAPON_USP && WP_LegacyGun(w)) qp_self.qp_mode = !qp_self.qp_mode;
		qp_self.qp_shotat = cltime + 0.0001;
		qp_self.qp_shotcount = qp_self.qp_burst = (kind == FS_WEV_BURST ? 3 : 1);
		wp_fpbody += 1;
		wp_fpbodyat = cltime;
	}
};
