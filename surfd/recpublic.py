"""What a public copy of a .rec may say (Lex, 7 Dec 2026: run tags are admin-only).

The stored file is evidence and is never changed.  surfd's /api/replay and tasupd's /run/<id>.rec serve this
module's copy of it; /admin/api/run/<id>/file serves the file.  The copy drops the lines that carry a run's tags
-- `plat` (Linux), `pad` (controller), `oldgame` (unchecked), the input profile (`inprof`, `inguard`, `prof`), the
clock's own records (`clockend`, `clk`), the mouse counts (`mc`) and the start's packet lag (`startlag`) -- keeps
only PUBLIC_FLAGS of the header's `flags`, and on our own recordings normalises the clock header (`movetickrate 0`
reads as the header's tickrate, which every reader falls back to for 0: cl_watch.qc, cl_online.qc, cl_jargon.qc,
recplot, tasplaus, watch.js; a main-course `clock` reads `counted`; a stage slice keeps its `clock`) and the
`in`/`fzin` move values (fwd side up) to the client range +-MOVE_STD.  The game's readers read none of the dropped
keys, mask `flags` to class bits no wider than PUBLIC_FLAGS and read no move value (cl_watch.qc counts `in` rows
and reads their last column; the web viewers play samples), so this is a display copy: verify the stored file,
never a download.  Lines are read PREFIX bytes at a time, so memory stays bounded whatever a line's length.
Stdlib only: tasupd imports it from its own release directory.
"""
import io
import re

VERSION = "4"           # part of /api/replay's ETag: a filter change is a new copy
PREFIX = 4096           # bytes of a line read to judge it; a longer line passes, or is dropped, in pieces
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
# sv_timer.qc's grammar: `in <pk> <mt> <carry> <fwd side up> <pit> <yaw> <roll> <bt> [<fl>]`, and `fzin` the same.
MOVE_ROWS = frozenset((b"in", b"fzin"))
MOVE_COLS = (4, 5, 6)   # token indexes of fwd, side, up (the record word is 0)
MOVE_STD = 450          # sh_defs.qc RUN_MOVE_STD
_TOKEN = re.compile(rb"\S+")
_FLAGS = re.compile(rb"flags([ \t]+)([0-9]{1,10})([ \t]*)")
_NUM = re.compile(r"[-+]?([0-9]+\.?[0-9]*|\.[0-9]+)([eE][-+]?[0-9]+)?")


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


def _move_value(tok):
    try:
        v = float(tok)
    except (ValueError, OverflowError):
        return None
    return v if v == v else None        # NaN: not a number to state


def _clamp_moves(text, end, whole=True):
    """An `in`/`fzin` line (or a long one's first piece) with its move values in the client range +-MOVE_STD and
    every other byte as it was: None when all already are, False for a first piece whose move values do not all
    end inside it (not judged: the row is left out)."""
    toks = [m.span() for _i, m in zip(range(MOVE_COLS[-1] + 2), _TOKEN.finditer(text))]
    if not whole and len(toks) <= MOVE_COLS[-1] + 1:
        return False
    spans = [sp for i, sp in enumerate(toks) if i in MOVE_COLS]
    out, at, changed = [], 0, False
    for a, b in spans:
        v = _move_value(text[a:b])
        if v is not None and abs(v) > MOVE_STD:
            out += [text[at:a], b"%d" % (MOVE_STD if v > 0 else -MOVE_STD)]
            at, changed = b, True
    if not changed:
        return None
    return b"".join(out) + text[at:] + end


def _rewrite(text, end, head, own):
    """A complete header line of a REWRITE key, rewritten, or None to drop it."""
    key, _, value = text.decode("latin-1").partition(" ")
    if key == "flags":
        m = _FLAGS.fullmatch(text)
        if not m:
            return None
        new = head_value("flags", m.group(2).decode(), own).encode()
        pad = b" " * (len(m.group(2)) - len(new)) if m.group(3) else b""   # the main recorder's %-10s keeps width
        return b"flags" + m.group(1) + new + pad + m.group(3) + end
    new = head_value(key, value.strip(), own, head)
    if new is None:
        return None
    if new == value.strip():
        return text + end
    return (key + " " + new).encode("latin-1") + end


def pieces(fh, own):
    """The public copy of the .rec open on binary `fh`, in pieces of at most PREFIX bytes."""
    head, ctx = True, {}
    while True:
        part = fh.readline(PREFIX)
        if not part:
            return
        whole = part.endswith(b"\n")
        text = part.rstrip(b"\r\n") if whole else part
        words = text.split()
        first = words[0] if words else b""
        clamped = _clamp_moves(text, part[len(text):], whole) if own and first in MOVE_ROWS else None
        drop = first in DROP or (head and first in REWRITE and not whole) or clamped is False
        if not drop:
            out = part
            if clamped:
                out = clamped
            elif head and whole:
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
