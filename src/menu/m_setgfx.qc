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
	hint = n ? sprintf("%g setting%s below differ%s from a fresh install", n, n == 1 ? "" : "s", n == 1 ? "s" : "") :
		"Every setting below is at its default";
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

void() MSet_Graphics =
{
	local float tab, i, row, flags, cy, cur, hit, reload;
	local string rows, def, cv, label, hint, aliases, names, vals, id, lock, why, value;

	// P2440 added both MENU latewarp_option and real water checks. Earlier
	// MENU engines answer checkextension by name alone, even on Vulkan.
	ui_gfx_waterbudget = ui_gfx_waterscreen = FALSE;
	if (checkbuiltin(latewarp_option))
	{
		ui_gfx_waterbudget = checkextension("FTE_CSQC_HL2_WATER_BUDGET");
		ui_gfx_waterscreen = checkextension("FTE_CSQC_HL2_WATER_SCREEN");
	}
	MSet_GfxReset();
	for (tab = 0; tab < GFX_TABS; tab = tab + 1)
	{
		rows = Gfx_TabRows(tab);
		for (i = 0; ; i = i + 1)
		{
			row = stof(Gfx_Field(rows, i, " "));
			if (!row) break;
			def = Gfx_Def(row);
			cv = Gfx_Field(def, 0, "|");
			label = Gfx_Field(def, 1, "|");
			if (tab == GFX_LW_TAB) label = strcat("LateWarp: ", label);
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
			aliases = strcat(cv, " ", Gfx_TabName(tab), " ", names, " gfx_menu");
			if (row == 32 || row == 33) aliases = strcat(aliases, " msaa antialiasing aa");
			if (row == 31) aliases = strcat(aliases, " resolution supersampling");
			if (reload) aliases = strcat(aliases, " reload restart");
			cy = MSet_FilterRow(label, hint, aliases);
			if (cy < 0) continue;
			id = strcat("set_", cv);
			value = Gfx_DefaultName(row);
			if (value != "") value = strcat("   default ", value);
			sui_tooltip_at([0, mset_y - mset_rh - MSET_GAP], [mset_w, mset_rh], id, strcat(hint, "\n", cv, value), 2);
			if (lock != "")
			{
				MSet_Info(cy, "", lock, COL_DIM);
				continue;
			}
			vals = Gfx_Field(def, 2, "|");
			cur = Gfx_Nearest(vals, MSet_RagValue(cv, 1));
			hit = MSet_Seg(id, cy, strreplace(";", "|", names), cur);
			if (hit < 0) continue;
			value = Gfx_Field(vals, hit, " ");
			if (value == "") continue;
			if (tab == GFX_LW_TAB) latewarp_option(row - GFX_LW_FIRST, stof(value));
			else localcmd(sprintf("seta %s %s\n", cv, value));
		}
	}
};
