#!/usr/bin/env python3
"""Offline unit tests plus whole-archive and route checks with --snapshot."""
import argparse
from collections import Counter
from html.parser import HTMLParser
import json
from pathlib import Path
import sys
import unittest

import shavit_zones as sz
from test_shavit_zones import native, group, track, region
import zone_library as lib


class LibraryTests(unittest.TestCase):
    def test_split_groups_not_regions_and_track_reset(self):
        extra = region(teleDestPos=[2, 4, 8])
        mixed = track(dict(checkpoints=[group(), group(region(), extra)]),
                      dict(checkpoints=[group(extra), group()]))
        route = native(mixed, [track(dict(checkpoints=[group(), group()]))])
        with self.assertRaises(sz.Unsupported):
            sz.candidates(route)
        zones, warnings = sz.candidates(route, stock=True)
        self.assertEqual([(z['track'], z['type'], z.get('data')) for z in zones], [
            (0, 'start', None), (0, 'stage', 1), (0, 'stage', 1), (0, 'stage', 2),
            (0, 'stage', 3), (0, 'end', None), (1, 'start', None), (1, 'stage', 1), (1, 'end', None)])
        self.assertNotIn('dest', zones[2])  # don't turn a checkpoint into a restart
        self.assertEqual(zones[3]['dest'], [2, 4, 8])
        self.assertTrue(any('not enforced' in w for w in warnings))

    def test_separate_surf_and_stock_semantics(self):
        for main, surf_type, ordinal in [(track(dict(checkpoints=[group(), group()])), 'checkpoint', 1),
                                         (track(*[dict(checkpoints=[group()])]*2), 'stage', 2)]:
            surf, _ = sz.candidates(native(main))
            stock, _ = sz.candidates(native(main), stock=True)
            self.assertEqual((surf[1]['type'], surf[1]['data']), (surf_type, ordinal))
            self.assertEqual((stock[1]['type'], stock[1]['data']), ('stage', 1))

    def test_stock_uses_own_trigger_geometry(self):
        shape = region()
        shape['height'] = 16
        route = native(track(dict(checkpoints=[group(shape)])))
        self.assertEqual(sz.candidates(route, geometry_candidates=True)[0][0]['point_b'][2], 73)
        self.assertEqual(sz.candidates(route, stock=True, geometry_candidates=True)[0][0]['point_b'][2], 16)
        shape['height'] = 0
        with self.assertRaises(sz.Unsupported):
            sz.candidates(route, stock=True, geometry_candidates=True)

    def test_whole_map_limits(self):
        route = native(track(dict(checkpoints=[group()]*69)), [track()]*8)
        zones, _ = sz.candidates(route, stock=True)
        self.assertEqual(max(z.get('data', 0) for z in zones), 68)
        self.assertEqual(zones[-1]['track'], 8)
        for bad in [native(track(dict(checkpoints=[group()]*70))), native(bonuses=[track()]*9),
                    native(bonuses=[track(), {}]), native(track(dict(checkpoints=[group(*[region()]*128)])))]:
            with self.assertRaises(sz.Unsupported):
                sz.candidates(bad, stock=True, geometry_candidates=True)

    def test_incomplete_comparison_rejected(self):
        for ref, truncated in [(lib.WRLD, True), ('other', False), (lib.WRLD, False)]:
            with self.assertRaises(ValueError):
                lib.upstream_names(json.dumps(dict(tree=[], sha=ref, truncated=truncated)))

    def test_public_manifest_only(self):
        digest = 'e'*64
        obj = dict(bytes=30, type='application/json', sha256=digest, key=f'objects/zones/{digest}.json')
        asset = lib.PREFIX+'surf_middle.json'
        manifest = dict(complete=True, schema=1, assets={asset: obj, 'unrelated/test.json': obj})
        self.assertEqual(list(lib.inventory(json.dumps(manifest))), ['surf_middle'])
        for invalid in [dict(manifest, complete=False), dict(manifest, assets={}),
                        dict(manifest, assets={asset: obj, lib.PREFIX+'surf_Middle.json': obj}),
                        dict(manifest, assets={lib.PREFIX+'../surf_middle.json': obj}),
                        dict(manifest, assets={asset: dict(obj, key='objects/maps/'+digest+'.json')}),
                        dict(manifest, assets={asset: dict(obj, bytes=0)})]:
            with self.assertRaises(ValueError):
                lib.inventory(json.dumps(invalid))


class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.group = self.row = None
        self.links = {}

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if 'data-tier' in attrs:
            self.group = attrs['data-mode'], int(attrs['data-tier'])
        if tag == 'li':
            self.row = attrs['class']
        if tag == 'a' and self.row:
            link = attrs['href']
            if link in self.links:
                raise ValueError('duplicate map link')
            self.links[link] = (*self.group, self.row)

    def handle_endtag(self, tag):
        if tag == 'li':
            self.row = None


class SnapshotTests(unittest.TestCase):
    def check_route(self, source, zones, stock):
        # Derive expected marker order from native groups, independently of the exporter.
        tracks = [source['tracks']['main']] + source['tracks'].get('bonuses', [])
        self.assertLessEqual(len(tracks), 9 if stock else 13)
        self.assertLessEqual(len(zones), 128)
        expected = []
        for ti, t in enumerate(tracks):
            segs = t['zones']['segments']
            self.assertTrue(segs)
            groups = [(si, ci, cp) for si, s in enumerate(segs) for ci, cp in enumerate(s['checkpoints'])]
            for i, (si, ci, cp) in enumerate(groups):
                self.assertTrue(cp['regions'])
                if not i:
                    kind, ordinal = 'start', None
                elif stock:
                    kind, ordinal = 'stage', i
                    self.assertLess(i, 69)
                else:
                    self.assertEqual(ti, 0)
                    self.assertTrue(not ci or len(segs) == 1)
                    kind, ordinal = ('checkpoint', ci) if ci else ('stage', si+1)
                    self.assertLess(ordinal, 64)
                expected.extend((ti, kind, ordinal, r) for r in cp['regions'])
            self.assertTrue(t['zones']['end']['regions'])
            expected.extend((ti, 'end', None, r) for r in t['zones']['end']['regions'])
        self.assertEqual(len(zones), len(expected))
        for index, (z, (ti, kind, ordinal, r)) in enumerate(zip(zones, expected), 1):
            self.assertEqual((z['id'], z['track'], z['type'], z.get('data')), (index, ti, kind, ordinal))
            self.assertFalse(set(z)-{'id', 'track', 'type', 'data', 'point_a', 'point_b', 'dest'})
            x, y = zip(*r['points'])
            self.assertEqual(z['point_a'], [min(x), min(y), r['bottom']])
            h = r['height'] if stock or r['height'] > 72 else 73
            self.assertEqual(z['point_b'], [max(x), max(y), r['bottom']+h])
            self.assertTrue(all(a < b for a, b in zip(z['point_a'], z['point_b'])))

    def test_all_data_and_links(self):
        data = root/'dataset'
        report = json.loads((data/'report.json').read_text())
        native_files = lib.inventory((root/'manifest.json').read_bytes())
        cat = {f[1].lower(): (f[2], int(f[4])) for f in
               (line.split() for line in (root/'catalogue.txt').read_text().splitlines()) if f and f[0]=='dl'}
        readme = (data/'README.md').read_text()
        indexes = {r['mode']: r['mode'].upper()+'.md' for r in report['maps']}
        tables = {mode: (data/path).read_text() for mode, path in indexes.items()}
        for path in indexes.values():
            self.assertIn(f']({path})', readme)
        page = Page()
        html = (root/'zones.html').read_text()
        self.assertIn('rel="canonical" href="'+lib.SITE+'"', html)
        page.feed(html)
        base = f'https://raw.githubusercontent.com/{lib.REPO}/refs/tags/{report["release"]}/'
        expected = {}
        existing = lib.upstream_names((root/'wrldspawn.json').read_bytes())
        self.assertEqual(Counter(r['map'] for r in report['maps']), Counter(native_files.keys()))
        for r in report['maps']:
            name = r['map']
            filename, item = native_files[name]
            path = 'native/'+filename
            raw = (data/path).read_bytes()
            self.assertEqual(lib.sha(raw), item['sha256'])
            self.assertIn(f'[`{name}`]({path})', readme)
            mode, tier = cat.get(name, ('other', 0))
            self.assertIn(f'[`{name}`]({path})', tables[mode])
            links, status = [path], []
            addon = mode == 'surf' and r['status']=='review-candidate' and name not in existing
            self.assertEqual(r['wrldspawn_addon'], addon)
            for stock in (False, True):
                info = r['bhoptimer'] if stock else r
                candidate = ('bhoptimer/' if stock else '') + f'z/{name}.json'
                if info['status'] != 'review-candidate':
                    self.assertFalse((data/candidate).exists())
                    continue
                blob = (data/candidate).read_bytes()
                self.assertEqual(lib.sha(blob), info['sha256' if stock else 'candidate_sha256'])
                self.assertIn(f']({candidate})', tables[mode])
                self.assertIn(name, cat)
                self.check_route(json.loads(raw), json.loads(blob), stock)
                links.append(candidate)
                status.append('stock' if stock else 'shavit')
                if not stock and addon:
                    status.append('addon')
            for link in links:
                expected[base+link] = mode, tier, ' '.join(status) or 'native'
        self.assertEqual(page.links, expected)
        self.assertEqual({p.relative_to(data).as_posix() for p in data.rglob('*') if p.is_file()},
                         {path[len(base):] for path in expected} | set(indexes.values()) |
                         {'README.md', 'TIMERS.md', 'LICENSE-DATA.md', 'REVIEW-REQUIRED.txt', 'report.json'})

    def test_profile_archives(self):
        data = root/'dataset'
        report = json.loads((data/'report.json').read_text())
        sums = {n: h for h, n in (l.split() for l in (root/'SHA256SUMS').read_text().splitlines())}
        self.assertEqual(set(sums), {lib.PACK, 'shavit-surf-timer.7z', 'bhoptimer.7z', 'wrldspawn-additions.7z'})
        for archive, digest in sums.items():
            self.assertEqual(lib.sha((root/archive).read_bytes()), digest)
            if archive == lib.PACK:
                continue
            unpack = root/('unpacked-'+archive)
            stock = archive == 'bhoptimer.7z'
            src = data/'bhoptimer' if stock else data
            names = {r['map'] for r in report['maps'] if (r['bhoptimer'] if stock else r)['status']=='review-candidate'
                     and (archive != 'wrldspawn-additions.7z' or r['wrldspawn_addon'])}
            self.assertTrue(names)
            for folder in ['z', 'native']:
                files = list((unpack/folder).glob('*.json'))
                self.assertEqual({p.stem.lower() for p in files}, names)
                for p in files:
                    self.assertEqual(p.read_bytes(), ((src if folder == 'z' else data)/folder/p.name).read_bytes())


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', type=Path)
    root = parser.parse_args().snapshot
    if not root:
        SnapshotTests = unittest.skip('supply --snapshot for full pack verification')(SnapshotTests)
    unittest.main(argv=[sys.argv[0]], verbosity=2)
