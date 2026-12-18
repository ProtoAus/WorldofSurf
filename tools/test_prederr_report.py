"""Synthetic public-wire fixtures. No engine, network or player files."""
import argparse
import contextlib
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import prederr_report as reports
import prederr_replay as replay
import prederr_triage as triage

TOKEN = 'ab' * 16
HTTP = ('FTESURF-PREDERR-CLIENT 1\ntoken ' + TOKEN + '\nsource 0badf00d\nreceived 2000-01-01 00:00:00\n')
CONTEXT = ('== context\nFTESURF-PREDCTX 1\nmap synthetic\nworst 10.25 at seq 20\n'
           'cvars cl_netfps 66 rate 10000 cl_maxfps 1000\nping 10 pl 0\nnames 0 ""\n'
           '# acks: rt t ack sent org(3) vel(3) ground+2*pmtype namegen\n0 0 1 2 1.001 0 0 0 0 0 1 0\n')


def native(seq, error=0):
    r = dict.fromkeys(reports.RING_V2_COLS, 0)
    r.update(t=seq / 66, seq=seq, px=error, msec=15, cmdvalid=1, predvalid=1)
    return ' '.join(map(str, r.values())) + '\n'


def ring(errors):
    return ('FTESURF-PREDRING 2\n# command_identity ack-seat-tag-v1\n# rows 24 seat 0 now 1.0\n'
            + ''.join(native(i, errors.get(i, 0)) for i in range(1, 25)) + '# diagnostic 1 2 3\n')


BODY = CONTEXT + '== ring\n' + ring({3: 80, 18: 8, 20: 10.25})


def server(i, piece=15, offset=0, impulse=0):
    return f'1 1 1 {i} 15 {piece} {offset} 0 0 0 0 0 0 0 0 {impulse}\n'


def lobby(body=BODY, end='== end\n', impulse=0):
    rows = ''.join(server(i) if i != 18 else server(i, 8, 0, impulse) + server(i, 7, 8) for i in range(1, 25))
    return ('FTESURF-PREDERR 1\nmap synthetic\nclient synthetic worst 10 seq 20\ntoken ' + TOKEN + '\n'
            '== server\nFTESURF-PREDSV 1\nmark seq 18 at 1.000; rows 25; sv_fps 72 sv_mintic 0 sv_maxtic 1\n'
            + rows + '== client\n' + body + end)


class Reader(unittest.TestCase):
    def setUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.root = Path(root.name)
        self.path = self.root / 'synthetic.txt'
        self.side = self.path.with_suffix('.client')
        self.log = self.root / 'clhome/ftesurf/logs/cl.log'
        self.ring = self.root / 'clhome/ftesurf/data/prederr/replay_ring.txt'
        self.log.parent.mkdir(parents=True)
        self.ring.parent.mkdir(parents=True)
        self.log.write_text('pe_replay: 23 rows, state on command 2\npe_state: on command 2 at 0\n'
                            'pe_replay: done at command 25\n')
        self.ring.write_text(ring({}))

    def plan(self, text):
        self.path.write_text(text)
        rep = replay.parse(self.path)
        with contextlib.redirect_stdout(io.StringIO()):
            start, org, vel, rows = replay.plan(rep, argparse.Namespace(start=None, before=60, after=60))
        self.assertEqual((start, len(rows)), (2, 23))
        self.assertEqual(org[0], 1.001 if 'FTESURF-PREDCTX 1' in text or self.side.exists() else 0.)
        return rep, rows

    def grade(self, text):
        rep, rows = self.plan(text)
        return replay.grade(rep, self.root, 2, rows)[0]

    def test_http_equivalence_and_cli(self):
        ref, expected = self.plan(lobby())
        self.side.write_text(HTTP + BODY)
        rep, rows = self.plan(lobby('', '== http\n'))
        self.assertEqual(rows, expected)
        self.assertEqual(rep['acks'], ref['acks'])
        report = reports.load(self.side)
        self.assertEqual((report.delivery, report.issues), ('http', []))
        self.assertEqual((report.mark_seq, report.peak_seq, report.peak, report.ring_worst['seq']), (18, 20, 10.25, 3))
        self.assertEqual(rep['srv'][18]['pieces'], 2)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertTrue(triage.triage(self.path, 1, 2, 4))
        self.assertIn('worst: seq 20', out.getvalue())
        self.assertIn('first mark (lobby): seq 18', out.getvalue())
        self.assertIn('retained ring maximum: seq 3', out.getvalue())
        cmd = [sys.executable, '-IB', replay.__file__, str(self.path), '--plan', '--rigroot', str(self.root)]
        run = subprocess.run(cmd, check=True, text=True, capture_output=True)
        self.assertNotIn('CANNOT TELL', run.stdout)
        self.assertEqual(len((self.root / 'synthetic/replay.rpl').read_text().splitlines()), 25)
        for secret in (TOKEN, '0badf00d'):
            self.assertNotIn(secret, out.getvalue() + run.stdout + run.stderr + repr(report))

    def test_stale_malformed_or_missing_side_never_replaces_inline(self):
        for side in (HTTP.replace(TOKEN, '1' * 32), HTTP.replace('CLIENT 1', 'CLIENT 2'), HTTP + 'token invalid\n'):
            self.side.write_text(side + BODY.replace('seq 20', 'seq 99'))
            self.path.write_text(lobby())
            r = reports.load(self.path)
            self.assertEqual((r.delivery, r.peak_seq, len(r.rows)), ('inline', 20, 24))
            self.assertTrue(r.issues)
            self.assertEqual(self.grade(lobby()), 'NOT REPRODUCED')
            self.path.write_text(lobby('', '== http\n'))
            self.assertFalse(reports.load(self.path).rows)
        self.side.unlink()
        self.assertEqual(reports.load(self.path).delivery, 'missing')

    def test_fallback_and_conflict(self):
        self.side.write_text(HTTP + BODY)
        self.assertEqual(self.grade(lobby()), 'NOT REPRODUCED')
        self.side.write_text(HTTP + BODY.replace('seq 20', 'seq 21'))
        self.assertEqual(self.grade(lobby()), 'CANNOT TELL')
        self.assertIn('conflicting-client-bodies', reports.load(self.path).issues)

    def test_partial_delivery_is_diagnostic_only(self):
        for end in ('', '== abandoned disconnect after chunk 1 of 2\n', '== refused size\n'):
            self.assertEqual(self.grade(lobby(end=end)), 'CANNOT TELL')
        self.side.write_text(HTTP + BODY)
        self.assertEqual(self.grade(lobby('', '== abandoned timeout\n')), 'CANNOT TELL')
        self.assertIn('http-without-confirmation', reports.load(self.path).issues)

    def test_server_boundary_and_declared_schema(self):
        injected = '== server\nFTESURF-PREDSV 1\nmark seq 99 at 0\n' + server(99)
        r = reports.parse(lobby(BODY + injected))
        self.assertEqual((r.mark_seq, len(r.server_rows)), (18, 25))
        self.assertIn('unexpected-client-section', r.issues)
        r = reports.parse('FTESURF-PREDERR 1\n== client\n' + injected + BODY + '== end\n')
        self.assertFalse(r.server_rows)
        self.assertFalse(reports.parse(lobby().replace('PREDSV 1', 'PREDSV 2')).server_rows)
        self.assertFalse(reports.parse(lobby().replace('PREDRING 2', 'PREDRING 3')).rows)

    def test_no_grades_for_duplicate_missing_or_malformed_inputs(self):
        ack = '0 0 1 2 1.001 0 0 0 0 0 1 0\n'
        for old, new in [(ack, ack * 2), (native(17), native(16)), (server(5), server(4)),
                         (native(17), ''), (server(17), ''), ('rows 24', 'rows 25'),
                         ('at seq 20', 'at seq 21'), ('rows 25;', 'rows 24;'),
                         (server(18, 7, 8), server(18, 7, 9)), (native(17), native(17).replace(' 15 ', ' nan '))]:
            with self.subTest(old=old):
                self.assertIn(old, lobby())
                self.assertEqual(self.grade(lobby().replace(old, new)), 'CANNOT TELL')

    def test_split_preserves_first_impulse_and_blocks_both_verdicts(self):
        for imp in (192, 199, 200, 201, 255):
            rep, rows = self.plan(lobby(impulse=imp))
            self.assertEqual(rep['srv'][18]['impulse'], imp)
            self.assertIn('unreplayed-warp-state', replay.coverage(rep, rows))
            self.assertEqual(self.grade(lobby(impulse=imp)), 'CANNOT TELL')
        self.log.write_text(self.log.read_text() + 'prederr: seq 20 origin off by 10.25 (predicted 0)\n')
        self.ring.write_text(ring({20: 10.25}))
        self.assertEqual(self.grade(lobby()), 'REPRODUCED')
        self.assertEqual(self.grade(lobby(impulse=200)), 'CANNOT TELL')
        self.ring.write_text(ring({20: 10.25}).replace(native(17), ''))
        self.assertEqual(self.grade(lobby()), 'CANNOT TELL')

    def test_malformed_local_sibling_and_ack_ambiguity(self):
        self.path.write_text(ring({20: 10.25}))
        self.path.with_name('synthetic_ctx.txt').write_text('not a context\n')
        local = reports.load(self.path)
        self.assertEqual(len(local.rows), 24)
        self.assertIn('invalid-context-header', local.issues)
        self.assertEqual(self.grade(lobby().replace('names 0 ""', 'names 0 "" 0 ""')), 'CANNOT TELL')
        self.assertEqual(self.grade(lobby().replace('PREDCTX 1', 'PREDCTX 9')), 'CANNOT TELL')

    def test_log_and_ring_must_agree(self):
        self.ring.write_text(ring({20: 10.25}))
        self.assertEqual(self.grade(lobby()), 'CANNOT TELL')
        self.log.write_text(self.log.read_text() + 'prederr: seq 20 origin off by 10.25 (predicted 0)\n')
        self.ring.write_text(ring({}))
        self.assertEqual(self.grade(lobby()), 'CANNOT TELL')

    def test_replay_must_finish_and_cover_peak(self):
        self.assertEqual(self.grade(lobby()), 'NOT REPRODUCED')
        self.ring.write_text(ring({}).replace(native(20), '').replace('rows 24', 'rows 23'))
        self.assertEqual(self.grade(lobby()), 'CANNOT TELL')
        self.ring.write_text(ring({}))
        self.log.write_text(self.log.read_text().replace('done at command 25', 'done at command 24'))
        self.assertEqual(self.grade(lobby()), 'CANNOT TELL')


if __name__ == '__main__':
    unittest.main()
