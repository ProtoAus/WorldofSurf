#!/usr/bin/env python3
"""Exercise the real menu map-directory code in an isolated native QC VM.

Only the network call, connection state and consent input are synthetic. Uses
an owned temporary profile and a copy of src/. No game data or service needed.
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = r'''
float ct_requests, ct_id, ct_failed, ct_frame, ct_media, ct_deps;
float(string url, float id) CT_Media = {
    ct_media += 1;
    if (mmm_kind == 2) ct_deps += 1;
    return TRUE;
};
float(string url, float id) CT_Send = {
    ct_requests += 1;
    ct_id = id;
    return TRUE;
};
void(float ok, string label) CT_Check = {
    if (!ok) { ct_failed += 1; print(strcat("CAT_FAIL ", label, "\n")); }
};
void() CT_Run = {
    local float prior, i;
    local string body;
    local filestream f;
    body = strcat(MDL_HEAD, "dl surf_fixture surf m 2 123 2026-01-01 0 1 2\nbad row\n");
    menu_active = FALSE;
    ct_client = 1;
    Mdl_Ask();
    CT_Check(!ct_requests, "offline boot");
    ct_terms = FS_TERMS_ONLINE;
    ct_client = 2;
    Mdl_Ask();
    CT_Check(!ct_requests, "hidden and due");
    ct_client = 1;
    Mdl_Ask();
    CT_Check(ct_requests == 1 && ct_id > 0, "disconnected preload");
    prior = ct_id;
    ct_client = 2;
    mdl_sent = time - 11;
    Mdl_Ask();
    CT_Check(mdl_state == MDLS_NONE && mdl_req == prior, "hidden timeout still ticks");
    Mdl_Refresh();
    CT_Check(!Mdl_Reply(prior + 1, 0, body), "unrelated reply");
    CT_Check(Mdl_Reply(prior, 0, body), "late reply matched");
    for (i = 0; i < 10; i += 1) Mdl_Ask();
    CT_Check(ct_requests == 1 && !mdl_rows, "no reissue or adoption during play");
    f = fopen(MDL_FILE, FILE_READ);
    CT_Check(f < 0, "no file in play");
    if (f >= 0) fclose(f);
    menu_active = TRUE;
    Mdl_Ask();
    CT_Check(mdl_state == MDLS_SAVED && mdl_rows == 1 && mdl_bad == 1, "apply once on reopen");
    Mdl_Ask();
    CT_Check(ct_requests == 2 && ct_id != prior, "publish refresh not lost");
    CT_Check(!Mdl_Reply(prior, 0, body), "stale callback");
    Mdl_Reply(ct_id, 0, body);
    CT_Check(mdl_state == MDLS_SAME, "unchanged reply");
    Mdl_Ask();
    CT_Check(ct_requests == 2, "cooldown");
    Mdl_Refresh(); Mdl_Ask();
    menu_active = FALSE;
    Mdl_Reply(ct_id, 0, strcat(MDL_HEAD, "bad row\n"));
    CT_Check(ct_requests == 3 && !mdl_bad, "defer validation");
    menu_active = TRUE;
    Mdl_Ask();
    CT_Check(mdl_bad == 1 && mdl_state == MDLS_NONE, "all-invalid list refused");
    Mdl_Refresh(); Mdl_Ask();
    CT_Check(ct_requests == 4, "empty handle never blocks future requests");
    Mdl_Reply(ct_id, 503, body);
    CT_Check(!mdl_req && mdl_state == MDLS_NONE, "HTTP error");
    f = fopen(MDL_FILE, FILE_READ);
    CT_Check(f >= 0, "valid cache survives rejected responses");
    if (f >= 0) {
        fgets(f); fgets(f);
        CT_Check(!strcmp(fgets(f), "dl surf_fixture surf m 2 123 2026-01-01 0 1 2"), "prior row intact");
        fclose(f);
    }
    // Hold three responses through several real engine frames. No production URL is used.
    menu_active = FALSE;
    mmm_kind = 1; mmm_req = 71; mmm_sent = time - 21;
    mgs_req = 72; mgs_sent = time - 21;
    mdl_next = time + 300;
};
void() CT_Frame = {
    local float i;
    local string rows;
    ct_frame += 1;
    if (ct_frame == 1) {
        CT_Check(!mmm_req && !mgs_req && mgs_done && mmm_deps_due && !ct_media, "hidden expiry");
        CT_Check(!Mmm_Reply(71, 0, "FTESURF-MAPMETA 1\n"), "late metadata ignored");
        CT_Check(!Mgs_Reply(72, 0, "FTESURF-GOLDSRC 1\n"), "late GoldSrc ignored");
        menu_active = TRUE;
        ms_consent = FS_TERMS_ONLINE;
    } else if (ct_frame == 2) {
        CT_Check(ct_media == 1 && ct_deps == 1 && mmm_req, "resume dependency request");
        Mmm_Reply(mmm_req, 503, "");
        ms_consent = 1;
        menu_active = FALSE;
        mmm_done = 0; mmm_kind = 1; mmm_req = 73;
        Mmm_Reply(73, 503, "");
        CT_Check(!mmm_req && ct_media == 1 && mmm_deps_due, "failed metadata waits too");
        mmm_deps_due = 0; mmm_req = 74; mgs_req = 75; mdl_req = 76;
        rows = "ignored\n";
        for (i = 0; i < 8; i += 1) rows = strcat(rows, rows);
        Mmm_Reply(74, 0, strcat("FTESURF-MAPMETA 1\n", rows));
        Mgs_Reply(75, 0, strcat(MGS_HEAD, "\n", rows));
        rows = "dl surf_large surf m 2 123 2026-01-01 0 1 2\n";
        for (i = 0; i < 11; i += 1) rows = strcat(rows, rows);
        Mdl_Reply(76, 0, strcat(MDL_HEAD, rows));
    } else if (ct_frame == 6) {
        CT_Check(!mmm_job && !mgs_job && mmm_pending_len && mgs_pending_len, "no hidden spooling");
        CT_Check(mdl_pending_len > 80000 && !mdl_rows, "directory retained");
        menu_active = TRUE;
    } else if (ct_frame == 7) {
        CT_Check(mmm_job == 1 && mgs_job && !mmm_pending_len && !mgs_pending_len, "media accepted once");
        CT_Check(mdl_rows == 2048 && !mdl_pending_len, "large delayed directory");
        menu_active = FALSE;
    } else if (ct_frame == 10) {
        CT_Check(!mmm_lines && !mgs_lines && mmm_job && mgs_job, "hidden slices paused");
        menu_active = TRUE;
    } else if (ct_frame == 11) {
        CT_Check(mmm_lines == MMM_SLICE && mgs_lines == MGS_SLICE, "slices resumed");
    } else if (ct_frame == 19) {
        CT_Check(!mmm_job && !mgs_job && mgs_done && mmm_deps_due, "finished both jobs");
        if (!ct_failed) print("CAT_PASS\n");
        localcmd_local("quit\n");
    }
};
'''


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f'fixture hook changed: {old}')
    return text.replace(old, new)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('work-root', 'compiler', 'client'):
        parser.add_argument('--' + name, required=True, type=Path)
    args = parser.parse_args()
    work = args.work_root.resolve(strict=True)
    if not any((x / 'OWNER.md').is_file() for x in (work, *work.parents)):
        parser.error('work-root needs an ancestor OWNER.md')
    rig = Path(tempfile.mkdtemp(prefix='catalogue-', dir=work))
    print(rig, flush=True)
    (rig / 'OWNER.md').write_text('Isolated native menu catalogue test. No live data.\n')
    game = rig / 'ftesurf'
    (game / 'data').mkdir(parents=True)
    (rig / 'default.fmf').write_text('FTEManifestVer 1\nGAME wos\nBASEGAME ftesurf\nDISABLEHOMEDIR 1\n')
    (game / 'default.cfg').write_text('cfg_save_auto 0\ncl_idlefps 0\ncl_maxfps 100\nset utf8_enable 0\n')
    src = rig / 'src'
    shutil.copytree(ROOT / 'src', src)
    lobby = src / 'menu/m_lobby.qc'
    text = replace_once(lobby.read_text(), 'uri_get(strcat(dir, "/api/board?maps=1"),',
                        'CT_Send(strcat(dir, "/api/board?maps=1"),')
    before, ask = text.split('void() Mdl_Ask =')
    ask, after = ask.split('void() Mdl_Refresh =')
    ask = replace_once(ask, 'cvar("rec_terms")', 'ct_terms')
    lobby.write_text('float ct_client, ct_terms;\nfloat(string url, float id) CT_Send;\n' +
                     before + 'void() Mdl_Ask =' + ask + 'void() Mdl_Refresh =' + after)
    media = src / 'menu/m_mapmedia.qc'
    media.write_text('float(string url, float id) CT_Media;\n' + replace_once(
        media.read_text(), 'uri_get(strcat(MMM_BASE,', 'CT_Media(strcat(MMM_BASE,'))
    menu = src / 'menu/m_main.qc'
    text = replace_once(menu.read_text(), 'return menu_active || clientstate() == 1;',
                        'return menu_active || ct_client == 1;')
    text = replace_once(text, 'Describe_Menu();', 'CT_Run();\n\tDescribe_Menu();')
    # Execute the actual per-frame catalogue block; skip unrelated UI/online activity.
    start = text.index('void(vector screensize) m_draw =')
    block = text[text.index('catalogue = ui_catalogue_active();', start):text.index('Mzd_Pump();', start)]
    text = text[:start] + 'void() CT_Frame;\nvoid(vector screensize) m_draw = {\n' + (
        '\tlocal float catalogue;\n\t' + block + 'CT_Frame();\n};\n' +
        text[start:].replace(') m_draw =', ') CT_UnusedDraw =', 1))
    menu.write_text('void() CT_Run;\n' + text)
    (src / 'catalogue_fixture.qc').write_text(FIXTURE)
    with (src / 'm_progs.src').open('a') as manifest:
        manifest.write('\ncatalogue_fixture.qc\n')
    with (rig / 'compile.log').open('w') as log:
        subprocess.run([args.compiler.resolve(), '-max_strings', '4194304', '-srcfile', 'm_progs.src'],
                       stdout=log, stderr=subprocess.STDOUT, cwd=src, check=True, timeout=90)
    with (rig / 'runtime.log').open('w') as log:
        subprocess.run([args.client.resolve(), '-basedir', rig, '-game', 'ftesurf', '-nohome', '-stdout',
                        '+set', 'vid_renderer', 'egl_headless', '+set', 'sv_public', '0',
                        '+set', 'cfg_save_auto', '0', '+set', 'cl_discord', '0'], cwd=rig,
                       env={**os.environ, 'XDG_DATA_HOME': str(rig / 'xdg')}, stdout=log,
                       stderr=subprocess.STDOUT, check=True, timeout=40)
    log = (rig / 'runtime.log').read_text(errors='replace')
    if ('CAT_FAIL' in log or log.count('CAT_PASS') != 1 or
            log.count('no row of the directory') != 1 or log.count('saved 1 map(s)') != 1):
        raise SystemExit('catalogue fixture failed; inspect runtime.log')
    data = (game / 'data/mapdl.net.txt').read_bytes().splitlines()
    if (len(data) != 2050 or data[0] != b'FTESURF-MAPDL 1' or not data[1].startswith(b'# net ') or
            set(data[2:]) != {b'dl surf_large surf m 2 123 2026-01-01 0 1 2'}):
        raise SystemExit('bad saved catalogue after deferral')
    print('PASS hidden catalogue, late callback, reopen, publication, repeat and rejection')


if __name__ == '__main__':
    main()
