// Player-origin I/O keeps its admission identity until the actual body write.
// Source metadata stays VM-local; only TF_BANKTAINT declares tier exclusion.
// Low reason preserves legacy practice; high reason excludes every style.
#define BANK_PRACTICE 1
#define BANK_UNRANKED 2
.int bank_attempt;
.int bank_first;        // P2291: this connection's first attempt (ClientConnect); older ones were another player's
.float bank_practice;
// P2291: this attempt's posted `inev` markers (SV_InputEvidence), reset with bank_practice and carried by the
// `inevmark` save row (SV_InevRow). bank_markn counts inherited effects that touched the body (who: 1 own earlier
// attempt, 2 another player, 4 gone/unknown; t: run ticks at the first); run_t_slticks is the start lag + 1
// (0 = not measured); run_t_ren/_resec count retries charged RETRY_EST_SEC; run_t_urmark: a resumed stretch of
// this run went unrecorded (raised by a restore; sv_resume.qc's run_ms_norec says it for the live session).
.float bank_markn, bank_markwho, bank_markt;
.float run_t_slticks, run_t_ren, run_t_resec, run_t_urmark;
.entity bank_src_player;
.int bank_src_attempt;
.float bank_src_bad;
.void() bank_callback;
.entity bank_speed_player;
.int bank_speed_attempt;
.float bank_speed_bad;
.entity bank_grav_reset_player;
.int bank_grav_reset_attempt;
.float bank_grav_reset_bad;
// P1185: the player cause that switched a world-owned activation slot off (SV_IOEnable).
.float bank_off_have;
.entity bank_off_player;
.int bank_off_attempt;
.float bank_off_bad;

int bank_serial;
entity bank_ctx_player;
int bank_ctx_attempt;
float bank_ctx_bad, bank_ctx_depth;

void(entity e) SV_TimerPractice;
float(entity e) SV_BankSourceTaint;
void(entity body, entity cause, int attempt) SV_BankMark;

// P1129: native RAM only; never add this provenance to saved entity fields.
void(entity body, entity source, int attempt, float bad) bank_gravity_source = #0;

void(entity body, entity source, int attempt, float bad) SV_BankGravityBind =
{
	if (strcmp(body.classname, "player")) return;
	if (!checkbuiltin(bank_gravity_source)) return;
	bank_gravity_source(body, source, attempt, bad);
};

void(entity body) SV_BankGravitySnapshot =
{
	if (bank_ctx_depth)
		SV_BankGravityBind(body, bank_ctx_player, bank_ctx_attempt, bank_ctx_bad);
	else
		SV_BankGravityBind(body, world, 0i, FALSE);
};

// P1125: an owed gravity reset keeps the activation that admitted its touch.
void(entity body) SV_BankGravityResetClear =
{
	body.bank_grav_reset_player = world;
	body.bank_grav_reset_attempt = 0i;
	body.bank_grav_reset_bad = FALSE;
};

void(entity e) SV_BankAdvance =
{
	// Exhaustion cannot alias an earlier admission. Negative identities taint.
	if (bank_serial == 2147483647i)
		e.bank_attempt = -1i;
	else
	{
		bank_serial = bank_serial + 1i;
		e.bank_attempt = bank_serial;
	}
};

void(entity e) SV_BankNewAttempt =
{
	SV_BankAdvance(e);
	e.bank_practice = FALSE;
	e.bank_markn = e.bank_markwho = e.bank_markt = 0;
	e.run_t_slticks = e.run_t_ren = e.run_t_resec = e.run_t_urmark = 0;
};

// P2291: an attempt of this body's own connection (a reused edict's older attempts were another player's).
float(entity body, entity cause, int attempt) SV_BankOwnCause =
{
	if (cause != body)
		return FALSE;
	if (attempt <= 0i)
		return FALSE;
	return attempt >= body.bank_first;
};

void(entity e) SV_BankWatch;

void(entity act) SV_BankBegin =
{
	bank_ctx_player = world;
	bank_ctx_attempt = 0i;
	bank_ctx_bad = FALSE;
	if (act.classname != "player")
		return;
	bank_ctx_player = act;
	bank_ctx_attempt = act.bank_attempt;
	// Zero is reserved for world origin, not an unidentified player.
	if (bank_ctx_attempt == 0i)
		bank_ctx_attempt = -1i;
	bank_ctx_bad = SV_BankSourceTaint(act);
};

void(entity pending) SV_BankSnapshot =
{
	pending.bank_src_player = bank_ctx_player;
	pending.bank_src_attempt = bank_ctx_attempt;
	pending.bank_src_bad = bank_ctx_bad;
};

// Explicit scalar assignment replaces this property's source, not body debt.
void(entity body) SV_BankSpeedSnapshot =
{
	body.bank_speed_player = world;
	body.bank_speed_attempt = 0i;
	body.bank_speed_bad = FALSE;
	if (bank_ctx_depth)
	{
		body.bank_speed_player = bank_ctx_player;
		body.bank_speed_attempt = bank_ctx_attempt;
		body.bank_speed_bad = bank_ctx_bad;
	}
};

void() SV_BankThink =
{
	local entity bp;
	local int ba;
	local float bb, bd;
	local void() fn;

	bp = bank_ctx_player;
	ba = bank_ctx_attempt;
	bb = bank_ctx_bad;
	bd = bank_ctx_depth;
	fn = self.bank_callback;
	bank_ctx_player = self.bank_src_player;
	bank_ctx_attempt = self.bank_src_attempt;
	bank_ctx_bad = self.bank_src_bad;
	bank_ctx_depth = 1;
	fn();
	bank_ctx_player = bp;
	bank_ctx_attempt = ba;
	bank_ctx_bad = bb;
	bank_ctx_depth = bd;
};

// Stored causes and active I/O share the same delivery-time policy.
void(entity body, entity cause_player, int cause_attempt, float cause_bad) SV_BankCauseAffect =
{
	local float current;

	if (body.classname != "player")
		return;
	if (cause_attempt == 0i)
		return;
	current = (cause_attempt > 0i && cause_player.classname == "player"
		&& cause_player.bank_attempt == cause_attempt);
	if (!cause_bad && current)
		return;

	// P2291 (Lex, 12 Dec 2026): the body's own attempt, live or earlier, whose cause was practice (noclip, a cheat,
	// TAS, placement...) makes it practice as before. A clean earlier attempt, another player's attempt and one
	// whose player left leave the run as it is and mark it for the post's `inev` (SV_BankMark).
	if (!cause_bad || !SV_BankOwnCause(body, cause_player, cause_attempt))
	{
		SV_BankMark(body, cause_player, cause_attempt);
		return;
	}
	if (!body.bank_practice)
		sprint(body, PRINT_HIGH, "^3practice^7 -- inherited player-origin map effect\n");
	body.bank_practice = body.bank_practice | BANK_PRACTICE;
	if (!current || (cause_bad & BANK_UNRANKED))
		body.bank_practice = body.bank_practice | BANK_UNRANKED;
	SV_TimerPractice(body);
};

void(entity body) SV_BankAffect =
{
	if (bank_ctx_depth)
		SV_BankCauseAffect(body, bank_ctx_player, bank_ctx_attempt, bank_ctx_bad);
};

// Native invokes this after demonstrated use of the actual selected cache.
void(entity body, entity source, int attempt, float bad) SV_BankGravityUse =
{
	SV_BankCauseAffect(body, source, attempt, bad);
};
