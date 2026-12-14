#!/usr/bin/env python3
"""Run the recording clock in qcvm, beside a naive float accumulation control."""
from pathlib import Path
import subprocess
import sys
import tempfile

from test_timer_course import body, ROOT

PRE = '''
void(...) print = #1;
float rec_wt_time, rec_wt_subframe, rec_wt_vt0, rec_wt_vt1, ui_anch_replay, ui_anch_stamp;
float rec_wt_ccur, rec_wt_snc, rec_wt_dkc, rec_wt_vkc, rec_wt_vj, rec_wt_evshown;
float rec_wt_evfin, rec_wt_sqshown, rec_wt_bdshown, rec_wt_seekid;
void(float t) HUD_AnchorBack = {};
'''
CASES = '''
void(float t, float fps, float expectloss) probe =
{
    local float i, naive, dt, err, previous;
    previous = rec_wt_seekid;
    rec_wt_subframe = 0.2;
    Watch_Seek(t);
    if (rec_wt_seekid == previous) print("FAIL continuous effect across seek\\n");
    if (rec_wt_subframe != 0) print("FAIL seek reset\\n");
    naive = t;
    dt = 1 / fps;
    for (i = 0; i < fps; i += 1)
    {
        naive += dt;
        Watch_VideoStep(dt);
    }
    if (rec_wt_seekid != previous + 1) print("FAIL cut during playback\\n");
    if (expectloss && naive >= t + 0.95) print("FAIL control did not lose time\\n");
    err = rec_wt_time - (t + 1);
    if (err > 0.0005 || err < -0.0005) print("FAIL drift\\n");
    else print("PASS video second\\n");
};
void() main =
{
    rec_wt_vt0 = -4; rec_wt_vt1 = 13000;
    probe(-3, 30, 0);
    probe(1500, 960, 0);
    probe(2950, 3840, 1);
    probe(2950, 7680, 0);
    probe(11000, 3840, 1);
};
'''

if __name__ == '__main__':
    compiler, vm = (Path(p).resolve(strict=True) for p in sys.argv[1:])
    watch = (ROOT / 'src/client/cl_watch.qc').read_text()
    fixture = PRE + body(watch, 'Watch_Seek') + body(watch, 'Watch_VideoStep') + CASES
    (ROOT / 'rig').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / 'rig') as d:
        path = Path(d)
        (path / 'progs.src').write_text('progs.dat\ntest.qc\n')
        (path / 'test.qc').write_text(fixture)
        subprocess.run([compiler, '-srcfile', 'progs.src'], cwd=path, check=True)
        output = subprocess.check_output([vm, 'progs.dat'], cwd=path, text=True)
        print(output, end='')
        if 'FAIL' in output or output.count('PASS video second') != 5:
            raise SystemExit(1)
