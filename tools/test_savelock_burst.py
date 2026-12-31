"""P2614: execute QC cursor/hold/rewind helpers in an isolated dedicated VM.

Supply a local BSP supported by the server (put any needed plugins beside the
server), fteqcc and a free loopback port. No player data, network or GPU test.
"""
import argparse
from pathlib import Path
import re
import shutil
import socket
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def function(text, name):
    match = re.search(r'(?ms)^(?:float|void|string|vector)\([^\n]*\) ' + name +
                      r' =(?:\n\{.*?^\};| \{[^\n]*\};)', text)
    if not match:
        raise ValueError(name)
    return match.group()


def subject():
    w = (ROOT / 'src/client/cl_warpop.qc').read_text()
    s = (ROOT / 'src/server/sv_warpop.qc').read_text()
    rw = (ROOT / 'src/client/cl_rewind.qc').read_text()
    trail = (ROOT / 'src/client/cl_trailstate.qc').read_text()
    prefix = (ROOT / 'src/client/cl_trailreplay.qc').read_text()
    defs = (ROOT / 'src/shared/sh_defs.qc').read_text()
    constants = re.findall(r'^#define (?:WOP\w*|STAT_FS_(?:WOPRANGE|RWFLOOR|WOPROW|SLORG|SLANG|SLVEL)) .*',
                           defs + '\n' + w, re.M)
    return '\n'.join(constants + [STUBS, function(s, 'SV_WopCurRow'),
        function(s, 'SV_WarpOpRange'), function(rw, 'Rewind_PracticeCursor'),
        function(trail, 'Trail_RawN'), function(trail, 'Trail_CursorRow'),
        function(prefix, 'Trail_ReplayClear'), function(prefix, 'Trail_RewindPrefixAt'),
        w[w.index('string wop_range_src'):w.index('void() WarpOp_Cur =')]] +
        [function(w, 'WarpOp_' + name) for name in
         ('Lookup', 'Unanswered', 'StepIdx', 'Offset', 'Walk', 'RowAt', 'RepeatBlocked')] + [TESTS])


STUBS = r'''
#pragma noref 1
float(string kind, float flags) buf_create_ex = #460;
.string wop_cur, wop_range;
vector wop_rowang, wop_rowvel;
float rec_sl_org, ack, cltime, wop_latest, tr_practice, rw_tas, tr_tick, tr_cur_t;
float tr_loadseq, tr_slseq, eventseq, pending, rw_leave, tr_raw, tr_rawn, tr_cur_flags;
float tr_rep_raw, tr_rep_n, tr_rep_tick, tr_rep_end, tr_rep_ack, tr_rep_go;
vector tr_cur_ang, tr_cur_vel;
string boundary;
float() SaveEvent_Pending = { return pending; };
float() SaveEvent_Seq = { return eventseq; };
float wop_lookup[WOP_LOOKUP], wop_seq[WOP_RING], wop_qt[WOP_RING], wop_op[WOP_RING], wop_q[WOP_RING], wop_blind[WOP_RING];
float wop_c_ok, wop_tgclk, wop_tgstore, wop_tgcar, wop_x_ok;
string wop_c_src;
vector wop_c_org[5], wop_c_ang[5], wop_c_vel[5], wop_x_org[4], wop_x_ang[4], wop_x_vel[4];
vector wop_tgang, wop_tgorg, wop_tgvel;
float() WarpOp_Ack = { return ack; };
string(float stat) getstats = { return stat == STAT_FS_RWFLOOR ? boundary : self.wop_range; };
float(float stat) getstatf = { return 0; };
float(string s, float limit) Watch_OwnViewNumber = { return s != "bad"; };
void(float row) WarpOp_KRow = {};
float(float base, float cnt, float pos) SV_WarpOpClk = { return pos * 100; };
vector(float r) SV_WarpOpRow = {
    wop_rowang = [r, r + 1, 1]; wop_rowvel = [-r, 3, 0]; return [r + 1, 2, 3];
};
'''

TESTS = r'''
float checks, failures;
void(float ok, string label) Check = {
    checks += 1;
    if (!ok) { failures += 1; bprint(2, strcat("BURST FAIL: ", label, "\n")); }
};
void() worldspawn = {
    local float i, n, cursor, k, at, d;
    self = spawn();
    rec_sl_org = 1; wop_c_ok = wop_x_ok = 1;
    // Both directions, through wrap, including an even list's opposite row.
    for (n = 7; n <= 16; n += 1) {
        for (cursor = 1; cursor <= n; cursor += 1) {
            self.wop_cur = wop_c_src = sprintf("C 100 %g %g", cursor, n);
            SV_WarpOpRange(self, 0, n, cursor);
            WarpOp_Range();
            Check(wop_range_n == min(n - 7, WOP_RANGE_ROWS), "range count");
            for (k = 0; k < wop_range_n; k += 1) {
                d = (4 + floor(k/2)) * ((k & 1) ? -1 : 1);
                at = WarpOp_Offset(cursor, n, d);
                if (at == 1 || at == n) continue; // C, not R
                Check(WarpOp_RowAt(at, cursor, n), "known row");
                Check(wop_tgorg_x == at && wop_tgvel_x == 1 - at && wop_tgang_y == at && wop_tgclk == at * 100, "pose, speed, aim and clock");
            }
        }
    }
    wop_x_ok = 0; Check(!WarpOp_RowAt(4, 16, 16), "missing chain"); wop_x_ok = 1;
    wop_c_src = "C 101 16 16";
    Check(!WarpOp_RowAt(4, 16, 16), "stale outer snapshot");
    self.wop_range = "R a 1 2 3"; WarpOp_Range(); Check(!wop_range_n, "torn row");
    self.wop_range = "R a 1 2 3 4 5 6 7 8 9 bad"; WarpOp_Range(); Check(!wop_range_n, "bad row");
    wop_op[0] = WOP_LOAD; wop_seq[0] = 100; wop_q[0] = 1;
    for (i = 1; i <= 4; i += 1) {
        Check(!WarpOp_RepeatBlocked(), "known repeat before ack");
        wop_seq[i] = 100 + i; wop_q[i] = 1 + i; wop_op[i] = WOP_NEXT;
    }
    Check(WarpOp_RepeatBlocked() && WarpOp_Walk(14, 16, 0) == 2, "bounded burst wraps");
    ack = 101; Check(!WarpOp_RepeatBlocked(), "one ack makes room");
    wop_blind[2] = WOPB_REFUSED;
    Check(WarpOp_RepeatBlocked() && WarpOp_Walk(15, 16, 0) == 1, "refusal does not move cursor");
    wop_blind[2] = WOPB_BLIND; Check(WarpOp_RepeatBlocked(), "blind predecessor");
    wop_seq[6] = 232; wop_lookup[104] = 6; wop_latest = 232;
    Check(WarpOp_Lookup(104) == 4 && WarpOp_Lookup(232) == 6 && WarpOp_Lookup(233) < 0, "sequence alias");
    wop_seq[4] = -1; Check(WarpOp_Lookup(104) < 0, "retired slot");
    tr_tick = 0.015; boundary = "2 107"; tr_cur_t = 0.36;
    tr_loadseq = tr_slseq = eventseq = 2;
    Check(Rewind_PracticeCursor(), "cold prefix");
    rw_tas = 1; Check(!Rewind_PracticeCursor(), "TAS remains exact"); rw_tas = 0;
    rw_leave = 1; Check(!Rewind_PracticeCursor(), "ESC keeps native head"); rw_leave = 0;
    pending = 1; Check(!Rewind_PracticeCursor(), "incomplete event"); pending = 0;
    eventseq = 3; Check(!Rewind_PracticeCursor(), "trail not caught up");
    tr_slseq = 3; Check(Rewind_PracticeCursor(), "save does not replace load");
    tr_loadseq = 3; Check(!Rewind_PracticeCursor(), "previous floor after load");
    boundary = "3 107"; tr_cur_t = 107 * tr_tick; Check(!Rewind_PracticeCursor(), "load boundary");
    tr_cur_t += 0.3; Check(!Rewind_PracticeCursor(), "live suffix");
    boundary = "3 0"; tr_cur_t = 0.36; Check(!Rewind_PracticeCursor(), "warm prefix");
    tr_raw = buf_create_ex("string", 0); tr_rawn = 2;
    bufstr_set(tr_raw, 0, "0.36 10 0 30 200 0 0 1 0 0 10 0 0 5");
    bufstr_set(tr_raw, 1, "0.36 11 0 30 300 0 0 0 0 0 20 0 0 7");
    Trail_RewindPrefixAt(Trail_CursorRow(0));
    Check(tr_rep_n == 1 && tr_cur_vel_x == 200 && tr_cur_ang == '5 10 0' && tr_cur_flags == 1, "first duplicate");
    Trail_RewindPrefixAt(Trail_CursorRow(1));
    Check(tr_rep_n == 2 && tr_cur_vel_x == 300 && tr_cur_ang == '7 20 0' && !tr_cur_flags, "second duplicate");
    Trail_ReplayClear(); buf_del(tr_raw);
    bprint(2, sprintf("BURST RESULT checks=%g failures=%g\n", checks, failures));
};
void() main={}; void() StartFrame={}; void() SetNewParms={}; void() SetChangeParms={};
void() ClientConnect={}; void() PutClientInServer={}; void() ClientDisconnect={}; void() ClientKill={};
void() PlayerPreThink={}; void() PlayerPostThink={}; void() SpectatorConnect={}; void() SpectatorThink={}; void() SpectatorDisconnect={};
'''


def main():
    p = argparse.ArgumentParser(description=__doc__)
    for name in ('qcc', 'server', 'map'):
        p.add_argument('--' + name, required=True, type=Path)
    args = p.parse_args()
    with tempfile.TemporaryDirectory(prefix='wop-burst-') as tmp:
        base = Path(tmp)
        game = base / 'ftesurf'
        (game / 'maps').mkdir(parents=True)
        shutil.copyfile(args.map, game / 'maps/start.bsp')
        shutil.copyfile(ROOT / 'src/defs/sv_defs.qc', base / 'defs.qc')
        (base / 'test.qc').write_text(subject())
        (base / 'progs.src').write_text('ftesurf/qwprogs.dat\ndefs.qc\ntest.qc\n')
        (base / 'default.fmf').write_text('FTEMANIFEST 1\nGAME BurstUnit\nNAME "Burst unit"\nBASEGAME ftesurf\nDISABLEHOMEDIR 1\nMAINCONFIG unused\n')
        with args.map.open('rb') as bsp:
            plugin = 'plug_load hl2\n' if bsp.read(4) == b'VBSP' else ''
        (game / 'unit.cfg').write_text('cfg_save_auto 0\nsv_public 0\nsv_progs qwprogs.dat\n' +
                                       plugin + 'map start\nquit\n')
        subprocess.run([args.qcc.resolve(), '-srcfile', 'progs.src'], cwd=base, check=True, timeout=30)
        with socket.socket(type=socket.SOCK_DGRAM) as probe:
            probe.bind(('127.0.0.1', 0))
            port = probe.getsockname()[1]
        proc = subprocess.run([args.server.resolve(), '-nohome', '-manifest', base / 'default.fmf',
                               '-basedir', base, '-port', str(port), '+exec', 'unit.cfg'],
                              cwd=base, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
        results = re.findall(rb'BURST RESULT checks=(\d+) failures=(\d+)', proc.stdout)
        if proc.returncode or not results or any(int(n) != 1001 or int(f) for n, f in results):
            raise SystemExit(proc.stdout.decode(errors='replace'))
        print('QC burst checks passed:', int(results[0][0]))


if __name__ == '__main__':
    main()
