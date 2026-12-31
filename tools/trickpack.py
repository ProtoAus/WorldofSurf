#!/usr/bin/env python3
"""Build WOS practice packs from operator-supplied trick.surf JSON and CS:S BSPs.

Use maps/<id>/triggers and games/1/maps/<id>/tricks exports, named
<id>-triggers.json and <id>-tricks.json. This tool makes no network requests.
Do not commit exports, packs or maps. Pin a reviewed pack in sv_tricks.qc only
after validating the exact server BSP, its trigger geometry and socket play.
"""
import argparse
import collections
import hashlib
import json
import lzma
from pathlib import Path
import re
import struct
import unicodedata


MAPS = {
    9: ('surf_trick_xmasjungle_b16_v4', 'fca25424', 'f308fa2ab518e588af4575b1ec49c70e2fd0043410fd9a3a9f532150e4761afd'),
    12: ('surf_trick_appreciation_b09', 'fc910e4b', '42a4ecd92d8dd4e72e440eea5d59b2de227563f07774de2b83b24a770cbb1724'),
    14: ('surf_trick_compact_b04', 'a1fbf3b7', '2c2e26650122255f2feea430e7aa787ba8ee8c3680b0e952960a2782e8c900f2'),
}


def require(test, message):
    if not test:
        raise ValueError(message)


def token(text, fallback):
    text = unicodedata.normalize('NFKD', text or '').encode('ascii', 'ignore').decode()
    return re.sub('[^A-Za-z0-9-]+', '_', text).strip('-_')[:72] or fallback


def geometry(path, digest):
    buf = path.read_bytes()
    require(hashlib.sha256(buf).hexdigest() == digest and buf[:4] == b'VBSP', path.name)

    def lump(index):
        pos, size, _, unpacked = struct.unpack_from('<IIII', buf, 8 + index * 16)
        data = buf[pos:pos + size]
        require(len(data) == size, 'truncated lump')
        if data[:4] == b'LZMA':
            n, length, props = struct.unpack_from('<II5s', data, 4)
            require(n == unpacked and n <= 64 << 20, 'lump size')
            data = lzma.decompress(props + struct.pack('<Q', n) + data[17:17 + length], format=lzma.FORMAT_ALONE)
            require(len(data) == n, 'LZMA size')
        return data

    models = lump(14)
    result = collections.defaultdict(list)
    for block in re.findall(r'\{([^{}]*)\}', lump(0).decode('latin1')):
        ent = dict(re.findall(r'"([^"\n]+)"\s*"([^"\n]*)"', block))
        if ent.get('classname') != 'trigger_multiple' or 'targetname' not in ent:
            continue
        model = ent.get('model', '')
        if not re.fullmatch(r'\*[1-9][0-9]*', model) or ent.get('StartDisabled', ent.get('startdisabled', '0')) != '0':
            continue
        mid = int(model[1:])
        require(0 < mid < len(models) // 48, 'brush id')
        box = struct.unpack_from('<6f', models, mid * 48)
        require(all(-65536 < box[k] < box[k + 3] < 65536 for k in range(3)), 'invalid brush bounds')
        result[ent['targetname']].append(mid)
    return result


def route(seq, gate):
    required, overrides = {}, {}
    for item in seq:
        order, passthrough = item['order'], item['passthrough']
        require(type(order) is int and 0 <= order < 64 and passthrough in (0, 1, 2), 'bad order/flag')
        brush = gate[item['trigger_id']]
        if passthrough:
            require(overrides.setdefault((order, brush), passthrough) == passthrough, 'conflicting exception')
        else:
            require(order not in required, 'ambiguous contact')
            required[order] = brush
    n = len(required)
    require(2 <= n <= 64 and sorted(required) == list(range(n)), 'non-contiguous sequence')
    require(all(i <= n for i, _ in overrides), 'misplaced passthrough')
    # Keep scope and polarity. An exception at n is inert once complete;
    # it must never become an extra contact or change an adjacent step.
    path = ''.join(f'{required[i]:03d}' for i in range(n))
    extra = ''.join(f'_{i:02d}{k:03d}{flag}' for (i, k), flag in sorted(overrides.items())) or '-'
    return path, extra


def pack(mid, brushes, triggers, tricks):
    name, crc, _ = MAPS[mid]
    table, used, names = {}, set(), set()
    labels, rows, skipped = [], [], []
    for item in sorted(triggers, key=lambda t: t['id']):
        label, key = item['name'], item['id']
        require(item['map_id'] == mid and key not in names and item['passthrough'] in (0, 1), 'bad trigger')
        names.add(key)
        if label not in brushes:
            continue
        require(len(brushes[label]) == 1, f'ambiguous trigger {label}')
        model, = brushes[label]
        require(model not in used and 0 < model < 16384, 'duplicate brush')
        used.add(model)
        table[key] = len(table) + 1
        labels.append(f'{model} {item["passthrough"]} {token(label, "Gate")}')
    require(1 <= len(labels) <= 900, 'bad brush count')
    ids, slugs = set(), set()
    for obj in sorted(tricks, key=lambda t: (t['tier'], t['subtier'], t['slug'], t['id'])):
        if not obj['active'] or not obj['ranked']:
            continue
        key = obj['id']
        require(obj['map_id'] == mid and type(key) is int and 0 < key < 900000 and key not in ids, 'trick id')
        ids.add(key)
        if any(s['trigger_id'] not in table for s in obj['sequence']):
            skipped.append((key, obj['slug'], 'inactive or missing brush'))
            continue
        path, extra = route(obj['sequence'], table)
        slug = token(obj['slug'], f'route-{key}').lower()
        if slug in slugs:
            slug = f'route-{key}'
        require(slug not in slugs, 'duplicate alias')
        slugs.add(slug)
        title = token(obj['name'], slug)
        cap = obj['max_prestrafe']
        if cap is None:
            cap = -1
        require(-1 <= cap <= 5000 and obj['tier'] in range(1, 10) and obj['subtier'] in (1, 2, 3), 'invalid rule')
        author = token(obj['author'], 'Unknown')
        row = f'{key} {obj["tier"]} {obj["subtier"]} {cap:g} {slug} {title} {author} {path} {extra}'
        require(len(row) < 990 and len(row.split()) == 9 and re.fullmatch(r'[A-Za-z0-9. _-]+', row), 'unsafe record')
        rows.append(row)
    require(1 <= len(rows) <= 8192, 'bad route count')
    lines = [f'WOSTRICKS1 {name} {crc} {len(labels)} {len(rows)}', *labels, *rows, 'END']
    return ('\n'.join(lines) + '\n').encode('ascii'), skipped


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('exports', type=Path)
    ap.add_argument('maps', type=Path)
    ap.add_argument('output', type=Path)
    args = ap.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    for mid, (name, _, digest) in MAPS.items():
        brushes = geometry(args.maps / f'{name}.bsp', digest)
        records = [json.loads((args.exports / f'{mid}-{kind}.json').read_bytes()) for kind in ('triggers', 'tricks')]
        payload, skipped = pack(mid, brushes, *records)
        with (args.output / f'{name}.txt').open('xb') as f:
            f.write(payload)
        print(payload.splitlines()[0].decode(), hashlib.sha256(payload).hexdigest(), 'omitted', skipped)


if __name__ == '__main__':
    main()
