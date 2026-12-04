#!/usr/bin/env python3
"""Check generated OpenGL route warm-list data before attempting a runtime test.

The route list format is a GLSL warm-list header followed by one nonzero
hexadecimal permutation mask and one program name per line. This checks
canonical data and file limits, not whether a program exists on a given map
or driver. Pass --reference to require the exact header from a known-good list.
"""
import argparse
from pathlib import Path
import re

MAX_BYTES = 32768
MAX_ENTRIES = 256
HEADER = re.compile(rb'glslwarm 1 (?:[0-9a-f]+ )*[0-9a-f]+')
ENTRY = re.compile(rb'([1-9a-f][0-9a-f]{0,7}) ([!-~]{1,511})')


def check_seed(data: bytes, reference_header: bytes | None = None) -> int:
    if not data.endswith(b'\n') or len(data) > MAX_BYTES:
        raise ValueError('missing final newline or seed exceeds byte limit')
    header, *rows = data[:-1].split(b'\n')
    if not HEADER.fullmatch(header) or (reference_header is not None and header != reference_header):
        raise ValueError('wrong GLSL warm-list ABI header')
    if not 1 <= len(rows) <= MAX_ENTRIES:
        raise ValueError(f'expected 1 to {MAX_ENTRIES} entries')
    seen = set()
    for n, row in enumerate(rows, 2):
        match = ENTRY.fullmatch(row)
        if not match:
            raise ValueError(f'line {n}: expected a nonzero hex mask and an ASCII program name')
        key = match.groups()
        if key in seen:
            raise ValueError(f'line {n}: duplicate program/permutation')
        seen.add(key)
    return len(rows)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('seed', type=Path)
    ap.add_argument('--reference', type=Path, help='known-good list whose ABI header must match')
    args = ap.parse_args()
    try:
        reference = None
        if args.reference is not None:
            with args.reference.open('rb') as f:
                reference = f.readline(MAX_BYTES + 1).rstrip(b'\n')
        with args.seed.open('rb') as f:
            count = check_seed(f.read(MAX_BYTES + 1), reference)
    except (OSError, ValueError) as exc:
        ap.exit(1, f'{args.seed}: {exc}\n')
    print(f'{args.seed}: {count} canonical entries')


if __name__ == '__main__':
    main()
