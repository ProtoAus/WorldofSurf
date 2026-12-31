/*
  Return from slow practice is a NEW attempt, never forgiveness of an old run (and P2475's clean save load below is
  not one either: it lowers the ancestry but admits no attempt).
  Normal speed + a supported armed opening box requests a per-seat input fence.
  CSQC consumes its pending command as neutral and keeps sending neutral commands
  until completion. A reliable event identifies that first generated sequence;
  the event itself does NOT clear taint. Old QW recovered/repeated commands run
  before a decoded neutral boundary, at which only this client's complete native
  Source carry is reset. Explicit respawn then discards the old body/attempt and
  restores only validated position/view through the ordinary zone placement.

  One derived request/completion stat, no capture grammar or result override.
  Missing/old/timestamp/thread-bypassing clients cannot complete the fence.
*/
float(entity player) sourcepractice_reset = #0;
.float run_ts_return;              // positive pending identity, negative completed
.float run_ts_return_uid;
.int run_ts_return_attempt;      // same-zone resets replace the admission too
.float run_ts_return_zone;
.float run_ts_return_after;
.float run_ts_return_frame;
.float run_ts_return_seed;          // exact prepared neutral command; stat203
.float run_ts_return_ready;         // native-client epoch reset acknowledged
.float run_ts_return_until;
.float run_ts_return_block;
float run_ts_return_serial;        // exact, never reused in this VM lifetime

void(entity e, float blocked) SV_TimeScaleReturnCancel =
{
	// A pre-fence load already on the wire may park after the client cancelled
	// its release queue. Refusing return must not strand that authoritative hold.
	// This releases assistance only; ancestry remains practice.
	if (e.run_ts_return > 0 && e.rec_sl_hold) SV_SaveLocCancel(e);
	e.run_ts_return = e.run_ts_return_frame = e.run_ts_return_until = 0;
	e.run_ts_return_seed = e.run_ts_return_ready = 0;
	e.run_ts_return_block = blocked;
};

// P2475 (Lex): loading a save-lock made outside TAS ends TAS and slow-practice ancestry without the start box, once
// `tas off` has stopped the controls (a load never turns them off: slow practice and TAS from a save load constantly).
// SV_SaveApplyStateRows asks for an ordinary load of a clean row with a native snapshot (it replaces the carry this
// fence's sourcepractice_reset would); that load grants no start-box arm (sl_untassed), so a clean attempt is a later
// !r or walk-in. Refused with no side effect while any TAS work runs. The rewind ring goes: rewinding into the old
// attempt would bring back a TAS-made state under no label.
float(entity e) SV_TASLoadUntas =
{
	local float slot;
	slot = num_for_edict(e) - 1;
	if (!(slot >= 0 && slot < FS_MAXPLAYERS)) return FALSE;
	if (e.run_tas_mode || e.run_timescale != 1 || e.taslg_on || e.topt_on || e.tsol_on || e.as_on || e.tasp_load ||
		e.run_tas_replaystate == TAS_TAPE_ACTIVE || e.run_tas_replaystate == TAS_TAPE_STAGING)
		return FALSE;
	e.run_ts_used = FALSE;
	sv_ts_taint_uid[slot] = 0;
	e.run_tas_used = FALSE;
	sv_tas_taint_uid[slot] = 0;
	SV_RewindReset(e);
	return TRUE;
};

// Fresh geometry, independent of flags cleared by explicit respawn. On success
// trace_ent is the actual supporting ground for this exact standing body.
float(entity e) SV_TimeScaleReturnSupport =
{
	tracebox(e.origin, PM_HULL_MINS, PM_HULL_MAXS, e.origin, FALSE, e);
	if (trace_startsolid || trace_allsolid) return FALSE;
	tracebox(e.origin + '0 0 1', PM_HULL_MINS, PM_HULL_MAXS,
		e.origin - '0 0 2', FALSE, e);
	return !trace_startsolid && !trace_allsolid && trace_fraction < 1 && trace_plane_normal_z >= 0.7;
};

// This is pose selection, NOT proof that an already armed attempt is clean.
float(entity e) SV_TimeScaleReturnZone =
{
	local float z;
	if (e.bank_attempt <= 0i) return -1; // exhausted/unknown admissions cannot alias
	// P2288 (Lex): TAS ancestry returns here too, once `tas off` has stopped every TAS control.
	if (!e.run_ts_used && !e.run_tas_used) return -1;
	if (e.run_timescale != 1 || !e.run_inserver || !(e.health > 0))
		return -1;
	if (e.run_tas_mode || e.run_tas_paused || e.run_tas_pending || e.taslg_on || e.topt_on ||
		e.tsol_on || e.as_on || e.tasp_load || e.run_tas_replaystate == TAS_TAPE_ACTIVE ||
		e.run_tas_replaystate == TAS_TAPE_STAGING ||
		e.rec_wt_hold || e.rec_sl_hold || e.run_pmhold || e.run_t_viewowner ||
		e.run_ms_phase || SV_MsBusy(e) || SV_CheatsOn())
		return -1;
	z = SV_TimerMarkZone(e);
	if (z < 0) return -1;
	// P2288 review: a perch TAS reached is no walk-in's start -- SV_TimerRearmRest's ledge test.
	if (e.run_tas_used)
	if (SV_TimerAboveRestart(e, z, e.origin_z - SV_FeetToOrigin(e) * '0 0 1'))
		return -1;
	if (!(e.flags & FL_ONGROUND) || (e.pmove_flags & PMF_DUCKED)) return -1;
	if (!SV_TimeScaleReturnSupport(e)) return -1;
	return z;
};

// Seat routing comes from the native QC-request reader, not a client entity id.
void(float request, float frame) CSEv_tsreturn_ff =
{
	if (!(request > 0 && request <= 16000000 && floor(request) == request)) return;
	if (!(frame > self.run_ts_return_after && frame <= 16000000 && floor(frame) == frame)) return;
	if (self.run_ts_return != request || self.run_ts_return_until < time) return;
	if (self.run_ts_return_uid != stof(infokey(self, "*userid"))) return;
	if (self.run_ts_return_attempt != self.bank_attempt) return;
	if (self.run_ts_return_seed) return;
	if (!self.run_ts_return_frame) self.run_ts_return_frame = frame;
};

// An ACK of the actual prepared command, not merely receipt of a request.
// A modified client can lie about its own prediction; this cannot bypass the
// server's independent neutral/native-reset/new-attempt eligibility boundary.
void(float request, float seed, float frame) CSEv_tsreturnready_fff =
{
	if (!(request > 0 && request <= 16000000 && floor(request) == request)) return;
	if (!(seed > 0 && seed <= 16000000 && floor(seed) == seed)) return;
	if (!(frame > seed && frame <= 16000000 && floor(frame) == frame)) return;
	if (self.run_ts_return != request || self.run_ts_return_seed != seed || self.run_ts_return_until < time) return;
	if (self.run_ts_return_uid != stof(infokey(self, "*userid"))) return;
	if (self.run_ts_return_attempt != self.bank_attempt) return;
	if (!self.run_ts_return_ready) self.run_ts_return_ready = frame;
};

// Both phases close their still-practice evidence BEFORE native carry changes.
// Preparation does NOT clear the latch; only a later client-ready boundary can.
float(float z, vector at, vector aim, float wantstage1, float clean) SV_TimeScaleReturnPlace =
{
	local float slot, placed, tsused, tasused;
	placed = self.run_t_placed;     // P1643: read before the respawn below ends it
	tsused = self.run_ts_used;      // P2288: a failure gives back only the ancestry it had
	tasused = self.run_tas_used;
	SV_TimerVoid(self, "normal-speed clean restart");
	if (!sourcepractice_reset(self))
	{
		SV_TimeScaleReturnCancel(self, TRUE);
		return FALSE;
	}
	SV_PlayerRespawn();
	slot = num_for_edict(self) - 1;
	if (!(slot >= 0 && slot < FS_MAXPLAYERS))
	{
		SV_TimeScaleReturnCancel(self, TRUE);
		return FALSE;
	}
	if (clean)
	{
		self.run_ts_used = FALSE;
		sv_ts_taint_uid[slot] = 0;
		self.run_tas_used = FALSE;      // P2288
		sv_tas_taint_uid[slot] = 0;
	}
	self.run_t_wantstage1 = wantstage1;
	wop_inop = TRUE;                                  // P2974: the client knows of this one
	SV_ZoneMoveAt(z, at, aim_y, aim_x, TRUE, TRUE);   // P1643: where it stands, so the latch does not end here
	wop_inop = FALSE;
	if (placed)
		SV_TimerPlaceTaint(self, "");
	if (self.bank_attempt <= 0i || self.origin != at || SV_TimerMarkZone(self) != z || !SV_TimeScaleReturnSupport(self))
	{
		if (tsused)
		{
			self.run_ts_used = TRUE;
			SV_TimeScaleRemember(self);
		}
		if (tasused)
			SV_TASMark(self);
		SV_TimerCheat(self);
		SV_TimeScaleReturnCancel(self, TRUE);
		return FALSE;
	}
	// Respawn removed FL_ONGROUND. A zero-duration Source command cannot run
	// CategorizePosition; restore ONLY the freshly proved exact support instead.
	self.flags = self.flags | FL_ONGROUND;
	self.groundentity = trace_ent;
	// P2288 review: a rewind into the old attempt overlays SV_TASFlags, now 0 -- it would lose its label.
	if (clean)
	{
		SV_RecFailDrop(self);
		SV_RewindReset(self);
	}
	return TRUE;
};

// PlayerPreThink, after command-aligned reset ops and before any moved input.
void() SV_TimeScaleReturnCommand =
{
	local float z, frame, uid, request, wantstage1, clean, wastas;
	local vector at, aim;
	z = SV_TimeScaleReturnZone(self);
	if (z < 0)
	{
		if (self.run_ts_return > 0) SV_TimeScaleReturnCancel(self, FALSE);
		self.run_ts_return_block = FALSE;
		return;
	}
	if (!checkbuiltin(sourcepractice_reset))
	{
		if (self.run_ts_return > 0) SV_TimeScaleReturnCancel(self, TRUE);
		return; // old native: keep practice, never strand a revived request
	}
	if (self.run_ts_return > 0 && self.run_ts_return_until < time)
	{
		SV_TimeScaleReturnCancel(self, TRUE);
		sprint(self, PRINT_HIGH, "host_timescale: clean return not confirmed; still practice. Set 1 again to retry.\n");
		return;
	}
	uid = stof(infokey(self, "*userid"));
	if (!(uid > 0)) return;
	if (input_cmd_kind != 1 || input_cmd_offset_msec != 0) return;
	frame = input_cmd_sequence_hi * 65536 + input_cmd_sequence_lo;
	if (!(frame > 0 && frame <= 16000000 && floor(frame) == frame)) return;
	if (self.run_ts_return > 0)
	{
		if (self.run_ts_return_zone != z || self.run_ts_return_uid != uid ||
			self.run_ts_return_attempt != self.bank_attempt)
		{
			SV_TimeScaleReturnCancel(self, FALSE);
			return;
		}
	}
	else
	{
		if (self.run_ts_return_block || run_ts_return_serial >= 16000000) return;
		run_ts_return_serial = run_ts_return_serial + 1;
		self.run_ts_return = run_ts_return_serial;
		self.run_ts_return_uid = uid;
		self.run_ts_return_attempt = self.bank_attempt;
		self.run_ts_return_zone = z;
		self.run_ts_return_after = frame;
		self.run_ts_return_frame = self.run_ts_return_seed = self.run_ts_return_ready = 0;
		self.run_ts_return_until = time + 5;
		return;
	}
	clean = self.run_ts_return_seed > 0;
	if (clean)
	{
		if (!self.run_ts_return_ready || frame < self.run_ts_return_ready) return;
	}
	else if (!self.run_ts_return_frame || frame < self.run_ts_return_frame) return;
	if (input_cmd_msec != 0 || input_cmd_piece_msec != 0 || input_buttons != 0 ||
		input_impulse != 0 || input_movevalues != '0 0 0') return;
	if (SV_TimeScaleReturnZone(self) != z) return;
	at = self.origin;
	aim = self.v_angle;
	wantstage1 = self.run_t_wantstage1;
	request = self.run_ts_return;
	wastas = self.run_tas_used;
	if (!SV_TimeScaleReturnPlace(z, at, aim, wantstage1, clean)) return;
	if (!clean)
	{
		// Native client must reseed AFTER this acknowledged authoritative command,
		// while every later pending command is still neutral. No ACK => practice.
		self.run_ts_return_seed = frame;
		self.run_ts_return_ready = 0;
		self.run_ts_return_attempt = self.bank_attempt;
		self.run_ts_return_until = time + 5;
		return;
	}
	self.run_ts_return = -request;
	self.run_ts_return_frame = self.run_ts_return_until = 0;
	self.run_ts_return_block = FALSE;
	if (run_t_startrest && self.run_t_placed)       // P1643: SV_TimeScaleReturnPlace kept the latch
		sprint(self, PRINT_HIGH, "host_timescale: normal speed -- not a clean start (a noclip, a teleport or a loaded "
		       "spot since the last restart): ^2!r^7\n");
	else if (wastas)
		sprint(self, PRINT_HIGH, "tas: off and back in the start -- ^2clean new attempt armed here^7\n");
	else
		sprint(self, PRINT_HIGH, "host_timescale: normal speed, clean new attempt armed here\n");
};
