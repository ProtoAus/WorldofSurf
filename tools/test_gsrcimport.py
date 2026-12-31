#!/usr/bin/env python3
"""Synthetic subprocess tests for the local GoldSrc importer (no game assets)."""
import ctypes.util
import hashlib
import os
from pathlib import Path
import stat
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile
import zlib

SCRIPT = Path(__file__).resolve().parents[1] / 'ftesurf/scripts/goldsrc/gsrcimport.py'
HEADER = 'FTESURF-GOLDSRC-LOCAL 1'


def bsp(extra='', world='', texture=None):
    entities = ('{\n"classname" "worldspawn"\n' + world + '\n}\n' + extra).encode() + b'\0'
    lumps = [(0, 0)] * 15
    lumps[0] = (124, len(entities))
    tex = b''
    if texture:
        tex = struct.pack('<ii16s6I', 1, 8, texture.encode(), 16, 16, 0, 0, 0, 0)
        lumps[2] = (124 + len(entities), len(tex))
    return struct.pack('<i', 30) + b''.join(struct.pack('<ii', *lump) for lump in lumps) + entities + tex


def wad(*names):
    return (struct.pack('<4sii', b'WAD3', len(names), 12 + len(names)) + b'x' * len(names)
            + b''.join(struct.pack('<iiiBxxx16s', 12 + i, 1, 1, 67, name.encode())
                       for i, name in enumerate(names)))


def rar4(files):
    """Small, stored RAR4 fixture written from format headers, with no external tool."""
    def header(kind, flags, payload=b''):
        body = struct.pack('<BHH', kind, flags, 7 + len(payload)) + payload
        return struct.pack('<H', zlib.crc32(body) & 0xffff) + body
    result = b'Rar!\x1a\x07\x00' + header(0x73, 0, bytes(6))
    for name, data in files.items():
        raw = name.encode('ascii')
        result += header(0x74, 0x8000,
                         struct.pack('<IIBIIBBHI', len(data), len(data), 3, zlib.crc32(data),
                                     0, 20, 0x30, len(raw), 0o100644) + raw) + data
    return result + header(0x7b, 0)


class GoldSrcImportTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name).resolve()
        self.root = self.base / 'goldsrc with spaces'
        self.zips = self.root / 'zipfiles'
        self.zips.mkdir(parents=True)
        self.output = self.root / 'imported'

    def write(self, name, data):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path

    def zip(self, name, files):
        path = self.zips / name
        with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as z:
            for member, data in files:
                z.writestr(member, data)
        return path

    def run_import(self, *args, status=0):
        result = subprocess.run([sys.executable, '-I', str(SCRIPT), str(self.root), *map(str, args)],
                                cwd=self.root, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, status, result.stdout + result.stderr)
        if status == 0:
            self.assertIn('GoldSrc local scan:', result.stdout)
            self.assertFalse(result.stderr)
            self.assertFalse(list(self.output.glob('.gsrcimport-*')))
        return result.stdout + result.stderr

    def rows(self):
        raw = (self.output / 'catalog.txt').read_bytes()
        self.assertTrue(raw.endswith(b'\n'))
        header, *lines = raw.decode('ascii').splitlines()
        self.assertEqual(header, HEADER)
        rows = {}
        for line in lines:
            tag, mid, name, kind, size, sha, needs, flags = line.split(' ')
            self.assertEqual(tag, 'local')
            self.assertNotIn(mid, rows)
            self.assertRegex(mid, r'^localgs_[a-z0-9_-]+_[0-9a-f]{12,}_gs$')
            self.assertLessEqual(len(mid), 60)
            self.assertRegex(name, r'^[a-z0-9_-]{1,60}$')
            pk3 = (self.output / (mid + '.pk3')).read_bytes()
            self.assertEqual(len(pk3), int(size))
            self.assertEqual(hashlib.sha256(pk3).hexdigest(), sha)
            rows[mid] = (name, kind, int(needs), int(flags))
        self.assertEqual(list(rows), sorted(rows))
        return rows

    def package(self, mid):
        with zipfile.ZipFile(self.output / (mid + '.pk3')) as z:
            self.assertEqual(z.namelist(), sorted(z.namelist()))
            self.assertTrue(all(i.compress_type == zipfile.ZIP_STORED for i in z.infolist()))
            self.assertTrue(all(i.date_time == (1980, 1, 1, 0, 0, 0) for i in z.infolist()))
            return {member: z.read(member) for member in z.namelist()}

    def test_mixed_wrapped_flat_duplicates_idempotence_and_retention(self):
        world = '"wad" "x:\\custom.wad"'
        ent = '{"classname" "cycler" "model" "models/custom.mdl"}'
        first = bsp(ent, world, 'wall')
        second = bsp('{"classname" "func_ladder"}')
        folder_map = self.write('Bhop_Test/Maps/BHOP_TEST.BSP', first)
        self.write('Bhop_Test/models/custom.mdl', b'extracted model')
        self.write('Bhop_Test/models/customT.mdl', b'extracted model textures')
        self.write('Bhop_Test/models/not_referenced.mdl', b'not a dependency')
        self.write('Bhop_Test/custom.wad', wad('wall', 'unused'))
        self.write('Bhop_Test/cfg/autoexec.cfg', b'not a package member')
        self.write('KZ Flat/KZ Flat.bsp', bsp())
        original = self.zip('wrapped.zip', [
            ('export/cstrike/maps/bhop_test.bsp', first),
            ('export/cstrike/models/custom.mdl', b'archive model'),
            ('export/cstrike/models/customT.mdl', b'archive model textures'),
            ('export/cstrike/custom.wad', wad('wall', 'unused')),
            ('alternate/maps/BHOP_TEST.BSP', second),
            ('alternate/cfg/autoexec.cfg', b'unwanted'),
        ])
        original_bytes = original.read_bytes()
        log = self.run_import()
        self.assertIn('duplicate', log)
        rows = self.rows()
        self.assertEqual(len(rows), 3)
        self.assertEqual([r[0] for r in rows.values()].count('bhop_test'), 2)
        for mid, (name, kind, needs, flags) in rows.items():
            members = self.package(mid)
            if name == 'kz_flat':
                self.assertEqual((kind, needs, flags), ('kz', 0, 0))
                self.assertEqual(members, {f'maps/{mid}.bsp': bsp()})
            elif members[f'maps/{mid}.bsp'] == first:
                self.assertEqual((kind, needs, flags), ('bhop', 0, 0))
                self.assertEqual(members, {f'maps/{mid}.bsp': first, 'models/custom.mdl': b'extracted model',
                                           'models/customt.mdl': b'extracted model textures',
                                           'custom.wad': wad('wall')})
            else:
                self.assertEqual((kind, needs, flags), ('bhop', 0, 2))
                self.assertEqual(members, {f'maps/{mid}.bsp': second})
        self.assertEqual(original.read_bytes(), original_bytes)
        outputs = {p.name: (p.read_bytes(), p.stat().st_mtime_ns) for p in self.output.iterdir()}
        self.run_import()
        self.assertEqual(outputs, {p.name: (p.read_bytes(), p.stat().st_mtime_ns) for p in self.output.iterdir()})
        original.unlink()
        folder_map.write_bytes(b'bad BSP')
        self.assertIn('not a BSP30 map', self.run_import())
        self.assertEqual(rows, self.rows())

    def test_separate_input_and_game_completion_pipe(self):
        inputs = self.base / 'read only inputs'
        inputs.mkdir()
        case = inputs / 'kz_preview'
        case.mkdir()
        data = bsp()
        (case / 'kz_preview.bsp').write_bytes(data)
        read_fd, write_fd = os.pipe()
        try:
            result = subprocess.run([sys.executable, '-I', str(SCRIPT), str(self.root),
                                     '--inputs', str(inputs), '--status-fd', str(write_fd)],
                                    pass_fds=(write_fd,), capture_output=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            os.close(write_fd)
            write_fd = None
            self.assertEqual(os.read(read_fd, 2), b'1')
            self.assertEqual(len(self.rows()), 1)
            self.assertEqual(list(inputs.iterdir()), [case])
            self.assertEqual((case / 'kz_preview.bsp').read_bytes(), data)
        finally:
            os.close(read_fd)
            if write_fd is not None:
                os.close(write_fd)

    def test_archive_completeness_upgrades_same_id_and_dedups_renames(self):
        data = bsp('{"classname" "ambient_generic" "message" "test/beep.wav"}')
        self.write('bhop_one/bhop_one.bsp', data)
        self.run_import()
        mid, = self.rows()
        self.assertEqual(self.rows()[mid][-1], 64)
        self.zip('rich.zip', [('wrapped/different_name.bsp', data),
                              ('wrapped/sprites/sound/test/beep.wav', b'beep')])
        self.run_import()
        self.assertEqual(self.rows(), {mid: ('bhop_one', 'bhop', 0, 0)})
        self.assertEqual(self.package(mid), {f'maps/{mid}.bsp': data, 'sound/test/beep.wav': b'beep'})
        (self.zips / 'rich.zip').unlink()
        self.run_import()
        self.assertIn('sound/test/beep.wav', self.package(mid))

    def test_bad_archives_paths_and_symlinks_are_not_imported(self):
        data = bsp('{"model" "models/link.mdl"}{"model" "models/escape.mdl"}'
                   '{"model" "models/' + 'x' * 121 + '.mdl"}')
        external = self.base / 'outside'
        external.mkdir()
        (external / 'link.mdl').write_bytes(b'outside')
        (external / 'link.bsp').write_bytes(bsp())
        (self.root / 'source-link').symlink_to(external, target_is_directory=True)
        (self.zips / 'linked.zip').symlink_to(external / 'link.bsp')
        self.write('normal/normal.bsp', data)
        (self.root / 'normal/models').symlink_to(external, target_is_directory=True)
        self.write('zipfiles/broken.zip', b'not a ZIP')
        corrupt = self.zip('bad-crc.zip', [('badcrc.bsp', bsp())])
        raw = bytearray(corrupt.read_bytes())
        crc = raw.index(b'PK\x01\x02') + 16
        raw[crc] ^= 1
        corrupt.write_bytes(raw)
        link = zipfile.ZipInfo('models/link.mdl')
        link.create_system = 3
        link.external_attr = (stat.S_IFLNK | 0o777) << 16
        self.zip('mixed.zip', [('archive.bsp', data + b'\0'), (link, b'/outside/link.mdl'),
                               ('../models/escape.mdl', b'escape'), ('C:/models/escape.mdl', b'escape'),
                               ('wrap\\..\\models\\escape.mdl', b'escape'), ('/absolute.bsp', bsp()),
                               ('models/' + 'x' * 121 + '.mdl', b'long'),
                               ('autoexec.cfg', b'cfg'), ('nested.zip', b'archive')])
        self.zip('ambiguous.zip', [('foo.bsp', bsp()), ('FOO.BSP', bsp())])
        output = self.run_import()
        self.assertIn('broken.zip', output)
        self.assertIn('invalid ZIP', output)
        self.assertIn('Bad CRC-32', output)
        self.assertIn('ambiguous duplicate path', output)
        self.assertIn('unsafe or non-file', output)
        self.assertIn('linked.zip', output)
        self.assertEqual({r[0] for r in self.rows().values()}, {'normal', 'archive'})
        for mid, (_, _, _, flags) in self.rows().items():
            self.assertEqual(flags, 32)
            self.assertEqual(list(self.package(mid)), [f'maps/{mid}.bsp'])
        self.assertEqual(sorted(p.name for p in external.iterdir()), ['link.bsp', 'link.mdl'])

    def test_dependency_bits_with_stock_and_without_it(self):
        data = bsp('{"model" "../cstrike/models/crate.mdl"}'
                   '{"message" "../czero/sound/fx/beep.wav"}',
                   '"wad" "C:\\Games\\valve\\halflife.wad"', 'stockwall')
        self.write('stockmap/stockmap.bsp', data)
        self.run_import()
        mid, = self.rows()
        self.assertEqual(self.rows()[mid], ('stockmap', 'other', 7, 16 | 32 | 64))
        for name, asset, value in [('valve', 'halflife.wad', wad('stockwall')),
                                   ('cstrike', 'models/crate.mdl', b'mdl'),
                                   ('czero', 'sound/fx/beep.wav', b'wav')]:
            target = self.base / name / asset
            target.parent.mkdir(parents=True)
            target.write_bytes(value)
        self.run_import(*(arg for name in ('valve', 'cstrike', 'czero')
                          for arg in ('--stock-' + name, self.base / name)))
        self.assertEqual(self.rows()[mid], ('stockmap', 'other', 7, 0))
        self.assertEqual(self.package(mid), {f'maps/{mid}.bsp': data})

    def test_output_symlink_and_unrelated_outputs_are_preserved(self):
        data = bsp()
        self.write('mine/mine.bsp', data)
        other = self.base / 'other'
        other.mkdir()
        self.output.symlink_to(other, target_is_directory=True)
        self.assertIn('scan failed', self.run_import(status=1))
        self.assertFalse(list(other.iterdir()))
        self.output.unlink()
        self.output.mkdir()
        self.run_import()
        mid, = self.rows()
        p = self.output / (mid + '.pk3')
        p.write_bytes(b'unrelated')
        (self.output / 'other.pk3').write_bytes(b'untouched')
        output = self.run_import()
        self.assertIn('destination occupied', output)
        self.assertEqual(p.read_bytes(), b'unrelated')
        self.assertEqual((self.output / 'other.pk3').read_bytes(), b'untouched')
        self.assertEqual(self.rows(), {})

    def test_malformed_bsp_wad_and_oversized_zip_member(self):
        broken_bsp = bytearray(bsp())
        struct.pack_into('<i', broken_bsp, 8, 0x7fffffff)
        self.write('bad/lumps.bsp', broken_bsp)
        self.write('ok/maps/ok.bsp', bsp(world='"wad" "bad.wad"', texture='wall'))
        self.write('ok/bad.wad', struct.pack('<4sii', b'WAD3', 1, -20))
        bogus = self.zip('oversized.zip', [('oversized.bsp', bsp())])
        data = bytearray(bogus.read_bytes())
        struct.pack_into('<I', data, data.index(b'PK\x01\x02') + 24, (64 << 20) + 1)
        bogus.write_bytes(data)
        result = self.run_import()
        self.assertIn('source size limit', result)
        self.assertIn('BSP lump out of bounds', result)
        mid, = self.rows()
        self.assertEqual(self.rows()[mid], ('ok', 'other', 0, 16))
        self.assertEqual(list(self.package(mid)), [f'maps/{mid}.bsp'])

    @unittest.skipUnless(ctypes.util.find_library('archive'), 'libarchive is not installed')
    def test_rar4_stored_wrapped_map_and_asset(self):
        data = bsp('{"model" "models/rar.mdl"}')
        raw = rar4({'wrap/maps/kz_rar.bsp': data, 'wrap/models/rar.mdl': b'rar model',
                    '../escaped.bsp': bsp()})
        archive = self.write('zipfiles/fixture.rar', raw)
        self.run_import()
        self.assertEqual(archive.read_bytes(), raw)
        mid, = self.rows()
        self.assertEqual(self.rows()[mid], ('kz_rar', 'kz', 0, 0))
        self.assertEqual(self.package(mid), {f'maps/{mid}.bsp': data, 'models/rar.mdl': b'rar model'})

    def test_detail_list_and_images(self):
        # P2231: the map's own detail list, cleaned and renamed beside the BSP, with the images it names that the
        # source supplies; unsafe, malformed and unsupplied rows are dropped.
        data = bsp(texture='crete')
        self.write('det/maps/surf_det.bsp', data)
        self.write('det/maps/surf_det_detail.txt',
                   b'// detail list\r\nCRETE detail/det/crete 4 6.5\r\nwall detail/det/missing 2 2\r\n'
                   b'evil detail/../../cfg/autoexec 1 1\r\nbad detail/det/crete x 1\r\nother gfx/env/sky 1 1\r\n'
                   b'brace detail/det/{crete} 1 1\r\n')
        self.write('det/gfx/detail/det/{crete}.tga', b'tga')
        self.write('det/gfx/detail/det/crete.tga', b'tga')
        self.write('det/maps/other_detail.txt', b'CRETE detail/det/crete 1 1\n')
        self.run_import()
        mid, = self.rows()
        self.assertEqual(self.package(mid), {f'maps/{mid}.bsp': data, 'gfx/detail/det/crete.tga': b'tga',
                                             f'maps/{mid}_detail.txt': b'CRETE detail/det/crete 4 6.5\n'})
        before = (self.output / (mid + '.pk3')).read_bytes()
        self.run_import()
        self.assertEqual((self.output / (mid + '.pk3')).read_bytes(), before)


if __name__ == '__main__':
    unittest.main(verbosity=2)
