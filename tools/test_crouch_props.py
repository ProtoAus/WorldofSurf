#!/usr/bin/env python3
"""Letting go of duck near a prop made of triangles (engine Patch 3065): the engine's own movement and recorder code.

1. The movement's own test, built from the engine's files: whoever lets go of duck is never put into a prop.
2. Controls: without the new check, and with the setting off, the same test has to fail. An engine from before the patch
   fails here too.
3. The settings a recording carries: "crouchroom=1" comes last and only where it is on, no other word of the line changes,
   a line without it counts as off, nothing demands it, and the checksum of a save does not depend on it.
"""
import argparse
from pathlib import Path
import subprocess
from test_portals import function
from test_portal_carveexit import compiler

PIN = r'''
#include <assert.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef int qboolean;
#define true 1
#define false 0
#define PHYSMODE_SOURCE 1
static int Q_snprintfz(char *d, size_t n, const char *f, ...){
 va_list a;int r;va_start(a,f);r=vsnprintf(d,n,f,a);va_end(a);return r<0||(size_t)r>=n;
}
'''

PINTEST = r'''
int main(void){
 float v[SV_PMPIN_COUNT],w[SV_PMPIN_COUNT];char off[4096],on[4096],want[4200];int number,i,lines=0;
 assert(!strcmp(sv_pmpin_names[SV_PMPIN_CROUCHROOM],"crouchroom")&&SV_PMPIN_CROUCHROOM==SV_PMPIN_COUNT-1);
 for(number=PMSRC_NEWBHOP;number<=PMSRC_VERSION;number++,lines++){
  for(i=0;i<SV_PMPIN_COUNT;i++)v[i]=i*0.37f;
  v[0]=number;v[1]=PHYSMODE_SOURCE;v[SV_PMPIN_WALKKEY]=0.789473684f;
  v[SV_PMPIN_CROUCHROOM]=0;assert(SV_PMPinText(v,off,sizeof(off)));
  assert(!strstr(off,"crouchroom")&&!strstr(off,"walkkeyspeed")==(number!=PMSRC_NEWAHOP));
  unsigned saved=SV_PMSnapshotPin(v);
  v[SV_PMPIN_CROUCHROOM]=1;assert(SV_PMPinText(v,on,sizeof(on)));
  snprintf(want,sizeof(want),"%s crouchroom=1",off);assert(!strcmp(on,want));
  assert(saved==SV_PMSnapshotPin(v));
  // too small a buffer gives nothing, not half a line
  assert(SV_PMPinText(v,want,strlen(on)+1)==strlen(on)&&!SV_PMPinText(v,want,strlen(on))&&!*want);
  // read back over other values: a line without the name is an old one
  for(i=0;i<2;i++){
   memcpy(w,v,sizeof(w));w[SV_PMPIN_CROUCHROOM]=!i;
   assert(SV_PMPinParse(i?on:off,w)==SV_PMPinNames(v)&&w[SV_PMPIN_CROUCHROOM]==i);
   assert(SV_PMPinNamesBelow(i?on:off,SV_PMPinNames(v))==SV_PMPinNames(v));
   w[SV_PMPIN_CROUCHROOM]=v[SV_PMPIN_CROUCHROOM];assert(!memcmp(v,w,sizeof(v)));
  }
 }
 printf("pin: %d numbers, the old line unchanged and the new name last\n",lines);return 0;
}
'''


def mover(cc, src, out, name, crouch=None, test=None):
    """Builds the movement's own test, with other text for one of its files, and runs it. Returns the lines about Patch 3065."""
    files = {p.name: p.read_text() for p in sorted(src.glob('mover_*.c'))}
    files['pm_mover_test.c'] = test or (src/'pm_mover_test.c').read_text()
    files['mover_crouch.c'] = crouch or files['mover_crouch.c']
    d = out / name
    d.mkdir(parents=True, exist_ok=True)
    for f, text in files.items():
        (d/f).write_text(text)
    subprocess.run([compiler(cc), '-std=gnu11', '-O2', '-DMOVER_STANDALONE', '-I', str(src), *[str(d/f) for f in files],
                    '-lm', '-o', str(d/'mover.exe')], check=True)
    r = subprocess.run([str(d/'mover.exe')], capture_output=True, text=True)
    lines = [x.strip() for x in r.stdout.splitlines() if 'P3065' in x]
    return r.returncode, lines, [x for x in r.stdout.splitlines() if 'FAIL' in x and 'P3065' not in x]


def once(text, old, new):
    assert text.count(old) == 1, old
    return text.replace(old, new)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--engine', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--cc', default='C:/msys64/ucrt64/bin/gcc.exe')
    args = ap.parse_args()
    src, server = args.engine/'engine/common', args.engine/'engine/server'
    crouch, test = (src/'mover_crouch.c').read_text(), (src/'pm_mover_test.c').read_text()
    if 'crouch_sees_props' not in crouch:
        raise SystemExit('FAIL: this engine does not have Patch 3065: letting go of duck can put a player into a prop')

    rc, lines, others = mover(args.cc, src, args.out, 'as_it_is')
    if rc or len(lines) != 5 or others:
        raise SystemExit('FAIL:\n' + '\n'.join(lines + others))
    print('\n'.join('PASS ' + x.replace('^2ok^7', '').strip() for x in lines))

    controls = {
        'no check': (once(crouch, 'if (!r->crouch_sees_props)', 'if (1)'), test),
        'setting off': (crouch, once(test, 'rules.crouch_sees_props = sees;', 'rules.crouch_sees_props = 0;')),
    }
    for name, (c, t) in controls.items():
        rc, lines, others = mover(args.cc, src, args.out, name.replace(' ', '_'), c, t)
        bad = sum('FAIL' in x for x in lines)
        assert rc and bad == 4 and not others, (name, rc, lines, others)
        print('PASS control, %s: %d of 5 fail' % (name, bad))

    user, head, move = (server/'sv_user.c').read_text(), (server/'server.h').read_text(), (src/'pmove.h').read_text()
    code = PIN + ''.join(x + '\n' for x in head.splitlines() if x.startswith('#define SV_PMPIN_'))
    code += ''.join(x + '\n' for x in move.splitlines() if x.startswith('#define PMSRC_'))
    i = user.index('const char *sv_pmpin_names[SV_PMPIN_COUNT]')
    code += user[i:user.index('};', i) + 3]
    for sig in ('int SV_PMPinNames(', 'static size_t SV_PMTokens(', 'size_t SV_PMPinText(', 'int SV_PMPinParse(',
                'int SV_PMPinNamesBelow('):
        code += function(user, sig)
    code += function((server/'sv_pm_snapshot.inc').read_text(), 'unsigned int SV_PMSnapshotPin(')
    c, exe = args.out/'pin.c', args.out/'pin.exe'
    c.write_text(code + PINTEST)
    subprocess.run([compiler(args.cc), '-std=gnu11', '-O2', '-Wall', '-Werror', str(c), '-o', str(exe)], check=True)
    print('PASS ' + subprocess.run([str(exe)], check=True, capture_output=True, text=True).stdout.strip())


if __name__ == '__main__':
    main()
