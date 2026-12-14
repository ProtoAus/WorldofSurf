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
WRLD = '51025635e19b833c00bb69c88559cea087434e0d'
WRLD_NAMES_SHA256 = '5a68f24f782d1f5e5f1c0e6d2af2ad5c163086776b2e712d56bdc7a6b75520d5'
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


def upstream_names(raw):
    """Only compare filenames. Never bundle upstream data or map-specific fixes."""
    tree = json.loads(raw)
    if tree['sha'] != WRLD or tree['truncated'] is not False:
        raise ValueError('wrong or incomplete wrldspawn tree')
    names = sorted(Path(r['path']).stem.lower() for r in tree['tree']
                   if r['type'] == 'blob' and r['path'].startswith('z/') and r['path'].endswith('.json'))
    if sha(('\n'.join(names)+'\n').encode('ascii')) != WRLD_NAMES_SHA256:
        raise ValueError('unexpected wrldspawn zone inventory')
    return set(names)


def stock_file(data, name, native):
    changes = []
    try:
        zones, warnings = sz.candidates(sz.load_native(native), stock=True,
                                        geometry_candidates=True, transformations=changes)
    except sz.Unsupported as exc:
        return dict(status='blocked-no-partial-map', reason=str(exc))
    raw = (json.dumps(zones, indent=2, allow_nan=False)+'\n').encode('utf-8')
    (data/'bhoptimer/z'/(name+'.json')).write_bytes(raw)
    return dict(status='review-candidate', sha256=sha(raw), warnings=warnings,
                geometry_profile='geometry-proposal' if changes else 'strict',
                split_count=len({(z['track'], z['data']) for z in zones if z['type'] == 'stage'}))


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
    (data/'bhoptimer/z').mkdir(parents=True)
    tree = fetch(f'https://api.github.com/repos/wrldspawn/surf-zones/git/trees/{WRLD}?recursive=1', 1_000_000)
    existing = upstream_names(tree)
    (root/'wrldspawn.json').write_bytes(tree)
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
        native = (data/'native'/filename).read_bytes()
        if sha(native) != item['sha256']:
            raise ValueError('native copy mismatch: ' + filename)
        if 'candidate_sha256' in row and sha((data/'z'/(name+'.json')).read_bytes()) != row['candidate_sha256']:
            raise ValueError('candidate mismatch: ' + filename)
        stock = stock_file(data, name, native) if name in selected else dict(status='outside-catalogue')
        row.update(source_url=CDN + item['key'], tier=tiers.get(name, 0), bhoptimer=stock,
                   wrldspawn_addon=(row['mode'] == 'surf' and 'candidate_sha256' in row and name not in existing))
        rows.append(row)
    report['counts']['native-only-outside-catalogue'] = len(rows) - len(selected)
    report.update(maps=rows, release=tag, stock_reader=STOCK, manifest_url=MANIFEST,
                  wrldspawn_ref=WRLD, wrldspawn_additions=sum(r['wrldspawn_addon'] for r in rows),
                  stock_candidates=sum('sha256' in r['bhoptimer'] for r in rows),
                  schema_note='Top-level map conversion fields refer to Surf only. Use bhoptimer.status for stock.',
                  manifest_sha256=sha(manifest), catalogue_url=CATALOGUE,
                  manifest_generated_utc=json.loads(manifest)['generated_utc'],
                  redistribution='See LICENSE-DATA.md. Original data terms retained.',
                  input_selection='public zone manifest',
                  ignored_input_policy='Unlisted public native files retained; ignored for conversion only.',
                  scope='Public manifest; catalogue selects conversions, not native backups.')
    (data/'report.json').write_text(json.dumps(report, indent=2, allow_nan=False)+'\n', encoding='utf-8')
    notice = ('REVIEW REQUIRED: read TIMERS.md before use. Only z/ targets Shavit Surf.\n'
              'bhoptimer/z/ is a separate stock export with numbered splits instead of\n'
              'checkpoints and stage clocks. It preserves positive native heights.\n'
              'Use report.json → maps → bhoptimer for stock exclusions and warnings.\n\n')
    (data/'REVIEW-REQUIRED.txt').write_text(notice + sz.NOTICE, encoding='utf-8')
    shutil.copyfile(TOOLS/'zone_library_license.md', data/'LICENSE-DATA.md')
    guide = (TOOLS/'zone_timers.md').read_text(encoding='utf-8').replace('{{tag}}', tag)
    (data/'TIMERS.md').write_text(guide, encoding='utf-8')
    return rows


def render(root, tag, rows):
    archive = f'{GITHUB}/releases/download/{tag}/{PACK}'
    base = f'https://raw.githubusercontent.com/{REPO}/refs/tags/{tag}/'
    candidates = sum('candidate_sha256' in r for r in rows)
    stock = sum('sha256' in r['bhoptimer'] for r in rows)
    addon = sum(r['wrldspawn_addon'] for r in rows)
    assets = archive.rsplit('/', 1)[0]
    readme = [f'''# Surf & bhop map zones for World of Surf and Shavit timers

[Search by map, tier or timer]({SITE}) · **[Download all zones (.7z)]({archive})** · [Latest pack]({GITHUB}/releases/latest/download/{PACK})

**{len(rows):,} native files** · [{candidates:,} Shavit-Surf-Timer]({assets}/shavit-surf-timer.7z) · [{stock:,} stock bhoptimer]({assets}/bhoptimer.7z) · [{addon:,} wrldspawn additions]({assets}/wrldspawn-additions.7z). Snapshot `{tag}`.

**[Timer audit, local installation, pinned HTTP URLs and Healthy Zones setup](TIMERS.md)** · [Archive checksums]({assets}/SHA256SUMS)

**Review before use.** No CS:S timing certification. Box = rectangular geometry; **Reshaped** = enclosing box or increased height, which changes touches. Even a box can time differently with a player hull. Check starts, ends, checkpoints, stages, bonus routes, speed limits and restart positions on the exact map build. Do not carry records across changed boundaries without review.

## Which timer?

- **[World of Surf](https://github.com/ProtoAus/WorldofSurf)** — each map name links to its original Momentum-format JSON in `native/`. Match the exact filename and map revision. Other public zones have no current surf/bhop catalogue entry.
- **[Shavit-Surf-Timer](https://github.com/bhopppp/Shavit-Surf-Timer)** — `z/` for the CS:S fork. Separate stages or linear checkpoints. No mixed routes or bonus checkpoints.
- **[bhoptimer](https://github.com/shavitush/bhoptimer)** — `bhoptimer/z/` only. Stage boundaries and checkpoints become numbered time splits, **not** enforced gates or independent stage runs. Review stage teleports. Never mix the two folders.
- **[wrldspawn/surf-zones](https://github.com/wrldspawn/surf-zones)** — the additions pack contains only Surf files marked **+**, absent from their pinned list. Keep your existing files and fixes.
- **[Healthy Zones](https://github.com/ManifestManah/Shavit-Timer-Healthy-Zones)** — optional start-zone health plugin. Use your underlying timer’s column. No extra JSON.

For a local CS:S test, back up your zones, enable the timer's JSON plugin, set `shavit_zones_usesql 0` and `shavit_zones_json_folder 1`, then put **one reviewed file** under `addons/sourcemod/data/zones-cstrike/z/<map>.json`. Do not install the whole pack blindly. See [conversion details and per-map warnings]({base}report.json), [source terms](LICENSE-DATA.md) and the [exporter](https://github.com/ProtoAus/WorldofSurf/blob/main/tools/shavit_zones.md).

Independent collection, not an official timer release. Please [report corrections]({GITHUB}/issues) with map version, timer and affected route.

## Maps by tier and timer

World of Surf catalogue display tier by exact map name. Unrated means no published tier. A dash means the entire route could not be exported. Map names link to native files. For direct Shavit JSON links choose the **download table** beside each mode or [search all maps]({SITE}).
''']
    sections = []
    for mode, title in MODES.items():
        group = [r for r in rows if r['mode'] == mode]
        if not group:
            continue
        # GitHub defers or truncates a single rendered table set with 5,000+ links.
        index = f'{mode.upper()}.md'
        readme.append(f'\n### {title} ({len(group)})\n\n[Download table: {title} JSON by timer]({index})\n')
        downloads = [f'# {title} — individual zone downloads\n',
                     '[All maps](README.md) · [Timer setup and warnings](TIMERS.md)\n',
                     'Review only. Reshaped changes bounds. Stock uses splits, not mandatory checkpoints. '
                     '+ marks wrldspawn additions. A dash means unavailable.\n']
        for tier, entries in itertools.groupby(sorted(group, key=lambda r: r['tier'] or 99), key=lambda r: r['tier']):
            items = list(entries)
            label = f'Tier {tier}' if tier else 'Unrated'
            header = f'\n#### {title} · {label} ({len(items)})\n\nMap · Native JSON | Shavit-Surf-Timer | bhoptimer\n---|---|---'
            readme.append(header)
            downloads.append(header)
            sections.append(f'<div class="group" data-mode="{mode}" data-tier="{tier}"><h2>{title} · {label} <small>{len(items)}</small></h2><ul>')
            for r in items:
                name = r['map']
                native = 'native/' + r['native_copy_filename']
                z = f'z/{name}.json'
                columns, labels, links, timers = [], [], [], []
                for info, key, label, path in [(r, 'shavit', 'Shavit Surf', z), (r['bhoptimer'], 'stock', 'bhoptimer', 'bhoptimer/'+z)]:
                    profile = info.get('geometry_profile')
                    if not profile:
                        columns.append('—')
                        labels.append('—')
                        links.append(f'<span>{label} —</span>')
                        continue
                    timers.append(key)
                    kind = 'Box' if profile == 'strict' else 'Reshaped'
                    if key == 'shavit' and r['wrldspawn_addon']:
                        timers.append('addon')
                        kind += ' +'
                    columns.append(f'[{kind}]({path})')
                    labels.append(kind)
                    links.append(f'<a href="{base}{path}">{label} · {kind}</a>')
                first = f'[`{name}`]({native}) | '
                readme.append(first + ' | '.join(labels))
                downloads.append(first + ' | '.join(columns))
                status = ' '.join(timers) or 'native'
                sections.append(f'<li class="{status}"><b>{name}</b><a href="{base}{native}">Native</a>{"".join(links)}</li>')
            sections.append('</ul></div>')
        (root/'dataset'/index).write_text('\n'.join(downloads)+'\n', encoding='utf-8')
    (root/'dataset/README.md').write_text('\n'.join(readme)+'\n', encoding='utf-8')
    page = (TOOLS/'zone_library.html').read_text(encoding='utf-8')
    values = dict(site=SITE, repo=GITHUB, archive=archive, tag=tag, count=f'{len(rows):,}',
                  candidates=f'{candidates:,}', stock=f'{stock:,}', addon=f'{addon:,}', assets=assets, sections='\n'.join(sections))
    page = re.sub(r'\{\{(\w+)\}\}', lambda m: values[m[1]], page)
    (root/'zones.html').write_text(sitenav.regenerate(page), encoding='utf-8')


def archive_tree(root, data, filename):
    archive = root/filename
    files = sorted(p.name for p in data.iterdir())
    subprocess.run(['7z', 'a', '-t7z', '-mmt=1', '-mtm=off', '-mx=5', str(archive), *files], cwd=data, check=True)
    unpack = root/('unpacked' if filename == PACK else 'unpacked-'+filename)
    subprocess.run(['7z', 'x', '-o'+str(unpack), str(archive)], check=True)

    def hashes(folder):
        return {p.relative_to(folder): sha(p.read_bytes()) for p in folder.rglob('*') if p.is_file()}
    if hashes(data) != hashes(unpack):
        raise ValueError('7z contents differ from dataset')
    return sha(archive.read_bytes())+'  '+filename+'\n'


def pack(root, rows):
    data = root/'dataset'
    checks = archive_tree(root, data, PACK)
    (root/(PACK+'.sha256')).write_text(checks, encoding='ascii')
    for option in ('shavit-surf-timer', 'bhoptimer', 'wrldspawn-additions'):
        folder = root/option
        (folder/'z').mkdir(parents=True)
        (folder/'native').mkdir()
        stock = option == 'bhoptimer'
        for row in rows:
            if option == 'wrldspawn-additions' and not row['wrldspawn_addon']:
                continue
            if 'geometry_profile' not in (row['bhoptimer'] if stock else row):
                continue
            name = row['map']+'.json'
            shutil.copyfile((data/'bhoptimer' if stock else data)/'z'/name, folder/'z'/name)
            shutil.copyfile(data/'native'/row['native_copy_filename'], folder/'native'/row['native_copy_filename'])
        for file in ('TIMERS.md', 'LICENSE-DATA.md', 'report.json'):
            shutil.copyfile(data/file, folder/file)
        (folder/'README.md').write_text(f'# {option} · review only\n\nThis archive’s `z/` is for **{option}** only. '
                                      'See [TIMERS.md](TIMERS.md) before installing. The report covers the full library. '
                                      'Original JSON is in `native/`. Never overwrite existing files or assume ranked timing.\n', encoding='utf-8')
        checks += archive_tree(root, folder, option+'.7z')
    (root/'SHA256SUMS').write_text(checks, encoding='ascii')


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
    pack(root, rows)
    print(f'{len(rows)} public native zones. Review dataset, website and archive before publishing.')


if __name__ == '__main__':
    main()
