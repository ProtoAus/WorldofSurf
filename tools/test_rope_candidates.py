#!/usr/bin/env python3
"""Run the real CSQC rope walk in FTE's standalone qcvm with a synthetic camera.

Pass the paths to fteqcc and engine/qclib/qcvm. No server, maps or GPU needed.
"""
import argparse
from pathlib import Path
import re
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('compiler', type=Path)
    parser.add_argument('qcvm', type=Path)
    args = parser.parse_args()
    src = (Path(__file__).resolve().parents[1] / 'src/client/cl_ropes.qc').read_text()
    assert 'ropes_limit = 0;' in src[src.index('void() Ropes_LoadForMap'):src.index('while (ropes_head)')]
    helper = re.search(r'(?ms)^void\(vector eye, float maxd\) Ropes_Near =\n\{.*?^\};', src)[0]
    # Retain the engine's system field layout, but use qclib/test.c's builtin numbers.
    defs = (Path(__file__).resolve().parents[1] / 'src/defs/sv_defs.qc').read_text()
    fixture = defs[defs.index('entity self;'):defs.index('void end_sys_fields;')] + r'''
void end_sys_fields;
void() StartFrame = {};
void() PlayerPreThink = {};
void() PlayerPostThink = {};
void() ClientKill = {};
void() ClientConnect = {};
void() PutClientInServer = {};
void() ClientDisconnect = {};
void() SetNewParms = {};
void() SetChangeParms = {};
void(string fmt, ...) printf = #23;
entity() spawn = #3;
float(vector v) vlen = #7;
.entity rope_next, rope_near;
.vector rope_mid;
.float rope_rad;
entity ropes_head, ropes_near;
vector ropes_eye;
float ropes_limit, checks, skipped, failures;
''' + helper + r'''
void(vector eye, float limit) Compare =
{
    local entity e, next;
    local float n;
    Ropes_Near(eye, limit);
    next = ropes_near;
    for (e = ropes_head; e; e = e.rope_next)
    {
        n = n + 1;
        if (n > 8) { failures = failures + 1; return; }
        if (e == next)
            next = next.rope_near;
        else
        {
            skipped = skipped + 1;
            if (vlen(e.rope_mid - eye) <= limit + e.rope_rad)
                failures = failures + 1;
        }
    }
    if (next || n != 8) failures = failures + 1;
    checks = checks + n;
};
void() main =
{
    local float i, j;
    local entity e;
    for (i = 0; i < 8; i = i + 1)
    {
        e = spawn();
        e.rope_mid = [i * 1024, 0, 0];
        e.rope_rad = i * 128;
        e.rope_next = ropes_head;
        ropes_head = e;
    }
    Compare('0 0 0', 384);
    Compare('512 0 0', 384); // row 1 exactly enters at the movement limit
    if (ropes_eye != '0 0 0') failures = failures + 1;
    Compare('513 0 0', 384);
    if (ropes_eye != '513 0 0') failures = failures + 1;
    Compare('513 0 0', 8192);
    Compare('-10000 0 0', 1);
    if (ropes_near) failures = failures + 1;
    // Rebuild at same position and distance after a map clears the list.
    ropes_head.rope_mid = '-10000 0 0';
    ropes_limit = 0;
    Compare('-10000 0 0', 1);
    for (i = 0; i < 20; i = i + 1)
    for (j = -20; j < 120; j = j + 1)
        Compare([j * 83, i * 20, 0], 256 + 65 * i);
    printf("rope candidates: %g checks, %g skipped, %g failures\n", checks, skipped, failures);
};
'''
    with tempfile.TemporaryDirectory() as work:
        tmp = Path(work)
        (tmp / 'progs.src').write_text('progs.dat\ntest.qc\n')
        (tmp / 'test.qc').write_text(fixture)
        result = subprocess.run([args.compiler.resolve(), '-srcfile', 'progs.src'], cwd=tmp,
                                text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=20)
        assert not result.returncode and 'Done. 0 warnings' in result.stdout, result.stdout
        result = subprocess.run([args.qcvm.resolve(), 'progs.dat'], cwd=tmp, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=20)
        assert not result.returncode, result.stdout
        assert re.search(r'rope candidates: 22448 checks, [1-9]\d+ skipped, 0 failures', result.stdout), result.stdout
        print(result.stdout.strip())


if __name__ == '__main__':
    main()
