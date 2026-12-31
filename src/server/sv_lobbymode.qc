// The HUD badge is only an affordance. Each switch gets a fresh inventory
// reply for this connection's verified account, including removals and bans.
// Lex, 5 Dec 2026: every Developer may switch; the mode lasts one map (the engine
// reverts it when another map loads) and reloads only after a chat warning.
float(string mode) lobbymode_switch = #0:lobbymode_switch;
.float lobby_gm_req, lobby_gm_pick, lobby_gm_deadline, lobby_gm_next;
float lobby_gm_queued_until;    // a switch is warned or reloading
float lobby_gm_at;              // when the warned switch reloads; 0 = none
float lobby_gm_waitsaid;        // the finish-wait notice has been sent for this switch
string lobby_gm_sel;
#define LOBBY_GM_WARN 10        // seconds of warning before the reload
#define LOBBY_GM_SPACING 120    // process seconds between switches (lobby_gm_after survives the reload)
#define LOBBY_GM_FINISHWAIT 20  // at most this long past the warning for a pending finish post or receipt
#define LOBBY_GM_BUSYREQ 90     // rotation time a request needs left: warning + finish wait + margin (round-3 review)

void(entity e) LobbyMode_Reset =
{
	e.lobby_gm_req = e.lobby_gm_pick = e.lobby_gm_deadline = e.lobby_gm_next = 0;
};

float() LobbyMode_Supported =
{
	return Lobby_Active() && Account_On() && checkbuiltin(lobbymode_switch);
};

// The Developer override, as the picker shows it (fs_lobbyover). Default means
// follow the map, which on a GoldSrc map is still its automatic profile.
float(float pick) LobbyMode_Already =
{	// the mode this map loaded with, not a cvar a failed reload may have left set (round-2 review)
	if (pick == 1)
		return !strlen(serverkey("fs_lobbyover"));
	return !strcmp(serverkey("fs_lobbyover"), GameMode_Sel(pick));
};

// One switch away from Default per map; switching back is always allowed. lobby_gm_awaymap survives the reload and
// LobbyMode_MapStart clears it on another map. Stops one Developer reloading a lobby every spacing period (round-3 review).
float(string sel) LobbyMode_AwayUsed =
{
	return strcmp(sel, "default") && !strcasecmp(cvar_string("lobby_gm_awaymap"), mapname);   // case as the engine pin
};

// A reload wipes the rotation's vote state, so refuse once an extension or the end-of-map vote has run (rounds 2-4).
// Pending !rtv votes and nominations are not a refusal (one player could block the map); the warning says they start over.
// `margin`: the rotation time left that the caller still needs.
string(float margin) LobbyMode_MapBusy =
{
	if (lobby_vt_kind || lobby_vt_force || strlen(lobby_vt_next))
		return "a map vote is in progress";
	if (lobby_cyc_hold0 || (lobby_cyc_next && lobby_cyc_next - time < margin))
		return "the map is about to change";
	if (vote_extn || lobby_vt_ext || lobby_vt_emap)
		return "this map was extended or has had its end-of-map vote";
	return "";
};

float() LobbyMode_VotesPending =
{
	local entity p;
	for (p = SV_PlNext(world); p; p = SV_PlNext(p))
		if (p.vote_rtv || p.vote_nom != "")
			return TRUE;
	return FALSE;
};

// Pending finish work a reload would lose: the held close, the client receipt, the board replies (round-2 review).
float() LobbyMode_FinishPending =
{
	local entity p;
	for (p = find(world, classname, "player"); p; p = find(p, classname, "player"))
		if (clienttype(p) != CLIENTTYPE_DISCONNECTED)     // a left player's edict keeps its ids until the slot is reused
		if (p.rec_hm_closing || p.lobby_rq_id || p.lobby_sq_id || p.lobby_sq_old
		    || (strlen(p.rec_end_rid) && time < p.rec_end_at + 15))   // a receipt answers in a second or two; a stuck hold is not pending
			return TRUE;
	return FALSE;
};

// gettime(1) is process seconds and wraps; a value further ahead than the spacing is stale.
float() LobbyMode_SpacingLeft =
{
	local float left;
	left = cvar("lobby_gm_after") - gettime(1);
	if (left <= 0 || left > LOBBY_GM_SPACING)
		return 0;
	return left;
};

void(entity e, float argc) LobbyMode_Command =
{
	local float i;
	local string form;

	if (!LobbyMode_Supported()) return;
	i = 0;
	if (argc == 2)
		for (i = 1; i <= GM_N; i = i + 1)
			if (!strcmp(argv(1), GameMode_Sel(i))) break;
	if (i < 1 || i > GM_N)
	{
		sprint(e, PRINT_HIGH, "Movement mode: choose a mode in hud_gamemode.\n");
		return;
	}
	if (!e.acct_here || e.acct_state != ACCT_LINKED || strlen(e.social_token) != 64)
	{
		sprint(e, PRINT_HIGH, "Movement mode: link your Developer account first.\n");
		return;
	}
	if (Tour_Owns())
	{
		sprint(e, PRINT_HIGH, "Movement mode is locked during a tournament.\n");
		return;
	}
	if (LobbyMode_Already(i) && !lobby_gm_at)
	{
		sprint(e, PRINT_HIGH, sprintf("Movement mode: already %s.\n", GameMode_Name(i)));
		return;
	}
	if (lobby_gm_at || time < lobby_gm_queued_until)
	{
		sprint(e, PRINT_HIGH, "Movement mode: a switch is already on its way.\n");
		return;
	}
	if (LobbyMode_SpacingLeft())
	{
		sprint(e, PRINT_HIGH, strcat("Movement mode: wait ", ftos(ceil(LobbyMode_SpacingLeft())), " s before the next switch.\n"));
		return;
	}
	if (strlen(LobbyMode_MapBusy(LOBBY_GM_BUSYREQ)))
	{
		sprint(e, PRINT_HIGH, strcat("Movement mode: not now, ", LobbyMode_MapBusy(LOBBY_GM_BUSYREQ), ".\n"));
		return;
	}
	if (LobbyMode_AwayUsed(GameMode_Sel(i)))
	{
		sprint(e, PRINT_HIGH, "Movement mode: this map has had its mode; the next map can have another.\n");
		return;
	}
	if (time < e.lobby_gm_next || (e.lobby_gm_req && time < e.lobby_gm_deadline))
	{
		sprint(e, PRINT_HIGH, "Movement mode: still checking your last request.\n");
		return;
	}
	e.lobby_gm_next = time + 2;
	e.lobby_gm_deadline = time + 10;
	e.lobby_gm_pick = i;
	e.lobby_gm_req = Account_NextId();
	form = strcat(Social_Form(), "&token=", e.social_token, "&op=get&inventory_version=2");
	if (!uri_post(strcat(cvar_string("lobby_master"), "/api/social/inventory"), e.lobby_gm_req,
	              "application/x-www-form-urlencoded", form))
	{
		e.lobby_gm_req = 0;
		sprint(e, PRINT_HIGH, "Movement mode: couldn't verify your Developer tag. Try again.\n");
	}
};

float(float reqid, float code, string body) LobbyMode_Reply =
{
	local entity e;
	local float root, ok, roles, pick;
	local string sel;

	e = findfloat(world, lobby_gm_req, reqid);
	if (!e) return FALSE;
	e.lobby_gm_req = 0;
	if (!e.acct_here || e.acct_state != ACCT_LINKED || strlen(e.social_token) != 64)
		return TRUE;
	if (time >= e.lobby_gm_deadline)
	{
		sprint(e, PRINT_HIGH, "Movement mode: the Developer check took too long. Try again.\n");
		return TRUE;
	}
	root = json_parse(body);
	ok = (!code && json_get_float(json_find_object_child(root, "ok")) == 1 &&
	              json_get_float(json_find_object_child(root, "inventory")) == 1);
	roles = json_get_float(json_find_object_child(root, "roles"));
	if (root) json_free(root);
	if (!ok)
	{
		sprint(e, PRINT_HIGH, "Movement mode: couldn't verify your Developer tag. Try again.\n");
		return TRUE;
	}
	if (roles < 1 || roles > 7 || roles != floor(roles) || !(roles & 1) || !(roles & FS_ROLE_DEVELOPER))
	{
		sprint(e, PRINT_HIGH, "Movement mode: the Developer tag is required.\n");
		return TRUE;
	}
	if (Tour_Owns())
	{
		sprint(e, PRINT_HIGH, "Movement mode is locked during a tournament.\n");
		return TRUE;
	}
	if (!LobbyMode_Supported()) return TRUE;
	if (lobby_gm_at || time < lobby_gm_queued_until)
	{
		sprint(e, PRINT_HIGH, "Movement mode: a switch is already on its way.\n");
		return TRUE;
	}
	if (rec_retry_sent)
	{	// a retry's own map_restart is queued; two back-to-back reloads lose the run (review)
		sprint(e, PRINT_HIGH, "Movement mode: a retry is restarting the map. Try again in a moment.\n");
		return TRUE;
	}
	if (strlen(LobbyMode_MapBusy(LOBBY_GM_BUSYREQ)))
	{
		sprint(e, PRINT_HIGH, strcat("Movement mode: not now, ", LobbyMode_MapBusy(LOBBY_GM_BUSYREQ), ".\n"));
		return TRUE;
	}

	pick = e.lobby_gm_pick;
	sel = GameMode_Sel(pick);
	if (LobbyMode_AwayUsed(sel))
	{
		sprint(e, PRINT_HIGH, "Movement mode: this map has had its mode; the next map can have another.\n");
		return TRUE;
	}
	if (LobbyMode_Already(pick))
	{
		sprint(e, PRINT_HIGH, sprintf("Movement mode: already %s.\n", GameMode_Name(pick)));
		return TRUE;
	}
	lobby_gm_sel = sel;            // GameMode_Sel constants
	lobby_gm_at = time + LOBBY_GM_WARN;
	lobby_gm_queued_until = lobby_gm_at + LOBBY_GM_FINISHWAIT + 5;
	lobby_gm_waitsaid = FALSE;
	cvar_set("lobby_gm_after", sprintf("%.3f", gettime(1) + LOBBY_GM_SPACING));
	cvar_set("lobby_gm_pending", "1");
	print(sprintf("lobby mode: %s (account %s) chose %s on %s; reloading in %d s\n",
	              e.netname, e.acct_who, sel, mapname, LOBBY_GM_WARN));
	bprint(PRINT_CHAT, sprintf("^3lobby:^7 %s is switching this map to %s in %d seconds. Clean full runs in progress are paused and resume only in the mode they began in; stage and practice runs end. The mode lasts until the map changes.%s\n",
	                           Lobby_ChatName(e), GameMode_Name(pick), LOBBY_GM_WARN, LobbyMode_VotesPending() ? " Pending !rtv votes and nominations start over." : ""));
	return TRUE;
};

// A cancelled switch gives the spacing back: the Developer did not get a reload.
void(string why) LobbyMode_Cancel =
{
	lobby_gm_at = lobby_gm_queued_until = 0;
	cvar_set("lobby_gm_pending", "");
	cvar_set("lobby_gm_after", "0");
	bprint(PRINT_CHAT, strcat("^3lobby:^7 The movement mode switch was cancelled: ", why, ".\n"));
};

// From StartFrame: the warned switch. A tournament that started meanwhile, a retry restarting the map, a vote or a
// finish still saving at the cap cancels it rather than racing it.
void() LobbyMode_Tick =
{
	local float away;
	if (!lobby_gm_at || time < lobby_gm_at) return;
	if (LobbyMode_FinishPending())
	{
		if (time >= lobby_gm_at + LOBBY_GM_FINISHWAIT)
		{
			LobbyMode_Cancel("a finished run is still saving");
			return;
		}
		if (!lobby_gm_waitsaid)
			bprint(PRINT_CHAT, "^3lobby:^7 The movement mode switch waits a few seconds for a finished run to save.\n");
		lobby_gm_waitsaid = TRUE;
		return;
	}
	if (Tour_Owns()) { LobbyMode_Cancel("a tournament started"); return; }
	if (rec_retry_sent) { LobbyMode_Cancel("a retry is restarting the map"); return; }
	if (!LobbyMode_Supported()) { LobbyMode_Cancel("lobby modes are off"); return; }
	if (strlen(LobbyMode_MapBusy(30))) { LobbyMode_Cancel(LobbyMode_MapBusy(30)); return; }
	if (LobbyMode_AwayUsed(lobby_gm_sel)) { LobbyMode_Cancel("this map has had its mode"); return; }
	lobby_gm_at = 0;
	away = strcmp(lobby_gm_sel, "default") != 0;
	// The reload restarts the rotation clock; carry what this map had left (sv_lobby.qc Lobby_Cycle reads it).
	cvar_set("lobby_gm_cycleleft", (lobby_cyc_next > time) ? ftos(lobby_cyc_next - time) : "0");
	cvar_set("lobby_gm_cyclemap", mapname);
	cvar_set("lobby_gm_pending", "");
	if (away)
		cvar_set("lobby_gm_awaymap", mapname);
	if (LobbyMode_VotesPending())      // cast during the warning
		bprint(PRINT_CHAT, "^3lobby:^7 Pending !rtv votes and nominations start over after the reload.\n");
	if (!lobbymode_switch(lobby_gm_sel))
	{
		lobby_gm_queued_until = 0;
		cvar_set("lobby_gm_cycleleft", "0");
		cvar_set("lobby_gm_cyclemap", "");
		if (away)
			cvar_set("lobby_gm_awaymap", "");
		cvar_set("lobby_gm_after", "0");
		bprint(PRINT_CHAT, "^3lobby:^7 The movement mode switch failed; this map keeps its mode.\n");
	}
};

// From worldspawn: the one-switch-per-map record ends with its map; a warned switch that another reload (a retry,
// an operator) beat gives its spacing back.
void() LobbyMode_MapStart =
{
	if (strlen(cvar_string("lobby_gm_awaymap")) && strcasecmp(cvar_string("lobby_gm_awaymap"), mapname))
		cvar_set("lobby_gm_awaymap", "");
	if (cvar("lobby_gm_pending"))
	{
		cvar_set("lobby_gm_pending", "");
		cvar_set("lobby_gm_after", "0");
		print("lobby mode: a map reload came before the warned switch; it was cancelled\n");
	}
};
