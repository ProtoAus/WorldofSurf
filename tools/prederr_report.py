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

    def issue(self, reason):
        if reason not in self.issues:
            self.issues.append(reason)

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
    if report.peak_seq is not None and report.rows:
        named = [r for r in report.rows if r['seq'] == report.peak_seq]
        if len(named) != 1:
            report.issue('missing-or-ambiguous-peak')
        elif abs(err(named[0]) - report.peak) > .53:  # whole-unit header + rounded origins
            report.issue('unmatched-reported-peak')
    return report


def load(path):
    path = Path(path)
    if path.suffix == '.client' and path.with_suffix('.txt').is_file():
        path = path.with_suffix('.txt')
    text = _read(path)
    if text.startswith('FTESURF-PREDERR 1\n'):
        side = path.with_suffix('.client')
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
