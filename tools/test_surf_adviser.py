#!/usr/bin/env python3
"""Exercise cl_adviser's comparison and cache in standalone qclib qcvm.

Pass fteqcc and qcvm paths. Mark and point fixtures use Line_EvAt's layout.
An authored one-plane sweep tests the sampled flight paths, not real map
collision. qcvm has no atan2 or sprintf: test authored angles and format choice.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PRE = r'''
#pragma target fte
.float hitcontentsmaski;
void end_sys_fields;
void(...) print = #1;
float(vector v) vlen = #7;
float(string a,string b) strcmp = #11;
float(float x) floor = #14;
float(float x) fabs = {return x < 0 ? -x : x;};
string(string fmt, ...) sprintf = {return fmt;};
string(string key) serverkey = {return "map_a";};
string(string text) strzone = {return text;};
void(string text) strunzone = {};
float(float z,float xy) atan2 = {if (!z) return 0; if (z < xy * 0.1 && z > xy * -0.1) return z / xy; if (z == xy) return 0.785398; print("FAIL angle inputs\n"); return 0;};
#define LN_EVCAP 16
#define LN_B(s) ((s)*64)
#define LN_TRAIL(s) ((s)==0)
const float TRUE=1,FALSE=0,INF_MEASURED=0,INF_INFERRED=1,DEG_PER_RAD=57.29578;
const float LN_E_LAND=1,LN_E_LEAVE=2,LN_E_JUMP=3,LN_E_APEX=4,LN_E_TROUGH=5,LN_E_STITCH=6,LN_E_BREAK=7;
const float SEG_NONE=0, SEG_AIR=1, SEG_RAMP=2, LN_POSE_DUCK=512, LN_S_TASREF=5;
float ln_n[6],ln_evn[6],ln_evcut[6],ln_evdrop[6],ln_step[6],ln_g_assumed[6],ln_g[6],ln_mv_gravity;
float ln_inf[6],ln_track[6],ln_leg[6],ln_on[6],wt_lj_suspect[6],ln_graphgen[6];
string wt_lj_map[6];
float ln_ek[96],ln_es[96],ln_et[96],ln_ei[96],ln_eb2[96],ln_e2[96],ln_evh[96],ln_eh[96],ln_ez[96];
vector ln_ep[96];
float ln_t[384],ln_brk[384],ln_spd[384],ln_pose[384],ln_coach[384],ln_vz[384];
vector ln_pos[384],ln_lastvel[6];
float ln_tick[6],ln_start[6],ln_lastleave[6],ln_coachrev;
float ln_mv_airaccel,ln_mv_maxspeed,ln_mv_aircap;
float sb_ln_st[5];
#define LN_SLOTS 6
string fields[6];
float fieldcount;
float(string line) tokenize = {return fieldcount;};
string(float i) argv = {return fields[i];};
float(string value) stof = #9;
string(...) strcat = #10;
string(string value) strtolower = {return value;};
float(string value) strlen = {
    if(value=="recording") return 9;
    if(value=="build") return 39;
    if(value=="demo") return 40;
    if(value=="ksfkey") return 64;
    return 0;
};
const float TRN_TURNMIN=15,SBL_ON=1,PM_STANDABLE=0.7,PM_NONJUMP_VEL=140,LN_XMOVE=3,CONTENTBITS_BOXSOLID=1;
#define LN_BOARDSLOT(i) ((i)+1)
float() Scores_LineMax = {return 5;};
float(float a,float b) min = {return a<b?a:b;};
float(float a,float b) max = {return a>b?a:b;};
const float TF_NONCE=131072,TF_MULTISESSION=16384;
float(float a,float v,float b) bound = {return v<a?a:(v>b?b:v);};
vector(vector v) normalize = #12;
float(float v) ceil = {return -floor(-v);};
string(string s,float off,float n) substring = {return "";};
entity() spawn = #3;
entity ln_probe;
float trace_startsolid,trace_allsolid,trace_fraction,test_wall,test_block;
vector trace_endpos,trace_plane_normal;
#define PM_HULL_MINS '-16 -16 0'
#define PM_HULL_MAXS '16 16 62'
void(vector a,vector lo,vector hi,vector b,float mask,entity e) tracebox = {
    trace_fraction=1; trace_startsolid=0;
    if (a_x>=test_wall) {trace_startsolid=1;return;}
    if (b_x<test_wall) return;
    trace_fraction=(test_wall-a_x)/(b_x-a_x); trace_endpos=a+(b-a)*trace_fraction;
    trace_plane_normal=test_block?'-1 0 0':'-0.8 0 0.6';
};
float rg_track,rg_cmpslot,rg_cmpam,rg_cmpanc,tr_live,tr_on,tr_catching,running,enabled,tr_stopped,rg_armed;
const float STAT_FS_TIMERSTATE=1,TS_RUNNING=1;
float(float key) getstatf = {return running;};
float(string key) cvar = {return key=="hud_compare_gap" ? 0 : enabled;};
'''
CASES = r'''
void() completion = {
    Watch_AdviserOpen(3);
    fields[0]="track";fields[1]="4"; Watch_AdviserHeader(3,"");
    fields[0]="leg";fields[1]="0"; Watch_AdviserHeader(3,"");
    fields[0]="flags"; Watch_AdviserHeader(3,"");
    fields[0]="startseg"; Watch_AdviserHeader(3,"");
    fields[0]="runid";fields[1]="recording"; Watch_AdviserHeader(3,"");
    fields[0]="foreign";fields[1]="momentum"; Watch_AdviserHeader(3,"");
    fields[0]="mapbuild";fields[1]="build";fields[2]="ok"; Watch_AdviserHeader(3,"");
    fields[0]="momdemo";fields[1]="demo"; Watch_AdviserHeader(3,"");
    wt_ad_started=1;wt_ad_rows=58;
    Watch_AdviserRecord("0",48); Watch_AdviserRecord("0",48);
    Watch_AdviserClose(3);if(wt_ad_finish[3]) print("FAIL header without end\n");
    fields[0]="end";fields[1]="59";fields[2]="60";fields[3]="0";fieldcount=5;
    Watch_AdviserRecord("end",101);wt_ad_scanned=1;
    Watch_AdviserRecord("0",48);Watch_AdviserRecord("end",101);
    Watch_AdviserClose(3);
    if(wt_ad_rows!=60 || !wt_ad_finish[3] || wt_ad_id[3]!="demo" || wt_ad_group[3]!="MOM:build") print("FAIL demo metadata\n");
    Watch_AdviserOpen(3);
    if(wt_ad_id[3]!="" || wt_ad_group[3]!="" || wt_ad_finish[3]) print("FAIL reused slot\n");
    fields[0]="foreign";fields[1]="ksf";fields[2]="ksfkey";Watch_AdviserHeader(3,"");
    fields[0]="ksfdemo";fields[4]="FW";Watch_AdviserHeader(3,"");
    if(wt_ad_group[3]!="KSF:FW" || wt_ad_id[3]!="ksfkey") print("FAIL KSF style\n");
    wt_ad_started=1;wt_ad_rows=59;wt_ad_fields=31;
    fields[0]="end";fields[1]="59";fields[2]="60";Watch_AdviserTrailer("");Watch_AdviserClose(3);
    if(wt_ad_finish[3]) print("FAIL truncated\n");
    Watch_AdviserOpen(3);
};
void(float s) ride =
{
    local float b,i;
    b=s*LN_EVCAP;
    wt_lj_map[s]="map_a"; ln_track[s]=4; ln_on[s]=ln_step[s]=1; ln_g[s]=800;
    ln_n[s]=48; ln_evn[s]=4;
    for(i=0;i<48;i+=1) { ln_t[LN_B(s)+i]=i*0.015; ln_pose[LN_B(s)+i]=i; }
    ln_spd[LN_B(s)]=300; ln_spd[LN_B(s)+24]=1000;
    ln_ek[b]=LN_E_JUMP; ln_es[b]=1; ln_evh[b]=900; ln_ei[b]=8; ln_et[b]=0.12;
    ln_ek[b+1]=LN_E_LAND; ln_es[b+1]=6; ln_ep[b+1]='240 0 50'; ln_ei[b+1]=24; ln_et[b+1]=0.36;
    ln_eh[b+1]=54; ln_eb2[b+1]=ln_e2[b+1]=1000000; ln_evh[b+1]=1000;
    ln_ek[b+2]=LN_E_TROUGH; ln_et[b+2]=0.48;
    ln_ek[b+3]=LN_E_LEAVE; ln_es[b+3]=9; ln_ep[b+3]='520 0 -50'; ln_ei[b+3]=44; ln_et[b+3]=0.66;
    ln_e2[b+3]=1160000; ln_evh[b+3]=1077;
};
string() review = {return Adv_Review(0,1,0,0,FALSE);};
// Limits follow finishers who agree, and what only all of them do is worth a line.
void(float n) pack = {
    local float i;
    for(i=0;i<384;i+=1){ln_pos[i]='0 0 0';ln_coach[i]=ln_vz[i]=ln_brk[i]=0;}
    for(i=0;i<96;i+=1) ln_ez[i]=0;
    ride(0);
    for(i=1;i<5;i+=1){
        ride(i); wt_ad_finish[i]=i<=n; wt_ad_group[i]="port-a"; sb_ln_st[i-1]=1;
        ln_evh[i*16+1]=999+i;
        ln_tick[i]=ln_tick[0];
    }
    wt_ad_id[1]="one";wt_ad_id[2]="two";wt_ad_id[3]="three";wt_ad_id[4]="four";
};
void(float s,float a,float b,float on) duck = { local float i; for(i=a;i<=b;i+=1) ln_pose[LN_B(s)+i]=i+(on?512:0); };
void() precision = {
    local float i;
    pack(4); if (review()!="No clear loss on this ramp" || adv_size!=4) print("FAIL agreeing pack: ",review(),"\n");
    ln_evh[1]=994; if (review()!="Air: %+.0f vs %+.0f u/s. Check strafes") print("FAIL tight pack\n");
    ln_evh[65]=1040; if (review()!="No clear loss on this ramp") print("FAIL loose pack\n");
    pack(3); ln_evh[1]=994; if (review()!="No clear loss on this ramp" || adv_size!=3) print("FAIL three finishes\n");
    pack(4); ln_e2[3]-=9600; if (review()!="Ride: %.0fe down. Check ramp line") print("FAIL tight ride\n");
    pack(4); for(i=1;i<5;i+=1) duck(i,8,23,1);
    if (review()!="%s in the air: all %g finishers did") print("FAIL duck air\n");
    duck(0,8,23,1); if (review()!="No clear loss on this ramp") print("FAIL same duck\n");
    duck(0,8,23,0); duck(3,8,23,0); if (review()!="No clear loss on this ramp") print("FAIL split duck\n");
    pack(4); duck(0,24,44,1); if (review()!="%s on this ramp: all %g finishers did") print("FAIL stand ramp\n");
    pack(4); ln_ez[3]=ln_evh[3]; ln_evn[1]=5; ln_ek[20]=LN_E_LAND; ln_es[20]=6; ln_et[20]=2.16;
    if (review()!="%.0fu %s next ramp. Exit at %+.1f deg" || fabs(adv_flight-1.5)>0.001) print("FAIL next ramp height\n");
    ln_es[20]=4; if (review()!="Exit: %+.1f deg. Try %+.1f" || adv_flight) print("FAIL next ground\n");
    pack(4); ln_evn[1]=5; ln_ek[20]=LN_E_LAND; ln_es[20]=6; ln_et[20]=2.16;
    ln_ez[3]=10; if (review()!="No clear loss on this ramp") print("FAIL 15u at next ramp\n");
    ln_ez[3]=12; if (review()!="%.0fu %s next ramp. Exit at %+.1f deg") print("FAIL 18u at next ramp\n");
    ln_ez[3]=20; if (review()!="%.0fu %s next ramp. Exit at %+.1f deg") print("FAIL 30u at next ramp\n");
    ln_ez[3]=-20; if (review()!="%.0fu %s next ramp. Exit at %+.1f deg") print("FAIL 30u low\n");
    ln_e2[3]-=32000; if (review()!="Ride: %.0fe down, %.0fu low next ramp") print("FAIL ride and height\n");
    ln_ez[3]=0; if (review()!="Ride: %.0fe down. Check ramp line") print("FAIL ride alone\n");
    ln_e2[3]+=32000; ln_ez[3]=-20;
    wt_ad_finish[4]=0; if (review()!="No clear loss on this ramp") print("FAIL height from three\n");
    wt_ad_finish[4]=1; ln_ez[3]=0; ln_ep[3]='520 0 0'; if (review()!="%.0fu %s next ramp. Leave %s") print("FAIL exit height\n");
    // no launch: a slow arrival comes before a smaller boarding loss, not before a larger one
    pack(4); ln_ek[0]=ln_ek[16]=LN_E_TROUGH; ln_eb2[1]-=64000; ln_e2[3]-=64000; ln_evh[1]=900;
    if (review()!="Already %.0f u/s down before board") print("FAIL slow first ramp\n");
    ln_evh[1]=985; if (review()!="Board: %.0fe down. Match entry angle") print("FAIL board first ramp\n");
    // 600 long: 250 later along it is the same ramp, 300 beside it is not
    ride(0);ride(1); ln_ep[3]='840 0 -50'; ln_ep[19]='840 0 -50'; ln_ep[1]='490 0 50';
    ln_eb2[1]-=64000; ln_e2[3]-=64000;
    if (review()!="Board: %.0fu late. Try earlier" || adv_along!=250) print("FAIL long ramp\n");
    ln_ep[1]='240 300 50'; ln_ep[3]='840 300 -50'; if (review()!="No unique match for this ramp") print("FAIL ramp beside\n");
    for(i=0;i<4;i+=1){
        Watch_AdviserOpen(5);
        fields[0]="flags"; fields[1]=i==0?"131072":(i==1?"137":(i==2?"131080":"147456"));
        Watch_AdviserHeader(5,"");
        if ((wt_ad_fields&8)!=((i==0||i==3)?8:0)) print("FAIL flags\n");
    }
};
void() main =
{
    local float i;
    completion();
    rg_track=4; ln_mv_gravity=800; ride(0); ride(1);
    if (review()!="No clear loss on this ramp") print("FAIL identical\n");
    if (adv_board[0]!=-4 || adv_ride[0]!=0 || adv_runup[0]!=600 || adv_air[0]!=100 || fabs(adv_time[0]-0.225)>0.001) print("FAIL energy or timing\n");
    ln_evh[1]=960; ln_evh[0]=860;
    if (review()!="Run-up: %+.0f vs %+.0f u/s. Check start") print("FAIL launch\n");
    ln_spd[0]=260;
    if (review()!="Already %.0f u/s down before board") print("FAIL inherited ground\n");
    ln_spd[0]=300; ln_et[0]=0.05;
    if (review()!="Already %.0f u/s down before board") print("FAIL short ground\n");
    ln_et[0]=0.12; ln_evh[0]=900;
    if (review()!="Air: %+.0f vs %+.0f u/s. Check strafes") print("FAIL air\n");
    ln_et[0]=0.22;
    if (review()!="Air: %.2fs shorter. Check takeoff") print("FAIL airtime\n");
    ln_et[0]=0.12; ln_es[0]=ln_es[16]=9; ln_ek[0]=ln_ek[16]=LN_E_LEAVE; ln_evh[0]=860;
    if (review()!="Already %.0f u/s down before board") print("FAIL carry\n");
    ride(0);ride(1); ln_eb2[1]-=64000; ln_e2[3]-=64000;
    if (review()!="Board: %.0fe down. Match entry angle" || adv_ride[0]!=0) print("FAIL board\n");
    ln_eb2[1]+=64000;
    if (review()!="Ride: %.0fe down. Check ramp line") print("FAIL ride\n");
    for(i=24;i<=44;i+=1) ln_pose[i]=i<30?i+330:i-30+512;
    if (review()!="Ride: %.0fe down. Check ramp line" || adv_back[0]!=0) print("FAIL north or duck\n");
    ln_pose[37]=550;
    if (review()!="Ride: %.0f deg more backturn. Smooth it") print("FAIL turning\n");
    ride(0); ln_ez[3]=ln_evh[3];
    if (review()!="Exit: %+.1f deg. Try %+.1f" || fabs(adv_angle[0]-45)>0.01) print("FAIL exit\n");
    ln_ez[3]=0; ln_et[1]=0.41;
    if (review()!="No clear loss on this ramp") print("FAIL timing offset\n");
    ln_t[32]=ln_t[31];
    if (review()!="No clear loss on this ramp") print("FAIL duplicate live tick\n");
    ln_t[32]+=0.2;
    if (review()!="Ramp samples incomplete") print("FAIL time gap\n");
    ride(0); ln_brk[37]=1;
    if (review()!="Ramp samples incomplete") print("FAIL break\n");
    ln_brk[37]=0; ln_ek[2]=LN_E_STITCH;
    if (review()!="Incomplete ramp contact") print("FAIL stitch\n");
    ride(0); ln_ep[19]='1200 0 -50';
    if (review()!="No unique match for this ramp") print("FAIL route\n");
    ride(1); ln_evn[1]=6; ln_ek[20]=1; ln_es[20]=6; ln_ei[20]=24; ln_ep[20]=ln_ep[17]; ln_et[20]=1;
    ln_ek[21]=2; ln_es[21]=9; ln_ep[21]=ln_ep[19]; ln_et[21]=2;
    if (review()!="No unique match for this ramp") print("FAIL loop\n");
    ride(1); ln_track[1]=0;
    if (review()!="Different map or track") print("FAIL main vs bonus\n");
    ln_track[1]=4; wt_lj_map[1]="map_a_ksf";
    if (review()!="Different map or track") print("FAIL port\n");
    ride(1); ln_inf[1]=2;
    if (review()!="Need full samples and ramp contacts") print("FAIL path only\n");
    ln_inf[1]=1; ln_step[1]=2;
    if (review()!="Need full samples and ramp contacts") print("FAIL decimated\n");
    ln_step[1]=1; wt_lj_suspect[1]=1;
    if (review()!="Need full samples and ramp contacts") print("FAIL map build\n");
    wt_lj_suspect[1]=0; running=tr_on=rg_cmpslot=1;
    Adv_Update(); if (adv_tip!="") print("FAIL default off\n");
    enabled=1; Adv_Update(); if (adv_tip!="No clear loss on this ramp") print("FAIL live update\n");
    if(adv_table[7]=="" || adv_table[2]=="" || adv_table[0]=="") print("FAIL table\n");
    tr_stopped=rg_armed=1; rg_cmpslot=-1; Adv_Update(); if (adv_tip=="") print("FAIL stage retained\n");
    running=0; Adv_Update(); if (adv_tip=="") print("FAIL retained\n");
    ln_graphgen[0]+=1; Adv_Update(); if (adv_tip!="") print("FAIL stale\n");
    ln_evn[0]=6; ln_ek[4]=1; ln_es[4]=6; ln_ei[4]=45; ln_et[4]=0.675;
    ln_ek[5]=2; ln_es[5]=9; ln_ei[5]=47; ln_et[5]=0.705;
    if (review()!="Incomplete ramp contact") print("FAIL brush tip\n");
    if (Adv_Review(0,1,0,0,TRUE)!="") print("FAIL brush history\n");
    ride(0);ride(1);ride(2);ride(3);
    wt_ad_finish[1]=wt_ad_finish[2]=wt_ad_finish[3]=1;
    sb_ln_st[0]=sb_ln_st[1]=sb_ln_st[2]=1;
    wt_ad_id[1]="first";wt_ad_id[2]=wt_ad_id[3]="second";
    wt_ad_group[1]=wt_ad_group[2]=wt_ad_group[3]="port-a";
    ln_evh[35]=1100; ln_evh[51]=1800; ln_evh[33]=965;
    ln_eb2[1]-=48000; ln_e2[3]-=48000; ln_eb2[33]-=60000; ln_e2[35]-=60000;
    if (review()!="No clear loss on this ramp" || adv_size!=2 || adv_max[ADV_EXIT]!=1100 || adv_min[ADV_ENTRY]!=965) print("FAIL envelope or duplicate\n");
    wt_ad_finish[2]=0; wt_ad_group[3]="port-b";
    if (review()!="Board: %.0fe down. Match entry angle" || adv_size!=1) print("FAIL incomplete or style\n");
    ln_ep[1]='320 0 50'; if(review()!="Board: %.0fu late. Try earlier") print("FAIL late board\n");
    ln_ep[1]='160 0 50'; if(review()!="Board: %.0fu early. Try later") print("FAIL early board\n");
    ride(0); ln_evh[3]=1020; ln_ep[3]='520 80 -50';
    if (review()!="Exit %.0fu %s of line. Shift %s" || adv_side!=80) print("FAIL exit position\n");
    ride(0); ln_evh[1]=960;
    for(i=9;i<24;i+=1) ln_coach[i]=4002;
    if(review()!="Air: %.0f%% sync. Pair key with turn" || adv_sync[0]!=0) print("FAIL sync\n");
    for(i=9;i<24;i+=1) ln_coach[i]=4001;
    if(review()!="Air: %.0f vs %.0f deg/s. Turn faster" || adv_sync[0]!=100 || fabs(adv_actual[0]-66.6667)>0.01 || adv_ideal[0]<99.99) print("FAIL model turn\n");
    for(i=0;i<=12;i+=1){ln_pose[i]=i*0.75;ln_t[i]=floor(i/2)*0.015;ln_coach[i]=4001;}
    Adv_Turn(0,0,12);
    if(fabs(adv_actual[0]-100)>0.01 || adv_sync[0]!=-1) print("FAIL repeated clock turn\n");
    ride(0);ln_coach[14]=-1;
    if(Adv_Launch(0,1,0)!=-1) print("FAIL push as strafe\n");
    ln_coach[14]=0;
    ln_pos[25]='40 0 0'; ln_pos[26]='80 0 0'; ln_pos[27]='120 40 0';
    if (fabs(Adv_Bend(24,27)-32.9505)>0.02) print("FAIL path bend\n");
    for(i=0;i<22;i+=1){
        adv_problem=i<2?1:2;adv_speed[0]=1000+i;ln_graphgen[0]+=1;
        Adv_Remember(0,0,1,19);Adv_Remember(0,0,1,19);
    }
    if (adv_histN[adv_key]!=20 || adv_totals[1]!=0 || adv_totals[2]!=20 || adv_common!=2 || adv_delta!=10) print("FAIL trend window\n");
    ln_graphgen[1]+=1;Adv_Remember(0,0,1,19);
    if (adv_histN[adv_key]!=1 || adv_common) print("FAIL history generation\n");
    Adv_Remember(0,44,1,19);Adv_Remember(0,44,1,19);
    if (adv_histN[adv_key]!=2) print("FAIL repeated stage exit\n");
    adv_dt=0.015;adv_steps=40;adv_face='-0.8 0 0.6';adv_target='300 0 -36';test_wall=301;
    ln_mv_airaccel=100;ln_mv_maxspeed=260;ln_mv_aircap=30;
    if(Adv_Trial('0 0 0','1000 0 0',0)!=1 || Adv_Trial('0 0 0','300 0 0',0)!=0) print("FAIL reach vs short\n");
    if(Adv_Trial('0 0 0','1000 0 0',1)!=0 || Adv_Trial('0 0 0','1000 0 0',-1)!=0) print("FAIL curve miss\n");
    test_block=1; if(Adv_Trial('0 0 0','1000 0 0',0)) print("FAIL wrong face\n");
    if(Adv_Trial('310 0 0','1000 0 0',0)!=-1) print("FAIL start solid\n");
    test_block=0;test_wall=821;ln_tick[0]=ln_tick[1]=0.015;
    ln_lastleave[0]=44;ln_lastvel[0]='1000 0 0';ln_n[1]=64;
    ln_evn[1]=5;ln_ek[20]=1;ln_es[20]=6;ln_et[20]=0.945;ln_ei[20]=63;ln_ep[20]='821 0 -86';
    for(i=45;i<64;i+=1){ln_t[i+64]=i*0.015; ln_vz[i+64]=-12*(i-44);}
    ln_pos[125]='785 0 -78';ln_pos[126]='805 0 -83';
    if(Adv_Gap(0,3,1,19)!="Gap model: coast reaches board") print("FAIL target contact\n");
    ln_vz[120]+=200; if(Adv_Gap(0,3,1,19)!="") print("FAIL boost\n");
    ln_vz[120]-=200;ln_coach[120]=-1;
    if(Adv_Gap(0,3,1,19)!="") print("FAIL horizontal boost\n");
    ln_coach[120]=0; ln_ek[20]=LN_E_STITCH; if(Adv_Gap(0,3,1,19)!="") print("FAIL next boundary\n");
    precision();
    print("PASS surf adviser cases ran\n");
};
'''

def metadata():
    reader = (ROOT / 'src/client/cl_watch.qc').read_text()
    return reader[reader.index('string wt_ad_id'):reader.index('float  wt_lj_wseg,')]


if __name__ == '__main__':
    compiler, vm = (Path(p).resolve(strict=True) for p in sys.argv[1:])
    adviser = (ROOT / 'src/client/cl_adviser.qc').read_text()
    interp = (ROOT / 'src/shared/sh_interp.qc').read_text()
    code = PRE + metadata() + interp + adviser[:adviser.index('float(vector p,')] + CASES
    for name in ('cl_adviser_stats.qc', 'cl_adviser_gap.qc'):
        code = code.replace(f'#include "{name}"', (ROOT / 'src/client' / name).read_text())
    (ROOT / 'rig').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / 'rig') as directory:
        path = Path(directory)
        (path / 'progs.src').write_text('progs.dat\ntest.qc\n')
        (path / 'test.qc').write_text(code)
        subprocess.run([compiler, '-srcfile', 'progs.src'], cwd=path, check=True)
        output = subprocess.check_output([vm, 'progs.dat'], cwd=path, text=True)
        print(output, end='')
        if ('FAIL' in output or 'PASS surf adviser cases ran' not in output
                or 'short or incomplete contact' not in output or output.count('  you  ') != 1):
            raise SystemExit(1)
