import contextlib
import io
import json
from pathlib import Path
import subprocess
import tarfile
from tempfile import TemporaryDirectory
import unittest

from seed_release_assets import digest, seed


class SeedAssetsTest(unittest.TestCase):
    def setUp(self):
        scratch = TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        parent = Path(scratch.name)
        self.archive = parent / 'ftesurf-0.1.87-linux-x86_64.tar.xz'
        self.receipt = parent / 'previous.prepared.json'
        self.root = parent / 'source'
        self.root.mkdir()
        self.git('init', '-q')
        self.git('config', 'user.name', 'Fixture')
        self.git('config', 'user.email', 'fixture@example.org')
        (self.root / '.gitignore').write_text('/ftesurf/*\n')
        release = self.root / 'src/release/release.ps1'
        release.parent.mkdir(parents=True)
        release.write_text("$ShipGameFiles = @('ftesurf/data/mapparticles.txt', 'ftesurf/gfx/icons/speaking_off.png')\n"
                           "$ShipGlobs = @(\n"
                           "@{ Path = 'ftesurf/particles'; Filter = '*'; Deny = @('export.cfg') }\n"
                           "@{ Path = 'ftesurf/cfg'; Filter = '*' }\n"
                           ")\n")
        self.dest = self.root / 'ftesurf/particles/ftesurf.cfg'
        self.dest.parent.mkdir(parents=True)
        self.tracked = self.dest.with_name('tracked.cfg')
        self.tracked.write_text('new source')
        self.git('add', '-f', '--', '.', 'ftesurf/particles/tracked.cfg')
        self.git('commit', '-qm', 'fixture')
        self.members = [('ftesurf/particles/ftesurf.cfg', b'particles'),
                        ('ftesurf/particles/tracked.cfg', b'old source'),
                        ('ftesurf/particles/export.cfg', b'denied'),
                        ('ftesurf/particles/csprogs.dat', b'old VM'),
                        ('ftesurf/cfg/old.cfg', b'old config'),
                        ('ftesurf/data/mapparticles.txt', b'index')]

    def git(self, *args):
        return subprocess.check_output(['git', '-C', str(self.root), *args])

    def make_archive(self, extras=()):
        with tarfile.open(self.archive, 'w:xz') as output:
            for name, content in self.members + list(extras):
                entry = tarfile.TarInfo('FTESurf/' + name)
                if isinstance(content, bytes):
                    entry.size = len(content)
                    output.addfile(entry, io.BytesIO(content))
                else:
                    entry.type = tarfile.SYMTYPE
                    entry.linkname = content
                    output.addfile(entry)
        self.receipt.write_text(json.dumps({'files': [{'path': self.archive.name,
                               'bytes': self.archive.stat().st_size, 'sha256': digest(self.archive)}]}))
        self.trusted = digest(self.receipt)

    def restore(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            seed(self.root, self.receipt, self.trusted, self.archive)
        return out.getvalue()

    def test_hydrate_only_allowed_ignored_inputs_idempotently(self):
        self.make_archive()
        self.assertIn('Staged 2 ignored assets', self.restore())
        self.assertEqual(b'particles', self.dest.read_bytes())
        self.assertEqual(b'index', (self.root / 'ftesurf/data/mapparticles.txt').read_bytes())
        self.assertEqual(['ftesurf.cfg', 'tracked.cfg'], sorted(p.name for p in self.dest.parent.iterdir()))
        self.assertEqual('new source', self.tracked.read_text())
        self.assertFalse((self.root / 'ftesurf/cfg').exists())
        self.assertFalse(self.git('status', '--porcelain'))
        self.assertIn('Staged 0 ignored assets', self.restore())

    def test_voice_icon_predecessor_moves_only_the_exact_file(self):
        self.make_archive([('ftesurf/gfx/thumbnails/speaking_off.png', b'voice'),
                           ('ftesurf/gfx/thumbnails/unknown.png', b'ignore'),
                           ('ftesurf/gfx/thumbnails/dark/speaking_off.png', b'source')])
        self.assertIn('Staged 3 ignored assets', self.restore())
        gfx = self.root / 'ftesurf/gfx'
        self.assertEqual((gfx / 'icons/speaking_off.png').read_bytes(), b'voice')
        self.assertEqual(len(list(gfx.rglob('*.png'))), 1)
        self.assertFalse((gfx / 'thumbnails').exists())
        self.assertIn('Staged 0 ignored assets', self.restore())

    def test_new_icon_and_old_alias_cannot_collide(self):
        self.make_archive([('ftesurf/gfx/thumbnails/speaking_off.png', b'voice'),
                           ('ftesurf/gfx/icons/speaking_off.png', b'other')])
        with self.assertRaisesRegex(ValueError, 'duplicate asset'):
            self.restore()
        self.assertFalse(self.dest.exists())

    def test_wrong_receipt_and_archive_refuse(self):
        self.make_archive()
        tr = self.trusted
        self.trusted = '0' * 64
        with self.assertRaisesRegex(ValueError, 'receipt SHA-256 mismatch'):
            self.restore()
        self.trusted = tr
        with self.archive.open('ab') as out:
            out.write(b'corruption')
        with self.assertRaisesRegex(ValueError, 'archive size or SHA-256 mismatch'):
            self.restore()
        self.assertFalse(self.dest.exists())

    def test_late_conflict_refuses_before_creating_earlier_file(self):
        self.make_archive()
        index = self.root / 'ftesurf/data/mapparticles.txt'
        index.parent.mkdir()
        index.write_text('owner has a new index')
        with self.assertRaisesRegex(ValueError, 'existing asset differs'):
            self.restore()
        self.assertFalse(self.dest.exists())
        self.assertEqual('owner has a new index', index.read_text())

    def test_rejects_case_duplicate_traversal_and_nonregular_member(self):
        for member in [('ftesurf/particles/FTESURF.cfg', b'duplicate'),
                       ('ftesurf/particles/../unwanted.cfg', b'traversal'),
                       ('ftesurf/particles/link.cfg', '/unwanted')]:
            with self.subTest(member=member):
                self.make_archive([member])
                with self.assertRaises(ValueError):
                    self.restore()
                self.assertFalse(self.dest.exists())

    def test_rejects_nonignored_destination(self):
        self.make_archive()
        (self.root / '.gitignore').write_text('/ftesurf/particles/*\n')
        self.git('commit', '-qam', 'restrict ignored paths')
        with self.assertRaisesRegex(ValueError, 'asset is not ignored'):
            self.restore()
        self.assertFalse(self.dest.exists())


if __name__ == '__main__':
    unittest.main()
