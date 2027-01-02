#!/usr/bin/env python3
"""Actual native linked-portal landing (Patch 756), no game/deployment/data access.

Compiles the engine's real PM_PortalTransform, PM_PlayerTracePortals and
SV_PMSrcVer with a C copy of sh_portal.qc's door transform for surf_kitsune's
portal_hub_exit -> portal_s1_entry. A walker settled on the hub floor (feet
96.03125, 1/32 above it) must arrive 1/32 above stage 1's floor (816.03125) under
mover 5; mover 4 keeps its 1/8 snap, which put the feet exactly on the sill
(816.0) and stalled the player. Two acting controls restore the snap at each
site. --out must be under an already-owned task root.
"""
import argparse
import os
from pathlib import Path
import re
import subprocess
from test_portals import PREFIX, function

TYPES = r'''
typedef struct {vec3_t normal;float dist;} plane_t;
typedef struct {float fraction;int startsolid,allsolid,entnum;vec3_t endpos;plane_t plane;} trace_t;
typedef struct {vec3_t origin,angles,portaltransform[4];float portalhalf[2],portalexitwidth;int info,isportal,nonsolid;} physent_t;
typedef struct {int camera_transform;} extvars_t;
typedef struct {extvars_t *xv;} wedict_t;
typedef struct {int unused;} pubprogfuncs_t;
typedef struct {pubprogfuncs_t *progs;struct {int *self;float *v_forward,*v_right,*v_up;} g;} world_t;
static struct {int physicsmode,sourceversion;float standheight;} movevars;
#define PMPROFILE_NONE 0
#define PMPROFILE_HL2PRE 3
#define PMPROFILE_HL2POST 4
#define PM_ProfileHL2(kind) ((kind)==PMPROFILE_HL2PRE||(kind)==PMPROFILE_HL2POST)
static int sv_profilekind;
static char pms_appliedmode[32];
static int sv_surf24, battle, sv_newmover, sv_trialmover;
static struct {int ival;} pm_physicsmode;
static struct {const char *name;} svs={"surf_test"};
static const char *battlemaps="", *bombmaps="", *lobby="";
#define MAX_QPATH 128
#define SV_BareMapName(s,n,z) snprintf(n,z,"%s",s)
#define Q_strncasecmp strncmp
#define Cvar_VariableValue(k) battle
static const char *Cvar_VariableString(const char *k){
 return !strcmp(k,"lobby_battle_maps")?battlemaps:!strcmp(k,"lobby_bomb_maps")?bombmaps:lobby;
}
static struct {vec3_t player_mins,player_maxs,portaloffset,angles,velocity,gravitydir,safeorigin;float viewheight;world_t *world;physent_t physents[2];int safeorigin_known,gunportalcrossings,numphysent;} pmove;
static struct {struct {struct {int farfixbrushes,scaledprops;} *worldmodel;} world;int linkeddoors;} sv;
static int pm_portalqc;
#define VectorLength(v) sqrtf(DotProduct(v,v))
#define VectorInterpolate(a,f,b,o) do{for(int k=0;k<3;k++)(o)[k]=(a)[k]+(f)*((b)[k]-(a)[k]);}while(0)
#define PR_CURRENT 0
#define OFS_RETURN 1
#define OFS_PARM0 4
#define OFS_PARM1 7
#define MASK_PLAYERSOLID 1
#define nanmask (255u<<23)
#define VectorCopy(a,b) memcpy((b),(a),sizeof(vec3_t))
#define VectorClear(a) memset((a),0,sizeof(vec3_t))
#define VectorAdd(a,b,o) do {int k;for(k=0;k<3;k++)(o)[k]=(a)[k]+(b)[k];}while(0)
#define VectorSubtract(a,b,o) do {int k;for(k=0;k<3;k++)(o)[k]=(a)[k]-(b)[k];}while(0)
#define max(a,b) ((a)>(b)?(a):(b))
static float globals[16];static int selfglobal;static vec3_t gfwd,grt,gup;
static pubprogfuncs_t progs;static extvars_t xv={1};static wedict_t door={&xv};
static world_t world={&progs,{&selfglobal,gfwd,grt,gup}};
#define WEDICT_NUM_UB(p,n) (&door)
#define EDICT_TO_PROG(p,e) 1
#define PR_globals(p,c) ((void*)globals)
#define G_VECTOR(o) (&((float*)pr_globals)[o])
static void Con_DPrintf(const char *f,...){(void)f;}
static void Sys_Error(const char *f,...){(void)f;abort();}
'''

# sh_portal.qc's FS_PortalRotate/FS_PortalWarp/FS_PortalTransform, in float like QC.
DOOR = r'''
static vec3_t fa,ra,ua,fb,rb,ub,oa,ob;
static void Rotate(const float *d,vec3_t o){
 float f=-DotProduct(d,fa),r=-DotProduct(d,ra),u=DotProduct(d,ua);int k;
 for(k=0;k<3;k++)o[k]=f*fb[k]+r*rb[k]+u*ub[k];
}
static void PR_ExecuteProgram(pubprogfuncs_t *p,int fn){
 float *g=globals;vec3_t f,r,u,rel,o;int k;(void)p;(void)fn;
 Rotate(gfwd,f);Rotate(grt,r);Rotate(gup,u);VectorCopy(f,gfwd);VectorCopy(r,grt);VectorCopy(u,gup);
 VectorSubtract(&g[OFS_PARM0],oa,rel);Rotate(rel,o);
 for(k=0;k<3;k++)g[OFS_RETURN+k]=ob[k]+o[k]+fb[k]*1;  // LPD_EXITNUDGE
}
static vec3_t tested;
static int blocked;
static qboolean PM_TestPlayerPosition(vec3_t pos,qboolean ignoreportals){VectorCopy(pos,tested);return !blocked || (blocked==2 && ignoreportals);}
static int traces, sidetest;
static trace_t PM_PlayerTrace(vec3_t start,vec3_t end,unsigned int mask){
 trace_t t;int k;(void)mask;memset(&t,0,sizeof(t));
 if(sidetest){
  if(!traces++){t.plane.normal[1]=1;t.fraction=0;t.entnum=0;VectorCopy(start,t.endpos);}
  else if(traces==3 && sidetest>=3){
   t.fraction=(400-start[0])/(end[0]-start[0]);t.entnum=sidetest==4?0:1;
   t.plane.normal[0]=-1;VectorInterpolate(start,t.fraction,end,t.endpos);
  }else{t.fraction=sidetest==2?.5f:1;t.entnum=t.fraction<1?0:-1;VectorInterpolate(start,t.fraction,end,t.endpos);}
  return t;
 }
 if(!traces++){t.plane.normal[1]=-1;t.fraction=(-536.25f-start[1])/(end[1]-start[1]);t.entnum=1;  // hull face meets the 0.25-deep door box
  for(k=0;k<3;k++)t.endpos[k]=start[k]+t.fraction*(end[k]-start[k]);}
 else{t.fraction=1;t.entnum=-1;VectorCopy(end,t.endpos);}
 return t;
}
'''

CONTACT_STUBS = r'''
// A linked door may never take the contact-only branches.
static trace_t PM_TurnTrace(vec3_t s,vec3_t e,const physent_t *p){(void)p;return PM_PlayerTrace(s,e,MASK_PLAYERSOLID);}
static trace_t PM_PlayerTraceWithContact(vec3_t s,vec3_t e,unsigned m,qboolean *c){if(c)*c=0;return PM_PlayerTrace(s,e,m);}
#define PM_ContactPortalGuide(t,m,e) (abort(),-1)
#define PM_ContactCenterFloorExit(p,t,e,v) abort()
'''

TEST = r'''
static int checks;
static void Setup(int version){
 vec3_t ang={0,270,0},bng={0,90,0};
 movevars.physicsmode=PHYSMODE_SOURCE;movevars.sourceversion=version;
 AngleVectors(ang,fa,ra,ua);AngleVectors(bng,fb,rb,ub);
 oa[0]=0;oa[1]=-520;oa[2]=184;ob[0]=-15360;ob[1]=-15352;ob[2]=904;
 memset(&pmove,0,sizeof(pmove));
 pmove.player_mins[0]=pmove.player_mins[1]=-16;pmove.player_maxs[0]=pmove.player_maxs[1]=16;pmove.player_maxs[2]=62;
 pmove.viewheight=64;pmove.velocity[1]=250;pmove.world=&world;
 pmove.physents[1].origin[1]=-520;pmove.physents[1].origin[2]=184;pmove.physents[1].angles[1]=270;
 pmove.physents[1].portalhalf[0]=pmove.physents[1].portalhalf[1]=88;pmove.physents[1].info=1;pmove.physents[1].isportal=1;
 traces=0;
}
int main(void){
 vec3_t org,move,ang,vel,eye,start={0,-560,96.03125f},end={0,-500,96.03125f};trace_t t;float took;
 // The hub floor is z 96 and stage 1's is 816: a settled walker is 1/32 above both.
 Setup(5);org[0]=0;org[1]=-536.25f;org[2]=96.03125f;move[0]=move[2]=0;move[1]=36.25f;
 assert(PM_PortalTransform(&world,&pmove.physents[1],org,move,ang,vel,eye,NULL));
 // The hull centre lands as far behind the exit plane as it stopped in front of
 // the entry box (less the 1-unit nudge); the move remainder carries it out.
 int transform_exact_ok=org[2]==816.03125f&&fabs(org[0]+15360)<.01f&&fabs(org[1]+15367.25f)<.01f;
 assert(transform_exact_ok);checks++;
 Setup(4);org[0]=0;org[1]=-536.25f;org[2]=96.03125f;move[1]=36.25f;
 assert(PM_PortalTransform(&world,&pmove.physents[1],org,move,ang,vel,eye,NULL));
 assert(org[2]==816.0f&&org[0]*8==floor(org[0]*8)&&org[1]*8==floor(org[1]*8));checks++;  // v4 replays keep the snap
 Setup(5);t=PM_PlayerTracePortals(start,end,MASK_PLAYERSOLID,&took);
 int trace_exact_ok=traces==2&&took>0&&t.endpos[2]==816.03125f&&t.endpos[1]>-15352;
 assert(trace_exact_ok);checks++;
 // PM_PlayerTracePortals writes the far-side end back into its argument.
 end[0]=0;end[1]=-500;end[2]=96.03125f;
 Setup(4);t=PM_PlayerTracePortals(start,end,MASK_PLAYERSOLID,&took);
 assert(traces==2&&took>0&&t.endpos[2]==816.0f);checks++;
 // v20 guards a rolled exit. v21 also guards the unrolled jambs.
 for(int v=19;v<=21;v++)for(int roll=0;roll<=1;roll++)for(blocked=1;blocked<=2;blocked++){
  int guarded=v>=21 || (roll && v==20);
  Setup(v);pmove.physents[1].portaltransform[2][2]=roll;
  end[0]=0;end[1]=-500;end[2]=96.03125f;
  t=PM_PlayerTracePortals(start,end,MASK_PLAYERSOLID,&took);
  assert(!took&&t.endpos[1]==(guarded?-536.28125f:-536.25f));checks++;
  if(guarded){assert(end[0]==0&&end[1]==-500&&end[2]==96.03125f);checks++;}
  assert(traces==blocked);checks++;
 }
 float pin[SV_PMPIN_COUNT]={0};pin[SV_PMPIN_FIXRAMPBUGS]=2;pin[1]=PHYSMODE_SOURCE;
 // Escaped quotes and values at and above both historical token caps.
 char entities[4096];
 for(int n=127;n<=2047;n=2*n+1){
  snprintf(entities,sizeof(entities),"{\"message\" \"%0*d\" \"k\" \"two \\\"words\\\"\" \"angles\" \"0 0 -90\" \"classname\" \"linked_portal_door\"}",n,0);
  Scan(entities);assert(sv.linkeddoors && SV_SourceVersion()==23);checks++;
 }
 Scan("{\"angles\" \"0 0 90\"}{\"classname\" \"linked_portal_door\"}");assert(sv.linkeddoors);checks++;
 Scan("{\"classname\" \"linked_portal_door\" \"angles\" \"0 90 0\"}");assert(SV_SourceVersion()==23);checks++;
 Scan("{\"classname\" \"linked_portal_door\"}{\"classname \" \"linked_portal_door\" {\"angles\" \"0 0 0\"} \"angles \" \"0 90 90\"}");assert(sv.linkeddoors);checks++;
 Scan("{\"message\" \"linked_portal_door\"}");assert(SV_SourceVersion()==18);checks++;
 Scan("{\"classname\" \"linked_portal_door\"}");assert(SV_SourceVersion()==23);checks++;
 strcpy(pms_appliedmode,"surf");sv_surf24=SV_OrdinarySurf();
 assert(SV_SourceVersion()==24);checks++;
 Scan("");assert(SV_SourceVersion()==24);checks++;
 battle=1;assert(SV_SourceVersion()==24 && !SV_OrdinarySurf());checks++;
 lobby="surf_test2";assert(SV_OrdinarySurf());checks++;
 battle=0;battlemaps="other surf_test";assert(!SV_OrdinarySurf());checks++;
 battlemaps="";bombmaps="surf_test more";assert(!SV_OrdinarySurf());checks++;
 bombmaps="";svs.name="surf_trick_compact_b04";assert(!SV_OrdinarySurf());checks++;
 svs.name="surf_test";sv_profilekind=1;sv_surf24=SV_OrdinarySurf();assert(SV_SourceVersion()==18);checks++;
 sv_profilekind=PMPROFILE_NONE;strcpy(pms_appliedmode,"bhop");sv_surf24=SV_OrdinarySurf();
 // Patch 3042: 25 is the new movement for bhop, 26 for Surf. Patch 3045: 27 for ahop, 28 for the Trick maps, 29 for HL2, 30 for all others. Patch 3087: 31 for Surf.
 pin[0]=25;assert(SV_PMSrcVer(pin)==25);checks++;
 pin[0]=26;assert(SV_PMSrcVer(pin)==26);checks++;
 pin[0]=31;assert(SV_PMSrcVer(pin)==31);checks++;
 for(int v=25;v<=PMSRC_VERSION;v++){pin[0]=v;assert(SV_PMSrcVer(pin)==v&&PMSRC_IS_NEW(v)&&PMSRC_PLAY(v)==(v==26||v==31?24:18));checks++;}
 pin[0]=PMSRC_VERSION+1;assert(SV_PMSrcVer(pin)!=PMSRC_VERSION+1);checks++;
 pin[0]=25.5f;assert(SV_PMSrcVer(pin)!=25.5f);checks++;
 pm_physicsmode.ival=PHYSMODE_SOURCE;
#define PICK (sv_newmover=SV_NewMoverFor(),SV_SourceVersion())
 assert(PICK==25);Scan("{\"classname\" \"linked_portal_door\"}");assert(SV_TodaysSourceVersion()==23&&PICK==25);Scan("");checks++;  // one number for bhop, doors or not
 strcpy(pms_appliedmode,"bhop-hl1");assert(PICK==25);checks++;
 strcpy(pms_appliedmode,"ahop");assert(PICK==27);checks++;
 strcpy(pms_appliedmode,"bhop");assert(PICK==25);checks++;
 for(int i=0;i<8;i++){static const char *rest[]={"climb","kz","climb-16","rj","sj","conc","df-cpm",""};strcpy(pms_appliedmode,rest[i]);assert(PICK==30);checks++;}   // by their settings
 strcpy(pms_appliedmode,"bhop");bombmaps="surf_test";assert(PICK==30);strcpy(pms_appliedmode,"ahop");assert(PICK==27);strcpy(pms_appliedmode,"surf");assert(PICK==30);strcpy(pms_appliedmode,"bhop");bombmaps="";checks++;   // Battle and Bomb
 sv_profilekind=1;assert(PICK==18);checks++;
 for(sv_profilekind=PMPROFILE_HL2PRE;sv_profilekind<=PMPROFILE_HL2POST;sv_profilekind++){assert(PICK==29);checks++;}  // both HL2 profiles
 sv_profilekind=PMPROFILE_NONE;
 pm_physicsmode.ival=PHYSMODE_SOURCE+1;assert(PICK==18);pm_physicsmode.ival=PHYSMODE_SOURCE;checks++;
 strcpy(pms_appliedmode,"surf");sv_surf24=SV_OrdinarySurf();assert(PICK==31);checks++;
 svs.name="surf_trick_compact_b04";sv_surf24=SV_OrdinarySurf();assert(PICK==28);checks++;     // tricks: a landing of their own
 strcpy(pms_appliedmode,"bhop");assert(PICK==30);strcpy(pms_appliedmode,"surf");bombmaps="surf_trick_compact_b04";assert(PICK==30);bombmaps="";checks++;
 svs.name="surf_test";sv_surf24=SV_OrdinarySurf();assert(PICK==31);checks++;
 // Patch 3054: the older movement is gone. Its numbers, on trial or not, are no movement this engine has.
 for(int v=0;v<=24;v++){pin[0]=v;assert(!SV_PMSrcVer(pin)&&!PMSRC_KNOWN(v));pin[0]=2000+v;assert(!SV_PMSrcVer(pin));checks++;}
 for(int v=25;v<=PMSRC_VERSION;v++){pin[0]=v;assert(SV_PMSrcVer(pin)==v&&PMSRC_KNOWN(v));checks++;}
 assert(PMSRC_KNOWN(1018)&&!PMSRC_KNOWN(PMSRC_VERSION+1));checks++;
 strcpy(pms_appliedmode,"bhop");sv_surf24=SV_OrdinarySurf();
 // At the jamb, looking slightly into the side wall: no bypass of a
 // lateral obstruction, and no change to an old recording or a flat door.
 for(int v=21;v<=22;v++)for(int roll=0;roll<2;roll++)for(sidetest=1;sidetest<=2;sidetest++){
  vec3_t a={399.96875f,-111.9971f,-511.96875f}, b={400.2495f,-112.0792f,-511.96875f};
  Setup(v);pmove.numphysent=2;
  physent_t *p=&pmove.physents[1];p->angles[1]=180;p->portalhalf[0]=p->portalhalf[1]=p->portalexitwidth=64;
  p->origin[0]=400;p->origin[1]=-64;p->origin[2]=-448;p->portaltransform[2][2]=roll;
  took=100;t=PM_PlayerTracePortals(a,b,MASK_PLAYERSOLID,&took);
  assert(!took && t.endpos[0]==a[0] && t.endpos[2]==a[2]);
  if(v==22 && roll && sidetest==1)assert(t.fraction==1&&fabsf(t.endpos[1]+96.96875f)<.001f);
  else assert(!t.fraction&&t.endpos[1]==a[1]);
  checks++;
 }
 // v23: no early sidestep, no half-commit on a blocked sweep or
 // refused exit, and the very first crossing command transfers.
 for(sidetest=1;sidetest<=5;sidetest++){
  vec3_t a={399.96875f,-111.9971f,-511.96875f},b={400.2495f,-112.0792f,-511.96875f},original;
  Setup(23);pmove.numphysent=2;blocked=sidetest==5;
  physent_t *p=&pmove.physents[1];p->angles[1]=180;p->portalhalf[0]=p->portalhalf[1]=p->portalexitwidth=64;
  p->origin[0]=400;p->origin[1]=-64;p->origin[2]=-448;p->portaltransform[2][2]=1;
  if(sidetest==1)a[0]=399,b[0]=399.5f;
  VectorCopy(b,original);t=PM_PlayerTracePortals(a,b,MASK_PLAYERSOLID,&took);
  if(sidetest==3)assert(took>0 && took<1 && traces==4 && t.fraction==1);
  else assert(!took && !memcmp(a,t.endpos,sizeof(a)) && !memcmp(b,original,sizeof(b)));
  checks++;
 }
 blocked=0;
 // Independent partner dimensions: do not use the entering door's
 // half-width as the vertical space at the destination.
 Setup(22);sidetest=0;
 physent_t *door=&pmove.physents[1];door->portaltransform[2][2]=1;
 door->portalhalf[0]=24;door->portalexitwidth=64;VectorCopy(door->origin,org);
 assert(PM_FitTurn(door,org,start)&&!traces);checks++;
 door->portalhalf[0]=64;door->portalexitwidth=24;
 assert(!PM_FitTurn(door,org,start)&&!traces);checks++;
 printf("PASS %d actual landing checks: mover 5 lands 1/32 above the exit floor, mover 4 keeps the 1/8 snap\n",checks);
 return 0;
}
'''


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--engine', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--cc', default='C:/msys64/ucrt64/bin/gcc.exe')
    a = ap.parse_args()
    e = a.engine/'engine'
    math = (e/'common/mathlib.c').read_text()
    pm = (e/'common/pmove.c').read_text()
    user = (e/'server/sv_user.c').read_text()
    header = (e/'server/server.h').read_text()
    code = PREFIX + TYPES
    header += '\n' + (e/'common/pmove.h').read_text()
    code += ''.join(line+'\n' for line in header.splitlines() if line.startswith(('#define PM_CONTACT_', '#define PM_PORTAL_CONTACT', '#define PHYSMODE_', '#define PMSRC_')))
    for name in ['SV_PMPIN_COUNT', 'SV_PMPIN_FIXRAMPBUGS', 'SV_PMPIN_FIXSLOPES']:
        m = re.search(r'^#define\s+'+name+r'\b[^\n/]*', header, re.M)
        assert m, name
        code += m.group()+'\n'
    code += '#define IS_NAN(x) (((*(unsigned *)&x)&nanmask)==nanmask)\n'
    for signature in ['void QDECL VectorAngles(', 'void QDECL AngleVectors (']:
        code += function(math, signature)
    code += DOOR + CONTACT_STUBS
    phys = (e/'server/sv_phys.c').read_text()
    code += '#define Q_strcasecmp strcmp\nchar qcc_token[1024];\n'
    code += function(phys, 'static qboolean SV_SurfModeListed(')
    for signature in ['static qboolean SV_TrickMap(', 'static qboolean SV_RaceMap(', 'static qboolean SV_OrdinaryMap(', 'static qboolean SV_OrdinarySurf(', 'static int SV_NewMoverFor(', 'static int SV_TodaysSourceVersion(']:
        code += function(phys, signature)
    code += function(phys, 'int SV_SourceVersion(void)')
    code += next(line+'\n' for line in (e/'qclib/cmdlib.h').read_text().splitlines() if line.startswith('#define qcc_iswhite('))
    code += function((e/'qclib/qcc_cmdlib.c').read_text(), 'char *QCC_COM_Parse (const char *data)')
    code += function(phys, 'static void SV_ScanLinkedDoors(')
    code += 'static void Scan(const char *s){sv.linkeddoors=0;SV_ScanLinkedDoors(s);}\n'
    names = user[user.index('const char *sv_pmpin_names[SV_PMPIN_COUNT]'):]
    code += names[:names.index('};')+2] + '\n'
    code += function(user, 'int SV_PMSrcVer(const float *pin)')
    code += 'static void PM_PortalAxes(const vec3_t a, vec3_t f, vec3_t r, vec3_t u){AngleVectors(a, f, r, u);}  // P2835 remembers the last answer\n'
    code += function(pm, 'qboolean PM_DoorExitRoom(').replace('qboolean PM_DoorExitRoom(', 'static qboolean PM_DoorExitRoom(', 1)
    code += function(pm, 'static qboolean PM_PortalTransform(')
    code += function(pm, 'static qboolean PM_FitTurn(')
    code += function(pm, 'trace_t	PM_PlayerTracePortals(').replace('trace_t	PM_PlayerTracePortals(', 'static trace_t PM_PlayerTracePortals(')
    code += TEST
    a.out.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    env['PATH'] = str(Path(a.cc).parent)+os.pathsep+env.get('PATH', '')
    controls = {
        'snap_transform': ('rounded[i] = exact ? G_VECTOR(OFS_RETURN)[i] - centre[i] : tmp/8.0;', 'rounded[i] = tmp/8.0; (void)exact;', 'transform_exact_ok'),
        'snap_trace': ('&& movevars.sourceversion >= 5 && impact->portalhalf[0] > 0))', '&& movevars.sourceversion >= 99 && impact->portalhalf[0] > 0))', 'trace_exact_ok'),
    }
    for arm in ['subject'] + list(controls):
        armcode = code
        if arm != 'subject':
            old, new, oracle = controls[arm]
            assert old in armcode, arm
            armcode = armcode.replace(old, new)
        src = a.out/('portal_landing_'+arm+'.c')
        src.write_text(armcode)
        exe = src.with_suffix('.exe')
        subprocess.run([a.cc, '-std=c99', '-O2', '-Wall', '-Werror', '-Wno-unused-function', '-fno-strict-aliasing', str(src), '-o', str(exe), '-lm'], env=env, check=True)
        p = subprocess.run([str(exe)], env=env, capture_output=True)
        (a.out/(arm+'.log')).write_bytes(p.stdout+p.stderr)
        if arm == 'subject':
            assert p.returncode == 0, p.stdout+p.stderr
            print(p.stdout.decode().strip())
        else:
            assert p.returncode != 0 and oracle.encode() in p.stderr, (arm, p.stdout+p.stderr)
            print(f'PASS control {arm} restores the 1/8 snap and fails {oracle}')


if __name__ == '__main__':
    main()
