// Shared Christmas gate and prop names. cl_xmas builds decorations from zones;
// cl_snow traces the live map. Neither needs a list of supported maps.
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
void(entity b) Xmas_BodyCrash;

string(float step, float floornz, vector feet) Winter_Footstep =
{
	if (!Xmas_On() || floornz < 0.7 || !Xmas_SnowCover()) return "";
	return Xmas_SnowStep(feet, step);
};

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

#include "../shared/sh_xmasmigration.qc"

void() Winter_Init =
{
	registercvar("r_christmas", "2", CVAR_ARCHIVE);
	registercvar("r_christmas_rev", "0", CVAR_ARCHIVE);
	registercvar("r_christmas_date", "");
	Xmas_Migrate(cvar_set);
	Xmas_Date();
	registercvar("r_winter_props", "1", CVAR_ARCHIVE);
};
