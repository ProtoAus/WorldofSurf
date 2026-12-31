#!/usr/bin/env python3
"""Act the production menu parser and challenge dispatcher in an isolated FTE.
HTTP in the Friends module is stubbed; no linked accounts or live services.
Usage: test_online_menu.py GAME_ROOT FTEQCC NATIVE_ENGINE OWNED_ARTIFACT_DIR
"""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

root, compiler, native, output = map(lambda s: Path(s).resolve(), sys.argv[1:])
rig = Path(tempfile.mkdtemp(prefix='native-menu-', dir=output))
(rig / 'OWNER.md').write_text('QuickGrove; isolated Online Players parser/transport fixture.\n')
shutil.copytree(root / 'src', rig / 'src')
src = rig / 'src'
orig = src/'menu/m_friends.qc'
text = orig.read_text()
(rig/'m_friends.sha256').write_text(hashlib.sha256(orig.read_bytes()).hexdigest()+'\n')
orig.write_text('float(string url,float req,string mime="",string form="") OT_URI;\n'+text.replace('uri_get(', 'OT_URI('))
main = src/'menu/m_main.qc'
text = main.read_text()
hook = '\tfullsize = screensize;\n\tcltime = gettime(0);'
assert text.count(hook) == 1
main.write_text('void() OT_Fixture;\nfloat ot_frames;\n'+text.replace(hook, hook+'\n\tif (++ot_frames == 3) OT_Fixture();'))
manifest = src/'m_progs.src'
manifest.write_text(manifest.read_text()+'\nfixture.qc\n')
(rig/'ftesurf').mkdir()
(rig/'default.fmf').write_text('FTEManifestVer 1\nGAME wos\nBASEGAME ftesurf\nDISABLEHOMEDIR 1\n')
(rig/'ftesurf/default.cfg').write_text('set utf8_enable 0\nset menu_font_flags 0\n')
(rig/'ftesurf/data').mkdir()
(rig/'ftesurf/data/consent.txt').write_text('FTESURF-CONSENT 1\nversion 10\naccepted 20261208-000000\n')

# P2296: `who` and a public lobby's `addr`; a bad id or a host off lobby_hosts is dropped, not the list.
result = dict(ok=1, visible=1, sharing_link='1'*64, page=0, pages=1, total=3, players=[
    dict(name='Fixture Menu', status='Main menu', map='', activity='', who='0123abcd', addr=''),
    dict(name='Fixture Play', status='Playing', map='surf_test', activity='Bonus 2', who='89abcdef', addr='play.proto.bar:27510'),
    dict(name='Fixture View', status='Spectating', map='surf_test', activity='', who='NOT-HEX!', addr='evil.example:27500')])

def raw(d):
    return json.dumps(json.dumps(d, separators=(',', ':')))

checks = ['OT_Check(OT_Take('+raw(result)+'),"accept live fixture");',
          'OT_Check(mf_online_count==3,"adopt list");',
          'tokenize(bufstr_get(mf_online_rows,0)); OT_Check(uri_unescape(argv(1))=="Main menu","decode menu");',
          'tokenize(bufstr_get(mf_online_rows,1)); OT_Check(uri_unescape(argv(2))=="surf_test" && uri_unescape(argv(3))=="Bonus 2","decode map and course");',
          'tokenize(bufstr_get(mf_online_rows,2)); OT_Check(uri_unescape(argv(1))=="Spectating","decode spectator");',
          'OT_Check(tokenize(bufstr_get(mf_online_rows,0))==6 && argv(4)=="0123abcd" && argv(5)=="","P2296: who, no join target in the menu");',
          'tokenize(bufstr_get(mf_online_rows,1)); OT_Check(argv(4)=="89abcdef" && uri_unescape(argv(5))=="play.proto.bar:27510","P2296: who and lobby address");',
          'tokenize(bufstr_get(mf_online_rows,2)); OT_Check(argv(4)=="-" && argv(5)=="","P2296: bad id and foreign host dropped");']
for invalid in (dict(result, players=None), dict(result, page=1), dict(result, total=4), dict(result, players=result['players']+[result['players'][0]]), dict(result, players=[dict(result['players'][0], status='Fake')]+result['players'][1:])):
    checks.append('OT_Check(!OT_Take('+raw(invalid)+'),"reject invalid reply without replacing snapshot");')
lean = {k: v for k, v in result.items() if k not in ('visible', 'sharing_link')}
lean['players'] = [{k: v for k, v in p.items() if k not in ('who', 'addr')} for p in result['players'][:2]]; lean['total'] = 2
checks.extend(['OT_Check(mf_online_count==3,"valid snapshot retained");',
               'OT_Check(OT_Take('+raw(lean)+') && mf_online_count==2,"P2270: no sharing fields needed");',
               'tokenize(bufstr_get(mf_online_rows,1)); OT_Check(argv(4)=="-" && argv(5)=="" && uri_unescape(argv(2))=="surf_test","P2296: an older service (no who/addr) still lists");',
               'OT_Check(MF_Online(),"fixture consent active");',
               'menu_active=TRUE; menu_screen=SCREEN_MAIN; mf_online_tab=TRUE;',
               'MF_Cancel(); mf_wire=mf_presence_wire=mf_presence_req=ot_calls=0;',
               'MF_Ask("list","-","online"); r=mf_req;',
               'OT_Check(strstrofs(ot_url,"scope=online",0)>=0 && r>0,"request scoped challenge");',
               'MF_Reply(r,0,"{\\"ok\\":1}");',
               'OT_Check(ot_calls==1 && mf_req==0 && strstrofs(mf_online_note,"not available",0)>=0,"old service challenge refuses without signed POST");',
               'MF_Ask("list","-","online"); r=mf_req; mf_online_tab=FALSE;',
               'MF_Reply(r,0,"{\\"ok\\":1,\\"scope\\":\\"online\\"}");',
               'OT_Check(ot_calls==2 && mf_req==0,"hidden tab discards response");',
               'mf_online_tab=TRUE; MF_Ask("list","-","online"); r=mf_req;',
               'OT_Check(strstrofs(ot_url,"link=",0)<0,"P2270: no sharing link in the challenge");',
               'menu_screen=SCREEN_CREATE; ui_sidebar_canvas=\'640 400 0\';',
               'MF_Reply(r,0,"{\\"ok\\":1,\\"scope\\":\\"online\\"}");',
               'OT_Check(ot_calls==3 && mf_req==0,"compact Maps hides sidebar and cancels action");',
               'menu_screen=SCREEN_MAIN; MF_Ask("list","-","online"); r=mf_req; mf_phase=2; mf_online_count=0;',
               'MF_Reply(r,0,'+raw(result)+');',
               'OT_Check(mf_online_count==3 && mf_req==0,"reply route updates online snapshot");'])
(src/'fixture.qc').write_text(r'''
float ot_checks,ot_fail,ot_calls;
string ot_url;
float(string url,float req,string mime="",string form="") OT_URI = {
    ot_calls+=1;
    if (ot_url!="") strunzone(ot_url);
    ot_url=strzone(url);
    return TRUE;
};
void(float ok,string name) OT_Check = {
    ot_checks+=1;
    if (!ok) { ot_fail+=1; print(strcat("ONLINE_MENU_FAIL ",name,"\n")); }
};
float(string body) OT_Take = {
    local float ok;
    local int node;
    node=json_parse(body); ok=MF_OnlineTake(node); json_free(node); return ok;
};
void() OT_Fixture = {
    local float r;
'''+ '\n'.join(checks) +r'''
    if (!ot_fail) print(sprintf("ONLINE_MENU_PASS %g/%g\n",ot_checks,ot_checks));
    localcmd_local("quit\n");
};
''')
with (rig/'compile.log').open('w') as log:
    subprocess.run([str(compiler), '-O2', '-Wall', '-max_strings','4194304','-srcfile','m_progs.src'], cwd=src, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=60)
with (rig/'runtime.log').open('w') as log:
    cmd=[str(native),'-basedir',str(rig),'-game','ftesurf','-nohome','-stdout',
         '+set','vid_renderer','egl_headless','+set','sv_public','0',
         '+set','cl_nofake','1','+set','utf8_enable','0']
    subprocess.run(cmd,cwd=rig,env={**os.environ,'XDG_DATA_HOME':str(rig/'xdg')},stdout=log,stderr=subprocess.STDOUT,check=True,timeout=40)
log = (rig/'runtime.log').read_text(errors='replace')
print(rig)
print('\n'.join(l for l in log.splitlines() if 'ONLINE_MENU_' in l))
assert 'ONLINE_MENU_PASS' in log and 'ONLINE_MENU_FAIL' not in log
