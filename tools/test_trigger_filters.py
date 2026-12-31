#!/usr/bin/env python3
"""Run cl_triggers' filter registration, resolution and note sampling in qclib.

Pass fteqcc, qcvm and an owned scratch directory. --baseline takes a pre-change
cl_triggers.qc and expects its 64-row cutoff instead, without the new notes.
"PASS multi" (P2462): the cached lookups equal TF_Find for every row and slot,
and a filter_multi judges its members through them.
Synthetic lump fields and brush slots, no engine geometry, I/O or network.
"""
import argparse
from pathlib import Path
import subprocess
import tempfile

SOURCE = Path(__file__).resolve().parents[1] / 'src/client/cl_triggers.qc'
PRE = r'''
#define TRUE 1
#define FALSE 0
#define TG_MAX 4
#define TG_SK_FILT 2
void(...) print = #1;
string(float n) ftos = #2;
entity() spawn = #3;
void(entity e) remove = {}; // reuse four probes: standalone qcvm has only ten edicts
float(string s) stof = #9;
float(string a, string b) strcmp = #11;
float(string a, string b) strcasecmp = #11; // all test names lowercase, no wildcards
float(string s, string part, float start) strstrofs = { return -1; };
string(string s, float start, float n) substring = { return "filter_"; };
entity world, tg_ent[TG_MAX], probes[TG_MAX];
.float tg_isbox, tg_fctx, tg_fname, tg_netgate, tg_netready, tg_neton;
float tg_n, tg_kind[TG_MAX], tg_io_gated[TG_MAX], tg_c_tele, tg_c_push, tg_c_speed;
float tg_c_fctx, tg_c_filt, tg_c_barrier, tg_c_event, tg_c_box;
vector tg_bmin[TG_MAX], tg_bmax[TG_MAX];
float(float i) TG_IOSource = { return FALSE; };
#define TG_IONameEventOK TG_IOSource
#define TG_RouteNameSource TG_IOSource
void(float i) TG_NoteServerTele = {};
void(float i) TG_NoteServerMover = {};
void(float why, string cls, string name) TG_Skip = {};
'''
LOAD = r'''
void(float total, float cap) RunLoad =
{
    local string cn, tname, filt, farg;
    local float i, fi, r, negu, negl, ftype;
    negu = negl = ftype = 0;
    farg = "";
    tf_n = tf_over = tf_rtmode = 0;
    tg_c_fname = tg_c_filt = tg_c_filtok = 0;
    cn = "filter_activator_name";
    filt = "route";
    for (i = 1; i <= total; i++)
    {
        tname = ftos(i);
        REGISTER_ROWS
    }
    tg_n = tg_c_tele = 3;
    for (i = 0; i < tg_n; i++)
    {
        if (!probes[i]) probes[i] = spawn();
        tg_ent[i] = probes[i];
        tg_ent[i].tg_fname = 0;
        tg_kind[i] = TG_TELE;
    }
    tg_filt[0] = "1";
    tg_filt[1] = ftos(total);
    tg_filt[2] = "missing";
    RESOLVE_SLOTS
    print("load ", ftos(total), " stored ", ftos(tf_n), " excess ", ftos(tf_over), "\n");
    if (total > cap)
    {
        if (tf_n != cap || tf_over != total-cap || tg_c_tele || tg_c_filt != 3 || tg_c_fname) return;
    }
    else
    {
        if (tf_n != total || tf_over || tg_c_tele != 3 || tg_c_fname != 2 || tg_c_filtok != 1) return;
        if (!tg_ent[0].tg_fname || !tg_ent[1].tg_fname || tg_ent[2].tg_fname) return;
        r = TF_Find(tg_filt[1]);
        if (r != total-1 || TF_EvalD(r, 0) != TFR_UNKNOWN) return;
        tf_rtmode = 1; tf_rtname = "route";
        if (TF_EvalD(r, 0) != TFR_PASS) return;
        tf_neg[r] = 1;
        if (TF_EvalD(r, 0) != TFR_FAIL) return;
        tf_rtname = "other";
        if (TF_EvalD(r, 0) != TFR_PASS) return;
        tf_class[r] = "filter_velocity";
        if (TF_EvalD(r, 0) != TFR_UNKNOWN) return;
    }
    print("PASS load ", ftos(total), "\n");
};
'''
MULTI = r'''
void() RunMulti =
{
    local float i;
    RunLoad(108, 128);
    for (i = 0; i < tg_n; i++)
        if (tg_filtidx[i] != TF_Find(tg_filt[i])) return;
    tf_class[5] = "filter_multi"; tf_type[5] = 0;
    tf_sub[40] = "1"; tf_sub[41] = "7"; tf_sub[42] = "missing";
    TF_Resolve();
    for (i = 0; i < tf_n * 8; i++)
        if (tf_sub[i] != "" && tf_subidx[i] != TF_Find(tf_sub[i])) return;
    if (tf_subidx[40] != 0 || tf_subidx[41] != 6 || tf_subidx[42] != -1) return;
    tf_rtmode = 1; tf_rtname = "route";
    if (TF_EvalD(5, 0) != TFR_PASS) return;
    tf_neg[6] = 1;
    if (TF_EvalD(5, 0) != TFR_FAIL) return;
    tf_type[5] = 1;
    if (TF_EvalD(5, 0) != TFR_PASS) return;
    tf_neg[6] = 0;
    print("PASS multi\n");
};
'''
NOTES = r'''
float cltime, predmove_offset, notes, lastwhy, tg_chain0, tg_route_live, tg_route_unk;
string(string fmt, float seq, float off, float first, float slot, float kind, float why, float bits) sprintf =
{ lastwhy = why; return fmt; };
void(string s) PE_Note = { notes++; };
NOTE_HELPER
void() RunNotes =
{
    local float i;
    for (i = 0; i < TG_MAX; i++)
    {
        if (!probes[i]) probes[i] = spawn();
        tg_ent[i] = probes[i]; tg_kind[i] = TG_TELE;
        TG_TeleNote(i, 10, TG_TN_GATE);
    }
    if (notes != 1 || lastwhy != TG_TN_GATE) return;
    TG_TeleNote(0, 10, TG_TN_FIRED);
    if (notes != 2 || lastwhy != TG_TN_FIRED) return;
    cltime = 1;
    TG_TeleNote(0, 9, TG_TN_GATE);
    TG_TeleNote(0, 10, TG_TN_FIRED);
    TG_TeleNote(1, 11, TG_TN_GATE);
    if (notes != 2) return;
    TG_TeleNote(1, 13, TG_TN_GATE);
    if (notes == 3) print("PASS notes\n");
};
'''


def fixture(source, baseline):
    def part(start, end):
        pos = source.index(start)
        return source[pos:source.index(end, pos)]

    code = PRE + part('#define TG_TELE ', '#define TG_MAX ')
    code += part('#define TF_MAX ', 'string tg_myname;')
    code += part('float  tg_c_fname;', 'float(string s) TT_Find =')
    rows = part('if (tname != "" && substring(cn, 0, 7)', '\n\t\tkind = 0;')
    resolve = part('// Filter resolution, after the walk.', '\n\tTG_IOResolve();')
    code += LOAD.replace('REGISTER_ROWS', rows).replace('RESOLVE_SLOTS', resolve)
    if not baseline:
        helper = part('#define TG_TN_FIRED ', 'void(float seq) GA_PredMove;')
        code += NOTES.replace('NOTE_HELPER', helper) + MULTI
    cases = [64, 65, 108, 128, 129]
    code += 'void() main = {\n' + ''.join(f'RunLoad({n}, {64 if baseline else 128});\n' for n in cases)
    code += '};\n' if baseline else 'RunNotes();\nRunMulti();\n};\n'
    expected = [f'PASS load {n}' for n in cases] + ([] if baseline else ['PASS notes', 'PASS load 108', 'PASS multi'])
    return code, expected


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ('qcc', 'qcvm', 'scratch'):
        parser.add_argument(arg, type=Path)
    parser.add_argument('--baseline', type=Path)
    args = parser.parse_args()
    code, expected = fixture((args.baseline or SOURCE).read_text(), bool(args.baseline))
    with tempfile.TemporaryDirectory(dir=args.scratch) as tmp:
        root = Path(tmp)
        (root / 'progs.src').write_text('progs.dat\nfilters.qc\n')
        (root / 'filters.qc').write_text(code)
        subprocess.run([args.qcc.resolve(), '-Tfte', '-O2'], cwd=root, check=True, timeout=20)
        out = subprocess.check_output([args.qcvm.resolve(), 'progs.dat'], cwd=root, text=True, timeout=20)
        print(out, end='')
        if [s for s in out.splitlines() if s.startswith('PASS ')] != expected:
            raise SystemExit('missing or unexpected trigger checkpoints')


if __name__ == '__main__':
    main()
