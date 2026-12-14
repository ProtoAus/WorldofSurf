#!/usr/bin/env python3
"""Report logical bytes by name under one data/runs directory (POSIX, read-only).

Owner bytes include copies, their sidecars and legacy parts, not originals or
hashed scratch files in data/parts. Orphan candidates lack the original in the
same directory, or are seals/pending markers without a copy. This is a live
inventory, not a snapshot or a determination that anything can be deleted.
"""

import argparse
from collections import Counter
import os
from pathlib import Path
import re
import stat
import sys


SIDECARS = {'.owner': 'seal', '.os': 'seal', '.owner.pending': 'pending',
            '.op': 'pending', '.todo': 'todo', '.ot': 'todo'}
PART = re.compile(r'(?:(?:\.todo)?\.p[0-9]+|\.owner-p[0-9]+(?:-[0-9]+)?|\.owner(?:\.pending)?)\.part')
KINDS = ('original', 'copy', 'seal', 'pending', 'todo', 'part')


def open_directory(name, parent=None):
    return os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)


def inventory(directory, counts, sizes):
    files = {}
    with os.scandir(directory) as entries:
        for entry in entries:
            info = entry.stat(follow_symlinks=False)
            if stat.S_ISDIR(info.st_mode):
                child = open_directory(entry.name, directory)
                try:
                    inventory(child, counts, sizes)
                finally:
                    os.close(child)
            elif stat.S_ISREG(info.st_mode):
                files[entry.name] = info.st_size

    for name, size in files.items():
        if name.endswith('.rec'):
            kind = 'original'
        else:
            stem, marker, suffix = name.rpartition('.rec.o')
            if not marker:
                continue
            kind = SIDECARS.get(suffix) if suffix else 'copy'
            if not kind:
                if not PART.fullmatch(suffix):
                    continue
                kind = 'part'
            if stem + '.rec' not in files or (
                    kind in ('seal', 'pending') and stem + marker not in files):
                counts['orphan'] += 1
                sizes['orphan'] += size
        counts[kind] += 1
        sizes[kind] += size


def scan(root):
    if os.name != 'posix':
        raise OSError('POSIX directory handles required')
    counts, sizes = Counter(), Counter()
    components = iter(root.parts)
    directory = open_directory(next(components, '.'))
    try:
        for component in components:
            child = open_directory(component, directory)
            os.close(directory)
            directory = child
        inventory(directory, counts, sizes)
    finally:
        os.close(directory)
    return counts, sizes


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('runs', type=Path, help='data/runs directory (no symlink components)')
    parser.add_argument('--budget-bytes', type=int, help='positive owner byte limit; exit 1 if exceeded')
    args = parser.parse_args(argv)
    budget = args.budget_bytes
    if budget is not None and budget <= 0:
        parser.error('--budget-bytes must be positive')
    try:
        counts, sizes = scan(args.runs)
    except (OSError, RecursionError) as error:
        print(f'Incomplete scan ({type(error).__name__}); no totals available.', file=sys.stderr)
        return 2
    for kind in KINDS:
        print(f'{kind}: {counts[kind]} files, {sizes[kind]} bytes')
    print(f"orphan candidates (subset): {counts['orphan']} files, {sizes['orphan']} bytes")
    owner = sum(sizes[kind] for kind in KINDS if kind != 'original')
    print(f'owner: {owner} bytes (excludes hashed scratch in data/parts)')
    if budget is not None:
        print(f'budget: {budget} bytes, {"OVER" if owner > budget else "within"}')
        return int(owner > budget)
    return 0


if __name__ == '__main__':
    sys.exit(main())
