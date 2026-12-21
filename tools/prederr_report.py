"""Read public prediction diagnostics. A valid join is not an attestation.

Only the lobby prefix before the first == client can supply server rows.
Keep observations in file order (including repeated identities); replay has
stricter coverage requirements than descriptive triage.
"""
from dataclasses import dataclass, field
import math
from pathlib import Path
import re

RING_COLS = ('t seq px py pz sx sy sz pvx pvy pvz svx svy svz pground sground pmtype msec '
             'pitch yaw roll fwd side up buttons').split()
RING_V2_COLS = RING_COLS + 'cmdvalid predvalid predpm seedseq seedcarry phasehit parts ticks'.split()
SV_COLS = 't rt kind seq msec piece off ox oy oz vx vy vz movetype onground impulse'.split()
DETAIL_COLS = 'ack snapshot mask oldseed to frac distance'.split()   # P2455 `# 1` lines, -1 = unknown
ACK_COLS = 'rt t seq sent ox oy oz vx vy vz gp gen'.split()         # P1403 `# acks:` rows


def err(row):
    return math.dist([row['p' + a] for a in 'xyz'], [row['s' + a] for a in 'xyz'])


@dataclass
class Report:
    head: list[str] = field(default_factory=list, repr=False)
    ctx: list[str] = field(default_factory=list, repr=False)
    sv: list[str] = field(default_factory=list, repr=False)
    rows: list[dict[str, float]] = field(default_factory=list, repr=False)
    server_rows: list[dict[str, float]] = field(default_factory=list, repr=False)
    issues: list[str] = field(default_factory=list)
    delivery: str = 'legacy'
    map: str | None = None
    mark_seq: int | None = None
    peak_seq: int | None = None
    peak: float | None = None
    ring_version: int | None = None
    declared_rows: int | None = None
    binding: bool = False
    details: list[dict[str, float]] = field(default_factory=list, repr=False)
    acks: list[dict[str, float]] = field(default_factory=list, repr=False)
    capture: dict | None = None
    filters: dict | None = None
    counters: dict | None = None
    # Malformed optional diagnostics (details, capture, filters, counters): shown, never gate a replay.
    soft_issues: list[str] = field(default_factory=list)

    def issue(self, reason):
        if reason not in self.issues:
            self.issues.append(reason)

    def soft(self, reason):
        if reason not in self.soft_issues:
            self.soft_issues.append(reason)

    @property
    def ring_worst(self):
        return max(self.rows, key=err, default=None)


def numbers(line, cols):
    fields = line.split()
    if len(fields) != len(cols):
        return None
    try:
        row = dict(zip(cols, map(float, fields)))
    except ValueError:
        return None
    if not all(math.isfinite(v) and abs(v) <= 3.403e38 for v in row.values()):
        return None
    return row


def _read(path):
    # splitlines() and universal newlines also treat embedded controls as
    # boundaries; the two writers use LF (or CRLF on Windows).
    return path.read_bytes().decode('utf-8', 'replace').replace('\r\n', '\n')


def _http(report, head, side):
    tokens = [s for s in head if s.startswith('token ')]
    lines = side.split('\n', 4)
    if (len(lines) != 5 or lines[0] != 'FTESURF-PREDERR-CLIENT 1'
            or not re.fullmatch('token [0-9a-f]{32}', lines[1])
            or not re.fullmatch('source [0-9a-f]{8}', lines[2])
            or not re.fullmatch(r'received \d{4}-\d\d-\d\d \d\d:\d\d:\d\d', lines[3])
            or not lines[4].startswith(('== context\n', '== ring\n')) or '\0' in side):
        report.issue('invalid-http-header')
    elif tokens != [lines[1]]:
        report.issue('http-token-mismatch')
    else:
        if not side.endswith('\n'):
            report.issue('unterminated-http-body')
        return lines[4].rstrip('\n').split('\n')
    return None


def _lobby(report, lines, side):
    if '== client' not in lines:
        report.delivery = 'incomplete'
        report.issue('missing-client-boundary')
        return [], []
    cut = lines.index('== client')
    prefix, body = lines[:cut], lines[cut + 1:]
    sv = next((i for i, s in enumerate(prefix) if s.startswith('==')), len(prefix))
    head = prefix[:sv]
    if sv < len(prefix):
        if (prefix[sv] == '== server' or prefix[sv].startswith('== server none ')) and not any(
                s.startswith('==') for s in prefix[sv + 1:]):
            report.sv = prefix[sv:]
        else:
            report.issue('invalid-server-boundary')
    # Only the last line is the lobby's completion marker. A successful HTTP
    # write can race a fallback upload or outlive the connection.
    marker = re.fullmatch(r'== (end|http|abandoned|refused)(?: .*)?', body[-1]) if body else None
    if marker and (marker[1] in ('abandoned', 'refused') or body[-1] in ('== end', '== http')):
        body.pop()
        report.delivery = 'inline' if marker[1] == 'end' else marker[1]
    else:
        report.delivery = 'incomplete'
    if report.delivery not in ('inline', 'http'):
        report.issue('upload-' + report.delivery)
    http = _http(report, head, side) if side is not None else None
    if report.delivery == 'http':
        if body:
            report.issue('unexpected-inline-data')
        if http is None:
            report.delivery = 'missing'
            report.issue('missing-http-body')
        body = http or []
    elif http is not None:
        if report.delivery == 'inline':
            if body != http:
                report.issue('conflicting-client-bodies')
        else:
            report.issue('http-without-confirmation')
            body = http
    return head, body


def _server(report, legacy):
    sv = report.sv
    if not sv:
        return
    if sv[0] != '== server':
        if len(sv) > 1:
            report.issue('unexpected-server-data')
        return
    if not legacy and sv[1:2] != ['FTESURF-PREDSV 1']:
        report.issue('unsupported-server-schema')
        report.sv = []
        return
    expected = None
    seen = set()
    for s in sv[1 if legacy else 2:]:
        if s.startswith('mark '):
            m = re.fullmatch(r'mark seq (\d{1,10}) at [\d.]+(?:; rows (\d{1,6});.*)?', s)
            if not m or report.mark_seq is not None:
                report.issue('invalid-server-mark')
            else:
                report.mark_seq = int(m[1])
                expected = int(m[2]) if m[2] else None
        elif s and not s.startswith(('#', 'packet stalls ', 'stall ')):
            row = numbers(s, SV_COLS)
            if (not row or row['kind'] not in (0, 1, 2) or not row['seq'].is_integer()
                    or not 0 <= row['seq'] <= 4294967295 or not row['impulse'].is_integer()
                    or not 0 <= row['impulse'] <= 255):
                report.issue('invalid-server-row')
                continue
            key = row['seq'], row['off']
            if row['kind'] and key in seen:
                report.issue('duplicate-server-piece')
            if row['kind']:
                seen.add(key)
            report.server_rows.append(row)
    if expected is not None and expected != len(report.server_rows):
        report.issue('server-row-count')
    if not legacy and expected is None:
        report.issue('missing-server-count')


def _ring(report, ring):
    if not ring:
        report.issue('missing-ring')
        return
    m = re.fullmatch(r'FTESURF-PREDRING (\d{1,6})', ring[0])
    v = report.ring_version = int(m[1]) if m else 0
    if v not in (1, 2):
        report.head.append('unsupported ring schema %d' % v)
        report.issue('unsupported-ring-schema')
        return
    report.head.append(ring[0])
    cols = RING_COLS if v == 1 else RING_V2_COLS
    expected = None
    seen = set()
    for line in ring[1:]:
        if line.startswith('# rows'):
            m = re.match(r'# rows (\d{1,6})(?: |$)', line)
            if not m or expected is not None:
                report.issue('invalid-ring-count')
            else:
                expected = int(m[1])
        elif line.startswith(('# engine ', '# command_identity ')):
            if line.startswith('# command_identity '):
                if report.rows or any(s.startswith('# command_identity ') for s in report.head):
                    report.issue('invalid-command-identity')
                report.binding = line == '# command_identity ack-seat-tag-v1'
            report.head.append(line)
        elif line.startswith('# 1 '):
            d = numbers(line[4:], DETAIL_COLS)
            if (not d or not all(d[k].is_integer() for k in DETAIL_COLS[:5]) or d['ack'] < 1
                    or min(d[k] for k in DETAIL_COLS[1:5]) < -1 or d['mask'] > 15
                    or (d['distance'] < 0 and d['distance'] != -1)):
                report.soft('invalid-detail-row')
            else:
                report.details.append(d)
        elif line and not line.startswith('#'):
            row = numbers(line, cols)
            if (not row or not row['seq'].is_integer() or not 0 <= row['seq'] <= 4294967295
                    or not row['buttons'].is_integer() or not 0 <= row['buttons'] <= 4294967295
                    or any(row.get(k, 0) not in (0, 1) for k in ('cmdvalid', 'predvalid', 'phasehit'))):
                report.issue('invalid-ring-row')
                continue
            if row['seq'] in seen:
                report.issue('duplicate-ring-seq')
            elif report.rows and row['seq'] < report.rows[-1]['seq']:
                report.issue('unordered-ring-seq')
            seen.add(row['seq'])
            report.rows.append(row)
    report.declared_rows = expected
    if 'invalid-command-identity' in report.issues:
        report.binding = False
    if expected is None and v == 2 and report.delivery in ('inline', 'http'):
        report.issue('missing-ring-count')
    elif expected is not None and expected != len(report.rows):
        report.issue('ring-row-count')
    if not report.rows:
        report.issue('empty-ring')
    # cl_pred.c makes a detail only with its own ring row, at error >= 8 (rows print to 0.01).
    errs = {}
    for r in report.rows:
        errs.setdefault(r['seq'], err(r))
    acks = [d['ack'] for d in report.details]
    if len(set(acks)) != len(acks):
        report.soft('duplicate-detail-ack')
    if any(a not in errs or errs[a] < AGREE - .05 for a in acks):
        report.soft('detail-without-matching-row')


def _pairs(report, line, name):
    """`<name> key value ...`: keys may grow (P2462 counters); a bad line yields None, never a guess."""
    f = line.split()[1:]
    keys, values = f[0::2], f[1::2]
    if (not f or len(keys) != len(values) or len(set(keys)) != len(keys)
            or not all(re.fullmatch(r'[a-z][a-z0-9_]{0,31}', k) for k in keys)
            or not all(re.fullmatch(r'\d{1,12}(?:\.\d{1,6})?', v) for v in values)):
        report.soft('invalid-%s-line' % name)
        return None
    return {k: float(v) for k, v in zip(keys, values)}


def _context_extras(report):
    """P2455/P2462 context lines and P1403 ack rows, for the descriptive measures only."""
    acks = False
    seen = set()
    for line in report.ctx:
        if line.startswith('# acks:'):
            acks = True
        elif acks:
            if line and not line.startswith('#'):
                cols = ACK_COLS if len(line.split()) == len(ACK_COLS) else ACK_COLS[:-1]
                row = numbers(line, cols)
                if row and row['seq'].is_integer():
                    report.acks.append(row)
        elif line.startswith(('capture ', 'filters ', 'counters ')):
            name = line.split(' ', 1)[0]
            if name in seen:
                report.soft('duplicate-%s-line' % name)
                setattr(report, name, None)
                continue
            seen.add(name)
            if name == 'capture':
                m = re.fullmatch(r'capture \S{1,64} seat (\d) mark (\d{1,10}) error (\d{1,9}(?:\.\d+)?) '
                                 r'peak (\d{1,10}) error (\d{1,9}(?:\.\d+)?)', line)
                if not m:
                    report.soft('invalid-capture-line')
                    continue
                report.capture = dict(seat=int(m[1]), mark=int(m[2]), first=float(m[3]),
                                      peak=int(m[4]), peak_error=float(m[5]))
            else:
                setattr(report, name, _pairs(report, line, name))
    if report.capture and report.mark_seq is not None and report.capture['mark'] != report.mark_seq:
        report.soft('conflicting-capture-mark')


def _metadata(report, head, lobby):
    report.head.extend(s for s in head if s.startswith(('map ', 'utc ', 'client ')))
    for prefix, lines in [('client ', head), ('worst ', report.ctx)]:
        maps = [s[4:] for s in lines if s.startswith('map ')]
        if maps:
            if len(maps) != 1 or (report.map and report.map != maps[0]):
                report.issue('conflicting-map')
            elif not lobby or lines is head:
                report.map = maps[0]
        peaks = [s for s in lines if s.startswith(prefix)]
        if not peaks:
            if lobby and lines is head:
                report.issue('missing-lobby-peak')
            elif lobby and lines:
                report.issue('missing-context-peak')
            continue
        pattern = r'client \S+ worst ' if lines is head else r'worst '
        m = re.fullmatch(pattern + r'(\d{1,12}(?:\.\d+)?) (?:at )?seq (\d{1,10})', peaks[0])
        if not m or len(peaks) > 1:
            report.issue('invalid-peak')
            continue
        peak, seq = float(m[1]), int(m[2])
        # Lobby begin rounds to units; context has hundredths.
        if report.peak_seq is not None and (seq != report.peak_seq or abs(peak - report.peak) > .51):
            report.issue('conflicting-peak')
        else:
            report.peak, report.peak_seq = peak, seq


def parse(text, side=None):
    report = Report()
    lines = text.replace('\r\n', '\n').rstrip('\n').split('\n')
    lobby = lines[0] == 'FTESURF-PREDERR 1'
    legacy = lines[0] == 'FTESURF-PREDREPORT 1'
    if lobby:
        head, body = _lobby(report, lines, side)
        if not text.endswith('\n'):
            report.issue('unterminated-lobby-file')
    elif legacy or lines[0] in ('== context', '== ring'):
        head, body = [], lines
    elif lines[0].startswith(('FTESURF-PREDRING ', 'FTESURF-PREDCTX ')):
        report.delivery = 'local'
        head, body = [], [('== ring' if lines[0].startswith('FTESURF-PREDRING ') else '== context'), *lines]
    else:
        report.issue('unsupported-report-schema')
        return report
    ring = []
    part = head if legacy else None
    sections = set()
    for s in body:
        if s.startswith('=='):
            if s == '== context' and not sections:
                part = report.ctx
            elif s == '== ring' and s not in sections:
                part = ring
            elif legacy and s == '== server' and s not in sections:
                report.sv.append(s)
                part = report.sv
            elif legacy and s == '== end':
                break
            else:
                report.issue('unexpected-client-section')
                part = None
            sections.add(s)
        elif part is not None:
            part.append(s)
        elif s:
            report.issue('unexpected-client-data')
    if '== context' in sections and (not report.ctx or not re.fullmatch(r'FTESURF-PREDCTX [1-9]\d*', report.ctx[0])):
        report.issue('invalid-context-header')
        report.ctx.clear()
    if lobby and not report.ctx:
        report.issue('missing-context')
    elif lobby and report.ctx[0] != 'FTESURF-PREDCTX 1':
        report.issue('unsupported-context-schema')
        report.ctx.clear()
    _metadata(report, head, lobby)
    _server(report, legacy)
    _ring(report, ring)
    _context_extras(report)
    if report.peak_seq is not None and report.rows:
        named = [r for r in report.rows if r['seq'] == report.peak_seq]
        if len(named) != 1:
            report.issue('missing-or-ambiguous-peak')
        elif abs(err(named[0]) - report.peak) > .53:  # whole-unit header + rounded origins
            report.issue('unmatched-reported-peak')
    return report


def load(path, side_dir=None):
    """side_dir: where reportd keeps the <stem>.client halves, when not beside the lobby file."""
    path = Path(path)
    if path.suffix == '.client' and path.with_suffix('.txt').is_file():
        path = path.with_suffix('.txt')
    text = _read(path)
    if text.startswith('FTESURF-PREDERR 1\n'):
        side = (Path(side_dir) / path.name if side_dir else path).with_suffix('.client')
        return parse(text, _read(side) if side.is_file() else None)
    if text.startswith('FTESURF-PREDRING '):
        ctx = path.with_name(path.stem + '_ctx.txt')
        if ctx.is_file():
            context = _read(ctx)
            if not context.startswith('FTESURF-PREDCTX '):
                report = parse(text)
                report.issue('invalid-context-header')
                return report
            text = context.rstrip('\n') + '\n== ring\n' + text
    elif text.startswith('FTESURF-PREDCTX ') and path.stem.endswith('_ctx'):
        ring = path.with_name(path.stem[:-4] + '.txt')
        if ring.is_file():
            text = text.rstrip('\n') + '\n== ring\n' + _read(ring)
    return parse(text)


# What the player saw and the likely cause (P2462). Descriptive only: never gates a replay.
AGREE = 8.0         # units: cl_pred.c CL_PredictionDetail writes `# 1` only at error >= 8; replay's REPRODUCED is 8+
EXACT = .15         # one sent value printed twice (prederr notes 0.1, ring/lobby rows 0.01, acks 0.001)
MATCH = 1.0         # a prediction that agrees with a lobby body
WARP = 32.0         # a disagreement of a hull width or more
JUMP = 32.0         # lobby displacement in one command beyond speed * msec: a warp. 264,529 lobby steps (Nov-Dec
                    # reports): 123 at 16-32, 10 at 32-48, 23 at 48-64; surf_lt_unicorn's 97-unit hop is 61
STALL_MS = 50.0     # a command this long, and 3x the window's median
STALL_GAP = .1      # s: no comparison, or no lobby command arrival, for this long
TELE_KINDS = (1, 5) # cl_triggers.qc TG_TELE, TG_RELTELE
UNKNOWN = 'unknown'
# Precedence, most exact signature first; frame-stall is an association, so it comes last.
CLASSES = ('velocity-clamp', 'stale-snapshot', 'teleport-early', 'teleport-late', 'filter-capacity',
           'server-only-warp', 'movement-hold', 'frame-stall', UNKNOWN)
_NUM = r'(-?\d{1,9}(?:\.\d{1,6})?)'


def _unique(pairs):
    """seq -> value; a seq seen with two different values reads as absent."""
    out, bad = {}, set()
    for k, v in pairs:
        if k in out and out[k] != v:
            bad.add(k)
        out.setdefault(k, v)
    for k in bad:
        del out[k]
    return out


def _median(values):
    values = sorted(values)
    return values[len(values) // 2] if values else 0.


def _speed(v):
    return math.hypot(*v)


def first_mark(report):
    """The comparison that opened the capture: the lobby's frozen mark, else the client's capture line."""
    if report.mark_seq is not None:
        return report.mark_seq
    return report.capture['mark'] if report.capture else None


class Evidence:
    """Per-command lookups over one report: client prediction (ring row, else its prederr note), what the
    client compared it with (ring, else ack row, else note) and the lobby's body after the command."""

    def __init__(self, report):
        self.report = report
        seat = report.capture['seat'] if report.capture else 0
        ordered = 'duplicate-ring-seq' not in report.issues and 'unordered-ring-seq' not in report.issues
        self.rows = report.rows if ordered else []
        self.ring = _unique((int(r['seq']), r) for r in self.rows)
        self.acks = _unique((int(a['seq']), a) for a in report.acks)
        notes, self.fired = [], set()
        for line in report.ctx:
            if line.startswith('# acks:'):
                break
            m = re.fullmatch(r'\d{1,9}\.\d{3} \d{1,10} (.{1,250})', line)
            what = m[1] if m else ''
            m = re.fullmatch(r'prederr (\d) (\d{1,10}) ' + ' '.join([_NUM] * 7), what)
            if m and int(m[1]) == seat:
                v = tuple(map(float, m.groups()[2:]))
                notes.append((int(m[2]), (v[1:4], v[4:7])))
            # PE_TrigFired (enter-only) and P2455 TG_TeleNote why 1: the client's own teleport, as first predicted
            m = re.fullmatch(r'trig #\d{1,4} \S{1,16} kind (\d) fired at seq (\d{1,10})', what)
            if m and int(m[1]) in TELE_KINDS:
                self.fired.add(int(m[2]))
            m = re.fullmatch(r'tele seq (\d{1,10}) offset \S+ first \d+ slot \d+ kind (\d) why 1 flags \d+', what)
            if m and int(m[2]) in TELE_KINDS:
                self.fired.add(int(m[1]))
        self.notes = _unique(notes)
        self.sv, bad, last = {}, set(), None
        for r in report.server_rows:
            s = int(r['seq'])
            if r['kind']:
                if s in self.sv and last != s:
                    bad.add(s)              # a command's parts are adjacent; a repeat later is ambiguous
                cmd = self.sv.setdefault(s, dict(msec=r['msec'], impulse=r['impulse'], t=r['t'], rt=r['rt']))
                cmd.update(org=(r['ox'], r['oy'], r['oz']), vel=(r['vx'], r['vy'], r['vz']))   # after its last part
            last = s if r['kind'] else None
        for s in bad:
            del self.sv[s]
        self.stalls = []
        for line in report.sv:
            m = re.fullmatch(r'stall (\d{1,9}\.\d{3}) (\d{1,6}) ms', line)
            if m:
                self.stalls.append((float(m[1]), float(m[2])))

    def pred(self, s):
        r = self.ring.get(s)
        if r:
            return (r['px'], r['py'], r['pz'])
        return self.notes[s][0] if s in self.notes else None

    def recv(self, s):
        r, a = self.ring.get(s), self.acks.get(s)
        if r:
            return (r['sx'], r['sy'], r['sz'])
        if a:
            return (a['ox'], a['oy'], a['oz'])
        return self.notes[s][1] if s in self.notes else None

    def body(self, s):
        return self.sv[s]['org'] if s in self.sv else None

    def hold(self, s):
        """Bound prediction crossed PM_NORMAL <-> PM_NONE, not necessarily a benign correction."""
        row = self.ring.get(s)
        if (not self.report.binding or self.report.issues or not row or not row.get('cmdvalid')
                or not row['predvalid'] or row['seedseq'] != s - 1 or err(row) < AGREE):
            return None
        before, after = row['predpm'], row['pmtype']
        if (before, after) not in ((0, 5), (5, 0)):
            return None
        # The context packs ground + 2*pmtype. Require both exact acks,
        # including the position the native comparison actually received.
        a, b = self.acks.get(s - 1), self.acks.get(s)
        if (not a or not b or a['gp'] not in (2*before, 2*before+1)
                or b['gp'] not in (2*after, 2*after+1)
                or math.dist((b['ox'], b['oy'], b['oz']), self.recv(s)) > EXACT):
            return None
        direction = 'PM_NORMAL -> PM_NONE' if after == 5 else 'PM_NONE -> PM_NORMAL'
        return '%s between acks %d and %d; cause unknown, not excused' % (direction, s - 1, s)

    def jump(self, s):
        """Lobby displacement over command s beyond what its speed covers; None without both bodies."""
        a, b = self.sv.get(s - 1), self.sv.get(s)
        if not a or not b:
            return None
        return math.dist(a['org'], b['org']) - max(_speed(a['vel']), _speed(b['vel'])) * b['msec'] / 1000

    def warp_op(self, s):
        return next(((k, int(self.sv[k]['impulse'])) for k in range(s - 3, s + 2)
                     if k in self.sv and self.sv[k]['impulse'] >= 192), None)

    # Each predicate below returns a reason or None. p = prediction, b = lobby body, both at seq s.
    def clamp(self, s, p, b):
        """GoldSrc/AG: the seed (ack s-1) is over the lobby's per-axis cap on an axis where the lobby's
        sample at s-1 holds exactly that cap (on another axis too, or again at s)."""
        seed, cmd, nxt = self.acks.get(s - 1), self.sv.get(s - 1), self.sv.get(s)
        if not seed or not cmd:
            return None
        sv = cmd['vel']
        for i, axis in enumerate('xyz'):
            a, c = seed['v' + axis], sv[i]
            if abs(c) < 1000 or a * c <= 0 or abs(a) <= abs(c) + 1:
                continue
            if (any(j != i and abs(abs(sv[j]) - abs(c)) <= .05 for j in range(3))
                    or (nxt and abs(abs(nxt['vel'][i]) - abs(c)) <= .05)):
                return ('seed (ack %d) velocity %s %.1f, lobby %.1f at that command, held at %.0f: '
                        'a per-axis cap the seed was not clamped to' % (s - 1, axis, a, c, abs(c)))
        return None

    def stale(self, s, p, b):
        """Prediction = the lobby body, while what the client compared it with is an older body (or current XY
        with an older Z) 32+ units away. Not required, but where it was seen: just after a reset or load."""
        rv = self.recv(s)
        if rv is None or math.dist(p, b) >= MATCH or math.dist(rv, b) < WARP:
            return None
        for j in range(1, 11):
            old = self.body(s - j)
            if old and math.dist(rv, old) < EXACT:
                return ('compared against the lobby body of %d command(s) earlier (%.0f units off); '
                        'prediction %.2f from the current body' % (j, math.dist(rv, b), math.dist(p, b)))
        if math.dist(rv[:2], b[:2]) < EXACT:
            for j in range(1, 11):
                old = self.body(s - j)
                if old and abs(rv[2] - old[2]) < EXACT:
                    return ('compared against current XY with the Z of %d command(s) earlier (%.0f units off); '
                            'prediction %.2f from the current body' % (j, math.dist(rv, b), math.dist(p, b)))
        return None

    def early(self, s, p, b):
        """surf_lodypreview-style: the client's position is where the lobby warps to one command later."""
        nb, j1 = self.body(s + 1), self.jump(s + 1)
        if math.dist(p, b) < WARP or nb is None or j1 is None or j1 <= JUMP or self.warp_op(s + 1):
            return None
        if math.dist(p, nb) < MATCH:
            return ('prediction is the lobby body of seq %d (%.2f units), after its %.0f-unit warp there'
                    % (s + 1, math.dist(p, nb), j1))
        if s in self.fired and s + 1 not in self.fired and not (self.jump(s) or 0) > JUMP:
            return 'client teleport fired at seq %d; the lobby warped %.0f units at %d' % (s, j1, s + 1)
        return None

    def late(self, s, p, b):
        """The lobby warps at s, the client's own teleport fires at s+1. Later comparisons are re-predicted
        from the warped seed, so only the client's fire note (trig/tele) can show its original timing."""
        j0 = self.jump(s)
        if math.dist(p, b) < WARP or j0 is None or j0 <= JUMP or self.warp_op(s):
            return None
        if s + 1 in self.fired and s not in self.fired:
            return 'the lobby warped %.0f units at seq %d; client teleport fired at seq %d' % (j0, s, s + 1)
        return None

    def server_only(self, s, p, b):
        """The lobby's latest warp w in s-3..s (acks can skip the warp's own command), no client teleport
        fired at w-1..w+1 that another lobby warp does not explain, and the prediction at s still within
        reach of the lobby's body before w. Returns (reason, commands back to an earlier lobby warp)."""
        if math.dist(p, b) < WARP or self.warp_op(s):
            return None
        w = next((k for k in range(s, s - 4, -1) if (self.jump(k) or 0) > JUMP), None)
        if w is None or self.warp_op(w):
            return None
        if any(k in self.fired and (k == w or not (self.jump(k) or 0) > JUMP) for k in (w - 1, w, w + 1)):
            return None
        # An agreeing comparison after the warp means the client had it. Without a ring, an ack with no
        # prederr note (cl_prederror 4 prints every larger one; coalescing can hide one) counts as agreement.
        for k in range(w, s):
            if (err(self.ring[k]) < AGREE if k in self.ring else (not self.ring and k in self.acks and k not in self.notes)):
                return None
        prev = self.sv[w - 1]
        ms = [self.sv[k]['msec'] for k in range(w, s + 1) if k in self.sv]
        if len(ms) != s - w + 1 or math.dist(p, prev['org']) > _speed(prev['vel']) * sum(ms) / 1000 + WARP:
            return None
        chain = next((k for k in (1, 2, 3) if (self.jump(w - k) or 0) > JUMP), None)
        why = 'the lobby warped %.0f units at seq %d; the client kept moving (no client teleport)' % (self.jump(w), w)
        if chain:
            why += ', %d command(s) after an earlier lobby warp' % chain
        return why, chain

    def stall(self, s):
        """A long command, a gap in the lobby's command arrivals or in the client's comparisons, or a
        lobby frame stall, at or just before s. Association only."""
        found = []
        med = _median(c['msec'] for c in self.sv.values())
        for k in (s - 2, s - 1, s):
            c, pc = self.sv.get(k), self.sv.get(k - 1)
            if c and c['msec'] >= max(STALL_MS, 3 * med):
                found.append('command %d ran %.0f ms (median %.0f)' % (k, c['msec'], med))
            if c and pc and c['rt'] - pc['rt'] >= STALL_GAP:
                found.append('lobby received command %d %.0f ms after %d' % (k, 1000 * (c['rt'] - pc['rt']), k - 1))
        if s in self.sv:
            t = self.sv[s]['t']
            found += ['lobby frame stall %.0f ms %.2f s before it' % (ms, t - at)
                      for at, ms in self.stalls if t - .3 <= at <= t + .05]
        rows = self.rows
        i = next((i for i, r in enumerate(rows) if r['seq'] == s), None)
        if i is not None:
            usual = _median(rows[k]['t'] - rows[k - 1]['t'] for k in range(1, len(rows)))
            gap = rows[i]['t'] - rows[i - 1]['t'] if i else 0
            if gap >= max(STALL_GAP, 3 * usual):
                found.append('no client comparison for %.0f ms before it (usual %.0f)' % (1000 * gap, 1000 * usual))
            ms = _median(r['msec'] for r in rows if r.get('cmdvalid', 1) and r['msec'] > 0)
            found += ['client command %d was %.0f ms (median %.0f)' % (r['seq'], r['msec'], ms)
                      for r in rows[max(0, i - 2):i + 1]
                      if r.get('cmdvalid', 1) and r['msec'] >= max(STALL_MS, 3 * ms)]
        return '; '.join(found) or None


def classify_at(ev, s):
    """(class, reason) for the comparison at command s; see CLASSES for the order."""
    p, b = ev.pred(s), ev.body(s)
    if p is None:
        return UNKNOWN, 'no prediction recorded for seq %d (no ring row or prederr note)' % s
    if b is None:
        why = ev.hold(s)
        absent = 'no lobby body row for seq %d' % s
        return ('movement-hold', why + '; ' + absent) if why else (UNKNOWN, absent)
    for cls, test in (('velocity-clamp', ev.clamp), ('stale-snapshot', ev.stale),
                      ('teleport-early', ev.early), ('teleport-late', ev.late)):
        why = test(s, p, b)
        if why:
            return cls, why
    only = ev.server_only(s, p, b)
    if only:
        why, chain = only
        excess = (ev.report.filters or {}).get('excess')
        if chain and excess:
            return 'filter-capacity', why + '; the client table dropped %d name filter(s), so filtered triggers are the lobby\'s' % excess
        if chain:
            why += ('; filter capacity unknown (no filters line)' if excess is None else '; no filter excess')
        return 'server-only-warp', why
    why = ev.hold(s)
    if why:
        return 'movement-hold', why
    why = ev.stall(s)
    if why:
        return 'frame-stall', why
    facts = ['prediction %.1f units from the lobby body' % math.dist(p, b)]
    rv = ev.recv(s)
    if rv is not None:
        facts.append('compared value %.1f from it' % math.dist(rv, b))
    op = ev.warp_op(s)
    if op:
        facts.append('warp op %d at seq %d' % (op[1], op[0]))
    if (ev.jump(s) or 0) > JUMP:
        facts.append('lobby warp at this command')
    return UNKNOWN, '; '.join(facts)


def classify(report):
    """The report's class: its first mark's, unless that is unknown and the peak's is not."""
    ev = Evidence(report)
    out = {}
    for name, s in (('mark', first_mark(report)), ('peak', report.peak_seq)):
        out[name] = (s,) + (classify_at(ev, s) if s is not None else (UNKNOWN, 'not named by the report'))
    use = out['mark'] if out['mark'][1] != UNKNOWN or out['peak'][1] == UNKNOWN else out['peak']
    return dict(at=use[0], cls=use[1], reason=use[2], mark=out['mark'], peak=out['peak'])


def measures(report):
    """Player-facing numbers from the first mark on (else the peak); None = unknown, with *_why saying why.
    visible: the engine's own re-blend distance (`# 1`), never inferred from a coordinate difference.
    agree: (commands, client ms from ring t, comparisons at/above AGREE) to the first ring comparison under
    AGREE; agree_censored: (commands, ms, comparisons) of a ring that ends still in disagreement.
    episodes: separate runs at/above AGREE from the mark to the ring's end; 2+ is a repeated snap."""
    start = first_mark(report)
    if start is None:
        start = report.peak_seq
    m = dict(start=start, visible_mark=None, visible_peak=None, visible_unknown=0, visible_why=None,
             agree=None, agree_censored=None, agree_why=None, episodes=None, window=None)
    if start is None:
        m['visible_why'] = m['agree_why'] = 'no mark or peak named'
        return m
    if not report.details:
        m['visible_why'] = 'no `# 1` detail lines; reports before P2455 have none'
    else:
        details = _unique((int(d['ack']), d) for d in report.details)
        at = details.get(start)
        later = [d for a, d in details.items() if a >= start]
        known = [d for d in later if d['distance'] >= 0]
        m['visible_unknown'] = len(later) - len(known)
        if at and at['distance'] >= 0:
            m['visible_mark'] = at['distance']
        else:
            m['visible_why'] = 'the engine could not re-blend seq %d' % start if at else 'no detail line for seq %d' % start
        if known:
            top = max(known, key=lambda d: d['distance'])
            m['visible_peak'] = (top['distance'], int(top['ack']))
    rows = Evidence(report).rows
    i0 = [i for i, r in enumerate(rows) if r['seq'] == start]
    if len(i0) != 1:
        m['agree_why'] = 'no ordered ring rows' if not rows else 'seq %d is not in the ring' % start
        return m
    tail = rows[i0[0]:]
    bad = [err(r) >= AGREE for r in tail]
    m['window'] = (len(tail), 1000 * (tail[-1]['t'] - tail[0]['t']))
    m['episodes'] = sum(1 for k, x in enumerate(bad) if x and (k == 0 or not bad[k - 1]))
    j = next((k for k, x in enumerate(bad) if not x), None)
    if j is None:
        m['agree_censored'] = (int(tail[-1]['seq'] - start), m['window'][1], len(tail))
    else:
        m['agree'] = (int(tail[j]['seq'] - start), 1000 * (tail[j]['t'] - tail[0]['t']), j)
    return m
