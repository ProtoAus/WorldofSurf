#!/usr/bin/env python3
"""Load actual tournament QC in an owned, renderer-free FTE server fixture.

This tests native VM guards and wire construction, NOT Steam verification,
real-player finish eligibility, renderer readiness or three-client acceptance.
No real maps, player data, credentials, home directory or service is used.
"""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]

HELPER = r'''
float tq_test_done, tq_test_fail;
void(float condition, string label) TQ_Test =
{
    if (condition) print(strcat("TQ_TEST_PASS ", label, "\n"));
    else { print(strcat("TQ_TEST_FAIL ", label, "\n")); tq_test_fail = tq_test_fail + 1; }
};
// Buzzer overtime waits only for a run whose finish can change who goes out (Lex 7 Dec).
void(float n, float b0, float b1, float b2, float r0, float e0, float r1, float e1) TQ_OtSet =
{
    local float i;
    tq_otn = n; tq_otbest[0] = b0; tq_otbest[1] = b1; tq_otbest[2] = b2;
    tq_otrun[0] = r0; tq_otel[0] = e0; tq_otrun[1] = r1; tq_otel[1] = e1; tq_otrun[2] = 0; tq_otel[2] = 0;
    for (i = 0; i < n; i += 1)
    {
        tq_otfmin[i] = (tq_otbest[i] > 0) ? tq_otbest[i] : 999999999;
        if (tq_otrun[i] && (tq_otbest[i] <= 0 || tq_otel[i] < tq_otbest[i]))
            tq_otfmin[i] = (tq_otbest[i] > 0) ? min(tq_otbest[i], tq_otel[i]) : tq_otel[i];
    }
};
void() TQ_OvertimeCases =
{
    TQ_OtSet(3, 1000, 1200, 1500, 1, 400, 0, 0);
    TQ_Test(!Tour_OvertimeMatters(0), "overtime: the leader's run does not hold the round");
    TQ_OtSet(3, 1000, 1200, 1500, 0, 0, 0, 0); tq_otrun[2] = 1; tq_otel[2] = 900; tq_otfmin[2] = 900;
    TQ_Test(Tour_OvertimeMatters(2), "overtime: the slowest can still escape");
    tq_otel[2] = 1300; tq_otfmin[2] = 1300;
    TQ_Test(!Tour_OvertimeMatters(2), "overtime: the slowest past the cut line cannot change it");
    tq_otel[2] = 1200; tq_otfmin[2] = 1200;
    TQ_Test(Tour_OvertimeMatters(2), "overtime: a tie with the cut line still changes who is out");
    TQ_OtSet(3, 1000, 0, 1500, 0, 0, 1, 1400);
    TQ_Test(Tour_OvertimeMatters(1), "overtime: a DNF who can still tie or beat a time is waited for");
    TQ_OtSet(3, 1000, 0, 1500, 0, 0, 1, 1600);
    TQ_Test(!Tour_OvertimeMatters(1), "overtime: a DNF slower than every time is out either way");
    TQ_OtSet(3, 1000, 0, 0, 0, 0, 1, 5000);
    TQ_Test(Tour_OvertimeMatters(1), "overtime: another DNF means finishing escapes");
    TQ_OtSet(3, 1000, 1200, 0, 1, 900, 0, 0);
    TQ_Test(!Tour_OvertimeMatters(0), "overtime: with a DNF out, a finisher's run changes nothing");
    TQ_OtSet(2, 1000, 1200, 0, 0, 0, 1, 900);
    TQ_Test(Tour_OvertimeMatters(1), "overtime: final two, the trailer can still win");
    TQ_OtSet(2, 1000, 1200, 0, 0, 0, 1, 1100);
    TQ_Test(!Tour_OvertimeMatters(1), "overtime: final two, the trailer already past the winning time");
    TQ_OtSet(2, 1000, 0, 0, 1, 900, 1, 700);
    TQ_Test(Tour_OvertimeMatters(0), "overtime: a running DNF could pass the leader, so the leader's run counts");
    TQ_OtSet(3, 1000, 1200, 0, 1, 900, 0, 0); tq_otrun[2] = 1; tq_otel[2] = 700; tq_otfmin[2] = 700;
    TQ_Test(!Tour_OvertimeMatters(0), "overtime: a third competitor stays slower whatever happens");
    TQ_OtSet(2, 1000, 1200, 0, 1, 1100, 0, 0);
    TQ_Test(!Tour_OvertimeMatters(0), "overtime: a run that cannot beat its own best is ignored");
    TQ_OtSet(1, 1000, 0, 0, 1, 100, 0, 0);
    TQ_Test(!Tour_OvertimeMatters(0), "overtime: a lone competitor waits for nobody");
    tq_otn = 0;
};
void() TQ_TestFrame =
{
    local entity e, av, returned;
    local int root;
    local string envelope, text;
    local float queued;
    if (tq_test_done || !zone_entsready || time < 0.2) return;
    tq_test_done = TRUE;
    TQ_OvertimeCases();
    TQ_Test(!Tour_Owns(), "mode off owns no reservation");
    TQ_Test(Tour_Occupants() == 0, "native empty slot occupancy");
    TQ_Test(Tour_Slots() >= 2, "native slot scan");
    TQ_Test(!Lobby_MapNameOK("x;quit") && Lobby_MapNameOK("surf_TQ+1"), "map command validation");
    envelope = "{\"v\":1,\"ok\":1,\"status\":\"ok\",\"match\":{\"id\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"revision\":1,\"phase\":\"loading\",\"host\":\"bbbbbbbbbbbb\",\"round_index\":1,\"round_total\":2,\"round_seconds\":60,\"settings\":{\"kind\":\"surf\",\"profile\":\"default\",\"tick_us\":15000},\"ruleset_id\":\"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"current_map\":\"surf_tourney_fixture\",\"reserve\":\"surf_reserve\",\"players\":[{\"who\":\"bbbbbbbbbbbb\",\"name\":\"Fixture One\",\"role\":\"player\",\"ready\":0,\"accepted\":1,\"best_ticks\":0,\"tickrate\":0,\"place\":0}],\"maps\":[{\"name\":\"surf_tourney_fixture\",\"status\":\"picked\",\"by\":\"bbbbbbbbbbbb\"}]}}";
    root = json_parse(envelope);
    Tour_Adopt(json_find_object_child(root, "match"), envelope);
    json_free(root);
    TQ_Test(tq_id == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" && tq_revision == 1 && tq_round == 1, "JSON snapshot adoption");
    TQ_Test(tq_wirecount == 2, "bounded player and card rows");
    text = bufstr_get(tq_wire, 0);
    TQ_Test(strstrofs(text, "Fixture%20One", 0) >= 0, "player names percent encoded");
    e = spawn(); e.acct_who = "bbbbbbbbbbbb"; e.acct_state = ACCT_LINKED;
    e.social_token = "fixture-capability-not-a-credential";
    e.tq_streambuf = buf_create(); e.tq_stream = 5; e.tq_streamrev = tq_revision;
    Tour_RefreshRole(e);
    TQ_Test(e.tq_role == 1, "verified account owns competing seat");
    TQ_Test(!e.tq_stream && !e.tq_streambuf && !e.tq_seenrev, "identity change restarts partial snapshot");
    e.tq_streambuf = buf_create(); e.tq_stream = 5; e.tq_streamrev = tq_revision;
    e.acct_state = ACCT_UNKNOWN;
    Tour_RefreshRole(e);
    TQ_Test(e.tq_role == 0, "claimed name or handle alone grants no seat");
    TQ_Test(!e.tq_stream && !e.tq_streambuf && !e.tq_seenrev, "revoked identity restarts partial snapshot");
    e.acct_state = ACCT_LINKED; Tour_RefreshRole(e);
    tq_owned = TRUE; tq_live = TRUE; tq_goat = time - 1;
    tq_warmbegan = time; tq_warmend = time + 120; tq_arrived = TRUE;
    TQ_Test(Tour_WarmReady(e, TRUE) && e.tq_warmready, "ready sets warmup flag");
    TQ_Test(Tour_WarmReady(e, FALSE) && !e.tq_warmready, "unready clears warmup flag");
    Tour_RunStart(e);
    TQ_Test(e.tq_runround == 0, "warmup attempt cannot score");
    e.run_t_finleg = 2; e.run_t_finflags = 0; Tour_Finished(e);
    TQ_Test(!tq_warmfirst, "bonus is not a full warmup finish");
    e.run_t_finleg = 1; Tour_Finished(e);
    TQ_Test(tq_warmfirst && tq_warmend == time + 30 && !tq_qwrite, "first full warmup finish starts 30s grace without scoring");
    tq_warmend -= 1; Tour_Finished(e);
    TQ_Test(tq_warmend == time + 29, "later warmup finishes do not extend grace");
    tq_warmbegan = tq_warmfirst = tq_warmend = tq_arrived = 0;
    strunzone(tq_phase); tq_phase = strzone("live");
    Tour_RunStart(e);
    TQ_Test(e.tq_runround == 1 && e.tq_runstart > 0, "actual live start captured");
    tq_goat = time - 2;
    e.run_t_finleg = 1; e.run_t_finflags = 0; e.run_t_finticks = 50;
    e.run_movetickrate = run_t_tick;
    Tour_Finished(e);
    TQ_Test(tq_qwrite == 0, "finish before arrival on a qualified course is not scored");
    tq_test_stub_observe = TRUE; tq_arrived = TRUE;
    Tour_Finished(e);
    TQ_Test(tq_qwrite == 1, "eligible in-window main finish enqueued");
    text = bufstr_get(tq_queue, 1);
    TQ_Test(strstrofs(text, "who=bbbbbbbbbbbb", 0) >= 0 && strstrofs(text, "start_elapsed_ms=", 0) >= 0,
        "score carries account and owned window");
    TQ_Test(strstrofs(text, "runid=", 0) >= 0 && strstrofs(text, "request=", 0) >= 0,
        "score and request idempotency identifiers");
    TQ_Test(strstrofs(text, "&clean=1", 0) >= 0 && strstrofs(text, "&why=", 0) < 0, "a clean score says clean=1");
    queued = tq_qwrite;
    e.run_t_finticks = 60; Tour_Finished(e);
    TQ_Test(tq_qwrite == queued, "non-improving completion ignored");
    e.run_t_finticks = 40; e.run_t_finleg = 2; Tour_Finished(e);
    TQ_Test(tq_qwrite == queued, "non-main-course completion ignored");
    e.run_t_finleg = 1; e.run_t_finflags = TF_PRACTICE; Tour_Finished(e);
    TQ_Test(tq_qwrite == queued, "ineligible completion ignored");
    e.run_t_finflags = TF_MULTISESSION; Tour_Finished(e);
    TQ_Test(tq_qwrite == queued, "resumed (multi-session) run ignored");
    e.run_t_finflags = TF_SPEC; Tour_Finished(e);
    TQ_Test(tq_qwrite == queued, "run with a spectate pause ignored");
    e.run_t_finflags = TF_SLOWCLOCK; Tour_Finished(e);
    TQ_Test(tq_qwrite == queued + 1 && strstrofs(bufstr_get(tq_queue, queued * 4 + 1), "&clean=0&why=slowclock", 0) >= 0,
        "a check gap (slow clock) scores, marked clean=0 (P2291)");
    queued = tq_qwrite;
    e.run_t_finflags = 0; tq_goat = time - 61; Tour_Finished(e);
    TQ_Test(tq_qwrite == queued, "late finish ignored");
    tq_goat = time - 2; e.tq_runround = 0; Tour_Finished(e);
    TQ_Test(tq_qwrite == queued, "stale or warmup start ignored");
    e.tq_runround = 1; e.run_t_finflags = TF_NOJOURNAL; e.run_t_finticks = 38; Tour_Finished(e);
    TQ_Test(tq_qwrite == queued + 1 && strstrofs(bufstr_get(tq_queue, queued * 4 + 1), "&clean=0&why=nojournal", 0) >= 0,
        "an improving finish with only a journal opt-out still scores, marked");
    queued = tq_qwrite;
    tq_buzzer = TRUE; tq_goat = time - 61;
    e.tq_runstart = 50; e.tq_runwall = e.run_t_startwall = time - 11;
    e.run_t_flags = 0; e.run_t_state = TS_RUNNING; e.run_t_finflags = 0; e.run_t_finticks = 35;
    TQ_Test(Tour_OvertimeRunner(e), "clean in-progress main attempt can keep round open");
    e.run_t_startwall -= 1;
    TQ_Test(!Tour_OvertimeRunner(e), "restored timer cannot keep overtime open");
    Tour_Finished(e);
    TQ_Test(tq_qwrite == queued, "restored timer cannot score a buzzer finish");
    e.run_t_startwall = e.tq_runwall;
    e.run_t_track = 1;
    TQ_Test(!Tour_OvertimeRunner(e), "bonus can't keep overtime open");
    e.run_t_track = 0;
    Tour_Finished(e);
    TQ_Test(tq_qwrite == queued + 1 && strstrofs(bufstr_get(tq_queue, queued * 4 + 1), "&buzzer=1", 0) >= 0,
            "pre-cutoff run can score once the clock expires");
    TQ_Test(e.tq_watchbuzzer == 1, "buzzer finisher can follow surviving racers");
    queued = tq_qwrite; e.run_t_finticks = 30;
    Tour_RunStart(e); Tour_Finished(e);
    TQ_Test(!e.tq_runround && tq_qwrite == queued, "overtime restart never scores");
    e.tq_runround = tq_round; tq_goat = time - 181; Tour_Finished(e);
    TQ_Test(tq_qwrite == queued, "overtime cap rejects late finishes");
    TQ_Test(!Tour_SkipWins(1, 1) && !Tour_SkipWins(2, 1) && !Tour_SkipWins(4, 2) &&
            Tour_SkipWins(2, 2) && Tour_SkipWins(3, 2), "skip requires a strict majority and at least two competitors");
    tq_clockat = 0; Tour_Timing();
    TQ_Test(strstrofs(tq_clockkey, sprintf(" live %.3f %.3f", tq_goat, tq_goat + tq_seconds), 0) >= 0,
            "timed clock keeps the base deadline before overtime");
    Tour_SetOvertime(TRUE); Tour_Timing();
    TQ_Test(strstrofs(tq_clockkey, sprintf(" live %.3f %.3f", tq_goat, tq_goat + tq_seconds + TQ_BUZZER_SECONDS), 0) >= 0,
            "timed clock deadline follows buzzer overtime");
    Tour_SetOvertime(TRUE); Tour_CloseWindow(); Tour_CloseWindow();
    TQ_Test(!tq_live && !tq_overtime && tq_qwrite == queued + 1 && bufstr_get(tq_queue, queued * 4) == "settle",
            "overtime cap settles once, behind queued scores");
    e.movetype = MOVETYPE_WALK; e.velocity = '80 20 0';
    e.tq_runround = tq_round; e.run_t_state = TS_RUNNING; e.run_t_ticks = 321;
    Tour_PlayWindow(e);
    TQ_Test(!e.run_pmhold && !e.tq_hold && e.movetype == MOVETYPE_WALK && e.velocity == '80 20 0',
            "round cut-off leaves native player movement untouched");
    TQ_Test(!e.tq_runround && e.run_t_state == TS_IDLE && e.run_t_stopat == 321, "round cutoff ends only the timed attempt");
    strunzone(tq_phase); tq_phase = strzone("results");
    e.run_t_state = TS_RUNNING; Tour_PlayWindow(e);
    TQ_Test(e.run_t_state == TS_RUNNING && !e.run_pmhold, "ordinary run can start and continue during results");
    tq_test_stub_observe = FALSE; tq_arrived = FALSE;
    strunzone(tq_phase); tq_phase = strzone("countdown");
    e.run_t_state = TS_RUNNING; e.run_t_ticks = 321;
    Tour_PlayWindow(e); TQ_Test(!e.run_pmhold && !e.tq_hold, "countdown leaves native movement free (Lex 7 Dec)");
    Tour_Hold(e); TQ_Test(e.run_pmhold && e.tq_hold, "the kept hold still owns native movement");
    TQ_Test(e.run_t_state == TS_IDLE && e.run_t_stopat == 321, "hold ends a running ordinary run");
    e.run_t_state = TS_RUNNING; Tour_Hold(e);
    TQ_Test(e.run_t_state == TS_RUNNING, "only the hold edge voids, not each held frame");
    e.run_t_state = TS_IDLE;
    strunzone(tq_phase); tq_phase = strzone("live");
    Tour_PlayWindow(e); TQ_Test(!e.run_pmhold && !e.tq_hold, "GO releases owned movement hold");
    text = strreplace("\"best_ticks\":0", "\"best_ticks\":35", envelope);
    root = json_parse(text); Tour_Adopt(json_find_object_child(root, "match"), text); json_free(root);
    returned = spawn(); returned.acct_who = e.acct_who; returned.acct_state = ACCT_LINKED;
    returned.social_token = e.social_token;
    Tour_RefreshRole(returned);
    TQ_Test(returned.tq_role == 1 && returned.tq_best == 35 && !returned.tq_runround,
            "returning linked account recovers seat and recorded best but not old attempt");
    Tour_Disconnected(returned); remove(returned);
    text = strreplace("\"role\":\"player\"", "\"role\":\"eliminated\"", text);
    text = strreplace("\"revision\":1", "\"revision\":2", text);
    root = json_parse(text); Tour_Adopt(json_find_object_child(root, "match"), text); json_free(root);
    e.tq_bound = FALSE;      // as Tour_Adopt leaves every player in a client slot; this one is a spawned stand-in
    Tour_RefreshRole(e);
    lobby_alpha = 0.8;
    av = spawn(); e.lobby_av = av; av.SendEntity = Pose_Send; av.alpha = lobby_alpha;
    // P2807: knocked out, blown up where they stand, then on to watch. P2808: no body from the blast on.
    TQ_Test(e.tq_role == 3 && e.tq_blowat > time && Tour_CanSurf(e), "a knocked-out seat is due to blow up and stays in play until then");
    Tour_Play(e, FALSE);
    TQ_Test(e.lobby_av == av && av.alpha == 0.8, "and keeps its solid body until then");
    e.run_t_state = TS_RUNNING; Tour_BlowFrame();
    TQ_Test(e.run_t_state == TS_RUNNING || !e.tq_blowend, "nothing blows up before its time");
    e.run_t_state = TS_IDLE;
    Tour_BlowUp(e);
    TQ_Test(!e.lobby_av && e.tq_hold && e.run_pmhold && !e.tq_blowat && e.tq_blowend > time && Tour_CanSurf(e),
            "the blast takes the body and holds the player in place for the launch");
    Tour_Play(e, FALSE); TQ_Test(!e.lobby_av, "no new body while the launch plays");
    SV_SpecCmd(e, 1); TQ_Test(!e.run_sp_phase && e.tq_blowwatch == 1, "a request to watch the winner waits for the end of the launch");
    Tour_Unhold(e); e.tq_blowend = 0;
    Tour_RefreshRole(e); e.tq_bound = FALSE; Tour_RefreshRole(e);
    TQ_Test(!e.tq_blowat, "already knocked out: no second blast");
    strunzone(tq_phase); tq_phase = strzone("loading"); tq_arrived = TRUE;
    TQ_Test(e.tq_role == 3 && Tour_CanSurf(e) && !e.run_pmhold,
            "eliminated seat can practice during warmup");
    Tour_Play(e, FALSE);
    TQ_Test(!e.lobby_av, "the knocked out have no body in the next map's warmup (P2808)");
    av = spawn(); av.SendEntity = Pose_Send; av.alpha = lobby_alpha; e.lobby_av = av;
    e.tq_role = 1; e.run_sp_phase = 1; Tour_Body(e);
    TQ_Test(!e.lobby_av, "a competitor watching another has no body either");
    e.run_sp_phase = 0;
    av = spawn(); av.SendEntity = Pose_Send; av.alpha = lobby_alpha; e.lobby_av = av;
    Tour_Body(e); TQ_Test(e.lobby_av == av && av.alpha == 0.8, "a competitor in play keeps theirs, solid");
    e.tq_role = 3; Lobby_AvatarGhost(e, TRUE);
    strunzone(tq_phase); tq_phase = strzone("countdown");
    // P2477: with the game's spectate offered the knocked out stay players (held by it by default), not QW spectators.
    TQ_Test(!Tour_CanSurf(e), "eliminated seat cannot surf the scored countdown without the game's spectate");
    lobby_on = lobby_avatars = lobby_stream = TRUE;
    TQ_Test(Tour_CanSurf(e), "eliminated seat stays a player through the scored countdown");
    strunzone(tq_phase); tq_phase = strzone("live"); tq_goat = time - 2; tq_live = TRUE;
    TQ_Test(Tour_CanSurf(e), "eliminated seat stays a player through the scored round");
    lobby_on = lobby_avatars = lobby_stream = FALSE;
    TQ_Test(!Tour_CanSurf(e), "eliminated seat cannot surf the scored round without the game's spectate");
    TQ_Test(!Tour_SpecTargetOK(e), "a scored round never offers a knocked-out player as a spectate target");
    e.tq_role = 1; TQ_Test(Tour_SpecTargetOK(e), "a competitor is a spectate target in a scored round"); e.tq_role = 3;
    e.tq_ghostround = 0; e.tq_specauto = tq_round; Tour_SpecEnded(e, "leave");
    TQ_Test(e.tq_ghostround == tq_round, "leaving the automatic spectate is !play for the round");
    e.tq_ghostround = 0; Tour_SpecEnded(e, "respawn");
    TQ_Test(e.tq_ghostround == tq_round, "a respawn out of the spectate is !play too (no re-grab loop)");
    e.tq_ghostround = 0; Tour_SpecEnded(e, "notarget"); Tour_SpecEnded(e, "tournament");
    TQ_Test(!e.tq_ghostround, "the target leaving or a round reset keeps the player watching");
    e.tq_specauto = 0; e.tq_ghostround = 0; Tour_SpecEnded(e, "leave");
    TQ_Test(!e.tq_ghostround, "leaving a spectate this round did not start does not choose ghost");
    TQ_Test(Tour_GhostOpt(e, FALSE) && !e.tq_ghostround, "!watch returns to the automatic spectate");
    queued = tq_qwrite; Tour_RunStart(e); Tour_Finished(e);
    TQ_Test(!e.tq_runround && tq_qwrite == queued, "ghost cannot score a tournament run");
    Tour_Disconnected(e);
    TQ_Test(av.alpha == 0.8 && av.pb_lk2_y == 204, "ghost alpha cannot leak into a reused player slot");
    remove(av); remove(e);
    Tour_Clear();
    TQ_Test(!Tour_Owns() && !strlen(cvar_string("tournament_reserved")), "explicit restore clears reservation");
    TQ_Test(!tq_revision && !tq_round && !tq_arrived && !tq_goat, "release clears match CAS and clock state");
    text = Tour_Form("create", "&capacity=3&round_seconds=60", "fixture");
    TQ_Test(strstrofs(text, "&revision=0&", 0) >= 0 && strstrofs(text, "&generation=0&", 0) >= 0,
        "second create outgoing CAS starts at zero");
    envelope = strreplace("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "cccccccccccccccccccccccccccccccc", envelope);
    root = json_parse(envelope);
    Tour_Adopt(json_find_object_child(root, "match"), envelope); json_free(root);
    TQ_Test(tq_revision == 1 && tq_id == "cccccccccccccccccccccccccccccccc", "new match revision one accepted after release");
    envelope = strreplace("\"phase\":\"loading\"", "\"phase\":\"live\"", envelope);
    envelope = strreplace("\"revision\":1", "\"revision\":2", envelope);
    strunzone(tq_phase); tq_phase = strzone("countdown");
    tq_countat = time + 3; tq_request = 321;
    Tour_Queue("go", "&elapsed_ms=1000&lead_ms=4000", world); tq_pendingop = strzone("go");
    tq_test_stub_observe = TRUE;
    TQ_Test(Tour_Reply(321, 0, envelope) && tq_phase == "countdown" && !tq_live && tq_request == 321 && strlen(tq_goack),
        "trusted early ACK arms only; keeps countdown phase and serialization slot");
    Tour_ApplyGo();
    TQ_Test(tq_phase == "countdown" && !tq_live, "same ACK cannot release before deadline");
    tq_countat = time; Tour_ApplyGo();
    TQ_Test(tq_phase == "live" && tq_live && tq_goat == time && !tq_request && !strlen(tq_goack),
        "at deadline trusted GO releases without another request");
    tq_test_stub_observe = FALSE;
    envelope = strreplace("\"status\":\"ok\"", "\"status\":\"disabled\"", envelope);
    strunzone(tq_phase); tq_phase = strzone("live"); tq_live = TRUE;
    tq_goat = time; tq_request = 987; tq_pendingop = strzone("state");
    queued = tq_qwrite;
    Tour_Reply(987, 0, envelope);
    TQ_Test(tq_broken && tq_qwrite == queued + 1 && bufstr_get(tq_queue, queued * 4) == "abort",
        "disabled live owner queues durable abort");
    tq_request = 988; tq_pendingop = strzone("state");
    Tour_Reply(988, 0, envelope);
    TQ_Test(tq_qwrite == queued + 1, "disabled polls cannot duplicate abort");
    Tour_Clear();
    if (tq_test_fail) print(sprintf("TQ_TEST_RESULT FAIL %g\n", tq_test_fail));
    else print("TQ_TEST_RESULT PASS\n");
    localcmd("quit\n");
};
'''


def fixture_bsp(path):
    """Reuse the tracked original synthetic brush fixture, never a user map.

    A zero-face Q1 model is interpreted as Hexen2 by FTE, so the original empty
    model fixture was not a valid load control. Keep that failure evidence and
    use the repository's complete textured BSP29 generator instead.
    """
    spec = importlib.util.spec_from_file_location('tq_bsp_fixture', ROOT / 'tools/p690brushfixture.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    path.write_bytes(module.bsp_bytes(0))


def run_fixture(args, helper=HELPER, extra_maps=(), extra_args=(),
                result_marker='TQ_TEST_RESULT PASS', timeout=30, stub_observe=False):
    for binary in (args.compiler, args.server):
        if not binary.is_file():
            raise ValueError('missing executable: ' + str(binary))
    parent = args.work_root.resolve(strict=True)
    if not parent.is_dir():
        raise ValueError('work-root must be an existing owned directory')
    rig = Path(tempfile.mkdtemp(prefix='tournament-native-', dir=parent))
    (rig / 'OWNER.md').write_text('Owned tournament native fixture. No real account, content, player data or services.\n')
    game = rig / 'ftesurf'
    (game / 'maps').mkdir(parents=True)
    (game / 'cfg').mkdir()
    fixture_bsp(game / 'maps/surf_tourney_fixture.bsp')
    for name in extra_maps:
        if '/' in name or '\\' in name or not name.startswith('surf_'):
            raise ValueError('invalid fixture map name')
        fixture_bsp(game / ('maps/' + name + '.bsp'))
    # Read-only asset references are to THIS source checkout, never a player install.
    for name in ('models', 'gfx', 'sound', 'textures', 'glsl', 'scripts'):
        source = ROOT / 'ftesurf' / name
        if source.is_dir():
            (game / name).symlink_to(source, target_is_directory=True)
    (rig / 'default.fmf').write_text('FTEMANIFEST 1\nGAME "Tournament Fixture"\nNAME "Tournament Fixture"\n'
                                    'BASEGAME "ftesurf"\nDISABLEHOMEDIR 1\n')
    (rig / 'fixture.qc').write_text(helper)
    main_source = (ROOT / 'src/server/sv_main.qc').read_text()
    marker = '\tTour_Frame();'
    if main_source.count(marker) != 1:
        raise RuntimeError('StartFrame integration marker must be unique')
    (rig / 'main.qc').write_text(main_source.replace(marker, marker + '\n\tTQ_TestFrame();'))
    manifest = (ROOT / 'src/sv_progs.src').read_text().splitlines()
    lines = [str(game / 'qwprogs.dat')]
    for line in manifest[1:]:
        filename = line.split('//', 1)[0].strip()
        if not filename:
            continue
        if filename == 'server/sv_main.qc':
            lines += [str(rig / 'fixture.qc'), str(rig / 'main.qc')]
        elif filename == 'server/sv_tournament.qc' and (args.mutant_no_score or stub_observe or
                                                         getattr(args, 'mutant_no_hold_void', False)):
            text = (ROOT / 'src' / filename).read_text()
            edits = []
            if stub_observe:
                # A zone-less fixture map can never qualify a course: the helper switches this stub on
                # around the finish checks, which then reach the real eligibility predicates.
                hook = 'void() Tour_Observe =\n{'
                edits.append((hook, 'float tq_test_stub_observe;\n' + hook +
                              '\n\tif (tq_test_stub_observe) { tq_observed_valid = TRUE; return; }'))
            if args.mutant_no_score:
                edits.append(('void(entity e) Tour_Finished =\n{', 'void(entity e) Tour_Finished =\n{\n\treturn;'))
            elif getattr(args, 'mutant_no_hold_void', False):
                edits.append(('\tSV_TimerVoid(e, "tournament hold");\n', ''))  # Tour_StartReset (P2217)
            for hook, cut in edits:
                if text.count(hook) != 1:
                    raise RuntimeError('fixture source marker must be unique: ' + hook.strip())
                text = text.replace(hook, cut)
            (rig / 'tournament.qc').write_text(text)
            lines.append(str(rig / 'tournament.qc'))
        else:
            lines.append(str(ROOT / 'src' / filename))
    (rig / 'fixture.src').write_text('\n'.join(lines) + '\n')
    compiled = subprocess.run([str(args.compiler), '-O2', '-Wall', '-v', '-srcfile', str(rig / 'fixture.src')],
                              cwd=ROOT / 'src', capture_output=True, timeout=120)
    (rig / 'compile.log').write_bytes(compiled.stdout + compiled.stderr)
    if compiled.returncode or not (game / 'qwprogs.dat').is_file():
        raise RuntimeError('fixture compile failed: ' + str(rig / 'compile.log'))
    # Reserve only a fresh loopback UDP endpoint; never address an existing game.
    port = getattr(args, 'port', None)
    if port is None:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.bind(('127.0.0.1', 0))
            port = sock.getsockname()[1]
    command = [str(args.server), '-nohome', '-nobrowse', '-basedir', str(rig),
               '-manifest', str(rig / 'default.fmf'), '+set', 'sv_public', '0',
               '+set', 'sv_listen_qw', '127.0.0.1:' + str(port), '+set', 'sv_port', str(port),
               '+set', 'cfg_save_auto', '0', '+set', 'lobby_enable', '0',
               '+set', 'tournament_enable', '0', '+set', 'sv_mintic', '0.015',
               '+set', 'sv_maxtic', '0.015', *extra_args, '+map', 'surf_tourney_fixture']
    env = dict(os.environ, HOME=str(rig), XDG_CONFIG_HOME=str(rig / 'config'),
               XDG_DATA_HOME=str(rig / 'data'), XDG_CACHE_HOME=str(rig / 'cache'))
    try:
        result = subprocess.run(command, cwd=rig, env=env, stdin=subprocess.DEVNULL,
                                capture_output=True, timeout=timeout)
        log = result.stdout + result.stderr
    except subprocess.TimeoutExpired as exc:
        (rig / 'runtime.log').write_bytes((exc.stdout or b'') + (exc.stderr or b''))
        raise RuntimeError('owned native fixture timed out: ' + str(rig / 'runtime.log')) from exc
    (rig / 'runtime.log').write_bytes(log)
    text = log.decode(errors='replace')
    passed = result_marker in text and 'TQ_TEST_FAIL ' not in text
    report = dict(ok=passed, mutant=args.mutant_no_score or getattr(args, 'mutant_no_hold_void', False), rig=str(rig),
                  compiler_sha256=hashlib.sha256(args.compiler.read_bytes()).hexdigest(),
                  server_sha256=hashlib.sha256(args.server.read_bytes()).hexdigest(),
                  checks=text.count('TQ_TEST_PASS '), native_returncode=result.returncode,
                  limitations='Native VM/guard fixture, not live Steam/player/renderer acceptance')
    (rig / 'result.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report, indent=2))
    if not passed:
        print('\n'.join(line for line in text.splitlines() if 'TQ_TEST_' in line))
    return 0 if passed else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--work-root', type=Path, required=True)
    parser.add_argument('--compiler', type=Path, required=True)
    parser.add_argument('--server', type=Path, required=True)
    parser.add_argument('--mutant-no-score', action='store_true', help='negative control: bypass consumer (MUST fail)')
    parser.add_argument('--mutant-no-hold-void', action='store_true', help='negative control: the hold keeps a running run (MUST fail)')
    return run_fixture(parser.parse_args(), stub_observe=True)


if __name__ == '__main__':
    raise SystemExit(main())
