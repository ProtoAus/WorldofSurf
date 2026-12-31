"""Run with python3 -B tools/test_archive_usage.py in an owned worktree."""

from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import archive_usage


@unittest.skipUnless(os.name == 'posix', 'requires POSIX directory handles')
class ArchiveUsageTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory(dir=Path(__file__).resolve().parent)
        self.addCleanup(temp.cleanup)
        self.runs = Path(temp.name) / 'data/runs'
        self.leg = self.runs / 'private-map/leg'
        self.leg.mkdir(parents=True)

    def report(self, *args):
        out, err = StringIO(), StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = archive_usage.main(list(map(str, args)))
        for secret in ('private', str(self.runs)):
            self.assertNotIn(secret, out.getvalue() + err.getvalue())
        return code, out.getvalue(), err.getvalue()

    def test_owner_budget_and_orphan_subset(self):
        (self.leg / 'private.rec').write_bytes(b'x' * 100)
        for suffix in ('', '.owner', '.owner.pending', '.todo', '.os', '.op', '.ot',
                       '.p27510.part', '.todo.p27510.part', '.owner-p27510.part',
                       '.owner.part', '.owner.pending.part'):
            (self.leg / ('private.rec.o' + suffix)).write_bytes(b'x')
        for name in ('private.rec.owner', 'private.rec.o.other', 'other.rec.o.pX.part'):
            (self.leg / name).write_bytes(b'ignored')
        (self.runs / 'private.rec.o').write_bytes(b'abc')  # original in another directory
        (self.leg / 'new.rec').touch()
        (self.leg / 'new.rec.o.ot').touch()  # todo can precede a copy
        (self.leg / 'new.rec.o.os').write_bytes(b'xy')
        code, output, err = self.report(self.runs, '--budget-bytes', 17)
        self.assertEqual((code, err), (0, ''))
        for line in ('original: 2 files, 100 bytes', 'copy: 2 files, 4 bytes',
                     'seal: 3 files, 4 bytes', 'pending: 2 files, 2 bytes',
                     'todo: 3 files, 2 bytes', 'part: 5 files, 5 bytes',
                     'orphan candidates (subset): 2 files, 5 bytes', 'owner: 17 bytes'):
            self.assertIn(line, output)
        code, output, _ = self.report(self.runs, '--budget-bytes', 16)
        self.assertEqual(code, 1)
        self.assertIn('OVER', output)
        for limit in (0, -1):
            with self.assertRaises(SystemExit) as failure:
                self.report(self.runs, '--budget-bytes', limit)
            self.assertEqual(failure.exception.code, 2)

    def test_links_are_not_followed(self):
        outside = self.runs.parent / 'parts'
        outside.mkdir()
        (outside / 'private.rec.o').write_bytes(b'ignored')
        (self.runs / 'link').symlink_to(outside)
        (self.runs / 'private.rec.o').symlink_to(outside / 'private.rec.o')
        code, output, _ = self.report(self.runs)
        self.assertEqual(code, 0)
        self.assertIn('owner: 0 bytes', output)
        (self.runs / 'alias').symlink_to(self.leg.parent)
        for root in (self.runs / 'link', self.runs / 'alias/leg', self.runs / 'missing'):
            code, output, err = self.report(root)
            self.assertEqual((code, output), (2, ''))
            self.assertIn('Incomplete scan', err)

    def test_subdirectory_error_withholds_totals(self):
        scan = os.scandir
        with patch.object(os, 'scandir', side_effect=[scan(self.runs), PermissionError('private')]):
            code, output, err = self.report(self.runs)
        self.assertEqual((code, output), (2, ''))
        self.assertIn('PermissionError', err)


if __name__ == '__main__':
    unittest.main()
