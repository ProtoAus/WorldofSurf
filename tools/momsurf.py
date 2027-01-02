"""Compare local Momentum main-track Surf demos with original WOS, one tick at a time.

Linux, Python 3.11+, bubblewrap. Use trusted local release files and demos, not
an online server. No downloads. See momsurf.md for input and measurement limits.
"""
import argparse
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor
import hashlib
import json
import math
from pathlib import Path
import re
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import momreplay
import momstep
from momsurf_stats import Report


# Pin the SURF settings actually reported by the mover, not just its cfg.
PROFILE = ('mode 1 src 26 profile 0 grav 800 acc 5 airacc 150 maxair 30 fric 4 stop 75 '
           'maxspd 260 walk 0.52 jump 301.993 tic 0.015 maxvel {cap} hull 62/45 autobunny 1')
FILES = ('default.fmf', 'fteplug_hl2_amd64.so', 'ftesurf/qwprogs.dat', 'ftesurf/csprogs.dat',
         'ftesurf/cfg/default.cfg')
EXTRAS = ('cfg/maps', 'maps/tiers.txt', 'maps/zones', 'models', 'data/mapmeta.txt')


def digest(path, algorithm='sha256'):
    with path.open('rb') as f:
        return hashlib.file_digest(f, algorithm).hexdigest()


def check_demo(h):
    name = h['map']
    if not re.fullmatch(r'surf_[a-z0-9_-]{1,58}', name):
        raise ValueError('expected a lowercase surf_ map name')
    if (h['game_mode'], h['track_type'], h['track_number']) != (1, 0, 1) or not math.isclose(
            h['tick_interval'], .015, abs_tol=1e-8):
        raise ValueError(f'{name}: not main-track 15 ms Surf')
    return name


def check_run(rep, name, bsp):
    h, ticks = rep['header'], rep['ticks']
    if check_demo(h) != name or h['map_sha1'].lower() != bsp:
        raise ValueError(f'{name}: demo and local BSP do not match')
    if len(ticks) != h['ticks'] or any(t.tick != i for i, t in enumerate(ticks)):
        raise ValueError(f'{name}: incomplete replay')
    window = momreplay.run_window(rep['events'])
    if not window or not (0 < window[0] < window[1] < len(ticks)):
        raise ValueError(f'{name}: no complete timed window')
    start, stop = window
    if any(t.timer_state != 2 for t in ticks[start:stop]):
        raise ValueError(f'{name}: timer interrupted')
    return window


def profile_for(trial):
    return PROFILE.replace('src 26 ', 'src 1026 ') if trial else PROFILE


def simulate(server, install, name, folder, cases, curated=True, trial=False, *, chain=False, paired=()):
    if paired and (not chain or not set(paired).issubset(cases)):
        raise ValueError('pairinput requires named chain cases')
    # Only the new results folder is a writable host mount. Neither the real
    # player config nor the live data directory is visible to the engine.
    cmd = ['bwrap', '--unshare-net', '--unshare-pid', '--die-with-parent', '--clearenv',
           '--ro-bind', '/usr', '/usr', '--symlink', 'usr/lib', '/lib', '--symlink', 'usr/lib', '/lib64',
           '--symlink', 'usr/bin', '/bin', '--dev', '/dev', '--proc', '/proc', '--tmpfs', '/tmp',
           '--setenv', 'HOME', '/tmp', '--setenv', 'PATH', '/usr/bin',
           '--ro-bind', server, '/game/fteqw-sv64', '--bind', folder, '/game/ftesurf/momstep']
    for rel in (*FILES, f'ftesurf/maps/{name}.bsp'):
        cmd.extend(['--ro-bind', install / rel, '/game/' + rel])
    for rel in EXTRAS:
        path = install / 'ftesurf' / rel
        if path.exists():
            cmd.extend(['--ro-bind', path, '/game/ftesurf/' + rel])
    if curated:
        for kind in ('local', 'curated'):
            rel = f'ftesurf/data/maps/zones/{kind}/{name}.json'
            if (install / rel).is_file():
                cmd.extend(['--ro-bind', install / rel, '/game/' + rel])
    cmd.extend(['--chdir', '/game', './fteqw-sv64', '-nohome', '-port', '27597',
                '+set', 'cfg_save_auto', '0', '+set', 'sv_public', '0',
                '+set', 'sv_zones_curated', str(int(curated)),
                '+set', 'pm_mover_trial', str(int(trial)), '+plug_load', 'hl2',
                '+exec', 'cfg/default.cfg', '+map', name, '+wait', '+wait'])
    for key in cases:
        cmd.extend(['+pm_stepsim', f'momstep/{key}.in.txt', f'momstep/{key}.out.txt'])
        if chain:
            cmd.append('chain')
        if key in paired:
            cmd.append('pairinput')
    with (folder / 'server.log').open('xb') as log:
        subprocess.run(cmd + ['+quit'], stdin=subprocess.DEVNULL, stdout=log,
                       stderr=subprocess.STDOUT, timeout=90, check=True)


def map_rules(install, name, curated):
    # SV_FindZoneFile: first zone wins, including a zero (use cfg) cap.
    dirs = ['maps/zones/local', 'maps/zones/online']
    if curated:
        dirs = ['data/maps/zones/local', 'data/maps/zones/curated', 'maps/zones/curated'] + dirs
    rules = {'maxvel': 3500, 'zone': None}
    cfg = install / 'ftesurf/cfg/maps' / f'map_{name}.cfg'
    if cfg.is_file():
        rules['cfg_sha256'] = digest(cfg)
        values = re.findall(r'^set\s+sv_maxvelocity\s+(\d+)\b', cfg.read_text(), re.M)
        if values:
            rules['maxvel'] = int(values[-1])
    for rel in dirs:
        path = install / 'ftesurf' / rel / (name + '.json')
        if path.is_file():
            rules.update(zone=rel, zone_sha256=digest(path))
            cap = json.loads(path.read_bytes()).get('maxVelocity')
            if cap:
                rules['maxvel'] = int(cap)
            break
    return rules


def results(folder, key, name, count, cap, trial=False):
    log = (folder / 'server.log').read_bytes()
    expected = f'pm_stepsim: {count} ticks written to momstep/{key}.out.txt, 0 lines skipped'
    if log.count(expected.encode()) != 1 or b'Server spawned.' not in log:
        raise ValueError(f'{name}: server did not confirm {key}')
    head, out = momstep.read_out(folder / f'{key}.out.txt', strict=True)
    profile = profile_for(trial).format(cap=cap)
    if trial != (b'pm_mover_trial: runs on this map do not count.' in log):
        raise ValueError(f'{name}: wrong trial state')
    if head != f'# pm_stepsim map {name} {profile}':
        raise ValueError(f'{name}: unexpected map or settings: {head}')
    if len(out) != count or any(tick != i for i, tick in enumerate(out, 1)):
        raise ValueError(f'{name}: wrong tick sequence in {key}')
    return out


def run_map(job):
    server, install, root, name, demos, curated, trial = job
    folder = root / name
    folder.mkdir()
    path = install / 'ftesurf/maps' / (name + '.bsp')
    bsp = digest(path, 'sha1')
    rules = map_rules(install, name, curated)
    cases = {}
    for demo in demos:
        key = digest(demo, 'sha1')
        if key in cases:
            raise ValueError(f'{name}: duplicate demo {key}')
        rep = momreplay.parse(demo)
        window = check_run(rep, name, bsp)
        count = momstep.write_seeds(rep, key, folder / f'{key}.in.txt')
        cases[key] = {'window': window, 'count': count, 'version': rep['header']['version']}
    simulate(server, install, name, folder, cases, curated, trial)
    if digest(path, 'sha1') != bsp or rules != map_rules(install, name, curated):
        raise ValueError(f'{name}: BSP or rules changed during comparison')
    return name, {'bsp': bsp, **rules, 'demos': cases}


def grade(root, maps, demos, trial=False):
    paths = {digest(p, 'sha1'): p for p in demos}
    with (root / 'outliers.csv').open('x', newline='') as stream:
        report = Report(stream)
        for name, info in maps.items():
            folder = root / name
            log = (folder / 'server.log').read_bytes()
            for key, case in info['demos'].items():
                rep = momreplay.parse(paths[key])
                check_run(rep, name, info['bsp'])
                out = results(folder, key, name, case['count'], info['maxvel'], trial)
                report.add(name, key, rep, out, log)
        report.save(root / 'summary.json')


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--server', required=True, type=Path, help='matching standalone fteqw-sv64')
    p.add_argument('--install', required=True, type=Path, help='release root with ftesurf/maps')
    p.add_argument('--out', required=True, type=Path, help='new results directory')
    p.add_argument('--jobs', type=int, choices=range(1, 5), default=1)
    p.add_argument('--shipped-only', action='store_true', help='ignore downloaded zones, unlike local hosting')
    p.add_argument('--trial', action='store_true', help='require the unranked Surf mover 1026')
    p.add_argument('demos', nargs='+', type=Path)
    a = p.parse_args()
    groups = defaultdict(list)
    for demo in a.demos:
        with demo.open('rb') as f:
            groups[check_demo(momreplay.read_header(f.read(512)))].append(demo)
    a.out.mkdir(mode=0o700)
    files = {'server': a.server, **{rel: a.install / rel for rel in FILES}}
    hashes = {k: digest(v) for k, v in files.items()}
    tasks = [(a.server.resolve(), a.install.resolve(), a.out.resolve(), name, demos, not a.shipped_only, a.trial)
             for name, demos in sorted(groups.items())]
    maps = {}
    with ProcessPoolExecutor(max_workers=a.jobs) as pool:
        for name, info in pool.map(run_map, tasks):
            maps[name] = info
            print(f'{len(maps)}/{len(tasks)} {name}: {len(info["demos"])} demos', flush=True)
    if hashes != {k: digest(v) for k, v in files.items()}:
        raise ValueError('installation changed during comparison')
    grade(a.out, maps, a.demos, a.trial)
    record = {'files': hashes, 'profile': profile_for(a.trial),
              'curated': not a.shipped_only, 'trial': a.trial, 'maps': maps}
    (a.out / 'manifest.json').write_text(json.dumps(record, indent=2) + '\n')


if __name__ == '__main__':
    main()
