#!/usr/bin/env python3
"""Build a reviewable public zone snapshot, site page and 7z. Never push or deploy."""
import argparse
import hashlib
import itertools
import json
from pathlib import Path
import re
import shutil
import subprocess
from urllib.request import Request, urlopen

import shavit_zones as sz
import sitenav

TOOLS = Path(__file__).resolve().parent
CDN = 'https://maps.proto.bar/'
MANIFEST = CDN + 'manifests/public.json'
CATALOGUE = 'https://play.proto.bar/api/board?maps=1'
PREFIX = 'ftesurf/maps/zones/local/'
REPO = 'ProtoAus/world-of-surf-zones'
GITHUB = 'https://github.com/' + REPO
SITE = 'https://proto.bar/worldofsurf/zones.html'
PACK = 'world-of-surf-zones.7z'
STOCK = 'shavitush/bhoptimer@4d8e3ccbca145b1fa1cf798bc491e81e456e3f70'
MODES = {'surf': 'Surf', 'bhop': 'Bhop', 'other': 'Other public zones'}


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def fetch(url, limit):
    request = Request(url, headers={'User-Agent': 'WorldOfSurf-ZoneLibrary/1.0 (+https://github.com/ProtoAus/WorldofSurf)'})
    with urlopen(request, timeout=25) as response:
        raw = response.read(limit + 1)
        if response.status != 200 or len(raw) > limit:
            raise ValueError('unexpected response: ' + url)
        return raw


def inventory(manifest):
    doc = json.loads(manifest)
    if doc['schema'] != 1 or doc['complete'] is not True:
        raise ValueError('incomplete public mirror')
    assets = {}
    for alias, item in doc['assets'].items():
        if not alias.startswith(PREFIX):
            continue
        filename = alias[len(PREFIX):]
        name = filename[:-5].lower()
        digest = item['sha256']
        if (not re.fullmatch(r'[A-Za-z0-9_-]{1,64}\.json', filename) or name in assets
                or not re.fullmatch('[0-9a-f]{64}', digest)
                or item['key'] != f'objects/zones/{digest}.json'
                or item['type'] != 'application/json' or not 0 < item['bytes'] <= sz.MAX_BYTES):
            raise ValueError('invalid or colliding public zone asset')
        assets[name] = (filename, item)
    if not assets:
        raise ValueError('empty zone inventory')
    return assets


def capture(root, cache):
    # Only the complete public manifest selects files. Never glob a local install.
    manifest = fetch(MANIFEST, 16_000_000)
    assets = inventory(manifest)
    catalogue = fetch(CATALOGUE, sz.MAX_CATALOGUE_BYTES)
    sz.load_catalogue(catalogue)
    (root/'manifest.json').write_bytes(manifest)
    (root/'catalogue.txt').write_bytes(catalogue)
    source = root/'source'
    source.mkdir()
    for filename, item in assets.values():
        previous = cache/filename if cache else None
        raw = b''
        if previous and not previous.is_symlink() and previous.is_file() and previous.stat().st_size == item['bytes']:
            raw = previous.read_bytes()
        if sha(raw) != item['sha256']:
            raw = fetch(CDN + item['key'], item['bytes'])
        if len(raw) != item['bytes'] or sha(raw) != item['sha256']:
            raise ValueError('public mirror digest mismatch: ' + filename)
        obj = sz.load_native(raw)
        if not isinstance(obj, dict) or 'tracks' not in obj or obj.get('formatVersion') != 1:
            raise ValueError('unexpected native zone: ' + filename)
        (source/filename).write_bytes(raw)
    if (assets != inventory(fetch(MANIFEST, 16_000_000)) or
            catalogue != fetch(CATALOGUE, sz.MAX_CATALOGUE_BYTES)):
        raise ValueError('public zone inventory or catalogue changed during capture')
    return assets, manifest, catalogue


def stock_reader(zones):
    # Stock shavit-zones-json ignores unknown types and core.inc ends at bonus 8.
    return bool(zones) and all(z['type'] in ('start', 'end', 'stage') and 0 <= z['track'] <= 8 for z in zones)


def build_data(root, assets, manifest, catalogue, tag):
    data = root/'dataset'
    report = sz.export([root/'source'], data, catalogue=root/'catalogue.txt', geometry_candidates=True)
    tiers = {}
    for line in catalogue.decode('ascii').splitlines():
        f = line.split()
        if f and f[0] == 'dl':
            if not re.fullmatch('10|[0-9]', f[4]):
                raise ValueError('invalid display tier')
            tiers[f[1].lower()] = int(f[4])
    selected = {r['map']: r for r in report['maps']}
    rows = []
    for name, (filename, item) in sorted(assets.items()):
        if name in selected:
            row = selected[name]
        else:
            # These are still published native files. No guessed mode or port aliases.
            shutil.copyfile(root/'source'/filename, data/'native'/filename)
            row = dict(map=name, mode='other', native_copy_filename=filename,
                       native_sha256=item['sha256'], status='native-only-outside-catalogue')
        row.update(source_url=CDN + item['key'], tier=tiers.get(name, 0), bhoptimer_json=False)
        if sha((data/'native'/filename).read_bytes()) != item['sha256']:
            raise ValueError('native copy mismatch: ' + filename)
        if 'candidate_sha256' in row:
            raw = (data/'z'/(name+'.json')).read_bytes()
            if sha(raw) != row['candidate_sha256']:
                raise ValueError('candidate mismatch: ' + filename)
            row['bhoptimer_json'] = stock_reader(json.loads(raw))
        rows.append(row)
    report['counts']['native-only-outside-catalogue'] = len(rows) - len(selected)
    report.update(maps=rows, release=tag, stock_reader=STOCK, manifest_url=MANIFEST,
                  manifest_sha256=sha(manifest), catalogue_url=CATALOGUE,
                  manifest_generated_utc=json.loads(manifest)['generated_utc'],
                  redistribution='See LICENSE-DATA.md. Original data terms retained.',
                  input_selection='public zone manifest',
                  ignored_input_policy='Unlisted public native files retained; ignored for conversion only.',
                  scope='Public manifest; catalogue selects conversions, not native backups.')
    (data/'report.json').write_text(json.dumps(report, indent=2, allow_nan=False)+'\n', encoding='utf-8')
    shutil.copyfile(TOOLS/'zone_library_license.md', data/'LICENSE-DATA.md')
    return rows


def render(root, tag, rows):
    archive = f'{GITHUB}/releases/download/{tag}/{PACK}'
    base = f'https://raw.githubusercontent.com/{REPO}/refs/tags/{tag}/'
    candidates = sum('candidate_sha256' in r for r in rows)
    stock = sum(r['bhoptimer_json'] for r in rows)
    readme = [f'''# Surf & bhop map zones for World of Surf and Shavit timers

[Search by map, tier or timer]({SITE}) · **[Download all zones (.7z)]({archive})** · [Latest pack]({GITHUB}/releases/latest/download/{PACK})

**{len(rows):,} native files** · {candidates:,} Shavit-Surf-Timer JSON candidates · {stock:,} also fit the bhoptimer JSON reader. Snapshot `{tag}`.

**Review before use.** No CS:S timing certification. Box = rectangular geometry; **Reshaped** = enclosing box or increased height, which changes touches. Even a box can time differently with a player hull. Check starts, ends, checkpoints, stages, bonus routes, speed limits and restart positions on the exact map build. Do not carry records across changed boundaries without review.

## Which timer?

- **[World of Surf](https://github.com/ProtoAus/WorldofSurf)** — each map name links to its original Momentum-format JSON in `native/`. Match the exact filename and map revision. Other public zones have no current surf/bhop catalogue entry.
- **[Shavit-Surf-Timer](https://github.com/bhopppp/Shavit-Surf-Timer)** — [JSON reader at 71e4beb](https://github.com/bhopppp/Shavit-Surf-Timer/blob/{sz.TARGET_REF.split('@')[1]}/addons/sourcemod/scripting/shavit-zones-json.sp). Box and Reshaped link to `z/`. A dash means no complete conversion for this timer.
- **[bhoptimer](https://github.com/shavitush/bhoptimer)** — only use rows marked **Yes** with the [reader at 4d8e3cc](https://github.com/shavitush/bhoptimer/blob/{STOCK.split('@')[1]}/addons/sourcemod/scripting/shavit-zones-json.sp). Same `z/` file; no checkpoint zones or tracks above bonus 8. These are format checks, not gameplay tests.

For a local CS:S test, back up your zones, enable the timer's JSON plugin, set `shavit_zones_usesql 0` and `shavit_zones_json_folder 1`, then put **one reviewed file** under `addons/sourcemod/data/zones-cstrike/z/<map>.json`. Do not install the whole pack blindly. See [conversion details and per-map warnings]({base}report.json), [source terms](LICENSE-DATA.md) and the [exporter](https://github.com/ProtoAus/WorldofSurf/blob/main/tools/shavit_zones.md).

Independent collection, not an official timer release. Related projects: [wrldspawn/surf-zones](https://github.com/wrldspawn/surf-zones) is another zone collection; [Healthy Zones](https://github.com/ManifestManah/Shavit-Timer-Healthy-Zones) restores health at the start, not a zone file format. Please [report corrections]({GITHUB}/issues) with map version, timer and affected route.

## Maps by tier and timer

World of Surf catalogue display tier, by exact map name. Unrated means no published tier. Click a map for the native file, or Box / Reshaped for its Shavit JSON.
''']
    sections = []
    for mode, title in MODES.items():
        group = [r for r in rows if r['mode'] == mode]
        if not group:
            continue
        readme.append(f'\n### {title} ({len(group)})\n')
        for tier, entries in itertools.groupby(sorted(group, key=lambda r: r['tier'] or 99), key=lambda r: r['tier']):
            items = list(entries)
            label = f'Tier {tier}' if tier else 'Unrated'
            readme.append(f'\n#### {title} · {label} ({len(items)})\n\nMap · Native JSON | Shavit-Surf-Timer | bhoptimer\n---|---|---')
            sections.append(f'<div class="group" data-mode="{mode}" data-tier="{tier}"><h2>{title} · {label} <small>{len(items)}</small></h2><ul>')
            for r in items:
                name = r['map']
                native = 'native/' + r['native_copy_filename']
                z = f'z/{name}.json'
                profile = r.get('geometry_profile')
                kind = 'Box' if profile == 'strict' else 'Reshaped'
                surf = f'[{kind}]({z})' if profile else '—'
                stock_label = 'Yes' if r['bhoptimer_json'] else '—'
                readme.append(f'[`{name}`]({native}) | {surf} | {stock_label}')
                status = 'both' if r['bhoptimer_json'] else 'shavit' if profile else 'native'
                link = f'<a href="{base}{z}">Shavit · {kind}</a>' if profile else '<span>Native only</span>'
                if r['bhoptimer_json']:
                    link += '<small>+ bhoptimer</small>'
                sections.append(f'<li class="{status}"><b>{name}</b><a href="{base}{native}">Native</a>{link}</li>')
            sections.append('</ul></div>')
    (root/'dataset/README.md').write_text('\n'.join(readme)+'\n', encoding='utf-8')
    page = (TOOLS/'zone_library.html').read_text(encoding='utf-8')
    values = dict(site=SITE, repo=GITHUB, archive=archive, tag=tag, count=f'{len(rows):,}',
                  candidates=f'{candidates:,}', stock=f'{stock:,}', sections='\n'.join(sections))
    page = re.sub(r'\{\{(\w+)\}\}', lambda m: values[m[1]], page)
    (root/'zones.html').write_text(sitenav.regenerate(page), encoding='utf-8')


def pack(root):
    data = root/'dataset'
    archive = root/PACK
    files = sorted(p.name for p in data.iterdir())
    subprocess.run(['7z', 'a', '-t7z', '-mmt=1', '-mtm=off', '-mx=5', str(archive), *files], cwd=data, check=True)
    unpack = root/'unpacked'
    subprocess.run(['7z', 'x', '-o'+str(unpack), str(archive)], check=True)

    def hashes(folder):
        return {p.relative_to(folder): sha(p.read_bytes()) for p in folder.rglob('*') if p.is_file()}
    if hashes(data) != hashes(unpack):
        raise ValueError('7z contents differ from dataset')
    (root/(PACK+'.sha256')).write_text(sha(archive.read_bytes())+'  '+PACK+'\n', encoding='ascii')


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('output', type=Path, help='fresh directory')
    ap.add_argument('--cache', type=Path, help='previous public native/ for digest-matched reuse')
    ap.add_argument('--tag', required=True, help='new immutable GitHub release tag: YYYY-MM-DD or YYYY-MM-DD.N')
    args = ap.parse_args()
    if not re.fullmatch(r'[0-9]{4}-[0-9]{2}-[0-9]{2}(?:\.[0-9]+)?', args.tag):
        ap.error('invalid tag')
    root = args.output.absolute()
    root.mkdir()
    rows = build_data(root, *capture(root, args.cache), args.tag)
    render(root, args.tag, rows)
    pack(root)
    print(f'{len(rows)} public native zones. Review dataset, website and archive before publishing.')


if __name__ == '__main__':
    main()
