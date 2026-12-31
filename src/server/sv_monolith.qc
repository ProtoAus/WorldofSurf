/*
  P732: explicit KSF compatibility for the known Momentum Monolith B4 port.
  Its final1662/398.301 vector applied inside the ramp loses horizontal speed.
  Preserve the reference entry/reapplication/exit phases instead. Not a generic
  StrictMode/VScript implementation. Provenance: tools/p732monolith.md.
*/
// Existing native mover counter, declared here so the profile and timer share it.
.float run_movetick;
.entity run_mono_pad;
.float run_mono_phase;
.float run_mono_deadline;
.float run_mono_tick;
.float run_mono_cmdtick;
.float run_mono_jumpbefore;
.vector run_mono_preorg;
// One retained pad-activation cause, not a complete body/phase contributor bank.
.entity bank_mono_player;
.int bank_mono_attempt;
.float bank_mono_bad;

void(entity e) SV_MonolithB4Frame;
void(entity e, float moving) SV_MonolithB4Walk;

void(entity e) SV_MonolithB4Reset =
{
	e.run_mono_pad = world;
	e.run_mono_phase = e.run_mono_deadline = 0;
	e.bank_mono_player = world;
	e.bank_mono_attempt = 0i;
	e.bank_mono_bad = FALSE;
	e.run_mono_tick = -1;
	e.run_mono_cmdtick = e.run_movetick;
	e.run_mono_jumpbefore = e.run_jumpcmd;
};

// Drop only this zero-tick command's new latch; never raise a consumed latch.
void(entity e) SV_MonolithB4InputEnd =
{
	if (!e.run_mono_phase) return;
	if (e.run_movetick != e.run_mono_cmdtick) return;
	SV_MonolithB4Walk(e, FALSE);    // no friction was taken on a zero-tick command
	if (!e.run_mono_jumpbefore) e.run_jumpcmd = FALSE;
};

float(entity pad) SV_MonolithB4Pad =
{
	if (strcmp(mapname, "surf_monolith")) return FALSE;
	if (strcmp(pad.classname, "trigger_setspeed")) return FALSE;
	if (strcmp(pad.model, "*108")) return FALSE;
	if (!pad.StrictMode) return FALSE;
	if (pad.HorizontalSpeedMode != SSH_SETDIR || pad.VerticalSpeedMode != SSV_SET) return FALSE;
	if (pad.HorizontalSpeed != 1662 || fabs(pad.VerticalSpeed - 398.301) > 0.01) return FALSE;
	if (pad.HorizontalSpeedAngle != '0 180 0') return FALSE;
	if (SV_Key2(pad.EveryTick, pad.everytick) || SV_Key2(pad.OnThink, pad.onthink)) return FALSE;
	return TRUE;
};

void(entity e, vector vel) SV_MonolithB4Write =
{
	if (vel != e.velocity)
		SV_BankCauseAffect(e, e.bank_mono_player, e.bank_mono_attempt, e.bank_mono_bad);
	e.velocity = vel;
	SV_RecWarp(e, "speed");
};

// P2454: reproduce the two KSF displacements, not just the exit speed.
// On this 6:23 incline RNGFix keeps the first projected move instead of the
// full stair step, and grounds the second zero-Z write instead of air-clipping
// it. Invert those two losses *only* for the pending walk on this ramp.
void(entity e, float moving) SV_MonolithB4Walk =
{
	local vector raw, walk;
	local float k;

	if (e.run_movetick != e.run_mono_tick) return;
	if (e.run_mono_phase != 1 && e.run_mono_phase != 2) return;
	if (FS_MoverNew(cvar("pm_sourceversion"))) return;  // P3042: the new movement loses neither, and rises 140 by itself
	k = 6.0 / 23.0;
	if (e.run_mono_phase == 1)
	{
		raw = '-1662 0 0';
		walk = raw * (1 + k*k);           // undo X projection after friction
	}
	else
	{
		raw = '-1784 0 0';
		walk = raw;
		walk_x = (raw_x + 6*k) / 0.94;   // air's half gravity, not ground friction
	}
	// Undo an unconsumed walk before re-evaluating input. A jump skips
	// friction. Never replace an intervening velocity, or manufacture Z.
	if (!moving)
	{
		if (e.velocity == walk) SV_MonolithB4Write(e, raw);
		return;
	}
	if (e.velocity != raw || e.button2 || e.run_jumpcmd) return;
	if (e.run_movetickrate != PM_TICK || (e.gravity != 0 && e.gravity != 1)) return;
	if (cvar("pm_physicsmode") != 1 || cvar("pm_sourceversion") < 14 || cvar("pm_fixslopes") != 2) return;
	if (cvar("sv_friction") != 4 || cvar("sv_gravity") != 800) return;
	if (fabs(e.origin_z - 15936 + (e.origin_x + 10992) * k) > 0.125) return;
	SV_MonolithB4Write(e, walk);
};

void(entity e) SV_MonolithB4Command =
{
	SV_MonolithB4InputEnd(e);
	e.run_mono_preorg = e.origin;
	e.run_mono_cmdtick = e.run_movetick;
	e.run_mono_jumpbefore = e.run_jumpcmd;
	if (!e.run_mono_phase) return;
	if (!e.run_mono_pad || e.movetype != MOVETYPE_WALK || time > e.run_mono_deadline)
	{
		SV_MonolithB4Reset(e);
		return;
	}
	if (!SV_MonolithB4Pad(e.run_mono_pad))
	{
		SV_MonolithB4Reset(e);
		return;
	}
	// Finalize the previous move before another command in this packet.
	SV_MonolithB4Frame(e);
	SV_MonolithB4Walk(e, TRUE);
	// Only the move immediately after reapplication can manufacture this lift.
	if (e.run_mono_phase == 2)
	{
		if (e.run_movetick == e.run_mono_tick)
		{
			e.run_pushed = TRUE;
			e.run_pushlift = TRUE;
		}
		else
			e.run_mono_phase = 3;
	}
};

float(entity pad, entity e, entity bp, int ba, float bb) SV_MonolithB4Touch =
{
	local vector vel;
	if (!SV_MonolithB4Pad(pad)) return FALSE;
	if (e.run_movetickrate <= 0) return FALSE;
	if (e.run_mono_pad != pad || !e.run_mono_phase)
	{
		if (e.movetype != MOVETYPE_WALK) return FALSE;
		if (!(e.flags & FL_ONGROUND) || e.button2 || e.run_jumpcmd) return FALSE;
		if (e.velocity_x >= 0) return FALSE;
		// Cross the opposed face; never initialise from a side/warp arrival.
		if (e.run_mono_preorg_x + e.mins_x < pad.absmax_x - 1) return FALSE;
		e.run_mono_pad = pad;
		e.run_mono_phase = 1;
		e.run_mono_deadline = time + 0.5;
		e.run_mono_tick = e.run_movetick;
		e.bank_mono_player = bp;
		e.bank_mono_attempt = ba;
		e.bank_mono_bad = bb;
		vel = '-1662 0 0';
	}
	else
	{
		SV_SsStamp(e, pad);              // P1744: per player
		SV_MonolithB4InputEnd(e);
		if (e.run_movetick == e.run_mono_cmdtick) return TRUE;
		// Do not erase a real rise before JumpWatch's velocity-edge gate.
		// Consume this contact: legacy fallback must not replace it either.
		if (e.run_jumpcmd || e.button2)
		{
			SV_MonolithB4Reset(e);
			return TRUE;
		}
		if (e.run_mono_tick == e.run_movetick) return TRUE;
		if (e.run_mono_phase != 1) return TRUE;
		e.run_mono_phase = 2;
		e.run_mono_tick = e.run_movetick;
		// CSS entry1760 + (reference endpoint1662 - CSS endpoint1638).
		vel = '-1784 0 0';
	}
	SV_SsStamp(e, pad);              // P1744: per player
	// A bounded following slope move supplies Z. Real jumpcmd still wins;
	// never clear any earlier hopped/dirty taint to make this profile eligible.
	e.run_pushed = TRUE;
	e.run_pushlift = TRUE;
	SV_MonolithB4Write(e, vel);
	return TRUE;
};

void(entity e) SV_MonolithB4Frame =
{
	local entity pad;
	local vector vel;
	if (!e.run_mono_phase) return;
	SV_MonolithB4InputEnd(e);
	pad = e.run_mono_pad;
	if (!pad) { SV_MonolithB4Reset(e); return; }
	if (!SV_MonolithB4Pad(pad) || e.movetype != MOVETYPE_WALK || time > e.run_mono_deadline)
	{
		SV_MonolithB4Reset(e);
		return;
	}
	if (e.origin_y + e.maxs_y < pad.absmin_y || e.origin_y + e.mins_y > pad.absmax_y ||
	    e.origin_z + e.maxs_z < pad.absmin_z || e.origin_z + e.mins_z > pad.absmax_z ||
	    e.origin_x + e.mins_x > pad.absmax_x)
	{
		SV_MonolithB4Reset(e);
		return;
	}
	if (e.origin_x + e.maxs_x < pad.absmin_x)
	{
		vel = e.velocity;
		vel_x = -1662;
		vel_y = 0;
		SV_MonolithB4Write(e, vel);
		SV_MonolithB4Reset(e);
	}
};
