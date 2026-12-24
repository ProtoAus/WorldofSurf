#!/usr/bin/env python3
"""Seed ignored release inputs in this clean worktree from a pinned predecessor.

No downloads, builds or publication. See src/release/README.md.
"""
import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import sys
import tarfile
from tempfile import TemporaryDirectory

import shipguard
import updatefeed

ROOT = Path(__file__).resolve().parents[1]


def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def git(root, *args, data=None, missing_ok=False):
    result = subprocess.run(['git', '-C', str(root), *args], input=data, capture_output=True)
    if result.returncode != 0 and not (missing_ok and result.returncode == 1):
        raise ValueError(f'git {args[0]} failed: {result.stderr.decode(errors="replace").strip()}')
    return result.stdout


def stage_path(root, member):
    dest = root.joinpath(*member.parts)
    for node in (dest, *dest.parents):
        if node == root:
            break
        if node.is_symlink() or getattr(node, 'is_junction', lambda: False)():
            raise ValueError(f'link or junction in staging path: {member}')
        if node != dest and node.exists() and not node.is_dir():
            raise ValueError(f'not a directory in staging path: {member}')
    return dest


def allowed(path, exact, globs):
    # Do not restore removed source-controlled rules/shaders or p-code/native builds.
    if (path.parts[:2] in (('ftesurf', 'cfg'), ('ftesurf', 'glsl'))
            or path.suffix.lower() in {'.dat', '.exe', '.dll', '.so'}):
        return False
    return path.as_posix() in exact or any(
        path.parent.as_posix() == g['path'] and shipguard.win_filter(path.name, g.get('filter'))
        and not any(shipguard.win_filter(path.name, x) for x in g['deny']) for g in globs)


def seed(root, receipt, trusted_sha, archive):
    root = root.resolve(strict=True)
    if (not (root / '.git').exists() or git(root, 'status', '--porcelain', '--untracked-files=all')):
        raise ValueError('run this helper from an owned, clean release Git worktree')
    if not re.fullmatch(r'[0-9a-fA-F]{64}', trusted_sha):
        raise ValueError('expected independently trusted receipt SHA-256 (64 hex characters)')
    payload = receipt.read_bytes()
    if hashlib.sha256(payload).hexdigest() != trusted_sha.lower():
        raise ValueError('predecessor receipt SHA-256 mismatch')
    if not re.fullmatch(r'ftesurf-[0-9]+\.[0-9]+\.[0-9]+-linux-x86_64\.tar\.xz', archive.name):
        raise ValueError('expected the versioned Linux distribution archive')
    entries = [row for row in json.loads(payload)['files'] if row['path'] == archive.name]
    if len(entries) != 1:
        raise ValueError('predecessor receipt does not bind exactly one such archive')
    row = entries[0]
    release = (root / 'src/release/release.ps1').read_text(encoding='utf-8-sig')
    exact = set(shipguard.ps_strings(shipguard.ps_array(release, 'ShipGameFiles')))
    globs = shipguard.ps_globs(shipguard.ps_array(release, 'ShipGlobs'))
    tracked = {p.decode().casefold() for p in git(root, 'ls-files', '-z').split(b'\0') if p}
    seen = set()
    pending = {}
    # Verify the exact archive before parsing and validate/stage every input in
    # scratch before creating any checkout files. Never tar.extract() paths.
    with archive.open('rb') as stream, TemporaryDirectory(prefix='wos-release-seed-') as tmp:
        if (archive.stat().st_size, hashlib.file_digest(stream, 'sha256').hexdigest()) != (row['bytes'], row['sha256']):
            raise ValueError('predecessor archive size or SHA-256 mismatch')
        stream.seek(0)
        with tarfile.open(fileobj=stream, mode='r|xz') as tar:
            for entry in tar:
                if entry.isdir() or not entry.name.startswith('FTESurf/ftesurf/'):
                    continue
                part = PurePosixPath(entry.name.removeprefix('FTESurf/'))
                name = part.as_posix()
                if ('FTESurf/' + name != entry.name or '..' in part.parts or '\\' in name):
                    raise ValueError(f'non-canonical archive path: {entry.name}')
                # P2677: only remap former top-level voice PNGs explicitly named by
                # today's package. Validate collisions on the final name, not the alias.
                if (part.parent == PurePosixPath('ftesurf/gfx/thumbnails') and part.suffix == '.png'):
                    part = PurePosixPath('ftesurf/gfx/icons') / part.name
                    name = part.as_posix()
                    if name not in exact:
                        continue
                if not allowed(part, exact, globs) or name.casefold() in tracked:
                    continue
                if not entry.isfile() or not updatefeed.managed(name) or name.casefold() in seen:
                    raise ValueError(f'non-regular, unmanaged or duplicate asset: {name}')
                seen.add(name.casefold())
                dest = stage_path(root, part)
                spool = Path(tmp) / str(len(seen))
                with tar.extractfile(entry) as source, spool.open('xb') as target:
                    shutil.copyfileobj(source, target)
                sha = digest(spool)
                if dest.exists():
                    if not dest.is_file() or digest(dest) != sha:
                        raise ValueError(f'existing asset differs; no files written: {name}')
                    spool.unlink()
                    continue
                pending[part] = spool, sha
        if pending:
            check = b''.join(part.as_posix().encode() + b'\0' for part in pending)
            ignored = set(git(root, 'check-ignore', '-z', '--stdin', data=check, missing_ok=True).split(b'\0'))
            for part in pending:
                if part.as_posix().encode() not in ignored:
                    raise ValueError(f'asset is not ignored: {part}')
        for part, (spool, sha) in pending.items():
            dest = stage_path(root, part)
            dest.parent.mkdir(parents=True, exist_ok=True)
            with dest.open('xb') as target, spool.open('rb') as source:
                shutil.copyfileobj(source, target)
            print(f'{sha}  {part.as_posix()}')
    print(f'# Staged {len(pending)} ignored assets; verified {len(seen)} from {archive.name} ({row["sha256"]})')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--receipt', type=Path, required=True, help='local predecessor prepared receipt')
    parser.add_argument('--receipt-sha256', required=True, help='trusted hash stored independently of that receipt')
    parser.add_argument('--archive', type=Path, required=True, help='exact Linux archive named in that receipt')
    args = parser.parse_args()
    try:
        seed(ROOT, args.receipt, args.receipt_sha256, args.archive)
    except (ValueError, OSError, tarfile.TarError, KeyError, TypeError) as exc:
        parser.exit(1, f'release asset seed failed: {exc}\n')


if __name__ == '__main__':
    main()
