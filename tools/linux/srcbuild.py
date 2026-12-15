#!/usr/bin/env python3
"""Downloads for ./build.sh (a Linux source build).

  srcbuild.py vulkan <repo> <dest>   the pinned Vulkan headers from tarballs.sha256 -> <dest>/include
  srcbuild.py data <repo> <state>    generated game data a git checkout lacks, from the official release

`data` takes the Linux archive that matches the checkout's VERSION (the latest release if that version
was never published), checks it against the release feed's SHA-256, and copies in only the files under
ftesurf/ that git does not track: zone files, map lists, thumbnails, particle/ramp-wear/snow bakes.
It never replaces a git-tracked file, the built progs, or a file it did not install; <state>/gamedata.txt
records what it installed, so a later run updates only files nobody has changed since.
"""
import hashlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import urllib.error
import urllib.request

FEEDS = ('https://proto.bar/worldofsurf/releases/{v}/version.json', 'https://proto.bar/worldofsurf/version.json')
UA = {'User-Agent': 'WorldofSurf-build'}


def die(msg, rc=1):
    print(f'srcbuild: {msg}', file=sys.stderr)
    sys.exit(rc)


def fetch(url, timeout=60):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=timeout) as r:
        return r.read()


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


def safe_rel(name, prefix):
    """The path below `prefix`, or None for anything outside it or with '..' / absolute parts."""
    if not name.startswith(prefix):
        return None
    rel = name[len(prefix):]
    parts = rel.split('/')
    if not rel or rel.startswith('/') or any(p in ('', '.', '..') for p in parts):
        return None
    return rel


def write_atomic(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + '.srcbuild.tmp'
    with open(tmp, 'wb') as f:
        f.write(data)
    os.replace(tmp, path)


def vulkan(repo, dest):
    pins = os.path.join(repo, 'tools', 'linux', 'tarballs.sha256')
    with open(pins, encoding='utf-8') as f:
        rows = [ln.split() for ln in f if ln.strip() and not ln.startswith('#')]
    rows = [r for r in rows if len(r) >= 3 and r[1].startswith('vulkan-sdk-')]
    if len(rows) != 1:
        die(f'expected one vulkan-sdk-* line in {pins}')
    want, name, url = rows[0][:3]
    print(f'    downloading {name}')
    try:
        blob = fetch(url, timeout=120)
    except (urllib.error.URLError, OSError) as e:
        die(f'cannot download {url}: {e}', 2)
    got = hashlib.sha256(blob).hexdigest()
    if got != want.lower():
        die(f'{name}: sha256 {got}, expected {want}')
    part, count = dest + '.part', 0
    shutil.rmtree(part, ignore_errors=True)
    with tarfile.open(fileobj=io.BytesIO(blob), mode='r:gz') as tar:
        members = tar.getmembers()
        top = [m.name[:-len('vulkan/vulkan.h')] for m in members if m.name.endswith('/include/vulkan/vulkan.h')]
        if len(top) != 1:
            die(f'{name} has no single include/vulkan/vulkan.h')
        for m in members:
            rel = safe_rel(m.name, top[0])
            if rel and m.isfile():
                write_atomic(os.path.join(part, 'include', rel), tar.extractfile(m).read())
                count += 1
    shutil.rmtree(dest, ignore_errors=True)
    os.rename(part, dest)
    print(f'    {count} headers -> {dest}/include')


def release_archive(version):
    for i, tmpl in enumerate(FEEDS):
        url = tmpl.format(v=version)
        try:
            meta = json.loads(fetch(url))
        except urllib.error.HTTPError as e:
            if e.code == 404 and i == 0:
                continue
            die(f'{url}: HTTP {e.code}', 2)
        except (urllib.error.URLError, OSError, ValueError) as e:
            die(f'cannot read the release feed {url}: {e}', 2)
        arc = (meta.get('linux') or {}).get('archive') or {}
        name, link, want = arc.get('name', ''), arc.get('url', ''), arc.get('sha256', '')
        if not re.fullmatch(r'ftesurf-\d+\.\d+\.\d+-linux-x86_64\.tar\.xz', name) \
                or link != 'https://dl.proto.bar/ftesurf/' + name or not re.fullmatch(r'[0-9A-Fa-f]{64}', want):
            die(f'{url}: unexpected Linux archive entry {arc!r}')
        if i:
            print(f'    no published release {version}: using the latest, {meta.get("version")}')
        return meta.get('version'), name, link, want.lower()
    raise AssertionError


def read_manifest(path):
    archive, files = None, {}
    if os.path.isfile(path):
        with open(path, encoding='utf-8') as f:
            for ln in f:
                ln = ln.rstrip('\n')
                if ln.startswith('# archive '):
                    archive = ln.split()[2]
                elif ln and not ln.startswith('#'):
                    digest, rel = ln.split('  ', 1)
                    files[rel] = digest
    return archive, files


def data(repo, state):
    with open(os.path.join(repo, 'VERSION'), encoding='utf-8') as f:
        version = f.read().strip()
    if not re.fullmatch(r'\d+\.\d+\.\d+', version):
        die(f'VERSION is {version!r}, not a release number')
    rel_version, name, url, want = release_archive(version)
    manifest = os.path.join(state, 'gamedata.txt')
    old_archive, old = read_manifest(manifest)
    if old_archive == want and all(os.path.isfile(os.path.join(repo, p)) for p in old):
        print(f'    game data from {name} is already installed ({len(old)} files)')
        return

    try:
        out = subprocess.run(['git', '-C', repo, 'ls-files', '-z', '--', 'ftesurf'],
                             check=True, capture_output=True).stdout
        tracked = set(out.decode('utf-8', 'surrogateescape').split('\0')) - {''}
    except (OSError, subprocess.CalledProcessError):
        tracked = None  # not a git checkout: add missing files only
    root_real = os.path.realpath(repo)

    dl_dir = os.path.join(state, 'download')
    os.makedirs(dl_dir, exist_ok=True)
    archive = os.path.join(dl_dir, name)
    print(f'    downloading {url}')
    h = hashlib.sha256()
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=120) as r, \
                open(archive + '.part', 'wb') as f:
            for block in iter(lambda: r.read(1 << 20), b''):
                h.update(block)
                f.write(block)
    except (urllib.error.URLError, OSError) as e:
        die(f'cannot download {url}: {e}', 2)
    if h.hexdigest() != want:
        os.remove(archive + '.part')
        die(f'{name}: sha256 {h.hexdigest()}, release feed says {want}')
    os.replace(archive + '.part', archive)

    new, kept = {}, []
    counts = dict(added=0, updated=0, same=0, removed=0)
    with tarfile.open(archive, mode='r:xz') as tar:
        for m in tar:
            rel = safe_rel(m.name, 'FTESurf/')
            if not rel or not m.isfile() or not rel.startswith('ftesurf/'):
                continue
            if rel == 'ftesurf/fs_addons.txt' or re.fullmatch(r'ftesurf/[^/]+\.dat', rel):
                continue  # ftesurf.sh seeds fs_addons.txt; the progs come from this build
            if tracked is not None and rel in tracked:
                continue
            dst = os.path.join(repo, rel)
            if not os.path.realpath(dst).startswith(root_real + os.sep):
                kept.append(rel + ' (outside the checkout through a link)')
                continue
            blob = tar.extractfile(m).read()
            digest = hashlib.sha256(blob).hexdigest()
            cur = sha256(dst) if os.path.isfile(dst) else None
            if cur is None and not os.path.lexists(dst):
                write_atomic(dst, blob)
                counts['added'] += 1
            elif cur == digest:
                counts['same'] += 1
            elif cur is not None and tracked is not None and old.get(rel) == cur:
                write_atomic(dst, blob)
                counts['updated'] += 1
            else:
                kept.append(rel)
                continue
            new[rel] = digest
    for rel, digest in old.items():
        dst = os.path.join(repo, rel)
        if rel not in new and os.path.isfile(dst) and sha256(dst) == digest:
            os.remove(dst)
            counts['removed'] += 1

    lines = [f'# archive {want} {name}', '# files ./build.sh data installed; it replaces only these, and only unchanged']
    lines += [f'{new[rel]}  {rel}' for rel in sorted(new)]
    write_atomic(manifest, ('\n'.join(lines) + '\n').encode('utf-8'))
    os.remove(archive)
    print(f'    {name} (release {rel_version}): {counts["added"]} added, {counts["updated"]} updated, '
          f'{counts["same"]} already current, {counts["removed"]} removed')
    if kept:
        print(f'    kept {len(kept)} file(s) you changed or that this script did not install, e.g.:')
        for rel in kept[:5]:
            print(f'      {rel}')


def main(argv):
    if len(argv) != 4 or argv[1] not in ('vulkan', 'data'):
        die('usage: srcbuild.py vulkan <repo> <dest>  |  srcbuild.py data <repo> <state>', 2)
    cmd, repo, out = argv[1], os.path.abspath(argv[2]), os.path.abspath(argv[3])
    (vulkan if cmd == 'vulkan' else data)(repo, out)


if __name__ == '__main__':
    main(sys.argv)
