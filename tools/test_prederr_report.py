"""Synthetic public-wire fixtures. No engine, network or player files."""
import argparse
import contextlib
import io
import math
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


def path(s):
    """The lobby body after command s: 300 u/s along x, 15 ms commands."""
    return (4.5 * s, 0., 0.)


def sv_line(s, org=None, vel=(300, 0, 0), msec=15, impulse=0):
    org = path(s) if org is None else org
    return '%.3f %.3f 1 %d %g %g 0 %.2f %.2f %.2f %.1f %.1f %.1f 3 1 %d\n' % (
        s * .015, s * .015, s, msec, msec, *org, *vel, impulse)


def note(s, pred, srv):
    return s, 'prederr 0 %d %.2f %.1f %.1f %.1f %.1f %.1f %.1f' % (s, math.dist(pred, srv), *pred, *srv)


def ring_line(s, pred, srv, t=None, msec=15):
    r = dict.fromkeys(reports.RING_V2_COLS, 0)
    r.update(t=s * .015 if t is None else t, seq=s, msec=msec, cmdvalid=1, predvalid=1, seedseq=s - 1)
    r.update(zip(('px', 'py', 'pz', 'sx', 'sy', 'sz'), (*pred, *srv)))
    return ' '.join('%.4f' % v if k == 't' else '%g' % v for k, v in r.items()) + '\n'


def made(mark=20, sv=None, notes=(), acks=(), ring='', ctx='', stalls=(), peak=None):
    """A lobby report: 40 lobby rows on `path` (sv overrides by seq), client notes/acks/ring as given."""
    sv = sv or {}
    peak = mark if peak is None else peak
    text = ('FTESURF-PREDERR 1\nmap synthetic\nutc 2000-01-01 00:00:00\nclient synthetic worst 40 seq %d\n' % peak
            + '== server\nFTESURF-PREDSV 1\nmark seq %d at 1.000; rows 40; sv_fps 72 sv_mintic 0 sv_maxtic 1\n' % mark
            + ''.join(sv_line(s, **sv.get(s, {})) for s in range(1, 41))
            + ''.join('stall %.3f %d ms\n' % st for st in stalls)
            + '== client\n== context\nFTESURF-PREDCTX 1\n' + ctx + 'map synthetic\nworst 40.00 at seq %d\n' % peak
            + ''.join('%.3f %d %s\n' % (s * .015, s, what) for s, what in notes)
            + '# acks: rt t ack sent org(3) vel(3) ground+2*pmtype namegen\n'
            + ''.join('%.4f %.3f %d %d %.3f %.3f %.3f %.3f %.3f %.3f 1 0\n' % (s * .015, s * .015, s, s + 2, *o, *v)
                      for s, o, v in acks)
            + ('== ring\nFTESURF-PREDRING 2\n# command_identity ack-seat-tag-v1\n' + ring if ring else '')
            + '== end\n')
    return reports.parse(text)


def warped(at, dest):
    """Lobby rows that warp to `dest` at command `at` and keep moving from there."""
    return {s: dict(org=(dest[0] + 4.5 * (s - at), dest[1], dest[2])) for s in range(at, 41)}


D, D2 = (9000., 3000., 500.), (9000., 3000., 2100.)


class Classes(unittest.TestCase):
    """One positive and one negative control per class; the negatives must fall elsewhere, mostly unknown."""

    def cls(self, report, where='mark'):
        return reports.classify(report)[where][1:]

    def test_velocity_clamp(self):
        sv = {19: dict(vel=(2000, -2000, 2000))}
        seed = [(19, path(19), (27206.25, -15756.375, 39022.375))]
        notes = [note(20, (path(20)[0] + 70, 0, 0), path(20))]
        self.assertEqual(self.cls(made(sv=sv, acks=seed, notes=notes))[0], 'velocity-clamp')
        sv = {19: dict(vel=(1500, -1800, 900))}     # seed above, but no axis sits at a held cap
        self.assertEqual(self.cls(made(sv=sv, acks=seed, notes=notes))[0], 'unknown')
        seed = [(19, path(19), (1999, -1990, 1500))]  # cap held, seed under it
        self.assertEqual(self.cls(made(sv={19: dict(vel=(2000, -2000, 2000))}, acks=seed, notes=notes))[0], 'unknown')

    def test_stale_snapshot(self):
        a, b = (0., 0., 0.), (1000., 500., 100.)
        sv = {s: dict(org=a if s < 18 else b, vel=(0, 0, 0), impulse=203 if s == 18 else 0) for s in range(1, 41)}
        cls, why = self.cls(made(sv=sv, notes=[note(20, b, a)]))
        self.assertEqual(cls, 'stale-snapshot')
        self.assertIn('3 command(s) earlier', why)
        cls, why = self.cls(made(sv=sv, notes=[note(20, b, (1000, 500, 0))]))
        self.assertEqual(cls, 'stale-snapshot')
        self.assertIn('current XY with the Z', why)
        cls, why = self.cls(made(sv=sv, notes=[note(20, b, (10, 10, 0))]))   # not an older body
        self.assertEqual(cls, 'unknown')
        self.assertIn('warp op 203 at seq 18', why)
        self.assertEqual(self.cls(made(sv=sv, notes=[note(20, (1100, 500, 100), a)]))[0], 'unknown')

    def test_teleport_early(self):
        sv = warped(21, D)
        self.assertEqual(self.cls(made(sv=sv, notes=[note(20, D, path(20))]))[0], 'teleport-early')
        off = (D[0] + 3, D[1], D[2])                 # 3 units from the lobby's next body: not its destination
        self.assertEqual(self.cls(made(sv=sv, notes=[note(20, off, path(20))]))[0], 'unknown')
        fired = [(20, 'trig #3 *7 kind 1 fired at seq 20')]   # its own fire note at 20 says early anyway
        self.assertEqual(self.cls(made(sv=sv, notes=fired + [note(20, off, path(20))]))[0], 'teleport-early')

    def test_teleport_late_and_server_only_warp(self):
        sv, mine = warped(20, D), note(20, path(20), D)
        late = made(sv=sv, notes=[(21, 'trig #3 *7 kind 1 fired at seq 21'), mine])
        self.assertEqual(self.cls(late)[0], 'teleport-late')
        tele = made(sv=sv, notes=[(21, 'tele seq 21 offset 0 first 18 slot 3 kind 1 why 1 flags 0'), mine])
        self.assertEqual(self.cls(tele)[0], 'teleport-late')
        push = made(sv=sv, notes=[(21, 'trig #3 *7 kind 2 fired at seq 21'), mine])   # a push, not a teleport
        cls, why = self.cls(push)
        self.assertEqual(cls, 'server-only-warp')
        self.assertNotIn('earlier lobby warp', why)
        refused = made(sv=sv, notes=[(21, 'tele seq 21 offset 0 first 18 slot 3 kind 1 why 5 flags 1'), mine])
        self.assertEqual(self.cls(refused)[0], 'server-only-warp')
        same = made(sv=sv, notes=[(20, 'trig #3 *7 kind 1 fired at seq 20'), mine])   # the client fired too
        self.assertEqual(self.cls(same)[0], 'unknown')
        sv[20]['impulse'] = 201                       # a warp op is the client's own prediction
        cls, why = self.cls(made(sv=sv, notes=[mine]))
        self.assertEqual(cls, 'unknown')
        self.assertIn('warp op 201', why)
        lost = made(sv=warped(20, D), notes=[note(20, (path(20)[0] + 900, 0, 0), D)])   # nowhere near the old body
        self.assertEqual(self.cls(lost)[0], 'unknown')

    def test_server_only_warp_through_skipped_acks(self):
        # the warp's own command was never compared: the first comparison after it is at 22
        sv = warped(20, D)
        self.assertEqual(self.cls(made(mark=22, sv=sv, notes=[note(22, path(22), sv[22]['org'])]))[0], 'server-only-warp')
        # an ack at 21 with no prederr note: the client agreed after the warp, so 22 is something else
        acks = [(21, sv[21]['org'], (300, 0, 0))]
        self.assertEqual(self.cls(made(mark=22, sv=sv, acks=acks, notes=[note(22, path(22), sv[22]['org'])]))[0], 'unknown')

    def test_filter_capacity(self):
        sv = warped(19, D)                  # first hop, which the client predicted
        sv.update(warped(20, D2))           # second hop, the lobby's alone
        hop = [(19, 'trig #3 *7 kind 1 fired at seq 19'), note(20, (D[0] + 4.5, D[1], D[2]), D2)]
        cls, why = self.cls(made(sv=sv, notes=hop, ctx='filters stored 128 excess 3 cap 128 coalesced 0\n'))
        self.assertEqual(cls, 'filter-capacity')
        self.assertIn('dropped 3 name filter', why)
        cls, why = self.cls(made(sv=sv, notes=hop, ctx='filters stored 108 excess 0 cap 128 coalesced 0\n'))
        self.assertEqual((cls, why.endswith('no filter excess')), ('server-only-warp', True))
        cls, why = self.cls(made(sv=sv, notes=hop))
        self.assertEqual(cls, 'server-only-warp')
        self.assertIn('filter capacity unknown (no filters line)', why)
        alone = made(sv=warped(20, D2), notes=[note(20, path(20), D2)], ctx='filters stored 128 excess 3 cap 128 coalesced 0\n')
        self.assertEqual(self.cls(alone)[0], 'server-only-warp')   # no chain: not this map's filtered hop

    def test_movement_hold_requires_both_acks_and_bound_seed(self):
        def sample(before=0, after=5):
            rep = made(ring='# rows 1 seat 0 now 1\n' + ring_line(20, (path(20)[0]+40, 0, 0), path(20)),
                       acks=[(s, path(s), (0, 0, 0)) for s in (19, 20)])
            self.assertFalse(rep.issues)
            rep.rows[0].update(predpm=before, pmtype=after)
            rep.acks[0]['gp'], rep.acks[1]['gp'] = before * 2 + 1, after * 2
            rep.server_rows = [row for row in rep.server_rows if row['seq'] != 20]
            return rep

        for before, after in ((0, 5), (5, 0)):
            cls, why = self.cls(sample(before, after))
            self.assertEqual(cls, 'movement-hold')
            self.assertIn('no lobby body', why)
            self.assertIn('not excused', why)
        for r in (sample(0, 0), sample(0, 1)):
            self.assertEqual(self.cls(r)[0], 'unknown')
        for change in (lambda r: r.acks.pop(0), lambda r: r.acks[1].update(gp=1),
                       lambda r: r.acks[1].update(ox=1000), lambda r: r.rows[0].update(seedseq=18),
                       lambda r: r.rows[0].update(cmdvalid=0), lambda r: r.rows[0].update(predvalid=0),
                       lambda r: setattr(r, 'binding', False)):
            r = sample()
            change(r)
            self.assertEqual(self.cls(r)[0], 'unknown')

    def test_frame_stall(self):
        off = note(20, (path(20)[0] + 40, 0, 0), path(20))
        cls, why = self.cls(made(notes=[off], stalls=[(20 * .015 - .1, 120)]))
        self.assertEqual(cls, 'frame-stall')
        self.assertIn('lobby frame stall 120 ms', why)
        cls, why = self.cls(made(notes=[off], sv={19: dict(msec=120)}))
        self.assertEqual(cls, 'frame-stall')
        self.assertIn('command 19 ran 120 ms', why)
        self.assertEqual(self.cls(made(notes=[off], stalls=[(20 * .015 + 1, 120)]))[0], 'unknown')   # 1 s after
        self.assertEqual(self.cls(made(notes=[off], sv={19: dict(msec=30)}))[0], 'unknown')

    def test_unknown_without_evidence(self):
        cls, why = self.cls(made())
        self.assertEqual(cls, 'unknown')
        self.assertIn('no prediction recorded for seq 20', why)
        r = made(notes=[note(20, (500, 0, 0), path(20))])
        r.server_rows.clear()
        self.assertEqual(self.cls(r), ('unknown', 'no lobby body row for seq 20'))
        c = reports.classify(made(notes=[note(25, D, path(25))], sv=warped(26, D), peak=25))
        self.assertEqual((c['at'], c['cls'], c['mark'][1]), (25, 'teleport-early', 'unknown'))   # mark unknown: the peak's


def errors_ring(errs, extra=''):
    rows = ''.join(ring_line(s, (path(s)[0] + errs.get(s, 0), 0, 0), path(s)) for s in range(10, 31))
    return '# rows 21 seat 0 now 1.0\n' + rows + extra


class Measures(unittest.TestCase):
    def test_agreement_and_repeated_snaps(self):
        m = reports.measures(made(ring=errors_ring({20: 40, 21: 20, 22: 9, 23: 2, 27: 12})))
        self.assertEqual(m['agree'][0], 3)
        self.assertAlmostEqual(m['agree'][1], 45, places=3)
        self.assertEqual((m['agree'][2], m['episodes'], m['window'][0]), (3, 2, 11))
        m = reports.measures(made(ring=errors_ring({20: 40, 21: 8})))   # 8 counts: the engine's own >= 8
        self.assertEqual((m['agree'][0], m['episodes']), (2, 1))
        m = reports.measures(made(ring=errors_ring({20: 40, 21: 7.9})))
        self.assertEqual((m['agree'][0], m['episodes']), (1, 1))

    def test_never_agreed_is_censored_not_invented(self):
        m = reports.measures(made(ring=errors_ring({s: 50 for s in range(20, 31)})))
        self.assertIsNone(m['agree'])
        self.assertEqual(m['agree_censored'][0], 10)
        self.assertEqual(m['episodes'], 1)

    def test_agreement_unknown_without_ring_or_mark_row(self):
        m = reports.measures(made(notes=[note(20, D, path(20))]))
        self.assertEqual((m['agree'], m['episodes'], m['agree_why']), (None, None, 'no ordered ring rows'))
        m = reports.measures(made(mark=35, ring=errors_ring({20: 40})))
        self.assertEqual(m['agree_why'], 'seq 35 is not in the ring')

    def test_visible_correction_only_from_detail_lines(self):
        details = '# 1 20 100 7 18 21 0.400000 12.500\n# 1 21 101 7 18 22 0.500000 30.250\n# 1 27 102 4 -1 -1 -1.000000 -1.000\n'
        m = reports.measures(made(ring=errors_ring({20: 40, 21: 20, 27: 12}, details)))
        self.assertEqual((m['visible_mark'], m['visible_peak'], m['visible_unknown']), (12.5, (30.25, 21), 1))
        m = reports.measures(made(ring=errors_ring({20: 40, 21: 20})))     # 40-unit error, no detail line
        self.assertIsNone(m['visible_mark'])
        self.assertIsNone(m['visible_peak'])
        self.assertIn('no `# 1` detail lines', m['visible_why'])
        m = reports.measures(made(ring=errors_ring({20: 40}, '# 1 20 100 7 -1 -1 -1.000000 -1.000\n')))
        self.assertEqual((m['visible_mark'], m['visible_why']), (None, 'the engine could not re-blend seq 20'))


class Extras(unittest.TestCase):
    def test_counters_filters_capture_parse_generically(self):
        ctx = ('capture 20000101_000000_synthetic_1_2 seat 0 mark 20 error 40.00 peak 20 error 40.00\n'
               'reporter P2462 fs_wop "1" expected 0 of 16\n'
               'filters stored 128 excess 2 cap 128 coalesced 4\n'
               'counters over 9 skipped 3 marks 2 dumps 2 local 0 valid 1 invalid 0 stored 1 failed 0 later 7\n')
        r = made(ctx=ctx)
        self.assertEqual(r.counters['over'], 9)
        self.assertEqual(r.counters['later'], 7)            # keys may grow
        self.assertEqual((r.filters['excess'], r.capture['mark'], r.soft_issues), (2, 20, []))
        r = made(ctx=ctx.replace('mark 20', 'mark 19'))
        self.assertIn('conflicting-capture-mark', r.soft_issues)

    def test_bad_optional_lines_are_soft_and_never_gate_replay(self):
        good = made(ring=errors_ring({20: 40}))
        for ctx, ring_extra, soft in [('counters over x marks 1\n', '', 'invalid-counters-line'),
                                      ('counters over 1 over 2\n', '', 'invalid-counters-line'),
                                      ('counters over 1\ncounters over 2\n', '', 'duplicate-counters-line'),
                                      ('filters stored 1 excess\n', '', 'invalid-filters-line'),
                                      ('', '# 1 20 x 7 1 1 0.5 3\n', 'invalid-detail-row'),
                                      ('', '# 1 15 100 7 1 1 0.5 3\n', 'detail-without-matching-row')]:
            with self.subTest(soft=soft):
                r = made(ctx=ctx, ring=errors_ring({20: 40}, ring_extra))
                self.assertIn(soft, r.soft_issues)
                self.assertEqual(r.issues, good.issues)
                self.assertIsNone(r.counters if 'counters' in soft else None)


if __name__ == '__main__':
    unittest.main()
