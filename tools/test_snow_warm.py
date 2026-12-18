#!/usr/bin/env python3
"""Run the snow warmup decisions in qclib qcvm. Args: fteqcc qcvm.

The model files, cvars, GL capability and shader registrations are probes. The
actual material names and bindings still need the P2358 in-game test.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

from test_timer_course import ROOT, body

PRE = r'''
#pragma target fte
void end_sys_fields;
void(...) print = #1;
#define XMAS_PATCHMODEL "patch.iqm"
#define FALSE 0
#define TRUE 1
float gl, mode, xmas_season, snow_v2, xmas_coverok, budget, warm, sky, indoor, ground, patch;
float model, legacy, floor_model, floor_program, reads, base_calls, rolling_calls, patch_calls;
float snow_gl, snow_vk2, xmas_on, floor_ext, xs_n, xmas_zonesig, xmas_zonecheck, rebound;
float xs_ent[2];
float() Milk_Supported = { return gl; };
float(string s) checkextension = {
    if (s != "FTESURF_SOURCE_FLOOR_SNOW") print("FAIL unexpected extension\n");
    return floor_ext;
};
void() Xmas_PatchClear = { xs_n = 0; };
void(float i) Xmas_PatchBind = { rebound += 1; };
float(string name) cvar = {
    if (name == "r_christmas") return mode;
    if (name == "r_glsl_warm") return warm;
    if (name == "r_mapready_budget") return budget;
    if (name == "r_snow") return sky;
    if (name == "r_snow_density" || name == "r_snow_alpha") return 1;
    if (name == "r_snow_indoor") return indoor;
    if (name == "r_xmas_floor") return ground;
    if (name == "r_xmas_snowpatch") return patch;
    print("FAIL unhandled cvar\n"); return 0;
};
float(string path) Snow_Exists = {
    reads += 1;
    if (path == "models/christmas/flakes.iqm") return model;
    if (path == "models/snow/flakes.iqm") return legacy;
    if (path == XMAS_PATCHMODEL) return floor_model;
    if (path == "glsl/ftesurf_snowpatch2.glsl") return floor_program;
    print("FAIL unhandled asset\n"); return 0;
};
void(string name, ...) shaderforname = {
    if (name == "ftesurf_snow") base_calls += 1;
    else if (name == "ftesurf/warm_flakes") rolling_calls += 1;
    else if (name == "ftesurf/warm_patch") patch_calls += 1;
    else print("FAIL unexpected material name\n");
};
'''

CASES = r'''
void(float base, float rolling, float floorfx) expect = {
    base_calls = rolling_calls = patch_calls = reads = 0;
    Xmas_WarmSnow();
    if (base_calls != base || rolling_calls != rolling || patch_calls != floorfx)
        print("FAIL wrong set of programs\n");
};
void() skip = {
    expect(0,0,0);
    if (reads) print("FAIL inactive asset I/O\n");
};
void() main = {
    snow_gl = xmas_season = snow_v2 = xmas_coverok = budget = warm = sky = ground = patch = 1;
    model = floor_model = floor_program = 1;
    mode = 0; skip();
    mode = 2; expect(1,1,1);
    xmas_season = 0; skip();
    mode = 1; expect(1,1,1);
    // Requested Vulkan, active GL. Legacy GL does not require the extension.
    xmas_on = xs_n = xs_ent[0] = 1;
    Xmas_Lost();
    if (!Xmas_SnowCover() || rebound != 1) print("FAIL GL restart\n");
    // Requested GL, active Vulkan. Old engine or unsupported world.
    gl = 1; snow_gl = 0; skip();
    Xmas_Lost();
    if (Xmas_SnowCover() || xs_n || rebound != 1) print("FAIL GL patch retained\n");
    floor_ext = 1; skip();
    if (!Xmas_SnowCover()) print("FAIL Vulkan world\n");
    // P2374 Vulkan knows floors but has no vertex displacement program.
    xs_n = 1; Xmas_Lost();
    if (xs_n || rebound != 1) print("FAIL floor-only Vulkan\n");
    snow_vk2 = xs_n = 1; Xmas_Lost(); skip();
    if (!xs_n || rebound != 2) print("FAIL Vulkan snow rebind\n");
    snow_vk2 = 0; Xmas_Lost();
    ground = 0; if (Xmas_SnowCover()) print("FAIL disabled\n"); ground = 1;
    xmas_coverok = 0; if (Xmas_SnowCover()) print("FAIL invented cvar\n"); xmas_coverok = 1;
    xmas_zonesig = 5; xmas_zonecheck = 100; snow_gl = 1; gl = floor_ext = 0;
    Xmas_Lost();
    if (xmas_zonesig != -1 || xmas_zonecheck || rebound != 2) print("FAIL return to GL\n");
    budget = 0; skip(); budget = 1;
    warm = 0; skip(); warm = 1;
    sky = patch = 0; skip();
    sky = 1; expect(1,1,0);
    sky = 0; patch = 1; expect(0,0,1);
    sky = indoor = 1; expect(1,0,1);
    indoor = snow_v2 = 0; expect(1,0,1); snow_v2 = 1;
    model = 0; expect(0,0,1);
    legacy = 1; expect(1,1,1);
    ground = 0; expect(1,1,0); ground = 1;
    xmas_coverok = 0; expect(1,1,0); xmas_coverok = 1;
    floor_model = 0; expect(1,1,0); floor_model = 1;
    floor_program = 0; expect(1,1,0);
    print("PASS snow warm cases ran\n");
};
'''

if __name__ == '__main__':
    compiler, vm = (Path(p).resolve(strict=True) for p in sys.argv[1:])
    src = ROOT / 'src/client'
    fixture = PRE + body((src / 'cl_winter.qc').read_text(), 'Xmas_On')
    xmas = (src / 'cl_xmas.qc').read_text()
    for name in ('Xmas_WarmSnow', 'Xmas_SnowCover', 'Xmas_Lost'):
        fixture += body(xmas, name)
    (ROOT / 'rig').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / 'rig') as directory:
        path = Path(directory)
        (path / 'progs.src').write_text('progs.dat\ntest.qc\n')
        (path / 'test.qc').write_text(fixture + CASES)
        subprocess.run([compiler, '-srcfile', 'progs.src'], cwd=path, check=True)
        output = subprocess.check_output([vm, 'progs.dat'], cwd=path, text=True)
        print(output, end='')
        if 'FAIL' in output or output.count('PASS snow warm cases ran') != 1:
            raise SystemExit(1)
