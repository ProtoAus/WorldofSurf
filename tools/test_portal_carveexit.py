#!/usr/bin/env python3
"""How a player gets out of a linked door: the engine's own trace and mover in a small made-up world.

A player who comes out of a door still has the back of his box in the wall behind it, so the trace cuts
the opening out of that wall. Where the box is clear of the opening the trace goes on from 1/16 straight
in front of it (the carve exit). This test compiles that code out of the engine's files, together with
the crossing of a door, the whole player mover and the code that joins the two, over a world of a few
box brushes. No game, deployment or player data is used. --out must be under an already-owned task root.

Every check runs with all movement numbers this engine plays (25 to 30), each with the settings of its
kind of play. Checked:
- a flush door and one 0.1 behind its wall's face let the player go on; an obstacle in front stops him with
  the right share of the way; from a door 0.25 behind the face nobody is let out;
- ground in front that is higher than the opening's lower edge and a little higher than the exit place (as at the
  canal of bhop_canals), a pillar and a thin ledge stay solid: he comes out on the ground, walks out and in on it,
  and does not sink into them;
- with a floor and walls level with the opening's edges that rule changes no trace, not even in the last bit;
- ceiling and floor doors, where the rest would start in solid, keep the stop, and nobody who arrives
  through a door with way left lands behind a wall;
- moves almost along a jamb, a partition or a corridor wall never get into it, the corridor over a grid;
- a door never erases a prop beside it, in whatever order the two are listed.

Not judged: a door that faces along no axis of the map. Its cut still takes what stands in front of it as well.

The controls break one line each and must fail at the check for it: without the return for a rest in
solid (launder), restarting at the stop itself (band) or along the move (line), charging a blocked rest
as a full move (clamp) or without its nudge (charge), with the sides of an opening measured at the
middle of the box (jambs), and for what stands in front of a door: without asking for it (front), asking only
along the move (still) and counting what is level with the opening's edge (edge).
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import shutil
import subprocess
from test_portals import PREFIX, function

TYPES = r'''
typedef float vec4_t[4];
typedef struct {vec3_t normal;float dist;} plane_t;
typedef struct {float fraction;int startsolid,allsolid,entnum;vec3_t endpos;plane_t plane;} trace_t;
typedef struct hull_s hull_t;
typedef struct model_s model_t;
struct model_s {int loadstate;struct {int (*NativeTrace)(model_t*,int,void*,void*,vec3_t,vec3_t,vec3_t,vec3_t,int,unsigned,trace_t*);} funcs;};
#define MLS_LOADED 2
#define FTE_TLS
enum {PM_NORMAL,PM_OLD_SPECTATOR,PM_SPECTATOR};	// the names are what counts, nobody watches here
typedef struct {vec3_t origin,angles,mins,maxs;float portalhalf[2],portalexitwidth;int nonsolid,info,isportal,portalshelf;unsigned forcecontentsmask;model_t *model;float scale;vec3_t portaltransform[4];} physent_t;
static movevars_t movevars;	// the engine's own struct, see settings()
static struct {vec3_t player_mins,player_maxs;int numphysent;physent_t physents[8];int skipent,capsule;
 vec3_t velocity,portaloffset,angles,safeorigin;int safeorigin_known,gunportalcrossings;void *world;
 vec3_t origin;float viewheight,surfacefriction;int pm_type,onground,portalcrossings,momslide;struct {int buttons;} cmd;} pmove;
static int bih_solidends;	// a shortcut of the map collision; nothing in the engine turns it on, and this world answers in full
static struct {int ival;} pm_skipent_portals={1}, pm_portalcsg_scanall={1};
#define PE_FRAMESTATE NULL
#define PM_MemoQ(s,e,mn,mx) ((void)0)
#define bound(l,x,h) min(h,max(l,x))
// The last argument is the model's axes worked out before; a box brush has none.
#define PM_TransformedHullCheckFull(m,f,s,e,mn,mx,t,o,a,sc,axis) PM_TransformedHullCheck(m,f,s,e,mn,mx,t,o,a,sc)
// The engine's function first leaves out models too far away to be hit. What is left of it without that shortcut is this
// call, and the shortcut needs the bounds of real models, which these made-up ones do not have.
#define PM_PhysentHullCheck(pe,s,e,t) PM_TransformedHullCheck((pe)->model,PE_FRAMESTATE,s,e,pmove.player_mins,pmove.player_maxs,t,(pe)->origin,(pe)->angles,(pe)->scale)
#define MASK_PLAYERSOLID 1
#define DIST_EPSILON (0.03125f)
#define VectorCopy(a,b) memcpy((b),(a),sizeof(vec3_t))
#define VectorClear(a) memset((a),0,sizeof(vec3_t))
#define VectorSet(a,x,y,z) do {(a)[0]=(x);(a)[1]=(y);(a)[2]=(z);}while(0)
#define VectorCompare(a,b) ((a)[0]==(b)[0]&&(a)[1]==(b)[1]&&(a)[2]==(b)[2])
#define VectorEquals VectorCompare
#define VectorNegate(a,b) VectorScale(a,-1,b)
#define VectorAdd(a,b,o) do {int k;for(k=0;k<3;k++)(o)[k]=(a)[k]+(b)[k];}while(0)
#define VectorSubtract(a,b,o) do {int k;for(k=0;k<3;k++)(o)[k]=(a)[k]-(b)[k];}while(0)
#define VectorInterpolate(a,s,b,o) do {int k;float v=(s);for(k=0;k<3;k++)(o)[k]=(a)[k]+v*((b)[k]-(a)[k]);}while(0)
#ifndef min
#define min(a,b) ((a)<(b)?(a):(b))
#define max(a,b) ((a)>(b)?(a):(b))
#endif
static void PM_PortalCSGReport(int ent,int plane,float miss){(void)ent;(void)plane;(void)miss;}
// Things without a model do not occur here: every solid has one, and every door is linked.
static hull_t *PM_HullForBox(vec3_t a,vec3_t b){(void)a;(void)b;abort();}
static int Q1BSP_HullPointContents(hull_t *h,vec3_t p){(void)h;(void)p;abort();}
typedef struct {float side[6][4];int numsides;} brush_t;	// normal and distance of each side
static brush_t brushes[8];static int nbrushes;
static int nhs;static float hsn[4][3],hsd[4];	// half-spaces n.p <= d, for sloped faces: brushes with one side
static const float *BrushSide(const void *brush,int number){return ((const brush_t*)brush)->side[number];}
static model_t worldmodel={.loadstate=MLS_LOADED}, propmodel={.loadstate=MLS_LOADED};
static int propactive;
static int turned,bih_turnback;	// the solids are props turned by 90 degrees: without the switch their width and depth change places for the box
static vec3_t vec3_origin;
static int PM_TransformedHullCheck(model_t *model,void *fs,vec3_t start,vec3_t end,vec3_t mins,vec3_t maxs,trace_t *tr,vec3_t origin,vec3_t angles,float scale)
{
 int i;(void)fs;(void)origin;(void)angles;(void)scale;
 if(model==&propmodel){
  // A packet solid touching only the adjusted sweep. Its plane normal
  // faces the aperture, so an ordinary portal can erase this specific hit.
  if(!propactive || (propactive==1 ? end[1]>40 : end[1]<40)) return 0;
  memset(tr,0,sizeof(*tr));tr->fraction=.75f;tr->plane.normal[0]=1;
  VectorInterpolate(start,tr->fraction,end,tr->endpos);return 1;
 }
 if (model!=&worldmodel) return 0;
 // From here on as the engine's map collision does it for a player's box: its own sweep, brush after brush.
 // (With Half-Life 2's settings, number 29, the game asks an older sweep in com_bih.c instead. That one is not tested here.)
 memset(tr,0,sizeof(*tr));tr->fraction=1;
 boxway_t way;boxstop_t stop={1,1,-1};brush_t one={.numsides=1};
 BoxSweep_Prepare(&way,start,end,mins,maxs);
 if(turned&&!bih_turnback){float h=way.half[0];way.half[0]=way.half[1];way.half[1]=h;}
 for (i=0;i<nhs+nbrushes;i++){
  const brush_t *b=&one;
  if(i<nhs){VectorCopy(hsn[i],one.side[0]);one.side[0][3]=hsd[i];}
  else b=&brushes[i-nhs];
  switch(BoxSweep_Brush(&way,b,b->numsides,BrushSide,&stop)){
  case BOX_STAYED_INSIDE:tr->startsolid=tr->allsolid=1;break;
  case BOX_BEGAN_INSIDE:tr->startsolid=1;break;
  case BOX_STOPPED:
   tr->fraction=stop.share;VectorCopy(b->side[stop.side],tr->plane.normal);tr->plane.dist=b->side[stop.side][3];break;
  }
 }
 if(tr->fraction==1)VectorCopy(end,tr->endpos);else VectorInterpolate(start,tr->fraction,end,tr->endpos);
 return 1;
}
trace_t PM_PlayerTrace (vec3_t start, vec3_t end, unsigned int solidmask);
'''

# What joins the game's mover to this world. The mover itself is linked in unchanged, and so is the code of
# pm_mover.c that asks PM_PlayerTrace for it and judges the answers.
MOVER = r'''
#include "pm_mover.h"
#define PMMover_Contents(c) MOVER_CONTENTS_SOLID	// all brushes here are plain solids
#define PMMover_SlideFlags(f) 0	// and none is a slide
#define PMMover_ShowStop(m,t,f) ((void)0)	// a debug print
#define PM_ContactPortalOpen(p) (abort(),0)	// asked for gun portals only
static int PMMover_PointContents(void *ctx,const vec3_t p){(void)ctx;(void)p;return 0;}	// no water, no ladder
'''

TEST = r'''
static int checks;
#define EACH_NUMBER(v) for(v=PMSRC_OLDMOVER+1;v<=PMSRC_VERSION;v++)
static int Free(vec3_t p){trace_t t;PM_TransformedHullCheck(&worldmodel,0,p,p,pmove.player_mins,pmove.player_maxs,&t,0,0,1);return !t.startsolid&&!t.allsolid;}

static mover_state_t player;	// what the game keeps of a player from tick to tick; Setup makes a fresh one
static void Join(pmmover_t *m,float dt){
 PMMover_Begin(m,dt,pmove.player_mins,pmove.player_maxs);
 m->state=player;
}
// Only the way of the box: dt seconds with this speed, along whatever it touches. No gravity, no keys, no floor.
static void Bumps(vec3_t org,vec3_t vel,float dt){
 pmmover_t m;mover_body_t b;
 Join(&m,dt);memset(&b,0,sizeof(b));
 VectorCopy(org,b.origin);VectorCopy(vel,b.velocity);Mover_Box(&m.state,&m.rules,&b.box);
 Mover_Travel(&b,dt,MOVER_WHERE_AIR,&m.input,&m.rules,&m.world,&m.report);
 VectorCopy(b.origin,org);VectorCopy(b.velocity,vel);
}
static float lookyaw,presskey;static int freed;	// where he looks, how hard he presses forward (nothing, except in one part), how often he hung
// One whole tick of the game: out of a solid if need be, gravity, way, floor.
static void Tick(vec3_t org,vec3_t vel,float dt){
 pmmover_t m;
 Join(&m,dt);
 VectorCopy(org,pmove.origin);VectorCopy(org,m.state.origin);VectorCopy(vel,m.state.velocity);
 m.input.view[1]=lookyaw;m.input.forward=presskey;PMMover_MakeTick(&m);freed+=!!m.report.had_to_be_freed;
 player=m.state;VectorCopy(m.state.origin,org);VectorCopy(m.state.velocity,vel);
}

static void Door(float pitch,vec3_t o,float hw,float hh){
 physent_t *p=&pmove.physents[1];memset(p,0,sizeof(*p));p->isportal=1;p->info=1;p->scale=1;
 p->angles[0]=pitch;VectorCopy(o,p->origin);p->portalhalf[0]=hw;p->portalhalf[1]=hh;
}
static void Setup(int v){
 PT_Player(v);pmove.numphysent=2;
 pmove.physents[0].model=&worldmodel;pmove.physents[0].scale=1;
 pmove.player_maxs[2]=movevars.standheight;
 nbrushes=0;nhs=0;noexit=0;
 memset(&player,0,sizeof(player));player.floor_ent=MOVER_NO_ENT;player.floor_normal[2]=1;player.grip=1;
}
static void Brush(float a,float b,float c,float d,float e,float f){
 const float far[6]={d,e,f,-a,-b,-c};brush_t *x=&brushes[nbrushes++];int i;
 memset(x,0,sizeof(*x));x->numsides=6;for(i=0;i<6;i++){x->side[i][i%3]=i<3?1:-1;x->side[i][3]=far[i];}}

// The player flies through a door far away and comes out at org with step left of this move. The door's own game code, which
// only shifts and turns him, is replaced by exactly that; the rest of the crossing is the engine's. out is where he ends;
// returns 0 if the door refuses him.
static vec3_t arrive_org,arrive_step;static int arrive;
static int PM_PortalTransform(void *w,physent_t *pe,vec3_t org,vec3_t move,vec3_t newang,vec3_t newvel,vec3_t neweye,vec3_t tight){
 (void)w;(void)pe;(void)newvel;
 if(!arrive)abort();	// no other check here gets as far as a crossing
 VectorCopy(arrive_org,org);VectorCopy(arrive_step,move);
 VectorClear(newang);VectorClear(neweye);VectorClear(tight);
 return PM_TestPlayerPosition(org,true);
}
static int Cross(vec3_t org,vec3_t step,vec3_t out){
 vec3_t a={4001,0,8000},b={3999,0,8000};float took=0;trace_t t;physent_t *p=&pmove.physents[2];
 *p=pmove.physents[1];p->info=2;p->angles[0]=0;VectorSet(p->origin,4000,0,8036);p->portalhalf[0]=p->portalhalf[1]=64;
 pmove.numphysent=3;pmove.world=&worldmodel;arrive=1;VectorCopy(org,arrive_org);VectorCopy(step,arrive_step);
 t=PM_PlayerTracePortals(a,b,1,&took);
 pmove.numphysent=2;pmove.world=NULL;arrive=0;
 if(!took){VectorCopy(org,out);return 0;}
 VectorCopy(t.endpos,out);return 1;
}
// Exits that are not upright. 0: down out of a ceiling, at 3500 u/s towards a shaft wall 2 thick at the edge of the opening.
// 1: up out of a floor whose top is 0.5 above the door, leaving sideways. 2: the same as measured at one door of surf_4plar.
static void Tilted(int n,int v,vec3_t org,vec3_t vel){
 Setup(v);
 if(n==0){vec3_t o={0,0,256};Door(90,o,64,64);Brush(-512,-512,256,512,512,288);Brush(-66,-512,-512,-64,512,256);
  VectorSet(org,-47.95f,0,258-movevars.standheight);VectorSet(vel,-3500,0,-1000);}
 if(n==1){vec3_t o={0,0,0};Door(-90,o,64,64);Brush(-512,-512,-64,512,512,0.17f);
  VectorSet(org,47.9f,0,-3);VectorSet(vel,1500,0,600);}
 if(n==2){vec3_t o={-8704,13824,3087.5f};Door(-90,o,192,192);Brush(-16384,-16384,3056,16384,16384,3088);
  VectorSet(org,-8528.5f,13824,3067.5f);VectorSet(vel,600,0,2500);}
}
// An upright door (fwd +x) in a wall whose front face is at x=face; floor under it.
static trace_t Upright(int v,int off,float face,float wall,vec3_t s,vec3_t e){
 vec3_t o={0,0,36};Setup(v);noexit=off;Door(0,o,88,88);Brush(-32,-512,-512,face,512,512);Brush(-512,-512,-64,512,512,0);
 if(wall)Brush(wall,-512,-512,wall+8,512,512);
 return PM_PlayerTrace(s,e,1);
}
// A corridor wall 16 thick in front of an upright door (fwd +x, half-width 64), flush with its +y edge. The player leaves
// from (16-r, y0) at (vn0, vy) and gets +4 u/s forward on any tick that starts with none. With band the corridor wall stands
// 2 beside the opening, the door's own wall reaches 0.1 in front of it, and the player starts 0.147 further out: some of these
// starts are in the last bit of the opening. 1 = he got further into the wall than he began.
static int Trial(int v,int band,float y0,float r,float vn0,float vy){
 vec3_t o={0,0,64},org,vel;float left,face=band?.1f:0,wall=band?66:64,most=max(y0,wall-16)+.01f;int first=1;
 VectorSet(org,16-r+(band?.147f:0),y0,24);VectorSet(vel,vn0,vy,0);
 Setup(v);Door(0,o,64,64);Brush(-32,-512,-512,face,512,512);Brush(-512,-512,-64,512,512,0);Brush(face,wall,-64,512,wall+16,512);
 for(left=0.06f;left>0.001f;left-=movevars.ticrate){
  if(!first&&vel[0]==0)vel[0]=4;
  first=0;Tick(org,vel,movevars.ticrate);
  if(org[1]>most)return 1;
 }
 return 0;
}
// An upright door (fwd +x) with an opening of 256 x 176 to each side of its middle at z 0. The ground in front of it is flat
// at z -40, 136 above the lower edge, or rises by 0.23 a unit from there. The wall it sits in is behind the plane.
static void Canal(int v,int slope){
 vec3_t o={0,0,0};Setup(v);Door(0,o,256,176);pmove.physents[1].portaltransform[1][0]=1;
 Brush(-32,-512,-512,0,512,512);
 if(slope){nhs=1;hsn[0][0]=-0.22384f;hsn[0][1]=0;hsn[0][2]=0.97463f;hsd[0]=-40*0.97463f;}
 else Brush(-512,-512,-512,512,512,-40);
}
static float Ground(int slope,float x){return slope?-40+(x+16)*0.22384f/0.97463f:-40;}	// under the front of his box
// PM_DoorFront against an answer of its own, worked out without a trace: up to three boxes stand about a door that faces along
// one of the axes, and he moves at random. Of him counts what is more than 6/32 in front of the plane and 3/64 inside the
// opening. Every side of that is a straight line over the time or stands still, so the moment it first meets a box is exact.
static int Meets(const float *mn,const float *mx,const float *s,const float *e,const float *low,const float *high,const float (*box)[6],float slack,double from,double to,double *when){
 double first=2;int b,i,j;
 for(b=0;b<nbrushes;b++){
  double t0=from,t1=to;
  for(i=0;i<3&&t0<=t1;i++){
   double d=(double)e[i]-s[i];
   double c[6][2]={{s[i]+mx[i]-box[b][i]-slack,d},{box[b][i+3]-s[i]-mn[i]-slack,-d},{s[i]+mx[i]-low[i]-slack,d},{high[i]-s[i]-mn[i]-slack,-d},{high[i]-box[b][i]-slack,0},{box[b][i+3]-low[i]-slack,0}};
   for(j=0;j<6;j++){	// c + d t > 0
    if(c[j][1]==0){if(c[j][0]<=0)t1=-1;}
    else if(c[j][1]>0)t0=max(t0,-c[j][0]/c[j][1]);
    else t1=min(t1,-c[j][0]/c[j][1]);
   }
  }
  if((t0<t1||(to<=from&&t0<=t1))&&t0<first)first=t0;
 }
 *when=first;return first<=1;
}
static void Fine(void){
 static const float face[4]={0,90,180,270};unsigned seed=11;int n,i,b,late=0,early=0,wrong=0,hits=0,solids=0,frees=0;double worst=0,soon=0;
#define FRND(a,b) ((a)+((b)-(a))*((seed=seed*1103515245u+12345u)>>16&0x7fff)/32767.f)
 for(n=0;n<200000;n++){
  vec3_t o={0,0,88},s,e;vec4_t pl[7];float low[3],high[3],edge[3],half,box[3][6],*mn=pmove.player_mins,*mx=pmove.player_maxs;trace_t hit;double may,must,from=0,to=1,out=1,back0,back1,len;int got,k,sign;
  physent_t *d=&pmove.physents[1];
  Setup(PMSRC_VERSION);Door(n%6>3?(n&1?90:-90):0,o,64,88);if(n%6<4)d->angles[1]=face[n%6];if(n&8)mx[2]=45;	// upright four ways, down, up
  PM_PortalAxes(d->angles,pl[1],pl[3],pl[5]);k=fabsf(pl[1][0])>.5f?0:fabsf(pl[1][1])>.5f?1:2;sign=pl[1][k]>0?1:-1;half=(mx[k]-mn[k])/2;
  for(i=0;i<3;i++){
   edge[i]=fabsf(pl[3][i])*64+fabsf(pl[5][i])*88;low[i]=i==k?(sign>0?o[k]+6/32.f:-1e9f):o[i]-edge[i]+3/64.f;high[i]=i==k?(sign>0?1e9f:o[k]-6/32.f):o[i]+edge[i]-3/64.f;
   s[i]=i==k?FRND(-half-4,8):o[i]-(mn[i]+mx[i])/2+edge[i]*FRND(-1,1);if(i==k)s[i]=sign>0?o[k]+s[i]-mn[k]:o[k]-s[i]-mx[k];
   e[i]=s[i]+(FRND(0,1)<.4f?0:FRND(0,1)<.5f?FRND(-3,3):FRND(-40,40));
  }
  if(!memcmp(s,e,sizeof(s))&&n%5)continue;
  for(b=0;b<1+(n>>3)%3;b++){for(i=0;i<3;i++){box[b][i]=i==k?o[k]+(sign>0?FRND(-6,30):FRND(-60,6)):o[i]+edge[i]*FRND(-1.5f,1);box[b][i+3]=box[b][i]+(FRND(0,1)<.3f?FRND(.5f,3):FRND(3,80));}Brush(box[b][0],box[b][1],box[b][2],box[b][3],box[b][4],box[b][5]);}
  back0=sign>0?s[k]+mn[k]-o[k]:o[k]-s[k]-mx[k];back1=sign>0?e[k]+mn[k]-o[k]:o[k]-e[k]-mx[k];
  if(back0>=6/32.&&back1>=6/32.)continue;	// all of him in front: not a question for the door
  if(back0>6/32.)from=(back0-6/32.)/(back0-back1);
  if(back1>6/32.)out=(6/32.-back0)/(back1-back0);
  if(back1<-half&&back1<back0)to=max(from,(back0+half)/(back0-back1));
  len=sqrt((e[0]-s[0])*(e[0]-s[0])+(e[1]-s[1])*(e[1]-s[1])+(e[2]-s[2])*(e[2]-s[2]));
  for(i=0;i<3;i++)if(i!=k&&e[i]!=s[i]){	// past the opening's edge with his middle the door forgives nothing
   double c=s[i]+(mn[i]+mx[i])/2-o[i],m=e[i]>s[i]?edge[i]-c:-edge[i]-c;out=min(out,m/(e[i]-s[i]));}
  to=min(to,out);if(from>to)continue;
  Meets(mn,mx,s,e,low,high,(const float(*)[6])box,-.04f,from,to,&may);Meets(mn,mx,s,e,low,high,(const float(*)[6])box,.04f,from,to,&must);
  if(from>0&&may<=from+1e-6)continue;	// the map stops him before he is at the door
  got=PM_DoorFront(d,pl,mn,mx,s,e,out,&hit);
  if(got<0){solids++;if(may>from+1e-6)wrong++;}
  else{
   double at=got?hit.fraction:2;if(got)hits++;else frees++;
   if(must<=from+1e-6)continue;	// he begins in it, and the move takes that part of him out
   if(must<=out&&at>must&&(at>1?1-must:at-must)*len>worst)worst=(at>1?1-must:at-must)*len;
   if(must<=out&&at>must&&(at>1?1-must:at-must)*len>.01){late++;}
   if(got&&(may>1||(may-at)*fabs((e[0]-s[0])*hit.plane.normal[0]+(e[1]-s[1])*hit.plane.normal[1]+(e[2]-s[2])*hit.plane.normal[2])>.04)){early++;if(may<=1)soon=max(soon,(may-at)*len);}
  }
 }
 if(late||early||wrong)printf("of %d ways %d stop too late (up to %g), %d too early (up to %g), %d wrongly begin in solid\n",hits+solids+frees,late,worst,early,soon,wrong);
 int fine_ok=!late&&!early&&!wrong&&hits>2000&&solids>10000&&frees>50000;assert(fine_ok);checks++;
}
// The corridor wall over 57,840 exit states a mover in each of the two places: in 0.06 s nobody may get into it.
static void Grid(void){
 static const float speed[4][2]={{81,3000},{324,3000},{1296,3000},{4,3500}};	// the last one almost along the wall
 int k[2][PMSRC_VERSION+1]={{0}},v,bad=0,g,i;float r,y0;
 EACH_NUMBER(v)for(g=0;g<2;g++)for(i=0;i<4;i++)for(r=0.05f;r<=15;r+=0.25f)for(y0=-60;y0<=60;y0+=0.5f)k[g][v]+=Trial(v,g,y0,r,speed[i][0],speed[i][1]);
 EACH_NUMBER(v)for(g=0;g<2;g++)if(k[g][v]){bad=1;printf("mover %d, corridor wall %s the opening: %d states get into it\n",v,g?"2 beside":"flush with",k[g][v]);}
 int grid_ok=!bad;assert(grid_ok);checks++;
}
// A floor in front that begins at the plane, 16 above the opening's lower edge, and a thin wall at the plane, as at surf_kitsune2.
// He comes out just above it. The way down from one floor to the next (up to 18) then goes past the edge within one tick.
static void Sill(void){
 int v,n,off;
 EACH_NUMBER(v)for(n=0;n<60;n++){
  static const float speed[3]={250,900,2500};vec3_t o={0,0,176},b={3.75f,n&1?40:0,16.1f+n*.2f},vel={speed[n%3],0,-108};int sill_ok=1;
  Setup(v);Door(0,o,256,176);Brush(-64,-512,-512,0,512,0);Brush(-1,-512,0,0,512,512);Brush(0,-512,-512,4096,512,16);
  for(off=0;off<60;off++){vel[0]=speed[n%3];Tick(b,vel,movevars.ticrate);if(b[2]<16)sill_ok=0;}
  sill_ok=sill_ok&&b[0]>100;
  if(!sill_ok)printf("mover %d: he is at x %g z %g, the floor at 16\n",v,b[0],b[2]);
  assert(sill_ok);checks++;
 }
}
// The wall of a corridor behind the exit, level with the side of the opening, far out in the map. He comes out along it, his box on
// its face to the last bit, and presses forward, a little into the wall or away from it. He has to get out, and as fast as with a gap.
static void Jamb(void){
 static const float turn[]={-2,-.25f,0,.25f,2};int v,n,i,k,got,all=0;
 EACH_NUMBER(v)for(n=0;n<2;n++)for(i=0;i<5;i++)for(k=-2;k<=0;k++){
  int jamb_touch_ok,side=n?-1:1;vec3_t o={11264,-14864,88},s,vel={0,0,0};
  Setup(v);Door(0,o,64,88);
  Brush(o[0]-32,o[1]-512,-512,o[0],o[1]+512,512);Brush(o[0]-512,o[1]-512,-64,o[0]+512,o[1]+512,0);
  if(side>0)Brush(o[0],o[1]+64,-8,o[0]+512,o[1]+80,512);else Brush(o[0],o[1]-80,-8,o[0]+512,o[1]-64,512);
  s[0]=o[0]+10;s[1]=o[1]+side*(48+k/1024.f);s[2]=1/32.f;lookyaw=turn[i];presskey=400;freed=0;
  for(got=0;got<60&&s[0]<o[0]+40;got++)Tick(s,vel,movevars.ticrate);
  presskey=lookyaw=0;all+=freed;jamb_touch_ok=got<45&&Free(s);
  if(!jamb_touch_ok)printf("mover %d, %g beside the wall, turned by %g: after %d ticks at x %g\n",v,-k/1024.f,turn[i],got,s[0]-o[0]);
  assert(jamb_touch_ok);
 }
 int jamb_acts_ok=all>0;assert(jamb_acts_ok);checks++;
}
// A wall that stands into the opening in front of the plane, far out in the map, where a place is known to 1/1024. A step can end
// with his box on its face to the last bit. In the doorway he must slide along it and leave it, but never press into it.
static void Touch(void){
 static const float press[]={-.5f,-1/32.f,0,1/1024.f,1/512.f,1/256.f,1/128.f,1/64.f,1/32.f,.3f,30};int touch_ok=1,n,i,k;
 for(n=0;n<4;n++)for(i=0;i<11;i++)for(k=-2;k<=8;k+=k<1?1:7){	// two bits of air to one bit too deep, and much too deep
  int side=n&1?-1:1,got;float deep=k==8?1/32.f:k/1024.f,in=press[i];vec3_t o={11264,-14864,88},s,e,at,to;vec4_t pl[7];trace_t hit;physent_t *d=&pmove.physents[1];
  Setup(PMSRC_VERSION);Door(0,o,64,88);if(n&2)pmove.player_maxs[2]=45;PM_PortalAxes(d->angles,pl[1],pl[3],pl[5]);
  Brush(o[0]-32,o[1]-512,-512,o[0],o[1]+512,512);
  if(side>0)Brush(o[0],o[1]+40,-8,o[0]+512,o[1]+80,30);else Brush(o[0],o[1]-80,-8,o[0]+512,o[1]-40,30);
  s[0]=o[0]+12;s[1]=o[1]+side*(24+deep);s[2]=1/32.f;VectorCopy(s,e);e[0]-=1.4f;e[1]+=side*in;
  got=PM_DoorFront(d,pl,pmove.player_mins,pmove.player_maxs,s,e,1,&hit);
  if(k==8?got!=-1:in<=0||in<-deep?got!=0:in>-deep&&(got!=1||hit.fraction>1e-6f||hit.plane.normal[1]!=-side))touch_ok=0;	// in the air that is left he may move
  if(!touch_ok){printf("%g deep, pressing %g a tick: answer %d at %g\n",deep,in,got,got==1?hit.fraction:0);assert(touch_ok);}
  if(k==8)continue;
  // half a second against it: as the mover does, he keeps what does not go into the wall
  VectorCopy(s,at);s[0]=o[0]+15;at[0]=s[0];for(got=0;got<33;got++){
   int hits;VectorCopy(at,to);to[0]-=.4f;to[1]+=side*in;hits=PM_DoorFront(d,pl,pmove.player_mins,pmove.player_maxs,at,to,1,&hit);
   if(hits==1){to[1]=at[1];hits=PM_DoorFront(d,pl,pmove.player_mins,pmove.player_maxs,at,to,1,&hit);}
   if(hits){touch_ok=0;break;}
   VectorCopy(to,at);
  }
  if(at[0]>o[0]+3||side*(at[1]-s[1])>1/512.f)touch_ok=0;
  if(!touch_ok)printf("%g deep, pressing %g a tick: after %d ticks at %g beside it and %g along\n",deep,in,got,side*(at[1]-o[1])-24,at[0]-s[0]);
  assert(touch_ok);
 }
 checks++;
 // Is there room beside a wall that stands in front of the exit? Not in it, by however little: once clear of the door it would hold him.
 for(n=0;n<4;n++)for(k=-40;k<=40;k++){
  vec3_t o={n&1?11264:0,n&1?-14864:0,88},b,vel={250,0,0};int room,room_free_ok;Setup(PMSRC_VERSION);if(n&2)pmove.player_maxs[2]=45;Door(0,o,64,88);
  Brush(o[0]-32,o[1]-512,-512,o[0],o[1]+512,512);Brush(o[0]-512,o[1]-512,-64,o[0]+2048,o[1]+512,0);Brush(o[0],o[1]+40,0,o[0]+512,o[1]+104,300);
  VectorSet(b,o[0]+1,o[1]+24+k/1024.f,1/32.f);room=PM_TestPlayerPosition(b,true);room_free_ok=room==(k<0);
  if(room){memset(&player,0,sizeof(player));player.floor_ent=MOVER_NO_ENT;player.floor_normal[2]=1;player.grip=1;for(i=0;i<60;i++){vel[0]=250;Tick(b,vel,movevars.ticrate);}room_free_ok=room_free_ok&&b[0]>o[0]+100;}
  if(!room_free_ok)printf("%d of 1024 deep beside the exit: %s, half a second later %g away\n",k,room?"room":"no room",b[0]-o[0]);
  assert(room_free_ok);
 }
 checks++;
}
int main(int argc,char **argv){
 trace_t t;int v,n,z,off;
 setvbuf(stdout,NULL,_IONBF,0);
 if(argc>1){if(argv[1][0]=='s')Sill();else if(argv[1][0]=='t')Touch();else if(argv[1][0]=='j')Jamb();else Grid();return 0;}	// one part alone, for the controls that another check would stop first
 // A thing the server lists apart from the map, such as a prop, beside a door: no door may erase it, in whatever order the two
 // are listed, and a way corrected to fit through a turned door must not run into it.
 for(n=1;n<=2;n++)EACH_NUMBER(v){
  vec3_t o={0,0,0},a={12,46,-31},b={0,32,-31},straight={0,46,-31};
  Setup(v);pmove.player_maxs[2]=62;Door(0,o,64,64);pmove.numphysent=3;
  pmove.physents[n]=pmove.physents[1];
  pmove.physents[3-n]=(physent_t){.model=&propmodel,.info=2,.scale=1};
  propactive=0;t=PM_TurnTrace(a,b,&pmove.physents[n]);assert(t.fraction==1);checks++;
  propactive=1;t=PM_TurnTrace(a,straight,&pmove.physents[n]);assert(t.fraction==1);checks++;
  t=PM_TurnTrace(a,b,&pmove.physents[n]);assert(t.entnum==3-n && t.fraction==.75f);checks++;
  t=PM_PlayerTrace(a,b,1);assert(t.fraction==.75f);checks++;
  // Reverse the obstruction: only the original path hits it. The mover
  // must stop there, not select the door and guide through it instead.
  float took=0;vec3_t cross={-1,46,-31};pmove.world=&worldmodel;
  pmove.physents[n].portalexitwidth=64;pmove.physents[n].portaltransform[2][2]=1;
  pmove.physents[n].portaltransform[1][0]=1;
  propactive=2;t=PM_PlayerTracePortals(a,cross,1,&took);
  assert(!took&&t.entnum==3-n&&t.fraction==.75f);checks++;
  // The obstruction on the corrected segment must refuse the warp too.
  propactive=1;t=PM_PlayerTracePortals(a,cross,1,&took);
  assert(!took&&t.entnum==n&&t.endpos[0]>0);checks++;
  // The control for this block: 21, long out of use, is from before the rule, and there the order decides.
  movevars.sourceversion=21;t=PM_PlayerTrace(a,b,1);
  assert(n==2 ? t.fraction==1 : t.fraction==.75f);checks++;
 }
 propactive=0;
 // Not upright: what would follow the exit starts in solid there, so the trace has to stay where it stops without it.
 EACH_NUMBER(v)for(n=0;n<2;n++){
  vec3_t org,vel,end,fwd,from,out,at[2][2],to[2][2];trace_t two[2];
  for(off=0;off<2;off++){
   Tilted(n,v,org,vel);noexit=off;VectorScale(vel,0.015f,vel);VectorAdd(org,vel,end);
   to[off][0][0]=Cross(org,vel,out);VectorCopy(out,to[off][1]);
   two[off]=PM_PlayerTrace(org,end,1);
   if(off){int case_ok;AngleVectors(pmove.physents[1].angles,fwd,NULL,NULL);VectorMA(two[1].endpos,1/16.f,fwd,from);case_ok=!Free(from);assert(case_ok);checks++;}
   Tilted(n,v,org,vel);noexit=off;Bumps(org,vel,0.015f);VectorCopy(org,at[off][0]);
   Tilted(n,v,org,vel);noexit=off;Tick(org,vel,0.015f);VectorCopy(org,at[off][1]);
  }
  // Coming out of a door with way left asks only whether there is room at the end of the way. It has to be on this side.
  int nolaunder_ok=to[0][0][0]==to[1][0][0]&&!memcmp(to[0][1],to[1][1],sizeof(vec3_t))&&(n||to[0][1][0]-16>-64);
  if(!nolaunder_ok)printf("mover %d, exit %d: the crossing lets the player out at %g %g %g\n",v,n,to[0][1][0],to[0][1][1],to[0][1][2]);
  assert(nolaunder_ok);checks++;
  int stop_ok=!two[0].startsolid&&!two[0].allsolid&&two[0].fraction==two[1].fraction&&!memcmp(two[0].endpos,two[1].endpos,sizeof(vec3_t));
  assert(stop_ok);checks++;
  // And for one who is there already. Today's mover asks for room at the end of every way and stays where it was without it,
  // so it does not get through the wall even on a wrong answer: this one guards the mover, not the trace.
  int moved_ok=!memcmp(at[0][0],at[1][0],sizeof(vec3_t))&&!memcmp(at[0][1],at[1][1],sizeof(vec3_t))&&(n||(at[0][0][0]-16>-64&&at[0][1][0]-16>-64));
  assert(moved_ok);checks++;
 }
 // A hop leaving an exit with the hull's back still in the wall: without the carve exit it stops
 // where the back has cleared the plane (x 16.09), with it it goes on.
 EACH_NUMBER(v){vec3_t s={3,0,0.03125f},e={20,0,0.03125f};
  t=Upright(v,1,0,0,s,e);assert(fabs(t.endpos[0]-16.09375f)<.001f&&t.plane.normal[0]<-.99f);checks++;
  t=Upright(v,0,0,0,s,e);assert(t.fraction==1&&t.endpos[0]==20&&!t.startsolid);checks++;
  // A wall face inside the carve's 1/8 slop (enterable from the front) no longer stops it.
  t=Upright(v,0,.1f,0,s,e);int band_ok=t.fraction==1&&t.endpos[0]==20&&!t.startsolid;assert(band_ok);checks++;
  t=Upright(v,1,.1f,0,s,e);assert(t.fraction<1);checks++;
  // Past the slop the door cannot be entered from the front either: the stop stays, and is reported as one.
  t=Upright(v,0,.25f,0,s,e);int slop_ok=t.fraction<1;assert(slop_ok);checks++;
  // The rest is a real trace: a face 41 on stops the hull's front there.
  e[0]=40;t=Upright(v,0,0,41,s,e);assert(fabs(t.endpos[0]-(25-1/32.f))<.001f&&t.plane.normal[0]<-.99f&&!t.startsolid);checks++;
  // A blocked rest is charged its own progress: endpos projected on the move, below 1
  // (a 45-degree exit stopped by a face 41 on, where the nudge runs partly along the move).
  {vec3_t e={40,37,0.03125f},m,p;float pr;
   t=Upright(v,0,0,41,s,e);VectorSubtract(e,s,m);VectorSubtract(t.endpos,s,p);pr=DotProduct(p,m)/DotProduct(m,m);
   int charge_ok=t.fraction<1&&fabs(t.fraction-pr)<1e-6f&&t.plane.normal[0]<-.99f;assert(charge_ok);checks++;}
 }
 // Grazing exits, on the floor and in the air. A rest that went on along the move instead of
 // straight out of the door would skip most of such a move, and what stands beside the door with it.
 EACH_NUMBER(v)for(z=0;z<2;z++){
  float h=z?24:0.03125f;vec3_t o={0,0,88},s={16.1f,71,h},vel={3,3500,0},s4={12.22f,56,h},v4={261,2100,0};int jamb_ok,partition_ok;
  // An 8-deep jamb at the opening's +y edge: a step almost along it, and one that first
  // ends in the opening beside the jamb and then gets 3 u/s more forward.
  Setup(v);Door(0,o,88,88);Brush(-32,-512,-512,0,512,512);Brush(-512,-512,-64,512,512,0);Brush(0,88,-512,8,96,512);
  Tick(s,vel,0.015f);jamb_ok=s[1]+16<=88&&s[0]-16<8;assert(jamb_ok);checks++;
  Setup(v);Door(0,o,88,88);Brush(-32,-512,-512,0,512,512);Brush(-512,-512,-64,512,512,0);Brush(0,88,-512,8,96,512);
  Tick(s4,v4,0.015f);v4[0]+=3;Tick(s4,v4,0.015f);jamb_ok=s4[1]+16<=88&&s4[0]-16<8;assert(jamb_ok);checks++;
  // A wall face in the slop and a 2-thick partition beside the door: the rest stops at it.
  {vec3_t s={16.097f,70,h},vel={3,3500,0};
   Setup(v);Door(0,o,88,88);Brush(-32,-512,-512,0.1f,512,512);Brush(-512,-512,-64,512,512,0);Brush(0.1f,90,-512,64,92,512);
   Tick(s,vel,0.015f);partition_ok=s[1]+16<=90&&Free(s);
   if(!partition_ok)printf("mover %d: the player went from y 70 to %g, through a partition at 90\n",v,s[1]);
   assert(partition_ok);checks++;}
 }
 EACH_NUMBER(v){
  // A blocked rest whose start projects past the end (under 1/16 forward left) on a
  // sloped face still reports a fraction below 1, so the mover turns along the face.
  {vec3_t o={0,0,31},s={15.99f,0,0},e={16.14f,0.05f,0};
   Setup(v);Door(0,o,64,128);nhs=2;hsn[0][0]=1;hsn[0][1]=hsn[0][2]=0;hsd[0]=0;
   hsn[1][0]=-0.6f;hsn[1][1]=-0.8f;hsn[1][2]=0;hsd[1]=-32.122614f;
   t=PM_PlayerTrace(s,e,1);int blocked_ok=t.fraction<1&&t.plane.normal[1]<-.7f;assert(blocked_ok);checks++;}
 }
 // Ground in front of the opening, higher than its lower edge: it carries him while his back is still in the wall.
 EACH_NUMBER(v)for(n=0;n<2;n++){
  vec3_t at={0,100,Ground(n,0)-2},middle={0,0,movevars.standheight/2},vel={250,0,0},b,low;float share;
  Canal(v,n);int room_ok=!PM_TestPlayerPosition(at,true);
  // No room 2 under the ground: straight towards the middle of the opening, until his box is just clear of it.
  VectorCopy(at,b);room_ok=room_ok&&PM_DoorExitRoom(&pmove.physents[1],b,middle)&&b[2]>=Ground(n,0)&&b[2]<Ground(n,0)+.08f;
  share=(b[2]-at[2])/-(at[2]+middle[2]);room_ok=room_ok&&b[0]==0&&fabs(b[1]-100*(1-share))<.01f;assert(room_ok);checks++;
  VectorCopy(b,low);low[2]-=30;t=PM_PlayerTrace(b,low,1);
  int stands_ok=!t.startsolid&&t.endpos[2]>=Ground(n,0)&&t.plane.normal[2]>.9f;assert(stands_ok);checks++;
  // Out over the ground, and from out there in again to where the door itself stops him.
  for(z=0;z<2;z++){
   int walks_ok=1;vel[0]=z?-250:250;vel[1]=vel[2]=0;if(z){VectorSet(b,40,30,Ground(n,40)+.1f);}
   memset(&player,0,sizeof(player));player.floor_ent=MOVER_NO_ENT;player.floor_normal[2]=1;player.grip=1;
   for(off=0;off<60;off++){vel[0]=z?-250:250;Tick(b,vel,movevars.ticrate);if(b[2]<Ground(n,b[0])-.05f)walks_ok=0;}
   walks_ok=walks_ok&&(z?b[0]<1:b[0]>32);
   if(!walks_ok)printf("mover %d, %s ground, %s: he is at x %g z %g, the ground at %g\n",v,n?"rising":"flat",z?"in":"out",b[0],b[2],Ground(n,b[0]));
   assert(walks_ok);checks++;
  }
 }
 Sill();
 // A pillar 64 deep in front of it: who stands on it, his back in the wall, does not sink in, and nobody is let out inside it.
 EACH_NUMBER(v){
  vec3_t top={8,130,0.03125f},down={8,130,-60},in={0,130,-30},way={3,0,0},out;
  Canal(v,0);Brush(0,100,-512,64,164,0);
  t=PM_PlayerTrace(top,down,1);int pillar_ok=t.fraction<1e-3f&&!t.startsolid&&t.plane.normal[2]==1&&!Cross(in,way,out);assert(pillar_ok);checks++;
  // A ledge 2 deep beside him: he is past its depth when he gets there, but not all of him. The other way round as well.
  vec3_t from={1,50,30},to={11,110,30};
  for(n=0;n<2;n++){
   Canal(v,0);Brush(0,100,-512,2,164,512);if(n){from[0]=11;to[0]=1;}
   t=PM_PlayerTrace(from,to,1);int ledge_ok=!t.startsolid&&fabs(t.endpos[1]-(84-1/32.f))<.01f&&t.plane.normal[1]==-1;assert(ledge_ok);checks++;}
 }
 // A door past the slop behind its wall's face, and a floor door half a unit under its floor: nobody is let out into what is
 // in front, and who is there already does not move.
 EACH_NUMBER(v){
  vec3_t s={3,0,0.03125f},e={20,0,0.03125f},at={0,0,0.03125f},fwd={3,0,0},none;
  t=Upright(v,0,.25f,0,s,e);int refused_ok=t.startsolid&&!Cross(at,fwd,none);assert(refused_ok);checks++;
  vec3_t org,vel,way,out,was;Tilted(2,v,org,vel);VectorScale(vel,0.015f,way);VectorCopy(org,was);
  int deep_ok=!Cross(org,way,out)&&!PM_TestPlayerPosition(org,true);Tick(org,vel,0.015f);
  deep_ok=deep_ok&&!memcmp(org,was,sizeof(vec3_t));assert(deep_ok);checks++;
 }
 // Nothing in front inside the opening, a floor and two walls level with its edges: the same answers with the rule as without,
 // also where the solids are turned props.
 {unsigned seed=1;int same_ok=1,used=0;
#define RND(a,b) ((a)+((b)-(a))*((seed=seed*1103515245u+12345u)>>16&0x7fff)/32767.f)
 EACH_NUMBER(v)for(n=0;n<4000;n++){
  vec3_t o={0,0,88},s={RND(-.02f,18),RND(-48,48),n&1?.03125f:RND(-.03f,60)},e;trace_t two[2];int room[2];
  VectorSet(e,s[0]+RND(-20,20),s[1]+(n&2?0:RND(-30,30)),s[2]+(n&4?0:RND(-20,20)));turned=n>>4&1;
  for(off=0;off<2;off++){
   Setup(v);Door(0,o,64,88);Brush(-32,-512,-512,n&8?.1f:0,512,512);Brush(-512,-512,-64,512,512,0);
   Brush(0,64,-64,512,80,512);Brush(0,-80,-64,512,-64,512);nofront=off;
   room[off]=PM_TestPlayerPosition(s,true);two[off]=PM_PlayerTrace(s,e,1);
  }
  used+=room[0]&&two[0].fraction>0;nofront=turned=0;
  if(room[0]!=room[1]||two[0].fraction!=two[1].fraction||two[0].startsolid!=two[1].startsolid||memcmp(two[0].endpos,two[1].endpos,sizeof(vec3_t))||memcmp(&two[0].plane,&two[1].plane,sizeof(plane_t)))same_ok=0;
 }
 assert(same_ok&&used>8000);checks++;}
 Touch();Jamb();Fine();Grid();
 printf("PASS %d carve-exit checks with movements %d to %d: flush and band exits continue, past the slop and at an obstacle they stop, ground and pillars in front carry him, tilted and grazing exits carry nobody through a wall\n",checks,PMSRC_OLDMOVER+1,PMSRC_VERSION);
 return 0;
}
'''


def settings(common):
    """The engine's own names, numbers, box sweep and settings struct that the code taken from it goes by."""
    pmove = (common/'pmove.h').read_text()
    start = pmove.index('typedef struct {\n\t//standard quakeworld')
    names = ('PM_CONTACT_', 'PM_PORTAL_CONTACT', 'PMSRC_', 'PHYSMODE_', 'PMSLIDE_ACTIVE', 'BUTTON_NOCLIP_SMOOTH', 'PMPROFILE_', 'PM_ProfileHL2')
    lines = pmove.splitlines() + (common/'pm_ag.h').read_text().splitlines()
    return ('typedef unsigned char qbyte;\n'
            + ''.join(line+'\n' for line in lines if line.startswith(tuple('#define '+n for n in names)))
            + (common/'box_sweep.h').read_text()
            + pmove[start:pmove.index('} movevars_t;', start)] + '} movevars_t;\n')


def door_front(text):
    """What the cut asks about the things in front of a door, with its two lengths."""
    return (''.join(line+'\n' for line in text.splitlines() if line.startswith('#define PM_DOOR_'))
            + function(text, 'static int PM_DoorFront('))


FRONT = 'int before = PM_DoorFront('


def program(common):
    """Everything of the engine that the test runs, over the stand-ins above."""
    text = {n: (common/n).read_text() for n in ('mathlib.c', 'pmovetst.c', 'pmove.c', 'pm_mover.c', 'pm_player_test.c')}
    code = PREFIX + settings(common) + TYPES + r'''
// A contact-only trace here is a bug: all test doors are linked.
#define PM_ContactWallInset(p,f,s) (abort(),0.f)
#define PM_ContactPortalHit(...) (abort(),0)
#define PM_ContactWallTrace(...) (abort(),0)
#define PM_ContactWallHull(p,a,b,mn,mx) ((void)(mn),(void)(mx),abort(),0)
static int noexit;	// 1: the trace stops at the end of the opening, as it did before the carve exit
static int nofront;	// 1: the opening is cut into what stands in front of it as well, as it was before Patch 3063
'''
    # The production scratch fields now live in pmt_ctx. One test mover.
    code += 'static float pm_carveexit_frac=-1; static vec3_t pm_carveexit_dir; static int pm_carveexit_depth; static qboolean pm_jambheld;\n'
    code += 'qboolean PM_TestPlayerPosition (vec3_t pos, qboolean ignoreportals);\n'

    def take(name, *signatures):
        return ''.join(function(text[name], s) for s in signatures)
    code += take('mathlib.c', 'void QDECL VectorAngles(', 'void QDECL AngleVectors (')
    code += take('pmovetst.c', 'void PM_PortalAxes(') + door_front(text['pmovetst.c'])
    code += take('pmovetst.c', 'static void PM_PortalCSG(', 'static qboolean PM_WorldOnlyCarve(',
                 'qboolean PM_TestPlayerPosition (', 'qboolean PM_AnyPortals (', 'qboolean PM_JambHeld (', 'static trace_t PM_CarveExitRest(',
                 'static trace_t PM_TraceHullInternal(', 'trace_t PM_TurnTrace(', 'trace_t PM_PlayerTraceWithContact (vec3_t start',
                 'trace_t PM_PlayerTrace (vec3_t start')
    armed = 'if (hitplane == 0 && movevars.sourceversion >= 6)'
    assert code.count(armed) == 1
    code = code.replace(armed, armed[:-1] + ' && !noexit)')
    assert code.count(FRONT) == 1
    code = code.replace(FRONT, FRONT.replace('PM_DoorFront(', 'nofront ? 0 : PM_DoorFront('))
    code += r'''
#define PM_ContactPortalGuide(t,m,e) (abort(),-1)
#define PM_ContactCenterFloorExit(p,t,e,v) abort()
static int PM_PortalTransform(void *w,physent_t *pe,vec3_t org,vec3_t move,vec3_t newang,vec3_t newvel,vec3_t neweye,vec3_t tight);
#define Con_DPrintf(...) ((void)0)
#define VectorLength(v) sqrtf(DotProduct(v,v))
'''
    code += take('pmove.c', 'qboolean PM_DoorExitRoom(', 'static qboolean PM_FitTurn(', 'trace_t\tPM_PlayerTracePortals(')
    code += MOVER
    code += take('pm_mover.c', 'static float PMMover_Or (', 'static qboolean PMMover_Ahop (', 'static void PMMover_Rules (',
                 'static void PMMover_SetBox (', 'static void PMMover_Nothing (', 'static void PMMover_Inside (',
                 'static void PMMover_Answer (', 'static qboolean PMMover_Room (', 'static void PMMover_CheckEnd (',
                 'static void PMMover_Lend (', 'static trace_t PMMover_Trace (', 'static qboolean PMMover_WayDownOpen (',
                 'static void PMMover_Sweep (', 'static void PMMover_TurnCarry (', 'static int PMMover_Through (',
                 'static int PMMover_Fits (', 'void PMMover_Begin (', 'static void PMMover_MakeTick (')
    code += take('pm_player_test.c', 'void PMPlayer_TestSettings (', 'static void PT_Player (')
    return code


def mover(cc, common, out, env):
    """Compiles the mover's own files, which need nothing of the engine. Returns the object files."""
    def one(source):
        obj = out/(source.stem+'.o')
        subprocess.run([cc, '-std=gnu11', '-O2', '-Wall', '-DMOVER_STANDALONE', '-c', str(source), '-o', str(obj)], env=env, check=True)
        return str(obj)
    with ThreadPoolExecutor() as pool:
        return list(pool.map(one, sorted(common.glob('mover_*.c'))))


NUDGE = '\tVectorMA(total.endpos, 1/16.0, pm_carveexit_dir, from);\n'
CHARGE = '\t\trest.fraction = mm > 0 ? min(nextafterf(1, 0), max(f, DotProduct(p, m) / mm)) : f;\n'
# On the move's own line, as far as takes the box 1/32 clear of the opening.
ALONG = ('\t{ vec3_t d; float kk; VectorSubtract(end, total.endpos, d); kk = DotProduct(d, pm_carveexit_dir);\n'
         '\t  kk = kk > 1/16.0 ? (1/16.0) / kk : 1; VectorMA(total.endpos, kk, d, from); }\n')
JAMBS = 'jambs = linked && movevars.sourceversion >= 21'
LEGS = 'legs = 8;'
EDGE = '#define PM_DOOR_EDGE\t(3/64.0f)'
TURNED = 'bih_turnback = 1;'
STRETCH = '\t\tfor (i = 0; i < 3; i++)\n\t\t\tif (start[i] != end[i])\n'
MIDDLE = 'float middle = 0.5f * (a[i] + b[i]);'
UPTO = 'end, bestfrac, &front)'
TOUCH = '#define PM_DOOR_TOUCH\t(1/128.0f)'
AHEAD = '#define PM_DOOR_AHEAD\t16'
PLACE = ' && !VectorEquals(start, end))'

# name: (text in the engine's code, or several, what it becomes, the checks it may fail at, what it shows)
CONTROLS = {
    'negative_launder': ('\tif (rest.startsolid || rest.allsolid)\n\t\treturn total;\n', '', ['nolaunder_ok'],
                         'without the return for a rest in solid a crossing ends behind a wall'),
    'negative_band': (NUDGE, '\tVectorCopy(total.endpos, from);\n', ['band_ok'],
                      'restarting at the stop stays inside the slop'),
    'negative_line': (NUDGE, ALONG, ['jamb_ok', 'partition_ok'],
                      'restarting along the move skips a grazing move'),
    'negative_clamp': (CHARGE, CHARGE.replace('min(nextafterf(1, 0), ', 'min(1, '), ['blocked_ok'],
                       'clamping the charge to 1 reports a blocked rest as a full move'),
    'negative_charge': (CHARGE, '\t\trest.fraction = f + (1 - f) * rest.fraction;\n', ['charge_ok'],
                        'charging f + (1-f) * rest misses the nudge'),
    'negative_jambs': (JAMBS, JAMBS.replace('linked', '0 && linked'), ['jamb_ok', 'partition_ok'],
                       'measuring the sides of the opening at the middle of the box lets it into what stands beside'),
    'negative_front': ('int before = nofront ? 0 : ', 'int before = 1 ? 0 : ', ['room_ok'],
                       'without the look at what stands in front there is room under the ground'),
    'negative_still': (LEGS, 'legs = 1;', ['ledge_ok'],
                       'looking only along the move misses a thin ledge beside him'),
    'negative_stretch': ((STRETCH, MIDDLE, UPTO), (STRETCH.replace('start[i] != end[i]', '0'), 'float middle = b[i];', 'end, 1, &front)'), ['sill_ok'],
                         'one box for the whole move, cut as at its end, lets him sink where a side passes a border on the way'),
    'negative_touch': (TOUCH, TOUCH.replace('1/128.0f', '0'), ['touch_ok'],
                       'a box on the face of a wall to the last bit counts as inside it and is held'),
    'negative_nearer': (AHEAD, AHEAD.replace('16', '1'), ['touch_ok'],
                        'without looking further along he creeps into the wall he touches'),
    'negative_place': (PLACE, ')', ['room_free_ok'],
                       'a touch let through at the landing as well puts him a little inside a pillar, and there he stays'),
    'negative_edge': (EDGE, EDGE.replace('3/64.0f', '-1.0f'), ['moved_ok', 'same_ok'],
                      'counting a floor level with the edge changes the answers at every plain door'),
    'negative_turned': (TURNED, 'bih_turnback = 0;', ['same_ok'],
                        'a cut box meets a prop turned by 90 degrees too early, its width and depth swapped'),
    'negative_jambheld': ('	pm_jambheld |= rest.startsolid || rest.allsolid;\n', '', ['jamb_touch_ok'],
                            'who comes out of an exit along a wall he touches to the last bit is held there'),
}
# These run one part of the test alone; another check would stop them first.
ALONE = {'negative_stretch': 'sill', 'negative_touch': 'touch', 'negative_nearer': 'touch', 'negative_place': 'touch', 'negative_jambheld': 'jamb'}
# These two must be caught by the corridor grid as well, on its own: it is no use if it catches nothing.
GRID_TOO = ('negative_line', 'negative_jambs')


def compiler(cc):
    """The given compiler; the default, a Windows path, gives way to gcc where it does not exist."""
    return cc if Path(cc).exists() or shutil.which(cc) else 'gcc'


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--engine', type=Path, required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--cc', default='C:/msys64/ucrt64/bin/gcc.exe')
    a = ap.parse_args()
    cc = compiler(a.cc)
    common = a.engine/'engine/common'
    a.out.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    if Path(cc).name != cc:
        env['PATH'] = str(Path(cc).parent)+os.pathsep+env.get('PATH', '')
    code = program(common)
    objects = mover(cc, common, a.out, env)

    def run(arm):
        armcode = code
        if arm in CONTROLS:
            old, new = CONTROLS[arm][:2]
            for o, n in [(old, new)] if isinstance(old, str) else zip(old, new):
                assert armcode.count(o) == 1, arm
                armcode = armcode.replace(o, n)
        src = a.out/('portal_carveexit_'+arm+'.c')
        src.write_text(armcode + TEST)
        exe = src.with_suffix('.exe')
        subprocess.run([cc, '-std=gnu11', '-O2', '-Wall', '-Wno-unused-function', '-Wno-unused-variable',
                        '-Wno-unused-but-set-variable', '-Wno-misleading-indentation',
                        '-DMOVER_STANDALONE', '-I', str(common), str(src), *objects, '-o', str(exe), '-lm'], env=env, check=True)
        runs = [subprocess.run([str(exe), *more], env=env, capture_output=True) for more in ([[], ['grid']] if arm in GRID_TOO else [[ALONE[arm]]] if arm in ALONE else [[]])]
        (a.out/(arm+'.log')).write_bytes(b''.join(p.stdout+p.stderr for p in runs))
        return runs

    with ThreadPoolExecutor() as pool:
        results = dict(zip(['subject', *CONTROLS], pool.map(run, ['subject', *CONTROLS])))
    p = results['subject'][0]
    assert p.returncode == 0, (p.stdout+p.stderr).decode()
    print(p.stdout.decode().strip())
    for arm, (_, _, names, shows) in CONTROLS.items():
        for p, wanted in zip(results[arm], (names, ['grid_ok'])):
            failed = next((n for n in wanted if n.encode() in p.stderr), None)
            assert p.returncode != 0 and failed, arm + ': ' + (p.stdout+p.stderr).decode()
            said = p.stdout.decode().replace('\r', '').strip().splitlines()
            print('PASS control %s: %s, fails %s%s' % (arm[9:], shows, failed, ' (' + said[0] + ')' if said else ''))


if __name__ == '__main__':
    main()
