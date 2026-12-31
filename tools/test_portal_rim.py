#!/usr/bin/env python3
"""Traces at the rim of a gun portal on a wall: the engine's own code over the brush world of test_portal_carveexit.py.

A player in such a portal leans into the wall behind it. Falling or strafing past the rim must put him back in front of
the wall if there is room for his whole box and leave him where he is if not; a look at the floor must never move him.
Practice portals have a floor, sides and a lid at the opening instead, which stop him. Runs with all movement numbers this
engine plays, standing and crouched.
"""
import argparse
from pathlib import Path
import subprocess
from test_portals import PREFIX, function
from test_portal_carveexit import TYPES, compiler, door_front, settings

WORLD = r'''
static float pm_carveexit_frac=-1;
static vec3_t pm_carveexit_dir;
static int pm_carveexit_depth, landings, blocked;
static qboolean pm_jambheld;
static int native(model_t *m,int hull,void *fs,void *axis,vec3_t a,vec3_t b,vec3_t mn,vec3_t mx,int cap,unsigned mask,trace_t *t){
 (void)hull;(void)axis;(void)cap;(void)mask;
 return PM_TransformedHullCheck(m,fs,a,b,mn,mx,t,0,0,1);
}
static qboolean Room(vec3_t pos,qboolean ignoreportals);
// The engine's question for room, counted, and with blocked always answered no: something else stands there.
qboolean PM_TestPlayerPosition(vec3_t b,qboolean full){
 landings++;assert(full && fabsf(b[1]-16.125f)<.001f);
 return !blocked && Room(b,full);
}
'''

TEST = r'''
int main(void){
 physent_t *p=&pmove.physents[1];int cases=0;
 movevars.physicsmode=PHYSMODE_SOURCE;movevars.standheight=62;
 pmove.numphysent=2;pmove.skipent=-1;pmove.physents[0].model=&worldmodel;
 worldmodel.funcs.NativeTrace=native;
 p->isportal=PM_PORTAL_CONTACT;p->portalhalf[0]=40;p->portalhalf[1]=56;p->angles[1]=90;
 p->portaltransform[1][1]=1;pmove.player_mins[0]=pmove.player_mins[1]=-16;
 pmove.player_maxs[0]=pmove.player_maxs[1]=16;
 hsn[0][1]=1;hsd[0]=0; // backing wall, y <= 0
 for(int version=PMSRC_OLDMOVER+1;version<=PMSRC_VERSION;version++)for(int height=45;height<=62;height+=17)for(int arm=0;arm<=14;arm++){
  qboolean contact;trace_t t;vec3_t start={7.71f,3.615f,-65.71f},vel={0,0,-6},end;
  movevars.sourceversion=version;pmove.player_maxs[2]=height;landings=0;blocked=arm==1;nhs=1;
  memset(hsn[1],0,sizeof(hsn[1]));
  p->portalshelf=arm>=11;
  if(arm==2){nhs++;hsn[1][1]=-1;hsd[1]=-25;} // escape sweep blocked
  if(arm==3)start[2]=-31; // ordinary fall inside the aperture
  if(arm==4)start[2]=-80; // already outside, no wall bypass
  if(arm==5 || arm==6){ // diagonal: clears before the rim, or transfers first
   start[0]=25;start[2]=-31;vel[0]=80;vel[1]=arm==5?1200:-1200;vel[2]=0;
  }
  if(arm==7 || arm==8){ // same floor: stops a downward probe but not a strafe
   start[0]=18.5f;start[2]=-56;nhs++;hsn[1][1]=0;hsn[1][2]=1;hsd[1]=-56.03125f;
   vel[0]=arm==7?200:0;vel[2]=arm==7?0:-200;
  }
  if(arm==10){start[0]=25;start[2]=-31;vel[0]=200;vel[2]=0;}
  if(arm==11)start[2]=-63.97f;
  if(arm==12 || arm==13){start[0]=arm==12?25:-25;start[2]=-31;vel[0]=arm==12?200:-200;vel[2]=0;}
  if(arm==14){start[2]=-31;vel[1]=-1200;vel[2]=0;}
  VectorMA(start,.015f,vel,end);
  t=PM_PlayerTraceWithContact(start,end,1,arm==9?NULL:&contact);
  if(arm==0 || arm==7 || arm==10){
   assert(!t.startsolid && t.fraction==1 && fabsf(t.endpos[1]-16.125f)<.001f);
   assert(fabsf(t.endpos[0]-start[0])<.001f && t.endpos[2]==start[2]);
  }else if(arm==3 || arm==5){
   assert(!t.startsolid && t.fraction==1 && !memcmp(t.endpos,end,sizeof(end)));
  }else if(arm==6 || arm==14){assert(t.entnum==1 && t.fraction>0 && t.fraction<1);}
  else if(arm>=11){
   assert(!t.startsolid && !t.allsolid && t.fraction<1 && t.entnum==0);
   assert(t.endpos[1]==start[1]);
   if(arm==11)assert(t.plane.normal[2]==1);
   else assert(fabsf(t.plane.normal[0]-(arm==12?-1:1))<.001f);
  }
  else if(arm==8){assert(t.fraction<1 && !t.startsolid && t.plane.normal[2]==1);}
  else assert(t.startsolid && t.fraction==0);
  assert(landings==(arm==0 || arm==1 || arm==7 || arm==10));cases++;
 }
 // Walk-in height, return through either corner, and stop on the same
 // floor and roof at every lateral offset. No world floor behind this wall.
 for(int height=45;height<=62;height+=17)for(int x=-25;x<=25;x+=5){
  vec3_t a={x,4,-63.96875f},b={x,4,-69};qboolean contact=0;trace_t t;
  nhs=1;p->portalshelf=1;pmove.player_maxs[2]=height;
  t=PM_PlayerTrace(a,b,1);assert(t.plane.normal[2]==1 && fabsf(t.endpos[2]+64)<.001f);cases++;
  b[2]=a[2];b[1]=-2;t=PM_PlayerTraceWithContact(a,b,1,&contact);
  assert(t.entnum==1 && contact && t.endpos[2]==a[2]);cases++;
  b[1]=4;b[2]=80;t=PM_PlayerTrace(a,b,1);
  assert(t.plane.normal[2]==-1 && fabsf(t.endpos[2]+height-64)<.001f);cases++;
 }
 printf("PASS %d gun rim traces including floor strafe, fast diagonals and blocked exit\n",cases);return 0;
}
'''


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--engine', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--cc', default='C:/msys64/ucrt64/bin/gcc.exe')
    args = ap.parse_args()
    src = args.engine / 'engine/common'
    trace = (src/'pmovetst.c').read_text()
    code = PREFIX + settings(src) + TYPES + WORLD
    for sig in ['void QDECL VectorAngles(', 'void QDECL AngleVectors (']:
        code += function((src/'mathlib.c').read_text(), sig)
    code += function(trace, 'void PM_PortalAxes(') + door_front(trace)
    for sig in ['static void PM_PortalCSG(', 'static qboolean PM_WorldOnlyCarve(',
                'static trace_t PM_CarveExitRest(',
                'static void PM_ContactWallAperture(', 'static float PM_ContactBoxHeight(',
                'static float PM_ContactWallInset(',
                'static qboolean PM_ContactWallHull(', 'static qboolean PM_ContactWallTrace(',
                'static qboolean PM_ContactPortalHit (', 'static trace_t PM_TraceHullInternal(',
                'trace_t PM_PlayerTraceWithContact (vec3_t start',
                'trace_t PM_PlayerTrace (vec3_t start']:
        code += function(trace, sig)
    code += function(trace, 'qboolean PM_TestPlayerPosition (').replace('qboolean PM_TestPlayerPosition (', 'static qboolean Room (')
    args.out.mkdir(parents=True, exist_ok=True)
    c = args.out / 'rim.c'
    exe = args.out / 'rim.exe'
    c.write_text(code + TEST)
    subprocess.run([compiler(args.cc), '-std=gnu11', '-O2', '-Wall', '-Werror', '-Wno-misleading-indentation',
                    str(c), '-lm', '-o', str(exe)], check=True)
    subprocess.run([str(exe)], check=True)


if __name__ == '__main__':
    main()
