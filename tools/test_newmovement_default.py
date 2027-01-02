#!/usr/bin/env python3
"""P3046, P3054: every kind of play has its number of the movement, and nothing goes back to the one before it.

Always: no cfg names the old switch sv_newmovement, and lobby.cfg names no day of notice; with --engine (the engine's checkout)
also that nothing can change that setting and that the older movement's file is gone.

With --server (a folder with fteqw-sv64, the HL2 plugin and qwprogs.dat) and --maps (one or more folders with .bsp files),
headless servers in a throwaway folder, without network settings of their own:
  fresh   an install without any settings: every kind of map has its number from 25 to 30
  lobby   the same with cfg/lobby/lobby.cfg, as a lobby starts; a Battle map too
  asked   sv_newmovement 0, by hand and as a saved setting, and a map change: still the same numbers
Kinds whose map is in none of the folders are named and skipped; Surf, bhop and ahop must be there.
Take the machine's game lock yourself.
"""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CFG = ROOT / 'ftesurf' / 'cfg'
#        kind       a map of it                      number  settings
KINDS = (('Surf',   'surf_ace',                      31, ()),
         ('bhop',   'bhop_eazy',                     25, ()),
         ('ahop',   'ahop_rainbow',                  27, ()),
         ('Trick',  'surf_trick_compact_b04',        28, ()),
         ('kz',     'kz_natureblock',                30, ()),
         ('HL2',    'surf_ace',                      29, ('+set', 'sv_movementprofile', 'hl2-post')))
BATTLE = ('Battle', 'surf_courtyard',                30, ())
failed = []


def check(name, got, want):
    ok = got == want
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else ': got %r, want %r' % (got, want)))
    if not ok:
        failed.append(name)


def settings():
    """name -> last value, of one cfg."""
    def read(path):
        out = {}
        for line in path.read_text(encoding='utf-8', errors='replace').splitlines():
            m = re.match(r'\s*(?:set[a]?\s+)?([A-Za-z_]\w*)\s+("[^"]*"|\S+)', line)
            if m and not line.lstrip().startswith('//'):
                out[m[1]] = m[2].strip('"')
        return out
    lobby = read(CFG / 'lobby' / 'lobby.cfg')
    check('lobby.cfg names no last day', lobby.get('run_resume_notice'), '')
    check('no cfg names the old switch', [str(p.relative_to(CFG)) for p in sorted(CFG.rglob('*.cfg')) if 'sv_newmovement' in read(p)], [])


def engine_default(engine):
    root = engine if (engine / 'server/sv_phys.c').exists() else engine / 'engine'
    m = re.findall(r'cvar_t sv_newmovement = CVARFD\("sv_newmovement", "(\d)", ([A-Z_|]+),', (root / 'server/sv_phys.c').read_text(errors='replace'))
    check('the switch is 1 and nothing can change or save it', m, [('1', 'CVAR_NOSET|CVAR_NOSAVE')])
    check('the older movement is gone', (root / 'common/pm_source.c').exists(), False)


class Rig:
    def __init__(self, server, maps):
        self.dir = Path(tempfile.mkdtemp(prefix='newmovement-'))
        self.maps = {}
        for folder in maps:
            for f in folder.glob('*.bsp'):
                self.maps.setdefault(f.stem.lower(), f)
        self.server = server

    def install(self, name):
        top = self.dir / name
        (top / 'ftesurf/maps').mkdir(parents=True)
        for f in self.server.iterdir():
            if f.name.startswith(('fteqw-sv', 'fteplug_hl2')):
                shutil.copy2(f, top)
        shutil.copy2(ROOT / 'default.fmf', top)
        shutil.copy2(self.server / 'qwprogs.dat', top / 'ftesurf')
        shutil.copytree(CFG, top / 'ftesurf/cfg')
        for m in {k[1] for k in KINDS + (BATTLE,)}:
            if m in self.maps:
                (top / 'ftesurf/maps' / (m + '.bsp')).symlink_to(self.maps[m])
        return top

    def run(self, top, *words):
        """The settings a server shows after each `show`, in order."""
        cmd = [str(next(top.glob('fteqw-sv*'))), '-basedir', str(top), '-nohome', '-port', '27993', '+set', 'sv_public', '0',
               '+set', 'rec_enable', '0', '+set', 'lobby_master', '']
        n = 0
        for w in words:
            if w == 'show':
                n += 1
                cmd += ['+wait'] * 3 + ['+serverinfo', '+echo', 'SHOWN%d' % n]
            else:
                cmd.append(w)
        r = subprocess.run(cmd + ['+quit'], cwd=top, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           timeout=120, encoding='utf-8', errors='replace')
        text = re.sub(r'\^\d', '', r.stdout)
        parts = re.split(r'(?m)^SHOWN\d+\s*$', text)[:-1]
        found = [re.findall(r'(?m)^pm_sourceversion\s+(\d+)', p) for p in parts]
        if len(found) != n or not all(found):
            print(text[-3000:])
            raise SystemExit('the server showed %d of %d answers (exit %d)' % (sum(map(bool, found)), n, r.returncode))
        return [int(f[-1]) for f in found]


def live(server, maps):
    rig = Rig(server, maps)
    try:
        kinds = [k for k in KINDS if k[1] in rig.maps]
        for k in KINDS + (BATTLE,):
            if k[1] not in rig.maps:
                print('SKIP %s: no %s.bsp' % (k[0], k[1]))
        check('Surf, bhop and ahop maps are here', {'Surf', 'bhop', 'ahop'} <= {k[0] for k in kinds}, True)
        plain = [k for k in kinds if not k[3]]
        extra = [k for k in kinds if k[3]]
        tour = lambda ks: [w for k in ks for w in ('+map', k[1], 'show')]
        numbers = lambda ks: {k[0]: k[2] for k in ks}
        named = lambda ks, got: dict(zip([k[0] for k in ks], got))

        fresh = rig.install('fresh')
        check('fresh install', named(plain, rig.run(fresh, *tour(plain))), numbers(plain))
        for k in extra:
            check('fresh install, ' + k[0], rig.run(fresh, *k[3], '+map', k[1], 'show'), [k[2]])

        inlobby = plain + ([BATTLE] if BATTLE[1] in rig.maps else [])
        lobby = rig.install('lobby')
        start = ('+exec', 'cfg/lobby/lobby.cfg', '+set', 'lobby_master', '')
        check('lobby', named(inlobby, rig.run(lobby, *start, *tour(inlobby))), numbers(inlobby))
        for name, top, first in (('lobby', lobby, start), ('own game', fresh, ())):
            got = rig.run(top, *first, '+map', plain[0][1], 'show', '+set', 'sv_newmovement', '0', '+sv_newmovement', '0', 'show', *tour(plain))
            check(name + ', asked for 0: the map that runs', got[:2], [plain[0][2]] * 2)
            check(name + ', asked for 0: the next maps', named(plain, got[2:]), numbers(plain))
        saved = rig.install('saved')
        (saved / 'ftesurf/old.cfg').write_text('sv_newmovement "0"\nseta sv_newmovement 0\nset sv_newmovement 0\n')
        check('0 saved by an older version', rig.run(saved, '+exec', 'old.cfg', '+map', plain[0][1], 'show'), [plain[0][2]])
    finally:
        shutil.rmtree(rig.dir, ignore_errors=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--engine', type=Path, help='engine checkout')
    ap.add_argument('--server', type=Path, help='folder with the server, its HL2 plugin and qwprogs.dat')
    ap.add_argument('--maps', type=Path, nargs='+', default=[], help='folders with .bsp files')
    a = ap.parse_args()
    settings()
    if a.engine:
        engine_default(a.engine)
    if a.server:
        live(a.server.resolve(), [m.resolve() for m in a.maps])
    else:
        print('SKIP the servers: no --server')
    print('\n%d failed' % len(failed) if failed else '\nall passed')
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
