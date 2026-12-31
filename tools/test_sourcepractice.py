#!/usr/bin/env python3
"""Exercise the exact native slow-practice pose-ring functions and math primitives.

Literal core, adapter transition predicate and render-expression controls only;
controlled traces/scalars are not collision-world, packet or deployment proof.
Native builds and the owner's precise in-game roof check cover those separately.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess

TEST = r'''
static void near(float a,float b) {assert(fabsf(a-b)<.0001f);}
int main(int argc,char **argv) {
 sourcepracticelerp_t s={0},saved;
 vec3_t p={0,0,0},v={100,0,0},out={-999,-999,-999};
 int i;float t;
 if(argc>1 && !strcmp(argv[1],"tick-grid")) {
  /* 2000 u/s at .5 = 1 unit per wall ms. Skip one snapshot; alternate
     20/40 ms spacing, then a 55/5 ms pair beyond the spare packet. */
  for(int mode=0;mode<5;mode++) {
   double delay=native_delay(.015f,.5f);float eye=0,last=0,peak=0;
   int next=0,steps=0,held=0;
   memset(&s,0,sizeof(s));p[0]=0;v[0]=2000;
   assert(CL_SourcePracticeRebase(&s,1,.015f,.5f,p));
   for(i=0;i<=600;i++) {
    double now=1+.001*i;
    int arrival=next*30+((mode==1||mode==4)?(next%2)*10:mode==2&&next==4?25:0);
    steps=0;
    if(i==arrival) {
     steps=(mode==3&&next==5)?2:1;
     p[0]=next*30;next+=(mode==3&&next==3)?2:1;
    }
#if HAS_TICK_GRID
    assert(CL_SourcePracticeFrame(&s,now,now-delay,.015f,.03f,next,mode==4?0:steps,p,v,64,out,&eye));
#else
    (void)steps;
    assert(native_push_height(&s,now,p,v,.03f,64));
    assert(native_sample_height(&s,now-delay,out,&eye));
#endif
    assert(out[0]<=p[0]+.001f);
    if(i>60) {
     float d=out[0]-last;
     peak=fmaxf(peak,d);held+=d<.001f;
     if(d<-.001f || (mode!=2&&mode!=3&&fabsf(d-1)>.002f) || d>1.09f) {
      printf("FAIL mode %d t%d: expected steady pace or bounded recovery, got %.4f units/ms\n",mode,i,d);return 2;
     }
    }
    last=out[0];
   }
   if(mode==2||mode==3)assert(held>0 && held<20);
   near(eye,64);printf("PASS mode %d: peak %.4f units/ms held %dms\n",mode,peak,held);
  }
  return 0;
 }
 if(argc>1 && !strcmp(argv[1],"clock-rates")) {
#if HAS_TICK_GRID
  /* One simulated tick doesn't usually divide an integer count of packets.
     At high render rates an unchanged packet is read many times. */
  float scales[]={.1f,.25f,.333f,.75f,.95f};
  for(int hz=0;hz<2;hz++)for(int n=0;n<5;n++) {
   float tick=hz?.010f:.015f,scale=scales[n],interval=tick/scale,eye=0;
   double t0=25000,delay=native_delay(tick,scale),arrival=0;
   float last=0;int packet=0,completed=0;
   memset(&s,0,sizeof(s));p[0]=0;v[0]=1000;
   assert(CL_SourcePracticeRebase(&s,t0,tick,scale,p));
   for(i=0;i<3500;i++) {
    double elapsed=i*.001;
    int steps=0;
    if(elapsed>=arrival) {
     int total=(int)floor(packet*(double)scale+.00001);
     steps=total-completed;completed=total;p[0]=tick*1000*completed;
     arrival=++packet*(double)tick;
    }
    assert(CL_SourcePracticeFrame(&s,t0+elapsed,t0+elapsed-delay,tick,interval,packet,steps,p,v,64,out,&eye));
    if(i>delay*1000+5 && fabsf((out[0]-last)-scale)>.003f) {
     printf("FAIL %.3f tick %.3f at %dms: pace %g\n",scale,tick,i,out[0]-last);return 2;
    }
    last=out[0];
   }
  }
  puts("PASS 10 and 15 ms ticks, .1/.25/.333/.75/.95, long uptime, 1000 fps and ring wrap");return 0;
#else
  puts("UNAVAILABLE no tick grid");return 77;
#endif
 }
 if(argc>1 && !strcmp(argv[1],"park-release")) {
#if HAS_TICK_GRID
  float eye=64;
  p[0]=500;v[0]=2000;
  s.parked=true;
  assert(CL_SourcePracticeRebase(&s,1,.015f,.5f,p));
  p[0]=530;
  for(i=0;i<=30;i++) {
   assert(CL_SourcePracticeFrame(&s,1+i*.001,.955+i*.001,.015f,.03f,1,0,p,v,64,out,&eye));
   near(out[0],500+i);
  }
  assert(!s.parked && s.count==2);
  assert(CL_SourcePracticeFrame(&s,1.090,1.045,.015f,.03f,2,0,p,v,64,out,&eye));
  near(out[0],530);
  /* Unchanged WALK at the held feet then two completed moves together.
     The last parked ack must survive Rebase and supply the whole span. */
  memset(&s,0,sizeof(s));s.parked=true;s.poseack=41;p[0]=500;
  assert(CL_SourcePracticeRebase(&s,2,.015f,.5f,p) && s.poseack==41);
  p[0]=560;
  for(i=0;i<=60;i++) {
   assert(CL_SourcePracticeFrame(&s,2+i*.001,1.955+i*.001,.015f,.03f,45,i?0:2,p,v,64,out,&eye));
   if(fabsf(out[0]-(500+i))>.001f){printf("FAIL coalesced release at %dms: %g, expected %d\n",i,out[0],500+i);return 2;}
  }
  /* No unchanged WALK was rendered (poseack 0, no tagged count): the first
     moved packet already holds two ticks. Pace them from the distance. */
  memset(&s,0,sizeof(s));s.parked=true;p[0]=500;
  assert(CL_SourcePracticeRebase(&s,3,.015f,.5f,p));
  p[0]=560;
  for(i=0;i<=60;i++) {
   assert(CL_SourcePracticeFrame(&s,3+i*.001,2.955+i*.001,.015f,.03f,45,0,p,v,64,out,&eye));
   if(fabsf(out[0]-(500+i))>.001f){printf("FAIL untagged coalesced release at %dms: %g, expected %d\n",i,out[0],500+i);return 2;}
  }
  /* One untagged tick whose feet moved more than its sent velocity explains:
     an air unduck (+8.5 z at 100 u/s) is still one tick; a wall-clipped
     velocity (30 units moved, 300 u/s sent) is paced over at most two. */
  {
   struct {float speed,dx,dz,end;int ms;const char *name;} c[]={
    {100,1.5f,8.5f,501.5f,30,"air unduck"},{300,30,0,530,60,"wall clip"}};
   for(int k=0;k<2;k++) {
    memset(&s,0,sizeof(s));s.parked=true;p[0]=500;p[1]=p[2]=0;v[0]=c[k].speed;v[1]=v[2]=0;
    assert(CL_SourcePracticeRebase(&s,4+k,.015f,.5f,p));
    p[0]=500+c[k].dx;p[2]=c[k].dz;
    for(i=0;i<=c[k].ms;i++)
     assert(CL_SourcePracticeFrame(&s,4+k+i*.001,3.955+k+i*.001,.015f,.03f,45,0,p,v,64,out,&eye));
    if(fabsf(out[0]-c[k].end)>.001f){printf("FAIL %s release: %g at %dms, expected %g\n",c[k].name,out[0],c[k].ms,c[k].end);return 2;}
   }
   p[1]=p[2]=0;v[0]=2000;v[1]=v[2]=0;
  }
  puts("PASS held feet to one or two known or untagged ticks without a second hold or extrapolation");return 0;
#else
  puts("UNAVAILABLE no parked state");return 77;
#endif
 }
 if(argc>1 && !strcmp(argv[1],"ack-steps")) {
#if HAS_TICK_GRID
  test_ack_steps();return 0;
#else
  puts("UNAVAILABLE no tick tags");return 77;
#endif
 }
 if(argc>1 && !strcmp(argv[1],"posture-eye")) {
  vec3_t mins={-16,-16,0},maxs={16,16,62};int stand,duck,wrong;
  stand=COM_EncodeSize(mins,maxs);maxs[2]=45;duck=COM_EncodeSize(mins,maxs);
  mins[0]=-24;maxs[0]=24;wrong=COM_EncodeSize(mins,maxs);
  assert(!native_transition_guard(64,64,stand,stand,0));
  if(native_transition_guard(64,63.9f,stand,stand,0)) {
   puts("FAIL ordinary eye-height change discards moving slow-camera history");return 2;
  }
  assert(!native_transition_guard(64,47,stand,duck,0));
  assert(native_transition_guard(64,47,stand,wrong,0));
  assert(native_transition_guard(64,63.9f,stand,stand,EF_TELEPORT_BIT));
#if HAS_PAIRED_EYE
  float eye;vec3_t feet={0,0,0};
  assert(native_push_height(&s,1,feet,vec3_origin,.03f,64));
  assert(native_push_height(&s,1.03,feet,vec3_origin,.03f,47));
  assert(s.count>=2);assert(native_sample_height(&s,1.015,out,&eye));near(out[0],0);near(eye,55.5f);
  memset(&s,0,sizeof(s));assert(native_push_height(&s,1,p,v,.03f,64));p[0]=3;
  assert(native_push_height(&s,1.03,p,v,.03f,47));assert(native_sample_height(&s,1.015,out,&eye));near(out[0],1.5f);near(eye,55.5f);
  view_sampleheight=47;near(native_stair_view(0,0,0,true),47);view_sampleheight=64;
  s.vieworg[0]=1.5f;s.viewheight=55.5f;s.tick=.015f;s.scale=.5f;
  native_release_height(&s,2,p,(vec3_t){0,0,-1},0,47);
  assert(native_release_view_height(&s,2,p,(vec3_t){0,0,-1},0,out,47,&eye));near(out[0],1.5f);near(eye,55.5f);
  puts("PASS ordinary eye/duck transition retains history; eye-only changes sample with feet, render uses sampled eye, speed1 release retains paired eye; wrong hull and teleport still snap");return 0;
#else
  puts("FAIL no paired eye sample");return 2;
#endif
 }
 if(argc>1 && !strcmp(argv[1],"idle-eye")) {
#if HAS_PAIRED_EYE
  int moving;float eye;vec3_t feet={0,0,0};
  for(moving=0;moving<2;moving++) {
   memset(&s,0,sizeof(s));feet[0]=0;
   assert(native_push_height(&s,1,feet,vec3_origin,.03f,64));
   assert(native_push_height(&s,9,feet,vec3_origin,.03f,64));assert(s.count==1);
   feet[0]=moving?1.5f:0;
   assert(native_push_height(&s,10,feet,moving?v:vec3_origin,.03f,51));
   assert(native_sample_height(&s,9.955,out,&eye));
   if(fabsf(out[0])>.0001f||fabsf(eye-64)>.0001f) {
    printf("FAIL idle-to-eye transition bypasses stationary hold: moving=%d x=%g eye=%g expected0,64\n",moving,out[0],eye);return 2;
   }
   assert(native_sample_height(&s,9.985,out,&eye));near(out[0],feet[0]*.5f);near(eye,57.5f);
   assert(native_sample_height(&s,10,out,&eye));near(out[0],feet[0]);near(eye,51);
  }
  puts("PASS long-idle eye-only and moving-eye changes retain paired stationary hold then interpolate over the final tick");return 0;
#else
  puts("FAIL no paired eye sample");return 2;
#endif
 }
 if(argc>1 && !strcmp(argv[1],"posture-floor")) {
  vec3_t mins={-16,-16,-24},maxs={16,16,38};int stand,duck;
  stand=COM_EncodeSize(mins,maxs);maxs[2]=21;duck=COM_EncodeSize(mins,maxs);
  if(!native_transition_guard(64,47,stand,duck,0)) {
   puts("FAIL translated non-Source floor hull is accepted as an ordinary duck transition");return 2;
  }
  mins[2]=0;maxs[2]=62;stand=COM_EncodeSize(mins,maxs);maxs[2]=45;duck=COM_EncodeSize(mins,maxs);
  assert(!native_transition_guard(64,47,stand,duck,0));
  puts("PASS translated hull still snaps while actual zero-floor Source duck retains paired history");return 0;
 }
 if(argc>1 && !strcmp(argv[1],"scale-rebase")) {
#if HAS_TRANSITIONS
  float scales[]={.1f,.25f,.5f,.75f};int j,k;
  for(j=0;j<4;j++)for(k=0;k<4;k++) {
   vec3_t anchor={10,20,30},end={15,30,40};double target;
   memset(&s,0,sizeof(s));s.tick=.015f;s.scale=scales[j];
   assert(CL_SourcePracticePush(&s,1,p,v,.015f/scales[j]));
   assert(CL_SourcePracticeRebase(&s,2,.015f,scales[k],anchor));
   assert(s.count==1);assert(CL_SourcePracticePush(&s,2,end,v,.015f/scales[k]));
   target=2-CL_SourcePracticeDelay(.015f,scales[k]);
   assert(CL_SourcePracticeSample(&s,target,out));for(i=0;i<3;i++)near(out[i],anchor[i]);
   assert(CL_SourcePracticeSample(&s,target+.004,out));
   for(i=0;i<3;i++)assert(out[i]>anchor[i]&&out[i]<end[i]);
  }
  puts("PASS all16 slow-scale transitions rebase at last drawn feet and advance within known endpoints");return 0;
#else
  puts("UNAVAILABLE continuity helpers in retained source; not a runtime counterexample");return 77;
#endif
 }
 if(argc>1 && !strcmp(argv[1],"scale-release")) {
#if HAS_TRANSITIONS
  vec3_t feet={20,0,16},gravity={0,0,-1};
  s.tick=.015f;s.scale=.5f;s.vieworg[0]=10;s.vieworg[2]=1;
  CL_SourcePracticeRelease(&s,2,feet,gravity,-15);
  assert(s.releasing&&!s.count);assert(CL_SourcePracticeReleaseView(&s,2,feet,gravity,-15,out));
  near(out[0],10);near(out[2],1);
  feet[0]=24;assert(CL_SourcePracticeReleaseView(&s,2.04,feet,gravity,-15,out));near(out[0],19);near(out[2],1);
  assert(!CL_SourcePracticeReleaseView(&s,2.08,feet,gravity,-15,out));assert(!s.releasing);
  puts("PASS speed1 immediately uses normal prediction while camera offset retires continuously with classic stair height");return 0;
#else
  puts("UNAVAILABLE continuity helpers in retained source; not a runtime counterexample");return 77;
#endif
 }
 if(argc>1 && !strcmp(argv[1],"short-reset")) {
#if HAS_RESET_MARKER
  vec3_t old={12,0,0},dest={10,0,0};
  assert(native_reset_marker(0,EF_TELEPORT_BIT));assert(native_reset_marker(EF_TELEPORT_BIT,0));
  assert(!native_reset_marker(EF_TELEPORT_BIT,EF_TELEPORT_BIT));
  assert(!native_reset_marker(1,2));
  native_reset_view(&s,old,dest,3);VectorAdd(old,s.viewoffset,out);
  near(out[0],10);assert(s.blocked&&s.hasoffset&&s.haveview&&!s.count&&!s.releasing);
  puts("PASS existing native spatial effect bit snaps a two-unit placement, rejects duplicate/nonspatial effects and cancels old history");return 0;
#else
  puts("UNAVAILABLE reset marker in retained source; not a runtime counterexample");return 77;
#endif
 }
 if(argc>1 && !strcmp(argv[1],"render-consumer")) {
  vec3_t desired={10,20,30},earlier={15,25,35},current={12,22,32};
  native_render_consumer(desired,earlier,current,out);
  for(i=0;i<3;i++)if(fabsf(current[i]+out[i]-desired[i])>.0001f) {
   puts("FAIL cached predictor-relative delta moves an acknowledged endpoint when simorg refreshes before render");return 2;
  }
  puts("PASS actual render consumer retains the absolute endpoint across a later simorg refresh");return 0;
 }
 if(argc>1 && !strcmp(argv[1],"idle-resume")) {
  assert(CL_SourcePracticePush(&s,1,p,v,.15f));p[0]=10;
  assert(CL_SourcePracticePush(&s,1.15f,p,vec3_origin,.15f));
  assert(CL_SourcePracticePush(&s,1.4f,p,vec3_origin,.15f));p[0]=20;
  assert(CL_SourcePracticePush(&s,1.45f,p,v,.15f));
  assert(CL_SourcePracticeSample(&s,1.285f,out));
  if(fabsf(out[0]-10)>.0001f) {printf("FAIL idle resumes by moving backward: x=%g expected10\\n",out[0]);return 2;}
  assert(CL_SourcePracticeSample(&s,1.1f,out));near(out[0],10*(.1f/.15f));
  puts("PASS motion-stop-idle-resume preserves earlier segment and stationary endpoint");return 0;
 }
 if(argc>1 && !strcmp(argv[1],"teleport")) {
  vec3_t diagonal={100,100,0},edge={128,0,0},beyond={129,0,0};
  if(!native_jump_guard(diagonal)) {puts("FAIL diagonal teleport100,100 is not spherical128 snap");return 2;}
  assert(!native_jump_guard(edge));assert(native_jump_guard(beyond));
  puts("PASS actual native adapter uses the existing spherical128 teleport boundary");return 0;
 }
 if(argc>1 && !strcmp(argv[1],"stair-view")) {
  float classic=native_stair_view(16,-16,-15,false);
  float active=native_stair_view(16,-16,-15,true);
  near(classic,65);
  if(active<64) {printf("FAIL delayed step combines current stair correction: viewZ=%g expected>=64\\n",active);return 2;}
  near(active,64);
  puts("PASS actual view integration does not apply a future stair correction to delayed feet");return 0;
 }
 if(argc>1 && !strcmp(argv[1],"stair-entry")) {
#if HAS_PRACTICE_ENTRY
  vec3_t feet={0,0,16},gravity={0,0,-1},anchor;
  CL_SourcePracticeEntry(feet,gravity,-15,anchor);near(anchor[2],1);
  near(native_stair_view(16,anchor[2]-16,-15,true),native_stair_view(16,0,-15,false));
  puts("PASS entering interpolation preserves the already-presented stair height");return 0;
#else
  puts("UNAVAILABLE entry helper in retained revision; not a runtime counterexample");return 77;
#endif
 }
 if(argc>1 && !strcmp(argv[1],"save-epoch")) {
#if HAS_SAVE_EPOCH
  assert(!CL_SourcePracticeSaveEpochChanged(9,1,10,1));
  assert(!CL_SourcePracticeSaveEpochChanged(10,1,10,1));
  assert(!CL_SourcePracticeSaveEpochChanged(10,2,11,1));
  assert(CL_SourcePracticeSaveEpochChanged(10,1,11,2));
  assert(CL_SourcePracticeSaveEpochChanged(11,2,12,3));
  assert(CL_SourcePracticeSaveEpochChanged(12,3,13,4));
  assert(CL_SourcePracticeSaveEpochChanged(10,1,10,2));
  puts("PASS save metadata preserves camera history; load/retry/resume and late op changes reset it");return 0;
#else
  puts("UNAVAILABLE epoch helper in retained revision; not a runtime counterexample");return 77;
#endif
 }
 if(argc>1 && !strcmp(argv[1],"roof-view")) {
#if HAS_VIEW_ROOF
  vec3_t feet={-20,0,0},gravity={0,0,-1};
  fixture_fraction=.5f;fixture_hit[0]=-20;fixture_hit[1]=0;fixture_hit[2]=63;
  near(V_SourcePracticeEye(feet,gravity,64),51);
  near(fixture_from[0],-20);near(fixture_from[2],32);near(fixture_to[2],76);
  fixture_hit[0]=0;
  near(native_stair_view(0,0,0,true),51);
  near(native_stair_view(0,0,0,false),64);
  fixture_fraction=1;near(V_SourcePracticeEye(feet,gravity,64),64);
  near(V_SourcePracticeEye(feet,gravity,0),0);
  puts("PASS literal rendered-eye helper/call bounds the delayed location using a controlled trace hit; not a native geometry test");return 0;
#else
  puts("UNAVAILABLE rendered-eye helper in retained revision; not a runtime counterexample");return 77;
#endif
 }
 if(argc>1 && !strcmp(argv[1],"clock-hold")) {
  double first,second;
  p[0]=0;assert(CL_SourcePracticePush(&s,1,p,v,.06f));
  p[0]=100;assert(CL_SourcePracticePush(&s,2,p,v,.06f));
  assert(CL_SourcePracticeSample(&s,native_target(.015f,.25f,1.5,1.5),out));first=out[0];
  assert(CL_SourcePracticeSample(&s,native_target(.015f,.25f,1.504,1.5),out));second=out[0];
  if(second<=first){puts("FAIL packet-clamped server clock freezes inside a known segment");return 2;}
  memset(&s,0,sizeof(s));p[0]=0;assert(CL_SourcePracticePush(&s,1000000.0,p,v,.06f));
  p[0]=3;assert(CL_SourcePracticePush(&s,1000000.06,p,v,.06f));
  assert(CL_SourcePracticeSample(&s,1000000.03,out));near(out[0],1.5f);
  puts("PASS existing realtime advances a known segment during server-clock holds; double stamps retain long-uptime precision");return 0;
 }
 if(argc>1 && !strcmp(argv[1],"packet-delay")) {
  float delay=native_delay(.015f,.75f),first,second;
  p[0]=0;v[0]=100;assert(CL_SourcePracticePush(&s,0,p,v,.02f));
  p[0]=3;assert(CL_SourcePracticePush(&s,.03f,p,v,.02f));
  assert(CL_SourcePracticeSample(&s,.055f-delay,out));first=out[0];
  assert(CL_SourcePracticeSample(&s,.059f-delay,out));second=out[0];
  if(second<=first) {printf("FAIL packet-quantized gap freezes at newest pose: delay=%g first=%g second=%g\\n",delay,first,second);return 2;}
  near(delay,.035f);near(first,2);near(second,2.4f);
  puts("PASS actual target delay covers real packet quantization without extrapolating");return 0;
 }
 assert(argc==1);
 assert(!CL_SourcePracticeSample(&s,0,out));near(out[0],-999);
 assert(CL_SourcePracticePush(&s,0,p,v,.03f));
 p[0]=3;assert(CL_SourcePracticePush(&s,.03f,p,v,.03f));
 assert(CL_SourcePracticePush(&s,.045f,p,v,.03f));assert(s.count==2);
 p[0]=6;assert(CL_SourcePracticePush(&s,.06f,p,v,.03f));
 for(i=0;i<=60;i++) {
  t=i*.001f;assert(CL_SourcePracticeSample(&s,t,out));near(out[0],t*100);
  near(out[1],0);near(out[2],0);
 }
 puts("PASS completed-tick interpolation rejects moving duplicate packet holds");
 assert(CL_SourcePracticeSample(&s,-1,out));near(out[0],0);
 assert(CL_SourcePracticeSample(&s,100,out));near(out[0],6);
 puts("PASS endpoints clamp; no future movement extrapolation");
 memset(&s,0,sizeof(s));p[0]=0;
 assert(CL_SourcePracticePush(&s,0,p,vec3_origin,.03f));
 assert(CL_SourcePracticePush(&s,9,p,vec3_origin,.03f));assert(s.count==1);
 p[0]=3;assert(CL_SourcePracticePush(&s,10,p,v,.03f));
 assert(CL_SourcePracticeSample(&s,9.9f,out));near(out[0],0);
 assert(CL_SourcePracticeSample(&s,9.985f,out));near(out[0],1.5f);
 puts("PASS long stationary interval does not become a slow idle glide");
 memset(&s,0,sizeof(s));p[0]=12;
 assert(CL_SourcePracticePush(&s,-.03f,p,v,.03f));p[0]=15;
 assert(CL_SourcePracticePush(&s,.015f,p,v,.03f));
 assert(CL_SourcePracticeSample(&s,-.03f,out));near(out[0],12);
 puts("PASS first presented anchor is continuous, including initial negative lookback");
 saved=s;p[0]=NAN;assert(!CL_SourcePracticePush(&s,.03f,p,v,.03f));
 assert(!memcmp(&s,&saved,sizeof(s)));p[0]=INFINITY;
 assert(!CL_SourcePracticePush(&s,.03f,p,v,.03f));p[0]=20;
 assert(!CL_SourcePracticePush(&s,NAN,p,v,.03f));
 assert(!CL_SourcePracticePush(&s,INFINITY,p,v,.03f));
 assert(!CL_SourcePracticePush(&s,.03f,p,v,0));
 assert(!CL_SourcePracticePush(&s,-.05f,p,v,.03f));
 assert(!CL_SourcePracticePush(&s,.015f,p,v,.03f));
 assert(!CL_SourcePracticeSample(&s,NAN,out));
 assert(!memcmp(&s,&saved,sizeof(s)));
 puts("PASS nonfinite/backward/equal changed stamps fail without corrupting history");
 memset(&s,0,sizeof(s));
 for(i=0;i<1000;i++) {p[0]=i;assert(CL_SourcePracticePush(&s,i*.03f,p,v,.03f));}
 assert(s.count==SOURCE_PRACTICE_POSES&&s.next==1000%SOURCE_PRACTICE_POSES);
 assert(CL_SourcePracticeSample(&s,-100,out));near(out[0],1000-SOURCE_PRACTICE_POSES);
 assert(CL_SourcePracticeSample(&s,1000,out));near(out[0],999);
 for(i=969;i<999;i++) {
  assert(CL_SourcePracticeSample(&s,(i+.5f)*.03f,out));
  assert(out[0]>=i&&out[0]<=i+1);
 }
 puts("PASS fixed ring wraps, retains ordered endpoints and cannot overshoot a segment");
 return 0;
}
'''


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--engine', required=True, type=Path)
    ap.add_argument('--out', required=True, type=Path)
    ap.add_argument('--source', type=Path, help='Exact retained native source for a negative control; math remains the unchanged native implementation')
    ap.add_argument('--view-source', type=Path, help='Exact retained view source for the independent stair integration control')
    ap.add_argument('--cases', help='Comma-separated existing case names for a bounded falsifier, not a new harness')
    a = ap.parse_args()
    native = a.engine.resolve()/'engine'
    source_file = a.source or native/'client/cl_pred.c'
    source = source_file.read_text(encoding='utf-8')
    paired_eye = 'float interval, float viewheight)' in source
    start = '#define SOURCE_PRACTICE_POSES 32'
    end = 'static qboolean CL_SourcePracticeContext'
    assert source.count(start) == source.count(end) == 1
    core = start + source.split(start, 1)[1].split(end, 1)[0]
    declaration = 'static sourcepracticelerp_t sourcepractice[MAX_SPLITS];'
    assert core.count(declaration) == 1
    core = core.replace(declaration, '')
    anchor = '\t\tVectorSubtract(ent->origin, s->pose[(s->next + SOURCE_PRACTICE_POSES - 1) % SOURCE_PRACTICE_POSES].origin, delta);'
    assert source.count(anchor) == 1, 'Native discontinuity source drift'
    guard = source.split(anchor,1)[1].split('\n\t}',1)[0]
    assert guard.count('goto discontinuity;') == 1
    guard = '\nstatic qboolean native_jump_guard(const vec3_t delta) { int i=0;(void)i;'+guard+'\nreturn false; discontinuity:return true;}\n'
    marker = re.search(r'\(\(s->effects \^ ent->effects\) & EF_TELEPORT_BIT\)',source)
    reset_control = ''
    if marker:
        snap = source.split('\ndiscontinuity:\n',1)[1].split('\ncommit:',1)[0]
        protocol=(native/'gl/gl_model.h').read_text()
        bit=re.search(r'#define\s+EF_TELEPORT_BIT\s+\(1<<21\)',protocol)
        assert bit, 'Native presentation bit changed'
        producer=(Path(__file__).resolve().parents[1]/'src/server/sv_zones.qc').read_text()
        assert 'const float ZONE_EF_TELEPORT_BIT = 2097152;' in producer
        assert re.search(r'if \(self.origin != dest\)\s+self.effects = self.effects \^ ZONE_EF_TELEPORT_BIT;\s+(?:SV_Placed\(self\);\s+)?setorigin\(self, dest\);',producer), 'Actual spatial producer missing or toggles on non-placement'
        reset_control = '\n#define EF_TELEPORT_BIT (1u<<21)\nstatic struct {int ival;} cl_predtrace;\n#define Con_Printf(...) ((void)0)\n'+'''\nstatic qboolean native_reset_marker(unsigned oldeffects,unsigned neweffects) {
 sourcepracticelerp_t state={0},*s=&state;struct {unsigned effects;} entity,*ent=&entity;
 s->effects=oldeffects;ent->effects=neweffects;(void)cl_predtrace;
 return '''+marker.group(0)+''';
}
static void native_reset_view(sourcepracticelerp_t *s,const vec3_t old,const vec3_t dest,double time) {
 struct {vec3_t origin;struct {struct {int pmovetype;} q1;} u;} entity={0},*ent=&entity;
 struct {vec3_t simorg;float viewheight;} player={0},*pv=&player;int seat=0;
 struct {struct {int ackframe;} inframes[1];} cl={0};unsigned sequence=0;
#ifndef UPDATE_MASK
#define UPDATE_MASK 7
#endif
 enum {MOVETYPE_WALK=3};
 qboolean parked=false;(void)parked;(void)sequence;(void)cl;
 VectorCopy(old,pv->simorg);VectorCopy(dest,ent->origin);(void)seat;
'''+snap+'\n}\n'
    transition = re.search(r'if \(\(s->count \|\| s->releasing(?: \|\| s->parked)?\) &&.*?goto discontinuity;',source,re.S)
    assert transition, 'Actual transition predicate drift'
    transition_control = r'''
#define STAT_FS_SLSEQ 0
static qboolean native_transition_guard(float oldheight,float height,int oldsolid,int solid,unsigned effects) {
 sourcepracticelerp_t state={0},*s=&state;
 struct {void *worldmodel;int servercount;} cl={&state,1};
 struct {int viewentity;float viewheight,statsf[256];} player={0},*pv=&player;
 struct {int modelindex,solidsize;unsigned effects;} entity={2,0,0},*ent=&entity;
 struct {double servertime;} packet={1},*pack=&packet;
 struct {float standheight,duckheight;} movevars={62,45};
 unsigned sequence=2;float interval=.03f,saveop=0;
 s->count=2;s->owner=pv->viewentity=1;s->world=cl.worldmodel;s->servercount=1;
 s->sequence=1;s->packettime=1;s->modelindex=2;s->solidsize=oldsolid;s->viewheight=oldheight;
 pv->viewheight=height;ent->solidsize=solid;ent->effects=effects;(void)movevars;(void)interval;
'''+transition.group(0)+r'''
 return false;discontinuity:return true;
}
'''
    getter = source.split('qboolean CL_GetSourcePracticeViewOffset(',1)[1].split('\nvoid CL_PredictMovePNum',1)[0]
    actual = 'VectorSubtract(s->sampleorg, pv->simorg, out);' if 'VectorSubtract(s->sampleorg, pv->simorg, out);' in getter else 'VectorCopy(s->viewoffset, out);'
    consumer_control = '''\nstatic void native_render_consumer(const vec3_t desired,const vec3_t earlier,const vec3_t current,vec3_t out) {
 sourcepracticelerp_t state={0},*s=&state;struct {vec3_t simorg;} player,*pv=&player;
 VectorSubtract(desired,earlier,s->viewoffset);VectorCopy(current,pv->simorg);
'''+(' VectorCopy(desired,s->sampleorg);\n' if 'sampleorg' in actual else '')+actual+'\n}\n'
    target_lines=[line for line in source.splitlines() if 'target = ' in line and 'CL_SourcePracticeDelay(' in line]
    assert len(target_lines)==1,'Actual native target expression drifted'
    clock_lines=[line for line in source.splitlines() if line.strip()=='time = realtime;']
    assert len(clock_lines) in (0,1),'Actual native render clock expression drifted'
    delay_control='''\nstatic double native_target(float tick,float scale,double realtime,double packettime) {\n struct {double servertime;} cl={packettime};\n double time=0,target;(void)time;(void)cl;(void)realtime;\n'''+ '\n'.join(clock_lines+target_lines)+'''\n return target;\n}\nstatic float native_delay(float tick,float scale) {return -native_target(tick,scale,0,0);}\n'''
    view_file = a.view_source or native/'client/view.c'
    view = view_file.read_text()
    begin = '// refresh position from simulated origin'
    end_view = '\n\tr_refdef.useperspective = true;'
    assert view.count(begin) == 1
    view = view.split(begin,1)[1]
    assert view.count(end_view) == 1, 'Scope delimiter after simulated-origin refresh drifted'
    view = view.split(end_view,1)[0]
    height_source = view_file.read_text()
    height_lines = [line for line in height_source.splitlines() if 'viewheight +=' in line and 'crouch' in line]
    assert len(height_lines) == 1, 'Native stair-height source drift'
    height_tail = height_source.split(height_lines[0],1)[1].split('\n\tVectorMA(r_refdef.vieworg, -viewheight, pv->gravitydir, r_refdef.vieworg);',1)[0]
    assert len(height_tail) < 512, 'Eye placement scope drifted'
    roof = re.search(r'static float V_SourcePracticeEye\(.*?\n\}',height_source,re.S)
    roof_control = ''
    if roof:
        pm_player = (native/'common/pm_player.c').read_text()
        clip = re.search(r'float PMPlayer_DrawnEye\s*\([^}]*\n\}',pm_player)
        assert clip, 'Actual Source eye bound drifted'
        macros = [line.strip() for line in (native/'client/quakedef.h').read_text().splitlines() if re.match(r'\s*#define (min|max)\(',line)]
        assert len(macros)==2
        roof_control = '\n'.join(macros)+'\n'+r'''
static float fixture_fraction=1;
static vec3_t fixture_hit,fixture_from,fixture_to;
static float CL_TraceLineProps(vec3_t from,vec3_t to,vec3_t hit,vec3_t normal,int *ent) {
 (void)normal;(void)ent;VectorCopy(from,fixture_from);VectorCopy(to,fixture_to);
 VectorCopy(fixture_hit,hit);return fixture_fraction;
}
'''+clip.group(0)+'\n'+roof.group(0)+'\n'
    height_assignment = '\tviewheight = practiceview ? practiceheight : pv->viewheight;' if paired_eye else ''
    if paired_eye:
        assert height_source.count(height_assignment)==1, 'Actual sampled-eye render consumer missing'
    getter_args = ',float *height' if paired_eye else ''
    getter_height = '*height=view_sampleheight;' if paired_eye else ''
    view_control = r'''
struct {vec3_t vieworg; unsigned flags;} r_refdef;
static qboolean view_active;
static float view_delta,view_sampleheight=64;
static qboolean CL_GetSourcePracticeViewOffset(const void *pv,vec3_t out'''+getter_args+r''') {
 (void)pv;(void)view_sampleheight;'''+getter_height+r'''out[0]=out[1]=0;out[2]=view_delta;return view_active;
}
static float native_stair_view(float raw,float delta,float crouch,qboolean active) {
 struct {vec3_t simorg,gravitydir;float crouch,viewheight;} body={{0,0,0},{0,0,-1},0,64},*pv=&body;
 vec3_t practiceoffset;float viewheight=64,practiceheight=64;qboolean practiceview=false;
 (void)practiceview;(void)practiceheight;body.simorg[2]=raw;body.crouch=crouch;view_active=active;view_delta=delta;
'''+view+'\n'+height_assignment+'\n'+height_lines[0]+height_tail+r'''
 return r_refdef.vieworg[2]+viewheight;
}
'''
    math = (native/'common/mathlib.c').read_text()
    compare = re.search(r'\nint\s+VectorCompare\s*\([^)]*\)\s*\{.*?\n\}', math, re.S)
    assert compare, 'Native VectorCompare source drift'
    preface = '#include <assert.h>\n#include <math.h>\n#include <stdio.h>\n#include <string.h>\n#include <stdbool.h>\ntypedef int qboolean;typedef unsigned char qbyte;\n#define FTE_ALIGN(x)\n#define QDECL\n#define VARGS\n'
    preface += '#include "'+(native/'common/mathlib.h').as_posix()+'"\nvec3_t vec3_origin={0,0,0};\n'
    preface += '#define HAS_PRACTICE_ENTRY '+str(int(core.count('static void CL_SourcePracticeEntry(')==1))+'\n'
    preface += '#define HAS_SAVE_EPOCH '+str(int(core.count('static qboolean CL_SourcePracticeSaveEpochChanged(')==1))+'\n'
    preface += '#define HAS_VIEW_ROOF '+str(int(bool(roof)))+'\n'
    preface += '#define HAS_TRANSITIONS '+str(int('static qboolean CL_SourcePracticeRebase(' in core))+'\n'
    preface += '#define HAS_RESET_MARKER '+str(int(bool(marker)))+'\n'
    preface += '#define HAS_PAIRED_EYE '+str(int(paired_eye))+'\n'
    protocol = (native/'common/protocol.h').read_text(encoding='utf-8')
    preface += next((line for line in protocol.splitlines() if line.startswith('#define RDF_EXPLICITMINDIST')), '')+'\n'
    tagged = re.search(r'static int CL_SourcePracticeSteps\(.*?\n\}', source, re.S)
    preface += '#define HAS_TICK_GRID '+str(int(bool(tagged)))+'\n'
    if tagged:
        preface += r'''
#define UPDATE_MASK 7
typedef struct {int cmd_sequence;struct {qbyte msec;} cmd[1];} outframe_t;
static struct {
 struct {int playernum;struct {int minack;} source_return;} playerview[1];
 struct {unsigned sequence,owner;float carry;int valid;} sourcephase[1][8];
 outframe_t outframes[8];float gamespeed;
} cl;
''' + tagged.group(0) + r'''
static void test_ack_steps(void) {
 cl.gamespeed=1;
 for(int i=6;i<=10;i++) {
  int n=i&7;cl.sourcephase[0][n].sequence=i;
  cl.sourcephase[0][n].valid=cl.sourcephase[0][n].owner=1;
  cl.sourcephase[0][n].carry=(i%2)?.010f:.003f;
  cl.outframes[n].cmd_sequence=i;cl.outframes[n].cmd[0].msec=(i%2)?7:8;
 }
 assert(CL_SourcePracticeSteps(0,6,7,.015f)==0);
 assert(CL_SourcePracticeSteps(0,7,8,.015f)==1);
 assert(CL_SourcePracticeSteps(0,6,10,.015f)==2);
 cl.outframes[0].cmd_sequence=0;assert(!CL_SourcePracticeSteps(0,6,10,.015f));
 cl.outframes[0].cmd_sequence=8;cl.sourcephase[0][2].owner=2;assert(!CL_SourcePracticeSteps(0,6,10,.015f));
 cl.sourcephase[0][2].owner=1;cl.sourcephase[0][6].carry=.018f;assert(!CL_SourcePracticeSteps(0,6,10,.015f));
 cl.sourcephase[0][6].carry=.007f;assert(!CL_SourcePracticeSteps(0,6,10,.015f));
 cl.sourcephase[0][6].carry=.003f;cl.playerview[0].source_return.minack=6;assert(!CL_SourcePracticeSteps(0,6,10,.015f));
 puts("PASS tagged 7/8 ms input pairs, coalesced ticks, stale slots, foreign owner, reset and inconsistent carry");
}
'''
    codec_macros = '\n'.join(line for line in protocol.splitlines() if re.match(r'#define ES_SOLID_(NOT|BSP|HULL1|HULL2|HAS_EXTRA_BITS)\b',line))
    common = (native/'common/common.c').read_text(encoding='utf-8')
    decode = re.search(r'void COM_DecodeSize\(.*?\n\}',common,re.S)
    encode = re.search(r'int COM_EncodeSize\(.*?\n\}',common,re.S)
    assert decode and encode, 'Native hull codec drift'
    # Unchanged common.c's int-solid == 0x80000000 emits -Wsign-compare under
    # this C harness's extra warnings. Scope ONLY the literal native codec;
    # retain -Werror for the new camera/helper/adapter/render code.
    codec = codec_macros+'\n#pragma GCC diagnostic push\n#pragma GCC diagnostic ignored "-Wsign-compare"\n'+decode.group(0)+'\n'+encode.group(0)+'\n#pragma GCC diagnostic pop\n'
    compatibility = ''
    if paired_eye:
        compatibility = r'''
static qboolean native_push_height(sourcepracticelerp_t *s,double t,const vec3_t p,const vec3_t v,float i,float h) {return CL_SourcePracticePush(s,t,p,v,i,h);}
static qboolean native_sample_height(sourcepracticelerp_t *s,double t,vec3_t out,float *h) {return CL_SourcePracticeSample(s,t,out,h);}
static void native_release_height(sourcepracticelerp_t *s,double t,const vec3_t p,const vec3_t g,float st,float h) {CL_SourcePracticeRelease(s,t,p,g,st,h);}
static qboolean native_release_view_height(sourcepracticelerp_t *s,double t,const vec3_t p,const vec3_t g,float st,vec3_t out,float h,float *eye) {return CL_SourcePracticeReleaseView(s,t,p,g,st,out,h,eye);}
static qboolean legacy_sample(sourcepracticelerp_t *s,double t,vec3_t out) {float h;return CL_SourcePracticeSample(s,t,out,&h);}
static qboolean legacy_release_view(sourcepracticelerp_t *s,double t,const vec3_t p,const vec3_t g,float st,vec3_t out) {float h;return CL_SourcePracticeReleaseView(s,t,p,g,st,out,0,&h);}
#define CL_SourcePracticePush(s,t,p,v,i) CL_SourcePracticePush(s,t,p,v,i,0)
#define CL_SourcePracticeSample legacy_sample
#define CL_SourcePracticeRebase(s,t,tick,scale,p) CL_SourcePracticeRebase(s,t,tick,scale,p,0)
#define CL_SourcePracticeRelease(s,t,p,g,st) CL_SourcePracticeRelease(s,t,p,g,st,0)
#define CL_SourcePracticeReleaseView legacy_release_view
'''
    a.out.mkdir(exist_ok=True, parents=True)
    source_digest = hashlib.sha256(source.encode()).hexdigest()
    view_digest = hashlib.sha256(view_file.read_bytes()).hexdigest()
    script_digest = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
    digest = hashlib.sha256((source_digest+view_digest+script_digest).encode()).hexdigest()
    file = a.out/('sourcepractice-core-'+digest[:12]+'.c')
    file.write_text(preface+compare.group(0)+'\n'+codec+core+guard+reset_control+transition_control+consumer_control+delay_control+roof_control+view_control+compatibility+TEST)
    gcc = Path('C:/msys64/ucrt64/bin/gcc.exe' if os.name == 'nt' else '/usr/bin/gcc')
    exe = file.with_suffix('.exe')
    env = dict(os.environ)
    env['PATH'] = str(gcc.parent)+os.pathsep+env.get('PATH','')
    compile = subprocess.run([str(gcc),'-O2','-fno-strict-aliasing','-Wall','-Wextra','-Werror',str(file),'-lm','-o',str(exe)],capture_output=True,text=True,env=env)
    if compile.returncode:
        print('COMPILE_FAILURE (not a product counterexample)',compile.stdout+compile.stderr)
        (a.out/('compile-failure-'+digest[:12]+'.json')).write_text(json.dumps({'source':str(source_file),'viewSource':str(view_file),'scriptSha256':script_digest,'exit':compile.returncode,'stdout':compile.stdout,'stderr':compile.stderr},indent=2)+'\n')
        raise SystemExit(3)
    results = []
    known_cases = ['core','idle-resume','teleport','stair-view','stair-entry','save-epoch','roof-view','packet-delay','clock-hold','scale-rebase','scale-release','short-reset','render-consumer','posture-eye','idle-eye','posture-floor']
    known_cases.extend(['tick-grid','clock-rates','park-release','ack-steps'])
    cases = a.cases.split(',') if a.cases else known_cases
    assert cases and len(set(cases))==len(cases) and all(case in known_cases for case in cases), 'Unknown/duplicate case'
    for case in cases:
        run = subprocess.run([str(exe)]+([] if case=='core' else [case]),capture_output=True,text=True,env=env)
        print(case,'exit',run.returncode,run.stdout+run.stderr,flush=True)
        results.append({'case':case,'exit':run.returncode,'stdout':run.stdout,'stderr':run.stderr})
    (a.out/('receipt-'+digest[:12]+'.json')).write_text(json.dumps({'source':str(source_file),'sourceSha256':source_digest,'viewSource':str(view_file),'viewSha256':view_digest,'scriptSha256':script_digest,'compileExit':0,'generatedC':str(file),'limits':'Exact source snippets with controlled trace response; no native stair/roof collision-world scene runtime claim','results':results},indent=2)+'\n')
    raise SystemExit(int(any(row['exit'] for row in results)))


if __name__ == '__main__':
    main()
