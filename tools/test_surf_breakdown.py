#!/usr/bin/env python3
"""Exercise cl_breakdown's sections and verdicts in standalone qclib qcvm.

Pass fteqcc and qcvm paths. An authored straight route of N ramps, 10 units a
sample, stands in for recordings. qcvm has no sprintf: a sentence is its format.
"""
from pathlib import Path
import re
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_surf_adviser import PRE, ROOT, metadata

STUBS = r'''
float(float s, float t) Line_Find = { local float i; for (i = 0; i < ln_n[s] - 1 && ln_t[LN_B(s) + i + 1] <= t; i += 1); return i; };
string(float s) RG_SlotName = {return "them";};
float swaps;
string(string a, string b, string s) strreplace = {swaps += 1; return s;};
'''
CASES = r'''
void(float s, float kind, float change, float i, float h) mark = {
    local float e;
    e = s * LN_EVCAP + ln_evn[s];
    ln_ek[e] = kind; ln_es[e] = change; ln_ei[e] = i; ln_et[e] = i * 0.015;
    ln_ep[e] = [i * 10, 0, h]; ln_pos[LN_B(s) + i] = ln_ep[e];
    ln_eb2[e] = ln_e2[e] = 1000000; ln_evh[e] = 1000; ln_eh[e] = h; ln_ez[e] = 0;
    ln_evn[s] += 1;
};
// Jump at 20, ramp k boarded at 60 + 80k and left 40 later; `last` is the final sample.
void(float s, float ramps, float last, float jump) route = {
    local float i, k;
    wt_lj_map[s] = "map_a"; ln_track[s] = 4; ln_on[s] = ln_step[s] = 1; ln_g[s] = 800; ln_tick[s] = 0.015;
    ln_n[s] = last + 1; ln_evn[s] = ln_start[s] = ln_inf[s] = 0; ln_graphgen[s] += 1;
    for (i = 0; i <= last; i += 1) {
        ln_t[LN_B(s) + i] = i * 0.015; ln_pos[LN_B(s) + i] = [i * 10, 0, 0]; ln_spd[LN_B(s) + i] = 1000;
        ln_pose[LN_B(s) + i] = ln_coach[LN_B(s) + i] = ln_vz[LN_B(s) + i] = ln_brk[LN_B(s) + i] = 0;
    }
    if (jump) { mark(s, LN_E_JUMP, SEG_AIR, 20, 0); ln_evh[s * LN_EVCAP] = 900; }
    for (k = 0; k < ramps; k += 1) {
        mark(s, LN_E_LAND, SEG_AIR * 4 + SEG_RAMP, 60 + 80 * k, 0);
        mark(s, LN_E_LEAVE, SEG_RAMP * 4 + SEG_AIR, 100 + 80 * k, 0);
    }
};
float(float s, float ramp, float out) at = { return s * LN_EVCAP + 1 + (ramp - 1) * 2 + out; };
void(string what, float i, float state) want = {
    if (bd_state[i] != state) print("FAIL ", what, ": ", bd_word[i], " / ", bd_what[i], "\n");
};
void(float from, float to, vector by) shift = { local float i; for (i = from; i <= to; i += 1) ln_pos[i] = ln_pos[i] + by; };
void() main = {
    local float i, n;
    rg_track = 4; ln_mv_gravity = 800;
    // the same run to the end: nothing to fix
    route(1, 3, 300, TRUE); route(0, 3, 300, TRUE);
    if (!BD_Build(0, 1, 0, 0, 0, TRUE)) print("FAIL no result\n");
    if (bd_n != 8 || bd_kind[0] != BDK_START || bd_kind[1] != BDK_AIR || bd_kind[2] != BDK_RAMP || bd_kind[7] != BDK_END) print("FAIL sections\n");
    for (i = 0; i < 8; i += 1) want("same run", i, BDS_GOOD);
    if (bd_fix != -1 || bd_end != -1 || bd_sel != 0 || bd_title != "You made it!") print("FAIL finished\n");
    n = 0; for (i = 0; i < bd_n; i += 1) { if (bd_x[i] < n - 0.001) print("FAIL layout\n"); n = bd_x[i] + bd_w[i]; }
    if (fabs(n - 1) > 0.001) print("FAIL width\n");

    // off ramp 2 too low, past ramp 3 forty under it
    route(0, 2, 235, TRUE); ln_ez[at(0, 2, 1)] = -90; shift(181, 235, '0 0 -40');
    BD_Build(0, 1, 0, 0, 0, FALSE);
    want("ramp 1", 2, BDS_GOOD); want("ramp 2", 4, BDS_BAD); want("the fall", 5, BDS_ENDED); want("ramp 3", 6, BDS_NONE); want("finish", 7, BDS_NONE);
    if (bd_word[4] != "Low" || bd_fix != 4 || bd_end != 5 || bd_sel != 4 || bd_word[5] != "Missed") print("FAIL low exit\n");
    if (!bd_passed || (bd_pass_z - bd_land_z) != -40) print("FAIL miss height\n");
    if (bd_cnt[5] < 8 || bd_cnt[6] || !bd_cnt[BD_SECS + 6]) print("FAIL samples\n");
    // the map's own respawn is no part of your flight
    route(0, 2, 235, TRUE); ln_brk[200] = 1; shift(200, 235, '-1900 0 500');
    BD_Build(0, 1, 0, 0, 0, FALSE);
    if (bd_to[0] != 199 || bd_passed) print("FAIL respawn\n");
    // left of it
    route(0, 2, 235, TRUE); shift(181, 235, '0 60 0');
    BD_Build(0, 1, 0, 0, 0, FALSE);
    if (bd_pass_y != 60 || bd_word[5] != "Missed" || bd_fix != 5) print("FAIL miss side\n");
    // facing along x, +y is your left: the advice has to send you the other way
    if (bd_side != 60 || bd_try[5] != "Come to %s further right.") print("FAIL left and right: ", bd_try[5], "\n");
    route(0, 2, 235, TRUE); shift(181, 235, '0 -60 50');
    BD_Build(0, 1, 0, 0, 0, FALSE);
    if (bd_side != -60 || bd_up != 50 || bd_try[5] != "Come to %s lower and further left.") print("FAIL high and right: ", bd_try[5], "\n");
    // touched, no ride
    route(0, 2, 235, TRUE); mark(0, LN_E_LAND, SEG_AIR * 4 + SEG_RAMP, 221, 0);
    BD_Build(0, 1, 0, 0, 0, FALSE);
    want("came onto it", 5, BDS_GOOD); want("slipped", 6, BDS_ENDED);
    if (bd_word[6] != "Slipped" || bd_end != 6 || bd_cnt[6] < 2 || bd_cnt[7]) print("FAIL slipped\n");
    // onto it sixty too high: the flight is what to fix
    route(0, 2, 220, TRUE); mark(0, LN_E_LAND, SEG_AIR * 4 + SEG_RAMP, 219, 60);
    BD_Build(0, 1, 0, 0, 0, FALSE);
    if (bd_word[5] != "High" || bd_fix != 5 || bd_up != 60) print("FAIL high onto it\n");
    // rode it, and left it late
    route(0, 2, 320, TRUE); mark(0, LN_E_LAND, SEG_AIR * 4 + SEG_RAMP, 221, 0); mark(0, LN_E_LEAVE, SEG_RAMP * 4 + SEG_AIR, 310, 0);
    BD_Build(0, 1, 0, 0, 0, FALSE);
    if (bd_word[6] != "Late" || bd_end != 6) print("FAIL late exit: ", bd_word[6], "\n");
    // some other ramp, far from theirs
    route(0, 2, 235, TRUE); shift(181, 235, '0 900 0'); mark(0, LN_E_LAND, SEG_AIR * 4 + SEG_RAMP, 221, 0); ln_ep[at(0, 3, 0)] = '2210 900 0';
    BD_Build(0, 1, 0, 0, 0, FALSE);
    if (bd_end != 5 || bd_word[5] != "Missed") print("FAIL other ramp\n");
    // a hitch is not a mistake
    route(0, 2, 235, TRUE); for (i = 160; i <= 235; i += 1) ln_t[i] += 0.2; for (i = 0; i < ln_evn[0]; i += 1) if (ln_ei[i] >= 160) ln_et[i] += 0.2;
    BD_Build(0, 1, 0, 0, 0, FALSE);
    want("hitch", 4, BDS_BLANK); want("before the hitch", 2, BDS_GOOD);

    // the figures: each at its own pace, and waiting at its end
    route(1, 3, 300, TRUE); route(0, 2, 235, TRUE); shift(181, 235, '0 0 -40');
    for (i = 0; i <= 235; i += 1) ln_pose[i] = (i < 182) ? 350 : LN_POSE_DUCK + 10;
    BD_Build(0, 1, 0, 0, 0, FALSE);
    if (!BD_At(1, 5, 0.15) || fabs(bd_ap_x - 1900) > 1 || bd_ad || bd_as != 1000) print("FAIL at\n");
    BD_At(0, 5, 99); if (fabs(bd_ap_x - 2350) > 1 || bd_ap_z != -40 || !bd_ad || bd_ay != 10) print("FAIL at the end\n");
    BD_At(0, 5, -1); if (fabs(bd_ap_x - 1800) > 1) print("FAIL before the start\n");
    BD_At(0, 5, 0.0225); if (fabs(bd_ay - 360) > 0.1) print("FAIL yaw the short way\n");
    if (BD_At(0, 6, 0)) print("FAIL at a part not reached\n");
    // the gap, and the place to be: where they board the ramp you flew past
    BD_Gaps(5);
    for (i = 2; i < bd_cnt[5] && bd_mate[i] < bd_cnt[BD_SECS + 5] - 1; i += 1) if (fabs(bd_gap[i] - 40) > 0.1 || bd_mate[i] < bd_mate[i - 1]) print("FAIL gap\n");
    if (bd_mark < 0 || bd_aim != bd_land || fabs(bd_pos[5 * BD_PTS + bd_mark] * '1 0 0' - 2200) > 12) print("FAIL mark of a miss\n");
    BD_Gaps(2); if (bd_mark != -1 || bd_gap[9] > 0.1) print("FAIL mark of a good ramp\n");
    BD_Gaps(6); if (bd_mark != -1) print("FAIL mark of a part not reached\n");
    // slow only: nothing to point at; slow and low: the lowest place
    for (i = 1; i < bd_cnt[4] - 1; i += 1) bd_pos[4 * BD_PTS + i] = bd_pos[4 * BD_PTS + i] + '0 40 0';
    bd_state[4] = BDS_BAD; bd_word[4] = "Slow"; BD_Gaps(4); if (bd_mark != -1) print("FAIL mark of a slow ramp\n");
    bd_word[4] = "Left"; BD_Gaps(4); if (bd_mark < 0) print("FAIL mark of a ramp ridden too far left\n");
    route(0, 2, 235, TRUE); shift(141, 179, '0 0 -30'); shift(160, 160, '0 0 -30');
    BD_Build(0, 1, 0, 0, 0, FALSE);
    bd_state[4] = BDS_BAD; bd_word[4] = "Slow"; BD_Gaps(4);
    if (bd_mark < 0 || fabs(bd_pos[4 * BD_PTS + bd_mark] * '1 0 0' - 1600) > 12 || fabs(bd_aim_z) > 1) print("FAIL mark of a low ramp\n");
    // ... also when it ends far to the side
    for (i = bd_cnt[4] - 8; i < bd_cnt[4] - 1; i += 1) bd_pos[4 * BD_PTS + i] = bd_pos[4 * BD_PTS + i] + '0 200 0';
    BD_Gaps(4); if (bd_mark < 0 || fabs(bd_pos[4 * BD_PTS + bd_mark] * '1 0 0' - 1600) > 12) print("FAIL aim differs from the advice\n");
    bd_word[4] = "Jerky"; BD_Gaps(4); if (bd_mark != -1) print("FAIL mark of a jerky ramp\n");

    // never jumped; jumped and missed ramp 1
    route(0, 0, 15, FALSE); BD_Build(0, 1, 0, 0, 0, FALSE);
    if (bd_end != 0 || bd_state[1] != BDS_NONE) print("FAIL start end\n");
    route(0, 0, 70, TRUE); ln_evh[0] = 700; BD_Build(0, 1, 0, 0, 0, FALSE);
    if (bd_end != 1 || bd_fix != 0) print("FAIL first flight\n");
    want("slow jump", 0, BDS_BAD);
    // no jump measured in the good run: the start and its flight are one part
    route(1, 3, 300, FALSE); route(0, 2, 235, FALSE);
    BD_Build(0, 1, 0, 0, 0, FALSE);
    if (bd_split || bd_n != 7 || bd_kind[1] != BDK_RAMP || bd_end != 4) print("FAIL merged start\n");

    // slow into ramp 1, and no worse after it: one part is to blame
    route(1, 3, 300, FALSE); route(0, 2, 235, FALSE);
    for (i = 0; i < 4; i += 1) { ln_evh[i] = 800; ln_e2[i] = ln_eb2[i] = 640000; }
    BD_Build(0, 1, 0, 0, 0, FALSE);
    want("slow start", 0, BDS_BAD); want("ramp 1 after it", 1, BDS_GOOD); want("air after it", 2, BDS_GOOD); want("ramp 2 after it", 3, BDS_GOOD);
    if (bd_fix != 0) print("FAIL blame\n");

    // nine ramps: six around the fail, numbered as on the map
    route(1, 9, 800, TRUE); route(0, 6, 555, TRUE);
    BD_Build(0, 1, 0, 0, 0, FALSE);
    if (bd_w0 != 2 || bd_ramp[0] != 3 || bd_kind[0] != BDK_AIR || bd_n != 12) print("FAIL window\n");
    if (bd_end < 0) print("FAIL window end\n"); else if (bd_ramp[bd_end] != 7 || bd_kind[bd_end] != BDK_AIR) print("FAIL window end\n");
    want("window air", 0, BDS_GOOD);
    // a stage of a whole run stops where the next stage starts
    route(0, 2, 235, TRUE); BD_Build(0, 1, 0, 0, 220 * 0.015, FALSE);
    if (bd_n != 6 || bd_kind[5] != BDK_END || bd_to[1] != 220) print("FAIL stage end\n");

    // more finishes widen what counts as good
    for (i = 1; i < 5; i += 1) { route(i, 3, 300, TRUE); sb_ln_st[i - 1] = 1; wt_ad_finish[i] = 1; wt_ad_group[i] = "a"; }
    wt_ad_id[1] = "1"; wt_ad_id[2] = "2"; wt_ad_id[3] = "3"; wt_ad_id[4] = "4";
    ln_evh[at(2, 2, 0)] = 900;
    route(0, 2, 235, TRUE); ln_evh[at(0, 2, 0)] = 920;
    BD_Build(0, 1, 0, 0, 0, FALSE);
    if (bd_runs != 5) print("FAIL runs\n");
    want("inside the range", 3, BDS_GOOD);
    // a run you chose is the only one that counts, and has its name in the text
    if (swaps) print("FAIL named without a choice\n");
    adv_only = TRUE; BD_Build(0, 1, 0, 0, 0, FALSE);
    want("only the chosen run", 3, BDS_BAD);
    if (bd_runs != 2 || !bd_one || !swaps) print("FAIL chosen\n");
    BD_Build(0, 2, 0, 0, 0, FALSE); want("the other chosen run", 3, BDS_GOOD);
    adv_only = FALSE; BD_Build(0, 1, 0, 0, 0, FALSE); want("all of them again", 3, BDS_GOOD);
    // the colour goes by the nearest good run, not by the one you are compared with
    for (i = 0; i < bd_cnt[2 * BD_SECS + 4]; i += 1) bd_pos[(2 * BD_SECS + 4) * BD_PTS + i] = bd_pos[(2 * BD_SECS + 4) * BD_PTS + i] + '0 0 50';
    for (i = 0; i < bd_cnt[4]; i += 1) bd_pos[4 * BD_PTS + i] = bd_pos[4 * BD_PTS + i] + '0 0 60';
    BD_Gaps(4); for (i = 1; i < bd_cnt[4] - 1; i += 1) if (fabs(bd_near[i] - 10) > 0.5 || fabs(bd_gap[i] - 60) > 0.5) print("FAIL nearest good run\n");
    ln_evh[at(2, 2, 0)] = 1000; ln_graphgen[0] += 1; BD_Build(0, 1, 0, 0, 0, FALSE);
    want("outside the range", 3, BDS_BAD);
    if (bd_histn != 2 || bd_note == "") print("FAIL tries\n");
    // the same try against another run is still one try
    BD_Build(0, 3, 0, 0, 0, FALSE);
    if (bd_histn != 2 || bd_note == "" || bd_ref != 3 || bd_runs != 5) print("FAIL other run\n");
    // nothing it can not judge
    ln_step[1] = 2; if (BD_Build(0, 1, 0, 0, 0, FALSE) || bd_on) print("FAIL coarse line\n");
    ln_step[1] = 1; route(1, 0, 300, TRUE); if (BD_Build(0, 1, 0, 0, 0, FALSE)) print("FAIL no ramps\n");
    print("PASS surf breakdown cases ran\n");
};
'''

def check_words(source):
    """Every sentence on "the good runs" has to read right with the name of one run."""
    body = source[source.index('BD_Words ='):source.index('BD_Tell =')]
    swaps = re.findall(r'strreplace\("([^"]+)", (?:strcat\((?:bd_who|them), "([^"]*)"\)|bd_who|them), s\)', body)
    if len(swaps) != body.count('strreplace('):
        raise SystemExit('FAIL a replacement of BD_Words was not read')
    said = [t for t in re.findall(r'"((?:[^"\\]|\\.)*)"', source[source.index('BD_Tell ='):]) if 'ood run' in t]
    for text in said:
        new = text
        for old, tail in swaps:
            new = new.replace(old, 'NAME' + tail)
        if 'ood run' in new or re.search(r'NAME (do|have|gain|stand|duck)\b', new) or re.search(r'\b(All|This) NAME', new):
            raise SystemExit(f'FAIL wording for one run: {new}')
    print(f'PASS {len(said)} sentences read right for one run')


if __name__ == '__main__':
    compiler, vm = (Path(p).resolve(strict=True) for p in sys.argv[1:])
    client = ROOT / 'src/client'
    adviser = (client / 'cl_adviser.qc').read_text()
    breakdown = (client / 'cl_breakdown.qc').read_text()
    check_words(breakdown)
    breakdown = breakdown[:breakdown.index('#include "cl_breakdown_cam.qc"')]
    for name, kind in (('bd_pos', 'vector'), ('bd_spd', 'float'), ('bd_tm', 'float'), ('bd_pose', 'float')):
        breakdown = breakdown.replace(f'{kind} *{name};', f'{kind} {name}[4320];')       # BD_RUNS * BD_SECS * BD_PTS
    start = breakdown.index('	if (!bd_pos)')
    breakdown = breakdown[:start] + breakdown[breakdown.index('	BD_Free();', start):]
    pre = PRE.replace('[384]', '[6000]').replace('[96]', '[384]').replace('LN_EVCAP 16', 'LN_EVCAP 64').replace('((s)*64)', '((s)*1000)')
    code = (pre + metadata() + (ROOT / 'src/shared/sh_interp.qc').read_text() + adviser[:adviser.index('float(vector p,')]
            + STUBS + breakdown + CASES)
    for name in ('cl_adviser_stats.qc', 'cl_adviser_gap.qc'):
        code = code.replace(f'#include "{name}"', (client / name).read_text())
    (ROOT / 'rig').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / 'rig') as directory:
        path = Path(directory)
        (path / 'progs.src').write_text('progs.dat\ntest.qc\n')
        (path / 'test.qc').write_text(code)
        built = subprocess.run([compiler, '-srcfile', 'progs.src'], cwd=path, capture_output=True, text=True)
        if built.returncode:
            raise SystemExit(built.stdout[-3000:])
        output = subprocess.check_output([vm, 'progs.dat'], cwd=path, text=True)
        print(output, end='')
        if 'FAIL' in output or 'PASS surf breakdown cases ran' not in output:
            raise SystemExit(1)
