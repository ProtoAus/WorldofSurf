#!/usr/bin/env python3
"""Compare the sparse sprite fades to the old full scan in qclib: fteqcc qcvm."""
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

PRE = r'''
void(...) print = #1;
#define TRUE 1
#define FALSE 0
float spr_glare[SPR_MAX], spr_gvis[SPR_MAX], spr_gtraced[SPR_MAX];
float reference[SPR_MAX], seen[SPR_MAX];
float slots[SPR_MAX], flags[SPR_MAX];
float *spr_fades;
float *spr_fading;
float spr_nfade, checks, failures;
'''

CASES = r'''
void(float i, float value) visit =
{
    spr_gtraced[i] = spr_gtraced[i] + 1;
    Sprite_GlareAnswer(i, value);
    if (spr_gvis[i] != value) failures = failures + 1;
};

void(float step) tick =
{
    local float i, j, target;
    Sprite_FadeGlare(step);
    for (j = 0; j < spr_nfade; j = j + 1)
    {
        i = spr_fades[j];
        if (seen[i]) failures = failures + 1;
        seen[i] = 1;
    }
    for (i = 0; i < SPR_MAX; i = i + 1)
    {
        target = (spr_gtraced[i] && spr_gvis[i] > 0) ? spr_gvis[i] : 0;
        if (reference[i] < target)
        {
            reference[i] = reference[i] + step;
            if (reference[i] > target) reference[i] = target;
        }
        else if (reference[i] > target)
        {
            reference[i] = reference[i] - step;
            if (reference[i] < target) reference[i] = target;
        }
        if (spr_glare[i] != reference[i] || seen[i] != spr_fading[i] || seen[i] != (reference[i] != target))
            failures = failures + 1;
        seen[i] = 0;
        checks = checks + 1;
    }
};

void() main =
{
    local float i, j;
    spr_fades = &slots[0];
    spr_fading = &flags[0];
    tick(0.05);
    for (i = 0; i < SPR_MAX; i = i + 1) visit(i, 1);
    tick(0); // paused, full list
    tick(0.12);
    if (spr_nfade != SPR_MAX || spr_glare[0] != 0.12) failures = failures + 1;
    for (i = 0; i < SPR_MAX; i = i + 2) visit(i, 0);
    tick(0.13); // compact, moving entries across settled ones
    if (spr_nfade != SPR_MAX / 2) failures = failures + 1;
    visit(11, 0.8); visit(11, 0.2); visit(11, 1);
    visit(12, 0.6);
    tick(0.03);
    // Reuse two active slots: one untraced, one immediately visible again.
    for (i = 11; i <= 12; i = i + 1)
        spr_gtraced[i] = spr_glare[i] = spr_gvis[i] = reference[i] = 0;
    visit(12, 0.4);
    tick(0.01);
    tick(0.02); // hidden or time cap: no answer, previous fade must continue
    tick(2);
    if (spr_nfade || spr_glare[12] != 0.4) failures = failures + 1;
    for (j = 0; j < 16; j = j + 1)
    {
        for (i = j; i < SPR_MAX; i = i + 17)
            visit(i, (j & 3) * 0.2);
        tick(0.037);
    }
    // Jump: stale answers don't ramp until the slot has a real answer again.
    spr_nfade = 0;
    for (i = 0; i < SPR_MAX; i = i + 1)
    {
        spr_fading[i] = spr_glare[i] = reference[i] = 0;
        if (spr_gtraced[i]) spr_gvis[i] = -1;
    }
    visit(0, 0); visit(SPR_MAX - 1, 1);
    tick(0.08);
    if (spr_nfade != 1 || spr_glare[SPR_MAX - 1] != 0.08) failures = failures + 1;
    if (failures || checks != 25 * SPR_MAX) print("FAIL glare fades\n");
    else print("PASS glare fades\n");
};
'''


def main(compiler, vm):
    src = (ROOT / 'src/client/cl_sprites.qc').read_text()
    limit = re.search(r'^#define SPR_MAX\s+\d+', src, re.M).group()
    funcs = src[src.index('void(float i, float answer) Sprite_GlareAnswer ='):
                src.index('void() Sprite_Glare =')]
    with tempfile.TemporaryDirectory() as tmp:
        p = Path(tmp)
        (p / 'fades.qc').write_text(limit + '\n' + PRE + funcs + CASES)
        (p / 'progs.src').write_text('progs.dat\nfades.qc\n')
        subprocess.run([str(Path(compiler).resolve()), '-Tfte', '-O2'], cwd=p, check=True)
        out = subprocess.check_output([str(Path(vm).resolve()), 'progs.dat'], cwd=p, text=True)
        if out.count('PASS glare fades') != 1 or 'FAIL' in out:
            raise SystemExit(out)
        print('PASS: sparse and full glare fades agree, 25 frames at slot capacity')


if __name__ == '__main__':
    main(*sys.argv[1:])
