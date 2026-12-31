"""Public viewing copies for /api/replay and tasupd's /run/<id>.rec (stdlib only).

Never verify a download: the stored recording alone carries the input trace. Native
copies retain the viewer's poses and events, not arbitrary new recorder fields.
Imports have their own demo formats and keep the existing tag filter.
"""
import hashlib
import io
import re
import struct
import tempfile

VERSION = "8"           # part of /api/replay's ETag: a filter change is a new copy
PREFIX = 4096           # native line limit including LF; drain longer records without emitting any part
CHUNK = 65536           # bytes /api/replay writes at a time

# sh_defs.qc TF_*: what a public reader uses.  FS_RunClass's PRACTICE, SHADOW, SEGMENT, CHEAT, TAS and BANKTAINT,
# and the row markers MULTISESSION, SPEC and HELPED.  Every other bit (the TF_UNCERT checking holes, MOVEOOR,
# NONCE, HAVEPB) stays with the admin.
PUBLIC_FLAGS = 1 | 8 | 128 | 256 | 16384 | 32768 | 1048576 | 4194304 | 8388608
# `mc` and `startlag` are checking evidence like the rest (and not every run has `mc` records).
DROP = frozenset((b"plat", b"pad", b"oldgame", b"inprof", b"inguard", b"prof", b"clockend", b"clk", b"mc",
                  b"startlag"))
DROP_KEYS = frozenset(w.decode() for w in DROP)
REWRITE = frozenset((b"flags", b"clock", b"movetickrate"))    # header keys whose value can change
# cl_watch.qc Watch_Scan / Line_HeaderGravity: the only pins used on playback.
_PINS = frozenset(b"pmsrcver gravity airaccelerate maxspeed maxairspeed physmode viewheight duckviewheight".split())
_HEADER_NUM = frozenset(b"FTESURF-REC track startseg leg tickrate".split())
_HEADER_WORD = frozenset(b"map mapcrc runid gamemode startrule foreign moves".split())
_EVENT_FIELDS = {b"stage": 2, b"cp": 2, b"stagestart": 2, b"restart": 2,
                 b"resume": 2, b"split": 2, b"ghost": 2, b"abandon": 1, b"board": 8}
_WARP = frozenset(b"tele telerel bhop zone speed push lift pin reverse catapult".split())
_SPEC_WHY = frozenset(b"leave drop rotate server retry load zone setpos respawn move notarget".split())
_WORD = re.compile(rb"[A-Za-z0-9_.+-]{1,128}")
_CONTROL = re.compile(rb"[\x00-\x08\x0b-\x1f\x7f]|\xc2\x85|\xe2\x80[\xa8\xa9]")
_FLAGS = re.compile(rb"flags([ \t]+)([0-9]{1,10})([ \t]*)")
_NUM = re.compile(r"[-+]?([0-9]+(?:\.[0-9]*)?|\.[0-9]+)([eE][-+]?[0-9]+)?")
_NUMBER = re.compile(_NUM.pattern.encode())


def public_flags(flags):
    """A run's TF_* bits as public replies carry them."""
    return flags & PUBLIC_FLAGS


def _num(text):
    tok = (text or "").split()
    return float(tok[0]) if tok and _NUM.fullmatch(tok[0]) else None


def head_value(key, value, own, head=None):
    """A header key's value as a public reply carries it, or None to leave the key out.  `own`: our recording
    (run, evidence or a TAS upload), not a KSF or Momentum import, whose clock is its demo's.  `head`: the
    header's other values (`tickrate`, `leg`), which the clock rewrite reads."""
    head = head or {}
    if key in DROP_KEYS:
        return None
    if key == "flags":
        tok = (value or "").split()
        if not tok or not re.fullmatch(r"[0-9]{1,10}", tok[0]):
            return None
        return str(public_flags(int(tok[0])))
    if key == "movetickrate" and own and _num(value) == 0:
        rate = (head.get("tickrate") or "").split()
        if rate and (_num(rate[0]) or 0) > 0:
            return rate[0]
    if key == "clock" and own and (value or "").split() == ["sampled"] and (_num(head.get("leg", "0")) or 0) == 0:
        return "counted"
    return value


def _number(tok):
    return len(tok) <= 40 and _NUMBER.fullmatch(tok) and abs(float(tok)) <= 3.4028234663852886e38


def _display_header(text, words, end, ctx):
    key = words[0]
    if key == b"owner" and len(words) > 1:    # names extend to the end of the line
        return text + end
    if key == b"eye" and len(words) == 3 and all(map(_number, words[1:])):
        return text + end
    if key == b'nonce' and len(words) == 2 and re.fullmatch(rb'[0-9a-f]{32}', words[1]):
        # A client can match its own staged camera file without disclosing
        # its name. Not a path, receipt, credential or proof of ownership.
        return b'viewkey ' + hashlib.sha256(b'WOS-view-v1:' + words[1]).hexdigest().encode() + end
    if key == b'foreign' and len(words) >= 2 and _WORD.fullmatch(words[1]):    # the source's name only
        return b'foreign ' + words[1] + end
    if key == b'momdemo':
        return b'momdemo 1' + end
    if key in (b'demodata', b'ksfground') and len(words) >= 2 and words[1] in (b'0', b'1'):
        return b' '.join(words[:2]) + end
    if (key == b'ksfdemo' and len(words) >= 5 and all(v.isdigit() and len(v) <= 10 for v in words[1:4])
            and _WORD.fullmatch(words[4])):
        return b' '.join(words[:5]) + end
    if key == b'momquality' and len(words) >= 3 and all(map(_number, words[1:3])):
        return b' '.join(words[:3]) + end
    if key == b"pmpin":
        pins = []
        for token in words[1:]:
            name, _, value = token.partition(b"=")
            if name in _PINS and _number(value):
                pins.append(token)
        return b"pmpin " + b" ".join(pins) + end if pins else None
    if len(words) < 2:
        return None
    if key == b"moves":
        return None   # one canonical direction declaration goes immediately before begin
    if len(words) > 2:
        # tasindex accepts first-token headers. Never carry arbitrary suffixes.
        if key not in _HEADER_NUM and key not in (b'map', b'movetickrate'):
            return None
        text = b' '.join(words[:2])
    value = words[1]
    if key == b"flags":
        return _flags_line(text, end)
    if ((key == b"clock" and value in (b"counted", b"sampled"))
            or (key == b"movetickrate" and _number(value))):
        new = head_value(key.decode(), value.decode(), True, ctx)
        return key + b" " + new.encode() + end
    if key in _HEADER_NUM and _number(value):
        if key in (b"tickrate", b"leg"):
            ctx[key.decode()] = value.decode()
        return text + end
    if key in _HEADER_WORD and _WORD.fullmatch(value):
        return text + end


def _display_record(words):
    key = words[0]
    if key[:1] in b"-0123456789":
        # WT_C_MOVE is 11..13, followed by the v4 contact normal. Never pass an
        # unrecognised suffix through as part of a pose.
        # tasplaus checks time, position and velocity in a 14+ column row.
        # A bot may put placeholders in the remaining display fields. Keep
        # the checked pose, never the nonnumeric token or an unknown suffix.
        if len(words) >= 14:
            if not all(map(_number, words[:7])):
                return None
            words = words[:17] if len(words) >= 17 and all(map(_number, words[14:17])) else words[:14]
            words[7:14] = [v if _number(v) else b'0' for v in words[7:14]]
        elif len(words) not in (10, 11) or not all(map(_number, words)):
            return None
        for i, move in enumerate(words[11:14], 11):
            v = float(move)
            words[i] = b"1" if v > 0 else b"-1" if v < 0 else b"0"
    elif key == b"retry":
        # The viewer reads the bare tick, including in p545graphgap's two-field marker.
        if len(words) not in (2, 3) or not all(len(t) <= 18 and t.isdigit() for t in words[1:]):
            return None
        words = words[:2]
    elif key == b"stagepost":             # launch tick was added after duration
        if len(words) not in (3, 4) or not all(map(_number, words[1:])):
            return None
    elif key in _EVENT_FIELDS:
        if len(words) != _EVENT_FIELDS[key] + 1 or not all(map(_number, words[1:])):
            return None
    elif key == b'end' and len(words) >= 2 and words[1].isdigit() and len(words[1]) <= 18:
        # tasplaus checks the finish tick independently of optional counters.
        # Never drop a valid finish, or copy a private/future trailer suffix.
        keep = words[:2]
        for token in words[2:5]:
            if not re.fullmatch(rb'[0-9]{1,18}(?:\.0+)?', token):
                break
            keep.append(token.partition(b'.')[0])
        words = keep
    elif key == b"portal" and len(words) == 10 and all(map(_number, words[1:])):
        words[1:3] = [b"0", b"0"]
    elif key in (b"warp", b"ride"):
        # As in recplot.track, packet and command references have no meaning
        # without the trace. The v9 warp also has a row number before the kind.
        if key == b"ride":
            if len(words) != 7 or words[3] not in (b"arm", b"pay"):
                return None
            kind = 3
        else:
            kind = 4 if len(words) == 12 else 3
            if len(words) not in (10, 12) or words[kind] not in _WARP:
                return None
        if not all(map(_number, words[1:kind] + words[kind + 1:])):
            return None
        words[1:kind] = [b"0"] * (kind - 1)
    elif key == b"spec" and (len(words) == 13 or len(words) == 14 and words[-1] in _SPEC_WHY):
        if not all(map(_number, words[1:13])):
            return None
        words[3:5] = [b"0", b"0"]          # mover tick and carry, not the spectator window's clock
    else:
        return None
    return b" ".join(words)


def _flags_line(text, end):
    m = _FLAGS.fullmatch(text)
    if not m:
        return None
    new = str(public_flags(int(m.group(2)))).encode()
    pad = b" " * (len(m.group(2)) - len(new)) if m.group(3) else b""   # the main recorder's %-10s keeps width
    return b"flags" + m.group(1) + new + pad + m.group(3) + end


def _rewrite(text, end, head, own):
    """A complete header line of a REWRITE key, rewritten, or None to drop it."""
    key, _, value = text.decode("latin-1").partition(" ")
    if key == "flags":
        return _flags_line(text, end)
    new = head_value(key, value.strip(), own, head)
    if new is None:
        return None
    if new == value.strip():
        return text + end
    return (key + " " + new).encode("latin-1") + end


def _lines(fh):
    while True:
        part = fh.readline(PREFIX)
        if not part:
            return
        if len(part) == PREFIX and not part.endswith(b'\n'):
            while part and not part.endswith(b'\n'):
                part = fh.readline(PREFIX)
            continue
        text = part.rstrip(b'\r\n') if part.endswith(b'\n') else part
        if not _CONTROL.search(text) and len(part) - len(text) <= 2:
            yield text, text.split(), part[len(text):]


def _body(text, words, end):
    if not words:
        return end
    if words[0] == b'takeover' and len(words) >= 3 and _number(words[1]):
        return text + end
    # Watch_Scan tokenizes events (including indented finishes), but
    # recognizes a pose by the very first byte. Never promote a skipped pose.
    if words[0][:1] not in b'-0123456789' or text.startswith(words[0]):
        line = _display_record(words)
        if line is not None:
            return line + end
    return None


# The client used to do this on open (cl_watch.qc Watch_TickAlign, P2476).
# Keep only the resulting times; never emit the commands or their carry.
# One pass over the open source. Only slow-practice class uses temporary
# storage; disk spill keeps RAM bounded even for a single very long stretch.
_POSE = struct.Struct('<qqdd')     # display line, matching board or -1, t, carry
_STRETCH = struct.Struct('<qd')    # starts at this display line, modal carry
_RESTORE = frozenset(b'seed session savejoin pause resume restart retry end'.split())


def _scan_tas(lines, rate, body, poses, stretches):
    def close():
        if segment is not None:
            stretches.write(_STRETCH.pack(segment, max(counts, key=counts.get, default=-1)))
        counts.clear()

    def finish(carry):
        nonlocal segment, last, pending
        index, board, t = pending
        pending = None
        poses.write(_POSE.pack(index, board, t, carry))
        steps = ((t - carry) - last) / rate if last is not None and carry >= 0 else -1
        if steps < .95 or abs(steps - round(steps)) > .05:
            close()
            segment = index
        if carry >= 0:
            for c in counts:
                if abs(c - carry) < .000001:
                    counts[c] += 1
                    break
            else:
                if len(counts) < 8:
                    counts[carry] = 1
        last = t - carry if carry >= 0 and t >= 0 else None

    counts = {}
    segment = pending = last = previous = board = None
    need = False
    index = 0
    for text, words, end in lines:
        key = words[0] if words else b''
        if pending and key in (b'in', b'fzin'):
            carry = float(words[3]) if len(words) > 3 and _number(words[3]) else -1
            finish(carry if 0 <= carry < rate else -1)
        if pending and key in _RESTORE:
            finish(-1)
        if key in _RESTORE:
            last = previous = None
            board = None
        line = _body(text, words, end)
        if line is None:
            continue
        if key == b'board':
            board = index, words[1]
        elif key[:1] == b'-' or key[:1].isdigit():
            if pending:
                finish(-1)
            t = float(key)
            if previous is not None and t >= 0:
                k = (t - previous) / rate
                need |= 0 < k < 16 and abs(k - round(k)) > .05
            previous = t if t >= 0 else None
            pending = index, board[0] if board and board[1] == key else -1, t
            board = None
            if t < 0:
                finish(-1)
        body.write(line)
        index += 1
    if pending:
        finish(-1)
    close()
    return need


def _records(fh, layout):
    fh.seek(0)
    while data := fh.read(layout.size):
        yield layout.unpack(data)


def _timed(lines, rate):
    with tempfile.SpooledTemporaryFile(CHUNK) as body, tempfile.SpooledTemporaryFile(CHUNK) as poses, \
            tempfile.SpooledTemporaryFile(CHUNK) as stretches:
        need = _scan_tas(lines, rate, body, poses, stretches)
        body.seek(0)
        if not need:
            yield from body
            return
        refs = _records(stretches, _STRETCH)
        ref = next(refs, None)
        last, cursor = -1, 0
        times = _records(poses, _POSE)
        current = next(times, None)
        while current:
            index, board, t, carry = current
            current = next(times, None)
            if ref and index == ref[0]:
                common = ref[1]
                ref = next(refs, None)
            if t < 0:
                continue
            stamp = None
            if min(carry, common) >= 0 and abs(carry - common) >= .00005:
                candidate = b'%.4f' % (t - (carry - common))
                val = float(candidate)
                if val >= 0 and last < val < (current[2] if current else 1e9) and val != t:
                    stamp, t = candidate, val
            last = t
            if stamp is None:
                continue
            while cursor <= index:
                line = body.readline()
                if cursor == index:
                    line = stamp + line[line.index(b' '):]
                elif cursor == board:
                    line = b'board ' + stamp + line[line.index(b' ', 6):]
                yield line
                cursor += 1
        yield from body


def _native(fh):
    lines = _lines(fh)
    ctx = {}
    tas = False
    rate = 0
    for text, words, end in lines:
        if not words:
            yield end
            continue
        key = words[0]
        if key == b'begin':
            yield b'moves keys' + (end or b'\n')
            yield (text if len(words) == 1 and text.startswith(b'begin') else b'begin') + end
            break
        line = _display_header(text, words, end, ctx)
        if line is not None:
            if key == b'flags':
                tas = bool(int(words[1]) & 4194304)
            if key == b'movetickrate':
                rate = float(line.split()[1])
            yield line
    else:
        return
    if tas:
        if rate <= 0:
            rate = float(ctx.get('tickrate', 0))
        yield from _timed(lines, rate if 0.000001 <= rate <= 1 else .015)
    else:
        for text, words, end in lines:
            line = _body(text, words, end)
            if line is not None:
                yield line


def pieces(fh, own):
    """The public copy of the .rec open on binary `fh`, in bounded pieces."""
    if own:
        yield from _native(fh)
        return
    head, ctx = True, {}
    while True:
        part = fh.readline(PREFIX)
        if not part:
            return
        whole = part.endswith(b"\n")
        text = part.rstrip(b"\r\n") if whole else part
        words = text.split()
        first = words[0] if words else b""
        drop = first in DROP or (head and first in REWRITE and not whole)
        if not drop:
            out = part
            if head and whole:
                if words == [b"begin"]:
                    head = False
                elif first in (b"tickrate", b"leg") and len(words) > 1:
                    ctx[first.decode()] = words[1].decode("latin-1")
                elif first in REWRITE:
                    out = _rewrite(text, part[len(text):], ctx, own)
            if out is not None:
                yield out
        while not whole:                # the rest of a long line, in pieces
            part = fh.readline(PREFIX)
            if not part:
                return
            whole = part.endswith(b"\n")
            if not drop:
                yield part


def chunks(fh, own, size=CHUNK):
    """pieces(), joined to about `size` bytes a write."""
    buf, n = [], 0
    for p in pieces(fh, own):
        buf.append(p)
        n += len(p)
        if n >= size:
            yield b"".join(buf)
            buf, n = [], 0
    if buf:
        yield b"".join(buf)


def size(fh, own):
    """Bytes in the public copy of `fh` (read to its end)."""
    return sum(len(p) for p in pieces(fh, own))


def public_bytes(data, own):
    return b"".join(pieces(io.BytesIO(data), own))
