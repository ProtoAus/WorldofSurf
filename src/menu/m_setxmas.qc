// Each axis has its own slider id, but the three numbers are archived together.
void(string name, string label, string hint, float axis, vector fallback, vector range, string fmt) MSet_XmasAxis =
{
	local vector triple;
	local float cy, v, steps, t, r, newvalue;
	local string id, value;
	cy = MSet_FilterRow(label, hint, name);
	if (cy < 0) return;
	triple = fallback;
	if (cvar_type(name)) triple = stov(cvar_string(name));
	v = (axis == 0) ? triple_x : ((axis == 1) ? triple_y : triple_z);
	value = sprintf(fmt, v);
	if (cvar_type(name) & MSET_READONLY)
	{
		MSet_Info(cy, "", strcat(value, " (locked)"), COL_DIM);
		return;
	}
	id = sprintf("set_%s_%g", name, axis);
	steps = rint((range_y - range_x) / range_z);
	t = bound(0, (v - range_x) / (range_y - range_x), 1);
	mset_ragslide = t;
	r = MSet_Slider(id, strcat(id, "_down"), strcat(id, "_up"), cy, t, steps, value, MSet_RagSlide);
	if (!r && mset_ragslide == t) return;
	newvalue = range_x + bound(0, rint(mset_ragslide * steps) + r, steps) * range_z;
	if (fabs(newvalue - v) <= 0.00001) return;
	if (axis == 0) triple_x = newvalue;
	else if (axis == 1) triple_y = newvalue;
	else triple_z = newvalue;
	Xmas_Migrate(MM_Seta);
	MM_Seta(name, sprintf("%g %g %g", triple_x, triple_y, triple_z));
};

void() MSet_Christmas =
{
	MSet_RagChoice("ui_celebrations", "Home celebrations", "Menu snow and release fireworks", 1, "Off|On");
	MSet_RagChoice("r_christmas", "Christmas mode", "Auto: 1 Dec to 8 Jan", 2, "Off|On|Auto");
	MSet_RagChoice("r_snow", "Falling snow", "Show snowflakes", 1, "Off|On");
	MSet_RagChoice("r_snow_indoor", "Snow everywhere", "Include indoors and under roofs", 0, "Off|On");
	MSet_RagChoice("r_snow_pvs", "Snow visibility", "Skip hidden areas outdoors", 1, "All|Visible only");
	MSet_RagSlider("r_snow_density", "Snow density", "Share of flakes drawn", '0 1 0.05', 0.7, "%.2f");
	MSet_RagSlider("r_snow_layers", "Snow layers", "2 doubles the flake count", '1 2 1', 1, "%g");
	MSet_RagSlider("r_snow_px", "Flake size", "0 uses world size", '0 6 0.05', 1.25, "%.2f px");
	MSet_RagSlider("r_snow_alpha", "Flake opacity", "0 transparent, 1 solid", '0 1 0.05', 0.6, "%.2f");
	MSet_XmasAxis("r_snow_colour", "Flake colour: red", "Snow RGB tint", 0, '0.95 0.97 1', '0 1 0.01', "%.2f");
	MSet_XmasAxis("r_snow_colour", "Flake colour: green", "Snow RGB tint", 1, '0.95 0.97 1', '0 1 0.01', "%.2f");
	MSet_XmasAxis("r_snow_colour", "Flake colour: blue", "Snow RGB tint", 2, '0.95 0.97 1', '0 1 0.01', "%.2f");
	MSet_RagSlider("r_snow_sparkle", "Flake sparkle", "Twinkle intensity", '0 1 0.05', 0.7, "%.2f");
	MSet_RagSlider("r_snow_glint", "Flake glints", "Bright flashes of light", '0 1 0.05', 0.5, "%.2f");
	MSet_RagSlider("r_snow_speed", "Fall speed", "Units per second", '0 300 5', 70, "%g");
	MSet_RagSlider("r_snow_sway", "Flake sway", "Side-to-side drift in units", '0 100 1', 18, "%g");
	MSet_XmasAxis("r_snow_wind", "Snow wind X", "Units per second", 0, '6 4 0', '-200 200 1', "%g");
	MSet_XmasAxis("r_snow_wind", "Snow wind Y", "Units per second", 1, '6 4 0', '-200 200 1', "%g");
	MSet_XmasAxis("r_snow_wind", "Snow wind Z", "Positive lifts flakes (units/s)", 2, '6 4 0', '-200 200 1', "%g");
	if (cvar_type("r_snow_streaks") & (GFX_TYPEFLAG_ENGINE | MSET_GFX_DESC))
		MSet_RagChoice("r_snow_streaks", "Snow streaks", "Stretch moving flakes", 0, "Off|On");
	MSet_RagSlider("r_snow_streak", "Streak duration", "Motion blur duration, 0 off", '0 0.1 0.005', 0.03, "%.3f s");
	MSet_RagSlider("r_snow_streakmax", "Streak limit", "0 for unlimited length", '0 192 4', 48, "%g px");
	MSet_RagSlider("r_snow_spinblur", "Turning blur", "Snow streaks when you turn", '0 1 0.05', 0.5, "%.2f");
	MSet_RagSlider("r_xmas_floor", "Floor snow", "OpenGL or supported Vulkan maps", '0 1 0.05', 1, "%.2f");
	MSet_RagChoice("r_xmas_snowpatch", "Deep snow at starts", "Reload map to add patches", 1, "Off|On");
	MSet_RagSlider("r_xmas_patchdepth", "Deep snow depth", "Units, reload map to apply", '1 16 1', 6, "%g");
	MSet_RagSlider("r_xmas_patchlight", "Deep snow brightness", "1 matches map lighting", '0 4 0.05', 1, "%.2fx");
	MSet_RagChoice("r_xmas_drag", "Snow tracks", "Feet drag trenches in deep snow", 1, "Off|On");
	MSet_RagChoice("r_winter_props", "Winter decorations", "Trees, snowmen and gifts", 1, "Off|On");
	MSet_RagChoice("r_colin_winter", "Colin winter theme", "Map-specific extras; reload map", 1, "Off|On");
	MSet_RagSlider("r_xmas_proplight", "Decoration brightness", "1 matches the floor", '0 4 0.05', 1, "%.2fx");
	MSet_RagSlider("r_xmas_fog", "Christmas fog", "On maps without fog", '0 2 0.05', 1, "%.2f");
	MSet_RagSlider("r_xmas_grade", "Snowy colour grade", "On maps without a colour grade", '0 1 0.05', 1, "%.2f");
	MSet_RagSlider("r_xmas_sounds", "Christmas volume", "Sleigh bells and ho ho ho", '0 1 0.05', 0.6, "%.2f");
	MSet_RagChoice("r_xmas_hatfall", "Hat falls off", "Crashes knock off Santa hats", 1, "Off|On");
};
