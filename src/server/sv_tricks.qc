/* P2592: unranked Trick Surf. The only inputs are server brush contacts. No
   new zone types, personal bests, or client-supplied progress. The long line
   on Christmas Jungle shares its launch with the two-contact introductory
   drill. Each bit is a POSITION, not a unique surface: going back through a
   gap only counts after actually leaving it. */
#define TRICK_MAX 24
string trick_steps[TRICK_MAX];
entity trick_brush[TRICK_MAX];
string trick_title;
float trick_intro, trick_bad;
vector trick_from, trick_aim;

void(string label) Trick_Step =
{
	if (trick_n >= TRICK_MAX) { trick_bad = TRUE; return; }
	trick_steps[trick_n] = label;
	trick_brush[trick_n] = world;
	++trick_n;
};

void() Trick_Map =
{
	local string pin;
	trick_live = trick_intro = trick_n = trick_bad = 0;
	if (strlen(infokey(world, "fs_tricks"))) forceinfokey(world, "fs_tricks", "");
	pin = Trick_Pin(mapname);
	if (!strlen(pin)) return;
	if (strcmp(pin, infokey(world, "*mapcrc")) || strlen(Lobby_Race()) || Battle_MapPlays(mapname)) return;
	if (!strcmp(mapname, TRICK_JUNGLE))
	{
		trick_title = "Rooftop Launch";
		trick_from = '3860 -9408 8024'; trick_aim = '0 180 0';
		// Guided practice for !fish, trick.surf 16243. The order matters,
		// including the return through the E gap. Not an official time.
		Trick_Step("SE Rooftops");
		Trick_Step("SE Rooftops Booster");
		trick_intro = trick_n;
		Trick_Step("S Upper Ground");
		Trick_Step("SW Yellow Ramp 7 Spine");
		Trick_Step("SW Yellow Ramp 6");
		Trick_Step("SW Concrete Tube 2");
		Trick_Step("W Blue Ramp 4 Spine");
		Trick_Step("W Orange Teleporter");
		Trick_Step("NW Rooftops");
		Trick_Step("C Strip Top Under Beam");
		Trick_Step("C Strip Top");
		Trick_Step("C Orange Ramp 2 Spine");
		Trick_Step("E Brown Ramp 4");
		Trick_Step("E Under High Platform");
		Trick_Step("E Large Pillar Gap South");
		Trick_Step("E Under High Platform");
		Trick_Step("E Brown Ramp 4");
		Trick_Step("SE Brown Ramp 2");
		Trick_Step("SE Spawn Brown Platform");
	}
	else if (!strcmp(mapname, TRICK_APPRECIATION))
	{
		trick_title = "Double Drop";
		trick_from = '-10560 -448 4612'; trick_aim = '0 0 0';
		Trick_Step("Spawn Top Floor");
		Trick_Step("Spawn Front Ramp");
		Trick_Step("Spawn Middle Floor");
		Trick_Step("Spawn Bottom Ramp");
		Trick_Step("Spawn Bottom Floor");
		trick_intro = trick_n;
	}
	else if (!strcmp(mapname, TRICK_COMPACT))
	{
		trick_title = "Thread the Towers";
		trick_from = '3328 -1728 5504'; trick_aim = '0 270 0';
		Trick_Step("Spawn Platform");
		Trick_Step("Under Stage 8 Ramp 1");
		Trick_Step("Stage 1 Ramp 1");
		Trick_Step("Between Spawn Towers");
		trick_intro = trick_n;
	}
};

void(entity t) Trick_Bind =
{
	local float i;
	if (strcmp(t.classname, "trigger_multiple") || str2chr(t.model, 0) != 42) return;
	for (i = 0; i < trick_n; ++i)
	{
		if (strcmp(t.targetname, trick_steps[i])) continue;
		if (trick_brush[i]) trick_bad = TRUE;
		trick_brush[i] = t;
		t.trick_bits |= (int)1 << (int)i;
	}
};

void() Trick_Ready =
{
	local float i;
	local entity t;
	if (!trick_n) return;
	trick_live = FALSE;
	for (i = 0; i < trick_n; ++i)
	{
		t = trick_brush[i];
		if (!t || wasfreed(t) || !t.modelindex || t.solid != SOLID_BSPTRIGGER || !t.trick_bits)
		{
			print(sprintf("Trick Surf: missing active brush for %s\n", trick_steps[i]));
			trick_bad = TRUE;
		}
	}
	if (!trick_bad && !zone_count && trick_intro > 1) trick_live = TRUE;
	forceinfokey(world, "fs_tricks", trick_live ? "1" : "");
	print(sprintf("Trick Surf: %s on %s (%g steps)\n", trick_live ? "ready" : "refused", mapname, trick_n));
};

string(entity p) Trick_Name = { return p.trick_goal > trick_intro ? "Fish" : trick_title; };

void(entity p, string text) Trick_Tell =
{
	sprint(p, PRINT_HIGH, strcat("^5Trick Surf^7 | ", text, "\n"));
};

void(entity p) Trick_Help =
{
	Trick_Tell(p, sprintf("Practice: !trick for %s (%g steps)%s. !r retries, !trick off stops.",
		trick_title, trick_intro, trick_intro < trick_n ? ", !fish for Fish (19 steps, 264 u/s start)" : ""));
};

void(entity p, string reason) Trick_Stop =
{
	p.trick_now = p.trick_prev = 0;
	p.trick_next = -1;
	Trick_Tell(p, strcat(reason, "  !r to retry."));
};

// Consume the last command's contacts together. Edict traversal order must
// not let touching two overlapping brushes in one move skip a requirement.
void(entity p) Trick_Command =
{
	local int entered, expected;
	if (!p.trick_goal || p.trick_next < 0) return;
	if (p.movetype != MOVETYPE_WALK || p.health <= 0 || p.run_pmhold || p.rec_sl_hold || p.rec_wt_hold || p.rec_gh_on || p.btl_warps != p.trick_warps)
	{
		Trick_Stop(p, "Attempt interrupted.");
		return;
	}
	entered = p.trick_now & (~p.trick_prev) & (((int)1 << (int)p.trick_goal) - (int)1);
	p.trick_prev = p.trick_now;
	p.trick_now = 0;
	if (!entered) return;
	expected = (int)1 << (int)p.trick_next;
	if (!(entered & expected))
	{
		Trick_Stop(p, strcat("Out of order. Expected ", trick_steps[p.trick_next], "."));
		return;
	}
	++p.trick_next;
	if (p.trick_next == p.trick_goal)
		Trick_Stop(p, sprintf("%s practice complete! %g/%g.", Trick_Name(p), p.trick_goal, p.trick_goal));
	else
		Trick_Tell(p, sprintf("%s %g/%g  Next: %s", Trick_Name(p), p.trick_next, p.trick_goal, trick_steps[p.trick_next]));
};

void(entity p, entity t) Trick_Touch =
{
	local vector v;
	if (!p.trick_goal || p.trick_next < 0 || p.btl_warps != p.trick_warps) return;
	// Test approach speed on the takeoff surface, not after the booster.
	if (p.trick_goal > trick_intro && p.trick_next <= 1 && (t.trick_bits & (int)1))
	{
		v = p.velocity; v_z = 0;
		if (vlen(v) > 264) { Trick_Stop(p, "Fish: launch above 264 u/s."); return; }
	}
	p.trick_now |= t.trick_bits;
};

float(string w, string tail) Trick_Chat =
{
	local float goal;
	if (!trick_live) return FALSE;
	if (!strcmp(w, "!tricks")) { Trick_Help(self); return TRUE; }
	if (!strcmp(w, "!trick") && !strcmp(tail, "off"))
	{
		self.trick_goal = 0;
		Trick_Tell(self, "Free surf.");
		return TRUE;
	}
	if (!strcmp(w, "!r") && !strlen(tail) && self.trick_goal) goal = self.trick_goal;
	else if (!strcmp(w, "!trick") && !strlen(tail)) goal = trick_intro;
	else if ((!strcmp(w, "!fish") && !strlen(tail)) || (!strcmp(w, "!trick") && !strcmp(tail, "fish")))
	{
		if (trick_n == trick_intro) { Trick_Help(self); return TRUE; }
		goal = trick_n;
	}
	else return FALSE;
	if (time < self.trick_retry || SV_MsBusy(self)) return TRUE;
	if (!self.run_inserver || self.movetype != MOVETYPE_WALK || self.health <= 0 || self.run_pmhold || self.rec_wt_hold || self.rec_gh_on)
	{
		Trick_Tell(self, "Return to normal movement first.");
		return TRUE;
	}
	tracebox(trick_from, self.mins, self.maxs, trick_from, MOVE_NOMONSTERS, self);
	if (trace_startsolid || trace_allsolid) { Trick_Tell(self, "Start is blocked."); return TRUE; }
	self.trick_retry = time + 0.5;
	SV_MapStateReset(self, TRUE, "a trick restart");
	SV_SetPosSelf(trick_from, TRUE, trick_aim);
	self.trick_goal = goal;
	self.trick_next = 0;
	self.trick_warps = self.btl_warps;
	self.trick_prev = self.trick_now = 0;
	Trick_Tell(self, sprintf("%s practice: start on %s", Trick_Name(self), trick_steps[0]));
	return TRUE;
};
