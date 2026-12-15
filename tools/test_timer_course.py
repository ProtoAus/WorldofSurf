#!/usr/bin/env python3
"""Exercise the production timer scan, arm and frame in standalone qclib qcvm.

Pass fteqcc and qcvm paths. Synthetic occupancy replaces geometry; recorder,
movement, clock, PB, event and map side effects are probes, not engine tests.
"""
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def body(text, name):
    start = re.search(r'^(float|void)\([^\n]*\) ' + name + r' =\n', text, re.M).start()
    return text[start:text.index('\n};', start) + 3] + '\n'


PRE = '''
void(...) print = #1;
entity() spawn = #3;
float(vector v) vlen = #7;
entity world;
.vector velocity, origin, run_t_lastorg, run_basevel;
.entity vbsp_grav_trig;
.string netname;
.int bank_attempt;
float zone_count, zone_type[8], zone_track[8], zone_seg[8], zone_cp[8], zone_req[8], zone_ecov[8];
float inside[8], zs_az, zs_ez, zs_cp, zs_cancel, run_t_bhopjump, run_t_rearmstops, run_t_stagearm;
float run_t_stagefail, run_t_startrest, run_t_startstrict, run_t_tpreset;
float launch, discarded, kept, oldtrack, events, entered, starts, cheat;
const float TRUE=1, FALSE=0, FL_ONGROUND=1, MOVETYPE_WALK=3, MOVETYPE_NOCLIP=8;
const float TS_IDLE=0, TS_ARMED=1, TS_RUNNING=2, TS_FINISHED=3;
const float ZONE_START=1, ZONE_STAGE=2, ZONE_END=3, ZONE_BHOP=4, ZONE_OVERBOUNCE=5, ZONE_CANCEL=6, ZONE_CHECKPOINT=7;
const float FS_RECCOPY_CHUNK=1, PLAT_VERIFIED=0, PM_RUN_SPEED=260, PRINT_HIGH=0, PW_OK=0, TF_HAVEPB=1, TF_SEGMENT=2, TF_STOPPED=4;
const float STAT_FS_TIMERSTATE=1, STAT_FS_TIMERTRACK=2;
entity runner;
float(float stat) getstatf = { return stat == STAT_FS_TIMERSTATE ? runner.run_t_state : runner.run_t_track; };
float(float z, vector p) Zone_PointInside = { return inside[z]; };
float(float z, vector p, vector a, vector b) SV_ZoneOcc = { return inside[z]; };
float(float z, vector a, vector b, vector c, vector d) SV_ZoneHit = { return inside[z]; };
#define SV_ZoneIn SV_ZoneOcc
#define SV_ZoneInBox SV_ZoneOcc
#define SV_ZoneOccBox SV_ZoneOcc
float(float a, float b) SV_ZoneSameBox = { return a == b; };
vector(entity e) SV_RunHullMins = { return '0 0 0'; };
#define SV_RunHullMaxs SV_RunHullMins
float() SV_TimerRestCap = { return 290; };
float() SV_DevOn = { return FALSE; };
float(entity e) SV_CheatLevel = { return cheat; };
float(entity e) SV_TimerJumpWatch = { return launch; };
void(entity e) SV_RecDiscard = { discarded++; };
void(entity e, vector a, vector b, float u) SV_RecFailKeep = { kept++; oldtrack = e.run_t_track; };
void(entity e, float z) SV_MomProgressAt = { entered++; };
void(entity e) SV_TimerStart = { starts++; e.run_t_state = TS_RUNNING; };
void(entity e, float z) SV_TimerEvent = { if (e.run_t_state == TS_RUNNING && zone_track[z] == e.run_t_track) events++; };
float(float a, float b) max = { return a > b ? a : b; };
string(string fmt, ...) sprintf = { return fmt; };
float(...) zero = { return 0; };
'''

CASES = '''
void(float ok, string label) check = { if (!ok) print("FAIL ", label, "\\n"); else print("PASS ", label, "\\n"); };
void() main =
{
 local entity e;
 e = runner = spawn();
 zone_count = 5;
 zone_type[0] = zone_type[1] = zone_type[2] = ZONE_START;
 zone_type[3] = ZONE_STAGE; zone_type[4] = ZONE_END;
 zone_track[1] = zone_track[3] = zone_track[4] = 4; zone_track[2] = 5; zone_seg[3] = 1;
 e.movetype = MOVETYPE_WALK; e.run_t_azone = e.run_t_evzone = e.run_t_pendarm = -1;
 run_t_startrest = run_t_tpreset = run_t_rearmstops = 1; launch = -1;
 e.run_t_stopat = 456; inside[1] = 1; SV_TimerFrame(e);
 check(e.run_t_state == TS_ARMED && e.run_t_track == 4 && entered == 1 && !e.run_t_stopat, "idle B4");
 inside[1] = 0; SV_TimerFrame(e);
 check(starts == 1 && e.run_t_state == TS_RUNNING, "exit launched");
 e.run_t_ticks = 123; inside[2] = 1; e.velocity = '900 0 0'; SV_TimerFrame(e);
 check(e.run_t_track == 4 && e.run_leg_track == 4 && kept == 0 && entered == 1, "fly through");
 check(WarpOp_ArmZoneAt(e.origin) == 2, "client sees possible B5");
 inside[3] = 1; SV_TimerMapTeleport(e); SV_TimerFrame(e);
 check(e.run_leg_zone == 3 && events == 1 && kept == 0 && WarpOp_ArmZoneAt(e.origin) == 3, "owned stage");
 inside[3] = 0; inside[4] = 1; SV_TimerMapTeleport(e); SV_TimerFrame(e);
 check(events == 2 && kept == 0, "owned END");
 inside[4] = 0; SV_TimerMapTeleport(e); e.run_t_placed = 1; SV_TimerFrame(e);
 check(e.run_t_state == TS_ARMED && e.run_t_track == 5 && e.run_leg_track == 5 && e.run_t_armzone == 2, "portal B4 to B5");
 check(kept == 1 && oldtrack == 4 && discarded == 2 && e.run_t_ticks == 0 && e.run_st_seg == -1, "abandoned old clock");
 check(e.run_t_dirty && e.run_t_hopped && !e.run_t_rested, "placed and fast remain practice");
 inside[0] = 1; SV_TimerFrame(e);
 check(e.run_t_track == 5 && e.run_leg_track == 5 && discarded == 2, "shared start keeps selection");
 e.run_t_flags = TF_SEGMENT; e.run_t_azone = 0; SV_TimerFrame(e);
 check(e.run_t_track == 5 && e.run_t_flags == TF_SEGMENT && discarded == 2, "loaded overlap no fresh arm");
 inside[0] = inside[2] = 0; SV_TimerFrame(e);
 inside[3] = 1; SV_TimerMapTeleport(e); SV_TimerFrame(e);
 check(e.run_t_track == 5 && e.run_leg_zone == 2 && kept == 1, "foreign stage ignored");
 inside[3] = 0;
 inside[0] = 1; e.velocity = '0 0 0'; SV_TimerFrame(e);
 check(e.run_t_track == 5 && starts == 2, "airborne not standing");
 e.flags = FL_ONGROUND; e.run_basevel = '900 0 0'; SV_TimerFrame(e);
 check(e.run_t_track == 5, "fast carrier");
 e.run_basevel = '0 0 0'; e.rec_sl_hold = 1; SV_TimerFrame(e);
 check(e.run_t_track == 5 && kept == 1, "held");
 e.rec_sl_hold = 0; e.movetype = MOVETYPE_NOCLIP; SV_TimerMapTeleport(e); SV_TimerFrame(e);
 check(e.run_t_track == 5 && kept == 1, "noclip");
 e.movetype = MOVETYPE_WALK; cheat = 1; SV_TimerFrame(e);
 check(e.run_t_track == 0 && e.run_leg_zone == 0 && e.run_t_state == TS_ARMED && kept == 2 && e.run_t_cheat, "stop in main");
 inside[0] = 0; SV_TimerFrame(e); inside[1] = 1; run_t_bhopjump = 1; SV_TimerFrame(e);
 check(e.run_t_track == 0 && e.run_t_state == TS_RUNNING && e.run_t_azone == 1 && kept == 2, "bhop deferred");
 launch = 1; SV_TimerFrame(e);
 check(e.run_t_track == 4 && e.run_t_state == TS_RUNNING && kept == 3 && starts == 4, "bhop committed");
 launch = -1; run_t_bhopjump = 0; inside[1] = 0; SV_TimerFrame(e);
 e.run_t_ticks = 321; inside[1] = 1; SV_TimerFrame(e);
 check(e.run_t_state == TS_ARMED && e.run_t_stopat == 321 && kept == 4, "same-course stopped clock");
 print("complete\\n");
};
'''


def main():
    qcc, vm = (Path(p).resolve(strict=True) for p in sys.argv[1:])
    timer = (ROOT / 'src/server/sv_timer.qc').read_text()
    code = ''.join(body(timer, name) for name in (
        'SV_TimerMapTeleport', 'SV_TimerStopFrame', 'SV_TimerStopAt', 'SV_TimerSlowGround', 'SV_TimerFast', 'SV_ZoneOwnArm', 'SV_TimerCourseStart',
        'SV_TimerArm', 'SV_TimerTryArm', 'SV_ZoneScanF', 'SV_ZoneScan', 'SV_TimerFrame'))
    code += body((ROOT / 'src/client/cl_warpop.qc').read_text(), 'WarpOp_ArmZoneAt')
    code = re.sub(r'/\*.*?\*/|//[^\n]*', '', code, flags=re.S)
    fields = set(re.findall(r'\be\.(\w+)', code)) - set(re.findall(r'\w+', PRE.split('float zone_count')[0]))
    fields = {f for f in fields if not f.endswith(('_x', '_y', '_z'))}
    stubs = '''SV_BankWatch SV_BhopRestOn SV_RecCopyStep SV_RecPad SV_RecPut SV_RequiredCollect
        SV_RequiredRow SV_StageFail SV_StagePruneDue SV_StageStart SV_StageZone SV_TimerBoundaryAllowed
        SV_TimerCheckpoint SV_TimerFreezeFrame SV_TimerGhostLeft SV_TimerHandArm SV_TimerNotFast
        SV_TimerPacketLag SV_TimerRecFrame SV_TimerRestamp SV_TimerTicks SV_TimerVoid
        SV_TimerWarped SV_WatchViewing cvar dprint sprint SV_BankGravityBind SV_BankGravityResetClear
        SV_TimerArriveSlow SV_TimerBackInBox SV_TimerReturnFinish FS_LegOf PG_Live SV_BankNewAttempt
        SV_CheatsOn SV_ClockSec SV_InevUnrec SV_LapseForget SV_MapStateReset SV_PBGet SV_TimerClearSplits SV_TrackSegs
        Zone_FBit SV_ZoneFilterMask SV_ZoneFilterNote SV_ZoneFilterSnap'''
    fixture = '.float ' + ', '.join(sorted(fields)) + ';\n' + PRE
    fixture += ''.join(f'#define {name} zero\n' for name in stubs.split()) + code + CASES
    (ROOT / 'rig').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / 'rig') as folder:
        work = Path(folder)
        (work / 'progs.src').write_text('progs.dat\ntest.qc\n')
        (work / 'test.qc').write_text(fixture)
        subprocess.run([qcc, '-srcfile', 'progs.src'], cwd=work, check=True)
        output = subprocess.check_output([vm, 'progs.dat'], cwd=work, text=True)
        print(output, end='')
        if 'FAIL' in output or 'complete' not in output or output.count('PASS ') != CASES.count('check('):
            raise SystemExit(1)


if __name__ == '__main__':
    main()
