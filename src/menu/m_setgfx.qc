#include "../shared/sh_gfx.qc"

#define MSET_GFX_PRIVATE 4   // CVAR_TYPEFLAG_PRIVATE
#define MSET_GFX_DESC    16  // CVAR_TYPEFLAG_HASDESCRIPTION

// Missing vbsp_* switches belong to CSQC and all default to On. Engine/plugin rows
// must already exist: never create a stand-in for a missing renderer feature.
string(float row, string cv, float flags) MSet_GfxLock =
{
	if (!flags && strncmp(cv, "vbsp_", 5)) return "Unavailable";
	if (flags & MSET_READONLY) return "Locked";
	if (row >= 38 || row == 35 || row == 37)
	if (!(flags & MSET_GFX_DESC)) return "Needs newer engine";
	if (row >= GFX_LW_FIRST && row <= GFX_LW_LAST)
	{
		if (!checkbuiltin(latewarp_option) || !checkbuiltin(latewarp_target)) return "Needs newer engine";
		if (!Milk_Supported()) return "OpenGL only";
	}
	else if (flags & MSET_GFX_PRIVATE) return "Locked";
	if (row == 40 || row == 41 || row == 42)
	if (!Milk_Supported()) return "OpenGL only";
	return "";
};

// Dependencies are hints, not locks: like gfx_menu, let players set up the next map.
string(float row) MSet_GfxHint =
{
	local float mode;
	if (row == 5 || row == 6)
	{
		if (MSet_RagValue("hl2_water", -1) != 3 && MSet_RagValue("hl2_refract", -1) != 2) return "Needs dithered water or glass";
		if (row == 5 && MSet_RagValue("hl2_dither_force", 0) > 0) return "Set by Dither level";
	}
	if (row == 39 || row == 40)
	if (!MSet_RagValue("r_shadows_active", MSet_RagValue("r_shadows", 0) == 2)) return "Needs shadow maps";
	if (row == 43)
	{
		mode = MSet_RagValue("r_renderscale", 1);
		if (mode <= 0 || mode >= 1) return "Needs scale below 1x";
	}
	if (row == 50 && !MSet_RagValue("r_postprocess", 1)) return "Needs Post-process";
	if (row == 44) return "Mode changes apply next run";
	if (row > GFX_LW_FIRST && row <= GFX_LW_LAST)
	{
		mode = MSet_RagValue("r_latewarp", 0);
		if (row == 49) return mode ? "" : "Enable LateWarp first";
		if (mode != 2) return "Presenter only";
		if (latewarp_target() < 0) return "Presenter inactive";
		if (row == 45 && cvar("r_latewarp_cap") < 0 && !latewarp_target()) return "No adaptive cap";
		if (row == 46 && latewarp_target() > 0) return "Adaptive pacing";
	}
	return "";
};

// P2465: Reset all, above the rows; the in-game panel's footer has the same (Gfx_ResetAll).
float mset_gfxarm, mset_gfxshow, mset_gfxn, mset_gfxr;
void() MSet_GfxReset =
{
	local float cy, n;
	local string hint;
	n = Gfx_ResetAll(FALSE);
	hint = n ? sprintf("%g graphics setting%s differ%s from a fresh install", n, n == 1 ? "" : "s", n == 1 ? "s" : "") :
		"Every graphics setting is at its default";
	if (cltime < mset_gfxshow && cltime > mset_gfxshow - 7)
		hint = sprintf("%g put back%s", mset_gfxn, mset_gfxr ? sprintf("; %g apply on a fresh map load", mset_gfxr) : "");
	cy = MSet_FilterRow("Reset graphics", hint, "reset defaults default restore fresh gfx_menu");
	if (cy < 0) return;
	sui_tooltip_at([0, mset_y - mset_rh - MSET_GAP], [mset_w, mset_rh], "set_gfx_reset",
		"Puts every graphics setting back to what a fresh install starts with. Click twice to confirm.\ngfx_menu reset", 2);
	if (cltime >= mset_gfxarm || !n) mset_gfxarm = 0;
	if (MT_Button("set_gfx_reset", [mset_cx, cy], [176, MSET_CH], mset_gfxarm ? "Confirm reset" : "Reset all",
	              mset_gfxarm ? 2 : 0, n > 0))
	{
		if (mset_gfxarm)
		{
			mset_gfxn = Gfx_ResetAll(TRUE);
			mset_gfxr = gfx_resetreload;
			mset_gfxshow = cltime + 6;
			mset_gfxarm = 0;
			print(sprintf("graphics reset: %g back to default\n", mset_gfxn));
		}
		else mset_gfxarm = cltime + 3;
	}
	if (mset_gfxarm) MSet_PillAt(mset_cx + 188, cy, "CLICK AGAIN", COL_ACCENT);
	else if (n) MSet_PillAt(mset_cx + 188, cy, sprintf("%g CHANGED", n), COL_DIM);
};

// P2597 (Lex 22 Dec): the rows that move frame rate or image quality most, then the rest behind
// More settings. LateWarp, prop and model lighting, Lightmap, Areaportals, Tool brushes, Animated and
// Grass distance are only in the in-game panel (gfx_menu). Gfx_Def row numbers.
#define MSET_GFX_MAIN "31 43 32 33 1 2 38 16 8 37 50 41"
#define MSET_GFX_MORE "11 27 29 28 36 15 14 12 13 30 34 35 3 5 6 9 7 10 39 40"

void(float row, string extra) MSet_GfxRow =
{
	local float flags, cy, cur, hit, reload, lw;
	local string def, cv, label, hint, aliases, names, vals, id, lock, why, value;
	def = Gfx_Def(row);
	cv = Gfx_Field(def, 0, "|");
	label = Gfx_Field(def, 1, "|");
	lw = (row >= GFX_LW_FIRST && row <= GFX_LW_LAST);
	if (lw) label = strcat("LateWarp: ", label);
	names = Gfx_Field(def, 3, "|");
	hint = Gfx_Field(def, 5, "|");
	flags = cvar_type(cv);
	lock = MSet_GfxLock(row, cv, flags);
	reload = Gfx_DefNeedsReload(def);
	if (reload) hint = strcat("Fresh map load or rebuild. ", hint);
	if (lock == "")
	{
		why = MSet_GfxHint(row);
		if (why != "") hint = strcat(why, ". ", hint);
	}
	aliases = strcat(cv, " ", names, " gfx_menu", extra);
	if (row == 32 || row == 33) aliases = strcat(aliases, " msaa antialiasing aa");
	if (row == 31) aliases = strcat(aliases, " resolution supersampling");
	if (row == 1 || row == 2) aliases = strcat(aliases, " refraction reflection");
	if (reload) aliases = strcat(aliases, " reload restart");
	cy = MSet_FilterRow(label, hint, aliases);
	if (cy < 0) return;
	id = strcat("set_", cv);
	value = Gfx_DefaultName(row);
	if (value != "") value = strcat("   default ", value);
	sui_tooltip_at([0, mset_y - mset_rh - MSET_GAP], [mset_w, mset_rh], id, strcat(hint, "\n", cv, value), 2);
	if (lock != "")
	{
		MSet_Info(cy, "", lock, COL_DIM);
		return;
	}
	vals = Gfx_Field(def, 2, "|");
	cur = Gfx_Nearest(vals, MSet_RagValue(cv, 1));
	hit = MSet_Seg(id, cy, strreplace(";", "|", names), cur);
	if (hit < 0) return;
	value = Gfx_Field(vals, hit, " ");
	if (value == "") return;
	if (lw) latewarp_option(row - GFX_LW_FIRST, stof(value));
	else localcmd(sprintf("seta %s %s\n", cv, value));
};

void() MSet_Graphics =
{
	local float i, row, cy, hit;
	local string k;

	// P2440 added both MENU latewarp_option and real water checks. Earlier
	// MENU engines answer checkextension by name alone, even on Vulkan.
	ui_gfx_waterbudget = ui_gfx_waterscreen = FALSE;
	if (checkbuiltin(latewarp_option))
	{
		ui_gfx_waterbudget = checkextension("FTE_CSQC_HL2_WATER_BUDGET");
		ui_gfx_waterscreen = checkextension("FTE_CSQC_HL2_WATER_SCREEN");
	}
	for (i = 0; ; i = i + 1)
	{
		row = stof(Gfx_Field(MSET_GFX_MAIN, i, " "));
		if (!row) break;
		MSet_GfxRow(row, " performance fps");
	}
	if (!mset_searching)
	{
		cy = MSet_Row("More settings", "Map effects, detail and fine-tuning");
		hit = MSet_Seg("set_gfx_more", cy, "Hide|Show", mset_gfxmore);
		if (hit >= 0) mset_gfxmore = hit;
	}
	if (mset_searching || mset_gfxmore)
	for (i = 0; ; i = i + 1)
	{
		row = stof(Gfx_Field(MSET_GFX_MORE, i, " "));
		if (!row) break;
		MSet_GfxRow(row, "");
	}
	MSet_GfxReset();
	k = MSet_Key("gfx_menu");
	MSet_Note(strcat("Every graphics setting, LateWarp and prop lighting included, is in the in-game graphics panel: ",
	          (k != "") ? strcat("press ", k, " in a game.") : "type gfx_menu in a game."), COL_DIM);
};
