#!/usr/bin/env python3
"""Offline checks: python3 -B tools/test_zone_library.py [--snapshot /built/root]."""
import argparse
from collections import Counter
from html.parser import HTMLParser
import json
from pathlib import Path
import sys
import unittest

import zone_library as lib


class LibraryTests(unittest.TestCase):
    def test_stock_reader_is_whole_map_only(self):
        route = [dict(type='start', track=0), dict(type='stage', track=0), dict(type='end', track=8)]
        self.assertTrue(lib.stock_reader(route))
        for extra in [dict(type='checkpoint', track=0), dict(type='end', track=9), dict(type='other', track=0)]:
            self.assertFalse(lib.stock_reader(route+[extra]))
        self.assertFalse(lib.stock_reader([]))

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
    def test_all_data_and_links(self):
        data = root/'dataset'
        report = json.loads((data/'report.json').read_text())
        native = lib.inventory((root/'manifest.json').read_bytes())
        cat = {f[1].lower(): (f[2], int(f[4])) for f in
               (line.split() for line in (root/'catalogue.txt').read_text().splitlines()) if f and f[0]=='dl'}
        readme = (data/'README.md').read_text()
        page = Page()
        html = (root/'zones.html').read_text()
        self.assertIn('rel="canonical" href="'+lib.SITE+'"', html)
        page.feed(html)
        base = f'https://raw.githubusercontent.com/{lib.REPO}/refs/tags/{report["release"]}/'
        expected = {}
        self.assertEqual(Counter(r['map'] for r in report['maps']), Counter(native.keys()))
        for r in report['maps']:
            name = r['map']
            filename, item = native[name]
            path = 'native/'+filename
            self.assertEqual(lib.sha((data/path).read_bytes()), item['sha256'])
            self.assertIn(f'[`{name}`]({path})', readme)
            mode, tier = cat.get(name, ('other', 0))
            status = 'native'
            candidate = f'z/{name}.json'
            if r['status'] == 'review-candidate':
                raw = (data/candidate).read_bytes()
                self.assertEqual(lib.sha(raw), r['candidate_sha256'])
                self.assertIn(f']({candidate})', readme)
                self.assertIn(name, cat)
                fits = all(z['track'] <= 8 and z['type'] != 'checkpoint' for z in json.loads(raw))
                self.assertEqual(r['bhoptimer_json'], fits)
                status = 'both' if fits else 'shavit'
                expected[base+candidate] = mode, tier, status
            else:
                self.assertFalse((data/candidate).exists())
            expected[base+path] = mode, tier, status
        self.assertEqual(page.links, expected)
        self.assertEqual({p.relative_to(data).as_posix() for p in data.rglob('*') if p.is_file()},
                         {path[len(base):] for path in expected} | {'README.md', 'LICENSE-DATA.md', 'REVIEW-REQUIRED.txt', 'report.json'})
        self.assertEqual(lib.sha((root/lib.PACK).read_bytes()), (root/(lib.PACK+'.sha256')).read_text().split()[0])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', type=Path)
    root = parser.parse_args().snapshot
    if not root:
        SnapshotTests = unittest.skip('supply --snapshot for full pack verification')(SnapshotTests)
    unittest.main(argv=[sys.argv[0]], verbosity=2)
