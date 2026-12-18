#!/usr/bin/env python3
"""Run the client snow stamps and mixed precipitation volumes in qclib qcvm.

Pass paths to fteqcc and qcvm. Synthetic floor texels replace traces and the
GPU. The rain/snow counters replace the two particle placement functions.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

from test_timer_course import ROOT, body

PRE = '''
#pragma target fte
void end_sys_fields;
void(...) print = #1;
float(vector v) vlen = #7;
vector(vector v) normalize = #12;
float(float x) floor = #14;
float(float x) ceil = { return -floor(-x); };
float(float x) rint = { return floor(x + 0.5); };
float(float a, float b) min = { return a < b ? a : b; };
float(float a, float b) max = { return a > b ? a : b; };
float(float a, float x, float b) bound = { return min(max(a, x), b); };
const float TRUE=1, FALSE=0, INTERP_SNAP=0;
float drag, christmas, xmas_season;
float(string name) cvar = {
    if (name == "r_xmas_drag") return drag;
    if (name == "r_christmas") return christmas;
    return 1;
};
#define XMAS_CELLS 256
#define XMAS_PN 16
#define XF_REPLAY 64
vector xf_lastl[65], xf_lastr[65], rec_wt_org, xs_org[2], xs_size[2];
float xf_seekid, xf_snap, rec_wt_seekid, rec_wt_snc, rec_wt_fit, rec_wt_ducked;
float xs_n, xs_stamps, xs_ent[2], xs_press[512], xs_marked[2], xs_dirty[2], xs_upat[2];
float cltime, xs_active[2], xs_cursor[2], xs_kind[512], xs_decayat[2];
float(float a, float b) pow = { if (b == 0) return 1; if (b == 1) return a; return 0; };
int xs_tex[512], xs_cells[512];
float() Xmas_SnowCover = { return TRUE; };
const float PR_RAIN_BUDGET=2400, PR_SNOW_MAX=500, EM_TRAIL_BURST=64, VF_ANGLES=1;
float pr_n, pr_fx, pr_rain, pr_snow, pr_rdemand, pr_rthr, pr_sacc, pr_sin, pr_nact;
float pr_type[2], pr_amt[2], pr_acc[2], pr_act[2];
vector pr_min[2], pr_max[2], pmove_vel, v_forward;
float drops, flakes, replacement;
float() Snow_ReplacementActive = { return replacement; };
vector(float field) getproperty = { return '0 0 0'; };
void(vector angles) makevectors = {};
float() random = { return 0.5; };
void(vector lo, vector hi, float top, float centre) Emit_RainDrop = { drops += 1; };
float(vector p, float volume) Emit_SnowFlake = { flakes += 1; return TRUE; };
'''

CASES = r'''
void() main =
{
    local float i;
    local int cell;
    cell = (255i << 24i) | (128i << 8i); // floor at z=0
    for (i=0; i<512; i+=1) xs_tex[i] = cell;
    xs_n = 2; xs_ent[1] = 1; xs_size[1] = '60 60 6';
    drag = rec_wt_fit = 1;
    rec_wt_org = '4 28 0'; Xmas_ReplayStamp(0); Xmas_ReplayStamp(0);
    if (xs_stamps) print("FAIL stationary\n");
    rec_wt_org_x = 28; Xmas_ReplayStamp(0);
    if (xs_stamps != 2 || !xs_marked[1] || !xs_press[358] || !xs_press[390]) print("FAIL two feet\n");
    i = xs_active[1];
    xs_dirty[1] = 0;
    Xmas_Settle(1);
    if (xs_dirty[1] || xs_active[1] != i) print("FAIL idle upload or retire\\n");
    cltime = 30;
    Xmas_Settle(1);
    if (!xs_dirty[1] || (xs_tex[358] & 255i) != (int)rint(xs_press[358] * 127.5)) print("FAIL recovery\\n");
    Xmas_NewTake();
    if (xs_active[1] || xs_marked[1] || !xs_dirty[1] || xs_dirty[0]) print("FAIL patch invalidation\n");
    for (i=0; i<512; i+=1)
        if (xs_press[i] || xs_tex[i] != cell) print("FAIL pressure reset or damaged floor\n");
    rec_wt_seekid += 1; rec_wt_org_x = 52; Xmas_ReplayStamp(0);
    rec_wt_snc += 1; rec_wt_org_x = 12; Xmas_ReplayStamp(0);
    drag = 0; rec_wt_org_x = 28; Xmas_ReplayStamp(0);
    drag = 1; rec_wt_org_x = 44; Xmas_ReplayStamp(0);
    if (xs_stamps != 2 || xs_marked[1]) print("FAIL drag across discontinuity\n");
    rec_wt_seekid += 1; rec_wt_org = '4 28 48'; Xmas_ReplayStamp(0);
    rec_wt_org_x = 36; Xmas_ReplayStamp(0);
    if (xs_marked[1]) print("FAIL airborne\n");
    rec_wt_seekid += 1; rec_wt_org = '4 28 36'; Xmas_ReplayStamp(36);
    rec_wt_org_x = 36; Xmas_ReplayStamp(36);
    if (!xs_marked[1] || xf_lastl[64].z != 0) print("FAIL centred hull\n");
    rec_wt_ducked = 1; rec_wt_org = '48 28 18'; Xmas_ReplayStamp(36);
    if (xf_lastl[64].z != 0) print("FAIL crouch\n");
    print("PASS snow cases ran\n");

    pr_n = 2; pr_fx = pr_snow = pr_rain = 1; pr_type[1] = 3;
    pr_amt[0] = 255; pr_amt[1] = 100;
    pr_min[0] = pr_min[1] = '-800 -800 -800'; pr_max[0] = pr_max[1] = '800 800 800';
    christmas = 0; xmas_season = 1; Emit_PrecipFrame('0 0 0', 0.02, Xmas_On());
    if (!drops || !flakes) print("FAIL off in season\n");
    drops = flakes = 0;
    christmas = 1; Emit_PrecipFrame('0 0 0', 0.02, Xmas_On());
    if (pr_rdemand || drops || !flakes) print("FAIL rain hidden without losing map snow\n");
    christmas = 2; xmas_season = replacement = 1; flakes = 0;
    Emit_PrecipFrame('0 0 0', 0.02, Xmas_On());
    if (drops || flakes) print("FAIL active season with replacement\n");
    xmas_season = replacement = 0; Emit_PrecipFrame('0 0 0', 0.02, Xmas_On());
    if (pr_rdemand < 2249 || !drops || !flakes) print("FAIL out of season\n");
    print("PASS precipitation cases ran\n");
};
'''

if __name__ == '__main__':
    compiler, vm = (Path(p).resolve(strict=True) for p in sys.argv[1:])
    fixture = PRE
    for module, names in [
        ('cl_winter', ['Xmas_On']),
        ('cl_xmas', ['Xmas_NewTake', 'Xmas_StampLine', 'Xmas_FootStamp', 'Xmas_ReplayStamp', 'Xmas_Settle']),
        ('cl_emit', ['Emit_PrecipIn', 'Emit_PrecipFrame']),
    ]:
        text = (ROOT / f'src/client/{module}.qc').read_text()
        fixture += ''.join(body(text, name) for name in names)
    (ROOT / 'rig').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / 'rig') as directory:
        path = Path(directory)
        (path / 'progs.src').write_text('progs.dat\ntest.qc\n')
        (path / 'test.qc').write_text(fixture + CASES)
        subprocess.run([compiler, '-srcfile', 'progs.src'], cwd=path, check=True)
        output = subprocess.check_output([vm, 'progs.dat'], cwd=path, text=True)
        print(output, end='')
        if 'FAIL' in output or output.count('PASS ') != 2:
            raise SystemExit(1)
