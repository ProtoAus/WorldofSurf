#!/usr/bin/env python3
"""World-load seasonal fallback fog vs the desired state. Args: fteqcc qcvm.

Use the actual CSQC_WorldLoaded calls between the sprite and fog loaders. The
clock, cvars, decoded controller and localcmd sink are probes. This doesn't
prove the engine applied the command in time; check -mapreadytrace as well.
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
entity() spawn = #3;
string(...) strcat = #10;
float(string a, string b) strcmp = #11;
const float TRUE=1, FALSE=0;
.float fog_on, fog_maxdens, fog_start, fog_end;
.vector fog_colour;
entity ctl, vbsp_fog_active;
vector vbsp_fog_emitted;
float xmas_on, xmas_season, season, mode, enabled, density, amount, cmds;
string got;
void() Xmas_Date = { xmas_season = season; };
float(float lo, float x, float hi) bound = { return x < lo ? lo : (x > hi ? hi : x); };
float(string name) cvar = {
    if (!strcmp(name, "r_christmas")) return mode;
    if (!strcmp(name, "r_xmas_fog")) return amount;
    if (!strcmp(name, "vbsp_fog")) return enabled;
    if (!strcmp(name, "vbsp_fog_distance")) return 1;
    if (!strcmp(name, "vbsp_fog_density")) return density;
    print("FAIL unexpected cvar\n"); return 0;
};
string(string k) serverkey = { return "test"; };
void(string s) localcmd = { cmds += 1; got = s; };
vector(entity c) Fog_Colour = { return c.fog_colour; };
string(string fmt, ...) sprintf = {
    if (!strcmp(fmt, "fog %g %g %g %g %g %g\n")) return "winter";
    if (!strcmp(fmt, "%s %g %g %g %g %g %g\n")) return "authored";
    print("FAIL unexpected command\n"); return "bad";
};
'''

CASES = r'''
void() Fog_LoadFromWorld = { Fog_Apply(ctl); };
void() Load = {
    @LOAD@
};
void(string want) check = {
    cmds = 0; got = "";
    Load();
    if (cmds != 1 || strcmp(got, want)) print("FAIL at load: expected ", want, " got ", got, "\n");
    // Compare to a fresh evaluation once the seasonal state is known. Not a
    // frame simulation: Fog_Frame can run before Xmas_Frame refreshes xmas_on.
    Xmas_Date(); xmas_on = Xmas_On();
    Fog_Apply(ctl);
    if (cmds != 2 || strcmp(got, want)) print("FAIL refreshed state\n");
};
void() main = {
    mode = 2; enabled = amount = season = 1; density = -1;
    check("winter");
    season = 0; check("fog 0\n");
    mode = 1; check("winter");
    mode = 0; season = 1; check("fog 0\n");
    mode = 2; ctl = spawn(); check("winter");
    ctl.fog_on = 1; ctl.fog_end = 1000; ctl.fog_maxdens = 1;
    check("authored");
    ctl.fog_end = 0; check("winter");
    ctl.fog_end = 1000; ctl.fog_maxdens = 0; check("winter");
    ctl.fog_maxdens = 1;
    density = 0; check("fog 0\n");
    density = 1; enabled = 0; check("fog 0\n");
    enabled = 1; amount = 0; check("authored");
    ctl.fog_on = 0; check("fog 0\n");
    amount = 1; cmds = 0;
    Fog_EmitOne("skyroomfog", ctl, 1);
    if (cmds != 1 || strcmp(got, "skyroomfog 0\n")) print("FAIL sky fog\n");
    print("finished world fog cases\n");
};
'''


def fixture(src):
    world = body((src / 'cl_main.qc').read_text(), 'CSQC_WorldLoaded')
    first = world.index('Sprite_LoadFromWorld();') + len('Sprite_LoadFromWorld();')
    end = world.index('Fog_EventWorld();', first)
    load = world[first:end]
    if load.count('Fog_LoadFromWorld();') != 1:
        raise ValueError('missing world fog load')
    snow = (src / 'cl_xmas.qc').read_text()
    fog = (src / 'cl_fog.qc').read_text()
    return (PRE + body((src / 'cl_winter.qc').read_text(), 'Xmas_On')
            + snow[snow.index('float() Xmas_FogState ='):snow.index('void() Xmas_GradeFrame =')]
            + ''.join(body(fog, name) for name in ('Fog_XmasNone', 'Fog_EmitOne', 'Fog_Apply'))
            + CASES.replace('@LOAD@', load))


if __name__ == '__main__':
    compiler, vm = (Path(p).resolve(strict=True) for p in sys.argv[1:])
    (ROOT / 'rig').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / 'rig') as directory:
        path = Path(directory)
        (path / 'progs.src').write_text('progs.dat\ntest.qc\n')
        (path / 'test.qc').write_text(fixture(ROOT / 'src/client'))
        subprocess.run([compiler, '-srcfile', 'progs.src'], cwd=path, check=True)
        output = subprocess.check_output([vm, 'progs.dat'], cwd=path, text=True)
        print(output, end='')
        if 'FAIL' in output or output.count('finished world fog cases') != 1:
            raise SystemExit(1)
