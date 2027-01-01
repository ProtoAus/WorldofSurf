"""P1806: uploaded TAS runs on the main board's TAS tab.

  python3 tasindex.py --store <tasup.sqlite3> --db <surfd.db> [--tasup-dir DIR] [--dry-run] [--full] [--withdraw]
      [--recheck] [--quiet]

tasupd (P1640) keeps uploads in its own store and showed them only on /tasup/board; the board's TAS tab (web and game)
is surfd's community/tas rows. Each pass files a player's best shown upload on a course as one of those rows (node
'tasup', runid 'tasup-<id>', TF_TAS); since P2461 the fastest of their shown uploads that may stand. P2461 (Lex): the
faster time holds the slot, as submit_run and restand rule (a tie keeps the one standing). An upload stands only when
it beats the player's lobby row there and their best unrejected lobby recording, and over either one only with a
recording the game can play; it takes a lobby row's place only when that row's own recording can stand again, and
never while surfd has set a lobby row of theirs aside (community^...). Else it stays on /tasup/board. Once a TAS
recording of the player's on that course (a lobby run or an upload's copy) has a review reject, uploads there go back
to P1806's rule, only into an empty slot (one standing over a lobby recording comes off): the rejected run, edited a
little, is a new upload to tasupd. A row of ours whose upload is no longer the one of theirs that may stand, or that a
lobby recording now beats, is taken out, and the slot refilled from the player's best unrejected lobby replay, as
surfd.restand does -- on the board the row was on, so a row boardarchive (or, on --withdraw, a ban) parked is refilled
there and comes back with it. Banned accounts are left to accounts.ban_rows; an upload whose row surfd set aside is
not filed again. No state: the courses looked at are every (map, track, leg, player) the store has ever held, read by
primary key; the write lock is taken only when something changes. --full also scans surfd.db for strays (before the
lock); --withdraw takes every upload row off (rollback; a lobby row an upload took the place of is refilled from its
recording, so roll P2461 back with its own --withdraw before an older tasindex runs: those refill only the live
board). surfd is not imported: its connect() migrates, and this runs beside whichever generation is live.
P1870: the row's rep is a replays row of kind 'tasup' naming a copy of the upload's .rec under --tasup-dir (surfd's
TASUP_DIR), so the game's click-to-watch works. Copies are made (or repaired) and checked against the upload's sha256
before the write lock; a live row whose copy cannot be made, or that the game would not play as tasupd checked it
(P2461: plays_as_checked), has rep 0. A 'tasup' replays row no board row names is deleted with its copy, except a
rejected one (its reject keys on the id; the upload stays off the board) and (P2461) one with another review while
tasupd still shows its upload, so a refiled upload keeps its id and reviews; unnamed copies are swept after an hour.
--withdraw removes all but rejected rows. Needs a surfd that serves kind 'tasup': deploy after that generation, and
roll back with this version's --withdraw first (an older tasindex does not recognise rows with a rep)."""
import argparse
import fcntl
import hashlib
import importlib.util
import io
import os
import re
import sqlite3
import stat
import sys
import time

# The timer runs python -I: import only the matched helper in this immutable
# release, not a module from site-packages, PYTHONPATH or the working directory.
_view = importlib.util.spec_from_file_location(
    'recpublic', os.path.join(os.path.dirname(os.path.realpath(__file__)), 'recpublic.py'))
recpublic = importlib.util.module_from_spec(_view)
_view.loader.exec_module(recpublic)
# P3045: likewise its two; moverboard names boardarchive itself
for _name in ('boardarchive', 'moverboard'):
    _view = importlib.util.spec_from_file_location(
        _name, os.path.join(os.path.dirname(os.path.realpath(__file__)), _name + '.py'))
    sys.modules[_name] = importlib.util.module_from_spec(_view)
    _view.loader.exec_module(sys.modules[_name])
boardarchive, moverboard = sys.modules['boardarchive'], sys.modules['moverboard']

TF_TAS = 4194304            # surfd.TF_TAS
TIER, STYLE = 'community', 'tas'   # surfd.TIER_COMMUNITY, STYLE_TAS: the TAS board's only tier
NODE, RUNID, RUNID_RE = 'tasup', 'tasup-%d', re.compile(r'^tasup-[0-9]+$')
KIND, LEAF = 'tasup', 'tasup-%d-%s.rec'          # surfd's replays.kind and _TASLEAF_OK: id, sha256[:16]
LEAF_RE = re.compile(r'^tasup-[1-9][0-9]{0,9}-[0-9a-f]{16}\.rec$')
ORPHAN_AGE = 3600           # s; a copy no replays row names, older than this, is swept (a pass that lost its slot)
HEAD_MAX, LINE_MAX = 64, 4095   # cl_online.qc OR_HEADMAX fgets calls look for `begin`; PF_fgets keeps 4095 bytes
# Header line cap for a served copy: recpublic drops or rewrites whole lines, and its longest rewrite (movetickrate 0
# -> `movetickrate <tickrate's token>`) is 4 bytes longer than the tickrate line, so stays within LINE_MAX. Real
# headers reach 1063 bytes (a pmpin line).
SHORT = LINE_MAX - len('movetickrate ') + len('tickrate ')
# tools/tasplaus.py's sample (is_sample, read's 14 columns, file_float on the first 7): what tasupd checked
NUMBER = re.compile(r'[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?')
NUMBER_MAX, F32_MAX, SAMPLE_COLS = 40, 3.4028234663852886e38, 14
# tasplaus's: what tasupd refuses, and where str.split() splits and QC tokenize does not
ODD_BREAK = re.compile('[\x0b\x0c\x1c-\x1f\x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]|\r(?!\n)')
# Where QC tokenize (cl_watch.qc reads headers and records with it) splits, strips or ends a line and split() does not.
# No real recording has any (313 checked, 19 Dec), so a copy with one is refused rather than modelled; but a name
# (`owner`, `signed server`, `takeover <ticks>`: read to the end of the line, display only) may hold any of them, and
# so may `propmiss` (sv_timer.qc: missing model paths as they are; the game, tasplaus and recpublic skip it, and the
# readers that parse it, reccheck and the engine verifier, never run on uploaded copies).
QC_SPLIT = re.compile(rb'["{}()\[\]\':,;\\]|//|[\x00-\x08\x0e-\x1b\x7f]')
NAME_LINE = re.compile(rb'(?m)^[ \t\r]*(?:owner|signed|takeover|propmiss)(?![^ \t\r\n])[^\n]*')
# Values the game reads with stof (atof stops at `_`) where tasplaus reads them with int/float (which skip it)
NUM_LINE = re.compile(rb'(?m)^[ \t\r]*(tickrate|movetickrate|end|leg|startseg|track)(?![^ \t\r\n])'
                      rb'[ \t\r]*([^ \t\r\n]*)')
MAX_LINES = 400000          # a 25-minute run writes ~3 lines a tick: more is padding, refused before a line is read
CHECK_BUDGET = 60          # s of plays_as_checked reads a pass starts; later courses wait (the unit stops at 2 min)
REFUSED = '.refused-p2461'  # under tasup_dir: an empty file per sha256 plays_as_checked refused (a pure function of it)
WARN = ('copy ', 'unlink failed', 'sweep failed', 'recheck ', 'tasindex busy')    # printed even with --quiet
RATE = 66.6667              # what lobby rows store for the game's tick; tasupd.TICK is 0.015
MAX_TRACK = 99              # tasupd.MAX_TRACK
MAPNAME = re.compile(r'^[A-Za-z0-9][A-Za-z0-9_.+-]{0,63}$')   # surfd._MAPNAME_OK; clean_map also refuses '..'
REJECTED_SQL = ("EXISTS (SELECT 1 FROM reviews w WHERE w.replay_id = p.id"
                " AND w.decision = 'reject' AND w.at >= p.submitted)")   # surfd._REJECTED_SQL
COLS = ('map', 'track', 'leg', 'tier', 'style', 'player', 'name', 'ticks', 'tickrate', 'millis', 'flags', 'node',
        'runid', 'submitted', 'replay_id', 'plat', 'pad', 'oldgame')   # surfd._UPSERT_RUN's (runs also has momdemo)
UPSERT = ('INSERT INTO runs (%s) VALUES (%s) ON CONFLICT(map, track, leg, tier, style, player) DO UPDATE SET %s'
          % (', '.join(COLS), ','.join('?' * len(COLS)), ', '.join('%s = excluded.%s' % (c, c) for c in COLS[6:])))
RCOLS = ('map', 'map_dir', 'track', 'leg', 'leaf', 'tier', 'style', 'player', 'name', 'ticks', 'tickrate', 'millis',
         'flags', 'node', 'submitted', 'bytes', 'runid', 'bound', 'sha', 'sha_at', 'kind')
REP_UPSERT = ('INSERT INTO replays (%s) VALUES (%s) ON CONFLICT(map, track, leg, leaf) DO UPDATE SET name = excluded.name'
              % (', '.join(RCOLS), ','.join('?' * len(RCOLS))))
# A 'tasup' row no board row names; a rejected one stays (even on --withdraw): the reject keys on its id. P2461: so
# does one with another review while its upload is shown (sync), so a refiled upload finds it again (REP_UPSERT's leaf).
UNNAMED = ("SELECT p.id, p.map_dir, p.track, p.leg, p.leaf, p.runid, p.sha,"
           ' EXISTS (SELECT 1 FROM reviews w WHERE w.replay_id = p.id) AS reviewed'
           " FROM replays p WHERE p.kind = 'tasup' AND NOT EXISTS (SELECT 1 FROM runs r WHERE r.replay_id = p.id)"
           ' AND NOT ' + REJECTED_SQL)


def connect(path, readonly=False):
    if readonly:
        db = sqlite3.connect('file:%s?mode=ro' % path, uri=True, timeout=15)
    else:
        db = sqlite3.connect(path, timeout=15, isolation_level=None)
    db.row_factory = sqlite3.Row
    db.execute('PRAGMA busy_timeout = 15000')
    return db


def default_tasup_dir(surfd_db):
    """surfd's TASUP_DIR: DATA_DIR/tasup, and surfd.db is DATA_DIR/surfd.db."""
    return os.path.join(os.path.dirname(os.path.abspath(surfd_db)), 'tasup')


def leg_dir(track, leg=0):
    """surfd.leg_dir for uploadable courses (no bonus stages)."""
    if leg: return 'stage_%d' % leg
    return 'main' if track <= 0 else 'bonus_%d' % track


def rec_path(store, sha):
    """tasupd.rec_path."""
    return os.path.join(os.path.dirname(os.path.abspath(store)), 'recs', sha[:2], sha + '.rec')


def copy_path(tasup_dir, key, up):
    return os.path.join(tasup_dir, key[0], leg_dir(key[1], key[2]), LEAF % (up[0], up[3][:16]))


def game_finds_begin(data):
    """cl_online.qc Online_RecName's header scan, so a copy the game cannot store gets no rep: HEAD_MAX calls of
    PF_fgets (pr_bgcmd.c, FILE_READ): each reads to the next \\n dropping \\r, keeps at most LINE_MAX bytes (the byte
    that meets the cap is consumed, not kept); an empty line or the end ends the scan (`!l`); a first word `begin`
    succeeds when the last `FTESURF-REC <ver>` before it read >= 1 (stof = atof). A NUL refuses (Online_ReplayStore's
    fputs would cut there). tokenize (qctokenize: quotes, {}()[]':,; and every byte <= ' ' split) is not replayed:
    a line it could read as FTESURF-REC or begin while a plain split does not, or any \\" (its C-string escapes),
    refuses the file instead. Fuzzed against a C model of PF_fgets/COM_StringParse: no file accepted that it fails."""
    if b'\x00' in data:
        return False
    pos, end, ver = 0, len(data), 0.0
    for _ in range(HEAD_MAX):
        if pos >= end:
            return False
        line = bytearray()
        while pos < end:
            c = data[pos]
            pos += 1
            if c == 10:
                break
            if c == 13:
                continue
            if len(line) >= LINE_MAX:
                break
            line.append(c)
        if not line:
            return False
        if b'\\"' in line:                   # tokenize's C-string escapes (COM_ParseCString): not replayed
            return False
        words = line.split()
        bare = line.lstrip(bytes(range(33)) + b'"\'\\')
        for kw in (b'FTESURF-REC', b'begin'):
            if bare.startswith(kw) and not (words[:1] == [kw] and line[:1] in (b' ', b'\t', kw[:1])):
                return False
        if words[:1] == [b'begin']:
            return ver >= 1
        if len(words) >= 2 and words[0] == b'FTESURF-REC':
            num = re.match(rb'[+-]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:[eE][+-]?[0-9]+)?', words[1])
            ver = float(num.group()) if num and words[1][num.end():num.end() + 1] not in (b'd', b'D') else 0.0
            # a 'd' exponent: Wine's UCRT atof reads 1d-5 as 1e-5 (review round 6)
    return False


def served_finds_begin(data):
    """Bound the raw header first. plays_as_checked separately checks the actual
    viewing header (which can now gain a digital direction declaration)."""
    if not game_finds_begin(data):
        return False
    for line in data.split(b'\n', HEAD_MAX)[:HEAD_MAX]:
        if len(line) > SHORT:
            return False
        if line.split()[:1] == [b'begin']:
            return True
    return False


def _checked_sample(tok):
    t = tok[0]
    if not (t[0].isdigit() or t[0] == '-' and len(t) > 1 and t[1].isdigit()) or len(tok) < SAMPLE_COLS:
        return False
    for x in tok[:7]:
        if len(x) > NUMBER_MAX or not NUMBER.fullmatch(x) or not abs(float(x)) <= F32_MAX:
            return False
    return True


def plays_as_checked(data):
    """served_finds_begin, and the body lines the game plays as samples (cl_watch.qc Watch_Scan: first byte '-' or a
    digit, as PF_fgets reads it: CRs dropped, no line past LINE_MAX) are exactly those tasplaus.read checked, so the
    replay shows the stream tasupd judged (P2461 review 4: indented or short sample lines played another)."""
    if (data.count(b'\n') > MAX_LINES or QC_SPLIT.search(NAME_LINE.sub(b'', data)) or not served_finds_begin(data)
            or ODD_BREAK.search(data.decode('utf-8', 'replace'))):
        return False
    for m in NUM_LINE.finditer(data):
        # tasplaus.hdr_int reads 1-18 digits (more is 0) where stof reads them all
        digits = NUMBER.pattern.encode() if m.group(1).endswith(b'tickrate') else rb'[0-9]{1,18}'
        if not re.fullmatch(digits, m.group(2)):
            return False
    lines = data.split(b'\n')
    at = next(i for i, line in enumerate(lines) if line.split()[:1] == [b'begin'])
    # Check the actual projection. A future column may disappear; a checked
    # pose must not. TAS presentation time can differ and moves become signs.
    shown = recpublic.pieces(io.BytesIO(data), True)
    header = bytearray()
    for i, line in enumerate(shown):
        if i >= HEAD_MAX or len(line.rstrip(b'\n')) > LINE_MAX:
            return False
        header.extend(line)
        if line.split()[:1] == [b'begin']:
            break
    if not game_finds_begin(bytes(header)):
        return False
    poses = (ln.split() for ln in shown if ln[:1].isdigit() or ln.startswith((b'-', b'end ')))
    for line in lines[at + 1:]:
        if len(line) > LINE_MAX:
            return False
        first = line.replace(b'\r', b'')[:1]
        tok = line.decode('utf-8', 'replace').split()
        if tok[:1] == ['end']:
            if next(poses, [])[:2] != line.split()[:2]:
                return False
            continue
        sample = first == b'-' or first.isdigit()
        if sample != (bool(tok) and _checked_sample(tok)):
            return False
        if sample:
            out = next(poses, [])
            # Require the checked position and velocity in order. Angles,
            # flags and buttons are display fields; placeholders become zero.
            if len(out) < SAMPLE_COLS or out[1:7] != line.split()[1:7]:
                return False
    return next(poses, None) is None


class NotNamed:
    """--recheck's copies in place: only those a 'tasup' replays row names whose bytes the recheck has just read as
    the row's sha256. Any other, which a version before P2461 made unchecked, is gone to the plan whether the sweep could
    unlink it, or list its directory, or not."""
    def __init__(self, named):
        self.named = named

    def __contains__(self, path):
        return path not in self.named


def has_copy(tasup_dir, key, up, ghost=frozenset()):
    """The copy is in place by its sha256: copy_rec checked those bytes before writing them (is_refused first).
    ghost: paths not in place for this pass (a --recheck's NotNamed)."""
    if copy_path(tasup_dir, key, up) in ghost:
        return False
    try:
        with open(copy_path(tasup_dir, key, up), 'rb') as f:
            data = f.read()
    except OSError:
        return False
    return hashlib.sha256(data).hexdigest() == up[3]


def refused_path(tasup_dir, sha):
    return os.path.join(tasup_dir, REFUSED, sha) if re.fullmatch('[0-9a-f]{64}', sha or '') else None


def is_refused(tasup_dir, sha, fresh=frozenset()):
    """plays_as_checked refused these bytes: a mark, or `fresh` (this run's --recheck refusals, unmarked on a dry
    run). A mark outranks a copy in place: --recheck marks copies made before P2461 that the check refuses."""
    path = refused_path(tasup_dir, sha)
    return sha in fresh or bool(path) and os.path.exists(path)


def mark_refused(tasup_dir, sha, log):
    path = refused_path(tasup_dir, sha)
    try:
        if path:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            open(path, 'ab').close()
    except OSError as e:                    # read again next pass
        log('copy mark failed %s: %s' % (sha[:16], e))
        return False
    return True


class Deferred(Exception):
    """CHECK_BUDGET spent: the course is planned on a later pass."""


def copy_rec(store, tasup_dir, key, up, write=True, fresh=frozenset(), log=print, deadline=None, ghost=frozenset()):
    """Put the upload's .rec at copy_path, checked against its sha256 (write=False: only check it could be).
    -> (True, '') when it is there, else (False, why): logged by sync only when it changes a row."""
    dst = copy_path(tasup_dir, key, up)
    what = '%s/%d tasup-%d' % (key[0], key[1], up[0])
    why = 'copy skipped %s: the game would not play it as tasupd checked it' % what
    if is_refused(tasup_dir, up[3], fresh):     # refused before: not read again every pass
        return False, why
    if has_copy(tasup_dir, key, up, ghost):
        return True, ''
    if deadline is not None and time.monotonic() > deadline:
        raise Deferred
    try:
        with open(rec_path(store, up[3]), 'rb') as f:
            data = f.read()
        if hashlib.sha256(data).hexdigest() != up[3]:
            return False, 'copy refused %s: the stored file is not its sha256' % what
        if not plays_as_checked(data):
            if write:
                mark_refused(tasup_dir, up[3], log)
            if isinstance(fresh, set):          # this pass's later plans pass it too, marked or not (a dry run)
                fresh.add(up[3])
            return False, why
        if not write:
            return True, ''
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        tmp = dst + '.part'
        with open(tmp, 'wb') as f:
            f.write(data)
        os.replace(tmp, dst)
        return True, ''
    except OSError as e:
        return False, 'copy failed %s: %s' % (what, e)


def read_store(store):
    """({(map, track, steamid): [(id, ticks, uploaded_at, sha, checked, mover), ...] of the shown runs, fastest first},
    every key the store has held). mover (P3045): the movement's number, 0 from a store that does not keep it. checked: tasplaus passed it (verdict PASS; a record or first upload P1716 shows with
    a note counts) or the owner approved it -- not a physics HOLD or a crashed check shown unapproved (P1871)."""
    db = connect(store, readonly=True)
    try:
        cols = {r[1] for r in db.execute('PRAGMA table_info(runs)')}
        extra = ', '.join(c if c in cols else '0 AS ' + c for c in ('mover', 'leg'))
        rows = db.execute('SELECT id, steamid, map, track, ticks, uploaded_at, state, sha, verdict, reviewed_at, ' + extra +
                          ' FROM runs ORDER BY ticks, id').fetchall()
    finally:
        db.close()
    best, keys = {}, set()
    for r in rows:
        mp = (r['map'] or '').lower()
        if not MAPNAME.match(mp) or '..' in mp or not 0 <= r['track'] <= MAX_TRACK:
            continue
        if type(r['leg']) is not int or not 0 <= r['leg'] <= 63 or (r['track'] and r['leg']):
            continue
        key = (mp, r['track'], r['leg'], r['steamid'])
        keys.add(key)
        if r['state'] == 'shown' and r['ticks'] > 0:
            best.setdefault(key, []).append((r['id'], r['ticks'], r['uploaded_at'], (r['sha'] or '').lower(),
                                             r['verdict'] == 'PASS' or bool(r['reviewed_at']), r['mover']))
    return best, keys


def ours(r, reps):
    """reps: {id: (runid, leaf, rejected)} of this course's 'tasup' replays rows."""
    return (r['node'] == NODE and RUNID_RE.match(r['runid'] or '')
            and (r['replay_id'] == 0 or reps.get(r['replay_id'], ('',))[0] == r['runid']))


def plan_boards(db, key, ups, name, **kw):
    """plan() for each board the course has. One, except where ahop has two (P3045, moverboard.py): an upload made with
    the new movement stands with the new times, any other with the old ones, whichever of the two is shown; before a
    lobby's first new run the new ones wait."""
    split = moverboard.is_split(db, key[0])
    if not split and not any(moverboard.is_new(u[5]) for u in ups):
        return plan(db, key, ups, name, **kw)
    out = []
    for label, new in ((None, split), (moverboard.OLD, False), (moverboard.WAIT, True)):
        mine = [u for u in ups if moverboard.is_new(u[5]) == new] if label != (moverboard.WAIT if split
                                                                               else moverboard.OLD) else []
        out += plan(db, key, mine, name, tier=boardarchive.park(TIER, label) if label else TIER, one=True, **kw)
    return out


def on_board(tier, board):
    """`tier` is `board` or one of its set-aside forms (^, @, banned)."""
    return moverboard.boardarchive.parked_label(tier) == moverboard.boardarchive.parked_label(board)


def plan(db, key, ups, name, banned=False, withdraw=False, rep_ok=lambda key, up: False, refused=lambda up: False,
         tier=TIER, one=False):
    """[(action, arg)] for one course and player; `ups` are their shown uploads, fastest first, and the first that may
    stand is filed (P2461: one refused does not take down a slower one standing). A filed row's replay_id is its
    copy's replays row, else -1 for one to be made; 0 when rep_ok(key, up) says the copy is not in place and cannot be
    made (asked only for an upload that would stand: the copy is made or repaired there; refused(up): its bytes are
    marked refused, known without a read). tier: the board planned; one: only its rows are looked at (plan_boards). An upload whose copy carries a current review reject is treated as not
    shown (off the board, as restand takes a run)."""
    reps = {r['id']: (r['runid'], r['leaf'], r['rejected']) for r in db.execute(
        'SELECT p.id, p.runid, p.leaf, ' + REJECTED_SQL + ' AS rejected FROM replays p WHERE p.map = ? AND p.track = ?'
        ' AND p.leg = ? AND p.player = ? AND p.kind = ?', key + (KIND,))}
    rows = db.execute('SELECT rowid, * FROM runs WHERE map = ? AND track = ? AND leg = ? AND style = ? AND player = ?',
                      key[:3] + (STYLE, key[3])).fetchall()
    if one:
        rows = [r for r in rows if on_board(r['tier'], tier)]
    mine = [r for r in rows if ours(r, reps)]
    theirs = [r for r in rows if not ours(r, reps)]
    if banned and not withdraw:
        return []                           # accounts.ban_rows parks and restores their rows; withdraw takes ours

    def best_in(tier):                      # the player's best unrejected lobby recording on `tier`
        return db.execute('SELECT p.* FROM replays p WHERE p.map = ? AND p.track = ? AND p.leg = ? AND p.tier = ?'
                          " AND p.style = ? AND p.player = ? AND p.kind = 'run' AND NOT " + REJECTED_SQL +
                          ' ORDER BY p.millis, p.submitted, p.id LIMIT 1', key[:3] + (tier, STYLE, key[3])
                          ).fetchone()
    def waiting_stage(base):
        # surfd.restage may have cleared a parent while the upload was faster.
        # Its unrecorded split has no replay to reconstruct it from. Keep the
        # whole row (including marks and mover) and check the parent again.
        if not key[2]: return None
        return db.execute("SELECT r.rowid, r.* FROM runs r WHERE r.map=? AND r.track=? AND r.leg=? AND r.style=?"
                          " AND r.player=? AND r.replay_id=0 AND substr(r.tier,1,length(?))=? AND r.node!=?"
                          " AND (r.runid IN ('','-') OR NOT EXISTS (SELECT 1 FROM replays p WHERE p.map=r.map"
                          " AND p.track=r.track AND p.player=r.player AND p.runid=r.runid AND p.bound=1 AND "
                          + REJECTED_SQL + ')) ORDER BY r.millis, r.submitted LIMIT 1',
                          key[:3] + (STYLE, key[3], base + '^', base + '^', NODE)).fetchone()

    best = best_in(tier)                    # submit_run files a slower one with no row while ours stands
    stand = next((r for r in theirs if r['tier'] == tier), None)     # the player's lobby row on the board
    # After a reject of any TAS recording of theirs here, no upload stands over their lobby recordings, one standing
    # included (P1806's rule). The same run, edited by a tick or a header line, is a new upload (BACKLOG P2461).
    rejected = db.execute(                  # on this board (boardarchive moves lobby recordings, not upload copies)
        'SELECT 1 FROM replays p WHERE p.map = ? AND p.track = ? AND p.leg = ? AND p.tier = ? AND p.style = ?'
        " AND p.player = ? AND p.kind IN ('run', ?) AND " + REJECTED_SQL,
        key[:3] + (tier, STYLE, key[3], KIND)).fetchone()
    want = cur = None
    kept = tried = False
    for up in ups:
        rid, ticks, at, sha, checked = up[:5]
        leaf = LEAF % (rid, sha[:16])
        have = next((i for i, (ru, lf, _) in reps.items() if ru == RUNID % rid and lf == leaf), 0)
        if have and reps[have][2]:
            continue
        w = dict(map=key[0], track=key[1], leg=key[2], tier=tier, style=STYLE, player=key[3], name=name, ticks=ticks,
                 tickrate=RATE, millis=int(round(ticks * 1000.0 / RATE)), flags=TF_TAS, node=NODE,
                 runid=RUNID % rid, submitted=at, replay_id=have, plat=0, pad=0, oldgame=0)
        if any(r['runid'] == w['runid'] and r['tier'] != tier for r in mine):
            # surfd set this upload's row aside (a review): its call, not ours
            return [('skipped', None)] + [('kept_lobby', None)] * kept
        here = next((r for r in mine if r['tier'] == tier and r['runid'] == w['runid']), None)
        # a refillable stand's recording is no slower than it, and best no slower than that
        if (best is not None and (best['millis'] < w['millis'] or best['millis'] == w['millis'] and here is None)
                or here is None and any(r['tier'].startswith(tier + '^') for r in theirs)     # surfd's, not a ban's
                or rejected is not None and (stand is not None or best is not None)
                or not checked and (stand is not None or best is not None)       # a physics HOLD: not over a lobby run
                or stand is not None and not refillable(db, key, stand, tier)):
            kept = True
            continue
        if here is None:                    # rep_ok reads the file whole: one a pass besides the standing one
            if refused(up) and (stand is not None or best is not None):
                kept = True                 # marked refused: answered without a read, so no read spent
                continue
            if tried:
                continue
            tried = True
        if not rep_ok(key, up):
            if stand is not None or best is not None:
                kept = True                 # nothing to watch or review: never over a recorded lobby run
                continue
            w['replay_id'] = 0
        elif not w['replay_id']:
            w['replay_id'] = -1
        want, cur = w, here
        break
    out = []
    for r in mine:
        if want is None or r['runid'] != want['runid']:
            out.append(('removed', r['rowid']))
            # surfd.restand's row for the slot, on its own board: a ban or boardarchive parks rows and recordings alike
            b = best if r['tier'] == tier else best_in(r['tier'])
            if want is not None and r['tier'] == tier: continue
            back = waiting_stage(r['tier'])
            if back is not None and (b is None or (back['millis'], back['submitted']) <= (b['millis'], b['submitted'])):
                out.append(('refilled', dict(back, tier=r['tier'], restore=back['rowid'])))
            elif b is not None:
                out.append(('refilled', dict({c: (b['id'] if c == 'replay_id' else '' if c == 'runid' else b[c])
                                              for c in COLS}, marks=b['marks'] if 'marks' in b.keys() else None, mover=b['mover'] if 'mover' in b.keys() else 0)))
    if want is not None:
        if stand is not None:               # its recording refills the slot when the upload comes off
            out.append(('displaced', {'rowid': stand['rowid'], 'runid': stand['runid'],
                                      'replay_id': stand['replay_id']}))
        if cur is None:
            return out + [('added', want)]
        if any(cur[c] != want[c] for c in COLS):
            out.append(('updated', want))
        return out
    if kept:
        out.append(('kept_lobby', None))
    return out


def refillable(db, key, row, tier=TIER):
    """A lobby row an upload may take the place of: its replay is the player's unrejected recording of this course,
    no slower than the row, so a refill brings its time (or a faster one) back. A time with no recording (rep 0) has
    nothing to come back from."""
    return row['replay_id'] > 0 and db.execute(
        'SELECT 1 FROM replays p WHERE p.id = ? AND p.map = ? AND p.track = ? AND p.leg = ? AND p.tier = ?'
        " AND p.style = ? AND p.player = ? AND p.kind = 'run' AND p.millis <= ? AND NOT " + REJECTED_SQL,
        (row['replay_id'],) + key[:3] + (tier, STYLE, key[3], row['millis'])).fetchone() is not None


def pass_order(keys, now):
    """The courses in key order, starting at a place that moves every 5 minutes: the courses CHECK_BUDGET reaches
    first are not always the same ones (map names sort, and anyone can upload to any)."""
    order = sorted(keys)
    turn = int(hashlib.sha256(b'%d' % (int(now) // 300)).hexdigest(), 16) % len(order) if order else 0
    return order[turn:] + order[:turn]


def sync(store, surfd_db, dry_run=False, full=False, withdraw=False, log=print, tasup_dir=None, warn_all=False,
         recheck=False):
    """One pass, alone: a pass that finds another running (the timer's, a hand-run --recheck or --withdraw, whose
    sweeps take unnamed copies at once) changes nothing and says so. -> sync_once's counts (all 0 and busy=1 then)."""
    if tasup_dir is None:
        tasup_dir = default_tasup_dir(surfd_db)
    os.makedirs(tasup_dir, exist_ok=True)
    with open(os.path.join(tasup_dir, '.tasindex.lock'), 'a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            log('tasindex busy: another pass holds %s' % lock.name)
            return dict(dict.fromkeys(('added', 'displaced', 'updated', 'removed', 'refilled', 'kept_lobby', 'skipped',
                                       'deferred', 'reps', 'unreps', 'norep', 'unchecked'), 0), busy=1)
        return sync_once(store, surfd_db, dry_run, full, withdraw, log, tasup_dir, warn_all, recheck)


def sync_once(store, surfd_db, dry_run=False, full=False, withdraw=False, log=print, tasup_dir=None, warn_all=False,
              recheck=False):
    """One pass. -> {'added', 'displaced', 'updated', 'removed', 'refilled', 'kept_lobby', 'skipped', 'deferred',
    'reps', 'unreps', 'norep', 'unchecked'}
    counts (norep: uploads read for a copy that could not be made, every pass they are read; unchecked: copies a
    --recheck could not read or mark, which later passes would trust). A copy problem is
    logged on the pass that files its row without the replay, or on every pass with warn_all (without --quiet)."""
    if tasup_dir is None:
        tasup_dir = default_tasup_dir(surfd_db)
    best, keys = read_store(store)
    if withdraw:
        best, full = {}, True
    n = dict(added=0, displaced=0, updated=0, removed=0, refilled=0, kept_lobby=0, skipped=0, deferred=0, reps=0,
             unreps=0, norep=0, unchecked=0)
    copied, whys = {}, {}                   # upload id -> its copy is in place (made before the lock); why not
    gone = []                               # copies to unlink once the deletes are committed
    db = connect(surfd_db)
    aware = moverboard.ready(db)            # P3045
    if not aware:                           # new ahop times wait for the surfd that knows their board
        best = {k: [u for u in ups if not moverboard.is_new(u[5])] for k, ups in best.items()}
    fresh = set()                           # shas --recheck refused this run (marked unless a dry run)
    ghost = set()                           # --recheck: NotNamed
    try:
        if recheck:                         # every copy of ours, any board or kept: before P2461 none was checked
            named = set()                   # copies read here whose bytes are the row's sha256
            for r in db.execute("SELECT map_dir, track, leg, leaf, sha FROM replays WHERE kind = 'tasup'").fetchall():
                if not LEAF_RE.match(r['leaf'] or '') or is_refused(tasup_dir, r['sha']):
                    continue
                path = os.path.join(tasup_dir, r['map_dir'] or '', leg_dir(r['track'], r['leg']), r['leaf'])
                try:
                    with open(path, 'rb') as f:
                        data = f.read()
                except OSError as e:
                    n['unchecked'] += 1
                    log('recheck unreadable %s: %s' % (path, e))
                    continue
                if hashlib.sha256(data).hexdigest() != r['sha']:
                    continue
                named.add(path)
                if not plays_as_checked(data):
                    fresh.add(r['sha'])
                    log('recheck refused %s/%d %s' % (r['map_dir'], r['track'], r['leaf']))
                    if not dry_run and not mark_refused(tasup_dir, r['sha'], log):
                        n['unchecked'] += 1
            sweep_copies(db, tasup_dir, log, 0, {u[3] for ups in best.values() for u in ups}, dry=dry_run)
            ghost = NotNamed(named)
        if full:
            keys |= {(r['map'], r['track'], r['leg'], r['player']) for r in db.execute(
                'SELECT DISTINCT map, track, leg, player FROM runs WHERE node = ? AND style = ?', (NODE, STYLE))}
        accts = {}

        def read_accounts(sids):
            sids = sorted(sids)
            for i in range(0, len(sids), 500):
                part = sids[i:i + 500]
                for r in db.execute('SELECT steamid, name, banned_at FROM accounts WHERE steamid IN (%s)'
                                    % ','.join('?' * len(part)), part):
                    accts[r['steamid']] = (r['name'] or '', bool(r['banned_at']))

        unread = {}                         # key -> ids of uploads this pass leaves unread (CHECK_BUDGET)

        def course(key, rep_ok):
            sid = key[3]
            skip = unread.setdefault(key, set())
            later = []
            while True:
                ups = [u for u in (best.get(key, []) if sid in accts else [])    # tasupd shows no unknown account
                       if u[0] not in skip]
                try:
                    return (plan_boards if aware else plan)(db, key, ups, accts.get(sid, ('',))[0] or 'Steam ' + sid[-4:],   # tasupd's who()
                                banned=sid in accts and accts[sid][1], withdraw=withdraw, rep_ok=rep_ok,
                                refused=lambda up: is_refused(tasup_dir, up[3], fresh)) + later
                except Deferred:            # planned again without the uploads that need a read: removals happen
                    need = {u[0] for u in ups if u[0] not in copied and not is_refused(tasup_dir, u[3], fresh)
                            and not has_copy(tasup_dir, key, u, ghost)}
                    standing = {r[0] for r in db.execute(
                        'SELECT runid FROM runs WHERE map = ? AND track = ? AND leg = ? AND style = ? AND player = ?'
                        ' AND node = ?', key[:3] + (STYLE, key[3], NODE))}
                    if not need or any(RUNID % i in standing for i in need):
                        return [('deferred', None)]     # its own row's copy needs the read: left as it is
                    skip |= need
                    later = [('deferred', None)]

        read_accounts({k[3] for k in keys})

        def copy_once(key, up):
            if up[0] not in copied:
                copied[up[0]], whys[up[0]] = copy_rec(store, tasup_dir, key, up, not dry_run, fresh, log, deadline,
                                                      ghost)
                if whys[up[0]]:
                    n['norep'] += 1
                    if warn_all:
                        log(whys[up[0]])
            return copied[up[0]]

        def filed(key, row):                # the upload a planned row of ours files
            return next(u for u in best[key] if RUNID % u[0] == row['runid'])

        def copy_known(key, up):            # under the lock: no copying, only what pass 1 made or a check
            if up[0] in copied:
                return copied[up[0]]
            return not is_refused(tasup_dir, up[3], fresh) and has_copy(tasup_dir, key, up, ghost)

        todo = []
        deadline = time.monotonic() + CHECK_BUDGET
        for key in pass_order(keys, time.time()):
            acts = course(key, copy_once)
            for a, _ in acts:
                if a in ('kept_lobby', 'skipped', 'deferred'):
                    n[a] += 1
            if any(a not in ('kept_lobby', 'skipped', 'deferred') for a, _ in acts):
                todo.append(key)
        ups_all = [u for ups in best.values() for u in ups]
        shown = {u[0] for u in ups_all}

        def unnamed():                      # /api/replay serves a copy it keeps: only while tasupd shows the upload
            return [r for r in db.execute(UNNAMED).fetchall() if not (
                r['reviewed'] and RUNID_RE.match(r['runid'] or '') and int(r['runid'].partition('-')[2]) in shown
                and not is_refused(tasup_dir, r['sha'], fresh))]

        if not todo and not unnamed():
            if not dry_run:
                sweep_copies(db, tasup_dir, log, 0 if withdraw or recheck else ORPHAN_AGE, {u[3] for u in ups_all})
            return n
        db.execute('BEGIN IMMEDIATE')
        accts.clear()                       # a ban or rename since the first read
        read_accounts({k[3] for k in todo})
        for key in todo:                    # planned again under the lock: surfd may have written since
            for a, arg in course(key, copy_known):
                if a in ('removed', 'displaced'):
                    db.execute('DELETE FROM runs WHERE rowid = ?', (arg['rowid'] if a == 'displaced' else arg,))
                elif a == 'refilled' and 'restore' in arg:
                    db.execute('UPDATE runs SET tier=? WHERE rowid=?', (arg['tier'], arg['restore']))
                elif a in ('added', 'updated', 'refilled'):
                    if arg['replay_id'] == -1:
                        arg = dict(arg, replay_id=add_replay(db, store, tasup_dir, key, filed(key, arg), arg))
                        n['reps'] += 1
                    db.execute(UPSERT, [arg[c] for c in COLS])
                    if aware:
                        moverboard.set_mover(db, [arg[c] for c in COLS[:6]],
                                             arg['mover'] if a == 'refilled' else filed(key, arg)[5])
                    if a == 'refilled' and arg['marks'] is not None:
                        db.execute('UPDATE runs SET marks = ? WHERE map = ? AND track = ? AND leg = ? AND tier = ?'
                                   ' AND style = ? AND player = ?',
                                   (arg['marks'],) + key[:3] + (arg['tier'], STYLE, key[3]))
                else:
                    continue
                n[a] += 1
                what = '' if not isinstance(arg, dict) else ' ' + (arg['runid'] or 'rep %d' % arg['replay_id'])
                log('%s %s/%d/%d %s%s' % ((a,) + key + (what,)))
                why = whys.get(filed(key, arg)[0]) if a in ('added', 'updated') and arg['replay_id'] == 0 else None
                if why and not warn_all:
                    log(why)                    # once: the pass that files the row without its replay
        for r in unnamed():                 # a copy no board row names any more
            db.execute('DELETE FROM replays WHERE id = ?', (r['id'],))
            gone.append(os.path.join(tasup_dir, r['map_dir'], leg_dir(r['track'], r['leg']), r['leaf']))
            n['unreps'] += 1
            log('unrep %s/%d %s' % (r['map_dir'], r['track'], r['leaf']))
        db.execute('ROLLBACK' if dry_run else 'COMMIT')
        for path in [] if dry_run else gone:
            try:
                os.unlink(path)
            except FileNotFoundError:
                pass
            except OSError as e:                # sweep_copies retries it
                log('unlink failed %s: %s' % (path, e))
        if not dry_run:
            sweep_copies(db, tasup_dir, log, 0 if withdraw or recheck else ORPHAN_AGE, {u[3] for u in ups_all})
    except BaseException:
        if db.in_transaction:
            db.execute('ROLLBACK')
        raise
    finally:
        db.close()
    return n


def sweep_copies(db, tasup_dir, log, min_age, shas=frozenset(), dry=False):
    """Unlink copies (and .part files) of ours under tasup_dir that no 'tasup' replays row names, older than min_age:
    a copy whose slot a lobby run took between the passes, a failed unlink, a crash before commit. Also REFUSED
    marks, as old, of a sha no shown upload (`shas`) and no 'tasup' replays row has (a parked row's copy keeps its).
    dry: unlink nothing."""
    named = {(r['map_dir'], leg_dir(r['track'], r['leg']), r['leaf'])
             for r in db.execute("SELECT map_dir, track, leg, leaf FROM replays WHERE kind = 'tasup'")}
    now = time.time()

    def entries(d, want):                   # names of real (not symlinked) dirs or files in d; errors logged
        try:
            names = os.listdir(d)
        except FileNotFoundError:
            return []
        except OSError as e:
            log('sweep failed %s: %s' % (d, e))
            return []
        out = []
        for name in names:
            try:
                if want(os.lstat(os.path.join(d, name)).st_mode):
                    out.append(name)
            except OSError:
                pass
        return out
    for mp in entries(tasup_dir, stat.S_ISDIR):
        for lg in entries(os.path.join(tasup_dir, mp), stat.S_ISDIR):
            d = os.path.join(tasup_dir, mp, lg)
            for leaf in entries(d, stat.S_ISREG):
                base = leaf[:-5] if leaf.endswith('.part') else leaf
                if not LEAF_RE.match(base) or (mp, lg, leaf) in named:
                    continue
                path = os.path.join(d, leaf)
                try:
                    if min_age <= 0 or now - os.lstat(path).st_mtime >= min_age:    # 0: a future mtime too
                        if not dry:
                            os.unlink(path)
                        log('swept %s/%s/%s%s' % (mp, lg, leaf, ' (dry run)' if dry else ''))
                except OSError as e:
                    log('sweep failed %s: %s' % (path, e))
    if dry:
        return
    d = os.path.join(tasup_dir, REFUSED)
    shas = set(shas) | {r[0] for r in db.execute("SELECT sha FROM replays WHERE kind = 'tasup'")}
    for name in entries(d, stat.S_ISREG):
        if name in shas:
            continue
        path = os.path.join(d, name)
        try:
            if min_age <= 0 or now - os.lstat(path).st_mtime >= min_age:
                os.unlink(path)
        except OSError as e:
            log('sweep failed %s: %s' % (path, e))


def add_replay(db, store, tasup_dir, key, up, row):
    """The 'tasup' replays row for the upload's copy (made before the lock) -> its id."""
    leaf = LEAF % (up[0], up[3][:16])
    try:
        size = os.path.getsize(copy_path(tasup_dir, key, up))
    except OSError:                         # a dry run makes no copy
        size = -1
    vals = dict(row, map_dir=key[0], leaf=leaf, bytes=size, bound=0, sha=up[3], sha_at=row['submitted'], kind=KIND)
    db.execute(REP_UPSERT, [vals[c] for c in RCOLS])
    return db.execute('SELECT id FROM replays WHERE map = ? AND track = ? AND leg = ? AND leaf = ?',
                      key[:3] + (leaf,)).fetchone()[0]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--store', required=True, help="tasupd's tasup.sqlite3 (read only)")
    ap.add_argument('--db', required=True, help="surfd's surfd.db")
    ap.add_argument('--dry-run', action='store_true')
    ap.add_argument('--full', action='store_true', help='also find upload rows of courses the store no longer names')
    ap.add_argument('--withdraw', action='store_true', help='take every upload row off the board')
    ap.add_argument('--tasup-dir', help="surfd's TASUP_DIR (default: tasup/ beside --db)")
    ap.add_argument('--quiet', action='store_true',
                    help='print only the totals line, and only when something changed, was deferred or the pass was busy')
    ap.add_argument('--recheck', action='store_true',
                    help="check standing copies with plays_as_checked again (once, at the P2461 upgrade)")
    a = ap.parse_args(argv)
    n = sync(a.store, a.db, a.dry_run, a.full, a.withdraw,
             log=(lambda s: print(s) if s.startswith(WARN) else None) if a.quiet else print, tasup_dir=a.tasup_dir,
             warn_all=not a.quiet, recheck=a.recheck)
    if not a.quiet or any(n.get(k) for k in ('added', 'displaced', 'updated', 'removed', 'refilled', 'deferred', 'reps',
                                            'unreps', 'busy', 'unchecked')):
        print('%s tasindex%s: %s' % (time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()), ' (dry run)' if a.dry_run else '',
                                    ' '.join('%s=%d' % kv for kv in n.items())))
    if n.get('busy') and (a.withdraw or a.recheck or a.dry_run or a.full):
        return 75                           # a hand run that did nothing
    return 1 if n.get('unchecked') else 0   # a --recheck that left copies later passes would trust


if __name__ == '__main__':
    sys.exit(main())
