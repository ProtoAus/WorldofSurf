#!/usr/bin/env python3
"""P3039: run src/shared/sh_xmasseason.qc's Christmas date rule in qclib qcvm.

Pass paths to fteqcc and qcvm. The clock, the cvar and the two string functions
this small VM lacks are stand-ins.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PRE = '''
#pragma target fte
void end_sys_fields;
void(...) print = #1;
float(string s) stof = #9;
const float TRUE=1, FALSE=0;
string t_ym, t_md, t_fake;
float(string name) cvar_type = { return 1; };
string(string name) cvar_string = { return t_fake; };
string(float local_time, string fmt) strftime = { return (fmt == "%Y%m") ? t_ym : t_md; };
'''
# year and month, month and day, r_christmas_date, in season
CASES = [('202612', '1229', '', 0), ('202612', '1231', '', 0), ('202701', '0105', '', 0), ('202707', '0715', '', 0),
         ('202711', '1130', '', 0), ('202712', '1201', '', 1), ('202801', '0108', '', 1), ('202801', '0109', '', 0),
         ('202612', '1229', '1222', 1), ('202712', '1225', '0315', 0), ('202612', '1229', '12', 0)]

if __name__ == '__main__':
    compiler, vm = (Path(p).resolve(strict=True) for p in sys.argv[1:])
    days = sorted({c[1] for c in CASES} | {c[2] for c in CASES if c[2]})
    cut = 'float(string s) strlen =\n{\n' + ''.join(f'    if (s == "{d}") return {len(d)};\n' for d in days) + '    return 0;\n};\n'
    cut += 'string(string s, float start, float len) substring =\n{\n' + ''.join(
        f'    if (s == "{d}") return start ? "{d[2:4]}" : "{d[:2]}";\n' for d in days) + '    return "";\n};\n'
    main = 'void() main =\n{\n'
    for i, (ym, md, fake, want) in enumerate(CASES):
        main += (f'    t_ym = "{ym}"; t_md = "{md}"; t_fake = "{fake}";\n'
                 f'    if (Xmas_InSeason() == {want}) print("PASS {i}\\n"); else print("FAIL {ym} {md} fake [{fake}] wanted {want}\\n");\n')
    with tempfile.TemporaryDirectory() as directory:
        path = Path(directory)
        (path / 'progs.src').write_text('progs.dat\ntest.qc\n')
        (path / 'test.qc').write_text(PRE + cut + (ROOT / 'src/shared/sh_xmasseason.qc').read_text() + main + '};\n')
        subprocess.run([compiler, '-srcfile', 'progs.src'], cwd=path, check=True, stdout=subprocess.DEVNULL)
        output = subprocess.check_output([vm, 'progs.dat'], cwd=path, text=True)
    print(output, end='')
    raise SystemExit('FAIL' in output or output.count('PASS ') != len(CASES))
