#!/usr/bin/env python3
"""Check the compiled rolling mask against a scalar reference. Args: fteqcc qcvm."""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
N = 64
# Cell x,y; eye height; PVS cluster; trace and PVS budgets; PVS enabled.
FRAMES = ([(0, 0, 0, 1, 1024, 1024, 1)] * 4 + [
    # Fully refreshed: shift within this cluster, then cross both seams.
    (-1, 1, 0, 1, 64, 192, 1), (-1, 1, -256, 1, 64, 1, 1),
    (0, 0, -257, 1, 17, 1, 1), (8, -8, 0, 1, 4, 1, 1),
    (0, 0, 0, 1, 0, 1, 1), (-1, 1, 256, 2, 64, 45, 1),
    # A partially refreshed cluster must restart, not skip, after a move.
    (1, -1, 256, 2, 0, 23, 1), (-1, 1, 256, 2, 64, 0, 1),
    (-1, 1, 257, 2, 64, 192, 1), (-3, -1, -555, 3, 7, 1, 1),
    (5, -9, -555, 3, 0, 4096, 1), (-64, 63, 0, 4, 129, 44, 1),
    (-65, 64, 0, 4, 1024, 400, 1), (-65, 64, 0, 5, 702, 507, 1),
    (123, -134, 15, 6, 768, 1, 0), (124, -135, 16, 7, 19, 3, 0),
    (124, -135, 16, 7, 3, 3, 1), (124, -135, 16, 7, 0, 0, 1),
    # Teleport without changing cluster, then fill and revisit closed lines.
    (-124, 130, 15, 7, 0, 5, 1),
] + [(-124, 130, 15, 7, 1024, 1, 1)] * 4 + [
    (-128, 128, 15, 7, 1024, 1, 1), (-124, 130, 15, 8, 0, 4096, 1),
] + [(0,0,200,9,1024,1024,1)] * 4 + [(0,0,-200,9,64,8,1), (0,0,1024,9,64,8,1)])

# qcvm has no world, cvars or memory builtins. Use deterministic probes and
# word copies here. The in-game test exercises the actual engine builtins.
RIG = r'''
void(...) print = #1;
string(float x) ftos = #2;
float(vector v) vlen = #7;
float(float x) floor = #14;
string(int x) itos = #17;
#define TRUE 1
#define FALSE 0
float snow_v2, snow_rdens, snow_rtop, cluster, limit, pvslimit, usepvs;
float lookups;
float(float x) fabs = { return x < 0 ? -x : x; };
float(float x) rint = { return floor(x + 0.5); };
float(float a, float b) min = { return a < b ? a : b; };
float(float a, float b) max = { return a > b ? a : b; };
float(float a, float x, float b) bound = { return max(a, min(x, b)); };
void(__variant *dst, __variant *src, int bytes) memcpy =
{
    local int *d;
    local int *s;
    local int j;
    d = (int *)dst; s = (int *)src;
    for (j = 0i; j < bytes / 4i; j = j + 1i) d[j] = s[j];
};
float(string k) cvar =
{
    if (k == "r_snow_range") return 1024;
    if (k == "r_snow_pvs") return usepvs;
    if (k == "r_snow_masktraces") return limit;
    if (k == "r_snow_pvstests") return pvslimit;
    if (k != "r_snow_maskfill") print("FAIL cvar\n");
    return 0;
};
#define checkbuiltin(x) 1
float(vector point) pvscluster = { return cluster; };
void(string k, string v) cvar_set = {};
string(string fmt, float x, float y, float cell) sprintf = { return ""; };
float(vector p) Snow_Roof =
{
    snow_mtr = snow_mtr + 1;
    snow_rdens = (p_x < 0) ? 0.5 : 1;
    snow_rtop = 12345;
    print("T ", ftos(p_x), " ", ftos(p_y), "\n");
    return p_z - 100;
};
float(float i, vector eye) Snow_CellVisible =
{
    print("V ", ftos(i), "\n");
    // Some columns don't intersect the snow volume; they cost no PVS test.
    if ((i & 3) == 0) return TRUE;
    snow_pvstests = snow_pvstests + 1;
    return (i + cluster) & 1;
};
void() Snow_MaskUpload = { print("upload\n"); snow_mdirty = 0; };
'''


def mask_case(source, wide):
    def func(name):
        pos = source.index(' ' + name + ' =\n')
        return source[source.rindex('\n', 0, pos):source.index('\n};', pos) + 3] + '\n'
    code = source[source.index('#define SNOW_MN '):source.index('entity snow_probe;')] + RIG
    for name in ['Snow_MaskReset', 'Snow_MaskRings', 'Snow_MaskTexel',
                 'Snow_MaskCloseLine', 'Snow_MaskFrame']:
        part = func(name)
        if name == 'Snow_MaskFrame':
            # Count actual refresh visits separately from logical steps.
            key = 'cx = pcx + snow_ringx[snow_pvscur];'
            assert part.count(key) == 1
            part = part.replace(key, 'lookups = lookups + 1; ' + key)
        code += part
    init = []
    for key in 'mtex mcx mcy mz mbot mtop mden mvis mvep ringx ringy'.split():
        kind, size = ('int', 8193) if key == 'mtex' else ('float', 4097)
        code += f'{kind} buf_{key}[{size}];\n'
        init.append(f'snow_{key} = &buf_{key}[0];')
    code += 'void() main = { local float i;\n' + '\n'.join(init)
    code += f'\nsnow_v2 = {int(wide)}; snow_mw = {128 if wide else 64};\n'
    code += '''
    snow_ringx[4096] = 12345; snow_ringy[4096] = -12345;
    Snow_MaskRings();
    if (snow_ringx[4096] != 12345 || snow_ringy[4096] != -12345) print("FAIL ring overrun\\n");
    for (i = 0; i < 4096; i = i + 1)
        print("R ", ftos(snow_ringx[i]), " ", ftos(snow_ringy[i]), "\\n");
    '''
    for frame, (x, y, z, cl, budget, tests, on) in enumerate(FRAMES):
        code += 'lookups = 0;\n'
        code += f'''
        cluster = {cl}; limit = {budget}; pvslimit = {tests}; usepvs = {on};
        Snow_MaskFrame('{32*x} {32*y} {z}');
        if (snow_pvstests > pvslimit) print("FAIL total visibility budget\\n");
        print("cursors ", ftos(snow_mcursor), " ", ftos(snow_pvscur), "\\n");
        for (i = 0; i < 4096 * {1+wide}; i = i + 1)
            print(itos(snow_mtex[i]), "\\n");
        if (snow_mtex[{4096*(1+wide)}] != 0i) print("FAIL overrun\\n");
        '''
        if frame in (5, 6, 7, 8):
            code += 'if (lookups) print("FAIL redundant PVS scan\\n");\n'
        if frame == 10:
            code += 'if (!lookups) print("FAIL stale PVS skipped\\n");\n'
    return code + 'print("done\\n");\n};\n'


def expected(wide):
    ring = sorted(((dx, dy) for dy in range(-32, 32) for dx in range(-32, 32)),
                  key=lambda d: max(abs(d[0]), abs(d[1])))
    for dx, dy in ring:
        yield f'R {dx} {dy}'
    closed = 0xff00ffff
    step = 1 + wide
    tags = {}
    tex = [closed] * (N*N*step)
    epoch = px = py = last = scan_z = 0
    pending = False
    enabled = None
    trace = pvs = 0
    for x, y, z, cl, budget, tests, on in FRAMES:
        on = bool(on and tests)
        dirty = (px, py) != (x, y)
        if dirty:
            trace = pvs = 0
            for i in range(N*N):
                # The positive mod of every incoming world coordinate.
                if ((i % N - x + 32) % N + x - 32 not in range(px-32, px+32) or
                        (i // N - y + 32) % N + y - 32 not in range(py-32, py+32)):
                    tags.pop(i, None)
                    tex[step*i] = 0xffffffff
                    if wide:
                        tex[step*i+1] = closed
        if max(abs(x-px), abs(y-py)) > 8 or on != enabled:
            tags.clear()
            pending = False
            tex[:] = [closed] * len(tex)
            trace = pvs = 0
            dirty = True
        px, py, enabled = x, y, on
        if not trace or abs(z - scan_z) > 256:
            trace, scan_z = 0, z
        if cl != last:
            last, pvs, epoch = cl, 0, epoch + 1
            pending = True
        remaining = tests
        for refresh in (False, True):
            pos, left = (pvs, tests) if refresh else (trace, budget)
            stop = min(pos + 1024, len(ring))
            if refresh and (not on or not pending):
                pvs = stop
                continue
            while pos < stop and left and (not on or remaining):
                dx, dy = ring[pos]
                pos += 1
                cx, cy = x+dx, y+dy
                i = cy % N * N + cx % N
                old = tags.get(i)
                if refresh:
                    if not old or old[3] == epoch:
                        continue
                else:
                    if old and abs(old[2] - z) <= 256:
                        continue
                    yield f'T {cx*32+16} {cy*32+16}'
                free = i % 4 == 0
                if on:
                    yield f'V {i}'
                    if not free:
                        remaining -= 1
                if not refresh or not free:
                    left -= 1
                height = old[2] if refresh else z
                tags[i] = (cx, cy, height, epoch)
                bot = 32768 + height - 100 if (not on or free or (i+cl) & 1) else 65535
                density = 128 if cx < 0 else 255
                val = [0xff000000 | (density << 16) | ((bot & 255) << 8) | (bot >> 8)]
                if wide:
                    val.append(0xff0039b0)  # 32768 + 12345, big-endian height
                dirty |= tex[i*step:i*step+step] != val
                tex[i*step:i*step+step] = val
            if refresh:
                pvs = pos
            else:
                trace = pos
        if pvs == N*N:
            pending = False
        if dirty:
            yield 'upload'
        yield f'cursors {trace} {pvs}'
        for value in tex:
            yield f'{value:x}'
    yield 'done'


def main(compiler, vm):
    source = (ROOT / 'src/client/cl_snow.qc').read_text()
    for wide in [False, True]:
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp)
            (p / 'mask.qc').write_text(mask_case(source, wide))
            (p / 'progs.src').write_text('progs.dat\nmask.qc\n')
            subprocess.run([str(Path(compiler).resolve()), '-Tfte', '-O2'], cwd=p, check=True)
            out = subprocess.check_output([str(Path(vm).resolve()), 'progs.dat'], cwd=p, text=True)
            # The very first perimeter is a single point (QC can print -0).
            lines = [line.replace(' -0', ' 0') if line.startswith('R ') else line
                     for line in out.splitlines()]
            rows = list(expected(wide))
            for i, (got, want) in enumerate(zip(lines, rows, strict=True)):
                if got != want:
                    raise SystemExit(f'mask v{1+wide} row {i}: got {got!r}, expected {want!r}')
            print(f'PASS mask v{1+wide}: {len(rows)} ordered records, {len(FRAMES)} frames')


if __name__ == '__main__':
    main(*sys.argv[1:])
