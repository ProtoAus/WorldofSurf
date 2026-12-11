#define GA_RAMP_DEFAULT 1

float() GA_WindVariant =
{
	// The old Open wind (2) is now the speed cue. Fall back to Tunnel.
	return floor(cvar("sfx_strafe_variant") + 0.5) == 1;
};

float() GA_SlideVariant =
{
	return bound(0, floor(cvar("sfx_ramp_variant") + 0.5), 2);
};

// The menu may start before gameplay, or not at all. Both VMs share the level.
void() GA_RegisterLevel =
{
	registercvar("sfx_strafe", "1", 32);
	registercvar("sfx_strafe_threshold", "0.35", 32);
	registercvar("sfx_strafe_variant", "0", 32);
	registercvar("sfx_air", "1", 32);
	registercvar("sfx_ramp", "0.7", 32);
	registercvar("sfx_ramp_variant", ftos(GA_RAMP_DEFAULT), 32);
	registercvar("sfx_ramp_stereo", "0.35", 32); // P2274: how far the slide leans to the ramp's side
	registercvar("sfx_lobby", "1", 32);
	registercvar("cl_game_sfx", "1", 32); // archive
	registercvar("cl_game_sfx_rev", "0", 32);
	if (cvar("cl_game_sfx_rev") >= 2) return;

	// An old default was archived even if the player never touched it. Move each
	// once; preserve nonzero levels and any later change.
	if (cvar("cl_game_sfx_rev") < 1)
	if (cvar("cl_game_sfx") == 0)
		cvar_set("cl_game_sfx", "1");
	// P2274: other surfers' slides are on by default (was 0, the menu's off).
	if (cvar("sfx_lobby") == 0)
		cvar_set("sfx_lobby", "1");
	cvar_set("cl_game_sfx_rev", "2");
};
