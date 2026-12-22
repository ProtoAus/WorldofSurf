// P2592: lobby builds use the existing surf_ catalogue and download route.
// No prefix wildcard: a new BSP must pass the dedicated practice run first.
#define TRICK_JUNGLE "surf_trick_xmasjungle_b16_v4"
#define TRICK_APPRECIATION "surf_trick_appreciation_b09"
#define TRICK_COMPACT "surf_trick_compact_b04"

string(string m) Trick_Pin =
{
	if (!strcmp(m, TRICK_JUNGLE)) return "fca25424";
	if (!strcmp(m, TRICK_APPRECIATION)) return "fc910e4b";
	if (!strcmp(m, TRICK_COMPACT)) return "a1fbf3b7";
	return "";
};
