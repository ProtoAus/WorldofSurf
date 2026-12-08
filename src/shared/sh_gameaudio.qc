// The menu may start before gameplay, or not at all. Both VMs share the level.
void() GA_RegisterLevel =
{
	registercvar("sfx_strafe", "1", 32);
	registercvar("sfx_ramp", "1", 32);
	registercvar("sfx_lobby", "0", 32);
	registercvar("cl_game_sfx", "1", 32); // archive
	registercvar("cl_game_sfx_rev", "0", 32);
	if (cvar("cl_game_sfx_rev")) return;

	// The old default 0 was archived even if the player never touched it.
	// Move that value once; preserve nonzero levels and any later mute.
	if (cvar("cl_game_sfx") == 0)
		cvar_set("cl_game_sfx", "1");
	cvar_set("cl_game_sfx_rev", "1");
};
