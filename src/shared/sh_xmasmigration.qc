// Archived configs include old defaults. Preview the first-map changes in Settings,
// but only apply them on a map or BEFORE an edit (including an explicit Off).
float() Xmas_Revision =
{
	if (!cvar_type("r_christmas_rev")) return 0;
	return cvar("r_christmas_rev");
};

string(string name) Xmas_Migration =
{
	local float rev;
	if (strcmp(name, "r_christmas") && strcmp(name, "r_snow_px") && strcmp(name, "r_snow_layers") && strcmp(name, "r_snow_sparkle")) return "";
	rev = Xmas_Revision();
	if (rev >= 2293 || !cvar_type(name)) return "";
	if (!strcmp(name, "r_christmas") && rev < 2287 && !strcmp(cvar_string(name), "0")) return "2";
	if (!strcmp(name, "r_snow_px") && !strcmp(cvar_string(name), "1.7")) return "1.25";
	if (!strcmp(name, "r_snow_layers") && !strcmp(cvar_string(name), "2")) return "1";
	if (!strcmp(name, "r_snow_sparkle") && !strcmp(cvar_string(name), "1")) return "0.7";
	return "";
};

void(string name, void(string key, string val) save) Xmas_MigrateOne =
{
	local string value;
	value = Xmas_Migration(name);
	if (value != "") save(name, value);
};

void(void(string key, string val) save) Xmas_Migrate =
{
	if (Xmas_Revision() >= 2293) return;
	Xmas_MigrateOne("r_christmas", save);
	Xmas_MigrateOne("r_snow_px", save);
	Xmas_MigrateOne("r_snow_layers", save);
	Xmas_MigrateOne("r_snow_sparkle", save);
	save("r_christmas_rev", "2293");
};
